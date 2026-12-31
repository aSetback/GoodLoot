-- Shared helpers, player names, the GoodBot import and saved data.
local ADDON, ns = ...

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff4db8ff[GoodLoot]|r " .. msg)
end

-- The UI replaces this once it is built.
function ns.Refresh() end

-- During boss fights the client hands addons "secret" strings that error when read.
function ns.IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

function ns.ItemID(link)
    return tonumber(type(link) == "string" and link:match("item:(%d+)") or nil)
end

-- Names ----------------------------------------------------------------------
-- WoW Forever characters have a last name. The game writes the same player as
-- "Cline Gloomhaunt", "Cline-Gloomhaunt" or just "Cline"; sign-ups often hold
-- only the first name. Names are compared by key: lowercase, space separated.

local function lower(s)
    s = s:lower()
    -- string.lower only knows ASCII; cover the accented Latin capitals too.
    return (s:gsub("\195([\128-\158])", function(c)
        if c == "\151" then return nil end -- multiplication sign, not a letter
        return "\195" .. string.char(c:byte() + 32)
    end))
end

local function plain(s)
    return lower((s:gsub("[%s%-']", "")))
end

function ns.Key(name)
    name = strtrim(name)
    local before, after = name:match("^(.+)%-([^%-]+)$")
    if before and plain(after) == plain(GetRealmName() or "") then name = before end
    return strtrim((lower(name):gsub("[%s%-]+", " ")))
end

local function unitFullName(unit)
    local first, last = UnitName(unit)
    if not first or ns.IsSecret(first) or first == "" or first == UNKNOWNOBJECT then return nil end
    if last and not ns.IsSecret(last) and last ~= "" and plain(last) ~= plain(GetRealmName() or "")
        and not first:find(" ", 1, true) then
        return first .. " " .. last
    end
    return first
end

ns.UnitFullName = unitFullName

function ns.Me()
    local name = unitFullName("player")
    return name and { key = ns.Key(name), name = name, present = true }
end

local roster, rosterTime

-- Everyone in the group, including you: { key, name, class }.
function ns.Roster()
    local now = GetTime()
    if roster and rosterTime == now then return roster end
    local list, seen = {}, {}
    local function add(unit)
        local name = unitFullName(unit)
        if not name then return end
        local key = ns.Key(name)
        if seen[key] then return end
        seen[key] = true
        local _, class = UnitClass(unit)
        table.insert(list, { key = key, name = name, class = class })
    end
    -- raid1..n includes you, party1..n doesn't.
    local prefix = IsInRaid() and "raid" or "party"
    if prefix == "party" then add("player") end
    for i = 1, GetNumGroupMembers() do add(prefix .. i) end
    roster, rosterTime = list, now
    return list
end

local function onlyMatch(test)
    local found
    for _, member in ipairs(ns.Roster()) do
        if test(member) then
            if found then return nil, true end
            found = member
        end
    end
    return found, false
end

-- Finds the group member a name belongs to. Never guesses: when a first name
-- fits several players this returns nil, "ambiguous".
function ns.Resolve(name)
    local key = ns.Key(name)
    local member = onlyMatch(function(m) return m.key == key end)
    if member then return member end
    local ambiguous
    if key:find(" ", 1, true) then
        local first = key:match("^%S+")
        member, ambiguous = onlyMatch(function(m) return m.key == first end)
    else
        member, ambiguous = onlyMatch(function(m) return m.key:match("^%S+") == key end)
    end
    if member then return member end
    if ambiguous then return nil, "ambiguous" end
    -- "Savagerandy" for "Savage Randy"
    local squashed = key:gsub(" ", "")
    member, ambiguous = onlyMatch(function(m) return m.key:gsub(" ", "") == squashed end)
    if member then return member end
    return nil, ambiguous and "ambiguous" or "missing"
end

function ns.ColorName(name, class)
    local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    return color and color:WrapTextInColorCode(name) or name
end

-- Import ---------------------------------------------------------------------
-- The string from GoodBot's /gargul or the website's Groups tab:
-- base64(zlib(JSON)) with softreserves = { { name, items = { { id } } } }.

function ns.Decode(text)
    text = (text or ""):gsub("[%s`]", "")
    if text == "" then return nil, "Paste the string from GoodBot first." end
    local ok, data = pcall(function()
        local E = C_EncodingUtil
        local raw = E.DecodeBase64(text)
        return E.DeserializeJSON(E.DecompressString(raw, Enum.CompressionMethod.Zlib))
    end)
    if not ok or type(data) ~= "table" or type(data.softreserves) ~= "table" then
        return nil, "That isn't a GoodBot loot string, or part of it is missing. Copy the whole string and try again."
    end
    return data
end

function ns.Import(text)
    local data, err = ns.Decode(text)
    if not data then return false, err end
    local players, count = {}, 0
    for _, entry in ipairs(data.softreserves) do
        if type(entry) == "table" and type(entry.name) == "string" and type(entry.items) == "table" then
            local items = {}
            for _, item in ipairs(entry.items) do
                local id = type(item) == "table" and tonumber(item.id)
                if id then
                    table.insert(items, id)
                    count = count + 1
                end
            end
            if items[1] then table.insert(players, { name = entry.name, items = items }) end
        end
    end
    if count == 0 then return false, "That string has no reserves in it." end
    local id = type(data.metadata) == "table" and data.metadata.id
    -- A different raid starts with clean +1s. Groups of one raid ("-g2") count as the same raid.
    local raid = tostring(id or "?"):gsub("%-g%d+$", "")
    if ns.db.plusRaid and ns.db.plusRaid ~= raid and next(ns.db.plus) then
        ns.ResetPlusOnes()
        ns.Print("This is a different raid, so the +1s were reset.")
    end
    ns.db.plusRaid = raid
    ns.db.reserves = { id = tostring(id or "?"), importedAt = GetServerTime(), players = players, count = count, links = {} }
    ns.Refresh()
    return true
end

function ns.ClearReserves()
    ns.db.reserves = nil
    ns.Refresh()
end

-- A reserve's player: a link you made by hand wins over name matching.
function ns.ResolveReserve(name)
    local res = ns.db.reserves
    local link = res and res.links[ns.Key(name)]
    return ns.Resolve(link or name)
end

function ns.LinkReserve(name, member)
    ns.db.reserves.links[ns.Key(name)] = member.name
    ns.Refresh()
end

-- Everyone who reserved an item: { key, name, class, present, reason }.
function ns.ReservesFor(itemID)
    local list, seen = {}, {}
    local res = ns.db.reserves
    if not res then return list end
    for _, player in ipairs(res.players) do
        for _, id in ipairs(player.items) do
            if id == itemID then
                local member, reason = ns.ResolveReserve(player.name)
                local key = member and member.key or ns.Key(player.name)
                if not seen[key] then
                    seen[key] = true
                    table.insert(list, {
                        key = key, name = member and member.name or player.name, listed = player.name,
                        class = member and member.class, present = member ~= nil, reason = reason,
                    })
                end
                break
            end
        end
    end
    return list
end

-- Reserves whose player can't be found in the group: { name, reason }.
function ns.UnmatchedReserves()
    local list = {}
    for _, player in ipairs(ns.db.reserves and ns.db.reserves.players or {}) do
        local member, reason = ns.ResolveReserve(player.name)
        if not member then table.insert(list, { name = player.name, reason = reason }) end
    end
    return list
end

-- +1s ------------------------------------------------------------------------
-- Main-spec wins this raid, and reserve wins unless that is turned off. Saved by name key, so they survive a reload.

function ns.PlusOnes(key)
    local entry = ns.db.plus[key]
    return entry and entry.count or 0
end

function ns.AddPlusOne(key, name, amount)
    local count = math.max(0, ns.PlusOnes(key) + amount)
    ns.db.plus[key] = count > 0 and { name = name, count = count } or nil
    ns.Refresh()
    return count
end

function ns.ResetPlusOnes()
    ns.db.plus = {}
    ns.Refresh()
end

-- Everyone with a +1, highest first: { key, name, count }.
function ns.PlusOneList()
    local list = {}
    for key, entry in pairs(ns.db.plus) do
        table.insert(list, { key = key, name = entry.name, count = entry.count })
    end
    table.sort(list, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.key < b.key
    end)
    return list
end

function ns.SayPlusOnes()
    local list = {}
    for _, p in ipairs(ns.PlusOneList()) do table.insert(list, ("%s +%d"):format(p.name, p.count)) end
    if not list[1] then
        ns.Print("Nobody has a +1.")
        return
    end
    ns.SayNames("+1s:", list)
end

-- Disenchanter ---------------------------------------------------------------

function ns.SetDisenchanter(member)
    ns.db.disenchanter = member.name
    ns.Print(member.name .. " is the disenchanter.")
    ns.Refresh()
end

-- The disenchanter, if they are in the group.
function ns.Disenchanter()
    return ns.db.disenchanter and ns.Resolve(ns.db.disenchanter) or nil
end

-- Chat -----------------------------------------------------------------------

local MAX_CHAT = 255

function ns.Say(msg, warning)
    if not IsInGroup() then
        ns.Print(msg)
        return
    end
    if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        ns.Print("The game is blocking addon chat right now, so the raid did not see: " .. msg)
        return
    end
    local channel = "PARTY"
    if IsInRaid() then
        local lead = UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
        channel = warning and lead and "RAID_WARNING" or "RAID"
    end
    local send = C_ChatInfo.SendChatMessage or SendChatMessage
    send(msg, channel)
end

-- Sends "head: a, b, c", splitting the names over several messages if needed.
function ns.SayNames(head, names)
    local line = head
    for i, name in ipairs(names) do
        local piece = (i == 1 and " " or ", ") .. name
        if #line + #piece > MAX_CHAT then
            ns.Say(line)
            line, piece = head, " " .. name
        end
        line = line .. piece
    end
    ns.Say(line)
end

function ns.FitsChat(msg)
    return #msg <= MAX_CHAT
end

-- Saved data -----------------------------------------------------------------

function ns.InitDB()
    GoodLootDB = GoodLootDB or {}
    local db = GoodLootDB
    db.seconds = db.seconds or 20
    db.offSpec = db.offSpec or 99 -- off spec is /roll this
    if db.reservePlus == nil then db.reservePlus = true end -- winning a reserve costs a +1
    if db.autoOpen == nil then db.autoOpen = true end
    if db.popup == nil then db.popup = true end -- the roll window, see Popup.lua
    db.log = db.log or {}
    db.plus = db.plus or {}
    db.held = db.held or {}
    db.mine = db.mine or {}
    while #db.log > 300 do table.remove(db.log, 1) end
    ns.db = db
    ns.LoadHeld()
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, _, name)
    if name ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    ns.InitDB()
end)

-- Slash commands -------------------------------------------------------------

local function help()
    ns.Print("Commands:")
    print("  /gloot - open or close the window")
    print("  /gloot import - paste a GoodBot loot string")
    print("  /gloot [item link] - add an item from your bags to roll off")
    print("  /gloot bags - add everything in your bags that still has a trade timer")
    print("  /gloot settings - roll timer, off-spec roll, +1 rules and the roll window")
    print("  /gloot time 20 - seconds to roll (5 to 120)")
    print("  /gloot auto - open the window when you loot as master looter, on or off")
    print("  /gloot de - choose who disenchants")
    print("  /gloot plus - post everyone's +1s to the raid")
    print("  /gloot log - the last 20 awards")
end

SLASH_GOODLOOT1 = "/gloot"
SLASH_GOODLOOT2 = "/goodloot"
SlashCmdList.GOODLOOT = function(msg)
    msg = strtrim(msg or "")
    local cmd, rest = msg:match("^(%S*)%s*(.*)$")
    cmd = cmd:lower()
    if msg == "" then
        ns.UI.Toggle()
    elseif ns.ItemID(msg) then
        ns.AddManualItems(msg)
        ns.UI.Show()
    elseif cmd == "bags" then
        ns.UI.Show()
        ns.AddBagItems()
    elseif cmd == "import" then
        ns.UI.ShowImport()
    elseif cmd == "settings" then
        ns.UI.ShowSettings()
    elseif cmd == "time" then
        local seconds = tonumber(rest)
        if seconds and seconds >= 5 and seconds <= 120 then
            ns.db.seconds = math.floor(seconds)
            ns.Refresh()
        end
        ns.Print(("Players have %d seconds to roll."):format(ns.db.seconds))
    elseif cmd == "auto" then
        ns.db.autoOpen = not ns.db.autoOpen
        ns.Print("Opening by itself when you loot is " .. (ns.db.autoOpen and "on." or "off."))
    elseif cmd == "de" then
        ns.UI.PickDisenchanter()
    elseif cmd == "plus" then
        ns.SayPlusOnes()
    elseif cmd == "log" then
        local log = ns.db.log
        if #log == 0 then ns.Print("Nothing awarded yet.") end
        for i = math.max(1, #log - 19), #log do
            local e = log[i]
            print(("  %s  %s: %s (%s)"):format(date("%m-%d %H:%M", e.at), e.link, e.player, e.how))
        end
    else
        help()
    end
end

function GoodLoot_OnCompartmentClick()
    ns.UI.Toggle()
end

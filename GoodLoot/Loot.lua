-- The items on the corpse, roll-offs, and handing items out.
local _, ns = ...

local MASTER = 2       -- Enum.LootMethod.Masterlooter
local MAX_CANDIDATES = 40
local GRACE = 1        -- seconds late rolls still count, for lag

-- Lower comes first. Reserves beat main spec, main spec beats off spec.
local PRIORITY = { SR = 1, MS = 2, OS = 3, ["?"] = 4 }

ns.items = {}
-- An item: { link, id, icon, quality, guid, slot, manual, rolls = {}, state, only, pick, awardedTo }
--   slot   loot slot while its corpse is open, else nil
--   manual in your bags (looted to self, or added by link): no corpse to hand it out from
--   held   its saved entry in ns.db.held, until it is handed over (see Bags.lua)
--   state  nil | "rolling" | "closing" | "done"
--   forDE  set to go to the disenchanter
--   only   after a tie: the keys that may roll again

function ns.IsMasterLooter()
    local method, partyID, raidID
    if C_PartyInfo and C_PartyInfo.GetLootMethod then
        method, partyID, raidID = C_PartyInfo.GetLootMethod()
    elseif GetLootMethod then
        method, partyID, raidID = GetLootMethod()
    end
    if method ~= MASTER and method ~= "master" then return false end
    if partyID == 0 then return true end
    return raidID ~= nil and IsInRaid() and UnitIsUnit("raid" .. raidID, "player") == true
end

-- Item list ------------------------------------------------------------------

local function newItem(link)
    local id = ns.ItemID(link)
    local _, _, _, _, icon = C_Item.GetItemInfoInstant(id)
    return { link = link, id = id, icon = icon, quality = C_Item.GetItemQualityByID(link) or 1, rolls = {} }
end

-- An item in your bags. It is saved, so a reload doesn't lose it.
local function saveHeld(item)
    item.manual = true
    item.held = { link = item.link, at = GetServerTime() }
    table.insert(ns.db.held, item.held)
end

function ns.AddHeld(link)
    local item = newItem(link)
    saveHeld(item)
    table.insert(ns.items, item)
    return item
end

function ns.AddManualItems(text)
    -- Colour codes differ between clients; take each whole link when there is one.
    for link in text:gmatch("|c[^|]+|Hitem:.-|h%[.-%]|h|r") do
        ns.selected = ns.AddHeld(link)
    end
    ns.Refresh()
end

function ns.LoadHeld()
    for _, entry in ipairs(ns.db.held) do
        local item = newItem(entry.link)
        item.manual, item.held = true, entry
        item.awardedTo = entry.to and entry.to.name
        table.insert(ns.items, item)
        if not item.awardedTo then ns.selected = ns.selected or item end
    end
    ns.selected = ns.selected or ns.items[1]
end

local function forgetHeld(item)
    for i, entry in ipairs(ns.db.held) do
        if entry == item.held then
            table.remove(ns.db.held, i)
            break
        end
    end
    item.held = nil
end

-- After an item is dealt with: the next one on the corpse, else the next in your bags.
local function selectNext(done)
    if ns.selected ~= done then return end
    local fallback
    for _, item in ipairs(ns.items) do
        if item ~= done and not item.awardedTo then
            if item.slot then
                ns.selected = item
                return
            end
            fallback = fallback or item
        end
    end
    ns.selected = fallback or done
end

-- The winner has it now.
function ns.Handed(entry)
    for _, item in ipairs(ns.items) do
        if item.held == entry then forgetHeld(item) end
    end
end

function ns.RemoveItem(item)
    if ns.active == item then return end
    for i, other in ipairs(ns.items) do
        if other == item then
            table.remove(ns.items, i)
            break
        end
    end
    forgetHeld(item)
    if ns.selected == item then ns.selected = ns.items[1] end
    ns.Refresh()
end

local function reuse(old, guid, id, slot, taken)
    local found
    for _, item in ipairs(old) do
        if not taken[item] and not item.manual and not item.awardedTo and item.guid == guid and item.id == id then
            if item.lastSlot == slot then return item end
            found = found or item
        end
    end
    return found
end

-- Reads the open loot window, keeping the rolls of items seen before.
local function scan()
    local threshold = GetLootThreshold and tonumber(GetLootThreshold()) or 2
    local old, items, taken = ns.items, {}, {}
    for slot = 1, GetNumLootItems() do
        local link = GetLootSlotLink(slot)
        local id = ns.ItemID(link)
        if id and GetLootSlotType(slot) == 1 then
            local icon, _, _, _, quality = GetLootSlotInfo(slot)
            quality = quality or 1
            if quality >= threshold or ns.ReservesFor(id)[1] then
                local guid = GetLootSourceInfo(slot) or "?"
                local item = reuse(old, guid, id, slot, taken) or newItem(link)
                item.link, item.icon, item.quality = link, icon or item.icon, quality
                item.guid, item.slot, item.lastSlot = guid, slot, slot
                taken[item] = true
                table.insert(items, item)
            end
        end
    end
    -- Keep anything unfinished: in your bags, or rolled on another corpse.
    for _, item in ipairs(old) do
        if not taken[item] then
            item.slot = nil
            if item.held or not item.awardedTo and (item.manual or item.state) then table.insert(items, item) end
        end
    end
    ns.items = items
    -- Show something from this corpse, unless a roll is running.
    if not ns.active and not (ns.selected and taken[ns.selected]) then ns.selected = items[1] end
end

-- Rolling --------------------------------------------------------------------

-- Reservers who are in the raid. When there are any, only they compete.
function ns.PresentReserves(item)
    local list = {}
    for _, r in ipairs(ns.ReservesFor(item.id)) do
        if r.present then table.insert(list, r) end
    end
    return list
end

-- Rows for the window, best first:
-- { key, name, class, kind, roll, range, present, reason, listed }
function ns.Candidates(item)
    local rows, byKey = {}, {}
    local function add(row)
        row.plus = ns.PlusOnes(row.key)
        rows[#rows + 1] = row
        byKey[row.key] = row
    end
    for key, r in pairs(item.rolls) do
        add({ key = key, name = r.name, class = r.class, kind = r.kind, roll = r.roll, range = r.range, present = r.present })
    end
    for _, r in ipairs(ns.ReservesFor(item.id)) do
        local row = byKey[r.key]
        if row then
            row.reserved = true
        elseif not item.only or item.only[r.key] then
            add({ key = r.key, name = r.name, class = r.class, kind = "SR", reserved = true,
                present = r.present, reason = r.reason, listed = r.listed })
        end
    end
    local pick = item.picked
    if pick and not byKey[pick.key] then
        add({ key = pick.key, name = pick.name, class = pick.class, kind = "Pick", present = true })
    end
    local function rank(row)
        if row.kind == "Pick" then return 5 end
        if not row.present and not row.roll then return 6 end
        return PRIORITY[row.kind]
    end
    table.sort(rows, function(a, b)
        local ra, rb = rank(a), rank(b)
        if ra ~= rb then return ra < rb end
        if a.kind == "MS" and a.plus ~= b.plus then return a.plus < b.plus end
        if (a.roll or 0) ~= (b.roll or 0) then return (a.roll or 0) > (b.roll or 0) end
        return a.key < b.key
    end)
    return rows
end

-- The winning row, or nil plus the tied rows.
function ns.Leader(item)
    local rows = ns.Candidates(item)
    local present = ns.PresentReserves(item)
    if #present == 1 and not item.only then
        for _, row in ipairs(rows) do
            if row.key == present[1].key then return row end
        end
    end
    local best, ties
    for _, row in ipairs(rows) do
        local counts = row.roll and row.kind ~= "?" and (#present == 0 or row.kind == "SR")
        if counts then
            if not best then
                best, ties = row, { row }
            elseif row.kind == best.kind and row.roll == best.roll
                and (row.kind ~= "MS" or row.plus == best.plus) then
                table.insert(ties, row)
            end
        end
    end
    if ties and #ties > 1 then return nil, ties end
    return best
end

-- Who the award button is set to: your click, else the winner once rolls close.
function ns.Chosen(item)
    if item.forDE then
        -- Their own roll, if any, has nothing to do with it.
        local de = ns.Disenchanter()
        return de and { key = de.key, name = de.name, class = de.class, kind = "DE", present = true }
    end
    local key = item.pick
    if not key and item.state ~= "rolling" and item.state ~= "closing" then
        local leader = ns.Leader(item)
        key = leader and leader.key
    end
    if not key then return nil end
    for _, row in ipairs(ns.Candidates(item)) do
        if row.key == key then return row end
    end
end

local function kindFor(item, key, low, high)
    if item.only then return low == 1 and high == 100 and item.tieKind or "?" end
    if low == 1 and high == 100 then
        for _, r in ipairs(ns.ReservesFor(item.id)) do
            if r.key == key and r.present then return "SR" end
        end
        return "MS"
    elseif low == 1 and high == item.offSpec then
        return "OS"
    end
    return "?"
end

function ns.AddRoll(name, roll, low, high)
    local item = ns.active
    if not item then return end
    local member, reason = ns.Resolve(name)
    if not member and reason == "missing" then return end -- not in the group
    local key = member and member.key or ns.Key(name)
    if item.only and not item.only[key] then return end
    local kind = kindFor(item, key, low, high)
    -- The first roll counts, unless it had the wrong range.
    local earlier = item.rolls[key]
    if earlier and (earlier.kind ~= "?" or kind == "?") then return end
    item.rolls[key] = {
        name = member and member.name or name, class = member and member.class, present = member ~= nil,
        kind = kind, roll = roll, range = low .. "-" .. high,
    }
    ns.Refresh()
end

local function names(rows)
    local list = {}
    for _, row in ipairs(rows) do table.insert(list, row.name) end
    return list
end

local function announce(prefix, list, suffix, listHead)
    local msg = ("%s %s. %s"):format(prefix, table.concat(list, ", "), suffix)
    if ns.FitsChat(msg) then
        ns.Say(msg, true)
    else
        ns.Say(("%s the players listed in chat. %s"):format(prefix, suffix), true)
        ns.SayNames(listHead, list)
    end
end

-- Starts a roll-off, or rolls a tie off again.
function ns.StartRoll(item)
    if ns.active or item.awardedTo then return end
    local seconds = ns.db.seconds
    local mode, rollers = "O", nil
    local _, ties = ns.Leader(item)
    item.pick, item.picked, item.forDE = nil, nil, nil
    if item.state == "done" and ties then
        item.only, item.tieKind = {}, ties[1].kind
        mode, rollers = "T", ties
        for _, row in ipairs(ties) do item.only[row.key] = true end
        announce(("Tie on %s:"):format(item.link), names(ties), ("Roll again with /roll (%d sec)"):format(seconds), "Tied:")
    else
        item.only, item.tieKind = nil, nil
        local reserves = ns.PresentReserves(item)
        if reserves[1] then
            mode, rollers = "R", reserves
            announce(("Roll for %s: reserved by"):format(item.link), names(reserves),
                ("Only they /roll (%d sec)"):format(seconds), "Reserved by:")
        else
            ns.Say(("Roll for %s: /roll for main spec, /roll %d for off spec (%d sec)"):format(item.link, ns.db.offSpec, seconds), true)
        end
    end
    ns.SendRollStart(item, mode, rollers)
    item.rolls = {}
    item.offSpec = ns.db.offSpec -- as announced, even if the setting changes during the roll
    item.state = "rolling"
    item.endsAt = GetTime() + seconds
    item.warned = seconds <= 8
    item.unreadable = nil
    ns.active = item
    ns.selected = item
    if ns.ticker then ns.ticker:Cancel() end
    ns.ticker = C_Timer.NewTicker(0.25, ns.TickRoll)
    ns.Refresh()
end

function ns.TickRoll()
    local item = ns.active
    if not item then return end
    local left = item.endsAt - GetTime()
    if item.state == "rolling" then
        if left <= 0 then
            ns.EndRoll()
        elseif left <= 5 and not item.warned then
            item.warned = true
            ns.Say(("5 seconds left to roll on %s"):format(item.link))
        end
    elseif item.state == "closing" and left <= 0 then
        ns.ticker:Cancel()
        ns.ticker = nil
        ns.active = nil
        item.state = "done"
    end
    ns.Refresh()
end

-- Closes the rolls; late ones still count for a moment.
function ns.EndRoll()
    local item = ns.active
    if not item or item.state ~= "rolling" then return end
    ns.Say(("Rolls closed on %s"):format(item.link), true)
    ns.SendRollEnd(item.endsAt - GetTime())
    item.state = "closing"
    item.endsAt = GetTime() + GRACE
    ns.Refresh()
end

-- Awarding -------------------------------------------------------------------

local pending -- { item, slot, row, token, hold }

local function describe(row)
    local label = ({ SR = "soft reserve", MS = "main spec", OS = "off spec", DE = "disenchant" })[row.kind]
    if row.roll then
        return ("%s, rolled %d"):format(label or row.range, row.roll)
    end
    return label or "given by the master looter"
end

local function finish(item, row)
    item.awardedTo = row.name
    item.slot = nil
    local how = describe(row)
    -- A main-spec roll costs a +1, and so does a reserve unless that is turned off in the
    -- settings; off spec, disenchants and hand-outs don't.
    if row.kind == "MS" or row.kind == "SR" and ns.db.reservePlus then
        how = ("%s, now +%d"):format(how, ns.AddPlusOne(row.key, row.name, 1))
    end
    table.insert(ns.db.log, { at = GetServerTime(), link = item.link, player = row.name, how = how })
    local me = ns.Me()
    local mine = me and me.key == row.key
    local trade = item.manual and not mine
    if mine then
        ns.KeepMine(item)
        forgetHeld(item)
    elseif trade then
        item.held.to = { key = row.key, name = row.name }
    end
    ns.Say(("%s goes to %s (%s)%s"):format(item.link, row.name, how, trade and ". Trade me!" or ""), true)
    selectNext(item)
    ns.Refresh()
end

-- The item is in your bags now, waiting to be rolled off later. Not an award.
local function hold(item)
    item.slot = nil
    saveHeld(item)
    selectNext(item)
    ns.Refresh()
end

local function fail(why)
    local p = pending
    pending = nil
    ns.Print(("|cffff6060%s was not given to %s:|r %s"):format(p.item.link, p.row.name, why))
    ns.Refresh()
end

-- The master loot index of a player for a slot. Refuses to pick between lookalikes.
local function candidateIndex(slot, key)
    local found
    for i = 1, MAX_CANDIDATES do
        local name = GetMasterLootCandidate(slot, i)
        if name and not ns.IsSecret(name) then
            local member = ns.Resolve(name)
            if member and member.key == key then
                if found then return nil end
                found = i
            end
        end
    end
    return found
end

-- True if the item can be handed out now, else false and what to do about it.
function ns.CanAward(item)
    if pending then return false, "Waiting for the game to hand out the last item." end
    if item.awardedTo then return false, "Given to " .. item.awardedTo .. "." end
    if ns.active == item then return false, "Rolls are still open." end
    if item.manual then return true end
    if not item.slot then return false, "Open the corpse again to give this item out." end
    if not ns.IsMasterLooter() then return false, "You are not the master looter." end
    return true
end

local give

function ns.Award(item, row)
    local ok, why = ns.CanAward(item)
    if not ok then
        ns.Print(why)
        return
    end
    if not row.present then
        ns.Print(row.name .. " can't be matched to one player in the raid. Use \"Give to...\" and pick them.")
        return
    end
    if item.manual then
        finish(item, row)
        return
    end
    give(item, row)
end

-- Only for items on an open corpse.
function ns.CanLootToSelf(item)
    return item.slot ~= nil and ns.CanAward(item)
end

-- Takes an item yourself, to roll it off later.
function ns.LootToSelf(item)
    local me = ns.Me()
    if me and ns.CanLootToSelf(item) then give(item, me, true) end
end

function give(item, row, holding)
    local slot = item.slot
    if ns.ItemID(GetLootSlotLink(slot)) ~= item.id then
        ns.Print("The loot window changed. Open the corpse again.")
        return
    end
    local index = candidateIndex(slot, row.key)
    if not index then
        ns.Print(("The game won't let %s receive %s. They may be too far away, offline, or not there for the kill."):format(row.name, item.link))
        return
    end
    local token = {}
    pending = { item = item, slot = slot, row = row, token = token, hold = holding }
    GiveMasterLoot(slot, index)
    -- Only announce once the item really left the corpse (LOOT_SLOT_CLEARED).
    C_Timer.After(3, function()
        if pending and pending.token == token then
            fail("the game didn't confirm it. Check the corpse before you try again.")
        end
    end)
    ns.Refresh()
end

-- Events ---------------------------------------------------------------------

local rollPattern
local function buildRollPattern()
    -- "%s rolls %d (%d-%d)" in the client's own language
    local p = RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
    p = p:gsub("%%%d%$", "%%")
    p = p:gsub("[%(%)%-%.%+%*%?%[%]%^]", "%%%0")
    p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    return "^" .. p .. "$"
end

local function onSystemMessage(text)
    local item = ns.active
    if not item then return end
    if ns.IsSecret(text) then
        if not item.unreadable then
            item.unreadable = true
            ns.Print("|cffff6060The game is hiding chat from addons right now, so rolls may be missed.|r Roll again after the fight.")
        end
        return
    end
    rollPattern = rollPattern or buildRollPattern()
    local name, roll, low, high = text:match(rollPattern)
    if name then ns.AddRoll(name, tonumber(roll), tonumber(low), tonumber(high)) end
end

local LOOT_ERRORS = {
    ERR_LOOT_MASTER_INV_FULL = "their bags are full.",
    ERR_LOOT_MASTER_UNIQUE_ITEM = "they already have this unique item.",
    ERR_LOOT_MASTER_OTHER = "the game refused it.",
}

local handlers = {}

function handlers.LOOT_OPENED()
    if not ns.IsMasterLooter() then return end
    scan()
    if ns.db.autoOpen then
        for _, item in ipairs(ns.items) do
            if item.slot then
                ns.UI.Show()
                break
            end
        end
    end
    ns.Refresh()
end

function handlers.LOOT_SLOT_CLEARED(slot)
    if pending and pending.slot == slot then
        local p = pending
        pending = nil
        if p.hold then
            hold(p.item)
        else
            finish(p.item, p.row)
        end
        return
    end
    for _, item in ipairs(ns.items) do
        if item.slot == slot then
            item.slot = nil
            item.awardedTo = "someone, outside GoodLoot"
        end
    end
    ns.Refresh()
end

function handlers.LOOT_CLOSED()
    for _, item in ipairs(ns.items) do item.slot = nil end
    ns.Refresh()
end

function handlers.UI_ERROR_MESSAGE(_, msg)
    if not pending or ns.IsSecret(msg) then return end
    for name, why in pairs(LOOT_ERRORS) do
        if _G[name] and msg == _G[name] then
            fail(why)
            return
        end
    end
end

handlers.CHAT_MSG_SYSTEM = onSystemMessage
function handlers.GROUP_ROSTER_UPDATE() ns.Refresh() end
function handlers.PARTY_LOOT_METHOD_CHANGED() ns.Refresh() end

local frame = CreateFrame("Frame")
for event in pairs(handlers) do frame:RegisterEvent(event) end
frame:SetScript("OnEvent", function(_, event, ...)
    if ns.db then handlers[event](...) end
end)

-- The roll window players get when the master looter starts a roll, styled like the game's
-- own need/greed window. It works between players who have GoodLoot. Gargul users get
-- their own window (see Gargul.lua); everyone else has chat.
local _, ns = ...

local PREFIX = "GoodLoot"
local MAX_MESSAGE = 255
local TOAST = "Interface\\LootFrame\\LootToast"

-- Messages, sent to the group:
--   S;seconds;offSpec;mode;gargul;link   a roll starts. mode: O open, R reserved, T tie
--                                 gargul: 1 if Gargul users were told too, else 0
--   N;name,name,...               who may roll, for R and T; several if they don't fit in one
--   C                             rolls are closed

-- Sending --------------------------------------------------------------------

local function send(msg)
    if IsInGroup() and #msg <= MAX_MESSAGE then
        C_ChatInfo.SendAddonMessage(PREFIX, msg, IsInRaid() and "RAID" or "PARTY")
    end
end

function ns.SendRollStart(item, mode, rows)
    local gargul = ns.GargulStart(item, mode, rows)
    send(("S;%d;%d;%s;%d;%s"):format(ns.db.seconds, ns.db.offSpec, mode, gargul and 1 or 0, item.link))
    if mode == "O" then return end
    local line = "N;"
    for _, row in ipairs(rows) do
        if #line + #row.name + 1 > MAX_MESSAGE then
            send(line)
            line = "N;"
        end
        line = line .. row.name .. ","
    end
    send(line)
end

-- left: seconds the roll still had to go
function ns.SendRollEnd(left)
    ns.GargulStop(left)
    send("C")
end

-- The window -----------------------------------------------------------------

local popup

local function tooltip(owner, text)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(text)
    GameTooltip:Show()
end

local function hideTooltip()
    GameTooltip:Hide()
end

local function iconButton(art, size, x, onClick)
    local b = CreateFrame("Button", nil, popup)
    b:SetSize(size, size)
    b:SetPoint("LEFT", x, 4)
    local path = "Interface\\Buttons\\UI-GroupLoot-" .. art
    b:SetNormalTexture(path .. "-Up")
    b:SetPushedTexture(path .. "-Down")
    b:SetHighlightTexture(path .. "-Highlight", "ADD")
    b:SetScript("OnClick", function()
        popup:Hide()
        hideTooltip()
        onClick()
    end)
    b:SetScript("OnEnter", function(self) tooltip(self, self.tip) end)
    b:SetScript("OnLeave", hideTooltip)
    return b
end

local function build()
    popup = CreateFrame("Frame", nil, UIParent)
    ns.UI.popup = popup
    popup:SetSize(277, 67)
    popup:SetFrameStrata("DIALOG")
    ns.UI.Movable(popup, "popupPosition", -180)

    local background = popup:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetTexture(TOAST)
    background:SetTexCoord(0.28222656, 0.55273438, 0.30859375, 0.57031250)
    local border = popup:CreateTexture(nil, "BORDER")
    border:SetSize(286, 76)
    border:SetPoint("CENTER")
    border:SetTexture(TOAST)
    border:SetTexCoord(0.00097656, 0.28027344, 0.43750000, 0.73437500)

    local item = CreateFrame("Button", nil, popup)
    item:SetSize(34, 34)
    item:SetPoint("TOPLEFT", 10, -11)
    popup.icon = item:CreateTexture(nil, "ARTWORK")
    popup.icon:SetAllPoints()
    item:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(popup.link)
        GameTooltip:Show()
    end)
    item:SetScript("OnLeave", hideTooltip)
    item:SetScript("OnClick", function()
        if IsModifiedClick() then HandleModifiedItemClick(popup.link) end
    end)

    local function line(font, y)
        local t = popup:CreateFontString(nil, "ARTWORK", font)
        t:SetPoint("TOPLEFT", 52, y)
        t:SetWidth(122)
        t:SetJustifyH("LEFT")
        t:SetWordWrap(false)
        return t
    end
    popup.name = line("GameFontNormal", -13)
    popup.note = line("GameFontHighlightSmall", -30)

    popup.need = iconButton("Dice", 30, 178, function() RandomRoll(1, 100) end)
    popup.greed = iconButton("Coin", 30, 210, function() RandomRoll(1, popup.offSpec) end)
    popup.pass = iconButton("Pass", 24, 243, function() end)
    popup.pass.tip = PASS or "Pass"

    local bar = CreateFrame("StatusBar", nil, popup)
    bar:SetSize(261, 7)
    bar:SetPoint("BOTTOM", 0, 8)
    bar:SetStatusBarTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar")
    bar:SetStatusBarColor(1, 1, 0)
    popup.bar = bar
    popup:SetScript("OnUpdate", function(self)
        local left = self.endsAt - GetTime()
        if left <= 0 then
            self:Hide()
        else
            bar:SetValue(left)
        end
    end)
    popup:Hide()
end

local NOTE = { O = "Open roll", R = "|cff4db8ffYou reserved this|r", T = "|cffd8b84aTie: roll again|r" }

local function show(roll)
    if not popup then build() end
    popup.link, popup.offSpec, popup.endsAt = roll.link, roll.offSpec, roll.endsAt
    local _, _, _, _, icon = C_Item.GetItemInfoInstant(ns.ItemID(roll.link))
    popup.icon:SetTexture(icon)
    popup.name:SetText((roll.link:gsub("|H.-|h%[(.-)%]|h", "%1")))
    popup.note:SetText(NOTE[roll.mode])
    -- Reserves and ties are rolled with a plain /roll.
    popup.need.tip = roll.mode == "O" and "Main spec (/roll)" or "Roll (/roll)"
    popup.greed.tip = ("Off spec (/roll %d)"):format(roll.offSpec)
    popup.greed:SetShown(roll.mode == "O")
    popup.bar:SetMinMaxValues(0, roll.seconds)
    popup.bar:SetValue(math.max(0, roll.endsAt - GetTime()))
    popup:Show()
end

-- Receiving ------------------------------------------------------------------

-- Only the master looter, the leader and assistants can put a window on your screen.
local function mayStartRolls(key)
    local method, partyID, raidID = C_PartyInfo.GetLootMethod()
    local looter
    if method == 2 then -- Enum.LootMethod.Masterlooter
        if IsInRaid() then
            looter = raidID and "raid" .. raidID
        elseif partyID then
            looter = partyID == 0 and "player" or "party" .. partyID
        end
    end
    local function check(unit)
        local name = ns.UnitFullName(unit)
        return name and ns.Key(name) == key
            and (UnitIsGroupLeader(unit) or UnitIsGroupAssistant(unit) or looter and UnitIsUnit(unit, looter))
    end
    if check("player") then return true end
    local prefix = IsInRaid() and "raid" or "party"
    for i = 1, GetNumGroupMembers() do
        if check(prefix .. i) then return true end
    end
    return false
end

local current -- the roll that was announced: { from, mode, link, seconds, offSpec, endsAt }

local function onMessage(text, sender)
    if ns.IsSecret(text) or ns.IsSecret(sender) then return end
    local member = ns.Resolve(sender)
    if not member or not mayStartRolls(member.key) then return end

    if text == "C" then
        if current and current.from == member.key then
            current = nil
            if popup then popup:Hide() end
        end
        return
    end

    local seconds, offSpec, mode, gargul, link = text:match("^S;(%d+);(%d+);([ORT]);([01]);(.+)$")
    if seconds then
        seconds, offSpec = tonumber(seconds), tonumber(offSpec)
        if not ns.ItemID(link) or seconds < 5 or seconds > 120 or offSpec ~= 50 and offSpec ~= 99 then return end
        if popup then popup:Hide() end
        -- Gargul is opening its own window for you; one is enough.
        if gargul == "1" and ns.HasGargul() then
            current = nil
            return
        end
        current = { from = member.key, mode = mode, link = link, seconds = seconds, offSpec = offSpec, endsAt = GetTime() + seconds }
        if mode == "O" and ns.db.popup then show(current) end
        return
    end

    local list = text:match("^N;(.+)$")
    if not list or not current or current.from ~= member.key or not ns.db.popup then return end
    local me = ns.Me()
    for name in list:gmatch("[^,]+") do
        if me and ns.Key(name) == me.key then show(current) end
    end
end

C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
local frame = CreateFrame("Frame")
frame:RegisterEvent("CHAT_MSG_ADDON")
frame:SetScript("OnEvent", function(_, _, prefix, text, _, sender)
    if ns.db and prefix == PREFIX then onMessage(text, sender) end
end)

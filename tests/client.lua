-- A fake game client: just enough API to drive the addon.
NOW, SENT, PRINTED, GIVEN, SECRETS = 1000, {}, {}, {}, {}
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
date = os.date
print = function(s) table.insert(PRINTED, s) end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, s) table.insert(PRINTED, s) end }
SlashCmdList = {}
RANDOM_ROLL_RESULT = "%s rolls %d (%d-%d)"
ERR_LOOT_MASTER_INV_FULL = "That player's inventory is full"
RAID_CLASS_COLORS = {}
Enum = { CompressionMethod = { Deflate = 0, Zlib = 1 } }
C_EncodingUtil = {
    DecodeBase64 = function(s) return py_b64(s) end,
    DecompressString = function(s, m) assert(m == 1, "must be zlib"); return py_inflate(s) end,
    CompressString = function(s, m) assert(m == 0, "must be raw deflate"); return py_deflate(s) end,
    DeserializeJSON = function(s) return py_json(s) end,
}
GetTime = function() return NOW end
GetServerTime = function() return 1800000000 + NOW end
GetRealmName = function() return "Classic Beta PvP" end
issecretvalue = function(v) return SECRETS[v] == true end

RAID = { { "Setback", "Dehaan", "WARRIOR" }, { "Cline", "Gloomhaunt", "WARRIOR" }, { "Ada", "Vale", "MAGE" },
    { "Savage", "Randy", "ROGUE" }, { "Dup", "One", "DRUID" }, { "Dup", "Two", "DRUID" }, { "\195\137lan", "Vital", "DRUID" } }
TRADER = nil
local function unit(u) if u == "NPC" then return TRADER end; return u == "player" and RAID[1] or RAID[tonumber(u:match("raid(%d+)"))] end
UnitName = function(u) local p = unit(u); if p then return p[1], p[2] end end
UnitClass = function(u) local p = unit(u); if p then return p[3], p[3] end end
UnitIsUnit = function(a, b) return unit(a) == unit(b) end
INGROUP, LEAD = true, true
IsInGroup = function() return INGROUP end
IsInRaid = function() return INGROUP end
GetNumGroupMembers = function() return INGROUP and #RAID or 0 end
LEADER = 1
UnitIsGroupLeader = function(u) return LEAD and unit(u) == RAID[LEADER] end
UnitIsGroupAssistant = function() return false end
METHOD = 2
C_PartyInfo = { GetLootMethod = function() return METHOD, 0, 1 end }
C_ChatInfo = { SendChatMessage = function(m, c) assert(#m <= 255, "too long: " .. #m); table.insert(SENT, c .. ": " .. m) end,
    InChatMessagingLockdown = function() return false end,
    RegisterAddonMessagePrefix = function() end,
    -- The game echoes your own group messages back to you.
    SendAddonMessage = function(p, m, c) assert(#m <= 255, "too long: " .. #m); assert(not m:find("%z"), "zero byte"); if p == "GargulComm2" then GARGUL(m) else table.insert(ADDON, m) end; EVENT("CHAT_MSG_ADDON", p, m, c, "Setback-Dehaan") end }
ADDON, ROLLED = {}, {}
-- Joins and decodes what Gargul users would receive.
TOGARGUL, GARGULON = {}, false
C_AddOns = { IsAddOnLoaded = function(name) return name == "Gargul" and GARGULON end }
local spool
function GARGUL(m)
    local mark, rest = m:match("^([\1-\9])(.*)$")
    if mark == "\1" then spool = rest; return
    elseif mark == "\2" then spool = spool .. rest; return
    elseif mark == "\3" then m = spool .. rest
    elseif mark == "\4" then m = rest end
    table.insert(TOGARGUL, py_gargul(m))
end
RandomRoll = function(low, high) table.insert(ROLLED, low .. "-" .. high) end

function LINK(id) return ("|cnIQ4:|Hitem:%d::::::::60:::::|h[Item %d]|h|r"):format(id, id) end
CORPSE = {}
GetNumLootItems = function() return #CORPSE end
GetLootSlotLink = function(i) local s = CORPSE[i]; return s and s.id and LINK(s.id) or nil end
GetLootSlotType = function(i) return CORPSE[i].id and 1 or 2 end
GetLootSlotInfo = function(i) return 1, "x", 1, nil, CORPSE[i].q or 4, false end
GetLootSourceInfo = function() return CORPSE.guid, 1 end
GetLootThreshold = function() return 2 end
CANDIDATES = nil -- order differs from the raid order
GetMasterLootCandidate = function(_, i) return CANDIDATES[i] end
GiveMasterLoot = function(slot, i) table.insert(GIVEN, { slot, CANDIDATES[i] }) end
C_Item = { GetItemInfoInstant = function(id) return id, "", "", "", 1 end, GetItemQualityByID = function() return 4 end }

-- Bags and trading. BAG[slot] = { id, guid, left (trade timer), bound, count }
BAG, CURSOR, TRADE, REFUSE = {}, nil, {}, false
NUM_BAG_SLOTS = 4
ERR_TRADE_COMPLETE = "Trade complete."
BIND_TRADE_TIME_REMAINING = "You may trade this item with players that were also eligible to loot this item for the next %s."
Enum.TooltipDataLineType = { TradeTimeRemaining = 36 }
ItemLocation = { CreateFromBagAndSlot = function(_, b, s) return { b, s } end }
C_Item.GetItemGUID = function(l) return BAG[l[2]].guid end
C_Container = {
    GetContainerNumSlots = function(b) return b == 0 and 20 or 0 end,
    GetContainerItemInfo = function(_, s)
        local i = BAG[s]
        return i and { itemID = i.id, hyperlink = LINK(i.id), isBound = i.bound ~= false, stackCount = i.count or 1 } or nil
    end,
    PickupContainerItem = function(_, s) CURSOR = BAG[s] end,
}
C_TooltipInfo = { GetBagItem = function(_, s)
    local lines = { { type = 22, leftText = "Item" }, { type = 20, leftText = "Soulbound" } }
    if BAG[s].left then table.insert(lines, { type = 0, leftText = BIND_TRADE_TIME_REMAINING:format(BAG[s].left) }) end
    return { lines = lines }
end }
CursorHasItem = function() return CURSOR ~= nil end
ClearCursor = function() CURSOR = nil end
GetTradePlayerItemLink = function(i) return TRADE[i] and LINK(TRADE[i].id) end
ClickTradeButton = function(i)
    if REFUSE then return end
    assert(not TRADE[i], "slot in use"); TRADE[i], CURSOR = CURSOR, nil
end
function OPENTRADE(p) TRADER, TRADE = p, {}; EVENT("TRADE_SHOW") end
function ENDTRADE(done)
    EVENT("TRADE_CLOSED")
    if done then
        for s = 20, 1, -1 do for _, t in pairs(TRADE) do if BAG[s] == t then BAG[s] = nil end end end
        EVENT("UI_INFO_MESSAGE", 1, ERR_TRADE_COMPLETE); EVENT("BAG_UPDATE_DELAYED")
    end
    WAIT(5)
end
IsModifiedClick = function() return false end

local timers = {}
C_Timer = {
    After = function(s, fn) table.insert(timers, { at = NOW + s, fn = fn }) end,
    NewTicker = function(s, fn) local t = { at = NOW + s, every = s, fn = fn }; t.Cancel = function() t.dead = true end; table.insert(timers, t); return t end,
}
function WAIT(seconds)
    local stop = NOW + seconds
    while NOW < stop do
        NOW = NOW + 0.25
        for i = #timers, 1, -1 do
            local t = timers[i]
            if not t.dead and NOW >= t.at then
                if t.every then t.at = NOW + t.every else t.dead = true end
                t.fn()
            end
            if t.dead then table.remove(timers, i) end
        end
    end
end

-- Frames: known methods only, so a typo in a method name fails the test.
local FRAMES = {}
local METHODS = {}
for m in ([[SetSize SetWidth SetHeight SetPoint SetAllPoints SetBackdrop SetBackdropColor SetBackdropBorderColor SetJustifyH SetJustifyV
SetWordWrap SetMovable SetClampedToScreen EnableMouse RegisterForDrag StartMoving StopMovingOrSizing SetFrameStrata SetScrollChild
SetTexture SetDesaturated SetAlpha SetMultiLine SetAutoFocus SetMaxLetters SetFontObject SetFocus ClearFocus SetOwner SetHyperlink RegisterForClicks
SetHitRectInsets SetMinMaxValues SetValueStep SetObeyStepOnDrag
SetTexCoord SetNormalTexture SetPushedTexture SetHighlightTexture SetStatusBarTexture SetStatusBarColor]]):gmatch("%S+") do
    METHODS[m] = function() end
end
function METHODS:SetText(t) assert(t ~= nil, "nil text"); self.text = t end
function METHODS:GetText() return self.text or "" end
function METHODS:Show() self.shown = true end
function METHODS:Hide() self.shown = false end
function METHODS:SetShown(v) assert(type(v) == "boolean"); self.shown = v end
function METHODS:IsShown() return self.shown end
function METHODS:Enable() self.enabled = true end
function METHODS:Disable() self.enabled = false end
function METHODS:SetEnabled(v) assert(type(v) == "boolean", "SetEnabled needs a boolean"); self.enabled = v end
function METHODS:SetChecked(v) assert(type(v) == "boolean"); self.checked = v end
function METHODS:GetStringWidth() return 50 end
function METHODS:SetValue(v, byUser)
    if v == self.value then return end
    self.value = v
    if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, v, byUser or false) end
end
function METHODS:SetScript(e, fn) self.scripts[e] = fn end
function METHODS:RegisterEvent(e) self.events[e] = true end
function METHODS:UnregisterEvent(e) self.events[e] = nil end
local function new() return setmetatable({ scripts = {}, events = {}, shown = true, enabled = true }, { __index = METHODS }) end
METHODS.CreateFontString, METHODS.CreateTexture = new, new
CreateFrame = function() local f = new(); table.insert(FRAMES, f); return f end
UIParent, GameTooltip = new(), new()
function EVENT(e, ...) for _, f in ipairs(FRAMES) do if f.events[e] then f.scripts.OnEvent(f, e, ...) end end end
function BUTTON(prefix)
    for _, f in ipairs(FRAMES) do
        if f.scripts.OnClick and type(f.text) == "string" and f.text:sub(1, #prefix) == prefix then return f end
    end
end
function RIGHTCLICK(prefix) local b = assert(BUTTON(prefix)); b.scripts.OnClick(b, "RightButton") end
function CLICK(prefix) local b = assert(BUTTON(prefix), "no button " .. prefix); assert(b.enabled, prefix .. " is disabled"); b.scripts.OnClick(b) end
MENU = nil
MenuUtil = { CreateContextMenu = function(_, build)
    MENU = {}
    local node = {}
    function node:CreateTitle() end
    function node:CreateButton(text, fn) if fn then MENU[text] = fn end; return node end
    build(nil, node)
end }

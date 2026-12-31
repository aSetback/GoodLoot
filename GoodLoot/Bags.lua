-- Items in your bags: finding the ones that can still be traded, and trading them to their winners.
local _, ns = ...

local TRADE_SLOTS = 6 -- the seventh is "will not be traded"
local DAY = 24 * 60 * 60

-- Every item you hold for the raid has an entry in ns.db.held:
-- { link, at, guid, to = { key, name } }   guid once seen in your bags, to once somebody won it
-- ns.db.mine holds the ones you won yourself, so they aren't offered again: { id, at, guid }

-- Reading the bags -----------------------------------------------------------

local before, after
local function timerLine(line)
    local text = line.leftText
    if ns.IsSecret(text) or type(text) ~= "string" then return false end
    if not before and BIND_TRADE_TIME_REMAINING then
        -- "You may trade this item with ... for the next %s."
        before, after = BIND_TRADE_TIME_REMAINING:match("^(.-)%%[%d%$]*s(.*)$")
    end
    local left
    if before and before ~= "" then
        local _, stop = text:find(before, 1, true)
        if stop then
            left = text:sub(stop + 1)
            if after ~= "" and left:sub(-#after) == after then left = left:sub(1, -#after - 1) end
        end
    end
    local types = Enum.TooltipDataLineType
    if left or (types and types.TradeTimeRemaining and line.type == types.TradeTimeRemaining) then
        return true, left
    end
    return false
end

-- Whether a bound item can still be traded, and the time left as the game words it.
local function tradeTimer(bag, slot)
    local data = C_TooltipInfo.GetBagItem(bag, slot)
    for _, line in ipairs(data and data.lines or {}) do
        local found, left = timerLine(line)
        if found then return true, left end
    end
    return false
end

local function readBags()
    local list = {}
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.hyperlink then
                local found = {
                    bag = bag, slot = slot, id = info.itemID, link = info.hyperlink, bound = info.isBound,
                    count = info.stackCount, guid = C_Item.GetItemGUID(ItemLocation:CreateFromBagAndSlot(bag, slot)),
                }
                if found.bound then found.timer, found.left = tradeTimer(bag, slot) end
                table.insert(list, found)
            end
        end
    end
    return list
end

local bags, bagsAt, claimed = {}, nil, {}

-- Reads the bags and works out which bag item belongs to which entry.
local function sync()
    bags, bagsAt, claimed = readBags(), GetTime(), {}
    local byGuid, waiting = {}, {}
    for _, found in ipairs(bags) do byGuid[found.guid] = found end
    for i = #ns.db.mine, 1, -1 do
        if GetServerTime() - ns.db.mine[i].at > DAY then table.remove(ns.db.mine, i) end
    end
    local function claim(entries)
        for _, entry in ipairs(entries) do
            local found = entry.guid and byGuid[entry.guid]
            if found and not claimed[found.guid] then
                claimed[found.guid] = entry
            else
                table.insert(waiting, entry)
            end
        end
    end
    claim(ns.db.held)
    claim(ns.db.mine)
    -- Not seen before: any copy that is still tradeable will do.
    for _, entry in ipairs(waiting) do
        local id = entry.id or ns.ItemID(entry.link)
        for _, found in ipairs(bags) do
            if found.id == id and not claimed[found.guid] and (found.timer or not found.bound) then
                claimed[found.guid], entry.guid = entry, found.guid
                break
            end
        end
    end
end

local function bagItem(entry)
    for _, found in ipairs(bags) do
        if claimed[found.guid] == entry then return found end
    end
end

-- For the item list; the bags are read again at most every 15 seconds unless they change.
function ns.BagItem(item)
    if not bagsAt or GetTime() - bagsAt > 15 then sync() end
    return bagItem(item.held)
end

local UNIT = { d = DAY, h = 3600, m = 60, s = 1 }

-- "1 hour 52 min" in seconds; nil if it can't be read.
local function seconds(text)
    local total
    for number, unit in (text or ""):lower():gmatch("(%d+)%s*|?4?(%a)") do
        if UNIT[unit] then total = (total or 0) + number * UNIT[unit] end
    end
    return total
end

-- The least time left to trade first, then everything without a timer.
-- While a corpse is open its items stay on top, in place even once handed out.
function ns.SortItems()
    local group, left, order, open = {}, {}, {}, false
    for _, item in ipairs(ns.items) do open = open or item.slot ~= nil end
    for i, item in ipairs(ns.items) do
        local found = not item.slot and item.held and ns.BagItem(item)
        left[item] = found and found.timer and (seconds(found.left) or DAY) or 0
        group[item] = open and not item.held and 1 or found and found.timer and 2 or 3
        order[item] = i
    end
    table.sort(ns.items, function(a, b)
        if group[a] ~= group[b] then return group[a] < group[b] end
        if left[a] ~= left[b] then return left[a] < left[b] end
        return order[a] < order[b]
    end)
end

-- Puts everything in your bags that still has a trade timer in the list.
function ns.AddBagItems()
    sync()
    local added, mine, new = 0, 0, {}
    for _, found in ipairs(bags) do
        if found.timer then
            local entry = claimed[found.guid]
            if not entry then
                local item = ns.AddHeld(found.link)
                item.held.guid = found.guid
                claimed[found.guid] = item.held
                new[item] = true
                added = added + 1
            elseif entry.id then
                mine = mine + 1
            end
        end
    end
    ns.SortItems()
    if not ns.active then
        for _, item in ipairs(ns.items) do
            if new[item] then
                ns.selected = item
                break
            end
        end
    end
    local msg = added > 0 and ("Added %d item%s from your bags."):format(added, added == 1 and "" or "s")
        or "Nothing new in your bags has a trade timer."
    if mine > 0 then msg = msg .. (" Left out %d you won yourself."):format(mine) end
    ns.Print(msg)
    ns.Refresh()
end

-- Remembers an item you won, so AddBagItems leaves it out.
function ns.KeepMine(item)
    table.insert(ns.db.mine, { id = item.id, at = GetServerTime(), guid = item.held and item.held.guid })
    bagsAt = nil
end

-- Trading --------------------------------------------------------------------

local trade -- { key, name, open, queue, used, owed, ticker }

local function stopPlacing()
    if trade and trade.ticker then
        trade.ticker:Cancel()
        trade.ticker = nil
    end
end

local function freeSlot()
    for slot = 1, TRADE_SLOTS do
        if not trade.used[slot] and not GetTradePlayerItemLink(slot) then return slot end
    end
end

-- One item at a time, so the game can keep up.
local function placeNext()
    local entry = trade.queue[1]
    if not entry then
        stopPlacing()
        return
    end
    if CursorHasItem() then return end -- you're holding something; wait
    local slot = freeSlot()
    if not slot then
        ns.Print(("The trade window is full. Trade %s again for the other %d."):format(trade.name, #trade.queue))
        stopPlacing()
        return
    end
    sync()
    local found = bagItem(entry)
    local problem
    if not found then
        problem = "it isn't in your bags."
    elseif found.count > 1 then
        problem = "it's part of a stack. Split it and add it by hand."
    else
        C_Container.PickupContainerItem(found.bag, found.slot)
        if CursorHasItem() then
            ClickTradeButton(slot)
            if not CursorHasItem() then
                trade.used[slot] = true
                table.remove(trade.queue, 1)
                trade.tries = 0
                return
            end
            ClearCursor()
        end
        trade.tries = trade.tries + 1
        if trade.tries < 5 then return end
        problem = "the game refused it. They may not be eligible, or the trade timer ran out."
    end
    trade.tries = 0
    table.remove(trade.queue, 1)
    ns.Print(("|cffff6060Couldn't add %s to the trade:|r %s"):format(entry.link, problem))
end

local handlers = {}

function handlers.TRADE_SHOW()
    stopPlacing()
    trade = nil
    local name = ns.UnitFullName("NPC")
    if not name then return end
    local member = ns.Resolve(name)
    local key = member and member.key or ns.Key(name)
    sync()
    local queue, owed = {}, {}
    for _, entry in ipairs(ns.db.held) do
        if entry.to and entry.to.key == key then
            table.insert(queue, entry)
            table.insert(owed, { entry = entry, guid = bagItem(entry) and entry.guid })
        end
    end
    if not queue[1] then return end
    trade = { name = member and member.name or name, queue = queue, owed = owed, used = {}, tries = 0 }
    trade.ticker = C_Timer.NewTicker(0.2, placeNext)
end

-- Fires before the "Trade complete" message, so keep what was owed.
function handlers.TRADE_CLOSED()
    stopPlacing()
end

-- Whatever left your bags in a completed trade has been handed over.
local function settle(done)
    sync()
    local inBags = {}
    for _, found in ipairs(bags) do inBags[found.guid] = true end
    for _, o in ipairs(done.owed) do
        if o.guid and not o.settled and not inBags[o.guid] then
            o.settled = true
            ns.Handed(o.entry)
            ns.Print(("Traded %s to %s."):format(o.entry.link, done.name))
        end
    end
    ns.Refresh()
end

function handlers.UI_INFO_MESSAGE(_, msg)
    if not trade or ns.IsSecret(msg) or msg ~= ERR_TRADE_COMPLETE then return end
    local done = trade
    trade = nil
    if done.ticker then done.ticker:Cancel() end
    -- The bags can update a little after the message.
    C_Timer.After(1, function() settle(done) end)
    C_Timer.After(4, function() settle(done) end)
end

function handlers.BAG_UPDATE_DELAYED()
    bagsAt = nil
    ns.Refresh()
end

local frame = CreateFrame("Frame")
for event in pairs(handlers) do frame:RegisterEvent(event) end
frame:SetScript("OnEvent", function(_, event, ...)
    if ns.db then handlers[event](...) end
end)

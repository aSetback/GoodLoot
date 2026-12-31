-- One window: items on the left, reservers and rolls for the chosen item on the right.
local _, ns = ...

local UI = {}
ns.UI = UI

local WHITE = "Interface\\Buttons\\WHITE8X8"
local WIDTH, HEIGHT = 600, 400
local LEFT_W = 236
local ITEM_H, ROW_H = 38, 22

local frame, importFrame, settingsFrame
local itemRows, rollRows = {}, {}
local confirmKey, confirmAt -- the award button needs a second click
local selfItem, selfAt      -- so does looting a reserved item to yourself

local KIND_COLOR = {
    SR = "ff4db8ff", MS = "ff5fd35f", OS = "ffd8b84a", ["?"] = "ffff6060", Pick = "ffcccccc",
}

-- Building blocks ------------------------------------------------------------

local function panel(parent, r, g, b, a, ftype)
    local f = CreateFrame(ftype or "Frame", nil, parent, "BackdropTemplate")
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    f:SetBackdropColor(r, g, b, a)
    f:SetBackdropBorderColor(0.25, 0.25, 0.28, 1)
    return f
end

local function label(parent, font, justify)
    local t = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    t:SetJustifyH(justify or "LEFT")
    t:SetWordWrap(false)
    return t
end

local function button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 24)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function scrollArea(parent, width)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(width, 1)
    scroll:SetScrollChild(child)
    return scroll, child
end

local function movable(f, key, defaultY)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relative, x, y = self:GetPoint(1)
        ns.db[key] = { point, relative, x, y }
    end)
    local pos = ns.db[key]
    if pos then
        f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        f:SetPoint("CENTER", 0, defaultY or 0)
    end
end
UI.Movable = movable

local function showLink(owner, link)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(link)
    GameTooltip:Show()
end

local function hideTooltip()
    GameTooltip:Hide()
end

-- A menu of everyone in the group; in a raid they are sorted under their class.
local function playerMenu(owner, title, onPick)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(title)
        local members = {}
        for _, m in ipairs(ns.Roster()) do table.insert(members, m) end
        table.sort(members, function(a, b)
            if (a.class or "") ~= (b.class or "") then return (a.class or "") < (b.class or "") end
            return a.key < b.key
        end)
        local parent, class = root, nil
        for _, m in ipairs(members) do
            if IsInRaid() and m.class ~= class then
                class = m.class
                local name = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class or ""] or class or "?"
                parent = root:CreateButton(ns.ColorName(name, class))
            end
            parent:CreateButton(ns.ColorName(m.name, m.class), function() onPick(m) end)
        end
    end)
end

-- See, change, post or reset the +1s.
local function plusMenu(owner)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        local list = ns.PlusOneList()
        root:CreateTitle(list[1] and "+1s this raid" or "Nobody has a +1")
        for _, p in ipairs(list) do
            local player = root:CreateButton(("%s +%d"):format(p.name, p.count))
            player:CreateButton("Add one to " .. p.name, function() ns.AddPlusOne(p.key, p.name, 1) end)
            player:CreateButton("Take one from " .. p.name, function() ns.AddPlusOne(p.key, p.name, -1) end)
        end
        root:CreateButton("Add a +1 to...", function()
            -- Next frame, so this menu has closed first.
            C_Timer.After(0, function()
                playerMenu(owner, "Add a +1 to...", function(m) ns.AddPlusOne(m.key, m.name, 1) end)
            end)
        end)
        if list[1] then
            root:CreateButton("Post to raid", ns.SayPlusOnes)
            root:CreateButton("Reset all"):CreateButton("Yes, reset all +1s", ns.ResetPlusOnes)
        end
    end)
end

-- Actions --------------------------------------------------------------------

local function resetConfirm()
    confirmKey, confirmAt = nil, nil
    selfItem, selfAt = nil, nil
end

local function onAward()
    local item = ns.selected
    local row = item and ns.Chosen(item)
    if not row then return end
    -- Ask again, and ignore a double-click on the first press.
    if confirmKey ~= row.key or GetTime() - confirmAt > 5 then
        confirmKey, confirmAt = row.key, GetTime()
        C_Timer.After(5.1, ns.Refresh)
        ns.Refresh()
        return
    end
    if GetTime() - confirmAt < 0.4 then return end
    resetConfirm()
    ns.Award(item, row)
end

local function onLootToSelf()
    local item = ns.selected
    if not item then return end
    if ns.ReservesFor(item.id)[1] then
        if selfItem ~= item or GetTime() - selfAt > 5 then
            resetConfirm()
            selfItem, selfAt = item, GetTime()
            C_Timer.After(5.1, ns.Refresh)
            ns.Refresh()
            return
        end
        if GetTime() - selfAt < 0.4 then return end
    end
    resetConfirm()
    ns.LootToSelf(item)
end

local function onRoll()
    resetConfirm()
    local item = ns.selected
    if not item then return end
    if ns.active == item then
        ns.EndRoll()
    else
        ns.StartRoll(item)
    end
end

local function pickDisenchanter(owner, onPick)
    playerMenu(owner, "Who disenchants?", function(member)
        ns.SetDisenchanter(member)
        if onPick then onPick() end
    end)
end

-- Sets the item to go to the disenchanter; the award button then asks to confirm.
local function onDisenchant(self, mouse)
    if mouse == "RightButton" then
        pickDisenchanter(self)
        return
    end
    local item = ns.selected
    if not item then return end
    local function choose()
        if not ns.CanAward(item) then return end
        resetConfirm()
        item.forDE, item.pick = true, nil
        if ns.selected == item then
            confirmKey, confirmAt = ns.Chosen(item).key, GetTime()
            C_Timer.After(5.1, ns.Refresh)
        end
        ns.Refresh()
    end
    if ns.Disenchanter() then
        choose()
    else
        pickDisenchanter(self, choose)
    end
end

local function onGiveTo(self)
    local item = ns.selected
    if not item then return end
    playerMenu(self, "Give to...", function(member)
        resetConfirm()
        item.picked, item.pick, item.forDE = member, member.key, nil
        ns.Refresh()
    end)
end

-- Rows -----------------------------------------------------------------------

local function itemRow(i)
    local row = itemRows[i]
    if row then return row end
    row = panel(frame.items, 0.1, 0.1, 0.12, 1, "Button")
    row:SetSize(LEFT_W - 30, ITEM_H - 3)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ITEM_H)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT", 4, 0)
    row.name = label(row)
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 0)
    row.name:SetPoint("RIGHT", -18, 0)
    row.note = label(row, "GameFontDisableSmall")
    row.note:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, 0)
    row.note:SetPoint("RIGHT", -18, 0)
    row.remove = CreateFrame("Button", nil, row)
    row.remove:SetSize(16, 16)
    row.remove:SetPoint("RIGHT", -2, 0)
    row.remove.text = label(row.remove, "GameFontDisable", "CENTER")
    row.remove.text:SetAllPoints()
    row.remove.text:SetText("x")
    row.remove:SetScript("OnClick", function() ns.RemoveItem(row.item) end)
    row:SetScript("OnClick", function(self)
        if IsModifiedClick() then
            HandleModifiedItemClick(self.item.link)
            return
        end
        resetConfirm()
        ns.selected = self.item
        ns.Refresh()
    end)
    row:SetScript("OnEnter", function(self) showLink(self, self.item.link) end)
    row:SetScript("OnLeave", hideTooltip)
    itemRows[i] = row
    return row
end

local function rollRow(i)
    local row = rollRows[i]
    if row then return row end
    row = panel(frame.rolls, 0.1, 0.1, 0.12, 1, "Button")
    row:SetSize(WIDTH - LEFT_W - 62, ROW_H - 2)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row.kind = label(row)
    row.kind:SetPoint("LEFT", 6, 0)
    row.kind:SetWidth(34)
    row.name = label(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", 42, 0)
    row.name:SetPoint("RIGHT", -110, 0)
    row.roll = label(row, "GameFontHighlight", "RIGHT")
    row.roll:SetPoint("RIGHT", -8, 0)
    row:SetScript("OnClick", function(self)
        local c = self.candidate
        if c.listed and not c.present then
            playerMenu(self, "Who is " .. c.listed .. "?", function(member) ns.LinkReserve(c.listed, member) end)
            return
        end
        resetConfirm()
        ns.selected.pick, ns.selected.forDE = c.key, nil
        ns.Refresh()
    end)
    rollRows[i] = row
    return row
end

local function itemNote(item)
    if item.awardedTo then
        return item.held and ("|cffd8b84aTrade to %s|r"):format(item.awardedTo) or "Given to " .. item.awardedTo
    end
    if ns.active == item then
        return ("|cff5fd35fRolling, %d sec|r"):format(math.max(0, math.ceil(item.endsAt - GetTime())))
    end
    local count = #ns.ReservesFor(item.id)
    if item.held then
        local found, text = ns.BagItem(item), "In your bags"
        if not found then
            text = "Not in your bags"
        elseif found.left then
            text = found.left .. " to trade"
        elseif found.bound and not found.timer then
            text = "|cffff6060Can't be traded any more|r"
        end
        if count > 0 then text = ("|c%s%d reserved|r, "):format(KIND_COLOR.SR, count) .. text end
        return text .. (item.state == "done" and ", rolled" or "")
    end
    local note = count > 0 and ("|c%s%d reserved|r"):format(KIND_COLOR.SR, count) or "Not reserved"
    if item.state == "done" then note = note .. ", rolled" end
    if not item.slot then note = note .. ", corpse closed" end
    return note
end

-- Refresh --------------------------------------------------------------------

local function refreshHeader()
    local res = ns.db.reserves
    if not res then
        frame.status:SetText("No reserves imported")
        return
    end
    local hours = (GetServerTime() - res.importedAt) / 3600
    local age = hours < 1 and "just now" or hours < 48 and ("%d hours ago"):format(hours) or ("%d days ago"):format(hours / 24)
    if hours >= 12 then age = "|cffff6060" .. age .. "|r" end
    frame.status:SetText(("%d players, %d reserves, imported %s"):format(#res.players, res.count, age))
end

local function refreshItems()
    ns.SortItems()
    for i, item in ipairs(ns.items) do
        local row = itemRow(i)
        row.item = item
        row.icon:SetTexture(item.icon)
        local finished = item.awardedTo ~= nil and not item.held
        row.icon:SetDesaturated(finished)
        row.name:SetText((item.link:gsub("|H.-|h%[(.-)%]|h", "%1")))
        row.note:SetText(itemNote(item))
        row:SetAlpha(finished and 0.5 or 1)
        local selected = item == ns.selected
        row:SetBackdropBorderColor(selected and 0.3 or 0.25, selected and 0.72 or 0.25, selected and 1 or 0.28, 1)
        row.remove:SetShown(not item.slot and ns.active ~= item)
        row:Show()
    end
    for i = #ns.items + 1, #itemRows do itemRows[i]:Hide() end
    frame.items:SetHeight(math.max(1, #ns.items * ITEM_H))
    frame.empty:SetShown(#ns.items == 0)
end

local function refreshRolls(item)
    local rows = item and ns.Candidates(item) or {}
    local chosen = item and ns.Chosen(item)
    local tied = {}
    if item then
        local _, ties = ns.Leader(item)
        if item.state == "done" then
            for _, t in ipairs(ties or {}) do tied[t.key] = true end
        end
    end
    for i, c in ipairs(rows) do
        local row = rollRow(i)
        row.candidate = c
        row.kind:SetText(("|c%s%s|r"):format(KIND_COLOR[c.kind], c.kind == "Pick" and "" or c.kind))
        row.name:SetText(ns.ColorName(c.name, c.class) .. (c.plus > 0 and (" |cffd8b84a+%d|r"):format(c.plus) or ""))
        local text = c.roll and tostring(c.roll) or ""
        if c.kind == "?" then text = text .. " (" .. c.range .. ")" end
        if tied[c.key] then text = "|cffd8b84atie|r " .. text end
        if not c.present then
            text = c.listed and "|cffff6060who is this?|r" or "|cffff6060which one?|r " .. text
        end
        row.roll:SetText(text)
        local selected = chosen and chosen.key == c.key
        row:SetBackdropBorderColor(selected and 0.3 or 0.25, selected and 0.72 or 0.25, selected and 1 or 0.28, 1)
        row:Show()
    end
    for i = #rows + 1, #rollRows do rollRows[i]:Hide() end
    frame.rolls:SetHeight(math.max(1, #rows * ROW_H))
    return chosen, next(tied) ~= nil
end

local function refreshButtons(item, chosen, tie)
    if not item then
        frame.itemName:SetText("")
        frame.hint:SetText("")
        frame.roll:SetText("Start roll")
        frame.roll:Disable()
        frame.award:SetText("Award")
        frame.award:Disable()
        frame.giveTo:Disable()
        frame.de:Disable()
        frame.toSelf:SetText("Loot to self")
        frame.toSelf:Disable()
        return
    end
    frame.itemName:SetText(item.link)
    local active = ns.active == item
    if active then
        frame.roll:SetText(item.state == "closing" and "Closing..." or "Close rolls")
    elseif tie then
        frame.roll:SetText("Roll off the tie")
    elseif item.state == "done" then
        frame.roll:SetText("Roll again")
    else
        frame.roll:SetText("Start roll")
    end
    frame.roll:SetEnabled(not item.awardedTo and (active and item.state == "rolling" or not ns.active))

    local ok, why = ns.CanAward(item)
    if confirmKey and (not chosen or chosen.key ~= confirmKey or GetTime() - confirmAt > 5) then resetConfirm() end
    if item.awardedTo then
        frame.award:SetText("Awarded")
    elseif not chosen then
        frame.award:SetText("Award")
    elseif chosen.kind == "DE" then
        local reserved = ns.ReservesFor(item.id)[1] and "Reserved! " or ""
        frame.award:SetText(reserved .. (confirmKey and "Sure? " or "") .. "DE: " .. chosen.name)
    elseif confirmKey then
        frame.award:SetText("Sure? Give to " .. chosen.name)
    else
        frame.award:SetText("Award to " .. chosen.name)
    end
    frame.award:SetEnabled(ok and chosen ~= nil)
    frame.giveTo:SetEnabled(ok)
    frame.de:SetEnabled(ok)
    if selfItem and (selfItem ~= item or GetTime() - selfAt > 5) then selfItem, selfAt = nil, nil end
    frame.toSelf:SetText(selfItem and "Reserved! Sure?" or "Loot to self")
    frame.toSelf:SetEnabled(ns.CanLootToSelf(item))

    local hint
    if active then
        local left = math.max(0, math.ceil(item.endsAt - GetTime()))
        hint = item.state == "closing" and "Waiting for late rolls..." or ("%d seconds left"):format(left)
    elseif item.awardedTo and item.held then
        hint = "Open a trade with " .. item.awardedTo .. " and it goes in by itself."
    elseif not ok then
        hint = why
    elseif tie then
        hint = "Tie. Roll it off, or click a player."
    else
        local present = #ns.PresentReserves(item)
        if present == 1 and not item.state then
            hint = "One reserve, so no roll is needed."
        elseif present > 1 then
            hint = "Only the players who reserved it can win."
        else
            hint = "Open to everyone. Fewest +1s wins, then highest roll."
        end
    end
    frame.hint:SetText(hint)
end

local function refreshImport()
    if not importFrame or not importFrame:IsShown() then return end
    local res = ns.db.reserves
    importFrame.clear:SetEnabled(res ~= nil)
    if not res then
        importFrame.result:SetText(importFrame.error and ("|cffff6060" .. importFrame.error .. "|r") or "")
        return
    end
    local lines = {}
    if importFrame.error then table.insert(lines, "|cffff6060" .. importFrame.error .. "|r") end
    table.insert(lines, ("Loaded: %d players, %d reserves."):format(#res.players, res.count))
    if IsInGroup() then
        local names = {}
        for _, u in ipairs(ns.UnmatchedReserves()) do
            table.insert(names, u.name .. (u.reason == "ambiguous" and " (more than one)" or ""))
        end
        if names[1] then
            table.insert(lines, "|cffd8b84aNot found in your group:|r " .. table.concat(names, ", ") ..
                ". If their item drops, click their name to say who they are.")
        else
            table.insert(lines, "|cff5fd35fEveryone with a reserve is in your group.|r")
        end
    end
    importFrame.result:SetText(table.concat(lines, "\n"))
end

local function refreshSettings()
    if not settingsFrame or not settingsFrame:IsShown() then return end
    settingsFrame.time:SetText(("%d seconds"):format(ns.db.seconds))
    settingsFrame.slider:SetValue(ns.db.seconds)
    settingsFrame.off99:SetChecked(ns.db.offSpec == 99)
    settingsFrame.off50:SetChecked(ns.db.offSpec == 50)
    settingsFrame.reserve:SetChecked(ns.db.reservePlus)
    settingsFrame.popup:SetChecked(ns.db.popup)
end

function ns.Refresh()
    if not ns.db then return end
    refreshImport()
    refreshSettings()
    if not frame or not frame:IsShown() then return end
    refreshHeader()
    refreshItems()
    local chosen, tie = refreshRolls(ns.selected)
    refreshButtons(ns.selected, chosen, tie)
end

-- Windows --------------------------------------------------------------------

local function buildFrame()
    frame = panel(UIParent, 0.05, 0.05, 0.06, 0.95)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetFrameStrata("HIGH")
    movable(frame, "position")

    local title = label(frame, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 12, -12)
    title:SetText("GoodLoot")
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() frame:Hide() end)
    local import = button(frame, "Import", 76, function() UI.ShowImport() end)
    import:SetPoint("TOPRIGHT", -34, -8)
    frame.status = label(frame, "GameFontHighlightSmall", "RIGHT")
    local plus = button(frame, "+1s", 50, plusMenu)
    plus:SetPoint("RIGHT", import, "LEFT", -4, 0)
    frame.status:SetPoint("RIGHT", plus, "LEFT", -10, 0)

    local left, items = scrollArea(frame, LEFT_W - 30)
    left:SetPoint("TOPLEFT", 12, -42)
    left:SetPoint("BOTTOMLEFT", 12, 42)
    button(frame, "Add items from bags", 152, ns.AddBagItems):SetPoint("BOTTOMLEFT", 12, 12)
    button(frame, "Settings", 72, function() UI.ShowSettings() end):SetPoint("BOTTOMLEFT", 168, 12)
    left:SetWidth(LEFT_W - 28)
    frame.items = items
    frame.empty = label(frame, "GameFontDisable", "CENTER")
    frame.empty:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -40)
    frame.empty:SetWidth(LEFT_W - 36)
    frame.empty:SetWordWrap(true)
    frame.empty:SetText("Loot a boss as master looter, or add the items in your bags that can still be traded.")

    local x = LEFT_W + 26
    frame.itemName = label(frame, "GameFontHighlightLarge")
    frame.itemName:SetPoint("TOPLEFT", x, -46)
    frame.itemName:SetPoint("RIGHT", -14, 0)
    frame.hint = label(frame, "GameFontDisableSmall")
    frame.hint:SetPoint("TOPLEFT", x, -68)
    frame.hint:SetPoint("RIGHT", -14, 0)

    local right, rolls = scrollArea(frame, WIDTH - LEFT_W - 62)
    right:SetPoint("TOPLEFT", x, -86)
    right:SetPoint("BOTTOMRIGHT", -34, 72)
    frame.rolls = rolls

    frame.roll = button(frame, "Start roll", 108, onRoll)
    frame.roll:SetPoint("BOTTOMLEFT", x, 40)
    frame.toSelf = button(frame, "Loot to self", 118, onLootToSelf)
    frame.toSelf:SetPoint("LEFT", frame.roll, "RIGHT", 4, 0)
    frame.giveTo = button(frame, "Give to...", 92, onGiveTo)
    frame.giveTo:SetPoint("BOTTOMRIGHT", -12, 40)
    frame.award = button(frame, "Award", WIDTH - x - 12 - 96, onAward)
    frame.award:SetPoint("BOTTOMLEFT", x, 12)
    frame.de = button(frame, "Disenchant", 92, onDisenchant)
    frame.de:SetPoint("BOTTOMRIGHT", -12, 12)
    frame.de:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    frame.de:SetScript("OnEnter", function(self)
        local de = ns.Disenchanter()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(de and de.name .. " disenchants. Right-click to change." or "Click to choose who disenchants.")
        GameTooltip:Show()
    end)
    frame.de:SetScript("OnLeave", hideTooltip)
    frame:Hide()
    -- Keeps the trade timers in the list moving.
    C_Timer.NewTicker(30, ns.Refresh)
end

local function buildImport()
    importFrame = panel(UIParent, 0.05, 0.05, 0.06, 0.98)
    importFrame:SetSize(460, 290)
    importFrame:SetFrameStrata("DIALOG")
    movable(importFrame, "importPosition")

    local title = label(importFrame, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 12, -12)
    title:SetText("Import reserves")
    local help = label(importFrame)
    help:SetPoint("TOPLEFT", 12, -36)
    help:SetText("Paste the string from /gargul in Discord, or from the Groups tab on goodbot.me.")
    local close = CreateFrame("Button", nil, importFrame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() importFrame:Hide() end)

    local box = panel(importFrame, 0.02, 0.02, 0.02, 1)
    box:SetPoint("TOPLEFT", 12, -56)
    box:SetPoint("TOPRIGHT", -12, -56)
    box:SetHeight(110)
    local scroll = CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", -28, 6)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(0)
    edit:SetFontObject("ChatFontNormal")
    edit:SetSize(396, 98)
    edit:SetScript("OnEscapePressed", function() importFrame:Hide() end)
    scroll:SetScrollChild(edit)
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() edit:SetFocus() end)
    importFrame.edit = edit

    importFrame.result = label(importFrame)
    importFrame.result:SetWordWrap(true)
    importFrame.result:SetJustifyV("TOP")
    importFrame.result:SetPoint("TOPLEFT", 12, -174)
    importFrame.result:SetPoint("BOTTOMRIGHT", -12, 42)

    local go = button(importFrame, "Import", 110, function()
        local ok, err = ns.Import(edit:GetText())
        importFrame.error = not ok and err or nil
        if ok then
            edit:SetText("")
            edit:ClearFocus()
        end
        ns.Refresh()
    end)
    go:SetPoint("BOTTOMRIGHT", -12, 12)
    importFrame.clear = button(importFrame, "Clear reserves", 120, function()
        importFrame.error = nil
        ns.ClearReserves()
    end)
    importFrame.clear:SetPoint("BOTTOMLEFT", 12, 12)
    importFrame:Hide()
end

-- A checkbox or radio button with a label you can click too.
local function check(template, size, text, x, y, onClick)
    local c = CreateFrame("CheckButton", nil, settingsFrame, template)
    c:SetSize(size, size)
    c:SetPoint("TOPLEFT", x, y)
    local t = label(settingsFrame, "GameFontHighlight")
    t:SetPoint("LEFT", c, "RIGHT", 5, 0)
    t:SetText(text)
    c:SetHitRectInsets(0, -(t:GetStringWidth() + 5), 0, 0)
    c:SetScript("OnClick", function()
        onClick()
        ns.Refresh()
    end)
    return c
end

local function buildSettings()
    settingsFrame = panel(UIParent, 0.05, 0.05, 0.06, 0.98)
    UI.settings = settingsFrame
    settingsFrame:SetSize(340, 240)
    settingsFrame:SetFrameStrata("DIALOG")
    movable(settingsFrame, "settingsPosition")

    local function text(font, x, y, s)
        local t = label(settingsFrame, font)
        t:SetPoint("TOPLEFT", x, y)
        t:SetText(s)
        return t
    end
    text("GameFontNormalLarge", 12, -12, "Settings")
    local close = CreateFrame("Button", nil, settingsFrame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() settingsFrame:Hide() end)

    text("GameFontNormal", 16, -46, "Time to roll")
    settingsFrame.time = label(settingsFrame, "GameFontHighlight", "RIGHT")
    settingsFrame.time:SetPoint("TOPRIGHT", -16, -46)
    local slider = CreateFrame("Slider", nil, settingsFrame, "UISliderTemplate")
    slider:SetSize(308, 17)
    slider:SetPoint("TOPLEFT", 16, -66)
    slider:SetMinMaxValues(5, 120)
    slider:SetValueStep(1)
    slider:SetObeyStepOnDrag(true)
    slider:SetScript("OnValueChanged", function(_, value, byUser)
        if not byUser then return end
        ns.db.seconds = math.floor(value + 0.5)
        ns.Refresh()
    end)
    settingsFrame.slider = slider

    text("GameFontNormal", 16, -102, "Off-spec roll")
    settingsFrame.off99 = check("UIRadioButtonTemplate", 16, "/roll 99", 16, -122, function() ns.db.offSpec = 99 end)
    settingsFrame.off50 = check("UIRadioButtonTemplate", 16, "/roll 50", 116, -122, function() ns.db.offSpec = 50 end)

    settingsFrame.reserve = check("UICheckButtonTemplate", 24, "Winning a soft reserve adds a +1", 12, -152,
        function() ns.db.reservePlus = not ns.db.reservePlus end)
    settingsFrame.popup = check("UICheckButtonTemplate", 24, "Show me a roll window when a roll starts", 12, -178,
        function() ns.db.popup = not ns.db.popup end)
    text("GameFontDisableSmall", 16, -214, "Timer and off-spec changes apply from the next roll.")
    settingsFrame:Hide()
end

function UI.Show()
    if not frame then buildFrame() end
    frame:Show()
    ns.Refresh()
end

function UI.Toggle()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        UI.Show()
    end
end

function UI.PickDisenchanter()
    UI.Show()
    pickDisenchanter(frame.de)
end

function UI.ShowImport()
    if not importFrame then buildImport() end
    importFrame.error = nil
    importFrame:Show()
    importFrame.edit:SetFocus()
    ns.Refresh()
end

function UI.ShowSettings()
    if not settingsFrame then buildSettings() end
    settingsFrame:Show()
    ns.Refresh()
end

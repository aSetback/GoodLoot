-- Opens the roll window of players who use Gargul instead of GoodLoot, by sending the same
-- kind of message Gargul sends when it starts a roll. Written from its message format
-- (checked against Gargul 9.0.2); none of its code is used. If a later Gargul changes the
-- format its users just get no window, and roll in chat.
local _, ns = ...

local PREFIX = "GargulComm2"
local START, STOP = 10, 11
-- Reserves and ties go to each player by name, up to this many. The game only lets an addon
-- send about 10 messages in a burst, and closing early takes another one per player.
local MAX_NAMED = 5
local MAX_MESSAGE = 255

-- Encoding -------------------------------------------------------------------
-- The LibSerialize format, only the parts needed here: whole numbers from 0 to 4095,
-- booleans, strings up to 255 bytes, and lists and maps of up to 15 entries.

local char = string.char

local function write(value)
    local kind = type(value)
    if kind == "number" then
        if value < 128 then return char(value * 2 + 1) end
        local n = value * 16 + 4
        return char(n % 256, math.floor(n / 256))
    elseif kind == "boolean" then
        return char(value and 96 or 104)
    elseif kind == "string" then
        if #value < 16 then return char(#value * 16 + 2) .. value end
        return char(112, #value) .. value
    end
    local out = {}
    if value[1] ~= nil then
        for i, v in ipairs(value) do out[i] = write(v) end
        return char(#out * 16 + 10) .. table.concat(out)
    end
    for k, v in pairs(value) do table.insert(out, write(k) .. write(v)) end
    return char(#out * 16 + 6) .. table.concat(out)
end

local function encode(message)
    local packed = C_EncodingUtil.CompressString("\1" .. write(message), Enum.CompressionMethod.Deflate)
    -- Addon messages can't hold a zero byte.
    return packed and (packed:gsub("[%z\1]", { ["\0"] = "\1\2", ["\1"] = "\1\3" }))
end

local function send(message)
    local text = encode(message)
    if not text or not IsInGroup() then return end
    local channel = IsInRaid() and "RAID" or "PARTY"
    local function part(s) C_ChatInfo.SendAddonMessage(PREFIX, s, channel) end
    -- AceComm's rules: a first byte of 1 to 9 marks the parts of a long message (first, next,
    -- last), or that the real text starts after it.
    if text:byte() <= 9 and #text < MAX_MESSAGE then
        part("\4" .. text)
    elseif text:byte() > 9 and #text <= MAX_MESSAGE then
        part(text)
    else
        local size = MAX_MESSAGE - 1
        for from = 1, #text, size do
            local mark = from == 1 and "\1" or from + size > #text and "\3" or "\2"
            part(mark .. text:sub(from, from + size - 1))
        end
    end
end

-- Rolls ----------------------------------------------------------------------

function ns.HasGargul()
    return C_AddOns.IsAddOnLoaded("Gargul")
end

local sentTo -- the last roll: names it went to, or {} for the whole group; nil if not sent
local warned

local function sendTo(names, message)
    if not names[1] then
        send(message)
        return
    end
    for _, name in ipairs(names) do
        message.r = name -- Gargul ignores messages meant for someone else
        send(message)
    end
end

-- A button in Gargul's window: label, lowest and highest roll, priority, off spec, plus one.
local function rollButton(label, high, offSpec)
    return { label, 1, high, offSpec and 3 or 2, offSpec or false, false }
end

-- mode and rows as in ns.SendRollStart. True if Gargul users were told.
function ns.GargulStart(item, mode, rows)
    sentTo = nil
    if not IsInGroup() then return false end
    if ns.HasGargul() then
        -- Your own Gargul would think it runs the roll, and announce it to the raid as well.
        if not warned then
            warned = true
            ns.Print("You have Gargul turned on too, so GoodLoot won't open roll windows for Gargul users. Turn your Gargul off if you want that.")
        end
        return false
    end
    local link = item.link:match("(item[:%d%-]+)")
    if not link or #link > 255 then return false end
    local buttons
    if mode == "O" then
        buttons = { rollButton("MS", 100), rollButton("OS", ns.db.offSpec, true) }
    else
        buttons = { rollButton(mode == "R" and "SR" or "Roll", 100) }
    end
    sentTo = {}
    if mode ~= "O" and #rows <= MAX_NAMED then
        for _, row in ipairs(rows) do table.insert(sentTo, row.name) end
    end
    sendTo(sentTo, { a = START, b = { item = (link:gsub(":+$", "")), time = ns.db.seconds, SupportedRolls = buttons } })
    return true
end

-- Only for rolls closed early: Gargul closes its window by itself when the time is up, and
-- complains in chat if it is told to stop after that.
function ns.GargulStop(left)
    if sentTo and left > 1 then sendTo(sentTo, { a = STOP }) end
    sentTo = nil
end

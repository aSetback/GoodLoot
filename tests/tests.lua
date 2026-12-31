local function eq(a, b, what) if a ~= b then error((what or "") .. ": got " .. tostring(a) .. ", wanted " .. tostring(b), 2) end end
local function sent(text) for _, m in ipairs(SENT) do if m:find(text, 1, true) then return m end end end
local function printed(text) for _, m in ipairs(PRINTED) do if m:find(text, 1, true) then return true end end end
local function clear() SENT, PRINTED, GIVEN = {}, {}, {} end
local function roll(who, n, lo, hi) EVENT("CHAT_MSG_SYSTEM", ("%s rolls %d (%d-%d)"):format(who, n, lo or 1, hi or 100)) end
local function open(guid, ...) CORPSE = { guid = guid, ... }; EVENT("LOOT_OPENED", false, false) end
local function award() CLICK("Award to"); WAIT(0.5); CLICK("Sure?") end

EVENT("ADDON_LOADED", "GoodLoot")
CANDIDATES = { "Ada Vale", "Setback Dehaan", "Dup Two", "Savage-Randy", "Dup One", "Cline-Gloomhaunt-ClassicBetaPvP" }

-- Import, through the window, from GoodBot's real export
SlashCmdList.GOODLOOT("import")
eq(ns.Import("garbage"), false); eq(ns.Import(""), false); eq(ns.Import(EXPORT:sub(1, 60)), false)
assert(ns.Import("```\n" .. EXPORT:sub(1, 50) .. "\n" .. EXPORT:sub(51) .. "\n```"))
eq(ns.db.reserves.count, 7); eq(#ns.db.reserves.players, 6)
local un = {}
for _, u in ipairs(ns.UnmatchedReserves()) do un[u.name] = u.reason end
eq(un.Ghost, "missing"); eq(un.Dup, "ambiguous"); eq(un.Savagerandy, nil, "joined-up name")
eq(ns.ReservesFor(104)[1].present, true, "accented name")

-- Names
eq(ns.Resolve("Cline-Gloomhaunt-ClassicBetaPvP").name, "Cline Gloomhaunt")
eq(select(2, ns.Resolve("Dup")), "ambiguous"); eq(ns.Resolve("Dup Two").name, "Dup Two")

-- A corpse: gold and greys are skipped, reserved items show
open("boss1", {}, { id = 100 }, { id = 105, q = 0 }, { id = 102 }, { id = 106 }, { id = 106 })
eq(#ns.items, 4); eq(ns.items[1].slot, 2)

-- Reserved by three: only they can win, best roll wins, first roll counts
clear(); ns.selected = ns.items[1]; ns.Refresh()
CLICK("Start roll")
assert(sent("RAID_WARNING: Roll for " .. LINK(100) .. ": reserved by "), SENT[1])
roll("Setback Dehaan", 100); roll("Cline Gloomhaunt", 40); roll("Cline Gloomhaunt", 99); roll("Ada", 77); roll("Stranger Danger", 100)
roll("Savage Randy", 50, 1, 50); roll("Savage Randy", 12)
eq(ns.CanAward(ns.items[1]), false)
WAIT(16); assert(sent("RAID: 5 seconds left")); WAIT(6); assert(sent("Rolls closed"))
eq(ns.active, nil); eq(ns.Leader(ns.items[1]).name, "Ada Vale")
eq(ns.items[1].rolls["cline gloomhaunt"].roll, 40); eq(ns.items[1].rolls["savage randy"].roll, 12)

-- Award: one click asks, a double-click does nothing, the right index is used
clear(); CLICK("Award to Ada Vale"); eq(#GIVEN, 0); CLICK("Sure?"); eq(#GIVEN, 0, "double-click")
WAIT(0.5); CLICK("Sure?"); eq(#GIVEN, 1); eq(GIVEN[1][1], 2); eq(GIVEN[1][2], "Ada Vale")
eq(#SENT, 0, "nothing announced before the game confirms")
EVENT("LOOT_SLOT_CLEARED", 2)
assert(sent("goes to Ada Vale (soft reserve, rolled 77, now +1)")); eq(ns.db.log[1].player, "Ada Vale")

-- One reserve: no roll needed. Full bags are reported, nothing announced.
eq(ns.selected.id, 102); clear(); award()
EVENT("UI_ERROR_MESSAGE", 1, ERR_LOOT_MASTER_INV_FULL)
assert(printed("their bags are full")); eq(#SENT, 0); eq(ns.items[2].awardedTo, nil)
clear(); award(); WAIT(3.5); assert(printed("didn't confirm")); eq(#SENT, 0)
award(); EVENT("LOOT_SLOT_CLEARED", 4); assert(sent("goes to Ada Vale (soft reserve, now +2)"))

-- Open roll with main and off spec, a tie, corpse closed and reopened in between
local a, b = ns.items[3], ns.items[4]
clear(); CLICK("Start roll"); assert(sent("/roll for main spec"))
roll("Setback Dehaan", 60); roll("Dup Two", 60); roll("Ada Vale", 99, 1, 99)
EVENT("LOOT_CLOSED"); CLICK("Close rolls"); WAIT(2)
eq(ns.Leader(a), nil); eq(ns.CanAward(a), false, "corpse closed")
open("boss1", { id = 106 }, { id = 106 })
eq(a.slot == 1 or a.slot == 2, true); eq(b.slot ~= nil and b.slot ~= a.slot, true); eq(#ns.items, 2)
clear(); CLICK("Roll off the tie"); assert(sent("Tie on")); assert(not sent("Ada"))
roll("Ada Vale", 100); roll("Setback Dehaan", 5); roll("Dup Two", 6); CLICK("Close rolls"); WAIT(2)
eq(ns.Leader(a).name, "Dup Two"); award(); eq(GIVEN[1][2], "Dup Two"); eq(GIVEN[1][1], a.slot)
EVENT("LOOT_SLOT_CLEARED", a.slot); eq(a.awardedTo, "Dup Two"); assert(sent("now +1")); eq(ns.PlusOnes("dup two"), 1); eq(b.awardedTo, nil, "its twin is untouched")
EVENT("LOOT_CLOSED"); open("boss1", { id = 106 }); eq(#ns.items, 1); eq(ns.items[1], b, "reopening shows the twin, not the awarded one")

-- Give to: pick by hand, and someone the game won't allow
ns.selected = b; ns.Refresh(); clear(); CLICK("Give to..."); MENU["Setback Dehaan"](); award()
eq(GIVEN[1][2], "Setback Dehaan"); EVENT("LOOT_SLOT_CLEARED", b.slot); assert(sent("given by the master looter"))
open("boss2", { id = 106 }); clear(); CLICK("Give to..."); MENU["\195\137lan Vital"](); award()
eq(#GIVEN, 0); assert(printed("won't let"))

-- An unknown reserver is flagged; linking them makes the item theirs
open("boss3", { id = 101 }, { id = 103 }); eq(#ns.PresentReserves(ns.items[1]), 0)
ns.LinkReserve("Ghost", ns.Resolve("Cline Gloomhaunt"))
eq(ns.Chosen(ns.items[1]).name, "Cline Gloomhaunt")
eq(ns.ReservesFor(103)[1].reason, "ambiguous")

-- The loot window changed under us: refuse
clear(); ns.selected = ns.items[1]; ns.Refresh(); CORPSE[1] = { id = 999 }; award(); eq(#GIVEN, 0); assert(printed("window changed"))

-- Hidden chat during a fight warns and doesn't error
open("boss4", { id = 106 }); CLICK("Start roll"); clear(); SECRETS["???"] = true
EVENT("CHAT_MSG_SYSTEM", "???"); EVENT("CHAT_MSG_SYSTEM", "???"); eq(#PRINTED, 1); CLICK("Close rolls"); WAIT(2)

-- 40 reservers with long names: every message fits (checked in SendChatMessage) and names all appear
for i = 8, 40 do RAID[i] = { "Longfirstname" .. string.char(57 + i), "Verylongsurname", "MAGE" } end
ns.db.reserves = { id = "x", importedAt = GetServerTime(), links = {}, count = 40, players = {} }
WAIT(1)
for _, m in ipairs(ns.Roster()) do table.insert(ns.db.reserves.players, { name = m.name, items = { 107 } }) end
open("boss5", { id = 107 }); clear(); CLICK("Start roll")
for _, m in ipairs(ns.Roster()) do assert(sent(m.name), m.name) end
CLICK("Close rolls"); WAIT(2)

-- +1s: two reserves and one main-spec win counted, hand-outs didn't
eq(#ns.PlusOneList(), 2); eq(ns.PlusOnes("ada vale"), 2); ns.AddPlusOne("ada vale", "Ada Vale", -2)
local function msRoll(rolls)
    open("p" .. NOW, { id = 106 }); CLICK("Start roll")
    for who, r in pairs(rolls) do roll(who, r[1], 1, r[2]) end
    CLICK("Close rolls"); WAIT(2); return ns.items[1]
end
local it = msRoll({ ["Dup Two"] = { 99, 100 }, ["Ada Vale"] = { 3, 100 }, ["Setback Dehaan"] = { 90, 99 } })
eq(ns.Leader(it).name, "Ada Vale", "fewest +1s beats a higher roll")
clear(); award(); EVENT("LOOT_SLOT_CLEARED", 1); assert(sent("now +1"))
it = msRoll({ ["Dup Two"] = { 50, 100 }, ["Setback Dehaan"] = { 90, 99 } })
eq(ns.Leader(it).name, "Dup Two", "main spec with a +1 still beats off spec")
it = msRoll({ ["Dup Two"] = { 50, 100 }, ["Cline Gloomhaunt"] = { 50, 100 } })
eq(ns.Leader(it).name, "Cline Gloomhaunt", "same roll, different +1s is no tie")
it = msRoll({ ["Setback Dehaan"] = { 50, 99 } })
award(); EVENT("LOOT_SLOT_CLEARED", 1); eq(ns.PlusOnes("setback dehaan"), 0, "off spec is free")
-- Reserves are won regardless of +1s, but cost one
ns.Import(EXPORT); ns.AddPlusOne("ada vale", "Ada Vale", 1)
open("sr", { id = 100 }); CLICK("Start roll"); roll("Ada Vale", 80); roll("Cline Gloomhaunt", 20); CLICK("Close rolls"); WAIT(2)
eq(ns.Leader(ns.items[1]).name, "Ada Vale"); award(); EVENT("LOOT_SLOT_CLEARED", 1); eq(ns.PlusOnes("ada vale"), 3)
-- Menu, posting and resets
CLICK("+1s"); MENU["Take one from Ada Vale"](); eq(ns.PlusOnes("ada vale"), 2)
MENU["Add a +1 to..."](); WAIT(0.5); MENU["Cline Gloomhaunt"](); eq(ns.PlusOnes("cline gloomhaunt"), 1)
clear(); SlashCmdList.GOODLOOT("plus"); assert(sent("RAID: +1s: ")); assert(sent("Cline Gloomhaunt +1"))
ns.Import(EXPORT); eq(#ns.PlusOneList(), 3, "importing the same raid again keeps them")
ns.db.plusRaid = "goodbot-41"; ns.Import(EXPORT); eq(#ns.PlusOneList(), 0, "a new raid clears them")
ns.AddPlusOne("dup two", "Dup Two", 1); CLICK("+1s"); MENU["Yes, reset all +1s"](); eq(#ns.PlusOneList(), 0)

-- Loot to self: one click when unreserved, held in the list, rolled off later
open("late", { id = 106 }, { id = 100 }); local held, sr = ns.items[1], ns.items[2]
ns.AddPlusOne("setback dehaan", "Setback Dehaan", 1); clear(); local logged = #ns.db.log
CLICK("Loot to self"); eq(GIVEN[1][1], 1); eq(GIVEN[1][2], "Setback Dehaan"); eq(#ns.db.held, 0, "not held before the game confirms")
EVENT("LOOT_SLOT_CLEARED", 1)
eq(#SENT, 0); eq(#ns.db.log, logged, "not an award"); eq(ns.PlusOnes("setback dehaan"), 1); eq(held.awardedTo, nil); eq(#ns.db.held, 1)
-- Reserved: asks first, and a failure holds nothing
eq(ns.selected, sr, "moves on to the next item on the corpse"); clear()
CLICK("Loot to self"); CLICK("Reserved! Sure?"); eq(#GIVEN, 0); WAIT(6); eq(BUTTON("Reserved!"), nil, "the question times out")
CLICK("Loot to self"); WAIT(0.5); CLICK("Reserved! Sure?"); eq(#GIVEN, 1)
EVENT("UI_ERROR_MESSAGE", 1, ERR_LOOT_MASTER_INV_FULL); eq(#ns.db.held, 1); eq(sr.manual, nil)
EVENT("LOOT_CLOSED"); eq(BUTTON("Loot to self").enabled, false)
-- An identical drop on the next boss is separate
open("late2", { id = 106 }); eq(ns.items[1] ~= held, true); eq(held.slot, nil); ns.selected = ns.items[1]; ns.Refresh(); CLICK("Loot to self"); EVENT("LOOT_SLOT_CLEARED", 1); EVENT("LOOT_CLOSED"); eq(#ns.db.held, 2)
-- Reload: they come back
ns.items, ns.selected = {}, nil; ns.InitDB(); eq(#ns.items, 2); ns.Refresh()
clear(); CLICK("Start roll"); roll("Cline Gloomhaunt", 50); CLICK("Close rolls"); WAIT(2); award()
assert(sent("goes to Cline Gloomhaunt (main spec, rolled 50, now +1). Trade me!")); eq(#GIVEN, 0); eq(#ns.db.held, 2, "kept until traded"); eq(ns.db.held[1].to.key, "cline gloomhaunt")
clear(); CLICK("Start roll"); roll("Setback Dehaan", 50); CLICK("Close rolls"); WAIT(2); award()
assert(sent("goes to Setback Dehaan")); assert(not sent("Trade me"), "you already have it"); eq(#ns.db.held, 1); eq(#ns.db.mine >= 1, true)
SlashCmdList.GOODLOOT(LINK(108)); ns.RemoveItem(ns.selected); eq(#ns.db.held, 1)

-- Bags: only items with a trade timer are added, once each, and not your own wins
ns.items, ns.selected, ns.db.held, ns.db.mine = {}, nil, {}, {}
open("self", { id = 200 }); CLICK("Give to..."); MENU["Setback Dehaan"](); award(); EVENT("LOOT_SLOT_CLEARED", 1); EVENT("LOOT_CLOSED")
ns.items = {}
open("self2", { id = 201 }); CLICK("Loot to self"); EVENT("LOOT_SLOT_CLEARED", 1); EVENT("LOOT_CLOSED")
BAG = { { id = 6948, guid = "hearth" }, { id = 200, guid = "g200", left = "1 hour" }, { id = 201, guid = "g201", left = "1 hour 52 min" },
    { id = 202, guid = "a", left = "30 min" }, { id = 202, guid = "b", left = "20 min" }, { id = 203, guid = "boe", bound = false }, { id = 204, guid = "old" } }
EVENT("BAG_UPDATE_DELAYED"); eq(ns.BagItem(ns.items[1]).left, "1 hour 52 min", "looted to self is found in the bags")
clear(); CLICK("Add items from bags"); eq(#ns.items, 3); assert(printed("Added 2 items from your bags. Left out 1 you won yourself."))
-- Shortest trade timer first, and it moves as the timers do; an open corpse goes above them
local function order() local t = {}; for _, item in ipairs(ns.items) do table.insert(t, item.held and item.held.guid or "corpse") end; return table.concat(t, " ") end
eq(order(), "b a g201"); eq(ns.selected.held.guid, "b")
BAG[3].left = "59 sec"; EVENT("BAG_UPDATE_DELAYED"); eq(order(), "g201 b a")
BAG[3].left = "1 |4hour:hours; 52 |4min:min;"; EVENT("BAG_UPDATE_DELAYED"); eq(order(), "b a g201")
open("sorted", { id = 106 }); ns.Refresh(); eq(order(), "corpse b a g201"); EVENT("LOOT_CLOSED"); ns.Refresh(); eq(order(), "b a g201 corpse"); table.remove(ns.items)
clear(); SlashCmdList.GOODLOOT("bags"); eq(#ns.items, 3); assert(printed("Nothing new"))
-- Won items survive a reload and a new corpse, then go into the winner's trade
local function win(item, who) ns.selected = item; ns.Refresh(); CLICK("Start roll"); roll(who, 50); CLICK("Close rolls"); WAIT(2); award() end
local z, y, x = ns.items[1], ns.items[2], ns.items[3]
win(x, "Ada Vale"); win(y, "Ada Vale"); win(z, "Cline Gloomhaunt")
ns.items, ns.selected = {}, nil; ns.InitDB(); open("again", { id = 106 }); eq(#ns.items, 4); EVENT("LOOT_CLOSED")
clear(); CLICK("Add items from bags"); eq(#ns.items, 4, "won items aren't offered again")
OPENTRADE({ "Dup", "One", "DRUID" }); WAIT(2); eq(next(TRADE), nil, "nothing for someone who won nothing"); ENDTRADE(true); eq(#ns.db.held, 3)
OPENTRADE(RAID[3]); WAIT(2); eq(TRADE[1].guid, "g201"); eq(TRADE[2].guid, "a"); eq(TRADE[3], nil); ENDTRADE(false); eq(#ns.db.held, 3, "cancelled")
clear(); OPENTRADE(RAID[3]); WAIT(2); TRADE[2] = nil; ENDTRADE(true)
eq(#ns.db.held, 2, "taken out of the window, so still owed"); assert(printed("Traded " .. LINK(201) .. " to Ada Vale"))
OPENTRADE(RAID[3]); WAIT(2); eq(TRADE[1].guid, "a"); ENDTRADE(true); eq(#ns.db.held, 1, "its twin stays Cline's")
-- Refused by the game, gone from the bags, and your cursor busy
clear(); REFUSE = true; OPENTRADE(RAID[2]); WAIT(3); eq(CURSOR, nil); assert(printed("the game refused it")); ENDTRADE(false); REFUSE = false
CURSOR = {}; OPENTRADE(RAID[2]); WAIT(2); eq(next(TRADE), nil); CURSOR = nil; WAIT(1); eq(TRADE[1].guid, "b"); ENDTRADE(false)
local kept = BAG; BAG = {}; clear(); OPENTRADE(RAID[2]); WAIT(1); assert(printed("isn't in your bags")); ENDTRADE(false); BAG = kept
-- Eight for one player: six fit, then the rest
for i = 1, 7 do BAG[10 + i] = { id = 300 + i, guid = "m" .. i, left = "1 hour" } end
CLICK("Add items from bags")
for _, item in ipairs(ns.items) do if item.held and not item.awardedTo then item.held.to = { key = "cline gloomhaunt", name = "Cline Gloomhaunt" }; item.awardedTo = "Cline Gloomhaunt" end end
clear(); OPENTRADE(RAID[2]); WAIT(3); eq(#TRADE, 6); assert(printed("for the other 2")); ENDTRADE(true); eq(#ns.db.held, 2)
OPENTRADE(RAID[2]); WAIT(3); eq(#TRADE, 2); ENDTRADE(true); eq(#ns.db.held, 0)

-- Disenchant: asks who the first time, then goes to them; never a +1, even if they rolled
ns.ResetPlusOnes(); ns.items, ns.selected = {}, nil
open("de1", { id = 106 }, { id = 106 }); clear(); CLICK("Start roll"); roll("Ada Vale", 9); CLICK("Close rolls"); WAIT(2)
CLICK("Disenchant"); eq(#GIVEN, 0); MENU["Ada Vale"](); eq(ns.db.disenchanter, "Ada Vale")
WAIT(0.5); CLICK("Sure? DE: Ada Vale"); eq(GIVEN[1][2], "Ada Vale"); EVENT("LOOT_SLOT_CLEARED", 1)
assert(sent("goes to Ada Vale (disenchant)")); eq(ns.PlusOnes("ada vale"), 0)
clear(); CLICK("Disenchant"); WAIT(6); CLICK("DE: Ada Vale"); eq(#GIVEN, 0, "the question times out")
CLICK("Give to..."); MENU["Cline Gloomhaunt"](); assert(BUTTON("Award to Cline Gloomhaunt"), "changed your mind")
RIGHTCLICK("Disenchant"); MENU["Dup One"](); eq(ns.Disenchanter().name, "Dup One"); eq(ns.Chosen(ns.selected).name, "Cline Gloomhaunt")
-- A disenchanter who isn't in this raid: asks again
ns.db.disenchanter = "Gone Player"; CLICK("Disenchant"); MENU["Dup Two"](); WAIT(0.5); CLICK("Sure? DE: Dup Two"); eq(GIVEN[1][2], "Dup Two")
EVENT("LOOT_SLOT_CLEARED", 2); EVENT("LOOT_CLOSED")
-- Reserved items say so; items in your bags are traded to them
open("de2", { id = 100 }); CLICK("Disenchant"); assert(BUTTON("Reserved! Sure? DE:")); EVENT("LOOT_CLOSED")
ns.items, ns.selected = {}, nil; BAG = { { id = 210, guid = "de", left = "1 hour" } }; CLICK("Add items from bags")
CLICK("Disenchant"); WAIT(0.5); CLICK("Sure? DE:"); OPENTRADE(RAID[6]); WAIT(1); eq(TRADE[1].guid, "de"); ENDTRADE(true); eq(#ns.db.held, 0)
SlashCmdList.GOODLOOT("de"); assert(MENU["Dup One"])

-- Settings: the defaults are the old rules
eq(ns.db.seconds, 20); eq(ns.db.offSpec, 99); eq(ns.db.reservePlus, true)
CLICK("Settings"); local set = ns.UI.settings
local function press(c) c.scripts.OnClick(c, "LeftButton") end
eq(set.slider.value, 20); eq(set.off99.checked, true); eq(set.off50.checked, false); eq(set.reserve.checked, true)
set.slider:SetValue(45, true); eq(ns.db.seconds, 45); eq(set.time.text, "45 seconds")
SlashCmdList.GOODLOOT("time 22"); eq(set.slider.value, 22); eq(ns.db.seconds, 22)
-- Off spec as /roll 50; a change during a roll waits for the next one
press(set.off50); eq(set.off50.checked, true); eq(set.off99.checked, false)
ns.ResetPlusOnes(); ns.items, ns.selected = {}, nil
open("set1", { id = 106 }); clear(); CLICK("Start roll"); assert(sent("/roll 50 for off spec (22 sec)"))
press(set.off99); roll("Ada Vale", 40, 1, 50); roll("Dup Two", 90, 1, 99)
eq(ns.selected.rolls["ada vale"].kind, "OS"); eq(ns.selected.rolls["dup two"].kind, "?")
CLICK("Close rolls"); WAIT(2); eq(ns.Leader(ns.selected).name, "Ada Vale")
CLICK("Roll again"); assert(sent("/roll 99 for off spec")); roll("Dup Two", 90, 1, 99); eq(ns.selected.rolls["dup two"].kind, "OS")
CLICK("Close rolls"); WAIT(2); EVENT("LOOT_CLOSED")
-- Reserves that cost no +1; main spec still does, and the choice survives a reload
press(set.reserve); eq(set.reserve.checked, false); ns.InitDB(); eq(ns.db.reservePlus, false); eq(ns.db.seconds, 22)
ns.items, ns.selected = {}, nil; open("set2", { id = 102 }); clear(); award(); EVENT("LOOT_SLOT_CLEARED", 1)
assert(sent("goes to Ada Vale (soft reserve)")); eq(ns.PlusOnes("ada vale"), 0)
msRoll({ ["Ada Vale"] = { 50, 100 } }); award(); EVENT("LOOT_SLOT_CLEARED", 1); eq(ns.PlusOnes("ada vale"), 1)
press(set.reserve); eq(ns.db.reservePlus, true); EVENT("LOOT_CLOSED")

-- The roll window: an open roll shows it to everyone, you included
ns.items, ns.selected = {}, nil; open("pop1", { id = 106 }); ADDON = {}; CLICK("Start roll")
local pop = ns.UI.popup
eq(ADDON[1], "S;22;99;O;1;" .. LINK(106)); eq(#ADDON, 1); eq(pop.shown, true); eq(pop.greed.shown, true); eq(pop.bar.value, 22)
press(pop.need); eq(ROLLED[1], "1-100"); eq(pop.shown, false)
CLICK("Close rolls"); eq(ADDON[2], "C"); WAIT(2); CLICK("Roll again"); press(pop.greed); eq(ROLLED[2], "1-99")
CLICK("Close rolls"); WAIT(2); CLICK("Roll again"); press(pop.pass); eq(#ROLLED, 2); eq(pop.shown, false)
CLICK("Close rolls"); WAIT(2); CLICK("Roll again"); eq(pop.shown, true); CLICK("Close rolls"); eq(pop.shown, false, "closes with the rolls"); WAIT(2)
-- A tie goes only to the tied players
CLICK("Roll again"); roll("Setback Dehaan", 9); roll("Dup Two", 9); CLICK("Close rolls"); WAIT(2); ADDON = {}
CLICK("Roll off the tie"); eq(ADDON[1]:sub(1, 8), "S;22;99;"); assert(ADDON[2]:find("Setback Dehaan,", 1, true)); eq(pop.shown, true); eq(pop.greed.shown, false)
CLICK("Close rolls"); WAIT(2)
-- Reserved by others: not for you
open("pop2", { id = 100 }); CLICK("Start roll"); eq(pop.shown, false); CLICK("Close rolls"); WAIT(2); EVENT("LOOT_CLOSED")
-- 40 reservers fit in a few messages
ADDON = {}; ns.SendRollStart(ns.items[1], "R", ns.Roster()); assert(#ADDON >= 4 and #ADDON <= 8, #ADDON); eq(pop.shown, true, "you are one of them"); ns.SendRollEnd(0)
-- From someone else: the leader may, others may not; bad messages are ignored
local function from(who, m) EVENT("CHAT_MSG_ADDON", "GoodLoot", m, "RAID", who) end
local start = "S;20;50;O;0;" .. LINK(106)
from("Cline-Gloomhaunt", start); eq(pop.shown, false, "not the leader"); LEADER = 2
from("Cline-Gloomhaunt", start); eq(pop.shown, true); eq(pop.offSpec, 50); from("Ada Vale", "C"); eq(pop.shown, true)
WAIT(21); pop.scripts.OnUpdate(pop); eq(pop.shown, false, "times out")
for _, m in ipairs({ "S;20;50;O;0;junk", "S;9999;50;O;0;" .. LINK(1), "S;20;7;O;0;" .. LINK(1), "N;Setback Dehaan,", "", "x" }) do from("Cline-Gloomhaunt", m) end
from("Cline-Gloomhaunt", "C"); from("Cline-Gloomhaunt", "N;Setback Dehaan,"); eq(pop.shown, false)
-- Turned off in the settings
press(set.popup); eq(ns.db.popup, false); from("Cline-Gloomhaunt", start); eq(pop.shown, false)
press(set.popup); from("Cline-Gloomhaunt", start); eq(pop.shown, true); press(pop.pass); LEADER = 1

-- Gargul users: an open roll goes to the group with both buttons
ns.items, ns.selected = {}, nil; open("garg1", { id = 106 }); TOGARGUL = {}; CLICK("Start roll")
local m = TOGARGUL[1]; eq(#TOGARGUL, 1); eq(m.a, 10); eq(m.r, nil); eq(m.v, nil)
eq(m.b.item, "item:106::::::::60"); eq(m.b.time, 22); eq(#m.b.SupportedRolls, 2)
local ms, os = m.b.SupportedRolls[1], m.b.SupportedRolls[2]
eq(ms[1], "MS"); eq(ms[2], 1); eq(ms[3], 100); eq(ms[5], false); eq(os[1], "OS"); eq(os[3], 99); eq(os[5], true); eq(#os, 6)
CLICK("Close rolls"); eq(#TOGARGUL, 2); eq(TOGARGUL[2].a, 11, "closed early"); WAIT(2)
TOGARGUL = {}; press(set.off50); CLICK("Roll again"); eq(TOGARGUL[1].b.SupportedRolls[2][3], 50); press(set.off99)
WAIT(24); eq(ns.active, nil); eq(#TOGARGUL, 1, "no stop when the time ran out"); EVENT("LOOT_CLOSED")
-- Reserves: only the players who may roll, by name
open("garg2", { id = 100 }); TOGARGUL = {}; CLICK("Start roll"); eq(#TOGARGUL, 3)
local to = {}; for _, x in ipairs(TOGARGUL) do to[x.r] = true; eq(#x.b.SupportedRolls, 1); eq(x.b.SupportedRolls[1][1], "SR") end
eq(to["Ada Vale"] and to["Cline Gloomhaunt"] and to["Savage Randy"], true)
CLICK("Close rolls"); eq(#TOGARGUL, 6); eq(TOGARGUL[6].a, 11); eq(TOGARGUL[6].r ~= nil, true); WAIT(2); EVENT("LOOT_CLOSED")
-- Too many names: one message to everyone
TOGARGUL = {}; ns.SendRollStart(ns.items[1], "R", ns.Roster()); eq(#TOGARGUL, 1); eq(TOGARGUL[1].r, nil); ns.SendRollEnd(9); eq(#TOGARGUL, 2)
-- Your own Gargul is on: send it nothing, say so once, and still show your GoodLoot window
GARGULON = true; TOGARGUL, ADDON = {}, {}; ns.items, ns.selected = {}, nil; open("garg3", { id = 106 }); clear(); CLICK("Start roll")
eq(#TOGARGUL, 0); assert(printed("You have Gargul turned on too")); eq(ADDON[1]:sub(1, 12), "S;22;99;O;0;"); eq(pop.shown, true)
CLICK("Close rolls"); WAIT(2); clear(); CLICK("Roll again"); assert(not printed("Gargul")); CLICK("Close rolls"); WAIT(2); EVENT("LOOT_CLOSED")
-- You use both and someone else starts: Gargul's window is enough, unless theirs couldn't tell it
LEADER = 2; from("Cline-Gloomhaunt", "S;20;50;O;1;" .. LINK(106)); eq(pop.shown, false); from("Cline-Gloomhaunt", start); eq(pop.shown, true)
press(pop.pass); LEADER = 1; GARGULON = false

-- Not master looter: stays out of the way
METHOD = 3; local before = ns.items; open("trash", { id = 100 }); eq(ns.items, before)

-- Solo with an item from the bags: works without a raid and only prints
ns.ResetPlusOnes(); INGROUP = false; WAIT(1); clear(); SlashCmdList.GOODLOOT(LINK(108)); eq(ns.selected.manual, true)
CLICK("Start roll"); roll("Setback Dehaan", 7); CLICK("Close rolls"); WAIT(2); award()
eq(#SENT, 0); assert(printed("goes to Setback Dehaan (main spec, rolled 7, now +1)")); assert(not printed("Trade me"))
for _, c in ipairs({ "time 30", "auto", "log", "what", "" }) do SlashCmdList.GOODLOOT(c) end
eq(ns.db.seconds, 30)
io.write("all tests passed\n")

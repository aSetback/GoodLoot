# GoodLoot

A lightweight master-loot addon for WoW Forever. Import soft reserves from [GoodBot](https://github.com/aSetback/GoodBot), roll items off one at a time, and award them.

## Install

Copy the `GoodLoot` folder (the one with `GoodLoot.toc` in it) into:

```
World of Warcraft\_forever_\Interface\AddOns\
```

## Use

1. Get the loot string from `/gargul` in Discord, or from the Groups tab on goodbot.me.
2. In game, `/gloot import` and paste it.
3. Loot a boss as master looter. The window opens with the items on the corpse.
4. Start a roll, then award the winner, or use "Loot to self" to roll the item off later.

Rolls: `/roll` is main spec and `/roll 99` is off spec. The first valid roll counts, and players have 20 seconds. If players in the raid reserved an item, only they can win it.

+1s: winning a reserve or a main-spec roll adds a +1. Main-spec rolls go to the fewest +1s first, then the highest roll. Importing a different raid resets them.

When a roll starts, everyone in the group who has GoodLoot gets a roll window like the game's own need/greed one: dice for main spec, coin for off spec, or pass. For reserved items and ties only the players who may roll see it. Players who use Gargul (9.x) instead get Gargul's own roll window, unless the master looter runs Gargul as well. If more than 5 players may roll on a reserved item, everyone with Gargul sees the window, but only the reservers can win. Everyone else rolls in chat as usual.

The Settings button changes the roll timer (5 to 120 seconds), makes off spec `/roll 50` instead of `/roll 99`, and sets whether winning a reserve adds a +1. You can also turn off your own roll window there.

Items won from your bags go into the trade window when you open a trade with the winner.

## Commands

| Command | What it does |
| --- | --- |
| `/gloot` | Open or close the window |
| `/gloot import` | Paste a GoodBot loot string |
| `/gloot [item link]` | Add an item from your bags |
| `/gloot bags` | Add everything in your bags that still has a trade timer |
| `/gloot settings` | Open the settings |
| `/gloot time 20` | Seconds to roll (5 to 120) |
| `/gloot auto` | Turn opening the window when you loot on or off |
| `/gloot de` | Choose who disenchants |
| `/gloot plus` | Post everyone's +1s to the raid |
| `/gloot log` | The last 20 awards |

## Tests

The tests run the addon under Lua 5.1 with a fake game client. They need Python, Node and a GoodBot checkout (`GOODBOT`, default `C:/project/GoodBot`).

```
pip install lupa
python tests/run.py
```

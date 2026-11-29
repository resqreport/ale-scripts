# Blood Zone — a rotating hot zone for PvP

A **pure Lua** system for **AzerothCore 3.3.5a + ALE**. It uses only native game systems: game events, weather and the
centre-screen message.

One open-world zone at a time is the **Blood Zone**, for 2 hours. Then the next zone is picked at random.

- **Double XP and honor** for counted PvP kills inside the zone (through `pvp/pvp_xp.lua`).
- **Decorations** (skull piles, bonfires, bones) appear in the zone through its own **game event**, the same way
  Blizzard's holiday decorations work. They disappear when the zone's time is over.
- **Weather:** a storm, snow, a sandstorm or black rain for as long as the zone is active.
- **Announcements** to everyone online: when it starts, with 30 and 10 minutes left, and when it ends.
- **A big message in the middle of the screen** when you enter the Blood Zone, with the time left: the game's own
  boss-emote frame (or, if you prefer, the smaller yellow area text). Another appears when you leave.
- **A buff while you're inside** ("Reported Kills"): its timer is the time left in the Blood Zone, and the number on
  the icon is your counted kills there. The game counts the time down by itself, with no addon.
- **`.bloodzone` for everyone:** any player can ask where the Blood Zone is and how long is left.
- **With AIO** (optional): players who have the `AIO_Client` addon get a **Blood Zone frame** that's always on screen.
  It shows the zone, a live timer, their kills, and a top-killer icon whose tooltip names the zone's best killer. See
  `addons/bloodzone_ui.lua`. They also get a **minimap button**, like the mail icon: hover for the status, click to
  show or hide the frame, drag it around the minimap. It glows while you're in the zone. Players without the addon
  still get everything else.
- **Survives restarts:** the running zone and its end time are stored, so a restart or `.reload ale` continues it.
- **GM commands** to switch the zone.

```text
Blood Zone: Duskwood                              (middle of the screen, in purple, on entering)
84 minutes left
Double experience and honor
Blood flows in Duskwood. For the next 120 minutes every kill there is worth double. Go and earn it.
The Blood Zone in Duskwood closes in 10 minutes. Last chance to cash in.
Duskwood goes quiet again. For now.
```

## Requirements

- **mod-ale**, plus `utilities/chat_utils.lua` and `pvp/` (`pvp_tracker.lua` + `pvp_xp.lua`) from this repository.
- **MySQL 8.0.19+.**
- **Write access to `acore_world` once**, for the game events, weather rows and decorations, plus a worldserver
  restart afterwards.

## Files

```text
bloodzone/
├── bloodzone.lua
├── README.md
└── sql/
    ├── bloodzone_world.sql    ← acore_world: game_weather, game_event 200–209, decorations
    └── bloodzone_install.sql  ← acore_scripts: zones, state, announcement texts
```

## Installation

1. Run both SQL files:
   ```bash
   mysql -u root -p < lua_scripts/bloodzone/sql/bloodzone_world.sql
   mysql -u root -p < lua_scripts/bloodzone/sql/bloodzone_install.sql
   ```
   Both are safe to re-run. `bloodzone_world.sql` only adds rows in reserved ranges (event IDs 200–209, object GUIDs
   9,000,000+), and contains its own undo statements.
2. Copy `bloodzone/` into `lua_scripts/` (next to `pvp/` and `utilities/`).
3. **Restart the worldserver.** The game events and weather rows are loaded at startup, so `.reload ale` is not enough
   the first time.
4. A zone starts straight away. Check it with `.bloodzone`.

## Zones

| Zone | ID | Continent | Weather | Event |
|---|---|---|---|---|
| Duskwood | 10 | Eastern Kingdoms | thunder | 200 |
| Stranglethorn Vale | 33 | Eastern Kingdoms | rain | 201 |
| Hillsbrad Foothills | 267 | Eastern Kingdoms | thunder | 202 |
| Arathi Highlands | 45 | Eastern Kingdoms | storm | 203 |
| Ashenvale | 331 | Kalimdor | black rain | 204 |
| Tanaris | 440 | Kalimdor | sandstorm | 205 |
| Desolace | 405 | Kalimdor | sandstorm | 206 |
| Grizzly Hills | 394 | Northrend | snow | 207 |
| Zul'Drak | 66 | Northrend | snow | 208 |
| Icecrown | 210 | Northrend | snow | 209 |

Everything lives in `acore_scripts.bloodzone_zones`. Change `weather_type` / `weather_grade`, set `weight` (the
relative chance of being picked next; 0 = never) or `enabled`, then `.reload ale`.

**Adding a zone** takes:
- a row in `bloodzone_zones`;
- a `game_event` row (unused ID ≤ 255, `world_event = 5`);
- optionally decorations in `gameobject` + `game_event_gameobject`;
- and, for weather, a `game_weather` row for the zone. Use all chances at 0 if the zone should otherwise stay clear.

Weather only works in zones that have a `game_weather` row; that's the core's rule.

## Decorations

These are **test decorations**: 8 per zone, at positions copied from existing herb and ore spawn points. Those are
always outdoors and on the ground, and they're spread across the zone. The objects are Skullpile 01–04 (181191–181194),
Bonfire (192034) and Pile of Bones (177604): pure decorations with no scripts.

To place your own, stand on the spot in game and type `.gps`. Then add a `gameobject` row (GUID 9,000,080 or higher)
and a `game_event_gameobject` row with the zone's event, and restart.

## Configuration

At the top of `bloodzone.lua`. Change it, then `.reload ale`.

| Setting | Default | Meaning |
|---|---|---|
| `DURATION_MINUTES` | 120 | Length of each Blood Zone |
| `XP_MULTIPLIER` | 2 | XP/honor factor inside the zone |
| `WEATHER_REFRESH_MINUTES` | 5 | How often the weather is re-applied (the core changes it every 10 minutes) |
| `REMAINING_AT` | `{ 30, 10 }` | Minutes left at which a "remaining" line is announced |
| `ANNOUNCE_COLOR` | `\|cffff4040` | Colour of the announcements |
| `ENTER_TEXT` / `LEAVE_TEXT` | see file | Texts on entering / leaving (`{zone}`, `{minutes}`); `\n` = new line; colour codes `\|cffRRGGBB…\|r` allowed |
| `MESSAGE_STYLE` | `"boss"` | `"boss"` = big orange boss-emote text in the middle of the screen, plus a chat line from `MESSAGE_SENDER`; `"center"` = the smaller yellow area text |
| `MESSAGE_SENDER` | `The Chaos Herald` | Sender name for the boss style |
| `MESSAGE_COLOR` | `\|cffa335ee` (purple) | Colour of the entering/leaving messages, overriding the frame's gold; `""` = game colour |
| `BUFF_SPELL` | 61127 | Buff shown inside the zone (timer + kill count); `0` = no buff |
| `GM_MIN_RANK` | 2 | Account security level needed for `.bloodzone next` / `set` |

Announcement texts are in `acore_scripts.bloodzone_messages` (`type` = `start` / `remaining` / `end`; placeholders
`{zone}` and `{minutes}`). They're cached at load, so run `.reload ale` after editing them.

## Commands

| Command | Who | Effect |
|---|---|---|
| `.bloodzone` | everyone | Shows the current zone and the minutes left (GMs also see the zone ID and the event state) |
| `.bloodzone next` | GM | Ends the current zone now and starts a random other one |
| `.bloodzone set <zoneId>` | GM | Starts that zone now, e.g. `.bloodzone set 10` for Duskwood |

They also work from the worldserver console (without the dot).

## How it works

- **The rotation timer:** one global timer runs once a minute (`CreateLuaEvent(Tick, 60000, 0)`). It checks the
  time left, makes the announcements, re-applies the weather every 5 minutes, and switches zones when the time is up.
- **Starting a zone:**
  - `StartGameEvent(eventId, true)` spawns the decorations;
  - `PvpXp.SetZoneMultiplier(zoneId, 2)` doubles kill rewards;
  - `Map:SetWeather(...)` sets the weather;
  - the zone and end time are stored in `bloodzone_state`.
  Ending a zone does the reverse.
- **Game events that only the script controls:** they have `world_event = 5` (`GAMEEVENT_INTERNAL`), which the core's
  event scheduler never starts or stops by itself. Blizzard-style features such as the Scourge Invasion work the same
  way. An event that's already active is never started again, so decorations don't spawn twice after a
  `.reload ale`.
- **Entering and leaving:** `PLAYER_EVENT_ON_UPDATE_ZONE` (27) fires on every zone change. The script remembers each
  online player's last zone, so it only reacts to crossing the Blood Zone's border, not to moving between areas
  inside it. The text is sent as a private boss whisper (`ChatUtils.BossWhisper`, chat type `CHAT_MSG_RAID_BOSS_WHISPER`)
  or with `Player:SendAreaTriggerMessage`, depending on `MESSAGE_STYLE`. The font size is the client's own; only the
  frame (style) and the colour can be chosen. Players already standing in a zone when it becomes
  the Blood Zone get the message too.
- **The buff:** spell 61127 "Reported Kills" (tooltip *"Kills reported during this sortie."*) is a dummy aura. It has
  no effect at all, shows as a buff (not a debuff), and stacks up to 99. Nothing in the core or the default database
  uses it.
  - **Applying it:** the script adds it with `AddAura`, then sets `SetMaxDuration`/`SetDuration` to the Blood Zone's
    remaining time and `SetStackAmount` to the player's counted kills in this zone. The client shows the number only
    from 2 up.
  - **Counting kills:** the script listens to `PvpTracker.OnCountedKill`, counting kills where the victim is in the
    Blood Zone.
  - **When it comes off and goes back:** it's removed on leaving and when the zone ends. Dying removes it, so it's put
    back on resurrection (event 36), and a once-a-minute check re-adds it for anyone in the zone without it.
  - **When counts reset:** counts start at 0 for each new Blood Zone, and are kept if a player leaves and comes back.
    A `.reload ale` resets them.
- **Why there is no top-of-screen timer:** the client's `WorldStateUI.dbc` has no countdown element that's usable in
  the open world. The continent-wide ones with a number are all **phased** (phase 64, 128 or 256: Blizzard's
  Battle for the Undercity and similar events), so normal players never see them. Putting players into such a phase
  would also reveal hundreds of phased creatures and objects. A real on-screen timer needs a client addon (e.g. AIO).

## Performance

- **One timer for the whole server**, once a minute.
- **Zone changes:** one table lookup per zone change, and a message only when crossing the Blood Zone's border.
- **Database access:**
  - one small read at load;
  - one async write per zone change.
- **Kills:** a multiplier lookup in `pvp_xp`.

## Known limitations

- **No top-of-screen timer** (client limitation, see above). The buff timer, the centre message, `.bloodzone` and
  the announcements replace it.
- **The buff's name and tooltip are the client's own** ("Reported Kills"), and can't be changed without a client patch.
- **Kill counts are lost on `.reload ale`** (they live in memory).
- **New zones need a restart:** a zone added to `acore_world` (event, weather row, decorations) only works after a
  worldserver restart.
- **Rotation is random,** never the same zone twice in a row. A fixed schedule isn't supported yet.

## AIO frame (optional)

If `aio/` (AIO) is installed, `bloodzone.lua` also drives `addons/bloodzone_ui.lua`:
- **What's sent:** `{ zone, left (seconds), inZone, kills, top, topKills, bonusText }`, with
  `AIO.Handle(player, "BloodZoneUI", "Update", state)`.
- **When it's sent:**
  - at login (through `AIO.AddOnInit`, together with the addon code);
  - when a zone starts;
  - when the player enters or leaves;
  - and on every kill in the zone. A kill goes to everyone only when the top killer or their count changed; otherwise
    only to the killer.
- **The timer** counts down on the client (`GetTime()`), so there's no per-second traffic.
- **No AIO installed:** the script works exactly as without the frame (`pcall(require, "AIO")`).

## Uninstalling

1. Delete `bloodzone/bloodzone.lua`, then `.reload ale`. Then `.bloodzone` no longer exists, and the next restart
   leaves every event off.
2. Run the undo statements at the top of `sql/bloodzone_world.sql`, and drop `bloodzone_zones`, `bloodzone_state`
   and `bloodzone_messages`.

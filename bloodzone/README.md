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
- **Free for all inside the zone** (on a PvP realm, `GameType = 1`): everyone in the Blood Zone can attack everyone,
  own faction included; everywhere else it's faction against faction. Safe areas inside a zone stay safe; after
  leaving, the FFA flag stays 30 seconds (not after a teleport or in a city).
- **Rewards** for the top 3 and everyone with 3+ kills when a zone ends: gold and items by mail, honor directly.
- **A portal** (`bloodzone_portal.lua`): for 10 gold and a 5 minute cooldown, a player channels for 5 seconds and a
  portal opens in front of them. It takes only its owner to the current Blood Zone, at their faction's graveyard there.
- **With AIO** (optional): players who have the `AIO_Client` addon get **The Killing Field** section of the **Book of
  Grudges** window (Battlefield, Body Count, Spoils of War, the portal button) and the Blood Zone **on the world map**
  at every level (planet, continent and zone glow red, with a timer). Players without the addon still get everything
  else.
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
- **Write access to `acore_world` once**, for the game events, weather rows, decorations and the portal object, plus a
  worldserver restart afterwards.

## Files

```text
bloodzone/
├── bloodzone.lua            ← the rotation, rewards, buff, UI state; returns a read-only API (GetCurrent)
├── bloodzone_portal.lua     ← the portal (needs AIO)
├── README.md
└── sql/
    ├── bloodzone_world.sql         ← acore_world: game_weather, game_event 200–209, decorations
    ├── bloodzone_portal_world.sql  ← acore_world: gameobject_template 900100 (the portal)
    ├── bloodzone_install.sql       ← acore_scripts: everything below, for a fresh install
    └── updates/                    ← upgrades from older versions, run in name order
        ├── 2026_11_30_01_rewards.sql          rewards, standings, reward log, pending honor
        ├── 2026_11_30_02_map_art.sql          bloodzone_zones.map_art (card banners)
        ├── 2026_11_30_03_map_marker.sql       bloodzone_zones.map_x / map_y (world map)
        ├── 2026_11_30_04_zone_icon.sql        bloodzone_zones.icon
        ├── 2026_11_30_05_portal_arrivals.sql  bloodzone_arrivals (portal arrival points)
        └── 2026_11_30_06_safe_areas.sql       bloodzone_safe_areas (no FFA there)
```

## Installation

1. Run the SQL files:
   ```bash
   mysql -u root -p < lua_scripts/bloodzone/sql/bloodzone_world.sql
   mysql -u root -p < lua_scripts/bloodzone/sql/bloodzone_portal_world.sql
   mysql -u root -p < lua_scripts/bloodzone/sql/bloodzone_install.sql
   ```
   All are safe to re-run. The world files only add rows in reserved ranges (event IDs 200–209, object GUIDs
   9,000,000+, gameobject template 900100), and contain their own undo statements.

   **Upgrading from v1.3.0:** run `bloodzone_portal_world.sql` and the files in `sql/updates/` in name order instead
   of the install file.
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

For the UI each zone also has (all optional):
- `map_art`: the zone's world-map folder (WorldMapArea.dbc internal name, e.g. `Hilsbrad` — the client's spelling),
  used as card banners;
- `map_x` / `map_y`: where the zone sits on its continent's world map (0–1), for the world map marker;
- `icon`: the zone's own icon (SpellIcon.dbc path, e.g. `Interface\Icons\Achievement_Zone_Duskwood`).

Portal arrival points are in `bloodzone_arrivals` (see [Portal](#portal)).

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
- **Portal cooldowns live in memory:** a restart or `.reload ale` resets them.

## Rewards

When a Blood Zone ends, everyone with kills there is ranked. Ties go to whoever reached the count **first**.

| Place | Default reward |
|---|---|
| 1st | 500 gold, 2,000 honor, 3× Wintergrasp Mark of Honor (43589), 5× Potion of Speed (40211) |
| 2nd | 250 gold, 1,000 honor, 2× Wintergrasp Mark of Honor, 3× Potion of Speed |
| 3rd | 100 gold, 500 honor, 1× Wintergrasp Mark of Honor, 2× Potion of Speed |
| Everyone else with 3+ kills | 25 gold, 200 honor, 5× Runic Healing Potion (33447) |

- **Gold and items** arrive as one letter from the player's faction **herald** (`SendMail`, default stationery). It also
  works for players who are offline.
- **Honor** is added at once if the player is online. Otherwise it's stored in `bloodzone_pending_honor` and added at
  their next login. Mail can't carry honor; that's the core's rule.
- **The top 3 are announced** to everyone online. Every reward is logged in `bloodzone_reward_log`.
- **Amounts** live in `bloodzone_rewards`: `place` 1–3 or 0 (participation), `min_kills`, `gold` (in gold, not copper),
  `honor`, and up to two items. Run `.reload ale` after changes.
- **Standings** are stored in `bloodzone_standings` while the zone runs, so a restart doesn't lose them. Rows of runs
  that ended more than a day ago are deleted at load.
- **Mail texts** are `MAIL_SUBJECT` / `MAIL_TEXT` in `CONFIG` (`{player} {zone} {place} {kills} {honor} {honorNote}`).
- **Upgrading from v1.3.0:** run `sql/updates/2026_11_30_01_rewards.sql`.

## Free for all

Meant for a **PvP realm** (`GameType = 1` in `worldserver.conf`): faction against faction everywhere, free for all
inside the Blood Zone. `FFA_IN_ZONE` / `FFA_LEAVE_SECONDS` at the top of `bloodzone.lua`.

- Everyone in the zone gets the game's FFA flag (`Unit:SetFFA`), GMs excepted. The core removes it on every area
  change; `PLAYER_EVENT_ON_FFAPVP_CHANGE` (46) and `PLAYER_EVENT_ON_UPDATE_AREA` (47) put it back, and the
  once-a-minute tick re-checks everyone in the zone.
- **Safe areas:** `acore_scripts.bloodzone_safe_areas` (`area_id`, `zone_id`, `name`, `enabled`). Shipped with the
  12 sanctuary areas of the Argent Tournament (Icecrown) from `AreaTable.dbc`; add your own protected spots by area
  ID, then `.reload ale`.
- **Leaving:** the flag stays `FFA_LEAVE_SECONDS` (30), so nobody escapes by stepping over the border; it ends at once
  on a map change (teleport, hearthstone) or in a capital / Shattrath / Dalaran.
- When the zone moves, players in the old zone get the same 30 seconds.

## Portal

`bloodzone_portal.lua` (needs AIO for the button). In the Book of Grudges, **The Killing Field → Battlefield** (and the
Blood Zone card on **Call to Arms**) has an **"Open a portal"** button when you're outside the zone.

1. The server checks: a Blood Zone is running, you're not already in it, not in combat, not dead, not in a dungeon /
   battleground / arena, no portal of yours is open, the cooldown is over, and you have the gold. A refusal shows as a
   red error in the middle of the screen (and in chat).
2. You **channel for 5 seconds** (a cast bar appears). Moving, combat or death interrupts it; nothing is paid.
3. You pay **10 gold**, the cooldown (**5 minutes**) starts, and a **portal** (gameobject 900100, mage portal model)
   opens 3 yards in front of you for **60 seconds**.
4. **Only you** can use it. It takes you to the Blood Zone that is current **when you step in**, at a random arrival
   point of your faction there, or a neutral one if the zone has none for your faction.

| Setting (top of `bloodzone_portal.lua`) | Default | Meaning |
|---|---|---|
| `COST_GOLD` | 10 | Price per portal |
| `COOLDOWN_MINUTES` | 5 | Per character, from when the portal opens |
| `CHANNEL_SECONDS` | 5 | Channel before it opens |
| `LIFETIME_SECONDS` | 60 | How long the portal stays |
| `DISTANCE` | 3 | Yards in front of the player |
| `GO_ENTRY` | 900100 | The portal object (`bloodzone_portal_world.sql`) |

**Arrival points** are in `acore_scripts.bloodzone_arrivals` (`zone_id`, `team` 0 Alliance / 1 Horde / 2 anyone,
`map_id`, `x`, `y`, `z`, `o`, `name`, `enabled`). The shipped 49 points are the zones' own graveyards; graveyards
outside their zone were left out (e.g. Lakeshire, which `graveyard_zone` lists for Duskwood). `.reload ale` after
changes. Every request, portal and arrival is logged as `[BloodZonePortal]` in the worldserver log.

The portal's look is `displayId` in `gameobject_template` 900100 (4396 = the Stormwind mage portal). Use only displays
that exist in the client's `GameObjectDisplayInfo.dbc`, or the portal is invisible; template changes need a restart.

## Book of Grudges (AIO, optional)

If `aio/` (AIO) is installed, `bloodzone.lua` also drives **The Killing Field** in `addons/bloodzone_ui.lua`:
- **What's sent:** `{ zone, mapArt, mapId, mapX, mapY, icon, left (seconds), duration, inZone, kills, top, topKills,
  bonusText, standings, myPlace, myReward, rewards }`, with `AIO.Handle(player, "BloodZoneUI", "Update", state)`.
  The portal sends its own `BloodZonePortal` messages (state, cast start/stop, refusals).
- **When it's sent:**
  - at login (through `AIO.AddOnInit`, together with the addon code);
  - when a zone starts;
  - when the player enters or leaves;
  - and on every kill in the zone. A kill goes to everyone only when the top killer or their count changed; otherwise
    only to the killer.
- **The timer** counts down on the client (`GetTime()`), so there's no per-second traffic.
- **No AIO installed:** the script works exactly as without the frame (`pcall(require, "AIO")`).

## Uninstalling

1. Delete `bloodzone/bloodzone.lua` and `bloodzone/bloodzone_portal.lua`, then `.reload ale`. Then `.bloodzone` no
   longer exists, and the next restart leaves every event off.
2. Run the undo statements at the top of `sql/bloodzone_world.sql` and `sql/bloodzone_portal_world.sql`, and drop the
   `bloodzone_*` tables in `acore_scripts` (zones, state, messages, rewards, standings, reward_log, pending_honor,
   arrivals).

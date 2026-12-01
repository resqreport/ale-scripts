# ALE scripts

Custom server-side Lua systems for an **AzerothCore WotLK 3.3.5a** free-for-all PvP / roleplay realm, written for
**[ALE](https://github.com/azerothcore/mod-ale)** (AzerothCore Lua Engine).

Everything here is pure Lua plus SQL: no C++ changes and no core rebuild. All you need is a worldserver with mod-ale
compiled in.

## Systems

| System | What it does | Status | Docs |
|---|---|---|---|
| **Chaos Welcome** | A real (offline) character whispers each player a dark, battle-focused greeting shortly after login. Faction-specific messages, placeholders, no repeats, relog cooldown. | v1.0.0, ready to deploy | [`welcome/README.md`](welcome/README.md) |
| **PvP Kill Tracker** | Records open-world player kills with farm protection and level-gap rules: kills, deaths, streaks. **XP from PvP** (honor at the cap), herald whispers and server-wide announcements for streaks, a leaderboard view for a website. With AIO: the Rampage section of the Book of Grudges. | v1.4.0, ready to deploy | [`pvp/README.md`](pvp/README.md) |
| **Blood Zone** | One open-world zone at a time is the hot zone for 2 hours and **free for all** (on a PvP realm): double XP/honor for kills, its own decorations (game event) and weather, announcements, a buff with timer and kill count, **rewards** for the best killers, and a **portal** that takes a player there. With AIO: The Killing Field in the Book of Grudges and the zone on the world map. Survives restarts. | v1.4.0, ready to deploy | [`bloodzone/README.md`](bloodzone/README.md) |
| **Book of Grudges** (AIO UI) | One window for all systems, a rebuild of the 3.3.5a Achievements window: category list, picture cards, a Call to Arms page that suggests what to do now, icons from the client's own data. One minimap button and a Chaos bar. **Reward toasts** (the 3.3.5 achievement alert with a reward strip) for bounties, Pact tiers, contracts and Killing Field places. Also keeps the XP bar visible above level 80. | v1.6.0 | [`addons/README.md`](addons/README.md) |
| **Blood Pact + Contracts** | A 4-week season pass per account (30 tiers of rewards) filled by daily contracts (PvP and world tasks) and PvP. With AIO: the Pact band and two sections in the Book of Grudges. | v1.5.0 | [`pact/README.md`](pact/README.md) |
| **Bounties** | The realm's bounties on big kill streaks and player-funded bounties (anonymous, 10% fee, 24 h), collected with a counted kill. With AIO: Most Wanted posters in the Book of Grudges and every wanted head on the world map. | v1.6.0 | [`bounty/README.md`](bounty/README.md) |
| **The War Table** | Send Cutthroats (companions) on timed missions from a window: types and specialties, danger and an Infirmary, Plunder, gold, Marks, honor and loot. Per character, playable from Flask later (request queue). | v1.7.0, GMs only while testing | [`warband/README.md`](warband/README.md) |
| **mod-talent-cap** (C++ module) | Caps talent points (default 71) for realms above level 80, on every path including dual-spec switches. | v1.0.0 | [`modules/mod-talent-cap/README.md`](modules/mod-talent-cap/README.md) |
| **chat_utils** (shared) | Whispers from a real character or a made-up name, server-wide lines, placeholders, zone names. | v1.1.0 | [`utilities/README.md`](utilities/README.md) |

## Layout

```text
lua_scripts/            ← this repository = your worldserver's ALE.ScriptPath folder
├── README.md
├── LICENSE
├── CHANGELOG.md
├── utilities/          ← shared helpers, used by several systems
│   ├── chat_utils.lua
│   ├── chaos_toast.lua  ← Toast.Send: reward toasts for AIO players (chat fallback for the rest)
│   ├── zone_bounds.lua  ← zone map bounds (from WorldMapArea.dbc): world X/Y -> spot on the zone map
│   └── README.md
├── bloodzone/          ← rotating Blood Zone (Lua + SQL for acore_world and acore_scripts)
├── bounty/             ← streak bounties and player bounties
├── pact/               ← Blood Pact season pass and daily Contracts
├── pvp/                ← PvP Kill Tracker, PvP XP, Rampage UI state
├── warband/            ← The War Table: companion missions (Lua + SQL)
├── addons/             ← our AIO addons (client UI sent by the server; needs aio/)
├── aio/                ← AIO by Rochet2 (third-party, GPL-2.0, locally patched)
├── modules/            ← AzerothCore C++ modules (need a core rebuild; ALE ignores them)
│   └── mod-talent-cap/
├── progression/sql/    ← one-time core data (e.g. level 81–90 tables)
└── welcome/            ← one folder per system: Lua, README, SQL
    ├── welcome_system.lua
    ├── README.md
    └── sql/
        ├── welcome_install.sql     ← fresh install
        └── updates/                ← upgrades, run in name order
```

## Installing

Pick **one** of these:

- **The whole repository:** clone it as your `lua_scripts` folder, next to the worldserver binary or wherever
  `ALE.ScriptPath` in `worldserver.conf` points:
  ```bash
  cd /path/to/azerothcore/env/dist/bin
  git clone <this repository> lua_scripts
  ```
  If you already have a `lua_scripts` folder, clone somewhere else and copy the system folders you want into it.
- **One system:** copy its folder plus `utilities/` into your `lua_scripts`.

Then follow the system's own README (database tables, settings), and type `.reload ale` or restart the worldserver.

`extensions/` (ObjectVariables, StackTracePlus, …) isn't part of this repository: mod-ale installs it itself.

## C++ modules

A few things can't be done from Lua, because ALE doesn't expose the core hook. Those live in `modules/` as normal
AzerothCore modules. AzerothCore builds modules from `azerothcore/modules/`, so link (or copy) each one there and
rebuild:

```bash
ln -s /path/to/lua_scripts/modules/mod-talent-cap /path/to/azerothcore/modules/mod-talent-cap
cd /path/to/azerothcore/build && cmake .. && make -j<jobs> && make install
```

Each module's README covers its config file and options.

## Core data (`progression/sql/`)

One-time SQL for the core databases, e.g. `level_cap_90.sql` adds the level 81–90 rows needed for
`MaxPlayerLevel = 90`. Each file explains what it changes and includes undo statements.

## AIO (optional, for custom UI)

`aio/` is **AIO by Rochet2** (https://github.com/Rochet2/AIO, commit `087e279`). It's third-party, under
**GPL-2.0** (see `aio/LICENSE`), with one local security patch documented in `aio/PATCHES.md`. It lets the server send
UI addons to players. Our addons are in `addons/`.

- **Players** install the `AIO_Client` addon once (from the AIO repository) into `Interface/AddOns/`. Never put it in
  `lua_scripts/`: its `AIO.lua` would clash by name with the server's.
- **Everything works without AIO.** The scripts load it with `pcall(require, "AIO")`, and players without the client
  addon still get the in-game messages and buffs.

## Rules for scripts in this repository

These keep the systems working together in one `lua_scripts` tree:

- **Unique filenames across the whole tree.** ALE refuses a second file with the same name, even in another folder.
- **`require("bare_name")`**, never `require("folder.bare_name")`: the second form runs the file twice.
- **ALE loads every `.lua` file automatically**, in any subfolder. Other extensions (`.md`, `.sql`) and anything inside a
  folder starting with `.` are ignored.
- **Custom data goes in the `acore_scripts` database**, in tables prefixed with the system's folder name (`welcome_*`).
- Each system ships an **install SQL** for fresh installs, plus **dated update files** for existing ones.

## Requirements

- AzerothCore (WotLK 3.3.5a) with mod-ale. Developed with LuaJIT.
- MySQL 8.x.

## Licence

[MIT](LICENSE), except `aio/`, which keeps its own GPL-2.0 licence.

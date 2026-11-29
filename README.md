# ALE scripts

Custom server-side Lua systems for an **AzerothCore WotLK 3.3.5a** free-for-all PvP / roleplay realm, written for
**[ALE](https://github.com/azerothcore/mod-ale)** (AzerothCore Lua Engine).

Everything here is pure Lua plus SQL: no C++ changes and no core rebuild. All you need is a worldserver with mod-ale
compiled in.

## Systems

| System | What it does | Status | Docs |
|---|---|---|---|
| **Chaos Welcome** | A real (offline) character whispers each player a dark, battle-focused greeting shortly after login. Faction-specific messages, placeholders, no repeats, relog cooldown. | v1.0.0, ready to deploy | [`welcome/README.md`](welcome/README.md) |
| **PvP Kill Tracker** | Records open-world player kills with farm protection and level-gap rules: kills, deaths, streaks. **XP from PvP** (honor at the cap), herald whispers and server-wide announcements for streaks, a leaderboard view for a website. | v1.2.0, ready to deploy | [`pvp/README.md`](pvp/README.md) |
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
│   └── README.md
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

[MIT](LICENSE)

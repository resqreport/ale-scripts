# PvP Kill Tracker — kills, streaks, announcements, leaderboard

A **pure Lua** system for **AzerothCore 3.3.5a + ALE** (`mod-ale`), built for a free-for-all PvP realm.

- Records every open-world player-vs-player kill, and keeps lifetime stats per character: **kills, deaths, current
  streak, best streak**.
- **Farm protection:** repeat kills, kills on much lower levels, and kills between players on the same IP don't count.
- **Pet, demon, totem and guardian kills** are credited to their owner.
- **Announcements:**
  - The killer's faction herald whispers them at streak milestones.
  - Big streaks, and big streaks being ended, are announced to everyone online.
- **Website-ready:** a `pvp_top_killers` view gives you a top 15 with one query.
- No C++ changes, no core rebuild.

```text
[Kaboom] whispers: Five kills without dying, Gorehowl. People in Ashenvale are starting to say your name quietly.
Gorehowl has killed 10 players without dying. Somebody should do something about that.
Slayer ended Gorehowl's streak of 12 kills. Every hero falls eventually.
```

---

## Contents

1. [Requirements](#requirements)
2. [Files](#files)
3. [Installation](#installation)
4. [Rules: what counts](#rules-what-counts)
5. [Announcements](#announcements)
6. [Configuration](#configuration)
7. [Managing announcement texts](#managing-announcement-texts)
8. [Database tables](#database-tables)
9. [Website / leaderboard queries](#website--leaderboard-queries)
10. [Using the stats from other scripts](#using-the-stats-from-other-scripts)
11. [How it works](#how-it-works)
12. [Performance](#performance)
13. [Known limitations](#known-limitations)
14. [Troubleshooting / FAQ](#troubleshooting--faq)
15. [Uninstalling](#uninstalling)

---

## Requirements

| Requirement | Notes |
|---|---|
| AzerothCore (WotLK 3.3.5a) | Developed against current `master` (Nov 2026). |
| [mod-ale](https://github.com/azerothcore/mod-ale) | `ALE.Enabled = 1`. Tested with LuaJIT. |
| MySQL 8.0.19+ | Uses `INSERT … AS new ON DUPLICATE KEY UPDATE`. Developed on 8.4. |
| `utilities/chat_utils.lua` | From this repository: herald whispers and text helpers. |
| Herald characters (recommended) | The same two characters the [welcome system](../welcome/README.md#3-create-the-herald-characters) uses. Without them, whispers come from `The Chaos Herald`. |
| An FFA realm (optional) | Built for `GameType = 16` in `worldserver.conf`, but it counts any player-vs-player kill the core reports. |

---

## Files

```text
lua_scripts/
├── utilities/chat_utils.lua      ← REQUIRED (shared helpers)
└── pvp/
    ├── pvp_tracker.lua           ← the system
    ├── README.md                 ← this file
    └── sql/pvp_install.sql       ← tables, view, 26 announcement texts
```

Filenames must be unique across your whole `lua_scripts/` tree, and the helper is loaded with
`require("chat_utils")`. See the [repository README](../README.md#rules-for-scripts-in-this-repository).

---

## Installation

1. **Tables:**
   ```bash
   mysql -u root -p < lua_scripts/pvp/sql/pvp_install.sql
   ```
   This creates `pvp_player_stats`, `pvp_kill_log`, `pvp_messages` and the view `pvp_top_killers` in `acore_scripts`.
   It's safe to re-run.
2. **Permissions:** the worldserver's world-DB user (`WorldDatabaseInfo`) needs
   `SELECT, INSERT, UPDATE, DELETE` on `acore_scripts`. See the comment at the end of the SQL file.
3. **Heralds:** set up as in the welcome system (`CONFIG.HERALDS` in `utilities/chat_utils.lua`). Optional.
4. **Copy** `utilities/` and `pvp/` into `lua_scripts/`, then `.reload ale` or restart.
5. **Test:**
   - The worldserver output shows `[PvpTracker] 26 announcement texts loaded.` and `[PvpTracker] Loaded.`
   - Under systemd these lines can arrive late. Check the database instead, as shown below.
   - Kill a player in the open world, then:
     ```sql
     SELECT killer_name, victim_name, counted, skip_reason FROM acore_scripts.pvp_kill_log ORDER BY id DESC LIMIT 5;
     ```

---

## Rules: what counts

A kill is **counted** (adds to the killer's kills and streak, and to the victim's deaths) only if **all** of these hold:

| Rule | Default | `skip_reason` if broken |
|---|---|---|
| Open world: not a dungeon, raid, battleground or arena | always | not logged at all |
| Not the same killer → victim again within `REPEAT_KILL_SECONDS` | 600 s (10 min) | `repeat` |
| Victim no more than `MAX_LEVEL_GAP` levels below the killer | 10 | `low_level` |
| Killer and victim not on the same IP (`SKIP_SAME_IP`) | on | `same_ip` |

- **Faction doesn't matter:** Horde killing Horde counts the same.
- **Pet kills count for the owner** (`by_pet = 1` in the log).
- **Any death ends the victim's streak:** to a player (counted or not), a creature, falling, drowning, lava.
- **`deaths` only counts deaths to counted kills,** so someone being farmed doesn't get their K/D ruined, and a fall
  doesn't count as a PvP death.
- **There's no same-account check, because it can't happen:** only one character per account can be online at a time.
- **Kills in instances** are neither counted nor logged, but they still end the victim's streak.

> Testing with two game clients on one PC? Every kill is `same_ip`. Set `SKIP_SAME_IP = false` while testing, and set it
> back afterwards.

---

## Announcements

Only **counted** kills trigger announcements.

| When | Who sees it | How |
|---|---|---|
| The killer's streak reaches a value in `WHISPER_AT` (3, 5, 10, 15, 25, 50) | The killer | Whisper from their faction's herald |
| The killer's streak reaches a value in `WORLD_AT` (10, 25, 50) | Everyone online | A red system line, no `[SERVER]` tag |
| A counted kill ends a streak of `ENDED_MIN` (10) or more | Everyone online | A red system line |

If a kill both ends a big streak and reaches a milestone, the "streak ended" line comes first.

---

## Configuration

At the top of `pvp/pvp_tracker.lua`. After changing anything, `.reload ale`.

```lua
local CONFIG = {
    REALM_ID = 1,
    REPEAT_KILL_SECONDS = 600,
    MAX_LEVEL_GAP = 10,
    SKIP_SAME_IP = true,
    LOG_KEEP_DAYS = 90,      -- kill log rows older than this are deleted at load; 0 = keep all
    DEBUG = false,           -- print every kill decision (see "Known limitations" about systemd)

    ANNOUNCE = {
        ENABLED = true,
        WHISPER_AT = { 3, 5, 10, 15, 25, 50 },
        WORLD_AT = { 10, 25, 50 },
        ENDED_MIN = 10,               -- 0 = never announce ended streaks
        WORLD_COLOR = "|cffff4040",   -- |cffRRGGBB
        FALLBACK_SENDER_NAME = "The Chaos Herald",
    },
    ...table names...
}
```

You can add any milestone, for example `WHISPER_AT = { 3, 5, 10, 15, 25, 50, 75, 100 }`. For a milestone without its own
texts, the fallback texts (`streak = 0`) are used.

---

## Managing announcement texts

All texts are in `acore_scripts.pvp_messages`. **They're loaded into memory when the script loads**, so after
changing them, type `.reload ale`.

| Column | Meaning |
|---|---|
| `type` | `whisper` (herald → killer), `world` (milestone, everyone), `ended` (streak ended, everyone) |
| `streak` | `whisper`/`world`: the exact milestone the text is for; `0` = fallback for any milestone without its own texts. `ended`: the **minimum** ended streak. The highest bracket that fits is used, so with rows at 10 and 25, ending a 30 streak uses the 25 texts. |
| `team_id` | `0` Alliance, `1` Horde, `NULL` both (the killer's faction) |
| `message` | Text, max 255 characters |
| `enabled` | 1 = used, 0 = skipped |

**Placeholders:**

| Placeholder | Becomes |
|---|---|
| `{player}` | the killer |
| `{victim}` | the victim |
| `{streak}` | the killer's new streak (`whisper`/`world`), or the streak that was ended (`ended`) |
| `{zone}` | the zone of the kill. Texts with `{zone}` are skipped if it's unknown. |
| `{class}`, `{race}` | the killer's, from the client data in English |

When several texts match, one is chosen at random.

```sql
-- Add a whisper for streak 75 (also add 75 to WHISPER_AT)
INSERT INTO acore_scripts.pvp_messages (type, streak, message)
VALUES ('whisper', 75, 'Seventy-five, {player}. Even the spirit healers are tired of you.');

-- Horde-only fallback whisper
INSERT INTO acore_scripts.pvp_messages (type, streak, team_id, message)
VALUES ('whisper', 0, 1, '{streak} in a row, {player}. Orgrimmar would be proud, if it knew you.');
```

Writing tips (same voice as the welcome system):
- **Tone:** rough but grammatical.
- **Place names:** full and capitalised, exactly as the game spells them.
- **Articles:** never write "a {race}" or "a {streak}". "Orc", "Undead", "8" and "80" all need "an", so
  rephrase instead: "a streak of {streak} kills".

---

## Database tables

### `pvp_player_stats`: one row per character

| Column | Meaning |
|---|---|
| `realm_id`, `character_guid` | Primary key |
| `character_name`, `team_id`, `race`, `class`, `level` | Copied on every kill or death, so a website needs no other table. `race`/`class` are DBC ids. |
| `kills` | Counted kills |
| `deaths` | Deaths to counted kills |
| `current_streak` | Counted kills since the last death of any kind |
| `best_streak` | Highest streak ever |
| `last_kill_at`, `last_death_at`, `updated_at` | Timestamps |

Indexes: `idx_kills (realm_id, kills)`, `idx_best_streak (realm_id, best_streak)`.

### `pvp_kill_log`: one row per open-world PvP kill

`id`, `realm_id`, `killed_at`, `killer_guid/name/level/team`, `victim_guid/name/level/team`, `map_id`, `zone_id`,
`by_pet`, `counted`, `skip_reason` (`repeat`, `low_level`, `same_ip`, or NULL when counted).

Indexes: `idx_pair (realm_id, killer_guid, victim_guid, killed_at)` for the repeat check, and `idx_killed_at`. Rows
older than `LOG_KEEP_DAYS` are deleted when the script loads.

### `pvp_messages`: announcement texts

See [Managing announcement texts](#managing-announcement-texts).

### `pvp_top_killers`: view

Characters with at least one kill, sorted by kills, then best streak, then fewest deaths. Adds
`kd_ratio = kills / max(deaths, 1)`.

---

## Website / leaderboard queries

Give the website its **own read-only MySQL user**. Don't use the worldserver's.

```sql
CREATE USER 'website'@'localhost' IDENTIFIED BY '…';
GRANT SELECT ON acore_scripts.pvp_top_killers TO 'website'@'localhost';
GRANT SELECT ON acore_scripts.pvp_kill_log TO 'website'@'localhost';
```

```sql
-- Top 15 killers
SELECT character_name, team_id, race, class, level, kills, deaths, kd_ratio, best_streak
FROM acore_scripts.pvp_top_killers WHERE realm_id = 1 LIMIT 15;

-- Top 15 by best streak
SELECT character_name, best_streak, kills FROM acore_scripts.pvp_top_killers
WHERE realm_id = 1 ORDER BY best_streak DESC, kills DESC LIMIT 15;

-- Most dangerous right now (current streaks)
SELECT character_name, current_streak FROM acore_scripts.pvp_top_killers
WHERE realm_id = 1 AND current_streak > 0 ORDER BY current_streak DESC LIMIT 10;

-- Recent kills feed
SELECT killed_at, killer_name, victim_name, zone_id FROM acore_scripts.pvp_kill_log
WHERE realm_id = 1 AND counted = 1 ORDER BY killed_at DESC LIMIT 20;
```

Map ids to names on the website side:
- **Teams:** 0 = Alliance, 1 = Horde.
- **Races:** 1 Human, 2 Orc, 3 Dwarf, 4 Night Elf, 5 Undead, 6 Tauren, 7 Gnome, 8 Troll, 10 Blood Elf, 11 Draenei.
- **Classes:** 1 Warrior, 2 Paladin, 3 Hunter, 4 Rogue, 5 Priest, 6 Death Knight, 7 Shaman, 8 Mage, 9 Warlock, 11 Druid.
- **Zones:** `zone_id` is an `AreaTable.dbc` id.

---

## Using the stats from other scripts

```lua
local PvpTracker = require("pvp_tracker")

local stats = PvpTracker.GetStats(player)   -- { kills, deaths, streak, best } (a copy)
if stats and stats.streak >= 10 then
    -- e.g. a bounty system puts a price on this player's head
end
```

---

## How it works

| ALE event | ID | What the tracker does |
|---|---|---|
| `PLAYER_EVENT_ON_KILL_PLAYER` | 6 | A player landed the killing blow → `HandleKill(killer, victim)` |
| `PLAYER_EVENT_ON_KILLED_BY_CREATURE` | 8 | If the creature has a player owner (pet, totem, guardian) → `HandleKill(owner, victim, byPet)`; otherwise a PvE death that only ends the streak |
| `PLAYER_EVENT_ON_REPOP` | 35 | Spirit released → ends the streak (catches falling, drowning…) |
| `PLAYER_EVENT_ON_LOGIN` / `LOGOUT` | 3 / 4 | Load / drop the character's stats in the memory cache |

The core only reports a "player kill" when the killer is the player personally (`Unit::Kill`). A pet's killing blow
arrives as "killed by creature". That's why event 8 is needed.

`HandleKill`:
1. Checks the rules. The cheap checks come first; the repeat check is one indexed query.
2. Writes the log row.
3. Updates the cache.
4. Writes both characters' stats with absolute values (async upsert).
5. Announces.

---

## Performance

- **Per kill:** one indexed `SELECT` (repeat check), plus 2–3 asynchronous writes. Announcements read from memory.
- **Per login:** one primary-key `SELECT`.
- **At load:** the messages (one query), the stats of everyone online, and one `DELETE` to prune the log.
- **No timers and no polling.** Server-wide announcements loop over the online players only at milestones.

---

## Known limitations

- **A death with no killer, followed by a resurrection without releasing,** doesn't end the streak. ALE has no
  player-death event without a killer, so the tracker relies on the spirit release (event 35).
- **A mind-controlled player** who lands a killing blow counts as the killer.
- **Console output can be late:** under systemd, worldserver console output is buffered, so `DEBUG` lines and load
  messages can arrive late. Check the database instead.
- **Texts are cached:** changes to `pvp_messages` need `.reload ale`.
- **No announcement for big streaks lost to creatures or falls:** only player kills trigger the "streak ended" line.

---

## Troubleshooting / FAQ

**Kills are logged with `counted = 0`.**
Look at `skip_reason`. `same_ip` while testing on one PC is expected. See [Rules](#rules-what-counts).

**Nothing is logged at all.**
- Was the kill in an instance? Those aren't logged.
- Is the script loaded? Run `.reload ale`.
- Does the world-DB user have rights on `acore_scripts`?

**Whispers come from "The Chaos Herald".**
No herald character was found for the killer's faction. Check `CONFIG.HERALDS` in `chat_utils.lua`.

**No announcement at a milestone.**
- Is the value in `WHISPER_AT` / `WORLD_AT`?
- Is there an enabled text for it, or a fallback with `streak = 0`?
- Did you `.reload ale` after editing the texts?

**SQL error near `AS new`.**
Your MySQL is older than 8.0.19.

**Reset all stats (new season):**
```sql
TRUNCATE acore_scripts.pvp_player_stats;
TRUNCATE acore_scripts.pvp_kill_log;
```
Then `.reload ale`, so the memory cache of online players is reloaded too. This permanently deletes all stats.

---

## Uninstalling

1. Delete `pvp/pvp_tracker.lua`, then `.reload ale`.
2. Optionally drop the data (permanent):
   ```sql
   DROP VIEW acore_scripts.pvp_top_killers;
   DROP TABLE acore_scripts.pvp_messages, acore_scripts.pvp_kill_log, acore_scripts.pvp_player_stats;
   ```

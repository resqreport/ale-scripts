# Chaos Welcome — login greetings whispered by a real character

A small **pure Lua** system for **AzerothCore 3.3.5a + ALE** (AzerothCore Lua Engine, `mod-ale`).

Shortly after a character logs in, someone whispers them. That someone is a **real character**, the faction "herald".
The message reads like a player wrote it: rough, darkly funny and battle-focused, written for an RP-PvP realm.

```text
[Kaboom] whispers: Another Orc Warrior ready for war. Good. The graveyards in Hillsbrad Foothills were getting lonely.
[Pawfurry] whispers: You woke up in Duskwood, Elara. Try to leave it with more enemy corpses than you found.
```

The herald's name is a real, clickable player name, exactly like a whisper from another player. The herald never has
to be logged in.

- **No C++ changes and no core rebuild:** just Lua files and three database tables.
- **Feels human:**
  - The whisper arrives after a **random** delay, 45–180 seconds by default, never on a fixed beat.
  - Horde and Alliance get **their own herald and their own messages**, plus a shared pool.
  - Messages can use the character's **name, race, class and current zone**.
- **Database driven:** add, edit or disable messages with plain SQL, with no Lua changes and no reload.
- **No repeats:** each character gets every message it's eligible for once before anything repeats.
- **No relog spam:** a character is greeted at most once every 6 hours (configurable). Relogging four times in ten
  minutes gets one greeting, not four.
- **Fail-safe:** if the herald characters are missing, the message comes from a named sender (`The Chaos Herald`), or
  as a yellow system message if that fails too.

---

## Contents

1. [Requirements](#requirements)
2. [Files](#files)
3. [Installation](#installation)
4. [Upgrading an older install](#upgrading-an-older-install)
5. [Configuration](#configuration)
6. [Managing messages](#managing-messages)
7. [Writing good messages](#writing-good-messages)
8. [Database tables](#database-tables)
9. [How it works](#how-it-works)
10. [Performance](#performance)
11. [Known limitations](#known-limitations)
12. [Troubleshooting / FAQ](#troubleshooting--faq)
13. [Uninstalling](#uninstalling)

---

## Requirements

| Requirement | Notes |
|---|---|
| AzerothCore (WotLK 3.3.5a) | Developed against current `master` (Nov 2026). |
| [mod-ale](https://github.com/azerothcore/mod-ale) | Compiled into your worldserver with `ALE.Enabled = 1`. Tested with LuaJIT. |
| MySQL 8.x | Developed on MySQL 8.4. |
| A database the worldserver can reach | Default: `acore_scripts`, accessed through the **world** DB connection with fully qualified names (`acore_scripts.welcome_messages`). |
| Two herald characters (recommended) | Normal characters you create with the game client: one Alliance, one Horde. |

This is **not** an original Eluna or TrinityCore script. It uses these ALE functions: `CreatePacket`,
`WorldPacket:Write*`, `Player:SendPacket`, `GetPlayerGUID`, `CharDBQuery`, `WorldDBQuery`, `Player:RegisterEvent`,
`Player:GetTeam`, `Unit:GetClassAsString`, `Unit:GetRaceAsString`, `WorldObject:GetZoneId` and `GetAreaName`. If your ALE
build is very old or heavily modified, check that these exist.

---

## Files

```text
lua_scripts/
├── utilities/
│   ├── chat_utils.lua        ← shared chat helpers (herald whispers); REQUIRED
│   └── README.md             ← chat_utils API reference
└── welcome/
    ├── welcome_system.lua    ← the welcome system
    ├── README.md             ← this file
    └── sql/
        ├── welcome_install.sql   ← fresh install: tables + 55 default messages
        └── updates/              ← upgrades for older installs only, run in name order
            ├── 2026_11_28_01_team_id_and_new_messages.sql
            └── 2026_11_28_02_character_state.sql
```

The folder names don't matter to ALE: it loads every `.lua` file under `lua_scripts/`, in any subfolder. Two things
do matter:

- **Filenames must be unique** across your whole `lua_scripts/` tree. ALE refuses a second `chat_utils.lua` or
  `welcome_system.lua`, even in another folder.
- The script loads the helper with `require("chat_utils")`, by its **bare filename**. Don't change it to
  `require("utilities.chat_utils")`: that makes the file run twice.

ALE ignores non-Lua files such as `README.md` and `.sql`, so they're safe to keep in `lua_scripts/`.

---

## Installation

### 1. Create the tables and load the default messages

```bash
mysql -u root -p < lua_scripts/welcome/sql/welcome_install.sql
```

The script creates the `acore_scripts` database if it doesn't exist, plus all three tables, and inserts 55 default
messages: 20 Horde, 20 Alliance and 15 for both. You can run it again safely: it never overwrites existing rows.

### 2. Let the worldserver reach the tables

The script uses the worldserver's **world** database connection (`WorldDatabaseInfo` in `worldserver.conf`). That
MySQL user needs rights on `acore_scripts`:

```sql
GRANT SELECT, INSERT, UPDATE, DELETE ON `acore_scripts`.* TO 'acore'@'localhost';
```

Replace `'acore'@'localhost'` with the user in your `WorldDatabaseInfo`. If you'd rather keep the tables inside
your world database, see [Configuration](#configuration).

### 3. Create the herald characters

The heralds are ordinary characters that "send" the whispers. They never need to be online.

1. Create a separate account that nobody plays, for example from the worldserver console:
   ```text
   account create heralds SomeLongRandomPassword
   ```
   The account's GM level doesn't matter; level 0 is fine.
2. Log in to that account with the game client and create:
   - **one Alliance character** (any race or class) for Alliance players, and
   - **one Horde character** for Horde players.
3. Log out and never use the account again. Don't delete or rename these characters. If you do, update
   `CONFIG.HERALDS` (next step).

Choose race and class to fit the voice: the default messages assume a Night Elf druid for the Alliance (it mentions
its bear form and claws) and a Troll hunter for the Horde (arrows).

> **Names must contain only letters A–Z / a–z.** As a safety measure, `chat_utils.lua` ignores names with any other
> character, such as accented letters, before using them in SQL.

### 4. Tell `chat_utils.lua` the herald names

Open `utilities/chat_utils.lua` and edit:

```lua
local CONFIG = {
    HERALDS = {
        [0] = "Pawfurry", -- Alliance
        [1] = "Kaboom",   -- Horde
    },
}
```

`0` is Alliance and `1` is Horde (AzerothCore's `TeamId`). Each player gets whispers from the herald of their own
faction. You can use the same name for both if you want one herald for everyone.

### 5. Copy the files and load them

Copy `utilities/` and `welcome/` into the `lua_scripts/` folder next to your worldserver binary (or wherever
`ALE.ScriptPath` points), then either:

- restart the worldserver, or
- type `.reload ale` in game (GM) or in the worldserver console.

You should see this in the worldserver output:

```text
[ChatUtils] Herald for team 0: Pawfurry (guid 2).
[ChatUtils] Herald for team 1: Kaboom (guid 3).
[ChaosWelcome] Loaded.
```

### 6. Test

Log in with a normal character and wait up to **3 minutes**. You should get a whisper from your faction's herald.

Testing again with the same character? It won't be greeted for the next 6 hours (the cooldown). See
[Troubleshooting](#troubleshooting--faq) for how to clear it.

> `.reload ale` doesn't replay login events for players who are already online. Log out and back in to test.

---

## Upgrading an older install

Already running an older version? **Don't run the install file.** Run the files in `sql/updates/` that you haven't
run yet, **in name order**, and do it **before** loading the new Lua:

```bash
mysql -u root -p acore_scripts < lua_scripts/welcome/sql/updates/2026_11_28_01_team_id_and_new_messages.sql
mysql -u root -p acore_scripts < lua_scripts/welcome/sql/updates/2026_11_28_02_character_state.sql
```

| Update | Needed if… | What it does |
|---|---|---|
| `2026_11_28_01_team_id_and_new_messages` | your `welcome_messages` has no `team_id` column | Adds `team_id` and replaces the `idx_enabled` index with `idx_enabled_team`. **Disables** all existing messages (kept, not deleted) and inserts the 55 new ones. Run it **once** only. |
| `2026_11_28_02_character_state` | you have no `welcome_character_state` table | Creates the cooldown table. Safe to re-run. |

Players' history is kept. To switch back to the old messages, see the comment at the top of update 01. Also add
`UPDATE` to the GRANT from [step 2](#2-let-the-worldserver-reach-the-tables) if your world DB user doesn't have it.

> Load order matters: the new Lua expects the new tables. Running it against an old database gives an SQL error such
> as "Unknown column 'm.team_id'" or "Table '…welcome_character_state' doesn't exist", and no messages are sent.

---

## Configuration

### `welcome/welcome_system.lua`

```lua
local CONFIG = {
    LOGIN_EVENT = 3,          -- PLAYER_EVENT_ON_LOGIN; don't change
    DELAY_MIN = 45000,        -- earliest whisper after login, in ms (45 s)
    DELAY_MAX = 180000,       -- latest whisper after login, in ms (3 min)
    COOLDOWN_HOURS = 6,       -- greet a character at most once per 6 hours (0 = every login)
    REALM_ID = 1,             -- your realm id (auth DB realmlist.id); keeps history apart per realm
    SENDER_NAME = "The Chaos Herald", -- fallback sender if no herald character is found
    MESSAGE_TABLE = "acore_scripts.welcome_messages",
    HISTORY_TABLE = "acore_scripts.welcome_message_history",
    STATE_TABLE = "acore_scripts.welcome_character_state"
}
```

After changing anything here, type `.reload ale`. No restart is needed.

- **`DELAY_MIN` / `DELAY_MAX`**: a new random value is picked for every login. Keep `DELAY_MIN` at 10 seconds or more,
  because a whisper that arrives during the loading screen can go unnoticed. Set both to the same value for a fixed
  delay.
- **`COOLDOWN_HOURS`**: counted from the last greeting that was actually **sent**. If a player logs out before the
  delayed whisper arrives, nothing was sent, so their next login can still be greeted. Decimals work (`0.5` is 30
  minutes). The cooldown is per character: switching to an alt can still get that alt a greeting.
- **`REALM_ID`**: only matters if several realms share one `acore_scripts` database. Give each realm's copy its own id.
- **Tables in your world database instead:** create the three tables in `acore_world` (change the `USE` line in the SQL
  file) and drop the `acore_scripts.` prefix from the three table names. Then no extra
  GRANT is needed.

### `utilities/chat_utils.lua`

Only `CONFIG.HERALDS` (see [Installation step 4](#4-tell-chat_utilslua-the-herald-names)).

---

## Managing messages

Everything is in `welcome_messages`. Changes take effect on the **next login**, with no reload needed, because the script
reads the table each time it sends a message.

| `team_id` | Who gets it |
|---|---|
| `0` | Alliance characters only (sent by the Alliance herald) |
| `1` | Horde characters only (sent by the Horde herald) |
| `NULL` | Everyone |

**Placeholders**, replaced when the message is sent:

| Placeholder | Becomes | Example |
|---|---|---|
| `{player}` | Character name | `Thrallson` |
| `{class}` | Class, from the client data | `Warrior`, `Death Knight` |
| `{race}` | Race, from the client data | `Orc`, `Night Elf`, `Undead` |
| `{zone}` | Zone the character is in when the whisper is sent | `Duskwood`, `Stormwind City`, `Warsong Gulch` |

If the zone is unknown, messages containing `{zone}` are skipped for that whisper, so a player never sees a literal
`{zone}`. Unknown placeholders such as `{guild}` are left as typed.

```sql
-- Add a Horde-only message
INSERT INTO acore_scripts.welcome_messages (message, team_id, category)
VALUES ('{player}, the Crossroads is under attack again. Bring something sharp.', 1, 'battle');

-- Add a message for everyone
INSERT INTO acore_scripts.welcome_messages (message, team_id, category)
VALUES ('A {class} in {zone}? Bold choice, {player}.', NULL, 'zone');

-- Disable a message without deleting it
UPDATE acore_scripts.welcome_messages SET enabled = 0 WHERE id = 12;

-- Disable a whole category
UPDATE acore_scripts.welcome_messages SET enabled = 0 WHERE category = 'dark';

-- See what's there
SELECT id, team_id, category, enabled, message FROM acore_scripts.welcome_messages ORDER BY team_id, id;
```

- `category` is a free-text label for your own organisation. The script doesn't use it. The default set uses
  `greeting`, `battle`, `taunt`, `ffa`, `zone` and `dark`.
- To let **one character** see all messages again from the start:
  `DELETE FROM acore_scripts.welcome_message_history WHERE character_guid = <guid>;`
- To clear **one character's** cooldown (for example while testing):
  `DELETE FROM acore_scripts.welcome_character_state WHERE character_guid = <guid>;`

---

## Writing good messages

The whole point is that the greeting reads like a **person** typed it. The default set follows these rules:

- **Rough tone, correct grammar.** Insults and dark jokes are fine; spelling mistakes and chat abbreviations ("u",
  "ur", "lol") are not.
- **Full, capitalised place names**, exactly as the game spells them: `Orgrimmar`, `Stormwind City`,
  `Hillsbrad Foothills`, `The Crossroads`. No nicknames like "Org" or "SW".
- **Race names are capitalised** too (`Night Elf`, `Gnome`), matching what `{race}` produces.
- **Never write "a {race}".** Orc and Undead start with a vowel, so it would come out as "a Orc". Use "another {race}",
  "the last {race}" and so on instead. "a {class}" is always fine: every class name starts with a consonant.
- **Don't assume it's a returning character.** The same pool greets brand-new characters, so avoid "welcome back" or
  "since you last logged in".
- **Respect safe zones.** On a server where cities are protected, joke about fights *outside* the walls, not in them.
- **Keep it short:** one or two sentences. The defaults are at most 111 characters. Very long whispers are untested.
- **Don't advertise.** A real player doesn't say "check our website for updates". Keep announcements for system
  messages.

---

## Database tables

### `welcome_messages`: the message pool

| Column | Type | Meaning |
|---|---|---|
| `id` | int unsigned, PK, auto-increment | Message id |
| `message` | varchar(500) | Text, with placeholders |
| `team_id` | tinyint unsigned, NULL | `0` Alliance, `1` Horde, `NULL` both |
| `category` | varchar(50), default `chaos` | Free-text label for your own organisation |
| `enabled` | tinyint(1), default 1 | 1 = can be sent, 0 = skipped |
| `created_at` | timestamp | When the row was added |

Index: `idx_enabled_team (enabled, team_id)`.

### `welcome_message_history`: who has seen what

| Column | Type | Meaning |
|---|---|---|
| `realm_id` | int unsigned, default 1 | `CONFIG.REALM_ID` |
| `character_guid` | int unsigned | Character's low GUID (`acore_characters.characters.guid`) |
| `message_id` | int unsigned | `welcome_messages.id` |
| `last_used_at` | timestamp | When it was sent |

Primary key: `(realm_id, character_guid, message_id)`. Index: `idx_character (realm_id, character_guid)`.

This table only grows to *(number of characters × number of messages)*, because each character's rows are cleared
when it has seen everything it's eligible for. There are deliberately no foreign keys: the core's tables are in other
databases and characters can be deleted at any time.

### `welcome_character_state`: login cooldown

| Column | Type | Meaning |
|---|---|---|
| `realm_id` | int unsigned, default 1 | `CONFIG.REALM_ID` |
| `character_guid` | int unsigned | Character's low GUID |
| `last_greeted_at` | timestamp | When the last greeting was sent |
| `greet_count` | int unsigned | Total greetings this character has had |

Primary key: `(realm_id, character_guid)`, so there's one row per character, updated in place. The table is never
cleared. That's on purpose: `greet_count` is a lifetime total, ready for a future admin page.

### Herald characters

They aren't in any custom table. The heralds are normal rows in `acore_characters.characters`, found **by name** when
the script loads:

```sql
SELECT guid, name, race, class FROM acore_characters.characters WHERE name IN ('Pawfurry', 'Kaboom');
```

---

## How it works

1. **Load time** (`chat_utils.lua`): for each name in `CONFIG.HERALDS`, one `CharDBQuery` looks up the character's
   GUID. The result is cached in memory.
2. **Login** (`PLAYER_EVENT_ON_LOGIN`, event 3):
   - One primary-key lookup in `welcome_character_state` checks the cooldown. The time comparison happens in SQL. If
     the character was greeted recently, nothing else happens.
   - Otherwise the script schedules a single timer on the player, `player:RegisterEvent(fn, random delay, 1)`. The
     timer belongs to the player, so it's dropped if they log out first.
3. **Timer fires:**
   - The script reads the player's faction (`GetTeam`) and zone (`GetZoneId` → `GetAreaName`).
   - One `SELECT` picks a random enabled message for that faction, or for everyone, that this character hasn't had
     yet. It uses a `LEFT JOIN` against the history table, and skips `{zone}` messages if the zone is unknown.
   - If nothing is left, the character's history is deleted and the pick runs again.
   - The placeholders are filled in. The message id is saved to the history table, and the greeting time to
     `welcome_character_state`.
4. **Sending** (`ChatUtils.HeraldWhisper`): the script builds the same chat packet the core sends for a real player
   whisper (`SMSG_MESSAGECHAT`, type `CHAT_MSG_WHISPER`), with the herald's GUID as the sender, and sends it to that one
   player only.
5. **The client asks for the name:** it doesn't know the herald's GUID yet, so it sends a name query. The core answers
   from its character cache, which includes offline characters. That's why the herald shows as a real, clickable name
   without being online. The AuctionHouse bot uses the same trick for its auctions.

---

## Performance

- **Server start or reload:** one small query per herald.
- **Per login:** one primary-key lookup for the cooldown. On cooldown, that's all.
- **Per greeting:** one timer, then 3–4 small queries up to three minutes later: select, two inserts, plus a delete and
  a second select once per full cycle. Nothing runs while the player is playing.
- No repeating timers, no polling, and no stored Player objects.
- `ORDER BY RAND()` is fine for a few hundred messages. If you ever have tens of thousands, ask for a different
  random-pick method.

---

## Known limitations

- **Replies give the game away.** `/r` or whispering the herald gives
  `No player named 'Kaboom' is currently playing.` The core checks for an online player before any script can step in.
  A packet-level interceptor that answers like a player on Do Not Disturb is planned.
- The herald always looks **offline**: it doesn't show in `/who`, and inspecting or inviting it does nothing.
- Messages are sent in the "universal" language, so every player can read them.
- One message per login. Reloading Lua (`.reload ale`) doesn't greet players who are already online.
- `{class}` and `{race}` come from the client data in English (the server's default locale).

---

## Troubleshooting / FAQ

**Nothing arrives after 3 minutes.**
Check the worldserver output for `[ChaosWelcome] Loaded.` If it's missing, the file isn't loading: check
`ALE.Enabled`, `ALE.ScriptPath`, and look for Lua errors when the server starts. Also make sure you waited after
logging in, not after `.reload ale`.

**SQL error "Unknown column 'm.team_id'" or "Table '…welcome_character_state' doesn't exist".**
The new Lua is running against an old database. Run the [updates](#upgrading-an-older-install).

**I relogged and got no greeting.**
That's the cooldown working: the character was greeted within the last `COOLDOWN_HOURS`. For testing, clear it with
`DELETE FROM acore_scripts.welcome_character_state WHERE character_guid = <guid>;` or set `COOLDOWN_HOURS = 0` and
`.reload ale`.

**"UPDATE command denied".**
The world DB user is missing `UPDATE` on `acore_scripts` ([step 2](#2-let-the-worldserver-reach-the-tables)).

**`[ChaosWelcome] No enabled welcome messages found.`**
The message table is empty, or every message for that faction is disabled, or the world DB user can't read
`acore_scripts`. Check [step 2](#2-let-the-worldserver-reach-the-tables).

**Lua error mentioning `acore_scripts` / "SELECT command denied".**
The world DB user is missing the GRANT ([step 2](#2-let-the-worldserver-reach-the-tables)), or the database doesn't
exist ([step 1](#1-create-the-tables-and-load-the-default-messages)).

**`[ChatUtils] WARNING: herald character 'X' not found.`**
No character with that exact name exists, or it was renamed or deleted. Fix `CONFIG.HERALDS` or create the character,
then `.reload ale`. Meanwhile, whispers come from `The Chaos Herald` instead.

**`[ChatUtils] WARNING: invalid herald name in CONFIG.`**
The name contains something other than letters A–Z, such as a space, an accented letter or a number.

**The whisper comes from "The Chaos Herald" instead of my herald.**
That's the fallback: no herald was found for this player's faction. See the warning above in your server output.

**The sender shows as "Unknown".**
The client couldn't resolve the GUID, which means the character no longer exists. Restart or `.reload ale` so the
cache is rebuilt.

**A message shows `{something}` literally.**
That placeholder isn't supported (only `{player}`, `{class}`, `{race}`, `{zone}`), or it's misspelled, for example
`{Player}`. Placeholders are case-sensitive.

**`File with same name already loaded` in the server output.**
You have two files with the same name somewhere under `lua_scripts/`, perhaps an old copy. Delete or rename one, or
move old copies into a folder starting with a dot (for example `lua_scripts/.backups/`): ALE skips hidden folders.

**Can I use the herald from my own scripts?**
Yes. See `utilities/README.md`: `ChatUtils.HeraldWhisper(player, "text")` works from any ALE script.

**Do I need to recompile AzerothCore?**
No. Only `mod-ale` has to be compiled in, which it already is if you run any ALE scripts.

**Will the herald account be logged in or use resources?**
No. Nothing ever logs in. The characters are only rows in the database.

---

## Uninstalling

1. Delete `welcome/welcome_system.lua`, and `utilities/chat_utils.lua` if nothing else uses it.
2. `.reload ale` or restart.
3. Optionally drop the data:
   ```sql
   DROP TABLE acore_scripts.welcome_character_state;
   DROP TABLE acore_scripts.welcome_message_history;
   DROP TABLE acore_scripts.welcome_messages;
   ```
   This permanently deletes all messages, history and cooldowns.
4. Optionally delete the herald account and its characters.

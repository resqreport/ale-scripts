# Blood Pact and Contracts — a season pass with daily tasks

A **pure Lua** system for **AzerothCore 3.3.5a + ALE** (AIO for the UI).

- **Blood Pact:** a 4-week season with 30 tiers. **Marks of Blood** fill it per **account**: every character of a
  player adds to the same pass. Each tier has a reward (gold, honor, items; every 5th a big one: pets, a tabard,
  mounts), claimed once per account by whichever character is online. Gold and items arrive by mail from the
  faction's herald, honor is added directly. Unclaimed tiers stay claimable for 7 days after the season ends.
- **Contracts:** 3 daily tasks per account, drawn from a pool to fit the character's level, reset at 06:00 server
  time, one free reroll a day. A finished contract pays Marks (and optionally gold/honor).
- **Marks also come from PvP:** 10 per counted player kill, 150 / 100 / 75 for 1st / 2nd / 3rd in a Killing Field.
- **In the Book of Grudges** (AIO): the **Pact band** along the bottom of the window on every page (past 5 tiers,
  current, next 5, Marks bar; click a glowing tier to claim), the **Blood Pact** section (all 30 tiers, Claim all),
  the **Contracts** section (cards with progress bars, reroll), and cards on **Call to Arms**.

## Requirements

- **mod-ale**, plus `utilities/chat_utils.lua`, `pvp/` and `bloodzone/` from this repository.
- **MySQL 8.0.19+.** AIO for the UI (without it, everything still works through chat messages).

## Files

```text
pact/
├── pact.lua             ← seasons, Marks, tiers, claims (returns the Pact API)
├── pact_contracts.lua   ← daily contracts
├── README.md
└── sql/
    └── pact_install.sql ← acore_scripts: 7 tables, season 1, 30 contract types
```
The UI is `addons/pact_ui.lua` (+ the footer in `addons/_chaos_ui_main.lua`, cards in `chaos_suggested_ui.lua`).

## Installation

1. `mysql -u root -p < lua_scripts/pact/sql/pact_install.sql` (safe to re-run).
2. Copy `pact/` into `lua_scripts/` (next to `pvp/`, `bloodzone/`, `utilities/`), then `.reload ale`.

## Contract types

| `type` | Counts | `param1` |
|---|---|---|
| `pvp_kills` | counted player kills | — |
| `pvp_kills_bz` | counted kills inside the current Blood Zone | — |
| `pvp_higher_level` | counted kills of higher-level players | — |
| `pvp_end_streak` | ending someone's streak | minimum streak |
| `pvp_reach_streak` | reaching a streak | streak |
| `bz_place` | finishing a Blood Zone in this place or better | place |
| `creature_kills` | creature kills (not critters, not more than 8 levels below you); your pet's and your group's kills nearby count too | — |
| `creature_type` | kills of one creature type | CreatureType (1 Beast, 2 Dragonkin, 4 Elemental, 6 Undead, 7 Humanoid…) |
| `creature_elite` | elites, rare elites, bosses | — |
| `creature_rare` | rares and rare elites | — |
| `dungeon_boss` | dungeon bosses inside a dungeon | — |
| `quests` | completed quests | — |
| `gather` | looted Trade Goods of a subclass | 6 Leather, 7 Metal & Stone, 9 Herb |
| `duel_wins` | won duels | — |
| `bg_wins` | won battlegrounds | — |
| `loot_gold` | gold looted from creatures (`target` in gold) | — |

Add or change rows in `pact_contract_templates` (`target`, `marks`, `gold`, `honor`, `min_level`, `max_level`,
`weight`, `icon` from SpellIcon.dbc, `text` with `{target}` / `{param1}`), then `.reload ale`. A new row of an existing
type needs no code.

## Seasons and tiers

`pact_seasons` (`starts_at` / `ends_at` in unix time, `tiers`, `marks_per_tier`, `claim_days`) and `pact_tiers` (per
season and tier: `gold`, `honor`, up to two items, `big`, `label`). A new season is just new rows; the script notices
season changes within a minute. Check every item ID in `acore_world.item_template` first.

## Configuration

Top of `pact.lua`: `MARKS_PER_KILL` (10), `MARKS_BZ_PLACE`, mail texts. Top of `pact_contracts.lua`: `SLOTS` (3),
`RESET_HOUR` (6), `REROLLS_PER_DAY` (1), `MAX_LEVELS_BELOW` (8).

## How it works

- Progress lives in memory while any character of the account is online and is written in batches (every 30 s and
  at logout): no database query per creature kill. Claims are written at once and checked in memory, so a tier can't
  be claimed twice.
- Blood Zone places use `BloodZone.OnResults`; offline players get their Marks written directly.
- The client sends only "claim tier N" and "reroll slot N"; the server checks everything and rate-limits both.
- Logged as `[Pact]` and `[Contracts]` in the worldserver log.

## Known limitations

- Battleground wins use the player's own faction (cross-faction battlegrounds would need the BG team).
- `bz_place` only counts for players online when the zone ends (the Marks for places reach offline players too).
- Gathering counts looted Trade Goods of that subclass, from nodes or mobs alike.
- Creature kills are shared with group members within 74 yards (the core's group XP distance), once per account.

## Uninstalling

Delete `pact/` and `addons/pact_ui.lua`, `.reload ale`, and drop the `pact_*` tables.

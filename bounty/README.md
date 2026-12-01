# Bounties — a price on someone's head

A **pure Lua** system for **AzerothCore 3.3.5a + ALE** (AIO for the UI).

- **The realm's bounties:** a player who reaches a **5-kill streak** gets a bounty of **25 gold + 100 Marks of Blood**,
  growing by **10 gold + 20 Marks per further kill** (gold capped at 250). Announced server-wide. Whoever ends the
  streak with a counted kill collects it; if the streak ends any other way, it lapses.
- **Player bounties:** anyone can put **10–5,000 gold** on another player's head in the Book of Grudges. A **10% fee**
  is kept, the rest is the bounty. It lasts **24 hours**; if nobody collects it, the bounty goes back to the placer by
  mail. Up to 3 open bounties per account. **Placers stay anonymous**; the target is told that a bounty exists.
- **Collecting:** a *counted* kill of the target (the PvP tracker's farm rules apply). Never by the target, the placer
  or any character on their accounts. All bounties on the target pay at once: gold by mail from the herald, Marks of
  Blood to the collector's Blood Pact.
- **Posters** (AIO): the **Most Wanted** section of the Book of Grudges shows up to 6 wanted posters (class icon, name
  in class colour, level, race, class, guild, faction, online, the bounty, what *you* would get, where the target was
  seen up to 5 minutes ago; PvP record in the tooltip). **Sign a Writ** is the Writ of Execution: while you type a
  name, a dossier shows who that is (race, class, guild, faction, online, PvP record, gold already on the head), plus
  the price ledger; beside it the "Your Writs" card with every open writ and the realm's last collections. Call to
  Arms shows a Most Wanted bar and the biggest bounty you can collect, or warns you about the one on your head.

- **On the map** (`addons/bounty_map.lua`): one switch, "Show on map" (the checkbox in the map strip under the Wanted posters, above "Open map"; or the
  Most Wanted bar on Call to Arms), puts every wanted head on the world map at every level with their class emblem,
  **live** while your map is open; offline heads show where they logged out. Never your own head.

## Requirements

- **mod-ale**, `utilities/chat_utils.lua`, `pvp/` (tracker); `pact/` for Marks (optional). AIO for the UI.
- On a PvP realm the posters explain who can collect: the other faction anywhere, your own faction only inside the
  free-for-all Blood Zone (`bloodzone/`).

## Files

```text
bounty/
├── bounty.lua
├── README.md
└── sql/
    └── bounty_install.sql   ← acore_scripts: bounty_bounties, bounty_sightings
    └── updates/2026_12_01_01_sighting_position.sql   ← map_x/map_y (existing installs)
```
The UI is `addons/bounty_ui.lua` (+ cards in `addons/chaos_suggested_ui.lua`).

## Installation

`mysql -u root -p < lua_scripts/bounty/sql/bounty_install.sql` (safe to re-run), copy `bounty/` into `lua_scripts/`,
`.reload ale`.

## Configuration (top of `bounty.lua`)

| Setting | Default | Meaning |
|---|---|---|
| `AUTO_MIN_STREAK` | 5 | Streak that puts a price on a head |
| `AUTO_GOLD` / `AUTO_GOLD_STEP` / `AUTO_GOLD_MAX` | 25 / 10 / 250 | The realm's gold |
| `AUTO_MARKS` / `AUTO_MARKS_STEP` | 100 / 20 | Marks of Blood |
| `PLAYER_MIN_GOLD` / `PLAYER_MAX_GOLD` | 10 / 5,000 | A player bounty's range |
| `PLAYER_FEE_PERCENT` | 10 | Kept by the realm when placed |
| `PLAYER_HOURS` | 24 | Lifetime of a player bounty |
| `PLAYER_MAX_OPEN` | 3 | Open bounties per account |
| `SIGHTING_SECONDS` | 300 | How often (and so how old at most) the "last seen" zone is |
| `TRACK_LIVE` | true | Map tracking follows online targets live (false: last sighting only) |
| `TRACK_MIN_SECONDS` | 1 | At most one tracking request per player per second |

## Database

`bounty_bounties` keeps every bounty, open and closed (`status` open / collected / lapsed / expired), so it is also
the payout log: who placed (`placer_guid`), how much (`gold` after the fee, `fee`, `marks`), who collected
(`collector_guid`) and when (`closed_at`). `bounty_sightings` has the last-seen zone per target.

## How it works

- Open bounties are cached in memory; every change is written at once (bounties are rare events).
- `PvpTracker.OnCountedKill`: first the victim's bounties are collected, then the killer's streak may create or grow
  their automatic bounty.
- Every 30 s: expired player bounties are refunded; automatic bounties on online players whose streak ended another
  way lapse. Every 5 min (and at once when a bounty appears or its target logs in): the targets' zones and positions are
  recorded; `utilities/zone_bounds.lua` (from WorldMapArea.dbc) turns world X/Y into a spot on the zone map, shown
  as a skull pin by "Show on map".
- Target details (`TargetInfo`): `characters` + `guild_member`/`guild` and `pvp_player_stats`, cached 60 s, live
  values for online players. The writ's dossier asks `Lookup(name)` (letters only, at most twice a second).
- The client sends only "place: name, gold"; the server checks the name (letters only, looked up in `characters`),
  the amount, the account rules, the limit and the gold, at most once per second. Logged as `[Bounty]`.

## Uninstalling

Delete `bounty/` and `addons/bounty_ui.lua`, `.reload ale`. Refund open player bounties first if you want
(`status = 'open' AND kind = 'player'`), then drop the two tables.

## Statuses (`bounty_bounties.status`)

`open`, `collected`, `expired` (player bounty ran out, refunded by mail), `lapsed` (the realm's bounty after the streak
ended without a counted kill), `cancelled` (closed by an admin, e.g. test data; no refund). Only `open` rows are
loaded; after changing rows by hand, `.reload ale`.

A head stays on the board while any bounty on it is open, also when the viewer can't collect it: the poster then says
why ("Your own writ: someone else must collect it", "One of your characters").

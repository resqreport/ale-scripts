# Changelog

## v1.6.0 (2026-12-01)

> **Testing settings in this release:** `pvp/pvp_tracker.lua` ships with `SKIP_SAME_IP = false` and
> `REPEAT_KILL_SECONDS = 0` (farm protection off, so bounties can be tested from one PC). Set them back to `true`
> and `600` before real players join.

### Reward toasts, new
- Stage 2: Killing Field results (place, gold, honor, items -> Spoils of War), Blood Pact tier claimed (rewards ->
  Blood Pact; "GREAT REWARD" on big tiers), contract done (Marks for every character of the account, gold/honor for
  the one who finished it -> Contracts). Each replaces its chat line for players with AIO.
- Look: the 3.3.5 achievement alert (bronze banner, icon frame + bling, shield with the main amount) plus a centred
  reward strip (icon + amount per reward).
#### Stage 1 (bounties)
- `ChaosUI.Toast` + `addons/chaos_toast_ui.lua` + `utilities/chaos_toast.lua`: the 3.3.5 "Dungeon Completed" alert
  rebuilt for our rewards (banner, portrait, reward rings with tooltips, glow, shine, sound, click opens the page).
- Bounty collected: the collector gets a toast (gold, Marks) instead of chat lines; players without AIO keep the chat
  lines. `Pact.AddMarks(..., quiet)`, `ChatUtils.SendToAll(text, exceptGuid)`.

### Book of Grudges: layout fixes and cleanup (2026-12-01)
- Cards: titles take up to 2 lines and keep clear of the chip; descriptions have a line limit (cut with "...", full
  text on hover; `card.descLines` when a page puts its own content under it); buttons always fit inside the card
  (small font, then shared width).
- Every page is clipped to the content panel (a ScrollFrame per page).
- `/grudges debug` / `/grudges check`: outlines cards and reports in chat anything that sticks out or is cut;
  `/grudges` alone opens the book.
- Pact band: 9 tiers (past 4, current, next 4) so labels have room; wider left column (the Marks text ran into the
  track); claimed ticks no longer cover the tier numbers.
- Call to Arms: the Contracts card lists short lines, full list with rewards on hover.
- Writ of Execution: the signature has its own line above the Seal button. Your Writs: collapsed writs show level + class, then the time left on its own line.
- J opens the book only while J is unbound (a player's own J binding is kept; told once in chat).
- Button labels: centred on whole screen pixels (no more labels touching the top edge at some positions).
- Wanted posters say why a head is not yours to collect (your own writ, one of your characters).
- Most Wanted map controls (`ChaosUI.MapControls`): a "Show on map" checkbox with an "Open map" button under it, the same on the Wanted page (new map strip under the posters) and on the Call to Arms Most Wanted bar; they replace the old buttons and stay in sync.
- World map: right-click on our markers and labels zooms out like the map itself; the first look at a continent
  scans 576 points instead of 2,401 (no stutter).
- XP bar above 80 without tainting Blizzard code (`hooksecurefunc` instead of overwriting `MAX_PLAYER_LEVEL`).
- Removed unused library code from the old separate windows (`CreateWindow`, `ToggleWindow`, `Row`, `Section`,
  `Tabs`, `Page`, `BigNumber`, `AddParchment`, `Board`, `SpellIcon`).

### Bounties (`bounty/`, `addons/bounty_ui.lua`), new
- The realm's bounties from a 5-kill streak (25 gold + 100 Marks, +10 gold / +20 Marks per kill, cap 250 gold),
  collected by whoever ends the streak; player bounties (10-5,000 gold, 10% fee, 24 h, refund by mail, anonymous,
  3 per account). Collecting needs a counted kill and never pays the target, the placer or their alts.
- Most Wanted section in the Book of Grudges (wanted posters, place-a-bounty form), Call to Arms cards.

## v1.5.0 (2026-11-30)

### Free for all in the Blood Zone, new (for a PvP realm, `GameType = 1`)
- Everyone in the Blood Zone gets the FFA flag (own faction included), re-applied on area changes and every minute;
  `bloodzone_safe_areas` (update `2026_11_30_06`) keeps sanctuaries safe; 30 s after leaving unless teleporting or
  entering a city. Enter message and bonus text say "free for all".
- Hunt card (Call to Arms, Blessings of Carnage): only players you can attack.

### Book of Grudges
- Opens and closes with **J**.
- The Pact band redesigned (dark painted strip, emblem, a red track through 11 rewards, Claim all); the Blood Pact
  page shows chapters of 5 achievement-style rows with the real reward names.

### Blood Pact and Contracts (`pact/`, `addons/pact_ui.lua`), new
- A 4-week season pass per account with 30 tiers (season 1 "Pact of First Blood"), rewards claimed in the Book of
  Grudges (mail from the herald, honor directly). Marks of Blood from daily contracts, counted kills (10) and Killing
  Field places (150/100/75).
- 3 daily contracts per account from a pool of 30 types (PvP, creatures, elites, rares, dungeon bosses, quests,
  gathering, duels, battlegrounds, gold), 06:00 reset, one reroll a day. Creature kills by your pet and by group
  members within 74 yards count too (once per account).
- UI: the Pact band along the bottom of the Book of Grudges (the window is 74 px taller), Blood Pact and Contracts
  sections, Call to Arms cards. `BloodZone.OnResults` for the final ranking of a zone.

## v1.4.0 (2026-11-30)

### Book of Grudges: one window for everything (AIO, `addons/`), new
- `_chaos_ui_main.lua`: a rebuild of the 3.3.5a Achievements window from Blizzard's own layout and artwork (wood
  frame, metal borders, header plaque with your kills on the shield, a category list that folds open, bottom tabs
  **Bloodshed** / **Hall of Grudges**). Systems add themselves as sections (`ChaosUI.AddSection`). One minimap button,
  a movable **Chaos bar** with a shortcut per section, closed at every login, Escape closes it.
- Every page is built from **picture cards** (`ChaosUI.Card`): a talent painting or the zone's own map as banner, an
  icon in the achievement icon frame, buttons. Icons only from the client's `SpellIcon.dbc`.
- **Call to Arms** (`chaos_suggested_ui.lua`): like retail's Suggested Content, the most important things to do right
  now as cards (Blood Zone, a player to hunt, your streak, rested XP), ordered by priority, red edge when urgent.
- **The Killing Field** (Blood Zone): Battlefield, Body Count (a podium), Spoils of War (a loot table with
  quest-reward slots, `ChaosUI.RewardButton`).
- **Rampage** (killstreak): Rampage, Blessings of Carnage (every bonus active or not, with details, and the total),
  Blood Money (how the next kill is worked out, victim-level table); **Your Record** on the Hall of Grudges tab.
- **World map:** the Blood Zone at every map level: the planet and continent glow on the cosmic and world maps, the
  zone's own outline glows on the continent, a red wash and title on the zone map, a notice on other maps. Labels
  show the timer; clicking zooms one level closer.
- `levelcap_ui.lua`: the XP bar stays visible above level 80 (the client hard-codes 80 as the cap).

### Blood Zone rewards, new
- When a zone ends: the top 3 (ties go to whoever was first) and everyone else with 3+ kills are rewarded. Gold and
  items by mail from the faction herald; honor directly, or at the next login. The top 3 are announced.

### Blood Zone portal (`bloodzone/bloodzone_portal.lua`), new
- "Open a portal" (10 gold, 5 minute cooldown, 5 second channel with a cast bar): a portal opens in front of the
  player for 60 seconds; only its owner can use it; it leads to the current Blood Zone, at their faction's graveyard
  there, else a neutral one. Refusals show as red on-screen errors. Every step is logged.

### Fixes
- Blood Zone: the buff is removed at login and on `.reload ale` when the player isn't in the zone (auras are saved at
  logout, so a zone that moved left a stale buff).
- The portal button no longer stays on "Rift is open" after using it (the state is sent before the teleport).

### Database
- `acore_scripts`: new `bloodzone_rewards`, `bloodzone_standings`, `bloodzone_reward_log`,
  `bloodzone_pending_honor`, `bloodzone_arrivals`; `bloodzone_zones` gains `map_art`, `map_x`, `map_y`, `icon`.
  Updates `bloodzone/sql/updates/2026_11_30_01` to `_05`, all safe to re-run.
- `acore_world`: `bloodzone/sql/bloodzone_portal_world.sql` (gameobject_template 900100, restart needed).

### API
- `bloodzone.lua` returns `BloodZone.GetCurrent()`. `PvpTracker.OnStatsChanged`, `GetMilestones`, `GetGapRange`;
  `PvpXp.Preview` (with `factor`, `base`, `restPool`), `GetZoneMultiplier(s)`, `OnZoneMultiplierChanged`;
  `SetZoneMultiplier(zoneId, factor, label, zoneName, endsAt)`; `ChatUtils.GetHeraldForTeam`.

## v1.3.0 (2026-11-29)

### AIO (`aio/`, `addons/`), new
- AIO by Rochet2 (commit `087e279`, GPL-2.0) vendored in `aio/`, with a local patch: the `.aio` server commands are
  GM-only (`aio/PATCHES.md`).
- `addons/bloodzone_ui.lua`: the Blood Zone frame (zone, live timer, your kills, top-killer icon with tooltip) and a
  minimap button (status tooltip, show/hide, draggable, round purple pulse inside the zone). Settings are saved per
  character.

### Blood Zone (`bloodzone/`), new
- Rotating 2-hour hot zone across 10 zones (Eastern Kingdoms, Kalimdor, Northrend): x2 XP/honor through
  `PvpXp.SetZoneMultiplier`, decorations through script-only game events 200–209 (`world_event = 5`), forced
  weather, announcements (start, 30/10 minutes left, end), centre-screen message on entering/leaving the zone, state kept
  across restarts, `.bloodzone` status for everyone, GM `.bloodzone next | set <zoneId>`.
- Blood Zone buff ("Reported Kills", 61127): timer = time left, stack number = counted kills in the zone.
- New `ChatUtils.BossWhisper`; zone messages in the boss-emote frame, in purple, three lines (`MESSAGE_STYLE`,
  `MESSAGE_COLOR`).
- `bloodzone_world.sql` (acore_world: 4 zero-chance weather rows, 10 events, 80 test decorations) and
  `bloodzone_install.sql` (acore_scripts: zones, state, texts).

## v1.2.0 (2026-11-29)

### mod-talent-cap (`modules/mod-talent-cap/`), new
- C++ module: caps talent points at `TalentCap.MaxPoints` (71) through `OnPlayerCalculateTalentsPoints`.

### PvP (`pvp/`)
- New `pvp_xp.lua`: XP from counted kills (4% of a level per equal-level kill, level-gap factor, streak and
  streak-ending bonuses, zone multiplier API); honor at the level cap with the native honorable-kill message.
- New table `pvp_level_gap` (update `2026_11_29_01_level_gap.sql`): XP share, whether a kill counts, whether it raises
  the streak, per level gap. Replaces `MAX_LEVEL_GAP` (old default 10, now a gap of 5+ doesn't count).
- Kills at a gap of 3–4 count but don't raise the streak, and trigger no milestone announcements.
- New API: `PvpTracker.OnCountedKill(fn)`, `PvpTracker.GetGapRule(gap)`, `PvpXp.SetZoneMultiplier/ClearZoneMultiplier`.

### Progression (`progression/sql/`), new
- `level_cap_90.sql`: level 81–90 rows for `player_xp_for_level`, `player_class_stats`, `pet_levelstats`.

## v1.1.0 (2026-11-29)

### PvP Kill Tracker (`pvp/`), new
- Open-world PvP kill tracking with farm protection (repeat pair, level gap, same IP); pet kills credited to the owner;
  any death ends the streak.
- `pvp_player_stats`, `pvp_kill_log`, `pvp_messages`, view `pvp_top_killers`.
- Herald whispers at streak milestones; server-wide lines for big streaks and ended streaks; 26 default texts.
- Public API: `PvpTracker.GetStats(player)`.

### chat_utils
- New: `SendToAll`, `FillPlaceholders`, `GetZoneName`.

### All scripts
- Log through `PrintInfo` / `PrintError` instead of `print`.

## v1.0.0 (2026-11-28)

First release.

### Chaos Welcome (`welcome/`)
- Whisper from a real, offline herald character for each faction (`ChatUtils.HeraldWhisper`), with fallbacks to a
  named sender and then a system message.
- Random delay after login (45–180 s).
- Faction-specific messages (`welcome_messages.team_id`: 0 Alliance, 1 Horde, NULL both).
- Placeholders `{player}`, `{class}`, `{race}`, `{zone}`.
- No repeats per character until all eligible messages are used.
- Relog cooldown (`COOLDOWN_HOURS`, default 6) via `welcome_character_state`.
- 55 default messages: 20 Horde, 20 Alliance, 15 shared.
- SQL: `welcome_install.sql`, plus updates `2026_11_28_01` and `2026_11_28_02` for pre-release installs.

### chat_utils (`utilities/`)
- `WhisperAsCharacter`, `HeraldWhisper`, `GetHerald`, `WhisperFrom`.

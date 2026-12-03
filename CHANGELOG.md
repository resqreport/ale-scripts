# Changelog

## v1.9.0 (2026-12-03)

> **Testing settings in this release (unchanged from v1.8.0):** `warband/warband.lua` `HIDEOUT_TEST_DIVISOR = 600`,
> `TEST_TIME_DIVISOR = 60`, `TICK_SECONDS = 10`, `UI_GM_ONLY = true` / `COMMANDS_GM_ONLY = true`;
> `pvp/pvp_tracker.lua` `SKIP_SAME_IP = false`, `REPEAT_KILL_SECONDS = 0`. Restore before real players join.

### The War Table and the web panel (`warband/warband.lua`)
- Web orders (`warband_requests`) are handled every 2 s on their own timer (`REQUEST_SECONDS`) instead of on the
  10-30 s main tick; idle cost is one indexed lookup. The timer also finishes trainings that are due first.
- Training prices for the web panel: order `quote` and table `acore_scripts.warband_web_quotes`
  (SQL `warband/sql/updates/2026_12_03_06_web_quotes.sql`); rewritten after every training, heal, collect, start and
  build order. Small built-in JSON encoder (`JsonEncode`).
- Admin actions from the web panel (table `acore_scripts.warband_admin_actions`, SQL
  `warband/sql/updates/2026_12_03_07_admin_actions.sql`): Plunder +/- (never below 0), finish everything, cancel a
  mission (crew home, offer back, doesn't count for the day), reset the daily limit, New day (fresh board, daily
  limit and rerolls; one character or everyone; missions under way kept), heal everyone free, give a cutthroat.
  The sender's GM level (3+) is checked again in Lua; every action is logged in the table and Server.log.
- `.wt finish` and `.wt resetday` use the same functions as the admin buttons (`Warband.AdminFinish`,
  `Warband.AdminResetDay`).

### PvP XP (`pvp/pvp_xp.lua`, `pvp/pvp_ui.lua`)
- Kills per level instead of a flat 4% (user): 30 kills, +5 per level from level 80 (80→81 30 … 89→90 75, 525 for
  80→90). Bonuses still stack (streak × ended streak × Blood Zone, at most ×6). PvP window: "Base: 1/N of level L".

### Tests (knowledge base `tools/tests/`)
- `warband/test_admin.lua` (26) and `pvp/test_pvp_xp.lua` (16, mocks). Every War Table suite now uses private
  queue tables (`warband_requests_test`, `warband_admin_actions_test`): a test run had processed the live queues.

## v1.8.0 (2026-12-03)

> **Testing settings in this release:** `warband/warband.lua` ships with `HIDEOUT_TEST_DIVISOR = 600` (building and
> the Tavern's days at 1/600), `TEST_TIME_DIVISOR = 60`, `TICK_SECONDS = 10` and `UI_GM_ONLY = true` /
> `COMMANDS_GM_ONLY = true` (only GMs use the War Table). `pvp/pvp_tracker.lua` still has farm protection off
> (`SKIP_SAME_IP = false`, `REPEAT_KILL_SECONDS = 0`). Restore all of them before real players join.

### The War Table opens from the world (`warband/warband_cabinet.lua`), new
- A clickable gameobject, **"The War Table"** (`gameobject_template` 900110, Thrall's map table model, display 6605,
  size 0.7; in every client, no patch). Clicking it opens the window (`Warband.ShowWindow` -> AIO `Show`).
  SQL: `warband/sql/warband_cabinet_world.sql` (acore_world, needs a restart); spawn with `.gobject add 900110`.
- **The War Table is no longer in the Book of Grudges**: its section and Chaos bar button are gone. The Call to Arms
  card stays as news ("missions are back", "idle cutthroats") without a button. `/wartable` and the MISSION
  COMPLETE toast still open the window.
- Tried and dropped: a custom arcade cabinet model. It crashed the stock 3.3.5a client (about 290k triangle
  indices; the client reads at most 65,535 per model section).

### The Hideout (`warband/`), new
- One base per **account**, 10 buildings (Den, Barracks, War Room, Infirmary, Training Yard, Tavern, Vault, Mess Hall;
  Walls and Watchtower later). Upgrades take days, cost Plunder and need a builder (two from Den level 3); no
  building above the Den. Each level changes the rules for every character of the account: roster size, missions
  out and offers on the board, healing time/price, training places/time, cutthroat XP, a free contract from the
  Tavern. Stopping a build refunds half.
- **Plunder, the daily mission limit and the Hideout are per account** now (Plunder moved into account wallets).
- `.wt hideout`, `.wt build <id>`, `.wt cancelbuild <id>`; Flask actions `build` / `cancel_build`; the
  construction-finished toast opens the Hideout tab.
- SQL: `sql/updates/2026_12_03_01` to `_05` (schema, generated content, rules, card art); generator in the knowledge
  base (`tools/warband_hideout.py`).

### War Table window (`addons/warband_ui.lua`)
- **Hideout tab**: the buildings as a **talent tree** (Blizzard's talent buttons, branches and arrows; lit = built)
  on the Westfall world map; each node shows its level, a cooldown sweep while building and a glow when it can be
  built. The side panel shows the building's own zone map, its level track, what the next level changes (now >>
  next), cost, time, the Den level it needs and Build / Stop.
- Builders in the header; the tab shows "Hideout (n)" while builds run.
- Room for what the Hideout unlocks: up to 7 offers, 5 missions out, 25 cutthroats, 5 training places.
- The Plunder coin in the header is round (the square icon stuck out of the plaque).
- Toasts open the matching tab (missions, training, hideout).
### Training, skills and the Infirmary (`warband/`, 2026-12-01 to 12-02)
- War Table: **skills + mission requirements** (Training v2; idea: the user and their son). Cutthroats have skill
  slots by rarity (1/2/3) with ranks 1-3: 10 counters that beat mission threats, 4 passives (Field Medic, Greedy,
  Quick Learner, Fast Feet). Missions show threats and may need a skill, specialty, rarity or a named cutthroat
  (8 new named rare missions); at most 2 locked offers on a board. Training Yard: Learn, Rank up, Swap. Window: skill
  slots, locks, threat icons, the new Training card. `.wt skills|learn|rank|swap`, Flask `learn|rank|swap`.
- War Table: **Training Yard** (promotion Common -> Rare -> Epic; up to 3 at once; time and price grow with level;
  injuries happen): Training tab, Promote button, `.wt train`, Flask action `train`.
- War Table: **Infirmary tab** (patients with cause, recovery bar and Heal; Heal everyone; recent casualties),
  `.wt healall`, Flask action `healall`, GM `.wt offer <id> [slot]`, `.wt resetday`.

## v1.7.0 (2026-12-01)

> **Testing settings in this release:** `warband/warband.lua` ships with `TEST_TIME_DIVISOR = 60` (missions last
> 1/60 of their time), `TICK_SECONDS = 10` (normal 30) and `UI_GM_ONLY = true` / `COMMANDS_GM_ONLY = true` (only
> GMs use the War Table). `pvp/pvp_tracker.lua` still has farm protection off (`SKIP_SAME_IP = false`,
> `REPEAT_KILL_SECONDS = 0`). Restore all of them before real players join.

### The War Table (`warband/`, `addons/warband_ui.lua`), new
- Per character: **Cutthroats** (50 kinds, Common/Rare/Epic, levels 1-20) go on timed **missions** (60 kinds, 30 min -
  10 h): 5 offers on the board, refilled on collect up to 10 missions a day, 3 out at once. Chance from level, rarity
  and **specialty** (5 mission types, +15 % for a match), frozen at start, rolled at collect.
- **Danger and the Infirmary:** dangerous/deadly missions can leave cutthroats for dead; they heal over time or for
  Plunder. **Rare offers** with double rewards and pets.
- **Rewards:** Plunder (new server currency), gold, Marks of Blood (Blood Pact), honor, Bottled Bloodlust (XP item;
  honor + Plunder at 90), Cutthroat's Contracts (new recruits), loot from 8 groups (all ids checked in `acore_world`).
  Offline characters get everything by mail / at their next login.
- Items reuse dead item ids the client already has icons for (842, 3513, 3504, 1268): new ids show a red "?".
- The database is the only truth (no Lua cache); `warband_requests` lets Flask act with the same rules (start,
  collect, reroll, heal).
- **Window** in the Book of Grudges look: offers, crew (talent buttons), the mission as a big card (seats, chance bar,
  danger, up to 8 reward slots incl. a loot list), missions out with countdowns, a report card after collecting.
  Book page, Call to Arms card, Chaos bar button, `/wartable`, mission-complete toast at the countdown's end.
- GM command `.wt` (state, start, collect, reroll, heal, give, plunder, item, finish, resetday).
- SQL: `warband/sql/warband_install.sql`, `sql/updates/` (v1.1 schema, generated content), `warband_items_world.sql`
  (acore_world, needs a restart).

### Shared
- Toasts sit lower (just above the action bar) and only leave room for the reward strip when they have one.
- Toasts can open a system's own window (`ChaosUI.OpenWindow[key]`).
- Call to Arms: a War Table card (missions back / out / idle crew).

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

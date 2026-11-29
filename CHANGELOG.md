# Changelog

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

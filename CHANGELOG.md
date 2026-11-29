# Changelog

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

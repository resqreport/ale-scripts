-- =========================================================
-- PVP: update 2026_11_29_01
-- Adds pvp_level_gap (replaces the old MAX_LEVEL_GAP setting
-- in pvp_tracker.lua). Safe to re-run.
-- =========================================================

USE `acore_scripts`;

-- Level-gap rules, gap = killer level - victim level. Cached when the scripts load
-- (edit, then .reload ale). Gaps beyond the lowest/highest row use that row.
--   xp_percent    : share of the normal XP/honor for an equal-level kill (pvp_xp.lua)
--   counts_kill   : 0 = the kill does not count at all (logged as low_level)
--   counts_streak : 0 = counts as a kill, but does not raise the killer's streak
CREATE TABLE IF NOT EXISTS `pvp_level_gap` (
  `level_gap`      tinyint           NOT NULL COMMENT 'killer level - victim level',
  `xp_percent`     smallint unsigned NOT NULL,
  `counts_kill`    tinyint(1)        NOT NULL DEFAULT '1',
  `counts_streak`  tinyint(1)        NOT NULL DEFAULT '1',
  PRIMARY KEY (`level_gap`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT IGNORE INTO `pvp_level_gap` (`level_gap`, `xp_percent`, `counts_kill`, `counts_streak`) VALUES
(-5, 150, 1, 1), (-4, 140, 1, 1), (-3, 130, 1, 1), (-2, 120, 1, 1), (-1, 110, 1, 1),
(0, 100, 1, 1),
(1, 75, 1, 1), (2, 50, 1, 1), (3, 25, 1, 0), (4, 10, 1, 0),
(5, 0, 0, 0);

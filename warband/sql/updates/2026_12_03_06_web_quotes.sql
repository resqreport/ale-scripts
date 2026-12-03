-- =========================================================
-- War Table: training quotes for the web panel (2026-12-03), acore_scripts.
-- The game server is the only rulebook: on a 'quote' order (warband_requests) and after every
-- training-related order it writes what each cutthroat's promotion / skill training would cost here,
-- computed by the same functions as the in-game window (Warband.PromotionFor, SkillTrainingFor).
-- The web panel only reads it. One row per character, replaced each time. Safe to re-run.
-- Undo: DROP TABLE acore_scripts.warband_web_quotes;
-- =========================================================

CREATE TABLE IF NOT EXISTS `acore_scripts`.`warband_web_quotes` (
  `character_guid` int unsigned NOT NULL,
  `data` mediumtext NOT NULL COMMENT 'JSON: {at, yard, companions: [{id, slots, skills, promotion, learn, swap, rank}]}',
  `updated_at` int unsigned NOT NULL,
  PRIMARY KEY (`character_guid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

ALTER TABLE `acore_scripts`.`warband_requests`
  MODIFY COLUMN `action` varchar(16) NOT NULL
  COMMENT 'start, collect, reroll, heal, healall, train, learn, rank, swap, build, cancel_build, quote';

-- =========================================================
-- CHAOS WELCOME SYSTEM: update 2026_11_28_02
-- Adds the login-cooldown table. Safe to re-run.
--
-- welcome_character_state keeps one row per character: when
-- it was last greeted and how many greetings it has had.
-- The world-database user also needs UPDATE on acore_scripts
-- (the script uses INSERT ... ON DUPLICATE KEY UPDATE).
-- =========================================================

USE `acore_scripts`;

CREATE TABLE IF NOT EXISTS `welcome_character_state` (
  `realm_id` int unsigned NOT NULL DEFAULT '1',
  `character_guid` int unsigned NOT NULL,
  `last_greeted_at` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `greet_count` int unsigned NOT NULL DEFAULT '0',
  PRIMARY KEY (`realm_id`,`character_guid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- =========================================================
-- War Table: admin actions from the web panel (2026-12-03), acore_scripts.
-- The web panel (GM level 3+ only) queues a row; warband.lua checks the admin's GM level again
-- (acore_auth.account_access) and carries it out. The table is also the audit log. Safe to re-run.
-- Undo: DROP TABLE acore_scripts.warband_admin_actions;
-- =========================================================

CREATE TABLE IF NOT EXISTS `acore_scripts`.`warband_admin_actions` (
  `id` int unsigned NOT NULL AUTO_INCREMENT,
  `admin_account_id` int unsigned NOT NULL COMMENT 'who asked (acore_auth.account.id)',
  `action` varchar(16) NOT NULL COMMENT 'plunder, finish, cancel_mission, resetday, healall, give',
  `character_guid` int unsigned NOT NULL COMMENT 'target character (plunder: its account)',
  `amount` int NOT NULL DEFAULT 0 COMMENT 'plunder: +/- amount; give: rarity 1-3',
  `target_id` int unsigned DEFAULT NULL COMMENT 'cancel_mission: warband_missions.id',
  `created_at` int unsigned NOT NULL,
  `status` varchar(8) NOT NULL DEFAULT 'pending' COMMENT 'pending, done, rejected',
  `result` varchar(255) DEFAULT NULL,
  `processed_at` int unsigned DEFAULT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_status` (`status`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

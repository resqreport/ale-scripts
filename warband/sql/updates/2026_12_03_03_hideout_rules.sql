-- =========================================================
-- THE WAR TABLE: Hideout stage 3 (rules), 2026-12-03. Run ONCE (MySQL 8.4 has no
-- ADD COLUMN IF NOT EXISTS), then `.reload ale` right away. Needs 2026_12_03_01/02 first.
--   warband_wallets            Plunder per ACCOUNT (user, 2026-12-03: one shared wallet)
--   warband_missions           + account_id: the daily mission limit counts the whole account
--   warband_requests           + building_id: Flask actions build / cancel_build
--   warband_hideouts           + tavern_at: when the Tavern last gave a free contract
-- Data moves are done by warband.lua at load, so they also catch anything the old script wrote
-- between this file and the reload, and running them twice changes nothing:
--   * every character's Plunder (warband_currency) is added to its account's wallet and set to 0
--     (the old table stays, empty, as a record; drop it once the Hideout is released);
--   * missions with account_id = 0 get their character's account.
-- Design: knowledge base, systems/warband/HIDEOUT.md.
-- =========================================================

USE `acore_scripts`;

CREATE TABLE IF NOT EXISTS `warband_wallets` (
  `account_id`  int unsigned  NOT NULL,
  `plunder`     int unsigned  NOT NULL DEFAULT '0',
  `updated_at`  timestamp     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`account_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

ALTER TABLE `warband_missions`
  ADD COLUMN `account_id` int unsigned NOT NULL DEFAULT '0' COMMENT 'owner account (daily limit per account)'
    AFTER `character_guid`,
  ADD KEY `idx_account_day` (`account_id`, `started_at`);

ALTER TABLE `warband_requests`
  MODIFY COLUMN `action` varchar(16) NOT NULL
    COMMENT 'start, collect, reroll, heal, healall, train, learn, rank, swap, build, cancel_build',
  ADD COLUMN `building_id` smallint unsigned NULL DEFAULT NULL COMMENT 'build / cancel_build: the building'
    AFTER `old_skill_id`;

ALTER TABLE `warband_hideouts`
  ADD COLUMN `tavern_at` int unsigned NULL DEFAULT NULL COMMENT 'last free Tavern contract (or when it opened)';

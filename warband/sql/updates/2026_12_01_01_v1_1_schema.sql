-- =========================================================
-- THE WAR TABLE v1.1 schema (2026-12-01): mission types + companion
-- specialties, danger + the Infirmary, rare offers, Marks/honor rewards,
-- loot groups. Run ONCE after warband_install.sql (MySQL 8.4 has no
-- ADD COLUMN IF NOT EXISTS); then 2026_12_01_02_v1_1_content.sql.
-- =========================================================

USE `acore_scripts`;

ALTER TABLE `warband_companion_templates`
  ADD COLUMN `specialty` varchar(16) NOT NULL DEFAULT 'assault'
    COMMENT 'stealth, heist, assault, smuggling, assassination: +15% on missions of that type' AFTER `icon`;

ALTER TABLE `warband_mission_templates`
  ADD COLUMN `type` varchar(16) NOT NULL DEFAULT 'heist'
    COMMENT 'stealth, heist, assault, smuggling, assassination' AFTER `icon`,
  ADD COLUMN `danger` tinyint unsigned NOT NULL DEFAULT '0'
    COMMENT '0 safe, 1 dangerous, 2 deadly (failures send the crew to the Infirmary)' AFTER `slots`,
  ADD COLUMN `rare` tinyint(1) NOT NULL DEFAULT '0' COMMENT 'gold-bordered special offer' AFTER `danger`,
  ADD COLUMN `marks` int unsigned NOT NULL DEFAULT '0' COMMENT 'Marks of Blood (Blood Pact) on success' AFTER `gold`,
  ADD COLUMN `honor` int unsigned NOT NULL DEFAULT '0' COMMENT 'honor on success' AFTER `marks`,
  ADD COLUMN `loot_ids` varchar(32) NOT NULL DEFAULT '' COMMENT 'warband_loot groups, e.g. 3,5' AFTER `contract_rarity`;

ALTER TABLE `warband_companions`
  MODIFY COLUMN `status` varchar(10) NOT NULL DEFAULT 'idle' COMMENT 'idle, mission, infirmary',
  ADD COLUMN `heals_at` int unsigned NULL DEFAULT NULL COMMENT 'infirmary: unix time they are fit again' AFTER `mission_id`;

ALTER TABLE `warband_mission_companions`
  ADD COLUMN `injured` tinyint(1) NOT NULL DEFAULT '0' COMMENT 'left for dead on this mission' AFTER `xp_gained`;

CREATE TABLE IF NOT EXISTS `warband_loot` (
  `loot_id`     smallint unsigned  NOT NULL COMMENT 'group, used by warband_mission_templates.loot_ids',
  `item_entry`  int unsigned       NOT NULL COMMENT 'acore_world.item_template',
  `chance`      decimal(5,2)       NOT NULL COMMENT '% per mission success, rolled per item',
  `min_count`   tinyint unsigned   NOT NULL DEFAULT '1',
  `max_count`   tinyint unsigned   NOT NULL DEFAULT '1',
  `comment`     varchar(64)        NOT NULL DEFAULT '',
  PRIMARY KEY (`loot_id`, `item_entry`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- =========================================================
-- BLOOD ZONE: update 2026_11_30_01 - rewards and standings
-- Safe to re-run.
-- =========================================================

USE `acore_scripts`;

-- Rewards when a Blood Zone ends. place 1-3 = top killers (ties: who
-- reached the count first); place 0 = everyone else with at least
-- min_kills. Gold and items arrive by mail from the faction herald;
-- honor is added directly (or at the next login if offline).
CREATE TABLE IF NOT EXISTS `bloodzone_rewards` (
  `place`        tinyint unsigned  NOT NULL COMMENT '1, 2, 3 = top killers; 0 = participation',
  `min_kills`    int unsigned      NOT NULL DEFAULT '1',
  `gold`         int unsigned      NOT NULL DEFAULT '0' COMMENT 'in gold (not copper)',
  `honor`        int unsigned      NOT NULL DEFAULT '0',
  `item1_entry`  int unsigned      NOT NULL DEFAULT '0',
  `item1_count`  int unsigned      NOT NULL DEFAULT '0',
  `item2_entry`  int unsigned      NOT NULL DEFAULT '0',
  `item2_count`  int unsigned      NOT NULL DEFAULT '0',
  `enabled`      tinyint(1)        NOT NULL DEFAULT '1',
  PRIMARY KEY (`place`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- 43589 Wintergrasp Mark of Honor, 40211 Potion of Speed,
-- 33447 Runic Healing Potion (verified in acore_world.item_template)
INSERT IGNORE INTO `bloodzone_rewards`
    (`place`, `min_kills`, `gold`, `honor`, `item1_entry`, `item1_count`, `item2_entry`, `item2_count`, `enabled`) VALUES
(1, 1, 500, 2000, 43589, 3, 40211, 5, 1),
(2, 1, 250, 1000, 43589, 2, 40211, 3, 1),
(3, 1, 100,  500, 43589, 1, 40211, 2, 1),
(0, 3,  25,  200, 33447, 5,     0, 0, 1);

-- Kill counts of the running Blood Zone (so standings survive a
-- restart). run_id = the zone's end time (unix), unique per run.
CREATE TABLE IF NOT EXISTS `bloodzone_standings` (
  `realm_id`        int unsigned      NOT NULL DEFAULT '1',
  `run_id`          int unsigned      NOT NULL,
  `character_guid`  int unsigned      NOT NULL,
  `character_name`  varchar(12)       NOT NULL,
  `team_id`         tinyint unsigned  NOT NULL,
  `kills`           int unsigned      NOT NULL DEFAULT '0',
  `last_kill_at`    int unsigned      NOT NULL COMMENT 'unix time; earlier wins ties',
  PRIMARY KEY (`realm_id`, `run_id`, `character_guid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- Every reward handed out (audit, website).
CREATE TABLE IF NOT EXISTS `bloodzone_reward_log` (
  `id`              bigint unsigned   NOT NULL AUTO_INCREMENT,
  `realm_id`        int unsigned      NOT NULL DEFAULT '1',
  `run_id`          int unsigned      NOT NULL,
  `zone_id`         int unsigned      NOT NULL,
  `character_guid`  int unsigned      NOT NULL,
  `character_name`  varchar(12)       NOT NULL,
  `place`           tinyint unsigned  NOT NULL,
  `kills`           int unsigned      NOT NULL,
  `gold`            int unsigned      NOT NULL,
  `honor`           int unsigned      NOT NULL,
  `items`           varchar(100)      NOT NULL DEFAULT '' COMMENT 'entry:count,entry:count',
  `rewarded_at`     timestamp         NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_character` (`realm_id`, `character_guid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- Honor owed to players who were offline when a zone ended; paid at
-- their next login.
CREATE TABLE IF NOT EXISTS `bloodzone_pending_honor` (
  `realm_id`        int unsigned  NOT NULL DEFAULT '1',
  `character_guid`  int unsigned  NOT NULL,
  `honor`           int unsigned  NOT NULL,
  PRIMARY KEY (`realm_id`, `character_guid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

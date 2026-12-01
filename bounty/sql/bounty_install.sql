-- =========================================================
-- BOUNTIES: acore_scripts (fresh install)
--   bounty_bounties   every bounty, open and closed (also the payout log)
--   bounty_sightings  where a target was last seen: zone and position on
--                     the zone map (refreshed every 5 minutes; posters, map pin)
-- Times are unix seconds (as os.time()). Safe to re-run.
-- =========================================================

USE `acore_scripts`;

CREATE TABLE IF NOT EXISTS `bounty_bounties` (
  `id`              int unsigned      NOT NULL,
  `kind`            varchar(8)        NOT NULL COMMENT 'auto = the realm''s (kill streak), player = placed by a player',
  `target_guid`     int unsigned      NOT NULL,
  `target_name`     varchar(12)       NOT NULL,
  `target_account`  int unsigned      NOT NULL,
  `target_class`    tinyint unsigned  NOT NULL DEFAULT '0',
  `target_level`    tinyint unsigned  NOT NULL DEFAULT '0',
  `target_team`     tinyint unsigned  NOT NULL DEFAULT '0' COMMENT '0 Alliance, 1 Horde',
  `placer_guid`     int unsigned      NULL DEFAULT NULL COMMENT 'NULL for automatic bounties',
  `placer_account`  int unsigned      NULL DEFAULT NULL,
  `gold`            int unsigned      NOT NULL DEFAULT '0' COMMENT 'what the collector gets (after the fee)',
  `marks`           int unsigned      NOT NULL DEFAULT '0' COMMENT 'Marks of Blood for the collector',
  `fee`             int unsigned      NOT NULL DEFAULT '0' COMMENT 'gold kept by the realm when placed',
  `streak`          int unsigned      NOT NULL DEFAULT '0' COMMENT 'automatic: the target''s streak',
  `created_at`      int unsigned      NOT NULL,
  `expires_at`      int unsigned      NULL DEFAULT NULL COMMENT 'player bounties only',
  `status`          varchar(10)       NOT NULL DEFAULT 'open' COMMENT 'open, collected, lapsed, expired',
  `collector_guid`  int unsigned      NULL DEFAULT NULL,
  `closed_at`       int unsigned      NULL DEFAULT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_status_target` (`status`, `target_guid`),
  KEY `idx_placer` (`placer_account`, `status`),
  KEY `idx_collector` (`collector_guid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `bounty_sightings` (
  `target_guid`  int unsigned  NOT NULL,
  `zone_id`      int unsigned  NOT NULL,
  `map_x`        float         NULL DEFAULT NULL COMMENT '0..1 on the zone map',
  `map_y`        float         NULL DEFAULT NULL COMMENT '0..1 on the zone map',
  `seen_at`      int unsigned  NOT NULL,
  PRIMARY KEY (`target_guid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

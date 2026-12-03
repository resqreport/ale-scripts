-- =========================================================
-- THE WAR TABLE: the Hideout (account-wide base building), stage 2 (2026-12-03).
-- Only NEW tables: the running warband.lua doesn't read them yet, so this is safe on the live
-- server and safe to re-run. Then 2026_12_03_02_hideout_content.sql.
--   warband_buildings          what can be built (config)
--   warband_building_levels    per level: build time (real seconds), Den level needed, text
--   warband_building_costs     per level and resource: price (v1 only 'plunder', user 2026-12-03)
--   warband_building_effects   per level: effect key -> value (the level's TOTAL, not a delta);
--                              level 0 (no row) = the base value from CONFIG in warband.lua
--   warband_hideouts           one hideout per ACCOUNT (user, 2026-12-03)
--   warband_hideout_buildings  each account's building levels and running constructions
-- The account wallet (Plunder per account) and the per-account daily mission limit change
-- existing tables; they come with the rules (stage 3), applied together with the new Lua.
-- Design: knowledge base, systems/warband/HIDEOUT.md.
-- =========================================================

USE `acore_scripts`;

CREATE TABLE IF NOT EXISTS `warband_buildings` (
  `id`         smallint unsigned  NOT NULL,
  `code`       varchar(24)        NOT NULL COMMENT 'stable name for Lua/Flask, e.g. den, barracks',
  `name`       varchar(40)        NOT NULL,
  `text`       varchar(255)       NOT NULL DEFAULT '' COMMENT 'flavour on the building card',
  `icon`       varchar(128)       NOT NULL,
  `max_level`  tinyint unsigned   NOT NULL DEFAULT '5',
  `start_level` tinyint unsigned  NOT NULL DEFAULT '0' COMMENT 'level a new hideout has (the Den starts at 1)',
  `core`       tinyint(1)         NOT NULL DEFAULT '0' COMMENT '1 = part of the ~4-week core base',
  `plot_x`     smallint           NOT NULL DEFAULT '0' COMMENT 'position on the Hideout map (set with the window)',
  `plot_y`     smallint           NOT NULL DEFAULT '0',
  `sort`       smallint unsigned  NOT NULL DEFAULT '0',
  `enabled`    tinyint(1)         NOT NULL DEFAULT '1' COMMENT '0 = plot shown as coming later (walls, watchtower)',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_code` (`code`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `warband_building_levels` (
  `building_id`    smallint unsigned  NOT NULL,
  `level`          tinyint unsigned   NOT NULL COMMENT 'the level reached by this upgrade',
  `build_s`        int unsigned       NOT NULL COMMENT 'real build time; divided by HIDEOUT_TEST_DIVISOR while testing',
  `req_den_level`  tinyint unsigned   NOT NULL DEFAULT '0',
  `text`           varchar(255)       NOT NULL DEFAULT '' COMMENT 'what this level does, for the card',
  PRIMARY KEY (`building_id`, `level`),
  CONSTRAINT `fk_wbl_building` FOREIGN KEY (`building_id`) REFERENCES `warband_buildings` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `warband_building_costs` (
  `building_id`  smallint unsigned  NOT NULL,
  `level`        tinyint unsigned   NOT NULL,
  `resource`     varchar(16)        NOT NULL DEFAULT 'plunder' COMMENT 'v1: plunder only; later e.g. salvage',
  `amount`       int unsigned       NOT NULL,
  PRIMARY KEY (`building_id`, `level`, `resource`),
  CONSTRAINT `fk_wbc_level` FOREIGN KEY (`building_id`, `level`)
    REFERENCES `warband_building_levels` (`building_id`, `level`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `warband_building_effects` (
  `building_id`  smallint unsigned  NOT NULL,
  `level`        tinyint unsigned   NOT NULL,
  `effect_key`   varchar(32)        NOT NULL COMMENT 'known to warband.lua, e.g. roster_cap, max_running',
  `value`        int                NOT NULL COMMENT 'total at this level',
  PRIMARY KEY (`building_id`, `level`, `effect_key`),
  CONSTRAINT `fk_wbe_level` FOREIGN KEY (`building_id`, `level`)
    REFERENCES `warband_building_levels` (`building_id`, `level`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `warband_hideouts` (
  `account_id`  int unsigned  NOT NULL,
  `name`        varchar(40)   NOT NULL DEFAULT '',
  `created_at`  int unsigned  NOT NULL,
  PRIMARY KEY (`account_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `warband_hideout_buildings` (
  `account_id`    int unsigned       NOT NULL,
  `building_id`   smallint unsigned  NOT NULL,
  `level`         tinyint unsigned   NOT NULL DEFAULT '0',
  `upgrading_to`  tinyint unsigned   NULL DEFAULT NULL COMMENT 'set while under construction',
  `started_at`    int unsigned       NULL DEFAULT NULL,
  `finishes_at`   int unsigned       NULL DEFAULT NULL,
  `paid`          int unsigned       NOT NULL DEFAULT '0' COMMENT 'Plunder paid for the running upgrade (refunds)',
  `started_by`    int unsigned       NULL DEFAULT NULL COMMENT 'character guid that ordered it',
  `source`        varchar(8)         NOT NULL DEFAULT 'game' COMMENT 'game or flask',
  PRIMARY KEY (`account_id`, `building_id`),
  KEY `idx_finishes` (`finishes_at`),
  CONSTRAINT `fk_whb_hideout` FOREIGN KEY (`account_id`) REFERENCES `warband_hideouts` (`account_id`) ON DELETE CASCADE,
  CONSTRAINT `fk_whb_building` FOREIGN KEY (`building_id`) REFERENCES `warband_buildings` (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

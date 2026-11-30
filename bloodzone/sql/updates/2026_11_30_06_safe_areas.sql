-- =========================================================
-- BLOOD ZONE: update 2026_11_30_06 - safe areas
-- On a PvP realm the Blood Zone is free-for-all; these areas inside
-- a Blood Zone stay safe (no FFA flag there). Seeded with the
-- client's own sanctuaries inside our zones (AreaTable.dbc flag
-- 0x800: the Argent Tournament in Icecrown); add your own protected
-- spots (a town, a camp) by area ID. Safe to re-run.
-- =========================================================

USE `acore_scripts`;

CREATE TABLE IF NOT EXISTS `bloodzone_safe_areas` (
  `area_id`  int unsigned  NOT NULL COMMENT 'AreaTable.dbc area ID',
  `zone_id`  int unsigned  NOT NULL COMMENT 'the zone it belongs to',
  `name`     varchar(100)  NOT NULL DEFAULT '',
  `enabled`  tinyint(1)    NOT NULL DEFAULT '1',
  PRIMARY KEY (`area_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT IGNORE INTO `bloodzone_safe_areas` (`area_id`, `zone_id`, `name`) VALUES
(4658, 210, 'Argent Tournament Grounds'),
(4666, 210, 'Sunreaver Pavilion'),
(4667, 210, 'Silver Covenant Pavilion'),
(4669, 210, 'The Ring of Champions'),
(4670, 210, 'The Aspirants'' Ring'),
(4671, 210, 'The Argent Valiants'' Ring'),
(4672, 210, 'The Alliance Valiants'' Ring'),
(4673, 210, 'The Horde Valiants'' Ring'),
(4674, 210, 'Argent Pavilion'),
(4676, 210, 'Sunreaver Pavilion'),
(4677, 210, 'Silver Covenant Pavilion'),
(4862, 210, 'The Frozen Halls');

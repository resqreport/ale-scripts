-- =========================================================
-- BLOOD ZONE: update 2026_11_30_03 - world map marker
-- Where each zone sits on its continent's world map (0-1 from
-- the map's left/top edge), for the skull marker the UI draws.
-- Computed from WorldMapArea.dbc: the centre of the zone map's
-- world bounds, placed inside the continent map's bounds.
-- Safe to re-run.
-- =========================================================

USE `acore_scripts`;

SET @has_col := (SELECT COUNT(*) FROM information_schema.COLUMNS
    WHERE TABLE_SCHEMA = 'acore_scripts' AND TABLE_NAME = 'bloodzone_zones' AND COLUMN_NAME = 'map_x');
SET @sql := IF(@has_col = 0,
    'ALTER TABLE `bloodzone_zones`
        ADD COLUMN `map_x` decimal(6,4) NOT NULL DEFAULT ''0'' COMMENT ''Position on the continent world map, 0-1 from the left (0 = no marker)'' AFTER `map_art`,
        ADD COLUMN `map_y` decimal(6,4) NOT NULL DEFAULT ''0'' COMMENT ''Position on the continent world map, 0-1 from the top'' AFTER `map_x`',
    'DO 0');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

UPDATE `bloodzone_zones` SET `map_x` = 0.4587, `map_y` = 0.8027 WHERE `zone_id` = 10;   -- Duskwood
UPDATE `bloodzone_zones` SET `map_x` = 0.4698, `map_y` = 0.9014 WHERE `zone_id` = 33;   -- Stranglethorn Vale
UPDATE `bloodzone_zones` SET `map_x` = 0.4591, `map_y` = 0.4362 WHERE `zone_id` = 267;  -- Hillsbrad Foothills
UPDATE `bloodzone_zones` SET `map_x` = 0.5115, `map_y` = 0.4608 WHERE `zone_id` = 45;   -- Arathi Highlands
UPDATE `bloodzone_zones` SET `map_x` = 0.4959, `map_y` = 0.4096 WHERE `zone_id` = 331;  -- Ashenvale
UPDATE `bloodzone_zones` SET `map_x` = 0.5635, `map_y` = 0.8550 WHERE `zone_id` = 440;  -- Tanaris
UPDATE `bloodzone_zones` SET `map_x` = 0.4098, `map_y` = 0.5644 WHERE `zone_id` = 405;  -- Desolace
UPDATE `bloodzone_zones` SET `map_x` = 0.7297, `map_y` = 0.5769 WHERE `zone_id` = 394;  -- Grizzly Hills
UPDATE `bloodzone_zones` SET `map_x` = 0.6937, `map_y` = 0.3878 WHERE `zone_id` = 66;   -- Zul'Drak
UPDATE `bloodzone_zones` SET `map_x` = 0.3892, `map_y` = 0.2752 WHERE `zone_id` = 210;  -- Icecrown

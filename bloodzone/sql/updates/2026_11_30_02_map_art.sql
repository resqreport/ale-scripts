-- =========================================================
-- BLOOD ZONE: update 2026_11_30_02 - map art for the UI
-- The client's world-map folder for each zone
-- (WorldMapArea.dbc, internal name), used as the banner of
-- the zone's card in the Chaos window:
--   Interface\WorldMap\<map_art>\<map_art>1..12
-- Note: Hillsbrad is spelled "Hilsbrad" in the client.
-- Safe to re-run.
-- =========================================================

USE `acore_scripts`;

-- MySQL 8.4 has no ADD COLUMN IF NOT EXISTS: check first.
SET @has_col := (SELECT COUNT(*) FROM information_schema.COLUMNS
    WHERE TABLE_SCHEMA = 'acore_scripts' AND TABLE_NAME = 'bloodzone_zones' AND COLUMN_NAME = 'map_art');
SET @sql := IF(@has_col = 0,
    'ALTER TABLE `bloodzone_zones` ADD COLUMN `map_art` varchar(64) NOT NULL DEFAULT '''' COMMENT ''WorldMapArea.dbc internal name (UI banner); empty = no banner'' AFTER `name`',
    'DO 0');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

UPDATE `bloodzone_zones` SET `map_art` = 'Duskwood'        WHERE `zone_id` = 10;
UPDATE `bloodzone_zones` SET `map_art` = 'Stranglethorn'   WHERE `zone_id` = 33;
UPDATE `bloodzone_zones` SET `map_art` = 'Hilsbrad'        WHERE `zone_id` = 267;
UPDATE `bloodzone_zones` SET `map_art` = 'Arathi'          WHERE `zone_id` = 45;
UPDATE `bloodzone_zones` SET `map_art` = 'Ashenvale'       WHERE `zone_id` = 331;
UPDATE `bloodzone_zones` SET `map_art` = 'Tanaris'         WHERE `zone_id` = 440;
UPDATE `bloodzone_zones` SET `map_art` = 'Desolace'        WHERE `zone_id` = 405;
UPDATE `bloodzone_zones` SET `map_art` = 'GrizzlyHills'    WHERE `zone_id` = 394;
UPDATE `bloodzone_zones` SET `map_art` = 'ZulDrak'         WHERE `zone_id` = 66;
UPDATE `bloodzone_zones` SET `map_art` = 'IcecrownGlacier' WHERE `zone_id` = 210;

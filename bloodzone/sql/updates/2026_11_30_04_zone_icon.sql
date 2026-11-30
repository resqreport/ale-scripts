-- =========================================================
-- BLOOD ZONE: update 2026_11_30_04 - zone icon for the UI
-- Each zone's own achievement icon (SpellIcon.dbc paths,
-- Interface\Icons\...), shown in the Book of Grudges.
-- Safe to re-run.
-- =========================================================

USE `acore_scripts`;

SET @has_col := (SELECT COUNT(*) FROM information_schema.COLUMNS
    WHERE TABLE_SCHEMA = 'acore_scripts' AND TABLE_NAME = 'bloodzone_zones' AND COLUMN_NAME = 'icon');
SET @sql := IF(@has_col = 0,
    'ALTER TABLE `bloodzone_zones` ADD COLUMN `icon` varchar(128) NOT NULL DEFAULT '''' COMMENT ''UI icon, e.g. Interface\\\\Icons\\\\Achievement_Zone_Duskwood (SpellIcon.dbc); empty = default'' AFTER `map_y`',
    'DO 0');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

UPDATE `bloodzone_zones` SET `icon` = 'Interface\\Icons\\Achievement_Zone_Duskwood'           WHERE `zone_id` = 10;
UPDATE `bloodzone_zones` SET `icon` = 'Interface\\Icons\\Achievement_Zone_Stranglethorn_01'   WHERE `zone_id` = 33;
UPDATE `bloodzone_zones` SET `icon` = 'Interface\\Icons\\Achievement_Zone_HillsbradFoothills' WHERE `zone_id` = 267;
UPDATE `bloodzone_zones` SET `icon` = 'Interface\\Icons\\Achievement_Zone_ArathiHighlands_01' WHERE `zone_id` = 45;
UPDATE `bloodzone_zones` SET `icon` = 'Interface\\Icons\\Achievement_Zone_Ashenvale_01'       WHERE `zone_id` = 331;
UPDATE `bloodzone_zones` SET `icon` = 'Interface\\Icons\\Achievement_Zone_Tanaris_01'         WHERE `zone_id` = 440;
UPDATE `bloodzone_zones` SET `icon` = 'Interface\\Icons\\Achievement_Zone_Desolace'           WHERE `zone_id` = 405;
UPDATE `bloodzone_zones` SET `icon` = 'Interface\\Icons\\Achievement_Zone_GrizzlyHills_01'    WHERE `zone_id` = 394;
UPDATE `bloodzone_zones` SET `icon` = 'Interface\\Icons\\Achievement_Zone_ZulDrak_03'         WHERE `zone_id` = 66;
UPDATE `bloodzone_zones` SET `icon` = 'Interface\\Icons\\Achievement_Zone_IceCrown_01'        WHERE `zone_id` = 210;

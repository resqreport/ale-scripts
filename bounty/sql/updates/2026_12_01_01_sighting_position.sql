-- =========================================================
-- BOUNTIES: update 2026_12_01_01 - exact last-seen position
-- map_x / map_y = position on the zone's map (0..1, as the client's
-- world map uses it), from world X/Y and the zone bounds in
-- WorldMapArea.dbc (utilities/zone_bounds.lua). NULL = unknown
-- (e.g. Dalaran or a dungeon: no flat zone map).
-- Safe to re-run.
-- =========================================================

USE `acore_scripts`;

-- MySQL 8.4 has no ADD COLUMN IF NOT EXISTS: check first.
SET @has_col := (SELECT COUNT(*) FROM information_schema.COLUMNS
    WHERE TABLE_SCHEMA = 'acore_scripts' AND TABLE_NAME = 'bounty_sightings' AND COLUMN_NAME = 'map_x');
SET @sql := IF(@has_col = 0,
    'ALTER TABLE `bounty_sightings` ADD COLUMN `map_x` float NULL DEFAULT NULL COMMENT ''0..1 on the zone map'' AFTER `zone_id`, ADD COLUMN `map_y` float NULL DEFAULT NULL COMMENT ''0..1 on the zone map'' AFTER `map_x`',
    'DO 0');
PREPARE stmt FROM @sql;
EXECUTE stmt;
DEALLOCATE PREPARE stmt;

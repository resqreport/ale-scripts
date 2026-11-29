-- =========================================================
-- BLOOD ZONE: acore_scripts part (our own tables)
-- Target: MySQL 8.x. Safe to re-run (IF NOT EXISTS / INSERT IGNORE).
-- The acore_world part (events, weather rows, decorations) is
-- bloodzone_world.sql.
-- =========================================================

CREATE DATABASE IF NOT EXISTS `acore_scripts`
    DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;

USE `acore_scripts`;

-- Zones that can become the Blood Zone. Cached when the script loads
-- (edit, then .reload ale).
--   game_event_id : acore_world.game_event entry with this zone's decorations
--                   (world_event = 5, started/stopped only by the script)
--   weather_type  : 0 fine, 1 rain, 2 snow, 3 storm (sandstorm in deserts),
--                   86 thunders, 90 black rain; weather_grade 0.0-1.0
--                   (needs a game_weather row for the zone)
--   weight        : relative chance to be picked next (0 = never)
CREATE TABLE IF NOT EXISTS `bloodzone_zones` (
  `zone_id`        int unsigned      NOT NULL COMMENT 'AreaTable.dbc zone id',
  `name`           varchar(64)       NOT NULL,
  `map_id`         int unsigned      NOT NULL,
  `game_event_id`  tinyint unsigned  NOT NULL,
  `weather_type`   int unsigned      NOT NULL DEFAULT '3',
  `weather_grade`  float             NOT NULL DEFAULT '1',
  `weight`         int unsigned      NOT NULL DEFAULT '1',
  `enabled`        tinyint(1)        NOT NULL DEFAULT '1',
  PRIMARY KEY (`zone_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT IGNORE INTO `bloodzone_zones`
    (`zone_id`, `name`, `map_id`, `game_event_id`, `weather_type`, `weather_grade`, `weight`, `enabled`) VALUES
(10,  'Duskwood',            0,   200, 86, 1.0, 1, 1),
(33,  'Stranglethorn Vale',  0,   201, 1,  1.0, 1, 1),
(267, 'Hillsbrad Foothills', 0,   202, 86, 1.0, 1, 1),
(45,  'Arathi Highlands',    0,   203, 3,  1.0, 1, 1),
(331, 'Ashenvale',           1,   204, 90, 1.0, 1, 1),
(440, 'Tanaris',             1,   205, 3,  1.0, 1, 1),
(405, 'Desolace',            1,   206, 3,  1.0, 1, 1),
(394, 'Grizzly Hills',       571, 207, 2,  1.0, 1, 1),
(66,  'Zul''Drak',           571, 208, 2,  1.0, 1, 1),
(210, 'Icecrown',            571, 209, 2,  1.0, 1, 1);

-- The running Blood Zone, so a restart or .reload ale continues it
-- instead of starting a new one. One row per realm.
CREATE TABLE IF NOT EXISTS `bloodzone_state` (
  `realm_id`   int unsigned  NOT NULL DEFAULT '1',
  `zone_id`    int unsigned  NOT NULL,
  `ends_at`    int unsigned  NOT NULL COMMENT 'unix time',
  `updated_at` timestamp     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`realm_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- Announcement texts, cached at load. Placeholders: {zone}, {minutes}.
--   start     : a zone becomes the Blood Zone ({minutes} = its length)
--   remaining : at REMAINING_AT minutes left
--   end       : the zone's time is over
CREATE TABLE IF NOT EXISTS `bloodzone_messages` (
  `id`          int unsigned  NOT NULL AUTO_INCREMENT,
  `type`        varchar(10)   NOT NULL COMMENT 'start, remaining, end',
  `message`     varchar(255)  NOT NULL,
  `enabled`     tinyint(1)    NOT NULL DEFAULT '1',
  PRIMARY KEY (`id`),
  KEY `idx_type` (`type`, `enabled`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT IGNORE INTO `bloodzone_messages` (`id`, `type`, `message`) VALUES
(1, 'start', 'Blood flows in {zone}. For the next {minutes} minutes every kill there is worth double. Go and earn it.'),
(2, 'start', '{zone} is the Blood Zone now. Double experience, double honor, and nobody is safe.'),
(3, 'start', 'The killing ground has moved to {zone}. Twice the reward for every corpse you leave behind.'),
(4, 'remaining', '{minutes} minutes left in {zone}. If you are not bleeding yet, you are doing it wrong.'),
(5, 'remaining', 'The Blood Zone in {zone} closes in {minutes} minutes. Last chance to cash in.'),
(6, 'end', 'The Blood Zone in {zone} is over. Count your kills and lick your wounds.'),
(7, 'end', '{zone} goes quiet again. For now.');

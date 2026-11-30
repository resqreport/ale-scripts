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
  `map_art`        varchar(64)       NOT NULL DEFAULT '' COMMENT 'WorldMapArea.dbc internal name (UI banner); empty = no banner',
  `map_x`          decimal(6,4)      NOT NULL DEFAULT '0' COMMENT 'Position on the continent world map, 0-1 from the left (0 = no marker)',
  `map_y`          decimal(6,4)      NOT NULL DEFAULT '0' COMMENT 'Position on the continent world map, 0-1 from the top',
  `icon`           varchar(128)      NOT NULL DEFAULT '' COMMENT 'UI icon, e.g. Interface\\Icons\\Achievement_Zone_Duskwood (SpellIcon.dbc); empty = default',
  `map_id`         int unsigned      NOT NULL,
  `game_event_id`  tinyint unsigned  NOT NULL,
  `weather_type`   int unsigned      NOT NULL DEFAULT '3',
  `weather_grade`  float             NOT NULL DEFAULT '1',
  `weight`         int unsigned      NOT NULL DEFAULT '1',
  `enabled`        tinyint(1)        NOT NULL DEFAULT '1',
  PRIMARY KEY (`zone_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT IGNORE INTO `bloodzone_zones`
    (`zone_id`, `name`, `map_art`, `map_x`, `map_y`, `icon`, `map_id`, `game_event_id`, `weather_type`, `weather_grade`, `weight`, `enabled`) VALUES
(10,  'Duskwood',            'Duskwood',        0.4587, 0.8027, 'Interface\\Icons\\Achievement_Zone_Duskwood',           0,   200, 86, 1.0, 1, 1),
(33,  'Stranglethorn Vale',  'Stranglethorn',   0.4698, 0.9014, 'Interface\\Icons\\Achievement_Zone_Stranglethorn_01',   0,   201, 1,  1.0, 1, 1),
(267, 'Hillsbrad Foothills', 'Hilsbrad',        0.4591, 0.4362, 'Interface\\Icons\\Achievement_Zone_HillsbradFoothills', 0,   202, 86, 1.0, 1, 1),
(45,  'Arathi Highlands',    'Arathi',          0.5115, 0.4608, 'Interface\\Icons\\Achievement_Zone_ArathiHighlands_01', 0,   203, 3,  1.0, 1, 1),
(331, 'Ashenvale',           'Ashenvale',       0.4959, 0.4096, 'Interface\\Icons\\Achievement_Zone_Ashenvale_01',       1,   204, 90, 1.0, 1, 1),
(440, 'Tanaris',             'Tanaris',         0.5635, 0.8550, 'Interface\\Icons\\Achievement_Zone_Tanaris_01',         1,   205, 3,  1.0, 1, 1),
(405, 'Desolace',            'Desolace',        0.4098, 0.5644, 'Interface\\Icons\\Achievement_Zone_Desolace',           1,   206, 3,  1.0, 1, 1),
(394, 'Grizzly Hills',       'GrizzlyHills',    0.7297, 0.5769, 'Interface\\Icons\\Achievement_Zone_GrizzlyHills_01',    571, 207, 2,  1.0, 1, 1),
(66,  'Zul''Drak',           'ZulDrak',         0.6937, 0.3878, 'Interface\\Icons\\Achievement_Zone_ZulDrak_03',         571, 208, 2,  1.0, 1, 1),
(210, 'Icecrown',            'IcecrownGlacier', 0.3892, 0.2752, 'Interface\\Icons\\Achievement_Zone_IceCrown_01',        571, 209, 2,  1.0, 1, 1);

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

-- Portal arrival points (see updates/2026_11_30_05_portal_arrivals.sql).
CREATE TABLE IF NOT EXISTS `bloodzone_arrivals` (
  `id`       int unsigned      NOT NULL AUTO_INCREMENT,
  `zone_id`  int unsigned      NOT NULL COMMENT 'bloodzone_zones.zone_id',
  `team`     tinyint unsigned  NOT NULL DEFAULT '2' COMMENT '0 Alliance, 1 Horde, 2 anyone',
  `map_id`   int unsigned      NOT NULL,
  `x`        float             NOT NULL,
  `y`        float             NOT NULL,
  `z`        float             NOT NULL,
  `o`        float             NOT NULL DEFAULT '0',
  `name`     varchar(100)      NOT NULL DEFAULT '',
  `enabled`  tinyint(1)        NOT NULL DEFAULT '1',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_point` (`zone_id`, `team`, `x`, `y`),
  KEY `idx_zone` (`zone_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT IGNORE INTO `bloodzone_arrivals` (`zone_id`, `team`, `map_id`, `x`, `y`, `z`, `o`, `name`) VALUES
(10, 2, 0, -10606.8, 294.05, 31.8, 0, 'Duskwood, Ravenhill'),
(10, 2, 0, -10839.2, -480.76, 42.46, 0, 'Duskwood, Central GY'),
(10, 0, 0, -10774.3, -1189.67, 33.15, 0, 'Duskwood, Darkshire'),
(33, 2, 0, -14285, 288.45, 32.33, 0, 'Stranglethorn Vale, Booty Bay'),
(33, 2, 0, -11542.6, -228.64, 27.84, 0, 'Stranglethorn Vale, Northern Stranglethorn'),
(33, 2, 0, -13325.5, 153.6, 17.63, 0, 'Stranglethorn Vale, Gurubashi Arena'),
(33, 2, 0, -12547.2, -586.24, 39.53, 0, 'Stranglethorn Vale, Central GY'),
(33, 2, 0, -12001.2, 429.75, 2.95, 0, 'Stranglethorn Vale, Savage Coast'),
(45, 2, 0, -1307.66, -3192.15, 37.79, 0, 'Arathi Highlands, Eastern Road'),
(45, 2, 0, -1343.26, -2046.73, 70.67, 0, 'Arathi Highlands, Stromgarde'),
(66, 2, 571, 5703.97, -2467.94, 287.55, 0, 'Zul''Drak, Western GY'),
(66, 2, 571, 5557.91, -1615.61, 242.25, 0, 'Zul''Drak, Northwestern GY'),
(66, 2, 571, 5244.65, -2133.33, 244.75, 0, 'Zul''Drak, Southwestern GY'),
(66, 2, 571, 4939.81, -2958.49, 289.54, 0, 'Zul''Drak, Southern GY'),
(66, 2, 571, 5798.52, -3286.55, 363.38, 0, 'Zul''Drak, Central GY'),
(66, 2, 571, 5522.76, -4101.73, 364.36, 0, 'Zul''Drak, Southeastern GY'),
(66, 2, 571, 6618.71, -4795.52, 450.52, 0, 'Zul''Drak, Gun''Drak GY'),
(210, 2, 571, 6070.45, 85.97, 369.62, 0, 'Icecrown, Argent Vanguard'),
(210, 2, 571, 8188.08, 2859.48, 604.08, 0, 'Icecrown Glacier, Quarry GY'),
(210, 2, 571, 7233.66, 2159.7, 564.7, 0, 'Icecrown Glacier, Vrykul Central GY'),
(210, 2, 571, 7886.05, 718.78, 519.2, 0, 'Icecrown Glacier, Northeast Ice GY'),
(210, 2, 571, 7149.75, 3691.58, 817.85, 0, 'Icecrown Glacier, Jotunheim GY'),
(267, 2, 0, -898.73, -1473.56, 58.08, 0, 'Hillsbrad Foothills, Thoradin''s Wall'),
(267, 2, 0, -577.41, 118.94, 53.75, 0, 'Hillsbrad Foothills, Hillsbrad Fields'),
(267, 1, 0, -18.68, -981.17, 55.84, 0, 'Hillsbrad Foothills, Tarren Mill'),
(267, 0, 0, -732.8, -592.5, 22.66, 0, 'Hillsbrad Foothills, Southshore'),
(331, 2, 1, 2633.41, -629.73, 107.58, 0, 'Ashenvale, Astranaar'),
(331, 2, 1, 2421.72, -2953.62, 123.47, 0, 'Ashenvale, Kargathia'),
(331, 2, 1, 2928.99, 380.25, 91.67, 0, 'Ashenvale, Shrine of Aessina'),
(331, 2, 1, 2291.3, -1731.71, 118.36, 0, 'Ashenvale, Nightsong'),
(394, 2, 571, 3100.18, -1983.4, 83.31, 0, 'Grizzly Hills, Vileprey GY'),
(394, 2, 571, 3534.13, -2882.06, 204.62, 0, 'Grizzly Hills, Amberpine GY'),
(394, 2, 571, 4352.78, -4247.99, 162.32, 0, 'Grizzly Hills, Westfall GY'),
(394, 2, 571, 4117.91, -4816.41, 76.01, 0, 'Grizzly Hills, Eastern GY'),
(394, 2, 571, 3967.28, -2316.64, 213.87, 0, 'Grizzly Hills, Northwestern GY'),
(394, 2, 571, 2933.64, -2836.78, 73.69, 0, 'Grizzly Hills, Southwestern GY'),
(394, 2, 571, 4323.39, -3606.85, 248, 0, 'Grizzly Hills, Central GY'),
(394, 2, 571, 4421.3, -1981.25, 158.17, 0, 'Grizzly Hills, Drak''tharon GY'),
(405, 2, 1, -448.31, 2512.65, 93.08, 0, 'Desolace, Ethel Rethor'),
(405, 2, 1, -1439.21, 1972.74, 85.74, 0, 'Desolace, Ghost Walker Post'),
(405, 2, 1, -1783.51, 2857.27, 56.67, 0, 'Desolace, Sar''theris Strand'),
(405, 2, 1, -1967.22, 1723.91, 61.67, 0, 'Desolace, Mannoroc Coven'),
(405, 2, 1, -1553.23, 981.85, 90.29, 0, 'Desolace, Magram Village'),
(405, 2, 1, -481.84, 1221.74, 97.31, 0, 'Desolace, Roadside'),
(440, 2, 1, -7190.95, -3944.65, 9.23, 0, 'Tanaris, Gadgetzan'),
(440, 2, 1, -7754.16, -4971.9, 5.91, 0, 'Tanaris, Pirate GY'),
(440, 2, 1, -8591.8, -3629.76, 13.56, 0, 'Tanaris, Central GY'),
(440, 2, 1, -9044.9, -2721.88, 37.38, 0, 'Tanaris, Southwest GY'),
(440, 2, 1, -7753.64, -3009.76, 42.1, 0, 'Tanaris, Abyssal Sands');

-- Safe areas inside Blood Zones (see updates/2026_11_30_06_safe_areas.sql).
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

-- =========================================================
-- BLOOD ZONE: update 2026_11_30_05 - portal arrival points
-- Where the Blood Zone portal drops a player: the zone's own
-- graveyards (acore_world.graveyard_zone + game_graveyard),
-- copied here so they can be edited without touching core data.
-- Graveyards outside the zone (e.g. Lakeshire for Duskwood)
-- were left out. team: 0 = Alliance, 1 = Horde, 2 = anyone.
-- The portal uses the player's own faction's points if the
-- zone has any, else the "anyone" points; one at random.
-- Safe to re-run.
-- =========================================================

USE `acore_scripts`;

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

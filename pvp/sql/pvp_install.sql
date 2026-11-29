-- =========================================================
-- PVP KILL TRACKER: install SQL (fresh install)
-- Target: MySQL 8.x. Safe to re-run (IF NOT EXISTS / OR REPLACE).
--
-- Run as a MySQL user allowed to create databases/views, e.g.:
--   mysql -u root -p < pvp_install.sql
-- =========================================================

CREATE DATABASE IF NOT EXISTS `acore_scripts`
    DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;

USE `acore_scripts`;

-- One row per character: lifetime PvP statistics.
-- Name, faction, race, class and level are copied here on
-- every kill/death, so a website can show a leaderboard from
-- this table alone.
CREATE TABLE IF NOT EXISTS `pvp_player_stats` (
  `realm_id`        int unsigned      NOT NULL DEFAULT '1',
  `character_guid`  int unsigned      NOT NULL,
  `character_name`  varchar(12)       NOT NULL,
  `team_id`         tinyint unsigned  NOT NULL COMMENT '0 = Alliance, 1 = Horde',
  `race`            tinyint unsigned  NOT NULL COMMENT 'ChrRaces.dbc id',
  `class`           tinyint unsigned  NOT NULL COMMENT 'ChrClasses.dbc id',
  `level`           tinyint unsigned  NOT NULL,
  `kills`           int unsigned      NOT NULL DEFAULT '0' COMMENT 'counted open-world kills',
  `deaths`          int unsigned      NOT NULL DEFAULT '0' COMMENT 'deaths to counted kills',
  `current_streak`  int unsigned      NOT NULL DEFAULT '0' COMMENT 'counted kills since the last death of any kind',
  `best_streak`     int unsigned      NOT NULL DEFAULT '0',
  `last_kill_at`    timestamp         NULL DEFAULT NULL,
  `last_death_at`   timestamp         NULL DEFAULT NULL,
  `updated_at`      timestamp         NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`realm_id`, `character_guid`),
  KEY `idx_kills` (`realm_id`, `kills`),
  KEY `idx_best_streak` (`realm_id`, `best_streak`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- One row per open-world player-vs-player kill, counted or not
-- (dungeon, raid, battleground and arena kills are not logged).
-- skip_reason says why a kill did not count.
CREATE TABLE IF NOT EXISTS `pvp_kill_log` (
  `id`            bigint unsigned   NOT NULL AUTO_INCREMENT,
  `realm_id`      int unsigned      NOT NULL DEFAULT '1',
  `killed_at`     timestamp         NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `killer_guid`   int unsigned      NOT NULL,
  `killer_name`   varchar(12)       NOT NULL,
  `killer_level`  tinyint unsigned  NOT NULL,
  `killer_team`   tinyint unsigned  NOT NULL,
  `victim_guid`   int unsigned      NOT NULL,
  `victim_name`   varchar(12)       NOT NULL,
  `victim_level`  tinyint unsigned  NOT NULL,
  `victim_team`   tinyint unsigned  NOT NULL,
  `map_id`        int unsigned      NOT NULL,
  `zone_id`       int unsigned      NOT NULL,
  `by_pet`        tinyint(1)        NOT NULL DEFAULT '0' COMMENT '1 = killing blow by a pet/totem/guardian',
  `counted`       tinyint(1)        NOT NULL,
  `skip_reason`   varchar(20)       DEFAULT NULL COMMENT 'repeat, low_level, same_ip',
  PRIMARY KEY (`id`),
  KEY `idx_pair` (`realm_id`, `killer_guid`, `victim_guid`, `killed_at`),
  KEY `idx_killed_at` (`killed_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- Leaderboard for a website. Add your own LIMIT, e.g.:
--   SELECT * FROM acore_scripts.pvp_top_killers WHERE realm_id = 1 LIMIT 15;
CREATE OR REPLACE VIEW `pvp_top_killers` AS
SELECT
    `realm_id`,
    `character_guid`,
    `character_name`,
    `team_id`,
    `race`,
    `class`,
    `level`,
    `kills`,
    `deaths`,
    ROUND(`kills` / GREATEST(`deaths`, 1), 2) AS `kd_ratio`,
    `current_streak`,
    `best_streak`,
    `last_kill_at`
FROM `pvp_player_stats`
WHERE `kills` > 0
ORDER BY `kills` DESC, `best_streak` DESC, `deaths` ASC;

-- Announcement texts, cached in memory when the script loads (edit, then .reload ale).
--   type 'whisper': herald whisper to the killer at a WHISPER_AT milestone
--   type 'world'  : server-wide line at a WORLD_AT milestone
--   type 'ended'  : server-wide line when a counted kill ends a streak of ENDED_MIN or more
--   streak  : whisper/world = the exact milestone (0 = fallback for any milestone);
--             ended = minimum ended streak (the highest bracket that fits is used)
--   team_id : 0 Alliance, 1 Horde, NULL both (for whispers: the killer's faction)
-- Placeholders: {player} (killer) {victim} {streak} {zone} {class} {race} (killer's)
CREATE TABLE IF NOT EXISTS `pvp_messages` (
  `id`          int unsigned      NOT NULL AUTO_INCREMENT,
  `type`        varchar(10)       NOT NULL COMMENT 'whisper, world, ended',
  `streak`      int unsigned      NOT NULL DEFAULT '0',
  `team_id`     tinyint unsigned  DEFAULT NULL COMMENT '0 = Alliance, 1 = Horde, NULL = both',
  `message`     varchar(255)      NOT NULL,
  `enabled`     tinyint(1)        NOT NULL DEFAULT '1',
  `created_at`  timestamp         NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_type` (`type`, `enabled`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- Default texts (26).
INSERT IGNORE INTO `pvp_messages` (`id`, `type`, `streak`, `team_id`, `message`, `enabled`) VALUES
(1, 'whisper', 3, NULL, 'Three down, {player}. Keep that up and someone might actually start to worry.', 1),
(2, 'whisper', 3, NULL, 'That is three, {player}. Not bad. Not impressive either. Keep going.', 1),
(3, 'whisper', 5, NULL, 'Five kills without dying, {player}. People in {zone} are starting to say your name quietly.', 1),
(4, 'whisper', 5, NULL, 'Five in a row, {player}. I am almost proud. Almost.', 1),
(5, 'whisper', 10, NULL, 'Ten kills, {player}. The whole realm knows your name now, and half of it wants your head.', 1),
(6, 'whisper', 10, NULL, 'Ten. You have earned yourself a reputation, {player}, and a lot of enemies. Watch your back.', 1),
(7, 'whisper', 15, NULL, 'Fifteen, {player}. At this point the graveyards should start sending you thank-you letters.', 1),
(8, 'whisper', 15, NULL, 'Fifteen kills and still breathing. Whatever you are doing, {player}, do not stop now.', 1),
(9, 'whisper', 25, NULL, 'Twenty-five, {player}. Every bounty hunter in Azeroth just sat up straight.', 1),
(10, 'whisper', 25, NULL, 'Twenty-five without dying. You are not just a {class} anymore, {player}. You are a natural disaster.', 1),
(11, 'whisper', 50, NULL, 'Fifty, {player}. I have nothing left to teach you. Go and make them regret logging in.', 1),
(12, 'whisper', 50, NULL, 'Fifty kills in a row. Songs will be written about this, {player}. Mostly by widows.', 1),
(13, 'whisper', 0, NULL, 'That makes {streak} kills in a row, {player}. Do not get comfortable.', 1),
(14, 'world', 10, NULL, '{player} has killed 10 players without dying. Somebody should do something about that.', 1),
(15, 'world', 10, NULL, '{player} is on a 10-kill streak in {zone}. Approach with caution, or with friends.', 1),
(16, 'world', 25, NULL, '{player} has 25 kills without dying. At this point it is not a streak, it is a massacre.', 1),
(17, 'world', 25, NULL, 'Twenty-five kills and counting. {player} is turning {zone} into a graveyard.', 1),
(18, 'world', 50, NULL, '{player} has reached 50 kills without dying. The realm is officially in trouble.', 1),
(19, 'world', 50, NULL, 'Fifty kills. {player} is unstoppable, and everyone in {zone} should probably log out.', 1),
(20, 'world', 0, NULL, '{player} has {streak} kills without dying. Someone stop them.', 1),
(21, 'ended', 10, NULL, '{player} ended {victim}''s streak of {streak} kills. Every hero falls eventually.', 1),
(22, 'ended', 10, NULL, '{victim} was on a roll with {streak} kills. Then {player} happened.', 1),
(23, 'ended', 10, NULL, '{player} just ended {victim}''s {streak}-kill streak in {zone}. Someone buy {player} a drink.', 1),
(24, 'ended', 25, NULL, '{victim}''s streak of {streak} kills is over. {player} did the honors, and the realm breathes again.', 1),
(25, 'ended', 25, NULL, 'The massacre is over. {player} put an end to {victim} and their streak of {streak} kills.', 1),
(26, 'ended', 50, NULL, '{player} has killed {victim} and ended a streak of {streak} kills. Legends die like everyone else.', 1);


-- Level-gap rules, gap = killer level - victim level. Cached when the scripts load
-- (edit, then .reload ale). Gaps beyond the lowest/highest row use that row.
--   xp_percent    : share of the normal XP/honor for an equal-level kill (pvp_xp.lua)
--   counts_kill   : 0 = the kill does not count at all (logged as low_level)
--   counts_streak : 0 = counts as a kill, but does not raise the killer's streak
CREATE TABLE IF NOT EXISTS `pvp_level_gap` (
  `level_gap`      tinyint           NOT NULL COMMENT 'killer level - victim level',
  `xp_percent`     smallint unsigned NOT NULL,
  `counts_kill`    tinyint(1)        NOT NULL DEFAULT '1',
  `counts_streak`  tinyint(1)        NOT NULL DEFAULT '1',
  PRIMARY KEY (`level_gap`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT IGNORE INTO `pvp_level_gap` (`level_gap`, `xp_percent`, `counts_kill`, `counts_streak`) VALUES
(-5, 150, 1, 1), (-4, 140, 1, 1), (-3, 130, 1, 1), (-2, 120, 1, 1), (-1, 110, 1, 1),
(0, 100, 1, 1),
(1, 75, 1, 1), (2, 50, 1, 1), (3, 25, 1, 0), (4, 10, 1, 0),
(5, 0, 0, 0);

-- ---------------------------------------------------------
-- The worldserver's world-database user needs these rights
-- (the script uses WorldDBQuery / WorldDBExecute). Replace
-- 'acore'@'localhost' with the user from WorldDatabaseInfo:
--
-- GRANT SELECT, INSERT, UPDATE, DELETE ON `acore_scripts`.* TO 'acore'@'localhost';
--
-- A website only needs read access, ideally with its own user:
-- GRANT SELECT ON `acore_scripts`.`pvp_top_killers` TO 'website'@'localhost';
-- ---------------------------------------------------------

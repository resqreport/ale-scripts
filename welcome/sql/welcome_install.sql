-- =========================================================
-- CHAOS WELCOME SYSTEM: install SQL (fresh install)
-- Target: MySQL 8.x. Safe to re-run (IF NOT EXISTS / INSERT IGNORE).
--
-- Creates the custom schema `acore_scripts` and the three tables
-- the welcome system uses, then loads the default messages.
-- Run as a MySQL user allowed to create databases, e.g.:
--   mysql -u root -p < welcome_install.sql
--
-- Upgrading an older install? Don't run this file; run the
-- files in updates/ that you haven't run yet, in name order.
-- =========================================================

CREATE DATABASE IF NOT EXISTS `acore_scripts`
    DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;

USE `acore_scripts`;

-- Message pool. Placeholders: {player} {class} {race} {zone}.
-- team_id: 0 = Alliance only, 1 = Horde only, NULL = everyone.
CREATE TABLE IF NOT EXISTS `welcome_messages` (
  `id` int unsigned NOT NULL AUTO_INCREMENT,
  `message` varchar(500) NOT NULL,
  `team_id` tinyint unsigned DEFAULT NULL COMMENT '0 = Alliance, 1 = Horde, NULL = both',
  `category` varchar(50) NOT NULL DEFAULT 'chaos',
  `enabled` tinyint(1) NOT NULL DEFAULT '1',
  `created_at` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  KEY `idx_enabled_team` (`enabled`,`team_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- Which messages each character has already received
-- (so nobody sees a repeat until the pool is used up).
CREATE TABLE IF NOT EXISTS `welcome_message_history` (
  `realm_id` int unsigned NOT NULL DEFAULT '1',
  `character_guid` int unsigned NOT NULL,
  `message_id` int unsigned NOT NULL,
  `last_used_at` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`realm_id`,`character_guid`,`message_id`),
  KEY `idx_character` (`realm_id`,`character_guid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- When each character was last greeted (login cooldown).
CREATE TABLE IF NOT EXISTS `welcome_character_state` (
  `realm_id` int unsigned NOT NULL DEFAULT '1',
  `character_guid` int unsigned NOT NULL,
  `last_greeted_at` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `greet_count` int unsigned NOT NULL DEFAULT '0',
  PRIMARY KEY (`realm_id`,`character_guid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- Default messages (55).
INSERT IGNORE INTO `welcome_messages` (`id`, `message`, `team_id`, `category`, `enabled`) VALUES
(1, 'There you are, {player}. I was starting to think the Alliance had finally got you.', 1, 'greeting', 1),
(2, 'Look who decided to show up. Grab your weapons, {player}. Ashenvale is not going to burn itself.', 1, 'battle', 1),
(3, 'Hey, {player}. I killed four Humans on the road to Orgrimmar this morning. Try to beat that.', 1, 'battle', 1),
(4, 'Ah, {player}. A {class} with a pulse. That already makes you more useful than half of Orgrimmar.', 1, 'taunt', 1),
(5, '{player}, if you see a Night Elf in Stonetalon Mountains, do not ask questions. Just shoot.', 1, 'battle', 1),
(6, 'Took you long enough, {player}. The Crossroads has been attacked twice today. Go and do something about it.', 1, 'battle', 1),
(7, 'Watch your back out there, {player}. Even the Horde will stab you if the loot is good enough.', 1, 'ffa', 1),
(8, 'A word of advice, {player}: the guards protect you inside Orgrimmar. Nothing outside those walls will.', 1, 'ffa', 1),
(9, 'Waking up in {zone}, {player}? Brave. Or stupid. We will find out soon enough.', 1, 'zone', 1),
(10, 'Another {race} {class} ready for war. Good. The graveyards in Hillsbrad Foothills were getting lonely.', 1, 'taunt', 1),
(11, '{player}! Tarren Mill needs blood, and you look like you have plenty to spare.', 1, 'battle', 1),
(12, 'Do me a favor, {player}. If you die today, die somewhere the Alliance has to walk past your body.', 1, 'dark', 1),
(13, 'The spirits whispered your name today, {player}. Mostly they were laughing, but still.', 1, 'dark', 1),
(14, 'I saw a Gnome in {zone} earlier. He is not there anymore. Your turn, {player}.', 1, 'zone', 1),
(15, 'Keep your eyes open, {player}. Somebody in Stranglethorn Vale has been collecting Horde ears.', 1, 'battle', 1),
(16, 'Welcome to the fight, {player}. Thunder Bluff sends its regards. I send arrows.', 1, 'battle', 1),
(17, 'Ready, {player}? Good. Undercity is quiet, Silvermoon City is quiet, and I hate quiet.', 1, 'battle', 1),
(18, '{player}, a {class} who cannot kill is just a tourist. Prove me wrong today.', 1, 'taunt', 1),
(19, 'Good, you are here, {player}. Southshore will not raid itself, and the Alliance there still has too many teeth.', 1, 'dark', 1),
(20, '{player}, Wintergrasp is calling. The Alliance thinks they own it. Remind them they are renting.', 1, 'battle', 1),
(21, 'There you are, {player}. The Horde has been far too comfortable in Ashenvale lately.', 0, 'greeting', 1),
(22, 'Hello, {player}. I have a bear form, a bad mood and a list of Orcs. You can help with two of those.', 0, 'taunt', 1),
(23, '{player}! Good. Someone needs to explain to the Horde that Darkshore is not a holiday resort.', 0, 'battle', 1),
(24, 'Took you long enough, {player}. Southshore has burned twice today, and I am running out of patience.', 0, 'battle', 1),
(25, 'Ah, {player}. Another {race} {class} for the front line. Try to last longer than the previous one.', 0, 'taunt', 1),
(26, '{player}, if you pass through Duskwood, say hello to the Worgen. Then run. Quickly.', 0, 'dark', 1),
(27, 'Stormwind City is safe, {player}. Everything outside the gates is fair game, and that includes you.', 0, 'ffa', 1),
(28, '{player}, the Alliance is behind you. So is a Rogue, probably. Check before you mount up.', 0, 'ffa', 1),
(29, 'You woke up in {zone}, {player}. Try to leave it with more enemy corpses than you found.', 0, 'zone', 1),
(30, 'Hello, {player}. A Troll ambushed me near Stonetalon Mountains this morning. He will not be doing that again.', 0, 'battle', 1),
(31, '{player}, the trees of Ashenvale remember every Horde axe. So do I.', 0, 'dark', 1),
(32, 'Welcome to the war, {player}. Darnassus prays for peace. I prefer a sharp blade and a short fight.', 0, 'battle', 1),
(33, '{player}! The Exodar sends healers, Ironforge sends cannons, and I send you. Do not waste it.', 0, 'battle', 1),
(34, 'If a Tauren charges you today, {player}, do not panic. Just make sure it is the last thing he does.', 0, 'battle', 1),
(35, '{player}, I saw Horde scouts in Redridge Mountains. I trust you will deal with them like a civilized {class}.', 0, 'taunt', 1),
(36, 'Keep your guard up, {player}. Out here, even a Draenei Priest will kill you for your boots.', 0, 'ffa', 1),
(37, 'Good to see you, {player}. Tarren Mill still stands, and I find that personally offensive.', 0, 'battle', 1),
(38, '{player}, the graveyard in Elwynn Forest is full again. Try not to add yourself to the count.', 0, 'dark', 1),
(39, 'Hello, {player}. The moon is up, the Horde is out, and my claws are clean. Not for long.', 0, 'dark', 1),
(40, '{player}, do not trust anyone in Booty Bay. Not the Goblins, not the Horde and certainly not your own side.', 0, 'ffa', 1),
(41, '{player}. Sharpen something. Things are about to get loud.', NULL, 'greeting', 1),
(42, 'Try to stay alive for more than five minutes today, {player}. It is a low bar, but it is a bar.', NULL, 'dark', 1),
(43, 'You picked {zone} to wake up in, {player}? Interesting choice. Make it a bloody one.', NULL, 'zone', 1),
(44, '{player}, nobody is safe outside the cities. Not your enemies, not your friends and definitely not you.', NULL, 'ffa', 1),
(45, 'Rule one, {player}: kill first. Rule two: loot second. There is no rule three.', NULL, 'battle', 1),
(46, 'Hello, {player}. The graveyards are full, the bounties are high and the night is young.', NULL, 'dark', 1),
(47, 'Ah, {player}. Fresh blood. Well, fresh until someone in {zone} decides otherwise.', NULL, 'zone', 1),
(48, 'Wintergrasp is waiting, {player}. So is everyone who wants your gear.', NULL, 'battle', 1),
(49, '{player}, if you see someone standing still in the open, it is either a trap or an idiot. Kill it either way.', NULL, 'ffa', 1),
(50, 'Your armor looks far too clean, {player}. That is embarrassing. Go and fix it.', NULL, 'taunt', 1),
(51, 'Somebody in Dalaran was asking about you, {player}. They did not sound friendly.', NULL, 'dark', 1),
(52, '{player}, the last {race} {class} I met died in a very creative way. Surprise me.', NULL, 'taunt', 1),
(53, 'Stay out of trouble, {player}. Or at least make sure the trouble ends up dead.', NULL, 'dark', 1),
(54, 'Gadgetzan is selling bandages at a discount today, {player}. I think someone knows something.', NULL, 'dark', 1),
(55, 'Welcome to the bloodiest realm in Azeroth, {player}. Try to keep it that way.', NULL, 'ffa', 1);

-- ---------------------------------------------------------
-- The worldserver's world-database user must be able to use
-- this schema (the script reaches it through WorldDBQuery).
-- Replace 'acore'@'localhost' with the user from
-- WorldDatabaseInfo in worldserver.conf, then uncomment:
--
-- GRANT SELECT, INSERT, UPDATE, DELETE ON `acore_scripts`.* TO 'acore'@'localhost';
-- ---------------------------------------------------------

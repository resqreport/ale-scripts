-- =========================================================
-- CHAOS WELCOME SYSTEM: update 2026_11_28_01
-- For installs created before team_id existed. Run ONCE.
--
--   * adds welcome_messages.team_id (0 Alliance, 1 Horde, NULL both)
--   * replaces the single-column enabled index with (enabled, team_id)
--   * disables every existing message (kept, not deleted)
--   * inserts the new message set (55 messages)
--
-- The new messages use the categories greeting, battle, taunt,
-- ffa, zone, dark. To switch back to the old set:
--   UPDATE welcome_messages SET enabled =
--       category NOT IN ('greeting','battle','taunt','ffa','zone','dark');
-- =========================================================

USE `acore_scripts`;

ALTER TABLE `welcome_messages`
    ADD COLUMN `team_id` tinyint unsigned DEFAULT NULL
        COMMENT '0 = Alliance, 1 = Horde, NULL = both' AFTER `message`,
    DROP INDEX `idx_enabled`,
    ADD INDEX `idx_enabled_team` (`enabled`, `team_id`);

START TRANSACTION;

UPDATE `welcome_messages` SET `enabled` = 0;

INSERT INTO `welcome_messages` (`message`, `team_id`, `category`, `enabled`) VALUES
('There you are, {player}. I was starting to think the Alliance had finally got you.', 1, 'greeting', 1),
('Look who decided to show up. Grab your weapons, {player}. Ashenvale is not going to burn itself.', 1, 'battle', 1),
('Hey, {player}. I killed four Humans on the road to Orgrimmar this morning. Try to beat that.', 1, 'battle', 1),
('Ah, {player}. A {class} with a pulse. That already makes you more useful than half of Orgrimmar.', 1, 'taunt', 1),
('{player}, if you see a Night Elf in Stonetalon Mountains, do not ask questions. Just shoot.', 1, 'battle', 1),
('Took you long enough, {player}. The Crossroads has been attacked twice today. Go and do something about it.', 1, 'battle', 1),
('Watch your back out there, {player}. Even the Horde will stab you if the loot is good enough.', 1, 'ffa', 1),
('A word of advice, {player}: the guards protect you inside Orgrimmar. Nothing outside those walls will.', 1, 'ffa', 1),
('Waking up in {zone}, {player}? Brave. Or stupid. We will find out soon enough.', 1, 'zone', 1),
('Another {race} {class} ready for war. Good. The graveyards in Hillsbrad Foothills were getting lonely.', 1, 'taunt', 1),
('{player}! Tarren Mill needs blood, and you look like you have plenty to spare.', 1, 'battle', 1),
('Do me a favor, {player}. If you die today, die somewhere the Alliance has to walk past your body.', 1, 'dark', 1),
('The spirits whispered your name today, {player}. Mostly they were laughing, but still.', 1, 'dark', 1),
('I saw a Gnome in {zone} earlier. He is not there anymore. Your turn, {player}.', 1, 'zone', 1),
('Keep your eyes open, {player}. Somebody in Stranglethorn Vale has been collecting Horde ears.', 1, 'battle', 1),
('Welcome to the fight, {player}. Thunder Bluff sends its regards. I send arrows.', 1, 'battle', 1),
('Ready, {player}? Good. Undercity is quiet, Silvermoon City is quiet, and I hate quiet.', 1, 'battle', 1),
('{player}, a {class} who cannot kill is just a tourist. Prove me wrong today.', 1, 'taunt', 1),
('Good, you are here, {player}. Southshore will not raid itself, and the Alliance there still has too many teeth.', 1, 'dark', 1),
('{player}, Wintergrasp is calling. The Alliance thinks they own it. Remind them they are renting.', 1, 'battle', 1),
('There you are, {player}. The Horde has been far too comfortable in Ashenvale lately.', 0, 'greeting', 1),
('Hello, {player}. I have a bear form, a bad mood and a list of Orcs. You can help with two of those.', 0, 'taunt', 1),
('{player}! Good. Someone needs to explain to the Horde that Darkshore is not a holiday resort.', 0, 'battle', 1),
('Took you long enough, {player}. Southshore has burned twice today, and I am running out of patience.', 0, 'battle', 1),
('Ah, {player}. Another {race} {class} for the front line. Try to last longer than the previous one.', 0, 'taunt', 1),
('{player}, if you pass through Duskwood, say hello to the Worgen. Then run. Quickly.', 0, 'dark', 1),
('Stormwind City is safe, {player}. Everything outside the gates is fair game, and that includes you.', 0, 'ffa', 1),
('{player}, the Alliance is behind you. So is a Rogue, probably. Check before you mount up.', 0, 'ffa', 1),
('You woke up in {zone}, {player}. Try to leave it with more enemy corpses than you found.', 0, 'zone', 1),
('Hello, {player}. A Troll ambushed me near Stonetalon Mountains this morning. He will not be doing that again.', 0, 'battle', 1),
('{player}, the trees of Ashenvale remember every Horde axe. So do I.', 0, 'dark', 1),
('Welcome to the war, {player}. Darnassus prays for peace. I prefer a sharp blade and a short fight.', 0, 'battle', 1),
('{player}! The Exodar sends healers, Ironforge sends cannons, and I send you. Do not waste it.', 0, 'battle', 1),
('If a Tauren charges you today, {player}, do not panic. Just make sure it is the last thing he does.', 0, 'battle', 1),
('{player}, I saw Horde scouts in Redridge Mountains. I trust you will deal with them like a civilized {class}.', 0, 'taunt', 1),
('Keep your guard up, {player}. Out here, even a Draenei Priest will kill you for your boots.', 0, 'ffa', 1),
('Good to see you, {player}. Tarren Mill still stands, and I find that personally offensive.', 0, 'battle', 1),
('{player}, the graveyard in Elwynn Forest is full again. Try not to add yourself to the count.', 0, 'dark', 1),
('Hello, {player}. The moon is up, the Horde is out, and my claws are clean. Not for long.', 0, 'dark', 1),
('{player}, do not trust anyone in Booty Bay. Not the Goblins, not the Horde and certainly not your own side.', 0, 'ffa', 1),
('{player}. Sharpen something. Things are about to get loud.', NULL, 'greeting', 1),
('Try to stay alive for more than five minutes today, {player}. It is a low bar, but it is a bar.', NULL, 'dark', 1),
('You picked {zone} to wake up in, {player}? Interesting choice. Make it a bloody one.', NULL, 'zone', 1),
('{player}, nobody is safe outside the cities. Not your enemies, not your friends and definitely not you.', NULL, 'ffa', 1),
('Rule one, {player}: kill first. Rule two: loot second. There is no rule three.', NULL, 'battle', 1),
('Hello, {player}. The graveyards are full, the bounties are high and the night is young.', NULL, 'dark', 1),
('Ah, {player}. Fresh blood. Well, fresh until someone in {zone} decides otherwise.', NULL, 'zone', 1),
('Wintergrasp is waiting, {player}. So is everyone who wants your gear.', NULL, 'battle', 1),
('{player}, if you see someone standing still in the open, it is either a trap or an idiot. Kill it either way.', NULL, 'ffa', 1),
('Your armor looks far too clean, {player}. That is embarrassing. Go and fix it.', NULL, 'taunt', 1),
('Somebody in Dalaran was asking about you, {player}. They did not sound friendly.', NULL, 'dark', 1),
('{player}, the last {race} {class} I met died in a very creative way. Surprise me.', NULL, 'taunt', 1),
('Stay out of trouble, {player}. Or at least make sure the trouble ends up dead.', NULL, 'dark', 1),
('Gadgetzan is selling bandages at a discount today, {player}. I think someone knows something.', NULL, 'dark', 1),
('Welcome to the bloodiest realm in Azeroth, {player}. Try to keep it that way.', NULL, 'ffa', 1);

COMMIT;

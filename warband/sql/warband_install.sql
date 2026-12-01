-- =========================================================
-- THE WAR TABLE (warband): acore_scripts (fresh install)
-- Companion missions, per character. The database is the only truth: the
-- game server never caches these rows, and Flask only writes warband_requests
-- (the server applies them with the same rules as a click in game).
--
--   warband_companion_templates  config: who can be recruited (name, rarity, portrait)
--   warband_mission_templates    config: missions that can appear on a board
--   warband_companions           a character's cutthroats (level, xp, busy or idle)
--   warband_board                a character's missions on offer for a day
--   warband_board_days           rerolls used per character and day
--   warband_missions             every mission sent (running, ready, collected) = history
--   warband_mission_companions   who went on which mission
--   warband_currency             Plunder per character
--   warband_requests             queue of actions from outside the game (Flask, phones)
--
-- Times are unix seconds (as os.time()), days are the board day (starts 06:00).
-- Rarity: 1 Common, 2 Rare, 3 Epic. Gold columns are whole gold.
-- Safe to re-run (CREATE IF NOT EXISTS, INSERT IGNORE keeps edited rows).
-- =========================================================

USE `acore_scripts`;

-- ---------------------------------------------------------
-- Config
-- ---------------------------------------------------------

CREATE TABLE IF NOT EXISTS `warband_companion_templates` (
  `id`       int unsigned      NOT NULL AUTO_INCREMENT,
  `name`     varchar(40)       NOT NULL,
  `rarity`   tinyint unsigned  NOT NULL DEFAULT '1' COMMENT '1 Common, 2 Rare, 3 Epic',
  `icon`     varchar(128)      NOT NULL COMMENT 'Interface\\Icons\\... (must exist in SpellIcon.dbc)',
  `flavour`  varchar(200)      NOT NULL DEFAULT '',
  `weight`   int unsigned      NOT NULL DEFAULT '1' COMMENT 'chance to be drawn within its rarity; 0 = never',
  `enabled`  tinyint(1)        NOT NULL DEFAULT '1',
  PRIMARY KEY (`id`),
  KEY `idx_rarity` (`rarity`, `enabled`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `warband_mission_templates` (
  `id`               int unsigned      NOT NULL AUTO_INCREMENT,
  `name`             varchar(60)       NOT NULL,
  `text`             varchar(255)      NOT NULL DEFAULT '',
  `icon`             varchar(128)      NOT NULL COMMENT 'Interface\\Icons\\... (must exist in SpellIcon.dbc)',
  `level`            tinyint unsigned  NOT NULL DEFAULT '1' COMMENT 'mission level, compared with companion levels (1-20)',
  `duration_s`       int unsigned      NOT NULL DEFAULT '1800',
  `slots`            tinyint unsigned  NOT NULL DEFAULT '1' COMMENT 'max companions, 1-3',
  `plunder`          int unsigned      NOT NULL DEFAULT '0',
  `gold`             int unsigned      NOT NULL DEFAULT '0' COMMENT 'whole gold',
  `xp_items`         tinyint unsigned  NOT NULL DEFAULT '0' COMMENT 'Bottled Bloodlust count',
  `contract_chance`  tinyint unsigned  NOT NULL DEFAULT '0' COMMENT '% chance of a Cutthroat''s Contract on success',
  `contract_rarity`  tinyint unsigned  NOT NULL DEFAULT '1' COMMENT 'rarity of that contract',
  `weight`           int unsigned      NOT NULL DEFAULT '1' COMMENT 'chance to be drawn for a board; 0 = never',
  `enabled`          tinyint(1)        NOT NULL DEFAULT '1',
  PRIMARY KEY (`id`),
  KEY `idx_level` (`enabled`, `level`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ---------------------------------------------------------
-- Per character
-- ---------------------------------------------------------

CREATE TABLE IF NOT EXISTS `warband_companions` (
  `id`              int unsigned      NOT NULL AUTO_INCREMENT,
  `character_guid`  int unsigned      NOT NULL,
  `template_id`     int unsigned      NOT NULL,
  `level`           tinyint unsigned  NOT NULL DEFAULT '1',
  `xp`              int unsigned      NOT NULL DEFAULT '0' COMMENT 'towards the next level (100 x level)',
  `status`          varchar(10)       NOT NULL DEFAULT 'idle' COMMENT 'idle, mission',
  `mission_id`      int unsigned      NULL DEFAULT NULL COMMENT 'set while status = mission',
  `source`          varchar(16)       NOT NULL DEFAULT 'starter' COMMENT 'starter, contract, mission, gm',
  `created_at`      int unsigned      NOT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_owner` (`character_guid`, `status`),
  CONSTRAINT `fk_warband_companion_template` FOREIGN KEY (`template_id`)
    REFERENCES `warband_companion_templates` (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `warband_board` (
  `character_guid`  int unsigned      NOT NULL,
  `day`             date              NOT NULL,
  `slot`            tinyint unsigned  NOT NULL COMMENT '1-5',
  `template_id`     int unsigned      NOT NULL,
  `mission_id`      int unsigned      NULL DEFAULT NULL COMMENT 'set when sent (the offer is taken)',
  PRIMARY KEY (`character_guid`, `day`, `slot`),
  KEY `idx_day` (`day`),
  CONSTRAINT `fk_warband_board_template` FOREIGN KEY (`template_id`)
    REFERENCES `warband_mission_templates` (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `warband_board_days` (
  `character_guid`  int unsigned      NOT NULL,
  `day`             date              NOT NULL,
  `rerolls`         tinyint unsigned  NOT NULL DEFAULT '0',
  PRIMARY KEY (`character_guid`, `day`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `warband_missions` (
  `id`              int unsigned      NOT NULL AUTO_INCREMENT,
  `character_guid`  int unsigned      NOT NULL,
  `template_id`     int unsigned      NOT NULL,
  `started_at`      int unsigned      NOT NULL,
  `ends_at`         int unsigned      NOT NULL,
  `chance`          tinyint unsigned  NOT NULL COMMENT 'success %, frozen at start',
  `status`          varchar(10)       NOT NULL DEFAULT 'running' COMMENT 'running, ready, collected',
  `success`         tinyint(1)        NULL DEFAULT NULL COMMENT 'rolled at collect',
  `collected_at`    int unsigned      NULL DEFAULT NULL,
  `source`          varchar(8)        NOT NULL DEFAULT 'game' COMMENT 'game, flask',
  PRIMARY KEY (`id`),
  KEY `idx_owner` (`character_guid`, `status`),
  KEY `idx_due` (`status`, `ends_at`),
  CONSTRAINT `fk_warband_mission_template` FOREIGN KEY (`template_id`)
    REFERENCES `warband_mission_templates` (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `warband_mission_companions` (
  `mission_id`      int unsigned      NOT NULL,
  `companion_id`    int unsigned      NOT NULL,
  `level_at_start`  tinyint unsigned  NOT NULL,
  `xp_gained`       int unsigned      NULL DEFAULT NULL COMMENT 'set at collect',
  PRIMARY KEY (`mission_id`, `companion_id`),
  KEY `idx_companion` (`companion_id`),
  CONSTRAINT `fk_warband_mc_mission` FOREIGN KEY (`mission_id`)
    REFERENCES `warband_missions` (`id`) ON DELETE CASCADE,
  CONSTRAINT `fk_warband_mc_companion` FOREIGN KEY (`companion_id`)
    REFERENCES `warband_companions` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `warband_currency` (
  `character_guid`  int unsigned  NOT NULL,
  `plunder`         int unsigned  NOT NULL DEFAULT '0',
  `updated_at`      timestamp     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`character_guid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `warband_requests` (
  `id`              bigint unsigned   NOT NULL AUTO_INCREMENT,
  `character_guid`  int unsigned      NOT NULL,
  `action`          varchar(16)       NOT NULL COMMENT 'start, collect, reroll',
  `board_slot`      tinyint unsigned  NULL DEFAULT NULL COMMENT 'start: the offer to send',
  `mission_id`      int unsigned      NULL DEFAULT NULL COMMENT 'collect: the mission',
  `companion_ids`   varchar(40)       NULL DEFAULT NULL COMMENT 'start: e.g. 4,7,9',
  `created_at`      int unsigned      NOT NULL,
  `status`          varchar(10)       NOT NULL DEFAULT 'pending' COMMENT 'pending, done, rejected',
  `result`          varchar(255)      NULL DEFAULT NULL COMMENT 'outcome or why it was rejected',
  `processed_at`    int unsigned      NULL DEFAULT NULL,
  PRIMARY KEY (`id`),
  KEY `idx_pending` (`status`, `id`),
  KEY `idx_owner` (`character_guid`, `id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ---------------------------------------------------------
-- Seed: companions (portraits: Achievement_Character_*, checked in
-- SpellIcon.dbc 2026-12-01)
-- ---------------------------------------------------------

INSERT IGNORE INTO `warband_companion_templates` (`id`, `name`, `rarity`, `icon`, `flavour`, `weight`) VALUES
 -- Common
 ( 1, 'Grub the Unwashed',      1, 'Interface\\Icons\\Achievement_Character_Orc_Male',        'Smells like a battle. Fights like one too, sometimes.', 1),
 ( 2, 'Patch-Eye Willem',       1, 'Interface\\Icons\\Achievement_Character_Human_Male',      'Lost the eye in a card game. Kept the cards.', 1),
 ( 3, 'Mossbeard',              1, 'Interface\\Icons\\Achievement_Character_Dwarf_Male',      'Will do anything for ale. Anything.', 1),
 ( 4, 'Sniv',                   1, 'Interface\\Icons\\Achievement_Character_Gnome_Male',      'Small, quick and not to be trusted with matches.', 1),
 ( 5, 'Rotgut Mal',             1, 'Interface\\Icons\\Achievement_Character_Undead_Male',     'Already dead. Hard to scare.', 1),
 ( 6, 'Kessa Two-Knives',       1, 'Interface\\Icons\\Achievement_Character_Troll_Female',    'Had three knives once.', 1),
 ( 7, 'Brother Hollis',         1, 'Interface\\Icons\\Achievement_Character_Human_Female',    'Was thrown out of the abbey. Took the silver.', 1),
 ( 8, 'Old Hoof',               1, 'Interface\\Icons\\Achievement_Character_Tauren_Male',     'Slow to anger. Slower to stop.', 1),
 ( 9, 'Velas the Bored',        1, 'Interface\\Icons\\Achievement_Character_Bloodelf_Female', 'Only here because the alternative was poetry.', 1),
 (10, 'Durn Ashfoot',           1, 'Interface\\Icons\\Achievement_Character_Draenei_Male',    'Swears in three languages, none of them polite.', 1),
 -- Rare
 (11, 'Grizka the Skinner',     2, 'Interface\\Icons\\Achievement_Character_Orc_Female',      'Keeps a souvenir from every job.', 1),
 (12, 'Silent Thessaly',        2, 'Interface\\Icons\\Achievement_Character_Nightelf_Female', 'Nobody has heard her speak. Nobody has heard her coming either.', 1),
 (13, 'Zul''jen the Grinning',  2, 'Interface\\Icons\\Achievement_Character_Troll_Male',      'The grin is the last thing most people see.', 1),
 (14, 'Captain Merrow',         2, 'Interface\\Icons\\Achievement_Character_Human_Male',      'Had a ship. Has a price now.', 1),
 (15, 'Ironbelly Tusk',         2, 'Interface\\Icons\\Achievement_Character_Tauren_Female',   'Carries the loot. Carries the wounded. Charges extra.', 1),
 (16, 'Aelrin Coldhand',        2, 'Interface\\Icons\\Achievement_Character_Bloodelf_Male',   'Fingers like frost, conscience like a sieve.', 1),
 -- Epic
 (17, 'The Widow of Ashenvale', 3, 'Interface\\Icons\\Achievement_Character_Nightelf_Male',   'Every contract she takes ends in a funeral. Usually not hers.', 1),
 (18, 'Nalaya the Unbroken',    3, 'Interface\\Icons\\Achievement_Character_Draenei_Female',  'Survived three wars and a marriage.', 1),
 (19, 'Bloodmaw Gorrok',        3, 'Interface\\Icons\\Achievement_Character_Orc_Male',        'Retired warlord. Got bored of retiring.', 1),
 (20, 'Mistress Vey',           3, 'Interface\\Icons\\Achievement_Character_Human_Female',    'Runs half the smuggling in Booty Bay. Takes the other half personally.', 1);

-- ---------------------------------------------------------
-- Seed: missions (icons checked in SpellIcon.dbc 2026-12-01)
-- level 1-20; duration 30 min - 8 h; slots 1-3
-- ---------------------------------------------------------

INSERT IGNORE INTO `warband_mission_templates`
 (`id`, `name`, `text`, `icon`, `level`, `duration_s`, `slots`, `plunder`, `gold`, `xp_items`, `contract_chance`, `contract_rarity`, `weight`) VALUES
 ( 1, 'Shake Down a Peddler',    'A merchant on the road forgot to pay for protection. Remind him.',                     'Interface\\Icons\\INV_Misc_Coin_02',                       1,  1800, 1,  10,  1, 0,  0, 1, 3),
 ( 2, 'Rob the Collection Box',  'The chapel saves for a new roof. The roof can wait.',                                  'Interface\\Icons\\INV_Misc_Bag_11',                        2,  3600, 1,  15,  2, 1,  0, 1, 3),
 ( 3, 'Tavern Brawl',            'Start a fight, end a fight, empty the till while everyone is on the floor.',           'Interface\\Icons\\INV_Drink_04',                           3,  3600, 2,  20,  2, 1,  5, 1, 3),
 ( 4, 'Steal the Mail',          'Letters carry secrets. Secrets carry prices.',                                         'Interface\\Icons\\INV_Scroll_05',                          4,  7200, 1,  25,  3, 1,  5, 1, 2),
 ( 5, 'Raptor Rustling',         'Someone will pay good gold for raptors that are not theirs.',                          'Interface\\Icons\\Ability_Hunter_Pet_Raptor',              5,  7200, 2,  30,  4, 1, 10, 1, 2),
 ( 6, 'Scout the Crossroads',    'Count the guards, the carts and the hours between patrols.',                           'Interface\\Icons\\INV_Misc_Spyglass_02',                   6,  3600, 1,  25,  2, 1,  0, 1, 2),
 ( 7, 'Poison the Well',         'Not enough to kill. Just enough to make the garrison very, very busy.',                'Interface\\Icons\\Ability_Rogue_DeadlyBrew',               7, 10800, 2,  40,  5, 1, 10, 1, 2),
 ( 8, 'Ambush a Supply Kodo',    'Big beast, big load, small escort.',                                                   'Interface\\Icons\\Ability_Mount_Kodo_01',                  8, 10800, 3,  50,  6, 2, 10, 1, 2),
 ( 9, 'Break into the Vault',    'The key was easy. The guards will be harder.',                                         'Interface\\Icons\\INV_Misc_Key_14',                        9, 14400, 2,  55,  8, 2, 15, 1, 2),
 (10, 'Burn the Granary',        'A hungry town is an angry town. Angry towns pay to be calm again.',                    'Interface\\Icons\\Spell_Fire_Incinerate',                 10, 14400, 2,  60,  7, 2, 15, 1, 2),
 (11, 'Grave Robbing',           'The dead don''t need their rings.',                                                    'Interface\\Icons\\INV_Misc_Bone_HumanSkull_01',           11, 10800, 1,  50,  8, 2, 10, 1, 2),
 (12, 'Smuggle Black Powder',    'Get the barrels through the gate. Don''t drop them. Really, don''t.',                  'Interface\\Icons\\INV_Misc_Ammo_Gunpowder_01',            12, 21600, 2,  70, 10, 2, 15, 2, 2),
 (13, 'Map the Old Mine',        'Rumour says the dwarves left something behind. Rumour also says something ate them.',  'Interface\\Icons\\INV_Misc_Map_01',                       13, 14400, 3,  70, 10, 2, 15, 1, 2),
 (14, 'Ransom a Noble',          'He will be returned in perfect condition. Mostly.',                                    'Interface\\Icons\\Spell_Shadow_Charm',                    14, 21600, 2,  85, 15, 2, 20, 2, 2),
 (15, 'Raid the Caravan',        'Twenty wagons, forty guards, one very bad day for both.',                              'Interface\\Icons\\INV_Crate_01',                          15, 21600, 3,  90, 15, 3, 20, 2, 2),
 (16, 'Silence a Witness',       'He saw too much. Make sure he never says it.',                                         'Interface\\Icons\\Ability_Rogue_Ambush',                  16, 14400, 1,  80, 12, 2, 15, 2, 1),
 (17, 'Sniper''s Nest',          'One shot, one officer, one long run home.',                                            'Interface\\Icons\\Ability_Hunter_SniperShot',             17, 21600, 2, 100, 18, 3, 20, 2, 1),
 (18, 'Steal a Bloodstone',      'Cut, polished and guarded by people who are not paid enough.',                         'Interface\\Icons\\INV_Misc_Gem_Bloodstone_01',            18, 28800, 3, 110, 25, 3, 25, 2, 1),
 (19, 'Behead a Warlord',        'His head is worth more than his army. Bring it back.',                                 'Interface\\Icons\\Achievement_BG_KillXEnemies_GeneralsRoom', 19, 28800, 3, 120, 30, 3, 25, 3, 1),
 (20, 'Loot a Dragon''s Hoard',  'The dragon is asleep. Probably.',                                                      'Interface\\Icons\\INV_Misc_Head_Dragon_01',               20, 28800, 3, 120, 40, 3, 30, 3, 1);

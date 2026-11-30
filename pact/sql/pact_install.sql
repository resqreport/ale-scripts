-- =========================================================
-- BLOOD PACT + CONTRACTS: acore_scripts (fresh install)
--   pact_seasons            one row per season (4 weeks)
--   pact_tiers              rewards per tier and season
--   pact_progress           Marks of Blood per ACCOUNT and season
--   pact_claims             claimed tiers (per account; who claimed it)
--   pact_contract_templates the pool daily contracts are drawn from
--   pact_contracts          each account's contracts of a day (3 slots)
--   pact_contract_days      per account and day: rerolls used
-- Times are unix seconds in the server's local time (as os.time()).
-- A "day" is the contract day: it starts at the reset hour (06:00).
-- Item IDs verified in acore_world.item_template (2026-11-30); icons in
-- the client's SpellIcon.dbc. Safe to re-run.
-- =========================================================

USE `acore_scripts`;

CREATE TABLE IF NOT EXISTS `pact_seasons` (
  `id`              int unsigned      NOT NULL,
  `name`            varchar(64)       NOT NULL,
  `starts_at`       int unsigned      NOT NULL COMMENT 'unix time',
  `ends_at`         int unsigned      NOT NULL COMMENT 'unix time',
  `tiers`           tinyint unsigned  NOT NULL DEFAULT '30',
  `marks_per_tier`  int unsigned      NOT NULL DEFAULT '1000',
  `claim_days`      tinyint unsigned  NOT NULL DEFAULT '7' COMMENT 'days after the end during which tiers can still be claimed',
  `enabled`         tinyint(1)        NOT NULL DEFAULT '1',
  PRIMARY KEY (`id`),
  KEY `idx_time` (`starts_at`, `ends_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `pact_tiers` (
  `season_id`    int unsigned      NOT NULL,
  `tier`         tinyint unsigned  NOT NULL,
  `gold`         int unsigned      NOT NULL DEFAULT '0' COMMENT 'in gold, not copper',
  `honor`        int unsigned      NOT NULL DEFAULT '0',
  `item1_entry`  int unsigned      NOT NULL DEFAULT '0',
  `item1_count`  int unsigned      NOT NULL DEFAULT '0',
  `item2_entry`  int unsigned      NOT NULL DEFAULT '0',
  `item2_count`  int unsigned      NOT NULL DEFAULT '0',
  `big`          tinyint(1)        NOT NULL DEFAULT '0' COMMENT '1 = a highlighted reward (every 5th tier)',
  `label`        varchar(64)       NOT NULL DEFAULT '' COMMENT 'short text for the UI, e.g. the item name',
  PRIMARY KEY (`season_id`, `tier`),
  CONSTRAINT `fk_pact_tiers_season` FOREIGN KEY (`season_id`) REFERENCES `pact_seasons` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `pact_progress` (
  `account_id`  int unsigned  NOT NULL,
  `season_id`   int unsigned  NOT NULL,
  `marks`       int unsigned  NOT NULL DEFAULT '0',
  `updated_at`  timestamp     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`account_id`, `season_id`),
  KEY `idx_season_marks` (`season_id`, `marks`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `pact_claims` (
  `account_id`      int unsigned      NOT NULL,
  `season_id`       int unsigned      NOT NULL,
  `tier`            tinyint unsigned  NOT NULL,
  `character_guid`  int unsigned      NOT NULL COMMENT 'the character that claimed and received it',
  `claimed_at`      timestamp         NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`account_id`, `season_id`, `tier`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `pact_contract_templates` (
  `id`         int unsigned      NOT NULL AUTO_INCREMENT,
  `type`       varchar(32)       NOT NULL COMMENT 'see pact/README.md',
  `param1`     int               NOT NULL DEFAULT '0' COMMENT 'meaning depends on type',
  `param2`     int               NOT NULL DEFAULT '0',
  `target`     int unsigned      NOT NULL DEFAULT '1',
  `marks`      int unsigned      NOT NULL DEFAULT '150',
  `gold`       int unsigned      NOT NULL DEFAULT '0',
  `honor`      int unsigned      NOT NULL DEFAULT '0',
  `min_level`  tinyint unsigned  NOT NULL DEFAULT '1',
  `max_level`  tinyint unsigned  NOT NULL DEFAULT '255',
  `weight`     int unsigned      NOT NULL DEFAULT '1' COMMENT 'relative chance to be drawn; 0 = never',
  `icon`       varchar(128)      NOT NULL DEFAULT '',
  `text`       varchar(200)      NOT NULL COMMENT 'placeholders {target} {param1}',
  `enabled`    tinyint(1)        NOT NULL DEFAULT '1',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_contract` (`type`, `param1`, `param2`, `target`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `pact_contracts` (
  `account_id`   int unsigned      NOT NULL,
  `day`          date              NOT NULL COMMENT 'contract day (starts at the reset hour)',
  `slot`         tinyint unsigned  NOT NULL COMMENT '1-3',
  `template_id`  int unsigned      NOT NULL,
  `progress`     int unsigned      NOT NULL DEFAULT '0',
  `done_at`      timestamp         NULL DEFAULT NULL,
  PRIMARY KEY (`account_id`, `day`, `slot`),
  KEY `idx_day` (`day`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `pact_contract_days` (
  `account_id`  int unsigned      NOT NULL,
  `day`         date              NOT NULL,
  `rerolls`     tinyint unsigned  NOT NULL DEFAULT '0',
  PRIMARY KEY (`account_id`, `day`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- ---------------------------------------------------------
-- Season 1: 4 weeks from 2026-11-30 06:00 (server time)
-- ---------------------------------------------------------

INSERT IGNORE INTO `pact_seasons` (`id`, `name`, `starts_at`, `ends_at`, `tiers`, `marks_per_tier`, `claim_days`)
VALUES
(1, 'Pact of First Blood', UNIX_TIMESTAMP('2026-11-30 06:00:00'), UNIX_TIMESTAMP('2026-12-28 06:00:00'), 30, 1000, 7);

INSERT IGNORE INTO `pact_tiers` (`season_id`, `tier`, `gold`, `honor`, `item1_entry`, `item1_count`, `big`, `label`)
VALUES
(1, 1,  50,  0,    0,     0,  0, '50 Gold'),
(1, 2,  0,   500,  0,     0,  0, '500 Honor'),
(1, 3,  0,   0,    33447, 10, 0, 'Runic Healing Potion'),
(1, 4,  0,   0,    40211, 5,  0, 'Potion of Speed'),
(1, 5,  0,   0,    49343, 1,  1, 'Spectral Tiger Cub'),
(1, 6,  100, 0,    0,     0,  0, '100 Gold'),
(1, 7,  0,   1000, 0,     0,  0, '1,000 Honor'),
(1, 8,  0,   0,    40752, 10, 0, 'Emblem of Heroism'),
(1, 9,  0,   0,    43589, 5,  0, 'Wintergrasp Mark of Honor'),
(1, 10, 0,   0,    43349, 1,  1, 'Tabard of Brute Force'),
(1, 11, 150, 0,    0,     0,  0, '150 Gold'),
(1, 12, 0,   1500, 0,     0,  0, '1,500 Honor'),
(1, 13, 0,   0,    40753, 10, 0, 'Emblem of Valor'),
(1, 14, 0,   0,    40211, 10, 0, 'Potion of Speed'),
(1, 15, 0,   0,    43599, 1,  1, 'Big Blizzard Bear'),
(1, 16, 200, 0,    0,     0,  0, '200 Gold'),
(1, 17, 0,   2000, 0,     0,  0, '2,000 Honor'),
(1, 18, 0,   0,    45624, 10, 0, 'Emblem of Conquest'),
(1, 19, 0,   0,    43589, 10, 0, 'Wintergrasp Mark of Honor'),
(1, 20, 0,   0,    49646, 1,  1, 'Core Hound Pup'),
(1, 21, 250, 0,    0,     0,  0, '250 Gold'),
(1, 22, 0,   2500, 0,     0,  0, '2,500 Honor'),
(1, 23, 0,   0,    47241, 10, 0, 'Emblem of Triumph'),
(1, 24, 0,   0,    33447, 20, 0, 'Runic Healing Potion'),
(1, 25, 0,   0,    37719, 1,  1, 'Swift Zhevra'),
(1, 26, 300, 0,    0,     0,  0, '300 Gold'),
(1, 27, 0,   3000, 0,     0,  0, '3,000 Honor'),
(1, 28, 0,   0,    49426, 10, 0, 'Emblem of Frost'),
(1, 29, 0,   0,    23709, 1,  0, 'Tabard of Frost'),
(1, 30, 0,   0,    44160, 1,  1, 'Reins of the Red Proto-Drake');

-- ---------------------------------------------------------
-- Contract pool. Types (param1 meaning):
--   pvp_kills, pvp_kills_bz, pvp_higher_level, pvp_end_streak (min
--   streak), pvp_reach_streak (streak), bz_place (place or better),
--   creature_kills, creature_type (CreatureType: 1 Beast, 2 Dragonkin,
--   4 Elemental, 6 Undead, 7 Humanoid), creature_elite, creature_rare,
--   dungeon_boss, quests, gather (Trade Goods subclass: 6 Leather,
--   7 Metal & Stone, 9 Herb), duel_wins, bg_wins, loot_gold (gold)
-- ---------------------------------------------------------

INSERT IGNORE INTO `pact_contract_templates`
    (`type`, `param1`, `target`, `marks`, `min_level`, `weight`, `icon`, `text`)
VALUES
('pvp_kills',        0, 5,   150, 10, 3, 'Interface\\Icons\\Ability_Hunter_RapidKilling',          'Kill {target} players'),
('pvp_kills',        0, 10,  250, 10, 2, 'Interface\\Icons\\Ability_Hunter_RapidKilling',          'Kill {target} players'),
('pvp_kills_bz',     0, 3,   200, 10, 3, 'Interface\\Icons\\Spell_Deathknight_BloodPresence',      'Kill {target} players in the Killing Field'),
('pvp_kills_bz',     0, 8,   300, 10, 1, 'Interface\\Icons\\Spell_Deathknight_BloodPresence',      'Kill {target} players in the Killing Field'),
('pvp_higher_level', 0, 3,   200, 10, 2, 'Interface\\Icons\\Ability_Hunter_SniperShot',            'Kill {target} players above your level'),
('pvp_end_streak',   3, 1,   200, 10, 2, 'Interface\\Icons\\Ability_Hunter_MarkedForDeath',        'End a streak of {param1} or more kills'),
('pvp_reach_streak', 3, 1,   150, 10, 2, 'Interface\\Icons\\Ability_Warrior_Rampage',              'Reach a {param1}-kill streak'),
('pvp_reach_streak', 5, 1,   250, 10, 1, 'Interface\\Icons\\Ability_Warrior_Rampage',              'Reach a {param1}-kill streak'),
('bz_place',         3, 1,   300, 10, 1, 'Interface\\Icons\\Achievement_BG_KillXEnemies_GeneralsRoom', 'Finish in the top {param1} of a Killing Field'),
('creature_kills',   0, 50,  150, 1,  3, 'Interface\\Icons\\INV_Sword_04',                         'Kill {target} creatures'),
('creature_kills',   0, 100, 200, 1,  2, 'Interface\\Icons\\INV_Sword_04',                         'Kill {target} creatures'),
('creature_type',    7, 30,  150, 1,  2, 'Interface\\Icons\\INV_Misc_Head_Human_01',               'Kill {target} humanoids'),
('creature_type',    6, 30,  150, 1,  2, 'Interface\\Icons\\Spell_Shadow_RaiseDead',               'Kill {target} undead'),
('creature_type',    1, 30,  150, 1,  2, 'Interface\\Icons\\Ability_Hunter_BeastTaming',           'Kill {target} beasts'),
('creature_type',    4, 20,  150, 1,  1, 'Interface\\Icons\\Spell_Nature_EarthElemental_Totem',    'Kill {target} elementals'),
('creature_type',    2, 10,  200, 20, 1, 'Interface\\Icons\\INV_Misc_Head_Dragon_01',              'Kill {target} dragonkin'),
('creature_elite',   0, 5,   200, 10, 2, 'Interface\\Icons\\Ability_Warrior_Revenge',              'Kill {target} elite creatures'),
('creature_rare',    0, 1,   250, 10, 1, 'Interface\\Icons\\INV_Misc_Gem_Pearl_05',                'Kill a rare creature'),
('dungeon_boss',     0, 3,   250, 15, 2, 'Interface\\Icons\\Achievement_Dungeon_UtgardeKeep',      'Kill {target} dungeon bosses'),
('dungeon_boss',     0, 6,   300, 15, 1, 'Interface\\Icons\\Achievement_Dungeon_UtgardeKeep',      'Kill {target} dungeon bosses'),
('quests',           0, 3,   150, 1,  3, 'Interface\\Icons\\Achievement_Quests_Completed_08',      'Complete {target} quests'),
('quests',           0, 6,   250, 1,  2, 'Interface\\Icons\\Achievement_Quests_Completed_08',      'Complete {target} quests'),
('gather',           9, 15,  150, 1,  2, 'Interface\\Icons\\Trade_Herbalism',                      'Gather {target} herbs'),
('gather',           7, 15,  150, 1,  2, 'Interface\\Icons\\Trade_Mining',                         'Mine {target} ore or stone'),
('gather',           6, 15,  150, 1,  2, 'Interface\\Icons\\INV_Misc_Pelt_Wolf_01',                'Collect {target} leather'),
('duel_wins',        0, 3,   150, 10, 2, 'Interface\\Icons\\Ability_DualWield',                    'Win {target} duels'),
('bg_wins',          0, 1,   250, 10, 2, 'Interface\\Icons\\Achievement_BG_winWSG',                'Win a battleground'),
('bg_wins',          0, 2,   300, 10, 1, 'Interface\\Icons\\Achievement_BG_winAB',                 'Win {target} battlegrounds'),
('loot_gold',        0, 20,  150, 20, 2, 'Interface\\Icons\\INV_Misc_Coin_01',                     'Loot {target} gold from creatures'),
('loot_gold',        0, 50,  200, 60, 1, 'Interface\\Icons\\INV_Misc_Coin_01',                     'Loot {target} gold from creatures');

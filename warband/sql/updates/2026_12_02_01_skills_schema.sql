-- =========================================================
-- THE WAR TABLE: Training v2 = skills + mission requirements (2026-12-02). Run ONCE
-- (MySQL 8.4 has no ADD COLUMN IF NOT EXISTS); then 2026_12_02_02_skills_content.sql.
--   warband_skills             skills a cutthroat can learn (config, generated content)
--   warband_companion_skills   what each cutthroat knows: slot 1-3 (by rarity), rank 1-3
--   warband_mission_templates  + threats (counter skill ids) and requirements (skill/specialty/rarity/named)
--   warband_training           + skill trainings: kind learn / rank / swap
--   warband_requests           + skill ids for Flask (learn / rank / swap)
-- Design: knowledge base, systems/warband/DESIGN.md "Training v2".
-- =========================================================

USE `acore_scripts`;

CREATE TABLE IF NOT EXISTS `warband_skills` (
  `id`           smallint unsigned  NOT NULL,
  `name`         varchar(40)        NOT NULL,
  `icon`         varchar(128)       NOT NULL,
  `kind`         varchar(8)         NOT NULL COMMENT 'counter (beats a threat) or passive',
  `specialty`    varchar(16)        NULL DEFAULT NULL COMMENT 'counter: only cutthroats of this specialty learn it; passive: NULL = everyone',
  `threat`       varchar(40)        NOT NULL DEFAULT '' COMMENT 'counter: the mission threat it beats',
  `threat_icon`  varchar(128)       NOT NULL DEFAULT '' COMMENT 'counter: icon of the threat on mission cards',
  `effect`       varchar(16)        NOT NULL DEFAULT 'counter' COMMENT 'counter, injury, plunder, xp, speed',
  `value_1`      smallint           NOT NULL DEFAULT '0' COMMENT 'effect at rank 1 (% points)',
  `value_2`      smallint           NOT NULL DEFAULT '0',
  `value_3`      smallint           NOT NULL DEFAULT '0',
  `description`  varchar(255)       NOT NULL DEFAULT '' COMMENT '{v} = the value of the rank',
  `enabled`      tinyint(1)         NOT NULL DEFAULT '1',
  PRIMARY KEY (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE IF NOT EXISTS `warband_companion_skills` (
  `companion_id`  int unsigned       NOT NULL,
  `slot`          tinyint unsigned   NOT NULL COMMENT '1-3; a cutthroat has as many slots as its rarity',
  `skill_id`      smallint unsigned  NOT NULL,
  `rank`          tinyint unsigned   NOT NULL DEFAULT '1' COMMENT '1-3',
  `learned_at`    int unsigned       NOT NULL,
  PRIMARY KEY (`companion_id`, `slot`),
  UNIQUE KEY `uq_companion_skill` (`companion_id`, `skill_id`),
  KEY `idx_skill` (`skill_id`),
  CONSTRAINT `fk_warband_cskill_companion` FOREIGN KEY (`companion_id`)
    REFERENCES `warband_companions` (`id`) ON DELETE CASCADE,
  CONSTRAINT `fk_warband_cskill_skill` FOREIGN KEY (`skill_id`)
    REFERENCES `warband_skills` (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

ALTER TABLE `warband_mission_templates`
  ADD COLUMN `threats` varchar(16) NOT NULL DEFAULT ''
    COMMENT 'counter skill ids, e.g. 3,7: met = + chance by rank, unmet = - chance' AFTER `loot_ids`,
  ADD COLUMN `req_skill` smallint unsigned NULL DEFAULT NULL COMMENT 'someone in the crew knows this skill' AFTER `threats`,
  ADD COLUMN `req_rank` tinyint unsigned NOT NULL DEFAULT '1' COMMENT '... at least at this rank' AFTER `req_skill`,
  ADD COLUMN `req_specialty` varchar(16) NULL DEFAULT NULL COMMENT 'someone in the crew has this specialty' AFTER `req_rank`,
  ADD COLUMN `req_rarity` tinyint unsigned NULL DEFAULT NULL COMMENT 'someone in the crew is at least this rarity' AFTER `req_specialty`,
  ADD COLUMN `req_template` int unsigned NULL DEFAULT NULL
    COMMENT 'this named cutthroat (warband_companion_templates.id) is in the crew; rare offers only' AFTER `req_rarity`;

ALTER TABLE `warband_training`
  MODIFY COLUMN `kind` varchar(16) NOT NULL DEFAULT 'promote' COMMENT 'promote, learn, rank, swap',
  ADD COLUMN `skill_id` smallint unsigned NULL DEFAULT NULL COMMENT 'learn/rank/swap: the skill trained' AFTER `to_rarity`,
  ADD COLUMN `old_skill_id` smallint unsigned NULL DEFAULT NULL COMMENT 'swap: the skill forgotten' AFTER `skill_id`,
  ADD COLUMN `slot` tinyint unsigned NULL DEFAULT NULL COMMENT 'learn/rank/swap: the skill slot' AFTER `old_skill_id`,
  ADD COLUMN `to_rank` tinyint unsigned NULL DEFAULT NULL COMMENT 'learn/swap: 1, rank: the new rank' AFTER `slot`;

ALTER TABLE `warband_requests`
  ADD COLUMN `skill_id` smallint unsigned NULL DEFAULT NULL COMMENT 'learn/rank/swap: the skill' AFTER `companion_ids`,
  ADD COLUMN `old_skill_id` smallint unsigned NULL DEFAULT NULL COMMENT 'swap: the skill to forget' AFTER `skill_id`;

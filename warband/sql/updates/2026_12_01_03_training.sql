-- =========================================================
-- THE WAR TABLE: training (promotion), 2026-12-01. Run ONCE.
--   warband_companions.rarity   a companion's own rarity after a promotion (NULL = the template's)
--   warband_companions.train_id the training under way (status = 'training')
--   warband_training            every training, running and done (history, Flask)
-- =========================================================

USE `acore_scripts`;

ALTER TABLE `warband_companions`
  MODIFY COLUMN `status` varchar(10) NOT NULL DEFAULT 'idle' COMMENT 'idle, mission, infirmary, training',
  ADD COLUMN `rarity` tinyint unsigned NULL DEFAULT NULL COMMENT 'own rarity after a promotion; NULL = template' AFTER `template_id`,
  ADD COLUMN `train_id` int unsigned NULL DEFAULT NULL COMMENT 'set while status = training' AFTER `heals_at`;

CREATE TABLE IF NOT EXISTS `warband_training` (
  `id`              int unsigned      NOT NULL,
  `character_guid`  int unsigned      NOT NULL,
  `companion_id`    int unsigned      NOT NULL,
  `kind`            varchar(16)       NOT NULL DEFAULT 'promote',
  `from_rarity`     tinyint unsigned  NOT NULL,
  `to_rarity`       tinyint unsigned  NOT NULL,
  `level`           tinyint unsigned  NOT NULL COMMENT 'companion level at start',
  `plunder`         int unsigned      NOT NULL COMMENT 'paid',
  `started_at`      int unsigned      NOT NULL,
  `ends_at`         int unsigned      NOT NULL,
  `status`          varchar(10)       NOT NULL DEFAULT 'running' COMMENT 'running, done',
  `injured`         tinyint(1)        NOT NULL DEFAULT '0',
  `source`          varchar(8)        NOT NULL DEFAULT 'game',
  PRIMARY KEY (`id`),
  KEY `idx_owner` (`character_guid`, `status`),
  KEY `idx_due` (`status`, `ends_at`),
  CONSTRAINT `fk_warband_training_companion` FOREIGN KEY (`companion_id`)
    REFERENCES `warband_companions` (`id`) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

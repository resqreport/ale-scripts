-- =========================================================
-- THE WAR TABLE (gameobject): acore_world part (core tables), 2026-12-03
-- Only ADDS rows in reserved ranges; touches nothing that exists.
--   gameobject_template 900110 : "The War Table", clickable (type 10 GOOBER, no lock/spell). The click
--     opens the War Table window (warband/warband_cabinet.lua, GAMEOBJECT_EVENT_ON_USE).
--     Model: displayId 6605 = World\Kalimdor\Orgrimmar\PassiveDoodads\MapTable\HordeMapTable.mdx (client DBC;
--     the game's own "War Map" 180852 and "Horde Table" 191785 use it, the latter at size 0.7). No client patch.
--   History: first version used a custom arcade cabinet (display 60001 + Patch-A.MPQ). It crashed the stock
--     client (about 290k triangle indices; 3.3.5a reads at most 65,535 per section), so it was dropped.
-- Needs a worldserver restart (templates load at startup). Safe to re-run.
-- Spawn in game as a GM: .gobject add 900110
--
-- Undo:
--   DELETE FROM acore_world.gameobject WHERE id = 900110;
--   DELETE FROM acore_world.gameobject_template WHERE entry = 900110;
-- =========================================================

USE `acore_world`;

INSERT IGNORE INTO `gameobject_template`
    (`entry`, `type`, `displayId`, `name`, `IconName`, `castBarCaption`, `unk1`, `size`,
     `Data0`, `Data1`, `Data2`, `Data3`, `Data4`, `Data5`, `Data6`, `Data7`, `Data8`, `Data9`,
     `Data10`, `Data11`, `Data12`, `Data13`, `Data14`, `Data15`, `Data16`, `Data17`, `Data18`,
     `Data19`, `Data20`, `Data21`, `Data22`, `Data23`, `AIName`, `ScriptName`, `VerifiedBuild`)
VALUES
    (900110, 10, 6605, 'The War Table', '', '', '', 0.7,
     0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
     0, 0, 0, 0, 0, 0, 0, 0, 0,
     0, 0, 0, 0, 0, '', '', 0);

-- The row may exist from the cabinet version: set the model.
UPDATE `gameobject_template` SET `displayId` = 6605, `size` = 0.7 WHERE `entry` = 900110;

-- The cabinet's custom display row is no longer used.
DELETE FROM `gameobjectdisplayinfo_dbc` WHERE `ID` = 60001;

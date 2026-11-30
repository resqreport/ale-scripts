-- =========================================================
-- BLOOD ZONE PORTAL: acore_world part (core table)
-- Only ADDS one row in a reserved range; touches nothing that exists.
--   gameobject_template 900100 : "Rift to the Killing Field", a clickable
--     portal (type 10 GOOBER, no lock/spell) with the classic mage portal
--     model (displayId 4396, MagePortal_Stormwind.mdx in the client's
--     GameObjectDisplayInfo.dbc). The click is handled by
--     bloodzone/bloodzone_portal.lua (GAMEOBJECT_EVENT_ON_USE).
--     (First version used 9529 from template 19529: not in the client's
--     DBC, so the portal was invisible. Always check displayIds there.)
-- Needs a worldserver restart (templates are loaded at startup). Safe to re-run.
--
-- Undo:
--   DELETE FROM acore_world.gameobject_template WHERE entry = 900100;
-- =========================================================

USE `acore_world`;

INSERT IGNORE INTO `gameobject_template`
    (`entry`, `type`, `displayId`, `name`, `IconName`, `castBarCaption`, `unk1`, `size`,
     `Data0`, `Data1`, `Data2`, `Data3`, `Data4`, `Data5`, `Data6`, `Data7`, `Data8`, `Data9`,
     `Data10`, `Data11`, `Data12`, `Data13`, `Data14`, `Data15`, `Data16`, `Data17`, `Data18`,
     `Data19`, `Data20`, `Data21`, `Data22`, `Data23`, `AIName`, `ScriptName`, `VerifiedBuild`)
VALUES
    (900100, 10, 4396, 'Rift to the Killing Field', '', '', '', 1,
     0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
     0, 0, 0, 0, 0, 0, 0, 0, 0,
     0, 0, 0, 0, 0, '', '', 0);

-- The row may already exist from the first version: set the model.
UPDATE `gameobject_template` SET `displayId` = 4396, `size` = 1 WHERE `entry` = 900100;

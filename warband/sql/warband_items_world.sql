-- =========================================================
-- THE WAR TABLE (warband): items in acore_world (core DB)
--
-- The 3.3.5 client takes an item's BAG ICON from its own Item.dbc (by
-- item id), not from the server. New ids (e.g. 910001) are not in the
-- client's Item.dbc and show a red question mark; fixing that needs a
-- client patch for every player. Instead we REUSE four dead items that
-- the client already knows with a fitting icon: nothing on this server
-- gives them out (checked 2026-12-01: all *_loot_template, npc_vendor,
-- quest rewards/requirements/start items/drops, playercreateinfo_item,
-- SmartAI add-item, Spell.dbc create-item effects) and no player owns one.
--
--   entry  ours                            client icon     old (dead) item
--   842    Cutthroat's Contract (Common)   INV_Scroll_02   Deprecated Wolf Summoning (Mount)
--   3513   Cutthroat's Contract (Rare)     INV_Scroll_04   Deprecated Contract for the Magistrate
--   3504   Cutthroat's Contract (Epic)     INV_Scroll_05   Deprecated Encrypted Letterr
--   1268   Bottled Bloodlust               INV_Potion_13   Deprecated Bottle of Moonshine
--
-- class/subclass/displayid/Material match the client's Item.dbc row.
-- Originals: knowledge base server-config/backups/item_template_842_3513_3504_1268.orig.sql
-- (run it to undo). An AzerothCore update could in theory rewrite these
-- dead rows: re-run this file after core DB updates if the items look wrong.
--
-- Right-click is handled by warband/warband.lua (ITEM_EVENT_ON_USE). The
-- client only lets an item be used when it has an on-use spell, so each
-- carries spell 36177 "Dummy" (instant, caster only, no cost, no tooltip
-- text, used by no other item); the script returns false, so it is never cast.
--
-- item_template is read at worldserver start: needs a restart.
-- Safe to re-run.
-- =========================================================

USE `acore_world`;

-- The first version used new ids (red question marks); gone.
DELETE FROM `item_template` WHERE `entry` BETWEEN 910001 AND 910004;

REPLACE INTO `item_template`
 (`entry`, `class`, `subclass`, `name`, `displayid`, `Quality`, `Flags`, `BuyCount`, `BuyPrice`, `SellPrice`,
  `InventoryType`, `ItemLevel`, `RequiredLevel`, `maxcount`, `stackable`, `bonding`, `Material`,
  `spellid_1`, `spelltrigger_1`, `spellcharges_1`, `spellcooldown_1`, `spellcategory_1`, `spellcategorycooldown_1`,
  `description`) VALUES
 ( 842, 15, 0, 'Cutthroat''s Contract', 7015, 2, 0, 1, 0, 0, 0, 1, 0, 0, 20, 0, -1,
  36177, 0, 0, -1, 0, -1, 'Right-click to sign a Common cutthroat to your War Table crew.'),
 (3513, 12, 0, 'Cutthroat''s Contract', 7085, 3, 0, 1, 0, 0, 0, 1, 0, 0, 20, 0, -1,
  36177, 0, 0, -1, 0, -1, 'Right-click to sign a Rare cutthroat to your War Table crew.'),
 (3504, 12, 0, 'Cutthroat''s Contract', 6270, 4, 0, 1, 0, 0, 0, 1, 0, 0, 20, 0, -1,
  36177, 0, 0, -1, 0, -1, 'Right-click to sign an Epic cutthroat to your War Table crew.'),
 (1268,  0, 8, 'Bottled Bloodlust', 2357, 2, 0, 1, 0, 0, 0, 1, 0, 0, 20, 1, -1,
  36177, 0, 0, -1, 0, -1, 'What your cutthroats learned, bottled. Drink it: experience, or honor and Plunder at the level cap.');

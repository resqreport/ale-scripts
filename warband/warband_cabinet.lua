-- =========================================================
-- THE WAR TABLE CABINET (2026-12-03)
-- A clickable gameobject that opens the War Table window: Thrall's
-- map table from Grommash Hold (display 6605, in every client; the
-- custom cabinet crashed stock clients). Rows: warband_cabinet_world.sql.
--
-- ALE: RegisterGameObjectEvent(entry, GAMEOBJECT_EVENT_ON_USE = 14,
-- fn(event, go, player)); returning true stops the normal use
-- (mod-ale GlobalMethods.h; same as bloodzone_portal.lua).
-- Opening goes through Warband.ShowWindow (warband.lua), which checks
-- access and tells the client (AIO "Show").
-- =========================================================

local CONFIG = {
    GO_ENTRY = 900110,          -- gameobject_template
    TAB = 1,                    -- the window's tab to open (1 missions ... 5 hideout)
}

local GAMEOBJECT_EVENT_ON_USE = 14

-- Bare name (instructions/ale/script-loading.md): the module ALE already
-- loaded, not a second copy.
local Warband = require("warband")

local function OnCabinetUse(event, go, player)
    if not player or not player:IsInWorld() then
        return true
    end
    if not Warband.ShowWindow then
        player:SendBroadcastMessage("The War Table is still being set up. Try again in a moment.")
        return true
    end
    Warband.ShowWindow(player, CONFIG.TAB)
    return true
end

RegisterGameObjectEvent(CONFIG.GO_ENTRY, GAMEOBJECT_EVENT_ON_USE, OnCabinetUse)

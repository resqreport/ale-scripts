-- =========================================================
-- LEVEL CAP UI (AIO addon)
--
-- Shows the normal XP bar above level 80.
--
-- The 3.3.5a client hard-codes the level cap per expansion
-- (FrameXML ReputationFrame.lua):
--   MAX_PLAYER_LEVEL_TABLE[2] = 80
--   MAX_PLAYER_LEVEL = MAX_PLAYER_LEVEL_TABLE[GetAccountExpansionLevel()]
-- set once when the interface loads. ReputationWatchBar_Update
-- shows MainMenuExpBar only while level < MAX_PLAYER_LEVEL, so at
-- 80+ the bar is hidden even though the server keeps sending
-- XP (UnitXP / UnitXPMax are correct).
--
-- This addon raises the client's cap to ours and redraws the
-- bars. Nothing is sent to the server.
--
-- Known side effect: setting a Blizzard global from an addon
-- "taints" it. If the bars change visibility during combat (only
-- when reaching the cap, 89 -> 90, in a fight) the client may
-- print "Interface action blocked" once. Harmless.
-- =========================================================

local AIO = AIO or require("AIO")

if AIO.AddAddon() then
    return
end

-- Must match MaxPlayerLevel in worldserver.conf (and
-- CONFIG.MAX_LEVEL in pvp/pvp_xp.lua).
local SERVER_MAX_LEVEL = 90

local function ApplyCap()
    if type(MAX_PLAYER_LEVEL_TABLE) == "table" then
        for expansion, cap in pairs(MAX_PLAYER_LEVEL_TABLE) do
            if type(cap) == "number" and cap < SERVER_MAX_LEVEL then
                MAX_PLAYER_LEVEL_TABLE[expansion] = SERVER_MAX_LEVEL
            end
        end
    end

    if type(MAX_PLAYER_LEVEL) ~= "number" or MAX_PLAYER_LEVEL < SERVER_MAX_LEVEL then
        MAX_PLAYER_LEVEL = SERVER_MAX_LEVEL
    end

    -- Redraw: XP bar, max-level strip, rested tick.
    if ReputationWatchBar_Update then
        ReputationWatchBar_Update()
    end
    if MainMenuExpBar_Update then
        MainMenuExpBar_Update()
    end
    if ExhaustionTick_OnEvent and ExhaustionTick then
        ExhaustionTick_OnEvent(ExhaustionTick, "UPDATE_EXHAUSTION")
    end
end

-- AIO runs addons after login; apply now, and again if the
-- client ever re-reads its expansion level.
ApplyCap()

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("UPDATE_EXPANSION_LEVEL")
watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
watcher:SetScript("OnEvent", function()
    if MAX_PLAYER_LEVEL ~= SERVER_MAX_LEVEL then
        ApplyCap()
    end
end)

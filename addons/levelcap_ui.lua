-- =========================================================
-- LEVEL CAP UI (AIO addon)
--
-- Shows the normal XP bar above level 80.
--
-- The 3.3.5a client hard-codes the level cap per expansion
-- (FrameXML ReputationFrame.lua):
--   MAX_PLAYER_LEVEL = MAX_PLAYER_LEVEL_TABLE[GetAccountExpansionLevel()]  -- 80
-- ReputationWatchBar_Update shows MainMenuExpBar only while
-- level < MAX_PLAYER_LEVEL, so at 80+ the bar is hidden even though
-- the server keeps sending XP (UnitXP / UnitXPMax are correct).
--
-- How (2026-12-01, taint-free version): we leave Blizzard's
-- MAX_PLAYER_LEVEL alone. Overwriting a Blizzard global from an
-- addon "taints" every piece of Blizzard code that reads it, which
-- can block actions and stop frames updating. Instead a
-- hooksecurefunc post-hook runs after ReputationWatchBar_Update and,
-- below our own cap, redoes what Blizzard does below its cap: the XP
-- bar, the reputation bar stacked above it, no max-level strip.
-- Then it lets the game re-place the bars above (they depend on
-- which bars are shown), out of combat only.
--
-- Known limit: exactly at level 80 the rested-XP tick is hidden
-- (MainMenuBar.lua hides it at level == MAX_PLAYER_LEVEL); the blue
-- rested colour of the bar still shows.
-- Nothing is sent to the server.
-- =========================================================

local AIO = AIO or require("AIO")

if AIO.AddAddon() then
    return
end

-- Must match MaxPlayerLevel in worldserver.conf (and
-- CONFIG.MAX_LEVEL in pvp/pvp_xp.lua).
local SERVER_MAX_LEVEL = 90

local repositionAfterCombat = CreateFrame("Frame")

local function Reposition()
    if InCombatLockdown() then
        repositionAfterCombat:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    repositionAfterCombat:UnregisterEvent("PLAYER_REGEN_ENABLED")
    if UIParent_ManageFramePositions then
        UIParent_ManageFramePositions()
    end
    if updateContainerFrameAnchors then
        updateContainerFrameAnchors()
    end
end
repositionAfterCombat:SetScript("OnEvent", Reposition)

-- After Blizzard's update: the bars as Blizzard shows them below its
-- cap (same calls as the "newLevel < MAX_PLAYER_LEVEL" branches of
-- ReputationWatchBar_Update).
local function ShowXpBar(newLevel)
    local level = newLevel or UnitLevel("player")
    if type(MAX_PLAYER_LEVEL) ~= "number" or level < MAX_PLAYER_LEVEL
        or level >= SERVER_MAX_LEVEL or IsXPUserDisabled() then
        return                                -- Blizzard's own result is right
    end
    if not (MainMenuExpBar and ReputationWatchBar and MainMenuBarMaxLevelBar) then
        return
    end
    local wasShown = MainMenuExpBar:IsShown()

    if ReputationWatchBar:IsShown() then
        -- Reputation bar stacked on top of the XP bar.
        ReputationWatchStatusBar:SetHeight(8)
        ReputationWatchBar:ClearAllPoints()
        ReputationWatchBar:SetPoint("BOTTOM", MainMenuBar, "TOP", 0, -3)
        ReputationWatchStatusBarText:SetPoint("CENTER", ReputationWatchBarOverlayFrame, "CENTER", 0, 3)
        for i = 0, 3 do
            _G["ReputationWatchBarTexture" .. i]:Show()
            _G["ReputationXPBarTexture" .. i]:Hide()
        end
    end
    MainMenuExpBar:Show()
    MainMenuExpBar.pauseUpdates = nil
    MainMenuBarMaxLevelBar:Hide()
    if MainMenuExpBar_Update then
        MainMenuExpBar_Update()
    end
    if not wasShown then
        Reposition()
    end
end

if type(hooksecurefunc) == "function" and ReputationWatchBar_Update then
    hooksecurefunc("ReputationWatchBar_Update", ShowXpBar)
    ShowXpBar()                               -- AIO runs addons after login: fix the bars now
end

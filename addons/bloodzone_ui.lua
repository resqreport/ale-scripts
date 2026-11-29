-- =========================================================
-- BLOOD ZONE UI (AIO addon)
--
-- For every player who has the AIO_Client addon:
--
-- 1. A small movable frame:
--
--      [skull]  BLOOD ZONE
--               Duskwood
--               1:23:45 left
--               Your kills: 7
--               x2 experience and honor     [top killer icon]
--
-- 2. A round minimap button (like the mail icon):
--      hover        purple tooltip with zone, time, kills, top killer
--      left-click   show / hide the frame
--      drag         move the button around the minimap edge
--      glows while you are inside the Blood Zone
--
-- The server (bloodzone/bloodzone.lua) sends the state with
-- AIO.Handle(player, "BloodZoneUI", "Update", state) at login,
-- on a new zone, on entering/leaving and on kills. The timer
-- counts down here on the client, so no per-second traffic.
--
-- The addon only RECEIVES data; it sends nothing to the server.
-- Frame position, button position and the show/hide choice
-- are saved per character.
--
-- This file is sent to the client by AIO. On the server it
-- only registers itself (AIO.AddAddon) and returns.
-- =========================================================

local AIO = AIO or require("AIO")

if AIO.AddAddon() then
    return
end

-- ---------------------------------------------------------
-- Everything below runs on the player's game client
-- (WoW 3.3.5a interface API).
-- ---------------------------------------------------------

local PURPLE = { 0.64, 0.21, 0.93 }
local PURPLE_HEX = "|cffa335ee"

-- Saved per character by AIO (restored before this code runs).
ChaosBloodZoneSettings = ChaosBloodZoneSettings or {}
AIO.AddSavedVarChar("ChaosBloodZoneSettings")
local settings = ChaosBloodZoneSettings
if settings.minimapAngle == nil then
    settings.minimapAngle = 200      -- degrees; 0 = right, 90 = top
end
if settings.frameHidden == nil then
    settings.frameHidden = false
end

-- Icons come from the client's own spell data, so the paths
-- always exist: 61127 "Reported Kills" (the zone buff) and
-- 21855 "Challenge Flag" for the top killer.
local function SpellIcon(spellId, fallback)
    local _, _, icon = GetSpellInfo(spellId)
    return icon or fallback
end

local SKULL_ICON = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local ZONE_ICON = SpellIcon(61127, SKULL_ICON)
local TOP_ICON = SpellIcon(21855, "Interface\\Icons\\INV_Misc_QuestionMark")

-- State from the server
local state = nil          -- last Update table
local endTime = 0          -- GetTime() when the zone ends

local function FormatTime(seconds)
    seconds = math.max(0, math.floor(seconds))
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    local s = seconds % 60
    if h > 0 then
        return string.format("%d:%02d:%02d", h, m, s)
    end
    return string.format("%d:%02d", m, s)
end

-- ---------------------------------------------------------
-- The frame
-- ---------------------------------------------------------

local frame = CreateFrame("Frame", "ChaosBloodZoneFrame", UIParent)
frame:SetWidth(230)
frame:SetHeight(92)
frame:SetPoint("TOP", UIParent, "TOP", 0, -140)
frame:SetFrameStrata("MEDIUM")
frame:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
})
frame:SetBackdropColor(0.05, 0, 0.08, 0.85)
frame:SetBackdropBorderColor(PURPLE[1], PURPLE[2], PURPLE[3], 1)

frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
frame:SetClampedToScreen(true)
AIO.SavePosition(frame, true)

local skull = frame:CreateTexture(nil, "ARTWORK")
skull:SetTexture(SKULL_ICON)
skull:SetWidth(24)
skull:SetHeight(24)
skull:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -10)

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", skull, "TOPRIGHT", 6, -2)
title:SetText(PURPLE_HEX .. "BLOOD ZONE|r")

local zoneText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
zoneText:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)

local timerText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
timerText:SetPoint("TOPLEFT", zoneText, "BOTTOMLEFT", 0, -2)

local killsText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
killsText:SetPoint("TOPLEFT", timerText, "BOTTOMLEFT", 0, -2)

local bonusText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
bonusText:SetPoint("TOPLEFT", killsText, "BOTTOMLEFT", 0, -2)

-- The top-killer icon: looks like a buff, with our own tooltip.
local top = CreateFrame("Button", nil, frame)
top:SetWidth(28)
top:SetHeight(28)
top:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 8)

local topIcon = top:CreateTexture(nil, "ARTWORK")
topIcon:SetAllPoints(top)
topIcon:SetTexture(TOP_ICON)

local topCount = top:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
topCount:SetPoint("BOTTOMRIGHT", top, "BOTTOMRIGHT", -1, 1)

top:SetScript("OnEnter", function(self)
    if not state or not state.top then
        return
    end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:AddLine("Top killer", PURPLE[1], PURPLE[2], PURPLE[3])
    GameTooltip:AddLine(state.top .. " - " .. state.topKills .. " kills in " .. state.zone, 1, 1, 1)
    GameTooltip:AddLine("Ending a big streak pays double experience.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
end)
top:SetScript("OnLeave", function()
    GameTooltip:Hide()
end)

-- ---------------------------------------------------------
-- The minimap button
-- ---------------------------------------------------------

local MINIMAP_RADIUS = 80

local button = CreateFrame("Button", "ChaosBloodZoneMinimapButton", Minimap)
button:SetWidth(31)
button:SetHeight(31)
button:SetFrameStrata("MEDIUM")
button:SetFrameLevel(8)
button:RegisterForClicks("LeftButtonUp")
button:RegisterForDrag("LeftButton")
button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

local buttonIcon = button:CreateTexture(nil, "BACKGROUND")
buttonIcon:SetTexture(ZONE_ICON)
buttonIcon:SetWidth(20)
buttonIcon:SetHeight(20)
buttonIcon:SetPoint("TOPLEFT", button, "TOPLEFT", 7, -5)

local buttonBorder = button:CreateTexture(nil, "OVERLAY")
buttonBorder:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
buttonBorder:SetWidth(53)
buttonBorder:SetHeight(53)
buttonBorder:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)

-- Purple glow while the player is inside the Blood Zone: the
-- game's own round minimap-button highlight, tinted purple,
-- pulsing slowly.
local buttonGlow = button:CreateTexture(nil, "ARTWORK")
buttonGlow:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
buttonGlow:SetBlendMode("ADD")
buttonGlow:SetVertexColor(PURPLE[1], PURPLE[2], PURPLE[3], 1)
buttonGlow:SetWidth(36)
buttonGlow:SetHeight(36)
buttonGlow:SetPoint("CENTER", buttonIcon, "CENTER", 0, 0)
buttonGlow:Hide()

local pulse = 0
local function PulseGlow(self, delta)
    pulse = pulse + delta
    buttonGlow:SetAlpha(0.55 + 0.45 * math.sin(pulse * 3))
end

local function PlaceButton()
    local angle = math.rad(settings.minimapAngle)
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER",
        math.cos(angle) * MINIMAP_RADIUS, math.sin(angle) * MINIMAP_RADIUS)
end

-- Dragging moves the button along the minimap edge.
local function DragUpdate()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    cx, cy = cx / scale, cy / scale
    settings.minimapAngle = math.deg(math.atan2(cy - my, cx - mx))
    PlaceButton()
end

button:SetScript("OnDragStart", function(self)
    self.dragging = true
    self:SetScript("OnUpdate", DragUpdate)
end)
button:SetScript("OnDragStop", function(self)
    self.dragging = false
    -- Back to pulsing if the glow is on.
    self:SetScript("OnUpdate", buttonGlow:IsShown() and PulseGlow or nil)
end)

local function ShowButtonTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Blood Zone", PURPLE[1], PURPLE[2], PURPLE[3])

    if state and state.zone then
        GameTooltip:AddLine(state.zone .. (state.inZone and "  (you are here)" or ""), 1, 1, 1)
        GameTooltip:AddLine(FormatTime(endTime - GetTime()) .. " left", 1, 1, 1)
        GameTooltip:AddLine("Your kills: " .. (state.kills or 0), 1, 1, 1)
        if state.top then
            GameTooltip:AddLine("Top killer: " .. state.top .. " (" .. state.topKills .. ")", 1, 1, 1)
        end
        GameTooltip:AddLine(state.bonusText or "", PURPLE[1], PURPLE[2], PURPLE[3])
    else
        GameTooltip:AddLine("No Blood Zone is running.", 0.7, 0.7, 0.7)
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Left-click: show / hide the Blood Zone frame", 0.7, 0.7, 0.7)
    GameTooltip:AddLine("Drag: move this button", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

button:SetScript("OnEnter", ShowButtonTooltip)
button:SetScript("OnLeave", function()
    GameTooltip:Hide()
end)

-- ---------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------

local function Redraw()

    local running = state and state.zone

    if running and state.inZone then
        buttonGlow:Show()
        if not button.dragging then
            button:SetScript("OnUpdate", PulseGlow)
        end
    else
        buttonGlow:Hide()
        if not button.dragging then
            button:SetScript("OnUpdate", nil)
        end
    end

    if not running or settings.frameHidden then
        frame:Hide()
        return
    end

    zoneText:SetText(state.zone .. (state.inZone and "  |cff20ff20(you are here)|r" or ""))
    killsText:SetText("Your kills: " .. (state.kills or 0))
    bonusText:SetText(PURPLE_HEX .. (state.bonusText or "Double experience and honor") .. "|r")

    if state.top then
        topCount:SetText(state.topKills > 1 and state.topKills or "")
        top:Show()
    else
        top:Hide()
    end

    frame:Show()
end

button:SetScript("OnClick", function(self)
    settings.frameHidden = not settings.frameHidden
    Redraw()
    -- Refresh the tooltip if it's open.
    if GameTooltip:IsOwned(self) then
        ShowButtonTooltip(self)
    end
end)

-- The countdown, twice a second, on the client only.
local elapsed = 0
frame:SetScript("OnUpdate", function(self, delta)
    elapsed = elapsed + delta
    if elapsed < 0.5 then
        return
    end
    elapsed = 0
    timerText:SetText(FormatTime(endTime - GetTime()) .. " left")
end)

frame:Hide()
PlaceButton()

-- ---------------------------------------------------------
-- Messages from the server
-- ---------------------------------------------------------

local handlers = AIO.AddHandlers("BloodZoneUI", {})

-- state = { zone, left (seconds), inZone, kills, top, topKills, bonusText }
-- Values come from our own server, but are still checked.
function handlers.Update(player, newState)

    if type(newState) ~= "table" then
        return
    end

    state = newState
    endTime = GetTime() + (tonumber(state.left) or 0)
    state.kills = tonumber(state.kills) or 0
    state.topKills = tonumber(state.topKills) or 0

    Redraw()
end

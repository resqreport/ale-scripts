-- =========================================================
-- MOST WANTED ON THE WORLD MAP (AIO addon, client side)
--
-- One switch ("Show all on map", bottom-right of the Wanted page and
-- on the Most Wanted bar of Call to Arms) puts EVERY wanted head on
-- the world map, at every level:
--   zone map       their exact spot
--   continent map  their spot on the continent
--   world map      on their continent (Kalimdor, Eastern Kingdoms,
--                  Northrend; found as the Blood Zone overlay does),
--                  fanned out when several share a continent
--   cosmic view    on Azeroth or Outland, fanned out too
-- Marker: their class emblem (Icons-Classes + CLASS_ICON_TCOORDS, as
-- the battleground scoreboard) in the gold minimap ring
-- (MiniMap-TrackingBorder, minimap-button geometry), a round red glow
-- (UI-Minimap-ZoomButton-Highlight) and, while live, the minimap
-- ping's expanding ring (UI-Minimap-Ping-Expand). Offline = grey.
-- Click a marker: on a world/continent view zoom to their zone, on a
-- zone map open Most Wanted.
--
-- Live: while the map is open and the switch is on, the client asks
-- every POLL seconds (BountyUI "Track"); the server answers with the
-- whole list on "BountyMap" (its own handler table: AIO keeps one
-- table per name). Map closed or switch off = no traffic. Server
-- rules: only heads with an open bounty, never yourself; TRACK_LIVE
-- in bounty/bounty.lua.
--
-- Own layer above the Blood Zone overlay; its summary panel sits in
-- the top-left corner (the Blood Zone uses top-centre and bottom).
-- The switch is saved per character (ChaosMainSettings.huntOnMap).
--
--   ChaosUI.SetWantedOnMap(on)     ChaosUI.WantedOnMap() -> bool
-- =========================================================

local AIO = AIO or require("AIO")

if AIO.AddAddon() then
    return
end

local UI = ChaosUI

local POLL = 2                      -- seconds between updates while the map is open
local MAX_PINS = 20
local FAN = 34                      -- px between markers fanned out on world/cosmic views
local COSMIC, WORLD = -1, 0
local CLASS_ICONS = "Interface\\WorldStateFrame\\Icons-Classes"
local CLASS_TOKEN = { [1] = "WARRIOR", [2] = "PALADIN", [3] = "HUNTER", [4] = "ROGUE", [5] = "PRIEST",
    [6] = "DEATHKNIGHT", [7] = "SHAMAN", [8] = "MAGE", [9] = "WARLOCK", [11] = "DRUID" }

ChaosMainSettings = ChaosMainSettings or {}
local heads = {}                    -- the last answer: { name, class, level, gold, zone, x, y, continent, cx, cy, live, online, ago }
local received = 0
local layer, panel
local pins = {}
local Deconflict                    -- defined below (used by the layer's OnUpdate)

local function IsOn()
    return ChaosMainSettings.huntOnMap and true or false
end

local function Ago(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    if seconds < 60 then return "just now" end
    if seconds < 3600 then return math.floor(seconds / 60) .. " min ago" end
    if seconds < 86400 then return math.floor(seconds / 3600) .. " h ago" end
    return math.floor(seconds / 86400) .. " days ago"
end

local function SetClassIcon(tex, class)
    local c = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[CLASS_TOKEN[class] or ""]
    if c then
        tex:SetTexture(CLASS_ICONS)
        tex:SetTexCoord(c[1], c[2], c[3], c[4])
    else
        tex:SetTexture("Interface\\Icons\\Ability_Hunter_MarkedForDeath")
        tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    end
end

local function ClassColor(class)
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[CLASS_TOKEN[class] or ""]
    if c then
        return string.format("|cff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
    end
    return "|cffffffff"
end

-- "Live - Elwynn Forest" / "Offline - last seen Duskwood, 3 min ago"
local function StatusText(h)
    local where = h.zone or "somewhere unknown"
    if h.live then
        return "|cff40ff40Live|r - " .. where
    end
    local age = h.ago and Ago(h.ago + (GetTime() - received)) or "a while ago"
    if h.online then
        return "|cffffd100Seen " .. age .. "|r - " .. where
    end
    return "|cff999999Offline|r - last seen " .. where .. ", " .. age
end

local function Request()
    if IsOn() then
        AIO.Handle("BountyUI", "Track")
    end
end

-- The zones with a wanted head in them: the Blood Zone overlay leaves
-- those zone maps alone (no "The Killing Field is in ..." notice).
local function UpdateFocusZones()
    if not IsOn() then
        UI.huntZones = nil
        return
    end
    UI.huntZones = {}
    for _, h in ipairs(heads) do
        if h.zone then UI.huntZones[h.zone] = true end
    end
end

-- ---------------------------------------------------------
-- Markers
-- ---------------------------------------------------------

local function PinTooltip(self)
    local h = self.head
    if not h then return end
    local tip = UI.MapTooltip(self)
    tip:AddLine(ClassColor(h.class) .. h.name .. "|r")
    tip:AddDoubleLine("Level " .. (h.level or "?"), "Wanted: " .. UI.Gold(h.gold or 0), 1, 1, 1, 1, 0.82, 0)
    tip:AddLine(StatusText(h), 1, 1, 1)
    if not h.x then
        tip:AddLine("Only the zone is known, not the exact spot.", 0.7, 0.7, 0.7, true)
    end
    tip:AddLine(" ")
    tip:AddLine(GetCurrentMapZone() > 0 and "Click: open Most Wanted" or "Click: show their zone", 0.7, 0.7, 0.7)
    tip:Show()
end

local function PinClick(self)
    local h = self.head
    if not h then return end
    PlaySound("igMainMenuOptionCheckBoxOn")
    if GetCurrentMapZone() == 0 and h.zone then
        UI.ShowZoneOnMap(h.zone)
    else
        HideUIPanel(WorldMapFrame)
        UI.ShowSection("bounty", 1)
    end
end

local function MakePin()
    local pin = CreateFrame("Button", nil, layer)
    pin:SetWidth(20)
    pin:SetHeight(20)
    pin:SetFrameLevel(layer:GetFrameLevel() + 2)
    -- Round glow and radar ring, both from the minimap (Minimap.xml).
    pin.glow = pin:CreateTexture(nil, "BACKGROUND")
    pin.glow:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    pin.glow:SetBlendMode("ADD")
    pin.glow:SetVertexColor(1, 0.1, 0.05, 1)
    pin.glow:SetWidth(46)
    pin.glow:SetHeight(46)
    pin.glow:SetPoint("CENTER", pin, "CENTER", 0, 0)
    pin.ping = pin:CreateTexture(nil, "BACKGROUND")
    pin.ping:SetTexture("Interface\\Minimap\\UI-Minimap-Ping-Expand")
    pin.ping:SetBlendMode("ADD")
    pin.ping:SetVertexColor(1, 0.15, 0.1, 1)
    pin.ping:SetPoint("CENTER", pin, "CENTER", 0, 0)
    pin.ping:Hide()
    -- A dark disc behind the emblem, as the minimap tracking button
    -- (Minimap.xml: UI-Minimap-Background 25 px, at -4,+2 from its
    -- 20 px icon); full opacity and darkened so the emblem reads on
    -- any map colour. BORDER: above the glow, below the emblem.
    pin.back = pin:CreateTexture(nil, "BORDER")
    pin.back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    pin.back:SetWidth(25)
    pin.back:SetHeight(25)
    pin.back:SetPoint("TOPLEFT", pin, "TOPLEFT", -4, 2)
    pin.back:SetVertexColor(0.15, 0.1, 0.1, 1)
    pin.icon = pin:CreateTexture(nil, "ARTWORK")
    pin.icon:SetAllPoints(pin)
    -- The minimap ring: 53 px with the icon at 7,-5.
    pin.ring = pin:CreateTexture(nil, "OVERLAY")
    pin.ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    pin.ring:SetWidth(53)
    pin.ring:SetHeight(53)
    pin.ring:SetPoint("TOPLEFT", pin, "TOPLEFT", -7, 5)
    pin.name = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pin.name:SetPoint("TOP", pin, "BOTTOM", 0, -9)
    local font, size = pin.name:GetFont()
    if font then pin.name:SetFont(font, size, "OUTLINE") end
    pin:SetScript("OnEnter", PinTooltip)
    pin:SetScript("OnLeave", function() UI.MapTooltipHide() end)
    UI.MapButtonClicks(pin, PinClick)
    pin:Hide()
    return pin
end

local function CreateLayer()
    if layer or not WorldMapButton then
        return layer
    end
    layer = CreateFrame("Frame", "ChaosHuntMapLayer", WorldMapButton)
    layer:SetAllPoints(WorldMapButton)
    layer:SetFrameLevel(WorldMapButton:GetFrameLevel() + 8)     -- above the Blood Zone overlay (+5)
    layer:Hide()
    for i = 1, MAX_PINS do
        pins[i] = MakePin()
    end

    -- Summary panel, top-left corner.
    panel = CreateFrame("Button", nil, layer)
    panel:SetWidth(230)
    panel:SetHeight(44)
    panel:SetPoint("TOPLEFT", layer, "TOPLEFT", 8, -8)
    panel:SetFrameLevel(layer:GetFrameLevel() + 4)
    panel:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    panel:SetBackdropColor(0.05, 0.02, 0.02, 0.9)
    panel:SetBackdropBorderColor(0.8, 0.15, 0.1, 0.9)
    panel.icon = panel:CreateTexture(nil, "ARTWORK")
    panel.icon:SetWidth(28)
    panel.icon:SetHeight(28)
    panel.icon:SetPoint("LEFT", panel, "LEFT", 8, 0)
    panel.icon:SetTexture("Interface\\Icons\\Ability_Hunter_MarkedForDeath")
    panel.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    panel.title:SetPoint("TOPLEFT", panel.icon, "TOPRIGHT", 8, 0)
    panel.title:SetText("Most Wanted")
    panel.sub = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.sub:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", 0, -3)
    panel.close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    panel.close:SetWidth(24)
    panel.close:SetHeight(24)
    panel.close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
    panel.close:SetScript("OnClick", function() UI.SetWantedOnMap(false) end)
    panel.close:SetScript("OnEnter", function(self)
        local tip = UI.MapTooltip(self)
        tip:AddLine("Hide the wanted from the map", 1, 1, 1)
        tip:Show()
    end)
    panel.close:SetScript("OnLeave", function() UI.MapTooltipHide() end)
    panel:SetScript("OnEnter", function(self)
        local tip = UI.MapTooltip(self)
        tip:AddLine("Most Wanted", 1, 0.25, 0.25)
        if #heads == 0 then
            tip:AddLine("Nobody is wanted right now.", 0.7, 0.7, 0.7)
        end
        for _, h in ipairs(heads) do
            tip:AddDoubleLine(ClassColor(h.class) .. h.name .. "|r", StatusText(h), 1, 1, 1, 1, 1, 1)
        end
        tip:AddLine(" ")
        tip:AddLine("Click: open Most Wanted", 0.7, 0.7, 0.7)
        tip:Show()
    end)
    panel:SetScript("OnLeave", function() UI.MapTooltipHide() end)
    UI.MapButtonClicks(panel, function()
        PlaySound("igMainMenuOptionCheckBoxOn")
        HideUIPanel(WorldMapFrame)
        UI.ShowSection("bounty", 1)
    end)

    -- Pulse the live markers; ask for fresh positions every POLL s.
    local pulse, wait = 0, 0
    layer:SetScript("OnUpdate", function(self, delta)
        pulse = pulse + delta
        local wave = 0.5 + 0.5 * math.sin(pulse * 3)
        local phase = (pulse % 1.5) / 1.5           -- radar ring: 24 -> 70 px, fading
        for _, pin in ipairs(pins) do
            if pin:IsShown() and pin.head then
                if pin.head.live then
                    pin.glow:SetAlpha(0.45 + 0.55 * wave)
                    pin.ping:SetWidth(24 + 46 * phase)
                    pin.ping:SetHeight(24 + 46 * phase)
                    pin.ping:SetAlpha(1 - phase)
                    pin.ping:Show()
                else
                    pin.glow:SetAlpha(0.3)
                    pin.ping:Hide()
                end
            end
        end
        if self.recheck then
            self.recheck = false
            Deconflict()
        end
        wait = wait + delta
        if wait >= POLL then
            wait = 0
            Request()
        end
    end)
    return layer
end

-- Keep markers off the Blood Zone's labels (plate on its zone or
-- planet, notice at the top, banner at the bottom) and off our own
-- panel: a marker that would overlap one moves just below it (or just
-- above, at the map's bottom edge). Positions are in px from the map's
-- top-left corner, y growing downwards. Footprint: icon + ring 36 px
-- wide, from 16 px above the centre to the name 30 px below it.
local PIN_HALF_W, PIN_UP, PIN_DOWN, GAP = 18, 16, 30, 4

local function Blockers()
    local list = {}
    local L, T = WorldMapButton:GetLeft(), WorldMapButton:GetTop()
    if not L or not T then
        return list
    end
    local bz = ChaosBloodZoneMapOverlay
    local frames = { panel }
    if bz and bz:IsShown() then
        for _, key in ipairs({ "plate", "notice", "banner" }) do
            if bz[key] then table.insert(frames, bz[key]) end
        end
    end
    for _, f in ipairs(frames) do
        if f:IsShown() and f:GetLeft() then
            table.insert(list, { l = f:GetLeft() - L, r = f:GetRight() - L, t = T - f:GetTop(), b = T - f:GetBottom() })
        end
    end
    return list
end

function Deconflict()
    if not layer or not layer:IsShown() then
        return
    end
    local blockers = Blockers()
    local H = WorldMapButton:GetHeight()
    for _, pin in ipairs(pins) do
        if pin:IsShown() and pin.baseX then
            local x, y = pin.baseX, pin.baseY
            for _ = 1, 3 do                          -- moving may land on another label
                local moved = false
                for _, r in ipairs(blockers) do
                    if x + PIN_HALF_W > r.l and x - PIN_HALF_W < r.r and y + PIN_DOWN > r.t and y - PIN_UP < r.b then
                        y = r.b + PIN_UP + GAP
                        if y + PIN_DOWN > H then
                            y = r.t - PIN_DOWN - GAP
                        end
                        moved = true
                    end
                end
                if not moved then break end
            end
            pin:ClearAllPoints()
            pin:SetPoint("CENTER", WorldMapButton, "TOPLEFT", x, -y)
        end
    end
end

-- Where a head goes on the map being shown: x, y (0..1) for a spot,
-- or a group key + base point for the views where several share one
-- point (world: continent centre; cosmic: Azeroth/Outland button).
local function Placement(h, continent, zone)
    if continent == COSMIC then
        if h.continent then
            local button = (h.continent == 3) and OutlandButton or AzerothButton
            return nil, nil, button, h.continent == 3 and "outland" or "azeroth"
        end
    elseif continent == WORLD then
        if h.continent and h.continent ~= 3 and UI.ScanWorld then      -- Outland is not on this map
            local found = UI.ScanWorld(h.continent)
            if found then
                return found.x, found.y, nil, "c" .. h.continent
            end
        end
    elseif zone == 0 then
        if continent == h.continent and h.cx then
            return h.cx, h.cy
        end
    elseif h.zone and select(zone, GetMapZones(continent)) == h.zone and h.x then
        return h.x, h.y
    end
    return nil
end

local function Draw()
    if not CreateLayer() then
        return
    end
    if not IsOn() or not WorldMapFrame:IsShown() then
        layer:Hide()
        return
    end
    layer:Show()

    local continent, zone = GetCurrentMapContinent(), GetCurrentMapZone()
    local W, H = WorldMapButton:GetWidth(), WorldMapButton:GetHeight()
    -- Group the heads that share one point (world/cosmic), to fan them out.
    local groups, placed = {}, {}
    for i, h in ipairs(heads) do
        if i > MAX_PINS then break end
        local x, y, frame, group = Placement(h, continent, zone)
        if x or frame then
            local p = { head = h, x = x, y = y, frame = frame }
            if group then
                groups[group] = groups[group] or {}
                table.insert(groups[group], p)
            end
            table.insert(placed, p)
        end
    end
    for _, g in pairs(groups) do
        for i, p in ipairs(g) do
            p.dx = (i - (#g + 1) / 2) * FAN       -- a row centred on the point
        end
    end

    local shown, live = 0, 0
    for i, pin in ipairs(pins) do
        local p = placed[i]
        pin:ClearAllPoints()
        if p then
            local h = p.head
            pin.head = h
            SetClassIcon(pin.icon, h.class)
            pin.icon:SetDesaturated((not h.online) and 1 or nil)
            pin.name:SetText(ClassColor(h.class) .. h.name .. "|r")
            -- Everything in px from the map's top-left corner, so the
            -- labels check below works the same at every level.
            if p.frame then
                local fx, fy = p.frame:GetCenter()
                local L, T = WorldMapButton:GetLeft(), WorldMapButton:GetTop()
                if fx and L then
                    pin.baseX, pin.baseY = fx - L + (p.dx or 0), T - fy
                else
                    pin.baseX, pin.baseY = nil, nil
                    pin:SetPoint("CENTER", p.frame, "CENTER", p.dx or 0, 0)
                end
            else
                pin.baseX, pin.baseY = p.x * W + (p.dx or 0), p.y * H
            end
            if pin.baseX then
                pin:SetPoint("CENTER", WorldMapButton, "TOPLEFT", pin.baseX, -pin.baseY)
            end
            pin:Show()
            shown = shown + 1
        else
            pin.head = nil
            pin:Hide()
        end
    end
    for _, h in ipairs(heads) do
        if h.live then live = live + 1 end
    end

    if #heads == 0 then
        panel.sub:SetText("|cff999999Nobody is wanted right now.|r")
    else
        local text = string.format("%d %s on the board, |cff40ff40%d live|r", #heads,
            #heads == 1 and "head" or "heads", live)
        if shown < #heads then
            text = text .. string.format("  |cff999999(%d here)|r", shown)
        end
        panel.sub:SetText(text)
    end
    Deconflict()
    layer.recheck = true          -- again next frame, once the Blood Zone has drawn too
end

-- ---------------------------------------------------------
-- API
-- ---------------------------------------------------------

function UI.WantedOnMap()
    return IsOn()
end

function UI.SetWantedOnMap(on)
    ChaosMainSettings.huntOnMap = on and true or nil
    PlaySound(on and "igMainMenuOptionCheckBoxOn" or "igMainMenuOptionCheckBoxOff")
    if on then
        Request()
    end
    UpdateFocusZones()
    Draw()
    if UI.OnWantedOnMap then
        for _, fn in ipairs(UI.OnWantedOnMap) do fn(on) end
    end
end

-- Buttons elsewhere (Wanted page, Call to Arms bar) register here to
-- refresh their text when the switch changes.
UI.OnWantedOnMap = UI.OnWantedOnMap or {}

-- ---------------------------------------------------------
-- Server answers
-- ---------------------------------------------------------

local handlers = AIO.AddHandlers("BountyMap", {})

function handlers.TrackResult(player, list)
    if type(list) ~= "table" then
        return
    end
    heads = {}
    for _, d in ipairs(list) do
        if type(d) == "table" and type(d.name) == "string" then
            table.insert(heads, {
                name = d.name, class = tonumber(d.class), level = tonumber(d.level), gold = tonumber(d.gold) or 0,
                zone = type(d.zone) == "string" and d.zone or nil,
                x = tonumber(d.x), y = tonumber(d.y),
                continent = tonumber(d.continent), cx = tonumber(d.cx), cy = tonumber(d.cy),
                live = d.live and true or false, online = d.online and true or false, ago = tonumber(d.ago),
            })
        end
    end
    received = GetTime()
    UpdateFocusZones()
    Draw()
end

-- ---------------------------------------------------------
-- Map events
-- ---------------------------------------------------------

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("WORLD_MAP_UPDATE")
watcher:SetScript("OnEvent", function() Draw() end)
if WorldMapFrame then
    WorldMapFrame:HookScript("OnShow", function()
        Request()                                   -- fresh positions as soon as the map opens
        Draw()
    end)
end
UpdateFocusZones()

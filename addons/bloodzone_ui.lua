-- =========================================================
-- THE KILLING FIELD (Blood Zone UI, AIO addon)
--
-- The Blood Zone section of the Book of Grudges
-- (addons/_chaos_ui_main.lua), built from picture cards
-- (ChaosUI.Card) like Call to Arms:
--
--   Battlefield    the zone (its own map as banner, live timer),
--                  your place, your reward if it ended now
--   Body Count     the podium: 1st big, 2nd and 3rd below,
--                  4th/5th and your own place underneath
--   Spoils of War  what 1st/2nd/3rd and everyone else get, as
--                  icons (gold, honor, items with real tooltips);
--                  your current reward has a gold edge
--
-- Plus the world map: on the continent map the zone's own shape
-- is tinted blood red with a label; on the zone map, a faint red
-- wash and the title with the timer.
--
-- The server (bloodzone/bloodzone.lua) sends the state with
-- AIO.Handle(player, "BloodZoneUI", "Update", state). The timer
-- counts down on the client. Nothing is sent to the server.
-- The state is also shared (ChaosUI.SetData("bloodzone", ...))
-- for Call to Arms. The section glows while you are in the zone.
-- Needs addons/_chaos_ui_lib.lua and _chaos_ui_main.lua.
-- =========================================================

local AIO = AIO or require("AIO")

if AIO.AddAddon() then
    return
end

local UI = ChaosUI
local I = UI.ICONS

local PAD = 14
local W = UI.CONTENT_WIDTH - 2 * PAD
local GAP = 10
local HALF = (W - GAP) / 2
local TOP = -34

-- Banner paintings (TalentTab.dbc names).
local ART = {
    field = "DeathKnightBlood",
    place = "DeathKnightUnholy",
    spoils = "DeathKnightFrost",
    first = "DeathKnightBlood",
    second = "DeathKnightFrost",
    third = "DeathKnightUnholy",
    others = "WarriorProtection",
}

local PLACE_TEXT = { [1] = "1st place", [2] = "2nd place", [3] = "3rd place", [0] = "Everyone else" }
local PLACE_ART = { [1] = ART.first, [2] = ART.second, [3] = ART.third, [0] = ART.others }
local PODIUM_ICON = { I.KILL_MANY, I.KILL_MOST, I.RAPID }
local SPOILS_ICON = { [1] = I.COIN_1, [2] = I.COIN_2, [3] = I.COIN_3, [0] = I.LOOT_BAG }

local function Ordinal(n)
    local suffix = (n % 10 == 1 and n % 100 ~= 11) and "st" or (n % 10 == 2 and n % 100 ~= 12) and "nd"
        or (n % 10 == 3 and n % 100 ~= 13) and "rd" or "th"
    return n .. suffix
end

local state = nil          -- last Update table
local endTime = 0          -- GetTime() when the zone ends

local REWARD_NOTE = "Gold and items arrive by mail from your faction's herald. Honor is added at once, "
    .. "or at your next login if you are offline. Hover an item for details."

-- ---------------------------------------------------------
-- Section in the Book of Grudges
-- ---------------------------------------------------------

local Redraw

local function Tooltip()
    GameTooltip:AddLine("The Killing Field", UI.PURPLE[1], UI.PURPLE[2], UI.PURPLE[3])
    if state and state.zone then
        GameTooltip:AddDoubleLine("Zone", state.zone .. (state.inZone and " (you are here)" or ""), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("Time left", UI.FormatTime(endTime - GetTime()), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("Your kills", state.kills, 1, 0.82, 0, 1, 1, 1)
        if state.myPlace then
            GameTooltip:AddDoubleLine("Your place", Ordinal(state.myPlace), 1, 0.82, 0, 1, 1, 1)
        end
        if state.top then
            GameTooltip:AddDoubleLine("Top killer", state.top .. " (" .. state.topKills .. ")", 1, 0.82, 0, 1, 1, 1)
        end
        GameTooltip:AddLine(state.bonusText or "", 0.2, 1, 0.2)
    else
        GameTooltip:AddLine("No Blood Zone is running.", 0.7, 0.7, 0.7)
    end
end

local section = UI.AddSection({
    key = "bloodzone",
    title = "The Killing Field",
    icon = I.BLOODPRESENCE,
    order = 10,
    art = ART.field,
    pages = { "Battlefield", "Body Count", "Spoils of War" },
    pageIcons = { I.MAP, I.SKULL, I.COIN_1 },
    tooltip = Tooltip,
})

local pages = section.pages

-- ---------------------------------------------------------
-- Battlefield
-- ---------------------------------------------------------

local bf = pages[1]
local fieldCard = UI.Card(bf, PAD, TOP, W, 188, 100, true)
local placeCard = UI.Card(bf, PAD, TOP - 188 - GAP, HALF, 200, 64, false)
local rewardCard = UI.Card(bf, PAD + HALF + GAP, TOP - 188 - GAP, HALF, 200, 64, false)

local rewardNowStrip = UI.RewardStrip(rewardCard.body, 5)
rewardNowStrip:SetPoint("TOPLEFT", rewardCard.body, "TOPLEFT", 0, -30)
rewardCard.descLines = 2          -- the reward icons start 30 px into the body

-- ---------------------------------------------------------
-- Body Count
-- ---------------------------------------------------------

local bc = pages[2]
local podium = {
    UI.Card(bc, PAD, TOP, W, 150, 84, true),
    UI.Card(bc, PAD, TOP - 150 - GAP, HALF, 150, 64, false),
    UI.Card(bc, PAD + HALF + GAP, TOP - 150 - GAP, HALF, 150, 64, false),
}

local restText = bc:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
restText:SetPoint("TOPLEFT", bc, "TOPLEFT", PAD + 6, TOP - 2 * 150 - 2 * GAP - 4)
restText:SetWidth(W - 12)
restText:SetJustifyH("LEFT")
restText:SetJustifyV("TOP")

-- ---------------------------------------------------------
-- Spoils of War: a loot table, one row per place, on achievement
-- parchment; rewards as quest-reward slots (ChaosUI.RewardButton),
-- up to four per row in two columns. Your row has a gold edge.
-- ---------------------------------------------------------

local sw = pages[3]
local SPOIL_ROW_H, SPOIL_GAP = 86, 8
local REWARD_W = 120               -- compact slots (113 px) + gap
local REWARDS_X = W - 2 * REWARD_W - 8
local spoilRows = {}
for i = 1, 4 do
    local row = CreateFrame("Frame", nil, sw)
    row:SetPoint("TOPLEFT", sw, "TOPLEFT", PAD, TOP - (i - 1) * (SPOIL_ROW_H + SPOIL_GAP))
    row:SetWidth(W)
    row:SetHeight(SPOIL_ROW_H)
    row:SetBackdrop({
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })

    -- The achievement row background, cropped like Blizzard does it
    -- (bottom part of the 256 px texture for the row's height).
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\AchievementFrame\\UI-Achievement-Parchment-Horizontal")
    bg:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -4)
    bg:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -4, 4)
    bg:SetTexCoord(0, 1, 1 - (SPOIL_ROW_H - 8) / 256, 1)
    bg:SetVertexColor(0.5, 0.45, 0.4)

    row.icon = UI.Icon(row, 46, nil)
    row.icon:SetPoint("LEFT", row, "LEFT", 10, 0)

    row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -2)
    row.title:SetJustifyH("LEFT")

    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.sub:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -4)
    row.sub:SetWidth(REWARDS_X - 70 - 8)
    row.sub:SetJustifyH("LEFT")
    row.sub:SetJustifyV("TOP")

    row.tag = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.tag:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 0)
    row.tag:SetTextColor(0.2, 1, 0.2)

    row.rewards = {}
    for r = 1, 4 do
        local b = UI.RewardButton(row, true)
        local col, line = (r - 1) % 2, math.floor((r - 1) / 2)
        b:SetPoint("TOPLEFT", row, "TOPLEFT", REWARDS_X + col * REWARD_W, -9 - line * 36)
        row.rewards[r] = b
    end
    spoilRows[i] = row
end

local spoilNote = sw:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
spoilNote:SetPoint("TOPLEFT", sw, "TOPLEFT", PAD + 4, TOP - 4 * (SPOIL_ROW_H + SPOIL_GAP) + 2)
spoilNote:SetWidth(W - 8)
spoilNote:SetJustifyH("LEFT")
spoilNote:SetTextColor(0.8, 0.8, 0.8)
spoilNote:SetText(REWARD_NOTE)

-- ---------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------

local function RewardByPlace(place)
    for _, r in ipairs(state.rewards or {}) do
        if tonumber(r.place) == place then
            return r
        end
    end
    return nil
end

local function LongTime(seconds)
    local m = math.ceil(math.max(0, seconds) / 60)
    if m >= 60 then
        return string.format("%dh %02dm", math.floor(m / 60), m % 60)
    end
    return m .. " min"
end

local function Capital(text)
    return (tostring(text or ""):gsub("^%l", string.upper))
end

-- ---------------------------------------------------------
-- Portal (server: bloodzone/bloodzone_portal.lua)
-- The button asks the server; the server checks everything,
-- runs the 5 second channel and opens the rift. The cast bar
-- below is a copy of Blizzard's (CastingBarFrame.xml: 195 x 13
-- bar, UI-CastingBar-Border 256 x 64, spark, flash), in red.
-- ---------------------------------------------------------

local portal = nil          -- { cost, cooldown, cooldownTotal, channel, lifetime, open }
local portalReadyAt = 0     -- GetTime() when the cooldown ends

local function PortalCooldown()
    return math.max(0, portalReadyAt - GetTime())
end

-- Without the portal state (cost, cooldown, rift) the buttons can't
-- show the price; ask the server for it, at most every 5 s.
local lastPortalAsk = 0
local function AskPortalState()
    if GetTime() - lastPortalAsk >= 5 then
        lastPortalAsk = GetTime()
        AIO.Handle("BloodZonePortal", "Refresh")
    end
end

local function PortalButtonText()
    if not portal then
        AskPortalState()
        return "Open a portal"
    end
    if portal.open then
        return "Rift is open"
    end
    local left = PortalCooldown()
    if left > 0 then
        return string.format("Portal in %d:%02d", math.floor(left / 60), math.floor(left % 60))
    end
    if GetMoney() < portal.cost * 10000 then
        return "Need " .. UI.Gold(portal.cost) .. " for a portal"
    end
    return "Open a portal   " .. UI.Gold(portal.cost)
end

function UI.RequestPortal()
    AIO.Handle("BloodZonePortal", "Open")
end

UI.PortalButtonText = PortalButtonText

local castBar = CreateFrame("StatusBar", "ChaosPortalCastBar", UIParent)
castBar:SetWidth(195)
castBar:SetHeight(13)
castBar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 170)
castBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
castBar:SetStatusBarColor(0.8, 0.1, 0.1)
castBar:SetFrameStrata("HIGH")
do
    local bg = castBar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(castBar)
    bg:SetTexture(0, 0, 0, 0.5)
    local border = castBar:CreateTexture(nil, "ARTWORK")
    border:SetTexture("Interface\\CastingBar\\UI-CastingBar-Border")
    border:SetWidth(256)
    border:SetHeight(64)
    border:SetPoint("TOP", castBar, "TOP", 0, 28)
    castBar.text = castBar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    castBar.text:SetWidth(185)
    castBar.text:SetHeight(16)
    castBar.text:SetPoint("TOP", castBar, "TOP", 0, 5)
    castBar.spark = castBar:CreateTexture(nil, "OVERLAY")
    castBar.spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
    castBar.spark:SetBlendMode("ADD")
    castBar.spark:SetWidth(32)
    castBar.spark:SetHeight(32)
    castBar.flash = castBar:CreateTexture(nil, "OVERLAY")
    castBar.flash:SetTexture("Interface\\CastingBar\\UI-CastingBar-Flash")
    castBar.flash:SetBlendMode("ADD")
    castBar.flash:SetWidth(256)
    castBar.flash:SetHeight(64)
    castBar.flash:SetPoint("TOP", castBar, "TOP", 0, 28)
    castBar.flash:Hide()
end
castBar:Hide()

castBar:SetScript("OnUpdate", function(self, delta)
    if self.casting then
        local now = GetTime()
        local value = math.min(self.endTime, now)
        self:SetValue(value)
        local f = (value - self.startTime) / math.max(0.01, self.endTime - self.startTime)
        self.spark:SetPoint("CENTER", self, "LEFT", f * self:GetWidth(), 2)
    elseif self.fading then
        local a = self:GetAlpha() - delta * 2
        if a <= 0 then
            self.fading = false
            self:Hide()
            self:SetAlpha(1)
        else
            self:SetAlpha(a)
        end
    end
end)

local function CastStart(seconds, text)
    local now = GetTime()
    castBar.startTime, castBar.endTime = now, now + seconds
    castBar:SetMinMaxValues(now, now + seconds)
    castBar:SetValue(now)
    castBar:SetStatusBarColor(0.8, 0.1, 0.1)
    castBar.text:SetText(text or "Opening a rift")
    castBar.spark:Show()
    castBar.flash:Hide()
    castBar.casting, castBar.fading = true, false
    castBar:SetAlpha(1)
    castBar:Show()
end

local function CastStop(reason)
    if not castBar:IsShown() then
        return
    end
    castBar.casting = false
    castBar.spark:Hide()
    if reason == "done" then
        castBar:SetValue(castBar.endTime or 0)
        castBar.flash:Show()
    elseif reason and reason ~= "" then
        castBar:SetValue(castBar.endTime or 0)
        castBar:SetStatusBarColor(1, 0, 0)
        castBar.text:SetText(reason)
    end
    castBar.fading = true
end

local function DrawBattlefield()
    local left = endTime - GetTime()
    fieldCard:Set({
        mapArt = state.mapArt,
        painting = ART.field,
        icon = state.icon or I.BLOODPRESENCE,
        kicker = "THE KILLING FIELD",
        chip = UI.FormatTime(left),
        title = state.zone .. (state.inZone and "  |cff33ff33(you are here)|r" or ""),
        desc = Capital(state.bonusText) .. " for the next " .. LongTime(left) .. ". When the time runs out, "
            .. "the spoils are sent and the field moves to a new zone, picked at random.",
        buttons = not state.inZone and {
            { "Show on map", function() UI.ShowZoneOnMap(state.zone) end },
            { PortalButtonText(), function() UI.RequestPortal() end },
        } or nil,
        tooltip = "Counted player kills inside this zone give " .. (state.bonusText or "bonus XP and honor") .. ".",
    })

    if state.myPlace then
        local leader = state.standings and state.standings[1]
        placeCard:Set({
            painting = ART.place,
            icon = I.KILL_MOST,
            kicker = "BODY COUNT",
            chip = Ordinal(state.myPlace),
            chipColor = state.myPlace <= 3 and { 1, 0.82, 0 } or nil,
            title = "You are " .. Ordinal(state.myPlace),
            desc = state.kills .. " kills here."
                .. ((leader and not leader.you) and (" The leader has " .. leader.kills .. ".") or " Nobody is ahead of you.")
                .. (state.inZone and "" or " You are not there: others can overtake you."),
            gold = state.myPlace <= 3,
            buttons = { { "Body Count", function() UI.ShowSection("bloodzone", 2) end } },
            tooltip = "Ties go to whoever got there first.",
        })
    else
        placeCard:Set({
            painting = ART.place,
            icon = I.KILL_MOST,
            kicker = "BODY COUNT",
            chip = "-",
            title = "Not ranked yet",
            desc = state.inZone and "Get a kill here to enter the body count."
                or ("Go to " .. state.zone .. " and get a kill to enter the body count."),
            dim = true,
            buttons = { { "Body Count", function() UI.ShowSection("bloodzone", 2) end } },
        })
    end

    local mine = state.myReward and RewardByPlace(tonumber(state.myReward))
    if mine then
        rewardCard:Set({
            painting = ART.spoils,
            icon = I.LOOT_BAG,
            kicker = "SPOILS OF WAR",
            title = "If it ended now",
            desc = "You would get the " .. PLACE_TEXT[tonumber(mine.place)]:lower() .. " reward:",
            gold = true,
            buttons = { { "Spoils of War", function() UI.ShowSection("bloodzone", 3) end } },
            tooltip = REWARD_NOTE,
        })
        rewardNowStrip:Set(mine)
        rewardNowStrip:Show()
    else
        local part = RewardByPlace(0)
        local need = part and tonumber(part.minKills) or 0
        rewardCard:Set({
            painting = ART.spoils,
            icon = I.LOOT_BAG,
            kicker = "SPOILS OF WAR",
            title = "No reward yet",
            desc = need > 0 and ("Finish in the top 3, or get at least " .. need .. " kills here.")
                or "Finish in the top 3.",
            dim = true,
            buttons = { { "Spoils of War", function() UI.ShowSection("bloodzone", 3) end } },
            tooltip = REWARD_NOTE,
        })
        rewardNowStrip:Hide()
    end
end

local function DrawBodyCount()
    local list = state.standings or {}
    for i = 1, 3 do
        local s, card = list[i], podium[i]
        if s then
            local reward = RewardByPlace(i)
            card:Set({
                painting = PLACE_ART[i],
                icon = PODIUM_ICON[i],
                kicker = string.upper(PLACE_TEXT[i]),
                chip = s.kills .. " kills",
                chipColor = i == 1 and { 1, 0.82, 0 } or nil,
                title = s.name .. (s.you and "  |cff33ff33(you)|r" or ""),
                desc = i == 1 and "Leads the field. Everyone else is hunting them."
                    or (s.kills .. " kills, " .. (list[1].kills - s.kills) .. " behind the leader."),
                gold = s.you,
                tooltip = reward and ("Wins: " .. UI.FormatNumber(reward.gold or 0) .. " gold, "
                    .. UI.FormatNumber(reward.honor or 0) .. " honor" .. ((#(reward.items or {}) > 0) and ", items" or "")) or nil,
            })
        elseif i == 1 then
            card:Set({
                painting = PLACE_ART[1],
                icon = PODIUM_ICON[1],
                kicker = "1ST PLACE",
                title = "Nobody has drawn blood yet",
                desc = "The first kill in " .. state.zone .. " takes the lead. Be the first.",
                dim = true,
            })
        else
            card:Set({
                painting = PLACE_ART[i],
                icon = PODIUM_ICON[i],
                kicker = string.upper(PLACE_TEXT[i]),
                title = "Still free",
                desc = "One kill could put you here.",
                dim = true,
            })
        end
    end

    local lines = {}
    for i = 4, #list do
        table.insert(lines, Ordinal(i) .. "  " .. list[i].name .. (list[i].you and " |cff33ff33(you)|r" or "")
            .. "  -  " .. list[i].kills .. " kills")
    end
    if state.myPlace and state.myPlace > #list then
        table.insert(lines, "|cff33ff33You: " .. Ordinal(state.myPlace) .. " with " .. state.kills .. " kills|r")
    end
    restText:SetText(table.concat(lines, "\n"))
end

local SPOIL_CONDITION = {
    [1] = "Most kills when the time runs out",
    [2] = "Second most kills",
    [3] = "Third most kills",
}

local function DrawSpoils()
    local order = { 1, 2, 3, 0 }
    local myPlace = tonumber(state.myReward)
    for i, place in ipairs(order) do
        local row, r = spoilRows[i], RewardByPlace(place)
        if r then
            local need = tonumber(r.minKills) or 1
            row.icon.icon:SetTexture(SPOILS_ICON[place])
            row.title:SetText(PLACE_TEXT[place])
            row.sub:SetText(place == 0 and ("Everyone else with at least " .. need .. " kills here")
                or SPOIL_CONDITION[place])
            local mine = myPlace == place
            row.tag:SetText(mine and "Your spoils if it ended now" or "")
            if mine then
                row:SetBackdropBorderColor(1, 0.85, 0.2, 1)
            else
                row:SetBackdropBorderColor(0.6, 0.5, 0.35, 0.9)
            end

            local n = 0
            local function Next()
                n = n + 1
                return row.rewards[n]
            end
            if (tonumber(r.gold) or 0) > 0 then
                local b = Next(); if b then b:SetGold(tonumber(r.gold)) end
            end
            if (tonumber(r.honor) or 0) > 0 then
                local b = Next(); if b then b:SetHonor(tonumber(r.honor)) end
            end
            for _, item in ipairs(r.items or {}) do
                local entry = tonumber(item.entry)
                if entry then
                    local b = Next(); if b then b:SetItem(entry, tonumber(item.count) or 1) end
                end
            end
            for k = n + 1, #row.rewards do
                row.rewards[k]:Hide()
            end
            row:Show()
        else
            row:Hide()
        end
    end
end

function Redraw()

    local running = state and state.zone
    section:SetGlow(running and state.inZone)

    if not running then
        section:SetUnavailable("No Blood Zone is running right now.\nThe next one starts soon.")
        return
    end
    section:SetUnavailable(nil)

    DrawBattlefield()
    DrawBodyCount()
    DrawSpoils()
end

-- The countdown, twice a second, on the client only (runs only
-- while the Battlefield page is visible).
local elapsed = 0
bf:SetScript("OnUpdate", function(self, delta)
    elapsed = elapsed + delta
    if elapsed < 0.5 or not state or not state.zone then
        return
    end
    elapsed = 0
    fieldCard.chip:SetText(UI.FormatTime(endTime - GetTime()))
    if not state.inZone and fieldCard.buttons[2]:IsShown() then
        fieldCard.buttons[2]:SetText(PortalButtonText())
    end
end)

-- ---------------------------------------------------------
-- World map: where is the Killing Field, at every map level
--
--   Cosmic       the planet (Azeroth or Outland) glows: its own
--                cosmic highlight (Cosmic-Azeroth-Highlight, the
--                size/offset from Blizzard's WorldMapFrame.xml)
--   World        the continent glows
--   Continent    the zone glows (if it is on this continent),
--                otherwise a notice at the top: "... is in X"
--   Zone         the Blood Zone: a faint red wash + title at the
--                bottom; any other zone: the notice at the top
--
-- Glows use the map's own hover-highlight textures in ADD mode
-- (their black is only transparent in ADD), warm red, pulsing.
-- On the world map the continent is found by scanning the map
-- once with UpdateMapHighlight (the client's own hover lookup,
-- as in WorldMapButton_OnUpdate); on a continent, from
-- bloodzone_zones.map_x / map_y (WorldMapArea.dbc).
-- Every label shows the timer; hover for details; clicking
-- zooms one level towards the zone (on the zone's own map it
-- opens The Killing Field).
-- ---------------------------------------------------------

-- GetCurrentMapContinent(): -1 cosmic, 0 world, 1 Kalimdor,
-- 2 Eastern Kingdoms, 3 Outland, 4 Northrend (WorldMapFrame.lua).
local COSMIC, WORLD = -1, 0
local CONTINENT_OF_MAP = { [1] = 1, [0] = 2, [530] = 3, [571] = 4 }
local CONTINENT_FILE = { "Kalimdor", "Azeroth", "Expansion01", "Northrend" }   -- WorldMapArea.dbc
local BLOOD = { 0.85, 0.05, 0.05 }

-- Copies of the outline: centre, then 2 px and 4 px around it.
local GLOW_OFFSETS = {
    { 0, 0 },
    { 2, 0 }, { -2, 0 }, { 0, 2 }, { 0, -2 },
    { 3, 3 }, { -3, -3 }, { 3, -3 }, { -3, 3 },
}

local overlay = nil
local UpdateMarker

local function TargetContinent()
    return state and CONTINENT_OF_MAP[state.mapId]
end

local function ContinentName(index)
    local names = { GetMapContinents() }
    return names[index] or CONTINENT_FILE[index] or "?"
end

local function MapTooltip(owner, clickText)
    local tip = UI.MapTooltip(owner)         -- keeps Blizzard's quest-blob code off it
    tip:AddLine("The Killing Field", 1, 0.25, 0.25)
    if state and state.zone then
        tip:AddDoubleLine("Zone", state.zone, 1, 0.82, 0, 1, 1, 1)
        local c = TargetContinent()
        if c then
            tip:AddDoubleLine("Continent", ContinentName(c), 1, 0.82, 0, 1, 1, 1)
        end
        tip:AddDoubleLine("Time left", UI.FormatTime(endTime - GetTime()), 1, 0.82, 0, 1, 1, 1)
        tip:AddLine(Capital(state.bonusText), 0.2, 1, 0.2)
        if state.myPlace then
            tip:AddDoubleLine("Your place", Ordinal(state.myPlace) .. " (" .. state.kills .. " kills)", 1, 0.82, 0, 1, 1, 1)
        end
    end
    if clickText then
        tip:AddLine(" ")
        tip:AddLine(clickText, 0.7, 0.7, 0.7)
    end
    tip:Show()
end

local function Outlined(fs)
    local font, size = fs:GetFont()
    if font then
        fs:SetFont(font, size, "THICKOUTLINE")
    end
end

-- A clickable text block: red title + white timer.
local function Label(parent, titleFont, timeFont)
    local b = CreateFrame("Button", nil, parent)
    b.title = b:CreateFontString(nil, "OVERLAY", titleFont)
    b.title:SetPoint("TOP", b, "TOP", 0, 0)
    b.title:SetTextColor(1, 0.2, 0.2)
    b.time = b:CreateFontString(nil, "OVERLAY", timeFont)
    b.time:SetPoint("TOP", b.title, "BOTTOM", 0, -2)
    Outlined(b.title)
    Outlined(b.time)
    b:SetScript("OnEnter", function(self) MapTooltip(self, self.clickText) end)
    b:SetScript("OnLeave", function() UI.MapTooltipHide() end)
    UI.MapButtonClicks(b, function(self)
        if self.action then
            PlaySound("igMainMenuOptionCheckBoxOn")
            self.action()
        end
    end)
    function b:Setup(titleText, clickText, action)
        self.title:SetText(titleText)
        self.clickText, self.action = clickText, action
        self:SetWidth(math.max(self.title:GetStringWidth(), 120) + 20)
        self:SetHeight(46)
    end
    b:Hide()
    return b
end

local function CreateOverlay()
    if overlay or not WorldMapButton or not WorldMapDetailFrame then
        return overlay
    end
    overlay = CreateFrame("Frame", "ChaosBloodZoneMapOverlay", WorldMapButton)
    overlay:SetAllPoints(WorldMapButton)
    overlay:SetFrameLevel(WorldMapButton:GetFrameLevel() + 5)

    -- Glow: the outline drawn several times, shifted a little in
    -- every direction, so the line gets thicker (the outlines are
    -- thin); ADD, red.
    overlay.glows = {}
    for i, off in ipairs(GLOW_OFFSETS) do
        local g = overlay:CreateTexture(nil, "ARTWORK")
        g:SetBlendMode("ADD")
        g:SetVertexColor(1, 0.2, 0.15, 1)
        g.dx, g.dy = off[1], off[2]
        g:Hide()
        overlay.glows[i] = g
    end

    overlay.plate = Label(overlay, "GameFontNormal", "GameFontHighlightLarge")     -- on the glowing area
    overlay.notice = Label(overlay, "GameFontNormalLarge", "GameFontHighlight")    -- top: "... is in X"
    overlay.notice:SetPoint("TOP", overlay, "TOP", 0, -70)
    overlay.banner = Label(overlay, "GameFontNormalHuge", "GameFontHighlightLarge") -- zone map title
    overlay.banner:SetPoint("BOTTOM", overlay, "BOTTOM", 0, 36)

    -- Zone map: a faint red wash over the whole map.
    overlay.wash = overlay:CreateTexture(nil, "BACKGROUND")
    overlay.wash:SetTexture(BLOOD[1], BLOOD[2], BLOOD[3], 1)
    overlay.wash:SetAllPoints(overlay)
    overlay.wash:Hide()

    local pulse, tick = 0, 1
    overlay:SetScript("OnUpdate", function(self, delta)
        pulse = pulse + delta
        local wave = 0.5 + 0.5 * math.sin(pulse * 2.5)
        for _, g in ipairs(self.glows) do
            g:SetAlpha(0.25 + 0.5 * wave)
        end
        self.wash:SetAlpha(0.06 + 0.08 * wave)
        tick = tick + delta
        if tick >= 0.5 and state and state.zone then
            tick = 0
            local left = UI.FormatTime(endTime - GetTime())
            self.plate.time:SetText(left)
            self.notice.time:SetText(left)
            self.banner.time:SetText(left)
        end
    end)

    -- Redraw when the map changes (zoom in/out, other continent)
    -- or changes size.
    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("WORLD_MAP_UPDATE")
    watcher:SetScript("OnEvent", function() UpdateMarker() end)
    WorldMapFrame:HookScript("OnShow", function() UpdateMarker() end)
    WorldMapButton:HookScript("OnSizeChanged", function() UpdateMarker() end)

    overlay:Hide()
    return overlay
end

local function HideAll()
    for _, g in ipairs(overlay.glows) do g:Hide() end
    overlay.plate:Hide()
    overlay.notice:Hide()
    overlay.banner:Hide()
    overlay.wash:Hide()
end

-- Draw a highlight (UpdateMapHighlight results) as the glow.
local function GlowHighlight(fileName, texX, texY, w, h, x, y)
    local width, height = WorldMapButton:GetWidth(), WorldMapButton:GetHeight()
    for _, g in ipairs(overlay.glows) do
        g:SetTexture("Interface\\WorldMap\\" .. fileName .. "\\" .. fileName .. "Highlight")
        g:SetTexCoord(0, texX, 0, texY)
        g:SetWidth(w * width)
        g:SetHeight(h * height)
        g:ClearAllPoints()
        g:SetPoint("TOPLEFT", WorldMapDetailFrame, "TOPLEFT", x * width + g.dx, -y * height + g.dy)
        g:Show()
    end
end

local function PlaceAt(frame, nx, ny)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", WorldMapButton, "TOPLEFT",
        nx * WorldMapButton:GetWidth(), -ny * WorldMapButton:GetHeight())
end

-- Continent map: the zone's highlight. Our point is the centre
-- of the zone's map bounds, which can fall just outside the
-- zone's shape, so nearby points are tried too; the map file
-- name (= map_art) must match.
local PROBES = {
    { 0, 0 }, { 0.01, 0 }, { -0.01, 0 }, { 0, 0.01 }, { 0, -0.01 },
    { 0.02, 0.02 }, { -0.02, -0.02 }, { 0.02, -0.02 }, { -0.02, 0.02 },
    { 0.04, 0 }, { -0.04, 0 }, { 0, 0.04 }, { 0, -0.04 },
}

local function FindZoneHighlight()
    for _, d in ipairs(PROBES) do
        local _, fileName, texX, texY, w, h, x, y = UpdateMapHighlight(state.mapX + d[1], state.mapY + d[2])
        if fileName and fileName == state.mapArt and w and w > 0 and h and h > 0 then
            return fileName, texX, texY, w, h, x, y
        end
    end
end

-- World map: scan it once per continent for where that continent
-- is (centre of the matching points) and its highlight.
local worldScan = {}
-- Grid of the scan: 24 x 24 points (was 49 x 49 = 2,401 lookups in one
-- frame, a visible stutter). A continent is hundreds of px wide on the
-- map, so a 4% grid still finds it and its centre.
local SCAN_STEPS = 25

local function ScanWorld(target)
    if worldScan[target] ~= nil then
        return worldScan[target]
    end
    local wantName, wantFile = ContinentName(target), CONTINENT_FILE[target]
    local sx, sy, n, hl = 0, 0, 0, nil
    for gx = 1, SCAN_STEPS - 1 do
        for gy = 1, SCAN_STEPS - 1 do
            local px, py = gx / SCAN_STEPS, gy / SCAN_STEPS
            local name, fileName, texX, texY, w, h, x, y = UpdateMapHighlight(px, py)
            if (name and name == wantName) or (fileName and fileName == wantFile) then
                sx, sy, n = sx + px, sy + py, n + 1
                if not hl and fileName and w and w > 0 and h and h > 0 then
                    hl = { fileName, texX, texY, w, h, x, y }
                end
            end
        end
    end
    worldScan[target] = n > 0 and { x = sx / n, y = sy / n, hl = hl } or false
    return worldScan[target]
end

-- Cosmic map: the planet's own highlight, as in WorldMapFrame.xml
-- (AzerothButton 366 px: highlight 898 x 647 at CENTER -224, 104;
-- OutlandButton 320 px: highlight 856 x 605 at CENTER 176, -87).
local COSMIC_GLOW = {
    azeroth = { "Interface\\WorldMap\\Cosmic\\Cosmic-Azeroth-Highlight", 898, 647, -224, 104 },
    outland = { "Interface\\WorldMap\\Cosmic\\Cosmic-Outland-Highlight", 856, 605, 176, -87 },
}

-- Shared with addons/bounty_map.lua (tracking markers on the world
-- map): where continent `index` is, while the world map is shown.
UI.ScanWorld = function(index) return ScanWorld(index) end

local function ShowCosmic(target)
    local outland = target == 3
    local button = outland and OutlandButton or AzerothButton
    if not button then
        return false
    end
    local g = COSMIC_GLOW[outland and "outland" or "azeroth"]
    for _, t in ipairs(overlay.glows) do
        t:SetTexture(g[1])
        t:SetTexCoord(0, 1, 0, 1)
        t:SetWidth(g[2])
        t:SetHeight(g[3])
        t:ClearAllPoints()
        t:SetPoint("CENTER", button, "CENTER", g[4] + t.dx, g[5] + t.dy)
        t:Show()
    end
    overlay.plate:Setup("The Killing Field", "Click: zoom in", function()
        SetMapZoom(outland and 3 or 0)
    end)
    overlay.plate:ClearAllPoints()
    overlay.plate:SetPoint("CENTER", button, "CENTER", 0, 0)
    overlay.plate:Show()
    return true
end

local function ShowNotice(text, clickText, action)
    overlay.notice:Setup(text, clickText, action)
    overlay.notice:Show()
end

function UpdateMarker()
    if not CreateOverlay() then
        return
    end
    if not (state and state.zone and WorldMapFrame:IsShown()) then
        overlay:Hide()
        return
    end

    HideAll()
    local continent, zone = GetCurrentMapContinent(), GetCurrentMapZone()
    local target = TargetContinent()
    local left = UI.FormatTime(endTime - GetTime())
    for _, l in ipairs({ overlay.plate, overlay.notice, overlay.banner }) do
        l.time:SetText(left)
    end

    if not target then
        overlay:Hide()
        return
    end

    if continent == COSMIC then
        ShowCosmic(target)

    elseif continent == WORLD then
        local found = ScanWorld(target)
        if found then
            if found.hl then
                GlowHighlight(unpack(found.hl))
            end
            overlay.plate:Setup("The Killing Field", "Click: show " .. ContinentName(target), function()
                SetMapZoom(target)
            end)
            PlaceAt(overlay.plate, found.x, found.y)
            overlay.plate:Show()
        else
            ShowNotice("The Killing Field is in " .. ContinentName(target), "Click: show " .. ContinentName(target),
                function() SetMapZoom(target) end)
        end

    elseif zone == 0 and continent == target then
        -- The right continent: the zone glows.
        local fileName, texX, texY, w, h, x, y = FindZoneHighlight()
        if fileName then
            GlowHighlight(fileName, texX, texY, w, h, x, y)
        elseif not overlay.warned then
            overlay.warned = true
            DEFAULT_CHAT_FRAME:AddMessage("|cffff4040[Book of Grudges]|r map outline not found for "
                .. tostring(state.zone) .. " (" .. tostring(state.mapArt) .. ")")
        end
        overlay.plate:Setup("The Killing Field", "Click: show " .. state.zone, function()
            UI.ShowZoneOnMap(state.zone)
        end)
        PlaceAt(overlay.plate, state.mapX, state.mapY)
        overlay.plate:Show()

    elseif zone == 0 then
        -- Another continent.
        ShowNotice("The Killing Field is in " .. ContinentName(target), "Click: show " .. ContinentName(target),
            function() SetMapZoom(target) end)

    elseif UI.huntZones and zone > 0 and UI.huntZones[select(zone, GetMapZones(continent)) or ""]
        and not (state.mapArt and GetMapInfo() == state.mapArt) then
        -- A zone with wanted heads on it (addons/bounty_map.lua draws
        -- their markers): no Blood Zone notice here, so the map never
        -- reads as "the Blood Zone is here".

    elseif state.mapArt and GetMapInfo() == state.mapArt then
        -- The Blood Zone's own map.
        overlay.wash:Show()
        overlay.banner:Setup("The Killing Field", "Click: open The Killing Field", function()
            HideUIPanel(WorldMapFrame)
            UI.ShowSection("bloodzone", 1)
        end)
        overlay.banner:Show()

    else
        -- Any other zone map.
        ShowNotice("The Killing Field: " .. state.zone, "Click: show " .. state.zone,
            function() UI.ShowZoneOnMap(state.zone) end)
    end

    overlay:Show()
end

-- ---------------------------------------------------------
-- Messages from the server
-- ---------------------------------------------------------

local portalHandlers = AIO.AddHandlers("BloodZonePortal", {})

function portalHandlers.State(player, newState)
    if type(newState) ~= "table" then
        return
    end
    portal = {
        cost = tonumber(newState.cost) or 0,
        cooldown = tonumber(newState.cooldown) or 0,
        cooldownTotal = tonumber(newState.cooldownTotal) or 0,
        channel = tonumber(newState.channel) or 5,
        lifetime = tonumber(newState.lifetime) or 60,
        open = newState.open and true or false,
    }
    portalReadyAt = GetTime() + portal.cooldown
    if state and state.zone then
        DrawBattlefield()
    end
    UI.SetData("portal", portal)
end

function portalHandlers.CastStart(player, seconds, text)
    CastStart(tonumber(seconds) or 5, type(text) == "string" and text or nil)
end

-- A refusal, shown like the game's own errors ("Not enough money").
function portalHandlers.Refused(player, reason)
    if type(reason) == "string" and reason ~= "" then
        UIErrorsFrame:AddMessage(reason, 1.0, 0.1, 0.1, 1.0)
        PlaySound("igQuestCancel")       -- used by QuestFrame.lua
    end
    CastStop("")
end

function portalHandlers.CastStop(player, reason)
    CastStop(type(reason) == "string" and reason or "")
end

local handlers = AIO.AddHandlers("BloodZoneUI", {})

-- state = { zone, mapArt, left, duration, inZone, kills, top,
--           topKills, bonusText,
--           standings = { { name, kills, you } }, myPlace, myReward,
--           rewards = { { place, minKills, gold, honor, items } } }
function handlers.Update(player, newState)

    if type(newState) ~= "table" then
        return
    end

    state = newState
    endTime = GetTime() + (tonumber(state.left) or 0)
    state.kills = tonumber(state.kills) or 0
    state.topKills = tonumber(state.topKills) or 0
    state.myPlace = tonumber(state.myPlace)
    if type(state.standings) ~= "table" then state.standings = {} end
    if type(state.rewards) ~= "table" then state.rewards = {} end
    for _, s in ipairs(state.standings) do
        s.kills = tonumber(s.kills) or 0
    end
    state.endTime = endTime
    state.duration = tonumber(state.duration) or 0
    state.mapId = tonumber(state.mapId)
    state.mapX = tonumber(state.mapX) or 0
    if type(state.icon) ~= "string" or not state.icon:find("^Interface") then
        state.icon = nil
    end
    state.mapY = tonumber(state.mapY) or 0

    Redraw()
    UpdateMarker()
    section:SetPageIcon(1, state.icon or I.MAP)
    UI.SetData("bloodzone", state)
end

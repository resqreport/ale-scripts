-- =========================================================
-- CHAOS UI LIBRARY (AIO addon, client side)
--
-- Shared building blocks for our AIO addons, in the look of
-- the original 3.3.5a interface:
--   ChaosUI.CreateWindow(...)        dialog-style window with the
--                                    gold title header and the
--                                    standard close button
--   ChaosUI.CreateMinimapButton(...) round minimap button with a
--                                    round pulsing glow, draggable
--                                    around the minimap edge
--   ChaosUI.FormatTime, FormatNumber, SpellIcon, colours
--
-- The name starts with "_" so it loads (and is sent to the
-- client) before the addons that use it: ALE loads files in
-- path order, and AIO runs addons in the order they were added.
-- =========================================================

local AIO = AIO or require("AIO")

if AIO.AddAddon() then
    return
end

ChaosUI = {}

ChaosUI.PURPLE = { 0.64, 0.21, 0.93 }
ChaosUI.PURPLE_HEX = "|cffa335ee"
ChaosUI.GREY = { 0.6, 0.6, 0.6 }

-- Icon of a spell from the client's own data (path always valid).
function ChaosUI.SpellIcon(spellId, fallback)
    local _, _, icon = GetSpellInfo(spellId)
    return icon or fallback or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- 5025 -> "1:23:45", 125 -> "2:05"
function ChaosUI.FormatTime(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    local s = seconds % 60
    if h > 0 then
        return string.format("%d:%02d:%02d", h, m, s)
    end
    return string.format("%d:%02d", m, s)
end

-- 1234567 -> "1,234,567"
function ChaosUI.FormatNumber(n)
    local s = tostring(math.floor(tonumber(n) or 0))
    local result = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (result:gsub("^,", ""))
end

-- ---------------------------------------------------------
-- A window in the style of the game's dialog boxes.
--   Starts closed every session; open/close it with
--   ChaosUI.ToggleWindow (the close cross and Escape also work).
--   Returns the frame; put content below y = -30.
-- ---------------------------------------------------------

function ChaosUI.CreateWindow(name, title, width, height, settings, defaultY)

    local f = CreateFrame("Frame", name, UIParent)
    f:SetWidth(width)
    f:SetHeight(height)
    f:SetPoint("TOP", UIParent, "TOP", 0, defaultY or -140)
    f:SetFrameStrata("MEDIUM")
    f:SetToplevel(true)
    f:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })

    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    AIO.SavePosition(f, true)

    -- The gold title bar on top, as on the game menu.
    local header = f:CreateTexture(nil, "ARTWORK")
    header:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
    header:SetWidth(math.min(width + 40, 300))
    header:SetHeight(64)
    header:SetPoint("TOP", f, "TOP", 0, 12)

    local titleText = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    titleText:SetPoint("TOP", header, "TOP", 0, -14)
    titleText:SetText(title)
    f.titleText = titleText

    -- The standard red close cross, inset so it sits inside the
    -- border instead of on top of it.
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -7, -7)
    close:SetScript("OnClick", function()
        f:Hide()
    end)

    -- Open only when the player asks, for this session only:
    -- every login starts with the window closed, and server
    -- updates never open it (f.wantOpen, see ChaosUI.ToggleWindow).
    f.wantOpen = false

    -- Escape closes it, like the game's own windows.
    tinsert(UISpecialFrames, name)

    -- However it was hidden (cross, Escape, no data), it stays
    -- closed until the player opens it again.
    f:SetScript("OnHide", function(self)
        if self.wantOpen then                 -- closed by the player
            PlaySound("igMainMenuClose")
        end
        self.wantOpen = false
        if self.onClosed then
            self.onClosed()
        end
    end)

    f:Hide()
    return f
end

-- Open/close a window made by CreateWindow; redraw() decides
-- whether it can show (it hides it when there is no data).
function ChaosUI.ToggleWindow(f, redraw)
    if f.wantOpen and f:IsShown() then
        f:Hide()                              -- OnHide plays the sound
    else
        f.wantOpen = true
        PlaySound("igMainMenuOpen")
    end
    redraw()
end

-- ---------------------------------------------------------
-- Achievement-style building blocks
-- ---------------------------------------------------------

-- Icon paths verified in the client's SpellIcon.dbc.
ChaosUI.ICONS = {
    RAMPAGE    = "Interface\\Icons\\Ability_Warrior_Rampage",
    MURDER     = "Interface\\Icons\\Ability_Rogue_MurderSpree",
    SKULL      = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01",
    SLEEP      = "Interface\\Icons\\Spell_Nature_Sleep",
    DEATH      = "Interface\\Icons\\Spell_Shadow_DeathScream",
    FEIGN      = "Interface\\Icons\\Ability_Rogue_FeignDeath",
    XP         = "Interface\\Icons\\Ability_Hunter_CombatExperience",
    HONOR      = "Interface\\Icons\\Ability_Rogue_HonorAmongstThieves",
    BANNER     = "Interface\\Icons\\INV_Banner_03",
    PVP        = "Interface\\Icons\\Achievement_PVP_H_01",
    WATCH      = "Interface\\Icons\\INV_Misc_PocketWatch_01",
    CRIT       = "Interface\\Icons\\Ability_CriticalStrike",
    RAPID      = "Interface\\Icons\\Ability_Hunter_RapidKilling",
    NOTE       = "Interface\\Icons\\INV_Misc_Note_01",
    -- Added 2026-11-30 (all in SpellIcon.dbc):
    BATTLESHOUT = "Interface\\Icons\\Ability_Warrior_BattleShout",
    BLOODPRESENCE = "Interface\\Icons\\Spell_Deathknight_BloodPresence",
    MAP        = "Interface\\Icons\\INV_Misc_Map_01",
    COIN_GOLD  = "Interface\\Icons\\INV_Misc_Coin_01",
    COIN_1     = "Interface\\Icons\\INV_Misc_Coin_02",
    COIN_2     = "Interface\\Icons\\INV_Misc_Coin_03",
    COIN_3     = "Interface\\Icons\\INV_Misc_Coin_04",
    LOOT_BAG   = "Interface\\Icons\\INV_Misc_Bag_10_Black",
    SEAL_MIGHT = "Interface\\Icons\\Spell_Holy_SealOfMight",
    BOOK       = "Interface\\Icons\\INV_Misc_Book_09",
    KILL_MANY  = "Interface\\Icons\\Achievement_BG_KillXEnemies_GeneralsRoom",
    KILL_MOST  = "Interface\\Icons\\Achievement_BG_KillingBlow_Most",
    PVP_BANNER = "Interface\\Icons\\INV_BannerPVP_01",
    MARKED     = "Interface\\Icons\\Ability_Hunter_MarkedForDeath",
    SNIPER     = "Interface\\Icons\\Ability_Hunter_SniperShot",
    AMBUSH     = "Interface\\Icons\\Ability_Rogue_Ambush",
}

-- The game's own font file (exists in every client), for sizes
-- the named font objects don't have.
ChaosUI.FONT = "Fonts\\FRIZQT__.TTF"

function ChaosUI.BigNumber(parent, size, r, g, b)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(ChaosUI.FONT, size, "OUTLINE")
    fs:SetTextColor(r or 1, g or 0.82, b or 0)
    return fs
end

-- The achievement parchment inside a window's border.
function ChaosUI.AddParchment(f)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\AchievementFrame\\UI-Achievement-Parchment-Horizontal")
    bg:SetPoint("TOPLEFT", f, "TOPLEFT", 11, -12)
    bg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 11)
    bg:SetVertexColor(0.55, 0.5, 0.45, 1)     -- darker, so white text stays readable
    return bg
end

-- A talent-tree painting as the window background (the user's
-- choice, 2026-11-30). The game stores each painting in four
-- pieces. Like the talent window (PlayerTalentFrame), only part
-- of the right and bottom pieces is painted, so they're cropped
-- with texture coordinates; the painting itself is 300 x 331:
--   TopLeft      256x256 file, all of it
--   TopRight      64x256 file, left 44 px   (0.6875)
--   BottomLeft   256x128 file, top 75 px    (0.5859375)
--   BottomRight   64x128 file, 44 x 75 px
-- The four pieces are scaled to fill the inside of the border.
-- Names come from TalentTab.dbc, e.g. "WarriorArms".
local ART_W, ART_H = 300, 331
local CROP_X, CROP_Y = 44 / 64, 75 / 128

-- inset (optional): the frame border to keep clear; the
-- default fits a dialog-style window.
function ChaosUI.AddTalentArt(f, name, brightness, inset)

    inset = inset or { left = 11, right = 12, top = 12, bottom = 11 }
    local w = f:GetWidth() - inset.left - inset.right
    local h = f:GetHeight() - inset.top - inset.bottom
    local leftW, topH = w * 256 / ART_W, h * 256 / ART_H
    local b = brightness or 0.85

    -- piece, x, y, width, height, right texcoord, bottom texcoord
    local parts = {
        { "TopLeft",     0,     0,    leftW,     topH,     1,      1 },
        { "TopRight",    leftW, 0,    w - leftW, topH,     CROP_X, 1 },
        { "BottomLeft",  0,     topH, leftW,     h - topH, 1,      CROP_Y },
        { "BottomRight", leftW, topH, w - leftW, h - topH, CROP_X, CROP_Y },
    }

    f.art = f.art or {}
    for i, p in ipairs(parts) do
        local t = f.art[i] or f:CreateTexture(nil, "BACKGROUND")
        t:SetTexture("Interface\\TalentFrame\\" .. name .. "-" .. p[1])
        t:SetTexCoord(0, p[6], 0, p[7])
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", f, "TOPLEFT", inset.left + p[2], -(inset.top + p[3]))
        t:SetWidth(p[4])
        t:SetHeight(p[5])
        t:SetVertexColor(b, b, b, 1)
        f.art[i] = t
    end
end

-- An icon in the achievement icon frame. Returns the icon texture.
function ChaosUI.Icon(parent, size, path)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetWidth(size)
    holder:SetHeight(size)

    local icon = holder:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(path)
    icon:SetPoint("TOPLEFT", holder, "TOPLEFT", size * 0.1, -size * 0.1)
    icon:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -size * 0.1, size * 0.1)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)   -- trim the built-in icon border

    local frameTex = holder:CreateTexture(nil, "OVERLAY")
    frameTex:SetTexture("Interface\\AchievementFrame\\UI-Achievement-IconFrame")
    frameTex:SetTexCoord(0, 0.5625, 0, 0.5625)
    frameTex:SetPoint("CENTER", holder, "CENTER", 0, 0)
    frameTex:SetWidth(size * 1.15)
    frameTex:SetHeight(size * 1.15)

    holder.icon = icon
    return holder
end

-- Gold section title with a thin line under it. Returns the
-- height it uses.
function ChaosUI.Section(parent, text, x, y, width)
    local title = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    title:SetText(text)

    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetTexture(1, 0.82, 0, 0.35)
    line:SetHeight(1)
    line:SetWidth(width)
    line:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    return 20
end

-- An achievement-like row: [icon] Title / description ... value.
-- row:Set(iconPath, title, description, value, r, g, b)
-- row.tooltip = text shown on hover (optional).
function ChaosUI.Row(parent, x, y, width, height)

    height = height or 46
    local row = CreateFrame("Button", nil, parent)
    row:SetWidth(width)
    row:SetHeight(height)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)

    -- A raised card: dark inside, thin gold edge.
    row:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    row:SetBackdropColor(0.06, 0.04, 0.02, 0.85)
    row:SetBackdropBorderColor(1, 0.82, 0, 0.55)

    -- A faint lighter top half gives the card some depth.
    local shine = row:CreateTexture(nil, "BORDER")
    shine:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -4)
    shine:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, -4)
    shine:SetHeight(math.floor(height / 2) - 4)
    shine:SetTexture(1, 1, 1, 0.04)

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -4)
    hl:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -4, 4)
    hl:SetTexture(1, 0.82, 0, 0.10)

    local iconSize = math.min(height - 12, 34)
    local icon = ChaosUI.Icon(row, iconSize, nil)
    icon:SetPoint("LEFT", row, "LEFT", 8, 0)

    local title = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, 1)
    title:SetJustifyH("LEFT")

    -- Up to two lines, so nothing gets cut off.
    local desc = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    desc:SetJustifyH("LEFT")
    desc:SetJustifyV("TOP")
    desc:SetHeight(24)
    desc:SetTextColor(0.75, 0.75, 0.75)
    row.descText = desc

    local value = row:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    value:SetPoint("RIGHT", row, "RIGHT", -12, 0)
    value:SetJustifyH("RIGHT")
    row.valueText = value

    -- Keep title/description clear of the value.
    title:SetPoint("RIGHT", value, "LEFT", -6, 0)
    desc:SetPoint("RIGHT", value, "LEFT", -6, 0)

    row.iconTexture = icon.icon     -- e.g. SetDesaturated for inactive rows

    function row:Set(iconPath, titleText, descText, valueText, r, g, b)
        icon.icon:SetTexture(iconPath)
        title:SetText(titleText or "")
        desc:SetText(descText or "")
        value:SetText(valueText or "")
        value:SetTextColor(r or 1, g or 0.82, b or 0)
    end

    row:SetScript("OnEnter", function(self)
        if not self.tooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title:GetText(), 1, 0.82, 0)
        GameTooltip:AddLine(self.tooltip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    return row
end

-- A progress bar like the achievement ones, with centred text.
function ChaosUI.ProgressBar(parent, x, y, width, height)

    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetWidth(width)
    bar:SetHeight(height or 18)
    bar:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(ChaosUI.PURPLE[1], ChaosUI.PURPLE[2], ChaosUI.PURPLE[3])
    bar:SetMinMaxValues(0, 1)

    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(bar)
    bg:SetTexture(0, 0, 0, 0.6)

    local border = CreateFrame("Frame", nil, bar)
    border:SetPoint("TOPLEFT", bar, "TOPLEFT", -4, 4)
    border:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 4, -4)
    border:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
    border:SetBackdropBorderColor(1, 0.82, 0, 0.8)

    bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.text:SetPoint("CENTER", bar, "CENTER", 0, 0)
    return bar
end

-- A standard red game button.
function ChaosUI.Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetWidth(width)
    b:SetHeight(22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

-- Tabs below a window, like the character window's tabs.
-- names = { "Overview", ... }; onSelect(index). The window must
-- have a global name (tab templates need it).
function ChaosUI.Tabs(frame, names, onSelect)
    local prefix = frame:GetName() .. "Tab"
    for i, name in ipairs(names) do
        local tab = CreateFrame("Button", prefix .. i, frame, "CharacterFrameTabButtonTemplate")
        tab:SetID(i)
        tab:SetText(name)
        if i == 1 then
            tab:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 12, 9)
        else
            tab:SetPoint("LEFT", _G[prefix .. (i - 1)], "RIGHT", -15, 0)
        end
        PanelTemplates_TabResize(tab, 0)
        tab:SetScript("OnClick", function(self)
            PanelTemplates_SetTab(frame, self:GetID())
            PlaySound("igCharacterInfoTab")
            onSelect(self:GetID())
        end)
    end
    PanelTemplates_SetNumTabs(frame, #names)
    PanelTemplates_SetTab(frame, 1)
end

-- An empty page inside a window (for tabs).
function ChaosUI.Page(frame)
    local page = CreateFrame("Frame", nil, frame)
    page:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    page:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    page:Hide()
    return page
end

-- ---------------------------------------------------------
-- Rewards as icons: gold coin, honor emblem, item icons with
-- counts. Hover an item for its real tooltip.
-- ---------------------------------------------------------

local GOLD_ICON = "Interface\\MoneyFrame\\UI-GoldIcon"

local function HonorIcon()
    local faction = UnitFactionGroup("player")
    return faction == "Horde" and "Interface\\PVPFrame\\PVP-Currency-Horde"
        or "Interface\\PVPFrame\\PVP-Currency-Alliance"
end

-- A strip of reward icons. strip:Set(reward) with
-- reward = { gold, honor, items = { { entry, count }, ... } }.
function ChaosUI.RewardStrip(parent, maxSlots)

    local strip = CreateFrame("Frame", nil, parent)
    strip:SetHeight(26)
    strip:SetWidth(200)
    strip.slots = {}

    for i = 1, maxSlots or 5 do
        local slot = CreateFrame("Button", nil, strip)
        slot:SetWidth(24)
        slot:SetHeight(24)
        slot.icon = slot:CreateTexture(nil, "ARTWORK")
        slot.icon:SetAllPoints(slot)
        slot.count = slot:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        slot.count:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", 0, 0)
        slot.label = slot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        slot.label:SetPoint("LEFT", slot, "RIGHT", 3, 0)
        slot:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if self.itemEntry then
                GameTooltip:SetHyperlink("item:" .. self.itemEntry)
            else
                GameTooltip:AddLine(self.tip or "", 1, 1, 1)
            end
            GameTooltip:Show()
        end)
        slot:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
        slot:Hide()
        strip.slots[i] = slot
    end

    function strip:Set(reward)
        local used, x = 0, 0
        local function Add(icon, count, label, itemEntry, tip)
            used = used + 1
            local slot = self.slots[used]
            if not slot then
                return
            end
            slot.icon:SetTexture(icon)
            slot.count:SetText(count or "")
            slot.label:SetText(label or "")
            slot.itemEntry = itemEntry
            slot.tip = tip
            slot:ClearAllPoints()
            slot:SetPoint("LEFT", self, "LEFT", x, 0)
            slot:Show()
            x = x + 24 + (label and label ~= "" and (slot.label:GetStringWidth() + 10) or 6)
        end
        if reward then
            if (reward.gold or 0) > 0 then
                Add(GOLD_ICON, nil, ChaosUI.FormatNumber(reward.gold), nil, reward.gold .. " gold")
            end
            if (reward.honor or 0) > 0 then
                Add(HonorIcon(), nil, ChaosUI.FormatNumber(reward.honor), nil, reward.honor .. " honor")
            end
            for _, item in ipairs(reward.items or {}) do
                local entry = tonumber(item.entry)
                if entry then
                    Add(GetItemIcon(entry) or "Interface\\Icons\\INV_Misc_QuestionMark",
                        (tonumber(item.count) or 1) > 1 and item.count or nil, nil, entry)
                end
            end
        end
        for i = used + 1, #self.slots do
            self.slots[i]:Hide()
        end
        self:SetWidth(math.max(x, 1))
    end

    return strip
end

-- Opens the world map at a zone by its name (the map's own
-- zone list, so it works in any client language that matches).
function ChaosUI.ShowZoneOnMap(zoneName)
    ShowUIPanel(WorldMapFrame)
    for continent = 1, 4 do
        local zonesOnMap = { GetMapZones(continent) }
        for index, name in ipairs(zonesOnMap) do
            if name == zoneName then
                SetMapZoom(continent, index)
                return
            end
        end
    end
end

-- ---------------------------------------------------------
-- A round minimap button, like the mail or tracking button.
--   settings.minimapAngle stores its position (degrees).
--   tooltipFn(button) fills GameTooltip; onClick(button).
--   Returns the button; button:SetGlow(true/false).
-- ---------------------------------------------------------

local MINIMAP_RADIUS = 80

function ChaosUI.CreateMinimapButton(name, icon, settings, defaultAngle, tooltipFn, onClick)

    if settings.minimapAngle == nil then
        settings.minimapAngle = defaultAngle
    end

    local button = CreateFrame("Button", name, Minimap)
    button:SetWidth(31)
    button:SetHeight(31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local iconTex = button:CreateTexture(nil, "BACKGROUND")
    iconTex:SetTexture(icon)
    iconTex:SetWidth(20)
    iconTex:SetHeight(20)
    iconTex:SetPoint("TOPLEFT", button, "TOPLEFT", 7, -5)

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetWidth(53)
    border:SetHeight(53)
    border:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)

    -- Round purple glow (the game's own minimap highlight), pulsing.
    local glow = button:CreateTexture(nil, "ARTWORK")
    glow:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(ChaosUI.PURPLE[1], ChaosUI.PURPLE[2], ChaosUI.PURPLE[3], 1)
    glow:SetWidth(36)
    glow:SetHeight(36)
    glow:SetPoint("CENTER", iconTex, "CENTER", 0, 0)
    glow:Hide()

    local pulse = 0
    local function PulseGlow(self, delta)
        pulse = pulse + delta
        glow:SetAlpha(0.55 + 0.45 * math.sin(pulse * 3))
    end

    local function Place()
        local angle = math.rad(settings.minimapAngle)
        button:ClearAllPoints()
        button:SetPoint("CENTER", Minimap, "CENTER",
            math.cos(angle) * MINIMAP_RADIUS, math.sin(angle) * MINIMAP_RADIUS)
    end

    local function DragUpdate()
        local mx, my = Minimap:GetCenter()
        local cx, cy = GetCursorPosition()
        local scale = Minimap:GetEffectiveScale()
        cx, cy = cx / scale, cy / scale
        settings.minimapAngle = math.deg(math.atan2(cy - my, cx - mx))
        Place()
    end

    button:SetScript("OnDragStart", function(self)
        self.dragging = true
        self:SetScript("OnUpdate", DragUpdate)
    end)
    button:SetScript("OnDragStop", function(self)
        self.dragging = false
        self:SetScript("OnUpdate", glow:IsShown() and PulseGlow or nil)
    end)

    local function FillTooltip(self)
        tooltipFn(self)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Left-click: show / hide the window", 0.7, 0.7, 0.7)
        GameTooltip:AddLine("Drag: move this button", 0.7, 0.7, 0.7)
    end

    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        FillTooltip(self)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    button:SetScript("OnClick", function(self)
        onClick(self)
        if GameTooltip:IsOwned(self) then
            GameTooltip:ClearLines()
            FillTooltip(self)
            GameTooltip:Show()
        end
    end)

    function button:SetGlow(on)
        if on then
            glow:Show()
            if not self.dragging then
                self:SetScript("OnUpdate", PulseGlow)
            end
        else
            glow:Hide()
            if not self.dragging then
                self:SetScript("OnUpdate", nil)
            end
        end
    end

    Place()
    return button
end

-- ---------------------------------------------------------
-- The Chaos bar: one action-button-style button per feature,
-- on a small bar of its own.
--   local b = ChaosUI.AddBarButton(order, icon, tooltipFn, onClick)
--   b:SetGlow(on)    pulsing purple border (something is going on)
--   b:SetActive(on)  pressed look while its window is open
-- Shift-drag (or drag the bar's edge) to move it; the position
-- is saved per character.
-- ---------------------------------------------------------

local BAR_BUTTON = 36
local BAR_GAP = 6
local BAR_PAD = 7

local bar = nil
local barButtons = {}

local function LayoutBar()
    table.sort(barButtons, function(a, b) return a.order < b.order end)
    for i, b in ipairs(barButtons) do
        b:ClearAllPoints()
        b:SetPoint("LEFT", bar, "LEFT", BAR_PAD + (i - 1) * (BAR_BUTTON + BAR_GAP), 0)
    end
    bar:SetWidth(2 * BAR_PAD + #barButtons * BAR_BUTTON + (#barButtons - 1) * BAR_GAP)
end

local function GetBar()
    if bar then
        return bar
    end

    bar = CreateFrame("Frame", "ChaosActionBar", UIParent)
    bar:SetHeight(BAR_BUTTON + 2 * BAR_PAD)
    bar:SetWidth(100)
    bar:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 150)
    bar:SetFrameStrata("MEDIUM")
    bar:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    bar:SetBackdropColor(0.06, 0.04, 0.02, 0.8)
    bar:SetBackdropBorderColor(1, 0.82, 0, 0.6)

    bar:SetMovable(true)
    bar:EnableMouse(true)
    bar:SetClampedToScreen(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", bar.StartMoving)
    bar:SetScript("OnDragStop", bar.StopMovingOrSizing)
    AIO.SavePosition(bar, true)

    return bar
end

function ChaosUI.AddBarButton(order, icon, tooltipFn, onClick)

    local parent = GetBar()
    local b = CreateFrame("Button", "ChaosActionBarButton" .. (#barButtons + 1), parent)
    b.order = order or (#barButtons + 1)
    b:SetWidth(BAR_BUTTON)
    b:SetHeight(BAR_BUTTON)
    b:RegisterForClicks("LeftButtonUp")
    b:RegisterForDrag("LeftButton")

    -- The look of a normal action button.
    local iconTex = b:CreateTexture(nil, "BACKGROUND")
    iconTex:SetTexture(icon)
    iconTex:SetAllPoints(b)

    local normal = b:CreateTexture(nil, "ARTWORK")
    normal:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    normal:SetWidth(BAR_BUTTON * 66 / 36)
    normal:SetHeight(BAR_BUTTON * 66 / 36)
    normal:SetPoint("CENTER", b, "CENTER", 0, -1)

    b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

    -- Pressed look while the window is open.
    local checked = b:CreateTexture(nil, "OVERLAY")
    checked:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    checked:SetBlendMode("ADD")
    checked:SetAllPoints(b)
    checked:Hide()

    -- Purple pulsing border, like an active ability.
    local glow = b:CreateTexture(nil, "OVERLAY")
    glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(ChaosUI.PURPLE[1], ChaosUI.PURPLE[2], ChaosUI.PURPLE[3], 1)
    glow:SetWidth(BAR_BUTTON * 70 / 36)
    glow:SetHeight(BAR_BUTTON * 70 / 36)
    glow:SetPoint("CENTER", b, "CENTER", 0, 0)
    glow:Hide()

    local pulse = 0
    local function PulseGlow(self, delta)
        pulse = pulse + delta
        glow:SetAlpha(0.55 + 0.45 * math.sin(pulse * 3))
    end

    local function FillTooltip(self)
        tooltipFn(self)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click: show / hide the window", 0.7, 0.7, 0.7)
        GameTooltip:AddLine("Shift-drag: move the bar", 0.7, 0.7, 0.7)
    end

    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        FillTooltip(self)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    b:SetScript("OnClick", function(self)
        onClick(self)
        if GameTooltip:IsOwned(self) then
            GameTooltip:ClearLines()
            FillTooltip(self)
            GameTooltip:Show()
        end
    end)

    -- Shift-drag a button moves the whole bar.
    b:SetScript("OnDragStart", function()
        if IsShiftKeyDown() then
            parent:StartMoving()
        end
    end)
    b:SetScript("OnDragStop", function()
        parent:StopMovingOrSizing()
    end)

    function b:SetGlow(on)
        if on then
            glow:Show()
            self:SetScript("OnUpdate", PulseGlow)
        else
            glow:Hide()
            self:SetScript("OnUpdate", nil)
        end
    end

    function b:SetActive(on)
        if on then checked:Show() else checked:Hide() end
    end

    table.insert(barButtons, b)
    LayoutBar()
    return b
end

-- ---------------------------------------------------------
-- Cards (the "Call to Arms" look, used on every page)
--   local card = ChaosUI.Card(parent, x, y, width, height, bannerHeight, big)
--   card:Set({
--       mapArt = "Duskwood",      -- banner: zone map (WorldMapArea name), or
--       painting = "WarriorFury", -- banner: talent painting (TalentTab.dbc)
--       kicker = "SMALL CAPS",    -- top-left on the banner
--       chip = "1:23:45",         -- top-right on the banner
--       icon = "Interface\\Icons\\...", -- in the achievement icon frame, bottom-left
--       title = "Title",          -- on the banner, bottom-left
--       desc = "Text below",
--       buttons = { { "Text", onClick }, ... },   -- up to 2, bottom-right
--       dim = true,               -- not active: grey banner and title
--       urgent = true,            -- red edge
--       gold = true,              -- bright gold edge (e.g. "this is you")
--       tooltip = "hover text",
--   })
--   card.body   frame below the banner, above the buttons, for
--               custom content (put it under the description, or
--               leave desc empty)
-- ---------------------------------------------------------

function ChaosUI.Card(parent, x, y, w, h, bannerH, big)

    local card = CreateFrame("Frame", nil, parent)
    card:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    card:SetWidth(w)
    card:SetHeight(h)
    card:EnableMouse(true)
    card:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    card:SetBackdropColor(0.05, 0.04, 0.03, 0.92)
    card:SetBackdropBorderColor(1, 0.82, 0, 0.6)

    local bw, bh = w - 8, bannerH
    local banner = CreateFrame("Frame", nil, card)
    banner:SetPoint("TOPLEFT", card, "TOPLEFT", 4, -4)
    banner:SetWidth(bw)
    banner:SetHeight(bh)
    banner.tex = {}
    for i = 1, 4 do
        local t = banner:CreateTexture(nil, "BACKGROUND")
        t:Hide()
        banner.tex[i] = t
    end

    -- Dark fade at the bottom of the banner, for the title.
    local shade = banner:CreateTexture(nil, "BORDER")
    shade:SetPoint("BOTTOMLEFT", banner, "BOTTOMLEFT", 0, 0)
    shade:SetPoint("BOTTOMRIGHT", banner, "BOTTOMRIGHT", 0, 0)
    shade:SetHeight(bh * 0.75)
    shade:SetTexture(1, 1, 1, 1)
    shade:SetGradientAlpha("VERTICAL", 0, 0, 0, 0.9, 0, 0, 0, 0)

    local edge = banner:CreateTexture(nil, "ARTWORK")
    edge:SetTexture(1, 0.82, 0, 0.5)
    edge:SetHeight(1)
    edge:SetPoint("BOTTOMLEFT", banner, "BOTTOMLEFT", 0, 0)
    edge:SetPoint("BOTTOMRIGHT", banner, "BOTTOMRIGHT", 0, 0)

    card.kicker = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")

    card.chip = banner:CreateFontString(nil, "OVERLAY", big and "GameFontHighlightLarge" or "GameFontHighlight")
    card.chip:SetPoint("TOPRIGHT", banner, "TOPRIGHT", -8, -6)

    card.title = banner:CreateFontString(nil, "OVERLAY", big and "GameFontNormalLarge" or "GameFontNormal")
    card.title:SetJustifyH("LEFT")

    -- Optional icon in the achievement icon frame, bottom-left on
    -- the banner; the kicker and title then stack beside it.
    local iconSize = big and 46 or math.min(34, bh - 14)
    card.iconFrame = ChaosUI.Icon(banner, iconSize, nil)
    card.iconFrame:SetPoint("BOTTOMLEFT", banner, "BOTTOMLEFT", 6, 5)
    card.iconFrame:SetFrameLevel(banner:GetFrameLevel() + 2)
    card.iconFrame:Hide()

    local function Layout(withIcon)
        card.title:ClearAllPoints()
        card.kicker:ClearAllPoints()
        if withIcon then
            card.title:SetPoint("BOTTOMLEFT", card.iconFrame, "BOTTOMRIGHT", 8, 4)
            card.title:SetPoint("RIGHT", banner, "RIGHT", -8, 0)
            card.kicker:SetPoint("BOTTOMLEFT", card.title, "TOPLEFT", 0, 2)
        else
            card.title:SetPoint("BOTTOMLEFT", banner, "BOTTOMLEFT", 8, 6)
            card.title:SetPoint("RIGHT", banner, "RIGHT", -8, 0)
            card.kicker:SetPoint("TOPLEFT", banner, "TOPLEFT", 8, -6)
        end
    end

    card.body = CreateFrame("Frame", nil, card)
    card.body:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 6, -7)
    card.body:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 34)

    card.desc = card.body:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    card.desc:SetPoint("TOPLEFT", card.body, "TOPLEFT", 0, 0)
    card.desc:SetWidth(bw - 12)
    card.desc:SetJustifyH("LEFT")
    card.desc:SetJustifyV("TOP")
    card.desc:SetTextColor(0.9, 0.9, 0.9)

    card.buttons = {}
    for i = 1, 2 do
        local b = ChaosUI.Button(card, "", 10, nil)
        b:Hide()
        card.buttons[i] = b
    end

    card:SetScript("OnEnter", function(self)
        if self.tip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(self.title:GetText() or "", 1, 0.82, 0)
            GameTooltip:AddLine(self.tip, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    card:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Map tiles: Interface\WorldMap\<art>\<art>1..12, a 4 x 3 grid
    -- of 256 px tiles; the map uses 1002 x 668 of it. A wide
    -- banner shows the middle row (tiles 5-8), a narrower one
    -- tiles 6-7; cropped to the banner's height.
    local function SetMapArt(art)
        local wide = bw / bh >= 3.5
        local first, count = wide and 5 or 6, wide and 4 or 2
        local usedW = wide and 1002 or 512
        local scale = bw / usedW
        local f = math.min(1, bh / (256 * scale))
        local top = (1 - f) / 2
        local xPos = 0
        for i = 1, 4 do
            local t = banner.tex[i]
            if i <= count then
                local tileW, right = 256 * scale, 1
                if wide and i == 4 then                     -- last column: 234 of 256 px used
                    right = (1002 - 768) / 256
                    tileW = bw - xPos
                end
                t:SetTexture("Interface\\WorldMap\\" .. art .. "\\" .. art .. (first + i - 1))
                t:SetTexCoord(0, right, top, top + f)
                t:ClearAllPoints()
                t:SetPoint("TOPLEFT", banner, "TOPLEFT", xPos, 0)
                t:SetWidth(tileW)
                t:SetHeight(bh)
                t:Show()
                xPos = xPos + tileW
            else
                t:Hide()
            end
        end
    end

    -- A talent painting's top-left piece (256 x 256, all painted),
    -- cropped to the banner's shape.
    local function SetPainting(name)
        local t = banner.tex[1]
        local f = math.min(1, bh / bw)
        local top = (1 - f) * 0.35
        t:SetTexture("Interface\\TalentFrame\\" .. name .. "-TopLeft")
        t:SetTexCoord(0, 1, top, top + f)
        t:ClearAllPoints()
        t:SetAllPoints(banner)
        t:Show()
        for i = 2, 4 do
            banner.tex[i]:Hide()
        end
    end

    function card:Set(c)
        if c.mapArt then
            SetMapArt(c.mapArt)
        else
            SetPainting(c.painting or "RogueSubtlety")
        end
        for _, t in ipairs(banner.tex) do
            t:SetDesaturated(c.dim and true or false)
            local v = c.dim and 0.55 or 0.9
            t:SetVertexColor(v, v, v, 1)
        end

        if c.icon then
            self.iconFrame.icon:SetTexture(c.icon)
            self.iconFrame.icon:SetDesaturated(c.dim and true or false)
            self.iconFrame:Show()
        else
            self.iconFrame:Hide()
        end
        Layout(c.icon ~= nil)

        self.kicker:SetText(c.kicker or "")
        if c.dim then
            self.kicker:SetTextColor(0.6, 0.6, 0.6)
            self.title:SetTextColor(0.65, 0.65, 0.65)
        else
            self.kicker:SetTextColor(ChaosUI.PURPLE[1] + 0.2, ChaosUI.PURPLE[2] + 0.2, ChaosUI.PURPLE[3])
            self.title:SetTextColor(1, 0.82, 0)
        end
        self.chip:SetText(c.chip or "")
        if c.chipColor then
            self.chip:SetTextColor(c.chipColor[1], c.chipColor[2], c.chipColor[3])
        else
            self.chip:SetTextColor(1, 1, 1)
        end
        self.title:SetText(c.title or "")
        self.desc:SetText(c.desc or "")
        self.tip = c.tooltip

        -- Buttons in the bottom-right corner, the last one rightmost.
        local defs = c.buttons or {}
        local n = math.min(#defs, #self.buttons)
        local right = -8
        for i = n, 1, -1 do
            local b, def = self.buttons[i], defs[i]
            b:SetText(def[1])
            b:SetWidth(math.max(80, b:GetFontString():GetStringWidth() + 24))
            b:SetScript("OnClick", def[2])
            b:ClearAllPoints()
            b:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", right, 8)
            right = right - b:GetWidth() - 4
            b:Show()
        end
        for i = n + 1, #self.buttons do
            self.buttons[i]:Hide()
        end

        if c.urgent then
            self:SetBackdropBorderColor(1, 0.25, 0.25, 0.9)
        elseif c.gold then
            self:SetBackdropBorderColor(1, 0.9, 0.3, 1)
        elseif c.dim then
            self:SetBackdropBorderColor(0.6, 0.6, 0.6, 0.5)
        else
            self:SetBackdropBorderColor(1, 0.82, 0, 0.6)
        end
        self:Show()
    end

    card:Hide()
    return card
end

-- ---------------------------------------------------------
-- A quest-reward slot (LargeItemButtonTemplate, ItemButton-
-- Template.xml): 39 px icon, the parchment name plate
-- (UI-QuestItemNameFrame, 128 x 64, 10 px under the icon), the
-- name in a 90 x 36 box, the count on the icon.
--   local b = ChaosUI.RewardButton(parent[, compact])
--   compact: 30 px icon, scaled plate, small fonts (118 x 32)
--   b:SetGold(500) / b:SetHonor(2000) / b:SetItem(entry, count)
-- Items show their real name in quality colour and their real
-- tooltip; names the client doesn't know yet fill in by
-- themselves once it does.
-- ---------------------------------------------------------

local pendingItems = {}
local itemWatcher = CreateFrame("Frame")
local itemElapsed = 0
itemWatcher:SetScript("OnUpdate", function(self, delta)
    itemElapsed = itemElapsed + delta
    if itemElapsed < 1 then
        return
    end
    itemElapsed = 0
    for button in pairs(pendingItems) do
        if button.itemEntry and GetItemInfo(button.itemEntry) then
            pendingItems[button] = nil
            button:SetItem(button.itemEntry, button.itemCount)
        end
    end
end)

function ChaosUI.RewardButton(parent, compact)
    -- Blizzard's sizes, or about 3/4 of them.
    local k = compact and 0.77 or 1
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(math.floor(147 * k))
    b:SetHeight(math.floor(41 * k))

    b.iconTex = b:CreateTexture(nil, "BACKGROUND")
    b.iconTex:SetWidth(math.floor(39 * k))
    b.iconTex:SetHeight(math.floor(39 * k))
    b.iconTex:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)

    b.nameFrame = b:CreateTexture(nil, "BACKGROUND")
    b.nameFrame:SetTexture("Interface\\QuestFrame\\UI-QuestItemNameFrame")
    b.nameFrame:SetWidth(math.floor(128 * k))
    b.nameFrame:SetHeight(math.floor(64 * k))
    b.nameFrame:SetPoint("LEFT", b.iconTex, "RIGHT", math.floor(-10 * k), 0)

    b.name = b:CreateFontString(nil, "BACKGROUND", compact and "GameFontHighlightSmall" or "GameFontHighlight")
    b.name:SetWidth(math.floor(90 * k))
    b.name:SetHeight(math.floor(36 * k))
    b.name:SetJustifyH("LEFT")
    b.name:SetPoint("LEFT", b.nameFrame, "LEFT", math.floor(15 * k), 0)

    b.count = b:CreateFontString(nil, "ARTWORK", compact and "NumberFontNormalSmall" or "NumberFontNormal")
    b.count:SetJustifyH("RIGHT")
    b.count:SetPoint("BOTTOMRIGHT", b.iconTex, "BOTTOMRIGHT", -1, 1)

    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.itemEntry then
            GameTooltip:SetHyperlink("item:" .. self.itemEntry)
        else
            GameTooltip:AddLine(self.tip or "", 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)

    function b:SetGold(amount)
        self.itemEntry, self.tip = nil, ChaosUI.FormatNumber(amount) .. " gold, sent by mail"
        self.iconTex:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
        self.name:SetText(ChaosUI.FormatNumber(amount) .. " Gold")
        self.name:SetTextColor(1, 0.82, 0)
        self.count:SetText("")
        self:Show()
    end

    function b:SetHonor(amount)
        local faction = UnitFactionGroup("player")
        self.itemEntry, self.tip = nil, ChaosUI.FormatNumber(amount) .. " honor, added directly"
        self.iconTex:SetTexture(faction == "Horde" and "Interface\\PVPFrame\\PVP-Currency-Horde"
            or "Interface\\PVPFrame\\PVP-Currency-Alliance")
        self.name:SetText(ChaosUI.FormatNumber(amount) .. " Honor")
        self.name:SetTextColor(1, 1, 1)
        self.count:SetText("")
        self:Show()
    end

    function b:SetItem(entry, count)
        self.itemEntry, self.itemCount, self.tip = entry, count, nil
        local name, _, quality, _, _, _, _, _, _, icon = GetItemInfo(entry)
        self.iconTex:SetTexture(icon or GetItemIcon(entry) or "Interface\\Icons\\INV_Misc_QuestionMark")
        self.count:SetText((count or 1) > 1 and count or "")
        if name then
            self.name:SetText(name)
            local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
            if c then
                self.name:SetTextColor(c.r, c.g, c.b)
            else
                self.name:SetTextColor(1, 1, 1)
            end
            pendingItems[self] = nil
        else
            -- Not in the client's cache yet: a hidden tooltip of our
            -- own asks the server; the watcher fills the name in.
            self.name:SetText("Item")
            self.name:SetTextColor(0.7, 0.7, 0.7)
            pendingItems[self] = true
            if not ChaosScanTooltip then
                CreateFrame("GameTooltip", "ChaosScanTooltip", UIParent, "GameTooltipTemplate")
            end
            ChaosScanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
            ChaosScanTooltip:SetHyperlink("item:" .. entry)
            ChaosScanTooltip:Hide()
        end
        self:Show()
    end

    b:Hide()
    return b
end

-- =========================================================
-- BOOK OF GRUDGES (AIO addon, client side)
--
-- One window for all our systems: a rebuild of the 3.3.5a
-- Achievements window (Blizzard_AchievementUI), with the same
-- artwork, sizes and texture coordinates as Blizzard's own XML
-- (read from the wowgaming 3.3.5 interface mirror):
--   768 x 500 frame, wood edge + metal borders + corners,
--   header plaque with title and a points shield,
--   197 px category list (gold sections that fold open, white
--   sub-pages), 504 px content panel, bottom tabs.
-- We build our own copy instead of reusing AchievementFrame:
-- its templates call the achievement API in their scripts.
--
-- Each system adds itself as a section:
--   local section = ChaosUI.AddSection({
--       key = "killstreak", title = "Rampage", icon = path,
--       order = 20, tab = 1,                       -- bottom tab
--       art = "WarriorArms",                       -- TalentTab.dbc painting
--       pages = { "Rampage", "Blessings of Carnage" },
--       pageIcons = { path, path },                -- icons in the list
--       tooltip = function() ... end,              -- minimap tooltip lines
--   })
--   section.pages[i]            frames to build the pages on; content
--                               starts at y = -34, width ChaosUI.CONTENT_WIDTH
--   section:SetGlow(on)         "something is going on"
--   section:SetUnavailable(txt) a message instead of the pages (nil = pages)
--   section:SetPageIcon(i, path) change a page's icon in the list
--   ChaosUI.ShowSection(key, page)   open the window there
--   ChaosUI.SetHeaderPoints(text)    the number next to the shield
--   ChaosUI.SetData(key, state) / ChaosUI.OnData(fn)   shared server state
--
-- One minimap button opens it (on the first section of tab 1);
-- the Chaos bar has a shortcut per section. Closed at every
-- login; Escape closes it.
-- Needs addons/_chaos_ui_lib.lua (loaded before this file).
-- =========================================================

local AIO = AIO or require("AIO")

if AIO.AddAddon() then
    return
end

local UI = ChaosUI
local I = UI.ICONS

ChaosMainSettings = ChaosMainSettings or {}
AIO.AddSavedVarChar("ChaosMainSettings")
local settings = ChaosMainSettings

local TITLE = "Book of Grudges"
local TAB_NAMES = { "Bloodshed", "Hall of Grudges" }

local A = "Interface\\AchievementFrame\\"
-- A footer strip under the categories and pages (the Pact band,
-- addons/pact_ui.lua); the window is taller by this much.
local FOOTER_H = 84

local WIDTH, HEIGHT = 768, 500 + FOOTER_H
local CATEGORIES_W = 197               -- no scroll bar: Blizzard's width without it
-- Blizzard's panel is 504 px with a scroll bar to its right; we
-- have no scroll bar, so the panel takes that space too.
local CONTENT_W = WIDTH - 21 - CATEGORIES_W - 21
local CONTENT_H = HEIGHT - 19 - 20 - FOOTER_H     -- categories: 19 from the top, 20 + footer from the bottom

UI.CONTENT_WIDTH = CONTENT_W
UI.CONTENT_HEIGHT = CONTENT_H

-- ---------------------------------------------------------
-- The frame (AchievementFrame)
-- ---------------------------------------------------------

local frame = CreateFrame("Frame", "ChaosMainFrame", UIParent)
frame:SetWidth(WIDTH)
frame:SetHeight(HEIGHT)
frame:SetPoint("TOP", UIParent, "TOP", 0, -104)
frame:SetFrameStrata("MEDIUM")
frame:SetToplevel(true)
frame:EnableMouse(true)
frame:SetMovable(true)
frame:SetClampedToScreen(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
frame:SetBackdrop({
    edgeFile = A .. "UI-Achievement-WoodBorder", tile = true, tileSize = 32, edgeSize = 64,
    insets = { left = 5, right = 5, top = 5, bottom = 5 },
})
AIO.SavePosition(frame, true)
tinsert(UISpecialFrames, "ChaosMainFrame")

local function Tex(parent, layer, file, w, h)
    local t = parent:CreateTexture(nil, layer)
    if file then t:SetTexture(file) end
    if w then t:SetWidth(w) end
    if h then t:SetHeight(h) end
    return t
end

local bg = Tex(frame, "BACKGROUND", "Interface\\TutorialFrame\\TutorialFrameBackground")
bg:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -16)
bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 16)

-- Metal borders
local t = Tex(frame, "ARTWORK", A .. "UI-Achievement-MetalBorder-Left", 16, 436 + FOOTER_H)
t:SetPoint("LEFT", frame, "LEFT", 14, 0)
t:SetTexCoord(0, 1, 0, 0.87)
t = Tex(frame, "ARTWORK", A .. "UI-Achievement-MetalBorder-Left", 16, 436 + FOOTER_H)
t:SetPoint("RIGHT", frame, "RIGHT", -13, 0)
t:SetTexCoord(1, 0, 0.87, 0)
t = Tex(frame, "ARTWORK", A .. "UI-Achievement-MetalBorder-Top", nil, 16)
t:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 28, 13)
t:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -28, 13)
t:SetTexCoord(0, 0.87, 1, 0)
t = Tex(frame, "ARTWORK", A .. "UI-Achievement-MetalBorder-Top", nil, 16)
t:SetPoint("TOPLEFT", frame, "TOPLEFT", 28, -12)
t:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -28, -12)
t:SetTexCoord(0.87, 0, 0, 1)

-- Category panel background (set at runtime by Blizzard to the
-- achievement background) and its watermark.
local categoriesBG = Tex(frame, "ARTWORK", A .. "UI-Achievement-AchievementBackground", 195)
categoriesBG:SetPoint("TOPLEFT", frame, "TOPLEFT", 25, -23)
categoriesBG:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 25, 23 + FOOTER_H)

local watermark = Tex(frame, "OVERLAY", A .. "UI-Achievement-AchievementWatermark", 167, 256)
watermark:SetPoint("BOTTOMLEFT", categoriesBG, "BOTTOMLEFT", 0, 0)
watermark:SetTexCoord(0, 167 / 256, 0, 1)

-- Corners: metal joints and wood corners
local function Corner(file, size, point, x, y, l, r, tp, b)
    local c = Tex(frame, "OVERLAY", A .. file, size, size)
    c:SetPoint(point, frame, point, x, y)
    c:SetTexCoord(l, r, tp, b)
end
Corner("UI-Achievement-MetalBorder-Joint", 32, "TOPLEFT", 9, -7, 1, 0, 1, 0)
Corner("UI-Achievement-MetalBorder-Joint", 32, "TOPRIGHT", -8, -7, 0, 1, 1, 0)
Corner("UI-Achievement-MetalBorder-Joint", 32, "BOTTOMLEFT", 9, 8, 1, 0, 0, 1)
Corner("UI-Achievement-MetalBorder-Joint", 32, "BOTTOMRIGHT", -8, 8, 0, 1, 0, 1)
Corner("UI-Achievement-WoodBorder-Corner", 64, "TOPLEFT", 4, -2, 0, 1, 0, 1)
Corner("UI-Achievement-WoodBorder-Corner", 64, "TOPRIGHT", -4, -2, 1, 0, 0, 1)
Corner("UI-Achievement-WoodBorder-Corner", 64, "BOTTOMLEFT", 4, 3, 0, 1, 1, 0)
Corner("UI-Achievement-WoodBorder-Corner", 64, "BOTTOMRIGHT", -4, 3, 1, 0, 1, 0)

-- ---------------------------------------------------------
-- Header plaque
-- ---------------------------------------------------------

local header = CreateFrame("Frame", nil, frame)
header:SetWidth(726)
header:SetHeight(106)
header:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 26, -39)
header:EnableMouse(true)
header:RegisterForDrag("LeftButton")
header:SetScript("OnDragStart", function() frame:StartMoving() end)
header:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)

local headerLeft = Tex(header, "BACKGROUND", A .. "UI-Achievement-Header", 512, 106)
headerLeft:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, 0)
headerLeft:SetTexCoord(0, 1, 0, 0.4140625)

local headerRight = Tex(header, "BACKGROUND", A .. "UI-Achievement-Header", 215, 100)
headerRight:SetPoint("BOTTOMLEFT", headerLeft, "BOTTOMRIGHT", 0, -6)
headerRight:SetTexCoord(0, 0.419921875, 0.4140625, 0.8046875)

local pointBorder = Tex(header, "BORDER", A .. "UI-Achievement-Header", 133, 39)
pointBorder:SetPoint("BOTTOM", header, "BOTTOM", 20, 16)
pointBorder:SetTexCoord(0.419921875, 0.6796875, 0.4140625, 0.56640625)

local headerTitle = header:CreateFontString(nil, "BORDER", "GameFontNormal")
headerTitle:SetWidth(200)
headerTitle:SetHeight(12)
headerTitle:SetPoint("TOP", pointBorder, "TOP", 0, 7)
headerTitle:SetText(TITLE)

local headerPoints = header:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
headerPoints:SetHeight(12)
headerPoints:SetPoint("TOP", pointBorder, "TOP", 0, -13)
headerPoints:SetText("0")

local headerShield = Tex(header, "ARTWORK", A .. "UI-Achievement-TinyShield", 20, 20)
headerShield:SetPoint("LEFT", headerPoints, "RIGHT", 3, -1)
headerShield:SetTexCoord(0, 0.625, 0, 0.625)

-- Hover the points for what they are.
local pointsHover = CreateFrame("Frame", nil, header)
pointsHover:SetAllPoints(pointBorder)
pointsHover:EnableMouse(true)
pointsHover:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(UI.headerPointsTip or TITLE, 1, 1, 1, true)
    GameTooltip:Show()
end)
pointsHover:SetScript("OnLeave", function() GameTooltip:Hide() end)

function UI.SetHeaderPoints(text, tooltip)
    headerPoints:SetText(text or "")
    UI.headerPointsTip = tooltip
end

-- Close button, exactly where Blizzard puts it.
local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 3, 4)
close:SetScript("OnClick", function() frame:Hide() end)

-- ---------------------------------------------------------
-- Category panel (AchievementFrameCategories)
-- ---------------------------------------------------------

local categories = CreateFrame("Frame", nil, frame)
categories:SetPoint("TOPLEFT", frame, "TOPLEFT", 21, -19)
categories:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 21, 20 + FOOTER_H)
categories:SetWidth(CATEGORIES_W)
categories:SetBackdrop({
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 5, right = 5, top = 5, bottom = 5 },
})

-- ---------------------------------------------------------
-- Content panel (AchievementFrameAchievements)
-- ---------------------------------------------------------

local content = CreateFrame("Frame", nil, frame)
content:SetPoint("TOPLEFT", categories, "TOPRIGHT", 0, 0)
content:SetPoint("BOTTOM", categories, "BOTTOM", 0, 0)
content:SetWidth(CONTENT_W)
content:SetHeight(CONTENT_H)

local contentBG = Tex(content, "BACKGROUND", A .. "UI-Achievement-AchievementBackground")
contentBG:SetPoint("TOPLEFT", content, "TOPLEFT", 3, -3)
contentBG:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -3, 3)

local contentEdge = CreateFrame("Frame", nil, content)
contentEdge:SetAllPoints(content)
contentEdge:SetBackdrop({
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 5, right = 5, top = 5, bottom = 5 },
})

local unavailableText = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
unavailableText:SetPoint("CENTER", content, "CENTER", 0, 20)
unavailableText:SetWidth(CONTENT_W - 80)
unavailableText:SetTextColor(0.8, 0.8, 0.8)
unavailableText:Hide()

-- ---------------------------------------------------------
-- Footer: a strip across the bottom, under a metal divider like the
-- window's own borders. Filled by addons/pact_ui.lua (UI.footer).
-- ---------------------------------------------------------

local footer = CreateFrame("Frame", "ChaosMainFooter", frame)
footer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 21, 20)
footer:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -21, 20)
footer:SetHeight(FOOTER_H - 8)
footer:SetBackdrop({
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 5, right = 5, top = 5, bottom = 5 },
})
local footerBG = Tex(footer, "BACKGROUND", A .. "UI-Achievement-AchievementBackground")
footerBG:SetPoint("TOPLEFT", footer, "TOPLEFT", 4, -4)
footerBG:SetPoint("BOTTOMRIGHT", footer, "BOTTOMRIGHT", -4, 4)
local footerDivider = Tex(frame, "ARTWORK", A .. "UI-Achievement-MetalBorder-Top", nil, 16)
footerDivider:SetPoint("BOTTOMLEFT", footer, "TOPLEFT", 4, -4)
footerDivider:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", -4, -4)
footerDivider:SetTexCoord(0, 0.87, 1, 0)
UI.footer = footer
UI.FOOTER_WIDTH = WIDTH - 42

-- ---------------------------------------------------------
-- Bottom tabs (AchievementFrameTabButtonTemplate)
-- ---------------------------------------------------------

local tabs = {}
local currentTab = 1
local SelectTab            -- forward

local function TabPiece(b, l, r, w, h, layer)
    local p = Tex(b, layer or "BACKGROUND", A .. "UI-Achievement-Header", w, h)
    p:SetTexCoord(l, r, 0.76953125, 1.0)
    return p
end

for i, name in ipairs(TAB_NAMES) do
    local b = CreateFrame("Button", "ChaosMainFrameTab" .. i, frame)
    b:SetHeight(32)

    -- Normal (not selected): dimmed. "Disabled" = selected, taller.
    b.left = TabPiece(b, 0.47265625, 0.513671875, 21, 49)
    b.left:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    b.middle = TabPiece(b, 0.513671875, 0.685546875, 88, 49)
    b.middle:SetPoint("LEFT", b.left, "RIGHT", 0, 0)
    b.right = TabPiece(b, 0.685546875, 0.720703125, 18, 49)
    b.right:SetPoint("LEFT", b.middle, "RIGHT", 0, 0)
    for _, p in ipairs({ b.left, b.middle, b.right }) do
        p:SetVertexColor(0.6, 0.6, 0.6)
    end

    b.leftSel = TabPiece(b, 0.47265625, 0.513671875, 21, 59)
    b.leftSel:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 2)
    b.middleSel = TabPiece(b, 0.513671875, 0.685546875, 88, 59)
    b.middleSel:SetPoint("LEFT", b.leftSel, "RIGHT", 0, 0)
    b.rightSel = TabPiece(b, 0.685546875, 0.720703125, 18, 59)
    b.rightSel:SetPoint("LEFT", b.middleSel, "RIGHT", 0, 0)

    b.leftHL = TabPiece(b, 0.720703125, 0.783203125, 32, 49)
    b.leftHL:SetPoint("TOPLEFT", b, "TOPLEFT", -3, -1)
    b.rightHL = TabPiece(b, 0.923828125, 0.986328125, 18, 49)
    b.rightHL:SetPoint("TOPRIGHT", b, "TOPRIGHT", -4, -1)
    b.middleHL = TabPiece(b, 0.783203125, 0.923828125, 88, 49)
    b.middleHL:SetPoint("LEFT", b.leftHL, "RIGHT", 0, 0)
    b.middleHL:SetPoint("RIGHT", b.rightHL, "LEFT", 0, 0)
    for _, p in ipairs({ b.leftHL, b.middleHL, b.rightHL }) do
        p:SetBlendMode("ADD")
        p:Hide()
    end

    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.text:SetPoint("CENTER", b, "CENTER", 0, -3)
    b.text:SetText(name)

    -- PanelTemplates_TabResize(self, 10): the middle fits the text.
    local middleW = math.max(88, b.text:GetStringWidth() + 20)
    b.middle:SetWidth(middleW)
    b.middleSel:SetWidth(middleW)
    b:SetWidth(21 + middleW + 18)

    if i == 1 then
        b:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 11, -30)
    else
        b:SetPoint("LEFT", tabs[i - 1], "RIGHT", -5, 0)
    end

    b:SetScript("OnEnter", function(self)
        if not self.selected then
            self.leftHL:Show(); self.middleHL:Show(); self.rightHL:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        self.leftHL:Hide(); self.middleHL:Hide(); self.rightHL:Hide()
    end)
    b:SetScript("OnClick", function(self)
        if not self.selected then
            PlaySound("igCharacterInfoTab")
            SelectTab(i)
        end
    end)

    function b:SetSelected(on)
        self.selected = on
        for _, p in ipairs({ self.left, self.middle, self.right }) do
            if on then p:Hide() else p:Show() end
        end
        for _, p in ipairs({ self.leftSel, self.middleSel, self.rightSel }) do
            if on then p:Show() else p:Hide() end
        end
        self.text:SetFontObject(on and "GameFontHighlightSmall" or "GameFontNormalSmall")
        self.text:SetPoint("CENTER", self, "CENTER", 0, on and -5 or -3)
        if on then
            self.leftHL:Hide(); self.middleHL:Hide(); self.rightHL:Hide()
        end
    end

    tabs[i] = b
end

-- ---------------------------------------------------------
-- Sections and the category list
-- ---------------------------------------------------------

local sections = {}        -- sorted by order
local byKey = {}
local current = { key = nil, page = 1 }
local expanded = {}        -- section key -> true when its pages are listed
local buttons = {}         -- category buttons (reused)
local dataListeners = {}

UI.data = {}

local Select              -- forward

-- AchievementCategoryTemplate: 24 px tall, a 32 px background
-- that overlaps the next button, label bottom-left.
local function CategoryButton(i)
    if buttons[i] then
        return buttons[i]
    end
    local b = CreateFrame("Button", nil, categories)
    b:SetHeight(24)
    b:EnableMouse(true)

    b.background = Tex(b, "BACKGROUND", A .. "UI-Achievement-Category-Background", nil, 32)
    b.background:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    b.background:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, 0)
    b.background:SetTexCoord(0, 0.6640625, 0, 1)

    -- An icon before the label (Blizzard's has none; ours do).
    b.icon = Tex(b, "ARTWORK", nil, 18, 18)
    b.icon:SetPoint("LEFT", b, "LEFT", 8, 0)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    b.label = b:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    b.label:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 32, 4)
    b.label:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -4)
    b.label:SetJustifyH("LEFT")
    b.label:SetJustifyV("BOTTOM")

    local hl = Tex(b, "HIGHLIGHT", A .. "UI-Achievement-Category-Highlight")
    hl:SetBlendMode("ADD")
    b:SetHighlightTexture(hl)
    hl:ClearAllPoints()
    hl:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    hl:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, -7)
    hl:SetTexCoord(0, 0.6640625, 0, 1)

    -- Purple pulse when the section has something going on.
    b.glow = Tex(b, "BORDER", A .. "UI-Achievement-Category-Highlight")
    b.glow:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    b.glow:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, -7)
    b.glow:SetTexCoord(0, 0.6640625, 0, 1)
    b.glow:SetBlendMode("ADD")
    b.glow:SetVertexColor(UI.PURPLE[1], UI.PURPLE[2], UI.PURPLE[3], 1)
    b.glow:Hide()

    b:SetScript("OnClick", function(self)
        PlaySound("igMainMenuOptionCheckBoxOn")
        local s = self.section
        if self.isHeader and #s.pageNames > 1 then
            -- Like Blizzard: a selected, open section folds closed;
            -- otherwise it opens (and the others close).
            if current.key == s.key and expanded[s.key] then
                expanded[s.key] = nil
            else
                for k in pairs(expanded) do expanded[k] = nil end
                expanded[s.key] = true
            end
        end
        Select(s.key, self.page)
    end)
    b:SetScript("OnEnter", function(self)
        if self.isHeader and self.section.tooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(self.section.tooltip)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)

    buttons[i] = b
    return b
end

local function LayoutCategories()
    local y, n = -5, 0
    for _, s in ipairs(sections) do
        if s.tab == currentTab then
            n = n + 1
            local h = CategoryButton(n)
            h.section, h.page, h.isHeader = s, 1, true
            h:SetWidth(CATEGORIES_W - 10)
            h:ClearAllPoints()
            h:SetPoint("TOPRIGHT", categories, "TOPRIGHT", -5, y)
            h.label:SetFontObject("GameFontNormal")
            h.label:SetText(s.title)
            h.icon:SetTexture(s.icon)
            h.icon:SetWidth(18)
            h.icon:SetHeight(18)
            h.background:SetVertexColor(1, 1, 1)
            h:Show()
            y = y - 24

            if #s.pageNames > 1 and expanded[s.key] then
                for p, name in ipairs(s.pageNames) do
                    n = n + 1
                    local e = CategoryButton(n)
                    e.section, e.page, e.isHeader = s, p, false
                    e:SetWidth(CATEGORIES_W - 25)
                    e:ClearAllPoints()
                    e:SetPoint("TOPRIGHT", categories, "TOPRIGHT", -5, y)
                    e.label:SetFontObject("GameFontHighlight")
                    e.label:SetText(name)
                    e.icon:SetTexture(s.pageIcons[p] or s.icon)
                    e.icon:SetWidth(16)
                    e.icon:SetHeight(16)
                    e.background:SetVertexColor(0.6, 0.6, 0.6)
                    e:Show()
                    y = y - 24
                end
            end
        end
    end
    for i = n + 1, #buttons do
        buttons[i]:Hide()
    end
end

local function MarkSelection()
    for _, b in ipairs(buttons) do
        local s = b.section
        local on = b:IsShown() and s and s.key == current.key
            and ((not b.isHeader and b.page == current.page)
                or (b.isHeader and (#s.pageNames == 1 or not expanded[s.key])))
        if on then b:LockHighlight() else b:UnlockHighlight() end
    end
end

local function ShowCurrent()
    LayoutCategories()
    for _, s in ipairs(sections) do
        local active = s.key == current.key
        if active then s.bg:Show() else s.bg:Hide() end
        for p, page in ipairs(s.pages) do
            if active and not s.unavailable and p == current.page then page:Show() else page:Hide() end
        end
    end
    local s = byKey[current.key]
    if s and s.unavailable then
        unavailableText:SetText(s.unavailable)
        unavailableText:Show()
    else
        unavailableText:Hide()
    end
    MarkSelection()
    for _, sec in ipairs(sections) do
        sec.barButton:SetActive(frame:IsShown() and sec.key == current.key)
    end
end

function Select(key, page)
    local s = byKey[key]
    if not s then
        return
    end
    if s.tab ~= currentTab then
        currentTab = s.tab
        for i, b in ipairs(tabs) do b:SetSelected(i == currentTab) end
    end
    if #s.pageNames > 1 and (page or 1) > 1 then
        expanded[s.key] = true          -- show where we are
    end
    current.key = key
    current.page = math.max(1, math.min(page or 1, #s.pages))
    ShowCurrent()
    if s.onShow then
        s.onShow(current.page)
    end
end

function SelectTab(i)
    for _, s in ipairs(sections) do
        if s.tab == i then
            Select(s.key, 1)
            return
        end
    end
    currentTab = i
    for j, b in ipairs(tabs) do b:SetSelected(j == i) end
    ShowCurrent()
end

-- Open the window at a section/page (cards, bar, minimap).
function UI.ShowSection(key, page)
    frame.wantOpen = true
    if not frame:IsShown() then
        frame:Show()
    end
    Select(key, page)
end

frame:SetScript("OnShow", function()
    PlaySound("AchievementMenuOpen")
end)
frame:SetScript("OnHide", function(self)
    PlaySound("AchievementMenuClose")
    self.wantOpen = false
    for _, s in ipairs(sections) do
        s.barButton:SetActive(false)
    end
end)
frame:Hide()

local function FirstSection()
    for _, s in ipairs(sections) do
        if s.tab == 1 then return s end
    end
end

local function ToggleMain()
    if frame:IsShown() then
        frame:Hide()
    else
        local s = FirstSection()
        if s then UI.ShowSection(s.key, 1) end
    end
end

-- ---------------------------------------------------------
-- J opens/closes the window (J is unbound in 3.3.5). AIO can't ship
-- a Bindings.xml, so it's an override binding that "clicks" a hidden
-- button (SetOverrideBindingClick, see FrameXML RestrictedFrames.lua):
-- it sits on top of the normal bindings without changing them and is
-- set again every session. Override bindings can't change in combat,
-- so after a /reload in combat it waits for the end of the fight.
-- ---------------------------------------------------------

local TOGGLE_KEY = "J"

local toggleButton = CreateFrame("Button", "ChaosBookToggleButton", UIParent)
toggleButton:Hide()
toggleButton:SetScript("OnClick", function() ToggleMain() end)

local bindOwner = CreateFrame("Frame")
local function ApplyBinding()
    if InCombatLockdown() then
        bindOwner:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    bindOwner:UnregisterEvent("PLAYER_REGEN_ENABLED")
    ClearOverrideBindings(bindOwner)
    SetOverrideBindingClick(bindOwner, false, TOGGLE_KEY, "ChaosBookToggleButton")
end
bindOwner:SetScript("OnEvent", ApplyBinding)
ApplyBinding()

-- ---------------------------------------------------------
-- One minimap button for everything
-- ---------------------------------------------------------

local function MainTooltip()
    GameTooltip:AddDoubleLine(TITLE, TOGGLE_KEY, UI.PURPLE[1], UI.PURPLE[2], UI.PURPLE[3], 1, 0.82, 0)
    for _, s in ipairs(sections) do
        if s.tooltip then
            GameTooltip:AddLine(" ")
            local ok, err = pcall(s.tooltip)
            if not ok then
                GameTooltip:AddLine(s.title .. ": " .. tostring(err), 1, 0.3, 0.3)
            end
        end
    end
end

local minimapButton = UI.CreateMinimapButton("ChaosMainMinimapButton", I.RAMPAGE, settings, 215,
    MainTooltip, ToggleMain)

local function RefreshGlow()
    local any = false
    for _, s in ipairs(sections) do
        any = any or s.glowing
    end
    minimapButton:SetGlow(any)
end

-- Pulse glowing sections in the category list.
local pulse = 0
categories:SetScript("OnUpdate", function(self, delta)
    pulse = pulse + delta
    local a = 0.35 + 0.35 * math.sin(pulse * 3)
    for _, b in ipairs(buttons) do
        if b:IsShown() and b.isHeader and b.section and b.section.glowing then
            b.glow:Show()
            b.glow:SetAlpha(a)
        else
            b.glow:Hide()
        end
    end
end)

-- ---------------------------------------------------------
-- Public: add a section
-- ---------------------------------------------------------

function UI.AddSection(def)

    local s = {
        key = def.key,
        title = def.title,
        icon = def.icon,
        order = def.order or 100,
        tab = def.tab or 1,
        pageNames = def.pages or { def.title },
        pageIcons = def.pageIcons or {},
        tooltip = def.tooltip,
        onShow = def.onShow,
        pages = {},
        glowing = false,
    }

    -- The section's painting inside the content panel, dimmed like
    -- Blizzard's dark overlay so the text stays readable.
    s.bg = CreateFrame("Frame", nil, content)
    s.bg:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -4)
    s.bg:SetWidth(CONTENT_W - 8)
    s.bg:SetHeight(CONTENT_H - 8)
    if def.art then
        UI.AddTalentArt(s.bg, def.art, def.brightness or 0.6, { left = 0, right = 0, top = 0, bottom = 0 })
    else
        local dim = Tex(s.bg, "BACKGROUND")
        dim:SetAllPoints(s.bg)
        dim:SetTexture(0, 0, 0, 0.75)             -- Blizzard's overlay on the background
    end
    s.bg:Hide()

    -- Pages start 20 px above the content: their y = -34 leaves
    -- a 14 px margin.
    for i = 1, #s.pageNames do
        local page = CreateFrame("Frame", nil, s.bg)
        page:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 20)
        page:SetWidth(CONTENT_W)
        page:SetHeight(CONTENT_H + 20)
        page:Hide()
        s.pages[i] = page
    end

    function s:SetGlow(on)
        on = on and true or false
        self.barButton:SetGlow(on)
        if self.glowing ~= on then
            self.glowing = on
            RefreshGlow()
        end
    end

    function s:SetPageIcon(i, path)
        if self.pageIcons[i] ~= path then
            self.pageIcons[i] = path
            LayoutCategories()
            MarkSelection()
        end
    end

    function s:SetUnavailable(text)
        if self.unavailable ~= text then
            self.unavailable = text
            if current.key == self.key then
                ShowCurrent()
            end
        end
    end

    byKey[s.key] = s
    table.insert(sections, s)
    table.sort(sections, function(a, b)
        if a.tab ~= b.tab then return a.tab < b.tab end
        return a.order < b.order
    end)

    -- Shortcut on the Chaos bar: opens the window here, or closes
    -- it when it is already showing this section.
    s.barButton = UI.AddBarButton(s.tab * 100 + s.order, s.icon, function()
        if s.tooltip then
            s.tooltip()
        else
            GameTooltip:AddLine(s.title, UI.PURPLE[1], UI.PURPLE[2], UI.PURPLE[3])
        end
    end, function()
        if frame:IsShown() and current.key == s.key then
            frame:Hide()
        else
            UI.ShowSection(s.key, 1)
        end
    end)

    if not current.key or (byKey[current.key].tab > s.tab) then
        current.key = s.key
    end
    LayoutCategories()
    return s
end

-- ---------------------------------------------------------
-- Shared state between sections
-- ---------------------------------------------------------

function UI.SetData(key, state)
    UI.data[key] = state
    for _, fn in ipairs(dataListeners) do
        local ok, err = pcall(fn, key, state)
        if not ok then
            DEFAULT_CHAT_FRAME:AddMessage("|cffff4040[Book of Grudges]|r " .. tostring(err))
        end
    end
end

function UI.OnData(fn)
    table.insert(dataListeners, fn)
end

for i, b in ipairs(tabs) do
    b:SetSelected(i == currentTab)
end

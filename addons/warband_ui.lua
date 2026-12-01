-- =========================================================
-- THE WAR TABLE (AIO addon, client side)
--
-- Its own window (the user's choice, 2026-12-01) in ONE look: the
-- Book of Grudges (user, after screenshot 30: the first version mixed
-- achievement parchment, glyph parchment and dark panels, left empty
-- sockets, and put square portraits in round sockets):
--   * Blizzard's achievement frame (wood, metal, header plaque with
--     Plunder, bottom tabs) around ONE dimmed talent painting;
--   * every panel a dark card with a gold edge (ChaosUI.Card, the
--     Call to Arms look); everything square, nothing round;
--   * cutthroats are talent buttons (TalentButtonTemplate: rarity-
--     tinted slot border, level in the rank badge);
--   * rewards are quest-reward slots (ChaosUI.RewardButton).
--
-- Tabs: Missions (offers, the selected mission as a big card with crew
-- seats, chance bar and rewards, missions out) and Cutthroats (roster,
-- recruiting, details). Collecting shows a report card.
--
-- Server: warband/warband.lua (AIO "WarbandUI"). The server decides
-- everything (chance, rewards, levels); this file only shows it.
-- Open: Chaos bar, the War Table page in the Book of Grudges, a Call to
-- Arms card, a "mission complete" toast, /wartable. Nothing opens by
-- itself. Needs addons/_chaos_ui_lib.lua and _chaos_ui_main.lua.
-- =========================================================

local AIO = AIO or require("AIO")

if AIO.AddAddon() then
    return
end

local UI = ChaosUI
local A = "Interface\\AchievementFrame\\"

ChaosWarband = {}
local W = ChaosWarband

local state = nil          -- full state from the server (Update)
local summary = nil        -- light counts (Summary), for the Book
local selectedSlot = nil   -- board slot shown in the mission card
local picked = {}          -- companion ids in the crew seats (1..3)
local preview = nil        -- { chance, why } for the current picks
local received = 0         -- GetTime() of the last Update (for countdowns)

local WIDTH, HEIGHT = 800, 560
local PAGE_W, PAGE_H = WIDTH - 42, HEIGHT - 39
local ART = "RogueCombat"                       -- the window's one painting (TalentTab.dbc)
local PLUNDER_ICON = "Interface\\Icons\\INV_Misc_Coin_17"
local MAP_ICON = "Interface\\Icons\\INV_Misc_Map_01"
local RARITY_NAMES = { "Common", "Rare", "Epic" }
local RARITY_QUALITY = { 2, 3, 4 }              -- item quality colours: green, blue, purple
local RARITY_ART = { "RogueCombat", "RogueAssassination", "RogueSubtlety" }
local TYPE_NAMES = { stealth = "Stealth", heist = "Heist", assault = "Assault", smuggling = "Smuggling",
    assassination = "Assassination" }
local DANGER_TEXT = { [1] = "|cffff8040Dangerous|r", [2] = "|cffff2020Deadly|r" }
local MARKS_ICON = "Interface\\Icons\\Spell_Shadow_DeathPact"
local LOOT_ICON = "Interface\\Icons\\INV_Misc_Bag_10_Black"

local function TypeName(t)
    return TYPE_NAMES[t] or "Job"
end
-- Mission banners: rogue/hunter/warrior/warlock/DK paintings (TalentTab.dbc).
local MISSION_ART = { "RogueCombat", "RogueAssassination", "RogueSubtlety", "HunterSurvival",
    "HunterMarksmanship", "WarriorArms", "WarriorFury", "WarlockDestruction", "DeathKnightUnholy" }

local function MissionArt(templateId)
    return MISSION_ART[((tonumber(templateId) or 1) - 1) % #MISSION_ART + 1]
end

local function RarityColor(r)
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[RARITY_QUALITY[r] or 2]
    if c then return c.r, c.g, c.b end
    return 0.12, 1, 0
end

local function RarityHex(r)
    local cr, cg, cb = RarityColor(r)
    return string.format("|cff%02x%02x%02x", cr * 255, cg * 255, cb * 255)
end

local function Tex(parent, layer, file, w, h)
    local t = parent:CreateTexture(nil, layer)
    if file then t:SetTexture(file) end
    if w then t:SetWidth(w) end
    if h then t:SetHeight(h) end
    return t
end

local function Font(parent, font, r, g, b)
    local fs = parent:CreateFontString(nil, "OVERLAY", font)
    fs:SetJustifyH("LEFT")
    if r then fs:SetTextColor(r, g, b) end
    return fs
end

-- "1 h", "2 h 30 m", "30 min"
local function Duration(s)
    s = math.max(0, math.floor(s or 0))
    local h, m = math.floor(s / 3600), math.floor(s % 3600 / 60)
    if h > 0 then
        return m > 0 and (h .. " h " .. m .. " m") or (h .. " h")
    end
    return math.max(1, m) .. " min"
end

local function Seconds(s)
    -- time left now, counted on the client since the last Update
    return math.max(0, (s or 0) - (GetTime() - received))
end

local function CompanionById(id)
    if not state then return nil end
    for _, c in ipairs(state.companions or {}) do
        if c.id == id then return c end
    end
    return nil
end

local function OfferBySlot(slot)
    if not state then return nil end
    for _, o in ipairs(state.board or {}) do
        if o.slot == slot then return o end
    end
    return nil
end

local function MissionById(id)
    if not state then return nil end
    for _, m in ipairs(state.missions or {}) do
        if m.id == id then return m end
    end
    return nil
end

local function Send(name, ...)
    AIO.Handle("WarbandUI", name, ...)
end

-- A dark card without a banner (ChaosUI.Card's own backdrop).
local function DarkPanel(parent, x, y, w, h)
    local p = CreateFrame("Frame", nil, parent)
    p:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    p:SetWidth(w)
    p:SetHeight(h)
    p:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    p:SetBackdropColor(0.05, 0.04, 0.03, 0.88)
    p:SetBackdropBorderColor(1, 0.82, 0, 0.6)
    return p
end

-- A small gold heading with a thin gold line under it.
local function Heading(parent, text, x, y, width)
    local fs = Font(parent, "GameFontNormal")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    fs:SetText(text)
    local line = Tex(parent, "ARTWORK")
    line:SetTexture(1, 0.82, 0, 0.25)
    line:SetHeight(1)
    line:SetWidth(width)
    line:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -3)
    fs.line = line
    return fs
end

-- Plunder as a quest-reward slot (ChaosUI.RewardButton has gold,
-- honor and items; Plunder is ours).
local function SetPlunder(b, amount)
    b.itemEntry, b.tip = nil, UI.FormatNumber(amount) .. " Plunder, for your War Table"
    b.iconTex:SetTexture(PLUNDER_ICON)
    b.name:SetText(UI.FormatNumber(amount) .. " Plunder")
    b.name:SetTextColor(1, 0.82, 0)
    b.count:SetText("")
    b:Show()
end

-- ---------------------------------------------------------
-- A cutthroat as a talent button (TalentButtonTemplate):
-- 37 px icon, 64 px slot border tinted by rarity, level in the rank
-- badge. Busy ones are grey with their time left under them.
-- ---------------------------------------------------------

local function CompanionButton(parent, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(37)
    b:SetHeight(37)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.slot = Tex(b, "BACKGROUND", "Interface\\Buttons\\UI-EmptySlot-White", 64, 64)
    b.slot:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.icon = Tex(b, "BORDER")
    b.icon:SetAllPoints(b)
    b.rankBorder = Tex(b, "OVERLAY", "Interface\\TalentFrame\\TalentFrame-RankBorder", 32, 32)
    b.rankBorder:SetPoint("CENTER", b, "BOTTOMRIGHT", 0, 0)
    b.rank = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.rank:SetPoint("CENTER", b.rankBorder, "CENTER", 0, 0)
    b.timer = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.timer:SetPoint("TOP", b, "BOTTOM", 0, -6)
    b.check = Tex(b, "OVERLAY", "Interface\\Buttons\\CheckButtonHilight")
    b.check:SetAllPoints(b)
    b.check:SetBlendMode("ADD")
    b.check:Hide()
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

    function b:Set(c)
        self.companion = c
        if not c then
            self:Hide()
            return
        end
        self.icon:SetTexture(c.icon)
        self.slot:SetVertexColor(RarityColor(c.rarity))
        self.rank:SetText(c.level)
        local busy = c.status ~= "idle"
        local hurt = c.status == "infirmary"
        self.icon:SetDesaturated(busy)
        local v = busy and 0.55 or 1
        if hurt then
            self.icon:SetVertexColor(0.9, 0.35, 0.35)
        else
            self.icon:SetVertexColor(v, v, v)
        end
        self.timer:SetText("")
        if hurt then
            local left = Seconds(c.healsIn)
            self.timer:SetText(left <= 0 and "|cff40ff40fit|r" or ("|cffff4040+" .. Duration(left) .. "|r"))
        elseif busy then
            local m = MissionById(c.missionId)
            if m then
                local left = Seconds(m.endsIn)
                self.timer:SetText(left <= 0 and "|cff40ff40back|r" or ("|cffaaaaaa" .. Duration(left) .. "|r"))
            end
        end
        self:Show()
    end

    b:SetScript("OnEnter", function(self)
        local c = self.companion
        if not c then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(RarityHex(c.rarity) .. c.name .. "|r")
        GameTooltip:AddLine(RARITY_NAMES[c.rarity] .. " cutthroat, level " .. c.level, 1, 1, 1)
        GameTooltip:AddLine(TypeName(c.specialty) .. " specialist: +" .. (state and state.specialtyBonus or 15)
            .. "% on " .. TypeName(c.specialty) .. " missions", 0.5, 1, 0.5)
        if c.level >= (state and state.maxLevel or 20) then
            GameTooltip:AddLine("Fully trained", 0.6, 0.6, 0.6)
        else
            GameTooltip:AddLine(string.format("XP: %d / %d", c.xp, c.xpNeeded), 0.8, 0.8, 0.8)
        end
        if c.status == "infirmary" then
            GameTooltip:AddLine("Left for dead: in the Infirmary for " .. Duration(Seconds(c.healsIn)) .. ".", 1, 0.3, 0.3)
            GameTooltip:AddLine("Heal now for " .. (c.healCost or 0) .. " Plunder on the Cutthroats tab.", 1, 0.82, 0)
        elseif c.status ~= "idle" then
            local m = MissionById(c.missionId)
            GameTooltip:AddLine("On a mission" .. (m and (": " .. m.name) or ""), 1, 0.3, 0.3)
        end
        if c.flavour and c.flavour ~= "" then
            GameTooltip:AddLine('"' .. c.flavour .. '"', 1, 0.82, 0, true)
        end
        if self.hint then GameTooltip:AddLine(self.hint, 0.5, 0.8, 1, true) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self, button) if onClick then onClick(self, button) end end)
    return b
end

-- ---------------------------------------------------------
-- The window: Blizzard's achievement frame around one painting
-- ---------------------------------------------------------

local frame, pages, tabs, headerPlunder
local Refresh, RefreshMissions, RefreshCompanions, ShowReport   -- forward
local built = false

local function BuildFrame()
    frame = CreateFrame("Frame", "ChaosWarbandFrame", UIParent)
    frame:SetWidth(WIDTH)
    frame:SetHeight(HEIGHT)
    frame:SetPoint("TOP", UIParent, "TOP", 0, -96)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        UI.SnapAllButtons()
    end)
    frame:SetBackdrop({
        edgeFile = A .. "UI-Achievement-WoodBorder", tile = true, tileSize = 32, edgeSize = 64,
        insets = { left = 5, right = 5, top = 5, bottom = 5 },
    })
    AIO.SavePosition(frame, true)
    tinsert(UISpecialFrames, "ChaosWarbandFrame")

    -- One painting behind everything, dimmed like the Book's sections.
    local art = CreateFrame("Frame", nil, frame)
    art:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -16)
    art:SetWidth(WIDTH - 32)
    art:SetHeight(HEIGHT - 32)
    art:SetFrameLevel(frame:GetFrameLevel())
    UI.AddTalentArt(art, ART, 0.6, { left = 0, right = 0, top = 0, bottom = 0 })
    local dim = Tex(art, "BORDER")
    dim:SetAllPoints(art)
    dim:SetTexture(0, 0, 0, 0.55)

    local t = Tex(frame, "ARTWORK", A .. "UI-Achievement-MetalBorder-Left", 16, HEIGHT - 64)
    t:SetPoint("LEFT", frame, "LEFT", 14, 0)
    t:SetTexCoord(0, 1, 0, 0.87)
    t = Tex(frame, "ARTWORK", A .. "UI-Achievement-MetalBorder-Left", 16, HEIGHT - 64)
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

    -- Header plaque; Plunder sits where the achievement points are.
    local header = CreateFrame("Frame", nil, frame)
    header:SetWidth(726)
    header:SetHeight(106)
    header:SetPoint("BOTTOM", frame, "TOP", 0, -39)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() frame:StartMoving() end)
    header:SetScript("OnDragStop", function() frame:StopMovingOrSizing() UI.SnapAllButtons() end)
    local hl = Tex(header, "BACKGROUND", A .. "UI-Achievement-Header", 512, 106)
    hl:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", 0, 0)
    hl:SetTexCoord(0, 1, 0, 0.4140625)
    local hr = Tex(header, "BACKGROUND", A .. "UI-Achievement-Header", 215, 100)
    hr:SetPoint("BOTTOMLEFT", hl, "BOTTOMRIGHT", 0, -6)
    hr:SetTexCoord(0, 0.419921875, 0.4140625, 0.8046875)
    local pointBorder = Tex(header, "BORDER", A .. "UI-Achievement-Header", 133, 39)
    pointBorder:SetPoint("BOTTOM", header, "BOTTOM", 20, 16)
    pointBorder:SetTexCoord(0.419921875, 0.6796875, 0.4140625, 0.56640625)
    local title = header:CreateFontString(nil, "BORDER", "GameFontNormal")
    title:SetPoint("TOP", pointBorder, "TOP", 0, 7)
    title:SetText("The War Table")
    headerPlunder = header:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    headerPlunder:SetPoint("TOP", pointBorder, "TOP", -8, -13)
    local coin = Tex(header, "ARTWORK", PLUNDER_ICON, 16, 16)
    coin:SetPoint("LEFT", headerPlunder, "RIGHT", 4, 0)
    coin:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local plunderHover = CreateFrame("Frame", nil, header)
    plunderHover:SetAllPoints(pointBorder)
    plunderHover:EnableMouse(true)
    plunderHover:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Plunder", 1, 0.82, 0)
        GameTooltip:AddLine("Your share of everything your cutthroats steal. Buys extra offers now, more later.",
            1, 1, 1, true)
        GameTooltip:Show()
    end)
    plunderHover:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 3, 4)
    close:SetScript("OnClick", function() frame:Hide() end)

    pages = {}
    for i = 1, 2 do
        local p = CreateFrame("Frame", nil, frame)
        p:SetPoint("TOPLEFT", frame, "TOPLEFT", 21, -19)
        p:SetWidth(PAGE_W)
        p:SetHeight(PAGE_H)
        p:Hide()
        pages[i] = p
    end

    -- Bottom tabs (AchievementFrameTabButtonTemplate, as the Book).
    tabs = {}
    local function TabPiece(b, l, r, w, h)
        local p = Tex(b, "BACKGROUND", A .. "UI-Achievement-Header", w, h)
        p:SetTexCoord(l, r, 0.76953125, 1.0)
        return p
    end
    for i, name in ipairs({ "Missions", "Cutthroats" }) do
        local b = CreateFrame("Button", "ChaosWarbandTab" .. i, frame)
        b:SetHeight(32)
        b.left = TabPiece(b, 0.47265625, 0.513671875, 21, 49)
        b.left:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
        b.middle = TabPiece(b, 0.513671875, 0.685546875, 88, 49)
        b.middle:SetPoint("LEFT", b.left, "RIGHT", 0, 0)
        b.right = TabPiece(b, 0.685546875, 0.720703125, 18, 49)
        b.right:SetPoint("LEFT", b.middle, "RIGHT", 0, 0)
        for _, p in ipairs({ b.left, b.middle, b.right }) do p:SetVertexColor(0.6, 0.6, 0.6) end
        b.leftSel = TabPiece(b, 0.47265625, 0.513671875, 21, 59)
        b.leftSel:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 2)
        b.middleSel = TabPiece(b, 0.513671875, 0.685546875, 88, 59)
        b.middleSel:SetPoint("LEFT", b.leftSel, "RIGHT", 0, 0)
        b.rightSel = TabPiece(b, 0.685546875, 0.720703125, 18, 59)
        b.rightSel:SetPoint("LEFT", b.middleSel, "RIGHT", 0, 0)
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        b.text:SetPoint("CENTER", b, "CENTER", 0, -3)
        b.text:SetText(name)
        b:SetWidth(127)
        if i == 1 then
            b:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 11, -30)
        else
            b:SetPoint("LEFT", tabs[i - 1], "RIGHT", -5, 0)
        end
        b:SetScript("OnClick", function() PlaySound("igCharacterInfoTab") W.SelectTab(i) end)
        function b:SetSelected(on)
            for _, p in ipairs({ self.left, self.middle, self.right }) do if on then p:Hide() else p:Show() end end
            for _, p in ipairs({ self.leftSel, self.middleSel, self.rightSel }) do if on then p:Show() else p:Hide() end end
            self.text:SetFontObject(on and "GameFontHighlightSmall" or "GameFontNormalSmall")
            self.text:SetPoint("CENTER", self, "CENTER", 0, on and -5 or -3)
        end
        tabs[i] = b
    end

    frame:SetScript("OnShow", function()
        PlaySound("AchievementMenuOpen")
        if W.section and W.section.barButton then W.section.barButton:SetActive(true) end
    end)
    frame:SetScript("OnHide", function()
        PlaySound("AchievementMenuClose")
        if W.section and W.section.barButton then W.section.barButton:SetActive(false) end
    end)
    frame:Hide()
end

function W.SelectTab(i)
    for k, p in ipairs(pages) do
        if k == i then p:Show() else p:Hide() end
        tabs[k]:SetSelected(k == i)
    end
    W.tab = i
    if Refresh then Refresh() end
end

-- ---------------------------------------------------------
-- Missions tab
--   left:   offers (5 rows) and your crew (talent buttons)
--   right:  the selected mission as a big card: crew seats, chance
--           bar, rewards, Send
--   bottom: missions out (only real ones; a line when none)
-- ---------------------------------------------------------

local LEFT_X, LEFT_W = 4, 300
local RIGHT_X = LEFT_X + LEFT_W + 8
local RIGHT_W = PAGE_W - RIGHT_X - 4
local OUT_H = 74
local TOP_H = PAGE_H - 8 - OUT_H - 6

local rows, crewButtons, outCards = {}, {}, {}
local missionCard, crewSlots, chanceBar, chanceLabel, rewardButtons = nil, {}, nil, nil, {}
local rerollButton, crewTitle, crewMore, outTitle, outNone, offersTitle
local sectionLabels = {}

local function PickedList()
    local list = {}
    for i = 1, 3 do
        if picked[i] then table.insert(list, picked[i]) end
    end
    return list
end

local function AskPreview()
    preview = nil
    local list = PickedList()
    if selectedSlot and #list > 0 then
        Send("Preview", selectedSlot, list)
    end
end

local function SelectOffer(slot)
    if selectedSlot ~= slot then
        selectedSlot = slot
        picked = {}
        preview = nil
        PlaySound("igQuestListSelect")
    end
    RefreshMissions()
end

local function IsPicked(id)
    for i = 1, 3 do
        if picked[i] == id then return i end
    end
    return nil
end

local function TogglePick(c)
    if state and (state.sentToday or 0) >= (state.dailyMissions or 10) then
        UIErrorsFrame:AddMessage("Your crew is done for today.", 1, 0.1, 0.1)
        return
    end
    local offer = selectedSlot and OfferBySlot(selectedSlot)
    if not offer or offer.taken then
        UIErrorsFrame:AddMessage("Pick a mission first.", 1, 0.1, 0.1)
        return
    end
    local at = IsPicked(c.id)
    if at then
        picked[at] = nil
        PlaySound("igMainMenuOptionCheckBoxOff")
    else
        if c.status == "infirmary" then
            UIErrorsFrame:AddMessage(c.name .. " is in the Infirmary.", 1, 0.1, 0.1)
            return
        end
        if c.status ~= "idle" then
            UIErrorsFrame:AddMessage(c.name .. " is busy.", 1, 0.1, 0.1)
            return
        end
        local seated = false
        for i = 1, offer.slots do
            if not picked[i] then
                picked[i] = c.id
                seated = true
                break
            end
        end
        if not seated then
            UIErrorsFrame:AddMessage(offer.name .. " takes " .. offer.slots .. " at most.", 1, 0.1, 0.1)
            return
        end
        PlaySound("igMainMenuOptionCheckBoxOn")
    end
    AskPreview()
    RefreshMissions()
end

-- The first offer not sent yet (so the big card is never empty).
local function FirstOpenOffer()
    for _, o in ipairs(state.board or {}) do
        if not o.taken then return o.slot end
    end
    return nil
end

local function BuildMissions(p)
    -- Offers.
    local OFFERS_H = 34 + 5 * 50 + 4
    local offers = DarkPanel(p, LEFT_X, -4, LEFT_W, OFFERS_H)
    offersTitle = Heading(offers, "Today's offers", 12, -10, LEFT_W - 24)
    rerollButton = UI.Button(offers, "New offers", 112, function()
        Send("Reroll")
        PlaySound("igMainMenuOptionCheckBoxOn")
    end)
    rerollButton:SetPoint("TOPRIGHT", offers, "TOPRIGHT", -8, -6)
    rerollButton:SetScript("OnEnter", function(self)
        if not state then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("New offers", 1, 0.82, 0)
        GameTooltip:AddLine("Replaces every offer you haven't sent.", 1, 1, 1, true)
        if state.rerollsLeft > 0 then
            GameTooltip:AddLine("Free: " .. state.rerollsLeft .. " left today.", 0.5, 1, 0.5)
        else
            GameTooltip:AddLine("Costs " .. state.rerollPrice .. " Plunder.", 1, 0.82, 0)
        end
        GameTooltip:AddLine(string.format("Sent today: %d of %d. Collecting a mission puts a new offer in its place "
            .. "until then.", state.sentToday or 0, state.dailyMissions or 10), 0.7, 0.7, 0.7, true)
        GameTooltip:AddLine("A new board in " .. Duration(Seconds(state.resetIn)) .. ".", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    rerollButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    for i = 1, 5 do
        local r = CreateFrame("Button", nil, offers)
        r:SetPoint("TOPLEFT", offers, "TOPLEFT", 7, -34 - (i - 1) * 50)
        r:SetWidth(LEFT_W - 14)
        r:SetHeight(48)
        r:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        r:SetBackdropColor(0.1, 0.08, 0.05, 0.9)
        r.iconFrame = UI.Icon(r, 36, nil)
        r.iconFrame:SetPoint("LEFT", r, "LEFT", 7, 0)
        r.title = Font(r, "GameFontNormal")
        r.title:SetPoint("TOPLEFT", r, "TOPLEFT", 52, -8)
        r.title:SetWidth(LEFT_W - 14 - 52 - 44)
        r.lvl = Font(r, "GameFontNormalSmall")
        r.lvl:SetPoint("TOPRIGHT", r, "TOPRIGHT", -9, -10)
        r.lvl:SetJustifyH("RIGHT")
        r.info = Font(r, "GameFontHighlightSmall", 0.8, 0.8, 0.8)
        r.info:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -4)
        r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        r:SetScript("OnClick", function(self)
            if self.offer then SelectOffer(self.offer.slot) end
        end)
        r:SetScript("OnEnter", function(self)
            local o = self.offer
            if not o then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(o.name, 1, 0.82, 0)
            GameTooltip:AddLine(o.text, 1, 1, 1, true)
            if o.missionStatus == "collected" then
                GameTooltip:AddLine(o.success and "Done: it worked." or "Done: it failed.", 0.6, 0.6, 0.6)
            elseif o.taken then
                GameTooltip:AddLine("Sent. See Out on missions.", 1, 0.3, 0.3)
            end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        rows[i] = r
    end

    -- Your crew: everyone (idle first), click to seat.
    local crewY = -4 - OFFERS_H - 6
    local crew = DarkPanel(p, LEFT_X, crewY, LEFT_W, TOP_H - OFFERS_H - 6)
    crewTitle = Heading(crew, "Your crew", 12, -10, LEFT_W - 24)
    crewMore = Font(crew, "GameFontHighlightSmall", 0.7, 0.7, 0.7)
    crewMore:SetPoint("TOPRIGHT", crew, "TOPRIGHT", -12, -11)
    crewMore:SetJustifyH("RIGHT")
    for i = 1, 12 do
        local col, row = (i - 1) % 6, math.floor((i - 1) / 6)
        local b = CompanionButton(crew, function(self) if self.companion then TogglePick(self.companion) end end)
        b:SetPoint("TOPLEFT", crew, "TOPLEFT", 16 + col * 47, -30 - row * 50)
        b.hint = "Click: seat on the mission / stand up."
        crewButtons[i] = b
    end

    -- The selected mission: a big Call to Arms card.
    missionCard = UI.Card(p, RIGHT_X, -4, RIGHT_W, TOP_H, 104, true)
    missionCard.descLines = 2
    local cx = 16
    local y0 = -(4 + 104 + 7 + 2 * 13 + 10)          -- under the banner and two lines of text
    sectionLabels.crew = Heading(missionCard, "Crew", cx, y0, RIGHT_W - 2 * cx)
    for i = 1, 3 do
        local s = CompanionButton(missionCard, function(self)
            if picked[i] then
                picked[i] = nil
                PlaySound("igMainMenuOptionCheckBoxOff")
                AskPreview()
                RefreshMissions()
            end
        end)
        s:SetPoint("TOPLEFT", missionCard, "TOPLEFT", cx + 8 + (i - 1) * 135, y0 - 26)
        s.nameText = Font(missionCard, "GameFontHighlightSmall")
        s.nameText:SetPoint("LEFT", s, "RIGHT", 14, 0)
        s.nameText:SetWidth(85)
        s.emptySlot = Tex(missionCard, "BACKGROUND", "Interface\\Buttons\\UI-EmptySlot-Disabled", 64, 64)
        s.emptySlot:SetPoint("CENTER", s, "CENTER", 0, 0)
        s.empty = Font(missionCard, "GameFontDisableLarge")
        s.empty:SetPoint("CENTER", s, "CENTER", 0, 0)
        s.empty:SetJustifyH("CENTER")
        s.empty:SetText("+")
        s.emptyHover = CreateFrame("Frame", nil, missionCard)
        s.emptyHover:SetAllPoints(s)
        s.emptyHover:EnableMouse(true)
        s.emptyHover:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine("An empty seat", 1, 0.82, 0)
            GameTooltip:AddLine("Click a cutthroat in Your crew to seat them here.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        s.emptyHover:SetScript("OnLeave", function() GameTooltip:Hide() end)
        s.hint = "Click: stand up."
        crewSlots[i] = s
    end

    local y1 = y0 - 26 - 37 - 18
    sectionLabels.chance = Heading(missionCard, "Chance of success", cx, y1, RIGHT_W - 2 * cx)
    chanceBar = UI.ProgressBar(missionCard, cx + 4, y1 - 24, RIGHT_W - 2 * cx - 8, 18)
    chanceLabel = chanceBar.text
    missionCard.danger = Font(missionCard, "GameFontHighlightSmall")
    missionCard.danger:SetPoint("TOPLEFT", missionCard, "TOPLEFT", cx + 4, y1 - 46)
    missionCard.danger:SetWidth(RIGHT_W - 2 * cx - 8)

    -- Shown instead of the seats when no offer is open: today's haul.
    sectionLabels.haul = Heading(missionCard, "Today's haul", cx, y0, RIGHT_W - 2 * cx)
    missionCard.haul = Font(missionCard, "GameFontHighlight")
    missionCard.haul:SetPoint("TOPLEFT", missionCard, "TOPLEFT", cx + 4, y0 - 26)
    missionCard.haul:SetWidth(RIGHT_W - 2 * cx - 8)
    missionCard.haul:SetJustifyV("TOP")
    missionCard.haul:SetHeight(60)

    local y2 = y1 - 64
    sectionLabels.rewards = Heading(missionCard, "Rewards on success", cx, y2, RIGHT_W - 2 * cx)
    -- 8 quest-reward slots, 4 x 2, at 0.9 scale (offsets are in the
    -- slot's own scale, so divided by it).
    local RS = 0.9
    for i = 1, 8 do
        local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
        local b = UI.RewardButton(missionCard, true)
        b:SetScale(RS)
        b:SetPoint("TOPLEFT", missionCard, "TOPLEFT", (cx + 4 + col * 104) / RS, (y2 - 22 - row * 32) / RS)
        rewardButtons[i] = b
    end

    -- Missions out.
    local out = DarkPanel(p, LEFT_X, -(PAGE_H - OUT_H - 4), PAGE_W - 8, OUT_H)
    outTitle = Font(out, "GameFontNormalSmall")
    outTitle:SetPoint("TOPLEFT", out, "TOPLEFT", 12, -8)
    outNone = Font(out, "GameFontHighlightSmall", 0.75, 0.75, 0.75)
    outNone:SetPoint("CENTER", out, "CENTER", 0, -6)
    local cw = (PAGE_W - 8 - 24 - 2 * 10) / 3
    for i = 1, 3 do
        local d = CreateFrame("Frame", nil, out)
        d:SetPoint("TOPLEFT", out, "TOPLEFT", 12 + (i - 1) * (cw + 10), -22)
        d:SetWidth(cw)
        d:SetHeight(44)
        d.iconFrame = UI.Icon(d, 38, nil)
        d.iconFrame:SetPoint("LEFT", d, "LEFT", 0, 0)
        d.title = Font(d, "GameFontNormalSmall")
        d.title:SetPoint("TOPLEFT", d, "TOPLEFT", 46, -3)
        d.title:SetWidth(cw - 46)
        d.bar = UI.ProgressBar(d, 48, -22, cw - 54, 14)
        d.bar:SetStatusBarColor(0.8, 0.6, 0.1)
        d.collect = UI.Button(d, "Collect", cw - 50, function(self)
            local m = self:GetParent().mission
            if m then Send("Collect", m.id) PlaySound("igQuestListComplete") end
        end)
        d.collect:SetPoint("TOPLEFT", d, "TOPLEFT", 46, -19)
        d:EnableMouse(true)
        d:SetScript("OnEnter", function(self)
            local m = self.mission
            if not m then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(m.name, 1, 0.82, 0)
            GameTooltip:AddLine("Chance: " .. m.chance .. "%", 1, 1, 1)
            for _, id in ipairs(m.companions or {}) do
                local c = CompanionById(id)
                if c then GameTooltip:AddLine(RarityHex(c.rarity) .. c.name .. "|r, level " .. c.level) end
            end
            GameTooltip:Show()
        end)
        d:SetScript("OnLeave", function() GameTooltip:Hide() end)
        outCards[i] = d
    end

    local tick = 0
    p:SetScript("OnUpdate", function(self, e)
        tick = tick + e
        if tick < 1 then return end
        tick = 0
        W.UpdateTimers()
    end)
end

local function ChanceColor(c)
    if c >= 75 then return 0.15, 0.8, 0.15 end
    if c >= 45 then return 0.9, 0.7, 0.1 end
    return 0.8, 0.15, 0.15
end

function W.UpdateTimers()
    if not state or not outCards[1] then return end
    for i = 1, 3 do
        local d = outCards[i]
        local m = d.mission
        if m and d:IsShown() then
            local left = Seconds(m.endsIn)
            if left <= 0 then
                d.bar:Hide()
                d.collect:Show()
            else
                d.collect:Hide()
                d.bar:Show()
                local dur = math.max(1, m.duration or 1)
                d.bar:SetMinMaxValues(0, dur)
                d.bar:SetValue(dur - left)
                d.bar.text:SetText(UI.FormatTime(left))
            end
        end
    end
end

local function RefreshOut()
    local n = #state.missions
    outTitle:SetText(string.format("Out on missions  |cffffffff%d / %d|r", n, state.maxRunning or 3))
    if n == 0 then
        outNone:SetText("Nobody is out. Idle cutthroats steal from you; send them to steal from someone else.")
        outNone:Show()
    else
        outNone:Hide()
    end
    for i = 1, 3 do
        local d, m = outCards[i], state.missions[i]
        d.mission = m
        if m then
            d.iconFrame.icon:SetTexture(m.icon)
            d.title:SetText(m.name .. "  |cffffffff" .. m.chance .. "%|r")
            d:Show()
        else
            d:Hide()
        end
    end
    W.UpdateTimers()
end

local function RefreshOffers()
    local sent, cap = state.sentToday or 0, state.dailyMissions or 10
    for i = 1, 5 do
        local r, o = rows[i], state.board[i]
        r.offer = o
        if o then
            r.iconFrame.icon:SetTexture(o.icon)
            r.iconFrame.icon:SetDesaturated(o.taken)
            r.title:SetText(o.name)
            r.lvl:SetText((o.rare and "|cffff8000Rare|r  " or "") .. "Lv " .. o.level)
            if o.taken then
                -- What became of it: out, back (collect), or done.
                r.title:SetTextColor(0.55, 0.55, 0.55)
                local m = o.missionId and MissionById(o.missionId)
                if o.missionStatus == "collected" then
                    r.info:SetText(o.success and "|cff40ff40Done - success|r" or "|cff999999Done - failed|r")
                elseif o.missionStatus == "ready" or (m and Seconds(m.endsIn) <= 0) then
                    r.info:SetText("|cff40ff40Back - collect below|r")
                else
                    r.info:SetText("|cffff4040Under way|r" .. (m and ("  |cffaaaaaa" .. Duration(Seconds(m.endsIn))
                        .. " left|r") or ""))
                end
            elseif sent >= cap then
                r.title:SetTextColor(0.55, 0.55, 0.55)
                r.info:SetText("|cff999999Daily limit reached|r")
            else
                r.title:SetTextColor(1, 0.82, 0)
                r.info:SetText(string.format("%s  -  %s  -  %d %s%s", TypeName(o.type), Duration(o.duration), o.slots,
                    o.slots == 1 and "seat" or "seats", DANGER_TEXT[o.danger] and ("  " .. DANGER_TEXT[o.danger]) or ""))
            end
            if o.slot == selectedSlot then
                r:SetBackdropBorderColor(1, 0.85, 0.2, 1)
                r:SetBackdropColor(0.25, 0.18, 0.05, 0.95)
            elseif o.rare and not o.taken then
                r:SetBackdropBorderColor(1, 0.5, 0, 0.9)
                r:SetBackdropColor(0.16, 0.1, 0.03, 0.92)
            else
                r:SetBackdropBorderColor(0.5, 0.5, 0.5, 0.8)
                r:SetBackdropColor(0.1, 0.08, 0.05, 0.9)
            end
            r:Show()
        else
            r:Hide()
        end
    end
    offersTitle:SetText(string.format("Today's offers  %s%d/%d|r", sent >= cap and "|cffff4040" or "|cffaaaaaa",
        sent, cap))
    if state.rerollsLeft > 0 then
        rerollButton:SetText("New offers")
    else
        rerollButton:SetText("New (" .. state.rerollPrice .. ")")
    end
end

local function RefreshCrew()
    local idle, busy = {}, {}
    for _, c in ipairs(state.companions) do
        table.insert(c.status == "idle" and idle or busy, c)
    end
    local list = {}
    for _, c in ipairs(idle) do table.insert(list, c) end
    for _, c in ipairs(busy) do table.insert(list, c) end
    crewTitle:SetText(string.format("Your crew  |cffffffff%d idle|r", #idle))
    crewMore:SetText(#list > 12 and ("+" .. (#list - 12) .. " more") or "")
    for i = 1, 12 do
        local b = crewButtons[i]
        b:Set(list[i])
        if list[i] and IsPicked(list[i].id) then b.check:Show() else b.check:Hide() end
    end
end

local function HideSeat(s)
    s:Hide()
    s.nameText:SetText("")
    s.empty:Hide()
    s.emptySlot:Hide()
    s.emptyHover:Hide()
end

local function RefreshMissionCard()
    local offer = selectedSlot and OfferBySlot(selectedSlot)
    local capped = (state.sentToday or 0) >= (state.dailyMissions or 10)
    local seatsShown = offer and not offer.taken and not capped
    for _, k in ipairs({ "crew", "chance", "rewards" }) do
        if seatsShown then
            sectionLabels[k]:Show() sectionLabels[k].line:Show()
        else
            sectionLabels[k]:Hide() sectionLabels[k].line:Hide()
        end
    end
    if seatsShown then
        sectionLabels.haul:Hide() sectionLabels.haul.line:Hide() missionCard.haul:Hide()
        sectionLabels.rewards:SetText("Rewards on success")
    else
        -- Today's haul fills the card: counts, then Plunder and gold
        -- earned as reward slots.
        local h = state.today or {}
        sectionLabels.haul:Show() sectionLabels.haul.line:Show() missionCard.haul:Show()
        missionCard.haul:SetText(string.format(
            "Missions sent: |cffffffff%d|r of %d\n"
            .. "Came back with the goods: |cff40ff40%d|r     Came back empty: |cffff4040%d|r",
            h.sent or 0, state.dailyMissions or 10, h.success or 0, h.failed or 0))
        sectionLabels.rewards:SetText("Earned today")
        sectionLabels.rewards:Show() sectionLabels.rewards.line:Show()
        chanceBar:Hide()
        missionCard.danger:SetText("")
        for i = 1, 3 do HideSeat(crewSlots[i]) end
        for _, b in ipairs(rewardButtons) do b:Hide() end
        SetPlunder(rewardButtons[1], h.plunder or 0)
        rewardButtons[2]:SetGold(h.gold or 0)
        if (state.sentToday or 0) >= (state.dailyMissions or 10) then
            missionCard:Set({
                painting = ART, icon = MAP_ICON, kicker = "THE WAR TABLE",
                title = "Done for today",
                desc = string.format("Your crew went out %d times today and is now drinking the profits. A new "
                    .. "board comes in %s.", state.dailyMissions or 10, Duration(Seconds(state.resetIn))),
                descLines = 3,
                buttons = {},
            })
            return
        end
        missionCard:Set({
            painting = ART, icon = MAP_ICON, kicker = "THE WAR TABLE",
            title = "Every offer is out",
            desc = "Your crew took every job on the board. A new board comes in "
                .. Duration(Seconds(state.resetIn)) .. ", or buy new offers now.",
            descLines = 3,
            buttons = { { "New offers", function() Send("Reroll") end } },
        })
        return
    end

    local list = PickedList()
    local chance = preview and preview.chance
    missionCard:Set({
        painting = MissionArt(offer.templateId),
        icon = offer.icon,
        kicker = (offer.rare and "RARE " or "") .. "LEVEL " .. offer.level .. " " .. string.upper(TypeName(offer.type))
            .. (offer.danger == 2 and "  -  DEADLY" or (offer.danger == 1 and "  -  DANGEROUS" or "")),
        chip = Duration(offer.duration),
        urgent = offer.danger == 2,
        gold = offer.rare and offer.danger ~= 2,
        title = offer.name,
        desc = offer.text,
        buttons = { { "Send them", function()
            local ids = PickedList()
            if selectedSlot and #ids > 0 then
                Send("Start", selectedSlot, ids)
                PlaySound("ReadyCheck")
            end
        end } },
    })
    local send = missionCard.buttons[1]
    if #list > 0 and chance then send:Enable() else send:Disable() end

    -- Crew seats: as many as the mission takes.
    for i = 1, 3 do
        local s = crewSlots[i]
        if i > offer.slots then
            HideSeat(s)
        else
            local c = picked[i] and CompanionById(picked[i])
            if c then
                s:Set(c)
                local match = c.specialty == offer.type
                s.nameText:SetText(RarityHex(c.rarity) .. c.name .. "|r\n|cffaaaaaaLevel " .. c.level .. "|r"
                    .. (match and ("  |cff40ff40+" .. (state.specialtyBonus or 15) .. "%|r") or ""))
                s.empty:Hide() s.emptySlot:Hide() s.emptyHover:Hide()
            else
                s:Set(nil)
                s.nameText:SetText("|cff808080Empty seat|r")
                s.empty:Show() s.emptySlot:Show() s.emptyHover:Show()
            end
        end
    end

    -- Chance (from the server).
    chanceBar:Show()
    chanceBar:SetMinMaxValues(0, 100)
    if #list == 0 then
        chanceBar:SetValue(0)
        chanceLabel:SetText("Seat a cutthroat from Your crew")
    elseif chance then
        chanceBar:SetValue(chance)
        chanceBar:SetStatusBarColor(ChanceColor(chance))
        chanceLabel:SetText(chance .. "%")
    else
        chanceBar:SetValue(0)
        chanceLabel:SetText(preview and preview.why or "...")
    end

    -- What a failure costs.
    local inj = state.injury and state.injury[offer.danger]
    if offer.danger == 2 and inj then
        missionCard.danger:SetText(string.format("|cffff4040Deadly:|r a failure leaves everyone for dead (Infirmary "
            .. "%d h); even a success hurts each with %d%%.", inj.hours, state.injury.deadlySuccess or 0))
    elseif offer.danger == 1 and inj then
        missionCard.danger:SetText(string.format("|cffff8040Dangerous:|r on a failure each cutthroat has a %d%% "
            .. "chance to land in the Infirmary for %d h.", inj.chance, inj.hours))
    else
        missionCard.danger:SetText("|cff808080Safe: nobody gets hurt, whatever happens.|r")
    end

    -- Rewards: Plunder, gold, Marks, honor, Bottled Bloodlust, a contract
    -- (chance), and the loot bag (every possible item on hover).
    local n = 0
    local function Next() n = n + 1 return rewardButtons[n] end
    SetPlunder(Next(), offer.plunder)
    if offer.gold > 0 then Next():SetGold(offer.gold) end
    if (offer.marks or 0) > 0 then
        local b = Next()
        b.itemEntry, b.tip = nil, offer.marks .. " Marks of Blood for your Blood Pact"
        b.iconTex:SetTexture(MARKS_ICON)
        b.name:SetText(offer.marks .. " Marks")
        b.name:SetTextColor(0.85, 0.4, 1)
        b.count:SetText("")
        b:Show()
    end
    if (offer.honor or 0) > 0 then Next():SetHonor(offer.honor) end
    if offer.xpItems > 0 and state.xpItem then Next():SetItem(state.xpItem, offer.xpItems) end
    local contract = state.contractItems and state.contractItems[offer.contractRarity]
    if offer.contractChance > 0 and contract then
        local b = Next()
        b:SetItem(contract, 1)
        b.count:SetText(offer.contractChance .. "%")
    end
    if offer.loot and #offer.loot > 0 and n < #rewardButtons then
        local b = Next()
        local lines = { string.format("Up to %d of these (each rolls on its own):", state.maxLoot or 3) }
        for _, e in ipairs(offer.loot) do
            local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[e.quality or 1]
            local hex = c and string.format("|cff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255) or "|cffffffff"
            table.insert(lines, string.format("%s%s|r%s  |cffaaaaaa%s%%|r", hex, e.name or "?",
                (e.max or 1) > 1 and (" x" .. e.min .. "-" .. e.max) or "", tostring(e.chance)))
        end
        b.itemEntry, b.tip = nil, table.concat(lines, "\n")
        b.iconTex:SetTexture(LOOT_ICON)
        b.name:SetText("Loot (" .. #offer.loot .. ")")
        b.name:SetTextColor(1, 0.82, 0)
        b.count:SetText("")
        b:Show()
    end
    for i = n + 1, #rewardButtons do rewardButtons[i]:Hide() end
end

function RefreshMissions()
    if not state or not rows[1] then return end
    local offer = selectedSlot and OfferBySlot(selectedSlot)
    if not offer or offer.taken then
        selectedSlot = FirstOpenOffer()
        picked, preview = {}, nil
    end
    RefreshOffers()
    RefreshCrew()
    RefreshMissionCard()
    RefreshOut()
end

-- ---------------------------------------------------------
-- Cutthroats tab: roster + recruiting (left), details (right)
-- ---------------------------------------------------------

local rosterButtons, detail, recruitButtons = {}, {}, {}
local selectedCompanion = nil

local function BuildCompanions(p)
    local roster = DarkPanel(p, LEFT_X, -4, LEFT_W, PAGE_H - 8)
    detail.rosterTitle = Heading(roster, "Your crew", 12, -10, LEFT_W - 24)
    for i = 1, 20 do
        local col, row = (i - 1) % 5, math.floor((i - 1) / 5)
        local b = CompanionButton(roster, function(self)
            if self.companion then
                selectedCompanion = self.companion.id
                PlaySound("igMainMenuOptionCheckBoxOn")
                RefreshCompanions()
            end
        end)
        b:SetPoint("TOPLEFT", roster, "TOPLEFT", 22 + col * 55, -38 - row * 58)
        b.hint = "Click: show details."
        rosterButtons[i] = b
    end
    local y = -38 - 4 * 58 - 8
    Heading(roster, "Recruit", 12, y, LEFT_W - 24)
    for i = 1, 3 do
        local b = UI.RewardButton(roster, false)
        b:SetPoint("TOPLEFT", roster, "TOPLEFT", 16, y - 24 - (i - 1) * 46)
        recruitButtons[i] = b
    end
    local hint = Font(roster, "GameFontHighlightSmall", 0.75, 0.75, 0.75)
    hint:SetPoint("TOPLEFT", roster, "TOPLEFT", 16, y - 24 - 3 * 46 - 4)
    hint:SetWidth(LEFT_W - 32)
    hint:SetText("Contracts drop from missions and can be traded. Right-click one in your bags to sign the "
        .. "cutthroat.")

    -- Details: a big card.
    detail.card = UI.Card(p, RIGHT_X, -4, RIGHT_W, PAGE_H - 8, 120, true)
    detail.card.descLines = 3
    local cx = 16
    local y0 = -(4 + 120 + 7 + 3 * 13 + 12)
    detail.xpHeading = Heading(detail.card, "Experience", cx, y0, RIGHT_W - 2 * cx)
    detail.xpBar = UI.ProgressBar(detail.card, cx + 4, y0 - 24, RIGHT_W - 2 * cx - 8, 18)
    local y1 = y0 - 24 - 18 - 16
    detail.statusHeading = Heading(detail.card, "Now", cx, y1, RIGHT_W - 2 * cx)
    detail.status = Font(detail.card, "GameFontHighlight")
    detail.status:SetPoint("TOPLEFT", detail.card, "TOPLEFT", cx + 4, y1 - 24)
    detail.status:SetWidth(RIGHT_W - 2 * cx - 8)
    local y2 = y1 - 24 - 30
    detail.powerHeading = Heading(detail.card, "On a mission", cx, y2, RIGHT_W - 2 * cx)
    detail.power = Font(detail.card, "GameFontHighlightSmall", 0.85, 0.85, 0.85)
    detail.power:SetPoint("TOPLEFT", detail.card, "TOPLEFT", cx + 4, y2 - 24)
    detail.power:SetWidth(RIGHT_W - 2 * cx - 8)
    detail.power:SetJustifyV("TOP")
    detail.power:SetHeight(90)
end

function RefreshCompanions()
    if not state or not rosterButtons[1] then return end
    local list = state.companions
    detail.rosterTitle:SetText(string.format("Your crew  |cffffffff%d / %d|r", #list, state.maxCompanions or 20))
    local found = false
    for i = 1, 20 do
        local b = rosterButtons[i]
        b:Set(list[i])
        if list[i] and list[i].id == selectedCompanion then found = true end
    end
    if not found then
        selectedCompanion = list[1] and list[1].id or nil
    end
    for i = 1, 20 do
        local b = rosterButtons[i]
        if b.companion and b.companion.id == selectedCompanion then b.check:Show() else b.check:Hide() end
    end
    for r = 1, 3 do
        local entry = state.contractItems and state.contractItems[r]
        if entry then recruitButtons[r]:SetItem(entry, 1) else recruitButtons[r]:Hide() end
    end

    local c = selectedCompanion and CompanionById(selectedCompanion)
    local d = detail
    local parts = { "xpHeading", "xpBar", "statusHeading", "status", "powerHeading", "power" }
    for _, k in ipairs(parts) do
        if c then d[k]:Show() else d[k]:Hide() end
        if d[k].line then if c then d[k].line:Show() else d[k].line:Hide() end end
    end
    if not c then
        d.card:Set({
            painting = ART, icon = MAP_ICON, kicker = "THE WAR TABLE", title = "No crew yet",
            desc = "Open the Missions tab: every boss gets a first idiot for free.",
            buttons = { { "Missions", function() W.SelectTab(1) end } },
        })
        return
    end

    local maxLevel = state.maxLevel or 20
    local idle = c.status == "idle"
    local cr, cg, cb = RarityColor(c.rarity)
    d.card:Set({
        painting = RARITY_ART[c.rarity] or ART,
        icon = c.icon,
        kicker = string.upper(RARITY_NAMES[c.rarity]) .. " " .. string.upper(TypeName(c.specialty)) .. " SPECIALIST",
        chip = "Level " .. c.level,
        chipColor = { cr, cg, cb },
        title = c.name,
        desc = '"' .. (c.flavour or "") .. '"',
        buttons = { c.status == "infirmary" and { "Heal now (" .. (c.healCost or 0) .. " Plunder)", function()
            Send("Heal", c.id)
            PlaySound("igMainMenuOptionCheckBoxOn")
        end } or { idle and "Send on a mission" or "Missions", function()
            W.SelectTab(1)
            if idle then
                local offer = selectedSlot and OfferBySlot(selectedSlot)
                if offer and not offer.taken and not IsPicked(c.id) then TogglePick(c) end
            end
        end } },
    })
    if c.level >= maxLevel then
        d.xpBar:SetMinMaxValues(0, 1) d.xpBar:SetValue(1)
        d.xpBar.text:SetText("Fully trained")
    else
        d.xpBar:SetMinMaxValues(0, c.xpNeeded) d.xpBar:SetValue(c.xp)
        d.xpBar.text:SetText(c.xp .. " / " .. c.xpNeeded .. " XP to level " .. (c.level + 1))
    end
    if idle then
        d.status:SetText("|cff40ff40Idle|r - ready for the next job.")
    elseif c.status == "infirmary" then
        d.status:SetText("|cffff4040Left for dead|r - in the Infirmary, fit again in " .. Duration(Seconds(c.healsIn))
            .. ". The doctor can rush it for " .. (c.healCost or 0) .. " Plunder.")
    else
        local m = MissionById(c.missionId)
        if m then
            local left = Seconds(m.endsIn)
            d.status:SetText("|cffff4040On a mission|r: " .. m.name .. (left <= 0 and " - back, collect it."
                or (" - back in " .. Duration(left) .. ".")))
        else
            d.status:SetText("|cffff4040On a mission|r")
        end
    end
    local bonus = ({ 0, 3, 6 })[c.rarity] or 0
    d.power:SetText(string.format(
        "Counts as level |cffffffff%d|r on a mission: level %d%s. |cff40ff40+" .. (state.specialtyBonus or 15)
        .. "%%|r on " .. TypeName(c.specialty) .. " missions.\n"
        .. "At the mission's level a cutthroat adds 25%% to the chance; each level above adds 5%% more, "
        .. "each level below 5%% less (up to 45%% each).\n"
        .. "Success: +100 XP. Failure: +50 XP.\nSigned %s.",
        c.level + bonus, c.level, bonus > 0 and (" + " .. bonus .. " for " .. RARITY_NAMES[c.rarity]) or "",
        date("%d %B %Y", c.createdAt or time())))
end

-- ---------------------------------------------------------
-- Report after collecting: a big card over the window
-- ---------------------------------------------------------

local report

local function BuildReport()
    report = CreateFrame("Frame", nil, frame)
    report:SetPoint("TOPLEFT", frame, "TOPLEFT", 21, -19)
    report:SetWidth(PAGE_W)
    report:SetHeight(PAGE_H)
    report:SetFrameLevel(frame:GetFrameLevel() + 40)
    report:EnableMouse(true)
    local shade = Tex(report, "BACKGROUND")
    shade:SetAllPoints(report)
    shade:SetTexture(0, 0, 0, 0.75)

    local cw, ch = 460, 440
    report.card = UI.Card(report, (PAGE_W - cw) / 2, -(PAGE_H - ch) / 2, cw, ch, 104, true)
    report.card.descLines = 2
    local card = report.card
    local y0 = -(4 + 104 + 7 + 2 * 13 + 10)
    Heading(card, "Loot", 16, y0, cw - 32)
    report.loot = {}
    local RS = 0.9
    for i = 1, 8 do
        local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
        local b = UI.RewardButton(card, true)
        b:SetScale(RS)
        b:SetPoint("TOPLEFT", card, "TOPLEFT", (20 + col * 106) / RS, (y0 - 22 - row * 32) / RS)
        report.loot[i] = b
    end
    report.nothing = Font(card, "GameFontHighlightSmall", 0.8, 0.8, 0.8)
    report.nothing:SetPoint("TOPLEFT", card, "TOPLEFT", 20, y0 - 26)
    report.nothing:SetWidth(cw - 40)
    local y1 = y0 - 24 - 2 * 36 - 8
    Heading(card, "Crew", 16, y1, cw - 32)
    report.crew = {}
    for i = 1, 3 do
        local row = CreateFrame("Frame", nil, card)
        row:SetWidth(cw - 40)
        row:SetHeight(36)
        row:SetPoint("TOPLEFT", card, "TOPLEFT", 20, y1 - 22 - (i - 1) * 40)
        row.iconFrame = UI.Icon(row, 34, nil)
        row.iconFrame:SetPoint("LEFT", row, "LEFT", 0, 0)
        row.name = Font(row, "GameFontNormalSmall")
        row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 42, -1)
        row.up = Font(row, "GameFontGreen")
        row.up:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -1)
        row.up:SetJustifyH("RIGHT")
        row.bar = UI.ProgressBar(row, 44, -17, cw - 40 - 48, 13)
        report.crew[i] = row
    end

    -- XP bars fill over 1.2 s.
    report:SetScript("OnUpdate", function(self, e)
        if not self.anim then return end
        self.anim = self.anim + e
        local f = math.min(1, self.anim / 1.2)
        for _, row in ipairs(self.crew) do
            if row:IsShown() and row.from and row.to then
                row.bar:SetValue(row.from + (row.to - row.from) * f)
            end
        end
        if f >= 1 then self.anim = nil end
    end)
    report:Hide()
end

function ShowReport(res)
    if not frame then return end
    if not report then BuildReport() end
    local ok = res.success and true or false
    report.card:Set({
        painting = MissionArt(res.templateId),
        icon = res.icon,
        kicker = ok and "|cff40ff40MISSION SUCCESS|r" or "|cffff4040MISSION FAILED|r",
        chip = (res.chance or 0) .. "% odds",
        title = res.name or "",
        desc = ok and "They came back with the goods, and only some of it is missing."
            or "They came back empty-handed and blaming each other. Half the experience, all of the excuses.",
        buttons = { { "Back to the table", function() report:Hide() end } },
        urgent = not ok,
        gold = ok,
    })
    PlaySound(ok and "igQuestListComplete" or "LFG_Denied")

    local n = 0
    if ok then
        if (res.plunder or 0) > 0 then n = n + 1 SetPlunder(report.loot[n], res.plunder) end
        if (res.gold or 0) > 0 then n = n + 1 report.loot[n]:SetGold(res.gold) end
        if (res.marks or 0) > 0 then
            n = n + 1
            local b = report.loot[n]
            b.itemEntry, b.tip = nil, res.marks .. " Marks of Blood for your Blood Pact"
            b.iconTex:SetTexture(MARKS_ICON)
            b.name:SetText(res.marks .. " Marks")
            b.name:SetTextColor(0.85, 0.4, 1)
            b.count:SetText("")
            b:Show()
        end
        if (res.honor or 0) > 0 then n = n + 1 report.loot[n]:SetHonor(res.honor) end
        for _, it in ipairs(res.items or {}) do
            if n < 8 then n = n + 1 report.loot[n]:SetItem(it.entry, it.count) end
        end
    end
    for i = n + 1, 8 do report.loot[i]:Hide() end
    report.nothing:SetText(n == 0 and "Nothing. Not even an apology." or "")

    for i = 1, 3 do
        local row, c = report.crew[i], res.companions and res.companions[i]
        if c then
            row.iconFrame.icon:SetTexture(c.icon)
            row.name:SetText(RarityHex(c.rarity or 1) .. c.name .. "|r  |cffffffff+" .. (c.xp or 0) .. " XP|r")
            if c.maxed then
                row.bar:SetMinMaxValues(0, 1) row.from, row.to = 1, 1
                row.bar.text:SetText("Fully trained")
            else
                row.bar:SetMinMaxValues(0, c.xpNeeded)
                local start = (c.level > c.levelBefore) and 0 or math.max(0, c.xpNow - (c.xp or 0))
                row.from, row.to = start, c.xpNow
                row.bar.text:SetText(c.xpNow .. " / " .. c.xpNeeded .. " XP")
            end
            row.bar:SetValue(row.from)
            if c.injured then
                row.up:SetText("|cffff4040LEFT FOR DEAD|r")
                row.name:SetText(row.name:GetText() .. "  |cffff4040Infirmary " .. Duration(c.healsIn or 0) .. "|r")
            else
                row.up:SetText(c.level > c.levelBefore and ("Level " .. c.level .. "!") or "")
            end
            row:Show()
        else
            row:Hide()
        end
    end
    report.anim = 0
    report:Show()
end

-- ---------------------------------------------------------
-- "Mission complete" toast at the exact second a mission ends, from
-- the client's own countdown (the server's 10 s check came too late
-- when the player collected at once; screenshot 32). Runs once a
-- second even while the window is closed, after the window got its
-- data this session; the server then sends no toast of its own.
-- ---------------------------------------------------------

local toasted = {}          -- mission id -> true (shown, or already back when we heard of it)
local toastWatch = CreateFrame("Frame")
local toastTick = 0

local function MarkKnownBack()
    for _, m in ipairs(state and state.missions or {}) do
        if m.ready or Seconds(m.endsIn) <= 0 then toasted[m.id] = true end
    end
end

toastWatch:SetScript("OnUpdate", function(self, e)
    toastTick = toastTick + e
    if toastTick < 1 or not state then return end
    toastTick = 0
    for _, m in ipairs(state.missions or {}) do
        if not toasted[m.id] and Seconds(m.endsIn) <= 0 then
            toasted[m.id] = true
            UI.Toast({ kicker = "MISSION COMPLETE", title = m.name, icon = m.icon, rewards = {},
                section = "warband", page = 1 })
            summary = summary or {}
            summary.ready = (summary.ready or 0) + 1
            if W.RefreshBook then W.RefreshBook() end
            if frame and frame:IsShown() then RefreshMissions() end
        end
    end
end)

-- ---------------------------------------------------------
-- Open / refresh
-- ---------------------------------------------------------

local function Build()
    if built then return end
    built = true
    BuildFrame()
    BuildMissions(pages[1])
    BuildCompanions(pages[2])
    W.SelectTab(1)
end

function Refresh()
    if not built or not state then return end
    headerPlunder:SetText(UI.FormatNumber(state.plunder or 0))
    if W.tab == 2 then RefreshCompanions() else RefreshMissions() end
end

function W.Open(tab)
    if summary and summary.enabled == false then
        UIErrorsFrame:AddMessage("The War Table isn't open yet.", 1, 0.1, 0.1)
        return
    end
    Build()
    frame:Show()
    if tab then W.SelectTab(tab) end
    Send("Open")                 -- the server answers with Update
end

function W.Toggle()
    if frame and frame:IsShown() then frame:Hide() else W.Open() end
end

SLASH_CHAOSWARTABLE1 = "/wartable"
SlashCmdList["CHAOSWARTABLE"] = function() W.Toggle() end

-- Toasts with section "warband" open this window (addons/_chaos_ui_lib.lua).
UI.OpenWindow = UI.OpenWindow or {}
UI.OpenWindow.warband = function() W.Open(1) end

-- ---------------------------------------------------------
-- Book of Grudges: a page with a card that opens the table, a
-- Call to Arms card (chaos_suggested_ui.lua reads data "warband"),
-- and the Chaos bar button opens the window directly.
-- ---------------------------------------------------------

local function SectionTooltip()
    GameTooltip:AddLine("The War Table", 1, 0.82, 0)
    if not summary or not summary.enabled then
        GameTooltip:AddLine("Not open yet.", 0.7, 0.7, 0.7)
        return
    end
    GameTooltip:AddLine(string.format("%d out, %d back", summary.out or 0, summary.ready or 0), 1, 1, 1)
end

W.section = UI.AddSection({
    key = "warband",
    title = "The War Table",
    icon = MAP_ICON,
    order = 50,
    barOrder = 950,
    art = ART,
    pages = { "The War Table" },
    pageIcons = { MAP_ICON },
    tooltip = SectionTooltip,
})
if W.section.barButton then
    W.section.barButton:SetScript("OnClick", function() W.Toggle() end)
end

local CW = UI.CONTENT_WIDTH
local bookCard = UI.Card(W.section.pages[1], 14, -34, CW - 28, 200, 96, true)

function W.RefreshBook()
    local s = summary or {}
    local def = {
        kicker = "THE WAR TABLE",
        painting = ART,
        icon = MAP_ICON,
        title = "Send your cutthroats out",
        desc = "Pick a job, seat up to three cutthroats, and let them do the dirty work while you do yours. "
            .. "They come back with Plunder, gold, Bottled Bloodlust and, now and then, a new recruit.",
        buttons = { { "Open the War Table", function() W.Open(1) end } },
    }
    if s.enabled == false then
        def.chip = "Soon"
        def.desc = "The War Table isn't open yet. Your cutthroats are still sobering up."
        def.buttons = {}
    elseif (s.ready or 0) > 0 then
        def.chip = s.ready .. " back"
        def.chipColor = { 0.2, 1, 0.2 }
        def.title = s.ready == 1 and "A mission is back" or (s.ready .. " missions are back")
    elseif (s.out or 0) > 0 then
        def.chip = s.out .. " out"
        def.title = s.out .. (s.out == 1 and " mission" or " missions") .. " under way"
    end
    bookCard:Set(def)
    W.section:SetGlow((s.ready or 0) > 0)
    UI.SetData("warband", s)
end

-- ---------------------------------------------------------
-- Server messages (everything checked: it is data, not code)
-- ---------------------------------------------------------

local handlers = AIO.AddHandlers("WarbandUI", {})

function handlers.Summary(player, s)
    if type(s) ~= "table" then return end
    summary = s
    W.RefreshBook()
end

function handlers.Update(player, s)
    if type(s) ~= "table" or type(s.companions) ~= "table" or type(s.board) ~= "table"
        or type(s.missions) ~= "table" then
        return
    end
    state = s
    received = GetTime()
    MarkKnownBack()
    local ready = 0
    for _, m in ipairs(s.missions) do
        if m.ready or (m.endsIn or 0) <= 0 then ready = ready + 1 end
    end
    summary = { enabled = true, out = #s.missions, ready = ready, plunder = s.plunder }
    -- Picks that are no longer idle stand up.
    for i = 1, 3 do
        local c = picked[i] and CompanionById(picked[i])
        if not c or c.status ~= "idle" then picked[i] = nil end
    end
    if s.newStarter then
        UIErrorsFrame:AddMessage(s.newStarter .. " joins your crew. Every boss needs a first idiot.", 1, 0.82, 0)
    end
    W.RefreshBook()
    Refresh()
    if selectedSlot and #PickedList() > 0 then AskPreview() end
end

function handlers.Preview(player, slot, ids, chance, why)
    if slot ~= selectedSlot or type(ids) ~= "table" then return end
    local now = PickedList()
    if #ids ~= #now then return end
    for i = 1, #ids do
        if ids[i] ~= now[i] then return end           -- an older answer
    end
    preview = { chance = tonumber(chance), why = type(why) == "string" and why or nil }
    RefreshMissions()
end

function handlers.Result(player, res)
    if type(res) ~= "table" then return end
    ShowReport(res)
end

function handlers.Refused(player, text)
    if type(text) == "string" then
        UIErrorsFrame:AddMessage(text, 1, 0.1, 0.1)
        PlaySound("igQuestCancel")
    end
end

W.RefreshBook()

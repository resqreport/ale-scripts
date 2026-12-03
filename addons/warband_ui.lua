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
-- seats, chance bar and rewards, missions out), Cutthroats (roster,
-- recruiting, details), Infirmary, Training and the Hideout (the
-- account's base, 2026-12-03). Collecting shows a report card. Hideout
-- buildings raise the counts (offers, missions out, yard places,
-- roster): the lists lay themselves out for what the server says.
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
-- Skills (Training v2). The skill book comes from the server
-- (state.skills); a skill is a small talent button: icon, slot
-- border, rank badge. Locked things carry the LFD lock
-- (LFGFrame.xml lockedIndicator, 12 x 14).
-- ---------------------------------------------------------

local LOCK_TEX = "Interface\\LFGFrame\\UI-LFG-ICON-LOCK"

local function SkillDef(id)
    if not state then return nil end
    for _, sk in ipairs(state.skills or {}) do
        if sk.id == id then return sk end
    end
    return nil
end

local function SkillValue(def, rank)
    return def and def.values and def.values[rank or 1] or 0
end

-- The description with the rank's number in it.
local function SkillText(def, rank)
    return ((def.description or ""):gsub("{v}", tostring(SkillValue(def, rank))))
end

-- "+10% vs Sentries", "-35% injuries": one short line.
local function SkillShort(def, rank)
    local v = SkillValue(def, rank)
    if def.kind == "counter" then return "+" .. v .. "% vs " .. (def.threat or "?") end
    if def.effect == "injury" then return "-" .. v .. "% injuries (crew)" end
    if def.effect == "plunder" then return "+" .. v .. "% Plunder (crew)" end
    if def.effect == "xp" then return "+" .. v .. "% own XP" end
    if def.effect == "speed" then return "-" .. v .. "% mission time (crew)" end
    return ""
end

local function SkillTooltip(def, rank, extra)
    GameTooltip:AddLine(def.name .. ((rank or 0) > 0 and ("  |cffffffffRank " .. rank .. "/3|r") or ""), 1, 0.82, 0)
    if def.kind == "counter" then
        GameTooltip:AddLine(TypeName(def.specialty) .. " skill: beats " .. (def.threat or "?"), 0.5, 1, 0.5)
    else
        GameTooltip:AddLine("Any cutthroat can learn it", 0.5, 1, 0.5)
    end
    GameTooltip:AddLine(SkillText(def, (rank or 0) > 0 and rank or 1), 1, 1, 1, true)
    if (rank or 0) > 0 and rank < 3 then
        GameTooltip:AddLine("Rank " .. (rank + 1) .. ": " .. SkillShort(def, rank + 1), 0.6, 0.6, 0.6)
    end
    if extra then GameTooltip:AddLine(extra, 0.5, 0.8, 1, true) end
end

local function SkillButton(parent, size, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(size)
    b:SetHeight(size)
    b.slot = Tex(b, "BACKGROUND", "Interface\\Buttons\\UI-EmptySlot-White", size * 64 / 37, size * 64 / 37)
    b.slot:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.icon = Tex(b, "BORDER")
    b.icon:SetAllPoints(b)
    b.rankBorder = Tex(b, "OVERLAY", "Interface\\TalentFrame\\TalentFrame-RankBorder", 26, 26)
    b.rankBorder:SetPoint("CENTER", b, "BOTTOMRIGHT", 0, 0)
    b.rank = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.rank:SetPoint("CENTER", b.rankBorder, "CENTER", 0, 0)
    b.lock = Tex(b, "OVERLAY", LOCK_TEX, 12, 14)
    b.lock:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.check = Tex(b, "OVERLAY", "Interface\\Buttons\\CheckButtonHilight")
    b.check:SetAllPoints(b)
    b.check:SetBlendMode("ADD")
    b.check:Hide()
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")

    local function Badge(self, rank)
        if rank and rank > 0 then
            self.rank:SetText(rank) self.rank:Show() self.rankBorder:Show()
        else
            self.rank:Hide() self.rankBorder:Hide()
        end
    end

    -- A skill (def from the book) at a rank (nil/0 = no badge).
    function b:Set(def, rank, hint)
        self.def, self.rankValue, self.hint, self.tipLines = def, rank, hint, nil
        if not def then self:Hide() return end
        self.icon:SetTexture(def.icon)
        self.icon:SetDesaturated(false)
        self.icon:SetVertexColor(1, 1, 1)
        self.slot:SetVertexColor(1, 0.82, 0)
        self.lock:Hide()
        Badge(self, rank)
        self:Show()
    end

    -- An empty or locked slot: tip = { title, text }.
    function b:SetEmpty(title, text, locked)
        self.def, self.rankValue, self.hint, self.tipLines = nil, nil, nil, { title, text }
        self.icon:SetTexture(nil)
        self.slot:SetVertexColor(0.45, 0.45, 0.45)
        Badge(self, nil)
        if locked then self.lock:Show() else self.lock:Hide() end
        self:Show()
    end

    -- A mission threat: th = { threat, icon, counter, rank, bonus }; known =
    -- the server judged it against the seated crew.
    function b:SetThreat(th, known)
        self.def, self.hint = nil, nil
        self.icon:SetTexture(th.icon)
        self.lock:Hide()
        local met = known and (th.rank or 0) > 0
        self.icon:SetDesaturated(false)
        self.icon:SetVertexColor(1, 1, 1)
        if not known then
            self.slot:SetVertexColor(0.8, 0.8, 0.8)
        elseif met then
            self.slot:SetVertexColor(0.2, 1, 0.2)
        else
            self.slot:SetVertexColor(1, 0.2, 0.2)
        end
        Badge(self, met and th.rank or nil)
        local unmet = state and state.threatUnmet or 10
        local line
        if not known then
            line = string.format("Bring someone who knows %s: up to +15%%. Nobody who does: -%d%%.", th.counter or "?",
                unmet)
        elseif met then
            line = string.format("Your crew counters it with %s rank %d: |cff40ff40+%d%%|r", th.counter or "?", th.rank,
                th.bonus or 0)
        else
            line = string.format("Nobody in the crew knows %s: |cffff4040-%d%%|r", th.counter or "?", unmet)
        end
        self.tipLines = { "Threat: " .. (th.threat or "?"), line }
        self:Show()
    end

    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.def then
            SkillTooltip(self.def, self.rankValue, self.hint)
        elseif self.tipLines then
            GameTooltip:AddLine(self.tipLines[1], 1, 0.82, 0)
            if self.tipLines[2] then GameTooltip:AddLine(self.tipLines[2], 1, 1, 1, true) end
        else
            return
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self, button) if onClick then onClick(self, button) end end)
    return b
end

-- ---------------------------------------------------------
-- A cutthroat as a talent button (TalentButtonTemplate):
-- 37 px icon, 64 px slot border tinted by rarity, level in the rank
-- badge. Busy ones are grey with their time left under them.
-- ---------------------------------------------------------

-- What a cutthroat in the yard is doing: "becoming Rare", "learning
-- Lockpicking", "Lockpicking rank 2", "Poisons instead of Marksman".
function W.TrainingText(c)
    local sk = c.trainSkill and SkillDef(c.trainSkill)
    if c.trainKind == "learn" and sk then return "learning " .. sk.name end
    if c.trainKind == "rank" and sk then return sk.name .. " rank " .. (c.trainRank or 2) end
    if c.trainKind == "swap" and sk then
        local old = c.trainOldSkill and SkillDef(c.trainOldSkill)
        return "learning " .. sk.name .. (old and (" instead of " .. old.name) or "")
    end
    return "becoming " .. (RARITY_NAMES[c.trainTo or 0] or "?")
end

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
        elseif c.status == "training" then
            local left = Seconds(c.trainEndsIn)
            self.timer:SetText(left <= 0 and "|cff40ff40done|r" or ("|cffffd100" .. Duration(left) .. "|r"))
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
        for _, sk in ipairs(c.skills or {}) do
            local def = SkillDef(sk.id)
            if def then
                GameTooltip:AddLine(string.format("%s %d: %s", def.name, sk.rank, SkillShort(def, sk.rank)), 0.6, 0.8, 1)
            end
        end
        if c.level >= (state and state.maxLevel or 20) then
            GameTooltip:AddLine("Fully trained", 0.6, 0.6, 0.6)
        else
            GameTooltip:AddLine(string.format("XP: %d / %d", c.xp, c.xpNeeded), 0.8, 0.8, 0.8)
        end
        if c.status == "training" then
            GameTooltip:AddLine("In the Training Yard: " .. W.TrainingText(c) .. ", "
                .. Duration(Seconds(c.trainEndsIn)) .. " left.", 1, 0.82, 0, true)
        elseif c.status == "infirmary" then
            GameTooltip:AddLine("Left for dead: in the Infirmary for " .. Duration(Seconds(c.healsIn)) .. ".", 1, 0.3, 0.3)
            GameTooltip:AddLine("Heal now for " .. (c.healCost or 0) .. " Plunder on the Infirmary tab.", 1, 0.82, 0)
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
local Refresh, RefreshMissions, RefreshCompanions, RefreshInfirmary, RefreshTraining, RefreshHideout, ShowReport  -- forward
local selectedTrainee = nil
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
    -- Round, so no square icon edge sits on the plaque (screenshot 40).
    local coin = Tex(header, "ARTWORK", nil, 17, 17)
    coin:SetPoint("LEFT", headerPlunder, "RIGHT", 4, 0)
    SetPortraitToTexture(coin, PLUNDER_ICON)
    local plunderHover = CreateFrame("Frame", nil, header)
    plunderHover:SetAllPoints(pointBorder)
    plunderHover:EnableMouse(true)
    plunderHover:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Plunder", 1, 0.82, 0)
        GameTooltip:AddLine("Your share of everything your cutthroats steal. One purse for all your characters: "
            .. "it pays for new offers, training, the doctor and the Hideout.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    plunderHover:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 3, 4)
    close:SetScript("OnClick", function() frame:Hide() end)

    pages = {}
    for i = 1, 5 do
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
    for i, name in ipairs({ "Missions", "Cutthroats", "Infirmary", "Training", "Hideout" }) do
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
        b:SetWidth(i == 3 and 140 or 127)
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
    end)
    frame:SetScript("OnHide", function()
        PlaySound("AchievementMenuClose")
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
local MAX_OFFERS, MAX_OUT = 7, 5             -- War Room level 5 (warband_building_effects)

-- More than 5 offers (War Room): the rows get shorter so the panel and
-- the crew under it keep their size; the icon shrinks with them.
local function LayoutOffers(n)
    n = math.max(5, math.min(#rows, n or 5))
    if rows.layoutN == n then return end
    rows.layoutN = n
    local step = n <= 5 and 50 or math.floor(250 / n)
    local h = step - 2
    local compact = n > 5
    local k = compact and (h - 6) / 36 or 1
    for i, r in ipairs(rows) do
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", r:GetParent(), "TOPLEFT", 7, -34 - (i - 1) * step)
        r:SetHeight(h)
        r.iconFrame:SetScale(k)
        r.iconFrame:ClearAllPoints()
        r.iconFrame:SetPoint("LEFT", r, "LEFT", 7 / k, 0)
        r.title:ClearAllPoints()
        r.title:SetPoint("TOPLEFT", r, "TOPLEFT", compact and 44 or 52, compact and -5 or -8)
        r.lvl:ClearAllPoints()
        r.lvl:SetPoint("TOPRIGHT", r, "TOPRIGHT", -9, compact and -6 or -10)
        r.info:ClearAllPoints()
        r.info:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, compact and -2 or -4)
    end
end

-- Up to 5 missions out (War Room): the cards share the row.
local function LayoutOut(n)
    n = math.max(3, math.min(#outCards, n or 3))
    if outCards.layoutN == n then return end
    outCards.layoutN = n
    local cw = math.floor((PAGE_W - 8 - 24 - (n - 1) * 10) / n)
    for i, d in ipairs(outCards) do
        d:ClearAllPoints()
        d:SetPoint("TOPLEFT", d:GetParent(), "TOPLEFT", 12 + (i - 1) * (cw + 10), -22)
        d:SetWidth(cw)
        d.title:SetWidth(cw - 46)
        d.bar:SetWidth(cw - 54)
        d.collect:SetWidth(cw - 50)
    end
end
local missionCard, crewSlots, chanceBar, chanceLabel, rewardButtons = nil, {}, nil, nil, {}
local threatButtons = {}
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
        if c.status == "training" then
            UIErrorsFrame:AddMessage(c.name .. " is in the Training Yard.", 1, 0.1, 0.1)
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
-- An open offer the crew can take first, else any open one.
local function FirstOpenOffer()
    for _, o in ipairs(state.board or {}) do
        if not o.taken and not o.locked then return o.slot end
    end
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
        GameTooltip:AddLine(string.format("Sent today: %d of %d (all your characters together). Collecting a mission "
            .. "puts a new offer in its place until then.", state.sentToday or 0, state.dailyMissions or 10),
            0.7, 0.7, 0.7, true)
        GameTooltip:AddLine("A new board in " .. Duration(Seconds(state.resetIn)) .. ".", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    rerollButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    for i = 1, MAX_OFFERS do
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
        r.info:SetWidth(LEFT_W - 14 - 52 - 8)
        -- The LFD lock on the icon when the roster can't take the job.
        local lockFrame = CreateFrame("Frame", nil, r.iconFrame)
        lockFrame:SetAllPoints(r.iconFrame)
        lockFrame:SetFrameLevel(r.iconFrame:GetFrameLevel() + 2)
        r.lock = Tex(lockFrame, "OVERLAY", LOCK_TEX, 15, 18)
        r.lock:SetPoint("BOTTOMRIGHT", r.iconFrame, "BOTTOMRIGHT", 2, -2)
        r.lock:Hide()
        r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        if i > 5 then r:Hide() end                -- only with a bigger War Room
        r:SetScript("OnClick", function(self)
            if self.offer then SelectOffer(self.offer.slot) end
        end)
        r:SetScript("OnEnter", function(self)
            local o = self.offer
            if not o then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(o.name, 1, 0.82, 0)
            GameTooltip:AddLine(o.text, 1, 1, 1, true)
            for _, th in ipairs(o.threats or {}) do
                GameTooltip:AddLine("Threat: " .. th.threat .. "  |cffaaaaaa(beaten by " .. th.counter .. ")|r", 1, 0.5, 0.25)
            end
            if o.reqText then
                if o.locked and not o.taken then
                    GameTooltip:AddLine("Needs " .. o.reqText .. ". Nobody in your crew has that yet: train or "
                        .. "recruit someone.", 1, 0.3, 0.3, true)
                else
                    GameTooltip:AddLine("Needs " .. o.reqText .. " in the crew.", 0.5, 1, 0.5, true)
                end
            end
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
    -- Room on the right of the bar for the mission's threats (up to 2).
    local barW = RIGHT_W - 2 * cx - 8 - 2 * 32
    chanceBar = UI.ProgressBar(missionCard, cx + 4, y1 - 24, barW, 18)
    chanceLabel = chanceBar.text
    for i = 1, 2 do
        local tb = SkillButton(missionCard, 22, nil)
        tb:SetPoint("TOPLEFT", missionCard, "TOPLEFT", cx + 4 + barW + 14 + (i - 1) * 32, y1 - 22)
        tb:Hide()
        threatButtons[i] = tb
    end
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
    local cw = math.floor((PAGE_W - 8 - 24 - 2 * 10) / 3)
    for i = 1, MAX_OUT do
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
        d:Hide()
        outCards[i] = d
    end
    LayoutOut(3)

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
    for i = 1, #outCards do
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
    LayoutOut(math.max(state.maxRunning or 3, n))
    outTitle:SetText(string.format("Out on missions  |cffffffff%d / %d|r", n, state.maxRunning or 3))
    if n == 0 then
        outNone:SetText("Nobody is out. Idle cutthroats steal from you; send them to steal from someone else.")
        outNone:Show()
    else
        outNone:Hide()
    end
    for i = 1, #outCards do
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
    LayoutOffers(math.max(state.boardSlots or 5, #state.board))
    for i = 1, #rows do
        local r, o = rows[i], state.board[i]
        r.offer = o
        if o then
            r.iconFrame.icon:SetTexture(o.icon)
            local locked = o.locked and not o.taken
            r.iconFrame.icon:SetDesaturated(o.taken or locked)
            if locked then r.lock:Show() else r.lock:Hide() end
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
            elseif locked then
                r.title:SetTextColor(0.75, 0.6, 0.3)
                r.info:SetText("|cffff4040Locked:|r |cffcccccc" .. (o.locked:gsub("^Needs ", "needs ")) .. "|r")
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
        for i = 1, 2 do threatButtons[i]:Hide() end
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
        -- Fast Feet in the crew: the server's preview has the real time.
        chip = Duration(preview and preview.info and tonumber(preview.info.duration) or offer.duration),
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
        if offer.locked then
            chanceLabel:SetText("|cffff4040Locked|r - " .. offer.locked)
        elseif offer.reqText then
            chanceLabel:SetText("Needs " .. offer.reqText)
        else
            chanceLabel:SetText("Seat a cutthroat from Your crew")
        end
    elseif chance then
        chanceBar:SetValue(chance)
        chanceBar:SetStatusBarColor(ChanceColor(chance))
        chanceLabel:SetText(chance .. "%")
    else
        chanceBar:SetValue(0)
        chanceLabel:SetText(preview and preview.why or "...")
    end

    -- Threats: grey until the server judged the seated crew.
    local judged = preview and preview.info and type(preview.info.threats) == "table" and preview.info.threats
    for i = 1, 2 do
        local th = (judged or offer.threats or {})[i]
        if th then threatButtons[i]:SetThreat(th, judged and true or false) else threatButtons[i]:Hide() end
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
local MAX_ROSTER = 25                         -- Barracks level 5

-- 4 rows of 5, or 5 tighter rows once the Barracks allow more than 20;
-- the recruiting list moves down with them.
local function LayoutRoster(n)
    local rowsN = n > 20 and 5 or 4
    if detail.layoutRows == rowsN then return end
    detail.layoutRows = rowsN
    local step = rowsN > 4 and 52 or 58
    local roster = rosterButtons[1]:GetParent()
    for i, b in ipairs(rosterButtons) do
        local col, row = (i - 1) % 5, math.floor((i - 1) / 5)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", roster, "TOPLEFT", 22 + col * 55, -38 - row * step)
    end
    local y = -38 - rowsN * step - 8
    detail.recruitTitle:ClearAllPoints()
    detail.recruitTitle:SetPoint("TOPLEFT", roster, "TOPLEFT", 12, y)
    for i, b in ipairs(recruitButtons) do
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", roster, "TOPLEFT", 16, y - 24 - (i - 1) * 46)
    end
    detail.recruitHint:ClearAllPoints()
    detail.recruitHint:SetPoint("TOPLEFT", roster, "TOPLEFT", 16, y - 24 - 3 * 46 - 4)
end
local selectedCompanion = nil

local function BuildCompanions(p)
    local roster = DarkPanel(p, LEFT_X, -4, LEFT_W, PAGE_H - 8)
    detail.rosterTitle = Heading(roster, "Your crew", 12, -10, LEFT_W - 24)
    for i = 1, MAX_ROSTER do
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
    detail.recruitTitle = Heading(roster, "Recruit", 12, y, LEFT_W - 24)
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
    detail.recruitHint = hint
    LayoutRoster(20)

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
    -- Skills (Training v2): three slots side by side, locked ones until
    -- a promotion opens them.
    local ys = y1 - 24 - 30
    detail.skillsHeading = Heading(detail.card, "Skills", cx, ys, RIGHT_W - 2 * cx)
    detail.skills = {}
    local colW = math.floor((RIGHT_W - 2 * cx) / 3)
    for i = 1, 3 do
        local b = SkillButton(detail.card, 30, nil)
        b:SetPoint("TOPLEFT", detail.card, "TOPLEFT", cx + 8 + (i - 1) * colW, ys - 26)
        b.label = Font(detail.card, "GameFontHighlightSmall")
        b.label:SetPoint("TOPLEFT", b, "TOPRIGHT", 12, 1)
        b.label:SetWidth(colW - 30 - 18)
        b.label:SetHeight(32)
        b.label:SetJustifyV("TOP")
        detail.skills[i] = b
    end
    local y2 = ys - 26 - 30 - 14
    detail.powerHeading = Heading(detail.card, "On a mission", cx, y2, RIGHT_W - 2 * cx)
    detail.power = Font(detail.card, "GameFontHighlightSmall", 0.85, 0.85, 0.85)
    detail.power:SetPoint("TOPLEFT", detail.card, "TOPLEFT", cx + 4, y2 - 24)
    detail.power:SetWidth(RIGHT_W - 2 * cx - 8)
    detail.power:SetJustifyV("TOP")
    detail.power:SetHeight(66)
end

-- A cutthroat's skill slots on three skill buttons with labels.
local NEEDS_FOR_SLOT = { [2] = "Rare", [3] = "Epic" }
local function ShowSkillSlots(buttons, c)
    local bySlot = {}
    for _, sk in ipairs(c.skills or {}) do bySlot[sk.slot] = sk end
    for i = 1, 3 do
        local b, sk = buttons[i], bySlot[i]
        local def = sk and SkillDef(sk.id)
        if def then
            b:Set(def, sk.rank)
            b.label:SetText("|cffffd100" .. def.name .. "|r\n" .. SkillShort(def, sk.rank))
        elseif i <= (c.slots or 1) then
            b:SetEmpty("A free skill slot", "Teach " .. c.name .. " something in the Training Yard.")
            b.label:SetText("|cff808080Free slot|r\n|cff808080Training Yard|r")
        else
            b:SetEmpty("A locked skill slot", "Opens when " .. c.name .. " is promoted to "
                .. NEEDS_FOR_SLOT[i] .. ".", true)
            b.label:SetText("|cff808080Locked|r\n|cff808080at " .. NEEDS_FOR_SLOT[i] .. "|r")
        end
        b.label:Show()
    end
end

function RefreshCompanions()
    if not state or not rosterButtons[1] then return end
    local list = state.companions
    detail.rosterTitle:SetText(string.format("Your crew  |cffffffff%d / %d|r", #list, state.maxCompanions or 20))
    LayoutRoster(math.max(state.maxCompanions or 20, #list))
    local found = false
    for i = 1, MAX_ROSTER do
        local b = rosterButtons[i]
        b:Set(list[i])
        if list[i] and list[i].id == selectedCompanion then found = true end
    end
    if not found then
        selectedCompanion = list[1] and list[1].id or nil
    end
    for i = 1, MAX_ROSTER do
        local b = rosterButtons[i]
        if b.companion and b.companion.id == selectedCompanion then b.check:Show() else b.check:Hide() end
    end
    for r = 1, 3 do
        local entry = state.contractItems and state.contractItems[r]
        if entry then recruitButtons[r]:SetItem(entry, 1) else recruitButtons[r]:Hide() end
    end

    local c = selectedCompanion and CompanionById(selectedCompanion)
    local d = detail
    local parts = { "xpHeading", "xpBar", "statusHeading", "status", "powerHeading", "power", "skillsHeading" }
    for i = 1, 3 do
        if not c then d.skills[i]:Hide() d.skills[i].label:Hide() end
    end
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
        buttons = (function()
            if c.status == "infirmary" then
                return { { "Heal now (" .. (c.healCost or 0) .. " Plunder)", function()
                    Send("Heal", c.id)
                    PlaySound("igMainMenuOptionCheckBoxOn")
                end } }
            end
            local list = {}
            if c.status ~= "training" then
                table.insert(list, { "Train", function()
                    selectedTrainee = c.id
                    W.SelectTab(4)
                end })
            end
            table.insert(list, { idle and "Send on a mission" or "Missions", function()
                W.SelectTab(1)
                if idle then
                    local offer = selectedSlot and OfferBySlot(selectedSlot)
                    if offer and not offer.taken and not IsPicked(c.id) then TogglePick(c) end
                end
            end })
            return list
        end)(),
    })
    if c.level >= maxLevel then
        d.xpBar:SetMinMaxValues(0, 1) d.xpBar:SetValue(1)
        d.xpBar.text:SetText("Fully trained")
    else
        d.xpBar:SetMinMaxValues(0, c.xpNeeded) d.xpBar:SetValue(c.xp)
        d.xpBar.text:SetText(c.xp .. " / " .. c.xpNeeded .. " XP to level " .. (c.level + 1))
    end
    ShowSkillSlots(d.skills, c)
    d.skillsHeading:SetText(string.format("Skills  |cffaaaaaa%d / %d slots|r", #(c.skills or {}), c.slots or 1))
    if c.status == "training" then
        d.status:SetText("|cffffd100Training|r - " .. W.TrainingText(c) .. ", done in "
            .. Duration(Seconds(c.trainEndsIn)) .. ".")
    elseif idle then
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
        .. "Success: +100 XP. Failure: +50 XP. Signed %s.",
        c.level + bonus, c.level, bonus > 0 and (" + " .. bonus .. " for " .. RARITY_NAMES[c.rarity]) or "",
        date("%d %B %Y", c.createdAt or time())))
end

-- ---------------------------------------------------------
-- Infirmary tab (user, 2026-12-01: "a tab for the hospital"):
--   left:  every patient with what put them there, a recovery bar and
--          their own Heal button
--   right: the doctor's card: Heal everyone, recent casualties
-- ---------------------------------------------------------

local INF_LEFT_W = 390
local INF_ROWS = 4
local healthButtons = {}
local patientRows, infirmary = {}, {}

local function BuildInfirmary(p)
    local left = DarkPanel(p, LEFT_X, -4, INF_LEFT_W, PAGE_H - 8)
    infirmary.title = Heading(left, "In the Infirmary", 12, -10, INF_LEFT_W - 24)
    infirmary.more = Font(left, "GameFontHighlightSmall", 0.7, 0.7, 0.7)
    infirmary.more:SetPoint("TOPRIGHT", left, "TOPRIGHT", -12, -11)
    infirmary.more:SetJustifyH("RIGHT")
    infirmary.empty = Font(left, "GameFontHighlight", 0.8, 0.8, 0.8)
    infirmary.empty:SetPoint("TOP", left, "TOP", 0, -120)
    infirmary.empty:SetWidth(INF_LEFT_W - 60)
    infirmary.empty:SetJustifyH("CENTER")
    for i = 1, INF_ROWS do
        local r = CreateFrame("Frame", nil, left)
        r:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -34 - (i - 1) * 70)
        r:SetWidth(INF_LEFT_W - 16)
        r:SetHeight(64)
        r:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        r:SetBackdropColor(0.15, 0.04, 0.04, 0.9)
        r:SetBackdropBorderColor(0.7, 0.15, 0.05, 0.9)          -- ACHIEVEMENTUI_REDBORDER
        r.button = CompanionButton(r, nil)
        r.button:SetPoint("TOPLEFT", r, "TOPLEFT", 12, -12)
        r.name = Font(r, "GameFontNormal")
        r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 62, -9)
        r.name:SetWidth(INF_LEFT_W - 16 - 62 - 100)
        r.cause = Font(r, "GameFontHighlightSmall", 0.75, 0.75, 0.75)
        r.cause:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
        r.cause:SetWidth(INF_LEFT_W - 16 - 62 - 100)
        r.bar = UI.ProgressBar(r, 64, -42, INF_LEFT_W - 16 - 64 - 14, 13)
        r.bar:SetStatusBarColor(0.75, 0.15, 0.1)
        r.heal = UI.Button(r, "Heal", 86, function(self)
            local c = self:GetParent().companion
            if c then Send("Heal", c.id) PlaySound("igMainMenuOptionCheckBoxOn") end
        end)
        r.heal:SetPoint("TOPRIGHT", r, "TOPRIGHT", -10, -9)
        r:Hide()
        patientRows[i] = r
    end

    -- Crew health: everyone, injured ones red (CompanionButton shows it).
    local hy = -34 - INF_ROWS * 70 - 10
    infirmary.healthTitle = Heading(left, "Crew health", 12, hy, INF_LEFT_W - 24)
    for i = 1, 24 do                          -- 3 rows of 8; more are counted in the title
        local col, row = (i - 1) % 8, math.floor((i - 1) / 8)
        local b = CompanionButton(left, nil)
        b:SetPoint("TOPLEFT", left, "TOPLEFT", 16 + col * 46, hy - 24 - row * 50)
        b.hint = nil
        healthButtons[i] = b
    end

    infirmary.card = UI.Card(p, LEFT_X + INF_LEFT_W + 8, -4, PAGE_W - 8 - INF_LEFT_W - 8, PAGE_H - 8, 110, true)
    infirmary.card.descLines = 4
    local cw = PAGE_W - 8 - INF_LEFT_W - 8
    local y0 = -(4 + 110 + 7 + 4 * 13 + 12)
    infirmary.historyTitle = Heading(infirmary.card, "Recent casualties", 16, y0, cw - 32)
    infirmary.history = {}
    for i = 1, 8 do
        local fs = Font(infirmary.card, "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", infirmary.card, "TOPLEFT", 20, y0 - 24 - (i - 1) * 18)
        fs:SetWidth(cw - 40)
        infirmary.history[i] = fs
    end
    local ry = y0 - 24 - 8 * 18 - 10
    infirmary.recordsTitle = Heading(infirmary.card, "Grimsby's records", 16, ry, cw - 32)
    infirmary.records = Font(infirmary.card, "GameFontHighlightSmall")
    infirmary.records:SetPoint("TOPLEFT", infirmary.card, "TOPLEFT", 20, ry - 24)
    infirmary.records:SetWidth(cw - 40)
    infirmary.records:SetJustifyV("TOP")
    infirmary.records:SetHeight(60)

    -- Recovery bars count down once a second while the tab is open.
    local tick = 0
    p:SetScript("OnUpdate", function(self, e)
        tick = tick + e
        if tick < 1 then return end
        tick = 0
        W.UpdatePatients()
    end)
end

function W.UpdatePatients()
    for _, r in ipairs(patientRows) do
        local c = r.companion
        if c and r:IsShown() then
            local left = Seconds(c.healsIn)
            local total = math.max(1, c.healTotal or c.healsIn or 1)
            r.bar:SetMinMaxValues(0, total)
            r.bar:SetValue(math.max(0, total - left))
            if left <= 0 then
                r.bar.text:SetText("Fit again")
                r.heal:Hide()
            else
                r.bar.text:SetText("Fit again in " .. Duration(left))
                r.heal:Show()
            end
        end
    end
end

function RefreshInfirmary()
    if not state or not patientRows[1] then return end
    local patients, cost = {}, 0
    for _, c in ipairs(state.companions) do
        if c.status == "infirmary" then
            table.insert(patients, c)
            cost = cost + (c.healCost or 0)
        end
    end
    table.sort(patients, function(a, b) return (a.healsIn or 0) < (b.healsIn or 0) end)
    infirmary.title:SetText(string.format("In the Infirmary  |cffffffff%d|r", #patients))
    infirmary.more:SetText(#patients > INF_ROWS and ("+" .. (#patients - INF_ROWS) .. " more") or "")
    if #patients == 0 then
        infirmary.empty:SetText("Nobody here. Your crew is suspiciously healthy.\n\nDangerous and deadly missions fill "
            .. "these beds.")
        infirmary.empty:Show()
    else
        infirmary.empty:Hide()
    end
    for i = 1, INF_ROWS do
        local r, c = patientRows[i], patients[i]
        r.companion = c
        if c then
            r.button:Set(c)
            r.button.timer:SetText("")
            r.name:SetText(RarityHex(c.rarity) .. c.name .. "|r")
            r.cause:SetText("Left for dead on " .. (c.injuredOn or "a job"))
            r.heal:SetText("Heal (" .. (c.healCost or 0) .. ")")
            r:Show()
        else
            r:Hide()
        end
    end
    W.UpdatePatients()

    local healthy = 0
    for _, c in ipairs(state.companions) do
        if c.status ~= "infirmary" then healthy = healthy + 1 end
    end
    for i = 1, #healthButtons do
        local c = state.companions[i]
        healthButtons[i]:Set(c)
        if c then healthButtons[i].timer:SetText("") end
    end
    local hidden = #state.companions - #healthButtons
    infirmary.healthTitle:SetText(string.format("Crew health  |cff40ff40%d fit|r  |cffff4040%d hurt|r%s", healthy,
        #state.companions - healthy, hidden > 0 and ("  |cffaaaaaa+" .. hidden .. " not shown|r") or ""))

    local rec = state.records or {}
    local lines = { string.format("Casualties so far: |cffffffff%d|r", rec.total or 0) }
    if rec.patient then
        table.insert(lines, string.format("Most frequent patient: %s%s|r (%d %s)", RarityHex(rec.patient.rarity or 1),
            rec.patient.name, rec.patient.count, rec.patient.count == 1 and "time" or "times"))
    end
    if rec.mission then
        table.insert(lines, string.format("Deadliest job: |cffffffff%s|r (%d %s)", rec.mission.name, rec.mission.count,
            rec.mission.count == 1 and "casualty" or "casualties"))
    end
    infirmary.records:SetText(table.concat(lines, "\n"))

    local def = {
        painting = "PriestHoly",
        icon = "Interface\\Icons\\INV_Misc_Bandage_12",
        kicker = "THE INFIRMARY",
        title = "Doc Grimsby's Infirmary",
        chip = #patients > 0 and (#patients .. (#patients == 1 and " patient" or " patients")) or "Empty beds",
        chipColor = #patients > 0 and { 1, 0.3, 0.3 } or { 0.5, 1, 0.5 },
        desc = "\"Left for dead\" is a diagnosis, not a verdict. Your cutthroats get up again by themselves, or "
            .. "sooner if you pay. Grimsby doesn't ask what happened. He charges extra for that.",
        buttons = {},
    }
    if #patients > 0 then
        def.buttons = { { "Heal everyone (" .. cost .. " Plunder)", function()
            Send("HealAll")
            PlaySound("igMainMenuOptionCheckBoxOn")
        end } }
    end
    infirmary.card:Set(def)
    local list = state.casualties or {}
    for i = 1, 8 do
        local e = list[i]
        if e then
            infirmary.history[i]:SetText(string.format("%s%s|r  |cffaaaaaa%s, %s ago|r", RarityHex(e.rarity or 1),
                e.name or "?", e.mission or "?", Duration(e.ago or 0)))
        elseif i == 1 then
            infirmary.history[i]:SetText("|cff808080No casualties yet. Give it time.|r")
        else
            infirmary.history[i]:SetText("")
        end
    end
end

-- ---------------------------------------------------------
-- Training tab (user, 2026-12-01: promotion first; up to 3 at a time,
-- time grows with level, injuries come with training):
--   left:  the yard (3 places, countdowns) and the crew to pick from
--   right: the drill sergeant's card for the selected cutthroat
-- ---------------------------------------------------------

local YARD_W = 390
local yardRows, traineeButtons, yardUI = {}, {}, {}
local MAX_YARD = 5                            -- Training Yard level 5

-- 3 places in one column; 4-5 (Training Yard) in two columns, same height.
local function LayoutYard(n)
    n = math.max(3, math.min(#yardRows, n or 3))
    if yardRows.layoutN == n then return end
    yardRows.layoutN = n
    local two = n > 3
    local w = two and math.floor((YARD_W - 16 - 6) / 2) or (YARD_W - 16)
    for i, r in ipairs(yardRows) do
        local col, row = 0, i - 1
        if two then col, row = (i - 1) % 2, math.floor((i - 1) / 2) end
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", r:GetParent(), "TOPLEFT", 8 + col * (w + 6), -34 - row * 70)
        r:SetWidth(w)
        r.name:SetWidth(w - 62 - 12)
        r.bar:SetWidth(w - 64 - 14)
        r.free:SetText(two and "A free place" or "A free place in the yard")
    end
end
local trainPlan = nil      -- { companion, kind = promote/learn/rank/swap, skill, old }

local function BuildTraining(p)
    local left = DarkPanel(p, LEFT_X, -4, YARD_W, PAGE_H - 8)
    yardUI.title = Heading(left, "The Yard", 12, -10, YARD_W - 24)
    for i = 1, MAX_YARD do
        local r = CreateFrame("Frame", nil, left)
        r:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -34 - (i - 1) * 70)
        r:SetWidth(YARD_W - 16)
        r:SetHeight(64)
        r:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        r:SetBackdropColor(0.12, 0.09, 0.03, 0.9)
        r:SetBackdropBorderColor(1, 0.675, 0.125, 0.8)       -- ACHIEVEMENTUI_GOLDBORDER
        r.button = CompanionButton(r, nil)
        r.button:SetPoint("TOPLEFT", r, "TOPLEFT", 12, -12)
        r.name = Font(r, "GameFontNormal")
        r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 62, -9)
        r.name:SetWidth(YARD_W - 16 - 62 - 12)
        r.step = Font(r, "GameFontHighlightSmall")
        r.step:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
        r.bar = UI.ProgressBar(r, 64, -42, YARD_W - 16 - 64 - 14, 13)
        r.bar:SetStatusBarColor(0.85, 0.65, 0.1)
        r.free = Font(r, "GameFontDisable")
        r.free:SetPoint("CENTER", r, "CENTER", 0, 0)
        r.free:SetJustifyH("CENTER")
        r.free:SetText("A free place in the yard")
        if i > 3 then r:Hide() end
        yardRows[i] = r
    end
    LayoutYard(3)
    local gy = -34 - 3 * 70 - 10
    yardUI.crewTitle = Heading(left, "Pick a cutthroat", 12, gy, YARD_W - 24)
    for i = 1, MAX_ROSTER do
        local col, row = (i - 1) % 8, math.floor((i - 1) / 8)
        local b = CompanionButton(left, function(self)
            if self.companion then
                selectedTrainee = self.companion.id
                PlaySound("igMainMenuOptionCheckBoxOn")
                RefreshTraining()
            end
        end)
        b:SetPoint("TOPLEFT", left, "TOPLEFT", 16 + col * 46, gy - 24 - row * 52)
        b.hint = "Click: see the promotion."
        traineeButtons[i] = b
    end

    -- The drill sergeant's card: promotion, the three skill slots, and
    -- the plan (pick a skill / what it takes); the card's button confirms.
    local cw = PAGE_W - 8 - YARD_W - 8
    yardUI.card = UI.Card(p, LEFT_X + YARD_W + 8, -4, cw, PAGE_H - 8, 110, true)
    yardUI.card.descLines = 3
    local cx = 16
    local y0 = -(4 + 110 + 7 + 3 * 13 + 12)
    yardUI.promoTitle = Heading(yardUI.card, "Promotion", cx, y0, cw - 2 * cx)
    yardUI.promo = Font(yardUI.card, "GameFontHighlightSmall")
    yardUI.promo:SetPoint("TOPLEFT", yardUI.card, "TOPLEFT", cx + 4, y0 - 24)
    yardUI.promo:SetWidth(cw - 2 * cx - 8 - 96)
    yardUI.promo:SetHeight(26)
    yardUI.promo:SetJustifyV("TOP")
    yardUI.promoButton = UI.Button(yardUI.card, "Promote", 88, function()
        W.PlanTraining({ kind = "promote" })
    end)
    yardUI.promoButton:SetPoint("TOPRIGHT", yardUI.card, "TOPRIGHT", -cx - 2, y0 - 22)

    local ys = y0 - 24 - 26 - 10
    yardUI.skillsTitle = Heading(yardUI.card, "Skills", cx, ys, cw - 2 * cx)
    yardUI.slots = {}
    for i = 1, 3 do
        local y = ys - 26 - (i - 1) * 40
        local b = SkillButton(yardUI.card, 30, nil)
        b:SetPoint("TOPLEFT", yardUI.card, "TOPLEFT", cx + 8, y)
        b.label = Font(yardUI.card, "GameFontHighlightSmall")
        b.label:SetPoint("TOPLEFT", b, "TOPRIGHT", 12, 1)
        b.label:SetWidth(cw - 2 * cx - 30 - 20 - 136)
        b.label:SetHeight(32)
        b.label:SetJustifyV("TOP")
        b.swap = UI.Button(yardUI.card, "Swap", 58, function(self)
            if self.skillId then W.PlanTraining({ kind = "swap", old = self.skillId }) end
        end)
        b.swap:SetPoint("TOPRIGHT", yardUI.card, "TOPRIGHT", -cx - 2, y - 4)
        b.act = UI.Button(yardUI.card, "Rank up", 66, function(self)
            if self.plan then W.PlanTraining(self.plan) end
        end)
        b.act:SetPoint("RIGHT", b.swap, "LEFT", -4, 0)
        yardUI.slots[i] = b
    end

    local yp = ys - 26 - 3 * 40 - 4
    yardUI.planTitle = Heading(yardUI.card, "Plan", cx, yp, cw - 2 * cx)
    yardUI.choices = {}
    for i = 1, 6 do
        local b = SkillButton(yardUI.card, 30, function(self)
            if self.def then
                W.PickSkill(self.def.id)
                PlaySound("igMainMenuOptionCheckBoxOn")
            end
        end)
        b:SetPoint("TOPLEFT", yardUI.card, "TOPLEFT", cx + 8 + (i - 1) * 44, yp - 26)
        b:Hide()
        yardUI.choices[i] = b
    end
    yardUI.plan = Font(yardUI.card, "GameFontHighlightSmall")
    yardUI.plan:SetPoint("TOPLEFT", yardUI.card, "TOPLEFT", cx + 4, yp - 24)
    yardUI.plan:SetWidth(cw - 2 * cx - 8)
    yardUI.plan:SetHeight(56)
    yardUI.plan:SetJustifyV("TOP")

    local tick = 0
    p:SetScript("OnUpdate", function(self, e)
        tick = tick + e
        if tick < 1 then return end
        tick = 0
        W.UpdateYard()
    end)
end

function W.UpdateYard()
    for _, r in ipairs(yardRows) do
        local c = r.companion
        if c and r:IsShown() then
            local left = Seconds(c.trainEndsIn)
            local total = math.max(1, c.trainTotal or 1)
            r.bar:SetMinMaxValues(0, total)
            r.bar:SetValue(math.max(0, total - left))
            r.bar.text:SetText(left <= 0 and "Done, coming out now" or ("Done in " .. Duration(left)))
        end
    end
end

function RefreshTraining()
    if not state or not yardRows[1] then return end
    local inYard = {}
    for _, c in ipairs(state.companions) do
        if c.status == "training" then table.insert(inYard, c) end
    end
    yardUI.title:SetText(string.format("The Yard  |cffffffff%d / %d|r", #inYard, state.yardSlots or 3))
    local places = math.max(state.yardSlots or 3, #inYard)
    LayoutYard(places)
    for i = 1, #yardRows do
        local r, c = yardRows[i], inYard[i]
        r.companion = c
        if i > math.max(3, places) then
            r:Hide()
        else
            r:Show()
        end
        if c then
            r.button:Set(c)
            r.button.timer:SetText("")
            r.button:Show()
            r.name:SetText(RarityHex(c.rarity) .. c.name .. "|r")
            if (c.trainKind or "promote") == "promote" then
                r.step:SetText(RarityHex(c.rarity) .. RARITY_NAMES[c.rarity] .. "|r  ->  " .. RarityHex(c.trainTo or 1)
                    .. (RARITY_NAMES[c.trainTo or 0] or "?") .. "|r")
            else
                local t = W.TrainingText(c)
                r.step:SetText("|cffffd100" .. t:sub(1, 1):upper() .. t:sub(2) .. "|r")
            end
            r.bar:Show()
            r.free:Hide()
        else
            r.button:Hide()
            r.name:SetText("")
            r.step:SetText("")
            r.bar:Hide()
            r.free:Show()
        end
    end
    W.UpdateYard()

    -- Everyone not in the yard; idle ones first, then by level.
    local list = {}
    for _, c in ipairs(state.companions) do
        if c.status ~= "training" then table.insert(list, c) end
    end
    table.sort(list, function(a, b)
        local ra = a.status == "idle" and 0 or 1
        local rb = b.status == "idle" and 0 or 1
        if ra ~= rb then return ra < rb end
        if a.level ~= b.level then return a.level > b.level end
        return a.id < b.id
    end)
    local idleCount = 0
    for _, c in ipairs(list) do if c.status == "idle" then idleCount = idleCount + 1 end end
    yardUI.crewTitle:SetText(string.format("Pick a cutthroat  |cffaaaaaa%d free|r", idleCount))
    local found = false
    for i = 1, #traineeButtons do
        local b, c = traineeButtons[i], list[i]
        b:Set(c)
        b.hint = "Click: promote or teach skills."
        if c then
            if c.id == selectedTrainee then found = true b.check:Show() else b.check:Hide() end
        end
    end
    if not found then
        selectedTrainee = list[1] and list[1].id or nil
        trainPlan = nil
        if traineeButtons[1].companion then traineeButtons[1].check:Show() end
    end

    local c = selectedTrainee and CompanionById(selectedTrainee)
    if trainPlan and (not c or trainPlan.companion ~= c.id) then trainPlan = nil end
    local def = {
        painting = "WarriorArms",
        icon = "Interface\\Icons\\Ability_Warrior_BattleShout",
        kicker = "THE TRAINING YARD",
        title = "Sergeant Krull's Yard",
        desc = string.format("Krull promotes thugs and teaches them dirty tricks. Up to %d at once, paid up front, "
            .. "always finished; some come back needing a doctor.", state.yardSlots or 3),
        buttons = {},
    }
    local show = c ~= nil
    for _, k in ipairs({ "promoTitle", "promo", "skillsTitle", "planTitle", "plan" }) do
        if show then yardUI[k]:Show() else yardUI[k]:Hide() end
        if yardUI[k].line then if show then yardUI[k].line:Show() else yardUI[k].line:Hide() end end
    end
    if not show then
        yardUI.promoButton:Hide()
        for i = 1, 3 do
            local b = yardUI.slots[i]
            b:Hide() b.label:Hide() b.act:Hide() b.swap:Hide()
        end
        for i = 1, 6 do yardUI.choices[i]:Hide() end
        def.chip = "Nobody to train"
        yardUI.card:Set(def)
        return
    end
    def.chip = RarityHex(c.rarity) .. c.name .. "|r, level " .. c.level

    -- Why an action can't start now (nil = it can).
    local function Blocked(cost)
        if c.status ~= "idle" then return c.name .. " isn't free right now." end
        if #inYard >= (state.yardSlots or 3) then return "The yard is full." end
        if (state.plunder or 0) < cost then
            return string.format("Not enough Plunder (%d of %d).", state.plunder or 0, cost)
        end
        return nil
    end

    -- Promotion: one line and a button.
    local p = c.promote or { max = true }
    if p.max then
        yardUI.promo:SetText("|cffa335eeEpic|r: nothing left to promote.")
        yardUI.promoButton:Hide()
    else
        yardUI.promo:SetText(string.format("%s%s|r -> %s%s|r\n%s", RarityHex(c.rarity), RARITY_NAMES[c.rarity],
            RarityHex(p.to), RARITY_NAMES[p.to], p.ready and string.format("%s, %d Plunder, %d%% risk",
                Duration(p.seconds), p.plunder, p.injury) or ("|cff808080from level " .. p.minLevel .. "|r")))
        yardUI.promoButton:Show()
        yardUI.promoButton:Enable()
    end

    -- Skill slots: Rank up / Learn, Swap.
    local st = c.skillTrain or { rank = {} }
    yardUI.skillsTitle:SetText(string.format("Skills  |cffaaaaaa%d / %d slots|r", #(c.skills or {}), c.slots or 1))
    local bySlot = {}
    for _, sk in ipairs(c.skills or {}) do bySlot[sk.slot] = sk end
    for i = 1, 3 do
        local b, sk = yardUI.slots[i], bySlot[i]
        local sdef = sk and SkillDef(sk.id)
        b.act.plan, b.swap.skillId = nil, nil
        b.check:Hide()
        if sdef then
            b:Set(sdef, sk.rank)
            b.label:SetText("|cffffd100" .. sdef.name .. "|r  |cffffffff" .. sk.rank .. "/3|r\n" .. SkillShort(sdef, sk.rank))
            local r = st.rank and (st.rank[sk.id] or st.rank[tostring(sk.id)])
            b.act:SetText(r and ("Rank " .. r.to) or "Max")
            b.act.plan = r and { kind = "rank", skill = sk.id } or nil
            if r and r.ready then b.act:Enable() else b.act:Disable() end
            b.act:Show()
            b.swap.skillId = sk.id
            if st.swap then b.swap:Enable() else b.swap:Disable() end
            b.swap:Show()
            if trainPlan and ((trainPlan.kind == "rank" and trainPlan.skill == sk.id)
                or (trainPlan.kind == "swap" and trainPlan.old == sk.id)) then
                b.check:Show()
            end
        elseif i <= (c.slots or 1) then
            b:SetEmpty("A free skill slot", "Learn a skill here.")
            b.label:SetText("|cff808080Free slot|r")
            b.act:SetText("Learn")
            b.act.plan = { kind = "learn" }
            if st.learn then b.act:Enable() else b.act:Disable() end
            b.act:Show()
            b.swap:Hide()
            if trainPlan and trainPlan.kind == "learn" then b.check:Show() end
        else
            b:SetEmpty("A locked skill slot", "Opens when " .. c.name .. " is promoted to " .. NEEDS_FOR_SLOT[i] .. ".", true)
            b.label:SetText("|cff808080Opens at " .. NEEDS_FOR_SLOT[i] .. "|r")
            b.act:Hide()
            b.swap:Hide()
        end
        b.label:Show()
    end

    -- The plan: what was picked, what it takes, and the card's button.
    for i = 1, 6 do yardUI.choices[i]:Hide() end
    local plan = trainPlan
    if not plan then
        yardUI.planTitle:SetText("Plan")
        yardUI.plan:ClearAllPoints()
        yardUI.plan:SetPoint("TOPLEFT", yardUI.planTitle, "BOTTOMLEFT", 4, -10)
        yardUI.plan:SetText("|cff808080Pick what " .. c.name .. " should train: Promote, Learn a skill for a free slot, "
            .. "Rank up a skill, or Swap one for another.|r")
        yardUI.card:Set(def)
        return
    end

    local info, label, why, args
    if plan.kind == "promote" then
        info = not p.max and p or nil
        if info then
            yardUI.planTitle:SetText("Promote to " .. RarityHex(p.to) .. RARITY_NAMES[p.to] .. "|r")
            label = "Promote (" .. p.plunder .. " Plunder)"
            why = (not p.ready) and string.format("%s needs level %d (now %d).", c.name, p.minLevel, c.level)
                or Blocked(p.plunder)
            local bonus = ({ 0, 3, 6 })[p.to] or 0
            yardUI.plan:ClearAllPoints()
            yardUI.plan:SetPoint("TOPLEFT", yardUI.planTitle, "BOTTOMLEFT", 4, -10)
            yardUI.plan:SetText(string.format("Counts as level |cffffffff%d|r on missions and opens skill slot %d.\n"
                .. "Takes |cffffffff%s|r, |cffff8040%d%%|r risk of the Infirmary (%s).%s", c.level + bonus,
                math.min(3, (c.slots or 1) + 1), Duration(p.seconds), p.injury, Duration(p.injurySeconds),
                why and ("\n|cffff4040" .. why .. "|r") or ""))
            args = { "Train", c.id }
        end
    elseif plan.kind == "rank" then
        local r = st.rank and (st.rank[plan.skill] or st.rank[tostring(plan.skill)])
        local sdef = SkillDef(plan.skill)
        if r and sdef then
            info = r
            yardUI.planTitle:SetText(sdef.name .. " rank " .. r.to)
            label = "Rank up (" .. r.plunder .. " Plunder)"
            why = (not r.ready) and string.format("%s needs level %d for rank %d.", c.name, r.minLevel, r.to)
                or Blocked(r.plunder)
            yardUI.plan:ClearAllPoints()
            yardUI.plan:SetPoint("TOPLEFT", yardUI.planTitle, "BOTTOMLEFT", 4, -10)
            yardUI.plan:SetText(string.format("%s  ->  |cff40ff40%s|r\nTakes |cffffffff%s|r, |cffff8040%d%%|r risk of "
                .. "the Infirmary.%s", SkillShort(sdef, r.to - 1), SkillShort(sdef, r.to), Duration(r.seconds),
                r.injury, why and ("\n|cffff4040" .. why .. "|r") or ""))
            args = { "TrainSkill", c.id, "rank", sdef.id }
        end
    else
        -- learn / swap: pick one of the choices.
        local base = plan.kind == "learn" and st.learn or st.swap
        if base then
            info = base
            local old = plan.old and SkillDef(plan.old)
            yardUI.planTitle:SetText(plan.kind == "learn" and "Learn: pick a skill"
                or ("Swap " .. (old and old.name or "?") .. " for:"))
            for i = 1, 6 do
                local id = base.choices and base.choices[i]
                local cdef = id and SkillDef(id)
                local b = yardUI.choices[i]
                if cdef then
                    b:Set(cdef, nil, "Click: pick it.")
                    if plan.skill == cdef.id then b.check:Show() else b.check:Hide() end
                else
                    b:Hide()
                end
            end
            local pick = plan.skill and SkillDef(plan.skill)
            why = Blocked(base.plunder)
            yardUI.plan:ClearAllPoints()
            yardUI.plan:SetPoint("TOPLEFT", yardUI.planTitle, "BOTTOMLEFT", 4, -50)
            yardUI.plan:SetText(string.format("%sTakes |cffffffff%s|r, |cffff8040%d%%|r risk.%s%s",
                pick and ("|cffffd100" .. pick.name .. "|r: " .. SkillShort(pick, 1) .. ". ") or "",
                Duration(base.seconds), base.injury,
                plan.kind == "swap" and " The old skill is forgotten." or "",
                why and ("\n|cffff4040" .. why .. "|r") or ""))
            if pick then
                label = (plan.kind == "learn" and "Learn " or "Swap to ") .. pick.name .. " (" .. base.plunder .. ")"
                args = { "TrainSkill", c.id, plan.kind, pick.id, plan.old }
            end
        end
    end
    if not info then
        trainPlan = nil
        yardUI.planTitle:SetText("Plan")
        yardUI.plan:SetText("")
    elseif label and args and not why then
        def.buttons = { { label, function()
            Send(unpack(args))
            trainPlan = nil
            PlaySound("ReadyCheck")
        end } }
    end
    yardUI.card:Set(def)
end

-- The Training tab's plan (one cutthroat at a time).
function W.PlanTraining(plan)
    if not selectedTrainee then return end
    plan.companion = selectedTrainee
    trainPlan = plan
    PlaySound("igMainMenuOptionCheckBoxOn")
    RefreshTraining()
end

function W.PickSkill(id)
    if trainPlan and (trainPlan.kind == "learn" or trainPlan.kind == "swap") then
        trainPlan.skill = id
        RefreshTraining()
    end
end

-- ---------------------------------------------------------
-- Hideout tab (v3, 2026-12-03). v1 "cheap"; v2 (loading screen, pins)
-- out: loading screens and dungeon art carry the WoW logo, and the
-- user wants "a nice tree" on maps (the crew goes on expeditions).
-- The account's base, shared by all its characters (server:
-- Warband.GetHideout -> state.hideout). Assets: knowledge base
-- systems/aio/client-assets.md (checked in the client's DBCs or
-- Blizzard's FrameXML).
--   map:    the Westfall world map (Defias country), darkened
--   tree:   the talent-tree look: square talent buttons (gold slot =
--           built), rank badge, the cooldown sweep while building,
--           Blizzard's talent branches and arrows (lit = built). Every
--           branch grows from the Den: the Den is the only gate.
--   top:    title, Den level, builders as round medallions
--   panel:  gold dialog frame with the loot frame's dragon; the
--           building's own zone map (warband_buildings.art), level track
--           1-5, "now >> next" per effect, price / time / Den, button
-- ---------------------------------------------------------

local HIDEOUT_MAP = "Westfall"
local BRANCHES = "Interface\\TalentFrame\\UI-TalentBranches"
local ARROWS = "Interface\\TalentFrame\\UI-TalentArrows"
-- TalentFrameBase.lua: [1] = lit, [-1] = dark.
local BRANCH_V = { [1] = { 0, 0.125, 0, 0.484375 }, [-1] = { 0, 0.125, 0.515625, 1.0 } }
local BRANCH_H = { [1] = { 0.2578125, 0.3828125, 0, 0.5 }, [-1] = { 0.2578125, 0.3828125, 0.5, 1.0 } }
local ARROW_DOWN = { [1] = { 0, 0.5, 0, 0.5 }, [-1] = { 0, 0.5, 0.5, 1.0 } }
local RING = "Interface\\Minimap\\MiniMap-TrackingBorder"
local POI_GLOW = "Interface\\WorldMap\\UI-QuestPoi-IconGlow"
local RANK_BORDER = "Interface\\TalentFrame\\TalentFrame-RankBorder"
local BUILDER_ICON = "Interface\\Icons\\Trade_BlackSmithing"
local CLOCK_ICON = "Interface\\Icons\\INV_Misc_PocketWatch_01"
local CHECK_YES = "Interface\\RaidFrame\\ReadyCheck-Ready"
local CHECK_NO = "Interface\\RaidFrame\\ReadyCheck-NotReady"

local HIDE_PANEL_W = 300
local HIDE_MAP_W = PAGE_W - HIDE_PANEL_W - 4
local nodes, hideUI = {}, {}

-- The tree: row and x (in the tree area) per building code; parent =
-- what the branch hangs from (the drawing only: the Den is the gate).
local TREE = {
    den = { 1, 227 },
    barracks = { 2, 62, "den" }, war_room = { 2, 172, "den" }, infirmary = { 2, 282, "den" },
    training_yard = { 2, 392, "den" },
    tavern = { 3, 117, "den" }, vault = { 3, 227, "den" }, mess_hall = { 3, 337, "den" },
    walls = { 4, 172, "vault" }, watchtower = { 4, 282, "vault" },
}
local ROW_Y = { 104, 206, 306, 406 }          -- node centres
local BAR_Y = { [2] = 167, [3] = 268, [4] = 368 }

-- A WorldMap zone (12 tiles of 256, 1002 x 668 used) covering w x h,
-- cut around (fx, fy) in 0..1. Returns false if the client lacks it.
local MAP_W, MAP_H = 1002, 668
local function DrawMap(texs, holder, zone, w, h, fx, fy)
    local scale = math.max(w / MAP_W, h / MAP_H)
    local vw, vh = w / scale, h / scale
    local vx = math.max(0, math.min(MAP_W - vw, (fx or 0.5) * MAP_W - vw / 2))
    local vy = math.max(0, math.min(MAP_H - vh, (fy or 0.5) * MAP_H - vh / 2))
    for i = 1, 12 do
        local t = texs[i]
        local tx, ty = ((i - 1) % 4) * 256, math.floor((i - 1) / 4) * 256
        local x0, x1 = math.max(tx, vx), math.min(tx + 256, vx + vw)
        local y0, y1 = math.max(ty, vy), math.min(ty + 256, vy + vh)
        if x1 <= x0 or y1 <= y0 then
            t:Hide()
        else
            if not t:SetTexture("Interface\\WorldMap\\" .. zone .. "\\" .. zone .. i) then return false end
            t:SetTexCoord((x0 - tx) / 256, (x1 - tx) / 256, (y0 - ty) / 256, (y1 - ty) / 256)
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", holder, "TOPLEFT", (x0 - vx) * scale, -(y0 - vy) * scale)
            t:SetWidth((x1 - x0) * scale)
            t:SetHeight((y1 - y0) * scale)
            t:Show()
        end
    end
    return true
end

local function MapTextures(frame, layer, n)
    local list = {}
    for i = 1, n or 12 do list[i] = Tex(frame, layer) end
    return list
end
local selectedBuilding = nil

-- Effect keys (warband_building_effects) in reading order, with a label
-- and how a value reads.
local EFFECT_ORDER = { "max_building_level", "builders", "roster_cap", "max_running", "board_slots", "heal_time_pct",
    "heal_cost_pct", "yard_slots", "train_time_pct", "free_contract_days", "free_contract_rare_pct",
    "free_contract_epic_pct", "companion_xp_pct", "plunder_protected_pct" }
local EFFECT = {
    max_building_level = { "Highest building level", "%d" },
    builders = { "Builders", "%d" },
    roster_cap = { "Room for cutthroats", "%d" },
    max_running = { "Missions out at once", "%d" },
    board_slots = { "Offers on the board", "%d" },
    heal_time_pct = { "Healing time", "%d%%" },
    heal_cost_pct = { "Doctor's price", "%d%%" },
    yard_slots = { "Places in the yard", "%d" },
    train_time_pct = { "Training time", "%d%%" },
    free_contract_days = { "Free contract every", "%d days" },
    free_contract_rare_pct = { "Chance it is Rare", "%d%%" },
    free_contract_epic_pct = { "Chance it is Epic", "%d%%" },
    companion_xp_pct = { "Cutthroat XP", "%d%%" },
    plunder_protected_pct = { "Plunder safe from raids", "%d%%" },
}

local function BuildingById(id)
    local h = state and state.hideout
    for _, b in ipairs(h and h.buildings or {}) do
        if b.id == id then return b end
    end
    return nil
end

-- A round icon in the minimap-button ring (recipe of
-- ChaosUI.CreateMinimapButton: 20 px icon at 7,-5 in a 53 px ring).
local function Medallion(parent, size, layer)
    local m = CreateFrame("Frame", nil, parent)
    m:SetWidth(size)
    m:SetHeight(size)
    m.icon = Tex(m, layer or "ARTWORK")
    m.icon:SetAllPoints(m)
    local k = size / 20
    m.ring = Tex(m, "OVERLAY", RING, 53 * k, 53 * k)
    m.ring:SetPoint("TOPLEFT", m, "TOPLEFT", -7 * k, 5 * k)
    function m:SetIcon(path, grey)
        SetPortraitToTexture(self.icon, path)
        self.icon:SetDesaturated(grey and true or false)
        local v = grey and 0.55 or 1
        self.icon:SetVertexColor(v, v, v)
    end
    return m
end

StaticPopupDialogs = StaticPopupDialogs or {}
StaticPopupDialogs["CHAOS_WARBAND_STOP_BUILD"] = {
    text = "Stop building %s?\nYou get %s Plunder back; the rest stays with the builders.",
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = function(self, data)
        if data then Send("CancelBuild", data) PlaySound("igQuestCancel") end
    end,
    timeout = 0, whileDead = 1, hideOnEscape = 1,
}

local function SelectBuilding(id)
    if selectedBuilding ~= id then
        selectedBuilding = id
        PlaySound("igMainMenuOptionCheckBoxOn")
    end
    RefreshHideout()
end

local function BuildingTooltip(owner, b)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(b.name, 1, 0.82, 0)
    if not b.enabled then
        GameTooltip:AddLine("Comes with raids and defense.", 0.6, 0.6, 0.6, true)
    else
        GameTooltip:AddLine(b.level > 0 and ("Level " .. b.level .. " of " .. b.maxLevel) or "Empty plot", 1, 1, 1)
        if b.level > 0 and b.levelText then GameTooltip:AddLine(b.levelText, 0.5, 1, 0.5, true) end
        if b.upgradingTo then
            GameTooltip:AddLine("Building level " .. b.upgradingTo .. ": " .. Duration(Seconds(b.endsIn)) .. " left",
                1, 0.82, 0)
        elseif b.next then
            GameTooltip:AddLine("Next: " .. (b.next.text or ""), 0.6, 0.8, 1, true)
            if b.next.problem then GameTooltip:AddLine(b.next.problem, 1, 0.3, 0.3, true) end
        end
    end
    GameTooltip:AddLine("Click: details.", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

-- A building as a talent button with its name and status under it.
local function Node(parent)
    local n = CreateFrame("Button", nil, parent)
    n:SetWidth(40)
    n:SetHeight(40)
    n.slot = Tex(n, "BACKGROUND", "Interface\\Buttons\\UI-EmptySlot-White", 70, 70)
    n.slot:SetPoint("CENTER", n, "CENTER", 0, 0)
    n.icon = Tex(n, "BORDER")
    n.icon:SetAllPoints(n)
    n.cooldown = CreateFrame("Cooldown", nil, n)
    n.cooldown:SetAllPoints(n.icon)
    n.ready = Tex(n, "OVERLAY", "Interface\\Buttons\\UI-ActionButton-Border", 70, 70)
    n.ready:SetPoint("CENTER", n, "CENTER", 0, 0)
    n.ready:SetBlendMode("ADD")
    n.check = Tex(n, "OVERLAY", "Interface\\Buttons\\CheckButtonHilight")
    n.check:SetAllPoints(n)
    n.check:SetBlendMode("ADD")
    n:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    -- Badge, lock and hammer above the cooldown sweep.
    local top = CreateFrame("Frame", nil, n)
    top:SetAllPoints(n)
    top:SetFrameLevel(n:GetFrameLevel() + 3)
    n.badge = Tex(top, "OVERLAY", RANK_BORDER, 32, 32)
    n.badge:SetPoint("CENTER", n, "BOTTOMRIGHT", 0, 0)
    n.rank = top:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    n.rank:SetPoint("CENTER", n.badge, "CENTER", 0, 0)
    n.lock = Tex(top, "OVERLAY", LOCK_TEX, 15, 18)
    n.lock:SetPoint("CENTER", n, "CENTER", 0, 0)
    n.hammer = Medallion(top, 14)
    n.hammer:SetPoint("CENTER", n, "TOPLEFT", 1, -1)
    n.hammer:SetIcon(BUILDER_ICON)
    n.name = Font(parent, "GameFontNormalSmall")
    n.name:SetPoint("TOP", n, "BOTTOM", 0, -5)
    n.name:SetWidth(104)
    n.name:SetJustifyH("CENTER")
    n.status = Font(parent, "GameFontHighlightSmall")
    n.status:SetPoint("TOP", n.name, "BOTTOM", 0, -1)
    n.status:SetWidth(104)
    n.status:SetJustifyH("CENTER")

    function n:Set(b)
        self.building = b
        if not b then self:Hide() self.name:Hide() self.status:Hide() return end
        local built = b.level > 0
        self.icon:SetTexture(b.icon)
        self.icon:SetDesaturated(not b.enabled or not built)
        local v = (b.enabled and built) and 1 or 0.6
        self.icon:SetVertexColor(v, v, v)
        if b.enabled and built then self.slot:SetVertexColor(1, 0.82, 0) else self.slot:SetVertexColor(0.45, 0.45, 0.45) end
        self.rank:SetText(b.level)
        if built then self.rank:Show() self.badge:Show() else self.rank:Hide() self.badge:Hide() end
        if b.enabled then self.lock:Hide() else self.lock:Show() end
        if b.upgradingTo then
            self.hammer:Show()
            local left, total = Seconds(b.endsIn), math.max(1, b.total or 1)
            self.cooldown:SetCooldown(GetTime() - (total - left), total)
            self.cooldown:Show()
        else
            self.hammer:Hide()
            self.cooldown:Hide()
        end
        local can = b.enabled and not b.upgradingTo and b.next and not b.next.problem
        if can then self.ready:Show() else self.ready:Hide() end
        if b.id == selectedBuilding then self.check:Show() else self.check:Hide() end
        self.name:SetText(b.name)
        if b.enabled then self.name:SetTextColor(1, 0.82, 0) else self.name:SetTextColor(0.55, 0.55, 0.55) end
        self:UpdateStatus()
        self:Show() self.name:Show() self.status:Show()
    end

    function n:UpdateStatus()
        local b = self.building
        if not b then return end
        if not b.enabled then
            self.status:SetText("|cff808080Coming later|r")
        elseif b.upgradingTo then
            local left = Seconds(b.endsIn)
            self.status:SetText("|cffffd100Lv " .. b.upgradingTo .. "|r  " .. (left <= 0 and "done" or UI.FormatTime(left)))
        elseif b.next then
            local hex = b.next.problem and "|cff999999" or "|cff40ff40"
            self.status:SetText(hex .. (b.level > 0 and "Upgrade: " or "Build: ") .. UI.FormatNumber(b.next.cost) .. "|r")
        else
            self.status:SetText("|cff40ff40Top level|r")
        end
    end

    n:SetScript("OnClick", function(self)
        if self.building then SelectBuilding(self.building.id) end
    end)
    n:SetScript("OnEnter", function(self)
        if self.building then BuildingTooltip(self, self.building) end
    end)
    n:SetScript("OnLeave", function() GameTooltip:Hide() end)
    n:Hide()
    return n
end

-- Branch pieces: a vertical or horizontal stretch of Blizzard's talent
-- branch, and the arrow into a node.
local function Branch(parent)
    local t = Tex(parent, "ARTWORK", BRANCHES)
    function t:Line(x1, y1, x2, y2, lit)
        local c = (x1 == x2) and BRANCH_V[lit and 1 or -1] or BRANCH_H[lit and 1 or -1]
        self:SetTexCoord(c[1], c[2], c[3], c[4])
        self:ClearAllPoints()
        if x1 == x2 then
            self:SetPoint("TOPLEFT", parent, "TOPLEFT", x1 - 16, -math.min(y1, y2))
            self:SetWidth(32)
            self:SetHeight(math.max(1, math.abs(y2 - y1)))
        else
            self:SetPoint("TOPLEFT", parent, "TOPLEFT", math.min(x1, x2), -(y1 - 16))
            self:SetWidth(math.max(1, math.abs(x2 - x1)))
            self:SetHeight(32)
        end
        self:Show()
    end
    return t
end

local function BuildHideout(p)
    local scene = CreateFrame("Frame", nil, p)
    scene:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
    scene:SetWidth(PAGE_W)
    scene:SetHeight(PAGE_H)
    hideUI.scene = scene
    -- The map under everything, darkened so the tree reads on it.
    hideUI.map = MapTextures(scene, "BACKGROUND")
    DrawMap(hideUI.map, scene, HIDEOUT_MAP, PAGE_W, PAGE_H, 0.45, 0.5)
    for _, t in ipairs(hideUI.map) do t:SetVertexColor(0.42, 0.38, 0.33) end
    local top = Tex(scene, "BORDER")
    top:SetPoint("TOPLEFT", scene, "TOPLEFT", 0, 0)
    top:SetWidth(HIDE_MAP_W)
    top:SetHeight(56)
    top:SetTexture(0, 0, 0, 0.5)
    local bottom = Tex(scene, "BORDER")
    bottom:SetPoint("BOTTOMLEFT", scene, "BOTTOMLEFT", 0, 0)
    bottom:SetWidth(HIDE_MAP_W)
    bottom:SetHeight(26)
    bottom:SetTexture(0, 0, 0, 0.55)

    -- Title and builders.
    hideUI.title = scene:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    hideUI.title:SetPoint("TOPLEFT", scene, "TOPLEFT", 14, -9)
    hideUI.title:SetText("The Hideout")
    hideUI.sub = Font(scene, "GameFontHighlightSmall", 0.8, 0.8, 0.8)
    hideUI.sub:SetPoint("TOPLEFT", hideUI.title, "BOTTOMLEFT", 1, -3)
    hideUI.buildersLabel = Font(scene, "GameFontNormalSmall")
    hideUI.buildersLabel:SetJustifyH("RIGHT")
    hideUI.builders = {}
    for i = 1, 3 do
        local m = Medallion(scene, 26)
        m:SetPoint("TOPRIGHT", scene, "TOPLEFT", HIDE_MAP_W - 22 - (i - 1) * 46, -7)
        m.time = Font(scene, "GameFontHighlightSmall")
        m.time:SetPoint("TOP", m, "BOTTOM", 0, -3)
        m.time:SetJustifyH("CENTER")
        m:EnableMouse(true)
        m:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            if self.building then
                GameTooltip:AddLine("Builder: on the " .. self.building.name, 1, 0.82, 0)
                GameTooltip:AddLine("Level " .. self.building.upgradingTo .. " in "
                    .. Duration(Seconds(self.building.endsIn)), 1, 1, 1)
            else
                GameTooltip:AddLine("Builder: free", 1, 0.82, 0)
                GameTooltip:AddLine("Pick a building and start an upgrade. The Den brings more builders.", 1, 1, 1,
                    true)
            end
            GameTooltip:Show()
        end)
        m:SetScript("OnLeave", function() GameTooltip:Hide() end)
        hideUI.builders[i] = m
    end

    -- The tree: branches under the nodes.
    hideUI.tree = CreateFrame("Frame", nil, scene)
    hideUI.tree:SetPoint("TOPLEFT", scene, "TOPLEFT", 0, 0)
    hideUI.tree:SetWidth(HIDE_MAP_W)
    hideUI.tree:SetHeight(PAGE_H)
    hideUI.branches, hideUI.arrows = {}, {}
    for i = 1, 24 do hideUI.branches[i] = Branch(hideUI.tree) hideUI.branches[i]:Hide() end
    for i = 1, 12 do
        local a = Tex(hideUI.tree, "OVERLAY", ARROWS, 32, 32)
        a:Hide()
        hideUI.arrows[i] = a
    end
    for i = 1, 12 do nodes[i] = Node(hideUI.tree) end

    hideUI.status = Font(scene, "GameFontHighlightSmall", 0.85, 0.85, 0.85)
    hideUI.status:SetPoint("BOTTOMLEFT", scene, "BOTTOMLEFT", 12, 8)
    hideUI.status:SetWidth(HIDE_MAP_W - 24)

    -- The building panel: gold dialog frame, dragon from the loot frame.
    local panel = CreateFrame("Frame", nil, scene)
    panel:SetPoint("TOPLEFT", scene, "TOPLEFT", HIDE_MAP_W, -2)
    panel:SetWidth(HIDE_PANEL_W - 2)
    panel:SetHeight(PAGE_H - 4)
    panel:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    panel:SetBackdropColor(0, 0, 0, 0.92)
    hideUI.panel = panel
    local PW = HIDE_PANEL_W - 2
    local IW = PW - 28                                     -- inner width

    -- Banner: a cut of the building's own zone map.
    local BH = 108
    hideUI.banner = CreateFrame("Frame", nil, panel)
    hideUI.banner:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -14)
    hideUI.banner:SetWidth(IW)
    hideUI.banner:SetHeight(BH)
    hideUI.bannerMap = MapTextures(hideUI.banner, "BORDER")
    local shade = Tex(panel, "ARTWORK")
    shade:SetPoint("BOTTOMLEFT", hideUI.banner, "BOTTOMLEFT", 0, 0)
    shade:SetWidth(IW)
    shade:SetHeight(30)
    shade:SetTexture(0, 0, 0, 0.65)
    local frameB = CreateFrame("Frame", nil, panel)
    frameB:SetPoint("TOPLEFT", hideUI.banner, "TOPLEFT", -3, 3)
    frameB:SetPoint("BOTTOMRIGHT", hideUI.banner, "BOTTOMRIGHT", 3, -3)
    frameB:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
    frameB:SetBackdropBorderColor(1, 0.82, 0, 0.9)
    hideUI.dragon = Tex(frameB, "OVERLAY", "Interface\\DialogFrame\\UI-DialogBox-Gold-Dragon", 96, 96)
    hideUI.dragon:SetPoint("TOPLEFT", panel, "TOPLEFT", -24, 4)

    hideUI.medal = Medallion(frameB, 44)
    hideUI.medal:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, -14 - BH + 22)
    hideUI.name = frameB:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    hideUI.name:SetPoint("BOTTOMLEFT", hideUI.banner, "BOTTOMLEFT", 62, 8)
    hideUI.name:SetWidth(IW - 66)
    hideUI.name:SetJustifyH("LEFT")
    hideUI.chip = frameB:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    hideUI.chip:SetPoint("TOPRIGHT", hideUI.banner, "TOPRIGHT", -6, -6)

    local y = -14 - BH - 26
    hideUI.desc = Font(panel, "GameFontHighlightSmall", 0.78, 0.74, 0.66)
    hideUI.desc:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, y)
    hideUI.desc:SetWidth(IW - 4)
    hideUI.desc:SetHeight(38)
    hideUI.desc:SetJustifyV("TOP")

    -- Level track: five rank badges on a gold line.
    y = y - 44
    local line = Tex(panel, "ARTWORK")
    line:SetTexture(1, 0.82, 0, 0.35)
    line:SetHeight(2)
    line:SetPoint("TOPLEFT", panel, "TOPLEFT", 30, y - 15)
    line:SetWidth(IW - 32)
    hideUI.track = {}
    local step = (IW - 32) / 4
    for i = 1, 5 do
        local t = CreateFrame("Frame", nil, panel)
        t:SetWidth(30)
        t:SetHeight(30)
        t:SetPoint("CENTER", panel, "TOPLEFT", 30 + (i - 1) * step, y - 16)
        t.tex = Tex(t, "ARTWORK", RANK_BORDER)
        t.tex:SetAllPoints(t)
        t.num = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        t.num:SetPoint("CENTER", t, "CENTER", 0, 0)
        t.num:SetText(i)
        t.glow = Tex(t, "BACKGROUND", POI_GLOW, 46, 46)
        t.glow:SetBlendMode("ADD")
        t.glow:SetPoint("CENTER", t, "CENTER", 0, 0)
        t:EnableMouse(true)
        t:SetScript("OnEnter", function(self)
            if not self.lv then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Level " .. self.lv.level, 1, 0.82, 0)
            GameTooltip:AddLine(self.lv.text or "", 1, 1, 1, true)
            if (self.lv.cost or 0) > 0 then
                GameTooltip:AddLine(UI.FormatNumber(self.lv.cost) .. " Plunder, " .. Duration(self.lv.seconds or 0),
                    0.7, 0.7, 0.7)
            end
            GameTooltip:Show()
        end)
        t:SetScript("OnLeave", function() GameTooltip:Hide() end)
        hideUI.track[i] = t
    end

    -- The next level: a divider, effects now >> next, the price.
    y = y - 40
    hideUI.nextTitle = Font(panel, "GameFontNormal")
    hideUI.nextTitle:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, y)
    local brk = Tex(panel, "ARTWORK", "Interface\\QuestFrame\\UI-HorizontalBreak", IW, 16)
    brk:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, y - 12)
    hideUI.effects = {}
    for i = 1, 3 do
        local l = Font(panel, "GameFontHighlightSmall", 0.75, 0.75, 0.75)
        l:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, y - 30 - (i - 1) * 16)
        l:SetWidth(140)
        local r = Font(panel, "GameFontHighlight")
        r:SetPoint("TOPRIGHT", panel, "TOPLEFT", 14 + IW - 4, y - 29 - (i - 1) * 16)
        r:SetJustifyH("RIGHT")
        hideUI.effects[i] = { label = l, value = r }
    end
    y = y - 30 - 3 * 16 - 8
    local function Cell(icon, x)
        local c = {}
        c.icon = Tex(panel, "ARTWORK", icon, 16, 16)
        c.icon:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
        c.text = Font(panel, "GameFontHighlightSmall")
        c.text:SetPoint("LEFT", c.icon, "RIGHT", 4, 0)
        return c
    end
    hideUI.cost = Cell(PLUNDER_ICON, 18)
    hideUI.time = Cell(CLOCK_ICON, 18 + 92)
    hideUI.den = Cell(CHECK_YES, 18 + 184)
    hideUI.problem = Font(panel, "GameFontHighlightSmall", 1, 0.3, 0.3)
    hideUI.problem:SetPoint("TOPLEFT", panel, "TOPLEFT", 18, y - 24)
    hideUI.problem:SetWidth(IW - 8)
    hideUI.problem:SetHeight(26)
    hideUI.problem:SetJustifyV("TOP")

    -- Construction (instead of the price) and the buttons.
    hideUI.bar = UI.ProgressBar(panel, 20, y - 2, IW - 12, 18)
    hideUI.bar:SetStatusBarColor(0.85, 0.65, 0.1)
    hideUI.button = UI.Button(panel, "Build", IW - 8, function()
        local b = BuildingById(selectedBuilding)
        if not b then return end
        if b.upgradingTo then
            if StaticPopup_Show then
                StaticPopup_Show("CHAOS_WARBAND_STOP_BUILD", b.name, tostring(b.refund or 0), b.id)
            else
                Send("CancelBuild", b.id)
            end
        elseif b.next and not b.next.problem then
            Send("Build", b.id)
            PlaySound("ReadyCheck")
        end
    end)
    hideUI.button:SetHeight(26)
    hideUI.button:SetPoint("BOTTOM", panel, "BOTTOM", 0, 16)

    local tick = 0
    p:SetScript("OnUpdate", function(self, e)
        tick = tick + e
        if tick < 1 then return end
        tick = 0
        W.UpdateHideout()
    end)
end

-- Countdowns once a second while the tab is open.
function W.UpdateHideout()
    for _, n in ipairs(nodes) do
        if n.building and n.building.upgradingTo and n:IsShown() then n:UpdateStatus() end
    end
    for _, m in ipairs(hideUI.builders or {}) do
        if m.building and m:IsShown() then
            local left = Seconds(m.building.endsIn)
            m.time:SetText(left <= 0 and "done" or UI.FormatTime(left))
        end
    end
    local b = selectedBuilding and BuildingById(selectedBuilding)
    if b and b.upgradingTo and hideUI.bar and hideUI.bar:IsShown() then
        local left = Seconds(b.endsIn)
        local total = math.max(1, b.total or 1)
        hideUI.bar:SetMinMaxValues(0, total)
        hideUI.bar:SetValue(math.max(0, total - left))
        hideUI.bar.text:SetText(left <= 0 and "Finishing..." or ("Level " .. b.upgradingTo .. " in "
            .. UI.FormatTime(left)))
    end
end

local function EffectValue(k, v)
    local e = EFFECT[k]
    return string.format(e and e[2] or "%d", v or 0)
end

-- The panel's banner: a cut of a zone map (Westfall if the client
-- lacks the zone), grey for a building that isn't open.
local function SetBanner(zone, grey)
    if hideUI.bannerZone ~= zone then
        hideUI.bannerZone = zone
        if not DrawMap(hideUI.bannerMap, hideUI.banner, zone or HIDEOUT_MAP, hideUI.banner:GetWidth(),
            hideUI.banner:GetHeight(), 0.5, 0.45) then
            DrawMap(hideUI.bannerMap, hideUI.banner, HIDEOUT_MAP, hideUI.banner:GetWidth(), hideUI.banner:GetHeight(),
                0.5, 0.45)
        end
    end
    for _, t in ipairs(hideUI.bannerMap) do
        t:SetDesaturated(grey and true or false)
        local v = grey and 0.6 or 0.95
        t:SetVertexColor(v, v, v)
    end
end

-- Nodes at their tree places and the branches between them. Buildings
-- the tree doesn't know (new rows in the DB) line up in a fifth row.
local function LayoutTree(list)
    local byCode, extra = {}, 0
    local nb, na = 0, 0
    local function Line(x1, y1, x2, y2, lit)
        nb = nb + 1
        local t = hideUI.branches[nb]
        if t then t:Line(x1, y1, x2, y2, lit) end
    end
    local function Arrow(x, y, lit)
        na = na + 1
        local a = hideUI.arrows[na]
        if not a then return end
        local c = ARROW_DOWN[lit and 1 or -1]
        a:SetTexCoord(c[1], c[2], c[3], c[4])
        a:ClearAllPoints()
        a:SetPoint("CENTER", hideUI.tree, "TOPLEFT", x, -y)
        a:Show()
    end
    for i, n in ipairs(nodes) do
        local b = list[i]
        n:Set(b)
        if b then
            local spot = TREE[b.code]
            local row, x
            if spot then
                row, x = spot[1], spot[2]
            else
                extra = extra + 1
                row, x = 4, 62 + (extra - 1) * 110
            end
            n.treeRow, n.treeX = row, x
            byCode[b.code] = n
            n:ClearAllPoints()
            n:SetPoint("CENTER", hideUI.tree, "TOPLEFT", x, -ROW_Y[row])
        end
    end
    -- Per row: a bar from the parent's trunk across the children, a drop
    -- into each child with an arrow; lit = the child is built.
    local rows = {}
    for _, n in ipairs(nodes) do
        local b = n.building
        local spot = b and TREE[b.code]
        local parent = spot and spot[3] and byCode[spot[3]]
        if parent then
            local key = n.treeRow
            rows[key] = rows[key] or { parent = parent, xs = {} }
            table.insert(rows[key].xs, { x = n.treeX, lit = b.enabled and b.level > 0, open = b.enabled })
        end
    end
    for row, r in pairs(rows) do
        local by = BAR_Y[row]
        local px = r.parent.treeX
        local open, minX, maxX = false, px, px
        for _, c in ipairs(r.xs) do
            minX, maxX = math.min(minX, c.x), math.max(maxX, c.x)
            open = open or c.open
        end
        -- Down from the parent's status line (or the trunk above) to the bar.
        local fromY = ROW_Y[r.parent.treeRow] + 50
        if rows[row - 1] and r.parent.treeRow < row - 1 then fromY = BAR_Y[row - 1] end
        Line(px, fromY, px, by, open)
        Line(minX, by, maxX, by, open)
        for _, c in ipairs(r.xs) do
            Line(c.x, by, c.x, ROW_Y[row] - 34, c.lit)
            Arrow(c.x, ROW_Y[row] - 26, c.lit)
        end
    end
    for i = nb + 1, #hideUI.branches do hideUI.branches[i]:Hide() end
    for i = na + 1, #hideUI.arrows do hideUI.arrows[i]:Hide() end
end

function RefreshHideout()
    if not state or not nodes[1] then return end
    local h = state.hideout
    local list = h and type(h.buildings) == "table" and h.buildings or nil
    local panelParts = { hideUI.desc, hideUI.nextTitle, hideUI.problem, hideUI.cost.icon, hideUI.cost.text,
        hideUI.time.icon, hideUI.time.text, hideUI.den.icon, hideUI.den.text }

    if not list then
        for _, n in ipairs(nodes) do n:Set(nil) end
        for _, t in ipairs(hideUI.branches) do t:Hide() end
        for _, t in ipairs(hideUI.arrows) do t:Hide() end
        for _, m in ipairs(hideUI.builders) do m:Hide() m.time:SetText("") end
        hideUI.buildersLabel:SetText("")
        hideUI.sub:SetText("The builders are still arguing about the price.")
        hideUI.status:SetText("")
        hideUI.name:SetText("Not open yet")
        hideUI.chip:SetText("")
        SetBanner(HIDEOUT_MAP, false)
        hideUI.medal:SetIcon(MAP_ICON)
        for _, f in ipairs(panelParts) do f:Hide() end
        for _, t in ipairs(hideUI.track) do t:Hide() end
        for _, e in ipairs(hideUI.effects) do e.label:SetText("") e.value:SetText("") end
        hideUI.bar:Hide()
        hideUI.button:Hide()
        return
    end

    if not BuildingById(selectedBuilding) then
        selectedBuilding = list[1] and list[1].id or nil
    end

    -- Header: Den level, builders.
    local busy, builders = h.busy or 0, h.builders or 1
    hideUI.sub:SetText(string.format("Den level %d  -  shared by all your characters", h.denLevel or 1))
    local working = {}
    for _, b in ipairs(list) do
        if b.upgradingTo then table.insert(working, b) end
    end
    hideUI.buildersLabel:SetText(string.format("Builders %s%d/%d|r", busy >= builders and "|cffff8040" or "|cff40ff40",
        builders - math.min(busy, builders), builders))
    local leftmost = hideUI.builders[1]
    for i, m in ipairs(hideUI.builders) do
        local b = working[i]
        m.building = b
        if (i <= builders or b) then leftmost = m end
        if i > builders and not b then
            m:Hide() m.time:SetText("")
        else
            m:Show()
            if b then
                m:SetIcon(b.icon)
            else
                m:SetIcon(BUILDER_ICON, true)
                m.time:SetText("|cff808080free|r")
            end
        end
    end
    hideUI.buildersLabel:ClearAllPoints()
    hideUI.buildersLabel:SetPoint("RIGHT", leftmost, "LEFT", -12, 0)

    LayoutTree(list)
    hideUI.status:SetText(string.format("Plunder in the purse: |cffffd100%s|r%s", UI.FormatNumber(state.plunder or 0),
        (h.divisor or 1) > 1 and string.format("     |cffff8040Test time: building runs %dx faster|r", h.divisor)
        or ""))

    -- The panel.
    local b = BuildingById(selectedBuilding)
    if not b then return end
    for _, f in ipairs(panelParts) do f:Show() end
    SetBanner(b.art ~= "" and b.art or HIDEOUT_MAP, not b.enabled)
    hideUI.medal:SetIcon(b.icon, not b.enabled or b.level == 0)
    hideUI.name:SetText(b.name)
    hideUI.chip:SetText(not b.enabled and "|cff999999Coming later|r"
        or (b.level > 0 and ("Level " .. b.level .. " / " .. b.maxLevel) or "|cffaaaaaaEmpty plot|r"))
    hideUI.desc:SetText(b.text or "")

    local levelsById = {}
    for _, lv in ipairs(b.levels or {}) do levelsById[lv.level] = lv end
    for i, t in ipairs(hideUI.track) do
        local lv = levelsById[i]
        t.lv = lv
        if not b.enabled or not lv then
            t:Show() t.lv = nil
            t.tex:SetVertexColor(0.35, 0.35, 0.35) t.num:SetTextColor(0.4, 0.4, 0.4) t.glow:Hide()
        elseif i <= b.level then
            t:Show() t.tex:SetVertexColor(1, 0.82, 0) t.num:SetTextColor(1, 0.82, 0) t.glow:Hide()
        elseif i == (b.upgradingTo or (b.level + 1)) then
            t:Show() t.tex:SetVertexColor(1, 1, 1) t.num:SetTextColor(1, 1, 1) t.glow:Show()
            t.glow:SetVertexColor(1, 0.82, 0.2)
        else
            t:Show() t.tex:SetVertexColor(0.5, 0.5, 0.5) t.num:SetTextColor(0.6, 0.6, 0.6) t.glow:Hide()
        end
    end

    -- Effects of the next (or building) level against now.
    local target = b.upgradingTo or (b.next and b.next.level)
    local nextLv = target and levelsById[target]
    local nextEffects = (b.next and b.next.level == target and b.next.effects) or (nextLv and nextLv.effects) or {}
    local limits = state.limits or {}
    local n = 0
    for _, k in ipairs(EFFECT_ORDER) do
        local nv = nextEffects[k]
        local cv = (b.effects or {})[k]
        if cv == nil and b.level == 0 then cv = limits[k] end
        if (nv or (b.level > 0 and cv)) and n < #hideUI.effects then
            n = n + 1
            local row = hideUI.effects[n]
            row.label:SetText((EFFECT[k] and EFFECT[k][1]) or k)
            if nv then
                row.value:SetText(string.format("|cffaaaaaa%s|r  |cffffd100>>|r  |cff40ff40%s|r",
                    cv ~= nil and EffectValue(k, cv) or "-", EffectValue(k, nv)))
            else
                row.value:SetText("|cff40ff40" .. EffectValue(k, cv) .. "|r")
            end
        end
    end
    for i = n + 1, #hideUI.effects do hideUI.effects[i].label:SetText("") hideUI.effects[i].value:SetText("") end

    hideUI.bar:Hide()
    hideUI.problem:SetText("")
    local btn = hideUI.button
    btn:Show()
    if not b.enabled then
        hideUI.nextTitle:SetText("Comes with raids and defense")
        for _, f in ipairs({ hideUI.cost, hideUI.time, hideUI.den }) do f.icon:Hide() f.text:Hide() end
        hideUI.problem:SetTextColor(0.6, 0.6, 0.6)
        hideUI.problem:SetText("Walls and a watchtower will stand here once other bosses can raid your table.")
        btn:SetText("Coming later")
        btn:Disable()
    elseif b.upgradingTo then
        hideUI.nextTitle:SetText("Building level " .. b.upgradingTo)
        for _, f in ipairs({ hideUI.cost, hideUI.time, hideUI.den }) do f.icon:Hide() f.text:Hide() end
        hideUI.bar:Show()
        hideUI.problem:SetTextColor(0.7, 0.7, 0.7)
        hideUI.problem:SetText(string.format("Stop now and %d Plunder comes back; the rest stays with the builders.",
            b.refund or 0))
        btn:SetText("Stop building")
        btn:Enable()
    elseif b.next then
        local nx = b.next
        hideUI.nextTitle:SetText(b.level > 0 and ("Upgrade to level " .. nx.level) or ("Build the " .. b.name))
        local afford = (state.plunder or 0) >= (nx.cost or 0)
        hideUI.cost.text:SetText((afford and "|cffffffff" or "|cffff4040") .. UI.FormatNumber(nx.cost or 0) .. "|r")
        hideUI.time.text:SetText(Duration(nx.seconds or 0))
        local needDen = b.code ~= "den" and (nx.reqDen or 0) > 0
        if needDen then
            local ok = (h.denLevel or 1) >= nx.reqDen
            hideUI.den.icon:SetTexture(ok and CHECK_YES or CHECK_NO)
            hideUI.den.text:SetText((ok and "|cff40ff40" or "|cffff4040") .. "Den " .. nx.reqDen .. "|r")
            hideUI.den.icon:Show() hideUI.den.text:Show()
        else
            hideUI.den.icon:Hide() hideUI.den.text:Hide()
        end
        hideUI.problem:SetTextColor(1, 0.3, 0.3)
        hideUI.problem:SetText(nx.problem or "")
        btn:SetText(b.level > 0 and ("Upgrade to level " .. nx.level) or ("Build the " .. b.name))
        if nx.problem then btn:Disable() else btn:Enable() end
    else
        hideUI.nextTitle:SetText("Top level")
        for _, f in ipairs({ hideUI.cost, hideUI.time, hideUI.den }) do f.icon:Hide() f.text:Hide() end
        hideUI.problem:SetTextColor(0.5, 1, 0.5)
        hideUI.problem:SetText("Nothing left to build here. Bigger plans come with later updates.")
        btn:SetText("Fully built")
        btn:Disable()
    end
    W.UpdateHideout()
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
        desc = (ok and "They came back with the goods, and only some of it is missing."
            or "They came back empty-handed and blaming each other. Half the experience, all of the excuses.")
            .. (res.greedy and (" Greedy hands found " .. res.greedy .. " extra Plunder.") or "")
            .. (res.medic and (" The Field Medic cut the injury odds by " .. res.medic .. "%.") or ""),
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
    BuildInfirmary(pages[3])
    BuildTraining(pages[4])
    BuildHideout(pages[5])
    W.SelectTab(1)
end

function Refresh()
    if not built or not state then return end
    headerPlunder:SetText(UI.FormatNumber(state.plunder or 0))
    local patients = 0
    for _, c in ipairs(state.companions) do
        if c.status == "infirmary" then patients = patients + 1 end
    end
    tabs[3].text:SetText(patients > 0 and ("Infirmary |cffff4040(" .. patients .. ")|r") or "Infirmary")
    local building = state.hideout and state.hideout.busy or 0
    tabs[5].text:SetText(building > 0 and ("Hideout |cffffd100(" .. building .. ")|r") or "Hideout")
    if W.tab == 2 then RefreshCompanions() elseif W.tab == 3 then RefreshInfirmary()
    elseif W.tab == 4 then RefreshTraining() elseif W.tab == 5 then RefreshHideout() else RefreshMissions() end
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
-- The toast's page is the tab (1 missions, 4 training, 5 hideout).
UI.OpenWindow.warband = function(page)
    local tab = tonumber(page)
    W.Open((tab and tab >= 1 and tab <= 5) and math.floor(tab) or 1)
end

-- ---------------------------------------------------------
-- No Book of Grudges section (user, 2026-12-03): the window opens from
-- a War Table in the world (gameobject 900110, warband_cabinet.lua).
-- The book's Suggested page still shows the news (data "warband").
-- ---------------------------------------------------------

function W.RefreshBook()
    UI.SetData("warband", summary or {})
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

function handlers.Preview(player, slot, ids, chance, why, info)
    if slot ~= selectedSlot or type(ids) ~= "table" then return end
    local now = PickedList()
    if #ids ~= #now then return end
    for i = 1, #ids do
        if ids[i] ~= now[i] then return end           -- an older answer
    end
    preview = { chance = tonumber(chance), why = type(why) == "string" and why or nil,
        info = type(info) == "table" and info or nil }
    RefreshMissions()
end

-- The War Table cabinet (warband_cabinet.lua) opens the window.
function handlers.Show(player, tab)
    tab = tonumber(tab)
    W.Open((tab and tab >= 1 and tab <= 5) and math.floor(tab) or 1)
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

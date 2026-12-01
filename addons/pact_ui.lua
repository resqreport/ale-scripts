-- =========================================================
-- BLOOD PACT + CONTRACTS UI (AIO addon, client side)
--
--   The Pact band      along the bottom of the Book of Grudges, on
--                      every page: the past 4 tiers (claimed = grey
--                      with a tick, unclaimed = glowing, click to
--                      claim), the tier you're working on, the next
--                      4 (big rewards have a shield), and a bar of
--                      Marks of Blood to the next tier.
--   Blood Pact         section: the season card and all 30 tiers,
--                      "Claim all".
--   Contracts          section: today's 3 contracts as cards with a
--                      progress bar, their reward and a reroll button.
--
-- Server: pact/pact.lua (PactUI: Update, Refused; client sends
-- Claim) and pact/pact_contracts.lua (ContractUI: Update, Refused;
-- client sends Reroll). State is shared with Call to Arms
-- (ChaosUI.SetData "pact" / "contracts").
-- Needs addons/_chaos_ui_lib.lua and _chaos_ui_main.lua.
-- =========================================================

local AIO = AIO or require("AIO")

if AIO.AddAddon() then
    return
end

local UI = ChaosUI
local I = UI.ICONS

local DEATH_PACT = "Interface\\Icons\\Spell_Shadow_DeathPact"
local SCROLL = "Interface\\Icons\\INV_Scroll_05"
local TICK = "Interface\\RaidFrame\\ReadyCheck-Ready"          -- READY_CHECK_READY_TEXTURE
local SHIELD = "Interface\\AchievementFrame\\UI-Achievement-TinyShield"

local PAD = 14
local W = UI.CONTENT_WIDTH - 2 * PAD
local TOP = -34

local pact = nil            -- PactUI state (tiers kept from the full update)
local contracts = nil       -- ContractUI state
local received = 0          -- GetTime() of the last update (for countdowns)
local contractsReceived = 0

-- ---------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------

local function HonorIcon()
    return UnitFactionGroup("player") == "Horde" and "Interface\\PVPFrame\\PVP-Currency-Horde"
        or "Interface\\PVPFrame\\PVP-Currency-Alliance"
end

local function TierInfo(n)
    return pact and pact.tiers and pact.tiers[n]
end

local function RewardIcon(t)
    if not t then
        return I.LOOT_BAG
    end
    if t.items and t.items[1] then
        return GetItemIcon(t.items[1].entry) or I.LOOT_BAG
    end
    if (t.honor or 0) > 0 then
        return HonorIcon()
    end
    return I.COIN_GOLD
end

local function Claimed(n)
    return pact and pact.claimedSet and pact.claimedSet[n]
end

local function CanClaim(n)
    return pact and pact.active and n >= 1 and n <= pact.tier and not Claimed(n)
        and (pact.claimEndsIn - (GetTime() - received)) > 0
end

local function ClaimableCount()
    local count = 0
    if pact and pact.active then
        for n = 1, pact.tier do
            if CanClaim(n) then count = count + 1 end
        end
    end
    return count
end

local function Duration(seconds)
    seconds = math.max(0, math.floor(seconds))
    local d, h, m = math.floor(seconds / 86400), math.floor(seconds % 86400 / 3600), math.floor(seconds % 3600 / 60)
    if d > 0 then return string.format("%dd %dh", d, h) end
    if h > 0 then return string.format("%dh %02dm", h, m) end
    return string.format("%dm", m)
end

-- The server allows one claim every half second: "Claim all"
-- sends them one by one.
local claimQueue = {}
local claimTimer = CreateFrame("Frame")
claimTimer:Hide()
local claimElapsed = 0
claimTimer:SetScript("OnUpdate", function(self, delta)
    claimElapsed = claimElapsed + delta
    if claimElapsed < 0.6 then
        return
    end
    claimElapsed = 0
    local n = table.remove(claimQueue, 1)
    if n then
        AIO.Handle("PactUI", "Claim", n)
    end
    if #claimQueue == 0 then
        self:Hide()
    end
end)

local function ClaimTier(n)
    if CanClaim(n) then
        PlaySound("igMainMenuOptionCheckBoxOn")
        AIO.Handle("PactUI", "Claim", n)
    end
end

function UI.PactClaimAll()
    claimQueue = {}
    if pact and pact.active then
        for n = 1, pact.tier do
            if CanClaim(n) then table.insert(claimQueue, n) end
        end
    end
    if #claimQueue > 0 then
        PlaySound("igMainMenuOptionCheckBoxOn")
        claimElapsed = 1
        claimTimer:Show()
    end
end

UI.PactClaimableCount = ClaimableCount

-- ---------------------------------------------------------
-- A tier slot: reward icon in the achievement icon frame, tier
-- number above, tick when claimed, gold glow when claimable,
-- shield for big rewards. Hover = the reward's tooltip.
-- ---------------------------------------------------------

local function TierSlot(parent, size, labelBelow)
    local s = CreateFrame("Button", nil, parent)
    s:SetWidth(size + 8)
    s:SetHeight(size + 16)

    s.icon = UI.Icon(s, size, nil)
    s.label = s:CreateFontString(nil, "OVERLAY", labelBelow and "NumberFontNormal" or "GameFontNormalSmall")
    if labelBelow then
        -- The number under the icon, like a count, outlined.
        s.icon:SetPoint("TOP", s, "TOP", 0, 0)
        s.label:SetPoint("TOP", s.icon, "BOTTOM", 0, -1)
    else
        s.label:SetPoint("TOP", s, "TOP", 0, 0)
        s.icon:SetPoint("TOP", s.label, "BOTTOM", 0, -2)
    end

    s.glow = s.icon:CreateTexture(nil, "OVERLAY")
    s.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    s.glow:SetBlendMode("ADD")
    s.glow:SetVertexColor(1, 0.82, 0.2, 1)
    s.glow:SetWidth(size * 1.9)
    s.glow:SetHeight(size * 1.9)
    s.glow:SetPoint("CENTER", s.icon, "CENTER", 0, 0)
    s.glow:Hide()

    s.tick = s.icon:CreateTexture(nil, "OVERLAY")
    s.tick:SetTexture(TICK)
    s.tick:SetWidth(size * 0.55)
    s.tick:SetHeight(size * 0.55)
    s.tick:SetPoint("BOTTOMRIGHT", s.icon, "BOTTOMRIGHT", 1, 1)     -- inside the icon, clear of the number
    s.tick:Hide()

    s.shield = s.icon:CreateTexture(nil, "OVERLAY")
    s.shield:SetTexture(SHIELD)
    s.shield:SetTexCoord(0, 0.625, 0, 0.625)
    s.shield:SetWidth(size * 0.5)
    s.shield:SetHeight(size * 0.5)
    s.shield:SetPoint("TOPRIGHT", s.icon, "TOPRIGHT", 4, 4)
    s.shield:Hide()

    s:SetScript("OnEnter", function(self)
        local t = TierInfo(self.tier)
        if not t then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if t.items and t.items[1] then
            GameTooltip:SetHyperlink("item:" .. t.items[1].entry)
            if (t.items[1].count or 1) > 1 then
                GameTooltip:AddLine("x" .. t.items[1].count, 1, 1, 1)
            end
        else
            GameTooltip:AddLine(t.label ~= "" and t.label or "Reward", 1, 1, 1)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Blood Pact, tier " .. self.tier, 1, 0.25, 0.25)
        if Claimed(self.tier) then
            GameTooltip:AddLine("Claimed", 0.6, 0.6, 0.6)
        elseif CanClaim(self.tier) then
            GameTooltip:AddLine("Click to claim", 0.2, 1, 0.2)
        elseif pact and self.tier > pact.tier then
            GameTooltip:AddLine(UI.FormatNumber(self.tier * pact.marksPerTier - pact.marks) .. " Marks of Blood to go",
                0.8, 0.8, 0.8)
        end
        GameTooltip:Show()
    end)
    s:SetScript("OnLeave", function() GameTooltip:Hide() end)
    s:SetScript("OnClick", function(self) ClaimTier(self.tier) end)

    local pulse = 0
    s:SetScript("OnUpdate", function(self, delta)
        if self.glow:IsShown() then
            pulse = pulse + delta
            self.glow:SetAlpha(0.5 + 0.5 * math.sin(pulse * 3))
        end
    end)

    function s:SetTier(n, current)
        self.tier = n
        local t = TierInfo(n)
        if not t then
            self:Hide()
            return
        end
        self.icon.icon:SetTexture(RewardIcon(t))
        self.label:SetText(current and ("Tier " .. n) or tostring(n))
        self.label:SetTextColor(t.big and 1 or 0.9, t.big and 0.5 or 0.82, t.big and 0.1 or 0)
        local claimed, claimable = Claimed(n), CanClaim(n)
        self.icon.icon:SetDesaturated(claimed and true or false)
        self.icon:SetAlpha(claimed and 0.6 or 1)
        if claimed then self.tick:Show() else self.tick:Hide() end
        if claimable then self.glow:Show() else self.glow:Hide() end
        if t.big then self.shield:Show() else self.shield:Hide() end
        self:Show()
    end

    s:Hide()
    return s
end

-- ---------------------------------------------------------
-- The Pact band (footer of the Book of Grudges)
--
--  [emblem] BLOOD PACT   ══●══●══●══◉══○══○══○══   27d 9h left
--           Tier 7       3   4   5   8   9  10     [Claim all]
--           640 / 1,000  (a red track through the rewards)
--
-- Dark painted background like the card banners, gold trim; a
-- thick red track through 9 reward nodes filled to where you are
-- (spark at its tip); the tier you're working on is bigger and
-- pulses. At the start it shows tiers 1-9, later the past 4, the
-- current and the next 4.
-- ---------------------------------------------------------

local band = UI.footer
local bandParts = nil
local PactTooltip            -- defined with the Blood Pact section below

-- Tiers on the track: the past 4, the current, the next 4. Nine keep
-- the slots ~48 px apart, room for the "Tier N" label (2026-12-01).
local NODES = 9

if band then
    local width = UI.FOOTER_WIDTH or 726
    local height = band:GetHeight() > 0 and band:GetHeight() or 76
    -- The left column holds "Tier 30" (huge font) and "1,000 / 1,000 Marks"
    -- next to the 46 px emblem: ~95 px of text from x = 66.
    local LEFT_W, RIGHT_W = 176, 118
    local x0 = LEFT_W + 22                       -- first node centre
    local x1 = width - RIGHT_W - 22              -- last node centre
    local spacing = (x1 - x0) / (NODES - 1)
    -- Vertically centred: a 30 px icon + its number (~14 px) in the
    -- 76 px strip.
    local nodeY = -math.floor((height - 30 - 14) / 2)   -- top of the node icons
    local trackY = nodeY - 15                            -- centre of the track (middle of a 30 px icon)

    local p = {}
    bandParts = p
    UI._pactBand = p           -- for tests

    -- Background: a strip of a dark talent painting, dimmed, with a
    -- fade to black at the left and right ends and gold trim.
    local art = band:CreateTexture(nil, "BACKGROUND")
    art:SetTexture("Interface\\TalentFrame\\WarlockCurses-TopLeft")
    local f = math.min(1, (height - 8) / (width - 8))
    art:SetTexCoord(0, 1, 0.3, 0.3 + f)
    art:SetPoint("TOPLEFT", band, "TOPLEFT", 4, -4)
    art:SetPoint("BOTTOMRIGHT", band, "BOTTOMRIGHT", -4, 4)
    art:SetVertexColor(0.55, 0.45, 0.45)
    local dim = band:CreateTexture(nil, "BORDER")
    dim:SetAllPoints(art)
    dim:SetTexture(0, 0, 0, 0.35)
    for _, side in ipairs({ { "LEFT", 1 }, { "RIGHT", -1 } }) do
        local fade = band:CreateTexture(nil, "BORDER")
        fade:SetTexture(1, 1, 1, 1)
        fade:SetWidth(160)
        fade:SetPoint("TOP" .. side[1], art, "TOP" .. side[1], 0, 0)
        fade:SetPoint("BOTTOM" .. side[1], art, "BOTTOM" .. side[1], 0, 0)
        if side[2] == 1 then
            fade:SetGradientAlpha("HORIZONTAL", 0, 0, 0, 0.85, 0, 0, 0, 0)
        else
            fade:SetGradientAlpha("HORIZONTAL", 0, 0, 0, 0, 0, 0, 0, 0.85)
        end
    end
    for _, edge in ipairs({ "TOP", "BOTTOM" }) do
        local line = band:CreateTexture(nil, "ARTWORK")
        line:SetTexture(1, 0.82, 0, 0.6)
        line:SetHeight(1)
        line:SetPoint(edge .. "LEFT", art, edge .. "LEFT", 0, 0)
        line:SetPoint(edge .. "RIGHT", art, edge .. "RIGHT", 0, 0)
    end

    -- Left: the emblem.
    p.emblem = UI.Icon(band, 46, DEATH_PACT)
    p.emblem:SetPoint("LEFT", band, "LEFT", 12, 2)
    p.kicker = band:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    p.kicker:SetPoint("TOPLEFT", p.emblem, "TOPRIGHT", 8, -1)
    p.kicker:SetTextColor(UI.PURPLE[1] + 0.2, UI.PURPLE[2] + 0.2, UI.PURPLE[3])
    p.kicker:SetText("BLOOD PACT")
    p.tier = band:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    p.tier:SetPoint("TOPLEFT", p.kicker, "BOTTOMLEFT", 0, -1)
    p.marks = band:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.marks:SetPoint("TOPLEFT", p.tier, "BOTTOMLEFT", 0, -1)
    p.marks:SetTextColor(0.85, 0.85, 0.85)
    -- The emblem opens the Blood Pact.
    local emblemButton = CreateFrame("Button", nil, band)
    emblemButton:SetAllPoints(p.emblem)
    emblemButton:SetScript("OnClick", function() UI.ShowSection("pact", 1) end)
    emblemButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        PactTooltip()
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click: open the Blood Pact", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    emblemButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Middle: the track.
    local trackLeft = x0 - spacing / 2
    local trackRight = x1 + spacing / 2
    p.trackLeft, p.trackRight, p.x0, p.spacing, p.trackY = trackLeft, trackRight, x0, spacing, trackY
    local trackBG = band:CreateTexture(nil, "ARTWORK")
    trackBG:SetTexture(0, 0, 0, 0.7)
    trackBG:SetHeight(10)
    trackBG:SetPoint("LEFT", band, "TOPLEFT", trackLeft, trackY)
    trackBG:SetWidth(trackRight - trackLeft)
    for _, dy in ipairs({ 6, -6 }) do
        local trim = band:CreateTexture(nil, "ARTWORK")
        trim:SetTexture(1, 0.82, 0, 0.45)
        trim:SetHeight(1)
        trim:SetPoint("LEFT", band, "TOPLEFT", trackLeft, trackY + dy)
        trim:SetWidth(trackRight - trackLeft)
    end
    p.fill = band:CreateTexture(nil, "ARTWORK")
    p.fill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    p.fill:SetVertexColor(0.85, 0.08, 0.08)
    p.fill:SetHeight(10)
    p.fill:SetPoint("LEFT", band, "TOPLEFT", trackLeft, trackY)
    p.spark = band:CreateTexture(nil, "OVERLAY")
    p.spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
    p.spark:SetBlendMode("ADD")
    p.spark:SetWidth(24)
    p.spark:SetHeight(28)

    p.nodes = {}
    for i = 1, NODES do
        local node = TierSlot(band, 30, true)
        node:SetPoint("TOP", band, "TOPLEFT", x0 + (i - 1) * spacing, nodeY)
        node:SetFrameLevel(band:GetFrameLevel() + 3)
        p.nodes[i] = node
    end
    -- The node being worked on: bigger, with a pulsing glow ring.
    p.current = TierSlot(band, 38, true)
    p.current:SetFrameLevel(band:GetFrameLevel() + 5)
    p.ring = p.current.icon:CreateTexture(nil, "BACKGROUND")
    p.ring:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    p.ring:SetBlendMode("ADD")
    p.ring:SetVertexColor(1, 0.25, 0.15, 1)
    p.ring:SetWidth(70)
    p.ring:SetHeight(70)
    p.ring:SetPoint("CENTER", p.current.icon, "CENTER", 0, 0)
    local pulse = 0
    p.current:HookScript("OnUpdate", function(self, delta)
        pulse = pulse + delta
        p.ring:SetAlpha(0.45 + 0.4 * math.sin(pulse * 2.5))
    end)

    -- Right: a column (heading, time left, Claim all), inside the strip.
    local rx = width - RIGHT_W + 4
    p.timeLabel = band:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    p.timeLabel:SetPoint("TOPLEFT", band, "TOPLEFT", rx, -12)
    p.timeLabel:SetText("SEASON ENDS IN")
    p.timeLabel:SetTextColor(0.75, 0.75, 0.75)
    p.watch = band:CreateTexture(nil, "OVERLAY")
    p.watch:SetTexture(I.WATCH)
    p.watch:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    p.watch:SetWidth(16)
    p.watch:SetHeight(16)
    p.watch:SetPoint("TOPLEFT", p.timeLabel, "BOTTOMLEFT", 0, -3)
    p.time = band:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    p.time:SetPoint("LEFT", p.watch, "RIGHT", 5, 0)
    p.claim = UI.Button(band, "Claim all", RIGHT_W - 14, function() UI.PactClaimAll() end)
    p.claim:SetPoint("TOPLEFT", p.watch, "BOTTOMLEFT", -2, -5)

    p.empty = band:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    p.empty:SetPoint("CENTER", band, "CENTER", 0, 0)
    p.empty:SetText("No Blood Pact season is running.")
    p.empty:Hide()
end

local function DrawBand()
    local p = bandParts
    if not p then
        return
    end
    local all = { p.emblem, p.kicker, p.tier, p.marks, p.fill, p.spark, p.current, p.watch, p.time, p.timeLabel, p.claim }
    if not pact or not pact.active or not pact.tiers then
        for _, x in ipairs(all) do x:Hide() end
        for _, n in ipairs(p.nodes) do n:Hide() end
        p.empty:Show()
        return
    end
    p.empty:Hide()
    for _, x in ipairs({ p.emblem, p.kicker, p.tier, p.marks, p.watch, p.time, p.timeLabel }) do x:Show() end

    local per = pact.marksPerTier
    local done = pact.tier >= pact.tierCount
    local working = math.min(pact.tier + 1, pact.tierCount)
    local into = done and per or math.max(0, pact.marks - pact.tier * per)

    p.tier:SetText("Tier " .. pact.tier)
    p.marks:SetText(done and "All tiers reached"
        or (UI.FormatNumber(into) .. " / " .. UI.FormatNumber(per) .. " Marks"))

    -- Which tiers: the past few, the current, the next few (shifted at
    -- the start and the end so the track is always full).
    local first = math.max(1, math.min(working - math.floor(NODES / 2), pact.tierCount - NODES + 1))
    for i = 1, NODES do
        local n = first + i - 1
        local node = p.nodes[i]
        if n <= pact.tierCount and n ~= working then
            node:SetTier(n, false)
            node:SetAlpha(n > working and 0.75 or 1)
        else
            node:Hide()
        end
    end
    local wi = working - first                     -- 0-based index of the current node
    p.current:ClearAllPoints()
    p.current:SetPoint("TOP", band, "TOPLEFT", p.x0 + wi * p.spacing, p.trackY + 19)   -- 38 px icon centred on the track
    p.current:SetTier(working, false)
    p.current.label:SetText("Tier " .. working)
    p.current:Show()

    -- Fill: up to the last reached node, plus the way to the current.
    local fillTo
    if done then
        fillTo = p.trackRight
    elseif wi == 0 then
        -- Before the first node: the short lead-in of the track.
        fillTo = p.trackLeft + (into / per) * (p.x0 - p.trackLeft)
    else
        fillTo = p.x0 + (wi - 1 + into / per) * p.spacing
    end
    fillTo = math.max(p.trackLeft + 2, math.min(p.trackRight, fillTo))
    p.fill:SetWidth(fillTo - p.trackLeft)
    p.fill:Show()
    p.spark:ClearAllPoints()
    p.spark:SetPoint("CENTER", p.fill, "RIGHT", 0, 0)
    if done then p.spark:Hide() else p.spark:Show() end

    local left = pact.endsIn - (GetTime() - received)
    if pact.running then
        p.timeLabel:SetText("SEASON ENDS IN")
        p.time:SetText(Duration(left))
    else
        p.timeLabel:SetText("CLAIM WITHIN")
        p.time:SetText(Duration(pact.claimEndsIn - (GetTime() - received)))
    end
    local n = ClaimableCount()
    if n > 0 then
        p.claim:SetText("Claim all (" .. n .. ")")
        p.claim:Show()
    else
        p.claim:Hide()
    end
end

-- ---------------------------------------------------------
-- Section: Blood Pact
-- ---------------------------------------------------------

function PactTooltip()
    GameTooltip:AddLine("Blood Pact", UI.PURPLE[1], UI.PURPLE[2], UI.PURPLE[3])
    if pact and pact.active then
        GameTooltip:AddDoubleLine("Season", pact.name, 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("Tier", pact.tier .. " / " .. pact.tierCount, 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("Marks of Blood", UI.FormatNumber(pact.marks), 1, 0.82, 0, 1, 1, 1)
        local n = ClaimableCount()
        if n > 0 then
            GameTooltip:AddLine(n .. " reward" .. (n > 1 and "s" or "") .. " ready to claim", 0.2, 1, 0.2)
        end
    else
        GameTooltip:AddLine("No season is running.", 0.7, 0.7, 0.7)
    end
end

local pactSection = UI.AddSection({
    key = "pact",
    title = "Blood Pact",
    icon = DEATH_PACT,
    order = 30,
    art = "WarlockCurses",
    tooltip = PactTooltip,
})
pactSection:SetUnavailable("Waiting for the Blood Pact...")

local pp = pactSection.pages[1]
local SEASON_H = 100
local seasonCard = UI.Card(pp, PAD, TOP, W, SEASON_H, 56, true)

-- ---------------------------------------------------------
-- The tiers: 6 chapters of 5, one chapter at a time, as rows in
-- the Achievements style (parchment, icon in the achievement
-- frame, the reward's real name in quality colour, the state on
-- the right). Spellbook page buttons switch chapters; it opens on
-- the chapter you're in.
-- ---------------------------------------------------------

local CHAPTER = 5
local ROMAN = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X" }
local ROW_H, ROW_GAP = 54, 6
local chapterY = TOP - SEASON_H - 8
local chapter = nil            -- shown chapter; nil = the one you're in
local DrawPactSection          -- forward

local chapterText = pp:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
chapterText:SetPoint("TOP", pp, "TOPLEFT", PAD + W / 2, chapterY - 4)

local function PageButton(dir)
    local b = CreateFrame("Button", nil, pp)
    b:SetWidth(28)
    b:SetHeight(28)
    local name = dir < 0 and "PrevPage" or "NextPage"
    b:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. name .. "-Up")
    b:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. name .. "-Down")
    b:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. name .. "-Disabled")
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnClick", function()
        PlaySound("igAbiliityPageTurn")
        local count = math.ceil((pact and pact.tierCount or 30) / CHAPTER)
        local current = chapter or math.ceil(math.min((pact and pact.tier or 0) + 1, pact and pact.tierCount or 30) / CHAPTER)
        chapter = math.max(1, math.min(count, current + dir))
        DrawPactSection()
    end)
    return b
end
local prevButton = PageButton(-1)
prevButton:SetPoint("RIGHT", chapterText, "LEFT", -12, 0)
local nextButton = PageButton(1)
nextButton:SetPoint("LEFT", chapterText, "RIGHT", 12, 0)

local rows = {}
for i = 1, CHAPTER do
    local row = CreateFrame("Button", nil, pp)
    row:SetWidth(W)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", pp, "TOPLEFT", PAD, chapterY - 30 - (i - 1) * (ROW_H + ROW_GAP))
    row:SetBackdrop({
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\AchievementFrame\\UI-Achievement-Parchment-Horizontal")
    bg:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -4)
    bg:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -4, 4)
    bg:SetTexCoord(0, 1, 1 - (ROW_H - 8) / 256, 1)
    row.bg = bg

    row.icon = UI.Icon(row, 40, nil)
    row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
    row.tick = row.icon:CreateTexture(nil, "OVERLAY")
    row.tick:SetTexture(TICK)
    row.tick:SetWidth(20)
    row.tick:SetHeight(20)
    row.tick:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 3, -3)
    row.shield = row.icon:CreateTexture(nil, "OVERLAY")
    row.shield:SetTexture(SHIELD)
    row.shield:SetTexCoord(0, 0.625, 0, 0.625)
    row.shield:SetWidth(18)
    row.shield:SetHeight(18)
    row.shield:SetPoint("TOPRIGHT", row.icon, "TOPRIGHT", 5, 5)

    row.kicker = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.kicker:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, -2)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    row.name:SetPoint("TOPLEFT", row.kicker, "BOTTOMLEFT", 0, -2)
    row.name:SetJustifyH("LEFT")
    row.name:SetWidth(W - 40 - 10 - 160)

    -- Right: one of a Claim button, a progress bar, or a status line.
    row.claim = UI.Button(row, "Claim", 90, function(self) ClaimTier(row.tier) end)
    row.claim:SetPoint("RIGHT", row, "RIGHT", -12, 0)
    row.bar = UI.ProgressBar(row, W - 150, -22, 130, 12)
    row.status = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.status:SetPoint("RIGHT", row, "RIGHT", -14, 0)
    row.status:SetJustifyH("RIGHT")

    row:SetScript("OnEnter", function(self)
        local t = TierInfo(self.tier)
        if not t then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if t.items and t.items[1] then
            GameTooltip:SetHyperlink("item:" .. t.items[1].entry)
        else
            GameTooltip:AddLine(t.label, 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = row
end

local function RewardName(t)
    if t.items and t.items[1] then
        local it = t.items[1]
        local name, _, quality = GetItemInfo(it.entry)
        local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
        local count = (it.count or 1) > 1 and ("  |cffffffffx" .. it.count .. "|r") or ""
        return (name or t.label), c, count
    end
    return t.label, nil, ""
end

local function DrawRow(row, n)
    local t = TierInfo(n)
    if not t then
        row:Hide()
        return
    end
    row.tier = n
    local claimed, claimable = Claimed(n), CanClaim(n)
    local working = math.min(pact.tier + 1, pact.tierCount)
    local isCurrent = n == working and pact.tier < pact.tierCount

    row.icon.icon:SetTexture(RewardIcon(t))
    row.icon.icon:SetDesaturated(claimed and true or false)
    if claimed then row.tick:Show() else row.tick:Hide() end
    if t.big then row.shield:Show() else row.shield:Hide() end

    row.kicker:SetText("TIER " .. n .. (t.big and "  -  GREAT REWARD" or ""))
    if t.big then
        row.kicker:SetTextColor(1, 0.5, 0.1)
    else
        row.kicker:SetTextColor(UI.PURPLE[1] + 0.2, UI.PURPLE[2] + 0.2, UI.PURPLE[3])
    end
    local name, color, count = RewardName(t)
    row.name:SetText(name .. count)
    if claimed then
        row.name:SetTextColor(0.6, 0.6, 0.6)
    elseif color then
        row.name:SetTextColor(color.r, color.g, color.b)
    else
        row.name:SetTextColor(1, 0.82, 0)
    end

    row.claim:Hide()
    row.bar:Hide()
    row.status:SetText("")
    row.bg:SetVertexColor(0.5, 0.45, 0.4)
    row:SetBackdropBorderColor(0.6, 0.5, 0.35, 0.9)
    if claimed then
        row.status:SetText("|cff999999Claimed|r")
        row.bg:SetVertexColor(0.35, 0.33, 0.3)
    elseif claimable then
        row.claim:Show()
        row:SetBackdropBorderColor(0.3, 1, 0.3, 1)
    elseif isCurrent then
        local into = pact.marks - pact.tier * pact.marksPerTier
        row.bar:SetMinMaxValues(0, pact.marksPerTier)
        row.bar:SetValue(into)
        row.bar.text:SetText(UI.FormatNumber(into) .. " / " .. UI.FormatNumber(pact.marksPerTier))
        row.bar:Show()
        row.status:SetText("|cffffd100In progress|r")
        row.status:ClearAllPoints()
        row.status:SetPoint("BOTTOMRIGHT", row.bar, "TOPRIGHT", 0, 4)
        row:SetBackdropBorderColor(1, 0.85, 0.2, 1)
        row.bg:SetVertexColor(0.6, 0.52, 0.42)
    else
        row.status:ClearAllPoints()
        row.status:SetPoint("RIGHT", row, "RIGHT", -14, 0)
        row.status:SetText(UI.FormatNumber(n * pact.marksPerTier - pact.marks) .. " Marks to go")
    end
    if not isCurrent then
        row.status:ClearAllPoints()
        row.status:SetPoint("RIGHT", row, "RIGHT", -14, 0)
    end
    row:Show()
end

function DrawPactSection()
    if not pact or not pact.active then
        pactSection:SetUnavailable("No Blood Pact season is running.")
        return
    end
    pactSection:SetUnavailable(nil)
    local n = ClaimableCount()
    local per = pact.marksPerTier
    local done = pact.tier >= pact.tierCount
    local buttons = { { "Contracts", function() UI.ShowSection("contracts", 1) end } }
    if n > 0 then
        table.insert(buttons, { "Claim all (" .. n .. ")", function() UI.PactClaimAll() end })
    end
    seasonCard:Set({
        painting = "WarlockCurses",
        icon = DEATH_PACT,
        kicker = "BLOOD PACT",
        chip = "Tier " .. pact.tier .. " / " .. pact.tierCount,
        chipColor = { 1, 0.82, 0 },
        title = pact.name,
        desc = (done and "Every tier reached. " or string.format("%s / %s Marks of Blood to tier %d. ",
                UI.FormatNumber(pact.marks - pact.tier * per), UI.FormatNumber(per), pact.tier + 1))
            .. (pact.running and ("Ends in " .. Duration(pact.endsIn - (GetTime() - received)) .. ".")
                or ("Ended. Claim your rewards within " .. Duration(pact.claimEndsIn - (GetTime() - received)) .. ".")),
        buttons = buttons,
        gold = n > 0,
        tooltip = "Marks come from contracts, player kills and Killing Field places. Progress is shared by all "
            .. "characters of your account; the character that claims a tier receives it.",
    })

    local count = math.ceil(pact.tierCount / CHAPTER)
    local mine = math.ceil(math.min(pact.tier + 1, pact.tierCount) / CHAPTER)
    local shown = math.max(1, math.min(count, chapter or mine))
    chapterText:SetText(string.format("Chapter %s  |cffffffff-  tiers %d to %d|r", ROMAN[shown] or shown,
        (shown - 1) * CHAPTER + 1, math.min(shown * CHAPTER, pact.tierCount)))
    if shown > 1 then prevButton:Enable() else prevButton:Disable() end
    if shown < count then nextButton:Enable() else nextButton:Disable() end
    for i, row in ipairs(rows) do
        local tierNumber = (shown - 1) * CHAPTER + i
        if tierNumber <= pact.tierCount then
            DrawRow(row, tierNumber)
        else
            row:Hide()
        end
    end
end

-- ---------------------------------------------------------
-- Section: Contracts
-- ---------------------------------------------------------

-- Banner painting per contract type.
local TYPE_ART = {
    pvp_kills = "WarriorFury", pvp_kills_bz = "DeathKnightBlood", pvp_higher_level = "HunterMarksmanship",
    pvp_end_streak = "HunterMarksmanship", pvp_reach_streak = "WarriorFury", bz_place = "DeathKnightBlood",
    creature_kills = "HunterBeastMastery", creature_type = "HunterBeastMastery", creature_elite = "WarriorProtection",
    creature_rare = "HunterSurvival", dungeon_boss = "PaladinProtection", quests = "PriestHoly",
    gather = "DruidRestoration", duel_wins = "WarriorArms", bg_wins = "PaladinCombat", loot_gold = "RogueCombat",
}

local function ContractsTooltip()
    GameTooltip:AddLine("Contracts", UI.PURPLE[1], UI.PURPLE[2], UI.PURPLE[3])
    if contracts then
        for _, c in ipairs(contracts.contracts) do
            if c.done then
                GameTooltip:AddDoubleLine(c.text, "done", 0.6, 0.6, 0.6, 0.2, 1, 0.2)
            else
                GameTooltip:AddDoubleLine(c.text, c.progress .. " / " .. c.target, 1, 1, 1, 1, 0.82, 0)
            end
        end
    else
        GameTooltip:AddLine("No data yet.", 0.7, 0.7, 0.7)
    end
end

local contractSection = UI.AddSection({
    key = "contracts",
    title = "Contracts",
    icon = SCROLL,
    order = 40,
    art = "HunterSurvival",
    tooltip = ContractsTooltip,
})
contractSection:SetUnavailable("Waiting for your contracts...")

local cp = contractSection.pages[1]
local contractInfo = cp:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
contractInfo:SetPoint("TOPLEFT", cp, "TOPLEFT", PAD + 4, TOP)
contractInfo:SetWidth(W - 8)
contractInfo:SetJustifyH("LEFT")

-- Banner 48 + description + bar (body) + a row for the button:
-- the bar ends above the Reroll button.
local CONTRACT_H = 130
local contractCards, contractBars = {}, {}
for i = 1, 3 do
    local card = UI.Card(cp, PAD, TOP - 24 - (i - 1) * (CONTRACT_H + 8), W, CONTRACT_H, 48, false)
    contractBars[i] = UI.ProgressBar(card.body, 2, -20, W - 28, 14)
    card.descLines = 1                -- the bar starts 20 px into the body
    contractCards[i] = card
end

local function RewardText(c)
    local parts = { c.marks .. " Marks of Blood" }
    if (c.gold or 0) > 0 then table.insert(parts, c.gold .. " gold") end
    if (c.honor or 0) > 0 then table.insert(parts, UI.FormatNumber(c.honor) .. " honor") end
    return table.concat(parts, ", ")
end

local function DrawContracts()
    if not contracts then
        return
    end
    contractSection:SetUnavailable(nil)
    local resetIn = contracts.resetIn - (GetTime() - contractsReceived)
    contractInfo:SetText(string.format("New contracts in |cffffd100%s|r  -  rerolls left today: |cffffd100%d|r"
        .. (contracts.running and "" or "  -  |cffff4040no Blood Pact season: contracts pay nothing|r"),
        Duration(resetIn), contracts.rerollsLeft))

    for i, card in ipairs(contractCards) do
        local c = contracts.contracts[i]
        if c then
            local buttons = nil
            if not c.done and contracts.rerollsLeft > 0 then
                local slot = c.slot
                buttons = { { "Reroll", function()
                    PlaySound("igMainMenuOptionCheckBoxOn")
                    AIO.Handle("ContractUI", "Reroll", slot)
                end } }
            end
            card:Set({
                painting = TYPE_ART[c.type] or "HunterSurvival",
                icon = (type(c.icon) == "string" and c.icon:find("^Interface")) and c.icon or SCROLL,
                kicker = c.done and "CONTRACT DONE" or "CONTRACT",
                chip = "+" .. c.marks .. " Marks",
                chipColor = c.done and { 0.6, 0.6, 0.6 } or { 0.2, 1, 0.2 },
                title = c.text,
                desc = "Reward: " .. RewardText(c),
                dim = c.done,
                buttons = buttons,
                tooltip = c.done and "Done. New contracts arrive at the daily reset."
                    or "Counts on any character of your account.",
            })
            local bar = contractBars[i]
            bar:SetMinMaxValues(0, math.max(1, c.target))
            bar:SetValue(math.min(c.progress, c.target))
            bar.text:SetText(c.done and "Done" or (c.progress .. " / " .. c.target))
            if c.done then bar:SetStatusBarColor(0.3, 0.6, 0.3) else bar:SetStatusBarColor(UI.PURPLE[1], UI.PURPLE[2], UI.PURPLE[3]) end
            card.desc:ClearAllPoints()
            card.desc:SetPoint("TOPLEFT", card.body, "TOPLEFT", 0, 0)
        else
            card:Hide()
        end
    end

    local open = 0
    for _, c in ipairs(contracts.contracts) do
        if not c.done then open = open + 1 end
    end
    contractSection:SetGlow(false)
end

-- ---------------------------------------------------------
-- Messages from the server
-- ---------------------------------------------------------

local function Num(v) return tonumber(v) or 0 end

local pactHandlers = AIO.AddHandlers("PactUI", {})

function pactHandlers.Update(player, s)
    if type(s) ~= "table" then
        return
    end
    local tiers = (type(s.tiers) == "table") and s.tiers or (pact and pact.tiers)
    pact = {
        active = s.active and true or false,
        running = s.running and true or false,
        name = type(s.name) == "string" and s.name or "Blood Pact",
        endsIn = Num(s.endsIn), claimEndsIn = Num(s.claimEndsIn),
        tierCount = Num(s.tierCount), marksPerTier = math.max(1, Num(s.marksPerTier)),
        marks = Num(s.marks), tier = Num(s.tier),
        claimedSet = {}, tiers = {},
    }
    for _, n in ipairs(type(s.claimed) == "table" and s.claimed or {}) do
        pact.claimedSet[Num(n)] = true
    end
    for _, t in ipairs(tiers or {}) do
        if type(t) == "table" then
            local row = { tier = Num(t.tier), gold = Num(t.gold), honor = Num(t.honor), big = t.big and true or false,
                label = type(t.label) == "string" and t.label or "", items = {} }
            for _, it in ipairs(type(t.items) == "table" and t.items or {}) do
                if tonumber(it.entry) then
                    table.insert(row.items, { entry = tonumber(it.entry), count = Num(it.count) })
                end
            end
            pact.tiers[row.tier] = row
        end
    end
    received = GetTime()
    DrawBand()
    DrawPactSection()
    pactSection:SetGlow(ClaimableCount() > 0)
    UI.SetData("pact", pact)
end

function pactHandlers.Refused(player, reason)
    if type(reason) == "string" and reason ~= "" then
        UIErrorsFrame:AddMessage(reason, 1.0, 0.1, 0.1, 1.0)
    end
end

local contractHandlers = AIO.AddHandlers("ContractUI", {})

function contractHandlers.Update(player, s)
    if type(s) ~= "table" then
        return
    end
    contracts = {
        resetIn = Num(s.resetIn), rerollsLeft = Num(s.rerollsLeft), running = s.running and true or false,
        contracts = {},
    }
    for _, c in ipairs(type(s.contracts) == "table" and s.contracts or {}) do
        if type(c) == "table" then
            table.insert(contracts.contracts, {
                slot = Num(c.slot), text = type(c.text) == "string" and c.text or "?", icon = c.icon,
                type = type(c.type) == "string" and c.type or "", progress = Num(c.progress),
                target = math.max(1, Num(c.target)), done = c.done and true or false,
                marks = Num(c.marks), gold = Num(c.gold), honor = Num(c.honor),
            })
        end
    end
    contractsReceived = GetTime()
    DrawContracts()
    UI.SetData("contracts", contracts)
end

function contractHandlers.Refused(player, reason)
    if type(reason) == "string" and reason ~= "" then
        UIErrorsFrame:AddMessage(reason, 1.0, 0.1, 0.1, 1.0)
    end
end

-- Countdowns: refresh the texts once a minute while the window is
-- open (the band and the visible page).
local tick = 0
if band then
    band:SetScript("OnUpdate", function(self, delta)
        tick = tick + delta
        if tick < 30 then
            return
        end
        tick = 0
        DrawBand()
        if pact then DrawPactSection() end
        if contracts then DrawContracts() end
    end)
end

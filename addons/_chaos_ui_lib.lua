-- =========================================================
-- CHAOS UI LIBRARY (AIO addon, client side)
--
-- Shared building blocks for our AIO addons, in the look of
-- the original 3.3.5a interface:
--   ChaosUI.Card(...)                picture card (banner, icon,
--                                    title, text, buttons): every page
--   ChaosUI.RewardButton, ProgressBar, Button, Icon, InfoRow,
--   Parchment, Ornament, RewardStrip
--   ChaosUI.CreateMinimapButton(...) round minimap button with a
--                                    round pulsing glow, draggable
--                                    around the minimap edge
--   ChaosUI.AddBarButton(...)        the Chaos bar
--   ChaosUI.FormatTime, FormatNumber, Gold, CountLines, colours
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
ChaosUI.allCards = {}          -- every card made with ChaosUI.Card (for /grudges debug)

ChaosUI.PURPLE = { 0.64, 0.21, 0.93 }
ChaosUI.PURPLE_HEX = "|cffa335ee"
ChaosUI.GREY = { 0.6, 0.6, 0.6 }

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

-- A price like the merchant shows it: the number and the gold coin.
-- Same format as Blizzard's GOLD_AMOUNT_TEXTURE (GlobalStrings.lua):
-- "%d|TInterface\MoneyFrame\UI-GoldIcon:%d:%d:2:0|t"; size 0 (the
-- default, as MoneyFrame.lua uses it) = the coin fits the font.
--   ChaosUI.Gold(10) -> coin + " 10"
function ChaosUI.Gold(amount, size)
    size = size or 0
    -- Coin first, then the amount (the user's choice).
    -- No space, so the coin sits close to the number. Offsets stay 0:
    -- the 3.3.5 client does not draw an inline texture with a NEGATIVE
    -- offset (":-2:-1" made the coin vanish, 2026-12-01); Blizzard's own
    -- money strings only use positive ones (GOLD_AMOUNT_TEXTURE ":2:0").
    return "|TInterface\\MoneyFrame\\UI-GoldIcon:" .. size .. ":" .. size .. ":0:0|t" .. ChaosUI.FormatNumber(amount)
end

-- 1234567 -> "1,234,567"
function ChaosUI.FormatNumber(n)
    local s = tostring(math.floor(tonumber(n) or 0))
    local result = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (result:gsub("^,", ""))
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

-- An icon in the achievement icon frame. Returns the holder frame;
-- the texture is holder.icon.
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

-- ---------------------------------------------------------
-- Button text on whole screen pixels.
-- At most UI scales a unit is not a whole number of screen pixels
-- (e.g. ~0.88 px), so buttons sit at fractional pixel positions. The
-- client draws the button art where it falls but snaps text to whole
-- pixels, so depending on where a button is, its label rounds up or
-- down by about a pixel (screenshot 22: some labels touched the
-- button's top edge). We centre the label ourselves and put its top on
-- an exact pixel, so nothing is left to round. Screen size as
-- Blizzard reads it (UIParent.lua UpdateMenuBarTop); pixels per unit =
-- effective scale x screen height / 768.
-- ---------------------------------------------------------

ChaosUI.allButtons = {}

function ChaosUI.PixelsPerUnit(frame)
    if not (GetScreenResolutions and GetCurrentResolution) then
        return nil, ""
    end
    local res = ({ GetScreenResolutions() })[GetCurrentResolution()] or ""
    local _, h = string.match(res, "(%d+).-(%d+)")
    h = tonumber(h)
    if not h or h <= 0 then
        return nil, res
    end
    return (frame or UIParent):GetEffectiveScale() * h / 768, res
end

function ChaosUI.SnapButtonText(b)
    local fs = b.GetFontString and b:GetFontString()
    if not fs or not b:IsVisible() then
        return
    end
    local top, bh, th = b:GetTop(), b:GetHeight(), fs:GetHeight()
    local ppu = ChaosUI.PixelsPerUnit(b)
    if not (top and ppu and bh and bh > 0 and th and th > 0) then
        return                                  -- not laid out yet: the client's own centring stays
    end
    local wantTop = top - (bh - th) / 2         -- centred, in the button's units
    local snapped = math.floor(wantTop * ppu + 0.5) / ppu
    fs:ClearAllPoints()
    fs:SetPoint("TOP", b, "TOP", 0, snapped - top)
end

function ChaosUI.SnapAllButtons()
    for _, b in ipairs(ChaosUI.allButtons) do
        ChaosUI.SnapButtonText(b)
    end
end

-- A standard red game button.
function ChaosUI.Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetWidth(width)
    b:SetHeight(22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    table.insert(ChaosUI.allButtons, b)
    b:HookScript("OnShow", ChaosUI.SnapButtonText)
    return b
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

-- ---------------------------------------------------------
-- Toasts: a reward pop-up in the look of the 3.3.5 achievement
-- alert (FrameXML AlertFrames.xml, AchievementAlertFrameTemplate),
-- rebuilt from its parts (user's choice, 2026-12-01):
--   300 x 88 banner UI-Achievement-Alert-Background (texcoords 0-.605,
--   0-.703); the icon frame sticking out top-left (124 x 124 at -26,16:
--   UI-Achievement-Bling ring 116, icon 50, UI-Achievement-IconFrame
--   72); the caption in GameFontBlackTiny (TOP 7,-23); the name in
--   GameFontHighlight (72..-60, 36 up); the shield UI-Achievement-Shields
--   (52 x 48, texcoords 0-.5, 0-.9) with the main amount; the glow
--   (400 x 171) and the shine (67 x 72, 240 px sweep) from
--   UI-Achievement-Alert-Glow. Ours on top: a reward strip under the
--   banner, every reward as icon + readable amount, hover for details.
-- Timing as AlertFrame_AnimateIn: 0.2 s in, 4.05 s hold (held while
-- the mouse is on it), 1.5 s out; the "LFG_Rewards" sound. Up to 3
-- stack upwards; a 4th pushes the oldest out. The timeline runs in
-- OnUpdate (alpha and position only), not the AnimationGroup API.
--   ChaosUI.Toast({
--       kicker = "BOUNTY COLLECTED", title = "Pawfurry",
--       icon = "Interface\\Icons\\...",
--       rewards = { { kind = "gold", amount = 270 }, { kind = "marks", amount = 100 },
--                   { kind = "honor", amount = 500 }, { kind = "item", entry = 123, count = 1 } },
--       section = "bounty", page = 1,               -- click: open that page
--   })
-- ---------------------------------------------------------

local ACH = "Interface\\AchievementFrame\\"
local TOAST_W, TOAST_H = 300, 88
local STRIP_H, STRIP_GAP = 24, -4               -- the reward strip tucks 4 px under the banner
-- 76 px up: just above the main action bar (user, 2026-12-01: Blizzard's
-- 128 + the strip room sat too high, screenshot 32).
local TOAST_GAP, TOAST_BOTTOM = 10, 76
local TOAST_STEP = TOAST_H + STRIP_H + STRIP_GAP + TOAST_GAP
local TOAST_MAX, TOAST_REWARDS = 3, 4
local TOAST_IN, TOAST_HOLD, TOAST_OUT, TOAST_HOVER_HOLD = 0.2, 4.05, 1.5, 1

local REWARD_ICON = {
    gold = "Interface\\MoneyFrame\\UI-GoldIcon",           -- the coin of money texts
    marks = "Interface\\Icons\\Spell_Shadow_DeathPact",    -- the Blood Pact emblem
}

local toastPool, toastShown = {}, {}

-- 270 -> "270", 2500 -> "2.5k", 12000 -> "12k" (for the shield).
local function ShortNumber(n)
    n = math.floor(tonumber(n) or 0)
    if n >= 10000 then
        return math.floor(n / 1000) .. "k"
    elseif n >= 1000 then
        return (string.format("%.1f", n / 1000):gsub("%.0$", "")) .. "k"
    end
    return tostring(n)
end

local function LayoutToasts()
    local y = TOAST_BOTTOM
    for _, f in ipairs(toastShown) do
        -- The strip hangs under the banner: room for it only when shown.
        local strip = f.hasStrip and (STRIP_H + STRIP_GAP) or 0
        f:ClearAllPoints()
        f:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, y + strip)
        y = y + strip + TOAST_H + TOAST_GAP
    end
end

-- Safe to call twice: a toast goes back to the pool only once.
local function ReleaseToast(f)
    f:Hide()
    for i, g in ipairs(toastShown) do
        if g == f then
            table.remove(toastShown, i)
            table.insert(toastPool, f)
            LayoutToasts()
            return
        end
    end
end

-- Hover anywhere on the toast (strip included) holds it.
local function SetHover(f, on)
    f.hover = on
    if on and f.phase == "out" then
        f.phase, f.hold = "hold", TOAST_HOVER_HOLD
        f:SetAlpha(1)
    end
end

local function RewardTooltip(owner, w)
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    if w.kind == "item" then
        GameTooltip:SetHyperlink("item:" .. w.entry)
    elseif w.kind == "gold" then
        GameTooltip:AddLine(ChaosUI.FormatNumber(w.amount) .. " gold", 1, 0.82, 0)
        GameTooltip:AddLine("Sent to you by mail.", 1, 1, 1)
    elseif w.kind == "marks" then
        GameTooltip:AddLine("+" .. ChaosUI.FormatNumber(w.amount) .. " Marks of Blood", 1, 0.82, 0)
        GameTooltip:AddLine("Added to your Blood Pact.", 1, 1, 1)
    elseif w.kind == "honor" then
        GameTooltip:AddLine("+" .. ChaosUI.FormatNumber(w.amount) .. " honor", 1, 0.82, 0)
    end
    GameTooltip:Show()
end

local function NewToast()
    local f = CreateFrame("Button", nil, UIParent)
    f:SetWidth(TOAST_W)
    f:SetHeight(TOAST_H)
    f:SetFrameStrata("DIALOG")
    f:RegisterForClicks("LeftButtonUp")
    f:Hide()

    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture(ACH .. "UI-Achievement-Alert-Background")
    bg:SetTexCoord(0, 0.605, 0, 0.703)
    bg:SetAllPoints(f)

    f.kicker = f:CreateFontString(nil, "ARTWORK", "GameFontBlackTiny")
    f.kicker:SetWidth(200)
    f.kicker:SetHeight(12)
    f.kicker:SetPoint("TOP", f, "TOP", 7, -23)
    f.title = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    f.title:SetHeight(16)
    f.title:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 72, 36)
    f.title:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -60, 36)

    -- The icon frame, sticking out top-left like the original.
    local icon = CreateFrame("Frame", nil, f)
    icon:SetWidth(124)
    icon:SetHeight(124)
    icon:SetPoint("TOPLEFT", f, "TOPLEFT", -26, 16)
    icon:SetFrameLevel(f:GetFrameLevel() + 2)
    local bling = icon:CreateTexture(nil, "BORDER")
    bling:SetTexture(ACH .. "UI-Achievement-Bling")
    bling:SetWidth(116)
    bling:SetHeight(116)
    bling:SetPoint("CENTER", icon, "CENTER", -1, 1)
    f.icon = icon:CreateTexture(nil, "ARTWORK")
    f.icon:SetWidth(50)
    f.icon:SetHeight(50)
    f.icon:SetPoint("CENTER", icon, "CENTER", 0, 3)
    local ring = icon:CreateTexture(nil, "OVERLAY")
    ring:SetTexture(ACH .. "UI-Achievement-IconFrame")
    ring:SetTexCoord(0, 0.5625, 0, 0.5625)
    ring:SetWidth(72)
    ring:SetHeight(72)
    ring:SetPoint("CENTER", icon, "CENTER", -1, 2)

    -- The shield on the right, with the main amount.
    local shield = CreateFrame("Frame", nil, f)
    shield:SetWidth(64)
    shield:SetHeight(64)
    shield:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -13)
    shield:SetFrameLevel(f:GetFrameLevel() + 1)
    local shieldTex = shield:CreateTexture(nil, "BACKGROUND")
    shieldTex:SetTexture(ACH .. "UI-Achievement-Shields")
    shieldTex:SetTexCoord(0, 0.5, 0, 0.9)
    shieldTex:SetWidth(52)
    shieldTex:SetHeight(48)
    shieldTex:SetPoint("TOPRIGHT", shield, "TOPRIGHT", 1, -6)
    f.shieldText = shield:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.shieldText:SetPoint("CENTER", shield, "CENTER", 7, 2)
    f.shield = shield

    -- Glow (raised over everything) and shine.
    local glowFrame = CreateFrame("Frame", nil, f)
    glowFrame:SetAllPoints(f)
    glowFrame:SetFrameLevel(f:GetFrameLevel() + 3)
    f.glow = glowFrame:CreateTexture(nil, "OVERLAY")
    f.glow:SetTexture(ACH .. "UI-Achievement-Alert-Glow")
    f.glow:SetBlendMode("ADD")
    f.glow:SetTexCoord(0, 0.78125, 0, 0.66796875)
    f.glow:SetWidth(400)
    f.glow:SetHeight(171)
    f.glow:SetPoint("CENTER", f, "CENTER", 0, 0)
    f.glow:SetAlpha(0)
    f.shine = glowFrame:CreateTexture(nil, "OVERLAY")
    f.shine:SetTexture(ACH .. "UI-Achievement-Alert-Glow")
    f.shine:SetBlendMode("ADD")
    f.shine:SetTexCoord(0.78125, 0.912109375, 0, 0.28125)
    f.shine:SetWidth(67)
    f.shine:SetHeight(72)
    f.shine:SetAlpha(0)

    -- The reward strip: a dark bar with a gold edge, tucked under the
    -- banner; one entry per reward (icon + amount), centred.
    local strip = CreateFrame("Frame", nil, f)
    strip:SetHeight(STRIP_H)
    strip:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 42, -STRIP_GAP)          -- centred under the banner
    strip:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -42, -STRIP_GAP)
    strip:SetFrameLevel(f:GetFrameLevel())
    strip:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    strip:SetBackdropColor(0.08, 0.05, 0.03, 0.95)
    strip:SetBackdropBorderColor(1, 0.82, 0, 0.8)
    strip:EnableMouse(true)
    strip:SetScript("OnEnter", function() SetHover(f, true) end)
    strip:SetScript("OnLeave", function() SetHover(f, false) end)
    f.strip = strip
    f.entries = {}
    for i = 1, TOAST_REWARDS do
        local e = CreateFrame("Frame", nil, strip)
        e:SetHeight(STRIP_H - 6)
        e:EnableMouse(true)
        e.icon = e:CreateTexture(nil, "ARTWORK")
        e.icon:SetWidth(14)
        e.icon:SetHeight(14)
        e.icon:SetPoint("LEFT", e, "LEFT", 0, 0)
        e.text = e:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        e.text:SetPoint("LEFT", e.icon, "RIGHT", 4, 0)
        e:SetScript("OnEnter", function(self)
            SetHover(f, true)
            RewardTooltip(self, self.reward)
        end)
        e:SetScript("OnLeave", function()
            SetHover(f, false)
            GameTooltip:Hide()
        end)
        e:Hide()
        f.entries[i] = e
    end

    f:SetScript("OnEnter", function(self) SetHover(self, true) end)
    f:SetScript("OnLeave", function(self) SetHover(self, false) end)
    f:SetScript("OnClick", function(self)
        -- A system with its own window (ChaosUI.OpenWindow[key], e.g. the
        -- War Table) opens that (its page = the window's tab); everything
        -- else opens its Book page.
        local open = self.section and ChaosUI.OpenWindow and ChaosUI.OpenWindow[self.section]
        if open then
            open(self.page)
        elseif self.section and ChaosUI.ShowSection then
            ChaosUI.ShowSection(self.section, self.page or 1)
        end
        ReleaseToast(self)
    end)

    -- The timeline (AlertFrame_AnimateIn and the template's animations).
    f:SetScript("OnUpdate", function(self, delta)
        self.t = self.t + delta
        local t = self.t
        -- Glow: up in 0.2 s, down in 0.5 s.
        if t < 0.2 then
            self.glow:SetAlpha(t / 0.2)
        elseif t < 0.7 then
            self.glow:SetAlpha(1 - (t - 0.2) / 0.5)
        else
            self.glow:SetAlpha(0)
        end
        -- Shine: up in 0.2 s, then 240 px to the right in 0.85 s,
        -- fading from 0.55 s for 0.5 s.
        local x, a = 0, 0
        if t < 0.2 then
            a = t / 0.2
        elseif t < 1.05 then
            x = 240 * (t - 0.2) / 0.85
            a = t < 0.55 and 1 or math.max(0, 1 - (t - 0.55) / 0.5)
        end
        self.shine:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", x, 8)
        self.shine:SetAlpha(a)

        if self.phase == "in" then
            self:SetAlpha(math.min(1, t / TOAST_IN))
            if t >= TOAST_IN then
                self.phase, self.hold = "hold", TOAST_HOLD
            end
        elseif self.phase == "hold" then
            if not self.hover then
                self.hold = self.hold - delta
                if self.hold <= 0 then
                    self.phase, self.out = "out", 0
                end
            end
        elseif self.phase == "out" then
            self.out = self.out + delta
            self:SetAlpha(math.max(0, 1 - self.out / TOAST_OUT))
            if self.out >= TOAST_OUT then
                ReleaseToast(self)
            end
        end
    end)
    return f
end

-- Icon and text of one reward entry.
local function RewardLook(w)
    if w.kind == "gold" then
        return REWARD_ICON.gold, { 0, 1, 0, 1 }, "|cffffd100" .. ChaosUI.FormatNumber(w.amount) .. " gold|r"
    elseif w.kind == "marks" then
        return REWARD_ICON.marks, nil, "+" .. ChaosUI.FormatNumber(w.amount) .. " Marks"
    elseif w.kind == "honor" then
        local icon = UnitFactionGroup("player") == "Horde" and "Interface\\PVPFrame\\PVP-Currency-Horde"
            or "Interface\\PVPFrame\\PVP-Currency-Alliance"            -- as ChaosUI.RewardButton
        return icon, { 0, 1, 0, 1 }, "+" .. ChaosUI.FormatNumber(w.amount) .. " honor"
    end
    local name, _, quality = GetItemInfo(w.entry)
    local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    local text = name or "Item"
    if c then
        text = string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, text)
    end
    if (w.count or 1) > 1 then
        text = w.count .. "x " .. text
    end
    return GetItemIcon(w.entry) or "Interface\\Icons\\INV_Misc_QuestionMark", nil, text
end

function ChaosUI.Toast(def)
    if #toastShown >= TOAST_MAX then
        ReleaseToast(toastShown[1])                 -- the oldest makes room
    end
    local f = table.remove(toastPool) or NewToast()

    f.icon:SetTexture(def.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    f.kicker:SetText(def.kicker or "")
    f.title:SetText(def.title or "")
    f.section, f.page = def.section, def.page

    -- The shield shows the main amount: gold, else Marks, else honor.
    local rewards = def.rewards or {}
    local main
    for _, kind in ipairs({ "gold", "marks", "honor" }) do
        for _, w in ipairs(rewards) do
            if not main and w.kind == kind then main = w end
        end
    end
    if main then
        local text = ShortNumber(main.amount)
        f.shieldText:SetFontObject(#text > 3 and "GameFontNormalSmall" or "GameFontNormal")
        f.shieldText:SetText(text)
        f.shield:Show()
    else
        f.shield:Hide()
    end

    -- The strip: entries side by side, centred.
    local n = math.min(#rewards, TOAST_REWARDS)
    local widths, total = {}, 0
    for i, e in ipairs(f.entries) do
        local w = rewards[i]
        if i <= n then
            e.reward = w
            local icon, coords, text = RewardLook(w)
            e.icon:SetTexture(icon)
            if coords then
                e.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
            else
                e.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            end
            e.text:SetText(text)
            widths[i] = 14 + 4 + e.text:GetStringWidth()
            e:SetWidth(widths[i])
            total = total + widths[i] + (i > 1 and 14 or 0)
            e:Show()
        else
            e:Hide()
        end
    end
    local x = -total / 2
    for i = 1, n do
        local e = f.entries[i]
        e:ClearAllPoints()
        e:SetPoint("LEFT", f.strip, "CENTER", x, 0)
        x = x + widths[i] + 14
    end
    if n > 0 then f.strip:Show() else f.strip:Hide() end
    f.hasStrip = n > 0

    f.t, f.phase, f.hover = 0, "in", false
    f:SetAlpha(0)
    f.glow:SetAlpha(0)
    f.shine:SetAlpha(0)
    table.insert(toastShown, f)
    LayoutToasts()
    f:Show()
    PlaySound(def.sound or "LFG_Rewards")
    return f
end

-- ---------------------------------------------------------
-- The wanted-on-map controls, the same on every page that has them
-- (Wanted page strip, Call to Arms bar): Blizzard's checkbox
-- (UICheckButtonTemplate) "Show on map" switches the markers of
-- addons/bounty_map.lua on/off, and under it "Open map" opens the
-- world map. 124 x 48; place it with its BOTTOMRIGHT.
--   local mc = ChaosUI.MapControls(parent, "GlobalNameForTheCheckbox")
--   mc:Refresh()   -- re-read the switch (also on show and on every change)
-- ---------------------------------------------------------

ChaosUI.MAP_CONTROLS_W, ChaosUI.MAP_CONTROLS_H = 124, 48

function ChaosUI.MapControls(parent, checkName)
    local c = CreateFrame("Frame", nil, parent)
    c:SetWidth(ChaosUI.MAP_CONTROLS_W)
    c:SetHeight(ChaosUI.MAP_CONTROLS_H)

    c.open = ChaosUI.Button(c, "Open map", ChaosUI.MAP_CONTROLS_W, function()
        PlaySound("igMainMenuOptionCheckBoxOn")
        ShowUIPanel(WorldMapFrame)
    end)
    c.open:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", 0, 0)

    c.check = CreateFrame("CheckButton", checkName, c, "UICheckButtonTemplate")
    c.check:SetWidth(24)
    c.check:SetHeight(24)
    c.check:SetPoint("BOTTOMLEFT", c.open, "TOPLEFT", -2, 0)
    -- The template's label ($parentText); made here if a client lacks it.
    local label = checkName and _G[checkName .. "Text"]
    if not label then
        label = c.check:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        label:SetPoint("LEFT", c.check, "RIGHT", -2, 0)
    end
    label:SetText("Show on map")
    c.check:SetScript("OnClick", function(self)
        local on = self:GetChecked() and true or false
        PlaySound(on and "igMainMenuOptionCheckBoxOn" or "igMainMenuOptionCheckBoxOff")
        if ChaosUI.SetWantedOnMap then
            ChaosUI.SetWantedOnMap(on)
        end
    end)

    function c:Refresh()
        local on = ChaosUI.WantedOnMap and ChaosUI.WantedOnMap() or false
        self.check:SetChecked(on and 1 or nil)
    end
    c:SetScript("OnShow", function(self) self:Refresh() end)
    if ChaosUI.OnWantedOnMap then                      -- addons/bounty_map.lua loads before the pages
        table.insert(ChaosUI.OnWantedOnMap, function() c:Refresh() end)
    end
    c:Refresh()
    return c
end

-- Opens the world map at a zone by its name (the map's own
-- zone list, so it works in any client language that matches).
-- Open the world map on a zone (by its name as GetMapZones lists
-- it). Returns true if the zone is on the world map.
-- ChaosUI.huntZones = { [zone name] = true } is set by
-- addons/bounty_map.lua while the wanted are shown on the map; the
-- Blood Zone overlay then leaves those zone maps alone.
ChaosUI.huntZones = nil

function ChaosUI.ShowZoneOnMap(zoneName)
    ShowUIPanel(WorldMapFrame)
    for continent = 1, 4 do
        local zonesOnMap = { GetMapZones(continent) }
        for index, name in ipairs(zonesOnMap) do
            if name == zoneName then
                SetMapZoom(continent, index)
                return true
            end
        end
    end
    UIErrorsFrame:AddMessage(tostring(zoneName) .. " is not on the world map.", 1.0, 0.1, 0.1, 1.0)
    return false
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

-- How many lines a text needs in a font string's font at a given
-- width (the 3.3.5 client has no GetStringHeight/IsTruncated).
-- Each line ("\n") is measured on a hidden font string and divided
-- by the width; word wrapping wastes a little, hence 0.95.
local measurer = nil

function ChaosUI.CountLines(fs, text, width)
    if not text or text == "" or not width or width <= 0 then
        return 0
    end
    if not measurer then
        measurer = UIParent:CreateFontString(nil, "BACKGROUND", "GameFontHighlightSmall")
        measurer:Hide()
    end
    local font, size, flags = fs:GetFont()
    if font then
        measurer:SetFont(font, size, flags)
    end
    local lines = 0
    for line in (text .. "\n"):gmatch("(.-)\n") do
        measurer:SetText(line ~= "" and line or " ")
        lines = lines + math.max(1, math.ceil(measurer:GetStringWidth() / (width * 0.95)))
    end
    return lines
end

-- Card buttons: room between them and to the card's edge, and the
-- button fonts (UIPanelButtonTemplate's own, or their Small
-- versions; FrameXML UIPanelTemplates.xml / FontStyles.xml).
local BUTTON_GAP, BUTTON_MARGIN = 4, 8

local function ButtonFont(b, small)
    if b.smallFont == small then
        return
    end
    b.smallFont = small
    b:SetNormalFontObject(small and GameFontNormalSmall or GameFontNormal)
    b:SetHighlightFontObject(small and GameFontHighlightSmall or GameFontHighlight)
    b:SetDisabledFontObject(small and GameFontDisableSmall or GameFontDisable)
end

function ChaosUI.Card(parent, x, y, w, h, bannerH, big)

    local card = CreateFrame("Frame", nil, parent)
    card.isCard = true                            -- for /grudges debug
    table.insert(ChaosUI.allCards, card)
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

    -- The title takes up to two lines (cut with "..." after that),
    -- grows upwards from the bottom of the banner, and keeps clear of
    -- the chip in the top-right corner. Sizes come from the fonts.
    card.title:SetJustifyV("BOTTOM")
    local _, titleSize = card.title:GetFont()
    local titleLineH = (titleSize or 12) + 2
    local _, chipSize = card.chip:GetFont()
    local chipBottom = 6 + (chipSize or 12) + 2           -- from the banner's top

    local function Layout(withIcon)
        card.title:ClearAllPoints()
        card.kicker:ClearAllPoints()
        local left = withIcon and (6 + iconSize + 8) or 8
        local bottom = withIcon and 9 or 6
        card.title:SetPoint("BOTTOMLEFT", banner, "BOTTOMLEFT", left, bottom)

        local width = bw - left - 8
        local lines = card.title:GetStringWidth() > width and 2 or 1
        -- Two lines that would reach the chip: make room beside it.
        local chipW = card.chip:GetText() ~= "" and card.chip:GetStringWidth() or 0
        if lines == 2 and chipW > 0 and bh - bottom - 2 * titleLineH < chipBottom then
            width = width - chipW - 6
        end
        card.title:SetWidth(width)
        card.title:SetHeight(lines * titleLineH)
        card.titleLines = lines

        if withIcon then
            card.kicker:SetPoint("BOTTOMLEFT", card.title, "TOPLEFT", 0, 2)
        else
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
    -- The description gets a fixed number of lines: as many as fit
    -- between the banner and the button row, or card.descLines /
    -- c.descLines when the page puts its own content in the body.
    -- Longer text is cut with "..." and shown in full on hover.
    local _, descSize = card.desc:GetFont()
    card.descLineH = (descSize or 10) + 3
    card.autoDescLines = math.max(1, math.floor((h - 4 - bh - 7 - 34) / card.descLineH))

    card.buttons = {}
    for i = 1, 2 do
        local b = ChaosUI.Button(card, "", 10, nil)
        b.smallFont = false          -- the template's own fonts: ButtonFont changes nothing until needed
        b:Hide()
        card.buttons[i] = b
    end

    card:SetScript("OnEnter", function(self)
        if self.tip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(self.title:GetText() or "", 1, 0.82, 0, true)
            if self.tip ~= " " then                       -- " " = only the full title
                GameTooltip:AddLine(self.tip, 1, 1, 1, true)
            end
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
        Layout(c.icon ~= nil)                     -- after the title and chip texts: it measures them

        local lines = c.descLines or self.descLines or self.autoDescLines
        self.desc:SetHeight(lines * self.descLineH)
        self.desc:SetText(c.desc or "")
        self.descLinesShown = lines
        -- Hover shows what doesn't fit: a cut title or description.
        local tip = c.tooltip
        local descCut = (c.desc or "") ~= "" and ChaosUI.CountLines(self.desc, c.desc, self.desc:GetWidth()) > lines
        if descCut then
            tip = c.desc .. (tip and ("\n\n" .. tip) or "")
        end
        self.descCut = descCut
        self.titleCut = ChaosUI.CountLines(self.title, c.title or "", self.title:GetWidth()) > self.titleLines
        self.tip = tip or (self.titleCut and " " or nil)    -- the tooltip's first line is the full title

        -- Buttons in the bottom-right corner, the last one rightmost.
        -- They always stay inside the card: if they don't fit at their
        -- natural size, they switch to the small button font; if they
        -- still don't, they share the room (the text is cut).
        local defs = c.buttons or {}
        local n = math.min(#defs, #self.buttons)
        local room = w - 2 * BUTTON_MARGIN
        local function Measure(small)
            local total = 0
            for i = 1, n do
                local b = self.buttons[i]
                ButtonFont(b, small)
                b:SetText(defs[i][1])
                b.wantW = math.max(small and 60 or 80, b:GetFontString():GetStringWidth() + (small and 16 or 24))
                total = total + b.wantW
            end
            return total + math.max(0, n - 1) * BUTTON_GAP
        end
        local total = Measure(false)
        if total > room then
            total = Measure(true)
        end
        local gaps = math.max(0, n - 1) * BUTTON_GAP
        local scale = total > room and (room - gaps) / (total - gaps) or 1
        local right = -BUTTON_MARGIN
        for i = n, 1, -1 do
            local b, def = self.buttons[i], defs[i]
            local bw = math.floor(b.wantW * scale)
            b:SetWidth(bw)
            -- Fix the text's width only when the button had to shrink (so
            -- it's cut with "..."); a fixed width otherwise is left off:
            -- with it, the inline coin of "Open a portal |T..|t10" was not
            -- drawn (screenshot 18). 0 = size to the text again.
            if scale < 1 then
                b:GetFontString():SetWidth(bw - 8)
                b.textWidthSet = true
            elseif b.textWidthSet then
                b:GetFontString():SetWidth(0)
                b.textWidthSet = nil
            end
            b:SetScript("OnClick", def[2])
            b:ClearAllPoints()
            b:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", right, 8)
            right = right - bw - BUTTON_GAP
            b:Show()
            ChaosUI.SnapButtonText(b)             -- the label on whole pixels (new text, new place)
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

-- ---------------------------------------------------------
-- In-world documents (the "World of Warcraft" look)
--
-- Parchment: a quest-style page: the achievement parchment at full
-- brightness, a thin dark-brown edge, text in Blizzard's quest
-- fonts and ink colours (Constants.lua MATERIAL_TEXT_COLOR_TABLE:
-- parchment ink 0.18/0.12/0.06, titles black).
--   local page = ChaosUI.Parchment(parent, x, y, w, h)
--   page:Title("Writ of Execution")      -> fontstring (QuestTitleFont)
--   page:Text(text, width, font)          -> fontstring (QuestFont, ink)
--   ChaosUI.Ornament(parent, width)        -> the quest frame's
--                                             UI-HorizontalBreak
-- ---------------------------------------------------------

ChaosUI.INK = { 0.18, 0.12, 0.06 }
ChaosUI.INK_TITLE = { 0, 0, 0 }

local function DocBase(parent, x, y, w, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    f:SetWidth(w)
    f:SetHeight(h)
    f:SetBackdrop({
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    return f
end

function ChaosUI.Ornament(parent, width)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture("Interface\\QuestFrame\\UI-HorizontalBreak")
    t:SetWidth(width or 256)
    t:SetHeight(32)
    return t
end

function ChaosUI.Parchment(parent, x, y, w, h)
    local f = DocBase(parent, x, y, w, h)
    f:SetBackdropBorderColor(0.35, 0.25, 0.12, 1)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\AchievementFrame\\UI-Achievement-Parchment")
    bg:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -4)
    bg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 4)
    bg:SetTexCoord(0, 0.75, 0, 1)
    -- Slightly darker edges, like an old page.
    local burn = f:CreateTexture(nil, "BORDER")
    burn:SetAllPoints(bg)
    burn:SetTexture(0.35, 0.22, 0.08, 0.12)

    function f:Title(text)
        local fs = self:CreateFontString(nil, "OVERLAY", "QuestTitleFont")
        fs:SetText(text)
        fs:SetTextColor(ChaosUI.INK_TITLE[1], ChaosUI.INK_TITLE[2], ChaosUI.INK_TITLE[3])
        fs:SetShadowOffset(0, 0)
        return fs
    end

    function f:Text(text, width, font)
        local fs = self:CreateFontString(nil, "OVERLAY", font or "QuestFont")
        fs:SetWidth(width or (w - 40))
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        fs:SetText(text or "")
        fs:SetTextColor(ChaosUI.INK[1], ChaosUI.INK[2], ChaosUI.INK[3])
        fs:SetShadowOffset(0, 0)
        return fs
    end
    return f
end

-- ---------------------------------------------------------
-- Info row: a small icon and one line of text, for character
-- details (race, class, guild, faction, status, record).
--   local r = ChaosUI.InfoRow(parent, width, font, iconSize)
--   r:Set(text, iconPath, coords, grey)   -- coords {l,r,t,b};
--     default crops the icon border; grey desaturates the icon.
-- ---------------------------------------------------------

function ChaosUI.InfoRow(parent, width, font, iconSize)
    iconSize = iconSize or 14
    local r = CreateFrame("Frame", nil, parent)
    r:SetWidth(width)
    r:SetHeight(iconSize + 2)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetWidth(iconSize)
    r.icon:SetHeight(iconSize)
    r.icon:SetPoint("LEFT", r, "LEFT", 0, 0)
    r.text = r:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    r.text:SetPoint("LEFT", r.icon, "RIGHT", 5, 0)
    r.text:SetPoint("RIGHT", r, "RIGHT", 0, 0)
    r.text:SetJustifyH("LEFT")
    function r:Set(text, icon, coords, grey)
        self.text:SetText(text or "")
        if icon then
            self.icon:SetTexture(icon)
            local c = coords or { 0.07, 0.93, 0.07, 0.93 }
            self.icon:SetTexCoord(c[1], c[2], c[3], c[4])
            self.icon:SetDesaturated(grey and 1 or nil)
            self.icon:Show()
        else
            self.icon:Hide()
        end
        self:Show()
    end
    return r
end

-- ---------------------------------------------------------
-- Tooltips for markers ON the world map. WorldMapFrame.lua's
-- WorldMapBlobFrame_OnUpdate runs every frame while the mouse is over
-- the map and hides (or re-anchors) WorldMapTooltip unless
-- WorldMapPOIFrame.allowBlobTooltip is false. Blizzard's own markers
-- (WorldMapUnit_OnEnter/OnLeave) switch it off while hovered, and put
-- the tooltip on the side of the marker facing the map's centre.
--   local tip = ChaosUI.MapTooltip(owner)   -- then AddLine..., tip:Show()
--   ChaosUI.MapTooltipHide()                -- in OnLeave
-- ---------------------------------------------------------

function ChaosUI.MapTooltip(owner)
    local tip = WorldMapTooltip or GameTooltip
    if WorldMapPOIFrame then
        WorldMapPOIFrame.allowBlobTooltip = false
    end
    local x = owner:GetCenter()
    local parentX = WorldMapButton and WorldMapButton:GetCenter()
    if x and parentX and x > parentX then
        tip:SetOwner(owner, "ANCHOR_LEFT")
    else
        tip:SetOwner(owner, "ANCHOR_RIGHT")
    end
    return tip
end

-- Our markers and labels on the world map are buttons, so they catch
-- the mouse. Right-click means "zoom out" on the map (FrameXML
-- WorldMapButton_OnClick -> WorldMapZoomOutButton_OnClick); pass it on
-- so the map behaves the same over our markers.
--   ChaosUI.MapButtonClicks(button, onLeftClick)
function ChaosUI.MapButtonClicks(button, onLeftClick)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetScript("OnClick", function(self, mouseButton)
        if mouseButton == "RightButton" then
            if WorldMapZoomOutButton_OnClick then
                WorldMapZoomOutButton_OnClick()
            end
        else
            onLeftClick(self)
        end
    end)
end

function ChaosUI.MapTooltipHide()
    if WorldMapPOIFrame then
        WorldMapPOIFrame.allowBlobTooltip = true
    end
    (WorldMapTooltip or GameTooltip):Hide()
end

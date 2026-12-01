-- =========================================================
-- MOST WANTED (Bounties UI, AIO addon, client side)
--
-- A section of the Book of Grudges with two pages:
--   Wanted          up to 6 wanted posters (cards): class icon
--                   (Icons-Classes + CLASS_ICON_TCOORDS, like the
--                   battleground scoreboard), name in class colour,
--                   level, faction, the total bounty, what YOU would
--                   get, where the target was last seen (up to 5
--                   minutes ago), whether you can collect it.
--   Sign a Writ     the Writ of Execution (parchment): name with a
--                   live dossier (race, class, guild, faction,
--                   online, PvP record, gold already on the head),
--                   price and ledger; "Your Writs" card with each
--                   open writ, and the realm's recent collections.
-- Plus Call to Arms cards (the biggest bounty you can collect;
-- "there's a price on your head").
--
-- Server: bounty/bounty.lua (BountyUI: Update, Refused, Placed;
-- client sends Place(name, gold)). State shared as
-- ChaosUI.SetData("bounty", ...).
-- Needs addons/_chaos_ui_lib.lua and _chaos_ui_main.lua.
-- =========================================================

local AIO = AIO or require("AIO")

if AIO.AddAddon() then
    return
end

local UI = ChaosUI
local I = UI.ICONS

local CLASS_ICONS = "Interface\\WorldStateFrame\\Icons-Classes"
local CLASS_TOKEN = { [1] = "WARRIOR", [2] = "PALADIN", [3] = "HUNTER", [4] = "ROGUE", [5] = "PRIEST",
    [6] = "DEATHKNIGHT", [7] = "SHAMAN", [8] = "MAGE", [9] = "WARLOCK", [11] = "DRUID" }
local CLASS_NAME = { [1] = "Warrior", [2] = "Paladin", [3] = "Hunter", [4] = "Rogue", [5] = "Priest",
    [6] = "Death Knight", [7] = "Shaman", [8] = "Mage", [9] = "Warlock", [11] = "Druid" }

local RACE_NAME = { [1] = "Human", [2] = "Orc", [3] = "Dwarf", [4] = "Night Elf", [5] = "Undead", [6] = "Tauren",
    [7] = "Gnome", [8] = "Troll", [10] = "Blood Elf", [11] = "Draenei" }

-- Faction words in colour; dark variants for parchment ink.
local function Faction(team, onParchment)
    if team == 1 then
        return (onParchment and "|cff8b0000" or "|cffff4040") .. "Horde|r"
    end
    return (onParchment and "|cff0b3d91" or "|cff4f9bff") .. "Alliance|r"
end

local function OnlineWord(online, onParchment)
    if online then
        return (onParchment and "|cff1a6b1a" or "|cff40ff40") .. "online|r"
    end
    return (onParchment and "|cff5a4a3a" or "|cff999999") .. "offline|r"
end

-- "Level 82 Troll Hunter"
local function Who(t)
    return string.format("Level %d %s %s", t.level or 0, RACE_NAME[t.race] or "", CLASS_NAME[t.class] or "")
end

-- Icons for character details (all checked in the client's
-- SpellIcon.dbc / FrameXML). Dwarf, Gnome and Undead have only a
-- male portrait in 3.3.5.
local RACE_ICON = { [1] = "Human", [2] = "Orc", [3] = "Dwarf", [4] = "Nightelf", [5] = "Undead", [6] = "Tauren",
    [7] = "Gnome", [8] = "Troll", [10] = "Bloodelf", [11] = "Draenei" }
local MALE_ONLY = { [3] = true, [5] = true, [7] = true }
local ICON_GUILD = "Interface\\Icons\\INV_Shirt_GuildTabard_01"
local ICON_HORDE = "Interface\\Icons\\Achievement_PVP_H_16"
local ICON_ALLIANCE = "Interface\\Icons\\Achievement_PVP_A_16"
local ICON_ONLINE = "Interface\\FriendsFrame\\StatusIcon-Online"     -- FRIENDS_TEXTURE_ONLINE
local ICON_OFFLINE = "Interface\\FriendsFrame\\StatusIcon-Offline"   -- FRIENDS_TEXTURE_OFFLINE
local ICON_SEEN = "Interface\\Icons\\Spell_Holy_MindVision"
local ICON_RECORD = "Interface\\Icons\\Achievement_BG_KillXEnemies_GeneralsRoom"
local ICON_UNKNOWN = "Interface\\Icons\\INV_Misc_QuestionMark"
local FULL = { 0, 1, 0, 1 }

local function RaceIcon(race, gender)
    local n = RACE_ICON[race]
    if not n then
        return ICON_UNKNOWN
    end
    return "Interface\\Icons\\Achievement_Character_" .. n .. "_"
        .. ((gender == 1 and not MALE_ONLY[race]) and "Female" or "Male")
end

local function ClassCoords(class)
    return CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[CLASS_TOKEN[class] or ""]
end

local PAD = 14
local W = UI.CONTENT_WIDTH - 2 * PAD
local TOP = -34

local state = nil
local received = 0

local function Ago(seconds)
    seconds = math.max(0, math.floor(seconds))
    if seconds < 60 then return "just now" end
    if seconds < 3600 then return math.floor(seconds / 60) .. " min ago" end
    return math.floor(seconds / 3600) .. " h ago"
end

local function Left(seconds)
    seconds = math.max(0, math.floor(seconds))
    if seconds >= 3600 then
        return string.format("%dh %02dm", math.floor(seconds / 3600), math.floor(seconds % 3600 / 60))
    end
    return math.floor(seconds / 60) .. " min"
end

local function ClassColor(class)
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[CLASS_TOKEN[class] or ""]
    if c then
        return string.format("|cff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
    end
    return "|cffffffff"
end

-- ---------------------------------------------------------
-- Section
-- ---------------------------------------------------------

local function Tooltip()
    GameTooltip:AddLine("Most Wanted", UI.PURPLE[1], UI.PURPLE[2], UI.PURPLE[3])
    if not state or #state.posters == 0 then
        GameTooltip:AddLine("No bounties right now.", 0.7, 0.7, 0.7)
        return
    end
    for i = 1, math.min(5, #state.posters) do
        local t = state.posters[i]
        GameTooltip:AddDoubleLine(t.name, t.gold .. " gold" .. (t.marks > 0 and (" + " .. t.marks .. " Marks") or ""),
            1, 1, 1, 1, 0.82, 0)
    end
end

local section = UI.AddSection({
    key = "bounty",
    title = "Most Wanted",
    icon = I.MARKED,
    order = 25,
    barOrder = 900,          -- last on the Chaos bar, so the older buttons keep their slots
    art = "RogueAssassination",
    pages = { "Wanted", "Sign a Writ" },
    pageIcons = { I.MARKED, I.COIN_GOLD },
    tooltip = Tooltip,
})
section:SetUnavailable("Waiting for the bounty board...")

-- ---------------------------------------------------------
-- Wanted: up to 6 posters, 3 x 2
-- ---------------------------------------------------------

local wp = section.pages[1]
local POSTER_COLS, POSTER_GAP = 3, 10
local POSTER_W = (W - (POSTER_COLS - 1) * POSTER_GAP) / POSTER_COLS
local POSTER_H = 180                    -- two rows, then the map strip
local posters = {}
for i = 1, 6 do
    local col, row = (i - 1) % POSTER_COLS, math.floor((i - 1) / POSTER_COLS)
    posters[i] = UI.Card(wp, PAD + col * (POSTER_W + POSTER_GAP), TOP - row * (POSTER_H + POSTER_GAP),
        POSTER_W, POSTER_H, 58, false)
    posters[i].descLines = 7          -- posters have no buttons: the text may use that row too
end
local emptyCard = UI.Card(wp, PAD, TOP, W, 150, 80, true)

-- The map strip under the posters (addons/bounty_map.lua): every wanted
-- head on the world map, at every level. Same look as the Most Wanted
-- bar on Call to Arms (achievement parchment, icon in the achievement
-- frame); right: Blizzard's checkbox (UICheckButtonTemplate) to switch
-- the markers on/off, and under it a button that opens the map.
local STRIP_H = 58
local STRIP_RIGHT_W = UI.MAP_CONTROLS_W  -- the checkbox + its label, and the button
local strip = CreateFrame("Frame", nil, wp)
strip:SetPoint("TOPLEFT", wp, "TOPLEFT", PAD, TOP - 2 * POSTER_H - POSTER_GAP - 8)
strip:SetWidth(W)
strip:SetHeight(STRIP_H)
strip:SetBackdrop({
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
})
strip:SetBackdropBorderColor(1, 0.82, 0, 0.7)
strip.isBox = true
do
    local bg = strip:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\AchievementFrame\\UI-Achievement-Parchment-Horizontal")
    bg:SetPoint("TOPLEFT", strip, "TOPLEFT", 4, -4)
    bg:SetPoint("BOTTOMRIGHT", strip, "BOTTOMRIGHT", -4, 4)
    bg:SetTexCoord(0, 1, 1 - (STRIP_H - 8) / 256, 1)
    bg:SetVertexColor(0.55, 0.45, 0.4)
end
strip.icon = UI.Icon(strip, 40, I.MAP)
strip.icon:SetPoint("LEFT", strip, "LEFT", 10, 0)
local STRIP_TEXT_W = W - (10 + 40 + 10) - (STRIP_RIGHT_W + 16)
strip.title = strip:CreateFontString(nil, "OVERLAY", "GameFontNormal")
strip.title:SetPoint("TOPLEFT", strip.icon, "TOPRIGHT", 10, -2)
strip.title:SetWidth(STRIP_TEXT_W)
strip.title:SetHeight(14)
strip.title:SetJustifyH("LEFT")
strip.title:SetText("Most Wanted on your world map")
strip.sub = strip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
strip.sub:SetPoint("TOPLEFT", strip.title, "BOTTOMLEFT", 0, -3)
strip.sub:SetWidth(STRIP_TEXT_W)
strip.sub:SetHeight(26)
strip.sub:SetJustifyH("LEFT")
strip.sub:SetJustifyV("TOP")

strip.controls = UI.MapControls(strip, "ChaosWantedMapCheck")
strip.controls:SetPoint("BOTTOMRIGHT", strip, "BOTTOMRIGHT", -10, 7)

local function DrawMapStrip()
    local on = UI.WantedOnMap and UI.WantedOnMap() or false
    if on then
        strip.sub:SetText("|cff40ff40On:|r every wanted head is marked on your world map, live while it is open.")
    else
        strip.sub:SetText("|cff999999Off.|r Tick \"Show on map\" to mark every wanted head on your world map.")
    end
end
strip:SetScript("OnShow", DrawMapStrip)
if UI.OnWantedOnMap then
    table.insert(UI.OnWantedOnMap, DrawMapStrip)
end
DrawMapStrip()

local function SetClassIcon(card, class)
    local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[CLASS_TOKEN[class] or ""]
    if coords then
        card.iconFrame.icon:SetTexture(CLASS_ICONS)
        card.iconFrame.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
    end
end

local function DrawWanted()
    local list = state.posters
    if #list == 0 then
        for _, c in ipairs(posters) do c:Hide() end
        emptyCard:Set({
            painting = "RogueSubtlety",
            icon = I.MARKED,
            kicker = "MOST WANTED",
            title = "Nobody is wanted. Yet.",
            desc = "A " .. state.rules.autoMin .. "-kill streak puts a price on a head automatically. Or put "
                .. "your own gold on someone you dislike: Sign a Writ.",
            buttons = { { "Sign a Writ", function() UI.ShowSection("bounty", 2) end } },
        })
        emptyCard.iconFrame.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        return
    end
    emptyCard:Hide()
    local now = GetTime()
    for i, card in ipairs(posters) do
        local t = list[i]
        if t then
            local where
            if t.seenZone then
                where = "Last seen: " .. t.seenZone .. ", " .. Ago((t.seenAgo or 0) + (now - received))
            else
                where = "Not seen yet"
            end
            local collect
            if t.you then
                collect = "|cffff4040That's you.|r"
            elseif not t.collectable then
                -- Say why: your own writ, one of your characters, or nothing left for you.
                if t.ownAccount then
                    collect = "|cff999999One of your characters: not yours to collect.|r"
                elseif t.yourWrit then
                    collect = "|cffffd100Your own writ: someone else must collect it.|r"
                else
                    collect = "|cff999999Not yours to collect.|r"
                end
            elseif t.sameFaction then
                collect = "|cffffd100Your faction: only in the Killing Field.|r"
            else
                collect = "|cff33ff33Collect it anywhere.|r"
            end
            local reward = t.yourGold and t.collectable and not t.you
                and ("You'd get " .. UI.Gold(t.yourGold) .. ((t.yourMarks or 0) > 0 and (" + " .. t.yourMarks .. " Marks") or ""))
                or ((t.marks > 0) and ("+" .. t.marks .. " Marks of Blood") or "")
            local buttons = nil
            card:Set({
                painting = t.team == 1 and "WarlockDestruction" or "PaladinCombat",
                icon = CLASS_ICONS,
                kicker = t.streak > 0 and ("WANTED - " .. t.streak .. " KILLS") or "WANTED",
                chip = UI.Gold(t.gold),
                chipColor = { 1, 0.82, 0 },
                title = ClassColor(t.class) .. t.name .. "|r",
                desc = string.format("%s\n%s%s - %s\n%s\n%s\n%s", Who(t),
                    (t.guild ~= "") and ("|cff40ff40<" .. t.guild .. ">|r  ") or "", Faction(t.team),
                    OnlineWord(t.online), reward, where, collect),
                buttons = buttons,
                urgent = t.you,
                gold = t.collectable and not t.you,
                tooltip = string.format("PvP record: %d kills, %d deaths, best streak %d. ", t.kills, t.deaths, t.best)
                    .. (t.count > 1 and (t.count .. " bounties on this head. ") or "")
                    .. (t.streak > 0 and ("The realm's bounty grows with every kill of the streak. ") or "")
                    .. (t.expiresIn and ("Player bounty expires in " .. Left(t.expiresIn - (now - received)) .. ".") or ""),
            })
            SetClassIcon(card, t.class)
        else
            card:Hide()
        end
    end
end

-- ---------------------------------------------------------
-- Place a bounty: a Writ of Execution (quest parchment, quest
-- fonts and ink) and the stone board with your writs.
-- ---------------------------------------------------------

local pp = section.pages[2]
local WRIT_W = 312
local BOARD_W = W - WRIT_W - 10
local DOC_H = 422

local writ = UI.Parchment(pp, PAD, TOP, WRIT_W, DOC_H)
local writTitle = writ:Title("Writ of Execution")
writTitle:SetPoint("TOP", writ, "TOP", -12, -18)

local seal = UI.Icon(writ, 40, "Interface\\Icons\\Spell_Holy_SealOfBlood")
seal:SetPoint("TOPRIGHT", writ, "TOPRIGHT", -14, -10)

local orn = UI.Ornament(writ, WRIT_W - 40)
orn:SetPoint("TOP", writTitle, "BOTTOM", 12, 6)

local preamble = writ:Text("")
preamble:SetPoint("TOPLEFT", writ, "TOPLEFT", 20, -62)

local condemnedLabel = writ:Text("The condemned:", 120)
local nameBox = CreateFrame("EditBox", "ChaosBountyName", writ, "InputBoxTemplate")
nameBox:SetWidth(140)
nameBox:SetHeight(20)
nameBox:SetAutoFocus(false)
nameBox:SetMaxLetters(12)

-- The dossier: who the name belongs to (server lookup as you type).
-- Two columns of icon rows (race | class, guild | faction,
-- status | record) and one full-width line for a note or warning.
local DOS_W = WRIT_W - 40
local DOS_ROW = 18
local dossier = CreateFrame("Frame", nil, writ)
dossier:SetWidth(DOS_W)
dossier:SetHeight(1)
dossier:Hide()
local function InkRow(width)
    local r = UI.InfoRow(dossier, width, "QuestFontNormalSmall", 15)
    r.text:SetTextColor(ChaosUI.INK[1], ChaosUI.INK[2], ChaosUI.INK[3])
    r.text:SetShadowOffset(0, 0)
    r:Hide()
    return r
end
local dos = {}
for i, key in ipairs({ "race", "class", "guild", "faction", "status", "record" }) do
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    dos[key] = InkRow(DOS_W / 2 - 4)
    dos[key]:SetPoint("TOPLEFT", dossier, "TOPLEFT", col * (DOS_W / 2), -row * DOS_ROW)
end
dos.note = InkRow(DOS_W)

local priceLabel = writ:Text("The price:", 120)
local goldBox = CreateFrame("EditBox", "ChaosBountyGold", writ, "InputBoxTemplate")
goldBox:SetWidth(64)
goldBox:SetHeight(20)
goldBox:SetAutoFocus(false)
goldBox:SetNumeric(true)
goldBox:SetMaxLetters(4)
local coin = writ:CreateTexture(nil, "OVERLAY")
coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
coin:SetWidth(14)
coin:SetHeight(14)

-- A two-column ledger: what the collector gets, the Pact's tenth.
local function LedgerLine()
    local l = writ:Text("", WRIT_W - 130, "QuestFontNormalSmall")
    local r = writ:Text("", 90, "QuestFontNormalSmall")
    r:SetJustifyH("RIGHT")
    return l, r
end
local ledgerRule = writ:CreateTexture(nil, "ARTWORK")
ledgerRule:SetTexture(ChaosUI.INK[1], ChaosUI.INK[2], ChaosUI.INK[3], 0.5)
ledgerRule:SetHeight(1)
local collectL, collectR = LedgerLine()
local feeL, feeR = LedgerLine()
local payL, payR = LedgerLine()
local termsText = writ:Text("", WRIT_W - 40, "QuestFontNormalSmall")
local signature = writ:Text("", WRIT_W - 40, "QuestFontNormalSmall")
local sealButton = UI.Button(writ, "Seal the Writ", 120, nil)

-- Layout: every block follows the one above it, so a longer text
-- can never run into the form.
condemnedLabel:SetPoint("TOPLEFT", preamble, "BOTTOMLEFT", 0, -16)
nameBox:SetPoint("LEFT", condemnedLabel, "LEFT", 125, -1)
dossier:SetPoint("TOPLEFT", condemnedLabel, "BOTTOMLEFT", 0, -9)
-- The price follows the dossier, or the name field when it is empty.
local function PlacePrice()
    priceLabel:ClearAllPoints()
    if dossier:IsShown() then
        priceLabel:SetPoint("TOPLEFT", dossier, "BOTTOMLEFT", 0, -10)
    else
        priceLabel:SetPoint("TOPLEFT", condemnedLabel, "BOTTOMLEFT", 0, -16)
    end
end
PlacePrice()
goldBox:SetPoint("LEFT", priceLabel, "LEFT", 125, -1)
coin:SetPoint("LEFT", goldBox, "RIGHT", 4, 0)
ledgerRule:SetPoint("TOPLEFT", priceLabel, "BOTTOMLEFT", 0, -14)
ledgerRule:SetWidth(WRIT_W - 40)
local above = ledgerRule
for _, pair in ipairs({ { collectL, collectR }, { feeL, feeR }, { payL, payR } }) do
    pair[1]:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, above == ledgerRule and -6 or -3)
    pair[2]:SetPoint("TOP", pair[1], "TOP", 0, 0)
    pair[2]:SetPoint("RIGHT", writ, "RIGHT", -20, 0)
    above = pair[1]
end
termsText:SetPoint("TOPLEFT", payL, "BOTTOMLEFT", 0, -10)
sealButton:SetPoint("BOTTOMRIGHT", writ, "BOTTOMRIGHT", -16, 16)
signature:SetWidth(WRIT_W - 40)
signature:SetPoint("BOTTOMLEFT", writ, "BOTTOMLEFT", 20, 16 + 22 + 10)   -- above the button row

-- Your writs: a dark card (painted banner) with one entry per writ:
-- class icon, name in class colour, race and class, guild, faction,
-- online, the price and the time left; the PvP record in the
-- tooltip. Below: the realm's last collections.
local board = UI.Card(pp, PAD + WRIT_W + 10, TOP, BOARD_W, DOC_H, 56, false)
-- An accordion: the selected writ is open (every detail on its own
-- line with an icon), the others are compact rows; click to open.
-- Space on the board (422 px): banner to 60, writs from 64, then the
-- Recently collected box anchored to the bottom (8 px margin). With 3
-- writs (2 closed, 1 open) that is 64 + 2 x 57 + 167 = 345, a 4 px gap
-- and the box with one entry (65 px) down to 414.
local COLLAPSED_H, ROW_H, ENTRY_GAP = 52, 15, 5     -- collapsed: name, level + class, time left
local DETAIL_KEYS = { "race", "class", "guild", "faction", "status", "seen", "record" }
local EXPANDED_H = 40 + #DETAIL_KEYS * ROW_H + 22
local ENTRY_TOP = -64
local RECENT_GAP, RECENT_MARGIN = 4, 8          -- above the box, below it
local RECENT_HEAD, RECENT_LINE = 39, 26         -- box padding + title + rule; one 2-line entry
local RECENT_MAX = 5
local selectedWrit = nil      -- the open writ, by target name
local DrawPlace               -- defined below

local notes = {}
for i = 1, 3 do
    local n = CreateFrame("Frame", nil, board)
    n:SetWidth(BOARD_W - 16)
    n:SetHeight(COLLAPSED_H)
    n:SetFrameLevel(board:GetFrameLevel() + 3)
    n:EnableMouse(true)
    n:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    n:SetBackdropColor(0.12, 0.02, 0.02, 0.9)
    n:SetBackdropBorderColor(0.6, 0.1, 0.1, 0.9)
    n.icon = n:CreateTexture(nil, "ARTWORK")
    n.icon:SetWidth(28)
    n.icon:SetHeight(28)
    n.icon:SetPoint("TOPLEFT", n, "TOPLEFT", 7, -7)
    n.name = n:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    n.name:SetPoint("TOPLEFT", n.icon, "TOPRIGHT", 6, -1)
    n.gold = n:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    n.gold:SetPoint("TOPRIGHT", n, "TOPRIGHT", -8, -8)
    n.sub = n:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    n.sub:SetPoint("TOPLEFT", n.name, "BOTTOMLEFT", 0, -2)
    n.sub:SetTextColor(0.7, 0.7, 0.7)
    n.time = n:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    n.time:SetPoint("TOPLEFT", n.sub, "BOTTOMLEFT", 0, -2)
    n.time:SetTextColor(1, 0.82, 0)
    n.isBox = true                    -- /grudges debug checks text against this box
    n.rows = {}
    for k, key in ipairs(DETAIL_KEYS) do
        local r = UI.InfoRow(n, BOARD_W - 34, "GameFontHighlightSmall", 14)
        r:SetPoint("TOPLEFT", n, "TOPLEFT", 10, -40 - (k - 1) * ROW_H)
        n.rows[key] = r
    end
    n.bar = UI.ProgressBar(n, 10, -(40 + #DETAIL_KEYS * ROW_H + 5), BOARD_W - 36, 11)
    n.bar:SetStatusBarColor(0.75, 0.1, 0.1)
    n:SetScript("OnMouseDown", function(self)
        if self.data and selectedWrit ~= self.data.name then
            selectedWrit = self.data.name
            PlaySound("igMainMenuOptionCheckBoxOn")
            DrawPlace()
        end
    end)
    n:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(1, 0.82, 0, 1)
        local m = self.data
        if not m then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(ClassColor(m.class) .. m.name .. "|r")
        GameTooltip:AddDoubleLine("Price on the head", UI.Gold(m.gold), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("The Pact's tenth (kept)", UI.Gold(m.fee), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("Streak now / best", m.pvpStreak .. " / " .. m.best, 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddLine(" ")
        if not self.open then
            GameTooltip:AddLine("Click to open the dossier.", 0.25, 1, 0.25)
        end
        GameTooltip:AddLine("If nobody collects in time, the price comes back to you by mail.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    n:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(0.6, 0.1, 0.1, 0.9)
        GameTooltip:Hide()
    end)
    notes[i] = n
end

local boardEmpty = board:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
boardEmpty:SetWidth(BOARD_W - 28)
boardEmpty:SetJustifyH("CENTER")
boardEmpty:SetPoint("TOP", board, "TOP", 0, ENTRY_TOP - 8)
boardEmpty:SetTextColor(0.85, 0.85, 0.85)

-- Recently collected: who got paid for whose head. A box of its own at
-- the bottom of the board (same frame style as the writs, gold edge),
-- with as many entries as the writs above leave room for.
local recentBox = CreateFrame("Frame", nil, board)
recentBox:SetWidth(BOARD_W - 16)
recentBox:SetPoint("BOTTOM", board, "BOTTOM", 0, RECENT_MARGIN)
recentBox:SetFrameLevel(board:GetFrameLevel() + 3)
recentBox:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
recentBox:SetBackdropColor(0.06, 0.05, 0.03, 0.9)
recentBox:SetBackdropBorderColor(1, 0.82, 0, 0.6)
recentBox.isBox = true
local recentTitle = recentBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
recentTitle:SetPoint("TOPLEFT", recentBox, "TOPLEFT", 8, -8)
recentTitle:SetText("Recently collected")
local recentRule = recentBox:CreateTexture(nil, "ARTWORK")
recentRule:SetTexture(1, 0.82, 0, 0.4)
recentRule:SetHeight(1)
recentRule:SetPoint("TOPLEFT", recentBox, "TOPLEFT", 8, -26)
recentRule:SetPoint("TOPRIGHT", recentBox, "TOPRIGHT", -8, -26)
local recentLines = {}
for i = 1, RECENT_MAX do
    local l = recentBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    l:SetPoint("TOPLEFT", recentBox, "TOPLEFT", 8, -(RECENT_HEAD - 6) - (i - 1) * RECENT_LINE)
    l:SetWidth(BOARD_W - 32)
    l:SetJustifyH("LEFT")
    recentLines[i] = l
end

local function UpdateSummary()
    if not state then return end
    local r = state.rules
    local amount = tonumber(goldBox:GetText()) or 0
    local fee = math.floor(amount * r.feePercent / 100)
    local valid = amount >= r.minGold and amount <= r.maxGold
    collectL:SetText("Paid to whoever collects")
    collectR:SetText(amount > 0 and (UI.FormatNumber(amount - fee) .. " gold") or "-")
    feeL:SetText("The Pact's tenth, for the ink")
    feeR:SetText(amount > 0 and (UI.FormatNumber(fee) .. " gold") or "-")
    payL:SetText("You pay today")
    if amount <= 0 then
        payR:SetText("-")
    elseif not valid then
        payR:SetText("|cff990000" .. r.minGold .. " - " .. UI.FormatNumber(r.maxGold) .. " gold|r")
    elseif GetMoney() < amount * 10000 then
        payR:SetText("|cff990000not enough gold|r")
    else
        payR:SetText(UI.FormatNumber(amount) .. " gold")
    end
end
goldBox:SetScript("OnTextChanged", UpdateSummary)
nameBox:SetScript("OnEnterPressed", function(self) goldBox:SetFocus() end)
goldBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
for _, box in ipairs({ nameBox, goldBox }) do
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
end

sealButton:SetScript("OnClick", function()
    local name = nameBox:GetText()
    local amount = tonumber(goldBox:GetText())
    if name == "" or not amount then
        UIErrorsFrame:AddMessage("Name the condemned and set a price.", 1.0, 0.1, 0.1, 1.0)
        return
    end
    PlaySound("igMainMenuOptionCheckBoxOn")
    AIO.Handle("BountyUI", "Place", name, amount)
end)

function DrawPlace()
    local r = state.rules
    preamble:SetText("By the authority of the Book of Grudges, a price is set upon the head named below. The "
        .. "first blade to end them in a fair kill claims it; the signer stays nameless.")
    termsText:SetText(string.format("Holds for %d hours. If the head stays on, the price returns to you by "
        .. "mail. %d to %s gold, up to %d writs.", r.hours, r.minGold, UI.FormatNumber(r.maxGold), r.maxOpen))
    signature:SetText("Signed:  |cff5a3a1a~ a nameless friend ~|r")
    UpdateSummary()

    local count = #state.mine
    board:Set({
        painting = "RogueAssassination",
        icon = "Interface\\Icons\\Spell_Holy_SealOfBlood",
        kicker = "YOUR WRITS",
        chip = count .. " / " .. r.maxOpen,
        chipColor = count >= r.maxOpen and { 1, 0.25, 0.25 } or { 1, 0.82, 0 },
        title = count == 0 and "None signed" or (count == 1 and "One head priced" or (count .. " heads priced")),
        desc = "",
    })
    local now = GetTime()
    -- Keep the open writ if it still exists, otherwise open the first.
    local keep = false
    for _, m in ipairs(state.mine) do
        if m.name == selectedWrit then keep = true end
    end
    if not keep then
        selectedWrit = state.mine[1] and state.mine[1].name or nil
    end
    local y = ENTRY_TOP
    for i, n in ipairs(notes) do
        local m = state.mine[i]
        n.data = m
        if m then
            local open = m.name == selectedWrit
            n.open = open
            local cc = ClassCoords(m.class)
            if cc then
                n.icon:SetTexture(CLASS_ICONS)
                n.icon:SetTexCoord(cc[1], cc[2], cc[3], cc[4])
            else
                n.icon:SetTexture(I.MARKED)
                n.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            end
            n.name:SetText(ClassColor(m.class) .. m.name .. "|r")
            n.gold:SetText(UI.Gold(m.gold))
            local left = math.max(0, m.expiresIn - (now - received))
            n:ClearAllPoints()
            n:SetPoint("TOP", board, "TOP", 0, y)
            if open then
                n.sub:SetText("")
                n.time:SetText("")
                local r = n.rows
                r.race:Set(string.format("Level %d %s", m.level, RACE_NAME[m.race] or "?"), RaceIcon(m.race, m.gender))
                r.class:Set(ClassColor(m.class) .. (CLASS_NAME[m.class] or "?") .. "|r", cc and CLASS_ICONS or ICON_UNKNOWN, cc)
                if m.guild ~= "" then
                    r.guild:Set("|cff40ff40<" .. m.guild .. ">|r", ICON_GUILD)
                else
                    r.guild:Set("|cff999999No guild|r", ICON_GUILD, nil, true)
                end
                r.faction:Set(Faction(m.team), m.team == 1 and ICON_HORDE or ICON_ALLIANCE)
                r.status:Set(m.online and "|cff40ff40Online|r" or "|cff999999Offline|r",
                    m.online and ICON_ONLINE or ICON_OFFLINE, FULL)
                if m.seenZone then
                    r.seen:Set(m.seenZone .. " |cff999999" .. Ago(m.seenAgo + (now - received)) .. "|r", ICON_SEEN)
                else
                    r.seen:Set("|cff999999Not seen yet|r", ICON_SEEN, nil, true)
                end
                r.record:Set(string.format("%d kills / %d deaths", m.kills, m.deaths), ICON_RECORD)
                n.bar:SetMinMaxValues(0, math.max(1, m.total))
                n.bar:SetValue(left)
                n.bar.text:SetText(Left(left) .. " left")
                n.bar:Show()
                n:SetHeight(EXPANDED_H)
                n:SetBackdropColor(0.16, 0.03, 0.03, 0.95)
            else
                n.sub:SetText(string.format("Level %d %s", m.level, CLASS_NAME[m.class] or ""))
                n.time:SetText(Left(left) .. " left")
                for _, r in pairs(n.rows) do r:Hide() end
                n.bar:Hide()
                n:SetHeight(COLLAPSED_H)
                n:SetBackdropColor(0.08, 0.02, 0.02, 0.85)
            end
            y = y - (open and EXPANDED_H or COLLAPSED_H) - ENTRY_GAP
            n:Show()
        else
            n:Hide()
        end
    end
    local entriesBottom = y
    if count == 0 then
        boardEmpty:SetText("No writ bears your seal.\n\n|cffffd100Name someone on the writ to the left.|r "
            .. "Their face goes on the posters, and every blade on the realm gets a reason to look for them.")
    else
        boardEmpty:SetText("")
    end

    -- Recently collected: the box at the bottom, as many entries as fit
    -- under the writs (or under the empty text), at least one.
    -- px used from the top: the last writ's bottom (y has one gap too many), or the empty text
    local used = count > 0 and (-entriesBottom - ENTRY_GAP) or (-ENTRY_TOP + 96)
    local free = DOC_H - RECENT_MARGIN - RECENT_GAP - used - RECENT_HEAD
    local list = state.recent or {}
    local shown = math.max(1, math.min(RECENT_MAX, math.max(1, #list), math.floor(free / RECENT_LINE)))
    recentBox:SetHeight(RECENT_HEAD + shown * RECENT_LINE)
    for i, l in ipairs(recentLines) do
        local rc = list[i]
        if rc and i <= shown then
            l:SetText(string.format("|cffffd100%s|r took |cffff6060%s|r\n%s%s  |cff999999%s|r", rc.collector,
                rc.target, UI.Gold(rc.gold), rc.marks > 0 and (" +" .. rc.marks .. " Marks") or "", Ago(rc.ago)))
            l:Show()
        else
            l:Hide()
        end
    end
    if #list == 0 then
        recentLines[1]:SetText("|cff999999No head has been collected yet. Be the first.|r")
        recentLines[1]:Show()
    end
end

-- The dossier: ask the server who a name is, 0.7 s after typing stops.
local lookupWait = CreateFrame("Frame", nil, writ)
lookupWait:Hide()
lookupWait:SetScript("OnUpdate", function(self, elapsed)
    self.left = (self.left or 0) - elapsed
    if self.left <= 0 then
        self:Hide()
        local name = nameBox:GetText()
        if name and #name >= 2 then
            AIO.Handle("BountyUI", "Lookup", name)
        end
    end
end)
-- SetDossier(nil) clears; SetDossier(d) fills from a lookup;
-- SetDossier(nil, "message") shows only an error line.
local function SetDossier(d, errorText)
    for _, r in pairs(dos) do r:Hide() end
    if not d and not errorText then
        dossier:Hide()
        PlacePrice()
        return
    end
    local rows = 0
    if errorText then
        dos.note:ClearAllPoints()
        dos.note:SetPoint("TOPLEFT", dossier, "TOPLEFT", 0, 0)
        dos.note:Set("|cff8b0000" .. errorText .. "|r", ICON_UNKNOWN)
        rows = 1
    else
        dos.race:Set(string.format("Level %d %s", d.level, RACE_NAME[d.race] or "?"), RaceIcon(d.race, d.gender))
        local cc = ClassCoords(d.class)
        dos.class:Set(CLASS_NAME[d.class] or "?", cc and CLASS_ICONS or ICON_UNKNOWN, cc)
        if d.guild ~= "" then
            dos.guild:Set("|cff1a4a1a<" .. d.guild .. ">|r", ICON_GUILD)
        else
            dos.guild:Set("|cff6a5a4aNo guild|r", ICON_GUILD, nil, true)
        end
        dos.faction:Set(Faction(d.team, true), d.team == 1 and ICON_HORDE or ICON_ALLIANCE)
        local status = OnlineWord(d.online, true)
        if d.seenZone then status = status .. ", " .. d.seenZone end
        dos.status:Set(status, d.online and ICON_ONLINE or ICON_OFFLINE, FULL)
        local record = string.format("%d kills / %d deaths", d.kills, d.deaths)
        if d.streak > 0 then record = record .. string.format(" (%d)", d.streak) end
        dos.record:Set(record, ICON_RECORD)
        rows = 3
        local note
        if d.self then
            note = "|cff8b0000That's you. The Pact admires the ambition, but no.|r"
        elseif d.ownAccount then
            note = "|cff8b0000One of your own characters. The Pact won't pay you for that.|r"
        elseif d.onHead > 0 then
            note = "Already |cff8b0000" .. UI.FormatNumber(d.onHead) .. " gold|r on this head. Yours adds up."
        end
        if note then
            dos.note:ClearAllPoints()
            dos.note:SetPoint("TOPLEFT", dossier, "TOPLEFT", 0, -3 * DOS_ROW)
            dos.note:Set(note, (d.self or d.ownAccount) and ICON_UNKNOWN or "Interface\\Icons\\INV_Misc_Coin_02")
            rows = 4
        end
    end
    dossier:SetHeight(rows * DOS_ROW)
    dossier:Show()
    PlacePrice()
end
nameBox:SetScript("OnTextChanged", function(self)
    SetDossier(nil)
    lookupWait.left = 0.7
    lookupWait:Show()
end)

-- ---------------------------------------------------------
-- Messages from the server
-- ---------------------------------------------------------

local function Num(v) return tonumber(v) or 0 end

local handlers = AIO.AddHandlers("BountyUI", {})

function handlers.Update(player, s)
    if type(s) ~= "table" then
        return
    end
    local rules = type(s.rules) == "table" and s.rules or {}
    state = {
        rules = { minGold = Num(rules.minGold), maxGold = Num(rules.maxGold), feePercent = Num(rules.feePercent),
            hours = Num(rules.hours), maxOpen = Num(rules.maxOpen), autoMin = Num(rules.autoMin) },
        posters = {}, mine = {},
    }
    for _, t in ipairs(type(s.posters) == "table" and s.posters or {}) do
        if type(t) == "table" and type(t.name) == "string" then
            table.insert(state.posters, {
                name = t.name, class = Num(t.class), level = Num(t.level), team = Num(t.team),
                gold = Num(t.gold), marks = Num(t.marks), streak = Num(t.streak), count = Num(t.count),
                online = t.online and true or false, seenZone = type(t.seenZone) == "string" and t.seenZone or nil,
                seenAgo = tonumber(t.seenAgo), expiresIn = tonumber(t.expiresIn), you = t.you and true or false,
                seenX = tonumber(t.seenX), seenY = tonumber(t.seenY),
                sameFaction = t.sameFaction and true or false, collectable = t.collectable and true or false,
                ownAccount = t.ownAccount and true or false, yourWrit = t.yourWrit and true or false,
                yourGold = Num(t.yourGold), yourMarks = Num(t.yourMarks),
                race = Num(t.race), guild = type(t.guild) == "string" and t.guild or "",
                kills = Num(t.kills), deaths = Num(t.deaths), best = Num(t.best),
            })
        end
    end
    state.recent = {}
    for _, r in ipairs(type(s.recent) == "table" and s.recent or {}) do
        if type(r) == "table" and type(r.collector) == "string" and type(r.target) == "string" then
            table.insert(state.recent, { collector = r.collector, target = r.target, gold = Num(r.gold),
                marks = Num(r.marks), ago = Num(r.ago) })
        end
    end
    for _, m in ipairs(type(s.mine) == "table" and s.mine or {}) do
        if type(m) == "table" and type(m.name) == "string" then
            table.insert(state.mine, { name = m.name, gold = Num(m.gold), fee = Num(m.fee),
                expiresIn = Num(m.expiresIn), total = Num(m.total),
                class = Num(m.class), level = Num(m.level), team = Num(m.team), race = Num(m.race), gender = Num(m.gender),
                guild = type(m.guild) == "string" and m.guild or "", online = m.online and true or false,
                kills = Num(m.kills), deaths = Num(m.deaths), pvpStreak = Num(m.pvpStreak), best = Num(m.best),
                seenZone = type(m.seenZone) == "string" and m.seenZone or nil, seenAgo = Num(m.seenAgo) })
        end
    end
    received = GetTime()
    section:SetUnavailable(nil)
    DrawWanted()
    DrawPlace()
    -- Glow while someone you can collect is wanted, or you are.
    local glow = false
    for _, t in ipairs(state.posters) do
        if t.you or t.collectable then glow = true end
    end
    section:SetGlow(glow)
    UI.SetData("bounty", state)
end

function handlers.LookupResult(player, d)
    if type(d) ~= "table" or type(d.query) ~= "string" then
        return
    end
    -- Ignore an answer for a name that is no longer typed.
    if d.query:lower() ~= (nameBox:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower() then
        return
    end
    if not d.found then
        SetDossier(nil, type(d.reason) == "string" and d.reason or "Unknown name.")
        return
    end
    SetDossier({
        level = Num(d.level), race = Num(d.race), class = Num(d.class), gender = Num(d.gender), team = Num(d.team),
        guild = type(d.guild) == "string" and d.guild or "", online = d.online and true or false,
        seenZone = type(d.seenZone) == "string" and d.seenZone or nil, kills = Num(d.kills), deaths = Num(d.deaths),
        streak = Num(d.streak), onHead = Num(d.onHead), self = d.self and true or false,
        ownAccount = d.ownAccount and true or false,
    })
end

function handlers.Refused(player, reason)
    if type(reason) == "string" and reason ~= "" then
        UIErrorsFrame:AddMessage(reason, 1.0, 0.1, 0.1, 1.0)
    end
end

function handlers.Placed()
    SetDossier(nil)
    nameBox:SetText("")
    goldBox:SetText("")
    nameBox:ClearFocus()
    goldBox:ClearFocus()
    PlaySound("igQuestListComplete")         -- named in FrameXML QuestFrame.lua
end

-- =========================================================
-- RAMPAGE (Killstreak UI, AIO addon)
--
-- The Killstreak section of the Book of Grudges
-- (addons/_chaos_ui_main.lua), built from picture cards
-- (ChaosUI.Card) like Call to Arms:
--
--   Rampage               your streak with a progress bar to the
--                         next milestone, what the milestone does,
--                         what your next victim is worth
--   Blessings of Carnage  every bonus as a card (active ones in
--                         colour, the rest greyed; gold value = you
--                         can get it now), and the combined total
--   Blood Money           how the next kill is worked out, and the
--                         victim-level table
--   Your Record           (tab "Hall of Grudges") best streak,
--                         kills, deaths, kills per death
--
-- Every number comes from the server (pvp/pvp_ui.lua), computed
-- with the formulas used for real kills. Hover a card for how it
-- works. The section glows while you have a streak; the header
-- shield shows your kills. The state is also shared
-- (ChaosUI.SetData("killstreak", ...)) for Call to Arms.
-- Nothing is sent to the server.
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
local MAX_BREAKDOWN_LINES = 4      -- base, streak, zone, rested
local MAX_GAP_LINES = 12

-- Banner paintings (TalentTab.dbc names).
local ART = {
    rampage = "WarriorFury",
    milestone = "WarriorArms",
    worth = "RogueAssassination",
    blessings = "PaladinCombat",
    streak = "WarriorFury",
    zone = "DeathKnightBlood",
    rested = "DruidRestoration",
    ended = "HunterMarksmanship",
    money = "RogueAssassination",
    levels = "HunterMarksmanship",
    best = "WarriorFury",
    kills = "DeathKnightBlood",
    deaths = "PriestShadow",
    ratio = "RogueCombat",
}

local state = nil

-- ---------------------------------------------------------
-- Sections in the Book of Grudges
-- ---------------------------------------------------------

local Tooltip      -- defined below (needs the text helpers)

local section = UI.AddSection({
    key = "killstreak",
    title = "Rampage",
    icon = I.RAMPAGE,
    order = 20,
    art = "WarriorArms",
    pages = { "Rampage", "Blessings of Carnage", "Blood Money" },
    pageIcons = { I.MURDER, I.SEAL_MIGHT, I.COIN_GOLD },
    tooltip = function() Tooltip() end,
})

local pages = section.pages

-- Your lifetime record lives on the second tab, like retail's
-- Statistics.
local records = UI.AddSection({
    key = "records",
    title = "Your Record",
    icon = I.BOOK,
    order = 10,
    tab = 2,
    art = "WarriorArms",
})
records:SetUnavailable("Waiting for your record from the server...")

-- ---------------------------------------------------------
-- Rampage
-- ---------------------------------------------------------

local rp = pages[1]
local streakCard = UI.Card(rp, PAD, TOP, W, 200, 100, true)
local milestoneCard = UI.Card(rp, PAD, TOP - 200 - GAP, HALF, 196, 64, false)
local worthCard = UI.Card(rp, PAD + HALF + GAP, TOP - 200 - GAP, HALF, 196, 64, false)

local bar = UI.ProgressBar(streakCard.body, 2, -36, W - 28, 18)
streakCard.descLines = 2          -- the bar starts 36 px into the body

-- ---------------------------------------------------------
-- Blessings of Carnage: total on top, a 2 x 2 grid of bonuses
-- ---------------------------------------------------------

local bl = pages[2]
local TOTAL_H, BONUS_H = 120, 136
local totalCard = UI.Card(bl, PAD, TOP, W, TOTAL_H, 60, true)
local bonusCards = {}
for i = 1, 4 do
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    bonusCards[i] = UI.Card(bl, PAD + col * (HALF + GAP), TOP - TOTAL_H - GAP - row * (BONUS_H + GAP),
        HALF, BONUS_H, 50, false)
end

-- ---------------------------------------------------------
-- Blood Money: two tall cards side by side
-- ---------------------------------------------------------

local bm = pages[3]
local MONEY_H = 410
local moneyCard = UI.Card(bm, PAD, TOP, HALF, MONEY_H, 70, false)
local levelCard = UI.Card(bm, PAD + HALF + GAP, TOP, HALF, MONEY_H, 70, false)

-- A text line with a right-aligned value, inside a card body.
local function ValueLine(parent, yPos, font, middleX)
    local line = {}
    line.left = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    line.left:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, yPos)
    line.left:SetJustifyH("LEFT")
    line.right = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    line.right:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, yPos)
    line.right:SetJustifyH("RIGHT")
    if middleX then
        line.middle = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        line.middle:SetPoint("TOPLEFT", parent, "TOPLEFT", middleX, yPos)
        line.middle:SetJustifyH("LEFT")
    end
    return line
end

local mb = moneyCard.body
local breakdownLines = {}
local y = -2
for i = 1, MAX_BREAKDOWN_LINES do
    breakdownLines[i] = ValueLine(mb, y)
    y = y - 18
end
local totalRule = mb:CreateTexture(nil, "ARTWORK")
totalRule:SetTexture(1, 0.82, 0, 0.35)
totalRule:SetHeight(1)
totalRule:SetPoint("TOPLEFT", mb, "TOPLEFT", 0, y - 2)
totalRule:SetPoint("TOPRIGHT", mb, "TOPRIGHT", 0, y - 2)
local totalLine = ValueLine(mb, y - 8, "GameFontNormal")
local moneyNote = mb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
moneyNote:SetPoint("TOPLEFT", mb, "TOPLEFT", 0, y - 36)
moneyNote:SetPoint("RIGHT", mb, "RIGHT", 0, 0)
moneyNote:SetJustifyH("LEFT")
moneyNote:SetJustifyV("TOP")
moneyNote:SetTextColor(0.8, 0.8, 0.8)

local lb = levelCard.body
local GAP_MIDDLE = 118
local gapHeader = ValueLine(lb, -2, nil, GAP_MIDDLE)
gapHeader.left:SetText("|cffffd100Victim|r")
gapHeader.middle:SetText("|cffffd100Counts for|r")
gapHeader.right:SetText("|cffffd100XP/honor|r")
local gapLines = {}
y = -18
for i = 1, MAX_GAP_LINES do
    gapLines[i] = ValueLine(lb, y, nil, GAP_MIDDLE)
    y = y - 14
end
local gapNote = lb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
gapNote:SetPoint("TOPLEFT", lb, "TOPLEFT", 0, y - 8)
gapNote:SetPoint("RIGHT", lb, "RIGHT", 0, 0)
gapNote:SetJustifyH("LEFT")
gapNote:SetTextColor(0.8, 0.8, 0.8)

-- ---------------------------------------------------------
-- Your Record: 2 x 2
-- ---------------------------------------------------------

local rc = records.pages[1]
local RECORD_H = 200
local recordCards = {}
for i = 1, 4 do
    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
    recordCards[i] = UI.Card(rc, PAD + col * (HALF + GAP), TOP - row * (RECORD_H + GAP), HALF, RECORD_H, 90, true)
end

-- ---------------------------------------------------------
-- Text helpers
-- ---------------------------------------------------------

local function NextKillValue()
    if state.atCap then
        return UI.FormatNumber(state.nextHonor) .. " honor"
    end
    return UI.FormatNumber(state.nextXp + state.nextRested) .. " XP"
end

local function NextKillDescription()
    if state.atCap then
        return "At the level cap kills give honor instead of experience."
    end
    local text = "That is " .. state.levelPercent .. "% of a level"
    if state.nextRested > 0 then
        text = text .. ", including " .. UI.FormatNumber(state.nextRested) .. " rested XP"
    end
    return text .. "."
end

local function RulesLine()
    local parts = {}
    if state.noStreakGap then
        table.insert(parts, "Victims " .. state.noStreakGap .. "+ levels below you don't raise your streak.")
    end
    if state.noKillGap then
        table.insert(parts, state.noKillGap .. "+ levels below don't count at all.")
    end
    return table.concat(parts, " ")
end

local function Find(key)
    for _, b in ipairs(state.bonuses) do
        if b.key == key then
            return b
        end
    end
end

-- ---------------------------------------------------------
-- Minimap / bar tooltip
-- ---------------------------------------------------------

local Redraw

function Tooltip()
    GameTooltip:AddLine("Rampage", UI.PURPLE[1], UI.PURPLE[2], UI.PURPLE[3])
    if not state then
        GameTooltip:AddLine("No data yet.", 0.7, 0.7, 0.7)
    else
        GameTooltip:AddDoubleLine("Streak", state.streak .. "  (best " .. state.best .. ")", 1, 0.82, 0, 1, 1, 1)
        if state.nextMilestone then
            GameTooltip:AddDoubleLine("Next milestone", state.nextMilestone .. " kills", 1, 0.82, 0, 1, 1, 1)
        end
        for _, b in ipairs(state.bonuses) do
            if b.active then
                GameTooltip:AddDoubleLine(b.label, b.value, 1, 0.82, 0, 0.2, 1, 0.2)
            end
        end
        GameTooltip:AddDoubleLine("Next equal-level kill", NextKillValue(), 1, 0.82, 0, 1, 1, 1)
    end
end

-- ---------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------

local function DrawRampage()
    local has = state.streak > 0
    streakCard:Set({
        painting = ART.rampage,
        icon = I.RAMPAGE,
        kicker = "RAMPAGE",
        chip = "Best " .. state.best,
        title = has and ("Current streak: " .. state.streak .. " kills") or "No streak",
        desc = has and "Every kill in a row adds to what the next one is worth. Any death ends it."
            or "Kill a player to start one. Every kill in a row adds to what the next one is worth.",
        dim = not has,
        tooltip = "Milestones are announced by your faction's herald; bigger ones to the whole server.",
    })
    if state.nextMilestone then
        bar:SetMinMaxValues(state.prevMilestone, state.nextMilestone)
        bar:SetValue(state.streak)
        bar.text:SetText(state.streak .. " / " .. state.nextMilestone .. " kills")
    else
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(1)
        bar.text:SetText(state.streak .. " kills: every milestone reached")
    end

    if state.nextMilestone then
        local left = state.nextMilestone - state.streak
        milestoneCard:Set({
            painting = ART.milestone,
            icon = I.PVP_BANNER,
            kicker = "NEXT MILESTONE",
            chip = left .. " to go",
            title = state.nextMilestone .. " kills",
            desc = "Reward: " .. (state.milestoneText or "-") .. ".",
            tooltip = "Any death ends your streak.",
        })
    else
        milestoneCard:Set({
            painting = ART.milestone,
            icon = I.PVP_BANNER,
            kicker = "NEXT MILESTONE",
            title = "Every milestone reached",
            desc = "Nobody has stopped you yet.",
        })
    end

    worthCard:Set({
        painting = ART.worth,
        icon = I.COIN_GOLD,
        kicker = "BLOOD MONEY",
        chip = NextKillValue(),
        chipColor = { 0.2, 1, 0.2 },
        title = "Your next victim is worth",
        desc = NextKillDescription() .. " " .. RulesLine(),
        buttons = { { "Blood Money", function() UI.ShowSection("killstreak", 3) end } },
        tooltip = "What one kill on a player of your level would give right now, with all current bonuses. "
            .. "Higher-level victims give more, lower-level ones less.",
    })
end

local BONUS_ICON = { streak = I.MURDER, rested = I.SLEEP, ended = I.MARKED }

local function BonusIcon(b)
    if b.key == "zone" then
        local bz = UI.data.bloodzone
        return (bz and bz.icon) or I.BLOODPRESENCE
    end
    return BONUS_ICON[b.key] or I.SEAL_MIGHT
end

local function BonusArt(b)
    if b.key == "zone" then
        local bz = UI.data.bloodzone
        if bz and bz.mapArt then
            return nil, bz.mapArt
        end
    end
    return ART[b.key] or ART.blessings, nil
end

local function DrawBlessings()
    local active = 0
    for _, b in ipairs(state.bonuses) do
        if b.active then active = active + 1 end
    end
    totalCard:Set({
        painting = ART.blessings,
        icon = I.SEAL_MIGHT,
        kicker = "BLESSINGS OF CARNAGE",
        chip = "x" .. state.totalFactor,
        chipColor = { 0.2, 1, 0.2 },
        title = "Your next kill: " .. NextKillValue(),
        desc = active > 0 and (active .. " blessing" .. (active > 1 and "s" or "") .. " active. They multiply together.")
            or "No blessings active: your next kill gives the base amount.",
        dim = active == 0,
    })

    for i, card in ipairs(bonusCards) do
        local b = state.bonuses[i]
        if b then
            local painting, mapArt = BonusArt(b)
            local available = b.available or b.mapZone
            local kicker = b.active and "ACTIVE" or (available and "YOU CAN GET IT NOW" or "NOT ACTIVE")
            local buttons = nil
            if b.mapZone then
                buttons = { { "Show on map", function() UI.ShowZoneOnMap(b.mapZone) end } }
            end
            card:Set({
                painting = painting,
                mapArt = mapArt,
                icon = BonusIcon(b),
                kicker = kicker,
                chip = b.value,
                chipColor = b.active and { 0.2, 1, 0.2 } or (available and { 1, 0.82, 0 } or { 0.6, 0.6, 0.6 }),
                title = b.label,
                desc = b.note,
                dim = not b.active and not available,
                buttons = buttons,
                tooltip = b.tooltip,
            })
        else
            card:Hide()
        end
    end
end

local function DrawBloodMoney()
    moneyCard:Set({
        painting = ART.money,
        icon = I.COIN_GOLD,
        kicker = "BLOOD MONEY",
        title = "Your next equal-level kill",
        tooltip = "Worked out with the same formula the server uses for real kills.",
    })
    local count = 0
    for i, line in ipairs(state.breakdown) do
        local l = breakdownLines[i]
        if l then
            l.left:SetText(line.label)
            l.right:SetText(line.value)
            if line.kind == "base" then
                l.right:SetTextColor(1, 1, 1)
            elseif line.value == "x1" or line.value == "+0 XP" or line.value == "+0 honor" then
                l.right:SetTextColor(0.55, 0.55, 0.55)
            else
                l.right:SetTextColor(0.2, 1, 0.2)
            end
            l.left:Show(); l.right:Show()
            count = i
        end
    end
    for i = count + 1, MAX_BREAKDOWN_LINES do
        breakdownLines[i].left:Hide(); breakdownLines[i].right:Hide()
    end
    totalLine.left:SetText("Total")
    totalLine.right:SetText("|cff33ff33" .. NextKillValue() .. "|r")
    local ended = Find("ended")
    moneyNote:SetText("Ending someone's streak adds more on top"
        .. (ended and (": " .. ended.value .. " right now.") or ".")
        .. " Victims above your level are worth more, below it less (right).")

    levelCard:Set({
        painting = ART.levels,
        icon = I.SNIPER,
        kicker = "VICTIM'S LEVEL",
        title = "Who is worth killing",
        tooltip = "Level difference between you and your victim.",
    })
    count = 0
    for i, g in ipairs(state.gaps) do
        local l = gapLines[i]
        if l then
            local pct = tonumber(g.percent) or 0
            l.left:SetText(g.text)
            if not g.countsKill then
                l.right:SetText("|cff8080800%|r")
                l.middle:SetText("|cff808080nothing|r")
            else
                local color = pct > 100 and "|cff33ff33" or (pct < 100 and "|cffff9933" or "|cffffffff")
                l.right:SetText(color .. pct .. "%|r")
                l.middle:SetText(g.countsStreak and "kill + streak" or "kill only")
            end
            l.left:Show(); l.right:Show(); l.middle:Show()
            count = i
        end
    end
    for i = count + 1, MAX_GAP_LINES do
        gapLines[i].left:Hide(); gapLines[i].right:Hide(); gapLines[i].middle:Hide()
    end
    gapNote:SetText("\"Kill only\": it counts, but your streak doesn't grow.")
end

local function DrawRecord()
    local defs = {
        { ART.best, "BEST STREAK", tostring(state.best), "Your longest run",
          "Your longest run of kills without dying." },
        { ART.kills, "KILLS", UI.FormatNumber(state.kills), "Counted kills",
          "Open-world player kills that counted (no farming, no big level gaps)." },
        { ART.deaths, "DEATHS", UI.FormatNumber(state.deaths), "Deaths to players",
          "Deaths to counted player kills." },
        { ART.ratio, "KILLS PER DEATH", state.kd, "Kills divided by deaths",
          "Above 1: you take more than you give." },
    }
    local icons = { I.RAMPAGE, I.SKULL, I.FEIGN, I.CRIT }
    for i, d in ipairs(defs) do
        recordCards[i]:Set({
            painting = d[1],
            icon = icons[i],
            kicker = d[2],
            chip = d[3],
            chipColor = { 1, 0.82, 0 },
            title = d[4],
            desc = d[5],
        })
    end
end

function Redraw()

    section:SetGlow(state and state.streak > 0)

    if not state then
        section:SetUnavailable("Waiting for your stats from the server...")
        return
    end
    section:SetUnavailable(nil)
    records:SetUnavailable(nil)

    DrawRampage()
    DrawBlessings()
    DrawBloodMoney()
    DrawRecord()
end

-- ---------------------------------------------------------
-- Messages from the server
-- ---------------------------------------------------------

local handlers = AIO.AddHandlers("KillstreakUI", {})

local function Num(v)
    return tonumber(v) or 0
end

function handlers.Update(player, newState)

    if type(newState) ~= "table" then
        return
    end

    newState.streak = Num(newState.streak)
    newState.best = Num(newState.best)
    newState.kills = Num(newState.kills)
    newState.deaths = Num(newState.deaths)
    newState.prevMilestone = Num(newState.prevMilestone)
    newState.nextMilestone = tonumber(newState.nextMilestone)
    newState.nextXp = Num(newState.nextXp)
    newState.nextRested = Num(newState.nextRested)
    newState.nextHonor = Num(newState.nextHonor)
    newState.noStreakGap = tonumber(newState.noStreakGap)
    newState.noKillGap = tonumber(newState.noKillGap)
    newState.kd = tostring(newState.kd or "0.00")
    newState.levelPercent = tostring(newState.levelPercent or "0")
    newState.totalFactor = tostring(newState.totalFactor or "1.00")
    if type(newState.breakdown) ~= "table" then
        newState.breakdown = {}
    end
    if type(newState.gaps) ~= "table" then
        newState.gaps = {}
    end
    if type(newState.bonuses) ~= "table" then
        newState.bonuses = {}
    end

    state = newState
    Redraw()
    UI.SetHeaderPoints(UI.FormatNumber(state.kills),
        "Your counted player kills on this realm. Best streak: " .. state.best .. ".")
    UI.SetData("killstreak", state)
end

-- The zone bonus card uses the Blood Zone's map: redraw when the
-- Blood Zone state arrives.
UI.OnData(function(key)
    if key == "bloodzone" and state then
        DrawBlessings()
    end
end)

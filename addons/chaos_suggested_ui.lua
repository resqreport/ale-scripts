-- =========================================================
-- SUGGESTED (AIO addon, client side)
--
-- The first page of the Chaos window, in the spirit of the
-- retail Adventure Guide's "Suggested Content": a few big
-- picture cards, each one a thing worth doing right now, with
-- buttons that take you there.
--
--   +----------------------------------------------+
--   | [zone map banner]          BLOOD ZONE 1:11:20 |
--   | Hold your place: 2nd                         |
--   | text ...               [Show on map][Standings]
--   +----------------------+-----------------------+
--   | [banner] Hunt: X     | [banner] Your streak  |
--   | text ...  [buttons]  | text ...  [buttons]   |
--   +----------------------+-----------------------+
--
-- Cards come from the state the other sections already get
-- from the server (ChaosUI.OnData): Blood Zone, Hunt (the
-- biggest streak online you could end), your streak, rested
-- XP. Every number is the server's; this file only picks and
-- orders the cards (highest priority = the big card).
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
local BIG_H, BIG_BANNER = 188, 100
local SMALL_GAP = 10
local SMALL_W = (W - SMALL_GAP) / 2
local SMALL_H, SMALL_BANNER = 168, 64

-- Banner paintings (TalentTab.dbc names, verified 2026-11-30).
local ART = {
    bloodzone = "DeathKnightBlood",      -- fallback when a zone has no map art
    hunt = "HunterMarksmanship",
    streak = "WarriorFury",
    rested = "DruidRestoration",
    idle = "RogueSubtlety",
}

local cards = {}          -- the latest list, sorted
local featured = nil      -- the Blood Zone card's live timer

-- ---------------------------------------------------------
-- Section
-- ---------------------------------------------------------

local Rebuild

local section = UI.AddSection({
    key = "suggested",
    title = "Call to Arms",
    icon = I.BATTLESHOUT,
    order = 0,
    tooltip = function()
        GameTooltip:AddLine("Call to Arms", UI.PURPLE[1], UI.PURPLE[2], UI.PURPLE[3])
        if #cards == 0 then
            GameTooltip:AddLine("Nothing yet.", 0.7, 0.7, 0.7)
        end
        for i = 1, math.min(3, #cards) do
            GameTooltip:AddLine(cards[i].title, 1, 1, 1)
        end
    end,
    onShow = function() Rebuild() end,
})

local page = section.pages[1]

local big = UI.Card(page, PAD, -34, W, BIG_H, BIG_BANNER, true)
local smallY = -34 - BIG_H - SMALL_GAP
local small = {
    UI.Card(page, PAD, smallY, SMALL_W, SMALL_H, SMALL_BANNER, false),
    UI.Card(page, PAD + SMALL_W + SMALL_GAP, smallY, SMALL_W, SMALL_H, SMALL_BANNER, false),
}

-- ---------------------------------------------------------
-- The bounty board bar: an achievement-style row under the cards,
-- a shortcut to Most Wanted (what's on the board, the biggest head,
-- what you'd get). Click = open Most Wanted.
-- ---------------------------------------------------------

local BAR_H = 58                         -- the map controls (48) + 5 px above and below
local boardBar = CreateFrame("Button", nil, page)
boardBar:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, smallY - SMALL_H - SMALL_GAP)
boardBar:SetWidth(W)
boardBar:SetHeight(BAR_H)
boardBar:SetBackdrop({
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
})
boardBar:SetBackdropBorderColor(1, 0.82, 0, 0.7)
do
    -- The achievement row's own background, cropped like Blizzard
    -- (AchievementButton: bottom of the 256 px texture).
    local bg = boardBar:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\AchievementFrame\\UI-Achievement-Parchment-Horizontal")
    bg:SetPoint("TOPLEFT", boardBar, "TOPLEFT", 4, -4)
    bg:SetPoint("BOTTOMRIGHT", boardBar, "BOTTOMRIGHT", -4, 4)
    bg:SetTexCoord(0, 1, 1 - (BAR_H - 8) / 256, 1)
    bg:SetVertexColor(0.55, 0.45, 0.4)
    local hl = boardBar:CreateTexture(nil, "HIGHLIGHT")
    hl:SetTexture("Interface\\AchievementFrame\\UI-Achievement-Parchment-Highlight")
    hl:SetBlendMode("ADD")
    hl:SetAllPoints(bg)
    hl:SetVertexColor(1, 0.82, 0.4, 0.6)
end
boardBar.icon = UI.Icon(boardBar, 40, "Interface\\Icons\\Ability_Hunter_MarkedForDeath")
boardBar.icon:SetPoint("LEFT", boardBar, "LEFT", 10, 0)
-- Two single lines of text (fixed width and height: a longer line is
-- cut with "..." instead of wrapping out of the bar); the details are
-- in the tooltip. Right side: one button and the arrow.
local BAR_TEXT_W = W - (10 + 40 + 10) - (8 + 28 + 6 + UI.MAP_CONTROLS_W + 6)
boardBar.title = boardBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
boardBar.title:SetPoint("TOPLEFT", boardBar.icon, "TOPRIGHT", 10, -4)
boardBar.title:SetWidth(BAR_TEXT_W)
boardBar.title:SetHeight(14)
boardBar.title:SetJustifyH("LEFT")
boardBar.sub = boardBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
boardBar.sub:SetPoint("TOPLEFT", boardBar.title, "BOTTOMLEFT", 0, -4)
boardBar.sub:SetWidth(BAR_TEXT_W)
boardBar.sub:SetHeight(14)
boardBar.sub:SetJustifyH("LEFT")
boardBar.arrow = boardBar:CreateTexture(nil, "OVERLAY")
boardBar.arrow:SetTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
boardBar.arrow:SetWidth(28)
boardBar.arrow:SetHeight(28)
boardBar.arrow:SetPoint("RIGHT", boardBar, "RIGHT", -8, 0)
-- The same map controls as the Wanted page: "Show on map" checkbox and
-- "Open map" under it (user, 2026-12-01).
boardBar.map = UI.MapControls(boardBar, "ChaosCallToArmsMapCheck")
boardBar.map:SetPoint("BOTTOMRIGHT", boardBar.arrow, "BOTTOMLEFT", -6, -10)   -- centred: 5 px above and below
boardBar.map:Hide()
boardBar:SetScript("OnClick", function()
    PlaySound("igMainMenuOptionCheckBoxOn")
    UI.ShowSection("bounty", 1)
end)
boardBar:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Most Wanted", 1, 0.82, 0)
    local posters = UI.data.bounty and UI.data.bounty.posters or {}
    for _, t in ipairs(posters) do
        local right = UI.Gold(t.gold) .. (t.marks > 0 and (" + " .. t.marks .. " Marks") or "")
        local left = t.name
        if t.you then
            left = "|cffff4040" .. t.name .. " (you)|r"
        elseif t.collectable then
            left = t.name .. "  |cff40ff40you'd get " .. UI.Gold(t.yourGold)
                .. (t.yourMarks > 0 and (" + " .. t.yourMarks .. " Marks") or "") .. "|r"
        end
        GameTooltip:AddDoubleLine(left, right, 1, 1, 1, 1, 0.82, 0)
    end
    if #posters == 0 then
        GameTooltip:AddLine("Nobody is wanted right now.", 0.7, 0.7, 0.7)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: open Most Wanted", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end)
boardBar:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function DrawBoardBar()
    local bounty = UI.data.bounty
    local posters = bounty and bounty.posters or {}
    boardBar.map:Hide()
    if #posters == 0 then
        boardBar.title:SetText("Most Wanted: no heads on the board. Yet.")
        boardBar.sub:SetText("A 5-kill streak puts a price on a head. Or sign a writ.")
        return
    end
    boardBar.title:SetText(string.format("Most Wanted: %d %s on the board", #posters, #posters == 1 and "head" or "heads"))
    -- One line: your own price first, else what you'd get, else the biggest.
    local mine, best = nil, nil
    for _, t in ipairs(posters) do
        if t.you then mine = t end
        if t.collectable and (not best or t.yourGold > best.yourGold) then best = t end
    end
    if mine then
        boardBar.sub:SetText("|cffff4040Price on YOUR head: " .. UI.Gold(mine.gold)
            .. (mine.marks > 0 and (" + " .. mine.marks .. " Marks") or "") .. "|r")
    elseif best then
        boardBar.sub:SetText("You'd get " .. UI.Gold(best.yourGold)
            .. (best.yourMarks > 0 and (" + " .. best.yourMarks .. " Marks") or "") .. " for " .. best.name)
    else
        boardBar.sub:SetText("Biggest: " .. posters[1].name .. ", " .. UI.Gold(posters[1].gold))
    end
    -- The same switch as the Wanted page: every wanted head on the map.
    if UI.SetWantedOnMap then
        boardBar.map:Show()
        boardBar.map:Refresh()
    end
end
if UI.OnWantedOnMap then
    table.insert(UI.OnWantedOnMap, function() DrawBoardBar() end)   -- switch flipped on the Wanted page or map
end

-- ---------------------------------------------------------
-- Building the cards from the latest server state
-- ---------------------------------------------------------

local function Ordinal(n)
    local suffix = (n % 10 == 1 and n % 100 ~= 11) and "st" or (n % 10 == 2 and n % 100 ~= 12) and "nd"
        or (n % 10 == 3 and n % 100 ~= 13) and "rd" or "th"
    return n .. suffix
end

local function RewardText(r)
    if not r then
        return nil
    end
    local parts = {}
    if (tonumber(r.gold) or 0) > 0 then table.insert(parts, UI.FormatNumber(r.gold) .. " gold") end
    if (tonumber(r.honor) or 0) > 0 then table.insert(parts, UI.FormatNumber(r.honor) .. " honor") end
    if type(r.items) == "table" and #r.items > 0 then table.insert(parts, "items") end
    return #parts > 0 and table.concat(parts, " + ") or nil
end

local function RewardByPlace(bz, place)
    for _, r in ipairs(bz.rewards or {}) do
        if tonumber(r.place) == place then
            return r
        end
    end
end

local function TimeLeft(bz)
    return math.max(0, (bz.endTime or 0) - GetTime())
end

local function LongTime(seconds)
    local m = math.ceil(seconds / 60)
    if m >= 60 then
        return string.format("%dh %02dm", math.floor(m / 60), m % 60)
    end
    return m .. " min"
end

local function KillValue(ks)
    if ks.atCap then
        return UI.FormatNumber(ks.nextHonor) .. " honor"
    end
    return UI.FormatNumber((ks.nextXp or 0) + (ks.nextRested or 0)) .. " XP"
end

local function Find(list, key)
    for _, b in ipairs(list or {}) do
        if b.key == key then
            return b
        end
    end
end

local function BloodZoneCard(bz)
    if not bz or not bz.zone then
        return nil
    end
    local left = TimeLeft(bz)
    local ending = left < 15 * 60
    local first = RewardText(RewardByPlace(bz, 1))
    local c = {
        kicker = "THE KILLING FIELD",
        mapArt = bz.mapArt,
        painting = ART.bloodzone,
        icon = bz.icon or I.BLOODPRESENCE,
        live = true,                                  -- chip = live timer
        chip = UI.FormatTime(left),
        buttons = {},
    }

    if bz.myPlace and bz.myPlace <= 3 then
        c.title = "Hold your place: " .. Ordinal(bz.myPlace) .. " in " .. bz.zone
        local leader = bz.standings and bz.standings[1]
        c.desc = string.format("You have %d kills here%s. If it ended now you would get %s.",
            bz.kills, (leader and not leader.you) and (", 1st has " .. leader.kills) or "",
            RewardText(RewardByPlace(bz, bz.myPlace)) or "a reward")
        if not bz.inZone then
            c.desc = c.desc .. " You are not there: others can overtake you."
        end
        c.priority = ending and 100 or 90
        c.urgent = ending
    elseif bz.inZone then
        c.title = "You are in the Blood Zone"
        c.desc = string.format("%s here for %s more. %s%s",
            bz.bonusText and (bz.bonusText:gsub("^%l", string.upper)) or "Bonus XP and honor", LongTime(left),
            bz.kills > 0 and ("You have " .. bz.kills .. " kills. ") or "One kill puts you in the standings. ",
            first and ("1st place wins " .. first .. ".") or "")
        c.priority = 85
    else
        c.title = "Blood Zone: " .. bz.zone
        c.desc = string.format("%s for the next %s. %s",
            bz.bonusText and (bz.bonusText:gsub("^%l", string.upper)) or "Bonus XP and honor", LongTime(left),
            first and ("The top 3 get rewards; 1st place wins " .. first .. ".") or "")
        if bz.myPlace then
            c.desc = c.desc .. " You are " .. Ordinal(bz.myPlace) .. " with " .. bz.kills .. " kills."
        end
        c.priority = 70
    end

    if not bz.inZone then
        table.insert(c.buttons, { "Show on map", function() UI.ShowZoneOnMap(bz.zone) end })
        table.insert(c.buttons, { UI.PortalButtonText and UI.PortalButtonText() or "Open a portal",
            function() if UI.RequestPortal then UI.RequestPortal() end end })
    else
        table.insert(c.buttons, { "Body Count", function() UI.ShowSection("bloodzone", 2) end })
    end
    return c
end

local function HuntCard(ks)
    local ended = ks and Find(ks.bonuses, "ended")
    local t = ended and ended.target
    if type(t) ~= "table" or not t.name then
        return nil
    end
    local c = {
        kicker = "HUNT",
        painting = ART.hunt,
        icon = I.MARKED,
        chip = "+" .. (tonumber(t.bonus) or 0) .. "%",
        title = "Hunt: " .. t.name,
        desc = string.format("%s has a %d-kill streak%s. Ending it gives you +%d%% %s on that kill.",
            t.name, tonumber(t.streak) or 0, t.zone and (" in " .. t.zone) or "",
            tonumber(t.bonus) or 0, ks.atCap and "honor" or "XP"),
        priority = 60 + math.min(25, tonumber(t.streak) or 0),
        buttons = {},
    }
    if t.zone then
        table.insert(c.buttons, { "Show on map", function()
            UI.ShowZoneOnMap(t.zone)
        end })
    end
    table.insert(c.buttons, { "Blessings", function() UI.ShowSection("killstreak", 2) end })
    return c
end

local function StreakCard(ks)
    if not ks then
        return nil
    end
    local streakBonus = Find(ks.bonuses, "streak")
    local c = {
        kicker = "RAMPAGE",
        painting = ART.streak,
        icon = I.RAMPAGE,
        buttons = { { "Rampage", function() UI.ShowSection("killstreak", 1) end } },
    }
    if ks.streak > 0 then
        c.title = "Your streak: " .. ks.streak
        c.chip = streakBonus and streakBonus.value or nil
        local nextText = ""
        if ks.nextMilestone then
            nextText = string.format("%d more to the next milestone (%s). ", ks.nextMilestone - ks.streak,
                ks.milestoneText or "announcement")
        end
        c.desc = nextText .. "Your next kill gives " .. KillValue(ks) .. " (x" .. ks.totalFactor .. "). Dying ends it."
        c.priority = 55
    else
        c.title = "Start a streak"
        c.desc = "Every kill in a row adds to the XP or honor of the next one. Your next equal-level kill gives "
            .. KillValue(ks) .. "."
        c.priority = 25
    end
    return c
end

local function RestedCard(ks)
    if not ks or ks.atCap or (ks.nextRested or 0) <= 0 then
        return nil
    end
    return {
        kicker = "RESTED",
        painting = ART.rested,
        icon = I.SLEEP,
        chip = "+" .. UI.FormatNumber(ks.nextRested) .. " XP",
        title = "Rested XP ready",
        desc = "Your rest doubles the XP of your next kill: " .. UI.FormatNumber(ks.nextRested)
            .. " extra XP. It lasts until the rested pool is used up.",
        priority = 30,
        buttons = { { "Blood Money", function() UI.ShowSection("killstreak", 3) end } },
    }
end

local function PactCard(pact)
    if not pact or not pact.active then
        return nil
    end
    local claimable = UI.PactClaimableCount and UI.PactClaimableCount() or 0
    if claimable > 0 then
        return {
            kicker = "BLOOD PACT",
            painting = "WarlockCurses",
            icon = "Interface\\Icons\\Spell_Shadow_DeathPact",
            chip = claimable .. (claimable > 1 and " rewards" or " reward"),
            chipColor = { 0.2, 1, 0.2 },
            title = claimable > 1 and (claimable .. " Blood Pact rewards are waiting")
                or ("Tier " .. pact.tier .. " is ready to claim"),
            desc = "Claim them in the Book of Grudges: gold and items come by mail, honor at once.",
            priority = 80,
            buttons = {
                { "Blood Pact", function() UI.ShowSection("pact", 1) end },
                { "Claim all", function() if UI.PactClaimAll then UI.PactClaimAll() end end },
            },
        }
    end
    if not pact.running or pact.tier >= pact.tierCount then
        return nil
    end
    local into = pact.marks - pact.tier * pact.marksPerTier
    return {
        kicker = "BLOOD PACT",
        painting = "WarlockCurses",
        icon = "Interface\\Icons\\Spell_Shadow_DeathPact",
        chip = "Tier " .. pact.tier,
        title = UI.FormatNumber(pact.marksPerTier - into) .. " Marks to tier " .. (pact.tier + 1),
        desc = "Contracts, player kills and Killing Field places fill the Pact.",
        priority = 20,
        buttons = { { "Blood Pact", function() UI.ShowSection("pact", 1) end } },
    }
end

local function ContractsCard(contracts)
    if not contracts or not contracts.contracts then
        return nil
    end
    local open, lines, full, marks = 0, {}, {}, 0
    for _, c in ipairs(contracts.contracts) do
        if not c.done then
            open = open + 1
            marks = marks + (c.marks or 0)
            local progress = "|cffffd100" .. c.progress .. "/" .. c.target .. "|r"
            table.insert(lines, "- " .. c.text .. "  " .. progress)
            table.insert(full, c.text .. "  " .. progress .. "  |cff40ff40+" .. (c.marks or 0) .. " Marks|r")
        end
    end
    if open == 0 then
        return nil
    end
    return {
        kicker = "CONTRACTS",
        painting = "HunterSurvival",
        icon = "Interface\\Icons\\INV_Scroll_05",
        chip = "+" .. marks .. " Marks",
        chipColor = { 0.2, 1, 0.2 },
        title = open .. (open > 1 and " contracts" or " contract") .. " left today",
        desc = table.concat(lines, "\n"),
        tooltip = table.concat(full, "\n"),
        priority = contracts.running and 45 or 5,
        buttons = { { "Contracts", function() UI.ShowSection("contracts", 1) end } },
    }
end

-- The War Table (addons/warband_ui.lua, data "warband" = the server's
-- summary): missions back = a strong card; out = a quiet one; nothing
-- out = a nudge. Not open yet = no card. No button: the window opens
-- only at a War Table in the world (user, 2026-12-03).
local function WarbandCard(wb)
    if not wb or not wb.enabled or not ChaosWarband then
        return nil
    end
    local open = {}
    local ready, out = tonumber(wb.ready) or 0, tonumber(wb.out) or 0
    if ready > 0 then
        return {
            kicker = "THE WAR TABLE", painting = "RogueCombat", icon = "Interface\\Icons\\INV_Misc_Map_01",
            chip = ready .. " back", chipColor = { 0.2, 1, 0.2 },
            title = ready == 1 and "Your cutthroats are back" or (ready .. " missions are back"),
            desc = "Collect their haul at a War Table before they drink it.",
            priority = 75, buttons = open,
        }
    end
    if out > 0 then
        return {
            kicker = "THE WAR TABLE", painting = "RogueCombat", icon = "Interface\\Icons\\INV_Misc_Map_01",
            chip = out .. " out",
            title = out .. (out == 1 and " mission" or " missions") .. " under way",
            desc = "Your cutthroats are working. Probably.",
            priority = 12, buttons = open,
        }
    end
    return {
        kicker = "THE WAR TABLE", painting = "RogueCombat", icon = "Interface\\Icons\\INV_Misc_Map_01",
        title = "Your cutthroats are idle",
        desc = "Idle cutthroats steal from you. Find a War Table and send them to steal from someone else.",
        priority = 8, buttons = open,
    }
end

-- Bounties: the biggest one you can collect, or the one on you.
-- (Bounties have no card: the Most Wanted bar under the cards is
-- their one place on this page.)

local function IdleCard()
    return {
        kicker = "CHAOS",
        painting = ART.idle,
        icon = I.AMBUSH,
        title = "Waiting for news",
        desc = "Nothing to report yet. Go outside and make some trouble.",
        priority = 0,
        buttons = {},
    }
end

local DrawBoardBarRef = DrawBoardBar

function Rebuild()
    DrawBoardBarRef()
    local bz, ks = UI.data.bloodzone, UI.data.killstreak
    cards = {}
    -- Each builder may return nil (ipairs would stop there).
    local builders = { BloodZoneCard, HuntCard, StreakCard, RestedCard, PactCard, ContractsCard, WarbandCard }
    local inputs = { bz, ks, ks, ks, UI.data.pact, UI.data.contracts, UI.data.warband }
    for i, build in ipairs(builders) do
        local c = build(inputs[i])
        if c then
            c.rank = i
            table.insert(cards, c)
        end
    end
    if #cards == 0 then
        table.insert(cards, IdleCard())
    end
    -- Stable order: equal priorities keep the builders' order (Lua's
    -- sort is not stable, so ties could swap places on every refresh).
    table.sort(cards, function(a, b)
        if a.priority ~= b.priority then return a.priority > b.priority end
        return (a.rank or 99) < (b.rank or 99)
    end)

    featured = nil
    big:Set(cards[1])
    if cards[1].live then featured = big end
    for i = 1, 2 do
        local c = cards[i + 1]
        if c then
            small[i]:Set(c)
            if c.live then featured = small[i] end
        else
            small[i]:Hide()
        end
    end

    local urgent = false
    for _, c in ipairs(cards) do
        urgent = urgent or c.urgent or false
    end
    section:SetGlow(urgent)
end

-- The Blood Zone timer on its card, once a second (only while
-- the page is visible).
local elapsed = 0
page:SetScript("OnUpdate", function(self, delta)
    elapsed = elapsed + delta
    if elapsed < 1 then
        return
    end
    elapsed = 0
    local bz = UI.data.bloodzone
    if featured and bz and bz.zone then
        featured.chip:SetText(UI.FormatTime(TimeLeft(bz)))
    end
end)

UI.OnData(function()
    Rebuild()
    local bz = UI.data.bloodzone
    if featured and bz and bz.zone then
        featured.chip:SetText(UI.FormatTime(TimeLeft(bz)))
    end
end)

Rebuild()

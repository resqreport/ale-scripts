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
        table.insert(c.buttons, { "Show on map", function() UI.ShowZoneOnMap(t.zone) end })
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
    local open, lines, marks = 0, {}, 0
    for _, c in ipairs(contracts.contracts) do
        if not c.done then
            open = open + 1
            marks = marks + (c.marks or 0)
            table.insert(lines, c.text .. " (" .. c.progress .. "/" .. c.target .. ")")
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
        priority = contracts.running and 45 or 5,
        buttons = { { "Contracts", function() UI.ShowSection("contracts", 1) end } },
    }
end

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

function Rebuild()
    local bz, ks = UI.data.bloodzone, UI.data.killstreak
    cards = {}
    -- Each builder may return nil (ipairs would stop there).
    local builders = { BloodZoneCard, HuntCard, StreakCard, RestedCard, PactCard, ContractsCard }
    local inputs = { bz, ks, ks, ks, UI.data.pact, UI.data.contracts }
    for i, build in ipairs(builders) do
        local c = build(inputs[i])
        if c then
            table.insert(cards, c)
        end
    end
    if #cards == 0 then
        table.insert(cards, IdleCard())
    end
    table.sort(cards, function(a, b) return a.priority > b.priority end)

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

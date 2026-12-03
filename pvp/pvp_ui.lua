-- =========================================================
-- PVP UI (server side of addons/killstreak_ui.lua)
-- AzerothCore + ALE + AIO (optional)
--
-- Sends each player the exact numbers for the Killstreak
-- frame, whenever something changes:
--   streak, best, kills, deaths, K/D
--   next milestone and what it does (from pvp_tracker)
--   every bonus, active or not, with details: streak bonus,
--   zone multipliers (Blood Zone: where, time left), rested XP
--   (pool), ending a streak (biggest streak online and where)
--   what the next equal-level kill would give (XP or honor,
--   from pvp_xp's own formula)
--   the level-gap rules (from pvp_level_gap)
--
-- Updates go out at login, on every stats change (kill, death,
-- streak ended), after XP/honor was given, on level-up, on zone
-- change and when a zone multiplier changes.
--
-- Without AIO this file does nothing.
-- Depends on: pvp/pvp_tracker.lua, pvp/pvp_xp.lua,
--             utilities/chat_utils.lua
-- =========================================================

local AIO = nil
do
    local ok, mod = pcall(require, "AIO")
    if ok and type(mod) == "table" then
        AIO = mod
    end
end

if not AIO then
    return
end

local ChatUtils = require("chat_utils")
local PvpTracker = require("pvp_tracker")
local PvpXp = require("pvp_xp")

-- Optional: with the Blood Zone (FFA inside it) the Hunt target can
-- also be someone of your own faction who is in the zone.
local BloodZone = nil
do
    local ok, mod = pcall(require, "bloodzone")
    if ok and type(mod) == "table" then
        BloodZone = mod
    end
end

-- ALE event IDs (modules/mod-ale/src/LuaEngine/Hooks.h)
local PLAYER_EVENT_ON_LEVEL_CHANGE = 13
local PLAYER_EVENT_ON_UPDATE_ZONE  = 27

-- ---------------------------------------------------------
-- Building the state
-- ---------------------------------------------------------

-- 1234567 -> "1,234,567"
local function FormatNumber(n)
    local str = tostring(math.floor(tonumber(n) or 0))
    local result = str:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (result:gsub("^,", ""))
end

local function Contains(list, value)
    for _, v in ipairs(list) do
        if v == value then
            return true
        end
    end
    return false
end

-- Next milestone above the streak, the one below (for the bar)
-- and what reaching it does.
local function Milestone(streak)

    local m = PvpTracker.GetMilestones()
    local all = {}
    for _, v in ipairs(m.whisperAt) do all[v] = true end
    for _, v in ipairs(m.worldAt) do all[v] = true end

    local prev, nextAt = 0, nil
    for v in pairs(all) do
        if v <= streak and v > prev then
            prev = v
        end
        if v > streak and (not nextAt or v < nextAt) then
            nextAt = v
        end
    end

    local what = nil
    if nextAt and m.enabled then
        local parts = {}
        if Contains(m.whisperAt, nextAt) then
            table.insert(parts, "herald whisper")
        end
        if Contains(m.worldAt, nextAt) then
            table.insert(parts, "server-wide announcement")
        end
        what = table.concat(parts, " + ")
    end

    return prev, nextAt, what, m.endedMin
end

-- First level gap (killer - victim) that no longer raises the
-- streak, and the first that doesn't count at all.
local function GapLimits()
    local noStreak, noKill = nil, nil
    for gap = 0, 20 do
        local rule = PvpTracker.GetGapRule(gap)
        if rule then
            if not noStreak and not rule.countsStreak then
                noStreak = gap
            end
            if not noKill and not rule.countsKill then
                noKill = gap
                break
            end
        end
    end
    return noStreak, noKill
end

-- "1h 42m" / "12m" for the time until endsAt.
local function TimeLeft(endsAt)
    local minutes = math.max(0, math.ceil((endsAt - os.time()) / 60))
    if minutes >= 60 then
        return string.format("%dh %02dm", math.floor(minutes / 60), minutes % 60)
    end
    return minutes .. "m"
end

-- The online player (not you) with the biggest streak whose
-- kill would count for you (level-gap rules) and whom you can
-- attack: on a PvP realm that's the other faction, or anyone inside
-- the (free-for-all) Blood Zone. nil when nobody has a streak.
local function BestStreakTarget(player)
    local myGuid = player:GetGUIDLow()
    local myLevel = player:GetLevel()
    local myTeam = player:GetTeam()
    local bz = BloodZone and BloodZone.GetCurrent()
    local best = nil
    for _, other in ipairs(GetPlayersInWorld() or {}) do
        if other:GetGUIDLow() ~= myGuid then
            local stats = PvpTracker.GetStats(other)
            local rule = PvpTracker.GetGapRule(myLevel - other:GetLevel())
            local attackable = other:GetTeam() ~= myTeam or (bz ~= nil and other:GetZoneId() == bz.zoneId)
            if attackable and stats and stats.streak > 0 and rule and rule.countsKill
                and (not best or stats.streak > best.streak) then
                best = { name = other:GetName(), streak = stats.streak, zone = ChatUtils.GetZoneName(other) }
            end
        end
    end
    return best
end

-- Every bonus that can change a kill's XP/honor, each with:
--   key (icon), label, value, note (shown on the card),
--   tooltip (hover), active (applies to your next kill),
--   mapZone (optional: clicking the card opens the map there)
local function BuildBonuses(player, stats, preview)

    local bonuses = {}

    -- Streak bonus (your streak before the next kill).
    local streak = {
        key = "streak",
        label = "Streak bonus",
        value = string.format("+%d%%", preview.streakBonus),
        active = preview.streakBonus > 0,
        tooltip = string.format("Each kill in your current streak adds +%d%% XP or honor to your next kill, "
            .. "up to +%d%% at %d kills. Dying ends your streak and the bonus.",
            preview.streakBonusPerKill, preview.streakBonusMax,
            math.ceil(preview.streakBonusMax / math.max(1, preview.streakBonusPerKill))),
    }
    if streak.active then
        if preview.streakBonus >= preview.streakBonusMax then
            streak.note = string.format("%d-kill streak: maximum reached", stats.streak)
        else
            streak.note = string.format("%d kills x %d%%, max +%d%%",
                stats.streak, preview.streakBonusPerKill, preview.streakBonusMax)
        end
    else
        streak.note = string.format("Kill a player to start: +%d%% per kill, max +%d%%",
            preview.streakBonusPerKill, preview.streakBonusMax)
    end
    table.insert(bonuses, streak)

    -- Zone bonuses (Blood Zone): active where you are, otherwise
    -- shown with where they are and how long they last.
    local zoneId = player:GetZoneId()
    local zoneBonuses = PvpXp.GetZoneMultipliers()
    for _, z in ipairs(zoneBonuses) do
        local here = z.zoneId == zoneId
        local zoneName = z.zoneName or (here and ChatUtils.GetZoneName(player)) or "another zone"
        local left = z.endsAt and (TimeLeft(z.endsAt) .. " left") or nil
        local note
        if here then
            note = "You are in " .. zoneName .. (left and (", " .. left) or "")
        else
            note = "Active in " .. zoneName .. (left and (", " .. left) or "") .. ". Click for map"
        end
        table.insert(bonuses, {
            key = "zone",
            label = z.label or "Zone bonus",
            value = "x" .. tostring(z.factor),
            note = note,
            active = here,
            mapZone = not here and z.zoneName or nil,
            tooltip = string.format("Kills inside %s give x%s XP or honor. The bonus zone moves when its "
                .. "time runs out; the top killers get rewards by mail (Blood Zone window).",
                zoneName, tostring(z.factor)),
        })
    end
    if #zoneBonuses == 0 then
        table.insert(bonuses, {
            key = "zone",
            label = "Blood Zone",
            value = "x1",
            note = "No bonus zone right now",
            active = false,
            tooltip = "When a Blood Zone is running, kills inside it give more XP or honor.",
        })
    end

    -- Rested XP (below the level cap only).
    if not preview.atCap then
        local rested = {
            key = "rested",
            label = "Rested",
            active = preview.rested > 0,
            tooltip = "Rested XP doubles the XP of kills (and mobs) until the rested pool is used up. "
                .. "You build it up while logged out in an inn or a city.",
        }
        if rested.active then
            rested.value = "+" .. FormatNumber(preview.rested) .. " XP"
            rested.note = "Pool: " .. FormatNumber(preview.restPool) .. " XP left"
        else
            rested.value = "none"
            rested.note = "Log out in an inn or city to build it up"
        end
        table.insert(bonuses, rested)
    end

    -- Ending someone's streak: depends on the victim, so never
    -- "active", but we show the best target online.
    local target = BestStreakTarget(player)
    local ended = {
        key = "ended",
        label = "Ending a streak",
        active = false,
        tooltip = string.format("Killing a player who has a streak adds +%d%% per kill of their streak, "
            .. "up to +%d%%. Only counts if their level is close enough to yours.",
            preview.endedBonusPerKill, preview.endedBonusMax),
    }
    if target then
        local bonus = math.min(target.streak * preview.endedBonusPerKill, preview.endedBonusMax)
        ended.value = string.format("+%d%%", bonus)
        ended.note = string.format("Kill %s (%d-kill streak)%s", target.name, target.streak,
            target.zone and (" in " .. target.zone) or "")
        ended.mapZone = target.zone
        ended.available = true
        ended.target = { name = target.name, streak = target.streak, zone = target.zone, bonus = bonus }
    else
        ended.value = string.format("+%d%%", preview.endedBonusPerKill)
        ended.note = "Per kill of their streak. No one online has a streak"
    end
    table.insert(bonuses, ended)

    return bonuses
end

-- "x1.15" (two decimals, trailing zeros dropped: x2, x1.5).
local function Times(f)
    local text = string.format("%.2f", f):gsub("0+$", ""):gsub("%.$", "")
    return "x" .. text
end

-- How the next equal-level kill is worked out, line by line:
--   { label, value, kind } kind: "base", "factor", "add"
local function BuildBreakdown(player, preview)

    local unit = preview.atCap and " honor" or " XP"
    local lines = {}

    if preview.atCap then
        table.insert(lines, { label = "Base honor (level cap)", value = FormatNumber(preview.base) .. unit,
            kind = "base" })
    else
        table.insert(lines, { label = string.format("Base: 1/%d of level %d", preview.killsPerLevel, player:GetLevel()),
            value = FormatNumber(preview.base) .. unit, kind = "base" })
    end

    table.insert(lines, { label = string.format("Streak bonus (+%d%%)", preview.streakBonus),
        value = Times(1 + preview.streakBonus / 100), kind = "factor" })

    local zoneLabel = preview.zoneFactor ~= 1 and (preview.zoneLabel or "Zone bonus") or "Zone bonus (none here)"
    table.insert(lines, { label = zoneLabel, value = Times(preview.zoneFactor), kind = "factor" })

    if not preview.atCap then
        table.insert(lines, { label = "Rested (adds the same again)",
            value = "+" .. FormatNumber(preview.rested) .. unit, kind = "add" })
    end

    return lines
end

-- The level-gap table for the client (gap = your level - the
-- victim's level), from the highest victim to the lowest:
--   { text, percent, countsKill, countsStreak }
local function BuildGapTable()
    local low, high = PvpTracker.GetGapRange()
    local rows = {}
    if not low or not high then
        return rows
    end
    for gap = low, high do
        local rule = PvpTracker.GetGapRule(gap)
        if rule then
            local n = math.abs(gap)
            local plus = (gap == low or gap == high) and "+" or ""
            local text
            if gap == 0 then
                text = "Same level"
            elseif gap < 0 then
                text = string.format("%d%s level%s above you", n, plus, (n == 1 and plus == "") and "" or "s")
            else
                text = string.format("%d%s level%s below you", n, plus, (n == 1 and plus == "") and "" or "s")
            end
            table.insert(rows, {
                text = text,
                percent = rule.xpPercent,
                countsKill = rule.countsKill,
                countsStreak = rule.countsStreak,
            })
        end
    end
    return rows
end

local function BuildState(player)

    local stats = PvpTracker.GetStats(player)
    local preview = PvpXp.Preview(player)
    local prev, nextAt, what, endedMin = Milestone(stats.streak)
    local noStreak, noKill = GapLimits()

    local bonuses = BuildBonuses(player, stats, preview)

    local kd = stats.deaths > 0 and (stats.kills / stats.deaths) or stats.kills

    return {
        streak = stats.streak,
        best = stats.best,
        kills = stats.kills,
        deaths = stats.deaths,
        kd = string.format("%.2f", kd),
        level = player:GetLevel(),

        prevMilestone = prev,
        nextMilestone = nextAt,
        milestoneText = what,
        endedMin = endedMin,

        bonuses = bonuses,
        totalFactor = string.format("%.2f", preview.factor or 1),
        breakdown = BuildBreakdown(player, preview),
        gaps = BuildGapTable(),
        endedPerKill = preview.endedBonusPerKill,
        endedMax = preview.endedBonusMax,

        atCap = preview.atCap,
        nextXp = preview.xp,
        nextRested = preview.rested,
        nextHonor = preview.honor,
        levelPercent = string.format("%.1f", preview.levelPercent),

        noStreakGap = noStreak,
        noKillGap = noKill,
    }
end

-- ---------------------------------------------------------
-- Sending
-- ---------------------------------------------------------

local function Push(player)
    if player and player:IsInWorld() then
        AIO.Handle(player, "KillstreakUI", "Update", BuildState(player))
    end
end

local function PushAll()
    for _, player in ipairs(GetPlayersInWorld() or {}) do
        Push(player)
    end
end

-- Kills, deaths, streak ended (any death).
PvpTracker.OnStatsChanged(Push)

-- After pvp_xp has given the XP/honor (its listener was
-- registered first, when this file required pvp_xp): the
-- rested pool and level are final now.
-- Everyone gets an update, because the "Ending a streak" card
-- shows the biggest streak online (one scan of the online
-- players per window; fine for our player count).
PvpTracker.OnCountedKill(function(info)
    PushAll()
end)

-- Blood Zone starting or ending changes the zone bonus.
PvpXp.OnZoneMultiplierChanged(PushAll)

RegisterPlayerEvent(PLAYER_EVENT_ON_LEVEL_CHANGE, function(event, player)
    Push(player)
end)

RegisterPlayerEvent(PLAYER_EVENT_ON_UPDATE_ZONE, function(event, player)
    Push(player)
end)

-- First state travels with the addon code at login.
AIO.AddOnInit(function(msg, player)
    if player then
        msg:Add("KillstreakUI", "Update", BuildState(player))
    end
    return msg
end)

-- After .reload ale.
PushAll()

PrintInfo("[PvpUI] Loaded.")

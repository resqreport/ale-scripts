-- =========================================================
-- PVP XP
-- AzerothCore + ALE
--
-- Experience from player kills: on this realm, PvP is the
-- way to level up (80 -> MaxPlayerLevel).
--
-- For every COUNTED kill (see pvp_tracker.lua):
--
--   XP = 1 / KillsForLevel(level) of the XP the killer needs
--        for their current level (KILLS_BASE, +KILLS_PER_LEVEL
--        for every level from KILLS_FROM_LEVEL up)
--        x level-gap factor  (pvp_level_gap.xp_percent)
--        x (1 + own streak bonus)
--        x (1 + bonus for ending the victim's streak)
--        x zone multiplier   (e.g. the Blood Zone, later)
--
-- The XP is given with Player:GiveXP(xp, victim), so the
-- client shows the normal "<victim> dies, you gain N
-- experience" line and rested XP applies, exactly as with
-- creatures.
--
-- At the level cap XP can't be gained, so the same formula
-- pays honor instead (HONOR_BASE for an equal-level kill),
-- shown with the client's normal honorable-kill message.
--
-- Database: acore_world.player_xp_for_level (read once),
--           acore_scripts.pvp_level_gap (via pvp_tracker)
-- Depends on: pvp/pvp_tracker.lua
-- =========================================================

local PvpTracker = require("pvp_tracker")

local CONFIG = {
    ENABLED = true,

    -- true: log every step of a counted kill's XP to Server.log
    -- (level, factor, XP before/after). For troubleshooting only.
    DEBUG = false,

    -- Equal-level kills (no bonuses) needed for one level
    -- (user, 2026-12-03: "start from 30 kills add extra 5 on each
    -- level"; was a flat 25). Up to level KILLS_FROM_LEVEL it is
    -- KILLS_BASE; from there every level needs KILLS_PER_LEVEL
    -- more: 80->81 30, 81->82 35, ... 89->90 75 (525 for 80->90).
    -- Bonuses below stack on top (they multiply).
    KILLS_BASE = 30,
    KILLS_PER_LEVEL = 5,
    KILLS_FROM_LEVEL = 80,

    -- Bonus per kill in the killer's streak before this kill
    -- (percent), and its cap.
    STREAK_BONUS_PER_KILL = 5,
    STREAK_BONUS_MAX = 50,

    -- Bonus per kill of the streak this kill ended (percent),
    -- and its cap. Ending a 10-streak = +100% (double).
    ENDED_BONUS_PER_KILL = 10,
    ENDED_BONUS_MAX = 100,

    -- Must match MaxPlayerLevel in worldserver.conf.
    MAX_LEVEL = 90,

    -- Honor at the level cap for an equal-level kill, before
    -- the same factors. 0 = no honor.
    HONOR_BASE = 20,

    XP_TABLE = "acore_world.player_xp_for_level",
}

-- Opcode for the client's honorable-kill message
-- (Server/Protocol/Opcodes.h, used by Player::RewardHonor).
local SMSG_PVP_CREDIT = 0x28C

local PvpXp = {}

-- Equal-level kills for one level at `level` (see CONFIG).
function PvpXp.KillsForLevel(level)
    return CONFIG.KILLS_BASE + CONFIG.KILLS_PER_LEVEL * math.max(0, (level or 0) - CONFIG.KILLS_FROM_LEVEL)
end

-- Base XP of one equal-level kill at `level` (before any bonus).
local function BaseXp(level, needed)
    return needed / math.max(1, PvpXp.KillsForLevel(level))
end

-- ---------------------------------------------------------
-- XP needed per level, cached at load:
--   xpForLevel[L] = XP to go from level L to L+1
-- ---------------------------------------------------------

local xpForLevel = {}

local function LoadXpTable()

    local result = WorldDBQuery("SELECT Level, Experience FROM " .. CONFIG.XP_TABLE)
    local count = 0

    if result then
        repeat
            xpForLevel[result:GetUInt32(0)] = result:GetUInt32(1)
            count = count + 1
        until not result:NextRow()
    end

    if count == 0 then
        PrintError("[PvpXp] " .. CONFIG.XP_TABLE .. " is empty; PvP XP is disabled.")
    end
end

-- ---------------------------------------------------------
-- Zone multipliers (zoneId -> factor), set by other scripts
-- such as the Blood Zone. 1.0 when not set.
-- ---------------------------------------------------------

local zoneMultipliers = {}     -- zoneId -> { factor, label, zoneName, endsAt }
local multiplierListeners = {}

local function NotifyMultiplierChanged()
    for _, listener in ipairs(multiplierListeners) do
        local ok, err = pcall(listener)
        if not ok then
            PrintError("[PvpXp] multiplier listener failed: " .. tostring(err))
        end
    end
end

-- label (optional) names the source for UIs, e.g. "Blood Zone".
-- zoneName and endsAt (os.time(), optional) let UIs show players
-- where the bonus is and how long it lasts.
function PvpXp.SetZoneMultiplier(zoneId, factor, label, zoneName, endsAt)
    if type(zoneId) == "number" and type(factor) == "number" and factor >= 0 then
        zoneMultipliers[zoneId] = {
            factor = factor,
            label = label,
            zoneName = zoneName,
            endsAt = tonumber(endsAt),
        }
        NotifyMultiplierChanged()
    end
end

function PvpXp.ClearZoneMultiplier(zoneId)
    if zoneMultipliers[zoneId] then
        zoneMultipliers[zoneId] = nil
        NotifyMultiplierChanged()
    end
end

-- Run a function whenever a zone multiplier is set or cleared.
function PvpXp.OnZoneMultiplierChanged(listener)
    if type(listener) == "function" then
        table.insert(multiplierListeners, listener)
    end
end

-- All zone multipliers in effect (copies), sorted by zoneId:
--   { { zoneId, factor, label, zoneName, endsAt }, ... }
function PvpXp.GetZoneMultipliers()
    local list = {}
    for zoneId, m in pairs(zoneMultipliers) do
        table.insert(list, {
            zoneId = zoneId, factor = m.factor, label = m.label,
            zoneName = m.zoneName, endsAt = m.endsAt,
        })
    end
    table.sort(list, function(a, b) return a.zoneId < b.zoneId end)
    return list
end

-- factor, label for a zone (1, nil when none).
function PvpXp.GetZoneMultiplier(zoneId)
    local m = zoneMultipliers[zoneId]
    if m then
        return m.factor, m.label
    end
    return 1, nil
end

-- ---------------------------------------------------------
-- The combined factor for a kill (1.0 = an equal-level kill
-- with no bonuses).
-- ---------------------------------------------------------

-- The combined factor: the one formula used both for real
-- kills and for UI previews.
local function Factor(xpPercent, priorStreak, endedStreak, zoneId)

    local streakBonus = math.min(priorStreak * CONFIG.STREAK_BONUS_PER_KILL, CONFIG.STREAK_BONUS_MAX)
    local endedBonus = math.min(endedStreak * CONFIG.ENDED_BONUS_PER_KILL, CONFIG.ENDED_BONUS_MAX)
    local zoneFactor = PvpXp.GetZoneMultiplier(zoneId)

    return (xpPercent / 100)
        * (1 + streakBonus / 100)
        * (1 + endedBonus / 100)
        * zoneFactor,
        streakBonus, endedBonus, zoneFactor
end

local function KillFactor(info)

    -- Streak before this kill (the kill itself doesn't give
    -- itself a bonus).
    local priorStreak = info.killerStreak
    if info.streakGrew then
        priorStreak = priorStreak - 1
    end

    return (Factor(info.xpPercent, priorStreak, info.endedStreak, info.victim:GetZoneId()))
end

-- ---------------------------------------------------------
-- Honor at the cap, with the client's own message.
-- Packet layout as in Player::RewardHonor:
--   int32 honor, ObjectGuid victim, uint32 rank (0 = none).
-- ---------------------------------------------------------

local function GiveHonor(killer, victim, honor)

    local packet = CreatePacket(SMSG_PVP_CREDIT, 4 + 8 + 4)
    packet:WriteLong(honor)
    packet:WriteGUID(victim:GetGUID())
    packet:WriteULong(0)
    killer:SendPacket(packet)

    killer:ModifyHonorPoints(honor)
end

-- ---------------------------------------------------------
-- Called by pvp_tracker after every counted kill.
-- ---------------------------------------------------------

local function Debug(text)
    if CONFIG.DEBUG then
        PrintInfo("[PvpXp] DEBUG " .. text)       -- PrintInfo, not print: print goes to the (disabled) console
    end
end

local function OnCountedKill(info)

    Debug("counted kill received, enabled=" .. tostring(CONFIG.ENABLED))
    if not CONFIG.ENABLED then
        return
    end

    local killer, victim = info.killer, info.victim

    if not killer or not victim or not killer:IsInWorld() then
        Debug("stop: killer/victim missing or killer not in world")
        return
    end

    local factor = KillFactor(info)
    Debug(string.format("%s -> %s: xpPercent=%s streak=%s ended=%s factor=%.3f", killer:GetName(), victim:GetName(),
        tostring(info.xpPercent), tostring(info.killerStreak), tostring(info.endedStreak), factor))

    if factor <= 0 then
        Debug("stop: factor <= 0")
        return
    end

    local level = killer:GetLevel()
    local needed = xpForLevel[level]
    Debug(string.format("level=%d max=%d needed=%s alive=%s xpBefore=%s", level, CONFIG.MAX_LEVEL, tostring(needed),
        tostring(killer:IsAlive()), tostring(killer:GetXP())))

    if level < CONFIG.MAX_LEVEL and needed then
        local xp = math.floor(BaseXp(level, needed) * factor)
        if xp > 0 then
            -- With a victim: native XP message + rested bonus.
            killer:GiveXP(xp, victim)
            Debug(string.format("GiveXP(%d) called, xpAfter=%s", xp, tostring(killer:GetXP())))
        else
            Debug("stop: xp rounds to 0")
        end
    elseif CONFIG.HONOR_BASE > 0 then
        local honor = math.floor(CONFIG.HONOR_BASE * factor)
        if honor > 0 then
            GiveHonor(killer, victim, honor)
        end
    end
end

-- ---------------------------------------------------------
-- Preview for UIs: what the player's NEXT kill on an
-- equal-level victim (with no streak) would give, here and
-- now. Read-only: uses GetRestBonus() (GetXPRestBonus would
-- consume rested XP).
--   { atCap, xp, rested, honor, streakBonus, zoneFactor,
--     zoneLabel, killsPerLevel, levelPercent }
-- ---------------------------------------------------------

function PvpXp.Preview(player)

    local stats = PvpTracker.GetStats(player)
    local zoneId = player:GetZoneId()
    local factor, streakBonus, _, zoneFactor = Factor(100, stats.streak, 0, zoneId)
    local _, zoneLabel = PvpXp.GetZoneMultiplier(zoneId)

    local level = player:GetLevel()
    local needed = xpForLevel[level]
    local preview = {
        atCap = not (level < CONFIG.MAX_LEVEL and needed),
        streakBonus = streakBonus,
        streakBonusPerKill = CONFIG.STREAK_BONUS_PER_KILL,
        streakBonusMax = CONFIG.STREAK_BONUS_MAX,
        endedBonusPerKill = CONFIG.ENDED_BONUS_PER_KILL,
        endedBonusMax = CONFIG.ENDED_BONUS_MAX,
        zoneFactor = zoneFactor,
        zoneLabel = zoneLabel,
        killsPerLevel = PvpXp.KillsForLevel(level),
        xp = 0, rested = 0, restPool = 0, honor = 0, levelPercent = 0,
        base = 0,                 -- XP or honor before any bonus
        factor = factor,
    }

    if not CONFIG.ENABLED then
        return preview
    end

    if preview.atCap then
        preview.base = CONFIG.HONOR_BASE
        preview.honor = math.floor(CONFIG.HONOR_BASE * factor)
    else
        preview.base = math.floor(BaseXp(level, needed))
        preview.xp = math.floor(BaseXp(level, needed) * factor)
        preview.restPool = math.floor(player:GetRestBonus())
        preview.rested = math.min(preview.restPool, preview.xp)
        preview.levelPercent = (preview.xp + preview.rested) * 100 / needed
    end

    return preview
end

LoadXpTable()
PvpTracker.OnCountedKill(OnCountedKill)

PrintInfo("[PvpXp] Loaded.")

return PvpXp

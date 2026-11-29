-- =========================================================
-- PVP KILL TRACKER
-- AzerothCore + ALE
--
-- Records every player-vs-player kill and keeps lifetime
-- statistics per character: kills, deaths, current and best
-- killstreak. Foundation for bounties, rewards and the
-- website leaderboard.
--
-- Rules:
--   * Only open-world kills count (no dungeons, raids,
--     battlegrounds or arenas). Every open-world kill is
--     logged, counted or not.
--   * Farm protection: a kill does not count if it is
--       - the same killer -> victim again within
--         REPEAT_KILL_SECONDS,
--       - on a victim more than MAX_LEVEL_GAP levels below
--         the killer, or
--       - between two players on the same IP address.
--   * Pet, demon, totem and guardian kills are credited to
--     their owner.
--   * Any death ends the victim's streak (players, creatures,
--     falling, drowning...).
--
-- Announcements (counted kills only):
--   * The killer's faction herald whispers them at streak
--     milestones (ANNOUNCE.WHISPER_AT).
--   * Everyone online sees a line at bigger milestones
--     (ANNOUNCE.WORLD_AT) and when a streak of
--     ANNOUNCE.ENDED_MIN or more is ended by a kill.
--   * Texts come from acore_scripts.pvp_messages, cached when
--     the script loads (edit them, then .reload ale).
--
-- Database: acore_scripts (pvp_player_stats, pvp_kill_log,
--           pvp_messages, view pvp_top_killers)
-- Depends on: utilities/chat_utils.lua
-- =========================================================

local ChatUtils = require("chat_utils")

local CONFIG = {
    REALM_ID = 1,

    -- Farm protection.
    REPEAT_KILL_SECONDS = 600, -- same victim again within 10 minutes
    MAX_LEVEL_GAP = 10,        -- victim more than 10 levels below the killer
    SKIP_SAME_IP = true,       -- killer and victim on the same IP address

    -- Kill log rows older than this are deleted when the
    -- script loads (server start or .reload ale). 0 = keep all.
    LOG_KEEP_DAYS = 90,

    -- true = print every kill decision to the worldserver
    -- console (useful while testing).
    DEBUG = false,

    ANNOUNCE = {
        ENABLED = true,

        -- Killer's streak values that trigger a herald whisper.
        WHISPER_AT = { 3, 5, 10, 15, 25, 50 },

        -- Killer's streak values that are announced to everyone.
        WORLD_AT = { 10, 25, 50 },

        -- Announce to everyone when a counted kill ends a streak
        -- of at least this many kills. 0 = never.
        ENDED_MIN = 10,

        -- Colour of the server-wide lines (|cffRRGGBB).
        WORLD_COLOR = "|cffff4040",

        -- Used only if no herald is found for the faction.
        FALLBACK_SENDER_NAME = "The Chaos Herald",
    },

    STATS_TABLE = "acore_scripts.pvp_player_stats",
    LOG_TABLE = "acore_scripts.pvp_kill_log",
    MESSAGE_TABLE = "acore_scripts.pvp_messages",
}

-- ALE event IDs (modules/mod-ale/src/LuaEngine/Hooks.h)
local PLAYER_EVENT_ON_LOGIN              = 3
local PLAYER_EVENT_ON_LOGOUT             = 4
local PLAYER_EVENT_ON_KILL_PLAYER        = 6
local PLAYER_EVENT_ON_KILLED_BY_CREATURE = 8
local PLAYER_EVENT_ON_REPOP              = 35

local PvpTracker = {}

-- ---------------------------------------------------------
-- Stats cache for online players: guidLow -> entry
--   { kills, deaths, streak, best }
-- Loaded at login (and for everyone online when the script
-- loads), dropped at logout. Streak checks never touch the
-- database.
-- ---------------------------------------------------------

local statsCache = {}

local function Debug(fmt, ...)
    if CONFIG.DEBUG then
        PrintInfo("[PvpTracker] " .. string.format(fmt, ...))
    end
end

-- Character names are letters only, but escape anyway.
local function SqlString(text)
    text = tostring(text or "")
    text = text:gsub("\\", "\\\\"):gsub("'", "''")
    return "'" .. text .. "'"
end

-- ---------------------------------------------------------
-- Database: load one character's stats into the cache.
-- ---------------------------------------------------------

local function LoadStats(player)

    local guid = player:GetGUIDLow()

    local result = WorldDBQuery(string.format([[
        SELECT kills, deaths, current_streak, best_streak
        FROM %s
        WHERE realm_id = %u AND character_guid = %u
    ]], CONFIG.STATS_TABLE, CONFIG.REALM_ID, guid))

    local entry = { kills = 0, deaths = 0, streak = 0, best = 0 }

    if result then
        entry.kills = result:GetUInt32(0)
        entry.deaths = result:GetUInt32(1)
        entry.streak = result:GetUInt32(2)
        entry.best = result:GetUInt32(3)
    end

    statsCache[guid] = entry
    return entry
end

local function GetEntry(player)
    return statsCache[player:GetGUIDLow()] or LoadStats(player)
end

-- ---------------------------------------------------------
-- Database: write one character's stats (async).
--   stamp: "kill" sets last_kill_at, "death" sets
--          last_death_at, nil changes neither.
-- The cache holds the true values, so absolute values are
-- written (no read-modify-write in SQL).
-- ---------------------------------------------------------

local function SaveStats(player, entry, stamp)

    local killStamp = (stamp == "kill") and "NOW()" or "NULL"
    local deathStamp = (stamp == "death") and "NOW()" or "NULL"

    WorldDBExecute(string.format([[
        INSERT INTO %s
            (realm_id, character_guid, character_name, team_id, race, class, level,
             kills, deaths, current_streak, best_streak, last_kill_at, last_death_at)
        VALUES (%u, %u, %s, %u, %u, %u, %u, %u, %u, %u, %u, %s, %s) AS new
        ON DUPLICATE KEY UPDATE
            character_name = new.character_name,
            team_id = new.team_id,
            race = new.race,
            class = new.class,
            level = new.level,
            kills = new.kills,
            deaths = new.deaths,
            current_streak = new.current_streak,
            best_streak = new.best_streak,
            last_kill_at = IFNULL(new.last_kill_at, %s.last_kill_at),
            last_death_at = IFNULL(new.last_death_at, %s.last_death_at)
    ]],
        CONFIG.STATS_TABLE,
        CONFIG.REALM_ID, player:GetGUIDLow(), SqlString(player:GetName()),
        player:GetTeam(), player:GetRace(), player:GetClass(), player:GetLevel(),
        entry.kills, entry.deaths, entry.streak, entry.best,
        killStamp, deathStamp,
        CONFIG.STATS_TABLE, CONFIG.STATS_TABLE
    ))
end

-- ---------------------------------------------------------
-- Database: has this killer killed this victim recently?
-- Uses index idx_pair. Synchronous, but kills are rare.
-- ---------------------------------------------------------

local function IsRepeatKill(killerGuid, victimGuid)

    if CONFIG.REPEAT_KILL_SECONDS <= 0 then
        return false
    end

    local result = WorldDBQuery(string.format([[
        SELECT 1
        FROM %s
        WHERE realm_id = %u
            AND killer_guid = %u
            AND victim_guid = %u
            AND killed_at > NOW() - INTERVAL %d SECOND
        LIMIT 1
    ]], CONFIG.LOG_TABLE, CONFIG.REALM_ID, killerGuid, victimGuid,
        math.floor(CONFIG.REPEAT_KILL_SECONDS)))

    return result ~= nil
end

-- ---------------------------------------------------------
-- Database: write one kill to the log (async).
-- ---------------------------------------------------------

local function LogKill(killer, victim, byPet, counted, skipReason)

    WorldDBExecute(string.format([[
        INSERT INTO %s
            (realm_id, killer_guid, killer_name, killer_level, killer_team,
             victim_guid, victim_name, victim_level, victim_team,
             map_id, zone_id, by_pet, counted, skip_reason)
        VALUES (%u, %u, %s, %u, %u, %u, %s, %u, %u, %u, %u, %u, %u, %s)
    ]],
        CONFIG.LOG_TABLE,
        CONFIG.REALM_ID,
        killer:GetGUIDLow(), SqlString(killer:GetName()), killer:GetLevel(), killer:GetTeam(),
        victim:GetGUIDLow(), SqlString(victim:GetName()), victim:GetLevel(), victim:GetTeam(),
        victim:GetMapId(), victim:GetZoneId(),
        byPet and 1 or 0,
        counted and 1 or 0,
        skipReason and SqlString(skipReason) or "NULL"
    ))
end

-- ---------------------------------------------------------
-- Rules: why a kill does NOT count, or nil if it counts.
-- Cheapest checks first; the database check comes last.
-- ---------------------------------------------------------

local function GetSkipReason(killer, victim)

    local map = victim:GetMap()
    if map and (map:IsDungeon() or map:IsBattleground() or map:IsArena()) then
        return "instance"
    end

    if victim:GetLevel() + CONFIG.MAX_LEVEL_GAP < killer:GetLevel() then
        return "low_level"
    end

    if CONFIG.SKIP_SAME_IP and killer:GetPlayerIP() == victim:GetPlayerIP() then
        return "same_ip"
    end

    if IsRepeatKill(killer:GetGUIDLow(), victim:GetGUIDLow()) then
        return "repeat"
    end

    return nil
end

-- ---------------------------------------------------------
-- End a player's streak (any kind of death). Writes only if
-- there was a streak to end. Returns the ended streak.
-- ---------------------------------------------------------

local function EndStreak(player)

    local entry = GetEntry(player)
    local ended = entry.streak

    if ended > 0 then
        entry.streak = 0
        SaveStats(player, entry, nil)
        Debug("%s's streak of %d ended.", player:GetName(), ended)
    end

    return ended
end

-- ---------------------------------------------------------
-- Announcement texts, cached at load:
--   messagesByType[type] = { { streak, teamId|nil, text }, ... }
-- ---------------------------------------------------------

local messagesByType = { whisper = {}, world = {}, ended = {} }

local function LoadMessages()

    local result = WorldDBQuery(string.format([[
        SELECT type, streak, team_id, message
        FROM %s
        WHERE enabled = 1
    ]], CONFIG.MESSAGE_TABLE))

    local count = 0

    if result then
        repeat
            local list = messagesByType[result:GetString(0)]
            if list then
                local teamId = nil
                if not result:IsNull(2) then
                    teamId = result:GetUInt32(2)
                end
                table.insert(list, {
                    streak = result:GetUInt32(1),
                    teamId = teamId,
                    text = result:GetString(3),
                })
                count = count + 1
            end
        until not result:NextRow()
    end

    PrintInfo(string.format("[PvpTracker] %d announcement texts loaded.", count))
end

local function Contains(list, value)
    for _, v in ipairs(list) do
        if v == value then
            return true
        end
    end
    return false
end

-- Pick a random text of this type for this streak.
--   whisper/world: rows for exactly this streak, else streak 0
--   ended:         rows of the highest bracket <= streak
-- Rows for another faction, or using {zone} when the zone is
-- unknown, are skipped.
local function PickMessage(msgType, streak, teamId, haveZone)

    local usable = {}
    for _, row in ipairs(messagesByType[msgType]) do
        local teamOk = (row.teamId == nil or row.teamId == teamId)
        local zoneOk = haveZone or not row.text:find("{zone}", 1, true)
        if teamOk and zoneOk then
            table.insert(usable, row)
        end
    end

    local wanted
    if msgType == "ended" then
        wanted = -1
        for _, row in ipairs(usable) do
            if row.streak <= streak and row.streak > wanted then
                wanted = row.streak
            end
        end
    else
        wanted = 0
        for _, row in ipairs(usable) do
            if row.streak == streak then
                wanted = streak
                break
            end
        end
    end

    local picks = {}
    for _, row in ipairs(usable) do
        if row.streak == wanted then
            table.insert(picks, row.text)
        end
    end

    if #picks == 0 then
        return nil
    end

    return picks[math.random(#picks)]
end

-- ---------------------------------------------------------
-- Announcements after a counted kill.
-- ---------------------------------------------------------

local function Announce(killer, victim, killerStreak, endedStreak)

    local A = CONFIG.ANNOUNCE

    if not A.ENABLED then
        return
    end

    local zoneName = ChatUtils.GetZoneName(victim)

    local values = {
        player = killer:GetName(),
        victim = victim:GetName(),
        zone = zoneName,
        class = killer:GetClassAsString(),
        race = killer:GetRaceAsString(),
    }

    -- 1. A big streak was ended (announced first: it happened first).
    if A.ENDED_MIN > 0 and endedStreak >= A.ENDED_MIN then
        local text = PickMessage("ended", endedStreak, killer:GetTeam(), zoneName ~= nil)
        if text then
            values.streak = endedStreak
            ChatUtils.SendToAll(A.WORLD_COLOR .. ChatUtils.FillPlaceholders(text, values) .. "|r")
        end
    end

    values.streak = killerStreak

    -- 2. Herald whisper to the killer.
    if Contains(A.WHISPER_AT, killerStreak) then
        local text = PickMessage("whisper", killerStreak, killer:GetTeam(), zoneName ~= nil)
        if text then
            text = ChatUtils.FillPlaceholders(text, values)
            if not ChatUtils.HeraldWhisper(killer, text) then
                ChatUtils.WhisperFrom(killer, A.FALLBACK_SENDER_NAME, text)
            end
        end
    end

    -- 3. Server-wide milestone.
    if Contains(A.WORLD_AT, killerStreak) then
        local text = PickMessage("world", killerStreak, killer:GetTeam(), zoneName ~= nil)
        if text then
            ChatUtils.SendToAll(A.WORLD_COLOR .. ChatUtils.FillPlaceholders(text, values) .. "|r")
        end
    end
end

-- ---------------------------------------------------------
-- A player-vs-player kill.
--   byPet: true when a pet/totem/guardian landed the blow
-- ---------------------------------------------------------

local function HandleKill(killer, victim, byPet)

    if not killer or not victim then
        return
    end

    if killer:GetGUIDLow() == victim:GetGUIDLow() then
        return
    end

    local skipReason = GetSkipReason(killer, victim)
    local counted = (skipReason == nil)

    -- Battleground/arena/dungeon kills are frequent and never
    -- count: don't fill the log with them, just end the streak.
    if skipReason == "instance" then
        EndStreak(victim)
        Debug("%s killed %s in an instance: not counted, not logged.",
            killer:GetName(), victim:GetName())
        return
    end

    LogKill(killer, victim, byPet, counted, skipReason)

    local victimEntry = GetEntry(victim)
    local endedStreak = victimEntry.streak

    if counted then

        local killerEntry = GetEntry(killer)
        killerEntry.kills = killerEntry.kills + 1
        killerEntry.streak = killerEntry.streak + 1
        if killerEntry.streak > killerEntry.best then
            killerEntry.best = killerEntry.streak
        end
        SaveStats(killer, killerEntry, "kill")

        victimEntry.deaths = victimEntry.deaths + 1
        victimEntry.streak = 0
        SaveStats(victim, victimEntry, "death")

        Debug("%s killed %s%s: counted. Killer streak %d (best %d), kills %d. Victim streak %d ended.",
            killer:GetName(), victim:GetName(), byPet and " (pet)" or "",
            killerEntry.streak, killerEntry.best, killerEntry.kills, endedStreak)

        Announce(killer, victim, killerEntry.streak, endedStreak)

    else

        -- Not counted, but the victim still died.
        EndStreak(victim)

        Debug("%s killed %s%s: NOT counted (%s).",
            killer:GetName(), victim:GetName(), byPet and " (pet)" or "", skipReason)

    end

end

-- ---------------------------------------------------------
-- Events
-- ---------------------------------------------------------

-- Event 6: a player landed the killing blow on a player.
local function OnKillPlayer(event, killer, killed)
    HandleKill(killer, killed, false)
end

-- Event 8: a creature killed a player. If the creature is a
-- player's pet, totem or guardian, the owner gets the kill;
-- otherwise it is a PvE death and only the streak ends.
local function OnKilledByCreature(event, killer, killed)

    if not killed then
        return
    end

    local owner = killer and killer:GetOwner()

    if owner and owner:IsPlayer() then
        HandleKill(owner:ToPlayer(), killed, true)
    else
        EndStreak(killed)
    end
end

-- Event 35: the player released their spirit. Catches deaths
-- without a killer (falling, drowning, lava...). Harmless if
-- the streak already ended.
local function OnRepop(event, player)
    if player then
        EndStreak(player)
    end
end

local function OnLogin(event, player)
    if player then
        LoadStats(player)
    end
end

local function OnLogout(event, player)
    if player then
        statsCache[player:GetGUIDLow()] = nil
    end
end

RegisterPlayerEvent(PLAYER_EVENT_ON_LOGIN, OnLogin)
RegisterPlayerEvent(PLAYER_EVENT_ON_LOGOUT, OnLogout)
RegisterPlayerEvent(PLAYER_EVENT_ON_KILL_PLAYER, OnKillPlayer)
RegisterPlayerEvent(PLAYER_EVENT_ON_KILLED_BY_CREATURE, OnKilledByCreature)
RegisterPlayerEvent(PLAYER_EVENT_ON_REPOP, OnRepop)

-- ---------------------------------------------------------
-- Script load: rebuild the cache for players already online
-- (after .reload ale) and prune old log rows.
-- ---------------------------------------------------------

for _, player in ipairs(GetPlayersInWorld() or {}) do
    LoadStats(player)
end

math.randomseed(os.time())
LoadMessages()

if CONFIG.LOG_KEEP_DAYS > 0 then
    WorldDBExecute(string.format(
        "DELETE FROM %s WHERE killed_at < NOW() - INTERVAL %d DAY",
        CONFIG.LOG_TABLE, math.floor(CONFIG.LOG_KEEP_DAYS)
    ))
end

-- ---------------------------------------------------------
-- Public API for other scripts (bounties, rewards...):
--   local PvpTracker = require("pvp_tracker")
--   local stats = PvpTracker.GetStats(player)
-- Returns a copy: { kills, deaths, streak, best }.
-- ---------------------------------------------------------

function PvpTracker.GetStats(player)

    if not player then
        return nil
    end

    local entry = GetEntry(player)

    return {
        kills = entry.kills,
        deaths = entry.deaths,
        streak = entry.streak,
        best = entry.best,
    }
end

PrintInfo("[PvpTracker] Loaded.")

return PvpTracker

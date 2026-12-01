-- =========================================================
-- BOUNTIES
-- AzerothCore + ALE (+ AIO for the UI)
--
-- A price on someone's head, two kinds:
--   auto    the realm's: from a 5-kill streak, 25 gold + 100
--           Marks of Blood, +10 gold / +20 Marks per further kill
--           (gold capped at 250). Ends with the streak: collected
--           by whoever ends it with a counted kill, otherwise it
--           lapses.
--   player  placed in the Book of Grudges: 10-5,000 gold, a 10%
--           fee is kept, the rest (90%) is the bounty. 24 hours;
--           unclaimed = the 90% goes back to the placer by mail.
--           Up to 3 open per player. Placers stay anonymous.
--
-- Collecting: a COUNTED kill of the target (pvp_tracker: farm
-- rules apply), never by the target, the placer or a character
-- on the placer's or the target's account. All open bounties on
-- the target pay at once: gold by mail from the herald, Marks of
-- Blood to the collector's account (Blood Pact).
--
-- Posters show where the target was seen up to 5 minutes ago.
--
-- Database: acore_scripts.bounty_bounties, bounty_sightings
-- Depends on: utilities/chat_utils.lua, pvp/pvp_tracker.lua,
--             pact/pact.lua (Marks; optional)
-- =========================================================

local CONFIG = {
    ENABLED = true,

    AUTO_MIN_STREAK = 5,
    AUTO_GOLD = 25,
    AUTO_GOLD_STEP = 10,           -- per kill above the minimum
    AUTO_GOLD_MAX = 250,
    AUTO_MARKS = 100,
    AUTO_MARKS_STEP = 20,

    PLAYER_MIN_GOLD = 10,
    PLAYER_MAX_GOLD = 5000,
    PLAYER_FEE_PERCENT = 10,
    PLAYER_HOURS = 24,
    PLAYER_MAX_OPEN = 3,           -- per placing account

    SIGHTING_SECONDS = 300,        -- posters show the zone from up to this long ago
    TRACK_LIVE = true,             -- the map's tracking marker follows online targets live
                                   -- (false: it shows the last sighting, up to SIGHTING_SECONDS old)
    TRACK_MIN_SECONDS = 1,         -- at most one tracking request per player per second
    CHECK_SECONDS = 30,            -- expiry / lapse checks

    COLOR = "|cffff4040",
    MAIL_STATIONERY = 41,          -- MAIL_STATIONERY_DEFAULT (Mail.h)

    BOUNTY_TABLE = "acore_scripts.bounty_bounties",
    SIGHTING_TABLE = "acore_scripts.bounty_sightings",
}

if not CONFIG.ENABLED then
    return
end

local ChatUtils = require("chat_utils")
local PvpTracker = require("pvp_tracker")
local ZoneBounds = require("zone_bounds")
-- Reward pop-ups for players with AIO (optional; chat otherwise).
local okToast, Toast = pcall(require, "chaos_toast")

local Pact = nil
do
    local ok, mod = pcall(require, "pact")
    if ok and type(mod) == "table" then
        Pact = mod
    end
end

local AIO = nil
do
    local ok, mod = pcall(require, "AIO")
    if ok and type(mod) == "table" then
        AIO = mod
    end
end

-- ALE event IDs (modules/mod-ale/src/LuaEngine/Hooks.h)
local PLAYER_EVENT_ON_LOGIN = 3
local PLAYER_EVENT_ON_LOGOUT = 4

-- ---------------------------------------------------------
-- Open bounties, cached at load (and kept in memory):
--   open[id] = { id, kind, targetGuid, targetName, targetAccount,
--                targetClass, targetLevel, targetTeam, placerGuid,
--                placerAccount, gold, marks, fee, streak,
--                createdAt, expiresAt }
-- ---------------------------------------------------------

local open = {}
local nextId = 1
local sightings = {}       -- targetGuid -> { zoneId, seenAt, x, y } (x, y on the zone map, may be nil)
local recent = {}          -- the last collections, newest first: { collector, target, gold, marks, at }
local RECENT_MAX = 5
local changeListeners = {}

local function SqlString(text)
    return "'" .. tostring(text or ""):gsub("\\", "\\\\"):gsub("'", "''") .. "'"
end

local function NullOr(v)
    return v ~= nil and tostring(v) or "NULL"
end

local function Load()
    open = {}
    local r = WorldDBQuery("SELECT COALESCE(MAX(id), 0) FROM " .. CONFIG.BOUNTY_TABLE)
    nextId = (r and r:GetUInt32(0) or 0) + 1

    local q = WorldDBQuery(string.format([[
        SELECT id, kind, target_guid, target_name, target_account, target_class, target_level, target_team,
               placer_guid, placer_account, gold, marks, fee, streak, created_at, expires_at
        FROM %s WHERE status = 'open'
    ]], CONFIG.BOUNTY_TABLE))
    if q then
        repeat
            local b = {
                id = q:GetUInt32(0), kind = q:GetString(1), targetGuid = q:GetUInt32(2),
                targetName = q:GetString(3), targetAccount = q:GetUInt32(4), targetClass = q:GetUInt32(5),
                targetLevel = q:GetUInt32(6), targetTeam = q:GetUInt32(7),
                placerGuid = not q:IsNull(8) and q:GetUInt32(8) or nil,
                placerAccount = not q:IsNull(9) and q:GetUInt32(9) or nil,
                gold = q:GetUInt32(10), marks = q:GetUInt32(11), fee = q:GetUInt32(12), streak = q:GetUInt32(13),
                createdAt = q:GetUInt32(14), expiresAt = not q:IsNull(15) and q:GetUInt32(15) or nil,
            }
            open[b.id] = b
        until not q:NextRow()
    end

    -- The last collections, for the board (names from the characters table).
    recent = {}
    local c = WorldDBQuery(string.format([[
        SELECT ch.name, b.target_name, SUM(b.gold), SUM(b.marks), b.closed_at
        FROM %s b JOIN acore_characters.characters ch ON ch.guid = b.collector_guid
        WHERE b.status = 'collected'
        GROUP BY b.collector_guid, ch.name, b.target_guid, b.target_name, b.closed_at
        ORDER BY b.closed_at DESC LIMIT %d
    ]], CONFIG.BOUNTY_TABLE, RECENT_MAX))
    if c then
        repeat
            table.insert(recent, { collector = c:GetString(0), target = c:GetString(1), gold = c:GetUInt32(2),
                marks = c:GetUInt32(3), at = c:GetUInt32(4) })
        until not c:NextRow()
    end

    sightings = {}
    local s = WorldDBQuery("SELECT target_guid, zone_id, seen_at, map_x, map_y FROM " .. CONFIG.SIGHTING_TABLE)
    if s then
        repeat
            sightings[s:GetUInt32(0)] = { zoneId = s:GetUInt32(1), seenAt = s:GetUInt32(2),
                x = not s:IsNull(3) and tonumber(s:GetString(3)) or nil,
                y = not s:IsNull(4) and tonumber(s:GetString(4)) or nil }
        until not s:NextRow()
    end
end

local function Insert(b)
    WorldDBExecute(string.format([[
        INSERT INTO %s (id, kind, target_guid, target_name, target_account, target_class, target_level, target_team,
                        placer_guid, placer_account, gold, marks, fee, streak, created_at, expires_at, status)
        VALUES (%u, %s, %u, %s, %u, %u, %u, %u, %s, %s, %u, %u, %u, %u, %u, %s, 'open')
    ]], CONFIG.BOUNTY_TABLE, b.id, SqlString(b.kind), b.targetGuid, SqlString(b.targetName), b.targetAccount,
        b.targetClass, b.targetLevel, b.targetTeam, NullOr(b.placerGuid), NullOr(b.placerAccount),
        b.gold, b.marks, b.fee, b.streak, b.createdAt, NullOr(b.expiresAt)))
end

local function Close(b, status, collectorGuid)
    open[b.id] = nil
    WorldDBExecute(string.format(
        "UPDATE %s SET status = %s, collector_guid = %s, closed_at = %u WHERE id = %u",
        CONFIG.BOUNTY_TABLE, SqlString(status), NullOr(collectorGuid), os.time(), b.id))
end

-- Where a target is now: zone and position on that zone's map.
-- Called every SIGHTING_SECONDS for online targets, and at once when
-- a bounty appears or its target logs in (so every poster can be
-- tracked from the start).
local function FloatOrNull(v)
    return v and string.format("%.4f", v) or "NULL"
end

local function RecordSighting(target)
    if not target or not target:IsInWorld() then
        return
    end
    local guid, zoneId, now = target:GetGUIDLow(), target:GetZoneId(), os.time()
    local mapId, wx, wy = target:GetMapId(), target:GetX(), target:GetY()
    local x, y = ZoneBounds.ToMap(zoneId, mapId, wx, wy)
    local continent, cx, cy = ZoneBounds.ToContinent(mapId, wx, wy)
    sightings[guid] = { zoneId = zoneId, seenAt = now, x = x, y = y, continent = continent, cx = cx, cy = cy }
    WorldDBExecute(string.format([[
        INSERT INTO %s (target_guid, zone_id, map_x, map_y, seen_at) VALUES (%u, %u, %s, %s, %u) AS new
        ON DUPLICATE KEY UPDATE zone_id = new.zone_id, map_x = new.map_x, map_y = new.map_y, seen_at = new.seen_at
    ]], CONFIG.SIGHTING_TABLE, guid, zoneId, FloatOrNull(x), FloatOrNull(y), now))
end

local function OpenOn(targetGuid)
    local list = {}
    for _, b in pairs(open) do
        if b.targetGuid == targetGuid then
            table.insert(list, b)
        end
    end
    return list
end

local function AutoOn(targetGuid)
    for _, b in pairs(open) do
        if b.kind == "auto" and b.targetGuid == targetGuid then
            return b
        end
    end
end

local function NotifyChanged()
    for _, fn in ipairs(changeListeners) do
        local ok, err = pcall(fn)
        if not ok then
            PrintError("[Bounty] change listener failed: " .. tostring(err))
        end
    end
end

-- ---------------------------------------------------------
-- Messages and mail
-- ---------------------------------------------------------

local function Herald(player, text)
    if not ChatUtils.HeraldWhisper(player, text) then
        player:SendBroadcastMessage(CONFIG.COLOR .. text .. "|r")
    end
end

local function Mail(toGuid, team, subject, text, gold)
    local herald = ChatUtils.GetHeraldForTeam(team)
    SendMail(subject, text, toGuid, herald and herald.guidLow or 0, CONFIG.MAIL_STATIONERY, 0, gold * 10000, 0)
end

-- ---------------------------------------------------------
-- Automatic bounties
-- ---------------------------------------------------------

local function AutoAmounts(streak)
    local above = streak - CONFIG.AUTO_MIN_STREAK
    return math.min(CONFIG.AUTO_GOLD_MAX, CONFIG.AUTO_GOLD + above * CONFIG.AUTO_GOLD_STEP),
        CONFIG.AUTO_MARKS + above * CONFIG.AUTO_MARKS_STEP
end

local function UpdateAuto(player, streak)
    if streak < CONFIG.AUTO_MIN_STREAK then
        return
    end
    local gold, marks = AutoAmounts(streak)
    local b = AutoOn(player:GetGUIDLow())
    if b then
        b.gold, b.marks, b.streak = gold, marks, streak
        WorldDBExecute(string.format("UPDATE %s SET gold = %u, marks = %u, streak = %u WHERE id = %u",
            CONFIG.BOUNTY_TABLE, gold, marks, streak, b.id))
        return
    end
    b = {
        id = nextId, kind = "auto", targetGuid = player:GetGUIDLow(), targetName = player:GetName(),
        targetAccount = player:GetAccountId(), targetClass = player:GetClass(), targetLevel = player:GetLevel(),
        targetTeam = player:GetTeam(), gold = gold, marks = marks, fee = 0, streak = streak, createdAt = os.time(),
    }
    nextId = nextId + 1
    open[b.id] = b
    Insert(b)
    RecordSighting(player)
    ChatUtils.SendToAll(string.format("%sThe realm has put a price on %s's head: %d gold and %d Marks of Blood. "
        .. "End the streak, collect the bounty.|r", CONFIG.COLOR, b.targetName, gold, marks))
    Herald(player, "Congratulations, you are now worth something. Everyone can see the price on your head.")
    PrintInfo(string.format("[Bounty] Auto bounty %d on %s (streak %d).", b.id, b.targetName, streak))
end

-- ---------------------------------------------------------
-- Collecting
-- ---------------------------------------------------------

local function CanCollect(b, killer)
    local guid, account = killer:GetGUIDLow(), killer:GetAccountId()
    if guid == b.targetGuid or account == b.targetAccount then
        return false
    end
    if b.placerAccount and account == b.placerAccount then
        return false
    end
    return true
end

local function Collect(killer, victim)
    local list = OpenOn(victim:GetGUIDLow())
    if #list == 0 then
        return
    end
    local gold, marks, count = 0, 0, 0
    for _, b in ipairs(list) do
        if CanCollect(b, killer) then
            gold = gold + b.gold
            marks = marks + b.marks
            count = count + 1
            Close(b, "collected", killer:GetGUIDLow())
        end
    end
    if count == 0 then
        return
    end
    if gold > 0 then
        Mail(killer:GetGUIDLow(), killer:GetTeam(), "Bounty: " .. victim:GetName(),
            string.format("%s,\n\nthe price on %s's head is yours. Spend it before someone puts one on yours.",
                killer:GetName(), victim:GetName()), gold)
    end
    -- The collector sees a reward toast (with AIO); then the chat lines
    -- for them are left out. Without AIO they get the chat lines.
    local rewards = {}
    if gold > 0 then table.insert(rewards, { kind = "gold", amount = gold }) end
    if marks > 0 and Pact then table.insert(rewards, { kind = "marks", amount = marks }) end
    local toasted = okToast and Toast.Send(killer, {
        kicker = count > 1 and (count .. " BOUNTIES COLLECTED") or "BOUNTY COLLECTED",
        title = victim:GetName(),
        icon = "Interface\\Icons\\Ability_Hunter_MarkedForDeath",
        rewards = rewards,
        section = "bounty", page = 1,
    }) or false
    if marks > 0 and Pact then
        Pact.AddMarks(killer, marks, "bounty", toasted)
    end
    table.insert(recent, 1, { collector = killer:GetName(), target = victim:GetName(), gold = gold, marks = marks,
        at = os.time() })
    while #recent > RECENT_MAX do
        table.remove(recent)
    end
    ChatUtils.SendToAll(string.format("%s%s collected the bounty on %s: %d gold%s.|r", CONFIG.COLOR,
        killer:GetName(), victim:GetName(), gold, marks > 0 and (" and " .. marks .. " Marks of Blood") or ""),
        toasted and killer:GetGUIDLow() or nil)
    Herald(victim, "Someone just got paid for your corpse.")
    PrintInfo(string.format("[Bounty] %s collected %d bounties on %s: %d gold, %d marks.",
        killer:GetName(), count, victim:GetName(), gold, marks))
end

-- ---------------------------------------------------------
-- Player bounties
-- ---------------------------------------------------------

local function PlacedBy(account)
    local count = 0
    for _, b in pairs(open) do
        if b.kind == "player" and b.placerAccount == account then
            count = count + 1
        end
    end
    return count
end

-- Returns nil on success, or the reason.
local function Place(player, name, amount)
    if type(name) ~= "string" then
        return "Type a character name."
    end
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if not name:match("^%a+$") or #name < 2 or #name > 12 then
        return "That is not a character name."
    end
    amount = tonumber(amount)
    if not amount or amount % 1 ~= 0 then
        return "Choose an amount in whole gold."
    end
    if amount < CONFIG.PLAYER_MIN_GOLD or amount > CONFIG.PLAYER_MAX_GOLD then
        return string.format("A bounty is %d to %d gold.", CONFIG.PLAYER_MIN_GOLD, CONFIG.PLAYER_MAX_GOLD)
    end
    local account = player:GetAccountId()
    if PlacedBy(account) >= CONFIG.PLAYER_MAX_OPEN then
        return string.format("You already have %d open bounties.", CONFIG.PLAYER_MAX_OPEN)
    end
    if player:GetCoinage() < amount * 10000 then
        return "You don't have that much gold."
    end

    local r = CharDBQuery(string.format(
        "SELECT guid, account, name, class, level, race FROM characters WHERE name = %s LIMIT 1", SqlString(name)))
    if not r then
        return "There is no character called " .. name .. "."
    end
    local targetGuid, targetAccount = r:GetUInt32(0), r:GetUInt32(1)
    if targetGuid == player:GetGUIDLow() then
        return "Putting a price on your own head? Bold, but no."
    end
    if targetAccount == account then
        return "Not on your own characters."
    end

    -- Alliance races 1,3,4,7,11; everything else Horde.
    local race = r:GetUInt32(5)
    local team = (race == 1 or race == 3 or race == 4 or race == 7 or race == 11) and 0 or 1
    local fee = math.floor(amount * CONFIG.PLAYER_FEE_PERCENT / 100)
    local now = os.time()
    local b = {
        id = nextId, kind = "player", targetGuid = targetGuid, targetName = r:GetString(2),
        targetAccount = targetAccount, targetClass = r:GetUInt32(3), targetLevel = r:GetUInt32(4),
        targetTeam = team, placerGuid = player:GetGUIDLow(), placerAccount = account,
        gold = amount - fee, marks = 0, fee = fee, streak = 0, createdAt = now,
        expiresAt = now + CONFIG.PLAYER_HOURS * 3600,
    }
    nextId = nextId + 1

    player:ModifyMoney(-amount * 10000)
    open[b.id] = b
    Insert(b)

    player:SendBroadcastMessage(string.format("%sBounty placed: %d gold on %s (fee %d gold). It lasts %d hours.|r",
        CONFIG.COLOR, b.gold, b.targetName, fee, CONFIG.PLAYER_HOURS))
    local target = GetPlayerByGUID(GetPlayerGUID(targetGuid))
    if target and target:IsInWorld() then
        RecordSighting(target)
        Herald(target, string.format("Someone wants you dead: %d gold on your head.", b.gold))
    end
    PrintInfo(string.format("[Bounty] %s placed bounty %d: %d gold (+%d fee) on %s.", player:GetName(), b.id,
        b.gold, fee, b.targetName))
    return nil
end

-- ---------------------------------------------------------
-- Who is this? Character, race, class, level, guild, faction,
-- online, and their PvP record. Cached for a minute (posters are
-- rebuilt often; this costs two small queries per target).
-- ---------------------------------------------------------

local INFO_SECONDS = 60
local infoCache = {}       -- guid -> { at, data }
local STATS_TABLE = "acore_scripts.pvp_player_stats"

local function TeamOfRace(race)
    return (race == 1 or race == 3 or race == 4 or race == 7 or race == 11) and 0 or 1
end

local function TargetInfo(guid)
    local now = os.time()
    local cached = infoCache[guid]
    local data
    if cached and now - cached.at < INFO_SECONDS then
        data = cached.data
    else
        local r = CharDBQuery(string.format([[
            SELECT c.name, c.race, c.class, c.level, c.account, IFNULL(g.name, ''), c.gender
            FROM characters c
            LEFT JOIN guild_member gm ON gm.guid = c.guid
            LEFT JOIN guild g ON g.guildid = gm.guildid
            WHERE c.guid = %u
        ]], guid))
        if not r then
            return nil
        end
        data = {
            guid = guid, name = r:GetString(0), race = r:GetUInt32(1), class = r:GetUInt32(2),
            level = r:GetUInt32(3), account = r:GetUInt32(4), guild = r:GetString(5), gender = r:GetUInt32(6),
            kills = 0, deaths = 0, streak = 0, best = 0,
        }
        data.team = TeamOfRace(data.race)
        local st = WorldDBQuery(string.format(
            "SELECT kills, deaths, current_streak, best_streak FROM %s WHERE realm_id = 1 AND character_guid = %u",
            STATS_TABLE, guid))
        if st then
            data.kills, data.deaths, data.streak, data.best = st:GetUInt32(0), st:GetUInt32(1), st:GetUInt32(2),
                st:GetUInt32(3)
        end
        infoCache[guid] = { at = now, data = data }
    end
    -- Live values for players online.
    local out = {}
    for k, v in pairs(data) do out[k] = v end
    local player = GetPlayerByGUID(GetPlayerGUID(guid))
    out.online = player ~= nil and player:IsInWorld()
    if out.online then
        out.level = player:GetLevel()
        local stats = PvpTracker.GetStats(player)
        if stats then
            out.kills = stats.kills or out.kills
            out.deaths = stats.deaths or out.deaths
            out.streak = stats.streak or out.streak
            out.best = stats.best or out.best
        end
    end
    return out
end

-- Copy the details onto a UI row.
local function AddInfo(row, guid)
    local info = TargetInfo(guid)
    if info then
        row.race, row.guild, row.online, row.gender = info.race, info.guild, info.online, info.gender
        row.level, row.class, row.team = info.level, info.class, info.team
        row.kills, row.deaths, row.pvpStreak, row.best = info.kills, info.deaths, info.streak, info.best
    end
    return row
end

-- ---------------------------------------------------------
-- Timers: expiry, lapses, sightings
-- ---------------------------------------------------------

local function CheckOpen()
    local now = os.time()
    local changed = false
    for _, b in pairs(open) do
        if b.kind == "player" and b.expiresAt and b.expiresAt <= now then
            -- Unclaimed: the bounty (the 90%) goes back to the placer.
            local r = CharDBQuery(string.format("SELECT race FROM characters WHERE guid = %u", b.placerGuid or 0))
            local race = r and r:GetUInt32(0) or 1
            local team = (race == 1 or race == 3 or race == 4 or race == 7 or race == 11) and 0 or 1
            Close(b, "expired", nil)
            if b.placerGuid then
                Mail(b.placerGuid, team, "Bounty expired: " .. b.targetName,
                    string.format("Nobody collected the bounty on %s in time. Here is your gold back, minus our fee.",
                        b.targetName), b.gold)
            end
            changed = true
        elseif b.kind == "auto" then
            -- The streak ended some other way (fall, creature, an
            -- uncounted kill): the realm's bounty lapses.
            local target = GetPlayerByGUID(GetPlayerGUID(b.targetGuid))
            if target and target:IsInWorld() then
                local stats = PvpTracker.GetStats(target)
                if stats and stats.streak < CONFIG.AUTO_MIN_STREAK then
                    Close(b, "lapsed", nil)
                    changed = true
                end
            end
        end
    end
    if changed then
        NotifyChanged()
    end
end

-- An offline target nobody has seen yet: where they logged out
-- (characters: map, zone, position, logout_time).
local function SightingFromLogout(guid)
    local r = CharDBQuery(string.format(
        "SELECT map, zone, position_x, position_y, logout_time FROM characters WHERE guid = %u", guid))
    if not r then
        return
    end
    local mapId, zoneId = r:GetUInt32(0), r:GetUInt32(1)
    local wx, wy = r:GetFloat(2), r:GetFloat(3)
    local x, y = ZoneBounds.ToMap(zoneId, mapId, wx, wy)
    local continent, cx, cy = ZoneBounds.ToContinent(mapId, wx, wy)
    local seenAt = r:GetUInt32(4)
    if zoneId == 0 or seenAt == 0 then
        return
    end
    sightings[guid] = { zoneId = zoneId, seenAt = seenAt, x = x, y = y, continent = continent, cx = cx, cy = cy }
    WorldDBExecute(string.format([[
        INSERT INTO %s (target_guid, zone_id, map_x, map_y, seen_at) VALUES (%u, %u, %s, %s, %u) AS new
        ON DUPLICATE KEY UPDATE zone_id = new.zone_id, map_x = new.map_x, map_y = new.map_y, seen_at = new.seen_at
    ]], CONFIG.SIGHTING_TABLE, guid, zoneId, FloatOrNull(x), FloatOrNull(y), seenAt))
end

local function RecordSightings()
    local seen = {}
    for _, b in pairs(open) do
        if not seen[b.targetGuid] then
            seen[b.targetGuid] = true
            local target = GetPlayerByGUID(GetPlayerGUID(b.targetGuid))
            if target and target:IsInWorld() then
                RecordSighting(target)
            elseif not sightings[b.targetGuid] or not sightings[b.targetGuid].cx then
                -- offline: last seen = where they logged out (also
                -- rebuilds the continent spot after a restart)
                SightingFromLogout(b.targetGuid)
            end
        end
    end
    NotifyChanged()
end

-- ---------------------------------------------------------
-- Events
-- ---------------------------------------------------------

PvpTracker.OnCountedKill(function(info)
    local killer, victim = info.killer, info.victim
    if not killer or not victim then
        return
    end
    -- First collect what's on the victim (their streak just ended),
    -- then the killer's own streak may earn them a price.
    Collect(killer, victim)
    if info.streakGrew then
        UpdateAuto(killer, info.killerStreak)
    end
    NotifyChanged()
end)

local function OnLogin(event, player)
    local list = OpenOn(player:GetGUIDLow())
    local gold = 0
    for _, b in ipairs(list) do
        gold = gold + b.gold
    end
    if #list > 0 then
        RecordSighting(player)          -- back on the map at once
        NotifyChanged()                 -- and the posters show it
    end
    if gold > 0 then
        Herald(player, string.format("Welcome back. There are still %d gold on your head.", gold))
    end
end

-- ---------------------------------------------------------
-- UI state (AIO): the posters, from the viewer's point of view
-- ---------------------------------------------------------

local function ZoneName(zoneId)
    local ok, name = pcall(GetAreaName, zoneId)
    return ok and type(name) == "string" and name or nil
end

local function State(viewer)
    local byTarget, order = {}, {}
    local viewerGuid, viewerAccount, viewerTeam = viewer:GetGUIDLow(), viewer:GetAccountId(), viewer:GetTeam()
    local now = os.time()
    local mine = {}
    for _, b in pairs(open) do
        local t = byTarget[b.targetGuid]
        if not t then
            local sight = sightings[b.targetGuid]
            -- The sighting is shown only once it is SIGHTING_SECONDS old
            -- or less: never more current than the last refresh.
            local target = GetPlayerByGUID(GetPlayerGUID(b.targetGuid))
            t = {
                guid = b.targetGuid, name = b.targetName, class = b.targetClass, level = b.targetLevel,
                team = b.targetTeam, gold = 0, marks = 0, streak = 0, count = 0,
                online = target ~= nil and target:IsInWorld(),
                seenZone = sight and ZoneName(sight.zoneId) or nil,
                seenAgo = sight and math.max(0, now - sight.seenAt) or nil,
                seenX = sight and sight.x or nil, seenY = sight and sight.y or nil,
                expiresIn = nil, you = b.targetGuid == viewerGuid,
                -- Can the viewer collect? Not on own account; other
                -- faction anywhere, own faction only in the Blood Zone.
                ownAccount = b.targetAccount == viewerAccount,
                sameFaction = b.targetTeam == viewerTeam,
                -- What THIS viewer would get (their own bounties and
                -- their own account's characters excluded).
                yourGold = 0, yourMarks = 0,
                -- The viewer placed (one of) the bounties on this head:
                -- someone else has to collect that one.
                yourWrit = false,
            }
            byTarget[b.targetGuid] = t
            table.insert(order, t)
        end
        t.gold = t.gold + b.gold
        t.marks = t.marks + b.marks
        t.count = t.count + 1
        if b.kind == "auto" then
            t.streak = b.streak
        end
        local ownBounty = b.placerAccount ~= nil and b.placerAccount == viewerAccount
        if not ownBounty and b.targetAccount ~= viewerAccount then
            t.yourGold = t.yourGold + b.gold
            t.yourMarks = t.yourMarks + b.marks
        end
        if ownBounty then
            t.yourWrit = true
            table.insert(mine, { id = b.id, guid = b.targetGuid, name = b.targetName, gold = b.gold, fee = b.fee,
                class = b.targetClass, level = b.targetLevel, team = b.targetTeam,
                expiresIn = math.max(0, (b.expiresAt or now) - now),
                total = (b.expiresAt or now) - b.createdAt })
        end
        if b.expiresAt then
            local left = b.expiresAt - now
            t.expiresIn = t.expiresIn and math.max(t.expiresIn, left) or left
        end
    end
    for _, t in ipairs(order) do
        t.collectable = (t.yourGold + t.yourMarks) > 0
        AddInfo(t, t.guid)
    end
    for _, m in ipairs(mine) do
        AddInfo(m, m.guid)
        local sight = sightings[m.guid]
        m.seenZone = sight and ZoneName(sight.zoneId) or nil
        m.seenAgo = sight and math.max(0, now - sight.seenAt) or nil
    end
    table.sort(order, function(a, b) return (a.gold * 10 + a.marks) > (b.gold * 10 + b.marks) end)
    local recentList = {}
    for _, r in ipairs(recent) do
        table.insert(recentList, { collector = r.collector, target = r.target, gold = r.gold, marks = r.marks,
            ago = math.max(0, now - r.at) })
    end
    return {
        posters = order,
        mine = mine,
        recent = recentList,
        rules = {
            minGold = CONFIG.PLAYER_MIN_GOLD, maxGold = CONFIG.PLAYER_MAX_GOLD,
            feePercent = CONFIG.PLAYER_FEE_PERCENT, hours = CONFIG.PLAYER_HOURS, maxOpen = CONFIG.PLAYER_MAX_OPEN,
            autoMin = CONFIG.AUTO_MIN_STREAK,
        },
    }
end

local function Push(player)
    if AIO and player and player:IsInWorld() then
        AIO.Handle(player, "BountyUI", "Update", State(player))
    end
end

local function PushAll()
    for _, p in ipairs(GetPlayersInWorld() or {}) do
        Push(p)
    end
end

table.insert(changeListeners, PushAll)

-- ---------------------------------------------------------
-- Load
-- ---------------------------------------------------------

Load()
RegisterPlayerEvent(PLAYER_EVENT_ON_LOGIN, OnLogin)

-- Logging out: "last seen" becomes exactly where they left.
local function OnLogout(event, player)
    if #OpenOn(player:GetGUIDLow()) > 0 then
        RecordSighting(player)
        -- Push a second later, when the leaving player is out of the
        -- world list (never push to a player on the way out).
        CreateLuaEvent(NotifyChanged, 1000, 1)
    end
end
RegisterPlayerEvent(PLAYER_EVENT_ON_LOGOUT, OnLogout)
CreateLuaEvent(CheckOpen, CONFIG.CHECK_SECONDS * 1000, 0)
CreateLuaEvent(RecordSightings, CONFIG.SIGHTING_SECONDS * 1000, 0)
-- Also once right after loading: .reload ale restarts the 5-minute
-- timer, and targets already online would otherwise wait for it.
CreateLuaEvent(RecordSightings, 5000, 1)

if AIO then
    local handlers = AIO.AddHandlers("BountyUI", {})

    -- The world map's hunt layer: the client asks every ~2 s while its
    -- map is open and the layer is on. Answer: every head with an
    -- open bounty except your own, with zone + spot on the zone map
    -- and continent + spot on the continent map
    -- (utilities/zone_bounds.lua), live or last seen.
    local lastTrack = {}
    local function Whereabouts(guid, name, class, level)
        local out = { name = name, class = class, level = level }
        local target = GetPlayerByGUID(GetPlayerGUID(guid))
        if CONFIG.TRACK_LIVE and target and target:IsInWorld() then
            local mapId, x, y, zoneId = target:GetMapId(), target:GetX(), target:GetY(), target:GetZoneId()
            out.live, out.online, out.ago = true, true, 0
            out.zone = ZoneName(zoneId)
            out.x, out.y = ZoneBounds.ToMap(zoneId, mapId, x, y)
            out.continent, out.cx, out.cy = ZoneBounds.ToContinent(mapId, x, y)
            out.level = target:GetLevel()
        else
            local sight = sightings[guid]
            out.online = target ~= nil and target:IsInWorld()
            out.live = false
            if sight then
                out.zone = ZoneName(sight.zoneId)
                out.x, out.y = sight.x, sight.y
                out.ago = math.max(0, os.time() - sight.seenAt)
                out.continent, out.cx, out.cy = sight.continent, sight.cx, sight.cy
            end
        end
        return out
    end

    function handlers.Track(player)
        if not player then
            return
        end
        local guid = player:GetGUIDLow()
        local now = os.clock()
        if lastTrack[guid] and now - lastTrack[guid] < CONFIG.TRACK_MIN_SECONDS then
            return
        end
        lastTrack[guid] = now
        local list, seen = {}, {}
        for _, b in pairs(open) do
            if not seen[b.targetGuid] and b.targetGuid ~= guid then
                seen[b.targetGuid] = true
                local w = Whereabouts(b.targetGuid, b.targetName, b.targetClass, b.targetLevel)
                w.gold = 0
                for _, o in ipairs(OpenOn(b.targetGuid)) do
                    w.gold = w.gold + o.gold
                end
                table.insert(list, w)
            end
        end
        table.sort(list, function(a, b) return a.gold > b.gold end)
        AIO.Handle(player, "BountyMap", "TrackResult", list)
    end
    local last = {}
    function handlers.Place(player, name, amount)
        if not player then
            return
        end
        local guid = player:GetGUIDLow()
        local now = os.clock()
        if last[guid] and now - last[guid] < 1 then
            return
        end
        last[guid] = now
        local problem = Place(player, name, amount)
        if problem then
            player:SendBroadcastMessage(CONFIG.COLOR .. "Bounty: " .. problem .. "|r")
            AIO.Handle(player, "BountyUI", "Refused", problem)
        else
            AIO.Handle(player, "BountyUI", "Placed", true)
            NotifyChanged()
        end
    end

    -- The writ's preview: who is this name? Same checks as placing.
    local lastLookup = {}
    function handlers.Lookup(player, name)
        if not player or type(name) ~= "string" then
            return
        end
        local guid = player:GetGUIDLow()
        local now = os.clock()
        if lastLookup[guid] and now - lastLookup[guid] < 0.5 then
            return
        end
        lastLookup[guid] = now
        name = name:gsub("^%s+", ""):gsub("%s+$", "")
        if not name:match("^%a+$") or #name < 2 or #name > 12 then
            AIO.Handle(player, "BountyUI", "LookupResult", { query = name, found = false, reason = "That is not a name." })
            return
        end
        local r = CharDBQuery(string.format("SELECT guid FROM characters WHERE name = %s LIMIT 1", SqlString(name)))
        if not r then
            AIO.Handle(player, "BountyUI", "LookupResult", { query = name, found = false,
                reason = "Nobody by that name walks this realm." })
            return
        end
        local info = TargetInfo(r:GetUInt32(0))
        if not info then
            return
        end
        local onHead = 0
        for _, b in ipairs(OpenOn(info.guid)) do
            onHead = onHead + b.gold
        end
        local sight = sightings[info.guid]
        AIO.Handle(player, "BountyUI", "LookupResult", {
            query = name, found = true, name = info.name, race = info.race, class = info.class, level = info.level,
            gender = info.gender,
            team = info.team, guild = info.guild, online = info.online, kills = info.kills, deaths = info.deaths,
            streak = info.streak, best = info.best, onHead = onHead,
            seenZone = sight and ZoneName(sight.zoneId) or nil,
            self = info.guid == player:GetGUIDLow(), ownAccount = info.account == player:GetAccountId(),
        })
    end

    AIO.AddOnInit(function(msg, player)
        if player then
            msg:Add("BountyUI", "Update", State(player))
        end
        return msg
    end)
    PushAll()
end

local count = 0
for _ in pairs(open) do count = count + 1 end
PrintInfo(string.format("[Bounty] Loaded: %d open bounties.", count))

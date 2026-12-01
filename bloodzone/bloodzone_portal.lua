-- =========================================================
-- BLOOD ZONE PORTAL
-- AzerothCore + ALE + AIO
--
-- A player presses "Open a portal" in the Book of Grudges
-- (addons/bloodzone_ui.lua). The server checks the rules, the
-- player channels for 5 seconds (moving, combat or death cancel
-- it; the client shows a cast bar), then pays the gold and a red
-- rift appears in front of them for 60 seconds. Only they can
-- use it; it takes them to the Blood Zone that is current AT THE
-- MOMENT THEY STEP IN, at one of that zone's arrival points:
-- their own faction's if the zone has one, else a neutral one.
--
-- Rules (CONFIG below): cost, cooldown (starts when the rift
-- opens), not in combat, not dead, not in a dungeon /
-- battleground / arena, not already in the Blood Zone, one rift
-- at a time.
--
-- Database: acore_scripts.bloodzone_arrivals (cached at load);
--           acore_world.gameobject_template 900100
--           (bloodzone/sql/bloodzone_portal_world.sql)
-- Depends on: bloodzone/bloodzone.lua (BloodZone.GetCurrent),
--             AIO (without it this file does nothing)
-- =========================================================

local CONFIG = {
    ENABLED = true,

    GO_ENTRY = 900100,            -- the rift (gameobject_template)
    COST_GOLD = 10,
    COOLDOWN_MINUTES = 5,         -- per character, from when the rift opens
    CHANNEL_SECONDS = 5,
    LIFETIME_SECONDS = 60,        -- the rift closes by itself after this
    DISTANCE = 3,                 -- yards in front of the player

    -- Moving more than this during the channel cancels it.
    MOVE_TOLERANCE = 0.5,

    ARRIVAL_TABLE = "acore_scripts.bloodzone_arrivals",
}

local AIO = nil
do
    local ok, mod = pcall(require, "AIO")
    if ok and type(mod) == "table" then
        AIO = mod
    end
end

if not CONFIG.ENABLED or not AIO then
    return
end

local BloodZone = require("bloodzone")

-- ALE event IDs (modules/mod-ale/src/LuaEngine/Hooks.h)
local GAMEOBJECT_EVENT_ON_USE = 14
local PLAYER_EVENT_ON_LOGOUT  = 4

-- SharedDefines.h
local EMOTE_STATE_SPELL_CHANNEL_OMNI = 468
local TEAM_ALLIANCE, TEAM_HORDE, TEAM_ANY = 0, 1, 2

local TICK_MS = 250

-- ---------------------------------------------------------
-- Arrival points, cached at load:
--   arrivals[zoneId][team] = { { map, x, y, z, o, name }, ... }
-- ---------------------------------------------------------

local arrivals = {}

local function LoadArrivals()
    arrivals = {}
    local count = 0
    local result = WorldDBQuery(string.format(
        "SELECT zone_id, team, map_id, x, y, z, o, name FROM %s WHERE enabled = 1", CONFIG.ARRIVAL_TABLE))
    if result then
        repeat
            local zoneId, team = result:GetUInt32(0), result:GetUInt32(1)
            arrivals[zoneId] = arrivals[zoneId] or {}
            arrivals[zoneId][team] = arrivals[zoneId][team] or {}
            table.insert(arrivals[zoneId][team], {
                map = result:GetUInt32(2),
                x = result:GetFloat(3), y = result:GetFloat(4), z = result:GetFloat(5), o = result:GetFloat(6),
                name = result:GetString(7),
            })
            count = count + 1
        until not result:NextRow()
    end
    return count
end

-- The player's own faction's points if the zone has any, else
-- the neutral ones; one at random.
local function PickArrival(zoneId, team)
    local zone = arrivals[zoneId]
    if not zone then
        return nil
    end
    local list = (zone[team] and #zone[team] > 0) and zone[team] or zone[TEAM_ANY]
    if not list or #list == 0 then
        return nil
    end
    return list[math.random(#list)]
end

-- ---------------------------------------------------------
-- State (in memory; a .reload ale or restart clears cooldowns)
-- ---------------------------------------------------------

local cooldownUntil = {}   -- guidLow -> os.time()
local channels = {}        -- guidLow -> { guid, x, y, z, map, eventId, ticks }
local rifts = {}           -- go guidLow -> { owner = guidLow, ownerGuid, expires = os.time() }
local riftOf = {}          -- player guidLow -> go guidLow
local lastRequest = {}     -- guidLow -> os.clock(), against button spam

local function Say(player, text)
    player:SendBroadcastMessage("|cffff4040[The Killing Field]|r " .. text)
end

local function CooldownLeft(guidLow)
    return math.max(0, (cooldownUntil[guidLow] or 0) - os.time())
end

-- What the client shows on the button.
local function PortalState(player)
    local guidLow = player:GetGUIDLow()
    return {
        cost = CONFIG.COST_GOLD,
        cooldown = CooldownLeft(guidLow),
        cooldownTotal = CONFIG.COOLDOWN_MINUTES * 60,
        channel = CONFIG.CHANNEL_SECONDS,
        lifetime = CONFIG.LIFETIME_SECONDS,
        open = riftOf[guidLow] ~= nil,
    }
end

local function PushState(player)
    if player and player:IsInWorld() then
        AIO.Handle(player, "BloodZonePortal", "State", PortalState(player))
    end
end

-- ---------------------------------------------------------
-- Checks before (and during) the channel
-- ---------------------------------------------------------

local function Problem(player, ignoreCooldown)
    local zone = BloodZone.GetCurrent()
    if not zone then
        return "No Blood Zone is running right now."
    end
    if player:IsDead() then
        return "The dead don't open portals."
    end
    if player:IsInCombat() then
        return "Not while you are in combat."
    end
    local map = player:GetMap()
    if map and (map:IsDungeon() or map:IsBattleground() or map:IsArena()) then
        return "Not from inside an instance or a battleground."
    end
    if player:GetZoneId() == zone.zoneId then
        return "You are already in the Killing Field."
    end
    if not PickArrival(zone.zoneId, player:GetTeam()) then
        return "This zone has no arrival point. Tell a GM."
    end
    local guidLow = player:GetGUIDLow()
    if riftOf[guidLow] then
        return "Your rift is already open."
    end
    if not ignoreCooldown then
        local left = CooldownLeft(guidLow)
        if left > 0 then
            return string.format("You can open the next portal in %d:%02d.", math.floor(left / 60), left % 60)
        end
    end
    if player:GetCoinage() < CONFIG.COST_GOLD * 10000 then
        return "A portal costs " .. CONFIG.COST_GOLD .. " gold."
    end
    return nil
end

-- ---------------------------------------------------------
-- The channel
-- ---------------------------------------------------------

local function StopChannel(guidLow, player, reason)
    local c = channels[guidLow]
    if not c then
        return
    end
    channels[guidLow] = nil
    RemoveEventById(c.eventId)
    if player and player:IsInWorld() then
        player:EmoteState(0)
        AIO.Handle(player, "BloodZonePortal", "CastStop", reason or "")
    end
end

local function OpenRift(player)
    local guidLow = player:GetGUIDLow()
    local zone = BloodZone.GetCurrent()

    -- Pay first; the cooldown starts now.
    player:ModifyMoney(-CONFIG.COST_GOLD * 10000)
    cooldownUntil[guidLow] = os.time() + CONFIG.COOLDOWN_MINUTES * 60

    local o = player:GetO()
    local x = player:GetX() + math.cos(o) * CONFIG.DISTANCE
    local y = player:GetY() + math.sin(o) * CONFIG.DISTANCE
    local z = player:GetZ()
    -- Facing the player.
    local go = player:SummonGameObject(CONFIG.GO_ENTRY, x, y, z, o + math.pi, CONFIG.LIFETIME_SECONDS)
    if not go then
        -- Template missing (world SQL not applied?): refund.
        player:ModifyMoney(CONFIG.COST_GOLD * 10000)
        cooldownUntil[guidLow] = nil
        Say(player, "The rift failed to open. Tell a GM.")
        PrintError("[BloodZonePortal] SummonGameObject failed: is gameobject_template "
            .. CONFIG.GO_ENTRY .. " in acore_world?")
        return
    end

    local goGuid = go:GetGUIDLow()
    PrintInfo(string.format("[BloodZonePortal] Rift %d opened for %s at map %d (%.1f, %.1f, %.1f).",
        goGuid, player:GetName(), player:GetMapId(), x, y, z))
    rifts[goGuid] = { owner = guidLow, ownerGuid = player:GetGUID(), expires = os.time() + CONFIG.LIFETIME_SECONDS }
    riftOf[guidLow] = goGuid

    Say(player, string.format("A rift to %s tears open. It closes in %d seconds.",
        zone and zone.name or "the Killing Field", CONFIG.LIFETIME_SECONDS))
end

local function Tick(eventId, delay, repeats)
    local now = os.time()
    for guidLow, c in pairs(channels) do
        if c.eventId == eventId then
            local player = GetPlayerByGUID(c.guid)
            if not player or not player:IsInWorld() then
                channels[guidLow] = nil
                RemoveEventById(eventId)
                return
            end

            local dx, dy, dz = player:GetX() - c.x, player:GetY() - c.y, player:GetZ() - c.z
            local moved = (dx * dx + dy * dy + dz * dz) > CONFIG.MOVE_TOLERANCE * CONFIG.MOVE_TOLERANCE
            local problem = nil
            if moved or player:GetMapId() ~= c.map then
                problem = "Moving breaks the channel."
            else
                problem = Problem(player, true)
            end
            if problem then
                StopChannel(guidLow, player, "Interrupted")
                Say(player, problem)
                AIO.Handle(player, "BloodZonePortal", "Refused", problem)
                return
            end

            c.ticks = c.ticks + 1
            if c.ticks * TICK_MS >= CONFIG.CHANNEL_SECONDS * 1000 then
                StopChannel(guidLow, player, "done")
                OpenRift(player)
                PushState(player)
            end
            return
        end
    end
end

local function StartChannel(player)
    local guidLow = player:GetGUIDLow()
    if channels[guidLow] then
        return
    end
    local eventId = CreateLuaEvent(Tick, TICK_MS, 0)
    channels[guidLow] = {
        guid = player:GetGUID(),
        x = player:GetX(), y = player:GetY(), z = player:GetZ(),
        map = player:GetMapId(),
        eventId = eventId,
        ticks = 0,
    }
    player:EmoteState(EMOTE_STATE_SPELL_CHANNEL_OMNI)
    AIO.Handle(player, "BloodZonePortal", "CastStart", CONFIG.CHANNEL_SECONDS, "Opening a rift")
end

-- ---------------------------------------------------------
-- Messages from the client (untrusted: no arguments are used)
-- ---------------------------------------------------------

local handlers = AIO.AddHandlers("BloodZonePortal", {})

-- The client asks for its portal state when it has none (the portal
-- buttons show the price only once it has arrived). At most every 2 s.
local lastRefresh = {}
function handlers.Refresh(player)
    if not player then
        return
    end
    local guidLow = player:GetGUIDLow()
    local now = os.clock()
    if lastRefresh[guidLow] and now - lastRefresh[guidLow] < 2 then
        return
    end
    lastRefresh[guidLow] = now
    PushState(player)
end

function handlers.Open(player)
    if not player then
        return
    end
    local guidLow = player:GetGUIDLow()

    -- At most one request per second.
    local now = os.clock()
    if lastRequest[guidLow] and now - lastRequest[guidLow] < 1 then
        return
    end
    lastRequest[guidLow] = now

    if channels[guidLow] then
        return
    end
    local problem = Problem(player, false)
    PrintInfo(string.format("[BloodZonePortal] %s (zone %d) asked for a portal: %s",
        player:GetName(), player:GetZoneId(), problem or "channel started"))
    if problem then
        Say(player, problem)
        -- Shown like the game's own errors (red, centre of the screen).
        AIO.Handle(player, "BloodZonePortal", "Refused", problem)
        PushState(player)
        return
    end
    StartChannel(player)
end

function handlers.Cancel(player)
    if player then
        StopChannel(player:GetGUIDLow(), player, "Cancelled")
    end
end

-- ---------------------------------------------------------
-- Stepping into the rift
-- ---------------------------------------------------------

local function OnRiftUse(event, go, player)
    local goGuid = go:GetGUIDLow()
    local rift = rifts[goGuid]
    if not rift or not player then
        return true
    end
    if rift.owner ~= player:GetGUIDLow() then
        Say(player, "This rift answers only to the one who tore it open.")
        return true
    end

    -- The Blood Zone that is current NOW.
    local zone = BloodZone.GetCurrent()
    if not zone then
        Say(player, "The Killing Field has gone quiet. The rift leads nowhere.")
        return true
    end
    if player:IsInCombat() then
        Say(player, "Not while you are in combat.")
        return true
    end
    local point = PickArrival(zone.zoneId, player:GetTeam())
    if not point then
        Say(player, "This zone has no arrival point. Tell a GM.")
        return true
    end

    rifts[goGuid] = nil
    riftOf[rift.owner] = nil
    go:Despawn()

    -- Tell the client BEFORE the teleport: during a teleport the
    -- player is not "in world" and PushState would skip them, so the
    -- button kept saying "Rift is open".
    PushState(player)
    Say(player, "Welcome to " .. zone.name .. ". Try not to die.")
    player:Teleport(point.map, point.x, point.y, point.z, point.o)
    PrintInfo(string.format("[BloodZonePortal] %s went through to %s (%s).", player:GetName(), zone.name, point.name))
    return true
end

-- Forget rifts that closed by themselves (their lifetime ran out).
local function Cleanup()
    local now = os.time()
    for goGuid, rift in pairs(rifts) do
        if rift.expires <= now then
            rifts[goGuid] = nil
            if riftOf[rift.owner] == goGuid then
                riftOf[rift.owner] = nil
                local player = GetPlayerByGUID(rift.ownerGuid)
                if player then
                    PushState(player)
                end
            end
        end
    end
end

local function OnLogout(event, player)
    local guidLow = player:GetGUIDLow()
    local c = channels[guidLow]
    if c then
        channels[guidLow] = nil
        RemoveEventById(c.eventId)
    end
    -- The core removes the player's summoned objects at logout.
    if riftOf[guidLow] then
        rifts[riftOf[guidLow]] = nil
        riftOf[guidLow] = nil
    end
end

-- ---------------------------------------------------------
-- Load
-- ---------------------------------------------------------

local count = LoadArrivals()

RegisterGameObjectEvent(CONFIG.GO_ENTRY, GAMEOBJECT_EVENT_ON_USE, OnRiftUse)
RegisterPlayerEvent(PLAYER_EVENT_ON_LOGOUT, OnLogout)
CreateLuaEvent(Cleanup, 5000, 0)

AIO.AddOnInit(function(msg, player)
    if player then
        msg:Add("BloodZonePortal", "State", PortalState(player))
    end
    return msg
end)

for _, player in ipairs(GetPlayersInWorld() or {}) do
    PushState(player)
end

PrintInfo(string.format("[BloodZonePortal] Loaded: %d arrival points.", count))

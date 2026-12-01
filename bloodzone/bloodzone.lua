-- =========================================================
-- BLOOD ZONE
-- AzerothCore + ALE
--
-- One open-world zone at a time is the Blood Zone for
-- DURATION_MINUTES. Inside it, counted PvP kills give
-- XP_MULTIPLIER times the XP/honor (via pvp_xp.lua). Then the
-- next zone is picked at random (never the same one twice in
-- a row, unless only one zone is enabled).
--
-- While a zone is active:
--   * its game event (acore_world.game_event, world_event 5)
--     is running, so its decorations are spawned
--   * its weather is forced and re-applied every
--     WEATHER_REFRESH_MINUTES (the core changes weather every
--     10 minutes)
--   * players entering it get a message in the middle of the
--     screen ("Blood Zone: <zone> - N minutes left ..."), and
--     another one when they leave (MESSAGE_STYLE)
--   * players inside it have a buff (BUFF_SPELL, "Reported
--     Kills") whose timer shows the time left and whose stack
--     number shows their counted kills in this Blood Zone
--   * everyone online gets announcements: start, REMAINING_AT
--     minutes left, end
--   * when it ends, the top 3 killers and everyone else with
--     enough kills get rewards (bloodzone_rewards): gold and
--     items by mail from their faction's herald, honor directly
--     (or at the next login if offline); the top 3 are announced
--   * players with the AIO_Client addon see the Blood Zone
--     frame (zone, timer, their kills, top killer); see
--     addons/bloodzone_ui.lua
--
-- The running zone and its end time are stored, so a restart
-- or .reload ale continues it.
--
-- Commands:
--   .bloodzone            status (every player)
--   .bloodzone next       GM: end the current zone now, start the next
--   .bloodzone set <id>   GM: start the zone with that zone id now
--
-- Database: acore_scripts (bloodzone_zones, bloodzone_state,
--           bloodzone_messages, bloodzone_rewards,
--           bloodzone_standings, bloodzone_reward_log,
--           bloodzone_pending_honor); acore_world game_event 200+
-- Depends on: utilities/chat_utils.lua, pvp/pvp_xp.lua,
--             pvp/pvp_tracker.lua
-- =========================================================

local ChatUtils = require("chat_utils")
-- Reward pop-ups for players with AIO (optional; chat otherwise).
local okToast, Toast = pcall(require, "chaos_toast")
local PvpXp = require("pvp_xp")
local PvpTracker = require("pvp_tracker")

-- AIO is optional: with it, players who have the AIO_Client
-- addon also get the Blood Zone frame (addons/bloodzone_ui.lua).
local AIO = nil
do
    local ok, mod = pcall(require, "AIO")
    if ok and type(mod) == "table" then
        AIO = mod
    end
end

local CONFIG = {
    ENABLED = true,
    REALM_ID = 1,

    DURATION_MINUTES = 120,
    XP_MULTIPLIER = 2,
    WEATHER_REFRESH_MINUTES = 5,

    -- Minutes left at which "remaining" is announced.
    REMAINING_AT = { 30, 10 },

    ANNOUNCE_COLOR = "|cffff4040",

    -- Messages on entering / leaving the zone ({zone}, {minutes}).
    -- Colour codes work: |cffRRGGBB ... |r
    -- "\n" starts a new line.
    ENTER_TEXT = "Blood Zone: {zone}\n{minutes} minutes left\nDouble experience and honor\nFree for all: everyone is your enemy",
    LEAVE_TEXT = "You leave the Blood Zone",

    -- How those messages are shown:
    --   "boss"   = big orange text in the middle of the screen
    --              (the client's boss-emote frame) + a chat line
    --              from MESSAGE_SENDER
    --   "center" = the smaller yellow centre text (area message)
    MESSAGE_STYLE = "boss",
    MESSAGE_SENDER = "The Chaos Herald",

    -- Colour of those messages (|cffRRGGBB). Overrides the
    -- frame's own gold. "" = keep the game's colour.
    MESSAGE_COLOR = "|cffa335ee",

    -- Buff shown to players inside the Blood Zone: its timer is
    -- the time left, its stack number the player's counted
    -- kills there. 61127 "Reported Kills" (tooltip: "Kills
    -- reported during this sortie.") is a dummy aura with no
    -- effect, stacks to 99, shown as a buff. 0 = no buff.
    BUFF_SPELL = 61127,

    -- Free-for-all inside the Blood Zone (meant for a PvP realm,
    -- GameType = 1: everywhere else it's faction against faction).
    -- Everyone in the zone gets the FFA flag, except in
    -- bloodzone_safe_areas and for GMs. After leaving, the flag stays
    -- FFA_LEAVE_SECONDS (like the core's FFAPvPTimer), unless the
    -- player changes map or enters a city / sanctuary.
    FFA_IN_ZONE = true,
    FFA_LEAVE_SECONDS = 30,

    -- Who may use ".bloodzone next" and ".bloodzone set"
    -- (account security level: 1 moderator, 2 GM, 3 admin).
    -- The status command is open to everyone.
    GM_MIN_RANK = 2,

    -- Rewards when a zone ends (amounts: bloodzone_rewards).
    REWARDS_ENABLED = true,
    MAIL_STATIONERY = 41,          -- MAIL_STATIONERY_DEFAULT (Mail.h)
    MAIL_SUBJECT = "Blood Zone: {zone} - {place}",
    MAIL_TEXT = "{player},\n\nyou finished {place} in the Blood Zone in {zone} with {kills} kills. "
        .. "Here is your share of the spoils.\n\n{honorNote}\n\nSee you at the next one. Try to survive it.",
    HONOR_NOTE_ONLINE = "{honor} honor has already been added.",
    HONOR_NOTE_OFFLINE = "{honor} honor will be added when you next log in.",
    RESULTS_TEXT = "Blood Zone {zone} results: {results}",

    -- How many standings rows players see in the UI.
    STANDINGS_SHOWN = 5,

    ZONE_TABLE = "acore_scripts.bloodzone_zones",
    STATE_TABLE = "acore_scripts.bloodzone_state",
    MESSAGE_TABLE = "acore_scripts.bloodzone_messages",
    REWARD_TABLE = "acore_scripts.bloodzone_rewards",
    SAFE_AREA_TABLE = "acore_scripts.bloodzone_safe_areas",
    STANDINGS_TABLE = "acore_scripts.bloodzone_standings",
    REWARD_LOG_TABLE = "acore_scripts.bloodzone_reward_log",
    PENDING_HONOR_TABLE = "acore_scripts.bloodzone_pending_honor",
}

-- ALE event IDs (modules/mod-ale/src/LuaEngine/Hooks.h)
local PLAYER_EVENT_ON_LOGIN       = 3
local PLAYER_EVENT_ON_LOGOUT      = 4
local PLAYER_EVENT_ON_UPDATE_ZONE = 27
local PLAYER_EVENT_ON_COMMAND     = 42
local PLAYER_EVENT_ON_RESURRECT   = 36
local PLAYER_EVENT_ON_FFAPVP_CHANGE = 46
local PLAYER_EVENT_ON_UPDATE_AREA   = 47

local TICK_MS = 60000

-- ---------------------------------------------------------
-- Cached data
-- ---------------------------------------------------------

local zones = {}            -- zoneId -> row
local zoneOrder = {}        -- list of zone ids (stable order)
local messages = { start = {}, remaining = {}, ["end"] = {} }

local current = nil         -- row of the running zone
local endsAt = 0            -- unix time
local announced = {}        -- minutes-left values already announced
local ticks = 0

-- Last known zone per online player (guidLow -> zoneId), to
-- tell entering the Blood Zone from moving inside it.
local playerZone = {}

-- Counted kills per player in the running Blood Zone
-- (guidLow -> count). Reset when a new zone starts; kept when
-- a player leaves and comes back.
local zoneKills = {}
local zoneKillNames = {}    -- guidLow -> character name
local zoneKillTeams = {}    -- guidLow -> TeamId (for the herald on reward mail)
local zoneKillTimes = {}    -- guidLow -> unix time of the last kill (ties)

local rewardsByPlace = {}   -- place (0-3) -> reward row

-- ---------------------------------------------------------
-- Loading
-- ---------------------------------------------------------

local function LoadZones()

    zones, zoneOrder = {}, {}

    local result = WorldDBQuery(string.format([[
        SELECT zone_id, name, map_id, game_event_id, weather_type, weather_grade, weight, map_art,
               map_x, map_y, icon
        FROM %s WHERE enabled = 1 ORDER BY zone_id
    ]], CONFIG.ZONE_TABLE))

    if result then
        repeat
            local row = {
                zoneId = result:GetUInt32(0),
                name = result:GetString(1),
                mapId = result:GetUInt32(2),
                eventId = result:GetUInt32(3),
                weatherType = result:GetUInt32(4),
                weatherGrade = result:GetFloat(5),
                weight = result:GetUInt32(6),
                mapArt = result:GetString(7),     -- UI banner (WorldMapArea.dbc name)
                -- world map marker (0-1 on the continent map); DECIMAL
                -- columns are read as text to avoid a type mismatch
                mapX = tonumber(result:GetString(8)) or 0,
                mapY = tonumber(result:GetString(9)) or 0,
                icon = result:GetString(10),      -- UI icon (SpellIcon.dbc path)
            }
            zones[row.zoneId] = row
            table.insert(zoneOrder, row.zoneId)
        until not result:NextRow()
    end
end

local function LoadMessages()

    local result = WorldDBQuery(string.format(
        "SELECT type, message FROM %s WHERE enabled = 1", CONFIG.MESSAGE_TABLE))

    if result then
        repeat
            local list = messages[result:GetString(0)]
            if list then
                table.insert(list, result:GetString(1))
            end
        until not result:NextRow()
    end
end

local function LoadRewards()

    rewardsByPlace = {}

    local result = WorldDBQuery(string.format([[
        SELECT place, min_kills, gold, honor, item1_entry, item1_count, item2_entry, item2_count
        FROM %s WHERE enabled = 1
    ]], CONFIG.REWARD_TABLE))

    if result then
        repeat
            local items = {}
            for col = 4, 6, 2 do
                local entry, count = result:GetUInt32(col), result:GetUInt32(col + 1)
                if entry > 0 and count > 0 then
                    table.insert(items, { entry = entry, count = count })
                end
            end
            rewardsByPlace[result:GetUInt32(0)] = {
                place = result:GetUInt32(0),
                minKills = result:GetUInt32(1),
                gold = result:GetUInt32(2),
                honor = result:GetUInt32(3),
                items = items,
            }
        until not result:NextRow()
    end
end

-- Kill counts of the running zone, after a restart or reload.
local function LoadStandings(runId)

    zoneKills, zoneKillNames, zoneKillTeams, zoneKillTimes = {}, {}, {}, {}

    local result = WorldDBQuery(string.format([[
        SELECT character_guid, character_name, team_id, kills, last_kill_at
        FROM %s WHERE realm_id = %u AND run_id = %u
    ]], CONFIG.STANDINGS_TABLE, CONFIG.REALM_ID, runId))

    if result then
        repeat
            local guid = result:GetUInt32(0)
            zoneKillNames[guid] = result:GetString(1)
            zoneKillTeams[guid] = result:GetUInt32(2)
            zoneKills[guid] = result:GetUInt32(3)
            zoneKillTimes[guid] = result:GetUInt32(4)
        until not result:NextRow()
    end
end

local function SaveStanding(guid)
    WorldDBExecute(string.format([[
        INSERT INTO %s (realm_id, run_id, character_guid, character_name, team_id, kills, last_kill_at)
        VALUES (%u, %u, %u, '%s', %u, %u, %u) AS new
        ON DUPLICATE KEY UPDATE kills = new.kills, last_kill_at = new.last_kill_at,
            character_name = new.character_name
    ]], CONFIG.STANDINGS_TABLE, CONFIG.REALM_ID, endsAt, guid,
        (zoneKillNames[guid] or ""):gsub("'", "''"), zoneKillTeams[guid] or 0,
        zoneKills[guid] or 0, zoneKillTimes[guid] or 0))
end

-- Returns zoneId, endsAt of the stored zone, or nil.
local function LoadState()

    local result = WorldDBQuery(string.format(
        "SELECT zone_id, ends_at FROM %s WHERE realm_id = %u",
        CONFIG.STATE_TABLE, CONFIG.REALM_ID))

    if not result then
        return nil
    end

    return result:GetUInt32(0), result:GetUInt32(1)
end

local function SaveState()
    WorldDBExecute(string.format([[
        INSERT INTO %s (realm_id, zone_id, ends_at) VALUES (%u, %u, %u) AS new
        ON DUPLICATE KEY UPDATE zone_id = new.zone_id, ends_at = new.ends_at
    ]], CONFIG.STATE_TABLE, CONFIG.REALM_ID, current.zoneId, endsAt))
end

-- ---------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------

local function MinutesLeft()
    return math.max(0, math.ceil((endsAt - os.time()) / 60))
end

local function Announce(msgType, zone, minutes)

    local list = messages[msgType]
    if #list == 0 then
        return
    end

    local text = ChatUtils.FillPlaceholders(list[math.random(#list)], {
        zone = zone.name,
        minutes = minutes,
    })

    ChatUtils.SendToAll(CONFIG.ANNOUNCE_COLOR .. text .. "|r")
end

local function ApplyWeather(zone)
    local map = GetMapById(zone.mapId)
    if map then
        map:SetWeather(zone.zoneId, zone.weatherType, zone.weatherGrade)
    end
end

local function ClearWeather(zone)
    local map = GetMapById(zone.mapId)
    if map then
        map:SetWeather(zone.zoneId, 0, 0)
    end
end

-- One entering/leaving message, in the configured style and
-- colour.
local function SendZoneMessage(player, text)
    -- Colour each line on its own, so the colour survives the
    -- line breaks.
    if CONFIG.MESSAGE_COLOR ~= "" then
        text = CONFIG.MESSAGE_COLOR .. text:gsub("\n", "|r\n" .. CONFIG.MESSAGE_COLOR) .. "|r"
    end

    if CONFIG.MESSAGE_STYLE == "boss" then
        ChatUtils.BossWhisper(player, CONFIG.MESSAGE_SENDER, text)
    else
        player:SendAreaTriggerMessage(text)
    end
end

-- The "you are in the Blood Zone" message.
local function SendEnterMessage(player)
    SendZoneMessage(player, ChatUtils.FillPlaceholders(CONFIG.ENTER_TEXT, {
        zone = current.name,
        minutes = MinutesLeft(),
    }))
end

-- ---------------------------------------------------------
-- The AIO frame (only if AIO is installed)
-- ---------------------------------------------------------

-- Everyone with kills in the running zone, best first. Ties:
-- whoever reached the count first (earlier last kill) wins.
local function Ranking()
    local list = {}
    for guid, kills in pairs(zoneKills) do
        if kills > 0 then
            table.insert(list, {
                guid = guid,
                name = zoneKillNames[guid] or "?",
                team = zoneKillTeams[guid] or 0,
                kills = kills,
                lastAt = zoneKillTimes[guid] or 0,
            })
        end
    end
    table.sort(list, function(a, b)
        if a.kills ~= b.kills then
            return a.kills > b.kills
        end
        if a.lastAt ~= b.lastAt then
            return a.lastAt < b.lastAt
        end
        return a.guid < b.guid
    end)
    return list
end

-- Highest kill count in the running zone: name, kills (or nil, 0).
local function TopKiller()
    local first = Ranking()[1]
    if not first then
        return nil, 0
    end
    return first.name, first.kills
end

local PLACE_NAMES = { [1] = "1st place", [2] = "2nd place", [3] = "3rd place", [0] = "participation" }

-- Which reward row a ranking position earns (or nil).
local function RewardFor(position, kills)
    local placeReward = rewardsByPlace[position]
    if position <= 3 and placeReward and kills >= placeReward.minKills then
        return placeReward
    end
    local part = rewardsByPlace[0]
    if part and kills >= part.minKills then
        return part
    end
    return nil
end

-- What one player's frame should show.
local function UiState(player)

    if not current then
        return { zone = false }
    end

    local topName, topKills = TopKiller()

    -- Standings (top N) and the player's own position.
    local ranking = Ranking()
    local myGuid = player:GetGUIDLow()
    local standings, myPlace, myReward = {}, nil, nil
    for i, r in ipairs(ranking) do
        if i <= CONFIG.STANDINGS_SHOWN then
            table.insert(standings, { name = r.name, kills = r.kills, you = (r.guid == myGuid) })
        end
        if r.guid == myGuid then
            myPlace = i
            local reward = RewardFor(i, r.kills)
            myReward = reward and reward.place or nil
        end
    end

    -- What every place earns, for the Rewards list.
    local rewardList = {}
    for _, place in ipairs({ 1, 2, 3, 0 }) do
        local r = rewardsByPlace[place]
        if r then
            table.insert(rewardList, {
                place = place, minKills = r.minKills, gold = r.gold, honor = r.honor, items = r.items,
            })
        end
    end

    return {
        zone = current.name,
        mapArt = current.mapArt ~= "" and current.mapArt or nil,
        mapId = current.mapId,
        mapX = current.mapX,
        mapY = current.mapY,
        icon = current.icon ~= "" and current.icon or nil,
        left = math.max(0, endsAt - os.time()),
        duration = CONFIG.DURATION_MINUTES * 60,
        inZone = player:GetZoneId() == current.zoneId,
        kills = zoneKills[player:GetGUIDLow()] or 0,
        top = topName,
        topKills = topKills,
        bonusText = string.format("x%s experience and honor%s", tostring(CONFIG.XP_MULTIPLIER),
            CONFIG.FFA_IN_ZONE and ", free for all" or ""),
        standings = standings,
        myPlace = myPlace,
        myReward = myReward,
        rewards = rewardList,
        rewardsEnabled = CONFIG.REWARDS_ENABLED,
    }
end

local function PushUi(player)
    if AIO and player and player:IsInWorld() then
        AIO.Handle(player, "BloodZoneUI", "Update", UiState(player))
    end
end

local function PushUiAll()
    if not AIO then
        return
    end
    for _, player in ipairs(GetPlayersInWorld() or {}) do
        PushUi(player)
    end
end

-- ---------------------------------------------------------
-- The Blood Zone buff (timer + kill count)
-- ---------------------------------------------------------

local function ApplyBuff(player)

    if CONFIG.BUFF_SPELL == 0 or not current or not player:IsInWorld() then
        return
    end

    if player:GetZoneId() ~= current.zoneId then
        return
    end

    local aura = player:GetAura(CONFIG.BUFF_SPELL) or player:AddAura(CONFIG.BUFF_SPELL, player)
    if not aura then
        return
    end

    local ms = math.max(1, endsAt - os.time()) * 1000
    aura:SetMaxDuration(ms)
    aura:SetDuration(ms)

    -- The client shows the number only from 2 up.
    local kills = zoneKills[player:GetGUIDLow()] or 0
    aura:SetStackAmount(math.max(1, math.min(kills, 99)))
end

local function RemoveBuff(player)
    if CONFIG.BUFF_SPELL ~= 0 and player:HasAura(CONFIG.BUFF_SPELL) then
        player:RemoveAura(CONFIG.BUFF_SPELL)
    end
end

-- Players already standing in a zone when it becomes the
-- Blood Zone get the message and the buff too.
local function SendEnterMessageToZone(zone)
    for _, player in ipairs(GetPlayersInWorld() or {}) do
        if player:IsInWorld() and player:GetZoneId() == zone.zoneId then
            SendEnterMessage(player)
            ApplyBuff(player)
        end
    end
end

-- Buff on exactly the players in the current zone (after
-- .reload ale, when nobody's zone changes).
local function SyncBuffAll()
    for _, player in ipairs(GetPlayersInWorld() or {}) do
        if player:IsInWorld() then
            if current and player:GetZoneId() == current.zoneId then
                ApplyBuff(player)
            else
                RemoveBuff(player)
            end
        end
    end
end

local function RemoveBuffFromAll()
    for _, player in ipairs(GetPlayersInWorld() or {}) do
        if player:IsInWorld() then
            RemoveBuff(player)
        end
    end
end

-- Weighted random pick, skipping excludeId if possible.
local function PickNext(excludeId)

    local total, pool = 0, {}
    for _, id in ipairs(zoneOrder) do
        local z = zones[id]
        if z.weight > 0 and (id ~= excludeId or #zoneOrder == 1) then
            total = total + z.weight
            table.insert(pool, z)
        end
    end

    if total == 0 then
        return nil
    end

    local roll = math.random(total)
    for _, z in ipairs(pool) do
        roll = roll - z.weight
        if roll <= 0 then
            return z
        end
    end

    return pool[#pool]
end

-- ---------------------------------------------------------
-- Starting and ending a zone
-- ---------------------------------------------------------

-- ---------------------------------------------------------
-- Free-for-all inside the Blood Zone
-- The core removes the FFA flag on every area change (the realm
-- isn't FFA); PLAYER_EVENT_ON_FFAPVP_CHANGE / _ON_UPDATE_AREA put
-- it back while the player is inside. Unit:SetFFA sets only the
-- flag (no core update), so this can't loop.
-- ---------------------------------------------------------

-- Capitals and sanctuaries (AreaTable.dbc zones with
-- AREA_FLAG_CAPITAL 0x100 or AREA_FLAG_SANCTUARY 0x800): the
-- leaving grace never puts the flag back there.
local NO_PVP_ZONES = {
    [1497] = true, [1519] = true, [1537] = true, [1637] = true, [1638] = true,
    [1657] = true, [3487] = true, [3557] = true, [3703] = true, [4395] = true,
}

local safeAreas = {}        -- areaId -> true
local ffaLeaving = {}       -- guidLow -> { guid, at, map }
local ffaGiven = {}         -- guidLow -> true: we set their FFA flag

local function LoadSafeAreas()
    safeAreas = {}
    local r = WorldDBQuery(string.format("SELECT area_id FROM %s WHERE enabled = 1", CONFIG.SAFE_AREA_TABLE))
    if r then
        repeat
            safeAreas[r:GetUInt32(0)] = true
        until not r:NextRow()
    end
end

local function InFfaZone(player)
    return CONFIG.FFA_IN_ZONE and current ~= nil and player:GetZoneId() == current.zoneId
        and not safeAreas[player:GetAreaId()] and not player:IsGM()
end

-- true when the player should be FFA right now.
local function FfaWanted(player)
    if InFfaZone(player) then
        return true
    end
    local leaving = ffaLeaving[player:GetGUIDLow()]
    if not leaving then
        return false
    end
    if os.time() >= leaving.at or player:GetMapId() ~= leaving.map
        or NO_PVP_ZONES[player:GetZoneId()] or safeAreas[player:GetAreaId()] or player:IsGM() then
        ffaLeaving[player:GetGUIDLow()] = nil
        return false
    end
    return true
end

local function SyncFfa(player)
    if not CONFIG.FFA_IN_ZONE or not player or not player:IsInWorld() then
        return
    end
    local guidLow = player:GetGUIDLow()
    local wanted = FfaWanted(player)
    if wanted then
        if not player:IsFFAPvP() then
            player:SetFFA(true)
        end
        ffaGiven[guidLow] = true
    elseif ffaGiven[guidLow] then
        -- Only take away a flag we gave: the core's own FFA areas
        -- (e.g. Gurubashi Arena) manage theirs.
        ffaGiven[guidLow] = nil
        if player:IsFFAPvP() then
            player:SetFFA(false)
        end
    end
end

local function StartLeaving(player)
    if CONFIG.FFA_IN_ZONE and player:IsFFAPvP() then
        ffaLeaving[player:GetGUIDLow()] = {
            guid = player:GetGUID(), at = os.time() + CONFIG.FFA_LEAVE_SECONDS, map = player:GetMapId(),
        }
    end
end

local function OnFfaChange(event, player, hasFfa)
    if not hasFfa and player and FfaWanted(player) then
        player:SetFFA(true)
        ffaGiven[player:GetGUIDLow()] = true
    end
end

local function OnUpdateArea(event, player, oldArea, newArea)
    if player then
        SyncFfa(player)
    end
end

-- Every 5 s: end the leaving graces that ran out.
local function FfaTick()
    local now = os.time()
    for guidLow, leaving in pairs(ffaLeaving) do
        if now >= leaving.at then
            ffaLeaving[guidLow] = nil
            local player = GetPlayerByGUID(leaving.guid)
            if player and player:IsInWorld() and not InFfaZone(player) and ffaGiven[guidLow] then
                ffaGiven[guidLow] = nil
                if player:IsFFAPvP() then
                    player:SetFFA(false)
                end
                player:SendBroadcastMessage(CONFIG.ANNOUNCE_COLOR .. "You are no longer free for all.|r")
            end
        end
    end
end

-- After a zone switch or load: FFA on exactly the players inside.
local function SyncFfaAll(previousZoneId)
    if not CONFIG.FFA_IN_ZONE then
        return
    end
    for _, player in ipairs(GetPlayersInWorld() or {}) do
        if player:IsInWorld() then
            if previousZoneId and player:GetZoneId() == previousZoneId and not InFfaZone(player) then
                StartLeaving(player)
            else
                SyncFfa(player)
            end
        end
    end
end

local function Activate(zone)

    -- Starting an event that is already active would spawn its
    -- decorations twice.
    if not IsGameEventActive(zone.eventId) then
        StartGameEvent(zone.eventId, true)
    end

    -- endsAt is set before every Activate (StartZone and the
    -- restore at load).
    PvpXp.SetZoneMultiplier(zone.zoneId, CONFIG.XP_MULTIPLIER, "Blood Zone", zone.name, endsAt)
    ApplyWeather(zone)
end

local function Deactivate(zone)

    if IsGameEventActive(zone.eventId) then
        StopGameEvent(zone.eventId, true)
    end

    PvpXp.ClearZoneMultiplier(zone.zoneId)
    ClearWeather(zone)
end

-- ---------------------------------------------------------
-- Rewards when a zone ends
-- ---------------------------------------------------------

local function Fill(text, values)
    return ChatUtils.FillPlaceholders(text, values)
end

local function GiveReward(zone, position, entry, reward)

    local placeName = PLACE_NAMES[reward.place]
    local player = GetPlayerByGUID(GetPlayerGUID(entry.guid))
    local online = player and player:IsInWorld()

    -- Honor: now if online, otherwise at the next login.
    if reward.honor > 0 then
        if online then
            player:ModifyHonorPoints(reward.honor)
        else
            WorldDBExecute(string.format([[
                INSERT INTO %s (realm_id, character_guid, honor) VALUES (%u, %u, %u) AS new
                ON DUPLICATE KEY UPDATE honor = %s.honor + new.honor
            ]], CONFIG.PENDING_HONOR_TABLE, CONFIG.REALM_ID, entry.guid, reward.honor, CONFIG.PENDING_HONOR_TABLE))
            -- (the stored honor must be qualified: next to the "new" row
            -- alias a bare honor is ambiguous, errno 1052)
        end
    end

    -- Gold and items: one letter from the faction's herald.
    local herald = ChatUtils.GetHeraldForTeam(entry.team)
    local values = {
        player = entry.name, zone = zone.name, place = placeName, kills = entry.kills,
        honor = reward.honor,
    }
    values.honorNote = reward.honor > 0
        and Fill(online and CONFIG.HONOR_NOTE_ONLINE or CONFIG.HONOR_NOTE_OFFLINE, values) or ""

    local args = {
        Fill(CONFIG.MAIL_SUBJECT, values),
        Fill(CONFIG.MAIL_TEXT, values),
        entry.guid,
        herald and herald.guidLow or 0,
        CONFIG.MAIL_STATIONERY,
        0,                                  -- delay
        reward.gold * 10000,                -- copper
        0,                                  -- cash on delivery
    }
    local itemText = {}
    for _, item in ipairs(reward.items) do
        table.insert(args, item.entry)
        table.insert(args, item.count)
        table.insert(itemText, item.entry .. ":" .. item.count)
    end
    SendMail(unpack(args))

    WorldDBExecute(string.format([[
        INSERT INTO %s (realm_id, run_id, zone_id, character_guid, character_name, place, kills, gold, honor, items)
        VALUES (%u, %u, %u, %u, '%s', %u, %u, %u, %u, '%s')
    ]], CONFIG.REWARD_LOG_TABLE, CONFIG.REALM_ID, endsAt, zone.zoneId, entry.guid,
        entry.name:gsub("'", "''"), reward.place, entry.kills, reward.gold, reward.honor,
        table.concat(itemText, ",")))

    if online then
        -- A reward toast (with AIO), else the chat line.
        local rewards = {}
        if reward.gold > 0 then table.insert(rewards, { kind = "gold", amount = reward.gold }) end
        if reward.honor > 0 then table.insert(rewards, { kind = "honor", amount = reward.honor }) end
        for _, item in ipairs(reward.items) do
            table.insert(rewards, { kind = "item", entry = item.entry, count = item.count })
        end
        local toasted = okToast and Toast.Send(player, {
            kicker = "THE KILLING FIELD",
            title = reward.place > 0 and (placeName:gsub("^%l", string.upper) .. " in " .. zone.name)
                or (entry.kills .. " kills in " .. zone.name),
            icon = (zone.icon and zone.icon ~= "") and zone.icon or "Interface\\Icons\\Spell_Deathknight_BloodPresence",
            rewards = rewards,
            section = "bloodzone", page = 3,
        })
        if not toasted then
            player:SendBroadcastMessage(CONFIG.ANNOUNCE_COLOR .. Fill(
                "Blood Zone {zone}: you finished {place} with {kills} kills. Check your mailbox.", values) .. "|r")
        end
    end
end

-- Other scripts can listen for a zone's final ranking
-- (BloodZone.OnResults, at the end of this file).
local resultListeners = {}

local function NotifyResults(zone, ranking)
    for _, listener in ipairs(resultListeners) do
        local ok, err = pcall(listener, zone, ranking)
        if not ok then
            PrintError("[BloodZone] results listener failed: " .. tostring(err))
        end
    end
end

local function DistributeRewards(zone)

    local ranking = Ranking()
    NotifyResults({ zoneId = zone.zoneId, name = zone.name }, ranking)

    if not CONFIG.REWARDS_ENABLED then
        return
    end
    local results = {}

    for position, entry in ipairs(ranking) do
        local reward = RewardFor(position, entry.kills)
        if reward then
            GiveReward(zone, position, entry, reward)
        end
        if position <= 3 then
            table.insert(results, string.format("%d. %s (%d)", position, entry.name, entry.kills))
        end
    end

    if #results > 0 then
        ChatUtils.SendToAll(CONFIG.ANNOUNCE_COLOR .. Fill(CONFIG.RESULTS_TEXT, {
            zone = zone.name, results = table.concat(results, ", "),
        }) .. "|r")
    end

    PrintInfo(string.format("[BloodZone] %s ended: %d players ranked, rewards sent.", zone.name, #ranking))
end

-- Honor owed from a zone that ended while the player was offline.
local function PayPendingHonor(player)

    local guid = player:GetGUIDLow()
    local result = WorldDBQuery(string.format(
        "SELECT honor FROM %s WHERE realm_id = %u AND character_guid = %u",
        CONFIG.PENDING_HONOR_TABLE, CONFIG.REALM_ID, guid))

    if not result then
        return
    end

    local honor = result:GetUInt32(0)
    WorldDBExecute(string.format("DELETE FROM %s WHERE realm_id = %u AND character_guid = %u",
        CONFIG.PENDING_HONOR_TABLE, CONFIG.REALM_ID, guid))

    if honor > 0 then
        player:ModifyHonorPoints(honor)
        player:SendBroadcastMessage(CONFIG.ANNOUNCE_COLOR
            .. "Blood Zone: " .. honor .. " honor from your last reward has been added.|r")
    end
end

-- End the current zone (if any) and start `zone` (or a random one).
local function StartZone(zone)

    if current then
        Deactivate(current)
        Announce("end", current, 0)
        DistributeRewards(current)
        RemoveBuffFromAll()
    end

    zoneKills, zoneKillNames, zoneKillTeams, zoneKillTimes = {}, {}, {}, {}

    zone = zone or PickNext(current and current.zoneId)

    if not zone then
        current = nil
        PrintError("[BloodZone] No enabled zones in " .. CONFIG.ZONE_TABLE .. ".")
        PushUiAll()
        return
    end

    local previousZoneId = current and current.zoneId
    current = zone
    endsAt = os.time() + CONFIG.DURATION_MINUTES * 60
    announced = {}
    ticks = 0

    SaveState()
    Activate(current)
    SyncFfaAll(previousZoneId)
    Announce("start", current, CONFIG.DURATION_MINUTES)
    SendEnterMessageToZone(current)
    PushUiAll()

    PrintInfo(string.format("[BloodZone] %s (zone %u) is the Blood Zone until %s.",
        current.name, current.zoneId, os.date("%Y-%m-%d %H:%M", endsAt)))
end

-- ---------------------------------------------------------
-- Once a minute
-- ---------------------------------------------------------

local function Tick(eventId, delay, repeats)

    if not current then
        StartZone(nil)
        return
    end

    local left = MinutesLeft()

    if left <= 0 then
        StartZone(nil)
        return
    end

    for _, at in ipairs(CONFIG.REMAINING_AT) do
        if left == at and not announced[at] then
            announced[at] = true
            Announce("remaining", current, left)
        end
    end

    ticks = ticks + 1
    if ticks % CONFIG.WEATHER_REFRESH_MINUTES == 0 then
        ApplyWeather(current)
    end

    -- Safety net, once a minute, for everyone in the zone: the buff
    -- (died, removed it, logged in) and the FFA flag.
    for _, player in ipairs(GetPlayersInWorld() or {}) do
        if player:IsInWorld() and player:GetZoneId() == current.zoneId then
            if CONFIG.BUFF_SPELL ~= 0 and not player:HasAura(CONFIG.BUFF_SPELL) then
                ApplyBuff(player)
            end
            SyncFfa(player)
        end
    end
end

-- ---------------------------------------------------------
-- Player events
-- ---------------------------------------------------------

-- Fires on every zone change, and at login.
local function OnUpdateZone(event, player, newZone, newArea)

    if not player then
        return
    end

    local guid = player:GetGUIDLow()
    local oldZone = playerZone[guid]
    playerZone[guid] = newZone

    -- Auras are saved at logout, so a player can log in with
    -- the buff of a zone that has ended or moved meanwhile (this
    -- event also fires at login): remove it outside the zone.
    if not current then
        RemoveBuff(player)
        return
    end

    if oldZone == newZone then
        return
    end

    if newZone == current.zoneId then
        SendEnterMessage(player)
        ApplyBuff(player)
        SyncFfa(player)
        PushUi(player)
    else
        RemoveBuff(player)
        if oldZone == current.zoneId then
            StartLeaving(player)
            SendZoneMessage(player, CONFIG.LEAVE_TEXT)
            PushUi(player)
        end
        SyncFfa(player)
    end
end

-- The buff doesn't survive death: give it back on resurrection.
local function OnResurrect(event, player)
    if player then
        ApplyBuff(player)
    end
end

-- Count counted kills made inside the Blood Zone (pvp_tracker
-- calls this after every counted kill) and update the number.
local function OnCountedKill(info)

    if not current or info.victim:GetZoneId() ~= current.zoneId then
        return
    end

    local guid = info.killer:GetGUIDLow()

    zoneKills[guid] = (zoneKills[guid] or 0) + 1
    zoneKillNames[guid] = info.killer:GetName()
    zoneKillTeams[guid] = info.killer:GetTeam()
    zoneKillTimes[guid] = os.time()
    SaveStanding(guid)
    ApplyBuff(info.killer)

    -- Everyone's window shows the standings and their own place,
    -- which any kill can change: update all (kills are rare).
    PushUiAll()
end

local function OnLogout(event, player)
    if player then
        local guidLow = player:GetGUIDLow()
        playerZone[guidLow] = nil
        ffaLeaving[guidLow] = nil
        ffaGiven[guidLow] = nil
    end
end

-- .bloodzone [next | set <zoneId>]
local function OnCommand(event, player, command, chatHandler)

    local args = {}
    for word in tostring(command):gmatch("%S+") do
        table.insert(args, word:lower())
    end

    if args[1] ~= "bloodzone" then
        return
    end

    local function Reply(text)
        if player then
            player:SendBroadcastMessage(text)
        else
            PrintInfo(text)
        end
    end

    -- player is nil when the command comes from the console.
    local isGM = (player == nil) or player:GetGMRank() >= CONFIG.GM_MIN_RANK

    if args[2] == "next" or args[2] == "set" then
        if not isGM then
            Reply("[BloodZone] Only game masters can change the Blood Zone.")
            return false
        end

        if args[2] == "next" then
            StartZone(nil)
        else
            local id = tonumber(args[3])
            if not id or not zones[id] then
                Reply("[BloodZone] Unknown or disabled zone id. Enabled: " .. table.concat(zoneOrder, ", "))
                return false
            end
            StartZone(zones[id])
        end
    end

    if current then
        local text = string.format("[BloodZone] %s, %d minutes left. Double experience and honor for kills there.",
            current.name, MinutesLeft())
        if isGM then
            text = text .. string.format(" (zone %u, event %u active: %s)",
                current.zoneId, current.eventId, tostring(IsGameEventActive(current.eventId)))
        end
        Reply(text)
    else
        Reply("[BloodZone] No Blood Zone is running.")
    end

    return false
end

-- ---------------------------------------------------------
-- Script load
-- ---------------------------------------------------------

if CONFIG.ENABLED then

    math.randomseed(os.time())
    LoadZones()
    LoadMessages()
    LoadRewards()
    LoadSafeAreas()

    -- Standings of runs that ended more than a day ago are no
    -- longer needed (rewards are in bloodzone_reward_log).
    WorldDBExecute(string.format("DELETE FROM %s WHERE realm_id = %u AND run_id < %u",
        CONFIG.STANDINGS_TABLE, CONFIG.REALM_ID, os.time() - 86400))

    -- Stop Blood Zone events left over from before (e.g. a zone
    -- that was disabled meanwhile).
    local storedId, storedEnd = LoadState()
    for _, id in ipairs(zoneOrder) do
        local z = zones[id]
        if id ~= storedId and IsGameEventActive(z.eventId) then
            StopGameEvent(z.eventId, true)
        end
    end

    -- Continue the stored zone if it is still running and still
    -- enabled; otherwise start a new one.
    if storedId and zones[storedId] and storedEnd and storedEnd > os.time() then
        current = zones[storedId]
        endsAt = storedEnd
        LoadStandings(endsAt)
        Activate(current)
        PrintInfo(string.format("[BloodZone] Continuing %s, %d minutes left.", current.name, MinutesLeft()))
    else
        StartZone(nil)
    end

    -- Players already online (after .reload ale): remember where
    -- they are, so leaving or entering is detected correctly.
    for _, player in ipairs(GetPlayersInWorld() or {}) do
        playerZone[player:GetGUIDLow()] = player:GetZoneId()
        ApplyBuff(player)
    end

    CreateLuaEvent(Tick, TICK_MS, 0)

    RegisterPlayerEvent(PLAYER_EVENT_ON_LOGOUT, OnLogout)
    RegisterPlayerEvent(PLAYER_EVENT_ON_LOGIN, function(event, player)
        if player then
            PayPendingHonor(player)
        end
    end)
    RegisterPlayerEvent(PLAYER_EVENT_ON_UPDATE_ZONE, OnUpdateZone)
    RegisterPlayerEvent(PLAYER_EVENT_ON_COMMAND, OnCommand)
    RegisterPlayerEvent(PLAYER_EVENT_ON_RESURRECT, OnResurrect)
    RegisterPlayerEvent(PLAYER_EVENT_ON_FFAPVP_CHANGE, OnFfaChange)
    RegisterPlayerEvent(PLAYER_EVENT_ON_UPDATE_AREA, OnUpdateArea)
    CreateLuaEvent(FfaTick, 5000, 0)
    PvpTracker.OnCountedKill(OnCountedKill)

    if AIO then
        -- The frame's first state travels with the addon code
        -- at login.
        AIO.AddOnInit(function(msg, player)
            if player then
                msg:Add("BloodZoneUI", "Update", UiState(player))
            end
            return msg
        end)

        -- After .reload ale: players already online get the state.
        PushUiAll()
    end

    SyncBuffAll()
    SyncFfaAll(nil)

    PrintInfo(string.format("[BloodZone] Loaded: %d zones.", #zoneOrder))
end

-- ---------------------------------------------------------
-- Read-only API for other scripts (bloodzone_portal.lua):
--   local BloodZone = require("bloodzone")
--   local zone, endsAt = BloodZone.GetCurrent()
--     zone = { zoneId, name, mapId } (a copy) or nil
-- ---------------------------------------------------------

local BloodZone = {}

function BloodZone.GetCurrent()
    if not current then
        return nil, nil
    end
    return { zoneId = current.zoneId, name = current.name, mapId = current.mapId }, endsAt
end

-- Run a function when a zone ends, with its final ranking:
--   BloodZone.OnResults(function(zone, ranking) ... end)
--   zone = { zoneId, name }; ranking[place] = { guid, name, team, kills }
function BloodZone.OnResults(listener)
    if type(listener) == "function" then
        table.insert(resultListeners, listener)
    end
end

return BloodZone

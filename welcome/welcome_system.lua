-- =========================================================
-- CHAOS WELCOME SYSTEM
-- AzerothCore + ALE
--
-- Features:
--   * Private welcome messages, whispered by the faction
--     herald character (Pawfurry / Kaboom), with fallbacks
--   * Random delay after login (45-180 s by default), so it
--     feels like a real player noticed you
--   * Faction-specific messages (team_id column) plus
--     messages for everyone
--   * Placeholders: {player} {class} {race} {zone}
--   * Character-specific message history
--   * No repeats until all eligible messages are used
--   * Automatic history reset when all messages are used
--   * Cooldown: a character is greeted at most once every
--     COOLDOWN_HOURS, so relogging doesn't spam greetings
--
-- Database: acore_scripts (welcome_messages,
--           welcome_message_history,
--           welcome_character_state)
-- Depends on: utilities/chat_utils.lua
-- Docs: welcome/README.md
-- =========================================================

local ChatUtils = require("chat_utils")

local CONFIG = {
    LOGIN_EVENT = 3, -- PLAYER_EVENT_ON_LOGIN

    -- Random delay after login, in milliseconds.
    DELAY_MIN = 45000,
    DELAY_MAX = 180000,

    -- A character is greeted at most once in this many hours
    -- (decimals allowed, 0 = greet on every login).
    COOLDOWN_HOURS = 6,

    REALM_ID = 1,

    -- Fallback sender name if no herald character is found
    -- (heralds are configured in utilities/chat_utils.lua)
    SENDER_NAME = "The Chaos Herald",

    MESSAGE_TABLE = "acore_scripts.welcome_messages",
    HISTORY_TABLE = "acore_scripts.welcome_message_history",
    STATE_TABLE = "acore_scripts.welcome_character_state"
}

-- Seed Lua's random generator once (used for the delay).
math.randomseed(os.time())

-- ---------------------------------------------------------
-- Zone name of the player's current zone, or nil.
-- GetAreaName raises a Lua error for an unknown ID, so the
-- call is protected.
-- ---------------------------------------------------------

local function GetZoneName(player)

    local zoneId = player:GetZoneId()

    if not zoneId or zoneId == 0 then
        return nil
    end

    local ok, name = pcall(GetAreaName, zoneId)

    if not ok or type(name) ~= "string" or name == "" then
        return nil
    end

    return name
end

-- ---------------------------------------------------------
-- Select a message the character has not received before.
--   teamId:   0 = Alliance, 1 = Horde (player:GetTeam())
--   haveZone: false excludes messages that use {zone}
-- ---------------------------------------------------------

local function GetWelcomeMessage(characterGuid, teamId, haveZone)

    local zoneFilter = ""

    if not haveZone then
        zoneFilter = "AND m.message NOT LIKE '%{zone}%'"
    end

    local query = string.format([[
        SELECT m.id, m.message
        FROM %s m
        LEFT JOIN %s h
            ON h.message_id = m.id
            AND h.character_guid = %u
            AND h.realm_id = %u
        WHERE m.enabled = 1
            AND (m.team_id IS NULL OR m.team_id = %u)
            AND h.message_id IS NULL
            %s
        ORDER BY RAND()
        LIMIT 1
    ]],
        CONFIG.MESSAGE_TABLE,
        CONFIG.HISTORY_TABLE,
        characterGuid,
        CONFIG.REALM_ID,
        teamId,
        zoneFilter
    )

    local result = WorldDBQuery(query)

    -- All eligible messages have already been used.
    -- Clear this character's history and begin a new cycle.

    if not result then

        local clearHistory = string.format([[
            DELETE FROM %s
            WHERE character_guid = %u
            AND realm_id = %u
        ]],
            CONFIG.HISTORY_TABLE,
            characterGuid,
            CONFIG.REALM_ID
        )

        WorldDBQuery(clearHistory)

        -- Try again with a fresh history.
        result = WorldDBQuery(query)

    end

    if not result then
        return nil, nil
    end

    local messageId = result:GetUInt32(0)
    local messageText = result:GetString(1)

    return messageId, messageText
end

-- ---------------------------------------------------------
-- Replace {player} {class} {race} {zone}.
-- A function replacement is used so that "%" in a value can
-- never be read as a gsub pattern.
-- ---------------------------------------------------------

local function FillPlaceholders(text, values)

    return (string.gsub(text, "{(%a+)}", function(key)
        local value = values[key]
        if value then
            return value
        end
        -- Unknown placeholder: leave it untouched.
        return nil
    end))
end

-- ---------------------------------------------------------
-- Send the selected message.
-- ---------------------------------------------------------

local function SendWelcomeMessage(eventId, delay, repeats, player)

    if not player or not player:IsInWorld() then
        return
    end

    local characterGuid = player:GetGUIDLow()
    local teamId = player:GetTeam()
    local zoneName = GetZoneName(player)

    local messageId, messageText = GetWelcomeMessage(
        characterGuid,
        teamId,
        zoneName ~= nil
    )

    if not messageId or not messageText then
        PrintError("[ChaosWelcome] No enabled welcome messages found.")
        return
    end

    messageText = FillPlaceholders(messageText, {
        player = player:GetName(),
        class = player:GetClassAsString(),
        race = player:GetRaceAsString(),
        zone = zoneName,
    })

    -- Record the message for this character.
    local saveHistory = string.format([[
        INSERT IGNORE INTO %s
            (realm_id, character_guid, message_id)
        VALUES (%u, %u, %u)
    ]],
        CONFIG.HISTORY_TABLE,
        CONFIG.REALM_ID,
        characterGuid,
        messageId
    )

    WorldDBQuery(saveHistory)

    -- Remember when this character was last greeted (cooldown).
    local saveState = string.format([[
        INSERT INTO %s
            (realm_id, character_guid, last_greeted_at, greet_count)
        VALUES (%u, %u, NOW(), 1)
        ON DUPLICATE KEY UPDATE
            last_greeted_at = NOW(),
            greet_count = greet_count + 1
    ]],
        CONFIG.STATE_TABLE,
        CONFIG.REALM_ID,
        characterGuid
    )

    WorldDBQuery(saveState)

    -- Private whisper from the faction herald character
    -- (Pawfurry / Kaboom). Fallbacks: the named whisper
    -- from SENDER_NAME, then a plain system message.
    if not ChatUtils.HeraldWhisper(player, messageText)
        and not ChatUtils.WhisperFrom(player, CONFIG.SENDER_NAME, messageText) then
        player:SendBroadcastMessage(messageText)
    end

end

-- ---------------------------------------------------------
-- true if this character was greeted less than
-- COOLDOWN_HOURS ago. One small primary-key lookup.
-- ---------------------------------------------------------

local function IsOnCooldown(characterGuid)

    if CONFIG.COOLDOWN_HOURS <= 0 then
        return false
    end

    -- The time check is done in SQL: a row comes back only
    -- if the last greeting is newer than the cooldown.
    local result = WorldDBQuery(string.format([[
        SELECT 1
        FROM %s
        WHERE realm_id = %u
            AND character_guid = %u
            AND last_greeted_at > NOW() - INTERVAL %d SECOND
    ]],
        CONFIG.STATE_TABLE,
        CONFIG.REALM_ID,
        characterGuid,
        math.floor(CONFIG.COOLDOWN_HOURS * 3600)
    ))

    return result ~= nil
end

-- ---------------------------------------------------------
-- Player login event.
-- ---------------------------------------------------------

local function OnPlayerLogin(event, player)

    if not player then
        return
    end

    -- Greeted recently: stay quiet, like a real player would.
    if IsOnCooldown(player:GetGUIDLow()) then
        return
    end

    -- Schedule one message after a random delay. The timer
    -- belongs to the player and is dropped if they log out.
    player:RegisterEvent(
        SendWelcomeMessage,
        math.random(CONFIG.DELAY_MIN, CONFIG.DELAY_MAX),
        1
    )

end

RegisterPlayerEvent(CONFIG.LOGIN_EVENT, OnPlayerLogin)

PrintInfo("[ChaosWelcome] Loaded.")

-- =========================================================
-- CHAT UTILITIES
-- AzerothCore + ALE
--
-- Shared chat helpers for all custom systems.
--
-- Usage (from any script):
--   local ChatUtils = require("chat_utils")
--
--   -- Whisper from the faction herald (a real, offline
--   -- character): shows as a clickable player name.
--   ChatUtils.HeraldWhisper(player, "Hello.")
--
--   -- Whisper from any name that does not need to exist.
--   ChatUtils.WhisperFrom(player, "The Chaos Herald", "Hello.")
--
-- IMPORTANT: require by bare filename ("chat_utils"), not by
-- path ("utilities.chat_utils"). ALE auto-loads every .lua file
-- and caches it under its bare filename; requiring by path would
-- execute this file a second time.
-- =========================================================

local ChatUtils = {}

-- ---------------------------------------------------------
-- Configuration
--
-- Herald characters: real characters on the "chat" account
-- that never log in. Whispers appear to come from them.
-- Keyed by TeamId (SharedDefines.h: TEAM_ALLIANCE = 0,
-- TEAM_HORDE = 1). Players receive whispers from the herald
-- of their own faction.
-- ---------------------------------------------------------

local CONFIG = {
    HERALDS = {
        [0] = "Pawfurry", -- Alliance (Night Elf druid)
        [1] = "Kaboom",   -- Horde (Troll hunter)
    },
}

-- ---------------------------------------------------------
-- Protocol constants (verified against AzerothCore source)
--   SMSG_MESSAGECHAT         Server/Protocol/Opcodes.h
--   CHAT_MSG_WHISPER         shared/SharedDefines.h
--   CHAT_MSG_MONSTER_WHISPER shared/SharedDefines.h
--   CHAT_MSG_RAID_BOSS_WHISPER shared/SharedDefines.h
--   LANG_UNIVERSAL           shared/SharedDefines.h
-- ---------------------------------------------------------

local SMSG_MESSAGECHAT         = 0x096
local CHAT_MSG_WHISPER         = 0x07
local CHAT_MSG_MONSTER_WHISPER = 0x0F
local CHAT_MSG_RAID_BOSS_WHISPER = 0x2A
local LANG_UNIVERSAL           = 0
local CHAT_TAG_NONE            = 0

-- ---------------------------------------------------------
-- Herald GUID cache: TeamId -> { guid = ObjectGuid, name = string }
--
-- Filled once when this file loads (server start or
-- .reload ale). One small query on the characters table,
-- never per whisper.
-- ---------------------------------------------------------

local heraldCache = {}

local function LoadHeralds()

    for teamId, heraldName in pairs(CONFIG.HERALDS) do

        -- Names come from CONFIG above, never from players.
        -- Still restrict them to letters before building SQL.
        if type(heraldName) == "string" and heraldName:match("^%a+$") then

            local result = CharDBQuery(string.format(
                "SELECT guid, name FROM characters WHERE name = '%s' LIMIT 1",
                heraldName
            ))

            if result then
                heraldCache[teamId] = {
                    guid = GetPlayerGUID(result:GetUInt32(0)),
                    guidLow = result:GetUInt32(0),
                    name = result:GetString(1),
                }
                PrintInfo(string.format(
                    "[ChatUtils] Herald for team %d: %s (guid %u).",
                    teamId, heraldCache[teamId].name, result:GetUInt32(0)
                ))
            else
                PrintError(string.format(
                    "[ChatUtils] WARNING: herald character '%s' not found.",
                    heraldName
                ))
            end

        else
            PrintError("[ChatUtils] WARNING: invalid herald name in CONFIG.")
        end

    end

end

LoadHeralds()

-- ---------------------------------------------------------
-- Returns the herald entry for this player's faction, or nil.
-- ---------------------------------------------------------

function ChatUtils.GetHerald(player)

    if not player then
        return nil
    end

    return heraldCache[player:GetTeam()]
end

-- Herald for a faction (TeamId 0/1), for players who may be
-- offline (e.g. mail): { guid, guidLow, name } or nil.
function ChatUtils.GetHeraldForTeam(teamId)
    return heraldCache[teamId]
end

-- ---------------------------------------------------------
-- Send a real player whisper to one player, from a character
-- that exists in the characters table but may be offline.
--
-- The packet layout mirrors what Player::Whisper builds
-- through ChatHandler::BuildChatPacket (Chat/Chat.cpp) for
-- CHAT_MSG_WHISPER: both GUID fields hold the sender.
-- The client resolves the name with a name query, which the
-- server answers from the character cache, so an offline
-- character works (Handlers/QueryHandler.cpp).
--
-- Replies (/r) currently get "No player named ... is
-- currently playing", because the sender is offline.
--
-- Returns true when sent, false when the input was invalid.
-- ---------------------------------------------------------

function ChatUtils.WhisperAsCharacter(player, senderGuid, text)

    if not player or not player:IsInWorld() then
        return false
    end

    if not senderGuid then
        return false
    end

    if type(text) ~= "string" or text == "" then
        return false
    end

    -- #text is the byte length (correct for UTF-8); +1 is
    -- the zero byte that WriteString appends.
    local packetSize = 1 + 4 + 8 + 4
        + 8
        + 4 + #text + 1
        + 1

    local packet = CreatePacket(SMSG_MESSAGECHAT, packetSize)

    packet:WriteUByte(CHAT_MSG_WHISPER) -- chat type
    packet:WriteLong(LANG_UNIVERSAL)    -- language
    packet:WriteGUID(senderGuid)        -- sender GUID
    packet:WriteULong(0)                -- flags
    packet:WriteGUID(senderGuid)        -- "receiver" GUID (sender, as in Player::Whisper)
    packet:WriteULong(#text + 1)        -- message length
    packet:WriteString(text)            -- message
    packet:WriteUByte(CHAT_TAG_NONE)    -- chat tag

    player:SendPacket(packet)

    return true
end

-- ---------------------------------------------------------
-- Whisper from this player's faction herald.
-- Returns false when no herald is configured/found, so the
-- caller can fall back to WhisperFrom or a system message.
-- ---------------------------------------------------------

function ChatUtils.HeraldWhisper(player, text)

    local herald = ChatUtils.GetHerald(player)

    if not herald then
        return false
    end

    return ChatUtils.WhisperAsCharacter(player, herald.guid, text)
end

-- ---------------------------------------------------------
-- Internal: a "monster" chat line with a sender NAME (no real
-- sender object), to one player only. Used by WhisperFrom
-- and BossWhisper.
--
-- The packet layout mirrors ChatHandler::BuildChatPacket
-- (src/server/game/Chat/Chat.cpp) for monster chat types
-- (MONSTER_WHISPER, RAID_BOSS_WHISPER, ... share one layout).
-- ---------------------------------------------------------

local function SendNamedChat(player, chatType, senderName, text)

    if not player or not player:IsInWorld() then
        return false
    end

    if type(senderName) ~= "string" or senderName == "" then
        return false
    end

    if type(text) ~= "string" or text == "" then
        return false
    end

    -- #str is the byte length, which is what the protocol
    -- expects (correct for UTF-8). The +1 is the zero byte
    -- that WriteString appends at the end.
    local packetSize = 1 + 4 + 8 + 4
        + 4 + #senderName + 1
        + 8
        + 4 + #text + 1
        + 1

    local packet = CreatePacket(SMSG_MESSAGECHAT, packetSize)

    packet:WriteUByte(chatType)                 -- chat type
    packet:WriteLong(LANG_UNIVERSAL)            -- language
    packet:WriteGUID(0)                         -- sender GUID (none)
    packet:WriteULong(0)                        -- flags
    packet:WriteULong(#senderName + 1)          -- sender name length
    packet:WriteString(senderName)              -- sender name
    packet:WriteGUID(player:GetGUID())          -- receiver GUID
    packet:WriteULong(#text + 1)                -- message length
    packet:WriteString(text)                    -- message
    packet:WriteUByte(CHAT_TAG_NONE)            -- chat tag

    -- Send to this player only (selfOnly defaults to true).
    player:SendPacket(packet)

    return true
end

-- ---------------------------------------------------------
-- Send a private whisper to one player from a named sender
-- that does not need to exist in the world.
--
-- Shown in the client's whisper colour as:
--   [senderName] whispers: text
--
-- The reply command (/r) does nothing, because there is no real sender.
--
-- Returns true when sent, false when the input was invalid.
-- ---------------------------------------------------------

function ChatUtils.WhisperFrom(player, senderName, text)
    return SendNamedChat(player, CHAT_MSG_MONSTER_WHISPER, senderName, text)
end

-- ---------------------------------------------------------
-- Big orange text in the middle of the screen (the client's
-- boss-emote frame, like "Malygos sets his eyes on you!"),
-- shown to this one player only. The client also writes it
-- to the chat window as a boss whisper from senderName.
--
-- Returns true when sent, false when the input was invalid.
-- ---------------------------------------------------------

function ChatUtils.BossWhisper(player, senderName, text)
    return SendNamedChat(player, CHAT_MSG_RAID_BOSS_WHISPER, senderName, text)
end

-- ---------------------------------------------------------
-- Replace {key} placeholders in text with values[key].
-- Unknown or missing keys are left as typed. A function
-- replacement is used so "%" in a value is never read as a
-- gsub pattern.
--   ChatUtils.FillPlaceholders("Hi {player}", { player = "Bob" })
-- ---------------------------------------------------------

function ChatUtils.FillPlaceholders(text, values)

    return (string.gsub(text, "{(%a+)}", function(key)
        local value = values[key]
        if value ~= nil then
            return tostring(value)
        end
        return nil
    end))
end

-- ---------------------------------------------------------
-- Name of the zone the player is in, or nil if unknown.
-- GetAreaName raises a Lua error for an invalid ID, so the
-- call is protected.
-- ---------------------------------------------------------

function ChatUtils.GetZoneName(player)

    if not player then
        return nil
    end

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
-- Send a system line (yellow, colour codes allowed) to every
-- player in the world. Unlike SendWorldMessage it has no
-- "[SERVER]" prefix. Meant for rare events, not spam.
-- exceptGuid (optional, low guid): skip that player, e.g. the one
-- who already got the news as a toast.
-- ---------------------------------------------------------

function ChatUtils.SendToAll(text, exceptGuid)

    if type(text) ~= "string" or text == "" then
        return
    end

    for _, player in ipairs(GetPlayersInWorld() or {}) do
        if player:IsInWorld() and player:GetGUIDLow() ~= exceptGuid then
            player:SendBroadcastMessage(text)
        end
    end
end

return ChatUtils

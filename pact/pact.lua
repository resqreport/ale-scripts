-- =========================================================
-- BLOOD PACT (the season pass)
-- AzerothCore + ALE (+ AIO for the UI)
--
-- Seasons of 4 weeks with 30 tiers. Marks of Blood fill the pass
-- per ACCOUNT (all characters share it). Every tier reached can be
-- claimed once per account, by whichever character is online:
-- gold and items arrive by mail from the faction's herald, honor
-- is added directly. Unclaimed tiers stay claimable for a few days
-- after the season ends.
--
-- Marks come from daily contracts (pact_contracts.lua), plus a
-- little from PvP: counted kills and Blood Zone places.
--
-- Other scripts: local Pact = require("pact")
--   Pact.AddMarks(player, amount, reason[, quiet])      online player
--   Pact.AddMarksToAccount(accountId, amount, reason[, quiet])   quiet = no chat line
--   Pact.OnAccountChanged(function(accountId) end)
--
-- Database: acore_scripts.pact_seasons, pact_tiers, pact_progress,
--           pact_claims (pact/sql/pact_install.sql)
-- Depends on: utilities/chat_utils.lua, pvp/pvp_tracker.lua,
--             bloodzone/bloodzone.lua (BloodZone.OnResults)
-- =========================================================

local CONFIG = {
    ENABLED = true,

    -- Marks from PvP (besides contracts).
    MARKS_PER_KILL = 10,                       -- each counted player kill
    MARKS_BZ_PLACE = { [1] = 150, [2] = 100, [3] = 75 },

    SAVE_SECONDS = 30,                         -- dirty progress is written in batches
    SEASON_CHECK_SECONDS = 60,                 -- season start/end detection

    COLOR = "|cffff4040",
    MAIL_STATIONERY = 41,                      -- MAIL_STATIONERY_DEFAULT (Mail.h)
    MAIL_SUBJECT = "Blood Pact: tier {tier}",
    MAIL_TEXT = "{player},\n\nthe Pact keeps its word. Here is your reward for tier {tier} of {season}.\n\n"
        .. "Keep the blood flowing.",

    SEASON_TABLE = "acore_scripts.pact_seasons",
    TIER_TABLE = "acore_scripts.pact_tiers",
    PROGRESS_TABLE = "acore_scripts.pact_progress",
    CLAIM_TABLE = "acore_scripts.pact_claims",
}

local ChatUtils = require("chat_utils")
-- Reward pop-ups for players with AIO (optional; chat otherwise).
local okToast, Toast = pcall(require, "chaos_toast")
local PvpTracker = require("pvp_tracker")
local BloodZone = require("bloodzone")

local AIO = nil
do
    local ok, mod = pcall(require, "AIO")
    if ok and type(mod) == "table" then
        AIO = mod
    end
end

-- ALE event IDs (modules/mod-ale/src/LuaEngine/Hooks.h)
local PLAYER_EVENT_ON_LOGIN  = 3
local PLAYER_EVENT_ON_LOGOUT = 4

local Pact = {}

-- ---------------------------------------------------------
-- Seasons and tiers (cached; re-read every minute)
-- ---------------------------------------------------------

local season = nil          -- the running season, or the one in its claim days
local tiers = {}            -- tier -> { tier, gold, honor, items, big, label }

local function LoadSeason()
    local now = os.time()
    local result = WorldDBQuery(string.format([[
        SELECT id, name, starts_at, ends_at, tiers, marks_per_tier, claim_days FROM %s
        WHERE enabled = 1 AND starts_at <= %u AND ends_at + claim_days * 86400 > %u
        ORDER BY starts_at DESC LIMIT 1
    ]], CONFIG.SEASON_TABLE, now, now))

    if not result then
        season, tiers = nil, {}
        return
    end

    local newSeason = {
        id = result:GetUInt32(0), name = result:GetString(1),
        startsAt = result:GetUInt32(2), endsAt = result:GetUInt32(3),
        tiers = result:GetUInt32(4), marksPerTier = result:GetUInt32(5), claimDays = result:GetUInt32(6),
    }
    if season and season.id == newSeason.id then
        season = newSeason
        return
    end
    season = newSeason

    tiers = {}
    local t = WorldDBQuery(string.format([[
        SELECT tier, gold, honor, item1_entry, item1_count, item2_entry, item2_count, big, label
        FROM %s WHERE season_id = %u ORDER BY tier
    ]], CONFIG.TIER_TABLE, season.id))
    if t then
        repeat
            local row = {
                tier = t:GetUInt32(0), gold = t:GetUInt32(1), honor = t:GetUInt32(2),
                items = {}, big = t:GetUInt32(7) == 1, label = t:GetString(8),
            }
            for _, c in ipairs({ { 3, 4 }, { 5, 6 } }) do
                local entry, count = t:GetUInt32(c[1]), t:GetUInt32(c[2])
                if entry > 0 and count > 0 then
                    table.insert(row.items, { entry = entry, count = count })
                end
            end
            tiers[row.tier] = row
        until not t:NextRow()
    end
    PrintInfo(string.format("[Pact] Season %d \"%s\": %d tiers.", season.id, season.name, season.tiers))
end

local function SeasonRunning()
    local now = os.time()
    return season ~= nil and season.startsAt <= now and now < season.endsAt
end

-- ---------------------------------------------------------
-- Account progress (loaded at login, kept while any character
-- of the account is online; written in batches)
-- ---------------------------------------------------------

local accounts = {}         -- accountId -> { marks, claimed = { [tier] = true }, dirty, online = count }
local changeListeners = {}

local function LoadAccount(accountId)
    local acc = { marks = 0, claimed = {}, dirty = false, online = 0 }
    if season then
        local r = WorldDBQuery(string.format("SELECT marks FROM %s WHERE account_id = %u AND season_id = %u",
            CONFIG.PROGRESS_TABLE, accountId, season.id))
        if r then
            acc.marks = r:GetUInt32(0)
        end
        local c = WorldDBQuery(string.format("SELECT tier FROM %s WHERE account_id = %u AND season_id = %u",
            CONFIG.CLAIM_TABLE, accountId, season.id))
        if c then
            repeat
                acc.claimed[c:GetUInt32(0)] = true
            until not c:NextRow()
        end
    end
    accounts[accountId] = acc
    return acc
end

local function GetAccount(accountId)
    return accounts[accountId] or LoadAccount(accountId)
end

local function SaveAccount(accountId, acc)
    if not season or not acc.dirty then
        return
    end
    acc.dirty = false
    WorldDBExecute(string.format([[
        INSERT INTO %s (account_id, season_id, marks) VALUES (%u, %u, %u) AS new
        ON DUPLICATE KEY UPDATE marks = new.marks
    ]], CONFIG.PROGRESS_TABLE, accountId, season.id, acc.marks))
end

local function TierOf(marks)
    if not season then
        return 0
    end
    return math.min(season.tiers, math.floor(marks / season.marksPerTier))
end

-- Online characters of an account.
local function PlayersOf(accountId)
    local list = {}
    for _, p in ipairs(GetPlayersInWorld() or {}) do
        if p:GetAccountId() == accountId then
            table.insert(list, p)
        end
    end
    return list
end

local function NotifyChanged(accountId)
    for _, listener in ipairs(changeListeners) do
        local ok, err = pcall(listener, accountId)
        if not ok then
            PrintError("[Pact] change listener failed: " .. tostring(err))
        end
    end
end

-- ---------------------------------------------------------
-- UI state (AIO)
-- ---------------------------------------------------------

local function TierList()
    local list = {}
    for i = 1, season.tiers do
        local t = tiers[i]
        if t then
            table.insert(list, { tier = i, gold = t.gold, honor = t.honor, items = t.items, big = t.big, label = t.label })
        else
            table.insert(list, { tier = i, gold = 0, honor = 0, items = {}, big = false, label = "" })
        end
    end
    return list
end

local function State(player, withTiers)
    if not season then
        return { active = false }
    end
    local acc = GetAccount(player:GetAccountId())
    local claimed = {}
    for tier in pairs(acc.claimed) do
        table.insert(claimed, tier)
    end
    local now = os.time()
    return {
        active = true,
        running = SeasonRunning(),
        seasonId = season.id,
        name = season.name,
        endsIn = math.max(0, season.endsAt - now),
        claimEndsIn = math.max(0, season.endsAt + season.claimDays * 86400 - now),
        tierCount = season.tiers,
        marksPerTier = season.marksPerTier,
        marks = acc.marks,
        tier = TierOf(acc.marks),
        claimed = claimed,
        tiers = withTiers and TierList() or nil,
    }
end

local function Push(player, withTiers)
    if AIO and player and player:IsInWorld() then
        AIO.Handle(player, "PactUI", "Update", State(player, withTiers))
    end
end

local function PushAccount(accountId)
    for _, p in ipairs(PlayersOf(accountId)) do
        Push(p, false)
    end
end

-- ---------------------------------------------------------
-- Marks
-- ---------------------------------------------------------

-- quiet: no "+N Marks" chat line for the online characters (the
-- caller showed it another way, e.g. a toast). The tier-reached line
-- still comes.
function Pact.AddMarksToAccount(accountId, amount, reason, quiet)
    if not CONFIG.ENABLED or not SeasonRunning() or not accountId or amount <= 0 then
        return
    end
    local acc = GetAccount(accountId)
    local before = TierOf(acc.marks)
    acc.marks = acc.marks + amount
    acc.dirty = true
    local after = TierOf(acc.marks)

    for _, p in ipairs(PlayersOf(accountId)) do
        if not quiet then
            p:SendBroadcastMessage(string.format("%s+%d Marks of Blood|r%s", CONFIG.COLOR, amount,
                reason and (" (" .. reason .. ")") or ""))
        end
        if after > before then
            p:SendBroadcastMessage(string.format("%sBlood Pact: tier %d reached. Claim it in the Book of Grudges.|r",
                CONFIG.COLOR, after))
        end
    end
    -- Offline accounts (e.g. Blood Zone results): write now.
    if acc.online == 0 then
        SaveAccount(accountId, acc)
        accounts[accountId] = nil
    else
        PushAccount(accountId)
        NotifyChanged(accountId)
    end
end

function Pact.AddMarks(player, amount, reason, quiet)
    if player then
        Pact.AddMarksToAccount(player:GetAccountId(), amount, reason, quiet)
    end
end

function Pact.OnAccountChanged(listener)
    if type(listener) == "function" then
        table.insert(changeListeners, listener)
    end
end

function Pact.IsRunning()
    return SeasonRunning()
end

-- ---------------------------------------------------------
-- Claiming a tier
-- ---------------------------------------------------------

local function Fill(text, values)
    return (text:gsub("{(%w+)}", function(key) return values[key] ~= nil and tostring(values[key]) or "{" .. key .. "}" end))
end

local function Claim(player, tierNumber)
    if not season then
        return "There is no Blood Pact season right now."
    end
    tierNumber = tonumber(tierNumber)
    if not tierNumber or tierNumber < 1 or tierNumber > season.tiers or tierNumber % 1 ~= 0 then
        return "No such tier."
    end
    local accountId = player:GetAccountId()
    local acc = GetAccount(accountId)
    if acc.claimed[tierNumber] then
        return "This tier was already claimed."
    end
    if TierOf(acc.marks) < tierNumber then
        return "You haven't reached this tier yet."
    end
    local reward = tiers[tierNumber]
    if not reward then
        return "This tier has no reward."
    end

    -- Mark it first (no double claims), then give.
    acc.claimed[tierNumber] = true
    WorldDBExecute(string.format(
        "INSERT IGNORE INTO %s (account_id, season_id, tier, character_guid) VALUES (%u, %u, %u, %u)",
        CONFIG.CLAIM_TABLE, accountId, season.id, tierNumber, player:GetGUIDLow()))

    if reward.honor > 0 then
        player:ModifyHonorPoints(reward.honor)
    end
    if reward.gold > 0 or #reward.items > 0 then
        local herald = ChatUtils.GetHeraldForTeam(player:GetTeam())
        local values = { player = player:GetName(), tier = tierNumber, season = season.name }
        local args = {
            Fill(CONFIG.MAIL_SUBJECT, values), Fill(CONFIG.MAIL_TEXT, values),
            player:GetGUIDLow(), herald and herald.guidLow or 0, CONFIG.MAIL_STATIONERY,
            0, reward.gold * 10000, 0,
        }
        for _, item in ipairs(reward.items) do
            table.insert(args, item.entry)
            table.insert(args, item.count)
        end
        SendMail(unpack(args))
    end

    -- A reward toast (with AIO), else the chat line.
    local rewards = {}
    if reward.gold > 0 then table.insert(rewards, { kind = "gold", amount = reward.gold }) end
    if reward.honor > 0 then table.insert(rewards, { kind = "honor", amount = reward.honor }) end
    for _, item in ipairs(reward.items) do
        table.insert(rewards, { kind = "item", entry = item.entry, count = item.count })
    end
    local toasted = okToast and Toast.Send(player, {
        kicker = reward.big and "BLOOD PACT - GREAT REWARD" or "BLOOD PACT",
        title = "Tier " .. tierNumber .. " claimed",
        icon = "Interface\\Icons\\Spell_Shadow_DeathPact",
        rewards = rewards,
        section = "pact", page = 1,
    })
    if not toasted then
        player:SendBroadcastMessage(string.format("%sBlood Pact: tier %d claimed (%s).%s|r", CONFIG.COLOR, tierNumber,
            reward.label, (reward.gold > 0 or #reward.items > 0) and " Check your mailbox." or ""))
    end
    PrintInfo(string.format("[Pact] %s (account %d) claimed tier %d of season %d.", player:GetName(), accountId,
        tierNumber, season.id))
    PushAccount(accountId)
    NotifyChanged(accountId)
    return nil
end

-- ---------------------------------------------------------
-- Marks from PvP
-- ---------------------------------------------------------

PvpTracker.OnCountedKill(function(info)
    if CONFIG.MARKS_PER_KILL > 0 and info.killer then
        Pact.AddMarks(info.killer, CONFIG.MARKS_PER_KILL, "player kill")
    end
end)

BloodZone.OnResults(function(zone, ranking)
    for place, entry in ipairs(ranking) do
        local marks = CONFIG.MARKS_BZ_PLACE[place]
        if not marks then
            break
        end
        local r = CharDBQuery(string.format("SELECT account FROM characters WHERE guid = %u", entry.guid))
        if r then
            Pact.AddMarksToAccount(r:GetUInt32(0), marks, "Killing Field, place " .. place)
        end
    end
end)

-- ---------------------------------------------------------
-- Events, timers, messages from the client
-- ---------------------------------------------------------

local function OnLogin(event, player)
    local acc = GetAccount(player:GetAccountId())
    acc.online = acc.online + 1
end

local function OnLogout(event, player)
    local accountId = player:GetAccountId()
    local acc = accounts[accountId]
    if acc then
        acc.online = math.max(0, acc.online - 1)
        SaveAccount(accountId, acc)
        if acc.online == 0 then
            accounts[accountId] = nil
        end
    end
end

local function SaveAll()
    for accountId, acc in pairs(accounts) do
        SaveAccount(accountId, acc)
    end
end

local function CheckSeason()
    local oldId = season and season.id
    LoadSeason()
    if (season and season.id) ~= oldId then
        SaveAll()
        accounts = {}
        for _, p in ipairs(GetPlayersInWorld() or {}) do
            GetAccount(p:GetAccountId()).online = GetAccount(p:GetAccountId()).online + 1
            Push(p, true)
        end
    end
end

if CONFIG.ENABLED then
    LoadSeason()

    RegisterPlayerEvent(PLAYER_EVENT_ON_LOGIN, OnLogin)
    RegisterPlayerEvent(PLAYER_EVENT_ON_LOGOUT, OnLogout)
    CreateLuaEvent(SaveAll, CONFIG.SAVE_SECONDS * 1000, 0)
    CreateLuaEvent(CheckSeason, CONFIG.SEASON_CHECK_SECONDS * 1000, 0)

    -- After .reload ale: players already online.
    for _, p in ipairs(GetPlayersInWorld() or {}) do
        GetAccount(p:GetAccountId()).online = GetAccount(p:GetAccountId()).online + 1
    end

    if AIO then
        local handlers = AIO.AddHandlers("PactUI", {})
        local lastClaim = {}
        function handlers.Claim(player, tierNumber)
            if not player then
                return
            end
            local guid = player:GetGUIDLow()
            local now = os.clock()
            if lastClaim[guid] and now - lastClaim[guid] < 0.5 then
                return
            end
            lastClaim[guid] = now
            local problem = Claim(player, tierNumber)
            if problem then
                player:SendBroadcastMessage(CONFIG.COLOR .. "Blood Pact: " .. problem .. "|r")
                AIO.Handle(player, "PactUI", "Refused", problem)
            end
        end

        AIO.AddOnInit(function(msg, player)
            if player then
                msg:Add("PactUI", "Update", State(player, true))
            end
            return msg
        end)

        for _, p in ipairs(GetPlayersInWorld() or {}) do
            Push(p, true)
        end
    end

    PrintInfo(string.format("[Pact] Loaded: %s.", season and ("season " .. season.id) or "no season running"))
end

return Pact

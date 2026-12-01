-- =========================================================
-- CONTRACTS (daily tasks of the Blood Pact)
-- AzerothCore + ALE (+ AIO for the UI)
--
-- Every ACCOUNT gets 3 contracts per day, drawn (weighted) from
-- acore_scripts.pact_contract_templates when the first character
-- of the day logs in, fitting that character's level. The day
-- starts at RESET_HOUR (06:00 server time). One free reroll a day.
-- Progress counts on whichever character plays; a finished
-- contract pays Marks of Blood (Pact.AddMarks) and optional gold/
-- honor.
--
-- Contract types and where progress comes from:
--   pvp_kills, pvp_kills_bz, pvp_higher_level,
--   pvp_end_streak (param1 = min streak),
--   pvp_reach_streak (param1 = streak)  PvpTracker.OnCountedKill
--   bz_place (param1 = place or better) BloodZone.OnResults
--   creature_kills, creature_type (param1 = CreatureType),
--   creature_elite, creature_rare,
--   dungeon_boss                         PLAYER_EVENT_ON_KILL_CREATURE
--   quests                               PLAYER_EVENT_ON_COMPLETE_QUEST
--   gather (param1 = Trade Goods subclass: 6 Leather,
--     7 Metal & Stone, 9 Herb)           PLAYER_EVENT_ON_LOOT_ITEM
--   duel_wins                            PLAYER_EVENT_ON_DUEL_END
--   bg_wins                              BG_EVENT_ON_END
--   loot_gold (target in gold)           PLAYER_EVENT_ON_LOOT_MONEY
--
-- Progress lives in memory and is written in batches (every 30 s
-- and at logout), never a query per creature kill.
--
-- Database: acore_scripts.pact_contract_templates, pact_contracts,
--           pact_contract_days
-- Depends on: pact/pact.lua, pvp/pvp_tracker.lua,
--             bloodzone/bloodzone.lua
-- =========================================================

local CONFIG = {
    ENABLED = true,

    SLOTS = 3,
    RESET_HOUR = 6,                -- the contract day starts at 06:00 server time
    REROLLS_PER_DAY = 1,

    -- Creature kills only count if the creature isn't trivial:
    -- at most this many levels below the player.
    MAX_LEVELS_BELOW = 8,

    -- Creature kills are shared with group members this close to
    -- the killer (the core's default group XP distance), once per
    -- account.
    GROUP_RANGE = 74,

    SAVE_SECONDS = 30,
    DAY_CHECK_SECONDS = 60,

    COLOR = "|cffff4040",

    TEMPLATE_TABLE = "acore_scripts.pact_contract_templates",
    CONTRACT_TABLE = "acore_scripts.pact_contracts",
    DAY_TABLE = "acore_scripts.pact_contract_days",
}

if not CONFIG.ENABLED then
    return
end

local Pact = require("pact")
local PvpTracker = require("pvp_tracker")
local BloodZone = require("bloodzone")
-- Reward pop-ups for players with AIO (optional; chat otherwise).
local okToast, Toast = pcall(require, "chaos_toast")

local AIO = nil
do
    local ok, mod = pcall(require, "AIO")
    if ok and type(mod) == "table" then
        AIO = mod
    end
end

-- ALE event IDs (modules/mod-ale/src/LuaEngine/Hooks.h)
local PLAYER_EVENT_ON_LOGIN          = 3
local PLAYER_EVENT_ON_LOGOUT         = 4
local PLAYER_EVENT_ON_KILL_CREATURE  = 7
local PLAYER_EVENT_ON_DUEL_END       = 11
local PLAYER_EVENT_ON_LOOT_ITEM      = 32
local PLAYER_EVENT_ON_LOOT_MONEY     = 37
local PLAYER_EVENT_ON_COMPLETE_QUEST = 54
local PLAYER_EVENT_ON_PET_KILL       = 58   -- (event, owner, creature): a pet/totem landed the blow
local BG_EVENT_ON_END                = 2

-- SharedDefines.h / ItemTemplate
local DUEL_WON = 1
local ITEM_CLASS_TRADE_GOODS = 7
local CREATURE_TYPE_CRITTER = 8
local CREATURE_TYPE_NON_COMBAT_PET = 12
-- CreatureEliteType: 1 elite, 2 rare elite, 3 boss, 4 rare
local RANK_ELITE = { [1] = true, [2] = true, [3] = true }
local RANK_RARE = { [2] = true, [4] = true }

-- ---------------------------------------------------------
-- Templates (cached at load)
-- ---------------------------------------------------------

local templates = {}       -- id -> template
local templateList = {}

local function LoadTemplates()
    templates, templateList = {}, {}
    local r = WorldDBQuery(string.format([[
        SELECT id, type, param1, param2, target, marks, gold, honor, min_level, max_level, weight, icon, text
        FROM %s WHERE enabled = 1
    ]], CONFIG.TEMPLATE_TABLE))
    if r then
        repeat
            local t = {
                id = r:GetUInt32(0), type = r:GetString(1), param1 = r:GetInt32(2), param2 = r:GetInt32(3),
                target = math.max(1, r:GetUInt32(4)), marks = r:GetUInt32(5), gold = r:GetUInt32(6),
                honor = r:GetUInt32(7), minLevel = r:GetUInt32(8), maxLevel = r:GetUInt32(9),
                weight = r:GetUInt32(10), icon = r:GetString(11), text = r:GetString(12),
            }
            t.text = t.text:gsub("{target}", tostring(t.target)):gsub("{param1}", tostring(t.param1))
            templates[t.id] = t
            table.insert(templateList, t)
        until not r:NextRow()
    end
    return #templateList
end

-- The contract day: a date string, starting at RESET_HOUR.
local function Today()
    return os.date("%Y-%m-%d", os.time() - CONFIG.RESET_HOUR * 3600)
end

local function SecondsToReset()
    local now = os.time()
    local t = os.date("*t", now)
    t.hour, t.min, t.sec = CONFIG.RESET_HOUR, 0, 0
    local reset = os.time(t)
    if reset <= now then
        reset = reset + 86400
    end
    return reset - now
end

-- Weighted draw of `count` different templates for a level,
-- leaving out `exclude` (template id -> true).
local function Draw(level, count, exclude)
    local picked = {}
    local used = {}
    for k in pairs(exclude or {}) do used[k] = true end
    for _ = 1, count do
        local total = 0
        for _, t in ipairs(templateList) do
            if not used[t.id] and t.weight > 0 and level >= t.minLevel and level <= t.maxLevel then
                total = total + t.weight
            end
        end
        if total == 0 then
            break
        end
        local roll = math.random() * total
        for _, t in ipairs(templateList) do
            if not used[t.id] and t.weight > 0 and level >= t.minLevel and level <= t.maxLevel then
                roll = roll - t.weight
                if roll <= 0 then
                    table.insert(picked, t)
                    used[t.id] = true
                    break
                end
            end
        end
    end
    return picked
end

-- ---------------------------------------------------------
-- Per-account contracts (in memory while online)
-- ---------------------------------------------------------

local accounts = {}        -- accountId -> { day, slots = { [i] = { templateId, progress, done, dirty } }, rerolls, online }

local function SaveAccount(accountId, acc)
    for slot, c in pairs(acc.slots) do
        if c.dirty then
            c.dirty = false
            WorldDBExecute(string.format([[
                INSERT INTO %s (account_id, day, slot, template_id, progress, done_at)
                VALUES (%u, '%s', %u, %u, %u, %s) AS new
                ON DUPLICATE KEY UPDATE template_id = new.template_id, progress = new.progress,
                    done_at = IF(new.done_at IS NULL, NULL, COALESCE(%s.done_at, new.done_at))
            ]], CONFIG.CONTRACT_TABLE, accountId, acc.day, slot, c.templateId, c.progress,
                c.done and "NOW()" or "NULL", CONFIG.CONTRACT_TABLE))
            -- (the existing row's done_at must be qualified: next to the
            -- "new" row alias a bare done_at is ambiguous, errno 1052)
        end
    end
end

-- Load today's contracts; draw them if this is the account's first
-- login today.
local function LoadAccount(accountId, player)
    local day = Today()
    local acc = { day = day, slots = {}, rerolls = 0, online = 0 }

    local r = WorldDBQuery(string.format(
        "SELECT slot, template_id, progress, done_at IS NOT NULL FROM %s WHERE account_id = %u AND day = '%s'",
        CONFIG.CONTRACT_TABLE, accountId, day))
    if r then
        repeat
            local templateId = r:GetUInt32(1)
            if templates[templateId] then
                acc.slots[r:GetUInt32(0)] = {
                    templateId = templateId, progress = r:GetUInt32(2), done = r:GetUInt32(3) == 1,
                }
            end
        until not r:NextRow()
    end
    local d = WorldDBQuery(string.format("SELECT rerolls FROM %s WHERE account_id = %u AND day = '%s'",
        CONFIG.DAY_TABLE, accountId, day))
    if d then
        acc.rerolls = d:GetUInt32(0)
    end

    -- Fill empty slots (first login today, or a template disabled).
    local have = {}
    for _, c in pairs(acc.slots) do have[c.templateId] = true end
    local level = player and player:GetLevel() or 80
    for slot = 1, CONFIG.SLOTS do
        if not acc.slots[slot] then
            local t = Draw(level, 1, have)[1]
            if t then
                acc.slots[slot] = { templateId = t.id, progress = 0, done = false, dirty = true }
                have[t.id] = true
            end
        end
    end
    SaveAccount(accountId, acc)

    accounts[accountId] = acc
    return acc
end

local function GetAccount(accountId, player)
    local acc = accounts[accountId]
    if acc and acc.day ~= Today() then
        -- A new day began while online.
        SaveAccount(accountId, acc)
        local online = acc.online
        acc = LoadAccount(accountId, player)
        acc.online = online
    end
    return acc or LoadAccount(accountId, player)
end

local function PlayersOf(accountId)
    local list = {}
    for _, p in ipairs(GetPlayersInWorld() or {}) do
        if p:GetAccountId() == accountId then
            table.insert(list, p)
        end
    end
    return list
end

-- ---------------------------------------------------------
-- UI state (AIO)
-- ---------------------------------------------------------

local function State(player)
    local acc = GetAccount(player:GetAccountId(), player)
    local list = {}
    for slot = 1, CONFIG.SLOTS do
        local c = acc.slots[slot]
        local t = c and templates[c.templateId]
        if t then
            local progress, target = c.progress, t.target
            if t.type == "loot_gold" then
                progress = math.floor(progress / 10000)       -- stored in copper
            end
            table.insert(list, {
                slot = slot, text = t.text, icon = t.icon, type = t.type,
                progress = math.min(progress, target), target = target, done = c.done,
                marks = t.marks, gold = t.gold, honor = t.honor,
            })
        end
    end
    return {
        day = acc.day,
        resetIn = SecondsToReset(),
        rerollsLeft = math.max(0, CONFIG.REROLLS_PER_DAY - acc.rerolls),
        contracts = list,
        running = Pact.IsRunning(),
    }
end

local function Push(player)
    if AIO and player and player:IsInWorld() then
        AIO.Handle(player, "ContractUI", "Update", State(player))
    end
end

local function PushAccount(accountId)
    for _, p in ipairs(PlayersOf(accountId)) do
        Push(p)
    end
end

-- ---------------------------------------------------------
-- Progress
-- ---------------------------------------------------------

local function Complete(accountId, acc, slot, c, t, player)
    c.done = true
    c.dirty = true
    -- Every online character of the account: a reward toast (with AIO),
    -- else the chat line. Gold and honor are only for the character
    -- that finished it, so only their toast shows them.
    local allToasted = true
    for _, p in ipairs(PlayersOf(accountId)) do
        local rewards = {}
        if t.marks > 0 and Pact.IsRunning() then table.insert(rewards, { kind = "marks", amount = t.marks }) end
        if player and p:GetGUIDLow() == player:GetGUIDLow() then
            if t.gold > 0 then table.insert(rewards, { kind = "gold", amount = t.gold }) end
            if t.honor > 0 then table.insert(rewards, { kind = "honor", amount = t.honor }) end
        end
        local toasted = okToast and Toast.Send(p, {
            kicker = "CONTRACT DONE",
            title = t.text,
            icon = (type(t.icon) == "string" and t.icon:find("^Interface")) and t.icon
                or "Interface\\Icons\\INV_Scroll_05",
            rewards = rewards,
            section = "contracts", page = 1,
        })
        if not toasted then
            allToasted = false
            p:SendBroadcastMessage(string.format("%sContract done:|r %s", CONFIG.COLOR, t.text))
        end
    end
    if t.marks > 0 then
        Pact.AddMarksToAccount(accountId, t.marks, "contract", allToasted)
    end
    -- Gold and honor go to the character that finished it.
    if player and player:IsInWorld() then
        if t.gold > 0 then
            player:ModifyMoney(t.gold * 10000)
        end
        if t.honor > 0 then
            player:ModifyHonorPoints(t.honor)
        end
    end
    PrintInfo(string.format("[Contracts] Account %d finished \"%s\".", accountId, t.text))
end

-- Add progress to every open contract of the player's account that
-- matches. match(t) returns the amount to add (0/nil = no match);
-- set = true means "progress = amount" (e.g. reaching a streak).
local function Progress(player, match)
    if not player or not Pact.IsRunning() then
        return
    end
    local accountId = player:GetAccountId()
    local acc = GetAccount(accountId, player)
    local changed = false
    for slot, c in pairs(acc.slots) do
        local t = templates[c.templateId]
        if t and not c.done then
            local amount = match(t)
            if amount and amount > 0 then
                c.progress = c.progress + amount
                c.dirty = true
                changed = true
                local need = t.type == "loot_gold" and t.target * 10000 or t.target
                if c.progress >= need then
                    c.progress = need
                    Complete(accountId, acc, slot, c, t, player)
                end
            end
        end
    end
    if changed then
        PushAccount(accountId)
    end
end

-- PvP (counted kills only: farm rules apply)
PvpTracker.OnCountedKill(function(info)
    local killer = info.killer
    if not killer then
        return
    end
    local zone = BloodZone.GetCurrent()
    local inBz = zone and killer:GetZoneId() == zone.zoneId
    Progress(killer, function(t)
        if t.type == "pvp_kills" then return 1 end
        if t.type == "pvp_kills_bz" and inBz then return 1 end
        if t.type == "pvp_higher_level" and info.levelGap < 0 then return 1 end
        if t.type == "pvp_end_streak" and (info.endedStreak or 0) >= t.param1 then return 1 end
        if t.type == "pvp_reach_streak" and (info.killerStreak or 0) >= t.param1 then return t.target end
        return 0
    end)
end)

-- Blood Zone places (players may be offline: only online ones count)
BloodZone.OnResults(function(zone, ranking)
    for place, entry in ipairs(ranking) do
        local player = GetPlayerByGUID(GetPlayerGUID(entry.guid))
        if player and player:IsInWorld() then
            Progress(player, function(t)
                if t.type == "bz_place" and place <= t.param1 then return t.target end
                return 0
            end)
        end
    end
end)

-- Creatures. The core only reports the killing blow (event 7 for
-- the player, event 58 when their pet or totem landed it), so the
-- kill is shared with group members nearby, like group XP; each
-- account counts once per kill.
local function CreditedPlayers(killer)
    local list = { killer }
    local killerGuid = killer:GetGUIDLow()
    local group = killer:GetGroup()
    if group then
        for _, member in ipairs(group:GetMembers() or {}) do
            -- Compare GUIDs: the same player can arrive as two
            -- different Lua objects.
            if member:GetGUIDLow() ~= killerGuid and member:IsInWorld() and member:IsAlive()
                and member:IsWithinDistInMap(killer, CONFIG.GROUP_RANGE) then
                table.insert(list, member)
            end
        end
    end
    return list
end

local function OnKillCreature(event, player, creature)
    if not player or not creature then
        return
    end
    local ctype = creature:GetCreatureType()
    if ctype == CREATURE_TYPE_CRITTER or ctype == CREATURE_TYPE_NON_COMBAT_PET then
        return
    end
    local rank = creature:GetRank()
    local map = player:GetMap()
    local boss = map and map:IsDungeon() and creature:IsDungeonBoss()
    local level = creature:GetLevel()
    local seen = {}
    for _, p in ipairs(CreditedPlayers(player)) do
        local accountId = p:GetAccountId()
        if not seen[accountId] and level + CONFIG.MAX_LEVELS_BELOW >= p:GetLevel() then
            seen[accountId] = true
            Progress(p, function(t)
                if t.type == "creature_kills" then return 1 end
                if t.type == "creature_type" and ctype == t.param1 then return 1 end
                if t.type == "creature_elite" and RANK_ELITE[rank] then return 1 end
                if t.type == "creature_rare" and RANK_RARE[rank] then return 1 end
                if t.type == "dungeon_boss" and boss then return 1 end
                return 0
            end)
        end
    end
end

local function OnCompleteQuest(event, player, quest)
    Progress(player, function(t)
        return t.type == "quests" and 1 or 0
    end)
end

local function OnLootItem(event, player, item, count)
    if not item or item:GetClass() ~= ITEM_CLASS_TRADE_GOODS then
        return
    end
    local subclass = item:GetSubClass()
    Progress(player, function(t)
        if t.type == "gather" and subclass == t.param1 then return count or 1 end
        return 0
    end)
end

local function OnLootMoney(event, player, amount)
    Progress(player, function(t)
        return t.type == "loot_gold" and amount or 0
    end)
end

local function OnDuelEnd(event, winner, loser, duelType)
    if duelType == DUEL_WON then
        Progress(winner, function(t)
            return t.type == "duel_wins" and 1 or 0
        end)
    end
end

local function OnBgEnd(event, bg, bgId, instanceId, winner)
    local map = bg and bg:GetMap()
    if not map then
        return
    end
    for _, player in ipairs(map:GetPlayers() or {}) do
        if player:GetTeam() == winner then
            Progress(player, function(t)
                return t.type == "bg_wins" and 1 or 0
            end)
        end
    end
end

-- ---------------------------------------------------------
-- Reroll (one per day per account)
-- ---------------------------------------------------------

local function Reroll(player, slot)
    slot = tonumber(slot)
    if not slot or slot < 1 or slot > CONFIG.SLOTS or slot % 1 ~= 0 then
        return "No such contract."
    end
    local accountId = player:GetAccountId()
    local acc = GetAccount(accountId, player)
    if acc.rerolls >= CONFIG.REROLLS_PER_DAY then
        return "No rerolls left today."
    end
    local c = acc.slots[slot]
    if not c then
        return "No such contract."
    end
    if c.done then
        return "That contract is already done."
    end
    local exclude = {}
    for _, other in pairs(acc.slots) do exclude[other.templateId] = true end
    local t = Draw(player:GetLevel(), 1, exclude)[1]
    if not t then
        return "No other contract is available for your level."
    end
    acc.slots[slot] = { templateId = t.id, progress = 0, done = false, dirty = true }
    acc.rerolls = acc.rerolls + 1
    SaveAccount(accountId, acc)
    WorldDBExecute(string.format([[
        INSERT INTO %s (account_id, day, rerolls) VALUES (%u, '%s', %u) AS new
        ON DUPLICATE KEY UPDATE rerolls = new.rerolls
    ]], CONFIG.DAY_TABLE, accountId, acc.day, acc.rerolls))
    player:SendBroadcastMessage(string.format("%sNew contract:|r %s", CONFIG.COLOR, t.text))
    PushAccount(accountId)
    return nil
end

-- ---------------------------------------------------------
-- Login / logout / timers
-- ---------------------------------------------------------

local function OnLogin(event, player)
    local acc = GetAccount(player:GetAccountId(), player)
    acc.online = acc.online + 1
    Push(player)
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

-- A new contract day: online accounts get new contracts.
local lastDay = Today()
local function CheckDay()
    local day = Today()
    if day == lastDay then
        return
    end
    lastDay = day
    for _, p in ipairs(GetPlayersInWorld() or {}) do
        GetAccount(p:GetAccountId(), p)          -- reloads/draws for the new day
        p:SendBroadcastMessage(CONFIG.COLOR .. "New contracts are in. Check the Book of Grudges.|r")
        Push(p)
    end
end

local count = LoadTemplates()

RegisterPlayerEvent(PLAYER_EVENT_ON_LOGIN, OnLogin)
RegisterPlayerEvent(PLAYER_EVENT_ON_LOGOUT, OnLogout)
RegisterPlayerEvent(PLAYER_EVENT_ON_KILL_CREATURE, OnKillCreature)
RegisterPlayerEvent(PLAYER_EVENT_ON_PET_KILL, OnKillCreature)
RegisterPlayerEvent(PLAYER_EVENT_ON_COMPLETE_QUEST, OnCompleteQuest)
RegisterPlayerEvent(PLAYER_EVENT_ON_LOOT_ITEM, OnLootItem)
RegisterPlayerEvent(PLAYER_EVENT_ON_LOOT_MONEY, OnLootMoney)
RegisterPlayerEvent(PLAYER_EVENT_ON_DUEL_END, OnDuelEnd)
RegisterBGEvent(BG_EVENT_ON_END, OnBgEnd)
CreateLuaEvent(SaveAll, CONFIG.SAVE_SECONDS * 1000, 0)
CreateLuaEvent(CheckDay, CONFIG.DAY_CHECK_SECONDS * 1000, 0)

-- After .reload ale: players already online.
for _, p in ipairs(GetPlayersInWorld() or {}) do
    local acc = GetAccount(p:GetAccountId(), p)
    acc.online = acc.online + 1
end

if AIO then
    local handlers = AIO.AddHandlers("ContractUI", {})
    local last = {}
    function handlers.Reroll(player, slot)
        if not player then
            return
        end
        local guid = player:GetGUIDLow()
        local now = os.clock()
        if last[guid] and now - last[guid] < 1 then
            return
        end
        last[guid] = now
        local problem = Reroll(player, slot)
        if problem then
            player:SendBroadcastMessage(CONFIG.COLOR .. "Contracts: " .. problem .. "|r")
            AIO.Handle(player, "ContractUI", "Refused", problem)
        end
    end

    AIO.AddOnInit(function(msg, player)
        if player then
            msg:Add("ContractUI", "Update", State(player))
        end
        return msg
    end)

    for _, p in ipairs(GetPlayersInWorld() or {}) do
        Push(p)
    end
end

PrintInfo(string.format("[Contracts] Loaded: %d contract types, day %s.", count, Today()))

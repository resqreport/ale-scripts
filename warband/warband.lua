-- =========================================================
-- THE WAR TABLE (warband) - server rules
-- AzerothCore + ALE (+ AIO for the UI, stage 4)
--
-- Each CHARACTER has a roster of Cutthroats (companions) and a
-- daily board of missions. Send 1-3 idle cutthroats on a board
-- mission; it runs in the background (also while offline). When
-- it ends, collect: one roll against the chance frozen at start,
-- then Plunder, gold and (stage 3) items; cutthroats earn XP and
-- level up.
--
-- The database is the only truth (Flask will act on it later):
--   * nothing about companions/missions/Plunder is cached here;
--     every action reads and writes the DB synchronously
--     (WorldDBQuery runs writes too and returns after they are
--     done, so the next read always sees them);
--   * only this script changes those rows. Flask inserts into
--     warband_requests; the tick applies each request with the
--     same rules as a click in game and writes back the result.
--     One Lua state, one action at a time: no double sends.
--
-- Database: acore_scripts.warband_* (warband/sql/warband_install.sql)
-- Design:   knowledge base, systems/warband/DESIGN.md
-- Depends on: utilities/chat_utils.lua (herald for mail)
-- =========================================================

local CONFIG = {
    ENABLED = true,

    RESET_HOUR = 6,              -- the board day starts at 06:00 server time
    BOARD_SLOTS = 5,             -- missions on offer per day
    REROLLS_PER_DAY = 1,         -- free rerolls of the board's open offers
    REROLL_PLUNDER = 25,         -- price of each extra reroll (0 = no extra rerolls)
    MAX_RUNNING = 3,             -- missions out at once
    DAILY_MISSIONS = 10,         -- missions a character can send per board day (user, 2026-12-01);
                                 -- collecting one refills its offer until this many were sent
    MAX_COMPANIONS = 20,         -- roster size
    MAX_LEVEL = 20,              -- companion level cap

    -- Missions on the board: from (best companion level - LEVEL_BELOW)
    -- to (best companion level + LEVEL_ABOVE).
    LEVEL_BELOW = 6,
    LEVEL_ABOVE = 2,

    -- Companion XP per mission; next level needs XP_PER_LEVEL x level.
    XP_SUCCESS = 100,
    XP_FAIL = 50,
    XP_PER_LEVEL = 100,

    -- Success chance (design doc): per companion
    --   PER_COMPANION + PER_LEVEL x (level + rarity bonus - mission level),
    --   clamped COMPANION_MIN..COMPANION_MAX; chance = BASE + sum,
    --   clamped CHANCE_MIN..CHANCE_MAX.
    CHANCE_BASE = 20,
    PER_COMPANION = 25,
    PER_LEVEL = 5,
    COMPANION_MIN = 0,
    COMPANION_MAX = 45,
    CHANCE_MIN = 5,
    CHANCE_MAX = 100,
    RARITY_BONUS = { [1] = 0, [2] = 3, [3] = 6 },
    -- v1.1: each seated companion whose specialty is the mission's type adds this.
    SPECIALTY_BONUS = 15,

    -- v1.1 danger (user's son: companions "die" and heal in an Infirmary).
    -- Per danger level: % chance per companion to be left for dead on a
    -- failure, and hours in the Infirmary. A success on a deadly mission
    -- still hurts each companion with DEADLY_SUCCESS_INJURY %.
    INJURY = { [1] = { chance = 50, hours = 2 }, [2] = { chance = 100, hours = 6 } },
    DEADLY_SUCCESS_INJURY = 10,
    HEAL_PLUNDER_PER_HOUR = 15,  -- heal now: this x hours left (rounded up)
    HEAL_MIN_PLUNDER = 5,

    MAX_LOOT_ITEMS = 3,          -- loot items per successful mission
    REALM_ID = 1,

    -- Items (warband/sql/warband_items_world.sql, acore_world): reused
    -- dead item ids, because the client takes bag icons from its own
    -- Item.dbc (new ids = red question mark). Checked at load: an item the
    -- server doesn't know is switched off, so its reward is skipped.
    XP_ITEM = 1268,                                           -- Bottled Bloodlust
    CONTRACT_ITEMS = { [1] = 842, [2] = 3513, [3] = 3504 },   -- Cutthroat's Contract by rarity

    -- Bottled Bloodlust: XP_ITEM_PERCENT of the drinker's current level
    -- (player_xp_for_level); at PLAYER_LEVEL_CAP honor + Plunder instead.
    PLAYER_LEVEL_CAP = 90,       -- keep in sync with MaxPlayerLevel (worldserver.conf)
    XP_ITEM_PERCENT = 10,
    XP_ITEM_CAP_HONOR = 50,
    XP_ITEM_CAP_PLUNDER = 10,
    XP_TABLE = "acore_world.player_xp_for_level",

    TICK_SECONDS = 10,           -- TESTING (user, 2026-12-01): normal 30. Finished missions + Flask requests
    -- TESTING (user, 2026-12-01): every mission lasts 1/TEST_TIME_DIVISOR
    -- of its time (60: 1 h -> 1 min, 30 min -> 30 s). Set to 1 when the
    -- user asks. Applies to missions sent after a .reload ale.
    TEST_TIME_DIVISOR = 60,
    REQUESTS_PER_TICK = 50,

    -- Development: the .wt command and the window only for GMs
    -- (rank GM_MIN_RANK+) until the user opens the War Table to players.
    COMMANDS_GM_ONLY = true,
    UI_GM_ONLY = true,
    GM_MIN_RANK = 2,
    COMMAND = "wt",

    MAIL_STATIONERY = 41,        -- MAIL_STATIONERY_DEFAULT (Mail.h)
    MAIL_SUBJECT = "War Table: {mission}",
    MAIL_TEXT = "{player},\n\nyour cutthroats are back from \"{mission}\" with your share. "
        .. "Count it before they do.\n\n- The War Table",

    COLOR = "|cffd4a017",

    T_COMPANION_TEMPLATES = "acore_scripts.warband_companion_templates",
    T_MISSION_TEMPLATES = "acore_scripts.warband_mission_templates",
    T_COMPANIONS = "acore_scripts.warband_companions",
    T_BOARD = "acore_scripts.warband_board",
    T_BOARD_DAYS = "acore_scripts.warband_board_days",
    T_MISSIONS = "acore_scripts.warband_missions",
    T_MISSION_COMPANIONS = "acore_scripts.warband_mission_companions",
    T_CURRENCY = "acore_scripts.warband_currency",
    T_REQUESTS = "acore_scripts.warband_requests",
    T_LOOT = "acore_scripts.warband_loot",
    -- Honor for offline characters: the Blood Zone's pending honor, paid at
    -- login by bloodzone/bloodzone.lua (PayPendingHonor).
    T_PENDING_HONOR = "acore_scripts.bloodzone_pending_honor",
}

local Warband = { CONFIG = CONFIG }

if not CONFIG.ENABLED then
    return Warband
end

local ChatUtils = require("chat_utils")
-- Marks of Blood go to the Blood Pact (optional: skipped without it).
local okPact, Pact = pcall(require, "pact")
if not okPact or type(Pact) ~= "table" then Pact = nil end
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
local PLAYER_EVENT_ON_LOGOUT = 4
local PLAYER_EVENT_ON_COMMAND = 42
local ITEM_EVENT_ON_USE = 2          -- (event, player, item, target); return false = no spell cast

local RARITY_NAMES = { [1] = "Common", [2] = "Rare", [3] = "Epic" }
local RARITY_COLORS = { [1] = "|cff1eff00", [2] = "|cff0070dd", [3] = "|cffa335ee" }
-- Races of the Alliance (TeamId 0); the rest are Horde (1).
local ALLIANCE_RACES = { [1] = true, [3] = true, [4] = true, [7] = true, [11] = true }

math.randomseed(os.time())

-- ---------------------------------------------------------
-- Small helpers
-- ---------------------------------------------------------

-- Synchronous SQL (reads and writes). Returns the ALEQuery or nil.
local function Sql(fmt, ...)
    return WorldDBQuery(string.format(fmt, ...))
end

local function Clamp(v, lo, hi)
    return math.max(lo, math.min(hi, v))
end

-- A whole number in [lo, hi], or nil.
local function Int(v, lo, hi)
    v = tonumber(v)
    if not v or v % 1 ~= 0 or v < lo or v > hi then
        return nil
    end
    return v
end

local function Fill(text, values)
    return (text:gsub("{(%w+)}", function(k)
        local v = values[k]
        return v ~= nil and tostring(v) or "{" .. k .. "}"
    end))
end

-- The board day: a date string, starting at RESET_HOUR.
local function Today()
    return os.date("%Y-%m-%d", os.time() - CONFIG.RESET_HOUR * 3600)
end

-- Unix time the current board day began (RESET_HOUR today or yesterday).
local function DayStart()
    local now = os.time()
    local t = os.date("*t", now)
    t.hour, t.min, t.sec = CONFIG.RESET_HOUR, 0, 0
    local start = os.time(t)
    if start > now then
        start = start - 86400
    end
    return start
end

-- Missions sent since the board day began.
local function SentToday(guid)
    local r = Sql("SELECT COUNT(*) FROM %s WHERE character_guid = %d AND started_at >= %d",
        CONFIG.T_MISSIONS, guid, DayStart())
    return r and r:GetUInt32(0) or 0
end
Warband.SentToday = SentToday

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

local function OnlinePlayer(guid)
    local p = GetPlayerByGUID(GetPlayerGUID(guid))
    if p and p:IsInWorld() then
        return p
    end
    return nil
end

local function XpNeeded(level)
    return CONFIG.XP_PER_LEVEL * level
end

-- Next free id of a table (only this script inserts into it).
local function NextId(tableName)
    local r = Sql("SELECT COALESCE(MAX(id), 0) + 1 FROM %s", tableName)
    return r and r:GetUInt32(0) or 1
end

-- ---------------------------------------------------------
-- Templates (config: cached at load, .reload ale after edits)
-- ---------------------------------------------------------

local companionTemplates = {}      -- id -> template
local companionsByRarity = {}      -- rarity -> { templates }
local missionTemplates = {}        -- id -> template
local missionList = {}
local lootGroups = {}               -- loot id -> { { entry, chance, min, max, name, quality } }

local function LoadTemplates()
    companionTemplates, companionsByRarity = {}, { [1] = {}, [2] = {}, [3] = {} }
    local r = Sql("SELECT id, name, rarity, icon, flavour, weight, enabled, specialty FROM %s",
        CONFIG.T_COMPANION_TEMPLATES)
    if r then
        repeat
            local t = {
                id = r:GetUInt32(0), name = r:GetString(1), rarity = Clamp(r:GetUInt32(2), 1, 3),
                icon = r:GetString(3), flavour = r:GetString(4), weight = r:GetUInt32(5),
                enabled = r:GetUInt32(6) == 1, specialty = r:GetString(7),
            }
            -- Disabled templates stay known (existing companions keep them),
            -- they just can't be drawn any more.
            companionTemplates[t.id] = t
            if t.enabled and t.weight > 0 then
                table.insert(companionsByRarity[t.rarity], t)
            end
        until not r:NextRow()
    end

    missionTemplates, missionList = {}, {}
    local m = Sql([[
        SELECT id, name, text, icon, level, duration_s, slots, plunder, gold, xp_items,
               contract_chance, contract_rarity, weight, enabled, type, danger, rare, marks, honor, loot_ids
        FROM %s
    ]], CONFIG.T_MISSION_TEMPLATES)
    if m then
        repeat
            local t = {
                id = m:GetUInt32(0), name = m:GetString(1), text = m:GetString(2), icon = m:GetString(3),
                level = m:GetUInt32(4),
                duration = math.max(10, math.floor(m:GetUInt32(5) / math.max(1, CONFIG.TEST_TIME_DIVISOR or 1))),
                slots = Clamp(m:GetUInt32(6), 1, 3),
                plunder = m:GetUInt32(7), gold = m:GetUInt32(8), xpItems = m:GetUInt32(9),
                contractChance = Clamp(m:GetUInt32(10), 0, 100), contractRarity = Clamp(m:GetUInt32(11), 1, 3),
                weight = m:GetUInt32(12), enabled = m:GetUInt32(13) == 1,
                type = m:GetString(14), danger = Clamp(m:GetUInt32(15), 0, 2), rare = m:GetUInt32(16) == 1,
                marks = m:GetUInt32(17), honor = m:GetUInt32(18), lootIds = {},
            }
            for g in m:GetString(19):gmatch("%d+") do table.insert(t.lootIds, tonumber(g)) end
            missionTemplates[t.id] = t
            if t.enabled and t.weight > 0 then
                table.insert(missionList, t)
            end
        until not m:NextRow()
    end

    -- Loot groups, with each item's name and quality for the window.
    lootGroups = {}
    local l = Sql([[
        SELECT l.loot_id, l.item_entry, l.chance, l.min_count, l.max_count, i.name, i.Quality
        FROM %s l JOIN acore_world.item_template i ON i.entry = l.item_entry
        ORDER BY l.loot_id, l.chance DESC
    ]], CONFIG.T_LOOT)
    if l then
        repeat
            local g = l:GetUInt32(0)
            lootGroups[g] = lootGroups[g] or {}
            table.insert(lootGroups[g], {
                entry = l:GetUInt32(1), chance = tonumber(l:GetString(2)) or 0,
                min = math.max(1, l:GetUInt32(3)), max = math.max(1, l:GetUInt32(4)),
                name = l:GetString(5), quality = l:GetUInt32(6),
            })
        until not l:NextRow()
    end

    local nc = #companionsByRarity[1] + #companionsByRarity[2] + #companionsByRarity[3]
    return nc, #missionList
end

local function WeightedPick(list, accept)
    local total = 0
    for _, t in ipairs(list) do
        if accept(t) then
            total = total + t.weight
        end
    end
    if total == 0 then
        return nil
    end
    local roll = math.random() * total
    for _, t in ipairs(list) do
        if accept(t) then
            roll = roll - t.weight
            if roll <= 0 then
                return t
            end
        end
    end
    return nil
end

-- ---------------------------------------------------------
-- Plunder
-- ---------------------------------------------------------

function Warband.GetPlunder(guid)
    local r = Sql("SELECT plunder FROM %s WHERE character_guid = %d", CONFIG.T_CURRENCY, guid)
    return r and r:GetUInt32(0) or 0
end

function Warband.AddPlunder(guid, amount)
    amount = math.floor(amount)
    if amount <= 0 then
        return
    end
    Sql([[
        INSERT INTO %s (character_guid, plunder) VALUES (%d, %d) AS new
        ON DUPLICATE KEY UPDATE plunder = %s.plunder + new.plunder
    ]], CONFIG.T_CURRENCY, guid, amount, CONFIG.T_CURRENCY)
end

-- true when paid.
local function SpendPlunder(guid, amount)
    if Warband.GetPlunder(guid) < amount then
        return false
    end
    Sql("UPDATE %s SET plunder = plunder - %d WHERE character_guid = %d AND plunder >= %d",
        CONFIG.T_CURRENCY, amount, guid, amount)
    return true
end

-- ---------------------------------------------------------
-- Companions
-- ---------------------------------------------------------

local function LoadCompanions(guid)
    local list, byId = {}, {}
    local r = Sql([[
        SELECT id, template_id, level, xp, status, mission_id, created_at, heals_at
        FROM %s WHERE character_guid = %d ORDER BY id
    ]], CONFIG.T_COMPANIONS, guid)
    local now = os.time()
    local healed = false
    if r then
        repeat
            local t = companionTemplates[r:GetUInt32(1)]
            local c = {
                id = r:GetUInt32(0), templateId = r:GetUInt32(1), level = r:GetUInt32(2), xp = r:GetUInt32(3),
                status = r:GetString(4), missionId = not r:IsNull(5) and r:GetUInt32(5) or nil,
                createdAt = r:GetUInt32(6),
                name = t and t.name or "Unknown", rarity = t and t.rarity or 1,
                icon = t and t.icon or "Interface\\Icons\\INV_Misc_QuestionMark", flavour = t and t.flavour or "",
                specialty = t and t.specialty or "assault",
                healsAt = not r:IsNull(7) and r:GetUInt32(7) or nil,
            }
            -- The Infirmary lets them go by themselves.
            if c.status == "infirmary" and (c.healsAt or 0) <= now then
                c.status, c.healsAt, healed = "idle", nil, true
            end
            if c.status == "infirmary" then
                c.healsIn = c.healsAt - now
                c.healCost = math.max(CONFIG.HEAL_MIN_PLUNDER,
                    CONFIG.HEAL_PLUNDER_PER_HOUR * math.ceil(c.healsIn * math.max(1, CONFIG.TEST_TIME_DIVISOR or 1) / 3600))
            end
            c.xpNeeded = XpNeeded(c.level)
            table.insert(list, c)
            byId[c.id] = c
        until not r:NextRow()
    end
    if healed then
        Sql("UPDATE %s SET status = 'idle', heals_at = NULL WHERE character_guid = %d AND status = 'infirmary' "
            .. "AND heals_at <= %d", CONFIG.T_COMPANIONS, guid, now)
    end
    return list, byId
end

local function CompanionCount(guid)
    local r = Sql("SELECT COUNT(*) FROM %s WHERE character_guid = %d", CONFIG.T_COMPANIONS, guid)
    return r and r:GetUInt32(0) or 0
end

-- Adds a random companion of a rarity. Returns the companion or nil, problem.
function Warband.AddCompanion(guid, rarity, source)
    rarity = Int(rarity, 1, 3)
    if not rarity then
        return nil, "No such rarity."
    end
    if CompanionCount(guid) >= CONFIG.MAX_COMPANIONS then
        return nil, string.format("Your roster is full (%d).", CONFIG.MAX_COMPANIONS)
    end
    local t = WeightedPick(companionsByRarity[rarity], function() return true end)
    if not t then
        return nil, "No " .. RARITY_NAMES[rarity] .. " cutthroats are available."
    end
    local id = NextId(CONFIG.T_COMPANIONS)
    Sql([[
        INSERT INTO %s (id, character_guid, template_id, level, xp, status, source, created_at)
        VALUES (%d, %d, %d, 1, 0, 'idle', '%s', %d)
    ]], CONFIG.T_COMPANIONS, id, guid, t.id, (tostring(source or "gm"):gsub("[^%w_]", "")), os.time())
    return { id = id, name = t.name, rarity = t.rarity, icon = t.icon }
end

-- Every character starts with one Common cutthroat (first time the
-- War Table is used, not at login).
local function EnsureStarter(guid)
    if CompanionCount(guid) == 0 then
        return Warband.AddCompanion(guid, 1, "starter")
    end
    return nil
end

-- ---------------------------------------------------------
-- Success chance
-- ---------------------------------------------------------

-- companions: list of { level, rarity, specialty }; returns chance (int %).
-- missionType (optional): a matching specialty adds SPECIALTY_BONUS.
function Warband.Chance(companions, missionLevel, missionType)
    local sum = 0
    for _, c in ipairs(companions) do
        local effective = c.level + (CONFIG.RARITY_BONUS[c.rarity] or 0) - missionLevel
        sum = sum + Clamp(CONFIG.PER_COMPANION + CONFIG.PER_LEVEL * effective,
            CONFIG.COMPANION_MIN, CONFIG.COMPANION_MAX)
        if missionType and c.specialty == missionType then
            sum = sum + CONFIG.SPECIALTY_BONUS
        end
    end
    return math.floor(Clamp(CONFIG.CHANCE_BASE + sum, CONFIG.CHANCE_MIN, CONFIG.CHANCE_MAX))
end

-- ---------------------------------------------------------
-- Board (5 offers a day)
-- ---------------------------------------------------------

local function BestLevel(companions)
    local best = 1
    for _, c in ipairs(companions) do
        best = math.max(best, c.level)
    end
    return best
end

local function DrawMission(best, exclude)
    local lo, hi = math.max(1, best - CONFIG.LEVEL_BELOW), best + CONFIG.LEVEL_ABOVE
    local t = WeightedPick(missionList, function(m)
        return not exclude[m.id] and m.level >= lo and m.level <= hi
    end)
    if t then
        return t
    end
    -- Too few templates in range (e.g. a new crew at level 1): the
    -- nearest levels, so the board is always full.
    local nearest
    for _, m in ipairs(missionList) do
        if not exclude[m.id] then
            local d = math.abs(m.level - best)
            nearest = (nearest == nil or d < nearest) and d or nearest
        end
    end
    if nearest == nil then
        return nil
    end
    return WeightedPick(missionList, function(m)
        return not exclude[m.id] and math.abs(m.level - best) == nearest
    end)
end

-- Today's board (drawn when missing). Returns { [slot] = offer }.
local function LoadBoard(guid, companions)
    local day = Today()
    local board, used = {}, {}
    -- With the state of the mission each sent offer became (running,
    -- ready, collected + success), so the window can say so.
    local r = Sql([[
        SELECT b.slot, b.template_id, b.mission_id, m.status, m.success, m.ends_at
        FROM %s b LEFT JOIN %s m ON m.id = b.mission_id
        WHERE b.character_guid = %d AND b.day = '%s'
    ]], CONFIG.T_BOARD, CONFIG.T_MISSIONS, guid, day)
    if r then
        repeat
            local slot, t = r:GetUInt32(0), missionTemplates[r:GetUInt32(1)]
            if t then
                local o = { slot = slot, template = t, missionId = not r:IsNull(2) and r:GetUInt32(2) or nil }
                if o.missionId and not r:IsNull(3) then
                    o.missionStatus = r:GetString(3)
                    if o.missionStatus == "running" and r:GetUInt32(5) <= os.time() then
                        o.missionStatus = "ready"
                    end
                    o.success = not r:IsNull(4) and r:GetUInt32(4) == 1 or nil
                end
                board[slot] = o
                used[t.id] = true
            end
        until not r:NextRow()
    end

    -- Collected offers get a new mission while sends are left today (also
    -- repairs offers collected while the window was closed, or by Flask).
    local sendsLeft = nil
    for slot = 1, CONFIG.BOARD_SLOTS do
        local o = board[slot]
        if o and o.missionStatus == "collected" then
            sendsLeft = sendsLeft or (CONFIG.DAILY_MISSIONS - SentToday(guid))
            if sendsLeft > 0 then
                board[slot] = nil
            end
        end
    end

    local best = BestLevel(companions)
    for slot = 1, CONFIG.BOARD_SLOTS do
        if not board[slot] then
            local t = DrawMission(best, used)
            if t then
                used[t.id] = true
                board[slot] = { slot = slot, template = t }
                Sql([[
                    INSERT INTO %s (character_guid, day, slot, template_id) VALUES (%d, '%s', %d, %d) AS new
                    ON DUPLICATE KEY UPDATE template_id = new.template_id, mission_id = NULL
                ]], CONFIG.T_BOARD, guid, day, slot, t.id)
            end
        end
    end
    return board, day
end

local function RerollsUsed(guid, day)
    local r = Sql("SELECT rerolls FROM %s WHERE character_guid = %d AND day = '%s'", CONFIG.T_BOARD_DAYS, guid, day)
    return r and r:GetUInt32(0) or 0
end

-- New offers for every open (not sent) slot. Returns nil or a problem.
function Warband.Reroll(guid)
    local companions = LoadCompanions(guid)
    local board, day = LoadBoard(guid, companions)
    local used = RerollsUsed(guid, day)
    local paid = 0
    if used >= CONFIG.REROLLS_PER_DAY then
        if CONFIG.REROLL_PLUNDER <= 0 then
            return "No rerolls left today."
        end
        if not SpendPlunder(guid, CONFIG.REROLL_PLUNDER) then
            return string.format("No free reroll left; another costs %d Plunder.", CONFIG.REROLL_PLUNDER)
        end
        paid = CONFIG.REROLL_PLUNDER
    end

    -- Offers that are sent stay; exclude everything on the board.
    local exclude = {}
    for _, o in pairs(board) do exclude[o.template.id] = true end
    local best = BestLevel(companions)
    local changed = 0
    for slot = 1, CONFIG.BOARD_SLOTS do
        local o = board[slot]
        if o and not o.missionId then
            local t = DrawMission(best, exclude)
            if t then
                exclude[t.id] = true
                changed = changed + 1
                Sql("UPDATE %s SET template_id = %d WHERE character_guid = %d AND day = '%s' AND slot = %d",
                    CONFIG.T_BOARD, t.id, guid, day, slot)
            end
        end
    end
    if changed == 0 then
        if paid > 0 then
            Warband.AddPlunder(guid, paid)     -- refund
        end
        return "Nothing to reroll: every offer is already sent."
    end
    Sql([[
        INSERT INTO %s (character_guid, day, rerolls) VALUES (%d, '%s', 1) AS new
        ON DUPLICATE KEY UPDATE rerolls = %s.rerolls + 1
    ]], CONFIG.T_BOARD_DAYS, guid, day, CONFIG.T_BOARD_DAYS)
    return nil, changed, paid
end

-- ---------------------------------------------------------
-- Missions
-- ---------------------------------------------------------

local function LoadMissions(guid)
    local list = {}
    local r = Sql([[
        SELECT id, template_id, started_at, ends_at, chance, status
        FROM %s WHERE character_guid = %d AND status IN ('running', 'ready') ORDER BY ends_at
    ]], CONFIG.T_MISSIONS, guid)
    if r then
        repeat
            local t = missionTemplates[r:GetUInt32(1)]
            table.insert(list, {
                id = r:GetUInt32(0), template = t, startedAt = r:GetUInt32(2), endsAt = r:GetUInt32(3),
                chance = r:GetUInt32(4), status = r:GetString(5), companions = {},
            })
        until not r:NextRow()
    end
    return list
end

-- Parses "4,7,9" or a table into a list of unique whole numbers.
local function ParseIds(ids)
    local list, seen = {}, {}
    if type(ids) == "string" then
        -- digits separated by commas (Lua patterns can't repeat a group)
        local compact = ids:gsub("%s", "")
        if not compact:match("^%d[%d,]*$") or compact:find(",,", 1, true) or compact:sub(-1) == "," then
            return nil
        end
        local t = {}
        for n in ids:gmatch("%d+") do table.insert(t, n) end
        ids = t
    end
    if type(ids) ~= "table" then
        return nil
    end
    for _, v in ipairs(ids) do
        local id = Int(v, 1, 4294967295)
        if not id or seen[id] then
            return nil
        end
        seen[id] = true
        table.insert(list, id)
    end
    return list
end

-- Checks a send; returns offer, chosen companions, chance or nil, problem.
local function CheckSend(guid, slot, ids)
    slot = Int(slot, 1, CONFIG.BOARD_SLOTS)
    if not slot then
        return nil, "No such mission on your board."
    end
    ids = ParseIds(ids)
    if not ids or #ids == 0 then
        return nil, "Pick at least one cutthroat."
    end
    local companions, byId = LoadCompanions(guid)
    local board = LoadBoard(guid, companions)
    local offer = board[slot]
    if not offer then
        return nil, "No such mission on your board."
    end
    if offer.missionId then
        return nil, "That mission is already under way."
    end
    if #ids > offer.template.slots then
        return nil, string.format("%s takes at most %d cutthroat%s.", offer.template.name,
            offer.template.slots, offer.template.slots == 1 and "" or "s")
    end
    local chosen = {}
    for _, id in ipairs(ids) do
        local c = byId[id]
        if not c then
            return nil, "That cutthroat isn't yours."
        end
        if c.status == "infirmary" then
            return nil, c.name .. " is in the Infirmary."
        end
        if c.status ~= "idle" then
            return nil, c.name .. " is busy."
        end
        table.insert(chosen, c)
    end
    return offer, chosen, Warband.Chance(chosen, offer.template.level, offer.template.type)
end

-- Preview for the UI: chance or nil, problem (nothing is written
-- except a missing board/starter).
function Warband.Preview(guid, slot, ids)
    local offer, chosen, chance = CheckSend(guid, slot, ids)
    if not offer then
        return nil, chosen
    end
    return chance
end

-- Sends a mission. Returns mission table or nil, problem.
function Warband.Start(guid, slot, ids, source)
    local offer, chosen, chance = CheckSend(guid, slot, ids)
    if not offer then
        return nil, chosen
    end
    if SentToday(guid) >= CONFIG.DAILY_MISSIONS then
        return nil, string.format("Your crew already went out %d times today. New board in %s.",
            CONFIG.DAILY_MISSIONS, math.floor(SecondsToReset() / 3600) .. " h")
    end
    local running = Sql("SELECT COUNT(*) FROM %s WHERE character_guid = %d AND status IN ('running', 'ready')",
        CONFIG.T_MISSIONS, guid)
    if running and running:GetUInt32(0) >= CONFIG.MAX_RUNNING then
        return nil, string.format("You already have %d missions out. Collect one first.", CONFIG.MAX_RUNNING)
    end

    local t = offer.template
    local now = os.time()
    local id = NextId(CONFIG.T_MISSIONS)
    Sql([[
        INSERT INTO %s (id, character_guid, template_id, started_at, ends_at, chance, status, source)
        VALUES (%d, %d, %d, %d, %d, %d, 'running', '%s')
    ]], CONFIG.T_MISSIONS, id, guid, t.id, now, now + t.duration, chance, source == "flask" and "flask" or "game")
    for _, c in ipairs(chosen) do
        Sql("INSERT INTO %s (mission_id, companion_id, level_at_start) VALUES (%d, %d, %d)",
            CONFIG.T_MISSION_COMPANIONS, id, c.id, c.level)
        Sql("UPDATE %s SET status = 'mission', mission_id = %d WHERE id = %d AND character_guid = %d",
            CONFIG.T_COMPANIONS, id, c.id, guid)
    end
    Sql("UPDATE %s SET mission_id = %d WHERE character_guid = %d AND day = '%s' AND slot = %d",
        CONFIG.T_BOARD, id, guid, Today(), offer.slot)
    return { id = id, name = t.name, chance = chance, endsAt = now + t.duration, companions = chosen }
end

-- ---------------------------------------------------------
-- Rewards
-- ---------------------------------------------------------

local function TeamOf(guid)
    local r = CharDBQuery(string.format("SELECT race, name FROM characters WHERE guid = %d", guid))
    if not r then
        return nil
    end
    return ALLIANCE_RACES[r:GetUInt32(0)] and 0 or 1, r:GetString(1)
end

-- Gold and items: online = directly (items by mail if bags are full),
-- offline = one letter from the faction's herald.
local function Deliver(guid, missionName, gold, items)
    local player = OnlinePlayer(guid)
    local mailItems = {}
    if player then
        if gold > 0 then
            player:ModifyMoney(gold * 10000)
            gold = 0
        end
        for _, it in ipairs(items) do
            if not player:AddItem(it.entry, it.count) then
                table.insert(mailItems, it)
            end
        end
    else
        mailItems = items
    end
    if gold <= 0 and #mailItems == 0 then
        return
    end
    local team, name = TeamOf(guid)
    if not team then
        return
    end
    local herald = ChatUtils.GetHeraldForTeam(team)
    local values = { player = name, mission = missionName }
    local args = {
        Fill(CONFIG.MAIL_SUBJECT, values), Fill(CONFIG.MAIL_TEXT, values),
        guid, herald and herald.guidLow or 0, CONFIG.MAIL_STATIONERY, 0, gold * 10000, 0,
    }
    for _, it in ipairs(mailItems) do
        table.insert(args, it.entry)
        table.insert(args, it.count)
    end
    SendMail(unpack(args))
end

-- Honor: online = now; offline = the Blood Zone's pending honor (paid at
-- the next login by bloodzone.lua).
local function GiveHonor(guid, honor)
    if honor <= 0 then
        return
    end
    local player = OnlinePlayer(guid)
    if player then
        player:ModifyHonorPoints(honor)
        return
    end
    Sql([[
        INSERT INTO %s (realm_id, character_guid, honor) VALUES (%d, %d, %d) AS new
        ON DUPLICATE KEY UPDATE honor = %s.honor + new.honor
    ]], CONFIG.T_PENDING_HONOR, CONFIG.REALM_ID, guid, honor, CONFIG.T_PENDING_HONOR)
end

-- Marks of Blood to the character's account (Pact writes offline accounts
-- straight to the database).
local function GiveMarks(guid, marks)
    if marks <= 0 or not Pact or not Pact.AddMarksToAccount then
        return false
    end
    local r = CharDBQuery(string.format("SELECT account FROM characters WHERE guid = %d", guid))
    if not r then
        return false
    end
    Pact.AddMarksToAccount(r:GetUInt32(0), marks, "War Table", true)
    return true
end

-- Loot: every item of the mission's groups rolls on its own; at most
-- MAX_LOOT_ITEMS, in a random order so no group always wins.
local function RollLoot(t)
    local pool = {}
    for _, g in ipairs(t.lootIds or {}) do
        for _, e in ipairs(lootGroups[g] or {}) do table.insert(pool, e) end
    end
    for i = #pool, 2, -1 do
        local j = math.random(1, i)
        pool[i], pool[j] = pool[j], pool[i]
    end
    local items = {}
    for _, e in ipairs(pool) do
        if #items >= CONFIG.MAX_LOOT_ITEMS then break end
        if math.random() * 100 < e.chance then
            table.insert(items, { entry = e.entry, count = math.random(e.min, e.max), name = e.name,
                quality = e.quality })
        end
    end
    return items
end

-- After collecting: today's offer that became this mission gets a new
-- mission while sends are left (LoadBoard does the refill, in one place).
-- true = the offer is open again.
local function RefillOffer(guid, missionId)
    local r = Sql("SELECT slot FROM %s WHERE character_guid = %d AND day = '%s' AND mission_id = %d",
        CONFIG.T_BOARD, guid, Today(), missionId)
    if not r then
        return false
    end
    local slot = r:GetUInt32(0)
    local board = LoadBoard(guid, LoadCompanions(guid))
    return board[slot] ~= nil and board[slot].missionId == nil
end

-- Collects a finished mission. Returns result table or nil, problem.
function Warband.Collect(guid, missionId)
    missionId = Int(missionId, 1, 4294967295)
    if not missionId then
        return nil, "No such mission."
    end
    local r = Sql("SELECT template_id, ends_at, chance, status FROM %s WHERE id = %d AND character_guid = %d",
        CONFIG.T_MISSIONS, missionId, guid)
    if not r then
        return nil, "No such mission."
    end
    local t = missionTemplates[r:GetUInt32(0)]
    local endsAt, chance, status = r:GetUInt32(1), r:GetUInt32(2), r:GetString(3)
    local now = os.time()
    if status == "collected" then
        return nil, "Already collected."
    end
    if endsAt > now then
        return nil, string.format("Not back yet (%d min left).", math.ceil((endsAt - now) / 60))
    end
    if not t then
        return nil, "That mission no longer exists. Ask a GM."
    end

    -- Claim it first, so it can never pay twice.
    Sql("UPDATE %s SET status = 'collected', collected_at = %d WHERE id = %d", CONFIG.T_MISSIONS, now, missionId)

    local success = math.random(1, 100) <= chance
    local result = { id = missionId, templateId = t.id, name = t.name, icon = t.icon, chance = chance,
        success = success, type = t.type, danger = t.danger, rare = t.rare,
        plunder = 0, gold = 0, marks = 0, honor = 0, items = {}, companions = {} }

    if success then
        result.plunder, result.gold = t.plunder, t.gold
        if t.plunder > 0 then
            Warband.AddPlunder(guid, t.plunder)
        end
        if t.marks > 0 and GiveMarks(guid, t.marks) then
            result.marks = t.marks
        end
        if t.honor > 0 then
            GiveHonor(guid, t.honor)
            result.honor = t.honor
        end
        for _, it in ipairs(RollLoot(t)) do
            table.insert(result.items, it)
        end
        if t.xpItems > 0 and CONFIG.XP_ITEM then
            table.insert(result.items, { entry = CONFIG.XP_ITEM, count = t.xpItems, name = "Bottled Bloodlust" })
        end
        local contractItem = CONFIG.CONTRACT_ITEMS[t.contractRarity]
        if t.contractChance > 0 and contractItem and math.random(1, 100) <= t.contractChance then
            table.insert(result.items, { entry = contractItem, count = 1,
                name = RARITY_NAMES[t.contractRarity] .. " Cutthroat's Contract" })
        end
        Deliver(guid, t.name, t.gold, result.items)
    end
    Sql("UPDATE %s SET success = %d WHERE id = %d", CONFIG.T_MISSIONS, success and 1 or 0, missionId)

    -- Companion XP and levels; everyone comes home idle, or in the
    -- Infirmary after a dangerous job.
    local gain = success and CONFIG.XP_SUCCESS or CONFIG.XP_FAIL
    local injury = CONFIG.INJURY[t.danger]
    local hurtChance = 0
    if injury then
        hurtChance = success and (t.danger == 2 and CONFIG.DEADLY_SUCCESS_INJURY or 0) or injury.chance
    end
    local hurtSeconds = injury and math.max(10, math.floor(injury.hours * 3600 /
        math.max(1, CONFIG.TEST_TIME_DIVISOR or 1))) or 0
    local c = Sql([[
        SELECT c.id, c.template_id, c.level, c.xp FROM %s mc JOIN %s c ON c.id = mc.companion_id
        WHERE mc.mission_id = %d
    ]], CONFIG.T_MISSION_COMPANIONS, CONFIG.T_COMPANIONS, missionId)
    if c then
        repeat
            local id, tpl, level, xp = c:GetUInt32(0), companionTemplates[c:GetUInt32(1)], c:GetUInt32(2), c:GetUInt32(3)
            local before, got = level, 0
            if level < CONFIG.MAX_LEVEL then
                got = gain
                xp = xp + gain
                while level < CONFIG.MAX_LEVEL and xp >= XpNeeded(level) do
                    xp = xp - XpNeeded(level)
                    level = level + 1
                end
                if level >= CONFIG.MAX_LEVEL then
                    xp = 0
                end
            end
            local hurt = hurtChance > 0 and math.random(1, 100) <= hurtChance
            table.insert(result.companions, { id = id, name = tpl and tpl.name or "?", xp = got,
                levelBefore = before, level = level, xpNow = xp, xpNeeded = XpNeeded(level),
                maxed = level >= CONFIG.MAX_LEVEL, rarity = tpl and tpl.rarity or 1,
                icon = tpl and tpl.icon or "Interface\\Icons\\INV_Misc_QuestionMark",
                injured = hurt or nil, healsIn = hurt and hurtSeconds or nil })
            if hurt then
                Sql("UPDATE %s SET level = %d, xp = %d, status = 'infirmary', mission_id = NULL, heals_at = %d "
                    .. "WHERE id = %d", CONFIG.T_COMPANIONS, level, xp, now + hurtSeconds, id)
            else
                Sql("UPDATE %s SET level = %d, xp = %d, status = 'idle', mission_id = NULL WHERE id = %d",
                    CONFIG.T_COMPANIONS, level, xp, id)
            end
            Sql("UPDATE %s SET xp_gained = %d, injured = %d WHERE mission_id = %d AND companion_id = %d",
                CONFIG.T_MISSION_COMPANIONS, got, hurt and 1 or 0, missionId, id)
        until not c:NextRow()
    end
    result.refilled = RefillOffer(guid, missionId)
    return result
end

-- Pay the Infirmary to heal a companion now. Returns Plunder paid or nil, problem.
function Warband.Heal(guid, companionId)
    companionId = Int(companionId, 1, 4294967295)
    local _, byId = LoadCompanions(guid)
    local c = companionId and byId[companionId]
    if not c then
        return nil, "That cutthroat isn't yours."
    end
    if c.status ~= "infirmary" then
        return nil, c.name .. " doesn't need a doctor."
    end
    if not SpendPlunder(guid, c.healCost) then
        return nil, string.format("The doctor wants %d Plunder. You have %d.", c.healCost, Warband.GetPlunder(guid))
    end
    Sql("UPDATE %s SET status = 'idle', heals_at = NULL WHERE id = %d AND character_guid = %d AND status = 'infirmary'",
        CONFIG.T_COMPANIONS, companionId, guid)
    return c.healCost, c.name
end

-- One line for chat / the Flask result column.
local function ResultText(res)
    local parts = {}
    if res.success then
        table.insert(parts, "Success")
        if res.plunder > 0 then table.insert(parts, "+" .. res.plunder .. " Plunder") end
        if res.gold > 0 then table.insert(parts, "+" .. res.gold .. " gold") end
        if (res.marks or 0) > 0 then table.insert(parts, "+" .. res.marks .. " Marks") end
        if (res.honor or 0) > 0 then table.insert(parts, "+" .. res.honor .. " honor") end
        for _, it in ipairs(res.items) do table.insert(parts, it.count .. "x " .. (it.name or ("item " .. it.entry))) end
    else
        table.insert(parts, "Failed")
    end
    for _, c in ipairs(res.companions) do
        if c.level > c.levelBefore then
            table.insert(parts, c.name .. " reached level " .. c.level)
        end
        if c.injured then
            table.insert(parts, c.name .. " was left for dead (Infirmary)")
        end
    end
    return table.concat(parts, ", ")
end
Warband.ResultText = ResultText

-- ---------------------------------------------------------
-- State (UI and the .wt command)
-- ---------------------------------------------------------

function Warband.GetState(guid)
    local starter = EnsureStarter(guid)
    local companions, byId = LoadCompanions(guid)
    local board, day = LoadBoard(guid, companions)
    local missions = LoadMissions(guid)
    local now = os.time()

    local c = Sql([[
        SELECT mc.mission_id, mc.companion_id FROM %s mc JOIN %s m ON m.id = mc.mission_id
        WHERE m.character_guid = %d AND m.status IN ('running', 'ready')
    ]], CONFIG.T_MISSION_COMPANIONS, CONFIG.T_MISSIONS, guid)
    local missionById = {}
    for _, m in ipairs(missions) do missionById[m.id] = m end
    if c then
        repeat
            local m = missionById[c:GetUInt32(0)]
            if m then table.insert(m.companions, c:GetUInt32(1)) end
        until not c:NextRow()
    end

    local offers = {}
    for slot = 1, CONFIG.BOARD_SLOTS do
        local o = board[slot]
        if o then
            local t = o.template
            table.insert(offers, {
                slot = slot, taken = o.missionId ~= nil, missionId = o.missionId, missionStatus = o.missionStatus,
                success = o.success, templateId = t.id, name = t.name, text = t.text,
                icon = t.icon, level = t.level, duration = t.duration, slots = t.slots, plunder = t.plunder,
                gold = t.gold, xpItems = t.xpItems, contractChance = t.contractChance, contractRarity = t.contractRarity,
                type = t.type, danger = t.danger, rare = t.rare, marks = (Pact and t.marks) or 0, honor = t.honor,
                loot = (function()
                    local list = {}
                    for _, g in ipairs(t.lootIds) do
                        for _, e in ipairs(lootGroups[g] or {}) do
                            table.insert(list, { entry = e.entry, name = e.name, quality = e.quality,
                                chance = e.chance, min = e.min, max = e.max })
                        end
                    end
                    return list
                end)(),
            })
        end
    end

    local out = {}
    for _, m in ipairs(missions) do
        local t = m.template
        table.insert(out, {
            id = m.id, name = t and t.name or "?", icon = t and t.icon or "", chance = m.chance,
            endsIn = math.max(0, m.endsAt - now), duration = m.endsAt - m.startedAt,
            ready = m.status == "ready" or m.endsAt <= now, companions = m.companions,
        })
    end

    local used = RerollsUsed(guid, day)
    return {
        plunder = Warband.GetPlunder(guid),
        companions = companions,
        board = offers,
        missions = out,
        day = day,
        resetIn = SecondsToReset(),
        rerollsLeft = math.max(0, CONFIG.REROLLS_PER_DAY - used),
        rerollPrice = CONFIG.REROLL_PLUNDER,
        sentToday = SentToday(guid),
        today = (function()
            local h = { sent = 0, success = 0, failed = 0, plunder = 0, gold = 0 }
            local q = Sql([[
                SELECT COUNT(*), COALESCE(SUM(m.success = 1), 0), COALESCE(SUM(m.success = 0), 0),
                       COALESCE(SUM(IF(m.success = 1, t.plunder, 0)), 0), COALESCE(SUM(IF(m.success = 1, t.gold, 0)), 0)
                FROM %s m JOIN %s t ON t.id = m.template_id
                WHERE m.character_guid = %d AND m.started_at >= %d
            ]], CONFIG.T_MISSIONS, CONFIG.T_MISSION_TEMPLATES, guid, DayStart())
            if q then
                h.sent, h.success, h.failed = q:GetUInt32(0), q:GetUInt32(1), q:GetUInt32(2)
                h.plunder, h.gold = q:GetUInt32(3), q:GetUInt32(4)
            end
            return h
        end)(),
        dailyMissions = CONFIG.DAILY_MISSIONS,
        maxRunning = CONFIG.MAX_RUNNING,
        maxCompanions = CONFIG.MAX_COMPANIONS,
        maxLevel = CONFIG.MAX_LEVEL,
        maxLoot = CONFIG.MAX_LOOT_ITEMS,
        specialtyBonus = CONFIG.SPECIALTY_BONUS,
        injury = { [1] = CONFIG.INJURY[1], [2] = CONFIG.INJURY[2], deadlySuccess = CONFIG.DEADLY_SUCCESS_INJURY,
            divisor = math.max(1, CONFIG.TEST_TIME_DIVISOR or 1) },
        newStarter = starter and starter.name or nil,
    }
end

-- UI refresh hook (stage 4 sets it); never fails the caller.
local pushListeners = {}
function Warband.OnChanged(fn)
    table.insert(pushListeners, fn)
end

local function Changed(guid)
    local player = OnlinePlayer(guid)
    if not player then
        return
    end
    for _, fn in ipairs(pushListeners) do
        local ok, err = pcall(fn, player)
        if not ok then
            PrintError("[Warband] change listener failed: " .. tostring(err))
        end
    end
end

-- ---------------------------------------------------------
-- Tick: finished missions, Flask requests
-- ---------------------------------------------------------

local function MarkFinished()
    local now = os.time()
    local r = Sql("SELECT id, character_guid, template_id FROM %s WHERE status = 'running' AND ends_at <= %d",
        CONFIG.T_MISSIONS, now)
    if not r then
        return
    end
    local done = {}
    repeat
        table.insert(done, { id = r:GetUInt32(0), guid = r:GetUInt32(1), template = missionTemplates[r:GetUInt32(2)] })
    until not r:NextRow()
    for _, m in ipairs(done) do
        Sql("UPDATE %s SET status = 'ready' WHERE id = %d AND status = 'running'", CONFIG.T_MISSIONS, m.id)
        local player = OnlinePlayer(m.guid)
        if player then
            local name = m.template and m.template.name or "a mission"
            -- A client that has the window's data shows this toast itself
            -- at the exact second (addons/warband_ui.lua); others get ours.
            local clientToasts = Warband.ClientToasts and Warband.ClientToasts(m.guid)
            local toasted = clientToasts or okToast and Toast.Send(player, {
                kicker = "MISSION COMPLETE", title = name,
                icon = m.template and m.template.icon or nil, rewards = {}, section = "warband", page = 1,
            })
            if not toasted then
                player:SendBroadcastMessage(string.format("%s[War Table]|r Your cutthroats are back from %s. "
                    .. "Collect their haul.", CONFIG.COLOR, name))
            end
            Changed(m.guid)
        end
    end
end

local function CharacterExists(guid)
    return CharDBQuery(string.format("SELECT 1 FROM characters WHERE guid = %d", guid)) ~= nil
end

local function ProcessRequests()
    local r = Sql([[
        SELECT id, character_guid, action, board_slot, mission_id, companion_ids
        FROM %s WHERE status = 'pending' ORDER BY id LIMIT %d
    ]], CONFIG.T_REQUESTS, CONFIG.REQUESTS_PER_TICK)
    if not r then
        return
    end
    local list = {}
    repeat
        table.insert(list, {
            id = r:GetString(0), guid = r:GetUInt32(1), action = r:GetString(2),
            slot = not r:IsNull(3) and r:GetUInt32(3) or nil,
            missionId = not r:IsNull(4) and r:GetUInt32(4) or nil,
            ids = not r:IsNull(5) and r:GetString(5) or nil,
        })
    until not r:NextRow()

    for _, q in ipairs(list) do
        local ok, problem, text = true, nil, nil
        if not CharacterExists(q.guid) then
            ok, problem = false, "No such character."
        elseif q.action == "start" then
            local m, why = Warband.Start(q.guid, q.slot, q.ids or "", "flask")
            if m then
                text = string.format("Sent on %s (%d%%), back in %d min.", m.name, m.chance,
                    math.ceil((m.endsAt - os.time()) / 60))
            else
                ok, problem = false, why
            end
        elseif q.action == "collect" then
            local res, why = Warband.Collect(q.guid, q.missionId)
            if res then
                text = ResultText(res)
            else
                ok, problem = false, why
            end
        elseif q.action == "heal" then
            local paid, who = Warband.Heal(q.guid, q.ids and q.ids:match("^%s*(%d+)%s*$"))
            if paid then
                text = string.format("%s healed for %d Plunder.", who, paid)
            else
                ok, problem = false, who
            end
        elseif q.action == "reroll" then
            local why, changed = Warband.Reroll(q.guid)
            if why then
                ok, problem = false, why
            else
                text = changed .. " new offers."
            end
        else
            ok, problem = false, "Unknown action."
        end
        local result = (ok and text or problem or ""):sub(1, 255):gsub("\\", "\\\\"):gsub("'", "''")
        Sql("UPDATE %s SET status = '%s', result = '%s', processed_at = %d WHERE id = %s",
            CONFIG.T_REQUESTS, ok and "done" or "rejected", result, os.time(), q.id)
        if ok then
            Changed(q.guid)
        end
    end
end

local function Tick()
    local ok, err = pcall(MarkFinished)
    if not ok then
        PrintError("[Warband] tick (missions) failed: " .. tostring(err))
    end
    ok, err = pcall(ProcessRequests)
    if not ok then
        PrintError("[Warband] tick (requests) failed: " .. tostring(err))
    end
end

-- ---------------------------------------------------------
-- Items: contracts and Bottled Bloodlust (right-click)
-- ---------------------------------------------------------

local function UseContract(rarity)
    return function(event, player, item)
        local guid = player:GetGUIDLow()
        local c, why = Warband.AddCompanion(guid, rarity, "contract")
        if not c then
            player:SendBroadcastMessage(CONFIG.COLOR .. "[War Table]|r " .. why)
            return false                     -- item kept
        end
        player:RemoveItem(item, 1)
        player:SendBroadcastMessage(string.format("%s[War Table]|r %s%s|r (%s) signs the contract and joins "
            .. "your crew.", CONFIG.COLOR, RARITY_COLORS[c.rarity], c.name, RARITY_NAMES[c.rarity]))
        Changed(guid)
        return false
    end
end

local function UseXpItem(event, player, item)
    local guid, level = player:GetGUIDLow(), player:GetLevel()
    if level >= CONFIG.PLAYER_LEVEL_CAP then
        player:RemoveItem(item, 1)
        if CONFIG.XP_ITEM_CAP_HONOR > 0 then
            player:ModifyHonorPoints(CONFIG.XP_ITEM_CAP_HONOR)
        end
        Warband.AddPlunder(guid, CONFIG.XP_ITEM_CAP_PLUNDER)
        player:SendBroadcastMessage(string.format("%s[War Table]|r Nothing left to learn. +%d honor, +%d Plunder.",
            CONFIG.COLOR, CONFIG.XP_ITEM_CAP_HONOR, CONFIG.XP_ITEM_CAP_PLUNDER))
        Changed(guid)
        return false
    end
    local r = Sql("SELECT Experience FROM %s WHERE Level = %d", CONFIG.XP_TABLE, level)
    local xp = r and math.floor(r:GetUInt32(0) * CONFIG.XP_ITEM_PERCENT / 100) or 0
    if xp <= 0 then
        player:SendBroadcastMessage(CONFIG.COLOR .. "[War Table]|r The bottle is empty. Tell a GM.")
        return false
    end
    player:RemoveItem(item, 1)
    player:GiveXP(xp)
    return false
end

-- Switch off item ids the server doesn't know (SQL not applied, or no
-- restart since), then register right-click for the rest.
local function SetupItems()
    local function Known(entry)
        return entry ~= nil and GetItemTemplate(entry) ~= nil
    end
    local missing = {}
    if CONFIG.XP_ITEM and not Known(CONFIG.XP_ITEM) then
        table.insert(missing, CONFIG.XP_ITEM)
        CONFIG.XP_ITEM = nil
    end
    for rarity = 1, 3 do
        local entry = CONFIG.CONTRACT_ITEMS[rarity]
        if entry and not Known(entry) then
            table.insert(missing, entry)
            CONFIG.CONTRACT_ITEMS[rarity] = nil
        end
    end
    if #missing > 0 then
        PrintError("[Warband] Items not on the server yet (apply warband_items_world.sql and restart): "
            .. table.concat(missing, ", ") .. ". Their rewards are skipped.")
    end
    if CONFIG.XP_ITEM then
        RegisterItemEvent(CONFIG.XP_ITEM, ITEM_EVENT_ON_USE, UseXpItem)
    end
    for rarity = 1, 3 do
        if CONFIG.CONTRACT_ITEMS[rarity] then
            RegisterItemEvent(CONFIG.CONTRACT_ITEMS[rarity], ITEM_EVENT_ON_USE, UseContract(rarity))
        end
    end
    return #missing == 0
end

-- ---------------------------------------------------------
-- .wt command (testing until the window exists)
-- ---------------------------------------------------------

local function FormatTime(s)
    s = math.max(0, math.floor(s))
    if s >= 3600 then
        return string.format("%dh %02dm", math.floor(s / 3600), math.floor(s % 3600 / 60))
    end
    return string.format("%dm %02ds", math.floor(s / 60), s % 60)
end

local function ShowState(player)
    local guid = player:GetGUIDLow()
    local s = Warband.GetState(guid)
    local say = function(text) player:SendBroadcastMessage(text) end
    if s.newStarter then
        say(CONFIG.COLOR .. "[War Table]|r " .. s.newStarter .. " joins your crew. Every boss needs a first idiot.")
    end
    say(string.format("%s[War Table]|r Plunder: %d. Rerolls left: %d. New board in %s.", CONFIG.COLOR,
        s.plunder, s.rerollsLeft, FormatTime(s.resetIn)))
    say(string.format("%sCutthroats (%d/%d):|r", CONFIG.COLOR, #s.companions, s.maxCompanions))
    for _, c in ipairs(s.companions) do
        say(string.format("  #%d %s%s|r (%s) lvl %d, %d/%d XP%s", c.id, RARITY_COLORS[c.rarity], c.name,
            RARITY_NAMES[c.rarity], c.level, c.xp, c.xpNeeded, c.status == "idle" and "" or (c.status == "infirmary" and (" - Infirmary, heal: .wt heal " .. c.id .. " ("
                .. c.healCost .. " Plunder)") or " - on a mission")))
    end
    say(CONFIG.COLOR .. "Board:|r")
    for _, o in ipairs(s.board) do
        say(string.format("  [%d] %s (lvl %d, %s, %d slot%s): %d Plunder, %d gold%s", o.slot, o.name, o.level,
            FormatTime(o.duration), o.slots, o.slots == 1 and "" or "s", o.plunder, o.gold,
            o.taken and " - SENT" or ""))
    end
    if #s.missions > 0 then
        say(CONFIG.COLOR .. "Out:|r")
        for _, m in ipairs(s.missions) do
            say(string.format("  mission %d: %s (%d%%) %s", m.id, m.name, m.chance,
                m.ready and "READY - .wt collect " .. m.id or "back in " .. FormatTime(m.endsIn)))
        end
    end
end

local function OnCommand(event, player, command)
    local args = {}
    for word in tostring(command):gmatch("%S+") do
        table.insert(args, word:lower())
    end
    if args[1] ~= CONFIG.COMMAND and args[1] ~= "wartable" then
        return
    end
    if not player then
        PrintInfo("[Warband] .wt works in game only.")
        return false
    end
    local isGM = player:GetGMRank() >= CONFIG.GM_MIN_RANK
    local say = function(text) player:SendBroadcastMessage(CONFIG.COLOR .. "[War Table]|r " .. text) end
    if CONFIG.COMMANDS_GM_ONLY and not isGM then
        say("The War Table isn't open yet.")
        return false
    end
    local guid = player:GetGUIDLow()
    local sub = args[2]

    if not sub or sub == "state" then
        ShowState(player)
    elseif sub == "chance" then
        local chance, why = Warband.Preview(guid, args[3], table.concat(args, ",", 4))
        say(chance and ("Chance: " .. chance .. "%") or why)
    elseif sub == "start" then
        local m, why = Warband.Start(guid, args[3], table.concat(args, ",", 4), "game")
        if m then
            say(string.format("Sent on %s with %d%% chance. Back in %s.", m.name, m.chance,
                FormatTime(m.endsAt - os.time())))
            Changed(guid)
        else
            say(why)
        end
    elseif sub == "collect" then
        local res, why = Warband.Collect(guid, args[3])
        say(res and (res.name .. ": " .. ResultText(res)) or why)
        if res then Changed(guid) end
    elseif sub == "reroll" then
        local why, changed, paid = Warband.Reroll(guid)
        say(why or string.format("%d new offers%s.", changed, paid > 0 and (" for " .. paid .. " Plunder") or ""))
        if not why then Changed(guid) end
    elseif sub == "heal" then
        local paid, who = Warband.Heal(guid, args[3])
        say(paid and string.format("%s is patched up (%d Plunder).", who, paid) or who)
        if paid then Changed(guid) end
    elseif sub == "resetday" and isGM then
        -- Testing: today's collected missions move to yesterday, so the
        -- daily limit starts again (running ones still count).
        Sql("UPDATE %s SET started_at = started_at - 86400, ends_at = ends_at - 86400 WHERE character_guid = %d "
            .. "AND started_at >= %d AND status = 'collected'", CONFIG.T_MISSIONS, guid, DayStart())
        say(string.format("Daily limit reset: %d of %d sent today.", SentToday(guid), CONFIG.DAILY_MISSIONS))
        Changed(guid)
    elseif sub == "give" and isGM then
        local c, why = Warband.AddCompanion(guid, args[3] or 1, "gm")
        say(c and (RARITY_COLORS[c.rarity] .. c.name .. "|r joins your crew.") or why)
    elseif sub == "plunder" and isGM then
        local n = Int(args[3], 1, 1000000)
        if n then Warband.AddPlunder(guid, n) say("+" .. n .. " Plunder.") else say(".wt plunder <1-1000000>") end
    elseif sub == "item" and isGM then
        local which = args[3] == "xp" and CONFIG.XP_ITEM or CONFIG.CONTRACT_ITEMS[Int(args[3], 1, 3) or 0]
        if not which then
            say(".wt item <1-3|xp> (items need the SQL and a restart)")
        elseif player:AddItem(which, 1) then
            say("Item added.")
        else
            say("Your bags are full.")
        end
    elseif sub == "finish" and isGM then
        Sql("UPDATE %s SET ends_at = %d WHERE character_guid = %d AND status = 'running'",
            CONFIG.T_MISSIONS, os.time(), guid)
        MarkFinished()
        say("Your running missions are finished.")
    else
        say(".wt [state] | chance <slot> <ids> | start <slot> <ids> | collect <mission> | reroll | heal <id>"
            .. (isGM and " | give <1-3> | plunder <n> | finish | item <1-3|xp> | resetday" or ""))
    end
    return false
end

-- ---------------------------------------------------------
-- Window (AIO, addons/warband_ui.lua)
--   client -> server: Open, Preview(slot, ids), Start(slot, ids),
--                     Collect(missionId), Reroll
--   server -> client: Summary(s) (login, and while the window was
--                     never opened), Update(state), Preview(...),
--                     Result(res), Refused(text)
-- Everything from the client is checked by the rules above.
-- ---------------------------------------------------------

local opened = {}       -- guid -> true once the client asked for the full state

local function UiAllowed(player)
    return not CONFIG.UI_GM_ONLY or player:GetGMRank() >= CONFIG.GM_MIN_RANK
end

-- Cheap counts for the Book of Grudges (no starter, no board draw).
local function Summary(player)
    local guid = player:GetGUIDLow()
    local s = { enabled = UiAllowed(player), out = 0, ready = 0, nextIn = nil, plunder = 0 }
    if not s.enabled then
        return s
    end
    local now = os.time()
    local r = Sql([[
        SELECT COUNT(*), COALESCE(SUM(status = 'ready' OR ends_at <= %d), 0),
               MIN(CASE WHEN status = 'running' AND ends_at > %d THEN ends_at END)
        FROM %s WHERE character_guid = %d AND status IN ('running', 'ready')
    ]], now, now, CONFIG.T_MISSIONS, guid)
    if r then
        s.out, s.ready = r:GetUInt32(0), r:GetUInt32(1)
        s.nextIn = not r:IsNull(2) and (r:GetUInt32(2) - now) or nil
    end
    s.plunder = Warband.GetPlunder(guid)
    return s
end

local function ClientState(guid)
    local st = Warband.GetState(guid)
    st.xpItem = CONFIG.XP_ITEM
    st.contractItems = { CONFIG.CONTRACT_ITEMS[1], CONFIG.CONTRACT_ITEMS[2], CONFIG.CONTRACT_ITEMS[3] }
    return st
end

local function PushUi(player)
    if not AIO or not player or not player:IsInWorld() then
        return
    end
    local guid = player:GetGUIDLow()
    if opened[guid] and UiAllowed(player) then
        AIO.Handle(player, "WarbandUI", "Update", ClientState(guid))
    else
        AIO.Handle(player, "WarbandUI", "Summary", Summary(player))
    end
end
Warband.OnChanged(PushUi)

-- The client shows "mission complete" itself once it has the full state.
function Warband.ClientToasts(guid)
    return opened[guid] == true
end

if AIO then
    local handlers = AIO.AddHandlers("WarbandUI", {})
    local last = {}

    -- One action per player every 0.25 s; refuses players without access.
    local function Gate(player)
        if not player then
            return nil
        end
        local guid = player:GetGUIDLow()
        local now = os.clock()
        if last[guid] and now - last[guid] < 0.25 then
            return nil
        end
        last[guid] = now
        if not UiAllowed(player) then
            AIO.Handle(player, "WarbandUI", "Refused", "The War Table isn't open yet.")
            return nil
        end
        return guid
    end

    local function Ids(ids)
        if type(ids) ~= "table" or #ids > 3 then
            return nil
        end
        return ids
    end

    function handlers.Open(player)
        local guid = Gate(player)
        if guid then
            opened[guid] = true
            PushUi(player)
        end
    end

    function handlers.Preview(player, slot, ids)
        if not player then
            return
        end
        -- Previews come often while slots are filled: own, lighter limit.
        if not UiAllowed(player) then
            return
        end
        local guid = player:GetGUIDLow()
        ids = Ids(ids)
        local chance, why = nil, "Pick at least one cutthroat."
        if ids and #ids > 0 then
            chance, why = Warband.Preview(guid, slot, ids)
        end
        AIO.Handle(player, "WarbandUI", "Preview", tonumber(slot) or 0, ids or {}, chance, why)
    end

    function handlers.Start(player, slot, ids)
        local guid = Gate(player)
        if not guid then
            return
        end
        local m, why = Warband.Start(guid, slot, Ids(ids) or {}, "game")
        if not m then
            AIO.Handle(player, "WarbandUI", "Refused", why)
            return
        end
        PushUi(player)
    end

    function handlers.Collect(player, missionId)
        local guid = Gate(player)
        if not guid then
            return
        end
        local res, why = Warband.Collect(guid, missionId)
        if not res then
            AIO.Handle(player, "WarbandUI", "Refused", why)
            return
        end
        AIO.Handle(player, "WarbandUI", "Result", res)
        PushUi(player)
    end

    function handlers.Heal(player, companionId)
        local guid = Gate(player)
        if not guid then
            return
        end
        local paid, who = Warband.Heal(guid, companionId)
        if not paid then
            AIO.Handle(player, "WarbandUI", "Refused", who)
            return
        end
        PushUi(player)
    end

    function handlers.Reroll(player)
        local guid = Gate(player)
        if not guid then
            return
        end
        local why = Warband.Reroll(guid)
        if why then
            AIO.Handle(player, "WarbandUI", "Refused", why)
            return
        end
        PushUi(player)
    end

    AIO.AddOnInit(function(msg, player)
        if player then
            opened[player:GetGUIDLow()] = nil      -- a fresh client starts closed
            msg:Add("WarbandUI", "Summary", Summary(player))
        end
        return msg
    end)
end

RegisterPlayerEvent(PLAYER_EVENT_ON_LOGOUT, function(event, player)
    opened[player:GetGUIDLow()] = nil
end)

-- ---------------------------------------------------------
-- Start-up
-- ---------------------------------------------------------

local nCompanions, nMissions = LoadTemplates()
local itemsReady = SetupItems()
RegisterPlayerEvent(PLAYER_EVENT_ON_COMMAND, OnCommand)
CreateLuaEvent(Tick, CONFIG.TICK_SECONDS * 1000, 0)

Warband.Today = Today
Warband.RARITY_NAMES = RARITY_NAMES
Warband.RARITY_COLORS = RARITY_COLORS
Warband.Changed = Changed
Warband.AIO = AIO

PrintInfo(string.format("[Warband] Loaded: %d cutthroats, %d missions, board day %s, items %s%s.", nCompanions,
    nMissions, Today(), itemsReady and "ready" or "MISSING",
    (CONFIG.TEST_TIME_DIVISOR or 1) > 1 and (", TEST TIME 1/" .. CONFIG.TEST_TIME_DIVISOR) or ""))

return Warband

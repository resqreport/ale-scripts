-- =========================================================
-- THE WAR TABLE (warband) - server rules
-- AzerothCore + ALE (+ AIO for the UI, stage 4)
--
-- Each CHARACTER has a roster of Cutthroats (companions) and a
-- daily board of missions; each ACCOUNT has one Plunder wallet, one
-- daily mission limit and one Hideout (base building, 2026-12-03:
-- its buildings raise the limits below). Send 1-3 idle cutthroats on a board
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
-- Design:   knowledge base, systems/warband/DESIGN.md, HIDEOUT.md
-- Depends on: utilities/chat_utils.lua (herald for mail)
-- =========================================================

local CONFIG = {
    ENABLED = true,

    RESET_HOUR = 6,              -- the board day starts at 06:00 server time
    -- The next four are BASE values: Hideout buildings raise them (War Room,
    -- Barracks, Training Yard; see warband_building_effects).
    BOARD_SLOTS = 5,             -- missions on offer per day
    REROLLS_PER_DAY = 1,         -- free rerolls of the board's open offers
    REROLL_PLUNDER = 25,         -- price of each extra reroll (0 = no extra rerolls)
    MAX_RUNNING = 3,             -- missions out at once
    DAILY_MISSIONS = 10,         -- missions an ACCOUNT can send per board day (user, 2026-12-01; per
                                 -- account since 2026-12-03, all its characters together; the number
                                 -- is tuned with the rates later). Collecting one refills its offer
                                 -- until this many were sent
    MAX_COMPANIONS = 10,         -- roster size without Barracks (20 before the Hideout; Barracks 12-25).
                                 -- Never removes anyone: a bigger roster only can't recruit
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

    -- Training v1 = promotion (user, 2026-12-01): up to YARD_SLOTS at once,
    -- time and price grow with level, injuries come with training.
    -- Keyed by the rarity trained FROM.
    YARD_SLOTS = 3,
    PROMOTION = {
        [1] = { to = 2, minLevel = 5, hours = 4, hoursPerLevel = 0.5, plunder = 100, plunderPerLevel = 10,
                injury = 15, injuryHours = 2 },
        [2] = { to = 3, minLevel = 10, hours = 8, hoursPerLevel = 1, plunder = 300, plunderPerLevel = 25,
                injury = 25, injuryHours = 4 },
    },
    -- Training v2 = skills (user, 2026-12-02; design: DESIGN.md "Training v2").
    -- Skill slots by rarity; a skill has rank 1-3. Counters beat mission
    -- threats (+value of the best rank in the crew), every threat nobody
    -- counters costs THREAT_UNMET. Missions may need a skill / specialty /
    -- rarity / named cutthroat in the crew; at most MAX_LOCKED_OFFERS offers
    -- on a board need something the whole roster lacks.
    SKILL_SLOTS = { [1] = 1, [2] = 2, [3] = 3 },
    THREAT_UNMET = 10,
    MAX_LOCKED_OFFERS = 2,
    -- Yard prices: learn (and swap = forget one, learn another at rank 1)
    -- by level; rank up by the new rank. Paid up front, injury like promotion
    -- (the cutthroat's own Field Medic makes it less likely).
    SKILL_LEARN = { plunder = 50, plunderPerLevel = 5, hours = 1, hoursPerLevel = 0.25, injury = 10, injuryHours = 1 },
    SKILL_RANK = {
        [2] = { minLevel = 5, plunder = 150, hours = 3, injury = 10, injuryHours = 1 },
        [3] = { minLevel = 10, plunder = 400, hours = 6, injury = 10, injuryHours = 2 },
    },
    REALM_ID = 1,

    -- The Hideout (user, 2026-12-03; knowledge base systems/warband/HIDEOUT.md):
    -- one per ACCOUNT. Buildings, levels, costs and effects are config tables
    -- (cached at load: .reload ale after editing them). An effect replaces the
    -- base value above / in BASE; level 0 (not built) = base.
    HIDEOUT_ENABLED = true,
    HIDEOUT_TEST_DIVISOR = 600,  -- TESTING (user, 2026-12-03): build times and the Tavern's days / 600
                                 -- (the ~4-week core takes ~1 h). Set 1 when the user asks.
    BUILD_CANCEL_REFUND = 50,    -- % of the price back when an upgrade is cancelled
    BASE = {
        builders = 1, max_building_level = 1,
        heal_time_pct = 100, heal_cost_pct = 100, train_time_pct = 100, companion_xp_pct = 100,
        free_contract_days = 0, free_contract_rare_pct = 0, free_contract_epic_pct = 0,
        plunder_protected_pct = 0,
    },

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
    REQUEST_SECONDS = 2,         -- web orders (warband_requests) are checked this often (user, 2026-12-03:
                                 -- the web panel waited up to a whole tick); one indexed SELECT when idle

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
    T_CURRENCY = "acore_scripts.warband_currency",   -- per character until 2026-12-03 (emptied at load)
    T_WALLETS = "acore_scripts.warband_wallets",     -- Plunder per account
    T_BUILDINGS = "acore_scripts.warband_buildings",
    T_BUILDING_LEVELS = "acore_scripts.warband_building_levels",
    T_BUILDING_COSTS = "acore_scripts.warband_building_costs",
    T_BUILDING_EFFECTS = "acore_scripts.warband_building_effects",
    T_HIDEOUTS = "acore_scripts.warband_hideouts",
    T_HIDEOUT_BUILDINGS = "acore_scripts.warband_hideout_buildings",
    T_REQUESTS = "acore_scripts.warband_requests",
    T_LOOT = "acore_scripts.warband_loot",
    T_TRAINING = "acore_scripts.warband_training",
    T_WEB_QUOTES = "acore_scripts.warband_web_quotes",   -- training prices for the web panel (2026-12-03)
    T_ADMIN = "acore_scripts.warband_admin_actions",     -- web admin actions (2026-12-03)
    ADMIN_MIN_GMLEVEL = 3,                               -- who may send them (checked again here)
    T_SKILLS = "acore_scripts.warband_skills",
    T_COMPANION_SKILLS = "acore_scripts.warband_companion_skills",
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

-- A character's account (never changes, so it is safe to remember).
local accountOf = {}
local function AccountOf(guid)
    if not accountOf[guid] then
        local r = CharDBQuery(string.format("SELECT account FROM characters WHERE guid = %d", guid))
        accountOf[guid] = r and r:GetUInt32(0) or nil
    end
    return accountOf[guid]
end
Warband.AccountOf = AccountOf

-- Missions sent since the board day began, by the whole ACCOUNT (user,
-- 2026-12-03: alts don't multiply the daily limit).
local function SentToday(guid)
    local acc = AccountOf(guid)
    local r = acc and Sql("SELECT COUNT(*) FROM %s WHERE account_id = %d AND started_at >= %d",
        CONFIG.T_MISSIONS, acc, DayStart())
        or Sql("SELECT COUNT(*) FROM %s WHERE character_guid = %d AND started_at >= %d",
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
local skills = {}                   -- id -> skill (Training v2)
local skillList = {}                -- enabled skills, by id
local buildings = {}                -- Hideout: id -> building { levels = { [level] = { buildS, reqDen, text, cost, effects } } }
local buildingList = {}             -- by sort
local buildingByCode = {}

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
               contract_chance, contract_rarity, weight, enabled, type, danger, rare, marks, honor, loot_ids,
               threats, req_skill, req_rank, req_specialty, req_rarity, req_template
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
            -- Threats (counter skill ids) and what the crew must bring.
            t.threats = {}
            for id in m:GetString(20):gmatch("%d+") do table.insert(t.threats, tonumber(id)) end
            t.req = {
                skill = not m:IsNull(21) and m:GetUInt32(21) or nil, rank = Clamp(m:GetUInt32(22), 1, 3),
                specialty = not m:IsNull(23) and m:GetString(23) or nil,
                rarity = not m:IsNull(24) and Clamp(m:GetUInt32(24), 1, 3) or nil,
                template = not m:IsNull(25) and m:GetUInt32(25) or nil,
            }
            if not (t.req.skill or t.req.specialty or t.req.rarity or t.req.template) then
                t.req = nil
            end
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

    -- Skills (Training v2).
    skills, skillList = {}, {}
    local sk = Sql([[
        SELECT id, name, icon, kind, specialty, threat, threat_icon, effect, value_1, value_2, value_3,
               description, enabled
        FROM %s ORDER BY id
    ]], CONFIG.T_SKILLS)
    if sk then
        repeat
            local t = {
                id = sk:GetUInt32(0), name = sk:GetString(1), icon = sk:GetString(2), kind = sk:GetString(3),
                specialty = not sk:IsNull(4) and sk:GetString(4) or nil, threat = sk:GetString(5),
                threatIcon = sk:GetString(6), effect = sk:GetString(7),
                values = { sk:GetInt32(8), sk:GetInt32(9), sk:GetInt32(10) }, description = sk:GetString(11),
                enabled = sk:GetUInt32(12) == 1,
            }
            skills[t.id] = t
            if t.enabled then
                table.insert(skillList, t)
            end
        until not sk:NextRow()
    end

    -- Hideout buildings (2026-12-03). Missing tables = no buildings (base limits).
    buildings, buildingList, buildingByCode = {}, {}, {}
    local b = Sql("SELECT id, code, name, text, icon, max_level, start_level, core, plot_x, plot_y, enabled, art FROM %s "
        .. "ORDER BY sort, id", CONFIG.T_BUILDINGS)
    if b then
        repeat
            local t = {
                id = b:GetUInt32(0), code = b:GetString(1), name = b:GetString(2), text = b:GetString(3),
                icon = b:GetString(4), maxLevel = b:GetUInt32(5), startLevel = b:GetUInt32(6),
                core = b:GetUInt32(7) == 1, plotX = b:GetInt32(8), plotY = b:GetInt32(9),
                enabled = b:GetUInt32(10) == 1, art = b:GetString(11), levels = {},
            }
            buildings[t.id], buildingByCode[t.code] = t, t
            table.insert(buildingList, t)
        until not b:NextRow()
        local lv = Sql("SELECT building_id, level, build_s, req_den_level, text FROM %s", CONFIG.T_BUILDING_LEVELS)
        if lv then
            repeat
                local t = buildings[lv:GetUInt32(0)]
                if t then
                    t.levels[lv:GetUInt32(1)] = { buildS = lv:GetUInt32(2), reqDen = lv:GetUInt32(3),
                        text = lv:GetString(4), cost = 0, effects = {} }
                end
            until not lv:NextRow()
        end
        local co = Sql("SELECT building_id, level, amount FROM %s WHERE resource = 'plunder'", CONFIG.T_BUILDING_COSTS)
        if co then
            repeat
                local t = buildings[co:GetUInt32(0)]
                local L = t and t.levels[co:GetUInt32(1)]
                if L then L.cost = co:GetUInt32(2) end
            until not co:NextRow()
        end
        local ef = Sql("SELECT building_id, level, effect_key, value FROM %s", CONFIG.T_BUILDING_EFFECTS)
        if ef then
            repeat
                local t = buildings[ef:GetUInt32(0)]
                local L = t and t.levels[ef:GetUInt32(1)]
                if L then L.effects[ef:GetString(2)] = ef:GetInt32(3) end
            until not ef:NextRow()
        end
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

-- One wallet per ACCOUNT (user, 2026-12-03). The functions still take a
-- character guid (every caller has one) and find its account.
function Warband.GetPlunder(guid)
    local acc = AccountOf(guid)
    local r = acc and Sql("SELECT plunder FROM %s WHERE account_id = %d", CONFIG.T_WALLETS, acc)
    return r and r:GetUInt32(0) or 0
end

function Warband.AddPlunder(guid, amount)
    amount = math.floor(amount)
    local acc = AccountOf(guid)
    if amount <= 0 or not acc then
        return
    end
    Sql([[
        INSERT INTO %s (account_id, plunder) VALUES (%d, %d) AS new
        ON DUPLICATE KEY UPDATE plunder = %s.plunder + new.plunder
    ]], CONFIG.T_WALLETS, acc, amount, CONFIG.T_WALLETS)
end

-- true when paid.
local function SpendPlunder(guid, amount)
    local acc = AccountOf(guid)
    if not acc or Warband.GetPlunder(guid) < amount then
        return false
    end
    Sql("UPDATE %s SET plunder = plunder - %d WHERE account_id = %d AND plunder >= %d",
        CONFIG.T_WALLETS, amount, acc, amount)
    return true
end

-- Once, at load (and harmless again): Plunder left in the old per-character
-- table moves to the account wallets, and missions get their account.
local function MigrateToAccounts()
    Sql([[
        INSERT INTO %s (account_id, plunder)
        SELECT * FROM (
            SELECT c.account AS acc, SUM(w.plunder) AS amt FROM %s w
            JOIN acore_characters.characters c ON c.guid = w.character_guid
            WHERE w.plunder > 0 GROUP BY c.account
        ) AS dt
        ON DUPLICATE KEY UPDATE plunder = plunder + dt.amt
    ]], CONFIG.T_WALLETS, CONFIG.T_CURRENCY)
    Sql([[
        UPDATE %s w JOIN acore_characters.characters c ON c.guid = w.character_guid
        SET w.plunder = 0 WHERE w.plunder > 0
    ]], CONFIG.T_CURRENCY)
    Sql([[
        UPDATE %s m JOIN acore_characters.characters c ON c.guid = m.character_guid
        SET m.account_id = c.account WHERE m.account_id = 0
    ]], CONFIG.T_MISSIONS)
end

-- ---------------------------------------------------------
-- The Hideout (base building, one per account; 2026-12-03)
-- ---------------------------------------------------------

-- Effects where smaller is better (when two buildings give the same key).
local LOWER_IS_BETTER = { heal_time_pct = true, heal_cost_pct = true, train_time_pct = true,
    free_contract_days = true }

local function BaseLimits()
    local lim = { roster_cap = CONFIG.MAX_COMPANIONS, max_running = CONFIG.MAX_RUNNING,
        board_slots = CONFIG.BOARD_SLOTS, yard_slots = CONFIG.YARD_SLOTS }
    for k, v in pairs(CONFIG.BASE) do lim[k] = v end
    return lim
end

-- seconds x pct %, at least 10 s (buildings shorten healing and training).
local function Pct(seconds, pct)
    return math.max(10, math.floor(seconds * (pct or 100) / 100))
end

local function BuildSeconds(realSeconds)
    return math.max(10, math.floor(realSeconds / math.max(1, CONFIG.HIDEOUT_TEST_DIVISOR or 1)))
end

local function FindBuilding(which)
    local id = tonumber(which)
    local b = id and buildings[id] or buildingByCode[tostring(which or ""):lower()]
    return (b and b.enabled) and b or nil
end

-- The account's hideout rows exist (created the first time they're needed;
-- a building added later gets its row the same way).
local ensured = {}
local function EnsureHideout(acc)
    if ensured[acc] then
        return
    end
    Sql("INSERT IGNORE INTO %s (account_id, name, created_at) VALUES (%d, '', %d)", CONFIG.T_HIDEOUTS, acc, os.time())
    Sql("INSERT IGNORE INTO %s (account_id, building_id, level) SELECT %d, id, start_level FROM %s WHERE enabled = 1",
        CONFIG.T_HIDEOUT_BUILDINGS, acc, CONFIG.T_BUILDINGS)
    ensured[acc] = true
end

local notifyBuild = nil      -- set below (toasts need Changed and Toast)

-- Finishes due upgrades (one account, or everyone when acc is nil).
local function FinishBuilds(acc)
    if not CONFIG.HIDEOUT_ENABLED then
        return
    end
    local now = os.time()
    local r = Sql("SELECT account_id, building_id, upgrading_to FROM %s WHERE upgrading_to IS NOT NULL "
        .. "AND finishes_at <= %d%s", CONFIG.T_HIDEOUT_BUILDINGS, now, acc and (" AND account_id = " .. acc) or "")
    if not r then
        return
    end
    local due = {}
    repeat
        table.insert(due, { acc = r:GetUInt32(0), building = r:GetUInt32(1), level = r:GetUInt32(2) })
    until not r:NextRow()
    for _, d in ipairs(due) do
        -- Guarded: only the first caller finishes it.
        Sql("UPDATE %s SET level = %d, upgrading_to = NULL, started_at = NULL, finishes_at = NULL, paid = 0 "
            .. "WHERE account_id = %d AND building_id = %d AND upgrading_to = %d", CONFIG.T_HIDEOUT_BUILDINGS,
            d.level, d.acc, d.building, d.level)
        local b = buildings[d.building]
        if b and b.code == "tavern" then
            -- The Tavern's first free contract comes one full wait after it opens.
            Sql("UPDATE %s SET tavern_at = COALESCE(tavern_at, %d) WHERE account_id = %d", CONFIG.T_HIDEOUTS, now, d.acc)
        end
        if notifyBuild then
            pcall(notifyBuild, d)
        end
    end
end
Warband.FinishBuilds = FinishBuilds

-- { [buildingId] = { level, upgradingTo, startedAt, finishesAt, paid } } for
-- every enabled building (missing rows = the building's start level).
local function LoadLevels(acc)
    local levels = {}
    for _, b in ipairs(buildingList) do
        if b.enabled then levels[b.id] = { level = b.startLevel } end
    end
    local r = Sql("SELECT building_id, level, upgrading_to, started_at, finishes_at, paid FROM %s WHERE account_id = %d",
        CONFIG.T_HIDEOUT_BUILDINGS, acc)
    if r then
        repeat
            local row = levels[r:GetUInt32(0)]
            if row then
                row.level = r:GetUInt32(1)
                row.upgradingTo = not r:IsNull(2) and r:GetUInt32(2) or nil
                row.startedAt = not r:IsNull(3) and r:GetUInt32(3) or nil
                row.finishesAt = not r:IsNull(4) and r:GetUInt32(4) or nil
                row.paid = r:GetUInt32(5)
            end
        until not r:NextRow()
    end
    return levels
end

local function LimitsFor(levels)
    local lim, seen = BaseLimits(), {}
    for id, row in pairs(levels) do
        local L = buildings[id] and buildings[id].levels[row.level]
        for k, v in pairs(L and L.effects or {}) do
            if not seen[k] then
                lim[k], seen[k] = v, true
            elseif LOWER_IS_BETTER[k] then
                lim[k] = math.min(lim[k], v)
            else
                lim[k] = math.max(lim[k], v)
            end
        end
    end
    return lim
end

-- The limits a character works with (its account's buildings): lim, levels, account.
-- Finishes due upgrades first, so a finished building counts at once.
function Warband.Limits(guid)
    local acc = CONFIG.HIDEOUT_ENABLED and AccountOf(guid)
    if not acc or #buildingList == 0 then
        return BaseLimits(), {}, acc or nil
    end
    EnsureHideout(acc)
    FinishBuilds(acc)
    local levels = LoadLevels(acc)
    return LimitsFor(levels), levels, acc
end

local function DenLevel(levels)
    local den = buildingByCode["den"]
    if not den or not den.enabled then
        return 99                      -- no Den: nothing is capped by it
    end
    return levels[den.id] and levels[den.id].level or den.startLevel
end

-- Why the next level of a building can't be started now (nil = it can).
local function BuildProblem(b, row, levels, lim, plunder)
    if row.upgradingTo then
        return b.name .. " is already being built."
    end
    local L = b.levels[row.level + 1]
    if row.level >= b.maxLevel or not L then
        return b.name .. " is at its top level."
    end
    if L.reqDen > DenLevel(levels) then
        return string.format("%s level %d needs the Den at level %d.", b.name, row.level + 1, L.reqDen)
    end
    if b.code ~= "den" and row.level + 1 > lim.max_building_level then
        return string.format("Nothing gets bigger than the Den: build the Den to level %d first.", row.level + 1)
    end
    local busy = 0
    for _, other in pairs(levels) do
        if other.upgradingTo then busy = busy + 1 end
    end
    if busy >= lim.builders then
        return string.format("All %d builder%s are busy.", lim.builders, lim.builders == 1 and "" or "s")
    end
    if plunder < L.cost then
        return string.format("%s level %d costs %d Plunder. You have %d.", b.name, row.level + 1, L.cost, plunder)
    end
    return nil
end

-- Starts the next level of a building (id or code). Returns a table or nil, problem.
function Warband.Build(guid, which, source)
    if not CONFIG.HIDEOUT_ENABLED then
        return nil, "The Hideout isn't open yet."
    end
    local b = FindBuilding(which)
    if not b then
        return nil, "No such building."
    end
    local lim, levels, acc = Warband.Limits(guid)
    if not acc then
        return nil, "No such character."
    end
    local row = levels[b.id]
    local why = BuildProblem(b, row, levels, lim, Warband.GetPlunder(guid))
    if why then
        return nil, why
    end
    local L = b.levels[row.level + 1]
    if not SpendPlunder(guid, L.cost) then
        return nil, string.format("%s level %d costs %d Plunder.", b.name, row.level + 1, L.cost)
    end
    local now, secs = os.time(), BuildSeconds(L.buildS)
    Sql("INSERT IGNORE INTO %s (account_id, building_id, level) VALUES (%d, %d, %d)", CONFIG.T_HIDEOUT_BUILDINGS,
        acc, b.id, row.level)
    Sql("UPDATE %s SET upgrading_to = %d, started_at = %d, finishes_at = %d, paid = %d, started_by = %d, source = '%s' "
        .. "WHERE account_id = %d AND building_id = %d AND level = %d AND upgrading_to IS NULL",
        CONFIG.T_HIDEOUT_BUILDINGS, row.level + 1, now, now + secs, L.cost, guid,
        source == "flask" and "flask" or "game", acc, b.id, row.level)
    -- Someone else (a GM, Flask) changed the row in between: give the money back.
    local chk = Sql("SELECT upgrading_to, started_at FROM %s WHERE account_id = %d AND building_id = %d",
        CONFIG.T_HIDEOUT_BUILDINGS, acc, b.id)
    if not chk or chk:IsNull(0) or chk:GetUInt32(0) ~= row.level + 1 or chk:GetUInt32(1) ~= now then
        Warband.AddPlunder(guid, L.cost)
        return nil, "The builders are confused. Try again."
    end
    return { id = b.id, name = b.name, level = row.level + 1, endsAt = now + secs, plunder = L.cost }
end

-- Stops a running upgrade; BUILD_CANCEL_REFUND % back. Returns refund, name or nil, problem.
function Warband.CancelBuild(guid, which)
    local b = FindBuilding(which)
    if not b then
        return nil, "No such building."
    end
    local _, levels, acc = Warband.Limits(guid)
    local row = acc and levels[b.id]
    if not row or not row.upgradingTo then
        return nil, "Nobody is building " .. b.name .. "."
    end
    local refund = math.floor((row.paid or 0) * CONFIG.BUILD_CANCEL_REFUND / 100)
    Sql("UPDATE %s SET upgrading_to = NULL, started_at = NULL, finishes_at = NULL, paid = 0 "
        .. "WHERE account_id = %d AND building_id = %d AND upgrading_to = %d", CONFIG.T_HIDEOUT_BUILDINGS,
        acc, b.id, row.upgradingTo)
    Warband.AddPlunder(guid, refund)
    return refund, b.name
end

-- The hideout for the window / .wt / Flask (lim and levels from Warband.Limits).
function Warband.GetHideout(guid, lim, levels)
    if not CONFIG.HIDEOUT_ENABLED or #buildingList == 0 or not AccountOf(guid) then
        return nil
    end
    if not lim then
        lim, levels = Warband.Limits(guid)
    end
    local now, plunder = os.time(), Warband.GetPlunder(guid)
    local out = { builders = lim.builders, busy = 0, denLevel = DenLevel(levels), refund = CONFIG.BUILD_CANCEL_REFUND,
        divisor = math.max(1, CONFIG.HIDEOUT_TEST_DIVISOR or 1), buildings = {} }
    for _, row in pairs(levels) do
        if row.upgradingTo then out.busy = out.busy + 1 end
    end
    for _, b in ipairs(buildingList) do
        local row = levels[b.id] or { level = b.startLevel }
        local cur = b.levels[row.level]
        local e = { id = b.id, code = b.code, name = b.name, text = b.text, icon = b.icon, level = row.level,
            maxLevel = b.maxLevel, core = b.core, plotX = b.plotX, plotY = b.plotY, enabled = b.enabled, art = b.art,
            effects = cur and cur.effects or {}, levelText = cur and cur.text or nil }
        if b.enabled then
            if row.upgradingTo then
                e.upgradingTo = row.upgradingTo
                e.endsIn = math.max(0, (row.finishesAt or now) - now)
                e.total = math.max(1, (row.finishesAt or now) - (row.startedAt or now))
                e.refund = math.floor((row.paid or 0) * CONFIG.BUILD_CANCEL_REFUND / 100)
            end
            -- Every level for the window's "All levels" list.
            e.levels = {}
            for l = 1, b.maxLevel do
                local x = b.levels[l]
                if x then
                    table.insert(e.levels, { level = l, text = x.text, cost = x.cost, seconds = BuildSeconds(x.buildS),
                        reqDen = x.reqDen })
                end
            end
            local L = b.levels[row.level + 1]
            if L and row.level < b.maxLevel then
                e.next = { level = row.level + 1, cost = L.cost, seconds = BuildSeconds(L.buildS), realSeconds = L.buildS,
                    reqDen = L.reqDen, text = L.text, effects = L.effects,
                    problem = BuildProblem(b, row, levels, lim, plunder) }
            end
        end
        table.insert(out.buildings, e)
    end
    return out
end

-- ---------------------------------------------------------
-- Skills (Training v2)
-- ---------------------------------------------------------

-- A cutthroat learns its specialty's counters and every passive.
local function CanLearn(specialty, skill)
    return skill ~= nil and skill.enabled and (skill.kind == "passive" or skill.specialty == specialty)
end

local function SkillPool(specialty)
    local pool = {}
    for _, sk in ipairs(skillList) do
        if CanLearn(specialty, sk) then
            table.insert(pool, sk)
        end
    end
    return pool
end

-- Rank of a skill a companion knows (0 = not known).
local function KnownRank(c, skillId)
    for _, s in ipairs(c.skills or {}) do
        if s.id == skillId then
            return s.rank
        end
    end
    return 0
end

-- Best value of a passive effect in a crew (0 = nobody has it).
local function CrewBest(crew, effect)
    local best = 0
    for _, c in ipairs(crew) do
        for _, s in ipairs(c.skills or {}) do
            local sk = skills[s.id]
            if sk and sk.effect == effect then
                best = math.max(best, sk.values[s.rank] or 0)
            end
        end
    end
    return best
end

-- A mission's threats against a crew (also for the window):
-- { { id, threat, icon, counter, counterIcon, rank, bonus } }; rank 0 = unmet.
local function ThreatReport(crew, threats)
    local out = {}
    for _, id in ipairs(threats or {}) do
        local sk = skills[id]
        if sk then
            local rank = 0
            for _, c in ipairs(crew) do
                rank = math.max(rank, KnownRank(c, id))
            end
            table.insert(out, { id = id, threat = sk.threat, icon = sk.threatIcon, counter = sk.name,
                counterIcon = sk.icon, rank = rank,
                bonus = rank > 0 and (sk.values[rank] or 0) or -CONFIG.THREAT_UNMET })
        end
    end
    return out
end

-- What a mission needs that the crew (or the whole roster) doesn't bring:
-- nil, or "Needs X and Y." Each requirement may be met by a different member.
local function MissingFor(t, crew)
    local r = t.req
    if not r then
        return nil
    end
    local function Any(fn)
        for _, c in ipairs(crew) do
            if fn(c) then
                return true
            end
        end
        return false
    end
    local missing = {}
    if r.template and not Any(function(c) return c.templateId == r.template end) then
        local ct = companionTemplates[r.template]
        table.insert(missing, ct and ct.name or "a cutthroat who is gone")
    end
    if r.skill and not Any(function(c) return KnownRank(c, r.skill) >= r.rank end) then
        local sk = skills[r.skill]
        table.insert(missing, (sk and sk.name or "a lost art") .. (r.rank > 1 and (" rank " .. r.rank) or ""))
    end
    if r.specialty and not Any(function(c) return c.specialty == r.specialty end) then
        table.insert(missing, "a " .. r.specialty .. " specialist")
    end
    if r.rarity and not Any(function(c) return (c.rarity or 1) >= r.rarity end) then
        table.insert(missing, "a" .. (r.rarity == 3 and "n " or " ") .. RARITY_NAMES[r.rarity]
            .. (r.rarity < 3 and " or better" or "") .. " cutthroat")
    end
    if #missing == 0 then
        return nil
    end
    return "Needs " .. table.concat(missing, " and ") .. "."
end
Warband.MissingFor = MissingFor

-- Every requirement of a mission as text (for the window), met or not.
local function RequirementText(t)
    local r = t.req
    if not r then
        return nil
    end
    local parts = {}
    if r.template then
        local ct = companionTemplates[r.template]
        table.insert(parts, ct and ct.name or "?")
    end
    if r.skill then
        local sk = skills[r.skill]
        table.insert(parts, (sk and sk.name or "?") .. (r.rank > 1 and (" rank " .. r.rank) or ""))
    end
    if r.specialty then
        table.insert(parts, "a " .. r.specialty .. " specialist")
    end
    if r.rarity then
        table.insert(parts, "a" .. (r.rarity == 3 and "n " or " ") .. RARITY_NAMES[r.rarity]
            .. (r.rarity < 3 and " or better" or ""))
    end
    return table.concat(parts, " + ")
end

-- A cutthroat without any skill (from before Training v2, or a new
-- recruit) gets a random one of its pool at rank 1.
local function GrantStarterSkill(c)
    local pool = SkillPool(c.specialty)
    if #pool == 0 then
        return
    end
    local sk = pool[math.random(1, #pool)]
    Sql("INSERT IGNORE INTO %s (companion_id, slot, skill_id, `rank`, learned_at) VALUES (%d, 1, %d, 1, %d)",
        CONFIG.T_COMPANION_SKILLS, c.id, sk.id, os.time())
    table.insert(c.skills, { slot = 1, id = sk.id, rank = 1 })
end

-- ---------------------------------------------------------
-- Companions
-- ---------------------------------------------------------

local function LoadCompanions(guid)
    local list, byId = {}, {}
    local r = Sql([[
        SELECT c.id, c.template_id, c.level, c.xp, c.status, c.mission_id, c.created_at, c.heals_at,
               c.rarity, c.train_id, tr.ends_at, tr.started_at, tr.to_rarity, tr.kind, tr.skill_id, tr.to_rank,
               tr.old_skill_id
        FROM %s c LEFT JOIN %s tr ON tr.id = c.train_id
        WHERE c.character_guid = %d ORDER BY c.id
    ]], CONFIG.T_COMPANIONS, CONFIG.T_TRAINING, guid)
    local now = os.time()
    local healed = false
    local lim = nil             -- the Infirmary's price cut, read only when someone is in it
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
            -- A promotion makes the rarity the companion's own.
            if not r:IsNull(8) then
                c.rarity = Clamp(r:GetUInt32(8), 1, 3)
            end
            if c.status == "training" and not r:IsNull(10) then
                c.trainId = r:GetUInt32(9)
                c.trainEndsIn = math.max(0, r:GetUInt32(10) - now)
                c.trainTotal = math.max(1, r:GetUInt32(10) - r:GetUInt32(11))
                c.trainTo = r:GetUInt32(12)
                c.trainKind = r:GetString(13)
                c.trainSkill = not r:IsNull(14) and r:GetUInt32(14) or nil
                c.trainRank = not r:IsNull(15) and r:GetUInt32(15) or nil
                c.trainOldSkill = not r:IsNull(16) and r:GetUInt32(16) or nil
            end
            -- The Infirmary lets them go by themselves.
            if c.status == "infirmary" and (c.healsAt or 0) <= now then
                c.status, c.healsAt, healed = "idle", nil, true
            end
            if c.status == "infirmary" then
                lim = lim or Warband.Limits(guid)
                c.healsIn = c.healsAt - now
                c.healCost = math.max(CONFIG.HEAL_MIN_PLUNDER, math.floor(CONFIG.HEAL_PLUNDER_PER_HOUR
                    * math.ceil(c.healsIn * math.max(1, CONFIG.TEST_TIME_DIVISOR or 1) / 3600) * lim.heal_cost_pct / 100))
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

    -- Skills: slot order; slots by rarity; the starter skill for anyone without one.
    for _, c in ipairs(list) do
        c.skills = {}
        c.slots = CONFIG.SKILL_SLOTS[c.rarity] or 1
    end
    if #list > 0 then
        local q = Sql([[
            SELECT cs.companion_id, cs.slot, cs.skill_id, cs.`rank` FROM %s cs JOIN %s c ON c.id = cs.companion_id
            WHERE c.character_guid = %d ORDER BY cs.companion_id, cs.slot
        ]], CONFIG.T_COMPANION_SKILLS, CONFIG.T_COMPANIONS, guid)
        if q then
            repeat
                local c = byId[q:GetUInt32(0)]
                if c then
                    table.insert(c.skills, { slot = q:GetUInt32(1), id = q:GetUInt32(2), rank = Clamp(q:GetUInt32(3), 1, 3) })
                end
            until not q:NextRow()
        end
        for _, c in ipairs(list) do
            if #c.skills == 0 then
                GrantStarterSkill(c)
            end
        end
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
    local cap = Warband.Limits(guid).roster_cap
    if CompanionCount(guid) >= cap then
        return nil, string.format("Your roster is full (%d). Bigger Barracks make room.", cap)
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

-- companions: list of { level, rarity, specialty, skills }; returns chance (int %).
-- missionType (optional): a matching specialty adds SPECIALTY_BONUS.
-- threats (optional, counter skill ids): the best rank in the crew adds the
-- skill's value, a threat nobody counters costs THREAT_UNMET.
function Warband.Chance(companions, missionLevel, missionType, threats)
    local sum = 0
    for _, c in ipairs(companions) do
        local effective = c.level + (CONFIG.RARITY_BONUS[c.rarity] or 0) - missionLevel
        sum = sum + Clamp(CONFIG.PER_COMPANION + CONFIG.PER_LEVEL * effective,
            CONFIG.COMPANION_MIN, CONFIG.COMPANION_MAX)
        if missionType and c.specialty == missionType then
            sum = sum + CONFIG.SPECIALTY_BONUS
        end
    end
    for _, th in ipairs(ThreatReport(companions, threats)) do
        sum = sum + th.bonus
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

-- allow (optional): extra filter (the board's limit of locked offers).
local function DrawMission(best, exclude, allow)
    local lo, hi = math.max(1, best - CONFIG.LEVEL_BELOW), best + CONFIG.LEVEL_ABOVE
    local function ok(m)
        return not exclude[m.id] and (not allow or allow(m))
    end
    local t = WeightedPick(missionList, function(m)
        return ok(m) and m.level >= lo and m.level <= hi
    end)
    if t then
        return t
    end
    -- Too few templates in range (e.g. a new crew at level 1): the
    -- nearest levels, so the board is always full.
    local nearest
    for _, m in ipairs(missionList) do
        if ok(m) then
            local d = math.abs(m.level - best)
            nearest = (nearest == nil or d < nearest) and d or nearest
        end
    end
    if nearest == nil then
        return nil
    end
    return WeightedPick(missionList, function(m)
        return ok(m) and math.abs(m.level - best) == nearest
    end)
end

-- Draw filter: at most MAX_LOCKED_OFFERS open offers that need something
-- the roster lacks. locked = how many the board already has; returns the
-- filter and a function to call with each drawn mission.
local function LockLimit(companions, locked)
    local function allow(m)
        return locked < CONFIG.MAX_LOCKED_OFFERS or MissingFor(m, companions) == nil
    end
    local function took(m)
        if MissingFor(m, companions) then
            locked = locked + 1
        end
    end
    return allow, took
end

local function LockedOpenOffers(board, companions, skipSlots)
    local n = 0
    for slot, o in pairs(board) do
        if not o.missionId and not (skipSlots and skipSlots[slot]) and MissingFor(o.template, companions) then
            n = n + 1
        end
    end
    return n
end

-- Today's board (drawn when missing). Returns { [slot] = offer }, day, lim.
-- The War Room decides how many offers (lim.board_slots).
local function LoadBoard(guid, companions, lim)
    lim = lim or Warband.Limits(guid)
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
    for slot = 1, lim.board_slots do
        local o = board[slot]
        if o and o.missionStatus == "collected" then
            sendsLeft = sendsLeft or (CONFIG.DAILY_MISSIONS - SentToday(guid))
            if sendsLeft > 0 then
                board[slot] = nil
            end
        end
    end

    local best = BestLevel(companions)
    local allow, took = LockLimit(companions, LockedOpenOffers(board, companions))
    for slot = 1, lim.board_slots do
        if not board[slot] then
            local t = DrawMission(best, used, allow)
            if t then
                took(t)
                used[t.id] = true
                board[slot] = { slot = slot, template = t }
                Sql([[
                    INSERT INTO %s (character_guid, day, slot, template_id) VALUES (%d, '%s', %d, %d) AS new
                    ON DUPLICATE KEY UPDATE template_id = new.template_id, mission_id = NULL
                ]], CONFIG.T_BOARD, guid, day, slot, t.id)
            end
        end
    end
    return board, day, lim
end

local function RerollsUsed(guid, day)
    local r = Sql("SELECT rerolls FROM %s WHERE character_guid = %d AND day = '%s'", CONFIG.T_BOARD_DAYS, guid, day)
    return r and r:GetUInt32(0) or 0
end

-- New offers for every open (not sent) slot. Returns nil or a problem.
function Warband.Reroll(guid)
    local companions = LoadCompanions(guid)
    local board, day, lim = LoadBoard(guid, companions)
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
    -- Every open offer is redrawn: only sent ones count toward the lock limit.
    local open = {}
    for slot, o in pairs(board) do
        if not o.missionId then open[slot] = true end
    end
    local allow, took = LockLimit(companions, LockedOpenOffers(board, companions, open))
    for slot = 1, lim.board_slots do
        local o = board[slot]
        if o and not o.missionId then
            local t = DrawMission(best, exclude, allow)
            if t then
                took(t)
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
    slot = Int(slot, 1, 255)
    if not slot then
        return nil, "No such mission on your board."
    end
    ids = ParseIds(ids)
    if not ids or #ids == 0 then
        return nil, "Pick at least one cutthroat."
    end
    local companions, byId = LoadCompanions(guid)
    local board, _, lim = LoadBoard(guid, companions)
    local offer = slot <= lim.board_slots and board[slot] or nil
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
        if c.status == "training" then
            return nil, c.name .. " is in the Training Yard."
        end
        if c.status ~= "idle" then
            return nil, c.name .. " is busy."
        end
        table.insert(chosen, c)
    end
    local missing = MissingFor(offer.template, chosen)
    if missing then
        return nil, missing
    end
    return offer, chosen, Warband.Chance(chosen, offer.template.level, offer.template.type, offer.template.threats), lim
end

-- Mission time for a crew: Fast Feet (best in the crew) makes it shorter.
local function CrewDuration(t, crew)
    return math.max(10, math.floor(t.duration * (100 - CrewBest(crew, "speed")) / 100))
end

-- Preview for the UI: chance, nil, details { duration, threats } or nil,
-- problem (nothing is written except a missing board/starter/skill).
function Warband.Preview(guid, slot, ids)
    local offer, chosen, chance = CheckSend(guid, slot, ids)
    if not offer then
        return nil, chosen
    end
    return chance, nil, { duration = CrewDuration(offer.template, chosen),
        threats = ThreatReport(chosen, offer.template.threats) }
end

-- Sends a mission. Returns mission table or nil, problem.
function Warband.Start(guid, slot, ids, source)
    local offer, chosen, chance, lim = CheckSend(guid, slot, ids)
    if not offer then
        return nil, chosen
    end
    if SentToday(guid) >= CONFIG.DAILY_MISSIONS then
        return nil, string.format("Your crews already went out %d times today (all your characters together). "
            .. "New board in %s.", CONFIG.DAILY_MISSIONS, math.floor(SecondsToReset() / 3600) .. " h")
    end
    local running = Sql("SELECT COUNT(*) FROM %s WHERE character_guid = %d AND status IN ('running', 'ready')",
        CONFIG.T_MISSIONS, guid)
    if running and running:GetUInt32(0) >= lim.max_running then
        return nil, string.format("You already have %d missions out. Collect one first.", lim.max_running)
    end

    local t = offer.template
    local now = os.time()
    local id = NextId(CONFIG.T_MISSIONS)
    local duration = CrewDuration(t, chosen)
    Sql([[
        INSERT INTO %s (id, character_guid, account_id, template_id, started_at, ends_at, chance, status, source)
        VALUES (%d, %d, %d, %d, %d, %d, %d, 'running', '%s')
    ]], CONFIG.T_MISSIONS, id, guid, AccountOf(guid) or 0, t.id, now, now + duration, chance,
        source == "flask" and "flask" or "game")
    for _, c in ipairs(chosen) do
        Sql("INSERT INTO %s (mission_id, companion_id, level_at_start) VALUES (%d, %d, %d)",
            CONFIG.T_MISSION_COMPANIONS, id, c.id, c.level)
        Sql("UPDATE %s SET status = 'mission', mission_id = %d WHERE id = %d AND character_guid = %d",
            CONFIG.T_COMPANIONS, id, c.id, guid)
    end
    Sql("UPDATE %s SET mission_id = %d WHERE character_guid = %d AND day = '%s' AND slot = %d",
        CONFIG.T_BOARD, id, guid, Today(), offer.slot)
    return { id = id, name = t.name, chance = chance, endsAt = now + duration, companions = chosen }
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
    local acc = AccountOf(guid)
    if not acc then
        return false
    end
    Pact.AddMarksToAccount(acc, marks, "War Table", true)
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
    local board = LoadBoard(guid, (LoadCompanions(guid)))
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

    -- The crew's skills: Greedy (Plunder), Field Medic (injuries), Quick
    -- Learner (own XP). Nobody can train while out, so these are the skills
    -- they left with.
    local _, roster = LoadCompanions(guid)
    local crew = {}
    local cq = Sql("SELECT companion_id FROM %s WHERE mission_id = %d", CONFIG.T_MISSION_COMPANIONS, missionId)
    if cq then
        repeat
            local m = roster[cq:GetUInt32(0)]
            if m then table.insert(crew, m) end
        until not cq:NextRow()
    end
    local greedy, medic = CrewBest(crew, "plunder"), CrewBest(crew, "injury")

    local success = math.random(1, 100) <= chance
    local result = { id = missionId, templateId = t.id, name = t.name, icon = t.icon, chance = chance,
        success = success, type = t.type, danger = t.danger, rare = t.rare,
        plunder = 0, gold = 0, marks = 0, honor = 0, items = {}, companions = {} }

    if success then
        local plunder = math.floor(t.plunder * (100 + greedy) / 100)
        result.plunder, result.gold = plunder, t.gold
        result.greedy = plunder > t.plunder and (plunder - t.plunder) or nil
        if plunder > 0 then
            Warband.AddPlunder(guid, plunder)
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
    if medic > 0 and hurtChance > 0 then
        hurtChance = math.floor(hurtChance * (100 - medic) / 100)
        result.medic = medic
    end
    -- The Infirmary building shortens the stay, the Mess Hall feeds XP.
    local lim = Warband.Limits(guid)
    local hurtSeconds = injury and Pct(math.max(10, math.floor(injury.hours * 3600 /
        math.max(1, CONFIG.TEST_TIME_DIVISOR or 1))), lim.heal_time_pct) or 0
    local c = Sql([[
        SELECT c.id, c.template_id, c.level, c.xp, c.rarity FROM %s mc JOIN %s c ON c.id = mc.companion_id
        WHERE mc.mission_id = %d
    ]], CONFIG.T_MISSION_COMPANIONS, CONFIG.T_COMPANIONS, missionId)
    if c then
        repeat
            local id, tpl, level, xp = c:GetUInt32(0), companionTemplates[c:GetUInt32(1)], c:GetUInt32(2), c:GetUInt32(3)
            local before, got = level, 0
            if level < CONFIG.MAX_LEVEL then
                got = math.floor(gain * (100 + (roster[id] and CrewBest({ roster[id] }, "xp") or 0)) / 100
                    * lim.companion_xp_pct / 100)
                xp = xp + got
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
                maxed = level >= CONFIG.MAX_LEVEL,
                rarity = (not c:IsNull(4) and c:GetUInt32(4)) or (tpl and tpl.rarity) or 1,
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

-- ---------------------------------------------------------
-- Training Yard (promotion)
-- ---------------------------------------------------------

local function TrainSeconds(hours)
    return math.max(10, math.floor(hours * 3600 / math.max(1, CONFIG.TEST_TIME_DIVISOR or 1)))
end

-- What a promotion of this companion would take (for the window too).
-- lim (optional): the account's limits (Training Yard and Infirmary buildings).
function Warband.PromotionFor(c, lim)
    lim = lim or BaseLimits()
    local p = CONFIG.PROMOTION[c.rarity]
    if not p then
        return { max = true }
    end
    local hours = p.hours + p.hoursPerLevel * c.level
    return {
        to = p.to, minLevel = p.minLevel, ready = c.level >= p.minLevel,
        plunder = p.plunder + p.plunderPerLevel * c.level,
        seconds = Pct(TrainSeconds(hours), lim.train_time_pct), realHours = hours,
        injury = p.injury, injurySeconds = Pct(TrainSeconds(p.injuryHours), lim.heal_time_pct),
        injuryHours = p.injuryHours,
    }
end

local function YardCount(guid)
    local r = Sql("SELECT COUNT(*) FROM %s WHERE character_guid = %d AND status = 'running'", CONFIG.T_TRAINING, guid)
    return r and r:GetUInt32(0) or 0
end

-- Starts a promotion. Returns the training table or nil, problem.
function Warband.StartTraining(guid, companionId, source)
    local _, byId = LoadCompanions(guid)
    local c = byId[Int(companionId, 1, 4294967295) or 0]
    if not c then
        return nil, "That cutthroat isn't yours."
    end
    if c.status ~= "idle" then
        return nil, c.name .. " isn't free (" .. c.status .. ")."
    end
    local lim = Warband.Limits(guid)
    local p = Warband.PromotionFor(c, lim)
    if p.max then
        return nil, c.name .. " is already Epic. Nothing left to teach."
    end
    if not p.ready then
        return nil, string.format("%s needs level %d for that.", c.name, p.minLevel)
    end
    if YardCount(guid) >= lim.yard_slots then
        return nil, string.format("The Training Yard is full (%d).", lim.yard_slots)
    end
    if not SpendPlunder(guid, p.plunder) then
        return nil, string.format("Training costs %d Plunder. You have %d.", p.plunder, Warband.GetPlunder(guid))
    end
    local now = os.time()
    local id = NextId(CONFIG.T_TRAINING)
    Sql([[
        INSERT INTO %s (id, character_guid, companion_id, kind, from_rarity, to_rarity, level, plunder, started_at,
                        ends_at, status, source)
        VALUES (%d, %d, %d, 'promote', %d, %d, %d, %d, %d, %d, 'running', '%s')
    ]], CONFIG.T_TRAINING, id, guid, c.id, c.rarity, p.to, c.level, p.plunder, now, now + p.seconds,
        source == "flask" and "flask" or "game")
    Sql("UPDATE %s SET status = 'training', train_id = %d WHERE id = %d AND character_guid = %d AND status = 'idle'",
        CONFIG.T_COMPANIONS, id, c.id, guid)
    return { id = id, name = c.name, to = p.to, endsAt = now + p.seconds, plunder = p.plunder }
end

-- Skill training (Training v2) for one companion: what each kind would take.
-- { learn = { plunder, seconds, injury, choices } (nil when no free slot),
--   swap = { plunder, seconds, injury, choices } (nil when nothing to swap),
--   rank = { [skillId] = { to, minLevel, ready, plunder, seconds, injury } } }
function Warband.SkillTrainingFor(c, lim)
    lim = lim or BaseLimits()
    local out = { rank = {} }
    local L = CONFIG.SKILL_LEARN
    local own = CrewBest({ c }, "injury")
    local function hurt(pct)
        return math.floor(pct * (100 - own) / 100)
    end
    local choices = {}
    for _, sk in ipairs(SkillPool(c.specialty)) do
        if KnownRank(c, sk.id) == 0 then
            table.insert(choices, sk.id)
        end
    end
    local learnHours = L.hours + L.hoursPerLevel * c.level
    local learn = { plunder = L.plunder + L.plunderPerLevel * c.level,
        seconds = Pct(TrainSeconds(learnHours), lim.train_time_pct), realHours = learnHours, injury = hurt(L.injury),
        injurySeconds = Pct(TrainSeconds(L.injuryHours), lim.heal_time_pct), choices = choices }
    if #(c.skills or {}) < (c.slots or 1) and #choices > 0 then
        out.learn = learn
    end
    if #(c.skills or {}) > 0 and #choices > 0 then
        out.swap = learn
    end
    for _, s in ipairs(c.skills or {}) do
        local R = CONFIG.SKILL_RANK[s.rank + 1]
        if R then
            out.rank[s.id] = { to = s.rank + 1, minLevel = R.minLevel, ready = c.level >= R.minLevel,
                plunder = R.plunder, seconds = Pct(TrainSeconds(R.hours), lim.train_time_pct), realHours = R.hours,
                injury = hurt(R.injury), injurySeconds = Pct(TrainSeconds(R.injuryHours), lim.heal_time_pct) }
        end
    end
    return out
end

-- Starts a skill training: kind "learn" (skillId into a free slot), "rank"
-- (skillId one rank up) or "swap" (forget oldSkillId, learn skillId at rank 1).
-- Returns the training table or nil, problem.
function Warband.StartSkillTraining(guid, companionId, kind, skillId, oldSkillId, source)
    local _, byId = LoadCompanions(guid)
    local c = byId[Int(companionId, 1, 4294967295) or 0]
    if not c then
        return nil, "That cutthroat isn't yours."
    end
    if kind ~= "learn" and kind ~= "rank" and kind ~= "swap" then
        return nil, "No such training."
    end
    if c.status ~= "idle" then
        return nil, c.name .. " isn't free (" .. c.status .. ")."
    end
    skillId = Int(skillId, 1, 65535)
    local sk = skillId and skills[skillId]
    if not sk then
        return nil, "No such skill."
    end
    local lim = Warband.Limits(guid)
    local plan = Warband.SkillTrainingFor(c, lim)
    local p, slot, toRank, old
    if kind == "rank" then
        local known = KnownRank(c, skillId)
        if known == 0 then
            return nil, c.name .. " doesn't know " .. sk.name .. "."
        end
        p = plan.rank[skillId]
        if not p then
            return nil, sk.name .. " is already at the top rank."
        end
        if not p.ready then
            return nil, string.format("%s needs level %d for %s rank %d.", c.name, p.minLevel, sk.name, p.to)
        end
        toRank = p.to
        for _, s in ipairs(c.skills) do
            if s.id == skillId then slot = s.slot end
        end
    else
        if KnownRank(c, skillId) > 0 then
            return nil, c.name .. " already knows " .. sk.name .. "."
        end
        if not CanLearn(c.specialty, sk) then
            return nil, string.format("%s is a %s skill; %s works %s.", sk.name, sk.specialty or "special",
                c.name, c.specialty)
        end
        toRank = 1
        if kind == "learn" then
            p = plan.learn
            if not p then
                return nil, string.format("%s has no free skill slot (%d). Swap one, or promote first.", c.name,
                    c.slots or 1)
            end
            local used = {}
            for _, s in ipairs(c.skills) do used[s.slot] = true end
            for i = 1, c.slots do
                if not used[i] then slot = i break end
            end
        else
            p = plan.swap
            old = Int(oldSkillId, 1, 65535)
            for _, s in ipairs(c.skills) do
                if s.id == old then slot = s.slot end
            end
            if not p or not slot then
                return nil, c.name .. " doesn't know that skill."
            end
        end
    end
    if not slot then
        return nil, "No skill slot for that."
    end
    if YardCount(guid) >= lim.yard_slots then
        return nil, string.format("The Training Yard is full (%d).", lim.yard_slots)
    end
    if not SpendPlunder(guid, p.plunder) then
        return nil, string.format("Training costs %d Plunder. You have %d.", p.plunder, Warband.GetPlunder(guid))
    end
    local now = os.time()
    local id = NextId(CONFIG.T_TRAINING)
    Sql([[
        INSERT INTO %s (id, character_guid, companion_id, kind, from_rarity, to_rarity, skill_id, old_skill_id, slot,
                        to_rank, level, plunder, started_at, ends_at, status, source)
        VALUES (%d, %d, %d, '%s', %d, %d, %d, %s, %d, %d, %d, %d, %d, %d, 'running', '%s')
    ]], CONFIG.T_TRAINING, id, guid, c.id, kind, c.rarity, c.rarity, skillId, old and tostring(old) or "NULL", slot,
        toRank, c.level, p.plunder, now, now + p.seconds, source == "flask" and "flask" or "game")
    Sql("UPDATE %s SET status = 'training', train_id = %d WHERE id = %d AND character_guid = %d AND status = 'idle'",
        CONFIG.T_COMPANIONS, id, c.id, guid)
    return { id = id, name = c.name, kind = kind, skill = sk.name, toRank = toRank,
        old = old and skills[old] and skills[old].name or nil, endsAt = now + p.seconds, plunder = p.plunder }
end

local notifyTraining = nil      -- set below (toasts need Changed and Toast)

-- Finishes due trainings (one character, or everyone when guid is nil):
-- new rarity, the injury roll, idle or the Infirmary.
local function FinishTrainings(guid)
    local now = os.time()
    local r = Sql("SELECT id, character_guid, companion_id, from_rarity, to_rarity, kind, skill_id, old_skill_id, slot, "
        .. "to_rank FROM %s WHERE status = 'running' AND ends_at <= %d%s", CONFIG.T_TRAINING, now,
        guid and string.format(" AND character_guid = %d", guid) or "")
    if not r then
        return
    end
    local due = {}
    repeat
        table.insert(due, { id = r:GetUInt32(0), guid = r:GetUInt32(1), companion = r:GetUInt32(2),
            from = r:GetUInt32(3), to = r:GetUInt32(4), kind = r:GetString(5),
            skill = not r:IsNull(6) and r:GetUInt32(6) or nil, oldSkill = not r:IsNull(7) and r:GetUInt32(7) or nil,
            slot = not r:IsNull(8) and r:GetUInt32(8) or nil, toRank = not r:IsNull(9) and r:GetUInt32(9) or nil })
    until not r:NextRow()
    for _, d in ipairs(due) do
        -- Injury: promotion by rarity; skills by kind, less with the
        -- cutthroat's own Field Medic.
        local injury, injuryHours = 0, 2
        if d.kind == "promote" then
            local p = CONFIG.PROMOTION[d.from] or {}
            injury, injuryHours = p.injury or 0, p.injuryHours or 2
        else
            local p = d.kind == "rank" and CONFIG.SKILL_RANK[d.toRank or 0] or CONFIG.SKILL_LEARN
            local medic = 0
            local q = Sql("SELECT skill_id, `rank` FROM %s WHERE companion_id = %d", CONFIG.T_COMPANION_SKILLS,
                d.companion)
            if q then
                local own = { skills = {} }
                repeat
                    table.insert(own.skills, { id = q:GetUInt32(0), rank = Clamp(q:GetUInt32(1), 1, 3) })
                until not q:NextRow()
                medic = CrewBest({ own }, "injury")
            end
            injury = math.floor(((p and p.injury) or 0) * (100 - medic) / 100)
            injuryHours = (p and p.injuryHours) or 1
        end
        local hurt = injury > 0 and math.random(1, 100) <= injury
        -- Guarded: only the first caller finishes it.
        Sql("UPDATE %s SET status = 'done', injured = %d WHERE id = %d AND status = 'running'",
            CONFIG.T_TRAINING, hurt and 1 or 0, d.id)
        if d.kind == "learn" and d.skill and d.slot then
            Sql([[
                INSERT INTO %s (companion_id, slot, skill_id, `rank`, learned_at) VALUES (%d, %d, %d, 1, %d) AS new
                ON DUPLICATE KEY UPDATE skill_id = new.skill_id, `rank` = 1, learned_at = new.learned_at
            ]], CONFIG.T_COMPANION_SKILLS, d.companion, d.slot, d.skill, now)
        elseif d.kind == "rank" and d.skill and d.toRank then
            Sql("UPDATE %s SET `rank` = GREATEST(`rank`, %d) WHERE companion_id = %d AND skill_id = %d",
                CONFIG.T_COMPANION_SKILLS, d.toRank, d.companion, d.skill)
        elseif d.kind == "swap" and d.skill and d.oldSkill then
            Sql("UPDATE %s SET skill_id = %d, `rank` = 1, learned_at = %d WHERE companion_id = %d AND skill_id = %d",
                CONFIG.T_COMPANION_SKILLS, d.skill, now, d.companion, d.oldSkill)
        end
        local rarity = d.kind == "promote" and string.format("rarity = %d, ", d.to) or ""
        if hurt then
            Sql("UPDATE %s SET %sstatus = 'infirmary', heals_at = %d, train_id = NULL "
                .. "WHERE id = %d AND train_id = %d", CONFIG.T_COMPANIONS, rarity,
                now + Pct(TrainSeconds(injuryHours), Warband.Limits(d.guid).heal_time_pct), d.companion, d.id)
        else
            Sql("UPDATE %s SET %sstatus = 'idle', train_id = NULL WHERE id = %d AND train_id = %d",
                CONFIG.T_COMPANIONS, rarity, d.companion, d.id)
        end
        if notifyTraining then
            pcall(notifyTraining, d, hurt)
        end
    end
end
Warband.FinishTrainings = FinishTrainings

-- Heal every companion in the Infirmary at once (all or nothing).
-- Returns Plunder paid, count or nil, problem.
function Warband.HealAll(guid)
    local list = LoadCompanions(guid)
    local cost, n = 0, 0
    for _, c in ipairs(list) do
        if c.status == "infirmary" then
            cost, n = cost + c.healCost, n + 1
        end
    end
    if n == 0 then
        return nil, "Nobody is in the Infirmary."
    end
    if not SpendPlunder(guid, cost) then
        return nil, string.format("The doctor wants %d Plunder for everyone. You have %d.", cost, Warband.GetPlunder(guid))
    end
    Sql("UPDATE %s SET status = 'idle', heals_at = NULL WHERE character_guid = %d AND status = 'infirmary'",
        CONFIG.T_COMPANIONS, guid)
    return cost, n
end

-- GM/testing: put a mission template on today's board (a given slot, or
-- the first one not sent). Returns slot or nil, problem.
function Warband.ForceOffer(guid, templateId, slot)
    local t = missionTemplates[Int(templateId, 1, 4294967295) or 0]
    if not t then
        return nil, "No such mission template."
    end
    local board, _, lim = LoadBoard(guid, (LoadCompanions(guid)))
    slot = Int(slot, 1, lim.board_slots)
    if not slot then
        for i = 1, lim.board_slots do
            if board[i] and not board[i].missionId then slot = i break end
        end
    end
    if not slot then
        return nil, "Every offer is out; give a slot (1-" .. lim.board_slots .. ")."
    end
    if board[slot] and board[slot].missionStatus and board[slot].missionStatus ~= "collected" then
        return nil, "That offer is under way."
    end
    Sql([[
        INSERT INTO %s (character_guid, day, slot, template_id) VALUES (%d, '%s', %d, %d) AS new
        ON DUPLICATE KEY UPDATE template_id = new.template_id, mission_id = NULL
    ]], CONFIG.T_BOARD, guid, Today(), slot, t.id)
    return slot, t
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
        if res.plunder > 0 then
            table.insert(parts, "+" .. res.plunder .. " Plunder" .. (res.greedy and (" (Greedy +" .. res.greedy .. ")") or ""))
        end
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

-- The Tavern (Hideout): a free Cutthroat's Contract every free_contract_days
-- (divided by HIDEOUT_TEST_DIVISOR while testing), sometimes Rare or Epic.
-- Account-wide: whichever character opens the War Table first when it is
-- due gets it (bags, or mail). Returns gift or nil, seconds until the next.
local function TavernGift(guid, lim)
    local acc = AccountOf(guid)
    if not acc or (lim.free_contract_days or 0) <= 0 then
        return nil
    end
    local r = Sql("SELECT tavern_at FROM %s WHERE account_id = %d", CONFIG.T_HIDEOUTS, acc)
    if not r then
        return nil
    end
    local now = os.time()
    if r:IsNull(0) then
        Sql("UPDATE %s SET tavern_at = %d WHERE account_id = %d AND tavern_at IS NULL", CONFIG.T_HIDEOUTS, now, acc)
        return nil
    end
    local last = r:GetUInt32(0)
    local every = math.max(10, math.floor(lim.free_contract_days * 86400 / math.max(1, CONFIG.HIDEOUT_TEST_DIVISOR or 1)))
    if now < last + every then
        return nil, last + every - now
    end
    local roll = math.random(1, 100)
    local rarity = roll <= lim.free_contract_epic_pct and 3
        or (roll <= lim.free_contract_epic_pct + lim.free_contract_rare_pct and 2 or 1)
    local entry = CONFIG.CONTRACT_ITEMS[rarity]
    if not entry then
        return nil                       -- items not on the server (SetupItems switched them off)
    end
    -- Claim first (guarded), then hand it over.
    Sql("UPDATE %s SET tavern_at = %d WHERE account_id = %d AND tavern_at = %d", CONFIG.T_HIDEOUTS, now, acc, last)
    local name = RARITY_NAMES[rarity] .. " Cutthroat's Contract"
    Deliver(guid, "The Tavern", 0, { { entry = entry, count = 1, name = name } })
    return { rarity = rarity, entry = entry, name = name }, every
end

function Warband.GetState(guid)
    FinishTrainings(guid)
    local starter = EnsureStarter(guid)
    local lim, levels = Warband.Limits(guid)
    local gift, giftIn = TavernGift(guid, lim)
    local companions, byId = LoadCompanions(guid)
    local board, day = LoadBoard(guid, companions, lim)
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
    for slot = 1, lim.board_slots do
        local o = board[slot]
        if o then
            local t = o.template
            table.insert(offers, {
                slot = slot, taken = o.missionId ~= nil, missionId = o.missionId, missionStatus = o.missionStatus,
                success = o.success, templateId = t.id, name = t.name, text = t.text,
                icon = t.icon, level = t.level, duration = t.duration, slots = t.slots, plunder = t.plunder,
                gold = t.gold, xpItems = t.xpItems, contractChance = t.contractChance, contractRarity = t.contractRarity,
                type = t.type, danger = t.danger, rare = t.rare, marks = (Pact and t.marks) or 0, honor = t.honor,
                -- Training v2: threats (counted against the whole idle roster
                -- only as a hint; the crew decides), what it needs, locked.
                threats = ThreatReport({}, t.threats),
                req = t.req and { skill = t.req.skill, rank = t.req.rank, specialty = t.req.specialty,
                    rarity = t.req.rarity, template = t.req.template } or nil,
                reqText = RequirementText(t),
                locked = (not o.missionId) and MissingFor(t, companions) or nil,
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

    -- The Infirmary: what put each patient there, and the last casualties.
    local casualties, injuredBy = {}, {}
    local q = Sql([[
        SELECT mc.companion_id, m.template_id, m.collected_at
        FROM %s mc JOIN %s m ON m.id = mc.mission_id
        WHERE m.character_guid = %d AND mc.injured = 1 ORDER BY m.collected_at DESC LIMIT 12
    ]], CONFIG.T_MISSION_COMPANIONS, CONFIG.T_MISSIONS, guid)
    if q then
        repeat
            local cid, t = q:GetUInt32(0), missionTemplates[q:GetUInt32(1)]
            local at = q:IsNull(2) and now or q:GetUInt32(2)
            if not injuredBy[cid] then injuredBy[cid] = t end
            if #casualties < 8 then
                local c = byId[cid]
                table.insert(casualties, { companionId = cid, name = c and c.name or "A former cutthroat",
                    rarity = c and c.rarity or 1, mission = t and t.name or "?", ago = math.max(0, now - at) })
            end
        until not q:NextRow()
    end
    for _, c in ipairs(companions) do
        if c.status == "infirmary" then
            local t = injuredBy[c.id]
            c.injuredOn = t and t.name or nil
            local inj = t and CONFIG.INJURY[t.danger]
            c.healTotal = inj and Pct(math.max(10, math.floor(inj.hours * 3600 / math.max(1, CONFIG.TEST_TIME_DIVISOR or 1))),
                lim.heal_time_pct) or c.healsIn
            c.healTotal = math.max(c.healTotal, c.healsIn or 0)
        end
    end

    -- Grimsby's records: totals, most frequent patient, deadliest job.
    local records = { total = 0 }
    local tq = Sql([[
        SELECT COUNT(*) FROM %s mc JOIN %s m ON m.id = mc.mission_id WHERE m.character_guid = %d AND mc.injured = 1
    ]], CONFIG.T_MISSION_COMPANIONS, CONFIG.T_MISSIONS, guid)
    records.total = tq and tq:GetUInt32(0) or 0
    if records.total > 0 then
        local pq = Sql([[
            SELECT mc.companion_id, COUNT(*) n FROM %s mc JOIN %s m ON m.id = mc.mission_id
            WHERE m.character_guid = %d AND mc.injured = 1 GROUP BY mc.companion_id ORDER BY n DESC LIMIT 1
        ]], CONFIG.T_MISSION_COMPANIONS, CONFIG.T_MISSIONS, guid)
        if pq then
            local c = byId[pq:GetUInt32(0)]
            records.patient = { name = c and c.name or "A former cutthroat", rarity = c and c.rarity or 1,
                count = pq:GetUInt32(1) }
        end
        local mq = Sql([[
            SELECT m.template_id, COUNT(*) n FROM %s mc JOIN %s m ON m.id = mc.mission_id
            WHERE m.character_guid = %d AND mc.injured = 1 GROUP BY m.template_id ORDER BY n DESC LIMIT 1
        ]], CONFIG.T_MISSION_COMPANIONS, CONFIG.T_MISSIONS, guid)
        if mq then
            local t = missionTemplates[mq:GetUInt32(0)]
            records.mission = { name = t and t.name or "?", count = mq:GetUInt32(1) }
        end
    end

    -- Training Yard: promotion and skill training per companion.
    local yard = 0
    for _, c in ipairs(companions) do
        c.promote = Warband.PromotionFor(c, lim)
        c.skillTrain = Warband.SkillTrainingFor(c, lim)
        if c.status == "training" then yard = yard + 1 end
    end

    -- The skill book for the window (config; small).
    local book = {}
    for _, sk in ipairs(skillList) do
        table.insert(book, { id = sk.id, name = sk.name, icon = sk.icon, kind = sk.kind, specialty = sk.specialty,
            threat = sk.threat, threatIcon = sk.threatIcon, effect = sk.effect, values = sk.values,
            description = sk.description })
    end

    local used = RerollsUsed(guid, day)
    return {
        yard = yard,
        yardSlots = lim.yard_slots,
        skills = book,
        skillSlots = CONFIG.SKILL_SLOTS,
        threatUnmet = CONFIG.THREAT_UNMET,
        maxLocked = CONFIG.MAX_LOCKED_OFFERS,
        casualties = casualties,
        records = records,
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
        dailyPerAccount = true,
        maxRunning = lim.max_running,
        maxCompanions = lim.roster_cap,
        boardSlots = lim.board_slots,
        limits = lim,
        hideout = Warband.GetHideout(guid, lim, levels),
        tavernGift = gift,
        tavernIn = giftIn,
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

-- ---------------------------------------------------------
-- Training quotes for the web panel (2026-12-03). The web never computes
-- prices itself: on a 'quote' order and after every training-related order
-- the server writes what PromotionFor / SkillTrainingFor say, as JSON.
-- ---------------------------------------------------------

local function JsonEncode(v)
    local t = type(v)
    if t == "nil" then
        return "null"
    elseif t == "boolean" then
        return v and "true" or "false"
    elseif t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then
            return "null"
        end
        return v == math.floor(v) and string.format("%d", v) or string.format("%.4f", v)
    elseif t == "string" then
        return '"' .. v:gsub('[%c"\\]', function(ch)
            local map = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\t"] = "\\t" }
            return map[ch] or string.format("\\u%04x", ch:byte())
        end) .. '"'
    elseif t == "table" then
        local n = #v
        if n > 0 or next(v) == nil then                 -- array (an empty table is written as [])
            local parts = {}
            for i = 1, n do parts[i] = JsonEncode(v[i]) end
            return "[" .. table.concat(parts, ",") .. "]"
        end
        local parts = {}
        for k, val in pairs(v) do
            table.insert(parts, JsonEncode(tostring(k)) .. ":" .. JsonEncode(val))
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    return "null"
end

function Warband.WriteWebQuote(guid)
    local list = LoadCompanions(guid)
    local lim = Warband.Limits(guid)
    local out = { at = os.time(), yard = lim.yard_slots, companions = {} }
    for _, c in ipairs(list) do
        local e = { id = c.id, slots = c.slots or 1, skills = {}, promotion = Warband.PromotionFor(c, lim) }
        for _, s in ipairs(c.skills or {}) do
            table.insert(e.skills, { id = s.id, rank = s.rank })
        end
        local st = Warband.SkillTrainingFor(c, lim)
        e.learn, e.swap = st.learn, st.swap
        e.rank = {}
        for id, r in pairs(st.rank) do
            r.skill = id
            table.insert(e.rank, r)
        end
        table.insert(out.companions, e)
    end
    local json = JsonEncode(out):gsub("\\", "\\\\"):gsub("'", "''")
    Sql([[
        INSERT INTO %s (character_guid, data, updated_at) VALUES (%d, '%s', %d)
        ON DUPLICATE KEY UPDATE data = VALUES(data), updated_at = VALUES(updated_at)
    ]], CONFIG.T_WEB_QUOTES, guid, json, out.at)
    return #out.companions
end

local QUOTE_AFTER = { train = true, learn = true, rank = true, swap = true, heal = true, healall = true,
    collect = true, build = true, cancel_build = true, start = true }

local function CharacterExists(guid)
    return CharDBQuery(string.format("SELECT 1 FROM characters WHERE guid = %d", guid)) ~= nil
end

local function ProcessRequests()
    local r = Sql([[
        SELECT id, character_guid, action, board_slot, mission_id, companion_ids, skill_id, old_skill_id, building_id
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
            skill = not r:IsNull(6) and r:GetUInt32(6) or nil,
            oldSkill = not r:IsNull(7) and r:GetUInt32(7) or nil,
            building = not r:IsNull(8) and r:GetUInt32(8) or nil,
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
        elseif q.action == "train" then
            local tr, why = Warband.StartTraining(q.guid, q.ids and q.ids:match("^%s*(%d+)%s*$"), "flask")
            if tr then
                text = string.format("%s is training for %s.", tr.name, RARITY_NAMES[tr.to])
            else
                ok, problem = false, why
            end
        elseif q.action == "learn" or q.action == "rank" or q.action == "swap" then
            local tr, why = Warband.StartSkillTraining(q.guid, q.ids and q.ids:match("^%s*(%d+)%s*$"), q.action,
                q.skill, q.oldSkill, "flask")
            if tr then
                text = string.format("%s is training %s%s.", tr.name, tr.skill,
                    tr.kind == "rank" and (" rank " .. tr.toRank) or "")
            else
                ok, problem = false, why
            end
        elseif q.action == "healall" then
            local paid, n = Warband.HealAll(q.guid)
            if paid then
                text = string.format("%d healed for %d Plunder.", n, paid)
            else
                ok, problem = false, n
            end
        elseif q.action == "reroll" then
            local why, changed = Warband.Reroll(q.guid)
            if why then
                ok, problem = false, why
            else
                text = changed .. " new offers."
            end
        elseif q.action == "build" then
            local b, why = Warband.Build(q.guid, q.building, "flask")
            if b then
                text = string.format("Building %s level %d for %d Plunder, done in %d min.", b.name, b.level, b.plunder,
                    math.ceil((b.endsAt - os.time()) / 60))
            else
                ok, problem = false, why
            end
        elseif q.action == "cancel_build" then
            local refund, name = Warband.CancelBuild(q.guid, q.building)
            if refund then
                text = string.format("%s: building stopped, %d Plunder back.", name, refund)
            else
                ok, problem = false, name
            end
        elseif q.action == "quote" then
            text = string.format("Prices for %d cutthroats.", Warband.WriteWebQuote(q.guid))
        else
            ok, problem = false, "Unknown action."
        end
        if ok and QUOTE_AFTER[q.action] then
            local qok, qerr = pcall(Warband.WriteWebQuote, q.guid)
            if not qok then
                PrintError("[Warband] web quote failed: " .. tostring(qerr))
            end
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
    ok, err = pcall(FinishTrainings, nil)
    if not ok then
        PrintError("[Warband] tick (training) failed: " .. tostring(err))
    end
    ok, err = pcall(FinishBuilds, nil)
    if not ok then
        PrintError("[Warband] tick (hideout) failed: " .. tostring(err))
    end
end

-- Web orders on their own short timer. Finished missions/builds first,
-- so "collect" right at the end of a countdown isn't refused as early.
-- ---------------------------------------------------------
-- Admin actions (web panel, GM level 3+; user 2026-12-03: "Plunder, missions
-- cancelation or finishing these kind of things"). Also used by .wt finish /
-- resetday. Each returns a text, or nil, problem.
-- ---------------------------------------------------------

-- Plunder +/- for the character's account; never below 0.
function Warband.AdminPlunder(guid, delta)
    delta = math.floor(tonumber(delta) or 0)
    local acc = AccountOf(guid)
    if not acc then
        return nil, "No such character."
    end
    if delta == 0 or math.abs(delta) > 10000000 then
        return nil, "Amount must be between -10,000,000 and 10,000,000 and not 0."
    end
    local before = Warband.GetPlunder(guid)
    Sql([[
        INSERT INTO %s (account_id, plunder) VALUES (%d, %d) AS new
        ON DUPLICATE KEY UPDATE plunder = GREATEST(0, CAST(%s.plunder AS SIGNED) + %d)
    ]], CONFIG.T_WALLETS, acc, math.max(0, delta), CONFIG.T_WALLETS, delta)
    local after = Warband.GetPlunder(guid)
    return string.format("Plunder %s%d: %d -> %d.", delta > 0 and "+" or "", delta, before, after)
end

-- Running missions, trainings and buildings end now (the Tavern's next contract is due).
function Warband.AdminFinish(guid)
    local now = os.time()
    Sql("UPDATE %s SET ends_at = %d WHERE character_guid = %d AND status = 'running'", CONFIG.T_MISSIONS, now, guid)
    Sql("UPDATE %s SET ends_at = %d WHERE character_guid = %d AND status = 'running'", CONFIG.T_TRAINING, now, guid)
    local acc = AccountOf(guid)
    if acc and CONFIG.HIDEOUT_ENABLED then
        Sql("UPDATE %s SET finishes_at = %d WHERE account_id = %d AND upgrading_to IS NOT NULL",
            CONFIG.T_HIDEOUT_BUILDINGS, now, acc)
        Sql("UPDATE %s SET tavern_at = tavern_at - 86400 * 7 WHERE account_id = %d AND tavern_at IS NOT NULL",
            CONFIG.T_HIDEOUTS, acc)
    end
    MarkFinished()
    FinishTrainings(guid)
    if acc then FinishBuilds(acc) end
    return "Running missions, trainings and buildings are finished (the Tavern's next contract is due)."
end

-- Today's collected missions move to yesterday: the daily limit starts again (per account).
function Warband.AdminResetDay(guid)
    Sql("UPDATE %s SET started_at = started_at - 86400, ends_at = ends_at - 86400 WHERE account_id = %d "
        .. "AND started_at >= %d AND status = 'collected'", CONFIG.T_MISSIONS, AccountOf(guid) or 0, DayStart())
    return string.format("Daily limit reset: %d of %d sent today.", SentToday(guid), CONFIG.DAILY_MISSIONS)
end

-- A new day for one character: the daily limit starts again, today's offers
-- that aren't under way (and the day's rerolls) are thrown away, and a fresh
-- board is drawn now. Running / ready missions keep their offer.
function Warband.AdminNewDay(guid)
    Warband.AdminResetDay(guid)
    local day = Today()
    Sql([[
        DELETE b FROM %s b LEFT JOIN %s m ON m.id = b.mission_id
        WHERE b.character_guid = %d AND b.day = '%s'
          AND (b.mission_id IS NULL OR m.id IS NULL OR m.status = 'collected')
    ]], CONFIG.T_BOARD, CONFIG.T_MISSIONS, guid, day)
    Sql("DELETE FROM %s WHERE character_guid = %d AND day = '%s'", CONFIG.T_BOARD_DAYS, guid, day)
    local board = LoadBoard(guid, (LoadCompanions(guid)))
    local n = 0
    for _ in pairs(board or {}) do n = n + 1 end
    return string.format("New day: fresh board (%d offers), daily limit and rerolls reset.", n)
end

-- The same for every character that has used the War Table. Returns the count.
function Warband.AdminNewDayAll()
    local guids = {}
    local r = Sql("SELECT DISTINCT character_guid FROM %s", CONFIG.T_COMPANIONS)
    if r then
        repeat table.insert(guids, r:GetUInt32(0)) until not r:NextRow()
    end
    for _, guid in ipairs(guids) do
        Warband.AdminNewDay(guid)
        Changed(guid)
    end
    return string.format("New day for everyone: %d characters got a fresh board and their daily limit back.", #guids)
end

-- A running (or ready, not collected) mission is called off: no rewards, the crew
-- comes home unhurt, the offer goes back on the board, it doesn't count for the day.
function Warband.AdminCancelMission(guid, missionId)
    missionId = Int(missionId, 1, 4294967295)
    local r = missionId and Sql("SELECT status FROM %s WHERE id = %d AND character_guid = %d",
        CONFIG.T_MISSIONS, missionId, guid)
    if not r then
        return nil, "No such mission for this character."
    end
    if r:GetString(0) == "collected" then
        return nil, "That mission is already collected."
    end
    Sql("UPDATE %s SET status = 'idle', mission_id = NULL WHERE character_guid = %d AND mission_id = %d",
        CONFIG.T_COMPANIONS, guid, missionId)
    Sql("UPDATE %s SET mission_id = NULL WHERE character_guid = %d AND mission_id = %d", CONFIG.T_BOARD, guid,
        missionId)
    Sql("DELETE FROM %s WHERE id = %d AND character_guid = %d", CONFIG.T_MISSIONS, missionId, guid)
    return "Mission called off: the crew is home and the offer is back on the board."
end

-- Everyone in the Infirmary is healed for free.
function Warband.AdminHealAll(guid)
    local r = Sql("SELECT COUNT(*) FROM %s WHERE character_guid = %d AND status = 'infirmary'", CONFIG.T_COMPANIONS,
        guid)
    local n = r and r:GetUInt32(0) or 0
    Sql("UPDATE %s SET status = 'idle', heals_at = NULL WHERE character_guid = %d AND status = 'infirmary'",
        CONFIG.T_COMPANIONS, guid)
    return n == 0 and "Nobody was hurt." or string.format("%d healed for free.", n)
end

local function AdminLevel(accountId)
    local r = Sql("SELECT MAX(gmlevel) FROM acore_auth.account_access WHERE id = %d AND RealmID IN (-1, %d)",
        accountId, CONFIG.REALM_ID)
    return r and not r:IsNull(0) and r:GetUInt32(0) or 0
end

local function ProcessAdminActions()
    local rows = {}
    local r = Sql("SELECT id, admin_account_id, action, character_guid, amount, target_id FROM %s "
        .. "WHERE status = 'pending' ORDER BY id LIMIT 20", CONFIG.T_ADMIN)
    if r then
        repeat
            table.insert(rows, { id = r:GetUInt32(0), admin = r:GetUInt32(1), action = r:GetString(2),
                guid = r:GetUInt32(3), amount = r:GetInt32(4), target = not r:IsNull(5) and r:GetUInt32(5) or nil })
        until not r:NextRow()
    end
    for _, a in ipairs(rows) do
        local text, problem
        if AdminLevel(a.admin) < CONFIG.ADMIN_MIN_GMLEVEL then
            problem = "Not allowed: GM level " .. CONFIG.ADMIN_MIN_GMLEVEL .. " needed."
        elseif a.action == "newday_all" then
            text = Warband.AdminNewDayAll()
        elseif not CharacterExists(a.guid) then
            problem = "No such character."
        elseif a.action == "plunder" then
            text, problem = Warband.AdminPlunder(a.guid, a.amount)
        elseif a.action == "finish" then
            text = Warband.AdminFinish(a.guid)
        elseif a.action == "cancel_mission" then
            text, problem = Warband.AdminCancelMission(a.guid, a.target)
        elseif a.action == "resetday" then
            text = Warband.AdminResetDay(a.guid)
        elseif a.action == "newday" then
            text = Warband.AdminNewDay(a.guid)
        elseif a.action == "healall" then
            text = Warband.AdminHealAll(a.guid)
        elseif a.action == "give" then
            local c, why = Warband.AddCompanion(a.guid, a.amount, "gm")
            text, problem = c and (c.name .. " joins the crew.") or nil, why
        else
            problem = "Unknown action."
        end
        local ok = text ~= nil
        if ok and a.action ~= "newday_all" then
            pcall(Warband.WriteWebQuote, a.guid)
            Changed(a.guid)
            PrintInfo(string.format("[Warband] admin #%d (account %d): %s on %d: %s", a.id, a.admin, a.action,
                a.guid, text))
        end
        local result = (ok and text or problem or ""):sub(1, 255):gsub("\\", "\\\\"):gsub("'", "''")
        Sql("UPDATE %s SET status = '%s', result = '%s', processed_at = %d WHERE id = %d",
            CONFIG.T_ADMIN, ok and "done" or "rejected", result, os.time(), a.id)
    end
end

local function RequestTick()
    -- Admin actions first (rare: one indexed lookup when idle).
    if Sql("SELECT 1 FROM %s WHERE status = 'pending' LIMIT 1", CONFIG.T_ADMIN) then
        local aok, aerr = pcall(ProcessAdminActions)
        if not aok then
            PrintError("[Warband] admin actions failed: " .. tostring(aerr))
        end
    end
    -- Idle (nearly always): one lookup on idx_pending, nothing else.
    if not Sql("SELECT 1 FROM %s WHERE status = 'pending' LIMIT 1", CONFIG.T_REQUESTS) then
        return
    end
    local ok, err = pcall(MarkFinished)
    if ok then
        ok, err = pcall(FinishTrainings, nil)
    end
    if ok then
        ok, err = pcall(FinishBuilds, nil)
    end
    if ok then
        ok, err = pcall(ProcessRequests)
    end
    if not ok then
        PrintError("[Warband] request tick failed: " .. tostring(err))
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
    if s.tavernGift then
        say(string.format("%s[War Table]|r The Tavern sends a %s%s|r. Someone had to pay their tab.", CONFIG.COLOR,
            RARITY_COLORS[s.tavernGift.rarity], s.tavernGift.name))
    end
    say(string.format("%s[War Table]|r Plunder (account): %d. Rerolls left: %d. Sent today (account): %d/%d. "
        .. "New board in %s.", CONFIG.COLOR, s.plunder, s.rerollsLeft, s.sentToday, s.dailyMissions,
        FormatTime(s.resetIn)))
    say(string.format("%sCutthroats (%d/%d):|r", CONFIG.COLOR, #s.companions, s.maxCompanions))
    for _, c in ipairs(s.companions) do
        say(string.format("  #%d %s%s|r (%s) lvl %d, %d/%d XP%s", c.id, RARITY_COLORS[c.rarity], c.name,
            RARITY_NAMES[c.rarity], c.level, c.xp, c.xpNeeded, c.status == "idle" and "" or (c.status == "infirmary" and (" - Infirmary, heal: .wt heal " .. c.id .. " ("
                .. c.healCost .. " Plunder)") or " - on a mission")))
        local known = {}
        for _, sk in ipairs(c.skills or {}) do
            local def = skills[sk.id]
            table.insert(known, string.format("%s %d (#%d)", def and def.name or "?", sk.rank, sk.id))
        end
        say(string.format("      %s, skills %d/%d: %s", c.specialty, #(c.skills or {}), c.slots or 1,
            #known > 0 and table.concat(known, ", ") or "none"))
    end
    say(CONFIG.COLOR .. "Board:|r")
    for _, o in ipairs(s.board) do
        say(string.format("  [%d] %s (lvl %d, %s, %d slot%s): %d Plunder, %d gold%s", o.slot, o.name, o.level,
            FormatTime(o.duration), o.slots, o.slots == 1 and "" or "s", o.plunder, o.gold,
            o.taken and " - SENT" or ""))
        local th = {}
        for _, x in ipairs(o.threats or {}) do table.insert(th, x.threat .. " (" .. x.counter .. ")") end
        if #th > 0 or o.reqText then
            say(string.format("      %s%s%s", #th > 0 and ("threats: " .. table.concat(th, ", ")) or "",
                o.reqText and ((#th > 0 and "; " or "") .. "needs " .. o.reqText) or "",
                o.locked and " - LOCKED" or ""))
        end
    end
    if #s.missions > 0 then
        say(string.format("%sOut (%d/%d):|r", CONFIG.COLOR, #s.missions, s.maxRunning))
        for _, m in ipairs(s.missions) do
            say(string.format("  mission %d: %s (%d%%) %s", m.id, m.name, m.chance,
                m.ready and "READY - .wt collect " .. m.id or "back in " .. FormatTime(m.endsIn)))
        end
    end
end

local function ShowHideout(player)
    local guid = player:GetGUIDLow()
    local say = function(text) player:SendBroadcastMessage(text) end
    local h = Warband.GetHideout(guid)
    if not h then
        say(CONFIG.COLOR .. "[War Table]|r The Hideout isn't open yet.")
        return
    end
    say(string.format("%s[Hideout]|r Plunder: %d. Builders busy: %d/%d.%s", CONFIG.COLOR, Warband.GetPlunder(guid),
        h.busy, h.builders, h.divisor > 1 and (" TEST TIME 1/" .. h.divisor) or ""))
    for _, b in ipairs(h.buildings) do
        if not b.enabled then
            say(string.format("  #%d %s - coming later", b.id, b.name))
        else
            say(string.format("  #%d %s (%s) level %d/%d%s", b.id, b.name, b.code, b.level, b.maxLevel,
                b.levelText and b.levelText ~= "" and (": " .. b.levelText) or ""))
            if b.upgradingTo then
                say(string.format("      building level %d, done in %s (cancel: %d back)", b.upgradingTo,
                    FormatTime(b.endsIn), b.refund))
            elseif b.next then
                say(string.format("      next: level %d, %d Plunder, %s%s", b.next.level, b.next.cost,
                    FormatTime(b.next.seconds), b.next.problem and (" - " .. b.next.problem) or ""))
            end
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
        local chance, why, info = Warband.Preview(guid, args[3], table.concat(args, ",", 4))
        if chance then
            local th = {}
            for _, x in ipairs(info.threats) do
                table.insert(th, string.format("%s %+d%%", x.threat, x.bonus))
            end
            say(string.format("Chance: %d%%, time %s%s", chance, FormatTime(info.duration),
                #th > 0 and (", threats: " .. table.concat(th, ", ")) or ""))
        else
            say(why)
        end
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
    elseif sub == "train" then
        local tr, why = Warband.StartTraining(guid, args[3], "game")
        say(tr and string.format("%s trains for %s (%d Plunder).", tr.name, RARITY_NAMES[tr.to], tr.plunder) or why)
        if tr then Changed(guid) end
    elseif sub == "skills" then
        local list = {}
        for _, sk in ipairs(skillList) do
            table.insert(list, string.format("#%d %s (%s%s)", sk.id, sk.name, sk.specialty or "anyone",
                sk.kind == "counter" and (", beats " .. sk.threat) or ""))
        end
        say("Skills: " .. table.concat(list, "; "))
    elseif sub == "learn" or sub == "rank" or sub == "swap" then
        -- .wt learn <id> <skill> | rank <id> <skill> | swap <id> <old skill> <new skill>
        local skillArg, oldArg = args[4], nil
        if sub == "swap" then
            skillArg, oldArg = args[5], args[4]
        end
        local tr, why = Warband.StartSkillTraining(guid, args[3], sub, skillArg, oldArg, "game")
        if tr then
            say(string.format("%s trains %s%s%s (%d Plunder).", tr.name, tr.skill,
                tr.kind == "rank" and (" to rank " .. tr.toRank) or "", tr.old and (" instead of " .. tr.old) or "",
                tr.plunder))
            Changed(guid)
        else
            say(why)
        end
    elseif sub == "hideout" then
        ShowHideout(player)
    elseif sub == "build" then
        local b, why = Warband.Build(guid, args[3], "game")
        say(b and string.format("Building %s level %d (%d Plunder). Done in %s.", b.name, b.level, b.plunder,
            FormatTime(b.endsAt - os.time())) or (why .. (args[3] and "" or " Usage: .wt build <id|name>")))
        if b then Changed(guid) end
    elseif sub == "cancelbuild" then
        local refund, name = Warband.CancelBuild(guid, args[3])
        say(refund and string.format("%s: building stopped, %d Plunder back.", name, refund) or name)
        if refund then Changed(guid) end
    elseif sub == "healall" then
        local paid, n = Warband.HealAll(guid)
        say(paid and string.format("The doctor patched up %d for %d Plunder.", n, paid) or n)
        if paid then Changed(guid) end
    elseif sub == "offer" and isGM then
        local slot, t = Warband.ForceOffer(guid, args[3], args[4])
        if slot then
            say(string.format("Offer %d: %s (level %d, %s%s%s).", slot, t.name, t.level, t.type,
                t.danger == 2 and ", deadly" or (t.danger == 1 and ", dangerous" or ""), t.rare and ", rare" or ""))
            Changed(guid)
        else
            say(t .. " Usage: .wt offer <mission id> [slot]")
        end
    elseif sub == "resetday" and isGM then
        say(Warband.AdminResetDay(guid))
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
        say(Warband.AdminFinish(guid))
    else
        say(".wt [state] | chance <slot> <ids> | start <slot> <ids> | collect <mission> | reroll | heal <id> | healall"
            .. " | train <id> | skills | learn <id> <skill> | rank <id> <skill> | swap <id> <old> <new>"
            .. " | hideout | build <id|name> | cancelbuild <id|name>"
            .. (isGM and " | give <1-3> | plunder <n> | finish | item <1-3|xp> | resetday | offer <id> [slot]" or ""))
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

-- Training finished: a toast (or chat) for the owner if online, and a refresh.
notifyTraining = function(d, hurt)
    local player = OnlinePlayer(d.guid)
    if not player then
        return
    end
    local t = companionTemplates[(function()
        local r = Sql("SELECT template_id FROM %s WHERE id = %d", CONFIG.T_COMPANIONS, d.companion)
        return r and r:GetUInt32(0) or 0
    end)()]
    local name = t and t.name or "Your cutthroat"
    local sk = d.skill and skills[d.skill]
    local title
    if d.kind == "learn" and sk then
        title = name .. " learned " .. sk.name
    elseif d.kind == "rank" and sk then
        title = name .. ": " .. sk.name .. " rank " .. (d.toRank or 2)
    elseif d.kind == "swap" and sk then
        title = name .. " learned " .. sk.name .. (d.oldSkill and skills[d.oldSkill]
            and (" (forgot " .. skills[d.oldSkill].name .. ")") or "")
    else
        title = name .. " is now " .. RARITY_NAMES[d.to]
    end
    title = title .. (hurt and " (hurt)" or "")
    local toasted = okToast and Toast.Send(player, { kicker = "TRAINING COMPLETE", title = title,
        icon = t and t.icon or nil, rewards = {}, section = "warband", page = 4 })      -- tab 4 = Training
    if not toasted then
        player:SendBroadcastMessage(string.format("%s[War Table]|r %s%s", CONFIG.COLOR, title,
            hurt and ". The drill sergeant broke something; see the Infirmary." or "."))
    end
    Changed(d.guid)
end

-- A building finished: a toast (or chat) for every character of the
-- account that is online, and a refresh.
notifyBuild = function(d)
    local b = buildings[d.building]
    local title = (b and b.name or "A building") .. " level " .. d.level
    for _, player in ipairs(GetPlayersInWorld() or {}) do
        if player:GetAccountId() == d.acc then
            -- page = the window's tab (5 = Hideout), see addons/warband_ui.lua.
            local toasted = okToast and Toast.Send(player, { kicker = "CONSTRUCTION COMPLETE", title = title,
                icon = b and b.icon or nil, rewards = {}, section = "warband", page = 5 })
            if not toasted then
                player:SendBroadcastMessage(string.format("%s[Hideout]|r %s is finished.", CONFIG.COLOR, title))
            end
            Changed(player:GetGUIDLow())
        end
    end
end

-- Opens the window on the player's screen (the War Table cabinet,
-- warband_cabinet.lua): AIO "Show"; the client then asks for the state.
-- Players without the client addon get a chat line.
function Warband.ShowWindow(player, tab)
    if not player or not player:IsInWorld() then
        return
    end
    if not UiAllowed(player) then
        player:SendBroadcastMessage(CONFIG.COLOR .. "[War Table]|r Not open yet.")
        return
    end
    if AIO then
        AIO.Handle(player, "WarbandUI", "Show", tonumber(tab) or 1)
    else
        player:SendBroadcastMessage(CONFIG.COLOR .. "[War Table]|r Type /wartable to open it.")
    end
end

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
        local chance, why, info = nil, "Pick at least one cutthroat.", nil
        if ids and #ids > 0 then
            chance, why, info = Warband.Preview(guid, slot, ids)
        end
        AIO.Handle(player, "WarbandUI", "Preview", tonumber(slot) or 0, ids or {}, chance, why, info)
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

    function handlers.Train(player, companionId)
        local guid = Gate(player)
        if not guid then
            return
        end
        local tr, why = Warband.StartTraining(guid, companionId, "game")
        if not tr then
            AIO.Handle(player, "WarbandUI", "Refused", why)
            return
        end
        PushUi(player)
    end

    -- Training v2: kind "learn" / "rank" / "swap".
    function handlers.TrainSkill(player, companionId, kind, skillId, oldSkillId)
        local guid = Gate(player)
        if not guid then
            return
        end
        local tr, why = Warband.StartSkillTraining(guid, companionId, tostring(kind), skillId, oldSkillId, "game")
        if not tr then
            AIO.Handle(player, "WarbandUI", "Refused", why)
            return
        end
        PushUi(player)
    end

    function handlers.HealAll(player)
        local guid = Gate(player)
        if not guid then
            return
        end
        local paid, n = Warband.HealAll(guid)
        if not paid then
            AIO.Handle(player, "WarbandUI", "Refused", n)
            return
        end
        PushUi(player)
    end

    -- The Hideout: build / cancel the next level of a building.
    function handlers.Build(player, buildingId)
        local guid = Gate(player)
        if not guid then
            return
        end
        local b, why = Warband.Build(guid, tonumber(buildingId), "game")
        if not b then
            AIO.Handle(player, "WarbandUI", "Refused", why)
            return
        end
        PushUi(player)
    end

    function handlers.CancelBuild(player, buildingId)
        local guid = Gate(player)
        if not guid then
            return
        end
        local refund, why = Warband.CancelBuild(guid, tonumber(buildingId))
        if not refund then
            AIO.Handle(player, "WarbandUI", "Refused", why)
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
do
    local ok, err = pcall(MigrateToAccounts)
    if not ok then
        PrintError("[Warband] moving Plunder to account wallets failed: " .. tostring(err))
    end
end
RegisterPlayerEvent(PLAYER_EVENT_ON_COMMAND, OnCommand)
CreateLuaEvent(Tick, CONFIG.TICK_SECONDS * 1000, 0)
CreateLuaEvent(RequestTick, CONFIG.REQUEST_SECONDS * 1000, 0)

Warband.Today = Today
Warband.RARITY_NAMES = RARITY_NAMES
Warband.RARITY_COLORS = RARITY_COLORS
Warband.Changed = Changed
Warband.AIO = AIO

PrintInfo(string.format("[Warband] Loaded: %d cutthroats, %d missions, %d hideout buildings, board day %s, items %s%s%s.",
    nCompanions, nMissions, #buildingList, Today(), itemsReady and "ready" or "MISSING",
    (CONFIG.TEST_TIME_DIVISOR or 1) > 1 and (", TEST TIME 1/" .. CONFIG.TEST_TIME_DIVISOR) or "",
    (CONFIG.HIDEOUT_TEST_DIVISOR or 1) > 1 and (", HIDEOUT TEST TIME 1/" .. CONFIG.HIDEOUT_TEST_DIVISOR) or ""))

return Warband

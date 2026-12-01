-- =========================================================
-- TOASTS (AIO addon, client side)
--
-- Receives reward pop-ups from the server and shows them with
-- ChaosUI.Toast (addons/_chaos_ui_lib.lua): the 3.3.5 "Dungeon
-- Completed" look, reward icons in rings, click opens the page.
--
-- Server: utilities/chaos_toast.lua
--   Toast.Send(player, { kicker, title, icon, rewards, section, page })
-- Everything from the server is checked here (types, lengths,
-- reward kinds) before it reaches the frame.
-- Needs addons/_chaos_ui_lib.lua (and _chaos_ui_main.lua for clicks).
-- =========================================================

local AIO = AIO or require("AIO")

if AIO.AddAddon() then
    return
end

local KINDS = { gold = true, marks = true, honor = true, item = true }

local function Text(v, maxLen)
    if type(v) ~= "string" then
        return nil
    end
    return v:sub(1, maxLen)
end

local function Count(v)
    v = tonumber(v)
    if not v or v < 0 then
        return nil
    end
    return math.floor(math.min(v, 1e9))
end

local handlers = AIO.AddHandlers("ChaosToast", {})

function handlers.Show(player, d)
    if type(d) ~= "table" then
        return
    end
    local icon = Text(d.icon, 200)
    if icon and not icon:find("^Interface\\") then
        icon = nil
    end
    local rewards = {}
    for _, w in ipairs(type(d.rewards) == "table" and d.rewards or {}) do
        if type(w) == "table" and KINDS[w.kind] then
            if w.kind == "item" then
                local entry = Count(w.entry)
                if entry and entry > 0 then
                    table.insert(rewards, { kind = "item", entry = entry, count = Count(w.count) or 1 })
                end
            else
                local amount = Count(w.amount)
                if amount and amount > 0 then
                    table.insert(rewards, { kind = w.kind, amount = amount })
                end
            end
        end
    end
    ChaosUI.Toast({
        kicker = Text(d.kicker, 40),
        title = Text(d.title, 40),
        icon = icon,
        rewards = rewards,
        section = Text(d.section, 30),
        page = Count(d.page),
    })
end

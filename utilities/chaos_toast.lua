-- =========================================================
-- CHAOS TOAST (server side)
--
-- Sends a reward pop-up (addons/chaos_toast_ui.lua, ChaosUI.Toast)
-- to a player whose AIO client is running. Callers fall back to a
-- chat line when Send returns false (no AIO client, AIO not
-- installed), so players without the addon lose nothing.
--
--   local okToast, Toast = pcall(require, "chaos_toast")
--   local shown = okToast and Toast.Send(player, {
--       kicker = "BOUNTY COLLECTED", title = "Pawfurry",
--       icon = "Interface\\Icons\\Ability_Hunter_MarkedForDeath",
--       rewards = { { kind = "gold", amount = 270 }, { kind = "marks", amount = 100 } },
--       section = "bounty", page = 1,
--   })
--
-- Who has the client: AIO.AddOnInit runs when a client asks AIO
-- for its addons (at login, at /reload, and after .reload ale,
-- when AIO makes every client reload). Forgotten at logout.
-- =========================================================

local okAio, AIO = pcall(require, "AIO")

local PLAYER_EVENT_ON_LOGOUT = 4

local Toast = {}
local ready = {}          -- character guid (low) -> true while their AIO client runs

if okAio and AIO and AIO.AddOnInit then
    AIO.AddOnInit(function(msg, player)
        if player then
            ready[player:GetGUIDLow()] = true
        end
        return msg
    end)
end

RegisterPlayerEvent(PLAYER_EVENT_ON_LOGOUT, function(event, player)
    ready[player:GetGUIDLow()] = nil
end)

-- Does this player see toasts?
function Toast.HasUI(player)
    return okAio and AIO ~= nil and player ~= nil and ready[player:GetGUIDLow()] == true
end

-- Show a toast; false when the player can't see it (use chat then).
function Toast.Send(player, data)
    if not Toast.HasUI(player) or not player:IsInWorld() then
        return false
    end
    AIO.Handle(player, "ChaosToast", "Show", data)
    return true
end

return Toast

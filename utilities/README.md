# utilities — shared helpers for our ALE scripts

Load from any script with `require` by **bare filename**:

```lua
local ChatUtils = require("chat_utils")
```

## `chat_utils.lua`

Private chat messages to one player. Pure Lua, built on ALE's `CreatePacket` / `Player:SendPacket`. Configuration
and setup of the herald characters: see `../welcome/README.md`, [Installation steps 3–4](../welcome/README.md#3-create-the-herald-characters).

| Function | Result in the client | Returns |
|---|---|---|
| `ChatUtils.HeraldWhisper(player, text)` | `[Pawfurry] whispers: text`, a real player whisper from the herald of the player's faction | `false` if no herald is configured or found for that faction |
| `ChatUtils.WhisperAsCharacter(player, guid, text)` | A real player whisper from **any** character, online or offline. `guid` is a full player GUID: `GetPlayerGUID(lowGuid)` | `false` on invalid input |
| `ChatUtils.WhisperFrom(player, name, text)` | `[name] whispers: text` from a made-up name (creature-style whisper, nothing clickable) | `false` on invalid input |
| `ChatUtils.GetHerald(player)` | — | `{ guid = ObjectGuid, name = "Pawfurry" }` or `nil` |
| `ChatUtils.BossWhisper(player, name, text)` | Big orange text in the middle of the screen (boss-emote frame), plus a chat line from `name`. One player only | `false` on invalid input |
| `ChatUtils.SendToAll(text)` | A yellow system line (colour codes allowed) to **everyone** in the world, with no `[SERVER]` tag | — |
| `ChatUtils.FillPlaceholders(text, values)` | — | `text` with every `{key}` replaced by `values[key]`; unknown keys are left as typed |
| `ChatUtils.GetZoneName(player)` | — | The player's zone name, e.g. `"Ashenvale"`, or `nil` |

The whisper functions send to that **one player only**, and do nothing (returning `false`) if the player is `nil`, not in the
world, or the text is empty.

Recommended pattern, with fallbacks:

```lua
if not ChatUtils.HeraldWhisper(player, text)
    and not ChatUtils.WhisperFrom(player, "The Chaos Herald", text) then
    player:SendBroadcastMessage(text)
end
```

Notes:

- The herald GUIDs are looked up once, when the file loads. After renaming or recreating a herald, `.reload ale`.
- Replies to a herald (`/r`) currently get "No player named … is currently playing".
- `SendToAll` is for rare events (it loops over every online player). Don't call it on frequent events.
- Text is sent as-is. Never pass raw player input into the text without validating it first.
- Used by: `welcome/` (herald whispers), `pvp/` (whispers, announcements, placeholders).

## `zone_bounds.lua`

Static data generated from the client's `WorldMapArea.dbc` (2026-12-01): the world bounds of every zone that has a
flat zone map (101 zones; multi-floor maps such as Dalaran have none).

```lua
local ZoneBounds = require("zone_bounds")
local u, v = ZoneBounds.ToMap(player:GetZoneId(), player:GetMapId(), player:GetX(), player:GetY())
-- u, v = 0..1 on that zone's world map, or nil (unknown zone, other map, outside the bounds)
```

Formula: `u = (left - y) / (left - right)`, `v = (top - x) / (top - bottom)`. Used by `bounty/` for the wanted pin.
To regenerate after a client data change, re-read `WorldMapArea.dbc` (fields: ID, map, area, name, left, right, top,
bottom, ...).

## chaos_toast.lua (server)

Sends a reward toast (`addons/chaos_toast_ui.lua`) to a player whose AIO client runs; returns false otherwise, so the
caller can fall back to a chat line. Knows who has the client from `AIO.AddOnInit` (login, `/reload`, and after
`.reload ale`, when AIO reloads every client).

```lua
local okToast, Toast = pcall(require, "chaos_toast")
local shown = okToast and Toast.Send(player, {
    kicker = "BOUNTY COLLECTED", title = "Pawfurry", icon = "Interface\\Icons\\Ability_Hunter_MarkedForDeath",
    rewards = { { kind = "gold", amount = 270 }, { kind = "marks", amount = 100 } },   -- also honor, item (entry, count)
    section = "bounty", page = 1,                                                     -- click opens this page
})
```

`chat_utils.lua`: `ChatUtils.SendToAll(text[, exceptGuid])` can skip one player (the one who got a toast).

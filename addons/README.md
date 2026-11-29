# addons — our AIO addons

Client UI that the server sends to players through **AIO** (`../aio/`, third-party, GPL-2.0). Players install the
`AIO_Client` addon once; everything in this folder then reaches them automatically, and is re-sent only when it changes.

Each file contains both sides. At the top, `if AIO.AddAddon() then return end` registers the file on the server
(main Lua state) and stops there. The rest of the file runs on the player's client with the WoW 3.3.5a interface API.

| File | What it is | Talks to |
|---|---|---|
| `bloodzone_ui.lua` | The Blood Zone frame (zone, live timer, your kills, top-killer icon with tooltip) and a **minimap button**: hover for a purple status tooltip, left-click to show/hide the frame, drag around the minimap edge, glows while you're in the zone. Frame position, button angle and the show/hide choice are saved per character (`ChaosBloodZoneSettings`). | `bloodzone/bloodzone.lua` sends `AIO.Handle(player, "BloodZoneUI", "Update", state)` |

Rules:
- **Unique filenames**, like every `.lua` under `lua_scripts/` (ALE refuses duplicates).
- **Treat everything from the client as untrusted** in any server handler (check types and ranges).
- **Prefer push over polling:** send state when it changes, and let the client count time itself.
- **Give the player as much accurate information as we can** (project rule, 2026-11-29): exact numbers, current
  bonuses, what the next milestone does. Compute values on the server, so the UI never guesses.

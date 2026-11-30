# addons — our AIO addons

Client UI that the server sends to players through **AIO** (`../aio/`, third-party, GPL-2.0). Players install the
`AIO_Client` addon once; everything in this folder then reaches them automatically, and is re-sent only when it changes.

Each file contains both sides. At the top, `if AIO.AddAddon() then return end` registers the file on the server
(main Lua state) and stops there. The rest of the file runs on the player's client with the WoW 3.3.5a interface API.

| File | What it is | Talks to |
|---|---|---|
| `_chaos_ui_lib.lua` | Shared client library `ChaosUI`: picture cards (`Card`), quest-reward slots (`RewardButton`), achievement-style icons and rows, progress bar, buttons, talent-painting backgrounds (`AddTalentArt`), the **Chaos bar** (`AddBarButton`), round minimap buttons with a pulsing glow, the verified icon list (`ICONS`), number/time formatting, `ShowZoneOnMap`. Named with `_` so it loads first. | — |
| `_chaos_ui_main.lua` | **Book of Grudges**: one window for all systems, a rebuild of the 3.3.5a Achievements window from Blizzard's own layout (Blizzard_AchievementUI.xml via the wowgaming 3.3.5 mirror): wood frame, metal borders and corners, header plaque (title + kills next to the shield), 197 px category list with gold sections that fold open into white sub-pages, 529 px content panel with the section's painting, bottom tabs **Bloodshed** / **Hall of Grudges**. `ChaosUI.AddSection{ key, title, icon, order, tab, art, pages, pageIcons, tooltip }`, `ChaosUI.ShowSection(key, page)`, `SetData`/`OnData` to share state; one minimap button; Chaos bar shortcuts. Closed at every login, Escape closes it. **Key J** opens/closes it (an override binding, `SetOverrideBindingClick`; J is unbound in 3.3.5). | — |
| `chaos_suggested_ui.lua` | **Call to Arms** page (like retail's Suggested Content): a big card and two small ones, each a thing worth doing now with buttons (Show on map, jump to a page). Cards: Blood Zone (zone map banner from `bloodzone_zones.map_art`, live timer, "Hold your place" when you are top 3), Hunt (biggest streak online you could end), your streak, rested XP; ordered by priority, red edge when urgent. Built from the other sections' state; no extra server traffic. | reads `ChaosUI.data.bloodzone`, `.killstreak` |
| `killstreak_ui.lua` | **Rampage** section, all picture cards: Rampage (streak + progress bar, next milestone, what your next victim is worth), Blessings of Carnage (combined total + one card per bonus, inactive ones greyed), Blood Money (calculation + victim-level table); and **Your Record** on the Hall of Grudges tab (best streak, kills, deaths, K/D). Sets the header kills. | `pvp/pvp_ui.lua` sends `AIO.Handle(player, "KillstreakUI", "Update", state)` |
| `bloodzone_ui.lua` | **The Killing Field** (Blood Zone) section, all picture cards: Battlefield (zone map banner, live timer, your place, your reward if it ended now), Body Count (podium: 1st big, 2nd/3rd, then the rest), Spoils of War (a loot table: one achievement-parchment row per place with its rewards as quest-reward slots, `ChaosUI.RewardButton`; your row has a gold edge). Plus the **world map** at every level: cosmic (planet glows), world (continent glows), continent (zone glows, or a notice if it's elsewhere), zone map (red wash + title, or a notice on other zones); labels show the timer, clicks zoom one level closer. Also the **portal** button, cast bar and refusal messages (`bloodzone/bloodzone_portal.lua` sends `BloodZonePortal` State / CastStart / CastStop / Refused). | `bloodzone/bloodzone.lua` sends `AIO.Handle(player, "BloodZoneUI", "Update", state)` |
| `pact_ui.lua` | **Blood Pact** and **Contracts**: the **Pact band** in the window's footer on every page (past 5 tiers, current, next 5, Marks bar; click a glowing tier to claim), the Blood Pact section (season card, all 30 tiers, Claim all) and the Contracts section (cards with progress bars, reroll). Shares `pact` / `contracts` state with Call to Arms. | `pact/pact.lua` (`PactUI`), `pact/pact_contracts.lua` (`ContractUI`) |
| `levelcap_ui.lua` | Shows the normal XP bar above level 80: the 3.3.5a client hard-codes its cap at 80 (`MAX_PLAYER_LEVEL` in FrameXML `ReputationFrame.lua`) and hides the bar from there. Raises it to our cap (90, keep in sync with `MaxPlayerLevel`) and redraws the bars. | — |

Rules:
- **Every new feature is a section of the Book of Grudges** (`ChaosUI.AddSection`), not a window of its own; it gets its
  Chaos bar shortcut automatically. Nothing opens by itself (user, 2026-11-30). If it has something worth doing, add
  a card to `chaos_suggested_ui.lua` from its shared state (`ChaosUI.SetData`).
- **Icons only from `SpellIcon.dbc`** (`ChaosUI.ICONS`); every section, page and card has one.
- **Pages are built from picture cards** (`ChaosUI.Card`, the Call to Arms look), not bar rows (user, 2026-11-30).
- Load order matters (ALE sorts by path): `_chaos_ui_lib`, then `_chaos_ui_main`, then the sections.
- **Unique filenames**, like every `.lua` under `lua_scripts/` (ALE refuses duplicates).
- **Treat everything from the client as untrusted** in any server handler (check types and ranges).
- **Prefer push over polling:** send state when it changes, and let the client count time itself.
- **Give the player as much accurate information as we can** (project rule, 2026-11-29): exact numbers, current
  bonuses, what the next milestone does. Compute values on the server, so the UI never guesses.
- **Backgrounds and banners:** talent-tree paintings (names from `TalentTab.dbc`) and zone maps (`WorldMapArea.dbc`
  names). Check every texture, icon and model against the client's own data first (lessons in the knowledge base).

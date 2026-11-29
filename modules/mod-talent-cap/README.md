# mod-talent-cap

A tiny AzerothCore module that caps a character's talent points, for realms whose level cap is above 80.

The core gives `level - 9` talent points: 71 at 80, 81 at 90, 91 at 100. With this module, characters above 80 still
get **71** points (configurable), so levels 81+ don't unlock deeper second trees.

## Why C++ and not Lua

The core recalculates free talent points in `Player::CalculateTalentsPoints()`, which is reached from
`InitTalentForLevel()` (character creation, login, level-up, **dual-spec activation**, quest talent rewards) and from
`resetTalents()`. A Lua (ALE) workaround can catch login, level-up and reset, but there's no ALE event for the
dual-spec switch, so the cap would leak until the next login. This module uses the core hook
`PlayerScript::OnPlayerCalculateTalentsPoints`, which every one of those paths goes through.

## Install

1. Put the folder in `azerothcore/modules/mod-talent-cap`.
2. Re-run CMake and rebuild (`make -j<jobs> && make install`).
3. Copy `conf/mod_talent_cap.conf.dist` to `etc/modules/mod_talent_cap.conf` (`make install` does this when
   `AC_ENABLE_CONF_COPY_ON_INSTALL=1`) and adjust it.
4. Restart the worldserver. The log shows `mod-talent-cap: talent points capped at 71.`

## Config

| Option | Default | Meaning |
|---|---|---|
| `TalentCap.Enable` | `1` | `0` = core default (`level - 9`) |
| `TalentCap.MaxPoints` | `71` | Maximum talent points (spent + free), before `Rate.Talent` is applied |

## Notes

- Pet talents aren't affected.
- A character that already spent more points than the cap gets its talents reset the next time its points are
  recalculated (e.g. at login). That's the core's own behaviour; GM accounts with the skip permission get 0 free points
  instead.
- `Rate.Talent` multiplies after the cap: with `Rate.Talent = 2`, the effective cap is `MaxPoints × 2`.

## License

GPL-2.0-or-later, like AzerothCore.

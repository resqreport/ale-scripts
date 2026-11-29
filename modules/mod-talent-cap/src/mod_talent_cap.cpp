/*
 * This file is part of the AzerothCore Project. See AUTHORS file for Copyright information
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License as published by the
 * Free Software Foundation; either version 2 of the License, or (at your
 * option) any later version.
 *
 * This program is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License for
 * more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with this program. If not, see <http://www.gnu.org/licenses/>.
 */

#include "Config.h"
#include "Log.h"
#include "Player.h"
#include "ScriptMgr.h"

namespace
{
    bool TalentCapEnabled = true;
    uint32 TalentCapMaxPoints = 71;
}

class TalentCapWorldScript : public WorldScript
{
public:
    TalentCapWorldScript() : WorldScript("TalentCapWorldScript", { WORLDHOOK_ON_AFTER_CONFIG_LOAD }) { }

    void OnAfterConfigLoad(bool /*reload*/) override
    {
        TalentCapEnabled = sConfigMgr->GetOption<bool>("TalentCap.Enable", true);
        TalentCapMaxPoints = sConfigMgr->GetOption<uint32>("TalentCap.MaxPoints", 71);

        if (TalentCapEnabled)
            LOG_INFO("module", "mod-talent-cap: talent points capped at {}.", TalentCapMaxPoints);
    }
};

// Every path that sets a player's free talent points (create, load, level-up,
// talent reset, dual-spec activation, quest talent rewards) goes through
// Player::CalculateTalentsPoints(), which calls this hook before Rate.Talent is applied.
class TalentCapPlayerScript : public PlayerScript
{
public:
    TalentCapPlayerScript() : PlayerScript("TalentCapPlayerScript", { PLAYERHOOK_ON_CALCULATE_TALENTS_POINTS }) { }

    void OnPlayerCalculateTalentsPoints(Player const* /*player*/, uint32& talentPointsForLevel) override
    {
        if (TalentCapEnabled && talentPointsForLevel > TalentCapMaxPoints)
            talentPointsForLevel = TalentCapMaxPoints;
    }
};

void AddSC_mod_talent_cap()
{
    new TalentCapWorldScript();
    new TalentCapPlayerScript();
}

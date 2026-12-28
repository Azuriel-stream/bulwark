local ADDON_NAME, NS = ...
local Utils = NS.Utils

-- The open in-game checks (kb/testing.md, same ids). Delete an entry once it's confirmed. Questions are English only:
-- field tests are a development aid (off by default, /bwk tests on).
local FT = NS.FieldTests

-- =========================================================================
-- Audit: mana break (kb/addons/Bulwark.md "Audit: mana break")
-- =========================================================================

-- mana-key recorded [in-game 2026-12-05]: CTRL-SHIFT-M, in Bulwark's own Keybindings section.

-- mana-healer-prompt passed [in-game 2026-11-29 + user 2026-12-05]: the real %, the fade and "is drinking" work.

-- mana-announce passed [in-game 2026-12-05]: rev 1 (one line, race voice) and the reworked lines by drinking state
-- (user confirmed both kinds).

FT:Define{
    id = "mana-self-tile", kind = "ask", title = "Mana break: your drink tile",
    question = function(d)
        return string.format("Your drink tile is up (your mana: %d%%). Click it: did one \"I need a drink\" line "
            .. "go to party? Does the tile stay until you're back at 90%%?", d.pct or 0)
    end,
}

-- The key (2026-12-28): a break for whoever is low, or "the healer is drinking". Reported by ManaBreak.lua's Announce.
FT:Define{
    id = "mana-group", kind = "ask", title = "Mana break: a break for the group",
    question = function(d)
        return string.format("Bulwark just called a mana break:\n\"%s\"\n1. Did exactly this one line go to party chat?\n"
            .. "2. Is it right that %s wasn't drinking at that moment?", tostring(d.text), d.healer or "the healer")
    end,
}

FT:Define{
    id = "mana-drinking", kind = "ask", title = "Mana break: the healer is drinking",
    question = function(d)
        return string.format("Bulwark just said that %s is drinking:\n\"%s\"\n1. Did exactly this one line go to party "
            .. "chat?\n2. Is that your healer, and were they drinking?", d.healer or "the healer", tostring(d.text))
    end,
}

-- mana-role-instance recorded [in-game 2026-11-29, Atal'Hakkar]: roles plain, party mana secret (one member's read
-- errored). Superseded by mana-secret-probe (below), which also records the game's own answer and the error text.

-- =========================================================================
-- Marking / Briefing (kb/addons/Bulwark-Briefing.md, Bulwark.md)
-- =========================================================================

-- Briefing.ReadMeter: a summon's hit credited to the creature, not its owner (session 54 fix).
FT:Define{ id = "bwk-summon-credit", kind = "auto", title = "Briefing: summon credited" }

-- CC first (session 82): a CC mark planned although a tank mark was still free, on a mob you didn't set to CC yourself.
FT:Define{
    id = "bwk-cc-first", kind = "ask", title = "Marking: CC mark first",
    when = function(d)
        local MK = NS.Marking
        local plan = MK.isEnabled and Utils.GetGroupType() ~= "none" and MK.Planner.plan
        if not plan or #plan.entries < 3 then return false end
        local used, cc, tank = {}, nil, {}
        for _, e in ipairs(plan.entries) do
            used[e.icon] = true
            local text = MK.Utils.IconText(e.icon) .. " " .. MK.Planner.Describe(e.rec)
            if e.reason == "cc" then
                local known = MK.Planner.Knowledge(e.rec, MK:GetZoneMobs(MK.Plates.zone))
                if not (known and known.type == "CC") then cc = cc or text end
            else
                tank[#tank + 1] = text
            end
        end
        local free = false
        for _, icon in ipairs(MK.Team:GetLadder()) do
            if not used[icon] and not plan.reserved[icon] then free = true end
        end
        if not cc or not free then return false end
        d.cc, d.tank = cc, table.concat(tank, ", ")
        return true
    end,
    question = function(d)
        return string.format("Bulwark planned a crowd control mark although tank marks were free:\nCC: %s\nTank: %s\n"
            .. "1. Could that player control this mob?\n2. Was it a sensible pick, with healers left for the tank marks?",
            tostring(d.cc), tostring(d.tank))
    end,
}

-- Any boss: errors during the fight, threat and chat lockdown readings. Rev 2 stays open until a fight gives the boss1
-- threat reading (rev 1 finished on the first boss, without one); 10 fights without boss1 = it doesn't exist, recorded too.
local NO_BOSS1_FIGHTS = 10
FT:Define{
    id = "boss-fight", rev = 2, kind = "auto", title = "Boss fight: errors, threat, chat",
    inCombat = true,
    events = {
        ENCOUNTER_START = function(d, st, id, name, difficulty, size)
            st.inFight, st.since = true, FT.Now()
            wipe(d)
            d.encounter = { id = id, name = name, difficulty = difficulty, size = size }
        end,
        ENCOUNTER_END = function(d, st, _, _, _, _, success)
            if not st.inFight then return end
            st.inFight = false
            d.success = success
            d.newErrors = FT.ErrorsSince(st.since)
            if #d.newErrors > 0 then return "fail" end
            if d.threat then return "auto" end
            local p = FT:Progress("boss-fight")
            p.withoutBoss1 = (p.withoutBoss1 or 0) + 1
            d.withoutBoss1 = p.withoutBoss1
            return p.withoutBoss1 >= NO_BOSS1_FIGHTS and "auto" or nil
        end,
    },
    when = function(d, st) return st.inFight and not (d.threat and d.chatLockdown) end,
    probe = function(d)
        if not d.chatLockdown then
            d.chatLockdown = { pcall(C_ChatInfo.InChatMessagingLockdown) }
            d.restrictions = Utils.ActiveRestrictions()
        end
        if not d.threat and UnitExists("boss1") then
            d.threat = { pcall(UnitDetailedThreatSituation, "player", "boss1") }
            d.threatStatus = { pcall(UnitThreatSituation, "player", "boss1") }
        end
    end,
}

-- =========================================================================
-- Audit
-- =========================================================================

-- Scanner: someone else's weaker Battle Shout on you.
FT:Define{
    id = "audit-other-shout", kind = "ask", title = "Audit: someone else's weaker Battle Shout",
    question = function(d)
        return string.format("A weaker Battle Shout from someone else is on you (%s vs your %s).\n1. Is the red "
            .. "Battle Shout tile showing, and does its tooltip say someone else's weaker one is up?\n2. Click it: "
            .. "does it cast yours, and the tile goes away?", tostring(d.theirs), tostring(d.mine))
    end,
}

-- Consumables (session 76; kb/addons/Bulwark.md "Field tests for the consumables"). The open world, dungeon, drink tile,
-- drink click, drink + food and drink + Stamina scroll checks passed [in-game 2026-12-23..26]; a raid is left.

-- Plans the tiles as if `overrides` were your settings and nothing gated consumables (solo, resting), without touching
-- the screen; your settings are put back. Returns the planned tiles by tileKey, or nil when auras can't be read now.
local function SimulatePlan(overrides)
    if not NS:IsAreaRunning("audit") or not NS.AuditBar:IsBuilt() then return nil end
    local helpful = {}
    if not Utils.ForEachAura("player", "HELPFUL", function(a) helpful[#helpful + 1] = a end) then return nil end
    local c, saved = NS.db.audit, {}
    local set = { checkConsumables = true, consumablesInGroup = true, consumablesSolo = true, hideResting = false }
    for k, v in pairs(overrides) do set[k] = v end
    for k, v in pairs(set) do saved[k] = c[k]; c[k] = v end
    local ok, plan = pcall(NS.AuditScanner.BuildPlan, NS.AuditScanner, helpful)
    for k in pairs(set) do c[k] = saved[k] end
    if not ok then error(plan, 0) end
    local byKey = {}
    for _, item in ipairs(plan.tiles) do byKey[item.tileKey] = item end
    return byKey
end

-- "Where", one test per place: every choice, for Food and for the Weapon buff, plans the tile exactly where it should.
local WHERE_EXPECT = {   -- [instance type] = { [choice] = tile planned? }
    raid = { all = true, instances = true, raids = true, never = false },
}
local function WhereTest(def, place)
    def.kind = "auto"
    def.when = function()
        local ok, _, kind = pcall(GetInstanceInfo)   -- not IsInInstance: that's what the feature itself reads
        return ok and kind == place
    end
    def.probe = function(d)
        d.instance = { pcall(GetInstanceInfo) }
        d.isInInstance = { pcall(IsInInstance) }
        d.wrong = {}
        for where, expected in pairs(WHERE_EXPECT[place]) do
            for setting, tileKey in pairs({ foodWhere = "CONS:WELL_FED", weaponWhere = "CONS:WEAPON_BUFF" }) do
                local other = setting == "foodWhere" and "weaponWhere" or "foodWhere"
                local otherKey = setting == "foodWhere" and "CONS:WEAPON_BUFF" or "CONS:WELL_FED"
                local tiles = SimulatePlan({ [setting] = where, [other] = "all" })
                if not tiles then return end
                if (tiles[tileKey] ~= nil) ~= expected or not tiles[otherKey] then
                    d.wrong[#d.wrong + 1] = setting .. "=" .. where
                end
            end
        end
        return #d.wrong == 0 and "pass" or "fail"
    end
    return def
end
FT:Define(WhereTest({ id = "bwk-where-raid", title = "Audit: food / weapon buff where, raid" }, "raid"))

-- mana-secret-probe recorded [in-game 2026-12-05, Dire Maul]: all 4 party members' mana secret (power, max, percent),
-- C_Secrets.ShouldUnitPowerBeSecret = true for each; the healer's group role read HEALER. Retired.

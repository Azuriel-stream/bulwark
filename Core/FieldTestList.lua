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

-- mana-role-instance recorded [in-game 2026-11-29, Atal'Hakkar]: roles plain, party mana secret (one member's read
-- errored). Superseded by mana-secret-probe (below), which also records the game's own answer and the error text.

-- =========================================================================
-- Marking / Briefing (kb/addons/Bulwark-Briefing.md, Bulwark.md)
-- =========================================================================

-- Briefing.ReadMeter: a summon's hit credited to the creature, not its owner (session 54 fix).
FT:Define{ id = "bwk-summon-credit", kind = "auto", title = "Briefing: summon credited" }

-- Any boss: errors during the fight, threat and chat lockdown readings.
FT:Define{
    id = "boss-fight", kind = "auto", title = "Boss fight: errors, threat, chat",
    inCombat = true,
    events = {
        ENCOUNTER_START = function(d, st, id, name, difficulty, size)
            st.inFight, st.since = true, FT.Now()
            d.encounter = { id = id, name = name, difficulty = difficulty, size = size }
        end,
        ENCOUNTER_END = function(d, st, _, _, _, _, success)
            if not st.inFight then return end
            st.inFight = false
            d.success = success
            d.newErrors = FT.ErrorsSince(st.since)
            return #d.newErrors > 0 and "fail" or "auto"
        end,
    },
    when = function(d, st) return st.inFight and not d.threat and UnitExists("boss1") end,
    probe = function(d)
        d.threat = { pcall(UnitDetailedThreatSituation, "player", "boss1") }
        d.threatStatus = { pcall(UnitThreatSituation, "player", "boss1") }
        d.chatLockdown = { pcall(C_ChatInfo.InChatMessagingLockdown) }
        d.restrictions = Utils.ActiveRestrictions()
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
-- drink click and drink + food checks passed [in-game 2026-12-23..25]; a raid and the Stamina scroll are left.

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

local function DrinkSet() return Utils.ToSet(NS.AuditScanner.DrinkSpells()) end   -- every class's

-- Stacking, from every aura scan: a drink's buff and `others` both up for 2 s = pass (they stack); one of them arriving as
-- the other, not about to run out, disappears = fail (it's replaced; d.lost says which). `counts` = the others that prove
-- stacking (Stamina ones); the rest are only noted.
local function StackTest(def, others, counts)
    def.kind = "auto"
    def.onSaw = function(d, st, helpful)
        local drinks, now = DrinkSet(), GetTime()
        local cur = { at = now }
        for _, a in ipairs(helpful) do
            local slot = drinks[a.spellId] and "drink" or others[a.spellId] and "other"
            if slot then cur[slot] = { id = a.spellId, name = a.name, expires = a.expirationTime or 0 } end
        end
        local prev = st.prev
        st.prev = cur
        if cur.drink and cur.other then
            d.both = { drink = cur.drink.id, other = cur.other.id, otherName = cur.other.name }
            if not counts[cur.other.id] then st.bothSince = nil return end
            st.bothSince = st.bothSince or now
            return now - st.bothSince >= 2 and "pass" or nil
        end
        st.bothSince = nil
        if not prev or now - prev.at > 10 then return end    -- a fight or a loading screen in between proves nothing
        local function Replaced(new, old)
            return cur[new] and not prev[new] and prev[old] and not cur[old]
                and (prev[old].expires == 0 or prev[old].expires > now + 5)
        end
        for new, old in pairs({ drink = "other", other = "drink" }) do
            if Replaced(new, old) then
                d.lost = { lost = prev[old].id, lostName = prev[old].name, replacedBy = cur[new].id }
                return "fail"
            end
        end
    end
    return def
end

local STAMINA_SCROLLS = Utils.ToSet({ 12178, 8101, 8100, 8099 })
FT:Define(StackTest({ id = "bwk-drinks-scroll", title = "Audit: does a drink stack with a Scroll of Stamina?" },
    STAMINA_SCROLLS, STAMINA_SCROLLS))

-- mana-secret-probe recorded [in-game 2026-12-05, Dire Maul]: all 4 party members' mana secret (power, max, percent),
-- C_Secrets.ShouldUnitPowerBeSecret = true for each; the healer's group role read HEALER. Retired.

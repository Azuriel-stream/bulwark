local ADDON_NAME, NS = ...
local Utils = NS.Utils

-- The open in-game checks (kb/testing.md, same ids). Delete an entry once it's confirmed. Questions are English only:
-- field tests are a development aid (off by default, /bwk tests on).
local FT = NS.FieldTests

local function InDungeon()
    local ok, inInstance, kind = pcall(IsInInstance)
    return ok and inInstance == true and kind == "party"
end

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

-- Briefing.ReadMeter in a group: are the other members' meter rows readable? Done once one has rows, or after 10
-- group pulls where nobody else had any.
FT:Define{
    id = "brief-group-meter", kind = "auto", title = "Briefing: party members' meter rows",
    onSaw = function(d, _, p)
        d.pulls = (d.pulls or 0) + 1
        d.last = p
        if (p.othersWithRows or 0) > 0 then return "pass" end
        if d.pulls >= 10 then return "fail" end
    end,
}

-- Learn.IsPlayerRow skipped an enemy row that isn't you (a mind-controlled group member).
FT:Define{ id = "mark-charmed-row", kind = "auto", title = "Marking: charmed player skipped" }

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

-- The old "Auras cannot be accessed" error (kb/gotchas.md#aura-boundary): 30 pulls without it = pass.
FT:Define{
    id = "audit-combat-boundary", kind = "auto", title = "Audit: aura reads at the combat boundary",
    events = {
        PLAYER_REGEN_DISABLED = function()
            local p = FT:Progress("audit-combat-boundary")
            p.since = p.since or FT.Now()
            p.pulls = (p.pulls or 0) + 1
        end,
        PLAYER_REGEN_ENABLED = function(d)
            local p = FT:Progress("audit-combat-boundary")
            if not p.since then return end
            local errs = FT.ErrorsSince(p.since, "cannot be accessed")
            d.pulls = p.pulls
            if #errs > 0 then d.errors = errs; return "fail" end
            if (p.pulls or 0) >= 30 then return "pass" end
        end,
    },
}

-- Scanner: someone else's weaker Battle Shout on you.
FT:Define{
    id = "audit-other-shout", kind = "ask", title = "Audit: someone else's weaker Battle Shout",
    question = function(d)
        return string.format("A weaker Battle Shout from someone else is on you (%s vs your %s).\n1. Is the red "
            .. "Battle Shout tile showing, and does its tooltip say someone else's weaker one is up?\n2. Click it: "
            .. "does it cast yours, and the tile goes away?", tostring(d.theirs), tostring(d.mine))
    end,
}

-- Consumables: buff drinks, and where food and the weapon buff are checked (session 76; kb/addons/Bulwark.md "Audit: buff
-- drinks" / "Audit: where food and the weapon buff are checked"). Only the page's look needs eyes; the rest records by itself.

-- The settings card.
FT:Define{
    id = "bwk-cons-page", kind = "ask", title = "Audit: Consumables card",
    when = function() return NS:IsAreaRunning("audit") end,
    question = "Open the page and look at the Consumables card (Food, Weapon buff, Elixir or flask, + Scrolls, + Drinks).\n"
        .. "1. Does nothing overlap, and is no text cut off?\n2. Untick Consumables in the card above: does the whole "
        .. "Consumables card grey out? Tick it again.",
    action = { label = "Open the page", fn = function() NS.Window:Open("audit", "checks") end },
}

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
    none  = { all = true, instances = false, raids = false, never = false },
    party = { all = true, instances = true,  raids = false, never = false },
    raid  = { all = true, instances = true,  raids = true,  never = false },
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
FT:Define(WhereTest({ id = "bwk-where-world", title = "Audit: food / weapon buff where, open world" }, "none"))
FT:Define(WhereTest({ id = "bwk-where-dungeon", title = "Audit: food / weapon buff where, dungeon" }, "party"))
FT:Define(WhereTest({ id = "bwk-where-raid", title = "Audit: food / weapon buff where, raid" }, "raid"))

local function DrinkSet() return Utils.ToSet(NS.AuditScanner.DrinkSpells()) end   -- every class's

-- A drink in the bags: planned with + Drinks on, not planned with it off.
FT:Define{
    id = "bwk-drinks-tile", kind = "auto", title = "Audit: drink tile when you carry one",
    when = function()
        for _, r in ipairs(NS.AuditData.DRINKS.ranks) do
            if not (r.skipFor and r.skipFor[NS.playerClass]) and (C_Item.GetItemCount(r.item) or 0) > 0 then return true end
        end
    end,
    probe = function(d)
        local on, off = SimulatePlan({ checkDrinks = true }), SimulatePlan({ checkDrinks = false })
        if not on or not off then return end
        local item = on["CONS:DRINK"]
        d.label, d.item = item and item.label, item and item.action.item
        d.shownWhenOff = off["CONS:DRINK"] ~= nil
        return item and not d.shownWhenOff and "pass" or "fail"
    end,
}

-- The drink tile clicked (Requests:OnClick): within 8 s a drink's buff is up and the tile is gone. A click with no buff
-- can be a cancelled drink, so only the third one fails; a buff with the tile still there fails at once.
FT:Define{
    id = "bwk-drinks-click", kind = "auto", title = "Audit: drink tile click",
    onSaw = function(d, st, entry)
        if InCombatLockdown() then return end    -- buffs can't be read in combat
        st.clickAt = GetTime()
        d.label, d.item = entry.label, entry.action.item
    end,
    when = function(_, st) return st.clickAt ~= nil end,
    probe = function(d, st)
        local drinks, buff = DrinkSet(), nil
        if not Utils.ForEachAura("player", "HELPFUL", function(a)
            local left = (a.expirationTime or 0) - GetTime()
            if drinks[a.spellId] and left > 60 then buff = a.spellId end   -- a fresh one, not the copy about to run out
        end) then return end
        local gone = true
        for _, tile in ipairs(NS.AuditBar:GetTiles()) do
            if tile.item and tile.item.key == "DRINK" and tile:IsShown() and tile:GetAlpha() > 0 then gone = false end
        end
        d.buff, d.tileGone = buff, gone
        if buff and gone then return "pass" end
        if GetTime() - st.clickAt < 8 then return end
        st.clickAt = nil
        if buff then return "fail" end
        d.misses = (d.misses or 0) + 1
        return d.misses >= 3 and "fail" or nil
    end,
}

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

-- Well Fed: the foods that raise Stamina count [data: SpellEffect, wowf 1.60.1.71619].
FT:Define(StackTest({ id = "bwk-drinks-food", title = "Audit: does a drink stack with Stamina food?" },
    Utils.ToSet(NS.AuditData.WELL_FED), Utils.ToSet({ 19705, 19706, 19708, 19709, 19710, 19711, 24870, 1225778, 1225779,
        1225780, 1225782, 1248406, 25661 })))
local STAMINA_SCROLLS = Utils.ToSet({ 12178, 8101, 8100, 8099 })
FT:Define(StackTest({ id = "bwk-drinks-scroll", title = "Audit: does a drink stack with a Scroll of Stamina?" },
    STAMINA_SCROLLS, STAMINA_SCROLLS))

-- =========================================================================
-- Open facts (kb/testing.md section 3): recorded, nothing to answer
-- =========================================================================

-- GetRaidTargetIndex on a marked hostile target, out of and in combat.
FT:Define{
    id = "fact-raidtarget-marked", kind = "auto", title = "Fact: raid mark on a hostile target",
    inCombat = true,
    when = function()
        if not UnitExists("target") then return false end
        local ok, hostile = pcall(UnitCanAttack, "player", "target")
        return ok and hostile == true
    end,
    probe = function(d)
        local key = InCombatLockdown() and "inCombat" or "outOfCombat"
        if d[key] then return d.inCombat ~= nil and d.outOfCombat ~= nil end
        local ok, v = pcall(GetRaidTargetIndex, "target")
        if not ok then d[key] = { error = tostring(v) }
        elseif Utils.IsSecret(v) then d[key] = { secret = true }
        elseif v ~= nil then d[key] = { value = v } end
        return d.inCombat ~= nil and d.outOfCombat ~= nil
    end,
}

FT:Define{
    id = "fact-instance-id", kind = "auto", title = "Fact: GetInstanceInfo inside a dungeon",
    when = InDungeon,
    probe = function(d) d.info = { pcall(GetInstanceInfo) }; return true end,
}

-- Main-hand temporary enchant: two timeLeft readings 30 s apart tell the unit (ms or s).
FT:Define{
    id = "fact-enchant-timeleft", kind = "auto", title = "Fact: weapon enchant timeLeft unit",
    probe = function(d)
        local ok, list = pcall(C_Item.GetWeaponEnchantInfo, Enum.WeaponSlot and Enum.WeaponSlot.MainHand or 0)
        if not ok or Utils.IsSecret(list) or type(list) ~= "table" then return end
        local info
        for _, e in ipairs(list) do
            if type(e) == "table" and e.hasEnchant == true and not Utils.IsSecret(e.timeLeft) then info = e; break end
        end
        if not info then return end
        if not d.first then
            d.first = { at = GetTime(), timeLeft = info.timeLeft, enchantID = info.enchantID }
        elseif GetTime() - d.first.at >= 30 then
            d.second = { at = GetTime(), timeLeft = info.timeLeft }
            return true
        end
    end,
    when = function() return true end,
}

-- Does C_Item.GetItemStats count a permanent enchant? Every worn enchanted item with and without its enchant field
-- (rev 2: rev 1 stopped at the first one, Mithril Spurs 464 on boots, which has no stats [in-game 2026-11-28]).
FT:Define{
    id = "gear-stats-enchant", kind = "auto", title = "Fact: GetItemStats and enchants", rev = 2,
    when = function() return true end,
    probe = function(d)
        d.items = {}
        for slot = 1, 18 do
            local link = GetInventoryItemLink("player", slot)
            local enchant = type(link) == "string" and not Utils.IsSecret(link) and link:match("item:%d+:(%d+)")
            if enchant and enchant ~= "0" then
                local bare = link:gsub("(item:%d+):%d+", "%1:")
                d.items[#d.items + 1] = { slot = slot, enchant = tonumber(enchant),
                    with = C_Item.GetItemStats(link), without = C_Item.GetItemStats(bare) }
            end
        end
        return #d.items > 0
    end,
}

-- mana-secret-probe recorded [in-game 2026-12-05, Dire Maul]: all 4 party members' mana secret (power, max, percent),
-- C_Secrets.ShouldUnitPowerBeSecret = true for each; the healer's group role read HEALER. Retired.

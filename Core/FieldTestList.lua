local ADDON_NAME, NS = ...
local Utils = NS.Utils

-- The open in-game checks (kb/testing.md, same ids). Delete an entry once it's confirmed. Questions are English only:
-- field tests are a development aid (off by default, /bwk tests on).
local FT = NS.FieldTests

local function InDungeon()
    local ok, inInstance, kind = pcall(IsInInstance)
    return ok and inInstance == true and kind == "party"
end

local function PartyUnits()
    local list = {}
    for i = 1, 4 do
        if UnitExists("party" .. i) then list[#list + 1] = "party" .. i end
    end
    return list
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

-- Is another player's mana secret inside a dungeon? (user 2026-12-05 doubted it: the healer prompt shows a %.) The same
-- data as /bwk audit mana probe: per member, what UnitPower / UnitPowerMax / UnitPowerPercent return to an addon and
-- C_Secrets.ShouldUnitPowerBeSecret. Recorded once, out of combat, in a dungeon group.
FT:Define{
    id = "mana-secret-probe", kind = "auto", title = "Mana break: can an addon read party mana in a dungeon?",
    when = function() return InDungeon() and #PartyUnits() > 0 end,
    probe = function(d)
        for k, v in pairs(NS.AuditManaBreak.Probe(true)) do d[k] = v end
        return true
    end,
}

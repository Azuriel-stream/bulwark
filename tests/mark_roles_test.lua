-- Marking by what a mob does (user 2026-12-26): healers first, melee that strikes everyone around it before other melee, how hard
-- it hits as a tie-break, and the free CC mark for a mob whose casts no kick stops.
local H = require("mark_helpers")
local STRAT, TEST = 329, 99329

return function(_, t)
    -- An instance made up for the edge cases, next to the real data.
    local function Data(MK)
        MK.MobAbilities[TEST] = {
            ["Medic"] = { cls = 1, rank = 1, "1;heal;2000;allyhp;0;0;KO" },
            ["Self Healer"] = { cls = 8, rank = 1, "2;heal;2000;list;0;0;K" },
            ["Low Healer"] = { cls = 8, rank = 1, "1;heal;2000;hp;0;0;KO;30" },
            ["Priest at Rest"] = { cls = 8, rank = 1, "1;heal;2000;ooc;0;0;KO" },
            ["Mender"] = { cls = 1, rank = 0, "7;heal;0;tmpl;0;0;CHKO" },
            ["Whirler"] = { cls = 1, rank = 1, "3;dmg;0;combat;0;0;AW;;1000" },
            ["Whirling Mage"] = { cls = 8, rank = 1, "3;dmg;0;combat;0;0;AW;;1000" },
            ["Webber"] = { cls = 1, rank = 1, "4;cc;2000;range;0;0;N" },
            ["Bolter"] = { cls = 8, rank = 1, "5;dmg;3000;range;0;0;N" },
            ["Kickable"] = { cls = 8, rank = 1, "5;dmg;3000;range;0;0;K" },
            ["Net Thrower"] = { cls = 1, rank = 1, "6;cc;500;range;0;0;N" },
            ["Immune Caster"] = { cls = 8, rank = 1, immune = "logs", "5;dmg;3000;range;0;0;" },
        }
        MK.MobMelee[TEST] = { ["Whirler"] = 100, ["Brute"] = 300, ["Kickable"] = 50, ["Tough Brute"] = 300, ["Runt"] = 100, ["Healing Runt"] = 10 }
        MK.MobHealth[TEST] = { ["Whirler"] = 3, ["Brute"] = 3, ["Kickable"] = 3, ["Tough Brute"] = 6, ["Runt"] = 0.3, ["Healing Runt"] = 1 }
        MK.MobAbilities[TEST]["Healing Runt"] = { cls = 8, rank = 0, "1;heal;2000;allyhp;0;0;KO" }
    end
    local sim = t.fresh(function(s) H.install(s) end)
    local MK = sim.env.Bulwark.Marking
    Data(MK)
    local A, Rules, Planner, MobDB = MK.Abilities, MK.Rules, MK.Planner, MK.MobDB

    -- 1. Roles.
    local function role(name, power) return A.Role(name, TEST, power or "CASTER") end
    t.eq(role("Medic", "MELEE"), "HEALER", "heals others: a healer, whatever its power")
    t.eq(role("Self Healer"), "CASTER", "heals itself only: not a healer")
    t.eq(role("Low Healer"), "CASTER", "a heal at low own health is for itself")
    t.eq(role("Priest at Rest"), "CASTER", "a heal out of combat doesn't count")
    t.eq(role("Mender", "MELEE"), "MELEE", "a heal any hit ends: just hit it")
    t.eq(role("Whirler", "MELEE"), "WHIRL", "strikes all around")
    t.eq(role("Whirling Mage"), "CASTER", "a caster stays one (earlier than WHIRL)")
    t.eq(role("Nobody", "MELEE"), "MELEE", "unknown: by power")
    t.eq(A.Role("Crimson Priest", TEST, "CASTER"), "CASTER", "the name in another dungeon says nothing")
    for _, name in ipairs({ "Crimson Priest", "Crimson Initiate", "Crimson Defender" }) do
        t.eq(A.Role(name, STRAT, "CASTER"), "HEALER", name .. " healed others in the log")
    end
    t.eq(A.Role("Crimson Battle Mage", STRAT, "CASTER"), "CASTER", "Battle Mage: caster")
    t.eq(A.Role("Plague Ghoul", STRAT, "MELEE"), "MELEE", "a frontal cleave isn't all around")
    local RO = Rules.ROLE_ORDER
    t.ok(RO.HEALER < RO.CASTER and RO.CASTER < RO.WHIRL and RO.WHIRL < RO.MELEE, "healer, caster, whirl, melee")
    t.ok(Rules.NoFirstCC("HEALER", "elite") and Rules.NoFirstCC("MELEE", "boss") and not Rules.NoFirstCC("HEALER", "normal")
        and not Rules.NoFirstCC("CASTER", "elite"), "CC first: not for elite healers and bosses")
    t.contains({ A.Describe(A.ParseSpell("3;dmg;0;combat;0;0;AW")) }, "strikes everyone around it", "said on the Briefing page")

    -- 2. Danger with melee: 20 s of swings at 40 %.
    t.eq(A.DangerOf("Whirler", TEST), 1800, "casts + melee")
    t.eq(A.DangerOf("Brute", TEST), 2400, "melee only, no casts in the data")
    t.eq(A.DangerOf("Nobody", TEST), 0, "unknown")
    t.eq(A.DangerOf(nil, TEST), 0, "no name")
    t.ok(select(2, A.DangerOf("Brute", TEST)) and not select(2, A.DangerOf("Medic", TEST)), "known only with its melee")
    local melee = MK.MobMelee[STRAT]
    t.ok(melee["Plague Ghoul"] > melee["Crimson Guardsman"] and melee["Crimson Guardsman"] > melee["Mindless Undead"], "as they hit the tank in the log")
    t.ok(A.DangerOf("Plague Ghoul", STRAT) > A.DangerOf("Crimson Guardsman", STRAT), "Plague Ghoul (cleaves) before the Guardsman")
    t.ok((MK.MobMelee[2974]["Blackmaw Champion"] or 0) > (MK.MobMelee[2974]["Blackmaw Devotee"] or 0), "Forever dungeon: from the combat log")

    -- 3. Casts no kick stops.
    local function unk(name, caster) return A.Unkickable(name, TEST, caster) end
    t.ok(unk("Webber", false), "kick-proof crowd control")
    t.ok(unk("Bolter", true) and not unk("Bolter", false), "kick-proof damage only counts on a caster")
    t.ok(unk("Immune Caster", true), "the mob is immune to kicks")
    t.ok(not unk("Kickable", true) and not unk("Net Thrower", false) and not unk("Nobody", true), "kickable, too quick, unknown: no")
    t.ok(A.Unkickable("Crypt Beast", STRAT, false), "Crypt Beast: Encasing Webs")

    -- 4. Kill order.
    local function rec(i, name, o) o = o or {}; o.name = name; return H.rec("nameplate" .. i, o) end
    local function ctx(o)
        o = o or {}
        o.ladder = o.ladder or { 8, 7, 6, 5 }
        o.danger = function(r) return A.DangerOf(r.name, TEST) end
        o.health = function(r) return A.HealthOf(r.name, TEST) end
        o.role = function(r) return A.Role(r.name, TEST, Rules.RoleFromPower(r.power)) end
        o.unkickable = function(r, ro) return A.Unkickable(r.name, TEST, ro == "CASTER" or ro == "HEALER") end
        return o
    end
    local function order(recs, zone)
        local names = {}
        for _, token in ipairs(Planner.Build(recs, zone, ctx()).killOrder) do
            for _, r in ipairs(recs) do if r.token == token then names[#names + 1] = r.name end end
        end
        return table.concat(names, " > ")
    end
    local medic, whirler, kick, brute = rec(1, "Medic"), rec(2, "Whirler"), rec(3, "Kickable", { power = "MANA" }), rec(4, "Brute", { level = 10 })
    -- threat = danger / health: Brute 2400 / 3, Whirler 1800 / 3, Kickable 400 / 3; Medic (no melee known) their average + the bonus.
    t.eq(order({ kick, whirler, brute }), "Brute > Whirler > Kickable", "who hurts most dies first, melee or caster")
    t.eq(order({ kick, whirler, brute, medic }), "Brute > Medic > Whirler > Kickable", "a healer gets a bonus, not the skull by right")
    t.eq(order({ whirler, rec(6, "Tough Brute"), brute }), "Brute > Whirler > Tough Brute", "the same damage with twice the health: later")
    t.eq(order({ rec(6, "Runt"), kick, whirler }), "Whirler > Kickable > Runt", "one that dies in seconds comes last")
    t.eq(order({ rec(6, "Healing Runt"), kick, whirler }), "Whirler > Healing Runt > Kickable", "unless it heals")
    t.eq(order({ rec(6, "Runt"), rec(7, "Runt", { level = 9 }) }), "Runt > Runt", "only small ones: no one is left out")
    t.eq(order({ kick, rec(6, "Stranger"), rec(7, "Stranger B", { power = "MANA" }), brute }), "Brute > Stranger B > Stranger > Kickable",
        "mobs without data: like the average, a caster before a melee mob")
    -- Small = under 35 % of an ordinary elite (Dire Maul, 2026-12-28): a Gordok Mastiff has 45 % and hits like one.
    MK.MobHealth[TEST]["Pup"], MK.MobMelee[TEST]["Pup"] = 1.35, 250
    MK.MobHealth[TEST]["Whelp"], MK.MobMelee[TEST]["Whelp"] = 1, 250
    t.eq(order({ brute, rec(6, "Pup"), whirler }), "Pup > Brute > Whirler", "45 % of an elite's health: rated like the others")
    t.eq(order({ brute, rec(6, "Whelp"), whirler }), "Brute > Whirler > Whelp", "33 %: still last")
    local function dm(r) return A.DangerOf(r.name, 429) end
    local plan = Planner.Build({ rec(1, "Gordok Mage-Lord", { power = "MANA" }), rec(2, "Gordok Brute"), rec(3, "Gordok Mastiff", { tier = "normal" }) }, nil,
        { ladder = { 8, 7, 6 }, danger = dm, health = function(r) return A.HealthOf(r.name, 429) end, role = function(r) return A.Role(r.name, 429, Rules.RoleFromPower(r.power)) end })
    t.eq(plan.killOrder[1], "nameplate3", "the real Mastiff has the skull")
    MK.MobHealth[TEST]["Rat"], MK.MobMelee[TEST]["Rat"] = 0.01, 5
    t.eq(order({ rec(6, "Stranger"), rec(7, "Rat"), brute, kick }), "Brute > Stranger > Kickable > Rat", "a rat doesn't spoil the average")
    t.eq(order({ rec(6, "Stranger"), rec(7, "Stranger B", { power = "MANA" }), medic }), "Medic > Stranger B > Stranger", "no data at all: healer, caster, melee")
    local boss = rec(5, "Big Boss", { tier = "boss" })
    t.eq(order({ boss, medic, kick }), "Medic > Kickable > Big Boss", "a boss after all his adds (user, 2026-12-28)")
    t.eq(order({ boss, rec(6, "Runt") }), "Runt > Big Boss", "also after the ones that die in seconds")
    local small = rec(6, "Medic", { tier = "normal" })
    t.eq(order({ boss, small, kick }), "Medic > Kickable > Big Boss", "also a non-elite one")
    t.eq(order({ boss, medic }, { names = { Medic = { choice = "LAST" } } }), "Big Boss > Medic", "a healer you put later stays later")
    t.eq(order({ kick, boss, medic }, { names = { Kickable = { choice = "FIRST" } } }), "Kickable > Medic > Big Boss", "Kill first comes before a boss and its healer")
    t.eq(order({ boss, small, kick }, { names = { ["Big Boss"] = { choice = "FIRST" } } }):match("^[^>]+"), "Big Boss ", "a boss on Kill first dies before its healer")
    t.eq(order({ boss, small, kick }, { names = { ["Big Boss"] = { choice = "LAST" } } }):match("[^>]+$"), " Big Boss", "and last on Kill last")
    t.eq(order({ boss, medic, brute, kick }, { names = { ["Big Boss"] = { choice = "LAST" } } }), "Brute > Medic > Kickable > Big Boss", "its healer isn't pulled forward then")
    t.eq(order({ rec(8, "Medic", { tier = "boss" }), rec(9, "Medic") }), "Medic > Medic", "a boss that heals is still a boss...")
    t.eq(Planner.Build({ rec(8, "Medic", { tier = "boss" }), rec(9, "Medic") }, nil, ctx()).killOrder[1], "nameplate9", "...its healer add dies first")
    local two = { names = { Medic = { choice = "FIRST" }, Kickable = { choice = "FIRST" } } }
    t.eq(order({ kick, medic }, two), "Medic > Kickable", "both first: Bulwark decides")
    two.names.Medic.choice = nil
    t.eq(order({ kick, medic }, two), "Kickable > Medic", "your own choice wins")

    -- 5. The free CC mark.
    local slots = { { mark = 5, class = "MAGE", alive = true } }
    local function sheep(recs, zone)
        local plan = Planner.Build(recs, zone, ctx({ ladder = { 8 }, ccSlots = slots }))
        for _, e in ipairs(plan.entries) do if e.reason == "cc" then return e.rec.name end end
    end
    local function hum(i, name, o) o = o or {}; o.ctype = "Humanoid"; return rec(i, name, o) end
    local first = hum(1, "Medic", { power = "MANA" })
    local bolter, kick2 = hum(2, "Bolter", { power = "MANA", level = 10 }), hum(3, "Kickable", { power = "MANA", level = 20 })
    t.eq(sheep({ first, bolter, kick2 }), "Bolter", "the caster no kick stops, not the kill-last one")
    t.eq(sheep({ first, hum(2, "Webber"), kick2 }), "Webber", "also a melee mob with a kick-proof web")
    t.eq(sheep({ first, hum(2, "Whirler"), kick2 }), "Whirler", "otherwise the most dangerous (user, 2026-12-27)")
    t.eq(sheep({ first, bolter, kick2 }, { names = { Kickable = { choice = "CC" } } }), "Kickable", "one you set to CC comes first")
    t.eq(sheep({ first, hum(2, "Medic", { power = "MANA", level = 20 }), hum(3, "Kickable", { power = "MANA" }) }), "Kickable", "a second healer isn't worth more than the most dangerous")
    t.eq(sheep({ first, hum(2, "Medic", { power = "MANA" }), rec(3, "Kickable", { power = "MANA" }) }), "Medic", "but it's controlled when the tank marks don't reach it")
    t.eq(sheep({ first, hum(2, "Bolter", { power = "MANA", tier = "rare" }) }), nil, "rares are never CC'd")
    t.eq(#sim.errors, 0, "no Lua errors")

    -- 6. In a dungeon: the real plan.
    sim = t.fresh(function(s)
        H.install(s)
        s.zone = "Stratholme"
        s.env.IsInInstance = function() return true, "party" end
        s.env.GetInstanceInfo = function() return "Stratholme", "party", 1, "Normal", 5, 0, false, STRAT, 5, nil, false end
    end)
    MK = sim.env.Bulwark.Marking
    for i, m in ipairs({ { "Crimson Guardsman", "RAGE" }, { "Crimson Battle Mage", "MANA" }, { "Crimson Priest", "MANA" } }) do
        sim.units["nameplate" .. i] = { name = m[1], friendly = false, level = 57, tier = "elite", power = m[2] }
        sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i)
    end
    sim:Advance(1)
    MK.Planner:Rebuild()
    t.eq(table.concat(MK.Planner.plan.killOrder, " "), "nameplate2 nameplate3 nameplate1", "Battle Mage, Priest, Guardsman")
    MK.Plates.records.nameplate1.seq = 0
    MK.Planner:Rebuild()
    t.eq(MK.Planner.plan.killOrder[1], "nameplate2", "not by the order the plates appeared")
    sim:Slash("/bwk mark plan")
    t.contains(sim.output, "Crimson Priest %(kill, auto, .*heals others, danger ~%d+, health x3%.0", "/bwk mark plan says why")
    t.eq(#sim.errors, 0, "no Lua errors in the dungeon")
end

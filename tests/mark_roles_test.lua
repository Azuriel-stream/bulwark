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
        MK.MobMelee[TEST] = { ["Whirler"] = 100, ["Brute"] = 300, ["Kickable"] = 50 }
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
    t.ok(Rules.RoleTierPrio("HEALER", "elite") == 1 and Rules.RoleTierPrio("CASTER", "elite") == 2
        and Rules.RoleTierPrio("WHIRL", "elite") == 3 and Rules.RoleTierPrio("MELEE", "elite") == 4, "healer, caster, whirl, melee")
    t.contains({ A.Describe(A.ParseSpell("3;dmg;0;combat;0;0;AW")) }, "strikes everyone around it", "said on the Briefing page")

    -- 2. Danger with melee: 10 s of swings at 40 %.
    t.eq(A.DangerOf("Whirler", TEST), 1400, "casts + melee")
    t.eq(A.DangerOf("Brute", TEST), 1200, "melee only, no casts in the data")
    t.eq(A.DangerOf("Nobody", TEST), 0, "unknown")
    t.eq(A.DangerOf(nil, TEST), 0, "no name")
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
    t.eq(order({ brute, whirler, kick, medic }), "Medic > Kickable > Whirler > Brute", "healer, caster, whirl, melee")
    local boss = rec(5, "Big Boss", { tier = "boss" })
    t.eq(order({ boss, medic, kick }), "Medic > Big Boss > Kickable", "a healer add before the boss, other casters after")
    local small = rec(6, "Medic", { tier = "normal" })
    t.eq(order({ boss, small, kick }), "Medic > Big Boss > Kickable", "also a non-elite one (priority 2)")
    t.eq(order({ small, rec(7, "Medic") }), "Medic > Medic", "without a boss nothing changes...")
    t.eq(Planner.Build({ small, rec(7, "Medic") }, nil, ctx()).killOrder[1], "nameplate7", "...the elite healer comes first")
    t.eq(order({ boss, medic }, { names = { Medic = { type = "TANK", prio = 3 } }, sigs = {} }), "Big Boss > Medic", "a healer you put later stays later")
    t.eq(order({ boss, small }, { names = { ["Big Boss"] = { type = "TANK", prio = 1 }, Medic = { type = "TANK", prio = 4 } }, sigs = {} }), "Big Boss > Medic", "also a non-elite one")
    t.eq(order({ kick, boss }, { names = { Kickable = { type = "TANK", prio = 1 } }, sigs = {} }), "Big Boss > Kickable", "same priority: the boss before a caster, although that one is more dangerous")
    boss.pick, medic.pick = 1, 2
    t.eq(order({ boss, medic }), "Big Boss > Medic", "your Shift-hover order wins")
    boss.pick, medic.pick = nil, nil
    t.eq(order({ rec(8, "Medic", { tier = "boss" }), rec(9, "Medic") }), "Medic > Medic", "a boss that heals is still a boss...")
    t.eq(Planner.Build({ rec(8, "Medic", { tier = "boss" }), rec(9, "Medic") }, nil, ctx()).killOrder[1], "nameplate9", "...its healer add dies first")
    local two = { names = { Medic = { type = "TANK", prio = 2 }, Kickable = { type = "TANK", prio = 2 } }, sigs = {} }
    t.eq(order({ kick, medic }, two), "Medic > Kickable", "same priority: the healer, although the other is more dangerous")
    two.names.Medic.prio = 5
    t.eq(order({ kick, medic }, two), "Kickable > Medic", "your own priority wins")
    kick.pick, medic.pick = 1, 2
    two.names.Medic.prio = 2
    t.eq(order({ kick, medic }, two), "Kickable > Medic", "your Shift-hover order wins")
    kick.pick, medic.pick = nil, nil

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
    t.eq(sheep({ first, bolter, kick2 }, { names = { Kickable = { type = "CC", prio = 2 } }, sigs = {} }), "Kickable", "one you taught as CC comes first")
    t.eq(sheep({ first, hum(2, "Medic", { power = "MANA", level = 20 }), hum(3, "Kickable", { power = "MANA" }) }), "Medic", "a second healer before a kickable caster")
    t.eq(sheep({ first, hum(2, "Bolter", { power = "MANA", tier = "rare" }) }), nil, "rares are never CC'd")
    t.eq(#sim.errors, 0, "no Lua errors")

    -- 6. Entries saved before: raised once, only at the old default.
    local function Entry(p, o) o = o or {}; o.type, o.prio = o.type or "TANK", p; return o end
    local saved = {
        ["Stratholme"] = { instanceID = STRAT, sigs = {}, names = {
            ["Crimson Priest"] = Entry(2), ["Crimson Defender"] = Entry(4),   -- 4: from the damage meter
            ["Crimson Initiate"] = Entry(5),                                  -- tuned
            ["Crimson Battle Mage"] = Entry(2), ["Crimson Guardsman"] = Entry(4) } },
        ["Uldaman"] = { instanceID = 70, sigs = {}, names = { ["Earthen Guardian"] = Entry(4), ["Stone Keeper"] = Entry(4, { type = "IGNORE" }) } },
        ["Ragefire Chasm"] = { instanceID = 389, names = {}, sigs = { ["elite|MANA|126239"] = Entry(2, { levels = { 14, 14 } }), ["elite|RAGE|126239"] = Entry(4) } },
        -- One body, two casters: a healer (Twilight Acolyte) and one that isn't.
        ["Blackfathom Deeps"] = { instanceID = 48, names = {}, sigs = { ["elite|MANA|878772"] = Entry(2, { levels = { 24, 25 } }) } },
        ["Stormwind"] = { sigs = {}, names = { ["Crimson Priest"] = Entry(2) } },
    }
    sim = t.fresh(function(s) H.install(s); s.env.BulwarkDB = { marking = { mobs = saved } } end)
    MK = sim.env.Bulwark.Marking
    sim:Advance(10)
    local names = MK.db.mobs["Stratholme"].names
    t.ok(names["Crimson Priest"].prio == 1 and names["Crimson Defender"].prio == 1, "healers raised")
    t.eq(names["Crimson Initiate"].prio, 5, "tuned: left alone")
    t.ok(names["Crimson Battle Mage"].prio == 2 and names["Crimson Guardsman"].prio == 4, "others left alone")
    t.ok(MK.db.mobs["Uldaman"].names["Earthen Guardian"].prio == 3 and MK.db.mobs["Uldaman"].names["Stone Keeper"].prio == 4, "whirlwind raised, ignored one not")
    t.ok(MK.db.mobs["Ragefire Chasm"].sigs["elite|MANA|126239"].prio == 1 and MK.db.mobs["Ragefire Chasm"].sigs["elite|RAGE|126239"].prio == 4, "body entry of the Shaman raised")
    t.eq(MK.db.mobs["Blackfathom Deeps"].sigs["elite|MANA|878772"].prio, 2, "a body healers share with others stays")
    t.eq(MK.db.mobs["Stormwind"].names["Crimson Priest"].prio, 2, "outside dungeons untouched")
    t.contains(sim.output, "4 mob%(s%)", "number printed")
    t.contains(sim.output, "Stratholme:|r Crimson Defender %(4%), Crimson Priest %(2%)", "listed with the old priority")
    t.eq(MK.db.rolePrioRaised["Stratholme"]["Crimson Priest"], 2, "old priority saved")
    names["Crimson Priest"].prio = 2
    local db = sim.env.BulwarkDB
    sim = t.fresh(function(s) H.install(s); s.env.BulwarkDB = db end)
    sim:Advance(10)
    t.eq(sim.env.Bulwark.Marking.db.mobs["Stratholme"].names["Crimson Priest"].prio, 2, "not raised again")

    -- 7. In a dungeon: new entries and the real plan.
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
    t.eq(MK.db.mobs["Stratholme"].names["Crimson Priest"].prio, 1, "recorded as a healer")
    MK.Planner:Rebuild()
    t.eq(table.concat(MK.Planner.plan.killOrder, " "), "nameplate3 nameplate2 nameplate1", "Priest, Battle Mage, Guardsman")
    sim:Slash("/bwk mark plan")
    t.contains(sim.output, "Crimson Priest .*heals others, danger ~%d+", "/bwk mark plan says why")
    -- A name learned later takes the body's settings, but a healer isn't held back by the body's untouched caster default.
    local zone = MK.db.mobs["Stratholme"]
    zone.sigs["elite|MANA|1"], zone.sigs["elite|MANA|2"] = Entry(2), Entry(6)
    MK.MobDB:AdoptName("Crimson Initiate", { "elite|MANA|1" }, 1, 57)
    t.eq(zone.names["Crimson Initiate"].prio, 1, "healer over the body's default")
    MK.MobDB:AdoptName("Crimson Defender", { "elite|MANA|2" }, 1, 57)
    t.eq(zone.names["Crimson Defender"].prio, 6, "the body's tuned priority carries over")
    t.eq(#sim.errors, 0, "no Lua errors in the dungeon")
end

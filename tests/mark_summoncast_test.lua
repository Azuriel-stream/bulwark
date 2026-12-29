-- Summons (user 2026-12-29: Blackhand Summoner brings two full elites): a cast that brings an elite is a must, weaker summons stay
-- best effort; what a stoppable summon brings counts in the kill order.
local H = require("mark_helpers")
local SPIRE, DM, SCHOLO, TEST = 229, 429, 289, 99999

return function(_, t)
    local sim = t.fresh(function(s) H.install(s) end)
    local MK = sim.env.Bulwark.Marking
    local B, A, Planner, Rules = MK.Briefing, MK.Abilities, MK.Planner, MK.Rules
    local S = MK.Summons

    -- 1. The data: what each spell brings
    t.ok(S[15792].elite and S[15792].mob == "Summoned Blackhand Veteran" and S[15792].melee == 240 and S[15792].health == 3, "Veteran: a full elite")
    t.ok(S[15794].elite and S[15794].mob == "Summoned Blackhand Dreadweaver", "Dreadweaver")
    t.ok(S[22876].elite and S[22876].n == 2, "two Netherwalkers")
    t.ok(S[17618] and not S[17618].elite, "Risen Lackey: weak")
    t.ok(S[11899] and not S[11899].elite and not S[11899].n, "Healing Ward: one, its value is health")

    -- 2. Briefing: every mob of the data with such a cast
    local function prio(map, mob, id)
        for _, s in ipairs(A.Spells(MK.MobAbilities[map][mob])) do if s.id == id then return (B.Priority(s)), s end end
    end
    t.eq(prio(SPIRE, "Blackhand Summoner", 15792), "must", "summons a Veteran")
    t.eq(prio(SPIRE, "Blackhand Summoner", 15794), "must", "summons a Dreadweaver")
    t.eq(prio(SPIRE, "Blackhand Summoner", 12466), "should", "its Fireball as before")
    t.eq(prio(DM, "Wandering Eye of Kilrogg", 22876), "must", "summons Netherwalkers")
    t.eq(prio(SCHOLO, "Scholomance Dark Summoner", 17618), "should", "weak summon: best effort")
    t.eq(prio(SPIRE, "Smolderthorn Witch Doctor", 15869), "should", "healing ward: best effort")
    local _, veteran = prio(SPIRE, "Blackhand Summoner", 15792)
    t.contains({ A.Describe(veteran) }, "summons an elite", "the tooltip says why")

    -- By a stun when no kick works, nothing when neither does; instants and summons before the pull never
    S[1] = { mob = "Test Elite", elite = true, melee = 100, health = 3 }
    S[2] = { mob = "Test Pup", melee = 100, health = 0.5 }
    local function default(s, nostun) local p = A.ParseSpell(s); p.nostun = nostun; return (B.Priority(p)) end
    t.eq(default("1;summon;3000;combat;0;0;N"), "must", "kick-proof: a stun")
    t.eq(default("1;summon;3000;combat;0;0;N", true), "ignore", "kick-proof and stun-proof: nobody can")
    t.eq(default("1;summon;0;combat;0;0;"), "ignore", "instant")
    t.eq(default("1;summon;3000;ooc;0;0;"), "ignore", "before the pull")
    t.eq(default("3;summon;3000;combat;0;0;"), "should", "unknown strength: best effort")
    local s = A.ParseSpell("1;summon;3000;combat;0;0;")
    t.eq((B.Priority(s, nil, { prio = "info" })), "info", "your own choice wins")

    -- Someone gets it: the tank's kick
    sim.spells[15792], sim.spells[15794], sim.spells[12466] = "Summon Blackhand Veteran", "Summon Blackhand Dreadweaver", "Fireball"
    local mobs = { { name = "Blackhand Summoner", count = 1, spells = B.MobSpells(MK.MobAbilities[SPIRE]["Blackhand Summoner"]) } }
    B.Assign(mobs, { { short = "Tankard", tank = true, class = "WARRIOR", level = 60,
                       kit = B.KitFor("WARRIOR", 60, { known = function() return true end, shield = true }) } })
    local text = table.concat(B.BuildLines(mobs), " / ")
    t.contains({ text }, "Interrupt: Blackhand Summoner: Summon Blackhand", "assigned: " .. text)

    -- 3. Danger: half of what it brings (you can kick it), with the summoned mob's own casts when the data has them
    MK.MobAbilities[TEST] = { ["Caller"] = { "1;summon;3000;combat;0;0;" }, ["Test Elite"] = { "9;dmg;0;combat;0;0;;;200", "1;summon;3000;combat;0;0;" } }
    MK.MobMelee[TEST] = { ["Caller"] = 50 }
    t.eq(A.DangerOf("Caller", TEST), 400 + (800 + 200) / 2, "melee + half of the elite, not what that one summons in turn")
    local function danger(s) return A.Danger({ s }, TEST) end
    t.eq(danger("2;summon;3000;combat;0;0;N"), 800, "no kick stops it: in full")
    t.eq(danger("2;summon;3000;combat;8;12;"), 800, "every 10 s: twice, half")
    t.eq(danger("1;summon;0;combat;0;0;"), 0, "instant: out anyway")
    t.eq(danger("1;summon;3000;ooc;0;0;"), 0, "before the pull: already there")
    t.eq(danger("3;summon;3000;combat;0;0;"), 0, "unknown strength")
    S[1].n = 2
    t.eq(danger("1;summon;3000;combat;0;0;"), 800 + 200, "two of them")
    S[1], S[2], MK.MobAbilities[TEST], MK.MobMelee[TEST] = nil, nil, nil, nil

    -- 4. Kill order: the Summoner before the elites it stands with
    local summoner = A.DangerOf("Blackhand Summoner", SPIRE)
    for _, name in ipairs({ "Blackhand Veteran", "Blackhand Dreadweaver" }) do
        t.ok(summoner > A.DangerOf(name, SPIRE), "more dangerous than " .. name)
    end
    local recs = { H.rec("nameplate1", { name = "Blackhand Veteran" }), H.rec("nameplate2", { name = "Blackhand Summoner", power = "MANA" }),
                   H.rec("nameplate3", { name = "Blackhand Elite" }) }
    local plan = Planner.Build(recs, nil, { ladder = { 8, 7, 6 }, danger = function(r) return A.DangerOf(r.name, SPIRE) end,
        health = function(r) return A.HealthOf(r.name, SPIRE) end,
        role = function(r) return A.Role(r.name, SPIRE, Rules.RoleFromPower(r.power)) end })
    t.eq(plan.pack[1].rec.name, "Blackhand Summoner", "dies first")
end

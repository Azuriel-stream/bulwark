-- Briefing: mobs immune to interrupts (entry.immune, from logged runs or the 1.12 DB; kb references.md 5g).
-- Baron Rivendare (Stratholme, 329): his Shadow Bolts are ordinary kickable spells, but nobody ever interrupts him
-- (user 2026-12-22: Briefing said to interrupt them).
local H = require("mark_helpers")
local STRAT = 329

return function(_, t)
    local sim = t.fresh(function(s) H.install(s) end)
    local MK = sim.env.Bulwark.Marking
    local B, A = MK.Briefing, MK.Abilities
    sim.spells[17393], sim.spells[17434], sim.spells[17435] = "Shadow Bolt", "Shadow Bolt", "Shadow Bolt"
    sim.spells[11986] = "Healing Wave"
    sim.spells[72] = "Shield Bash"
    local function knows(set) return function(ids) for _, id in ipairs(ids) do if set[id] then return true end end end end
    local function Tank()
        return { short = "Tankard", tank = true, kit = B.KitFor("WARRIOR", 60, { known = knows({ [72] = true }), shield = true }) }
    end
    local function Lines(name, entry, members)
        local mobs = { { name = name, count = 1, boss = true, spells = B.MobSpells(entry) } }
        B.Assign(mobs, members)
        return B.BuildLines(mobs)
    end
    local function Get(list, id) for _, s in ipairs(list) do if s.id == id then return s end end end

    -- 1. Generated data: Baron is immune, and his Shadow Bolt is out of the briefing.
    local baron = MK.MobAbilities[STRAT]["Baron Rivendare"]
    t.eq(baron.immune, "logs", "data: Baron immune, from the logs")
    local bolt = Get(A.Spells(baron), 17393)
    t.ok(bolt and bolt.nokick and bolt.immune == "logs" and not A.Kickable(bolt), "his Shadow Bolt can't be kicked")
    t.ok(A.Describe(bolt):find("can't be kicked or stunned|r$") ~= nil, "description says it, without a reason: " .. A.Describe(bolt))
    t.eq(#Lines("Baron Rivendare", baron, { Tank() }), 0, "nothing to brief for Baron")

    -- 2. The Shadow Bolts only learned in play (17434, 17435) are covered too: immunity is the mob's.
    B.RecordSeen(STRAT, "Stratholme", "Baron Rivendare", 17434, "hit")
    sim.env.C_Spell.GetSpellInfo = function(id) return { spellID = id, name = "Shadow Bolt", castTime = 2000 } end
    local entry = B.FindEntry("Baron Rivendare", STRAT)
    local learned = Get(A.Spells(entry), 17434)
    t.ok(learned and learned.cast == 2000 and learned.nokick, "learned Shadow Bolt: a 2 s cast, no kick")
    t.eq(#Lines("Baron Rivendare", entry, { Tank() }), 0, "still nothing to brief")

    -- 3. A real interrupt in play disproves it, for every cast of the mob.
    B.RecordSeen(STRAT, "Stratholme", "Baron Rivendare", 17434, "kick")
    entry = B.FindEntry("Baron Rivendare", STRAT)
    t.ok(A.Kickable(Get(A.Spells(entry), 17393)), "interrupted once in play: kickable again")
    t.eq(Lines("Baron Rivendare", entry, { Tank() })[1], "[Bulwark] Interrupt: Baron Rivendare: Shadow Bolt -> Tankard (Shield Bash)",
        "and briefed again")
    local mixed = { immune = "db", "11986;heal;3000;allyhp;24;24;", "9532;dmg;3000;combat;5;20;K" }
    t.ok(A.Kickable(A.Spells(mixed)[1]), "flag K on any cast disproves it too")

    -- 4. An immune mob's heal: never a kicker, a heads-up; a stunner takes it.
    local healer = { immune = "db", "11986;heal;3000;allyhp;24;24;" }
    t.ok(A.Describe(A.Spells(healer)[1]):find("can't be kicked|r$") ~= nil, "same wording for the database's immunity")
    t.eq(Lines("Priest", healer, { Tank() })[1], "[Bulwark] Can't interrupt: Healing Wave (Priest)", "heads-up line")
    local pally = { short = "Aldric", kit = B.KitFor("PALADIN", 60) }
    t.eq(Lines("Priest", healer, { Tank(), pally })[1], "[Bulwark] Interrupt: Priest: Healing Wave -> Aldric (Hammer of Justice)",
        "the stunner takes it")

    -- 5. Immune to stuns too (logs: every stun on Anastari says "immune"): a heads-up, also with a paladin around.
    sim.spells[18327] = "Silence"
    local anastari = MK.MobAbilities[STRAT]["Baroness Anastari"]
    t.eq(anastari.stun, "no", "data: Anastari immune to stuns")
    t.ok(A.Describe(Get(A.Spells(anastari), 18327)):find("can't be kicked or stunned", 1, true) ~= nil, "description says both")
    local lines = Lines("Baroness Anastari", anastari, { Tank(), pally })   -- pally has no class here: nobody to remove it
    t.eq(lines[1], "[Bulwark] Can't interrupt: Silence (Baroness Anastari)", "nobody assigned to her Silence")
    t.eq(#lines, 1, "nothing else for her")
    -- Kickable but not stunnable: the kicker, never the stunner.
    local nostun = { stun = "no", "11986;heal;3000;allyhp;24;24;" }
    t.eq(Lines("Priest", nostun, { pally })[1], "[Bulwark] Best effort: Healing Wave", "a stunner isn't assigned")
    t.eq(Lines("Priest", nostun, { pally, Tank() })[1], "[Bulwark] Interrupt: Priest: Healing Wave -> Tankard (Shield Bash)", "the kicker is")
    t.eq(MK.MobAbilities[STRAT]["Thuzadin Shadowcaster"].stun, "yes", "data: Shadowcaster stunnable")
    -- Shown on the Briefing page's mob rows (also through FindEntry's merge: Baron has learned casts here).
    local rowOf = {}
    for _, r in ipairs(B.AbilityRows(STRAT)) do if not r.spell then rowOf[r.mob] = r end end
    t.ok(rowOf["Baron Rivendare"].stun:find("immune to stuns", 1, true) ~= nil, "Baron's row: immune to stuns")
    t.ok(rowOf["Thuzadin Shadowcaster"].stun:find("stunnable", 1, true) ~= nil, "Shadowcaster's row: stunnable")
    t.eq(A.StunText({}), nil, "not known: nothing shown")

    -- 6. Bosses that do get interrupted stay kickable; instants aren't touched.
    t.eq(MK.MobAbilities[STRAT]["Thuzadin Shadowcaster"].immune, nil, "Thuzadin Shadowcaster: interrupted in logs")
    t.eq(A.Spells({ immune = "db", "15708;dmg;0;combat;10;25;" })[1].immune, nil, "an instant stays an instant")
end

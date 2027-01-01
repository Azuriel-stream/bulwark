-- The damage of a mob's casts (game data) decides ties: Briefing's best effort line and Marking's kill order
-- (user 2026-12-26). Stratholme: a Crimson Battle Mage hurt the group ten times as much as a Thuzadin Shadowcaster.
local H = require("mark_helpers")
local STRAT = 329

return function(_, t)
    local sim = t.fresh(function(s) H.install(s) end)
    local MK = sim.env.Bulwark.Marking
    local B, A, Planner = MK.Briefing, MK.Abilities, MK.Planner
    local P = A.ParseSpell

    -- 1. Parsing, with and without an argument; old strings have none.
    t.eq(P("1;dmg;1500;wcl;0;0;AK;;2011").damage, 2011, "damage without an argument")
    local hp = P("1;dmg;1500;hp;0;0;AK;30;2011")
    t.ok(hp.damage == 2011 and hp.arg == 30, "damage next to an argument")
    t.eq(P("1;dmg;1500;hp;0;0;AK;30").damage, 0, "unknown = 0")
    t.ok(P("1;cc;0;tmpl;0;0;M").mindControl and not P("1;cc;0;tmpl;0;0;F").mindControl, "mind control flag")

    -- 2. Danger: each fighting cast as often as in 20 s, once to twice; kickable ones half.
    t.eq(A.Danger({ "1;dmg;0;combat;0;0;;;100", "1;dmg;0;hp;0;0;;30;100", "2;dmg;0;list;0;0;;;50", "3;dmg;0;death;0;0;;;900", "4;cc;0;list;0;0;" }), 150,
        "once per spell, not on death")
    local function one(s) return A.Danger({ s }) end
    t.eq(one("1;dmg;0;combat;8;12;;;100"), 200, "every 10 s: twice")
    t.eq(one("1;dmg;0;combat;12;20;;;100"), 125, "every 16 s: 1.25 times")
    t.eq(one("1;dmg;0;combat;2;3;;;100"), 200, "spammed: twice at most")
    t.eq(one("1;dmg;0;combat;50;70;;;100"), 100, "rare: still once")
    t.eq(one("1;dmg;3000;combat;8;12;;;100"), 100, "you can kick it: half")
    t.eq(one("1;dmg;3000;combat;8;12;N;;100"), 200, "a kick doesn't stop it: in full")
    t.eq(A.Danger({ immune = "logs", "1;dmg;3000;combat;8;12;;;100" }), 200, "nor on an immune mob")
    t.eq(A.Danger(nil), 0, "no data")
    local data = MK.MobAbilities[STRAT]
    t.ok(A.Danger(data["Crimson Battle Mage"]) > 2 * A.Danger(data["Thuzadin Shadowcaster"]), "Battle Mage far above the Shadowcaster")

    -- 2a. Health by name, as logged.
    t.ok(A.HealthOf("Crimson Priest", STRAT) == 3 and A.HealthOf("Venom Belcher", STRAT) == 5 and A.HealthOf("Mindless Undead", STRAT) == 0.4, "Stratholme")
    t.ok(A.HealthOf("Blackmaw Champion", 2974) == 4 and A.HealthOf("Blackmaw Devotee", 2974) == 0.7, "Blackmaw Hold: from the creature cache")
    for map, mobs in pairs(MK.MobHealth) do for name, h in pairs(mobs) do t.ok(h > 0, "health above 0: " .. map .. " " .. name) end end
    t.ok(A.HealthOf("Nobody", STRAT) == nil and A.HealthOf("Crimson Priest", nil) == nil, "unknown")

    -- 2b. Spell damage at the mob's level, checked against recorded hits (Ruins of Lordaeron, Blackmaw Hold, Stratholme).
    local function near(map, mob, id, low, high)
        local got
        for _, s in ipairs(A.Spells(MK.MobAbilities[map][mob])) do if s.id == id then got = s.damage end end
        t.ok(got and got >= low and got <= high, ("%s %d: %s, expected %d-%d"):format(mob, id, tostring(got), low, high))
    end
    near(2999, "The Abandoned", 14907, 80, 160)           -- Frost Nova: 23 a hit by the data (33 logged), around her x4 (was 351)
    near(2999, "Skeletal Mage", 18266, 50, 90)            -- Curse of Agony: 15 a tick, 5 ticks (was 497)
    near(2999, "Rath'mael", 13376, 100, 100)              -- Fire Shield: flat 1 + 1.2 per level = 25, around him x4 (was 2)
    near(2999, "Viktor the Vile", 3358, 45, 45)           -- Leech Poison: flat 15 a tick
    near(2974, "Clawbert", 1244981, 1900, 2100)           -- Lightning Bolt: 35 % of the target's health (was 0)
    near(2974, "Unbound Spirit", 1248008, 2400, 2900)     -- Fire Nova, new in Forever: 663 a hit, around it x4 (was 40)
    near(STRAT, "Crimson Battle Mage", 15253, 2800, 3400) -- Arcane Explosion: 789 a hit, around him x4
    near(229, "Rage Talon Fire Tongue", 16635, 2700, 3300) -- Fire Nova: hit 5 players a cast (Upper Blackrock Spire log)
    near(229, "Rage Talon Fire Tongue", 16144, 1600, 1850) -- Fire Blast: one player
    near(229, "Rage Talon Captain", 16169, 1450, 1600)     -- Arcing Smash: a weapon attack in a cone, still x2

    -- 2b'. So the Fire Tongues come before the Captain (he had the skull in all 4 packs they shared, 2026-12-29).
    local function threat(name) return (A.DangerOf(name, 229)) / A.HealthOf(name, 229) end
    t.ok(threat("Rage Talon Fire Tongue") > threat("Rage Talon Captain"), "Fire Tongue before Captain")
    t.ok(threat("Rage Talon Captain") > threat("Blackhand Assassin") and threat("Blackhand Assassin") > threat("Blackhand Iron Guard"), "the rest as before")

    -- 2c. Danger only from this instance's data: a Spider elsewhere casts, the ones in Ruins of Lordaeron don't.
    local _, _, spiderAt = A.Find("Spider", 2999)
    t.ok(spiderAt and spiderAt ~= 2999, "Spider has casts only in another instance")
    t.eq(A.DangerOf("Spider", 2999), MK.MobMelee[2999]["Spider"] * 8, "its melee only")
    t.eq(A.DangerOf("Spider", nil), 0, "outside an instance: unknown")

    -- 3. Best effort: the most dangerous cast of the whole pack first, whatever the mob order.
    for id, name in pairs({ [101] = "Small Bolt", [102] = "Big Blast", [103] = "Unknown Bolt", [104] = "Call Help" }) do sim.spells[id] = name end
    local mobs = {
        { name = "A", icon = 8, count = 1, spells = B.MobSpells({ "103;dmg;3000;combat;1;1;K", "101;dmg;3000;combat;1;1;K;;400" }) },
        { name = "B", icon = 7, count = 1, spells = B.MobSpells({ "102;dmg;1500;combat;1;1;AK;;2000", "104;summon;2000;combat;1;1;K" }) },
    }
    B.Assign(mobs, {})
    t.eq(B.BuildLines(mobs)[1], "[Bulwark] Best effort: Call Help, Big Blast, Small Bolt, Unknown Bolt", "by kind, then damage")

    -- 4. Boss without a must: you take the worst cast.
    sim.spells[72] = "Shield Bash"
    local tank = { short = "Tankard", tank = true, kit = B.KIT.WARRIOR[2] }
    mobs = { { name = "Boss", boss = true, count = 1, spells = B.MobSpells({ "101;dmg;3000;combat;1;1;K;;400", "102;dmg;1500;combat;1;1;AK;;2000" }) } }
    B.Assign(mobs, { tank })
    t.eq(mobs[1].covers[1], "Big Blast", "the tank watches the one that hurts most")

    -- 5. Kill order: your priority, then damage for its health; never the level or the hover order.
    local danger = {}
    local function plan(recs, mobsDB)
        local out = Planner.Build(recs, mobsDB, { ladder = { 8, 7, 6 }, ccSlots = {}, danger = function(rec) return danger[rec.token] or 0 end })
        return table.concat(out.killOrder, " ")
    end
    local weak = H.rec("nameplate1", { name = "Weak", power = "MANA", level = 57 })
    local strong = H.rec("nameplate2", { name = "Strong", power = "MANA", level = 60 })
    local melee = H.rec("nameplate3", { name = "Melee", level = 55 })
    t.eq(plan({ weak, strong, melee }), "nameplate1 nameplate2 nameplate3", "no damage known: casters first, then plate order")
    weak.level, strong.level = 60, 57
    t.eq(plan({ weak, strong, melee }), "nameplate1 nameplate2 nameplate3", "whatever their level")
    danger = { nameplate1 = 1000, nameplate2 = 4000, nameplate3 = 9000 }
    t.eq(plan({ weak, strong, melee }), "nameplate3 nameplate2 nameplate1", "the most dangerous first, also a melee mob")
    t.eq(plan({ weak, strong }, { names = { Weak = { choice = "FIRST" } } }),
        "nameplate1 nameplate2", "your choice wins")
    weak.pick, strong.pick = 1, 2
    t.eq(plan({ weak, strong }), "nameplate2 nameplate1", "the hover order doesn't count")
    t.eq(#sim.errors, 0, "no Lua errors")

    -- 6. The real plan asks the data by name (Stratholme, both elite casters).
    local s2 = t.fresh(function(s)
        H.install(s)
        s.zone = "Stratholme"
        s.env.IsInInstance = function() return true, "party" end
        s.env.GetInstanceInfo = function() return "Stratholme", "party", 1, "Normal", 5, 0, false, STRAT, 5, nil, false end
    end)
    local MK2 = s2.env.Bulwark.Marking
    s2.units.nameplate1 = { name = "Thuzadin Shadowcaster", friendly = false, level = 57, tier = "elite", power = "MANA" }
    s2.units.nameplate2 = { name = "Crimson Battle Mage", friendly = false, level = 59, tier = "elite", power = "MANA" }
    s2:Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    s2:Fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
    s2:Advance(1)
    MK2.Planner:Rebuild()
    t.eq(table.concat(MK2.Planner.plan.killOrder, " "), "nameplate2 nameplate1", "Battle Mage before the Shadowcaster")
    t.eq(#s2.errors, 0, "no Lua errors in the real plan")
end

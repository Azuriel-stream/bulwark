-- Mobs that only exist once another mob summons them in a fight stay off the Mobs page (MK.SummonedMobs, MobDB.IsSummon):
-- not added by the damage meter or by targeting, and saved ones go at load unless you made a choice for them.
local H = require("mark_helpers")
local BRD, RFC = 230, 389

return function(_, t)
    local rows = {}
    local function world(db)
        local sim = t.fresh(function(s)
            H.install(s)
            s.zone = "Blackrock Depths"
            s.env.IsInInstance = function() return true, "party" end
            s.env.GetInstanceInfo = function() return "Blackrock Depths", "party", 1, "Normal", 5, 0, false, BRD, 5, nil, false end
            s.env.C_DamageMeter = { GetCombatSessionFromType = function() return { combatSources = rows } end }
            s.env.BulwarkDB = db
        end)
        sim.env.Enum.DamageMeterSessionType = sim.env.Enum.DamageMeterSessionType or { Current = 1 }
        sim.env.Enum.DamageMeterType = sim.env.Enum.DamageMeterType or { EnemyDamageTaken = 10 }
        sim:Advance(10)
        return sim, sim.env.Bulwark.Marking
    end

    ------------------------------------------------------------------ new names
    local sim, MK = world()
    local MobDB, names = MK.MobDB, MK:GetZoneMobs("Blackrock Depths").names
    rows = { { name = "Pyromancer Loregrain", classification = "elite", sourceCreatureID = 1 }, { name = "Scorching Totem", classification = "elite", sourceCreatureID = 1 }, { name = "Burning Spirit", classification = "elite", sourceCreatureID = 1 }, { name = "Somebody New", classification = "elite", sourceCreatureID = 1 } }
    MK.Learn:ReadMeter()
    t.ok(names["Pyromancer Loregrain"] and names["Somebody New"], "the boss and a mob nobody knows are added")
    t.ok(not names["Scorching Totem"] and not names["Burning Spirit"], "his totem and Flamelash's spirits aren't")
    t.eq(MobDB:AdoptName("Voidwalker Minion", 48), nil, "nor one you targeted")
    names["Scorching Totem"] = { choice = "FIRST" }
    MobDB:AdoptName("Scorching Totem", 50)
    t.eq(names["Scorching Totem"].levels[1], 50, "an entry of yours still notes the level")

    ------------------------------------------------------------------ the data: only what's never there before the pull
    local is = MobDB.IsSummon
    t.ok(is(BRD, "Voidwalker Minion") and not is(RFC, "Voidwalker Minion"), "Doom'rel summons his in the fight, RFC's warlocks before it")
    t.ok(not is(329, "Skeletal Servant") and is(329, "Mindless Skeleton"), "a necromancer's servant is up before the pull, Rivendare's skeletons aren't")
    t.ok(not is(2974, "Festering Swarmer") and not is(2974, "Flesh Maggot") and not is(2974, "Profane Totem") and is(2974, "Feral Spirit"),
        "Blackmaw Hold: the ones met standing there stay")
    t.ok(not is(nil, "Scorching Totem") and not is(BRD, "Anvilrage Footman") and not is(999, "Scorching Totem"), "others, unknown dungeons: no")
    for map, list in pairs(MK.SummonedMobs) do
        for name in pairs(list) do
            for _, d in ipairs(MK.Learn.DataByName(map, name)) do t.ok(not d.boss, name .. " isn't a boss") end
        end
    end

    ------------------------------------------------------------------ saved ones
    local sim2, MK2 = world({ marking = { autoPrio = true, slurredDropped = {}, mobs = {
        ["Blackrock Depths"] = { instanceID = BRD, names = { ["Scorching Totem"] = {}, ["Burning Spirit"] = { levels = { 30, 30 } },
            ["Voidwalker Minion"] = { choice = "IGNORE" }, ["Anvilrage Footman"] = { levels = { 52, 52 } } } },
        ["Ragefire Chasm"] = { names = { ["Voidwalker Minion"] = { levels = { 13, 13 } } } },
    } } })
    local brd = MK2.db.mobs["Blackrock Depths"].names
    t.ok(not brd["Scorching Totem"] and not brd["Burning Spirit"], "removed at load")
    t.ok(brd["Voidwalker Minion"] and brd["Anvilrage Footman"].levels[1] == 52, "your choice and real mobs stay")
    t.ok(MK2.db.mobs["Ragefire Chasm"].names["Voidwalker Minion"], "RFC's stays")
    t.contains(sim2.output, "removed 2 mob%(s%).*Burning Spirit, Scorching Totem", "said which")
    local sim3 = world(sim2.env.BulwarkDB)
    for _, line in ipairs(sim3.output) do t.ok(not tostring(line):find("only appear when", 1, true), "not said again") end
    t.eq(#sim.errors + #sim2.errors + #sim3.errors, 0, "no Lua errors")
end

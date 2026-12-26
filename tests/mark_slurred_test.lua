-- Drunk names: the client slurs our name-learning whisper (Learn.Sober), and the one-time clean-up of names saved that
-- way (MobDB.DropSlurred). Also round 2 of the boss priority raise.
local H = require("mark_helpers")
local STRAT = 329

local function Dungeon(s, zone, id)
    H.install(s)
    s.zone = zone
    s.env.SLURRED_SPEECH = "%s ...hic!"
    s.env.ICON_TAG_LIST = { star = 1, cross = 7, skull = 8 }
    s.env.IsInInstance = function() return true, "party" end
    s.env.GetInstanceInfo = function() return zone, "party", 1, "Normal", 5, 0, false, id, 5, nil, false end
end

local function Entry(prio, extra)
    local e = { type = "TANK", prio = prio }
    for k, v in pairs(extra or {}) do e[k] = v end
    return e
end

return function(_, t)
    local sim = t.fresh(function(s) Dungeon(s, "Stratholme", STRAT) end)
    local MK = sim.env.Bulwark.Marking
    local Learn, Plates = MK.Learn, MK.Plates

    ------------------------------------------------------------------ the pure part
    local function is(heard, saved, want, sure, msg)
        local name, ok = Learn.Sober(heard, STRAT, saved)
        t.ok(name == want and ok == sure, msg .. " (" .. tostring(name) .. ", " .. tostring(ok) .. ")")
    end
    is("Crimson Guardsman", nil, "Crimson Guardsman", true, "sober, in the data")
    is("Crimson Guardsman ...hic!", nil, "Crimson Guardsman", true, "hic goes")
    is("Crimshon Guardshman ...hic!", nil, "Crimson Guardsman", true, "slurred s and hic: the data's name")
    is("Shrieking Banshee", nil, "Shrieking Banshee", true, "a real sh stays")
    is("Shhrieking Banshhee", nil, "Shrieking Banshee", true, "a real sh slurred")
    is("Skeletal Shervant", { ["Skeletal Servant"] = {} }, "Skeletal Servant", true, "a saved name helps too")
    is("Skeletal Shervant", nil, "Skeletal Shervant", false, "unknown with an sh: not sure")
    is("Nobody Knowsh ...hic!", nil, "Nobody Knowsh", false, "unknown and drunk: not sure, without the hic")
    is("Grumpy Troll", nil, "Grumpy Troll", true, "unknown, nothing slurred about it")
    is("Mosh Lord", { ["Mos Lord"] = {}, ["Moshh Lord"] = {} }, "Mosh Lord", false, "two candidates: not sure")
    local _, icon = Learn.Parse("BWK~1~{shkull}Crimson Monk")
    t.eq(icon, 8, "a slurred mark tag still reads")
    _, icon = Learn.Parse("BWK~1~{croshsh}Crimson Monk")
    t.eq(icon, 7, "cross too")
    sim.env.SLURRED_SPEECH = nil
    is("Crimson Monk ...hic!", nil, "Crimson Monk", true, "without the game's string")

    ------------------------------------------------------------------ from the echo to the database
    for i = 1, 2 do
        sim.units["nameplate" .. i] = { name = "x", friendly = false, level = 57, tier = "elite", power = "RAGE", model = 999000 + i }
    end
    sim.restricted = true
    for i = 1, 2 do sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i) end
    sim:Advance(1)
    local names = MK:GetZoneMobs("Stratholme").names
    local function Learned(token, name)
        sim.units.target = sim.units[token]
        sim:Fire("PLAYER_TARGET_CHANGED")
        sim:Advance(0.5)
        local n = sim.chat[#sim.chat].msg:match("^BWK~(%d+)~%%t$")
        sim:Fire("CHAT_MSG_WHISPER_INFORM", "BWK~" .. n .. "~" .. name, "Tankard Stoneforge")
        sim:Advance(1)
    end
    Learned("nameplate1", "Cannon Mashter Willey ...hic!")
    t.eq(Plates.records.nameplate1.learnedName, "Cannon Master Willey", "the plate gets the clean name")
    t.ok(names["Cannon Master Willey"] and names["Cannon Master Willey"].prio == 1, "saved clean, as a boss")
    t.eq(names["Cannon Mashter Willey ...hic!"], nil, "the slur isn't saved")
    Learned("nameplate2", "Skeletal Shervant")
    t.eq(Plates.records.nameplate2.learnedName, "Skeletal Shervant", "unknown: shown as heard")
    t.eq(names["Skeletal Shervant"], nil, "but not saved")
    t.eq(#sim.errors, 0, "no Lua errors")

    ------------------------------------------------------------------ clean-up of saved names, and round 2 of the raise
    local saved = { ["Stratholme"] = { instanceID = STRAT, sigs = {}, names = {
        ["Ravaged Cadaver"] = Entry(6), ["Ravaged Cadaver ...hic!"] = Entry(4),
        ["Skeletal Servant"] = Entry(5), ["Skeletal Shervant"] = Entry(5),
        ["Crimson Monk ...hic!"] = Entry(3, { icon = 5 }),      -- no clean twin: keeps its settings
        ["Shrieking Banshee"] = Entry(4), ["Fleshflayer Ghoul"] = Entry(4), ["Unheard Shade"] = Entry(4),
        ["Cannon Master Willey"] = Entry(4), ["Timmy the Cruel"] = Entry(4), ["Maleki the Pallid"] = Entry(7),
    } } }
    sim = t.fresh(function(s)
        H.install(s)
        s.env.BulwarkDB = { marking = { mobs = saved, bossPrioRaised = { ["Stratholme"] = { ["Timmy the Cruel"] = 3 } } } }
    end)
    MK = sim.env.Bulwark.Marking
    sim:Advance(10)
    names = MK.db.mobs["Stratholme"].names
    t.ok(not names["Ravaged Cadaver ...hic!"] and not names["Skeletal Shervant"] and not names["Crimson Monk ...hic!"], "slurs gone")
    t.ok(names["Ravaged Cadaver"].prio == 6 and names["Skeletal Servant"].prio == 5, "their clean twins stay, with their own settings")
    t.ok(names["Crimson Monk"] and names["Crimson Monk"].icon == 5, "a slur without a twin gets the clean name")
    t.ok(names["Shrieking Banshee"] and names["Fleshflayer Ghoul"] and names["Unheard Shade"], "real sh names stay")
    t.ok(MK.db.slurredDropped["Stratholme"]["Skeletal Shervant"], "the old entries are kept aside")
    t.contains(sim.output, "cleaned up 3 name%(s%)", "printed")
    t.eq(names["Cannon Master Willey"].prio, 1, "round 2 raises a boss missed by round 1")
    t.eq(names["Timmy the Cruel"].prio, 4, "one raised before and set back by you stays")
    t.eq(names["Maleki the Pallid"].prio, 7, "a tuned one stays")
    for _, line in ipairs(sim.output) do
        t.ok(not tostring(line):find("Bosses left alone", 1, true), "the kept ones aren't listed again")
    end
    t.eq(MK.db.bossPrioRaised["Stratholme"]["Timmy the Cruel"], 3, "round 1's old priorities are kept")

    -- Once only.
    names["Cannon Master Willey"].prio = 4
    names["Odd ...hic!"] = Entry(4)
    local db = sim.env.BulwarkDB
    sim = t.fresh(function(s) H.install(s); s.env.BulwarkDB = db end)
    sim:Advance(10)
    names = sim.env.Bulwark.Marking.db.mobs["Stratholme"].names
    t.ok(names["Cannon Master Willey"].prio == 4 and names["Odd ...hic!"], "neither runs again")
    t.eq(#sim.errors, 0, "no Lua errors")
end

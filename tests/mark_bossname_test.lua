-- A learned name decides the mob's own facts (Plates.FactsByName / Identify): boss, creature type, immunities. And the
-- one-time raise of bosses recorded with a trash mob's default priority (MobDB.RaiseBosses).
local H = require("mark_helpers")
local SFK, KROLDOK = 33, 3039
local WORGEN = 126511   -- Shadowfang Keep: six kinds of trash and four bosses share this body

local function Dungeon(s, zone, id)
    H.install(s)
    s.zone = zone
    s.env.IsInInstance = function() return true, "party" end
    s.env.GetInstanceInfo = function() return zone, "party", 1, "Normal", 5, 0, false, id, 5, nil, false end
end

local function Learned(sim, token, name)
    sim.units.target = sim.units[token]
    sim:Fire("PLAYER_TARGET_CHANGED")
    sim:Advance(0.5)
    local n = sim.chat[#sim.chat].msg:match("^BWK~(%d+)~%%t$")
    sim:Fire("CHAT_MSG_WHISPER_INFORM", "BWK~" .. n .. "~" .. name, "Tankard Stoneforge")
    sim:Advance(1)
end

local function Count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

return function(_, t)
    -- Shadowfang Keep: a boss that looks like trash.
    local sim = t.fresh(function(s) Dungeon(s, "Shadowfang Keep", SFK) end)
    local MK = sim.env.Bulwark.Marking
    local Plates, Planner = MK.Plates, MK.Planner
    local zone = MK:GetZoneMobs("Shadowfang Keep")
    local BODY = "elite|RAGE|" .. WORGEN
    zone.sigs[BODY] = { type = "CC", prio = 6, icon = 5 }   -- your tuning of the trash body
    for i, lvl in ipairs({ 24, 24 }) do
        sim.units["nameplate" .. i] = { name = "x", friendly = false, level = lvl, tier = "elite", power = "RAGE", model = WORGEN }
    end
    sim.restricted = true
    for i = 1, 2 do sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i) end
    sim:Advance(1)
    local boss, trash = Plates.records.nameplate1, Plates.records.nameplate2
    t.ok(boss.tier == "elite" and boss.sig == BODY, "by body alone the boss is trash")
    t.ok(trash.immune:find("Z"), "by body alone the trash has the boss's immunities")
    local sigsBefore = Count(zone.sigs)

    Learned(sim, "nameplate1", "Odo the Blindwatcher")
    t.ok(boss.tier == "boss" and boss.tierSource == "name", "its name says boss")
    local e = zone.names["Odo the Blindwatcher"]
    t.ok(e and e.prio == 1 and e.type == "TANK" and e.icon == nil, "boss priority, the trash body's settings not copied")
    t.eq(Count(zone.sigs), sigsBefore, "no extra body entry recorded for it")
    t.eq(zone.sigs[BODY].prio, 6, "the trash body entry is untouched")
    t.ok(Planner.TypeText(boss):find("boss %(name%)"), "the plan report says where it comes from")
    t.eq(Planner.plan.killOrder[1], "nameplate1", "the boss is killed first")
    Plates:Read("nameplate1", boss)
    t.eq(boss.tier, "boss", "a re-read keeps it")

    Learned(sim, "nameplate2", "Son of Arugal")
    t.ok(trash.tier == "elite" and trash.immune == "", "trash gets its own (no) immunities")
    t.eq(zone.names["Son of Arugal"].prio, 6, "trash still copies its body entry")

    -- Known by name, the whisper rules stay the same: a boss is asked like any mob.
    sim.units.target = nil
    sim:Fire("RAID_TARGET_UPDATE")
    sim:Advance(1)
    local count = #sim.chat
    sim.units.target = sim.units.nameplate1
    sim:Fire("PLAYER_TARGET_CHANGED")
    sim:Advance(1)
    t.eq(#sim.chat, count + 1, "a known boss is still whispered after a mark change")

    -- A name from another dungeon says nothing here; an unknown name keeps the body's facts.
    t.eq(Plates.FactsByName(SFK, "Nar'gurk"), nil, "other dungeon's boss")
    t.eq(Plates.FactsByName(nil, "Odo the Blindwatcher"), nil, "no instance")
    boss.learnedName = "Somebody Else"
    Plates.Identify(boss)
    t.ok(boss.tier == "elite" and boss.ctype == "Humanoid", "unknown name: back to the body's facts")
    t.eq(#sim.errors, 0, "no Lua errors")

    -- Forever dungeon: no body data, the abilities data knows the boss. Target and damage meter.
    sim = t.fresh(function(s) Dungeon(s, "Krol'dok Stronghold", KROLDOK) end)
    MK = sim.env.Bulwark.Marking
    sim.units.nameplate1 = { name = "x", friendly = false, level = 30, tier = "elite", power = "RAGE", model = 999 }
    sim.restricted = true
    sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    sim:Advance(1)
    Learned(sim, "nameplate1", "Slavecrusher Grox")
    t.eq(MK.Plates.records.nameplate1.tier, "boss", "Forever boss by name")
    t.eq(MK:GetZoneMobs("Krol'dok Stronghold").names["Slavecrusher Grox"].prio, 1, "recorded with boss priority")
    local _, prio = MK.Learn.FromMeterRow(KROLDOK, "Nar'gurk", "elite")
    t.eq(prio, 1, "and from the damage meter")
    _, prio = MK.Learn.FromMeterRow(KROLDOK, "Somebody New", "elite")
    t.eq(prio, 4, "trash there keeps its default")
    _, prio = MK.Learn.FromMeterRow(KROLDOK, "Twilight Grunt", "elite")
    t.eq(prio, 3, "one with a Bladestorm comes before other melee")

    -- Scholomance, as if Vectus alone had this body at level 60. A name it doesn't know isn't him; his own name is.
    local SCHOLO, LICH = 289, "boss|MANA|125947"
    sim = t.fresh(function(s) Dungeon(s, "Scholomance", SCHOLO) end)
    MK = sim.env.Bulwark.Marking
    zone = MK:GetZoneMobs("Scholomance")
    t.ok(not MK.Rules.IdentifyFromData(MK.InstanceMobs[SCHOLO][125947], "MANA", 60).boss, "in the real data Bone Mage has it too: no boss by body")
    MK.InstanceMobs[SCHOLO][125947] = { "U;M;60;60;;B;Vectus" }
    for i = 1, 3 do
        sim.units["nameplate" .. i] = { name = "x", friendly = false, level = 60, tier = "elite", power = "MANA", model = 125947 }
    end
    sim.restricted = true
    for i = 1, 3 do sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i) end
    sim:Advance(1)
    t.eq(MK.Plates.records.nameplate1.sig, LICH, "by body alone: the boss")
    t.eq(zone.sigs[LICH] and zone.sigs[LICH].prio, 1, "recorded with boss priority")
    Learned(sim, "nameplate1", "Some New Skeleton")
    t.eq(MK.Plates.records.nameplate1.tier, "elite", "an unknown name isn't the body's boss")
    t.eq(zone.names["Some New Skeleton"].prio, 2, "caster default, not the boss's priority")
    Learned(sim, "nameplate2", "Bone Mage")
    t.eq(zone.names["Bone Mage"].prio, 2, "nor is a trash mob the data knows")
    Learned(sim, "nameplate3", "Vectus")
    t.eq(zone.names["Vectus"].prio, 1, "the boss himself")
    local unsure = { learnedName = "Vectush", learnedUnsure = true, unitTier = "elite", power = "MANA", level = 60, model = 125947 }
    MK.Plates.Identify(unsure)
    t.eq(unsure.tier, "boss", "a name heard while drunk decides nothing")
    t.eq(#sim.errors, 0, "no Lua errors")

    -- Blackmaw Hold's zone is "The Cave": its map is remembered, so outside too its mobs are looked up in the right dungeon.
    sim = t.fresh(function(s) Dungeon(s, "The Cave", 2974) end)
    MK = sim.env.Bulwark.Marking
    MK:GetZoneMobs("The Cave").names["Blackmaw Druid"] = { type = "TANK", prio = 2 }
    MK.MobDB.RememberInstance()
    t.eq(MK.db.mobs["The Cave"].instanceID, 2974, "Forever dungeon remembered")
    MK.MobDB.RaiseRoles(MK.db.mobs)
    t.eq(MK.db.mobs["The Cave"].names["Blackmaw Druid"].prio, 1, "and its healer raised")
    MK.Plates.instanceID = 99999
    MK:GetZoneMobs("The Cave").instanceID = nil
    MK.MobDB.RememberInstance()
    t.eq(MK.db.mobs["The Cave"].instanceID, nil, "a map without any data isn't")

    -- The one-time raise.
    local function Entry(p, o) o = o or {}; o.type, o.prio = o.type or "TANK", p; return o end
    local saved = {
        ["Stratholme"] = { instanceID = 329, sigs = {}, names = {
            ["Timmy the Cruel"] = Entry(3),            -- rare elite melee: 3 is its default
            ["Nerub'enkan"] = Entry(4),
            ["Baroness Anastari"] = Entry(4),          -- caster recorded from the meter: the melee default
            ["Ezra Grimm"] = Entry(7),                 -- your own value
            ["Maleki the Pallid"] = Entry(2, { type = "CC" }),
            ["Ramstein the Gorger"] = Entry(2),        -- melee: 2 isn't its default
            ["Baron Rivendare"] = Entry(1),
            ["Crimson Guardsman"] = Entry(4),          -- trash
        } },
        ["Krol'dok Stronghold"] = { sigs = {}, names = { ["Nar'gurk"] = Entry(2, { icon = 7 }) } },   -- no map remembered
        ["Tirisfal Glades"] = { sigs = {}, names = { ["Nar'gurk"] = Entry(4) } },                      -- not a dungeon
    }
    sim = t.fresh(function(s)
        H.install(s)
        s.env.BulwarkDB = { marking = { mobs = saved } }
    end)
    MK = sim.env.Bulwark.Marking
    sim:Advance(10)
    local names = MK.db.mobs["Stratholme"].names
    t.ok(names["Timmy the Cruel"].prio == 1 and names["Nerub'enkan"].prio == 1
        and names["Baroness Anastari"].prio == 1, "default priorities raised")
    t.ok(names["Ezra Grimm"].prio == 7 and names["Maleki the Pallid"].prio == 2 and names["Ramstein the Gorger"].prio == 2,
        "tuned entries left alone")
    t.eq(names["Crimson Guardsman"].prio, 4, "trash left alone")
    local grox = MK.db.mobs["Krol'dok Stronghold"].names["Nar'gurk"]
    t.ok(grox.prio == 1 and grox.icon == 7, "zone matched by the dungeon's name; the icon stays")
    t.eq(MK.db.mobs["Tirisfal Glades"].names["Nar'gurk"].prio, 4, "outside dungeons untouched")
    t.contains(sim.output, "4 boss%(es%)", "the number raised is printed")
    t.contains(sim.output, "Stratholme:|r Baroness Anastari %(4%), Nerub'enkan %(4%), Timmy the Cruel %(3%)", "listed with their old priority")
    t.contains(sim.output, "Ezra Grimm %(7%), Maleki the Pallid %(2%), Ramstein the Gorger %(2%)", "the kept ones listed too")
    t.eq(MK.db.bossPrioRaised["Stratholme"]["Timmy the Cruel"], 3, "old priority saved")

    -- Once only: set one back, reload.
    names["Timmy the Cruel"].prio = 4
    local db = sim.env.BulwarkDB
    sim = t.fresh(function(s) H.install(s); s.env.BulwarkDB = db end)
    sim:Advance(10)
    t.eq(sim.env.Bulwark.Marking.db.mobs["Stratholme"].names["Timmy the Cruel"].prio, 4, "not raised again")
    t.eq(#sim.errors, 0, "no Lua errors")
end

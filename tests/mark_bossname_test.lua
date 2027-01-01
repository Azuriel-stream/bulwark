-- A learned name decides the mob's own facts (Plates.FactsByName / Identify): boss, creature type, immunities.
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

-- The priority the plan gives the mob on a plate.
local function Prio(MK, token)
    MK.Planner:Rebuild()
    for _, c in ipairs(MK.Planner.plan.pack) do if c.rec.token == token then return c.order end end
end

return function(_, t)
    -- Shadowfang Keep: a boss that looks like trash.
    local sim = t.fresh(function(s) Dungeon(s, "Shadowfang Keep", SFK) end)
    local MK = sim.env.Bulwark.Marking
    local Plates, Planner = MK.Plates, MK.Planner
    local zone = MK:GetZoneMobs("Shadowfang Keep")
    for i, lvl in ipairs({ 24, 24 }) do
        sim.units["nameplate" .. i] = { name = "x", friendly = false, level = lvl, tier = "elite", power = "RAGE", model = WORGEN }
    end
    sim.restricted = true
    for i = 1, 2 do sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i) end
    sim:Advance(1)
    local boss, trash = Plates.records.nameplate1, Plates.records.nameplate2
    t.ok(boss.tier == "elite", "by body alone the boss is trash")
    t.ok(trash.immune:find("Z"), "by body alone the trash has the boss's immunities")

    Learned(sim, "nameplate1", "Odo the Blindwatcher")
    t.ok(boss.tier == "boss" and boss.tierSource == "name", "its name says boss")
    local e = zone.names["Odo the Blindwatcher"]
    t.ok(e and e.choice == nil, "listed, on auto")
    t.eq(MK.MobDB.IsBoss("Shadowfang Keep", "Odo the Blindwatcher"), true, "which is boss priority")
    t.ok(Planner.TypeText(boss):find("boss %(name%)"), "the plan report says where it comes from")
    t.eq(table.concat(Planner.plan.killOrder, " "), "nameplate2 nameplate1", "the boss is killed after his adds")
    Plates:Read("nameplate1", boss)
    t.eq(boss.tier, "boss", "a re-read keeps it")

    Learned(sim, "nameplate2", "Son of Arugal")
    t.ok(trash.tier == "elite" and trash.immune == "", "trash gets its own (no) immunities")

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
    local isBoss = MK.MobDB.IsBoss
    t.eq(Prio(MK, "nameplate1"), MK.Rules.BOSS_PRIO, "marked with boss priority")
    t.ok(isBoss("Krol'dok Stronghold", "Nar'gurk"), "the Mobs page shows it too")
    t.ok(not isBoss("Krol'dok Stronghold", "Somebody New"), "a mob the data doesn't know: just auto")

    -- Scholomance, as if Vectus alone had this body at level 60. A name it doesn't know isn't him; his own name is.
    local SCHOLO = 289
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
    t.ok(MK.Plates.records.nameplate1.tier == "boss" and Prio(MK, "nameplate1") == MK.Rules.BOSS_PRIO, "by body alone: the boss")
    Learned(sim, "nameplate1", "Some New Skeleton")
    t.eq(MK.Plates.records.nameplate1.tier, "elite", "an unknown name isn't the body's boss")
    t.ok(zone.names["Some New Skeleton"], "listed")
    t.eq(Prio(MK, "nameplate1"), MK.Rules.AUTO_PRIO, "on auto, not the boss's priority")
    Learned(sim, "nameplate2", "Bone Mage")
    t.eq(Prio(MK, "nameplate2"), MK.Rules.AUTO_PRIO, "nor is a trash mob the data knows")
    Learned(sim, "nameplate3", "Vectus")
    t.eq(Prio(MK, "nameplate3"), MK.Rules.BOSS_PRIO, "the boss himself")
    local unsure = { learnedName = "Vectush", learnedUnsure = true, unitTier = "elite", power = "MANA", level = 60, model = 125947 }
    MK.Plates.Identify(unsure)
    t.eq(unsure.tier, "elite", "two others were learned with this body (MobDB:NoteBody): it's no proof of Vectus any more")
    MK.InstanceMobs[SCHOLO][125947] = { "U;M;60;60;;B;Vectus" }
    MK.Plates.Identify(unsure)
    t.eq(unsure.tier, "boss", "a name heard while drunk decides nothing")
    t.eq(#sim.errors, 0, "no Lua errors")

    -- Blackmaw Hold's zone is "The Cave": its map is remembered, so outside too its mobs are looked up in the right dungeon.
    sim = t.fresh(function(s) Dungeon(s, "The Cave", 2974) end)
    MK = sim.env.Bulwark.Marking
    MK:GetZoneMobs("The Cave").names["Blackmaw Druid"] = { choice = "FIRST" }
    MK.MobDB.RememberInstance()
    t.eq(MK.db.mobs["The Cave"].instanceID, 2974, "Forever dungeon remembered")
    MK.Plates.instanceID = nil
    t.eq(MK.MobDB.IsBoss("The Cave", "Varrox Bleakhoof"), true, "and its boss known from anywhere")
    MK.Plates.instanceID = 99999
    MK:GetZoneMobs("The Cave").instanceID = nil
    MK.MobDB.RememberInstance()
    t.eq(MK.db.mobs["The Cave"].instanceID, nil, "a map without any data isn't")
    t.eq(#sim.errors, 0, "no Lua errors")
end

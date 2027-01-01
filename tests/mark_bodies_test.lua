-- Bodies learned in play (MobDB:NoteBody): a mob whose body the data lacks is recognised once one of its kind was targeted.
-- The Shaper's Terrace (3001): body 125559 is shared by the ravasaurs, 777001 is made up. The mobs here are made up too.
local H = require("mark_helpers")
local SHAPER, ZONE, RAPTOR, NEW = 3001, "The Shaper's Terrace", 125559, 777001

return function(_, t)
    local function world(saved)
        return t.fresh(function(s)
            H.install(s)
            s.zone = ZONE
            s.env.IsInInstance = function() return true, "party" end
            s.env.GetInstanceInfo = function() return ZONE, "party", 1, "Normal", 5, 0, false, SHAPER, 5, nil, false end
            s.units.target = nil
            s.restricted = true
            if saved then s.env.BulwarkDB = { marking = { mobs = saved, autoPrio = true } } end
        end)
    end
    local function plate(s, i, name, model, o)
        o = o or {}
        local token = "nameplate" .. i
        s.units[token] = { name = name, friendly = false, level = o.level or 59, tier = "elite", power = o.power or "RAGE", model = model, inCombat = o.inCombat }
        s:Fire("NAME_PLATE_UNIT_ADDED", token)
        s:Advance(0.5)
        return s.env.Bulwark.Marking.Plates.records[token]
    end
    local function learn(s, i)
        s:Advance(3)
        s.units.target = s.units["nameplate" .. i]
        s:Fire("PLAYER_TARGET_CHANGED")
        local n = tonumber(s.chat[#s.chat].msg:match("^BWK~(%d+)~"))
        s:Fire("CHAT_MSG_WHISPER_INFORM", "BWK~" .. n .. "~" .. s.units.target.name, "Tankard Stoneforge")
        s:Advance(1)
    end
    local function rows(MK, model)
        local list = {}
        for _, v in ipairs(MK.InstanceMobs[SHAPER][model] or {}) do
            local row = MK.Rules.ParseVariant(v)
            if row.learned then list[#list + 1] = row end
        end
        return list
    end

    ------------------------------------------------------------------ 1. a body the data doesn't have
    local s = world()
    local MK = s.env.Bulwark.Marking
    MK.MobAbilities[SHAPER]["Test Hatchling"] = { cls = 1, rank = 1, "5;dmg;3000;range;0;0;;;300" }
    MK.MobMelee[SHAPER]["Test Hatchling"], MK.MobHealth[SHAPER]["Test Hatchling"] = 130, 1.7
    plate(s, 1, "Test Hatchling", NEW)
    local other = plate(s, 2, "Test Hatchling", NEW)
    t.eq(other.guess, nil, "nobody targeted: an unknown body says nothing")
    learn(s, 1)
    local entry = MK.db.mobs[ZONE].names["Test Hatchling"]
    t.eq(entry.bodies and entry.bodies[NEW], "R", "targeting one saves its body")
    local row = rows(MK, NEW)[1]
    t.ok(row and row.name == "Test Hatchling" and row.lo == 58 and row.hi == 60 and row.t == "?", "and adds it to the data in memory")
    t.ok(other.guess and other.guess.known, "the one nobody targeted can be compared now")
    t.eq(other.guess.danger, (MK.Abilities.DangerOf("Test Hatchling", SHAPER)), "by what that mob does")
    t.eq(other.guess.health, 1.7, "and its health")
    t.eq(other.guess.name, nil, "but never by name: something else can have that body")
    t.eq(other.dataName, nil, "nor as the only mob with it")
    t.ok(not MK.MobDB:Label(other):find("Hatchling"), "so no name is shown")
    t.eq(other.ctype, nil, "its type isn't known")
    t.ok(pcall(MK.Packs.CCShares, SHAPER), "the CC suggestion copes with an unknown type")

    ------------------------------------------------------------------ 2. on a body the data has for others
    plate(s, 3, "Test Raptor", RAPTOR)
    learn(s, 3)
    t.eq(#rows(MK, RAPTOR), 1, "joins the ravasaurs on theirs")
    plate(s, 4, "Ravasaur Stalker", RAPTOR)
    learn(s, 4)
    t.eq(MK.db.mobs[ZONE].names["Ravasaur Stalker"].bodies, nil, "a mob the data knows: nothing to save")
    plate(s, 5, "Creeping Sludge", 125957, { level = 60 })
    t.eq(MK.Plates.records.nameplate5.dataName, "Creeping Sludge", "the data's only mob with a body is named")
    plate(s, 6, "Test Ooze", 125957, { level = 60 })
    learn(s, 6)
    t.eq(MK.Plates.records.nameplate5.dataName, nil, "until another one turns up with it")

    ------------------------------------------------------------------ 3. when the body can't be trusted
    plate(s, 7, "Test Wraith", 777002, { inCombat = true })
    learn(s, 7)
    t.ok(MK.db.mobs[ZONE].names["Test Wraith"], "a name learned in a fight is saved")
    t.eq(MK.db.mobs[ZONE].names["Test Wraith"].bodies, nil, "its body isn't: it may have turned into that mob")
    s.units.nameplate7.inCombat = false
    plate(s, 8, "Test Oddity", 777003, { power = "ENERGY" })
    learn(s, 8)
    t.eq(MK.db.mobs[ZONE].names["Test Oddity"].bodies, nil, "nor with a power type the data has no letter for")

    ------------------------------------------------------------------ 4. a boss's body doesn't make others bosses
    plate(s, 9, "Tor'Rel", 777004, { level = 61 })
    learn(s, 9)
    t.eq(MK.Plates.records.nameplate9.tier, "boss", "Tor'Rel is a boss by his name")
    t.ok(rows(MK, 777004)[1].boss, "the row says so")
    t.eq(plate(s, 10, "Somebody", 777004, { level = 61 }).tier, "elite", "his body alone doesn't")
    t.eq(MK.Plates.FactsByName(SHAPER, "Ravasaur Hunter").boss, false, "a Ravasaur Hunter is trash")

    ------------------------------------------------------------------ 5. the body loads after the name
    s.modelsBlocked = true
    local late = plate(s, 11, "Test Latecomer", 777005)
    s:Advance(2)
    t.eq(late.model, nil, "no body yet")
    learn(s, 11)
    s.modelsBlocked = false
    MK.Plates:LoadModel("nameplate11", late)
    s:Advance(0.5)
    t.eq((MK.db.mobs[ZONE].names["Test Latecomer"].bodies or {})[777005], "R", "saved once it's there")

    ------------------------------------------------------------------ 6. the next session, a newer version's data, Delete
    s = world({ [ZONE] = { instanceID = SHAPER, names = {
        ["Test Hatchling"] = { levels = { 59, 61 }, bodies = { [NEW] = "R" } },
        ["Ravasaur Stalker"] = { levels = { 59, 60 }, bodies = { [RAPTOR] = "R" } } } } })
    MK = s.env.Bulwark.Marking
    row = rows(MK, NEW)[1]
    t.ok(row and row.lo == 58 and row.hi == 62, "saved bodies are used after a reload, with the levels seen")
    t.eq(MK.db.mobs[ZONE].names["Ravasaur Stalker"].bodies, nil, "one the data has by now is dropped")
    t.eq(#rows(MK, RAPTOR), 0, "and not added")
    MK.MobDB:Delete(ZONE, "Test Hatchling")
    t.eq(MK.InstanceMobs[SHAPER][NEW], nil, "deleting the mob forgets its body")

    ------------------------------------------------------------------ 7. moving an area's mobs to the dungeon keeps them
    s = world({ ["Terrace Overlook"] = { instanceID = SHAPER, names = { ["Test Hatchling"] = { levels = { 59, 59 }, bodies = { [NEW] = "R" } } } },
        [ZONE] = { instanceID = SHAPER, names = { ["Test Hatchling"] = { levels = { 60, 60 } } } } })
    s:Advance(2)
    entry = s.env.Bulwark.Marking.db.mobs[ZONE].names["Test Hatchling"]
    t.eq((entry.bodies or {})[NEW], "R", "the body comes along")
end

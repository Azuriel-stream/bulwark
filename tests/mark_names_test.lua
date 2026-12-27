-- Step 2: real names into the mob database (MobDB:AdoptName), from the %t echo and from the damage meter.
-- Existing entries are never changed; new ones are on auto.
-- Ragefire Chasm (389): one Searing Blade body (model 917116) is shared by Cultist + Warlock (mana) and Enforcer (rage).
local H = require("mark_helpers")
local RFC = 389

return function(_, t)
    local meterRows = {}
    local sim = t.fresh(function(s)
        H.install(s)
        s.zone = "Ragefire Chasm"
        s.env.IsInInstance = function() return true, "party" end
        s.env.GetInstanceInfo = function() return "Ragefire Chasm", "party", 1, "Normal", 5, 0, false, RFC, 5, nil, false end
        s.env.C_DamageMeter = {
            GetCombatSessionFromType = function()
                if s.inCombat then error("secret in combat") end
                return { combatSources = meterRows }
            end,
        }
    end)
    local env = sim.env
    local MK = env.Bulwark.Marking
    local Learn, MobDB, Planner, Plates = MK.Learn, MK.MobDB, MK.Planner, MK.Plates
    env.Enum.DamageMeterSessionType = env.Enum.DamageMeterSessionType or { Current = 1 }
    env.Enum.DamageMeterType = env.Enum.DamageMeterType or { EnemyDamageTaken = 10 }

    local zone = MK:GetZoneMobs("Ragefire Chasm")
    zone.names["Searing Blade Warlock"] = { type = "TANK", prio = 9 }

    sim.units.nameplate1 = { name = "Searing Blade Cultist", friendly = false, level = 14, tier = "elite",
                             power = "MANA", model = 917116 }
    sim.units.nameplate2 = { name = "Searing Blade Warlock", friendly = false, level = 14, tier = "elite",
                             power = "MANA", model = 917116 }
    sim.restricted = true   -- dungeon: names secret
    sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
    sim:Advance(1)
    local rec1 = Plates.records.nameplate1
    t.eq(Planner.Knowledge(rec1, zone), nil, "two casters share this body: not known yet")

    local function LearnTarget(token, echoName)
        sim.units.target = sim.units[token]
        sim:Fire("PLAYER_TARGET_CHANGED")
        local n = tonumber(sim.chat[#sim.chat].msg:match("^BWK~(%d+)~"))
        sim:Fire("CHAT_MSG_WHISPER_INFORM", "BWK~" .. n .. "~" .. echoName, "Tankard Stoneforge")
        sim:Advance(1)
    end

    -- Learned by targeting: a new entry on auto.
    LearnTarget("nameplate1", "Searing Blade Cultist")
    local cultist = zone.names["Searing Blade Cultist"]
    t.ok(cultist and cultist.type == "TANK" and cultist.prio == nil and cultist.levels[1] == 14, "entry added, on auto, with its level")
    t.contains(sim.output, "Recorded: Searing Blade Cultist", "said once in chat")
    local _, source = Planner.Knowledge(rec1, zone)
    t.eq(source, "name", "the planner uses it for that plate")

    -- An existing name entry is never overwritten.
    LearnTarget("nameplate2", "Searing Blade Warlock")
    t.ok(zone.names["Searing Blade Warlock"].prio == 9 and zone.names["Searing Blade Warlock"].type == "TANK",
        "existing name entry untouched")

    -- Recording off: nothing added.
    env.BulwarkDB.marking.record = false
    sim.units.nameplate3 = { name = "Earthborer", friendly = false, level = 14, tier = "elite", power = "RAGE", model = 126512 }
    sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
    sim:Advance(1)
    LearnTarget("nameplate3", "Earthborer")
    t.eq(zone.names["Earthborer"], nil, "recording off: not added")
    env.BulwarkDB.marking.record = true

    -- Damage meter after a pull.
    MK.InstanceMobs[RFC][999001] = { "C;R;1;1;;;Cave Rat" }   -- test critter
    meterRows = {
        { name = "Searing Blade Enforcer", classification = "elite", sourceCreatureID = 11323 },
        { name = "Taragaman the Hungerer", classification = "elite", sourceCreatureID = 11520 },
        { name = "Some Forever Mob", classification = "normal", sourceCreatureID = 258042 }, -- not in the data
        { name = "Searing Blade Warlock", classification = "elite", sourceCreatureID = 11324 }, -- exists: untouched
        { name = "Tankard Stoneforge", classification = "", isLocalPlayer = true },
        { name = sim:maybeSecret("Hidden", true), classification = "elite", sourceCreatureID = 1 },
        -- A mind-controlled group member is hostile, so hitting them lists them as an enemy: no creature ID.
        { name = "Dragon Thunder", classification = "normal", classFilename = "PALADIN" },
        { name = "Guid Player", classification = "normal", sourceCreatureID = 2, sourceGUID = "Player-1-0ABC" },
        { name = "Tankard", classification = "normal", sourceCreatureID = 3 },   -- a group member's name
        { name = "Unknown", classification = "normal", sourceCreatureID = 5 },   -- an unresolved name
        { name = "Cave Rat", classification = "normal", sourceCreatureID = 6 },  -- a critter by the data
    }
    sim:EnterCombat()
    sim:LeaveCombat()
    sim:Fire("PLAYER_REGEN_ENABLED")
    sim:Advance(3)
    for _, name in ipairs({ "Searing Blade Enforcer", "Taragaman the Hungerer", "Some Forever Mob" }) do
        t.ok(zone.names[name] and zone.names[name].prio == nil, name .. " added from the meter, on auto")
    end
    t.eq(MobDB.AutoPrio("Ragefire Chasm", "Taragaman the Hungerer"), 1, "auto = boss priority for the boss")
    t.eq(zone.names["Searing Blade Warlock"].prio, 9, "existing entry still untouched")
    t.eq(zone.names["Tankard Stoneforge"], nil, "the player is skipped")
    t.eq(zone.names["Dragon Thunder"], nil, "a mind-controlled player (no creature ID) is skipped")
    t.eq(zone.names["Guid Player"], nil, "a Player- GUID is skipped")
    t.eq(zone.names["Tankard"], nil, "a group member's name is skipped")
    t.eq(zone.names["Unknown"], nil, "an Unknown name is skipped")
    t.eq(zone.names["Cave Rat"], nil, "a critter is skipped")
    t.ok(Learn.IsCritter(RFC, "Cave Rat") and not Learn.IsCritter(RFC, "Ragefire Trogg"), "critter by the data only")
    t.eq(#sim.errors, 0, "no Lua errors (secret name skipped)")

    -- Option off, or outside instances: the meter isn't read.
    meterRows = { { name = "Late Mob", classification = "elite", sourceCreatureID = 4 } }
    env.BulwarkDB.marking.learnNames = false
    t.eq(Learn:ReadMeter(), 0, "option off: meter ignored")
    env.BulwarkDB.marking.learnNames = true
    Plates.inInstance = false
    t.eq(Learn:ReadMeter(), 0, "open world: meter ignored")
    Plates.inInstance = true
    t.eq(Learn:ReadMeter(), 1, "dungeon, option on: read")

    -- The Mobs page lists the new name entries.
    local listed = {}
    for _, row in ipairs(MobDB:Entries("Ragefire Chasm")) do listed[row.label] = true end
    t.ok(listed["Searing Blade Cultist"], "Mobs page shows the learned name")
end

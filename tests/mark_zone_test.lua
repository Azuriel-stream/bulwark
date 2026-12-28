-- The zone name lags behind a loading screen (Plates.RefreshZone): empty after a reconnect inside a dungeon, or still the
-- zone outside. Nothing is saved until it's right, then the plan uses the zone's own entries.
local H = require("mark_helpers")
local TROGG = 126239

return function(_, t)
    local where    -- { zone text, in an instance }
    local function world(zone, inside, saved, id, name)
        where = { zone, inside }
        return t.fresh(function(s)
            H.install(s)
            s.env.GetRealZoneText = function() return where[1] end
            s.env.IsInInstance = function() return where[2], where[2] and "party" or "none" end
            s.env.GetInstanceInfo = function()
                if where[2] then return name or "Instance Name", "party", 1, "Normal", 5, 0, false, id or 389, 5, nil, false end
                return "Kalimdor", "none", 0, "", 0, 0, false, 1, 0, nil, false
            end
            local realName = s.env.UnitName
            s.env.UnitName = function(u) if u:find("^nameplate") then return nil end return realName(u) end
            s.units.target = nil
            if saved then s.env.BulwarkDB = { marking = { mobs = saved, autoPrio = true } } end
        end)
    end
    local function plate(s)
        s.units.nameplate1 = { guid = "Creature-0-1-0-1-1-1", friendly = false, level = 14, tier = "elite", power = "RAGE", model = TROGG }
        s:Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        s:Advance(0.5)
    end
    local NAME = "Ragefire Trogg"   -- the only one with this body, power type and level

    ------------------------------------------------------------------ reconnect inside: "" first, no zone event after it
    local s = world("", true, {
        [""] = { instanceID = 230, names = { [NAME] = { choice = "FIRST" } } },
        ["Ragefire Chasm"] = { names = { [NAME] = { choice = "LAST" } } },
    })
    local MK = s.env.Bulwark.Marking
    t.eq(MK.db.mobs[""], nil, "the stray zone is dropped at load")
    plate(s)
    t.eq(MK.Plates.zone, "", "not known yet")
    t.eq(MK.MobDB:AdoptName(NAME, 14), nil, "names wait too")
    s:Advance(5)
    t.eq(MK.db.mobs[""], nil, "nothing saved under an empty name")
    for _, line in ipairs(s.output) do
        t.ok(not tostring(line):find("Recorded:", 1, true), "and no chat line claims it was")
    end
    where[1] = "Ragefire Chasm"
    s:Advance(1.5)
    t.eq(MK.Plates.zone, "Ragefire Chasm", "asked again until the name is there")
    t.eq(MK.db.mobs["Ragefire Chasm"].instanceID, 389, "the zone remembers its instance")
    local entry = MK.Planner.plan.entries[1]
    t.eq(entry and entry.choice, "LAST", "the plan uses your choice, before anyone targeted the mob")
    t.eq(MK.db.mobs["Ragefire Chasm"].names[NAME].choice, "LAST", "your entry is untouched")

    ------------------------------------------------------------------ walking in: the zone outside lingers
    s = world("Orgrimmar", false)
    MK = s.env.Bulwark.Marking
    s:Advance(1)
    t.eq(MK.Plates.zone, "Orgrimmar", "outside")
    where[2] = true
    s:Fire("PLAYER_ENTERING_WORLD")
    plate(s)
    s:Advance(2)
    MK.MobDB:AdoptName(NAME, 14)
    t.eq(MK.db.mobs["Orgrimmar"], nil, "a dungeon mob isn't filed under the zone outside")
    where[1] = "Ragefire Chasm"
    s:Fire("ZONE_CHANGED_NEW_AREA")
    s:Advance(1)
    MK.MobDB:AdoptName(NAME, 14)
    t.ok(MK.db.mobs["Ragefire Chasm"] and MK.db.mobs["Ragefire Chasm"].names[NAME], "recorded once the name is right")

    ------------------------------------------------------------------ an instance named like the zone outside
    s = world("Dire Maul", false)
    MK = s.env.Bulwark.Marking
    s:Advance(1)
    where[2] = true
    s:Fire("PLAYER_ENTERING_WORLD")
    plate(s)
    s:Advance(5)
    t.eq(MK.Plates.zone, "", "waits at first")
    s:Advance(8)
    t.eq(MK.Plates.zone, "Dire Maul", "then believes it")
    MK.MobDB:AdoptName(NAME, 14)
    t.ok(MK.db.mobs["Dire Maul"] and MK.db.mobs["Dire Maul"].names[NAME], "and records")

    ------------------------------------------------------------------ Forever's own dungeons: the zone text is only an area
    local id, name = 3001, "The Shaper's Terrace"
    local function terrace(area, saved)
        s = world(area, true, saved, id, name)
        MK = s.env.Bulwark.Marking
        s:Advance(1)
    end
    terrace("Terrace Overlook", {
        ["Terrace Overlook"] = { instanceID = 3001, names = { Bolt = { choice = "CC", levels = { 60, 62 } }, Devilsaur = { choice = "FIRST" } } },
        ["Regrowth Vestibule"] = { instanceID = 3001, names = { Vitrix = { levels = { 62, 62 } } } },
        ["The Shaper's Terrace"] = { names = { Bolt = { levels = { 61, 61 } }, Devilsaur = { choice = "LAST" } } },
        ["The Cave"] = { names = { Clawbert = { choice = "FIRST" } } },
    })
    local mobs = MK.db.mobs
    t.eq(MK.Plates.zone, name, "the instance's name, not the area's")
    t.ok(not mobs["Terrace Overlook"] and not mobs["Regrowth Vestibule"], "areas of this instance are merged")
    t.eq(mobs[name].instanceID, id, "with its map ID")
    t.ok(mobs[name].names.Vitrix, "mobs move")
    t.eq(mobs[name].names.Bolt.choice, "CC", "a choice made under the area's name is kept")
    t.eq(mobs[name].names.Bolt.levels[1] .. "-" .. mobs[name].names.Bolt.levels[2], "60-62", "levels are joined")
    t.eq(mobs[name].names.Devilsaur.choice, "LAST", "a choice under the instance's name wins")
    t.ok(mobs["The Cave"].names.Clawbert, "another dungeon's area stays")
    where[1] = "The Hidden Wash"
    s:Fire("ZONE_CHANGED_NEW_AREA")
    s:Advance(1)
    MK.MobDB:AdoptName("Snowtalon", 62)
    t.ok(mobs[name].names.Snowtalon and not mobs["The Hidden Wash"], "another area, same list")
    id, name = 2974, "Blackmaw Hold"
    terrace("The Cave", { ["The Cave"] = { names = { Clawbert = { choice = "FIRST" } } } })
    t.ok(MK.db.mobs[name].names.Clawbert.choice == "FIRST" and not MK.db.mobs["The Cave"], "an area saved without a map ID moves once you're in it")
    t.eq(#s.errors, 0, "no Lua errors")

    ------------------------------------------------------------------ switched off while waiting
    s = world("", true)
    s.env.Bulwark.Marking.Plates:OnDisable()
    where[1] = "Ragefire Chasm"
    s:Advance(5)
    t.eq(s.env.Bulwark.Marking.Plates.zone, "", "off: no more asking")
    t.eq(#s.errors, 0, "no Lua errors")
end

-- The body (model file ID) of a plate, readable inside instances where names are hidden: what an unknown mob is called, and
-- the classic / HD character models (Options > Character Models), which use different files for the same mob.
local H = require("mark_helpers")
local TROGG, WORM = 126239, 126512

local function setup(blocked, model)
    return function(s)
        H.install(s)
        s.modelsBlocked = blocked
        local realName = s.env.UnitName
        s.env.UnitName = function(u) if u:find("^nameplate") then return nil end return realName(u) end   -- names hidden
        s.units.target = nil
        s.units.nameplate1 = { guid = "Creature-0-1-0-1-11318-1", friendly = false, level = 14, tier = "elite", power = "RAGE", model = model or TROGG }
        s.units.nameplate2 = { guid = "Creature-0-1-0-1-11320-2", friendly = false, level = 14, tier = "elite", power = "RAGE", model = WORM }
    end
end

return function(_, t)
    local sim = t.fresh(setup(false))
    local MK = sim.env.Bulwark.Marking
    t.eq(MK.MobDB:Label(MK.Plates.records.nameplate2), "elite worm melee", "an unknown mob is called by its body")
    sim:Advance(2)
    t.eq(next(MK.db.mobs), nil, "nothing is saved about it")

    -- Loophole closed: no model, nothing breaks.
    local sim2 = t.fresh(setup(true))
    MK = sim2.env.Bulwark.Marking
    local rec = MK.Plates.records.nameplate1
    t.eq(rec.model, nil, "no model")
    t.eq(MK.MobDB:Label(rec), "lvl 14 elite melee", "called by its level")
    sim2:Advance(1)
    t.eq(#MK.Planner.plan.entries, 2, "still marked")
    t.eq(#sim2.errors, 0, "no Lua errors")

    -- Classic character models: the game reports the classic file of a race body; the data has the HD one.
    local SD, HD = 119940, 1011653   -- human man
    t.eq(MK.Rules.Body(122055), 968705, "tauren, as read in-game")
    t.eq(MK.Rules.Body(TROGG), TROGG, "creature bodies stay")
    for map, models in pairs(MK.InstanceMobs) do
        for body in pairs(models) do t.eq(MK.Rules.Body(body), body, "the data has no classic body: " .. map) end
    end
    local function body(model) return t.fresh(setup(false, model)).env.Bulwark.Marking.Plates.records.nameplate1.model end
    t.eq(body(HD), HD, "HD body")
    t.eq(body(SD), HD, "the same mob in classic mode")
end

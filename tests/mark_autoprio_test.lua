-- Priorities on auto (user 2026-12-27): saved entries only hold what you changed. The one-time reset (MobDB.ResetToAuto), what
-- auto means on the Mobs page (MobDB.AutoPrio), and a mob whose saved priority used to beat better rules.
local H = require("mark_helpers")
local BRD, OFFICER = 230, "Anvilrage Officer"

return function(_, t)
    local saved = {
        ["Blackrock Depths"] = { instanceID = BRD, names = {
            [OFFICER] = { type = "TANK", prio = 5, levels = { 52, 54 } }, ["Fireguard"] = { type = "TANK", prio = 4, icon = 8 },
            ["Old Kill"] = { type = "KILL", prio = 1 }, ["Sheep Me"] = { type = "CC", prio = 2, class = "MAGE" }, ["Leave Me"] = { type = "IGNORE" },
        }, sigs = { ["elite|MANA|1"] = { type = "TANK", prio = 2 }, ["52|elite|RAGE"] = { type = "CC", note = "x" } } },
        ["Only Bodies"] = { names = {}, sigs = { ["elite|MANA|2"] = { type = "TANK", prio = 2 } } },
        ["No Names"] = { sigs = {} },
    }
    local function load(db)
        local sim = t.fresh(function(s)
            H.install(s)
            s.zone = "Blackrock Depths"
            s.env.IsInInstance = function() return true, "party" end
            s.env.GetInstanceInfo = function() return "Blackrock Depths", "party", 1, "Normal", 5, 0, false, BRD, 5, nil, false end
            s.env.BulwarkDB = db
        end)
        sim:Advance(10)
        return sim, sim.env.Bulwark.Marking
    end
    local function said(sim, text)
        for _, line in ipairs(sim.output) do if tostring(line):find(text, 1, true) then return true end end
        return false
    end

    ------------------------------------------------------------------ the reset
    local sim, MK = load({ marking = { mobs = saved, bossPrioRaised = {}, bossPrioRound = 2, rolePrioRaised = {} } })
    local zone = MK.db.mobs["Blackrock Depths"]
    t.eq(zone.sigs, nil, "body entries gone")
    t.ok(MK.db.mobs["Only Bodies"] == nil and MK.db.mobs["No Names"] == nil, "with zones that had nothing else")
    t.eq(zone.instanceID, BRD, "the zone keeps its map")
    local e = zone.names[OFFICER]
    t.ok(e.type == "TANK" and e.prio == nil and e.levels[1] == 52 and e.levels[2] == 54, "on auto, levels kept")
    t.ok(zone.names["Fireguard"].icon == nil and zone.names["Fireguard"].prio == nil, "fixed icons too")
    t.eq(zone.names["Old Kill"].type, "TANK", "Kill, from before the Tank / CC split")
    t.ok(zone.names["Sheep Me"].type == "CC" and zone.names["Sheep Me"].class == "MAGE" and zone.names["Sheep Me"].prio == nil, "CC and its class stay")
    t.eq(zone.names["Leave Me"].type, "IGNORE", "so does Ignore")
    t.ok(MK.db.bossPrioRaised == nil and MK.db.bossPrioRound == nil and MK.db.rolePrioRaised == nil, "notes of the old raises gone")
    t.ok(said(sim, "5 mob(s) are back on auto, and 3 old entries by body are gone"), "said once in chat")

    ------------------------------------------------------------------ a healer, once saved as 5: the plan before and after
    sim.units.nameplate1 = { name = "x", friendly = false, level = 53, tier = "elite", power = "MANA", model = 1 }
    sim.units.nameplate2 = { name = "x", friendly = false, level = 53, tier = "elite", power = "MANA", model = 2 }
    sim.restricted = true
    for i = 1, 2 do sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i) end
    sim:Advance(1)
    MK.Plates.records.nameplate2.learnedName = OFFICER
    MK.Planner:Rebuild()
    t.eq(MK.Planner.plan.killOrder[1], "nameplate2", "targeting the Officer makes it the skull")
    t.eq(MK.Planner.plan.entries[1].prio, 1, "a healer's priority")
    MK.MobDB:SetPrio(e, 6)
    MK.Planner:Rebuild()
    t.eq(MK.Planner.plan.killOrder[1], "nameplate1", "your own number still beats the rules")

    ------------------------------------------------------------------ once only
    local sim2, MK2 = load(sim.env.BulwarkDB)
    t.eq(MK2.db.mobs["Blackrock Depths"].names[OFFICER].prio, 6, "what you set after it stays")
    t.ok(not said(sim2, "back on auto"), "not said again")
    local fresh = load(nil)
    t.ok(not said(fresh, "back on auto") and fresh.env.BulwarkDB.marking.autoPrio, "a new install: nothing to say")

    ------------------------------------------------------------------ auto on the Mobs page
    local auto = MK2.MobDB.AutoPrio
    t.eq(auto("Blackrock Depths", OFFICER), 1, "healer")
    t.eq(auto("Blackrock Depths", "Emperor Dagran Thaurissan"), 1, "boss")
    t.eq(auto("Blackrock Depths", "Anvilrage Footman"), 4, "elite melee")
    t.eq(auto("Blackrock Depths", "Nobody"), nil, "unknown mob")
    t.eq(auto("Elwynn Forest", "Kobold Miner"), nil, "outside dungeons")
    t.ok(not MK2.MobDB.IsTuned({ type = "TANK", levels = { 1, 2 } }) and MK2.MobDB.IsTuned({ type = "TANK", prio = 4 })
        and MK2.MobDB.IsTuned({ type = "IGNORE" }), "what counts as yours")

    local page, row = H.page(sim2, "mobs"), nil
    for i, r in ipairs(page.rows) do if r.label:GetText() == OFFICER then row = page.rows[i] end end
    t.ok(row, "listed")
    t.eq(row.levels:GetText(), "52-54", "with its levels")
    t.eq(row.prio:GetLabel(), "6", "your number")
    row.prio:Click("RightButton")
    t.eq(row.prio:GetLabel(), "auto (1)", "right-click: auto, and what that gives")
    row.prio:Click()
    local list = sim2.env.Bulwark_DropdownList
    for _, r in ipairs(list.rows) do if r:IsShown() and r.option.key == 3 then r:Click() break end end
    t.eq(MK2.db.mobs["Blackrock Depths"].names[OFFICER].prio, 3, "picked from the list")
    row.prio:Click()
    for _, r in ipairs(list.rows) do if r:IsShown() and r.option.key == 0 then r:Click() break end end
    t.eq(MK2.db.mobs["Blackrock Depths"].names[OFFICER].prio, nil, "auto from the list")
    sim2:Slash("/bwk mark status")
    t.ok(said(sim2, "mobs known here: 5 (2 with your own settings)"), "status counts yours")
    t.eq(#sim.errors + #sim2.errors, 0, "no Lua errors")
end

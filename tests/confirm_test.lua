-- Deleting saved data asks first (Kit.Confirm): Mobs page X, Team page Reset, Settings > recorded errors. The enchant list and
-- the commands are checked in their own tests.
local H = require("mark_helpers")

return function(_, t)
    local sim = t.fresh(function(s) H.install(s) end)
    local env, NS = sim.env, sim.env.Bulwark
    local MK, Kit = NS.Marking, NS.Kit
    local function box() return env.Bulwark_Confirm end
    t.eq(box(), nil, "built on first use")

    ------------------------------------------------------------------ the X on a mob
    MK.db.mobs["Blackrock Depths"] = { names = { ["Anvilrage Footman"] = { choice = "LAST", levels = { 52, 52 } }, ["Anvilrage Medic"] = {} } }
    local names = MK.db.mobs["Blackrock Depths"].names
    local page = H.page(sim, "mobs")
    page.rows[1].delete:Click()
    t.ok(box():IsShown() and names["Anvilrage Footman"], "asks, nothing deleted yet")
    t.ok(box().text:GetText():find("Anvilrage Footman", 1, true) and box().text:GetText():find("Blackrock Depths", 1, true), "says which mob and where")
    box().no:Click()
    t.ok(not box():IsShown() and names["Anvilrage Footman"].choice == "LAST", "Cancel keeps it")
    page.rows[1].delete:Click()
    page.rows[2].delete:Click()
    t.ok(box().text:GetText():find("Anvilrage Medic", 1, true), "another X: asks about that one")
    names["Aaa New Mob"] = {}
    page:refresh()              -- the rows moved meanwhile
    box().yes:Click()
    t.ok(not names["Anvilrage Medic"] and names["Anvilrage Footman"] and names["Aaa New Mob"], "deletes the mob it named")
    t.ok(not box():IsShown(), "and closes")
    local seen = false
    for _, f in ipairs(env.UISpecialFrames) do if f == "Bulwark_Confirm" then seen = true end end
    t.ok(seen, "Esc closes it")

    -- Leaving the page or closing the window = Cancel.
    page.rows[1].delete:Click()
    H.page(sim, "team")
    t.ok(not box():IsShown() and names["Aaa New Mob"], "another page cancels")
    H.page(sim, "mobs")
    page.rows[1].delete:Click()
    NS.Window:GetFrame():Hide()
    t.ok(not box():IsShown() and names["Aaa New Mob"], "closing the window cancels")
    box().yes:Click()
    t.ok(names["Aaa New Mob"], "a cancelled question can't be answered later")

    ------------------------------------------------------------------ Team page: Reset
    local team = H.page(sim, "team")
    MK.Team:SetPlayer(1, "Tankard Stoneforge")
    team.reset:Click()
    t.eq(MK.Team:Rows()[1].player, "Tankard Stoneforge", "Reset asks first")
    box().yes:Click()
    t.eq(MK.Team:Rows()[1].player, nil, "then resets")

    ------------------------------------------------------------------ Settings: recorded errors
    NS.db.errors[1] = { msg = "x", count = 1, time = 0 }
    NS:ClearErrors()
    t.eq(#NS.db.errors, 1, "errors: asks first")
    box().no:Click()
    t.eq(#NS.db.errors, 1, "Cancel keeps them")
    local redrawn = false
    NS:ClearErrors(function() redrawn = true end)
    box().yes:Click()
    t.ok(#NS.db.errors == 0 and redrawn, "cleared, and the page redraws")
    NS:ClearErrors()
    t.ok(not box():IsShown(), "nothing to clear: no question")
    t.ok(Kit.Confirm ~= nil and #sim.errors == 0, "no Lua errors")
end

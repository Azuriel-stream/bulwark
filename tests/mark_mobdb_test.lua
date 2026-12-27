-- Mob database: names learned in dungeons, one choice per mob, delete, settings from before the one choice, the Mobs page.
local H = require("mark_helpers")

return function(_, t)
    local where = { "Ragefire Chasm", true }
    local function world(db)
        return t.fresh(function(s)
            H.install(s)
            s.env.GetRealZoneText = function() return where[1] end
            s.env.IsInInstance = function() return where[2], where[2] and "party" or "none" end
            s.env.GetInstanceInfo = function()
                if where[2] then return where[1], "party", 1, "Normal", 5, 0, false, 389, 5, nil, false end
                return "Kalimdor", "none", 0, "", 0, 0, false, 1, 0, nil, false
            end
            s.env.BulwarkDB = db
        end)
    end
    local sim = world()
    sim:Advance(1)
    local MK = sim.env.Bulwark.Marking
    local MobDB = MK.MobDB

    -- A name learned in a dungeon: on auto; your choice stays when it's learned again.
    local e = MobDB:AdoptName("Ragefire Shaman", 13)
    local zone = MK.db.mobs["Ragefire Chasm"]
    t.ok(e and zone.names["Ragefire Shaman"] == e and e.choice == nil and e.levels[1] == 13, "saved, on auto")
    MobDB:SetChoice(e, "CC")
    t.eq(MobDB:AdoptName("Ragefire Shaman", 15), nil, "known already")
    t.ok(e.choice == "CC" and e.levels[2] == 15, "keeps your choice, notes the level")

    -- Rows A-Z, delete.
    MobDB:AdoptName("Ragefire Trogg", 14)
    local rows = MobDB:Entries("Ragefire Chasm")
    t.ok(#rows == 2 and rows[1].label == "Ragefire Shaman" and rows[2].label == "Ragefire Trogg", "A-Z")
    MobDB:Delete("Ragefire Chasm", "Ragefire Trogg")
    t.eq(#MobDB:Entries("Ragefire Chasm"), 1, "deleted")

    -- Mobs page: pages 10 rows at a time, one button per mob.
    for i = 1, 11 do zone.names[string.format("Mob %02d", i)] = {} end
    zone.names["Taragaman the Hungerer"] = {}
    local panel = H.page(sim, "mobs")
    t.eq(panel.zone, "Ragefire Chasm", "opens on the dungeon you're in")
    t.eq(panel.pageText:GetText(), "Page 1/2", "13 entries -> 2 pages")
    t.eq(panel.rows[1].choice:GetLabel(), "Auto", "auto")
    panel.nextPage:Click()
    t.eq(panel.pageText:GetText(), "Page 2/2", "next page")
    t.ok(panel.rows[3]:IsShown() and not panel.rows[4]:IsShown(), "page 2 shows the last 3 entries")
    t.eq(panel.rows[2].choice:GetLabel(), "CC", "your choice")
    t.eq(panel.rows[3].choice:GetLabel(), "Auto (boss)", "a boss says so")
    local list
    local function pick(key)
        panel.rows[2].choice:Click()
        list = sim.env.Bulwark_DropdownList
        for _, r in ipairs(list.rows) do if r:IsShown() and r.option.key == key then r:Click() return true end end
    end
    for _, c in ipairs({ { "FIRST", "Kill first" }, { "LAST", "Kill last" }, { "CC", "CC" }, { "IGNORE", "Ignore" } }) do
        t.ok(pick(c[1]), c[1] .. " in the list")
        t.ok(e.choice == c[1] and panel.rows[2].choice:GetLabel() == c[2], c[2] .. " picked and shown")
    end
    sim:Slash("/bwk mark status")
    t.contains(sim.output, "mobs known here: 13 %(1 with your own settings%)", "status counts yours")
    pick("AUTO")
    t.eq(e.choice, nil, "auto from the list")
    pick("FIRST")
    panel.rows[2].choice:Click("RightButton")
    t.ok(e.choice == nil and panel.rows[2].choice:GetLabel() == "Auto", "right-click: auto")

    -- The page follows you until you pick a zone; the open world isn't offered.
    MK.db.mobs["Alcaz Prison"] = { names = { Guard = {} } }
    where[1], where[2] = "Durotar", false
    sim:Fire("PLAYER_ENTERING_WORLD")
    sim:Advance(2)
    panel:refresh()
    t.eq(panel.zone, "Alcaz Prison", "outside: the first dungeon, not an empty Durotar")
    where[1], where[2] = "Ragefire Chasm", true
    sim:Fire("PLAYER_ENTERING_WORLD")
    sim:Advance(2)
    panel:refresh()
    t.eq(panel.zone, "Ragefire Chasm", "inside again: this dungeon")
    panel.prevZone:Click()
    panel:refresh()
    t.eq(panel.zone, "Alcaz Prison", "the one you picked stays")
    t.eq(#sim.errors, 0, "no Lua errors")

    -- Nothing saved at all, outside.
    where[1], where[2] = "Durotar", false
    local empty = world()
    empty:Advance(1)
    local page = H.page(empty, "mobs")
    t.ok(page.empty:IsShown() and not page.rows[1]:IsShown(), "says that dungeons fill it")
    t.eq(#empty.errors, 0, "no Lua errors")

    -- Settings from before the one choice.
    local old = world({ marking = { autoPrio = true, mobs = { Old = { names = {
        A = { type = "TANK", prio = 1, icon = 8, levels = { 5, 6 } }, B = { type = "TANK", prio = 4 }, C = { type = "TANK", prio = 5 },
        D = { type = "TANK", prio = 6 }, E = { type = "CC", prio = 2, class = "MAGE" }, F = { type = "IGNORE", prio = 1 },
        G = { type = "TANK", icon = 3 }, H = { type = "TANK", levels = { 7, 7 } }, I = { choice = "LAST" },
    } } } } })
    local function check(s, msg)
        local names, got = s.env.Bulwark.Marking.db.mobs.Old.names, {}
        for name in ("ABCDEFGHI"):gmatch(".") do
            local x = names[name]
            got[#got + 1] = x.choice or "-"
            t.ok(x.type == nil and x.prio == nil and x.icon == nil and x.class == nil, name .. ": old fields gone " .. msg)
        end
        t.eq(table.concat(got, " "), "FIRST FIRST - LAST CC IGNORE - - LAST", "converted " .. msg)
        t.ok(names.A.levels[2] == 6 and names.H.levels[1] == 7, "levels kept " .. msg)
    end
    check(old, "once")
    check(world(old.env.BulwarkDB), "and stays after a reload")
end

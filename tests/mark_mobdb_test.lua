-- Mob database: learning by real name only, edits, delete, forget, the Mobs page's paging.
local H = require("mark_helpers")

return function(_, t)
    local sim = t.fresh(function(s)
        H.install(s)
        -- Units flagged secretName behave like mobs inside an instance (name hidden).
        local realName = s.env.UnitName
        s.env.UnitName = function(u)
            local x = s.units[u]
            if x and x.secretName then return nil end
            return realName(u)
        end
    end)
    local MK = sim.env.Bulwark.Marking
    local MobDB = MK.MobDB
    local function said(text)
        for _, line in ipairs(sim.output) do if tostring(line):find(text, 1, true) then return true end end
        return false
    end

    -- Open world: the name is readable.
    sim.units.target.tier = "normal"
    local e, label = MobDB:Learn("target")
    t.eq(label, "Defias Pillager", "learned by name")
    t.ok(e.type == "TANK" and e.prio == nil, "Tank, on auto")
    local zone = MK.db.mobs[MK.Plates.zone]
    t.ok(zone.names["Defias Pillager"] == e, "saved")
    MobDB:SetPrio(e, 2)
    t.eq(MobDB:Learn("target").prio, 2, "learning it again keeps your settings")

    -- Name hidden and not learned yet: nothing saved, and the reason is said. Never the target instead of the hovered mob.
    sim.units.nameplate1 = { name = "x", secretName = true, guid = "Creature-0-1-0-1-11319-0000000002", friendly = false,
                             level = 13, tier = "elite", power = "MANA" }
    sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    sim:Advance(1)
    local saved, _, nameless = MobDB:Learn("nameplate1")
    t.ok(saved == nil and nameless, "no name, no entry")
    sim.units.mouseover = sim.units.nameplate1
    sim:Slash("/bwk mark learn 9")
    t.ok(said("doesn't know this mob's name yet"), "says why")
    t.eq(e.prio, 2, "the target isn't taught instead")
    -- Once its name is learned (Learn.lua) it's saved under it; not a name heard while drunk.
    local rec = MK.Plates.records.nameplate1
    rec.learnedName, rec.learnedUnsure = "Ragefire Shaman", true
    t.eq(MobDB:Learn("nameplate1"), nil, "a slurred name isn't saved")
    rec.learnedUnsure = nil
    sim:Slash("/bwk mark learn cc")
    local e2 = zone.names["Ragefire Shaman"]
    t.ok(e2 and e2.type == "CC" and e2.levels[1] == 13, "saved under its learned name")
    sim:Slash("/bwk mark forget")
    t.eq(zone.names["Ragefire Shaman"], nil, "forgotten by it too")
    sim.units.mouseover = nil

    -- Edits.
    e2 = MobDB:Learn("nameplate1")
    MobDB:CycleType(e2)
    t.eq(e2.type, "CC", "Tank -> CC")
    t.eq(table.concat(MobDB.CC_CLASSES, ","), "MAGE,ROGUE,WARLOCK,HUNTER,PRIEST,DRUID", "CC classes (no Shaman: no CC on Forever)")
    MobDB:SetClass(e2, "DRUID")
    t.eq(e2.class, "DRUID", "class set")
    MobDB:SetClass(e2, nil)
    t.eq(e2.class, nil, "back to any")
    MobDB:CycleType(e2)
    MobDB:CycleType(e2)
    t.ok(e2.type == "TANK" and e2.prio == nil, "Ignore -> Tank, still on auto")
    MobDB:SetIcon(e2, 7)
    t.eq(e2.icon, 7, "fixed icon set")
    MobDB:ClearIcon(e2)
    t.eq(e2.icon, nil, "back to auto")

    -- Delete; rows A-Z.
    local rows = MobDB:Entries(MK.Plates.zone)
    t.ok(#rows == 2 and rows[1].label == "Defias Pillager" and rows[2].label == "Ragefire Shaman", "A-Z")
    MobDB:Delete(MK.Plates.zone, "Ragefire Shaman")
    t.eq(#MobDB:Entries(MK.Plates.zone), 1, "deleted")

    -- Mobs page: pages 10 rows at a time.
    for i = 1, 12 do zone.names[string.format("Mob %02d", i)] = { type = "TANK" } end
    local panel = H.page(sim, "mobs")
    t.ok(panel.frame:IsShown(), "page shown")
    t.eq(panel.pageText:GetText(), "Page 1/2", "13 entries -> 2 pages")
    t.eq(panel.rows[1].prio:GetLabel(), "2", "your priority")
    t.eq(panel.rows[2].prio:GetLabel(), "auto", "auto, no data to say more")
    panel.nextPage:Click()
    t.eq(panel.pageText:GetText(), "Page 2/2", "next page")
    t.ok(panel.rows[3]:IsShown() and not panel.rows[4]:IsShown(), "page 2 shows the last 3 entries")
    t.eq(#sim.errors, 0, "no Lua errors")
end

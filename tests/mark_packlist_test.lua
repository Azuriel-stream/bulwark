-- Pack list (PackList.lua, experimental option): your choices in the plan, the clickable rows, secret names.
local H = require("mark_helpers")

return function(_, t)
    -- 1. Pure: choices in Planner.Build.
    local pure = t.fresh(function(s) H.install(s) end).env.Bulwark.Marking
    local Build = pure.Planner.Build
    local officer = H.rec("nameplate1", { name = "Officer", power = "MANA", ctype = "Humanoid" })
    local soldier = H.rec("nameplate2", { name = "Soldier", ctype = "Humanoid" })
    local footman = H.rec("nameplate3", { name = "Footman", ctype = "Humanoid" })
    local function plan(choices, o)
        o = o or {}
        local p = Build({ officer, soldier, footman }, nil, { ladder = o.ladder or { 8, 7 }, choices = choices, reserved = o.reserved,
            ccSlots = o.cc and { { mark = 5, class = "MAGE", race = "Human", alive = true } } or nil })
        local by = {}
        for _, e in ipairs(p.entries) do
            t.eq(by[e.rec.name], nil, "one mark per mob")
            by[e.rec.name] = e.icon
        end
        return by, p
    end
    local by, p = plan(nil)
    t.eq(by.Officer, 8, "no choices: Bulwark's plan")
    t.eq(by.Soldier, 7, "second mark")
    t.eq(#p.pack, 3, "every planned mob is listed, also without a mark")
    by, p = plan({ [officer] = false, [footman] = 8 })
    t.eq(by.Footman, 8, "chosen skull")
    t.eq(by.Officer, nil, "chosen: no mark")
    t.eq(by.Soldier, 7, "the third mob keeps its mark")
    t.eq(#p.overflow, 1, "the mob without a mark isn't dropped silently")
    t.eq(p.killOrder[1], "nameplate2", "kill order follows priority ...")
    t.eq(#p.killOrder, 2, "... and holds the chosen mark")
    by = plan({ [footman] = 8 }, { reserved = { [8] = true } })
    t.ok(by.Footman ~= 8, "a mark some mob already wears is never given out")
    by = plan(nil, { cc = true })
    t.eq(by.Officer, 5, "the caster is sheeped")
    by, p = plan({ [officer] = false, [soldier] = 5 }, { cc = true })
    t.eq(by.Soldier, 5, "chosen for the sheep")
    t.eq(by.Officer, nil, "no mark, also not from the free CC pass")
    t.eq(by.Footman, 8, "the rest is killed")
    for _, e in ipairs(p.entries) do
        if e.icon == 5 then t.eq(e.reason, "cc", "a chosen CC mark counts as CC") end
    end
    by = plan({ [officer] = false }, { cc = true })
    t.ok(by.Soldier ~= 5 or by.Footman ~= 5, "one mob is always left to kill")

    -- 2. Off by default: nothing on screen, nothing changes.
    local function dungeon(extra)
        return t.fresh(function(s)
            H.install(s)
            H.pack(s)
            s.env.IsInInstance = function() return true, "party" end
            local plain = s.env.UnitName
            s.env.UnitName = function(u)
                if type(u) == "string" and u:find("^nameplate") and s.units[u] then return s.env.secretwrap(s.units[u].name) end
                return plain(u)
            end
            if extra then extra(s) end
        end)
    end
    local sim = dungeon()
    local env, MK = sim.env, sim.env.Bulwark.Marking
    local PackList = MK.PackList
    sim:Advance(1)
    t.eq(MK:Get("packList"), false, "off by default")
    t.ok(not env.Bulwark_PackList, "no list while off")

    -- 3. Switched on from the Options page.
    local box = H.page(sim, "options").boxes.packList
    box:Click()
    sim:Advance(1)
    sim:Slash("/bwk")
    t.eq(MK:Get("packList"), true, "the checkbox switches it on")
    local list = env.Bulwark_PackList
    t.ok(list and list:IsShown(), "list shown for the pack")
    local function row(i) return list.rows[i] end
    local function marker(token)
        for i = 1, 8 do
            local b = env["BWK_Mark" .. i]
            if b:GetAttribute("action") ~= "none" and b:GetAttribute("unit") == token then return b:GetAttribute("marker") end
        end
    end
    t.ok(row(3):IsShown() and not row(4):IsShown(), "three rows")
    t.eq(row(1).name._text, "Ragefire Shaman", "the real name is shown ...")
    t.ok(env.issecretvalue(row(1).name:GetText()), "... though it's secret to Bulwark")
    t.eq(row(1).info:GetText(), "caster", "what Bulwark takes it for")
    t.ok(not list.reset:IsShown(), "nothing to reset yet")
    t.eq(marker("nameplate2"), 8, "the caster gets skull")

    -- 4. Swap by clicking two rows; the pack key follows. Same row twice = nothing.
    row(1):Click("LeftButton")
    t.ok(row(1).picked:IsShown(), "first click is highlighted")
    row(1):Click("LeftButton")
    t.ok(not row(1).picked:IsShown(), "second click on it lets go")
    row(1):Click("LeftButton")
    row(2):Click("LeftButton")
    sim:Advance(1)
    t.eq(marker("nameplate2"), 7, "swapped: the caster has cross")
    t.eq(marker("nameplate1"), 8, "swapped: the first trogg has skull")
    t.eq(marker("nameplate3"), 6, "the third mob isn't touched")
    t.ok(row(1).star:IsShown() and row(2).star:IsShown() and not row(3).star:IsShown(), "the changed rows are starred")
    t.ok(list.reset:IsShown(), "Reset offered")

    -- 5. Right-click menu.
    local function menu(i, key)
        row(i):Click("RightButton")
        local L = env.Bulwark_DropdownList
        t.ok(L:IsShown(), "menu open")
        for _, r in ipairs(L.rows) do
            if r:IsShown() and r.option.key == key then r:Click() sim:Advance(1) return end
        end
        t.ok(false, "menu entry " .. tostring(key))
    end
    menu(1, "none")
    t.eq(marker("nameplate1"), nil, "no mark")
    t.eq(row(3).name._text, "Ragefire Trogg", "listed last")
    t.ok(not row(3).icon:IsShown(), "without an icon")
    local out = #sim.output
    sim:Slash("/bwk mark plan")
    local why = ""
    for i = out + 1, #sim.output do why = why .. tostring(sim.output[i]) end
    t.ok(why:find("you chose no mark for it", 1, true), "/bwk mark plan says why")
    menu(3, 7)
    t.eq(marker("nameplate1"), 7, "a mark another mob had ...")
    t.eq(marker("nameplate2"), nil, "... is swapped, not doubled")
    menu(3, "auto")
    t.ok(marker("nameplate2") ~= nil, "automatic: Bulwark decides again")
    list.reset:Click()
    sim:Advance(1)
    t.eq(marker("nameplate2"), 8, "Reset: Bulwark's plan")
    t.ok(not row(1).star:IsShown() and not list.reset:IsShown(), "no stars, no Reset")

    -- 6. A choice goes with the nameplate, and never lands on the next mob using that token.
    PackList:Choose(MK.Plates.records.nameplate1, "none")
    sim:Advance(1)
    t.eq(marker("nameplate1"), nil, "chosen")
    sim:Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
    sim:Advance(1)
    t.ok(marker("nameplate1") ~= nil, "a new nameplate starts fresh")

    -- 7. A mark switched off in the HUD: the choice waits and comes back.
    PackList:Choose(MK.Plates.records.nameplate3, 8)
    sim:Advance(1)
    t.eq(marker("nameplate3"), 8, "chosen skull")
    MK.Team:ToggleOff(1)
    sim:Advance(1)
    t.ok(marker("nameplate3") ~= 8, "skull off: not used")
    MK.Team:ToggleOff(1)
    sim:Advance(1)
    t.eq(marker("nameplate3"), 8, "back on: your choice again")

    -- The newest choice wins, also over a mob that was out of range when you made it.
    PackList:Reset()
    PackList:Choose(MK.Plates.records.nameplate1, 8)
    sim.units.nameplate1.far = true
    sim:Advance(1)
    PackList:Choose(MK.Plates.records.nameplate3, 8)
    sim.units.nameplate1.far = nil
    sim:Advance(1)
    t.eq(marker("nameplate3"), 8, "the later choice keeps skull")
    t.ok(marker("nameplate1") ~= 8, "the earlier one gave it up")

    -- 8. Every mob without a mark: the list stays, so it can be undone. After the pack key it goes.
    for _, token in ipairs({ "nameplate1", "nameplate2", "nameplate3" }) do PackList:Choose(MK.Plates.records[token], "none") end
    sim:Advance(1)
    t.eq(#MK.Planner.plan.entries, 0, "no marks planned")
    t.ok(list:IsShown(), "still there to undo")
    PackList:Reset()
    PackList:Choose(MK.Plates.records.nameplate3, "none")
    sim:Advance(1)
    sim.units.nameplate1.raidTarget, sim.units.nameplate2.raidTarget = 8, 7
    sim:Fire("RAID_TARGET_UPDATE")
    sim:Advance(1)
    t.ok(not list:IsShown(), "marked: the list goes")
    sim.units.nameplate1.raidTarget, sim.units.nameplate2.raidTarget = nil, nil
    sim:Fire("RAID_TARGET_UPDATE")
    sim:Advance(1)
    t.ok(list:IsShown(), "marks cleared: it's back")

    -- 9. Combat: gone with its menu, nothing can be changed; back after.
    row(1):Click("RightButton")
    sim:EnterCombat()
    sim:Fire("PLAYER_REGEN_DISABLED")
    t.ok(not list:IsShown(), "hidden in combat")
    t.ok(not env.Bulwark_DropdownList:IsShown(), "its menu too")
    t.eq(PackList:Choose(MK.Plates.records.nameplate1, 8), false, "no changes in combat")
    sim:LeaveCombat()
    sim:Fire("PLAYER_REGEN_ENABLED")
    sim:Advance(1)
    t.ok(list:IsShown(), "back after combat")

    -- 10. Hover lights up the nameplate; it goes with the plate.
    row(1):GetScript("OnEnter")(row(1))
    t.ok(env.Bulwark_PackListGlow:IsShown(), "nameplate lit")
    row(1):GetScript("OnLeave")(row(1))
    t.ok(not env.Bulwark_PackListGlow:IsShown(), "and off again")

    -- 11. Switched off: choices forgotten, plan automatic.
    H.page(sim, "options").boxes.packList:Click()
    sim:Advance(1)
    t.ok(not list:IsShown(), "option off: no list")
    t.ok(marker("nameplate3") ~= nil, "option off: choices forgotten")
    t.eq(next(env.BulwarkDB.marking.mobs["Test Zone"] and env.BulwarkDB.marking.mobs["Test Zone"].names or {}), nil, "nothing saved by name")

    -- 12. CC legality: sheep on an elemental is refused with a reason, on a humanoid it swaps.
    local cc = dungeon(function(s)
        s.units.nameplate2.ctype, s.units.nameplate3.ctype = "Humanoid", "Elemental"
        s.env.BulwarkDB = { marking = { packList = true } }
    end)
    MK = cc.env.Bulwark.Marking
    MK.Team.GetCCSlots = function() return { { mark = 5, class = "MAGE", race = "Human", alive = true } } end
    for _, r in ipairs(MK.Team:Rows()) do if r.icon == 5 then r.role = "CC" end end
    MK.Plates.Changed()
    cc:Advance(1)
    local recs = MK.Plates.records
    local function iconOf(token)
        for _, e in ipairs(MK.Planner.plan.entries) do if e.rec.token == token then return e.icon end end
    end
    t.eq(iconOf("nameplate2"), 5, "the caster is sheeped")
    local n = #cc.output
    t.eq(MK.PackList:Swap(recs.nameplate2, recs.nameplate3), false, "sheep on an elemental refused")
    t.ok(tostring(cc.output[#cc.output]):find("doesn't work on this mob (Elemental)", 1, true) and #cc.output > n, "with the reason")
    t.eq(MK.PackList:Swap(recs.nameplate2, recs.nameplate1), true, "a humanoid is fine")
    cc:Advance(1)
    t.eq(iconOf("nameplate1"), 5, "sheep moved")
    t.ok(iconOf("nameplate2") == 8 or iconOf("nameplate2") == 7, "the caster is killed instead")

    -- 13. Open world: only for a pack you selected.
    local world = t.fresh(function(s)
        H.install(s)
        H.pack(s)
        s.env.BulwarkDB = { marking = { packList = true } }
    end)
    world:Advance(1)
    t.ok(not (world.env.Bulwark_PackList and world.env.Bulwark_PackList:IsShown()), "open world: not for every mob you pass")
    world.env.Bulwark.Marking.Plates:Select("nameplate1")
    world.env.Bulwark.Marking.Plates:Select("nameplate2")
    world:Advance(1)
    t.ok(world.env.Bulwark_PackList:IsShown(), "shown for a Shift-hover selection")
    t.eq(world.env.Bulwark_PackList.rows[1].name:GetText(), "Ragefire Shaman", "plain names work too")
end

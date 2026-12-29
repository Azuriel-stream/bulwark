-- Zone lists of Briefing and Mobs: raids first, then dungeons, each under a heading that folds on a click (user, 2026-12-29).
local H = require("mark_helpers")
local RFC, BARROW = 389, 3052

return function(_, t)
    local sim = t.fresh(function(s)
        H.install(s)
        s.env.IsInInstance = function() return true, "party" end
        s.env.BulwarkDB = { marking = { autoPrio = true, briefing = { overrides = {} } } }   -- saved before the headings existed
        s.env.GetInstanceInfo = function() return "Ragefire Chasm", "party", 1, "Normal", 5, 0, false, RFC, 5, nil, false end
    end)
    local env = sim.env
    local MK, Kit = env.Bulwark.Marking, env.Bulwark.Kit
    local page = H.page(sim, "briefing")
    local list
    local function open() page.zoneDrop:Click(); list = env.Bulwark_DropdownList end
    local function scroll(delta) list:GetScript("OnMouseWheel")(list, delta) end
    local function row(label)
        for _, r in ipairs(list.rows) do
            if r:IsShown() and r.text:GetText() == label then return r end
        end
    end
    -- Every label of the list, top to bottom
    local function labels()
        local out, seen = {}, {}
        for _ = 1, 20 do scroll(1) end
        for _ = 1, 20 do
            for _, r in ipairs(list.rows) do
                if r:IsShown() and not seen[r.option] then seen[r.option] = true; out[#out + 1] = r.text:GetText() end
            end
            scroll(-1)
        end
        for _ = 1, 20 do scroll(1) end
        return out
    end
    local function at(all, label) for i, l in ipairs(all) do if l == label then return i end end end

    -- 1. Order: Raids, its raids by name, Dungeons, its dungeons; nothing lost.
    open()
    t.ok(row("Raids"), "opens at the top although a dungeon is selected")
    local all = labels()
    local dungeons = at(all, "Dungeons")
    t.eq(at(all, "Raids"), 1, "raids first")
    t.ok(at(all, "The Barrow Deeps") < dungeons and at(all, "Molten Core") < dungeons, "raids above the Dungeons heading")
    t.ok(at(all, "Deadmines") > dungeons and at(all, "Blackrock Spire") > dungeons, "dungeons below it")
    for i = 3, #all do
        if i ~= dungeons and i ~= dungeons + 1 then t.ok(all[i - 1] < all[i], "by name: " .. all[i - 1] .. ", " .. all[i]) end
    end
    local n = 0
    for _ in pairs(MK.MobAbilityInstances) do n = n + 1 end
    t.eq(#all, n + 2, "every zone listed once, plus two headings")
    for id in pairs(MK.MobAbilityInstances) do
        local pos
        for i, l in ipairs(all) do if l:find(MK.MobAbilityInstances[id], 1, true) == 1 then pos = i end end
        t.ok(pos and (MK.RaidInstances[id] == true) == (pos < dungeons), "right group: " .. id)
    end

    -- 2. A click folds, the list stays open; a second click brings the raids back.
    row("Raids"):Click()
    t.ok(Kit.IsListOpen(page.zoneDrop), "folding keeps the list open")
    t.eq(page.instance, RFC, "folding picks nothing")
    t.ok(not row("Molten Core"), "raids folded away")
    t.eq(row("Dungeons") and list.rows[2].text:GetText(), "Dungeons", "Dungeons moves up")
    t.ok(row("Raids").chevron:IsShown() and row("Raids").chevron.folded, "chevron points right when folded")
    t.ok(row("Raids").band:IsShown() and not row("Raids").icon:IsShown(), "our own heading, no Blizzard button")
    row("Raids"):Click()
    t.ok(row("Molten Core"), "raids back")
    t.ok(row("Raids").chevron:IsShown() and not row("Raids").chevron.folded, "chevron points down when open")
    t.ok(not row("Molten Core").chevron:IsShown() and not row("Molten Core").band:IsShown(), "a zone has no chevron or band")

    -- 3. Both folded, from a scrolled position: two rows, no scroll bar.
    scroll(-1)
    row("Dungeons"):Click()
    for _ = 1, 5 do scroll(1) end
    row("Raids"):Click()
    local shown = 0
    for _, r in ipairs(list.rows) do if r:IsShown() then shown = shown + 1 end end
    t.eq(shown, 2, "only the headings left")
    t.ok(not list.track:IsShown(), "no scroll bar")

    -- 4. Saved: still folded the next time; the button still names a zone under a folded heading.
    page.zoneDrop:Click()
    t.ok(not Kit.IsListOpen(), "closed")
    page:refresh()
    t.contains({ page.zoneDrop:GetLabel() }, "Ragefire Chasm", "the button names the zone though its group is folded")
    t.ok(env.BulwarkDB.marking.foldedZones.raids and env.BulwarkDB.marking.foldedZones.dungeons, "saved")
    open()
    t.ok(row("Raids") and not row("Molten Core"), "still folded")

    -- 5. Picking a raid works as before; the arrows follow the list's order.
    row("Raids"):Click()
    row("The Barrow Deeps"):Click()
    t.ok(not Kit.IsListOpen(), "picking closes the list")
    t.eq(page.instance, BARROW, "page shows the raid")
    page.prevZone:Click()
    t.eq(MK.MobAbilityInstances[page.instance], "Ruins of Ahn'Qiraj", "< goes to the raid above it")

    -- 6. Marking > Mobs: the same list, for the zones with saved mobs. A raid is known by its map or its name, anything unknown is a dungeon.
    MK.db.mobs["Zul'Farrak"] = { names = { ["A"] = {} }, instanceID = 209 }
    MK.db.mobs["The Barrow Deeps"] = { names = { ["B"] = {}, ["C"] = {} } }
    MK.db.mobs["Old Name"] = { names = { ["D"] = {} }, instanceID = 409 }
    MK.db.mobs["The Cave"] = { names = { ["E"] = {} } }
    page = H.page(sim, "mobs")
    open()
    t.ok(row("Dungeons").chevron.folded, "folded on Briefing: folded here")
    row("Dungeons"):Click()
    all = labels()
    t.eq(#all, #MK.MobDB:Zones(MK.Plates.zone) + 2, "every zone once, plus two headings")
    t.eq(table.concat(all, " / "):gsub(" / Dungeons.*", ""), "Raids / Old Name (1) / The Barrow Deeps (2)", "raids first, by name")
    t.ok(at(all, "The Cave (1)") > at(all, "Dungeons") and at(all, "Zul'Farrak (1)") > at(all, "Dungeons"), "dungeons below")
    t.ok(row("Raids").chevron:IsShown() and row("Raids").band:IsShown(), "same look")
    row("Raids"):Click()
    t.ok(Kit.IsListOpen(page.zoneDrop) and not row("Old Name (1)"), "folds here too")
    page.zoneDrop:Click()
    H.page(sim, "briefing").zoneDrop:Click()
    t.ok(row("Raids").chevron.folded, "and is folded on Briefing as well")
    row("Raids"):Click()
    page = H.page(sim, "mobs")
    open()
    row("The Barrow Deeps (2)"):Click()
    t.eq(page.zone, "The Barrow Deeps", "picking a zone works")
    page.prevZone:Click()
    t.eq(page.zone, "Old Name", "< follows the list's order")

    -- 7. The rows are shared: a list without folding headings shows nothing of them.
    page.rows[1].choice:Click()
    t.ok(Kit.IsListOpen(page.rows[1].choice), "a plain list opens")
    for _, r in ipairs(list.rows) do
        if r:IsShown() then t.ok(not r.band:IsShown() and not r.rule:IsShown() and not r.chevron:IsShown(), "plain row: " .. r.text:GetText()) end
    end
    t.eq(#sim.errors, 0, "no Lua errors")
end

-- Pure planner: knowledge layering (your choice by name > rules), ladder, reserved icons, CC pass.
local H = require("mark_helpers")

return function(sim, t)
    local P = sim.env.Bulwark.Marking.Planner
    local LADDER = { 8, 7, 6, 5, 4, 3, 2, 1 }
    local function icons(plan)
        local by = {}
        for _, e in ipairs(plan.entries) do by[e.rec.token] = e.icon end
        return by
    end

    -- Rules only (instance: names secret): the mana user is killed first, then plate order: the level doesn't count.
    local melee14 = H.rec("nameplate1", { level = 16 })
    local caster13 = H.rec("nameplate2", { level = 13, power = "MANA" })
    local melee15 = H.rec("nameplate3", { level = 15 })
    local plan = P.Build({ melee14, caster13, melee15 }, nil, { ladder = LADDER })
    local by = icons(plan)
    t.eq(by.nameplate2, 8, "caster gets skull by rules")
    t.eq(by.nameplate1, 7, "then the first melee, although its level is higher")
    t.eq(by.nameplate3, 6, "the other one last")
    t.eq(table.concat(plan.killOrder, ","), "nameplate2,nameplate1,nameplate3", "kill order follows priority")

    -- Selecting mobs (Shift-hover, pick key) says which ones, never in what order (user, 2026-12-27).
    melee15.pick, melee14.pick = 1, 2
    by = icons(P.Build({ melee14, melee15 }, nil, { ladder = LADDER }))
    t.eq(by.nameplate1, 8, "the one hovered later keeps skull")
    t.eq(by.nameplate3, 7, "the first hovered gets cross")
    caster13.pick = 3
    by = icons(P.Build({ melee14, caster13, melee15 }, nil, { ladder = LADDER }))
    t.eq(by.nameplate2, 8, "the caster too, hovered last")
    melee14.pick, melee15.pick, caster13.pick = nil, nil, nil

    -- Your entry for a name beats the rules, however the name is known; an entry on auto changes nothing.
    local function known(field, value)
        local r = H.rec("nameplate4", { level = 14 }); r[field] = value; return r
    end
    local zone = { names = { ["Taragaman"] = { choice = "FIRST" } } }
    for _, how in ipairs({ { "name", "Taragaman", "name" }, { "learnedName", "Taragaman", "name" }, { "dataName", "Taragaman", "body" },
                           { "guess", { name = "Taragaman" }, "pack" } }) do
        local r = known(how[1], how[2])
        plan = P.Build({ r, caster13 }, zone, { ladder = LADDER })
        t.eq(icons(plan).nameplate4, 8, how[1] .. ": your Kill first beats the caster rule")
        t.eq(plan.entries[1].source, how[3], how[1] .. ": the plan says how it's known")
    end
    local other = known("learnedName", "Somebody"); other.dataName, other.guess = "Taragaman", { name = "Taragaman" }
    t.eq(icons(P.Build({ other, caster13 }, zone, { ladder = LADDER })).nameplate4, 7, "a learned name beats what the body and the pack say")
    zone.names["Taragaman"] = {}
    plan = P.Build({ known("learnedName", "Taragaman"), caster13 }, zone, { ladder = LADDER })
    t.eq(icons(plan).nameplate2, 8, "on auto the rules decide")
    t.eq(plan.entries[2].choice, nil, "nothing of yours")
    zone.names["Taragaman"] = { choice = "LAST" }
    t.eq(icons(P.Build({ known("learnedName", "Taragaman"), melee15 }, zone, { ladder = LADDER })).nameplate4, 7, "Kill last after a melee mob on auto")

    -- Ignore, reserved icon.
    zone = { names = { A = { choice = "IGNORE" } } }
    melee14.name = "A"
    plan = P.Build({ melee14, caster13, melee15 }, zone, { ladder = LADDER, reserved = { [8] = true } })
    by = icons(plan)
    t.eq(by.nameplate1, nil, "ignored mob gets no icon")
    t.eq(by.nameplate2, 7, "reserved skull skipped")
    t.ok(plan.reserved[8], "plan carries reserved icons")
    melee14.name = nil

    -- Short ladder: overflow, then CC on a legal slot (open world: creature type known).
    local slots = { { mark = 5, class = "MAGE", alive = true } }
    local a = H.rec("nameplate1", { level = 14, power = "MANA", ctype = "Humanoid" })
    local b = H.rec("nameplate2", { level = 15, power = "MANA", ctype = "Humanoid" })
    local m = H.rec("nameplate3", { level = 14 })
    plan = P.Build({ a, b, m }, nil, { ladder = { 8 }, ccSlots = slots })
    by = icons(plan)
    t.eq(by.nameplate1, 8, "first caster killed")
    t.eq(by.nameplate2, 5, "second caster sheeped (CC worthiness 70)")
    t.eq(#plan.overflow, 1, "melee overflow")
    -- Instances: unknown creature type, not set to CC -> no CC.
    b.ctype = nil
    plan = P.Build({ a, b, m }, nil, { ladder = { 8 }, ccSlots = slots })
    by = icons(plan)
    t.eq(by.nameplate1, 5, "only the mob whose type is known is sheeped (CC first)")
    t.eq(by.nameplate2, 8, "no CC without a creature type: killed")
    t.eq(#plan.overflow, 1, "melee overflow")

    -- A mob set to CC that no CC mark fits still gets a tank mark (it dies too).
    local trogg = H.rec("nameplate1", { level = 14 })
    local shaman = H.rec("nameplate2", { level = 14, power = "MANA", name = "Ragefire Shaman" })
    zone = { names = { ["Ragefire Shaman"] = { choice = "CC" } } }
    plan = P.Build({ trogg, shaman }, zone, { ladder = { 8, 7 }, ccSlots = slots, reserved = { [5] = true } })
    by = icons(plan)
    t.eq(by.nameplate1, 8, "trogg tanked on skull")
    t.eq(by.nameplate2, 7, "CC mob whose moon is taken falls back to cross")
    t.eq(plan.entries[2].reason, "cc-fallback", "reason shown in /bwk mark plan")
    t.eq(table.concat(plan.killOrder, ","), "nameplate1,nameplate2", "fallback mob joins the kill order")
    t.eq(#plan.overflow, 0, "nothing dropped")
    by = icons(P.Build({ trogg, shaman }, zone, { ladder = { 8, 7 }, ccSlots = slots }))
    t.eq(by.nameplate2, 5, "with moon free it's sheeped as chosen")
    by = icons(P.Build({ trogg, shaman }, zone, { ladder = { 8 }, ccSlots = slots, reserved = { [5] = true } }))
    t.eq(by.nameplate2, nil, "no tank mark left either: overflow")

    -- /bwk mark plan says what you chose.
    P.plan = P.Build({ trogg, shaman }, { names = { ["Ragefire Shaman"] = { choice = "FIRST" } } }, { ladder = LADDER })
    P:Report()
    t.contains(sim.output, "Ragefire Shaman %(kill, you chose Kill first, name", "your choice in the plan")

    -- Describe without a name.
    t.eq(P.Describe(caster13), "lvl 13 elite caster", "secret-name description")
end

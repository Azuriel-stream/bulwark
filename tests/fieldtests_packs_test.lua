-- Field tests of session 82: pack recognition checked against learned names (auto), CC first (asks once).
local H = require("mark_helpers")
local BRD = 230

return function(sim, t)
    local Rules, raw = sim.env.Bulwark.Marking.Rules, {}
    for model, rows in pairs(sim.env.Bulwark.Marking.InstanceMobs[BRD]) do
        for _, v in ipairs(rows) do
            local row = Rules.ParseVariant(v)
            if row and row.name:find("^Anvilrage") then raw[row.name] = raw[row.name] or { model = model, row = row } end
        end
    end
    local pack = { "Anvilrage Medic", "Anvilrage Medic", "Anvilrage Footman", "Anvilrage Soldier", "Anvilrage Officer" }
    local function world(on)
        local s = t.fresh(function(s)
            H.install(s)
            local clock = 0
            s.env.debugprofilestop = function() clock = clock + 2 return clock end
            s.env.IsInInstance = function() return true, "party" end
            s.env.GetInstanceInfo = function() return "Blackrock Depths", "party", 1, "Normal", 5, 0, false, BRD, 5, nil, false end
            local realName = s.env.UnitName
            s.env.UnitName = function(u) if u:find("^nameplate") then return nil end return realName(u) end
            s.units.party1.class = "MAGE"
            s.units.target = nil
            for i, name in ipairs(pack) do
                local m = raw[name]
                s.units["nameplate" .. i] = { guid = "Creature-0-1-0-1-1-" .. i, friendly = false, tier = "elite", model = m.model,
                    level = name:find("Officer") and m.row.hi or m.row.lo, power = m.row.p == "M" and "MANA" or "RAGE" }
            end
        end)
        if on then s:Slash("/bwk tests on") end
        s.env.Bulwark.Marking.Plates.Changed()
        s:Advance(4)
        return s, s.env.Bulwark.Marking, s.env.BulwarkDB.fieldTests
    end
    local function learn(MK, rec, name)
        rec.learnedName = name
        MK:Fire("MOB_LEARNED", rec)
    end

    ------------------------------------------------------------------ recognition: counted, then judged
    local s, MK, ft = world(true)
    local recs = MK.Plates.records
    t.eq(recs.nameplate1.guess and recs.nameplate1.guess.role, "HEALER", "the Medic has a guess")
    learn(MK, recs.nameplate1, "Anvilrage Medic")
    local p = ft.progress["bwk-packs"]
    t.ok(p and p.checked == 1 and p.rolesRight == 1 and #p.wrong == 0, "a right guess is counted")
    t.ok(p.worstPlates == 5 and p.worstMs == 2, "the cost of the whole view is measured")
    learn(MK, recs.nameplate1, "Anvilrage Medic")
    t.eq(p.checked, 1, "the same mob counts once")
    recs.nameplate3.guess = nil
    learn(MK, recs.nameplate3, "Anvilrage Footman")
    t.eq(p.checked, 1, "no guess: nothing to check")
    recs.nameplate4.guess = { danger = 0 }
    learn(MK, recs.nameplate4, "Anvilrage Soldier")
    t.ok(p.checked == 1 and p.unsure == 1, "unsure ones are counted apart")
    local function feed(MK2, n, guessed)
        for i = 1, n do
            learn(MK2, { level = 52, power = "MANA", guess = { name = guessed, role = "HEALER", danger = 0 } }, "Anvilrage Medic")
        end
    end
    learn(MK, { level = 52, power = "MANA", dataName = "Anvilrage Medic", guess = { name = "Anvilrage Medic" } }, "Anvilrage Medic")
    learn(MK, { level = 52, power = "MANA", learnedUnsure = true, guess = { name = "Anvilrage Medic" } }, "Anvilrage Medic")
    t.eq(p.checked, 1, "a body only one mob has, or a name heard while drunk, doesn't count")
    feed(MK, 28, "Anvilrage Medic")
    t.eq(ft.results["bwk-packs"], nil, "29 checked: not yet")
    feed(MK, 1, "Anvilrage Officer")
    local r = ft.results["bwk-packs"]
    t.eq(r and r.status, "pass", "30 checked, one wrong name: pass")
    t.ok(r.data.namesRight >= 28 and #r.data.wrong == 1 and r.data.wrong[1]:find("taken for Anvilrage Officer", 1, true), "with the wrong one listed")
    t.eq(ft.progress["bwk-packs"], nil, "progress cleared")

    local s2, MK2, ft2 = world(true)
    feed(MK2, 25, "Anvilrage Medic")
    feed(MK2, 5, "Anvilrage Officer")
    t.eq(ft2.results["bwk-packs"] and ft2.results["bwk-packs"].status, "fail", "5 of 30 wrong: fail")

    ------------------------------------------------------------------ CC first: asks once a CC mark is planned with tank marks free
    local function asking(w) local f, id = w.env.Bulwark.FieldTests:GetPopup(); return f and f:IsShown() and id or nil, f end
    s2:Advance(30)
    t.eq(asking(s2), nil, "no CC player: nothing to ask")
    local rows = s2.env.BulwarkCharDB.marking.setup.rows
    rows[4].role, rows[4].player = "CC", "Lumen Brightwater"
    MK2.Plates.Changed()
    s2:Advance(30)
    local id, popup = asking(s2)
    t.eq(id, "bwk-cc-first", "CC planned with tank marks free: asked")
    local text = popup.question:GetText()
    t.ok(text:find("RaidTargetingIcon_5", 1, true) and text:find("RaidTargetingIcon_8", 1, true), "names the CC and the tank marks")

    local s3, MK3 = world(true)
    rows = s3.env.BulwarkCharDB.marking.setup.rows
    rows[4].role, rows[4].player = "CC", "Lumen Brightwater"
    for i = 5, 8 do rows[i].role = "OFF" end      -- skull, cross, square: all used
    rows[3].role = "TANK"
    MK3.Plates.Changed()
    s3:Advance(30)
    t.eq(asking(s3), nil, "all tank marks used: that's not CC first")

    ------------------------------------------------------------------ off: nothing
    local s4, MK4, ft4 = world(false)
    learn(MK4, MK4.Plates.records.nameplate1, "Anvilrage Medic")
    t.eq(ft4.progress["bwk-packs"], nil, "field tests off: nothing counted")
    for _, x in ipairs({ s, s2, s3, s4 }) do t.eq(#x.errors, 0, "no errors") end
end

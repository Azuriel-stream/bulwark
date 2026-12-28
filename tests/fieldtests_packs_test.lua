-- Field test of session 82: CC first (asks once).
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
    local function world()
        local s = t.fresh(function(s)
            H.install(s)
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
        s:Slash("/bwk tests on")
        s.env.Bulwark.Marking.Plates.Changed()
        s:Advance(4)
        return s, s.env.Bulwark.Marking
    end

    ------------------------------------------------------------------ CC first: asks once a CC mark is planned with tank marks free
    local function asking(w) local f, id = w.env.Bulwark.FieldTests:GetPopup(); return f and f:IsShown() and id or nil, f end
    local s2, MK2 = world()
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

    local s3, MK3 = world()
    rows = s3.env.BulwarkCharDB.marking.setup.rows
    rows[4].role, rows[4].player = "CC", "Lumen Brightwater"
    for i = 5, 8 do rows[i].role = "OFF" end      -- skull, cross, square: all used
    rows[3].role = "TANK"
    MK3.Plates.Changed()
    s3:Advance(30)
    t.eq(asking(s3), nil, "all tank marks used: that's not CC first")

    for _, x in ipairs({ s2, s3 }) do t.eq(#x.errors, 0, "no errors") end
end

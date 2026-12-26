-- Field tests left from the consumables work (session 76): "where" in a raid.
local H = require("audit_helpers")

return function(_, t)
    local function world(setup)
        local place = { "none" }
        local s = t.fresh(function(s)
            H.Party(s)
            s.env.IsInInstance = function() return place[1] ~= "none", place[1] end
            s.env.GetInstanceInfo = function() return "Somewhere", place[1], 1, "Normal", 5 end
            if setup then setup(s) end
        end)
        s:Slash("/bwk tests on")
        return s, place
    end
    local function status(s, id)
        local r = s.env.BulwarkDB.fieldTests.results[id]
        return r and r.status, r and r.data
    end

    ------------------------------------------------------------------ where: recorded in a raid, settings untouched
    local s, place = world(function(s) s.group = "none" end)
    local audit = s.env.BulwarkDB.audit
    audit.foodWhere = "raids"
    audit.checkConsumables = false
    for _, kind in ipairs({ "none", "pvp", "party" }) do
        place[1] = kind; s:Advance(4)
        t.eq(status(s, "bwk-where-raid"), nil, kind .. " isn't a raid")
    end
    place[1] = "raid"; s:Advance(4)
    t.eq(status(s, "bwk-where-raid"), "pass", "raid recorded (alone, Consumables off)")
    t.eq(audit.foodWhere, "raids", "your food choice is untouched")
    t.eq(audit.weaponWhere, "all", "your weapon buff choice too")
    t.ok(audit.checkConsumables == false and audit.consumablesSolo == false and audit.hideResting == true, "and the switches")

    -- A wrong result is a fail, and says which choice
    local b, bPlace = world(function(s) s.env.IsInInstance = function() return true, "party" end end)   -- the game disagrees
    bPlace[1] = "raid"; b:Advance(4)
    local st, data = status(b, "bwk-where-raid")
    t.eq(st, "fail", "no tile planned where there should be one: fail")
    t.ok(#data.wrong == 2 and data.wrong[1]:find("raids", 1, true), "names the choices")

    for _, x in ipairs({ s, b }) do t.eq(#x.errors, 0, "no errors") end
end

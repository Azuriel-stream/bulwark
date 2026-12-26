-- Field tests left from the consumables work (session 76): "where" in a raid, a drink with a Scroll of Stamina.
local H = require("audit_helpers")
local RUM_BUFF, STA_SCROLL, STA_FOOD = 25804, 12178, 19710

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
    local function up(s, id, left) return H.Aura(id, "buff " .. id, { expirationTime = s.now + (left or 800), duration = 900 }) end
    local function auras(s, list) s.units.player.auras = list; H.Rescan(s); s:Advance(4) end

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

    ------------------------------------------------------------------ stacking
    local k = world()
    auras(k, { up(k, STA_FOOD), up(k, RUM_BUFF) }); H.Rescan(k)
    t.eq(status(k, "bwk-drinks-scroll"), nil, "food and rum: no scroll used yet")
    auras(k, { up(k, STA_SCROLL), up(k, RUM_BUFF) }); H.Rescan(k)
    t.eq(status(k, "bwk-drinks-scroll"), "pass", "scroll and rum both up: they stack")
    -- The rum removes the scroll
    local n = world()
    auras(n, { up(n, STA_SCROLL) })
    auras(n, { up(n, RUM_BUFF) })
    st, data = status(n, "bwk-drinks-scroll")
    t.eq(st, "fail", "scroll gone as the rum arrives: replaced")
    t.eq(data.lost.lost, STA_SCROLL, "says what was lost")
    -- The other way round: the scroll removes the rum
    local r = world()
    auras(r, { up(r, RUM_BUFF) })
    auras(r, { up(r, STA_SCROLL) })
    st, data = status(r, "bwk-drinks-scroll")
    t.ok(st == "fail" and data.lost.lost == RUM_BUFF, "rum gone as the scroll arrives: replaced")
    -- Not proof: it was about to run out, or a long gap in between
    local e = world()
    auras(e, { up(e, STA_SCROLL, 6) })
    auras(e, { up(e, RUM_BUFF) })
    t.eq(status(e, "bwk-drinks-scroll"), nil, "scroll ran out by itself: nothing recorded")
    auras(e, {})
    auras(e, { up(e, STA_SCROLL) })
    e:EnterCombat(); e:Advance(60)
    e.units.player.auras = { up(e, RUM_BUFF) }
    e:LeaveCombat(); e:Advance(4)
    t.eq(status(e, "bwk-drinks-scroll"), nil, "swapped during a fight: nothing recorded")

    for _, x in ipairs({ s, b, k, n, r, e }) do t.eq(#x.errors, 0, "no errors") end
end

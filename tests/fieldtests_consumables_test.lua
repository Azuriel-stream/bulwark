-- Field tests for the consumables work (session 76): where, drink tile, click, stacking, the settings card question.
local H = require("audit_helpers")
local BLACK, RUM_BUFF, STA_FOOD, STR_FOOD, STA_SCROLL = 21151, 25804, 19710, 24799, 12178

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

    ------------------------------------------------------------------ where: recorded per place, settings untouched
    local s, place = world(function(s) s.group = "none" end)
    local audit = s.env.BulwarkDB.audit
    audit.foodWhere = "raids"
    audit.checkConsumables = false
    s:Advance(4)
    t.eq(status(s, "bwk-where-world"), "pass", "open world recorded (alone, Consumables off)")
    t.eq(status(s, "bwk-where-dungeon"), nil, "dungeon waits for a dungeon")
    place[1] = "pvp"; s:Advance(4)
    t.eq(status(s, "bwk-where-dungeon"), nil, "a battleground isn't a dungeon")
    place[1] = "party"; s:Advance(4)
    t.eq(status(s, "bwk-where-dungeon"), "pass", "dungeon recorded")
    place[1] = "raid"; s:Advance(4)
    t.eq(status(s, "bwk-where-raid"), "pass", "raid recorded")
    t.eq(audit.foodWhere, "raids", "your food choice is untouched")
    t.eq(audit.weaponWhere, "all", "your weapon buff choice too")
    t.ok(audit.checkConsumables == false and audit.consumablesSolo == false and audit.hideResting == true, "and the switches")
    t.eq(status(s, "bwk-drinks-tile"), nil, "no drink carried: the drink tile test waits")

    -- A wrong result is a fail, and says which choice
    local b = world(function(s) s.env.IsInInstance = function() return true, "party" end end)   -- the game disagrees
    b:Advance(4)
    local st, data = status(b, "bwk-where-world")
    t.eq(st, "fail", "tile planned in the wrong place: fail")
    t.ok(#data.wrong == 2 and data.wrong[1]:find("instances", 1, true), "names the choices")

    ------------------------------------------------------------------ the settings card question
    s:Advance(30)
    local p, id = s.env.Bulwark.FieldTests:GetPopup()
    t.eq(id, "bwk-cons-page", "the settings card is asked about")
    p.action:Click()
    t.ok(s.env.Bulwark.Window:IsShown(), "its button opens the page")

    ------------------------------------------------------------------ drink tile + click
    local w = world(function(s) s.items[BLACK] = 3 end)
    H.Rescan(w); w:Advance(4)
    st, data = status(w, "bwk-drinks-tile")
    t.eq(st, "pass", "drink carried: planned with + Drinks on, not with it off")
    t.eq(data.item, "item:" .. BLACK, "the drink is recorded")
    H.Find(w, "CONS:DRINK"):Click()
    w:Advance(4)
    t.eq(status(w, "bwk-drinks-click"), nil, "clicked, no buff yet: still waiting")
    auras(w, { up(w, RUM_BUFF) })
    st, data = status(w, "bwk-drinks-click")
    t.eq(st, "pass", "buff up and tile gone: pass")
    t.eq(data.buff, RUM_BUFF, "which buff")

    -- The buff never comes: one or two cancelled drinks are fine, the third fails
    local n = world(function(s) s.items[BLACK] = 3 end)
    H.Rescan(n)
    for i = 1, 3 do
        t.eq(status(n, "bwk-drinks-click"), nil, "miss " .. (i - 1) .. ": not failed yet")
        H.Find(n, "CONS:DRINK"):Click()
        n:Advance(15)
    end
    t.eq(status(n, "bwk-drinks-click"), "fail", "three clicks without a buff: fail")

    -- The buff comes but the tile stays (a stuck plan): fail
    local g = world(function(s) s.items[BLACK] = 3 end)
    H.Rescan(g)
    H.Find(g, "CONS:DRINK"):Click()
    g.env.Bulwark.AuditScanner.Scan = function() end
    g.units.player.auras = { up(g, RUM_BUFF) }
    g:Advance(15)
    st, data = status(g, "bwk-drinks-click")
    t.ok(st == "fail" and data.tileGone == false, "buff up, tile still there: fail")

    ------------------------------------------------------------------ stacking
    -- Both stay up: pass. A food without Stamina proves nothing.
    local k = world()
    auras(k, { up(k, STR_FOOD), up(k, RUM_BUFF) }); H.Rescan(k)
    t.eq(status(k, "bwk-drinks-food"), nil, "Strength food and rum: not proof")
    auras(k, { up(k, STA_FOOD), up(k, RUM_BUFF) }); H.Rescan(k)
    t.eq(status(k, "bwk-drinks-food"), "pass", "Stamina food and rum both up: they stack")
    t.eq(status(k, "bwk-drinks-scroll"), nil, "no scroll used yet")
    auras(k, {})
    -- The rum removes the scroll
    auras(k, { up(k, STA_SCROLL) })
    auras(k, { up(k, RUM_BUFF) })
    st, data = status(k, "bwk-drinks-scroll")
    t.eq(st, "fail", "scroll gone as the rum arrives: replaced")
    t.eq(data.lost.lost, STA_SCROLL, "says what was lost")
    -- The other way round: eating removes the rum
    local r = world()
    auras(r, { up(r, RUM_BUFF) })
    auras(r, { up(r, STA_FOOD) })
    st, data = status(r, "bwk-drinks-food")
    t.ok(st == "fail" and data.lost.lost == RUM_BUFF, "rum gone as Well Fed arrives: replaced")
    -- Not proof: it was about to run out, or a long gap in between
    local e = world()
    auras(e, { up(e, STA_FOOD, 6) })
    auras(e, { up(e, RUM_BUFF) })
    t.eq(status(e, "bwk-drinks-food"), nil, "food ran out by itself: nothing recorded")
    auras(e, {})
    auras(e, { up(e, STA_FOOD) })
    e:EnterCombat(); e:Advance(60)
    e.units.player.auras = { up(e, RUM_BUFF) }
    e:LeaveCombat(); e:Advance(4)
    t.eq(status(e, "bwk-drinks-food"), nil, "swapped during a fight: nothing recorded")

    for _, x in ipairs({ s, b, w, n, g, k, r, e }) do t.eq(#x.errors, 0, "no errors") end
end

-- Crystals (user 2026-12-27): Crystal Force, Ward and Spire in the bags, their buff missing; click = use it on yourself.
-- The ones without a long buff (Restore, Yield, Charge) are never shown.
local H = require("audit_helpers")
local CRYSTALS = { FORCE = { 11563, 15231 }, WARD = { 11564, 15233 }, SPIRE = { 11567, 15279 } }
local RESTORE, YIELD, CHARGE = 11562, 11565, 11566
local function Key(k) return "ITEM:CRYSTAL_" .. k end

return function(_, t)
    local s = t.fresh(function(s)
        H.Party(s)
        s.units.party1.class = "ROGUE"   -- a priest covers Force (below)
        for _, id in ipairs({ RESTORE, YIELD, CHARGE }) do s.items[id] = 5 end
    end)
    H.Rescan(s)
    t.ok(not H.Keys(s):find("CRYSTAL"), "only one-off crystals carried: no tile: " .. H.Keys(s))

    -- In the open world, in a group
    for _, c in pairs(CRYSTALS) do s.items[c[1]] = 2 end
    s.itemNames[11564] = "Crystal Ward (name)"
    H.Rescan(s)
    for k, c in pairs(CRYSTALS) do
        local tile = H.Find(s, Key(k))
        t.ok(tile, k .. " carried, buff missing: tile shown: " .. H.Keys(s))
        t.eq(tile:GetAttribute("type"), "item", k .. " uses an item")
        tile:Click()
        local last = s.casts[#s.casts]
        t.ok(last and last.item == "item:" .. c[1] and last.unit == "player", k .. ": click uses it on yourself")
        t.ok(H.Container(s, tile)._slots.tile._options.candidateFilters.includeSpellIDs[c[2]], k .. ": live slot watches its buff")
    end
    t.eq(H.Find(s, Key("WARD")).item.label, "Crystal Ward (name)", "label = the item's name")
    t.eq(H.Find(s, Key("SPIRE")).item.label, "Crystal Spire", "name not cached: our own")

    -- One buff up hides only its own tile; its last minute shows it again
    s.units.player.auras = { H.Aura(15231, "Crystal Force", { expirationTime = s.now + 1500, duration = 1800 }) }
    H.Rescan(s)
    t.ok(H.Planned(s, Key("FORCE")) and not H.Find(s, Key("FORCE")), "Force up: its tile hidden")
    t.ok(H.Find(s, Key("WARD")) and H.Find(s, Key("SPIRE")), "the others stay")
    s.units.player.auras = { H.Aura(15231, "Crystal Force", { expirationTime = s.now + 40, duration = 1800 }) }
    H.Rescan(s)
    t.ok(H.Find(s, Key("FORCE")), "last minute: tile shown")
    s.units.player.auras = {}

    -- Consumables off: still there (own switch). In a city: hidden like the other buff tiles. Used up: gone
    s.env.BulwarkDB.audit.checkConsumables = false
    H.Rescan(s)
    t.ok(H.Find(s, Key("FORCE")), "Consumables off: shown")
    local resting = s.env.IsResting
    s.env.IsResting = function() return true end
    H.Rescan(s)
    t.ok(not H.Planned(s, Key("FORCE")), "resting: hidden")
    s.env.IsResting = resting
    s.items[11564] = nil
    H.Rescan(s)
    t.ok(H.Find(s, Key("FORCE")) and not H.Planned(s, Key("WARD")), "Ward used up: only its tile is gone")

    -- What doesn't stack (user 2026-12-27: Thorns). A provider in the group: no tile
    s.items[11564] = 2
    s.env.BulwarkDB.audit.checkConsumables = true
    local function plan(party1, auras, items)
        s.group, s.units.party1.class = "party", party1
        s.units.player.auras = {}
        for _, id in ipairs(auras or {}) do
            table.insert(s.units.player.auras, H.Aura(id, "Buff " .. id, { expirationTime = s.now + 1500, duration = 1800 }))
        end
        for _, id in ipairs({ 10305, 4421, 10306 }) do s.items[id] = nil end
        for _, id in ipairs(items or {}) do s.items[id] = 1 end
        s:Fire("GROUP_ROSTER_UPDATE")
        H.Rescan(s)
        local out = {}
        for k in pairs(CRYSTALS) do if H.Planned(s, Key(k)) then out[#out + 1] = k end end
        table.sort(out)
        return table.concat(out, " ")
    end
    t.eq(plan("ROGUE"), "FORCE SPIRE WARD", "rogue: covers nothing")
    t.eq(plan("DRUID"), "FORCE WARD", "druid in the group: no Spire")
    t.eq(plan("PRIEST"), "SPIRE WARD", "priest in the group: no Force")
    t.eq(plan("WARLOCK"), "FORCE SPIRE WARD", "a warlock alone doesn't hide Spire (which demon isn't known)")
    t.eq(plan("ROGUE", { 9910 }), "FORCE WARD", "Thorns on you: no Spire")
    t.eq(plan("ROGUE", { 11771 }), "FORCE WARD", "Fire Shield on you: no Spire")
    t.eq(plan("ROGUE", { 27841 }), "SPIRE WARD", "Divine Spirit on you: no Force")
    t.eq(plan("ROGUE", { 27681 }), "SPIRE WARD", "Prayer of Spirit on you: no Force")
    t.eq(plan("ROGUE", { 11348 }), "FORCE SPIRE", "Elixir of Greater Defense: no Ward")
    t.eq(plan("ROGUE", { 10301, 17540, 22790 }), "FORCE SPIRE WARD", "Retribution Aura, Stoneshield, Stout Beatdown stack")

    -- Ward and a Protection scroll replace each other: never both. The stronger is offered, the one that's up counts
    local scroll = function() return H.Planned(s, "SCROLL:PROTECTION") ~= nil end
    t.eq(plan("ROGUE", nil, { 10305 }), "FORCE SPIRE", "scroll IV (240) carried: no Ward (200)")
    t.ok(scroll(), "the scroll is offered")
    t.eq(plan("ROGUE", nil, { 4421 }), "FORCE SPIRE WARD", "scroll III (180): Ward")
    t.ok(not scroll(), "not the scroll")
    t.eq(plan("ROGUE", { 15233 }, { 10305 }), "FORCE SPIRE WARD", "Ward up: its tile waits")
    t.ok(not scroll() and not H.Find(s, Key("WARD")), "and nothing nags")
    t.eq(plan("ROGUE", { 8095 }, { 4421 }), "FORCE SPIRE", "scroll III up: no Ward")
    t.ok(scroll() and not H.Find(s, "SCROLL:PROTECTION"), "the scroll tile waits")
    s.env.BulwarkDB.audit.checkScrolls = false
    t.eq(plan("ROGUE", nil, { 10305 }), "FORCE SPIRE WARD", "scrolls switched off: Ward offered")
    s.env.BulwarkDB.audit.checkScrolls = true

    -- Solo (user 2026-12-27: rarely needed there): no crystal tiles, in a dungeon or with solo consumables on either
    t.eq(plan("ROGUE"), "FORCE SPIRE WARD", "in a group: all offered")
    local function solo()
        s.group = "none"
        s:Fire("GROUP_ROSTER_UPDATE")
        H.Rescan(s)
        for k in pairs(CRYSTALS) do if H.Planned(s, Key(k)) then return false end end
        return true
    end
    t.ok(solo(), "solo: none")
    s.env.BulwarkDB.audit.consumablesSolo = true
    s.items[4421] = 1
    t.ok(solo() and scroll(), "solo with consumables on: no crystals, the scroll is still offered")
    s.env.BulwarkDB.audit.consumablesSolo = false
    local isIn = s.env.IsInInstance
    s.env.IsInInstance = function() return true, "party" end
    t.ok(solo(), "alone in a dungeon: none")
    s.env.IsInInstance = isIn
    t.eq(plan("ROGUE"), "FORCE SPIRE WARD", "grouped again: back")

    -- The switch on Audit > Items: its own, the Attractor keeps its setting
    local NS, page = s.env.Bulwark, nil
    for _, p in ipairs(NS:GetArea("audit").pages) do if p.key == "items" then page = p end end
    NS.Window:Open("audit", "items")
    t.ok(page.crystals:GetChecked(), "on by default")
    page.crystals:Click()
    t.eq(s.env.BulwarkDB.audit.checkCrystals, false, "setting saved")
    t.eq(s.env.BulwarkDB.audit.checkAttractor, true, "the Attractor keeps its own")
    s:Slash("/bwk")
    H.Rescan(s)
    t.ok(not H.Keys(s):find("CRYSTAL"), "switched off: no tile: " .. H.Keys(s))
    t.eq(#s.errors, 0, "no errors")
end

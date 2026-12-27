-- Crystals (user 2026-12-27): Crystal Force, Ward and Spire in the bags, their buff missing; click = use it on yourself.
-- The ones without a long buff (Restore, Yield, Charge) are never shown.
local H = require("audit_helpers")
local CRYSTALS = { FORCE = { 11563, 15231 }, WARD = { 11564, 15233 }, SPIRE = { 11567, 15279 } }
local RESTORE, YIELD, CHARGE = 11562, 11565, 11566
local function Key(k) return "ITEM:CRYSTAL_" .. k end

return function(_, t)
    local s = t.fresh(function(s)
        H.Party(s)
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

    -- Alone with Consumables off: still there. In a city: hidden like the other buff tiles. Used up: gone
    s.group = "none"
    s.env.BulwarkDB.audit.checkConsumables = false
    H.Rescan(s)
    t.ok(H.Find(s, Key("FORCE")), "solo, Consumables off: shown")
    local resting = s.env.IsResting
    s.env.IsResting = function() return true end
    H.Rescan(s)
    t.ok(not H.Planned(s, Key("FORCE")), "resting: hidden")
    s.env.IsResting = resting
    s.items[11564] = nil
    H.Rescan(s)
    t.ok(H.Find(s, Key("FORCE")) and not H.Planned(s, Key("WARD")), "Ward used up: only its tile is gone")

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

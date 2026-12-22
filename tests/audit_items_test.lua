-- Item tiles (user 2026-12-22): Elemental Attractor in the bags, in a dungeon or raid, Magical Awareness missing.
local H = require("audit_helpers")
local ATTRACTOR, AWARENESS, KEY = 281371, 1297774, "ITEM:ATTRACTOR"

return function(_, t)
    local where = { true, "party" }
    local s = t.fresh(function(s)
        H.Party(s)
        s.items[ATTRACTOR], s.itemNames[ATTRACTOR] = 1, "Elemental Attractor"
        s.env.IsInInstance = function() return where[1], where[2] end
    end)
    H.Rescan(s)
    local tile = H.Find(s, KEY)
    t.ok(tile, "dungeon, item carried, buff missing: tile shown: " .. H.Keys(s))
    t.eq(tile.item.label, "Elemental Attractor", "label = the item's name")
    t.eq(tile:GetAttribute("type"), "item", "uses an item")
    tile:Click()
    local last = s.casts[#s.casts]
    t.ok(last and last.item == "item:" .. ATTRACTOR, "click uses the item")
    t.ok(H.Container(s, tile)._slots.tile._options.candidateFilters.includeSpellIDs[AWARENESS], "live slot watches Magical Awareness")

    -- Buff up: waits invisibly; in its last minute: shown again
    s.units.player.auras = { H.Aura(AWARENESS, "Magical Awareness", { expirationTime = s.now + 7200, duration = 7200 }) }
    H.Rescan(s)
    t.ok(H.Planned(s, KEY) and not H.Find(s, KEY), "buff up: tile hidden")
    s.units.player.auras = { H.Aura(AWARENESS, "Magical Awareness", { expirationTime = s.now + 40, duration = 7200 }) }
    H.Rescan(s)
    t.ok(H.Find(s, KEY), "last minute: tile shown")
    s.units.player.auras = {}

    -- Where: raids and solo dungeon runs yes; the open world, battlegrounds and arenas no
    for _, case in ipairs({ { true, "raid", true }, { false, "none", false }, { true, "pvp", false }, { true, "arena", false } }) do
        where = case
        H.Rescan(s)
        t.eq(H.Planned(s, KEY) ~= nil, case[3], "tile in " .. case[2])
    end
    where = { true, "party" }
    s.group = "none"
    s.env.BulwarkDB.audit.checkConsumables = false
    H.Rescan(s)
    t.ok(H.Find(s, KEY), "alone in a dungeon, Consumables off: still shown")

    -- Not carried, or switched off on Audit > Items
    s.items[ATTRACTOR] = nil
    H.Rescan(s)
    t.ok(not H.Planned(s, KEY), "not in the bags: no tile")
    s.items[ATTRACTOR] = 1
    local NS, page = s.env.Bulwark, nil
    for _, p in ipairs(NS:GetArea("audit").pages) do if p.key == "items" then page = p end end
    NS.Window:Open("audit", "items")
    t.ok(page.attractor:GetChecked() and page.carrot, "Items page: Attractor on by default, the Carrot card too")
    page.attractor:Click()
    s:Slash("/bwk")
    H.Rescan(s)
    t.ok(not H.Planned(s, KEY), "switched off: no tile")
    -- A character whose last page was the old Trinkets page still gets a page
    NS.char.lastPage.audit = "trinkets"
    NS.Window:Open("audit")
    t.ok(NS.Window:IsShown(), "old page name: the window still opens")
    t.eq(#s.errors, 0, "no errors")
end

-- Drink tile (user 2026-12-23): alcohol that raises a stat, in your bags, no drink buff up; click = drink your best one.
local H = require("audit_helpers")
local KEY = "CONS:DRINK"
local BLACK, RUM, GROG, DARK, LIGHT, CREAM, KREEG = 21151, 17048, 18269, 21114, 20709, 227286, 18284
local ALE = 2686 -- Thunder Ale: gets you drunk, no buff

return function(_, t)
    local w = t.fresh(function(s)
        H.Party(s)
        s.items[BLACK], s.items[LIGHT] = 2, 5
        s.itemNames[BLACK] = "Rumsey Rum Black Label"
    end)
    H.Rescan(w)
    local tile = H.Find(w, KEY)
    t.ok(tile, "rum carried, no buff: tile shown: " .. H.Keys(w))
    t.eq(tile.item.label, "Rumsey Rum Black Label", "label = the best drink's name")
    t.eq(tile:GetAttribute("type"), "item", "uses an item")
    tile:Click()
    local last = w.casts[#w.casts]
    t.ok(last and last.item == "item:" .. BLACK and last.unit == "player", "click drinks the best one")
    local watched = H.Container(w, tile)._slots.tile._options.candidateFilters.includeSpellIDs
    for _, id in ipairs({ 460332, 25804, 20875, 22789, 25722, 25037 }) do
        t.ok(watched[id], "live slot watches drink buff " .. id)
    end
    t.ok(not watched[22790], "warrior: Kreeg's Spirit buff isn't watched")

    -- Any drink's buff counts (only one can be up); last minute: shown again
    w.units.player.auras = { H.Aura(25037, "Rumsey Rum Light", { expirationTime = w.now + 900, duration = 900 }) }
    H.Rescan(w)
    t.ok(H.Planned(w, KEY) and not H.Find(w, KEY), "a drink's buff is up: tile waits invisibly")
    w.units.player.auras = { H.Aura(25037, "Rumsey Rum Light", { expirationTime = w.now + 40, duration = 900 }) }
    H.Rescan(w)
    t.ok(H.Find(w, KEY), "last minute: tile shown")
    w.units.player.auras = {}

    -- Each drink on its own; plain alcohol never
    for _, item in ipairs({ CREAM, BLACK, RUM, GROG, 287972, DARK, LIGHT }) do
        w.items = { [item] = 1 }
        H.Rescan(w)
        local only = H.Find(w, KEY)
        t.eq(only and only:GetAttribute("item"), "item:" .. item, "drink " .. item .. " offered")
    end
    w.items = { [GROG] = 1 }
    H.Rescan(w)
    t.eq(H.Find(w, KEY).item.label, "Buff Drink", "uncached name: generic label")
    w.items = { [ALE] = 5, [KREEG] = 1 }
    H.Rescan(w)
    t.ok(not H.Planned(w, KEY), "warrior with plain ale and Kreeg's: no tile")

    -- Switches: + Drinks, Consumables, solo; resting
    w.items = { [BLACK] = 1 }
    local audit = w.env.BulwarkDB.audit
    t.eq(audit.checkDrinks, true, "drinks on by default")
    local page
    for _, p in ipairs(w.env.Bulwark:GetArea("audit").pages) do if p.key == "checks" then page = p end end
    w.env.Bulwark.Window:Open("audit", "checks")
    t.ok(page.drinks:GetChecked(), "+ Drinks ticked by default")
    page.drinks:Click()
    t.eq(audit.checkDrinks, false, "+ Drinks unticked")
    page.checks.checkConsumables:Click()
    t.ok(not page.drinks:IsEnabled(), "Consumables off: + Drinks greyed")
    page.checks.checkConsumables:Click()
    t.ok(page.drinks:IsEnabled(), "Consumables on: active again")
    w:Slash("/bwk")
    H.Rescan(w)
    t.ok(not H.Planned(w, KEY), "+ Drinks off: no tile")
    audit.checkDrinks = true
    audit.consumablesInGroup = false
    H.Rescan(w)
    t.ok(not H.Planned(w, KEY), "consumables off in groups: no tile")
    w.group = "none"
    H.Rescan(w)
    t.ok(not H.Planned(w, KEY), "solo, defaults: no tile")
    audit.consumablesSolo = true
    H.Rescan(w)
    t.ok(H.Find(w, KEY), "solo ticked: tile shown")

    -- Paladin: Kreeg's counts, but Stamina drinks come first
    local p = t.fresh(function(s)
        s.units.player.class = "PALADIN"
        H.Party(s)
        s.items[KREEG], s.items[LIGHT] = 1, 1
    end)
    H.Rescan(p)
    t.eq(H.Find(p, KEY):GetAttribute("item"), "item:" .. LIGHT, "paladin: Stamina drink before Kreeg's")
    p.items[LIGHT] = nil
    H.Rescan(p)
    t.eq(H.Find(p, KEY):GetAttribute("item"), "item:" .. KREEG, "paladin: Kreeg's when it's all you carry")
    t.eq(#w.errors + #p.errors, 0, "no errors")
end

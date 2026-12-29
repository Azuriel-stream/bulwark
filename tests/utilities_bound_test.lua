-- Enchant items nobody can sell (arcanums, mantles): the Enchant list asks for what their quest takes, only tradable
-- things are priced and sent to Auctionator, tooltips say where the rest comes from.
return function(sim, t)
    local NS = sim.env.Bulwark
    local Gear, AH, data = NS.GearAudit, NS.AuctionHouse, NS.EnchantData
    local function link(id, enchant) return "|cffffffff|Hitem:" .. id .. ":" .. (enchant or "") .. ":::::::60|h[x]|h|r" end
    sim.equipped = { [1] = link(101), [7] = link(102), [3] = link(103) }
    sim.env.C_Item.GetItemNameByID = function(id) return "Item" .. id end
    sim.env.GetMoneyString = nil

    -- Data: every bound item says where it comes from, and so does every bound turn-in. Tradable ones aren't marked.
    local bound = 0
    for _, src in ipairs(data.sources) do
        if src.bound then
            bound = bound + 1
            t.ok(src.where and src.where ~= "", "source " .. src.item .. " has a where")
        end
        t.ok(src.bound or not src.needs, "only bound items have turn-ins")
    end
    t.eq(bound, 30, "30 bound enchant items")
    local PROTECTION, CONSTITUTION, MANTLE = 22846, 15389, 22593
    t.eq(table.concat(Gear.SourceBySpell(PROTECTION).needs, ","), "18334,1,18335,1,14344,2,12735,1",
        "Libram of Protection turn-ins (Wowhead Forever, quest 7485)")
    t.ok(Gear.BoundFrom(18331) and Gear.BoundFrom(12735) and Gear.BoundFrom(8411), "arcanum and bound turn-ins known")
    for _, id in ipairs({ 18334, 18335, 14344, 11733, 11754, 15564, 6042 }) do
        t.eq(Gear.BoundFrom(id), nil, "tradable: " .. id)
    end

    local function mats()
        local _, m = Gear.ShoppingList()
        local out = {}
        for _, e in ipairs(m) do out[e.item] = e.need end
        return out
    end

    -- Two Arcanums of Protection (head + legs): both quests' turn-ins, not the arcanum itself
    Gear.SetPick(Gear.WORN, 1, PROTECTION)
    Gear.SetPick(Gear.WORN, 7, PROTECTION)
    local m = mats()
    t.eq(m[18331], nil, "the arcanum itself isn't a mat")
    t.eq(m[18334], 2, "two Librams"); t.eq(m[14344], 4, "2 x 2 shards"); t.eq(m[12735], 2, "two stitchings")
    -- One arcanum already in the bags: it covers one slot, the other still needs its quest
    sim.items[18331] = 1
    m = mats()
    t.eq(m[18331], 1, "the owned arcanum is on the list, done"); t.eq(m[18334], 1, "one Libram left")
    sim.items[18331] = 2
    m = mats()
    t.eq(m[18331], 2, "both owned"); t.eq(m[18334], nil, "nothing left to hand in")
    sim.items[18331] = nil
    Gear.SetPick(Gear.WORN, 7, nil)

    -- A vendor item (no turn-ins) stays on the list itself
    Gear.SetPick(Gear.WORN, 3, MANTLE)
    t.eq(mats()[18169], 1, "Flame Mantle: the item itself")

    -- Auctionator: only tradable things priced and sent
    local lists = {}
    sim.env.Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) return id ~= 18335 and 10000 or nil end,
        GetVendorPriceByItemID = function() return nil end,
        GetAuctionAgeByItemID = function() return 0 end,
        ConvertToSearchString = function(_, term) return term.searchString .. "x" .. term.quantity end,
        CreateShoppingList = function(_, name, terms) lists[name] = terms end,
    } } }
    sim:Slash("/bwk")
    NS.Window:Select("utilities", "enchantlist")
    local page
    for _, p in ipairs(NS:GetArea("utilities").pages) do if p.key == "enchantlist" then page = p end end
    page:refresh()
    local function row(item)
        for _, r in ipairs(page.mats.rows) do if r:IsShown() and r.data.item == item then return r end end
    end
    t.eq(row(12735).price:GetText(), "can't be bought", "stitching marked")
    t.eq(row(18169).price:GetText(), "can't be bought", "mantle marked")
    t.eq(row(14344).price:GetText(), "2g", "shards priced")
    t.eq(row(18335).price:GetText(), "no price", "tradable without a price")
    t.eq(page.total:GetText(), "To buy: 3g  (1 without a price)", "bound things don't count as unpriced")
    page.send:Click()
    local sent = lists[AH.LIST_NAME]
    table.sort(sent)
    t.eq(table.concat(sent, "|"), "Item14344x2|Item18334x1|Item18335x1", "only tradable things sent")

    -- Tooltips: where a bound mat comes from; what the pick's quest takes
    local shown = {}
    local tip = sim.env.GameTooltip
    local realLine, realDouble = tip.AddLine, tip.AddDoubleLine
    tip.AddLine = function(self, text, ...) shown[#shown + 1] = text; return realLine(self, text, ...) end
    tip.AddDoubleLine = function(self, text, ...) shown[#shown + 1] = text; return realDouble(self, text, ...) end
    local function hover(r) shown = {}; r.tooltip(r); return table.concat(shown, "\n") end
    t.ok(hover(row(12735)):find("Stratholme", 1, true), "stitching: Stratholme")
    local function pick(spell)
        for _, r in ipairs(page.picks.rows) do if r:IsShown() and r.data.src.spell == spell then return r end end
    end
    local text = hover(pick(PROTECTION))
    for _, want in ipairs({ "Libram of Protection", "Lorekeeper Lydros", "Elven Legends", "2x Item14344", "Stratholme" }) do
        t.ok(text:find(want, 1, true), "pick tooltip has " .. want .. ": " .. text)
    end
    Gear.SetPick(Gear.WORN, 1, CONSTITUTION)
    page:refresh()
    t.ok(hover(pick(CONSTITUTION)):find("The quest also takes 30g", 1, true), "gold fee")
    t.ok(hover(pick(MANTLE)):find("Price: 10g", 1, true), "vendor price")

    -- Only bound things missing: nothing to send, and it doesn't claim you have every mat
    Gear.SetPick(Gear.WORN, 1, nil)
    page:refresh()
    t.ok(page.total:GetText():find("can't be bought", 1, true), "footer: " .. tostring(page.total:GetText()))
    t.ok(not page.send:IsEnabled(), "send greyed")
    page:sendList()
    t.ok(sim.output[#sim.output]:find("can't be bought", 1, true), "chat: " .. tostring(sim.output[#sim.output]))
    tip.AddLine, tip.AddDoubleLine = realLine, realDouble
end

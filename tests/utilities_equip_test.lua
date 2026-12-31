-- Gear page: Equip puts the shown set on, from the bank too when it's open, and names what didn't go on.
local H = require("bank_helpers")

return function(sim, t)
    local env = sim.env
    local NS = env.Bulwark
    local Bank = NS.GearBank
    local m = H.Install(sim, { bags = 6, bank = 8 })
    local tHead, tChest = m.Item(11, "Tank Helm"), m.Item(12, "Tank Plate")
    local dHead, dChest = m.Item(21, "Threat Helm"), m.Item(22, "Threat Plate")
    local fHead, fChest = m.Item(31, "Fire Helm"), m.Item(32, "Fire Plate")
    m.Wear(tHead, 1); m.Wear(tChest, 5)
    m.Put(dHead, 0); m.Put(dChest, 0); m.Put(fHead, 6); m.Put(fChest, 6)
    m.Set(0, "Tank", { [1] = tHead, [5] = tChest })
    m.Set(1, "Threat", { [1] = dHead, [5] = dChest })
    m.Set(2, "Fire", { [1] = fHead, [5] = fChest })
    sim:Slash("/bwk")
    NS.Window:Select("utilities", "gear")
    local page
    for _, p in ipairs(NS:GetArea("utilities").pages) do if p.key == "gear" then page = p end end
    local function show(key) page.selected = key; page:refresh() end
    local function said(from) return table.concat(sim.output, "\n", from + 1) end

    show("Tank")
    t.ok(not page.equip:IsShown(), "worn: no button")
    show("Threat")
    t.ok(page.equip:IsShown() and page.equip:IsEnabled(), "another set: Equip")
    local n = #sim.output
    page.equip:Click(); sim:Advance(6)
    t.ok(m.worn[1] == dHead and m.worn[5] == dChest, "put on")
    t.eq(#sim.output, n, "nothing to say when all of it is on")
    t.ok(not page.equip:IsShown(), "worn now: the button is gone")

    sim.inCombat = true; show("Tank")
    local calls = #m.wearCalls
    page.equip:Click()
    t.eq(#m.wearCalls, calls, "not in combat")
    t.ok(said(n):find("You can't change gear in combat.", 1, true), "says so")
    sim.inCombat = false

    -- Bank closed: names the pieces, and where to try again
    show("Fire"); n = #sim.output
    page.equip:Click(); sim:Advance(6)
    t.ok(said(n):find("Fire: not put on: Fire Helm (Head), Fire Plate (Chest). If they're in the bank, open it", 1, true), "named: " .. said(n))
    t.eq(#sim.output, n + 1, "once")

    -- Bank open: taken out first, for an ignored set as well, which still isn't listed in the panel
    Bank:SetIgnored("Fire", true)
    m.Open(); show("Fire")
    page.equip:Click(); sim:Advance(0.5)
    t.ok(Bank.job and not page.equip:IsEnabled(), "under way: button off")
    for _, r in ipairs(Bank:Rows()) do t.ok(r.key ~= "Fire", "an ignored set isn't listed") end
    sim:Advance(10)
    t.ok(m.worn[1] == fHead and m.worn[5] == fChest, "out of the bank and on")
    t.ok(not Bank.job and Bank.wearing == nil, "finished")
    local _, byKey = Bank:Read()
    t.eq(byKey.Fire, nil, "ignored again")

    -- Bank open, a piece that won't go on
    show("Tank"); m.refuse[tHead] = true; n = #sim.output
    page.equip:Click(); sim:Advance(6)
    t.ok(said(n):find("Tank: not put on: Tank Helm (Head).", 1, true) and not said(n):find("open it", 1, true), "named, no word about the bank: " .. said(n))
    m.refuse[tHead] = nil
    -- A piece that's really gone, bank open: no hint to open it. Said soon after the game has answered.
    local gone = m.Item(41, "Sold Helm")
    m.Set(3, "Old", { [1] = gone, [5] = dChest })
    Bank:SetIgnored("Old", true)
    show("Old"); n = #sim.output
    page.equip:Click(); sim:Advance(1.5)
    t.ok(said(n):find("Old: not put on: Sold Helm (Head).", 1, true) and not said(n):find("open it", 1, true), "said soon, without the hint: " .. said(n))
    t.eq(Bank.wearing, nil, "still an ignored set afterwards")
    -- The game doesn't answer at all
    local use = env.C_EquipmentSet.UseEquipmentSet
    env.C_EquipmentSet.UseEquipmentSet = function() return false end
    show("Tank"); n = #sim.output
    page.equip:Click(); sim:Advance(6)
    t.ok(said(n):find("Tank: not put on: ", 1, true), "said after a while: " .. said(n))
    env.C_EquipmentSet.UseEquipmentSet = use
    -- While a set is being updated
    Bank.hold = true; show("Threat"); calls = #m.wearCalls
    t.ok(not page.equip:IsEnabled(), "off meanwhile")
    Bank:Equip(page.set)
    t.eq(#m.wearCalls, calls, "and does nothing")
    Bank.hold = nil
end

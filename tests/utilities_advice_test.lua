-- Better pieces for resistance sets: what is suggested, what isn't, and updating a saved set (from the bank, back into it),
-- without ever saving a set that isn't complete.
local H = require("bank_helpers")

return function(sim, t)
    local env = sim.env
    local NS = env.Bulwark
    local Bank, Panel, Advice = NS.GearBank, NS.GearBankPanel, NS.GearAdvice
    local m = H.Install(sim, { bags = 12, bank = 16 })
    env.C_Item.GetItemInfo = function(id)
        id = tonumber(tostring(id):match("item:(%d+)") or id)
        return sim.itemNames[id], nil, 3, 60, sim.minLevel and sim.minLevel[id] or 1, nil, nil, 1, nil, nil, nil, nil, nil, 2
    end
    local function item(id, name, loc, fire, more)
        local x = m.Item(id, name)
        sim.itemInfo[id] = { equipLoc = loc, classID = 4, subClassID = loc == "INVTYPE_SHIELD" and 6 or 4 }
        sim.itemStats[id] = more or {}
        if fire then sim.itemStats[id].RESISTANCE2_NAME = fire end
        return x
    end
    local ring = item(1, "Band", "INVTYPE_FINGER")
    local tHead, tBack = item(11, "Tank Helm", "INVTYPE_HEAD"), item(12, "Tank Cloak", "INVTYPE_CLOAK")
    local tShield = item(13, "Tank Shield", "INVTYPE_SHIELD")
    local fHead, fBack = item(31, "Fire Helm", "INVTYPE_HEAD", 10), item(32, "Fire Cloak", "INVTYPE_CLOAK", 6, { ITEM_MOD_STAMINA_SHORT = 12, RESISTANCE0_NAME = 50 })
    m.Wear(tHead, 1); m.Wear(tBack, 15); m.Wear(ring, 11); m.Wear(tShield, 17)
    m.Put(fHead, 6); m.Put(fBack, 6)
    m.Set(0, "Tank", { [1] = tHead, [15] = tBack, [11] = ring, [17] = tShield })
    m.Set(1, "Fire", { [1] = fHead, [15] = fBack, [11] = ring })
    local function check() sim:Fire("BAG_UPDATE_DELAYED"); sim:Advance(2) end
    local function names()
        local out = {}
        for _, x in ipairs(Advice.list) do out[#out + 1] = sim.itemNames[x.itemID] .. "@" .. x.slot end
        return table.concat(out, " ")
    end
    local function run() sim:Advance(40); t.ok(Advice.job == nil and not Bank.hold, "finished") end
    local function said(text) return table.concat(sim.output, "\n"):find(text, 1, true) ~= nil end
    local function set(id) local o = {} for s = 1, 19 do local x = m.sets[id].slots[s] if x then o[#o + 1] = s .. "=" .. sim.itemNames[x.id] end end return table.concat(o, " ") end

    ---------------------------------------------------------------- what is suggested
    local cloak = item(41, "Drake Cloak", "INVTYPE_CLOAK", 15, { ITEM_MOD_STAMINA_SHORT = 2, RESISTANCE0_NAME = 60 })
    m.Put(cloak, 0)
    check()
    t.eq(names(), "", "no resistance set, no suggestion")
    NS.GearAudit.Config("Fire").purpose = "resistance"
    check()
    t.eq(names(), "", "the saved cloak was never seen: no guess")
    m.Open(); sim:Advance(2); m.Close(); sim:Advance(2)
    t.eq(names(), "Drake Cloak@15", "more Fire than the saved cloak, though the set is in the closed bank")
    local x = Advice.list[1]
    t.eq(Advice.Changes(x), "+9 Fire, -10 Stamina, +10 Armor", "gain and loss")
    t.eq(Advice.Instead(x), "Fire (Back): instead of Fire Cloak", "for which piece")
    t.ok(x.away and Advice.Note(x):find("at your bank", 1, true), "the rest of the set is elsewhere: at the bank")
    t.ok(said("Better for Fire: "), "said in chat")
    Advice:Use(x)
    t.ok(not Advice.job, "and not possible here")
    local n = #sim.output
    check()
    t.eq(#sim.output, n, "said only once")

    local weak = item(42, "Weak Cloak", "INVTYPE_CLOAK", 6)
    local frost = item(43, "Frost Helm", "INVTYPE_HEAD", nil, { RESISTANCE4_NAME = 40 })
    local high = item(44, "High Helm", "INVTYPE_HEAD", 40)
    local cant = item(45, "Plate Helm", "INVTYPE_HEAD", 41)
    local shield = item(46, "Fire Shield", "INVTYPE_SHIELD", 20)
    sim.minLevel = { [44] = 200 }
    env.C_PlayerInfo = env.C_PlayerInfo or {}
    env.C_PlayerInfo.CanUseItem = function(id) return id ~= 45 end
    for _, i in ipairs({ weak, frost, high, cant, shield }) do m.Put(i, 0) end
    check()
    t.eq(names(), "Drake Cloak@15", "not: as much, another school, too high a level, not usable, a slot the set ignores")
    NS.GearAudit.Config("Fire").school = "frost"; check()
    t.eq(names(), "Frost Helm@1", "the set's own school")
    NS.GearAudit.Config("Fire").school = "fire"; check()
    Bank:SetIgnored("Fire", true); check()
    t.eq(names(), "", "not for an ignored set")
    Bank:SetIgnored("Fire", false)
    sim.itemStats[47] = nil
    local all = item(47, "Prism Ring", "INVTYPE_FINGER", nil, { ITEM_MOD_SPELL_RESISTANCE_ALL_SCHOOLS_SHORT = 5 })
    m.Put(all, 0); check()
    t.eq(names(), "Drake Cloak@15 Prism Ring@11", "all resistances count, best first")
    -- An item the client hasn't loaded is not a zero
    env.C_Item.IsItemDataCachedByID = function(id) return id ~= 32 end
    check()
    t.eq(names(), "Prism Ring@11", "saved cloak unknown: no guess")
    env.C_Item.IsItemDataCachedByID = nil
    sim:Fire("ITEM_DATA_LOAD_RESULT", 32, true); sim:Advance(2)
    t.eq(names(), "Drake Cloak@15 Prism Ring@11", "back once it's loaded")

    ---------------------------------------------------------------- at the bank: No thanks, Use it
    Bank:SetKept("Fire", true)
    m.Open(); sim:Advance(2)
    local rows = Panel.adviceRows
    t.ok(rows[1]:IsShown() and rows[1].name:GetText() == "Drake Cloak" and rows[1].use:IsEnabled(), "listed beside the bank")
    rows[2].no:Click()
    t.eq(names(), "Drake Cloak@15", "No thanks: gone")
    check()
    t.eq(names(), "Drake Cloak@15", "and stays gone")
    rows[1].use:Click()
    t.ok(Advice.job and not rows[1].use:IsEnabled(), "running, buttons off")
    t.ok(not Bank:TakeOut("Fire"), "nothing else moves meanwhile")
    run()
    t.eq(set(1), "1=Fire Helm 11=Band 15=Drake Cloak", "the saved set has the new cloak, ignored slots still ignored")
    t.eq(#m.saves, 1, "saved once")
    t.eq(m.sets[1].empty[17], nil, "the off hand is still ignored, not saved")
    t.ok(m.worn[1] == tHead and m.worn[15] == tBack and m.worn[11] == ring and m.worn[17] == tShield, "changed back")
    t.eq(table.concat(m.wearCalls, " "), "1 0", "in one go, with the set worn before")
    t.eq(m.Where(fHead) .. " " .. m.Where(cloak) .. " " .. m.Where(fBack), "bank bank bags", "the set is back in the bank, the old cloak isn't")
    t.ok(said("Fire updated: Drake Cloak is part of it now. Fire Cloak isn't in the set anymore."), "says so")
    t.eq(names(), "", "nothing left to suggest")

    ---------------------------------------------------------------- the new piece is in the bank; it binds: asks first
    local helm = item(48, "Lava Helm", "INVTYPE_HEAD", 25)
    helm.bound, m.binds[helm] = false, true
    m.Put(helm, 6); check()
    t.eq(names(), "Lava Helm@1", "found in the bank")
    Advice:Use(Advice.list[1])
    t.ok(not Advice.job and env.Bulwark_Confirm:IsShown(), "binds: asks")
    env.Bulwark_Confirm.no:Click()
    t.ok(not Advice.job, "cancel: nothing")
    -- The game's question: cancelled, then answered
    local popup
    env.StaticPopup_Visible = function(which) return popup == which and which or nil end
    popup = "EQUIP_BIND"
    Advice:Use(Advice.list[1]); env.Bulwark_Confirm.yes:Click()
    sim:Advance(20)
    t.ok(Advice.job, "waits while the question is up")
    popup = nil; sim:Advance(12)
    t.ok(not Advice.job and #m.saves == 1 and m.worn[1] == tHead, "cancelled: noticed soon, nothing saved, changed back")
    m.confirmBind, popup = nil, "EQUIP_BIND"
    Advice:Use(Advice.list[1]); env.Bulwark_Confirm.yes:Click()
    sim:Advance(20)
    t.ok(Advice.job and m.confirmBind, "waits for the game's own question")
    t.eq(#m.saves, 1, "not saved meanwhile")
    popup = nil; m.confirmBind(); run()
    t.eq(set(1), "1=Lava Helm 11=Band 15=Drake Cloak", "saved with the helm")
    t.ok(m.worn[1] == tHead and m.worn[15] == tBack, "changed back")
    t.eq(m.Where(helm), "bank", "stored with the set")

    ---------------------------------------------------------------- never save a set that isn't complete
    local best = item(49, "Best Helm", "INVTYPE_HEAD", 60)
    m.Put(best, 0); check()
    m.refuse[cloak] = true
    Advice:Use(Advice.list[1]); run()
    t.eq(#m.saves, 2, "the cloak didn't go on: not saved")
    t.eq(set(1), "1=Lava Helm 11=Band 15=Drake Cloak", "the set is as it was")
    t.ok(m.worn[1] == tHead and m.worn[15] == tBack, "changed back")
    t.ok(said("Fire not changed: couldn't put on Drake Cloak (Back)."), "says why")
    m.refuse[cloak], m.refuse[best] = nil, true
    Advice:Use(Advice.list[1]); run()
    t.eq(#m.saves, 2, "the new piece didn't go on: not saved")
    t.ok(m.worn[1] == tHead, "changed back")
    m.refuse[best], m.knock = nil, 11
    Advice:Use(Advice.list[1]); run()
    t.eq(#m.saves, 2, "putting it on took the ring off: not saved")
    t.ok(said("Not everything you wore before could be put back on") and m.Where(helm) == "bags", "says what's not as before, and leaves the set with you")
    m.knock = nil; m.Wear(ring, 11); check()
    Bank:Store("Fire"); sim:Advance(15)
    m.noSave = true
    Advice:Use(Advice.list[1]); run()
    t.ok(said("the game didn't save the set") and m.worn[1] == tHead, "a save that doesn't take is noticed")
    m.noSave = false
    -- A slot saved as empty must be empty
    m.sets[1].empty = { [17] = true }
    Advice:Use(Advice.list[1]); run()
    t.eq(#m.saves, 3, "a shield where the set has nothing: not saved")
    m.sets[1].empty = nil
    -- Combat in the middle: waits, then goes on
    Advice:Use(Advice.list[1]); sim:Advance(2)
    sim.inCombat = true; sim:Advance(30)
    t.ok(Advice.job, "combat: waits")
    sim.inCombat = false; run()
    t.eq(set(1), "1=Best Helm 11=Band 15=Drake Cloak", "then finishes")
    t.ok(m.worn[1] == tHead and m.worn[15] == tBack, "changed back")

    ---------------------------------------------------------------- pieces that are gone: a replacement
    for s = 1, 16 do if m.bags[6][s] == best then m.bags[6][s] = nil end end
    check()
    t.eq(names(), "Lava Helm@1", "the next best for the missing one")
    sim.itemStats[48].ITEM_MOD_STAMINA_SHORT = 3; check()
    t.ok(Advice.Instead(Advice.list[1]):find("Best Helm, which wasn't found", 1, true), "says it's missing")
    t.ok(not Advice.Changes(Advice.list[1]):find("Stamina", 1, true), "no loss against a piece that's gone")
    for s = 1, 16 do if m.bags[6][s] == cloak then m.bags[6][s] = nil end end
    check()
    t.eq(names(), "Lava Helm@1 Fire Cloak@15", "two gone, two replacements")
    Advice:Use(Advice.list[1])
    t.ok(env.Bulwark_Confirm.text:GetText():find("Also not found: Drake Cloak (Back)", 1, true), "the other missing piece is named first")
    env.Bulwark_Confirm.no:Click()
    m.Close(); sim:Advance(2)

    ---------------------------------------------------------------- away from the bank, wearing no saved set, off hand put back
    m.sets[1].slots = { [1] = helm, [15] = fBack }
    for s = 1, 16 do m.bags[6][s] = nil end
    for s = 1, 12 do m.bags[0][s] = nil end
    for s in pairs(m.worn) do m.worn[s] = nil end
    m.Wear(weak, 15); m.Put(helm, 0); m.Put(fBack, 0); m.Put(best, 0)
    check()
    t.eq(names(), "Best Helm@1", "everything with you")
    t.ok(not Advice.list[1].away, "so it works here")
    Advice:Use(Advice.list[1]); run()
    t.eq(set(1), "1=Best Helm 15=Fire Cloak", "saved")
    t.ok(m.worn[1] == nil and m.worn[15] == weak, "head bare again, the old cloak on")

    -- Weapons only like for like; never a second copy of a piece the set has
    local sword, staff = item(51, "Sword", "INVTYPE_WEAPON"), item(52, "Fire Staff", "INVTYPE_2HWEAPON", 30)
    local axe = item(53, "Fire Axe", "INVTYPE_WEAPONMAINHAND", 8)
    m.sets[1].slots[16] = sword
    m.Put(sword, 0); m.Put(staff, 0); check()
    t.eq(names(), "", "no two-hander for a one-hander")
    m.Put(axe, 0); check()
    t.eq(names(), "Fire Axe@16", "a one-hander is fine")
    m.sets[1].slots[16], m.sets[1].slots[11] = nil, ring
    local ring2, band = item(54, "Fire Band", "INVTYPE_FINGER", 7), nil
    band = item(54, "Fire Band", "INVTYPE_FINGER", 7)
    m.Put(ring, 0); m.Put(ring2, 0); m.Put(band, 0)
    m.sets[1].slots[12] = ring2; check()
    t.eq(names(), "", "the other copy of a ring in the set isn't offered")
    m.sets[1].slots[11], m.sets[1].slots[12] = nil, nil

    -- The bank panel opens for a suggestion alone
    Bank:SetKept("Fire", false)
    m.sets[1].slots[1] = helm
    m.Open(); sim:Advance(2)
    t.ok(#Bank:Rows() == 0 and env.BulwarkGearBank:IsShown() and Panel.adviceRows[1]:IsShown(), "panel shown for the suggestion alone")
    m.Close(); sim:Advance(2)

    ---------------------------------------------------------------- Gear page: in the summary's place, for its set only
    m.sets[1].slots[1] = helm
    check()
    sim:Slash("/bwk utilities")
    local page
    for _, p in ipairs(NS:GetArea("utilities").pages) do if p.key == "gear" then page = p end end
    NS.Window:Select("utilities", "gear")
    page.selected = "Fire"; page:refresh(); sim:Advance(1)
    t.ok(page.advice:IsShown() and not page.summary:IsShown(), "listed on the Gear page")
    t.eq(page.adviceRows[1].name:GetText(), "Best Helm", "the piece")
    t.ok(page.adviceRows[1]:IsShown() and not page.adviceRows[2]:IsShown(), "one row")
    page.setDrop:Refresh(); page.selected = "Tank"; page:refresh()
    t.ok(not page.advice:IsShown() and page.summary:IsShown(), "another set: its summary")
    page.selected = "Fire"; page:refresh()
    page.purpose.threat:Click(); sim:Advance(1)
    t.ok(not page.advice:IsShown() and #Advice.list == 0, "not a resistance set anymore: nothing suggested")
    page.purpose.resistance:Click(); sim:Advance(1)
    t.ok(page.advice:IsShown(), "and back at once")
    page.adviceRows[1].no:Click(); sim:Advance(1)
    t.ok(not page.advice:IsShown() and page.summary:IsShown(), "answered: the summary is back")

    ---------------------------------------------------------------- what a set's resistance does
    local fresh = t.fresh()
    local env2 = fresh.env
    local NS2 = env2.Bulwark
    local A2, G2 = NS2.GearAdvice, NS2.GearAudit
    local f = H.Install(fresh, { bags = 12, bank = 16 })
    local function piece(id, stats, enchant)
        local x = f.Item(id, "Item " .. id)
        if enchant then x.link = x.link:gsub("item:" .. id .. ":", "item:" .. id .. ":" .. enchant) end
        fresh.itemStats[id] = stats
        return x
    end
    local wHead, wRing, wNeck = piece(1, { RESISTANCE2_NAME = 7 }), piece(2, { RESISTANCE2_NAME = 4 }), piece(3, { RESISTANCE2_NAME = 9 })
    local wBack = piece(4, { RESISTANCE2_NAME = 2 })
    local sHead, sBack = piece(5, { RESISTANCE2_NAME = 30, RESISTANCE5_NAME = 6 }), piece(6, { ITEM_MOD_SPELL_RESISTANCE_ALL_SCHOOLS_SHORT = 8 }, 2619)
    f.Wear(wHead, 1); f.Wear(wNeck, 2); f.Wear(wRing, 11); f.Wear(wBack, 15)
    f.Put(sHead, 0); f.Put(sBack, 0)
    f.Set(1, "Fire", { [1] = sHead, [11] = wRing, [15] = sBack })
    f.sets[1].ignored = { [2] = true }
    env2.C_EquipmentSet.GetIgnoredSlots = function() local o = {} for i = 1, 19 do o[i] = f.sets[1].ignored[i] == true end return o end
    local now = 7 + 4 + 9 + 2 + 20
    env2.UnitResistance = function(_, i) if i == 2 then return now, now - 1, now, 0 end return 0, 0, 0, 0 end
    local function Set2() for _, s in ipairs(G2.Sets()) do if s.key == "Fire" then return s end end end
    -- 20 from buffs, 9 neck (left alone), 4 ring, 30 helm, 8 + 15 cloak with enchant 2619
    t.eq(A2.SetResistance(Set2(), "fire"), 86, "buffs, kept slot, both pieces, all resistances, enchant")
    t.eq(A2.SetResistance(Set2(), "shadow"), 14, "a piece with two schools counts for both")
    t.eq(A2.Effect(Set2(), "fire"), "86 Fire: about 20% less fire damage from a raid boss", "in words")
    f.sets[1].ignored = {}
    t.eq(A2.SetResistance(Set2(), "fire"), 77, "a slot saved as empty: that piece comes off")
    local secret = env2.UnitResistance
    env2.UnitResistance = function() error("no") end
    t.eq(A2.SetResistance(Set2(), "fire"), 57, "own resistance can't be read: the gear alone")
    env2.UnitResistance = function() return 900, 900, 900, 0 end
    f.Wear(sHead, 1); f.Wear(nil, 2); f.Wear(sBack, 15); f.bags[0] = { size = 12 }
    t.eq(A2.SetResistance(Set2(), "fire"), 900, "worn: the character sheet's number")
    t.eq(A2.Effect(Set2(), "fire"), "900 Fire: about 75% less fire damage from a raid boss", "never more than 75%")
    local cached = env2.C_Item.IsItemDataCachedByID
    env2.C_Item.IsItemDataCachedByID = function() return false end
    t.eq(A2.SetResistance(Set2(), "fire"), 900, "worn: no need to know the items")
    env2.C_Item.IsItemDataCachedByID = cached
    env2.UnitResistance = function() return -20, -20, -20, 0 end
    t.eq(A2.Effect(Set2(), "fire"), "-20 Fire: about 0% less fire damage from a raid boss", "nor less than 0%")
    env2.UnitResistance = secret
    -- In the closed bank: known from the last visit only
    now = 0
    f.Wear(nil, 1); f.Wear(nil, 15); f.Wear(nil, 11); f.Put(sHead, 6); f.Put(sBack, 6); f.Put(wRing, 0)
    G2.Config("Fire").links = nil
    t.eq(A2.SetResistance(Set2(), "fire"), nil, "never seen: no guess")
    G2.Config("Fire").links = { [5] = sHead.link, [6] = sBack.link }
    t.eq(A2.SetResistance(Set2(), "fire"), 57, "as last seen")
    t.eq(A2.SetResistance(Set2(), "fire", true), 4, "with you: only the ring")
    f.bags[6] = { size = 16 }; f.Open(); fresh:Advance(1)
    t.eq(A2.SetResistance(Set2(), "fire"), 4, "gone for good: nothing for those")
    f.Put(sHead, 0); f.Put(sBack, 0)
    -- The page: in the summary, and below better pieces
    G2.Config("Fire").purpose = "resistance"
    fresh:Fire("BAG_UPDATE_DELAYED"); fresh:Advance(2)
    NS2.Window:Open("utilities", "gear")
    local p2
    for _, p in ipairs(NS2:GetArea("utilities").pages) do if p.key == "gear" then p2 = p end end
    p2.selected = "Fire"; p2:refresh()
    t.ok(p2.summary:IsShown(), "no better piece")
    t.eq(p2.goal1:GetText(), "57 Fire: about 14% less fire damage from a raid boss", "on the page, set not worn")
    local better = piece(7, { RESISTANCE2_NAME = 50 })
    fresh.itemInfo[7] = { equipLoc = "INVTYPE_HEAD", classID = 4, subClassID = 4 }
    f.Put(better, 0); fresh:Fire("BAG_UPDATE_DELAYED"); fresh:Advance(3); p2:refresh()
    t.ok(p2.advice:IsShown(), "a better helm")
    t.eq(p2.adviceEffect:GetText(), "57 Fire: about 14% less fire damage from a raid boss", "the line is there too")
    p2.purpose.threat:Click(); fresh:Advance(1)
    t.ok(not p2.goal1:GetText():find("raid boss", 1, true), "only for resistance sets")
end

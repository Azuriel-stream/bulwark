-- Prepare: suggested and own lists, what's missing and where (bank open and closed, Courier), taking a plan out of the
-- bank (stacks split and merged), Not needed, the page and the reminder tile.
local H = require("bank_helpers")

return function(sim, t)
    local env = sim.env
    local NS = env.Bulwark
    local P, Bank, Panel = NS.Prepare, NS.GearBank, NS.GearBankPanel
    local c = env.BulwarkCharDB.prepare
    local m = H.Install(sim, { bags = 8, bank = 20 })
    local now = 1000000
    env.time = function() return now end

    local FLASK, HEAL, SHIELD, FOOD1, FOOD2, STONE = 13510, 13446, 13455, 20452, 250071, 18262
    for _, id in ipairs({ FLASK, HEAL, SHIELD, FOOD1, FOOD2, STONE }) do m.maxStack[id] = 5 end
    local helm, boots = m.Item(31, "Fire Helm"), m.Item(33, "Fire Boots")
    local legs = m.Item(35, "Fire Legs")
    m.Put(helm, 6); m.Put(boots, 6)
    m.Set(1, "Fire", { [1] = helm, [8] = boots, [7] = legs })
    local function status(rowKey, quick)
        for _, st in ipairs(P:Status(P:Plan(), quick)) do if st.key == rowKey then return st end end
    end
    local function keys(place)
        local out = {}
        for _, r in ipairs(P:List(place)) do out[#out + 1] = P.RowKey(r) .. (r.n and "x" .. r.n or "") end
        return table.concat(out, " ")
    end
    local function run() sim:Advance(20); t.ok(Bank.job == nil, "job over") end

    ---------------------------------------------------------------- suggestions
    t.eq(P:Plan(), nil, "nothing planned at first")
    t.eq(keys("hyjal"), "item:13510x1 item:250329x3 item:13452x3 item:13455x5 item:13446x5 any:foodx5 any:weaponx5", "warrior, raid")
    t.eq(keys("dungeons"), "item:13446x5 any:foodx5 any:weaponx2", "warrior, dungeons")
    t.ok(not keys("onyxia"):find("set:", 1, true), "no resistance set: none suggested")
    t.ok(keys("onyxia"):find("item:13457x5", 1, true), "Onyxia: fire protection")
    NS.GearAudit.Config("Fire").purpose = "resistance"
    t.ok(keys("onyxia"):find("^set:Fire "), "the fire resistance set comes first: " .. keys("onyxia"))
    Bank:SetIgnored("Fire", true)
    t.ok(not keys("onyxia"):find("set:", 1, true), "an ignored set isn't suggested")
    Bank:SetIgnored("Fire", false)
    local before = NS.playerClass
    NS.playerClass = "PALADIN"
    t.ok(keys("hyjal"):find("item:13454x3", 1, true) and keys("hyjal"):find("any:weaponx1", 1, true), "paladin: spell power, one oil")
    NS.playerClass = before
    ---------------------------------------------------------------- what suits the class
    local offerPlace = "dungeons"
    local function offers(class, kind)
        NS.playerClass = class
        local out = {}
        for _, x in ipairs((P.Offer(kind, offerPlace))) do out[#out + 1] = x.name end
        NS.playerClass = before
        return "|" .. table.concat(out, "|") .. "|"
    end
    local function check(class, kind, yes, no)
        local got = offers(class, kind)
        for _, n in ipairs(yes) do t.ok(got:find("|" .. n .. "|", 1, true), class .. " is offered " .. n) end
        for _, n in ipairs(no) do t.ok(not got:find("|" .. n .. "|", 1, true), class .. " isn't offered " .. n) end
    end
    for _, class in ipairs({ "WARRIOR", "DRUID" }) do
        check(class, "weapon", { "Dense Sharpening Stone", "Dense Weightstone" }, { "Wizard Oil", "Brilliant Mana Oil", "Frost Oil" })
        check(class, "flask", { "Flask of the Titans", "Flask of Natural Precision" }, { "Flask of Supreme Power", "Flask of Distilled Wisdom" })
        check(class, "potion", { "Mighty Rage Potion", "Major Healing Potion", "Free Action Potion" }, { "Major Mana Potion", "Major Spellblasting Potion" })
        check(class, "elixir", { "Elixir of the Mongoose", "Elixir of Cunning" }, { "Greater Arcane Elixir", "Elixir of the Owl", "Greater Mageblood Elixir" })
    end
    check("PALADIN", "weapon", { "Brilliant Wizard Oil", "Brilliant Mana Oil", "Frost Oil" }, { "Dense Sharpening Stone" })
    check("PALADIN", "elixir", { "Greater Arcane Elixir", "Elixir of Holy Power", "Elixir of the Mongoose", "Greater Mageblood Elixir" }, { "Elixir of Shadow Power", "Elixir of Greater Intellect" })
    check("PALADIN", "potion", { "Major Mana Potion" }, { "Mighty Rage Potion" })
    check("PALADIN", "food", { "Baked Salmon", "Savory Turtle Stew" }, { "Wicked Smoothie" })
    check("WARRIOR", "food", { "Savory Turtle Stew" }, { "Baked Salmon", "Sweetpaw Jam" })
    check("WARRIOR", "other", { "Scroll of Protection IV", "Heavy Runecloth Bandage" }, { "Scroll of Intellect IV", "Scroll of Imbue Flame" })
    check("MAGE", "other", { "Scroll of Imbue Greater Flame", "Scroll of Spirit IV" }, {})
    check("PRIEST", "weapon", { "Brilliant Wizard Oil", "Dense Sharpening Stone" }, {})
    check("PRIEST", "potion", { "Major Mana Potion" }, { "Mighty Rage Potion" })
    -- outgrown: something you can use does the same job clearly better
    check("WARRIOR", "other", { "Heavy Runecloth Bandage", "Scroll of Agility IV" }, { "Linen Bandage", "Runecloth Bandage", "Scroll of Agility III" })
    check("WARRIOR", "potion", { "Major Healing Potion", "Major Discolored Healing Potion", "Greater Stoneshield Potion", "Free Action Potion", "Swiftness Potion" },
        { "Healing Potion", "Superior Healing Potion", "Lesser Stoneshield Potion", "Rage Potion", "Fire Protection Potion", "Jungle Remedy", "Volatile Rum" })
    check("WARRIOR", "elixir", { "Elixir of Greater Agility", "Elixir of Greater Fortitude", "Elixir of Greater Defense" },   -- as good or cheaper
        { "Elixir of Agility", "Elixir of Defense", "Elixir of Minor Force" })
    check("WARRIOR", "weapon", { "Dense Weightstone", "Elemental Sharpening Stone" }, { "Solid Sharpening Stone", "Rough Weightstone" })
    check("WARRIOR", "food", { "Smoked Desert Dumplings", "Steaming Stag Steak" }, { "Spider Sausage", "Roasted Boar Meat" })
    sim.units.player.level = 16
    check("WARRIOR", "potion", { "Healing Potion", "Discolored Healing Potion" }, { "Greater Healing Potion", "Minor Healing Potion" })
    check("WARRIOR", "elixir", { "Elixir of Lesser Defense" }, { "Elixir of the Mongoose" })
    check("WARRIOR", "food", { "Succulent Pork Ribs" }, { "Goretusk Liver Pie" })
    sim.units.player.level = 60
    -- what the guides name beyond flasks, elixirs, potions and food
    local skill = 0
    env.GetProfessions = function() return nil, 7 end
    env.GetProfessionInfo = function(i) if i == 7 then return "Engineering", 1, skill, 300, 0, 0, 202 end end
    check("WARRIOR", "extra", { "Juju Power", "Juju Might", "R.O.I.D.S.", "Lung Juice Cocktail", "Ground Scorpok Assay", "Whipper Root Tuber",
        "Dragonbreath Chili" }, { "Dark Rune", "Demonic Rune" })
    check("PALADIN", "extra", { "Dark Rune", "Demonic Rune", "Juju Might" }, {})
    check("WARRIOR", "drink", { "Rumsey Rum Black Label" }, { "Rumsey Rum Dark", "Gordok Green Grog" })
    check("WARRIOR", "engineer", { "SAF-T Clever Dynamite", "EZ-Thro Dark Bomb" }, { "Goblin Sapper Charge", "Dense Dynamite" })
    skill = 249
    check("WARRIOR", "engineer", { "Goblin Sapper Charge", "Advanced Target Dummy" }, { "Dense Dynamite" })
    skill = 250
    check("WARRIOR", "engineer", { "Dense Dynamite" }, {})
    env.GetProfessionInfo = function(i) if i == 7 then return "Mining", 1, 300, 300, 0, 0, 186 end end
    check("WARRIOR", "engineer", {}, { "Goblin Sapper Charge" })
    env.GetProfessions = function() error("gone") end
    check("WARRIOR", "engineer", { "Goblin Sapper Charge" }, {})
    env.GetProfessions = function() return nil, 7 end
    sim.units.player.level = 20
    check("WARRIOR", "extra", {}, { "Juju Power", "Lung Juice Cocktail" })
    sim.units.player.level = 60
    t.eq(P.DefaultAmount(12451) .. " " .. P.DefaultAmount(21151), "2 5", "amounts to start with")
    local shownKinds = {}
    for _, kind in ipairs(P.KINDS) do shownKinds[kind] = true end
    for kind in pairs(NS.Consumables) do t.ok(shownKinds[kind], "the page has a group for " .. kind) end
    for _, kind in ipairs(P.KINDS) do t.ok(rawget(NS.L, "PREP_KIND_" .. kind), "with a name: " .. kind) end
    -- the end-of-beta event's items aren't in the live game (user, 2026-12-31)
    for kind, list in pairs(NS.Consumables) do
        for _, x in ipairs(list) do t.ok(not x[3]:find(" of Endless ", 1, true), kind .. ": " .. x[3]) end
    end
    -- the weapons you have: worn, or in a gear set
    local sword, mace = 90001, 90002
    sim.itemInfo[sword] = { classID = 2, subClassID = 7, equipLoc = "INVTYPE_WEAPON" }
    sim.itemInfo[mace] = { classID = 2, subClassID = 4, equipLoc = "INVTYPE_WEAPON" }
    local worn, wornID, setIDs = nil, env.GetInventoryItemID, env.C_EquipmentSet.GetItemIDs
    env.GetInventoryItemID = function(u, slot) if slot == 16 then return worn end return wornID(u, slot) end
    worn = sword
    check("WARRIOR", "weapon", { "Dense Sharpening Stone", "Elemental Sharpening Stone" }, { "Dense Weightstone" })
    worn = mace
    check("WARRIOR", "weapon", { "Dense Weightstone", "Elemental Sharpening Stone" }, { "Dense Sharpening Stone" })
    env.C_EquipmentSet.GetItemIDs = function(id) local ids = setIDs(id) or {}; ids[16] = sword; return ids end
    check("WARRIOR", "weapon", { "Dense Weightstone", "Dense Sharpening Stone" }, {})
    env.C_EquipmentSet.GetItemIDs = setIDs
    local function counts(kind, id, name)
        local slot = m.bags[0][1]
        m.bags[0][1] = m.Stack(id, name, 5)
        local have
        for _, st in ipairs(P:Status("dungeons")) do if st.key == "any:" .. kind then have = st.have end end
        m.bags[0][1] = slot
        return have
    end
    t.eq(counts("weapon", 12404, "Dense Sharpening Stone"), 0, "any stone: not one for another weapon")
    t.eq(counts("weapon", 12643, "Dense Weightstone"), 5, "any stone: the right one")
    env.GetInventoryItemID = wornID
    t.eq(counts("food", 17222, "Spider Sausage"), 5, "any food: last tier's still counts")
    t.eq(counts("food", 2681, "Roasted Boar Meat"), 0, "any food: beginner's food doesn't")
    -- one school of damage in the raid
    offerPlace = "onyxia"
    check("WARRIOR", "potion", { "Greater Fire Protection Potion", "Magic Resistance Potion" }, { "Greater Frost Protection Potion", "Potion of Beast Slaying" })
    offerPlace = "hyjal"
    check("WARRIOR", "potion", { "Greater Fire Protection Potion", "Greater Frost Protection Potion", "Potion of Beast Slaying" }, {})
    offerPlace = "dungeons"
    NS.playerClass = "DRUID"
    t.ok(keys("dungeons"):find("any:weaponx2", 1, true) and keys("hyjal"):find("item:13452x3", 1, true), "druid: its own suggestion")
    NS.playerClass = before
    t.ok(not P.Suits(250337) and P.Suits(13452), "crit next to Intellect is no reason, Mongoose is fine")
    t.ok(P.Suits(15138), "an item Bulwark doesn't know: fine")
    -- "any" counts only what suits the class: Baked Salmon is spell power food
    local function anyFood()
        for _, st in ipairs(P:Status("dungeons")) do if st.key == "any:food" then return st end end
    end
    local salmon = m.bags[0][1]
    m.bags[0][1] = m.Stack(13935, "Baked Salmon", 5)
    t.eq(anyFood().have .. " " .. anyFood().name, "0 Any food with a buff", "warrior: doesn't count")
    t.eq(P:Status("dungeons")[3].name, "Any weapon stone", "a warrior's row says stone")
    NS.playerClass = "PALADIN"
    t.eq(anyFood().have, 5, "paladin: it counts")
    t.eq(P:Status("dungeons")[3].name, "Any weapon oil", "a paladin's says oil")
    NS.playerClass = before
    m.bags[0][1] = salmon
    -- every suggested item suits its class
    for _, class in ipairs({ "WARRIOR", "PALADIN", "DRUID" }) do
        NS.playerClass = class
        for _, place in ipairs({ "hyjal", "onyxia", "dungeons" }) do
            for _, r in ipairs(P:List(place)) do t.ok(not r.item or P.Suits(r.item), class .. ": suggested " .. tostring(r.item)) end
        end
        NS.playerClass = before
    end
    sim.units.player.level = 40
    t.eq(keys("dungeons"), "item:3928x5 any:foodx5 any:weaponx2", "level 40: the best potion usable then")
    t.ok(not keys("hyjal"):find("13510", 1, true), "level 40: no flask")
    sim.units.player.level = 60
    t.ok(not P:IsOwn("hyjal"), "looking doesn't make it an own list")

    ---------------------------------------------------------------- own list
    P:SetPlan("hyjal")
    for _, k in ipairs({ "item:250329", "item:13452", "any:weapon" }) do P:Remove("hyjal", k) end
    t.eq(keys("hyjal"), "item:13510x1 item:13455x5 item:13446x5 any:foodx5", "own list after the first change")
    P:SetAmount("hyjal", "item:13510", 2)
    P:SetAmount("hyjal", "item:13455", 0)
    t.ok(P:Add("hyjal", { set = "Fire" }) and not P:Add("hyjal", { set = "Fire" }), "a thing is on the list once")
    t.eq(keys("hyjal"), "item:13510x2 item:13455x1 item:13446x5 any:foodx5 set:Fire", "amounts changed, never below 1")
    t.ok(P:IsOwn("hyjal") and not P:IsOwn("barrow"), "only this place")

    ---------------------------------------------------------------- where: never seen the bank = the client's count
    sim.items[FLASK] = 1
    env.C_Item.GetItemCount = function(id, bank) return id == FLASK and (bank and 1 or 0) or 0 end
    local st = status("item:13510")
    t.eq(st.have .. "/" .. st.need .. " bank " .. st.bank .. " get " .. st.get, "0/2 bank 1 get 1", "client count")
    t.eq(P.Where(st), "1 in your bank, 1 still to get", "where, in words")

    ---------------------------------------------------------------- at the bank
    m.Put(m.Stack(FLASK, "Flask of the Titans", 4), 6)
    m.Put(m.Stack(HEAL, "Major Healing Potion", 5), 6)
    m.Put(m.Stack(HEAL, "Major Healing Potion", 2), 6)
    m.Put(m.Stack(HEAL, "Major Healing Potion", 3), 0)
    m.Put(m.Stack(FOOD1, "Smoked Desert Dumplings", 2), 6)
    m.Put(m.Stack(FOOD2, "Steaming Stag Steak", 5), 6)
    m.Open()
    local frame = env.BulwarkGearBank
    t.ok(frame:IsShown() and frame.plan:IsShown(), "the panel lists the plan")
    t.eq(frame.plan.title:GetText(), "For Hyjal Summit", "for which place")
    local function shown()
        local out = {}
        for _, r in ipairs(Panel.planRows) do if r:IsShown() then out[#out + 1] = r.name:GetText() .. " " .. r.count:GetText() end end
        return table.concat(out, "; ")
    end
    local function row(name) for _, r in ipairs(Panel.planRows) do if r:IsShown() and r.name:GetText() == name then return r end end end
    t.eq(shown(), "Flask of the Titans 0 of 2 with you, 2 here; Major Healing Potion 3 of 5 with you, 2 here; "
        .. "Any food with a buff 0 of 5 with you, 5 here; Fire 0 of 3 with you, 2 here", "rows")
    t.ok(frame.plan.rest:IsShown() and frame.plan.rest:GetText():find("Greater Stoneshield Potion", 1, true),
        "what this bank doesn't have: " .. tostring(frame.plan.rest:GetText()))
    for _, r in ipairs(Panel.rows) do t.ok(not (r:IsShown() and r.set and r.set.key == "Fire"), "the set isn't listed twice") end

    -- one row: a stack split
    row("Flask of the Titans").take:Click()
    t.ok(not row("Flask of the Titans").take:IsEnabled(), "buttons are off meanwhile")
    run()
    t.eq(table.concat({ m.Units(FLASK) }, "/"), "2/2", "two of the four taken")
    t.eq(Bank.result, "Taken out: 2 x Flask of the Titans.", "result")
    t.ok(not row("Flask of the Titans"), "row gone")
    -- merged onto the stack in the bags: the bags keep their free slots
    local free = Bank.FreeBags()
    row("Major Healing Potion").take:Click(); run()
    t.eq(table.concat({ m.Units(HEAL) }, "/"), "5/5", "topped up to five")
    t.eq(Bank.FreeBags(), free, "onto the same stack")

    -- Not needed, and back
    row("Fire").skip:Click()
    t.ok(not row("Fire") and P:IsSkipped("hyjal", "set:Fire"), "not needed: gone from the panel")
    local listed
    for _, r in ipairs(Panel.rows) do listed = listed or (r:IsShown() and r.set and r.set.key == "Fire") end
    t.ok(listed, "its gear set row is back")
    now = now + 13 * 3600
    t.ok(not P:IsSkipped("hyjal", "set:Fire"), "only for 12 hours")
    P:SetSkipped("hyjal", "set:Fire", true)
    P:SetPlan("hyjal")
    t.ok(not P:IsSkipped("hyjal", "set:Fire"), "choosing the place again starts afresh")

    -- Take all: food from two kinds and the set
    frame.plan.all:Click(); run()
    t.eq(m.Units(FOOD1) + m.Units(FOOD2), 5, "five units of any food")
    t.eq(m.Where(helm) .. " " .. m.Where(boots), "bags bags", "the set too")
    t.ok(Bank.result:find("5 x Any food with a buff", 1, true) and Bank.result:find("Fire Legs", 1, true), "result: " .. Bank.result)
    t.ok(not frame.plan:IsShown(), "nothing left for the bank to give")

    -- not enough room: said before anything moves
    P:SetAmount("hyjal", "item:13510", 200)
    for s = 1, 8 do if not m.bags[0][s] then m.bags[0][s] = m.Item(900 + s, "Junk") end end
    m.Put(m.Stack(FLASK, "Flask of the Titans", 5), 6)
    local moves = m.moves
    P:TakeOut("item:13510")
    t.ok(Bank.job == nil and m.moves == moves and Bank.result:find("Not enough bag space: 1 ", 1, true), "no room: " .. tostring(Bank.result))
    m.bags[0][8] = nil
    P:TakeOut("item:13510"); run()
    t.eq(table.concat({ m.Units(FLASK) }, "/"), "9/0", "4 onto the stacks in the bags, the rest in one new slot")
    -- a stack that doesn't move is reported, not counted
    m.stuck[m.bags[6][3] or {}] = true
    local pot = m.Stack(HEAL, "Major Healing Potion", 5)
    m.bags[6] = { size = 20, [1] = pot }
    m.stuck[pot] = true
    m.bags[0][1] = nil
    P:SetAmount("hyjal", "item:13446", 10)
    P:TakeOut("item:13446"); run()
    t.ok(Bank.result:find("Couldn't be moved: Major Healing Potion", 1, true), "stuck: " .. Bank.result)
    -- the same onto a stack in the bags: what lies there already is no proof
    local bags = m.bags[0]
    m.bags[0] = { size = 8, [1] = m.Stack(HEAL, "Major Healing Potion", 3) }
    P:SetAmount("hyjal", "item:13446", 5)
    P:TakeOut("item:13446"); run()
    t.ok(not Bank.result:find("Taken out", 1, true), "a merge that didn't happen isn't counted: " .. Bank.result)
    m.stuck[pot] = nil
    -- one bank stack filling up three stacks in the bags: three moves from the same slot
    for s = 1, 3 do m.bags[0][s] = m.Stack(HEAL, "Major Healing Potion", 4) end
    P:SetAmount("hyjal", "item:13446", 15)
    P:TakeOut("item:13446"); run()
    t.eq(table.concat({ m.Units(HEAL) }, "/"), "15/2", "three moves from one stack")
    pot.count = 5
    m.bags[0] = bags
    P:SetAmount("hyjal", "item:13446", 10)
    sim:Fire("BAG_UPDATE_DELAYED")

    ---------------------------------------------------------------- closed again: the saved contents
    m.Close()
    t.eq(status("item:13446").bank, 5, "the bank as last seen")
    now = now + 2 * 86400
    t.eq(P.Places(status("item:13446"))[1].age, "seen 2 days ago", "with its age")
    m.bags[6][2], m.bags[0][2] = helm, nil
    for s = 1, 8 do if m.bags[0][s] == helm then m.bags[0][s] = nil end end
    m.Open(); m.Close()
    st = status("set:Fire")
    t.eq(st.have .. " " .. st.bank .. " " .. #st.lost, "1 1 1", "set: with you, in the closed bank, not found")
    t.eq(P.Where(st), "1 in your bank, 1 not found", "in words")

    ---------------------------------------------------------------- Courier
    t.ok(not P.HasCourier(), "no Courier so far")
    P:SetAmount("hyjal", "item:13455", 8)
    local held, orders = {
        [SHIELD] = { ["Me Myself"] = { mail = 1, bags = 0, bank = 0, bagsFree = 0, bankFree = 0 },
                     Kaelen = { mail = 3, bags = 0, bank = 2, bagsFree = 0, bankFree = 0 },
                     Bram = { mail = 0, bags = 4, bank = 0, bagsFree = 0, bankFree = 0 } } }, {}
    env.CourierForever = { me = "Me Myself", realm = "R",
        db = { snapshots = { R = { Kaelen = { at = now - 7200 } } } },
        Inventory = { Holdings = function(_, id) return held[id] or {} end, Data = function() return { bankAt = now, bagsAt = now } end,
                      ItemInfo = function(_, id) return { n = "Item " .. id, i = 1, q = 2 } end },
        Orders = { Open = function() return orders end, Remaining = function(_, o) return o.qty end,
                   Add = function(_, g, qty) local o = { itemID = g.itemID, qty = qty, requester = "Me Myself" }; orders[#orders + 1] = o; return o end } }
    st = status("item:13455")
    t.eq(st.mail .. " " .. st.free .. " " .. st.get, "1 3 4", "mailbox, mailable elsewhere, still to get (soulbound ones don't count)")
    t.eq(P.Where(st), "1 in your mailbox, 3 in Kaelen's mailbox, 2 in Kaelen's bank, and more, 4 still to get", "in words")
    t.eq(P.Places(st)[2].age, "seen 2 h ago", "age of a mailbox")
    t.ok(P.Places(st)[4].text:find("4 on Bram (soulbound", 1, true), "soulbound: said so")
    t.eq(P.CanOrder(st), 3, "order what others can mail")
    t.ok(P:Order(st) and orders[1].itemID == SHIELD and orders[1].qty == 3, "ordered")
    st = status("item:13455")
    t.ok(P.CanOrder(st) == 0 and st.ordered == 3, "not twice")
    t.eq(status("item:13455", true).mail, 0, "the reminder doesn't ask Courier")

    ---------------------------------------------------------------- page
    NS.Window:Open("utilities", "prepare")
    local page
    for _, p in ipairs(NS:GetArea("utilities").pages) do if p.key == "prepare" then page = p end end
    local function names()
        local out = {}
        for _, r in ipairs(page.list.rows) do if r:IsShown() then out[#out + 1] = r.name:GetText() end end
        return table.concat(out, ", ")
    end
    -- missing ones first, what's covered below them with what it is (user: a covered row that isn't there looks like a bug)
    t.ok(names():find("Gear set: Fire.*Any food with a buff"), "missing, then covered: " .. names())
    local food
    for _, r in ipairs(page.list.rows) do if r:IsShown() and r.data.key == "any:food" then food = r end end
    t.eq(food.count:GetText(), "5 / 5", "covered: how many")
    t.eq(food.where:GetText(), "With you: Steaming Stag Steak", "which food counts")
    t.ok(not food.skip:IsShown() and not food.order:IsShown(), "nothing to do about it")
    t.ok(page.card.title:GetText():find("^Still missing: %d$"), "title: " .. page.card.title:GetText())
    t.ok(not page.add:IsShown() and not page.hint:IsShown(), "no editing, no Courier hint while it's there")
    page.list.rows[1].skip:Click()
    local first = page.list.rows[1].name:GetText()
    t.ok(first ~= "Flask of the Titans" and names():find("Flask of the Titans$"), "not needed: at the end: " .. names())
    P:SetSkipped("hyjal", "item:13510", false)
    page.edit:Click()
    t.ok(names():find("Any food with a buff", 1, true) and page.add:IsShown(), "editing: the whole list")
    page.list.rows[1].plus:Click()
    t.eq(P:List("hyjal")[1].n, 200, "never above 200")
    page.list.rows[1].minus:Click()
    t.eq(P:List("hyjal")[1].n, 199, "one less")
    page.list.rows[1].remove:Click()
    t.ok(not P:Has("hyjal", "item:13510"), "removed")
    env.CursorHasItem = function() return true end
    env.GetCursorInfo = function() return "item", 15138 end
    page.add:Click()
    t.ok(P:Has("hyjal", "item:15138"), "an item dropped on Add")
    env.CursorHasItem = function() return false end
    page.add:Click()
    local list = env.Bulwark_DropdownList
    t.eq(list.rows[1].option.label, "Flasks", "the set is on the list: flasks come first")
    list.rows[1]:Click()
    t.ok(list.rows[2].option.row.item, "unfolds")
    -- the tooltip of the entry under the mouse
    local tipped
    local setItem = env.GameTooltip.SetItemByID
    env.GameTooltip.SetItemByID = function(_, id) tipped = id end
    list.rows[1]:GetScript("OnEnter")(list.rows[1])
    t.eq(tipped, nil, "a heading has none")
    list.rows[2]:GetScript("OnEnter")(list.rows[2])
    t.eq(tipped, list.rows[2].option.row.item, "item tooltip in the Add list")
    t.ok(env.GameTooltip:IsShown(), "shown")
    list.rows[2]:GetScript("OnLeave")(list.rows[2])
    t.ok(not env.GameTooltip:IsShown(), "gone with the mouse")
    list.rows[2]:GetScript("OnEnter")(list.rows[2])
    NS.Kit.CloseList()
    t.ok(not env.GameTooltip:IsShown(), "gone with the list")
    page.add:Click()
    env.GameTooltip.SetItemByID = setItem
    -- search: one flat list, what usually isn't offered at the end
    local function labels()
        local out = {}
        for _, r in ipairs(list.rows) do if r:IsShown() then out[#out + 1] = r.option.label end end
        return table.concat(out, "|")
    end
    local function type(text)               -- the client fires OnTextChanged on every change, the simulator doesn't
        list.search:SetText(text)
        list.search:GetScript("OnTextChanged")(list.search, true)
    end
    t.ok(list.search:IsShown(), "a search field")
    type("  STONE ")
    t.ok(labels():find("^Any weapon stone|.*Dense Sharpening Stone.*|Weaker, or not meant for you|.*Solid Sharpening Stone"), "found: " .. labels())
    type("linen")
    t.eq(labels(), "Weaker, or not meant for you|Heavy Linen Bandage|Linen Bandage", "still there when you look for it")
    type("(")
    t.eq(labels(), "Nothing found", "no hit, and no pattern")
    type("imbue")
    t.eq(labels(), "Nothing found", "never what your class can't use")
    type("")
    t.ok(labels():find("Elixirs", 1, true), "emptied: the headings again")
    -- scroll bar: drag the thumb, click beside it
    for _, r in ipairs(list.rows) do if r:IsShown() and r.option.label == "Elixirs" then r:Click() break end end
    t.ok(list.track:IsShown() and list.scroll.rows > 0, "longer than the window")
    local down, top = true, 1000
    list.track.GetTop = function() return top end
    env.IsMouseButtonDown = function() return down end
    local scale = list.track:GetEffectiveScale()
    local function cursor(y) sim.cursor = { 0, (top - y) * scale } end
    local function act(name, ...) local f = list.track:GetScript(name); if f then f(list.track, ...) end end
    cursor(3); act("OnMouseDown", "LeftButton")
    t.eq(list.offset, 0, "grabbing the thumb doesn't move it")
    cursor(3 + list.scroll.room / 2); act("OnUpdate", 0.01)
    t.ok(math.abs(list.offset - list.scroll.rows / 2) <= 1, "half way: " .. list.offset)
    cursor(5000); act("OnUpdate", 0.01)
    t.eq(list.offset, list.scroll.rows, "the end, no further")
    act("OnMouseUp", "LeftButton"); cursor(0); act("OnUpdate", 0.01)
    t.eq(list.offset, list.scroll.rows, "let go")
    cursor(1); act("OnMouseDown", "LeftButton")
    t.eq(list.offset, 0, "a click beside the thumb jumps there")
    down = false; cursor(5000); act("OnUpdate", 0.01)
    t.ok(list.offset == 0 and not list.track:GetScript("OnUpdate"), "released outside the bar: over too")
    for _, r in ipairs(list.rows) do if r:IsShown() and r.option.label == "Elixirs" then r:Click() break end end
    type("iron")
    NS.Kit.CloseList()
    t.eq(list.search:GetText(), "", "closed: the search is gone")
    page.place:Click()
    t.ok(not list.search:IsShown() and labels():find("Hyjal Summit", 1, true), "other lists have none: " .. labels())
    NS.Kit.CloseList()
    page.add:Click()
    local picked = list.rows[2].option.key
    list.rows[2]:Click()
    t.ok(P:Has("hyjal", picked), "picked: " .. picked)
    P:Reset("hyjal")
    t.ok(not P:IsOwn("hyjal"), "back to the suggestion")
    P:SetPlan(nil)
    t.ok(page.text:GetText():find("Choose where", 1, true) and names() == "" and not page.edit:IsShown(), "nothing planned: how it works")
    NS.Window:Toggle()

    ---------------------------------------------------------------- reminder
    local place = { "Hyjal Summit", "raid", 2981 }
    env.GetInstanceInfo = function() return place[1], place[2], 1, "Normal", 40, 0, false, place[3], 5 end
    P:SetPlan("onyxia")
    t.eq(P:Reminder(), nil, "another raid than planned: nothing")
    P:SetPlan("hyjal")
    for _, k in ipairs({ "item:250329", "item:13452", "any:weapon", "any:food", "item:13455" }) do P:Remove("hyjal", k) end
    P:SetAmount("hyjal", "item:13446", 5)
    P:SetAmount("hyjal", "item:13510", 10)
    m.bags[0] = { size = 8, [1] = m.Stack(FLASK, "Flask of the Titans", 5), [2] = m.Stack(FLASK, "Flask of the Titans", 4),
                  [3] = m.Stack(HEAL, "Major Healing Potion", 5) }
    local text = P:Reminder()
    t.eq(text, "Hyjal Summit: didn't come along: Flask of the Titans (9 of 10).", "what didn't come along")
    for s = 1, 8 do local x = m.bags[0][s]; if x and x.id == HEAL then m.bags[0][s] = nil end end
    sim:Advance(3)
    t.eq(P:Reminder(), text, "potions used up during the run: no nagging")
    m.bags[0][8] = m.Stack(FLASK, "Flask of the Titans", 5)
    m.bags[0][7] = m.Stack(FLASK, "Flask of the Titans", 5)
    sim:Advance(3)
    t.eq(P:Reminder(), nil, "fetched after all")
    m.bags[0][7], m.bags[0][8] = nil, nil
    sim:Advance(3); now = now + 600
    t.eq(P:Reminder(), nil, "dropped for good this run")
    now = now + 7200
    t.ok(P:Reminder(), "hours later: a new run")
    P:Dismiss(); sim:Advance(3)
    t.eq(P:Reminder(), nil, "clicked away")
    now = now + 7200
    local plan = NS.AuditScanner:BuildPlan({})
    local tile
    for _, x in ipairs(plan.tiles) do if x.tileKey == "GEAR:PREPARE" then tile = x end end
    t.ok(tile and tile.detail:find("Hyjal Summit", 1, true) and tile.action.type == "run", "an Audit tile")
    NS.AuditRequests:OnClick(tile); sim:Advance(3)
    t.eq(P:Reminder(), nil, "clicking the tile hides it")
    now = now + 7200
    env.BulwarkDB.audit.checkPrepare = false
    for _, x in ipairs(NS.AuditScanner:BuildPlan({}).tiles) do t.ok(x.tileKey ~= "GEAR:PREPARE", "switched off") end
    place[2], place[3] = "party", 329
    P:SetPlan("dungeons")
    t.ok(P:Reminder(), "dungeons: any dungeon")
    place[2] = "none"
    t.eq(P:Reminder(), nil, "not out in the world")
end

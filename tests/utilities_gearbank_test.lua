-- Gear sets in and out of the bank: take out, store (shared pieces stay), the "you're wearing it" question with the
-- default set, swap, missing pieces, space checks, moves that fail, the panel and the Gear page switches.
local H = require("bank_helpers")

return function(sim, t)
    local env = sim.env
    local NS = env.Bulwark
    local Bank, Panel = NS.GearBank, NS.GearBankPanel
    local m = H.Install(sim, { bags = 8, bank = 12 })
    local frame = env.BulwarkGearBank

    -- Tank (worn), Threat (chest in the bags, shares Tank's ring), Fire (4 pieces in the bank + Tank's ring, legs sold),
    -- Nature (2 pieces in the bank)
    local ring = m.Item(1, "Band")
    local tHead, tChest = m.Item(11, "Tank Helm"), m.Item(12, "Tank Plate")
    local dChest = m.Item(21, "Threat Plate")
    local f = { [1] = m.Item(31, "Fire Helm"), [5] = m.Item(32, "Fire Plate"), [8] = m.Item(33, "Fire Boots"),
                [10] = m.Item(34, "Fire Gloves"), [7] = m.Item(35, "Fire Legs"), [11] = ring }
    local n = { [1] = m.Item(41, "Nature Helm"), [5] = m.Item(42, "Nature Plate") }
    m.Wear(ring, 11); m.Wear(tHead, 1); m.Wear(tChest, 5)
    m.Put(dChest, 0)
    for _, slot in ipairs({ 1, 5, 8, 10 }) do m.Put(f[slot], 6) end
    m.Put(n[1], 6); m.Put(n[5], 6)
    m.Set(0, "Tank", { [1] = tHead, [5] = tChest, [11] = ring })
    m.Set(1, "Fire", f)
    m.Set(2, "Threat", { [5] = dChest, [11] = ring })
    m.Set(3, "Nature", n)

    local function where(...)
        local out = {}
        for _, x in ipairs({ ... }) do out[#out + 1] = m.Where(x) or "gone" end
        return table.concat(out, " ")
    end
    local function state(name) local _, byKey = Bank:Read() return byKey[name] end
    local function row(name) for _, r in ipairs(Panel.rows) do if r:IsShown() and r.set and r.set.key == name then return r end end end
    local function run() sim:Advance(15); t.ok(Bank.job == nil, "job over") end

    -- Closed bank: no panel, buttons do nothing
    t.ok(not frame:IsShown(), "no panel away from the bank")
    t.ok(not Bank:TakeOut("Fire"), "nothing to take out away from the bank")
    sim:Slash("/bwk utilities bank")
    t.ok(table.concat(sim.output, "\n"):find("Open your bank first", 1, true), "the command says to open the bank")

    ---------------------------------------------------------------- an unmarked set with pieces in the bank
    m.Open()
    t.ok(frame:IsShown(), "panel opens with the bank")
    local r = row("Fire")
    t.ok(r and r.take:IsShown() and not r.store:IsShown() and not r.swap:IsShown(), "unmarked: only Take out")
    t.ok(not row("Tank") and not row("Threat"), "sets with nothing in the bank aren't listed")
    t.eq(r.places:GetText(), "4 in the bank, 1 worn", "where its pieces are")
    t.ok(r.warn:IsShown() and r.warn:GetText():find("Fire Legs (Legs)", 1, true), "missing piece named: " .. tostring(r.warn:GetText()))
    Bank:Store("Fire")
    t.ok(not Bank.job and not Bank.ask, "an unmarked set can't be stored")

    ---------------------------------------------------------------- take out
    Bank:SetKept("Fire", true)
    Bank:SetKept("Nature", true)
    row("Fire").take:Click()
    t.ok(Bank.job ~= nil, "taking out")
    t.ok(not row("Fire").take:IsEnabled(), "buttons are off meanwhile")
    run()
    t.eq(where(f[1], f[5], f[8], f[10]), "bags bags bags bags", "all four pieces in the bags")
    t.eq(m.moves, 4, "four moves")
    t.ok(Bank.result:find("Taken out: 4.", 1, true) and Bank.result:find("Fire Legs", 1, true), "result: " .. tostring(Bank.result))

    ---------------------------------------------------------------- store: the shared ring stays, no question when it isn't worn
    r = row("Fire")
    t.ok(r.store:IsShown() and not r.take:IsShown(), "now Store instead of Take out")
    r.store:Click()
    t.ok(not Bank.ask, "only the shared ring is worn: no question")
    run()
    t.eq(where(f[1], f[5], f[8], f[10], ring), "bank bank bank bank worn", "stored, the shared ring stays")
    t.ok(Bank.result:find("Stored: 4 from Fire.", 1, true) and Bank.result:find("another set uses it: Band", 1, true), "result: " .. Bank.result)

    ---------------------------------------------------------------- wearing it: change into the default set, then store
    Bank:TakeOut("Fire"); run()
    env.C_EquipmentSet.UseEquipmentSet(1); sim:Advance(1)
    t.eq(where(f[1], f[5], f[8], f[10]), "worn worn worn worn", "wearing Fire")
    row("Fire").store:Click()
    t.ok(Bank.ask and frame.ask:IsShown(), "asks first")
    t.eq(m.Where(f[1]), "worn", "nothing changed yet")
    t.eq(Bank.ask.choice, "Tank", "no default: the first set not kept in the bank")
    for _, s in ipairs(Bank:WearChoices()) do t.ok(s.key ~= "Nature" and s.key ~= "Fire", "never offers a kept set: " .. s.key) end
    frame.ask.cancel:Click()
    t.ok(not Bank.ask and not Bank.job and not frame.ask:IsShown(), "cancel: nothing happens")
    Bank:SetDefault("Threat", true)
    row("Fire").store:Click()
    t.eq(Bank.ask.choice, "Threat", "the default set first")
    t.ok(frame.ask.drop:GetLabel():find("Threat (default)", 1, true), "labelled: " .. frame.ask.drop:GetLabel())
    -- Threat has no helm, boots or gloves: those stay on and are named
    frame.ask.change:Click()
    run()
    t.eq(where(dChest, f[5], f[1]), "worn bank worn", "changed, the chest stored, the helm still worn")
    t.ok(Bank.result:find("Changed into Threat.", 1, true) and Bank.result:find("Still worn, so not stored: Fire Helm (Head)", 1, true),
        "result: " .. Bank.result)
    -- "Only from bags"
    Bank:Store("Fire")
    Bank:Answer("rest"); run()
    t.eq(m.Where(f[1]), "worn", "only from bags: no change of gear")
    t.eq(#m.wearCalls, 2, "UseEquipmentSet only on request")
    -- A default set with a piece gone: said before anything changes
    m.worn[5], m.bags[0][1] = tChest, nil
    Bank:Store("Fire")
    t.ok(frame.ask.warn:IsShown() and frame.ask.warn:GetText():find("Threat Plate", 1, true), "the default's missing piece is named")
    Bank:Answer("cancel")

    ---------------------------------------------------------------- Swap, wearing the old set: change into the new one
    for slot in pairs(m.worn) do m.worn[slot] = nil end
    for s = 1, 8 do m.bags[0][s] = nil end
    for s = 1, 12 do m.bags[6][s] = nil end
    m.Wear(f[1], 1); m.Wear(f[5], 5); m.Put(f[8], 0); m.Put(f[10], 0); m.Put(tHead, 0); m.Put(tChest, 0)
    m.Put(n[1], 6); m.Put(n[5], 6)
    sim:Fire("BAG_UPDATE_DELAYED"); sim:Advance(1)
    t.ok(row("Nature").swap:IsShown(), "Nature is in, Fire is out: Swap")
    t.ok(not row("Fire").swap:IsShown(), "no Swap on the set that's out")
    row("Nature").swap:Click()
    t.eq(Bank.ask and Bank.ask.choice, "Nature", "offers the set being taken out")
    frame.ask.change:Click(); run()
    t.eq(where(n[1], n[5], f[1], f[5], f[8], f[10]), "worn worn bank bank bank bank", "swapped")

    ---------------------------------------------------------------- Swap with full bags: store and take out by turns
    m.worn[1], m.worn[5] = tHead, tChest
    for s = 1, 8 do m.bags[0][s] = nil end
    m.Put(n[1], 0); m.Put(n[5], 0)
    for i = 1, 6 do m.Put(m.Item(900 + i, "Junk " .. i), 0) end
    sim:Fire("BAG_UPDATE_DELAYED"); sim:Advance(1)
    m.sets[1].slots = { [1] = f[1], [5] = f[5] }
    Bank:Swap("Fire", "Nature"); run()
    t.eq(where(f[1], f[5], n[1], n[5]), "bags bags bank bank", "full bags: still swapped")

    ---------------------------------------------------------------- no space: said up front, nothing moves
    local before = m.moves
    m.sets[1].slots = { [8] = f[8], [10] = f[10] }
    sim:Advance(1)
    t.ok(not Bank:TakeOut("Fire"), "bags full: refused")
    t.eq(m.moves, before, "nothing moved")
    t.ok(Bank.result:find("Not enough bag space: 2 free slots needed, you have 0", 1, true), "says so: " .. Bank.result)

    ---------------------------------------------------------------- a move the server refuses isn't counted
    for s = 1, 8 do m.bags[0][s] = nil end
    m.stuck[f[8]] = true
    Bank:TakeOut("Fire"); run()
    t.eq(where(f[8], f[10]), "bank bags", "the other piece still comes out")
    t.ok(Bank.result:find("Taken out: 1.", 1, true) and Bank.result:find("Couldn't be moved: Fire Boots", 1, true), "result: " .. Bank.result)
    m.stuck[f[8]] = nil

    ---------------------------------------------------------------- the client gives no bank locations: found by item
    m.noLocations = true
    t.eq(#state("Fire").bank, 1, "piece found without a location")
    t.eq(#state("Fire").missing, 0, "and not called missing")
    Bank:TakeOut("Fire"); run()
    t.eq(m.Where(f[8]), "bags", "taken out all the same")
    m.noLocations = false

    ---------------------------------------------------------------- the bank closes mid-job
    Bank:Store("Fire")
    t.ok(Bank.job ~= nil, "storing")
    m.Close()
    t.ok(Bank.job == nil and Bank.result:find("the bank closed", 1, true), "stopped: " .. tostring(Bank.result))
    t.ok(not frame:IsShown(), "panel gone")
    m.cursor = nil

    ---------------------------------------------------------------- in combat no change of gear
    m.Open()
    m.worn[8] = f[8]
    for s = 1, 8 do if m.bags[0][s] == f[8] then m.bags[0][s] = nil end end
    for s = 1, 12 do if m.bags[6][s] == f[8] then m.bags[6][s] = nil end end
    Bank:Store("Fire")
    t.ok(Bank.ask ~= nil, "asks")
    local calls = #m.wearCalls
    env.InCombatLockdown = function() return true end
    Bank:Answer("change"); sim:Advance(2)
    env.InCombatLockdown = function() return false end
    t.eq(#m.wearCalls, calls, "no change in combat")
    t.eq(Bank.result, NS.L["BANK_COMBAT"], "refused before anything moves")

    ---------------------------------------------------------------- x and fold; the command brings it back
    frame.close:Click()
    t.ok(not frame:IsShown(), "x hides the panel")
    Bank:SetKept("Tank", false)
    t.ok(not frame:IsShown(), "and it stays hidden")
    sim:Slash("/bwk utilities bank")
    t.ok(frame:IsShown(), "the command shows it again")
    frame.header:Click()
    t.ok(NS.char.gear.bankFolded and not row("Fire"), "folded to its title")
    m.Close(); m.Open()
    t.ok(frame:IsShown() and not row("Fire"), "still folded next visit")
    frame.header:Click()
    t.ok(row("Fire"), "unfolded")

    ---------------------------------------------------------------- beside Courier's panel
    local courier = env.CreateFrame("Frame", "CourierForeverBank", env.UIParent)
    courier.GetBottom = function() return 700 end
    courier:Show()
    Panel:Refresh()
    local _, rel, relPoint = frame:GetPoint(1)
    t.ok(rel == courier and relPoint == "BOTTOMLEFT", "below Courier's panel")
    courier.GetBottom = function() return 20 end
    Panel:Refresh()
    _, rel, relPoint = frame:GetPoint(1)
    t.ok(rel == courier and relPoint == "TOPRIGHT", "beside it when there's no room below")

    ---------------------------------------------------------------- Gear page switches
    sim:Slash("/bwk")
    NS.Window:Select("utilities", "gear")
    local page
    for _, p in ipairs(NS:GetArea("utilities").pages) do if p.key == "gear" then page = p end end
    page.selected = "Fire"; page:refresh()
    t.ok(page.keep:GetChecked() and not page.default:GetChecked(), "Fire: kept in the bank")
    page.default:Click()
    t.ok(not Bank:IsKept("Fire") and Bank:DefaultSet() == "Fire", "default set and kept in the bank exclude each other")
    page.keep:Click()
    t.ok(Bank:IsKept("Fire") and Bank:DefaultSet() == nil, "the other way round too")

    ---------------------------------------------------------------- Ignore this set
    page.ignore:Click()
    t.ok(Bank:IsIgnored("Fire") and not Bank:IsKept("Fire") and not page.keep:GetChecked(), "ignored: no longer kept in the bank")
    t.ok(not row("Fire"), "and gone from the panel")
    page.keep:Click()
    t.ok(Bank:IsKept("Fire") and not Bank:IsIgnored("Fire") and not page.ignore:GetChecked(), "kept again: not ignored")
    -- Wearing Fire, whose boots a special set uses as well: they stay for it, until it's ignored
    for s = 1, 8 do m.bags[0][s] = nil end
    for s = 1, 12 do m.bags[6][s] = nil end
    for slot in pairs(m.worn) do m.worn[slot] = nil end
    m.sets[1].slots = { [1] = f[1], [8] = f[8] }
    m.Set(4, "Special", { [8] = f[8] })
    m.Wear(f[1], 1); m.Put(f[8], 0)
    local function offered() for _, s in ipairs(Bank:WearChoices()) do if s.key == "Special" then return true end end return false end
    Bank:Store("Fire")
    t.ok(offered(), "a normal set is offered")
    t.eq(#state("Fire").shared, 1, "and its boots stay")
    Bank:SetIgnored("Special", true)
    t.eq(#state("Fire").shared, 0, "ignored: nothing stays behind for it")
    Bank:Store("Fire")
    t.ok(Bank.ask and not offered(), "ignored: not offered")
    Bank:Answer("cancel")
    Bank:SetDefault("Special", true)
    t.ok(not Bank:IsIgnored("Special"), "making it the default stops ignoring it")

    ---------------------------------------------------------------- many shared pieces: a count, not a list of names
    m.sets[1].slots, m.sets[4].slots = { [1] = f[1] }, {}
    for slot = 5, 8 do
        local x = m.Item(500 + slot, "Shared " .. slot)
        m.Put(x, 0)
        m.sets[1].slots[slot], m.sets[4].slots[slot] = x, x
    end
    Bank:Store("Fire"); Bank:Answer("rest"); run()
    t.ok(Bank.result:find("4 pieces stay with you", 1, true) and not Bank.result:find("Shared 5", 1, true), "result: " .. Bank.result)

    ---------------------------------------------------------------- [in-game] the question's buttons ended short of the list above
    local ask = frame.ask
    t.eq(ask.change:GetWidth() + ask.rest:GetWidth() + ask.cancel:GetWidth() + 12, ask.drop:GetWidth(), "buttons as wide as the list")
    m.Close()
end

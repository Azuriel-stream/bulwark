-- Carrot on a Stick (Areas/Audit/Carrot.lua): green tile when mounted with it in the bags (click = equip into the
-- chosen slot, the old trinket remembered), orange tile a few seconds after dismounting with it on (click = list of
-- bag trinkets, the old one first), nothing in combat / dead / on a taxi / option off; equips checked afterwards.
return function(sim, t)
    local CARROT, HOJ, WATCH, CHARM, BREAD = 11122, 11815, 2820, 1404, 4540

    local function setup(s)
        s.itemNames[CARROT] = "Carrot on a Stick"
        s.itemNames[HOJ] = "Hand of Justice"
        s.itemNames[WATCH] = "Nifty Stopwatch"
        s.itemNames[CHARM] = "Alarm-O-Bot"   -- sorts before the remembered ones: the sort must put those first
        s.itemNames[BREAD] = "Tough Hunk of Bread"
        for _, id in ipairs({ CARROT, HOJ, WATCH, CHARM }) do
            s.itemInfo[id] = { classID = 4, subClassID = 0, equipLoc = "INVTYPE_TRINKET" }
        end
        s.itemInfo[BREAD] = { classID = 0, subClassID = 5, equipLoc = "" }
        s.equipped[13] = "|cff0070dd|Hitem:" .. HOJ .. "::::::::|h[Hand of Justice]|h|r"
        s.equipped[14] = "|cff1eff00|Hitem:" .. WATCH .. "::::::::|h[Nifty Stopwatch]|h|r"
        s.bags[0] = { size = 16, [2] = BREAD, [3] = CARROT, [7] = CHARM }
    end
    local function frames(w) return w.env.Bulwark.AuditCarrot:GetFrames() end
    local function shown(w)
        local frame, tile = frames(w)
        return frame:IsShown() and tile.state or nil
    end
    local function mount(w, on)
        w.mounted = on
        w:Fire("PLAYER_MOUNT_DISPLAY_CHANGED")
        w:Advance(1)
    end
    local function slotID(w, slot) return w.env.GetInventoryItemID("player", slot) end
    local function printed(w, text)
        for _, line in ipairs(w.output) do
            if tostring(line):find(text, 1, true) then return true end
        end
        return false
    end

    local w = t.fresh(setup)
    w:Advance(1)
    t.eq(shown(w), nil, "on foot, Carrot in the bags (not worn): no tile")

    ------------------------------------------------------------------ mounted: green tile, click puts it on
    mount(w, true)
    t.eq(shown(w), "puton", "mounted with the Carrot in the bags: put-on tile")
    local _, tile = frames(w)
    tile:Click()
    w:Advance(2)
    t.eq(slotID(w, 14), CARROT, "Carrot in the default slot 14")
    t.eq(w.env.BulwarkCharDB.carrotPrev.itemID, WATCH, "the replaced trinket is remembered")
    t.eq(shown(w), nil, "mounted and wearing it: no tile")

    ------------------------------------------------------------------ dismount: the swap tile waits a few seconds
    mount(w, false)
    t.eq(shown(w), nil, "just dismounted: no tile yet")
    w:Advance(2)
    t.eq(shown(w), nil, "3 s on foot: still waiting")
    w:Advance(2)
    t.eq(shown(w), "swap", "after a few seconds on foot with the Carrot on: swap tile")

    -- a quick hop off and back on never shows it
    mount(w, true)
    t.eq(shown(w), nil, "mounted again: swap tile gone (wearing it)")
    mount(w, false)

    -- the list: remembered trinket first, then the others; no Carrot, no worn trinket, no bread
    local options = w.env.Bulwark.AuditCarrot.SwapOptions()
    t.ok(options[1].header, "list starts with its header")
    t.eq(options[2].key, WATCH, "the trinket the Carrot replaced comes first")
    t.ok(options[2].label:find("was here", 1, true), "and says so")
    t.eq(options[3].key, CHARM, "then the other bag trinkets")
    t.eq(#options, 3, "no Carrot, no worn trinket, no food in the list")

    w:Advance(5)
    t.eq(shown(w), "swap", "swap tile back after the wait")
    tile:Click()
    t.ok(w.env.Bulwark.Kit.IsListOpen(tile), "click opens the trinket list")
    local picked = false
    for _, row in ipairs(w.env.Bulwark_DropdownList.rows) do
        if row.option and row.option.key == WATCH and row:IsShown() then row:Click(); picked = true end
    end
    t.ok(picked, "list row for the old trinket")
    w:Advance(2)
    t.eq(slotID(w, 14), WATCH, "old trinket back in the Carrot's slot")
    t.eq(shown(w), nil, "Carrot off: no tile")

    ------------------------------------------------------------------ blockers: combat, taxi, dead, option
    mount(w, true)
    t.eq(shown(w), "puton", "mounted again: put-on tile")
    w:EnterCombat()
    t.eq(shown(w), nil, "combat hides it at once")
    w:Fire("BAG_UPDATE_DELAYED"); w:Advance(1)
    t.eq(shown(w), nil, "a refresh in combat keeps it hidden")
    local calls = #w.equipCalls
    w.env.Bulwark.AuditCarrot.PutOn()
    t.eq(#w.equipCalls, calls, "no equip attempt in combat")
    t.ok(printed(w, "can't be changed in combat"), "says why")
    w:LeaveCombat()
    w:Advance(1)
    t.eq(shown(w), "puton", "back after combat")

    w.env.BulwarkDB.audit.carrot = false
    w.env.Bulwark.AuditCarrot:Changed(); w:Advance(1)
    t.eq(shown(w), nil, "option off: no tile")
    w.env.BulwarkDB.audit.carrot = true

    -- slot 13 chosen
    w.env.BulwarkDB.audit.carrotSlot = 13
    w.env.Bulwark.AuditCarrot:Changed(); w:Advance(1)
    tile:Click()
    w:Advance(2)
    t.eq(slotID(w, 13), CARROT, "Carrot into slot 13 when chosen")
    t.eq(w.env.BulwarkCharDB.carrotPrev.itemID, HOJ, "Hand of Justice remembered")

    -- flight path: no tile on the taxi; after landing the swap tile still waits
    w.mounted, w.onTaxi = false, true
    w:Fire("PLAYER_CONTROL_LOST"); w:Advance(10)
    t.eq(shown(w), nil, "on a flight path: no tile")
    w.onTaxi = false
    w:Fire("PLAYER_CONTROL_GAINED"); w:Advance(1)
    t.eq(shown(w), nil, "just landed: waiting")
    w:Advance(5)
    t.eq(shown(w), "swap", "landed a few seconds ago: swap tile")

    ------------------------------------------------------------------ a failed equip is reported
    w.equipItem = function() end
    tile:Click()   -- opens the list
    local options2 = w.env.Bulwark.AuditCarrot.SwapOptions()
    t.eq(options2[2].key, HOJ, "the remembered trinket first again")
    w.env.Bulwark.Kit.CloseList()
    for _, row in ipairs(w.env.Bulwark_DropdownList.rows) do
        if row.option and row.option.key == HOJ then row:Click() end
    end
    w:Advance(2)
    t.ok(printed(w, "Couldn't put Hand of Justice into trinket slot 13"), "failed equip printed")

    ------------------------------------------------------------------ no Carrot at all: never a tile; window preview
    local n = t.fresh(function(s) setup(s); s.bags[0][3] = nil end)
    n.mounted = true
    n:Fire("PLAYER_MOUNT_DISPLAY_CHANGED"); n:Advance(1)
    t.eq(shown(n), nil, "mounted without a Carrot: no tile")
    n:Slash("/bwk audit")
    n:Advance(1)
    t.eq(shown(n), "puton", "Audit tab open: sample tile")
    n:Slash("/bwk")
    n:Advance(1)
    t.eq(shown(n), nil, "window closed: sample gone")

    ------------------------------------------------------------------ automatic (audit.carrotAuto)
    local a = t.fresh(setup)
    local CR = a.env.Bulwark.AuditCarrot
    a.env.BulwarkDB.audit.carrotAuto = true
    a.env.BulwarkDB.fieldTests.on = true
    CR:Changed(); a:Advance(1)
    local function calls() return #a.equipCalls end
    local function combatCalls()
        local n2 = 0
        for _, c in ipairs(a.equipCalls) do if c.combat then n2 = n2 + 1 end end
        return n2
    end
    local function removeFromBags(id)
        for _, contents in pairs(a.bags) do
            for s = 1, contents.size or 0 do if contents[s] == id then contents[s] = nil end end
        end
        a:Fire("BAG_UPDATE_DELAYED")
    end
    t.eq(calls(), 0, "auto, on foot, Carrot in the bags: nothing equipped")

    -- mount: on at once, no tile; the old trinket remembered as Bulwark's to put back
    mount(a, true)
    t.eq(slotID(a, 14), CARROT, "auto: mounting puts the Carrot on")
    t.eq(shown(a), nil, "auto: no tile while it does")
    t.eq(a.env.BulwarkCharDB.carrotPrev.itemID, WATCH, "auto: replaced trinket remembered")
    t.eq(a.env.BulwarkCharDB.carrotPrev.auto, true, "auto: and marked as Bulwark's to put back")

    -- quick hop off and on: no swap
    local before = calls()
    mount(a, false)
    a:Advance(1)
    t.eq(slotID(a, 14), CARROT, "auto: 2 s on foot, still the Carrot (default wait 3 s)")
    mount(a, true)
    a:Advance(5)
    t.eq(calls(), before, "auto: a quick hop off and back on swaps nothing")

    -- on foot past the wait: the old trinket back, no tile
    mount(a, false)
    a:Advance(3)
    t.eq(slotID(a, 14), WATCH, "auto: old trinket back after the wait")
    a:Advance(5)
    t.eq(shown(a), nil, "auto: no tile afterwards")
    t.eq(a.env.BulwarkCharDB.carrotPrev.auto, nil, "auto: nothing left to put back")

    -- a cast in progress (gathering) is waited out
    mount(a, true)
    t.eq(slotID(a, 14), CARROT, "auto: on again")
    a.casting = "Herb Gathering"
    mount(a, false)
    a:Advance(5)
    t.eq(slotID(a, 14), CARROT, "auto: no swap during a cast")
    t.eq(CR.State(), nil, "auto: state while casting")
    a.casting = nil
    a:Fire("UNIT_SPELLCAST_STOP", "player"); a:Advance(1)
    t.eq(slotID(a, 14), WATCH, "auto: swap right after the cast ends")
    a:Advance(2)

    -- remounting is a 3 s cast: started within the wait, nothing swaps, even if the mount shows up a moment after
    -- the cast ends
    mount(a, true)
    t.eq(slotID(a, 14), CARROT, "auto: on for the remount test")
    local beforeRemount = calls()
    mount(a, false)                                   -- t = 1
    a.casting = "Summon Warhorse"; a:Advance(3)       -- t = 4: past the wait, still casting
    a.casting = nil
    a:Fire("UNIT_SPELLCAST_STOP", "player"); a:Advance(0.3)
    a.mounted = true
    a:Fire("PLAYER_MOUNT_DISPLAY_CHANGED"); a:Advance(3)
    t.eq(slotID(a, 14), CARROT, "auto: remount started within the wait: Carrot kept")
    t.eq(calls(), beforeRemount, "auto: and no swap at all")
    mount(a, false); a:Advance(5)
    t.eq(slotID(a, 14), WATCH, "auto: back after a normal wait")
    a:Advance(2)

    -- Charge from the mount: dismount and combat together -> waits for the end of combat, then at once
    mount(a, true)
    a.mounted = false
    a:EnterCombat()
    a:Fire("PLAYER_MOUNT_DISPLAY_CHANGED")
    a:Advance(10)
    t.eq(slotID(a, 14), CARROT, "auto: in combat the Carrot stays")
    t.eq(combatCalls(), 0, "auto: never an equip attempt in combat")
    t.eq(shown(a), nil, "auto: no tile in combat")
    a:LeaveCombat(); a:Advance(1)
    t.eq(slotID(a, 14), WATCH, "auto: old trinket back right after combat")
    a:Advance(2)

    -- attacked while riding, combat ends still mounted: keep it
    mount(a, true)
    a:EnterCombat(); a:Advance(5)
    a:LeaveCombat(); a:Advance(5)
    t.eq(slotID(a, 14), CARROT, "auto: rode out of the fight: Carrot kept")

    -- taken off by hand while mounted: left off for this ride (never fight the player)
    a.equipItem(WATCH, 14); a:Advance(1)
    t.eq(slotID(a, 14), WATCH, "auto: taken off by hand")
    a:Advance(5)
    t.eq(slotID(a, 14), WATCH, "auto: not put straight back on")
    t.eq(shown(a), "puton", "auto: the green tile is still there to click")
    mount(a, false); a:Advance(5)
    t.eq(shown(a), nil, "auto: nothing on foot afterwards")

    -- /bwk carrot off (pull macro) while mounted: old trinket now, not re-equipped while still mounted
    mount(a, true)
    t.eq(slotID(a, 14), CARROT, "auto: next ride puts it on again")
    a:Slash("/bwk carrot off")
    t.eq(slotID(a, 14), WATCH, "macro: old trinket back at once")
    a:Advance(5)
    t.ok(not printed(a, "Couldn't put Carrot on a Stick"), "macro right after mounting: the put-on's check doesn't misfire")
    t.eq(slotID(a, 14), WATCH, "macro: not put back on while still mounted")
    local quiet = #a.output
    a:Slash("/bwk carrot off")
    t.eq(#a.output, quiet, "macro: quiet when the Carrot isn't on")
    mount(a, false); a:Advance(5)

    -- spamming the pull macro (in-game 2026-12-05: a second request while the first was on its way undid it):
    -- one swap at a time
    a:Advance(2)
    mount(a, true)
    a:Advance(2)
    t.eq(slotID(a, 14), CARROT, "spam: Carrot on")
    local realEquip = a.equipItem
    local inFlight = {}
    a.equipItem = function(item, slot)        -- the server hasn't answered yet
        table.insert(a.equipCalls, { item = item, slot = slot })
        inFlight[#inFlight + 1] = { item, slot }
    end
    local n0 = calls()
    a:Slash("/bwk carrot off"); a:Advance(0.2)
    a:Slash("/bwk carrot off"); a:Advance(0.2)
    a:Slash("/bwk carrot off")
    t.eq(calls() - n0, 1, "spam: one swap request, the other presses ignored while it's on its way")
    a.equipItem = realEquip
    for _, q in ipairs(inFlight) do realEquip(q[1], q[2]) end
    a:Advance(2)
    t.eq(slotID(a, 14), WATCH, "spam: the old trinket on")

    -- a locked slot (a swap on its way from elsewhere): no request until it's free
    mount(a, false); a:Advance(5)
    mount(a, true); a:Advance(2)
    t.eq(slotID(a, 14), CARROT, "lock: Carrot on")
    a.lockedSlots[14] = true
    local n1 = calls()
    a:Slash("/bwk carrot off")
    t.eq(calls(), n1, "lock: no request while the slot is locked")
    a.lockedSlots[14] = nil
    a:Slash("/bwk carrot off")
    t.eq(slotID(a, 14), WATCH, "lock: swaps once it's free")
    mount(a, false); a:Advance(5)

    -- the wait setting: 0 = at once
    a.env.BulwarkDB.audit.carrotWait = 0
    mount(a, true)
    mount(a, false)
    t.eq(slotID(a, 14), WATCH, "auto: wait 0 swaps back right away")
    a.env.BulwarkDB.audit.carrotWait = 3

    -- remounting while that swap is still being checked: the put-on follows the check (not lost)
    mount(a, true)
    t.eq(slotID(a, 14), WATCH, "auto: remount during a swap's check: waits for it")
    a:Advance(2)
    t.eq(slotID(a, 14), CARROT, "auto: then on")
    mount(a, false); a:Advance(5)
    t.eq(slotID(a, 14), WATCH, "auto: and back again")
    a:Advance(2)

    -- the loot window (mining right after dismounting, in-game 2026-12-05) is waited out like a cast
    mount(a, true)
    a:Advance(2)
    mount(a, false)
    a:Fire("LOOT_OPENED", false, false); a:Advance(5)
    t.eq(slotID(a, 14), CARROT, "auto: no swap while the loot window is open")
    t.eq(select(2, CR.State()), "looting", "auto: status says why")
    a:Fire("LOOT_CLOSED"); a:Advance(1)
    t.eq(slotID(a, 14), WATCH, "auto: swap right after looting")
    a:Advance(2)

    -- a swap back the game refuses: retried quietly 2 s later, up to 3 tries; then the game's reason is printed and
    -- the tile takes over
    mount(a, true)
    a:Advance(2)
    local equip = a.equipItem
    local tries0 = calls()
    local function refuse(item, slot)
        table.insert(a.equipCalls, { item = item, slot = slot })
        a:Fire("UI_ERROR_MESSAGE", 50, "Another action is in progress")
    end
    a.equipItem = refuse
    mount(a, false)
    a:Advance(5)
    t.eq(calls() - tries0, 1, "refused: first try")
    t.ok(not printed(a, "Couldn't put Nifty"), "refused once: nothing printed yet (retrying)")
    a:Advance(10)
    t.eq(calls() - tries0, 3, "refused: three tries in all")
    t.ok(printed(a, "Couldn't put Nifty Stopwatch into trinket slot 14 (the game said: Another action is in progress)"),
        "auto: then the failure is printed with the game's reason")
    t.eq(shown(a), "swap", "auto: then the swap tile")
    local n3 = calls()
    a:Advance(10)
    t.eq(calls(), n3, "auto: no retry loop")
    a.equipItem = equip
    a:Slash("/bwk carrot off")
    t.eq(slotID(a, 14), WATCH, "macro also works on foot")
    a:Advance(2)

    -- refused once (a cast just starting), fine on the retry: back, nothing printed
    mount(a, true)
    a:Advance(2)
    local refusedOnce = false
    a.equipItem = function(item, slot)
        if refusedOnce then return equip(item, slot) end
        refusedOnce = true
        refuse(item, slot)
    end
    local outBefore = #a.output
    mount(a, false)
    a:Advance(8)
    t.eq(slotID(a, 14), WATCH, "refused once: back on the retry")
    local quietRetry = true
    for i = outBefore + 1, #a.output do
        if tostring(a.output[i]):find("Couldn't put", 1, true) then quietRetry = false end
    end
    t.ok(quietRetry, "refused once: no failure message")
    a.equipItem = equip
    a:Advance(2)

    -- the old trinket is gone from the bags: the tile, no automatic swap
    mount(a, true)
    t.eq(slotID(a, 14), CARROT, "auto: on for the next ride")
    removeFromBags(WATCH)
    mount(a, false)
    a:Advance(3)
    t.eq(slotID(a, 14), CARROT, "auto: old trinket not in the bags: no swap")
    a:Advance(2)
    t.eq(shown(a), "swap", "auto: the tile lists what there is")
    a:Slash("/bwk carrot off")
    t.ok(printed(a, "isn't in your bags"), "macro: says the old trinket is missing")

    -- the status line mentions automatic
    a:Slash("/bwk audit carrot")
    t.ok(printed(a, "Automatic swaps on"), "status mentions automatic")

    -- a Carrot Bulwark didn't put on (tile click with automatic off) is yours: no automatic swap back
    local b = t.fresh(setup)
    mount(b, true)
    local _, btile = frames(b)
    btile:Click(); b:Advance(2)
    t.eq(slotID(b, 14), CARROT, "tiles mode: put on by a click")
    t.eq(b.env.BulwarkCharDB.carrotPrev.auto, nil, "tiles mode: not marked for an automatic swap back")
    b.env.BulwarkDB.audit.carrotAuto = true
    b.env.Bulwark.AuditCarrot:Changed()
    mount(b, false); b:Advance(5)
    t.eq(slotID(b, 14), CARROT, "auto turned on later: leaves a Carrot it didn't put on")
    t.eq(shown(b), "swap", "auto turned on later: the swap tile instead")

    -- automatic never kicks in with the feature off
    local o = t.fresh(setup)
    o.env.BulwarkDB.audit.carrotAuto = true
    o.env.BulwarkDB.audit.carrot = false
    o.env.Bulwark.AuditCarrot:Changed(); o:Advance(1)
    mount(o, true)
    t.eq(#o.equipCalls, 0, "feature off: no automatic swap")
end

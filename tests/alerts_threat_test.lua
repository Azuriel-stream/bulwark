-- Alerts stay quiet when nobody has to act (user, 2026-12-29): CC / disarm while every fighting mob in view is held
-- safely; missed abilities on a mob another tank holds. Unknown threat = the alert goes out.
return function(_, t)
    local sim = t.fresh(function(s)
        s.units.party2 = { name = "Second", surname = "Shield", class = "WARRIOR", guid = "Player-1-00000003", friendly = true }
    end)
    local NS = sim.env.Bulwark
    local cfg, Threat, U = NS.db.alerts, NS.AlertsThreat, sim.units
    t.eq(cfg.quietCC, true, "on by default")

    local function chat(fn)
        local before = #sim.chat
        fn()
        sim:Advance(0.01)
        return #sim.chat - before
    end
    local function stun(text)
        sim:Fire("LOSS_OF_CONTROL_UPDATE", "player")
        sim:Advance(10)
        return chat(function() sim:Fire("UI_ERROR_MESSAGE", 51, text or "Can't do that while stunned") end)
    end
    local function press() return chat(function() sim:Fire("UI_ERROR_MESSAGE", 51, "Can't do that while stunned") end) end
    local n = 0
    local function avoid(spellID, action)
        n = n + 1
        sim:Advance(2)
        return chat(function()
            sim:Fire("UNIT_SPELLCAST_SENT", "player", "Defias Pillager", "Cast-" .. n, spellID)
            sim:Fire("UNIT_COMBAT", "target", action or "DODGE", "", 0, 1)
        end)
    end

    U.player.leadOn, U.party1.threatOn, U.party2.threatOn = {}, {}, {}
    sim:EnterCombat()

    -- 1. No nameplates: only the target would be known, so the stun is announced.
    U.player.leadOn.target = 0
    t.eq(stun(), 1, "no nameplates: announced")

    -- 2. Two mobs, both solid: quiet; stun and disarm alike.
    U.nameplate1 = { name = "A", friendly = false, fighting = true }
    U.nameplate2 = { name = "B", friendly = false, fighting = true }
    U.player.leadOn.nameplate1, U.player.leadOn.nameplate2 = 0, 0
    t.eq(stun(), 0, "solid on both: quiet")
    t.eq(stun("You are disarmed"), 0, "disarm too")
    t.eq(stun("Can't do that while feared"), 0, "fear too")

    -- 3. The same stun, the lead shrinks: the next key press announces it, once.
    t.eq(stun(), 0, "quiet at first")
    U.player.leadOn.nameplate2 = 1
    t.eq(press(), 1, "lead shrinks during the stun: announced")
    t.eq(press(), 0, "only once")

    -- 4. Every state but 0 announces, whatever the target's lead is.
    for lead = 1, 3 do
        U.player.leadOn.nameplate2 = lead
        t.eq(stun(), 1, "lead state " .. lead .. " on one mob: announced")
    end

    -- 5. The second mob is on someone else: a healer = announced, another tank = quiet.
    U.party1.threatOn.nameplate2 = 3
    t.eq(stun(), 1, "mob on the healer: announced")
    U.party1.threatOn.nameplate2, U.party2.threatOn.nameplate2 = 1, 3
    t.eq(stun(), 1, "mob on a warrior who isn't known as a tank: announced")
    U.party2.role = "TANK"
    t.eq(stun(), 0, "mob on the other tank: quiet")

    -- 6. Unknown threat: announced. Idle, dead and friendly units don't count.
    U.nameplate1.secretThreatState = true
    t.eq(stun(), 1, "secret threat: announced")
    U.nameplate1.secretThreatState = nil
    U.nameplate3 = { name = "Idle", friendly = false }
    U.nameplate4 = { name = "Dead", friendly = false, fighting = true, dead = true }
    U.nameplate5 = { name = "Friend", friendly = true, fighting = true }
    t.eq(stun(), 0, "idle, dead, friendly: ignored")
    U.nameplate3.fighting = true
    t.eq(stun(), 1, "it joins and isn't on your list yet: announced")
    U.nameplate3 = nil

    -- 7. Option off: as before. A test always goes out.
    cfg.quietCC = false
    t.eq(stun(), 1, "option off: announced")
    cfg.quietCC = true
    sim:Advance(10)
    t.eq(chat(function() sim:Slash("/bwk alerts test cc") end), 1, "the test button isn't held back")

    -- 8. A dodge on a mob another tank holds.
    U.player.leadOn.target = 3
    U.party2.role = nil
    t.eq(avoid(7386), 1, "nobody known holds it: announced")
    U.party1.threatOn.target = 3
    t.eq(avoid(7386), 1, "on the healer: announced")
    U.party1.threatOn.target, U.party2.threatOn.target = 0, 3
    t.eq(avoid(7386), 1, "on a warrior who isn't known as a tank: announced")
    U.party2.role = "TANK"
    t.eq(avoid(7386), 0, "tank role: quiet")
    t.eq(avoid(355, "RESIST"), 1, "a taunt is always announced")
    U.party2.threatOn.target = 2
    t.eq(avoid(7386), 0, "tanking, but not the highest threat: quiet")
    U.party2.threatOn.target = 1
    t.eq(avoid(7386), 1, "high threat but not tanking: announced")
    U.party2.threatOn.target = 3
    U.target.secretThreatState = true
    t.eq(avoid(7386), 1, "secret: announced")
    U.target.secretThreatState = nil
    cfg.quietWhenThreatSolid = false
    t.eq(avoid(7386), 1, "option off: announced")
    cfg.quietWhenThreatSolid = true

    -- 9. Known as a tank by the raid's main tank assignment or Marking's team.
    U.party2.role = "DAMAGER"
    t.ok(not Threat.IsTank("party2"), "damage dealer")
    U.party2.assignment = "MAINTANK"
    t.ok(Threat.IsTank("party2"), "main tank")
    U.party2.assignment = nil
    NS.Marking.Team:Rows()[1].role, NS.Marking.Team:Rows()[1].player = "TANK", "Second Shield"
    t.ok(Threat.IsTank("party2") and not Threat.IsTank("party1"), "tank row in Marking's team")

    -- Threat whispers: never to another tank, however it's known; the healer still gets one.
    U.player.threat = { true, 3, 100, 100, 10000 }
    U.party2.threat = { false, 1, 95, 95, 9500 }
    local function whispered()
        local from, names = #sim.chat, {}
        sim:Fire("PLAYER_REGEN_DISABLED")   -- a new fight: resets the time between whispers
        sim:Advance(1.1)
        for i = from + 1, #sim.chat do
            if sim.chat[i].channel == "WHISPER" and sim.chat[i].msg:find("Careful") then
                names[#names + 1] = sim.chat[i].target
            end
        end
        table.sort(names)
        return table.concat(names, ", ")
    end
    t.eq(whispered(), "Lumen Brightwater", "tank row: not whispered")
    NS.Marking.Team:Rows()[1].player = nil
    t.eq(whispered(), "Lumen Brightwater, Second Shield", "damage dealer: whispered")
    U.party2.role = "TANK"
    t.eq(whispered(), "Lumen Brightwater", "tank role: not whispered")
    U.party2.role, U.party2.assignment = "DAMAGER", "MAINTANK"
    t.eq(whispered(), "Lumen Brightwater", "main tank: not whispered")
    U.party2.assignment, U.party2.threat, U.player.threat = nil, nil, nil
    sim:LeaveCombat()

    -- 10. Page and status.
    local page
    for _, p in ipairs(NS:GetArea("alerts").pages) do if p.key == "cc" then page = p end end
    NS.Window:Select("alerts", "cc")
    page.quietCC:Click()
    t.eq(cfg.quietCC, false, "checkbox saves")
    local printed = #sim.output
    sim:Slash("/bwk alerts status")
    t.contains({ unpack(sim.output, printed + 1) }, "every mob is held safely: ", "status line")

    -- 11. The field test records readings once two mobs are fighting.
    sim:Slash("/bwk tests on")
    sim:EnterCombat()
    sim:Advance(30)
    local r = sim.env.BulwarkDB.fieldTests.results["alerts-plate-threat"]
    t.ok(r and r.data and #r.data.mobs == 2, "field test recorded")
    t.eq(#sim.errors, 0, "no errors")
    t.eq(#sim.violations, 0, "no violations")
end

-- Field tests (Core/FieldTests.lua + FieldTestList.lua): off by default, popups only out of combat and one at a time,
-- Pass / Fail with a note / Later / Skip, auto probes, Saw() from feature code, secrets never reach SavedVariables.
local H = require("audit_helpers")

return function(sim, t)
    local function FT(w) return w.env.Bulwark.FieldTests end
    local function results(w) return w.env.BulwarkDB.fieldTests.results end
    local function popup(w) return FT(w):GetPopup() end
    local function asking(w)
        local p, id = popup(w)
        return p and p:IsShown() and id or nil
    end
    local function answer(w, i) select(1, popup(w)).answers[i]:Click() end
    -- a test-only question that is ready at once (the real any-time ones were confirmed and removed)
    local function pageTest(s)
        -- polled in and out of combat, done once both were seen (shaped like the retired fact-raidtarget-marked)
        FT(s):Define{ id = "zz-both", kind = "auto", title = "Both states", inCombat = true,
            when = function() return true end,
            probe = function(d)
                d[s.env.InCombatLockdown() and "inCombat" or "outOfCombat"] = true
                return d.inCombat and d.outOfCombat
            end }
        -- counts pulls across sessions (shaped like the retired audit-combat-boundary)
        FT(s):Define{ id = "zz-pulls", kind = "auto", title = "Pulls", events = {
            PLAYER_REGEN_DISABLED = function()
                local p = FT(s):Progress("zz-pulls")
                p.pulls = (p.pulls or 0) + 1
            end,
            PLAYER_REGEN_ENABLED = function(d)
                d.pulls = FT(s):Progress("zz-pulls").pulls
                if (d.pulls or 0) >= 30 then return "pass" end
            end } }
        FT(s):Define{ id = "zz-page", kind = "ask", title = "Page check", when = function() return true end,
            question = "Open the Mana break page: is it there?",
            action = { label = "Open the page", fn = function() s.env.Bulwark.Window:Open("audit", "mana") end } }
    end

    local function noSecrets(w, v, path)
        if w.env.issecretvalue(v) then return false, path end
        if type(v) == "table" then
            for k, x in pairs(v) do
                local ok, where = noSecrets(w, x, path .. "." .. tostring(k))
                if not ok then return false, where end
            end
        end
        return true
    end

    ------------------------------------------------------------------ off by default: nothing happens
    local w = t.fresh()
    t.eq(w.env.BulwarkDB.fieldTests.on, false, "field tests are off by default")
    FT(w):Saw("mana-self-tile", { pct = 20 })
    FT(w):Saw("bwk-summon-credit", { creature = "Servitor" })    -- an auto test would record at once
    w:Advance(60)
    t.ok(next(results(w)) == nil, "off: no results")
    t.ok(not asking(w), "off: no popup")

    ------------------------------------------------------------------ on: the any-time question comes after login
    pageTest(w)
    w:Slash("/bwk tests on")
    t.eq(w.env.BulwarkDB.fieldTests.on, true, "/bwk tests on")
    w:Advance(20)
    t.eq(asking(w), "zz-page", "first ready question: the mana break page")
    local p = popup(w)
    t.ok(p.question:GetText():find("Mana break page", 1, true), "question text shown")
    t.ok(p.action:IsShown(), "action button for this test")
    p.action:Click()
    t.ok(w.env.Bulwark.Window:IsShown(), "action opens the window")
    answer(w, 1)    -- Pass
    t.eq(results(w)["zz-page"].status, "pass", "Pass recorded")
    t.ok(results(w)["zz-page"].ctx.at ~= nil, "context recorded with the result")
    t.ok(not asking(w), "popup closed after the answer")

    ------------------------------------------------------------------ an auto fact: no popup, recorded by itself
    t.ok(results(w)["zz-both"] == nil, "waits for the in-combat reading too")
    w:EnterCombat(); w:Advance(4); w:LeaveCombat()
    local mark = results(w)["zz-both"]
    t.eq(mark and mark.status, "auto", "recorded after an in-combat reading")
    t.ok(not asking(w) or asking(w) ~= "zz-both", "auto facts never ask")

    ------------------------------------------------------------------ Saw: an ask test reported by feature code
    -- (fixture "zz-drink", shaped like the retired mana-healer-prompt: ManaBreak reported the healer drinking)
    local g = t.fresh(function(s)
        H.Party(s)
        s.spells[430] = "Drink"
        s.units.party1.mana = { 30, 100 }
        s.units.party1.role = "HEALER"
        s.units.party2.mana = { 100, 100 }
    end)
    pageTest(g)
    FT(g):Define{ id = "zz-announce", kind = "ask", title = "Announcement",
        question = function(d) return string.format("Bulwark posted a line naming %s. Did it fit?", d.healer or "?") end }
    FT(g):Define{ id = "zz-drink", kind = "ask", title = "Healer drinking",
        question = function(d) return string.format("%s is drinking. Did the prompt show their %%?", d.name or "?") end }
    g:Slash("/bwk tests on")
    g:Slash("/bwk tests reset all")
    g.env.Bulwark_Confirm.yes:Click()
    -- answer the any-time page question first
    g:Advance(20)
    t.eq(asking(g), "zz-page", "page question first")
    answer(g, 4)    -- Skip
    t.eq(results(g)["zz-page"].status, "skip", "Skip recorded")

    FT(g):Saw("zz-drink", { name = "Lumen" })
    g:Advance(1)
    g:Advance(25)
    t.eq(asking(g), "zz-drink", "healer drinking -> the prompt question")
    t.ok(select(1, popup(g)).question:GetText():find("Lumen is drinking", 1, true), "question names the healer")

    -- combat hides the popup; it comes back after the fight
    g:EnterCombat()
    t.ok(not asking(g), "combat hides the popup")
    g:Advance(30)
    t.ok(not asking(g), "no popup in combat")
    g:LeaveCombat()
    g:Advance(25)
    t.eq(asking(g), "zz-drink", "asked again after combat")

    -- Later: snoozed, not asked again for a while
    answer(g, 3)
    t.ok(not asking(g), "Later closes it")
    g:Advance(120)
    t.ok(asking(g) ~= "zz-drink", "snoozed")

    -- force it back with /bwk tests ask, then Fail with a note
    g:Slash("/bwk tests ask zz-drink")
    t.eq(asking(g), "zz-drink", "/bwk tests ask shows it now")
    answer(g, 2)    -- Fail -> note mode
    p = popup(g)
    t.ok(p.note:IsShown() and not p.answers[1]:IsShown(), "Fail asks for a note")
    p.note:SetText("no % shown")
    p.save:Click()
    t.eq(results(g)["zz-drink"].status, "fail", "Fail recorded")
    t.eq(results(g)["zz-drink"].note, "no % shown", "note saved")
    t.eq(results(g)["zz-drink"].data.name, "Lumen", "data saved")

    -- a second reported question (fixture "zz-announce", shaped like the retired mana-announce)
    FT(g):Saw("zz-announce", { kind = "healer", healer = "Lumen" })
    g:Advance(25)
    local id = asking(g)
    t.eq(id, "zz-announce", "announcement -> its question")
    t.ok(select(1, popup(g)).question:GetText():find("naming Lumen", 1, true), "question uses the reported data")
    answer(g, 1)

    -- reset brings a test back
    g:Slash("/bwk tests reset zz-announce")
    t.ok(results(g)["zz-announce"], "asks first")
    g.env.Bulwark_Confirm.yes:Click()
    t.eq(results(g)["zz-announce"], nil, "reset clears the result")

    ------------------------------------------------------------------ boss fight without boss1: stays open, 10 = no boss1
    local function Fight(x, name)
        x:Fire("ENCOUNTER_START", 9001, name, 1, 5)
        x:EnterCombat(); x:Advance(4); x:LeaveCombat()
        x:Fire("ENCOUNTER_END", 9001, name, 1, 5, 1, {})
    end
    local b = t.fresh(function(s)
        H.Party(s)
        s.env.BulwarkDB = { fieldTests = { on = true, progress = {}, results = {
            ["boss-fight"] = { status = "auto", title = "old", data = {} } } } }     -- rev 1, finished without a reading
    end)
    for i = 1, 9 do Fight(b, "Boss " .. i) end
    t.eq(results(b)["boss-fight"].rev, nil, "9 bosses without boss1: still the old result")
    t.eq(b.env.BulwarkDB.fieldTests.progress["boss-fight"].withoutBoss1, 9, "counted, kept across sessions")
    b.env.C_ChatInfo.InChatMessagingLockdown = function() return "10th" end
    Fight(b, "Boss 10")
    local none = results(b)["boss-fight"]
    t.eq(none.rev, 2, "the 10th settles it")
    t.eq(none.data.withoutBoss1, 10, "10 fights without boss1")
    t.eq(none.data.encounter.name, "Boss 10", "only the last fight's data")
    t.ok(type(none.data.chatLockdown) == "table" and none.data.threat == nil, "chat lockdown read without boss1")
    t.eq(none.data.chatLockdown[2], "10th", "and read again in every fight")
    t.eq(#b.errors, 0, "no errors")
    -- an error during a fight is a fail at once, boss1 or not
    local f = t.fresh(function(s) H.Party(s) end)
    f:Slash("/bwk tests on")
    f.env.BulwarkDB.errors[1] = { msg = "Bulwark/x.lua:1: boom", last = "2999-01-01 00:00:00" }
    Fight(f, "Boss")
    t.eq(results(f)["boss-fight"] and results(f)["boss-fight"].status, "fail", "a new error: fail, without waiting for boss1")

    ------------------------------------------------------------------ boss fight: secrets cleaned, errors counted
    g.units.boss1 = { name = "Taragaman", guid = "Creature-0-1-0-1-11520-0000000009", friendly = false,
                      class = "WARRIOR", level = 63, auras = {}, threat = { true, 3, 100, 100, 100 } }
    g.restricted = true
    g:Fire("ENCOUNTER_START", 9001, "Taragaman", 1, 5)
    g:EnterCombat()
    g:Advance(4)
    g:LeaveCombat()
    g:Fire("ENCOUNTER_END", 9001, "Taragaman", 1, 5, 1, {})
    local boss = results(g)["boss-fight"]
    t.ok(boss ~= nil, "boss fight recorded")
    t.eq(boss and boss.status, "auto", "no new errors: recorded as data")
    t.eq(boss and boss.data.encounter.name, "Taragaman", "encounter name kept")
    t.ok(boss and type(boss.data.threat) == "table", "threat reading kept")

    -- Clean: secrets become "<secret>"
    t.eq(FT(g).Clean(g.newSecret("mana"), 0), "<secret>", "a secret is saved as <secret>")
    t.eq(FT(g).Clean({ a = { b = g.newSecret("x") } }, 0).a.b, "<secret>", "nested secret cleaned")

    ------------------------------------------------------------------ progress counted over 30 pulls
    for _ = 1, 30 do
        g:EnterCombat(); g:Advance(1); g:LeaveCombat(); g:Advance(1)
    end
    t.eq(results(g)["zz-pulls"] and results(g)["zz-pulls"].status, "pass",
        "30 pulls: pass")

    t.eq(g.env.BulwarkDB.fieldTests.progress["zz-pulls"], nil, "progress cleared once recorded")

    ------------------------------------------------------------------ a broken test is recorded, not repeated
    FT(g):Define{ id = "zz-broken", kind = "auto", title = "Broken", when = function() error("boom") end }
    g:Advance(4)
    t.eq(results(g)["zz-broken"].status, "broken", "a test that errors is recorded as broken")
    t.ok(results(g)["zz-broken"].note:find("boom", 1, true), "with its error")

    ------------------------------------------------------------------ a new rev runs the test again
    FT(g):Define{ id = "zz-rev", kind = "auto", title = "Rev", rev = 1, when = function() return true end,
                  probe = function(d) d.n = 1; return true end }
    g:Advance(4)
    t.eq(results(g)["zz-rev"].rev, 1, "rev 1 recorded")
    FT(g):Define{ id = "zz-rev", kind = "auto", title = "Rev", rev = 2, when = function() return true end,
                  probe = function(d) d.n = 2; return true end }
    g:Advance(4)
    t.eq(results(g)["zz-rev"].rev, 2, "rev 2 replaces the old result")
    t.eq(results(g)["zz-rev"].data.n, 2, "with the new data")

    ------------------------------------------------------------------ nothing secret reaches SavedVariables
    local ok, where = noSecrets(g, g.env.BulwarkDB.fieldTests, "fieldTests")
    t.ok(ok, "no secret in BulwarkDB.fieldTests (" .. tostring(where) .. ")")

    ------------------------------------------------------------------ off again: popup gone, nothing asked
    g:Slash("/bwk tests ask mana-self-tile")
    g:Slash("/bwk tests off")
    t.ok(not asking(g), "off hides the popup")
    g:Advance(60)
    t.ok(not asking(g), "off: no popup")
end

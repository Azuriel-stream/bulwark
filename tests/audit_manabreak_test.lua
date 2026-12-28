-- Mana break (5-man groups): your own tile (plain mana), the healer prompt driven by SECRET mana (curve -> alpha, never
-- compared in Lua), drinking, healer detection, the key / command, voices, blockers, previews.
local H = require("audit_helpers")

return function(sim, t)
    local function party(s, healerMana, extra)
        H.Party(s)                                      -- party1 Lumen (priest), party2 Aldric (paladin)
        s.spells[430] = "Drink"
        s.spells[167152] = "Refreshment"
        s.units.party1.mana = { healerMana or 30, 100 }
        s.units.party1.role = "HEALER"
        s.units.party2.mana = { 100, 100 }
        s.units.party2.role = "DAMAGER"
        if extra then extra(s) end
    end
    local function frames(w) return w.env.Bulwark.AuditManaBreak:GetFrames() end
    local function settle(w)
        w:Fire("GROUP_ROSTER_UPDATE")
        w:Advance(1)
    end
    local function alpha(w)
        local _, _, prompt = frames(w)
        return w:Reveal(prompt:GetAlpha())
    end

    ------------------------------------------------------------------ warrior + priest healer at 30 %
    local w = t.fresh(function(s) party(s, 30) end)
    w.env.BulwarkDB.audit.raceVoice = false
    settle(w)
    local frame, selfTile, prompt = frames(w)
    t.ok(frame and frame:IsShown(), "5-man, out of combat: frame shown")
    t.ok(not selfTile:IsShown(), "warrior (no mana): no own tile")
    t.ok(prompt:IsShown(), "healer prompt shown")
    t.ok(w.env.issecretvalue(prompt:GetAlpha()), "prompt alpha comes from the secret curve result")
    t.eq(alpha(w), 1, "healer at 30% (< 40%): prompt visible")
    t.eq(prompt.label._text, "Lumen: 30% mana", "prompt text = name + secret % via SetFormattedText")
    t.eq(prompt:IsMouseEnabled(), false, "prompt never takes the mouse")
    t.eq(w.env.Bulwark.AuditManaBreak.healerHow, "role", "healer found by group role")

    -- /bwk audit mana probe: what an addon can read (the healer's mana is secret, yet the prompt shows the %)
    local probe = w.env.Bulwark.AuditManaBreak.Probe(true)
    t.eq(probe.units.party1.power, "secret", "probe: the healer's UnitPower is secret")
    t.eq(probe.units.party1.max, "secret", "probe: and UnitPowerMax")
    t.eq(probe.units.party1.gameSaysSecret, true, "probe: C_Secrets.ShouldUnitPowerBeSecret agrees")
    t.eq(probe.units.player.gameSaysSecret, false, "probe: your own is plain")
    t.eq(probe.instance, "none", "probe: notes the instance")
    local before = #w.output
    w:Slash("/bwk audit mana probe")
    local lumenLine, why = false, false
    for i = before + 1, #w.output do
        local line = tostring(w.output[i])
        if line:find("Lumen", 1, true) and line:find("SECRET", 1, true) then lumenLine = true end
        if line:find("draws the %", 1, true) then why = true end
    end
    t.ok(lumenLine, "probe command: Lumen's line says SECRET")
    t.ok(why, "probe command: explains how a secret is still shown")

    -- Healer back to 85 %: invisible (alpha 0), still no Lua comparison of the secret
    w.units.party1.mana = { 85, 100 }
    w:Fire("UNIT_POWER_UPDATE", "party1", "MANA")
    w:Advance(1)
    t.eq(alpha(w), 0, "healer at 85%: prompt invisible")

    -- Threshold edge: 39 % shows, 40 % doesn't
    w.units.party1.mana = { 39, 100 }
    w:Fire("UNIT_POWER_UPDATE", "party1", "MANA"); w:Advance(1)
    t.eq(alpha(w), 1, "39%: visible")
    w.units.party1.mana = { 40, 100 }
    w:Fire("UNIT_POWER_UPDATE", "party1", "MANA"); w:Advance(1)
    t.eq(alpha(w), 0, "40%: invisible")

    -- Drinking at 85 %: fully shown, plain text
    w.units.party1.mana = { 85, 100 }
    w.units.party1.auras = { H.Aura(1137, "Drink") }
    w:Fire("UNIT_AURA", "party1", { isFullUpdate = true }); w:Advance(1)
    t.eq(alpha(w), 1, "drinking: shown above the threshold")
    t.eq(prompt.label._text, "Lumen is drinking", "drinking label")
    w.units.party1.auras = { H.Aura(167152, "Refreshment") }
    w:Fire("UNIT_AURA", "party1", { isFullUpdate = true }); w:Advance(1)
    t.eq(prompt.label._text, "Lumen is drinking", "Refreshment counts as drinking")
    w.units.party1.auras = {}
    w:Fire("UNIT_AURA", "party1", { isFullUpdate = true }); w:Advance(1)
    t.eq(alpha(w), 0, "stopped drinking at 85%: invisible again")

    -- Key, healer not drinking (even at 20 %): a break for whoever is low, nobody named; throttled, party chat
    w.units.party1.mana = { 20, 100 }
    w:Fire("UNIT_POWER_UPDATE", "party1", "MANA"); w:Advance(1)
    w.env.BWK_ManaBreakButton:Click()
    t.eq(#w.chat, 1, "key: one message")
    t.eq(w.chat[1].channel, "PARTY", "key: party channel")
    t.ok(not w.chat[1].msg:find("Lumen", 1, true), "key: doesn't name the healer: " .. tostring(w.chat[1].msg))
    local V0 = w.env.Bulwark.AuditVoices
    local function inPool(voiceKey, field, msg)
        for _, line in ipairs(V0.DATA[voiceKey][field] or {}) do
            if V0.Fill(line, { name = "Lumen" }) == msg then return true end
        end
        return false
    end
    t.ok(inPool("NEUTRAL", "manaGroup", w.chat[1].msg), "not drinking: a line for the group")
    w:Advance(1)
    w.env.BWK_ManaBreakButton:Click()
    t.eq(#w.chat, 1, "key again within 10 s: throttled")
    w:Advance(11)
    w.chatRestricted = true
    w.env.BWK_ManaBreakButton:Click()
    t.eq(#w.chat, 1, "chat restricted: nothing sent")
    t.eq(#w.violations, 0, "chat restricted: no blocked action")
    w.chatRestricted = false
    -- the healer already drinking: a line saying so
    w.units.party1.auras = { H.Aura(1137, "Drink") }
    w:Fire("UNIT_AURA", "party1", { isFullUpdate = true }); w:Advance(11)
    w.env.BWK_ManaBreakButton:Click()
    t.eq(#w.chat, 2, "drinking: one message")
    t.ok(inPool("NEUTRAL", "manaHealerDrinking", w.chat[2].msg), "drinking: a waiting line: " .. tostring(w.chat[2].msg))
    w.units.party1.auras = {}
    w:Fire("UNIT_AURA", "party1", { isFullUpdate = true }); w:Advance(11)

    -- Combat: hidden at once; back after
    w:EnterCombat()
    t.ok(not frame:IsShown(), "combat: hidden")
    w:LeaveCombat()
    w:Advance(1)
    t.ok(frame:IsShown(), "after combat: shown again")

    -- Healer dead: no prompt (its mana would read 0)
    w.units.party1.dead = true
    w:Fire("UNIT_HEALTH", "party1"); w:Advance(1)
    t.ok(not prompt:IsShown(), "dead healer: no prompt")
    w.units.party1.dead = false
    w:Fire("UNIT_HEALTH", "party1"); w:Advance(1)
    t.ok(prompt:IsShown(), "healer alive again: prompt")

    -- Resting, raid, solo, options off
    w.resting = true
    w:Fire("PLAYER_UPDATE_RESTING"); w:Advance(1)
    t.ok(not frame:IsShown(), "resting: hidden")
    w.resting = false
    w:Fire("PLAYER_UPDATE_RESTING"); w:Advance(1)
    w.group = "raid"
    settle(w)
    t.ok(not frame:IsShown(), "raid: hidden")
    w.env.BWK_ManaBreakButton:Click()
    t.eq(#w.chat, 2, "raid: key sends nothing")
    w.group = "party"
    settle(w)
    w.env.BulwarkDB.audit.manaHealer = false
    settle(w)
    t.ok(not prompt:IsShown(), "healer option off: no prompt")
    w.env.BulwarkDB.audit.manaHealer = true
    w.env.BulwarkDB.audit.manaBreak = false
    settle(w)
    t.ok(not frame:IsShown(), "master off: hidden")
    w.env.BulwarkDB.audit.manaBreak = true
    settle(w)

    -- Threshold setting moves the edge
    w.units.party1.mana = { 55, 100 }
    w.env.BulwarkDB.audit.manaThreshold = 60
    settle(w)
    t.eq(alpha(w), 1, "threshold 60: 55% visible")

    -- Status + command
    w:Slash("/bwk audit mana status")
    t.ok(table.concat(w.output, "\n"):find("Lumen", 1, true), "status names the healer")
    t.eq(#w.errors, 0, "warrior run: no errors: " .. (w.errors[1] and w.errors[1].err or ""))

    ------------------------------------------------------------------ healer detection without roles
    local d = t.fresh(function(s)
        party(s, 30, function(x) x.units.party1.role = nil; x.units.party2.role = nil end)
    end)
    settle(d)
    local _, _, dPrompt = frames(d)
    t.ok(not dPrompt:IsShown(), "no roles, priest + paladin: nobody guessed")
    d.units.party1.auras = { H.Aura(1137, "Drink") }
    d.env.BWK_ManaBreakButton:Click()
    t.eq(#d.chat, 1, "no healer known: the key still calls a break")
    t.ok(not d.chat[1].msg:find("Lumen", 1, true), "someone else drinking isn't announced as the healer: " .. d.chat[1].msg)
    d.units.party1.auras = {}
    d.env.BulwarkDB.audit.manaHealerPick = "Aldric"
    settle(d)
    t.ok(dPrompt:IsShown(), "picked healer: prompt")
    t.eq(d.env.Bulwark.AuditManaBreak.healerName, "Aldric", "the picked player")
    d.env.BulwarkDB.audit.manaHealerPick = ""
    d.units.party2.class = "WARRIOR"
    settle(d)
    t.eq(d.env.Bulwark.AuditManaBreak.healerName, "Lumen", "only one healing class: guessed")
    t.eq(d.env.Bulwark.AuditManaBreak.healerHow, "class", "guessed by class")

    ------------------------------------------------------------------ paladin tank: own mana tile
    local p = t.fresh(function(s)
        s.units.player.class = "PALADIN"
        party(s, 100)
        s.units.player.mana = { 30, 100 }
    end)
    p.env.BulwarkDB.audit.raceVoice = false
    settle(p)
    local _, pSelf = frames(p)
    t.ok(pSelf:IsShown(), "paladin at 30%: own tile")
    t.eq(p:Reveal(select(3, frames(p)):GetAlpha()), 0, "healer full: prompt invisible")
    pSelf:Click()
    t.eq(#p.chat, 1, "own tile click: one message")
    local NEUTRAL = p.env.Bulwark.AuditVoices.DATA.NEUTRAL.manaSelf
    local found = false
    for _, line in ipairs(NEUTRAL) do if line == p.chat[1].msg then found = true end end
    t.ok(found, "own tile: a neutral 'I need a drink' line: " .. tostring(p.chat[1].msg))

    -- Hysteresis: stays while drinking up, goes at 90 %
    p.units.player.mana = { 60, 100 }
    p:Fire("UNIT_POWER_UPDATE", "player", "MANA"); p:Advance(1)
    t.ok(pSelf:IsShown(), "60%: tile stays (until 90%)")
    p.units.player.mana = { 92, 100 }
    p:Fire("UNIT_POWER_UPDATE", "player", "MANA"); p:Advance(1)
    t.ok(not pSelf:IsShown(), "92%: tile gone")
    -- A pull clears it: below threshold -> fight -> after the fight at 60 % no tile
    p.units.player.mana = { 30, 100 }
    p:Fire("UNIT_POWER_UPDATE", "player", "MANA"); p:Advance(1)
    t.ok(pSelf:IsShown(), "30% again: tile")
    p:EnterCombat()
    p.units.player.mana = { 60, 100 }
    p:LeaveCombat(); p:Advance(1)
    t.ok(not pSelf:IsShown(), "pulled anyway: tile cleared, 60% doesn't bring it back")
    p.env.BulwarkDB.audit.manaSelf = false
    p.units.player.mana = { 10, 100 }
    settle(p)
    t.ok(not pSelf:IsShown(), "own mana option off: no tile")

    t.eq(#p.errors, 0, "paladin run: no errors: " .. (p.errors[1] and p.errors[1].err or ""))

    ------------------------------------------------------------------ field tests: the key asks about what it just posted
    local f = t.fresh(function(s) party(s, 50) end)
    f:Slash("/bwk tests on")
    settle(f)
    f:Advance(20)
    local function asked() local pop, id = f.env.Bulwark.FieldTests:GetPopup(); return pop and pop:IsShown() and id or nil, pop end
    f:Slash("/bwk audit mana self")
    f:Advance(30)
    t.ok(asked() ~= "mana-group" and asked() ~= "mana-drinking", "your own line asks neither question")
    f.env.BWK_ManaBreakButton:Click()
    f:Advance(30)
    local id, pop = asked()
    t.eq(id, "mana-group", "healer not drinking: the group question")
    local q = pop.question:GetText()
    t.ok(q:find(f.chat[#f.chat].msg, 1, true) and q:find("Lumen wasn't drinking", 1, true), "quotes the line, names the healer: " .. q)
    pop.answers[1]:Click()
    f.units.party1.auras = { H.Aura(1137, "Drink") }
    f:Fire("UNIT_AURA", "party1", { isFullUpdate = true }); f:Advance(1)
    f.env.BWK_ManaBreakButton:Click()
    f:Advance(30)
    id, pop = asked()
    t.eq(id, "mana-drinking", "healer drinking: the other question")
    t.ok(pop.question:GetText():find(f.chat[#f.chat].msg, 1, true), "quotes the line")
    pop.answers[1]:Click()
    local res = f.env.BulwarkDB.fieldTests.results
    t.ok(res["mana-group"].status == "pass" and res["mana-drinking"].status == "pass", "both recorded")
    t.eq(#f.errors, 0, "field test run: no errors: " .. (f.errors[1] and f.errors[1].err or ""))

    ------------------------------------------------------------------ voices: every voice has all three pools
    local V = w.env.Bulwark.AuditVoices
    for key, voice in pairs(V.DATA) do
        t.ok(voice.manaSelf and #voice.manaSelf >= 2, key .. ": manaSelf lines")
        t.eq(voice.manaHealer, nil, key .. ": no 'the healer needs a drink' lines")
        t.ok(voice.manaGroup and #voice.manaGroup >= 2, key .. ": manaGroup lines")
        for _, line in ipairs(voice.manaGroup) do
            local l = line:lower()
            t.ok(not line:find("{", 1, true) and not l:find("healer", 1, true), key .. ": group line names nobody: " .. line)
            t.ok(not (l:find("drinking", 1, true) or l:find("drinkin'", 1, true)), key .. ": says nobody is drinking: " .. line)
            t.ok(#line <= 255, key .. ": fits a chat line")
        end
        t.ok(voice.manaHealerDrinking and #voice.manaHealerDrinking >= 1, key .. ": manaHealerDrinking lines")
        for _, line in ipairs(voice.manaHealerDrinking) do
            t.ok(line:find("{name}", 1, true), key .. ": drinking line names the healer: " .. line)
            t.ok(#line:gsub("{name}", "Thalindrastra") <= 255, key .. ": drinking line fits a chat line")
        end
        for _, line in ipairs(voice.manaSelf) do
            t.ok(not line:find("{", 1, true), key .. ": self line has no placeholder: " .. line)
        end
    end

    ------------------------------------------------------------------ previews: Edit Mode / Audit tab show both parts
    local v = t.fresh(function(s) party(s, 100) end)
    v.group = "none"
    settle(v)
    local vFrame, vSelf, vPrompt = frames(v)
    t.ok(not vFrame:IsShown(), "solo: hidden")
    v.env.Bulwark.Window:Open("audit", "mana")
    v:Advance(1)
    t.ok(vFrame:IsShown() and vSelf:IsShown() and vPrompt:IsShown(), "Audit tab open: sample shown")
    vSelf:Click()
    t.eq(#v.chat, 0, "sample click sends nothing")
    v:Slash("/bwk")   -- toggles the window closed
    v:Advance(1)
    t.ok(not v.env.Bulwark.Window:IsShown(), "window closed")
    t.ok(not vFrame:IsShown(), "window closed: hidden again (solo)")
    v:Slash("/bwk audit mana status")
    t.ok(table.concat(v.output, "\n"):find("not in a group", 1, true), "status says why")
    t.eq(#v.errors, 0, "preview run: no errors: " .. (v.errors[1] and v.errors[1].err or ""))
end

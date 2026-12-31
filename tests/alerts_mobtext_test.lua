-- How alerts call a mob (user, 2026-12-31): its mark alone, else its name; and only the mob the ability went to.
local H = require("mark_helpers")

return function(_, t)
    local sim = t.fresh(H.install)
    local env = sim.env
    local NS = env.Bulwark
    local MK, AN, U = NS.Marking, NS.AlertsAnnouncer, sim.units
    local n = 0

    local function chat(fn)
        local before = #sim.chat
        fn()
        sim:Advance(0.01)
        local lines = {}
        for i = before + 1, #sim.chat do
            if not sim.chat[i].msg:find("^BWK~") then lines[#lines + 1] = sim.chat[i].msg end
        end
        return lines
    end
    local function cast(spellID)
        n = n + 1
        sim:Advance(2)
        sim:Fire("UNIT_SPELLCAST_SENT", "player", nil, "Cast-" .. n, spellID)
    end
    local function fail(spellID, action, unit)
        return chat(function()
            cast(spellID)
            sim:Fire("UNIT_COMBAT", unit or "target", action, "", 0, 1)
        end)
    end
    local function target(token)
        U.target = token and U[token] or nil
        sim:Fire("PLAYER_TARGET_CHANGED")
        sim:Advance(0.5)
    end
    local function echo(text)     -- the client answers our last "%t" whisper
        local k
        for i = #sim.chat, 1, -1 do
            k = sim.chat[i].msg:match("^BWK~(%d+)~")
            if k then break end
        end
        sim:Fire("CHAT_MSG_WHISPER_INFORM", "BWK~" .. k .. "~" .. text, "Tankard Stoneforge")
    end

    -- A dungeon pack in combat: names and marks secret, no solid lead.
    H.pack(sim)
    sim.restricted = true
    for i = 1, 3 do sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i) end
    sim:Advance(1)
    U.player.threatLead = 1

    -- 1. Name not learned yet: the client fills it in.
    target("nameplate1")
    t.eq(fail(23922, "PARRY")[1], ">> [Shield Slam] PARRIED on %t! << (Watch threat)", "unknown: left to the client")

    U.mouseover = U.target
    t.eq(fail(23922, "PARRY", "mouseover")[1], ">> [Shield Slam] PARRIED on %t! << (Watch threat)",
        "reported for the mouse: still the target")
    U.mouseover = nil

    -- 2. No mark, name learned: the name.
    echo("Ragefire Trogg")
    t.eq(fail(23922, "PARRY")[1], ">> [Shield Slam] PARRIED on Ragefire Trogg! << (Watch threat)", "unmarked: the name")

    -- 3. Our mark: the mark alone. Another mob of the same name stays unmarked.
    env.SetRaidTarget("nameplate1", 8)
    t.eq(fail(23922, "DODGE")[1], ">> [Shield Slam] DODGED on {rt8}! << (Watch threat)", "marked: the mark, no name")
    target("nameplate3")
    echo("Ragefire Trogg")
    t.eq(fail(23922, "DODGE")[1], ">> [Shield Slam] DODGED on Ragefire Trogg! << (Watch threat)", "same name, no mark")

    -- 4. Someone else's mark: not learned = the client fills in; learned = the mark alone.
    U.nameplate2.raidTarget = 4
    target("nameplate2")
    t.eq(fail(355, "RESIST")[1], ">> [Taunt] RESISTED on %t! << (Watch threat)", "unknown mark: left to the client")
    echo("{rt4}Ragefire Shaman")
    t.eq(fail(355, "RESIST")[1], ">> [Taunt] RESISTED on {rt4}! << (Watch threat)", "learned mark: the mark, no name")

    -- Someone marks a mob whose name we know: it has a mark, so the name alone would be wrong.
    U.nameplate3.raidTarget = 6
    U.target = U.nameplate3
    t.eq(AN:MobText("target"), "%t", "known name, new unknown mark: left to the client")
    U.nameplate3.raidTarget = nil

    -- 5. An unmarked target never borrows the mark of the mob under the mouse.
    target("nameplate3")
    U.mouseover = U.nameplate2
    t.eq(AN:MobText("target"), "Ragefire Trogg", "mouseover's mark isn't the target's")
    t.eq(AN:MobText("mouseover"), "{rt4}", "the mouseover itself has it")
    -- Neither known for a mouseover: no message, but a taunt still goes out.
    MK.Plates.records.nameplate2 = nil
    U.nameplate2.raidTarget = nil
    t.eq(AN:MobText("mouseover"), nil, "nothing to call it by")
    t.eq(#fail(7386, "DODGE", "mouseover"), 0, "Sunder on an unknown mob: quiet")
    t.eq(fail(355, "RESIST", "mouseover")[1], ">> [Taunt] RESISTED! << (Watch threat)", "taunt: still announced")
    U.mouseover = U.target
    t.eq(fail(7386, "DODGE", "mouseover")[1], ">> [Sunder Armor] DODGED on Ragefire Trogg! << (Watch threat)",
        "the target under the mouse counts as the target")
    U.mouseover = nil

    -- 6. Target switched after the cast: a miss on the new target isn't ours; an error names the old one.
    t.eq(#chat(function()
        cast(23922)
        target("nameplate1")
        sim:Fire("UNIT_COMBAT", "target", "DODGE", "", 0, 1)
    end), 0, "miss on another mob ignored")
    t.eq(chat(function()
        cast(23922)
        target("nameplate3")
        sim:Fire("UI_ERROR_MESSAGE", 51, "Target is immune")
    end)[1], ">> [Shield Slam] IMMUNE on {rt8}! << (Watch threat)", "immune: the mob it went to")

    -- 7. Taunt has no weapon swing: a dodge, parry or block right after is another attack's.
    for _, action in ipairs({ "DODGE", "PARRY", "BLOCK" }) do
        t.eq(#fail(355, action), 0, "no Taunt " .. action)
    end
    t.eq(#fail(694, "DODGE"), 1, "Mocking Blow is a swing: announced")
    t.eq(#chat(function()
        cast(355)
        sim:Fire("UNIT_COMBAT", "target", "DODGE", "", 0, 1)
        sim:Fire("UNIT_COMBAT", "target", "RESIST", "", 0, 1)
    end), 1, "a white hit's dodge doesn't hide the resist after it")

    -- 8. Solid lead: still quiet.
    U.player.threatLead = 0
    t.eq(#fail(23922, "DODGE"), 0, "solid threat: quiet")
    U.player.threatLead = 1

    -- Threat whispers call the mob the same way: its name, its mark alone, or left to the client.
    local function whisper()
        -- A new fight resets the time between whispers. Only the event: sim:LeaveCombat would make names readable.
        local lines = chat(function() sim:Fire("PLAYER_REGEN_DISABLED"); sim:Advance(1.1) end)
        t.eq(#lines, 1, "one whisper")
        return lines[1]
    end
    U.player.threat = { true, 3, 100, 100, 10000 }
    t.eq(whisper(), "[Bulwark] Careful! You are at 95% threat on Ragefire Trogg!", "whisper: the name")
    U.nameplate3.raidTarget = 6
    t.eq(whisper(), "[Bulwark] Careful! You are at 95% threat on %t!", "whisper: unknown mark, left to the client")
    env.SetRaidTarget("nameplate3", 7)
    t.eq(whisper(), "[Bulwark] Careful! You are at 95% threat on {rt7}!", "whisper: the mark alone")
    t.eq(chat(function() sim:Slash("/bwk alerts test whisper Some Body") end)[1],
        "[Bulwark] Careful! You are at 95% threat on {rt7}!", "test whisper: the same")
    env.SetRaidTarget("nameplate3", 0)
    U.player.threat = nil

    -- 9. Solo the line is local: no raw "%t".
    MK.Plates.records.nameplate3.learnedName = nil
    MK.Plates.records.nameplate3.dataName = nil
    sim.group = "none"
    local printed = #sim.output
    fail(23922, "DODGE")
    t.contains({ unpack(sim.output, printed + 1) }, "on the target", "solo: readable without the client")
    sim.group = "party"

    -- 10. Raid Warning: loss of control uses the same words. No enemy targeted = no mob in it.
    sim.group = "raid"
    U.raid1 = U.party1
    env.SetRaidTarget("nameplate3", 7)
    t.eq(chat(function() sim:Fire("UI_ERROR_MESSAGE", 51, "Can't do that while stunned") end)[1],
        ">> Tankard Stoneforge is STUNNED on {rt7}! (Watch threat) <<", "raid warning: the mark")
    sim:Fire("LOSS_OF_CONTROL_UPDATE", "player")
    sim:Advance(10)
    target(nil)
    t.eq(chat(function() sim:Fire("UI_ERROR_MESSAGE", 51, "Can't do that while stunned") end)[1],
        ">> Tankard Stoneforge is STUNNED! (Watch threat) <<", "no target: no mob")
    t.eq(#sim.violations, 0, "no blocked actions")
end

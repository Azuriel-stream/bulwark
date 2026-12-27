-- Pick key (Picker.lua, Shift + mouse wheel): one press over a mob selects it and learns its name from the "%f" echo.
local H = require("mark_helpers")

return function(_, t)
    local function world(setup)
        local sim = t.fresh(function(s)
            H.install(s)
            s.env.ICON_TAG_LIST = { rt4 = 4 }
            s.compare = "all"      -- what UnitIsUnit answers for the focus: "all", "mouse" (plates: nothing), "none"
            local real = s.env.UnitIsUnit
            s.env.UnitIsUnit = function(a, b)
                if a == "focus" then
                    if s.compare == "none" or (s.compare == "mouse" and b ~= "mouseover") then return nil end
                    return s.units.focus ~= nil and s.units.focus == s.units[b]
                end
                return real(a, b)
            end
            if setup then setup(s) end
        end)
        H.pack(sim)
        sim.restricted = true
        for i = 1, 3 do sim:Fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i) end
        sim:Advance(1)
        local MK = sim.env.Bulwark.Marking
        local b = MK.Picker.button
        -- What the game does with the macro: the living hostile mob under the mouse becomes the focus.
        b:HookScript("OnClick", function(_, _, down)
            local m = sim.units.mouseover
            if down and not sim.noFocus and b:GetAttribute("macrotext") ~= "" and m and not m.friendly and not m.dead and sim.units.focus ~= m then
                sim.units.focus = m
                sim:Fire("PLAYER_FOCUS_CHANGED")
            end
        end)
        return sim, MK, function(token)
            sim.units.mouseover = token and sim.units[token] or nil
            b:Click()
        end
    end
    local function last(sim) return sim.chat[#sim.chat] end
    local function echo(sim, name)
        sim:Fire("CHAT_MSG_WHISPER_INFORM", (last(sim).msg:gsub("%%f", name)), "Tankard Stoneforge")
    end

    ------------------------------------------------------------------ one notch: selected, asked by focus, learned
    local sim, MK, pick = world()
    local Plates = MK.Plates
    local target = sim.units.target
    t.eq(MK.Picker.button:GetAttribute("macrotext"), "/focus [@mouseover,harm,nodead,nocombat]", "never in combat, never a friend or a corpse")
    local count = #sim.chat
    pick("nameplate2")
    t.eq(Plates.selected.nameplate2 ~= nil, true, "picked mob is selected")
    t.eq(#sim.chat, count + 1, "one whisper")
    t.ok(last(sim).msg:find("^BWK~%d+~%%f$") and last(sim).channel == "WHISPER", "asks for the focus's name, to yourself")
    pick("nameplate2")
    sim:Advance(0.5)          -- past the gap between whispers
    t.eq(#sim.chat, count + 1, "a second notch on the same mob asks nothing")
    t.eq(Plates:CountSelected(), 1, "and selects nothing twice")
    echo(sim, "Ragefire Shaman")
    local rec2 = Plates.records.nameplate2
    t.eq(rec2.learnedName, "Ragefire Shaman", "name learned")
    t.contains(sim.output, "Learned: Ragefire Shaman", "and said")
    t.eq(sim.units.target, target, "your target is untouched")
    sim:Advance(3)
    count = #sim.chat
    pick("nameplate2")
    t.eq(#sim.chat, count, "a known name isn't asked again")

    ------------------------------------------------------------------ a mark only counts if the echo shows one
    MK.Learn.Claim(rec2, 4, 1)
    pick("nameplate1")
    echo(sim, "Ragefire Trogg")
    t.eq(Plates.records.nameplate1.learnedIcon, nil, "no mark shown: not taken for unmarked")
    sim:Advance(1)
    pick("nameplate3")
    echo(sim, "{rt4}Ragefire Trogg")
    t.eq(Plates.records.nameplate3.learnedIcon, 4, "a mark shown is learned")
    t.eq(MK.Learn.claims[4].rec, Plates.records.nameplate3, "and claimed")
    t.ok(Plates.selected.nameplate2 < Plates.selected.nameplate1 and Plates.selected.nameplate1 < Plates.selected.nameplate3, "pick order kept")

    ------------------------------------------------------------------ a quick sweep: the one too soon is asked a moment later
    local s2, MK2, pick2 = world()
    count = #s2.chat
    pick2("nameplate1"); s2:Advance(0.05); pick2("nameplate2")
    t.eq(#s2.chat, count + 1, "too soon after the last whisper: waits")
    s2:Advance(0.2)
    t.eq(#s2.chat, count + 2, "then asks")
    echo(s2, "Ragefire Shaman")
    t.eq(MK2.Plates.records.nameplate2.learnedName, "Ragefire Shaman", "for the right mob")

    ------------------------------------------------------------------ never a name on the wrong mob
    s2:Advance(3)
    s2.noFocus = true          -- the game refuses: the focus is still nameplate2
    count = #s2.chat
    pick2("nameplate3")
    t.eq(#s2.chat, count, "focus not set: nothing asked")
    t.ok(MK2.Plates.selected.nameplate3, "still selected")
    t.contains(s2.output, "Couldn't focus that mob", "and said")
    s2.compare = "none"
    pick2("nameplate3")
    t.eq(#s2.chat, count, "no comparison possible and no focus change: nothing asked")
    s2.noFocus = nil
    pick2("nameplate3")
    t.eq(#s2.chat, count + 1, "no comparison possible, but the focus changed on this press: asked")
    local s3, _, pick3 = world(function(s) s.compare = "mouse" end)
    count = #s3.chat
    pick3("nameplate1")
    t.eq(#s3.chat, count + 1, "the mouse is compared when plates can't be")

    ------------------------------------------------------------------ nothing under the mouse, combat, area off
    count = #s3.chat
    s3:Advance(3)
    local n = MK2 and s3.env.Bulwark.Marking.Plates:CountSelected()
    pick3(nil)
    t.eq(#s3.chat, count, "nothing under the mouse")
    s3:EnterCombat()
    pick3("nameplate3")
    s3:LeaveCombat()
    t.eq(#s3.chat, count, "nothing asked in combat")
    t.eq(s3.env.Bulwark.Marking.Plates:CountSelected(), n, "nor selected")
    s3.env.Bulwark:SetAreaEnabled("marking", false)
    t.eq(s3.env.Bulwark.Marking.Picker.button:GetAttribute("macrotext"), "", "Marking off: the key does nothing")
    t.ok(H.page(sim, "keys").keys.PickButton, "listed on the Keys page")
    for _, s in ipairs({ sim, s2, s3 }) do t.eq(#s.errors, 0, "no errors") end
end

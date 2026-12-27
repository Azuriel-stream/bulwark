-- Keys and Options pages, /bwk mark commands; Marking waits while TankMarkForever is loaded.
local H = require("mark_helpers")

-- Models key bindings (wowsim doesn't): bindings[action] = { keys }.
local function install(s, bindings)
    H.install(s)
    s.env.GetBindingKey = function(action)
        local keys = bindings[action]
        if keys then return unpack(keys) end
    end
end

return function(_, t)
    local sim = t.fresh(function(s) install(s, { ["CLICK BWK_PackButton:LeftButton"] = { "F" } }) end)
    local keys = H.page(sim, "keys")
    t.eq(keys.keys.PackButton:GetText(), "F", "pack key shown")
    t.ok(keys.keys.CycleButton:GetText():find("not bound"), "unbound key shown as such")

    -- Options page writes the planning settings.
    local options = H.page(sim, "options")
    options.boxes.overlay:Click()
    t.eq(sim.env.BulwarkDB.marking.overlay, false, "overlay checkbox")
    options.boxes.shiftSelect:Click()
    t.eq(sim.env.BulwarkDB.marking.shiftSelect, false, "shift-select checkbox")

    -- Commands.
    local printed = #sim.output
    sim:Slash("/bwk mark status")
    t.contains({ unpack(sim.output, printed + 1) }, "Keys: pack F", "status shows the keys")
    sim:Slash("/bwk mark announce")
    t.ok(sim.chat[#sim.chat] and sim.chat[#sim.chat].msg:find("^%[Bulwark%] Kill order:"), "announcement goes out branded")
    -- Addon chat restricted: the announcement is shown locally, nothing blocked.
    local before = #sim.chat
    sim.chatRestricted = true
    sim:Slash("/bwk mark announce")
    sim.chatRestricted = false
    t.eq(#sim.chat, before, "restricted: announcement not sent")
    t.contains(sim.output, "doesn't let addons send chat", "restricted: player told")
    t.eq(#sim.violations, 0, "restricted: no blocked action")

    -- Teaching a mob by command is gone (user, 2026-12-27): the help shows instead.
    sim:Slash("/bwk mark learn 1")
    t.eq(sim.env.BulwarkDB.marking.mobs["Test Zone"], nil, "nothing saved")

    -- TankMarkForever still loaded: Marking waits; no HUD, no armed buttons.
    local s2 = t.fresh(function(s)
        install(s, {})
        H.pack(s)
        s.env.C_AddOns.IsAddOnLoaded = function(name) return name == "Bulwark" or name == "TankMarkForever" end
    end)
    s2:Advance(1)
    t.eq(s2.env.Bulwark:AreaStatus("marking"), "blocked", "Marking waits for TankMarkForever")
    t.ok(not (s2.env.Bulwark_MarkHUD and s2.env.Bulwark_MarkHUD:IsShown()), "no Bulwark HUD")
    t.eq(s2.env.BWK_PackButton:GetAttribute("macrotext"), "", "pack key not armed")
    printed = #s2.output
    s2:Slash("/bwk mark plan")
    t.contains({ unpack(s2.output, printed + 1) }, "off or waiting", "commands say why")
end

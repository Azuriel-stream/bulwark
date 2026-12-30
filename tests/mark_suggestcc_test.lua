-- HUD: suggests a CC mark when someone in the group can control the dungeon's mobs and nobody has one; never adds it by itself.
local H = require("mark_helpers")
local BRS, FOREVER = 229, 99999

local function world(classes, o)
    o = o or {}
    return function(s)
        H.install(s)
        s.zone = "Blackrock Spire"
        s.env.IsInInstance = function() return not s.outside, s.outside and "none" or "party" end
        s.env.GetInstanceInfo = function() return "X", "party", 1, "Normal", 5, 0, false, s.map or BRS, 5, nil, false end
        s.units.party1.class = classes[1]
        if classes[2] then
            s.units.party2 = { name = "Vex", surname = "Hollowbrook", guid = "Player-1-00000099", class = classes[2], level = 60, friendly = true, isPlayer = true }
            s.env.GetNumSubgroupMembers = function() return 2 end
            s.env.GetNumGroupMembers = function() return 3 end
        end
        if o.rows then s.env.BulwarkCharDB = { marking = { setup = { rows = o.rows } } } end
        if o.collapsed then s.env.BulwarkDB = { marking = { hud = { collapsed = true } } } end
    end
end
-- The user's setup: three tank marks on, three off, two Follow marks.
local function mine()
    return { { icon = 8, role = "TANK", player = "Tankard Stoneforge" }, { icon = 7, role = "TANK" }, { icon = 6, role = "TANK" },
             { icon = 5, role = "TANK", off = true }, { icon = 4, role = "TANK", off = true }, { icon = 3, role = "TANK", off = true },
             { icon = 2, role = "FOLLOW", off = true }, { icon = 1, role = "FOLLOW", player = "Tankard Stoneforge" } }
end

return function(_, t)
    local sims = {}
    local function start(classes, o)
        local s = t.fresh(world(classes, o)); sims[#sims + 1] = s
        s:Advance(1)
        return s, s.env.Bulwark.Marking.Team, s.env.Bulwark_MarkHUD, s.env.BulwarkCharDB.marking.setup.rows
    end

    -- What the CC is worth there.
    local s, Team, hud, rows = start({ "ROGUE" }, { rows = mine() })
    local share = s.env.Bulwark.Marking.Packs.CCShares(BRS)
    t.ok(share.ROGUE > 0.7 and share.MAGE > 0.7, "Blackrock Spire: humanoids nearly everywhere")
    t.ok((share.PRIEST or 0) == 0 and share.DRUID < 0.25 and (share.WARLOCK or 0) < 0.25, "no undead, few beasts and dragonkin; Fear does not count")
    t.eq(s.env.Bulwark.Marking.Packs.CCShares(FOREVER), nil, "no data, no answer")

    -- Offered, not set.
    t.ok(hud.suggest:IsShown(), "a rogue, no CC row: the line shows")
    t.ok(hud.suggest.text:GetText():find("Lumen", 1, true) and hud.suggest.text:GetText():find("Sap", 1, true), "who and what")
    t.eq(rows[4].role, "TANK", "nothing changed by itself")
    t.eq(table.concat(Team:GetLadder(), ","), "8,7,6", "nor the kill order")
    local tall = hud:GetHeight()

    -- Left-click: the first mark that was off.
    hud.suggest:Click("LeftButton")
    s:Advance(1)
    t.eq(rows[4].role .. " " .. rows[4].player .. " " .. tostring(rows[4].off), "CC Lumen Brightwater nil", "moon is the rogue's, switched on")
    t.eq(Team:GetCCSlots()[1].class, "ROGUE", "and the planner has it")
    t.eq(table.concat(Team:GetLadder(), ","), "8,7,6", "the tank marks stay")
    t.ok(not hud.suggest:IsShown() and hud:GetHeight() > 0 and tall > 0, "the line is gone")
    t.ok(table.concat(s.output, "\n"):find("Lumen %(Sap%)"), "said in chat")
    Team:ToggleOff(4)
    t.ok(not hud.suggest:IsShown(), "switched off by the leader: not offered again")

    -- The CC row belongs to someone who left: offered again, on that row.
    rows[4].player, rows[4].off = "Gone Player", true
    Team:SetPlayer(5, nil)
    t.eq(Team:SuggestCC().index, 4, "the left-over CC row is used")
    hud.suggest:Click("LeftButton")
    t.ok(rows[4].player == "Lumen Brightwater" and not rows[4].off, "and switched on")

    -- Collapsed HUD: still shown, under the title. Right-click: not here again.
    s, Team, hud, rows = start({ "ROGUE" }, { rows = mine(), collapsed = true })
    t.ok(hud.suggest:IsShown() and not hud.rows[1]:IsShown(), "shown while collapsed, the marks aren't")
    t.ok(hud:GetHeight() > 30, "room for it")
    hud.suggest:Click("RightButton")
    s:Advance(1)
    t.ok(not hud.suggest:IsShown() and rows[4].role == "TANK", "right-click: gone, nothing set")
    t.eq(hud:GetHeight(), 20, "only the title left")
    s.map = 230; s.zone = "Blackrock Depths"
    s:Fire("PLAYER_ENTERING_WORLD"); s:Advance(5)
    t.ok(hud.suggest:IsShown(), "another dungeon: offered again")
    s.outside = true; s.zone = "Orgrimmar"
    s:Fire("PLAYER_ENTERING_WORLD"); s:Advance(5)
    t.ok(not hud.suggest:IsShown(), "not outside")

    -- Who: the class that controls most there; useless CC isn't offered.
    s, Team = start({ "PRIEST", "ROGUE" }, { rows = mine() })
    t.eq(Team:SuggestCC() and Team:SuggestCC().short, "Vex", "the rogue, not the priest")
    for _, class in ipairs({ "PRIEST", "DRUID", "SHAMAN", "WARLOCK" }) do
        s, Team, hud = start({ class }, { rows = mine() })
        t.ok(Team:SuggestCC() == nil and not hud.suggest:IsShown(), class .. ": nothing in Blackrock Spire")
    end
    s, Team = start({ "PRIEST", "WARLOCK" }, { rows = mine() })
    s.env.Bulwark.Marking.Plates.instanceID = 429
    t.eq(Team:SuggestCC().spell, "CC_BANISH", "Dire Maul: both could, the warlock controls more of it")
    s, Team = start({ "PRIEST" }, { rows = mine() })
    s.env.Bulwark.Marking.Plates.instanceID = 329
    t.eq(Team:SuggestCC().spell, "CC_PRIEST", "a priest in Stratholme")
    s.env.Bulwark.Marking.Plates.instanceID = 429
    t.eq(Team:SuggestCC().spell, "CC_PRIEST", "and in Dire Maul")
    s.env.IsInGroup = function() return false end
    t.eq(Team:SuggestCC(), nil, "not alone")

    -- Which mark: all eight on (default) = the fourth; three marks and nothing else = none.
    s, Team, hud, rows = start({ "MAGE" })
    t.eq(Team:SuggestCC().icon, 5, "default setup: moon")
    for i = 4, 8 do rows[i].role, rows[i].player = "TANK", "Tankard Stoneforge" end
    t.eq(Team:SuggestCC(), nil, "a tank's own marks and the first three are never taken")

    -- In combat the click is kept and applied afterwards, without a blocked action.
    s, Team, hud, rows = start({ "MAGE" }, { rows = mine() })
    s:EnterCombat()
    hud.suggest:Click("LeftButton")
    t.eq(rows[4].role, "CC", "saved in combat")
    s:LeaveCombat(); s:Fire("PLAYER_REGEN_ENABLED"); s:Advance(1)

    for _, sim in ipairs(sims) do
        for _, line in ipairs(sim.output) do t.ok(not line:find("Error in"), "no handler error: " .. line) end
    end
end

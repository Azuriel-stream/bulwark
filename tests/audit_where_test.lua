-- Food and Weapon buff: where each is checked (user 2026-12-23): everywhere / dungeons and raids / raids only / never.
local H = require("audit_helpers")
local FOOD, WEAPON = "CONS:WELL_FED", "CONS:WEAPON_BUFF"
local PLACES = { world = { false, "none" }, dungeon = { true, "party" }, raid = { true, "raid" }, battleground = { true, "pvp" } }
local EXPECT = {
    all       = { world = true, dungeon = true, raid = true, battleground = true },
    instances = { world = false, dungeon = true, raid = true, battleground = false },
    raids     = { world = false, dungeon = false, raid = true, battleground = false },
    never     = { world = false, dungeon = false, raid = false, battleground = false },
}

return function(_, t)
    local place = "world"
    local s = t.fresh(function(s)
        H.Party(s)
        s.env.IsInInstance = function() return PLACES[place][1], PLACES[place][2] end
    end)
    local audit = s.env.BulwarkDB.audit
    t.eq(audit.foodWhere, "all", "food: everywhere by default (as before)")
    t.eq(audit.weaponWhere, "all", "weapon buff: everywhere by default (as before)")

    -- Each one follows its own choice, the other stays
    for where, places in pairs(EXPECT) do
        for name, expected in pairs(places) do
            place = name
            audit.foodWhere, audit.weaponWhere = where, "all"
            H.Rescan(s)
            t.eq(H.Find(s, FOOD) ~= nil, expected, "food on " .. where .. ", in " .. name)
            t.ok(H.Find(s, WEAPON), "food on " .. where .. ", in " .. name .. ": weapon buff still checked")
            audit.foodWhere, audit.weaponWhere = "all", where
            H.Rescan(s)
            t.eq(H.Find(s, WEAPON) ~= nil, expected, "weapon buff on " .. where .. ", in " .. name)
            t.ok(H.Find(s, FOOD), "weapon buff on " .. where .. ", in " .. name .. ": food still checked")
        end
    end

    -- In a group / Solo still decide first; the elixir choice doesn't need food
    place = "raid"
    audit.foodWhere, audit.weaponWhere = "raids", "all"
    audit.consumablesInGroup = false
    H.Rescan(s)
    t.ok(not H.Planned(s, FOOD), "In a group off: no food tile, even in a raid")
    audit.consumablesInGroup = true
    audit.foodWhere, audit.consumableLevel = "never", 2
    H.Rescan(s)
    t.ok(H.Find(s, "CONS:ELIXIR") and not H.Planned(s, FOOD), "elixir checked without food")
    audit.consumableLevel = 1

    -- The page: pick Raids only in the Food dropdown
    place = "dungeon"
    audit.foodWhere = "all"
    local NS, page = s.env.Bulwark, nil
    for _, p in ipairs(NS:GetArea("audit").pages) do if p.key == "checks" then page = p end end
    NS.Window:Open("audit", "checks")
    local dd = page.consWhere.foodWhere
    t.eq(dd:GetLabel(), "Everywhere", "Food dropdown shows the default")
    dd:Click()
    for _, r in ipairs(s.env.Bulwark_DropdownList.rows) do
        if r:IsShown() and r.option.key == "raids" then r:Click() break end
    end
    t.eq(audit.foodWhere, "raids", "Raids only picked")
    t.eq(audit.weaponWhere, "all", "the weapon buff's choice is untouched")
    t.eq(dd:GetLabel(), "Raids only", "dropdown shows the choice")
    s:Slash("/bwk")
    H.Rescan(s)
    t.ok(not H.Planned(s, FOOD) and H.Find(s, WEAPON), "dungeon, food on Raids only: no food tile, weapon buff tile stays")
    t.eq(#s.errors, 0, "no errors")
end

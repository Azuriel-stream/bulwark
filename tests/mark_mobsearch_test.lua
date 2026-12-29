-- Mobs page: the search field filters the zone's list by part of a name; it stays across zones, x and closing the window empty it.
local H = require("mark_helpers")

return function(_, t)
    local sim = t.fresh(function(s) H.install(s); s.env.IsInInstance = function() return true, "party" end end)
    local MK = sim.env.Bulwark.Marking
    local names = { ["Anvilrage Officer"] = {}, ["Anvilrage Medic"] = {}, ["Fire (Test) Mob-1"] = {} }
    for i = 1, 25 do names[string.format("Ghoul %02d", i)] = {} end
    MK.db.mobs["Zone A"] = { names = names }
    MK.db.mobs["Zone B"] = { names = { ["Dark Iron Medic"] = {} } }
    local page = H.page(sim, "mobs")

    local function Shown()
        local list = {}
        for _, r in ipairs(page.rows) do if r:IsShown() then list[#list + 1] = r.label:GetText() end end
        return table.concat(list, ", ")
    end
    -- The client fires OnTextChanged on every change of the text; the simulator doesn't.
    local function Type(text)
        page.search:SetText(text)
        page.search:GetScript("OnTextChanged")(page.search, true)
    end
    local function PickZone(zone)
        for _ = 1, 5 do if page.zone ~= zone then page.nextZone:Click() end end
        t.eq(page.zone, zone, "on " .. zone)
    end

    PickZone("Zone A")
    t.ok(page.search.placeholder:IsShown() and not page.search.clear:IsShown(), "empty: placeholder, no x")
    page.nextPage:Click()
    page.nextPage:Click()
    t.eq(page.page, 3, "on the last page")

    Type("medic")
    t.eq(Shown(), "Anvilrage Medic", "part of a name, upper or lower case, from a later page")
    t.eq(page.pageText:GetText(), "Page 1/1", "one page of matches")
    t.ok(page.search.clear:IsShown() and not page.search.placeholder:IsShown(), "text: x, no placeholder")
    Type("  RAGE ")
    t.eq(Shown(), "Anvilrage Medic, Anvilrage Officer", "middle of a name, spaces around it ignored")
    Type("(test) mob-")
    t.eq(Shown(), "Fire (Test) Mob-1", "( ) - are plain text, not a Lua pattern")
    Type("ghoul")
    t.eq(page.pageText:GetText(), "Page 1/3", "many matches are paged")

    -- A row's buttons act on the mob shown, not on the unfiltered list
    Type("officer")
    page.rows[1].choice:Click()
    for _, r in ipairs(sim.env.Bulwark_DropdownList.rows) do
        if r:IsShown() and r.option.key == "IGNORE" then r:Click() break end
    end
    t.eq(names["Anvilrage Officer"].choice, "IGNORE", "the choice goes to the mob found")
    t.eq(Shown(), "Anvilrage Officer", "still filtered after the choice")
    page.rows[1].delete:Click()
    sim.env.Bulwark_Confirm.yes:Click()
    t.ok(names["Anvilrage Officer"] == nil and names["Anvilrage Medic"] ~= nil, "X deletes the mob found")
    t.ok(page.empty:IsShown() and page.empty:GetText():find("officer", 1, true), "no match: says so, with the text")

    -- Stays when the zone changes
    Type("medic")
    PickZone("Zone B")
    t.eq(Shown(), "Dark Iron Medic", "same search in the next zone")

    -- x empties it; so does closing the window
    page.search.clear:Click()
    t.eq(page.search:GetText(), "", "x empties the field")
    Type("nothing")
    sim.env.Bulwark.Window:GetFrame():Hide()
    t.eq(page.search:GetText(), "", "closing the window empties the field")
    H.page(sim, "mobs")
    PickZone("Zone A")
    t.eq(page.pageText:GetText(), "Page 1/3", "whole list again")

    -- A zone without mobs keeps its own message
    Type("x")
    MK.db.mobs["Zone B"], MK.db.mobs["Zone A"] = nil, nil
    page:refresh()
    t.eq(page.empty:GetText(), MK.L["MOBS_EMPTY"], "no mobs at all: the usual text")
end

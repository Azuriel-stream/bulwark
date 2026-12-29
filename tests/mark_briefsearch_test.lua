-- Briefing page: the search field filters by part of a mob's name (each mob with its casts); a note being typed is saved to its
-- own mob before the rows change.
local H = require("mark_helpers")
local RFC = 389

return function(_, t)
    local sim = t.fresh(function(s)
        H.install(s)
        s.zone = "Ragefire Chasm"
        s.env.IsInInstance = function() return true, "party" end
        s.env.GetInstanceInfo = function() return "Ragefire Chasm", "party", 1, "Normal", 5, 0, false, RFC, 5, nil, false end
    end)
    local MK = sim.env.Bulwark.Marking
    local B, L = MK.Briefing, MK.L
    local page = H.page(sim, "briefing")

    -- The client fires OnTextChanged on every change of the text; the simulator doesn't.
    local function Type(text)
        page.search:SetText(text)
        page.search:GetScript("OnTextChanged")(page.search, true)
    end
    local function Mobs()
        local list = {}
        for _, r in ipairs(page.rows) do
            if r:IsShown() and r.mob:IsShown() then list[#list + 1] = r.mob:GetText() end
        end
        return list
    end

    -- Rows: only matching mobs, each with all its casts
    local all, found = B.AbilityRows(RFC), B.AbilityRows(RFC, false, " SHAMAN ")
    t.ok(#found > 1 and #found < #all, "fewer rows")
    t.ok(found[1].spell == nil and found[1].mob == "Ragefire Shaman", "the mob first")
    local casts = 0
    for _, r in ipairs(all) do if r.mob == "Ragefire Shaman" and r.spell then casts = casts + 1 end end
    t.eq(#found, casts + 1, "with every one of its casts")
    t.eq(#B.AbilityRows(RFC, false, ""), #all, "blank: everything")

    -- Page: from a later page to the match
    page.showAll:Click()
    page.nextPage:Click()
    t.eq(page.page, 2, "on page 2")
    Type("shaman")
    t.eq(#Mobs(), 1, "one mob")
    t.contains(Mobs(), "Ragefire Shaman", "the one searched for")
    t.eq(page.pageText:GetText(), "Page 1/1", "back on the first page")

    -- Nothing found; found only among the casts Briefing ignores
    Type("nobody")
    t.ok(page.empty:IsShown(), "no match: message")
    t.eq(page.empty:GetText(), string.format(L["BRIEF_PAGE_NO_MATCH"], "Ragefire Chasm", "nobody"), "names dungeon and text")
    Type("earthborer")
    t.contains(Mobs(), "Earthborer", "all abilities: listed")
    page.showAll:Click()
    t.eq(#Mobs(), 0, "short list: nothing to do about it")
    t.eq(page.empty:GetText(), string.format(L["BRIEF_PAGE_NO_MATCH_SHORT"], "earthborer"), "points to Show all abilities")

    -- Stays in the next dungeon; x empties it
    page.nextZone:Click()
    t.eq(page.search:GetText(), "earthborer", "text stays")
    page.prevZone:Click()
    page.search.clear:Click()
    Type(page.search:GetText())
    t.ok(#Mobs() > 0 and not page.empty:IsShown(), "x: the list is back")

    -- A note being typed when the rows change goes to its own mob, once
    local function Focus(box, late)     -- the simulator has no focus; late: OnEditFocusLost comes after the rows changed
        local focused, lost = true, false
        local function Lost() lost = false; box:GetScript("OnEditFocusLost")(box) end
        box.HasFocus = function() return focused end
        box.ClearFocus = function()
            if not focused then return end
            focused, lost = false, true
            if not late then Lost() end
        end
        return function() if lost then Lost() end end
    end
    local function Overrides()
        local n = 0
        for _, spells in pairs(B.Overrides()) do for _ in pairs(spells) do n = n + 1 end end
        return n
    end
    page.showAll:Click()
    local changes = { page = function() page.nextPage:Click() end, dungeon = function() page.nextZone:Click() end,
                      search = function() Type("shaman") end, short = function() page.showAll:Click() end }
    for _, late in ipairs({ false, true }) do
        for name, change in pairs(changes) do
            Type("")
            if page.instance ~= RFC then page.prevZone:Click() end
            if not page.all then page.showAll:Click() end
            local first = B.AbilityRows(RFC)[2]
            local box = page.rows[2].note
            local deliver = Focus(box, late)
            box:SetText("Note " .. name)
            change()
            deliver()
            local o = B.GetOverride(first.mob, first.spell.id)
            t.eq(o and o.note, "Note " .. name, name .. ": saved to the mob it was typed for")
            t.eq(Overrides(), 1, name .. ": and to no other")
            -- (short list: the note keeps its cast listed, so the row is still the same)
            if name ~= "short" then t.ok(box:GetText() ~= "Note " .. name, name .. ": the box shows its new row") end
            B.SetOverride(first.mob, first.spell.id, nil, nil)
        end
    end

    Type("shaman")
    sim.env.Bulwark.Window:GetFrame():Hide()
    t.eq(page.search:GetText(), "", "closing the window empties the field")
    t.eq(#sim.errors, 0, "no Lua errors")
end

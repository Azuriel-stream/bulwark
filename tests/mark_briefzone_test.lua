-- Briefing page: which zone it shows (user, 2026-12-29). In a dungeon it knows: that one, until you pick another. Elsewhere: the
-- last one you looked at, also after a relog. Never used: Ragefire Chasm.
local H = require("mark_helpers")
local RFC, SCHOLO, STRAT, BARROW = 389, 289, 329, 3052

return function(_, t)
    local where       -- instance ID, or nil outside
    local function world(char)
        return t.fresh(function(s)
            H.install(s)
            s.env.IsInInstance = function() return where ~= nil, where and "party" or "none" end
            s.env.GetInstanceInfo = function()
                if where then return "Somewhere", "party", 1, "Normal", 5, 0, false, where, 5, nil, false end
                return "Kalimdor", "none", 0, "", 0, 0, false, 1, 0, nil, false
            end
            if char then s.env.BulwarkCharDB = char end
        end)
    end
    local function go(sim, id)
        where = id
        sim:Fire("PLAYER_ENTERING_WORLD")
        sim:Advance(2)
    end
    local function reopen(sim)
        sim.env.Bulwark.Window:GetFrame():Hide()
        return H.page(sim, "briefing")
    end

    -- First use ever, outside
    local sim = world()
    local page = H.page(sim, "briefing")
    t.eq(page.instance, RFC, "never used: Ragefire Chasm")

    -- Walk in: follows, also when the page was open on something else before
    go(sim, SCHOLO)
    page = reopen(sim)
    t.eq(page.instance, SCHOLO, "in a dungeon: that one")
    t.eq(page.page, 1, "from its first page")
    page.nextZone:Click()
    local picked = page.instance
    t.ok(picked ~= SCHOLO, "you can step away")
    page = reopen(sim)
    t.eq(page.instance, picked, "your pick stays while you're in there")

    -- Out again: stays on the last one looked at; another dungeon takes over
    go(sim, nil)
    page = reopen(sim)
    t.eq(page.instance, picked, "outside: the last one you looked at")
    go(sim, STRAT)
    page = reopen(sim)
    t.eq(page.instance, STRAT, "the next dungeon")

    -- A pick right after zoning, with the page still open, isn't overruled
    go(sim, SCHOLO)
    page.nextZone:Click()
    t.ok(page.instance ~= SCHOLO and page.instance ~= STRAT, "the arrow moved on from what was shown")

    -- A note being typed when the page changes dungeon goes to its own mob
    go(sim, RFC)
    page = reopen(sim)
    page.instance = SCHOLO
    page:refresh()
    local row
    for _, r in ipairs(page.rows) do if r:IsShown() and r.spellBtn:IsShown() then row = r break end end
    local mob
    for _, r in ipairs(page.rows) do if r:IsShown() and r.mob:IsShown() then mob = r.mob:GetText():match("^(.-)  ") or r.mob:GetText() break end end
    -- The simulator has no keyboard focus
    local focus = true
    row.note.HasFocus = function() return focus end
    row.note.ClearFocus = function(self) focus = false; self:GetScript("OnEditFocusLost")(self) end
    row.note:SetText("mine")
    go(sim, STRAT)
    page:refresh()
    t.eq(page.instance, STRAT, "followed")
    local saved = sim.env.BulwarkDB.marking.briefing.overrides
    local owner, n = nil, 0
    for name in pairs(saved) do owner, n = name, n + 1 end
    t.eq(n, 1, "one note saved")
    t.eq(owner, mob, "to the mob it was typed for")

    -- Saved per character
    go(sim, nil)
    page = reopen(sim)
    t.eq(sim.env.BulwarkCharDB.marking.briefZone, page.instance, "saved")
    local after = world({ marking = { briefZone = BARROW } })
    t.eq(H.page(after, "briefing").instance, BARROW, "after a relog: the last one")
    after = world({ marking = { briefZone = 99999 } })
    t.eq(H.page(after, "briefing").instance, RFC, "a zone without data any more: the fallback")
    where = STRAT
    after = world({ marking = { briefZone = BARROW } })
    t.eq(H.page(after, "briefing").instance, STRAT, "logging in inside a dungeon: that one")
    t.eq(#sim.errors + #after.errors, 0, "no Lua errors")
end

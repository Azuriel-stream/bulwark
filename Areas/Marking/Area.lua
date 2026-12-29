local ADDON_NAME, NS = ...
local Kit, MK = NS.Kit, NS.Marking
local L, Utils = MK.L, MK.Utils
local C = Kit.C

-- Marking: pre-pull pack planner, one-key marking, team setup, mob database and HUD (from TankMarkForever).
-- Pages replace TankMark's setup and mob windows (UI/Setup.lua, UI/Mobs.lua); the commands its /tmf.
local area = NS:RegisterArea({
    key = "marking",
    order = 3,
    title = NS.L["AREA_MARKING"],
    desc = NS.L["AREA_MARKING_DESC"],
    icon = "tab_marking",
    legacy = "TankMarkForever",
})

local function Card(parent, title, y, height)
    local card = Kit.Card(parent, title)
    card:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
    card:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    card:SetHeight(height)
    return card
end

local function Note(parent, text, x, y, width)
    local fs = Kit.Paragraph(parent, text, width or 560, 11, C.muted)
    fs:SetPoint("TOPLEFT", x, y)
    return fs
end

-- Repaints a page when the setup or the database changes, if it's built and on screen.
local function RefreshIfShown(page)
    if page.frame and page.frame:IsShown() and page.refresh then page:refresh() end
end

---------------------------------------------------------------------------------------------------------------
-- Team (kill order, roles, players): from TankMarkForever UI/Setup.lua
---------------------------------------------------------------------------------------------------------------

local ROW_H = 32

-- Player list for a Team row: none, then the group (class coloured); a saved player who left stays listed, grey.
local function PlayerOptions(i)
    local row = MK.Team:Rows()[i]
    local opts = { { key = "", label = row.role == "TANK" and L["SETUP_ANYONE"] or L["SETUP_NOBODY"] } }
    local listed = false
    for _, m in ipairs(MK.Team:Members()) do
        opts[#opts + 1] = { key = m.name, label = Utils.ClassColored(m.short, m.class) }
        if m.name == row.player then listed = true end
    end
    if row.player and not listed then
        opts[#opts + 1] = { key = row.player, label = "|cff888888" .. row.player .. "|r" }
    end
    return opts
end

local teamPage = NS:AddPage(area.key, {
    key = "team",
    title = NS.L["PAGE_TEAM"],
    build = function(page, parent)
        local y = Kit.PageHeader(parent, NS.L["PAGE_TEAM"], L["SETUP_HEADER"])
        local card = Card(parent, nil, y, 8 * ROW_H + 20)
        page.rows = {}
        for i = 1, 8 do
            local row = CreateFrame("Frame", nil, card)
            row:SetSize(600, ROW_H)
            row:SetPoint("TOPLEFT", 12, -10 - (i - 1) * ROW_H)
            row.order = Kit.Text(row, 13, C.goldText)
            row.order:SetPoint("LEFT", 4, 0)
            row.order:SetWidth(18)
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(22, 22)
            row.icon:SetPoint("LEFT", 28, 0)
            row.icon:SetTexture(Utils.ICON_TEXTURE)
            row.role = Kit.Button(row, "", 90, function() MK.Team:CycleRole(i) end)
            row.role:SetPoint("LEFT", 60, 0)
            Kit.Tooltip(row.role, L["SETUP_ROLE"], L["SETUP_ROLE_DESC"])
            -- Player: pick from the group (user 2026-11-14: was click-to-cycle, up to 40 clicks in a raid)
            row.player = Kit.AttachList(Kit.Button(row, "", 200), function() return PlayerOptions(i) end,
                function() return MK.Team:Rows()[i].player or "" end,
                function(name) MK.Team:SetPlayer(i, name ~= "" and name or nil) end, 220,
                function() MK.Team:ClearPlayer(i) end)
            row.player:SetPoint("LEFT", row.role, "RIGHT", 8, 0)
            Kit.Tooltip(row.player, L["SETUP_PLAYER"], L["SETUP_PLAYER_DESC"])
            row.up = Kit.Button(row, L["BTN_UP"], 56, function() MK.Team:MoveRow(i, -1) end)
            row.up:SetPoint("LEFT", row.player, "RIGHT", 8, 0)
            row.down = Kit.Button(row, L["BTN_DOWN"], 56, function() MK.Team:MoveRow(i, 1) end)
            row.down:SetPoint("LEFT", row.up, "RIGHT", 4, 0)
            page.rows[i] = row
        end
        local by = y - (8 * ROW_H + 20) - 12
        local announce = Kit.Button(parent, L["BTN_ANNOUNCE"], 130, function() MK.Team:Announce() end)
        announce:SetPoint("TOPLEFT", 0, by)
        Kit.Tooltip(announce, L["BTN_ANNOUNCE"], L["BTN_ANNOUNCE_DESC"])
        local reset = Kit.Button(parent, L["BTN_RESET"], 100, function()
            Kit.Confirm(NS.L["MARK_RESET_ASK"], L["BTN_RESET"], function() MK.Team:Reset() end)
        end)
        page.reset = reset
        reset:SetPoint("LEFT", announce, "RIGHT", 10, 0)
        Kit.Tooltip(reset, L["BTN_RESET"], NS.L["MARK_RESET_TIP"])
    end,
    refresh = function(page)
        local rows = MK.Team:Rows()
        local killN = 0
        for i, r in ipairs(page.rows) do
            local data = rows[i]
            r.icon:SetTexCoord(Utils.IconTexCoord(data.icon))
            r.icon:SetDesaturated(data.off and true or false)
            r.icon:SetAlpha(data.off and 0.4 or 1)
            r.role:SetLabel(L["ROLE_" .. data.role] .. (data.off and (" " .. L["HUD_OFF"]) or ""))
            if data.role == "TANK" and not data.off then
                killN = killN + 1
                r.order:SetText(tostring(killN))
            else
                r.order:SetText("")
            end
            local text
            if data.player then
                local m = MK.Team:FindMember(data.player)
                text = m and Utils.ClassColored(m.short, m.class) or ("|cff888888" .. data.player .. "|r")
                if m and data.role == "CC" and not MK.Rules.HasCC(m.class) then
                    text = text .. " |cffff6060" .. L["SETUP_NO_CC"] .. "|r"
                end
            else
                text = data.role == "TANK" and L["SETUP_ANYONE"] or ("|cffff6060" .. L["SETUP_NEEDS_PLAYER"] .. "|r")
            end
            r.player:SetLabel(text)
            r.up:SetActive(i > 1)
            r.down:SetActive(i < #rows)
        end
    end,
})

---------------------------------------------------------------------------------------------------------------
-- The zone lists of Mobs and Briefing (user, 2026-12-29): raids, then dungeons, each under a heading that folds on a click.
-- What is folded is saved, and the same on both pages.
---------------------------------------------------------------------------------------------------------------

-- zones = { { key, name, label, raid }, ... }: sorted in place, raids first, then by name.
local function SortZones(zones)
    table.sort(zones, function(a, b)
        if a.raid ~= b.raid then return a.raid end
        return a.name < b.name
    end)
    return zones
end

-- Sorted zones -> options for Kit.Dropdown.
local function ZoneOptions(zones)
    local opts, group = {}, nil
    for _, z in ipairs(zones) do
        local key = z.raid and "raids" or "dungeons"
        if key ~= group then
            group = key
            opts[#opts + 1] = { header = true, label = L["ZONES_" .. key], folded = MK.db.foldedZones[key] == true,
                                onFold = function(folded) MK.db.foldedZones[key] = folded or nil end }
        end
        opts[#opts + 1] = { key = z.key, label = z.here and (z.label .. " " .. L["MOBS_ZONE_HERE"]) or z.label }
    end
    return opts
end

---------------------------------------------------------------------------------------------------------------
-- Mobs (database per zone): from TankMarkForever UI/Mobs.lua. Paged list; zone picked from our own dropdown (Kit.Dropdown) or stepped with arrows.
---------------------------------------------------------------------------------------------------------------

local MOB_ROWS = 10
local MOB_ROW_H = 30
local rowData = {}   -- plain table, not frame fields (unset frame fields aren't nil in wowsim)
local NONE = { entry = {}, key = "" }
local function D(i) return rowData[i] or NONE end

-- "Auto (boss)": auto kills it first.
local function ChoiceLabel(zone, name, choice)
    if choice then return L["CHOICE_" .. choice] end
    return MK.MobDB.IsBoss(zone, name) and L["CHOICE_AUTO_BOSS"] or L["CHOICE_AUTO"]
end

local function ChoiceOptions(zone, name)
    local opts = { { key = "AUTO", label = ChoiceLabel(zone, name) } }
    for _, choice in ipairs(MK.MobDB.CHOICES) do opts[#opts + 1] = { key = choice, label = L["CHOICE_" .. choice] } end
    return opts
end

local mobsPage
local function MobRow(parent, i)
    local page = mobsPage
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(620, MOB_ROW_H)
    row:SetPoint("TOPLEFT", 10, -40 - (i - 1) * MOB_ROW_H)

    row.levels = Kit.Text(row, 10, C.muted)
    row.levels:SetPoint("LEFT", 2, 0)
    row.levels:SetWidth(34)
    row.label = Kit.Text(row, 12)
    row.label:SetPoint("LEFT", 40, 0)
    row.label:SetWidth(380)

    -- One choice per mob (user, 2026-12-27); right-click: back to auto.
    row.choice = Kit.AttachList(Kit.Button(row, "", 130), function() return ChoiceOptions(page.zone, D(i).key) end,
        function() return D(i).entry.choice or "AUTO" end,
        function(choice) MK.MobDB:SetChoice(D(i).entry, choice ~= "AUTO" and choice or nil) end, 130,
        function() MK.MobDB:SetChoice(D(i).entry, nil) end)
    row.choice:SetPoint("LEFT", 430, 0)
    Kit.Tooltip(row.choice, L["MOBS_CHOICE"], L["MOBS_CHOICE_DESC"])
    row.delete = Kit.Button(row, "X", 26, function()
        if not rowData[i] then return end
        local zone, name = page.zone, D(i).key      -- the row can show another mob by the time you answer
        Kit.Confirm(string.format(L["MOBS_DELETE_ASK"], name, zone), NS.L["BTN_DELETE"], function() MK.MobDB:Delete(zone, name) end)
    end)
    row.delete:SetPoint("LEFT", row.choice, "RIGHT", 6, 0)
    return row
end

-- The dungeons with saved mobs, and the one you're in. The open world isn't listed by itself: marking there goes by the rules.
local function MobZones()
    local zones = {}
    for i, zone in ipairs(MK.MobDB:Zones(MK.Plates.inInstance and MK.Plates.zone or nil)) do
        zones[i] = { key = zone, name = zone, raid = MK.MobDB.IsRaid(zone), here = zone == MK.Plates.zone,
                     label = string.format(L["MOBS_ZONE"], zone, #MK.MobDB:Entries(zone)) }
    end
    return SortZones(zones)
end

local function StepZone(delta)
    local zones = MobZones()
    if #zones == 0 then return end
    local idx = 1
    for i, z in ipairs(zones) do if z.key == mobsPage.zone then idx = i end end
    idx = (idx - 1 + delta) % #zones + 1
    mobsPage.zone, mobsPage.page, mobsPage.picked = zones[idx].key, 1, true
    mobsPage:refresh()
end

mobsPage = NS:AddPage(area.key, {
    key = "mobs",
    title = NS.L["PAGE_MOBS"],
    build = function(page, parent)
        page.zone, page.page = MK.Plates.zone, 1
        page.prevZone = Kit.Button(parent, L["BTN_PREV"], 28, function() StepZone(-1) end)
        page.prevZone:SetPoint("TOPLEFT", 0, 0)
        -- Any zone in one click (user 2026-11-14); the arrows still step to the neighbours.
        page.zoneDrop = Kit.Dropdown(parent, 320, function() return ZoneOptions(MobZones()) end, function() return page.zone end, function(zone)
            page.zone, page.page, page.picked = zone, 1, true
            page:refresh()
        end)
        page.zoneDrop:SetPoint("LEFT", page.prevZone, "RIGHT", 6, 0)
        Kit.Tooltip(page.zoneDrop, L["MOBS_ZONE_PICK"], L["MOBS_ZONE_PICK_DESC"])
        page.nextZone = Kit.Button(parent, L["BTN_NEXT"], 28, function() StepZone(1) end)
        page.nextZone:SetPoint("LEFT", page.zoneDrop, "RIGHT", 6, 0)
        -- Part of a name filters the zone's list (user, 2026-12-29). Stays when you change zone, so you can look for a mob in several.
        page.search = Kit.SearchBox(parent, L["MOBS_SEARCH"], function()
            page.page = 1
            page:refresh()
        end)
        page.search:SetPoint("TOPLEFT", page.nextZone, "TOPRIGHT", 10, 0)
        page.search:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)

        local card = Card(parent, nil, -34, MOB_ROWS * MOB_ROW_H + 50)
        page.empty = Kit.Paragraph(card, L["MOBS_EMPTY"], 600, 12, C.muted)
        page.empty:SetPoint("TOPLEFT", 16, -16)
        page.rows = {}
        for i = 1, MOB_ROWS do page.rows[i] = MobRow(card, i) end
        page.rows[1]:SetPoint("TOPLEFT", 10, -10)
        for i = 2, MOB_ROWS do page.rows[i]:SetPoint("TOPLEFT", 10, -10 - (i - 1) * MOB_ROW_H) end

        local by = -34 - (MOB_ROWS * MOB_ROW_H + 50) - 10
        page.nextPage = Kit.Button(parent, L["BTN_NEXT"], 28, function() page.page = page.page + 1; page:refresh() end)
        page.nextPage:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, by)
        page.pageText = Kit.Text(parent, 12)
        page.pageText:SetPoint("RIGHT", page.nextPage, "LEFT", -8, 0)
        page.prevPage = Kit.Button(parent, L["BTN_PREV"], 28, function() page.page = page.page - 1; page:refresh() end)
        page.prevPage:SetPoint("RIGHT", page.pageText, "LEFT", -8, 0)
    end,
    refresh = function(page)
        local zones = MobZones()
        local found, here = false, nil
        for _, z in ipairs(zones) do
            if z.key == page.zone then found = true end
            if z.here then here = z.key end
        end
        -- Until you pick a zone the page follows you.
        if not (found and page.picked) then page.zone, page.picked = here or (zones[1] and zones[1].key), nil end
        local search = strtrim(page.search:GetText() or "")
        local entries = page.zone and MK.MobDB:Entries(page.zone, search) or {}
        page.zoneDrop:Refresh()
        page.zoneDrop:SetActive(#zones > 0)
        page.prevZone:SetActive(#zones > 1)
        page.nextZone:SetActive(#zones > 1)
        local pages = math.max(1, math.ceil(#entries / MOB_ROWS))
        page.page = math.max(1, math.min(page.page or 1, pages))
        page.pageText:SetText(string.format(L["MOBS_PAGE"], page.page, pages))
        page.prevPage:SetActive(page.page > 1)
        page.nextPage:SetActive(page.page < pages)
        page.empty:SetShown(#entries == 0)
        page.empty:SetText((search ~= "" and page.zone and #MK.MobDB:Entries(page.zone) > 0)
            and string.format(L["MOBS_NO_MATCH"], page.zone, search) or L["MOBS_EMPTY"])
        for i, row in ipairs(page.rows) do
            local data = entries[(page.page - 1) * MOB_ROWS + i]
            rowData[i] = data
            row:SetShown(data ~= nil)
            if data then
                local e = data.entry
                row.levels:SetText(MK.MobDB.LevelText(e) or "")
                row.label:SetText(data.label)
                row.choice:SetLabel(ChoiceLabel(page.zone, data.key, e.choice))
            end
        end
    end,
})

---------------------------------------------------------------------------------------------------------------
-- Briefing: per dungeon, every mob's casts with Bulwark's default priority; your choice overrides it, plus a note
-- for the group (Briefing.lua, build step 4). Paged like Mobs; dungeon picked from the ability data.
-- Columns are anchored to the card's edges (the window scales: fixed widths ran past the card [in-game 2026-11-15]).
---------------------------------------------------------------------------------------------------------------

local BRIEF_ROWS = 11
local BRIEF_ROW_H = 26
local BRIEF_HEAD_H = 22
-- x of each column inside a row (rows start 10 px into the card); the note column runs to the row's right edge.
local COL_SPELL, COL_DEFAULT, COL_YOURS, COL_NOTE = 18, 194, 262, 376
local COL_SPELL_W, COL_DEFAULT_W, COL_YOURS_W = 170, 64, 104
local briefData = {}   -- [row index] = AbilityRows item (plain table, see rowData)
local briefPage
local PRIO_TEXT_COLOR = { must = "ffff5555", should = "ffffd100", info = "ff66ccff", ignore = "ff9d9d9d",
                          dispel = "ffcc88ff" }
local SEEN_MARK = " |TInterface\\RaidFrame\\ReadyCheck-Ready:12|t"   -- seen in play (tooltip says how)

local function PrioText(prio)
    return "|c" .. PRIO_TEXT_COLOR[prio] .. L["BRIEF_PRIO_" .. prio] .. "|r"
end

local function DefaultLabel()
    return "|cff9d9d9d" .. L["BRIEF_PAGE_DEFAULT"] .. "|r"
end

local function BriefPrioOptions(spell)
    local opts = { { key = "", label = DefaultLabel() } }
    for _, prio in ipairs(spell and MK.Briefing.Choices(spell) or {}) do opts[#opts + 1] = { key = prio, label = PrioText(prio) } end
    return opts
end

-- Raids, then dungeons, with ability data or with casts seen in play (Forever-only dungeons fill this way).
local function BriefInstances()
    local list, seen = {}, {}
    for id, name in pairs(MK.MobAbilityInstances or {}) do list[#list + 1] = { key = id, name = name }; seen[id] = true end
    for id, name in pairs(MK.Briefing.LearnedInstances()) do
        if not seen[id] then list[#list + 1] = { key = id, name = name } end
    end
    for _, z in ipairs(list) do
        z.label, z.here, z.raid = z.name, z.key == MK.Plates.instanceID, MK.RaidInstances[z.key] == true
    end
    return SortZones(list)
end

local function SaveNote(i, box)
    local r = briefData[i]
    if not (r and r.spell) then return end
    local o = r.override or {}
    MK.Briefing.SetOverride(r.mob, r.spell.id, o.prio, box:GetText())
end

-- Grey "note for the group" in an empty, unfocused box.
local function UpdatePlaceholder(box)
    box.placeholder:SetShown(box:GetText() == "" and not box:HasFocus())
end

local function BriefRow(parent, i)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(BRIEF_ROW_H)
    row.mob = Kit.Text(row, 12, C.goldText)
    row.mob:SetPoint("LEFT", 2, 0)
    row.spellBtn = CreateFrame("Button", nil, row)
    row.spellBtn:SetPoint("LEFT", COL_SPELL, 0)
    row.spellBtn:SetSize(COL_SPELL_W, BRIEF_ROW_H)
    row.spell = Kit.Text(row.spellBtn, 12)
    row.spell:SetPoint("LEFT", 0, 0)
    row.spell:SetWidth(COL_SPELL_W)
    row.spell:SetWordWrap(false)
    row.spellBtn:SetScript("OnEnter", function(self)
        local r = briefData[i]
        if not (r and r.spell) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(MK.Abilities.Describe(r.spell), 1, 1, 1, 1, true)
        GameTooltip:AddLine(string.format(L["BRIEF_PAGE_DEFAULT_TIP"], PrioText(r.auto), L["BRIEF_MEANS_" .. r.auto])
            .. (r.autoSource == "hint" and L["BRIEF_PAGE_FROM_HINT"] or ""), nil, nil, nil, true)
        if r.seen then
            GameTooltip:AddLine(string.format(r.seen.how == "kick" and L["BRIEF_SEEN_KICK"] or L["BRIEF_SEEN_HIT"],
                r.seen.n or 1), 0.4, 1, 0.4, true)
        end
        GameTooltip:Show()
    end)
    row.spellBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.auto = Kit.Text(row, 12)
    row.auto:SetPoint("LEFT", COL_DEFAULT, 0)
    row.auto:SetWidth(COL_DEFAULT_W)
    row.auto:SetJustifyH("LEFT")
    row.prio = Kit.AttachList(Kit.Button(row, "", COL_YOURS_W),
        function() return BriefPrioOptions(briefData[i] and briefData[i].spell) end,
        function() local r = briefData[i]; return r and r.yours or "" end,
        function(prio)
            local r = briefData[i]
            if not (r and r.spell) then return end
            MK.Briefing.SetOverride(r.mob, r.spell.id, prio ~= "" and prio or nil, r.override and r.override.note)
        end, 110,
        function()
            local r = briefData[i]
            if r and r.spell then MK.Briefing.SetOverride(r.mob, r.spell.id, nil, r.override and r.override.note) end
        end)
    row.prio:SetPoint("LEFT", COL_YOURS, 0)
    Kit.Tooltip(row.prio, L["BRIEF_COL_YOURS"], L["BRIEF_PAGE_PRIO_DESC"])
    row.note = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
    row.note:SetHeight(20)
    row.note:SetPoint("LEFT", COL_NOTE + 6, 0)    -- InputBoxTemplate's left cap sits 5 px outside the box
    row.note:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.note:SetAutoFocus(false)
    row.note:SetMaxLetters(80)
    row.note.placeholder = Kit.Text(row.note, 11, C.muted)
    row.note.placeholder:SetPoint("LEFT", 2, 0)
    row.note.placeholder:SetPoint("RIGHT", -2, 0)
    row.note.placeholder:SetJustifyH("LEFT")
    row.note.placeholder:SetWordWrap(false)
    row.note.placeholder:SetText(L["BRIEF_PAGE_NOTE_HINT"])
    row.note:SetScript("OnTextChanged", UpdatePlaceholder)
    row.note:SetScript("OnEditFocusGained", UpdatePlaceholder)
    row.note:SetScript("OnEnterPressed", function(self)
        SaveNote(i, self)
        self:ClearFocus()
    end)
    row.note:SetScript("OnEscapePressed", function(self)
        self.cancel = true
        self:ClearFocus()
        briefPage:refresh()
    end)
    row.note:SetScript("OnEditFocusLost", function(self)
        UpdatePlaceholder(self)
        if self.cancel then self.cancel = false return end
        SaveNote(i, self)
    end)
    row.note:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["BRIEF_COL_NOTE"], 1, 1, 1)
        local r = briefData[i]
        if r and r.hintNote then GameTooltip:AddLine(string.format(L["BRIEF_PAGE_HINT_NOTE"], r.hintNote), 1, 0.82, 0, true) end
        GameTooltip:AddLine(L["BRIEF_PAGE_NOTE_DESC"], nil, nil, nil, true)
        GameTooltip:Show()
    end)
    row.note:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

-- Before other rows are shown (page, dungeon, search...): saves the note you're typing. Its box stays focused when you click a
-- button, and would save to whichever mob its row shows by then.
local function FinishNote()
    for i, row in ipairs(briefPage.rows) do
        if row.note:HasFocus() then
            SaveNote(i, row.note)
            row.note.cancel = true      -- saved: losing the focus must not save again
            row.note:ClearFocus()
        end
    end
end

local function BriefKnown(id)
    return id ~= nil and ((MK.MobAbilities and MK.MobAbilities[id]) or next(MK.Briefing.LearnedMobs(id))) ~= nil
end

-- The dungeon or raid you're in, if Briefing knows it.
local function BriefHere()
    local here = MK.Plates.instanceID
    return BriefKnown(here) and here or nil
end

-- Which zone the page shows (user, 2026-12-29): walking into a dungeon or raid shows it, until you pick another; elsewhere it's
-- the last one you looked at, also after a relog (per character).
local function FollowBrief(page)
    local here, char = BriefHere(), NS.char.marking
    if here ~= page.here then
        page.here = here        -- first: saving the note refreshes the page
        if here and here ~= page.instance then
            FinishNote()
            page.instance, page.page = here, 1
        end
    end
    if not BriefKnown(page.instance) then
        page.instance = here or (BriefKnown(char.briefZone) and char.briefZone) or 389   -- never used: Ragefire Chasm
    end
    char.briefZone = page.instance
end

-- Shows other rows: dungeon and page if given, else the first page of the same dungeon.
local function ShowBrief(instance, pageNo)
    FinishNote()
    if instance then briefPage.here = BriefHere() end     -- your pick counts, even just after zoning
    briefPage.instance, briefPage.page = instance or briefPage.instance, pageNo or 1
    briefPage:refresh()
end

local function StepBriefZone(delta)
    local list = BriefInstances()
    local idx = 1
    for i, z in ipairs(list) do if z.key == briefPage.instance then idx = i end end
    idx = (idx - 1 + delta) % #list + 1
    ShowBrief(list[idx].key)
end

briefPage = NS:AddPage(area.key, {
    key = "briefing",
    title = NS.L["PAGE_BRIEFING"],
    build = function(page, parent)
        page.page = 1
        page.prevZone = Kit.Button(parent, L["BTN_PREV"], 28, function() StepBriefZone(-1) end)
        page.prevZone:SetPoint("TOPLEFT", 0, 0)
        page.zoneDrop = Kit.Dropdown(parent, 320, function() return ZoneOptions(BriefInstances()) end, function() return page.instance end, function(id) ShowBrief(id) end)
        page.zoneDrop:SetPoint("LEFT", page.prevZone, "RIGHT", 6, 0)
        page.nextZone = Kit.Button(parent, L["BTN_NEXT"], 28, function() StepBriefZone(1) end)
        page.nextZone:SetPoint("LEFT", page.zoneDrop, "RIGHT", 6, 0)
        -- As on Mobs: part of a mob's name, stays when you change dungeon.
        page.search = Kit.SearchBox(parent, L["BRIEF_PAGE_SEARCH"], function() ShowBrief() end)
        page.search:SetPoint("TOPLEFT", page.nextZone, "TOPRIGHT", 10, 0)
        page.search:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
        -- The tile switch lives here (was Marking > Options, which is about pack planning).
        page.tile = Kit.Checkbox(parent, L["OPT_BRIEF_TILE"], L["OPT_BRIEF_TILE_DESC"], function(checked)
            MK:Set("briefTile", checked)
            MK.BriefingTile:Refresh()
        end)
        page.tile:SetPoint("TOPLEFT", 0, -28)
        -- Off each session: the short list is what needs attention, the rest is for the odd note.
        page.showAll = Kit.Checkbox(parent, L["BRIEF_SHOW_ALL"], L["BRIEF_SHOW_ALL_DESC"], function(checked)
            page.all = checked
            ShowBrief()
        end)
        page.showAll:SetPoint("LEFT", page.tile.Text, "RIGHT", 14, 0)

        local cardH = BRIEF_HEAD_H + BRIEF_ROWS * BRIEF_ROW_H + 18
        local card = Card(parent, nil, -58, cardH)
        -- Column headings
        local heads = { { COL_SPELL, "BRIEF_COL_SPELL" }, { COL_DEFAULT, "BRIEF_COL_DEFAULT" },
                        { COL_YOURS, "BRIEF_COL_YOURS" }, { COL_NOTE, "BRIEF_COL_NOTE" } }
        for _, h in ipairs(heads) do
            local fs = Kit.Text(card, 11, C.muted)
            fs:SetPoint("TOPLEFT", 10 + h[1], -10)
            fs:SetText(L[h[2]])
        end
        Kit.HLine(card, -10 - BRIEF_HEAD_H + 4, C.line, 10)
        page.rows = {}
        for i = 1, BRIEF_ROWS do
            local row = BriefRow(card, i)
            row:SetPoint("TOPLEFT", 10, -10 - BRIEF_HEAD_H - (i - 1) * BRIEF_ROW_H)
            row:SetPoint("RIGHT", card, "RIGHT", -10, 0)
            page.rows[i] = row
        end
        page.empty = Kit.Paragraph(card, L["BRIEF_PAGE_EMPTY"], 420, 12, C.muted)
        page.empty:SetPoint("TOPLEFT", 10 + COL_SPELL, -10 - BRIEF_HEAD_H - 8)

        local by = -58 - cardH - 8
        page.nextPage = Kit.Button(parent, L["BTN_NEXT"], 28, function() ShowBrief(nil, page.page + 1) end)
        page.nextPage:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, by)
        page.pageText = Kit.Text(parent, 12)
        page.pageText:SetPoint("RIGHT", page.nextPage, "LEFT", -8, 0)
        page.prevPage = Kit.Button(parent, L["BTN_PREV"], 28, function() ShowBrief(nil, page.page - 1) end)
        page.prevPage:SetPoint("RIGHT", page.pageText, "LEFT", -8, 0)
        -- What the priorities do, in one place (instead of a tooltip per row)
        page.help = Kit.Paragraph(parent, L["BRIEF_PAGE_HELP"], 400, 11, C.muted)
        page.help:SetPoint("TOPLEFT", 0, by)
        page.help:SetPoint("RIGHT", page.prevPage, "LEFT", -16, 0)
    end,
    refresh = function(page)
        page.tile:SetChecked(MK:Get("briefTile") and true or false)
        FollowBrief(page)
        page.zoneDrop:Refresh()
        local search = strtrim(page.search:GetText() or "")
        local rows = MK.Briefing.AbilityRows(page.instance, not page.all, search)
        page.empty:SetShown(#rows == 0)
        if #rows == 0 then
            local text = L["BRIEF_PAGE_EMPTY"]
            if search ~= "" and not page.all and #MK.Briefing.AbilityRows(page.instance, false, search) > 0 then
                text = string.format(L["BRIEF_PAGE_NO_MATCH_SHORT"], search)
            elseif search ~= "" then
                local name = "?"
                for _, z in ipairs(BriefInstances()) do if z.key == page.instance then name = z.name end end
                text = string.format(L["BRIEF_PAGE_NO_MATCH"], name, search)
            end
            page.empty:SetText(text)
        end
        local pages = math.max(1, math.ceil(#rows / BRIEF_ROWS))
        page.page = math.max(1, math.min(page.page or 1, pages))
        page.pageText:SetText(string.format(L["MOBS_PAGE"], page.page, pages))
        page.prevPage:SetActive(page.page > 1)
        page.nextPage:SetActive(page.page < pages)
        for i, row in ipairs(page.rows) do
            local r = rows[(page.page - 1) * BRIEF_ROWS + i]
            briefData[i] = r
            row:SetShown(r ~= nil)
            if r then
                local isMob = r.spell == nil
                row.mob:SetShown(isMob)
                row.spellBtn:SetShown(not isMob)
                row.auto:SetShown(not isMob)
                row.prio:SetShown(not isMob)
                row.note:SetShown(not isMob)
                if isMob then
                    row.mob:SetText(r.mob .. (r.boss and ("  |cff9d9d9d" .. L["BRIEF_BOSS"] .. "|r") or "")
                        .. (r.stun and ("  " .. r.stun) or ""))
                else
                    row.spell:SetText(MK.Briefing.SpellName(r.spell.id) .. (r.seen and SEEN_MARK or ""))
                    row.auto:SetText(PrioText(r.auto))
                    local o = r.override
                    row.prio:SetLabel(r.yours and PrioText(r.yours) or DefaultLabel())
                    if not row.note:HasFocus() then row.note:SetText(o and o.note or "") end
                    -- A curated hint's note shows in grey until you write your own (yours replaces it).
                    row.note.placeholder:SetText(r.hintNote and string.format(L["BRIEF_PAGE_HINT_NOTE"], r.hintNote)
                        or L["BRIEF_PAGE_NOTE_HINT"])
                    UpdatePlaceholder(row.note)
                end
            end
        end
    end,
})
MK:On("BRIEFING_CHANGED", function() RefreshIfShown(briefPage) end)

---------------------------------------------------------------------------------------------------------------
-- Options
---------------------------------------------------------------------------------------------------------------

local OPTIONS = {
    { key = "overlay", text = "OPT_OVERLAY" },
    { key = "shiftSelect", text = "OPT_SHIFT" },
    { key = "nearOnly", text = "OPT_NEAR" },
    { key = "record", text = "OPT_RECORD" },
    { key = "learnNames", text = "OPT_LEARN" },
    { key = "packList", text = "OPT_PACKLIST", tip = "OPT_PACKLIST_TIP" },
}

-- Rows stack by each description's real height, at the card's real width (the window scales: a fixed width ran past
-- the card's right edge [in-game 2026-11-15]). Runs again whenever the card's width changes.
local function LayoutOptions(page)
    local card = page.card
    local w = tonumber(card:GetWidth()) or 0
    if w <= 0 then w = 640 end
    if page.laidOutAt == w then return end
    page.laidOutAt = w
    local rowY = -38
    for _, opt in ipairs(OPTIONS) do
        local cb, note = page.boxes[opt.key], page.notes[opt.key]
        cb:ClearAllPoints()
        cb:SetPoint("TOPLEFT", 12, rowY)
        note:ClearAllPoints()
        note:SetPoint("TOPLEFT", 44, rowY - 24)
        note:SetWidth(w - 44 - 16)
        local h = tonumber(note:GetStringHeight()) or 0
        if h <= 0 then h = 28 end
        rowY = rowY - 24 - h - 6     -- tight: six options just fit the window
    end
    card:SetHeight(-rowY)
end

NS:AddPage(area.key, {
    key = "options",
    title = NS.L["PAGE_OPTIONS"],
    build = function(page, parent)
        local y = Kit.PageHeader(parent, NS.L["PAGE_OPTIONS"], NS.L["MARK_OPTIONS_DESC"])
        local card = Card(parent, NS.L["MARK_CARD_PLANNING"], y, 40)
        page.card, page.boxes, page.notes = card, {}, {}
        for _, opt in ipairs(OPTIONS) do
            page.boxes[opt.key] = Kit.Checkbox(card, L[opt.text], opt.tip and L[opt.tip], function(checked)
                MK:Set(opt.key, checked)
                if opt.key == "overlay" then
                    MK.Overlay:Show(MK.Planner.plan)
                elseif opt.key == "nearOnly" then
                    if checked then
                        for token, rec in pairs(MK.Plates.records) do
                            rec.far, rec.hidden = MK.Plates.IsFar(token), MK.Plates.IsHidden(token)
                        end
                    end
                    MK.Plates.Changed()
                elseif opt.key == "packList" then
                    MK.PackList:OnOption()
                end
            end)
            page.notes[opt.key] = Note(card, L[opt.text .. "_DESC"], 44, 0, 560)
        end
        card:HookScript("OnSizeChanged", function() LayoutOptions(page) end)
        LayoutOptions(page)
    end,
    refresh = function(page)
        for key, cb in pairs(page.boxes) do cb:SetChecked(MK:Get(key) and true or false) end
        LayoutOptions(page)
    end,
})

---------------------------------------------------------------------------------------------------------------
-- Keys
---------------------------------------------------------------------------------------------------------------

local KEY_ROWS = {
    { button = "PackButton", label = "KEY_PACK" },
    { button = "SkullButton", label = "KEY_SKULL" },
    { button = "CycleButton", label = "KEY_CYCLE" },
    { button = "ClearButton", label = "KEY_CLEAR" },
    { button = "PickButton", label = "KEY_PICK" },
    { button = "BriefButton", label = "KEY_BRIEF" },
}

NS:AddPage(area.key, {
    key = "keys",
    title = NS.L["PAGE_KEYS"],
    build = function(page, parent)
        local y = Kit.PageHeader(parent, NS.L["PAGE_KEYS"], NS.L["MARK_KEYS_DESC"])
        local card = Card(parent, NS.L["MARK_CARD_KEYS"], y, 40 + #KEY_ROWS * 26 + 30)
        page.keys = {}
        for i, def in ipairs(KEY_ROWS) do
            local name = Kit.Text(card, 12)
            name:SetPoint("TOPLEFT", 16, -42 - (i - 1) * 26)
            name:SetText(NS.L[def.label])
            local key = Kit.Text(card, 12, C.goldText)
            key:SetPoint("TOPLEFT", 330, -42 - (i - 1) * 26)
            page.keys[def.button] = key
        end
        Note(card, NS.L["MARK_KEYS_WHERE"], 16, -42 - #KEY_ROWS * 26 - 4, 600)
    end,
    refresh = function(page)
        local keys = MK.Keys.Current()
        for button, fs in pairs(page.keys) do
            fs:SetText(keys[button] or L["KEY_UNBOUND"])
        end
    end,
})

MK:On("SETUP_CHANGED", function() RefreshIfShown(teamPage) end)
MK:On("MOBDB_CHANGED", function() RefreshIfShown(mobsPage) end)
-- Closing the window empties the searches: next time the whole list is there.
NS:On("WINDOW_CHANGED", function(shown)
    if shown then return end
    for _, page in ipairs({ mobsPage, briefPage }) do
        if page.search then page.search:SetText("") end
    end
end)

---------------------------------------------------------------------------------------------------------------
-- /bwk mark ...: from TankMarkForever UI/Commands.lua
---------------------------------------------------------------------------------------------------------------

local function OnOff(v) return v and NS.L["STATUS_ON"] or NS.L["STATUS_OFF"] end

local function Status()
    MK:Print("%s: %s", NS.L["AREA_MARKING"], OnOff(MK.isEnabled))
    print(string.format(L["STATUS_OPTIONS"], OnOff(MK:Get("overlay")), OnOff(MK:Get("shiftSelect"))))
    local keys = MK.Keys.Current()
    print(string.format(L["STATUS_KEYS"], keys.PackButton or L["KEY_UNBOUND"], keys.SkullButton or L["KEY_UNBOUND"],
        keys.CycleButton or L["KEY_UNBOUND"], keys.ClearButton or L["KEY_UNBOUND"]))
    local zoneMobs = MK.db.mobs[MK.Plates.zone] or { names = {} }
    local nNames, nTuned = 0, 0
    for _, entry in pairs(zoneMobs.names) do
        nNames = nNames + 1
        if entry.choice then nTuned = nTuned + 1 end
    end
    print(string.format(L["STATUS_ZONE"], MK.Plates.zone, MK.Plates.inInstance and "instance" or "open world",
        nNames, nTuned))
    local id = MK.Plates.instanceID
    print(string.format(L["STATUS_INSTANCE"], tostring(id),
        (id and MK.InstanceMobs[id]) and L["STATUS_DATA_YES"] or L["STATUS_DATA_NO"]))
end

area.commandHelp = {
    "|cffffd160/bwk mark|r announce||plan||status  " .. NS.L["HELP_MARK_MAIN"],
    "|cffffd160/bwk mark|r select clear, overlay  " .. NS.L["HELP_MARK_MISC"],
    "|cffffd160/bwk mark abilities|r [name]  " .. NS.L["HELP_MARK_ABILITIES"],
    "|cffffd160/bwk mark brief|r [preview||status||test]  " .. NS.L["HELP_MARK_BRIEF"],
}

function area.command(args)
    local cmd, arg1, arg2 = strsplit(" ", string.lower(strtrim(args or "")))
    local running = NS:IsAreaRunning("marking")
    if cmd == "announce" then
        MK.Team:Announce()
    elseif cmd == "status" then
        Status()
    elseif cmd == "abilities" then
        -- The name keeps its case: take it from the raw arguments.
        MK.Abilities.Report((args or ""):match("^%s*%S+%s+(.-)%s*$"))
    elseif not running then
        MK:Print(NS.L["MARK_NOT_RUNNING"])
    elseif cmd == "plan" then
        MK.Planner:Report()
    elseif cmd == "brief" then
        if arg1 == "preview" then
            MK.Briefing.Preview()
        elseif arg1 == "test" then
            MK.BriefingTile.ToggleSoloTest()
        elseif arg1 == "status" then
            MK.BriefingTile.Status()
        else
            MK.BriefingTile.Post()
        end
    elseif cmd == "select" and arg1 == "clear" then
        MK.Plates:ClearSelection()
    elseif cmd == "overlay" then
        MK:Set("overlay", not MK:Get("overlay"))
        MK.Overlay:Show(MK.Planner.plan)
        MK:Print("%s: %s", L["OPT_OVERLAY"], OnOff(MK:Get("overlay")))
    else
        for _, line in ipairs(area.commandHelp) do print("  " .. line) end
    end
end

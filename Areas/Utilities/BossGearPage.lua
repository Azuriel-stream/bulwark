local ADDON_NAME, NS = ...
local L, Kit, Gear, BossGear, Prepare = NS.L, NS.Kit, NS.GearAudit, NS.BossGear, NS.Prepare
local C = Kit.C

-- Boss gear page (BossGear.lua has the reminder): per boss the school that hits the tank, and which set to put on for it.
local ROWS, ROW_H = 8, 38      -- 9 ran past the bottom of the window [in-game screenshot 2026-12-31]
local AUTO, NONE, SET = "auto", "none", "set:"

local function Options(enc)
    local options = {}
    if enc.on then
        local set = BossGear.ResistanceSet(enc.school)
        options[1] = { key = AUTO, icon = set and set.icon,
                       label = set and string.format(L["BG_AUTO"], set.name) or string.format(L["BG_AUTO_NONE"], L["SCHOOL_" .. enc.school]) }
    end
    options[#options + 1] = { key = NONE, label = L["BG_NO_CHANGE"] }
    for _, set in ipairs(Gear.Sets()) do
        if not set.current then options[#options + 1] = { key = SET .. set.key, label = set.name, icon = set.icon } end
    end
    return options
end

local function Current(enc)
    local choice = BossGear:Choice(enc)
    if choice then return SET .. choice end
    return choice == nil and enc.on and AUTO or NONE
end

local function Row(card)
    local row = CreateFrame("Frame", nil, card)
    row.name = Kit.Text(row, 12)
    row.name:SetPoint("TOPLEFT", 6, -5)
    row.name:SetWordWrap(false)
    row.where = Kit.Text(row, 11, C.muted)
    row.where:SetPoint("TOPLEFT", 6, -21)
    row.where:SetWordWrap(false)
    row.drop = Kit.Dropdown(row, 240, function() return row.data and Options(row.data) or {} end,
        function() return row.data and Current(row.data) end,
        function(key)
            local enc = row.data
            if not enc then return end
            local choice
            if key == NONE then
                if enc.on then choice = false end       -- the others have no suggestion to turn off
            elseif key ~= AUTO then
                choice = key:sub(#SET + 1)
            end
            BossGear:Choose(enc, choice)
            row.drop:Refresh()
        end)
    row.drop:SetPoint("RIGHT", -4, 0)
    row.name:SetPoint("TOPRIGHT", -256, -5)
    row.where:SetPoint("TOPRIGHT", -256, -21)
    return row
end

NS:AddPage("utilities", {
    key = "bosses",
    title = L["PAGE_BOSS_GEAR"],
    before = "options",
    build = function(page, parent)
        local y = Kit.PageHeader(parent, L["PAGE_BOSS_GEAR"], L["BG_DESC"])
        local label = Kit.Text(parent, 12, C.goldText)
        label:SetPoint("TOPLEFT", 2, y - 6)
        label:SetText(L["BG_WHERE"])
        page.place = Kit.Dropdown(parent, 220, function()
            local options = {}
            for _, p in ipairs(NS.BossSchools) do options[#options + 1] = { key = p.key, label = Prepare.PlaceName(p.key) } end
            return options
        end, function() return page.at end, function(key)
            page.at = key
            page.list.offset = 0
            page:refresh()
        end)
        page.place:SetPoint("LEFT", label, "RIGHT", 12, 0)
        y = y - 34
        local card = Kit.Card(parent, L["BG_CARD"])
        card:SetPoint("TOPLEFT", 0, y)
        card:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
        card:SetHeight(40 + ROWS * ROW_H + 6)
        page.list = Kit.ScrollRows(card, ROWS, -36, ROW_H, Row)
        page.hint = Kit.Text(parent, 11, C.muted)
        page.hint:SetPoint("TOPLEFT", 2, y - (40 + ROWS * ROW_H + 6) - 6)
        local events = CreateFrame("Frame")
        events:RegisterEvent("EQUIPMENT_SETS_CHANGED")
        events:SetScript("OnEvent", function()
            if page.frame and page.frame:IsShown() then page:refresh() end
        end)
    end,
    refresh = function(page)
        page.at = page.at or Prepare:Plan() or NS.BossSchools[1].key
        local place = BossGear.PlaceByKey(page.at)
        page.place:Refresh()
        page.hint:SetText(not NS.db.audit.checkBossSet and L["BG_HINT_OFF"] or place.instance and L["BG_HINT_RAID"] or L["BG_HINT_DUNGEON"])
        local rows = {}
        for i, enc in ipairs(place) do rows[i] = enc end
        page.list:Show(rows, function(row, enc)
            row.name:SetText(enc.name)
            local text = string.format(L[enc.share >= 20 and "BG_SHARE" or "BG_SHARE_LOW"], L["SCHOOL_" .. enc.school], enc.share)
            if enc.instance then text = (NS.Marking.MobAbilityInstances[enc.instance] or "?") .. ". " .. text end
            row.where:SetText(text)
            row.drop:Refresh()
        end)
    end,
})

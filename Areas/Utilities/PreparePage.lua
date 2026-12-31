local ADDON_NAME, NS = ...
local L, Kit, Gear, Bank, Prepare = NS.L, NS.Kit, NS.GearAudit, NS.GearBank, NS.Prepare
local C = Kit.C

-- Prepare page (Prepare.lua has the lists and the counting). Two views of the same rows: what's still missing and where it
-- is, with what you already have below it (user, 2026-12-31: a covered row that isn't there looks like a bug), and the
-- list for editing.

local GOOD = { 0.30, 0.85, 0.45, 1 }
local ROWS, ROW_H = 8, 38
local NONE = "none"

-- Tooltip of a row, here and in the bank panel: the item, then every place with how old that count is.
function Prepare.ShowTooltip(owner, st)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local shown = st.row.item and GameTooltip.SetItemByID and pcall(GameTooltip.SetItemByID, GameTooltip, st.row.item)
    if not shown then GameTooltip:SetText(st.name, 1, 1, 1) end
    local g, m = C.goldText, C.muted
    if st.gone or st.ignored then
        GameTooltip:AddLine(Prepare.Where(st), m[1], m[2], m[3], true)
        GameTooltip:Show()
        return
    end
    GameTooltip:AddDoubleLine(L["PREP_TIP_WITH"], string.format(L["PREP_COUNT"], st.have, st.need), 1, 1, 1, g[1], g[2], g[3])
    if #st.with > 0 then GameTooltip:AddLine(Prepare.With(st), m[1], m[2], m[3], true) end
    for _, p in ipairs(Prepare.Places(st)) do
        GameTooltip:AddDoubleLine(p.text, p.age or L["PREP_TIP_NOW"], 1, 1, 1, m[1], m[2], m[3])
    end
    if #st.lost > 0 then
        GameTooltip:AddLine(string.format(L["BANK_NOT_FOUND"], Bank.PieceNames(st.lost)), C.warn[1], C.warn[2], C.warn[3], true)
    end
    if st.ordered > 0 then GameTooltip:AddLine(string.format(L["PREP_ORDERED"], st.ordered), g[1], g[2], g[3], true) end
    GameTooltip:Show()
end

-- One row for both views: icon, name, where; on the right count + buttons, or the amount with - and +.
local function Row(card)
    local row = CreateFrame("Button", nil, card)
    row.hover = Kit.Fill(row, { 1, 1, 1, 0 })
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(26, 26)
    row.icon:SetPoint("LEFT", 6, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.name = Kit.Text(row, 12)
    row.name:SetWordWrap(false)
    row.where = Kit.Text(row, 11, C.muted)
    row.where:SetPoint("TOPLEFT", 40, -21)
    row.where:SetWordWrap(false)
    local function B(text, width, onClick)
        local b = Kit.Button(row, text, width, function() if row.data then onClick(row.data) end end)
        b:SetHeight(20)
        return b
    end
    local function Step(sign)
        return function(st)
            Prepare:SetAmount(Prepare:Plan(), st.key, (st.row.n or 1) + sign * (IsShiftKeyDown() and 5 or 1))
        end
    end
    row.skip = B(L["PREP_SKIP"], 86, function(st) Prepare:SetSkipped(Prepare:Plan(), st.key, not st.skipped) end)
    row.order = B("", 78, function(st) Prepare:Order(st) end)
    row.remove = B("x", 20, function(st) Prepare:Remove(Prepare:Plan(), st.key) end)
    row.plus, row.minus = B("+", 20, Step(1)), B("-", 20, Step(-1))
    row.count = Kit.Text(row, 12)
    row.count:SetJustifyH("RIGHT")
    row.skip:SetPoint("RIGHT", -4, 0)
    row.order:SetPoint("RIGHT", row.skip, "LEFT", -6, 0)
    row.remove:SetPoint("RIGHT", -4, 0)
    row.plus:SetPoint("RIGHT", row.remove, "LEFT", -16, 0)
    row.minus:SetPoint("RIGHT", row.plus, "LEFT", -44, 0)
    row.skip:HookScript("OnEnter", function(self)
        local st = row.data
        if not st then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self:GetLabel(), 1, 1, 1)
        GameTooltip:AddLine(st.skipped and L["PREP_UNSKIP_DESC"] or L["PREP_SKIP_DESC"], nil, nil, nil, true)
        GameTooltip:Show()
    end)
    row.skip:HookScript("OnLeave", function() GameTooltip:Hide() end)
    row.order:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self:GetLabel(), 1, 1, 1)
        GameTooltip:AddLine(L["PREP_ORDER_DESC"], nil, nil, nil, true)
        GameTooltip:Show()
    end)
    row.order:HookScript("OnLeave", function() GameTooltip:Hide() end)
    for _, b in ipairs({ row.plus, row.minus }) do Kit.Tooltip(b, L["PREP_AMOUNT_TIP"]) end
    row:SetScript("OnEnter", function(self)
        self.hover:SetColorTexture(1, 1, 1, 0.05)
        if self.data then Prepare.ShowTooltip(self, self.data) end
    end)
    row:SetScript("OnLeave", function(self)
        self.hover:SetColorTexture(1, 1, 1, 0)
        GameTooltip:Hide()
    end)
    return row
end

local function FillRow(row, st, editing)
    row.icon:SetTexture(st.icon or 134400)
    row.name:SetText(st.row.set and string.format(L["PREP_SET_NAME"], st.name) or st.name)
    local covered = not Prepare.IsOpen(st) and st.short == 0 and not st.ignored
    local off = not covered and (st.skipped or st.ignored)
    Kit.SetTextColor(row.name, not editing and (off or covered) and C.muted or C.text)
    row.icon:SetAlpha(not editing and (off or covered) and 0.5 or 1)
    local where = editing and (st.gone or st.ignored) and Prepare.Where(st) or ""
    if not editing then
        where = covered and Prepare.With(st) or st.skipped and L["PREP_SKIPPED"] or Prepare.Where(st)
    end
    row.where:SetText(where)

    local order = not editing and not off and not covered and Prepare.CanOrder(st) or 0
    row.skip:SetShown(not editing and not covered and not st.gone and not st.ignored)
    row.skip:SetLabel(st.skipped and L["PREP_UNSKIP"] or L["PREP_SKIP"])
    row.order:SetShown(order > 0)
    row.order:SetLabel(string.format(L["PREP_ORDER"], order))
    row.remove:SetShown(editing)
    row.plus:SetShown(editing and not st.row.set)
    row.minus:SetShown(editing and not st.row.set)
    row.minus:SetActive((st.row.n or 1) > 1)
    row.count:ClearAllPoints()
    if editing then
        row.count:SetPoint("CENTER", row.plus, "LEFT", -22, 0)
        row.count:SetText(st.row.set and "" or tostring(st.row.n))
        Kit.SetTextColor(row.count, C.text)
    else
        if covered then
            row.count:SetPoint("RIGHT", -8, 0)
        else
            row.count:SetPoint("RIGHT", order > 0 and row.order or row.skip, "LEFT", -12, 0)
        end
        row.count:SetText((st.gone or off) and "" or string.format(L["PREP_COUNT"], st.have, st.need))
        Kit.SetTextColor(row.count, covered and GOOD or C.warn)
    end
    -- Both texts end left of the count or the "-" button. Anchored by their tops only: a RIGHT anchor would pull a text
    -- that also has a TOPLEFT one towards the middle of the row.
    local right = editing and -134 or order > 0 and -248 or covered and -90 or -164
    local y = where == "" and -12 or -5
    row.name:ClearAllPoints()
    row.name:SetPoint("TOPLEFT", 40, y)
    row.name:SetPoint("TOPRIGHT", right, y)
    row.where:SetPoint("TOPRIGHT", right, -21)
end

---------------------------------------------------------------------------------------------------------------
-- The Add list: a folding heading per kind
---------------------------------------------------------------------------------------------------------------

local open = {}         -- [kind] = true: heading unfolded (this session)

-- What an entry is, while the mouse is over it (user, 2026-12-31).
local function OfferTooltip(o)
    local row = o.row
    if row.item then
        if not (GameTooltip.SetItemByID and pcall(GameTooltip.SetItemByID, GameTooltip, row.item)) then
            GameTooltip:SetText(o.label, 1, 1, 1)
        end
        return
    end
    GameTooltip:SetText(o.label, 1, 1, 1)
    GameTooltip:AddLine(L[row.any and "PREP_ANY_TIP" or "PREP_SET_TIP"], nil, nil, nil, true)
end

-- text = what's typed in the list's search field: then one flat list, with what usually isn't offered at the end.
local function AddOptions(text)
    local plan, options = Prepare:Plan(), {}
    if not plan then return options end
    text = strtrim(text or ""):lower()
    local found, others = {}, {}
    local function Group(kind, entries)
        if #entries == 0 then return end
        options[#options + 1] = { header = true, key = "h:" .. kind, label = Prepare.KindName("PREP_KIND_", kind), folded = not open[kind],
                                  onFold = function(folded) open[kind] = not folded end }
        for _, o in ipairs(entries) do options[#options + 1] = o end
    end
    local function Offer(entries, row, label, icon)
        local key = Prepare.RowKey(row)
        if not Prepare:Has(plan, key) and (text == "" or label:lower():find(text, 1, true)) then
            entries[#entries + 1] = { key = key, label = label, icon = icon, row = row, tip = OfferTooltip }
        end
    end
    local sets = {}
    for _, s in ipairs(Gear.Sets()) do
        if not s.current and not Bank:IsIgnored(s.key) then Offer(sets, { set = s.key }, s.name, s.icon) end
    end
    if text == "" then Group("set", sets) else found = sets end
    for _, kind in ipairs(Prepare.KINDS) do
        local entries = text == "" and {} or found
        if kind == "food" or kind == "weapon" then
            Offer(entries, { any = kind, n = Prepare.DefaultAny(kind) }, Prepare.KindName("PREP_ANY_", kind))
        end
        local function Items(into, list)
            for _, x in ipairs(list) do
                local ok, icon = pcall(C_Item.GetItemIconByID, x.item)
                Offer(into, { item = x.item, n = Prepare.DefaultAmount(x.item) }, x.name, ok and icon or nil)
            end
        end
        local good, rest = Prepare.Offer(kind, plan)
        Items(entries, good)
        if text == "" then Group(kind, entries) else Items(others, rest) end
    end
    if text == "" then return options end
    if #others > 0 then
        found[#found + 1] = { header = true, label = L["PREP_SEARCH_OTHERS"] }
        for _, o in ipairs(others) do found[#found + 1] = o end
    end
    if #found == 0 then found[1] = { header = true, label = L["PREP_SEARCH_NONE"] } end
    return found
end

-- An item on the cursor goes onto the list. true = there was one.
local function DropItem()
    if not CursorHasItem() then return false end
    local kind, id = GetCursorInfo()
    ClearCursor()
    if kind == "item" and type(id) == "number" then
        Prepare:Add(Prepare:Plan(), { item = id, n = Prepare.DefaultAmount(id) })
    end
    return true
end

---------------------------------------------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------------------------------------------

NS:AddPage("utilities", {
    key = "prepare",
    title = L["PAGE_PREPARE"],
    before = "options",
    build = function(page, parent)
        local y = Kit.PageHeader(parent, L["PAGE_PREPARE"], L["PREPARE_DESC"])
        local label = Kit.Text(parent, 12, C.goldText)
        label:SetPoint("TOPLEFT", 2, y - 6)
        label:SetText(L["PREP_LABEL"])
        page.place = Kit.Dropdown(parent, 220, function()
            local options = { { key = NONE, label = L["PREP_NOTHING"] } }
            for _, p in ipairs(Prepare.PLACES) do options[#options + 1] = { key = p.key, label = Prepare.PlaceName(p.key) } end
            return options
        end, function() return Prepare:Plan() or NONE end, function(key)
            page.editing = false
            Prepare:SetPlan(key ~= NONE and key or nil)
        end)
        page.place:SetPoint("LEFT", label, "RIGHT", 12, 0)
        page.edit = Kit.Button(parent, "", 90, function()
            page.editing = not page.editing
            page:refresh()
        end)
        page.edit:SetPoint("TOPRIGHT", 0, y)
        page.reset = Kit.Button(parent, L["PREP_BTN_RESET"], 70, function()
            local plan = Prepare:Plan()
            if not plan then return end
            Kit.Confirm(string.format(L["PREP_RESET_ASK"], Prepare.PlaceName(plan)), L["PREP_BTN_RESET"],
                function() Prepare:Reset(plan) end)
        end)
        page.reset:SetPoint("RIGHT", page.edit, "LEFT", -6, 0)
        Kit.Tooltip(page.reset, L["PREP_BTN_RESET"], L["PREP_BTN_RESET_DESC"])
        page.add = Kit.AttachList(Kit.Button(parent, L["PREP_BTN_ADD"], 90), AddOptions, function() end,
            function(_, o) Prepare:Add(Prepare:Plan(), o.row) end, 260, nil, L["PREP_SEARCH"])
        page.add:SetPoint("RIGHT", page.reset, "LEFT", -6, 0)
        Kit.Tooltip(page.add, L["PREP_BTN_ADD"], L["PREP_BTN_ADD_DESC"])
        local openList = page.add:GetScript("OnClick")
        page.add:SetScript("OnClick", function(...) if not DropItem() then openList(...) end end)
        page.add:SetScript("OnReceiveDrag", DropItem)

        y = y - 34
        local card = Kit.Card(parent, "")
        card:SetPoint("TOPLEFT", 0, y)
        card:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
        card:SetHeight(40 + ROWS * ROW_H + 6)
        page.card = card
        page.list = Kit.ScrollRows(card, ROWS, -36, ROW_H, Row)
        page.text = Kit.Paragraph(card, "", 600, 12, C.muted)
        page.text:SetPoint("TOPLEFT", 16, -44)
        page.hint = Kit.Text(parent, 11, C.muted)
        page.hint:SetPoint("TOPLEFT", 2, y - (40 + ROWS * ROW_H + 6) - 6)
        page.hint:SetText(L["PREP_COURIER_HINT"])

        local pending = false
        local function Later()
            if pending or not (page.frame and page.frame:IsShown()) then return end
            pending = true
            C_Timer.After(0.2, function()
                pending = false
                if page.frame and page.frame:IsShown() then page:refresh() end
            end)
        end
        local events = CreateFrame("Frame")
        for _, e in ipairs({ "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT", "MAIL_INBOX_UPDATE",
                             "PLAYER_EQUIPMENT_CHANGED", "EQUIPMENT_SETS_CHANGED" }) do
            pcall(events.RegisterEvent, events, e)
        end
        events:SetScript("OnEvent", Later)
        NS:On("GEAR_BANK_CHANGED", Later)
        NS:On("PREPARE_CHANGED", function()
            if page.frame and page.frame:IsShown() then page:refresh() end
        end)
    end,

    refresh = function(page)
        local plan = Prepare:Plan()
        if not plan then page.editing = false end
        local editing = page.editing == true
        page.place:Refresh()
        page.edit:SetShown(plan ~= nil)
        page.edit:SetLabel(editing and L["PREP_BTN_DONE"] or L["PREP_BTN_EDIT"])
        page.add:SetShown(editing)
        page.reset:SetShown(editing)
        page.reset:SetActive(plan ~= nil and Prepare:IsOwn(plan))
        page.hint:SetShown(not Prepare.HasCourier())

        local rows, text = {}, nil
        if not plan then
            page.card.title:SetText("")
            text = L["PREP_INTRO"]
        else
            local all, covered, skipped, missing = Prepare:Status(plan), {}, {}, 0
            for _, st in ipairs(all) do
                if editing or Prepare.IsOpen(st) then
                    rows[#rows + 1] = st
                    missing = missing + 1
                elseif not st.ignored then             -- ignored: a set the player told Bulwark to leave alone
                    table.insert(st.short == 0 and covered or skipped, st)
                end
            end
            if #all == 0 then
                text = editing and L["PREP_EMPTY"] or L["PREP_EMPTY_VIEW"]
            end
            for _, st in ipairs(covered) do rows[#rows + 1] = st end
            for _, st in ipairs(skipped) do rows[#rows + 1] = st end
            local title = missing > 0 and string.format(L["PREP_CARD_MISSING"], missing)
                or #covered > 0 and #skipped == 0 and L["PREP_ALL_SET"] or L["PREP_CARD_NOTHING"]
            page.card.title:SetText(not editing and (#all > 0 and title or "")
                or string.format(L[Prepare:IsOwn(plan) and "PREP_CARD_LIST" or "PREP_CARD_SUGGESTED"], Prepare.PlaceName(plan)))
        end
        page.text:SetText(text or "")
        page.list:Show(rows, function(row, st) FillRow(row, st, editing) end)
    end,
})

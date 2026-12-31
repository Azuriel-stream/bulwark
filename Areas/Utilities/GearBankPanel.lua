local ADDON_NAME, NS = ...
local L, Kit, Bank, Prepare, Advice = NS.L, NS.Kit, NS.GearBank, NS.Prepare, NS.GearAdvice
local C = Kit.C

-- The panel beside the bank window: what the planned raid or dungeon still needs from the bank (Prepare.lua), then one
-- row per gear set that lives in the bank (GearBank.lua does the work), then better pieces for resistance sets (GearAdvice.lua).
-- Click the title to fold it; x hides it until the next visit (/bwk utilities bank brings it back).
local Panel = NS:RegisterModule("GearBankPanel", "utilities")

NS.DefaultCharConfig.gear.bankFolded = false

local WIDTH, HEADER_H, PAD = 360, 30, 10
local ASK_W = WIDTH - 2 * PAD - 16                      -- inside the question box: the set list and the buttons under it
local BTN_GAP, BTN_REST, BTN_CANCEL = 6, 114, 76        -- "Change and store" takes what's left, so both edges line up
local DOCK_X = 44           -- the bank's page tabs hang off its right edge [in-game, Courier]
local GAP = 8
local frame, rows = nil, {}
local planRows, adviceRows = {}, {}
local ADVICE_ROWS = 3                                   -- the best ones; the next follow once these are answered
Panel.rows, Panel.planRows, Panel.adviceRows = rows, planRows, adviceRows       -- for tests
local dismissed = false

local function cfg() return NS.char.gear end

local function TextHeight(fs)
    local h = fs:GetStringHeight()
    return type(h) == "number" and math.max(13, h) or 13
end

---------------------------------------------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------------------------------------------

-- "6 in the bank, 2 in your bags, 1 worn"
local function Places(s)
    local parts = {}
    local bags = #s.store
    local worn = #s.worn
    for _, p in ipairs(s.shared) do
        if p.where == "worn" then worn = worn + 1 else bags = bags + 1 end
    end
    if #s.bank > 0 then parts[#parts + 1] = string.format(L["BANK_IN_BANK"], #s.bank) end
    if bags > 0 then parts[#parts + 1] = string.format(L["BANK_IN_BAGS"], bags) end
    if worn > 0 then parts[#parts + 1] = string.format(L["BANK_WORN"], worn) end
    return table.concat(parts, ", ")
end

local WHERE = { bank = "BANK_TIP_BANK", bags = "BANK_TIP_BAGS", worn = "BANK_TIP_WORN", missing = "BANK_TIP_MISSING" }

local function ShowRowTooltip(row)
    local s = row.set
    if not s then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(s.name, 1, 1, 1)
    local shared = {}
    for _, p in ipairs(s.shared) do shared[p] = true end
    for _, p in ipairs(s.pieces) do
        local c = p.where == "missing" and C.warn or p.where == "bank" and C.goldText or C.text
        GameTooltip:AddDoubleLine(Bank.PieceName(p), shared[p] and L["BANK_TIP_SHARED"] or L[WHERE[p.where]],
            1, 1, 1, c[1], c[2], c[3])
    end
    if not s.kept then GameTooltip:AddLine(L["BANK_TIP_NOT_KEPT"], C.muted[1], C.muted[2], C.muted[3], true) end
    GameTooltip:Show()
end

local function BuildRow(i)
    local row = CreateFrame("Frame", nil, frame)
    row:EnableMouse(true)
    row:SetScript("OnEnter", ShowRowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.icon:SetPoint("TOPLEFT", 0, -1)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.store = Kit.Button(row, L["BANK_STORE"], 54, function() Bank:Store(row.set.key) end)
    row.swap = Kit.Button(row, L["BANK_SWAP"], 54, function() Bank:Swap(row.set.key, row.set.partner.key) end)
    row.take = Kit.Button(row, L["BANK_TAKE_OUT"], 72, function() Bank:TakeOut(row.set.key) end)
    for _, b in ipairs({ row.store, row.swap, row.take }) do b:SetHeight(22) end
    Kit.Tooltip(row.take, L["BANK_TAKE_OUT"], L["BANK_TAKE_OUT_DESC"])
    Kit.Tooltip(row.store, L["BANK_STORE"], L["BANK_STORE_DESC"])
    row.swap:HookScript("OnEnter", function(self)
        local s = row.set
        if not (s and s.partner) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["BANK_SWAP"], 1, 1, 1)
        GameTooltip:AddLine(string.format(L["BANK_SWAP_DESC"], s.name, s.partner.name), nil, nil, nil, true)
        GameTooltip:Show()
    end)
    row.swap:HookScript("OnLeave", function() GameTooltip:Hide() end)
    row.name = Kit.Text(row, 13)
    row.name:SetPoint("TOPLEFT", 28, -5)
    row.name:SetWordWrap(false)
    row.places = Kit.Paragraph(row, "", WIDTH - 2 * PAD - 28, 11, C.muted)
    row.places:SetPoint("TOPLEFT", 28, -26)
    row.warn = Kit.Paragraph(row, "", WIDTH - 2 * PAD - 28, 11, C.warn)
    row.line = Kit.HLine(row, 5)
    rows[i] = row
    return row
end

-- Fills a row, returns its height.
local function FillRow(row, s, idle)
    row.set = s
    row.icon:SetTexture(s.icon or 134400)
    row.name:SetText(s.name)
    local x = 0
    local function Place(b, shown)
        b:SetShown(shown)
        b:SetActive(idle)
        if not shown then return end
        b:ClearAllPoints()
        b:SetPoint("TOPRIGHT", x, 0)
        x = x - b:GetWidth() - 4
    end
    Place(row.store, s.kept and #s.store + #s.worn > 0)
    Place(row.swap, s.partner ~= nil)
    Place(row.take, #s.bank > 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", x - 4, 0)
    row.places:SetText(Places(s))
    local h = 26 + TextHeight(row.places)
    row.warn:SetShown(#s.missing > 0)
    if #s.missing > 0 then
        row.warn:SetText(string.format(L["BANK_NOT_FOUND"], Bank.PieceNames(s.missing)))
        row.warn:ClearAllPoints()
        row.warn:SetPoint("TOPLEFT", 28, -h - 2)
        h = h + 2 + TextHeight(row.warn)
    end
    row:SetHeight(h)
    row:Show()
    return h
end

---------------------------------------------------------------------------------------------------------------
-- The plan: "For Hyjal Summit" with Take all, a row per missing thing the bank has, and what it doesn't have
---------------------------------------------------------------------------------------------------------------

local PLAN_ROW_H = 42

local function BuildPlan()
    local plan = CreateFrame("Frame", nil, frame)
    plan.title = Kit.Text(plan, 12, C.goldText)
    plan.title:SetPoint("TOPLEFT", 0, -5)
    plan.all = Kit.Button(plan, L["PREP_TAKE_ALL"], 72, function() Prepare:TakeOut() end)
    plan.all:SetHeight(22)
    plan.all:SetPoint("TOPRIGHT")
    Kit.Tooltip(plan.all, L["PREP_TAKE_ALL"], L["PREP_TAKE_ALL_DESC"])
    plan.title:SetPoint("RIGHT", plan.all, "LEFT", -8, 0)
    plan.title:SetWordWrap(false)
    plan.rest = Kit.Paragraph(plan, "", WIDTH - 2 * PAD, 11, C.muted)
    plan.line = Kit.HLine(plan, 0)
    frame.plan = plan
end

local function BuildPlanRow(i)
    local row = CreateFrame("Frame", nil, frame.plan)
    row:SetHeight(PLAN_ROW_H)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self) if self.st then Prepare.ShowTooltip(self, self.st) end end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.icon:SetPoint("TOPLEFT", 0, -1)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.name = Kit.Text(row, 12)
    row.name:SetPoint("TOPLEFT", 28, -1)
    row.name:SetPoint("TOPRIGHT", 0, -1)          -- not RIGHT: that would pull the text to the middle of the row
    row.name:SetWordWrap(false)
    row.count = Kit.Text(row, 11, C.muted)
    row.count:SetPoint("TOPLEFT", 28, -21)
    row.take = Kit.Button(row, L["BANK_TAKE_OUT"], 72, function() Prepare:TakeOut(row.st.key) end)
    row.take:SetHeight(20)
    row.take:SetPoint("TOPRIGHT", 0, -17)
    row.skip = Kit.Button(row, L["PREP_SKIP"], 84, function() Prepare:SetSkipped(Prepare:Plan(), row.st.key, true) end)
    row.skip:SetHeight(20)
    row.skip:SetPoint("RIGHT", row.take, "LEFT", -4, 0)
    Kit.Tooltip(row.skip, L["PREP_SKIP"], L["PREP_SKIP_DESC"])
    planRows[i] = row
    return row
end

-- Fills the plan part, returns its height.
local function FillPlan(here, elsewhere, idle, more)
    local plan = frame.plan
    plan.title:SetText(string.format(L["PREP_FOR"], Prepare.PlaceName(Prepare:Plan())))
    plan.all:SetActive(idle)
    local y = -28
    for i = 1, math.max(#here, #planRows) do
        local st, row = here[i], planRows[i]
        if st then
            row = row or BuildPlanRow(i)
            row.st = st
            row.icon:SetTexture(st.icon or 134400)
            row.name:SetText(st.name)
            row.count:SetText(string.format(L["PREP_BANK_COUNT"], st.have, st.need, math.min(st.bank, st.short)))
            row.take:SetActive(idle)
            row.skip:SetActive(idle)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, y)
            row:SetPoint("RIGHT", plan, "RIGHT", 0, 0)
            row:Show()
            y = y - PLAN_ROW_H
        elseif row then
            row.st = nil
            row:Hide()
        end
    end
    plan.rest:SetShown(#elsewhere > 0)
    if #elsewhere > 0 then
        local names = {}
        for _, st in ipairs(elsewhere) do names[#names + 1] = st.name end
        plan.rest:SetText(string.format(L["PREP_NOT_HERE"], table.concat(names, ", ")))
        plan.rest:SetPoint("TOPLEFT", 0, y)
        y = y - TextHeight(plan.rest) - 4
    end
    plan.line:SetShown(more)
    plan.line:ClearAllPoints()
    plan.line:SetPoint("BOTTOMLEFT")
    plan.line:SetPoint("BOTTOMRIGHT")
    y = y - 4
    plan:SetHeight(-y)
    return -y
end

---------------------------------------------------------------------------------------------------------------
-- "You're wearing it": change into another set first?
---------------------------------------------------------------------------------------------------------------

local function ChoiceLabel(s, ask)
    if s.key == ask.pull then return string.format(L["BANK_CHOICE_TAKEN"], s.name) end
    if s.key == Bank:DefaultSet() then return string.format(L["BANK_CHOICE_DEFAULT"], s.name) end
    return s.name
end

local function BuildAsk()
    local ask = CreateFrame("Frame", nil, frame)
    Kit.Fill(ask, C.noticeBg)
    ask.text = Kit.Paragraph(ask, "", ASK_W, 12)
    ask.text:SetPoint("TOPLEFT", 8, -8)
    ask.drop = Kit.Dropdown(ask, ASK_W, function()
        local options = {}
        for _, s in ipairs(Bank:WearChoices()) do
            options[#options + 1] = { key = s.key, label = ChoiceLabel(s, Bank.ask), icon = s.icon }
        end
        return options
    end, function() return Bank.ask and Bank.ask.choice end, function(key)
        if Bank.ask then Bank.ask.choice = key end
        Panel:Refresh()
    end)
    ask.warn = Kit.Paragraph(ask, "", ASK_W, 11, C.warn)
    ask.change = Kit.Button(ask, L["BANK_BTN_CHANGE"], ASK_W - BTN_REST - BTN_CANCEL - 2 * BTN_GAP, function() Bank:Answer("change") end)
    ask.rest = Kit.Button(ask, L["BANK_BTN_REST"], BTN_REST, function() Bank:Answer("rest") end)
    ask.cancel = Kit.Button(ask, L["BTN_CANCEL"], BTN_CANCEL, function() Bank:Answer("cancel") end)
    Kit.Tooltip(ask.change, L["BANK_BTN_CHANGE"], L["BANK_BTN_CHANGE_DESC"])
    Kit.Tooltip(ask.rest, L["BANK_BTN_REST"], L["BANK_BTN_REST_DESC"])
    frame.ask = ask
end

-- Fills the question, returns its height.
local function FillAsk()
    local ask, q = frame.ask, Bank.ask
    local choices, choice = Bank:WearChoices(), nil
    for _, s in ipairs(choices) do if s.key == q.choice then choice = s end end
    ask.text:SetText(string.format(L[#choices > 0 and "BANK_ASK" or "BANK_ASK_NONE"], q.store))
    local y = -8 - TextHeight(ask.text) - 8
    ask.drop:SetShown(#choices > 0)
    if #choices > 0 then
        ask.drop:SetPoint("TOPLEFT", 8, y)
        ask.drop:Refresh()
        y = y - 24 - 6
    end
    local lost = choice and #choice.missing > 0
    ask.warn:SetShown(lost and true or false)
    if lost then
        ask.warn:SetText(string.format(L["BANK_ASK_MISSING"], choice.name, Bank.PieceNames(choice.missing)))
        ask.warn:SetPoint("TOPLEFT", 8, y)
        y = y - TextHeight(ask.warn) - 6
    end
    ask.change:SetPoint("TOPLEFT", 8, y)
    ask.change:SetActive(choice ~= nil)
    ask.rest:SetPoint("LEFT", ask.change, "RIGHT", BTN_GAP, 0)
    ask.cancel:SetPoint("LEFT", ask.rest, "RIGHT", BTN_GAP, 0)
    y = y - 24 - 8
    ask:SetHeight(-y)
    return -y
end

---------------------------------------------------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------------------------------------------------

local function Create()
    frame = CreateFrame("Frame", "BulwarkGearBank", UIParent)
    frame:SetSize(WIDTH, 100)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    Kit.Fill(frame, C.bg)
    Kit.Border(frame, C.goldDim)
    local header = CreateFrame("Button", nil, frame)
    header:SetHeight(HEADER_H)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT")
    header:SetScript("OnClick", function()
        cfg().bankFolded = not cfg().bankFolded
        Panel:Refresh()
    end)
    Kit.Tooltip(header, L["BANK_TITLE"], L["BANK_TITLE_DESC"])
    frame.header = header
    frame.chevron = Kit.Chevron(header, C.goldText)
    frame.chevron:SetPoint("LEFT", PAD + 2, 0)
    frame.title = Kit.Text(header, 13, C.goldText)
    frame.title:SetPoint("LEFT", PAD + 20, 0)
    frame.title:SetText(L["BANK_TITLE"])
    frame.close = Kit.Button(header, "x", 20, function()
        dismissed = true
        Panel:Refresh()
    end)
    frame.close:SetHeight(18)
    frame.close:SetPoint("RIGHT", -PAD, 0)          -- in line with the rows' buttons
    frame.adviceTitle = Kit.Text(frame, 12, C.goldText)
    frame.adviceLine = Kit.HLine(frame, 0)
    frame.status = Kit.Paragraph(frame, "", WIDTH - 2 * PAD, 11, C.text)
    BuildPlan()
    BuildAsk()
    frame:Hide()
end

-- Beside the bank. Courier's bank panel uses the same spot: go below it, or to its right when that doesn't fit.
local courierHooked = false
local Dock
function Dock()
    frame:ClearAllPoints()
    local courier = _G["CourierForeverBank"]
    if type(courier) == "table" and courier.HookScript and not courierHooked then
        courierHooked = true
        for _, script in ipairs({ "OnShow", "OnHide", "OnSizeChanged" }) do
            courier:HookScript(script, function() if frame:IsShown() then Dock() end end)
        end
    end
    if type(courier) == "table" and courier.IsShown and courier:IsShown() == true then
        local bottom = courier:GetBottom()
        if type(bottom) == "number" and bottom < frame:GetHeight() + GAP then
            frame:SetPoint("TOPLEFT", courier, "TOPRIGHT", GAP, 0)
        else
            frame:SetPoint("TOPLEFT", courier, "BOTTOMLEFT", 0, -GAP)
        end
    elseif type(BankFrame) == "table" and BankFrame.IsShown and BankFrame:IsShown() == true then
        frame:SetPoint("TOPLEFT", BankFrame, "TOPRIGHT", DOCK_X, 0)
    else
        frame:SetPoint("CENTER")
    end
end

function Panel:Refresh()
    if not frame then return end
    local here, elsewhere = Prepare:BankRows()
    local planned = {}
    for _, st in ipairs(here) do if st.row.set then planned[st.row.set] = true end end
    local list = {}
    for _, s in ipairs(Bank:Rows()) do          -- a set the plan lists already comes back here only for its Swap
        if not planned[s.key] or s.partner then list[#list + 1] = s end
    end
    if not Bank.open or dismissed or not self.enabled
        or (#list + #here + #Advice.list == 0 and not Bank.job and not Bank.hold and not Bank.result) then
        frame:Hide()
        return
    end
    local folded = cfg().bankFolded == true
    frame.chevron:SetFolded(folded)
    local y = -HEADER_H - 4
    local idle = Bank.job == nil and Bank.ask == nil and not Bank.hold
    local planShown = #here > 0 and not folded
    frame.plan:SetShown(planShown)
    if planShown then
        frame.plan:SetPoint("TOPLEFT", PAD, y)
        frame.plan:SetPoint("RIGHT", frame, "RIGHT", -PAD, 0)
        y = y - FillPlan(here, elsewhere, idle, #list > 0) - 10
    end
    for i = 1, math.max(#list, #rows) do
        local s = not folded and list[i] or nil
        local row = rows[i] or (s and BuildRow(i))
        if s then
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", PAD, y)
            row:SetPoint("RIGHT", frame, "RIGHT", -PAD, 0)
            row.line:SetShown(i > 1)
            y = y - FillRow(row, s, idle) - 12
        elseif row then
            row.set = nil
            row:Hide()
        end
    end
    local better = folded and 0 or #Advice.list
    frame.adviceTitle:SetShown(better > 0)
    frame.adviceLine:SetShown(better > 0 and #list > 0)
    if better > 0 then
        frame.adviceLine:ClearAllPoints()
        frame.adviceLine:SetPoint("TOPLEFT", PAD, y)
        frame.adviceLine:SetPoint("TOPRIGHT", -PAD, y)
        frame.adviceTitle:SetText(better > ADVICE_ROWS and string.format(L["ADVICE_TITLE_N"], ADVICE_ROWS, better) or L["ADVICE_TITLE"])
        frame.adviceTitle:SetPoint("TOPLEFT", PAD, y - 8)
        y = y - 28
    end
    for i = 1, ADVICE_ROWS do
        local x, row = better > 0 and Advice.list[i] or nil, adviceRows[i]
        if x then
            row = row or Advice.BuildRow(frame, WIDTH - 2 * PAD)
            adviceRows[i] = row
            row:SetPoint("TOPLEFT", PAD, y)
            y = y - Advice.FillRow(row, x) - 10
        elseif row then
            row.x = nil
            row:Hide()
        end
    end
    local asking = Bank.ask ~= nil and not folded
    frame.ask:SetShown(asking)
    if asking then
        frame.ask:SetPoint("TOPLEFT", PAD, y)
        frame.ask:SetPoint("RIGHT", frame, "RIGHT", -PAD, 0)
        y = y - FillAsk() - 8
    end
    local status = not folded and (Bank.job and Bank.job.status or Advice.job and Advice.job.status or Bank.result) or nil
    frame.status:SetShown(status ~= nil)
    if status then
        frame.status:SetText(status)
        frame.status:SetPoint("TOPLEFT", PAD, y)
        y = y - TextHeight(frame.status) - 8
    end
    frame:SetHeight(folded and HEADER_H or -y)
    Dock()
    frame:Show()
end

-- /bwk utilities bank
function Panel:Reopen()
    if not Bank.open then NS:Print(L["BANK_NOT_OPEN"]) return end
    dismissed, cfg().bankFolded = false, false
    self:Refresh()
    if not frame:IsShown() then NS:Print(L["BANK_NO_SETS"]) end
end

function Panel:OnEnable()
    self.enabled = true
    if not frame then Create() end
    self:Refresh()
end

function Panel:OnDisable()
    self.enabled = false
    if frame then frame:Hide() end
end

NS:On("GEAR_BANK_OPENED", function()
    dismissed = false
    -- Courier's panel opens in the same moment and may come after this one: dock again once it's there.
    C_Timer.After(0.1, function() Panel:Refresh() end)
end)
NS:On("GEAR_BANK_CHANGED", function() Panel:Refresh() end)
NS:On("GEAR_ADVICE_CHANGED", function() Panel:Refresh() end)
NS:On("PREPARE_CHANGED", function() Panel:Refresh() end)

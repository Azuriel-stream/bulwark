local ADDON_NAME, NS = ...
local MK = NS.Marking

-- Pack list (experimental, off by default: Options page): the mobs of the planned pack under the HUD, each with its
-- mark. Click two rows to swap their marks, right-click a row to pick one. It only changes the plan, for these mobs,
-- until their nameplates go; the pack key still puts the marks on and nothing is saved.
-- Names: a dungeon mob's name is secret, but a FontString may show it (kb/restrictions.md §1), so every row has the
-- real name while the plan only knows what Bulwark worked out (the text on the right). Never read a row's name back.
-- Plain frames, hidden in combat.
local PackList = MK:RegisterModule("PackList")
local L, Utils, Rules, Kit = MK.L, MK.Utils, MK.Rules, NS.Kit

local WIDTH, TITLE_H, ROW_H, MAX_ROWS = 260, 20, 18, 12
local choices = {}     -- [plate record] = icon, or false for "no mark"
local rowMob = {}      -- [row frame] = mob of plan.pack (plain table: unset frame fields aren't nil in wowsim)
local picked           -- plate record of the first row clicked, waiting for the second
local list, glow, glowToken

-- =========================================================================
-- Choices
-- =========================================================================

-- The CC slot of an icon, or nil.
local function SlotOf(icon)
    for _, s in ipairs(MK.Team:GetCCSlots()) do
        if s.mark == icon then return s end
    end
end

-- A mark you can give out now: a Tank mark that's on, or a CC mark that's on with its player alive in the group.
local function Usable(icon)
    if (MK.Planner.plan.reserved or {})[icon] then return false end
    for _, row in ipairs(MK.Team:Rows()) do
        if row.icon == icon and not row.off then
            local slot = row.role == "CC" and SlotOf(icon)
            return row.role == "TANK" or (slot and slot.alive) or false
        end
    end
    return false
end

-- Why this mark can't go on this mob, as text, or nil when it can.
local function Refusal(mob, icon)
    if not Usable(icon) then return string.format(L["PL_NOT_USABLE"], Utils.IconName(icon)) end
    local slot = SlotOf(icon)
    if not slot then return nil end
    local spell = L[MK.Team.CC_SPELL[slot.class]]
    if not Rules.CCTierEligible(mob.rec.tier) then return string.format(L["PL_CC_TIER"], spell) end
    -- An unknown type, or one the rules say nothing about: you see the mob, so you decide.
    if Rules.CCMap[mob.ctype] and not Rules.IsLegalCC(slot.class, mob.ctype) then
        return string.format(L["PL_CC_TYPE"], spell, mob.ctype)
    end
    if Rules.CCImmune(slot.class, mob.ctype, mob.immune) then return string.format(L["PL_CC_IMMUNE"], spell) end
    return nil
end

local function MobOf(rec)
    for _, mob in ipairs(MK.Planner.plan.pack or {}) do
        if mob.rec == rec then return mob end
    end
end

-- One mark, one mob: the newest choice wins (the other mob may be out of the plan right now, so no row shows it).
local function Set(rec, choice)
    if choice then
        for other, icon in pairs(choices) do
            if icon == choice then choices[other] = nil end
        end
    end
    choices[rec] = choice
end

local function Refused(why)
    MK:Print(why)
    return false
end

function PackList:Swap(recA, recB)
    local a, b = MobOf(recA), MobOf(recB)
    if not a or not b or a == b or InCombatLockdown() then return false end
    local iconA, iconB = a.icon, b.icon
    if not iconA and not iconB then return Refused(L["PL_NO_MARKS"]) end
    local why = (iconB and Refusal(a, iconB)) or (iconA and Refusal(b, iconA))
    if why then return Refused(why) end
    Set(recA, iconB or false)
    Set(recB, iconA or false)
    MK.Plates.Changed()
    return true
end

-- choice: an icon, "none" or "auto". An icon another mob of the pack has: the two swap.
function PackList:Choose(rec, choice)
    local mob = MobOf(rec)
    if not mob or InCombatLockdown() then return false end
    if choice == "auto" then
        choices[rec] = nil
    elseif choice == "none" then
        Set(rec, false)
    elseif choice ~= mob.icon then
        for _, other in ipairs(MK.Planner.plan.pack) do
            if other.icon == choice then return PackList:Swap(rec, other.rec) end
        end
        local why = Refusal(mob, choice)
        if why then return Refused(why) end
        Set(rec, choice)
    else
        Set(rec, choice)     -- the mark it has: keep it there
    end
    MK.Plates.Changed()
    return true
end

function PackList:Reset()
    wipe(choices)
    picked = nil
    MK.Plates.Changed()
end

function PackList.IsOn()
    return MK.isEnabled and MK:Get("packList") and true or false
end

-- For Planner.Build: { [record] = icon or false }. Choices of mobs whose plate is gone are forgotten; one whose mark was
-- switched off since (HUD), or lost its player, waits.
function PackList.Choices()
    local valid = {}
    if not PackList.IsOn() then return valid end
    for rec, choice in pairs(choices) do
        if MK.Plates.records[rec.token] ~= rec then
            choices[rec] = nil
        elseif not choice or Usable(choice) then
            valid[rec] = choice
        end
    end
    return valid
end

-- =========================================================================
-- Frame
-- =========================================================================

local function HideGlow()
    glowToken = nil
    if glow then glow:Hide() end
end

-- Lights up the mob's nameplate while its row is hovered (which of the two Medics is it?).
local function ShowGlow(token)
    HideGlow()
    local plate = C_NamePlate.GetNamePlateForUnit(token)
    if not plate then return end
    if not glow then
        glow = CreateFrame("Frame", "Bulwark_PackListGlow", UIParent)
        glow:SetFrameStrata("LOW")
        Kit.Fill(glow, Kit.C.tabActive)
        Kit.Border(glow, Kit.C.goldText)
    end
    glow:ClearAllPoints()
    if pcall(function()
        glow:SetPoint("TOPLEFT", plate, "TOPLEFT", -3, 3)
        glow:SetPoint("BOTTOMRIGHT", plate, "BOTTOMRIGHT", 3, -3)
    end) then
        glowToken = token
        glow:Show()
    end
end

local function MenuOptions()
    local options = { { key = "header", label = L["PL_MENU"], header = true } }
    for _, row in ipairs(MK.Team:Rows()) do
        if row.role ~= "FOLLOW" and Usable(row.icon) then
            local slot = SlotOf(row.icon)
            local label = Utils.IconName(row.icon)
            if slot then label = string.format(L["PL_MENU_CC"], label, L[MK.Team.CC_SPELL[slot.class]]) end
            table.insert(options, { key = row.icon, label = label, icon = Utils.ICON_TEXTURE,
                                    iconCoords = { Utils.IconTexCoord(row.icon) } })
        end
    end
    table.insert(options, { key = "none", label = L["PL_MENU_NONE"] })
    table.insert(options, { key = "auto", label = L["PL_MENU_AUTO"] })
    return options
end

local function OnRowClick(row, button)
    local mob = rowMob[row]
    if not mob then return end
    if button == "RightButton" then
        picked = nil
        PackList:Refresh()
        Kit.OpenList(row, MenuOptions(), mob.icon or "none", function(key) PackList:Choose(mob.rec, key) end, 180)
    elseif not picked then
        picked = mob.rec
        PackList:Refresh()
    else
        local first = picked
        picked = nil
        if first ~= mob.rec then PackList:Swap(first, mob.rec) end
        PackList:Refresh()
    end
end

local function CreateRow(i)
    local row = CreateFrame("Button", nil, list)
    row:SetSize(WIDTH - 8, ROW_H)
    row:SetPoint("TOPLEFT", 4, -TITLE_H - 2 - (i - 1) * ROW_H)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    Kit.Fill(row, Kit.C.tabHover, "HIGHLIGHT")
    row.picked = Kit.Fill(row, Kit.C.goldDim)

    row.order = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    row.order:SetPoint("LEFT", 2, 0)
    row.order:SetWidth(14)
    row.order:SetJustifyH("RIGHT")

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 20, 0)
    row.icon:SetTexture(Utils.ICON_TEXTURE)

    row.info = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.info:SetPoint("RIGHT", -10, 0)
    row.info:SetWidth(84)
    row.info:SetJustifyH("RIGHT")
    row.info:SetWordWrap(false)

    row.star = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")   -- its own spot: never cut off with a long name
    row.star:SetPoint("RIGHT", 0, 0)
    row.star:SetText("*")

    -- Fixed left and right edges: a secret text's width is secret too.
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", 41, 0)
    row.name:SetPoint("RIGHT", -98, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row:SetScript("OnClick", OnRowClick)
    row:SetScript("OnEnter", function(self)
        local mob = rowMob[self]
        if not mob then return end
        ShowGlow(mob.rec.token)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L["PL_TITLE"], 1, 1, 1)
        GameTooltip:AddLine(L["PL_ROW_DESC"], nil, nil, nil, true)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        HideGlow()
        GameTooltip:Hide()
    end)
    return row
end

local function CreateList()
    list = CreateFrame("Frame", "Bulwark_PackList", UIParent)
    list:SetSize(WIDTH, TITLE_H)
    list:SetFrameStrata("MEDIUM")
    list:SetClampedToScreen(true)
    list:SetPoint("TOPLEFT", MK.HUD:GetFrame(), "BOTTOMLEFT", 0, -4)
    list.bg = list:CreateTexture(nil, "BACKGROUND")
    list.bg:SetAllPoints()
    list.bg:SetColorTexture(0, 0, 0, 0.35)
    list.title = list:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    list.title:SetPoint("TOPLEFT", 6, -4)
    list.reset = CreateFrame("Button", "Bulwark_PackListReset", list, "UIPanelButtonTemplate")
    list.reset:SetSize(56, 18)
    list.reset:SetPoint("TOPRIGHT", -3, -1)
    list.reset:SetText(L["PL_RESET"])
    list.reset:SetScript("OnClick", function() PackList:Reset() end)
    list.rows = {}
    for i = 1, MAX_ROWS do list.rows[i] = CreateRow(i) end
    list:SetScript("OnHide", function()
        HideGlow()
        for _, row in ipairs(list.rows) do
            if Kit.IsListOpen(row) then Kit.CloseList() end
        end
    end)
    list:Hide()
end

-- What Bulwark takes the mob for ("healer"), or who controls it.
local function InfoText(mob)
    local text
    local slot = mob.icon and SlotOf(mob.icon)
    if slot then
        local short = slot.mark
        for _, row in ipairs(MK.Team:Rows()) do
            local m = row.icon == slot.mark and MK.Team:FindMember(row.player)
            if m then short = Utils.ClassColored(m.short, m.class) end
        end
        text = string.format(L["PL_CC"], short)
    elseif mob.rec.tier == "boss" or mob.rec.tier == "worldboss" then
        text = L["PL_BOSS"]
    else
        text = L["ROLE_" .. mob.role]
    end
    return text
end

-- Rows: tank marks in kill order, then the other marks, then the mobs without one.
local function Sorted(plan)
    local ladder, out = {}, {}
    for i, icon in ipairs(MK.Team:GetLadder()) do ladder[icon] = i end
    for i, mob in ipairs(plan.pack or {}) do
        table.insert(out, { mob = mob, kill = mob.icon and ladder[mob.icon],
                            key = (mob.icon and (ladder[mob.icon] or 20 - mob.icon) or 100) * 100 + i })
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end

local function AnyChoice(plan)
    for _, mob in ipairs(plan.pack or {}) do
        if choices[mob.rec] ~= nil then return true end
    end
    return false
end

-- Worth showing: a pack (two or more) with a mark to give out, or something you changed while no mark is on yet (every
-- mob set to "no mark" must stay reachable, but once the pack key marked the others the list has done its job). In the open world only for a
-- pack you selected with Shift-hover: there it would come and go with every mob you pass.
local function Worth(plan)
    if InCombatLockdown() or #(plan.pack or {}) == 0 then return false end
    if not MK.Plates.inInstance and MK.Plates:CountSelected() == 0 then return false end
    if #plan.entries > 0 and #plan.pack >= 2 then return true end
    for _, s in ipairs(plan.skipped or {}) do
        if s.reason == "SKIP_MARKED" then return false end
    end
    return AnyChoice(plan)
end

function PackList:Refresh()
    local plan = MK.Planner.plan
    if not PackList.IsOn() or not Worth(plan) then
        picked = nil
        if list then list:Hide() end
        return
    end
    if not list then
        if not MK.HUD:GetFrame() then return end
        CreateList()
    end
    if picked and not MobOf(picked) then picked = nil end

    local mobs, killN = Sorted(plan), 0
    for i, row in ipairs(list.rows) do
        local e = mobs[i]
        rowMob[row] = e and e.mob or nil
        row:SetShown(e ~= nil)
        if e then
            local mob = e.mob
            if e.kill then killN = killN + 1 end
            row.order:SetText(e.kill and tostring(killN) or "")
            row.icon:SetShown(mob.icon ~= nil)
            if mob.icon then row.icon:SetTexCoord(Utils.IconTexCoord(mob.icon)) end
            local name = UnitName(mob.rec.token)     -- first return only; may be secret: shown, never compared
            if not Utils.IsSecret(name) then name = name or MK.MobDB:Label(mob.rec) end
            row.name:SetText(name)
            row.info:SetText(InfoText(mob))
            row.star:SetShown(mob.chosen == true)
            row.picked:SetShown(picked == mob.rec)
        end
    end
    local shown = math.min(#mobs, MAX_ROWS)
    list.title:SetText(string.format(#mobs > MAX_ROWS and L["PL_TITLE_MORE"] or L["PL_TITLE_N"], #mobs, MAX_ROWS))
    list.reset:SetShown(AnyChoice(plan))
    list:SetHeight(TITLE_H + 4 + shown * ROW_H)
    if glowToken and not MK.Plates.records[glowToken] then HideGlow() end
    list:Show()
end

-- The option was switched: off forgets every choice, so the plan is Bulwark's own again.
function PackList:OnOption()
    if not PackList.IsOn() then wipe(choices) end
    MK.Plates.Changed()
    PackList:Refresh()
end

local frame = CreateFrame("Frame", "BWK_PackListFrame")
frame:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_REGEN_DISABLED" then
        picked = nil
        if list then list:Hide() end
    elseif unit == glowToken then
        HideGlow()     -- plate frames are recycled for other mobs
    end
end)

function PackList:OnInitialize()
    MK:On("PLAN_CHANGED", function() PackList:Refresh() end)
end

function PackList:OnEnable()
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
end

function PackList:OnDisable()
    frame:UnregisterAllEvents()
    wipe(choices)
    if list then list:Hide() end
end

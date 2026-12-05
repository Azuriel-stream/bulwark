local ADDON_NAME, NS = ...
local Utils, L = NS.Utils, NS.L

-- Carrot on a Stick (user 2026-11-28; kb/addons/Bulwark.md "Audit: Carrot on a Stick"). Item 11122, trinket, +3 %
-- mount speed (spell 13587) [data: Forever Item + ItemXItemEffect]. Your own gear and bags are plain to addons, and
-- C_Item.EquipItemByName has no restriction annotation [docs]; the game refuses trinket swaps in combat, so the tile
-- only shows out of combat (and not dead, not on a flight path):
--  * mounted, the Carrot in your bags: a green tile; click = put it into the chosen trinket slot (audit.carrotSlot).
--    The trinket it replaces is remembered per character (BulwarkCharDB.carrotPrev).
--  * on foot for DELAY s with the Carrot on: an orange tile; click = a list of the trinkets in your bags (the
--    remembered one first); a pick goes into the Carrot's slot.
-- Every equip is checked CHECK_AFTER s later; a miss prints a line.
--
-- Automatic (audit.carrotAuto, user 2026-12-05; Bulwark.md "Carrot: automatic"): the same two moves without a click.
--  * mounting (never possible in combat): the Carrot goes on at once. Taking it off by hand while mounted (or
--    /bwk carrot off) leaves it off for the rest of that ride.
--  * on foot for audit.carrotWait s (a cast or channel in progress and an open loot window are waited out): the
--    remembered trinket goes back, only if Bulwark put the Carrot on and it's still in that slot. A swap the game
--    refuses is tried again RETRY_AFTER s later, BACK_TRIES times in all, then printed with the game's reason.
--  * in combat the game refuses the swap, so it waits: combat ends on foot -> swap back (the wait has long passed);
--    still mounted -> keep it. Dead / flight path: after.
--  * anything it can't do (old trinket not in the bags, an equip that didn't happen) falls back to the tiles.
-- /bwk carrot off (for pull macros, before /cast Charge): the remembered trinket goes back now, out of combat.
local CR = NS:RegisterModule("AuditCarrot", "audit")
NS.AuditCarrot = CR

local CARROT = 11122
CR.ITEM = CARROT
local SIZE = 32
local DELAY = 4                 -- seconds on foot before the swap tile shows (dismounting to loot or talk)
local CHECK_AFTER = 1.5
local SLOTS = { 13, 14 }
local FALLBACK_ICON = 134010    -- the Carrot's icon [data: Item.csv]
local COLOR_ON = { 0.25, 1, 0.35 }
local COLOR_SWAP = { 1, 0.6, 0.15 }

local frame, tile
local preview = false           -- Edit Mode
local windowPreview = false     -- the Bulwark window shows the Audit tab
local WAIT_DEFAULT = 3          -- audit.carrotWait: seconds on foot before the automatic swap back
local WAIT_MAX = 10

local onFootSince = nil         -- GetTime() of the last dismount (nil while mounted or on a flight path)
local queued = false
local pending = nil             -- the last equip, checked CHECK_AFTER s later
local rideSkip = false          -- automatic: no put-on for the rest of this ride (you took it off, or it failed)
local backFailed = false        -- automatic: the swap back failed BACK_TRIES times; the tile takes over until the next ride
local backTries = 0             -- automatic: refused swaps back this time on foot
local retryAt = 0               -- automatic: GetTime() before which no new try (after a refused one)
local looting = false           -- the loot window is open (after mining, skinning, a chest...)
local BACK_TRIES = 3
local RETRY_AFTER = 2
local wasWearing = false        -- the Carrot was in a trinket slot at the last refresh
local castEndedAt = nil         -- GetTime() of your last cast/channel end
local CAST_GRACE = 0.5          -- after a cast ends, before the swap back: a mount cast's mount shows up a moment later

local function cfg() return NS.db.audit end

-- =========================================================================
-- Pure part
-- =========================================================================

local function Equipped(slot)
    local ok, id = pcall(GetInventoryItemID, "player", slot)
    if not ok or Utils.IsSecret(id) then return nil end
    return id
end

function CR.CarrotSlot()
    for _, s in ipairs(SLOTS) do
        if Equipped(s) == CARROT then return s end
    end
    return nil
end

function CR.ChosenSlot() return cfg().carrotSlot == 13 and 13 or 14 end

-- Trinkets in your bags: { itemID, link, name, icon, quality }.
function CR.BagTrinkets()
    local list = {}
    for bag = 0, tonumber(NUM_BAG_SLOTS) or 4 do   -- backpack + 4 bags (Blizzard_FrameXMLBase/Constants.lua)
        local okN, n = pcall(C_Container.GetContainerNumSlots, bag)
        if okN and type(n) == "number" then
            for slot = 1, n do
                local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                local id = okI and type(info) == "table" and info.itemID
                if type(id) == "number" then
                    local okE, _, _, _, equipLoc = pcall(C_Item.GetItemInfoInstant, id)
                    if okE and equipLoc == "INVTYPE_TRINKET" then
                        list[#list + 1] = { itemID = id, link = info.hyperlink, name = info.itemName,
                                            icon = info.iconFileID, quality = info.quality }
                    end
                end
            end
        end
    end
    return list
end

function CR.CarrotInBags()
    for _, t in ipairs(CR.BagTrinkets()) do
        if t.itemID == CARROT then return true end
    end
    return false
end

local function Mounted()
    local ok, m = pcall(IsMounted)
    return ok and m == true
end

local function OnTaxi()
    local ok, t = pcall(UnitOnTaxi, "player")
    return ok and t == true
end

local function Dead()
    local ok, d = pcall(UnitIsDeadOrGhost, "player")
    return ok and d == true
end

-- A cast or channel in progress (gathering, opening, eating, summoning your mount again: a 3 s cast, so a remount
-- started within the wait never swaps): the swap back waits for it, and CAST_GRACE s after. Your own cast is plain
-- out of combat; a secret still counts as a cast.
local function Casting()
    if castEndedAt and GetTime() - castEndedAt < CAST_GRACE then return true end
    local okC, cast = pcall(UnitCastingInfo, "player")
    if okC and (Utils.IsSecret(cast) or cast ~= nil) then return true end
    local okH, chan = pcall(UnitChannelInfo, "player")
    return (okH and (Utils.IsSecret(chan) or chan ~= nil)) or false
end

local function Auto() return cfg().carrotAuto == true end

function CR.Wait()
    local w = tonumber(cfg().carrotWait) or WAIT_DEFAULT
    return math.max(0, math.min(WAIT_MAX, w))
end

-- Bulwark put the Carrot into this slot while automatic was on.
local function Owned(slot)
    local p = NS.char.carrotPrev
    return slot ~= nil and p ~= nil and p.auto == true and p.slot == slot
end

-- The remembered trinket's bag entry, if it's in your bags.
local function PrevInBags()
    local id = NS.char.carrotPrev and NS.char.carrotPrev.itemID
    if not id then return nil end
    for _, t in ipairs(CR.BagTrinkets()) do
        if t.itemID == id then return t end
    end
    return nil
end

-- What to do now: "puton" / "swap" (tiles), "autoon" / "autoback" (automatic), or nil plus why not (status, tests).
function CR.State()
    if not NS:IsAreaRunning("audit") then return nil, "off" end
    if not cfg().carrot then return nil, "option" end
    if InCombatLockdown() then return nil, "combat" end
    if Dead() then return nil, "dead" end
    if OnTaxi() then return nil, "taxi" end
    if pending then return nil, "equipping" end
    local slot = CR.CarrotSlot()
    if Mounted() then
        if slot then return nil, "wearing" end
        if not CR.CarrotInBags() then return nil, "none" end
        return (Auto() and not rideSkip) and "autoon" or "puton"
    end
    if not slot then return nil, "none" end
    local since = onFootSince and GetTime() - onFootSince
    if Auto() and not backFailed and Owned(slot) and PrevInBags() then
        if not since or since < CR.Wait() or GetTime() < retryAt then return nil, "waiting" end
        if Casting() then return nil, "casting" end
        if looting then return nil, "looting" end
        return "autoback"
    end
    if not since or since < DELAY then return nil, "waiting" end
    return "swap"
end

-- =========================================================================
-- Equipping
-- =========================================================================

local function Name(itemID, fallback)
    local ok, name = pcall(C_Item.GetItemNameByID, itemID)
    return (ok and type(name) == "string" and name) or fallback or ("item " .. tostring(itemID))
end


-- p = the swap to check. A newer swap may have replaced it (Busy only allows that once p showed up in its slot):
-- then p landed, and the slot now belongs to the newer one's check.
local function Verify(p)
    if not p then return end
    local superseded = pending ~= p
    if not superseded then pending = nil end
    local now = Equipped(p.slot)
    local good = superseded or now == p.itemID
    if good then
        -- The old trinket is back: nothing left for the automatic swap to undo.
        if p.itemID ~= CARROT and NS.char.carrotPrev then NS.char.carrotPrev.auto = nil end
    else
        -- The game says why in red (UI_ERROR_MESSAGE, kept in p.gameError): printed with the final failure.
        local retry = p.kind == "autoback" and backTries + 1 < BACK_TRIES
        if p.kind == "autoback" then backTries = backTries + 1 end
        if retry then
            -- A refusal is often a moment (a cast just starting, looting): try again shortly, quietly.
            retryAt = GetTime() + RETRY_AFTER
            C_Timer.After(RETRY_AFTER + 0.1, function() CR.Queue() end)
        else
            if p.gameError then
                NS:Print(L["CARROT_FAILED_WHY"], Name(p.itemID, p.name), p.slot, p.gameError)
            else
                NS:Print(L["CARROT_FAILED"], Name(p.itemID, p.name), p.slot)
            end
            if p.kind == "autoon" then rideSkip = true
            elseif p.kind == "autoback" then backFailed = true end
        end
    end
    CR.Queue()
end

-- One swap at a time. While a swap is on its way the client still shows the old layout, and a second request would
-- move whatever sits in that bag slot by then: the Carrot again (spamming a pull macro, [in-game 2026-12-05]).
-- Blizzard's EquipmentManager skips locked slots the same way [docs: EquipmentManager.lua].
local function Busy(slot)
    if pending and Equipped(pending.slot) ~= pending.itemID then return true end   -- not shown in its slot yet
    local ok, locked = pcall(IsInventoryItemLocked, slot)
    return ok and locked == true
end

-- item = item ID or link; itemID = what the slot should hold afterwards. kind: "tile" / "pick" (clicks: say why
-- not in combat), "autoon" / "autoback" / "macro" (quiet in combat).
local function Equip(item, itemID, slot, name, kind)
    if InCombatLockdown() then
        if kind == "tile" or kind == "pick" then NS:Print(L["CARROT_COMBAT"]) end
        return
    end
    if Busy(slot) then return end
    -- Set before the call: the equipment events may arrive before it returns.
    local p = { slot = slot, itemID = itemID, name = name, kind = kind }
    pending = p
    pcall(C_Item.EquipItemByName, item, slot)
    C_Timer.After(CHECK_AFTER, function() Verify(p) end)
end

-- kind: "tile" (the green tile) or "autoon".
function CR.PutOn(kind)
    kind = kind or "tile"
    local slot = CR.ChosenSlot()
    if Busy(slot) and not InCombatLockdown() then return end   -- (in combat Equip says why)
    local prev = Equipped(slot)
    if prev ~= CARROT then
        -- auto = the swap back is Bulwark's job (automatic on). An empty slot leaves nothing to put back.
        NS.char.carrotPrev = { itemID = prev, slot = slot, auto = Auto() or nil }
    end
    Equip(CARROT, CARROT, slot, nil, kind)
end

-- The remembered trinket back into the Carrot's slot. kind: "autoback" or "macro". false = nothing to put back.
local function PutBack(kind)
    local slot = CR.CarrotSlot()
    local prev = slot and PrevInBags()
    if not prev then return false end
    Equip(prev.link or prev.itemID, prev.itemID, slot, prev.name, kind)
    return true
end

-- /bwk carrot off, for pull macros (before /cast Charge): macro lines run in order, so the swap is asked for before
-- the pull puts you in combat. Quiet when there's nothing to do (it runs on every pull).
function CR.TakeOff()
    if not CR.CarrotSlot() or InCombatLockdown() then return end
    if Mounted() then rideSkip = true end   -- automatic: don't put it straight back on while you stay mounted
    if not PutBack("macro") then NS:Print(L["CARROT_NO_PREV"]) end
end

-- The swap list: the remembered trinket first, then the rest by name; one row per item.
function CR.SwapOptions()
    local prev = NS.char.carrotPrev and NS.char.carrotPrev.itemID
    local items, seen = {}, {}
    for _, t in ipairs(CR.BagTrinkets()) do
        if t.itemID ~= CARROT and not seen[t.itemID] then
            seen[t.itemID] = true
            items[#items + 1] = t
        end
    end
    table.sort(items, function(a, b)
        if (a.itemID == prev) ~= (b.itemID == prev) then return a.itemID == prev end
        return (a.name or "") < (b.name or "")
    end)
    local options = { { header = true, label = L["CARROT_LIST_HEADER"] } }
    for _, t in ipairs(items) do
        local name = t.name or Name(t.itemID)
        local color
        if t.quality then
            local ok, r, g, b = pcall(C_Item.GetItemQualityColor, t.quality)
            if ok and type(r) == "number" then color = { r, g, b, 1 } end
        end
        options[#options + 1] = {
            key = t.itemID, link = t.link, name = name, icon = t.icon, color = color,
            label = t.itemID == prev and string.format(L["CARROT_WAS_HERE"], name) or name,
        }
    end
    if #items == 0 then options[#options + 1] = { header = true, label = L["CARROT_NO_TRINKETS"] } end
    return options
end

function CR.OpenSwap(owner)
    local slot = CR.CarrotSlot()
    if not slot then return end
    NS.Kit.OpenList(owner, CR.SwapOptions(), nil, function(itemID, o)
        Equip(o.link or itemID, itemID, slot, o.name, "pick")
    end, 240)
end

-- =========================================================================
-- Frame
-- =========================================================================

local function RestorePosition()
    local p = cfg().carrotPoint
    frame:ClearAllPoints()
    if p and tonumber(p.x) and tonumber(p.y) then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p.x, p.y)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", -SIZE / 2, -195)
    end
end

local function ReadPosition()
    local left, top = frame:GetLeft(), frame:GetTop()
    if type(left) ~= "number" or type(top) ~= "number" then return end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    return { x = left, y = top }
end

local function Tooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(Name(CARROT, L["CARROT_TITLE"]), 1, 1, 1)
    if preview or windowPreview then
        GameTooltip:AddLine(L["CARROT_PREVIEW"], 1, 0.82, 0, true)
    elseif self.state == "swap" then
        GameTooltip:AddLine(L["CARROT_SWAP"], 1, 0.82, 0, true)
    else
        GameTooltip:AddLine(string.format(L["CARROT_PUT_ON"], CR.ChosenSlot()), 1, 0.82, 0, true)
    end
    GameTooltip:Show()
end

local function Create()
    frame = CreateFrame("Frame", "Bulwark_Carrot", UIParent)
    frame:SetSize(SIZE, SIZE)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    if frame.SetDontSavePosition then frame:SetDontSavePosition(true) end
    frame:Hide()

    local b = CreateFrame("Button", "Bulwark_CarrotTile", frame)
    b:SetAllPoints()
    b:RegisterForClicks("LeftButtonUp")
    pcall(b.SetPassThroughButtons, b, "RightButton")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    local okI, icon = pcall(C_Item.GetItemIconByID, CARROT)
    b.icon:SetTexture((okI and icon) or FALLBACK_ICON)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b.border = b:CreateTexture(nil, "OVERLAY")
    b.border:SetPoint("TOPLEFT", -6, 6)
    b.border:SetPoint("BOTTOMRIGHT", 6, -6)
    b.border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    b.border:SetBlendMode("ADD")
    b:SetScript("OnEnter", Tooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self)
        GameTooltip:Hide()
        if preview or windowPreview then return end
        if self.state == "puton" then CR.PutOn("tile")
        elseif self.state == "swap" then CR.OpenSwap(self) end
    end)
    tile = b
    RestorePosition()
end

local function Show(state)
    tile.state = state
    local c = state == "swap" and COLOR_SWAP or COLOR_ON
    tile.border:SetVertexColor(c[1], c[2], c[3])
    frame:Show()
end

local function Hide()
    if frame then frame:Hide() end
    if tile and NS.Kit.IsListOpen(tile) then NS.Kit.CloseList() end
end

-- Mounted (or flying a taxi) clears the timer; the first moment on foot starts it (and a new ride's flags).
local function TrackMount()
    if Mounted() or OnTaxi() then
        onFootSince = nil
        backFailed, backTries, retryAt = false, 0, 0
    elseif not onFootSince then
        onFootSince = GetTime()
        rideSkip = false
        C_Timer.After(DELAY + 0.1, function() CR.Queue() end)
        if Auto() then C_Timer.After(CR.Wait() + 0.1, function() CR.Queue() end) end
    end
end

-- The Carrot left its slot without Bulwark doing it: you took it off. Automatic leaves it off for this ride and
-- forgets the swap back (the slot is yours now).
local function TrackWearing()
    local wearing = CR.CarrotSlot() ~= nil
    if wasWearing and not wearing and not pending then
        if Mounted() then rideSkip = true end
        if NS.char.carrotPrev then NS.char.carrotPrev.auto = nil end
    end
    wasWearing = wearing
end

function CR:Refresh()
    if not frame then return end
    frame:SetScale(cfg().scale or 1)
    TrackMount()
    TrackWearing()
    local state = CR.State()
    if state == "autoon" then
        CR.PutOn("autoon")
        state = nil
    elseif state == "autoback" then
        PutBack("autoback")
        state = nil
    end
    if preview or windowPreview then
        Show("puton")
    elseif state then
        Show(state)
    else
        Hide()
    end
end

function CR.Queue()
    if queued then return end
    queued = true
    C_Timer.After(0.2, function()
        queued = false
        CR:Refresh()
    end)
end

-- /bwk audit carrot
function CR.Status()
    local state, why = CR.State()
    if state then
        NS:Print(L["CARROT_STATUS_" .. state], CR.CarrotSlot() or CR.ChosenSlot())
    else
        NS:Print(L["CARROT_STATUS_HIDDEN"], L["CARROT_BLOCK_" .. (why or "none")])
    end
    if cfg().carrot and Auto() then NS:Print(L["CARROT_STATUS_AUTO"], CR.Wait()) end
end

-- /bwk carrot [off]  (also /bwk audit carrot [off])
function CR.Command(args)
    if (args or ""):lower():match("^%s*off") then CR.TakeOff() else CR.Status() end
end

function CR:SetWindowPreview(enabled)
    windowPreview = enabled and true or false
    CR.Queue()
end

function CR:ResetPosition()
    cfg().carrotPoint = nil
    if frame then RestorePosition() end
end

function CR:Changed() CR.Queue() end

function CR:GetFrames() return frame, tile end   -- tests

-- =========================================================================
-- Events
-- =========================================================================

local events = CreateFrame("Frame", "Bulwark_CarrotEvents")
events:SetScript("OnEvent", function(_, event, unit, ...)
    if event == "PLAYER_REGEN_DISABLED" then
        if not preview and not windowPreview then Hide() end
        return
    end
    if event == "UI_ERROR_MESSAGE" then
        -- the red error text while a swap is on its way: most likely the game refusing it
        local message = ...   -- payload: errorType (in `unit`), message
        if pending and type(message) == "string" and not Utils.IsSecret(message) then pending.gameError = message end
        return
    end
    if event == "LOOT_OPENED" then looting = true
    elseif event == "LOOT_CLOSED" then
        looting = false
        castEndedAt = GetTime()   -- same short grace as after a cast
        C_Timer.After(CAST_GRACE + 0.1, function() CR.Queue() end)
    end
    -- unit payloads can be secret in restricted states: never compare one
    if event:find("^UNIT_") and (Utils.IsSecret(unit) or unit ~= "player") then return end
    if event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        castEndedAt = GetTime()
        C_Timer.After(CAST_GRACE + 0.1, function() CR.Queue() end)
    end
    CR.Queue()
end)

local EVENTS = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "PLAYER_MOUNT_DISPLAY_CHANGED",
                 "UNIT_AURA", "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_CONTROL_GAINED",
                 "PLAYER_CONTROL_LOST", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
                 "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_CHANNEL_STOP", "LOOT_OPENED", "LOOT_CLOSED",
                 "UI_ERROR_MESSAGE" }

function CR:OnEnable()
    if not frame then Create() end
    for _, e in ipairs(EVENTS) do pcall(events.RegisterEvent, events, e) end
    CR.Queue()
end

function CR:OnDisable()
    events:UnregisterAllEvents()
    Hide()
end

-- Blizzard's HUD Edit Mode: a sample tile so it can be placed; moves wait for Blizzard's Save.
NS.EditMode:Register({
    label = L["EDITMODE_CARROT"],
    GetFrame = function() return frame end,
    IsAvailable = function() return frame ~= nil and NS:IsAreaRunning("audit") and cfg().carrot and frame:IsShown() end,
    Read = function() return ReadPosition() end,
    Save = function(pos) if pos then cfg().carrotPoint = pos end end,
    Restore = function() if frame then RestorePosition() end end,
    OnEnter = function()
        if not frame or not NS:IsAreaRunning("audit") or not cfg().carrot then return end
        preview = true
        CR:Refresh()
    end,
    OnExit = function()
        if not preview then return end
        preview = false
        CR:Refresh()
    end,
})

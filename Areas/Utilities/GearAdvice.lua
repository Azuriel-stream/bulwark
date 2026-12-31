local ADDON_NAME, NS = ...
local L, Kit, Gear, Bank, Enchants = NS.L, NS.Kit, NS.GearAudit, NS.GearBank, NS.Enchants
local C = Kit.C

-- Better pieces for resistance sets (kb/addons/Bulwark-Utilities.md "Resistance suggestions"; user 2026-12-31).
-- A set with the purpose Resistance (Gear page) is compared with everything worn, in the bags and, while the bank is
-- open, in there: an item with more of the set's resistance than the saved piece is suggested, also for a missing one.
-- Accepting it: the game can't change one slot of a saved set, it only saves what is worn. So: take the set out of the
-- bank, put it on, put the new piece on, save, change back, store again. Saved only while every other slot holds what
-- the set says, so a piece that didn't go on can't end up missing from the set.
local Advice = NS:RegisterModule("GearAdvice", "utilities")

local TICK, STEP_WAIT, WEAR_WAIT, BIND_WAIT, SAVE_WAIT, MAX_TRIES = 0.15, 2, 4, 60, 3, 2
local CHECK_DELAY = 1.5
local ALL_SCHOOLS = "ITEM_MOD_SPELL_RESISTANCE_ALL_SCHOOLS_SHORT"
-- Shown in a row, in this order (the tooltip has everything else).
local MAIN_STATS = { { "ITEM_MOD_STAMINA_SHORT", "ADVICE_STA" }, { "RESISTANCE0_NAME", "ADVICE_ARMOR" },
                     { "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", "ADVICE_DEFENSE" } }
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_SHIELD = { 17 },
}
-- Weapon slots: only like for like (a shield for a shield, a one-hander for a one-hander).
local HAND = { INVTYPE_WEAPON = "1h", INVTYPE_WEAPONMAINHAND = "1h", INVTYPE_2HWEAPON = "2h", INVTYPE_SHIELD = "shield" }

Advice.list = {}        -- what's suggested now (Advice:Refresh)
Advice.job = nil

local events = CreateFrame("Frame")
local ticker
local waiting = false   -- an item's stats weren't loaded yet

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
end

local function LinkID(link) return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil end

---------------------------------------------------------------------------------------------------------------
-- What an item has
---------------------------------------------------------------------------------------------------------------

-- Base stats (no enchant), nil while the client hasn't loaded the item.
local function Stats(link)
    local id = LinkID(link)
    if not id then return nil end
    if Call(C_Item.IsItemDataCachedByID, id) == false then
        Call(C_Item.RequestLoadItemDataByID, id)
        waiting = true
        return nil
    end
    local stats = Call(C_Item.GetItemStats, link)
    return type(stats) == "table" and stats or {}
end

-- RESISTANCE2_NAME (Fire) .. RESISTANCE6_NAME (Arcane): same numbers as UnitResistance.
local function Resistance(stats, school)
    return (stats["RESISTANCE" .. Gear.SCHOOL_INDEX[school] .. "_NAME"] or 0) + (stats[ALL_SCHOOLS] or 0)
end

-- An item's resistance with its enchant; nil while the client hasn't loaded the item.
local function PieceResistance(link, school)
    if not link then return 0 end
    local stats = Stats(link)
    return stats and Resistance(stats, school) + (Enchants.Stats(Enchants.FromLink(link))[school] or 0) or nil
end

-- The resistance you have with a set on: what you have now (buffs and racials too), minus the pieces that come off, plus the
-- set's. withYou = only pieces in the bags count, a slot whose piece is elsewhere keeps what is worn (the Boss gear tile).
-- nil = a piece can't be read (never seen, or not loaded yet).
function Advice.SetResistance(set, school, withYou)
    local ok, _, _, now = pcall(UnitResistance, "player", Gear.SCHOOL_INDEX[school])        -- the character sheet's number
    if not ok or NS.Utils.IsSecret(now) or type(now) ~= "number" then now = nil end
    if now and set.worn then return now end
    local worn, after = 0, 0
    local items = Gear.Items(set)
    local ignored = not set.current and Call(C_EquipmentSet.GetIgnoredSlots, set.id) or {}
    local seen = Gear.Config(set.key).links or {}
    for slot = 1, 19 do
        local link = Call(GetInventoryItemLink, "player", slot)
        local has = PieceResistance(link, school)
        local item, gets = items[slot], has
        if item and item.where ~= "worn" and (not withYou or item.where == "bags") then
            local piece = LinkID(item.link) == item.itemID and item.link or seen[item.itemID]
            -- "missing" while the bank is closed: it may well be in there
            gets = item.where == "missing" and Bank.open and 0 or piece and PieceResistance(piece, school)
        elseif item and item.where == "worn" then
            gets = PieceResistance(item.link, school)           -- a ring may sit in the other slot
        elseif not item and ignored[slot] ~= true then
            gets = 0                                            -- saved as empty: comes off
        end
        if not (has and gets) then return nil end
        worn, after = worn + has, after + gets
    end
    return (now or worn) - worn + after
end

-- "47 Fire: about 11% less fire damage from a raid boss". The character sheet's formula (PaperDollFrameStats.lua), measured on
-- real hits 2026-12-31 (kb/tanks/README.md "School resistance"); raid bosses count as level 63.
local BOSS_LEVEL, MAX_REDUCTION = 63, 0.75
function Advice.Effect(set, school, withYou)
    local resist = Advice.SetResistance(set, school, withYou)
    if not resist then return nil end
    local less = math.min(MAX_REDUCTION, math.max(0, MAX_REDUCTION * resist / (BOSS_LEVEL * 5)))
    local name = L["SCHOOL_" .. school]
    return string.format(L["RESIST_EFFECT"], resist, name, math.floor(less * 100 + 0.5), name:lower())
end

local function EquipLoc(link)
    local ok, _, _, _, equipLoc = pcall(C_Item.GetItemInfoInstant, link)
    return ok and equipLoc or nil
end

local function Usable(id)
    if C_PlayerInfo and Call(C_PlayerInfo.CanUseItem, id) == false then return false end
    local ok, _, _, _, _, minLevel = pcall(C_Item.GetItemInfo, id)
    return not (ok and type(minLevel) == "number" and minLevel > (UnitLevel("player") or 60))
end

local function Binds(e)
    if e.where == "worn" or e.bound then return false end
    local ok, bind = pcall(function() return (select(14, C_Item.GetItemInfo(e.link))) end)
    return not (ok and bind == 0)       -- 0 = never binds; can't tell = warn
end

---------------------------------------------------------------------------------------------------------------
-- Suggestions
---------------------------------------------------------------------------------------------------------------

-- Answers per set: "told" (said in chat once) or "no" (No thanks). The key has the saved piece in it, so the item
-- comes up again once that piece is replaced or gone.
local function Memory(key)
    local c = Gear.Config(key)
    c.advice = c.advice or {}
    return c.advice
end

local function AddSet(out, s, index)
    local cfg = Gear.Config(s.key)
    local ignored = Call(C_EquipmentSet.GetIgnoredSlots, s.id)
    if cfg.purpose ~= "resistance" or type(ignored) ~= "table" then return end
    local memory, bySlot, inSet = Memory(s.key), {}, {}
    -- Links of the set's pieces as last seen: with the bank closed only the item ID is known, and that says nothing about
    -- random stats ("of Fire Resistance") or the enchant.
    local seen = {}
    for _, p in ipairs(s.pieces) do
        bySlot[p.slot], inSet[p.itemID] = p, true
        seen[p.itemID] = p.at and p.at.link or (cfg.links and cfg.links[p.itemID])
    end
    cfg.links = seen

    local old = {}          -- [slot] = the saved piece's side of the comparison, false = can't tell
    local function Old(slot)
        if old[slot] ~= nil then return old[slot] end
        local p, o = bySlot[slot], { stats = {}, id = 0 }
        if ignored[slot] == true or (not p and slot >= 16) then
            o = false
        elseif p then
            local gone = p.where == "missing" and Bank.open
            local link = seen[p.itemID]
            o.piece, o.gone, o.hand, o.link = p, gone, HAND[EquipLoc(link or ("item:" .. p.itemID))], link
            if not gone then
                o.stats, o.id = Stats(link), p.itemID
                if not o.stats then o = false end
            end
        end
        if o then o.resist = Resistance(o.stats, cfg.school) end
        old[slot] = o
        return o
    end

    local found = {}
    for place, e in pairs(index.at) do
        local loc = not s.places[place] and not inSet[e.itemID] and EquipLoc(e.link)
        local slots = loc and SLOTS[loc]
        local stats = slots and Stats(e.link)
        local resist = stats and Resistance(stats, cfg.school) or 0
        if resist > 0 and Usable(e.itemID) then
            for _, slot in ipairs(slots) do
                local o = Old(slot)
                if o and resist > o.resist and (slot < 16 or o.hand == HAND[loc]) then
                    local key = e.itemID .. ":" .. o.id
                    if memory[key] ~= "no" then
                        found[#found + 1] = { set = s.key, id = s.id, name = s.name, school = cfg.school, slot = slot, link = e.link,
                                              itemID = e.itemID, place = place, where = e.where, binds = Binds(e), key = key,
                                              gain = resist - o.resist, stats = stats, old = o }
                    end
                end
            end
        end
    end
    table.sort(found, function(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        local sa, sb = a.stats.ITEM_MOD_STAMINA_SHORT or 0, b.stats.ITEM_MOD_STAMINA_SHORT or 0
        if sa ~= sb then return sa > sb end
        if a.place ~= b.place then return a.place < b.place end
        return a.slot < b.slot
    end)
    -- The other pieces: with you, in the bank, or not to be found
    local taken = {}
    for _, x in ipairs(found) do
        if not taken[x.slot] and not taken["item" .. x.itemID] then
            taken[x.slot], taken["item" .. x.itemID] = true, true
            x.lost, x.away = {}, false
            for _, p in ipairs(s.missing) do
                if p.slot ~= x.slot then
                    if Bank.open then x.lost[#x.lost + 1] = p else x.away = true end
                end
            end
            out[#out + 1] = x
        end
    end
end

function Advice:Compute()
    local out = {}
    waiting = false
    local any = false
    for _, c in pairs(NS.char.gear.sets) do any = any or (type(c) == "table" and c.purpose == "resistance") end
    if not (any and C_EquipmentSet and self.enabled) then return out end
    local list, _, index = Bank:Read()
    for _, s in ipairs(list) do AddSet(out, s, index) end
    return out
end

function Advice:For(key)
    local out = {}
    for _, x in ipairs(self.list) do if x.set == key then out[#out + 1] = x end end
    return out
end

local function ItemName(id, link)
    return Gear.ItemName(id) or (type(link) == "string" and link:match("%[(.-)%]")) or ("#" .. id)
end

-- "+9 Fire, -12 Stamina, -40 Armor"
function Advice.Changes(x)
    local parts = { string.format("%+d %s", x.gain, L["SCHOOL_" .. x.school]) }
    for _, st in ipairs(MAIN_STATS) do
        local d = (x.stats[st[1]] or 0) - (x.old.stats[st[1]] or 0)
        if d ~= 0 and not x.old.gone then parts[#parts + 1] = string.format("%+d %s", d, L[st[2]]) end
    end
    return table.concat(parts, ", ")
end

function Advice.Instead(x)
    local slot = L["SLOT_" .. x.slot]
    local p = x.old.piece
    if not p then return string.format(L["ADVICE_EMPTY"], x.name, slot) end
    return string.format(L[x.old.gone and "ADVICE_GONE" or "ADVICE_INSTEAD"], x.name, slot, ItemName(p.itemID, x.old.link))
end

-- What to know before accepting, nil when there's nothing.
function Advice.Note(x)
    if x.away then return L["ADVICE_AT_BANK"] end
    local enchant = not x.old.gone and Enchants.FromLink(x.old.link)
    if not enchant or enchant == Enchants.FromLink(x.link) then return nil end
    local res = Enchants.Stats(enchant)[x.school] or 0
    if res > 0 then return string.format(L["ADVICE_ENCHANT_RESIST"], res, L["SCHOOL_" .. x.school]) end
    return L["ADVICE_ENCHANT"]
end

-- Said once per item and saved piece; several at once in one line.
local function Announce(list)
    local new, order = {}, {}
    for _, x in ipairs(list) do
        local memory = Memory(x.set)
        if not memory[x.key] then
            memory[x.key] = "told"
            if not new[x.set] then new[x.set] = {}; order[#order + 1] = x.set end
            table.insert(new[x.set], x)
        end
    end
    for _, key in ipairs(order) do
        local x = new[key][1]
        if #new[key] == 1 then
            NS:Print(L["ADVICE_SAY"], x.name, x.link, Advice.Changes(x))
        else
            NS:Print(L["ADVICE_SAY_N"], x.name, #new[key], L["SCHOOL_" .. x.school])
        end
    end
end

function Advice:Refresh()
    if self.job or Bank.job then return end
    self.list = self:Compute()
    NS:Fire("GEAR_ADVICE_CHANGED")
    Announce(self.list)
end

local pending = false
local function Later()
    if pending or not Advice.enabled then return end
    pending = true
    C_Timer.After(CHECK_DELAY, function()
        pending = false
        if Advice.enabled and not InCombatLockdown() then Advice:Refresh() end
    end)
end

function Advice:Decline(x)
    Memory(x.set)[x.key] = "no"
    self:Refresh()
end

---------------------------------------------------------------------------------------------------------------
-- Accepting one. job = { x, phase, before = { [slot] = link }, beforeSet, expect = { [slot] = itemID, 0 = empty }, ignored }
---------------------------------------------------------------------------------------------------------------

local function Worn(slot) return Call(GetInventoryItemLink, "player", slot) end
local function WornID(slot) return LinkID(Worn(slot)) or 0 end

local function SetPhase(job, phase, status)
    job.phase, job.at, job.tries, job.binding = phase, nil, 0, nil
    if status then job.status = status end
    Bank.Trace("advice: %s", phase)
    NS:Fire("GEAR_BANK_CHANGED")
end

local function End(text)
    if ticker then ticker:Cancel() end
    ticker, Advice.job, Bank.hold = nil, nil, nil
    Bank.result = text
    Bank.Trace("advice end: %s", text)
    NS:Print("%s", text)
    NS:Fire("GEAR_BANK_CHANGED")
    Advice:Refresh()
end

-- Nothing (more) to save: say why, after changing back if gear was already changed.
local function Fail(job, reason)
    job.failed = reason
    SetPhase(job, "back", L["ADVICE_BACK"])
end

-- The item, wherever it is now: the very same link first.
local function Find(id, link)
    local index, best = Bank.ReadItems(), nil
    for _, e in ipairs(index.byID[id] or {}) do
        if e.where ~= "bank" and (not best or (e.link == link and best.link ~= link)) then best = e end
    end
    return best
end

local function Equip(e, slot)
    ClearCursor()
    if e.where == "worn" then PickupInventoryItem(e.slot) else C_Container.PickupContainerItem(e.bag, e.slot) end
    PickupInventoryItem(slot)
    Bank.Trace("advice: item %d %s -> w:%d", e.itemID, e.place, slot)
end

-- First slot that doesn't hold what the set says (the new piece's slot aside).
local function Wrong(job)
    for slot = 1, 19 do
        if job.expect[slot] and WornID(slot) ~= job.expect[slot] then return slot end
    end
end

local PHASES = {}

function PHASES.fetch(job)
    local x = job.x
    if not job.at then
        job.at = GetTime()
        if job.fetched and not Bank:TakeForAdvice(x) then return Fail(job, L["ADVICE_NO_FETCH"]) end
        return
    end
    for slot, id in pairs(job.expect) do
        if id ~= 0 and not Find(id) then return Fail(job, string.format(L["ADVICE_NOT_HERE"], ItemName(id), L["SLOT_" .. slot])) end
    end
    if not Find(x.itemID) then return Fail(job, string.format(L["ADVICE_NOT_HERE"], ItemName(x.itemID, x.link), L["SLOT_" .. x.slot])) end
    SetPhase(job, "wear", string.format(L["BANK_CHANGING"], x.name))
end

function PHASES.wear(job, now)
    local slot = Wrong(job)
    if not slot then return SetPhase(job, "equip", string.format(L["ADVICE_EQUIP"], ItemName(job.x.itemID, job.x.link))) end
    if job.at and now - job.at < WEAR_WAIT then return end
    if job.tries >= MAX_TRIES then
        return Fail(job, string.format(L["ADVICE_NOT_ON"], job.expect[slot] > 0 and ItemName(job.expect[slot]) or L["ADVICE_NOTHING"], L["SLOT_" .. slot]))
    end
    job.at, job.tries, job.changed = now, job.tries + 1, true
    Call(C_EquipmentSet.UseEquipmentSet, job.x.id)
end

-- The game's "will bind it to you" question is gone again.
local function BindAnswered()
    if type(StaticPopup_Visible) ~= "function" then return false end
    for _, which in ipairs({ "EQUIP_BIND", "EQUIP_BIND_TRADEABLE", "EQUIP_BIND_REFUNDABLE" }) do
        if Call(StaticPopup_Visible, which) then return false end
    end
    return true
end

function PHASES.equip(job, now)
    local x = job.x
    if WornID(x.slot) == x.itemID then
        if job.settled then return SetPhase(job, "save", string.format(L["ADVICE_SAVING"], x.name)) end
        job.settled = true                  -- one more tick: the piece it replaced arrives in the bags
        return
    end
    -- A piece that binds: the game asks, and waits for the player
    if job.binding and BindAnswered() then
        job.answered = job.answered or now
        if now - job.answered < STEP_WAIT then return end       -- "Okay" takes a moment to arrive
    elseif job.at and now - job.at < (job.binding and BIND_WAIT or STEP_WAIT) then
        return
    end
    local e = Find(x.itemID, x.link)
    if job.tries >= MAX_TRIES or job.binding or not e then
        return Fail(job, string.format(L["ADVICE_NOT_ON"], ItemName(x.itemID, x.link), L["SLOT_" .. x.slot]))
    end
    job.at, job.tries, job.changed = now, job.tries + 1, true
    Equip(e, x.slot)
end

function PHASES.save(job, now)
    local x, api = job.x, C_EquipmentSet
    if not job.at then
        local slot = Wrong(job)
        if slot then return Fail(job, string.format(L["ADVICE_NOT_ON"], ItemName(job.expect[slot]), L["SLOT_" .. slot])) end
        job.at = now
        local ok = pcall(function()
            api.ClearIgnoredSlotsForSave()
            for i, on in pairs(job.ignored) do if on == true then api.IgnoreSlotForSave(i) end end
            api.SaveEquipmentSet(x.id)
        end)
        if not ok then Fail(job, L["ADVICE_NOT_SAVED"]) end
        return
    end
    local ids = Call(api.GetItemIDs, x.id) or {}
    if ids[x.slot] ~= x.itemID then
        if now - job.at >= SAVE_WAIT then Fail(job, L["ADVICE_NOT_SAVED"]) end
        return
    end
    Call(api.ClearIgnoredSlotsForSave)
    job.saved = true
    SetPhase(job, "back", L["ADVICE_BACK"])
end

-- The gear worn before: the saved set it was, then slot by slot what is still different.
function PHASES.back(job, now)
    local x = job.x
    if not job.changed or (job.beforeSet and job.beforeSet.key == x.set and job.saved) then return SetPhase(job, "store") end
    local left
    for slot = 1, 19 do
        if WornID(slot) ~= (LinkID(job.before[slot]) or 0) and (job.slotTries[slot] or 0) < MAX_TRIES then left = left or slot end
    end
    if not left then return SetPhase(job, "store") end
    if job.beforeSet and job.beforeSet.key ~= x.set and not job.usedBefore then
        job.usedBefore, job.at, job.wait = true, now, WEAR_WAIT
        Call(C_EquipmentSet.UseEquipmentSet, job.beforeSet.id)
        return
    end
    if job.at and now - job.at < job.wait and left == (job.left or left) then return end
    job.left, job.at, job.wait = left, now, STEP_WAIT
    job.slotTries[left] = (job.slotTries[left] or 0) + 1
    local link = job.before[left]
    if link then
        local e = Find(LinkID(link), link)
        if e then Equip(e, left) end
    else
        local _, bag, slot = Bank.FreeBags()
        if bag then
            ClearCursor()
            PickupInventoryItem(left)
            C_Container.PickupContainerItem(bag, slot)
        end
    end
end

function PHASES.store(job)
    local x = job.x
    if not job.at then
        job.at = GetTime()
        for slot = 1, 19 do
            if job.changed and not (job.saved and job.beforeSet and job.beforeSet.key == x.set)
                and WornID(slot) ~= (LinkID(job.before[slot]) or 0) then job.notBack = true end
        end
        if job.fetched and Bank.open and Bank:IsKept(x.set) and not job.notBack then Bank:StoreForAdvice(x.set) end
        return
    end
    local text
    if job.saved then
        text = string.format(L["ADVICE_DONE"], x.name, ItemName(x.itemID, x.link))
        local p = x.old.piece
        if p and not x.old.gone then text = text .. " " .. string.format(L["ADVICE_DONE_OLD"], ItemName(p.itemID, x.old.link)) end
    else
        text = string.format(L["ADVICE_FAILED"], x.name, job.failed or "")
    end
    if job.notBack then text = text .. " " .. L["ADVICE_NOT_BACK"] end
    End(text)
end

function Advice:Tick()
    local job = self.job
    if not job then return end
    if Bank.job then return end                 -- taking out or storing
    if InCombatLockdown() then                  -- wait it out: gear can't change now
        if job.at and job.phase ~= "fetch" and job.phase ~= "store" then job.at = GetTime() end
        return
    end
    PHASES[job.phase](job, GetTime())
end

local function Run(x)
    if Advice.job or Bank.job then return end
    if InCombatLockdown() then NS:Print("%s", L["BANK_COMBAT"] .. ".") return end
    local _, byKey = Bank:Read()
    local s = byKey[x.set]
    local ignored = s and Call(C_EquipmentSet.GetIgnoredSlots, s.id)
    if not s or type(ignored) ~= "table" then return end
    local job = { x = x, before = {}, expect = {}, ignored = {}, slotTries = {}, tries = 0, phase = "fetch",
                  fetched = #s.bank > 0 or x.where == "bank", status = string.format(L["BANK_CHANGING"], x.name) }
    for slot = 1, 19 do
        job.before[slot] = Worn(slot)
        job.ignored[slot] = ignored[slot] == true
        if not job.ignored[slot] and slot ~= x.slot then job.expect[slot] = 0 end
    end
    for _, p in ipairs(s.pieces) do
        -- not to be found: nothing to expect, what is worn there gets saved (the question said so)
        if p.slot ~= x.slot then job.expect[p.slot] = p.where ~= "missing" and p.itemID or nil end
    end
    local worn = Gear.Sets()[1]
    if worn and worn.worn and not worn.current then job.beforeSet = worn end
    Bank.ask, Bank.result = nil, nil
    Advice.job, Bank.hold = job, true
    ticker = C_Timer.NewTicker(TICK, function() Advice:Tick() end)
    SetPhase(job, "fetch")
end

-- "Use it". Asks first when the piece would bind, or when other pieces of the set are gone.
function Advice:Use(x)
    if self.job or Bank.job or x.away then return end
    local ask = {}
    if x.binds then ask[#ask + 1] = string.format(L["ADVICE_ASK_BINDS"], ItemName(x.itemID, x.link)) end
    if #x.lost > 0 then ask[#ask + 1] = string.format(L["ADVICE_ASK_LOST"], Bank.PieceNames(x.lost), x.name) end
    if #ask == 0 then return Run(x) end
    Kit.Confirm(table.concat(ask, "\n\n"), L["ADVICE_USE"], function() Run(x) end)
end

---------------------------------------------------------------------------------------------------------------
-- A row, for the bank panel and the Gear page
---------------------------------------------------------------------------------------------------------------

local GOOD = { 0.30, 0.85, 0.45, 1 }

local function ShowTooltip(row)
    local x = row.x
    if not x then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if not pcall(GameTooltip.SetHyperlink, GameTooltip, x.link) then GameTooltip:SetText(ItemName(x.itemID, x.link), 1, 1, 1) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(Advice.Instead(x), C.goldText[1], C.goldText[2], C.goldText[3], true)
    GameTooltip:AddLine(Advice.Changes(x), GOOD[1], GOOD[2], GOOD[3], true)
    GameTooltip:AddLine(L[x.where == "bank" and "ADVICE_TIP_BANK" or x.where == "bags" and "ADVICE_TIP_BAGS" or "ADVICE_TIP_WORN"],
        C.muted[1], C.muted[2], C.muted[3], true)
    GameTooltip:Show()
end

function Advice.BuildRow(parent, width)
    local row = CreateFrame("Frame", nil, parent)
    row:SetWidth(width)
    row:EnableMouse(true)
    row:SetScript("OnEnter", ShowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.icon:SetPoint("TOPLEFT", 0, -1)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.no = Kit.Button(row, L["ADVICE_NO"], 76, function() Advice:Decline(row.x) end)
    row.no:SetHeight(22)
    row.no:SetPoint("TOPRIGHT")
    Kit.Tooltip(row.no, L["ADVICE_NO"], L["ADVICE_NO_DESC"])
    row.use = Kit.Button(row, L["ADVICE_USE"], 56, function() Advice:Use(row.x) end)
    row.use:SetHeight(22)
    row.use:SetPoint("RIGHT", row.no, "LEFT", -4, 0)
    Kit.Tooltip(row.use, L["ADVICE_USE"], L["ADVICE_USE_DESC"])
    row.name = Kit.Text(row, 13)
    row.name:SetPoint("TOPLEFT", 28, -5)
    row.name:SetPoint("RIGHT", row.use, "LEFT", -6, 0)
    row.name:SetWordWrap(false)
    row.lines = {}
    for i, color in ipairs({ GOOD, C.muted, C.warn }) do row.lines[i] = Kit.Paragraph(row, "", width - 28, 11, color) end
    return row
end

-- Fills a row, returns its height.
function Advice.FillRow(row, x)
    row.x = x
    row.icon:SetTexture(Gear.ItemInfo(x.link).icon or 134400)
    row.name:SetText(ItemName(x.itemID, x.link))
    local idle = not Advice.job and not Bank.job and not Bank.ask
    row.use:SetActive(idle and not x.away)
    row.no:SetActive(idle)
    local h = 26
    for i, text in ipairs({ Advice.Changes(x), Advice.Instead(x), Advice.Note(x) or "" }) do
        local fs = row.lines[i]
        fs:SetText(text)
        fs:SetShown(text ~= "")
        if text ~= "" then
            fs:ClearAllPoints()
            fs:SetPoint("TOPLEFT", 28, -h)
            local th = fs:GetStringHeight()
            h = h + (type(th) == "number" and math.max(13, th) or 13) + 1
        end
    end
    row:SetHeight(h)
    row:Show()
    return h
end

---------------------------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------------------------

local function OnEvent(_, event)
    if event:find("^EQUIP_BIND") then
        local job = Advice.job
        if job and job.phase == "equip" then job.binding = true end
    elseif event ~= "ITEM_DATA_LOAD_RESULT" or waiting then
        Later()
    end
end

function Advice:OnEnable()
    self.enabled = true
    for _, e in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "EQUIPMENT_SETS_CHANGED", "PLAYER_REGEN_ENABLED",
                         "PLAYER_LEVEL_UP", "ITEM_DATA_LOAD_RESULT", "EQUIP_BIND_CONFIRM", "EQUIP_BIND_TRADEABLE_CONFIRM",
                         "EQUIP_BIND_REFUNDABLE_CONFIRM" }) do
        pcall(events.RegisterEvent, events, e)
    end
    events:SetScript("OnEvent", OnEvent)
    Later()
end

function Advice:OnDisable()
    self.enabled = false
    events:UnregisterAllEvents()
    events:SetScript("OnEvent", nil)
    if ticker then ticker:Cancel() end
    ticker, self.job, Bank.hold = nil, nil, nil
    self.list = {}
    NS:Fire("GEAR_ADVICE_CHANGED")
end

-- The bank opened or closed: the bank's items come and go.
NS:On("GEAR_BANK_OPENED", Later)
NS:On("GEAR_BANK_CHANGED", function() if not Advice.job then Later() end end)

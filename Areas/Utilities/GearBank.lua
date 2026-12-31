local ADDON_NAME, NS = ...
local L, Gear = NS.L, NS.GearAudit

-- Gear sets in and out of the bank (kb/addons/Bulwark-Utilities.md "Gear sets in and out of the bank"; user 2026-12-31).
--   Take out: a saved set's pieces from the bank into the bags.
--   Store:    only sets marked "keep in the bank" (Gear page). Pieces an unmarked set uses too stay with you.
--   Swap:     take one set out and store the other marked one that is out.
--   Plan:     sets and items (stacks, split when needed) the chosen checklist still needs (Prepare.lua).
-- Storing a set you're wearing asks first (Bank.ask): change into another set, or store only what's in the bags.
-- Moves use the same container calls as Courier's bank panel [in-game]: one per tick, then wait for both slots to unlock.
-- What's left to do is read again from the game after every move, so a piece that didn't arrive is never counted.
local Bank = NS:RegisterModule("GearBank", "utilities")

local LOC_IGNORED = 1
local BAG_LAST, READ_BAG_LAST = 4, 5        -- gear goes into bags 0-4; bag 5 (reagent bag) is only read
local BANK_FIRST, BANK_LAST = 6, 14         -- Enum.BagIndex.CharacterBankTab_1..9; 0 slots while the bank is closed
local TICK, MOVE_WAIT, WEAR_WAIT, SETTLE = 0.15, 3, 4, 0.4
local MAX_TRIES, MAX_MOVES, TRACE_MAX = 2, 80, 80
local SHARED_NAMES = 3                      -- pieces that stay with you: named up to here, then only counted
local BANKER = { [8] = true, [67] = true }  -- Enum.PlayerInteractionType Banker, CharacterBanker [docs]

NS.DefaultCharConfig.gear.bankTrace = {}    -- what the last visit read and moved (from SavedVariables after a /reload)
-- gear.defaultSet = set name offered first when you store what you're wearing; gear.sets[name].inBank = kept in the bank;
-- gear.sets[name].ignored = a temporary or special set (user 2026-12-31): not listed, not offered, its pieces don't stay
-- behind for it. A set is one of these at most.

Bank.open = false
Bank.job = nil
Bank.ask = nil                              -- { store = key, pull = key or nil, choice = key or nil }
Bank.result = nil                           -- text of the last job
Bank.wearing = nil                          -- key of the set being equipped: read even when it is ignored
Bank.hold = nil                             -- true while GearAdvice.lua is updating a set: the buttons wait

local events = CreateFrame("Frame")
local ticker

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

local function Trace(fmt, ...)
    local t = NS.char.gear.bankTrace
    t[#t + 1] = string.format("%.1f ", GetTime()) .. string.format(fmt, ...)
    while #t > TRACE_MAX do table.remove(t, 1) end
end

Bank.Trace = Trace

local function Changed() NS:Fire("GEAR_BANK_CHANGED") end

---------------------------------------------------------------------------------------------------------------
-- Settings per set
---------------------------------------------------------------------------------------------------------------

local function Flag(key, name)
    local c = NS.char.gear.sets[key]
    return type(c) == "table" and c[name] == true
end

function Bank:IsKept(key) return Flag(key, "inBank") end
function Bank:IsIgnored(key) return Flag(key, "ignored") end

-- The set to change into by default; never one that is kept in the bank or ignored.
function Bank:DefaultSet()
    local key = NS.char.gear.defaultSet
    return key and not self:IsKept(key) and not self:IsIgnored(key) and key or nil
end

-- role = "bank", "default", "ignored" or nil: turning one on turns the others off.
local function SetRole(key, role)
    local c = Gear.Config(key)
    c.inBank = role == "bank" or nil
    c.ignored = role == "ignored" or nil
    if role == "default" then
        NS.char.gear.defaultSet = key
    elseif NS.char.gear.defaultSet == key then
        NS.char.gear.defaultSet = nil
    end
    Bank.ask = nil
    Changed()
end

function Bank:SetKept(key, on) SetRole(key, on and "bank" or nil) end
function Bank:SetDefault(key, on) SetRole(key, on and "default" or nil) end
function Bank:SetIgnored(key, on) SetRole(key, on and "ignored" or nil) end

---------------------------------------------------------------------------------------------------------------
-- Where every piece of every set is
---------------------------------------------------------------------------------------------------------------

local function LinkID(link) return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil end

-- Everything worn, in the bags and in the bank: at[place] = entry, byID[itemID] = { entry, ... }.
-- place = "w:<slot>" or "<bag>:<slot>".
local function ReadItems()
    local index = { at = {}, byID = {} }
    local function Add(place, e)
        e.place = place
        index.at[place] = e
        index.byID[e.itemID] = index.byID[e.itemID] or {}
        table.insert(index.byID[e.itemID], e)
    end
    for slot = 1, 19 do
        local link = Call(GetInventoryItemLink, "player", slot)
        local id = LinkID(link)
        if id then Add("w:" .. slot, { itemID = id, link = link, where = "worn", slot = slot, count = 1 }) end
    end
    for bag = 0, Bank.open and BANK_LAST or READ_BAG_LAST do
        for slot = 1, Call(C_Container.GetContainerNumSlots, bag) or 0 do
            local info = Call(C_Container.GetContainerItemInfo, bag, slot)
            if info and info.itemID then
                Add(bag .. ":" .. slot, { itemID = info.itemID, link = info.hyperlink, locked = info.isLocked, bag = bag,
                                          count = info.stackCount or 1, bound = info.isBound == true, slot = slot, where = bag >= BANK_FIRST and "bank" or "bags" })
            end
        end
    end
    return index
end

Bank.ReadItems = ReadItems

-- The client's own answer for a piece, checked against what really lies there.
local function AtLocation(index, loc, id)
    if type(loc) ~= "number" or loc <= LOC_IGNORED then return nil end
    local d = Gear.DecodeLocation(loc)
    local e = d.isBags and index.at[d.bag .. ":" .. d.slot] or (d.isPlayer and not d.isBags and index.at["w:" .. d.slot])
    return e and e.itemID == id and e or nil
end

-- No usable location: a copy of the item, the one the client says belongs to this set first.
local function FindCopy(index, id, claimed, setName)
    local best, bestRank
    for _, e in ipairs(index.byID[id] or {}) do
        if not claimed[e.place] then
            local rank = e.where == "worn" and 2 or e.where == "bags" and 3 or 4
            if e.bag then
                local inSet, names = Call(C_Container.GetContainerItemEquipmentSetInfo, e.bag, e.slot)
                if inSet and type(names) == "string" and names:find(setName, 1, true) then rank = 1 end
            end
            if not best or rank < bestRank then best, bestRank = e, rank end
        end
    end
    return best
end

-- Pieces of one set: { { slot, itemID, where = "worn" | "bags" | "bank" | "missing", at = entry }, ... }
local function Pieces(set, index)
    local locs = Call(C_EquipmentSet.GetItemLocations, set.id) or {}
    local ids = Call(C_EquipmentSet.GetItemIDs, set.id) or {}
    local pieces, claimed = {}, {}
    for slot = 1, 19 do
        local id = ids[slot]
        if type(id) == "number" and id > 0 and locs[slot] ~= LOC_IGNORED then
            local e = AtLocation(index, locs[slot], id)
            if e and claimed[e.place] then e = nil end
            if e then claimed[e.place] = true end
            pieces[#pieces + 1] = { slot = slot, itemID = id, at = e, loc = locs[slot] }
        end
    end
    for _, p in ipairs(pieces) do
        if not p.at then
            p.at = FindCopy(index, p.itemID, claimed, set.name)
            if p.at then claimed[p.at.place] = true end
        end
        p.where = p.at and p.at.where or "missing"
    end
    return pieces
end

-- Every saved set (but the ignored ones) with its pieces sorted by place. store / worn leave out the pieces that stay with you (shared).
-- { key, name, icon, id, kept, equipped, pieces, places = { [place] = true }, bank, store, worn, shared, missing }
function Bank:Read()
    local index, list, byKey, needed = ReadItems(), {}, {}, {}
    for _, set in ipairs(Gear.Sets()) do
        if not set.current and (not self:IsIgnored(set.key) or set.key == self.wearing) then
            local s = { key = set.key, name = set.name, icon = set.icon, id = set.id, equipped = set.worn,
                        kept = self:IsKept(set.key), pieces = Pieces(set, index), places = {},
                        bank = {}, store = {}, worn = {}, shared = {}, missing = {} }
            for _, p in ipairs(s.pieces) do
                if p.at then
                    s.places[p.at.place] = true
                    if not s.kept then needed[p.at.place] = true end
                end
            end
            list[#list + 1] = s
            byKey[s.key] = s
        end
    end
    for _, s in ipairs(list) do
        for _, p in ipairs(s.pieces) do
            local group = p.where == "bags" and s.store or s[p.where]
            if s.kept and needed[p.at and p.at.place] and p.where ~= "bank" then group = s.shared end
            table.insert(group, p)
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list, byKey, index
end

-- The sets the panel lists: kept in the bank, or with a piece in there. Each with its swap partner (another kept set
-- that is out, the one with the most pieces on you).
function Bank:Rows()
    if not self.open then return {} end
    local rows, list = {}, self:Read()
    for _, s in ipairs(list) do
        if (#s.bank > 0 or (s.kept and #s.pieces > 0)) and not self:IsIgnored(s.key) then
            if #s.bank > 0 then
                local most = 0
                for _, other in ipairs(list) do
                    local n = #other.store + #other.worn
                    if other ~= s and other.kept and n > most then s.partner, most = other, n end
                end
            end
            rows[#rows + 1] = s
        end
    end
    return rows
end

function Bank.PieceName(p)
    local name = Gear.ItemName(p.itemID) or (p.at and type(p.at.link) == "string" and p.at.link:match("%[(.-)%]"))
    if not name or name == "" then name = "#" .. p.itemID end
    local slot = rawget(L, "SLOT_" .. p.slot)
    return slot and string.format(L["BANK_PIECE"], name, slot) or name
end

function Bank.PieceNames(pieces)
    local names = {}
    for _, p in ipairs(pieces) do names[#names + 1] = Bank.PieceName(p) end
    return table.concat(names, ", ")
end

---------------------------------------------------------------------------------------------------------------
-- Free slots
---------------------------------------------------------------------------------------------------------------

local function FreeSlots(first, last)
    local n, bag, slot = 0, nil, nil
    for b = first, last do
        local free, family = Call(C_Container.GetContainerNumFreeSlots, b)
        local size = Call(C_Container.GetContainerNumSlots, b) or 0
        if size > 0 and type(free) == "number" and free > 0 and (family or 0) == 0 then
            n = n + free
            for s = 1, bag and 0 or size do
                if not Call(C_Container.GetContainerItemInfo, b, s) then bag, slot = b, s break end
            end
        end
    end
    return n, bag, slot
end

function Bank.FreeBags() return FreeSlots(0, BAG_LAST) end
function Bank.FreeBank() return FreeSlots(BANK_FIRST, BANK_LAST) end

---------------------------------------------------------------------------------------------------------------
-- Items of a plan: stacks, taken whole or split. task = { key, name, ids = { itemID, ... }, target = units with you, got }
---------------------------------------------------------------------------------------------------------------

local function MaxStack(id, index)
    local max = Call(C_Item.GetItemMaxStackSizeByID, id)
    max = type(max) == "number" and max or 1
    for _, e in ipairs(index.byID[id] or {}) do max = math.max(max, e.count) end      -- not loaded yet: what we see
    return max
end

-- The stack to take `want` units from: exactly that many, else the smallest bigger one, else the biggest. Unlocked first.
local function PickStack(stacks, want)
    local best, bestRank
    for _, e in ipairs(stacks) do
        local rank = e.count == want and 0 or e.count > want and e.count or 10000 - e.count
        if e.locked then rank = rank + 100000 end
        if not best or rank < bestRank then best, bestRank = e, rank end
    end
    return best
end

-- The next move of a task: source stack, units, and the stack in the bags it goes onto (nil = a free slot).
-- nil when the task is done or the bank has nothing (more) for it.
local function NextStack(task, index, left)
    local with, bank = 0, {}
    for _, id in ipairs(task.ids) do
        for _, e in ipairs(index.byID[id] or {}) do
            if e.where ~= "bank" then with = with + e.count
            elseif e.count > 0 and left(e) then bank[#bank + 1] = e end
        end
    end
    local short = task.target - with
    if short <= 0 or #bank == 0 then return nil end
    local src = PickStack(bank, short)
    local max, onto = MaxStack(src.itemID, index), nil
    for _, e in ipairs(index.byID[src.itemID]) do
        if e.where == "bags" and not e.locked and e.bound == src.bound and e.count < max
            and (not onto or e.count > onto.count) then onto = e end
    end
    return src, math.min(short, src.count, onto and max - onto.count or src.count), onto
end

-- Free slots a task needs, by playing it through on a copy.
local function SlotsNeeded(task, index)
    local copy, slots = { byID = {} }, 0
    for _, id in ipairs(task.ids) do
        for _, e in ipairs(index.byID[id] or {}) do
            copy.byID[id] = copy.byID[id] or {}
            table.insert(copy.byID[id], { itemID = id, where = e.where, count = e.count, bound = e.bound })
        end
    end
    while true do
        local src, n, onto = NextStack(task, copy, function() return true end)
        if not src then return slots end
        src.count = src.count - n
        if onto then
            onto.count = onto.count + n
        else
            slots = slots + 1
            table.insert(copy.byID[src.itemID], { itemID = src.itemID, where = "bags", count = n, bound = src.bound })
        end
    end
end

---------------------------------------------------------------------------------------------------------------
-- Moving. job = { pull = { key, ... }, store = key, wear = key, items = tasks, out, stored = moved pieces, tries, moves }
---------------------------------------------------------------------------------------------------------------

local function TryKey(e) return e.place .. "#" .. e.itemID end

-- What's left: pieces to take out, pieces to store. Pieces of the sets being taken out or put on are never stored.
local function Todo(job, byKey)
    local pulls, stores, keep, seen = {}, {}, {}, {}
    local function Left(p) return (job.tries[TryKey(p.at)] or 0) < MAX_TRIES end
    local function Want(key)
        local s = key and byKey[key]
        if not s then return end
        for place in pairs(s.places) do keep[place] = true end
        for _, p in ipairs(s.bank) do
            if not seen[p.at.place] and Left(p) then
                seen[p.at.place] = true
                pulls[#pulls + 1] = p
            end
        end
    end
    for _, key in ipairs(job.pull) do Want(key) end
    Want(job.wear)
    local s = job.store and byKey[job.store]
    for _, p in ipairs(s and s.store or {}) do
        if not keep[p.at.place] and Left(p) then stores[#stores + 1] = p end
    end
    return pulls, stores
end

-- The next stack to move for the job's items: task, source, units, target stack.
local function TodoItem(job, index)
    for _, task in ipairs(job.items) do
        local src, n, onto = NextStack(task, index, function(e) return (job.tries[TryKey(e)] or 0) < MAX_TRIES end)
        if src then return task, src, n, onto end
    end
end

local function End(text)
    if ticker then ticker:Cancel() end
    ticker = nil
    Bank.job, Bank.wearing = nil, nil
    Bank.result = text
    Trace("end: %s", text)
    NS:Print("%s", text)
    Changed()
end

local function Summary(job)
    local parts = {}
    local function Add(key, ...) parts[#parts + 1] = string.format(L[key], ...) end
    if #job.out > 0 then Add("BANK_DONE_OUT", #job.out) end
    local got = {}
    for _, task in ipairs(job.items) do
        if task.got > 0 then got[#got + 1] = string.format(L["PREP_AMOUNT"], task.got, task.name) end
    end
    if #got > 0 then Add("BANK_DONE_ITEMS", table.concat(got, ", ")) end
    if job.changed then Add("BANK_DONE_WORN", job.wear) end
    if #job.stored > 0 then Add("BANK_DONE_STORED", #job.stored, job.store) end
    if #job.out + #job.stored + #got == 0 then Add("BANK_DONE_NOTHING") end
    return parts, Add
end

function Bank:Stop(reason)
    local job = self.job
    if not job then return end
    local parts = Summary(job)
    End(string.format(L["BANK_STOPPED"], reason) .. " " .. table.concat(parts, " "))
end

local function Finish(job, byKey, index)
    local parts, Add = Summary(job)
    local stuck, lost = {}, {}
    for _, key in ipairs(job.pull) do
        local s = byKey[key]
        for _, p in ipairs(s and s.bank or {}) do stuck[#stuck + 1] = p end
        for _, p in ipairs(s and s.missing or {}) do lost[#lost + 1] = p end
    end
    local s = job.store and byKey[job.store]
    if s then
        for _, p in ipairs(s.store) do
            if (job.tries[TryKey(p.at)] or 0) >= MAX_TRIES then stuck[#stuck + 1] = p end
        end
        for _, p in ipairs(s.missing) do lost[#lost + 1] = p end
        if #s.worn > 0 then Add("BANK_DONE_STILL_WORN", Bank.PieceNames(s.worn)) end
        if #s.shared > SHARED_NAMES then
            Add("BANK_DONE_SHARED_N", #s.shared)
        elseif #s.shared > 0 then
            Add("BANK_DONE_SHARED", Bank.PieceNames(s.shared))
        end
    end
    local names = {}
    if #stuck > 0 then names[1] = Bank.PieceNames(stuck) end
    for _, task in ipairs(job.items) do            -- the bank still has some, but it wouldn't move
        if NextStack(task, index, function() return true end) then names[#names + 1] = task.name end
    end
    if #names > 0 then Add("BANK_DONE_STUCK", table.concat(names, ", ")) end
    if #lost > 0 then Add("BANK_DONE_MISSING", Bank.PieceNames(lost)) end
    End(table.concat(parts, " "))
end

local function Locked(bag, slot)
    local info = Call(C_Container.GetContainerItemInfo, bag, slot)
    return info ~= nil and info.isLocked == true
end

local function Move(job, p, toBank)
    local _, bag, slot = (toBank and Bank.FreeBank or Bank.FreeBags)()
    local src = p.at
    local try = TryKey(src)
    job.tries[try] = (job.tries[try] or 0) + 1
    job.moves = job.moves + 1
    job.status = string.format(L[toBank and "BANK_STORING" or "BANK_TAKING"], (Bank.PieceName(p)))
    ClearCursor()
    C_Container.PickupContainerItem(src.bag, src.slot)
    C_Container.PickupContainerItem(bag, slot)
    if CursorHasItem() then
        ClearCursor()
        Trace("item %d: %s -> %d:%d didn't take", p.itemID, src.place, bag, slot)
        return
    end
    Trace("item %d: %s -> %d:%d", p.itemID, src.place, bag, slot)
    job.wait = { at = GetTime(), from = src, bag = bag, slot = slot, itemID = p.itemID,
                 done = toBank and job.stored or job.out, piece = p }
end

local function MoveItem(job, task, src, n, onto)
    local bag, slot = onto and onto.bag, onto and onto.slot
    if not onto then
        local _
        _, bag, slot = Bank.FreeBags()
    end
    local try = TryKey(src)
    job.tries[try] = (job.tries[try] or 0) + 1
    job.moves = job.moves + 1
    job.status = string.format(L["BANK_TAKING"], task.name)
    ClearCursor()
    if n < src.count then
        C_Container.SplitContainerItem(src.bag, src.slot, n)
    else
        C_Container.PickupContainerItem(src.bag, src.slot)
    end
    C_Container.PickupContainerItem(bag, slot)
    local took = not CursorHasItem()
    Trace("item %d x%d: %s (%d) -> %d:%d%s", src.itemID, n, src.place, src.count, bag, slot, took and "" or " didn't take")
    if not took then return ClearCursor() end
    job.wait = { at = GetTime(), from = src, bag = bag, slot = slot, itemID = src.itemID, try = try,
                 task = task, n = n, count = (onto and onto.count or 0) + n }
end

local function Wear(job, set)
    job.status = string.format(L["BANK_CHANGING"], set.name)
    job.changing = { at = GetTime(), id = set.id }
    local ok, started = pcall(C_EquipmentSet.UseEquipmentSet, set.id)
    Trace("wear %s: %s", set.name, tostring(ok and started))
end

-- One step: finish what's under way, else the next move, else change gear, else done.
function Bank:Tick()
    local job = self.job
    if not job then return end
    if not self.open then return self:Stop(L["BANK_CLOSED"]) end
    local now = GetTime()
    local w = job.wait
    if w then
        local info = Call(C_Container.GetContainerItemInfo, w.bag, w.slot)
        local arrived = info and info.itemID == w.itemID and not info.isLocked and (info.stackCount or 1) >= (w.count or 1)
        if not arrived or Locked(w.from.bag, w.from.slot) then
            if now - w.at < MOVE_WAIT then return end
            Trace("item %d didn't arrive", w.itemID)
        elseif w.task then
            w.task.got = w.task.got + w.n
            job.tries[w.try] = nil          -- the rest of that stack may be next
        else
            w.done[#w.done + 1] = w.piece
        end
        job.wait = nil
    end
    local c = job.changing
    if c then
        if not (c.finished and now - c.finished >= SETTLE) and now - c.at < WEAR_WAIT then return end
        job.changing, job.changed = nil, true
    end

    local _, byKey, index = self:Read()
    local pulls, stores = Todo(job, byKey)
    local task, src, n, onto = TodoItem(job, index)
    if #pulls + #stores == 0 and not task then
        local set = job.wear and not job.changed and byKey[job.wear]
        if not set then return Finish(job, byKey, index) end
        if InCombatLockdown() then return self:Stop(L["BANK_COMBAT"]) end
        Wear(job, set)
        return Changed()
    end
    if job.moves >= MAX_MOVES then return self:Stop(L["BANK_TOO_MANY"]) end
    local freeBags, freeBank = Bank.FreeBags(), Bank.FreeBank()
    local p, toBank
    if #pulls > 0 and freeBags > 0 then p = pulls[1]
    elseif #stores > 0 and freeBank > 0 then p, toBank = stores[1], true
    elseif not (task and (onto or freeBags > 0)) then
        return self:Stop((#pulls > 0 or task) and L["BANK_BAGS_FULL"] or L["BANK_FULL"])
    end
    if (p and p.at or src).locked then
        job.lockedAt = job.lockedAt or now
        if now - job.lockedAt >= MOVE_WAIT then self:Stop(L["BANK_LOCKED"]) end
        return
    end
    job.lockedAt = nil
    if p then Move(job, p, toBank) else MoveItem(job, task, src, n, onto) end
    Changed()
end

-- Starts a job, or says why it can't: space is checked before anything moves.
local function Start(pull, store, wear, items, advice)
    if Bank.job or not Bank.open or (Bank.hold and not advice) then return false end
    Bank.ask, Bank.result = nil, nil
    local job = { pull = pull, store = store, wear = wear, items = items or {}, out = {}, stored = {}, tries = {}, moves = 0 }
    local _, byKey, index = Bank:Read()
    local pulls, stores = Todo(job, byKey)
    local freeBags, freeBank = Bank.FreeBags(), Bank.FreeBank()
    local later = 0        -- worn pieces that go to the bank after changing
    if wear and store and byKey[store] and byKey[wear] then
        for _, p in ipairs(byKey[store].worn) do
            if not byKey[wear].places[p.at.place] then later = later + 1 end
        end
    end
    local slots = #pulls
    for _, task in ipairs(job.items) do slots = slots + SlotsNeeded(task, index) end
    local problem
    if wear and InCombatLockdown() then
        problem = L["BANK_COMBAT"]
    elseif slots > freeBags + #stores then
        problem = string.format(L["BANK_NO_BAG_SPACE"], slots - #stores, freeBags)
    elseif #stores + later > freeBank + #pulls then
        problem = string.format(L["BANK_NO_BANK_SPACE"], #stores + later - #pulls, freeBank)
    end
    Trace("start: out %s, store %s, wear %s; %d out, %d in, %d after changing, %d items; free %d bags, %d bank",
        table.concat(pull, "+"), tostring(store), tostring(wear), #pulls, #stores, later, #job.items, freeBags, freeBank)
    if problem then
        End(problem)
        return false
    end
    Bank.job = job
    ticker = C_Timer.NewTicker(TICK, function() Bank:Tick() end)
    Changed()
    return true
end

---------------------------------------------------------------------------------------------------------------
-- The buttons
---------------------------------------------------------------------------------------------------------------

function Bank:TakeOut(key) return Start({ key }) end

-- Equip (Gear page). Bank open: takes the set's pieces out first. Says something only when a piece didn't go on.
local equipping
local function CheckEquipped()
    local e = equipping
    if not e then return end
    equipping = nil
    for _, set in ipairs(Gear.Sets()) do
        if set.key == e.key and not set.worn then
            local left, gone = {}, false
            for slot, item in pairs(Gear.Items(set)) do
                if item.where ~= "worn" and item.itemID then
                    left[#left + 1] = { slot = slot, itemID = item.itemID }
                    gone = gone or item.where == "missing"
                end
            end
            table.sort(left, function(a, b) return a.slot < b.slot end)
            local text = #left > 0 and string.format(L["EQUIP_NOT_ON"], set.name, Bank.PieceNames(left)) or string.format(L["EQUIP_FAILED"], set.name)
            if gone and not Bank.open then text = text .. " " .. L["EQUIP_AT_BANK"] end
            NS:Print("%s", text)
        end
    end
end

function Bank:Equip(set)
    if self.job or self.hold or set.current then return end
    if InCombatLockdown() then NS:Print("%s", L["BANK_COMBAT"] .. ".") return end
    if self.open then
        self.wearing = set.key
        local _, byKey = self:Read()
        if byKey[set.key] and #byKey[set.key].bank > 0 then return Start({ set.key }, nil, set.key) end
        self.wearing = nil
    end
    local mine = { key = set.key }
    equipping = mine
    Call(C_EquipmentSet.UseEquipmentSet, set.id)
    C_Timer.After(WEAR_WAIT, function() if equipping == mine then CheckEquipped() end end)      -- no answer from the game
end

-- What a plan needs from the bank: set keys, and tasks { key, name, ids, target } (Prepare.lua).
function Bank:TakePlan(sets, items)
    for _, task in ipairs(items) do task.got = 0 end
    return Start(sets, nil, nil, items)
end

-- For GearAdvice.lua: the whole set and the new piece (one more of it than you have now), and the set back in again.
function Bank:TakeForAdvice(x)
    local items = {}
    if x.where == "bank" then
        local with = 0
        for _, e in ipairs(ReadItems().byID[x.itemID] or {}) do if e.where ~= "bank" then with = with + e.count end end
        items[1] = { key = x.key, name = Bank.PieceName({ itemID = x.itemID, at = x, slot = 0 }), ids = { x.itemID }, target = with + 1, got = 0 }
    end
    return Start({ x.set }, nil, nil, items, true)
end

function Bank:StoreForAdvice(key) return Start({}, key, nil, nil, true) end

-- Sets to change into: the one being taken out, the default set, then the others that aren't kept in the bank.
function Bank:WearChoices()
    local ask, choices = self.ask, {}
    if not ask then return choices end
    local list, byKey = self:Read()
    local function Add(s)
        if not s or s.key == ask.store or #s.pieces == 0 then return end
        for _, c in ipairs(choices) do if c == s then return end end
        choices[#choices + 1] = s
    end
    Add(ask.pull and byKey[ask.pull])
    Add(byKey[self:DefaultSet() or ""])
    for _, s in ipairs(list) do if not s.kept then Add(s) end end
    return choices
end

local function Ask(store, pull)
    Bank.result = nil
    Bank.ask = { store = store, pull = pull }
    local first = Bank:WearChoices()[1]
    Bank.ask.choice = first and first.key
    Changed()
end

function Bank:Store(key)
    if self.job or self.hold or not self.open or not self:IsKept(key) then return end
    local _, byKey = self:Read()
    if byKey[key] and #byKey[key].worn > 0 then return Ask(key) end
    Start({}, key)
end

function Bank:Swap(key, other)
    if self.job or self.hold or not self.open or not self:IsKept(other) then return end
    local _, byKey = self:Read()
    if byKey[other] and #byKey[other].worn > 0 then return Ask(other, key) end
    Start({ key }, other)
end

-- "change" = wear the chosen set, then store; "rest" = store only what's in the bags; anything else = never mind.
function Bank:Answer(what)
    local ask = self.ask
    if not ask then return end
    local pull = { ask.pull }
    if what == "change" and ask.choice then
        Start(pull, ask.store, ask.choice)
    elseif what == "rest" then
        Start(pull, ask.store)
    else
        self.ask = nil
        Changed()
    end
end

---------------------------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------------------------

local pending = false
local function Later(delay)
    if pending or not Bank.open then return end
    pending = true
    C_Timer.After(delay or 0.2, function()
        pending = false
        if Bank.open and not Bank.job then Changed() end
    end)
end

-- What the client answers at the bank, once per visit (for the first in-game tests).
local function TraceSets()
    if not Bank.open then return end
    for _, s in ipairs((Bank:Read())) do
        local parts = {}
        for _, p in ipairs(s.pieces) do
            parts[#parts + 1] = string.format("%d=%d@%s:%s", p.slot, p.itemID, tostring(p.loc), p.at and p.at.place or "-")
        end
        Trace("%s%s: %s", s.name, s.kept and " (bank)" or "", table.concat(parts, " "))
    end
end

local function Opened()
    if Bank.open then return end            -- BANKFRAME_OPENED and the interaction manager both report it
    Bank.open, Bank.ask, Bank.result = true, nil, nil
    NS.char.gear.bankTrace = {}
    NS:Fire("GEAR_BANK_OPENED")
    Changed()
    C_Timer.After(0.6, function()           -- contents can arrive a moment after the frame
        TraceSets()
        if Bank.open and not Bank.job then Changed() end
    end)
end

local function Closed()
    if not Bank.open then return end
    Bank.open, Bank.ask = false, nil
    if Bank.job then Bank:Stop(L["BANK_CLOSED"]) end
    Changed()
end

local function OnEvent(_, event, arg1)
    if event == "BANKFRAME_OPENED" then
        Opened()
    elseif event == "BANKFRAME_CLOSED" then
        Closed()
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
        if BANKER[arg1] then Opened() end
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        if BANKER[arg1] then Closed() end
    elseif event == "EQUIPMENT_SWAP_FINISHED" then
        local c = Bank.job and Bank.job.changing
        if c then c.finished = GetTime() end
        if equipping then C_Timer.After(SETTLE, CheckEquipped) end
        Later()
    else
        Later()
    end
end

function Bank:OnEnable()
    for _, e in ipairs({ "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
                         "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", "BAG_UPDATE_DELAYED", "PLAYERBANKSLOTS_CHANGED",
                         "PLAYER_EQUIPMENT_CHANGED", "EQUIPMENT_SETS_CHANGED", "EQUIPMENT_SWAP_FINISHED",
                         "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT" }) do
        pcall(events.RegisterEvent, events, e)
    end
    events:SetScript("OnEvent", OnEvent)
end

function Bank:OnDisable()
    events:UnregisterAllEvents()
    events:SetScript("OnEvent", nil)
    Closed()
end

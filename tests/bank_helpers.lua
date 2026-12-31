-- Fake bank, bags, worn gear and saved gear sets for the gear bank tests (require("bank_helpers")).
-- Items are objects, so two copies of one item stay apart. Moves arrive after 0.2 s with both slots locked, like the
-- client. m.Stack items have a count: they split (SplitContainerItem) and merge. Bank bags (6 = base bank, 7+ = bank bags) read 0 slots while the bank is closed [in-game].
local H = {}

local P, B, K = 0x00100000, 0x00200000, 0x00400000
local BANK_OFFSET = 5     -- Forever: ITEM_INVENTORY_BANK_BAG_OFFSET = NUM_TOTAL_EQUIPPED_BAG_SLOTS (4 + reagent bag)

-- opts: bags = size of the backpack, bank = size of the base bank
function H.Install(sim, opts)
    local env = sim.env
    local m = { bags = { [0] = { size = opts.bags or 16 }, [6] = { size = opts.bank or 48 } }, worn = {}, sets = {}, order = {},
                open = false, moves = 0, stuck = {}, noLocations = false }
    env.NUM_TOTAL_EQUIPPED_BAG_SLOTS, env.ITEM_INVENTORY_BANK_BAG_OFFSET = BANK_OFFSET, BANK_OFFSET

    function m.Item(id, name)
        sim.itemNames[id] = name
        return { id = id, link = "|cffffffff|Hitem:" .. id .. "::::::::60|h[" .. name .. "]|h|r" }
    end
    function m.Stack(id, name, count, bound)
        local x = m.Item(id, name)
        x.count, x.bound, x.stack = count, bound == true, true
        return x
    end
    -- units of an item: in the bags, in the bank
    function m.Units(id)
        local bags, bank = 0, 0
        for bag, c in pairs(m.bags) do
            for slot = 1, c.size do
                local x = c[slot]
                if x and x.id == id then
                    if bag >= 6 then bank = bank + (x.count or 1) else bags = bags + (x.count or 1) end
                end
            end
        end
        return bags, bank
    end
    m.maxStack = {}
    env.C_Item.GetItemMaxStackSizeByID = function(id) return m.maxStack[id] end
    function m.Put(item, bag, slot)
        if not slot then
            slot = 1
            while m.bags[bag][slot] do slot = slot + 1 end
        end
        m.bags[bag][slot] = item
    end
    function m.Wear(item, slot) m.worn[slot] = item end
    function m.Set(id, name, slots) m.sets[id] = { name = name, slots = slots }; m.order[#m.order + 1] = id end
    -- "worn", "bags", "bank" or nil (gone)
    function m.Where(item)
        for _, x in pairs(m.worn) do if x == item then return "worn" end end
        for bag, c in pairs(m.bags) do
            for slot = 1, c.size do if c[slot] == item then return bag >= 6 and "bank" or "bags", bag, slot end end
        end
    end

    local function Readable(bag) return m.bags[bag] and (bag < 6 or m.open) end
    local function At(bag, slot) return Readable(bag) and m.bags[bag][slot] or nil end
    env.GetInventoryItemLink = function(u, slot) return u == "player" and m.worn[slot] and m.worn[slot].link or nil end
    env.C_Container = {
        GetContainerNumSlots = function(bag) return Readable(bag) and m.bags[bag].size or 0 end,
        GetContainerNumFreeSlots = function(bag)
            local n = 0
            if Readable(bag) then for s = 1, m.bags[bag].size do if not m.bags[bag][s] then n = n + 1 end end end
            return n, 0
        end,
        GetContainerItemInfo = function(bag, slot)
            local x = At(bag, slot)
            return x and { itemID = x.id, hyperlink = x.link, isLocked = x.locked == true, stackCount = x.count or 1,
                           isBound = not x.stack and x.bound ~= false or x.bound == true } or nil
        end,
        GetContainerItemLink = function(bag, slot) local x = At(bag, slot) return x and x.link end,
        GetContainerItemEquipmentSetInfo = function(bag, slot)
            local x, names = At(bag, slot), {}
            for _, id in ipairs(m.order) do
                for _, y in pairs(m.sets[id].slots) do if y == x then names[#names + 1] = m.sets[id].name break end end
            end
            return x ~= nil and #names > 0, table.concat(names, ", ")
        end,
        SplitContainerItem = function(bag, slot, n)
            local x = At(bag, slot)
            if m.cursor or not x or x.locked or not x.stack or n >= x.count then return end
            m.cursor = { item = x, bag = bag, slot = slot, n = n }
            x.locked = true
        end,
        PickupContainerItem = function(bag, slot)
            local c = m.cursor
            if not c then
                local x = At(bag, slot)
                if x and not x.locked then m.cursor = { item = x, bag = bag, slot = slot }; x.locked = true end
                return
            end
            if not Readable(bag) or slot > m.bags[bag].size then return end
            local onto, n = m.bags[bag][slot], c.n or c.item.count
            if c.worn then                              -- taking a worn piece off
                if onto then return end
                m.cursor, c.item.locked, m.worn[c.worn], m.bags[bag][slot] = nil, nil, nil, c.item
                sim:Fire("BAG_UPDATE_DELAYED")
                return
            end
            if onto and not (onto.stack and onto.id == c.item.id and onto.bound == c.item.bound and not onto.locked
                and onto.count + n <= m.maxStack[onto.id]) then return end
            if onto then onto.locked = true end
            m.cursor = nil
            m.moves = m.moves + 1
            env.C_Timer.After(0.2, function()
                c.item.locked = nil
                if onto then onto.locked = nil end
                if not m.stuck[c.item] and c.item.stack then
                    if n == c.item.count then m.bags[c.bag][c.slot] = nil else c.item.count = c.item.count - n end
                    if onto then onto.count = onto.count + n else m.bags[bag][slot] = m.Stack(c.item.id, sim.itemNames[c.item.id], n, c.item.bound) end
                elseif not m.stuck[c.item] then
                    m.bags[c.bag][c.slot] = nil
                    m.bags[bag][slot] = c.item
                end
                sim:Fire("BAG_UPDATE_DELAYED")
            end)
        end,
    }
    -- Pick up a worn piece, or put on what's on the cursor (swaps). m.refuse[item]: it won't go on. m.binds[item]: the game asks first.
    m.refuse, m.binds = {}, {}
    env.PickupInventoryItem = function(slot)
        local c = m.cursor
        if not c then
            if m.worn[slot] then m.cursor = { item = m.worn[slot], worn = slot }; m.worn[slot].locked = true end
            return
        end
        m.cursor, c.item.locked = nil, nil
        if m.refuse[c.item] or sim.inCombat then return end
        local function Go()
            local old = m.worn[slot]
            if c.worn then m.worn[c.worn] = old else m.bags[c.bag][c.slot] = old end
            m.worn[slot], c.item.bound = c.item, true
            if m.knock then m.worn[m.knock] = nil end      -- putting it on takes another piece off
            sim:Fire("BAG_UPDATE_DELAYED")
        end
        if m.binds[c.item] then
            m.confirmBind = function() m.binds[c.item] = nil; Go() end
            sim:Fire("EQUIP_BIND_CONFIRM", slot)
        else
            env.C_Timer.After(0.2, Go)
        end
    end
    env.ClearCursor = function() if m.cursor then m.cursor.item.locked = nil end; m.cursor = nil end
    env.CursorHasItem = function() return m.cursor ~= nil end

    local function Location(item)
        local where, bag, slot = m.Where(item)
        if where == "worn" then
            for s, x in pairs(m.worn) do if x == item then return P + s end end
        elseif where == "bags" then
            return P + B + bag * 256 + slot
        elseif where == "bank" and m.open and not m.noLocations then
            return K + B + (bag - BANK_OFFSET) * 256 + slot
        end
        return -1
    end
    m.wearCalls = {}
    env.C_EquipmentSet = {
        GetEquipmentSetIDs = function() return m.order end,
        GetEquipmentSetInfo = function(id)
            local s, all = m.sets[id], true
            for slot, x in pairs(s.slots) do if m.worn[slot] ~= x then all = false end end
            return s.name, 134400, id, all
        end,
        GetItemLocations = function(id)
            local t = {}
            for slot, x in pairs(m.sets[id].slots) do t[slot] = Location(x) end
            return t
        end,
        GetItemIDs = function(id)
            local t = {}
            for slot, x in pairs(m.sets[id].slots) do t[slot] = x.id end
            return t
        end,
        UseEquipmentSet = function(id)
            m.wearCalls[#m.wearCalls + 1] = id
            if sim.inCombat then return false end
            env.C_Timer.After(0.5, function()
                for slot, x in pairs(m.sets[id].slots) do
                    local where, bag, s = m.Where(x)
                    if m.refuse[x] then where = nil end
                    if where == "bags" then
                        m.bags[bag][s] = m.worn[slot]
                        m.worn[slot] = x
                    end
                end
                sim:Fire("EQUIPMENT_SWAP_FINISHED", true, id)
                sim:Fire("BAG_UPDATE_DELAYED")
            end)
            return true
        end,
        -- Slots a set doesn't name are ignored, unless m.sets[id].empty[slot] (saved as empty).
        GetIgnoredSlots = function(id)
            local s, t = m.sets[id], {}
            for slot = 1, 19 do t[slot] = s.slots[slot] == nil and not (s.empty and s.empty[slot]) end
            return t
        end,
        ClearIgnoredSlotsForSave = function() m.ignore = {} end,
        IgnoreSlotForSave = function(slot) m.ignore[slot] = true end,
        SaveEquipmentSet = function(id)
            m.saves[#m.saves + 1] = id
            if m.noSave then return end
            local s = m.sets[id]
            s.slots, s.empty = {}, {}
            for slot = 1, 19 do
                if not m.ignore[slot] then
                    s.slots[slot] = m.worn[slot]
                    s.empty[slot] = m.worn[slot] == nil or nil
                end
            end
            sim:Fire("EQUIPMENT_SETS_CHANGED")
        end,
    }
    m.ignore, m.saves = {}, {}
    function m.Open() m.open = true; sim:Fire("BANKFRAME_OPENED"); sim:Advance(1) end
    function m.Close() m.open = false; sim:Fire("BANKFRAME_CLOSED"); sim:Advance(0.5) end
    return m
end

return H

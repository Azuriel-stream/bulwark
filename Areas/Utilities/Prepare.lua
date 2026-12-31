local ADDON_NAME, NS = ...
local L, Gear, Bank = NS.L, NS.GearAudit, NS.GearBank

-- Prepare (kb/addons/Bulwark-Utilities.md "Prepare"; user 2026-12-31): what to bring to a raid or a dungeon, what's
-- missing and where it is. One checklist per place: gear sets and items with amounts. It starts as a suggestion for the
-- class and becomes the player's own with the first change. The chosen place ("plan") drives everything: the page
-- (PreparePage.lua), the rows in the bank panel (GearBankPanel.lua) and one Audit tile (Reminder).
-- With CourierForever (optional) it also knows the mailbox and the other characters.
local Prepare = NS:RegisterModule("Prepare", "utilities")

-- Open raids [ref: Blizzard news 24320506], map IDs [data: Forever Map table]. school: the resistance set suggested there.
Prepare.PLACES = {
    { key = "barrow", instance = 3052 },
    { key = "hyjal", instance = 2981 },
    { key = "onyxia", instance = 249, school = "fire" },
    { key = "dungeons" },
}
local SKIP_TIME, VISIT_TIME = 12 * 3600, 3600     -- "Not needed" lasts this long; back within this time = the same run

NS.DefaultCharConfig.prepare = {
    -- plan = key of the chosen place (nil = nothing planned)
    lists = {},         -- [place] = { { set = name } | { item = id, n = units } | { any = "food" | "weapon", n = units }, ... }
    skip = {},          -- [place] = { [row key] = time() of "Not needed" }
    -- bank = { at = time(), items = { [itemID] = units } }: the bank as last seen
    -- visit = { plan, instance, seen, missing = { [row key] = true } }: what didn't come along to the current run
}

local function cfg() return NS.char.prepare end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

local function Changed() NS:Fire("PREPARE_CHANGED") end

local placeByKey, known = {}, {}        -- known[itemID] = { kind =, level =, name =, uses =, class = }
for _, p in ipairs(Prepare.PLACES) do placeByKey[p.key] = p end
for kind, list in pairs(NS.Consumables) do
    for _, x in ipairs(list) do known[x[1]] = { kind = kind, level = x[2], name = x[3], uses = x[4], class = x.class, eng = x.eng } end
end

function Prepare.PlaceName(key) return L["PREP_PLACE_" .. key] end

local function PlayerLevel()
    local level = Call(UnitLevel, "player")
    return type(level) == "number" and level or 60
end

---------------------------------------------------------------------------------------------------------------
-- What makes sense for the character (user, 2026-12-31: no wizard oils for a Warrior, no Linen Bandages at level 60).
-- The words and amounts come with the items (Data/Consumables.lua: "agi=25 crit=2"), so nothing here lists items.
---------------------------------------------------------------------------------------------------------------

-- What a tank of each class gets something out of [ref: Method's Forever guides, kb/tanks/<class>.md]. An item is good for
-- the class when one of its words is here, or when it has none (Free Action Potion and the like). Classes without an
-- entry see everything they can use.
local function Wants(more)
    local out = {}
    for w in ("str agi sta armor health hregen life bandage ap slay hit crit expertise haste resist absorb cure "
        .. more):gmatch("%S+") do out[w] = true end
    return out
end
local WANTS = {
    WARRIOR = Wants("rage stone"),
    PALADIN = Wants("spell holy mana regen maxmana slayspell proc"),      -- oils instead of stones; Frost / Shadow Oil for threat
    DRUID = Wants("rage stone"),                                        -- stones count in bear form on Forever
}
local CLASS_BIT = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, SHAMAN = 64, MAGE = 128, WARLOCK = 256, DRUID = 1024 }
local SCHOOL_BIT = { holy = 2, fire = 4, nature = 8, frost = 16, shadow = 32, arcane = 64 }

for _, x in pairs(known) do
    x.use, x.words = {}, 0
    for w, n in (x.uses or ""):gmatch("(%a+%d*)=([%d%.]+)") do x.use[w], x.words = tonumber(n), x.words + 1 end
end

-- Does this word matter to the class? Crit next to a stat is an extra, not the reason to take something.
local function Wanted(word, wants) return not wants or wants[(word:gsub("%d+$", ""))] == true end

-- Engineering skill: 0 = not an engineer, nil = can't tell.
local function Engineering()
    local ok, a, b = pcall(function() return GetProfessions() end)
    if not ok then return nil end
    for _, index in pairs({ a or false, b or false }) do
        if index then
            local fine, rank, line = pcall(function() return select(3, GetProfessionInfo(index)), (select(7, GetProfessionInfo(index))) end)
            if fine and line == 202 and type(rank) == "number" then return rank end
        end
    end
    return 0
end

local function Usable(x, level)
    if x.eng and (Engineering() or x.eng) < x.eng then return false end
    local bit = CLASS_BIT[NS.playerClass]
    return x.level <= level and not (x.class and bit and math.floor(x.class / bit) % 2 == 0)
end

function Prepare.Suits(itemID)
    local x = known[itemID]
    if not x then return true end
    if not Usable(x, 999) then return false end
    local wants = WANTS[NS.playerClass]
    if x.words == 0 then return true end
    for w in pairs(x.use) do
        if Wanted(w, wants) and not (w == "crit" and x.words > 1) then return true end
    end
    return false
end

-- Is b at least as good as a in everything that matters here, and clearly better? share: a gives less than this part of b
-- in all of it. Otherwise it's a (cheaper) alternative, unless it's from 20 levels earlier (gap).
local function Outdoes(b, a, share, gap, wants)
    if b.use.drawback and not a.use.drawback then return false end
    local clearly, matters = true, false
    for w, n in pairs(a.use) do
        if Wanted(w, wants) then
            matters = true
            local m = b.use[w]
            if not m or m < n then return false end
            if n >= share * m then clearly = false end
        end
    end
    return matters and (clearly or (gap and b.level - a.level >= gap))
end

local OFFER_SHARE, OFFER_GAP, COUNT_SHARE = 0.8, 20, 0.5
local outgrown, outgrownFor = {}, nil               -- [share][itemID] = true, for this class and level

-- Something of the same kind that you can use does the job clearly better.
local function Outgrown(x, share, gap)
    local level = PlayerLevel()
    local who = tostring(NS.playerClass) .. level
    if outgrownFor ~= who then outgrown, outgrownFor = {}, who end
    local done = outgrown[share]
    if not done then
        done = {}
        outgrown[share] = done
        local wants = WANTS[NS.playerClass]
        for _, list in pairs(NS.Consumables) do
            local can = {}
            for _, e in ipairs(list) do
                if not e.hide and e[2] <= level and Prepare.Suits(e[1]) then can[#can + 1] = known[e[1]] end
            end
            for _, e in ipairs(list) do
                for _, b in ipairs(can) do
                    if Outdoes(b, known[e[1]], share, gap, wants) then done[e[1]] = true break end
                end
            end
        end
    end
    return done[x[1]] == true
end

-- The weapon types you have: worn, and in your gear sets. nil = none known.
local function MyWeapons()
    local out, any = {}, false
    local function Add(id)
        if type(id) ~= "number" then return end
        local _, _, _, _, _, class, subclass = C_Item.GetItemInfoInstant(id)
        if class == 2 and type(subclass) == "number" then out[subclass], any = true, true end
    end
    for slot = 16, 17 do Add(Call(GetInventoryItemID, "player", slot)) end
    for _, set in ipairs(Gear.Sets()) do
        if not set.current then
            local ids = Call(C_EquipmentSet.GetItemIDs, set.id)
            if type(ids) == "table" then Add(ids[16]) Add(ids[17]) end
        end
    end
    return any and out or nil
end

local function FitsWeapon(x, weapons)
    if not x.fits or not weapons then return true end
    for subclass in pairs(weapons) do if math.floor(x.fits / 2 ^ subclass) % 2 == 1 then return true end end
    return false
end

-- A raid with one school of damage (Onyxia) needs no protection from the others, and has nothing to slay.
local function FitsPlace(x, place)
    local bit = place and SCHOOL_BIT[place.school or ""]
    if not bit then return true end
    for w in pairs(known[x[1]].use) do
        if w == "slay" or w == "slayspell" then return false end
        local school = tonumber(w:match("^absorb(%d+)$"))
        if school and math.floor(school / bit) % 2 == 0 then return false end
    end
    return true
end

-- "Any weapon stone" for a Warrior, "Any weapon oil" for a Paladin; prefix = "PREP_ANY_" or "PREP_KIND_".
function Prepare.KindName(prefix, kind)
    local wants = kind == "weapon" and WANTS[NS.playerClass]
    return L[prefix .. (wants and (wants.stone and "stone" or "oil") or kind)]
end

---------------------------------------------------------------------------------------------------------------
-- Suggested lists (Bulwark's own picks from Forever's item data). An entry with several items = the best one you can use.
---------------------------------------------------------------------------------------------------------------

local FLASK = { 13510 }                                             -- Titans
local TOUGH = { 250329, 250334, 3825, 2458 }                        -- Phalanx, Fortitude elixirs
local AGILITY = { 13452, 9187, 8949, 3390, 2457 }                   -- Mongoose, Agility elixirs
local ARCANE = { 13454, 9155, 250342, 247754 }                      -- spell power: a Paladin's threat
local ARMOR = { 13455, 4623 }                                       -- Stoneshield
local HEALTH = { 13446, 3928, 1710, 929, 858, 118 }
local MANA = { 13444, 13443, 6149, 3827, 3385, 2455 }
local PROTECTION = { fire = { 13457, 6049 } }

local SUGGEST = {
    WARRIOR = { raid = { { FLASK, 1 }, { TOUGH, 3 }, { AGILITY, 3 }, { ARMOR, 5 }, { HEALTH, 5 }, { "food", 5 }, { "weapon", 5 } },
                dungeon = { { HEALTH, 5 }, { "food", 5 }, { "weapon", 2 } } },
    -- One oil lasts for several uses, so 1 is enough
    PALADIN = { raid = { { FLASK, 1 }, { TOUGH, 3 }, { ARCANE, 3 }, { ARMOR, 5 }, { MANA, 5 }, { "food", 5 }, { "weapon", 1 } },
                dungeon = { { MANA, 5 }, { "food", 5 }, { "weapon", 1 } } },
    DRUID = { raid = { { FLASK, 1 }, { TOUGH, 3 }, { AGILITY, 3 }, { ARMOR, 5 }, { HEALTH, 5 }, { "food", 5 }, { "weapon", 5 } },
              dungeon = { { HEALTH, 5 }, { "food", 5 }, { "weapon", 2 } } },
    OTHER = { raid = { { FLASK, 1 }, { TOUGH, 3 }, { ARMOR, 5 }, { HEALTH, 5 }, { "food", 5 } },
              dungeon = { { HEALTH, 5 }, { "food", 5 } } },
}

-- The resistance set of a school: the one marked so on the Gear page.
local function ResistanceSet(school)
    for _, set in ipairs(Gear.Sets()) do
        local c = NS.char.gear.sets[set.key]
        if not set.current and not Bank:IsIgnored(set.key) and type(c) == "table" and c.purpose == "resistance"
            and (c.school or "fire") == school then return set.key end
    end
end

local function Suggested(key)
    local place, list, level = placeByKey[key], {}, PlayerLevel()
    local set = place.school and ResistanceSet(place.school)
    if set then list[1] = { set = set } end
    local function Add(what, n)
        if type(what) == "string" then list[#list + 1] = { any = what, n = n } return end
        for _, id in ipairs(what) do
            if known[id] and known[id].level <= level then list[#list + 1] = { item = id, n = n } return end
        end
    end
    local suggest = SUGGEST[NS.playerClass] or SUGGEST.OTHER
    for _, x in ipairs(place.instance and suggest.raid or suggest.dungeon) do Add(x[1], x[2]) end
    if place.school then Add(PROTECTION[place.school], 5) end
    return list
end

---------------------------------------------------------------------------------------------------------------
-- The plan and its list
---------------------------------------------------------------------------------------------------------------

function Prepare:Plan() return placeByKey[cfg().plan or ""] and cfg().plan or nil end

-- key = nil: nothing planned. Choosing a place starts afresh: "Not needed" marks are gone.
function Prepare:SetPlan(key)
    cfg().plan = placeByKey[key or ""] and key or nil
    if key then cfg().skip[key] = nil end
    cfg().visit = nil
    Changed()
end

function Prepare:IsOwn(key) return cfg().lists[key] ~= nil end
function Prepare:List(key) return cfg().lists[key] or (placeByKey[key or ""] and Suggested(key)) or {} end

local function Edit(key)
    local lists = cfg().lists
    lists[key] = lists[key] or Suggested(key)
    return lists[key]
end

function Prepare.RowKey(row)
    return row.set and "set:" .. row.set or row.any and "any:" .. row.any or "item:" .. tostring(row.item)
end

local function Find(list, rowKey)
    for i, row in ipairs(list) do if Prepare.RowKey(row) == rowKey then return i, row end end
end

function Prepare:Has(key, rowKey) return Find(self:List(key), rowKey) ~= nil end

function Prepare:Add(key, row)
    if not placeByKey[key or ""] then return false end
    local list = Edit(key)
    if Find(list, Prepare.RowKey(row)) then return false end
    list[#list + 1] = row
    Changed()
    return true
end

function Prepare:Remove(key, rowKey)
    if not placeByKey[key or ""] then return end
    local list = Edit(key)
    local i = Find(list, rowKey)
    if i then table.remove(list, i) end
    Changed()
end

function Prepare:SetAmount(key, rowKey, n)
    if not placeByKey[key or ""] then return end
    local _, row = Find(Edit(key), rowKey)
    if row and not row.set then row.n = math.max(1, math.min(200, n)) end
    Changed()
end

function Prepare:Reset(key)
    if not placeByKey[key or ""] then return end
    cfg().lists[key] = nil
    Changed()
end

local DEFAULT_N = { flask = 1, elixir = 3, potion = 5, food = 5, drink = 5, weapon = 5, extra = 2, engineer = 5, other = 5 }
function Prepare.DefaultAmount(itemID) return known[itemID] and DEFAULT_N[known[itemID].kind] or 1 end
function Prepare.DefaultAny(kind) return kind == "weapon" and NS.playerClass == "PALADIN" and 1 or DEFAULT_N[kind] end

-- "Not needed": off this plan for the next hours, the list itself stays.
function Prepare:IsSkipped(key, rowKey)
    local at = cfg().skip[key] and cfg().skip[key][rowKey]
    return type(at) == "number" and time() - at < SKIP_TIME
end

function Prepare:SetSkipped(key, rowKey, on)
    if not placeByKey[key or ""] then return end
    cfg().skip[key] = cfg().skip[key] or {}
    cfg().skip[key][rowKey] = on and time() or nil
    Changed()
end

---------------------------------------------------------------------------------------------------------------
-- What to offer (the page's Add list)
---------------------------------------------------------------------------------------------------------------

Prepare.KINDS = { "flask", "elixir", "potion", "food", "drink", "weapon", "extra", "engineer", "other" }

-- Items of a kind for this place, best first: those that make sense, and the others you could use (weaker, for another
-- role or weapon): the page finds these only by name.
function Prepare.Offer(kind, key)
    local good, rest, level, place = {}, {}, PlayerLevel(), placeByKey[key or ""]
    local weapons = kind == "weapon" and MyWeapons() or nil
    for _, x in ipairs(NS.Consumables[kind]) do
        if not x.hide and Usable(known[x[1]], level) then
            local fine = Prepare.Suits(x[1]) and not Outgrown(x, OFFER_SHARE, OFFER_GAP) and FitsWeapon(x, weapons)
                and FitsPlace(x, place)
            table.insert(fine and good or rest, { item = x[1], name = x[3] })
        end
    end
    return good, rest
end

-- What counts for "any": less strict than the offer. Last tier's food is fine, food from level 5 isn't.
local function AnyIDs(kind)
    local ids, level = {}, PlayerLevel()
    local weapons = kind == "weapon" and MyWeapons() or nil
    for _, x in ipairs(NS.Consumables[kind] or {}) do
        if x[2] <= level and Prepare.Suits(x[1]) and not Outgrown(x, COUNT_SHARE) and FitsWeapon(x, weapons) then
            ids[#ids + 1] = x[1]
        end
    end
    return ids
end

function Prepare.ItemName(id)
    return Gear.ItemName(id) or (known[id] and known[id].name) or ("#" .. tostring(id))
end

---------------------------------------------------------------------------------------------------------------
-- Where things are: with you, in the bank, and (Courier) in the mailbox and on other characters
---------------------------------------------------------------------------------------------------------------

-- The bank's contents, kept for when it's closed.
local function SaveBank()
    if not Bank.open then return end
    local items, seen = {}, false
    for bag = 6, 14 do
        for slot = 1, Call(C_Container.GetContainerNumSlots, bag) or 0 do
            seen = true
            local info = Call(C_Container.GetContainerItemInfo, bag, slot)
            if info and info.itemID then items[info.itemID] = (items[info.itemID] or 0) + (info.stackCount or 1) end
        end
    end
    if seen then cfg().bank = { at = time(), items = items } end       -- no slots: not readable yet
end

-- Units with you (worn or in the bags) and in the bank.
local function Count(id, index)
    local with, bank = 0, 0
    for _, e in ipairs(index.byID[id] or {}) do
        if e.where == "bank" then bank = bank + e.count else with = with + e.count end
    end
    if not Bank.open then
        local saved = cfg().bank
        if saved then
            bank = saved.items[id] or 0
        else                                    -- never seen it open: the client's own count
            bank = math.max(0, (Call(C_Item.GetItemCount, id, true) or 0) - (Call(C_Item.GetItemCount, id) or 0))
        end
    end
    return with, bank
end

local function Courier()
    local cf = rawget(_G, "CourierForever")
    if type(cf) == "table" and type(cf.Inventory) == "table" and cf.me and type(cf.db) == "table" then return cf end
end
function Prepare.HasCourier() return Courier() ~= nil end

-- Adds what Courier knows about one item to st: st.mail (own mailbox) and holders[name] = { name, mail, bags, bank,
-- free (can be mailed), mailAt, bagsAt, bankAt }.
local function AskCourier(cf, id, st, holders)
    local held = Call(cf.Inventory.Holdings, cf.Inventory, id)
    if type(held) ~= "table" then return end
    for name, h in pairs(held) do
        local mail, bags, bank = h.mail or 0, h.bags or 0, h.bank or 0
        local realm = cf.realm or (cf.Utils and Call(cf.Utils.Realm))
        local snap = realm and cf.db.snapshots and cf.db.snapshots[realm] and cf.db.snapshots[realm][name]
        if name == cf.me then
            st.mail = st.mail + mail
            st.mailAt = snap and snap.at
        elseif mail + bags + bank > 0 then
            local d = Call(cf.Inventory.Data, cf.Inventory, name)
            local x = holders[name] or { name = name, mail = 0, bags = 0, bank = 0, free = 0, best = 0,
                                         mailAt = snap and snap.at, bagsAt = d and d.bagsAt, bankAt = d and d.bankAt }
            holders[name] = x
            local free = mail + (h.bagsFree or 0) + (h.bankFree or 0)
            x.mail, x.bags, x.bank, x.free = x.mail + mail, x.bags + bags, x.bank + bank, x.free + free
            st.freeByID[id] = (st.freeByID[id] or 0) + free
        end
    end
end

-- Units of these items the character already ordered in Courier and that haven't arrived.
local function Ordered(cf, ids)
    local n, open = 0, type(cf.Orders) == "table" and Call(cf.Orders.Open, cf.Orders)
    if type(open) ~= "table" then return 0 end
    local want = {}
    for _, id in ipairs(ids) do want[id] = true end
    for _, o in ipairs(open) do
        if want[o.itemID] and o.requester == cf.me then n = n + (Call(cf.Orders.Remaining, cf.Orders, o) or 0) end
    end
    return n
end

local function SetStatus(st, s, index, cf)
    st.icon, st.need = s.icon, #s.pieces
    local used = {}                             -- two of the same ring: the saved bank count covers each once
    for _, p in ipairs(s.pieces) do
        if p.where == "bank" then
            st.bank = st.bank + 1
        elseif p.where ~= "missing" then
            st.have = st.have + 1
        else
            local _, bank = Count(p.itemID, index)
            local mailed = { mail = 0, freeByID = {} }
            if cf then AskCourier(cf, p.itemID, mailed, {}) end
            used[p.itemID] = (used[p.itemID] or 0) + 1
            if used[p.itemID] <= bank and not Bank.open then
                st.bank = st.bank + 1
            elseif mailed.mail > 0 then
                st.mail = st.mail + 1
            else
                st.lost[#st.lost + 1] = p
            end
        end
    end
end

-- The list of a place with where everything is, in list order:
-- { key, row, name, icon, need, have, short, bank, mail, others = { holder, ... }, free (on others, mailable), ordered,
--   with = names of what counts as with you ("any" rows), get (nowhere), lost = set pieces found nowhere, skipped, gone = the set doesn't exist any more, ignored }
-- quick = without Courier (the reminder tile only needs what's missing).
function Prepare:Status(key, quick)
    local out = {}
    local _, byKey, index = Bank:Read()
    local cf = not quick and Courier() or nil
    for _, row in ipairs(self:List(key)) do
        local st = { key = Prepare.RowKey(row), row = row, need = row.n or 1, have = 0, bank = 0, mail = 0, free = 0,
                     ordered = 0, get = 0, others = {}, lost = {}, with = {}, freeByID = {} }
        st.skipped = self:IsSkipped(key, st.key)
        if row.set then
            st.name = row.set
            local s = byKey[row.set]
            if s then
                SetStatus(st, s, index, cf)
            else
                st.need, st.ignored = 0, Bank:IsIgnored(row.set)
                st.gone = not st.ignored
            end
            st.get = #st.lost
        else
            st.ids = row.any and AnyIDs(row.any) or { row.item }
            st.name = row.any and Prepare.KindName("PREP_ANY_", row.any) or Prepare.ItemName(row.item)
            st.icon = row.any and NS.AuditData.ICONS[row.any == "food" and "WELL_FED" or "WEAPON_BUFF"]
                or Call(C_Item.GetItemIconByID, row.item)
            local holders = {}
            for _, id in ipairs(st.ids) do
                local with, bank = Count(id, index)
                st.have, st.bank = st.have + with, st.bank + bank
                if row.any and with > 0 then st.with[#st.with + 1] = Prepare.ItemName(id) end
                if cf then AskCourier(cf, id, st, holders) end
            end
            for _, h in pairs(holders) do
                st.others[#st.others + 1] = h
                st.free = st.free + h.free
            end
            table.sort(st.others, function(a, b)
                if a.free ~= b.free then return a.free > b.free end
                return a.name < b.name
            end)
            if cf then st.ordered = Ordered(cf, st.ids) end
            st.get = math.max(0, st.need - st.have - st.bank - st.mail - st.free)
        end
        st.short = math.max(0, st.need - st.have)
        out[#out + 1] = st
    end
    return out
end

-- Still to be dealt with: something is short, and it counts.
function Prepare.IsOpen(st) return (st.short > 0 or st.gone == true) and not st.skipped and not st.ignored end

local function Age(at)
    if type(at) ~= "number" then return L["PREP_AGE_UNKNOWN"] end
    local s = math.max(0, time() - at)
    if s < 3600 then return L["PREP_AGE_NOW"] end
    if s < 86400 then return string.format(L["PREP_AGE_HOURS"], math.floor(s / 3600)) end
    return string.format(L["PREP_AGE_DAYS"], math.floor(s / 86400))
end

-- One line per place: { text, age, bound }.
function Prepare.Places(st)
    local out = {}
    local function Add(n, text, at, ...)
        if n > 0 then out[#out + 1] = { text = string.format(L[text], n, ...), age = at and Age(at) } end
    end
    Add(st.bank, "PREP_IN_BANK", not Bank.open and cfg().bank and cfg().bank.at or nil)
    Add(st.mail, "PREP_IN_MAIL", st.mailAt)
    for _, h in ipairs(st.others) do
        if h.free > 0 then
            Add(h.mail, "PREP_THEIR_MAIL", h.mailAt or 0, h.name)
            Add(h.bank, "PREP_THEIR_BANK", h.bankAt or 0, h.name)
            Add(h.bags, "PREP_THEIR_BAGS", h.bagsAt or 0, h.name)
        else
            Add(h.bags + h.bank, "PREP_THEIR_BOUND", nil, h.name)
        end
    end
    return out
end

-- "With you", for an "any" row with what that is: "With you: Savory Turtle Stew, Spider Sausage"
function Prepare.With(st)
    if #st.with == 0 then return L["PREP_WITH"] end
    return string.format(L["PREP_WITH_ITEMS"], table.concat(st.with, ", "))
end

-- "1 in your bank, 3 in Kaelen's mailbox, 1 still to get"
function Prepare.Where(st)
    if st.gone then return L["PREP_SET_GONE"] end
    if st.ignored then return L["PREP_SET_IGNORED"] end
    local parts = {}
    for i, p in ipairs(Prepare.Places(st)) do
        if i > 3 then parts[#parts + 1] = L["PREP_MORE_PLACES"] break end
        parts[#parts + 1] = p.text
    end
    if #st.lost > 0 then
        parts[#parts + 1] = string.format(L["PREP_LOST"], #st.lost)
    elseif st.get > 0 then
        parts[#parts + 1] = string.format(L["PREP_TO_GET"], st.get)
    end
    return table.concat(parts, ", ")
end

---------------------------------------------------------------------------------------------------------------
-- Courier orders: what other characters have, sent by them the next time they're at a mailbox
---------------------------------------------------------------------------------------------------------------

-- Units an order would ask for (0 = nothing to order).
function Prepare.CanOrder(st)
    local cf = Courier()
    if not cf or st.row.set or type(cf.Orders) ~= "table" or type(cf.Orders.Add) ~= "function" then return 0 end
    return math.max(0, math.min(st.short - st.bank - st.mail - st.ordered, st.free - st.ordered))
end

function Prepare:Order(st)
    local cf, n = Courier(), Prepare.CanOrder(st)
    if n <= 0 then return false end
    local id, most = nil, 0                     -- "any": the item the others have most of
    for _, x in ipairs(st.ids) do if (st.freeByID[x] or 0) > most then id, most = x, st.freeByID[x] end end
    if not id then return false end
    n = math.min(n, most)
    local info = Call(cf.Inventory.ItemInfo, cf.Inventory, id) or {}
    local name = info.n or Prepare.ItemName(id)
    if not Call(cf.Orders.Add, cf.Orders, { itemID = id, name = name, icon = info.i, link = info.l, quality = info.q }, n) then
        NS:Print(L["PREP_ORDER_FAILED"])
        return false
    end
    NS:Print(L["PREP_ORDER_DONE"], n, name)
    Changed()
    return true
end

---------------------------------------------------------------------------------------------------------------
-- At the bank
---------------------------------------------------------------------------------------------------------------

-- Open rows of the plan: those the bank can help with, and the others.
function Prepare:BankRows()
    local here, elsewhere = {}, {}
    local plan = self:Plan()
    if not plan or not Bank.open or not NS:IsAreaRunning("utilities") then return here, elsewhere end
    for _, st in ipairs(self:Status(plan)) do
        if Prepare.IsOpen(st) then table.insert(st.bank > 0 and here or elsewhere, st) end
    end
    return here, elsewhere
end

-- Takes out one row, or all of them (rowKey = nil).
function Prepare:TakeOut(rowKey)
    local sets, items = {}, {}
    for _, st in ipairs((self:BankRows())) do
        if not rowKey or st.key == rowKey then
            if st.row.set then
                sets[#sets + 1] = st.row.set
            else
                items[#items + 1] = { key = st.key, name = st.name, ids = st.ids, target = st.need }
            end
        end
    end
    if #sets + #items == 0 then return false end
    return Bank:TakePlan(sets, items)
end

---------------------------------------------------------------------------------------------------------------
-- Reminder: an Audit tile in the raid or dungeon you planned for (Scanner.GearWarnings)
---------------------------------------------------------------------------------------------------------------

-- Map ID when you're in the planned place, else nil.
local function Here(plan)
    local place = placeByKey[plan or ""]
    if not place then return nil end
    local ok, kind, instance = pcall(function() return select(2, GetInstanceInfo()), (select(8, GetInstanceInfo())) end)
    if not ok or type(instance) ~= "number" then return nil end
    if place.instance then return instance == place.instance and instance or nil end
    return kind == "party" and instance or nil
end

-- What didn't come along, as text, or nil. Judged once, on the way in: what you use up during the run is no reason to
-- nag. Something you fetch after all drops out for good. Out and back within an hour (a corpse run) = the same run.
local cache = {}
function Prepare:Reminder()
    if not NS:IsAreaRunning("utilities") then return nil end
    local plan = self:Plan()
    local instance = Here(plan)
    if not instance then return nil end
    local v, now = cfg().visit, time()
    local fresh = not v or v.plan ~= plan or v.instance ~= instance or now - v.seen > VISIT_TIME
    if fresh and (Call(C_Container.GetContainerNumSlots, 0) or 0) == 0 then return nil end     -- bags not readable yet
    if not fresh then
        v.seen = now
        if next(v.missing) == nil then return nil end
        if cache.at and GetTime() - cache.at < 2 then return cache.text end
    end
    local parts, still = {}, {}
    for _, st in ipairs(self:Status(plan, true)) do
        if Prepare.IsOpen(st) and not st.gone and (fresh or v.missing[st.key]) then
            still[st.key] = true
            parts[#parts + 1] = string.format(L["PREP_REMIND_ROW"], st.name, st.have, st.need)
        end
    end
    cfg().visit = { plan = plan, instance = instance, seen = now, missing = still }
    cache.at = GetTime()
    cache.text = #parts > 0 and string.format(L["GEAR_PREPARE_DETAIL"], Prepare.PlaceName(plan), table.concat(parts, ", ")) or nil
    return cache.text
end

-- Click on the tile: enough for this run.
function Prepare:Dismiss()
    if cfg().visit then cfg().visit.missing = {} end
    cache.at = nil
    NS.AuditScanner:Queue()
end

NS:On("PREPARE_CHANGED", function()
    cache.at = nil
    NS.AuditScanner:Queue()
end)
NS:On("GEAR_BANK_CHANGED", SaveBank)

-- Every change while the bank is open: once it closes, its contents can't be read any more.
local events = CreateFrame("Frame")
function Prepare:OnEnable()
    for _, e in ipairs({ "BAG_UPDATE_DELAYED", "PLAYERBANKSLOTS_CHANGED" }) do pcall(events.RegisterEvent, events, e) end
    events:SetScript("OnEvent", SaveBank)
end

function Prepare:OnDisable() events:UnregisterAllEvents() end

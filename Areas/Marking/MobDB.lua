local ADDON_NAME, NS = ...
local MK = NS.Marking

-- The learned-mob database: per zone, one entry per mob name (readable in the open world, learned in instances: Learn.lua).
-- entry = { type = "TANK"|"CC"|"IGNORE" (which kind of mark it prefers; IGNORE = no mark), prio = 1-9 or nil = auto (the
-- rules decide each time, so better rules reach old entries), icon = 1-8 or nil, class = CC class or nil, levels = { lo, hi } seen }
local MobDB = MK:RegisterModule("MobDB")
local L, Rules = MK.L, MK.Rules

MobDB.TYPES = { "TANK", "CC", "IGNORE" }
MobDB.CC_CLASSES = { "MAGE", "ROGUE", "WARLOCK", "HUNTER", "PRIEST", "DRUID" }

local function NextIn(list, current)
    for i, v in ipairs(list) do
        if v == current then return list[i + 1] end
    end
    return list[1]
end

function MobDB.ModelName(model)
    if not model then return nil end
    return (MK.ModelNames and MK.ModelNames[model]) or ("model " .. model)
end

-- What a mob without a known name looks like: "elite worm melee", or "lvl 14 elite caster" without a model.
function MobDB.DescribeLook(rec)
    local role = L["ROLE_" .. Rules.RoleFromPower(rec.power)]
    local body = MobDB.ModelName(rec.model)
    if body then return string.format("%s %s %s", rec.tier or "?", body, role) end
    local lvl = (not rec.level or rec.level == -1) and "??" or tostring(rec.level)
    return string.format("lvl %s %s %s", lvl, rec.tier or "?", role)
end

-- Levels a mob has been seen at: "13-15", "14" or nil
function MobDB.LevelText(entry)
    local lv = entry and entry.levels
    if not lv or not lv[1] then return nil end
    if lv[1] == lv[2] then return tostring(lv[1]) end
    return lv[1] .. "-" .. lv[2]
end

function MobDB.NoteLevel(entry, level)
    if not entry or type(level) ~= "number" or level <= 0 then return end
    local lv = entry.levels
    if not lv then
        entry.levels = { level, level }
    elseif level < lv[1] then
        lv[1] = level
    elseif level > lv[2] then
        lv[2] = level
    end
end

-- Zones that have entries, sorted, plus `include` (the current zone) even if empty.
function MobDB:Zones(include)
    local list, seen = {}, {}
    for zone, data in pairs(MK.db.mobs) do
        if next(data.names) then
            table.insert(list, zone)
            seen[zone] = true
        end
    end
    if include and include ~= "" and not seen[include] then table.insert(list, include) end
    table.sort(list)
    return list
end

-- The instance map a zone's entries belong to: remembered while you're there (so the window can look up mobs of other zones
-- too), else by the instance's name.
local function ZoneInstance(zone, data)
    if data and data.instanceID then return data.instanceID end
    for id, name in pairs(MK.MobAbilityInstances or {}) do
        if name == zone then return id end
    end
    return nil
end

function MobDB.RememberInstance()
    local id, data = MK.Plates.instanceID, MK.db and MK.db.mobs[MK.Plates.zone]
    -- Forever dungeons have no body data, only abilities: they count too (Blackmaw Hold's zone is called "The Cave", so the
    -- name can't tell).
    local known = id and (MK.InstanceMobs[id] or (MK.MobAbilityInstances and MK.MobAbilityInstances[id]))
    if data and known then data.instanceID = id end
end

-- Entries of a zone as rows { key = name, entry, label }, A-Z.
function MobDB:Entries(zone)
    local data = MK.db.mobs[zone]
    local rows = {}
    for name, entry in pairs(data and data.names or {}) do
        table.insert(rows, { key = name, entry = entry, label = name })
    end
    table.sort(rows, function(a, b) return a.key < b.key end)
    return rows
end

-- The priority the rules give a mob by its name (for the window; the planner uses the mob itself), or nil when the data
-- doesn't know its role or rank.
local RANK_TIER = { [0] = "normal", [1] = "elite", [2] = "rareelite", [3] = "elite", [4] = "rare" }
local CASTER_CLASS = { [2] = true, [8] = true }
function MobDB.AutoPrio(zone, name)
    local id = ZoneInstance(zone, MK.db.mobs[zone])
    if not id then return nil end
    local facts = MK.Plates.FactsByName(id, name)
    if facts and facts.boss then return Rules.RoleTierPrio("MELEE", "boss") end
    local ability, _, where = MK.Abilities.Find(name, id)
    if where ~= id then ability = nil end
    local known = ability and (ability.cls or 0) > 0     -- class 0 (mobs new in Forever): the rank is a placeholder too
    local row = MK.Learn.DataByName(id, name)[1]
    local power
    if row then
        power = Rules.RoleFromPower(row.power)
    elseif known then
        power = CASTER_CLASS[ability.cls] and "CASTER" or "MELEE"
    end
    local tier = known and RANK_TIER[ability.rank]
    if not tier then
        for _, m in ipairs(MK.InstancePacks and MK.InstancePacks[id] or {}) do
            if m[1] == name then tier = m[3] == 1 and "elite" or "normal"; break end
        end
    end
    if not power or not tier then return nil end
    return Rules.RoleTierPrio(MK.Abilities.Role(name, id, power), tier)
end

-- Did you change anything on this entry?
function MobDB.IsTuned(entry)
    return entry.type ~= "TANK" or entry.prio ~= nil or entry.icon ~= nil or entry.class ~= nil
end

local function Changed()
    MK:Fire("MOBDB_CHANGED")
    if MK.Plates then MK.Plates.Changed() end
end

-- A mob's real name: readable (open world) or learned from the game (Learn.lua). Not one heard while drunk.
local function RealName(rec)
    return rec.name or (not rec.learnedUnsure and rec.learnedName) or nil
end

-- Save an entry for a unit, by its real name. Without `entry`: adds it on auto, an existing one stays as it is.
-- Returns the stored entry and the name; nil if the unit isn't an attackable mob (or the zone isn't known yet);
-- nil, nil, true if its name isn't known yet.
function MobDB:Learn(unit, entry)
    if MK.Plates.zone == "" then return nil end
    local ok, canAttack = pcall(UnitCanAttack, "player", unit)
    if not UnitExists(unit) or not ok or MK.Utils.IsSecret(canAttack) or canAttack ~= true then return nil end
    local rec = MK.Plates:RecordFor(unit) or MK.Plates:Read(unit, {})
    local name = RealName(rec)
    if not name then return nil, nil, true end
    local zone = MK:GetZoneMobs(MK.Plates.zone)
    MobDB.RememberInstance()
    entry = entry or zone.names[name] or { type = "TANK" }
    entry.levels = entry.levels or (zone.names[name] and zone.names[name].levels)
    zone.names[name] = entry
    MobDB.NoteLevel(entry, rec.level)
    Changed()
    return entry, name
end

-- =========================================================================
-- Real names in instances (Learn.lua: the %t echo when you target a mob, the damage meter after a pull) fill the list as you
-- go, on auto: marking doesn't change until you change an entry. Existing entries are never changed.
-- =========================================================================

-- The client's placeholder for a name it couldn't resolve (Maraudon had an "Unknown" mob, 2026-11-27): never a mob.
function MobDB.IsUnknownName(name)
    return name == "Unknown" or (UNKNOWNOBJECT ~= nil and name == UNKNOWNOBJECT) or (UNKNOWN ~= nil and name == UNKNOWN)
end

-- Returns the new entry, or nil if nothing was added. level: seen on the mob, or nil.
function MobDB:AdoptName(name, level)
    if type(name) ~= "string" or name == "" or MobDB.IsUnknownName(name) or not MK.Plates.inInstance
        or MK.Plates.zone == "" then return nil end
    local zone = MK:GetZoneMobs(MK.Plates.zone)
    if zone.names[name] then
        MobDB.NoteLevel(zone.names[name], level)
        return nil
    end
    if not MK:Get("record") then return nil end
    local entry = { type = "TANK" }
    zone.names[name] = entry
    MobDB.NoteLevel(entry, level)
    MobDB.RememberInstance()
    MK:Print(L["RECORDED"], name)
    MK:Fire("MOBDB_CHANGED")   -- the plan doesn't change: the entry is on auto
    return entry
end

local function OnLearned(rec)
    if rec and rec.learnedName and not rec.learnedUnsure then MobDB:AdoptName(rec.learnedName, rec.level) end
end

-- One time (2026-12-26): names learned from a whisper the client slurred (Learn.Sober; new ones aren't saved any more).
-- With the clean name saved too, the slurred entry goes; else it takes the clean name. Without " ...hic!" it's only a slur if
-- the data doesn't know it and a saved name in the zone is it with fewer sh.
-- Returns { [zone] = { [slurred name] = its entry } } and the slurred names, A-Z.
function MobDB.DropSlurred(mobs)
    local Learn = MK.Learn
    local dropped, list = {}, {}
    for zone, data in pairs(mobs) do
        local names, clean, id = data.names or {}, {}, ZoneInstance(zone, data)
        for name in pairs(names) do
            local stripped, hic = Learn.StripHic(name)
            local others = {}
            for other in pairs(names) do
                local _, otherHic = Learn.StripHic(other)
                if not otherHic and #other < #stripped then others[other] = true end
            end
            if hic then
                clean[name] = names[stripped] and stripped or (Learn.Sober(name, id, others))
            elseif not Learn.IsDataName(id, name) then
                for other in pairs(others) do
                    if Learn.SlurKey(other) == Learn.SlurKey(name) then clean[name] = other end
                end
            end
        end
        for name, to in pairs(clean) do
            dropped[zone] = dropped[zone] or {}
            dropped[zone][name] = names[name]
            names[to] = names[to] or names[name]
            names[name] = nil
            table.insert(list, name)
        end
    end
    table.sort(list)
    return dropped, list
end

local function DropSlurredOnce()
    if MK.db.slurredDropped then return end
    local dropped, list = MobDB.DropSlurred(MK.db.mobs)
    MK.db.slurredDropped = dropped  -- the entries, in case one was a real name
    if #list == 0 then return end
    C_Timer.After(6, function() MK:Print(L["SLURRED_DROPPED"], #list, table.concat(list, ", ")) end)
end

-- One time (2026-12-27, user's decision): entries by body are gone (what's known about each mob replaced them), and every
-- priority goes to auto: they were copies of the rules of the day they were saved, which then beat better rules
-- (Anvilrage Officer, a healer: 5 saved, 1 by the rules). Fixed icons go too; Ignore, CC and its class can only be yours and stay.
-- Returns the number of body entries removed and of names put on auto.
function MobDB.ResetToAuto(mobs)
    local bodies, names = 0, 0
    for zone, data in pairs(mobs) do
        for _ in pairs(data.sigs or {}) do bodies = bodies + 1 end
        data.sigs, data.names = nil, data.names or {}
        for name, entry in pairs(data.names) do
            local kept = (entry.type == "IGNORE" or entry.type == "CC") and entry.type or "TANK"
            data.names[name] = { type = kept, class = kept == "CC" and entry.class or nil, levels = entry.levels }
            names = names + 1
        end
        if not next(data.names) then mobs[zone] = nil end
    end
    return bodies, names
end

local function ResetToAutoOnce()
    if MK.db.autoPrio then return end
    MK.db.autoPrio = true
    MK.db.bossPrioRaised, MK.db.bossPrioRound, MK.db.rolePrioRaised = nil, nil, nil   -- earlier one-time raises, no longer needed
    local bodies, names = MobDB.ResetToAuto(MK.db.mobs)
    if bodies + names == 0 then return end
    C_Timer.After(6, function() MK:Print(L["AUTO_RESET"], names, bodies) end)
end

function MobDB:OnInitialize()
    MK.db.mobs[""] = nil     -- mobs saved while the zone name was empty (until 2026-12-26); never belonged anywhere
    DropSlurredOnce()
    ResetToAutoOnce()
    MK:On("MOB_LEARNED", OnLearned)
end

-- Forget the entry of a unit. Returns its name, or nil if there's none (or the name isn't known yet).
function MobDB:ForgetUnit(unit)
    if not UnitExists(unit) then return nil end
    local name = RealName(MK.Plates:RecordFor(unit) or MK.Plates:Read(unit, {}))
    local zone = MK:GetZoneMobs(MK.Plates.zone)
    if not name or not zone.names[name] then return nil end
    zone.names[name] = nil
    Changed()
    return name
end

-- =========================================================================
-- Editing one entry (mob database window)
-- =========================================================================
function MobDB:CycleType(entry)
    entry.type = NextIn(MobDB.TYPES, entry.type) or "TANK"
    Changed()
end

-- 1-9, or nil = auto.
function MobDB:SetPrio(entry, prio)
    entry.prio = prio
    Changed()
end

-- From the dropdowns: icon 1-8 or nil (auto); class from CC_CLASSES or nil (any).
function MobDB:SetIcon(entry, icon)
    entry.icon = icon
    Changed()
end

function MobDB:SetClass(entry, class)
    entry.class = class
    Changed()
end

function MobDB:ClearIcon(entry)
    entry.icon = nil
    Changed()
end

function MobDB:Delete(zone, name)
    local data = MK.db.mobs[zone]
    if not data then return end
    data.names[name] = nil
    Changed()
end

-- The label shown in plans and overlays for a plate record: its name (readable, learned, or the only one its body can have
-- here), the name its pack suggests, or what it looks like.
function MobDB:Label(rec)
    local guess = rec.guess and rec.guess.name     -- recognised by its pack: said as a guess
    return MK.Learn.NameOf(rec) or (guess and string.format(L["LABEL_LIKELY"], guess)) or MobDB.DescribeLook(rec)
end

local ADDON_NAME, NS = ...
local MK = NS.Marking

-- The mob database: per dungeon, one entry per mob name, learned as you go (Learn.lua).
-- entry = { choice = "FIRST" | "LAST" | "CC" | "IGNORE", or nil = auto (the rules decide each time, so better rules reach old
-- entries), levels = { lo, hi } seen, bodies = bodies the data lacks (NoteBody) }. One choice per mob (user, 2026-12-27): it was a priority 1-9, a type, an icon and a class.
local MobDB = MK:RegisterModule("MobDB")
local L, Rules = MK.L, MK.Rules

MobDB.CHOICES = { "FIRST", "LAST", "CC", "IGNORE" }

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

-- A zone nobody can place counts as a dungeon.
function MobDB.IsRaid(zone)
    local id = ZoneInstance(zone, MK.db.mobs[zone])
    return id ~= nil and MK.RaidInstances[id] == true
end

function MobDB.RememberInstance()
    local id, data = MK.Plates.instanceID, MK.db and MK.db.mobs[MK.Plates.zone]
    -- Forever dungeons have no body data, only abilities: they count too (Blackmaw Hold's zone is called "The Cave", so the
    -- name can't tell).
    local known = id and (MK.InstanceMobs[id] or (MK.MobAbilityInstances and MK.MobAbilityInstances[id]))
    if data and known then data.instanceID = id end
end

-- Moves what was saved for this instance under other names to `to` (Plates.RefreshZone): zones with its map ID, and `area`,
-- the zone text there, if it has no ID yet. A mob in both keeps the choice under `to`, else gets the other one.
function MobDB.MoveToInstance(to, instanceID, area)
    local all, moved = MK.db.mobs, nil
    for zone, data in pairs(all) do
        if zone ~= to and (data.instanceID == instanceID or (zone == area and not data.instanceID)) then
            moved = moved or {}
            moved[#moved + 1] = zone
        end
    end
    for _, zone in ipairs(moved or {}) do
        local target = MK:GetZoneMobs(to)
        for name, entry in pairs(all[zone].names or {}) do
            local kept = target.names[name]
            if kept then
                kept.choice = kept.choice or entry.choice
                for _, level in ipairs(entry.levels or {}) do MobDB.NoteLevel(kept, level) end
                if entry.bodies then
                    kept.bodies = kept.bodies or {}
                    for model, power in pairs(entry.bodies) do kept.bodies[model] = kept.bodies[model] or power end
                end
            else
                target.names[name] = entry
            end
        end
        target.instanceID = instanceID
        all[zone] = nil
    end
    if moved then MK:Fire("MOBDB_CHANGED") end
end

-- Does a mob's name contain the text typed in a search field? Upper or lower case, plain text; blank = every mob.
function MobDB.NameMatches(name, search)
    search = strtrim(search or ""):lower()
    return search == "" or name:lower():find(search, 1, true) ~= nil
end

-- Entries of a zone as rows { key = name, entry, label }, A-Z.
-- search: only the names that match (MobDB.NameMatches).
function MobDB:Entries(zone, search)
    local data = MK.db.mobs[zone]
    local rows = {}
    for name, entry in pairs(data and data.names or {}) do
        if MobDB.NameMatches(name, search) then
            table.insert(rows, { key = name, entry = entry, label = name })
        end
    end
    table.sort(rows, function(a, b) return a.key < b.key end)
    return rows
end

-- Is it a boss by its name? Auto kills those after their adds (the window says so).
function MobDB.IsBoss(zone, name)
    local id = ZoneInstance(zone, MK.db.mobs[zone])
    local facts = id and MK.Plates.FactsByName(id, name)
    return facts and facts.boss or false
end

local function Changed()
    MK:Fire("MOBDB_CHANGED")
    if MK.Plates then MK.Plates.Changed() end
end

-- =========================================================================
-- Real names in instances (Learn.lua: the %t echo when you target a mob, the damage meter after a pull) fill the list as you
-- go, on auto: marking doesn't change until you change an entry. Existing entries are never changed.
-- =========================================================================

-- The client's placeholder for a name it couldn't resolve (Maraudon had an "Unknown" mob, 2026-11-27): never a mob.
function MobDB.IsUnknownName(name)
    return name == "Unknown" or (UNKNOWNOBJECT ~= nil and name == UNKNOWNOBJECT) or (UNKNOWN ~= nil and name == UNKNOWN)
end

-- Only there once another mob summons it in a fight (Scorching Totem), so there's nothing to plan (user, 2026-12-27).
function MobDB.IsSummon(instanceID, name)
    local list = MK.SummonedMobs and MK.SummonedMobs[instanceID]
    return list and list[name] or false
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
    if not MK:Get("record") or MobDB.IsSummon(MK.Plates.instanceID, name) then return nil end
    local entry = {}
    zone.names[name] = entry
    MobDB.NoteLevel(entry, level)
    MobDB.RememberInstance()
    MK:Print(L["RECORDED"], name)
    MK:Fire("MOBDB_CHANGED")   -- the plan doesn't change: the entry is on auto
    return entry
end

-- =========================================================================
-- Bodies learned in play. The data lacks the body of some mobs (the client's creature cache never had Ravasaur Juvenile), so
-- their plates stay unknown until each one is targeted. Once a mob's name and body are both known, its entry keeps the body:
-- entry.bodies = { [model] = "R" | "M" (power) }, and it joins Data/InstanceMobs.lua in memory as a row with flag L, so plates
-- like it are recognised from then on. Only what the data doesn't have; never enough alone to be sure of a name.
-- =========================================================================
local BODY_POWER = { RAGE = "R", MANA = "M" }

-- The shipped row of a name: with this body, power and level, or (no model) any.
local function DataRow(instanceID, name, model, power, level)
    for m, variants in pairs(MK.InstanceMobs[instanceID] or {}) do
        if not model or m == model then
            for _, v in ipairs(variants) do
                local row = Rules.ParseVariant(v)
                if row and not row.learned and row.name == name
                    and (not model or (row.p == power and row.lo <= level and row.hi >= level)) then return row end
            end
        end
    end
    return nil
end

local function DropBodies(instanceID, name, model)
    for m, variants in pairs(MK.InstanceMobs[instanceID] or {}) do
        if not model or m == model then
            for i = #variants, 1, -1 do
                local row = Rules.ParseVariant(variants[i])
                if row and row.learned and row.name == name then table.remove(variants, i) end
            end
            if #variants == 0 then MK.InstanceMobs[instanceID][m] = nil end
        end
    end
end

-- Levels: one more either way than seen, as for the logged mobs in the data. Raids and dungeons without body data: only saved.
local function UseBody(instanceID, name, entry, model)
    local mobs, lv = MK.InstanceMobs[instanceID], entry.levels
    if not mobs or not lv then return end
    DropBodies(instanceID, name, model)
    local like, facts = DataRow(instanceID, name), MK.Plates.FactsByName(instanceID, name)
    mobs[model] = mobs[model] or {}
    table.insert(mobs[model], string.format("%s;%s;%d;%d;%s;%s;%s", like and like.t or "?", entry.bodies[model],
        math.max(1, lv[1] - 1), lv[2] + 1, like and like.immune or "", (facts and facts.boss) and "BL" or "L", name))
end

-- rec: a plate whose name or body just became known.
function MobDB:NoteBody(rec)
    local id, power = MK.Plates.instanceID, BODY_POWER[rec.power or ""]
    if not (rec.model and power and rec.learnedName and rec.learnedCalm) or rec.learnedUnsure or not id
        or not MK.Plates.inInstance or type(rec.level) ~= "number" or rec.level <= 0 then return end
    local zone = MK.db.mobs[MK.Plates.zone]
    local entry = zone and zone.names[rec.learnedName]
    if not entry or not entry.levels or DataRow(id, rec.learnedName, rec.model, power, rec.level) then return end
    local new = not (entry.bodies and entry.bodies[rec.model])
    entry.bodies = entry.bodies or {}
    entry.bodies[rec.model] = power
    UseBody(id, rec.learnedName, entry, rec.model)
    if new then MK:Debug("learn: body %d is %s", rec.model, rec.learnedName) end
    MK.Packs.Forget()
    for _, other in pairs(MK.Plates.records) do
        if other.model == rec.model then MK.Plates.Identify(other) end
    end
    MK.Plates.Changed()
end

local function UseSavedBodies()
    for zone, data in pairs(MK.db.mobs) do
        local id = ZoneInstance(zone, data)
        for name, entry in pairs(id and data.names or {}) do
            for model, power in pairs(entry.bodies or {}) do
                -- A newer version's data may have it by now.
                local lv = entry.levels
                if lv and DataRow(id, name, model, power, lv[1]) and DataRow(id, name, model, power, lv[2]) then
                    entry.bodies[model] = nil
                else
                    UseBody(id, name, entry, model)
                end
            end
            if entry.bodies and not next(entry.bodies) then entry.bodies = nil end
        end
    end
end

local function OnLearned(rec)
    if not rec or not rec.learnedName or rec.learnedUnsure then return end
    MobDB:AdoptName(rec.learnedName, rec.level)
    MobDB:NoteBody(rec)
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
-- (Anvilrage Officer, a healer: 5 saved, 1 by the rules). Fixed icons go too; Ignore and CC can only be yours and stay.
-- Returns the number of body entries removed and of names put on auto.
function MobDB.ResetToAuto(mobs)
    local bodies, names = 0, 0
    for zone, data in pairs(mobs) do
        for _ in pairs(data.sigs or {}) do bodies = bodies + 1 end
        data.sigs, data.names = nil, data.names or {}
        for name, entry in pairs(data.names) do
            local kept = (entry.type == "IGNORE" or entry.type == "CC") and entry.type or nil
            data.names[name] = { choice = kept, levels = entry.levels }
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

-- Entries from before the one choice (2026-12-27): 1-4 was before the mobs on auto, 6-9 after them, 5 the same as auto.
-- A fixed icon and a CC class have no equivalent.
function MobDB.ToChoices(mobs)
    for _, data in pairs(mobs) do
        for name, entry in pairs(data.names or {}) do
            if entry.type or entry.prio or entry.icon or entry.class then
                local prio, choice = tonumber(entry.prio) or 5, entry.choice
                if entry.type == "IGNORE" or entry.type == "CC" then
                    choice = entry.type
                elseif prio ~= 5 then
                    choice = prio < 5 and "FIRST" or "LAST"
                end
                data.names[name] = { choice = choice, levels = entry.levels }
            end
        end
    end
end

-- Summons saved before they were left out (and any the data adds later). One you made a choice for stays. Returns the names, A-Z.
function MobDB.DropSummons(mobs)
    local list = {}
    for zone, data in pairs(mobs) do
        local id = ZoneInstance(zone, data)
        for name, entry in pairs(data.names or {}) do
            if not entry.choice and MobDB.IsSummon(id, name) then
                data.names[name] = nil
                table.insert(list, name)
            end
        end
    end
    table.sort(list)
    return list
end

function MobDB:OnInitialize()
    MK.db.mobs[""] = nil     -- mobs saved while the zone name was empty (until 2026-12-26); never belonged anywhere
    DropSlurredOnce()
    ResetToAutoOnce()
    MobDB.ToChoices(MK.db.mobs)
    local summons = MobDB.DropSummons(MK.db.mobs)
    if #summons > 0 then
        C_Timer.After(6, function() MK:Print(L["SUMMONS_DROPPED"], #summons, table.concat(summons, ", ")) end)
    end
    UseSavedBodies()
    MK:On("MOB_LEARNED", OnLearned)
end

-- =========================================================================
-- Editing one entry (Mobs page)
-- =========================================================================
-- One of MobDB.CHOICES, or nil = auto.
function MobDB:SetChoice(entry, choice)
    entry.choice = choice
    Changed()
end

function MobDB:Delete(zone, name)
    local data = MK.db.mobs[zone]
    if not data then return end
    data.names[name] = nil
    local id = ZoneInstance(zone, data)
    if id then DropBodies(id, name); MK.Packs.Forget() end
    Changed()
end

-- The label shown in plans and overlays for a plate record: its name (readable, learned, or the only one its body can have
-- here), the name its pack suggests, or what it looks like.
function MobDB:Label(rec)
    local guess = rec.guess and rec.guess.name     -- recognised by its pack: said as a guess
    return MK.Learn.NameOf(rec) or (guess and string.format(L["LABEL_LIKELY"], guess)) or MobDB.DescribeLook(rec)
end

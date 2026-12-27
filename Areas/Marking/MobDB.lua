local ADDON_NAME, NS = ...
local MK = NS.Marking

-- The learned-mob database: per zone, entries by name (open world) or by signature (instances, where names are
-- secret). entry = { type = "TANK"|"CC"|"IGNORE" (which kind of mark it prefers; IGNORE = no mark), prio = 1-9, icon = 1-8 or nil, class = CC class or nil,
-- note = player-given label for a signature }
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

-- "14|elite|MANA" or "14|elite|MANA|126239" -> level, tier, power, model file ID
-- Signature forms (Rules.Signature): "elite|RAGE|126512" (model, level-free), "14|elite|RAGE" (no model) and the
-- short-lived "14|elite|RAGE|126512" (model + level, migrated at load). Returns level (nil for model sigs), tier, power, model.
function MobDB.ParseSig(sig)
    local parts = { strsplit("|", sig or "") }
    if tonumber(parts[1]) then
        return tonumber(parts[1]), parts[2], parts[3], tonumber(parts[4])
    end
    return nil, parts[1], parts[2], tonumber(parts[3])
end

function MobDB.ModelName(model)
    if not model then return nil end
    return (MK.ModelNames and MK.ModelNames[model]) or ("model " .. model)
end

-- Readable label for a signature: "elite worm melee", or "lvl 14 elite caster" without a model
function MobDB.DescribeSig(sig)
    local level, tier, power, model = MobDB.ParseSig(sig)
    local role = L["ROLE_" .. Rules.RoleFromPower(power)]
    local body = MobDB.ModelName(model)
    if body then
        return string.format("%s %s %s", tier or "?", body, role)
    end
    local lvl = (not level or level == -1) and "??" or tostring(level)
    return string.format("lvl %s %s %s", lvl, tier or "?", role)
end

-- Levels a model entry has been seen at: "13-15", "14" or nil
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
        if next(data.names) or next(data.sigs) then
            table.insert(list, zone)
            seen[zone] = true
        end
    end
    if include and include ~= "" and not seen[include] then table.insert(list, include) end
    table.sort(list)
    return list
end

-- The instance map of a zone (keys Data/InstanceMobs.lua): remembered while you're there, so the window can name
-- entries of other zones too.
function MobDB.InstanceOf(zone)
    local data = MK.db.mobs[zone]
    if data and data.instanceID then return data.instanceID end
    if zone == MK.Plates.zone then return MK.Plates.instanceID end
    return nil
end

function MobDB.RememberInstance()
    local id, data = MK.Plates.instanceID, MK.db and MK.db.mobs[MK.Plates.zone]
    -- Forever dungeons have no body data, only abilities: they count too (Blackmaw Hold's zone is called "The Cave", so the
    -- name can't tell).
    local known = id and (MK.InstanceMobs[id] or (MK.MobAbilityInstances and MK.MobAbilityInstances[id]))
    if data and known then data.instanceID = id end
end

-- NPC names the offline data gives for a model signature entry (power type, boss or not, levels seen), or nil.
function MobDB.DataNames(zone, sig, entry)
    local level, tier, power, model = MobDB.ParseSig(sig)
    local id = MobDB.InstanceOf(zone)
    local variants = id and model and MK.InstanceMobs[id] and MK.InstanceMobs[id][model]
    if not variants then return nil end
    local lo, hi = level, level
    if entry and entry.levels then lo, hi = entry.levels[1], entry.levels[2] end
    local names = Rules.NamesFromData(variants, power, lo, hi, tier == "boss")
    return #names > 0 and names or nil
end

-- Default label of a signature entry: "Ragefire Trogg", "Searing Blade Cultist +2", else "elite troglodyte melee".
function MobDB.DefaultLabel(zone, sig, entry)
    local names = MobDB.DataNames(zone, sig, entry)
    if not names then return MobDB.DescribeSig(sig) end
    if #names == 1 then return names[1] end
    return string.format("%s +%d", names[1], #names - 1)
end

-- Entries of a zone as rows { kind = "name"|"sig", key, entry, label }: names A-Z, then signatures by level (high first).
function MobDB:Entries(zone)
    local data = MK.db.mobs[zone]
    local rows = {}
    if not data then return rows end
    for name, entry in pairs(data.names) do
        table.insert(rows, { kind = "name", key = name, entry = entry, label = name })
    end
    for sig, entry in pairs(data.sigs) do
        table.insert(rows, { kind = "sig", key = sig, entry = entry, label = entry.note or MobDB.DefaultLabel(zone, sig, entry) })
    end
    -- Signatures by level, high first: model entries by the highest level seen.
    local function SortLevel(row)
        local level = MobDB.ParseSig(row.key)
        return level or (row.entry.levels and row.entry.levels[2]) or 0
    end
    table.sort(rows, function(a, b)
        if a.kind ~= b.kind then return a.kind == "name" end
        if a.kind == "name" then return a.key < b.key end
        local la, lb = SortLevel(a), SortLevel(b)
        if la ~= lb then return la > lb end
        return a.key < b.key
    end)
    return rows
end

-- Kill priority of a mob nobody tuned: healers first, then casters, mobs that strike all around, other melee.
local function DefaultPrio(rec)
    local role = MK.Abilities.Role(MK.Learn.NameOf(rec), MK.Plates.instanceID, Rules.RoleFromPower(rec.power))
    return Rules.RoleTierPrio(role, rec.tier)
end

local function Changed()
    MK:Fire("MOBDB_CHANGED")
    if MK.Plates then MK.Plates.Changed() end
end

-- Learn a unit: by name where readable, by signature otherwise. Default priority from the rules (power x tier).
-- Returns the stored entry and a label, or nil if the unit isn't an attackable mob (or the zone isn't known yet).
function MobDB:Learn(unit, entry)
    if MK.Plates.zone == "" then return nil end
    local ok, canAttack = pcall(UnitCanAttack, "player", unit)
    if not UnitExists(unit) or not ok or MK.Utils.IsSecret(canAttack) or canAttack ~= true then return nil end
    local rec = MK.Plates:RecordFor(unit) or MK.Plates:Read(unit, {})
    local zone = MK:GetZoneMobs(MK.Plates.zone)
    MobDB.RememberInstance()
    if not entry then
        entry = { type = "TANK", prio = DefaultPrio(rec) }
    end
    local label
    if rec.name then
        zone.names[rec.name] = entry
        label = rec.name
    else
        zone.sigs[rec.sig] = entry
        if rec.model then MobDB.NoteLevel(entry, rec.level) end
        label = MobDB.DefaultLabel(MK.Plates.zone, rec.sig, entry)
    end
    Changed()
    return entry, label, rec
end

-- Entries saved before the Tank/CC naming: type "KILL" is now "TANK" (the kind of mark the mob prefers).
function MobDB.MigrateTypes(mobs)
    for _, data in pairs(mobs) do
        for _, list in pairs({ data.names or {}, data.sigs or {} }) do
            for _, entry in pairs(list) do
                if entry.type == "KILL" then entry.type = "TANK" end
            end
        end
    end
end

-- One-time conversion of "level|tier|power|model" keys (identity step 1) to the level-free "tier|power|model".
-- Entries that only differed by level merge: the first one (by key) is kept. Returns the merged labels.
-- Also bodies saved with classic character models: they move to the HD body (Rules.Body); an entry already there is kept.
function MobDB:MigrateModelSigs()
    local merged = {}
    for _, data in pairs(MK.db.mobs) do
        local old = {}
        for sig in pairs(data.sigs) do
            local level, tier, power, model = MobDB.ParseSig(sig)
            if model and (level or Rules.Body(model) ~= model) then table.insert(old, sig) end
        end
        table.sort(old)
        for _, sig in ipairs(old) do
            local level, tier, power, model = MobDB.ParseSig(sig)
            local entry = data.sigs[sig]
            data.sigs[sig] = nil
            local key = Rules.Signature(level, tier, power, Rules.Body(model))
            if data.sigs[key] then
                table.insert(merged, MobDB.DescribeSig(key))
            else
                data.sigs[key] = entry
            end
            MobDB.NoteLevel(data.sigs[key], level)
            for _, seen in ipairs(entry.levels or {}) do MobDB.NoteLevel(data.sigs[key], seen) end
        end
    end
    return merged
end

-- Recorder (legacy Flight Recorder): inside instances, every new mob type the plates show out of combat becomes a
-- Tank entry with the rules' default priority, so the database fills up as you go and only needs tuning. Keyed like
-- Learn (name if readable, else the model signature); waits for the model, so no level-based fallback entries.
-- Nothing is overwritten. One chat line per new entry. Returns the number recorded.
function MobDB:RecordVisible()
    local Plates = MK.Plates
    if not MK:Get("record") or not Plates.inInstance or Plates.zone == "" or InCombatLockdown() then return 0 end
    local zone, added = nil, 0
    for _, rec in pairs(Plates.records) do
        if rec.hostile and not rec.player and not rec.dead and rec.markable and rec.ctype ~= "Critter"
            and (rec.name or rec.model)
            and rec.tierSource ~= "name" then   -- a boss known by name has its name entry; its body belongs to trash
            zone = zone or MK:GetZoneMobs(Plates.zone)
            local list, key = zone.sigs, rec.sig
            if rec.name then list, key = zone.names, rec.name end
            if not list[key] then
                local entry = { type = "TANK", prio = DefaultPrio(rec) }
                list[key] = entry
                if not rec.name then MobDB.NoteLevel(entry, rec.level) end
                added = added + 1
                MK:Print(L["RECORDED"], rec.name or MobDB.DefaultLabel(Plates.zone, key, entry), entry.prio)
            end
        end
    end
    if added > 0 then
        MobDB.RememberInstance()
        MK:Fire("MOBDB_CHANGED")   -- the plan doesn't change: the entries carry the rules' priorities
    end
    return added
end

-- =========================================================================
-- Real names in instances (Learn.lua: the %t echo when you target a mob, the damage meter after a pull).
-- A name entry is added only when the zone has none for that name. Its settings are copied from the body
-- (signature) entry the mob matched, so your tuning carries over; with no body entry it gets the rules' default,
-- but only while recording is on. A boss that looks like trash doesn't copy the trash entry: its signature says boss. Existing entries are never changed or deleted: body entries stay as the fallback
-- for mobs whose name isn't known yet (not targeted this visit), and they still cover the other mobs sharing the body.
-- =========================================================================
local INHERIT = { "type", "prio", "icon", "class" }   -- not the note (a label for the body) or the levels

-- The client's placeholder for a name it couldn't resolve (Maraudon had an "Unknown" mob, 2026-11-27): never a mob.
function MobDB.IsUnknownName(name)
    return name == "Unknown" or (UNKNOWNOBJECT ~= nil and name == UNKNOWNOBJECT) or (UNKNOWN ~= nil and name == UNKNOWN)
end

-- name; sigs: the signatures the mob may have, best first (a plate's sig + sigBase; from the data, every body the
-- name uses: 138 of 976 names have more than one, e.g. male and female models); the first with an entry is copied.
-- defaultPrio: rules' priority if nothing to copy. Returns the new entry, or nil if nothing was added.
function MobDB:AdoptName(name, sigs, defaultPrio, level)
    if type(name) ~= "string" or name == "" or MobDB.IsUnknownName(name) or not MK.Plates.inInstance
        or MK.Plates.zone == "" then return nil end
    local zone = MK:GetZoneMobs(MK.Plates.zone)
    if zone.names[name] then return nil end
    local bodyKey
    for _, sig in ipairs(sigs or {}) do
        if zone.sigs[sig] then bodyKey = sig; break end
    end
    local entry
    if bodyKey then
        entry = {}
        for _, k in ipairs(INHERIT) do entry[k] = zone.sigs[bodyKey][k] end
        -- The body's untouched default (caster, melee) gives way to what the name tells: a healer, a mob that strikes all around.
        local _, tier, power = MobDB.ParseSig(bodyKey)
        if entry.type == "TANK" and defaultPrio and defaultPrio < (tonumber(entry.prio) or 0)
            and entry.prio == Rules.RoleTierPrio(Rules.RoleFromPower(power), tier) then
            entry.prio = defaultPrio
        end
    elseif MK:Get("record") and defaultPrio then
        entry = { type = "TANK", prio = defaultPrio }
    else
        return nil
    end
    zone.names[name] = entry
    MobDB.NoteLevel(entry, level)
    MobDB.RememberInstance()
    if bodyKey then
        MK:Print(L["NAMED_FROM_BODY"], name, tonumber(entry.prio) or 0,
            zone.sigs[bodyKey].note or MobDB.DefaultLabel(MK.Plates.zone, bodyKey, zone.sigs[bodyKey]))
    else
        MK:Print(L["RECORDED"], name, entry.prio)
    end
    MK:Fire("MOBDB_CHANGED")
    return entry
end

-- A plate's name was learned: add its name entry (settings from the body entry it matched).
local function OnLearned(rec)
    if not rec or not rec.learnedName or rec.learnedUnsure then return end
    MobDB:AdoptName(rec.learnedName, { rec.sig, rec.sigBase }, DefaultPrio(rec), rec.level)
end

-- =========================================================================
-- One time (2026-12-26): bosses recorded before their name counted got the priority of the trash sharing their body. Raise
-- those still at that default to boss priority. "Default" = what the rules gave the mob without the boss flag, from its
-- class and rank in the data (unknown for Forever dungeons: any trash default counts). Two defaults don't follow the
-- data: a caster recorded from the damage meter got the melee one (no power type there), and a rare that took over a
-- plain elite's body entry got the elite one. An entry with another priority, or not of type Tank, looks tuned by the
-- player and stays.
-- =========================================================================
local RANK_TIER = { [0] = "normal", [1] = "elite", [2] = "rareelite", [3] = "elite", [4] = "rare" }
local CASTER_CLASS = { [2] = true, [8] = true }

-- The instance of a zone's entries: remembered, else by the instance's name (zones recorded in Forever dungeons).
local function ZoneInstance(zone, data)
    if data.instanceID then return data.instanceID end
    for id, name in pairs(MK.MobAbilityInstances or {}) do
        if name == zone then return id end
    end
    return nil
end

-- The tier for which `prio` is what the rules gave this mob by its power type alone, or nil (tuned by the player).
local function DefaultTier(name, instanceID, prio)
    local entry, _, where = MK.Abilities.Find(name, instanceID)
    if where ~= instanceID then entry = nil end
    local known = entry and entry.cls and entry.cls > 0
    local roles = known and not CASTER_CLASS[entry.cls] and { "MELEE" } or { "CASTER", "MELEE" }
    local tiers = known and { RANK_TIER[entry.rank] or "elite", "elite" } or { "elite", "normal", "rare" }
    for _, role in ipairs(roles) do
        for _, tier in ipairs(tiers) do
            if Rules.RoleTierPrio(role, tier) == prio then return tier end
        end
    end
    return nil
end

-- done: { [zone] = { [name] = ... } } raised before, not looked at again.
-- Returns raised, kept: { [zone] = { [name] = its old priority } } and their counts.
function MobDB.RaiseBosses(mobs, done)
    local raised, kept, nRaised, nKept = {}, {}, 0, 0
    for zone, data in pairs(mobs) do
        local id = ZoneInstance(zone, data)
        for name, entry in pairs(id and data.names or {}) do
            local facts = MK.Plates.FactsByName(id, name)
            local prio = tonumber(entry.prio)
            local before = done and done[zone] and done[zone][name]
            if facts and facts.boss and prio ~= 1 and not before then
                if entry.type == "TANK" and prio and DefaultTier(name, id, prio) then
                    raised[zone] = raised[zone] or {}
                    raised[zone][name], nRaised = prio, nRaised + 1
                    entry.prio = 1
                else
                    kept[zone] = kept[zone] or {}
                    kept[zone][name], nKept = prio or 0, nKept + 1
                end
            end
        end
    end
    return raised, kept, nRaised, nKept
end

-- One line per zone, zones and names A-Z: "  Uldaman: Ironaya (4), Olaf (4)" (the number = the priority it had).
local function PrintBosses(list)
    local zones = {}
    for zone in pairs(list) do table.insert(zones, zone) end
    table.sort(zones)
    for _, zone in ipairs(zones) do
        local names = {}
        for name, prio in pairs(list[zone]) do table.insert(names, string.format("%s (%d)", name, prio)) end
        table.sort(names)
        print("  |cffffd160" .. zone .. ":|r " .. table.concat(names, ", "))
    end
end

-- Round 2 (also 2026-12-26): Stratholme's bosses had the wrong names in the data the first time (Willey Hopebreaker for Cannon
-- Master Willey), so they were missed. Bosses raised in round 1 are skipped, and the kept ones aren't listed again.
local RAISE_ROUND = 2
local function RaiseBossesOnce()
    if (MK.db.bossPrioRound or (MK.db.bossPrioRaised and 1) or 0) >= RAISE_ROUND then return end
    local before = MK.db.bossPrioRaised
    local raised, kept, nRaised, nKept = MobDB.RaiseBosses(MK.db.mobs, before)
    if before then nKept = 0 end
    local all = before or {}        -- the old priorities, in case they're wanted back
    for zone, names in pairs(raised) do
        all[zone] = all[zone] or {}
        for name, prio in pairs(names) do all[zone][name] = prio end
    end
    MK.db.bossPrioRaised, MK.db.bossPrioRound = all, RAISE_ROUND
    if nRaised + nKept == 0 then return end
    C_Timer.After(6, function()
        if nRaised > 0 then MK:Print(L["BOSSES_RAISED"], nRaised); PrintBosses(raised) end
        if nKept > 0 then MK:Print(L["BOSSES_KEPT"]); PrintBosses(kept) end
    end)
end

-- =========================================================================
-- One time (2026-12-26): mobs recorded before the rules knew healers and mobs that strike all around still have the plain caster
-- or melee default: they get the new one. As above, any other priority, and any type but Tank, is the player's own and stays.
-- Body entries only when every mob the data gives for that body is one of the two.
-- Returns { [zone] = { [name or signature] = old priority } }, the same by label for the chat line, and the number.
-- =========================================================================
function MobDB.RaiseRoles(mobs)
    local raised, shown, n = {}, {}, 0
    local function RoleOf(id, name)
        local entry = MK.Abilities.Find(name, id)
        return MK.Abilities.Role(name, id, entry and CASTER_CLASS[entry.cls] and "CASTER" or "MELEE")
    end
    local function Special(role) return role == "HEALER" or role == "WHIRL" end
    local function Raise(zone, key, label, entry, prio)
        if prio >= entry.prio then return end
        raised[zone], shown[zone] = raised[zone] or {}, shown[zone] or {}
        raised[zone][key], shown[zone][label], n = entry.prio, entry.prio, n + 1
        entry.prio = prio
    end
    for zone, data in pairs(mobs) do
        local id = ZoneInstance(zone, data)
        for name, entry in pairs(id and data.names or {}) do
            local role, prio = RoleOf(id, name), tonumber(entry.prio)
            local facts = Special(role) and entry.type == "TANK" and prio and MK.Plates.FactsByName(id, name)
            local tier = facts and not facts.boss and DefaultTier(name, id, prio)
            if tier then Raise(zone, name, name, entry, Rules.RoleTierPrio(role, tier)) end
        end
        for sig, entry in pairs(id and data.sigs or {}) do
            local _, tier, power = MobDB.ParseSig(sig)
            if entry.type == "TANK" and tier ~= "boss" and entry.prio == Rules.RoleTierPrio(Rules.RoleFromPower(power), tier) then
                local lowest
                for _, name in ipairs(MobDB.DataNames(zone, sig, entry) or {}) do
                    local role = RoleOf(id, name)
                    lowest = math.max(lowest or 0, Special(role) and Rules.RoleTierPrio(role, tier) or 9)
                end
                if lowest then Raise(zone, sig, entry.note or MobDB.DefaultLabel(zone, sig, entry), entry, lowest) end
            end
        end
    end
    return raised, shown, n
end

local function RaiseRolesOnce()
    if MK.db.rolePrioRaised then return end
    local raised, shown, n = MobDB.RaiseRoles(MK.db.mobs)
    MK.db.rolePrioRaised = raised   -- the old priorities, in case they're wanted back
    if n == 0 then return end
    C_Timer.After(7, function() MK:Print(L["ROLES_RAISED"], n); PrintBosses(shown) end)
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

function MobDB:OnInitialize()
    MK.db.mobs[""] = nil     -- mobs saved while the zone name was empty (until 2026-12-26); never belonged anywhere
    MobDB.MigrateTypes(MK.db.mobs)
    DropSlurredOnce()
    RaiseBossesOnce()
    local merged = MobDB:MigrateModelSigs()
    RaiseRolesOnce()
    if #merged > 0 then
        C_Timer.After(5, function() MK:Print(L["MOBS_MERGED"], table.concat(merged, ", ")) end)
    end
    MK:On("PLATES_CHANGED", function() MobDB:RecordVisible() end)
    MK:On("MOB_LEARNED", OnLearned)
end

-- Forget the entry a unit would match. Returns its label or nil.
function MobDB:ForgetUnit(unit)
    if not UnitExists(unit) then return nil end
    local rec = MK.Plates:RecordFor(unit) or MK.Plates:Read(unit, {})
    local zone = MK:GetZoneMobs(MK.Plates.zone)
    if rec.name and zone.names[rec.name] then
        zone.names[rec.name] = nil
        Changed()
        return rec.name
    end
    -- The model-specific entry first, then the model-less one it falls back to.
    for _, sig in ipairs({ rec.sig, rec.sigBase }) do
        if not rec.name and sig and zone.sigs[sig] then
            zone.sigs[sig] = nil
            Changed()
            return MobDB.DescribeSig(sig)
        end
    end
    return nil
end

-- =========================================================================
-- Editing one entry (mob database window)
-- =========================================================================
function MobDB:CycleType(entry)
    entry.type = NextIn(MobDB.TYPES, entry.type) or "TANK"
    if entry.type ~= "IGNORE" and not entry.prio then entry.prio = 5 end
    Changed()
end

function MobDB:StepPrio(entry, delta)
    entry.prio = math.max(1, math.min(9, (tonumber(entry.prio) or 5) + delta))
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

function MobDB:SetNote(entry, note)
    note = note and strtrim(note) or ""
    entry.note = note ~= "" and note or nil
    Changed()
end

function MobDB:Delete(zone, kind, key)
    local data = MK.db.mobs[zone]
    if not data then return end
    if kind == "name" then data.names[key] = nil else data.sigs[key] = nil end
    Changed()
end

-- The label shown in plans and overlays for a plate record: its name (readable, or learned from the %t echo), the
-- player's note on its signature, or the generic description.
function MobDB:Label(rec, zone)
    if rec.name then return rec.name end
    if rec.learnedName then return rec.learnedName end
    local data = MK.db and MK.db.mobs[zone or MK.Plates.zone]
    local entry = data and (data.sigs[rec.sig] or (rec.sigBase and data.sigs[rec.sigBase]))
    local guess = rec.guess and rec.guess.name     -- recognised by its pack: said as a guess
    return (entry and entry.note) or rec.dataName or (guess and string.format(L["LABEL_LIKELY"], guess))
        or MobDB.DescribeSig(rec.sig)
end

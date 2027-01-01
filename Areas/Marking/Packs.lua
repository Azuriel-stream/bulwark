local ADDON_NAME, NS = ...
local MK = NS.Marking

-- Pack recognition: what a mob probably is before you target it. In dungeons its name is secret; its body (model), power
-- type and level are readable, but in many dungeons several mobs share those (a Blackrock Depths Medic and Officer). The
-- mobs around it tell them apart: Data/InstancePacks.lua says how common each mob is, whether it's elite and what stands
-- near it. Every likely name gets a probability; Bulwark acts on what the likely names agree on (role, danger, type), and
-- uses a name only when that one name is nearly certain. A learned name always wins. No events, no state but a cache.
-- Numbers from a leave-one-out test on 6,000 spawns (kb/addons/Bulwark.md "Pack recognition").
local Packs = {}
MK.Packs = Packs
local Rules, Utils = MK.Rules, MK.Utils

Packs.SURE = 0.9            -- act on a name, role or type from this probability
local NEAR_SHARE = 0.7      -- how much of the plates in view belongs to the same surroundings; the rest is chance
local WEIGHT = 0.5          -- mobs near each other aren't independent evidence
local WRONG_RANK = 0.1      -- elite/normal differs from the old data for about 7 % of the bodies met on Forever
local UNLISTED = 5          -- spawns assumed for a mob without a spawn point in the data (summoned, event); fewer = sure of wrong names

-- Parsed data of an instance: { byName = { [name] = { n, elite, near = { [name] = n }, total } }, sum } or false.
local zones = {}
local function Zone(instanceID)
    if not instanceID then return nil end
    if zones[instanceID] == nil then
        local raw = MK.InstancePacks and MK.InstancePacks[instanceID]
        local zone = raw and { byName = {}, sum = 0 } or false
        for _, m in ipairs(raw or {}) do
            local mob = { n = m[2], elite = m[3] == 1, near = {}, total = 0 }
            for i, n in m[4]:gmatch("(%d+):([%d.]+)") do
                local other = raw[tonumber(i)]
                mob.near[other[1]] = tonumber(n)
                mob.total = mob.total + tonumber(n)
            end
            zone.byName[m[1]] = mob
            zone.sum = zone.sum + mob.n
        end
        zones[instanceID] = zone
    end
    return zones[instanceID] or nil
end

local function KnownName(rec)
    return rec.name or (not rec.learnedUnsure and rec.learnedName) or nil
end

-- What the mob can be: { [name] = { fit = 0-1, row = its data row or nil } }, and how many. A known name is the only one.
local function Candidates(rec, instanceID)
    local known = KnownName(rec)
    if known then return { [known] = { fit = 1 } }, 1 end
    local bodies = MK.InstanceMobs and MK.InstanceMobs[instanceID]
    local variants = bodies and rec.model and bodies[rec.model]
    local list, count = {}, 0
    if not variants then return list, 0 end
    local zone, elite = Zone(instanceID), rec.unitTier ~= "normal" and rec.unitTier ~= "trivial" and rec.unitTier ~= "minus"
    for _, row in ipairs(Rules.AtLevel(variants, rec.power, rec.level)) do
        if row.t ~= "C" then
            local mob = zone.byName[row.name]
            local fit = (not mob or mob.elite == elite) and 1 or WRONG_RANK
            if row.learned then fit = 1 end      -- its rank in the data is a guess (tools/gen-instance-packs.ps1)
            if not list[row.name] then count = count + 1 end
            if not list[row.name] or list[row.name].fit < fit then list[row.name] = { fit = fit, row = row } end
        end
    end
    return list, count
end

-- How likely a mob called `name` has a neighbour that can be any of `others`, against how common those are anyway.
local function NearScore(zone, mob, others)
    local near, common = 0, 0
    for other, o in pairs(others) do
        local m = zone.byName[other]
        near = near + (mob.near[other] or 0) * o.fit
        common = common + (m and m.n or UNLISTED) * o.fit
    end
    common = common / zone.sum
    -- A mob the data shows with few neighbours says little about them: mostly the common share then.
    local trust = NEAR_SHARE / (mob.total + 1)
    return trust * near + (1 - trust * mob.total) * common
end

local NOBODY = { near = {}, total = 0 }

-- What the probable names agree on. p = { [name] = probability }.
local function Summary(rec, instanceID, list, p)
    local A = MK.Abilities
    local power = Rules.RoleFromPower(rec.power)
    local roles, types, best = {}, {}, nil
    local guess = { danger = 0, health = 0 }
    local kickproof, known = 0, 0
    local listed = false       -- does the data know this body? If it was only learned in play, others can have it too: no name
    for name, prob in pairs(p) do
        local row = list[name].row
        if row and row.boss then
            roles.BOSS = (roles.BOSS or 0) + prob     -- never act on "this may be the boss"
        else
            local role = A.Role(name, instanceID, power)
            roles[role] = (roles[role] or 0) + prob
            if A.Unkickable(name, instanceID, role == "CASTER" or role == "HEALER") then kickproof = kickproof + prob end
        end
        if row and not row.learned then listed = true end
        if row then types[row.t] = (types[row.t] or 0) + prob end
        local danger, sure = A.DangerOf(name, instanceID)
        guess.danger = guess.danger + prob * danger
        guess.health = guess.health + prob * (A.HealthOf(name, instanceID) or Rules.UsualHealth(rec.tier))
        if sure then known = known + prob end
        if not best or prob > p[best] or (prob == p[best] and name < best) then best = name end
    end
    for role, prob in pairs(roles) do
        if role ~= "BOSS" and prob >= Packs.SURE then guess.role, guess.roleSure = role, prob end
    end
    for t, prob in pairs(types) do
        if prob >= Packs.SURE then guess.ctype = Rules.TypeName(t) end
    end
    guess.unkickable = kickproof >= Packs.SURE
    guess.known = known >= Packs.SURE
    if listed and p[best] >= Packs.SURE and not (list[best].row and list[best].row.boss) then
        guess.name, guess.sure = best, p[best]
        guess.immune = list[best].row and list[best].row.immune or nil
    end
    return guess
end

-- recs: the mobs to look at, view: every living hostile mob in view (the evidence). Returns { [rec] = guess }:
-- { name, sure, immune (only when one name is nearly certain), role, roleSure (when the likely names agree), ctype,
--   danger, health (averages over the likely names), known (the data can compare it), unkickable }.
-- No entry: the name is known, or the data can't say.
function Packs.Guess(recs, view, instanceID)
    local guesses, zone = {}, Zone(instanceID)
    if not zone then return guesses end
    local sets, counts = {}, {}
    local function Load(rec)
        if not sets[rec] then sets[rec], counts[rec] = Candidates(rec, instanceID) end
    end
    for _, rec in ipairs(view) do Load(rec) end
    for _, rec in ipairs(recs) do
        Load(rec)
        if not KnownName(rec) and rec.unitTier ~= "boss" and counts[rec] > 0 then
            local log, top = {}, nil
            for name, c in pairs(sets[rec]) do
                local mob = zone.byName[name]
                local score = math.log((mob and mob.n or UNLISTED) * c.fit)
                if counts[rec] > 1 then
                    for _, other in ipairs(view) do
                        if other ~= rec and counts[other] > 0 then
                            score = score + WEIGHT * math.log(NearScore(zone, mob or NOBODY, sets[other]))
                        end
                    end
                end
                log[name] = score
                if not top or score > top then top = score end
            end
            local sum = 0
            for name, score in pairs(log) do log[name] = math.exp(score - top); sum = sum + log[name] end
            for name in pairs(log) do log[name] = log[name] / sum end
            guesses[rec] = Summary(rec, instanceID, sets[rec], log)
        end
    end
    return guesses
end

-- How much of an instance each class can crowd-control: { [class] = share of its elites, 0-1 }, or nil without data. Counts
-- spawns whose type and immunities allow the CC, bosses left out. A warlock's Fear doesn't count: feared mobs fetch others.
local shares = {}
function Packs.CCShares(instanceID)
    local zone = Zone(instanceID)
    if not zone then return nil end
    if shares[instanceID] then return shares[instanceID] end
    local mobs, share, total = {}, {}, 0
    for _, variants in pairs(MK.InstanceMobs and MK.InstanceMobs[instanceID] or {}) do
        for _, v in ipairs(variants) do
            local row = Rules.ParseVariant(v)
            if row and row.t ~= "C" and row.t ~= "?" then mobs[row.name] = row end
        end
    end
    for name, row in pairs(mobs) do
        local mob, ctype = zone.byName[name], Rules.TypeName(row.t)
        if mob and mob.elite and not row.boss then
            total = total + mob.n
            for _, class in ipairs(Rules.CCMap[ctype] or {}) do
                if not (class == "WARLOCK" and ctype == "Humanoid") and not Rules.CCImmune(class, ctype, row.immune) then
                    share[class] = (share[class] or 0) + mob.n
                end
            end
        end
    end
    for class, n in pairs(share) do share[class] = n / total end
    shares[instanceID] = share
    return share
end

-- The evidence for the shell: every living hostile mob with a plate, already marked or not.
local function View()
    local view = {}
    for _, rec in pairs(MK.Plates.records) do
        if rec.hostile and not rec.player and not rec.dead then view[#view + 1] = rec end
    end
    table.sort(view, function(a, b) return a.seq < b.seq end)
    return view
end

-- Sets rec.guess on every plate in view (nil where there's nothing to say). Plates change in bursts, so nothing is computed
-- again while the same kinds of mobs are in view: two mobs that look alike get the same guess.
local lastKey, lastGuess
function Packs.Forget() lastKey = nil end      -- the data changed (MobDB:NoteBody)
local function Look(rec)
    return table.concat({ tostring(rec.model), tostring(rec.power), tostring(rec.level), tostring(rec.unitTier),
        KnownName(rec) or "" }, ";")
end
function Packs.Update()
    local instanceID = MK.Plates.instanceID
    if not Zone(instanceID) then
        for _, rec in pairs(MK.Plates.records) do rec.guess = nil end
        return
    end
    local view, looks = View(), {}
    for i, rec in ipairs(view) do looks[i] = Look(rec) end
    local sorted = { unpack(looks) }
    table.sort(sorted)
    local key = instanceID .. "|" .. table.concat(sorted, "|")
    if key ~= lastKey then
        local first, firsts = {}, {}
        for i, rec in ipairs(view) do
            if not first[looks[i]] then first[looks[i]] = rec; firsts[#firsts + 1] = rec end
        end
        local guesses = Packs.Guess(firsts, view, instanceID)
        lastKey, lastGuess = key, {}
        for look, rec in pairs(first) do lastGuess[look] = guesses[rec] end
    end
    for _, rec in pairs(MK.Plates.records) do rec.guess = nil end
    for i, rec in ipairs(view) do rec.guess = lastGuess[looks[i]] end
end

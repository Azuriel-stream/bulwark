local ADDON_NAME, NS = ...
local MK = NS.Marking

-- Pack planner: decides which icon each visible mob gets, out of combat. Port of legacy DecidePull
-- (Core/TankMark_Pull.lua v0.32): fixed icons, CC, then the kill ladder.
-- What's known about a mob: its real name (readable in the open world, learned from the game in instances) > the only name its
-- body can have here > what its pack says (Packs.lua) > power type. Your entry for that name comes first (MobDB.lua).
local Planner = MK:RegisterModule("Planner")
local Rules, Utils = MK.Rules, MK.Utils

Planner.plan = { entries = {}, killOrder = {}, overflow = {}, reserved = {}, pack = {} }

-- =========================================================================
-- Pure part (no WoW API): tests drive these directly.
-- =========================================================================
-- The entry for a mob and how its name is known: "name", "body" (no other mob here has it) or "pack"; nil, "rules" without one.
function Planner.Knowledge(rec, zoneMobs)
    local name, source = rec.name or rec.learnedName, "name"
    if not name then name, source = rec.dataName, "body" end
    if not name then name, source = rec.guess and rec.guess.name, "pack" end
    local entry = name and zoneMobs and zoneMobs.names[name]
    if entry then return entry, source end
    return nil, "rules"
end

-- Which mobs a CC mark is kept for, before the tank marks are handed out (user, 2026-12-27: in the combat logs one mob
-- controlled to the end saves more damage than any kill order). Not for bosses, elite healers and your own 1s unless the tank
-- marks run out before them, nor one that's dead in seconds (not elite).
local function KeepForCC(c)
    if c.icon or c.none or not Rules.CCTierEligible(c.rec.tier) then return false end
    if c.authoredCC then return true end
    if not Rules.IsElite(c.rec.tier) then return false end
    return c.noTankMark or not c.urgent
end

-- Sets c.threat (damage it saves the group to kill this mob now, for the health that takes) and c.small (dead in seconds) on
-- every mob of a pack. From the recorded runs (kb/addons/Bulwark.md, 2026-12-27): this order costs the group far less than
-- "healers and casters first".
local HEALER_BONUS = 0.1     -- a healer also prolongs the others: worth a tenth of their danger (enemy heals landed for 50-110 health a
                             -- second against 1,300 damage; a bigger bonus cost more than it saved)
local ELITE_HEALTH = 3       -- an ordinary elite; tougher mobs in the pack don't make ordinary elites "small"
function Planner.Rate(pack)
    local total, sum, n, toughest = 0, 0, 0, 0
    for _, c in ipairs(pack) do
        if c.known then total = total + c.danger end
        if c.rec.tier ~= "boss" then toughest = math.max(toughest, c.health) end
    end
    for _, c in ipairs(pack) do
        c.small = c.role ~= "HEALER" and c.rec.tier ~= "boss" and c.health < math.min(toughest, ELITE_HEALTH) / 2
        if c.known and not c.small and c.rec.tier ~= "boss" then sum, n = sum + c.danger / c.health, n + 1 end
    end
    local average = n > 0 and sum / n or 0
    for _, c in ipairs(pack) do
        c.threat = c.known and c.danger / c.health or average
        if c.role == "HEALER" then c.threat = c.threat + HEALER_BONUS * (total - (c.known and c.danger or 0)) / c.health end
    end
end

-- recs: plate records; zoneMobs: { names } or nil
-- ctx: { ladder = {icons in kill order}, ccSlots = {...}, reserved = {[icon] = true},
--        danger = function(rec) -> number, known; health = function(rec) -> number or nil; role = function(rec) -> role;
--        unkickable = function(rec, role) -> boolean } (these four optional)
-- danger: how much the mob's casts and swings hurt, and whether the data can compare it (Abilities.DangerOf). health: against
-- other mobs of its level (Abilities.HealthOf). role: Abilities.Role.
-- choices: { [rec] = icon, or false for no mark }: set by hand for this pack (PackList.lua), before everything else.
-- unkickable: it has a cast no kick stops (Abilities.Unkickable): first choice for a free CC mark.
-- returns { entries = { {rec, icon, reason, role, prio, source} } in icon-assignment order,
--           killOrder = { token, ... } (kill-marked mobs, kill-first), overflow = { rec, ... },
--           pack = every planned mob in kill order { rec, icon or nil, role, ctype, immune, chosen, ... } }
function Planner.Build(recs, zoneMobs, ctx)
    local used = {}
    for icon in pairs(ctx.reserved or {}) do used[icon] = true end
    local slots = {}
    for _, s in ipairs(ctx.ccSlots or {}) do
        table.insert(slots, { mark = s.mark, class = s.class, race = s.race, alive = s.alive,
                              used = s.used or used[s.mark], disabled = s.disabled })
    end
    local hasCC = #slots > 0

    local pack = {}
    for _, rec in ipairs(recs) do
        local k, source = Planner.Knowledge(rec, zoneMobs)
        if not (k and k.type == "IGNORE") then
            local role = (k and k.role) or (ctx.role and ctx.role(rec)) or Rules.RoleFromPower(rec.power)
            local guess = rec.guess
            local yours = k and tonumber(k.prio) or nil
            local danger, known = 0, false
            if ctx.danger then
                danger, known = ctx.danger(rec)
                if known == nil then known = danger > 0 end
            end
            table.insert(pack, {
                rec = rec, role = role, source = source, yours = yours ~= nil,
                prio = yours or (rec.tier == "boss" and Rules.BOSS_PRIO) or Rules.AUTO_PRIO,
                ctype = rec.ctype or (guess and guess.ctype) or nil,
                immune = guess and guess.immune or rec.immune,
                fixed = k and tonumber(k.icon),
                authoredCC = (k and k.type == "CC") or false,
                authoredClass = k and k.class,
                danger = danger, known = known,
                health = ctx.health and ctx.health(rec) or Rules.UsualHealth(rec.tier),
                unkickable = ctx.unkickable and ctx.unkickable(rec, role) or false,
            })
        end
    end

    local entries, killOrder, overflow = {}, {}, {}
    local function assign(c, icon, reason)
        c.icon, c.reason = icon, reason
        used[icon] = true
        table.insert(entries, { rec = c.rec, icon = icon, reason = reason, role = c.role, prio = c.prio, yours = c.yours,
                                source = c.source, danger = c.danger, health = c.health, known = c.known, unkickable = c.unkickable })
    end

    -- Healer adds die before the boss (user, 2026-12-26): unless you gave them a number, they share the boss's.
    local bossPrio
    for _, c in ipairs(pack) do
        if c.rec.tier == "boss" then bossPrio = math.min(bossPrio or c.prio, c.prio) end
    end
    for _, c in ipairs(pack) do
        c.urgent = c.yours and c.prio <= 1 or (not c.yours and Rules.NoFirstCC(c.role, c.rec.tier))     -- CC below
        c.order, c.lead = c.prio, 2
        if c.rec.tier == "boss" then
            c.lead = 1
        elseif bossPrio and c.role == "HEALER" then
            if not c.yours then c.order = math.min(c.prio, bossPrio) end
            c.lead = 0
        end
    end
    Planner.Rate(pack)

    -- Kill-first order: priority (yours, else auto; a boss first, its healer adds before it), then the mobs that die in seconds
    -- last (they'd waste a mark), then who hurts the group most for the health it takes to kill it. Mobs the data can't
    -- compare rate like the pack's average, so among them the role decides: healer, caster, melee. Then the order the plates
    -- appeared (deterministic). Neither the level nor the order you selected them in counts (user, 2026-12-27).
    table.sort(pack, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        if a.lead ~= b.lead then return a.lead < b.lead end
        if a.small ~= b.small then return b.small end
        if a.threat ~= b.threat then return a.threat > b.threat end
        local ra, rb = Rules.ROLE_ORDER[a.role] or 4, Rules.ROLE_ORDER[b.role] or 4
        if ra ~= rb then return ra < rb end
        if a.danger ~= b.danger then return a.danger > b.danger end
        return a.rec.seq < b.rec.seq
    end)

    -- 0. Your choices for this pack; a mark some mob already wears can't be given out, so that choice waits.
    for _, c in ipairs(pack) do
        local choice = ctx.choices and ctx.choices[c.rec]
        if choice == false then
            c.none, c.chosen = true, true
        elseif choice and not used[choice] then
            c.chosen = true
            local reason = "chosen"
            for _, s in ipairs(slots) do
                if s.mark == choice then s.used, reason = true, "cc" end
            end
            assign(c, choice, reason)
        end
    end

    -- Fixed icons the player taught ("this mob is always moon").
    for _, c in ipairs(pack) do
        if not c.icon and not c.none and c.fixed and c.fixed >= 1 and c.fixed <= 8 and not used[c.fixed] then
            assign(c, c.fixed, c.authoredCC and "cc" or "fixed")
        end
    end

    -- CC marks: mobs you taught as CC, then those with a cast no kick stops (user, 2026-12-26), then the most dangerous; if
    -- nothing says how dangerous they are, a caster, then the last one in the kill order. One you put at 1 that gets no tank
    -- mark comes before the merely dangerous (a healer doesn't: controlling the most dangerous saves more, recorded pulls).
    local function AssignCC(cands, limit)
        for i, c in ipairs(cands) do
            c.ccRank = (c.authoredCC and 4 or 0) + (c.unkickable and 2 or 0) + (c.yours and c.urgent and 1 or 0)
            c.ccPos = i
        end
        table.sort(cands, function(a, b)
            if a.ccRank ~= b.ccRank then return a.ccRank > b.ccRank end
            if a.danger ~= b.danger then return a.danger > b.danger end
            local ca, cb = a.role == "CASTER", b.role == "CASTER"
            if ca ~= cb then return ca end
            return a.ccPos > b.ccPos
        end)
        for _, c in ipairs(cands) do
            local mark = (c.authoredCC or not limit or limit > 0)
                and Rules.SelectCCSlot(c.authoredClass, c.ctype, slots, c.authoredCC, c.immune)
            if mark and not used[mark] then
                for _, s in ipairs(slots) do
                    if s.mark == mark then s.used = true end
                end
                assign(c, mark, "cc")
                if limit then limit = limit - 1 end
            end
        end
    end

    -- 1. CC first, also in a pack the tank marks could cover. One mob always stays to be killed.
    if hasCC then
        local keep, free, tankMarks = {}, 0, 0
        for _, icon in ipairs(ctx.ladder) do
            if not used[icon] then tankMarks = tankMarks + 1 end
        end
        for _, c in ipairs(pack) do
            if c.reason ~= "cc" and not c.none then free = free + 1 end
            if not c.icon and not c.none and not c.authoredCC then
                c.noTankMark = tankMarks <= 0
                tankMarks = tankMarks - 1
            end
        end
        for _, c in ipairs(pack) do
            if KeepForCC(c) then table.insert(keep, c) end
        end
        AssignCC(keep, free - 1)
    end

    -- 2. Kill pass down the ladder. Authored CC mobs without a mark wait for the fallback below when there are CC slots.
    local li = 1
    local function NextLadderIcon()
        while li <= #ctx.ladder do
            local candidate = ctx.ladder[li]
            li = li + 1
            if not used[candidate] then return candidate end
        end
    end
    for _, c in ipairs(pack) do
        if not c.icon and not c.none and not (c.authoredCC and hasCC) then
            local icon = NextLadderIcon()
            if not icon then break end
            assign(c, icon, "kill")
        end
    end

    -- 3. CC marks still free go to the mobs left over (legacy ADR 0002: only those worth it).
    local left = {}
    for _, c in ipairs(pack) do
        if not c.icon and not c.none and Rules.CCTierEligible(c.rec.tier)
            and (c.authoredCC or c.unkickable or Rules.MeetsAutoCCFloor(c.role, c.rec.tier)) then
            table.insert(left, c)
        end
    end
    AssignCC(left)

    -- 4. A CC mob that no CC mark fits (slot taken, CC illegal on its type, immune) still dies: next tank mark.
    for _, c in ipairs(pack) do
        if not c.icon and not c.none and c.authoredCC then
            local icon = NextLadderIcon()
            if not icon then break end
            assign(c, icon, "cc-fallback")
        end
    end
    for _, c in ipairs(pack) do
        if c.reason == "kill" or c.reason == "fixed" or c.reason == "cc-fallback" or c.reason == "chosen" then
            table.insert(killOrder, c.rec.token)
        end
    end

    -- 5. Never drop silently.
    for _, c in ipairs(pack) do
        if not c.icon then table.insert(overflow, c.rec) end
    end
    return { entries = entries, killOrder = killOrder, overflow = overflow, reserved = ctx.reserved or {}, pack = pack }
end

-- =========================================================================
-- Shell: reads the world, rebuilds out of combat, tells Marker/Overlay.
-- =========================================================================

-- Icons already on some mob. GetNextAvailableRaidTargetMarkerIndex was readable in the open world and in a
-- dungeon (run 3); icons on dead mobs count as free (its treatDeadNonFriendlyAsAvailable flag). Plus: plates that
-- visibly carry an icon keep it. Also returns the icons only corpses wear (taken without the flag, free with it), so
-- /bwk mark plan shows the flag at work.
local function IconTaken(icon, deadAreFree)
    local ok, nextFree = pcall(GetNextAvailableRaidTargetMarkerIndex, icon, false, false, deadAreFree)
    return ok and not Utils.IsSecret(nextFree) and type(nextFree) == "number" and nextFree ~= icon
end

-- Icons this client put on a mob ([icon] = plate record), from every SetRaidTarget that runs here: MK's keys
-- (Blizzard's secure raidtarget action calls it) and the player's own marking. Needed because the client keeps an
-- icon "taken" once the corpse it sits on is out of range or despawned: the dead-mob flag above can't see that
-- corpse any more [in-game 2026-10-16: skull stuck after a kill]. An icon we saw go on a mob that died is free.
-- Marks set by other group members don't pass here; theirs stay reserved.
Planner.placed = {}
Planner.placedAt = {}   -- [icon] = GetTime() of our SetRaidTarget: our mark vs a learned one, the newer wins

local function OnSetRaidTarget(unit, icon)
    if Utils.IsSecret(unit) or Utils.IsSecret(icon) or type(icon) ~= "number" then return end
    local ok, rec = pcall(MK.Plates.RecordFor, MK.Plates, unit)
    rec = ok and rec or nil
    if icon == 0 then
        for i, r in pairs(Planner.placed) do
            if r == rec then Planner.placed[i], Planner.placedAt[i] = nil, nil end
        end
    elseif icon >= 1 and icon <= 8 then
        Planner.placed[icon] = rec or false   -- false: not a mob with a plate (a player, a far unit): never freed here
        Planner.placedAt[icon] = GetTime()
    end
    if MK.Learn then MK.Learn.Superseded(rec, icon) end
    MK:Debug("mark %d on %s (%s)", icon, tostring(unit), rec and "plate known" or "no plate")
end

-- The icon this client put on a plate record, or nil (debug trace).
function Planner.MarkOf(rec)
    for icon, r in pairs(Planner.placed) do
        if r == rec then return icon end
    end
    return nil
end

-- The icon's newest known wearer (our mark, or one learned from the %t echo: anyone's) is dead. In a group this
-- frees an icon someone else put on a mob that died out of range, which the client keeps "taken".
local function PlacedOnCorpse(icon)
    local rec = MK.Learn.Wearer(icon)
    return rec and rec.dead or false
end

-- Solo, only this client sets marks. A taken icon no visible mob can be wearing sits on a corpse the client lost
-- or on a mob out of sight: free to reuse. Kept: icons we put on a living mob whose plate is still shown, and every
-- unknown icon while a visible marked mob's icon is unaccounted for (its icon itself is secret). [2026-10-16: a skull
-- stuck from before a /reload, which the placed list can't know about]
local function SoloStale(taken)
    if IsInGroup() then return {} end
    local Plates, known, onPlates = MK.Plates, {}, 0
    for token, rec in pairs(Plates.records) do
        if not rec.dead and not rec.player and Plates:IsMarked(token) then onPlates = onPlates + 1 end
    end
    for icon in pairs(taken) do
        local rec = MK.Learn.Wearer(icon)
        if rec and not rec.dead and Plates.records[rec.token] == rec then known[icon] = true end
    end
    local nKnown = 0
    for _ in pairs(known) do nKnown = nKnown + 1 end
    local stale = {}
    if onPlates > nKnown then return stale end
    for icon in pairs(taken) do
        if not known[icon] then stale[icon] = true end
    end
    return stale
end

local function ReservedIcons()
    local reserved, onCorpses, stale = {}, {}, {}
    if GetNextAvailableRaidTargetMarkerIndex then
        for icon = 1, 8 do
            if IconTaken(icon, true) then
                if PlacedOnCorpse(icon) then onCorpses[icon] = true else reserved[icon] = true end
            elseif IconTaken(icon, false) then
                onCorpses[icon] = true
            end
        end
        stale = SoloStale(reserved)
        for icon in pairs(stale) do reserved[icon] = nil end
    end
    return reserved, onCorpses, stale
end

function Planner:Rebuild()
    if InCombatLockdown() then return end
    local Plates = MK.Plates
    local recs = {}
    local candidates, skipped = Plates:GetCandidates()
    for _, rec in ipairs(candidates) do
        if Plates:IsMarked(rec.token) then
            table.insert(skipped, { rec = rec, reason = "SKIP_MARKED" })
        else
            table.insert(recs, rec)
        end
    end
    local zoneMobs = MK.db.mobs[Plates.zone]
    local reserved, onCorpses, stale = ReservedIcons()
    for icon in pairs(MK.Team:FollowIcons()) do reserved[icon] = true; stale[icon] = nil end   -- a fixed icon must never move them
    MK.Packs.Update()
    local id = Plates.instanceID
    Planner.plan = Planner.Build(recs, zoneMobs, {
        ladder = MK.Team:GetLadder(),
        ccSlots = MK.Team:GetCCSlots(),
        reserved = reserved,
        choices = MK.PackList.Choices(),
        -- By name (readable, learned, or the only one in the data), else by what the pack says (Packs.lua), else by power type.
        danger = function(rec)
            local name = MK.Learn.NameOf(rec)
            if not name and rec.guess then return rec.guess.danger, rec.guess.known == true end
            return MK.Abilities.DangerOf(name, id)
        end,
        health = function(rec)
            local name = MK.Learn.NameOf(rec)
            return not name and rec.guess and rec.guess.health or MK.Abilities.HealthOf(name, id)
        end,
        role = function(rec)
            local name, power = MK.Learn.NameOf(rec), Rules.RoleFromPower(rec.power)
            return not name and rec.guess and rec.guess.role or MK.Abilities.Role(name, id, power)
        end,
        unkickable = function(rec, role)
            local name = MK.Learn.NameOf(rec)
            if not name and rec.guess then return rec.guess.unkickable end
            return MK.Abilities.Unkickable(name, id, role == "CASTER" or role == "HEALER")
        end,
    })
    Planner.plan.skipped = skipped
    Planner.plan.onCorpses = onCorpses
    Planner.plan.stale = stale
    MK:Fire("PLAN_CHANGED", Planner.plan)
end

-- Name, else "Anvilrage Medic (likely)", else "elite worm melee"
function Planner.Describe(entryOrRec)
    local rec = entryOrRec.rec or entryOrRec
    return MK.MobDB:Label(rec)
end

-- "Humanoid", "Humanoid (data)" / "(name)" when it came from the offline data by body / by its learned name,
-- "type ?"; plus boss (same sources) and CC immunities.
function Planner.TypeText(rec)
    local text = rec.ctype or "type ?"
    if rec.ctypeSource == "data" or rec.ctypeSource == "name" then text = text .. " (" .. rec.ctypeSource .. ")" end
    if rec.tierSource then text = text .. ", boss (" .. rec.tierSource .. ")" end
    if rec.immune and rec.immune ~= "" then text = text .. ", immune " .. rec.immune end
    return text
end

function Planner:Report()
    local plan, L = Planner.plan, MK.L
    if #plan.entries == 0 then
        MK:Print(L["PLAN_EMPTY"])
    else
        MK:Print(L["PLAN_HEADER"], #plan.entries)
    end
    local sorted = {}
    for _, e in ipairs(plan.entries) do table.insert(sorted, e) end
    table.sort(sorted, function(a, b) return a.icon > b.icon end)
    for _, e in ipairs(sorted) do
        local detail = string.format("%s (%s, %s, %s, %s)", Planner.Describe(e), e.reason,
            e.yours and "prio " .. e.prio or "auto", e.source, Planner.TypeText(e.rec))
        detail = detail .. (rawget(L, "PLAN_WHY_" .. tostring(e.role)) or "")
        if e.unkickable then detail = detail .. L["PLAN_WHY_UNKICKABLE"] end
        local guess = not MK.Learn.NameOf(e.rec) and e.rec.guess
        if guess and guess.name then
            detail = detail .. string.format(L["PLAN_GUESS_NAME"], math.floor(guess.sure * 100))
        elseif guess and guess.role then
            detail = detail .. string.format(L["PLAN_GUESS_ROLE"], math.floor(guess.roleSure * 100))
        end
        if e.known then
            detail = detail .. string.format(L["PLAN_DANGER"], e.danger, e.health)
        else
            detail = detail .. L["PLAN_NO_DATA"]
        end
        print(string.format(L["PLAN_LINE"], Utils.IconText(e.icon), detail))
    end
    -- Every other plate and why it has no icon (players left out: noise).
    local none = {}
    for _, c in ipairs(plan.pack or {}) do none[c.rec] = c.none end
    for _, rec in ipairs(plan.overflow) do
        print(string.format(L["PLAN_NO_ICON"], Planner.Describe(rec), none[rec] and L["SKIP_CHOSEN"] or L["SKIP_OVERFLOW"]))
    end
    for _, s in ipairs(plan.skipped or {}) do
        if s.reason ~= "SKIP_PLAYER" then
            print(string.format(L["PLAN_NO_ICON"], Planner.Describe(s.rec), L[s.reason]))
        end
    end
    -- Icons the plan leaves alone (a living mob wears them) and icons on corpses (free to reuse).
    local function IconList(set)
        local list = {}
        for icon = 8, 1, -1 do
            if set and set[icon] then table.insert(list, Utils.IconText(icon)) end
        end
        return table.concat(list, " ")
    end
    local worn, corpses = IconList(plan.reserved), IconList(plan.onCorpses)
    if worn ~= "" then print(string.format(L["PLAN_WORN"], worn)) end
    -- Why each kept icon is kept (what MK knows about who put it there).
    local follow = MK.Team:FollowIcons()
    for icon = 8, 1, -1 do
        if plan.reserved and plan.reserved[icon] then
            local wearer, kind = MK.Learn.Wearer(icon)
            local why
            if follow[icon] then why = L["WORN_FOLLOW"]
            elseif wearer == nil then why = L["WORN_NOT_OURS"]
            elseif wearer == false then why = L["WORN_NO_PLATE"]
            elseif kind == "learned" then why = string.format(L["WORN_LEARNED"], Planner.Describe(wearer))
            else why = L["WORN_ALIVE"] end
            print(string.format("    %s %s", Utils.IconText(icon), why))
        end
    end
    if corpses ~= "" then print(string.format(L["PLAN_CORPSES"], corpses)) end
    local stale = IconList(plan.stale)
    if stale ~= "" then print(string.format(L["PLAN_STALE"], stale)) end
    if InCombatLockdown() then MK:Print(L["PLAN_FROZEN"]) end
end

function Planner:OnInitialize()
    MK:On("PLATES_CHANGED", function() Planner:Rebuild() end)
    MK:On("MOB_LEARNED", function() MK.Plates.Changed() end)   -- a name entry may now apply to that plate
    if SetRaidTarget then hooksecurefunc("SetRaidTarget", OnSetRaidTarget) end
    if RemoveRaidTargets then
        hooksecurefunc("RemoveRaidTargets", function()
            wipe(Planner.placed); wipe(Planner.placedAt); wipe(MK.Learn.claims)
        end)
    end
end

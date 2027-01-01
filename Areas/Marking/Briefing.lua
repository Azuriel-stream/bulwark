local ADDON_NAME, NS = ...
local MK = NS.Marking

-- Briefing (kb/addons/Bulwark-Briefing.md): before a pull, tell the group which casts of the pack in view must be
-- interrupted. Out of combat only: others' casts are secret in combat and boss encounters block addon chat.
-- Build step 1: the priority engine and /bwk mark brief [preview] for the planned pack + the target.
-- Build step 2: who interrupts which mob (KIT, KitFor, Assign, Roster).
-- Build step 3: the tile and the "Post briefing" key (BriefingTile.lua).
-- Build step 5: casts seen in play, learned from the damage meter after each fight (ReadMeter, FindEntry).
-- Build step 6: curated hints (MK.BriefingHints, generated from tools/data/briefing-hints.json): per spell, or per
-- mechanic ("@Patrol": no spell) shown and posted like a cast with a note.
-- Later steps: interrupter assignment (2), tile + keybind (3), per-ability edits on the Mobs page (4), learning
-- from the damage meter (5), curated hints in the generated data (6).
local Briefing = {}
MK.Briefing = Briefing
local L, Utils, Abilities = MK.L, MK.Utils, MK.Abilities

-- =========================================================================
-- Pure part (no WoW API apart from spell names): tests drive these directly.
-- =========================================================================

-- must: someone is assigned to stop it. dispel: someone is assigned to remove its debuff. should: best effort. info: only
-- its note. ignore: never mentioned. A cast nobody can stop or remove is info: the message only holds what someone can do
-- (user 2026-12-28; there was a "warn" priority with a "Can't interrupt:" line).
Briefing.RANK = { must = 4, dispel = 3, should = 2, info = 1, ignore = 0 }

local OUT_OF_FIGHT = Abilities.OUT_OF_FIGHT
-- Among equal priorities: a heal undoes the group's work, crowd control takes a player out, then the rest.
local KIND_WEIGHT = { heal = 6, cc = 5, summon = 4, buff = 3, dmg = 2, dot = 2, debuff = 2, knock = 1 }
local SHOULD_CAST = 2000   -- ms: a damage/debuff cast this long is worth a kick when someone is free

-- Default priority from the data alone. must: interruptible heal or crowd control, or a summon that brings an elite (user,
-- 2026-12-29: Blackhand Summoner's adds hit as hard as the mobs you pulled). should: any other interruptible
-- cast of 2 s or more, or channelled. ignore: instant, passive, or only outside the fight.
function Briefing.DefaultPriority(spell)
    local debuff = spell.worthDispel and spell.dispel and "dispel" or nil   -- what's left when it can't be stopped
    if spell.kind == "passive" or OUT_OF_FIGHT[spell.trigger] then return "ignore" end
    -- "other": the game's data gives no clear effect (e.g. Mana Burn). Instant: noise. With a cast, channelled or
    -- interrupted in logs: a cast like any other (falls through to the should rule below).
    if spell.kind == "other" and not Abilities.Interruptible(spell) then return debuff or "ignore" end
    if spell.kind == "cast" then return "should" end   -- seen interrupted in play, kind unknown: worth a kick
    -- Instant fear, charm or sleep (flag F): nothing to kick, but a shaman's Tremor Totem breaks it (Assign).
    if not Abilities.Interruptible(spell) then return debuff or (spell.tremor and "info") or "ignore" end
    -- Any hit ends it, or over before anyone can react (a 0.5 s net): nothing to tell the group.
    if spell.anyhit or spell.quick then return debuff or "ignore" end
    -- Can't be kicked (flag N, or an interrupt-immune mob): a heal or crowd control still matters: a stun stops it, else its
    -- debuff is removed, else it stays on the page for a note (info). "Kick it when free" means nothing for the rest.
    if spell.kind == "heal" or spell.kind == "cc" then
        return Abilities.Stoppable(spell) and "must" or debuff or "info"
    end
    if spell.summons and spell.summons.elite and Abilities.Stoppable(spell) then return "must" end
    if spell.nokick then return debuff or "ignore" end
    if spell.channel or spell.cast >= SHOULD_CAST or spell.kicked then return "should" end   -- kicked: groups stop it in logs
    return debuff or "ignore"
end

-- The priorities that can work for a spell, best first (the choices on the Briefing page).
function Briefing.Choices(spell)
    if spell.kind == "note" then return { "info", "ignore" } end   -- a curated mechanic: only its note
    local list = Abilities.Stoppable(spell) and { "must", "should" } or {}
    if spell.dispel then list[#list + 1] = "dispel" end
    list[#list + 1], list[#list + 2] = "info", "ignore"
    return list
end

-- A priority the spell can't have (a choice saved earlier, a hint) becomes the nearest one that works: nobody can be told
-- to interrupt an instant.
function Briefing.Workable(spell, prio)
    for _, p in ipairs(Briefing.Choices(spell)) do if p == prio then return prio end end
    return "info"
end

local function FlagSet(flags)
    local set = {}
    for k, v in pairs(flags or {}) do
        if type(k) == "number" then set[v] = true elseif v then set[k] = true end
    end
    return set
end

local INFO_FLAGS = { "dispel-magic", "dispel-curse", "dispel-poison", "purge", "tank", "healer", "important", "cc" }

-- Priority of one mob ability: the user's override (Mobs page, step 4) > a curated hint (step 6) > the data rules.
-- hint = { flags = { "interrupt", ... } or { interrupt = true }, note = "..." }; override = { prio = "...", note = "..." }
-- Returns prio, source ("user" | "hint" | "data"), note, deadly.
function Briefing.Priority(spell, hint, override)
    local flags = FlagSet(hint and hint.flags)
    local deadly = flags.deadly == true
    -- Your note counts with any priority, also with Auto (override without prio).
    local note = (override and override.note) or (hint and hint.note)
    if override and Briefing.RANK[override.prio] then
        return Briefing.Workable(spell, override.prio), "user", note, deadly
    end
    if hint then
        if flags.deadly or flags.interrupt then return Briefing.Workable(spell, "must"), "hint", note, deadly end
        for _, f in ipairs(INFO_FLAGS) do
            if flags[f] then return "info", "hint", note, deadly end
        end
    end
    return Briefing.DefaultPriority(spell), "data", override and override.note or nil, false
end

-- Priority, deadly, kind, then damage: the cast that hurts the group most comes first among equals.
local function Better(a, b)
    local ra, rb = Briefing.RANK[a.prio], Briefing.RANK[b.prio]
    if ra ~= rb then return ra > rb end
    if a.deadly ~= b.deadly then return a.deadly end
    local ka, kb = KIND_WEIGHT[a.spell.kind] or 0, KIND_WEIGHT[b.spell.kind] or 0
    if ka ~= kb then return ka > kb end
    if a.spell.damage ~= b.spell.damage then return (a.spell.damage or 0) > (b.spell.damage or 0) end
    return a.order < b.order
end

-- The abilities of one data entry that matter, best first: { { spell, prio, source, note, deadly, order } }.
-- A spell listed twice (two triggers) counts once, at its best priority. Also returns how many were ignored.
-- lookup(spellID) -> hint, override (both optional).
-- The entry's casts (Abilities.Spells) plus its curated mechanics: { id = "@Patrol", kind = "note" } pseudo casts.
function Briefing.EntrySpells(entry)
    local list = Abilities.Spells(entry)
    for _, key in ipairs(entry and entry.mechanics or {}) do
        list[#list + 1] = { id = key, kind = "note", cast = 0, damage = 0, trigger = "hint", rmin = 0, rmax = 0 }
    end
    return list
end

function Briefing.MobSpells(entry, lookup)
    local byID, list, ignored = {}, {}, 0
    for i, spell in ipairs(Briefing.EntrySpells(entry)) do
        local hint, override
        if lookup then hint, override = lookup(spell.id) end
        local prio, source, note, deadly = Briefing.Priority(spell, hint, override)
        local item = { spell = spell, prio = prio, source = source, note = note, deadly = deadly, order = i }
        local old = byID[spell.id]
        if not old then
            byID[spell.id] = item
            list[#list + 1] = item
        elseif Better(item, old) then
            for k, v in pairs(item) do if k ~= "order" then old[k] = v end end
        end
    end
    local kept = {}
    for _, item in ipairs(list) do
        if item.prio == "ignore" then ignored = ignored + 1 else kept[#kept + 1] = item end
    end
    table.sort(kept, Better)
    return kept, ignored
end

local function SpellName(id)
    if type(id) == "string" then return (id:gsub("^@", "")) end   -- a curated mechanic ("@Patrol")
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    if type(name) == "string" and not Utils.IsSecret(name) and name ~= "" then return name end
    return "#" .. id
end
Briefing.SpellName = SpellName

-- "{rt8} Ragefire Shaman", "2x Ragefire Shaman"
function Briefing.MobLabel(mob)
    local label = mob.name
    if mob.count and mob.count > 1 then label = string.format(L["BRIEF_COUNT"], mob.count, label) end
    if mob.icon then label = "{rt" .. mob.icon .. "} " .. label end
    return label
end

-- =========================================================================
-- Who interrupts (build step 2)
-- =========================================================================

-- Interrupts by class [data: wowf SpellLevels + SpellCooldowns, 2026-11-15]. kick = stops the cast and locks the
-- school; stun = stops it too, but with a long cooldown: used only when no kicker is left. Not assumed: Felhunter Spell
-- Lock (pet unknown), talents of others (Feral Charge, Concussion Blow, Silence), the SoD-era level-1 spells (Rebuke, Skull Bash,
-- Disrupt) [unverified for Forever players]. Warriors: Shield Bash needs a shield, Pummel Berserker Stance. The tank
-- (you) is read exactly (known spells, shield worn); another warrior is assumed a damage dealer: Pummel from 38.
-- ids = every player rank (SkillLineAbility); the first names it in chat. own = only counted for you, when you know it (a
-- talent: nobody can tell for others).
Briefing.KIT = {
    SHAMAN  = { { id = 8042, ids = { 8042, 8044, 8045, 8046, 10412, 10413, 10414 }, level = 4, cd = 6,
                  kind = "kick" } },                                                         -- Earth Shock
    ROGUE   = { { id = 1766, ids = { 1766, 1767, 1768, 1769 }, level = 12, cd = 10, kind = "kick" },     -- Kick
                { id = 408, ids = { 408, 8643 }, level = 30, cd = 20, kind = "stun" } },          -- Kidney Shot
    WARRIOR = { { id = 6552, ids = { 6552, 6554 }, level = 38, cd = 10, kind = "kick" },               -- Pummel
                { id = 72, ids = { 72, 1671, 1672 }, level = 12, cd = 12, kind = "kick", shield = true },   -- Shield Bash
                { id = 12809, ids = { 12809 }, level = 1, cd = 45, kind = "stun", own = true } },  -- Concussion Blow
    MAGE    = { { id = 2139, ids = { 2139 }, level = 24, cd = 30, kind = "kick" } },                    -- Counterspell
    PALADIN = { { id = 853, ids = { 853, 5588, 5589, 10308 }, level = 8, cd = 60, kind = "stun" } },  -- Hammer of Justice
    DRUID   = { { id = 5211, ids = { 5211, 6798, 8983 }, level = 14, cd = 60, kind = "stun" } },     -- Bash (bear form)
}

-- Tremor Totem [data: wowf 8143, level 18, 300 s; 8145 pulses 8146 every 4 s, which dispels mechanics charm, fear and
-- sleep from party members in range]. Not an interrupt: it breaks fears (flag F), so those casts need no kicker.
Briefing.TREMOR = { id = 8143, ids = { 8143 }, level = 18 }

-- Whether a player drops Tremor Totem: shamans by level; you (own) by your spellbook.
function Briefing.HasTremor(class, level, own)
    if class ~= "SHAMAN" then return false end
    if own then return own.known(Briefing.TREMOR.ids) == true end
    return (tonumber(level) or 0) >= Briefing.TREMOR.level
end

-- The interrupt a player brings, or nil. own = { known = fn(ids), shield = bool } for the player (exact); others go
-- by class and level. Best = a kick before a stun, then the shorter cooldown. kind = "stun": only stuns (for casts a kick
-- can't stop: your Concussion Blow or a rogue's Kidney Shot next to their kick).
function Briefing.KitFor(class, level, own, kind)
    local best
    for _, k in ipairs(Briefing.KIT[class] or {}) do
        local has
        if own then
            has = own.known(k.ids) and (not k.shield or own.shield)
        else
            has = (tonumber(level) or 0) >= k.level and not k.shield and not k.own
        end
        if has and (not kind or k.kind == kind) and (not best or (k.kind == "kick" and best.kind ~= "kick")
            or (k.kind == best.kind and k.cd < best.cd)) then
            best = k
        end
    end
    return best
end

-- Casts a Tremor Totem covers (item.totem, set by Assign) need no interrupter.
local function TopItem(mob, prio)
    for _, item in ipairs(mob.spells) do
        if item.prio == prio and not item.totem then return item end
    end
end

-- Who can remove a debuff type: class and level from Audit's table (the game's data), the spell named in chat, healers and
-- hybrids in the order they're asked.
local DISPEL_ORDER = { "PRIEST", "DRUID", "SHAMAN", "PALADIN", "MAGE" }
local DISPEL_SPELL = {
    Magic   = { PRIEST = 527, PALADIN = 4987 },                    -- Dispel Magic, Cleanse
    Curse   = { MAGE = 475, DRUID = 2782 },                        -- Remove Lesser Curse, Remove Curse
    Disease = { PRIEST = 528, PALADIN = 1152, SHAMAN = 2870 },     -- Cure Disease, Purify, Cure Disease
    Poison  = { DRUID = 8946, PALADIN = 1152, SHAMAN = 526 },      -- Cure Poison, Purify, Cure Poison
}

-- Localized class names that remove a type.
function Briefing.DispelClasses(dtype)
    local names = {}
    for _, class in ipairs(DISPEL_ORDER) do
        if DISPEL_SPELL[dtype][class] then
            local name = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]
            names[#names + 1] = type(name) == "string" and name or class:sub(1, 1) .. class:sub(2):lower()
        end
    end
    return names
end

-- The group members who can remove a type, best first: the tank last (busy), then by class order, level, name.
function Briefing.Dispellers(members, dtype)
    local levels, rank, list = NS.AuditData.DISPEL_LEVELS[dtype], {}, {}
    for i, class in ipairs(DISPEL_ORDER) do rank[class] = i end
    for _, m in ipairs(members) do
        local need = m.class and levels[m.class]
        if need and (tonumber(m.level) or 0) >= need then
            local spell = DISPEL_SPELL[dtype][m.class]
            if m.class == "PALADIN" and m.level >= NS.AuditData.DISPEL_LEVELS.Magic.PALADIN then spell = 4987 end
            list[#list + 1] = { short = m.short, tank = m.tank and 1 or 0, rank = rank[m.class], level = m.level, spell = spell }
        end
    end
    table.sort(list, function(a, b)
        if a.tank ~= b.tank then return a.tank < b.tank end
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.level ~= b.level then return a.level > b.level end
        return a.short < b.short
    end)
    return list
end

-- The must casts of a mob that this interrupt stops: a stun stops any cast unless the mob is immune to stuns, a kick
-- only kickable ones (no flag N).
-- Nothing stops an unstoppable one (flag U). A channel any hit ends (flag H) needs nobody.
local function Stops(kit, spell)
    if spell.unstoppable or spell.anyhit then return false end
    if kit.kind == "stun" then return not spell.nostun end
    return not spell.nokick
end

local function MustNamesFor(mob, kit)
    local names, seen = {}, {}
    for _, item in ipairs(mob.spells) do
        if item.prio == "must" and not item.totem and Stops(kit, item.spell) then
            local name = SpellName(item.spell.id)
            if not seen[name] then seen[name], names[#names + 1] = true, name end
        end
    end
    return names
end

-- Gives interrupters to the mobs with must casts. members = { { short, kit, tank? } } (kit nil = can't interrupt).
-- The tank takes the most important must (ties: kill order); then one interrupter per mob ("2x" groups need one each),
-- most important mob first, kickers by shortest cooldown, stunners last. A must that kicks can't stop (flag N) only
-- takes a stunner; stunners go to those mobs first, you before the others when you know a stun besides your kick (member.stun).
-- Stuns have long cooldowns and the mob casts again sooner, so stunners still free follow as mob.backup ("then X"), 2 at
-- most. On a mob that also has a kickable must, all its stunners are in mob.backup. An unstoppable must (flag U) takes nobody. A tank left without a must takes the top kickable should of a boss
-- in view. A shaman in the group (member.tremor; the highest level) drops Tremor Totem for every listed fear, charm or
-- sleep (flag F): those casts get item.totem = that member and take no interrupter. Sets mob.assigned =
-- { { short, kit } } and mob.covers = spell names watched. Debuffs worth removing that nobody is assigned to stop get
-- item.dispel = { who, backup? } (Dispellers; the backup only for loss of control: the first one may be hit too). Returns the members left over (the totem shaman still
-- interrupts).
function Briefing.Assign(mobs, members)
    local totem
    for _, m in ipairs(members) do
        local lv, best = tonumber(m.level) or 0, totem and (tonumber(totem.level) or 0)
        if m.tremor and (not totem or lv > best or (lv == best and m.short < totem.short)) then totem = m end
    end
    for _, mob in ipairs(mobs) do
        for _, item in ipairs(mob.spells) do
            item.totem = (totem and item.spell.tremor and item.prio ~= "ignore") and totem or nil
        end
    end
    local order = {}
    for i, mob in ipairs(mobs) do
        mob.assigned, mob.covers, mob.pos, mob.backup, mob.stunNames = {}, nil, i, {}, nil
        if TopItem(mob, "must") then order[#order + 1] = mob end
    end
    table.sort(order, function(a, b)
        local ia, ib = TopItem(a, "must"), TopItem(b, "must")
        if Better(ia, ib) ~= Better(ib, ia) then return Better(ia, ib) end
        return a.pos < b.pos
    end)
    local function Give(mob, member)
        mob.assigned[#mob.assigned + 1] = member
        mob.covers = mob.covers or {}
        local have = {}
        for _, n in ipairs(mob.covers) do have[n] = true end
        for _, n in ipairs(MustNamesFor(mob, member.kit)) do
            if not have[n] then mob.covers[#mob.covers + 1] = n end
        end
    end
    local function Wants(mob, member)
        return #mob.assigned < (mob.count or 1) and #MustNamesFor(mob, member.kit) > 0
    end
    local tank, others = nil, {}
    local function KickNames(mob) return MustNamesFor(mob, { kind = "kick" }) end
    -- Casts only a stun stops.
    local function StunOnly(mob)
        local names, kickable = {}, {}
        for _, n in ipairs(KickNames(mob)) do kickable[n] = true end
        for _, n in ipairs(MustNamesFor(mob, { kind = "stun" })) do if not kickable[n] then names[#names + 1] = n end end
        return names
    end
    -- One more stunner for a mob: its interrupter while it lacks one and kicks can't stop anything, else a backup.
    local function AddStun(mob, member, kit)
        if #KickNames(mob) == 0 and #mob.assigned < (mob.count or 1) then
            Give(mob, { short = member.short, tank = member.tank, kit = kit })
        else
            mob.stunNames = StunOnly(mob)
            mob.backup[#mob.backup + 1] = { short = member.short, tank = member.tank, kit = kit }
        end
    end
    local ownStun
    for _, m in ipairs(members) do
        if m.tank and m.kit and m.stun and m.stun ~= m.kit then ownStun = ownStun or m end
        if m.kit then
            if m.tank and not tank then tank = m else others[#others + 1] = m end
        end
    end
    table.sort(others, function(a, b)
        if a.kit.kind ~= b.kit.kind then return a.kit.kind == "kick" end
        if a.kit.cd ~= b.kit.cd then return a.kit.cd < b.kit.cd end
        return a.short < b.short
    end)
    if tank then
        for _, mob in ipairs(order) do
            if Wants(mob, tank) then Give(mob, tank); tank = nil; break end
        end
    end
    local used = {}
    local function Fill(mob, onlyStun)
        for i, m in ipairs(others) do
            if not used[i] and (not onlyStun or m.kit.kind == "stun") and Wants(mob, m) then
                Give(mob, m)
                used[i] = true
            end
        end
    end
    if ownStun then
        for _, mob in ipairs(order) do
            if #StunOnly(mob) > 0 then AddStun(mob, ownStun, ownStun.stun); break end
        end
    end
    -- Stunners first to the mobs only they can stop (every must there kick-proof), then everyone by importance.
    for _, mob in ipairs(order) do
        if #KickNames(mob) == 0 then Fill(mob, true) end
    end
    for _, mob in ipairs(order) do Fill(mob, false) end
    -- Whoever is still free and has a stun: next in line, the mob with the fewest stunners first.
    local free = {}
    for i, m in ipairs(others) do
        local stun = m.stun or (m.kit.kind == "stun" and m.kit)
        if not used[i] and stun then free[#free + 1] = { i = i, m = m, kit = stun } end
    end
    table.sort(free, function(a, b)
        if a.kit.cd ~= b.kit.cd then return a.kit.cd < b.kit.cd end
        return a.m.short < b.m.short
    end)
    for _, f in ipairs(free) do
        local mob, fewest
        for _, candidate in ipairs(order) do
            if #StunOnly(candidate) > 0 and #candidate.backup < 2 then
                local n = #candidate.backup + (#KickNames(candidate) == 0 and #candidate.assigned or 0)
                if not fewest or n < fewest then mob, fewest = candidate, n end
            end
        end
        if not mob then break end
        AddStun(mob, f.m, f.kit)
        used[f.i] = true
    end
    if tank then   -- no must in view: the tank watches the boss's worst cast
        local bestMob, bestItem
        for _, mob in ipairs(mobs) do
            local item = mob.boss and TopItem(mob, "should")
            if item and Stops(tank.kit, item.spell) and (not bestItem or Better(item, bestItem)) then
                bestMob, bestItem = mob, item
            end
        end
        if bestMob then
            bestMob.assigned[1] = tank
            bestMob.covers = { SpellName(bestItem.spell.id) }
            tank = nil
        end
    end
    for _, mob in ipairs(mobs) do
        local stopped = {}
        if #mob.assigned >= (mob.count or 1) then for _, n in ipairs(mob.covers or {}) do stopped[n] = true end end
        for _, item in ipairs(mob.spells) do
            item.dispel = nil
            local spell = item.spell
            local wanted = spell.dispel and (item.prio == "dispel"
                or (spell.worthDispel and (item.prio == "must" or item.prio == "should")))
            if wanted and not item.totem and not stopped[SpellName(spell.id)] then
                local who = Briefing.Dispellers(members, spell.dispel)
                if who[1] then item.dispel = { who = who[1], backup = spell.kind == "cc" and who[2] or nil } end
            end
        end
    end
    local left = {}
    if tank then left[1] = tank end
    for i, m in ipairs(others) do
        if not used[i] then left[#left + 1] = m end
    end
    return left
end

-- Chat lines for a briefed pack. mobs = { { name, icon?, count?, spells = MobSpells list, assigned?, covers? } } in
-- kill order (Assign fills assigned/covers):
--   [Bulwark] Interrupt: {rt8} Ragefire Shaman: Healing Wave -> Tankard (Shield Bash); {rt4} Ragefire Shaman: ...
--   [Bulwark] Interrupt: Crypt Beast: Encasing Webs -> Tankard (Concussion Blow), then Vex (Kidney Shot)   (stuns: long cooldowns)
--   [Bulwark] Tremor Totem -> Rainclaw: Frightening Howl (Terrorhowl)   (fears a shaman's totem breaks)
--   [Bulwark] Best effort: Healing Wave, Lightning Bolt, Shadow Bolt   (musts nobody was free for come first, then by damage)
--   [Bulwark] Dispel: Silence (Baroness Anastari) -> Lumen (Dispel Magic), healer first, backup Aldric (Cleanse)
--   [Bulwark] Note: Leech Poison (Witherfang): Poisons the tank.   (every listed cast with a note)
-- Plain spell names, never links (kb/gotchas.md#spell-link-chat); no bare "|" (#chat-pipe). Empty when there is
-- nothing to say. A cast nobody here can stop or remove isn't mentioned, unless it has a note.
function Briefing.BuildLines(mobs)
    local interrupt, best, notes, covered, mustNames, bestSeen = {}, {}, {}, {}, {}, {}
    local tremor, tremorSeen, totem = {}, {}, nil
    local dispels, dispelBy = {}, {}   -- one entry per dispeller (and backup), listing the debuffs
    local function AddDispel(mob, item)
        local d, cc = item.dispel, item.spell.kind == "cc"
        local who = d.who.short .. " (" .. SpellName(d.who.spell) .. ")" .. (cc and L["BRIEF_HEALER_FIRST"] or "")
            .. (d.backup and string.format(L["BRIEF_BACKUP"], d.backup.short .. " (" .. SpellName(d.backup.spell) .. ")") or "")
        local entry = SpellName(item.spell.id) .. " (" .. mob.name .. ")"
        local group = dispelBy[who]
        if not group then
            group = { who = who, seen = {} }
            dispelBy[who], dispels[#dispels + 1] = group, group
        end
        if not group.seen[entry] then group.seen[entry], group[#group + 1] = true, entry end
    end
    local function AddBest(n)
        if not bestSeen[n] then bestSeen[n], best[#best + 1] = true, n end
    end
    for _, mob in ipairs(mobs) do
        local assigned = mob.assigned or {}
        local backup = mob.backup or {}
        local separate = false   -- stuns for other casts than the ones the assigned interrupters stop
        local function Who(list, sep)
            local who = {}
            for _, m in ipairs(list) do who[#who + 1] = m.short .. " (" .. SpellName(m.kit.id) .. ")" end
            return table.concat(who, sep)
        end
        for _, n in ipairs(#backup > 0 and mob.stunNames or {}) do
            local has = false
            for _, c in ipairs(mob.covers or {}) do has = has or c == n end
            if not has then separate = true end
        end
        if #assigned > 0 then
            interrupt[#interrupt + 1] = Briefing.MobLabel(mob) .. ": " .. table.concat(mob.covers, ", ") .. " -> "
                .. Who(assigned, ", ") .. (#backup > 0 and not separate and L["BRIEF_THEN"] .. Who(backup, L["BRIEF_THEN"]) or "")
            for _, n in ipairs(mob.covers) do covered[n] = true end
        end
        if separate then
            interrupt[#interrupt + 1] = Briefing.MobLabel(mob) .. ": " .. table.concat(mob.stunNames, ", ") .. " -> "
                .. Who(backup, L["BRIEF_THEN"])
            for _, n in ipairs(mob.stunNames) do covered[n] = true end
        end
        local short = #assigned < (mob.count or 1)   -- nobody (or not enough) for this mob
        for _, item in ipairs(mob.spells) do
            if item.totem then
                totem = totem or item.totem
                local entry = SpellName(item.spell.id) .. " (" .. mob.name .. ")"
                if not tremorSeen[entry] then tremorSeen[entry], tremor[#tremor + 1] = true, entry end
            elseif item.prio == "must" then
                local n = SpellName(item.spell.id)
                mustNames[n] = true
                if short and not item.spell.nokick then AddBest(n) end
            end
            if item.dispel then AddDispel(mob, item) end
        end
        for _, item in ipairs(mob.spells) do
            if item.note and item.note ~= "" then   -- your note (or a hint's) on any listed cast
                notes[#notes + 1] = SpellName(item.spell.id) .. " (" .. mob.name .. "): " .. item.note
            end
        end
    end
    -- Best effort over the whole pack, the most dangerous cast first (the groups read it left to right).
    local shoulds = {}
    for _, mob in ipairs(mobs) do
        for _, item in ipairs(mob.spells) do
            if item.prio == "should" and not item.totem then shoulds[#shoulds + 1] = { item = item, pos = #shoulds } end
        end
    end
    table.sort(shoulds, function(a, b)
        local x, y = a.item, b.item
        local kx, ky = KIND_WEIGHT[x.spell.kind] or 0, KIND_WEIGHT[y.spell.kind] or 0
        if kx ~= ky then return kx > ky end
        local dx, dy = x.spell.damage or 0, y.spell.damage or 0
        if dx ~= dy then return dx > dy end
        return a.pos < b.pos
    end)
    for _, s in ipairs(shoulds) do
        local n = SpellName(s.item.spell.id)
        if not mustNames[n] and not covered[n] then AddBest(n) end
    end
    local Wrap, lines = MK.Team.Wrap, {}
    for _, l in ipairs(Wrap(L["BRIEF_INTERRUPT"], interrupt, "; ")) do lines[#lines + 1] = l end
    if totem then
        for _, l in ipairs(Wrap(string.format(L["BRIEF_TREMOR"], totem.short), tremor, ", ")) do lines[#lines + 1] = l end
    end
    for _, l in ipairs(Wrap(L["BRIEF_BEST_EFFORT"], best, ", ")) do lines[#lines + 1] = l end
    local dispelText = {}
    for i, g in ipairs(dispels) do dispelText[i] = table.concat(g, ", ") .. " -> " .. g.who end
    for _, l in ipairs(Wrap(L["BRIEF_DISPEL"], dispelText, "; ")) do lines[#lines + 1] = l end
    for _, l in ipairs(Wrap(L["BRIEF_NOTE"], notes, "; ")) do lines[#lines + 1] = l end
    for i, l in ipairs(lines) do lines[i] = l:gsub("|", "/") end   -- a mob or note can't break the message
    return lines
end

-- =========================================================================
-- Shell: which mobs are in front of the tank.
-- =========================================================================

-- =========================================================================
-- Seen in play (build step 5). After every fight in an instance (2 s after combat ends: the meter is secret in
-- combat [in-game probe]) the damage meter tells, for each group member:
--   DamageTaken: which enemy (by name) hit them with which spell          -> learned, attributed exactly
--   Interrupts:  which enemy spell they stopped, but not whose (probe)     -> learned when the pull pins it to one mob
-- Saved per instance: BulwarkDB.marking.learnedSpells[instanceID] = { name = instance name,
--   mobs = { [mobName] = { [spellID] = { n = times, how = "hit"|"kick", at = time() } } } }
-- Known spells only get "seen"; new ones join the mob's casts (this is how Forever-only dungeons without data fill).
-- =========================================================================

local MELEE = { [6603] = true }   -- Attack (auto attack)

local function Store()
    local db = MK.db
    if not db then return {} end
    db.learnedSpells = db.learnedSpells or {}
    return db.learnedSpells
end

-- { [mobName] = { [spellID] = rec } } learned in an instance (empty table if none).
function Briefing.LearnedMobs(instanceID)
    local inst = instanceID and Store()[instanceID]
    return inst and inst.mobs or {}
end

-- Instances with learned casts: { [instanceID] = name }.
function Briefing.LearnedInstances()
    local list = {}
    for id, inst in pairs(Store()) do list[id] = inst.name or tostring(id) end
    return list
end

-- A learned spell as a data string: kind "cast" (interrupted: it has a cast) or "dmg" (it hit us), cast time from
-- the game, trigger "seen".
local function SeenSpell(id, rec)
    local cast = 0
    local ok, info = pcall(C_Spell.GetSpellInfo, id)
    if ok and type(info) == "table" and not Utils.IsSecret(info) then
        local c = info.castTime
        if type(c) == "number" and not Utils.IsSecret(c) then cast = c end
    end
    return string.format("%d;%s;%d;seen;0;0;", id, rec.how == "kick" and "cast" or "dmg", cast)
end

-- Is a learned hit most likely not the mob's own? The damage meter names the wrong attacker in two cases (Stratholme combat
-- log, 2026-12-26): a player the mob took over (Baroness Anastari "cast" the hunter's Multi-Shot), and a summon (Cannon
-- Master Willey's Riflemen: creatureName stays empty). So a hit the data doesn't give this mob is doubted when the mob takes
-- over players, or when it summons and the data gives the spell to another mob here. Kicks are never doubted.
-- Returns "control", "summon" or nil.
function Briefing.Doubtful(instanceID, mob, spellID, how)
    if how == "kick" then return nil end
    spellID = Abilities.SameCast(spellID)
    local entry, _, foundIn = Abilities.Find(mob, instanceID)
    if not entry or foundIn ~= instanceID then return nil end
    local control, summons
    for _, spell in ipairs(Abilities.Spells(entry)) do
        if spell.id == spellID then return nil end
        control = control or spell.mindControl
        summons = summons or spell.kind == "summon"
    end
    if control then return "control" end
    if summons and Abilities.Casters(instanceID, spellID) then return "summon" end
    return nil
end

-- The mob's casts: the offline data merged with what was seen in play here. Returns entry, realName (nil if
-- neither knows the mob). entry.seen = { [spellID] = rec } for spells seen in play.
-- Also adds the mob's curated mechanics (entry.mechanics = { "@Patrol", ... }). Returns entry, realName, and the
-- instance whose hints apply (where the data found the mob, else the one given).
function Briefing.FindEntry(name, instanceID)
    local entry, realName, foundIn = Abilities.Find(name, instanceID)
    local where = foundIn or instanceID
    local key = realName or name
    local learned
    -- Doubtful ones recorded by earlier versions stay in the saved data but don't count.
    for id, rec in pairs(Briefing.LearnedMobs(instanceID)[key] or {}) do
        id = Abilities.SameCast(id)   -- recorded under one of its names by earlier versions
        if not Briefing.Doubtful(instanceID, key, id, rec.how) then
            learned = learned or {}
            local old = learned[id]
            learned[id] = old and { n = (old.n or 0) + (rec.n or 0), at = math.max(old.at or 0, rec.at or 0),
                                    how = (old.how == "kick" or rec.how == "kick") and "kick" or rec.how } or rec
        end
    end
    local hints = where and MK.BriefingHints and MK.BriefingHints[where] and MK.BriefingHints[where][key]
    local mechanics = {}
    for k in pairs(hints or {}) do if type(k) == "string" then mechanics[#mechanics + 1] = k end end
    table.sort(mechanics)
    if not learned and #mechanics == 0 then return entry, realName, where end
    local merged, have, ids = { boss = entry and entry.boss, immune = entry and entry.immune, stun = entry and entry.stun, seen = learned,
        mechanics = mechanics }, {}, {}
    for _, s in ipairs(entry or {}) do
        merged[#merged + 1] = s
        have[tonumber(s:match("^(%d+)"))] = true
    end
    for id in pairs(learned or {}) do if not have[id] then ids[#ids + 1] = id end end
    table.sort(ids)
    for _, id in ipairs(ids) do merged[#merged + 1] = SeenSpell(id, learned[id]) end
    return merged, key, where
end

-- Records one sighting. A kick upgrades a hit (it proves the spell can be interrupted). Returns true if new.
function Briefing.RecordSeen(instanceID, instanceName, mob, spellID, how)
    spellID = Abilities.SameCast(spellID)
    local store = Store()
    local inst = store[instanceID] or { mobs = {} }
    store[instanceID] = inst
    inst.name = inst.name or instanceName
    inst.mobs[mob] = inst.mobs[mob] or {}
    local rec = inst.mobs[mob][spellID]
    if rec then
        rec.n = (rec.n or 0) + 1
        if how == "kick" then rec.how = "kick" end
        rec.at = time()
        return false
    end
    inst.mobs[mob][spellID] = { n = 1, how = how, at = time() }
    return true
end

-- Which mob of the pull cast an interrupted spell: the only one known to cast it (data or seen), else the only caster
-- type in the pull (creature unit class other than warrior/rogue, or the data's class). nil when it can't be pinned.
-- pull = { [name] = { caster = bool } }
function Briefing.Attribute(spellID, pull, instanceID)
    spellID = Abilities.SameCast(spellID)
    local knows, casters = {}, {}
    for name, info in pairs(pull) do
        local entry = Briefing.FindEntry(name, instanceID)
        for _, spell in ipairs(Abilities.Spells(entry)) do
            if spell.id == spellID then knows[#knows + 1] = name break end
        end
        if info.caster then casters[#casters + 1] = name end
    end
    if #knows == 1 then return knows[1] end
    if #knows == 0 and #casters == 1 then return casters[1] end
    return nil
end

local NON_CASTER_CLASS = { WARRIOR = true, ROGUE = true }
local DATA_NON_CASTER = { [1] = true, [4] = true }   -- creature unit class 1 = warrior, 4 = rogue

local function Plain(v, kind)
    return v ~= nil and not Utils.IsSecret(v) and type(v) == kind
end

-- Reads the meter's current session (the fight that just ended). Returns how many new mob casts were learned.
function Briefing.ReadMeter()
    if not MK.isEnabled or not MK.Plates.inInstance or InCombatLockdown() then return 0 end
    local meter, E = C_DamageMeter, Enum
    if not (meter and meter.GetCombatSessionFromType and meter.GetCombatSessionSourceFromType and E
        and E.DamageMeterSessionType and E.DamageMeterType) then return 0 end
    local CURRENT, T = E.DamageMeterSessionType.Current, E.DamageMeterType
    local instanceID = MK.Plates.instanceID
    if not instanceID then return 0 end
    local okI, instanceName = pcall(GetInstanceInfo)
    instanceName = okI and Plain(instanceName, "string") and instanceName or nil

    -- Who was in the pull (enemy rows), and which of them cast spells.
    local pull = {}
    local ok, session = pcall(meter.GetCombatSessionFromType, CURRENT, T.EnemyDamageTaken)
    local sources = ok and Plain(session, "table") and session.combatSources
    for _, src in ipairs(Plain(sources, "table") and sources or {}) do
        local name = Plain(src, "table") and src.name
        if Plain(name, "string") and name ~= "" and not MK.MobDB.IsUnknownName(name)
            and not MK.Learn.IsPlayerRow(src) then   -- e.g. a mind-controlled player
            local entry = Abilities.Find(name, instanceID)
            local cls = src.classFilename
            local caster
            if entry and entry.cls and entry.cls > 0 then
                caster = not DATA_NON_CASTER[entry.cls]
            else
                caster = Plain(cls, "string") and cls ~= "" and not NON_CASTER_CLASS[cls] or false
            end
            pull[name] = { caster = caster }
        end
    end

    local members = {}
    for _, m in ipairs(MK.Team:Members()) do members[m.short or m.name] = true end
    local new = 0
    local function Spells(unit, meterType, session)
        local okG, guid = pcall(UnitGUID, unit)
        if not okG or not Plain(guid, "string") then return {} end
        local okS, src = pcall(meter.GetCombatSessionSourceFromType, session or CURRENT, meterType, guid)
        local list = okS and Plain(src, "table") and src.combatSpells
        return Plain(list, "table") and list or {}
    end
    -- The group's own attacks (this fight and the whole run): a mind-controlled player's hits are listed under the mob, also
    -- for mobs the data knows nothing about.
    local ours = {}
    for _, m in ipairs(MK.Team:Members()) do
        for _, session in ipairs({ CURRENT, E.DamageMeterSessionType.Overall }) do
            for _, sp in ipairs(T.DamageDone and Spells(m.unit, T.DamageDone, session) or {}) do
                if Plain(sp, "table") and Plain(sp.spellID, "number") then ours[sp.spellID] = true end
            end
        end
    end
    local function Known(mob, id)
        id = Abilities.SameCast(id)
        for _, spell in ipairs(Abilities.Spells((Abilities.Find(mob, instanceID)))) do if spell.id == id then return true end end
        return false
    end
    for _, m in ipairs(MK.Team:Members()) do
        -- Hits: the enemy's name comes with each spell. A summoned creature's hits are listed under its owner
        -- (unitName) with the creature in creatureName [docs: Blizzard_DamageMeter formats "spell (creature)" for
        -- pets]: Renegade Conjurer got its servitors' Fireball/Frostbolt/Arcane Bolt, 2026-11-26. Credit the creature.
        for _, sp in ipairs(Spells(m.unit, T.DamageTaken)) do
            local id = Plain(sp, "table") and sp.spellID
            local det = Plain(sp, "table") and sp.combatSpellDetails
            local mob = Plain(det, "table") and det.unitName
            local creature = Plain(sp, "table") and sp.creatureName
            if Plain(creature, "string") and creature ~= "" and not (Plain(mob, "string") and creature == mob) then
                MK:Debug("briefing: spell %s hit by %s (owner %s)", Plain(id, "number") and id or "?", creature,
                    Plain(mob, "string") and mob or "?")
                NS.FieldTests:Saw("bwk-summon-credit", { spell = Plain(id, "number") and id or nil,
                    creature = creature, owner = Plain(mob, "string") and mob or nil, instanceID = instanceID })
                mob = creature
            end
            if Plain(id, "number") and not MELEE[id] and Plain(mob, "string") and mob ~= "" and det.isMob == true
                and not members[mob] and not MK.MobDB.IsUnknownName(mob) then
                local why = Briefing.Doubtful(instanceID, mob, id, "hit") or (ours[id] and not Known(mob, id) and "ours")
                if why then
                    MK:Debug("briefing: spell %d not learned for %s (%s)", id, mob, why)
                elseif Briefing.RecordSeen(instanceID, instanceName, mob, id, "hit") then
                    new = new + 1
                end
            end
        end
        -- Kicks: the interrupted spell, caster unknown.
        for _, sp in ipairs(Spells(m.unit, T.Interrupts)) do
            local id = Plain(sp, "table") and sp.spellID
            if Plain(id, "number") then
                local mob = Briefing.Attribute(id, pull, instanceID)
                if mob then
                    if Briefing.RecordSeen(instanceID, instanceName, mob, id, "kick") then new = new + 1 end
                else
                    MK:Debug("briefing: interrupted spell %d not attributed (pull of %d)", id, (function()
                        local n = 0
                        for _ in pairs(pull) do n = n + 1 end
                        return n
                    end)())
                end
            end
        end
    end
    if new > 0 then
        MK:Debug("briefing: %d new cast(s) seen in play", new)
        MK:Fire("BRIEFING_CHANGED")
    end
    return new
end

-- =========================================================================
-- Your edits (build step 4, Marking > Briefing page): per mob name and spell, a priority and/or a note.
-- BulwarkDB.marking.briefing.overrides[mobName][spellID] = { prio = a Briefing.RANK key or nil, note = "..." }
-- By name, not per dungeon: a mob's casts are the same wherever its name appears.
-- =========================================================================

function Briefing.Overrides()
    local db = MK.db
    if not db then return {} end
    db.briefing = db.briefing or {}
    db.briefing.overrides = db.briefing.overrides or {}
    return db.briefing.overrides
end

-- "warn" (until 2026-12-28: nobody can stop it, the group is told) is gone: those choices become info, so a note stays posted.
function Briefing.DropWarn()
    for _, byMob in pairs(Briefing.Overrides()) do
        for _, o in pairs(byMob) do if o.prio == "warn" then o.prio = "info" end end
    end
end

function Briefing.GetOverride(mob, spellID)
    local byMob = Briefing.Overrides()[mob]
    return byMob and byMob[spellID]
end

-- prio nil = automatic; note nil/"" = none. Both empty: the entry goes away.
function Briefing.SetOverride(mob, spellID, prio, note)
    local all = Briefing.Overrides()
    if prio ~= nil and not Briefing.RANK[prio] then prio = nil end
    note = note and strtrim(note) or nil
    if note == "" then note = nil end
    all[mob] = all[mob] or {}
    if prio or note then
        all[mob][spellID] = { prio = prio, note = note }
    else
        all[mob][spellID] = nil
        if next(all[mob]) == nil then all[mob] = nil end
    end
    MK:Fire("BRIEFING_CHANGED")
end

-- Curated hint (build step 6: MK.BriefingHints, generated) and your override for a mob's spell.
local function Lookup(instanceID, name)
    local hints = MK.BriefingHints and MK.BriefingHints[instanceID]
    hints = hints and hints[name]
    local saved = Briefing.Overrides()[name]
    if not hints and not saved then return nil end
    return function(id) return hints and hints[id], saved and saved[id] end
end

-- Rows for the Briefing page: every mob of an instance with ability data (bosses last, else by name), then each of
-- its casts once (passives left out): { mob = name, boss = bool } and { mob, spell, auto, autoSource, override }.
-- auto = the priority without your override (data rules or a hint). usefulOnly: leaves out the casts Briefing ignores
-- unless you changed or noted them, and mobs with nothing left (most of the list: instants, nothing to do about them).
-- search: only mobs whose name matches (MobDB.NameMatches), each with all its casts.
function Briefing.AbilityRows(instanceID, usefulOnly, search)
    local mobs = {}
    for name in pairs(MK.MobAbilities and MK.MobAbilities[instanceID] or {}) do mobs[name] = true end
    for name in pairs(Briefing.LearnedMobs(instanceID)) do mobs[name] = true end
    local names, entries = {}, {}
    for name in pairs(mobs) do
        if MK.MobDB.NameMatches(name, search) then
            names[#names + 1] = name
            entries[name] = Briefing.FindEntry(name, instanceID)
        end
    end
    table.sort(names, function(a, b)
        local ba, bb = entries[a].boss == true, entries[b].boss == true
        if ba ~= bb then return bb end
        return a < b
    end)
    local rows = {}
    for _, name in ipairs(names) do
        local entry = entries[name]
        local hints = MK.BriefingHints and MK.BriefingHints[instanceID] and MK.BriefingHints[instanceID][name]
        local spells, seen = {}, {}
        for _, spell in ipairs(Briefing.EntrySpells(entry)) do
            if spell.kind ~= "passive" and not seen[spell.id] then
                seen[spell.id] = true
                local auto, source = Briefing.Priority(spell, hints and hints[spell.id], nil)
                local hint = hints and hints[spell.id]
                local override = Briefing.GetOverride(name, spell.id)
                if not usefulOnly or auto ~= "ignore" or override then
                    spells[#spells + 1] = { mob = name, spell = spell, auto = auto, autoSource = source,
                                            override = override,
                                            yours = override and override.prio and Briefing.Workable(spell, override.prio),
                                            seen = entry.seen and entry.seen[spell.id],
                                            hintNote = hint and hint.note ~= "" and hint.note or nil }
                end
            end
        end
        if #spells > 0 then
            rows[#rows + 1] = { mob = name, boss = entry.boss == true, stun = Abilities.StunText(entry) }
            for _, r in ipairs(spells) do rows[#rows + 1] = r end
        end
    end
    return rows
end

-- The mobs to brief: the planner's candidates (near, alive, hostile, out of combat, the Shift-hover selection if
-- any; marked or not) plus the target. Name: readable > learned (%t) > unique data name; nameless plates are counted
-- but never guessed. Icon: the mark the mob wears as far as Marking knows (our marks, learned marks).
-- Returns mobs (kill order: marked mobs by the Team ladder, then unmarked) and a summary.
function Briefing.Collect()
    local Plates = MK.Plates
    local recs, seenRec = {}, {}
    local candidates = Plates:GetCandidates()
    for _, rec in ipairs(candidates) do recs[#recs + 1], seenRec[rec] = rec, true end
    local target = UnitExists("target") and Plates:RecordFor("target")
    if target and not seenRec[target] and target.hostile and not target.dead and not target.player then
        recs[#recs + 1] = target
    end

    local iconOf = {}
    for icon, rec in pairs(MK.Learn.MobsByIcon()) do iconOf[rec] = icon end
    local ladderPos = {}
    for i, icon in ipairs(MK.Team:GetLadder()) do ladderPos[icon] = i end

    local instanceID = Plates.instanceID
    local summary = { total = #recs, unknown = 0, noData = {}, ignored = 0 }
    local mobs, byName = {}, {}
    for _, rec in ipairs(recs) do
        local name = MK.Learn.NameOf(rec)
        local entry, realName, hintsIn = Briefing.FindEntry(name, instanceID)
        if not name then
            summary.unknown = summary.unknown + 1
        elseif not entry then
            summary.noData[name] = (summary.noData[name] or 0) + 1
        else
            local spells, ignored = Briefing.MobSpells(entry, Lookup(hintsIn, realName))
            summary.ignored = summary.ignored + ignored
            local icon = iconOf[rec]
            local key = not icon and realName
            if key and byName[key] then
                byName[key].count = byName[key].count + 1
            else
                local mob = { name = realName, icon = icon, count = 1, spells = spells, boss = entry.boss == true,
                              rec = rec, seq = rec.seq or 0 }
                mobs[#mobs + 1] = mob
                if key then byName[key] = mob end
            end
        end
    end
    table.sort(mobs, function(a, b)
        local pa = a.icon and (ladderPos[a.icon] or 9) or 10
        local pb = b.icon and (ladderPos[b.icon] or 9) or 10
        if pa ~= pb then return pa < pb end
        if a.icon ~= b.icon then return (a.icon or 0) > (b.icon or 0) end
        return a.seq < b.seq
    end)
    return mobs, summary
end

-- The group as interrupters: { short, class, level, kit, tank } per living, connected member. You are the tank
-- (Bulwark is a tank's addon), read exactly from your spellbook and off-hand.
function Briefing.Roster()
    local list = {}
    for _, m in ipairs(MK.Team:Members()) do
        if m.alive then
            local isMe = m.unit == "player" or UnitIsUnit(m.unit, "player") == true
            local own = isMe and { known = NS.Utils.KnowsAny, shield = NS.Utils.HasShield() } or nil
            list[#list + 1] = { short = m.short or m.name, class = m.class, level = m.level, tank = isMe,
                                kit = Briefing.KitFor(m.class, m.level, own),
                                stun = Briefing.KitFor(m.class, m.level, own, "stun"),
                                tremor = Briefing.HasTremor(m.class, m.level, own) }
        end
    end
    return list
end

-- Collect + Assign: mobs (with assignments), summary, roster, members left over.
function Briefing.Plan()
    local mobs, summary = Briefing.Collect()
    local roster = Briefing.Roster()
    local left = Briefing.Assign(mobs, roster)
    return mobs, summary, roster, left
end

-- Chat text for the local print: {rtN} as the icon.
local function Display(text)
    return (text:gsub("{rt(%d)}", function(n) return Utils.IconText(tonumber(n)) end))
end
Briefing.Display = Display

local PRIO_COLOR = { must = "ffff5555", should = "ffffd100", info = "ff66ccff", dispel = "ffcc88ff" }

-- /bwk mark brief preview: what Briefing sees and would post, printed locally.
function Briefing.Preview()
    local mobs, summary, roster = Briefing.Plan()
    MK:Print(L["BRIEF_PREVIEW_HEADER"], summary.total)
    for _, mob in ipairs(mobs) do
        local parts = {}
        for _, item in ipairs(mob.spells) do
            local tags = {}
            if item.source ~= "data" then tags[#tags + 1] = L["BRIEF_SRC_" .. item.source] end
            if item.spell.anyhit then tags[#tags + 1] = L["BRIEF_ANY_HIT_MARK"]
            elseif item.spell.unstoppable then tags[#tags + 1] = L["BRIEF_UNSTOPPABLE_MARK"]
            elseif item.spell.nokick and item.spell.nostun then tags[#tags + 1] = L["BRIEF_NO_KICK_STUN_MARK"]
            elseif item.spell.nokick then tags[#tags + 1] = L["BRIEF_NO_KICK_MARK"] end
            if item.totem then tags[#tags + 1] = L["BRIEF_TREMOR_MARK"] end
            if item.dispel then tags[#tags + 1] = string.format(L["BRIEF_DISPEL_MARK"], item.dispel.who.short) end
            parts[#parts + 1] = string.format("|c%s%s|r %s%s", PRIO_COLOR[item.prio], L["BRIEF_PRIO_" .. item.prio],
                SpellName(item.spell.id), #tags > 0 and (" (" .. table.concat(tags, ", ") .. ")") or "")
        end
        local label = Display(Briefing.MobLabel(mob)) .. (mob.boss and (" " .. L["BRIEF_BOSS"]) or "")
        print("  " .. label .. ": " .. (#parts > 0 and table.concat(parts, ", ") or L["BRIEF_NOTHING_TO_KICK"]))
    end
    local names = {}
    for name, n in pairs(summary.noData) do names[#names + 1] = n > 1 and string.format(L["BRIEF_COUNT"], n, name) or name end
    table.sort(names)
    if #names > 0 then print("  " .. string.format(L["BRIEF_NO_DATA"], table.concat(names, ", "))) end
    if summary.unknown > 0 then print("  " .. string.format(L["BRIEF_UNKNOWN"], summary.unknown)) end
    local can, cannot = {}, {}
    for _, m in ipairs(roster) do
        if m.kit then
            local text = string.format("%s, %d s", SpellName(m.kit.id), m.kit.cd)
            if m.stun and m.stun ~= m.kit then text = string.format("%s; %s, %d s", text, SpellName(m.stun.id), m.stun.cd) end
            can[#can + 1] = string.format("%s (%s)", Utils.ClassColored(m.short, m.class), text)
        else
            cannot[#cannot + 1] = Utils.ClassColored(m.short, m.class)
        end
    end
    print("  " .. string.format(L["BRIEF_INTERRUPTERS"], #can > 0 and table.concat(can, ", ") or L["BRIEF_NONE"]))
    if #cannot > 0 then print("  " .. string.format(L["BRIEF_NO_KIT"], table.concat(cannot, ", "))) end
    local lines = Briefing.BuildLines(mobs)
    if #lines == 0 then
        print("  " .. L["BRIEF_NOTHING"])
    else
        print("  " .. L["BRIEF_WOULD_POST"])
        for _, l in ipairs(lines) do print("    " .. Display(MK.Team.ColorNames(l))) end
    end
end

-- /bwk mark brief: post it. Out of combat only (the plan is for the pull; in a boss fight chat is blocked anyway).
-- Returns the lines sent (or printed, solo), nil if nothing went out.
function Briefing.Post()
    if InCombatLockdown() then
        MK:Print(L["BRIEF_IN_COMBAT"])
        return nil
    end
    local mobs, summary = Briefing.Plan()
    local lines = Briefing.BuildLines(mobs)
    if #lines == 0 then
        MK:Print(L["BRIEF_NOTHING"])
        if summary.unknown > 0 then MK:Print(L["BRIEF_UNKNOWN"], summary.unknown) end
        return nil
    end
    MK.Team:Send(lines)
    return lines
end

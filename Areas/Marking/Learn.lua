local ADDON_NAME, NS = ...
local MK = NS.Marking

-- Real mob names and marks inside dungeons (kb/addons/Bulwark.md, "Research: real mob names..."). Names and marks are
-- secret to addons there, but the chat client fills in "%t" itself: the target's name, prefixed with its raid mark as
-- {rtN}. On every hostile target change we whisper ourselves "%t" and read the echo, which is plain text outside boss
-- encounters [in-game 2026-11-14: out of combat and in trash combat; every addon send blocked during an encounter].
-- The whispers never show: a chat filter discards them, which also skips the whisper sound and the reply target.
-- A loophole Blizzard may close: everything falls back to the offline data names (rec.dataName).
local Learn = MK:RegisterModule("Learn")
local Utils = MK.Utils

local TAG = "BWK~"             -- sent "BWK~<n>~%t"; the echo reads "BWK~<n>~{rt4}Twilight Grunt"
local MIN_GAP = 0.25           -- seconds between whispers (a burst of Tab presses sends the last target only)
local PICK_GAP = 0.1            -- the same for the pick key: each mob counts, and a sweep over a pack is quick
local PICK_AGAIN = 2            -- no second question about a mob within this time (several wheel notches on it)
local PENDING_TTL = 10         -- an echo later than this is ignored

local seq, lastSend = 0, -math.huge
local retryQueued = false
local inEncounter = false
local markEpoch = 0            -- +1 on every mark change: worth asking the current target again
local pending = {}             -- [n] = { rec, epoch, at }

-- =========================================================================
-- Pure part (tests drive it directly)
-- =========================================================================

-- "BWK~12~{rt4}Twilight Grunt" -> 12, 4, "Twilight Grunt". icon 0 = unmarked. nil if it isn't ours. A name of ""
-- or "<no target>" (the target was gone when the client sent it) comes back as nil.
function Learn.Parse(text)
    if type(text) ~= "string" or Utils.IsSecret(text) then return nil end
    local n, rest = text:match("^BWK~(%d+)~(.*)$")
    if not n then return nil end
    local icon = 0
    local tag, after = rest:match("^{([^}]*)}(.*)$")
    if tag then
        local tags = ICON_TAG_LIST
        local word = tag:lower()
        icon = tonumber(word:match("^rt(%d)$"))
            or (type(tags) == "table" and (tags[word] or tags[(word:gsub("sh+", "s"))])) or 0   -- "{shkull}": drunk, below
        rest = after
    end
    local name = strtrim(rest)
    if name == "" or name:sub(1, 1) == "<" then name = nil end
    return tonumber(n), icon, name
end

function Learn.IsOurs(text)
    return type(text) == "string" and not Utils.IsSecret(text) and text:find("^BWK~%d+~") ~= nil
end

-- Drunk, the client slurs what you say, our whisper too: some s become sh, and " ...hic!" may follow (SLURRED_SPEECH
-- [data]); "Skeletal Shervant" and "Crimson Guardsman ...hic!" were saved as mobs [in-game 2026-12-25]. No API tells
-- whether you're drunk, and plenty of real names have an sh. So a name counts as heard right when it's known, or has
-- nothing that slurring leaves behind; else the one known name it can be a slur of; else it's shown but not saved
-- (sure = false): the damage meter gives the clean name after the pull.
local HIC = "...hic!"

-- "Skeletal Shervant ...hic!" -> "Skeletal Shervant", true
function Learn.StripHic(name)
    local slurred = _G["SLURRED_SPEECH"]
    local suffix = strtrim(((type(slurred) == "string" and slurred or HIC):gsub("%%s", "")))
    if suffix ~= "" and #name > #suffix and name:sub(-#suffix) == suffix then
        return strtrim(name:sub(1, -#suffix - 1)), true
    end
    return name, false
end

-- The same for a name and every slur of it.
function Learn.SlurKey(name)
    return (name:lower():gsub("sh+", "s"))
end

local dataNames = {}    -- [instanceID] = { [name] = true }, from both data files (built once per instance)
local function DataNames(instanceID)
    if not instanceID then return {} end
    if not dataNames[instanceID] then
        local set = {}
        for _, variants in pairs(MK.InstanceMobs and MK.InstanceMobs[instanceID] or {}) do
            for _, v in ipairs(variants) do
                local row = MK.Rules.ParseVariant(v)
                if row and row.name then set[row.name] = true end
            end
        end
        for name in pairs(MK.MobAbilities and MK.MobAbilities[instanceID] or {}) do set[name] = true end
        dataNames[instanceID] = set
    end
    return dataNames[instanceID]
end

function Learn.IsDataName(instanceID, name) return DataNames(instanceID)[name] == true end

-- heard: a name from the whisper; saved: the zone's name entries. Returns the name to use, and whether it's sure.
function Learn.Sober(heard, instanceID, saved)
    local data = DataNames(instanceID)
    saved = saved or {}
    local name, hic = Learn.StripHic(heard)
    if data[name] or saved[name] then return name, true end
    local key = Learn.SlurKey(name)
    if not hic and not name:lower():find("sh", 1, true) then return name, true end
    local match
    for _, set in ipairs({ data, saved }) do
        for known in pairs(set) do
            if known ~= match and Learn.SlurKey(known) == key then
                if match then return name, false end    -- could be either
                match = known
            end
        end
    end
    if match then return match, true end
    return name, false
end

-- The name a mob goes by in announcements: readable name (open world), learned name, unique offline data name.
function Learn.NameOf(rec)
    return rec.name or rec.learnedName or rec.dataName
end

-- =========================================================================
-- Who wears which icon. Two sources, the newest wins: icons our keys put on a plate (Planner.placed/placedAt, from
-- SetRaidTarget) and marks learned from the echo (anyone's, Learn.claims). A unit wears one icon, an icon sits on
-- one unit. Learned marks outlive later mark changes (marking the rest of the pack mustn't forget someone else's
-- skull) but are only used while still plausible: the icon is still in use and the mob's plate still shows an icon.
-- A swap between two marked mobs by someone else stays unseen until you target one of them again.
-- =========================================================================
Learn.claims = {}   -- [icon] = { rec = plate record, at = GetTime() } latest learned claim per icon

-- A mob was seen wearing `icon` (0 = none) at `at`: it no longer wears any other icon we thought it did.
function Learn.Claim(rec, icon, at)
    for i, c in pairs(Learn.claims) do
        if c.rec == rec then Learn.claims[i] = nil end
    end
    if icon and icon > 0 then Learn.claims[icon] = { rec = rec, at = at } end
end

-- Our key just put `icon` on `rec` (Planner's SetRaidTarget hook): older learned claims for either are void.
function Learn.Superseded(rec, icon)
    if rec then Learn.Claim(rec, 0) end
    if icon and icon > 0 then Learn.claims[icon] = nil end
end

-- The newest known wearer of an icon: rec (alive or dead), false (ours, on a unit without a plate) or nil; and
-- "ours" or "learned".
function Learn.Wearer(icon)
    local P = MK.Planner
    local placed, claim = P.placed[icon], Learn.claims[icon]
    if placed ~= nil and not (claim and claim.at > (P.placedAt[icon] or 0)) then return placed, "ours" end
    if claim then return claim.rec, "learned" end
    return nil
end

-- Whether some unit wears the icon (readable, [in-game] run 3). Unknown counts as in use (never rules one out).
local function IconInUse(icon)
    local ok, nextFree = pcall(GetNextAvailableRaidTargetMarkerIndex, icon, false, false, true)
    if not ok or Utils.IsSecret(nextFree) or type(nextFree) ~= "number" then return true end
    return nextFree ~= icon
end

-- The living mob wearing each icon: [icon] = rec. A mob claimed for two icons counts for its newest only.
function Learn.MobsByIcon()
    local Plates, P, list = MK.Plates, MK.Planner, {}
    for icon = 1, 8 do
        local rec, kind = Learn.Wearer(icon)
        if rec and not rec.dead and Plates.records[rec.token] == rec and Plates:IsMarked(rec.token)
            and IconInUse(icon) then
            local at = (kind == "ours") and (P.placedAt[icon] or 0) or Learn.claims[icon].at
            table.insert(list, { icon = icon, rec = rec, at = at })
        end
    end
    table.sort(list, function(a, b) return a.at > b.at end)
    local byIcon, used = {}, {}
    for _, c in ipairs(list) do
        if not used[c.rec] then byIcon[c.icon], used[c.rec] = c.rec, true end
    end
    return byIcon
end

-- =========================================================================
-- Shell
-- =========================================================================

-- Learning needs: the option on, no boss fight (sends are blocked and Blizzard shows an error), a hostile mob with a
-- plate whose name isn't readable anyway, and nothing learned for it since the last mark change.
local function Wanted(rec)
    if not rec or rec.player or not rec.hostile or rec.dead then return false end
    if rec.name then return false end   -- open world: the name is readable, no whisper needed
    return rec.learnedName == nil or rec.learnedEpoch ~= markEpoch
end

local function CanAsk()
    return MK.isEnabled and MK:Get("learnNames") and not inEncounter and not NS.Utils.ChatRestricted()
end

-- Whispers ourselves code ("%t" or "%f"), which the client turns into the name of the unit it stands for: rec.
local function Ask(rec, code)
    local me = MK.Team.FullName("player")
    if not me then return end
    seq = seq + 1
    pending[seq] = { rec = rec, epoch = markEpoch, at = GetTime(), focus = code == "%f" }
    lastSend = GetTime()
    local ok, err = pcall(C_ChatInfo.SendChatMessage, TAG .. seq .. "~" .. code, "WHISPER", nil, me)
    if not ok then
        pending[seq] = nil
        MK:Debug("learn: send failed (%s)", tostring(err))
    end
end

-- The pick key (Picker.lua) just made rec the focus: learn its name from "%f". Too soon after the last whisper: asked a
-- moment later, if it's still the focus.
function Learn:TryFocus(rec)
    if not CanAsk() or rec.name or rec.learnedName or rec.dead or MK.Plates.records[rec.token] ~= rec then return end
    for _, p in pairs(pending) do
        if p.rec == rec and GetTime() - p.at < PICK_AGAIN then return end
    end
    local wait = lastSend + PICK_GAP - GetTime()
    if wait > 0 then
        C_Timer.After(wait, function() if MK.Picker.FocusIs(rec) then Learn:TryFocus(rec) end end)
        return
    end
    Ask(rec, "%f")
end

function Learn:Try()
    if not CanAsk() then return end
    if not UnitExists("target") then return end
    local rec = MK.Plates:RecordFor("target")
    if not Wanted(rec) then return end
    local wait = lastSend + MIN_GAP - GetTime()
    if wait > 0 then
        if not retryQueued then
            retryQueued = true
            C_Timer.After(wait, function() retryQueued = false; Learn:Try() end)
        end
        return
    end
    Ask(rec, "%t")
end

local function OnEcho(text)
    local n, icon, name = Learn.Parse(text)
    local entry = n and pending[n]
    if not entry then return end
    pending[n] = nil
    local rec = entry.rec
    if GetTime() - entry.at > PENDING_TTL or MK.Plates.records[rec.token] ~= rec then return end   -- plate gone/reused
    if not name then return end
    local heard, sure = name, nil
    name, sure = Learn.Sober(heard, MK.Plates.instanceID, MK:GetZoneMobs(MK.Plates.zone).names)
    rec.learnedName = name
    -- "%t" also tells the mark (none = not marked). Whether "%f" does isn't known: only a mark it shows counts, and the mob
    -- is asked about again once you target it.
    local marks = not entry.focus or icon > 0
    if marks then rec.learnedIcon, rec.learnedEpoch = icon, entry.epoch end
    rec.learnedUnsure = not sure or nil     -- MobDB doesn't save it
    MK.Plates.Identify(rec)            -- its own type, immunities and boss flag instead of the body's
    if marks then Learn.Claim(rec, icon, entry.at) end   -- the time it was asked: a mark change after that is newer
    if entry.focus then MK:Print(MK.L["PICK_LEARNED"], name) end
    if name ~= heard or not sure then MK:Debug("learn: heard \"%s\"%s", heard, sure and "" or " (not sure, not saved)") end
    MK:Debug("learn: %s = %s%s", rec.token, name, icon > 0 and (" (mark " .. icon .. ")") or "")
    MK:Fire("MOB_LEARNED", rec)
end

-- =========================================================================
-- Damage meter (kb/addons/Bulwark.md: [in-game] 2 s after a pull, EnemyDamageTaken lists one row per creature type
-- fought, with a plain name and creature ID, inside dungeons). It can't say which plate was which, so names from it
-- only go into the mob database: matched to the offline data by name, which gives the body (model) and power type,
-- hence the same signature a plate of that mob has.
-- =========================================================================
local POWER_TOKENS = { R = "RAGE", M = "MANA" }

-- The offline data rows for a name in an instance, one per body (model) it uses, by model ID (a stable order):
-- { { model, power token, boss, minimum level, critter }, ... }. Empty if unknown.
function Learn.DataByName(instanceID, name)
    local mobs = instanceID and MK.InstanceMobs and MK.InstanceMobs[instanceID]
    local found = {}
    if not mobs or not MK.Rules.ParseVariant then return found end
    for model, variants in pairs(mobs) do
        for _, v in ipairs(variants) do
            local row = MK.Rules.ParseVariant(v)
            if row and row.name == name then
                table.insert(found, { model = model, power = POWER_TOKENS[row.p], boss = row.boss, level = row.lo,
                    critter = row.t == "C" })
                break
            end
        end
    end
    table.sort(found, function(a, b) return a.model < b.model end)
    return found
end

-- One meter row -> AdoptName arguments: the signatures of every body the name uses, the rules' priority, a level.
-- classification ("elite", "normal", ...) is readable; the data's boss flag wins (either data file).
function Learn.FromMeterRow(instanceID, name, classification)
    local rows = Learn.DataByName(instanceID, name)
    local first = rows[1]
    local facts = MK.Plates.FactsByName(instanceID, name)
    local tier = (facts and facts.boss) and "boss" or classification or "normal"
    local sigs = {}
    for _, d in ipairs(rows) do table.insert(sigs, MK.Rules.Signature(nil, tier, d.power, d.model)) end
    local role = MK.Abilities.Role(name, instanceID, MK.Rules.RoleFromPower(first and first.power))
    local prio = MK.Rules.RoleTierPrio(role, tier)
    return sigs, prio, first and first.level
end

-- Is this EnemyDamageTaken row a player rather than a mob? A mind-controlled group member is hostile, so the group's
-- hits on them put them in the enemy list (Krol'dok Stronghold, "Dragon Thunder" recorded as a mob, 2026-11-22).
-- Mobs carry a creature ID [in-game: every probed row had one]; players never do (Blizzard_DamageMeter's
-- DamageMeterEntry: isCreature = sourceCreatureID ~= nil) [in-game 2026-12-22: a charmed paladin's row had none]. Also: a readable Player- GUID, or a group member's name.
function Learn.IsPlayerRow(src)
    if src.isLocalPlayer == true then return true end
    local id = src.sourceCreatureID
    if Utils.IsSecret(id) or id == nil then return true end
    local guid = src.sourceGUID
    if type(guid) == "string" and not Utils.IsSecret(guid) and guid:find("^Player%-") then
        return true
    end
    local name = src.name
    for _, m in ipairs(MK.Team:Members()) do
        if name == m.short or name == m.name then return true end
    end
    return false
end

-- A critter by the offline data (every body the name uses has creature type C). Area damage puts critters in the
-- enemy list too (Maraudon "Snake", level 1, 2026-11-27); they aren't worth an entry.
function Learn.IsCritter(instanceID, name)
    local rows = Learn.DataByName(instanceID, name)
    if #rows == 0 then return false end
    for _, d in ipairs(rows) do if not d.critter then return false end end
    return true
end

function Learn:ReadMeter()
    if not MK.isEnabled or not MK:Get("learnNames") or not MK.Plates.inInstance or InCombatLockdown() then return 0 end
    local meter, E = C_DamageMeter, Enum
    if not (meter and meter.GetCombatSessionFromType and E and E.DamageMeterSessionType and E.DamageMeterType) then return 0 end
    local ok, session = pcall(meter.GetCombatSessionFromType, E.DamageMeterSessionType.Current,
        E.DamageMeterType.EnemyDamageTaken)
    if not ok or Utils.IsSecret(session) or type(session) ~= "table" then return 0 end
    local sources = session.combatSources
    if Utils.IsSecret(sources) or type(sources) ~= "table" then return 0 end
    local added = 0
    for _, src in ipairs(sources) do
        local name = type(src) == "table" and not Utils.IsSecret(src) and src.name
        if type(name) == "string" and not Utils.IsSecret(name) and name ~= "" and not Learn.IsPlayerRow(src)
            and not Learn.IsCritter(MK.Plates.instanceID, name) then
            local class = src.classification
            if Utils.IsSecret(class) or type(class) ~= "string" then class = nil end
            local sigs, prio, level = Learn.FromMeterRow(MK.Plates.instanceID, name, class)
            if MK.MobDB:AdoptName(name, sigs, prio, level) then added = added + 1 end
        end
    end
    if added > 0 then MK:Debug("learn: %d name(s) from the damage meter", added) end
    return added
end

-- Hide our whispers in every chat frame (both the outgoing echo and the copy we receive).
local FILTER_EVENTS = { "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM" }
local function Filter(_, _, msg, ...)
    if Learn.IsOurs(msg) then return true end
    return false, msg, ...
end

local markRetry = false
local frame = CreateFrame("Frame", "BWK_LearnFrame")
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_TARGET_CHANGED" then
        Learn:Try()
    elseif event == "CHAT_MSG_WHISPER_INFORM" then
        OnEcho((...))
    elseif event == "RAID_TARGET_UPDATE" then
        markEpoch = markEpoch + 1
        -- The current target may have just been marked: learn its mark once the burst of updates settles.
        if not markRetry then
            markRetry = true
            C_Timer.After(0.3, function() markRetry = false; Learn:Try() end)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        -- The meter's session is secret in combat; 2 s after it worked in-game.
        C_Timer.After(2, function()
            Learn:ReadMeter()
            if MK.Briefing then MK.Briefing.ReadMeter() end   -- casts seen in play (Briefing step 5)
        end)
    elseif event == "ENCOUNTER_START" then
        inEncounter = true
    elseif event == "ENCOUNTER_END" or event == "PLAYER_ENTERING_WORLD" then
        inEncounter = false
        if event == "PLAYER_ENTERING_WORLD" then wipe(pending) end
    end
end)

function Learn:OnEnable()
    for _, ev in ipairs({ "PLAYER_TARGET_CHANGED", "CHAT_MSG_WHISPER_INFORM", "RAID_TARGET_UPDATE",
        "ENCOUNTER_START", "ENCOUNTER_END", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED" }) do
        frame:RegisterEvent(ev)
    end
    local util = ChatFrameUtil
    if util and util.AddMessageEventFilter then
        for _, ev in ipairs(FILTER_EVENTS) do util.AddMessageEventFilter(ev, Filter) end
    end
end

function Learn:OnDisable()
    frame:UnregisterAllEvents()
    local util = ChatFrameUtil
    if util and util.RemoveMessageEventFilter then
        for _, ev in ipairs(FILTER_EVENTS) do util.RemoveMessageEventFilter(ev, Filter) end
    end
    wipe(pending)
end

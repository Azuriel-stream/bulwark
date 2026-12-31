local ADDON_NAME, NS = ...
local L, Utils, Gear, Bank = NS.L, NS.Utils, NS.GearAudit, NS.GearBank

-- Boss gear (user, 2026-12-31; kb/addons/Bulwark-Utilities.md "Boss gear"): an Audit tile that puts on the resistance set for
-- the boss in front of you, and one that changes back after the kill. Gear can't change in combat, so all of it happens
-- before the pull. Data/BossSchools.lua says which school; the player decides per boss (BossGearPage.lua).
--
-- Which boss: its name, which Marking learns when you target it (the game's own chat fills in "%t"; UnitName is secret inside
-- instances). Not targeted yet, or Marking off, raids only: Blizzard's boss flag + the body (model file) + who is dead already.
-- After a wipe the encounter itself says it.
local BossGear = NS:RegisterModule("BossGear", "utilities")

NS.DefaultCharConfig.bossGear = {
    choice = {},        -- [encounter ID] = set name, or false = "no change"; nil = the suggestion
    kills = {},         -- [encounter ID] = time() of the kill
    -- back = name of the last set worn that isn't for a boss
}
local KILL_TIME = 12 * 3600         -- own kills count this long (the raid lock is asked as well)

local seen = {}         -- [unit token] = body of the boss it shows; false = a boss, body not read yet
local wiped             -- encounter ID after a wipe
local owed              -- { set = key, id = encounter ID } after a kill: time to change back
local test              -- "wear" / "back": /bwk utilities boss test

local function cfg() return NS.char.bossGear end

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end

local byID, placeOf = {}, {}
for _, place in ipairs(NS.BossSchools) do
    for i, enc in ipairs(place) do
        enc.order = i
        byID[enc.id], placeOf[enc.id] = enc, place
    end
end
BossGear.byID = byID

function BossGear.PlaceByKey(key)
    for _, place in ipairs(NS.BossSchools) do if place.key == key then return place end end
end

local function Changed()
    NS:Fire("PREPARE_CHANGED")      -- the suggested list has these sets
    NS.AuditScanner:Queue()
end

---------------------------------------------------------------------------------------------------------------
-- Which set for which boss
---------------------------------------------------------------------------------------------------------------

local function SetByKey(key)
    if type(key) ~= "string" then return nil end
    for _, set in ipairs(Gear.Sets()) do if not set.current and set.key == key then return set end end
end

-- The resistance set of a school: the one marked so on the Gear page.
function BossGear.ResistanceSet(school)
    for _, set in ipairs(Gear.Sets()) do
        local c = NS.char.gear.sets[set.key]
        if not set.current and not Bank:IsIgnored(set.key) and type(c) == "table" and c.purpose == "resistance"
            and (c.school or "fire") == school then return set end
    end
end

-- The player's choice: set name, false ("no change") or nil (the suggestion). A set that no longer exists = nil.
function BossGear:Choice(enc)
    local choice = cfg().choice[enc.id]
    if type(choice) == "string" and not SetByKey(choice) then return nil end
    return choice
end

function BossGear:Choose(enc, choice)
    cfg().choice[enc.id] = choice
    Changed()
end

-- The set for a boss, or nil: nothing to change.
function BossGear:SetFor(enc)
    local choice = self:Choice(enc)
    if choice == false then return nil end
    if choice then return SetByKey(choice) end
    return enc.on and BossGear.ResistanceSet(enc.school) or nil
end

-- Names of the sets a place asks for, in boss order (Prepare.lua suggests bringing them).
function BossGear:SetsFor(placeKey)
    local list, have = {}, {}
    for _, enc in ipairs(BossGear.PlaceByKey(placeKey) or {}) do
        local set = self:SetFor(enc)
        if set and not have[set.key] then
            have[set.key] = true
            list[#list + 1] = set.key
        end
    end
    return list
end

-- How many pieces of the set wait in the bags, and how many aren't with you.
local function Loose(set)
    local bags, away = 0, 0
    for _, item in pairs(Gear.Items(set)) do
        if item.where == "bags" then bags = bags + 1 elseif item.where ~= "worn" then away = away + 1 end
    end
    return bags, away
end

---------------------------------------------------------------------------------------------------------------
-- Which boss
---------------------------------------------------------------------------------------------------------------

-- The place you're in (an entry of NS.BossSchools), its map ID and difficulty; nil elsewhere.
local function Here()
    local ok, kind, difficulty, instance = pcall(function()
        local _, k, d, _, _, _, _, id = GetInstanceInfo()
        return k, d, id
    end)
    if not ok or type(instance) ~= "number" or Utils.IsSecret(instance) then return nil end
    for _, place in ipairs(NS.BossSchools) do
        if place.instance == instance then return place, instance, difficulty end
    end
    if kind == "party" then
        local place = BossGear.PlaceByKey("dungeons")
        for _, enc in ipairs(place) do if enc.instance == instance then return place, instance, difficulty end end
    end
end

local function IsDead(enc, instance, difficulty)
    local at = cfg().kills[enc.id]
    if type(at) == "number" and time() - at < KILL_TIME then return true end
    local done = C_RaidLocks and Call(C_RaidLocks.IsEncounterComplete, instance, enc.id, difficulty)
    return not Utils.IsSecret(done) and done == true
end

local function HasBody(enc, body)
    for _, b in ipairs(enc.body or {}) do if b == body then return true end end
    return false
end

-- The boss a body belongs to; sure = no other boss of the raid has that body.
local function Match(place, body, instance, difficulty)
    local listed, first = 0, nil
    for _, enc in ipairs(place) do
        if HasBody(enc, body) then
            listed = listed + 1
            if not first and not IsDead(enc, instance, difficulty) and (not enc.after or IsDead(byID[enc.after], instance, difficulty)) then
                first = enc
            end
        end
    end
    if listed > 0 then return first, listed == 1 end
    for _, enc in ipairs(place) do
        if enc.unknown and not IsDead(enc, instance, difficulty) and IsDead(byID[enc.after], instance, difficulty) then return enc, true end
    end
end

-- The boss a mob's name belongs to (`names` = its NPCs' names where they differ from the encounter's), compared the way
-- Marking does: drunk, the whisper comes back slurred.
local function BossByName(place, instance, difficulty, name)
    local key = NS.Marking.Learn.SlurKey(name)
    local function Is(n) return NS.Marking.Learn.SlurKey(n) == key end
    for _, enc in ipairs(place) do
        local same = Is(enc.name)
        for _, n in ipairs(enc.names or {}) do same = same or Is(n) end
        if same and (not enc.instance or enc.instance == instance) then
            return (not enc.after or IsDead(byID[enc.after], instance, difficulty)) and enc or nil
        end
    end
end

-- A mob's name, if Marking runs and knows it: whispered by the game's chat ("%t", Marking/Learn.lua) once you targeted
-- the mob, or the only one its data allows (`guess`).
local function NameOf(rec)
    if not rec or rec.dead or not NS:IsAreaRunning("marking") then return nil end
    local name = rec.name or rec.learnedName
    return name or rec.dataName, name == nil
end

-- The boss in front of you: the target if there is no doubt, else the first in kill order of all bosses in view. A name says it for
-- sure, a body only if no other boss has it. After a wipe: the one you wiped on, unless it's clearly another one.
local function CurrentBoss(place, instance, difficulty)
    local plates = NS.Marking.Plates
    local again = wiped and placeOf[wiped] == place and (not byID[wiped].instance or byID[wiped].instance == instance) and byID[wiped] or nil
    local first, firstBody
    local function Take(enc, body)
        if enc and (not first or enc.order < first.order) then first, firstBody = enc, body end
    end
    -- boss, sure
    local function Who(rec, body)
        local name, guess = NameOf(rec)
        local enc = name and BossByName(place, instance, difficulty, name)
        if enc or (name and not guess) then return enc, true end    -- a name that is no boss here: whatever its body
        if body then return Match(place, body, instance, difficulty) end
    end
    if UnitExists("target") then
        local body = seen.target
        local enc, sure = Who(plates:RecordFor("target"), body)
        if enc and sure then return enc end
        Take(enc, body)
    end
    for token, rec in pairs(plates.records) do Take((Who(rec, seen[token])), seen[token]) end
    for token, body in pairs(seen) do               -- Marking is off: no records
        if token ~= "target" and not plates.records[token] then Take((Who(nil, body)), body) end
    end
    if again and (not first or HasBody(again, firstBody)) then return again end
    return first
end

local function ReadUnit(token)
    seen[token] = nil
    local place = Here()
    if not (place and place.instance and UnitExists(token)) then return end
    local boss, dead = Call(UnitIsBossMob, token), Call(UnitIsDead, token)
    if Utils.IsSecret(boss) or boss ~= true or (not Utils.IsSecret(dead) and dead == true) then return end
    local mine = {}
    seen[token] = false
    BossGear.reading = BossGear.reading or {}
    BossGear.reading[token] = mine
    NS.Marking.Plates.ReadBody("boss:" .. token, token, function(body)
        if BossGear.reading[token] ~= mine then return end      -- another unit by now
        seen[token] = body
        NS.AuditScanner:Queue()
    end)
end

local function Forget(token)
    seen[token] = nil
    if BossGear.reading then BossGear.reading[token] = nil end
end

local function ReadAll()
    for token in pairs(seen) do Forget(token) end
    ReadUnit("target")
    for i = 1, 40 do ReadUnit("nameplate" .. i) end
end

---------------------------------------------------------------------------------------------------------------
-- The tile
---------------------------------------------------------------------------------------------------------------

local function IsResistance(key)
    local c = NS.char.gear.sets[key]
    return type(c) == "table" and c.purpose == "resistance"
end

-- Remembers the last set worn that isn't meant for a boss here: the one to change back into.
local function NoteWorn(place)
    local forBoss = {}
    for _, enc in ipairs(place) do
        local set = BossGear:SetFor(enc)
        if set then forBoss[set.key] = true end
    end
    for _, set in ipairs(Gear.Sets()) do
        if set.worn and not set.current and not forBoss[set.key] and not IsResistance(set.key) then
            cfg().back = set.key
            return
        end
    end
end

-- Never a resistance set: one may have been remembered before it was marked as such (user's saved data, 2026-12-31).
local function BackSet()
    for _, key in ipairs({ cfg().back or false, Bank:DefaultSet() or false }) do
        local set = key and not IsResistance(key) and SetByKey(key)
        if set then return set end
    end
end

-- After a kill the next boss in the raid may want the same set: no changing back and forth.
local function NextWants(place, instance, difficulty, key)
    if not place.instance then return false end
    for _, enc in ipairs(place) do
        if not IsDead(enc, instance, difficulty) then
            local set = BossGear:SetFor(enc)
            return set ~= nil and set.key == key
        end
    end
    return false
end

local function Wear(enc, set, sample)
    local bags, away = Loose(set)
    if bags == 0 and not sample then return nil end
    local detail = string.format(L["BG_TILE_WEAR"], enc.name, L["SCHOOL_" .. enc.school], enc.share, set.name)
    if away > 0 then detail = detail .. " " .. string.format(L["BG_TILE_AWAY"], away) end
    local c = NS.char.gear.sets[set.key]
    local effect = bags > 0 and IsResistance(set.key) and c.school == enc.school and NS.GearAdvice.Effect(set, enc.school, true)
    if effect then detail = detail .. " " .. effect .. "." end
    return { kind = "wear", set = set, icon = set.icon, detail = detail }
end

local function Back(set, sample)
    if not set or ((Loose(set)) == 0 and not sample) then return nil end
    return { kind = "back", set = set, icon = set.icon, detail = string.format(L["BG_TILE_BACK"], set.name) }
end

-- The first boss with a set you have with you (else any set), for trying it out anywhere.
local function TestTile()
    if test == "back" then return Back(BackSet(), true) end
    local boss, gear
    for _, place in ipairs(NS.BossSchools) do
        for _, enc in ipairs(place) do
            local set = BossGear:SetFor(enc)
            local here = set and (Loose(set)) > 0
            if set and (here or not boss) then boss, gear = enc, set end
            if here then
                NoteWorn(place)
                return Wear(enc, set, true)
            end
        end
    end
    if boss then
        NoteWorn(placeOf[boss.id])
        return Wear(boss, gear, true)
    end
end

-- { kind = "wear" | "back", set =, icon =, detail = } or nil. Called by Scanner.GearWarnings, out of combat.
function BossGear:Reminder()
    if not NS:IsAreaRunning("utilities") then return nil end
    if test then return TestTile() end
    local place, instance, difficulty = Here()
    if not place or Call(UnitIsDeadOrGhost, "player") == true then return nil end
    NoteWorn(place)
    local enc = CurrentBoss(place, instance, difficulty)
    local set = enc and self:SetFor(enc)
    if set then return Wear(enc, set) end
    if not owed or NextWants(place, instance, difficulty, owed.set) then return nil end
    local back = BackSet()
    return back and back.key ~= owed.set and Back(back) or nil
end

function BossGear:Click(tile)
    if InCombatLockdown() then return end
    Bank:Equip(tile.set)
    if test then
        test = test == "wear" and BackSet() and "back" or nil
        if not test then NS:Print("%s", L["BG_TEST_OFF"]) end
    end
    NS.AuditScanner:Queue()
end

---------------------------------------------------------------------------------------------------------------
-- /bwk utilities boss [test]
---------------------------------------------------------------------------------------------------------------

function BossGear:ToggleTest()
    test = not test and "wear" or nil
    if test and not TestTile() then
        test = nil
        NS:Print("%s", L["BG_TEST_NO_SET"])
        return
    end
    NS:Print("%s", test and L["BG_TEST_ON"] or L["BG_TEST_OFF"])
    NS.AuditScanner:Queue()
end

-- What the reminder sees right now, for finding out why a tile is or isn't there.
function BossGear:Report()
    local place, instance, difficulty = Here()
    if not place then NS:Print("%s", L["BG_NOT_HERE"]) return end
    local dead = {}
    for _, enc in ipairs(place) do
        if place.instance and IsDead(enc, instance, difficulty) then dead[#dead + 1] = enc.name end
    end
    local boss = CurrentBoss(place, instance, difficulty)
    local set = boss and self:SetFor(boss)
    NS:Print(L["BG_REPORT"], NS.Prepare.PlaceName(place.key), boss and boss.name or L["BG_NOBODY"], set and set.name or L["BG_NO_CHANGE"])
    print("  " .. string.format(L["BG_REPORT_DEAD"], #dead > 0 and table.concat(dead, ", ") or "-"))
    for token, body in pairs(seen) do
        local name = NameOf(NS.Marking.Plates:RecordFor(token))
        print(string.format("  %s: %s, body %s", token, name or "no name", body and tostring(body) or "not read"))
    end
end

---------------------------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------------------------

local EVENTS = { "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "PLAYER_TARGET_CHANGED", "PLAYER_ENTERING_WORLD",
                 "PLAYER_REGEN_ENABLED", "ENCOUNTER_START", "ENCOUNTER_END", "EQUIPMENT_SETS_CHANGED" }
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, arg1, _, _, _, success)
    if event == "NAME_PLATE_UNIT_ADDED" then
        ReadUnit(arg1)
        return
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        if seen[arg1] == nil then return end
        Forget(arg1)
    elseif event == "PLAYER_TARGET_CHANGED" then
        ReadUnit("target")
    elseif event == "ENCOUNTER_START" then
        wiped, owed = nil, nil
        return
    elseif event == "ENCOUNTER_END" then
        local enc = byID[Utils.SafeNumber(arg1) or 0]
        wiped, owed = nil, nil
        if enc and Utils.SafeNumber(success) == 1 then
            cfg().kills[enc.id] = time()
            local set = BossGear:SetFor(enc)
            owed = set and { set = set.key, id = enc.id } or nil
        elseif enc then
            wiped = enc.id
        end
    elseif event ~= "EQUIPMENT_SETS_CHANGED" then       -- a loading screen, the end of a fight
        ReadAll()
    end
    NS.AuditScanner:Queue()
end)

function BossGear:OnEnable()
    for id, at in pairs(cfg().kills) do
        if type(at) ~= "number" or time() - at >= KILL_TIME then cfg().kills[id] = nil end
    end
    for _, e in ipairs(EVENTS) do events:RegisterEvent(e) end
    ReadAll()
end

function BossGear:OnDisable()
    events:UnregisterAllEvents()
    for token in pairs(seen) do Forget(token) end
    wiped, owed, test = nil, nil, nil
    NS.AuditScanner:Queue()
end

local function NameLearned()
    if NS:IsAreaRunning("utilities") and Here() then NS.AuditScanner:Queue() end
end
NS:On("MOB_LEARNED", NameLearned)
NS:On("PLATES_CHANGED", NameLearned)

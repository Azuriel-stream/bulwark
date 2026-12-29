local ADDON_NAME, NS = ...
local Utils = NS.Utils

-- Who holds a mob, for keeping alerts quiet (user, 2026-12-29). Everything unknown (nil or secret) counts as "not safe",
-- so the alert still goes out.
local Threat = {}
NS.AlertsThreat = Threat

local MAX_PLATES = 40
local TANKING = 2   -- UnitThreatSituation: 2 = tanking, someone else is higher; 3 = securely tanking

-- true / false, or nil when the call fails or the answer is secret
local function Ask(fn, ...)
    local ok, answer = pcall(fn, ...)
    if not ok or Utils.IsSecret(answer) then return nil end
    return answer and true or false
end

-- Top of the mob's list and well ahead of second place (lead state 0 of 0-3; always 3 when you're not first).
-- UnitThreatLeadSituation is SecretWhenUnitThreatStateRestricted; player vs target reads fine in combat [in-game].
function Threat.IsSolid(mob)
    if not UnitThreatLeadSituation then return false end
    local ok, lead = pcall(UnitThreatLeadSituation, "player", mob)
    return ok and Utils.SafeNumber(lead) == 0
end

-- A group member who tanks: tank role, main tank of the raid, or a tank row in Marking's team.
function Threat.IsTank(unit)
    local ok, role = pcall(UnitGroupRolesAssigned, unit)
    if ok and Utils.SafeString(role, "") == "TANK" then return true end
    if GetPartyAssignment and Ask(GetPartyAssignment, "MAINTANK", unit) then return true end
    local MK = NS.Marking
    local setup = MK and MK.Team and MK.char and MK.char.setup
    local name = setup and MK.Team.FullName(unit)
    if not name then return false end
    for _, row in ipairs(setup.rows or {}) do
        if row.role == "TANK" and row.player == name then return true end
    end
    return false
end

-- True when another tank of the group holds the mob. Held by a healer or damage dealer (or nobody known): false.
function Threat.HeldByOtherTank(mob)
    local group = Utils.GetGroupType()
    if group == "SOLO" then return false end
    local prefix = group == "RAID" and "raid" or "party"
    local count = group == "RAID" and GetNumGroupMembers() or GetNumSubgroupMembers()
    for i = 1, count or 0 do
        local unit = prefix .. i
        if UnitExists(unit) and not UnitIsUnit(unit, "player") then
            local ok, state = pcall(UnitThreatSituation, unit, mob)
            state = ok and Utils.SafeNumber(state) or 0
            if state >= TANKING then return Threat.IsTank(unit) end
        end
    end
    return false
end

-- Tokens of the living enemies in view (nameplates) that are fighting; one that can't be told counts as fighting.
function Threat.FightingMobs()
    local mobs = {}
    for i = 1, MAX_PLATES do
        local mob = "nameplate" .. i
        if UnitExists(mob) and Ask(UnitCanAttack, "player", mob) ~= false and Ask(UnitIsDead, mob) ~= true
            and Ask(UnitAffectingCombat, mob) ~= false then
            mobs[#mobs + 1] = mob
        end
    end
    return mobs
end

-- True when every mob in view that's fighting is safe: yours with a solid lead, or held by another tank. Needs enemy
-- nameplates: without any, only the target would be known, so it's false. Second value: the first unsafe mob's token.
function Threat.AllSafe()
    local mobs = Threat.FightingMobs()
    for _, mob in ipairs(mobs) do
        if not (Threat.IsSolid(mob) or Threat.HeldByOtherTank(mob)) then return false, mob end
    end
    return #mobs > 0
end

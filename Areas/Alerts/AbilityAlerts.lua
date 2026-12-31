local ADDON_NAME, NS = ...
local L, Utils, Spells = NS.L, NS.Utils, NS.AlertSpells

-- Failed taunts and threat abilities (from TankAlertForever Modules/AbilityAlerts.lua).
-- Forever: the combat log is forbidden (kb/gotchas.md#cleu). Instead: UNIT_SPELLCAST_SENT remembers the cast,
-- then UNIT_COMBAT on target/focus/mouseover within 1.5 s says whether it missed/dodged/parried..., and
-- UI_ERROR_MESSAGE catches immune / interrupted. Out of range is not announced (user, 2026-12-31).
local AbilityAlerts = NS:RegisterModule("AbilityAlerts", "alerts")
local frame = CreateFrame("Frame", "Bulwark_AbilityAlertsFrame")

local CAST_WINDOW = 1.5
local cast = nil   -- { ability, isTaunt, noMelee, mob, switched, time }

-- Paladin seals (tauntWithSeal): which seal the player cast last and when it runs out. Auras are secret in combat
-- (kb/restrictions.md), so the seal is tracked from the player's own casts; out of combat the aura check also works
-- (e.g. a seal cast before a /reload). Unknown seal = Judgement counts as a normal threat ability.
local SEAL_OF = {}
for kind, ids in pairs(Spells.SEALS) do for _, id in ipairs(ids) do SEAL_OF[id] = kind end end
local seal = { kind = nil, untilTime = 0 }

local MISS_TYPES = {
    MISS = "MISSED", DODGE = "DODGED", PARRY = "PARRIED", BLOCK = "BLOCKED", RESIST = "RESISTED",
    IMMUNE = "IMMUNE", DEFLECT = "DEFLECTED", REFLECT = "REFLECTED", EVADE = "EVADED",
}
local MELEE_ONLY = { DODGE = true, PARRY = true, BLOCK = true }

local function cfg() return NS.db.alerts end

function AbilityAlerts.IsTracked(class, ability)
    local saved = cfg().abilities[class]
    if saved and saved[ability] ~= nil then return saved[ability] end
    return Spells.Get(class, ability) ~= nil
end

function AbilityAlerts.SetTracked(class, ability, on)
    cfg().abilities[class] = cfg().abilities[class] or {}
    cfg().abilities[class][ability] = on and true or false
end

-- Taunts always announce; other abilities stay quiet while your threat on the mob is solid or another tank holds it
-- (option quietWhenThreatSolid).
local function QuietForThreat(unit, failure)
    if cast.isTaunt or not cfg().quietWhenThreatSolid then return false end
    local Threat = NS.AlertsThreat
    if Threat.IsSolid(unit) then
        NS:Debug(L["DEBUG_QUIET_THREAT"], cast.ability, failure)
        return true
    elseif Threat.HeldByOtherTank(unit) then
        NS:Debug(L["DEBUG_QUIET_OTHER_TANK"], cast.ability, failure)
        return true
    end
    return false
end

local function SpellName(spellID)
    if not (spellID and C_Spell and C_Spell.GetSpellName) then return nil end
    local ok, name = pcall(C_Spell.GetSpellName, spellID)
    return ok and Utils.SafeString(name, nil) or nil
end

local function HasSealAura(kind)
    if not (C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then return false end
    for _, id in ipairs(Spells.SEALS[kind] or {}) do
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
        if ok and aura ~= nil then return true end
    end
    return false
end

function AbilityAlerts.SealActive(kind)
    if seal.kind == kind and GetTime() < seal.untilTime then return true end
    return HasSealAura(kind)
end

local function OnSpellcastSucceeded(unit, _, spellID)
    if unit ~= "player" then return end
    local kind = SEAL_OF[Utils.SafeNumber(spellID) or 0]
    if kind then
        seal.kind, seal.untilTime = kind, GetTime() + Spells.SEAL_DURATION
    end
end

-- A failure without a mark or name tells the group nothing: only a taunt still goes out then.
local function Announce(failure, mob)
    if mob or cast.isTaunt then
        NS.AlertsAnnouncer:AbilityAlert(cast.ability, failure, mob)
    else
        NS:Debug(L["DEBUG_NO_MOB"], cast.ability, failure)
    end
end

local function OnSpellcastSent(unit, _, _, spellID)
    if unit ~= "player" then return end
    spellID = Utils.SafeNumber(spellID)
    local spellName = SpellName(spellID)
    local ability = Spells.Find(NS.playerClass, spellID, spellName)
    if not ability or not AbilityAlerts.IsTracked(NS.playerClass, ability) then return end

    local data = Spells.Get(NS.playerClass, ability)
    local isTaunt = data.isTaunt == true or (data.tauntWithSeal ~= nil and AbilityAlerts.SealActive(data.tauntWithSeal))
    cast = { ability = ability, isTaunt = isTaunt, noMelee = data.noMelee, mob = NS.AlertsAnnouncer:MobText("target"),
        time = GetTime() }
end

local function Expired()
    if cast and GetTime() - cast.time > CAST_WINDOW then cast = nil end
    return cast == nil
end

local function OnUnitCombat(unit, action)
    if unit ~= "target" and unit ~= "focus" and unit ~= "mouseover" then return end
    if Expired() then return end
    if unit ~= "target" then   -- the target under the mouse (or in focus) reports under both names
        local ok, same = pcall(UnitIsUnit, unit, "target")
        if ok and not Utils.IsSecret(same) and same then unit = "target" end
    end
    if unit == "target" and cast.switched then return end   -- another mob than the one the ability went to
    action = Utils.SafeString(action, "")
    if action == "WOUND" or action == "DAMAGE" then   -- it hit
        cast = nil
        return
    end
    local failure = MISS_TYPES[action]
    if not failure or (cast.noMelee and MELEE_ONLY[action]) then return end
    if not QuietForThreat(unit, failure) then
        Announce(failure, NS.AlertsAnnouncer:MobText(unit))
    end
    cast = nil
end

local function OnUIError(errorType, message)
    if Expired() then return end
    local text = Utils.SafeString(message, "") ~= "" and Utils.SafeString(message, "") or Utils.SafeString(errorType, "")
    local lower = text:lower()
    local failure
    if lower:find("immune") then
        failure = "IMMUNE"
    elseif lower:find("too close") or lower:find("out of range") then
        cast = nil   -- never left: forget it, or the next dodged white hit would be announced as this ability
        return
    elseif lower:find("interrupted") then
        failure = "INTERRUPTED"
    end
    if not failure then return end
    if not QuietForThreat("target", failure) then
        local mob = cast.mob
        if not cast.switched then
            mob = NS.AlertsAnnouncer:MobText("target")
        elseif mob == "%t" then
            mob = nil   -- would name the new target
        end
        Announce(failure, mob)
    end
    cast = nil
end

local function OnEvent(_, event, ...)
    if event == "UNIT_SPELLCAST_SENT" then
        OnSpellcastSent(...)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        OnSpellcastSucceeded(...)
    elseif event == "UNIT_COMBAT" then
        OnUnitCombat(...)
    elseif event == "UI_ERROR_MESSAGE" then
        OnUIError(...)
    elseif event == "PLAYER_TARGET_CHANGED" then
        if cast then cast.switched = true end
    end
end

function AbilityAlerts:OnEnable()
    frame:RegisterEvent("UNIT_SPELLCAST_SENT")
    if NS.playerClass == "PALADIN" then frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player") end
    frame:RegisterEvent("UNIT_COMBAT")
    frame:RegisterEvent("UI_ERROR_MESSAGE")
    frame:RegisterEvent("PLAYER_TARGET_CHANGED")
    frame:SetScript("OnEvent", OnEvent)
end

function AbilityAlerts:OnDisable()
    frame:UnregisterAllEvents()
    frame:SetScript("OnEvent", nil)
    cast = nil
end

-- /bwk alerts test miss: the real alert path with the class's first ability.
function AbilityAlerts:Simulate()
    local order = Spells.Order[NS.playerClass]
    local ability = order and order[1] or "Taunt"
    NS.AlertsAnnouncer:AbilityAlert(ability, "RESISTED", NS.AlertsAnnouncer:MobText("target") or "{rt8}")
end

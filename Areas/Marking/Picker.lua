local ADDON_NAME, NS = ...
local MK = NS.Marking
local L = MK.L

-- Pick key, meant for Shift + mouse wheel (user, 2026-12-27): one notch over a mob adds it to the pack selection and learns
-- its real name, without touching your target. A name can only be read through chat, which fills in "%t" (target) and "%f"
-- (focus) and nothing for the mouse [in-game 2026-12-27], and an addon can't set the focus itself: it takes a key press per
-- mob on a secure button. Out of combat only (no mouseover in combat, user's rule); the focus stays on the last picked mob.
local Picker = MK:RegisterModule("Picker")
local Utils = MK.Utils

local MACRO = "/focus [@mouseover,harm,nodead,nocombat]"

local button = CreateFrame("Button", "BWK_PickButton", UIParent, "SecureActionButtonTemplate")
button:RegisterForClicks("AnyDown", "AnyUp")
button:SetAttribute("type", "macro")
button:SetAttribute("macrotext", "")
button:SetAttribute("useOnKeyDown", true)     -- a wheel notch sends down and up at once
Picker.button = button

local changed = false      -- PLAYER_FOCUS_CHANGED seen since this press began
local frame = CreateFrame("Frame", "BWK_PickerFrame")
frame:SetScript("OnEvent", function() changed = true end)

-- Is the focus this mob? The name goes to it, so a wrong yes would teach a wrong name. Whether the game lets addons compare
-- the focus with a nameplate or the mouse isn't documented: the first plain answer counts; with none, a focus that changed
-- during this very press is it (sure only right after the press: pressed = true).
function Picker.FocusIs(rec, pressed)
    if not UnitExists("focus") then return false, "no focus" end
    local ok, same = pcall(UnitIsUnit, "focus", rec.token)
    if ok and not Utils.IsSecret(same) and type(same) == "boolean" then return same, "plate" end
    if not pressed then return false, "unknown" end
    ok, same = pcall(UnitIsUnit, "focus", "mouseover")
    if ok and not Utils.IsSecret(same) and type(same) == "boolean" then return same, "mouse" end
    return changed, "event"
end

button:HookScript("PreClick", function(_, _, down)
    if down then changed = false end
end)

button:HookScript("PostClick", function(_, _, down)
    if not down or not MK.isEnabled or InCombatLockdown() or not UnitExists("mouseover") then return end
    local rec = MK.Plates:RecordFor("mouseover")
    if not rec or not rec.hostile or rec.player or rec.dead then return end
    MK.Plates:Select(rec.token)
    local isFocus, how = Picker.FocusIs(rec, true)
    MK:Debug("pick key: %s, focus %s (%s)", rec.token, isFocus and "set" or "NOT set", how)
    if isFocus then
        MK.Learn:TryFocus(rec)
    elseif not rec.name and not rec.learnedName then
        MK:Print(L["PICK_NO_FOCUS"])
    end
end)

function Picker:OnEnable()
    frame:RegisterEvent("PLAYER_FOCUS_CHANGED")
    if not InCombatLockdown() then button:SetAttribute("macrotext", MACRO) end
end

function Picker:OnDisable()
    frame:UnregisterAllEvents()
    if not InCombatLockdown() then button:SetAttribute("macrotext", "") end
end

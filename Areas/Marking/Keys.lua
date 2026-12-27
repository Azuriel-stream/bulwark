local ADDON_NAME, NS = ...
local MK = NS.Marking

-- Which keys are bound to the marking buttons (Keys page, /bwk mark status).
local Keys = MK:RegisterModule("Keys")

local BUTTONS = { "PackButton", "SkullButton", "CycleButton", "ClearButton" }
local function Binding(button)
    return "CLICK BWK_" .. button .. ":LeftButton"
end

-- Current keys for the marking buttons, the briefing key and the pick key (nil = unbound).
function Keys.Current()
    local keys = {}
    for _, button in ipairs(BUTTONS) do keys[button] = GetBindingKey(Binding(button)) end
    keys.BriefButton = GetBindingKey(Binding("BriefButton"))
    keys.PickButton = GetBindingKey(Binding("PickButton"))
    return keys
end

local addonName, ns = ...

-- Every setting of the AddOn, declared once for the shared settings code (JimsForeverSettings.lua, FRV-581): its
-- default, what is valid, its label and what the page says about it. "All characters" (ForeverCampFeaturesSettings
-- itself) and each character's own set hold exactly these. One for the account beside them: the alert's place
-- (alertPosition), the known camp features (known), the placement spells learned (placeSpells), what each character's
-- recipes need nearby (chars) and /fcf debug timing (debugTiming, timings).

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local type = type
local math_floor = math.floor
local string_format = string.format

-- The font setting's value for the font the client uses for its language
ns.FONT_DEFAULT = "default"
ns.DEFAULT_SOUND = "RAID_WARNING"

-- The values of two choices the code asks for
ns.CHAT_ALWAYS, ns.CHAT_NEVER = "always", "never"
ns.SHARE_GUILD_AND_GROUP = "guildAndGroup"

-- Its choices are the sounds of the game, known when the AddOn loads
local SOUND = { path = "alertSoundKit", kind = "choice", default = ns.DEFAULT_SOUND, choices = {},
    label = L.OPTION_SOUND_KIT, tip = L.OPTION_SOUND_KIT_TIP, group = L.PANEL_SOUND,
    Format = function(key) return ns.SoundName(key) end }

local LIST = {
    { path = "enabled", kind = "boolean", default = true, label = L.OPTION_ENABLED, tip = L.OPTION_ENABLED_TIP,
        isSwitch = true },

    { path = "alertText", kind = "boolean", default = true, label = L.OPTION_ALERT_TEXT, tip = L.OPTION_ALERT_TEXT_TIP },
    -- how long a text shows before it fades
    { path = "alertSeconds", kind = "number", default = 6, min = 2, max = 30, step = 1, unit = " s",
        label = L.OPTION_ALERT_SECONDS, tip = L.OPTION_ALERT_SECONDS_TIP, group = L.PANEL_TEXT },
    { path = "alertFont", kind = "string", default = ns.FONT_DEFAULT, label = L.OPTION_FONT, tip = L.OPTION_FONT_TIP,
        group = L.PANEL_TEXT, Format = function(path) return ns.FontName(path) end },
    { path = "alertFontSize", kind = "number", default = 20, min = 10, max = 40, step = 1, label = L.OPTION_FONT_SIZE,
        tip = L.OPTION_FONT_SIZE_TIP, group = L.PANEL_TEXT },
    { path = "alertTextColor", kind = "color", default = { r = 1, g = 0.82, b = 0 }, label = L.OPTION_TEXT_COLOR,
        tip = L.OPTION_TEXT_COLOR_TIP, group = L.PANEL_TEXT },
    { path = "alertBackground", kind = "color", default = { r = 0.2, g = 0.2, b = 0.2 }, label = L.OPTION_BACKGROUND,
        tip = L.OPTION_BACKGROUND_TIP, group = L.PANEL_TEXT },
    -- set in the color picker with the background's color; 0: no background
    { path = "alertBackgroundOpacity", kind = "number", default = 50, min = 0, max = 100, step = 1, unit = "%",
        label = L.OPTION_BACKGROUND_OPACITY, group = L.PANEL_TEXT },

    { path = "alertSound", kind = "boolean", default = true, label = L.OPTION_ALERT_SOUND,
        tip = L.OPTION_ALERT_SOUND_TIP },
    SOUND,

    { path = "waypoint", kind = "boolean", default = true, label = L.OPTION_WAYPOINT, tip = L.OPTION_WAYPOINT_TIP },
    -- the waypoint also takes TomTom's arrow
    { path = "waypointArrow", kind = "boolean", default = true, label = L.OPTION_WAYPOINT_ARROW,
        tip = L.OPTION_WAYPOINT_ARROW_TIP },
    { path = "chatLine", kind = "choice", default = "noWaypoint", label = L.OPTION_CHAT_LINE,
        tip = L.OPTION_CHAT_LINE_TIP, choices = {
            { value = "noWaypoint", name = L.CHAT_LINE_NO_WAYPOINT },
            { value = ns.CHAT_ALWAYS, name = L.CHAT_LINE_ALWAYS },
            { value = ns.CHAT_NEVER, name = L.CHAT_LINE_NEVER }
        } },

    -- a known object alerts once, also when you come back to its zone
    { path = "alertOnce", kind = "boolean", default = true, label = L.OPTION_ALERT_ONCE, tip = L.OPTION_ALERT_ONCE_TIP },
    -- an object this character placed alerts like any other once it is found in range or by hovering
    { path = "alertOwn", kind = "boolean", default = false, label = L.OPTION_ALERT_OWN, tip = L.OPTION_ALERT_OWN_TIP },
    { path = "holdAlerts", kind = "boolean", default = false, label = L.OPTION_HOLD_ALERTS,
        tip = L.OPTION_HOLD_ALERTS_TIP },

    { path = "share", kind = "boolean", default = true, label = L.OPTION_SHARE, tip = L.OPTION_SHARE_TIP,
        group = L.PANEL_SHARING },
    { path = "showShared", kind = "boolean", default = true, label = L.OPTION_SHOW_SHARED,
        tip = L.OPTION_SHOW_SHARED_TIP, group = L.PANEL_SHARING },
    { path = "shareWith", kind = "choice", default = "everyone", label = L.OPTION_SHARE_WITH,
        tip = L.OPTION_SHARE_WITH_TIP, group = L.PANEL_SHARING, choices = {
            { value = "everyone", name = L.SHARE_EVERYONE },
            { value = ns.SHARE_GUILD_AND_GROUP, name = L.SHARE_GUILD }
        } },
    -- 0: the whole zone
    { path = "sharedDistance", kind = "number", default = 0, min = 0, max = 2000, step = 50,
        label = L.OPTION_SHARED_DISTANCE, tip = L.OPTION_SHARED_DISTANCE_TIP, group = L.PANEL_SHARING,
        Format = function(yards)
            return yards == 0 and L.SHARED_DISTANCE_OFF or string_format(L.SHARED_DISTANCE_YARDS, yards)
        end }
}

-- one switch per camp feature
for _, object in ipairs(ns.OBJECTS) do
    LIST[#LIST + 1] = { path = "objects." .. object.key, kind = "boolean", default = true, label = object.name,
        tip = object.worldTwin and L.OPTION_OBJECT_ANVIL_TIP or L.OPTION_OBJECT_TIP, group = L.PANEL_OBJECTS }
end

-- What versions before 1.9.0 saved in another way
local function MoveOldValues(saved)
    -- "Reset on reload" left the settings: /fcf debug reset does once what it did at every login
    saved.alertOnceReset = nil
    if saved.alertFont == "" then
        saved.alertFont = ns.FONT_DEFAULT
    end
    -- the background's opacity was a part of its color
    local background = saved.alertBackground
    if saved.alertBackgroundOpacity == nil and type(background) == "table" and type(background.a) == "number"
        and background.a == background.a then
        saved.alertBackgroundOpacity = math_floor(background.a * 100 + 0.5)
    end
    -- switches of camp features there are none of
    for key in pairs(type(saved.objects) == "table" and saved.objects or {}) do
        if not ns.OBJECT_BY_KEY[key] then
            saved.objects[key] = nil
        end
    end
end

-- Take the saved table over when the AddOn loads, every declared setting checked in place (a sound the client no
-- longer has falls back to the default)
function ns.LoadSettings(saved)
    MoveOldValues(saved)
    for index, sound in ipairs(ns.SoundList(SOUNDKIT)) do
        SOUND.choices[index] = { value = sound.key, name = sound.name }
    end
    ns.settings = JimsForeverAddOns:NewSettings({
        addon = addonName, name = L.PANEL_NAME, title = ns.ADDON_FULL_NAME, prefix = ns.ADDON_PREFIX,
        description = L.PANEL_DESCRIPTION,
        list = LIST,
        hasTransfer = true,
        -- another set or many new values at once
        OnChange = function() ns.OnSetReplaced() end,
        OnRefresh = function()
            if ns.RefreshSettingsPanel then
                ns.RefreshSettingsPanel()
            end
        end
    })
    ns.settings:Load(saved)
end

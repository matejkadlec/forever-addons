local addonName, ns = ...

-- Every setting of the AddOn, declared once for the shared settings code (JimsForeverSettings.lua, FRV-584). "All
-- characters" (ForeverGamepadRebindSettings itself) and each character's own set hold exactly these, the table's rows
-- among them, so a player can share a table: one setting per keyboard key of the default layout and one per place of an
-- added row (Core.lua: ns.RowsOf reads them, FRV-594). One for the account beside them: what the
-- AddOn wrote into the game's keybindings (written, writtenRows) and the window's place (window).

local L = ns.L

local ipairs = ipairs
local type = type

local LIST = {
    { path = "enabled", kind = "boolean", default = true, label = L.SETTINGS_ENABLE, tip = L.SETTINGS_ENABLE_TIP,
        isSwitch = true },
    -- the table's buttons win over the Gamepad UI's own ones, and LT and RT do not switch its action sets
    { path = "override", kind = "boolean", default = true, label = L.SETTINGS_OVERRIDE, tip = L.SETTINGS_OVERRIDE_TIP },
    -- names only: nothing saved or written into the keybindings changes with it
    { path = "buttonNames", kind = "choice", default = "xbox", label = L.SETTINGS_NAMES, tip = L.SETTINGS_NAMES_TIP,
        choices = { { value = "xbox", name = L.NAME_SET_XBOX }, { value = "playstation", name = L.NAME_SET_PLAYSTATION },
            { value = "generic", name = L.NAME_SET_GENERIC } } }
}
for _, row in ipairs(ns.DEFAULT_ROWS) do
    LIST[#LIST + 1] = { path = "rows." .. row.key, kind = "choice", default = row.chord, choices = ns.CHORD_CHOICES,
        label = ns.KeyLabel(row.key), group = L.SETTINGS_TABLE, Format = ns.DescribeChord, isRow = true }
end
for place = 1, ns.MAX_ADDED do
    LIST[#LIST + 1] = { path = "added." .. place, kind = "string", default = ns.NO_ROW,
        label = L.SETTINGS_ADDED:format(place), group = L.SETTINGS_TABLE, Format = ns.DescribeAdded, isRow = true }
end

-- What counts until the saved settings are loaded
ns.DEFAULTS = { enabled = true, override = true, buttonNames = "xbox", rows = ns.DefaultRows() }

-- What Defaults resets: the table has its own "Reset to default layout"
local RESET_PART = {
    name = L.SETTINGS_NAME .. " settings",
    Includes = function(entry) return not entry.isRow end
}

-- Take the saved table over when the AddOn loads, every declared setting checked in place
function ns.LoadSettings(saved)
    -- until 1.1.7 LT and RT's action set switching had a switch of its own (block), which counted only with override on
    saved.block = nil
    -- keys that are not in the table are dropped
    saved.rows = ns.CleanRows(saved.rows)
    ns.settings = ns.settings or JimsForeverAddOns:NewSettings({
        addon = addonName, name = L.SETTINGS_NAME, title = L.SETTINGS_TITLE, prefix = ns.ADDON_PREFIX,
        description = L.SETTINGS_DESCRIPTION,
        list = LIST,
        hasTransfer = true,
        OnChange = function() ns.OnSetReplaced() end,
        OnRefresh = function()
            if ns.RefreshSettingsPanel then
                ns.RefreshSettingsPanel()
            end
            if ns.RefreshWindow then
                ns.RefreshWindow()
            end
        end
    })
    ns.settings:Load(saved)
end

-- The page's Defaults: asks as the shared code does, and says that the table stays
function ns.AskDefaults()
    local settings = ns.settings
    local key = settings:GetShownKey()
    local name = settings:Shown() == settings.saved and L.ALL_CHARACTERS or key
    if settings:CountChanged(key, RESET_PART) == 0 then
        settings:Print(L.DEFAULTS_NOTHING:format(name))
        return
    end
    if type(StaticPopup_ShowCustomGenericConfirmation) ~= "function" then
        return
    end
    StaticPopup_ShowCustomGenericConfirmation({
        text = (L.DEFAULTS_QUESTION:format(name):gsub("%%", "%%%%")), -- the dialog formats its text
        acceptText = L.DEFAULTS_ACCEPT,
        cancelText = L.DEFAULTS_CANCEL,
        referenceKey = addonName,
        callback = function()
            -- the set may be gone or reset by now
            if settings:GetSet(key) and settings:CountChanged(key, RESET_PART) > 0 then
                settings:ResetSet(key, RESET_PART)
            end
        end
    })
end

-- The game's own Defaults for all settings, which has asked already: the playing character's set, never the table
function ns.OnGameDefaults()
    local settings = ns.settings
    local key = settings:GetUsedKey()
    if settings:CountChanged(key, RESET_PART) > 0 then
        settings:ResetSet(key, RESET_PART)
    end
end

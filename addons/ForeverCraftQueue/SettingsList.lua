local _, ns = ...

-- Every setting of the AddOn, declared once for the shared settings code (JimsForeverSettings.lua, FRV-582): its
-- default, its label and what the page says about it. "All characters" (ForeverCraftQueueSettings itself) and each
-- character's own set hold exactly these. One for the account beside them: the panel's free place (panelPos), what the
-- game allowed without a key press (auto) and whether the runs' trace is saved (debugTrace).

local L = ns.L

local LIST = {
    { path = "enabled", default = true, label = L.SETTINGS_ENABLE, tip = L.SETTINGS_ENABLE_TIP, isSwitch = true },
    { path = "dock", default = true, label = L.SETTINGS_DOCK, tip = L.SETTINGS_DOCK_TIP },
    -- off: the panel opens only when asked for
    { path = "autoOpen", default = false, label = L.SETTINGS_AUTO_OPEN, tip = L.SETTINGS_AUTO_OPEN_TIP },
    { path = "confirmClear", default = true, label = L.SETTINGS_CONFIRM, tip = L.SETTINGS_CONFIRM_TIP },
    -- while a run waits for a key press, a mouse wheel step anywhere is that press
    { path = "wheel", default = true, label = L.SETTINGS_WHEEL, tip = L.SETTINGS_WHEEL_TIP },
    { path = "doneSound", default = true, label = L.SETTINGS_DONE_SOUND, tip = L.SETTINGS_DONE_SOUND_TIP },
    { path = "alertSound", default = true, label = L.SETTINGS_ALERT_SOUND, tip = L.SETTINGS_ALERT_SOUND_TIP },
    { path = "stepChat", default = true, label = L.SETTINGS_STEP_CHAT, tip = L.SETTINGS_STEP_CHAT_TIP },
    { path = "flash", default = false, label = L.SETTINGS_FLASH, tip = L.SETTINGS_FLASH_TIP }
}

-- The defaults alone: what counts until the saved settings are loaded
ns.DEFAULTS = {}
for _, entry in ipairs(LIST) do
    entry.kind = "boolean"
    ns.DEFAULTS[entry.path] = entry.default
end

-- Take the saved table over when the AddOn loads, every declared setting checked in place
function ns.LoadSettings(saved)
    -- until 1.7.9 one switch covered every sound: its value counts for both
    if saved.alertSound == nil then
        saved.alertSound = saved.doneSound
    end
    ns.settings = ns.settings or JimsForeverAddOns:NewSettings({
        addon = "ForeverCraftQueue", name = L.SETTINGS_NAME, title = L.SETTINGS_TITLE, prefix = ns.ADDON_PREFIX,
        description = L.SETTINGS_DESCRIPTION,
        list = LIST,
        OnChange = function() ns.ApplySettings() end,
        OnRefresh = function()
            if ns.RefreshSettingsPanel then
                ns.RefreshSettingsPanel()
            end
        end
    })
    ns.settings:Load(saved)
end

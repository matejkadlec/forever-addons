local _, ns = ...

-- Every setting of the AddOn, declared once for the shared settings code (JimsForeverSettings.lua, FRV-575): its
-- default, what is valid, its label on the settings page and what has to follow a change of it. "All characters" and
-- each character's own set hold exactly these; what is one for the account (the places, the timing log) is not declared.

local ipairs = ipairs
local pairs = pairs
local type = type

-- What follows a change of a setting; asked for at the change, the functions are in files loaded later
local function Activation() ns.RefreshActivation() end
local function Bars() ns.RefreshBars() end
local function Helper() ns.UpdateSealHelper() end
local function Text() ns.RestyleSealHelper() end
local function Conditions() ns.RefreshConditions() end
local function Meter() ns.RefreshSealMeter() end
local function Place()
    ns.LayoutSealHelper()
    ns.RefreshEditMode()
end

-- "Reset to default" of the Unsealed Wrath card
ns.SEAL_HELPER_PART = {
    name = "Unsealed Wrath settings",
    Includes = function(entry)
        return entry.path == "unsealedWrath" or entry.keys[1] == "wrathHelper"
    end
}

-- The declarations; Add(path, kind, default, label, Apply, more): more holds the fields of the kind (min, max, choices)
local function ListSettings()
    local list = {}
    local group = nil -- what the import's preview says before the label
    local function Add(path, kind, default, label, Apply, more)
        local entry = { path = path, kind = kind, default = default, label = label, group = group, Apply = Apply }
        for field, value in pairs(more or {}) do
            entry[field] = value
        end
        list[#list + 1] = entry
    end
    local function Pixels(limit)
        return { min = limit.min, max = limit.max, unit = " px" }
    end

    local defaults = ns.DEFAULTS
    Add("enabled", "boolean", defaults.enabled, "Enable Forever Spell Timers", function() ns.OnEnabledChanged() end,
        { isSwitch = true })
    Add("width", "number", defaults.width, "Width", Bars, Pixels(ns.LIMITS.width))
    Add("height", "number", defaults.height, "Height", Bars, Pixels(ns.LIMITS.height))
    Add("showIcon", "boolean", defaults.showIcon, "Show the spell's icon", Bars)
    for _, spell in ipairs(ns.SPELLS) do
        local path = "spells." .. spell.key
        group = spell.name
        Add(path .. ".enabled", "boolean", spell.enabled, spell.max > 1 and "Show the bars" or "Show the bar", Activation)
        Add(path .. ".color", "color", spell.color, "Color", Bars)
    end

    group = "Unsealed Wrath"
    local helper = ns.DefaultSealHelper()
    Add("unsealedWrath", "boolean", defaults.unsealedWrath, "Enable Unsealed Wrath swing timer", Activation)
    Add("wrathHelper.switchAt", "choice", helper.switchAt, "Switch seals at", Helper, { choices = ns.SWITCH_STACKS })
    Add("wrathHelper.wrongSeal", "choice", helper.wrongSeal, "With the wrong seal up", Helper, { choices = ns.WRONG_SEAL })
    for _, key in ipairs({ "always", "inCombat", "afterCombat", "stacksLeft", "inDungeon", "inBattleground" }) do
        Add("wrathHelper.conditions." .. key, "boolean", helper.conditions[key], ns.CONDITION_NAMES[key], Conditions)
    end
    Add("wrathHelper.conditions.afterCombatSeconds", "number", helper.conditions.afterCombatSeconds,
        "Seconds after combat", Conditions, { min = ns.AFTER_COMBAT.min, max = ns.AFTER_COMBAT.max, unit = " s" })
    Add("wrathHelper.showIcon", "boolean", helper.showIcon, "Enable seal icon", Text)
    Add("wrathHelper.withBar", "boolean", helper.withBar, "Move with the seal bar", Place)
    Add("wrathHelper.meter", "boolean", helper.meter, "Seal meter", Meter)
    for _, kind in ipairs(ns.TEXT_KINDS) do
        local path, text = "wrathHelper." .. kind.key .. ".", helper[kind.key]
        group = kind.name
        Add(path .. "font", "string", text.font, "Font family", Text, { Format = function(value) return ns.FontName(value) end })
        Add(path .. "size", "number", text.size, "Font size", Text, Pixels(ns.TEXT_SIZE))
        Add(path .. "color", "color", text.color, "Text color", Text)
        Add(path .. "effect", "choice", text.effect, "Effect", Text, { choices = ns.TEXT_EFFECTS })
        Add(path .. "repeatMode", "choice", text.repeatMode, "Repeat", Text, { choices = ns.TEXT_REPEATS })
        Add(path .. "repeatCount", "number", text.repeatCount, "Custom", Text, ns.REPEAT_COUNT)
        Add(path .. "speed", "choice", text.speed, "Speed", Text, { choices = ns.TEXT_SPEEDS })
    end
    return list
end

local function DeclareSettings()
    return JimsForeverAddOns:NewSettings({
        addon = "ForeverSpellTimers", name = "Spell Timers", title = "Forever Spell Timers", prefix = ns.ADDON_PREFIX,
        description = "Countdown bars for your class's timed spells, a tab per class.",
        hasTransfer = true,
        list = ListSettings(),
        GetNote = function() return ns.GetUntrackedClassLine() end,
        -- another set is in use, or all of it changed
        OnChange = function()
            ns.RefreshActivation()
            ns.RefreshConditions()
        end,
        OnRefresh = function()
            if ns.RefreshSettingsPanel then
                ns.RefreshSettingsPanel()
            end
        end
    })
end

-- Take the saved table over when the AddOn loads: old settings moved, every declared one checked; returns the table
function ns.CleanSettings(saved)
    saved = type(saved) == "table" and saved or {}
    ns.MoveOldSettings(saved)
    ns.settings = ns.settings or DeclareSettings()
    ns.settings:Load(saved)
    return saved
end

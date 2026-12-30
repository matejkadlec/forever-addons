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
local function SealPair() ns.RefreshSealPair() end
local function Mana() ns.RefreshSealMana() end
local function Health()
    ns.RefreshSealHealth()
    ns.UpdateSealHelper()
end
local function Meter()
    ns.RefreshSealMeter()
    ns.RefreshSealPair()
end
local function Place()
    ns.LayoutSealHelper()
    ns.RefreshEditMode()
end
local function Reminders() ns.UpdateReminders() end
local function ReminderText() ns.RestyleReminders() end
local function ReminderOption() ns.RefreshReminders() end
local function RemindersPlace()
    ns.LayoutReminders()
    ns.RefreshEditMode()
end

-- "Reset to default" of the Unsealed Wrath card
ns.SEAL_HELPER_PART = {
    name = "Unsealed Wrath settings",
    Includes = function(entry)
        return entry.path == "unsealedWrath" or entry.keys[1] == "wrathHelper"
    end
}
-- "Reset to default" of the Reminders card; which reminders show, and their options, are on the class's tab
ns.REMINDERS_PART = {
    name = "Reminders settings",
    Includes = function(entry)
        return entry.keys[1] == "reminders" and entry.keys[2] ~= "show" and entry.keys[2] ~= "options"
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
    local function Seconds(limit)
        return { min = limit.min, max = limit.max, unit = " s" }
    end
    local function Percent(limit)
        return { min = limit.min, max = limit.max, unit = "%" }
    end
    -- the look of each kind of text under a path; groupPrefix: before the kind's name in the import's preview
    local function AddLooks(prefix, kinds, looks, Apply, groupPrefix)
        for _, kind in ipairs(kinds) do
            local path, look = prefix .. kind.key .. ".", looks[kind.key]
            group = (groupPrefix or "") .. kind.name
            Add(path .. "font", "string", look.font, "Font family", Apply, { Format = function(value) return ns.FontName(value) end })
            Add(path .. "size", "number", look.size, "Font size", Apply, Pixels(ns.TEXT_SIZE))
            Add(path .. "color", "color", look.color, "Text color", Apply)
            Add(path .. "effect", "choice", look.effect, "Effect", Apply, { choices = ns.TEXT_EFFECTS })
            Add(path .. "repeatMode", "choice", look.repeatMode, "Repeat", Apply, { choices = ns.TEXT_REPEATS })
            Add(path .. "repeatCount", "number", look.repeatCount, "Custom", Apply, ns.REPEAT_COUNT)
            Add(path .. "speed", "choice", look.speed, "Speed", Apply, { choices = ns.TEXT_SPEEDS })
        end
    end

    local defaults = ns.DEFAULTS
    Add("enabled", "boolean", defaults.enabled, "Enable Forever Spell Timers", function() ns.OnEnabledChanged() end,
        { isSwitch = true })
    Add("width", "number", defaults.width, "Width", Bars, Pixels(ns.LIMITS.width))
    Add("height", "number", defaults.height, "Height", Bars, Pixels(ns.LIMITS.height))
    Add("showIcon", "boolean", defaults.showIcon, "Show the spell's icon", Bars)
    local warnUnder = Seconds(ns.LIMITS.warnUnder)
    warnUnder.Format = function(value) return value == 0 and "off" or value .. " s" end
    Add("warnUnder", "number", defaults.warnUnder, "Warning color under", Bars, warnUnder)
    Add("warnColor", "color", defaults.warnColor, "Warning color", Bars)
    Add("warnOpacity", "number", defaults.warnOpacity, "Warning color, opacity", Bars, Percent(ns.LIMITS.opacity))
    for _, spell in ipairs(ns.SPELLS) do
        local path = "spells." .. spell.key
        group = spell.name
        Add(path .. ".enabled", "boolean", spell.enabled, spell.max > 1 and "Show the bars" or "Show the bar", Activation)
        Add(path .. ".color", "color", spell.color, "Color", Bars)
        Add(path .. ".opacity", "number", 100, "Opacity", Bars, Percent(ns.LIMITS.opacity))
    end
    group = "Totems"
    Add("shortTotems", "boolean", defaults.shortTotems, "Only totems that last under a minute", Activation)

    group = "Unsealed Wrath"
    local helper = ns.DefaultSealHelper()
    Add("unsealedWrath", "boolean", defaults.unsealedWrath, "Enable Unsealed Wrath swing timer", Activation)
    Add("wrathHelper.dynamic", "boolean", helper.dynamic, "Enable dynamic seal switching", SealPair)
    Add("wrathHelper.switchAt", "choice", helper.switchAt, "Switch seals at", Helper, { choices = ns.SWITCH_STACKS })
    Add("wrathHelper.wrongSeal", "choice", helper.wrongSeal, "With the wrong seal up", Helper, { choices = ns.WRONG_SEAL })
    Add("wrathHelper.wisdom", "boolean", helper.wisdom, "Prefer Seal of Wisdom when out of mana", Mana)
    Add("wrathHelper.wisdomUnder", "number", helper.wisdomUnder, "Below this much mana", Mana, Percent(ns.MANA_UNDER))
    Add("wrathHelper.wisdomBack", "number", helper.wisdomBack, "Back to the damage seals from", Mana,
        Percent(ns.MANA_BACK))
    Add("wrathHelper.consumeWisdom", "boolean", helper.consumeWisdom, "Prefer to consume stacks of Wisdom", Helper)
    -- its second limit is called like the mana's
    group = "Unsealed Wrath, low health"
    Add("wrathHelper.light", "boolean", helper.light, "Prefer Seal of Light at low health", Health)
    Add("wrathHelper.lightUnder", "number", helper.lightUnder, "Below this much health", Health, Percent(ns.HEALTH_UNDER))
    Add("wrathHelper.lightBack", "number", helper.lightBack, "Back to the damage seals from", Health,
        Percent(ns.HEALTH_BACK))
    Add("wrathHelper.consumeLight", "boolean", helper.consumeLight, "Prefer to consume stacks of Light", Helper)
    group = "Unsealed Wrath"
    for _, key in ipairs({ "always", "inCombat", "afterCombat", "stacksLeft", "inGroup", "inDungeon", "inBattleground",
        "enemyTargeted", "hideMounted", "hideResting" }) do
        Add("wrathHelper.conditions." .. key, "boolean", helper.conditions[key], ns.CONDITION_NAMES[key], Conditions)
    end
    Add("wrathHelper.conditions.afterCombatSeconds", "number", helper.conditions.afterCombatSeconds,
        "Seconds after combat", Conditions, Seconds(ns.AFTER_COMBAT))
    Add("wrathHelper.conditions.inGroupSeconds", "number", helper.conditions.inGroupSeconds,
        "Seconds in the group first", Conditions, Seconds(ns.IN_GROUP_FIRST))
    Add("wrathHelper.showIcon", "boolean", helper.showIcon, "Enable seal icon", Text)
    Add("wrathHelper.withBar", "boolean", helper.withBar, "Move with the seal bar", Place)
    Add("wrathHelper.meter", "boolean", helper.meter, "Seal meter", Meter)
    AddLooks("wrathHelper.", ns.TEXT_KINDS, helper, Text)

    group = "Reminders"
    local reminders = ns.DefaultReminders()
    Add("reminders.enabled", "boolean", reminders.enabled, "Enable reminders", Activation)
    for _, key in ipairs({ "always", "inCombat", "afterCombat", "inDungeon", "inBattleground" }) do
        Add("reminders.conditions." .. key, "boolean", reminders.conditions[key], ns.CONDITION_NAMES[key], Conditions)
    end
    Add("reminders.conditions.afterCombatSeconds", "number", reminders.conditions.afterCombatSeconds,
        "Seconds after combat", Conditions, Seconds(ns.AFTER_COMBAT))
    Add("reminders.warnBefore", "number", reminders.warnBefore, "Warn before a buff runs out", Reminders,
        Seconds(ns.WARN_BEFORE))
    Add("reminders.showIcon", "boolean", reminders.showIcon, "Show icons", ReminderText)
    Add("reminders.withBars", "boolean", reminders.withBars, "Move with the timer bars", RemindersPlace)
    local function AddOptions(options)
        for _, option in ipairs(options) do
            Add("reminders.options." .. option.key, option.kind, option.default, option.name, ReminderOption,
                { choices = option.choices, min = option.min, max = option.max, unit = option.unit })
        end
    end
    for _, class in ipairs(ns.TrackedClasses(ns.REMINDERS)) do
        group = ns.ClassLabel(class) .. " reminders"
        AddOptions(ns.ClassReminderOptions(class))
        for _, entry in ipairs(ns.RemindersOfClass(class)) do
            Add("reminders.show." .. entry.key, "boolean", reminders.show[entry.key], entry.name, Activation)
            AddOptions(entry.options or {})
        end
    end
    AddLooks("reminders.", ns.REMINDER_KINDS, reminders, ReminderText, "Reminders, ")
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

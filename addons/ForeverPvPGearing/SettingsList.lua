local _, ns = ...

-- Every setting of the AddOn, declared once for the shared settings code (JimsForeverSettings.lua, FRV-688): its
-- default (ns.DEFAULTS), what is valid, its label and what has to follow a change of it. "All characters" and each
-- character's own set hold exactly these. What belongs to one character by nature is not declared and stays in its own
-- table (ForeverPvPGearingDB): the weights, the pinned and skipped items, the battlegrounds.

local pairs = pairs
local type = type

local L = ns.L

-- What follows a change of a setting; asked for at the change, the functions are in files loaded later
local function Plan() ns.PlanChanged() end
local function Shown()
    ns.RefreshTracker()
    ns.RefreshWindow()
end
local function PlanAndShown()
    ns.PlanChanged()
    Shown()
end
local function Nothing() end

-- Everything after another set came into use or all of it changed
local function Everything()
    ns.ApplySwitches()
    PlanAndShown()
end

local function ListSettings()
    local list = {}
    local group = nil -- what the import's preview says before the label
    local function Add(path, Apply, more)
        local default = ns.DEFAULTS[path]
        local limit = ns.LIMITS[path]
        local entry = { path = path, kind = limit and "number" or type(default), default = default,
            label = L.OPTION_NAMES[path], group = group, Apply = Apply }
        if limit then
            entry.min, entry.max, entry.unit = limit.min, limit.max, limit.unit
        end
        for field, value in pairs(more or {}) do
            entry[field] = value
        end
        list[#list + 1] = entry
    end

    Add("enabled", function()
        ns.PrintEnabled()
        Everything()
    end, { isSwitch = true })
    group = L.TAB_PLAN
    Add("trinketFirst", Plan)
    Add("aimEpics", Plan)
    Add("includePicks", Plan)
    Add("countBank", PlanAndShown)
    group = L.TAB_ALERTS
    Add("alertAim", Plan)
    Add("alertText", Nothing)
    Add("alertSound", Nothing)
    Add("alertSoundKit", Nothing, { Format = function(value) return ns.SoundName(value) end })
    Add("highlightAim", function() ns.UpdateHighlights() end)
    Add("alertHonor", Plan)
    Add("honorWarning", PlanAndShown)
    Add("alertMarks", Plan)
    Add("marksWarning", PlanAndShown)
    Add("alertRank", Plan)
    Add("alertGame", Nothing)
    Add("alertWeekly", Nothing)
    group = L.TAB_TRACKER
    Add("showTracker", Shown)
    Add("lockTracker", Shown)
    Add("hideTrackerInCombat", Shown)
    Add("trackerScale", Shown)
    Add("trackerOpacity", Shown)
    Add("planTooltip", Nothing)
    Add("soldByTooltip", Nothing)
    group = L.TAB_BATTLEGROUNDS
    Add("recordGames", function() ns.ApplySwitches() end)
    Add("queueTime", Shown)
    Add("leaveCapped", PlanAndShown)
    group = L.TAB_ENCHANTS
    Add("enchantAdvice", Shown)
    Add("onlyMyEnchants", Shown)
    return list
end

local function DeclareSettings()
    return JimsForeverAddOns:NewSettings({
        addon = "ForeverPvPGearing", name = L.SETTINGS_NAME, title = L.WINDOW_TITLE, prefix = "FPG",
        description = L.SETTINGS_PAGE,
        hasTransfer = true,
        list = ListSettings(),
        OnChange = Everything,
        -- every change of a set ends here, also of one the played character does not use: another one's plan may (FRV-692)
        OnRefresh = function()
            ns.OthersChanged()
            ns.RefreshSettingsPanel()
        end
    })
end

-- Take the saved table over when the AddOn loads, every declared setting checked; returns the table
function ns.LoadSettings(saved)
    saved = type(saved) == "table" and saved or {}
    ns.settings = ns.settings or DeclareSettings()
    ns.settings:Load(saved)
    return saved
end

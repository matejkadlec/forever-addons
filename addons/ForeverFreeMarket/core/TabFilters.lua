local _, FM = ...

-- What a tab lists: the filter set of each tab (its options, their defaults and ranges) and its Rarities

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local string_format = string.format

local CP = FM.CoreParts

-- The choices that stand in the marketplace's own rows and not among its filters, as the settings page's search finds them
-- (FRV-1354): noted once where the control is made, whose tooltip reads the same text. c: tabs (ids of the tabs that
-- have it), label (the tooltip's title), tip (a text, or a function that gives it), choices (a dropdown's entries, a list
-- or a function), place (where in the tab, nil: its row)
FM.ROW_CHOICES = {}
function FM.RowChoice(c)
    FM.ROW_CHOICES[#FM.ROW_CHOICES + 1] = c
    return c
end

---------------------------------------------------------------- filters of the Picks, Craft, Flip, Learn and Farm tabs (FRV-89)
-- Each of the five tabs has its own set (tableFilters.picks / .latest / .flips / .learn / .farm; Flip since 1.74, FRV-259,
-- Farm since 1.86, FRV-298), and so has Learn's list Level up (.levelup, FRV-1322), and reads only the options it has (FM.FILTER_TABS). Until 1.78 a tab could use one shared set instead (tableFilters.global,
-- "Use global filters", tableUseGlobal[tab]); FRV-277 removed it (FM.DropGlobalFilters).

FM.FILTER_DEFAULTS = {
    learn = true,         -- Include not learned recipes (Picks, Craft)
    overLevel = false,    -- Over character level: recipes up to the cap above your level (FRV-91)
    overLevelCap = 5,
    overSkill = true,     -- Over skill level: recipes up to the cap above your skill
    overSkillCap = 10,
    overRep = false,      -- Over reputation level (Picks, Craft; FRV-325): also recipes whose every way to learn them
                          -- asks for a standing you do not have; unchecked by default
    learnOverRep = true,  -- Over reputation level (Learn, FRV-325): the same, checked by default
    learnNoBop = true,    -- Exclude BoP (Learn, FRV-1282): no recipe whose pattern only drops and binds when picked up
                          -- (trade/sources/Reputation.lua FM.BopDrop); checked by default
    stations = false,     -- Include not learned crafting stations (Picks, Craft; FRV-362): also recipes that need a
                          -- station you do not have (trade/sources/CraftStations.lua FM.StationsPass); unchecked by default
    stationOverSkill = false, -- its Over skill level: also a station that asks for more skill than yours...
    stationOverSkillCap = 5,  -- ...up to this many points more
    noCraft = false,      -- Exclude crafting (Picks, FRV-209): no Craft and sell, Craft and wait or recipe to learn
    noVendor = false,     -- Exclude vendor flips (Picks; the Flip tab's Vendor flip rows since 1.89, FRV-327)
    noFlip = false,       -- Exclude AH flips (Picks, FRV-209; the Flip tab's Underpriced, Buy-out and Dip rows, FRV-327)
    noDip = true,         -- Exclude dip flips (Picks and the Flip tab, FRV-259): no Dip flip (FRV-135), checked by
                          -- default; its own option, always clickable (FRV-261)
    noListed = false,     -- Exclude already listed items (Picks): left out once your auctions reach the thresholds in use
                          -- (every one, or one of them: tableListedLogic, FRV-1087)
    listedCount = 1,      -- ... at least this many units listed (in use: tableListedCountOn)
    listedCountStack = 0, -- ... this many of an item that stacks (FRV-1122, the same box); 0: listedCount holds for it too
    listedValue = 1,      -- ... worth at least this much (copper) at your listing prices (tableListedValueOn)
    listedShare8 = 15,    -- ... at least this % of the item's C/8h (tableListedShare8On, FRV-389)
    listedShare24 = 5,    -- ... at least this % of its C/24h (tableListedShare24On, FRV-389)
    craftDiversity = 12,  -- Crafting diversity (Picks, FRV-364): at most this many different crafted items of yours on the
                          -- AH at once, the plan's new crafts included; 0 = no limit (8 until FRV-453; a saved value stays)
    noStock = false,      -- Exclude stock for crafting (Picks, FRV-90)
    allStock = false,     -- Stock of all characters (Picks, FRV-622): a pick uses what any of your characters holds,
                          -- mailed to the one that makes it; unchecked (default) only what that one holds
    allGold = false,      -- Gold of all characters (Picks, FRV-36): the budget counts your other characters' gold too
    profitable = true,    -- Profitable (Craft, FRV-291): only crafts that earn; unchecked, losing crafts too
    learnProfitable = false, -- Profitable (Learn, FRV-290): only recipes whose craft earns; unchecked by default
    skillUp = 0,          -- Skill up (Picks and Craft, FRV-291): at least this color at your skill now, 0 Gray (every
                          -- recipe), 1 Green, 2 Yellow, 3 Orange (trade/SkillUp.lua)
    farmMinLevel = 0,     -- Mob level from (Farm, FRV-298): 0 follows your level (15 below it, FM.FarmLevelRange)
    farmMaxLevel = 0,     -- Mob level to: 0 follows your level (2 above it)
    farmElites = false,   -- Elites (Farm, FRV-298): open-world elites listed too
    farmDungeons = false, -- Dungeons (Farm, FRV-303): dungeon mobs listed with their value per kill and no rate
    farmNodes = true,     -- Nodes (Farm, FRV-525): herb nodes and ore veins (FRV-538) from your own gathers listed
    farmSession = 2,      -- Session (Farm, FRV-599): the hours you farm one mob at a time; what they bring is set
                          -- against the item's buyers (FM.FarmDepthValue)
    farmZone = "",        -- Zone (Farm, FRV-701): the rows of this zone or dungeon only, by the name they show; "" = all
    farmByZone = false,   -- By zone (Farm, FRV-701): one row per zone instead of its areas (FM.FarmZoneRows)
    farmMeasured = false, -- Only what I measured (Farm, FRV-702): the rows with your own pace there (FM.FarmMeasured)
    levelVendor = true,   -- Recipes from (Level up, FRV-1322): the ways to learn that count: a vendor's pattern...
    levelTrainer = true,  -- ...a trainer, also one not opened yet...
    levelAH = true,       -- ...a pattern on the AH
    levelCraftOver = true, -- Craft over character level (Level up): also products that need a higher level than yours
    levelLearnOver = false, -- Learn over character level (Level up): also ways to learn and ranks that do
}
FM.FILTER_SETS = { "picks", "latest", "flips", "learn", "farm", "levelup" }

-- The options each tab has; the recipe options belong to the tabs with recipes
local ALL_TABS = { picks = true, latest = true, learn = true }
FM.FILTER_TABS = {
    learn = { picks = true, latest = true },
    overLevel = ALL_TABS, overLevelCap = ALL_TABS, overSkill = ALL_TABS, overSkillCap = ALL_TABS,
    overRep = { picks = true, latest = true }, learnOverRep = { learn = true }, -- FRV-325: Learn's own default
    learnNoBop = { learn = true }, -- FRV-1282
    stations = { picks = true, latest = true }, stationOverSkill = { picks = true, latest = true }, -- FRV-362
    stationOverSkillCap = { picks = true, latest = true },
    noCraft = { picks = true }, noVendor = { picks = true, flips = true }, noFlip = { picks = true, flips = true },
    noDip = { picks = true, flips = true },
    noListed = { picks = true }, listedCount = { picks = true }, listedCountStack = { picks = true },
    listedValue = { picks = true },
    listedShare8 = { picks = true }, listedShare24 = { picks = true }, craftDiversity = { picks = true },
    noStock = { picks = true }, allStock = { picks = true }, allGold = { picks = true },
    profitable = { latest = true }, learnProfitable = { learn = true }, skillUp = { picks = true, latest = true },
    farmMinLevel = { farm = true }, farmMaxLevel = { farm = true }, farmElites = { farm = true },
    farmDungeons = { farm = true }, farmNodes = { farm = true }, farmSession = { farm = true },
    farmZone = { farm = true }, farmByZone = { farm = true }, farmMeasured = { farm = true },
    levelVendor = { levelup = true }, levelTrainer = { levelup = true }, levelAH = { levelup = true },
    levelCraftOver = { levelup = true }, levelLearnOver = { levelup = true },
}

-- Whole numbers within each box's range: the caps from 0, the thresholds from 1 (0 or empty becomes 1; the shares are
-- percent, FRV-389), the units of an item that stacks 0 to 9999 (0 or empty: the other number, FRV-1122); Skill up's choice 0 to 3; Farm's Mob level 0 to 99 (0 or empty follows your level); Crafting
-- diversity 0 to 99 (0 or empty: no limit, FRV-364); Farm's Session 1 to 8 hours (FRV-599); a text stays as it is (Farm's
-- Zone, FRV-701)
local FILTER_RANGE = {
    overLevelCap = { 0, 99 }, overSkillCap = { 0, 999 }, stationOverSkillCap = { 0, 999 }, listedCount = { 1, 999 },
    listedCountStack = { 0, 9999 }, listedValue = { 1, 999 * 10000 + 9999 },
    listedShare8 = { 1, 100 }, listedShare24 = { 1, 100 }, craftDiversity = { 0, 99 },
    skillUp = { 0, 3 }, -- a dropdown's choice (Gray to Orange), FRV-291
    farmMinLevel = { 0, 99 }, farmMaxLevel = { 0, 99 },
    farmSession = { 1, 8 },
}
function FM.FilterClamp(key, value)
    local range = FILTER_RANGE[key]
    if type(FM.FILTER_DEFAULTS[key]) == "string" then return type(value) == "string" and value or FM.FILTER_DEFAULTS[key] end
    if not range then return value and true or false end
    local n = math_floor(tonumber(value) or 0)
    if n < range[1] then n = range[1] end
    if n > range[2] then n = range[2] end
    return n
end

-- A set filled in: missing or broken values get their default, numbers their range
local function FillFilterSet(set)
    if type(set) ~= "table" then set = {} end
    for key, default in pairs(FM.FILTER_DEFAULTS) do
        local value = set[key]
        if type(value) ~= type(default) then value = default end
        set[key] = FM.FilterClamp(key, value)
    end
    return set
end

-- The four thresholds of "Exclude already listed items" (FRV-389): the filter's key and the setting that says it is in use
FM.LISTED_THRESHOLDS = {
    { key = "listedCount", setting = "tableListedCountOn" },
    { key = "listedValue", setting = "tableListedValueOn" },
    { key = "listedShare8", setting = "tableListedShare8On" },
    { key = "listedShare24", setting = "tableListedShare24On" },
}

-- Whether one reached threshold is enough (Settings > Picks, FRV-1087); else every one in use has to be reached
function FM.ListedAny()
    return FM.GetSettings().tableListedLogic == "any"
end

-- Whether a threshold of "Exclude already listed items" is in use (its box in the Picks Filters dialog, FRV-389); key = the
-- filter's key (listedCount, listedValue, listedShare8, listedShare24). nil for any other key
function FM.ListedThresholdOn(key, settings)
    for _, t in ipairs(FM.LISTED_THRESHOLDS) do
        if t.key == key then return (settings or FM.GetSettings())[t.setting] == true end
    end
    return nil
end

-- Every tab's set at its defaults (the settings page's Defaults, ui/SettingsDefaults.lua)
function FM.DefaultFilterSets()
    local sets = {}
    for _, name in ipairs(FM.FILTER_SETS) do sets[name] = FillFilterSet(nil) end
    return sets
end

-- The stored set by name (picks, latest, flips, learn, farm, levelup), filled in
function FM.FilterSet(name)
    local s = FM.GetSettings()
    if type(s.tableFilters) ~= "table" then
        if s == FM.DEFAULTS then return FillFilterSet(nil) end -- no saved data yet: the defaults, nothing stored
        FM.MigrateFilters(s)
    end
    local set = s.tableFilters[name]
    if type(set) ~= "table" then
        set = FillFilterSet(nil)
        s.tableFilters[name] = set
    end
    return set
end

-- The filters a tab applies: its own set, and the set's name (the tab's id)
function FM.TableFilters(tab)
    return FM.FilterSet(tab), tab
end

-- Picks' filters exclude every kind of pick (FRV-209): Exclude crafting, Exclude vendor flips and Exclude AH flips are
-- all checked in Picks' set, so its list shows a message in place of rows
function FM.PicksAllExcluded()
    local set = FM.TableFilters("picks")
    return set.noCraft == true and set.noVendor == true and set.noFlip == true
end

-- The tabs' filters are the character's own, whatever the Settings scope (FRV-674): the line of the Filters dialogs
-- (ui/Filters.lua) and the end of a filter's tooltip
FM.FILTERS_OWN = "These filters are this character's own"
FM.FILTER_OWN = "This character's own, whatever the Settings scope."

---------------------------------------------------------------- Rarities of Picks, Craft, Flip, Learn and Items (FRV-278)
-- Each of these tabs (Learn since 1.80, FRV-290; Vendor's went with its tab in 1.89, FRV-327) has its own selection (tableRarities[tab]: a quality set to false is unchecked; every quality
-- is checked by default), saved like the tabs' other filters (FM.CHAR_FILTERS). It filters the item a row is about,
-- never its materials: the crafted item (Craft, the crafting picks), the item bought to resell (Flip and its Vendor
-- flips, their picks), the item listed (Stock picks), the item a recipe to learn makes (Learn). Picks applies it in its plan
-- (trade/picks/), the other tabs in ui/table/Rows.lua
FM.RARITY_TABS = { picks = true, latest = true, flips = true, learn = true, database = true } -- Database: FRV-77
local RARITY_ENGLISH = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary" }

-- A quality's name as the game writes it ("Common"), the English one without it
function FM.RarityName(quality)
    local name = _G["ITEM_QUALITY" .. tostring(quality) .. "_DESC"]
    if type(name) == "string" and name ~= "" and not FM.IsSecret(name) then return name end
    return RARITY_ENGLISH[quality] or tostring(quality)
end

-- The tab's saved selection, nil while every quality is checked
local function RaritySet(tab)
    local all = FM.GetSettings().tableRarities
    local set = type(all) == "table" and all[tab]
    return type(set) == "table" and next(set) ~= nil and set or nil
end

-- Whether the tab lists items of this quality (0 Poor to 5 Legendary)
function FM.TableRarityOn(tab, quality)
    local set = RaritySet(tab)
    return not (set and set[quality] == false)
end

-- A quality checked or unchecked on a tab; true when it changed
function FM.SetTableRarity(tab, quality, on)
    on = on and true or false
    if not FM.RARITY_TABS[tab] or type(quality) ~= "number" or FM.TableRarityOn(tab, quality) == on then return false end
    local s = FM.GetSettings()
    if type(s.tableRarities) ~= "table" then s.tableRarities = {} end
    local set = s.tableRarities[tab]
    if type(set) ~= "table" then
        set = {}
        s.tableRarities[tab] = set
    end
    if on then set[quality] = nil else set[quality] = false end
    return true
end

-- The item's quality is unchecked on the tab (an item whose quality is not known yet stays listed); and that quality
function FM.TableRarityHidden(tab, key)
    if not FM.RARITY_TABS[tab] then return false end
    local set = RaritySet(tab)
    if not set then return false end
    local quality = FM.ItemQuality and FM.ItemQuality(key)
    if type(quality) == "number" and set[quality] == false then return true, quality end
    return false
end

-- The footer's note while a quality is unchecked: "  ·  Common hidden", "  ·  2 rarities hidden"; "" else
function FM.TableRaritiesNote(tab)
    if not FM.RARITY_TABS[tab] then return "" end
    local off, first = 0, nil
    for quality = 0, 5 do
        if not FM.TableRarityOn(tab, quality) then
            off = off + 1
            first = first or quality
        end
    end
    if off == 0 then return "" end
    if off == 1 then return "  ·  " .. FM.RarityName(first) .. " hidden" end
    return string_format("  ·  %d rarities hidden", off)
end

CP.FillFilterSet = FillFilterSet

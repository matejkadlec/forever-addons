local _, FM = ...

-- The saved variables root at load (FM.InitializeSavedData) and the one-time migrations of the settings in it

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber

local CP = FM.CoreParts
local REMOVED_SETTINGS, FillFilterSet = CP.REMOVED_SETTINGS, CP.FillFilterSet
local CopyValue, SameValue = CP.CopyValue, CP.SameValue

-- The saved format's version (ForeverMarketDB.version, FRV-437): raised whenever a build changes the saved format in a
-- way an older build must not touch. A build that loads a higher version than its own (a player who went back to an
-- older release: CurseForge offers every file) runs no one-time repair, migration or cleanup of old data
-- (FM.SavedDataNewer: the conversions of FM.InitializeSavedData, the stray buckets' fold, the key migration and the
-- repairs of FM.R), keeps the higher version and says so once per session; it still fills in and checks the settings
-- it reads, and a realm bucket it makes itself (no keyVersion yet: a new realm or faction, /ffm wipe confirm) gets its
-- marks as on any data. Each repair's own mark is compared with >= too, so data a newer build repaired is left alone.
-- Until 1.118 the version was set to 1 and never read. 2 = per-scan records in the compact format (1.293, FRV-883, core/Records.lua)
FM.DB_VERSION = 2

-- Whether the saved data comes from a newer build than this one (ForeverMarketDB.version above FM.DB_VERSION)
function FM.SavedDataNewer()
    return FM.dataNewer == true
end

local NEWER_DATA = "Failed to check the saved data: it was saved by a newer version of Forever Free Market. Update the "
    .. "AddOn; until then nothing is repaired or converted."

-- Create or load the saved variables root and fill in missing settings
function FM.InitializeSavedData()
    -- whether the account had saved data before this load: the tour offers itself to a new install only (FRV-159)
    local existed = type(ForeverMarketDB) == "table"
    local lost = false -- the game did not load it, though this character saved it before (FRV-1174, core/SavedLimit.lua)
    if not existed then
        lost = FM.NoteFailedLoad ~= nil and FM.NoteFailedLoad()
        ForeverMarketDB = {}
    end
    local db = ForeverMarketDB
    -- a version that is not a number reads as none: this build's is set
    FM.dataNewer = type(db.version) == "number" and db.version > FM.DB_VERSION
    if not FM.dataNewer then
        db.version = FM.DB_VERSION
    elseif not FM.newerDataSaid then
        -- once per session, after the login lines
        FM.newerDataSaid = true
        if C_Timer and C_Timer.After then
            C_Timer.After(5, function() FM.PrintError(NEWER_DATA) end)
        else
            FM.PrintError(NEWER_DATA)
        end
    end
    -- the Market Data's stand-in is no saved data (FRV-817): should a logout ever have left one, your snapshot takes its place
    for _, r in pairs(type(db.realms) == "table" and db.realms or {}) do
        if type(r) == "table" and type(r.last) == "table" and r.last.source == "pack" then r.last = r.last.own end
    end
    local convert = not FM.dataNewer -- the one-time conversions of old data below run only on data of this build or older
    if type(db.settings) ~= "table" then db.settings = {} end
    -- the Invest pair became two checkboxes (FRV-126): a choice saved before stays, the % or the amount alone
    if convert and db.settings.tableInvestPctOn == nil and db.settings.tableInvestManual ~= nil then
        db.settings.tableInvestPctOn = db.settings.tableInvestManual ~= true
    end
    -- Auto-refresh and its triggers' defaults of 1.236 (FRV-1080): before the defaults fill what is missing
    if convert then FM.MigrateAutoTriggers(db, existed) end
    for key, value in pairs(FM.DEFAULTS) do
        -- a setting of the wrong kind (a table default saved as something else) gets the default too
        if db.settings[key] == nil or (type(value) == "table" and type(db.settings[key]) ~= "table") then
            -- a table default is copied: the saved table must never be the default itself
            if type(value) == "table" then
                local copy = {}
                for k, v in pairs(value) do copy[k] = v end
                value = copy
            end
            db.settings[key] = value
        end
    end
    if convert then
        -- the Materials tab is gone (1.18): a table saved on it opens on the default tab, its saved sort goes
        if db.settings.tableTab == "mats" then db.settings.tableTab = nil end
        if type(db.settings.tableSort) == "table" then db.settings.tableSort.mats = nil end
        -- 1.89: the Vendor tab's rows are Flip's (FRV-327), Favorites, Watchlist and Ignored are lists of Items
        -- (FRV-328): a table saved on one of them opens there (each list keeps its saved sort, tableSort.favs / .watch
        -- / .ignored); the Vendor tab's sort goes, Flip has its own
        local savedTab = db.settings.tableTab
        if savedTab == "vendor" then
            db.settings.tableTab = "flips"
        elseif savedTab == "favs" or savedTab == "watch" or savedTab == "ignored" then
            db.settings.tableTab, db.settings.tableItemsList = "database", savedTab
        end
        if type(db.settings.tableSort) == "table" then db.settings.tableSort.vendor = nil end
        -- the global filters go (FRV-277): every table of settings takes their values first, once
        FM.DropGlobalFilters(db)
    end
    -- the filter sets of the tabs, filled in (made from the options of before 1.29 where there are none yet)
    FM.MigrateFilters(db.settings)
    if convert then
        -- the four thresholds of "Exclude already listed items" (FRV-389): once, after the sets are in place
        FM.MigrateListedThresholds(db)
        FM.MigrateItemClick(db)
        for _, key in ipairs(REMOVED_SETTINGS) do db.settings[key] = nil end
    end
    -- the dropdowns became inputs (1.32, FRV-86): a saved step stays, the old "Any" minimum profit (nothing saved)
    -- got the default 1c above, a broken value gets the default
    for key in pairs(FM.SETTING_RANGE) do
        db.settings[key] = FM.SettingClamp(key, db.settings[key]) or FM.DEFAULTS[key]
    end
    -- the settings with fixed choices (FRV-558 to FRV-560): one of them, else the default
    for key, choices in pairs(FM.SETTING_CHOICES) do
        if not choices[db.settings[key]] then db.settings[key] = FM.DEFAULTS[key] end
    end
    -- the Picks pairs (FRV-126): booleans, one box at least checked (the %), a logic of the two choices
    for _, pair in pairs(FM.PICK_PAIRS) do
        local s = db.settings
        s[pair.pct], s[pair.manual] = s[pair.pct] == true, s[pair.manual] == true
        if not s[pair.pct] and not s[pair.manual] then s[pair.pct] = true end
        if not FM.PICK_LOGIC[s[pair.logic]] then s[pair.logic] = FM.DEFAULTS[pair.logic] end
    end
    -- the window priorities (FRV-219): one of the three choices
    for _, key in ipairs({ "windowMarket", "windowSniper" }) do
        if not FM.WINDOW_PRIORITY[db.settings[key]] then db.settings[key] = FM.DEFAULTS[key] end
    end
    if type(db.realms) ~= "table" then db.realms = {} end
    -- the bag and bank counts of the items with full depth (R.inv) were written only for reading outside the game (FRV-85)
    for _, r in pairs(convert and db.realms or {}) do
        if type(r) == "table" then r.inv = nil end
    end
    -- the items with full depth were R.watch until 1.80 (FRV-144: "watch" is the price watch's word now): every bucket,
    -- before FM.R folds stray ones, gets its entries under R.depth, the stronger reason per item where it has both, and
    -- R.watch goes. The old table is its own mark: a bucket without it is left alone, so a second load changes nothing,
    -- and entries an older build writes there again later join R.depth at the next load
    for _, r in pairs(convert and db.realms or {}) do
        if type(r) == "table" and r.watch ~= nil then
            if type(r.watch) == "table" then
                if type(r.depth) ~= "table" then r.depth = {} end
                for key, flag in pairs(r.watch) do
                    local current = r.depth[key]
                    if current == nil or (FM.DEPTH_PRIORITY[flag] or 0) > (FM.DEPTH_PRIORITY[current] or 0) then
                        r.depth[key] = flag
                    end
                end
            end
            r.watch = nil
        end
    end
    -- the tour's state at the root of the saved data (core/Tour.lua, FRV-159): made once, mended where broken
    if FM.TourInit then FM.TourInit(db, existed or lost) end
    -- the mark of the chat line about the shared channel, which 1.235 and 1.236 printed once (FRV-1168)
    if convert then db.shareTold = nil end
    -- the gear's required levels and rarities (core/Store.lua, FRV-571): of this client build and of stored items only
    if FM.GearInfoInit then FM.GearInfoInit(db) end
    FM.db = db
end

-- 1.29 (FRV-89): the options of the filter row move into the filters dialogs. Today's values carry over into each
-- tab's own set where the meaning is the same ("Not learned" -> Include not learned recipes on Picks and Craft,
-- "Ignore vendor" -> Exclude vendor flips, "Above current skill" / "Max. above current skill" -> Over skill level /
-- its cap on all three); "Ignore stock" has no successor with its meaning, the new options start at their defaults.
-- The old keys go.
local OLD_FILTER_KEYS = { "tableLearn", "tableIgnoreStock", "tableIgnoreVendor", "tableLearnHigher", "tableLearnMaxAbove" }
function FM.MigrateFilters(s)
    if type(s.tableFilters) ~= "table" then
        local sets = {}
        for _, name in ipairs(FM.FILTER_SETS) do sets[name] = FillFilterSet(nil) end
        for _, name in ipairs({ "picks", "latest", "learn" }) do
            local set = sets[name]
            if s.tableLearn ~= nil and name ~= "learn" then set.learn = s.tableLearn and true or false end
            if s.tableLearnHigher ~= nil then set.overSkill = s.tableLearnHigher ~= false end
            if type(s.tableLearnMaxAbove) == "number" then set.overSkillCap = FM.FilterClamp("overSkillCap", s.tableLearnMaxAbove) end
        end
        if s.tableIgnoreVendor ~= nil then sets.picks.noVendor = s.tableIgnoreVendor == true end
        s.tableFilters = sets
    end
    for _, name in ipairs(FM.FILTER_SETS) do s.tableFilters[name] = FillFilterSet(s.tableFilters[name]) end
    for _, key in ipairs(OLD_FILTER_KEYS) do s[key] = nil end
end

-- 1.78 (FRV-277): the global filters go, and nothing a character sees changes. A tab that used the global set ("Use
-- global filters" checked, tableUseGlobal[tab]) takes its values for the options the tab has into its own set; a tab on
-- its own set keeps it; then the global set and tableUseGlobal go. Done once for the account's table and every
-- character's own table of every realm (R.settings[char], FRV-228), marked by db.globalFiltersGone. A character's own
-- table read the account's value for a key it did not hold (its first read copied it): its tabs follow the account's
-- tableUseGlobal then, and a table that held only its own tableUseGlobal gets a copy of the account's sets to merge into.
-- A set the global values come from that is missing or broken reads as the defaults, as FM.FilterSet read it
local GLOBAL_FILTERS_GONE = 1
local GLOBAL_TABS = { "picks", "latest", "flips", "learn" }

-- The global set's values into the sets of the tabs that used it; then the global set goes
local function MergeGlobal(sets, use)
    local global = FillFilterSet(CopyValue(sets.global))
    -- the options a tab got after 1.78 (Flip's Exclude vendor flips and Exclude AH flips, 1.89, FRV-327): the global
    -- set never decided them for that tab (its noFlip was Picks' only)
    local later = { flips = { noVendor = true, noFlip = true } }
    for _, tab in ipairs(GLOBAL_TABS) do
        if use[tab] == true then
            local set = type(sets[tab]) == "table" and sets[tab] or {}
            for key, tabs in pairs(FM.FILTER_TABS) do
                if tabs[tab] and not (later[tab] and later[tab][key]) then set[key] = global[key] end
            end
            sets[tab] = set
        end
    end
    sets.global = nil
end

function FM.DropGlobalFilters(db)
    if type(db) ~= "table" or type(db.settings) ~= "table" then return end
    if (tonumber(db.globalFiltersGone) or 0) >= GLOBAL_FILTERS_GONE then return end
    local account = db.settings
    local accountUse = type(account.tableUseGlobal) == "table" and account.tableUseGlobal or {}
    local accountSets = type(account.tableFilters) == "table" and account.tableFilters or nil
    -- the characters' own tables first, against the account's values as they were
    for _, r in pairs(type(db.realms) == "table" and db.realms or {}) do
        for _, own in pairs(type(r) == "table" and type(r.settings) == "table" and r.settings or {}) do
            if type(own) == "table" then
                local ownUse = type(own.tableUseGlobal) == "table" and own.tableUseGlobal or nil
                if type(own.tableFilters) ~= "table" and ownUse and accountSets and not SameValue(ownUse, accountUse) then
                    own.tableFilters = CopyValue(accountSets)
                end
                if type(own.tableFilters) == "table" then MergeGlobal(own.tableFilters, ownUse or accountUse) end
                own.tableUseGlobal = nil
            end
        end
    end
    if accountSets then MergeGlobal(accountSets, accountUse) end
    account.tableUseGlobal = nil
    db.globalFiltersGone = GLOBAL_FILTERS_GONE
end

-- 1.107 (FRV-389): "Exclude already listed items" has four thresholds, each in use or not (FM.LISTED_THRESHOLDS); a
-- filter that was in use excludes exactly what it did before. Once, for the account's table and every character's own
-- table of every realm that holds its own tableFilters (a table without them reads the account's values at its first
-- read, as for every new key), each by its own Picks set: the count in use; the value in use only above 1c (1c was no
-- value threshold); with the filter checked both shares not in use (his call, FRV-389), unchecked the shares at their
-- defaults (C/8h in use, C/24h not). listedCount and listedValue are kept, the two shares start at their defaults
-- (FillFilterSet). Marked by db.listedThresholds
local LISTED_THRESHOLDS = 1

-- One table of settings by its own Picks set (a missing or broken set reads as the defaults)
local function ListedThresholdsOf(t)
    local sets = type(t.tableFilters) == "table" and t.tableFilters or {}
    local picks = type(sets.picks) == "table" and sets.picks or {}
    local value = type(picks.listedValue) == "number" and FM.FilterClamp("listedValue", picks.listedValue) or 1
    local checked = picks.noListed == true
    t.tableListedCountOn = true
    t.tableListedValueOn = value > 1
    t.tableListedShare8On = not checked
    t.tableListedShare24On = false
end

function FM.MigrateListedThresholds(db)
    if type(db) ~= "table" or type(db.settings) ~= "table" then return end
    if (tonumber(db.listedThresholds) or 0) >= LISTED_THRESHOLDS then return end
    for _, r in pairs(type(db.realms) == "table" and db.realms or {}) do
        for _, own in pairs(type(r) == "table" and type(r.settings) == "table" and r.settings or {}) do
            if type(own) == "table" and type(own.tableFilters) == "table" then ListedThresholdsOf(own) end
        end
    end
    ListedThresholdsOf(db.settings)
    db.listedThresholds = LISTED_THRESHOLDS
end

-- "Ctrl+Alt+click an item: find it in the Items tab" (databaseClick, until 1.197) became the action Open item in Forever
-- Free Market (FRV-711): an install that had it off gets that action without a click, once; a click you gave it stays.
-- The old key goes with REMOVED_SETTINGS
local ITEM_CLICK = 1
function FM.MigrateItemClick(db)
    if type(db) ~= "table" or type(db.settings) ~= "table" then return end
    if (tonumber(db.itemClick) or 0) >= ITEM_CLICK then return end
    if db.settings.databaseClick == false then
        if type(db.settings.clicks) ~= "table" then db.settings.clicks = {} end
        if db.settings.clicks["item.find"] == nil then db.settings.clicks["item.find"] = "NONE" end
    end
    db.itemClick = ITEM_CLICK
end

-- 1.236 (FRV-1080): "Auto-refresh" is on by default, with five of its triggers ticked (FM.DEFAULTS). Triggers that still
-- are the defaults of the version that saved them get the new ones, once: the account's, and those of every character that
-- holds its own (R.settings; one without any reads the account's). Triggers you changed stay as they are. A missing key
-- reads as it did until then: the account's as the old default, a character's as the account's.
-- db.autoTriggers says whose defaults they are, by the last such change: none = until 1.198, a finished deep scan alone;
-- 1 = 1.199 to 1.212, four (FRV-765); 2 = 1.213 to 1.235, all but the login and your auctions (FRV-771); 3 = these.
-- The last two of each came in 1.226 without a mark of their own (FRV-950), so data of any mark may lack them: what they
-- stand for ran in any case until then, so a missing one reads as on
local AUTO_TRIGGERS_MARK = 3
local OLD_TRIGGERS = {
    [0] = { tableAutoScan = true, tableAutoFeed = false, tableAutoMail = false, tableAutoLogin = false,
        tableAutoInputs = false, tableAutoBuy = false, tableAutoCraft = false, tableAutoAuctions = false,
        tableAutoStock = false, tableAutoRecipes = false, tableAutoCharacter = true, tableAutoLate = true },
    [1] = { tableAutoScan = true, tableAutoFeed = true, tableAutoMail = false, tableAutoLogin = false,
        tableAutoInputs = true, tableAutoBuy = false, tableAutoCraft = false, tableAutoAuctions = false,
        tableAutoStock = false, tableAutoRecipes = true, tableAutoCharacter = true, tableAutoLate = true },
    [2] = { tableAutoScan = true, tableAutoFeed = true, tableAutoMail = true, tableAutoLogin = false,
        tableAutoInputs = true, tableAutoBuy = true, tableAutoCraft = true, tableAutoAuctions = false,
        tableAutoStock = true, tableAutoRecipes = true, tableAutoCharacter = true, tableAutoLate = true },
}

-- One table's triggers as they were read (base: what a missing one read), then as they are from now on; defaults: those of
-- the version that saved them
local function TriggersOf(t, base, defaults)
    local was, same = {}, true
    for key, old in pairs(defaults) do
        was[key] = t[key]
        if was[key] == nil then was[key] = base[key] end
        if was[key] ~= old then same = false end
    end
    for key in pairs(defaults) do
        if same then t[key] = FM.DEFAULTS[key] else t[key] = was[key] end
    end
    return was
end

-- existed: the data was saved by an earlier version (no new install), in which Auto-refresh not set is off, as it was then
function FM.MigrateAutoTriggers(db, existed)
    if type(db) ~= "table" or type(db.settings) ~= "table" then return end
    local mark = tonumber(db.autoTriggers) or 0
    if mark >= AUTO_TRIGGERS_MARK then return end
    if existed and db.settings.tablePicksLock == nil then db.settings.tablePicksLock = true end
    local defaults = OLD_TRIGGERS[mark >= 2 and 2 or mark >= 1 and 1 or 0]
    local account = TriggersOf(db.settings, defaults, defaults)
    for _, r in pairs(type(db.realms) == "table" and db.realms or {}) do
        for _, own in pairs(type(r) == "table" and type(r.settings) == "table" and r.settings or {}) do
            local any = false
            for key in pairs(defaults) do any = any or type(own) == "table" and own[key] ~= nil end
            if any then TriggersOf(own, account, defaults) end
        end
    end
    db.autoTriggers = AUTO_TRIGGERS_MARK
end

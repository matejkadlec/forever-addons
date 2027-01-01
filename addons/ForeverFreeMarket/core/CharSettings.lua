local _, FM = ...

-- Where a setting is read and written: FM.GetSettings, the settings per character with their scope and the filters each
-- character has of its own

local type = type
local pairs = pairs
local ipairs = ipairs

local CP = FM.CoreParts
local REMOVED_SETTINGS, FillFilterSet = CP.REMOVED_SETTINGS, CP.FillFilterSet

---------------------------------------------------------------- settings per character (FRV-228), their scope (FRV-254)
-- The settings that decide what a character's plan and rows show (FM.CHAR_SETTINGS) have a scope each
-- character picks on the settings page ("Settings scope"): "All characters" (the default) reads and writes the
-- account's values, shared by every character on it; "This character" its own. Everything else stays one value for
-- the account (windows and their places, tooltips, the open tab, sort orders, Favorites, Ignored, the sniper but its
-- sounds, price thresholds and vendor items (FRV-558, FRV-560, FRV-1319), the scans, Enable marketplace / sniper).
--   * R.settings[char] = { [key] = value }: a character's own values, in the realm and faction bucket, by the
--     character's key (FM.PlayerName); R.settingsScope[char] = { s = "all" | "char", m = SCOPE_RULE } its scope (m: the
--     rule that chose it for a character of before 1.75, nil when you chose it). The account's values are in
--     ForeverMarketDB.settings
--   * the first switch to This character copies the account's values as they are then into its own table; a switch
--     back to All characters keeps that table, so the next switch to This character brings its values back
--   * a character of 1.68 to 1.74 (FRV-228: every character had its own values) gets a scope at its first login with
--     this version: This character when its own values differ from the account's (so nothing it shows changes), else
--     All characters and its table goes (it held the account's values: nothing is lost, and a first switch copies
--     the account's values as they are then). A character with no table starts on All characters
--   * on This character a key its table does not hold (one added by a later version, a broken value dropped at load)
--     takes the account's value at its first read (the default when the account has none), copied into the character's
--     table, so neither a later change on All characters reaches it nor the account's table is changed in place. Where
--     nothing is a choice (FM.CHAR_NIL) a character's nothing stays nothing
--   * FM.GetSettings() is the one way in and out, for every key: it returns a view that reads and writes a key of
--     FM.CHAR_SETTINGS in the table of the character's scope, one of FM.CHAR_FILTERS in the character's filters and every
--     other key in the account's. No file reads
--     ForeverMarketDB.settings itself (tests/foreverfreemarket/charsettings_test.lua checks that)
--   * until the character's key is known (its GUID and the realm, from PLAYER_LOGIN on) the account's values are read,
--     and a key set in that time is kept for the session and goes where the scope says once the key is found (review
--     round 1 of PR 94). Two characters nobody can tell apart (the same first name without a surname) share one key
--     and so one scope and one table, like their other records
-- The tabs' filters (FM.CHAR_FILTERS) have no scope: they are always the character's own (FRV-674), see below
FM.CHAR_SETTINGS = {
    -- the Picks row
    tableInvestPicks = true, tableInvestPct = true, tableInvestPctOn = true, tableInvestManual = true, tableInvestAmount = true,
    tableProfitPct = true, tableProfitPctOn = true, tableProfitAmount = true, tableProfitManual = true,
    tablePicksLock = true,
    -- Settings > General: what computes by itself while it is on (FRV-721)
    tableAutoScan = true, tableAutoFeed = true, tableAutoMail = true, tableAutoLogin = true, tableAutoInputs = true,
    tableAutoBuy = true, tableAutoCraft = true, tableAutoAuctions = true, tableAutoStock = true, tableAutoRecipes = true,
    tableAutoCharacter = true, tableAutoLate = true,
    -- Settings > Picks: how long a hidden pick stays away, completed picks that leave by themselves (FRV-626, FRV-627)
    tablePicksHideMinutes = true, tablePicksHideDone = true,
    -- the Picks formula, the Picks tab's dropdown (FRV-368, FRV-369)
    tablePicksFormula = true,
    -- Settings > Tabs: which tabs the marketplace shows (FRV-330), their buttons' size and font (FRV-332)
    tableTabs = true, tableTabSize = true, tableTabFont = true, useAuctionatorTabs = true,
    -- the Profit tab's Realized / Expected switch (FRV-474)
    perfView = true,
    -- the settings panel's inputs of the plan and of the tabs' rows
    tableNoOutliers = true, tablePicksOverGold = true, tablePicksDynamic = true, tableInvestLogic = true,
    tableProfitLogic = true, tableListedLogic = true,
    tableCircPct = true, tableFirstPct = true, tableTimePct = true, tableMatRefHours = true,
    -- the minimum profit of Craft and Flip (FRV-559)
    tableMinCraftPctOn = true, tableMinCraftPct = true, tableMinCraftAmountOn = true, tableMinCraftAmount = true,
    tableMinCraftLogic = true,
    tableMinFlipPctOn = true, tableMinFlipPct = true, tableMinFlipAmountOn = true, tableMinFlipAmount = true,
    tableMinFlipLogic = true,
    -- Level up's lengths and options (FRV-1338, FRV-1339)
    levelUpMin = true, levelUpUsual = true, levelUpUsualLow = true, levelUpOptions = true,
    -- "Count my other characters" (FRV-11): their stock in the tooltips and Picks
    stockOtherChars = true,
    -- the sniper's sounds (FRV-560) and the taskbar flash of an offer (FRV-599)
    snipeOfferSound = true, snipeOfferSoundKit = true, snipeOfferChannel = true, snipeOfferGap = true, snipeOfferFlash = true,
    snipePurchaseSound = true, snipePurchaseSoundKit = true, snipePurchaseChannel = true, snipePurchaseGap = true,
    -- the sniper's vendor items with their list (FRV-1319, FRV-1320)
    snipeVendor = true, snipeVendorPctOn = true, snipeVendorPct = true, snipeVendorAmountOn = true, snipeVendorAmount = true,
    snipeVendorLogic = true, snipeVendorOnly = true, snipeVendorList = true,
    -- the items removed from the Selling tab (FRV-1342)
    sellRemoved = true,
}
-- and the sniper's price thresholds (FRV-558), every key of every section
for _, section in ipairs(FM.SNIPE_THR_SECTIONS) do
    for _, field in ipairs({ "Global", "Dynamic", "PctOn", "Pct", "AmountOn", "Amount", "Logic" }) do
        local key = "snipeThr" .. section.id .. field
        if FM.DEFAULTS[key] ~= nil then FM.CHAR_SETTINGS[key] = true end
    end
end

-- The filters of the tabs (FRV-674): always the character's own, whatever its Settings scope, so an alt can list only
-- skill-ups while the main lists everything.
--   * R.charFilters[char] = { m = FILTERS_COPIED, v = { [key] = value } }, in the realm and faction bucket by the
--     character's key. Made once, at the character's first login with this version, as a copy of the values it used until
--     then: its own table's (R.settings) on This character, else the account's. m marks that copy (a build that changes
--     how it is made raises it); from then on neither a change on another character nor a switch of the scope reaches it
--   * the values it was copied from stay where they are, read by nothing here any more: a new character starts from the
--     account's
--   * a key its table lacks (one a later version adds, a broken value dropped at load) takes the account's value at its
--     first read, as on This character
FM.CHAR_FILTERS = {
    -- the filters dialogs and the filter rows: each tab's own set (FM.FILTER_SETS)
    tableFilters = true,
    -- the thresholds of "Exclude already listed items" in use, the boxes of the Picks Filters dialog (FRV-389, FRV-587)
    tableListedCountOn = true, tableListedValueOn = true, tableListedShare8On = true, tableListedShare24On = true,
    -- and its Keep edits (FRV-188, FRV-621)
    tablePicksLockManual = true,
    -- the profession and the character dropdown (FRV-622), the Rarities of Picks, Craft, Flip, Learn and Items (FRV-278)
    tableProf = true, tableChar = true, tableRarities = true,
    -- Learn's Level up (FRV-539): its Target skill, the filter Sell products to vendors only, mode (FRV-629) and
    -- profession (FRV-1260)
    levelUpTarget = true, levelUpVendorOnly = true, levelUpMode = true, levelUpProf = true,
    -- the Upgrades tab's rarities, slots, "Upgrade" (FRV-244), "BIS", "BCS" (FRV-605) and "Set" (FRV-289; its Level
    -- range and scale are the character's already, R.charInfo)
    upgradeRarities = true, upgradeSlots = true, upgradeBIS = true, upgradeBCS = true, upgradeOnly = true,
    upgradeSets = true,
    -- the Profit tab's character dropdown (FRV-231) and its "Ignore non-profit purchases" (FRV-467)
    perfChar = true, perfOwn = true,
}
local FILTERS_COPIED = 1

-- The keys of a character's settings and filters where nil is a value it chose (or its own state): the profession
-- dropdown's two "any" entries, the Profit tab's character before a choice (FM.PerfWho), the character dropdown's logged-in
-- character (FRV-622, FM.TableChar), Level up's Target skill at the cap, Vendor only off (FRV-539) and no profession chosen
-- there yet (FRV-1260). In a character's own table
-- such a key never reads the account's value (review round 4 of PR 108: the account's is written by All characters since
-- 1.75)
FM.CHAR_NIL = { tableProf = true, perfChar = true, tableChar = true, levelUpTarget = true, levelUpVendorOnly = true,
    levelUpProf = true }

-- The two scopes (FRV-254) and the version of the rule that chose one for a character of before 1.75: a later
-- change of that rule raises it, so a character the earlier rule placed is looked at again
FM.SCOPES = { all = true, char = true }
local SCOPE_RULE = 1

local function CopyValue(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do copy[k] = CopyValue(v) end
    return copy
end

-- Two saved values the same: tables key by key, an empty table the same as none (nothing chosen either way)
local function SameValue(a, b)
    if type(a) == "table" and next(a) == nil then a = nil end
    if type(b) == "table" and next(b) == nil then b = nil end
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do
        if not SameValue(v, b[k]) then return false end
    end
    for k, v in pairs(b) do
        if a[k] == nil and not SameValue(nil, v) then return false end
    end
    return true
end

-- A character's saved settings or filters as the rest of the code expects them, like the account's at load: numbers
-- within their ranges, the Picks pairs as booleans with one box checked, a logic of the two choices, tables as tables with
-- every filter set filled in. A value of the wrong kind goes: the account-wide one, or the default, is read then
local function NormalizeCharSettings(own)
    local function Own(key) return own[key] ~= nil and (FM.CHAR_SETTINGS[key] or FM.CHAR_FILTERS[key]) end
    for key in pairs(FM.SETTING_RANGE) do
        if Own(key) then own[key] = FM.SettingClamp(key, own[key]) end
    end
    -- the settings with fixed choices (FRV-558 to FRV-560), a sound's SOUNDKIT key a string
    for key, choices in pairs(FM.SETTING_CHOICES) do
        if Own(key) and not choices[own[key]] then own[key] = nil end
    end
    for _, key in ipairs({ "snipeOfferSoundKit", "snipePurchaseSoundKit" }) do
        if own[key] ~= nil and type(own[key]) ~= "string" then own[key] = nil end
    end
    -- the retired settings a character's table may still hold (REMOVED_SETTINGS; not on a newer build's data)
    if not FM.SavedDataNewer() then
        for _, key in ipairs(REMOVED_SETTINGS) do own[key] = nil end
    end
    for _, pair in pairs(FM.PICK_PAIRS) do
        if own[pair.pct] ~= nil or own[pair.manual] ~= nil then
            own[pair.pct], own[pair.manual] = own[pair.pct] == true, own[pair.manual] == true
            if not own[pair.pct] and not own[pair.manual] then own[pair.pct] = true end
        end
        if own[pair.logic] ~= nil and not FM.PICK_LOGIC[own[pair.logic]] then own[pair.logic] = nil end
    end
    for _, key in ipairs({ "tableFilters", "tableRarities", "tableTabs", "upgradeRarities", "upgradeSlots",
        "snipeVendorList", "sellRemoved" }) do
        if own[key] ~= nil and type(own[key]) ~= "table" then own[key] = nil end
    end
    if own.tableFilters then
        for _, name in ipairs(FM.FILTER_SETS) do own.tableFilters[name] = FillFilterSet(own.tableFilters[name]) end
    end
    for key, default in pairs(FM.DEFAULTS) do
        if type(default) == "boolean" and Own(key) and type(own[key]) ~= "boolean" then own[key] = nil end
    end
end

-- Whether a character's own values (normalized) show anything else than the account's: a key it holds that differs,
-- or a key where its nothing is a choice (FM.CHAR_NIL) that the account holds
local function DiffersFromAccount(own)
    for key in pairs(FM.CHAR_SETTINGS) do
        if own[key] ~= nil or FM.CHAR_NIL[key] then
            if not SameValue(own[key], FM.db.settings[key]) then return true end
        end
    end
    return false
end

-- What the view holds while the character's key is not found yet: the keys set in that time (earlyWrites, NONE
-- for a key set to nil), moved where the scope says once the key is found, and the copies of the account's tables it
-- handed out (earlyReads: a caller may change such a table in place, which must never reach the account's before the
-- scope is known)
local NONE = {}
local earlyWrites, earlyReads = {}, {}

-- The logged-in character's key once known: FM.PlayerName is the character's key for good once its GUID can be read
-- and the realm is known. Found once, it stays for the session. Never before PLAYER_LOGIN (loggedIn): the realm and
-- faction are known from then on and FM.R() creates the bucket then (ForeverFreeMarket.lua); a setting read while the
-- AddOn loads (the settings panel's first refresh) must not ask for the bucket earlier (review round 3 of PR 94)
local charKey, charScope
local loggedIn = false

-- The bucket's tables of the characters' own values and their scopes (FM.R() each time: /ffm wipe confirm makes a new
-- bucket that keeps both)
local function OwnTables()
    local r = FM.R()
    if type(r.settings) ~= "table" then r.settings = {} end
    if type(r.settingsScope) ~= "table" then r.settingsScope = {} end
    return r.settings, r.settingsScope
end

-- A character's own table made from the account's values as they are now (a table handed out before the key was
-- known is that copy)
local function CopyOfAccount()
    local own = {}
    for name in pairs(FM.CHAR_SETTINGS) do
        local value = FM.db.settings[name]
        if value ~= nil then own[name] = earlyReads[name] or CopyValue(value) end
    end
    NormalizeCharSettings(own)
    return own
end

-- The character's filters for the session's first look (FRV-674): its saved ones, else the copy of the values it used
-- until now. A character of 1.68 to 1.74 has a table of its own and no scope yet: that table was in use, and is read
-- before ScopeOf may drop it. A table read before the key was known and changed in place is part of the copy of the
-- account's values
local function SettleFilters(key)
    local r = FM.R()
    if type(r.charFilters) ~= "table" then r.charFilters = {} end
    local entry = r.charFilters[key]
    if type(entry) == "table" and type(entry.v) == "table" and type(entry.m) == "number" and entry.m >= FILTERS_COPIED then
        NormalizeCharSettings(entry.v)
        return entry.v
    end
    local owns, scopes = OwnTables()
    local own = type(owns[key]) == "table" and owns[key] or nil
    if own and type(scopes[key]) == "table" and scopes[key].s == "all" then own = nil end
    local values = {}
    for name in pairs(FM.CHAR_FILTERS) do
        if own and (own[name] ~= nil or FM.CHAR_NIL[name]) then
            values[name] = CopyValue(own[name])
        elseif FM.db.settings[name] ~= nil then
            values[name] = not own and earlyReads[name] or CopyValue(FM.db.settings[name])
        end
    end
    NormalizeCharSettings(values)
    r.charFilters[key] = { m = FILTERS_COPIED, v = values }
    return values
end

-- The logged-in character's filters, made again from the values in use if they went missing (never in practice)
local function Filters()
    local all = FM.R().charFilters
    local entry = type(all) == "table" and all[charKey]
    return type(entry) == "table" and type(entry.v) == "table" and entry.v or SettleFilters(charKey)
end

-- The character's scope for the session's first look: its saved one, else the rule for a character of before 1.75
-- (its own values differ from the account's: This character, else All characters and its table goes), else All
-- characters. A scope of an older rule (m below SCOPE_RULE) is looked at again
local function ScopeOf(key)
    local owns, scopes = OwnTables()
    local entry = scopes[key]
    local own = type(owns[key]) == "table" and owns[key] or nil
    if own then NormalizeCharSettings(own) end
    local chosen = type(entry) == "table" and FM.SCOPES[entry.s] and (entry.m == nil or entry.m >= SCOPE_RULE)
    if chosen then return entry.s end
    if own and DiffersFromAccount(own) then
        scopes[key] = { s = "char", m = SCOPE_RULE }
        return "char"
    end
    if own then owns[key] = nil end
    scopes[key] = { s = "all", m = own and SCOPE_RULE or nil }
    return "all"
end

-- The logged-in character's key, nil until it is known; at the session's first look its scope is settled and what was
-- set before the key was known goes where the scope says
local function CharKey()
    if charKey then return charKey end
    if not loggedIn then return nil end
    local guid = FM.db and FM.PlayerGUID and FM.PlayerGUID()
    if not guid then return nil end
    local r = FM.InHouse(nil, FM.R) -- (also asked for by code at a neutral house, core/House.lua)
    if not r or FM.realm ~= r then return nil end
    local key = FM.PlayerName()
    if type(key) ~= "string" or key == "" then return nil end
    local filters = SettleFilters(key) -- first: ScopeOf may drop the table they are copied from
    local scope = ScopeOf(key)
    local owns = OwnTables()
    local target
    if scope == "char" then
        if type(owns[key]) ~= "table" then owns[key] = CopyOfAccount() end
        target = owns[key]
    else
        target = FM.db.settings
        -- a table read before the key was known and changed in place is the account's now
        for name, copy in pairs(earlyReads) do
            if not FM.CHAR_FILTERS[name] then target[name] = copy end
        end
    end
    for name, value in pairs(earlyWrites) do
        local into = FM.CHAR_FILTERS[name] and filters or target
        if value == NONE then into[name] = nil else into[name] = value end
    end
    earlyWrites, earlyReads = {}, {}
    charKey, charScope = key, scope
    return key
end

-- The logged-in character's scope: "all" (All characters) or "char" (This character), nil while its key is not known
function FM.SettingsScope()
    if not CharKey() then return nil end
    return charScope
end

-- Whether the logged-in character's own values are in use (This character)
function FM.SettingsPerCharacter()
    return FM.SettingsScope() == "char"
end

-- The logged-in character picks its scope: This character the first time copies the account's values as they are
-- now, later times bring its own values back; All characters keeps them. Returns true when the scope changed
function FM.SetSettingsScope(scope)
    if not FM.SCOPES[scope] then return false end
    local key = CharKey()
    if not key or FM.SettingsScope() == scope then return false end
    local owns, scopes = OwnTables()
    if scope == "char" and type(owns[key]) ~= "table" then owns[key] = CopyOfAccount() end
    scopes[key] = { s = scope }
    charScope = scope
    FM.ViewChanged()
    return true
end

-- A character's own settings table by its key, nil while it has none
function FM.CharSettingsOf(key)
    local r = FM.R()
    local all = r and type(r.settings) == "table" and r.settings or nil
    return all and type(all[key]) == "table" and all[key] or nil
end

-- The logged-in character's own table on This character (made again from the account's values if it went missing),
-- nil on All characters or while its key is not known
local function OwnInUse()
    if charScope ~= "char" then return nil end
    local owns = OwnTables()
    if type(owns[charKey]) ~= "table" then owns[charKey] = CopyOfAccount() end
    return owns[charKey]
end

local settingsView
-- The table a setting is read from and written to now, and whether every character shares it: the settings page's
-- Defaults (ui/SettingsDefaults.lua) puts an old value back where it was, also after a switch of the scope
function FM.SettingHome(key)
    if FM.CHAR_SETTINGS[key] or FM.CHAR_FILTERS[key] then
        if not CharKey() then return settingsView, true end
        local own
        if FM.CHAR_FILTERS[key] then own = Filters() else own = OwnInUse() end
        if own then return own, false end
    end
    return FM.db.settings, true
end
FM.CopySetting = CopyValue

settingsView = setmetatable({}, {
    __index = function(_, key)
        if FM.CHAR_SETTINGS[key] or FM.CHAR_FILTERS[key] then
            if CharKey() then
                local own
                if FM.CHAR_FILTERS[key] then own = Filters() else own = OwnInUse() end
                if not own then return FM.db.settings[key] end -- All characters: the account's value
                local value = own[key]
                if value ~= nil or FM.CHAR_NIL[key] then return value end
                -- none of its own (a key a later version adds, a broken value dropped at load): the account's value as
                -- it is now becomes the character's own, a table as a copy (the callers change such tables in place),
                -- so a later change on All characters does not reach it (review round 4 of PR 108)
                local shared = FM.db.settings[key]
                if shared ~= nil then
                    shared = CopyValue(shared)
                    own[key] = shared
                end
                return shared
            end
            -- the character's key is not found yet: what was set meanwhile, else the account-wide value (a table
            -- as a copy for the session)
            local early = earlyWrites[key]
            if early ~= nil then
                if early == NONE then return nil end
                return early
            end
            local shared = FM.db.settings[key]
            if type(shared) == "table" then
                earlyReads[key] = earlyReads[key] or CopyValue(shared)
                return earlyReads[key]
            end
            return shared
        end
        return FM.db.settings[key]
    end,
    __newindex = function(_, key, value)
        if FM.CHAR_SETTINGS[key] or FM.CHAR_FILTERS[key] then
            if CharKey() then
                local own
                if FM.CHAR_FILTERS[key] then own = Filters() else own = OwnInUse() end
                if own then own[key] = value else FM.db.settings[key] = value end
            elseif value == nil then
                earlyWrites[key] = NONE
            else
                earlyWrites[key] = value
            end
            return
        end
        FM.db.settings[key] = value
    end,
})

local pinnedView -- while FM.WithSettings runs: the settings with some of them as they were

function FM.GetSettings()
    if not FM.db then return FM.DEFAULTS end
    return pinnedView or settingsView
end

-- Calls fn with the settings named in keys (key = true) read as values has them, nil included, the others as they are
-- saved: a pick of the held plan is made again with the settings its plan was made with (FRV-646). Nothing is written to
-- a pinned one. Returns what fn returns; its error goes on after the settings are back
function FM.WithSettings(values, keys, fn, ...)
    local before = pinnedView
    pinnedView = setmetatable({}, {
        __index = function(_, key)
            if keys[key] then return values[key] end
            return settingsView[key]
        end,
        __newindex = function(_, key, value)
            if not keys[key] then settingsView[key] = value end
        end })
    local function Back(ok, ...)
        pinnedView = before
        if not ok then error((...), 0) end
        return ...
    end
    return Back(pcall(fn, ...))
end

-- Where a value of the Settings scope is saved, for a tooltip (the Picks formula): its scope (FRV-254) once it is known
function FM.SavedForText()
    local scope = FM.SettingsScope and FM.SettingsScope()
    if scope == "char" then return "Saved for this character." end
    if scope == "all" then return "Saved for all characters." end
    return "Saved."
end

-- A character's key and settings scope (FRV-228, FRV-254) are found at PLAYER_LOGIN, never earlier (this handler is
-- the first of the AddOn's, so the other files' login handlers read the values of its scope): a character of before
-- 1.75 gets its scope at its first login, whether or not the marketplace is opened. While its GUID cannot be read
-- yet, a later read finds it
FM.On("PLAYER_LOGIN", function()
    loggedIn = true
    FM.SettingsScope()
end)

CP.CopyValue, CP.SameValue = CopyValue, SameValue

-- ForeverMarket core/Core.lua: the marketplace's filters and plan settings and their scope per character (FRV-228,
-- FRV-254).
-- Rules:
--   * the settings that decide what a character's marketplace and plan show (FM.CHAR_SETTINGS: every filter set and
--     the tabs' Rarities, the Picks row, a tab's place and the profession dropdown, the Upgrades tab's filters, the
--     Profit tab's character, and the settings panel's inputs of the plan and the tabs' rows) have a scope each
--     character picks: All characters (the default) reads and writes the account's values, shared by every character
--     on it; This character its own
--   * windows and their places, tooltips, the open tab, sort orders, Favorites, Ignored, the sniper, the scans and
--     Enable marketplace / sniper stay one value for the account
--   * the first switch to This character copies the account's values as they are then; a switch back keeps its own
--     values, so the next switch to This character brings them back unchanged
--   * a character of 1.68 to 1.74 (every character had its own values, FRV-228) starts on This character when its own
--     values differ from the account's, so nothing it shows changes; one whose values equal the account's starts on
--     All characters. A new character starts on All characters with the account's values
--   * FM.GetSettings() is the one way in and out: no file reads ForeverMarketDB.settings itself
--   * /fm forget removes a character's settings and scope; /fm wipe confirm (market data) keeps them
--   * until the character's key is known (PLAYER_LOGIN came and its GUID can be read) the account's values are read;
--     what is set in that time is kept for the session and goes where the character's scope says once the key is known
--   * two characters nobody can tell apart (the same first name without a surname) share one key, one scope and one set
--     of values
local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Characters.lua",
    "trade/Places.lua", "core/SlashCommands.lua" }

-- A session of one character (its first name and GUID; no GUID: its key is never certain) on saved variables
local function Session(saved, first, guid)
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    env.ForeverMarketDB = saved
    env.UnitName = function() return first end
    env.UnitNameUnmodified = function() return first end
    env.UnitGUID = function() return guid end
    FM.InitializeSavedData()
    if guid then H.eq(FM.PlayerName(), first, "the character's key") end
    env.FireEvent("PLAYER_LOGIN")
    H.eq(FM.SettingsScope() ~= nil, guid ~= nil, "its scope is known once its key is certain")
    return FM, env, env.ForeverMarketDB
end

-- The saved variables of a version before 1.68: one set of values for the account, as that version wrote them into
-- ForeverMarketDB.settings
local function Before()
    local _, _, db = Session(nil, "Ada", nil)
    local s = db.settings
    s.tableInvestPicks, s.tableProf, s.tableCircPct = 4, "LW", 30
    s.tableFilters.flips.noVendor = true
    s.tableFilters.picks.listedCount = 7
    s.upgradeRarities[2] = false
    s.tablePos = { "TOPRIGHT", "TOPRIGHT", -100, -100 }
    s.windowMarket = "vanilla"
    H.eq(db.realms["TestRealm-Alliance"] == nil or db.realms["TestRealm-Alliance"].settings == nil, true,
        "no character's key is known: nothing per character is saved")
    return db
end

-- The saved variables of 1.68 to 1.74 (FRV-228): Ada and Bee with tables of their own, made from the account's values
-- at their first login, no scope. Ada changed hers since, Bee did not
local function Since228()
    local db = Before()
    local r = db.realms["TestRealm-Alliance"] or {}
    db.realms["TestRealm-Alliance"] = r
    local function Copy(value)
        if type(value) ~= "table" then return value end
        local out = {}
        for k, v in pairs(value) do out[k] = Copy(v) end
        return out
    end
    local keys = H.LoadAddon("addons/ForeverMarket", { "core/Core.lua" }).CHAR_SETTINGS
    local function Own()
        local own = {}
        for key in pairs(keys) do
            if db.settings[key] ~= nil then own[key] = Copy(db.settings[key]) end
        end
        return own
    end
    r.charInfo = { Ada = { guid = "G-A" }, Bee = { guid = "G-B" } }
    r.settings = { Ada = Own(), Bee = Own() }
    r.settings.Ada.tableInvestPicks, r.settings.Ada.tableFilters.flips.noCraft = 5, true
    return db
end

H.test("scope: a new character is on All characters and shows the account's values", function()
    local FM, _, db = Session(Before(), "Ada", "G-A")
    local s = FM.GetSettings()
    H.eq(FM.SettingsScope(), "all", "All characters")
    H.eq(FM.SettingsPerCharacter(), false, "not its own values")
    H.same({ s.tableInvestPicks, s.tableProf, s.tableCircPct, s.windowMarket }, { 4, "LW", 30, "vanilla" }, "the account's values")
    H.eq(FM.FilterSet("flips").noVendor, true, "a filter set")
    H.eq(FM.FilterSet("picks").listedCount, 7, "another filter set")
    H.eq(FM.CharSettingsOf("Ada"), nil, "no table of its own")
    -- a change goes into the account's values
    s.tableInvestPicks = 6
    FM.FilterSet("flips").noFlip = true
    H.same({ db.settings.tableInvestPicks, db.settings.tableFilters.flips.noFlip }, { 6, true }, "written for every character")
    H.same(db.realms["TestRealm-Alliance"].settingsScope.Ada, { s = "all" }, "its scope saved, chosen by no rule")
end)

H.test("scope: This character and All characters keep apart; a change on All reaches every character on it", function()
    local db = Before()
    -- the hunter on This character, the AH character and a crafter on All characters
    do
        local FM = Session(db, "Hunter", "G-H")
        H.eq(FM.SetSettingsScope("char"), true, "the hunter switches to This character")
        H.eq(FM.SettingsScope(), "char", "This character")
        local s = FM.GetSettings()
        H.eq(s.tableInvestPicks, 4, "its own values start as the account's")
        s.tableInvestPicks, s.tableProf = 9, "AL"
        FM.FilterSet("flips").noCraft = true
    end
    do
        local FM = Session(db, "Auctioner", "G-X")
        local s = FM.GetSettings()
        H.same({ s.tableInvestPicks, s.tableProf, FM.FilterSet("flips").noCraft }, { 4, "LW", false }, "the hunter's change does not reach the AH character")
        s.tableInvestPicks = 2
    end
    do
        local FM = Session(db, "Hunter", "G-H")
        H.eq(FM.GetSettings().tableInvestPicks, 9, "nor the AH character's change the hunter")
        H.eq(FM.GetSettings().tableProf, "AL", "its profession")
    end
    do
        local FM = Session(db, "Crafter", "G-C")
        H.eq(FM.GetSettings().tableInvestPicks, 2, "a second character on All characters sees the AH character's change")
        FM.GetSettings().tableCircPct = 40
    end
    do
        local FM = Session(db, "Auctioner", "G-X")
        H.eq(FM.GetSettings().tableCircPct, 40, "and its own change reaches the AH character")
    end
end)

H.test("scope: This character, All characters, This character: the own values come back unchanged", function()
    local db = Before()
    local FM = Session(db, "Ada", "G-A")
    local s = FM.GetSettings()
    FM.SetSettingsScope("char")
    s.tableInvestPicks, s.tableProf = 7, nil
    FM.FilterSet("picks").listedCount = 3
    H.eq(FM.SetSettingsScope("all"), true, "back to All characters")
    H.same({ s.tableInvestPicks, s.tableProf, FM.FilterSet("picks").listedCount }, { 4, "LW", 7 }, "the account's values at once")
    H.eq(FM.CharSettingsOf("Ada").tableInvestPicks, 7, "its own values are kept")
    s.tableInvestPicks = 8 -- written for all characters
    H.eq(FM.SetSettingsScope("all"), false, "the same scope again changes nothing")
    FM.SetSettingsScope("char")
    H.same({ s.tableInvestPicks, s.tableProf, FM.FilterSet("picks").listedCount }, { 7, nil, 3 }, "its own values back, unchanged")
    H.eq(db.settings.tableInvestPicks, 8, "the account's value stays as All characters left it")
    -- and across a /reload
    local again = Session(db, "Ada", "G-A")
    H.same({ again.SettingsScope(), again.GetSettings().tableInvestPicks }, { "char", 7 }, "after a reload too")
end)

H.test("scope: the first switch to This character copies the account's values as they are then", function()
    local db = Before()
    Session(db, "Bee", "G-B").GetSettings().tableInvestPicks = 11 -- Bee on All characters changes the account's value
    local FM = Session(db, "Ada", "G-A")
    FM.SetSettingsScope("char")
    local own = FM.CharSettingsOf("Ada")
    H.eq(own.tableInvestPicks, 11, "the account's value now")
    H.eq(own.tableFilters ~= db.settings.tableFilters, true, "its filter sets are a copy, not the account's tables")
    H.eq(own.tableFilters.flips ~= db.settings.tableFilters.flips, true, "down to each set")
    H.eq(own.tablePos, nil, "a window's place is no character's")
end)

H.test("scope: a character of 1.68 to 1.74 keeps what it showed: its own values where they differ, else All characters", function()
    local db = Since228()
    -- Ada changed hers: This character, nothing she shows changes
    do
        local FM = Session(db, "Ada", "G-A")
        H.eq(FM.SettingsScope(), "char", "Ada: This character")
        H.same({ FM.GetSettings().tableInvestPicks, FM.FilterSet("flips").noCraft }, { 5, true }, "her values of before")
        H.same(db.realms["TestRealm-Alliance"].settingsScope.Ada, { s = "char", m = 1 }, "chosen by the rule")
    end
    -- Bee's equal the account's: All characters, her table goes (the account's values are the same)
    do
        local FM = Session(db, "Bee", "G-B")
        H.eq(FM.SettingsScope(), "all", "Bee: All characters")
        H.same({ FM.GetSettings().tableInvestPicks, FM.FilterSet("flips").noCraft }, { 4, false }, "the values she showed")
        H.eq(FM.CharSettingsOf("Bee"), nil, "her copy of the account's values went")
        H.same(db.realms["TestRealm-Alliance"].settingsScope.Bee, { s = "all", m = 1 }, "chosen by the rule")
    end
    -- the rule runs once: a choice made later stands
    do
        local FM = Session(db, "Ada", "G-A")
        FM.SetSettingsScope("all")
        H.eq(Session(db, "Ada", "G-A").SettingsScope(), "all", "a scope you chose is kept")
    end
    H.same({ db.settings.tableInvestPicks, db.settings.tableFilters.flips.noCraft }, { 4, false }, "the account's values untouched")
end)

H.test("scope: nothing chosen and an empty choice are the same, a profession set to all is a difference", function()
    local db = Since228()
    local r = db.realms["TestRealm-Alliance"]
    r.settings.Bee.tablePlace = {} -- read once and copied empty: no place chosen, like the account's nil
    r.settings.Bee.tableProf = nil -- "all professions" chosen against the account's "LW"
    H.eq(Session(db, "Bee", "G-B").SettingsScope(), "char", "Bee chose all professions: This character")
    local db2 = Since228()
    db2.realms["TestRealm-Alliance"].settings.Bee.tablePlace = {}
    H.eq(Session(db2, "Bee", "G-B").SettingsScope(), "all", "an empty place is no difference: All characters")
end)

H.test("scope: windows, tooltips, Favorites, Ignored, the sniper and the two switches are the same on every character", function()
    local db = Before()
    do
        local FM = Session(db, "Ada", "G-A")
        FM.SetSettingsScope("char")
        local s = FM.GetSettings()
        s.tablePos = { "TOPLEFT", "TOPLEFT", 5, -5 }
        s.windowSniper, s.tooltip, s.tableShiftTips, s.tableTab = "anything", false, false, "flips"
        s.favorites = { ["4252"] = true }
        s.excluded = { ["5474"] = true }
        s.snipeUniversalPct, s.autoDeepScan, s.perfMode = 70, false, "week"
        s.marketEnabled, s.sniperEnabled = false, false
    end
    local FM = Session(db, "Bee", "G-B")
    FM.SetSettingsScope("char")
    local s = FM.GetSettings()
    H.same(s.tablePos, { "TOPLEFT", "TOPLEFT", 5, -5 }, "the window's place")
    H.same({ s.windowSniper, s.tooltip, s.tableShiftTips, s.tableTab }, { "anything", false, false, "flips" },
        "window priority, tooltip settings, the open tab")
    H.same({ s.favorites["4252"], s.excluded["5474"] }, { true, true }, "Favorites and Ignored")
    H.same({ s.snipeUniversalPct, s.autoDeepScan, s.perfMode }, { 70, false, "week" }, "the sniper, the scans, the graph's mode")
    H.same({ FM.MarketEnabled(), FM.SniperEnabled() }, { false, false }, "Enable marketplace and Enable sniper (FRV-253)")
end)

H.test("scope: on This character its own value, else the account's value, else the default", function()
    local db = Before()
    local FM = Session(db, "Ada", "G-A")
    FM.SetSettingsScope("char")
    local s = FM.GetSettings()
    local own = FM.CharSettingsOf("Ada")
    s.tableCircPct = 40
    H.eq(s.tableCircPct, 40, "its own value")
    -- a key its table does not hold (one a later version adds): the account-wide value of that moment, kept as its own
    -- (review round 4 of PR 108: All characters writes the account's values since 1.75)
    own.tableCircPct = nil
    H.eq(s.tableCircPct, 30, "none of its own: the account-wide value")
    H.eq(own.tableCircPct, 30, "now its own")
    db.settings.tableCircPct = 55
    H.eq(s.tableCircPct, 30, "a later change of the account's value does not reach it")
    own.tableCircPct, db.settings.tableCircPct = nil, nil
    H.eq(s.tableCircPct, nil, "nothing saved at all (the load fills in the default)")
    local fresh = Session(nil, "Cyd", "G-C")
    H.same({ fresh.GetSettings().tableCircPct, fresh.GetSettings().tableInvestPicks, fresh.FilterSet("flips").noCraft },
        { 25, 3, false }, "a fresh ForeverMarketDB: the defaults")
    H.eq(fresh.GetSettings().tableProf, nil, "and no profession chosen")
end)

-- Review round 4 of PR 108: the keys a character's table can lack in practice (the Profit tab's character before any
-- choice, no character chosen in the dropdown of Picks, Craft and Learn (FRV-622): nil is the character's own state,
-- FM.CHAR_NIL) never read the account's value on This character, which All characters writes since 1.75
H.test("scope: on This character the characters chosen on All characters do not reach it; the old places go", function()
    local db = Before()
    local hunter = Session(db, "Hunter", "G-H")
    hunter.SetSettingsScope("char")
    local own = hunter.CharSettingsOf("Hunter")
    H.same({ own.perfChar, own.tableChar }, { nil, nil }, "the hunter has neither of its own")
    -- saved by a version before 1.164, whose Picks and Flip had a Continent and a Zone dropdown
    own.tablePlace, db.settings.tablePlace = { picks = { c = 1415 } }, { vendor = { c = 1414, z = 1457 } }
    do
        local FM = Session(db, "Auctioner", "G-X")
        H.eq(FM.SettingsScope(), "all", "the AH character on All characters")
        FM.GetSettings().perfChar = "Auctioner"
        FM.GetSettings().tableChar = "all"
        H.same({ db.settings.perfChar, db.settings.tableChar }, { "Auctioner", "all" }, "written for every character on All")
    end
    local FM = Session(db, "Hunter", "G-H")
    H.eq(FM.GetSettings().perfChar, nil, "the hunter's Profit tab: no choice of its own, not the AH character's")
    H.eq(FM.GetSettings().tableChar, nil, "the hunter's dropdown: itself, not the AH character's All characters")
    H.eq(FM.CharSettingsOf("Hunter").tableChar, nil, "and nothing was copied into its table")
    H.same({ FM.CharSettingsOf("Hunter").tablePlace, db.settings.tablePlace }, { nil, nil }, "the places of both are gone")
end)

H.test("scope: a broken value of a character's own goes, its filter sets are filled in", function()
    local db = Before()
    Session(db, "Ada", "G-A").SetSettingsScope("char")
    local own = db.realms["TestRealm-Alliance"].settings.Ada
    own.tableInvestPct, own.tableInvestAmount, own.tableInvestLogic, own.tableRarities = "x", -5, "maybe", "yes"
    own.tableInvestPctOn, own.tableInvestManual, own.tableNoOutliers = false, false, "no"
    own.tableFilters.flips.noCraft, own.tableFilters.flips.listedCount, own.tableFilters.learn = nil, 5000, nil
    local FM = Session(db, "Ada", "G-A")
    local s = FM.GetSettings()
    H.eq(s.tableInvestPct, 90, "no number: the account-wide value")
    H.eq(s.tableInvestAmount, 0, "a negative amount: clamped")
    H.eq(s.tableInvestLogic, "both", "an unknown logic: the account-wide one")
    H.same({ s.tableInvestPctOn, s.tableInvestManual }, { true, false }, "neither box checked: the %")
    H.eq(s.tableNoOutliers, true, "a checkbox saved as text: the account-wide value")
    H.eq(type(s.tableRarities), "table", "the Rarities are a table again")
    H.same({ FM.FilterSet("flips").noCraft, FM.FilterSet("flips").listedCount }, { false, 999 }, "a filter set is filled in and in range")
    H.eq(FM.FilterSet("learn").overSkillCap, 10, "a missing set gets its defaults")
end)

-- Review round 1 of PR 94: before the character's key is known (its GUID cannot be read yet) a key that is set is kept
-- for the session; once the key is known it goes where the character's scope says (FRV-254)
H.test("scope: what is set before the character's key is known goes where its scope says once it is", function()
    local function Early(db)
        local guid = nil
        local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
        env.ForeverMarketDB = db
        env.UnitName = function() return "Ada" end
        env.UnitNameUnmodified = function() return "Ada" end
        env.UnitGUID = function() return guid end
        FM.InitializeSavedData()
        local s = FM.GetSettings()
        H.eq(FM.SettingsScope(), nil, "the key is not known yet")
        H.same({ s.tableInvestPicks, s.tableProf }, { 4, "LW" }, "the account-wide values are read")
        s.tableInvestPicks, s.tableProf = 9, nil
        FM.FilterSet("flips").noCraft = true
        s.windowMarket = "anything"
        H.same({ s.tableInvestPicks, s.tableProf, FM.FilterSet("flips").noCraft }, { 9, nil, true }, "what was set holds for the session")
        H.same({ db.settings.tableInvestPicks, db.settings.tableProf, db.settings.tableFilters.flips.noCraft }, { 4, "LW", false },
            "the account-wide values are untouched while the scope is not known")
        H.eq(db.settings.windowMarket, "anything", "an account-wide key is written as ever")
        -- the GUID can be read, but PLAYER_LOGIN has not come: the realm's bucket is not asked for before it
        guid = "G-A"
        H.eq(FM.SettingsScope(), nil, "before PLAYER_LOGIN nothing is looked up")
        env.FireEvent("PLAYER_LOGIN")
        return FM, s
    end
    -- a new character, on All characters: what was set is the account's
    local db = Before()
    local FM, s = Early(db)
    H.eq(FM.SettingsScope(), "all", "the key is known: All characters")
    H.same({ s.tableInvestPicks, s.tableProf, FM.FilterSet("flips").noCraft }, { 9, nil, true }, "the values stay")
    H.same({ db.settings.tableInvestPicks, db.settings.tableProf, db.settings.tableFilters.flips.noCraft }, { 9, nil, true },
        "saved as the account's")
    -- a character on This character: what was set is its own, the account's stays
    local db2 = Before()
    Session(db2, "Ada", "G-A").SetSettingsScope("char")
    local FM2, s2 = Early(db2)
    H.eq(FM2.SettingsScope(), "char", "This character")
    H.same({ s2.tableInvestPicks, s2.tableProf }, { 9, nil }, "the values set stay")
    local own = FM2.CharSettingsOf("Ada")
    H.same({ own.tableInvestPicks, own.tableProf }, { 9, nil }, "saved in its table")
    -- a filter set changed in place then was a copy of the account's: the character's own set stays (as since FRV-228)
    H.eq(FM2.FilterSet("flips").noCraft, false, "its own filter set")
    H.same({ db2.settings.tableInvestPicks, db2.settings.tableProf, db2.settings.tableFilters.flips.noCraft }, { 4, "LW", false },
        "the account's values untouched")
end)

H.test("scope: two characters nobody can tell apart share one scope and one set of values", function()
    local db = Before()
    local first = Session(db, "Ada", "G-A")
    first.SetSettingsScope("char")
    first.GetSettings().tableInvestPicks = 5
    local FM = Session(db, "Ada", "G-A2")
    H.eq(FM.PlayerName(), "Ada", "the same key")
    H.eq(FM.SettingsScope(), "char", "the same scope")
    H.eq(FM.GetSettings().tableInvestPicks, 5, "the values of that key")
    FM.GetSettings().tableInvestPicks = 8
    H.eq(db.settings.tableInvestPicks, 4, "the account-wide value stays")
    H.eq(Session(db, "Ada", "G-A").GetSettings().tableInvestPicks, 8, "shared between the two, like their other records")
end)

H.test("scope: /fm forget removes a character's settings and scope, the logged-in one is refused", function()
    local db = Before()
    Session(db, "Bee", "G-B").SetSettingsScope("char")
    local FM = Session(db, "Ada", "G-A")
    FM.SetSettingsScope("char")
    local r = db.realms["TestRealm-Alliance"]
    H.eq(FM.CharSettingsOf("Bee") ~= nil and r.settingsScope.Bee ~= nil, true, "Bee has settings and a scope of her own")
    H.eq(FM.ForgetCharacter("Bee"), true, "forgotten")
    H.same({ FM.CharSettingsOf("Bee"), r.settingsScope.Bee }, { nil, nil }, "her settings and scope are gone")
    H.eq((FM.ForgetCharacter("Ada")), false, "the logged-in character is refused")
    H.eq(FM.CharSettingsOf("Ada") ~= nil, true, "and keeps its settings")
end)

H.test("scope: /fm wipe confirm deletes the market data and keeps the characters' settings and scopes", function()
    local db = Before()
    local FM, env = Session(db, "Ada", "G-A")
    FM.RegisterSlashCommands()
    FM.SetSettingsScope("char")
    FM.GetSettings().tableInvestPicks = 6
    FM.Item("2589").d = "r1,64"
    env.SlashCmdList.FOREVERMARKET("wipe confirm")
    H.eq(FM.R().items["2589"], nil, "the market data is gone")
    H.same({ FM.SettingsScope(), FM.GetSettings().tableInvestPicks }, { "char", 6 }, "the character's scope and settings stay")
    H.eq(FM.CharSettingsOf("Ada").tableInvestPicks, 6, "in the new bucket too")
    FM.GetSettings().tableInvestPicks = 7
    local again = Session(db, "Ada", "G-A")
    H.same({ again.SettingsScope(), again.GetSettings().tableInvestPicks }, { "char", 7 }, "and what is set after the wipe is saved")
end)

H.test("scope: no file reads the account-wide settings table itself", function()
    local handle = io.popen("find addons/ForeverMarket -name '*.lua' | sort")
    local files = {}
    for path in handle:lines() do files[#files + 1] = path end
    handle:close()
    H.eq(#files > 30, true, "the AddOn's files are found")
    local found = {}
    for _, path in ipairs(files) do
        if not path:find("core/Core.lua", 1, true) then
            local file = assert(io.open(path, "r"))
            local text = file:read("*a")
            file:close()
            if text:find("db%.settings") or text:find("ForeverMarketDB%.settings") then found[#found + 1] = path end
        end
    end
    H.same(found, {}, "only core/Core.lua knows where the settings are saved: every other file asks FM.GetSettings()")
end)

H.test("scope: every key of FM.CHAR_SETTINGS and of FM.DEFAULTS is one or the other, by its name", function()
    local FM = Session(nil, "Ada", "G-A")
    -- the account-wide ones by name: a new setting must be put on one side on purpose
    local ACCOUNT = { autoDeepScan = true, rescanWhileOpen = true, feedAuctionator = true, tooltip = true, chatSummary = true,
        tableShiftTips = true, favoritesView = true, ignoredView = true, snipeUniversalPct = true, snipeConfirmClick = true,
        snipeAutoRefresh = true, snipeManual = true, snipeManualAmount = true, windowMarket = true,
        windowSniper = true, perfMode = true, perfScope = true, priceMode = true, marketEnabled = true, sniperEnabled = true,
        -- the price watch (FRV-145) and how a met one says so (FRV-147)
        watchChat = true, watchMinUnits = true, watchChangePct = true, watchQuietMin = true, watchText = true,
        watchSound = true, watchSoundKit = true, watchFlash = true,
        databaseClick = true, -- Ctrl+Alt+click: the Items tab (FRV-77)
        -- watched items in the sniper's search round (FRV-151)
        watchLiveCheck = true,
        -- the sniper's max units (FRV-506): its list is the realm's, as its other settings are the account's
        snipeRequireUnits = true, snipeNoPlan = true,
        tableItemsList = true, -- the list Items shows (FRV-328), like the tab shown (tableTab): the window's state
        tableLearnList = true, -- the list Learn shows (FRV-539), the same
        -- the Buy tab's list, its "Only what is left to buy" and its Recent searches (FRV-97): the window's state too
        buyList = true, buyLeftOnly = true, buyHistory = true,
        -- Settings > Tooltips (FRV-546): the row tooltips, account-wide like tooltip and tableShiftTips
        rowTips = true, rowTipSections = true, rowTipMaterialNotes = true, rowTipResultMore = true, rowTipHints = true,
        rowTipShiftFull = true, -- FRV-553
        timingChat = true, -- /fm perf on (FRV-564)
        chatLogin = true, snipeChat = true, -- the login line, the sniper's chat lines (FRV-595), like chatSummary
        -- what happens by itself at the Auction House (FRV-596), like autoDeepScan
        undercutOnOpen = true, ahButtons = true, openWithAH = true, closeWithAH = true, snipeReopen = true }
    local unsorted = {}
    for key in pairs(FM.DEFAULTS) do
        if not FM.CHAR_SETTINGS[key] and not ACCOUNT[key] then unsorted[#unsorted + 1] = key end
        if FM.CHAR_SETTINGS[key] and ACCOUNT[key] then unsorted[#unsorted + 1] = key .. " (both)" end
    end
    table.sort(unsorted)
    H.same(unsorted, {}, "a setting with a default is the character's or the account's")
end)

-- FRV-558 to FRV-560: Min. Craft profit and Min. Flip profit, the sniper's sounds and its price thresholds are the
-- character's settings (the Settings scope covers them), each with its default
H.test("scope: Min. Craft and Flip profit, the sniper's sounds and price thresholds follow the Settings scope", function()
    local FM = Session(nil, "Ada", "G-A")
    local count, missing = 0, {}
    for _, prefix in ipairs({ "tableMinCraft", "tableMinFlip", "snipeOffer", "snipePurchase", "snipeThr" }) do
        for key in pairs(FM.DEFAULTS) do
            if key:sub(1, #prefix) == prefix then
                count = count + 1
                if not FM.CHAR_SETTINGS[key] then missing[#missing + 1] = key end
            end
        end
    end
    table.sort(missing)
    H.same(missing, {}, "each in FM.CHAR_SETTINGS")
    -- 5 + 5 of the minimums, 4 + 4 of the sounds, 5 + 5 x 6 + 1 (Picks' Dynamic) of the thresholds
    H.eq(count, 54, "every one of them")
end)

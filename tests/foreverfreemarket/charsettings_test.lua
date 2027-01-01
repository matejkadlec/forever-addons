-- ForeverFreeMarket core/CharSettings.lua: the marketplace's plan settings and their scope per character (FRV-228, FRV-254), and
-- its filters, always the character's own (FRV-674).
-- Rules:
--   * the settings that decide what a character's plan and rows show (FM.CHAR_SETTINGS: the Picks row, the tabs shown and
--     the settings panel's inputs of the plan and the tabs' rows) have a scope each character picks: All characters (the
--     default) reads and writes the account's values, shared by every character on it; This character its own
--   * the tabs' filters (FM.CHAR_FILTERS: every filter set with the thresholds' boxes, the Rarities, the profession and
--     character dropdowns, Level up's, the Upgrades tab's, the Profit tab's character and its Ignore checkbox) are the
--     character's own under either scope: copied once, at its first login with this version, from the values it used until
--     then, and after that reached by no other character and no switch of the scope
--   * windows and their places, tooltips, the open tab, sort orders, Favorites, Ignored, the sniper, the scans and
--     Enable marketplace / sniper stay one value for the account
--   * the first switch to This character copies the account's values as they are then; a switch back keeps its own
--     values, so the next switch to This character brings them back unchanged
--   * a character of 1.68 to 1.74 (every character had its own values, FRV-228) starts on This character when its own
--     values differ from the account's, so nothing it shows changes; one whose values equal the account's starts on
--     All characters. A new character starts on All characters with the account's values
--   * FM.GetSettings() is the one way in and out: no file reads ForeverMarketDB.settings itself
--   * /ffm forget removes a character's settings, scope and filters; /ffm wipe confirm (market data) keeps them
--   * until the character's key is known (PLAYER_LOGIN came and its GUID can be read) the account's values are read;
--     what is set in that time is kept for the session and goes where the character's scope says once the key is known
--   * two characters nobody can tell apart (the same first name without a surname) share one key, one scope and one set
--     of values
local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Characters.lua",
    "trade/Places.lua", "core/SlashCommands.lua" }

-- A session of one character (its first name and GUID; no GUID: its key is never certain) on saved variables
local function Session(saved, first, guid)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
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
    local core = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua" })
    local function Own() -- settings and filters in one table, as until FRV-674
        local own = {}
        for _, keys in ipairs({ core.CHAR_SETTINGS, core.CHAR_FILTERS }) do
            for key in pairs(keys) do
                if db.settings[key] ~= nil then own[key] = Copy(db.settings[key]) end
            end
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
    -- a change goes into the account's values, one of a filter into the character's
    s.tableInvestPicks = 6
    FM.FilterSet("flips").noFlip = true
    H.same({ db.settings.tableInvestPicks, db.settings.tableFilters.flips.noFlip }, { 6, false },
        "the setting written for every character, the filter not")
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
        s.tableInvestPicks, s.tableFirstPct = 9, 5
    end
    do
        local FM = Session(db, "Auctioner", "G-X")
        local s = FM.GetSettings()
        H.same({ s.tableInvestPicks, s.tableFirstPct }, { 4, 2 }, "the hunter's change does not reach the AH character")
        s.tableInvestPicks = 2
    end
    do
        local FM = Session(db, "Hunter", "G-H")
        H.eq(FM.GetSettings().tableInvestPicks, 9, "nor the AH character's change the hunter")
        H.eq(FM.GetSettings().tableFirstPct, 5, "its first batch")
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
    s.tableInvestPicks, s.tableCircPct = 7, 45
    s.tableTabs.flips = false
    H.eq(FM.SetSettingsScope("all"), true, "back to All characters")
    H.same({ s.tableInvestPicks, s.tableCircPct, s.tableTabs.flips }, { 4, 30, nil }, "the account's values at once")
    H.eq(FM.CharSettingsOf("Ada").tableInvestPicks, 7, "its own values are kept")
    s.tableInvestPicks = 8 -- written for all characters
    H.eq(FM.SetSettingsScope("all"), false, "the same scope again changes nothing")
    FM.SetSettingsScope("char")
    H.same({ s.tableInvestPicks, s.tableCircPct, s.tableTabs.flips }, { 7, 45, false }, "its own values back, unchanged")
    H.eq(db.settings.tableInvestPicks, 8, "the account's value stays as All characters left it")
    -- and across a /reload
    local again = Session(db, "Ada", "G-A")
    H.same({ again.SettingsScope(), again.GetSettings().tableInvestPicks }, { "char", 7 }, "after a reload too")
end)

H.test("scope: all thresholds or at least one is kept per character or for all (FRV-1087)", function()
    local db = Before()
    local FM = Session(db, "Ada", "G-A")
    local s = FM.GetSettings()
    FM.SetSettingsScope("char")
    s.tableListedLogic = "any"
    FM.SetSettingsScope("all")
    H.eq(s.tableListedLogic, "all", "All characters: the account's")
    H.eq(Session(db, "Bee", "G-B").GetSettings().tableListedLogic, "all", "another character")
    FM = Session(db, "Ada", "G-A")
    FM.SetSettingsScope("char")
    H.eq(FM.GetSettings().tableListedLogic, "any", "This character: its own, after a /reload too")
end)

H.test("scope: the first switch to This character copies the account's values as they are then", function()
    local db = Before()
    Session(db, "Bee", "G-B").GetSettings().tableInvestPicks = 11 -- Bee on All characters changes the account's value
    local FM = Session(db, "Ada", "G-A")
    FM.SetSettingsScope("char")
    local own = FM.CharSettingsOf("Ada")
    H.eq(own.tableInvestPicks, 11, "the account's value now")
    H.eq(own.tableTabs ~= nil and own.tableTabs ~= db.settings.tableTabs, true, "a table is a copy, not the account's")
    H.eq(own.tableFilters, nil, "its filters are not among them")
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
        H.same({ FM.GetSettings().tableInvestPicks, FM.FilterSet("flips").noCraft, FM.FilterSet("flips").noVendor },
            { 4, false, true }, "the values she showed")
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

-- The filters are the character's own anyway (FRV-674): they are taken over before the scope is chosen, also when the
-- table they stood in goes with it
H.test("scope: of a character of 1.68 to 1.74 only its filters differ: All characters, and its filters stay", function()
    local db = Since228()
    local r = db.realms["TestRealm-Alliance"]
    r.settings.Bee.tableTabs = {} -- read once and copied empty: like the account's
    r.settings.Bee.tableProf = nil -- "all professions" chosen against the account's "LW"
    r.settings.Bee.tableFilters.picks.skillUp = 3
    local FM = Session(db, "Bee", "G-B")
    H.eq(FM.SettingsScope(), "all", "All characters")
    H.eq(FM.CharSettingsOf("Bee"), nil, "her table went")
    H.same({ FM.GetSettings().tableProf, FM.FilterSet("picks").skillUp }, { nil, 3 }, "her filters are the ones she had")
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

-- Review round 4 of PR 108: the filters a character's table can lack in practice (the Profit tab's character before any
-- choice, no character chosen in the dropdown of Picks, Craft and Learn (FRV-622): nil is the character's own state,
-- FM.CHAR_NIL) never read the account's value, which a build before FRV-674 wrote on All characters
H.test("filters: a character without a choice keeps none, whatever the account's values say; the old places go", function()
    local db = Before()
    local hunter = Session(db, "Hunter", "G-H")
    hunter.SetSettingsScope("char")
    local own = hunter.CharSettingsOf("Hunter")
    local s = hunter.GetSettings()
    H.same({ s.perfChar, s.tableChar }, { nil, nil }, "the hunter has neither of its own")
    -- saved by a version before 1.164, whose Picks and Flip had a Continent and a Zone dropdown
    own.tablePlace, db.settings.tablePlace = { picks = { c = 1415 } }, { vendor = { c = 1414, z = 1457 } }
    do
        local FM = Session(db, "Auctioner", "G-X")
        H.eq(FM.SettingsScope(), "all", "the AH character on All characters")
        FM.GetSettings().perfChar = "Auctioner"
        FM.GetSettings().tableChar = "all"
        H.same({ db.settings.perfChar, db.settings.tableChar }, { nil, nil }, "its own, not the account's")
        db.settings.perfChar, db.settings.tableChar = "Auctioner", "all" -- as a build before FRV-674 wrote them
    end
    local FM = Session(db, "Hunter", "G-H")
    H.eq(FM.GetSettings().perfChar, nil, "the hunter's Profit tab: no choice of its own, not the AH character's")
    H.eq(FM.GetSettings().tableChar, nil, "the hunter's dropdown: itself, not the AH character's All characters")
    H.same({ FM.CharSettingsOf("Hunter").tablePlace, db.settings.tablePlace }, { nil, nil }, "the places of both are gone")
end)

H.test("scope: a broken value of a character's own goes, its filter sets are filled in", function()
    local db = Before()
    Session(db, "Ada", "G-A").SetSettingsScope("char")
    local r = db.realms["TestRealm-Alliance"]
    local own, filters = r.settings.Ada, r.charFilters.Ada.v
    own.tableInvestPct, own.tableInvestAmount, own.tableInvestLogic = "x", -5, "maybe"
    own.tableListedLogic = "one"
    own.tableInvestPctOn, own.tableInvestManual, own.tableNoOutliers = false, false, "no"
    filters.tableRarities, filters.upgradeOnly = "yes", "no"
    filters.tableFilters.flips.noCraft, filters.tableFilters.flips.listedCount, filters.tableFilters.learn = nil, 5000, nil
    local FM = Session(db, "Ada", "G-A")
    local s = FM.GetSettings()
    H.eq(s.tableInvestPct, 90, "no number: the account-wide value")
    H.eq(s.tableInvestAmount, 0, "a negative amount: clamped")
    H.eq(s.tableInvestLogic, "both", "an unknown logic: the account-wide one")
    H.eq(s.tableListedLogic, "all", "of the thresholds too (FRV-1087)")
    H.same({ s.tableInvestPctOn, s.tableInvestManual }, { true, false }, "neither box checked: the %")
    H.eq(s.tableNoOutliers, true, "a checkbox saved as text: the account-wide value")
    H.same({ type(s.tableRarities), s.upgradeOnly }, { "table", true }, "the Rarities are a table again, Upgrade a checkbox")
    H.same({ FM.FilterSet("flips").noCraft, FM.FilterSet("flips").listedCount }, { false, 999 }, "a filter set is filled in and in range")
    H.eq(FM.FilterSet("learn").overSkillCap, 10, "a missing set gets its defaults")
end)

-- Review round 1 of PR 94: before the character's key is known (its GUID cannot be read yet) a key that is set is kept
-- for the session; once the key is known it goes where the character's scope says (FRV-254)
H.test("scope: what is set before the character's key is known goes where its scope says once it is", function()
    local function Early(db)
        local guid = nil
        local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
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
    -- a new character, on All characters: a setting that was set is the account's, a filter the character's
    local db = Before()
    local FM, s = Early(db)
    H.eq(FM.SettingsScope(), "all", "the key is known: All characters")
    H.same({ s.tableInvestPicks, s.tableProf, FM.FilterSet("flips").noCraft }, { 9, nil, true }, "the values stay")
    H.same({ db.settings.tableInvestPicks, db.settings.tableProf, db.settings.tableFilters.flips.noCraft }, { 9, "LW", false },
        "the setting saved as the account's, the filters not")
    local own1 = db.realms["TestRealm-Alliance"].charFilters.Ada.v
    H.same({ own1.tableProf, own1.tableFilters.flips.noCraft, own1.tableFilters.flips.noVendor }, { nil, true, true },
        "but as the character's own, with what the account's copy held")
    -- a character on This character: what was set is its own, the account's stays
    local db2 = Before()
    Session(db2, "Ada", "G-A").SetSettingsScope("char")
    local FM2, s2 = Early(db2)
    H.eq(FM2.SettingsScope(), "char", "This character")
    H.same({ s2.tableInvestPicks, s2.tableProf }, { 9, nil }, "the values set stay")
    local own, filters = FM2.CharSettingsOf("Ada"), db2.realms["TestRealm-Alliance"].charFilters.Ada.v
    H.same({ own.tableInvestPicks, filters.tableProf }, { 9, nil }, "saved in its tables")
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

H.test("scope: /ffm forget removes a character's settings, scope and filters, the logged-in one is refused", function()
    local db = Before()
    Session(db, "Bee", "G-B").SetSettingsScope("char")
    local FM = Session(db, "Ada", "G-A")
    FM.SetSettingsScope("char")
    local r = db.realms["TestRealm-Alliance"]
    H.eq(FM.CharSettingsOf("Bee") ~= nil and r.settingsScope.Bee ~= nil and r.charFilters.Bee ~= nil, true,
        "Bee has settings, a scope and filters of her own")
    H.eq(FM.ForgetCharacter("Bee"), true, "forgotten")
    H.same({ FM.CharSettingsOf("Bee"), r.settingsScope.Bee, r.charFilters.Bee }, { nil, nil, nil }, "all of them are gone")
    H.eq((FM.ForgetCharacter("Ada")), false, "the logged-in character is refused")
    H.eq(FM.CharSettingsOf("Ada") ~= nil and r.charFilters.Ada ~= nil, true, "and keeps its settings and filters")
end)

H.test("scope: /ffm wipe confirm deletes the market data and keeps the characters' settings, scopes and filters", function()
    local db = Before()
    local FM, env = Session(db, "Ada", "G-A")
    FM.RegisterSlashCommands()
    FM.SetSettingsScope("char")
    FM.GetSettings().tableInvestPicks = 6
    FM.FilterSet("picks").skillUp = 2
    FM.Item("2589").d = "r1,64"
    env.SlashCmdList.FOREVERFREEMARKET("wipe confirm")
    H.eq(FM.R().items["2589"], nil, "the market data is gone")
    H.same({ FM.SettingsScope(), FM.GetSettings().tableInvestPicks }, { "char", 6 }, "the character's scope and settings stay")
    H.eq(FM.CharSettingsOf("Ada").tableInvestPicks, 6, "in the new bucket too")
    H.eq(FM.FilterSet("picks").skillUp, 2, "its filters too")
    FM.GetSettings().tableInvestPicks = 7
    local again = Session(db, "Ada", "G-A")
    H.same({ again.SettingsScope(), again.GetSettings().tableInvestPicks, again.FilterSet("picks").skillUp }, { "char", 7, 2 },
        "and what is set after the wipe is saved")
end)

---------------------------------------------------------------- the filters are the character's own (FRV-674)

H.test("filters: a character of before this version keeps the ones it used, from the account or its own table", function()
    -- as 1.75 to 1.173 wrote it: Ada on This character with filters of her own, Bee back on All characters with hers kept,
    -- Cyd on All characters without a table
    local db = Since228()
    local r = db.realms["TestRealm-Alliance"]
    r.settingsScope = { Ada = { s = "char" }, Bee = { s = "all" }, Cyd = { s = "all" } }
    r.settings.Ada.tableFilters.picks.skillUp, r.settings.Ada.tableProf = 3, nil
    r.settings.Ada.tableListedShare24On = true
    r.settings.Bee.tableFilters.picks.skillUp = 1
    db.settings.tableFilters.picks.skillUp, db.settings.tableRarities.picks = 2, { [1] = false }
    local function Shows(name)
        local FM = Session(db, name, "G-" .. name)
        local s = FM.GetSettings()
        return { FM.FilterSet("picks").skillUp, s.tableProf, s.tableListedShare24On, FM.TableRarityOn("picks", 1), s.upgradeRarities[2] }
    end
    H.same(Shows("Ada"), { 3, nil, true, true, false }, "Ada: her own table's")
    H.same(Shows("Bee"), { 2, "LW", false, false, false }, "Bee: the account's, the ones she used")
    H.same(Shows("Cyd"), { 2, "LW", false, false, false }, "Cyd: the account's")
    H.same({ r.charFilters.Ada.m, r.charFilters.Bee.m, r.charFilters.Cyd.m }, { 1, 1, 1 }, "each marked as taken over")
    H.same({ db.settings.tableFilters.picks.skillUp, r.settings.Ada.tableFilters.picks.skillUp }, { 2, 3 },
        "the values they were copied from stay")
    -- once: what the account's values say later reaches nobody who has its own
    db.settings.tableFilters.picks.skillUp = 0
    H.same(Shows("Bee"), { 2, "LW", false, false, false }, "not copied a second time")
end)

H.test("filters: two characters differ on every tab, through /reload, a relog and a switch of the scope", function()
    local db = Before()
    -- the alt lists only skill-ups
    local alt = Session(db, "Alt", "G-Alt")
    local s = alt.GetSettings()
    alt.FilterSet("picks").skillUp, alt.FilterSet("picks").overRep = 1, true
    alt.FilterSet("latest").skillUp, alt.FilterSet("learn").learnProfitable = 2, true
    alt.FilterSet("flips").noDip, alt.FilterSet("farm").farmElites = false, true
    s.tableListedShare8On, s.tableProf, s.tableChar = false, "AL", "all"
    alt.SetTableRarity("picks", 0, false)
    s.upgradeRarities[4], s.upgradeSlots.INVTYPE_HEAD, s.upgradeBIS, s.upgradeBCS = false, false, false, true
    s.levelUpMode, s.levelUpTarget, s.levelUpVendorOnly = "fastest", 150, true
    s.levelUpProf = "Tail"
    s.perfChar, s.perfOwn = "*", false
    local function Shown(FM)
        local now = FM.GetSettings()
        return { FM.FilterSet("picks").skillUp, FM.FilterSet("picks").overRep, FM.FilterSet("latest").skillUp,
            FM.FilterSet("learn").learnProfitable, FM.FilterSet("flips").noDip, FM.FilterSet("farm").farmElites,
            now.tableListedShare8On, now.tableProf or "-", now.tableChar or "-", FM.TableRarityOn("picks", 0), now.upgradeRarities[4],
            now.upgradeSlots.INVTYPE_HEAD == nil, now.upgradeBIS, now.upgradeBCS, now.levelUpMode, now.levelUpTarget or "-",
            now.levelUpVendorOnly or "-", now.levelUpProf or "-", now.perfChar or "-", now.perfOwn }
    end
    local ALT = { 1, true, 2, true, false, true, false, "AL", "all", false, false, false, false, true, "fastest", 150, true, "Tail", "*", false }
    local MAIN = { 0, false, 0, false, true, false, true, "LW", "-", true, true, true, true, false, "cheapest", "-", "-", "-", "-", true }
    H.same(Shown(alt), ALT, "the alt's")
    H.same(Shown(Session(db, "Main", "G-Main")), MAIN, "the main: untouched, what it used before")
    H.same(Shown(Session(db, "Alt", "G-Alt")), ALT, "the alt after a relog")
    -- the scope of either does not matter, nor does switching it
    local main = Session(db, "Main", "G-Main")
    for _, scope in ipairs({ "char", "all", "char" }) do
        H.eq(main.SetSettingsScope(scope), true, "the main switches to " .. scope)
        H.same(Shown(main), MAIN, "its filters stay on " .. scope)
    end
    main.FilterSet("picks").skillUp = 3
    H.eq(Shown(Session(db, "Main", "G-Main"))[1], 3, "its change stays through a /reload")
    local back = Session(db, "Alt", "G-Alt")
    H.same(Shown(back), ALT, "and does not reach the alt")
    for _, scope in ipairs({ "char", "all" }) do
        back.SetSettingsScope(scope)
        H.same(Shown(back), ALT, "nor does the alt's own switch to " .. scope)
    end
    -- while a setting of the scope is shared as before
    back.GetSettings().tableInvestPicks = 8
    main = Session(db, "Main", "G-Main")
    main.SetSettingsScope("all")
    H.eq(main.GetSettings().tableInvestPicks, 8, "the Picks row goes with the scope")
end)

H.test("filters: one a later version adds starts from the account's value and is the character's own from then on", function()
    local db = Before()
    Session(db, "Ada", "G-A")
    local own = db.realms["TestRealm-Alliance"].charFilters.Ada.v
    own.upgradeSets, own.upgradeSlots = nil, nil
    db.settings.upgradeSets, db.settings.upgradeSlots = false, { INVTYPE_HEAD = false }
    local s = Session(db, "Ada", "G-A").GetSettings()
    H.same({ s.upgradeSets, s.upgradeSlots.INVTYPE_HEAD }, { false, false }, "the account's value")
    db.settings.upgradeSets = true
    s.upgradeSlots.INVTYPE_CHEST = false
    H.same({ s.upgradeSets, db.settings.upgradeSlots.INVTYPE_CHEST }, { false, nil }, "its own, a table as a copy")
end)

H.test("filters: the texts: each Filters dialog's line, a filter's tooltip", function()
    local FM = Session(nil, "Ada", "G-A")
    H.eq(FM.FILTERS_OWN, "These filters are this character's own", "the dialogs' line")
    H.eq(FM.FILTER_OWN, "This character's own, whatever the Settings scope.", "a tooltip's")
    H.eq(FM.SavedForText(), "Saved for all characters.", "the Picks formula goes with the scope")
end)

H.test("filters: every setting a Filters dialog holds is the character's own, as the dialog says", function()
    local FM = Session(nil, "Ada", "G-A")
    local file = assert(io.open("addons/ForeverFreeMarket/ui/Filters.lua", "r"))
    local text, names = file:read("*a"), {}
    file:close()
    for _, field in ipairs({ "use", "setting" }) do
        for name in text:gmatch("[%s{]" .. field .. ' = "([%w]+)"') do names[#names + 1] = name end
    end
    H.eq(#names, 6, "the boxes of the four thresholds, Keep edits and Level up's Sell products to vendors only")
    for _, name in ipairs(names) do H.eq(FM.CHAR_FILTERS[name], true, name) end
end)

H.test("scope: no file reads the account-wide settings table itself", function()
    -- (tools/ holds scripts the game never loads, FRV-930)
    local handle = io.popen("find addons/ForeverFreeMarket -name '*.lua' -not -path '*/tools/*' | sort")
    local files = {}
    for path in handle:lines() do files[#files + 1] = path end
    handle:close()
    H.eq(#files > 30, true, "the AddOn's files are found")
    local found = {}
    -- the settings' own files (one core/Core.lua until 1.229.9, FRV-1072)
    local own = { ["core/CharSettings.lua"] = true, ["core/SavedData.lua"] = true }
    for _, path in ipairs(files) do
        if not own[path:match("core/[^/]+$")] then
            local file = assert(io.open(path, "r"))
            local text = file:read("*a")
            file:close()
            if text:find("db%.settings") or text:find("ForeverMarketDB%.settings") then found[#found + 1] = path end
        end
    end
    H.same(found, {}, "only the settings' own files know where the settings are saved: every other file asks FM.GetSettings()")
end)

H.test("scope: every key of FM.DEFAULTS is the scope's, a character's filter or the account's, by its name", function()
    local FM = Session(nil, "Ada", "G-A")
    -- the account-wide ones by name: a new setting must be put on one side on purpose
    local ACCOUNT = { autoDeepScan = true, rescanWhileOpen = true, feedAuctionator = true, tooltip = true, chatSummary = true,
        tableShiftTips = true, favoritesView = true, ignoredView = true, snipeUniversalPct = true, snipeConfirmClick = true,
        snipeAutoRefresh = true, snipeManual = true, snipeManualAmount = true, windowMarket = true,
        windowSniper = true, perfMode = true, perfScope = true, priceMode = true, marketEnabled = true, sniperEnabled = true,
        -- the price watch (FRV-145) and how a met one says so (FRV-147)
        watchChat = true, watchMinUnits = true, watchChangePct = true, watchQuietMin = true, watchText = true,
        watchSound = true, watchSoundKit = true, watchFlash = true,
        clickFindGear = true, clickSnipeMaterials = true, clickSnipeCraftable = true, -- options of clicks (FRV-711, FRV-712)
        -- watched items in the sniper's search round (FRV-151)
        watchLiveCheck = true,
        -- the sniper's max units (FRV-506): its list is the realm's, as its other settings are the account's
        snipeRequireUnits = true, snipeNoPlan = true,
        tableItemsList = true, -- the list Items shows (FRV-328), like the tab shown (tableTab): the window's state
        tableLearnList = true, -- the list Learn shows (FRV-539), the same
        -- the Buy tab's list, its "Only what is left to buy" and its Recent searches (FRV-97): the window's state too
        buyList = true, buyLeftOnly = true, buyHistory = true, buyLists = true,
        -- Settings > Tooltips (FRV-546): the row tooltips, account-wide like tooltip and tableShiftTips
        rowTips = true, rowTipSections = true, rowTipMaterialNotes = true, rowTipResultMore = true, rowTipHints = true,
        rowTipShiftFull = true, -- FRV-553
        disenchantTooltip = true, -- the item tooltip's Disenchant line without an enchanter (FRV-550)
        disenchantMode = true, disenchantDrops = true, -- its color and its materials (FRV-1299)
        clicks = true, -- the clicks you changed (FRV-709), like tableShiftTips
        timingChat = true, -- /ffm perf on (FRV-564)
        chatLogin = true, snipeChat = true, -- the login line, the sniper's chat lines (FRV-595), like chatSummary
        -- what happens by itself at the Auction House (FRV-596), like autoDeepScan
        undercutOnOpen = true, flipCheck = true, ahButtons = true, openWithAH = true, closeWithAH = true, snipeReopen = true,
        -- the windows' scale (FRV-597), the Sell tab's length (FRV-599), the dates (FRV-600)
        scaleMarket = true, scaleSniper = true, tableSellLength = true, dateFormat = true,
        recipeLine = true, -- the line in the profession window (FRV-499)
        ahKey = true, -- the action key at the AH (FRV-505), like clicks
        ahRightClick = true, -- where a bag item right-clicked at the AH goes (FRV-1239), like ahOpensOn
        ahOpensOn = true, tableSellBid = true, -- the page the AH opens on (FRV-809), the Sell tab's Bid box (FRV-810)
        tableSellCheck = true, -- Check price before selling at a loss (FRV-1232)
        farmDropTables = true } -- "Use Forever Drop Tables Data" (FRV-699): what another AddOn adds, for every character
    local unsorted = {}
    for key in pairs(FM.DEFAULTS) do
        local sides = (FM.CHAR_SETTINGS[key] and 1 or 0) + (FM.CHAR_FILTERS[key] and 1 or 0) + (ACCOUNT[key] and 1 or 0)
        if sides ~= 1 then unsorted[#unsorted + 1] = key .. " (" .. sides .. ")" end
    end
    for key in pairs(FM.CHAR_FILTERS) do
        if FM.CHAR_SETTINGS[key] then unsorted[#unsorted + 1] = key .. " (filter and scope)" end
    end
    for key in pairs(FM.CHAR_NIL) do
        if not (FM.CHAR_SETTINGS[key] or FM.CHAR_FILTERS[key]) then unsorted[#unsorted + 1] = key .. " (nil)" end
    end
    table.sort(unsorted)
    H.same(unsorted, {}, "a setting with a default is on one side")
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
    -- 5 + 5 of the minimums, 4 + 4 of the sounds and the offer's flash (FRV-599), 5 + 5 x 6 + 1 (Picks' Dynamic) of the thresholds
    H.eq(count, 55, "every one of them")
end)

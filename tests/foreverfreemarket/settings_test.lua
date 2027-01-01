-- ForeverFreeMarket core/SavedData.lua: FM.InitializeSavedData fills in the defaults and drops what removed features left behind

local H = require("harness")

local function Load(saved)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua" })
    env.ForeverMarketDB = saved
    FM.InitializeSavedData()
    return FM, env
end

H.test("settings: a table saved on the removed Materials tab opens on the default tab, its sort goes", function()
    local flipSort = { list = { { col = 2, desc = true } }, sig = "Item|Profit" }
    local FM = Load({ settings = { tableTab = "mats", tableSort = { mats = { list = { { col = 4, desc = true } } }, flips = flipSort } } })
    local s = FM.GetSettings()
    H.eq(s.tableTab, nil, "tableTab")
    H.eq(s.tableSort.mats, nil, "tableSort.mats")
    H.eq(s.tableSort.flips, flipSort, "the other tabs' sorts stay")
end)

-- FRV-453: Crafting diversity's default is 12 (8 before); a value you saved stays
H.test("settings: a saved Crafting diversity stays, a new set gets 12", function()
    local FM = Load({ settings = { tableFilters = { picks = { craftDiversity = 8 } } } })
    H.eq(FM.FilterSet("picks").craftDiversity, 8, "the saved 8 stays")
    H.eq(Load(nil).FilterSet("picks").craftDiversity, 12, "a new install: 12")
end)

H.test("settings: another saved tab stays", function()
    local FM = Load({ settings = { tableTab = "learn" } })
    H.eq(FM.GetSettings().tableTab, "learn", "tableTab")
end)

H.test("settings: missing settings get their defaults, saved ones stay", function()
    local FM = Load({ settings = { tableNoOutliers = false } })
    local s = FM.GetSettings()
    H.eq(s.tableNoOutliers, false, "a saved false stays")
    H.eq(s.chatSummary, true, "a missing setting gets its default")
    H.eq(s.tableInvestPct, 90, "Invest [X] %: 90")
    H.eq(s.tableInvestPicks, 3, "across [Y] picks: 3")
    H.eq(s.tableCircPct, 25, "share of C/24h: 25")
    H.eq(s.tableFirstPct, 2, "first batch of a commodity: 2")
    H.eq(s.tableTimePct, 2, "buy or craft rate: 2% per second (FRV-69)")
    -- Min. Craft profit and Min. Flip profit (FRV-559): 10% of what one item costs, the amount unchecked
    H.same({ s.tableMinCraftPctOn, s.tableMinCraftPct, s.tableMinCraftAmountOn, s.tableMinCraftAmount, s.tableMinCraftLogic },
        { true, 10, false, 0, "higher" }, "Min. Craft profit: 10%")
    H.same({ s.tableMinFlipPctOn, s.tableMinFlipPct, s.tableMinFlipAmountOn, s.tableMinFlipAmount, s.tableMinFlipLogic },
        { true, 10, false, 0, "higher" }, "Min. Flip profit: 10%")
    -- the sniper (FRV-45, FRV-94): the second wheel step off, the budget refreshed at every opening, no manual amount;
    -- its sounds off (FRV-560), each with its default sound on Sound Effects and 1 s per item
    H.same({ s.snipeOfferSound, s.snipeOfferSoundKit, s.snipeOfferChannel, s.snipeOfferGap },
        { false, "MAP_PING", "SFX", 1 }, "the offer sound")
    H.same({ s.snipePurchaseSound, s.snipePurchaseSoundKit, s.snipePurchaseChannel, s.snipePurchaseGap },
        { false, "LOOT_WINDOW_COIN_SOUND", "SFX", 1 }, "the purchase sound")
    -- the price thresholds (FRV-558): Global 1%; Picks dynamic; Craft, Learn, Flip and Items the Global section
    H.same({ s.snipeThrGlobalPctOn, s.snipeThrGlobalPct, s.snipeThrGlobalAmountOn, s.snipeThrGlobalAmount,
        s.snipeThrGlobalLogic }, { true, 1, false, 0, "higher" }, "Global: 1%")
    H.same({ s.snipeThrPicksGlobal, s.snipeThrPicksDynamic, s.snipeThrPicksPctOn, s.snipeThrPicksPct,
        s.snipeThrPicksAmountOn, s.snipeThrPicksAmount }, { false, true, false, 1, false, 0 }, "Picks: dynamic")
    for _, id in ipairs({ "Craft", "Learn", "Flip", "Items" }) do
        H.same({ s["snipeThr" .. id .. "Global"], s["snipeThr" .. id .. "PctOn"], s["snipeThr" .. id .. "Pct"],
            s["snipeThr" .. id .. "AmountOn"], s["snipeThr" .. id .. "Amount"], s["snipeThr" .. id .. "Logic"] },
            { true, true, 1, false, 0, "higher" }, id .. ": the Global section, its own 1% kept")
    end
    H.eq(s.snipeConfirmClick, false, "second wheel step: off")
    H.eq(s.snipeAutoRefresh, true, "Automatically refresh budget: on")
    H.eq(s.snipeManual, false, "Set budget manually: off")
    H.eq(s.snipeManualAmount, 0, "manual amount: 0")
    -- max units (FRV-506): required, an item without a plan asks in the Amount dialog
    H.eq(s.snipeRequireUnits, true, "Every sniped item needs max units: on")
    H.eq(s.snipeNoPlan, "dialog", "After adding an item without a plan: the Amount dialog")
    -- the Picks budget row (FRV-95): the % checked, no amount set, the option over your gold off
    H.eq(s.tableInvestManual, false, "Invest (set manually): off, the % is the budget")
    H.eq(s.tableInvestAmount, 0, "the amount set: 0")
    H.eq(s.tablePicksOverGold, false, "Allow picks budget over current gold: off")
end)

-- FRV-95: an existing X keeps its value at load (one above 90 from before counts as 90 in the plan), only a broken one
-- gets the default; the amount set loads as whole copper in range
H.test("settings: the Picks budget's % and amount load as saved, in range", function()
    H.eq(Load({ settings = { tableInvestPct = 75 } }).GetSettings().tableInvestPct, 75, "75 stays")
    H.eq(Load({ settings = { tableInvestPct = 100 } }).GetSettings().tableInvestPct, 100, "100 from the old box stays")
    H.eq(Load({ settings = { tableInvestPct = 5000 } }).GetSettings().tableInvestPct, 999, "over 999: 999")
    H.eq(Load({ settings = { tableInvestPct = "x" } }).GetSettings().tableInvestPct, 90, "no number: the default")
    H.eq(Load({ settings = { tableInvestAmount = 123456.9 } }).GetSettings().tableInvestAmount, 123456, "whole copper")
    H.eq(Load({ settings = { tableInvestAmount = -1 } }).GetSettings().tableInvestAmount, 0, "negative: 0")
    -- the gold box takes 4 digits (FRV-221; 6 until 1.58): 9999g 99s 99c at most
    H.eq(Load({ settings = { tableInvestAmount = 10000000 * 10000 } }).GetSettings().tableInvestAmount, 9999 * 10000 + 9999,
        "over 9999g 99s 99c: clamped")
    H.eq(Load({ settings = { tableInvestAmount = 9999 * 10000 + 9999 } }).GetSettings().tableInvestAmount, 9999 * 10000 + 9999,
        "9999g 99s 99c stays")
end)

H.test("settings: the sniper's manual budget loads as a whole number of copper in range", function()
    H.eq(Load({ settings = { snipeManualAmount = 50000.7 } }).GetSettings().snipeManualAmount, 50000, "5g, the fraction dropped")
    H.eq(Load({ settings = { snipeManualAmount = -5 } }).GetSettings().snipeManualAmount, 0, "negative: 0")
    H.eq(Load({ settings = { snipeManualAmount = "x" } }).GetSettings().snipeManualAmount, 0, "no number: the default")
end)

-- FRV-85, FRV-87: the settings of the removed tooltip line, reload offer and chat alerts go at load, the rest stays
H.test("settings: the keys of removed features go, the other settings stay", function()
    local s = Load({ settings = { adviceLine = true, reloadPopup = false, alerts = true, chatSummary = false,
        excluded = { ["2589"] = true } } }).GetSettings()
    H.eq(s.adviceLine, nil, "the tooltip line's key is gone")
    H.eq(s.reloadPopup, nil, "the reload offer's key is gone")
    H.eq(s.alerts, nil, "the chat alerts' key is gone")
    H.eq(s.chatSummary, false, "a saved setting stays")
    H.same(s.excluded, { ["2589"] = true }, "ignored items stay")
end)

H.test("settings: the bag counts of the items with full depth go from every realm, its other data stays", function()
    local FM, env = Load({ settings = {}, realms = {
        ["Realm-Alliance"] = { inv = { Tester = "1|2589:1:2" }, items = { ["2589"] = { d = "r1,64" } }, depth = { ["2589"] = "m" } },
        ["Other-Horde"] = { inv = { Alt = "1|" }, gold = { "1,2" } },
    } })
    local realms = env.ForeverMarketDB.realms
    H.eq(realms["Realm-Alliance"].inv, nil, "gone on this realm")
    H.eq(realms["Other-Horde"].inv, nil, "gone on another realm")
    H.same(realms["Realm-Alliance"].items, { ["2589"] = { d = "r1,64" } }, "item records stay")
    H.same(realms["Realm-Alliance"].depth, { ["2589"] = "m" }, "the items with full depth stay")
    H.same(realms["Other-Horde"].gold, { "1,2" }, "gold lines stay")
    H.eq(FM.db, env.ForeverMarketDB, "the same saved table")
end)

-- FRV-144: "watch" is the price watch's word now. The items with full depth (R.watch until 1.80) are R.depth: every
-- bucket's entries move over with their reason, the stronger reason where a bucket holds both, R.watch goes and nothing
-- else changes; a second load changes nothing
local function Copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = Copy(v) end
    return out
end

H.test("settings: R.watch of 1.43 to 1.79 becomes R.depth in every bucket, the stronger reason wins", function()
    local saved = { settings = { chatSummary = false }, realms = {
        ["Realm-Alliance"] = { items = { ["2589"] = { d = "r1,64" } }, posts = { "a,Ada,2589,1,10,24,c" },
            watch = { ["2589"] = "m", ["2592"] = "p", ["4306"] = "s" } },
        -- an older build wrote R.watch again next to a converted R.depth: the stronger reason per item
        ["Other-Horde"] = { depth = { ["2589"] = "s", ["2592"] = "m" }, watch = { ["2589"] = "p", ["2592"] = "s", ["14047"] = "s" } },
        -- a stray bucket of an unreadable realm name (FRV-92): converted before FM.R folds it
        ["-Alliance"] = { watch = { ["4306"] = "m" } },
        ["Plain-Horde"] = { gold = { "1,2" } },
    } }
    local before = Copy(saved)
    local _, env = Load(saved)
    local realms = env.ForeverMarketDB.realms
    H.same(realms["Realm-Alliance"].depth, { ["2589"] = "m", ["2592"] = "p", ["4306"] = "s" }, "every entry with its reason")
    H.same(realms["Other-Horde"].depth, { ["2589"] = "p", ["2592"] = "m", ["14047"] = "s" }, "the stronger reason per item")
    H.same(realms["-Alliance"].depth, { ["4306"] = "m" }, "a stray bucket too")
    for name, r in pairs(realms) do H.eq(r.watch, nil, name .. ": R.watch is gone") end
    H.eq(realms["Plain-Horde"].depth, nil, "a bucket without R.watch gets nothing")
    -- nothing else differs
    for name, r in pairs(realms) do
        local was = Copy(before.realms[name])
        was.watch, was.depth = nil, nil
        local now = Copy(r)
        now.depth = nil
        H.same(now, was, name .. ": the rest as it was")
    end
    -- a second load changes nothing
    local again = Copy(env.ForeverMarketDB)
    local _, env2 = Load(env.ForeverMarketDB)
    H.same(env2.ForeverMarketDB.realms, again.realms, "a second load changes nothing")
end)

H.test("settings: a broken R.watch goes without harm", function()
    local _, env = Load({ settings = {}, realms = { ["Realm-Alliance"] = { watch = "x", items = {} } } })
    local r = env.ForeverMarketDB.realms["Realm-Alliance"]
    H.eq(r.watch, nil, "gone")
    H.eq(r.depth, nil, "nothing to move")
end)

-- FRV-86: the dropdowns became inputs; a saved step carries over. FRV-559, FRV-560: the one minimum profit of Craft
-- and Flip (tableMinProfit) and the one switch of the sniper's sounds (snipeSound) are retired without migration
H.test("settings: values of the old dropdowns carry over into the inputs; the retired minimum and sound switch go", function()
    local FM = Load({ settings = { tableMinProfit = 2000, snipeSound = true, tableCircPct = 33, tableFirstPct = 10 } })
    local s = FM.GetSettings()
    H.same({ s.tableMinProfit, s.snipeSound }, { nil, nil }, "retired: gone")
    H.same({ s.tableMinCraftAmountOn, s.tableMinCraftPct, s.snipeOfferSound, s.snipePurchaseSound }, { false, 10, false, false },
        "the new settings start at their defaults, nothing carried over")
    H.eq(s.tableCircPct, 33, "33% stays")
    H.eq(s.tableFirstPct, 10, "10% stays")
end)

H.test("settings: broken input values load as whole numbers in range or the default", function()
    local s = Load({ settings = { tableMinCraftAmount = "x", tableCircPct = 150, tableFirstPct = 0 } }).GetSettings()
    H.eq(s.tableMinCraftAmount, 0, "no number: the default")
    H.eq(s.tableCircPct, 100, "over 100%: 100")
    H.eq(s.tableFirstPct, 1, "under 1%: 1")
    H.eq(Load({ settings = { tableFirstPct = 50 } }).GetSettings().tableFirstPct, 10, "first batch over 10%: 10")
    s = Load({ settings = { tableMinFlipPct = -5, tableCircPct = 12.7, tableFirstPct = false } }).GetSettings()
    H.eq(s.tableMinFlipPct, 0, "negative: 0")
    H.eq(s.tableCircPct, 12, "a fraction: the whole number below")
    H.eq(s.tableFirstPct, 2, "false: the default")
    -- FRV-69: the buy or craft rate, 0 to 20
    H.eq(Load({ settings = { tableTimePct = 0 } }).GetSettings().tableTimePct, 0, "rate 0 stays")
    H.eq(Load({ settings = { tableTimePct = 35 } }).GetSettings().tableTimePct, 20, "rate over 20: 20")
    H.eq(Load({ settings = { tableTimePct = -1 } }).GetSettings().tableTimePct, 0, "negative rate: 0")
    -- FRV-558: a price threshold's % keeps one decimal, 0.1 to 999; FRV-558 to FRV-560: a choice that is none of its
    -- choices gets the default, the sound gap 0 to 60
    s = Load({ settings = { snipeThrGlobalPct = 1.25, snipeThrFlipPct = 0, snipeThrCraftPct = 5000, snipeThrPicksLogic = "both",
        tableMinFlipLogic = 3, snipeOfferChannel = "Bogus", snipePurchaseChannel = "Master", snipeOfferGap = 61 } }).GetSettings()
    H.same({ s.snipeThrGlobalPct, s.snipeThrFlipPct, s.snipeThrCraftPct }, { 1.3, 0.1, 999 }, "one decimal, 0.1 to 999")
    H.same({ s.snipeThrPicksLogic, s.tableMinFlipLogic }, { "higher", "higher" }, "no such choice: the default")
    H.same({ s.snipeOfferChannel, s.snipePurchaseChannel }, { "SFX", "Master" }, "a channel: one of the list")
    H.eq(s.snipeOfferGap, 60, "over 60 s: 60")
end)

H.test("settings: what an input saves is clamped, nothing typed is no value", function()
    local FM = Load(nil)
    H.eq(FM.SettingClamp("tableCircPct", "40"), 40, "typed 40")
    H.eq(FM.SettingClamp("tableCircPct", "0"), 1, "0%: 1")
    H.eq(FM.SettingClamp("tableCircPct", "999"), 100, "999%: 100")
    H.eq(FM.SettingClamp("tableCircPct", ""), nil, "empty: no value")
    H.eq(FM.SettingClamp("tableFirstPct", "abc"), nil, "letters: no value")
    H.eq(FM.SettingClamp("tableFirstPct", "25"), 10, "first batch: at most 10%")
    H.eq(FM.SettingClamp("tableMinCraftAmount", 0), 0, "0g 0s 0c may be saved")
    H.eq(FM.SettingClamp("tableMinFlipAmount", 999 * 10000 + 99 * 100 + 99), 9999999, "999g 99s 99c")
    H.eq(FM.SettingClamp("snipeThrItemsAmount", 10000000), 9999999, "over 999g 99s 99c: clamped")
    H.eq(FM.SettingClamp("snipeThrPicksPct", "2.45"), 2.5, "a threshold's %: one decimal")
    H.eq(FM.SettingClamp("snipeThrPicksPct", "0.04"), 0.1, "at least 0.1")
    H.eq(FM.SettingClamp("tableMinCraftPct", "12.7"), 12, "a minimum's %: whole numbers")
    H.eq(FM.SettingClamp("tableNoOutliers", 5), nil, "no input setting")
end)

-- FRV-1080: on by default (tablePicksLock = false). Saved data of an earlier version in which it is not set was off, and
-- stays off; the Defaults button: settingspanel_test.lua
H.test("settings: Auto-refresh is on for a new install, a saved choice stays, not set in saved data stays off", function()
    local FM, env = Load(nil)
    H.same({ FM.GetSettings().tablePicksLock, FM.AutoRefresh() }, { false, true }, "a new install: on")
    FM.InitializeSavedData()
    H.eq(FM.AutoRefresh(), true, "and at its next load")
    for _, mark in ipairs({ 0, 1, 2, 3 }) do
        local function Auto(lock)
            return Load({ autoTriggers = mark > 0 and mark or nil, settings = { tableLearn = true, tablePicksLock = lock } }).AutoRefresh()
        end
        H.same({ Auto(false), Auto(true) }, { true, false }, "a saved choice stays, mark " .. mark)
        if mark < 3 then H.eq(Auto(nil), false, "not set: off, mark " .. mark) end
    end
    FM, env = Load({ settings = { tableLearn = true } })
    FM.InitializeSavedData()
    H.eq(FM.AutoRefresh(), false, "not set: off at the next load too")
    H.eq(Load({ realms = {} }).AutoRefresh(), false, "saved data without any settings")
    -- a character's own choice, and one that never had it reads the account's
    local realm = { settings = { Ada = { tablePicksLock = false }, Bee = { tablePicksLock = true }, Cid = { tableInvestPicks = 4 } } }
    FM, env = Load({ autoTriggers = 2, settings = {}, realms = { ["Realm-Alliance"] = realm } })
    local own = env.ForeverMarketDB.realms["Realm-Alliance"].settings
    H.same({ own.Ada.tablePicksLock, own.Bee.tablePicksLock, own.Cid.tablePicksLock, env.ForeverMarketDB.settings.tablePicksLock },
        { false, true, nil, true }, "each character's own stays, the account's off")
end)

-- FRV-89: the filters of Picks, Craft, Flip (FRV-259) and Learn. Rule: each tab its own set (the global set and "Use global
-- filters" are gone since 1.78, FRV-277); today's values carry over into each tab's own set where the meaning is the
-- same ("Not learned" -> Include not learned recipes on Picks and Craft, "Ignore vendor" -> Exclude vendor flips on
-- Picks, "Above current skill" / "Max. above current skill" -> Over skill level and its cap on all three); "Ignore
-- stock" and the new options start at their defaults (Gold of all characters, FRV-36: off); the old keys go
local DEFAULTS = { learn = true, overLevel = false, overLevelCap = 5, overSkill = true, overSkillCap = 10, noVendor = false,
    noListed = false, listedCount = 1, listedValue = 1, noStock = false, allGold = false,
    listedCountStack = 0, -- no number of its own for items that stack, also in sets saved before it (FRV-1122)
    allStock = false, -- Stock of all characters (FRV-622): off
    listedShare8 = 15, listedShare24 = 5, -- the shares of Exclude already listed items (FRV-389)
    craftDiversity = 12, -- Crafting diversity (FRV-364; 12 since FRV-453)
    noCraft = false, noFlip = false, -- Exclude crafting and Exclude AH flips (FRV-209): off
    noDip = true, -- Exclude dip flips (FRV-259): on, also in sets saved before it
    profitable = true, learnProfitable = false, skillUp = 0, -- Profitable on Craft and Learn, Skill up Gray (FRV-291,
                                                             -- FRV-290)
    overRep = false, learnOverRep = true, -- Over reputation level: off on Picks and Craft, on on Learn (FRV-325)
    learnNoBop = true, -- Learn's Exclude BoP: on, also in sets saved before it (FRV-1282)
    -- Include not learned crafting stations off, its Over skill level off with a cap of 5 (FRV-362)
    stations = false, stationOverSkill = false, stationOverSkillCap = 5,
    farmMinLevel = 0, farmMaxLevel = 0, farmElites = false, -- Farm's Mob level follows your level, no elites (FRV-298)
    farmDungeons = false, -- no dungeon mobs (FRV-303)
    farmNodes = true, -- herb nodes from your own gathers (FRV-525)
    farmSession = 2, -- a session of 2 hours (FRV-599)
    farmZone = "", farmByZone = false, -- every zone, its areas one by one (FRV-701)
    farmMeasured = false, -- measured or not (FRV-702)
    -- Level up's filters (FRV-1322): every way to learn, products over the character's level, no way to learn over it
    levelVendor = true, levelTrainer = true, levelAH = true, levelCraftOver = true, levelLearnOver = false }

local function With(changes)
    local set = {}
    for k, v in pairs(DEFAULTS) do set[k] = v end
    for k, v in pairs(changes or {}) do set[k] = v end
    return set
end

H.test("settings: a new install has every set at the defaults and no global set", function()
    local s = Load(nil).GetSettings()
    for _, name in ipairs({ "picks", "latest", "flips", "learn", "farm", "levelup" }) do H.same(s.tableFilters[name], DEFAULTS, name) end
    H.eq(s.tableFilters.global, nil, "no global set")
    H.eq(s.tableUseGlobal, nil, "no Use global filters")
end)

H.test("settings: the old filter values carry over into each tab's own set, the old keys go", function()
    local s = Load({ settings = { tableLearn = false, tableIgnoreVendor = true, tableLearnHigher = false, tableLearnMaxAbove = 25,
        tableIgnoreStock = true } }).GetSettings()
    H.same(s.tableFilters.picks, With({ learn = false, noVendor = true, overSkill = false, overSkillCap = 25 }), "Picks")
    H.same(s.tableFilters.latest, With({ learn = false, overSkill = false, overSkillCap = 25 }), "Craft")
    H.same(s.tableFilters.learn, With({ overSkill = false, overSkillCap = 25 }), "Learn: no Include not learned of its own")
    H.eq(s.tableFilters.global, nil, "no global set")
    for _, key in ipairs({ "tableLearn", "tableIgnoreStock", "tableIgnoreVendor", "tableLearnHigher", "tableLearnMaxAbove" }) do
        H.eq(s[key], nil, key .. " is gone")
    end
end)

H.test("settings: Farm's Zone is a text that stays, a broken one is every zone (FRV-701)", function()
    local function Zone(value)
        return Load({ settings = { tableFilters = { farm = { farmZone = value } } } }).GetSettings().tableFilters.farm.farmZone
    end
    H.same({ Zone("Mount Hyjal"), Zone(""), Zone(5), Zone(true) }, { "Mount Hyjal", "", "", "" }, "only a text")
end)

H.test("settings: saved filter sets stay, broken values get their default, numbers their range", function()
    local saved = { picks = { noListed = true, listedCount = 0, listedValue = -5, overLevelCap = "x", overSkillCap = 1500, noStock = 1 } }
    local s = Load({ settings = { tableFilters = saved, tableLearn = false } }).GetSettings()
    H.same(s.tableFilters.picks, With({ noListed = true, listedCount = 1, listedValue = 1, overSkillCap = 999 }), "Picks repaired")
    H.same(s.tableFilters.latest, DEFAULTS, "a missing set: the defaults (the old key does not overwrite saved sets)")
    H.eq(s.tableLearn, nil, "the old key goes anyway")
end)

H.test("settings: the thresholds clamp to their minimums, each tab reads its own set", function()
    local FM = Load(nil)
    -- Farm's Mob level (FRV-298): 0 or empty follows your level, at most 99
    H.eq(FM.FilterClamp("farmMinLevel", ""), 0, "empty from: follows your level")
    H.eq(FM.FilterClamp("farmMaxLevel", "62"), 62, "a to typed")
    H.eq(FM.FilterClamp("farmMaxLevel", 150), 99, "at most 99")
    H.eq(FM.FilterClamp("farmElites", 1), true, "Elites is a checkbox")
    H.eq(FM.FilterClamp("listedCount", ""), 1, "empty count: 1")
    H.eq(FM.FilterClamp("listedCount", 0), 1, "0 units: 1")
    H.eq(FM.FilterClamp("listedValue", 0), 1, "0g 0s 0c: 1c")
    H.same({ FM.FilterClamp("listedCountStack", ""), FM.FilterClamp("listedCountStack", -3), FM.FilterClamp("listedCountStack", "200"),
        FM.FilterClamp("listedCountStack", 12345) }, { 0, 0, 200, 9999 }, "units of an item that stacks: empty is none, at most 9999")
    H.eq(FM.FilterClamp("overLevelCap", 0), 0, "a cap may be 0")
    H.eq(FM.FilterClamp("overLevelCap", 150), 99, "two digits")
    local s = FM.GetSettings()
    s.tableFilters.latest.learn = false
    local set, name = FM.TableFilters("latest")
    H.eq(name, "latest", "Craft: its own set")
    H.eq(set.learn, false, "its own value")
    H.eq(FM.TableFilters("picks").learn, true, "Picks keeps its own")
end)

-- FRV-277 (1.78): the global filters go and nothing a character sees changes. Rule: a tab that used the global set
-- (tableUseGlobal[tab]) takes its values for the options the tab has into its own set; a tab on its own set keeps it;
-- then the global set and tableUseGlobal go, once (db.globalFiltersGone), in the account's table and in every
-- character's own table (R.settings[char]). A character's own table without its own tableUseGlobal followed the account's
local function Set(changes)
    return With(changes)
end

H.test("settings: a tab on the global filters takes their values, a tab on its own set keeps it (FRV-277)", function()
    local global = Set({ learn = false, overSkillCap = 25, noVendor = true, noListed = true, listedCount = 7, noDip = false, allGold = true })
    local picks = Set({ listedCount = 5 })
    local craft = Set({ overLevel = true })
    local flips = Set({ noDip = true })
    local FM, env = Load({ settings = { tableFilters = { picks = picks, latest = craft, flips = flips, learn = Set({ overSkillCap = 40 }),
        global = global }, tableUseGlobal = { picks = true, latest = true } } })
    local s = FM.GetSettings()
    -- Picks has every option: all of the global set's values
    H.same(s.tableFilters.picks, Set({ learn = false, overSkillCap = 25, noVendor = true, noListed = true, listedCount = 7,
        noDip = false, allGold = true }), "Picks: the global values")
    -- Craft has the recipe options only: those take the global values, the rest of its set stays as it was
    H.same(s.tableFilters.latest, Set({ learn = false, overSkillCap = 25 }), "Craft: the global values of its options")
    H.same(s.tableFilters.flips, Set({ noDip = true }), "Flip on its own set keeps it")
    H.same(s.tableFilters.learn, Set({ overSkillCap = 40 }), "Learn on its own set keeps it")
    H.eq(s.tableFilters.global, nil, "the global set is gone")
    H.eq(s.tableUseGlobal, nil, "Use global filters is gone")
    H.eq(env.ForeverMarketDB.globalFiltersGone, 1, "marked done")
end)

H.test("settings: the global filters go from every character's own table too, against the account's values (FRV-277)", function()
    local accountGlobal = Set({ noVendor = true })
    local ownGlobal = Set({ noFlip = true, overSkillCap = 30, noDip = false })
    local realm = { settings = {
        -- its own sets and its own Use global filters: Flip on its global set
        Ada = { tableFilters = { picks = Set(), latest = Set(), flips = Set({ noDip = true }), learn = Set(), global = ownGlobal },
            tableUseGlobal = { flips = true } },
        -- its own sets, no Use global filters of its own: the account's (Picks on the global set)
        Bee = { tableFilters = { picks = Set({ listedCount = 3 }), latest = Set(), flips = Set(), learn = Set() } },
        -- only a Use global filters of its own: the account's sets as it read them, Craft on the global set
        Cid = { tableUseGlobal = { latest = true }, tableInvestPicks = 5 },
        -- nothing of the filters: it reads the account's
        Dee = { tableInvestPicks = 4 },
    } }
    local FM, env = Load({ settings = { tableFilters = { picks = Set(), latest = Set({ learn = false }), flips = Set(), learn = Set(),
        global = accountGlobal }, tableUseGlobal = { picks = true } }, realms = { ["Realm-Alliance"] = realm } })
    local own = env.ForeverMarketDB.realms["Realm-Alliance"].settings
    -- her global set's Exclude AH flips was Picks' option then: Flip, which has it since FRV-327, keeps its default
    H.same(own.Ada.tableFilters.flips, Set({ noDip = false }), "Ada's Flip: her own global set's Exclude dip flips, not its Exclude AH flips")
    H.same(own.Ada.tableFilters.picks, Set(), "Ada's Picks on its own set stays")
    H.eq(own.Ada.tableFilters.global, nil, "Ada's global set is gone")
    H.eq(own.Ada.tableUseGlobal, nil, "Ada's Use global filters is gone")
    -- Bee's Picks was on the global set (the account's Use global filters); she had none of her own, so it read as the
    -- defaults (FM.FilterSet), and those are what she keeps, not her Picks set of before
    H.same(own.Bee.tableFilters.picks, Set(), "Bee's Picks: the defaults it showed")
    H.eq(own.Bee.tableFilters.global, nil, "no global set is left")
    H.same(own.Cid.tableFilters.latest, Set({ noVendor = false }), "Cid's Craft: the account's global values of its options")
    H.same(own.Cid.tableFilters.picks, Set(), "Cid's Picks: the account's set as it read it, not on the global set for him")
    H.eq(own.Cid.tableUseGlobal, nil, "Cid's Use global filters is gone")
    H.same(own.Dee, { tableInvestPicks = 4 }, "Dee holds nothing of the filters: unchanged")
    local s = FM.GetSettings()
    H.same(s.tableFilters.picks, Set({ noVendor = true }), "the account's Picks: the account's global values")
    H.same(s.tableFilters.latest, Set({ learn = false }), "the account's Craft on its own set keeps it")
end)

H.test("settings: the global filters go once, a table without them is unchanged (FRV-277)", function()
    local picks = Set({ listedCount = 3 })
    local FM, env = Load({ settings = { tableFilters = { picks = picks } } })
    H.same(FM.GetSettings().tableFilters.picks, Set({ listedCount = 3 }), "nothing to merge: Picks stays")
    -- an older build wrote a global set again after the merge: it is no longer read, the merge does not run again
    local db = env.ForeverMarketDB
    db.settings.tableFilters.global = Set({ noVendor = true })
    db.settings.tableUseGlobal = { picks = true }
    FM.InitializeSavedData()
    H.same(FM.TableFilters("picks"), Set({ listedCount = 3 }), "Picks reads its own set")
end)

-- FRV-389: "Exclude already listed items" has four thresholds, each in use or not (tableListedCountOn, ...ValueOn,
-- ...Share8On, ...Share24On; count and share of C/8h by default). The update keeps what a filter in use excluded: once,
-- for the account's table and each character's own table that holds its own tableFilters, by that table's Picks set:
-- the count in use, the value in use only above 1c, both shares off when the filter is checked, else the shares at their
-- defaults; marked by ForeverMarketDB.listedThresholds = 1. The two shares and Crafting diversity (FRV-364) are percent
-- and places: 1 to 100 and 0 to 99
local function Thresholds(t)
    return { t.tableListedCountOn, t.tableListedValueOn, t.tableListedShare8On, t.tableListedShare24On }
end

H.test("settings: a new install uses the count and the share of C/8h, the new values start at their defaults", function()
    local FM, env = Load(nil)
    local s = FM.GetSettings()
    H.same(Thresholds(s), { true, false, true, false }, "count and share of C/8h in use")
    H.same({ s.tableFilters.picks.listedShare8, s.tableFilters.picks.listedShare24, s.tableFilters.picks.craftDiversity },
        { 15, 5, 12 }, "15% of C/8h, 5% of C/24h, 12 crafted items (FRV-453)")
    H.eq(env.ForeverMarketDB.listedThresholds, 1, "marked done")
    H.same({ FM.FilterClamp("listedShare8", 0), FM.FilterClamp("listedShare8", ""), FM.FilterClamp("listedShare24", 250) },
        { 1, 1, 100 }, "a share: 0 or empty becomes 1, at most 100")
    H.same({ FM.FilterClamp("craftDiversity", ""), FM.FilterClamp("craftDiversity", 0), FM.FilterClamp("craftDiversity", 150) },
        { 0, 0, 99 }, "Crafting diversity: 0 or empty is no limit, at most 99")
    for _, key in ipairs({ "tableListedCountOn", "tableListedValueOn", "tableListedShare8On", "tableListedShare24On" }) do
        H.eq(FM.CHAR_FILTERS[key], true, key .. " is the character's own (FRV-674)")
    end
end)

H.test("settings: the update keeps what Exclude already listed items excluded (FRV-389)", function()
    -- in use with the count of 5 and the value of 1c: the count only
    local FM = Load({ settings = { tableFilters = { picks = Set({ noListed = true, listedCount = 5, listedValue = 1 }) } } })
    local s = FM.GetSettings()
    H.same(Thresholds(s), { true, false, false, false }, "in use: the count, not the value, no share")
    H.same({ s.tableFilters.picks.listedCount, s.tableFilters.picks.listedValue, s.tableFilters.picks.listedShare8,
        s.tableFilters.picks.listedShare24 }, { 5, 1, 15, 5 }, "the values kept, the shares at their defaults")
    -- a value above 1c is in use
    FM = Load({ settings = { tableFilters = { picks = Set({ noListed = true, listedValue = 30000 }) } } })
    H.same(Thresholds(FM.GetSettings()), { true, true, false, false }, "a value above 1c: in use")
    -- the filter unchecked: the new defaults
    FM = Load({ settings = { tableFilters = { picks = Set({ noListed = false, listedValue = 30000 }) } } })
    H.same(Thresholds(FM.GetSettings()), { true, true, true, false }, "unchecked: the share of C/8h in use")
end)

H.test("settings: the update covers each character's own table by its own set, once (FRV-389)", function()
    local realm = { settings = {
        Ada = { tableFilters = { picks = Set({ noListed = true, listedCount = 3 }) } }, -- her own set, in use
        Bee = { tableFilters = { picks = Set({ listedValue = 500 }) } }, -- her own set, unchecked
        Dee = { tableInvestPicks = 4 }, -- no filters of her own: reads the account's at her first read
    } }
    local FM, env = Load({ settings = { tableFilters = { picks = Set() } }, realms = { ["Realm-Alliance"] = realm } })
    local own = env.ForeverMarketDB.realms["Realm-Alliance"].settings
    H.same(Thresholds(own.Ada), { true, false, false, false }, "Ada: the count only")
    H.same(Thresholds(own.Bee), { true, true, true, false }, "Bee: the value above 1c, the share of C/8h")
    H.same(own.Dee, { tableInvestPicks = 4 }, "Dee: nothing written")
    H.same(Thresholds(FM.GetSettings()), { true, false, true, false }, "the account's: unchecked, the defaults")
    -- once: a later load leaves what you chose since
    local s = FM.GetSettings()
    s.tableListedCountOn, s.tableListedShare24On = false, true
    own.Ada.tableListedValueOn = true
    FM.InitializeSavedData()
    H.same(Thresholds(FM.GetSettings()), { false, false, true, true }, "the account's choice stays")
    H.eq(own.Ada.tableListedValueOn, true, "Ada's choice stays")
    H.eq(env.ForeverMarketDB.listedThresholds, 1, "the mark")
end)

-- The triggers ticked by default (FRV-1080, the mark 3); from 1.213 to 1.235 all but the login and your auctions (FRV-771,
-- the mark 2), of which 1.226 added the last two without a mark (FRV-950); from 1.199 to 1.212 four (FRV-765, the mark 1);
-- until 1.198 a finished deep scan alone (no mark)
local TRIGGERS = { "Scan", "Feed", "Mail", "Login", "Inputs", "Buy", "Craft", "Auctions", "Stock", "Recipes", "Character", "Late" }
local ADDED = { Character = true, Late = true } -- the two of 1.226
local NEW_TRIGGERS = "Scan Feed Inputs Recipes Late"
local MOST_TRIGGERS = "Scan Feed Mail Inputs Buy Craft Stock Recipes" -- of 1.213, from 1.226 on with " Character Late"
local FOUR_TRIGGERS = "Scan Feed Inputs Recipes"
local ALL_TRIGGERS = "Scan Feed Mail Login Inputs Buy Craft Auctions Stock Recipes"
local OLD_DEFAULTS = { [0] = "Scan", [1] = FOUR_TRIGGERS, [2] = MOST_TRIGGERS }

-- Settings with these triggers ticked and the others not, as 1.184 to 1.225 saved them (without the two of 1.226), or with
-- all of them as later versions did (all)
local function Ticked(text, into, all)
    local t = into or {}
    for _, id in ipairs(TRIGGERS) do
        if all or not ADDED[id] then t["tableAuto" .. id] = (" " .. text .. " "):find(" " .. id .. " ", 1, true) ~= nil end
    end
    return t
end

-- The ticked ones of a table; ?: no value saved
local function TickedOf(t)
    local out = {}
    for _, id in ipairs(TRIGGERS) do
        local value = t["tableAuto" .. id]
        if value == nil then out[#out + 1] = "?" .. id elseif value then out[#out + 1] = id end
    end
    return table.concat(out, " ")
end

-- The account's triggers after a load of data at this mark (0: none)
local function Loaded(mark, settings)
    local FM, env = Load({ autoTriggers = mark > 0 and mark or nil, settings = settings })
    return TickedOf(FM.GetSettings()), env.ForeverMarketDB.autoTriggers
end

H.test("settings: the default triggers of an earlier version get the new ones once (FRV-765, FRV-771, FRV-1080)", function()
    H.eq(TickedOf(Load(nil).GetSettings()), NEW_TRIGGERS, "a new install")
    H.eq(Loaded(0, {}), NEW_TRIGGERS, "data of before the triggers")
    for mark, old in pairs(OLD_DEFAULTS) do
        H.same({ Loaded(mark, Ticked(old)) }, { NEW_TRIGGERS, 3 }, "the defaults of mark " .. mark)
    end
    H.eq(Loaded(2, Ticked(MOST_TRIGGERS .. " Character Late", nil, true)), NEW_TRIGGERS, "those of 1.226 on")
    -- a key missing of untouched ones read as the old default
    local lost = Ticked(MOST_TRIGGERS .. " Character Late", nil, true)
    lost.tableAutoBuy, lost.tableAutoLogin, lost.tableAutoLate = nil, nil, nil
    H.eq(Loaded(2, lost), NEW_TRIGGERS, "missing keys of the defaults")
end)

H.test("settings: changed triggers stay, the two of 1.226 they lack stay on (FRV-1080)", function()
    -- each set is a choice of yours where it was not the default of its version
    for mark, sets in pairs({
        [0] = { "", "Scan Feed", "Scan Buy", "Feed", FOUR_TRIGGERS, MOST_TRIGGERS, ALL_TRIGGERS },
        [1] = { "", "Scan", "Scan Feed Inputs", "Scan Feed Mail Inputs Recipes", MOST_TRIGGERS, ALL_TRIGGERS },
        [2] = { "", "Scan", "Scan Buy", FOUR_TRIGGERS, ALL_TRIGGERS },
    }) do
        for _, yours in ipairs(sets) do
            H.eq(Loaded(mark, Ticked(yours)), (yours .. " Character Late"):gsub("^ ", ""), "mark " .. mark .. ": " .. yours)
        end
    end
    -- of 1.226 on, with all twelve saved: each as it was, also when only one of the two was changed
    for _, yours in ipairs({ "", "Late", "Scan Late", NEW_TRIGGERS, MOST_TRIGGERS, MOST_TRIGGERS .. " Character", MOST_TRIGGERS .. " Late",
        "Scan Feed Mail Login Inputs Buy Craft Auctions Stock Recipes Character Late" }) do
        H.eq(Loaded(2, Ticked(yours, nil, true)), yours, "1.226 on: " .. yours)
    end
    -- a key missing of changed ones read as the old default, and does so still
    for mark, case in pairs({ [0] = { "Scan Buy", "Feed", "Scan Buy Character Late" },
        [1] = { "Scan Feed Buy Recipes", "Inputs", "Scan Feed Inputs Buy Recipes Character Late" },
        [2] = { "Scan Feed", "Mail", "Scan Feed Mail Character Late" } }) do
        local lost = Ticked(case[1])
        lost["tableAuto" .. case[2]] = nil
        H.eq(Loaded(mark, lost), case[3], "a missing key of changed triggers, mark " .. mark)
    end
end)

H.test("settings: the triggers are converted once, data at this mark or a newer build's is left alone (FRV-1080)", function()
    for mark, old in pairs(OLD_DEFAULTS) do
        local FM, env = Load({ autoTriggers = mark > 0 and mark or nil, settings = Ticked(old) })
        H.eq(env.ForeverMarketDB.autoTriggers, 3, "the mark")
        Ticked(old .. " Character Late", env.ForeverMarketDB.settings, true)
        FM.InitializeSavedData()
        H.eq(TickedOf(FM.GetSettings()), old .. " Character Late", old .. ", chosen after the update, stays")
    end
    for _, mark in ipairs({ 3, 4 }) do
        for _, yours in ipairs({ "", "Scan", FOUR_TRIGGERS, MOST_TRIGGERS .. " Character Late" }) do
            H.same({ Loaded(mark, Ticked(yours, nil, true)) }, { yours, mark }, "mark " .. mark .. ": " .. yours)
        end
    end
end)

H.test("settings: each character's own triggers are converted by themselves, against what the account had (FRV-765, FRV-1080)", function()
    for mark, old in pairs(OLD_DEFAULTS) do
        local what = "mark " .. mark .. ", "
        local function Realm()
            return { settings = {
                Ada = Ticked(old, { tableInvestPicks = 5 }), -- her own, the old defaults
                Bee = Ticked("Scan Mail"), -- her own, changed
                Cid = { tableAutoScan = true }, -- one key of his own, the rest read as the account's
                Dee = { tableInvestPicks = 4 }, -- none of her own
                Eve = "broken",
            } }
        end
        local function Converted(account)
            local _, env = Load({ autoTriggers = mark > 0 and mark or nil, settings = Ticked(account),
                realms = { ["Realm-Alliance"] = Realm(), ["Realm-Horde"] = { settings = "broken" } } })
            return env.ForeverMarketDB.realms["Realm-Alliance"].settings, env.ForeverMarketDB.settings
        end
        local own, account = Converted(old)
        H.same({ TickedOf(own.Ada), own.Ada.tableInvestPicks }, { NEW_TRIGGERS, 5 }, what .. "Ada: the new defaults, the rest untouched")
        H.eq(TickedOf(own.Bee), "Scan Mail Character Late", what .. "Bee's choice stays")
        H.eq(TickedOf(own.Cid), NEW_TRIGGERS, what .. "Cid read the old defaults")
        H.same(own.Dee, { tableInvestPicks = 4 }, what .. "Dee: nothing written, she reads the account's")
        H.same({ own.Eve, TickedOf(account) }, { "broken", NEW_TRIGGERS }, what .. "the account's")
        -- the account's changed: a character's old defaults are converted, what he read of the account's is kept
        own, account = Converted("Feed Buy")
        H.same({ TickedOf(account), TickedOf(own.Ada), TickedOf(own.Cid) },
            { "Feed Buy Character Late", NEW_TRIGGERS, "Scan Feed Buy Character Late" }, what .. "Cid: his own scan, the account's feed and purchases")
    end
end)

-- FRV-126: the Picks row's Profit (the % of a unit's cost, default 10 and checked; the amount, default 1g, unchecked)
-- and the two dropdowns of the settings panel (Invest: "both" by default, Profit: "either")
H.test("settings: Profit and the two logic settings start at their defaults", function()
    local s = Load(nil).GetSettings()
    H.eq(s.tableProfitPct, 10, "Profit %: 10")
    H.eq(s.tableProfitPctOn, true, "the % checked")
    H.eq(s.tableProfitAmount, 10000, "the amount pre-filled with 1g (FRV-635: of a whole pick)")
    H.eq(s.tableProfitManual, false, "the amount unchecked")
    H.eq(s.tableProfitLogic, "either", "Profit: one is enough")
    H.eq(s.tableInvestPctOn, true, "Invest %: checked")
    H.eq(s.tableInvestManual, false, "Invest amount: unchecked")
    H.eq(s.tableInvestLogic, "both", "Invest: the smaller budget")
end)

-- Rule: the Invest pair was one choice before FRV-126 (tableInvestManual alone): that choice stays, the % or the
-- amount; a pair with neither box checked gets its %; a logic that is neither "either" nor "both" its default; the
-- Profit numbers load in range (% 0 to 999, the amount up to 999g 99s 99c)
H.test("settings: a saved Invest choice stays, a pair never loads with no box checked", function()
    local s = Load({ settings = { tableInvestManual = true, tableInvestAmount = 50000 } }).GetSettings()
    H.same({ s.tableInvestPctOn, s.tableInvestManual }, { false, true }, "the amount set by hand stays the budget alone")
    s = Load({ settings = { tableInvestManual = false } }).GetSettings()
    H.same({ s.tableInvestPctOn, s.tableInvestManual }, { true, false }, "the % stays the budget alone")
    s = Load({ settings = { tableInvestPctOn = false, tableInvestManual = false, tableProfitPctOn = false } }).GetSettings()
    H.same({ s.tableInvestPctOn, s.tableInvestManual }, { true, false }, "Invest: neither checked, the % again")
    H.same({ s.tableProfitPctOn, s.tableProfitManual }, { true, false }, "Profit: neither checked, the % again")
    s = Load({ settings = { tableInvestPctOn = true, tableInvestManual = true, tableProfitManual = true } }).GetSettings()
    H.same({ s.tableInvestPctOn, s.tableInvestManual }, { true, true }, "both checked stay")
    H.same({ s.tableProfitPctOn, s.tableProfitManual }, { true, true }, "Profit: both checked")
    s = Load({ settings = { tableInvestLogic = "x", tableProfitLogic = 3 } }).GetSettings()
    H.same({ s.tableInvestLogic, s.tableProfitLogic }, { "both", "either" }, "broken logic: the defaults")
    s = Load({ settings = { tableInvestLogic = "either", tableProfitLogic = "both" } }).GetSettings()
    H.same({ s.tableInvestLogic, s.tableProfitLogic }, { "either", "both" }, "saved choices stay")
    -- Exclude already listed items (FRV-1087): all by default, for saved data from before it and a broken value too
    for _, case in ipairs({ { nil, "all" }, { "any", "any" }, { "both", "all" }, { 3, "all" } }) do
        H.eq(Load({ settings = { tableListedLogic = case[1] } }).GetSettings().tableListedLogic, case[2], "thresholds: " .. tostring(case[1]))
    end
    s = Load({ settings = { tableProfitPct = 5000, tableProfitAmount = -4 } }).GetSettings()
    H.same({ s.tableProfitPct, s.tableProfitAmount }, { 999, 0 }, "clamped")
    s = Load({ settings = { tableProfitPct = 0, tableProfitAmount = 2500.7 } }).GetSettings()
    H.same({ s.tableProfitPct, s.tableProfitAmount }, { 0, 2500 }, "0% may be saved, whole copper")
end)

-- Rule: a click on a box of a pair checks or unchecks it; unchecking the last checked box is refused, both may be checked
H.test("settings: the last checked box of a pair stays checked, both may be checked", function()
    local FM = Load(nil)
    for _, id in ipairs({ "invest", "profit" }) do
        local pair = FM.PICK_PAIRS[id]
        local s = { [pair.pct] = true, [pair.manual] = false }
        H.eq(FM.PicksToggle(s, id, "pct"), false, id .. ": unchecking the only checked box is refused")
        H.same({ s[pair.pct], s[pair.manual] }, { true, false }, id .. ": it stays checked")
        H.eq(FM.PicksToggle(s, id, "manual"), true, id .. ": the amount checked too")
        H.same({ s[pair.pct], s[pair.manual] }, { true, true }, id .. ": both checked")
        H.eq(FM.PicksToggle(s, id, "pct"), true, id .. ": the % unchecked")
        H.same({ s[pair.pct], s[pair.manual] }, { false, true }, id .. ": the amount alone")
        H.eq(FM.PicksToggle(s, id, "manual"), false, id .. ": the amount is the last one, refused")
        H.same({ s[pair.pct], s[pair.manual] }, { false, true }, id .. ": still the amount alone")
    end
end)

-- FRV-558, FRV-559: a pair of settings as a rule, and which of its controls the settings page greys
H.test("settings: a % and amount pair as a rule; its greyed controls", function()
    local FM = Load(nil)
    local s = FM.GetSettings()
    H.same(FM.SettingRule(s, "tableMinCraft"), { pct = 10 }, "the default: 10% alone")
    s.tableMinCraftAmountOn, s.tableMinCraftAmount = true, 25
    H.same(FM.SettingRule(s, "tableMinCraft"), { pct = 10, amount = 25, logic = "higher" }, "both: the logic too")
    s.tableMinCraftPctOn = false
    H.same(FM.SettingRule(s, "tableMinCraft"), { amount = 25 }, "the amount alone")
    s.tableMinCraftAmountOn = false
    H.same(FM.SettingRule(s, "tableMinCraft"), {}, "neither: no minimum")
    s.tableMinCraftPctOn, s.tableMinCraftAmountOn, s.tableMinCraftLogic = true, true, "sum"
    H.eq(FM.SettingRule(s, "tableMinCraft").logic, "sum", "its logic")
    -- the inputs live while their box is checked, the dropdown while both are; the boxes always
    s.tableMinFlipPctOn, s.tableMinFlipAmountOn = true, false
    H.same({ FM.SettingPairLive(s, "tableMinFlip", "pctOn"), FM.SettingPairLive(s, "tableMinFlip", "pct"),
        FM.SettingPairLive(s, "tableMinFlip", "amountOn"), FM.SettingPairLive(s, "tableMinFlip", "amount"),
        FM.SettingPairLive(s, "tableMinFlip", "logic") }, { true, true, true, false, false }, "the % alone")
    s.tableMinFlipAmountOn = true
    H.same({ FM.SettingPairLive(s, "tableMinFlip", "amount"), FM.SettingPairLive(s, "tableMinFlip", "logic") },
        { true, true }, "both: the dropdown too")
    s.tableMinFlipPctOn = false
    H.same({ FM.SettingPairLive(s, "tableMinFlip", "pct"), FM.SettingPairLive(s, "tableMinFlip", "logic") },
        { false, false }, "the amount alone")
end)

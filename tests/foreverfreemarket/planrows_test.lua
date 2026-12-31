-- ForeverFreeMarket trade/calc/: a new plan on the rows shown (FRV-565).
-- Rules:
--   * a plan asked for alone (the first view of Picks; until FRV-673 a changed input, too) makes only the plan: the pass
--     starts at your set picks' rows (step 12) and keeps the rows of the pass before, while everything those rows are made
--     of is as it was at that pass's start. Its rows and its plan are those of a whole pass at the same moment
--   * what the rows are made of (FM.RowsSignature): the realm's data and its snapshot, the character, the recipes and
--     vendors, the counters of your listings, posts, sale mails, recipes, visits, reputation, the market's data and
--     the item data the client had not loaded, the units of yours the rows asked for (the turn-ins of a reputation route),
--     the step of the time and the settings of FM.ROW_SETTINGS, by value. One of them changed: the whole pass
--   * the step of the time (FM.RowsStep, FRV-767; until 1.209 the rows stood 10 minutes): it changes when a scan leaves one
--     of the windows the rows count over (8, 12, 24, 72 hours) and with the day
--   * the steps before the plan read no other setting than those of FM.ROW_SETTINGS, and each of those
--   * Refresh, a new snapshot and what a game event asks for compute everything, whatever changed (mail, bags, a purchase
--     and a craft: holdingsplan_test.lua)
--   * a request while a pass runs: tradequeue_test.lua
--   * a setting the rows do not read and an AH search raise FM.dataVersion (the tooltips' and windows' caches) but not
--     FM.RowsVersion
--   * the loader waits 0.5 s for a plan made alone, 0.2 s for a whole pass

local H = require("harness")
local M = require("passmarket")

-- The market with its first pass made; ms: a clock for the timing, which tells the steps that ran (core/Timing.lua)
local function Load(files)
    local FM, env = M.Load(files)
    local ms = 0
    env.debugprofilestop = function()
        ms = ms + 1
        return ms
    end
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    return FM, env
end

-- The first step the last pass ran, and whether it kept the rows
local function Ran(FM)
    local record = FM.TimingLast("pass")
    local first
    for _, s in ipairs(record.steps) do first = math.min(first or s[1], s[1]) end
    return first, record.flags:find("k", 1, true) ~= nil
end

-- The minute the AddOn counts a moment as
local function Minutes(FM, seconds)
    return math.floor((seconds - FM.EPOCH) / 60)
end

local function Kept(FM, what)
    H.same({ Ran(FM) }, { 12, true }, what .. ": only the plan")
end

local function Whole(FM, what)
    H.same({ Ran(FM) }, { 1, false }, what .. ": everything")
end

-- Your inputs of the plan, as the window and the settings page change them
local INPUTS = {
    { "a filter of the Picks dialog", function(FM) FM.FilterSet("picks").learn = false end, true },
    { "Exclude vendor flips", function(FM) FM.FilterSet("picks").noVendor = true end, true },
    { "the profession", function(FM) FM.GetSettings().tableProf = "LW" end },
    { "your character", function(FM) FM.GetSettings().tableChar = "all" end },
    { "the picks count", function(FM)
        FM.GetSettings().tablePicksDynamic = false
        FM.GetSettings().tableInvestPicks = 1
    end },
    { "the gold to spend", function(FM) FM.GetSettings().tableInvestPct = 5 end },
    { "the minimum profit", function(FM) FM.GetSettings().tableProfitPct = 900 end },
    { "the formula", function(FM) FM.GetSettings().tablePicksFormula = "pph" end },
    { "an ignored item", function(FM) FM.SetExcluded(M.VEST, true) end },
    { "a rarity", function(FM) FM.GetSettings().tableRarities = { picks = { [1] = false } } end },
    { "a pick of your own", function(FM, env)
        FM.SaveSetPick(M.SPICE, { n = 4, from = "vendor", added = true, pos = 1, at = env.clock, since = env.clock })
    end },
    { "an amount of a flip", function(FM, env) FM.SaveSetPick(M.CLOTH, { n = 3, from = "flip", pos = 1, at = env.clock }) end },
}

H.test("plan on kept rows: every Picks input makes only the plan, the same rows and plan as a whole pass", function()
    for _, input in ipairs(INPUTS) do
        local texts = {}
        for i = 1, 2 do
            local FM, env = Load()
            env.clock = env.clock + 90
            input[2](FM, env)
            FM.ViewChanged()
            FM.RequestPass(i == 2 and "refresh" or "inputs")
            M.Settle(FM, env)
            if i == 1 then Kept(FM, input[1]) else Whole(FM, input[1]) end
            texts[i] = M.Text(FM, FM.trade)
        end
        H.eq(texts[1] == texts[2], true, input[1] .. ": the rows and the plan of a whole pass")
    end
end)

H.test("plan on kept rows: one input after another, unfrozen and added picks, the rows stay what a whole pass makes", function()
    local texts = {}
    for i = 1, 2 do
        local FM, env = Load()
        for _, input in ipairs(INPUTS) do
            env.clock = env.clock + 20
            input[2](FM, env)
            FM.RequestPass(i == 2 and "refresh" or "inputs")
            M.Settle(FM, env)
        end
        local pick = FM.trade.picks[1]
        H.eq(FM.FreezePick(pick.key), true, "a pick frozen")
        M.Settle(FM, env)
        H.AutoRefresh(FM, true) -- Auto-refresh: unfreezing plans again
        env.clock = env.clock + 20
        FM.UnfreezePick(pick.key)
        M.Settle(FM, env)
        if i == 1 then
            Kept(FM, "unfrozen")
        else
            FM.RequestPass("refresh")
            M.Settle(FM, env)
        end
        texts[i] = {}
        for _, field in ipairs({ "crafts", "past", "learn", "vendor", "flips", "setRows" }) do
            texts[i][field] = M.Text(FM, { [field] = FM.trade[field] })
        end
    end
    H.same(texts[1], texts[2], "the rows")
end)

H.test("plan on kept rows: your own pace stays with the rows it is on (FRV-787)", function()
    local FM, env = Load()
    local seen = { items = 6, sold = 60, rule = 120 }
    FM.OwnPaceNow = function() return 0.5, seen end
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    H.same({ FM.trade.ownPace, FM.trade.ownPaceOf }, { 0.5, seen }, "measured by a whole pass")
    env.clock = env.clock + 60
    FM.GetSettings().tableInvestPct = 5
    FM.RequestPass("inputs")
    M.Settle(FM, env)
    Kept(FM, "a new plan")
    H.same({ FM.trade.ownPace, FM.trade.ownPaceOf }, { 0.5, seen }, "kept by a plan alone")
end)

H.test("plan on kept rows: the plan is one like any other", function()
    local FM, env = Load()
    local before, plans = FM.trade, #(FM.R().plans or {})
    local followed
    FM.SnipeFollowPlan = function(_, at) followed = at end
    env.clock = env.clock + 60
    FM.GetSettings().tableInvestPct = 5
    FM.RequestPass("inputs")
    M.Settle(FM, env)
    Kept(FM, "a new plan")
    local trade = FM.trade
    H.eq(trade ~= before and trade.crafts == before.crafts, true, "a new result with the same rows")
    H.same({ trade.pickAt, trade.pickNow, trade.pickT }, { env.clock, env.clock, trade.t }, "made now, of this snapshot")
    H.eq(followed, trade.pickAt, "the sniper follows it")
    H.eq(#(FM.R().plans or {}) > plans, true, "the plan log has it")
    H.eq(trade.vendorFlips, nil, "the Vendor flips are made anew from the rows")
    H.eq(trade.rowsAt, before.rowsAt, "the rows keep their time")
end)

-- What the rows are made of, each part changed on its own
local PARTS = {
    realm = function(FM)
        local other = {}
        for k, v in pairs(FM.R()) do other[k] = v end
        FM.R = function() return other end
    end,
    last = function(FM)
        local last = FM.R().last
        FM.R().last = { t = last.t, fp = last.fp } -- another snapshot of the same second
    end,
    t = function(FM) FM.R().last.t = FM.R().last.t + 1 end,
    char = function(FM) FM.PlayerName = function() return "Bankalt" end end,
    sources = function(FM) FM.sources = nil end,
    data = function(FM) FM.dataVersion = FM.dataVersion + 1 end,
    listings = function(FM) FM.listingsVersion = (FM.listingsVersion or 0) + 1 end,
    posts = function(FM) FM.postsVersion = (FM.postsVersion or 0) + 1 end,
    sales = function(FM) FM.R().invoices = { "a sale mail" } end,
    held = function(FM) FM.trade.rowsOf.held["|" .. M.LEATHER] = 7 end, -- the rows asked for a leather you held 7 of
    step = function(FM) FM.R().scans = { "r" .. FM.Stamp(FM.Now() - 80 * 3600) .. ",fm" } end, -- a scan out of every window
    recipes = function(FM) FM.recipesVersion = (FM.recipesVersion or 0) + 1 end,
    visits = function(_, env) env.FireEvent("TRAINER_SHOW") end,
    reputation = function(FM, env)
        local reaction = 5
        env.C_Reputation = { GetNumFactions = function() return 1 end,
            GetFactionDataByIndex = function() return { name = "Timbermaw Hold", reaction = reaction, factionID = 576 } end }
        FM.FactionStanding("Timbermaw Hold") -- (as the rows read it)
        reaction = 6
        env.FireEvent("UPDATE_FACTION")
        env.clock = env.clock + 2 -- (its numbers are read then: reputation_test.lua)
    end,
    spec = function(FM, env)
        FM.CharacterSpecs = function() return { [10660] = true }, { 10660 } end
        local request = FM.RequestPass
        FM.RequestPass = function() end
        env.FireEvent("SPELLS_CHANGED")
        for _ = 1, 4 do env.FlushTimers() end -- it counts once it lasts (FRV-633)
        FM.RequestPass = request
    end,
    items = function(FM, env)
        FM.AwaitAnswer(2001, function() return true end)
        env.FireEvent("ITEM_DATA_LOAD_RESULT", 2001, true)
    end,
    stockOtherChars = function(FM) FM.GetSettings().stockOtherChars = false end,
    tableMatRefHours = function(FM) FM.GetSettings().tableMatRefHours = 4 end,
    tableTimePct = function(FM) FM.GetSettings().tableTimePct = 5 end,
    tableCircPct = function(FM) FM.GetSettings().tableCircPct = 10 end,
    tableFirstPct = function(FM) FM.GetSettings().tableFirstPct = 8 end,
}

H.test("plan on kept rows: any part of what the rows are made of changed computes everything", function()
    local probe = Load()
    local n = 0
    for name in pairs(probe.RowsSignature()) do
        H.eq(type(PARTS[name]), "function", "a change for the part " .. name)
        n = n + 1
    end
    H.eq(n, 21, "every part (one that is nil counts as missing)")
    for name, change in pairs(PARTS) do
        local FM, env = Load()
        H.eq(FM.RowsStand(FM.trade, env.clock), true, "the rows stand")
        change(FM, env)
        H.eq(FM.RowsStand(FM.trade, env.clock), false, name .. " changed")
        FM.RequestPass("inputs")
        M.Settle(FM, env)
        Whole(FM, name)
        -- its record names the part (FRV-866); the realm's own change brings the counter of its data along
        H.eq(FM.TimingLast("pass").moved, name, "/ffm perf's record names what had changed")
        H.eq(FM.TIMING_MOVED[name] ~= nil or name:find("^%l+%u") ~= nil, true, name .. ": in words, or a setting by its name")
        FM.RequestPass("inputs")
        M.Settle(FM, env)
        Kept(FM, name .. " as it is now")
        H.eq(FM.TimingLast("pass").moved, "", "rows kept: nothing to name")
    end
end)

H.test("plan on kept rows: the rows stand until a scan leaves a window they count over or a day begins", function()
    local FM, env = Load()
    -- the realm's scans, by their minutes ago
    local function Scans(...)
        local scans = {}
        for i, ago in ipairs({ ... }) do scans[i] = "r" .. FM.Stamp(env.clock - ago * 60) .. ",fm" end
        FM.R().scans = scans
    end
    local start = env.clock
    Scans(73 * 60, 72 * 60 - 30, 24 * 60 - 50, 12 * 60 - 70, 8 * 60 - 90, 10)
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    -- each minute of two hours: the rows stand exactly while no scan crosses a window's edge
    local steps, was = {}, FM.RowsStep(Minutes(FM, env.clock))
    for minute = 1, 120 do
        local step = FM.RowsStep(Minutes(FM, start + minute * 60))
        if step ~= was then steps[#steps + 1] = minute end
        was = step
    end
    H.same(steps, { 30, 31, 50, 70, 90 }, "the 72 hours (their last minute counts whole), 24, 12 and 8 hours")
    env.clock = start + 29 * 60 + 59
    H.eq(FM.RowsStand(FM.trade, env.clock), true, "just under half an hour")
    FM.RequestPass("inputs")
    M.Settle(FM, env)
    Kept(FM, "half an hour old")
    env.clock = start + 30 * 60
    H.eq(FM.RowsStand(FM.trade, env.clock), false, "a scan left the 72 hours")
    FM.RequestPass("inputs")
    M.Settle(FM, env)
    Whole(FM, "after it")
    H.eq(FM.RowsStand(FM.trade, env.clock - 1), false, "a clock set back")
    H.eq(FM.RowsStep(Minutes(FM, start - 11 * 60)) ~= FM.RowsStep(Minutes(FM, start - 10 * 60)), true, "a scan still to come")
    -- without a scan the day alone counts
    FM.R().scans = nil
    local day = FM.UsualDay(start)
    local midnight = start
    while FM.UsualDay(midnight) == day do midnight = midnight + 60 end
    H.eq(FM.RowsStep(Minutes(FM, midnight - 60)) == FM.RowsStep(Minutes(FM, start)), true, "the same day")
    H.eq(FM.RowsStep(Minutes(FM, midnight)) ~= FM.RowsStep(Minutes(FM, midnight - 60)), true, "the next one")
end)

H.test("plan on kept rows: rows of a failed pass, of none or of an empty one do not stand", function()
    local FM, env = Load()
    H.eq(FM.RowsStand(FM.trade, env.clock), true, "the rows")
    FM.trade.err = "an error"
    H.eq(FM.RowsStand(FM.trade, env.clock), false, "a pass that failed")
    H.eq(FM.RowsStand({ empty = true }, env.clock), false, "no numbers")
    H.eq(FM.RowsStand(nil, env.clock), false, "none yet")
    -- the record of a pass that asks says which (FRV-866)
    local function Why(trade, now)
        local run = FM.TimingStart("pass", "inputs")
        FM.RowsStand(trade, now, nil, run)
        FM.TimingDone(run)
        return FM.TimingLast("pass").moved
    end
    H.same({ Why(FM.trade, env.clock), Why({ empty = true }, env.clock), Why(nil, env.clock) }, { "error", "none", "none" }, "why not")
    FM.trade.err = nil
    H.same({ Why(FM.trade, env.clock), Why(FM.trade, FM.trade.rowsAt - 1) }, { "", "later" }, "they stand; a clock set back")
end)

H.test("plan on kept rows: Refresh, a new snapshot and a game event's pass compute everything", function()
    local FM, env = Load()
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    Whole(FM, "Refresh")
    FM.RequestPass("skill")
    M.Settle(FM, env)
    Whole(FM, "an event")
    FM.OnDeepScanSaved("feed")
    M.Settle(FM, env)
    Whole(FM, "a feed import")
    H.eq(FM.TimingLast("pass").why, "feed", "for it")
end)

H.test("plan on kept rows: the steps before the plan read the settings of FM.ROW_SETTINGS and no others", function()
    local FM, env = M.Load()
    -- how far the pass is: the step it is in (the same table FM.TradeProgress reads)
    local pass
    for i = 1, 20 do
        local name, value = debug.getupvalue(FM.TradeProgress, i)
        if name == "pass" then pass = value end
    end
    H.eq(type(pass), "table", "the pass's progress")
    local real, read = FM.GetSettings, {}
    FM.GetSettings = function()
        local settings = real()
        return setmetatable({}, { __newindex = settings, __index = function(_, key)
            if FM.TradeBusy() and pass.step >= 1 and pass.step < 12 then read[key] = true end
            return settings[key]
        end })
    end
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    H.eq(#FM.trade.crafts > 0 and #FM.trade.learn > 0 and #FM.trade.vendor > 0 and #FM.trade.flips > 0, true, "every step had work")
    local known = {}
    for _, key in ipairs(FM.ROW_SETTINGS) do known[key] = true end
    H.same(read, known, "a setting read there belongs to FM.ROW_SETTINGS (trade/calc/Triggers.lua), or a changed one keeps old rows")
end)

H.test("plan on kept rows: an AH search keeps the rows, the Flip rows follow it as in a whole pass", function()
    local texts = {}
    for i = 1, 2 do
        local FM, env = Load()
        env.clock = env.clock + 30
        local rows, data = FM.RowsVersion(), FM.dataVersion
        FM.SearchLive(M.CLOTH, { { aid = 1, qty = 2, buyout = 8000, left = 3600, owner = "?" },
            { aid = 2, qty = 55, buyout = 550000, left = 3600, owner = "?" } }, true, "c")
        FM.ViewChanged() -- the record of the search, saved (scan/Search.lua)
        H.same({ FM.RowsVersion(), FM.dataVersion }, { rows, data + 1 }, "the windows read again, the rows need not")
        FM.RequestPass(i == 2 and "refresh" or "inputs")
        M.Settle(FM, env)
        if i == 1 then Kept(FM, "after a search") end
        H.eq(FM.trade.flips[1] and FM.trade.flips[1].units, 2, "the flip of the 2 units left")
        texts[i] = M.Text(FM, FM.trade)
    end
    H.eq(texts[1] == texts[2], true, "the rows and the plan of a whole pass")
end)

H.test("plan on kept rows: item data the rows lacked counts once it is there", function()
    local FM, env = Load()
    local function News() return true end
    FM.AwaitAnswer(2001, News)
    env.FireEvent("GET_ITEM_INFO_RECEIVED", 2002, true)
    H.eq(FM.RowsStand(FM.trade, env.clock), true, "another item's")
    env.FireEvent("GET_ITEM_INFO_RECEIVED", 2001, false)
    H.eq(FM.RowsStand(FM.trade, env.clock), true, "an item the client does not have")
    FM.AwaitAnswer(2001, News)
    env.FireEvent("GET_ITEM_INFO_RECEIVED", 2001, true)
    H.eq(FM.RowsStand(FM.trade, env.clock), false, "its data came")
    -- who asks: a row without its deposit, an item listed low that may be a single one
    FM, env = M.Load()
    local known = false
    env.C_Item.GetItemInfo = function(id) if known then return "Item " .. id, nil, 1, 1, 0, "", "", 20, "", nil, 40 end end
    env.C_Item.GetItemMaxStackSizeByID = function() return known and 20 or nil end
    FM.RequestPass("inputs")
    M.Settle(FM, env)
    H.eq(FM.RowsStand(FM.trade, env.clock), true, "the rows as they are")
    known = true
    env.FireEvent("ITEM_DATA_LOAD_RESULT", tonumber(M.BELT), true)
    H.eq(FM.RowsStand(FM.trade, env.clock), false, "the belt's data came: its row has a deposit now")
end)

H.test("plan on kept rows: the loader waits 0.5 s for a plan alone, 0.2 s for a whole pass", function()
    local files = {}
    for i, file in ipairs(M.FILES) do files[i] = file end
    files[#files + 1] = H.MARKET_TABLE
    local FM, env = Load(files)
    local function DueAfter(seconds)
        local start = env.clock
        env.clock = start + seconds
        local due = FM.TableBusyDue("picks")
        env.clock = start
        return due
    end
    FM.RequestPass("inputs")
    env.NextTimer() -- (it starts in the frame after the one that asked, FRV-867)
    H.eq(FM.TradeBusyDelay(), 0.5, "a plan on the rows kept")
    H.same({ DueAfter(0.25), DueAfter(0.49), DueAfter(0.51) }, { false, false, true }, "its loader")
    M.Settle(FM, env)
    H.eq(FM.TradeBusyDelay(), nil, "nothing runs")
    env.clock = env.clock + 1
    FM.RequestPass("refresh")
    H.same({ FM.TradeBusyDelay(), DueAfter(0.19), DueAfter(0.21) }, { nil, false, true }, "a whole pass: 0.2 s")
end)

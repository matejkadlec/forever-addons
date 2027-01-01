-- ForeverFreeMarket trade/PickState.lua: the plan saved at logout and shown again by the next session (FRV-633).
-- Rules:
--   * with the trigger "Game reload or login" ticked (as here; else: triggers_test.lua, heldplan_test.lua) a /reload or a
--     restart shows the plan it was saved with, pick for pick, its time included, when no data it reads changed: the snapshot, what the realm's characters bought,
--     crafted, sold, posted, hold and have listed, the character's gold, the AddOn's version. Each of them changed alone:
--     a new plan
--   * Picks' inputs, filters, rarities, ignored items and settings make none: the plan stays, the change waits (FRV-673)
--   * a change of the zone or the map and entering the world make no new plan
--   * a frozen pick is as saved in every case, and survives a new plan
--   * Refresh makes a new one; one still being made at logout leaves the plan shown to be saved (FRV-721)
--   * the plan's steps read no setting that FM.PLAN_SETTINGS and FM.ROW_SETTINGS lack

local H = require("harness")
local M = require("passmarket")

-- A session on the realm's saved data (nil: a new player's) with the pass after login; gold: the purse
local function Session(saved, opt)
    opt = opt or {}
    local FM, env = M.Load(nil, saved and function(env) env.ForeverMarketDB = saved end or nil)
    if saved and saved.realms then -- (M.Load puts the market's start state back: the saved one counts)
        for key, value in pairs(opt.keep) do FM.R()[key] = value end
    end
    env.clock = opt.clock or env.clock
    if opt.before then opt.before(FM, env) end
    env.FireEvent("PLAYER_LOGIN")
    if opt.after then opt.after(FM, env) end
    FM.RequestPass("login")
    M.Settle(FM, env)
    return FM, env
end

-- The saved data as the file holds it: a copy, as a /reload reads it
local function Copy(v)
    if type(v) ~= "table" then
        assert(type(v) ~= "function" and not (type(v) == "number" and (v ~= v or v == math.huge)), "not saved: " .. tostring(v))
        return v
    end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end

-- The plan shown without the rows its picks link to (each session's own) and the counters that start again with it
local function Plan(FM)
    local out = {}
    for _, field in ipairs(FM.PICK_FIELDS) do out[field] = FM.FrozenCopy(FM.trade[field]) end
    out.pickListings, out.pickStock, out.pickRecipes, out.pickMoved = nil, nil, nil, nil
    return out
end

-- A line at the end of a log of the realm
local function Log(FM, name, line)
    local r = FM.R()
    r[name] = r[name] or {}
    r[name][#r[name] + 1] = line
end

-- Logs out and in again; before: changes the saved data as another session would; after: this session, before Picks is
-- opened. The plan the second session shows and the first one's
local function Again(FM, env, before, after)
    local was = { plan = Plan(FM), at = FM.trade.pickAt }
    env.FireEvent("PLAYER_LOGOUT")
    local db = Copy(env.ForeverMarketDB)
    local r = Copy(FM.R())
    local next, env2 = Session(db, { keep = r, clock = env.clock, before = before, after = after })
    next.was = was
    return next, env2
end

local function Same(FM, what)
    H.eq(FM.trade.pickAt, FM.was.at, what .. ": the plan of before, its time")
    H.same(Plan(FM), FM.was.plan, what .. ": its every number")
end

local function New(FM, what)
    H.eq(FM.trade.pickAt ~= FM.was.at, true, what .. ": a new plan")
    H.eq(type(FM.trade.picks[1]), "table", "with picks")
end

-- A first session with its plan, an hour of game time before the next one
local function First(setup)
    local FM, env = Session(nil, { before = setup })
    H.eq(#FM.trade.picks > 1, true, "a plan of several picks")
    return FM, env
end
local function Later(_, env) env.clock = env.clock + 3600 end

H.test("saved plan: a /reload and a restart show the plan as it was", function()
    local FM, env = First()
    for i = 1, 3 do
        FM, env = Again(FM, env, Later)
        Same(FM, "session " .. i)
        for _, p in ipairs(FM.trade.picks) do
            -- (the flip, out of scope: its prices are too old for a Flip row an hour later)
            local want = p.kind ~= "flip" and p.key or false
            H.eq(type(p.row) == "table" and p.row.key, want, p.kind .. ": the row its tooltip reads is this pass's")
        end
        H.eq(FM.R().savedPlans, nil, "shown: the saved copy is over")
    end
end)

H.test("saved plan: the second the logout writes into a post's line is no change (FRV-893)", function()
    local FM, env = First()
    local r = FM.R()
    local line = table.concat({ FM.Stamp(), FM.PlayerName(), "201", FM.Enc(1), FM.Enc(5000), "2", "i" }, ",")
    r.posts[#r.posts + 1] = line
    FM.ledger.NotePost(nil, line)
    FM = Again(FM, env)
    H.eq(#FM.Split(FM.R().posts[#FM.R().posts], ","), 11, "written")
    Same(FM, "the next session")
end)

H.test("saved plan: a session that never opens the marketplace hands it on", function()
    local FM, env = First()
    local at, plan = FM.trade.pickAt, Plan(FM)
    env.FireEvent("PLAYER_LOGOUT")
    local r = Copy(FM.R())
    local second, env2 = M.Load()
    for key, value in pairs(r) do second.R()[key] = value end
    env2.FireEvent("PLAYER_LOGIN")
    env2.FireEvent("PLAYER_LOGOUT")
    local third = Session(Copy(env2.ForeverMarketDB), { keep = Copy(second.R()) })
    H.eq(third.trade.pickAt, at, "its time")
    H.same(Plan(third), plan, "its numbers")
end)

-- What a plan reads, each changed alone
local CHANGES = {
    { "a newer snapshot", function(FM) FM.R().last.t = FM.R().last.t + 900 end },
    { "a purchase of another character", function(FM) Log(FM, "buys", "1797318675,7392,10,900,Bankalt") end },
    { "its crafts", function(FM) Log(FM, "crafts", "1797318675,2001,1,1,Bankalt,2001,") end },
    { "its sale", function(FM) Log(FM, "invoices", "a,Bankalt,seller,Belt,,1,1,1,1,1") end },
    { "its bags", function(FM) FM.R().bags.Bankalt = "a|5pc:5:5" end },
    { "its auctions", function(FM) FM.R().owned.Bankalt = { v = 2, t = 1, list = "abc:2001:3:rs:s:1" } end },
    { "your gold", function(FM) FM.R().goldLast.Tester = { copper = 77, t = 1 } end },
    { "another version", function(FM) FM.GetVersion = function() return "9.9.9" end end },
}
-- and what you change yourself
local SETTINGS = {
    { "a filter", function(FM) FM.FilterSet("picks").noVendor = true end },
    { "a Picks input", function(FM) FM.GetSettings().tableProfitPct = 12 end },
    { "a rarity", function(FM) FM.SetTableRarity("picks", 0, false) end },
    { "an ignored item", function(FM) FM.SetExcluded("912", true) end },
    { "a setting of the rows", function(FM) FM.GetSettings().tableCircPct = 20 end },
}

H.test("saved plan: every change of the data it reads makes a new plan", function()
    for _, change in ipairs(CHANGES) do
        local FM, env = First()
        New((Again(FM, env, function(FM2, env2)
            Later(FM2, env2)
            change[2](FM2, env2)
        end)), change[1])
    end
end)

H.test("saved plan: what you change yourself waits for the next plan, before the /reload and before Picks is opened (FRV-673)", function()
    for _, change in ipairs(SETTINGS) do
        for i = 1, 2 do
            local FM, env = First()
            if i == 1 then change[2](FM, env) end
            FM = Again(FM, env, Later, i == 2 and change[2] or nil)
            Same(FM, change[1])
            H.eq(FM.PlanWaits(), "settings changed", change[1] .. ": it waits")
        end
    end
end)

H.test("saved plan: what another character only read again is no change", function()
    local FM, env = First(function(FM)
        FM.R().bags.Bankalt = "a|5pc:5:5"
        FM.R().owned.Bankalt = { v = 2, t = 1, list = "abc:2001:3:rs:s:1,abd:2002:1:rs:s:2" }
    end)
    FM = Again(FM, env, function(FM2, env2)
        Later(FM2, env2)
        FM2.R().bags.Bankalt = "b|5pc:5:5"
        FM2.R().owned.Bankalt = { v = 2, t = 9, list = "abd:2002:1:rs:m:2,abc:2001:3:rs:m:1" }
    end)
    Same(FM, "read again")
end)

H.test("saved plan: your own purchases and bags wait for Refresh after a /reload too", function()
    local FM, env = First()
    env.clock = env.clock + 60
    Log(FM, "buys", env.clock .. ",7392,10,900,Tester")
    FM.stockVersion = FM.stockVersion + 1
    local at = FM.trade.pickAt
    FM = Again(FM, env, Later)
    H.eq(FM.trade.pickAt, at, "the plan stays")
    H.eq(FM.trade.pickStock ~= FM.stockVersion, true, "and Refresh's tooltip still says your bags changed")
end)

H.test("saved plan: the first look at your bags is no change of them", function()
    local FM, env = First()
    FM = Again(FM, env, Later)
    H.eq(FM.trade.pickStock, FM.stockVersion, "as planned")
    FM.CheckStock()
    H.eq(FM.trade.pickStock, FM.stockVersion, "the first look found what was there")
end)

H.test("saved plan: entering the world and a change of the zone make no new plan", function()
    local FM, env = First()
    local at, plans = FM.trade.pickAt, 0
    local plan = FM.RequestPass
    FM.RequestPass = function(...) plans = plans + 1 return plan(...) end
    for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED_INDOORS",
        "PLAYER_LEAVING_WORLD", "SPELLS_CHANGED", "SKILL_LINES_CHANGED", "BAG_UPDATE_DELAYED" }) do
        env.FireEvent(event, false, false)
        M.Settle(FM, env)
        H.same({ plans, FM.trade.pickAt }, { 0, at }, event)
    end
end)

H.test("saved plan: a frozen pick is the same after a /reload and after a new plan", function()
    local FM, env = First()
    local key = FM.trade.picks[1].key
    H.eq(FM.FreezePick(key), true, "frozen")
    local function Frozen(FM2)
        for _, p in ipairs(FM2.trade.picks) do
            if p.key == key then return { p.frozen, p.amount, p.invest, table.concat(p.steps or {}, "/") } end
        end
    end
    local was = Frozen(FM)
    FM, env = Again(FM, env, Later)
    Same(FM, "with a frozen pick")
    H.same(Frozen(FM), was, "after a /reload")
    H.eq(FM.UnfreezePick(key), true, "still yours to unfreeze")
    M.Settle(FM, env)
    H.eq(FM.FreezePick(key), true, "and to freeze")
    FM, env = Again(FM, env, function(FM2, env2)
        Later(FM2, env2)
        CHANGES[1][2](FM2, env2)
    end)
    New(FM, "a newer snapshot")
    H.same(Frozen(FM), was, "after a new plan")
    -- its saved copy gone (another session unfroze it): the plan that still has it does not stand
    New((Again(FM, env, function(FM2, env2)
        Later(FM2, env2)
        FM2.SaveFrozenPick(key, nil)
    end)), "unfrozen meanwhile")
end)

H.test("saved plan: Refresh makes a new one; the plan shown is saved also while the next is being made", function()
    local FM, env = First()
    local at = FM.trade.pickAt
    env.FireEvent("PLAYER_LOGOUT")
    local second, env2 = M.Load()
    for key, value in pairs(Copy(FM.R())) do second.R()[key] = value end
    env2.clock = env2.clock + 60
    env2.FireEvent("PLAYER_LOGIN")
    second.RequestPass("refresh")
    M.Settle(second, env2)
    H.eq(second.trade.pickAt ~= at, true, "Refresh")
    env.clock = env.clock + 60
    FM.RequestPass("refresh")
    H.eq(FM.TradeBusy(), true, "a plan is being made")
    env.FireEvent("PLAYER_LOGOUT")
    H.eq(FM.R().savedPlans.Tester.plan.pickAt, at, "the one shown is saved")
end)

H.test("saved plan: with Auto-refresh on only a plan of the newest data stands", function()
    local FM, env = First(function(FM) H.AutoRefresh(FM, true) end)
    FM, env = Again(FM, env, Later)
    Same(FM, "the same data")
    FM.trade.pickT = FM.trade.pickT - 900
    New((Again(FM, env, Later)), "a plan of older data")
end)

-- (a frozen pick takes its place again by itself; any other waits for the next plan, FRV-673)
H.test("saved plan: a pick hidden for a time comes back once the time is over", function()
    local FM, env = First()
    local key = FM.trade.picks[1].key
    H.eq(FM.FreezePick(key), true, "frozen")
    H.eq(FM.HidePick(key), true, "hidden")
    M.Settle(FM, env)
    local at, edits = FM.trade.pickAt, 0
    local replan
    FM, env = Again(FM, env, function(FM2, env2)
        env2.clock = env2.clock + 3 * 3600
        replan = FM2.ReplanPicks
        FM2.ReplanPicks = function(...) edits = edits + 1 return replan(...) end
    end)
    H.same({ FM.trade.pickAt, edits }, { at, 1 }, "the plan of before, made again in place")
    H.eq(FM.trade.pickRank[key] ~= nil, true, "with its item")
    -- one that is not frozen
    FM, env = First()
    key = FM.trade.picks[1].key
    FM.HidePick(key)
    M.Settle(FM, env)
    FM = Again(FM, env, function(_, env2) env2.clock = env2.clock + 3 * 3600 end)
    H.same({ FM.trade.pickAt == FM.was.at, FM.trade.pickRank[key], FM.PlanWaits() }, { true, nil, "a hidden pick is back" },
        "the plan of before, the item waits for the next")
end)

H.test("saved plan: a pick still hidden at the /reload comes back when its time ends in the session", function()
    local FM, env = First()
    local key = FM.trade.picks[1].key
    H.eq(FM.FreezePick(key), true, "frozen")
    H.eq(FM.HidePick(key), true, "hidden")
    M.Settle(FM, env)
    local at, edits, timers = FM.trade.pickAt, 0, {}
    FM, env = Again(FM, env, function(FM2, env2)
        env2.clock = env2.clock + 600
        local after = env2.C_Timer.After
        env2.C_Timer.After = function(wait, fn)
            if wait > 3600 then timers[#timers + 1] = { wait, fn } else after(wait, fn) end
        end
    end)
    H.same({ FM.trade.pickAt, #timers }, { at, 1 }, "the plan of before, its end waited for")
    local replan = FM.ReplanPicks
    FM.ReplanPicks = function(...) edits = edits + 1 return replan(...) end
    env.clock = env.clock + timers[1][1]
    timers[1][2]()
    M.Settle(FM, env)
    H.eq(edits, 1, "the plan made again in place")
    H.eq(FM.trade.pickRank[key] ~= nil, true, "with its item")
end)

H.test("saved plan: a character's plan is its own, forgotten with it", function()
    local FM, env = First()
    env.FireEvent("PLAYER_LOGOUT")
    local saved = FM.R().savedPlans
    H.eq(type(saved.Tester), "table", "Tester's")
    saved.Bankalt = saved.Tester
    H.eq(FM.ForgetCharacter("Bankalt"), true, "forgotten")
    H.eq(saved.Bankalt, nil, "its plan too")
end)

H.test("saved plan: the thresholds' choice and the units of an item that stacks are inputs of the plan (FRV-1087, FRV-1122)", function()
    local FM = M.Load()
    local s, set = FM.GetSettings(), FM.FilterSet("picks")
    local before, made = FM.PlanSettings(), FM.PlanInputs()
    set.listedCountStack = 200
    local stack = FM.PlanSettings()
    H.eq(stack ~= before, true, "a new number waits for the next plan")
    H.eq(made.tableFilters.picks.listedCountStack, 0, "the plan made before keeps its own")
    s.tableListedLogic = "any"
    H.eq(FM.PlanSettings() ~= stack, true, "so does the choice")
    H.eq(made.tableListedLogic, "all", "the plan made before keeps its own")
end)

H.test("saved plan: the plan's steps read no setting that FM.PLAN_SETTINGS lacks", function()
    local FM, env = M.Load()
    local pass
    for i = 1, 20 do
        local name, value = debug.getupvalue(FM.TradeProgress, i)
        if name == "pass" then pass = value end
    end
    local real, read = FM.GetSettings, {}
    FM.GetSettings = function()
        local settings = real()
        return setmetatable({}, { __newindex = settings, __index = function(_, key)
            if FM.TradeBusy() and pass.step >= 12 then read[key] = true end
            return settings[key]
        end })
    end
    for _, formula in ipairs({ "ppg", "optimized", "pph" }) do
        for _, dynamic in ipairs({ true, false }) do
            for key, value in pairs({ tablePicksFormula = formula, tablePicksDynamic = dynamic, tableInvestManual = dynamic,
                tableInvestAmount = 100000, tableProfitManual = dynamic }) do real()[key] = value end
            FM.RequestPass("inputs")
            M.Settle(FM, env)
        end
    end
    -- whether and when a new plan is made, what it keeps of the old one, and the tables of the tabs (Picks' by name)
    for _, key in ipairs({ "tablePicksLock", "tablePicksLockManual", "tablePicksHideDone", "tableFilters", "tableRarities",
        "marketEnabled" }) do read[key] = nil end
    for _, list in ipairs({ FM.PLAN_SETTINGS, FM.ROW_SETTINGS }) do
        for _, key in ipairs(list) do read[key] = nil end
    end
    H.same(read, {}, "a setting read there belongs to FM.PLAN_SETTINGS (trade/PickState.lua), or a changed one keeps an old plan")
end)

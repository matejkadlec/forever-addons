-- ForeverFreeMarket trade/calc/ (FM.RequestPass, FM.DataMoved, FM.EnsureTrade, FM.FollowInputs), core/Enable.lua
-- (FM.AUTO_TRIGGERS), core/Timing.lua: what starts a new Picks plan (FRV-721). Rules:
--   * Auto-refresh off: Refresh alone. No scan, import, AH visit, mail, purchase, craft, auction, bag change, recipe,
--     skill, setting, Picks input, login, /reload, view of a tab or timer; Picks never shows that it computes
--   * Auto-refresh on: also the causes whose trigger is ticked, by default new AH data, a changed filter, your
--     recipes and data loaded late (FRV-1080).
--     Each trigger answers its own causes only. What changes only what you hold (mail,
--     bags, a purchase, a craft) reads the plan shown again and makes no new one (FRV-768, lightplan_test.lua)
--   * "Filters changed" is the gate of what you change on every tab, not only on Picks (FRV-765): Farm, Upgrades and Level
--     up compute what they lack, a tab with older data than there is has it read; a filter of rows that are there runs
--     nothing
--   * a change whose trigger was not ticked as it came waits for the next plan; ticking it later computes nothing. One whose
--     trigger (or Auto-refresh) was unticked before its plan began waits too, also once it is ticked again, and Refresh
--     glows for it (FRV-921)
--   * item data the client loads late has a trigger of its own, whose pass makes rows and no plan (FRV-950)
--   * closing the Auction House computes nothing. What computes after a visit is a change made in it, and the gold a
--     purchase, a post or a cancel takes is none of "Bags and bank", also when it leaves you after the window closed (FRV-950)
--   * FM.RequestPass is the one way a pass starts: the sources have no other, every cause has a text and, apart from
--     Refresh, the pass at the marketplace's first opening ("open") and what Farm and Upgrades start as you open them, a
--     trigger
--   * every pass leaves a record with its cause, whether it made a plan and whether Auto-refresh was on (/ffm perf)

local H = require("harness")
local M = require("passmarket")
local AH = require("test_ah")

local ADDON = "addons/ForeverFreeMarket/"

local function Files()
    local files = {}
    for i, file in ipairs(M.FILES) do files[i] = file end
    files[#files + 1] = H.MARKET_TABLE
    return files
end

-- The triggers ticked: a list of ids, or nil = Auto-refresh off
local function Tick(FM, ids)
    local s, on = FM.GetSettings(), {}
    s.tablePicksLock = ids == nil
    for _, id in ipairs(ids or {}) do on[id] = true end
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do s[trigger.key] = on[trigger.id] == true end
end

-- w.plans counts the plans made, w.light the plans shown read again (a light pass, FRV-768), w.passes the passes;
-- w.computing: a plan was being made at some look at Picks
local function Watch(FM)
    local w = { plans = 0, light = 0, passes = 0, computing = false }
    local compute, start = FM.ComputePicks, FM.StartTrade
    FM.ComputePicks = function(out, ctx, done)
        if ctx.light then
            w.light = w.light + 1
        elseif not ctx.again then
            w.plans = w.plans + 1
        end
        w.pending = FM.PlanPending()
        return compute(out, ctx, done)
    end
    FM.StartTrade = function(...)
        w.passes = w.passes + 1
        return start(...)
    end
    return w
end

-- What the open table does on a tick and at a draw
local function Look(FM, w)
    FM.EnsureTrade()
    FM.FollowInputs()
    if w and (FM.PlanPending() or FM.TableBusyOf("picks")) then w.computing = true end
end

-- Looks at Picks until nothing runs and no timer is left
local function Settle(FM, env, w)
    for _ = 1, 4 do
        Look(FM, w)
        M.Settle(FM, env)
    end
end

-- The client's profiling clock, without which no pass leaves a record (core/Timing.lua)
local function Clock(env)
    local ms = 0
    env.debugprofilestop = function()
        ms = ms + 0.01
        return ms
    end
end

-- The market table open on Picks with a plan made by Refresh; ids: the triggers ticked (Tick); files, before: as M.Load's,
-- prepare(FM, env): before the plan
local function Load(ids, files, before, prepare)
    local FM, env = M.Load(files or Files(), before)
    Clock(env)
    if prepare then prepare(FM, env) end
    FM.TableShown = function() return true end
    local w = Watch(FM)
    Tick(FM, nil)
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    H.eq(w.plans, 1, "(a plan shown)")
    Tick(FM, ids)
    w.plans, w.passes, w.light = 0, 0, 0
    return FM, env, w
end

local function NewSnapshot(FM, env)
    env.clock = env.clock + 600
    FM.R().last = { t = env.clock, fp = FM.R().last.fp }
end

-- The triggers ticked by default
local DEFAULT = { scan = true, feed = true, inputs = true, recipes = true, late = true }

-- What happens in the game as the AddOn's own code tells it: { cause, its trigger, how }
local EVENTS = {
    { "scan", "scan", function(FM, env) NewSnapshot(FM, env) FM.OnDeepScanSaved("scan") end },
    { "feed", "feed", function(FM, env) NewSnapshot(FM, env) FM.OnDeepScanSaved("feed") end },
    { "mail", "mail", function(FM) FM.DataMoved("mail") end },
    { "login", "login", function(FM, env)
        FM.trade.t = FM.trade.t - 1 -- (its numbers are not the latest snapshot's)
        env.FireEvent("PLAYER_LOGIN")
    end },
    { "inputs", "inputs", function(FM) FM.GetSettings().tableProfitPct = 12 end },
    { "buy", "buy", function(FM) FM.LogPurchase(M.LEATHER, 10, 900) end },
    { "craft", "craft", function(FM) FM.DataMoved("craft") end },
    { "post", "auctions", function(FM) FM.DataMoved("post") end },
    { "cancel", "auctions", function(FM) FM.DataMoved("cancel") end },
    { "sale", "auctions", function(FM) FM.DataMoved("sale") end },
    { "stock", "stock", function(FM) FM.DataMoved("stock") end },
    { "recipes", "recipes", function(FM) FM.sources = nil FM.DataMoved("recipes") end },
    { "skill", "recipes", function(FM) FM.sources = nil FM.DataMoved("skill") end },
    { "spec", "recipes", function(FM) FM.DataMoved("spec") end },
    { "reputation", "recipes", function(FM) FM.DataMoved("reputation") end },
    { "legacy", "recipes", function(FM) FM.DataMoved("legacy") end },
    { "forget", "recipes", function(FM) FM.DataMoved("forget") end },
    { "late", "late", function(FM) FM.DataMoved("recipes", true) end },
}
-- The causes whose pass makes the rows and no plan
local ROWS = { late = true }
-- The causes of Farm's and Upgrades' own computing, which start no pass (farm_test.lua, upgrades_test.lua)
local TABS = { "level", "gear", "farm", "tab", "questie" }
-- The causes that change only what you hold: the plan shown is read again (FRV-768)
local HOLDINGS = { mail = true, stock = true, buy = true, craft = true }

-- Events of the game that tell nothing new of the data by themselves
local BARE = { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED",
    "OWNED_AUCTIONS_UPDATED", "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "SPELLS_CHANGED",
    "SKILL_LINES_CHANGED", "TRADE_SKILL_LIST_UPDATE", "UPDATE_FACTION" }

---------------------------------------------------------------- the sources

local function Source(file)
    local f = assert(io.open(file, "rb"))
    local text = f:read("*a")
    f:close()
    return (text:gsub("%-%-%[%[.-%]%]", ""):gsub("%-%-[^\n]*", ""))
end

local function Sources()
    local list, find = {}, assert(io.popen("find " .. ADDON .. " -name '*.lua' -not -path '*/Libs/*' | sort"))
    for file in find:lines() do list[file] = Source(file) end
    find:close()
    return list
end

H.test("triggers: the sources start a pass through FM.RequestPass alone, with a cause that has a text and a trigger", function()
    local FM = M.Load()
    local sources, causes, refresh = Sources(), {}, 0
    for file, text in pairs(sources) do
        -- the engine and what it runs are trade/calc/'s own
        if not file:find(ADDON .. "trade/calc/", 1, true) then
            for _, word in ipairs({ "ComputeTrade", "StartTrade", "ComputePicks%s*%(" }) do
                local found = text:find(word) and not (word:find("ComputePicks") and file == ADDON .. "trade/picks/Count.lua")
                H.eq(found or false, false, file .. " names " .. word)
            end
        end
        H.eq(text:find("FM.PlanPicks", 1, true), nil, file .. ": no second way to a plan")
        for _, call in ipairs({ "RequestPass", "DataMoved" }) do
            for args in text:gmatch("[^n]%s*FM%." .. call .. "(%b())") do
                for cause in args:gmatch('"(%l+)"') do
                    causes[cause] = file
                    if cause == "refresh" and call == "RequestPass" then refresh = refresh + 1 end
                end
            end
        end
    end
    H.eq(refresh, 1, "one place asks for Refresh: its button")
    -- (every file of the engine: a call in another one of them would be a second way)
    local calc = ""
    for file, text in pairs(sources) do
        if file:find(ADDON .. "trade/calc/", 1, true) then calc = calc .. text .. "\n" end
    end
    local calls = select(2, calc:gsub("ComputeTrade%(", ""))
    H.eq(calls, 2, "the pass is called by FM.RequestPass and by the one that ran before it (RunQueued)")
    H.eq(calc:match("function FM%.RequestPass(.-)\n    end\n"):find("ComputeTrade(", 1, true) ~= nil, true, "FM.RequestPass")
    H.eq(calc:match("local function RunQueued(.-)\nend\n"):find("ComputeTrade(", 1, true) ~= nil, true, "RunQueued")
    -- the causes
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do
        for _, cause in ipairs(trigger.why) do causes[cause] = causes[cause] or "its trigger" end
    end
    local known = { refresh = true, open = true, tab = true }
    for _, cause in ipairs(TABS) do causes[cause] = causes[cause] or "Farm or Upgrades" end
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do
        for _, cause in ipairs(trigger.why) do
            H.eq(known[cause], nil, cause .. " belongs to one trigger")
            known[cause] = true
        end
        H.eq(FM.DEFAULTS[trigger.key], DEFAULT[trigger.id] == true, trigger.label .. ": the default")
    end
    for cause, file in pairs(causes) do
        H.eq(type(FM.TIMING_WHY[cause]), "string", cause .. " (" .. file .. ") has a text for /ffm perf")
        H.eq(known[cause], true, cause .. " (" .. file .. ") has a trigger")
    end
    for _, event in ipairs(EVENTS) do causes[event[1]] = nil end
    for _, cause in ipairs({ "refresh", "open" }) do causes[cause] = nil end
    for _, cause in ipairs(TABS) do causes[cause] = nil end
    H.eq(next(causes), nil, "every other cause is an event of the tests below")
end)

---------------------------------------------------------------- off

H.test("triggers: Auto-refresh off, nothing but Refresh makes a plan or shows that one is made", function()
    for _, event in ipairs(EVENTS) do
        local name = event[1]
        local FM, env, w = Load(nil)
        local picks = FM.trade.picks
        event[3](FM, env)
        Settle(FM, env, w)
        H.same({ w.passes, w.plans, w.computing, FM.trade.picks == picks }, { 0, 0, false, true }, name .. ": nothing")
        FM.TableRefresh("picks")
        M.Settle(FM, env)
        H.same({ w.passes, w.plans, w.pending }, { 1, 1, true }, name .. ": Refresh makes exactly one, and Picks computes meanwhile")
    end
    local FM, env, w = Load(nil)
    for _, event in ipairs(BARE) do env.FireEvent(event, false, false) end
    for _, event in ipairs(EVENTS) do event[3](FM, env) end
    env.clock = env.clock + 3 * 3600
    Settle(FM, env, w)
    H.same({ w.passes, w.plans, w.computing }, { 0, 0, false }, "all of them, then three hours: nothing")
end)

-- The maintainer's report: login, /reload, mail, the AH opened with a deep scan waiting, then started and saved. The
-- saved data goes over as the file holds it; version: the AddOn was updated meanwhile
local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end
local function Reload(FM, env, version)
    env.FireEvent("PLAYER_LOGOUT")
    local db, r = Copy(env.ForeverMarketDB), Copy(FM.R())
    local FM2, env2 = M.Load(Files(), function(e) e.ForeverMarketDB = db end)
    for key, value in pairs(r) do FM2.R()[key] = value end
    env2.clock = env.clock + 60
    Tick(FM2, nil) -- (M.Load's markets have it on)
    if version then FM2.GetVersion = function() return version end end
    local w = Watch(FM2)
    local open = false
    FM2.TableShown = function() return open end
    env2.FireEvent("PLAYER_LOGIN")
    return FM2, env2, w, function() open = true end
end

local function Evening(FM, env, w, open)
    local function Say(events) for _, event in ipairs(events) do env.FireEvent(event, false, false) end end
    Say({ "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "SKILL_LINES_CHANGED" })
    env.FlushTimers()
    open()
    Settle(FM, env, w)
    Say({ "MAIL_SHOW", "MAIL_INBOX_UPDATE" })
    FM.DataMoved("mail")
    FM.DataMoved("sale")
    Settle(FM, env, w)
    Say({ "MAIL_CLOSED", "BAG_UPDATE_DELAYED", "AUCTION_HOUSE_SHOW", "OWNED_AUCTIONS_UPDATED" })
    Settle(FM, env, w)
    NewSnapshot(FM, env)
    FM.OnDeepScanSaved("scan")
    Settle(FM, env, w)
end

H.test("triggers: login, /reload, mail, the AH and a deep scan with Auto-refresh off: no plan, no loader on Picks", function()
    local first, env0 = Load(nil)
    local at, n = first.trade.pickAt, #first.trade.picks
    for _, version in ipairs({ false, "9.9.9" }) do
        local what = version and "after an update of the AddOn: " or "the same version: "
        local FM, env, w, open = Reload(first, env0, version)
        Evening(FM, env, w, open)
        H.same({ w.plans, w.computing }, { 0, false }, what .. "no plan was made, Picks never computed")
        H.eq(w.passes, 1, what .. "one pass for the other tabs' rows, at the opening")
        H.eq(#FM.trade.crafts > 0, true, what .. "which have them")
        if version then
            H.eq(FM.trade.picks, nil, what .. "the plan of another version is not shown")
            H.eq(FM.TableEmptyText("picks"), "No plan yet: the one you had was made by another version of Forever Free Market. Press Refresh to make one.",
                what .. "Picks says why and what to do")
        else
            H.same({ FM.trade.pickAt, #FM.trade.picks }, { at, n }, what .. "the plan of before")
        end
        FM.TableRefresh("picks")
        M.Settle(FM, env)
        H.same({ w.plans, FM.trade.pickT }, { 1, FM.R().last.t }, what .. "Refresh: one plan of the new scan")
    end
end)

H.test("triggers: the saved plan shows with the window, before the other tabs have rows", function()
    local first, env0 = Load(nil)
    local FM, env, w, open = Reload(first, env0)
    env.FlushTimers()
    open()
    FM.EnsureTrade()
    H.same({ FM.TradeBusy(), FM.PlanPending(), FM.TableBusyOf("picks"), FM.PlanWaits() }, { true, false, nil, nil }, "the rows' pass runs, nothing covers Picks")
    H.same({ FM.trade.pickAt, #FM.trade.picks > 0, FM.trade.crafts }, { first.trade.pickAt, true, {} }, "the plan is there, Craft has no row yet")
    H.eq(FM.TableBusyOf("latest") ~= nil, true, "Craft shows its loader")
    local ok, why = FM.SetPickAmount(FM.trade.picks[1].key, 1)
    H.same({ ok, why }, { false, "the prices of this session are still being read, try again in a few seconds" }, "an edit in those seconds says why not")
    M.Settle(FM, env)
    H.same({ w.plans, #FM.trade.crafts > 0, FM.trade.pickAt }, { 0, true, first.trade.pickAt }, "then the rows, the same plan")
    -- (a flip has none once its prices are too old for the Flip tab)
    for _, p in ipairs(FM.trade.picks) do H.eq(p.row ~= nil or p.kind == "flip", true, p.key .. ": its tooltip has its row") end
end)

---------------------------------------------------------------- on

H.test("triggers: Auto-refresh on, each trigger makes one plan, or reads it again once, for its own causes and none for another's", function()
    local probe = M.Load()
    for _, trigger in ipairs(probe.AUTO_TRIGGERS) do
        for _, event in ipairs(EVENTS) do
            local what = "only " .. trigger.id .. " ticked, " .. event[1]
            local FM, env, w = Load({ trigger.id })
            event[3](FM, env)
            Settle(FM, env, w)
            local n = event[2] == trigger.id and 1 or 0
            local light = HOLDINGS[event[1]] and n or 0
            H.same({ w.passes, w.plans, w.light }, { n - light, ROWS[event[1]] and 0 or n - light, light }, what)
            if n == 1 then
                local record = FM.TimingLast("pass")
                H.eq(record.why, event[1], what .. ": its record names it")
                H.eq(FM.PlanWaits(), nil, what .. ": nothing waits")
            end
        end
    end
end)

H.test("triggers: switched on as it comes, new AH data, a changed filter and the recipes make a plan by default, what you hold waits for it (FRV-1080)", function()
    local FM, env, w = Load(nil)
    FM.GetSettings().tablePicksLock = FM.DEFAULTS.tablePicksLock
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do FM.GetSettings()[trigger.key] = FM.DEFAULTS[trigger.key] end
    FM.FeedInstalled = function() return true end
    H.eq(FM.AutoTriggersText(), "Deep scan, Data feed import, Filters changed, Recipes, skills and characters", "the title bar's tooltip")
    H.eq(FM.AutoTriggersText(true), "Deep scan, Data feed import, Filters changed, Data loaded late", "and for Farm and Upgrades")
    local plans = 0
    for i = #EVENTS, 1, -1 do
        local cause = EVENTS[i][1]
        EVENTS[i][3](FM, env)
        Settle(FM, env, w)
        if DEFAULT[EVENTS[i][2]] and not ROWS[cause] then plans = plans + 1 end
        H.same({ w.plans, w.light }, { plans, 0 }, cause)
    end
    H.eq(plans, 9, "the recipes' six, a filter, the feed and the scan")
    H.eq(FM.PlanWaits(), nil, "the last plan has all of it")
    w.plans = 1
    -- a scan with the marketplace closed computes in the background, as before
    FM.TableShown = function() return false end
    EVENTS[1][3](FM, env)
    M.Settle(FM, env)
    H.eq(w.plans, 2, "also with the marketplace closed")
end)

H.test("triggers: several ticked: a burst makes one plan; unticked or ticked afterwards nothing follows", function()
    local FM, env, w = Load({ "mail", "auctions", "buy" })
    for _, why in ipairs({ "mail", "sale", "post", "craft", "mail" }) do FM.DataMoved(why) end
    Settle(FM, env, w)
    H.eq(w.plans, 1, "one plan")
    H.eq(FM.TimingLast("pass").why, "mail", "for the first cause of it")
    -- not ticked as it came: it waits also when its trigger is ticked then
    FM.DataMoved("craft")
    Tick(FM, { "craft" })
    Settle(FM, env, w)
    H.same({ w.plans, w.light }, { 1, 0 }, "ticked afterwards: it waits for the next plan")
    -- ticked as it came, unticked before its plan began
    FM.DataMoved("craft")
    Tick(FM, { "scan" })
    Settle(FM, env, w)
    H.same({ w.plans, w.light }, { 1, 0 }, "unticked again: none")
    Tick(FM, { "craft" })
    FM.DataMoved("craft")
    FM.GetSettings().tablePicksLock = true
    Settle(FM, env, w)
    H.same({ w.plans, w.light }, { 1, 0 }, "Auto-refresh switched off: none")
end)

H.test("triggers: the two minutes a burst waits at most count from its own first change, not from one not ticked", function()
    local FM, env, w = Load({ "craft" })
    local now, timers = 1000, {}
    env.GetTime = function() return now end
    env.C_Timer.After = function(secs, run) timers[#timers + 1] = { at = now + secs, run = run } end
    -- goes on to a time, a second at a time as the open table does, and looks whether a plan is due
    local function To(time)
        while now < time do
            now = now + 1
            for i = #timers, 1, -1 do
                if timers[i].at <= now then table.remove(timers, i).run() end
            end
            FM.EnsureTrade(true)
        end
    end
    local function Burst(count)
        for _ = 1, count do
            FM.DataMoved("craft")
            FM.DataMoved("stock") -- (each craft changes the bags, which is not ticked)
            To(now + 3)
        end
    end
    FM.DataMoved("stock")
    To(now + 270)
    H.same({ w.passes, w.light }, { 0, 0 }, "not ticked: none")
    Burst(20)
    H.same({ w.passes, w.light }, { 0, 0 }, "none while the burst goes on")
    To(now + 30)
    H.same({ w.passes, w.light }, { 0, 1 }, "one after it, that reads the plan shown again")
    -- one longer than two minutes does not wait for its end
    Burst(50)
    H.eq(w.light, 2, "two minutes after its first change")
    To(now + 60)
    -- item data that came late, then a change not ticked: nothing is owed for them
    local plans = w.plans + w.light
    FM.DataMoved("recipes", true)
    To(now + 5)
    FM.DataMoved("stock")
    To(now + 600)
    Burst(20)
    H.eq(w.plans + w.light, plans, "after late data: none while the burst goes on")
    To(now + 30)
    H.eq(w.plans + w.light, plans + 1, "after late data: one after it")
end)

H.test("triggers: the inputs' trigger plans once the typing is over, on the rows there are, not for a value put back", function()
    local FM, env, w = Load({ "inputs" })
    local now = 0
    local later = {}
    env.C_Timer.After = function(wait, fn) later[#later + 1] = { now + wait, fn } end
    local function To(t)
        now = t
        for i = 1, 50 do
            local run
            for k, timer in ipairs(later) do
                if timer[1] <= now then run = table.remove(later, k) break end
            end
            if not run then return end
            run[2]()
        end
    end
    local s = FM.GetSettings()
    for i, pct in ipairs({ 11, 12, 13 }) do
        s.tableProfitPct = pct
        FM.FollowInputs()
        To(i)
    end
    H.same({ w.plans, FM.TradeBusy() }, { 0, false }, "a second after each change: not yet")
    To(5)
    for t = 6, 40 do To(t) end
    H.same({ w.plans, FM.PlanWaits() }, { 1, nil }, "then one plan with the last value")
    local record = FM.TimingLast("pass")
    H.same({ record.why, record.flags:find("k", 1, true) ~= nil }, { "inputs", true }, "on the rows kept")
    s.tableProfitPct = 14
    FM.FollowInputs()
    s.tableProfitPct = 13
    for t = 41, 60 do To(t) end
    H.eq(w.plans, 1, "put back: none")
    -- a plan that takes longer than that: the drawing at its start asks for no second one
    local plans, compute = w.plans, FM.ComputePicks
    FM.ComputePicks = function(...)
        for t = 81, 90 do
            FM.FollowInputs()
            To(t)
        end
        return compute(...)
    end
    s.tableProfitPct = 15
    FM.FollowInputs()
    for t = 78, 120 do
        FM.FollowInputs()
        To(t)
    end
    H.same({ w.plans, FM.PlanWaits() }, { plans + 1, nil }, "one change, one plan, however long it takes")
end)

H.test("triggers: an input changed while its trigger was not ticked waits, whatever is switched on afterwards", function()
    for _, way in ipairs({ "Auto-refresh", "the trigger", "a /reload" }) do
        for _, open in ipairs({ true, false }) do
            local what = way .. (open and "" or ", the marketplace closed")
            local FM, env, w = Load(way == "the trigger" and { "scan" } or nil)
            local s = FM.GetSettings()
            FM.TableShown = function() return open end
            s.tableProfitPct = 12
            FM.RefreshTable()
            Tick(FM, { "scan", "inputs" })
            if way == "a /reload" then
                env.FireEvent("PLAYER_LOGIN")
                FM.TableShown = function() return true end
            end
            FM.RefreshTable()
            FM.TableShown = function() return true end
            Settle(FM, env, w)
            H.same({ w.plans, FM.PlanWaits() }, { 0, "settings changed" }, what .. ": it waits")
            -- one that changes now is followed, also back to the value that waited
            s.tableProfitPct = 13
            FM.RefreshTable()
            s.tableProfitPct = 12
            FM.RefreshTable()
            Settle(FM, env, w)
            H.same({ w.plans, FM.PlanWaits() }, { 1, nil }, what .. ": the next change makes the plan")
            -- changed with the marketplace closed: its plan comes when it opens
            FM.TableShown = function() return false end
            s.tableProfitPct = 14
            FM.RefreshTable()
            M.Settle(FM, env)
            H.eq(w.plans, 1, what .. ": none while it is closed")
            FM.TableShown = function() return true end
            Settle(FM, env, w)
            H.eq(w.plans, 2, what .. ": then when it opens")
        end
    end
end)

-- (gold from elsewhere is a change of "Bags and bank", FRV-769: lightplan_test.lua)
H.test("triggers: gold taken out of the mail is a change of the mail, gold that comes from elsewhere is none of it", function()
    local FM, env, w = Load({ "mail" })
    local gold = 500000
    env.GetMoney = function() return gold end
    local function Gold(n)
        gold = gold + n
        env.FireEvent("PLAYER_MONEY")
    end
    local function Plans(n, what)
        Settle(FM, env, w)
        H.same({ w.plans, w.light }, { 0, n }, what) -- (the plan shown read again, FRV-768)
    end
    Gold(1000)
    Plans(0, "a quest reward")
    env.FireEvent("MAIL_SHOW")
    Plans(0, "a mailbox without new mail")
    for _ = 1, 5 do Gold(300000) end
    Plans(1, "sales that were read before collected: once")
    H.eq(FM.TimingLast("pass").why, "mail", "its record names it")
    Gold(-30)
    Plans(1, "postage paid")
    env.FireEvent("MAIL_CLOSED")
    local now = env.GetTime and env.GetTime() or 0
    env.GetTime = function() return now + 60 end
    Gold(1000)
    Plans(1, "gold after the visit")
    Tick(FM, { "scan" })
    env.FireEvent("MAIL_SHOW")
    Gold(300000)
    Plans(1, "not ticked: none")
    H.eq(FM.PlanWaits(), nil, "and Refresh does not glow for gold")
end)

-- FRV-921: click = what the checkbox's click does (ui/table/Frame.lua, ui/settings/Widgets.lua)
H.test("triggers: Auto-refresh or a trigger switched off and on again computes nothing for a change from before, Refresh glows for it", function()
    local CASES = { { "craft", "craft", "a craft of yours" }, { "mail", "mail", "your mail changed" },
        { "sale", "auctions", "a sale or an ended auction of yours" }, { "reputation", "recipes", "your reputation changed" } }
    for _, case in ipairs(CASES) do
        for _, way in ipairs({ "Auto-refresh", "the trigger" }) do
            for _, opened in ipairs({ true, false }) do
                local cause, id, why = case[1], case[2], case[3]
                local what = cause .. ", " .. way .. (opened and ", opened while it was off" or "")
                local FM, env, w = Load({ id })
                local open, at = false, FM.trade.pickAt
                FM.TableShown = function() return open end
                local function Click(ids)
                    Tick(FM, ids)
                    FM.RefreshTable()
                end
                FM.DataMoved(cause) -- ticked as it came, the marketplace closed
                M.Settle(FM, env)
                H.eq(FM.PassDue(), cause, what .. ": (it is owed)")
                if way == "Auto-refresh" then Click(nil) else Click({ "scan" }) end
                open = opened
                if opened then Settle(FM, env, w) end
                H.same({ FM.PassDue(), FM.PlanWaits() }, { nil, why }, what .. ": off, it waits for Refresh, which names it")
                env.clock = env.clock + 3600
                Click({ "scan", id })
                open = true
                Settle(FM, env, w)
                H.same({ w.passes, w.plans, w.light, FM.trade.pickAt }, { 0, 0, 0, at }, what .. ": on again, nothing")
                H.eq(FM.PlanWaits(), why, what .. ": and it still waits")
                -- the next change is computed as ever and takes it along
                FM.DataMoved(cause)
                Settle(FM, env, w)
                H.same({ w.plans, w.light }, HOLDINGS[cause] and { 0, 1 } or { 1, 0 }, what .. ": the next one computes")
                H.eq(FM.PlanWaits(), nil, what .. ": nothing waits any more")
            end
        end
    end
end)

H.test("triggers: what waits since its trigger was unticked goes with Refresh and ends no held plan", function()
    local FM, env, w = Load({ "auctions", "craft" })
    FM.DataMoved("sale")
    Tick(FM, { "craft" })
    FM.DataMoved("craft")
    Settle(FM, env, w)
    H.same({ w.plans, w.light }, { 0, 1 }, "a craft: the plan shown is held")
    H.eq(FM.PlanWaits(), "a sale or an ended auction of yours", "which has no sale read: it waits on")
    FM.TableRefresh("picks")
    M.Settle(FM, env)
    H.same({ w.plans, FM.PlanWaits() }, { 1, nil }, "Refresh takes it along")
end)

H.test("triggers: item data that came late computes the rows with its trigger ticked as it came, never for a later tick", function()
    local function Late(ids, after)
        local FM, env, w = Load(ids)
        FM.DataMoved("recipes", true)
        if after then
            after(FM)
            FM.RefreshTable()
        end
        Settle(FM, env, w)
        H.eq(w.plans + w.light, 0, "no plan is made or read again for it")
        return w.passes
    end
    H.eq(Late({ "late" }), 1, "ticked: the rows once more")
    H.eq(Late({ "scan", "recipes", "stock" }), 0, "not ticked: nothing")
    H.eq(Late({ "scan" }, function(FM) Tick(FM, { "scan", "late" }) end), 0, "ticked afterwards: nothing")
    H.eq(Late({ "late" }, function(FM)
        Tick(FM, nil)
        FM.RefreshTable()
        Tick(FM, { "late" })
    end), 0, "Auto-refresh off and on again: nothing")
end)

---------------------------------------------------------------- a visit to the Auction House (FRV-950)

local LEATHER, VEST = tonumber(M.LEATHER), tonumber(M.VEST)
local HERB, SACK = 9001, 4499 -- (AH.ITEMS: goods of yours that are in no row of the plan)

-- The marketplace open, logged in at the door of the test AH with the files that follow its window; ids: the triggers ticked (Tick)
local function Visit(ids)
    local files = Files()
    table.insert(files, #files, "scan/AHTraffic.lua")
    table.insert(files, #files, "scan/DeepScan.lua")
    table.insert(files, #files, "scan/SearchQueue.lua")
    local world, items
    local FM, env, w = Load(ids, files, function(env)
        world = AH.Into(env, { money = 5000000, frame = 0.1, clock = 1767225600 + 399999 * 60, items = {
            [LEATHER] = { name = "Item 7392", stack = 20, vendor = 100 }, [VEST] = { name = "Item 2002", stack = 1, vendor = 1000 } } })
        items = env.C_Item
        -- (what M.Settle and the plan's own wait for: here the time runs)
        env.FlushTimers = function() world.Run(6) end
    end, function(FM, env)
        for name, fn in pairs(items) do env.C_Item[name] = env.C_Item[name] or fn end
        env.GetMoney = function() return world.money end
        FM.FeedAuctionatorItem = function() end -- (scan/Auctionator.lua's)
        FM.GetSettings().autoDeepScan = false
        -- what the visits need: leather, a vest for 900 (its auction ID: 5), goods to post
        world.List(LEATHER, { { 90, 400 } })
        world.OtherPosts(VEST, 900, 1, nil, { id = 5 })
        world.Give(SACK, 3)
        world.Give(HERB, 20)
        env.FireEvent("PLAYER_LOGIN")
        world.Run(100) -- (the first pass and the look through the old records, core/Store.lua, are over)
        M.Settle(FM, env)
    end)
    local v = { FM = FM, env = env, w = w, world = world, ah = env.C_AuctionHouse }
    -- gold that comes or goes elsewhere: a repair, a sale to a vendor
    function v.Gold(n)
        world.money = world.money + n
        env.FireEvent("PLAYER_MONEY")
    end
    function v.Open()
        world.open = true
        env.FireEvent("AUCTION_HOUSE_SHOW")
        world.Run(1)
    end
    -- You buy the vest out, on its list
    function v.Bids()
        H.eq(world.Search(VEST, 10), true, "(its list is there)")
        v.ah.PlaceBid(5, 900)
    end
    -- You cancel an auction of yours, which costs so much
    function v.Cancels(cost)
        local id = world.MyAuction(SACK, 9000).id
        world.cancelCosts[id] = cost
        v.ah.CancelAuction(id)
    end
    -- A commodity's purchase up to the click on Buy Now
    function v.Buys(n)
        v.ah.StartCommoditiesPurchase(LEATHER, n)
        H.eq(world.Until(function() return v.ah.GetQuoteDurationRemaining() > 0 end, 5), true, "(the price is there)")
        v.ah.ConfirmCommoditiesPurchase(LEATHER, n)
    end
    function v.Slot(id)
        for slot, s in ipairs(world.bags) do
            if s.id == id then return env.ItemLocation:CreateFromBagAndSlot(0, slot) end
        end
    end
    -- until so many falls of your gold came; returns whether they did
    function v.Falls(n)
        local before, falls = world.money, 0
        return world.Until(function()
            if world.money < before then falls = falls + 1 end
            before = world.money
            return falls >= n
        end, 15)
    end
    function v.Close()
        H.eq(FM.ahOpen, true, "(the AH is open)")
        world.open = false
        env.FireEvent("AUCTION_HOUSE_CLOSED")
        H.eq(FM.ahOpen, false, "(it closed)")
    end
    -- passes, plans made and plans read again since the last look
    function v.Ran()
        Settle(FM, env, w)
        local ran = { w.passes, w.plans, w.light }
        w.passes, w.plans, w.light = 0, 0, 0
        return ran
    end
    return v
end

local function Every(FM)
    local ids = {}
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do ids[#ids + 1] = trigger.id end
    return ids
end

H.test("triggers: closing the Auction House computes nothing when nothing changed during the visit, every trigger ticked", function()
    local v = Visit(Every(M.Load()))
    v.Open()
    H.same(v.Ran(), { 0, 0, 0 }, "opened")
    v.Close()
    H.same(v.Ran(), { 0, 0, 0 }, "closed")
    H.eq(v.FM.PlanWaits(), nil, "and nothing waits")
end)

H.test("triggers: after a purchase the pass that comes once the Auction House is closed is the purchase's and says so", function()
    for _, case in ipairs({ { { "buy", "stock" }, { 0, 0, 1 } }, { { "buy" }, { 0, 0, 1 } }, { { "stock" }, { 0, 0, 0 } }, { { "scan" }, { 0, 0, 0 } } }) do
        local what = table.concat(case[1], " and ") .. " ticked"
        local v = Visit(case[1])
        local FM = v.FM
        v.Open()
        v.Buys(10)
        H.eq(v.Falls(1), true, "(its gold left)")
        H.eq(#v.world.server.bought, 1, "(bought)")
        v.Close() -- within the seconds the changes settle
        H.same(v.Ran(), case[2], what)
        if case[2][3] == 1 then H.eq(FM.TimingLast("pass").why, "buy", what .. ": its cause") end
    end
end)

H.test("triggers: gold a purchase, a post or a cancel takes after the window closed is no change of Bags and bank", function()
    local ASKED = {
        { "a commodity", 1, function(_, v) v.Buys(10) end },
        { "a bid or a buyout", 1, function(_, v) v.Bids() end },
        { "a post", 1, function(ah, v) ah.PostCommodity(v.Slot(HERB), 2, 10, 200) end },
        { "three auctions of one post", 3, function(ah, v) ah.PostItem(v.Slot(SACK), 2, 3, nil, 900) end },
        { "a post the AH asked back about", 1, function(ah, v)
            v.world.postNeedsConfirm = true
            ah.PostItem(v.Slot(SACK), 2, 1, nil, 900)
            v.world.Run(25) -- (you read the question)
            v.world.nextLate.post = 10
            ah.ConfirmPostItem(v.Slot(SACK), 2, 1, nil, 900)
        end },
        { "the cancel of an auction with a bid", 1, function(_, v) v.Cancels(50) end },
        { "a purchase and a cancel", 2, function(_, v)
            v.Bids()
            v.Cancels(50)
        end },
    }
    for _, case in ipairs(ASKED) do
        local v = Visit({ "stock" })
        v.Open()
        case[3](v.ah, v)
        v.Close()
        H.eq(v.Falls(case[2]), true, "(" .. case[1] .. ": its gold leaves once the window is closed)")
        H.same(v.Ran(), { 0, 0, 0 }, case[1] .. ": its gold, late")
        v.Gold(-300)
        H.same(v.Ran(), { 0, 0, 1 }, case[1] .. ": one more fall is a repair")
        H.eq(v.FM.TimingLast("pass").why, "stock", case[1] .. ": its cause")
    end
    -- what no request explains is yours as before
    for _, case in ipairs({
        { "a cancel that costs nothing, a repair", function(v) v.Cancels(0) v.Close() v.Gold(-300) end },
        { "a purchase, then a vendor sale", function(v) v.Bids() v.Close() v.Gold(300) end },
        { "a purchase refused, a repair half a minute later", function(v)
            v.world.OtherCancels(5) -- (somebody was faster)
            v.Bids()
            v.Close()
            v.world.Run(30)
            v.Gold(-300)
        end },
        { "a purchase whose gold left at once, then a repair", function(v)
            v.Bids()
            H.eq(v.Falls(1), true, "(its gold left)")
            v.Close()
            v.Gold(-300)
        end },
    }) do
        local v = Visit({ "stock" })
        v.Open()
        case[2](v)
        H.same(v.Ran(), { 0, 0, 1 }, case[1] .. ": a change of Bags and bank")
    end
end)

---------------------------------------------------------------- the texts

H.test("triggers: the tooltips name the ticked triggers, those of a plan and those of Farm and Upgrades apart", function()
    local FM = M.Load()
    Tick(FM, { "scan", "buy", "character", "late" })
    H.eq(FM.AutoTriggersText(), "Deep scan, Purchases", "what makes a plan")
    H.eq(FM.AutoTriggersText(true), "Deep scan, Level, gear and farming, Data loaded late", "what computes Farm and Upgrades")
    Tick(FM, { "buy" })
    H.eq(FM.AutoTriggersText(true), "nothing", "none of theirs")
    Tick(FM, { "late", "character" })
    H.same({ FM.AutoTriggersText(), FM.NextPlanText() }, { "nothing", "Refresh" }, "neither makes a plan to wait for")
    -- FRV-901: the data feed's is named and counted only while its AddOn is installed; its saved tick stays
    Tick(FM, { "scan", "feed", "buy" })
    FM.FeedInstalled = function() return false end
    H.same({ FM.AutoTriggersText(), FM.AutoTriggersText(true), FM.NextPlanText() },
        { "Deep scan, Purchases", "Deep scan", "a deep scan or a purchase or Refresh" }, "without the feed")
    H.eq(FM.GetSettings().tableAutoFeed, true, "still saved as ticked")
    FM.FeedInstalled = function() return true end
    H.same({ FM.AutoTriggersText(), FM.AutoTriggersText(true), FM.NextPlanText() }, { "Deep scan, Data feed import, Purchases",
        "Deep scan, Data feed import", "an Auto-refresh trigger or Refresh" }, "with it")
    H.eq(FM.CauseText("buy+mail"), FM.TIMING_WHY.buy .. " and " .. FM.TIMING_WHY.mail, "a pass of two causes")
end)

---------------------------------------------------------------- the record

H.test("triggers: /ffm perf names what started each pass, whether it made a plan, and Auto-refresh", function()
    local FM, env = Load({ "scan" })
    EVENTS[1][3](FM, env)
    M.Settle(FM, env)
    Tick(FM, nil)
    FM.RequestPass("open")
    M.Settle(FM, env)
    local lines = {}
    for _, line in ipairs(FM.TimingLines()) do
        lines[#lines + 1] = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^  %S+ %S+  ", "")
    end
    H.same({ lines[1], lines[2], lines[3], lines[4] }, { "What started the last passes (newest first):",
        "the marketplace opened: no new plan", "a deep scan: a new Picks plan, Auto-refresh on", "Refresh: a new Picks plan" }, "newest first")
end)

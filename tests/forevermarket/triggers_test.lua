-- ForeverMarket trade/Calc.lua (FM.RequestPass, FM.DataMoved, FM.EnsureTrade, FM.FollowInputs), core/Core.lua
-- (FM.AUTO_TRIGGERS), core/Timing.lua: what starts a new Picks plan (FRV-721). Rules:
--   * Auto-refresh off: Refresh alone. No scan, import, AH visit, mail, purchase, craft, auction, bag change, recipe,
--     skill, setting, Picks input, login, /reload, view of a tab or timer; Picks never shows that it computes
--   * Auto-refresh on: also the causes whose trigger is ticked, by default all but the login and your auctions (FRV-771).
--     Each trigger answers its own causes only. What changes only what you hold (mail,
--     bags, a purchase, a craft) reads the plan shown again and makes no new one (FRV-768, lightplan_test.lua)
--   * "Filters changed" is the gate of what you change on every tab, not only on Picks (FRV-765): Farm, Upgrades and Level
--     up compute what they lack, a tab with older data than there is has it read; a filter of rows that are there runs
--     nothing
--   * a change whose trigger was not ticked as it came waits for the next plan; ticking it later computes nothing
--   * FM.RequestPass is the one way a pass starts: the sources have no other, every cause has a text and, apart from
--     Refresh and the passes that make no plan ("open", "late"), a trigger
--   * every pass leaves a record with its cause, whether it made a plan and whether Auto-refresh was on (/fm perf)

local H = require("harness")
local M = require("passmarket")

local ADDON = "addons/ForeverMarket/"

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

-- The market table open on Picks with a plan made by Refresh; ids: the triggers ticked (Tick)
local function Load(ids)
    local FM, env = M.Load(Files())
    Clock(env)
    FM.TableShown = function() return true end
    local w = Watch(FM)
    Tick(FM, nil)
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    H.eq(w.plans, 1, "(a plan shown)")
    Tick(FM, ids)
    w.plans, w.passes = 0, 0
    return FM, env, w
end

local function NewSnapshot(FM, env)
    env.clock = env.clock + 600
    FM.R().last = { t = env.clock, fp = FM.R().last.fp }
end

-- The triggers ticked by default
local DEFAULT = { scan = true, feed = true, mail = true, inputs = true, buy = true, craft = true, stock = true, recipes = true }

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
}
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
        -- the engine and what it runs are Calc.lua's own
        if file ~= ADDON .. "trade/Calc.lua" then
            for _, word in ipairs({ "ComputeTrade", "StartTrade", "ComputePicks%s*%(" }) do
                local found = text:find(word) and not (word:find("ComputePicks") and file == ADDON .. "trade/Picks.lua")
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
    local calc = sources[ADDON .. "trade/Calc.lua"]
    local calls = select(2, calc:gsub("ComputeTrade%(", ""))
    H.eq(calls, 2, "the pass is called by FM.RequestPass and by the one that ran before it (RunQueued)")
    H.eq(calc:match("function FM%.RequestPass(.-)\n    end\n"):find("ComputeTrade(", 1, true) ~= nil, true, "FM.RequestPass")
    H.eq(calc:match("local function RunQueued(.-)\nend\n"):find("ComputeTrade(", 1, true) ~= nil, true, "RunQueued")
    -- the causes
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do
        for _, cause in ipairs(trigger.why) do causes[cause] = causes[cause] or "its trigger" end
    end
    local known = { refresh = true, open = true, late = true }
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do
        for _, cause in ipairs(trigger.why) do
            H.eq(known[cause], nil, cause .. " belongs to one trigger")
            known[cause] = true
        end
        H.eq(FM.DEFAULTS[trigger.key], DEFAULT[trigger.id] == true, trigger.label .. ": the default")
    end
    for cause, file in pairs(causes) do
        H.eq(type(FM.TIMING_WHY[cause]), "string", cause .. " (" .. file .. ") has a text for /fm perf")
        H.eq(known[cause], true, cause .. " (" .. file .. ") has a trigger")
    end
    for _, event in ipairs(EVENTS) do causes[event[1]] = nil end
    for _, cause in ipairs({ "refresh", "open", "late" }) do causes[cause] = nil end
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
            H.eq(FM.TableEmptyText("picks"), "No plan yet: the one you had was made by another version of Forever Marketplace. Press Refresh to make one.",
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
    for _, p in ipairs(FM.trade.picks) do H.eq(p.row ~= nil, true, p.key .. ": its tooltip has its row") end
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
            H.same({ w.passes, w.plans, w.light }, { n - light, n - light, light }, what)
            if n == 1 then
                local record = FM.TimingLast("pass")
                H.eq(record.why, event[1], what .. ": its record names it")
                H.eq(FM.PlanWaits(), nil, what .. ": nothing waits")
            end
        end
    end
end)

H.test("triggers: switched on as it comes, new AH data, a changed filter and the recipes make a plan, what you hold has it read again (FRV-771)", function()
    local FM, env, w = Load(nil)
    FM.GetSettings().tablePicksLock = false
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do FM.GetSettings()[trigger.key] = FM.DEFAULTS[trigger.key] end
    local plans, light = 0, 0
    for i = #EVENTS, 1, -1 do
        local cause = EVENTS[i][1]
        EVENTS[i][3](FM, env)
        Settle(FM, env, w)
        -- (your mail comes after the login here, whose numbers are no longer of the newest snapshot: no plan can be held)
        if HOLDINGS[cause] and cause ~= "mail" then
            light = light + 1
        elseif DEFAULT[EVENTS[i][2]] then
            plans = plans + 1
        end
        H.same({ w.plans, w.light }, { plans, light }, cause)
    end
    H.eq(light, 3, "a purchase, a craft and your bags")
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

---------------------------------------------------------------- the record

H.test("triggers: /fm perf names what started each pass, whether it made a plan, and Auto-refresh", function()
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

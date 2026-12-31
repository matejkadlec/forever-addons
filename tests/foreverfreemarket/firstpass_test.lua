-- ForeverFreeMarket trade/calc/: the first pass of a session in the background after login (FRV-569).
-- Rules:
--   * with Auto-refresh on it starts 5 seconds after login with the marketplace closed, and makes the rows and the plan a
--     first opening would make; opened then, the marketplace has them at once
--   * none with Auto-refresh off, with the marketplace off, without a snapshot, or when a pass made the rows already (a
--     feed import at login)
--   * it starts later and stops in the middle while you fight, while a deep scan is read or saved and while the feed is
--     imported, and goes on after, also while it waits for Questie's data; once you open the marketplace nothing holds it
--   * opened while it runs: the same pass, no second one
--   * the Items tab's own pass comes after it
--   * item data that loads late is read in the background too, three times at most; what you did since is not: that waits
--     for the opening

local H = require("harness")
local M = require("passmarket")
local Frames = require("frames")

local FILES = {}
for i, file in ipairs(M.FILES) do FILES[i] = file end
FILES[#FILES + 1] = "trade/Database.lua"
-- and with the Questie read
local QUESTIE_FILES = {}
for i, file in ipairs(FILES) do QUESTIE_FILES[i] = file end
table.insert(QUESTIE_FILES, 10, "trade/QuestieVendors.lua")

-- A session of the fixture market right after login, one step of a pass a frame. w.starts = the passes begun, w.open =
-- whether the marketplace shows, w.at = seconds since login
local function Login(setup, files)
    local FM, env = M.Load(files or FILES)
    Frames(env, 0.05)
    FM.FRAME_BUDGET.quiet, FM.FRAME_BUDGET.loader = 0, 0
    FM.SweepItems = function() end
    local w = { starts = 0, open = false, picks = false, combat = false, from = env.GetTime() }
    FM.TableShown = function() return w.open end
    env.InCombatLockdown = function() return w.combat end
    local start = FM.StartTrade
    FM.StartTrade = function(...)
        w.starts = w.starts + 1
        return start(...)
    end
    function w.at() return env.GetTime() - w.from end
    -- Frames until this many seconds after login
    function w.To(seconds)
        while w.at() < seconds do env.Frame() end
    end
    -- Frames until the pass has begun its step n
    function w.Step(n)
        for _ = 1, 5000 do
            local busy, step = FM.TradeBusy(), 0
            for i = 1, 10 do
                local name, pass = debug.getupvalue(FM.TradeProgress, i)
                if name == "pass" then step = pass.step end
            end
            if busy and step >= n then return end
            env.Frame()
        end
        error("the pass never came to step " .. n)
    end
    if setup then setup(FM, env, w) end
    env.FireEvent("PLAYER_LOGIN")
    return FM, env, w
end

-- The marketplace opens on Picks
local function Open(FM, w)
    w.open, w.picks = true, true
    return FM.EnsureTrade()
end

-- What Refresh makes in a session without the pass after login
local function Opened()
    local FM, env = M.Load()
    FM.TableShown = function() return true end
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    return M.Text(FM, FM.trade)
end

H.test("first pass: five seconds after login, with the marketplace closed; opened then it has its rows and its plan", function()
    local FM, env, w = Login()
    w.To(4.9)
    H.same({ w.starts, FM.TradeBusy(), FM.trade }, { 0, false, nil }, "the login's first seconds: nothing yet")
    w.To(60)
    H.same({ w.starts, FM.TradeBusy(), FM.trade.err }, { 1, false, nil }, "one pass in the background")
    H.eq(M.Text(FM, FM.trade), Opened(), "the rows and the plan Refresh makes")
    H.eq(Open(FM, w), false, "opened: nothing to compute")
    w.To(120)
    H.eq(w.starts, 1, "and nothing follows")
    local record = FM.TimingRecords()[1]
    H.eq(record.why, "login", "its record says what asked for it")
end)

H.test("first pass: its record says how long a fight held it (FRV-866)", function()
    local FM, env, w = Login(function(_, env)
        local ms = 0
        env.debugprofilestop = function()
            ms = ms + 1
            return ms
        end
    end)
    w.Step(5)
    w.combat = true
    w.To(w.at() + 20)
    w.combat = false
    w.To(w.at() + 60)
    local record = FM.TimingLast("pass")
    H.eq(record.count.held >= 19 and record.count.held <= 21, true, "20 seconds: " .. tostring(record.count.held))
    H.eq(record.wall > record.count.held, true, "the rest it worked")
end)

H.test("first pass: none with Auto-refresh off, the marketplace off or no snapshot", function()
    local FM, env, w = Login(function(FM) FM.GetSettings().tablePicksLock = nil end)
    w.To(60)
    H.same({ w.starts, FM.trade }, { 0, nil }, "Auto-refresh off")
    H.eq(Open(FM, w), true, "the opening computes")
    FM, env, w = Login(function(FM) FM.MarketEnabled = function() return false end end)
    w.To(60)
    H.same({ w.starts, FM.trade }, { 0, nil }, "the marketplace off")
    FM, env, w = Login(function(FM) FM.R().last = nil end)
    w.To(60)
    H.same({ w.starts, FM.trade }, { 0, nil }, "no snapshot yet")
end)

H.test("first pass: a feed import at login makes the rows, nothing runs twice", function()
    -- the import still runs when the five seconds are over, its own pass follows it
    local FM, env, w = Login(function(FM) FM.feedImporting = true end)
    w.To(8)
    H.eq(w.starts, 0, "it waits for the import")
    FM.feedImporting = nil
    FM.OnDeepScanSaved("feed")
    w.To(60)
    H.same({ w.starts, FM.TimingRecords()[1].why }, { 1, "feed" }, "the import's pass alone")
    -- the import was done before
    FM, env, w = Login()
    w.To(1)
    FM.OnDeepScanSaved("feed")
    w.To(60)
    H.eq(w.starts, 1, "an import done before the five seconds: its pass alone")
end)

H.test("first pass: it starts after a fight, a deep scan or an import, not in it", function()
    for what, hold in pairs({
        ["a fight"] = function(_, w, on) w.combat = on end,
        ["a deep scan read"] = function(FM, _, on) FM.deep = on and { state = "walking" } or nil end,
        ["a deep scan saved"] = function(FM, _, on) FM.deep = on and { state = "saving" } or nil end,
        ["an import"] = function(FM, _, on) FM.feedImporting = on or nil end,
    }) do
        local FM, _, w = Login()
        hold(FM, w, true)
        w.To(20)
        H.eq(w.starts, 0, what .. ": it waits")
        hold(FM, w, false)
        w.To(60)
        H.same({ w.starts, FM.TradeBusy(), type(FM.trade.crafts) }, { 1, false, "table" }, what .. " over: it runs")
    end
end)

H.test("first pass: a fight in the middle stops it, also in its plan; after it the same pass goes on", function()
    local whole = Opened()
    for _, step in ipairs({ 2, 9, 14 }) do
        local FM, env, w = Login()
        w.Step(step)
        w.combat = true
        env.Frame()
        local ms = env.ms
        for _ = 1, 64 * 10 do env.Frame() end
        H.eq(FM.TradeBusy(), true, "step " .. step .. ": ten seconds of a fight: not done")
        H.eq(env.ms - ms < 1, true, "and next to no work meanwhile")
        w.combat = false
        w.To(60)
        H.same({ w.starts, FM.TradeBusy(), FM.trade.err }, { 1, false, nil }, "the fight over: the same pass, to its end")
        H.eq(M.Text(FM, FM.trade), whole, "with the same numbers")
    end
end)

H.test("first pass: a fight that begins while it waits for Questie's data holds the read and its start", function()
    local ITEMS, read = 801, 0 -- one more than the read takes in one go; how many are read
    local function Questie(_, env)
        read = 0
        local ids = {}
        for i = 1, ITEMS do ids[i] = i end
        env.LibQuestieDB = { RequireContract = function() return true end, Npc = {}, Item = {
            GetAllIds = function() return ids end,
            class = function()
                read = read + 1
                return 0
            end } }
    end
    -- in the middle of the read
    local FM, env, w = Login(Questie, QUESTIE_FILES)
    w.To(8)
    H.same({ FM.TradeBusy(), w.starts, read > 0 and read < ITEMS }, { true, 0, true }, "it waits for the read")
    w.combat = true
    env.Frame()
    local n = read
    w.To(20)
    H.same({ read - n, w.starts }, { 0, 0 }, "a fight: the read waits")
    w.combat = false
    w.To(60)
    H.same({ read, w.starts, FM.TradeBusy(), FM.trade.err }, { ITEMS, 1, false, nil }, "the fight over: the read, then the pass")
    -- in the frame the read ends
    FM, env, w = Login(Questie, QUESTIE_FILES)
    while read < ITEMS do env.Frame() end
    H.eq(w.starts, 0, "read, the pass starts in the next frame")
    w.combat = true
    w.To(w.at() + 10)
    H.same({ FM.TradeBusy(), w.starts }, { true, 0 }, "a fight: it does not start")
    H.eq(Open(FM, w), false, "opened: nothing new starts")
    w.To(w.at() + 10)
    H.same({ w.starts, FM.TradeBusy() }, { 1, false }, "you wait for it: it runs in the fight")
    -- opened while the read is held
    FM, env, w = Login(Questie, QUESTIE_FILES)
    w.To(8)
    w.combat = true
    w.To(12)
    Open(FM, w)
    w.To(40)
    H.same({ read, w.starts, FM.TradeBusy() }, { ITEMS, 1, false }, "opened: the read and the pass go on")
end)

H.test("first pass: the marketplace opened while it runs shows that pass, also in a fight; no second one", function()
    local FM, env, w = Login()
    w.Step(4)
    w.combat = true
    for _ = 1, 64 do env.Frame() end
    H.eq(FM.TradeBusy(), true, "held by the fight")
    H.eq(Open(FM, w), false, "opened: nothing new starts")
    w.To(w.at() + 10)
    H.same({ w.starts, FM.TradeBusy(), #FM.trade.picks > 0 }, { 1, false, true }, "you wait for it: it goes on in the fight")
    H.eq(M.Text(FM, FM.trade), Opened(), "with the numbers Refresh makes")
    -- opened before it begins: the opening's pass is the only one
    FM, env, w = Login()
    w.To(2)
    H.eq(Open(FM, w), true, "opened two seconds after login: computed at once")
    w.To(60)
    H.eq(w.starts, 1, "nothing five seconds after login")
end)

H.test("first pass: a deep scan that begins in the middle holds it, its rows are of the new snapshot", function()
    local FM, env, w = Login()
    w.Step(5)
    FM.deep = { state = "walking" }
    for _ = 1, 64 * 5 do env.Frame() end
    H.eq(FM.TradeBusy(), true, "held by the scan")
    FM.deep = nil
    env.clock = env.clock + 60
    FM.R().last = { t = env.clock, fp = FM.R().last.fp }
    FM.OnDeepScanSaved()
    w.To(60)
    H.same({ FM.TradeBusy(), FM.trade.t, FM.trade.err }, { false, env.clock, nil }, "computed for the new snapshot")
    local passes = {}
    for _, record in ipairs(FM.TimingRecords()) do
        if record.kind == "pass" then passes[#passes + 1] = record.why .. ", again: " .. tostring(record.again) end
    end
    H.same(passes, { "login, again: scan" }, "by the pass that ran, started again")
end)

H.test("first pass: the Items tab's own pass comes after it", function()
    local FM, env, w = Login()
    w.Step(13)
    H.same({ FM.DatabaseBusy(), FM.DatabaseHeld(), (FM.DatabaseProgress()) }, { true, "pass", 0 },
        "asked for at login too, it waits while the first pass runs")
    w.To(60)
    local done, all = FM.DatabaseProgress()
    H.same({ FM.DatabaseBusy(), done == all and all > 0 }, { false, true }, "then works every price out")
    FM, env, w = Login(function(_, _, w) w.combat = true end)
    w.To(5.2)
    w.combat = false
    H.eq(FM.DatabaseHeld(), "pass", "both held by a fight: the first pass goes first")
end)

H.test("first pass: item data that loads late follows in the background, three times at most; your own changes do not", function()
    local FM, _, w = Login()
    w.To(30)
    H.eq(w.starts, 1, "the first pass")
    local at = FM.trade.pickAt
    for i = 1, 5 do
        FM.DataMoved("recipes", true)
        w.To(30 + i * 30)
        H.eq(w.starts, 1 + math.min(i, 3), "late data " .. i)
    end
    H.eq(FM.trade.pickAt, at, "the plan is kept")
    FM, _, w = Login()
    w.To(30)
    FM.DataMoved("stock")
    FM.DataMoved("recipes", true)
    w.To(90)
    H.eq(w.starts, 1, "your bags changed: nothing in the background")
    H.eq(Open(FM, w), true, "the opening computes")
    -- the data deleted (/ffm wipe confirm), then a purchase
    FM, _, w = Login()
    w.To(30)
    FM.R().last = nil
    FM.DataMoved("buy")
    FM.DataMoved("recipes", true)
    w.To(90)
    H.eq(w.starts, 1, "no snapshot: nothing to compute")
end)

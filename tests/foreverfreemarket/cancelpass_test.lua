-- ForeverFreeMarket trade/calc/Cancel.lua: Cancel on the loader stops the computing, the table is as it was before (FRV-1208).
-- Rules:
--   * a Cancel at any moment of a pass (a deep scan's, a changed setting's, Refresh's, one queued behind another) brings back
--     the trade shown before, the same table with the same rows, plan, amounts, frozen and set picks; in the frame of its end
--     (the plan is made) it does nothing
--   * nothing starts by itself after it: not the table's tick, the window opened, a tab, a minute; what came waits for Refresh,
--     which glows and says why. Refresh then makes what it makes without a Cancel
--   * a purchase, mail, bags or a craft have the plan shown read again by a light pass, also with a newer snapshot there
--   * a new deep scan and a changed setting start a pass as ever
--   * the first pass of a session: "Not computed yet: click Refresh.", or the plan saved at logout
--   * a scan's line of the history is stored once, whenever the Cancel came
--   * what waits for the pass's end is told; its timing record has the flag z, which /ffm perf names and does not count
-- Farm's, Upgrades' and Level up's own: farm_test.lua, upgradestab_test.lua, leveling_test.lua; the button: busyoverlay_test.lua

local H = require("harness")
local M = require("passmarket")
local W = require("holdings")

local FILES = {}
for i, file in ipairs(W.FILES) do FILES[i] = file end
FILES[#FILES + 1] = H.MARKET_TABLE

local TAB = function(w, id) return w.FM.TableUI.TAB_BY_ID[id] end

-- The market with its first plan, every trigger but the login's and your auctions' ticked, from now on one timer a step
-- (w.Step), one piece of work each
local function Load()
    local w = W.Load(FILES)
    local FM, env = w.FM, w.env
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do FM.GetSettings()[trigger.key] = trigger.id ~= "login" and trigger.id ~= "auctions" end
    FM.FRAME_BUDGET.quiet, FM.FRAME_BUDGET.loader = 0, 0
    local queue = {}
    env.C_Timer.After = function(_, fn) queue[#queue + 1] = fn end
    function w.Step()
        local fn = table.remove(queue, 1)
        if fn then fn() end
        return fn ~= nil
    end
    env.FlushTimers = function()
        for _ = 1, 100000 do
            if not w.Step() then return end
        end
        error("timers keep queueing new timers")
    end
    w.starts = 0
    local start = FM.StartTrade
    FM.StartTrade = function(...)
        w.starts = w.starts + 1
        return start(...)
    end
    return w
end

-- A deep scan like the one before, a minute later
local function Scan(w)
    local FM, last = w.FM, w.FM.R().last
    w.env.clock = w.env.clock + 60
    local new = {}
    for name, value in pairs(last) do new[name] = value end
    new.t = w.env.clock
    FM.R().last = new
    FM.DataMoved("scan")
    FM.OnDeepScanSaved("scan")
end

-- What you kept of picks: the frozen and the set ones as text
local function Kept(FM)
    local out = {}
    for _, e in ipairs(FM.FrozenPickList()) do out[#out + 1] = "frozen " .. e.key .. " " .. tostring(e.pick.amount) end
    for _, e in ipairs(FM.SetPickList()) do out[#out + 1] = "set " .. e.key .. " " .. tostring(e.amount) .. " " .. tostring(e.gotPlan) end
    return table.concat(out, "\n")
end

-- The table's own looks: its draw, its tick, the window opened, every tab, a minute
local function Looks(w)
    local FM = w.FM
    for _ = 1, 3 do
        w.env.clock = w.env.clock + 20
        for _, tab in ipairs(FM.TableUI.TABS) do
            FM.TabWaits(tab)
            if not tab.farm then FM.FollowTabInputs(tab) end
        end
        FM.FollowInputs()
        FM.EnsureTrade()
        FM.EnsureTrade(true)
        w.env.FlushTimers()
    end
end

local function Cancel(w, id) return w.FM.TableBusyOf(id or "picks").Cancel() end

local CAUSES = {
    { "a deep scan", Scan },
    { "a changed setting", function(w)
        w.FM.GetSettings().tableInvestPicks = (w.FM.GetSettings().tableInvestPicks or 3) % 5 + 1
        w.FM.GetSettings().tablePicksDynamic = false
        w.FM.RequestPass("inputs")
    end },
    { "Refresh", function(w) w.FM.sources = nil w.FM.RequestPass("refresh") end },
}

for _, cause in ipairs(CAUSES) do
    H.test("cancel: " .. cause[1] .. "'s pass stopped at any step leaves the table as it was", function()
        local w = Load()
        local FM = w.FM
        FM.FreezePick(M.BELT)
        FM.SetPickAmount(M.VEST, 7)
        w.env.FlushTimers()
        local ended, stops, at = false, 0, 0
        while at < 5000 do
            local trade, before, kept = FM.trade, M.Text(FM, FM.trade), Kept(FM)
            cause[2](w)
            H.eq(FM.TradeBusy(), true, "it computes")
            for _ = 1, at do
                if FM.TradeBusy() then w.Step() end
            end
            if not FM.TradeBusy() then ended = true break end
            if Cancel(w) then
                stops = stops + 1
                H.eq(FM.trade == trade, true, "step " .. at .. ": the trade of before")
                H.eq(M.Text(FM, FM.trade), before, "step " .. at .. ": its rows and plan")
                H.eq(Kept(FM), kept, "step " .. at .. ": your frozen and set picks")
                H.same({ FM.TradeBusy(), FM.trade.busy or false, FM.PlanPending() and true or false }, { false, false, false }, "nothing runs")
            else
                H.eq(FM.TradeProgress() > 0.9, true, "refused only at its end, not at " .. tostring(FM.TradeProgress()))
                M.Settle(FM, w.env)
                H.eq(FM.trade == trade, false, "which then comes")
            end
            local starts = w.starts
            w.env.FlushTimers()
            H.eq(w.starts, starts, "step " .. at .. ": no slice, no new start of it")
            at = at + (at < 30 and 1 or 7) -- (the first ones, then every seventh: the pass has several hundred, FRV-867)
        end
        H.eq(ended and stops > 10, true, "every step of a pass: " .. stops .. " stopped")
    end)
end

H.test("cancel: after it nothing computes by itself, Refresh glows, says why and makes the plan of one nobody cancelled", function()
    local w, other = Load(), Load()
    local FM = w.FM
    Scan(w)
    for _ = 1, 12 do w.Step() end
    H.eq(Cancel(w), true, "stopped")
    local starts = w.starts
    Looks(w)
    H.eq(w.starts, starts, "the ticks, the window and the tabs start nothing")
    for _, id in ipairs({ "picks", "latest", "flips", "learn" }) do
        local waits = FM.TabWaits(TAB(w, id))
        H.eq(waits, "newer AH data", id .. ": Refresh glows")
        H.eq(FM.CancelText(TAB(w, id), waits), "You cancelled the computing: newer AH data waits.", id .. ": and says why")
    end
    FM.RequestPass("refresh")
    M.Settle(FM, w.env)
    H.eq(FM.TabWaits(TAB(w, "picks")), nil, "Refresh: nothing waits any more")
    H.eq(FM.Cancelled(), false, "and nothing is cancelled")
    Scan(other)
    Looks(other)
    other.FM.RequestPass("refresh")
    M.Settle(other.FM, other.env)
    H.eq(M.Text(FM, FM.trade), M.Text(other.FM, other.FM.trade), "the same rows and plan")
end)

H.test("cancel: Refresh's own pass cancelled, with nothing new: Refresh still glows", function()
    local w = Load()
    w.FM.RequestPass("refresh")
    w.Step()
    H.eq(Cancel(w), true, "stopped")
    local waits = w.FM.TabWaits(TAB(w, "picks"))
    H.eq(waits ~= nil, true, "it glows")
    H.eq(w.FM.CancelText(TAB(w, "picks"), waits), "You cancelled the computing.", "with what you did")
end)

H.test("cancel: a pass queued behind the one that runs is dropped too, what waits for either is told", function()
    local w = Load()
    local FM, told = w.FM, {}
    FM.RequestPass("refresh", function() told[#told + 1] = "first" end)
    while FM.TradeProgress() < 13 / 14 do w.Step() end
    FM.RequestPass("refresh", function() told[#told + 1] = "second" end)
    H.eq(Cancel(w), true, "stopped")
    H.eq(#told, 2, "both told: " .. table.concat(told, ", "))
    local starts = w.starts
    w.env.FlushTimers()
    H.same({ w.starts, #told, FM.TradeBusy() }, { starts, 2, false }, "none follows, none is told twice")
    H.eq((FM.SetPickAmount(M.BELT, 9)), true, "an amount can be edited right away")
end)

H.test("cancel: a purchase after it counts in the plan shown, with a newer snapshot there and without a new pass", function()
    local w = Load()
    local FM = w.FM
    Scan(w)
    for _ = 1, 8 do w.Step() end
    H.eq(Cancel(w), true, "stopped")
    local pick
    for _, p in ipairs(FM.trade.picks) do
        if not pick and p.kind == "craft" and FM.PickBuysLeft(p)[1] then pick = p end
    end
    local buy, starts, picks = FM.PickBuysLeft(pick)[1], w.starts, #FM.trade.picks
    local n = math.floor(buy.ah / 2)
    H.eq(n > 0, true, "a material to buy")
    W.Buy(w, buy.key, n, 100)
    H.same({ w.starts, W.LastPass(w).flags:find("l", 1, true) ~= nil, W.LastPass(w).flags:find("x", 1, true) }, { starts, true, nil },
        "a light pass read the plan again")
    H.eq(#FM.trade.picks, picks, "the same picks")
    local left
    for _, p in ipairs(FM.trade.picks) do
        if p.key == pick.key then
            for _, b in ipairs(FM.PickBuysLeft(p)) do if b.key == buy.key then left = b.ah end end
        end
    end
    H.eq(left, buy.ah - n, "what is still to buy")
    W.Mailbox(w)
    W.TakeMail(w)
    W.Loot(w, M.LEATHER, 3)
    H.eq(w.starts, starts, "mail and bags start no pass either")
    H.eq(FM.TabWaits(TAB(w, "picks")), "newer AH data", "the newer data still wait")
end)

H.test("cancel: a new deep scan and a changed setting compute again", function()
    local w = Load()
    local FM = w.FM
    Scan(w)
    w.Step()
    Cancel(w)
    w.env.FlushTimers()
    H.eq(FM.TradeBusy(), false, "stopped")
    Scan(w)
    H.eq(FM.TradeBusy(), true, "another deep scan: a pass")
    M.Settle(FM, w.env)
    H.eq(FM.trade.t, w.env.clock, "of it")
    FM.RequestPass("refresh")
    w.Step()
    Cancel(w)
    FM.FollowInputs()
    w.env.FlushTimers()
    H.eq(FM.Cancelled(), true, "stopped again")
    FM.GetSettings().tablePicksDynamic = not FM.GetSettings().tablePicksDynamic
    FM.FollowInputs()
    local starts = w.starts
    w.env.FlushTimers()
    H.same({ w.starts > starts, FM.Cancelled() }, { true, false }, "a setting you change: a pass")
end)

H.test("cancel: the first pass of a session leaves one line on every tab, and nothing starts it again", function()
    local w = Load()
    local FM = w.FM
    FM.trade = nil
    FM.EnsureTrade()
    H.eq(FM.TradeBusy(), true, "the first pass")
    w.Step()
    H.eq(Cancel(w, "latest"), true, "stopped")
    local starts = w.starts
    Looks(w)
    H.eq(w.starts, starts, "it does not start again")
    for _, id in ipairs({ "picks", "latest", "flips", "learn" }) do
        H.eq(FM.TableEmptyText(id, 0), "Not computed yet: click Refresh.", id .. ": the one line")
        H.eq(FM.TabWaits(TAB(w, id)) ~= nil, true, id .. ": Refresh glows")
    end
    for _, id in ipairs({ "sell", "buy", "auctions", "database" }) do
        H.same({ FM.NotComputedText(TAB(w, id)), FM.Cancelled(TAB(w, id)) }, { nil, false }, id .. ": no pass makes its list, its own text")
    end
    FM.RequestPass("refresh")
    M.Settle(FM, w.env)
    H.eq(#FM.trade.crafts > 0 and FM.trade.picks ~= nil, true, "Refresh computes everything")
end)

H.test("cancel: without a plan from before a changed setting computes, one changed before the click waits", function()
    local w = Load()
    local FM, s = w.FM, w.FM.GetSettings()
    FM.trade = nil
    FM.EnsureTrade()
    FM.FollowInputs()
    w.Step()
    s.tablePicksDynamic = not FM.PicksDynamic()
    H.eq(Cancel(w, "latest"), true, "stopped")
    H.eq(FM.trade, nil, "nothing from before")
    local starts = w.starts
    FM.FollowInputs()
    w.env.FlushTimers()
    H.eq(w.starts, starts, "changed before the click: it waits")
    s.tablePicksDynamic = not FM.PicksDynamic()
    FM.FollowInputs()
    w.env.FlushTimers()
    M.Settle(FM, w.env)
    H.same({ w.starts > starts, FM.trade ~= nil and FM.trade.picks ~= nil }, { true, true }, "changed after it: rows and a plan")
end)

H.test("cancel: a completed pick the plan step let go is back, one you ignored meanwhile is not", function()
    for _, ignored in ipairs({ false, true }) do
        local w = Load()
        local FM = w.FM
        FM.FreezePick(M.BELT)
        w.env.FlushTimers()
        local done = false
        local isDone = FM.PickDone
        FM.PickDone = function(p) return done and p.key == M.BELT or isDone(p) end
        H.eq(FM.FrozenPickEntry(M.BELT) ~= nil, true, "frozen")
        done = true
        FM.RequestPass("refresh")
        while FM.FrozenPickEntry(M.BELT) do H.eq(w.Step(), true, "a step to run") end
        if ignored then
            local was = FM.IsExcluded
            FM.IsExcluded = function(key) return key == M.BELT or was(key) end
        end
        H.eq(Cancel(w), true, "stopped inside the plan's step")
        H.eq(FM.FrozenPickEntry(M.BELT) ~= nil, not ignored, ignored and "ignored: gone" or "back")
    end
end)

H.test("cancel: a deep scan's line of the history is stored once, at whatever step the Cancel came", function()
    local w = Load()
    local FM = w.FM
    local function Lines() return #FM.R().track.h end
    for at = 0, 60, 3 do
        local before = Lines()
        Scan(w)
        for _ = 1, at do if FM.TradeBusy() then w.Step() end end
        if FM.TradeBusy() then Cancel(w) end
        w.env.FlushTimers()
        FM.RequestPass("refresh")
        M.Settle(FM, w.env)
        H.eq(Lines() - before, 1, "step " .. at .. ": one line")
    end
end)

H.test("cancel: the timing record is flagged z, named by /ffm perf and left out of its medians", function()
    local w = Load()
    local FM = w.FM
    local function Counted() -- the lines of the counted passes
        local out, on = {}, false
        for _, line in ipairs(FM.TimingLines()) do
            on = on or line:find("^The passes counted") ~= nil
            if on then out[#out + 1] = line end
        end
        return table.concat(out, "\n")
    end
    local before = Counted()
    FM.RequestPass("refresh")
    w.Step()
    Cancel(w)
    H.eq(W.LastPass(w).flags:find("z", 1, true) ~= nil, true, "its flag")
    H.eq(Counted(), before, "not counted")
    local text = table.concat(FM.TimingLines(), "\n")
    H.eq(text:find("Refresh: cancelled", 1, true) ~= nil, true, "named: " .. text)
    H.eq(FM.TimingSummary(FM.TimingLast("pass")):find("^Computing cancelled") ~= nil, true, "the chat's line")
end)

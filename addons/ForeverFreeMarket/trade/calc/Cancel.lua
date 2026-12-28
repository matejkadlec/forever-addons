local _, FM = ...

-- What the Cancel button of the loader does (ui/table/Busy.lua, FRV-1208): the computing that runs stops at once and the table
-- shows what it showed before
--   * the marketplace's pass: its result is dropped and the trade shown before it is back, the same table with its rows, plan,
--     amounts and progress and with what you did to it meanwhile. What its plan step took out of your frozen and set picks is
--     back too (TC.KeptPicks). A saved deep scan stays saved; its line of the craft numbers' history is stored by a pass
--     (RECORD_STEP), once: by the cancelled one when it came that far, else by the next one
--   * it does not start again by itself: the marketplace holds (TC.stopped) until a pass starts. What a pass was owed for waits
--     for Refresh (FM.DataHold, FM.HoldInputs), one queued behind it is dropped, and only Refresh, a new deep scan or feed
--     import and an input you change start one (STARTS), all but Refresh with their trigger ticked, as ever
--   * buying goes on: a purchase, a craft, a mail, your bags and your auctions have the plan shown read again by a light pass
--     (TC.CancelGate), from the snapshot it was made with, also with a newer one there. Where that cannot be they wait
--   * Farm, the scoring of Upgrades (trade/Upgrades.lua) and the route of Level up (ui/LevelUp.lua) are computings of their own
--     and hold each for itself: a pass you cancelled does not keep Farm from its first look
local TC = FM.TradeCalc

local type = type
local next = next
local pairs = pairs
local ipairs = ipairs
local string_format = string.format

local pass, PassEnd = TC.pass, TC.PassEnd

-- The causes that start a pass after a Cancel as ever: you asked for it, or there is something new to compute
local STARTS = { refresh = true, scan = true, feed = true, inputs = true }

-- The causes that have the plan shown read again after a Cancel: what changes your bags, mail and gold, and your auctions
local READS = { post = true, cancel = true, sale = true }
for cause in pairs(TC.HOLDINGS) do READS[cause] = true end

-- The tabs with a computing of their own, by id: their inputs wait for that one (FM.HoldInputs)
local OWN = { farm = true, upgrades = true, favsGear = true, ignoredGear = true, database = true }

---------------------------------------------------------------- your picks as the plan step found them

local function Mine(saved)
    local mine = type(saved) == "table" and saved[FM.PlayerName()]
    return type(mine) == "table" and mine or {}
end

local function Copy(list)
    local out = {}
    for key, e in pairs(list) do out[key] = e end
    return out
end

-- Your frozen and set picks as a new plan keeps them (FM.KeptFrozenPicks, FM.KeptSetPicks): the frozen ones, the completed
-- ones that left and the set ones. Both drop the completed and ignored ones of what is saved before the plan is there, so what
-- went is kept for a Cancel (pass.dropped): the entries by item, what each set pick had by the plan before (gotPlan) and the
-- picks its trade.pickSpent got
function TC.KeptPicks(out)
    local r = FM.R()
    local dropped = pass.dropped or { char = FM.PlayerName(), frozen = {}, set = {}, gotPlan = {}, spent = {} }
    pass.dropped = dropped
    local wasFrozen, wasSet, wasSpent = Copy(Mine(r.frozenPicks)), Copy(Mine(r.setPicks)), {}
    for _, e in pairs(wasSet) do
        if type(e) == "table" and dropped.gotPlan[e] == nil then dropped.gotPlan[e] = e.gotPlan or false end
    end
    local function Spent() return type(FM.trade) == "table" and type(FM.trade.pickSpent) == "table" and FM.trade.pickSpent or {} end
    for _, p in ipairs(Spent()) do wasSpent[p] = true end
    local frozen, completed, spent = FM.KeptFrozenPicks()
    out.pickSpent = spent
    local set = FM.KeptSetPicks()
    local isFrozen, isSet = Mine(r.frozenPicks), Mine(r.setPicks)
    for key, e in pairs(wasFrozen) do if isFrozen[key] == nil then dropped.frozen[key] = e end end
    for key, e in pairs(wasSet) do if isSet[key] == nil then dropped.set[key] = e end end
    for _, p in ipairs(Spent()) do if not wasSpent[p] then dropped.spent[p] = true end end
    return frozen, completed, set
end

-- They are as they were before the plan step; one you ignored meanwhile stays out
local function PutBack(dropped, trade)
    if not dropped or dropped.char ~= FM.PlayerName() then return end
    for key, e in pairs(dropped.frozen) do
        if not FM.FrozenPickEntry(key) and not FM.IsExcluded(key) then FM.SaveFrozenPick(key, e) end
    end
    for key, e in pairs(dropped.set) do
        if not FM.SetPickEntry(key) and not FM.IsExcluded(key) then FM.SaveSetPick(key, e) end
    end
    for e, got in pairs(dropped.gotPlan) do e.gotPlan = got or nil end
    if trade and type(trade.pickSpent) == "table" and next(dropped.spent) then
        local left = {}
        for _, p in ipairs(trade.pickSpent) do
            if not dropped.spent[p] then left[#left + 1] = p end
        end
        trade.pickSpent = left[1] and left or nil
    end
end

---------------------------------------------------------------- the marketplace's pass

-- The trade shown before the pass (pass.before) is shown again, the same table: the pass showed a copy of it meanwhile, whose
-- fields it gets back with what you did to them. Without rows or a plan from before (the first pass of a session) the plan
-- saved at logout, else none: "Not computed yet" (FM.NotComputedText)
local function TradeBefore()
    local before, shown = pass.before, FM.trade
    if type(before) ~= "table" or before.empty or type(shown) ~= "table" or before.rowless and not before.picks then
        before = nil
    elseif shown ~= before then
        local busy = before.busy
        for name in pairs(before) do
            if shown[name] == nil then before[name] = nil end
        end
        for name, value in pairs(shown) do before[name] = value end
        before.busy = busy
    end
    FM.trade = before
    if not before and FM.ShowSavedPlan then FM.ShowSavedPlan() end
    return FM.trade
end

-- Stops the pass that runs, as if it had never started. false: none runs, or its plan is made and only its table is left to
-- draw, in the next frame (pass.made). tab: the one whose loader was clicked
function FM.CancelTrade(tab)
    if not TC.running or pass.made then return false end
    local timing, dones, dropped, alone = pass.timing, pass.dones, pass.dropped, pass.alone
    for _, fn in ipairs(TC.DropQueued()) do dones[#dones + 1] = fn end
    -- its slices, its new start and its wait for Questie's data end by themselves (GoesOn, pass.start)
    pass.run, pass.start, pass.rowsOf, pass.planning, pass.dones, pass.dropped = nil, nil, nil, false, {}, nil
    TC.running, TC.reader, TC.planRequested, TC.planAuto = false, nil, false, nil
    if FM.AskHeld then FM.AskHeld(nil) end
    PassEnd()
    pass.ended = nil -- (the next one is no "Computing again...")
    TC.stopped = true
    local trade = TradeBefore()
    pass.before = nil
    PutBack(dropped, trade)
    FM.DataHold(pass.cause)
    FM.HoldInputs(function(id) return not OWN[id] end)
    if tab and tab.levelUp and FM.HoldLevelRoute then FM.HoldLevelRoute() end
    if trade then TC.FollowLater(trade) end -- the AH searches that came while it ran (FRV-390)
    if FM.RefreshTable then FM.RefreshTable() end
    TC.RunDones(dones)
    FM.TimingDone(timing, (alone and "k" or "") .. "z")
    if FM.PicksSettle then FM.PicksSettle(true) FM.FlipsJudged() end -- what came for the plan while it ran, as at its end
    FM.DataAfterPass()
    return true
end

-- A cause asks for a pass (FM.RequestPass). First return: whether it gets none because you cancelled the last one; second:
-- whether the plan shown is read again for it instead. again: a light pass for it could not hold the plan
function TC.CancelGate(cause, onDone, again)
    if not TC.stopped or TC.running or STARTS[cause] or not TC.HasSnapshot() or FM.DataOwed(STARTS) then return false end
    FM.DataHold(again and cause or nil)
    if not READS[cause] or again then return true, false end
    if FM.LightPass(cause, onDone) then return true, true end
    FM.DataHold(cause)
    return true, false
end

---------------------------------------------------------------- Farm's pass

-- Stops it (trade/Farm.lua): its slices end by themselves (state.run), the spots shown stay. false: none runs
function FM.CancelFarm()
    local state, last = FM.farm, FM.R().last
    if not state.busy then return false end
    state.run, state.busy, state.again, state.ended = (state.run or 0) + 1, false, false, nil
    state.stopped = { t = last and last.t }
    FM.HoldInputs(function(id) return id == "farm" end)
    if FM.RefreshTable then FM.RefreshTable() end
    return true
end

-- Whether it holds since a Cancel: until it runs again, by Refresh, a changed filter or a newer snapshot (each but Refresh with
-- its trigger ticked)
function FM.FarmStopped()
    local stopped, last = FM.farm and FM.farm.stopped, FM.R().last
    return stopped ~= nil and (stopped.t == (last and last.t) or not FM.AutoTrigger(FM.DataCause()))
end

---------------------------------------------------------------- what the tabs say

-- Whether the numbers of a tab (nil: the plan) were being computed when you cancelled, and nothing has computed them since
function FM.Cancelled(tab)
    if tab and (tab.upgrades or tab.gearView) then return FM.UpgradesStopped ~= nil and FM.UpgradesStopped() end
    if tab and tab.farm then return FM.farm ~= nil and not FM.farm.busy and FM.FarmStopped() end
    if tab and tab.levelUp and FM.LevelStopped and FM.LevelStopped() then return true end
    if tab and (tab.sell or tab.buy or tab.auctions or tab.database) then return false end -- (no pass makes their lists)
    return TC.stopped == true and not TC.running
end

-- What waits for Refresh on a tab for no other reason than your Cancel (FM.TabWaits, FM.PlanWaits); nil: nothing
local CANCELLED = "the computing you cancelled"
function FM.CancelWaits(tab)
    return FM.Cancelled(tab) and CANCELLED or nil
end

-- What waits on a tab (FM.TabWaits) as a sentence, for Refresh's tooltip and the tab's texts, when you cancelled its computing;
-- nil: you did not
function FM.CancelText(tab, waits)
    if not FM.Cancelled(tab) then return nil end
    local gear = tab and (tab.upgrades or tab.gearView)
    local text, last = "You cancelled the " .. (gear and "scoring" or "computing"), FM.R().last
    local of = not gear and (tab and tab.farm and FM.farm or FM.trade) or nil -- whose snapshot is the one of the numbers shown
    if waits == "newer AH data" or type(of) == "table" and of.t and last and of.t ~= last.t then
        return text .. ": newer AH data waits."
    end
    if not waits or waits == CANCELLED or waits == FM.NO_PLAN then return text .. "." end
    return text .. ". Waiting for Refresh: " .. waits .. "."
end

-- The one line of a tab that has no numbers because you cancelled its first computing, or of an Upgrades list the scoring had
-- found nothing for yet; nil: it has some, or you did not
FM.NOT_COMPUTED = "Not computed yet: click Refresh."
function FM.NotComputedText(tab)
    if tab.gearView or not FM.Cancelled(tab) then return nil end
    if tab.upgrades then
        local done, total = FM.UpgradesProgress()
        return string_format("The scoring was stopped at %s of %s: click Refresh.", FM.FormatCount(done), FM.FormatCount(total))
    end
    local trade = FM.trade
    if tab.farm then return not FM.farm.rows and FM.NOT_COMPUTED or nil end
    if type(trade) == "table" and (not trade.rowless or tab.picks and trade.picks) then return nil end
    return FM.NOT_COMPUTED
end

-- The footer's note on Upgrades and the Gear views: how far the scoring was
function FM.ScoringStoppedNote()
    if not (FM.UpgradesStopped and FM.UpgradesStopped()) then return "" end
    local done, total = FM.UpgradesProgress()
    return string_format("  ·  scoring stopped at %s of %s", FM.FormatCount(done), FM.FormatCount(total))
end

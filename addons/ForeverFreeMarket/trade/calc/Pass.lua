local _, FM = ...

-- The pass itself: its steps from the sources to the plan (FM.StartTrade), the requests that come while it runs, the first
-- pass of a session and how far a pass is
local TC = FM.TradeCalc

local type = type
local pairs = pairs
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min

local AH_CUT, MARGIN, HISTORY_MIN, WINDOW_12H = TC.AH_CUT, TC.MARGIN, TC.HISTORY_MIN, TC.WINDOW_12H
local VENDOR_MIN_PROFIT, FLIP_SLICE, Minutes, FpView = TC.VENDOR_MIN_PROFIT, TC.FLIP_SLICE, TC.Minutes, TC.FpView
local CraftRow, Track, PruneHistory, AddHistory = TC.CraftRow, TC.Track, TC.PruneHistory, TC.AddHistory
local Averages, RefitRows = TC.Averages, TC.RefitRows
local FlipItem = TC.FlipItem
local Reading, UsualNow, FlipRow, FlipRowNow = TC.Reading, TC.UsualNow, TC.FlipRow, TC.FlipRowNow
local AddDeposit = TC.AddDeposit
local Safe, pass, PassStart, HOLD_SECONDS, GoesOn = TC.Safe, TC.pass, TC.PassStart, TC.HOLD_SECONDS, TC.GoesOn
local PassEnd, PassPart, Sliced, RECORD_STEP, Chain = TC.PassEnd, TC.PassPart, TC.Sliced, TC.RECORD_STEP, TC.Chain
local Pieces = TC.Pieces
local JudgeSell, Backfill, HOLDINGS = TC.JudgeSell, TC.Backfill, TC.HOLDINGS
local LearnInfo = TC.LearnInfo
local FollowLater = TC.FollowLater
local PLAN_STEP, ROW_FIELDS, YoursCount, Unchanged = TC.PLAN_STEP, TC.ROW_FIELDS, TC.YoursCount, TC.Unchanged

-- What was asked for while a pass ran: why (words of FM.TIMING_WHY joined by "+") and whether any of it needs everything
-- computed again, not only a new plan (FRV-565); nil while nothing was
local queued

local ComputeTrade          -- the pass (below); only FM.RequestPass starts one, and RunQueued the one it made wait

-- What one plan of the Picks tab is made of: a pass that makes no new plan keeps these. Every field
-- FM.ComputePicks writes belongs here (pickProfit and pickShort: the summary's Profit and why the plan has fewer picks,
-- FRV-126, FRV-133), then when and with what it was made
-- (pickNow, pickCarry, pickRemoved, pickListed: what the plan made again after an edit starts from; pickSetDropped: the
-- set picks it could not plan, nil once FM.DropFailedSetPicks has dropped them; FRV-188; pickPlaces, pickShare: the
-- places its last pass shared the budget over and the share its picks out of scope were judged with, FRV-240;
-- pickFrozenNeed: the gold its frozen and accepted picks need, FRV-627;
-- pickDynamic, pickCountWhy: a plan whose count the plan chose and why it chose that many, FRV-268; pickWide: the picks
-- that took the gold of the empty places, or what was left once all were filled (more, FRV-751), and the candidates no
-- pick even with it, FRV-243; pickMinSlots: the places a
-- dynamic count's minimum score is counted over when more than its picks, pickLeft: the picks of the plan before that
-- this one dropped and why, FRV-282; pickFormula: the Picks formula it was made with, FRV-368; pickMoved: the last change
-- of the data it read, FM.DataUnread, FRV-721; pickLinked: the links between its picks its totals count, FRV-722;
-- pickSoldBack: its crafts from held materials alone, whose finished units the next plans still list, FRV-792;
-- pickFrozenTook: what its frozen picks took of your units and the listings, for a pick made again after an edit, FRV-1033)
local PICK_FIELDS = { "picks", "pickLevels", "pickBudget", "pickSlots", "pickWhy", "pickRank", "pickExtra", "pickPlan",
    "pickNeed", "pickDeposits", "pickExpected", "pickGold", "pickFunds", "pickProfit", "pickShort", "pickAt", "pickT", "pickListings",
    "pickStock", "pickRecipes", "pickEdit", "pickOwned", "pickFrozenNeed", "pickNow", "pickCarry", "pickRemoved", "pickSetDropped", "pickListed",
    "pickSpent", "pickPlaces", "pickShare", "pickDynamic", "pickCountWhy", "pickWide", "pickMinSlots", "pickLeft", "pickFormula",
    "pickSettings", "pickInputs", "pickWait", "pickMoved", "pickLinked", "pickSoldBack", "pickFrozenTook" }
FM.PICK_FIELDS = PICK_FIELDS

-- The items any of your characters has a learned recipe of, [key] = true (FM.OwnPaceNow)
local function CraftedKeys(sources)
    local crafted = {}
    for _, craft in ipairs(sources.crafts) do
        if craft.learned then crafted[craft.key] = true end
    end
    for key, crafts in pairs(sources.variants or {}) do
        for _, craft in ipairs(crafts) do
            if craft.learned then crafted[key] = true end
        end
    end
    return crafted
end

-- The craft numbers "Past 3 days" averages stay the latest scan's alone (FRV-196): a row a material's reference
-- price raised, or one the budget prices for fewer crafts than the others (FRV-1143), is priced again without either for the
-- history line (its sell price judged the same way). pause: between two rows (Pieces)
local function LadderRows(rows, view, pause)
    local ladderView
    local out = {}
    for i, row in ipairs(rows) do
        if (row.refUsed or row.batchMore) and row.craft then
            ladderView = ladderView or setmetatable({ noRef = true }, { __index = view })
            local again = CraftRow(row.craft, ladderView)
            JudgeSell(again)
            out[i] = again
        else
            out[i] = row
        end
        pause()
    end
    return out
end

-- The materials of this pass's recipes listed in the latest snapshot: their reference prices are read sliced
-- before the rows (each one parses the item's records). pause: between two recipes (Pieces)
local function ListedMaterials(sources, view, pause)
    local keys, seen = {}, {}
    for _, list in ipairs({ sources.crafts or {}, sources.later or {} }) do
        for _, craft in ipairs(list) do
            for _, g in ipairs(craft.reagents or {}) do
                local p = not seen[g.key] and view.Get(g.key)
                if p and p.ladder[1] then keys[#keys + 1] = g.key end
                seen[g.key] = true
            end
            pause()
        end
    end
    return keys
end

-- "Past 3 days": each recipe at the averages of its stored numbers (out.past), and their spread on the rows of now
local function PastRows(out, sources, nowMinutes, pause)
    local avg, scans, estimated, since = Averages(nowMinutes, pause)
    out.pastScans, out.pastEstimated, out.pastSince = scans, estimated, since and (FM.EPOCH + since * 60)
    local past = {}
    for _, craft in ipairs(sources.crafts) do
        local a = avg[craft.key]
        local row = { key = craft.key, craft = craft, learned = craft.learned, avg = a, qty = a and a.qty or 0 }
        if a then
            -- profit of the average prices (an average of ratios would let one cheap scan dominate), at what
            -- one craft makes on average (FRV-412)
            local makes = FM.CraftYield(craft)
            row.sell, row.maxMat = a.sell, a.maxMat
            if a.cost then
                row.minSell = a.cost / (makes * (1 - AH_CUT))
                row.breakEven = row.minSell
                -- as a pair with max mat buy (see DeriveCraft)
                if a.maxMat and a.sell then row.minSell = math_max(row.minSell, a.sell / MARGIN) end
            end
            if a.cost and a.sell and a.cost > 0 then
                row.profit = a.sell * makes * (1 - AH_CUT) - a.cost
                row.p1g = row.profit / a.cost * 10000
            end
            a.p1g, a.minSell = row.p1g, row.minSell
        end
        past[#past + 1] = row
    end
    out.past = past
    for _, row in ipairs(out.crafts) do
        local a = avg[row.key]
        if a then
            row.sellMin, row.sellMax, row.avgN = a.sellMin, a.sellMax, a.n
            row.rawMin, row.rawMax, row.avgQty = a.rawMin, a.rawMax, a.qty
        end
    end
end

-- Every other character's own craft of the rows' products (FRV-622): the crafts to price (jobs) and the products they are of
-- (bases), a product's characters in their order (slots)
local function VariantJobs(out, sources)
    local baseOf, jobs, bases = {}, {}, {}
    for _, list in ipairs({ out.crafts, out.learn }) do
        for _, row in ipairs(list) do baseOf[row.key] = baseOf[row.key] or row end
    end
    for key, crafts in pairs(sources.variants or {}) do
        local base = baseOf[key]
        if base then
            local slots = {}
            bases[#bases + 1] = { row = base, slots = slots, n = #crafts }
            for i, craft in ipairs(crafts) do
                if craft == base.craft then
                    slots[i] = base
                else
                    jobs[#jobs + 1] = { base = base, craft = craft, slots = slots, i = i }
                end
            end
        end
    end
    return jobs, bases
end

-- What a vendor sells for less than the AH (the vendor resells before their buyers and usual prices are read)
local function VendorCandidates(sources, view)
    local candidates = {}
    for key, v in pairs(sources.vendors) do
        local offer = v.best
        local p = view.Get(key)
        if offer and not FM.SoldOut(offer) and p and p.ladder[1] then
            local floor = FM.MinListPrice(key, p)
            local sell = math_max(floor, p.ladder[1][1] - 1)
            local profit = sell * (1 - AH_CUT) - offer.unit
            if profit >= VENDOR_MIN_PROFIT then
                candidates[#candidates + 1] = { key = key, offer = offer, offers = v.offers, sell = sell, sellSrc = "ah",
                    floor = floor, atFloor = p.ladder[1][1] - 1 < floor,
                    profit = profit, p1g = profit / offer.unit * 10000, minSell = offer.unit / (1 - AH_CUT),
                    vendorUnit = offer.unit, qty = p.qty, own = p.own }
            end
        end
    end
    return candidates
end

-- The items a flip is looked for in, every one of the scan, and of them those a later step asks for without a row here
-- ([key] = true): your set picks, the picks shown now, the Dips you hold
local function FlipKeys(r, held)
    local keys, later = {}, {}
    for key in pairs(r.last.fp) do keys[#keys + 1] = key end
    for _, e in ipairs(FM.SetPickList and FM.SetPickList() or {}) do later[e.key] = true end
    for _, e in ipairs(held and held.picks or {}) do later[e.key or 0] = true end
    for _, e in pairs(type(r.dipWaits) == "table" and r.dipWaits or {}) do
        if type(e) == "table" and e.k then later[e.k] = true end
    end
    return keys, later
end

-- A new plan (out): the sniped items traced for its picks follow it (FRV-143, scan/sniper/List.lua). A completed pick that left
-- buys nothing more, unless the plan chose its item again
local function TellSniper(out, completed)
    local list = {}
    for _, key in ipairs(completed) do
        if not (out.pickRank and out.pickRank[key]) then list[#list + 1] = { key = key, buys = {} } end
    end
    for _, p in ipairs(list[1] and out.picks or {}) do list[#list + 1] = p end
    local ok, e = pcall(FM.SnipeFollowPlan, list[1] and list or out.picks, out.pickAt)
    if not ok and geterrorhandler then geterrorhandler()(e) end
end

---------------------------------------------------------------- a request while a pass runs (FRV-568)
-- It is handled by what it needs, so no second whole pass follows one whose rows are right:
--   * what the rows are made of (FM.RowsSignature) is as it was: the rows the pass makes are those the request needs. A
--     plan asked for before the plan step is made by that step, with the new input; one asked for later runs alone after
--     the pass, on its rows (Queue)
--   * something of it changed (the sources dropped, a new snapshot, ...): the rows would be thrown away, so the pass
--     gives up its work at the next slice and starts again at the first step (StartAgain). The table keeps the numbers
--     before meanwhile, a plan asked for and what runs after the pass are kept, and the scan's line of the history is
--     stored once: anew with the same snapshot, before the pass gives up with a newer one
--   * at most RESTARTS times: the pass then runs to its end, and everything is computed after it (a change every few
--     seconds never keeps the table from its numbers)
--   * the pass has read nothing yet (it waits for Questie's data, or starts in the next frame): it reads it all
-- Several requests become one: the pass's own plan, its new start or the one that follows

local RESTARTS = 3

-- A request waits for the pass's end; several become one, which computes everything when one of them needs it
local function Queue(onDone, why, everything)
    queued = queued or { why = "", everything = false, dones = {} }
    queued.everything = queued.everything or everything
    if onDone then queued.dones[#queued.dones + 1] = onDone end
    if why and not ("+" .. queued.why .. "+"):find("+" .. why .. "+", 1, true) then
        queued.why = queued.why == "" and why or queued.why .. "+" .. why
    end
end

-- What runs after a pass, each of it
local function RunDones(dones)
    for _, fn in ipairs(dones) do
        local ok, err = pcall(fn)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

-- The pass that waited is dropped (FM.CancelTrade): returns what was to run after it
function TC.DropQueued()
    local q = queued
    queued = nil
    return q and q.dones or {}
end

-- The pass that waited starts
local function RunQueued()
    local q = queued
    if not q then return end
    queued = nil
    ComputeTrade(q.dones[1] and function() RunDones(q.dones) end or nil, q.why, not q.everything, true)
end

-- The pass that runs gives up its work and starts again in the next frame
local function StartAgain()
    pass.run, pass.rowsOf, pass.due = nil, nil, false
    pass.step, pass.part, pass.again, pass.stale, pass.made, pass.building = 0, 0, true, false, false, false
    if pass.planning then -- the plan it was making is asked for still
        TC.planRequested, TC.planAuto = TC.planRequested or pass.asked, TC.planAuto or pass.auto
        pass.planning = false
    end
    TC.reader = nil
    C_Timer.After(0, FM.TimingFrame(pass.timing, pass.start))
end

local function Join(onDone, why, planOnly)
    pass.quiet = false -- somebody waits for it now
    local reads = not pass.rowsOf or pass.due -- it reads everything still
    -- (items: what the client did not know of one when the pass asked arrives while it runs, in most first passes of a
    -- session. Its rows have what they have with or without this request; the next pass reads it)
    -- (the time counts as of its start: its rows are those of that moment)
    local same, moved = true, nil
    if pass.building then pass.rowsOf.sources = FM.sources end -- (dropped meanwhile: its build starts again by itself)
    if not reads then same, moved = Unchanged(pass.rowsOf, pass.plan, YoursCount(why), "items") end
    local changed = not same
    if changed and pass.restarts >= RESTARTS then return Queue(onDone, why, true) end
    if not reads and not changed and pass.planning and (TC.planRequested or TC.planAuto) then return Queue(onDone, why, false) end
    if onDone then pass.dones[#pass.dones + 1] = onDone end
    FM.TimingNote(pass.timing, changed and "again" or "took", why)
    FM.TimingNote(pass.timing, "moved", moved)
    if reads then
        pass.everything = pass.everything or not planOnly
    elseif changed then
        pass.everything, pass.restarts = true, pass.restarts + 1
        if pass.rowsOf.last ~= FM.R().last and pass.first + pass.step - 1 <= RECORD_STEP then
            pass.due = true
        else
            StartAgain()
        end
    elseif pass.first + pass.step - 1 >= PLAN_STEP then
        pass.stale = true
    end
end

-- Whether a setting the tabs' rows are made with (FM.ROW_SETTINGS) changed since they were made: it waits for the next
-- pass (FM.TabWaits)
function FM.RowSettingsChanged()
    local was = type(FM.trade) == "table" and FM.trade.rowsOf
    if type(was) ~= "table" then return false end
    local settings = FM.GetSettings()
    for _, key in ipairs(FM.ROW_SETTINGS) do
        if was[key] ~= settings[key] then return true end
    end
    return false
end

-- Whether there is a snapshot to compute from; without one the tables say so (NoNumbers)
local function HasSnapshot()
    local last = FM.R().last
    return (last and last.t and type(last.fp) == "table") and true or false
end

local function NoNumbers()
    TC.planRequested, TC.planAuto, TC.stopped = false, nil, nil -- the first scan's numbers come without a plan nobody waits for any more
    FM.trade = { empty = true }
    if FM.RefreshTable then FM.RefreshTable() end
end

-- The old numbers are shown while the new ones are computed: a copy of them, marked so
local function ShowBefore()
    local shown = {}
    if FM.trade and not FM.trade.empty then
        for k, v in pairs(FM.trade) do shown[k] = v end
    end
    shown.busy = true
    FM.trade = shown
end

-- The pass, started by FM.RequestPass alone. why: what asked for it (FM.TIMING_WHY). planOnly: a new plan is all that is
-- asked for, the rows may stay (FRV-565). waited: it was asked for while another one ran, whose end it waited for (Join).
-- onDone runs once, after the pass that serves the request. Whether it makes a plan: planRequested, planAuto. noLight: why the plan
-- shown could not be kept, for the record (FRV-866)
ComputeTrade = function(onDone, why, planOnly, waited, noLight)
    if TC.running then return Join(onDone, why, planOnly) end
    local dones = FM.StopLight() -- (a light pass gives way, FRV-768; what waits for it waits for this one)
    dones[#dones + 1] = onDone
    if not HasSnapshot() then
        NoNumbers()
        return RunDones(dones)
    end
    TC.running, TC.stopped = true, nil -- (what you cancelled is over, FRV-1208)
    PassStart() -- the loader over the tables follows it (FRV-406)
    pass.dones, pass.quiet, pass.cause, pass.before = dones, why == "login" or why == "late", why, FM.trade
    local timing = FM.TimingStart("pass", why, (FM.TableShown and FM.TableShown() and "w" or "") .. (pass.again and "b" or "")
        .. (waited and "q" or "") .. (FM.AutoRefresh() and "a" or ""))
    pass.timing = timing
    FM.TimingNote(timing, "light", noLight)
    FM.TimingStep(timing, #FM.TIMING_STEPS)
    FM.TimingIn(timing)
    local function Start() -- (a new start asked for before a Cancel comes to nothing, StartAgain)
        if pass.start == Start then FM.StartTrade(planOnly) end
    end
    pass.start = Start
    -- the session's first pass waits for Questie's data, which its sources are made of (FRV-568): read while the pass ran,
    -- it made the pass start again, or until 1.169 run a second time. After login both are held like the pass's own work
    local function Alive() return pass.start == Start and GoesOn(pass.run) end
    ShowBefore()
    if FM.TableBusy then FM.TableBusy() end -- the loader and the status, over the rows as they are drawn
    if FM.QuestieWhenRead and FM.QuestieWhenRead(FM.TimingFrame(timing, pass.start), Alive) then
        FM.TimingHold(timing)
    else
        FM.NextFrame(pass.start, timing, Alive) -- whoever asks (a click, a saved scan, an import) goes on at once (FRV-867)
    end
    FM.TimingOut(timing)
end

-- A step of the pass: the AH flips over every item of the scan (sliced: each one parses the item's records, FM.FlipSignals)
local function AhFlips(out, r, held, view, now, Sold, done)
    local keys, later = FlipKeys(r, held)
    local flips = {}
    -- the items whose flip the vendors took (FRV-233), [key] = why: trade/picks/'s "Not in the picks" reason;
    -- those whose flip an AH search since the snapshot shows gone (FRV-390, FlipRowNow), the same
    local vendorWhy, goneWhy = {}, {}
    Sliced(keys, FLIP_SLICE, Safe(function(key)
        local p = view.Get(key)
        if not FlipItem(key, p) then return end
        -- judged on the newest AH search since the snapshot, as Picks judges it (FRV-390)
        local row, why, gone = FlipRowNow(key, p, now, view.t)
        if row then
            row.sold12, row.soldWide = Sold(key, WINDOW_12H)
            flips[#flips + 1] = row
        elseif later[key] then
            Reading(key)
        end
        if why then vendorWhy[key] = why end
        if gone then goneWhy[key] = gone end
    end), function()
        out.flips = flips
        out.flipVendorWhy = vendorWhy
        out.flipGoneWhy = goneWhy
        done()
    end)
end

-- The work of the pass that runs, from its first step: ComputeTrade starts it, and starts it again when what its rows
-- are made of changed while it ran (StartAgain)
function FM.StartTrade(planOnly)
    local r = FM.R()
    -- the data was deleted while it waited or ran (/ffm wipe confirm): it ends without numbers, and leaves no record
    if not HasSnapshot() then
        TC.running, TC.reader = false, nil
        PassEnd()
        local dones = pass.dones
        NoNumbers()
        RunDones(dones)
        return RunQueued()
    end
    local held, now, timing = FM.trade, FM.Now(), pass.timing
    local auto = not TC.planRequested and TC.planAuto or nil
    local kept = planOnly and not pass.everything and (TC.planRequested or HOLDINGS[auto]) and FM.ComputePicks
        and FM.RowsStand(held, now, auto, timing) or false
    pass.run, pass.alone = {}, kept
    local mine = pass.run
    FM.TimingStep(timing, #FM.TIMING_STEPS) -- the table drawn with the numbers before
    local hasPlan = held and held.picks and true or false
    local plan -- whether it makes a new plan, decided by the plan step
    -- the moment of a plan it makes, also of one asked for while it runs: what it counts is read from now on
    pass.plan = now
    local function Budget() return FM.PlanFunds and FM.PlanFunds(now).budget or nil end
    local budget = Budget() -- what the rows are priced for (CraftRow)
    local nowMinutes = Minutes(now)
    local latestMinutes = Minutes(r.last.t)
    local view = FpView(r.last)
    ShowBefore() -- (once more: what the pass keeps of them, held, stays as it is at its start)
    -- listingsVersion: your posts and auction lists the picks were planned with, stockVersion: your bags and bank
    -- (FRV-98, trade/sources/Owned.lua; FM.EnsureTrade), recipesVersion: the recipes you know (FRV-208, trade/sources/Changes.lua);
    -- nowMinutes: the pass's time, for the buyers a row tooltip counts as Picks does (FM.TipDemand, FRV-68)
    -- moved: the changes of the data it reads (FM.DataMoved, FRV-673)
    local out = { t = r.last.t, listingsVersion = FM.listingsVersion or 0, stockVersion = FM.stockVersion or 0,
        recipesVersion = FM.recipesVersion or 0, nowMinutes = nowMinutes }
    out.moved, out.movedReal = FM.DataSeen(TC.planRequested or TC.planAuto ~= nil)
    local sources
    if kept then
        for _, field in ipairs(ROW_FIELDS) do out[field] = held[field] end
        sources = out.rowsOf.sources
    else
        out.rowsAt, out.rowsOf = now, FM.RowsSignature(now) -- (its sources once they are built)
        if FM.AskHeld then FM.AskHeld(out.rowsOf.held) end
    end
    pass.rowsOf = out.rowsOf
    TC.reader = { now = now, nowMinutes = nowMinutes, view = view, items = {}, notes = FM.DatabaseNeeds and FM.DatabaseNeeds(),
        hours = tonumber(FM.GetSettings().tableMatRefHours) or 0 }
    local function Sold(key, window)
        local e = Reading(key)
        if window == WINDOW_12H then return e.sold12, e.soldWide end
        return e.demand.sold
    end

    -- The rows of your set picks the vendor resells and the Flip tab left out (FRV-188, review round 2 of PR 90): a vendor
    -- resell under the tab's 10c profit or without buyers or a usual price, a flip the market's gates leave out
    -- (FM.FlipRule with lim.any, FRV-135: a usual price under 20c, few buyers, stock, the batch, a Dip's fresh /
    -- flood / swing), keeps your number (its status says how it does); trade/picks/Progress.lua's SetCandidate reads them
    -- (setFrom), no tab shows them.
    -- A flip with no flip left on the AH at all gets none: it ends (nothing could be bought)
    local function SetRows()
        local have, rows = {}, {}
        for _, row in ipairs(out.vendor) do have["vendor:" .. row.key] = true end
        for _, row in ipairs(out.flips) do have["flip:" .. row.key] = true end
        for _, e in ipairs(FM.SetPickList and FM.SetPickList() or {}) do
            local p = (e.from == "vendor" or e.from == "flip") and not have[e.from .. ":" .. e.key] and view.Get(e.key) or nil
            local row
            if p and p.ladder[1] and e.from == "vendor" then
                local v = sources.vendors[e.key]
                local offer = v and v.best
                if offer and not FM.SoldOut(offer) then -- (sold out at your visit: nothing to buy, FRV-714)
                    local floor = FM.MinListPrice(e.key, p)
                    row = { key = e.key, offer = offer, offers = v.offers, floor = floor, vendorUnit = offer.unit, qty = p.qty,
                        own = p.own, sell = math_max(floor, p.ladder[1][1] - 1), sellSrc = "ah", atFloor = p.ladder[1][1] - 1 < floor,
                        minSell = offer.unit / (1 - AH_CUT) }
                    row.usual, row.usualDays = UsualNow(e.key, now)
                    if row.usual and row.usual < row.sell then
                        -- the AH's price it is capped from, for the Sell line (FRV-343)
                        row.ahSell, row.sell, row.sellSrc = row.sell, math_max(floor, math_floor(row.usual)), "usual"
                    end
                    row.profit = row.sell * (1 - AH_CUT) - offer.unit
                    row.p1g = row.profit / offer.unit * 10000
                end
            elseif p and p.ladder[1] then
                row = FlipRow(e.key, p, now, view.t, true)
            end
            if row then
                row.setFrom = e.from
                row.sold12, row.soldWide = Sold(e.key, WINDOW_12H)
                row.sold3d = Sold(e.key, HISTORY_MIN)
                rows[#rows + 1] = row
            end
        end
        out.setRows = rows
        if budget then RefitRows(out, view, Budget()) end -- (the rows kept, or your gold and Invest since they were made)
    end

    -- Min item sell includes one lost deposit for a stack, of the length the listing runs (AddDeposit); measured or
    -- estimated by trade/Cost.lua
    local function Deposits()
        local seen = {}
        for _, list in ipairs({ out.crafts, out.vendor, out.flips, out.learn or {}, out.setRows }) do
            FM.EachCrafterRow(list, function(row)
                if not seen[row] then
                    seen[row] = true
                    local ok = pcall(AddDeposit, row)
                    if not ok then row.depUnit = nil end
                end
            end)
        end
    end

    local steps = {
        function(done, fail)
            local keys
            pass.building = true
            Pieces(function(pause)
                sources = FM.BuildSources(pause)
                pass.building, out.rowsOf.sources = false, sources
                TC.passCrafts = sources.byChar and (sources.byChar[sources.me] or {}) or sources.byKey
                TC.passByChar = sources.byChar or {}
                keys = ListedMaterials(sources, view, pause)
            end, function()
                -- the materials' reference prices (FRV-196), cached for the rows, Picks and the item tooltips
                Sliced(keys, 40, Safe(function(key)
                    FM.MaterialRef(key, view.t)
                end), done)
            end, fail)
        end,
        function(done, fail)
            out.crafts = {}
            Pieces(function(pause)
                for _, craft in ipairs(sources.crafts) do
                    out.crafts[#out.crafts + 1] = CraftRow(craft, view, budget)
                    pause()
                end
            end, done, fail)
        end,
        function(done, fail)
            -- a price now over the item's last days counts as far as it finds buyers
            TC.judgeNow = now
            if FM.ResetWeeks then FM.ResetWeeks(now) end
            Sliced(out.crafts, 30, Safe(function(row) JudgeSell(row) end), function()
                -- a scan's numbers are kept for "Past 3 days"; the Market Data's prices are no scan (FRV-817)
                if view.pack then return done() end
                Pieces(function(pause) AddHistory(latestMinutes, "", LadderRows(out.crafts, view, pause)) end, done, fail)
            end)
        end,
        function(done)
            Backfill(sources, latestMinutes, nowMinutes, done)
        end,
        function(done, fail)
            PruneHistory(Track().h, nowMinutes)
            Pieces(function(pause) PastRows(out, sources, nowMinutes, pause) end, done, fail)
        end,
        function(done)
            -- sales of products and materials (sliced: each one parses the item's records)
            local keys, seen = {}, {}
            for _, row in ipairs(out.crafts) do
                if not seen[row.key] then
                    seen[row.key] = true
                    keys[#keys + 1] = row.key
                end
            end
            Sliced(keys, 40, Safe(function(key) Reading(key) end), done)
        end,
        function(done)
            for _, row in ipairs(out.crafts) do
                row.sold12, row.soldWide = Sold(row.key, WINDOW_12H)
                row.sold3d, row.buyersDay = Sold(row.key, HISTORY_MIN), Reading(row.key).demand.buyers.perDay
            end
            for _, row in ipairs(out.past) do
                row.sold12 = Sold(row.key, HISTORY_MIN)
            end
            done()
        end,
        function(done, fail)
            -- Learn tab: every recipe still to learn, now or at a higher skill (sliced: usual prices parse records)
            local rows = {}
            for _, row in ipairs(out.crafts) do
                if row.learned == false then rows[#rows + 1] = row end
            end
            local function Learn()
                Sliced(rows, 20, Safe(function(row)
                    LearnInfo(row)
                    row.ownPace = out.ownPace
                    -- a recipe behind a reputation counts the route that buys it; the days of every payback (FRV-510)
                    FM.LearnRoute(row, view, nowMinutes)
                    if not row.sold12 then row.sold12, row.soldWide = Sold(row.key, WINDOW_12H) end
                end), function()
                    out.learn = rows
                    done()
                end)
            end
            Pieces(function(pause)
                for _, craft in ipairs(sources.later or {}) do
                    local row = CraftRow(craft, view, budget)
                    JudgeSell(row)
                    row.sold3d = Sold(row.key, HISTORY_MIN) -- (Craft lists them too, FRV-1335)
                    rows[#rows + 1] = row
                    pause()
                end
                pause(true) -- (14 days of your logs, in a frame of their own)
                -- your own pace on the gear any of your characters crafts (FRV-752), which PPD counts on Craft too (FRV-1144)
                out.ownPace, out.ownPaceOf = FM.OwnPaceNow(CraftedKeys(sources), nowMinutes, pause)
                for _, row in ipairs(out.crafts) do row.ownPace = out.ownPace end
                pause(true)
                if FM.EndRecordRead then FM.EndRecordRead(nowMinutes) end -- (and what became of your units over all their listings, for Picks, FRV-1359)
                pause(true)
            end, Learn, fail)
        end,
        function(done)
            -- every other character's own row of these products (FRV-622): priced from its own recipes, with the item's
            -- market numbers of the row above; row.variants = the product's rows in the characters' order, one list
            -- shared by all of them (trade/Crafters.lua chooses among them)
            local jobs, bases = VariantJobs(out, sources)
            Sliced(jobs, 20, Safe(function(job)
                local row, base = CraftRow(job.craft, view, budget), job.base
                JudgeSell(row)
                for _, field in ipairs({ "sellMin", "sellMax", "avgN", "rawMin", "rawMax", "avgQty", "sold12", "soldWide", "sold3d",
                    "buyersDay", "ownPace" }) do
                    row[field] = base[field]
                end
                if row.learned == false then
                    LearnInfo(row)
                    FM.LearnRoute(row, view, nowMinutes)
                end
                job.slots[job.i] = row
            end), function()
                for _, b in ipairs(bases) do
                    local all = {}
                    for i = 1, b.n do
                        if b.slots[i] then all[#all + 1] = b.slots[i] end
                    end
                    for _, row in ipairs(all) do row.variants = all end
                end
                done()
            end)
        end,
        function(done)
            -- vendor resell: cheaper at a vendor than on the AH, with buyers in the last days
            local rows = {}
            Sliced(VendorCandidates(sources, view), 40, Safe(function(row)
                row.sold3d = Sold(row.key, HISTORY_MIN)
                if not row.sold3d or row.sold3d < 0.5 then return end
                -- one odd listing far above the usual price is no market: list at most at the usual price,
                -- and only items with a price history of 3+ days
                local usual, usualDays = UsualNow(row.key, now)
                if not usual then return end
                row.usual, row.usualDays = usual, usualDays
                if usual < row.sell then
                    -- the AH's price it is capped from, for the Sell line (FRV-343; not row.capped, which Picks reads)
                    row.ahSell = row.sell
                    row.sell = math_max(row.floor, math_floor(usual))
                    row.sellSrc = "usual"
                    row.profit = row.sell * (1 - AH_CUT) - row.vendorUnit
                    row.p1g = row.profit / row.vendorUnit * 10000
                end
                if row.profit >= VENDOR_MIN_PROFIT then
                    row.sold12, row.soldWide = Sold(row.key, WINDOW_12H)
                    rows[#rows + 1] = row
                end
            end), function()
                out.vendor = rows
                -- their vendor flips (FRV-327): the units by a vendor pick's demand rules (FM.VendorFlipSizer), kept on
                -- the row (flipMax, flipAt, flipChance, ...; flipWhy without), FM.VendorFlipRow makes the Flip tab's row
                if not (FM.VendorFlipSizer and rows[1]) then return done() end
                local ok, size = pcall(FM.VendorFlipSizer, { view = view, now = now, nowMinutes = nowMinutes })
                if not ok then
                    if geterrorhandler then geterrorhandler()(size) end
                    return done()
                end
                Sliced(rows, 40, Safe(function(row)
                    local f, why = size(row)
                    if f then
                        row.flipMax, row.flipDep, row.flipCommodity, row.flipAt, row.flipChance, row.flipLine = f.max, f.dep, f.commodity, f.price, f.chance, f.line
                    else
                        row.flipWhy = why
                    end
                end), done)
            end)
        end,
        function(done)
            AhFlips(out, r, held, view, now, Sold, done)
        end,
        function(done)
            SetRows()
            done()
        end,
        function(done)
            Deposits()
            done()
        end,
        function(done, fail)
            -- A new plan only when one is asked for, also while this pass ran (FRV-568): by you (asked: Refresh, a changed
            -- input) or by a ticked trigger (auto), FRV-721. Every other pass keeps the plan shown (held), or shows the
            -- one saved at logout (FM.RestorePlan, FRV-633), which the trigger's plan starts from as well, so the progress
            -- of its picks stays. The login's trigger leaves a plan alone that nothing changed for
            local asked, auto = TC.planRequested, TC.planAuto
            TC.planRequested, TC.planAuto = false, nil
            pass.planning, pass.asked, pass.auto = true, asked, auto
            if not FM.ComputePicks then return done() end
            if not hasPlan and not asked and FM.RestorePlan then
                local ok, restored = pcall(FM.RestorePlan, out)
                if ok and restored then
                    held, hasPlan = {}, true
                    for _, field in ipairs(PICK_FIELDS) do held[field] = out[field] end
                elseif not ok and geterrorhandler then
                    geterrorhandler()(restored)
                end
                for _, field in ipairs(PICK_FIELDS) do out[field] = nil end
            end
            plan = asked or auto ~= nil and not (auto == "login" and hasPlan and FM.SavedPlanStands(out))
            if not plan then
                if hasPlan then
                    for _, field in ipairs(PICK_FIELDS) do out[field] = held[field] end
                    if held.rowless then FM.LinkPlanRows(out) end -- shown before its rows were there (FM.ShowSavedPlan)
                end
                return done()
            end
            FM.DataPlanned(out.moved)
            if pass.stale then -- asked for since its set picks' rows were made
                SetRows()
                Deposits()
            end
            -- an automatic plan (Auto-refresh on) carries the craft picks' targets and progress over (FRV-104); one you
            -- asked for starts them anew
            local carry = hasPlan and not asked and FM.PickCarry and FM.PickCarry(held.picks) or nil
            -- (the completed picks leave first, with the number you set on them, FRV-626)
            local settings = FM.PlanSettings and FM.PlanSettings() or nil -- what it is made with (FM.PlanWaits)
            local inputs = FM.PlanInputs and FM.PlanInputs() or nil
            local frozen, completed, set = TC.KeptPicks(out)
            for _, key in ipairs(completed or {}) do pass.completed[#pass.completed + 1] = key end
            local units = FM.UnitsHeld and FM.UnitsHeld() or nil -- yours as it begins (a light pass: what came since)
            FM.ComputePicks(out, { view = view, sources = sources, now = now, nowMinutes = nowMinutes, carry = carry,
                set = set, frozen = frozen, soldBack = held and held.pickSoldBack, onStep = PassPart, timing = timing,
                alive = function() return GoesOn(mine) end }, function(err)
                if err then return fail(err) end
                -- when, and with which snapshot, listings and stock, this plan was made (the summary line, Refresh's
                -- tooltip); the snapshot of the pass's start, not one a deep scan saved while it ran
                -- pickAt also tells plans apart (the sniper's trace, FRV-143, review round 6): always later than the plan
                -- before, also for two plans of the same second
                local at = math_max(now, ((held and held.pickAt) or 0) + 1)
                out.pickAt, out.pickT, out.pickListings, out.pickStock = at, out.t, out.listingsVersion, out.stockVersion
                out.pickRecipes, out.pickMoved = out.recipesVersion, out.movedReal
                out.pickSettings, out.pickInputs, out.pickWait = settings, inputs, nil
                FM.DropFailedSetPicks(out)
                FM.PlanMade(out, units) -- (it is of these rows, FM.LightStands)
                pass.made = true
                done()
            end)
        end
    }
    if kept then -- only the plan's steps
        for i = PLAN_STEP, #steps do steps[i - PLAN_STEP + 1] = steps[i] end
        for i = #steps, #steps - PLAN_STEP + 2, -1 do steps[i] = nil end
    end
    Chain(steps, function(err)
        FM.TimingStep(timing, #FM.TIMING_STEPS)
        TC.running, TC.reader = false, nil
        if FM.AskHeld then FM.AskHeld(nil) end
        PassEnd()
        local dones, completed = pass.dones, pass.completed -- (a pass the table starts below has its own)
        if err then TC.planRequested, TC.planAuto = false, nil end -- no plan came of it, as for one that failed itself
        out.busy = false
        out.err = err
        out.at = FM.Now()
        FM.trade = out
        FollowLater(out) -- the AH searches that came while it ran (FRV-390)
        if out.picks and not err and FM.DropSavedPlan then FM.DropSavedPlan() end -- the session has its plan (FRV-633)
        if plan and not err and out.pickAt and FM.SnipeFollowPlan then TellSniper(out, completed) end
        if FM.RefreshTable then FM.RefreshTable() end
        RunDones(dones)
        FM.TimingDone(timing, (kept and "k" or "") .. (plan and "p" or "") .. (err and "e" or ""))
        RunQueued()
        if FM.PicksSettle then FM.PicksSettle(true) FM.FlipsJudged() end -- what came for the plan while it ran (FRV-625, FRV-626, FRV-1124)
        FM.DataAfterPass()
    end, kept and PLAN_STEP or 1)
end

-- After every saved deep scan and feed import: the price watches first (FRV-145, trade/Watch.lua: one chat line for
-- all it trips), then, with its trigger ticked (FRV-721), the numbers and the plan, then the Items tab's prices in the
-- background (trade/Database.lua, FRV-485: its pass waits while this one runs). Else the numbers shown stay until
-- Refresh, which glows; an open marketplace without any yet computes its first rows. why: "scan" or "feed"
-- (FM.TIMING_WHY)
function FM.OnDeepScanSaved(why)
    why = why or "scan"
    if FM.WatchCheckSnapshot then
        local ok, err = pcall(FM.WatchCheckSnapshot)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
    if not FM.AutoTrigger(why) then
        if FM.TableAnyShown() then
            FM.EnsureTrade()
            if FM.RefreshTable then FM.RefreshTable() end
        end
        return
    end
    FM.RequestPass(why)
    if FM.DatabaseStartPass then
        local ok, err = pcall(FM.DatabaseStartPass, why)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

-- The table wants numbers (it opens, its tick, the changes settled): the rows when there are none yet in this session (or
-- the data was deleted), under the plan saved at logout, which shows at once; a new plan only for a ticked trigger that
-- is due (FM.PassDue), the login's too while its own pass is still to come. settled (the tick): a change only once its
-- burst is over. Returns whether a pass started
function FM.EnsureTrade(settled)
    if TC.running then return false end
    local trade, last = FM.trade, FM.R().last
    local t = last and last.t
    if type(trade) ~= "table" or trade.rowless or (t ~= nil) == (trade.empty == true) then
        if FM.ShowSavedPlan and HasSnapshot() then FM.ShowSavedPlan() end
        return FM.RequestPass(FM.PassDue() or FM.FirstPassWaits() and FM.AutoTrigger("login") and "login" or "open")
    end
    local cause = not trade.empty and FM.PassDue(settled)
    return cause and FM.RequestPass(cause) or false
end

FM.TradeBusy = function() return TC.running end

-- Why an edit of the plan is refused while a pass runs
function FM.BusyText()
    return FM.PlanPending() and "the marketplace is computing, try again in a moment"
        or FM.Cancelled() and "you cancelled the computing, click Refresh first"
        or "the prices of this session are still being read, try again in a few seconds"
end

---------------------------------------------------------------- the first pass of a session (FRV-569)
-- The first numbers of a session take the first opening of the marketplace several seconds, the same at every /reload.
-- With Auto-refresh on and its trigger "Game reload or login" ticked (FRV-721; not by default) they are worked out in the
-- background, FM.BACKGROUND_DELAY seconds after login, so it opens with rows: at the small budget of a frame
-- (FM.FRAME_BUDGET.quiet) and out of the way of combat, a deep scan and a feed import (GoesOn), before the Items tab's own
-- pass (trade/Database.lua, FM.FirstPassWaits). It is a pass like any other:
--   * a feed import or a deep scan whose pass came first made the rows: none follows
--   * the marketplace opened meanwhile shows this pass and gets its rows, no second one starts (FM.EnsureTrade)
--   * the plan saved at logout stays while nothing it reads changed (FRV-633), else a new one starts from it
-- Item data the client loads late (the pass asks for it) is read again with its trigger ticked, while the marketplace is
-- closed at most LATE times, so its opening does not compute everything again; what changed besides waits as ever
do
    local LATE = 3
    local waits = false -- it is still to come
    local late = 0      -- how often late data was read while the marketplace was closed

    local function Start()
        local trade = FM.trade
        waits = not TC.running and FM.AutoTrigger("login") and not (FM.MarketEnabled and not FM.MarketEnabled())
            and HasSnapshot() and (type(trade) ~= "table" or trade.t ~= FM.R().last.t)
        if not waits then return end
        if FM.BackgroundHeld and FM.BackgroundHeld() then return C_Timer.After(HOLD_SECONDS, Start) end
        waits = false
        FM.RequestPass("login")
    end

    FM.On("PLAYER_LOGIN", function()
        waits = true
        C_Timer.After(FM.BACKGROUND_DELAY or 5, Start)
    end)

    -- The client's data of items the rows asked for is there (FM.DataMoved, settled): the rows once more, the plan stays
    function FM.FollowLateData()
        if waits or TC.running or not HasSnapshot() or not FM.AutoTrigger("late") then return end
        if not FM.TableAnyShown() then
            if late >= LATE then return end
            if FM.BackgroundHeld and FM.BackgroundHeld() then return C_Timer.After(HOLD_SECONDS, FM.FollowLateData) end
            late = late + 1
        end
        FM.RequestPass("late")
    end

    -- Whether it is still to come: work behind it in the background waits
    function FM.FirstPassWaits() return waits end
end

-- Whether the pass that runs makes a new plan: Picks shows that it computes only then (ui/table/Busy.lua), and nothing
-- waits for Refresh (trade/PickState.lua). A pass that makes the other tabs' rows leaves Picks as it is
function FM.PlanPending()
    return TC.running and (TC.planRequested or TC.planAuto ~= nil or pass.planning and (pass.asked or pass.auto ~= nil)) and true or false
end

-- Whether the pass that runs still makes a plan from what you change now (trade/PickState.lua): its plan step is ahead
function FM.PlanAhead()
    return TC.running and not pass.planning and (TC.planRequested or TC.planAuto ~= nil) and true or false
end

-- The moment of the plan the pass that runs makes: the start of its work (trade.pickNow once it is shown), its picks
-- count the purchases from there (FM.ShareNow, FRV-626). Also while none is asked for yet: a request before its plan step
-- gets one as of then (FRV-568). nil while none runs
function FM.PlanMoment()
    return TC.running and pass.plan or nil
end

-- How far the pass that runs is, from 0 to 1, for the loader over the tables
-- (FRV-406, ui/table/Busy.lua): its steps done and the share of the step it is in, never lower than before within one
-- pass (FRV-479); nil while none runs. Second: whether this pass follows the one before in the same frame (queued) or
-- gave up its work and started again (FRV-568): from 0 again ("Computing again...")
function FM.TradeProgress()
    if not TC.running then return nil end
    local share = (math_max(0, pass.step - 1) + pass.part) / math_max(1, pass.steps)
    return math_max(0, math_min(1, share)), pass.again == true
end

-- When the pass that runs started (GetTime()); nil while none runs. A pass queued behind the one before keeps its start
function FM.TradeBusySince()
    return TC.running and pass.since or nil
end

-- What started the pass that runs, or the last one (words of FM.TIMING_WHY joined by "+"), for the loader; nil before the
-- first (FRV-950)
function FM.TradeCause()
    return pass.cause
end

-- How long the pass that runs may take before the loader shows, in seconds: a plan alone (on the rows kept, FRV-565) is
-- done within it, so the loader does not flash for it; nil: the loader's own delay
local PLAN_DELAY = 0.5
function FM.TradeBusyDelay()
    return TC.running and pass.alone and PLAN_DELAY or nil
end

-- Handed on to the files after this one
TC.StartAgain, TC.ComputeTrade, TC.RunDones, TC.HasSnapshot = StartAgain, ComputeTrade, RunDones, HasSnapshot

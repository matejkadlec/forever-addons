local _, FM = ...

-- When the marketplace computes (FM.RequestPass and what asks for it), and whether the rows shown still stand for a new
-- plan
local TC = FM.TradeCalc

local Dec = FM.Dec
local type = type
local pairs = pairs
local ipairs = ipairs
local table_concat = table.concat

local HISTORY_MIN, WINDOW_12H, Minutes = TC.HISTORY_MIN, TC.WINDOW_12H, TC.Minutes
local DayOf = TC.DayOf
local BUYERS_NOW, FRESH_MINUTES = TC.BUYERS_NOW, TC.FRESH_MINUTES
local HOLDINGS = TC.HOLDINGS

---------------------------------------------------------------- when the marketplace computes (FRV-673, FRV-721)
-- FM.RequestPass(cause) is the one way a pass starts (its engine, TC.ComputeTrade in trade/calc/Pass.lua, is for
-- this file alone; a test reads every file for other ways), so each pass has a cause, which /ffm perf names with the
-- time and Auto-refresh's state. "Auto-refresh", in the title bar above Refresh (FM.AutoRefresh in core/Enable.lua; Picks' own until 1.174, FRV-63, FRV-221), is one switch:
--   * off: only Refresh makes a Picks plan. No scan, AH visit, mail, craft, purchase, setting, login,
--     /reload or timer does
--   * on (the default since 1.236, FRV-1080): the causes ticked in Settings > General > "Auto-refresh triggers"
--     (FM.AUTO_TRIGGERS, their defaults in FM.DEFAULTS) make one too, which keeps what you crafted of the picks before, or, what changes only
--     what you hold, have the plan shown read again (FM.LightPass). "Filters changed" is the one gate of what you change on
--     every tab: the plan's inputs (FM.FollowInputs), and those of the tab shown that its numbers do not have yet
--     (FM.FollowTabInputs)
--   * what no trigger stands for waits for the next plan: Refresh glows (FM.TabWaits)
--   * a pass without a plan makes the rows of the tabs alone, a plan shown stays as it is: when the marketplace opens and the
--     session has no rows yet ("open"), and, with its trigger ticked, for item data the client loaded late ("late", FRV-950). Picks
--     never waits for such a pass: it shows the plan saved at logout at once (FM.ShowSavedPlan), without a loader
--   * a cause counts when its trigger is ticked as it comes and stays so until its pass: unticked meanwhile (or Auto-refresh
--     off) it waits for Refresh, also when ticked again (FM.DropUnticked, FRV-921)
--   * a pass you cancelled (FRV-1208, trade/calc/Cancel.lua) does not start again by itself: what it was owed for waits for Refresh
--   * nothing asks for a pass when the Auction House or the mailbox closes: what computes just after a visit is a change
--     made in it, SETTLE seconds after the last one of any kind (FRV-950; the loader names it, FM.TradeCause)
do
    local SETTLE = FM.SETTLE_SECONDS -- seconds without another change before the pass: a burst (posts, crafts, mails) makes one
    local LONGEST = 120 -- seconds after the first change a pass is owed to it runs at the latest
    local n = 0         -- how many changes this session
    local real = 0      -- the number of the last one that is more than the game's own data coming in late
    local first         -- when the first one came a pass is owed to: its trigger was ticked, or only rows lack late data
    local last          -- when the last one came, whatever it was
    local due = {}      -- the causes whose trigger was ticked as they came, which no plan has read yet, in their order:
                        -- { cause, the number of its last change, true: it waits for Refresh, its trigger was unticked } each
    local lateOwed = false -- whether the trigger of late item data was ticked as the last of it came, and still is
    local INPUTS_SETTLE = 1.5 -- seconds after the last changed input before the plan, or the tab's computing
    local followed = {} -- what follows its inputs, by name: the plan ("plan"), a tab (its id). Each: left = the inputs as
                        -- they were when nothing was owed for them (their trigger did not count, or the numbers had them):
                        -- only a change from them is followed; waited = those its timer runs for

    local function Time()
        return GetTime and GetTime() or 0
    end

    local function AddDue(cause)
        if not FM.PassDue() then first = Time() end -- none was owed before it: the two minutes are its own
        for _, d in ipairs(due) do
            if d[1] == cause then
                d[2], d[3] = n, nil
                return
            end
        end
        due[#due + 1] = { cause, n }
    end

    -- A trigger that is no longer ticked (or Auto-refresh off) owes nothing from then on: what came for it waits for
    -- Refresh, as what comes without its trigger does, and ticked again it computes nothing for it (FRV-921). Read whenever
    -- a setting changed (FM.FollowInputs) and before what is owed is looked at
    function FM.DropUnticked()
        local owed, dropped = false, false
        for _, d in ipairs(due) do
            if not d[3] and not FM.AutoTrigger(d[1]) then d[3], dropped = true, true end
            owed = owed or not d[3]
        end
        if dropped and not owed then first, last = nil, nil end
        if lateOwed and not FM.AutoTrigger("late") then lateOwed = false end
    end

    -- What waits for Refresh since its trigger was unticked, for its glow and tooltip (FM.PlanWaits); nil: nothing. A
    -- changed filter and the login are no change of the data: the plan's settings and its snapshot tell those
    local DROPPED = { mail = "your mail changed", stock = "your bags, bank or gold changed", buy = "a purchase of yours",
        craft = "a craft of yours", post = "a post of yours", cancel = "an auction you cancelled",
        sale = "a sale or an ended auction of yours", scan = "newer AH data", feed = "newer AH data",
        recipes = "your recipes changed", skill = "your skill changed", spec = "your specialization changed",
        reputation = "your reputation changed", legacy = "your Legacy perks changed", forget = "a character is gone" }
    function FM.DataWaits()
        for _, d in ipairs(due) do
            if d[3] and DROPPED[d[1]] then return DROPPED[d[1]] end
        end
        return nil
    end

    -- You cancelled the pass (trade/calc/Cancel.lua): everything it is owed for waits for Refresh, as what a trigger was
    -- unticked for does. causes: words of FM.TIMING_WHY joined by "+" that wait with it, also when a pass has read them
    function FM.DataHold(causes)
        for _, d in ipairs(due) do d[3] = true end
        first, last, lateOwed = nil, nil, false
        for cause in string.gmatch(causes or "", "[^+]+") do
            local there = not DROPPED[cause]
            for _, d in ipairs(due) do there = there or d[1] == cause end
            if not there then due[#due + 1] = { cause, n, true } end
        end
    end

    -- Whether a pass is owed for one of these causes ({ [cause] = true })
    function FM.DataOwed(causes)
        for _, d in ipairs(due) do
            if causes[d[1]] and not d[3] and FM.AutoTrigger(d[1]) then return true end
        end
        return false
    end

    -- The first cause a plan is owed to now, nil: none. settled: and the changes have settled, so it may start
    function FM.PassDue(settled)
        FM.DropUnticked()
        local cause
        for _, d in ipairs(due) do
            if not cause and not d[3] then cause = d[1] end
        end
        if cause and settled and last and Time() - last < SETTLE and Time() - (first or last) < LONGEST then return nil end
        return cause
    end

    -- A plan read the changes up to this number (trade.moved of its pass). light: the plan shown read again, which has only
    -- what you hold: what else waits for Refresh waits on
    function FM.DataPlanned(upTo, light)
        local left = {}
        for _, d in ipairs(due) do
            if d[2] > upTo or light and d[3] and not HOLDINGS[d[1]] then left[#left + 1] = d end
        end
        due = left
        if not FM.PassDue() then first, last = nil, nil end
    end

    -- A cause a light pass had read (FM.LightPass) is owed its plan again: that pass gave way before its end
    function FM.PassOwed(cause)
        if FM.AutoTrigger(cause) then AddDue(cause) end
    end

    -- Whether every cause a plan is owed to changes only what you hold (HOLDINGS)
    local function OnlyHoldings()
        for _, d in ipairs(due) do
            if not HOLDINGS[d[1]] and not d[3] then return false end
        end
        return true
    end

    -- Whether data that came late, with its trigger ticked, is all the numbers shown lack
    local function LateOnly()
        local trade = type(FM.trade) == "table" and FM.trade or nil
        return lateOwed and trade ~= nil and not trade.empty and not trade.rowless and (trade.moved or 0) ~= n
            and (trade.movedReal or 0) == real
    end

    -- The pass for what waits, SETTLE seconds from now unless another change comes (that one waits for its own)
    local function Later()
        local mine = n
        last = Time()
        if LateOnly() then first = first or last end
        if not (C_Timer and C_Timer.After) then return end
        C_Timer.After(SETTLE, function()
            if mine ~= n and not (first and Time() - first >= LONGEST) then return end
            if FM.PassDue() then
                -- a closed marketplace computes when it opens
                if FM.TableAnyShown() then FM.EnsureTrade() end
            elseif LateOnly() then
                FM.FollowLateData()
            end
        end)
    end

    -- Data the numbers are made of changed (why: a word of FM.TIMING_WHY). Its trigger ticked: the open marketplace plans
    -- once the changes settled, a closed one when it opens (FM.EnsureTrade); else it waits for the next plan.
    -- late: only the client's data of an item that came after the numbers were made (the trigger "late"); its pass keeps the
    -- plan
    function FM.DataMoved(why, late)
        n = n + 1
        if late then
            lateOwed = FM.AutoTrigger("late")
        else
            real = n
            if FM.AutoTrigger(why) then AddDue(why) end
        end
        Later()
    end

    -- The causes that came since a pass started: at its end they get their own. The picks that wait for a crafting station
    -- look again: its hour can have ended while the pass ran (FM.CampLook, FRV-1215)
    function FM.DataAfterPass()
        if FM.PassDue() or LateOnly() then Later() end
        if FM.CampFollow then FM.CampFollow() end
    end

    -- The changes a pass that starts now reads (out.moved), and the last real one of them (out.movedReal). plan: it makes a
    -- plan, which is what the causes wait for (one that joins it later: its plan step, FM.DataPlanned); without one it reads
    -- the late data. light: it reads the plan shown again
    function FM.DataSeen(plan, light)
        if plan then FM.DataPlanned(n, light) elseif not FM.PassDue() then first = nil end
        return n, real
    end

    -- Whether a real change is not in the plan shown (none shown yet: since login): what the plan saved at logout says
    -- (trade/PickState.lua); item data that came late is none
    function FM.DataUnread()
        local trade = type(FM.trade) == "table" and FM.trade or nil
        return (trade and trade.picks and trade.pickMoved or 0) ~= real
    end

    -- A new pass, or the pass that runs takes it along; the only way one starts. cause (a word of FM.TIMING_WHY):
    --   * "refresh": every tab and a new plan
    --   * "open", "late": the rows of the tabs, no plan
    --   * any other: one of FM.AUTO_TRIGGERS, does nothing unless it is ticked and Auto-refresh on. What changes only what
    --     you hold (HOLDINGS) keeps the plan shown and reads it again (a light pass, FM.LightPass, FRV-768); where that
    --     cannot be, it makes a new plan on the rows shown while they stand (FM.RowsStand, FRV-767), as "inputs" does
    --     (FRV-565). Any other computes every tab and the plan
    -- onDone runs once, after the pass that serves it. newPlan: no light pass (one that ended in a new plan asks so).
    -- Returns whether one does
    function FM.RequestPass(cause, onDone, newPlan)
        local rows = cause == "open" or cause == "late"
        if not rows and cause ~= "refresh" and not FM.AutoTrigger(cause) then return false end
        -- the marketplace off (FRV-253): nothing of it runs, no plan in the background; a trigger plans once it is on and
        -- opens (the deep scans' records stay, so the tabs lose nothing)
        if FM.MarketEnabled and not FM.MarketEnabled() then
            if not rows and cause ~= "refresh" then AddDue(cause) end
            return false
        end
        local held, read = TC.CancelGate(cause, onDone, newPlan) -- (you cancelled the last one)
        if held then return read end
        local noLight -- why the plan shown cannot be kept (a word of FM.TIMING_LIGHT), for the pass's record (FRV-866)
        if HOLDINGS[cause] and not newPlan and not TC.running then
            local light
            if OnlyHoldings() then light, noLight = FM.LightPass(cause, onDone) else noLight = "owed" end
            if light then return true end
        end
        if cause == "refresh" or cause == "inputs" then
            TC.planRequested = true
        elseif not rows and (not TC.planAuto or TC.planAuto == "login") then
            TC.planAuto = cause
        end
        TC.ComputeTrade(onDone, cause, cause == "inputs" or HOLDINGS[cause] == true, nil, noLight)
        return true
    end

    -- Computes again what a changed input is of, with the trigger "Filters changed" ticked, once the changes stopped for a
    -- moment, while the marketplace is open (a closed one: when it opens). What changed before the trigger was ticked, or
    -- before this session, waits for the next computing as any other cause does. f: its entry of followed; Read: its inputs
    -- now as one value; Waits: whether the numbers shown were made with others; Busy: it is being computed (which reads
    -- them, or is followed by a draw); Run: computes it; again: looks once more
    local function Follow(f, Read, Waits, Busy, Run, again)
        local now = Read()
        f.Read = Read
        if not FM.AutoTrigger("inputs") then
            f.left, f.waited = now, nil
            return
        end
        if now ~= f.left then f.left = nil end -- (changed since: also a value put back counts then)
        if f.left ~= nil or now == f.waited or Busy() or not (C_Timer and C_Timer.After) then return end
        if not Waits() then
            f.left, f.waited = now, nil
            return
        end
        f.waited = now
        C_Timer.After(INPUTS_SETTLE, function()
            if f.waited ~= now then return end -- a later change has its own
            f.waited = nil
            if Busy() or not (FM.TableShown and FM.TableShown()) then return end
            if Read() ~= now then return again() end
            if not Waits() then return end
            f.left = now -- taken: what it does not take waits for the next one, so nothing computes twice for one change
            Run()
        end)
    end

    -- A Cancel (trade/calc/Cancel.lua): the inputs as they are now wait for Refresh, only a change from them is followed. Which(id):
    -- whether those of a tab, or "plan", are the cancelled computing's
    function FM.HoldInputs(Which)
        for id, f in pairs(followed) do
            if f.Read and Which(id) then f.left, f.waited = f.Read(), nil end
        end
    end

    -- The plan's inputs (FM.PlanSettings). Read after every change of a setting (FM.RefreshTable, open or not) and at every
    -- draw of the table. Picks without a plan (that of another version is not shown) gets its first one the same way, also
    -- after a first computing you cancelled (FRV-1208: no trade at all)
    followed.plan = {}
    function FM.FollowInputs()
        FM.DropUnticked()
        local f, missing = followed.plan, FM.PlanMissing()
        if missing and not f.missing then f.left, f.waited = FM.PlanSettings(), nil end -- its first look without one
        f.missing = missing
        local function Waits()
            return FM.PlanMissing() or FM.PlanInputsMoved() or type(FM.trade) ~= "table" and FM.Cancelled ~= nil and FM.Cancelled()
        end
        Follow(f, FM.PlanSettings, Waits, FM.PlanPending,
            function() FM.RequestPass("inputs") end, FM.FollowInputs)
    end

    -- The inputs of the tab shown that are none of the plan's (FRV-765): Farm's and Level up's choices, the gear a Level,
    -- a rarity or Set takes in on Upgrades. The filters of Craft, Flip, Learn and Items hide and show rows that are there,
    -- so one changes them at once; when the tab's numbers are older than the data (FM.TabWaits), it has them computed too.
    -- Read at every draw of the table; FM.TableFollow (ui/table/Render.lua) computes the tab
    function FM.FollowTabInputs(tab)
        if tab.picks or not FM.TableComputes(tab) then return end
        local f = followed[tab.id]
        if not f then
            f = { left = FM.TabInputs(tab) } -- its first look: nothing changed yet
            followed[tab.id] = f
        end
        Follow(f, function() return FM.TabInputs(tab) end, function() return FM.TabWaits(tab) ~= nil end,
            function() return FM.TabBusy(tab) or not FM.TableShows(tab) end, function() FM.TableFollow(tab) end,
            function() FM.FollowTabInputs(tab) end)
    end

    FM.On("PLAYER_LOGIN", function() followed.plan.left = FM.PlanSettings and FM.PlanSettings() end)
end

-- "Let the plan choose the number of picks" (settings panel, per character, default on, FRV-268): each new plan chooses how many picks it
-- has (FM.PicksCount in trade/picks/Count.lua); off, "Picks [Y]" (tableInvestPicks) decides as before
function FM.PicksDynamic()
    return FM.GetSettings().tablePicksDynamic ~= false
end

-- "Picks formula" (the Picks tab's dropdown, per character, FRV-368, FRV-369): how a plan weighs your gold against your
-- time (theta in trade/picks/Base.lua): "ppg" (Maximize PPG, the plan of 1.102: time does not count), "optimized" (Optimized
-- profit, the default) or "pph" (Maximize PPH); any other value reads as the default
FM.PICKS_FORMULAS = { ppg = true, optimized = true, pph = true }
function FM.PicksFormula()
    local formula = FM.GetSettings().tablePicksFormula
    return FM.PICKS_FORMULAS[formula] and formula or "optimized"
end

-- "Keep edits" (Picks tab, default on, FRV-188; "Lock manual plan changes" until 1.58): a new plan keeps the amounts
-- you set, in their places
function FM.PicksLockManual()
    return FM.GetSettings().tablePicksLockManual ~= false
end

-- The set picks a plan could not plan at all (FRV-188, out.pickSetDropped): their numbers end, the chat says why
function FM.DropFailedSetPicks(out)
    for key, why in pairs(type(out.pickSetDropped) == "table" and out.pickSetDropped or {}) do
        if FM.SaveSetPick then FM.SaveSetPick(key, nil) end
        FM.Print(tostring(FM.GetName(key)) .. ": the amount you set is no longer kept, " .. tostring(why) .. ".")
    end
    out.pickSetDropped = nil
end

-- The set picks a new plan keeps (FRV-188): the ones that did not end (done, ignored), or none with "Lock manual plan
-- changes" off (a new plan starts from its own numbers: your amounts are dropped)
function FM.KeptSetPicks()
    if not FM.SetPickList then return nil end
    if not FM.PicksLockManual() then
        FM.ClearSetPicks()
        return nil
    end
    FM.PruneSetPicks()
    if FM.SetPicksPlanned then FM.SetPicksPlanned() end -- what a vendor resell had as of this plan
    return FM.SetPickList()
end

---------------------------------------------------------------- a new plan on the rows shown (FRV-565)
-- A plan alone (a changed input with its trigger ticked, FM.RequestPass "inputs"; mail, bags, a purchase or a craft with
-- theirs, FRV-767) needs the rows it is made of, not new ones: the crafts, the recipes to learn, the vendor resells and
-- the flips (the pass's steps before your set picks' rows). So such a pass keeps the rows shown and makes only the rest,
-- while all those steps read is as it was at the start of the pass that made the rows (FM.RowsSignature). Refresh and new
-- data always compute everything
local PLAN_STEP = 12 -- the first step of a plan: your set picks' rows, then the deposits, the plan

-- The settings the steps before the plan read (REFERENCE.md, Marketplace). One more there needs its name here: a test
-- reads them all (tests/foreverfreemarket/planrows_test.lua)
FM.ROW_SETTINGS = { "stockOtherChars", "tableMatRefHours", "tableTimePct", "tableCircPct", "tableFirstPct" }

-- What a pass writes before its plan, and what tells whether that still holds
local ROW_FIELDS = { "crafts", "past", "pastScans", "pastEstimated", "pastSince", "learn", "vendor", "flips",
    "flipVendorWhy", "flipGoneWhy", "ownPace", "ownPaceOf", "rowsAt", "rowsOf" }

-- The step of the time the rows are made at (FRV-767). They count sales, buyers, prices and averages over the scans of the
-- last 8, 12, 24 and 72 hours and over whole days, each by the scan's minute. So the minutes that pass change nothing until
-- a scan leaves one of those windows or a day begins: with a data import an hour that is a few minutes of each hour. The
-- step names the newest scan that has left each window, the day, and how many scans are still to come (a clock set back)
local ROW_WINDOWS = { BUYERS_NOW, WINDOW_12H, FRESH_MINUTES, HISTORY_MIN, HISTORY_MIN + 1 } -- (+ 1: Averages counts 72h whole)
local rowsStep = {}
function FM.RowsStep(nowMinutes)
    local scans = FM.R().scans
    scans = type(scans) == "table" and scans or {}
    local memo = rowsStep
    if memo.scans == scans and memo.count == #scans and memo.last == scans[#scans] and memo.now == nowMinutes then
        return memo.step
    end
    local left, ahead = {}, 0
    for i = 1, #ROW_WINDOWS do left[i] = 0 end
    for _, scan in ipairs(scans) do
        local minutes = type(scan) == "string" and Dec(scan:match("^%a([^,]*)"))
        if minutes and minutes > nowMinutes then
            ahead = ahead + 1
        elseif minutes then
            for i, window in ipairs(ROW_WINDOWS) do
                if minutes <= nowMinutes - window and minutes > left[i] then left[i] = minutes end
            end
        end
    end
    local step = DayOf(FM.EPOCH + nowMinutes * 60) .. ":" .. ahead .. ":" .. table_concat(left, ":")
    rowsStep = { scans = scans, count = #scans, last = scans[#scans], now = nowMinutes, step = step }
    return step
end

-- What the steps before the plan read, by name: the realm's data and its newest snapshot, the character, the recipes and
-- vendors (FM.sources), the counters of what changes behind them, the step of the time (now, nil: this moment) and the
-- settings. held: what they asked of your stock, filled while they run (FM.AskHeld). The Flip rows follow the AH searches
-- since the snapshot on their own (FM.FlipFollowSearch)
function FM.RowsSignature(now)
    local r = FM.R()
    local sales = type(r.invoices) == "table" and r.invoices or {}
    local sig = { realm = r, last = r.last, t = r.last and r.last.t, char = FM.PlayerName(), sources = FM.sources,
        held = {}, step = FM.RowsStep(Minutes(now or FM.Now())),
        data = FM.RowsVersion(),            -- the items' records and everything else saved of the market
        listings = FM.listingsVersion or 0, -- your posts and auction lists
        posts = FM.postsVersion or 0,       -- what a post turned out to be (its auction ID, its deposit)
        sales = #sales .. "|" .. tostring(sales[#sales]), -- your sale mails
        recipes = FM.recipesVersion or 0,
        visits = FM.visitsVersion or 0,     -- vendors and trainers you opened (their prices, what they teach)
        reputation = FM.ReputationVersion and FM.ReputationVersion() or 0, -- your standings and the route factions' values
        spec = FM.specVersion or 0,         -- the character's specializations (what it can learn)
        items = FM.itemsVersion or 0 }      -- what the client did not know of an item when the rows asked
    local settings = FM.GetSettings()
    for _, key in ipairs(FM.ROW_SETTINGS) do sig[key] = settings[key] end
    return sig
end

-- Of your auctions the rows read how fast your pieces sell (FM.OwnPaceNow, once per step) and how many units a vendor flip
-- still has room for (FM.VendorFlipSizer): numbers Craft, Learn and Flip show and no plan reads. So for a plan after your mail,
-- bags, a purchase or a craft they do not count (FRV-767), unless "Your auctions" is ticked: its changes compute everything
local YOURS = { listings = true, posts = true, sales = true }
local function YoursCount(why)
    return not HOLDINGS[why] or FM.AutoTrigger("sale")
end

-- The parts of a signature in the order they are named when several changed (FRV-866): what brings others along comes first (a
-- snapshot its data, a recipe the sources), the settings (none of these) last
local FIRST = {}
for i, name in ipairs({ "realm", "char", "last", "t", "data", "recipes", "spec", "reputation", "visits", "items", "listings",
    "posts", "sales", "step", "sources" }) do FIRST[name] = i end

local function Before(a, b)
    local x, y = FIRST[a] or 99, FIRST[b] or 99
    if x ~= y then return x < y end
    return a < b
end

-- Whether what rows are made of is as it was (an FM.RowsSignature) at a moment (now); if not, second the name of the first part
-- that differs. but: a name that does not count; yours: whether your auctions do
local function Unchanged(was, now, yours, but)
    local is = FM.RowsSignature(now)
    local moved
    for _, sig in ipairs({ is, was }) do
        for name in pairs(sig) do
            if was[name] ~= is[name] and name ~= "held" and name ~= but and (yours or not YOURS[name])
                and (not moved or Before(name, moved)) then
                moved = name
            end
        end
    end
    if not moved and FM.HeldAsAsked and not FM.HeldAsAsked(was.held) then moved = "held" end
    return moved == nil, moved
end

-- Whether the rows of a pass's result (trade) are what a pass at now would make again, for a plan asked for by why (nil:
-- you, or a changed input). timing: the run of the pass that asks, whose record says why they are not (FRV-866)
function FM.RowsStand(trade, now, why, timing)
    local stand, moved = false, nil
    if type(trade) ~= "table" or trade.empty or not trade.err and type(trade.rowsOf) ~= "table" then
        moved = "none"
    elseif trade.err then
        moved = "error"
    elseif now < (trade.rowsAt or 0) then
        moved = "later"
    else
        stand, moved = Unchanged(trade.rowsOf, now, YoursCount(why))
    end
    FM.TimingNote(timing, "moved", moved)
    return stand
end

-- Handed on to the files after this one
TC.PLAN_STEP, TC.ROW_FIELDS, TC.YoursCount, TC.Unchanged = PLAN_STEP, ROW_FIELDS, YoursCount, Unchanged

-- ForeverMarket trade/Calc.lua (FM.PlanPicks, FM.ReplanPicks), trade/PickState.lua, ui/table/*.lua: Auto-refresh off
-- means the Picks plan is made again only by Refresh and a deep scan (FRV-646).
-- Rules:
--   * a changed input of the plan (the Picks row, its checkboxes, the count, the formula, the dropdowns, Rarities, the
--     filters, a setting, an ignored item) is saved and plans nothing: no pass runs and the rows stay. A setting the other
--     tabs' rows are made with computes those, the plan stays
--   * while a change waits Refresh glows and the summary starts with "settings changed: Refresh to plan again"; a
--     setting put back waits for nothing
--   * a feed import, bags, mail, auctions, recipes, skills, purchases and the other tabs never make a plan; the loader does
--     not cover Picks while they compute
--   * Refresh makes exactly one new plan, with what waited; so does a finished deep scan, also one that ends while a pass runs
--   * an action on one pick changes its row alone: its amount, freeze, hide, Mark as completed, Add item to Picks...,
--     Ignore; also what came while a pass ran. It is judged with the settings and the gold of the plan, not with what waits
--   * a /reload shows the plan again whatever changed meanwhile; only another AddOn version makes a new one
--   * without a plan the first view of Picks makes one
-- With Auto-refresh on everything is as before: planrows_test.lua, setpicks_test.lua, freezepick_test.lua,
-- hidepick_test.lua, savedplan_test.lua.

local H = require("harness")
local M = require("passmarket")

local function Files()
    local files = {}
    for i, file in ipairs(M.FILES) do files[i] = file end
    files[#files + 1] = H.MARKET_TABLE
    return files
end

-- Auto-refresh off; w.plans counts the plans made, w.passes the passes
local function Watch(FM)
    FM.GetSettings().tablePicksLock = true
    local w = { plans = 0, passes = 0 }
    local compute, start = FM.ComputePicks, FM.StartTrade
    FM.ComputePicks = function(out, ctx, done)
        if not ctx.again then w.plans = w.plans + 1 end
        return compute(out, ctx, done)
    end
    FM.StartTrade = function(...)
        w.passes = w.passes + 1
        return start(...)
    end
    return w
end

-- The market with its first plan
local function Load(setup)
    local FM, env = M.Load(Files())
    local w = Watch(FM)
    if setup then setup(FM, env) end
    FM.PlanPicks(nil, "first")
    M.Settle(FM, env)
    H.eq(w.plans, 1, "the first view plans")
    w.plans, w.passes = 0, 0
    return FM, env, w
end

local function Pick(FM, key)
    for _, p in ipairs(FM.trade.picks) do
        if p.key == key then return p end
    end
    return nil
end

-- The picks as they are shown, one text each; without: an item left out
local function Rows(FM, without)
    local out = {}
    for _, p in ipairs(FM.trade.picks) do
        if p.key ~= without then
            out[#out + 1] = table.concat({ p.key, p.kind, tostring(p.extra), tostring(p.amount), tostring(p.invest),
                tostring(p.expected), table.concat(p.steps or {}, "/") }, " ")
        end
    end
    return out
end

-- A pick of the plan whose amount can be set, and one out of scope (nil: none)
local function Two(FM)
    local own, extra
    for _, p in ipairs(FM.trade.picks) do
        if p.extra then extra = extra or p elseif p.amountEdit then own = own or p end
    end
    return own, extra
end

local INPUTS = {
    { "Profit's % unchecked", function(s) s.tableProfitPctOn, s.tableProfitManual = false, true end },
    { "Profit's %", function(s) s.tableProfitPct = 900 end },
    { "Profit's amount", function(s) s.tableProfitManual, s.tableProfitAmount = true, 5 end },
    { "Invest's %", function(s) s.tableInvestPct = 5 end },
    { "Invest's amount", function(s) s.tableInvestManual, s.tableInvestAmount = true, 1000 end },
    { "the picks count", function(s) s.tablePicksDynamic, s.tableInvestPicks = false, 1 end },
    { "the formula", function(s) s.tablePicksFormula = "pph" end },
    { "the profession", function(s) s.tableProf = "LW" end, "dropdown" },
    { "the character", function(s) s.tableChar = "all" end, "dropdown" },
    { "a rarity", function(_, FM) FM.SetTableRarity("picks", 1, false) end },
    { "a filter", function(_, FM) FM.FilterSet("picks").noVendor = true end },
    { "the share of C/8h", function(s) s.tableListedShare8On = false end },
}

H.test("held plan: a changed input plans nothing, its change waits for Refresh, put back it waits no more", function()
    for _, input in ipairs(INPUTS) do
        local FM, env, w = Load()
        local trade, rows = FM.trade, Rows(FM)
        H.eq(FM.PlanWaits(), nil, "nothing waits")
        input[2](FM.GetSettings(), FM)
        FM.ViewChanged()
        FM.PlanPicks(nil, input[3])
        H.eq(FM.TradeBusy(), false, input[1] .. ": no pass")
        M.Settle(FM, env)
        H.same({ w.passes, w.plans, FM.trade == trade }, { 0, 0, true }, input[1] .. ": nothing computed")
        H.same(Rows(FM), rows, input[1] .. ": the rows stay")
        H.eq(FM.PlanWaits(), "settings changed", input[1] .. ": it waits")
        FM.TableRefresh()
        H.eq(FM.PlanWaits(), nil, input[1] .. ": being planned")
        M.Settle(FM, env)
        H.same({ w.passes, w.plans }, { 1, 1 }, input[1] .. ": Refresh makes exactly one plan")
        H.eq(FM.PlanWaits(), nil, input[1] .. ": nothing waits")
    end
    local FM = Load()
    FM.GetSettings().tableProfitPct = 12
    FM.PlanPicks()
    H.eq(FM.PlanWaits(), "settings changed", "12 waits")
    FM.GetSettings().tableProfitPct = 10
    H.eq(FM.PlanWaits(), nil, "10 again: the plan's own")
end)

H.test("held plan: the summary says what waits, first and in grey; with Auto-refresh on it never does", function()
    local FM, env = Load()
    H.eq(FM.TablePickSummary():find("Refresh to plan again", 1, true), nil, "nothing waits")
    FM.GetSettings().tableProfitPct = 12
    H.eq(FM.TablePickSummary():gsub("|c%x%x%x%x%x%x%x%x", ""):find("settings changed: Refresh to plan again|r", 1, true), 1, "first in the line")
    FM.GetSettings().tablePicksLock = false
    FM.PlanPicks()
    M.Settle(FM, env)
    H.eq(FM.TablePickSummary():find("Refresh to plan again", 1, true), nil, "Auto-refresh on: it is planned at once")
end)

H.test("held plan: a setting the other tabs' rows read computes those, the plan stays", function()
    local FM, env, w = Load()
    local picks = FM.trade.picks
    FM.GetSettings().tableCircPct = 20
    FM.PlanPicks()
    H.same({ FM.TradeBusy(), FM.TableBusyOf("picks"), FM.TableBusyOf("latest") ~= nil }, { true, nil, true },
        "the loader covers Craft, not Picks")
    M.Settle(FM, env)
    H.same({ w.passes, w.plans, FM.trade.picks == picks }, { 1, 0, true }, "the other tabs computed, the plan as it was")
    H.eq(FM.PlanWaits(), "settings changed", "it waits for the plan")
end)

H.test("held plan: what happens in the game plans nothing", function()
    local EVENTS = {
        { "a feed import", function(FM, env)
            env.clock = env.clock + 600
            FM.R().last = { t = env.clock, fp = FM.R().last.fp }
            FM.OnDeepScanSaved("feed")
        end, 1 },
        { "recipes read", function(FM) FM.sources = nil FM.ComputeTrade(false, nil, "recipes") end, 1 },
        { "your skill", function(FM) FM.sources = nil FM.ComputeTrade(false, nil, "skill") end, 1 },
        { "your reputation", function(FM) FM.ComputeTrade(false, nil, "reputation") end, 1 },
        { "your specialization", function(FM) FM.sources = nil FM.PlanPicks(nil, "spec", true) end, 1, "your specialization changed" },
        { "your bags, mail and posts", function(FM)
            FM.stockVersion, FM.postsVersion = (FM.stockVersion or 0) + 1, (FM.postsVersion or 0) + 1
            FM.listingsVersion = (FM.listingsVersion or 0) + 1
            FM.EnsureTrade()
        end, 0 },
        { "bags, zones and the world", function(_, env)
            for _, event in ipairs({ "BAG_UPDATE_DELAYED", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED",
                "MAIL_INBOX_UPDATE", "OWNED_AUCTIONS_UPDATED" }) do env.FireEvent(event, false, false) end
        end, 0 },
        { "Picks, Learn and Craft shown", function(FM)
            for _, id in ipairs({ "latest", "learn", "flips", "picks" }) do FM.TableEnsurePlan(id) end
        end, 0 },
    }
    for _, event in ipairs(EVENTS) do
        local FM, env, w = Load()
        local picks, rows = FM.trade.picks, Rows(FM)
        event[2](FM, env)
        H.eq(FM.TableBusyOf("picks"), nil, event[1] .. ": no loader over Picks")
        M.Settle(FM, env)
        H.same({ w.passes, w.plans, FM.trade.picks == picks }, { event[3], 0, true }, event[1] .. ": the plan stays")
        H.same(Rows(FM), rows, event[1] .. ": its rows")
        H.eq(FM.PlanWaits(), event[4], event[1] .. ": what waits")
    end
end)

H.test("held plan: a finished deep scan makes exactly one new plan, with what waited", function()
    local function Scan(FM, env)
        env.clock = env.clock + 600
        FM.R().last = { t = env.clock, fp = FM.R().last.fp }
        FM.OnDeepScanSaved("scan")
    end
    local FM, env, w = Load()
    local picks = FM.trade.picks
    FM.GetSettings().tableProfitPct = 12
    FM.PlanPicks()
    H.eq(FM.PlanWaits(), "settings changed", "a change waits")
    Scan(FM, env)
    H.eq(FM.TableBusyOf("picks") ~= nil, true, "the loader covers Picks")
    M.Settle(FM, env)
    H.same({ w.passes, w.plans, FM.trade.picks == picks, FM.trade.pickT }, { 1, 1, false, env.clock > 0 and FM.R().last.t }, "one plan of the scan")
    H.eq(FM.PlanWaits(), nil, "nothing waits")
    -- a feed import running when it ends, then nothing more
    env.clock = env.clock + 600
    FM.R().last = { t = env.clock, fp = FM.R().last.fp }
    FM.OnDeepScanSaved("feed")
    Scan(FM, env)
    w.plans = 0
    M.Settle(FM, env)
    H.eq(w.plans, 1, "one plan for both")
    FM.ComputeTrade(false, nil, "recipes")
    M.Settle(FM, env)
    H.eq(w.plans, 1, "the next pass keeps it")
    -- the marketplace off: nothing is asked for, the plan is not made behind your back later
    FM.MarketEnabled = function() return false end
    Scan(FM, env)
    FM.MarketEnabled = function() return true end
    FM.ComputeTrade(false, nil, "recipes")
    M.Settle(FM, env)
    H.eq(w.plans, 1, "a scan with the marketplace off plans nothing")
end)

H.test("held plan: Change amount changes its row alone, more units cost what the others leave", function()
    local FM, env, w = Load()
    local pick = Two(FM)
    local key, n, others, rank = pick.key, pick.amount, Rows(FM, pick.key), pick.rank
    local invest, need = pick.invest, FM.trade.pickNeed
    H.same({ FM.SetPickAmount(key, n - 1) }, { true }, "one less")
    H.eq(FM.TradeBusy(), false, "no pass")
    local less = Pick(FM, key)
    H.same({ less.amount, less.amountSet, less.rank }, { n - 1, true, rank }, "your number in its place")
    H.eq(less.invest <= invest, true, "for no more gold")
    H.eq(math.abs(FM.trade.pickNeed - (need - invest + less.invest)) < 1, true, "the plan's total follows")
    H.same(Rows(FM, key), others, "the others as planned")
    H.eq(FM.trade.pickEdit, 1, "the windows and the sniper follow the edit")
    H.same({ FM.SetPickAmount(key, n) }, { true }, "the number it had")
    H.same({ Pick(FM, key).amount, Pick(FM, key).invest }, { n, invest }, "costs what it cost")
    H.same({ FM.SetPickAmount(key, nil) }, { true }, "Reset amount")
    H.same({ Pick(FM, key) and Pick(FM, key).amountSet, FM.SetPickEntry(key) }, { nil, nil }, "the plan's own number again")
    H.same(Rows(FM, key), others, "and the others still as planned")
    H.same({ w.passes, w.plans, FM.PlanWaits() }, { 0, 0, nil }, "nothing planned, nothing waits")
    M.Settle(FM, env)
end)

H.test("held plan: Reset amount gives back the plan's pick, also one that had more than one pick's share of the gold", function()
    local FM = Load()
    local key = Two(FM).key
    local row = Rows(FM)
    FM.trade.pickShare = 5000 -- the share of the first look; the pick got 1g 38s, with the gold the others left
    H.eq(Pick(FM, key).invest > 5000, true, "more than a share")
    H.same({ FM.SetPickAmount(key, 2) }, { true }, "your number")
    H.same({ FM.SetPickAmount(key, 3) }, { true }, "another")
    H.same({ FM.SetPickAmount(key, nil) }, { true }, "Reset amount")
    H.same(Rows(FM), row, "every row as planned")
    -- a number the plan was made with ("Keep edits"): the plan never had one of its own; what is left pays for it
    H.same({ FM.SetPickAmount(key, 2) }, { true }, "your number again")
    Pick(FM, key).planInvest = nil
    FM.trade.pickShare = 100 -- not one craft
    H.same({ FM.SetPickAmount(key, nil) }, { true }, "Reset amount")
    H.same(Rows(FM), row, "not one craft for a share: the gold left")
end)

H.test("held plan: an edit reads the settings the plan was made with, a change that waits is not half applied", function()
    local CHANGES = {
        { "another profession", function(FM) FM.GetSettings().tableProf = "Tailor" end },
        { "Exclude vendor flips", function(FM) FM.FilterSet("picks").noVendor = true end },
        { "a rarity", function(FM) FM.SetTableRarity("picks", 1, false) end },
        { "Profit", function(FM) FM.GetSettings().tableProfitPct = 900 end },
    }
    for _, change in ipairs(CHANGES) do
        for _, n in ipairs({ 1, 5 }) do
            local FM, env, w = Load()
            local keys, rows = {}, Rows(FM)
            for _, p in ipairs(FM.trade.picks) do
                if p.amountEdit and not p.extra then keys[#keys + 1] = p.key end
            end
            H.eq(#keys > 1, true, "picks to edit")
            change[2](FM)
            FM.PlanPicks()
            M.Settle(FM, env)
            for _, key in ipairs(keys) do
                H.same({ FM.SetPickAmount(key, n) }, { true }, change[1] .. ": your number of " .. key)
                H.same({ FM.SetPickAmount(key, nil) }, { true }, change[1] .. ": Reset amount of " .. key)
            end
            H.same(Rows(FM), rows, change[1] .. ": the rows as planned")
            H.same({ w.plans, FM.PlanWaits() }, { 0, "settings changed" }, change[1] .. ": it still waits")
        end
    end
end)

H.test("held plan: an accepted pick, one back from hiding and the Add item dialog read the plan's settings too", function()
    local CHANGES = {
        { "Profit 900%", function(FM) FM.GetSettings().tableProfitPct = 900 end },
        -- Bankalt knows the belt too
        { "another character", function(FM) FM.SetTableChar("Bankalt") end },
        { "another profession", function(FM) FM.GetSettings().tableProf = "Tailor" end },
        { "Exclude stock for crafting", function(FM) FM.FilterSet("picks").noStock = true end },
    }
    local function Text(p)
        return p and table.concat({ p.key, tostring(p.char), tostring(p.amount), tostring(p.invest), table.concat(p.steps or {}, "/") }, " ")
    end
    -- what each action makes of the belt, with the change made first or never
    local ACTS = {
        { "Change amount of an accepted pick", function(FM)
            H.eq(FM.FreezePick(M.BELT, true), true, "accepted")
            return function()
                H.same({ FM.SetPickAmount(M.BELT, 7) }, { true }, "a new target")
                return Text(Pick(FM, M.BELT))
            end
        end },
        { "Reset amount of an accepted pick", function(FM)
            H.eq(FM.FreezePick(M.BELT, true), true, "accepted")
            H.same({ FM.SetPickAmount(M.BELT, 7) }, { true }, "a new target")
            return function()
                H.same({ FM.SetPickAmount(M.BELT, nil) }, { true }, "Reset amount")
                return Text(Pick(FM, M.BELT))
            end
        end },
        { "a pick with your number back from hiding", function(FM)
            H.same({ FM.SetPickAmount(M.BELT, 7) }, { true }, "your number")
            H.eq(FM.HidePick(M.BELT), true, "hidden")
            return function()
                H.eq(FM.UnhidePick(M.BELT), true, "shown again")
                return Text(Pick(FM, M.BELT))
            end
        end },
        { "the Add item dialog", function(FM)
            return function()
                local preview, why = FM.PickPreview(M.BELT, "craft", nil, nil)
                H.eq(why, nil, "a preview")
                return preview.n .. " " .. tostring(preview.own) .. " " .. Text(preview.pick)
            end
        end },
    }
    local function Stock(FM) FM.Owned = function(key) return key == M.LEATHER and 10 or 0 end end
    for _, act in ipairs(ACTS) do
        local plain = act[2]((Load(Stock)))()
        H.eq(plain ~= nil, true, act[1] .. ": a pick")
        for _, change in ipairs(CHANGES) do
            local FM, env, w = Load(Stock)
            local Act = act[2](FM)
            change[2](FM)
            FM.PlanPicks()
            M.Settle(FM, env)
            H.eq(FM.PlanWaits(), "settings changed", change[1] .. " waits")
            H.eq(Act(), plain, act[1] .. " with " .. change[1] .. " waiting")
            H.eq(w.plans, 0, "nothing planned")
        end
    end
end)

H.test("held plan: a flip that is gone and one you ignored in the same pass", function()
    local FM, env = Load(function(FM) FM.GetSettings().tableInvestPct = 40 end)
    local flip = Pick(FM, M.CLOTH)
    H.eq(flip and flip.kind, "flip", "the cloth is a flip of the plan")
    local errors = {}
    env.geterrorhandler = function() return function(err) errors[#errors + 1] = err end end
    FM.FlipLiveState = function() return "gone", nil, 0, 5 end
    FM.sources = nil
    FM.ComputeTrade(false, nil, "recipes")
    H.eq(FM.TradeBusy(), true, "a pass runs")
    FM.PickGone(M.CLOTH)
    FM.SetExcluded(M.CLOTH, true)
    FM.PlanPicks()
    M.Settle(FM, env)
    H.same({ Pick(FM, M.CLOTH), errors }, { nil, {} }, "it left once, no error")
end)

H.test("held plan: hide, completed, ignored: the row leaves, the others stay", function()
    local ACTS = {
        { "Hide plan from Picks", function(FM, key) return FM.HidePick(key) end },
        { "Mark as completed", function(FM, key) return FM.CompletePick(key) end },
        { "Ignore", function(FM, key)
            FM.SetExcluded(key, true)
            FM.PlanPicks()
            return true
        end, "settings changed" },
    }
    for _, act in ipairs(ACTS) do
        local FM, env, w = Load()
        local key = Two(FM).key
        local others, n = Rows(FM, key), FM.trade.pickPlan
        H.eq(act[2](FM, key), true, act[1])
        H.same({ Pick(FM, key), FM.trade.pickRank[key], FM.trade.pickPlan }, { nil, nil, n - 1 }, act[1] .. ": out of the plan")
        H.same(Rows(FM, key), others, act[1] .. ": the others as planned")
        for i, p in ipairs(FM.trade.picks) do H.eq(p.rank, i, act[1] .. ": numbered again") end
        M.Settle(FM, env)
        H.same({ w.passes, w.plans, FM.PlanWaits() }, { 0, 0, act[3] }, act[1] .. ": nothing planned")
    end
end)

H.test("held plan: a hidden pick comes back with Refresh, one you froze by itself", function()
    local FM, env, w = Load()
    local key = Two(FM).key
    FM.HidePick(key)
    H.eq(FM.UnhidePick(key), true, "shown again")
    FM.PlanPicks()
    H.same({ Pick(FM, key), FM.PlanWaits() }, { nil, "a hidden pick is back" }, "it waits for Refresh")
    FM.TableRefresh()
    M.Settle(FM, env)
    H.eq(Pick(FM, key) ~= nil, true, "with the new plan")
    H.eq(FM.FreezePick(key), true, "frozen")
    local rows = Rows(FM)
    FM.HidePick(key)
    H.eq(Pick(FM, key), nil, "hidden")
    H.eq(FM.ShowHiddenPicks(), 1, "all shown again")
    H.same({ Pick(FM, key) ~= nil, FM.PlanWaits() }, { true, nil }, "the frozen one is back")
    H.same(Rows(FM), rows, "in its place, every row as before")
    H.eq(w.plans, 1, "one plan: Refresh's")
end)

H.test("held plan: freezing a pick out of scope puts it at the plan's end, nobody leaves", function()
    local FM, _, w = Load(function(FM)
        FM.GetSettings().tablePicksDynamic, FM.GetSettings().tableInvestPicks = false, 1
    end)
    local own, extra = Two(FM)
    H.eq(own ~= nil and extra ~= nil, true, "one in the plan, one out of scope")
    local key, others = extra.key, Rows(FM, extra.key)
    H.eq(FM.FreezePick(key, true), true, "accepted")
    local pick = Pick(FM, key)
    H.same({ pick.frozen, pick.extra, pick.rank, FM.trade.pickPlan, FM.trade.pickExtra[key] }, { true, nil, 2, 2, nil }, "the plan's second pick")
    H.same(Rows(FM, key), others, "the others as planned")
    H.eq(w.plans + w.passes, 0, "nothing planned")
    -- a new target of it: its row alone
    if pick.amountEdit then
        H.same({ FM.SetPickAmount(key, pick.amount + 1) }, { true }, "a new target")
        H.same({ Pick(FM, key).amount, Pick(FM, key).rank }, { pick.amount + 1, 2 }, "in its place")
        H.same(Rows(FM, key), others, "the others still as planned")
    end
    H.eq(w.plans + w.passes, 0, "still nothing planned")
end)

H.test("held plan: Add item to Picks... puts its row first, with no plan shown the plan is made with it", function()
    local FM, env, w = Load()
    local key = Two(FM).key
    FM.HidePick(key)
    FM.R().hiddenPicks = nil
    local from = key == M.SPICE and "vendor" or key == M.CLOTH and "flip" or "craft"
    local others = Rows(FM)
    H.same({ FM.AddSetPick(key, from, 2) }, { true }, "added")
    H.same({ Pick(FM, key).rank, Pick(FM, key).amountWant }, { 1, 2 }, "the first pick, your number")
    H.same(Rows(FM, key), others, "the others as planned")
    H.eq(w.plans + w.passes, 0, "nothing planned")
    H.same({ FM.RemoveSetPick(key) }, { true }, "Remove from Picks")
    H.same(Rows(FM), others, "gone, the others as planned")
    H.eq(w.plans + w.passes, 0, "still nothing planned")
    -- no plan yet
    FM.trade.picks = nil
    H.same({ FM.AddSetPick(key, from, 2) }, { true }, "added without a plan")
    M.Settle(FM, env)
    H.same({ w.plans, Pick(FM, key) and Pick(FM, key).amountWant }, { 1, 2 }, "the first plan has it")
end)

H.test("held plan: what you do while a pass for the other tabs runs is there at its end", function()
    local FM, env, w = Load(function(FM)
        FM.GetSettings().tablePicksDynamic, FM.GetSettings().tableInvestPicks = false, 1
    end)
    local own, extra = Two(FM)
    local a, b = own.key, extra.key
    FM.sources = nil
    FM.ComputeTrade(false, nil, "recipes")
    H.eq(FM.TradeBusy(), true, "a pass runs")
    H.eq(FM.HidePick(a), true, "one hidden")
    H.eq(FM.FreezePick(b, true), true, "one accepted")
    M.Settle(FM, env)
    H.same({ Pick(FM, a), Pick(FM, b).frozen, Pick(FM, b).extra, Pick(FM, b).rank }, { nil, true, nil, 1 }, "both done")
    H.eq(w.plans, 0, "nothing planned")
end)

H.test("held plan: switching Auto-refresh on plans at once, and then every input does", function()
    local FM, env, w = Load()
    FM.GetSettings().tableProfitPct = 12
    FM.PlanPicks()
    FM.GetSettings().tablePicksLock = false
    FM.PlanPicks(true, "auto")
    M.Settle(FM, env)
    H.eq(w.plans, 1, "switched on")
    for i, input in ipairs(INPUTS) do
        input[2](FM.GetSettings(), FM)
        FM.PlanPicks(nil, input[3])
        M.Settle(FM, env)
        H.eq(w.plans, 1 + i, input[1] .. ": planned")
    end
end)

H.test("held plan: without a plan a change waits for the first view of Picks", function()
    local FM, env = M.Load(Files())
    local w = Watch(FM)
    FM.ComputeTrade(false, nil, "open")
    M.Settle(FM, env)
    w.passes = 0
    FM.GetSettings().tableProfitPct = 12
    FM.PlanPicks()
    M.Settle(FM, env)
    H.same({ w.passes, w.plans, FM.trade.picks }, { 0, 0, nil }, "Picks is not shown: nothing")
    H.eq(FM.TableEnsurePlan("picks"), true, "the first view")
    M.Settle(FM, env)
    H.same({ w.plans, FM.PlanWaits() }, { 1, nil }, "its plan has the change")
end)

-- A /reload: the saved data goes over as the file holds it; between: what changes before Picks is opened
local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end
local function Reload(FM, env, between)
    env.FireEvent("PLAYER_LOGOUT")
    local db, r = Copy(env.ForeverMarketDB), Copy(FM.R())
    local FM2, env2 = M.Load(Files(), function(e) e.ForeverMarketDB = db end)
    for key, value in pairs(r) do FM2.R()[key] = value end
    env2.clock = env.clock + 3600
    local w = Watch(FM2)
    if between then between(FM2, env2) end
    env2.FireEvent("PLAYER_LOGIN")
    return FM2, env2, w
end

H.test("held plan: a /reload shows it again whatever changed, the change waits", function()
    local CHANGES = {
        { "nothing", function() end },
        { "a newer snapshot", function(FM) FM.R().last.t = FM.R().last.t + 900 end },
        { "another character's purchase", function(FM)
            FM.R().buys = FM.R().buys or {}
            table.insert(FM.R().buys, "1797318675,7392,10,900,Bankalt")
        end },
        { "your gold", function(FM) FM.R().goldLast.Tester = { copper = 77, t = 1 } end },
        { "a Picks input", function(FM) FM.GetSettings().tableProfitPct = 12 end, "settings changed" },
    }
    for _, change in ipairs(CHANGES) do
        local FM, env = Load()
        local at, rows = FM.trade.pickAt, Rows(FM)
        local FM2, env2, w = Reload(FM, env, change[2])
        FM2.PlanPicks(nil, "first")
        M.Settle(FM2, env2)
        H.same({ w.plans, FM2.trade.pickAt }, { 0, at }, change[1] .. ": the plan of before")
        H.same(Rows(FM2), rows, change[1] .. ": its rows")
        H.eq(FM2.PlanWaits(), change[3], change[1] .. ": what waits")
        FM2.TableRefresh()
        M.Settle(FM2, env2)
        H.eq(w.plans, 1, change[1] .. ": Refresh makes the new one")
    end
    local FM, env = Load()
    local FM2, env2, w = Reload(FM, env, function(next) next.GetVersion = function() return "9.9.9" end end)
    FM2.PlanPicks(nil, "first")
    M.Settle(FM2, env2)
    H.eq(w.plans, 1, "another AddOn version: a new plan")
end)

H.test("held plan: a change and a pick added before Picks is opened find the saved plan", function()
    local FM, env = Load()
    local key = Two(FM).key
    local at = FM.trade.pickAt
    local from = key == M.SPICE and "vendor" or key == M.CLOTH and "flip" or "craft"
    FM.CompletePick(key)
    local others = Rows(FM)
    local FM2, env2, w = Reload(FM, env)
    FM2.GetSettings().tableProfitPct = 12
    FM2.PlanPicks()
    env2.FlushTimers()
    H.same({ w.plans, w.passes, FM2.trade }, { 0, 0, nil }, "a change: nothing computed")
    H.same({ FM2.AddSetPick(key, from, 2) }, { true }, "a pick added")
    M.Settle(FM2, env2)
    H.same({ w.plans, FM2.trade.pickAt, Pick(FM2, key) and Pick(FM2, key).amountWant }, { 0, at, 2 }, "the saved plan with it")
    H.same(Rows(FM2, key), others, "its other rows as saved")
end)

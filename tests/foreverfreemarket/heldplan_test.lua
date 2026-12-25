-- ForeverFreeMarket trade/Calc.lua (FM.RequestPass, FM.DataMoved, FM.EnsureTrade, FM.ReplanPicks), trade/PickState.lua,
-- ui/table/*.lua: what starts a pass and what leaves the Picks plan as it is (FRV-673; held without Auto-refresh since
-- FRV-646). Auto-refresh on means here: with every trigger but "Filters changed"; each trigger alone and that one:
-- triggers_test.lua (FRV-721). Rules:
--   * what you change starts nothing, Auto-refresh on or off: an input of the plan (the Picks row, its checkboxes, the
--     count, the formula, the dropdowns, Rarities, the filters, a setting, an ignored item), a setting the other tabs'
--     rows are made with. No pass runs, nothing is covered by a loader, the rows stay
--   * while a change waits Refresh glows and the summary starts with what waits; a setting put back waits for nothing
--   * Auto-refresh on: changed data makes one pass, which plans Picks again: a deep scan, a feed import, a post, a cancel,
--     a sale, your skill, recipes, standing, specialization. A burst makes one pass. A purchase, a craft, AH mail and units
--     that count read the plan shown again, once, and make no pass (FRV-768, lightplan_test.lua)
--   * Auto-refresh off: none of it does; it waits for Refresh
--   * Refresh makes exactly one new plan, with what waited
--   * an action on one pick changes its row alone: its amount, freeze, hide, Mark as completed, Add item to Picks...,
--     Ignore; also what came while a pass ran. It is judged with the settings and the gold of the plan, not with what waits
--   * a /reload shows the plan again whatever you changed meanwhile; with the trigger "Game reload or login" changed data
--     or another AddOn version make a new one, without it nothing does
--   * no view makes a plan: Picks without one waits for Refresh or a trigger

local H = require("harness")
local M = require("passmarket")

local function Files()
    local files = {}
    for i, file in ipairs(M.FILES) do files[i] = file end
    files[#files + 1] = H.MARKET_TABLE
    return files
end

-- Runs a test with Auto-refresh off and on: fn(auto, what)
local function Both(fn)
    for _, auto in ipairs({ false, true }) do fn(auto, auto and "Auto-refresh on, " or "Auto-refresh off, ") end
end

-- The market table open on Picks, as far as the passes ask (no window is built)
local function Open(FM)
    FM.TableShown = function() return true end
end

-- What the open table does on every tick, at every draw and on a change of tab
local function Look(FM)
    FM.EnsureTrade()
    FM.FollowInputs()
    for _, id in ipairs({ "latest", "learn", "flips", "picks" }) do FM.TableEnsure(id) end
end

-- Auto-refresh, with every trigger but the changed inputs (see the rules)
local function Auto(FM, on)
    H.AutoRefresh(FM, on)
    FM.GetSettings().tableAutoInputs = false
end

-- What a tab waits for (Refresh glows on it)
local function Waits(FM, id) return FM.TabWaits(FM.TableUI.TAB_BY_ID[id]) end

-- w.plans counts the plans made, w.passes the passes, w.light the plans shown read again (FRV-768)
local function Watch(FM, auto)
    Auto(FM, auto)
    local w = { plans = 0, passes = 0, light = 0 }
    local compute, start = FM.ComputePicks, FM.StartTrade
    FM.ComputePicks = function(out, ctx, done)
        if ctx.light then
            w.light = w.light + 1
        elseif not ctx.again then
            w.plans = w.plans + 1
        end
        return compute(out, ctx, done)
    end
    FM.StartTrade = function(...)
        w.passes = w.passes + 1
        return start(...)
    end
    return w
end

-- The market with its first plan, shown
local function Load(setup, auto)
    local FM, env = M.Load(Files())
    local w = Watch(FM, auto)
    Open(FM)
    if setup then setup(FM, env) end
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    H.eq(w.plans, 1, "Refresh plans")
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
    { "the profession", function(s) s.tableProf = "LW" end },
    { "the character", function(s) s.tableChar = "all" end },
    { "a rarity", function(_, FM) FM.SetTableRarity("picks", 1, false) end },
    { "a filter", function(_, FM) FM.FilterSet("picks").noVendor = true end },
    { "the share of C/8h", function(s) s.tableListedShare8On = false end },
}

H.test("held plan: a changed input plans nothing, its change waits for Refresh, put back it waits no more", function()
    Both(function(auto, what)
        for _, input in ipairs(INPUTS) do
            local name = what .. input[1]
            local FM, env, w = Load(nil, auto)
            local trade, rows = FM.trade, Rows(FM)
            H.eq(FM.PlanWaits(), nil, "nothing waits")
            input[2](FM.GetSettings(), FM)
            FM.ViewChanged()
            FM.TableFiltersChanged("picks")
            Look(FM)
            H.same({ FM.TradeBusy(), FM.TableBusyOf("picks"), FM.TableBusyOf("latest") }, { false, nil, nil }, name .. ": no pass, no loader")
            M.Settle(FM, env)
            H.same({ w.passes, w.plans, FM.trade == trade }, { 0, 0, true }, name .. ": nothing computed")
            H.same(Rows(FM), rows, name .. ": the rows stay")
            H.same({ FM.PlanWaits(), Waits(FM, "picks") }, { "settings changed", "settings changed" }, name .. ": it waits, Refresh glows")
            FM.TableRefresh("picks")
            H.eq(FM.PlanWaits(), nil, name .. ": being planned")
            M.Settle(FM, env)
            H.same({ w.passes, w.plans }, { 1, 1 }, name .. ": Refresh makes exactly one plan")
            H.eq(FM.PlanWaits(), nil, name .. ": nothing waits")
        end
        local FM = Load(nil, auto)
        FM.GetSettings().tableProfitPct = 12
        Look(FM)
        H.eq(FM.PlanWaits(), "settings changed", what .. "12 waits")
        FM.GetSettings().tableProfitPct = 10
        H.eq(FM.PlanWaits(), nil, what .. "10 again: the plan's own")
    end)
end)

H.test("held plan: the summary says what waits, first and in grey, and what brings it", function()
    Both(function(auto, what)
        local FM, env = Load(nil, auto)
        local function Line() return (FM.TablePickSummary():gsub("|c%x%x%x%x%x%x%x%x", "")) end
        H.eq(Line():find("settings changed", 1, true), nil, what .. "nothing waits")
        FM.GetSettings().tableProfitPct = 12
        H.eq(Line():find("settings changed", 1, true), 1, what .. "first in the line: " .. Line())
        H.eq(FM.NextPlanText(), auto and "an Auto-refresh trigger or Refresh" or "Refresh", what .. "what makes the next plan")
        FM.TableRefresh("picks")
        M.Settle(FM, env)
        H.eq(Line():find("settings changed", 1, true), nil, what .. "planned with it")
    end)
end)

H.test("held plan: a setting the other tabs' rows read starts nothing either, every tab made of it waits (FRV-673)", function()
    Both(function(auto, what)
        local FM, env, w = Load(nil, auto)
        local trade = FM.trade
        FM.GetSettings().tableCircPct = 20 -- Settings > Picks: a row's own number on Craft and Flip too
        Look(FM)
        M.Settle(FM, env)
        H.same({ w.passes, w.plans, FM.trade == trade }, { 0, 0, true }, what .. "nothing computed")
        H.eq(FM.TableBusyOf("latest"), nil, what .. "no loader on Craft")
        H.same({ Waits(FM, "picks") ~= nil, Waits(FM, "latest") ~= nil, Waits(FM, "flips") ~= nil }, { true, true, true },
            what .. "Refresh glows on each")
        FM.TableRefresh("latest")
        M.Settle(FM, env)
        H.same({ w.passes, w.plans }, { 1, 1 }, what .. "Refresh on Craft: one pass, the plan with it")
        H.same({ Waits(FM, "picks"), Waits(FM, "latest"), Waits(FM, "flips") }, {}, what .. "nothing waits")
    end)
end)

-- What happens in the game, each as the AddOn's own code tells it; the last: it changes only what you hold (FRV-768)
local DATA = {
    { "a deep scan", function(FM, env)
        env.clock = env.clock + 600
        FM.R().last = { t = env.clock, fp = FM.R().last.fp }
        FM.OnDeepScanSaved("scan")
    end },
    { "a feed import", function(FM, env)
        env.clock = env.clock + 600
        FM.R().last = { t = env.clock, fp = FM.R().last.fp }
        FM.OnDeepScanSaved("feed")
    end },
    { "a purchase", function(FM) FM.LogPurchase(M.LEATHER, 10, 900) end, true },
    { "a post", function(FM) FM.DataMoved("post") end },
    { "a cancelled auction", function(FM) FM.DataMoved("cancel") end },
    { "a sale", function(FM) FM.DataMoved("sale") end },
    { "AH mail", function(FM) FM.DataMoved("mail") end, true },
    { "a craft", function(FM) FM.DataMoved("craft") end, true },
    { "your skill", function(FM) FM.sources = nil FM.DataMoved("skill") end },
    { "recipes read", function(FM) FM.sources = nil FM.DataMoved("recipes") end },
    { "your reputation", function(FM) FM.DataMoved("reputation") end },
}

H.test("held plan: changed data makes one pass and one plan with Auto-refresh on, off it waits for Refresh (FRV-673)", function()
    Both(function(auto, what)
        for _, event in ipairs(DATA) do
            local name = what .. event[1]
            local FM, env, w = Load(nil, auto)
            local picks, rows = FM.trade.picks, Rows(FM)
            event[2](FM, env)
            Look(FM)
            M.Settle(FM, env)
            local light = auto and event[3] and 1 or 0
            local n = (auto and 1 or 0) - light
            H.same({ w.passes, w.plans, w.light, FM.trade.picks == picks }, { n, n, light, not auto }, name .. ": the passes and plans it makes")
            if not auto then H.same(Rows(FM), rows, name .. ": the rows stay") end
            Look(FM)
            M.Settle(FM, env)
            H.same({ w.passes, w.plans, w.light }, { n, n, light }, name .. ": once")
            FM.TableRefresh("picks")
            M.Settle(FM, env)
            H.same({ w.passes, w.plans, w.light }, { n + 1, n + 1, light }, name .. ": Refresh makes one")
        end
        -- a burst: one pass for all of it
        local FM, env, w = Load(nil, auto)
        for _ = 1, 3 do
            for i = 3, #DATA do DATA[i][2](FM, env) end
        end
        M.Settle(FM, env)
        H.same({ w.passes, w.plans }, { auto and 1 or 0, auto and 1 or 0 }, what .. "a burst of them: at most one pass")
    end)
end)

-- Craft and Learn lack a recipe you learned since: nothing else would say so
H.test("held plan: a recipe learned since waits where recipes are read (FRV-673)", function()
    Both(function(auto, what)
        local FM, env = Load(nil, auto)
        FM.recipesVersion = (FM.recipesVersion or 0) + 1
        local why = "your recipes changed" -- (told by the counter alone: with Auto-refresh on its pass follows the event)
        H.same({ Waits(FM, "picks"), Waits(FM, "latest"), Waits(FM, "learn"), Waits(FM, "flips") }, { why, why, why, nil },
            what .. "Picks, Craft and Learn name it, Flip has no recipe")
        FM.RecipesMissing = function() return nil end
        H.eq(FM.TableEmptyText("latest", 0):find(auto and "Waiting for an Auto-refresh trigger or Refresh: your recipes changed."
            or "Waiting for Refresh: your recipes changed.", 1, true) ~= nil, true, what .. "an empty Craft tab says what brings the rows")
        FM.TableRefresh("picks")
        M.Settle(FM, env)
        H.same({ Waits(FM, "picks"), Waits(FM, "latest") }, {}, what .. "read: nothing waits")
    end)
end)

H.test("held plan: what is no change of the data starts nothing, also with Auto-refresh on", function()
    Both(function(auto, what)
        local FM, env, w = Load(nil, auto)
        for _, event in ipairs({ "BAG_UPDATE_DELAYED", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED",
            "MAIL_INBOX_UPDATE", "OWNED_AUCTIONS_UPDATED" }) do env.FireEvent(event, false, false) end
        FM.stockVersion, FM.listingsVersion = (FM.stockVersion or 0) + 1, (FM.listingsVersion or 0) + 1
        for _ = 1, 3 do Look(FM) end
        M.Settle(FM, env)
        H.same({ w.passes, w.plans, Waits(FM, "picks"), Waits(FM, "latest") }, { 0, 0, nil, nil },
            what .. "zones, bags that hold the same and a look at every tab")
    end)
end)

H.test("held plan: a scan's plan has what waited; what comes while it runs joins or follows it once", function()
    local function Scan(FM, env, why)
        env.clock = env.clock + 600
        FM.R().last = { t = env.clock, fp = FM.R().last.fp }
        FM.OnDeepScanSaved(why or "scan")
    end
    local FM, env, w = Load(nil, true)
    FM.GetSettings().tableProfitPct = 12
    H.eq(FM.PlanWaits(), "settings changed", "a change waits")
    Scan(FM, env)
    H.eq(FM.TableBusyOf("picks") ~= nil, true, "the loader covers Picks")
    M.Settle(FM, env)
    H.same({ w.passes, w.plans, FM.trade.pickT == FM.R().last.t }, { 1, 1, true }, "one plan of the scan")
    H.eq(FM.PlanWaits(), nil, "with the change")
    -- a feed import, whose pass runs when a deep scan ends
    Scan(FM, env, "feed")
    Scan(FM, env)
    w.plans = 0
    M.Settle(FM, env)
    H.eq(w.plans, 1, "one plan for both")
    -- the marketplace off: nothing is computed, and nothing behind your back later
    FM.MarketEnabled = function() return false end
    w.passes = 0
    Scan(FM, env)
    M.Settle(FM, env)
    H.eq(w.passes, 0, "a scan with the marketplace off computes nothing")
    -- Auto-refresh off: a deep scan waits too, named by what waits
    FM, env, w = Load()
    Scan(FM, env)
    M.Settle(FM, env)
    H.same({ w.passes, w.plans, FM.PlanWaits(), Waits(FM, "latest") }, { 0, 0, "newer AH data", "newer AH data" },
        "Auto-refresh off: a deep scan computes nothing, every tab waits")
end)

H.test("held plan: switching Auto-refresh on computes nothing, whatever moved meanwhile (FRV-721)", function()
    local FM, env, w = Load()
    FM.GetSettings().tableProfitPct = 12
    Auto(FM, true)
    Look(FM)
    M.Settle(FM, env)
    H.same({ w.passes, FM.PlanWaits() }, { 0, "settings changed" }, "only a change of yours waits: nothing starts")
    for _, input in ipairs(INPUTS) do
        input[2](FM.GetSettings(), FM)
        Look(FM)
        M.Settle(FM, env)
        H.eq(w.passes, 0, input[1] .. ": nothing starts")
    end
    FM, env, w = Load()
    DATA[1][2](FM, env)
    M.Settle(FM, env)
    H.eq(w.passes, 0, "a deep scan waits with it off")
    Auto(FM, true)
    Look(FM)
    M.Settle(FM, env)
    H.same({ w.passes, w.plans, FM.PlanWaits() }, { 0, 0, "newer AH data" }, "switched on: it waits for the next trigger or Refresh")
    DATA[1][2](FM, env)
    M.Settle(FM, env)
    H.same({ w.passes, w.plans, FM.PlanWaits() }, { 1, 1, nil }, "the next deep scan: its pass")
end)

H.test("held plan: Change amount changes its row alone, more units cost what the others leave", function()
    Both(function(auto)
        local FM, env, w = Load(nil, auto)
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
end)

H.test("held plan: Reset amount gives back the plan's pick, also one that had more than one pick's share of the gold", function()
    Both(function(auto)
        local FM = Load(nil, auto)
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
end)

H.test("held plan: an edit reads the settings the plan was made with, a change that waits is not half applied", function()
    Both(function(auto)
        local CHANGES = {
            { "another profession", function(FM) FM.GetSettings().tableProf = "Tailor" end },
            { "Exclude vendor flips", function(FM) FM.FilterSet("picks").noVendor = true end },
            { "a rarity", function(FM) FM.SetTableRarity("picks", 1, false) end },
            { "Profit", function(FM) FM.GetSettings().tableProfitPct = 900 end },
        }
        for _, change in ipairs(CHANGES) do
            for _, n in ipairs({ 1, 5 }) do
                local FM, env, w = Load(nil, auto)
                local keys, rows = {}, Rows(FM)
                for _, p in ipairs(FM.trade.picks) do
                    if p.amountEdit and not p.extra then keys[#keys + 1] = p.key end
                end
                H.eq(#keys > 1, true, "picks to edit")
                change[2](FM)
                Look(FM)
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
end)

H.test("held plan: an accepted pick, one back from hiding and the Add item dialog read the plan's settings too", function()
    Both(function(auto)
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
            local plain = act[2]((Load(Stock, auto)))()
            H.eq(plain ~= nil, true, act[1] .. ": a pick")
            for _, change in ipairs(CHANGES) do
                local FM, env, w = Load(Stock, auto)
                local Act = act[2](FM)
                change[2](FM)
                Look(FM)
                M.Settle(FM, env)
                H.eq(FM.PlanWaits(), "settings changed", change[1] .. " waits")
                H.eq(Act(), plain, act[1] .. " with " .. change[1] .. " waiting")
                H.eq(w.plans, 0, "nothing planned")
            end
        end
    end)
end)

H.test("held plan: a flip that is gone and one you ignored in the same pass", function()
    local FM, env = Load(function(FM) FM.GetSettings().tableInvestPct = 40 end)
    local flip = Pick(FM, M.CLOTH)
    H.eq(flip and flip.kind, "flip", "the cloth is a flip of the plan")
    local errors = {}
    env.geterrorhandler = function() return function(err) errors[#errors + 1] = err end end
    FM.FlipLiveState = function() return "gone", nil, 0, 5 end
    FM.sources = nil
    FM.RequestPass("late")
    H.eq(FM.TradeBusy(), true, "a pass runs")
    FM.PickGone(M.CLOTH)
    FM.SetExcluded(M.CLOTH, true)
    FM.PicksHeldSync()
    M.Settle(FM, env)
    H.same({ Pick(FM, M.CLOTH), errors }, { nil, {} }, "it left once, no error")
end)

H.test("held plan: hide, completed, ignored: the row leaves, the others stay", function()
    Both(function(auto)
        local ACTS = {
            { "Hide plan from Picks", function(FM, key) return FM.HidePick(key) end, "the gold of a pick that left is free" },
            { "Mark as completed", function(FM, key) return FM.CompletePick(key) end, "the gold of a pick that left is free" },
            { "Ignore", function(FM, key)
                FM.SetExcluded(key, true)
                FM.PicksHeldSync() -- as the row menu's Ignore does
                return true
            end, "settings changed" },
        }
        for _, act in ipairs(ACTS) do
            local FM, env, w = Load(nil, auto)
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
end)

H.test("held plan: a hidden pick comes back with Refresh, one you froze by itself", function()
    Both(function(auto)
        local FM, env, w = Load(nil, auto)
        local key = Two(FM).key
        FM.HidePick(key)
        H.eq(FM.UnhidePick(key), true, "shown again")
        Look(FM)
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
end)

H.test("held plan: freezing a pick out of scope puts it at the plan's end, nobody leaves", function()
    Both(function(auto)
        local FM, _, w = Load(function(FM)
            FM.GetSettings().tablePicksDynamic, FM.GetSettings().tableInvestPicks = false, 1
        end, auto)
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
end)

H.test("held plan: Add item to Picks... puts its row first, with no plan shown it waits for the next plan", function()
    Both(function(auto)
        local FM, env, w = Load(nil, auto)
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
        H.same({ w.plans, w.passes, FM.trade.picks }, { 0, 0, nil }, "no plan is made for it (FRV-721)")
        FM.TableRefresh("picks")
        M.Settle(FM, env)
        H.same({ w.plans, Pick(FM, key) and Pick(FM, key).amountWant }, { 1, 2 }, "the next plan has it")
    end)
end)

H.test("held plan: what you do while a pass for the other tabs runs is there at its end", function()
    local FM, env, w = Load(function(FM)
        FM.GetSettings().tablePicksDynamic, FM.GetSettings().tableInvestPicks = false, 1
    end)
    local own, extra = Two(FM)
    local a, b = own.key, extra.key
    FM.sources = nil
    FM.RequestPass("late")
    H.eq(FM.TradeBusy(), true, "a pass runs")
    H.eq(FM.HidePick(a), true, "one hidden")
    H.eq(FM.FreezePick(b, true), true, "one accepted")
    M.Settle(FM, env)
    H.same({ Pick(FM, a), Pick(FM, b).frozen, Pick(FM, b).extra, Pick(FM, b).rank }, { nil, true, nil, 1 }, "both done")
    H.eq(w.plans, 0, "nothing planned")
end)

H.test("held plan: no view makes a plan, a change waits for the first one too (FRV-721)", function()
    Both(function(auto, what)
        local FM, env = M.Load(Files())
        local w = Watch(FM, false)
        FM.RequestPass("open")
        M.Settle(FM, env)
        Auto(FM, auto)
        w.passes = 0
        FM.GetSettings().tableProfitPct = 12
        FM.TableFiltersChanged("picks")
        Open(FM)
        for _ = 1, 3 do Look(FM) end
        M.Settle(FM, env)
        H.same({ w.passes, w.plans, FM.trade.picks, FM.PlanWaits() }, { 0, 0, nil, "no plan yet" }, what .. "Picks shown: nothing")
        FM.TableRefresh("picks")
        M.Settle(FM, env)
        H.same({ w.plans, FM.PlanWaits() }, { 1, nil }, what .. "Refresh: its plan has the change")
    end)
end)

-- A /reload: the saved data goes over as the file holds it; between: what changes before Picks is opened
local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end
local function Reload(FM, env, between, auto)
    env.FireEvent("PLAYER_LOGOUT")
    local db, r = Copy(env.ForeverMarketDB), Copy(FM.R())
    local FM2, env2 = M.Load(Files(), function(e) e.ForeverMarketDB = db end)
    for key, value in pairs(r) do FM2.R()[key] = value end
    env2.clock = env.clock + 3600
    local w = Watch(FM2, auto)
    Open(FM2)
    if between then between(FM2, env2) end
    env2.FireEvent("PLAYER_LOGIN")
    return FM2, env2, w
end

H.test("held plan: a /reload shows it again whatever you changed; changed data makes a new one with its trigger on", function()
    -- { what, how, what waits then with Auto-refresh off, the plans made with it on }
    local CHANGES = {
        { "nothing", function() end, nil, 0 },
        { "a newer snapshot", function(FM) FM.R().last.t = FM.R().last.t + 900 end, "newer AH data", 1 },
        { "a purchase of yours", function(FM)
            FM.R().buys = FM.R().buys or {}
            table.insert(FM.R().buys, FM.Now() .. ",7392,10,900,Tester")
        end, nil, 1 },
        { "your gold, spent without the AddOn", function(FM) FM.R().goldLast.Tester = { copper = 77, t = 1 } end, nil, 1 },
        { "a Picks input", function(FM) FM.GetSettings().tableProfitPct = 12 end, "settings changed", 0 },
    }
    Both(function(auto, what)
        for _, change in ipairs(CHANGES) do
            local name = what .. change[1]
            local FM, env = Load(nil, auto)
            local at, rows = FM.trade.pickAt, Rows(FM)
            local FM2, env2, w = Reload(FM, env, change[2], auto)
            FM2.EnsureTrade()
            H.eq(FM2.trade.pickAt, at, name .. ": shown at once, without a pass")
            M.Settle(FM2, env2)
            local plans = auto and change[4] or 0
            H.same({ w.plans, FM2.trade.pickAt == at }, { plans, plans == 0 }, name .. ": the plan of before, or a new one")
            if plans == 0 then
                H.same(Rows(FM2), rows, name .. ": its rows")
                H.eq(FM2.PlanWaits(), change[3], name .. ": what waits")
            end
            FM2.TableRefresh("picks")
            M.Settle(FM2, env2)
            H.eq(w.plans, plans + 1, name .. ": Refresh makes a new one")
        end
        local FM, env = Load(nil, auto)
        local FM2, env2, w = Reload(FM, env, function(next) next.GetVersion = function() return "9.9.9" end end, auto)
        FM2.EnsureTrade()
        M.Settle(FM2, env2)
        H.eq(w.plans, auto and 1 or 0, what .. "another AddOn version: a new plan, none by itself with it off")
        if not auto then
            H.same({ FM2.trade.picks, FM2.PlanWaits() }, { nil, "no plan yet" }, what .. "Picks says it has none")
            H.eq(FM2.TableEmptyText("picks"):find("made by another version", 1, true) ~= nil, true, what .. "and why")
        end
    end)
end)

H.test("held plan: item data that came late brings a pass that keeps the plan, with a real change a new one (FRV-673)", function()
    local FM, env, w = Load(nil, true)
    local at, picks = FM.trade.pickAt, FM.trade.picks
    FM.DataMoved("recipes", true)
    M.Settle(FM, env)
    H.same({ w.passes, w.plans, FM.trade.pickAt, FM.trade.picks == picks }, { 1, 0, at, true }, "late data: the rows alone")
    FM.DataMoved("recipes", true)
    FM.DataMoved("buy")
    M.Settle(FM, env)
    H.same({ w.passes, w.plans }, { 2, 1 }, "with a purchase: a new plan")
    -- over a /reload: the plan of before stands
    FM, env = Load(nil, true)
    at = FM.trade.pickAt
    FM, env, w = Reload(FM, env, function(next) next.DataMoved("recipes", true) end, true)
    FM.EnsureTrade()
    M.Settle(FM, env)
    H.same({ w.plans, FM.trade.pickAt }, { 0, at }, "late data before the first view: the plan of before")
    -- not read yet at the logout: late data is no reason for a new plan, a purchase is
    for _, case in ipairs({ { "late data", "recipes", true, 0 }, { "a purchase", "buy", nil, 1 } }) do
        FM, env = Load(nil, true)
        at = FM.trade.pickAt
        FM.DataMoved(case[2], case[3])
        FM, env, w = Reload(FM, env, nil, true)
        FM.EnsureTrade()
        M.Settle(FM, env)
        H.same({ w.plans, FM.trade.pickAt == at }, { case[4], case[4] == 0 }, case[1] .. " before the /reload")
    end
end)

H.test("held plan: a change and a pick added before Picks is opened find the saved plan", function()
    Both(function(auto, what)
        local FM, env = Load(nil, auto)
        local key = Two(FM).key
        local at = FM.trade.pickAt
        local from = key == M.SPICE and "vendor" or key == M.CLOTH and "flip" or "craft"
        FM.CompletePick(key)
        local others = Rows(FM)
        local FM2, env2, w = Reload(FM, env, nil, auto)
        FM2.TableShown = function() return false end -- not opened yet
        local enabled = FM2.MarketEnabled
        FM2.MarketEnabled = function() return false end -- the pass after login is left out (firstpass_test.lua)
        env2.FlushTimers()
        FM2.MarketEnabled = enabled
        FM2.GetSettings().tableProfitPct = 12
        FM2.TableFiltersChanged("picks")
        env2.FlushTimers()
        H.same({ w.plans, w.passes, FM2.trade }, { 0, 0, nil }, what .. "a change: nothing computed")
        H.same({ FM2.AddSetPick(key, from, 2) }, { true }, what .. "a pick added")
        Open(FM2)
        FM2.EnsureTrade()
        M.Settle(FM2, env2)
        H.same({ w.plans, FM2.trade.pickAt, Pick(FM2, key) and Pick(FM2, key).amountWant }, { 0, at, 2 }, what .. "the saved plan with it")
        H.same(Rows(FM2, key), others, what .. "its other rows as saved")
    end)
end)

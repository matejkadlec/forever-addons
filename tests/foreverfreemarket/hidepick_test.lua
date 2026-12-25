-- ForeverFreeMarket trade/PickState.lua, trade/Picks.lua, ui/table/*.lua: "Hide plan from Picks" (FRV-627) and the pick's row
-- menu. Rules (the maintainer's ticket, 2026-12-14):
--   * every kind of pick can be hidden: it leaves Picks for the time of "Hide plan for" (15 minutes to 24 hours, 2 hours
--     by default). Its gold waits for the next plan, and when the time is over so does the item: Refresh glows (FRV-673:
--     hiding starts no plan, with Auto-refresh on either)
--   * the chat line: "<item>: hidden from Picks for 2 hours."
--   * a frozen pick or one with your number waits meanwhile and comes back as it was; a pick out of scope only leaves the
--     list
--   * an entry of before 1.167 (FRV-193: a flip, 24 hours or until its listings change) counts for 2 hours
--   * the footer counts what is hidden, its click shows every one again; the item is never ignored
--   * FRV-218: the Ignored list has every hidden pick with "(hidden)" (an item both ignored and hidden once, as ignored),
--     and its menu's first entry "Show this pick again" brings that one back
--   * the row menu of a pick: the ticket's entries in its order with two dividers
local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local G = 10000 -- copper in 1g
local HOUR = 3600

-- Four records, 6 hours apart, each with so many units bought in its interval (as picks_test.lua)
local function Records(perInterval)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3] = B(10000), B(50)
        f[9] = B(360)
        f[10], f[11] = B(perInterval), B(3)
        f[22] = B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- Budget 100g, Picks 5, the plan held; the timers further away than 10 s wait in env.later until Later runs them
local function Setup()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    H.AutoRefresh(FM, true) -- Auto-refresh on, where hiding plans nothing either (FRV-673)
    local s = FM.GetSettings()
    s.tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    s.tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    s.tableInvestManual, s.tableInvestPctOn, s.tableInvestAmount, s.tableInvestPicks = true, false, 100 * G, 5
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 200 * G end
    FM.Owned = function() return 0, 0, 0 end
    FM.VendorUnit = function(key) if key == "301" then return 1000 end return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    for _, key in ipairs({ "105", "201", "202", "205", "301" }) do FM.R().items[key] = { d = Records(27) } end
    local after = env.C_Timer.After
    env.later = {}
    env.C_Timer.After = function(seconds, fn)
        if seconds > 10 then env.later[#env.later + 1] = { at = env.clock + seconds, fn = fn } return end
        return after(seconds, fn)
    end
    return FM, env
end

-- The clock goes on and what was due by then runs
local function Later(env, seconds)
    env.clock = env.clock + seconds
    local due, rest = {}, {}
    for _, e in ipairs(env.later) do
        local list = e.at <= env.clock and due or rest
        list[#list + 1] = e
    end
    env.later = rest
    for _, e in ipairs(due) do e.fn() end
    env.FlushTimers()
end

-- A craft of one material at 10s (item 900 from the AH), sold at 1g
local function Craft(key, recipe)
    return { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking", skillNow = 150, learn = recipe },
        learned = recipe == nil, sell = 10000, usual = 10000, cost = 1000, profit = 10000 * 0.95 - 1000, qty = 50, own = 0,
        sold12 = 43 / 2, parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
end

-- One pick of each kind: a craft, a recipe to learn, an AH flip (2 at 40s and 3 at 60s under a usual price of 1g) and a
-- vendor flip (10s at a vendor)
local function Rows()
    return { crafts = { Craft("201"), Craft("205", { { kind = "trainer", price = 1000, req = 100, where = "Trainer X, Orgrimmar" } }) },
        flips = { { key = "105", kind = "under", sell = 9999, usual = 10000, top = 6000, units = 5, support = 55, wall = 10000, qty = 60,
            sold12 = 10, st = { u72 = 10000, buyers = 108, listed72 = 60, swing = 0.2, fresh = true } } },
        vendor = { { key = "301", sell = 9999, vendorUnit = 1000, offer = { where = "Vendor, Zone" }, qty = 50, own = 0, sold12 = 43 / 2 } } }
end

local LADDERS = { ["105"] = { { 4000, 2 }, { 6000, 3 }, { 10000, 55 } }, ["900"] = { { 1000, 100000 } } }
local function View()
    return { Get = function(key)
        local ladder, qty = LADDERS[key] or { { 10000, 50 } }, 0
        for _, level in ipairs(ladder) do qty = qty + level[2] end
        return { ladder = ladder, qty = qty, own = 0 }
    end }
end

-- A new plan of the rows with what a new plan keeps, shown in the table
local function NewPlan(FM, env, out)
    local ctx = { view = View(), sources = { profs = {} }, now = env.clock, nowMinutes = math.floor((env.clock - FM.EPOCH) / 60),
        frozen = FM.KeptFrozenPicks(), set = FM.KeptSetPicks() }
    local done = false
    FM.ComputePicks(out, ctx, function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "the pass finished")
    FM.trade = out
    out.t, out.pickAt, out.pickT = env.clock, env.clock, env.clock
    FM.R().last = { t = env.clock, fp = {} }
    FM.sources = ctx.sources
    if not FM.replanWrapped then
        local replan = FM.ReplanPicks
        FM.ReplanPicks = function(edited, view, extra, place) return replan(edited, view or View(), extra, place) end
        FM.replanWrapped = true
    end
    return out
end

local function PickOf(out, key)
    for _, p in ipairs(out.picks) do
        if p.key == key then return p end
    end
    return nil
end

local function Keys(out)
    local keys = {}
    for _, p in ipairs(out.picks) do keys[#keys + 1] = (p.extra and "x" or "") .. p.key end
    table.sort(keys)
    return table.concat(keys, " ")
end

local function Has(text, part)
    return type(text) == "string" and text:find(part, 1, true) ~= nil
end

H.test("hide pick: every kind of pick leaves for the time set, then the next plan may pick it again", function()
    for key, kind in pairs({ ["201"] = "craft", ["205"] = "learn", ["105"] = "flip", ["301"] = "vendor" }) do
        local FM, env = Setup()
        local out = NewPlan(FM, env, Rows())
        H.eq(Keys(out), "105 201 205 301", "a pick of each kind")
        H.eq(PickOf(out, key).kind, kind, "the " .. kind .. " pick")
        local planned = env.clock
        env.clock = planned + 60
        H.same({ FM.HidePick(key) }, { true }, kind .. ": hidden")
        H.eq(Has(env.printed[#env.printed], ": hidden from Picks for 2 hours."), true, tostring(env.printed[#env.printed]))
        H.same(FM.R().hiddenPicks[key], { t = planned + 60, till = planned + 60 + 2 * HOUR }, "saved until when")
        env.FlushTimers()
        out = FM.trade
        H.eq(PickOf(out, key), nil, kind .. ": no pick: " .. Keys(out))
        H.eq(#out.picks, 3, "the others stay")
        H.eq(FM.PlanWaits(), "the gold of a pick that left is free", "its gold waits for the next plan")
        H.eq(Has(out.pickWhy[key], "hidden from Picks by you until " .. os.date("%H:%M", planned + 60 + 2 * HOUR)), true,
            "the reason: " .. tostring(out.pickWhy[key]))
        -- a new plan within the time holds it back too
        env.clock = planned + HOUR
        out = NewPlan(FM, env, Rows())
        H.eq(PickOf(out, key), nil, kind .. ": an hour later still hidden")
        -- the time is over: Refresh glows, the next plan has it
        Later(env, HOUR + 62)
        H.same({ PickOf(FM.trade, key), FM.PlanWaits() }, { nil, "a hidden pick is back" }, kind .. ": it waits for the next plan")
        H.eq(FM.trade.pickWhy[key], "back from hiding, the next plan looks at it", "its tooltip says so")
        H.eq(FM.R().hiddenPicks, nil, "its entry is dropped")
        out = NewPlan(FM, env, Rows())
        H.eq(PickOf(out, key) and PickOf(out, key).kind, kind, kind .. ": back: " .. Keys(out))
    end
end)

H.test("hide pick: its gold goes to the next pick, with the next plan (FRV-627, FRV-673)", function()
    local FM, env = Setup()
    FM.GetSettings().tableInvestPicks = 1
    local rows = { crafts = { Craft("201"), Craft("202") } }
    local out = NewPlan(FM, env, rows)
    local first = out.picks[1].key
    H.eq(out.picks[1].extra, nil, "one place: " .. Keys(out))
    FM.HidePick(first)
    env.FlushTimers()
    H.same({ FM.trade.picks[1].key ~= first, FM.trade.picks[1].extra }, { true, true }, "the one out of scope stays there")
    out = NewPlan(FM, env, { crafts = { Craft("201"), Craft("202") } })
    H.same({ out.picks[1].key ~= first, out.picks[1].extra }, { true, nil }, "the next one has the place: " .. Keys(out))
end)

H.test("hide pick: Hide plan for: 15 minutes to 24 hours, 2 hours by default", function()
    local FM, env = Setup()
    local texts = {}
    for i, m in ipairs(FM.HIDE_PICK_MINUTES) do texts[i] = FM.HideTimeText(m) end
    H.same(texts, { "15 minutes", "30 minutes", "1 hour", "2 hours", "4 hours", "8 hours", "16 hours", "24 hours" }, "the choices")
    H.eq(FM.HidePickMinutes(), 120, "the default")
    FM.GetSettings().tablePicksHideMinutes = 7
    H.eq(FM.HidePickMinutes(), 120, "none of the choices: the default")
    FM.GetSettings().tablePicksHideMinutes = 15
    NewPlan(FM, env, Rows())
    FM.HidePick("201")
    H.eq(Has(env.printed[#env.printed], ": hidden from Picks for 15 minutes."), true, tostring(env.printed[#env.printed]))
    env.FlushTimers()
    H.eq(PickOf(FM.trade, "201"), nil, "hidden")
    Later(env, 14 * 60)
    H.eq(FM.HiddenPicks()["201"] ~= nil, true, "14 minutes: still hidden")
    Later(env, 62)
    H.same({ FM.HiddenPicks()["201"], FM.PlanWaits() }, { nil, "a hidden pick is back" }, "after 15 minutes: over")
end)

H.test("hide pick: a second pick hidden for a shorter time comes back first, each at its own end", function()
    local FM, env = Setup()
    NewPlan(FM, env, Rows())
    FM.FreezePick("201") -- (frozen ones take their places again by themselves)
    FM.FreezePick("301")
    FM.HidePick("201") -- 2 hours
    env.FlushTimers()
    FM.GetSettings().tablePicksHideMinutes = 30
    FM.HidePick("301")
    env.FlushTimers()
    H.eq(Keys(FM.trade), "105 205", "both gone")
    Later(env, 30 * 60 + 1)
    H.eq(Keys(FM.trade), "105 205 301", "30 minutes: the second is back")
    Later(env, 90 * 60 + 1)
    H.eq(Keys(FM.trade), "105 201 205 301", "2 hours: the first too")
end)

H.test("hide pick: a frozen pick waits and comes back as it was, your number too; one out of scope only leaves the list", function()
    local FM, env = Setup()
    local out = NewPlan(FM, env, Rows())
    FM.FreezePick("201")
    local amount = PickOf(out, "201").amount
    FM.SaveSetPick("301", { n = 2, from = "vendor", pos = 2, at = env.clock, held0 = 0 })
    out = NewPlan(FM, env, Rows())
    H.same({ PickOf(out, "301").amount, PickOf(out, "301").amountSet }, { 2, true }, "your 2 of the vendor flip")
    FM.HidePick("201")
    env.FlushTimers()
    FM.HidePick("301")
    env.FlushTimers()
    H.eq(Keys(FM.trade), "105 205", "both hidden")
    H.same({ FM.FrozenPickEntry("201") ~= nil, FM.SetPickEntry("301") ~= nil }, { true, true }, "kept")
    Later(env, 2 * HOUR + 1)
    out = FM.trade
    H.same({ PickOf(out, "201").frozen, PickOf(out, "201").amount, PickOf(out, "301").amount }, { true, amount, 2 }, "back as they were")
    -- out of scope: the plan is not made again
    FM.GetSettings().tableInvestPicks = 1
    FM.SaveFrozenPick("201", nil)
    FM.SaveSetPick("301", nil)
    out = NewPlan(FM, env, { crafts = { Craft("201"), Craft("202") } })
    local extra
    for _, p in ipairs(out.picks) do
        if p.extra then extra = p.key end
    end
    local replanned = 0
    FM.ReplanPicks = function() replanned = replanned + 1 return true end
    H.eq(extra ~= nil and FM.HidePick(extra), true, "one out of scope: " .. Keys(out))
    H.same({ PickOf(out, extra), replanned }, { nil, 0 }, "out of the list, the plan stays")
    H.same({ FM.HidePick("999") }, { false, "it is not in the plan shown" }, "no such pick")
end)

H.test("hide pick: an entry of before 1.167 counts for 2 hours; what is over and what is malformed is dropped at load", function()
    local FM, env = Setup()
    local r, now = FM.R(), env.clock
    r.hiddenPicks = { ["105"] = { t = now - HOUR, top = 6000, levels = { 4000, 6000 } }, ["106"] = { t = now - 3 * HOUR, top = 100, levels = { 100 } },
        ["107"] = { t = now - 3 * HOUR, till = now + HOUR }, ["108"] = { t = now - HOUR, till = now }, ["109"] = "x", ["110"] = {} }
    H.same(FM.HiddenPicks(), { ["105"] = { t = now - HOUR, till = now + HOUR }, ["107"] = { t = now - 3 * HOUR, till = now + HOUR } }, "what counts now")
    local out = NewPlan(FM, env, Rows())
    H.eq(PickOf(out, "105"), nil, "the flip hidden by an earlier version is no pick")
    FM.PruneHiddenPicks(r, now)
    H.same(r.hiddenPicks, { ["105"] = { t = now - HOUR, top = 6000, levels = { 4000, 6000 } }, ["107"] = { t = now - 3 * HOUR, till = now + HOUR } },
        "the rest is dropped")
    Later(env, HOUR + 1)
    H.same({ FM.HiddenPicks()["105"], FM.PlanWaits() }, { nil, "a hidden pick is back" }, "its 2 hours over: the next plan may pick it")
    FM.PruneHiddenPicks(r, env.clock)
    H.eq(r.hiddenPicks, nil, "nothing left: the table goes")
end)

H.test("hide pick: the footer counts what is hidden and its click shows every one again", function()
    local FM, env = Setup()
    NewPlan(FM, env, Rows())
    H.eq(#FM.TableHiddenPicks(), 0, "none")
    FM.HidePick("201")
    env.FlushTimers()
    FM.GetSettings().tablePicksHideMinutes = 15
    FM.HidePick("105")
    env.FlushTimers()
    local list = FM.TableHiddenPicks()
    H.same({ #list, list[1].key, list[2].key }, { 2, "105", "201" }, "both, the next to come back first")
    H.eq(FM.ShowHiddenPicks(), 2, "shown again: 2")
    H.eq(FM.R().hiddenPicks, nil, "none saved")
    H.eq(Keys(NewPlan(FM, env, Rows())), "105 201 205 301", "picks again")
end)

-- The row menu as { labels (a divider "---"), entries by label }; the color codes left out
local function MenuOf(FM, env, row)
    local labels, entries = {}, {}
    env.MenuUtil = { CreateContextMenu = function(owner, generate)
        local root = { CreateTitle = function(_, text) labels[#labels + 1] = text end,
            QueueDivider = function() labels[#labels + 1] = "---" end }
        function root:CreateButton(label, fn)
            local e = { label = label, fn = fn, enabled = true }
            function e:SetEnabled(on) self.enabled = on end
            function e:SetTooltip(fn2) self.tooltip = fn2 end
            local plain = label:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            labels[#labels + 1] = plain
            entries[plain] = e
            return e
        end
        generate(owner, root)
    end }
    env.IsShiftKeyDown = function() return false end
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    FM.ShowPriceGraph = FM.ShowPriceGraph or function() end
    FM.IsFavorite = FM.IsFavorite or function() return false end
    FM.TrackTarget = FM.TrackTarget or function() return nil end
    FM.WatchOpen, FM.Watched = FM.WatchOpen or function() end, FM.Watched or function() return false end
    FM.TableRowClick({ row = row }, "RightButton")
    return labels, entries
end

H.test("pick menu: the entries in the maintainer's order with two dividers, on every kind and on the steps line (FRV-627)", function()
    local FM, env = Setup()
    FM.TableSelectTab("picks")
    FM.BuyShowSelection = function() return true end
    local out = NewPlan(FM, env, Rows())
    local order = "Mark as completed | Hide plan from Picks | Show on Buying tab | --- | Freeze this plan | Add plan to sniper | Change amount | "
        .. "Reset amount | Watch item price... | --- | Add to Favorites | Ignore this item | Show price history | Link item to chat"
    for _, key in ipairs({ "201", "205", "105", "301" }) do
        local pick = PickOf(out, key)
        H.eq(table.concat(MenuOf(FM, env, pick), " | "), FM.GetName(key) .. " | " .. order, pick.kind)
        H.eq(table.concat(MenuOf(FM, env, { stepsOf = pick, key = key }), " | "), FM.GetName(key) .. " | " .. order, pick.kind .. "'s steps line")
    end
    -- the Buy tab hidden: its entry is left out
    local checked = FM.TableTabChecked
    FM.TableTabChecked = function(id) return id ~= "buy" and (not checked or checked(id)) end
    H.eq(table.concat(MenuOf(FM, env, PickOf(out, "201")), " | "), FM.GetName("201") .. " | " .. order:gsub("Show on Buying tab | ", ""),
        "without the Buy tab")
    FM.TableTabChecked = checked
    local uses = FM.UseAuctionatorTabs
    FM.UseAuctionatorTabs = function() return true end
    H.eq(table.concat(MenuOf(FM, env, PickOf(out, "201")), " | "), FM.GetName("201") .. " | " .. order:gsub("Show on Buying tab | ", ""),
        "with Auctionator's tabs in its place (FRV-807)")
    FM.UseAuctionatorTabs = uses
    -- frozen: Unfreeze in Freeze's place; its amount can still be changed
    FM.FreezePick("201")
    local labels, entries = MenuOf(FM, env, PickOf(out, "201"))
    H.eq(table.concat(labels, " | "), FM.GetName("201") .. " | " .. order:gsub("Freeze this plan", "Unfreeze this plan"), "a frozen pick")
    H.same({ entries["Change amount"].enabled, entries["Reset amount"].enabled }, { true, false }, "its target can be set, it is the plan's (FRV-652)")
    -- what only some picks have stays in the second group, after Reset amount
    FM.FrozenPickEntry("201") -- (still frozen)
    FM.SaveSetPick("301", { n = 2, from = "vendor", pos = 2, at = env.clock, held0 = 0, added = true })
    FM.AddPickOpen = function() end
    FM.TrackTarget = function(key) if key == "301" then return { npc = "Vendor" }, "buy" end return nil end
    out = NewPlan(FM, env, Rows())
    H.eq(table.concat(MenuOf(FM, env, PickOf(out, "301")), " | "), FM.GetName("301") .. " | "
        .. order:gsub("Reset amount", "Reset amount | Edit pick... | Remove from Picks | Track Vendor"), "a pick you added")
    -- a click on Hide
    _, entries = MenuOf(FM, env, PickOf(out, "105"))
    local excluded = false
    FM.SetExcluded = function() excluded = true end
    local printed = #env.printed
    entries["Hide plan from Picks"].fn()
    env.FlushTimers()
    H.same({ PickOf(FM.trade, "105"), excluded }, { nil, false }, "hidden, not ignored")
    H.eq(Has(env.printed[printed + 1], ": hidden from Picks for 2 hours."), true, tostring(env.printed[printed + 1]))
end)

-- FRV-218: the Ignored list has the picks you hid, "(hidden)", and brings one back
H.test("hide pick: the Ignored list has a hidden pick with (hidden), Show this pick again brings it back (FRV-218)", function()
    local FM, env = Setup()
    NewPlan(FM, env, Rows())
    FM.HidePick("201")
    env.FlushTimers()
    local excluded = { ["300"] = true }
    FM.GetSettings().excluded = excluded
    FM.IsExcluded = function(key) return excluded[key] == true end
    FM.IsFavorite = function() return false end -- ui/Filters.lua's, not loaded here
    FM.ExcludedCount = function() -- trade/Sources.lua's, not loaded here
        local count = 0
        for _ in pairs(excluded) do count = count + 1 end
        return count
    end
    FM.R().hiddenPicks["300"] = { t = env.clock, till = env.clock + HOUR } -- hidden and ignored
    FM.R().hiddenPicks["106"] = { t = env.clock - 2 * HOUR, till = env.clock - 1 } -- its time is over
    local function Listed()
        local by, n = {}, 0
        for _, row in ipairs(FM.TableRowsOf("ignored", "")) do by[row.key], n = row, n + 1 end
        return by, n
    end
    local by, n = Listed()
    H.same({ n, by["106"] }, { 2, nil }, "the hidden pick and the ignored item, not the one whose time is over")
    H.eq(by["201"].hiddenPick ~= nil, true, "the hidden pick's row")
    H.eq(FM.TableNameMarks(by["201"]):find("(hidden)", 1, true) ~= nil, true, "\"(hidden)\" behind its name")
    H.eq(FM.TableNameMarks(by["201"]):find("(ignored)", 1, true), nil, "not \"(ignored)\"")
    H.same({ by["300"].hiddenPick, FM.TableNameMarks(by["300"]):find("(ignored)", 1, true) ~= nil }, { nil, true },
        "hidden and ignored: once, as ignored")
    H.eq(FM.IgnoredTabCount(), 2, "the tab's label counts both")
    -- right-click > Show this pick again: the entry goes, nothing is planned (FRV-673)
    FM.TableSelectTab("ignored")
    local planned = 0
    FM.RequestPass = function() planned = planned + 1 end
    local labels, entries = MenuOf(FM, env, by["201"])
    H.eq(labels[2], "Show this pick again", "the first entry: " .. table.concat(labels, " | "))
    local printed = #env.printed
    entries["Show this pick again"].fn()
    H.same({ FM.R().hiddenPicks["201"], planned }, { nil, 0 }, "shown again, no plan")
    H.eq(Has(env.printed[printed + 1], ": no longer hidden, the next plan on Picks counts with it."), true, tostring(env.printed[printed + 1]))
    by, n = Listed()
    H.same({ n, by["201"], FM.IgnoredTabCount() }, { 1, nil, 1 }, "its row is gone")
    H.eq(select(2, MenuOf(FM, env, by["300"]))["Show this pick again"], nil, "an ignored row has no such entry")
    H.eq(PickOf(NewPlan(FM, env, Rows()), "201") ~= nil, true, "the next plan picks it again")
end)

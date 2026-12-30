-- ForeverFreeMarket trade/calc/FlipRule.lua (FM.FlipWait), trade/picks/ (FM.SetPickDepth, FM.FlipRecount): how long a Dip waits and
-- what an AH search changes of it (FRV-831). Rules:
--   * the hours a Dip says are never under the hours of buyers of the units listed under its target, else its cell's
--     median: an item's cell by that depth (up to 8h or over it), a commodity's by the measured table of the depth and a
--     slide before the Dip, over 1g the dear one where it promises less (FRV-852)
--   * every AH search that confirms a Dip pick counts the units of others under its list price again: its wait step, its
--     tooltip and its hours and chances follow, in the column (a slide or none) it was planned in; the Confidence is
--     what the chance now leaves of the planned profit
--   * more than 24 hours of buyers: no Dip any more, in orange, nothing expected of it; the pick stays until a new plan
--   * a frozen pick keeps its buy and shows the new numbers, after a /reload too
--   * the Flip tab's row and the pick say the same
--   * a clean Dip (no slide, at most 8h of buyers left after it) buys two batches, the size line says why (FRV-853)
-- The case is FRV-831's: Yellow Power Crystal, 21 Dec 2026: 588 units of others under 6s 58c when it was planned, 888 at the
-- AH a few minutes later. A clean Dip buys 94 of them (two batches), one after a slide 47.

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "scan/Ledger.lua", "scan/Search.lua", "scan/SearchQueue.lua", "trade/sources/", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua",
    "trade/picks/" }
local B = F.Base36
local NOW_MINUTES = 400000
local KEY = "11188"
local BUYERS = 2350 -- a day: 494 units are 5.05 hours of them, 794 are 8.1; one batch is 47 (6% of those of 8h)
local USUAL = 693   -- its target, 95% of it: 6s 58c

-- 588 under the target when it was planned, the ticket's 888 at the AH, and what waits from 6s 65c up
local PLANNED = { { 535, 57 }, { 536, 140 }, { 537, 60 }, { 538, 52 }, { 539, 12 }, { 540, 4 }, { 550, 83 }, { 565, 180 }, { 665, 900 } }
local AT_THE_AH = { { 535, 57 }, { 536, 140 }, { 537, 60 }, { 538, 52 }, { 539, 12 }, { 540, 4 }, { 550, 83 }, { 565, 194 },
    { 585, 29 }, { 595, 27 }, { 598, 9 }, { 599, 4 }, { 600, 26 }, { 609, 6 }, { 610, 74 }, { 617, 4 }, { 618, 14 }, { 619, 43 },
    { 620, 50 }, { 665, 900 } }

-- The same with n more units at 6s 30c, under the target
local function Deeper(ladder, n)
    local out = {}
    for _, level in ipairs(ladder) do
        if level[1] == 665 then out[#out + 1] = { 630, n } end
        out[#out + 1] = level
    end
    return out
end

local function Records()
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3], f[9], f[10], f[11], f[22] = B(USUAL), B(1500), B(360), B(588), B(30), B(588)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

local function Fp(ladder)
    local parts = {}
    for i, level in ipairs(ladder) do parts[i] = ":" .. B(level[2]) .. ":" .. B(level[1] * level[2]) .. ":1" end
    return table.concat(parts, ",")
end

-- The AddOn with a snapshot of the item 2 minutes old and a plan made from it; saved: the saved data of a session
-- before; first(w): what happens before the session's first plan; day: the usual price of the day before the Dip (nil: as
-- ever, no slide)
local function Setup(saved, first, day)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.ForeverMarketDB = saved
    FM.InitializeSavedData()
    H.ListsAtRow(FM) -- (how a plan is made, not the price rule: FRV-1022)
    FM.GetSettings().tablePicksDynamic, FM.GetSettings().tablePicksFormula = false, "ppg"
    H.AutoRefresh(FM, true) -- (a pass plans; a search alone never does)
    FM.FilterSet("picks").noDip = false
    FM.FilterSet("flips").noDip = false
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 150000 end
    FM.Owned = function() return 0, 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.ItemStacks = function() return true end
    env.bought = 0
    FM.BoughtSince = function(key, since) return key == KEY and env.bought > 0 and since <= env.boughtAt and env.bought or 0 end
    FM.FlipSignals = function()
        return { commodity = true, u72 = USUAL, buyers = BUYERS, listed72 = 1500, swing = 0.2, fresh = true,
            med24 = day or USUAL }
    end
    FM.R().items[KEY] = { d = Records() }
    FM.R().last = { t = env.clock - 120, fp = { [KEY] = Fp(PLANNED) } }
    local function Of(list)
        for _, x in ipairs(list or {}) do
            if x.key == KEY then return x end
        end
        return nil
    end
    local w = { FM = FM, env = env }
    function w.Pass()
        FM.RequestPass("inputs")
        env.FlushTimers()
        H.eq(FM.trade.err, nil, "the pass ran through")
    end
    function w.Pick() return Of(FM.trade.picks) end
    function w.Row() return Of(FM.trade.flips) end
    -- a full search of it, a partial one with full = false
    function w.Search(found, full)
        env.clock = env.clock + 5
        local rows = {}
        for i, level in ipairs(found) do
            rows[i] = { aid = i, qty = level[2], buyout = level[1] * level[2], left = 3600, owner = "?" }
        end
        FM.SearchLive(KEY, rows, full ~= false, "c")
    end
    if first then first(w) end
    w.Pass()
    return w
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function LineOf(pick, label)
    for _, r in ipairs(pick.reasons) do
        if r[1] == "l" and r[2] == label then return Plain(r[3]) end
    end
    return nil
end

-- The tooltip notes with a part in them, and their color
local function Notes(pick, part)
    local list, color = {}, nil
    for _, r in ipairs(pick.reasons) do
        if r[1] == "n" and r[2]:find(part, 1, true) then list[#list + 1], color = Plain(r[2]), r[3] end
    end
    return list, color
end

local function Near(got, want, what)
    H.eq(math.abs(got - want) < 1e-6 * math.max(1, math.abs(want)), true, what .. ": " .. tostring(got) .. ", not " .. tostring(want))
end

H.test("flip wait: an item's cell by the depth, never shorter than the hours of buyers before yours (FRV-831)", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local WAIT = FM.FLIP.WAIT
    -- 240 buyers a day: 10 units are an hour
    for _, case in ipairs({
        -- units under the target, the cell, the hours
        { 0, "near", 4 }, { 40, "near", 4 }, { 41, "near", 5 }, { 55, "near", 6 }, { 80, "near", 8 }, { 81, "far", 10 },
        { 100, "far", 10 }, { 166, "far", 17 }, { 240, "far", 24 },
    }) do
        local cell, hours, depth = FM.FlipWait(false, case[1], 240)
        local what = string.format("an item behind %d units", case[1])
        H.eq(cell == WAIT.item[case[2]], true, what .. ": the " .. case[2] .. " cell")
        H.eq(hours, case[3], what .. ": its hours")
        Near(depth, case[1] / 10, what .. ": its depth")
    end
    H.same({ select(2, FM.FlipWait(false, 50, 0)) }, { 4, 0 }, "no buyers known: the cell's")
end)

H.test("flip wait: a commodity's cell by the depth and a slide before it, a dear one's own (FRV-852)", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    -- the measured table (FRV-832): p8, p24, p48, hours by the hours of buyers under the target
    local edges = { 2, 4, 6, 8, 12, 16, 24 }
    local steady = { { 0.84, 0.94, 0.97, 2 }, { 0.72, 0.91, 0.97, 4 }, { 0.62, 0.88, 0.97, 5 }, { 0.48, 0.73, 0.89, 9 },
        { 0.44, 0.70, 0.81, 11 }, { 0.26, 0.63, 0.81, 13 }, { 0.17, 0.50, 0.69, 24 } }
    local slid = { { 0.68, 0.88, 0.92, 4 }, { 0.45, 0.75, 0.91, 10 }, { 0.40, 0.75, 0.85, 10 }, { 0.31, 0.60, 0.78, 15 },
        { 0.30, 0.55, 0.78, 20 }, { 0.20, 0.54, 0.72, 24 }, { 0.12, 0.45, 0.63, 27 } }
    -- 240 buyers a day: 10 units are an hour
    local function Is(depth, slide, usual, p8, p24, p48, hours, what)
        local cell, wait, behind = FM.FlipWait(true, depth, 240, slide, usual)
        H.same({ cell.p8, cell.p24, cell.p48, wait }, { p8, p24, p48, hours }, what)
        Near(behind, depth / 10, what .. ": its depth")
    end
    for _, row in ipairs({ { steady, false, "no slide" }, { slid, true, "after a slide" }, { slid, nil, "not known" } }) do
        local rows, slide, name = row[1], row[2], row[3] or "not known"
        if row[3] == nil then slide = nil end
        for k, edge in ipairs(edges) do
            local c = rows[k]
            Is(10 * edge, slide, 5000, c[1], c[2], c[3], math.max(c[4], edge), name .. ", " .. edge .. "h: the band's edge")
            c = rows[math.min(k + 1, 7)]
            Is(10 * edge + 1, slide, 5000, c[1], c[2], c[3], math.max(c[4], edge + 1), name .. ", one unit over " .. edge .. "h: the next band")
        end
        Is(0, slide, 5000, rows[1][1], rows[1][2], rows[1][3], rows[1][4], name .. ", nothing before yours")
    end
    -- over 1g the dear cell where it promises less within 48h, else the depth's; exactly 1g is not dear
    Is(90, true, 10001, 0.20, 0.34, 0.57, 41, "dear after a slide, 9h")
    Is(240, true, 10001, 0.20, 0.34, 0.57, 41, "dear after a slide, 24h")
    Is(10, false, 10001, 0.48, 0.62, 0.81, 11, "dear without a slide, 1h")
    Is(90, false, 10001, 0.44, 0.70, 0.81, 11, "dear without a slide, 9h: no less, the depth's")
    Is(240, false, 10001, 0.17, 0.50, 0.69, 24, "dear without a slide, 24h: the depth's promises less")
    Is(90, true, 10000, 0.30, 0.55, 0.78, 20, "a usual price of 1g is not dear")
    -- a slide: the day before under 95% of usual, or not known
    H.same({ FM.FlipSlid({ med24 = 9499 }, 10000), FM.FlipSlid({ med24 = 9500 }, 10000), FM.FlipSlid({}, 10000) }, { true, false, true },
        "FM.FlipSlid")
end)

H.test("flip depth: a clean Dip as it is planned: two batches, 494 of others are 5.05 hours of buyers, so 6h (FRV-831, FRV-853)", function()
    local w = Setup()
    local pick, row = w.Pick(), w.Row()
    H.same({ pick and pick.flipKind, pick and pick.amount, pick and pick.mainTop, pick and pick.listAt }, { "dip", 94, 536, 658 },
        "buy 94 up to 5s 36c, list at 6s 58c, not " .. tostring(w.FM.trade.pickWhy and w.FM.trade.pickWhy[KEY]))
    H.same({ pick.dip.depth, pick.waitHours, pick.chance }, { 494, 6, 0.97 }, "494 under it: the cell of 4 to 6 hours, no slide")
    H.same({ pick.dip.slid, pick.dip.usual }, { false, USUAL }, "what keeps a new count in its column")
    H.eq(LineOf(pick, "List at"), "6s 58c  once the price is back, estimated 6h", "List at")
    H.eq(LineOf(pick, "Price back"), "within 8h about 62%, a day 88%, 2 days 97% (measured on the author's realm); 494 of others "
        .. "under it (about 5h of buyers)", "Price back")
    H.eq(Plain(pick.steps[2]), "wait until the price is 6s 58c (estimated 6h, 88% within a day; 494 of others under it)", "its wait step")
    H.same(Notes(pick, "The buy is "), { "The buy is 94, two batches: a short wait and no slide before it. Under your price stay 494 of others: "
        .. "about 5h of buyers" }, "where its amount comes from, and its room")
    Near(pick.brings, pick.expected * 8 / 14, "what it brings counts those hours")
    -- one Confidence: the chance that the price comes back x that of its listing then (FRV-854, FRV-1022)
    Near(pick.conf, 0.97 * pick.listConf, "its Confidence")
    Near(pick.score, pick.brings * pick.conf, "the score")
    H.eq(#Notes(pick, "%: 97% that the price comes back, then "), 1, "the tooltip names both parts")
    H.same({ row.units, row.batches, row.depth, row.hours, row.p24 }, { 94, 2, 494, 6, 0.88 }, "the Flip tab's row says the same")
end)

H.test("flip depth: the AH search that confirms the Dip counts 794 under it: the next cell, less confidence (FRV-831)", function()
    local w = Setup()
    local pick = w.Pick()
    local planned, listing = pick.expected, pick.listConf
    local all, worst = pick.profitAll, pick.worst
    -- (a judged pick's tables are shared with its copies in a plan being made: a count sets new ones)
    local shared, sharedPlan, lines = pick.dip.plan, w.FM.FrozenCopy(pick.dip.plan), w.FM.FrozenCopy(pick.reasons)
    local shown = pick.reasons
    w.Search(PLANNED)
    H.same({ pick.liveState, pick.dip.depth }, { "confirmed", 494 }, "confirmed as planned")
    Near(pick.conf, 0.97 * listing, "its Confidence as planned")
    Near(pick.expected, planned, "and its whole profit")
    H.same(Notes(pick, "when it was planned"), {}, "no note")
    w.Search(AT_THE_AH)
    H.same({ w.Pick() == pick, pick.liveState, pick.gone }, { true, "confirmed", nil }, "the same pick, confirmed again")
    H.same({ pick.dip.depth, pick.waitHours, pick.chance }, { 794, 11, 0.81 }, "794 under it, 8.1h: the cell of 8 to 12 hours")
    H.same({ pick.amount, pick.dip.slid, pick.dip.usual }, { 94, false, USUAL }, "its amount and its column stay")
    H.same(shared, sharedPlan, "the numbers it shared are as they were")
    for i, line in ipairs(lines) do
        if line.dip then H.same(shown[i], line, "and its lines") end
    end
    H.eq(LineOf(pick, "List at"), "6s 58c  once the price is back, estimated 11h", "List at")
    H.eq(LineOf(pick, "Price back"), "within 8h about 44%, a day 70%, 2 days 81% (measured on the author's realm); 794 of others "
        .. "under it (about 8h of buyers)", "Price back")
    H.eq(Plain(pick.steps[2]), "wait until the price is 6s 58c (estimated 11h, 70% within a day; 794 of others under it)", "its wait step")
    H.same(Notes(pick, "The buy is "), { "The buy is 94, two batches: a short wait and no slide before it. Under your price stay 794 of others: "
        .. "about 8h of buyers" }, "its room")
    -- 81% of the profit once it is back and 19% of the worst case, where the plan had 97% and 3%
    local back = (all - 0.03 * worst) / 0.97
    Near(pick.expected, 0.81 * back + 0.19 * worst, "its Expected by that cell's chance")
    Near(pick.conf, 0.81 * listing, "the Confidence by that chance")
    H.eq(#Notes(pick, "%: 81% that the price comes back, then "), 1, "and its line")
    Near(pick.score, pick.expected * 8 / 19 * pick.conf, "the score counts 11h")
    Near(w.FM.trade.pickExpected, pick.expected, "the plan's sum follows")
    local at = os.date("%H:%M", w.env.clock)
    local note, color = Notes(pick, "when it was planned")
    H.same(note, { "The AH search at " .. at .. " shows 794 of others under your price, 494 when it was planned: the price comes back later." }, "why")
    H.eq(color, "|cFFFF9933", "in orange")
    H.eq(#Notes(pick, "Confirmed by the AH search at " .. at), 1, "its buy is still there")
    -- the Flip tab judged the same search: two batches would leave more than 8 hours, so it buys one now
    local row = w.Row()
    H.same({ row.kind, row.units, row.depth, row.hours, row.p8, row.p24, row.p48 }, { "dip", 47, 841, 11, 0.44, 0.70, 0.81 }, "the Flip tab's row")
    -- the next plan counts it from the start: 33c per item are too few for the minimum of 10%
    w.Pass()
    H.eq(w.Pick(), nil, "no pick of a new plan")
    H.eq(Plain(w.FM.trade.pickWhy[KEY]):find("^expected 33c per item") ~= nil, true, "the reason: " .. tostring(w.FM.trade.pickWhy[KEY]))
    -- with a lower minimum it is one: its numbers are the planned ones, nothing to warn of
    w.FM.GetSettings().tableProfitPct = 2
    w.Pass()
    local again = w.Pick()
    H.same({ again.amount, again.dip.depth, again.waitHours, again.chance, #Notes(again, "when it was planned") }, { 47, 841, 11, 0.81, 0 },
        "planned again, one batch")
    H.same(Notes(again, "The buy is "), { "The buy is 47, one batch: 6% of the buyers of 8h (2,350 a day). Under your price stay 841 of others: "
        .. "about 9h of buyers" }, "its size line names the rule")
    local profit = again.expected
    -- the listings above his gone again: the hours and chances are back, his profit as planned, not more
    w.Search(PLANNED)
    H.same({ again.amount, again.dip.depth, again.waitHours, again.chance }, { 47, 541, 6, 0.97 }, "541 now")
    Near(again.conf, 0.97 * again.listConf, "and its Confidence")
    Near(again.expected, profit, "a smaller depth raises no profit before the next plan")
    H.same({ pick.dip.depth, w.Pick() == again }, { 794, true }, "a pick of the plan before is not touched")
end)

H.test("flip depth: behind more than 24 hours of buyers the pick says it is no Dip any more (FRV-831)", function()
    local w = Setup()
    local pick = w.Pick()
    -- 888 and 2100 more, less his 94: 2894 units are 30 hours of 2350 buyers a day
    w.Search(Deeper(AT_THE_AH, 2100))
    H.eq(pick.dip.depth, 2894, "counted")
    H.same({ pick.liveState, pick.conf, pick.expected, pick.score }, { "confirmed", 0, 0, 0 }, "its buy is there, nothing expected of it")
    local at = os.date("%H:%M", w.env.clock)
    local note, color = Notes(pick, "No longer a Dip")
    H.same(note, { "No longer a Dip: 30h of buyers under the target (2,894 units of others, the AH search at " .. at
        .. "). A Dip waits behind 24h at most: behind more, it lost." }, "the tooltip says so")
    H.eq(color, "|cFFFF9933", "in orange")
    H.eq(pick.steps[2], "wait until the price is " .. w.FM.FormatMoney(658) .. " (|cFFFF9933no longer a Dip: 30h of buyers under it|r)",
        "its step too, in orange")
    H.eq(w.Row(), nil, "the Flip tab has no such Dip")
    H.eq(w.FM.trade.pickExpected, 0, "the plan expects nothing of it")
    -- a little over the 24 hours is not "24h": 2351 units
    w.Search(Deeper(AT_THE_AH, 1557))
    H.eq(#Notes(pick, "No longer a Dip: 25h of buyers"), 1, "24.01 hours: 25h")
    -- and back under them: a Dip again, its note gone
    w.Search(AT_THE_AH)
    H.same({ pick.dip.depth, pick.waitHours, #Notes(pick, "No longer a Dip"), #Notes(pick, "when it was planned") }, { 794, 11, 0, 1 }, "794 again")
    H.eq(pick.conf > 0 and pick.expected > 0, true, "and it expects something again")
    -- a new plan has no such pick
    w.Search(Deeper(AT_THE_AH, 2100))
    w.Pass()
    H.eq(w.Pick(), nil, "the next plan has none")
end)

H.test("flip depth: a frozen Dip keeps its buy and shows the new numbers, after a new plan and a /reload too (FRV-831)", function()
    for _, accept in ipairs({ false, true }) do
        local what = accept and "accepted" or "frozen"
        local w = Setup()
        local FM = w.FM
        w.Search(PLANNED)
        H.same({ FM.FreezePick(KEY, accept) }, { true }, what)
        w.Search(AT_THE_AH)
        local function Check(pick, where)
            where = what .. ", " .. where
            H.eq(pick ~= nil and pick.frozen, true, where .. ": still in the plan")
            H.same({ pick.amount, pick.mainTop, pick.listAt }, { 94, 536, 658 }, where .. ": its buy as frozen")
            H.same({ pick.dip.depth, pick.waitHours, pick.chance }, { 794, 11, 0.81 }, where .. ": 794 under it")
            H.eq(LineOf(pick, "Price back"):find("794 of others under it (about 8h of buyers)", 1, true) ~= nil, true, where .. ": its Price back line")
            H.eq(#Notes(pick, "The buy is 94, two batches: a short wait and no slide before it."), 1, where .. ": its size line")
            Near(pick.conf, 0.81 * pick.listConf, where .. ": less Confidence")
            H.eq(#Notes(pick, "when it was planned"), 1, where .. ": why, once")
        end
        Check(w.Pick(), "in place")
        local expected = w.Pick().expected
        w.Pass()
        Check(w.Pick(), "in a new plan")
        Near(w.Pick().expected, expected, what .. ": the same Expected")
        -- the answers are gone after a /reload; the frozen pick keeps what they said
        local again = Setup(w.env.ForeverMarketDB)
        H.eq(next(again.FM.live or {}), nil, "no search yet")
        Check(again.Pick(), "after a /reload")
        again.Search(Deeper(AT_THE_AH, 2100))
        H.eq(again.Pick().frozen, true, what .. ": past 24 hours it stays")
        H.eq(#Notes(again.Pick(), "No longer a Dip: 30h of buyers"), 1, what .. ": and says so")
        -- a search before the session's first plan counts for it
        local early = Setup(again.env.ForeverMarketDB, function(x) x.Search(Deeper(AT_THE_AH, 100)) end)
        H.eq(early.Pick().dip.depth, 894, what .. ": counted by the first plan")
    end
end)

H.test("flip depth: what he bought of it since is no unit of others he waits for less (FRV-831)", function()
    local w = Setup()
    local pick = w.Pick()
    -- 30 of his 94 bought: 27 left at 5s 35c, all still his to buy, and 37 of those at 5s 36c
    w.env.bought, w.env.boughtAt = 30, w.env.clock + 1
    local left = {}
    for i, level in ipairs(AT_THE_AH) do left[i] = i == 1 and { 535, 27 } or level end
    w.Search(left)
    H.same({ pick.liveState, pick.dip.depth }, { "confirmed", 794 }, "794 of others all the same")
    -- all 94: the 103 left at 5s 36c are others'
    w.env.bought = 94
    table.remove(left, 1)
    left[1] = { 536, 103 }
    w.Search(left)
    H.same({ pick.liveState, pick.dip.depth }, { "confirmed", 794 }, "and once he has them all")
end)

H.test("flip depth: a partial answer that ends under the price adds units, it never takes any away (FRV-625, FRV-831)", function()
    local w = Setup()
    local pick = w.Pick()
    local rows = {}
    for i = 1, 5 do rows[i] = AT_THE_AH[i] end
    local count = w.FM.FlipPartial
    local ladder, upTo = rows, 539
    w.FM.FlipPartial = function(key) return key == KEY and { t = w.env.clock, ladder = ladder, upTo = upTo } or nil end
    w.FM.FlipSearched(KEY)
    H.same({ pick.liveState, pick.dip.depth }, { "confirmed", 494 }, "321 units up to 5s 39c: at least those, the plan's 494 stay")
    ladder, upTo = Deeper(AT_THE_AH, 100), 630
    table.remove(ladder) -- (it ends at 6s 30c)
    w.FM.FlipSearched(KEY)
    H.eq(pick.dip.depth, 894, "988 up to 6s 30c less his 94: more than known")
    ladder, upTo = PLANNED, 665
    w.FM.FlipSearched(KEY)
    H.eq(pick.dip.depth, 494, "one that reaches the price tells them all")
    w.FM.FlipPartial = count
end)

H.test("flip depth: a Dip with the number he set stays past 24 hours of buyers, a new plan of it says so too (FRV-188, FRV-831)", function()
    local w = Setup()
    w.FM.SetPickAmount(KEY, 40)
    w.env.FlushTimers()
    H.same({ w.Pick().amount, w.Pick().amountSet, w.Pick().dip.depth }, { 40, true, 548 }, "his 40: 7 more are others'")
    w.Search(Deeper(AT_THE_AH, 2100))
    H.same({ w.Pick().dip.depth, #Notes(w.Pick(), "No longer a Dip: 30h of buyers") }, { 2948, 1 }, "in place")
    w.Pass()
    local pick = w.Pick()
    H.same({ pick and pick.amount, pick and pick.dip.depth, pick and pick.conf, pick and #Notes(pick, "No longer a Dip: 30h of buyers") },
        { 40, 2948, 0, 1 }, "in a new plan, not " .. tostring(w.FM.trade.pickWhy and w.FM.trade.pickWhy[KEY]))
end)

H.test("flip depth: a Dip after a slide buys one batch and keeps the slide's chances at a new count (FRV-852, FRV-853)", function()
    -- the day before at 6s 51c: 94% of the usual 6s 93c
    local w = Setup(nil, function(x) x.FM.GetSettings().tableProfitPct = 2 end, 651)
    local pick = w.Pick()
    H.same({ pick and pick.amount, pick and pick.dip.depth, pick and pick.waitHours, pick and pick.chance }, { 47, 541, 10, 0.85 },
        "47, 5.5h of buyers after a slide, not " .. tostring(w.FM.trade.pickWhy and w.FM.trade.pickWhy[KEY]))
    H.eq(LineOf(pick, "Price back"):find("within 8h about 40%, a day 75%, 2 days 85%", 1, true), 1, "its Price back line")
    H.eq(#Notes(pick, "The buy is 47, one batch: 6% of the buyers of 8h (2,350 a day)."), 1, "its size line names the rule")
    w.Search(AT_THE_AH)
    H.same({ pick.dip.depth, pick.waitHours, pick.chance, pick.dip.slid }, { 841, 20, 0.78, true }, "8.6h: the next band of the same column")
    H.eq(LineOf(pick, "Price back"):find("within 8h about 30%, a day 55%, 2 days 78%", 1, true), 1, "and says so")
end)

H.test("flip depth: a Dip frozen by a build before the 14 cells is counted as after a slide, its amount line as it was (FRV-852)", function()
    local w = Setup()
    local pick = w.Pick()
    pick.dip.slid, pick.dip.usual = nil, nil
    for _, line in ipairs(pick.reasons) do
        if line.dip == "size" then line.batch, line.batches = nil, nil end
    end
    w.FM.SetPickDepth(pick, 494)
    H.same({ pick.chance, pick.waitHours }, { 0.85, 10 }, "5.05h after a slide")
    Near(pick.dip.usual, 658 / 0.95, "its usual price from its list price")
    H.eq(#Notes(pick, "The buy is one listing's worth: 94."), 1, "no batch known: the line as it was")
    H.eq(#Notes(pick, "when it was planned"), 0, "no more of others than planned: nothing to warn of")
end)

H.test("flip depth: a plan limit wins over the second batch, the amount line says at most (FRV-853)", function()
    -- 3g 50s of gold pay for 65 of the 94
    local w = Setup(nil, function(x)
        x.env.GetMoney = function() return 35000 end
        x.FM.GetSettings().tableInvestPct, x.FM.GetSettings().tableInvestPicks = 100, 1
    end)
    local pick = w.Pick()
    H.eq(pick ~= nil and pick.invest <= 35000 and pick.amount > 47 and pick.amount < 94, true, "a part of the second batch: "
        .. tostring(pick and pick.amount) .. ", not " .. tostring(w.FM.trade.pickWhy and w.FM.trade.pickWhy[KEY]))
    H.eq(#Notes(pick, "The buy is " .. pick.amount .. ", at most two batches: a short wait and no slide before it."), 1,
        "not " .. tostring(Notes(pick, "The buy is ")[1]))
    -- your number: 60, and 150 over the two batches; the size line names your number as for every flip
    w = Setup()
    for _, n in ipairs({ 60, 150 }) do
        w.FM.SetPickAmount(KEY, n)
        w.env.FlushTimers()
        H.eq(w.Pick().amount, n, "your " .. n)
        H.eq(#Notes(w.Pick(), "The number you set decides the buy: " .. n), 1, "its size line")
    end
    -- a kept amount over the rule's now
    w = Setup()
    for _, line in ipairs(w.Pick().reasons) do
        if line.dip == "size" then line.batches = 1 end
    end
    w.FM.SetPickDepth(w.Pick(), 494)
    H.eq(#Notes(w.Pick(), "The buy is 94, more than the rule's one batch: 47."), 1, "says so")
end)

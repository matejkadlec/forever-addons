-- ForeverFreeMarket: one parse per item and pass (FRV-566; trade/calc/ Reading, core/Store.lua).
-- Rules:
--   * a pass splits an item's records once: the first step that needs a number of them works out all of them (the
--     reference price, the last price, the usual price, the sales rates, the buyers, the flip signals), also for the plan
--   * those numbers are the ones each function gives on its own, and the rows and the plan are the same with the client's
--     strsplit and without it
--   * an item whose records change while the pass runs is read again; nothing is kept once the pass ended but the few
--     numbers the Items tab's pass needs (FRV-869)
--   * those noted numbers are what a parse of the records gives, at any moment, or none: not of another snapshot, day,
--     realm, records or Market Data, nor once the sales rate's window left a record behind; dropped once the Items pass is through
--   * an item's daily lines are read from the end: what lies before the days asked for changes nothing (FRV-869)
--   * the newest record of an item (FM.LatestRecord) is the last one of FM.DetailRecords, without splitting the others
--   * the newest record of 24 hours at a price or more (FM.SeenAt) is the one a look at each record finds

local H = require("harness")
local F = require("fixtures")
local M = require("passmarket")

local B = F.Base36

-- Counts FM.DetailRecords per item; returns a function that gives { items parsed, the most parses of one } and starts over
local function Counter(FM)
    local real, counts = FM.DetailRecords, {}
    FM.DetailRecords = function(item)
        if item and item.d then counts[item] = (counts[item] or 0) + 1 end
        return real(item)
    end
    return function()
        local items, most = 0, 0
        for _, n in pairs(counts) do items, most = items + 1, math.max(most, n) end
        counts = {}
        return items, most
    end
end

H.test("one parse: a pass parses each item's records once, a plan on the rows kept too", function()
    local FM, env = M.Load()
    -- items no row of the steps before has, which the later ones ask for: a Dip you hold, a flip of your own amount
    -- that the market's gates leave out
    FM.Owned = function(key)
        if key == "905" then return 12, 12, 12, 12 end
        return 0, 0, 0, 0
    end
    FM.R().dipWaits = { ["905@Tester"] = { k = "905", c = FM.PlayerName(), t = env.clock - 60, z = 5000, b = true } }
    FM.SaveSetPick(M.FEW, { n = 2, from = "flip", pos = 1, at = env.clock })
    local Counted = Counter(FM)
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    H.eq(#FM.trade.flips > 0 and #FM.trade.vendor > 0 and #FM.trade.learn > 0 and #FM.trade.setRows > 0, true, "every step had work")
    H.eq(FM.trade.pickWhy["905"] ~= nil, true, "the Dip you hold was judged")
    local items, most = Counted()
    local stored = 0
    for _, item in pairs(FM.R().items) do if item.d then stored = stored + 1 end end
    H.same({ items, most }, { stored, 1 }, "the first pass: every item once")
    env.clock = env.clock + 30
    FM.GetSettings().tableInvestPct = 60
    FM.RequestPass("inputs")
    M.Settle(FM, env)
    items, most = Counted()
    H.eq(items > 0 and most == 1, true, "a new plan alone: the candidates once")
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    items, most = Counted()
    H.eq(items > 0 and most == 1, true, "Refresh: once at most")
end)

H.test("one parse: the numbers of a pass are those each function gives on its own", function()
    local FM, env = M.Load()
    FM.RequestPass("inputs")
    M.Settle(FM, env)
    local now, minutes = env.clock, FM.trade.nowMinutes
    local n = 0
    for _, row in ipairs(FM.trade.crafts) do
        n = n + 1
        local records = FM.DetailRecords(FM.R().items[row.key])
        H.eq(row.sold3d, (FM.SoldPer12h(row.key, minutes, 72 * 60)), row.key .. ": C/24h over 3 days")
        H.eq(row.sold12, (FM.SoldPer12h(row.key, minutes, 12 * 60, records)), row.key .. ": over 12 hours")
        H.eq(row.usual, (FM.UsualPrice(row.key, now)), row.key .. ": its usual price")
    end
    for _, row in ipairs(FM.trade.learn) do
        H.eq(row.buyersDay, FM.Buyers(FM.DetailRecords(FM.R().items[row.key]), minutes).perDay, row.key .. ": its buyers")
    end
    for _, row in ipairs(FM.trade.flips) do
        local st = FM.FlipSignals(row.key, FM.trade.t, nil)
        H.same({ row.u72, row.u7d, row.today, row.buyers, row.sold3d }, { st.u72, st.u7d, st.today, st.buyers, nil }, row.key .. ": its signals")
        n = n + 1
    end
    H.eq(n > 3, true, "rows compared")
end)

H.test("one parse: the same rows and plan with the client's strsplit and without it", function()
    local texts = {}
    for i = 1, 2 do
        local FM, env = M.Load(nil, i == 2 and function(env) env.strsplit = nil end or nil)
        FM.RequestPass("inputs")
        M.Settle(FM, env)
        env.clock = env.clock + 40
        FM.FilterSet("picks").noVendor = true
        FM.RequestPass("inputs")
        M.Settle(FM, env)
        texts[i] = M.Text(FM, FM.trade)
    end
    H.eq(texts[1] == texts[2], true, "the same numbers")
end)

H.test("one parse: records that change while the pass runs are read again, nothing is kept after it", function()
    local FM, env = M.Load()
    FM.RequestPass("inputs")
    env.NextTimer() -- (its first slice, FRV-867)
    local minutes = FM.Dec(FM.Stamp(env.clock))
    local item = FM.R().items[M.VEST]
    local before = FM.ItemDemand(M.VEST, minutes)
    H.eq(FM.ItemDemand(M.VEST, minutes) == before, true, "in the pass: the numbers it has")
    H.eq(FM.UsualNow(M.VEST, env.clock), (FM.UsualPrice(M.VEST, env.clock)), "the usual price")
    item.d = item.d:match("^(.*);[^;]*$") -- its newest record gone
    local after = FM.ItemDemand(M.VEST, minutes)
    H.eq(after ~= before, true, "read again")
    H.eq(after.buyers.perDay, FM.Buyers(FM.DetailRecords(item), minutes).perDay, "the records it has now")
    M.Settle(FM, env)
    H.eq(FM.ItemDemand(M.VEST, minutes) ~= FM.ItemDemand(M.VEST, minutes), true, "no pass: read each time")
end)

H.test("one parse: the newest record is the last one of all, an unchanged one with the state it stands on", function()
    local FM = M.Load()
    local Counted = Counter(FM)
    local random = math.random
    math.randomseed(566)
    for round = 1, 200 do
        local list = {}
        for i = 1, random(1, 8) do
            local kind = random(1, 10)
            if kind <= 5 then
                list[i] = "r" .. B(i * 10) .. ",=," .. B(random(1, 99)) .. (random(1, 2) == 1 and ",3" or "")
            elseif kind <= 9 then
                list[i] = table.concat({ "r" .. B(i * 10), B(random(1, 999)), B(random(1, 99)), "1", "", "", "", "", "a", "1" }, ",")
            else
                list[i] = "b" .. B(i * 10) .. "," .. B(random(1, 999)) .. ",5,1"
            end
        end
        local item = { d = table.concat(list, ";") }
        FM.R().items["77"] = item
        local latest = FM.LatestRecord("77")
        local _, parsed = Counted()
        H.eq(parsed, 0, "the others are not split")
        local all = FM.DetailRecords(item)
        H.same(latest, all[#all], "round " .. round .. ": " .. item.d)
        Counted()
    end
    FM.R().items["77"] = nil
end)

H.test("one parse: the newest record of 24 hours at a price or more is the one a look at each finds", function()
    local FM = M.Load()
    local random = math.random
    math.randomseed(5660)
    local nowMinutes = FM.Dec(FM.Stamp(FM.Now()))
    local found = 0
    for round = 1, 300 do
        local list, minutes = {}, nowMinutes - random(1000, 3000)
        while minutes <= nowMinutes + 30 do
            list[#list + 1] = table.concat({ "r" .. B(minutes), random(1, 12) == 1 and "" or B(random(50, 150)), B(random(1, 9)) }, ",")
            minutes = minutes + random(1, 200)
        end
        local item = { d = table.concat(list, ";") }
        FM.R().items["77"] = item
        local day = FM.ItemDemand("77", nowMinutes).day
        for _, price in ipairs({ 40, 90, 120, 149.5, 151 }) do
            local want
            for _, f in ipairs(FM.DetailRecords(item)) do
                local t, p = FM.Dec(f[1]:sub(2)), FM.Dec(f[2])
                if t > nowMinutes - 1440 and t <= nowMinutes and p and p >= price then want = t end
            end
            if want then found = found + 1 end
            H.eq(FM.SeenAt(day, price), want, "round " .. round .. " at " .. price)
        end
    end
    H.eq(found > 300, true, "records found")
    FM.R().items["77"] = nil
end)

---------------------------------------------------------------- what the trade pass notes for the Items tab's (FRV-869)

local ITEMS_FILES = {}
for i, file in ipairs(M.FILES) do ITEMS_FILES[i] = file end
ITEMS_FILES[#ITEMS_FILES + 1] = "trade/Database.lua"
local FIELDS = { "price", "usual", "usualDays", "usualThen", "trend", "qty", "own", "sold12", "soldWide", "seen" }

-- Daily rollups of the days from..to before now (oldest first), their cheapest price following the day
local function Rollups(FM, now, from, to)
    local lines = {}
    for ago = from, to, -1 do
        local day = math.floor((now - ago * 86400 - FM.EPOCH) / 86400)
        local min = 1000 + (ago * 37) % 90
        lines[#lines + 1] = table.concat({ "D" .. B(day), B(6), B(6), B(min), B(min * 6), B(600), "0", "0", "0", B(1440) }, ",")
    end
    return table.concat(lines, ";")
end

-- The market with rollups of 40 days, after a trade pass that noted its items' numbers for the Items pass
local function Noted()
    local FM, env = M.Load(ITEMS_FILES)
    for _, item in pairs(FM.R().items) do item.r = Rollups(FM, env.clock, 40, 5) end
    FM.R().items["901"].s = "s" .. FM.Stamp(env.clock - 3600) .. ",i,5,1," .. B(990) .. ":5" -- an AH search of one of them
    FM.DatabaseStartPass = function() end
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    return FM, env
end

-- Every item's numbers for the Items tab with what is noted and by a parse of its records; how many were noted
local function Compare(FM, now, what)
    local view, noted, n = FM.FpView(FM.R().last), FM.NotedNumbers, 0
    for key in pairs(FM.R().items) do
        if noted(key, now) then n = n + 1 end
        local with = FM.DatabaseNumbers(key, now, view)
        FM.NotedNumbers = function() return nil end
        local without = FM.DatabaseNumbers(key, now, view)
        FM.NotedNumbers = noted
        for _, field in ipairs(FIELDS) do H.eq(with[field], without[field], what .. ": " .. key .. "'s " .. field) end
    end
    return n
end

H.test("noted numbers: the Items tab's numbers are those of a parse, at any moment", function()
    local FM, env = Noted()
    local start = env.clock
    local items = 0
    for _ in pairs(FM.R().items) do items = items + 1 end
    H.eq(Compare(FM, start, "at once"), items, "every item noted")
    local Counted = Counter(FM)
    for key in pairs(FM.R().items) do FM.DatabaseNumbers(key, start, FM.FpView(FM.R().last)) end
    H.eq(Counted(), 0, "no record is parsed again")
    -- the records are four hours apart, the last at the snapshot: the oldest of the 12 hours counted leaves after four
    local held = {}
    for _, minutes in ipairs({ 1, 239, 240, 241, 480, 1440, 4320, 7 * 1440 }) do
        env.clock = start + minutes * 60
        held[minutes] = Compare(FM, env.clock, minutes .. " minutes on")
    end
    H.eq(held[1], items, "a minute on: still noted")
    H.same({ held[240], held[241], held[480], held[1440] }, { 0, 0, 0, 0 }, "a record left the 12 hours: read again")
    env.clock = start - 60
    H.eq(Compare(FM, env.clock, "a minute before"), 0, "a clock set back: read again")
end)

H.test("noted numbers: none of another snapshot, realm, records or Market Data; dropped once the Items pass is through", function()
    local KEY = M.VEST
    local function Has(FM, env) return FM.NotedNumbers(KEY, env.clock) ~= nil end
    for what, change in pairs({
        ["another snapshot"] = function(FM, env) FM.R().last = { t = env.clock + 60, fp = FM.R().last.fp } end,
        ["another record"] = function(FM) local item = FM.R().items[KEY] item.d = item.d:match("^(.*);[^;]*$") end,
        ["another daily line"] = function(FM) local item = FM.R().items[KEY] item.r = item.r:match("^(.*);[^;]*$") end,
        ["the item gone"] = function(FM) FM.R().items[KEY] = nil end,
        ["the Market Data"] = function(FM) FM.pack = { t = 1, day = 1, lines = {}, covered = {}, full = 0 } end,
        ["another realm"] = function(FM) local r = FM.R() FM.R = function() return { last = r.last, items = r.items } end end,
    }) do
        local FM, env = Noted()
        H.eq(Has(FM, env), true, "(noted)")
        change(FM, env)
        H.eq(Has(FM, env), false, what)
    end
    local FM, env = Noted()
    -- a newer AH search: its price is judged by the records before it, as the item tooltip's
    FM.HomeLive("live")[KEY] = { t = env.clock + 30, ladder = { { 4000, 3 } }, qty = 3 }
    env.clock = env.clock + 60
    Compare(FM, env.clock, "after an AH search")
    -- the Items pass reads every item; the trade pass after it notes nothing, its numbers are there
    H.eq(FM.DatabaseNeeds(), true, "the Items pass is still to come")
    FM.DatabaseRefresh()
    for _ = 1, 50 do
        if not FM.DatabaseBusy() then break end
        env.FlushTimers()
    end
    H.same({ FM.DatabaseBusy(), Has(FM, env), FM.DatabaseNeeds() }, { false, false, false }, "through: dropped")
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    H.eq(Has(FM, env), false, "nobody needs them: not noted")
end)

H.test("usual price: read from the end of the daily lines, the same as from all of them", function()
    local FM, env = M.Load()
    local TC, now = FM.TradeCalc, env.clock
    local random = math.random
    math.randomseed(869)
    local function Reads(key, at)
        local lows = TC.DayLows(key, at)
        return { lows.sums, lows.counts, lows.folded, { FM.UsualPrice(key, at) } }
    end
    for round = 1, 60 do
        local lines = {}
        for ago = 60, 1, -1 do
            if random(1, 4) > 1 then -- (days without a scan have no line)
                local day = math.floor((now - ago * 86400 - FM.EPOCH) / 86400)
                local n = random(0, 9)
                local long = random(1, 5) == 1 and string.rep("9", random(1, 300)) or ""
                lines[#lines + 1] = table.concat({ "D" .. B(day), B(9), B(n), B(500), n > 0 and B(n * random(400, 900)) or "", B(600), "0", "0", "0", long }, ",")
            end
        end
        FM.R().items["77"] = { r = table.concat(lines, ";") }
        for _, at in ipairs({ now, now - 7 * 86400, now - 30 * 86400, now + 5 * 86400 }) do
            local quick, from = Reads("77", at), TC.DayOf(at) - TC.USUAL_DAYS
            -- the days asked for alone, each line in an item of its own
            local kept = {}
            for _, line in ipairs(lines) do
                local day = TC.RollupDay(FM.Dec(line:match("^D([^,]*)")))
                if day >= from and day < from + TC.USUAL_DAYS then kept[#kept + 1] = line end
            end
            FM.R().items["78"] = { r = table.concat(kept, ";") }
            H.same(quick, Reads("78", at), "round " .. round)
            local rest = TC.RollupsFrom(FM.R().items["77"].r, from)
            for _, line in ipairs(kept) do H.eq((";" .. rest .. ";"):find(";" .. line .. ";", 1, true) ~= nil, true, "no line of them left out") end
        end
    end
end)

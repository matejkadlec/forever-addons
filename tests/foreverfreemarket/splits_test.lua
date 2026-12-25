-- ForeverFreeMarket: one parse per item and pass (FRV-566; trade/Calc.lua Reading, core/Store.lua).
-- Rules:
--   * a pass splits an item's records once: the first step that needs a number of them works out all of them (the
--     reference price, the last price, the usual price, the sales rates, the buyers, the flip signals), also for the plan
--   * those numbers are the ones each function gives on its own, and the rows and the plan are the same with the client's
--     strsplit and without it
--   * an item whose records change while the pass runs is read again; nothing is kept once the pass ended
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

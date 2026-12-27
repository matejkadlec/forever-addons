-- ForeverFreeMarket's vendor log (FRV-469): scan/Vendor.lua writes R.vendor while a merchant's window is open, and the
-- Profit tab (trade/Performance.lua, trade/Basis.lua) counts it.
-- Rules:
--   * a sale is a new entry of the merchant's buyback list (the first read of a session is the base); a full list
--     drops its oldest entry for it; a buyback gives the sale's units and money back
--   * FRV-508: the list is read only while the window is open, a run of changes once, 0.3 s after its last; a read
--     with an entry not loaded yet (0 copper) is no read; one shorter than the last without a buyback never replaces
--     the base; a full list explains old entries only by keeping one of them, one it does not explain is the new base
--     with nothing counted, one that shares no entry with the last read is all new
--   * the one-time repair (R.vendorRepair = 1): each character's sale lines replayed against its buyback list as the
--     log has it (its last 12 sales within 12 hours), one second at a time; a run of 2 or more that repeats the list or
--     the second's kept lines goes, a sale at 0 copper goes, one listed line between two that went goes; any other
--     line stays, purchases too
--   * a purchase (BuyMerchantItem: quantity in units, none = one stack; PickupMerchantItem: one stack) is written for
--     the units that reach your bags, at the offer's price per unit; an offer that costs items or a currency is none
--   * Profit: a unit you bought on the AH and sold to a vendor counts as sold at the vendor's money against what it
--     cost, in both views ("Ignore non-profit purchases": no own use); a unit you bought from a vendor and sold on the
--     AH counts against the vendor's price; looted units sold to a vendor count nothing

local H = require("harness")
local F = require("fixtures")

local B = F.Base36
local NOW = 1795100000 -- epoch seconds
local HOUR = 3600
local LEATHER, SALT, RING, POTION = "4304", "4289", "9800", "13446"
local NAMES = { [LEATHER] = "Thick Leather", [SALT] = "Salt", [RING] = "Silver Ring", [POTION] = "Major Healing Potion" }
local CLASS = { [LEATHER] = { 7, 6 }, [SALT] = { 7, 11 }, [RING] = { 4, 0 }, [POTION] = { 0, 1 } }

---------------------------------------------------------------- the log

-- A character at a merchant: m.buyback = the buyback list ({ key, qty, price }, newest last), m.offers = the merchant's
-- offers by index ({ key, price, stack, extended }), m.bags = { [key] = units }. Vendor.lua loads after the merchant's
-- functions exist, as in the client
local function Merchant()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua" })
    env.clock = NOW
    env.UnitName = function() return "Ada" end
    env.UnitNameUnmodified = function() return "Ada" end
    env.UnitGUID = function() return "G-Ada" end
    FM.InitializeSavedData()
    local m = { buyback = {}, offers = {}, bags = {}, bought = {} }
    env.GetNumBuybackItems = function() return #m.buyback end
    env.GetBuybackItemInfo = function(i)
        local e = m.buyback[i]
        if not e then return nil end
        return "Item", 134400, e.price, e.qty, 1, true, false
    end
    env.GetBuybackItemLink = function(i)
        local e = m.buyback[i]
        return e and ("|cffffffff|Hitem:" .. e.key .. "::::::::60:::::|h[Item]|h|r") or nil
    end
    env.GetMerchantItemLink = function(i)
        local o = m.offers[i]
        return o and ("|cffffffff|Hitem:" .. o.key .. "::::::::60:::::|h[Item]|h|r") or nil
    end
    env.C_MerchantFrame = {
        GetItemInfo = function(i)
            local o = m.offers[i]
            if not o then return nil end
            return { name = "Item", texture = 1, price = o.price, stackCount = o.stack or 1, numAvailable = -1,
                isPurchasable = true, isUsable = true, hasExtendedCost = o.extended or false, currencyID = o.currency,
                isQuestStartItem = false }
        end,
        GetBuybackItemID = function(i) return m.buyback[i] and tonumber(m.buyback[i].key) end,
    }
    -- the server: a purchase reaches the bags when m.Deliver runs
    env.BuyMerchantItem = function(i, quantity)
        local o = m.offers[i]
        m.bought[#m.bought + 1] = { key = o.key, units = quantity or o.stack or 1 }
    end
    env.PickupMerchantItem = function(i)
        if i > 0 then
            local o = m.offers[i]
            m.bought[#m.bought + 1] = { key = o.key, units = o.stack or 1 }
        end
    end
    env.BuybackItem = function(i)
        local e = table.remove(m.buyback, i)
        m.bags[e.key] = (m.bags[e.key] or 0) + e.qty
    end
    function m.Deliver()
        for _, b in ipairs(m.bought) do m.bags[b.key] = (m.bags[b.key] or 0) + b.units end
        m.bought = {}
    end
    FM.BagIndex = function()
        local index = {}
        for key, n in pairs(m.bags) do index[tonumber(key)] = { all = n, free = n } end
        return index
    end
    local chunk = assert(loadfile("addons/ForeverFreeMarket/scan/Vendor.lua"))
    setfenv(chunk, env)
    chunk("ForeverFreeMarket", FM)
    return FM, env, m, FM.R()
end

-- A sale to the merchant: its entry joins the buyback list (12 at most, the oldest goes)
local function Sell(m, key, qty, price)
    m.buyback[#m.buyback + 1] = { key = key, qty = qty, price = price }
    if #m.buyback > 12 then table.remove(m.buyback, 1) end
end

-- The bags change: the read follows a moment later
local function Settle(env)
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FlushTimers()
end

local function Lines(FM, r)
    local out = {}
    for i, line in ipairs(r.vendor or {}) do
        local e = FM.ParseVendorLine(line)
        out[i] = { e.kind, e.key, e.qty, e.money, e.who }
    end
    return out
end

H.test("vendor: a sale is a new buyback entry; what the list held when the window opened was sold before", function()
    local FM, env, m, r = Merchant()
    Sell(m, POTION, 1, 50)
    env.FireEvent("MERCHANT_SHOW")
    H.same(Lines(FM, r), {}, "the first read is the base")
    Sell(m, LEATHER, 20, 600)
    Settle(env)
    H.same(Lines(FM, r), { { "s", LEATHER, 20, 600, "Ada" } }, "20 Thick Leather sold for 6s")
    H.eq(tonumber(r.vendor[1]:match("^(%d+),")), NOW, "at the sale's time")
    -- two sales before one read, and an item sold twice the same way: each counts
    Sell(m, SALT, 5, 25)
    Sell(m, SALT, 5, 25)
    env.FireEvent("MERCHANT_UPDATE")
    env.FlushTimers()
    H.same(Lines(FM, r), { { "s", LEATHER, 20, 600, "Ada" }, { "s", SALT, 5, 25, "Ada" }, { "s", SALT, 5, 25, "Ada" } },
        "both sales of Salt")
    -- the window closes and opens again: the list is still this session's, nothing counts twice
    env.FireEvent("MERCHANT_CLOSED")
    env.FireEvent("MERCHANT_SHOW")
    H.eq(#r.vendor, 3, "no line from opening it again")
end)

H.test("vendor: a full buyback list drops its oldest entry for each sale; each sale still counts once", function()
    local FM, env, m, r = Merchant()
    for i = 1, 12 do Sell(m, POTION, 1, 40 + i) end
    env.FireEvent("MERCHANT_SHOW")
    Sell(m, RING, 1, 300)
    Settle(env)
    Sell(m, LEATHER, 4, 120)
    Sell(m, LEATHER, 4, 120)
    Settle(env)
    H.same(Lines(FM, r), { { "s", RING, 1, 300, "Ada" }, { "s", LEATHER, 4, 120, "Ada" }, { "s", LEATHER, 4, 120, "Ada" } },
        "three sales, the list full all along")
end)

H.test("vendor: a buyback gives its sale's units and money back", function()
    local FM, env, m, r = Merchant()
    env.FireEvent("MERCHANT_SHOW")
    Sell(m, LEATHER, 20, 600)
    Sell(m, RING, 1, 300)
    Settle(env)
    -- the ring bought back (the list's second entry)
    env.BuybackItem(2)
    Settle(env)
    H.same(Lines(FM, r), { { "s", LEATHER, 20, 600, "Ada" } }, "the ring's sale is gone")
    -- of two sales of leather, one bought back: the newest line of the same size goes
    Sell(m, LEATHER, 5, 150)
    Settle(env)
    env.BuybackItem(1)
    Sell(m, SALT, 1, 5)
    Settle(env)
    H.same(Lines(FM, r), { { "s", LEATHER, 5, 150, "Ada" }, { "s", SALT, 1, 5, "Ada" } },
        "the 20 bought back, the salt sold in the same moment counts")
end)

H.test("vendor: a purchase counts the units that reach your bags, at the offer's price per unit", function()
    local FM, env, m, r = Merchant()
    m.offers = { { key = SALT, price = 50, stack = 5 }, { key = POTION, price = 100 },
        { key = RING, price = 1000, extended = true }, { key = LEATHER, price = 0, currency = 1792 } }
    env.FireEvent("MERCHANT_SHOW")
    local told = {} -- the Picks plan hears of each (FRV-626)
    FM.PickVendorBought = function(key) told[#told + 1] = key end
    -- 15 salt by the split frame (units), one stack by a click
    env.BuyMerchantItem(1, 15)
    m.Deliver()
    Settle(env)
    env.BuyMerchantItem(1)
    m.Deliver()
    Settle(env)
    H.same(Lines(FM, r), { { "b", SALT, 15, 150, "Ada" }, { "b", SALT, 5, 50, "Ada" } }, "10c a unit")
    -- picked up and dropped into the bags
    env.PickupMerchantItem(2)
    m.Deliver()
    Settle(env)
    H.same(Lines(FM, r)[3], { "b", POTION, 1, 100, "Ada" }, "one potion")
    H.same(told, { SALT, SALT, POTION }, "each purchase told")
    H.same({ FM.VendorBoughtSince(SALT, NOW - 60), FM.VendorBoughtSince(SALT, env.clock + 1), FM.VendorBoughtSince(POTION, NOW - 60) },
        { 20, 0, 1 }, "a vendor flip's progress: the units bought since")
    -- an offer for items or a currency: none
    env.BuyMerchantItem(3)
    env.BuyMerchantItem(4, 1)
    m.Deliver()
    Settle(env)
    H.eq(#r.vendor, 3, "no line for an extended cost")
    -- a purchase that never arrives (bags full): none, and it is forgotten after a few seconds
    env.BuyMerchantItem(2, 1)
    m.bought = {}
    Settle(env)
    env.clock = NOW + 10
    Settle(env)
    m.bags[POTION] = m.bags[POTION] + 1 -- looted later
    Settle(env)
    H.eq(#r.vendor, 3, "nothing arrived in time")
    -- PickupMerchantItem(0) sells the cursor's item: no purchase
    env.PickupMerchantItem(0)
    Settle(env)
    H.eq(#r.vendor, 3, "selling by drag is no purchase")
end)

H.test("vendor: quick purchases of one item, some delivered before the next is asked for, all count in one read", function()
    local FM, env, m, r = Merchant()
    m.offers = { { key = SALT, price = 50, stack = 5 } }
    env.FireEvent("MERCHANT_SHOW")
    -- a click, its stack arrives; another click, its stack arrives; then two asked for before their stacks arrive
    env.BuyMerchantItem(1)
    m.Deliver()
    env.BuyMerchantItem(1)
    m.Deliver()
    env.BuyMerchantItem(1, 15)
    env.BuyMerchantItem(1)
    m.Deliver()
    Settle(env)
    H.same(Lines(FM, r), { { "b", SALT, 5, 50, "Ada" }, { "b", SALT, 5, 50, "Ada" }, { "b", SALT, 15, 150, "Ada" },
        { "b", SALT, 5, 50, "Ada" } }, "30 salt in four purchases")
    -- the last of three asked for has not arrived yet: the two that did count, it waits
    env.BuyMerchantItem(1)
    m.Deliver()
    env.BuyMerchantItem(1)
    m.Deliver()
    env.BuyMerchantItem(1)
    Settle(env)
    H.eq(#r.vendor, 6, "two more")
    m.Deliver()
    Settle(env)
    H.eq(#r.vendor, 7, "the third when it arrives")
    -- two asked for at once, only the first arrives (gold ran out): one line, also at the next look
    env.BuyMerchantItem(1)
    env.BuyMerchantItem(1)
    table.remove(m.bought)
    m.Deliver()
    Settle(env)
    Settle(env)
    env.FireEvent("MERCHANT_UPDATE")
    env.FlushTimers()
    H.eq(#r.vendor, 8, "the one that arrived, once")
    env.clock = NOW + 10
    Settle(env)
    H.eq(#r.vendor, 8, "the other one is forgotten")
end)

-- FRV-508: on 2026-12-10 the reads around a window's close counted the same 12 sales again at the next visit
-- FRV-1212: nine units of Salt bought for a pick, in every way the merchant's window sells them, are nine in the log
H.test("vendor: nine single clicks, a stack, a split stack and Buy multiple each count in full, also when the window closes at once (FRV-1212)", function()
    local WAYS = {
        ["nine clicks"] = function(env) for _ = 1, 9 do env.BuyMerchantItem(1) end end,
        ["nine clicks, each delivered before the next"] = function(env, m) for _ = 1, 9 do env.BuyMerchantItem(1) m.Deliver() env.FireEvent("BAG_UPDATE_DELAYED") end end,
        ["a split stack"] = function(env) env.BuyMerchantItem(1, 9) end,
        ["Buy multiple, in parts"] = function(env) env.BuyMerchantItem(1, 5) env.BuyMerchantItem(1, 4) end,
        ["a stack of nine"] = function(env, m) m.offers[1] = { key = SALT, price = 405, stack = 9 } env.BuyMerchantItem(1) end,
    }
    for what, Buy in pairs(WAYS) do
        for _, close in ipairs({ "open", "closed after the bags", "closed before the bags" }) do
            local FM, env, m, r = Merchant()
            m.offers = { { key = SALT, price = 45 } }
            env.FireEvent("MERCHANT_SHOW")
            Buy(env, m)
            if close == "closed before the bags" then env.FireEvent("MERCHANT_CLOSED") end
            m.Deliver()
            env.FireEvent("BAG_UPDATE_DELAYED")
            if close == "closed after the bags" then env.FireEvent("MERCHANT_CLOSED") end
            env.FlushTimers()
            local units, copper = 0, 0
            for _, line in ipairs(Lines(FM, r)) do units, copper = units + line[3], copper + line[4] end
            H.same({ units, copper, FM.VendorBoughtSince(SALT, NOW - 60) }, { 9, 405, 9 }, what .. ", window " .. close)
        end
    end
end)

H.test("vendor: a list read short, not loaded yet or after the window closed counts no sale twice (FRV-508)", function()
    local FM, env, m, r = Merchant()
    env.FireEvent("MERCHANT_SHOW")
    for i = 1, 12 do
        Sell(m, POTION, 1, 40 + i)
        Settle(env)
    end
    H.eq(#r.vendor, 12, "12 sales")
    -- the window closes, and the list reads empty a moment later as the bags change: not read
    local full = m.buyback
    env.FireEvent("MERCHANT_CLOSED")
    m.buyback = {}
    Settle(env)
    -- the next visit: the first read sees three entries, the next one entries not loaded yet (0 copper), then all
    m.buyback = { full[1], full[2], full[3] }
    env.FireEvent("MERCHANT_SHOW")
    m.buyback = {}
    for i, e in ipairs(full) do m.buyback[i] = { key = e.key, qty = e.qty, price = i <= 6 and 0 or e.price } end
    env.FireEvent("MERCHANT_UPDATE")
    env.FlushTimers()
    m.buyback = full
    env.FireEvent("MERCHANT_UPDATE")
    env.FlushTimers()
    H.eq(#r.vendor, 12, "until 1.142 the reads of the next visit counted the 12 sales again")
    -- the next sale counts once
    Sell(m, RING, 1, 300)
    Settle(env)
    H.eq(#r.vendor, 13, "one line")
    H.same(Lines(FM, r)[13], { "s", RING, 1, 300, "Ada" }, "the ring")
end)

H.test("vendor: a full list the last read does not explain counts nothing, one with none of its entries counts all", function()
    local FM, env, m, r = Merchant()
    for i = 1, 12 do Sell(m, POTION, 1, 40 + i) end
    env.FireEvent("MERCHANT_SHOW")
    -- the six oldest entries first, six others after them: a list never loses its newest entries but by a buyback
    local base = m.buyback
    m.buyback = {}
    for i = 1, 6 do m.buyback[i] = base[i] end
    for i = 7, 12 do m.buyback[i] = { key = SALT, qty = 5, price = 20 + i } end
    Settle(env)
    H.eq(#(r.vendor or {}), 0, "until 1.142 all 12 entries counted")
    -- it is the new base: the next sale counts once
    Sell(m, RING, 1, 300)
    Settle(env)
    H.same(Lines(FM, r), { { "s", RING, 1, 300, "Ada" } }, "the ring")
    -- 13 sales between two reads (a junk seller): the list holds the last 12, none of the last read's; all 12 count
    for i = 1, 13 do Sell(m, LEATHER, 1, 30 + i) end
    Settle(env)
    H.eq(#r.vendor, 13, "12 more")
    H.same(Lines(FM, r)[2], { "s", LEATHER, 1, 32, "Ada" }, "from the second of the 13")
    H.same(Lines(FM, r)[13], { "s", LEATHER, 1, 43, "Ada" }, "to the last")
end)

-- Seconds that pass: C_Timer.After waits its time (the harness runs every queued timer at once). Returns Pass(dt)
local function Clock(env)
    local now, due = 0, {}
    env.C_Timer.After = function(delay, callback) due[#due + 1] = { at = now + delay, run = callback } end
    return function(dt)
        now = now + dt
        local k = 1
        while due[k] do
            if due[k].at <= now + 1e-9 then table.remove(due, k).run() else k = k + 1 end
        end
    end
end

-- Review round 1 of PR 206: Shapri's junk sale of 2026-12-11 02:18:06 to 02:18:07 (UTC), seven items, was read three
-- times while the list changed; the reads in the middle saw it out of order and only the last one held all seven
H.test("vendor: a junk seller's sale is read once, after the list settled; all its sales count", function()
    local FM, env, m, r = Merchant()
    local Pass = Clock(env)
    for i = 1, 12 do Sell(m, POTION, 1, 40 + i) end
    env.FireEvent("MERCHANT_SHOW")
    local base = m.buyback
    local sold = {}
    for i = 1, 7 do sold[i] = { key = LEATHER, qty = i, price = 30 * i } end
    local function List(from, entries)
        local list = {}
        for i = from, 12 do list[#list + 1] = base[i] end
        for _, e in ipairs(entries) do list[#list + 1] = e end
        return list
    end
    -- the list as the client shows it while the seven go: the sixth first, then the fifth still missing
    m.buyback = List(2, { sold[6] })
    env.FireEvent("MERCHANT_UPDATE")
    Pass(0.2)
    m.buyback = List(7, { sold[1], sold[2], sold[3], sold[4], sold[6], sold[7] })
    env.FireEvent("BAG_UPDATE_DELAYED")
    Pass(0.2)
    m.buyback = List(8, sold)
    env.FireEvent("MERCHANT_UPDATE")
    Pass(0.2)
    H.eq(#(r.vendor or {}), 0, "nothing read while it changes")
    Pass(0.2)
    local want = {}
    for i, e in ipairs(sold) do want[i] = { "s", LEATHER, e.qty, e.price, "Ada" } end
    H.same(Lines(FM, r), want, "until 1.142 the read 0.3 s after the first change took the list in the middle")
    -- a sale on its own still counts 0.3 s later
    Sell(m, RING, 1, 300)
    env.FireEvent("MERCHANT_UPDATE")
    Pass(0.3)
    H.same(Lines(FM, r)[8], { "s", RING, 1, 300, "Ada" }, "the ring")
end)

-- Sale lines as R.vendor holds them: { seconds after NOW, key, qty, money, who (Ada), kind (s) }
local function VendorLog(rows)
    local out = {}
    for i, row in ipairs(rows) do
        out[i] = table.concat({ tostring(NOW + row[1]), row[6] or "s", row[2], tostring(row[3]), tostring(row[4]),
            row[5] or "Ada" }, ",")
    end
    return out
end

-- { key, qty, money } of 2026-12-10, Elfiehu: the 12 sales of 20:25:19 to 20:26:29
local TWELVE = { { "1074", 2, 982 }, { "6300", 1, 443 }, { "16681", 1, 12769 }, { "4304", 1, 300 },
    { "10112", 1, 19071 }, { "18945", 9, 900 }, { "10285", 2, 2000 }, { "4337", 2, 1500 }, { "12037", 1, 87 },
    { "12208", 2, 300 }, { "12203", 3, 261 }, { "12205", 6, 672 } }

-- One second's lines; zero[i]: the entry not loaded yet (1 unit at 0 copper)
local function At(t, sales, who, zero)
    local rows = {}
    for i, e in ipairs(sales) do
        local unloaded = zero and zero[i]
        rows[i] = { t, e[1], unloaded and 1 or e[2], unloaded and 0 or e[3], who }
    end
    return rows
end

local function Join(...)
    local out = {}
    for _, part in ipairs({ ... }) do
        for _, row in ipairs(part) do out[#out + 1] = row end
    end
    return out
end

H.test("vendor repair: the lists counted again go once per bucket; sales, purchases and other characters stay", function()
    local FM, env, m, r = Merchant()
    H.eq(r.vendorRepair, 1, "a new bucket is marked")
    r.vendorRepair = nil
    local rows = {}
    for i, e in ipairs(TWELVE) do rows[i] = { i, e[1], e[2], e[3] } end
    -- the next visit's first read: the same 12 again in one second (20:28:03), a purchase and Bea's own sales between
    local later = { { 102, "13146", 1, 34704 }, { 110, "272016", 1, 100000 } }
    -- the list read with entries not loaded yet (0 copper) and a second later loaded (22:33:27 and 22:33:28): the last
    -- 12 sales, TWELVE's first two gone for the two later sales
    local list = {}
    for i = 3, 12 do list[#list + 1] = TWELVE[i] end
    list[11], list[12] = { "13146", 1, 34704 }, { "272016", 1, 100000 }
    local zero = { true, false, true, false, true, true, false, true, true, false, true, true }
    rows = Join(rows, At(100, TWELVE), { { 100, SALT, 20, 100, "Ada", "b" } }, At(100, TWELVE, "Bea"), later,
        At(200, list, "Ada", zero), At(201, list),
        -- an identical stack sold again in a second of its own stays; two identical stacks in one second stay
        { { 300, "4304", 1, 300 }, { 301, "2589", 1, 10 }, { 301, "2589", 1, 10 } },
        -- 13 hours later (another session, its list starts empty): the same two sales again stay
        { { 13 * HOUR, "13146", 1, 34704 }, { 13 * HOUR, "272016", 1, 100000 } })
    r.vendor = VendorLog(rows)
    local result = FM.RepairVendorSales(r)
    H.eq(r.vendorRepair, 1, "the mark")
    H.same(result, { t = NOW, lines = 36, money = 39285 + 1959 + 172564 }, "36 lines, 21g 38s 8c")
    H.same(r.vendorRepaired, result, "saved")
    local want = Join((function()
        local first = {}
        for i, e in ipairs(TWELVE) do first[i] = { i, e[1], e[2], e[3] } end
        return first
    end)(), { { 100, SALT, 20, 100, "Ada", "b" } }, At(100, TWELVE, "Bea"), later,
        { { 300, "4304", 1, 300 }, { 301, "2589", 1, 10 }, { 301, "2589", 1, 10 } },
        { { 13 * HOUR, "13146", 1, 34704 }, { 13 * HOUR, "272016", 1, 100000 } })
    H.same(r.vendor, VendorLog(want), "the log")
    env.FlushTimers()
    H.eq(env.printed[#env.printed]:find("36 sales to a vendor that were logged twice removed", 1, true) ~= nil, true,
        "the chat says what went")
    -- it runs once: a sale logged after it stays at the next load
    r.vendor[#r.vendor + 1] = VendorLog({ { 13 * HOUR + 1, "13146", 1, 34704 } })[1]
    H.eq(FM.RepairVendorSales(r), nil, "once")
    H.eq(#r.vendor, #want + 1, "the new line stays")
end)

-- 2026-12-10 20:25:19, Elfiehu: a junk seller's sale read while the list changed took entries twice in one second
H.test("vendor repair: within one second, the entries a read took twice go and the sales between them stay", function()
    local FM, env, m, r = Merchant()
    r.vendorRepair = nil
    local rows = { { 1, "15415", 1, 500 }, { 1, "15416", 1, 1000 }, { 2, "8171", 1, 500 }, { 2, "4304", 1, 300 } }
    local block = { { "4787", 1, 577 }, { "13818", 1, 13431 }, { "13817", 1, 18796 }, { "4585", 5, 2915 },
        { "15416", 1, 1000 }, { "8171", 1, 500 }, { "4304", 1, 300 }, -- the list's last three again
        { "19934", 1, 1400 }, { "4583", 2, 1624 }, { "4584", 1, 937 },
        { "4787", 1, 577 }, { "13818", 1, 13431 }, { "13817", 1, 18796 }, { "4585", 5, 2915 }, -- this second's first four
        { "1074", 2, 982 }, { "6300", 1, 443 } }
    -- a later read of the list with its newest entry between two others (Shapri, 2026-12-10 14:04:03: the sale the
    -- read before had found between two runs of the list read again)
    local again = { { "8171", 1, 500 }, { "4304", 1, 300 }, { "19934", 1, 1400 }, { "4583", 2, 1624 }, { "6300", 1, 443 },
        { "4584", 1, 937 }, { "1074", 2, 982 } }
    r.vendor = VendorLog(Join(rows, At(50, block), At(60, again)))
    local result = FM.RepairVendorSales(r)
    H.same(result, { t = NOW, lines = 14, money = 1800 + 35719 + 6186 }, "7 lines and the 7 read again")
    local keep = {}
    for _, i in ipairs({ 1, 2, 3, 4, 8, 9, 10, 15, 16 }) do keep[#keep + 1] = block[i] end
    H.same(r.vendor, VendorLog(Join(rows, At(50, keep))), "the sales of that second, each once")
end)

H.test("vendor: the log keeps a year and 10000 lines, and its lines parse", function()
    local FM, env, m, r = Merchant()
    r.vendor = {}
    for i = 1, 10000 do r.vendor[i] = string.format("%d,s,%s,1,1,Ada", NOW - 400 * 86400 + i, POTION) end
    r.vendor[10001] = string.format("%d,s,%s,1,1,Ada", NOW - 10, POTION)
    env.FireEvent("MERCHANT_SHOW")
    Sell(m, LEATHER, 1, 30)
    Settle(env)
    H.same(Lines(FM, r), { { "s", POTION, 1, 1, "Ada" }, { "s", LEATHER, 1, 30, "Ada" } }, "older than a year: gone")
    H.eq(FM.ParseVendorLine("broken"), nil, "a broken line")
    H.same(FM.ParseVendorLine("100,b,4289,5,50,Bee"), { t = 100, kind = "b", key = SALT, qty = 5, money = 50, who = "Bee" },
        "a line")
end)

---------------------------------------------------------------- Profit

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/Worth.lua", "scan/Vendor.lua",
    "scan/Characters.lua", "trade/Crafts.lua", "trade/Basis.lua", "trade/Performance.lua" }

local function Session()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local state = { bags = { ["6948"] = 1 }, gold = 100000 }
    env.clock = NOW
    env.UnitName = function() return "Ada" end
    env.UnitNameUnmodified = function() return "Ada" end
    env.UnitGUID = function() return "G-Ada" end
    env.GetMoney = function() return state.gold end
    env.C_Item = {
        GetItemMaxStackSizeByID = function(id) return CLASS[tostring(id)] and CLASS[tostring(id)][1] == 4 and 1 or 20 end,
        GetItemInfoInstant = function(id)
            local c = CLASS[tostring(id)]
            if not c then return nil end
            return id, "", "", "", 0, c[1], c[2]
        end,
    }
    FM.InitializeSavedData()
    FM.FairPrice = function() return 100 end
    FM.Deposit = function() return 0 end
    FM.BagIndex = function()
        local index = {}
        for key, n in pairs(state.bags) do index[tonumber(key)] = { all = n, free = n } end
        return index
    end
    local r = FM.R()
    for key, name in pairs(NAMES) do r.names[key] = name end
    return FM, env, state, r
end

local function Reading(FM, t, held)
    return FM.Stamp(t) .. "," .. B(1) .. "," .. B(held) .. ",hbmc4"
end

local function Round(n)
    return math.floor(n + 0.5)
end

local function Change(FM, env, own)
    return Round(FM.PerfSeries("day", env.clock, "char", own).change)
end

local function Sold(FM, env, own)
    local out = {}
    for _, p in ipairs(FM.PerfSeries("day", env.clock, "char", own).periods) do
        for _, e in ipairs(p.sold) do out[e.name] = { e.qty, Round(e.money) } end
    end
    return out
end

-- 10 Thick Leather bought on the AH for 10s, held, then sold to a vendor for 6s
local function LeatherToVendor()
    local FM, env, state, r = Session()
    local day = FM.PerfStart("day", NOW)
    r.worth.Ada = { Reading(FM, day + HOUR, 0), Reading(FM, day + 3 * HOUR, 1000), Reading(FM, day + 5 * HOUR, 0) }
    r.buys = { string.format("%d,%s,10,1000,Ada", day + 2 * HOUR, LEATHER) }
    env.clock = day + 6 * HOUR
    return FM, env, state, r, day
end

H.test("vendor profit: an AH purchase sold to a vendor counts at the vendor's money against its cost, in both views", function()
    local FM, env, _, r, day = LeatherToVendor()
    -- without the vendor log: a loss of what it cost, or (checked) own use
    H.eq(Change(FM, env, false), -1000, "before FRV-469 unchecked: the 10s gone")
    H.eq(#FM.OwnUse(r, env.clock, {}).list, 1, "before FRV-469 checked: own use")
    r.vendor = { string.format("%d,s,%s,10,600,Ada", day + 4 * HOUR, LEATHER) }
    H.eq(Change(FM, env, false), 600 - 1000, "unchecked: 6s for what cost 10s")
    H.eq(Change(FM, env, true), 600 - 1000, "checked: the same, sold to a vendor is no own use")
    H.same(Sold(FM, env, true)["Thick Leather (vendor)"], { 10, 600 }, "in Sold as a vendor sale")
    local p = FM.PerfSeries("day", env.clock, "char", true).periods
    local under = p[#p].losses.under
    H.same({ under[1] and under[1].name, under[1] and Round(under[1].money) }, { "Thick Leather (vendor)", 400 },
        "sold under what it cost")
    H.eq(#FM.OwnUse(r, env.clock, {}).list, 0, "no own use")
end)

H.test("vendor profit: part of a purchase sold to a vendor; the rest still held at cost", function()
    local FM, env, state, r, day = LeatherToVendor()
    r.worth.Ada[3] = Reading(FM, day + 5 * HOUR, 600)
    state.bags[LEATHER] = 6
    r.vendor = { string.format("%d,s,%s,4,240,Ada", day + 4 * HOUR, LEATHER) }
    H.eq(Change(FM, env, false), 240 - 400, "4 sold at 60c a unit, which cost 1s each")
    H.eq(Change(FM, env, true), 240 - 400, "the same checked: the 6 held are held at cost")
end)

H.test("vendor profit: a unit bought from a vendor and sold on the AH counts against the vendor's price", function()
    local FM, env, _, r = Session()
    local day = FM.PerfStart("day", NOW)
    r.worth.Ada = { Reading(FM, day + HOUR, 0), Reading(FM, day + 5 * HOUR, 0) }
    r.vendor = { string.format("%d,b,%s,5,250,Ada", day + 2 * HOUR, SALT) }
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(day + 2 * HOUR + 60), "Ada", SALT, B(5), B(100), "2", "c", "" }, ",")
    r.invoices[#r.invoices + 1] = table.concat({ FM.Stamp(day + 3 * HOUR), "Ada", "seller", NAMES[SALT], "Buyer", B(5),
        B(500), B(500), B(0), B(25), FM.Stamp(day + 4 * HOUR) }, ",")
    env.clock = day + 6 * HOUR
    for _, own in ipairs({ false, true }) do
        H.eq(Change(FM, env, own), 500 - 25 - 250, "the sale less the cut and the vendor's price: " .. tostring(own))
    end
    -- sold under the vendor's price: a loss
    r.vendor[1] = string.format("%d,b,%s,5,600,Ada", day + 2 * HOUR, SALT)
    local p = FM.PerfSeries("day", env.clock, "char", false).periods
    local under = p[#p].losses.under
    H.same({ under[1] and under[1].name, under[1] and Round(under[1].money) }, { "Salt", 600 - 475 }, "under the vendor's price")
    -- more sold than bought from the vendor: the rest has no cost, as before
    r.vendor[1] = string.format("%d,b,%s,2,100,Ada", day + 2 * HOUR, SALT)
    H.eq(Change(FM, env, false), 500 - 25 - 100, "only the 2 bought from the vendor have a cost")
end)

H.test("vendor profit: looted units sold to a vendor count nothing", function()
    local FM, env, _, r = Session()
    local day = FM.PerfStart("day", NOW)
    r.worth.Ada = { Reading(FM, day + HOUR, 0), Reading(FM, day + 5 * HOUR, 0) }
    r.vendor = { string.format("%d,s,%s,1,300,Ada", day + 2 * HOUR, RING), string.format("%d,s,%s,3,90,Ada", day + 3 * HOUR, LEATHER) }
    env.clock = day + 6 * HOUR
    H.eq(Change(FM, env, false), 0, "nothing")
    H.eq(Change(FM, env, true), 0, "nothing checked")
    H.same(Sold(FM, env, false), {}, "not in Sold")
    -- another character's vendor lines are not this one's
    local FM2, env2, _, r2, day2 = LeatherToVendor()
    r2.vendor = { string.format("%d,s,%s,10,600,Bee", day2 + 4 * HOUR, LEATHER) }
    H.eq(Change(FM2, env2, false), -1000, "Bee's sale is not Ada's")
end)

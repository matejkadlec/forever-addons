-- ForeverMarket's vendor log (FRV-469): scan/Vendor.lua writes R.vendor while a merchant's window is open, and the
-- Profit tab (trade/Performance.lua, trade/Basis.lua) counts it.
-- Rules:
--   * a sale is a new entry of the merchant's buyback list (the first read of a session is the base); a full list
--     drops its oldest entry for it; a buyback gives the sale's units and money back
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
    local FM, env = H.LoadAddon("addons/ForeverMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua" })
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
    local chunk = assert(loadfile("addons/ForeverMarket/scan/Vendor.lua"))
    setfenv(chunk, env)
    chunk("ForeverMarket", FM)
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
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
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

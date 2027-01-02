local _, FM = ...

-- What share of a listing sells and how long to list a craft, and the price and length the Sell tab starts with
local TC = FM.TradeCalc

local type = type
local ipairs = ipairs
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format

local AH_CUT, Minutes, SoldLatest = TC.AH_CUT, TC.Minutes, TC.SoldLatest

-- The share of one 8h listing that sells, for the Profit tab's Expected result, the length rule and what a batch records (for
-- Picks' Expected until 1.257: the Confidence of its price since, trade/Confidence.lua, FRV-1022; FRV-441; the flat 75% of an item's and 40% of a
-- commodity's until 1.123). Measured in FRV-371 on his own listings (15.11. to 7.12.2026: 755 item batches of 264 items,
-- 305 commodity batches of 112 items, a batch = his 8h posts of one item within 60 minutes): what a listing sells
-- depends on its load, its units and yours of the item already listed against the item's buyers of 8 hours, and on its
-- price against the item's usual price (FM.UsualPrice). Cross-validated by item the rule has 35% less squared error than
-- the flat 75% (0.1418 against 0.2191 per unit). Price class, origin (crafted, bought, held) and buyers a day alone added
-- nothing next to these; a curve for commodities over-predicted their larger lots (buyers inflated by relists), so they
-- keep a step. The Confluence page of the Picks formula (linked in trade/picks/Base.lua) has the tables
FM.SELL_SHARE = {
    ITEM = 0.90,          -- FRV-371: an item's share at no load at its usual price...
    LOAD_HALF = 2.5,      -- ...falls as 1 / (1 + load / 2.5): 80% sold up to a load of 0.25, 63% at 0.5 to 1, 53% at 2 to 3
    PRICE_POWER = 2,      -- FRV-371: times (usual / price)^2: 48% sold at 115% to 125% of usual, 20% at 150% to 200%...
    PRICE_MOST = 1.25,    -- ...and at most 1.25 under it (75% sold at 80% to 95% of usual)
    MOST = 0.95,          -- FRV-371: never more than 95% of a listing
    NO_BUYERS = 0.50,     -- FRV-371: an item whose buyers are not known (the maintainer's start, FRV-399)
    SMALL_LOT = 0.05,     -- FRV-371: a commodity's lot up to a load of 0.05...
    SMALL_LOT_SELLS = 0.90, -- ...sells 90% (92% of 2,517 units, 222 batches of 99 items)...
    COMMODITY = 0.40,     -- ...a larger one 40% (50% of 7,080 units; his 14 crafted commodity picks 18%), and one
                          -- whose buyers are not known
    HOURS = 8,            -- the load counts the buyers of one 8h listing: a day's / 3
    OWN_PRIOR = 8,        -- FRV-444 (FRV-399): an item's own miss is drawn to zero by 8 batches: sum / (n + 8)
    OWN_LEAST = 0.03,     -- FRV-444: the corrected share at least 3% (a rule's share under it is not raised)
}

-- The share of one 8h listing of n units that sells (FRV-441). listed = your units of the item already listed, perDay =
-- its buyers a day (Picks' Demand, trusted or not), price = the list price, usual = its usual price (nil: no price
-- factor; a commodity never has one), key = the item, for the correction by its own listings (FRV-444, an item only;
-- nil: the rule alone, as the share a batch records, trade/Listings.lua). Returns the share and how it came about:
-- { units (n + listed), listed, b8 (the buyers of 8h), load, over (price / usual - 1, an item with a usual price),
-- noBuyers, commodity, rule (the rule's share), own (the batches the correction read), ownDiff (what it moved) }
function FM.SellShare(n, listed, perDay, commodity, price, usual, key)
    local S = FM.SELL_SHARE
    listed = math_max(0, tonumber(listed) or 0)
    local info = { units = math_max(0, tonumber(n) or 0) + listed, listed = listed, commodity = commodity and true or false }
    local q
    if type(perDay) ~= "number" or perDay <= 0 then
        info.noBuyers = true
        q = commodity and S.COMMODITY or S.NO_BUYERS
    else
        info.b8 = perDay * S.HOURS / 24
        info.load = info.units / info.b8
        if commodity then return info.load <= S.SMALL_LOT + 1e-9 and S.SMALL_LOT_SELLS or S.COMMODITY, info end
        local factor = 1
        if type(usual) == "number" and usual > 0 and type(price) == "number" and price > 0 then
            factor = math_min(S.PRICE_MOST, (usual / price) ^ S.PRICE_POWER)
            info.over = price / usual - 1
        end
        q = math_min(S.MOST, S.ITEM / (1 + info.load / S.LOAD_HALF) * factor)
    end
    info.rule = q
    if commodity or key == nil or not FM.OwnShareCorrection then return q, info end
    -- FRV-444: the item's own listings move it by their mean miss, drawn to zero by 8 batches, within 3% and 95%
    local diff, batches = FM.OwnShareCorrection(key)
    if not diff then return q, info end
    local corrected = math_max(math_min(q, S.OWN_LEAST), math_min(S.MOST, q + diff))
    info.own, info.ownDiff = batches, corrected - q
    return corrected, info
end

-- How long a listing runs (FRV-828, measured in FRV-803 on the maintainer's posts): 2 or 8 hours, the one that brings
-- more per unit: E(L) = q(L) x m - (1 - q(L)) x d(L). q(8h) = FM.SellShare; q(2h) = the part of it that sells in the
-- first 2 hours; m = the price after the AH cut less the unit's cost; d(L) = the deposit of that length, lost when the
-- unit does not sell (FM.Deposit). 24 hours never come out: of what 24h posts sold, 83% sold within 8 hours, and each
-- further sale costs about 2.2 times the item's vendor price in lost deposits. For a craft row's Min. price and the Profit
-- tab's Expected result; Selling's Length goes by the price rule since FRV-1024 (FM.EarningLength)
FM.SELL_2H = {
    ITEM = 0.80,      -- FRV-803: 82% of an 8h item post's sales come within its first 2 hours
    COMMODITY = 0.75, -- FRV-803: 79% of a commodity's per post, 66% per unit
}

-- The share of a listing of that many hours that sells, from the share q of an 8h one: 2h the part above of it
function FM.LengthShare(q, hours, commodity)
    if hours ~= 2 then return q end
    return q * (commodity and FM.SELL_2H.COMMODITY or FM.SELL_2H.ITEM)
end

-- The length of one listing of an item: the duration index (1 = 2h, 2 = 8h) and why. o = { n = its units, price = the
-- list price, cost = what a unit cost (nil: not known, its vendor price counts), listed = your units already listed,
-- commodity, kind (the post's, "c" or "i", as FM.Deposit takes it; nil: a table's row), perDay = the item's buyers a
-- day, usual = its usual price; share, info: what FM.SellShare gives for them, where the caller has it already (FRV-830)
-- }. why = { margin (m), d8, d2 (the deposit per unit, 8h and 2h), factor (2h wins while the margin is
-- under factor x d8), share (q of 8h), vendor (the vendor price stands for the cost), same (2h costs no less than 8h: the
-- 1c least of an item of a few copper) }, or { missing = "price", "share" or "deposit" }: without one of them nothing is
-- measured, and 8h stands. As much from both: 8h
function FM.ListingLength(key, o)
    local n, price = o.n, o.price
    if type(price) ~= "number" or price <= 0 or type(n) ~= "number" or n <= 0 then return 2, { missing = "price" } end
    local q8, info = o.share, o.info
    if not q8 then q8, info = FM.SellShare(n, o.listed, o.perDay, o.commodity, price, o.usual, key) end
    if info.noBuyers and not info.own then return 2, { missing = "share" } end
    local d2 = FM.Deposit and FM.Deposit(key, n, 1, o.kind)
    local d8 = FM.Deposit and FM.Deposit(key, n, 2, o.kind)
    local cost = o.cost or FM.VendorPays and FM.VendorPays(key)
    if not (d2 and d8 and cost) then return 2, { missing = "deposit" } end
    d2, d8 = d2 / n, d8 / n
    local q2 = FM.LengthShare(q8, 2, o.commodity)
    local margin = price * (1 - AH_CUT) - cost
    -- E(2h) > E(8h), solved for the margin
    local limit = ((1 - q8) * d8 - (1 - q2) * d2) / (q8 - q2)
    return margin < limit - 1e-6 and 1 or 2,
        { margin = margin, d8 = d8, d2 = d2, factor = limit / d8, share = q8, vendor = o.cost == nil or nil, same = d2 >= d8 or nil }
end

-- Why a listing runs that long, for the tooltips (why = FM.ListingLength's): "the margin of 1s 20c is under 5.4 x the 8h
-- deposit of 40c"
function FM.LengthWhy(duration, why)
    if why.missing == "price" then return "no price to list at is known" end
    if why.missing == "share" then return "its buyers are not known yet" end
    if why.missing then return "its deposit is not known yet" end
    if duration == 1 and why.margin < 0 then return "a sale at this price loses " .. FM.FormatMoney(-why.margin) end
    if why.same then return "2h and 8h cost the same deposit" end
    if why.factor < 0.005 then
        return string_format("%d%% of a listing sells, a lost deposit is rare", math_floor(why.share * 100 + 0.5))
    end
    return string_format("the margin of %s%s is %s " .. (why.factor < 1 and "%.2f" or why.factor < 100 and "%.1f" or "%.0f")
        .. " x the 8h deposit of %s", FM.FormatMoney(why.margin), why.vendor and " over the vendor's price" or "",
        duration == 1 and "under" or "at least", why.factor, why.d8 < 0.95 and "under 1c" or FM.FormatMoney(why.d8))
end

---------------------------------------------------------------- the Sell tab (FRV-50, ui/sell/)

-- The units of an item sold per 12h (nil while not measured): the rate behind C/24h, which Cancelling reads here
function FM.SoldRate(key)
    return SoldLatest(key, Minutes(FM.Now()))
end

-- The length whose listing brings the most for its deposit, of the price rule's lines (FM.ConfidencePrices): the longest that is
-- not expected to bring less than a shorter one. Its duration index (1 = 2h, 2 = 8h, 3 = 24h), nil when none has a price
function FM.EarningLength(lines)
    for index = #FM.LISTING_LENGTHS, 1, -1 do
        local line = lines[FM.LISTING_LENGTHS[index]]
        if line.price and not line.late then return index end
    end
    return nil
end

-- Where a price of the rule comes from: "own" (your cheapest auction's), "ah" (1c under the cheapest of others), "level" (1c
-- under a dearer one), "usual" (the usual price), "median" (a commodity's median of its last days) or "rule" (a price between,
-- "Sell at least" and up)
local function SourceOf(price, ladder, own, m)
    if price == own then return "own" end
    local cheapest
    for _, level in ipairs(ladder or {}) do
        if not cheapest or level[1] < cheapest then cheapest = level[1] end
    end
    if cheapest and price == cheapest - 1 then return "ah" end
    for _, level in ipairs(ladder or {}) do
        if price == level[1] - 1 then return "level" end
    end
    local usual = m.commodity and m.median or m.usual
    if usual and price == math_floor(usual + 0.5) then return m.commodity and "median" or "usual" end
    return price == cheapest and "ah" or "rule" -- (at the 1s an auction must ask nobody goes under it)
end

-- The price that stands in where the rule names none (FRV-1313): 1c under the cheapest auction of others; your own cheapest
-- ("own") while nobody is cheaper; with none of others the usual price (a commodity's median), at most the last price a
-- first part of the answer shows (m.upTo). Never under what an auction may ask. Its source as SourceOf's; nil: nothing is known
function FM.StandInPrice(key, m, own)
    local cheapest
    for _, level in ipairs(m.known or {}) do
        if not cheapest or level[1] < cheapest then cheapest = level[1] end
    end
    if own and not (cheapest and cheapest < own) then return own, "own" end
    local least = FM.MinListPrice(key)
    if cheapest then
        local price = math_max(least, cheapest - 1)
        return price, price <= cheapest and "ah" or nil
    end
    local usual = m.commodity and m.median or m.usual
    if not usual then return nil end
    if m.upTo and m.upTo < usual then return math_max(least, m.upTo), nil end
    return math_max(least, math_floor(usual + 0.5)), m.commodity and "median" or "usual"
end

-- What a unit brings more by than a sale at a price, the first that is true: "cost" (it cost you more), "vendor" (one pays
-- more) or "disenchant" (its materials bring more, an estimate); nil: none does
function FM.PriceShort(price, cost, vendor, disenchant)
    local net = price * (1 - AH_CUT)
    if cost and net < cost - 1e-6 then return "cost" end
    if vendor and net < vendor then return "vendor" end
    return disenchant and net < disenchant - 1e-6 and "disenchant" or nil
end

local SELL_LENGTH = { ["2"] = 1, ["8"] = 2, ["24"] = 3 }

-- What Selling lists units of an item at and how long (FRV-1024): the price rule (FM.ConfidencePrices, trade/Confidence.lua) with
-- what they cost you and their "Sell at least" (FM.HeldCost, as the item tooltip's). o:
--   view   { ladder, t }: the auctions of others it goes by (FM.ConfidenceMarket)
--   usual  a variant's usual price in place of the item's (false: none known); nil: the item's
--   own    your cheapest auction: nothing goes under it while no other is cheaper (FRV-912)
--   guess  a variant's price where neither a listing nor a usual price is known
--   kind   the post's, "c" or "i" (FM.Deposit)
--   listed your units of the item on the AH now (nil: the listings book's)
--   less   units of them that this listing takes the place of (a repost)
-- Returns { lines (the rule's, by hours; nil: nothing is known of its price), duration (the index of its length: the one that
-- earns its deposit, FM.EarningLength, or "Selling tab length", then set = true; 8h without a price), listAt, src (SourceOf's;
-- without lines "own", "est" = the guess, "last" = the last price seen, "floor" = "Sell at least" where that is more) }.
-- Where the rule has no price for the length, listAt and src are the stand-in's (FM.StandInPrice, FRV-1313) and
--   rule   why the rule has none: "fair", "pays" or "mark" (FM.NO_PRICE)
--   why    what is true of the stand-in: "cost", "vendor", "disenchant" (FM.PriceShort), "mark", "fair" (FM.ConfidenceRefuses),
--          else the rule's word ("pays": the lost deposits eat the gain)
-- stand = { price, whys (by hours, of each length without a price), disenchant (that is why, in every length) }; cost, disenchant,
-- mark: what a unit cost you, what disenchanting it gives and the item's mark, for the words
function FM.SellListing(key, units, o)
    local held = FM.HeldCost(key) or {}
    local pays = FM.VendorPays and FM.VendorPays(key)
    local floor = held.floor or pays and pays > 0 and pays / (1 - AH_CUT) or nil
    local market = FM.ConfidenceMarket(key, FM.Now(), o.view)
    if o.usual ~= nil then market.usual = o.usual or nil end
    local L = { duration = SELL_LENGTH[FM.GetSettings().tableSellLength], cost = held.costUnit, vendor = pays,
        disenchant = held.disenchant, mark = market.mark }
    L.set = L.duration and true or nil
    local opts = { market = market, cost = held.costUnit, floor = floor, own = o.own,
        listed = math_max(0, (o.listed or market.listed) - (o.less or 0)), deposits = FM.ListingDeposits(key, units, o.kind) }
    L.lines = FM.ConfidencePrices(key, units, opts)
    if L.lines then
        L.duration = L.duration or FM.EarningLength(L.lines) or 2
        local price, src, short
        for _, hours in ipairs(FM.LISTING_LENGTHS) do
            local line = L.lines[hours]
            if not line.price then
                if not L.stand then
                    price, src = FM.StandInPrice(key, market, o.own)
                    short = FM.PriceShort(price, held.costUnit, pays, held.disenchant)
                    L.stand = { price = price, whys = {}, disenchant = short == "disenchant" or nil }
                end
                L.stand.whys[hours] = short or FM.ConfidenceRefuses(key, price, units, hours, opts) or line.why
            end
        end
        L.listAt, L.why = FM.SellPriceFor(L, L.duration)
        L.rule = L.lines[FM.LISTING_LENGTHS[L.duration]].why
        if L.why then L.src = src else L.src = SourceOf(L.listAt, market.known, o.own, market) end
        return L
    end
    L.duration = L.duration or 2
    L.listAt, L.src = o.own or o.guess or FM.LastPrice(key), o.own and "own" or o.guess and "est" or "last"
    local least = math_max(FM.MinListPrice(key), floor and math_ceil(floor - 0.001) or 1)
    if not L.listAt then
        L.src = nil
    elseif L.listAt < least then
        L.listAt, L.src = least, L.src == "est" and "est" or "floor"
    end
    return L
end

-- The price of a listing (FM.SellListing's) for a length; where the rule has none the stand-in and why
function FM.SellPriceFor(L, duration)
    local hours = FM.LISTING_LENGTHS[duration]
    local line = L.lines and L.lines[hours]
    if not line then return L.listAt end
    if line.price then return line.price end
    return L.stand.price, L.stand.whys[hours]
end

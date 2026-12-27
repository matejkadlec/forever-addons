local _, FM = ...

-- What share of a listing sells and how long to list it, and the price and length the Sell tab starts with
local TC = FM.TradeCalc

local type = type
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_concat = table.concat

local AH_CUT, Minutes, SellPrice = TC.AH_CUT, TC.Minutes, TC.SellPrice
local SoldLatest = TC.SoldLatest
local JudgedBy = TC.JudgedBy

-- The share of one 8h listing that sells, for Picks' Expected (FRV-441; the flat 75% of an item's and 40% of a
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
    OWN_LEAST = 0.03,     -- FRV-444: the corrected share at least 3% (a rule's share under it is not raised)...
    OWN_SHOW = 2,         -- ...and the Sells line names the correction from 2 points on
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
-- further sale costs about 2.2 times the item's vendor price in lost deposits. They stay a choice by hand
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
    if why.pick then return "as its pick on the Picks tab" end -- (FM.SellLength, FRV-830)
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

-- A part of a whole in words, "4 of 5" for 0.8, "3 of 4" for 0.75; "82%" where no small numbers say it
local function PartOf(x)
    for of = 2, 6 do
        local n = math_floor(x * of + 0.5)
        if math.abs(n / of - x) < 0.005 then return string_format("%d of %d", n, of) end
    end
    return string_format("%d%%", math_floor(x * 100 + 0.5))
end

-- Why a pick's listing goes up for 2h (FRV-830): d2, d8 = the deposit of one unit for 2h and for 8h. "2h: an unsold unit
-- loses 10c in place of 40c, and 4 of 5 sales of a listing come in its first 2 hours"
function FM.ShortLengthText(d2, d8, commodity)
    local function Money(x) return x < 0.95 and "under 1c" or FM.FormatMoney(x) end
    local part = PartOf(FM.LengthShare(1, 2, commodity))
    return string_format("2h: an unsold unit loses %s in place of %s, and %s sales of a listing come in its first 2 hours",
        Money(d2), Money(d8), part:find("%", 1, true) and part .. " of the" or part)
end

-- The Sells line of a pick listed for 2h: "44% in 2h, 4 of 5 of what 8h would sell: 55% of one listing (...)", q8 and info
-- = FM.SellShare's of the 8h listing
function FM.ShortSellsText(q8, info, commodity)
    return string_format("%d%% in 2h, %s of what 8h would sell: %s", math_floor(FM.LengthShare(q8, 2, commodity) * 100 + 0.5),
        PartOf(FM.LengthShare(1, 2, commodity)), FM.SellShareText(q8, info))
end

-- The pick tooltip's Sells line (FRV-441): "58% of one listing (22 units for 30 buyers in 8h, listed 12% over its
-- usual price)", "... (17 units and your 5 already listed for 30 buyers in 8h)"; a part that does not apply is left
-- out; "50% of one listing (its buyers are not known yet)". The item's own listings, where they moved it by 2 points
-- or more (FRV-444): "63% of one listing (22 units ..., listed 12% over its usual price; your last 7 listings of it
-- sold better than that: +5%)"
function FM.SellShareText(q, info)
    local pct = math_floor((tonumber(q) or 0) * 100 + 0.5)
    if type(info) ~= "table" then return string_format("%d%% of one listing", pct) end
    -- the correction by the item's own listings, nil under 2 points
    local own
    local diff = info.own and math_floor(math.abs(info.ownDiff or 0) * 100 + 0.5) or 0
    if diff >= FM.SELL_SHARE.OWN_SHOW then
        own = string_format("%s of it sold %s than that: %s%d%%", info.own == 1 and "your last listing"
            or string_format("your last %d listings", info.own), info.ownDiff > 0 and "better" or "worse",
            info.ownDiff > 0 and "+" or "-", diff)
    end
    if info.noBuyers then
        return string_format("%d%% of one listing (its buyers are not known yet%s)", pct, own and "; " .. own or "")
    end
    local function Count(x)
        if x > 0 and x < 1 then return "<1" end
        return FM.FormatCount(math_floor(x + 0.5))
    end
    local n = math_floor(info.units - info.listed + 1e-9)
    local b8 = math_floor(info.b8 + 0.5)
    local buyers = info.b8 < 1 and "under 1 buyer" or string_format("%s buyer%s", Count(info.b8), b8 == 1 and "" or "s")
    local parts = { string_format("%s unit%s%s for %s in 8h", Count(n), n == 1 and "" or "s",
        info.listed >= 0.5 and string_format(" and your %s already listed", Count(info.listed)) or "", buyers) }
    if info.over then
        local over = math_floor(math.abs(info.over) * 100 + 0.5)
        parts[2] = over == 0 and "listed at its usual price"
            or string_format("listed %d%% %s its usual price", over, info.over > 0 and "over" or "under")
    end
    return string_format("%d%% of one listing (%s%s)", pct, table_concat(parts, ", "), own and "; " .. own or "")
end

---------------------------------------------------------------- the Sell tab (FRV-50, ui/sell/)

-- The price to list at on the Sell tab, the table's one rule: SellPrice (1c under the cheapest auction of others,
-- never under the floor of an item that does not stack; with none listed your own price or the last seen); over the
-- item's last days half way back to them (FM.RisenListPrice, FRV-783), as a craft row's row.listAt. p = the price info of
-- a fresh search (FM.live) or of the latest snapshot (FM.FpView). Your own cheapest auction is never undercut: while no
-- other is cheaper, it is the price, also where the way back to the last days ends under it. own = your cheapest of a read
-- of your auctions newer than that search (FM.OwnCheapest, FRV-755), which p cannot have. Returns the price per unit (nil
-- without any), its source ("ah", "blend", "own", "last"), the usual price, the floor, the days the usual price comes from
-- and for "blend" why (FM.RisenText)
function FM.SellListAt(key, p, own)
    local sell, src = SellPrice(key, { Get = function() return p end })
    local usual, days, history, bought = JudgedBy(key, FM.Now())
    local floor = FM.MinListPrice(key, p)
    local why
    if sell and src ~= "own" then
        local list = FM.RisenListPrice(sell, history, floor)
        if list < sell then
            why = FM.RisenText(sell, history, bought, days, src == "last")
            sell, src = list, "blend"
        end
    end
    local mine = p and type(p.ownMin) == "number" and p.ownMin or nil
    if own and (not mine or own < mine) then mine = own end
    if mine then
        local others = p and p.ladder[1] and p.ladder[1][1] -- nil: nobody else lists it
        -- another seller at exactly your price is not cheaper (FRV-912). Their price is compared, not List at, which at the
        -- 1s floor is not under it
        if not others or mine <= others or mine < sell then sell, src, why = mine, "own", nil end
    end
    return sell, src, usual, floor, days, why
end

-- The length of a listing of an item by the rule (FM.ListingLength; o without perDay: the item's buyers a day as of
-- now; nil o: no listing, 8h), the units of it sold per 12h (nil while not measured; the rate behind C/24h, which the
-- Auctions tab reads here) and why that length
function FM.SellDuration(key, o)
    local minutes = Minutes(FM.Now())
    o = o or {}
    if o.price and o.perDay == nil then o.perDay = FM.ItemDemand(key, minutes).buyers.perDay end
    local duration, why = FM.ListingLength(key, o)
    return duration, SoldLatest(key, minutes), why
end

-- The hours the Picks tab lists an item for (FRV-830): those of the pick shown that lists it now, nil without one: a wait
-- and a Dip list later, a recipe to level for lists nothing, a hidden or completed pick is over
function FM.PickHours(key)
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or {}) do
        if p.key == key and p.listAt and p.kind ~= "level" and not (p.wait or p.flipKind == "dip" or p.hiddenNow or p.done)
            and not (FM.PickDone and FM.PickDone(p)) then
            return p.listHours
        end
    end
    return nil
end

-- The length the Sell tab starts an item's post with (FRV-599): Settings > Marketplace > "Selling tab length", on Automatic
-- the one of its pick on the Picks tab (FRV-830: its Expected and the plan's deposits count on it), without a pick
-- the rule above for o, the row's listing (FRV-828). Only the Sell tab reads it: the plan, Min. price and Expected do not
-- follow the setting. The same three values; no why where the setting chose, { pick = its hours } where the pick did
local SELL_LENGTH = { ["2"] = 1, ["8"] = 2, ["24"] = 3 }
function FM.SellLength(key, o)
    local duration, rate, why = FM.SellDuration(key, o)
    local set = SELL_LENGTH[FM.GetSettings().tableSellLength]
    if set then return set, rate end
    local hours = FM.PickHours(key)
    if hours == 2 or hours == 8 then return hours == 2 and 1 or 2, rate, { pick = hours } end
    return duration, rate, why
end

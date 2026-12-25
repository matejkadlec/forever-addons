local _, FM = ...

-- A herb seed's worth (FRV-528; the rule's insides were decided in FRV-517): sell it, plant it or combine it, from your
-- own results in the seed log (scan/SeedLog.lua, FRV-526), a guess until then. One shared function, FM.SeedWorth, read
-- by the item tooltip (FM.SeedLines, ui/Tooltip.lua) and by Farm's herb node rows (a seed a node gave at its Best).
--   * Sell: the higher of what the AH brings after its 5% cut (others' cheapest less 1c) and what a vendor pays
--   * Plant: the herbs one plant gives, each at its Sell: (GUESS_WEIGHT x guess + the value of your plants' results)
--     / (GUESS_WEIGHT + your plants), the guess being one herb of the tier's band (the guides' bands, each herb counted
--     equally) and a plant that gave nothing counting as nothing. In a Greenhouse someone placed that value; with your
--     own less a Greenhouse's price on the AH
--   * Combine 2 (one cast of two seeds; not for Scarce, the server bars it): from MEASURED_FROM casts of the tier in the
--     log the average value of what came out (each seed at its Sell, Ruined Herb Seeds at the vendor's 1c) less two
--     seeds' Sell, "few results" under SURE_FROM casts; with fewer the break-even instead: the share of casts that
--     must give the next tier's seed, 2 x Sell(tier) / Sell(next tier), which needs no odds at all
--   * Best: the highest of Sell, Plant in a placed Greenhouse and half of what a measured combine gives (a seed's
--     share of a cast); the first of a tie in that order

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local math_floor = math.floor
local math_min = math.min
local math_max = math.max
local string_format = string.format

local AH_CUT = 0.05
local GUESS_WEIGHT = 5      -- the guess weighs like 5 plants of your own
local MEASURED_FROM = 10    -- a combine's verdict from 10 logged casts of its tier ...
local SURE_FROM = 30        -- ... "few results" under 30
local RUINED_VALUE = 1      -- copper: what a vendor pays for Ruined Herb Seeds
local GREENHOUSE = "279964" -- the Greenhouse, a camp feature of Herbalism (140)
local CACHE_AGE = 10        -- seconds the tooltip's lines of a seed stay cached

-- The guides' bands: the herbs a tier's plant grows (together the 27 herbs the client lets grow)
local BANDS = {
    { 2447, 765, 2449 },                                     -- Commonplace: Peacebloom, Silverleaf, Earthroot
    { 785, 2450, 3820, 2453, 3355, 3369, 3356 },             -- Uncommon: Mageroyal to Kingsblood
    { 3357, 3818, 3358, 3819 },                              -- Unusual: Liferoot, Fadeleaf, Khadgar's Whisker, Wintersbite
    { 3821, 4625, 8831, 8836, 8838, 8839, 8845, 8846, 13464, 13463, 13465, 13466, 13467 }, -- Scarce: Goldthorn to Icecap
}
local TIER_NAMES = { "Commonplace", "Uncommon", "Unusual", "Scarce" }

local tierOf = {}
for tier, key in ipairs(FM.SEED_ITEMS) do tierOf[key] = tier end

-- The tier of a herb seed's item key (1 Commonplace to 4 Scarce), nil for any other item
function FM.SeedTier(key)
    return key and tierOf[tostring(key)] or nil
end

-- The herbs of a tier's band, as item keys
function FM.SeedBand(tier)
    local out = {}
    for i, id in ipairs(BANDS[tier] or {}) do out[i] = tostring(id) end
    return out
end

-- What items are worth, each unit at sellOf(key) (nil: nothing), Ruined Herb Seeds at the vendor's 1c
local function ItemsValue(items, sellOf)
    local value = 0
    for key, units in pairs(type(items) == "table" and items or {}) do
        local unit = key == FM.SEED_RUINED and RUINED_VALUE or sellOf(key)
        if type(unit) == "number" and unit > 0 then value = value + units * unit end
    end
    return value
end

-- A seed's worth (FRV-528, point 1): tier 1 to 4; sellOf(key) = what selling one unit brings (nil without a price);
-- plants, combines = FM.SeedResults of the tier (nil: none); greenhouse = a Greenhouse's AH price (nil unknown). Returns
-- { tier, sell, guess (one herb of the band, nil without a priced herb), plant (nil without a guess and plants),
--   plants, nothing (plants that gave nothing), greenhouse, own (plant less greenhouse),
--   combine = nil for Scarce, else { casts, next (the next tier's seed), out (the average value a cast gave), value (out
--   less two seeds' Sell), few, measured, breakEven (the share of casts that must give the next tier), cannot },
--   best ("sell", "plant" or "combine"), bestValue, second (the next best of the others, nil without one) }
function FM.SeedWorth(tier, sellOf, plants, combines, greenhouse)
    local w = { tier = tier, plants = plants and plants.n or 0, nothing = plants and plants.nothing or 0,
        greenhouse = greenhouse }
    local sell = sellOf(FM.SEED_ITEMS[tier])
    w.sell = (type(sell) == "number" and sell > 0) and sell or nil
    -- the guess: one herb of the band, each herb counted equally (the herbs without a price left out)
    local sum, priced = 0, 0
    for _, key in ipairs(FM.SeedBand(tier)) do
        local unit = sellOf(key)
        if type(unit) == "number" and unit > 0 then
            sum, priced = sum + unit, priced + 1
        end
    end
    w.guess = priced > 0 and sum / priced or nil
    local results = plants and ItemsValue(plants.items, sellOf) or 0
    if w.guess then
        w.plant = (GUESS_WEIGHT * w.guess + results) / (GUESS_WEIGHT + w.plants)
    elseif w.plants > 0 then
        w.plant = results / w.plants
    end
    if w.plant and type(greenhouse) == "number" and greenhouse > 0 then w.own = w.plant - greenhouse end
    -- a combine of two (not Scarce): measured from 10 casts, else the break-even share
    if FM.SEED_ITEMS[tier + 1] then
        local c = { casts = combines and combines.n or 0, next = FM.SEED_ITEMS[tier + 1] }
        if c.casts >= MEASURED_FROM then
            c.measured = true
            c.out = ItemsValue(combines.items, sellOf) / c.casts
            c.value = c.out - 2 * (w.sell or 0)
            c.few = c.casts < SURE_FROM
        else
            local nextSell = sellOf(c.next)
            if w.sell and type(nextSell) == "number" and nextSell > 0 then
                c.breakEven = 2 * w.sell / nextSell
                c.cannot = c.breakEven >= 1
            end
        end
        w.combine = c
    end
    -- the best use, and the next best of the others
    local options = { { "sell", w.sell }, { "plant", w.plant }, { "combine", w.combine and w.combine.out and w.combine.out / 2 } }
    for _, o in ipairs(options) do
        if o[2] and (not w.bestValue or o[2] > w.bestValue) then w.best, w.bestValue = o[1], o[2] end
    end
    local secondValue
    for _, o in ipairs(options) do
        if o[1] ~= w.best and o[2] and (not secondValue or o[2] > secondValue) then w.second, secondValue = o[1], o[2] end
    end
    return w
end

---------------------------------------------------------------- the item tooltip (FRV-528, point 2)

-- What selling one unit brings now: others' cheapest from the freshest ladder (FM.FreshUnitPrice, the tooltip's own
-- Auction price) less 1c after the AH's cut, or what a vendor pays when that is more; nil without either
function FM.SeedSell(key)
    local price = FM.FreshUnitPrice and FM.FreshUnitPrice(key)
    local net = (type(price) == "number" and price > 0) and math_max(price - 1, 1) * (1 - AH_CUT) or nil
    local vendor = FM.VendorPays and FM.VendorPays(key)
    if type(vendor) == "number" and vendor > 0 and (not net or vendor > net) then return vendor end
    return net
end

-- The seed log's results of a tier, read again only when the log changed (its length and newest line)
local resultsCache = { head = nil, n = -1, at = -1, of = {} }
function FM.SeedLogResults(tier, now)
    local r = FM.R()
    local lines = r and type(r.seeds) == "table" and r.seeds or {}
    now = now or FM.Now()
    local hour = math_floor(now / 3600) -- the 90 days' edge moves: read again every hour too
    if resultsCache.head ~= lines[#lines] or resultsCache.n ~= #lines or resultsCache.at ~= hour then
        resultsCache = { head = lines[#lines], n = #lines, at = hour, of = {} }
    end
    local entry = resultsCache.of[tier]
    if not entry then
        entry = { plants = FM.SeedResults(lines, FM.SEED_PLANT, tier, now),
            combines = FM.SeedResults(lines, FM.SEED_COMBINE, tier, now) }
        resultsCache.of[tier] = entry
    end
    return entry.plants, entry.combines
end

local function Money(v)
    return FM.FormatMoney(math_floor(v + 0.5))
end

local function Count(n, one, many)
    return string_format("%d %s", n, n == 1 and one or many)
end

-- A seed's name: the client's or the saved one, else the tier's English name (FM.GetName's "item:<key>" is no name)
local function SeedName(key, tier)
    local name = FM.GetName and FM.GetName(key)
    if type(name) == "string" and not FM.IsSecret(name) and name ~= "" and name ~= "item:" .. key then return name end
    return (TIER_NAMES[tier] or "?") .. " Herb Seeds"
end

local BEST_TEXT = { sell = "sell it", plant = "plant it in a Greenhouse someone placed",
    combine = "combine two in a Seed Hybridizer" }
local ELSE_TEXT = { sell = "sell", plant = "plant it", combine = "combine two" }

-- The seed section's lines of an item (FRV-528), false for an item that is no herb seed: { kind = "head", text } and
-- { kind = "line", label, text, red }. Pure on what it is given: w = FM.SeedWorth's result, nextName = the next tier's
-- seed's name
function FM.SeedWorthLines(w, nextName)
    local lines = { { kind = "head", text = "What this seed is worth" } }
    local function Line(label, text, red) lines[#lines + 1] = { kind = "line", label = label, text = text, red = red } end
    Line("Sell", w.sell and Money(w.sell) or "no price yet")
    if w.plant then
        local basis
        if w.plants == 0 then
            basis = "a guess: no plant of yours yet"
        elseif w.nothing > 0 then
            basis = string_format("your %s, %d gave nothing", Count(w.plants, "plant", "plants"), w.nothing)
        else
            basis = "your " .. Count(w.plants, "plant", "plants")
        end
        Line("Plant", string_format("about %s of herbs (%s)", Money(w.plant), basis))
        if w.own then
            Line(string_format("With your own Greenhouse (%s)", Money(w.greenhouse)),
                w.own < 0 and ("loses " .. Money(-w.own)) or ("gains " .. Money(w.own)), w.own < 0)
        end
    else
        Line("Plant", "no herb prices yet")
    end
    local c = w.combine
    if c and c.measured then
        local value = c.value or 0
        Line("Combine 2", string_format("your %s%s: %s a cast", Count(c.casts, "cast", "casts"),
            c.few and " (few results)" or "", value < 0 and ("loses " .. Money(-value)) or ("gains " .. Money(value))),
            value < 0)
    elseif c and c.cannot then
        Line("Combine 2", "cannot pay at today's prices")
    elseif c and c.breakEven then
        Line("Combine 2", string_format("pays when more than %d%% of casts give %s",
            math_min(99, math_floor(c.breakEven * 100 + 0.5)), nextName or "the next tier's seeds"))
    end
    if w.best then
        local text = BEST_TEXT[w.best]
        if w.best ~= "sell" and w.second then text = text .. ", else " .. ELSE_TEXT[w.second] end
        Line("Best", text)
    end
    return lines
end

-- The seed section of an item now (FRV-528, point 2): its live prices, the seed log's results and a Greenhouse's AH
-- price; false for an item that is no herb seed. Cached per item for CACHE_AGE seconds and until new data
local linesCache, linesVersion = {}, -1
function FM.SeedLines(key)
    local tier = FM.SeedTier(key)
    if not tier then return false end
    if linesVersion ~= FM.dataVersion then
        linesCache, linesVersion = {}, FM.dataVersion
    end
    local entry = linesCache[key]
    if entry and GetTime() - entry.at <= CACHE_AGE then return entry.lines end
    local plants, combines = FM.SeedLogResults(tier)
    local sells = {}
    local function SellOf(k)
        if sells[k] == nil then sells[k] = FM.SeedSell(k) or false end
        return sells[k] or nil
    end
    local greenhouse = FM.FreshUnitPrice and FM.FreshUnitPrice(GREENHOUSE)
    local w = FM.SeedWorth(tier, SellOf, plants, combines, greenhouse)
    local nextKey = w.combine and w.combine.next
    local lines = FM.SeedWorthLines(w, nextKey and SeedName(nextKey, tier + 1))
    linesCache[key] = { lines = lines, at = GetTime() }
    return lines
end

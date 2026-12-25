-- ForeverFreeMarket trade/Seeds.lua: a herb seed's worth (FM.SeedWorth), its lines in the item tooltip (FM.SeedWorthLines,
-- FM.SeedLines, ui/Tooltip.lua) and Farm's herb node rows valuing a seed at its Best. FRV-528.
-- Rules:
--   * Sell: the higher of what the AH brings after the 5% cut (others' cheapest less 1c) and what a vendor pays
--   * Plant: (5 x guess + the value of your plants' results) / (5 + your plants), the guess one herb of the tier's band
--     (each herb counted equally), a plant that gave nothing counting as nothing; with your own Greenhouse less its AH
--     price
--   * Combine 2 (not for Scarce): from 10 logged casts the average value of what came out (Ruined Herb Seeds at 1c)
--     less two seeds' Sell, "few results" under 30; with fewer the break-even share 2 x Sell(tier) / Sell(next tier),
--     "cannot pay" at 100% or more
--   * Best: the highest of Sell, Plant in a placed Greenhouse and half a measured combine's value out; the first of a
--     tie (Sell, Plant, Combine)
--   * the tooltip: a seed gets the lines after a blank line, an item that is no seed none

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/FarmLog.lua", "scan/GatherLog.lua",
    "scan/SeedLog.lua", "trade/Seeds.lua" }

local COMMONPLACE, UNCOMMON, UNUSUAL, SCARCE, RUINED = "268415", "268416", "268417", "268418", "291874"
local NOW = 1797000000

local function Plain(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- The seeds at the analysis' AH prices (21c, 36c, 1s 86c, 2s 10c), each herb of a band at band[tier]
local function Prices(band)
    local p = { [COMMONPLACE] = 21, [UNCOMMON] = 36, [UNUSUAL] = 186, [SCARCE] = 210 }
    return p, band or { 64, 470, 1500, 3700 }
end

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.ForeverMarketDB = { realms = {} }
    env.UnitGUID = function() return "Player-6842-00CB83C3" end
    env.clock = NOW
    FM.InitializeSavedData()
    return FM, env, FM.R()
end

-- sellOf over fixed prices: the seeds', each herb of a band at its band's price, the overrides in extra
local function SellOf(FM, band, extra)
    local p, herbs = Prices(band)
    for tier = 1, 4 do
        for _, key in ipairs(FM.SeedBand(tier)) do p[key] = herbs[tier] end
    end
    for key, v in pairs(extra or {}) do p[key] = v or nil end
    return function(key) return p[key] end
end

-- The lines as plain text: "head" and "Label: text" with " (red)" after a red one
local function Texts(lines)
    if not lines then return false end
    local out = {}
    for _, line in ipairs(lines) do
        if line.kind == "head" then
            out[#out + 1] = line.text
        else
            out[#out + 1] = Plain(line.label .. ": " .. line.text) .. (line.red and " (red)" or "")
        end
    end
    return out
end

H.test("seed worth: the guess alone is one herb of the band, each herb counted equally", function()
    local FM = Load()
    local w = FM.SeedWorth(2, SellOf(FM), nil, nil, 6900)
    H.same({ w.sell, w.guess, w.plant, w.plants, w.own }, { 36, 470, 470, 0, 470 - 6900 }, "Uncommon: 4s 70c a plant")
    -- one herb without a price is left out of the band's average
    w = FM.SeedWorth(1, SellOf(FM, nil, { ["765"] = false, ["2447"] = 40 }), nil, nil, nil)
    H.eq(w.guess, (40 + 64) / 2, "Peacebloom and Earthroot, Silverleaf unpriced")
    H.eq(w.own, nil, "no Greenhouse price: no own line")
    H.same(Texts(FM.SeedWorthLines(FM.SeedWorth(2, SellOf(FM), nil, nil, 6900), "Unusual Herb Seeds")), {
        "What this seed is worth",
        "Sell: 36c",
        "Plant: about 4s 70c of herbs (a guess: no plant of yours yet)",
        "With your own Greenhouse (69s 0c): loses 64s 30c (red)",
        "Combine 2: pays when more than 39% of casts give Unusual Herb Seeds",
        "Best: plant it in a Greenhouse someone placed, else sell" }, "the lines")
end)

H.test("seed worth: 5 plants of your own weigh as much as the guess; one that gave nothing counts as nothing", function()
    local FM = Load()
    local sellOf = SellOf(FM, nil, { ["785"] = 300, ["2450"] = 500 })
    local plants = { n = 5, nothing = 2, items = { ["785"] = 6, ["2450"] = 3 } } -- 18s + 15s from 3 plants, 2 nothing
    local w = FM.SeedWorth(2, sellOf, plants, nil, nil)
    local guess = (300 + 500 + 5 * 470) / 7
    H.eq(w.guess, guess, "the band's average")
    H.eq(w.plant, (5 * guess + 3300) / 10, "(5 x guess + 33s) / 10")
    H.same({ w.plants, w.nothing }, { 5, 2 }, "the counts")
    local lines = Texts(FM.SeedWorthLines(w, "Unusual Herb Seeds"))
    H.eq(lines[3], "Plant: about " .. Plain(FM.FormatMoney(math.floor(w.plant + 0.5))) .. " of herbs (your 5 plants, 2 gave nothing)",
        "the plant line names your plants")
    -- no herb of the band priced, the results' herb is: your plants alone
    w = FM.SeedWorth(2, function(key) return key == "2447" and 300 or (key == UNCOMMON and 36 or nil) end,
        { n = 4, nothing = 0, items = { ["2447"] = 8 } }, nil, nil)
    H.same({ w.guess, w.plant }, { nil, 600 }, "no guess: 8 x 3s over 4 plants")
    H.eq(Texts(FM.SeedWorthLines(w))[3], "Plant: about 6s 0c of herbs (your 4 plants)", "none gave nothing")
end)

H.test("seed worth: before 10 casts the break-even share; 100% or more cannot pay", function()
    local FM = Load()
    local sellOf = SellOf(FM)
    local w = FM.SeedWorth(2, sellOf, nil, { n = 9, items = { [UNUSUAL] = 9 } }, nil)
    H.eq(w.combine.measured, nil, "9 casts: not measured")
    H.eq(w.combine.breakEven, 72 / 186, "2 x 36c / 1s 86c")
    H.eq(w.combine.cannot, false, "it can pay")
    H.eq(Texts(FM.SeedWorthLines(w, "Unusual Herb Seeds"))[4],
        "Combine 2: pays when more than 39% of casts give Unusual Herb Seeds", "39%")
    w = FM.SeedWorth(1, sellOf, nil, nil, nil)
    H.same({ w.combine.cannot, w.combine.next }, { true, UNCOMMON }, "Commonplace: 117%")
    H.eq(Texts(FM.SeedWorthLines(w, "Uncommon Herb Seeds"))[4], "Combine 2: cannot pay at today's prices", "the line")
    H.eq(FM.SeedWorth(3, sellOf, nil, nil, nil).combine.cannot, true, "Unusual: 177%")
    -- the next tier without a price: no line
    w = FM.SeedWorth(2, SellOf(FM, nil, { [UNUSUAL] = false }), nil, nil, nil)
    H.eq(w.combine.breakEven, nil, "no share without the next tier's price")
    for _, text in ipairs(Texts(FM.SeedWorthLines(w))) do H.eq(text:find("Combine", 1, true), nil, "no combine line") end
end)

H.test("seed worth: from 10 casts the measured result, few results under 30", function()
    local FM = Load()
    local sellOf = SellOf(FM)
    -- 10 casts: 3 Unusual, 6 Uncommon back, 4 Ruined
    local ten = { n = 10, items = { [UNUSUAL] = 3, [UNCOMMON] = 6, [RUINED] = 4 } }
    local w = FM.SeedWorth(2, sellOf, nil, ten, nil)
    local out = (3 * 186 + 6 * 36 + 4 * 1) / 10
    H.same({ w.combine.measured, w.combine.casts, w.combine.out, w.combine.value, w.combine.few },
        { true, 10, out, out - 72, true }, "77.8c out, 5.8c gained a cast, few results")
    H.eq(Texts(FM.SeedWorthLines(w, "Unusual Herb Seeds"))[4], "Combine 2: your 10 casts (few results): gains 6c a cast",
        "the line")
    w = FM.SeedWorth(2, sellOf, nil, { n = 30, items = { [UNUSUAL] = 9, [UNCOMMON] = 18, [RUINED] = 12 } }, nil)
    H.same({ w.combine.out, w.combine.few }, { out, false }, "30 casts: sure")
    H.eq(Texts(FM.SeedWorthLines(w))[4], "Combine 2: your 30 casts: gains 6c a cast", "no few results")
    w = FM.SeedWorth(2, sellOf, nil, { n = 32, items = { [RUINED] = 20, [UNCOMMON] = 12, [UNUSUAL] = 2 } }, nil)
    H.eq(Texts(FM.SeedWorthLines(w))[4], "Combine 2: your 32 casts: loses " ..
        Plain(FM.FormatMoney(math.floor(72 - (20 + 12 * 36 + 2 * 186) / 32 + 0.5))) .. " a cast (red)", "a loss, red")
end)

H.test("seed worth: Scarce seeds cannot be combined", function()
    local FM = Load()
    local w = FM.SeedWorth(4, SellOf(FM), nil, { n = 40, items = { [RUINED] = 40 } }, 7000)
    H.eq(w.combine, nil, "no combine")
    H.same({ w.guess, w.own }, { 3700, 3700 - 7000 }, "37s a plant, loses 33s with your own Greenhouse")
    for _, text in ipairs(Texts(FM.SeedWorthLines(w))) do H.eq(text:find("Combine", 1, true), nil, "no combine line") end
end)

H.test("seed worth: Best is the highest of Sell, Plant and half a measured combine, the first of a tie", function()
    local FM = Load()
    local w = FM.SeedWorth(2, SellOf(FM), nil, nil, nil)
    H.same({ w.best, w.second }, { "plant", "sell" }, "plant, else sell")
    w = FM.SeedWorth(2, SellOf(FM, { 10, 10, 10, 10 }), nil, nil, nil)
    H.same({ w.best, w.bestValue, w.second }, { "sell", 36, "plant" }, "herbs of 10c: sell")
    H.eq(Texts(FM.SeedWorthLines(w))[#Texts(FM.SeedWorthLines(w))], "Best: sell it", "sell it")
    -- no herb price, a measured combine giving 77.8c a cast: half of it (38.9c) above the seed's 36c
    local sellOf = function(key)
        if key == UNCOMMON then return 36 elseif key == UNUSUAL then return 186 end
    end
    w = FM.SeedWorth(2, sellOf, nil, { n = 10, items = { [UNUSUAL] = 3, [UNCOMMON] = 6, [RUINED] = 4 } }, nil)
    H.same({ w.best, w.bestValue, w.second }, { "combine", 38.9, "sell" }, "combine, else sell")
    local lines = Texts(FM.SeedWorthLines(w))
    H.eq(lines[#lines], "Best: combine two in a Seed Hybridizer, else sell", "the line")
    H.eq(lines[3], "Plant: no herb prices yet", "no plant value")
    -- a measured combine under the plant: plant, else combine
    w = FM.SeedWorth(2, SellOf(FM), nil, { n = 10, items = { [UNUSUAL] = 3, [UNCOMMON] = 6, [RUINED] = 4 } }, nil)
    H.same({ w.best, w.second }, { "plant", "combine" }, "plant, else combine")
    lines = Texts(FM.SeedWorthLines(w))
    H.eq(lines[#lines], "Best: plant it in a Greenhouse someone placed, else combine two", "the line")
    -- a tie of Sell and Plant: Sell
    w = FM.SeedWorth(2, SellOf(FM, { 36, 36, 36, 36 }), nil, nil, nil)
    H.eq(w.best, "sell", "the first of a tie")
    -- a break-even combine is no value: Best does not count it
    w = FM.SeedWorth(2, SellOf(FM, { 1, 1, 1, 1 }), nil, { n = 3, items = { [UNUSUAL] = 3 } }, nil)
    H.eq(w.best, "sell", "an unmeasured combine is never Best")
    -- nothing priced at all: no Best
    w = FM.SeedWorth(2, function() return nil end, nil, nil, nil)
    H.same({ w.best, w.sell }, { nil, nil }, "no price: no Best")
    H.same(Texts(FM.SeedWorthLines(w)), { "What this seed is worth", "Sell: no price yet", "Plant: no herb prices yet" },
        "only what is known")
end)

H.test("seed worth: the tooltip's lines from the live prices and the seed log; an item that is no seed has none", function()
    local FM, env, r = Load()
    local ah = { [UNCOMMON] = 38, [UNUSUAL] = 190, ["279964"] = 6900 }
    for _, key in ipairs(FM.SeedBand(2)) do ah[key] = 496 end
    FM.FreshUnitPrice = function(key) return ah[key] end
    FM.VendorPays = function(key) return key == UNCOMMON and 25 or nil end
    r.seeds = { "p," .. (NOW - 3600) .. ",2,A,785:1", "p," .. (NOW - 7200) .. ",2,A,",
        "c," .. (NOW - 60) .. ",2,A,268417:1" }
    H.eq(FM.SeedLines("2447"), false, "Peacebloom: no seed lines")
    H.eq(FM.SeedLines("12345"), false, "any other item: none")
    H.eq(FM.SeedTier(UNCOMMON), 2, "Uncommon Herb Seeds")
    local sell = (38 - 1) * 0.95
    local herb = (496 - 1) * 0.95
    local plant = (5 * herb + herb) / 7
    H.same(Texts(FM.SeedLines(UNCOMMON)), {
        "What this seed is worth",
        "Sell: " .. Plain(FM.FormatMoney(math.floor(sell + 0.5))),
        "Plant: about " .. Plain(FM.FormatMoney(math.floor(plant + 0.5))) .. " of herbs (your 2 plants, 1 gave nothing)",
        "With your own Greenhouse (69s 0c): loses " .. Plain(FM.FormatMoney(math.floor(6900 - plant + 0.5))) .. " (red)",
        "Combine 2: pays when more than 39% of casts give Unusual Herb Seeds",
        "Best: plant it in a Greenhouse someone placed, else sell" }, "the seed's lines")
    -- a vendor that pays more than the AH brings after its cut
    FM.VendorPays = function(key) return key == UNCOMMON and 40 or nil end
    H.eq(FM.SeedSell(UNCOMMON), 40, "the vendor's 40c")
    H.eq(FM.SeedSell("99999"), nil, "no price: nil")
end)

H.test("seed worth: the item tooltip shows the lines for a seed and none for another item", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "scan/FarmLog.lua", "scan/GatherLog.lua", "scan/SeedLog.lua", "trade/Seeds.lua", "ui/Tooltip.lua" })
    env.ForeverMarketDB = { realms = {} }
    env.UnitGUID = function() return "Player-6842-00CB83C3" end
    env.clock = NOW
    FM.InitializeSavedData()
    FM.R()
    FM.FreshUnitPrice = function(key) return key == UNCOMMON and 38 or nil end
    local post
    env.Enum = env.Enum or {}
    env.Enum.TooltipDataType = { Item = 0 }
    env.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end }
    local function Tip(id)
        local t = { lines = {} }
        function t:GetItem() return "Item", "|cffffffff|Hitem:" .. id .. "::::::::20:::::|h[Item]|h|r" end
        function t:AddLine(text) self.lines[#self.lines + 1] = Plain(text) end
        function t:AddDoubleLine(a, b) self.lines[#self.lines + 1] = Plain(a .. " | " .. b) end
        function t:HookScript() end
        return t
    end
    env.GameTooltip, env.ItemRefTooltip = Tip(268416), Tip(2447)
    FM.HookTooltips()
    post(env.GameTooltip, {})
    local lines = env.GameTooltip.lines
    H.eq(lines[1], "Auction | 38c", "our Auction line")
    H.same({ lines[2], lines[3], lines[4] }, { " ", "What this seed is worth", "  Sell: 35c" },
        "a blank line, the head, then the lines")
    post(env.ItemRefTooltip, {})
    H.same(env.ItemRefTooltip.lines, {}, "Peacebloom without a price: nothing")
end)

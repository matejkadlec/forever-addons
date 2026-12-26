local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's prices (FRV-677): the shipped table by slot and quality, an offer's cost entries turned into
-- Honor and marks, the scan of a merchant on a faked client (a price seen there wins and a difference is told once, no
-- reward ignored, an entry the client hides or has not loaded leaves the offer out), and /fpg prices.

local Load, Has, SECRET = P.Load, P.Has, P.SECRET
local HONOR, WARSONG, ARATHI, ALTERAC, DARKSPEAR = 1792, 20558, 20559, 20560, 274895

-- What the Champion's Hall asked a hunter on 2026-12-15 (the maintainer's vendor records): [item] = { Honor, mark,
-- marks, copper }
local SEEN = {
    [272737] = { 9000, ALTERAC, 15 }, [272736] = { 6350, ARATHI, 10 }, [272712] = { 6000, ARATHI, 10 },
    [272735] = { 9000, WARSONG, 15 }, [272713] = { 7500, DARKSPEAR, 10 }, [272830] = { 4500, WARSONG, 10 },
    [272715] = { 7500, WARSONG, 10 }, [272734] = { 9350, ARATHI, 15 },
    [275240] = { 1200 }, [275244] = { 1500 }, [275243] = { 1500 }, [275239] = { 2250 }, [275242] = { 2650 },
    [275229] = { 2250 }, [275241] = { 2650 }, [275238] = { 2650 },
    [274445] = { 5250, nil, nil, 15000 }, [272699] = { 4500, ARATHI, 10 }, [272698] = { 4500, ARATHI, 10 },
    [274969] = { 7500, DARKSPEAR, 10 },
    [272858] = { 22500, ALTERAC, 20 }, [272849] = { 22500, ALTERAC, 20 }, [272848] = { 22500, ALTERAC, 20 },
    [272850] = { 22500, ALTERAC, 20 }, [272840] = { 22500, ALTERAC, 20 }, [272851] = { 22500, ALTERAC, 20 },
    [272846] = { 12000, DARKSPEAR, 10 }, [272859] = { 12000, DARKSPEAR, 10 }, [272856] = { 12000, DARKSPEAR, 10 },
    [272839] = { 12000, DARKSPEAR, 10 }, [272857] = { 12000, DARKSPEAR, 10 }, [272693] = { 12000, DARKSPEAR, 10 },
    [272847] = { 12000, DARKSPEAR, 10 }, [272843] = { 12000, DARKSPEAR, 10 }, [272844] = { 12000, DARKSPEAR, 10 },
    [272845] = { 12000, DARKSPEAR, 10 }, [272841] = { 12000, DARKSPEAR, 10 }, [272842] = { 12000, DARKSPEAR, 10 },
    [272838] = { 10500, DARKSPEAR, 10 }, [278158] = { 10500, DARKSPEAR, 10 }, [278157] = { 10500, DARKSPEAR, 10 },
    [278468] = { 10500, DARKSPEAR, 10 }
}

local function SeenPrice(seen)
    return { honor = seen[1], marks = seen[2] and { [seen[2]] = seen[3] }, gold = seen[4] }
end

-- A merchant on the faked client. offers: { id, gold, cost = { { "honor" or mark item, value, link = false for none } },
-- purchasable, lines = tooltip lines }
local function Merchant(env, offers)
    env.offers = offers
    env.npcGUID = "Creature-0-6842-0-11-12777-00001234"
    env.GetMerchantNumItems = function() return #env.offers end
    env.GetMerchantItemID = function(i) return env.offers[i].id end
    env.GetMerchantItemLink = function(i) return env.offers[i].link end
    env.C_MerchantFrame = { GetItemInfo = function(i)
        local offer = env.offers[i]
        return offer.info or { price = offer.gold or 0, hasExtendedCost = offer.cost ~= nil,
            isPurchasable = offer.purchasable ~= false }
    end }
    env.GetMerchantItemCostInfo = function(i) return #env.offers[i].cost end
    env.GetMerchantItemCostItem = function(i, entry)
        local what, value, link = unpack(env.offers[i].cost[entry])
        if what == "honor" then
            return 1, value, link == nil and "|cffffffff|Hcurrency:1792:0|h[Honor Points]|h|r" or link or nil,
                "Honor Points"
        end
        return 1, value, link == nil and "|cffffffff|Hitem:" .. what .. "::::|h[Mark]|h|r" or link or nil
    end
    env.C_CurrencyInfo = {
        GetCurrencyIDFromLink = function(text) return tonumber(text:match("currency:(%d+)")) end,
        GetCurrencyInfo = function(id) return id == HONOR and { name = "Honor Points", quantity = 5, maxQuantity = 9 } end
    }
    env.unloaded = {}
    env.C_Item = { IsItemDataCachedByID = function(id) return not env.unloaded[id] end }
    env.C_TooltipInfo = { GetMerchantItem = function(i)
        local lines = {}
        for n, text in ipairs(env.offers[i].lines or {}) do lines[n] = { leftText = text } end
        return { lines = lines }
    end }
end

H.test("the shipped prices by slot and quality are those seen in the Champion's Hall", function()
    local ns = Load()
    local checked = 0
    for id, seen in pairs(SEEN) do
        local price = ns.PriceOf({}, id)
        H.same({ honor = price.honor, marks = price.marks, gold = price.gold }, SeenPrice(seen), "price of " .. id)
        checked = checked + 1
    end
    H.eq(checked, 42, "every offer of the three quartermasters")
    H.eq(ns.PriceOf({}, 272774), nil, "an epic armor piece has no price of its own")
    H.eq(ns.PriceOf({}, 6948), nil, "no reward")
    -- every blue piece, accessory, weapon and seal of the data has one
    for id, item in pairs(ns.ITEMS) do
        local price = ns.PriceOf({}, id)
        H.eq(price ~= nil, not ns.BLUE_OF[id], "a price for " .. item.slot .. " " .. id)
    end
end)

H.test("cost entries become Honor and marks, never half a price", function()
    local ns = Load()
    H.same(ns.PriceFromCost(0, { { value = 4500, currency = HONOR }, { value = 10, item = WARSONG } }),
        { honor = 4500, marks = { [WARSONG] = 10 } }, "Honor and marks")
    H.same(ns.PriceFromCost(15000, { { value = 5250, currency = HONOR } }), { honor = 5250, gold = 15000 }, "with gold")
    H.eq(ns.PriceFromCost(0, { { value = 4500, currency = HONOR }, { item = WARSONG } }), nil, "no value")
    H.eq(ns.PriceFromCost(0, { { value = 4500, currency = HONOR }, { value = 5, item = 6948 } }), nil, "no mark")
    H.eq(ns.PriceFromCost(0, { { value = 75, currency = 3469 } }), nil, "another currency")
    H.eq(ns.PriceFromCost(0, {}), nil, "nothing at all")
end)

H.test("prices as text, and the reputation discount is no other price", function()
    local ns = Load()
    H.eq(ns.PriceText({ honor = 22500, marks = { [ALTERAC] = 20 } }), "22,500 Honor + 20 Alterac Valley marks", "marks")
    H.eq(ns.PriceText({ honor = 5250, gold = 15000 }), "5,250 Honor + 1g 50s", "gold")
    H.eq(ns.PriceText({ honor = 0, gold = 12345607 }), "1,234g 56s 7c", "gold alone")
    H.eq(ns.Thousands(1234567), "1,234,567", "a million")
    H.eq(ns.Thousands(999), "999", "below a thousand")
    H.eq(ns.SamePrice({ honor = 5250, gold = 15000 }, { honor = 5250, gold = 13500 }), true, "Honored")
    H.eq(ns.SamePrice({ honor = 5250, gold = 13500 }, { honor = 5250, gold = 15000 }), true, "and back")
    H.eq(ns.SamePrice({ honor = 5250, gold = 15000 }, { honor = 5250, gold = 20000 }), false, "another price")
    H.eq(ns.SamePrice({ honor = 5250, gold = 15000 }, { honor = 5250 }), false, "no gold")
    H.eq(ns.SamePrice({ honor = 1, marks = { [ARATHI] = 10 } }, { honor = 1, marks = { [WARSONG] = 10 } }), false, "mark")
end)

H.test("a visit saves each reward's price with its vendor, and nothing else", function()
    local _, env = Load()
    Merchant(env, {
        { id = 272830, cost = { { "honor", 4500 }, { WARSONG, 10 } } },
        { id = 275240, cost = { { "honor", 1200 } }, purchasable = false,
            lines = { "Premier Emboldened Wrist Seal", "Requires Knight-Captain / Legionnaire (Rank 8)" } },
        { id = 272715, cost = { { "honor", 7500 }, { WARSONG, 10 } }, lines = { "Lieutenant Commander's Pursuit (0/6)",
            "(2) Set: +20 Attack Power." } },
        { id = 6948, gold = 100 },
        { id = 272406, cost = { { "honor", 75 } } }
    })
    env.FireEvent("MERCHANT_SHOW")
    H.same(env.ForeverPvPGearingDB.prices, {
        [272830] = { honor = 4500, marks = { [WARSONG] = 10 }, vendor = 12777, time = 1797500000, purchasable = true,
            rankLine = 0 },
        [275240] = { honor = 1200, vendor = 12777, time = 1797500000, purchasable = false, rankLine = 8 },
        [272715] = { honor = 7500, marks = { [WARSONG] = 10 }, vendor = 12777, time = 1797500000, purchasable = true,
            rankLine = 0 }
    }, "prices")
    H.eq(#env.printed, 0, "the prices known already: nothing to tell")
end)

H.test("a price seen wins over the shipped one everywhere and is told once", function()
    local ns, env = Load()
    Merchant(env, { { id = 272830, cost = { { "honor", 5000 }, { WARSONG, 12 } } } })
    env.FireEvent("MERCHANT_SHOW")
    H.eq(P.Plain(env), "[FPG] The vendor asks another price now: Blue armor, Wrist: 5,000 Honor + 12 Warsong Gulch marks "
        .. "(was 4,500 Honor + 10 Warsong Gulch marks)", "told")
    local prices = env.ForeverPvPGearingDB.prices
    local price = ns.PriceOf(prices, 272830)
    H.eq(price.honor .. "," .. price.marks[WARSONG], "5000,12", "the vendor's price")
    H.eq(ns.SoldByLines(272830, "Alliance", prices)[3], "12 WSG Marks + 5,000 Honor", "on the tooltip")
    env.FireEvent("MERCHANT_UPDATE")
    env.Advance(1)
    env.FireEvent("MERCHANT_CLOSED")
    env.FireEvent("MERCHANT_SHOW")
    H.eq(#env.printed, 1, "once")
    env.SlashCmdList.FPG("prices")
    Has(P.Plain(env), "    Wrist: 5,000 Honor + 12 Warsong Gulch marks")
end)

H.test("an offer hidden, not loaded or not whole is left out and read again", function()
    local _, env = Load()
    local whole = { { "honor", 4500 }, { WARSONG, 10 } }
    local broken = {
        { { "honor", 4500 }, { WARSONG, nil } }, { { "honor", 4500 }, { WARSONG, SECRET } },
        { { "honor", 4500 }, { WARSONG, 10, false } }, { { "honor", SECRET }, { WARSONG, 10 } },
        { { "honor", 4500, SECRET }, { WARSONG, 10 } }, {}
    }
    for i, cost in ipairs(broken) do
        Merchant(env, { { id = 272830, cost = cost } })
        env.FireEvent("MERCHANT_SHOW")
        H.same(env.ForeverPvPGearingDB.prices, {}, "case " .. i)
        env.FireEvent("MERCHANT_CLOSED")
        env.Advance(10)
    end
    for _, info in ipairs({ SECRET, { price = SECRET, hasExtendedCost = true }, { price = 0, hasExtendedCost = SECRET } }) do
        Merchant(env, { { id = 272830, cost = whole, info = info } })
        env.FireEvent("MERCHANT_SHOW")
        H.same(env.ForeverPvPGearingDB.prices, {}, "its info")
    end
    -- loaded a moment later, without another event
    env.offers = { { id = 272830, cost = whole } }
    env.Advance(1)
    H.eq(env.ForeverPvPGearingDB.prices[272830].honor, 4500, "read again")
    -- Honor without a link is known by its name
    env.offers = { { id = 275240, cost = { { "honor", 1200, false } } } }
    env.FireEvent("MERCHANT_UPDATE")
    env.Advance(1)
    H.eq(env.ForeverPvPGearingDB.prices[275240].honor, 1200, "by its name")
    H.eq(#env.printed, 0, "no message")
end)

H.test("the rank line of an item not loaded yet is unknown, and read a second later", function()
    local ns, env = Load()
    local offer = { id = 275240, cost = { { "honor", 1200 } }, purchasable = false, lines = {} }
    Merchant(env, { offer })
    env.unloaded[275240] = true
    env.FireEvent("MERCHANT_SHOW")
    local prices = env.ForeverPvPGearingDB.prices
    H.eq(prices[275240].honor, 1200, "the price at once")
    H.eq(prices[275240].rankLine, nil, "no answer")
    Has(ns.PricesDebugText(), "vendors: 1; with a rank line 0 (0 of them not purchasable), without 0 (0 not purchasable)")
    env.unloaded = {}
    offer.lines = { "Premier Emboldened Wrist Seal", "Requires Knight-Captain / Legionnaire (Rank 8)" }
    env.Advance(1)
    H.eq(prices[275240].rankLine, 8, "read again")
    Has(ns.PricesDebugText(), "with a rank line 1 (1 of them not purchasable)")
end)

H.test("nothing is read while the AddOn is off or without the merchant's functions", function()
    local _, env = Load({ enabled = false })
    Merchant(env, { { id = 275240, cost = { { "honor", 1200 } } } })
    env.FireEvent("MERCHANT_SHOW")
    H.same(env.ForeverPvPGearingDB.prices, {}, "off")
    _, env = Load()
    env.FireEvent("MERCHANT_SHOW")
    env.Advance(10)
    H.same(env.ForeverPvPGearingDB.prices, {}, "no functions")
end)

H.test("/fpg prices: the class's prices by kind and slot, and the vendor", function()
    local _, env = Load(nil, { prices = { [272830] = { honor = 4500, marks = { [WARSONG] = 10 } },
        [272698] = { honor = 4500, marks = { [ARATHI] = 10 } } } }, function(env)
        env.maps[1453] = { name = "Stormwind City" }
    end)
    env.SlashCmdList.FPG("prices")
    local text = P.Plain(env)
    Has(text, "[FPG] Prices of your class's PvP rewards:\n")
    Has(text, "Blue armor - Captain Dirgehammer, Stormwind City 75.9, 66.9")
    Has(text, "    Wrist: 4,500 Honor + 10 Warsong Gulch marks\n")
    Has(text, "    Head: 9,000 Honor + 15 Alterac Valley marks\n")
    Has(text, "    Back: 4,500 Honor + 10 Arathi Basin marks\n")
    Has(text, "Seals - Captain Dirgehammer")
    Has(text, "    Trinket: 5,250 Honor + 1g 50s\n")
    Has(text, "Weapons - Captain O'Neal")
    Has(text, "    Ranged: 12,000 Honor + 10 Darkspear Islands marks")
    H.eq(text:find("confirmed", 1, true), nil, "no word on where a price is from")
    H.eq(text:find("Shield"), nil, "no shield for a hunter")
    H.eq(text:find("Blue armor") < text:find("Seals") and text:find("Seals") < text:find("Accessories"), true, "order")
    -- the Horde's vendors are not verified
    env.UnitFactionGroup = function() return "Horde" end
    env.printed = {}
    env.SlashCmdList.FPG("prices")
    Has(P.Plain(env), "Lady Palanseer, ? about 37.2, 64.6")
    env.UnitClass = function() return SECRET, SECRET end
    env.printed = {}
    env.SlashCmdList.FPG("prices")
    H.eq(P.Plain(env), "[FPG] Failed to list the prices. The game does not tell your class and faction now", "hidden class")
end)

H.test("each kind has a vendor on both sides", function()
    local ns = Load()
    for kind, slots in pairs(ns.PRICES) do
        for _, faction in ipairs({ "Alliance", "Horde" }) do
            H.eq(ns.VendorOf(kind, faction).faction, faction, kind .. " " .. faction)
        end
        for slot in pairs(slots) do H.eq(ns.L.SLOTS[slot] ~= nil, true, "a name for " .. slot) end
        H.eq(ns.L.KINDS[kind] ~= nil, true, "a name for " .. kind)
    end
end)

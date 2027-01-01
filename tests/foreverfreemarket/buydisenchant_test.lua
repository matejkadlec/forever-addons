-- ForeverFreeMarket trade/BuyDisenchant.lua: the Buying tab's list "Disenchant" (FRV-1327).
-- Rules:
--   * offered only with an enchanter among your characters; saved as the list shown, it is Plan without one
--   * a row: a green or blue piece whose cheapest listing of others is under what its materials sell for (the AH cut is in
--     that value already); no epic, no white item, nothing the client flags as not to be disenchanted, no ignored item,
--     none the latest scan did not see, none only you list
--   * Up to = that value in whole copper, Need = the units listed at or below it, less what was bought here since the scan
--   * a row per "of the ..." variant; the rows of an item add up to what is listed of it
--   * the largest gain per piece first, at most 200 rows with something left; the heading adds up the rows; another sort of the tab counts
--   * an item the client has not loaded is asked for once and comes into the list with its answer, without making the
--     marketplace's rows old (FM.itemsVersion); a new scan is read anew

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "core/ItemAnswers.lua", "scan/Ledger.lua", "scan/Characters.lua",
    "scan/GatherLog.lua", "scan/Diff.lua", "scan/VariantKeys.lua", "scan/ItemList.lua", "scan/Search.lua", "scan/SearchQueue.lua", "trade/sources/", "trade/Places.lua",
    "trade/DisenchantData.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/Variants.lua", "trade/picks/",
    "trade/Disenchant.lua", "trade/Watch.lua", "trade/Buy.lua", "trade/BuyAll.lua", "trade/BuyDisenchant.lua", "trade/BuyLists.lua", "trade/Purchase.lua",
    "ui/buy/" }
local DUST, ESSENCE, SHARD = "10940", "10938", "10978"
local OWL, BEAR = ":1:12728", ":1:12733" -- variants as a scan saves them

-- item ID -> { name, quality, item level, class }
local ITEMS = {
    [3001] = { "Tribal Vest", 2, 10, 4 },  -- its materials sell for 171c (below)
    [3002] = { "Tribal Bow", 2, 15, 2 },   -- for 256.5c
    [3003] = { "Blue Band", 3, 22, 4 },    -- for 950c
    [3004] = { "Epic Blade", 4, 42, 2 },
    [3005] = { "White Shirt", 1, 15, 4 },
    [3006] = { "Tribal Belt", 2, 12, 4 },  -- 171c too
    [11287] = { "Lesser Magic Wand", 2, 15, 2 }, -- flagged by the client
    [2589] = { "Linen Cloth", 1, 5, 7 },
}

-- A session of "Ada", an enchanter unless o.skill is 0, after a scan of o.listed = { [item ID] = { { price, units, own, variant },
-- ... } }; o.unloaded = items the client has not loaded; o.items = more items
local function Session(o)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local w = { told = 0, asked = {}, unloaded = o.unloaded or {}, mats = { [DUST] = 101, [ESSENCE] = 201, [SHARD] = 1001 } }
    local function Item(id) return o.items and o.items[tonumber(id)] or ITEMS[tonumber(id)] end
    env.clock = 1800000000
    env.UnitName = function() return "Ada" end
    env.UnitNameUnmodified = env.UnitName
    env.UnitGUID = function() return "Player-1-0000000A" end
    env.GetProfessions = function() return 1 end
    env.GetProfessionInfo = function() return "Enchanting", 0, o.skill or 5, 75, 0, 0, 333 end
    env.C_Item = env.C_Item or {}
    env.C_Item.GetItemInfoInstant = function(id)
        local i = Item(id)
        if i then return tonumber(id), "", "", "", 0, i[4], 0 end
    end
    env.C_Item.GetItemInfo = function(id)
        local i = Item(id)
        if not i then return nil end
        if w.unloaded[tonumber(id)] then
            w.asked[tonumber(id)] = (w.asked[tonumber(id)] or 0) + 1
            return nil
        end
        return i[1], "", i[2], i[3], 1, "", "", 1, "", 0, 100, i[4], 0, 2
    end
    FM.InitializeSavedData()
    FM.GetName = function(key) return Item(key) and Item(key)[1] or key end
    FM.VariantName = function(key, bonus) return FM.GetName(key) .. (bonus == "12728" and " of the Owl" or bonus == "12733" and " of the Bear" or "") end
    FM.FreshUnitPrice = function(key) return w.mats[key] end
    FM.UsualPrice = function() return nil end
    FM.MinListPrice = function() return 1 end
    FM.FarmSellPrice = function(listing) return listing end
    FM.VendorPays = function() return nil end
    -- a scan of these listings, saved as scan/Snapshot.lua does
    function w.Scan(listed)
        local last = { t = FM.Now(), fp = {}, gear = {}, source = "deep" }
        for id, auctions in pairs(listed) do
            local fps, gear, order, told = {}, {}, {}, false
            for i, a in ipairs(auctions) do
                local price, units, own, variant = a[1], a[2] or 1, a[3], a[4] or ""
                for _ = 1, units do fps[#fps + 1] = (own and "@" or "s" .. i) .. ":1:" .. FM.Enc(price) .. ":3" end
                if not own then
                    if not gear[variant] then order[#order + 1] = variant end
                    local g = gear[variant] or { price, 0 }
                    gear[variant] = { math.min(g[1], price), g[2] + units }
                    told = told or variant ~= ""
                end
            end
            last.fp[tostring(id)] = table.concat(fps, ",")
            if told then
                table.sort(order)
                for i, variant in ipairs(order) do
                    order[i] = variant .. "=" .. FM.Enc(gear[variant][1]) .. ":" .. FM.Enc(gear[variant][2]) .. ":3"
                end
                last.gear[tostring(id)] = table.concat(order, ";")
            end
        end
        FM.R().last = last
    end
    w.Scan(o.listed)
    FM.BuyDisenchantRead = function() w.told = w.told + 1 end
    function w.List()
        FM.BuyGroups("disenchant")
        env.FlushTimers()
        return FM.BuyGroups("disenchant")[1]
    end
    return FM, env, w
end

-- "key[/bonus]=need@up to" of each row
local function Rows(group)
    local out = {}
    for i, item in ipairs(group and group.items or {}) do
        out[i] = item.key .. (item.bonus and "/" .. item.bonus or "") .. "=" .. tostring(item.need) .. "@" .. tostring(item.upTo)
    end
    return table.concat(out, " ")
end

local function Plain(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

H.test("disenchant list: pieces under what their materials sell for, the largest gain first; none of the others", function()
    local FM, _, w = Session({ listed = {
        [3001] = { { 100, 2 }, { 171 }, { 172 }, { 300 } }, -- gain 71; 3 units at or under 171
        [3002] = { { 250, 1 }, { 50, 1, true } },           -- gain 6; the cheaper one is yours
        [3003] = { { 700 } },                               -- blue, gain 250
        [3004] = { { 10 } },                                -- an epic piece
        [3005] = { { 10 } },                                -- white
        [3006] = { { 171 }, { 200 } },                      -- at its worth: no gain
        [11287] = { { 10 } },
        [2589] = { { 1, 20 } } } })
    local group = w.List()
    H.eq(Rows(group), "3003=1@950 3001=3@171 3002=1@256", "by gain; Up to is the value after the cut, which is taken off once")
    H.same({ group.id, group.title, Plain(group.heading) }, { "disenchant", "Disenchant", "Disenchant: 5 pieces, about 3s 98c" },
        "250 + 71 + 71 + 0 + 6")
    H.eq(w.told > 0, true, "the tab is told when the scan is read")
    FM.GetSettings().excluded = { ["3003"] = true }
    H.eq(Rows(w.List()), "3001=3@171 3002=1@256", "an ignored item is none of them")
end)

H.test("disenchant list: only with an enchanter", function()
    local FM, _, w = Session({ skill = 0, listed = { [3001] = { { 100 } } } })
    FM.GetSettings().buyList = "disenchant"
    H.same({ FM.BuyListOffered("disenchant"), FM.BuyListName("disenchant"), FM.BuyListOffered("flips"), w.List() }, { false, nil, true, nil },
        "not in the menu, no name, no row")
    H.eq(FM.BuyParts.ListId(), "plan", "the tab shows Plan")
    FM = Session({ listed = { [3001] = { { 100 } } } })
    FM.GetSettings().buyList = "disenchant"
    H.same({ FM.BuyListOffered("disenchant"), FM.BuyListName("disenchant"), FM.BuyParts.ListId() }, { true, "Disenchant", "disenchant" }, "with one")
end)

H.test("disenchant list: a row per variant, which add up to what is listed of the item", function()
    local _, _, w = Session({ listed = {
        [3001] = { { 100, 1, false, OWL }, { 110, 2, false, BEAR }, { 150, 1, false, OWL }, { 500, 1, false, OWL }, { 90, 1, true } },
        [3006] = { { 120, 1, false, BEAR }, { 180, 1, false, OWL }, { 190, 1 } } } })
    local group = w.List()
    H.eq(Rows(group), "3001/12728=2@171 3001/12733=2@171 3006/12733=1@171", "4 units of the first item, 1 of the second")
    H.same({ group.items[1].name, group.items[1].price, group.items[2].price }, { "Tribal Vest of the Owl", 100, 110 }, "its name and cheapest price")
    H.eq(Plain(group.heading), "Disenchant: 5 pieces, about 2s 65c", "71 + 61 + 61 + 21 + 51")
end)

H.test("disenchant list: what was bought here leaves the Need, its variant's alone; the order stays; a new scan starts anew", function()
    local FM, env, w = Session({ listed = { [3001] = { { 100, 2, false, OWL }, { 120, 1, false, BEAR } }, [3006] = { { 130, 2 } } } })
    H.eq(Rows(w.List()), "3001/12728=2@171 3001/12733=1@171 3006=2@171", "(before)")
    env.clock = env.clock + 60
    FM.BuyBought("3001", 2, "12728", "disenchant")
    FM.BuyBought("3006", 1, nil, "disenchant")
    local group = w.List()
    H.eq(Rows(group), "3001/12728=0@171 3001/12733=1@171 3006=1@171", "two of the Owl, one belt")
    H.eq(Plain(group.heading), "Disenchant: 2 pieces, about 92c", "51 + 41: what is left")
    env.clock = env.clock + 60
    w.Scan({ [3006] = { { 130, 4 } } })
    H.eq(Rows(FM.BuyGroups("disenchant")[1]), "3001/12728=0@171 3001/12733=1@171 3006=1@171", "the old rows until the new scan is read")
    H.eq(Rows(w.List()), "3006=4@171", "the units of the new scan, without the item it did not see")
end)

H.test("disenchant list: it follows the prices of the materials", function()
    local FM, _, w = Session({ listed = { [3001] = { { 100 } }, [3003] = { { 700 } } } })
    H.eq(Rows(w.List()), "3003=1@950 3001=1@171", "(before)")
    w.mats[SHARD] = 501
    FM.dataVersion = (FM.dataVersion or 0) + 1 -- (new prices)
    H.eq(Rows(w.List()), "3001=1@171", "a shard for half: the blue piece costs more than it gives")
    w.mats[DUST] = nil
    FM.dataVersion = (FM.dataVersion or 0) + 1 -- (new prices)
    H.eq(w.List(), nil, "a material without a price: no value, no row")
end)

H.test("disenchant list: an item the client has not loaded is asked for once and comes with its answer", function()
    local FM, env, w = Session({ unloaded = { [3001] = true, [3002] = true }, listed = { [3001] = { { 100 } }, [3002] = { { 200 } }, [3006] = { { 130 } } } })
    FM.BuyGroups("disenchant")
    for _ = 1, 4 do env.NextTimer() end
    H.eq(Rows(FM.BuyGroups("disenchant")[1]), "3006=1@171", "the one it has")
    H.same({ w.asked, (FM.BuyDisenchantReads()) }, { { [3001] = 1, [3002] = 1 }, true }, "each asked for once, the list still waits")
    local version, told = FM.itemsVersion, w.told
    w.unloaded[3001] = nil
    env.FireEvent("GET_ITEM_INFO_RECEIVED", 3001, true)
    w.unloaded[3001] = true -- (the client forgets it again)
    env.FireEvent("GET_ITEM_INFO_RECEIVED", 3002, false) -- (there is no such item)
    env.FlushTimers()
    H.eq(Rows(FM.BuyGroups("disenchant")[1]), "3001=1@171 3006=1@171", "the answer counts, also once the client forgot the item")
    H.same({ FM.itemsVersion, w.told > told, w.asked[3001], (FM.BuyDisenchantReads()) }, { version, true, 1, false },
        "no news for the marketplace's rows; the tab is told; nothing asked again; done")
end)

H.test("disenchant list: at most 200 rows, and the heading adds up those", function()
    local items, listed = {}, {}
    for i = 1, 230 do
        items[5000 + i] = { "Vest " .. i, 2, 10, 4 }
        listed[5000 + i] = { { i <= 30 and 161 or 71 } } -- 30 with a gain of 10, 200 of 100
    end
    local FM, env, w = Session({ items = items, listed = listed })
    local group = w.List()
    H.eq(#group.items, 200, "200")
    H.eq(Plain(group.heading), "Disenchant: 200 pieces, about 2g 0s 0c", "the best ones")
    env.clock = env.clock + 60
    for i = 31, 50 do FM.BuyBought(tostring(5000 + i), 1, nil, "disenchant") end
    group = w.List()
    H.eq(Plain(group.heading), "Disenchant: 200 pieces, about 1g 82s 0c", "20 bought: the next best 20 take their places")
    H.eq(#group.items, 220, "the bought ones stay with nothing left")
end)

H.test("disenchant list: the Market Data's prices in place of a scan: every unit at or under Up to, not the cheapest alone", function()
    local FM, _, w = Session({ listed = { [3001] = { { 50, 1 }, { 100, 4 }, { 130, 5 }, { 190, 3 } } } })
    local last = FM.R().last
    last.source = "pack"
    last.gear = { ["3001"] = "=" .. FM.Enc(50) .. ":" .. FM.Enc(1) .. ":3" } -- (as scan/MarketData.lua StandIn tells it)
    local group = w.List()
    H.eq(Rows(group), "3001=10@171", "1 + 4 + 5")
    H.eq(Plain(group.heading), "Disenchant: 10 pieces, about 6s 10c", "121 + 4 x 71 + 5 x 41")
end)

H.test("disenchant list on the tab: its heading, by gain as the tab starts, another sort counts", function()
    local FM, _, w = Session({ listed = { [3001] = { { 100, 2 } }, [3002] = { { 250 } }, [3003] = { { 700 } } } })
    FM.GetSettings().buyList = "disenchant"
    w.List()
    local function Shown(levels)
        local out = {}
        for _, row in ipairs(FM.BuyTabRows(levels, FM.BUY_COLUMNS)) do out[#out + 1] = row.section and "[" .. Plain(row.sectionText) .. "]" or row.key end
        return table.concat(out, " ")
    end
    local start = { { col = 1, desc = false } }
    H.eq(Shown(start), "[Disenchant: 4 pieces, about 3s 98c] 3003 3001 3002", "the largest gain first")
    H.eq(Shown({ { col = 2, desc = true } }), "[Disenchant: 4 pieces, about 3s 98c] 3001 3003 3002", "by Need")
    H.same({ FM.BuyOwnOrder(start), FM.BuyOwnOrder({ { col = 1, desc = true } }) }, { true, false }, "the header's arrow goes with it")
    FM.BuyBought("3003", 1, nil, "disenchant")
    H.eq(Shown(start), "[Disenchant: 3 pieces, about 1s 48c] 3001 3002", "a row with nothing left is hidden, as on every list")
    FM.GetSettings().buyList = "favs"
    H.eq(FM.BuyOwnOrder(start), false, "no other list")
end)

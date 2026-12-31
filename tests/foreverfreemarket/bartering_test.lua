-- ForeverFreeMarket trade/sources/ with trade/Legacy.lua: the Legacy perk Bartering in vendor prices (FRV-411).
-- Rules:
--   * price for you = seen / (1 - 0.05 x the visitor's Bartering rank at the visit) x (1 - 0.05 x your rank now)
--   * the visitor's rank at the visit: FM.LegacyRankAt (a visit older than its first history entry counts at that
--     entry's rank); a visitor FM has no rank for: the saved price, no factor on either side, whatever your rank
--   * with FRV-409's reputation factor both are multiplied
--   * converted wherever a vendor price is read: a vendor material's cost in a craft (FM.MaterialUnit), the vendor
--     offers a Vendor flip is made from (FM.Sources().vendors, its cost by FM.VendorFlipRow), a vendor pattern's price
--     in Learn (a trainer's never), the item tooltip's "A vendor sells it for"
--   * one grey line where a tooltip names a vendor price your rank lowered: "With your Legacy perk Bartering (2/2): 10%
--     off vendor prices", once per tooltip; none at rank 0, none without a vendor price, none for a price not converted
--   * FM's own merchant line keeps the visit's minute (floored): the visitor's rank is read at that minute's end, so a
--     rank learned in the same minute counts and one of the next minute does not
--   * the craft and Learn tooltips also name another character's visit that changed a price (FRV-409), once
-- Prices are copper. How the game rounds a discounted price and stacks the two discounts is the in-game test's job.

local H = require("harness")
local F = require("fixtures")
local B = F.Base36

local SOURCES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Legacy.lua", "trade/sources/" }
local NOW_MINUTES = 400000
local ITEM = "2678"
local DAY = 86400

-- The logged-in character's Bartering rank through a stubbed C_Traits (one node, the table's)
local function MyRank(FM, env, rank)
    env.C_Traits = {
        GetConfigIDByTreeID = function(tree) return tree == 1187 and 77 or nil end,
        GetTreeNodes = function() return { 110286 } end,
        GetNodeInfo = function(_, node)
            if node == 110286 then return { entryIDs = { 1 }, activeRank = rank, currentRank = rank } end
            return nil
        end,
        GetEntryInfo = function() return { definitionID = 2 } end,
        GetDefinitionInfo = function() return { spellID = 1225459 } end,
    }
    FM.LegacyRead()
    FM.sources = nil
end

-- A character's saved Bartering history: { { seconds ago, rank }, ... } oldest first
local function History(FM, env, char, entries)
    local r = FM.R()
    r.legacy = r.legacy or {}
    local list = {}
    for i, e in ipairs(entries) do list[i] = { env.clock - e[1], e[2] } end
    r.legacy[char] = { bartering = list }
end

local function Load(files, char)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files or SOURCES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.UnitName = function() return char or "Bob" end
    return FM, env
end

-- One vendor of the Contacts, seen by `seenBy` `ago` seconds ago at `reaction`, selling `items` ({ itemId, priceCopper, ... })
local function Contacts(env, seenBy, ago, reaction, items)
    env.ForeverArtisanContactsDB = { entries = { ["vendor:1"] = { kind = "vendor", name = "Innkeeper Allison",
        zone = "Stormwind City", seenBy = seenBy, reaction = reaction, lastSeen = env.clock - ago, items = items } } }
end

local function Spices(price) return { { itemId = tonumber(ITEM), priceCopper = price, stack = 1, name = "Mild Spices" } } end

local function Unit(FM, key)
    FM.sources = nil
    return (FM.VendorUnit(key or ITEM, false))
end

H.test("bartering: a price seen without the perk is lower for you with it, and the other way round", function()
    local FM, env = Load()
    History(FM, env, "Alice", { { 10 * DAY, 0 } })
    Contacts(env, "Alice-Realm", 3600, 5, Spices(100))
    MyRank(FM, env, 2)
    H.eq(Unit(FM), 90, "1s seen at rank 0: 90c for you at rank 2")
    MyRank(FM, env, 1)
    H.eq(Unit(FM), 95, "95c at rank 1")
    MyRank(FM, env, 0)
    H.eq(Unit(FM), 100, "1s at rank 0")
    -- seen by a visitor at rank 2
    History(FM, env, "Alice", { { 10 * DAY, 2 } })
    Contacts(env, "Alice-Realm", 3600, 5, Spices(90))
    H.eq(Unit(FM), 100, "90c seen at rank 2: 1s for you at rank 0")
    MyRank(FM, env, 2)
    H.eq(Unit(FM), 90, "the same rank on both sides: as seen")
    MyRank(FM, env, 1)
    H.eq(Unit(FM), 95, "rank 1: 95c")
    -- FM's own merchant lines the same way
    FM.R().vendorSeen = { ["4289"] = "90," .. B(NOW_MINUTES - 60) .. ",Drac Roughcut,Alice," }
    MyRank(FM, env, 0)
    H.eq(Unit(FM, "4289"), 100, "a merchant line Alice read at rank 2: 1s for you at rank 0")
end)

H.test("bartering: a visitor FM has no rank for keeps the saved price whatever your rank", function()
    local FM, env = Load()
    Contacts(env, "Stranger-Realm", 3600, 5, Spices(100))
    for _, rank in ipairs({ 0, 1, 2 }) do
        MyRank(FM, env, rank)
        H.eq(Unit(FM), 100, "unknown visitor, your rank " .. rank)
    end
    -- no visitor saved, an old line without a reader
    Contacts(env, nil, 3600, 5, Spices(100))
    H.eq(Unit(FM), 100, "no seenBy: as saved")
    env.ForeverArtisanContactsDB = nil
    FM.R().vendorSeen = { [ITEM] = "100," .. B(NOW_MINUTES - 60) .. ",Drac Roughcut" }
    H.eq(Unit(FM), 100, "a line of three fields: as saved")
end)

H.test("bartering: a visit older than the visitor's first history entry counts at that entry's rank", function()
    local FM, env = Load()
    MyRank(FM, env, 0)
    -- Alice was first read 2 days ago at rank 2, the visit was 10 days ago
    History(FM, env, "Alice", { { 2 * DAY, 2 } })
    Contacts(env, "Alice-Realm", 10 * DAY, 5, Spices(90))
    H.eq(Unit(FM), 100, "counted at rank 2: 1s for you")
    -- rank 0 until 5 days ago, then 2: a visit 7 days ago at 0, one 3 days ago at 2
    History(FM, env, "Alice", { { 9 * DAY, 0 }, { 5 * DAY, 2 } })
    Contacts(env, "Alice-Realm", 7 * DAY, 5, Spices(100))
    H.eq(Unit(FM), 100, "between: rank 0 then")
    Contacts(env, "Alice-Realm", 3 * DAY, 5, Spices(90))
    H.eq(Unit(FM), 100, "after the change: rank 2 then")
end)

H.test("bartering: a merchant line's minute counts a rank learned in that minute, not one of the next", function()
    local FM, env = Load()
    local start = FM.EPOCH + NOW_MINUTES * 60 -- the line's minute
    env.clock = start + 300
    MyRank(FM, env, 0)
    local r = FM.R()
    r.vendorSeen = { [ITEM] = "90," .. B(NOW_MINUTES) .. ",Drac Roughcut,Alice," }
    -- Alice learned rank 2 ten seconds into that minute, then opened the merchant
    r.legacy = { Alice = { bartering = { { start - 10 * DAY, 0 }, { start + 10, 2 } } } }
    H.eq(Unit(FM), 100, "90c seen at rank 2: 1s for you")
    -- learned in the next minute: the visit was at rank 0
    r.legacy = { Alice = { bartering = { { start - 10 * DAY, 0 }, { start + 70, 2 } } } }
    H.eq(Unit(FM), 90, "seen at rank 0: as saved")
end)

H.test("bartering: with the reputation discount both factors are multiplied", function()
    local FM, env = Load()
    History(FM, env, "Alice", { { 10 * DAY, 2 } })
    -- 81c seen by Alice at rank 2 who was Honored
    Contacts(env, "Alice-Realm", 3600, 6, Spices(81))
    MyRank(FM, env, 0)
    H.eq(Unit(FM), 100, "neither: 1s")
    MyRank(FM, env, 2)
    H.eq(Unit(FM), 90, "rank 2 only: 90c")
    MyRank(FM, env, 0)
    FM.R().vendorRep = { Bob = { ["Innkeeper Allison"] = 6 } }
    H.eq(Unit(FM), 90, "Honored only: 90c")
    MyRank(FM, env, 2)
    H.eq(Unit(FM), 81, "both: 81c")
end)

H.test("bartering: a vendor material's cost in a craft is the converted price", function()
    local FM, env = Load({ "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Legacy.lua", "trade/sources/",
        "trade/calc/", "trade/Crafters.lua" })
    History(FM, env, "Alice", { { 10 * DAY, 0 } })
    Contacts(env, "Alice-Realm", 3600, 5, Spices(100))
    MyRank(FM, env, 2)
    local m = FM.MaterialUnit(ITEM, 5, { Get = function() return nil end }, 0, {})
    H.same({ m and m.src, m and m.unit }, { "vendor", 90 }, "the material at 90c from the vendor")
end)

H.test("bartering: a Vendor flip is bought at the converted price", function()
    local FM, env = Load({ "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Legacy.lua",
        "trade/sources/", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE })
    History(FM, env, "Alice", { { 10 * DAY, 0 } })
    Contacts(env, "Alice-Realm", 3600, 5, Spices(100))
    MyRank(FM, env, 2)
    -- the pass makes a vendor row from the sources' cheapest offer (trade/calc/): its unit, its profit at 8s on the AH
    local v = FM.Sources().vendors[ITEM]
    local offer = v and v.best
    H.eq(offer and offer.unit, 90, "the offer the pass reads: 90c")
    local row = FM.VendorFlipRow({ key = ITEM, offer = offer, offers = v.offers, vendorUnit = offer.unit, sell = 800,
        profit = 800 * 0.95 - offer.unit, flipMax = 20, flipAt = 800, flipChance = 0.6, flipDep = 5,
        flipCommodity = true, qty = 60, own = 0 })
    H.same({ row.units, row.top, row.cost, row.unitProfit }, { 20, 90, 1800, 800 * 0.95 - 90 }, "20 bought at 90c each")
end)

H.test("bartering: Learn's price of a vendor's pattern is converted, a trainer's is not", function()
    local FM, env = Load()
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Bob-TestRealm-1"] = { skill = 240, skillMax = 300, recipes = {
        ["Wolfshead Helm"] = { itemId = 8345, learned = false, reagents = { { id = 4304, name = "Thick Leather", n = 18 } } },
        ["Heavy Armor Kit"] = { itemId = 4265, learned = false, reagents = { { id = 4234, name = "Heavy Leather", n = 5 } } },
    } } } }
    env.C_Item = { GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end }
    History(FM, env, "Alice", { { 10 * DAY, 0 } })
    env.ForeverArtisanContactsDB = { entries = {
        ["vendor:1"] = { kind = "vendor", name = "Pratt McGrubben", zone = "Feralas", seenBy = "Alice-Realm", reaction = 5,
            lastSeen = env.clock - 3600, items = { { itemId = 8389, type = "Recipe", name = "Pattern: Wolfshead Helm",
                priceCopper = 5000, requires = { "Requires Leatherworking (225)" }, tooltip = { "Requires Leatherworking (225)" } } } },
        ["trainer:1"] = { kind = "trainer", name = "Telonis", zone = "Darnassus", seenBy = "Alice-Realm", lastSeen = env.clock - 3600,
            skills = { { name = "Heavy Armor Kit", skillReq = "Leatherworking 150", priceCopper = 1000, levelReq = 0 } } },
    } }
    MyRank(FM, env, 2)
    local sources = FM.BuildSources()
    local helm = sources.byKey["8345"]
    local route = helm and helm.learn and helm.learn[1]
    H.same({ route and route.kind, route and route.price, route and route.barter }, { "vendor", 4500, 2 },
        "the pattern's 50s seen at rank 0: 45s for you")
    local kit = sources.byKey["4265"]
    local trainer = kit and kit.learn and kit.learn[1]
    H.same({ trainer and trainer.kind, trainer and trainer.price }, { "trainer", 1000 }, "the trainer's 10s as saved")
    H.eq(route and route.repFrom, nil, "seen at Friendly: no reputation note")
    -- seen at Honored by Alice, Bob never opened Pratt (FRV-409): the route names the visit for Learn's tooltip
    env.ForeverArtisanContactsDB.entries["vendor:1"].reaction = 6
    route = FM.BuildSources().byKey["8345"].learn[1]
    H.same({ route.price, route.repFrom and route.repFrom.who, route.repFrom and route.repFrom.theirs, route.barter },
        { 5000, "Alice", 6, 2 }, "50s seen at Honored and rank 0: 10% more and 10% off for Bob, the visit named")
end)

H.test("bartering: the item tooltip's vendor line is the converted price, with one line naming the rank", function()
    local FM, env = Load({ "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Legacy.lua", "trade/sources/",
        "trade/Crafts.lua", "trade/Cost.lua", "trade/Pool.lua", "ui/Tooltip.lua" })
    FM.StockUnits = function() return {} end
    FM.Owned = function() return 0, 0, 0, 0 end
    FM.FreshUnitPrice = function() return nil end
    FM.MaterialUnit = function() return nil end
    FM.RecipeOf = function() return nil end
    FM.NeverSellable = function() return false end
    FM.LatestRecord = function() return nil end
    local function Lines(key)
        local out = {}
        for _, line in ipairs(FM.CostLines(key, false) or {}) do
            out[#out + 1] = (line.text:gsub("^%s+", "")) .. (line.value and (" | " .. line.value) or "")
        end
        return out
    end
    History(FM, env, "Alice", { { 10 * DAY, 0 } })
    Contacts(env, "Alice-Realm", 3600, 5, Spices(100))
    MyRank(FM, env, 2)
    H.same(Lines(ITEM), { "A vendor sells it for | " .. FM.FormatMoney(90) .. " each",
        "With your Legacy perk Bartering (2/2): 10% off vendor prices" }, "90c and the line")
    MyRank(FM, env, 1)
    H.same(Lines(ITEM), { "A vendor sells it for | " .. FM.FormatMoney(95) .. " each",
        "With your Legacy perk Bartering (1/2): 5% off vendor prices" }, "rank 1: 95c, 5%")
    MyRank(FM, env, 0)
    H.same(Lines(ITEM), { "A vendor sells it for | " .. FM.FormatMoney(100) .. " each" }, "rank 0: no line")
    MyRank(FM, env, 2)
    Contacts(env, "Stranger-Realm", 3600, 5, Spices(100))
    H.same(Lines(ITEM), { "A vendor sells it for | " .. FM.FormatMoney(100) .. " each" }, "a price not converted: no line")
    H.eq(FM.CostLines("9999", false), false, "no vendor price: no section, no line")
end)

-- The row tooltips (ui/RowTips.lua) with the Bartering line at rank 2, a tooltip that records its texts, and the count of
-- that line in it
local ROWTIPS = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Legacy.lua",
    "trade/sources/", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE,
    "ui/RowTips.lua" }
local LINE = "With your Legacy perk Bartering (2/2): 10% off vendor prices"

local function Plain(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

local function Count(tt)
    local n = 0
    for _, text in ipairs(tt.lines) do
        if Plain(text) == LINE then n = n + 1 end
    end
    return n
end

local function Recorder()
    local t = { lines = {} }
    function t:AddLine(text) self.lines[#self.lines + 1] = text end
    function t:MarkFit() end
    return t
end

H.test("bartering: the craft and Learn tooltips say it once, not once per material or vendor", function()
    local FM, env = Load(ROWTIPS)
    FM.TipTextWidth = function(text) return #text * 7 end
    History(FM, env, "Alice", { { 10 * DAY, 0 } })
    Contacts(env, "Alice-Realm", 3600, 5, { { itemId = 2678, priceCopper = 100, stack = 1 }, { itemId = 4289, priceCopper = 50, stack = 1 } })
    MyRank(FM, env, 2)
    -- two vendor materials and one from the AH
    local row = { key = "800", craft = { makes = 1 }, parts = {
        { key = "2678", n = 2, unit = 90, src = "vendor" }, { key = "4289", n = 3, unit = 45, src = "vendor" },
        { key = "911", n = 1, unit = 1342, src = "ah" } } }
    local tt = Recorder()
    FM.TipMaterials(tt, row)
    H.eq(Count(tt), 1, "the materials: one line")
    -- none of them from a vendor
    tt = Recorder()
    FM.TipMaterials(tt, { key = "800", craft = { makes = 1 }, parts = { { key = "911", n = 1, unit = 1342, src = "ah" } } })
    H.eq(Count(tt), 0, "no vendor material: no line")
    -- Learn: two vendors' patterns priced with the perk, a trainer
    tt = Recorder()
    FM.TipLearn(tt, { craft = { skillNow = 300, learnAll = {
        { kind = "vendor", price = 4500, req = 225, where = "Feralas", barter = 2 },
        { kind = "vendor", price = 4600, req = 225, where = "Tanaris", barter = 2 },
        { kind = "trainer", price = 1000, req = 150, where = "Darnassus" } } } })
    H.eq(Count(tt), 1, "Learn: one line")
    tt = Recorder()
    FM.TipLearn(tt, { craft = { skillNow = 300, learnAll = { { kind = "trainer", price = 1000, req = 150, where = "Darnassus" } } } })
    H.eq(Count(tt), 0, "a trainer alone: no line")
    -- Alice saw them at Honored and Bob never opened that vendor (FRV-409): one reputation note, with the material's name
    local function Notes(lines)
        local out = {}
        for _, text in ipairs(lines) do
            local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            if plain:find("seen by", 1, true) or plain == LINE then out[#out + 1] = plain end
        end
        return out
    end
    Contacts(env, "Alice-Realm", 3600, 6, { { itemId = 2678, priceCopper = 90, stack = 1 }, { itemId = 4289, priceCopper = 45, stack = 1 } })
    FM.R().names["2678"] = "Mild Spices"
    FM.sources = nil
    tt = Recorder()
    FM.TipMaterials(tt, row)
    H.same(Notes(tt.lines), { "Mild Spices: seen by Alice at Honored: 10% more for you", LINE },
        "the materials: the reputation note once, then the Bartering line")
    tt = Recorder()
    FM.TipLearn(tt, { craft = { skillNow = 300, learnAll = {
        { kind = "vendor", price = 5000, req = 225, where = "Feralas", repFrom = { who = "Alice", theirs = 6 } },
        { kind = "vendor", price = 4600, req = 225, where = "Tanaris", repFrom = { who = "Alice", theirs = 7 }, barter = 2 } } } })
    H.same(Notes(tt.lines), { "seen by Alice at Honored: 10% more for you", LINE }, "Learn: the first of each")
end)

-- FRV-452: a Learn row's tooltip runs Learn it and then the materials, and both can name a vendor price your rank lowered:
-- the line once, under Learn it when that section wrote it, else under the materials
H.test("bartering: a Craft row's whole tooltip says it once, also with a vendor pattern and a vendor material (FRV-452)", function()
    local FM, env = Load(ROWTIPS)
    FM.TipTextWidth = function(text) return #Plain(text) * 7 end
    local names = FM.R().names
    names["800"], names["2678"], names["911"] = "Thick Armor Kit", "Mild Spices", "Thick Hide"
    History(FM, env, "Alice", { { 10 * DAY, 0 } })
    Contacts(env, "Alice-Realm", 3600, 5, { { itemId = 2678, priceCopper = 100, stack = 1 } })
    MyRank(FM, env, 2)
    local PATTERN = { kind = "vendor", price = 4500, req = 225, where = "Feralas", barter = 2 }
    local TRAINER = { kind = "trainer", price = 1000, req = 150, where = "Darnassus" }
    local SPICES = { key = "2678", n = 2, unit = 90, src = "vendor" }
    local HIDE = { key = "911", n = 1, unit = 1342, src = "ah" }
    -- a craft row of Thick Armor Kit, learned or not, its ways to learn and its materials
    local function Row(learned, learnAll, parts)
        return { key = "800", learned = learned, learnCost = learnAll[1].price, payback = 3,
            craft = { makes = 1, prof = "lw", recipe = "Thick Armor Kit", profName = "Leatherworking", skillNow = 300,
                learnAll = learnAll },
            sell = 50000, sellSrc = "ah", sellMin = 48000, sellMax = 52000, avgN = 6, cost = 4000, net = 47500,
            profit = 43500, p1g = 10.9, qty = 30, own = 2, sold12 = 12, sold3d = 10, minSell = 4300, parts = parts }
    end
    -- the index of the line and of the materials' header
    local function Where(tt)
        local line, header
        for i, text in ipairs(tt.lines) do
            local plain = Plain(text)
            if plain == LINE then line = line or i end
            if plain:find("^Materials per craft") then header = header or i end
        end
        return line, header
    end
    local tt = Recorder()
    FM.TipCraft(tt, Row(false, { PATTERN, TRAINER }, { SPICES, HIDE }))
    H.eq(Count(tt), 1, "a vendor pattern and a vendor material: one line")
    local line, header = Where(tt)
    H.eq(line ~= nil and header ~= nil and line < header, true, "under Learn it, above the materials")
    tt = Recorder()
    FM.TipCraft(tt, Row(false, { PATTERN }, { HIDE }))
    H.eq(Count(tt), 1, "a vendor pattern, no vendor material: one line")
    tt = Recorder()
    FM.TipCraft(tt, Row(false, { TRAINER }, { SPICES, HIDE }))
    H.eq(Count(tt), 1, "a trainer's recipe and a vendor material: one line")
    line, header = Where(tt)
    H.eq(line ~= nil and header ~= nil and line > header, true, "under the materials")
    tt = Recorder()
    FM.TipCraft(tt, Row(true, { PATTERN }, { SPICES, HIDE }))
    H.eq(Count(tt), 1, "a learned craft with a vendor material: one line, no Learn it")
    tt = Recorder()
    FM.TipCraft(tt, Row(false, { TRAINER }, { HIDE }))
    H.eq(Count(tt), 0, "nothing from a vendor: no line")
end)

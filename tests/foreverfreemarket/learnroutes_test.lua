-- ForeverFreeMarket trade/sources/, trade/QuestieVendors.lua, trade/calc/, ui/table, ui/RowTips.lua: a recipe whose
-- plan a vendor sells for items or a currency (FRV-533), and one whose plan only drops (FRV-535).
-- Rules:
--   * a vendor's recipe item with a cost list ({ { item, amount } }) is a way to learn: costs = { { name, n, key } },
--     key when the name is a known item, its gold part apart (gold), no price of its own; a cost the list does not say
--     whole makes no way; a gold-only one is as before, and only gold-only goods are vendor offers
--   * the pass prices it: its gold and each cost item bought on the AH in that number; when one of them cannot be bought
--     now (Merchant's Favor; totems only seen earlier, or too few listed) it has none: Learn's Cost names the cost, no
--     payback
--   * the standing its vendor asks for ("You must be Honored with the Magram Clan Centaur.") is the way's reputation: in
--     Where to get, and no pick while you lack it
--   * Learn's way: one your reputation allows, then one with a price now, then a place before the AH, then the cheapest
--   * a recipe of a pattern item the client's data knows gets a way of the kind drop from QuestieDB (mobs, objects,
--     quests, each with its zone) only when it has no other way: no price, the skill of the client's data. Not for the
--     spells from 100,000 to 1,200,000 (another game version's), a mob or an object without a spawn, or a quest of the
--     other faction; of two recipes for one product the one with another way is the row
--   * its text: "drops from A (Zone)", "drops from A and B", "drops from A, B and N more", "quest: Name (Zone)"
--   * Track leads to the first mob's spot; without QuestieDB nothing changes
--   * Exclude BoP (FRV-1282, Learn's filter, on by default) leaves out a recipe whose pattern only drops and binds when
--     picked up; not one a trainer, a vendor or the AH teaches, one a quest gives too, or one that binds later or whose
--     binding is not known. The footer counts the rows it alone leaves out
--   * with other players' counts (FRV-799, trade/FarmPlayers.lua) Learn shows the mobs they saw drop it first, the best
--     chance on top, with "1 in N kills", the corpses it rests on and the time for one; Picks' words stay QuestieDB's
--   * a trainer or vendor that serves only the other faction (FRV-898) is no way to learn, for Learn, Track and Level up
--     alike; one without a faction, of your own, or that serves both is. Trade Contacts save the last visitor's faction,
--     so a neutral NPC is told by QuestieDB, else by its reaction to the visitor or its town; none in the other's cities
--   * the row tooltips of Items (FRV-800, FM.ItemDrops): the three best mobs with a chance and how many others have one, over
--     20 mobs "drops widely"; nothing for an item without a mob with a chance

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "trade/sources/", "trade/SkillUpData.lua", "trade/PatternData.lua", "trade/SkillUp.lua", "trade/QuestieVendors.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE }
local FARM_FILES = {} -- with the reader of other players' counts and the Farm tab
for i, file in ipairs(FILES) do FARM_FILES[i] = file end
for i, file in ipairs({ "trade/FarmPlayers.lua", "trade/FarmAreas.lua", "trade/FarmQuestie.lua", "trade/Farm.lua" }) do table.insert(FARM_FILES, #FILES - 1 + i, file) end
local TOTEM = "254432"

local function Plain(text) return text and (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- The pattern items as ForeverArtisan_Contacts saves them at a vendor
local function Plans(id, name, skill, cost, copper, rep)
    return { itemId = id, type = "Recipe", name = "Plans: " .. name, priceCopper = copper or 0, cost = cost,
        requires = { "Requires Blacksmithing (" .. skill .. ")" },
        tooltip = { "Plans: " .. name, "Use: Teaches you how to craft " .. name .. ".", "Requires Blacksmithing (" .. skill .. ")",
            rep } }
end
local FAVOR = { { item = "Merchant's Favor", amount = 30 } }
local TOTEMS = { { item = "Carved Centaur Totem", amount = 15 } }
local BELT, BELT_PLANS, BELT_SPELL = "250514", 251366, 1252263 -- Guard's Chain Belt (Copper Bar, ...)
local CHEST, CHEST_PLANS, CHEST_SPELL = "2864", 2881, 2667 -- Runed Copper Breastplate

-- A blacksmith at 120 (cap 150). opts: goods (Stondry Darkhammer's items), more (another vendor's), recipes (its list
-- in ForeverArtisan), qdb ({ items, npcs, objects, quests } of a QuestieDB stub), faction, names (more known items),
-- players ({ [NPC ID] = a mob of Forever Drop Tables Data }), contacts (more entries of Trade Contacts)
local function Load(opts)
    opts = opts or {}
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", opts.players and FARM_FILES or FILES)
    if opts.players then
        env.DropTablesData = { format = 1, mobs = opts.players, GetMob = function(id) return opts.players[id] end }
    end
    FM.InitializeSavedData()
    FM.SuffixUnknown = function() return false end
    env.UnitFactionGroup = function() return opts.faction or "Alliance" end
    env.C_Item = { GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end }
    env.C_TooltipInfo = { GetItemByID = function() return nil end }
    FM.R().names[TOTEM] = "Carved Centaur Totem"
    for key, name in pairs(opts.names or {}) do FM.R().names[key] = name end
    env.ForeverArtisanBlacksmithingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 120, skillMax = 150,
        recipes = opts.recipes or {
            ["Guard's Chain Belt"] = { id = BELT_SPELL, itemId = 250514, learned = false, grayAt = 125,
                reagents = { { id = 2840, name = "Copper Bar", n = 12 } } },
            ["Runed Copper Breastplate"] = { id = CHEST_SPELL, itemId = 2864, learned = false, grayAt = 135,
                reagents = { { id = 2840, name = "Copper Bar", n = 12 } } } } } } }
    local entries = {
        v1 = { kind = "vendor", name = "Stondry Darkhammer", subzone = "Three Corners", zone = "Redridge Mountains",
            mapID = 1433, x = 10.5, y = 74.5, items = opts.goods or {} },
        v2 = { kind = "vendor", name = "Gorhak", zone = "Desolace", mapID = 1443, x = 66.2, y = 79.3, items = opts.more or {} },
    }
    if opts.trainer then
        entries.t1 = { kind = "trainer", name = "Smith Argus", zone = "Elwynn Forest", mapID = 1429, x = 41, y = 65,
            skills = { { name = opts.trainer, skillReq = "Blacksmithing 80", priceCopper = 400, status = "available" } } }
    end
    for key, entry in pairs(opts.contacts or {}) do entries[key] = entry end
    env.ForeverArtisanContactsDB = { entries = entries }
    local areas = { [976] = "Gadgetzan", [349] = "Wildhammer Keep", [1581] = "The Deadmines", [10] = "Duskwood", [40] = "Westfall", [267] = "Hillsbrad Foothills" }
    local cities = { [1414] = { name = "Kalimdor", mapType = 2, parentMapID = 0 },
        [1454] = { name = "Orgrimmar", mapType = 3, parentMapID = 1414 } }
    env.C_Map = { GetMapInfo = function(map)
            if cities[map] then return cities[map] end
            return areas[map - 5000] and { name = areas[map - 5000], mapType = map == 6581 and 4 or 3 } or nil
        end,
        GetAreaInfo = function(area) return areas[area] end }
    env.QuestieLoader = { ImportModule = function() return {
        IsDungeonZone = function(area) return area == 1581 or area == 1585 end,
        GetNPC = function(_, id) return opts.qdb and opts.qdb.npcs and opts.qdb.npcs[id] end,
        GetUiMapIdByAreaId = function(_, area) return areas[area] and area ~= 1581 and area + 5000 or nil end,
        GetLocalizedDungeonName = function(_, area) return area == 1585 and "Blackrock Depths" or nil end } end }
    if opts.qdb then
        local function Entity(rows)
            rows = rows or {}
            local ids = {}
            for id in pairs(rows) do ids[#ids + 1] = id end
            table.sort(ids)
            return setmetatable({ GetAllIds = function() return ids end }, { __index = function(_, field)
                return function(id) return rows[id] and rows[id][field] end
            end })
        end
        env.LibQuestieDB = { RequireContract = function() return true end, Item = Entity(opts.qdb.items),
            Npc = Entity(opts.qdb.npcs), Object = Entity(opts.qdb.objects), Quest = Entity(opts.qdb.quests),
            Enum = { factionRaceMasks = { Alliance = 77, Horde = 178 } } }
    end
    return FM, env
end

local function Sources(FM, env)
    FM.BuildSources()
    env.FlushTimers()
    return FM.BuildSources()
end

local function Routes(FM, env, product)
    local sources = Sources(FM, env)
    local craft = sources.byKey[product]
    for _, c in ipairs(sources.later) do
        if not craft and c.key == product then craft = c end
    end
    return craft and craft.learnAll or nil, craft
end

-- The whole pass at these prices ({ [key] = copper }, 100 units each; { copper, units }), its Learn rows by product
local function Pass(FM, env, prices)
    local B = require("fixtures").Base36
    local fp = {}
    -- a snapshot's entry holds the units listed and their price together
    for key, v in pairs(prices) do
        local copper, units = type(v) == "table" and v[1] or v, type(v) == "table" and v[2] or 100
        fp[key] = ":" .. B(units) .. ":" .. B(copper * units) .. ":3"
    end
    FM.R().last = { t = env.clock, fp = fp }
    FM.RunSliced = function(list, _, fn, done)
        for i, v in ipairs(list) do fn(v, i) end
        if done then done() end
    end
    Sources(FM, env)
    FM.RequestPass("refresh")
    env.FlushTimers()
    H.eq(FM.trade.err, nil, "the pass ran through")
    local rows = {}
    for _, row in ipairs(FM.trade.learn or {}) do rows[row.key] = row end
    return rows
end

-- The lines of a row's Learn it section
local function Tip(FM, row)
    local lines = {}
    local tt = { AddLine = function(_, l) lines[#lines + 1] = Plain(l) end }
    FM.TipLearn(tt, row)
    return table.concat(lines, "\n")
end

local function Has(text, part, what)
    H.eq(text:find(part, 1, true) ~= nil, true, what .. ": '" .. part .. "' in\n" .. text)
end

---------------------------------------------------------------- paid in items or a currency (FRV-533)

H.test("learn routes: a vendor paid in items or a currency is a way to learn, its costs next to its gold", function()
    local FM, env = Load({ goods = { Plans(BELT_PLANS, "Guard's Chain Belt", 45, FAVOR),
        Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, TOTEMS, 500) } })
    local belt = Routes(FM, env, BELT)
    H.eq(belt and #belt, 1, "Guard's Chain Belt: one way")
    H.same({ belt[1].kind, belt[1].npc, belt[1].price, belt[1].gold, belt[1].unvisited }, { "vendor", "Stondry Darkhammer", nil, 0, nil },
        "Stondry Darkhammer, no price, no gold")
    H.same(belt[1].costs, { { name = "Merchant's Favor", n = 30 } }, "30 Merchant's Favor, no item")
    H.eq(FM.RouteCostsText(belt[1]), "30 Merchant's Favor", "its text")
    local chest = Routes(FM, env, CHEST)
    H.same(chest[1].costs, { { name = "Carved Centaur Totem", n = 15, key = TOTEM } }, "15 totems, an item")
    H.same({ chest[1].price, chest[1].gold }, { nil, 500 }, "5s of gold on top")
    H.eq(Plain(FM.RouteCostsText(chest[1])), "15 Carved Centaur Totem and 5s 0c", "the text names both")
    H.eq(next(FM.BuildSources().vendors), nil, "no vendor offer: only goods for gold alone are")
end)

H.test("learn routes: a vendor paid in gold alone is as before, an unreadable cost makes no way", function()
    local FM, env = Load({ goods = { Plans(BELT_PLANS, "Guard's Chain Belt", 45, "30 Favor"),
        Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, nil, 500) } })
    local chest = Routes(FM, env, CHEST)
    H.same({ chest[1].price, chest[1].costs, chest[1].gold }, { 500, nil, nil }, "5s, no costs")
    H.eq(FM.RouteCostsText(chest[1]), nil, "no text")
    H.eq(FM.BuildSources().vendors[tostring(CHEST_PLANS)].best.unit, 500, "and a vendor offer")
    H.eq(Routes(FM, env, BELT), nil, "a cost that is no list: no way, as before")
    H.eq(FM.VendorCosts({ { item = "Honor Points", amount = 100 }, { amount = 5 } }), nil, "one cost without a name: none at all")
    H.eq(FM.VendorCosts({ { item = "Honor Points" } }), nil, "without an amount: none")
end)

H.test("learn routes: the pass prices a plan paid in items, one paid in Merchant's Favor keeps its words", function()
    local FM, env = Load({ goods = { Plans(BELT_PLANS, "Guard's Chain Belt", 45, FAVOR) },
        more = { Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, TOTEMS, 500) } })
    local rows = Pass(FM, env, { ["2840"] = 10, [TOTEM] = 200, [CHEST] = 10000, [BELT] = 10000 })
    local chest, belt = rows[CHEST], rows[BELT]
    H.eq(chest.learnCost, 15 * 200 + 500, "15 totems at 2s and 5s of gold")
    H.eq(Plain(FM.TableLearnCostCell(chest)), "35s 00c", "Learn's Cost")
    Has(Tip(FM, chest), "35s 00c (15 Carved Centaur Totem and 5s 0c)  Gorhak, Desolace (66.2, 79.3), skill", "the tooltip")
    H.eq(chest.payback ~= nil, true, "and it pays back")
    H.same(FM.ShoppingList("craft", chest), { TOTEM, "2840" }, "a click searches the totems, then the materials")
    H.eq(belt.learnCost, nil, "no price for Merchant's Favor")
    H.eq(FM.TableLearnCostCell(belt), "30 Merchant's Favor", "Learn's Cost names it")
    H.eq(Plain(FM.TableWhereCell(belt)), "Stondry Darkhammer, Three Corners, Redridge Mountains", "Where to get, no 'not visited yet'")
    H.eq(Plain(FM.TablePaybackCell(belt)), "?", "no payback")
    Has(Tip(FM, belt), "Vendor:  30 Merchant's Favor  Stondry Darkhammer", "the tooltip")
    -- the totem not on the AH now: the row names the totems
    rows = Pass(FM, env, { ["2840"] = 10, [CHEST] = 10000, [BELT] = 10000 })
    H.eq(rows[CHEST].learnCost, nil, "no totem listed: no price")
    H.eq(Plain(FM.TableLearnCostCell(rows[CHEST])), "15 Carved Centaur Totem and 5s 0c", "its costs")
end)

H.test("learn routes: totems only seen earlier, or fewer listed than the vendor asks for, give no price", function()
    local FM, env = Load({ goods = { Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, TOTEMS) } })
    local function Row(totem)
        return Pass(FM, env, { ["2840"] = 10, [TOTEM] = totem, [CHEST] = 10000 })[CHEST]
    end
    H.eq(Row({ 200, 15 }).learnCost, 3000, "15 listed: 30s")
    local few = Row({ 200, 14 })
    H.same({ few.learnCost, Plain(FM.TableLearnCostCell(few)) }, { nil, "15 Carved Centaur Totem" }, "14 listed: too few")
    FM.LastPrice = function(key) return key == TOTEM and 200 or nil end -- an earlier scan listed them
    local old = Row(nil)
    H.same({ old.learnCost, Plain(FM.TableLearnCostCell(old)) }, { nil, "15 Carved Centaur Totem" }, "none listed now")
    H.same({ old.learnItems, FM.ShoppingList("craft", old)[1] }, { nil, "2840" }, "no totem to search for")
end)

H.test("learn routes: the standing Gorhak asks for is the way's reputation, met or not", function()
    local HONORED = "You must be Honored with the Magram Clan Centaur."
    local function Row(reaction, more)
        local FM, env = Load({ more = { Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, TOTEMS, nil, HONORED) },
            goods = more })
        env.C_Reputation = { GetNumFactions = function() return 1 end, GetFactionDataByIndex = function()
            return { name = "Magram Clan Centaur", factionID = 93, reaction = reaction, isHeader = false } end }
        local row = Pass(FM, env, { ["2840"] = 10, [TOTEM] = 200, [CHEST] = 10000 })[CHEST]
        return row, FM
    end
    local row, FM = Row(4)
    local asked = { faction = "Magram Clan Centaur", standing = 6, vendor = true }
    H.same(row.route.repReq, asked, "Honored with the Magram, Gorhak's own condition")
    H.same(FM.RouteRepLocked(row.craft, row.route), asked, "Neutral: not met")
    H.same(FM.CraftRep(row.craft), asked, "the recipe's, his is the only way")
    H.eq(Plain(FM.TableWhereCell(row)), "Gorhak, Desolace, needs Honored with Magram Clan Centaur (you are Neutral)",
        "Where to get says so")
    row, FM = Row(6)
    H.eq(FM.RouteRepLocked(row.craft, row.route), nil, "Honored: met")
    H.eq(Plain(FM.TableWhereCell(row)), "Gorhak, Desolace", "only the place")
    -- another vendor of the same plans without it: not locked, and first also at a higher price
    row, FM = Row(4, { Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, nil, 9000) })
    H.same({ row.route.npc, row.learnCost }, { "Stondry Darkhammer", 9000 }, "a way you can use beats a cheaper locked one")
    H.eq(FM.CraftRep(row.craft), nil, "the recipe asks for none")
end)

H.test("the pattern on the AH: listed whatever way is the cheapest, the cheaper one named, the costs as before (FRV-1333)", function()
    local KEY = tostring(CHEST_PLANS)
    local PRICES = { ["2840"] = 10, [CHEST] = 10000, [KEY] = 900 }
    local function Row(opts, prices)
        opts.names = { [KEY] = "Plans: Runed Copper Breastplate" }
        local FM, env = Load(opts)
        return Pass(FM, env, prices or PRICES)[CHEST], FM
    end
    local function At(copper) return { goods = { Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, nil, copper) } } end
    -- the vendor cheaper
    local row, FM = Row(At(500))
    local list = FM.ShoppingList("craft", row)
    H.same({ list[1], list[2], #list }, { KEY, "2840", 2 }, "the plans first, then the material")
    H.eq(list.pattern.key, KEY, "told apart from the materials")
    H.same({ list.pattern.cheaper.who, list.pattern.cheaper.price }, { "Stondry Darkhammer (Redridge Mountains) sells it for", 500 }, "who is cheaper")
    H.same({ row.learnCost, row.learnAH }, { 500, nil }, "the cost counts the vendor")
    -- held: in the bags, the mailbox; the cost stays
    local units, mail = 1, 0
    FM.Owned = function(key) local n = key == KEY and units or 0 return n, n, 0, n end
    FM.InMail = function(key) return key == KEY and mail or 0 end
    H.same(FM.ShoppingList("craft", row), { "2840" }, "in the bags: only the material")
    H.eq(select(2, FM.PatternHeld(row.craft)), "Plans: Runed Copper Breastplate in your bags", "where it is")
    units, mail = 0, 1
    H.same(FM.ShoppingList("craft", row), { "2840" }, "in the mailbox too")
    H.eq(select(2, FM.PatternHeld(row.craft)), "Plans: Runed Copper Breastplate in your mailbox", "where it is")
    H.eq(row.learnCost, 500, "its cost as before")
    -- a trainer cheaper
    local taught = At(500)
    taught.trainer = "Runed Copper Breastplate"
    row, FM = Row(taught)
    list = FM.ShoppingList("craft", row)
    H.same({ list[1], list.pattern.cheaper.who, list.pattern.cheaper.price }, { KEY, "Smith Argus (Elwynn Forest) teaches it for", 400 }, "a trainer cheaper")
    -- the AH the cheapest: nobody named
    row, FM = Row(At(5000))
    list = FM.ShoppingList("craft", row)
    H.same({ list[1], list[2], list.pattern.cheaper }, { KEY, "2840", nil }, "the AH cheaper")
    H.same({ row.learnCost, row.learnAH }, { 900, KEY }, "its cost")
    -- none on the AH now; a learned recipe
    row, FM = Row(At(500), { ["2840"] = 10, [CHEST] = 10000 })
    list = FM.ShoppingList("craft", row)
    H.same({ list[1], #list, list.pattern }, { "2840", 1, nil }, "no plans listed")
    row, FM = Row(At(500))
    row.learned = true
    H.same(FM.ShoppingList("craft", row), { "2840" }, "a learned recipe")
end)

H.test("learn routes: a way with a price is Learn's before one paid in Merchant's Favor, also the AH", function()
    local goods = { Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, FAVOR) }
    local prices = { ["2840"] = 10, [CHEST] = 10000, [tostring(CHEST_PLANS)] = 900 }
    local FM, env = Load({ goods = goods, more = { Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, nil, 500) } })
    local row = Pass(FM, env, prices)[CHEST]
    H.same({ row.route.npc, row.learnCost }, { "Gorhak", 500 }, "Gorhak's 5s")
    local place, why = FM.TrackTarget(CHEST)
    H.same({ place.npc, why }, { "Gorhak", "learn" }, "Track leads there too")
    FM, env = Load({ goods = goods, names = { [tostring(CHEST_PLANS)] = "Plans: Runed Copper Breastplate" } })
    row = Pass(FM, env, prices)[CHEST]
    H.same({ row.route.kind, row.learnCost }, { "ah", 900 }, "the plans on the AH")
    -- not on the AH now: neither has a price, the vendor is the place to go
    prices[tostring(CHEST_PLANS)] = nil
    row = Pass(FM, env, prices)[CHEST]
    H.same({ row.route.kind, FM.TableLearnCostCell(row) }, { "vendor", "30 Merchant's Favor" }, "the vendor and its cost")
end)

---------------------------------------------------------------- the other faction's trainers and vendors (FRV-898)

-- A trainer of the breastplate as Trade Contacts save it; more: its other fields
local function Trainer(name, price, more)
    local entry = { kind = "trainer", name = name, zone = "Tanaris",
        skills = { { name = "Runed Copper Breastplate", skillReq = "Blacksmithing 80", priceCopper = price, status = "available" } } }
    for k, v in pairs(more or {}) do entry[k] = v end
    return entry
end
-- A vendor of its plans
local function Seller(name, price, more)
    local entry = Trainer(name, 0, more)
    entry.kind, entry.skills, entry.items = "vendor", nil, { Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, nil, price) }
    return entry
end
-- Who teaches the breastplate with these contacts, by name
local function Teachers(contacts, qdb, faction)
    local FM, env = Load({ contacts = contacts, qdb = qdb, faction = faction })
    local out = {}
    for i, route in ipairs(Routes(FM, env, CHEST) or {}) do out[i] = route.npc or route.where end
    table.sort(out)
    return out, FM
end

H.test("other faction: its trainers and vendors are no way to learn, your own and those without a faction are", function()
    local contacts = { a = Trainer("Horde Smith", 100, { faction = "Horde" }), b = Seller("Horde Vendor", 100, { faction = "Horde", reaction = 5 }),
        c = Trainer("Alliance Smith", 400, { faction = "Alliance", mapID = 5010, x = 41, y = 65 }), d = Seller("Alliance Vendor", 500, { faction = "Alliance" }),
        e = Trainer("Old Smith", 600), f = Seller("Old Vendor", 700) }
    H.same(Teachers(contacts), { "Alliance Smith", "Alliance Vendor", "Old Smith", "Old Vendor" }, "for an Alliance character")
    H.same(Teachers(contacts, nil, "Horde"), { "Horde Smith", "Horde Vendor", "Old Smith", "Old Vendor" }, "for a Horde one")
    -- the row, its price, Track and Level up's way are of the ways left
    local FM, env = Load({ contacts = contacts, names = { [CHEST] = "Runed Copper Breastplate" } })
    local row = Pass(FM, env, { ["2840"] = 10, [CHEST] = 10000 })[CHEST]
    H.same({ row.route.npc, row.learnCost }, { "Alliance Smith", 400 }, "Learn: not the cheaper Horde ones")
    H.eq(FM.TrackTarget(CHEST).npc, "Alliance Smith", "Track")
    H.eq(#row.craft.learnAll, 4, "Level up reads the same ways")
end)

H.test("other faction: only its contacts known: the trainer counts as not opened", function()
    local names, FM = Teachers({ a = Trainer("Horde Smith", 100, { faction = "Horde" }), b = Seller("Horde Vendor", 100, { faction = "Horde" }) })
    H.same(names, {}, "no way")
    H.eq(FM.VisitsKnown().trainers, false, "Learn's empty text still says to open a trainer")
end)

H.test("other faction: an NPC both sides can use stays, whoever opened it last", function()
    local function One(more, friendly)
        more.faction, more.npcId = "Horde", 7
        local qdb = friendly and { npcs = { [7] = { name = "Goblin", friendlyToFaction = friendly } } } or nil
        local trainer, vendor = Teachers({ a = Trainer("Goblin", 100, more) }, qdb), Teachers({ a = Seller("Goblin", 100, more) }, qdb)
        H.eq(#trainer, #vendor, "trainer and vendor alike")
        return #trainer == 1
    end
    H.eq(One({ reaction = 5 }, "AH"), true, "QuestieDB: friendly to both")
    H.eq(One({ reaction = 4, subzone = "Gadgetzan" }, "H"), false, "QuestieDB: the Horde's, whatever else speaks for it")
    H.eq(One({ reaction = 5, mapID = 1454 }, "AH"), false, "a neutral one in Orgrimmar is out of reach")
    H.eq(One({ reaction = 4, mapID = 1454 }), false, "without QuestieDB too")
    H.eq(One({ reaction = 4 }), true, "Neutral to its visitor")
    H.eq(One({ reaction = 4, subzone = "Wildhammer Keep" }), false, "a faction's own place that starts at Neutral")
    H.eq(One({ reaction = 4, subzone = "Wildhammer Keep" }, "AH"), true, "QuestieDB knows better there too")
    H.eq(One({ reaction = 5, subzone = "Gadgetzan" }), true, "in a neutral town")
    H.eq(One({ reaction = 5, subzone = "Razor Hill" }), false, "nothing says it is neutral")
end)

H.test("other faction: a recipe learned already stays a craft when only its vendor's lines tell of it", function()
    local chest = Seller("Horde Vendor", 100, { faction = "Horde" })
    chest.items[1].tooltip[4] = "Copper Bar (12)"
    local FM, env = Load({ contacts = { a = chest }, recipes = { ["Guard's Chain Belt"] = { id = BELT_SPELL, itemId = 250514,
        learned = true, reagents = { { id = 2840, n = 12 } } } } })
    H.eq(Routes(FM, env, CHEST), nil, "not learned: no way, no row")
    env.C_TooltipInfo = { GetItemByID = function(id)
        return { lines = { { leftText = id == CHEST_PLANS and "Already known" or "?" } } } end }
    FM.sources = nil
    local _, craft = Routes(FM, env, CHEST)
    H.eq(craft and craft.learned, true, "learned from plans off the AH: still a craft")
end)

---------------------------------------------------------------- plans that only drop (FRV-535)

-- QuestieDB's rows: the two plans drop from these NPCs, objects and quests
local GILNID = { name = "Gilnid", zoneID = 1581, spawns = { [1581] = { { -1, -1 } } } }
local GHOUL = { name = "Flesh Eater", zoneID = 10, spawns = { [10] = { { 23.5, 35.1 }, { 24, 36 } } } }
local function Qdb(item, npcs, objects, quests)
    item.class, item.subClass = 9, 4
    item.name = item.name or "Plans: Runed Copper Breastplate"
    return { items = { [item.id or CHEST_PLANS] = item }, npcs = npcs, objects = objects, quests = quests }
end

H.test("drop routes: a plan nothing teaches names what drops it, at the skill of the client's data", function()
    local FM, env = Load({ qdb = Qdb({ npcDrops = { 1763 } }, { [1763] = GILNID }) })
    local routes, craft = Routes(FM, env, CHEST)
    H.eq(routes and #routes, 1, "one way")
    H.same({ routes[1].kind, routes[1].price, routes[1].req, routes[1].est, routes[1].where, craft.drop },
        { "drop", nil, 55, nil, "drops from Gilnid (The Deadmines)", true }, "a drop, no price, skill 55")
    H.eq(routes[1].mapID, nil, "an instance's spawn has no spot: no Track")
    local row = Pass(FM, env, { ["2840"] = 10, [CHEST] = 10000 })[CHEST]
    H.eq(Plain(FM.TableWhereCell(row)), "drops from Gilnid (The Deadmines)", "Where to get")
    H.eq(Plain(FM.TableLearnCostCell(row)), "?", "Cost")
    Has(Tip(FM, row), "Drops from:  Gilnid, The Deadmines  skill 55", "the tooltip")
    H.eq(FM.TrackTarget(CHEST), nil, "nothing to track")
end)

H.test("drop routes: two sources, more than two, a quest, and both", function()
    local npcs, many = { [1763] = GILNID, [3] = GHOUL }, {}
    for id = 100, 139 do
        many[#many + 1] = id
        npcs[id] = { name = "Mob " .. id, spawns = { [10] = { { 10, 10 } } } }
    end
    local chests = { [1] = { name = "Battered Chest", spawns = { [40] = { { 1, 2 } } } },
        [2] = { name = "Battered Chest", spawns = { [40] = { { 3, 4 } } } } }
    local quests = { [564] = { name = "Costly Menace", zoneOrSort = 267, requiredRaces = 77 },
        [565] = { name = "Horde's Menace", zoneOrSort = 267, requiredRaces = 178 } }
    local function Route(item)
        local FM, env = Load({ qdb = Qdb(item, npcs, chests, quests) })
        local routes = Routes(FM, env, CHEST)
        return routes and routes[1], FM
    end
    H.eq(Route({ npcDrops = { 3, 1763 } }).where, "drops from Flesh Eater and Gilnid", "two")
    H.eq(Route({ npcDrops = { 3 }, objectDrops = { 1, 2 } }).where, "drops from Flesh Eater and Battered Chest",
        "two chests of one name in one zone are one")
    local route, FM = Route({ npcDrops = many })
    H.eq(route.where, "drops from Mob 100, Mob 101 and 38 more", "40 mobs")
    H.same({ #route.sources.list, route.sources.more }, { 5, 35 }, "five by name, the rest counted")
    local tip = Tip(FM, { key = CHEST, craft = { learnAll = { route }, skillNow = 10 } })
    Has(tip, "Drops from:  Mob 104, Duskwood", "the tooltip lists five")
    Has(tip, "and 35 more", "and counts the rest")
    H.eq(Route({ questRewards = { 564 } }).where, "quest: Costly Menace (Hillsbrad Foothills)", "a quest")
    H.eq(Route({ questRewards = { 565 } }), nil, "the other faction's quest is no way")
    H.eq(Route({ npcDrops = { 3 }, questRewards = { 564, 565 } }).where,
        "drops from Flesh Eater (Duskwood); or quest: Costly Menace (Hillsbrad Foothills)", "both")
end)

H.test("drop routes: none for a mob without a spawn, another game version's spell, or without QuestieDB", function()
    local npcs = { [1763] = GILNID, [5] = { name = "Grand Crusader Caldoran", zoneID = 16236 },
        [6] = { name = "Ambassador Flamelash", spawns = { [1585] = { { -1, -1 } } } } }
    local FM, env = Load({ qdb = Qdb({ npcDrops = { 5 } }, npcs) })
    H.eq(Routes(FM, env, CHEST), nil, "nowhere in the world: no row")
    FM, env = Load({ qdb = Qdb({ npcDrops = { 5, 6 } }, npcs) })
    H.eq(Routes(FM, env, CHEST)[1].where, "drops from Ambassador Flamelash (Blackrock Depths)",
        "a dungeon the client does not name: Questie's name")
    local tempest = { ["Tempest Gauntlets"] = { id = 461737, itemId = 227870, learned = false, grayAt = 335,
        reagents = { { id = 2840, n = 1 } } } }
    FM, env = Load({ recipes = tempest, qdb = Qdb({ id = 228313, name = "Plans: Tempest Gauntlets", npcDrops = { 1763 } }, npcs) })
    H.eq(Routes(FM, env, "227870"), nil, "spell 461737: no row")
    FM, env = Load()
    H.eq(Routes(FM, env, CHEST), nil, "no QuestieDB: no row, as before")
end)

H.test("drop routes: only for a recipe without another way; an unlisted recipe is built from the client's data", function()
    local npcs = { [3] = GHOUL, [7] = { name = "Vendor Vic", friendlyToFaction = "A", spawns = { [40] = { { 5, 6 } } } } }
    local qdb = Qdb({ npcDrops = { 3 } }, npcs)
    local function Kinds(opts)
        opts.qdb = opts.qdb or qdb
        local FM, env = Load(opts)
        local out = {}
        for i, route in ipairs(Routes(FM, env, CHEST) or {}) do out[i] = route.kind .. (route.unvisited and " unvisited" or "") end
        return table.concat(out, ", ")
    end
    H.eq(Kinds({}), "drop", "nothing else")
    H.eq(Kinds({ trainer = "Runed Copper Breastplate" }), "trainer", "a trainer")
    H.eq(Kinds({ goods = { Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, nil, 500) } }), "vendor", "a vendor")
    H.eq(Kinds({ goods = { Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, FAVOR) } }), "vendor", "one paid in Favor")
    H.eq(Kinds({ names = { [tostring(CHEST_PLANS)] = "Plans: Runed Copper Breastplate" } }), "ah", "its plans seen on the AH")
    H.eq(Kinds({ qdb = Qdb({ npcDrops = { 3 }, vendors = { 7 } }, npcs) }), "vendor unvisited", "a vendor not visited yet")
    local FM, env = Load({ recipes = { ["Guard's Chain Belt"] = { id = BELT_SPELL, itemId = 250514, learned = true,
        reagents = { { id = 2840, n = 12 } } } }, qdb = qdb })
    local routes, craft = Routes(FM, env, CHEST)
    H.same({ routes[1].kind, craft.fromPattern, craft.learned, #craft.reagents }, { "drop", true, false, 3 },
        "not in ForeverArtisan's list: built from the client's data")
end)

H.test("drop routes: of two recipes for one product the one with another way is the row", function()
    local function Recipe(spell) return { id = spell, itemId = 2864, learned = false, reagents = { { id = 2840, n = spell == CHEST_SPELL and 12 or 5 } } } end
    local FM, env = Load({ trainer = "Other Breastplate", qdb = Qdb({ npcDrops = { 3 } }, { [3] = GHOUL }),
        recipes = { ["Runed Copper Breastplate"] = Recipe(CHEST_SPELL), ["Other Breastplate"] = Recipe(99999) } })
    local routes, craft = Routes(FM, env, CHEST)
    H.same({ routes[1].kind, craft.recipe, craft.drop }, { "trainer", "Other Breastplate", nil }, "the trainer's recipe")
    H.eq(#FM.BuildSources().crafts, 1, "one row")
end)

---------------------------------------------------------------- Exclude BoP (FRV-1282)

H.test("exclude BoP: the client's data says which patterns bind when picked up", function()
    local FM = Load()
    H.same({ FM.PATTERN_BOP[19327], FM.PATTERN_BOP[279307], FM.PATTERN_BOP[18515], FM.PATTERN_BOP[CHEST_PLANS] },
        { true, true, true, nil }, "Timbermaw Brawlers, Wild Leather Armor Kit, Mongoose Boots; not a plan that is traded")
    for id in pairs(FM.PATTERN_BOP) do H.eq(FM.PATTERN_SPELL[id] ~= nil, true, "a pattern: " .. id) end
end)

H.test("exclude BoP: only a pattern that just drops and binds when picked up", function()
    local npcs = { [3] = GHOUL, [7] = { name = "Vendor Vic", friendlyToFaction = "A", spawns = { [40] = { { 5, 6 } } } } }
    for id = 100, 106 do npcs[id] = { name = "Mob " .. id, spawns = { [10] = { { 10, 10 } } } } end
    local quests = { [564] = { name = "Costly Menace", zoneOrSort = 267, requiredRaces = 77 },
        [565] = { name = "Horde's Menace", zoneOrSort = 267, requiredRaces = 178 } }
    local function Out(item, opts, binds)
        opts = opts or {}
        opts.qdb = Qdb(item, npcs, nil, quests)
        local FM, env = Load(opts)
        FM.PATTERN_BOP = { [CHEST_PLANS] = binds ~= false or nil }
        local _, craft = Routes(FM, env, CHEST)
        H.eq(craft ~= nil, true, "the recipe is there")
        return FM.BopDrop(craft)
    end
    H.eq(Out({ npcDrops = { 3 } }), true, "drops, binds when picked up")
    H.eq(Out({ npcDrops = { 3 } }, nil, false), false, "drops, binds later or not known")
    H.eq(Out({ npcDrops = { 3 } }, { trainer = "Runed Copper Breastplate" }), false, "a trainer")
    H.eq(Out({ npcDrops = { 3 } }, { goods = { Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, nil, 500) } }), false, "a vendor, for gold")
    H.eq(Out({ npcDrops = { 3 } }, { goods = { Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, FAVOR) } }), false, "for Merchant's Favor")
    H.eq(Out({ npcDrops = { 3 } }, { goods = { Plans(CHEST_PLANS, "Runed Copper Breastplate", 80, nil, 500,
        "Requires Timbermaw Hold - Honored") } }), false, "for a reputation (Timbermaw Brawlers)")
    H.eq(Out({ npcDrops = { 3 }, vendors = { 7 } }), false, "a vendor not visited yet")
    H.eq(Out({ npcDrops = { 3 } }, { names = { [tostring(CHEST_PLANS)] = "Plans: Runed Copper Breastplate" } }), false, "on the AH")
    H.eq(Out({ npcDrops = { 3 }, questRewards = { 564 } }), false, "a quest gives it too")
    H.eq(Out({ npcDrops = { 100, 101, 102, 103, 104, 105, 106 }, questRewards = { 564 } }), false, "a quest after the five sources shown")
    H.eq(Out({ npcDrops = { 3 }, questRewards = { 565 } }), true, "the other faction's quest gives you nothing")
    -- a recipe with two patterns, one of which can be traded
    local FM = Load()
    local function Two(ids) return { learned = false, drop = true, learnAll = { { kind = "drop", patterns = ids, sources = { list = {}, more = 0 } } } } end
    FM.PATTERN_BOP = { [1] = true, [2] = true }
    H.same({ FM.BopDrop(Two({ 1, 2 })), FM.BopDrop(Two({ 1, 3 })), FM.BopDrop(Two({})) }, { true, false, false }, "every pattern binds")
    local learned = Two({ 1 })
    learned.learned = true
    H.eq(FM.BopDrop(learned), false, "a recipe you know")
end)

H.test("exclude BoP: Learn leaves it out by default, the footer and the empty list say so; Craft never reads it", function()
    local FM, env = Load({ qdb = Qdb({ npcDrops = { 3 } }, { [3] = GHOUL }) })
    FM.PATTERN_BOP = { [CHEST_PLANS] = true }
    FM.IsExcluded = function() return false end
    FM.IsFavorite = function() return false end
    FM.GetSettings().tableNoOutliers = false
    local f = FM.FilterSet("learn")
    f.overSkill, f.overSkillCap = true, 999
    Pass(FM, env, { ["2840"] = 10, [CHEST] = 10000 })
    H.eq(FM.trade.learn[1] ~= nil and FM.trade.learn[1].key, CHEST, "the pass keeps it")
    FM.R().names[CHEST] = "Runed Copper Breastplate"
    local function Shown(search) return #FM.TableRowsOf("learn", search or "") end
    local function Footer(n) return Plain(FM.TableFooterText(n, "learn")) end
    H.eq(Shown(), 0, "left out")
    Has(Footer(0), "  ·  1 BoP drop hidden", "the footer")
    Has(FM.TableEmptyText("learn", 0), "hidden by your filters: Exclude BoP.", "the empty list")
    H.eq(Shown("runed"), 0, "searched by name: still left out")
    Has(FM.TableEmptyText("learn", 0), "Exclude BoP", "and the filter is named")
    -- another filter that leaves it out too: not counted
    f.learnProfitable = true
    FM.LearnPays = function() return false end
    H.eq(Shown(), 0, "Profitable leaves it out")
    H.eq(Footer(0):find("BoP", 1, true), nil, "only what it alone hides is counted")
    f.learnProfitable = false
    f.learnNoBop = false
    H.eq(Shown(), 1, "unchecked: there")
    H.eq(Footer(1):find("BoP", 1, true), nil, "nothing at 0")
end)

H.test("drop routes: Track leads to the first mob's spot and says what it drops", function()
    local FM, env = Load({ qdb = Qdb({ npcDrops = { 3 } }, { [3] = GHOUL }), names = { [CHEST] = "Runed Copper Breastplate" } })
    Pass(FM, env, { ["2840"] = 10, [CHEST] = 10000 })
    local place, why = FM.TrackTarget(CHEST)
    H.same({ place.npc, place.mapID, place.x, place.y, why }, { "Flesh Eater", 5010, 23.5, 35.1, "drop" }, "Flesh Eater in Duskwood")
    local arrow, said
    env.TomTom = { AddWaypoint = function(_, map, x, y, opts)
        arrow = { map, string.format("%.3f", x), string.format("%.3f", y), opts.title }
    end }
    FM.Print = function(text, value) said = Plain(text) .. " " .. Plain(value) end
    FM.TrackVendor(CHEST)
    H.same(arrow, { 5010, "0.235", "0.351", "Flesh Eater: drops the recipe of Runed Copper Breastplate" }, "the arrow")
    H.eq(said, "TomTom arrow to Flesh Eater (drops the recipe of Runed Copper Breastplate): Duskwood (23.5, 35.1)", "the chat line")
end)

---------------------------------------------------------------- other players' counts (FRV-799)

-- A mob that dropped the breastplate's plans for solo players, every kill left a corpse (made-up numbers)
local function Dropped(name, corpses, drops, map)
    return { name = name, maps = map and { [map] = corpses } or nil, buckets = { [1] = { kills = corpses, lootable = corpses, opened = corpses,
        money = {}, items = drops > 0 and { [CHEST_PLANS] = { drops = drops, qty = drops } } or {} } } }
end
-- 20 spawn points in Duskwood
local function Pack(name, extra)
    local spots = {}
    for i = 1, 20 do spots[i] = { 20 + i, 30 } end
    local npc = { name = name, zoneID = 10, spawns = { [10] = spots } }
    for k, v in pairs(extra or {}) do npc[k] = v end
    return npc
end
local PRICES = { ["2840"] = 10, [CHEST] = 10000 }
local CREDIT = "Drop chances from Forever Drop Tables, CC BY-SA 4.0"

H.test("drop chances: Where to get and the tooltip say 1 in N kills with its corpses, the time at the default pace and the credit", function()
    local FM, env = Load({ qdb = Qdb({ npcDrops = { 3 } }, { [3] = Pack("Flesh Eater") }), players = { [3] = Dropped("Flesh Eater", 100, 4) } })
    local row = Pass(FM, env, PRICES)[CHEST]
    H.eq(Plain(FM.TableWhereCell(row)), "drops from Flesh Eater (Duskwood, 1 in 25 kills)", "Where to get")
    H.eq(row.route.where, "drops from Flesh Eater (Duskwood)", "the way itself is QuestieDB's: Picks and the plan stay")
    H.same({ row.route.sources.list[1].chance, FM.UnpricedRouteText({ profName = "Blacksmithing" }, row.route) },
        { nil, "its plan only drops: Flesh Eater (Duskwood)" }, "Picks' reason too")
    local tip = Tip(FM, row)
    Has(tip, "Drops from:  Flesh Eater, Duskwood", "the mob")
    Has(tip, "1 in 25 kills, by 100 looted corpses of other players; about 25 minutes at Farm's default pace (60 kills an hour)", "its chance")
    Has(tip, CREDIT, "the credit")
    -- your pace where it stands: 60 kills in 30 minutes
    FM.R().farm = { cells = { [5010] = { ["1:1"] = { ["3"] = { k = 60, t = 1800 } } } } }
    Has(Tip(FM, row), "about 13 minutes at your pace there (120 kills an hour)", "yours")
    FM.R().farm.cells[5010]["1:1"]["3"].k = 600
    Has(Tip(FM, row), "about 6 minutes at 240 kills an hour, all its spawn points give", "no more than its 20 spawn points")
    -- off: exactly as without the AddOn
    FM.GetSettings().farmDropTables = false
    local plain, other = Load({ qdb = Qdb({ npcDrops = { 3 } }, { [3] = Pack("Flesh Eater") }) })
    local before = Pass(plain, other, PRICES)[CHEST]
    H.same({ Plain(FM.TableWhereCell(row)), Tip(FM, row) }, { Plain(plain.TableWhereCell(before)), Tip(plain, before) }, "the setting off")
    H.eq(Tip(plain, before):find("kills", 1, true), nil, "no chance without the AddOn")
end)

H.test("drop chances: 2 drops in 100 corpses and 3 in 15 name the mob without a number", function()
    for what, mob in pairs({ ["2 in 100"] = Dropped("Other Name", 100, 2), ["3 in 15"] = Dropped("Other Name", 15, 3) }) do
        local FM, env = Load({ qdb = Qdb({ npcDrops = { 1763 } }, { [3] = Pack("Flesh Eater"), [1763] = GILNID }), players = { [3] = mob } })
        local row = Pass(FM, env, PRICES)[CHEST]
        H.eq(Plain(FM.TableWhereCell(row)), "drops from Flesh Eater and Gilnid", what .. ": QuestieDB's name, first")
        local tip = Tip(FM, row)
        H.eq(tip:find("kills", 1, true), nil, what .. ": no number")
        Has(tip, CREDIT, what .. ": the counts named it")
    end
end)

H.test("drop chances: the best chance first, also a mob QuestieDB does not name, then QuestieDB's; five and how many more", function()
    local npcs, own = { [3] = Pack("Flesh Eater"), [50] = Pack("Unnamed") }, {}
    for id = 100, 139 do
        own[#own + 1] = id
        npcs[id] = { name = "Mob " .. id, spawns = { [10] = { { 10, 10 } } } }
    end
    local players = { [3] = Dropped("Flesh Eater", 100, 5), [50] = Dropped("Unnamed", 100, 10), [51] = Dropped("New Mob", 40, 1, 5040),
        [100] = Dropped("Mob 100", 100, 3), [120] = Dropped("Mob 120", 100, 4), [135] = Dropped("Mob 135", 100, 2), [101] = Dropped("Mob 101", 500, 0) }
    local FM, env = Load({ qdb = Qdb({ npcDrops = own }, npcs), players = players })
    local row = Pass(FM, env, PRICES)[CHEST]
    local shown, names = FM.DropSources(row.route), {}
    for i, s in ipairs(shown.list) do names[i] = s.name end
    H.same(names, { "Unnamed", "Flesh Eater", "Mob 120", "Mob 100", "Mob 135" }, "by chance, then the one without")
    H.eq(shown.more, 38, "43 mobs in all: QuestieDB's 40 and the three it does not name, each once")
    H.eq(Plain(FM.TableWhereCell(row)), "drops from Unnamed (1 in 10 kills), Flesh Eater (1 in 20 kills) and 41 more", "Where to get")
    Has(Tip(FM, row), "and 38 more", "the tooltip")
    H.same({ #row.route.sources.list, row.route.sources.more, row.route.sources.list[1].name }, { 5, 35, "Mob 100" }, "the way's own list is untouched")
    -- a mob only the counts know: their name and the map they killed it on
    FM, env = Load({ qdb = Qdb({ npcDrops = { 3 } }, npcs), players = { [51] = Dropped("New Mob", 40, 4, 5040), [52] = Dropped(nil, 40, 1) } })
    row = Pass(FM, env, PRICES)[CHEST]
    Has(Tip(FM, row), "Drops from:  New Mob, Westfall", "with the zone of its map")
    Has(Tip(FM, row), "Drops from:  NPC 52", "one without a name by its number")
    Has(Tip(FM, row), "Drops from:  Flesh Eater, Duskwood", "QuestieDB's after them")
end)

H.test("drop chances: a dungeon's mob and a rare have a chance and no time", function()
    local FM, env = Load({ qdb = Qdb({ npcDrops = { 1763 } }, { [1763] = GILNID, [4] = Pack("Old Rare", { rank = 4 }) }),
        players = { [1763] = Dropped("Gilnid", 100, 25), [4] = Dropped("Old Rare", 100, 20), [53] = Dropped("New Boss", 100, 10, 6581) } })
    local tip = Tip(FM, Pass(FM, env, PRICES)[CHEST])
    Has(tip, "1 in 4 kills, by 100 looted corpses of other players; a dungeon mob", "by QuestieDB's spawns")
    Has(tip, "1 in 5 kills, by 100 looted corpses of other players; a rare or a boss", "a rare")
    Has(tip, "New Boss, The Deadmines", "one only the counts know ...")
    Has(tip, "1 in 10 kills, by 100 looted corpses of other players; a dungeon mob", "... by its map")
    H.eq(tip:find("an hour", 1, true), nil, "no time")
end)

H.test("drop chances: Track leads to the likeliest mob, to QuestieDB's while that one has no spot", function()
    local npcs = { [3] = GHOUL, [1763] = GILNID, [9] = { name = "Wolf", spawns = { [40] = { { 5, 6 } } } } }
    local names = { [CHEST] = "Runed Copper Breastplate" }
    local FM, env = Load({ qdb = Qdb({ npcDrops = { 3 } }, npcs), names = names, players = { [9] = Dropped("Wolf", 100, 5) } })
    Pass(FM, env, PRICES)
    local place, why = FM.TrackTarget(CHEST)
    H.same({ place.npc, place.mapID, place.x, place.y, why }, { "Wolf", 5040, 5, 6, "drop" }, "the wolf of Westfall")
    FM, env = Load({ qdb = Qdb({ npcDrops = { 3 } }, npcs), names = names, players = { [1763] = Dropped("Gilnid", 100, 5) } })
    Pass(FM, env, PRICES)
    H.eq(FM.TrackTarget(CHEST).npc, "Flesh Eater", "Gilnid stands in a dungeon")
end)

---------------------------------------------------------------- the row tooltips of Items (FRV-800)

-- FM.ItemDrops as text: { "name, zone chance/corpses", ..., more = N, widely = N }
local function ItemDrops(FM, key)
    local drops = FM.ItemDrops(key)
    if not drops then return nil end
    local out = { more = drops.more, widely = drops.widely }
    for i, m in ipairs(drops.list) do out[i] = string.format("%s, %s %.3f/%d", m.name, tostring(m.zone), m.chance, m.corpses) end
    return out
end

H.test("item drops: the mobs with a chance in its order, under the floors none, nothing without the counts", function()
    local npcs = { [3] = GHOUL, [9] = { name = "Wolf", spawns = { [40] = { { 5, 6 } } } }, [10] = { name = "No Zone", spawns = { [77] = { { 5, 6 } } } } }
    local key = tostring(CHEST_PLANS)
    local players = { [3] = Dropped("English Ghoul", 100, 5), [9] = Dropped("Wolf", 100, 10), [4] = Dropped("Few Corpses", 19, 9), [5] = Dropped("Seen Twice", 100, 2) }
    local FM, env = Load({ qdb = Qdb({}, npcs), players = players })
    H.same(ItemDrops(FM, key), { "Wolf, Westfall 0.100/100", "Flesh Eater, Duskwood 0.050/100", more = 0 }, "QuestieDB's names, the best first")
    H.eq(FM.ItemDrops("2840"), nil, "an item nobody saw drop")
    FM.GetSettings().farmDropTables = false
    H.eq(FM.ItemDrops(key), nil, "the setting off")
    FM.GetSettings().farmDropTables = true
    env.DropTablesData = nil
    H.eq(FM.ItemDrops(key), nil, "without the AddOn")
    FM = Load({ qdb = Qdb({}, npcs), players = { [4] = players[4], [5] = players[5] } })
    H.eq(FM.ItemDrops(key), nil, "only mobs under the floors: nothing")
    -- a name or a zone one source lacks is the other's
    players = { [10] = Dropped("No Zone", 100, 10, 5040), [51] = Dropped("New Mob", 100, 9, 5010), [52] = Dropped(nil, 100, 8) }
    FM = Load({ qdb = Qdb({}, npcs), players = players })
    H.same(ItemDrops(FM, key), { "No Zone, Westfall 0.100/100", "New Mob, Duskwood 0.090/100", "NPC 52, nil 0.080/100", more = 0 }, "the counts' map and name")
    FM = Load({ players = players })
    H.same(ItemDrops(FM, key), { "No Zone, Westfall 0.100/100", "New Mob, Duskwood 0.090/100", "NPC 52, nil 0.080/100", more = 0 }, "without QuestieDB")
end)

H.test("item drops: three mobs and how many more, one of a name and zone once, over 20 mobs widely", function()
    local players = {}
    for id = 1, 20 do players[id] = Dropped("Mob " .. id, 100, id <= 5 and 50 - id or 1, 5040) end
    players[2].name = "Mob 1"
    local FM = Load({ players = players })
    local key = tostring(CHEST_PLANS)
    H.same(ItemDrops(FM, key), { "Mob 1, Westfall 0.490/100", "Mob 3, Westfall 0.470/100", "Mob 4, Westfall 0.460/100", more = 1 },
        "20 mobs: Mob 1 once, Mob 5 is the one more; the 15 without a chance are not counted")
    players[21] = Dropped("Mob 21", 100, 1, 5040)
    FM = Load({ players = players })
    H.same(ItemDrops(FM, key), { "Mob 1, Westfall 0.490/100", "Mob 3, Westfall 0.470/100", "Mob 4, Westfall 0.460/100", more = 0, widely = 21 }, "21: widely")
end)

---------------------------------------------------------------- Picks' reasons

H.test("learn routes: why Picks leaves such a recipe out, in the words of its profession", function()
    local FM = Load()
    local smith, cook = { profName = "Blacksmithing" }, { profName = "Cooking" }
    H.eq(FM.UnpricedRouteText(smith, { kind = "vendor", npc = "Stondry Darkhammer", costs = { { name = "Merchant's Favor", n = 30 } } }),
        "its plan costs 30 Merchant's Favor at Stondry Darkhammer", "Merchant's Favor")
    local gilnid = { kind = "npc", name = "Gilnid", zone = "The Deadmines" }
    local quest = { kind = "quest", name = "Costly Menace", zone = "Alterac Mountains" }
    H.eq(FM.UnpricedRouteText(smith, { kind = "drop", sources = { list = { gilnid }, more = 0 } }),
        "its plan only drops: Gilnid (The Deadmines)", "a drop")
    H.eq(FM.UnpricedRouteText(cook, { kind = "drop", sources = { list = { quest }, more = 0 } }),
        "its recipe only comes from a quest: Costly Menace (Alterac Mountains)", "a quest")
    H.eq(FM.UnpricedRouteText({ profName = "Tailoring" }, { kind = "drop", sources = { list = { gilnid, quest }, more = 0 } }),
        "its pattern only drops: Gilnid (The Deadmines); or quest: Costly Menace (Alterac Mountains)", "both")
end)

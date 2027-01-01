-- ForeverFreeMarket trade/Places.lua, trade/QuestieVendors.lua, trade/sources/: the vendor a plan's steps and the tooltips
-- name (FRV-649, FRV-650).
-- Rules:
--   * the nearest to the character that buys: one in its zone or city first, then its continent by the distance in the
--     world, then the others; its label is its subzone in the character's own zone (when you opened it), else its zone
--   * where you are is read once per plan pass (FM.VendorsNewPass) and when you come into another zone (FRV-1321): walking on
--     in a zone changes no step
--   * who sells: the vendors you opened (ForeverArtisan_Contacts) and QuestieDB's; one you opened that did not show the
--     item does not sell it, unless only a part of its list is saved (craftOnly, partial)
--   * never one of the other faction or in its cities, one whose faction you stand under Neutral with (one that sold to
--     this character does), one in a dungeon or a battleground, one there only during an event, one with limited stock
--   * the price is the vendor's own when you opened it, else the plan's; a vendor flip names none known to be dearer than
--     its plan's price (its own when all the others are), an offer with limited stock its own vendor
--   * a single vendor keeps its name, also without a place; else no place known = "at vendor"
--   * another character: the zone it was last in
--   * Track leads to the vendor the step names; an item only QuestieDB's vendors sell leads where it led before

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "trade/sources/", "trade/QuestieVendors.lua", "trade/Places.lua" }
local THREAD = "8343" -- Heavy Silken Thread

local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- The maps (mapType 2 continent, 3 zone, 4 dungeon, 5 micro, 6 battleground) and, for GetWorldPosFromMapPos, where each
-- lies: { world, x, y of its corner, its size in yards }
local MAPS = {
    [947] = { name = "Azeroth", mapType = 1, parentMapID = 946 },
    [1414] = { name = "Kalimdor", mapType = 2, parentMapID = 947 },
    [1415] = { name = "Eastern Kingdoms", mapType = 2, parentMapID = 947 },
    [1429] = { name = "Elwynn Forest", mapType = 3, parentMapID = 1415, at = { 0, 0, 0, 3000 } },
    [1453] = { name = "Stormwind City", mapType = 3, parentMapID = 1415, at = { 0, 0, 3000, 1000 } },
    [1436] = { name = "Westfall", mapType = 3, parentMapID = 1415, at = { 0, -3000, 0, 3000 } },
    [1426] = { name = "Dun Morogh", mapType = 3, parentMapID = 1415, at = { 0, 0, 9000, 4000 } },
    [1455] = { name = "Ironforge", mapType = 3, parentMapID = 1415, at = { 0, 3000, 12000, 800 } },
    [1434] = { name = "Stranglethorn Vale", mapType = 3, parentMapID = 1415, at = { 0, 0, -6000, 5000 } },
    [1454] = { name = "Orgrimmar", mapType = 3, parentMapID = 1414, at = { 1, 0, 0, 1000 } },
    [1457] = { name = "Darnassus", mapType = 3, parentMapID = 1414, at = { 1, 0, 9000, 1000 } },
    [1459] = { name = "Alterac Valley", mapType = 6, parentMapID = 1415, at = { 30, 0, 0, 1000 } },
    [2521] = { name = "Zephras Isle", mapType = 3, parentMapID = 947, at = { 99, 0, 0, 3000 } },
    [9002] = { name = "Deadmines", mapType = 4, parentMapID = 1436, at = { 36, 0, 0, 500 } },
}

-- opened: { [NPC ID] = { name, map, x, y, sub, items = { [item ID] = copper or { copper, limited } }, ... } } the vendors
-- you opened (zone: without a mapID); sold: { [item ID] = { NPC IDs } } and npcs: { [NPC ID] = { name, area, x, y,
-- friendly, faction } } QuestieDB's (areas are map IDs here)
local function Load(opts)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.UnitGUID = function() return "Player-1-0000000A" end
    env.UnitFactionGroup = function() return opts.faction or "Alliance" end
    env.C_Item = { GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end }
    FM.InitializeSavedData()
    FM.R().charInfo[FM.PlayerName()] = { guid = "Player-1-0000000A" }
    env.maps, env.playerMap = MAPS, 1453
    env.CreateVector2D = function(x, y) return { x = x, y = y, GetXY = function(v) return v.x, v.y end } end
    env.spot = { 0.5, 0.5 }
    env.C_Map.GetPlayerMapPosition = function() return env.spot and env.CreateVector2D(env.spot[1], env.spot[2]) or nil end
    env.C_Map.GetWorldPosFromMapPos = function(map, pos)
        local at = MAPS[map] and MAPS[map].at
        if not at then return nil end
        return at[1], env.CreateVector2D(at[2] + pos.x * at[4], at[3] + pos.y * at[4])
    end
    local entries = {}
    for id, v in pairs(opts.opened or {}) do
        local items = {}
        for item, price in pairs(v.items or {}) do
            items[#items + 1] = { itemId = item, name = "Item " .. item, priceCopper = type(price) == "table" and price[1] or price,
                stack = 1, limited = type(price) == "table" and price[2] or -1 }
        end
        entries["vendor:" .. id] = { kind = "vendor", npcId = id, name = v.name, mapID = v.map, x = v.x, y = v.y, subzone = v.sub,
            zone = v.zone or (MAPS[v.map or 0] or {}).name, items = items, seenBy = (v.by or "Tester") .. "-TestRealm",
            faction = v.side or "Alliance", reaction = v.reaction or 5, craftOnly = v.craftOnly, partial = v.partial }
    end
    env.ForeverArtisanContactsDB = { entries = entries }
    if opts.sold then
        env.LibQuestieDB = { RequireContract = function() return true end,
            Item = { GetAllIds = function() return {} end, vendors = function(id) return opts.sold[id] end },
            Npc = setmetatable({}, { __index = function(_, field)
                return function(id)
                    local n = opts.npcs[id]
                    if not n then return nil end
                    if field == "name" then return n.name end
                    if field == "friendlyToFaction" then return n.friendly or "A" end
                    if field == "factionID" then return n.faction or 12 end
                    if field == "spawns" then return n.area and { [n.area] = { { n.x, n.y } } } or nil end
                end
            end }) }
        env.QuestieLoader = { ImportModule = function() return {
            GetUiMapIdByAreaId = function(_, area) return MAPS[area] and area or nil end } end }
    end
    FM.PlacesReset()
    FM.QuestieReset()
    FM.VendorsNewPass()
    return FM, env
end

-- The names of an item's vendors with a place, nearest first
local function Near(FM, key, char)
    local out = {}
    for i, e in ipairs(FM.VendorsNear(key or THREAD, char).list) do out[i] = e.npc end
    return out
end
local function Step(FM, char, most)
    local unit, offer = FM.VendorUnit(THREAD, most ~= nil)
    return Plain(FM.AtVendor(THREAD, unit, offer, char, most))
end

local TAMAR = { name = "Tamar", map = 1453, x = 60, y = 60, sub = "Trade District", items = { [8343] = 1800 } }
local SAENORION = { name = "Saenorion", map = 1457, x = 60, y = 20, sub = "Craftsmen's Terrace", items = { [8343] = 1800 } }
local GOLDSHIRE = { name = "Tharynn", area = 1429, x = 42, y = 67 }
local IRONFORGE = { name = "Poranna", area = 1455, x = 43, y = 29 }

H.test("nearest vendor: your city first, then the continent by the distance, then the others", function()
    local FM, env = Load({ opened = { [1] = SAENORION, [2] = TAMAR }, sold = { [8343] = { 1, 2, 3, 4, 5 } },
        npcs = { [1] = { name = "Saenorion", area = 1457, x = 60, y = 20 }, [2] = { name = "Tamar", area = 1453, x = 60, y = 60 },
            [3] = GOLDSHIRE, [4] = IRONFORGE, [5] = { name = "Near the keep", area = 1453, x = 90, y = 10 } } })
    H.same(Near(FM), { "Tamar", "Near the keep", "Tharynn", "Poranna", "Saenorion" }, "in Stormwind")
    H.eq(Step(FM), "at Tamar (Trade District, 18s 0c each)", "its subzone, its price")
    H.eq(FM.NearText(FM.VendorsNear(THREAD)), "nearest to you: Tamar (Trade District), also Near the keep (Stormwind City), "
        .. "Tharynn (Elwynn Forest), 2 more", "why this one, and the next two")
    -- walking on changes nothing until a plan pass; a step further neither
    env.spot = { 0.9, 0.1 }
    H.eq(Near(FM)[1], "Tamar", "walked across the city, no pass yet")
    FM.VendorsNewPass()
    H.eq(Near(FM)[1], "Near the keep", "a Refresh")
    H.eq(Step(FM), "at Near the keep (Stormwind City, 18s 0c each)", "not opened yet: its zone and the plan's price")
    env.playerMap = 1455
    FM.PlaceMoved()
    H.same(Near(FM), { "Poranna", "Tamar", "Near the keep", "Tharynn", "Saenorion" }, "in Ironforge, without a Refresh")
    -- in a zone none is in: the nearest of the continent, whatever map it is on
    env.playerMap, env.spot = 1436, { 0.9, 0.6 }
    FM.PlaceMoved()
    FM.VendorsNewPass()
    H.eq(Near(FM)[1], "Tharynn", "in Westfall, by the river")
    H.eq(Step(FM), "at Tharynn (Elwynn Forest, 18s 0c each)", "its zone")
    env.playerMap = 1457
    FM.PlaceMoved()
    FM.VendorsNewPass()
    H.eq(Step(FM), "at Saenorion (Craftsmen's Terrace, 18s 0c each)", "in Darnassus")
end)

H.test("nearest vendor: an island outside the continents is a land of its own, and comes last from elsewhere", function()
    local FM, env = Load({ sold = { [8343] = { 3, 6 } }, npcs = { [3] = GOLDSHIRE, [6] = { name = "Islander", area = 2521, x = 1, y = 1 } } })
    H.same(Near(FM), { "Tharynn", "Islander" }, "from Stormwind")
    env.playerMap = 2521
    FM.PlaceMoved()
    FM.VendorsNewPass()
    H.same(Near(FM), { "Islander", "Tharynn" }, "on the island")
end)

H.test("nearest vendor: never one you cannot buy from", function()
    local FM = Load({ opened = {
            [21] = { name = "Limited", map = 1453, x = 50, y = 50, items = { [8343] = { 1800, 3 } } },
            [22] = { name = "Shows other goods", map = 1453, x = 50, y = 51, items = { [159] = 5 } },
            [23] = { name = "Horde's", map = 1429, x = 50, y = 51, side = "Horde", by = "Orcish", items = { [8343] = 1800 } } },
        sold = { [8343] = { 10, 11, 12, 13, 14, 15, 21, 22, 3 } },
        npcs = { [3] = GOLDSHIRE, [21] = { name = "Limited", area = 1453, x = 50, y = 50 },
            [22] = { name = "Shows other goods", area = 1453, x = 50, y = 51 },
            [10] = { name = "Orc", area = 1429, x = 1, y = 1, friendly = "H" },
            [11] = { name = "Neutral in Orgrimmar", area = 1454, x = 1, y = 1, friendly = "AH" },
            [12] = { name = "Quartermaster", area = 1459, x = 50, y = 50 },
            [13] = { name = "In a dungeon", area = 9002, x = 50, y = 50 },
            [14] = { name = "No spot", area = 1453, x = -1, y = -1 },
            [15] = { name = "Nowhere" },
            [13435] = { name = "Khole Jinglepocket", area = 1453, x = 50, y = 50 } } })
    H.same(Near(FM), { "Tharynn" }, "only the one in Elwynn Forest")
    H.eq(FM.VendorsNear(THREAD).count > 1, true, "others sell it too")
    FM = Load({ sold = { [8343] = { 13435, 3 } }, npcs = { [3] = GOLDSHIRE,
        [13435] = { name = "Khole Jinglepocket", area = 1453, x = 50, y = 50, friendly = "AH" } } })
    H.same(Near(FM), { "Tharynn" }, "a Winter Veil vendor is there only in December")
end)

H.test("nearest vendor: one saved with a part of its goods still sells what Questie says", function()
    local function First(how)
        local inn = { name = "Innkeeper", map = 1453, x = 50, y = 51, items = { [159] = 5 } }
        if how then inn[how] = true end
        local FM = Load({ opened = { [22] = inn }, sold = { [8343] = { 22, 3 } }, npcs = { [3] = GOLDSHIRE,
            [22] = { name = "Innkeeper", area = 1453, x = 50, y = 51 } } })
        return Near(FM)[1]
    end
    H.eq(First("craftOnly"), "Innkeeper", "its crafting goods alone are saved")
    H.eq(First("partial"), "Innkeeper", "its window closed before all was read")
    H.eq(First(), "Tharynn", "its whole list is saved: it does not sell it")
end)

H.test("nearest vendor: a faction you stand too low with sells you nothing, unless it did", function()
    local npcs = { [3] = GOLDSHIRE, [30] = { name = "Booty Bay vendor", area = 1434, x = 50, y = 50, friendly = "AH", faction = 120 } }
    local function Standing(opts, standing)
        local FM, env = Load(opts)
        FM.RepProgress = function(id) return id == 21 and standing and { standing = standing, value = 0 } or nil end
        env.playerMap = 1434
        FM.PlaceMoved()
        FM.VendorsNewPass()
        return Near(FM)[1]
    end
    local sold = { [8343] = { 3, 30 } }
    H.eq(Standing({ sold = sold, npcs = npcs }, 4), "Booty Bay vendor", "Neutral")
    H.eq(Standing({ sold = sold, npcs = npcs }, nil), "Booty Bay vendor", "not known")
    H.eq(Standing({ sold = sold, npcs = npcs }, 3), "Tharynn", "Unfriendly")
    local opened = { [30] = { name = "Booty Bay vendor", map = 1434, x = 50, y = 50, reaction = 3, items = { [8343] = 1800 } } }
    H.eq(Standing({ sold = sold, npcs = npcs, opened = opened }, 3), "Booty Bay vendor", "Unfriendly, but it sold to you")
end)

H.test("nearest vendor: a single one keeps its name, none with a known place is 'at vendor'", function()
    -- one vendor sells it, its place not known
    local FM = Load({ opened = { [1] = { name = "Hidden One", zone = "Lost Isle", items = { [8343] = 1800 } } } })
    H.eq(Step(FM), "at Hidden One (Lost Isle, 18s 0c each)", "the only one")
    -- two of them
    FM = Load({ opened = { [1] = { name = "Hidden One", zone = "Lost Isle", items = { [8343] = 1800 } },
        [2] = { name = "Hidden Two", zone = "Lost Isle", items = { [8343] = 1800 } } } })
    H.eq(Step(FM), "at vendor (18s 0c each)", "two, no place")
    H.eq(FM.NearText(FM.VendorsNear(THREAD)), nil, "nothing for the tooltip")
    H.eq(FM.VendorPlace(THREAD, select(2, FM.VendorUnit(THREAD))), "vendor", "nor for Where")
    -- a price seen at a merchant alone: neither ForeverArtisan nor QuestieDB
    FM = Load({})
    FM.R().vendorSeen = { [THREAD] = "1800," .. FM.Stamp(FM.Now()) .. ",Saenorion" }
    H.eq(Step(FM), "at vendor (18s 0c each)", "no list of who sells it")
    -- you are nowhere known
    local env
    FM, env = Load({ opened = { [1] = SAENORION, [2] = TAMAR } })
    env.playerMap = nil
    FM.PlacesReset()
    H.eq(Step(FM), "at vendor (18s 0c each)", "your own place is not known")
    env.playerMap = 1453
    FM.PlaceMoved()
    H.eq(Step(FM), "at Tamar (Trade District, 18s 0c each)", "as soon as it is")
end)

H.test("nearest vendor: another character's from the zone it was last in", function()
    local FM = Load({ opened = { [1] = SAENORION, [2] = TAMAR } })
    FM.R().charInfo.Bankalt = { map = 1457 }
    H.eq(Near(FM, THREAD, "Bankalt")[1], "Saenorion", "in Darnassus")
    H.eq(Step(FM, "Bankalt"), "at Saenorion (Craftsmen's Terrace, 18s 0c each)", "its step")
    H.eq(Step(FM), "at Tamar (Trade District, 18s 0c each)", "yours")
    H.eq(Step(FM, "Stranger"), "at vendor (18s 0c each)", "one whose zone is not known")
end)

H.test("nearest vendor: a vendor flip never goes to one known to be dearer, limited stock stays at its vendor", function()
    local dear = { name = "Tamar", map = 1453, x = 60, y = 60, sub = "Trade District", items = { [8343] = 2000 } }
    local FM = Load({ opened = { [1] = SAENORION, [2] = dear }, sold = { [8343] = { 1, 2, 4 } }, npcs = { [4] = IRONFORGE } })
    local _, offer = FM.VendorUnit(THREAD)
    H.eq(Step(FM), "at Tamar (Trade District, 20s 0c each)", "a material: the nearest, at its own price")
    local flip = { key = THREAD, kind = "vendor", offer = offer, unitCost = 1800, listUnits = 12, held = 2, steps = { "old" } }
    H.eq(Plain(FM.AtVendor(THREAD, 1800, offer, nil, 1800)), "at Poranna (Ironforge, 18s 0c each)", "a flip: the next one")
    local place, also = FM.VendorPlace(flip.key, offer)
    H.eq(place, "Poranna, Ironforge (43.0, 29.0)", "the tooltip's Where")
    H.eq(also, "nearest at this price to you, also Tamar (Trade District), Saenorion (Darnassus)", "and the others")
    -- its own in a dungeon, the others dearer: there is where that price is
    FM = Load({ opened = { [1] = { name = "Peddler", map = 9002, x = 10, y = 10, items = { [8343] = 1800 } }, [2] = dear } })
    _, offer = FM.VendorUnit(THREAD)
    H.eq(Plain(FM.AtVendor(THREAD, 1800, offer, nil, 1800)), "at Peddler (Deadmines, 18s 0c each)", "its own vendor")
    H.eq(Step(FM), "at Tamar (Trade District, 20s 0c each)", "a material still goes to the nearest one")
    FM = Load({ opened = { [1] = { name = "Saenorion", map = 1457, x = 60, y = 20, items = { [8343] = { 1500, 2 } } }, [2] = TAMAR } })
    _, offer = FM.VendorUnit(THREAD, true)
    H.eq(Plain(FM.AtVendor(THREAD, 1500, offer, nil, 1500)), "at Saenorion (Darnassus, 15s 0c each)", "two at a time at Saenorion")
end)

H.test("nearest vendor: Track leads to the vendor the step names", function()
    local FM = Load({ opened = { [1] = SAENORION, [2] = TAMAR }, sold = { [8343] = { 1, 2 }, [777] = { 3 } },
        npcs = { [3] = GOLDSHIRE } })
    local place, why = FM.TrackTarget(THREAD)
    H.same({ place.npc, place.mapID, place.x, place.y, why }, { "Tamar", 1453, 60, 60, "buy" }, "a material")
    local saenorion = FM.Sources().vendors[THREAD].offers[1]
    if saenorion.npc ~= "Saenorion" then saenorion = FM.Sources().vendors[THREAD].offers[2] end
    H.eq(FM.TrackTarget(THREAD, saenorion).npc, "Tamar", "a vendor flip's row, at the same price")
    H.eq(FM.TrackTarget("777"), nil, "only QuestieDB's vendor: a recipe's row keeps its trainer")
end)

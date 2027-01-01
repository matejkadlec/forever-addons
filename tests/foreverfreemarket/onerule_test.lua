-- ForeverFreeMarket trade/Places.lua: the one rule for which vendor or trainer is named (FRV-1321), asked through every tab.
-- Rules:
--   * for one item or recipe Picks, Craft, Flip, Learn, Level up, the craft queue and Track name the same NPC: the nearest to
--     the character that is known to sell or teach it and serves it, at any price; its own price is the one shown and counted
--   * in another zone the names follow at once: no pass and no new plan
--   * a recipe one NPC teaches names that one everywhere, "the only one known"
--   * a trainer you opened that does not list the recipe is never named; one not opened yet, whose rank could teach it
--     (QuestieDB's title), is at most a "maybe", never for the other faction
--   * a pattern's vendor only QuestieDB names counts too, at the price of the one you saw, with "~"
--   * a pattern sold out at your visit gives way to another vendor; trainer, vendor or AH is still chosen by price
--   * as far away: the one you opened, then the lower NPC ID; no place known: the same order, never none

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "trade/sources/", "trade/SkillUpData.lua", "trade/PatternData.lua", "trade/SkillUp.lua", "trade/QuestieVendors.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/AddPick.lua",
    "trade/Ranks.lua", "trade/Leveling.lua", "trade/LevelSpans.lua", "ui/LevelUp.lua", "ui/LevelTicks.lua", "ui/CraftQueue.lua", H.MARKET_TABLE }
local NAME, CHEST, PLANS = "Runed Copper Breastplate", "2864", 2881
local BAR, FLUX = "2840", "2880"
local STORMWIND, DARNASSUS, IRONFORGE, ORGRIMMAR = 1453, 1457, 1455, 1454
local MAPS = {
    [1414] = { name = "Kalimdor", mapType = 2, parentMapID = 0 }, [1415] = { name = "Eastern Kingdoms", mapType = 2, parentMapID = 0 },
    [STORMWIND] = { name = "Stormwind City", mapType = 3, parentMapID = 1415, at = { 0, 0, 0 } },
    [IRONFORGE] = { name = "Ironforge", mapType = 3, parentMapID = 1415, at = { 0, 3000, 12000 } },
    [ORGRIMMAR] = { name = "Orgrimmar", mapType = 3, parentMapID = 1414, at = { 1, 0, 0 } },
    [DARNASSUS] = { name = "Darnassus", mapType = 3, parentMapID = 1414, at = { 1, 0, 9000 } },
}

local function Plain(text) return text and (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function Has(text, part, what)
    H.eq(tostring(text):find(part, 1, true) ~= nil, true, what .. ": '" .. part .. "' in\n" .. tostring(text))
end
local function HasNot(text, part, what)
    H.eq(tostring(text):find(part, 1, true), nil, what .. ": no '" .. part .. "' in\n" .. tostring(text))
end

-- A trainer { id, name, map, price (nil: it does not list the recipe), side } and a vendor { id, name, map, flux = copper,
-- plans = copper, limited } of Trade Contacts, in the middle of their city unless x and y say else
local function Contact(kind, v)
    local entry = { kind = kind, npcId = v.id, name = v.name, zone = MAPS[v.map or 0] and MAPS[v.map].name or v.zone, mapID = v.map,
        x = v.map and (v.x or 50), y = v.map and (v.y or 50), faction = v.side or "Alliance", reaction = 5, seenBy = (v.by or "Tester") .. "-TestRealm" }
    if kind == "trainer" then
        entry.skills = { { name = v.price and NAME or "Another Recipe", skillReq = "Blacksmithing 80", priceCopper = v.price or 5, status = "available" } }
        return entry
    end
    entry.items = {}
    if v.flux then entry.items[1] = { itemId = 2880, name = "Weak Flux", priceCopper = v.flux, stack = 1, limited = v.fluxLeft or -1 } end
    if v.plans then
        table.insert(entry.items, { itemId = PLANS, type = "Recipe", name = "Plans: " .. NAME, priceCopper = v.plans, stack = 1, limited = v.limited or -1,
            requires = { "Requires Blacksmithing (80)" }, tooltip = { "Plans: " .. NAME, "Use: Teaches you how to craft " .. NAME .. ".",
                "Requires Blacksmithing (80)" } })
    end
    return entry
end

-- A blacksmith at 120 in Stormwind. o: trainers, vendors; npcs = { [NPC ID] = { name, subName, map, x, y, friendly } } and
-- sold = { [item ID] = NPC IDs } of QuestieDB; prices = more AH prices
local function Load(o)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.UnitGUID = function() return "Player-1-0000000A" end
    env.UnitFactionGroup = function() return "Alliance" end
    env.C_Item = { GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end }
    env.C_TooltipInfo = { GetItemByID = function() return nil end }
    env.maps, env.playerMap, env.spot = MAPS, o.map or STORMWIND, { 0.5, 0.5 }
    if o.nowhere then env.playerMap = nil end
    env.CreateVector2D = function(x, y) return { x = x, y = y, GetXY = function(v) return v.x, v.y end } end
    env.C_Map.GetPlayerMapPosition = function() return env.CreateVector2D(env.spot[1], env.spot[2]) end
    env.C_Map.GetWorldPosFromMapPos = function(map, pos)
        local at = MAPS[map] and MAPS[map].at
        if not at then return nil end
        return at[1], env.CreateVector2D(at[2] + pos.x * 1000, at[3] + pos.y * 1000)
    end
    FM.InitializeSavedData()
    FM.SuffixUnknown = function() return false end
    FM.R().charInfo[FM.PlayerName()] = { guid = "Player-1-0000000A" }
    FM.R().names[BAR], FM.R().names[FLUX], FM.R().names[CHEST] = "Copper Bar", "Weak Flux", NAME
    FM.R().names[tostring(PLANS)] = "Plans: " .. NAME
    env.ForeverArtisanBlacksmithingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 120, skillMax = 150, recipes = {
        [NAME] = { id = 2667, itemId = 2864, learned = false, grayAt = 135, reagents = { { id = 2840, name = "Copper Bar", n = 12 },
            { id = 2880, name = "Weak Flux", n = 2 } } } } } } }
    local entries = {}
    for _, v in ipairs(o.trainers or {}) do entries["trainer:" .. v.id] = Contact("trainer", v) end
    for _, v in ipairs(o.vendors or {}) do entries["vendor:" .. v.id] = Contact("vendor", v) end
    env.ForeverArtisanContactsDB = { entries = entries }
    if o.npcs then
        local ids = {}
        for id in pairs(o.npcs) do ids[#ids + 1] = id end
        env.LibQuestieDB = { RequireContract = function() return true end,
            Item = { GetAllIds = function() return {} end, vendors = function(id) return (o.sold or {})[id] end },
            Npc = setmetatable({ GetAllIds = function() return ids end }, { __index = function(_, field)
                return function(id)
                    local n = o.npcs[id]
                    if not n then return nil end
                    if field == "friendlyToFaction" then return n.friendly or "A" end
                    if field == "factionID" then return 12 end
                    if field == "npcFlags" then return n.subName and 19 or 3 end
                    if field == "spawns" then return { [n.map] = { { n.x or 50, n.y or 50 } } } end
                    return n[field]
                end
            end }) }
        env.QuestieLoader = { ImportModule = function() return { GetUiMapIdByAreaId = function(_, area) return MAPS[area] and area or nil end } end }
    end
    FM.RunSliced = function(list, _, fn, done)
        for i, v in ipairs(list) do fn(v, i) end
        if done then done() end
    end
    FM.PlacesReset()
    FM.QuestieReset()
    local fp = {}
    local prices = { [BAR] = 10, [CHEST] = 10000 }
    for key, copper in pairs(o.prices or {}) do prices[key] = copper end
    for key, copper in pairs(prices) do fp[key] = ":" .. F.Base36(100) .. ":" .. F.Base36(copper * 100) .. ":3" end
    FM.R().last = { t = env.clock, fp = fp }
    FM.BuildSources()
    env.FlushTimers()
    FM.BuildSources()
    FM.RequestPass("refresh")
    env.FlushTimers()
    H.eq(FM.trade.err, nil, "the pass ran through")
    local w = { FM = FM, env = env }
    for _, row in ipairs(FM.trade.learn or {}) do
        if row.key == CHEST then w.row = row end
    end
    H.eq(w.row ~= nil, true, "the recipe is on Learn")
    -- into another zone: what the client's event does, no pass
    function w.Go(map)
        env.playerMap = map
        FM.PlaceMoved()
    end
    function w.Tip(fn, ...)
        local lines = {}
        fn({ AddLine = function(_, l) lines[#lines + 1] = Plain(l) end }, ...)
        return table.concat(lines, "\n")
    end
    return w
end

-- What a pick of the breastplate says: its learn step, and its tooltip's "Learn it"
local function PickOf(w)
    local preview, why = w.FM.PickPreview(CHEST, "learn", 5)
    H.eq(preview ~= nil, true, "the pick can be planned: " .. tostring(why))
    return preview.pick
end
local function PickSays(w, pick)
    local step, lines = nil, {}
    for _, s in ipairs(w.FM.PickSteps(pick)) do
        if s.id == "learn" and not step then step = Plain(s.text) end
    end
    for _, r in ipairs(w.FM.PickLearnReasons(pick, pick.reasons)) do
        if r[1] == "l" and (r[2] == "Where" or r[2] == "Price") or r[1] == "n" then lines[#lines + 1] = Plain(r[3] and r[1] == "l" and r[3] or r[2]) end
    end
    return step, table.concat(lines, "\n")
end

-- Who a recipe is learned from, by every place that names one
local function Teachers(w, pick)
    local FM, row, out = w.FM, w.row, {}
    out.learn = FM.TableWhereCell(row)
    out.tooltip = w.Tip(FM.TipLearn, row)
    local cand = FM.LevelCandidate(row.craft, row, 400000)
    out.levelup = FM.LevelLearnText({ cand = cand, recipe = cand.learnCost })
    out.track = (FM.TrackTarget(CHEST)).npc
    out.pick, out.picktip = PickSays(w, pick)
    out.queue = select(2, FM.CraftQueueLearn(row.craft))
    for id, text in pairs(out) do out[id] = Plain(text) end
    return out
end
local PLACES = { "learn", "tooltip", "levelup", "track", "pick", "picktip", "queue" }

local function AllName(w, pick, npc, other, where)
    local says = Teachers(w, pick)
    for _, id in ipairs(PLACES) do
        Has(says[id] or "nothing", npc, where .. ", " .. id)
        if id ~= "tooltip" and id ~= "picktip" then HasNot(says[id], other, where .. ", " .. id) end
    end
    return says
end

local SMITH = { id = 11, name = "Therum", map = STORMWIND, price = 1000 }
local ELDER = { id = 12, name = "Kalinda", map = DARNASSUS, price = 400 }
local TAMAR = { id = 21, name = "Tamar", map = STORMWIND, flux = 120 }
local SAENORION = { id = 22, name = "Saenorion", map = DARNASSUS, flux = 100 }

H.test("one rule: every tab names the nearest trainer, and the other one in the other city without a new plan", function()
    local w = Load({ trainers = { SMITH, ELDER }, vendors = { TAMAR, SAENORION } })
    local FM = w.FM
    local pick, trade = PickOf(w), FM.trade
    local says = AllName(w, pick, "Therum", "Kalinda", "in Stormwind")
    H.eq(w.row.learnCost, 1000, "counted at its price, though the other one asks less")
    Has(says.tooltip, "nearest to you, also Kalinda (Darnassus)", "why this one")
    Has(says.picktip, "nearest to you, also Kalinda (Darnassus)", "on Picks too")
    w.Go(DARNASSUS)
    says = AllName(w, pick, "Kalinda", "Therum", "in Darnassus")
    Has(says.tooltip, "nearest to you, also Therum (Stormwind City)", "why this one now")
    Has(says.pick, "4s", "the step at its price")
    Has(says.picktip, "4s", "the pick's Price")
    H.eq(w.row.learnCost, 400, "its price")
    H.eq(FM.trade, trade, "no pass ran")
    w.Go(STORMWIND)
    AllName(w, pick, "Therum", "Kalinda", "back in Stormwind")
end)

H.test("one rule: Craft, Learn, Picks, Flip and Track name the same vendor of a material", function()
    local w = Load({ trainers = { SMITH }, vendors = { TAMAR, SAENORION } })
    local FM = w.FM
    local _, offer = FM.VendorUnit(FLUX, false)
    local function All(npc, label, other, where)
        Has(w.Tip(FM.TipMaterials, w.row), "nearest to you: " .. npc .. " (" .. label .. "), also " .. other, where .. ", Craft and Learn")
        H.eq(FM.VendorNotes({ key = CHEST }, FLUX, true)[1][1]:match("^nearest to you: (%a+)"), npc, where .. ", Picks' tooltip")
        Has(FM.AtVendor(FLUX, 100, offer), "at " .. npc, where .. ", Picks' step")
        H.eq(FM.TrackTarget(FLUX).npc, npc, where .. ", Track")
    end
    All("Tamar", "Stormwind City", "Saenorion (Darnassus)", "in Stormwind")
    w.Go(DARNASSUS)
    All("Saenorion", "Darnassus", "Tamar (Stormwind City)", "in Darnassus")
    Has(FM.VendorPlace(FLUX, offer), "Saenorion", "Flip's Where")
    -- a flip counts with 1s: the dearer one in your city does not sell it for that
    w.Go(STORMWIND)
    local where, why = FM.VendorPlace(FLUX, offer)
    Has(where, "Saenorion", "a flip passes the dearer one")
    Has(why, "nearest at this price to you, also Tamar", "and says so")
    Has(FM.AtVendor(FLUX, 100, offer, nil, 100), "at Saenorion", "its step the same")
end)

H.test("one rule: a recipe one trainer teaches names it everywhere, one that does not list it is never named", function()
    local w = Load({ trainers = { ELDER, { id = 13, name = "Borgus", map = STORMWIND } } })
    for _, map in ipairs({ STORMWIND, DARNASSUS, IRONFORGE }) do
        w.Go(map)
        local tip = w.Tip(w.FM.TipLearn, w.row)
        Has(Plain(w.FM.TableWhereCell(w.row)), "Kalinda", "on map " .. map)
        Has(tip, "the only one known", "and why")
        HasNot(tip, "Borgus", "the one without the recipe")
    end
end)

H.test("one rule: a trainer not opened yet is a maybe by its rank, never the one named", function()
    local npcs = { [11] = { name = "Therum", subName = "Expert Blacksmith", map = STORMWIND },
        [31] = { name = "Young Smith", subName = "Journeyman Blacksmith", map = DARNASSUS, x = 51 },
        [32] = { name = "Old Smith", subName = "Expert Blacksmith", map = DARNASSUS, x = 60 },
        [33] = { name = "Far Smith", subName = "Artisan Blacksmith", map = IRONFORGE },
        [34] = { name = "Orc Smith", subName = "Expert Blacksmith", map = DARNASSUS, friendly = "H" },
        [35] = { name = "Supplier", map = DARNASSUS }, [36] = { name = "Tailor", subName = "Expert Tailor", map = DARNASSUS } }
    local w = Load({ trainers = { SMITH }, npcs = npcs, prices = { [FLUX] = 100 } })
    HasNot(w.Tip(w.FM.TipLearn, w.row), "maybe", "in Stormwind nobody is nearer")
    w.Go(DARNASSUS)
    -- (the pick is planned here, so its trainer stays the plan's)
    local _, picktip = PickSays(w, PickOf(w))
    for where, tip in pairs({ Learn = w.Tip(w.FM.TipLearn, w.row), Picks = picktip }) do
        Has(tip, "maybe also Old Smith (Darnassus), not opened yet", where .. ": the one of its rank")
        for _, name in ipairs({ "Young Smith", "Orc Smith", "Supplier", "Expert Tailor", "Far Smith" }) do HasNot(tip, name, where .. ": not") end
    end
    Has(Plain(w.FM.TableWhereCell(w.row)), "Therum", "the row names the one that is known to teach it")
    H.eq(w.FM.TrackTarget(CHEST).npc, "Therum", "Track too")
end)

H.test("one rule: a pattern's vendor only Questie names counts at the price you saw, one sold out gives way", function()
    local npcs = { [21] = { name = "Tamar", map = STORMWIND }, [41] = { name = "Gelanthis", map = DARNASSUS } }
    local w = Load({ vendors = { { id = 21, name = "Tamar", map = STORMWIND, plans = 700 } }, npcs = npcs, sold = { [PLANS] = { 21, 41 } },
        prices = { [FLUX] = 100 } })
    Has(Plain(w.FM.TableWhereCell(w.row)), "Tamar", "in Stormwind")
    w.Go(DARNASSUS)
    H.eq(Plain(w.FM.TableWhereCell(w.row)):match("^Gelanthis.*not visited yet$") ~= nil, true, "in Darnassus: " .. Plain(w.FM.TableWhereCell(w.row)))
    Has(w.Tip(w.FM.TipLearn, w.row), "~7s", "at the price seen")
    H.eq(w.row.learnCost, 700, "and counted with it")
    Has(Plain(w.FM.TableLearnCostCell(w.row)), "~7s", "Learn's Cost")
    local step, tip = PickSays(w, PickOf(w))
    Has(step, "Learn at Gelanthis (~7s", "a pick's step")
    Has(tip, "~7s", "its Price")
    w = Load({ vendors = { { id = 21, name = "Tamar", map = STORMWIND, plans = 700, limited = 0 }, { id = 22, name = "Saenorion", map = DARNASSUS, plans = 900 } } })
    Has(Plain(w.FM.TableWhereCell(w.row)), "Saenorion", "Tamar had none left")
    w = Load({ vendors = { { id = 21, name = "Tamar", map = STORMWIND, plans = 700, limited = 1 }, { id = 22, name = "Saenorion", map = DARNASSUS, plans = 600 } } })
    Has(Plain(w.FM.TableWhereCell(w.row)), "Tamar", "one left is one")
end)

H.test("one rule: trainer, vendor or the AH is chosen by price, the same on every tab", function()
    -- the second time a material has no price: the row counts no cost then, its place goes by the price all the same
    for _, flux in ipairs({ 100, 0 }) do
        local w = Load({ trainers = { SMITH, ELDER },
            vendors = { { id = 21, name = "Tamar", map = STORMWIND, plans = 700, flux = flux > 0 and flux or nil } } })
        Has(Plain(w.FM.TableWhereCell(w.row)), "Tamar", "7s at the vendor beside 10s at the trainer here")
        H.eq(w.FM.TrackTarget(CHEST).npc, "Tamar", "Track")
        H.eq(w.row.learnCost, flux > 0 and 700 or nil, "its cost")
        w.Go(DARNASSUS)
        Has(Plain(w.FM.TableWhereCell(w.row)), "Kalinda", "4s at the trainer in Darnassus")
        H.eq(w.FM.TrackTarget(CHEST).npc, "Kalinda", "Track there")
        H.eq(w.row.learnCost, flux > 0 and 400 or nil, "its cost there")
    end
    -- the pattern on the AH for less than any NPC asks: Learn and the craft queue say so (until FRV-1321 Learn named the vendor)
    local w = Load({ trainers = { SMITH }, vendors = { { id = 21, name = "Tamar", map = STORMWIND, plans = 700, flux = 100 } },
        prices = { [tostring(PLANS)] = 300 } })
    H.eq(w.row.learnCost, 300, "3s on the AH")
    Has(Plain(w.FM.TableWhereCell(w.row)), "Pattern on the AH", "Learn")
    Has(select(2, w.FM.CraftQueueLearn(w.row.craft)), "Pattern on the AH", "the craft queue")
    H.eq(w.FM.TrackTarget(CHEST).npc, "Tamar", "Track has no arrow to the AH: the cheaper NPC")
end)

H.test("one rule: another character's recipe goes by the zone it was last in, and says whose", function()
    local w = Load({ trainers = { SMITH, ELDER } })
    local FM = w.FM
    FM.R().charInfo.Shapri = { map = DARNASSUS }
    local craft = {}
    for k, v in pairs(w.row.craft) do craft[k] = v end
    craft.other, craft.char, craft.charName = true, "Shapri", "Shapri"
    local way = FM.LearnWays(craft)[1]
    H.eq(way.npc, "Kalinda", "Shapri is in Darnassus")
    Has(FM.LearnNearText(craft, way), "nearest to Shapri", "and why")
    H.eq(FM.LearnWays(w.row.craft)[1].npc, "Therum", "yours")
    H.eq(FM.NearText(FM.LearnNear(craft, way), "Shapri"), "nearest to Shapri: Kalinda (Darnassus), also Therum (Stormwind City)", "in full")
end)

H.test("one rule: a pick out of reach with a Blueprint to buy keeps that step, its vendor the one of now", function()
    local w = Load({ trainers = { SMITH, ELDER }, prices = { [FLUX] = 100 } })
    local FM = w.FM
    local way = FM.PicksKeptWay({ where = "x", route = w.row.learnRoute })
    -- (as FM.PicksAhead leaves it: the recipe's own step comes later)
    local pick = { key = CHEST, kind = "learn", learnStep = 3, learnWay = way, ahead = { prof = "Blacksmithing", req = 200, recipe = "Recipe: x" },
        stations = { { how = "blueprint", key = CHEST, learnWay = way } } }
    local text = "buy Blueprint: Anvil at Therum (10s) and learn it"
    H.eq(FM.PickLearnText(pick, 1, text), text, "in Stormwind, as planned")
    w.Go(DARNASSUS)
    H.eq(Plain(FM.PickLearnText(pick, 1, text)):match("^buy Blueprint: Anvil at Kalinda %(4s.*%) and learn it$") ~= nil, true,
        "in Darnassus: " .. tostring(FM.PickLearnText(pick, 1, text)))
    Has(Plain(FM.PickLearnText(pick, 3, "learn its recipe")), "Kalinda", "the recipe's own step")
end)

H.test("one rule: a pattern that only drops has no NPC to choose, so nothing says why", function()
    local w = Load({ trainers = { SMITH } })
    local drop = { kind = "drop", npc = "Gilnid", where = "drops from Gilnid", req = 80 }
    local craft = { key = CHEST, profName = "Blacksmithing", learn = { drop }, learnAll = { drop } }
    H.same({ w.FM.LearnNear(craft, drop) or "-", w.FM.LearnNearText(craft, drop) or "-", w.FM.LearnFrom(craft, drop).npc }, { "-", "-", "Gilnid" }, "no reason")
end)

H.test("one rule: a rank to train names the nearest trainer that teaches it, and follows the zone", function()
    local w = Load({ trainers = { SMITH, ELDER }, npcs = { [32] = { name = "Old Smith", subName = "Expert Blacksmith", map = DARNASSUS, x = 51 },
        [31] = { name = "Young Smith", subName = "Journeyman Blacksmith", map = DARNASSUS, x = 50 } } })
    local FM = w.FM
    local entries = w.env.ForeverArtisanContactsDB.entries
    local function Teach(id, copper)
        table.insert(entries["trainer:" .. id].skills, { name = "Expert Blacksmith", skillReq = "Blacksmithing 125", priceCopper = copper, levelReq = 20 })
    end
    Teach(11, 5000)
    Teach(12, 4500)
    local rank = FM.ProfessionRanksAhead({ name = "Blacksmithing", skill = 120, max = 150, char = FM.PlayerName(), current = true }, 225)[1]
    H.eq(rank.cost, 5000, "the nearer one's price, though the other asks less")
    local place, cost, why, maybe = FM.RankNow(rank)
    Has(place, "Therum, Stormwind City", "in Stormwind")
    Has(why, "nearest to you, also Kalinda (Darnassus)", "why")
    H.eq(maybe, nil, "nobody nearer")
    w.Go(DARNASSUS)
    place, cost, why, maybe = FM.RankNow(rank)
    Has(place, "Kalinda, Darnassus", "in Darnassus")
    H.same({ cost, maybe or "-" }, { 4500, "-" }, "its price, it stands nearest")
    entries["trainer:12"].skills = {}
    rank = FM.ProfessionRanksAhead({ name = "Blacksmithing", skill = 120, max = 150, char = FM.PlayerName(), current = true }, 225)[1]
    place, cost, why, maybe = FM.RankNow(rank)
    Has(place, "Therum", "the one that teaches it")
    H.same({ why, maybe }, { "the only one known", "maybe also Old Smith (Darnassus), not opened yet" }, "a nearer one of the rank")
end)

H.test("one rule: the other faction's are out; equally far and without your place the order stays the same", function()
    local w = Load({ trainers = { { id = 9, name = "Saru", map = ORGRIMMAR, price = 100, side = "Horde", by = "Orcish" }, ELDER }, map = ORGRIMMAR })
    Has(Plain(w.FM.TableWhereCell(w.row)), "Kalinda", "not the one of the other faction's city")
    -- Track with nobody but vendors of a limited stock: the other faction's nearer one is out too, and alone it is nobody
    local grunt = { id = 8, name = "Grunt", map = ORGRIMMAR, flux = 50, side = "Horde", by = "Orcish" }
    for _, left in ipairs({ 3, -1 }) do
        grunt.fluxLeft = left
        w = Load({ trainers = { ELDER }, vendors = { grunt, { id = 22, name = "Saenorion", map = DARNASSUS, flux = 100, fluxLeft = 3 } }, map = ORGRIMMAR })
        H.eq(w.FM.TrackTarget(FLUX).npc, "Saenorion", "Track, the other's stock " .. left)
        w = Load({ trainers = { ELDER }, vendors = { grunt }, map = ORGRIMMAR })
        H.eq(w.FM.TrackTarget(FLUX), nil, "Track leads to nobody rather than to the other faction, its stock " .. left)
    end
    local twins = { { id = 15, name = "Second", map = STORMWIND, price = 100 }, { id = 14, name = "First", map = STORMWIND, price = 900 } }
    w = Load({ trainers = twins })
    Has(Plain(w.FM.TableWhereCell(w.row)), "First", "the lower NPC ID, not the cheaper one")
    w = Load({ trainers = twins, nowhere = true })
    Has(Plain(w.FM.TableWhereCell(w.row)), "First", "your place not known: still a name")
    Has(w.Tip(w.FM.TipLearn, w.row), "one of 2 known", "without calling it the nearest")
    local mark = w.FM.LearnMark(w.row.craft)
    H.eq(w.FM.LearnMark(w.row.craft), mark, "and not worked out anew at every question")
end)

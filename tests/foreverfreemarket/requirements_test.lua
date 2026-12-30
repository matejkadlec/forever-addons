-- ForeverFreeMarket: a recipe's requirements by ID (FRV-522) and the camp features' shared cooldown (FRV-523). Rules:
--   * FRV-522: a spell focus that a camp feature of another name serves is found by the recipe's spell in the client's
--     data (trade/RequirementData.lua FM.CRAFT_STATION, made by tools/build_requirements.py): a flask's "Alchemy Lab" is
--     the character's Camping recipe "Alchemy Laboratory" (item 279990). The tool is then named as that station, and
--     FRV-362's rules apply unchanged (checked, bought once per plan, counted in the cost). Without that Camping
--     recipe, or for a recipe the data has no entry for, the tool stays as ForeverArtisan names it
--   * a tool that can never be bought (FM.CRAFT_TOOL, crafted: the Philosopher's Stone, items 9149 and 13503, bound on
--     pickup) is checked by its items: any of them held, no line; none, the red line "Needs a Philosopher's Stone: craft
--     it once." and the confidence of a station you lack (x 0.8), also when its name finds one of its items. A recipe
--     without an entry keeps "could not check". A flask that needs both (Flask of Petrification: "Alchemy Lab,
--     Philosopher's Stone") has one station and one tool (FM.CraftRequirements: the Stone by its name, else by the
--     client's order, the spell focus first); without the Camping recipe the Alchemy Lab keeps "could not check" (review
--     round 1)
--   * FRV-532: a spell focus the world provides (FM.CRAFT_FOCUS by the recipe's spell): free (a city's Anvil, focus 1,
--     or Forge, 3) it is no station and no tool, no line, no cost, no confidence cut, also when the character has a
--     Camping recipe "Anvil" he has not learned (the Anvil recipes stay on Craft); place-bound (the Black Anvil and
--     Black Forge of Blackrock Depths) one orange line "Only at the Black Anvil (Blackrock Depths)." with the confidence
--     cut, nothing bought. The Master Forge stays a station (FRV-362). Every tool is checked by its items (any
--     Blacksmith Hammer: a Mithril one held, no line); one you lack is bought at a vendor's price (the contacts', else
--     the client's buy price of an item QuestieDB says a vendor sells), else at the AH's lowest; none anywhere, a red
--     line. A recipe with two tools (Engineering's hammer and spanner) has both by their items
--   * FRV-545: the same table names the station of every recipe whose spell focus a camp feature of its own name serves,
--     for a recipe ForeverArtisan lists without tools: Cooking's Iron Oven recipes (focus 2257) have the station Iron
--     Oven, learned or not, and a cook under 300 is told he cannot place one. A name that is that station already (a
--     Sewing Machine) changes nothing, also next to a tool whose name is not known. The Cooking Fire (focus 4) is free:
--     no station, no tool line. A Moonwell (Mooncloth) and the Crusader's Loom and Tanning Rack stand in certain places
--     no camp feature serves: "Only at a Moonwell.", nothing bought, never "could not check"
--   * FRV-523: camp features share one cooldown of 1 hour. In a plan, the first station's picks are as before; each
--     further, different station's picks get the orange note "Camp features share a 1 hour cooldown: place a Sewing
--     Machine an hour after a Tanning Rack, or use one someone placed." (after the station before it). While the
--     cooldown runs (read from a camp feature held in bags or bank with C_Container.GetItemCooldown; not known counts as
--     not running) the first station's picks say "Your camp features are on cooldown for 37 min: use a placed Tanning
--     Rack, or wait." Only picks in the plan that craft; amounts, order and confidence stay; a frozen pick's note of an
--     earlier plan is not doubled
-- Whether the game sees it so (a flask's "Alchemy Lab" met at a placed Laboratory, the cooldown's answer) is the
-- in-game test's.

local H = require("harness")

local SOURCE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/sources/", "trade/RequirementData.lua",
    "trade/CooldownData.lua", "trade/Cooldowns.lua" }
local PICK_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/sources/",
    "trade/RequirementData.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/",
    "trade/CooldownData.lua", "trade/Cooldowns.lua" }

local LAB, STONE, ALCH_STONE = "279990", "9149", "13503"
local SEWING, TANNING = "279945", "279941"
local RED, ORANGE = "|cFFFF5555", "|cFFFF9933"
local NOW_MINUTES = 400000

local function Plain(text) return text and (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- The stations' tooltips (the skill each asks for to be placed) and the units you hold (held[key])
local function Stub(FM, env)
    local tips = {
        [tonumber(LAB)] = { "Alchemy Laboratory", "Requires Alchemy (300)" },
        [tonumber(SEWING)] = { "Sewing Machine", "Requires Leatherworking (300)" },
        [tonumber(TANNING)] = { "Tanning Rack", "Requires Leatherworking (125)" },
    }
    env.C_TooltipInfo = { GetItemByID = function(id)
        local lines = {}
        for i, text in ipairs(tips[id] or {}) do lines[i] = { leftText = text } end
        return { lines = lines }
    end }
    env.C_Item = { RequestLoadItemDataByID = function() end }
    local held = {}
    FM.Owned = function(key)
        local n = held[key] or 0
        return n, n, n, n
    end
    FM.InMail = function() return 0, 0, 0 end
    return held
end

-- An alchemist at 300 with these recipes (ForeverArtisan's Alchemy DB)
local function Recipe(id, itemId, tool, extra)
    local r = { id = id, itemId = itemId, learned = true, reagents = { { id = 8846, n = 7 } } }
    if tool then r.tools = { { name = tool } } end
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end

local function Alchemist(env, recipes)
    env.ForeverArtisanAlchemyDB = { chars = { ["Tester-TestRealm-1"] = { skill = 300, skillMax = 300, recipes = recipes } } }
end

-- The Camping recipe of the Alchemy Laboratory, learned or not
local function LabRecipe(learned)
    return Recipe(1263078, tonumber(LAB), nil, { group = "Camping", name = "Alchemy Laboratory", learned = learned or false })
end

---------------------------------------------------------------- the data

H.test("requirements by ID: the client's data names the flasks' Laboratory, the transmutes' Stones and the camp features", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    H.eq(FM.CRAFT_STATION[17635], tonumber(LAB), "Flask of the Titans: the Alchemy Laboratory")
    H.eq(FM.CRAFT_STATION[1293562], tonumber(LAB), "Flask of Natural Swiftness: the Alchemy Laboratory")
    H.eq(FM.CRAFT_STATION[17187], nil, "Transmute: Arcanite needs no station")
    H.same(FM.CRAFT_TOOL[17187], { { 9149, 13503, crafted = true } },
        "Transmute: Arcanite: a Philosopher's Stone or an Alchemist's Stone, never bought")
    H.same(FM.CRAFT_TOOL[1213548], { { 9149, 13503, crafted = true } }, "Flask of the Old Gods: the Stone too")
    H.eq(FM.CRAFT_TOOL[17635], nil, "Flask of the Titans needs no Stone")
    -- FRV-532: the world's focuses and every tool by its items
    H.eq(FM.CRAFT_FOCUS[3293], true, "Copper Battle Axe: the Anvil, free in the world")
    H.eq(FM.CRAFT_FOCUS[15293], "Blackrock Depths", "Dark Iron Mail: the Black Anvil, in Blackrock Depths")
    H.eq(FM.CRAFT_FOCUS[16988], nil, "Hammer of the Titans: the Master Forge, a camp feature")
    H.eq(FM.CRAFT_FOCUS[17635], nil, "Flask of the Titans: the Alchemy Lab, a camp feature's alias")
    H.same(FM.CRAFT_TOOL[3293], { { 5956, 260811, 285280, 285281 } },
        "Copper Battle Axe: any Blacksmith Hammer (the vendor's, the Gnomish Army Knife, Mithril, Arcanite)")
    H.same(FM.CRAFT_TOOL[3926], { { 5956, 260811, 285280, 285281 }, { 6219, 260811 } },
        "Copper Modulator: a hammer and an Arclight Spanner, in the client's order")
    H.eq(FM.CRAFT_TOOL_PRICE[5956], 18, "the vendor's Blacksmith Hammer: 18c")
    H.eq(FM.CRAFT_TOOL_PRICE[285280], nil, "a bound hammer has no vendor price")
    H.eq(FM.CAMP_ITEMS[tonumber(TANNING)], true, "the Tanning Rack is a camp feature")
    H.eq(FM.CAMP_ITEMS[tonumber(LAB)], true, "the Alchemy Laboratory too")
    local n = 0
    for _ in pairs(FM.CAMP_ITEMS) do n = n + 1 end
    H.eq(n, 36, "36 camp features")
end)

---------------------------------------------------------------- the station by the recipe's spell (FRV-522)

H.test("requirements by ID: a flask's Alchemy Lab is the Camping recipe Alchemy Laboratory, found by the recipe's spell", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    Alchemist(env, {
        ["Flask of the Titans"] = Recipe(17635, 13510, "Alchemy Lab"),
        -- a recipe the data has no entry for: its tool stays as named
        ["Made-up Elixir"] = Recipe(99999, 9999, "Alchemy Lab"),
        ["Alchemy Laboratory"] = LabRecipe(false),
    })
    local byKey = FM.BuildSources().byKey
    H.same(byKey["13510"].stations, { { name = "Alchemy Laboratory", key = LAB, prof = "Alchemy", learned = false, skill = 300,
        spell = 1263078 } }, "the flask's station: the Alchemy Laboratory, not learned")
    H.same(byKey["13510"].tools, { "Alchemy Laboratory" }, "its tool named as the station")
    H.eq(byKey["9999"].stations, nil, "no entry: no station")
    H.same(byKey["9999"].tools, { "Alchemy Lab" }, "no entry: the tool as named")
    -- without the Camping recipe: as before
    Alchemist(env, { ["Flask of the Titans"] = Recipe(17635, 13510, "Alchemy Lab") })
    byKey = FM.BuildSources().byKey
    H.eq(byKey["13510"].stations, nil, "no Camping recipe: no station")
    H.same(byKey["13510"].tools, { "Alchemy Lab" }, "no Camping recipe: the tool as named")
end)

H.test("requirements by ID: a flask that needs the Alchemy Lab and a Stone has one station and one tool (review round 1)", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    Stub(FM, env)
    local lab = { name = "Alchemy Laboratory", key = LAB }
    local camp = { ["Alchemy Laboratory"] = lab }
    local stones = { 9149, 13503, crafted = true }
    -- the client's order, the Stone's name not known: the focus is the first tool, the Stone the last
    local tools, stations, toolItems = FM.CraftRequirements(17634, { "Alchemy Lab", "Philosopher's Stone" }, camp)
    H.same(tools, { "Alchemy Laboratory", "Philosopher's Stone" }, "the Laboratory and the Stone")
    H.same(stations, { lab }, "one station")
    H.same(toolItems, { ["Philosopher's Stone"] = stones }, "the Stone by its items")
    -- without the Camping recipe: the focus stays as named and is never taken for the Stone
    tools, stations, toolItems = FM.CraftRequirements(17634, { "Alchemy Lab", "Philosopher's Stone" }, nil)
    H.same(tools, { "Alchemy Lab", "Philosopher's Stone" }, "no Camping recipe: as named")
    H.same(stations, {}, "no Camping recipe: no station")
    H.same(toolItems, { ["Philosopher's Stone"] = stones }, "no Camping recipe: still the Stone by its items")
    -- the other order, the Stone's name known (R.names, else the client's cache)
    FM.R().names[STONE] = "Philosopher's Stone"
    tools, stations, toolItems = FM.CraftRequirements(17634, { "Philosopher's Stone", "Alchemy Lab" }, camp)
    H.same(tools, { "Philosopher's Stone", "Alchemy Laboratory" }, "the Stone found by its name")
    H.same(stations, { lab }, "the other order: one station")
    H.same(toolItems, { ["Philosopher's Stone"] = stones }, "the other order: the Stone by its items")
    FM.R().names[STONE] = nil
    env.C_Item.GetItemNameByID = function(id) return id == 13503 and "Alchemist's Stone" or nil end
    tools, _, toolItems = FM.CraftRequirements(17634, { "Alchemist's Stone", "Alchemy Lab" }, camp)
    H.same(tools, { "Alchemist's Stone", "Alchemy Laboratory" }, "the name from the client's cache")
    H.same(toolItems, { ["Alchemist's Stone"] = stones }, "that tool by its items")
    -- the focus alone, the Stone alone, no entry
    tools, stations, toolItems = FM.CraftRequirements(17635, { "Alchemy Lab" }, camp)
    H.same(tools, { "Alchemy Laboratory" }, "Flask of the Titans: the station")
    H.eq(toolItems, nil, "Flask of the Titans: no tool by items")
    tools, stations, toolItems = FM.CraftRequirements(17187, { "Philosopher's Stone" }, camp)
    H.same(tools, { "Philosopher's Stone" }, "a transmute: its Stone")
    H.same(stations, {}, "a transmute: no station")
    H.same(toolItems, { ["Philosopher's Stone"] = stones }, "a transmute: the Stone by its items")
    tools, stations, toolItems = FM.CraftRequirements(99999, { "Alchemy Lab", "Philosopher's Stone" }, camp)
    H.same(tools, { "Alchemy Lab", "Philosopher's Stone" }, "no entry: as named")
    H.same(stations, {}, "no entry: no station")
    H.eq(toolItems, nil, "no entry: no tool by items")
    -- a station listed by its own name and by the focus it serves is named once
    tools, stations = FM.CraftRequirements(17635, { "Alchemy Laboratory", "Alchemy Lab" }, camp)
    H.same(tools, { "Alchemy Laboratory" }, "named once")
    H.same(stations, { lab }, "named once: one station")
end)

-- The plan of one row (key, its craft, selling at sell) with the AH given: the material, the Laboratory at labPrice
-- (false: none on the AH), everything else at its sell price. Returns its pick (or nil) and the pass's output
local function Records(perInterval)
    local B = require("fixtures").Base36
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3] = B(10000), B(50)
        f[9] = B(360)
        f[10], f[11] = B(perInterval), B(3)
        f[22] = B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

local loaded -- the namespace of the last SetupPicks, for Lines
local function SetupPicks()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", PICK_FILES)
    loaded = FM
    FM.InitializeSavedData()
    H.ListsAtRow(FM) -- (how a plan is made, not the price rule: FRV-1022)
    local held = Stub(FM, env)
    FM.GetSettings().tablePicksDynamic = false
    FM.GetSettings().tablePicksFormula = "ppg"
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 1000000 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.Deposit = function(_, n) return n or 1 end
    return FM, env, held
end

local function Row(key, craft, sell)
    sell = sell or 10000
    return { key = key, craft = craft, learned = true, sell = sell, usual = sell, cost = 1000, profit = sell * 0.95 - 1000,
        qty = 50, own = 0, sold12 = 30, parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
end

local function PlanRows(FM, env, rows, prof, labPrice)
    local sells = {}
    for _, row in ipairs(rows) do
        sells[row.key] = row.sell
        FM.R().items[row.key] = FM.R().items[row.key] or { d = Records(27) }
    end
    local view = { Get = function(key)
        if key == "900" then return { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } end
        if key == LAB then return labPrice and { ladder = { { labPrice, 3 } }, qty = 3, own = 0 } or nil end
        if key == STONE or key == ALCH_STONE then return nil end
        return { ladder = { { sells[key] or 10000, 50 } }, qty = 50, own = 0 }
    end }
    local out = { crafts = rows }
    FM.ComputePicks(out, { view = view, sources = { profs = { { short = prof, skill = 300 } } }, now = env.clock,
        nowMinutes = NOW_MINUTES }, function() end)
    env.FlushTimers()
    local by = {}
    for _, p in ipairs(out.picks or {}) do by[p.key] = p end
    return by, out
end

-- A pick's note lines (without colors) that contain the text, with their colors
local function Lines(pick, text)
    local found = {}
    for _, r in ipairs(pick and pick.reasons or {}) do
        -- (a crafting station's line is written when the tooltip shows it, FRV-740)
        if r[1] == "t" then
            local line, color = loaded.PickStationText(pick, pick.stations[r[2]])
            r = { "n", line, color }
        end
        if r[1] == "n" and Plain(r[2]):find(text, 1, true) then found[#found + 1] = { Plain(r[2]), r[3] } end
    end
    return found
end

H.test("requirements by ID: a flask's plan buys one Alchemy Laboratory and counts it, none when you hold one", function()
    local FM, env, held = SetupPicks()
    local function Flask(learned)
        Alchemist(env, { ["Flask of the Titans"] = Recipe(17635, 13510, "Alchemy Lab"), ["Alchemy Laboratory"] = LabRecipe(learned) })
        return FM.BuildSources().byKey["13510"]
    end
    -- one held: nothing to buy
    held[LAB] = 1
    local by = PlanRows(FM, env, { Row("13510", Flask(false), 100000) }, "Alch", 21600)
    local free = by["13510"]
    H.eq(free and free.kind, "craft", "a pick")
    H.same(Lines(free, "Alchemy La"), { { "Alchemy Laboratory, in your bags" } }, "its line")
    H.same(free.toolsToBuy, {}, "nothing to buy")
    held[LAB] = nil
    H.same(Lines(free, "could not check"), {}, "no could not check")
    -- none: the plan buys one on the AH (2g 16s) and the pick pays it
    by = PlanRows(FM, env, { Row("13510", Flask(false), 100000) }, "Alch", 21600)
    local pick = by["13510"]
    H.eq(pick and pick.kind, "craft", "still a pick")
    H.same(pick.toolsToBuy, { "Alchemy Laboratory" }, "the plan buys the Laboratory")
    H.same(Lines(pick, "Alchemy La"), { { "Alchemy Laboratory, buy one on the AH up to 2g 16s 0c", ORANGE } },
        "its line names the Laboratory")
    H.eq(math.abs(pick.expected - (free.expected - 21600)) <= 1, true, "Expected after the Laboratory's price")
    -- its Blueprint learned and none held (FRV-740): placing one uses it up, so the plan still gets one
    pick = PlanRows(FM, env, { Row("13510", Flask(true), 100000) }, "Alch", 21600)["13510"]
    H.same(pick.toolsToBuy, { "Alchemy Laboratory" }, "its Blueprint learned: one to buy")
end)

---------------------------------------------------------------- the tool by its items (FRV-522)

-- A transmute's craft as FM.BuildSources makes it (its tools through FM.CraftRequirements); spell nil: no entry
local function Transmute(FM, spell)
    local tools, _, toolItems = FM.CraftRequirements(spell, { "Philosopher's Stone" }, nil)
    return { makes = 1, prof = "Alch", recipe = "Transmute: Arcanite", profName = "Alchemy", learned = true,
        tools = tools, toolItems = toolItems, spell = spell }
end

H.test("requirements by ID: a transmute finds a Philosopher's Stone or an Alchemist's Stone you hold; none, craft it once", function()
    local FM, env, held = SetupPicks()
    local function Plan()
        local by = PlanRows(FM, env, { Row("12360", Transmute(FM, 17187), 20000) }, "Alch")
        return by["12360"]
    end
    held[STONE] = 1
    local with = Plan()
    H.eq(with and with.kind, "craft", "a pick")
    H.same(Lines(with, "Philosopher's Stone"), {}, "a Philosopher's Stone held: no line")
    held[STONE], held[ALCH_STONE] = nil, 1
    H.same(Lines(Plan(), "Philosopher's Stone"), {}, "an Alchemist's Stone held: no line")
    -- its name finds the Philosopher's Stone among the items known, you hold the Alchemist's Stone: still yours
    FM.R().names[STONE] = "Philosopher's Stone"
    H.same(Lines(Plan(), "Philosopher's Stone"), {}, "the name finds item 9149, item 13503 held: no line")
    held[ALCH_STONE] = nil
    local without = Plan()
    H.eq(without and without.kind, "craft", "none held: still a pick")
    H.same(Lines(without, "Philosopher's Stone"), { { "Needs a Philosopher's Stone: craft it once.", RED } }, "the red line")
    H.eq(without.conf, with.conf, "its Confidence is the chance to sell: the stone changes nothing of it (FRV-1022)")
    H.same(without.toolsToBuy or {}, {}, "nothing to buy")
end)

H.test("requirements by ID: a recipe without an entry keeps could not check, as before", function()
    local FM, env = SetupPicks()
    local by = PlanRows(FM, env, { Row("12360", Transmute(FM, nil), 20000) }, "Alch")
    H.same(Lines(by["12360"], "Philosopher's Stone"), { { "Needs Philosopher's Stone (could not check if you have one).", ORANGE } },
        "no spell, no entry: the orange line")
end)

H.test("requirements by ID: Flask of Petrification's plan buys one Laboratory and checks its Stone (review round 1)", function()
    local FM, env, held = SetupPicks()
    local function Flask(lab)
        local recipes = { ["Flask of Petrification"] = Recipe(17634, 13506, nil,
            { tools = { { name = "Alchemy Lab" }, { name = "Philosopher's Stone" } } }) }
        if lab then recipes["Alchemy Laboratory"] = LabRecipe(false) end
        Alchemist(env, recipes)
        return FM.BuildSources().byKey["13506"]
    end
    local craft = Flask(true)
    H.same(craft.tools, { "Alchemy Laboratory", "Philosopher's Stone" }, "its tools: the Laboratory and the Stone")
    H.eq(#craft.stations, 1, "one station")
    -- no Laboratory (one on the AH) and no Stone: the plan buys one Laboratory, the Stone has its red line
    local pick = PlanRows(FM, env, { Row("13506", craft, 100000) }, "Alch", 21600)["13506"]
    H.eq(pick and pick.kind, "craft", "a pick")
    H.same(pick.toolsToBuy, { "Alchemy Laboratory" }, "one Laboratory to buy")
    H.same(Lines(pick, "Alchemy La"), { { "Alchemy Laboratory, buy one on the AH up to 2g 16s 0c", ORANGE } },
        "one line about the Laboratory")
    H.same(Lines(pick, "Philosopher's Stone"), { { "Needs a Philosopher's Stone: craft it once.", RED } }, "the Stone's red line")
    -- a Stone held: no line about it
    held[STONE] = 1
    pick = PlanRows(FM, env, { Row("13506", Flask(true), 100000) }, "Alch", 21600)["13506"]
    H.same(Lines(pick, "Philosopher's Stone"), {}, "a Stone held: no line")
    -- no Camping recipe: the Alchemy Lab could not be checked, as before, and is not taken for the Stone
    held[STONE] = nil
    pick = PlanRows(FM, env, { Row("13506", Flask(false), 100000) }, "Alch", 21600)["13506"]
    H.same(Lines(pick, "Alchemy Lab"), { { "Needs Alchemy Lab (could not check if you have one).", ORANGE } },
        "no Camping recipe: the orange line, as before")
    H.same(Lines(pick, "Philosopher's Stone"), { { "Needs a Philosopher's Stone: craft it once.", RED } },
        "no Camping recipe: the Stone's red line")
end)

---------------------------------------------------------------- the world's focuses and tools by their items (FRV-532)

local HAMMER, MITHRIL_HAMMER = "5956", "285280"
local AXE, DARK_IRON_MAIL, TITANS, MODULATOR = 3293, 15293, 16988, 3926

H.test("world focuses: a city's Anvil is no station and no tool, also with a Camping recipe Anvil; the Black Anvil names its place", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    Stub(FM, env)
    local hammer, spanner = FM.CRAFT_TOOL[MODULATOR][1], FM.CRAFT_TOOL[MODULATOR][2]
    local anvil = { name = "Anvil", key = "279988", prof = "Blacksmithing", learned = false }
    -- the hammer's name not known: the focus is the first tool, the hammer the last
    local tools, stations, toolItems, places = FM.CraftRequirements(AXE, { "Anvil", "Blacksmith Hammer" }, { Anvil = anvil })
    H.same(tools, { "Blacksmith Hammer" }, "Copper Battle Axe: the Anvil is gone")
    H.same(stations, {}, "no station, though a Camping recipe is named Anvil")
    H.same(toolItems, { ["Blacksmith Hammer"] = hammer }, "the hammer by its items")
    H.eq(places, nil, "no place")
    -- the hammer's name known: the same
    FM.R().names[HAMMER] = "Blacksmith Hammer"
    tools, stations, toolItems = FM.CraftRequirements(AXE, { "Anvil", "Blacksmith Hammer" }, nil)
    H.same(tools, { "Blacksmith Hammer" }, "the name known: the Anvil is gone")
    H.same(toolItems, { ["Blacksmith Hammer"] = hammer }, "the name known: the hammer by its items")
    -- a recipe that needs only the Anvil (the Arcanite Blacksmith Hammer's): no tool at all
    tools, stations, toolItems = FM.CraftRequirements(1317964, { "Anvil" }, { Anvil = anvil })
    H.same(tools, {}, "only the Anvil: no tool")
    H.same(stations, {}, "only the Anvil: no station")
    H.eq(toolItems, nil, "only the Anvil: no tool by items")
    -- the Black Anvil: a tool with its place, never a station
    tools, stations, toolItems, places = FM.CraftRequirements(DARK_IRON_MAIL, { "Black Anvil", "Blacksmith Hammer" }, nil)
    H.same(tools, { "Black Anvil", "Blacksmith Hammer" }, "Dark Iron Mail: the Black Anvil and the hammer")
    H.same(stations, {}, "Dark Iron Mail: no station")
    H.same(places, { ["Black Anvil"] = "Blackrock Depths" }, "the Black Anvil's place")
    H.same(toolItems, { ["Blacksmith Hammer"] = hammer }, "Dark Iron Mail: the hammer by its items")
    -- the Master Forge stays a station (FRV-362)
    local forge = { name = "Master Forge", key = "279955", prof = "Blacksmithing", learned = false }
    tools, stations, toolItems, places = FM.CraftRequirements(TITANS, { "Master Forge", "Blacksmith Hammer" },
        { ["Master Forge"] = forge })
    H.same(tools, { "Master Forge", "Blacksmith Hammer" }, "Hammer of the Titans: the Master Forge and the hammer")
    H.same(stations, { forge }, "the Master Forge is a station")
    H.same(toolItems, { ["Blacksmith Hammer"] = hammer }, "Hammer of the Titans: the hammer by its items")
    H.eq(places, nil, "Hammer of the Titans: no place")
    -- two tools, their names not known: each by the client's order after the Anvil
    FM.R().names[HAMMER] = nil
    tools, stations, toolItems = FM.CraftRequirements(MODULATOR, { "Anvil", "Blacksmith Hammer", "Arclight Spanner" }, nil)
    H.same(tools, { "Blacksmith Hammer", "Arclight Spanner" }, "Copper Modulator: the hammer and the spanner")
    H.same(toolItems, { ["Blacksmith Hammer"] = hammer, ["Arclight Spanner"] = spanner }, "both by their items")
    -- the spanner's name known, listed first: found by its name, the hammer takes the position left
    FM.R().names["6219"] = "Arclight Spanner"
    tools, stations, toolItems = FM.CraftRequirements(MODULATOR, { "Anvil", "Arclight Spanner", "Blacksmith Hammer" }, nil)
    H.same(toolItems, { ["Blacksmith Hammer"] = hammer, ["Arclight Spanner"] = spanner }, "the other order: both right")
end)

-- A smith at 300 with these recipes (ForeverArtisan's Blacksmithing DB)
local function Smith(env, recipes)
    env.ForeverArtisanBlacksmithingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 300, skillMax = 300, recipes = recipes } } }
end

local function SmithRecipe(id, itemId, tools)
    local list = {}
    for i, name in ipairs(tools) do list[i] = { name = name } end
    return { id = id, itemId = itemId, learned = true, reagents = { { id = 2840, n = 12 } }, tools = list }
end

-- The camp Anvil's Camping recipe, not learned
local function CampAnvil()
    return { id = 1263041, itemId = 279988, learned = false, group = "Camping", name = "Anvil", reagents = { { id = 3575, n = 4 } } }
end

H.test("world focuses: a smith without the camp Anvil keeps his anvil recipes on Craft; the Black Anvil's recipe its place", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    Stub(FM, env)
    Smith(env, {
        ["Copper Battle Axe"] = SmithRecipe(AXE, 3488, { "Anvil", "Blacksmith Hammer" }),
        ["Dark Iron Mail"] = SmithRecipe(DARK_IRON_MAIL, 11606, { "Black Anvil", "Blacksmith Hammer" }),
        ["Anvil"] = CampAnvil(),
    })
    local byKey = FM.BuildSources().byKey
    local axe = byKey["3488"]
    H.eq(axe.stations, nil, "the Copper Battle Axe needs no station")
    H.same(axe.tools, { "Blacksmith Hammer" }, "only its hammer")
    H.eq((FM.StationsPass(axe, { stations = false })), true, "it passes Craft's default filters")
    local mail = byKey["11606"]
    H.eq(mail.stations, nil, "Dark Iron Mail: no station")
    H.same(mail.focusPlaces, { ["Black Anvil"] = "Blackrock Depths" }, "Dark Iron Mail: the Black Anvil's place")
end)

-- A smith's craft as FM.BuildSources makes it (its tools through FM.CraftRequirements)
local function SmithCraft(FM, spell, names, recipe)
    local tools, stations, toolItems, places = FM.CraftRequirements(spell, names, nil)
    return { makes = 1, prof = "BS", recipe = recipe, profName = "Blacksmithing", learned = true, tools = tools,
        stations = stations[1] and stations or nil, toolItems = toolItems, focusPlaces = places, spell = spell }
end

H.test("world focuses: a pick of an anvil recipe names no Anvil; any hammer held counts, none is bought at a vendor's price", function()
    local FM, env, held = SetupPicks()
    local sells = {}
    FM.QuestieSells = function(key) return sells[key] or false end
    local function Plan()
        local craft = SmithCraft(FM, AXE, { "Anvil", "Blacksmith Hammer" }, "Copper Battle Axe")
        return PlanRows(FM, env, { Row("3488", craft, 20000) }, "BS")["3488"]
    end
    -- a Mithril Blacksmith Hammer held: no line about the Anvil or the hammer, nothing to buy
    held[MITHRIL_HAMMER] = 1
    local with = Plan()
    H.eq(with and with.kind, "craft", "a pick")
    H.same(Lines(with, "Anvil"), {}, "no Anvil line")
    H.same(Lines(with, "Hammer"), {}, "a Mithril Blacksmith Hammer is a hammer: no line")
    H.same(with.toolsToBuy or {}, {}, "nothing to buy")
    -- none held, a vendor QuestieDB names sells it: the client's buy price
    held[MITHRIL_HAMMER] = nil
    sells[HAMMER] = true
    local pick = Plan()
    H.same(Lines(pick, "Hammer"), { { "Needs a Blacksmith Hammer: you have none, one is in the plan (18c at a vendor).", ORANGE } },
        "the vendor's hammer at its buy price")
    H.same(pick.toolsToBuy, { "Blacksmith Hammer" }, "the plan buys the hammer")
    H.eq(#pick.toolItems["Blacksmith Hammer"] > 1, true, "and keeps the items that will do for it, for its step (FRV-1213)")
    H.same(Lines(pick, "Anvil"), {}, "still no Anvil line")
    H.eq(math.abs(pick.conf - with.conf) < 1e-9, true, "no confidence cut")
    -- the price ForeverArtisan's contacts saw wins over the client's
    FM.VendorUnit = function(key) return key == HAMMER and 25 or nil end
    H.same(Lines(Plan(), "Hammer"), { { "Needs a Blacksmith Hammer: you have none, one is in the plan (25c at a vendor).", ORANGE } },
        "the contacts' price")
    -- no vendor known: the AH's lowest of its items
    FM.VendorUnit = function() return nil end
    sells[HAMMER] = nil
    local ah = Lines(Plan(), "Hammer")
    H.eq(#ah, 1, "one line")
    H.eq(ah[1] and ah[1][1]:find("at a vendor", 1, true), nil, "on the AH, not at a vendor")
end)

H.test("world focuses: a pick of the Black Anvil names its place and buys nothing for it", function()
    local FM, env, held = SetupPicks()
    held[HAMMER] = 1
    local free = PlanRows(FM, env, { Row("3488", SmithCraft(FM, AXE, { "Anvil", "Blacksmith Hammer" }, "Copper Battle Axe"),
        20000) }, "BS")["3488"]
    local craft = SmithCraft(FM, DARK_IRON_MAIL, { "Black Anvil", "Blacksmith Hammer" }, "Dark Iron Mail")
    local pick = PlanRows(FM, env, { Row("3488", craft, 20000) }, "BS")["3488"]
    H.eq(pick and pick.kind, "craft", "a pick")
    H.same(Lines(pick, "Black Anvil"), { { "Only at the Black Anvil (Blackrock Depths).", ORANGE } }, "its place")
    H.same(Lines(pick, "could not check"), {}, "no could not check")
    H.same(pick.toolsToBuy or {}, {}, "nothing to buy")
    H.eq(pick.conf, free.conf, "its Confidence is the chance to sell: the place changes nothing of it (FRV-1022)")
end)

---------------------------------------------------------------- the station of a recipe without named tools (FRV-545)

local OVEN, POACHED_SALMON, SPIDER_KABOB, MOONCLOTH = "279982", 18244, 6412, 18560

-- A cook at this skill with Poached Sunscale Salmon (the Iron Oven), Kaldorei Spider Kabob (a Cooking Fire) and the Iron
-- Oven's Camping recipe, learned or not: ForeverArtisan lists Cooking's recipes without tools
local function Cook(env, skill, learned)
    env.ForeverArtisanCookingDB = { chars = { ["Tester-TestRealm-1"] = { skill = skill, skillMax = 300, recipes = {
        ["Poached Sunscale Salmon"] = Recipe(POACHED_SALMON, 13932),
        ["Kaldorei Spider Kabob"] = Recipe(SPIDER_KABOB, 5472),
        ["Iron Oven"] = { id = 1263067, itemId = tonumber(OVEN), learned = learned, group = "Camping", name = "Iron Oven",
            reagents = { { id = 3575, n = 4 } } },
    } } } }
end

-- The Iron Oven's own tooltip: the skill it asks for to be placed
local function StubOven(env)
    local old = env.C_TooltipInfo.GetItemByID
    env.C_TooltipInfo.GetItemByID = function(id)
        if id == tonumber(OVEN) then return { lines = { { leftText = "Iron Oven" }, { leftText = "Requires Cooking (300)" } } } end
        return old(id)
    end
end

H.test("station without named tools: an Iron Oven recipe has its station, a Cooking Fire recipe none", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    Stub(FM, env)
    StubOven(env)
    H.eq(FM.CRAFT_STATION[POACHED_SALMON], tonumber(OVEN), "Poached Sunscale Salmon: the Iron Oven")
    H.eq(FM.CRAFT_STATION[SPIDER_KABOB], nil, "Kaldorei Spider Kabob: no station")
    H.eq(FM.CRAFT_FOCUS[SPIDER_KABOB], true, "its Cooking Fire is free")
    Cook(env, 288, false)
    local byKey = FM.BuildSources().byKey
    local salmon, kabob = byKey["13932"], byKey["5472"]
    H.same(salmon.tools, { "Iron Oven" }, "the salmon's tool")
    H.same(salmon.stations, { { name = "Iron Oven", key = OVEN, prof = "Cooking", learned = false, skill = 288,
        spell = 1263067 } }, "the salmon's station")
    H.same(kabob.tools, {}, "the kabob needs no tool")
    H.eq(kabob.stations, nil, "the kabob needs no station")
    -- a cook at 288 cannot place one: he is told so; the kabob passes
    H.same({ FM.StationsPass(salmon, { stations = true }) }, { false,
        "needs an Iron Oven (Cooking 300, you have 288; Over skill level for crafting stations is off)" }, "at 288")
    H.eq((FM.StationsPass(kabob, { stations = false })), true, "the kabob passes Craft's default filters")
    -- its Blueprint learned: yours
    Cook(env, 300, true)
    salmon = FM.BuildSources().byKey["13932"]
    H.eq(salmon.stations[1].learned, true, "learned")
    H.eq((FM.StationsPass(salmon, { stations = false })), true, "it passes")
    -- no Camping recipe of it known: as before, nothing
    env.ForeverArtisanCookingDB.chars["Tester-TestRealm-1"].recipes["Iron Oven"] = nil
    salmon = FM.BuildSources().byKey["13932"]
    H.same(salmon.tools, {}, "no Camping recipe: no tool")
    H.eq(salmon.stations, nil, "no Camping recipe: no station")
end)

H.test("station without named tools: the plan of an Iron Oven recipe buys one, none once you hold one", function()
    local FM, env, held = SetupPicks()
    StubOven(env)
    local function Plan(learned)
        Cook(env, 300, learned)
        return PlanRows(FM, env, { Row("13932", FM.BuildSources().byKey["13932"], 100000) }, "Cook")["13932"]
    end
    for _, learned in ipairs({ false, true }) do
        local pick = Plan(learned)
        H.eq(pick and pick.kind, "craft", "a pick")
        H.same(pick.toolsToBuy, { "Iron Oven" }, "the plan buys one")
        H.eq(#Lines(pick, "Iron Oven, buy one on the AH up to"), 1, "its line")
    end
    held[OVEN] = 1
    H.same(Lines(Plan(false), "Iron Oven"), { { "Iron Oven, in your bags" } }, "one held: nothing to buy")
end)

H.test("station by the data: a name that is the station already changes nothing, also next to a tool not known by name", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    Stub(FM, env)
    local forge = { name = "Master Forge", key = "279955" }
    H.eq(FM.CRAFT_STATION[TITANS], 279955, "Hammer of the Titans: the Master Forge in the data too")
    -- another name of the hammer (a language the client's cache knows no name of): never renamed to the station
    local tools, stations, toolItems = FM.CraftRequirements(TITANS, { "Master Forge", "Schmiedehammer" }, { ["Master Forge"] = forge })
    H.same(tools, { "Master Forge", "Schmiedehammer" }, "both as named")
    H.same(stations, { forge }, "one station")
    H.same(toolItems, { Schmiedehammer = FM.CRAFT_TOOL[TITANS][1] }, "the hammer by its items")
    -- without the Camping recipe the tools stay as named
    tools, stations = FM.CraftRequirements(TITANS, { "Master Forge", "Blacksmith Hammer" }, nil)
    H.same(tools, { "Master Forge", "Blacksmith Hammer" }, "no Camping recipe: as named")
    H.same(stations, {}, "no Camping recipe: no station")
end)

H.test("certain places: Mooncloth names the Moonwell, a Crusader's recipe its station, nothing bought, never could not check", function()
    local FM, env = SetupPicks()
    local function Plan(spell, name)
        local tools, stations, toolItems, places = FM.CraftRequirements(spell, { name }, nil)
        H.same(stations, {}, name .. ": no station")
        local craft = { makes = 1, prof = "Tail", recipe = "?", profName = "Tailoring", learned = true, tools = tools,
            toolItems = toolItems, focusPlaces = places, spell = spell }
        return PlanRows(FM, env, { Row("14342", craft, 20000) }, "Tail")["14342"]
    end
    for _, case in ipairs({ { MOONCLOTH, "Moonwell", "Only at a Moonwell." },
        { 1224607, "Crusader's Loom", "Only at a Crusader's Loom." },
        { 1224615, "Crusader's Tanning Rack", "Only at a Crusader's Tanning Rack." } }) do
        local pick = Plan(case[1], case[2])
        H.eq(pick and pick.kind, "craft", case[2] .. ": a pick")
        H.same(Lines(pick, case[2]), { { case[3], ORANGE } }, case[2] .. ": its line")
        H.same(Lines(pick, "could not check"), {}, case[2] .. ": no could not check")
        H.same(pick.toolsToBuy or {}, {}, case[2] .. ": nothing to buy")
    end
end)

---------------------------------------------------------------- the camp cooldown (FRV-523)

local SHARE = "Camp features share a 1 hour cooldown: place %s an hour after %s, or use one someone placed."

H.test("camp cooldown: the notes of a plan's stations: none for one, the further ones after the one before", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    local N = FM.CampNotes
    H.same(N({ { "Tanning Rack" } }), {}, "one station: none")
    H.same(N({ { "Tanning Rack" }, {}, { "Tanning Rack" } }), {}, "the same station twice: none")
    H.same(N({ { "Tanning Rack" }, { "Sewing Machine" }, { "Tanning Rack" } }),
        { [2] = { SHARE:format("a Sewing Machine", "a Tanning Rack") } }, "two stations: the second's picks only")
    H.same(N({ { "Tanning Rack" }, { "Sewing Machine" }, { "Iron Oven" }, { "Sewing Machine" } }), {
        [2] = { SHARE:format("a Sewing Machine", "a Tanning Rack") },
        [3] = { SHARE:format("an Iron Oven", "a Sewing Machine") },
        [4] = { SHARE:format("a Sewing Machine", "a Tanning Rack") } }, "three: each after the one before it")
    H.same(N({ { "Tanning Rack", "Sewing Machine" } }), { [1] = { SHARE:format("a Sewing Machine", "a Tanning Rack") } },
        "one pick with two stations: the second one's note")
end)

H.test("camp cooldown: a running cooldown names the minutes left on the first station's picks; not known, none", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    local N = FM.CampNotes
    local COOL = "Your camp features are on cooldown for 37 min: use a placed Tanning Rack, or wait."
    H.same(N({ { "Tanning Rack" }, { "Tanning Rack" } }, 37 * 60 - 20), { [1] = { COOL }, [2] = { COOL } }, "37 min, both picks")
    H.same(N({ { "Tanning Rack" }, { "Sewing Machine" } }, 37 * 60), { [1] = { COOL },
        [2] = { SHARE:format("a Sewing Machine", "a Tanning Rack") } }, "with a second station")
    H.same(N({ { "Tanning Rack" } }, nil), {}, "not known: none")
    H.same(N({ { "Tanning Rack" } }, 0), {}, "over: none")
    H.same(N({ {} }, 600), {}, "no station: none")
end)

H.test("camp cooldown: read from a camp feature you hold; none held, on hold, over, secret or no answer: not known", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    local held = Stub(FM, env)
    env.clock = 100000
    local answer = { env.clock - 23 * 60, 3600, 1 }
    local asked = {}
    env.C_Container = { GetItemCooldown = function(id)
        asked[#asked + 1] = id
        return unpack(answer)
    end }
    H.eq(FM.CampCooldownLeft(), nil, "no camp feature held: not known")
    H.same(asked, {}, "and nothing asked")
    held[TANNING] = 1
    H.eq(FM.CampCooldownLeft(), 37 * 60, "a Tanning Rack held: 37 minutes left")
    H.eq(asked[#asked], tonumber(TANNING), "asked for the Tanning Rack")
    answer = { env.clock - 23 * 60, 3600, 0 }
    H.eq(FM.CampCooldownLeft(), nil, "on hold: none")
    answer = { env.clock - 3700, 3600, 1 }
    H.eq(FM.CampCooldownLeft(), nil, "over: none")
    answer = { 0, 0, 1 }
    H.eq(FM.CampCooldownLeft(), nil, "no cooldown: none")
    answer = { env.clock - 0.5, 1.5, 1 }
    H.eq(FM.CampCooldownLeft(), nil, "the global cooldown after a cast: none (review round 1)")
    answer = {}
    H.eq(FM.CampCooldownLeft(), nil, "no answer: not known")
    answer = { env.clock - 23 * 60, 3600, 1 }
    local IsSecret = FM.IsSecret
    FM.IsSecret = function(v) return v == 3600 end
    H.eq(FM.CampCooldownLeft(), nil, "a secret duration: not known")
    FM.IsSecret = IsSecret
    env.C_Container = { GetItemCooldown = function() error("no") end }
    H.eq(FM.CampCooldownLeft(), nil, "an error: not known")
    env.C_Container = nil
    H.eq(FM.CampCooldownLeft(), nil, "no API: not known")
end)

-- FRV-1006: the client's clock starts with the computer: such a start comes as a time before 0, or 2^32 ms ahead of the clock
H.test("camp cooldown: one that began before the computer's last start gives its real minutes, a start that fits nothing none", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    local held = Stub(FM, env)
    held[TANNING] = 1
    env.clock = 600 -- the computer runs for 10 minutes
    local start
    env.C_Container = { GetItemCooldown = function() return start, 3600, 1 end }
    start = env.GetTime() - 23 * 60
    H.eq(start < 0, true, "(it began before the start)")
    H.eq(FM.CampCooldownLeft(), 37 * 60, "a time before 0: 37 minutes left")
    start = env.GetTime() - 23 * 60 + 4294967.296
    H.eq(math.abs((FM.CampCooldownLeft() or 0) - 37 * 60) < 0.01, true, "2^32 ms ahead: 37 minutes, not thousands")
    start = env.GetTime() - 3700 + 4294967.296
    H.eq(FM.CampCooldownLeft(), nil, "over by then: no answer")
    start = env.GetTime() + 999999
    H.eq(FM.CampCooldownLeft(), nil, "a start that fits nothing: no answer")
end)

H.test("camp cooldown: the notes go on the plan's crafting picks only, and a frozen pick's earlier one is not doubled", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    local function P(kind, station, extra)
        return { kind = kind, extra = extra, reasons = {}, row = { craft = { stations = station and { { name = station } } or nil } } }
    end
    local picks = { P("craft", "Tanning Rack"), P("stock", "Sewing Machine"), P("craft", "Sewing Machine", true),
        P("flip"), P("wait", "Sewing Machine"), P("learn", "Iron Oven") }
    FM.AddCampNotes(picks)
    local function Texts(p)
        local out = {}
        for _, r in ipairs(p.reasons) do out[#out + 1] = r[2] end
        return out
    end
    H.same(Texts(picks[1]), {}, "the first station: none")
    H.same(Texts(picks[2]), {}, "a Stock pick crafts nothing: none")
    H.same(Texts(picks[3]), {}, "out of scope: none")
    H.same(Texts(picks[5]), { SHARE:format("a Sewing Machine", "a Tanning Rack") }, "Craft and wait: the note")
    H.same(Texts(picks[6]), { SHARE:format("an Iron Oven", "a Sewing Machine") }, "a recipe to learn: the note")
    H.eq(picks[5].reasons[1][3], ORANGE, "in orange")
    -- the plan made again (a frozen pick keeps its lines): one note still, and gone when it no longer applies
    picks[5].reasons[2] = { "n", "an earlier line" }
    FM.AddCampNotes(picks)
    H.same(Texts(picks[5]), { "an earlier line", SHARE:format("a Sewing Machine", "a Tanning Rack") }, "not doubled")
    picks[1].kind = "stock"
    picks[6].kind = "stock"
    FM.AddCampNotes(picks)
    H.same(Texts(picks[5]), { "an earlier line" }, "the Sewing Machine first now: its note gone")
end)

H.test("camp cooldown: a completed pick that stays shown is no station of the plan (FRV-1006)", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    local function P(station, done)
        return { kind = "craft", done = done, reasons = {}, row = { craft = { stations = { { name = station } } } } }
    end
    local picks = { P("Tanning Rack", true), P("Sewing Machine") }
    FM.AddCampNotes(picks, function() return nil end)
    H.same({ #picks[1].reasons, #picks[2].reasons }, { 0, 0 }, "the completed one brings the other no note")
    picks[1].done = nil
    FM.AddCampNotes(picks, function() return nil end)
    H.eq(#picks[2].reasons, 1, "with crafts left it does")
    picks[1].done = true
    FM.AddCampNotes(picks, function() return 600 end)
    H.same({ #picks[1].reasons, #picks[2].reasons }, { 0, 1 }, "the cooldown: named on the one still to craft")
end)

-- Until FRV-952 both were picks and the second one had the note; the rule itself is campstation_test.lua's
H.test("camp cooldown: of a Tanning Rack and a Sewing Machine recipe the plan has one, none while the cooldown runs, and no note", function()
    local FM, env, held = SetupPicks()
    FM.R().names[SEWING], FM.R().names[TANNING] = "Sewing Machine", "Tanning Rack"
    local function Craft(recipe, station, key)
        return { makes = 1, prof = "lw", recipe = recipe, profName = "Leatherworking", learned = true, tools = { station },
            stations = { { name = station, key = key, prof = "Leatherworking", learned = true, skill = 300 } } }
    end
    local rows = { Row("811", Craft("Rugged Armor Kit", "Tanning Rack", TANNING), 16000),
        Row("812", Craft("Devilsaur Leggings", "Sewing Machine", SEWING), 10000) }
    local by = PlanRows(FM, env, rows, "lw")
    H.same({ by["811"].extra or false, by["812"].extra }, { false, true }, "the better one, the other out of scope")
    -- one station only: a pick
    H.eq(PlanRows(FM, env, { rows[2] }, "lw")["812"].extra, nil, "alone it is a pick")
    -- a camp feature held, its cooldown running: neither
    held[TANNING] = 1
    env.C_Container = { GetItemCooldown = function() return env.clock - 23 * 60, 3600, 1 end }
    local waits = PlanRows(FM, env, rows, "lw")
    H.same({ waits["811"].extra, waits["812"].extra }, { true, true }, "on cooldown: both out of scope")
    H.eq(#Lines(waits["811"], "Later: needs a Tanning Rack, from " .. env.date("%H:%M", FM.Now() + 37 * 60) .. " (in 37 min)."), 1,
        "the time the client tells")
    for _, p in pairs({ by["811"], by["812"], waits["811"], waits["812"] }) do
        H.same(Lines(p, "Camp features share"), {}, "no note of two stations")
        H.same(Lines(p, "Your camp features"), {}, "nor of the cooldown")
    end
end)

H.test("camp cooldown: the notes are each character's own, another one's by its name", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    local function P(station, char)
        return { kind = "craft", reasons = {}, row = { craft = { stations = { { name = station } }, other = char and true, char = char } } }
    end
    local picks = { P("Tanning Rack"), P("Sewing Machine", "Bankalt"), P("Iron Oven", "Bankalt") }
    FM.AddCampNotes(picks, function(who) return who == "Bankalt" and 600 or nil end)
    local function Texts(p)
        local out = {}
        for _, r in ipairs(p.reasons) do out[#out + 1] = r[2] end
        return out
    end
    H.same(Texts(picks[1]), {}, "yours: one station, no cooldown")
    H.same(Texts(picks[2]), { "Bankalt's camp features are on cooldown for 10 min: use a placed Sewing Machine, or wait." }, "Bankalt's cooldown")
    H.same(Texts(picks[3]), { SHARE:format("an Iron Oven", "a Sewing Machine") }, "Bankalt's second station")
end)

---------------------------------------------------------------- every station in the data (FRV-740)

H.test("stations by ID: every crafting station is in the data, each a camp feature with the spell that places it (FRV-740)", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    local served = {}
    for _, item in pairs(FM.CRAFT_STATION) do served[item] = (served[item] or 0) + 1 end
    local known = { ["Alchemy Laboratory"] = 279990, ["Anarchist's Workbench"] = 279989, Fermenter = 279970,
        ["Iron Oven"] = 279982, Loom = 279959, ["Master Forge"] = 279955, ["Molten Foundry"] = 279952,
        ["Sewing Machine"] = 279945, ["Spinning Wheel"] = 279943, ["Tanning Rack"] = 279941 }
    for name, item in pairs(known) do
        H.eq((served[item] or 0) > 0, true, name .. ": recipes that need it")
        served[item] = nil
    end
    H.eq(next(served), nil, "no station the list above does not name")
    -- each camp feature is placed by one spell: the cast that tells the plan one stands
    local placed, n = {}, 0
    for spell, item in pairs(FM.CAMP_USE) do
        H.eq(FM.CAMP_ITEMS[item], true, "spell " .. spell .. " places a camp feature")
        H.eq(placed[item], nil, "item " .. item .. ": one spell")
        placed[item] = spell
    end
    for item in pairs(FM.CAMP_ITEMS) do
        n = n + 1
        H.eq(type(placed[item]), "number", "item " .. item .. ": its spell")
    end
    H.eq(n, 36, "36 camp features")
end)

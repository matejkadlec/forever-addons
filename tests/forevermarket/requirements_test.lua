-- ForeverMarket: a recipe's requirements by ID (FRV-522) and the camp features' shared cooldown (FRV-523). Rules:
--   * FRV-522: a spell focus that a camp feature of another name serves is found by the recipe's spell in the client's
--     data (trade/RequirementData.lua FM.CRAFT_STATION, made by tools/build_requirements.py): a flask's "Alchemy Lab" is
--     the character's Camping recipe "Alchemy Laboratory" (item 279990). The tool is then named as that station, and
--     FRV-362's rules apply unchanged (checked, bought once per plan, counted in the cost). Without that Camping
--     recipe, or for a recipe the data has no entry for, the tool stays as ForeverArtisan names it
--   * a tool that can never be bought (FM.CRAFT_TOOL: the Philosopher's Stone, items 9149 and 13503, bound on pickup) is
--     checked by its items: any of them held, no line; none, the red line "Needs a Philosopher's Stone: craft it once."
--     and the confidence of a station you lack (x 0.8), also when its name finds one of its items. A recipe without an
--     entry keeps "could not check". A flask that needs both (Flask of Petrification: "Alchemy Lab, Philosopher's
--     Stone") has one station and one tool (FM.CraftRequirements: the Stone by its name, else by the client's order,
--     the spell focus first); without the Camping recipe the Alchemy Lab keeps "could not check" (review round 1)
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

local SOURCE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Sources.lua", "trade/RequirementData.lua" }
local PICK_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Sources.lua",
    "trade/RequirementData.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Listings.lua", "trade/Picks.lua" }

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
    local FM = H.LoadAddon("addons/ForeverMarket", SOURCE_FILES)
    H.eq(FM.CRAFT_STATION[17635], tonumber(LAB), "Flask of the Titans: the Alchemy Laboratory")
    H.eq(FM.CRAFT_STATION[1293562], tonumber(LAB), "Flask of Natural Swiftness: the Alchemy Laboratory")
    H.eq(FM.CRAFT_STATION[17187], nil, "Transmute: Arcanite needs no station")
    H.same(FM.CRAFT_TOOL[17187], { 9149, 13503 }, "Transmute: Arcanite: a Philosopher's Stone or an Alchemist's Stone")
    H.same(FM.CRAFT_TOOL[1213548], { 9149, 13503 }, "Flask of the Old Gods: the Stone too")
    H.eq(FM.CRAFT_TOOL[17635], nil, "Flask of the Titans needs no Stone")
    H.eq(FM.CAMP_ITEMS[tonumber(TANNING)], true, "the Tanning Rack is a camp feature")
    H.eq(FM.CAMP_ITEMS[tonumber(LAB)], true, "the Alchemy Laboratory too")
    local n = 0
    for _ in pairs(FM.CAMP_ITEMS) do n = n + 1 end
    H.eq(n, 36, "36 camp features")
end)

---------------------------------------------------------------- the station by the recipe's spell (FRV-522)

H.test("requirements by ID: a flask's Alchemy Lab is the Camping recipe Alchemy Laboratory, found by the recipe's spell", function()
    local FM, env = H.LoadAddon("addons/ForeverMarket", SOURCE_FILES)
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
    local FM, env = H.LoadAddon("addons/ForeverMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    Stub(FM, env)
    local lab = { name = "Alchemy Laboratory", key = LAB }
    local camp = { ["Alchemy Laboratory"] = lab }
    local stones = { 9149, 13503 }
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

local function SetupPicks()
    local FM, env = H.LoadAddon("addons/ForeverMarket", PICK_FILES)
    FM.InitializeSavedData()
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
        if r[1] == "n" and Plain(r[2]):find(text, 1, true) then found[#found + 1] = { Plain(r[2]), r[3] } end
    end
    return found
end

H.test("requirements by ID: a flask's plan buys one Alchemy Laboratory and counts it, none when you have its Blueprint", function()
    local FM, env = SetupPicks()
    local function Flask(learned)
        Alchemist(env, { ["Flask of the Titans"] = Recipe(17635, 13510, "Alchemy Lab"), ["Alchemy Laboratory"] = LabRecipe(learned) })
        return FM.BuildSources().byKey["13510"]
    end
    -- its Blueprint learned: the Laboratory is yours, no line
    local by = PlanRows(FM, env, { Row("13510", Flask(true), 100000) }, "Alch", 21600)
    local free = by["13510"]
    H.eq(free and free.kind, "craft", "a pick")
    H.same(Lines(free, "Alchemy La"), {}, "no line about the Laboratory")
    H.same(Lines(free, "could not check"), {}, "no could not check")
    -- none: the plan buys one on the AH (2g 16s) and the pick pays it
    by = PlanRows(FM, env, { Row("13510", Flask(false), 100000) }, "Alch", 21600)
    local pick = by["13510"]
    H.eq(pick and pick.kind, "craft", "still a pick")
    H.same(pick.toolsToBuy, { "Alchemy Laboratory" }, "the plan buys the Laboratory")
    H.same(Lines(pick, "Alchemy La"), { { "Needs an Alchemy Laboratory: you have none, one is in the plan (2g 16s 0c).", ORANGE } },
        "its line names the Laboratory")
    H.eq(math.abs(pick.expected - (free.expected - 21600)) <= 1, true, "Expected after the Laboratory's price")
    -- one held at the skill it asks for: no line
    local held = Stub(FM, env)
    held[LAB] = 1
    by = PlanRows(FM, env, { Row("13510", Flask(false), 100000) }, "Alch", 21600)
    H.same(Lines(by["13510"], "Alchemy La"), {}, "one held: no line")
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
    H.eq(math.abs(without.conf - with.conf * 0.8) < 1e-9, true, "the confidence of a station you lack")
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
    H.same(Lines(pick, "Alchemy La"), { { "Needs an Alchemy Laboratory: you have none, one is in the plan (2g 16s 0c).", ORANGE } },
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

---------------------------------------------------------------- the camp cooldown (FRV-523)

local SHARE = "Camp features share a 1 hour cooldown: place %s an hour after %s, or use one someone placed."

H.test("camp cooldown: the notes of a plan's stations: none for one, the further ones after the one before", function()
    local FM = H.LoadAddon("addons/ForeverMarket", SOURCE_FILES)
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
    local FM = H.LoadAddon("addons/ForeverMarket", SOURCE_FILES)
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
    local FM, env = H.LoadAddon("addons/ForeverMarket", SOURCE_FILES)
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

H.test("camp cooldown: the notes go on the plan's crafting picks only, and a frozen pick's earlier one is not doubled", function()
    local FM = H.LoadAddon("addons/ForeverMarket", SOURCE_FILES)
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

H.test("camp cooldown: a plan with a Tanning Rack and a Sewing Machine recipe: the second names it, a running cooldown the first", function()
    local FM, env, held = SetupPicks()
    FM.R().names[SEWING], FM.R().names[TANNING] = "Sewing Machine", "Tanning Rack"
    local function Craft(recipe, station, key)
        return { makes = 1, prof = "lw", recipe = recipe, profName = "Leatherworking", learned = true, tools = { station },
            stations = { { name = station, key = key, prof = "Leatherworking", learned = true, skill = 300 } } }
    end
    local rows = { Row("811", Craft("Rugged Armor Kit", "Tanning Rack", TANNING), 16000),
        Row("812", Craft("Devilsaur Leggings", "Sewing Machine", SEWING), 10000) }
    local by = PlanRows(FM, env, rows, "lw")
    local first, second = by["811"], by["812"]
    H.eq(first ~= nil and second ~= nil, true, "both are picks")
    if first.rank > second.rank then first, second = second, first end
    local A = first.key == "811" and "Tanning Rack" or "Sewing Machine"
    local B = A == "Tanning Rack" and "Sewing Machine" or "Tanning Rack"
    H.same(Lines(first, "Camp features"), {}, "the first station's pick: none")
    H.same(Lines(second, "Camp features"), { { SHARE:format(FM.StationName(B), FM.StationName(A)), ORANGE } },
        "the second station's pick: the note")
    -- one station only: none
    by = PlanRows(FM, env, { rows[1] }, "lw")
    H.same(Lines(by["811"], "Camp features"), {}, "one station: none")
    -- a camp feature held, its cooldown running: the first station's picks name the minutes left
    held[TANNING] = 1
    env.C_Container = { GetItemCooldown = function() return env.clock - 23 * 60, 3600, 1 end }
    by = PlanRows(FM, env, rows, "lw")
    first = by["811"].rank < by["812"].rank and by["811"] or by["812"]
    H.same(Lines(first, "Your camp features"), { { string.format("Your camp features are on cooldown for 37 min: use a placed %s, or wait.",
        first.key == "811" and "Tanning Rack" or "Sewing Machine"), ORANGE } }, "the minutes left")
end)

-- ForeverFreeMarket: Mining as a profession (FRV-537; trade/Mining.lua, trade/MiningData.lua, trade/sources/
-- FM.BuildSources, scan/Characters.lua).
-- Rules:
--   * a miner's recipes are the client's data's (ForeverArtisan saves none): the smelts and Mining's camp features, named
--     by their spell, each with its product, amount made and materials; the logged-in character's skill and the smelts
--     it knows come from the client (GetProfessionInfo of skill line 186, C_SpellBook.IsSpellKnown)
--   * a known smelt is a Craft row of the profession "Mining"; the Forge is free in the world (no tool), Smelt Dark Iron
--     names the Black Forge's place, Smelt Heavy Thorium needs the Molten Foundry, Mining's camp feature (a station)
--   * a smelt to learn has its trainer route: a trainer ForeverArtisan's contacts saw names it by its bar ("Silver Bar",
--     with its price), else the generator's skill at any Mining trainer without a price; above the skill cap it waits on
--     Learn; one without any (Smelt Dark Iron) is no row
--   * a bar the character can smelt is a crafted material of its other crafts by the rule of every crafted material
--   * of two learned recipes of one product the one without a recipe cooldown is its row (FRV-556: Smelt Gold, not
--     Transmute: Iron to Gold)
--   * a character without Mining has no Mining row, profession or record, and its other crafts stay as they were
--   * the logged-in character's Mining is saved at logout (R.charInfo[key].mining) and read for it while another
--     character is logged in; another character whose skill only ForeverArtisan knows is "not read yet"

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Characters.lua", "trade/sources/",
    "trade/RequirementData.lua", "trade/SkillUpData.lua", "trade/MiningData.lua", "trade/Mining.lua", "trade/Places.lua" }
local NOW = 1795100000 -- epoch seconds
local ME, ALT = "Player-1-0000000A", "Player-1-0000000B"
local COPPER, TIN, BRONZE, SILVER, IRON, GOLD = "2840", "3576", "2841", "2842", "3575", "3577"
local DARK_IRON, HEAVY_THORIUM, FOUNDRY = "11371", "251291", "279952"
local SMELT_COPPER, SMELT_TIN, SMELT_BRONZE = 2657, 3304, 2659
local SMELT_DARK_IRON, SMELT_HEAVY_THORIUM, MOLTEN_FOUNDRY = 14891, 1306126, 1263071

-- Tester logged in with these professions ({ [skill line] = { rank, cap } }) and smelts known; Bankalt an alt
local function Load(lines, known, files)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files or FILES)
    env.clock = NOW
    env.UnitName = function() return "Tester" end
    env.UnitNameUnmodified = function() return "Tester" end
    env.UnitGUID = function() return ME end
    env.UnitLevel = function() return 60 end
    env.C_Item = { GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end }
    env.C_TooltipInfo = { GetItemByID = function() return nil end }
    local order = {}
    for line in pairs(lines or {}) do order[#order + 1] = line end
    table.sort(order)
    env.GetProfessions = function() return order[1] and 1 or nil, order[2] and 2 or nil, nil, nil, nil end
    env.GetProfessionInfo = function(index)
        local line = order[index]
        return "Prof " .. tostring(line), 0, lines[line][1], lines[line][2], 0, 0, line
    end
    known = known or {}
    env.C_SpellBook = { IsSpellKnown = function(spell) return known[spell] == true end }
    FM.InitializeSavedData()
    local r = FM.R()
    r.charInfo.Tester = { guid = ME }
    r.charInfo.Bankalt = { guid = ALT, full = "Bankalt Alt", class = "MAGE", level = 40, lwSpec = "", seen = NOW - 100 }
    r.names[SILVER] = "Silver Bar"
    -- a Mining trainer that teaches Silver Bar at Mining 75 for 2s
    env.ForeverArtisanContactsDB = { entries = {
        ["trainer:3137"] = { kind = "trainer", name = "Matthew Hooper", zone = "Duskwood", skills = {
            { name = "Journeyman Mining", skillReq = "Mining 50", priceCopper = 500, status = "unavailable" },
            { name = "Silver Bar", skillReq = "Mining 75", priceCopper = 200, status = "unavailable" } } },
    } }
    return FM, env
end

local function Set(...)
    local out = {}
    for _, v in ipairs({ ... }) do out[v] = true end
    return out
end

-- The later list's craft of a product
local function Later(sources, key)
    for _, craft in ipairs(sources.later or {}) do
        if craft.key == key then return craft end
    end
    return nil
end

H.test("Mining: a miner's smelts are Craft rows from the client's data; those to learn have their trainer", function()
    local FM = Load({ [186] = { 120, 150 } }, Set(SMELT_COPPER, SMELT_TIN, SMELT_BRONZE))
    local sources = FM.BuildSources()
    local bronze = sources.byKey[BRONZE]
    H.eq(bronze and bronze.learned, true, "Smelt Bronze is known")
    H.same({ bronze.profName, bronze.prof, bronze.recipe, bronze.spell, bronze.makes, bronze.skillNow },
        { "Mining", "Mine", "Smelt Bronze", SMELT_BRONZE, 2, 120 }, "a Mining craft that makes 2 bars at skill 120")
    H.same(bronze.reagents, { { key = COPPER, n = 1 }, { key = TIN, n = 1 } }, "a Copper Bar and a Tin Bar")
    H.same(bronze.tools, {}, "the Forge stands in every city: no tool")
    H.eq(bronze.stations, nil, "no station")
    -- Silver Bar: the trainer ForeverArtisan's contacts saw names it by its bar, with its price
    local silver = sources.byKey[SILVER]
    H.eq(silver and silver.learned, false, "Smelt Silver is to learn")
    H.same({ silver.learn[1].kind, silver.learn[1].req, silver.learn[1].price, silver.learn[1].npc },
        { "trainer", 75, 200, "Matthew Hooper" }, "at the trainer of the contacts, 2s")
    -- Iron Bar: no trainer of it seen, the generator's skill at any Mining trainer, no price
    local iron = sources.byKey[IRON]
    H.same({ iron.learn[1].kind, iron.learn[1].req, iron.learn[1].price, iron.learn[1].where },
        { "trainer", 125, nil, "any Mining trainer" }, "Smelt Iron: any Mining trainer at 125")
    -- Gold Bar: 155 over the cap of 150, it waits on Learn; Dark Iron: no way to learn it, no row
    H.eq(sources.byKey[GOLD], nil, "Smelt Gold is no row yet")
    H.eq(Later(sources, GOLD) ~= nil, true, "it waits on Learn")
    H.eq(sources.byKey[DARK_IRON], nil, "Smelt Dark Iron: no way to learn it known, no row")
    -- the profession dropdown names Mining with its skill
    local mining
    for _, p in ipairs(sources.profs) do if p.name == "Mining" then mining = p end end
    H.same(mining and { mining.skill, mining.max, mining.value }, { 120, 150, "Mine" }, "Mining in the profession list")
    H.eq(FM.RecipesMissing(), nil, "a miner has recipes without any window")
end)

H.test("Mining: Smelt Dark Iron names the Black Forge's place, Smelt Heavy Thorium needs the Molten Foundry", function()
    local FM = Load({ [186] = { 300, 300 } }, Set(SMELT_DARK_IRON, SMELT_HEAVY_THORIUM, MOLTEN_FOUNDRY))
    local byKey = FM.BuildSources().byKey
    local dark = byKey[DARK_IRON]
    H.same(dark.tools, { "Black Forge" }, "the Black Forge")
    H.same(dark.focusPlaces, { ["Black Forge"] = "Blackrock Depths" }, "in Blackrock Depths")
    H.eq(dark.stations, nil, "no station to own")
    local heavy = byKey[HEAVY_THORIUM]
    H.same(heavy.tools, { "Molten Foundry" }, "the Molten Foundry")
    H.eq(heavy.stations and #heavy.stations, 1, "one station")
    H.same({ heavy.stations[1].key, heavy.stations[1].prof, heavy.stations[1].learned }, { FOUNDRY, "Mining", true },
        "Mining's camp feature, its recipe known")
    H.eq(byKey[FOUNDRY] and byKey[FOUNDRY].camping, true, "the Molten Foundry itself is a Camping recipe")
end)

H.test("Mining: Smelt Gold is the Gold Bar's row beside a learned transmute on a cooldown, whichever is read first (FRV-556)", function()
    local files = { "trade/CooldownData.lua", "trade/Cooldowns.lua" }
    for i, file in ipairs(FILES) do table.insert(files, i, file) end
    local function Gold(line, db, recipes, known)
        local FM, env = Load({ [line] = { 300, 300 }, [186] = { 300, 300 } }, known, files)
        env[db] = { chars = { ["Tester-TestRealm-1"] = { skill = 300, skillMax = 300, recipes = recipes } } }
        return FM.BuildSources()
    end
    -- Alchemy comes before Mining in the professions: the transmute is read first
    local transmutes = {
        ["Transmute: Iron to Gold"] = { id = 11479, itemId = 3577, learned = true, reagents = { { id = 3575, n = 1 } } },
        ["Transmute: Mithril to Truesilver"] = { id = 11480, itemId = 6037, learned = true, reagents = { { id = 3860, n = 1 } } } }
    local sources = Gold(171, "ForeverArtisanAlchemyDB", transmutes, Set(3308, 10098))
    H.same({ sources.byKey[GOLD].spell, sources.byKey["6037"].spell }, { 3308, 10098 }, "Smelt Gold and Smelt Truesilver")
    local n = 0
    for _, craft in ipairs(sources.crafts) do if craft.key == GOLD then n = n + 1 end end
    H.eq(n, 1, "one row per product")
    -- the smelt not known: the transmute stays, a recipe to learn never takes a learned one's place
    sources = Gold(171, "ForeverArtisanAlchemyDB", transmutes, Set())
    H.eq(sources.byKey[GOLD].spell, 11479, "only the transmute learned: its row")
    -- no cooldown on either: the first one read stays
    sources = Gold(164, "ForeverArtisanBlacksmithingDB", {
        ["Some Gold"] = { id = 2668, itemId = 3577, learned = true, reagents = { { id = 3575, n = 1 } } } }, Set(3308))
    H.eq(sources.byKey[GOLD].spell, 2668, "two without a cooldown: the first")
end)

H.test("Mining: a character without Mining has no Mining row, profession or record; its other crafts stay", function()
    local function Smith(withData)
        local FM, env = Load({ [164] = { 100, 150 } })
        if not withData then FM.MINING_RECIPES = nil end
        env.ForeverArtisanBlacksmithingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 100, skillMax = 150, recipes = {
            ["Rough Bronze Leggings"] = { id = 2668, itemId = 2865, learned = true, reagents = { { id = 2841, n = 6 } } } } } } }
        return FM, env
    end
    local FM, env = Smith(true)
    local sources = FM.BuildSources()
    for _, craft in ipairs(sources.crafts) do H.eq(craft.profName ~= "Mining", true, "no Mining craft: " .. craft.key) end
    for _, p in ipairs(sources.profs) do H.eq(p.name ~= "Mining", true, "no Mining in the profession list") end
    H.eq(sources.byKey[BRONZE], nil, "no Bronze Bar row")
    local keys = {}
    for _, craft in ipairs(sources.crafts) do keys[#keys + 1] = craft.key end
    local before = Smith(false).BuildSources()
    local old = {}
    for _, craft in ipairs(before.crafts) do old[#old + 1] = craft.key end
    H.same(keys, old, "the same crafts as without Mining's data")
    H.eq(FM.MiningRead(), false, "the client says: no Mining")
    env.FireEvent("PLAYER_LOGOUT")
    H.eq(FM.R().charInfo.Tester.mining, nil, "no record saved")
end)

H.test("Mining: found in the seventh return of the client's profession list (FRV-619)", function()
    local FM, env = Load({ [186] = { 180, 225 } }, Set(SMELT_COPPER))
    env.GetProfessions = function() return nil, nil, nil, nil, nil, nil, 1 end
    local read = FM.MiningRead()
    H.same(read and { read.skill, read.max }, { 180, 225 }, "its rank and cap")
end)

H.test("Mining: saved at logout, read for that character while another one is logged in", function()
    local FM, env = Load({ [186] = { 180, 225 } }, Set(SMELT_COPPER, SMELT_BRONZE))
    env.FireEvent("PLAYER_LOGOUT")
    H.same(FM.R().charInfo.Tester.mining, { skill = 180, max = 225, known = { SMELT_COPPER, SMELT_BRONZE }, t = NOW },
        "skill, cap and the smelts known")
    -- the client does not answer: the record stays
    env.GetProfessions = nil
    env.FireEvent("PLAYER_LOGOUT")
    H.eq(FM.R().charInfo.Tester.mining and FM.R().charInfo.Tester.mining.skill, 180, "kept")
    -- Bankalt logged in now (no Mining), Tester's smelts as saved
    local FM2, env2 = Load({})
    local r = FM2.R()
    r.charInfo.Tester, r.charInfo.Bankalt = { guid = ALT, full = "Tester Alt", seen = NOW - 50,
        mining = { skill = 180, max = 225, known = { SMELT_COPPER, SMELT_BRONZE }, t = NOW - 50 } }, { guid = ME }
    env2.UnitName = function() return "Bankalt" end
    env2.UnitNameUnmodified = function() return "Bankalt" end
    local bronze = FM2.BuildSources().byKey[BRONZE]
    H.same(bronze and { bronze.char, bronze.other, bronze.learned, bronze.skillNow, bronze.scanned },
        { "Tester", true, true, 180, NOW - 50 }, "Tester's Smelt Bronze, known, at its saved skill")
    -- a skill ForeverArtisan holds that is higher counts
    env2.ForeverArtisanMiningDB = { chars = { ["Tester--0000000B"] = { skill = 190, skillMax = 225 } } }
    FM2.sources = nil
    H.eq(FM2.BuildSources().byKey[BRONZE].skillNow, 190, "ForeverArtisan's higher skill")
    -- no record saved, only ForeverArtisan's skill: its smelts are not read yet
    r.charInfo.Tester.mining = nil
    FM2.sources = nil
    local sources = FM2.BuildSources()
    H.eq(sources.byKey[BRONZE], nil, "no smelt of Tester")
    local listed = false
    for _, u in ipairs(sources.unread) do
        if u.char == "Tester" and u.prof == "Mining" then listed = true end
    end
    H.eq(listed, true, "Mining of Tester: not read yet")
end)

---------------------------------------------------------------- a bar as a crafted material

local CALC = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Characters.lua",
    "trade/sources/", "trade/RequirementData.lua", "trade/SkillUpData.lua", "trade/MiningData.lua", "trade/Mining.lua", "trade/Places.lua",
    "trade/calc/", "trade/Crafters.lua" }

H.test("Mining: a smelt's row has its cost and profit, and a bar it smelts is a crafted material of another craft", function()
    local function Rows(bronzeOnAH)
        local FM, env = Load({ [164] = { 100, 150 }, [186] = { 100, 150 } }, Set(SMELT_COPPER, SMELT_TIN, SMELT_BRONZE), CALC)
        env.ForeverArtisanBlacksmithingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 100, skillMax = 150, recipes = {
            ["Rough Bronze Leggings"] = { id = 2668, itemId = 2865, learned = true, reagents = { { id = 2841, n = 6 } } } } } } }
        FM.VendorUnit = function() return nil end
        FM.SuffixUnknown = function() return false end
        FM.RunSliced = function(list, _, fn, done)
            for i, v in ipairs(list) do fn(v, i) end
            if done then done() end
        end
        local B = require("fixtures").Base36
        -- one auction of 1000 units at a unit price (its buyout is the whole lot's): enough for any batch
        local function Fp(unit) return ":" .. B(1000) .. ":" .. B(1000 * unit) .. ":3" end
        -- Copper Bar 50c, Tin Bar 60c: a Bronze Bar smelts for 55c; on the AH at 5s or at 40c
        FM.R().last = { t = env.clock, fp = { [COPPER] = Fp(50), [TIN] = Fp(60), [BRONZE] = Fp(bronzeOnAH),
            ["2865"] = ":1:" .. B(20000) .. ":3" } }
        FM.RequestPass("refresh")
        env.FlushTimers()
        H.eq(FM.trade.err, nil, "the pass ran through")
        local rows = {}
        for _, row in ipairs(FM.trade.crafts or {}) do rows[row.key] = row end
        return rows
    end
    local function Part(row, key)
        for _, m in ipairs(row and row.parts or {}) do if m.key == key then return m end end
        return nil
    end
    local rows = Rows(500)
    local smelt = rows[BRONZE]
    H.eq(smelt ~= nil, true, "Smelt Bronze is a Craft row")
    H.eq(smelt.cost, 110, "its materials: a Copper Bar and a Tin Bar, 1s 10c")
    H.eq(type(smelt.profit) == "number" and smelt.profit > 0, true, "two bars at 5s: a profit")
    local bars = Part(rows["2865"], BRONZE)
    H.same(bars and { bars.src, bars.unit }, { "craft", 55 }, "the leggings' Bronze Bars smelted at 55c each")
    -- the AH's bar cheaper than smelting: bought, the smelt kept as the alternative
    bars = Part(Rows(40)["2865"], BRONZE)
    H.same(bars and { bars.src, bars.craftAlt and bars.craftAlt.src }, { "ah", "craft" }, "bought at 40c")
end)

H.test("Mining: a craft that needs Gold Bars smelts them beside a learned transmute, when that beats buying (FRV-556)", function()
    local files = { "trade/CooldownData.lua", "trade/Cooldowns.lua" }
    for i, file in ipairs(CALC) do table.insert(files, i, file) end
    local function Bar(goldOnAH)
        local FM, env = Load({ [171] = { 300, 300 }, [186] = { 300, 300 } }, Set(3308), files)
        env.ForeverArtisanAlchemyDB = { chars = { ["Tester-TestRealm-1"] = { skill = 300, skillMax = 300, recipes = {
            ["Transmute: Iron to Gold"] = { id = 11479, itemId = 3577, learned = true, reagents = { { id = 3575, n = 1 } } },
            ["Gold Thing"] = { id = 2668, itemId = 2865, learned = true, reagents = { { id = 3577, n = 2 } } } } } } }
        FM.VendorUnit = function() return nil end
        FM.SuffixUnknown = function() return false end
        FM.RunSliced = function(list, _, fn, done)
            for i, v in ipairs(list) do fn(v, i) end
            if done then done() end
        end
        local B = require("fixtures").Base36
        local function Fp(unit) return ":" .. B(1000) .. ":" .. B(1000 * unit) .. ":3" end
        -- Gold Ore 80c, Iron Bar 10c (the transmute would be cheaper, once an hour)
        FM.R().last = { t = env.clock, fp = { ["2776"] = Fp(80), [IRON] = Fp(10), [GOLD] = Fp(goldOnAH), ["2865"] = ":1:" .. B(20000) .. ":3" } }
        FM.RequestPass("refresh")
        env.FlushTimers()
        H.eq(FM.trade.err, nil, "the pass ran through")
        local gold, thing
        for _, row in ipairs(FM.trade.crafts or {}) do
            if row.key == GOLD then gold = row elseif row.key == "2865" then thing = row end
        end
        for _, m in ipairs(thing and thing.parts or {}) do if m.key == GOLD then return m, gold end end
    end
    local bar, gold = Bar(500)
    H.same({ bar.src, bar.unit, gold and gold.cost }, { "craft", 80, 80 }, "smelted at 80c, the Gold Bar's Craft row is the smelt")
    H.eq(Bar(40).src, "ah", "bought at 40c")
end)

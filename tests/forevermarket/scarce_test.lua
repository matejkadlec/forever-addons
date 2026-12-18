-- ForeverMarket: Scarce skins and the Legacy perk Bountiful Harvest in the Farm tab's row tooltip (FRV-413;
-- trade/Legacy.lua FM.SCARCE, FM.BountifulHarvestText, ui/table/Tooltips.lua FarmTooltip).
-- Rules:
--   * the nine Scarce materials (Pristine Leather, Hide and Scale; Pyrite, Bauxite, Pitchblende; Frilled Lichen,
--     Rosecap, Stranglevine) are marked "(Scarce)" where the tooltip names a skin's items
--   * a skin of several items lists each (units a skin x value = per kill); one of a single item names it on the Skin line
--   * with Bountiful Harvest one grey line under the skin names the rank; none without the perk, on a known skin's
--     guess (the leather a beast is known for, FRV-300)
--   * no value changes: the lines read the row as the pass made it
--   * a herb node's row (FRV-525): its items with their units per node, a Scarce one marked and a rare one "(all zones)",
--     the gathers behind it and since when, the perk's line naming your gathers

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
    "trade/Legacy.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE }

local LINE = "Your Legacy perk Bountiful Harvest (5/5) raises only the chance of Scarce materials; what it found is in your own skins above"

local function Load(rank)
    local FM = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    FM.LegacyRankNow = function(perk) return perk == "bountifulHarvest" and rank or 0 end
    return FM
end

-- A beast whose logged skins gave Rugged Leather and, now and then, Pristine Leather
local function Row(source, parts)
    return { mobName = "Ironhide Devilsaur", minL = 50, maxL = 52, zone = "Un'Goro Crater", x = 50, y = 50, conf = "yours",
        dropSource = "your kills", paceOwn = true, kph = 40, gph = 6000, perKill = 150, coins = 0, items = 0, loot = 0,
        parts = {}, skin = 150, skinSource = source or "your skins", skinKey = "8170",
        skinParts = parts or { { key = "8170", rate = 1.4, value = 100, per = 140 }, { key = "249427", rate = 0.02, value = 500, per = 10 } } }
end

-- The tooltip's lines as text, and the first one holding `text`
local function Lines(FM, row)
    local out = {}
    for _, line in ipairs(FM.TableUI.RowLines({ farm = true }, row)) do out[#out + 1] = line.text end
    return out
end

local function Find(lines, text)
    for i, line in ipairs(lines) do
        if line:find(text, 1, true) then return i, line end
    end
    return nil
end

H.test("scarce: the nine items, by key or ID", function()
    local FM = Load(0)
    local n = 0
    for _ in pairs(FM.SCARCE) do n = n + 1 end
    H.eq(n, 9, "nine Scarce materials")
    H.same({ FM.IsScarce("249427"), FM.IsScarce(249274), FM.IsScarce("8170"), FM.IsScarce(nil) }, { true, true, false, false },
        "Pristine Leather, Stranglevine by its ID, Rugged Leather, nothing")
end)

H.test("scarce: a skin's items each on a line, the Scarce one marked; the perk's line only with the perk", function()
    local FM = Load(5)
    local lines = Lines(FM, Row())
    local i, scarce = Find(lines, "(Scarce)")
    H.eq(i ~= nil, true, "a line marks the Scarce item")
    H.eq(scarce:find("0.02 a skin", 1, true) ~= nil, true, "its units a skin: " .. tostring(scarce))
    local leather = Find(lines, "1.40 a skin")
    H.eq(leather ~= nil and leather < i, true, "Rugged Leather above it, unmarked")
    H.eq((select(2, Find(lines, "1.40 a skin"))):find("Scarce", 1, true), nil, "Rugged Leather is no Scarce material")
    local perk = Find(lines, LINE)
    H.eq(perk ~= nil and perk > i, true, "the perk's line under the skin's items")
    H.eq(Find(Lines(Load(0), Row()), "Bountiful Harvest"), nil, "without the perk: no line")
    -- FRV-664: a known skin's guess is one without the perk, its line names the rank you have
    local known = Lines(FM, Row("known skin"))
    H.eq(Find(known, "An estimate without Bountiful Harvest. Your Legacy perk Bountiful Harvest (5/5) raises only the chance of Scarce materials, which it leaves out")
        ~= nil, true, "a known skin's guess: the rank, and that it is not in it")
    H.eq(Find(known, LINE), nil, "not the line of your own skins")
    H.eq(Find(Lines(Load(0), Row("known skin")), "Bountiful Harvest"), nil, "nor any without the perk")
end)

-- FRV-664: what a row's other loot and its skins are an average of
H.test("farm tooltip: the other loot says whose average it is, a kind's skins how many", function()
    local FM = Load(0)
    local function With(changes)
        local row = Row()
        row.dropSource, row.loot, row.lootKills, row.conf = "Questie", 50, 120, "estimate"
        for k, v in pairs(changes) do row[k] = v end
        return Lines(FM, row)
    end
    for kind, text in pairs({ beast = "your average of beasts without coins at this level, 120 corpses",
        coins = "your average of mobs with coins at this level, 120 corpses",
        none = "your average of other mobs without coins at this level, 120 corpses" }) do
        local _, line = Find(With({ lootKind = kind }), "Other loot")
        H.eq(line ~= nil and line:find(text, 1, true) ~= nil, true, kind .. ": " .. tostring(line))
    end
    local _, line = Find(With({}), "Other loot")
    H.eq(line:find("your average of all mobs at this level", 1, true) ~= nil, true, "no kind: " .. line)
    local changes = { skinSource = "its kind", skinN = 94, skinMobs = 9, skinLeather = "248825", conf = "estimate", skinGuess = true }
    local lines = With(changes)
    H.eq(Find(lines, "your 94 skins of the 9 mobs known for ") ~= nil, true, "the kind's skins")
    H.eq(Find(lines, "skins of its kind, until 5 of its own") ~= nil, true, "why it is an estimate")
    changes.skinGuess = nil
    H.eq(Find(With(changes), "skins of its kind, until 5 of its own"), nil, "no reason with 5 skins of its own")
end)

H.test("scarce: a skin of one item names it on the Skin line, marked when it is Scarce", function()
    local FM = Load(0)
    local row = Row(nil, { { key = "249427", rate = 1, value = 150, per = 150 } })
    row.skinKey = "249427"
    local _, skin = Find(Lines(FM, row), "Skin:")
    H.eq(skin:find("(Scarce)", 1, true) ~= nil, true, "marked on the Skin line: " .. tostring(skin))
    H.eq(Find(Lines(FM, row), "a skin x"), nil, "no item lines for one item")
end)

-- A herb node of Elwynn Forest: 20 of your gathers, 60 an hour, Peacebloom and now and then Frilled Lichen and a seed
local function NodeRow()
    return { node = "1618", uiMap = 1429, mobName = "Peacebloom", key = "2447", zone = "Elwynn Forest", x = 43.6, y = 70.9,
        minSkill = 1, kills = 20, first = 1797000000, conf = "yours", paceOwn = true, kph = 60, gph = 24000, perKill = 400,
        paced = 19, active = 1140, coins = 0, items = 400, loot = 0, skin = 0, dropSource = "your gathers",
        parts = { { key = "2447", rate = 2, value = 100, per = 200 }, { key = "249399", rate = 0.02, value = 5000, per = 100, pooled = true },
            { key = "268415", rate = 0.04, value = 2500, per = 100, pooled = true } } }
end

H.test("scarce: a herb node's tooltip lists its items per node, the gathers since when and the perk's line (FRV-525)", function()
    local FM = Load(5)
    local lines = Lines(FM, NodeRow())
    H.eq(Find(lines, "Herb node, Elwynn Forest (43.6, 70.9), gathered from Herbalism 1") ~= nil, true, "where and from what skill")
    local herb, herbLine = Find(lines, "2.0 a node x")
    H.eq(herb ~= nil and herbLine:find("(all zones)", 1, true) == nil, true, "the herb at the zone's own rate: " .. tostring(herbLine))
    local lichen, lichenLine = Find(lines, "(Scarce)")
    H.eq(lichen ~= nil and lichenLine:find("0.02 a node (all zones)", 1, true) ~= nil, true, "Frilled Lichen marked, pooled: " .. tostring(lichenLine))
    local perk = Find(lines, "what it found is in your own gathers above")
    H.eq(perk ~= nil and perk > lichen, true, "the perk's line under the items, naming your gathers")
    H.eq(Find(lines, "Nodes per hour:|r  60") ~= nil, true, "the pace")
    H.eq(Find(lines, "19 gathers in 19 minutes") ~= nil, true, "where the pace comes from")
    H.eq(Find(lines, "From 20 of your gathers since " .. os.date("%m/%d/%Y", 1797000000)) ~= nil, true, "the gathers behind it and since when")
    H.eq(Find(Lines(Load(0), NodeRow()), "Bountiful Harvest"), nil, "without the perk: no line")
    local row = NodeRow()
    row.noRate, row.kph, row.gph, row.paceOwn, row.conf = true, nil, nil, false, "estimate"
    lines = Lines(FM, row)
    H.eq(Find(lines, "your gathers in this zone were each more than 5 minutes apart") ~= nil, true, "a node without a pace: why")
    H.eq(Find(lines, "Gold per hour"), nil, "and no rate")
end)

-- A vein kind of Elwynn Forest (FRV-538): 20 veins in 58 hits, copper, stone and now and then Pyrite
H.test("scarce: an ore vein's tooltip lists its items per vein with their share, its hits and its pace (FRV-538)", function()
    local FM = Load(5)
    local row = { node = "1731", vein = true, hits = 58, uiMap = 1429, mobName = "Copper Vein", key = "2770", zone = "Elwynn Forest",
        x = 43.6, y = 70.9, minSkill = 1, kills = 20, first = 1797000000, conf = "yours", paceOwn = true, kph = 60, gph = 48000,
        perKill = 800, paced = 19, active = 1140, coins = 0, items = 800, loot = 0, skin = 0, dropSource = "your gathers",
        parts = { { key = "2770", rate = 6, value = 100, per = 600 }, { key = "2835", rate = 2, value = 50, per = 100 },
            { key = "249391", rate = 0.02, value = 5000, per = 100, pooled = true } } }
    local lines = Lines(FM, row)
    H.eq(Find(lines, "Copper Vein") ~= nil, true, "the vein's name")
    H.eq(Find(lines, "Ore vein, Elwynn Forest (43.6, 70.9), asks for Mining 1") ~= nil, true, "where and the skill it asks for")
    H.eq(Find(lines, "Per vein") ~= nil, true, "the heading")
    H.eq(Find(lines, "Hits per vein:|r  2.9") ~= nil, true, "58 hits on 20 veins")
    local _, ore = Find(lines, "6.0 a vein x")
    H.eq(ore ~= nil and ore:find("75%", 1, true) ~= nil, true, "the ore with its share: " .. tostring(ore))
    local _, pyrite = Find(lines, "(Scarce)")
    H.eq(pyrite ~= nil and pyrite:find("0.02 a vein (all zones)", 1, true) ~= nil, true, "Pyrite marked, pooled: " .. tostring(pyrite))
    H.eq(Find(lines, "what it found is in your own veins above") ~= nil, true, "the perk's line names your veins")
    H.eq(Find(lines, "Veins per hour:|r  60") ~= nil, true, "the pace")
    H.eq(Find(lines, "every ore: 19 veins in 19 minutes") ~= nil, true, "where it comes from")
    H.eq(Find(lines, "From 20 of your veins since " .. os.date("%m/%d/%Y", 1797000000)) ~= nil, true, "the veins behind it")
    H.eq(Find(Lines(FM, NodeRow()), "75%"), nil, "a herb node's items have no share")
    row.noRate, row.kph, row.gph, row.paceOwn, row.conf = true, nil, nil, false, "estimate"
    H.eq(Find(Lines(FM, row), "your veins in this zone were each more than 5 minutes apart") ~= nil, true, "without a pace: why")
end)

-- ForeverMarket: Scarce skins and the Legacy perk Bountiful Harvest in the Farm tab's row tooltip (FRV-413;
-- trade/Legacy.lua FM.SCARCE, FM.BountifulHarvestText, ui/table/Tooltips.lua FarmTooltip).
-- Rules:
--   * the nine Scarce materials (Pristine Leather, Hide and Scale; Pyrite, Bauxite, Pitchblende; Frilled Lichen,
--     Rosecap, Stranglevine) are marked "(Scarce)" where the tooltip names a skin's items
--   * a skin of several items lists each (units a skin x value = per kill); one of a single item names it on the Skin line
--   * with Bountiful Harvest one grey line under the skin names the rank; none without the perk, none on a known skin's
--     guess (the leather a beast is known for, FRV-300)
--   * no value changes: the lines read the row as the pass made it

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
    "trade/Legacy.lua", "trade/Calc.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE }

local LINE = "Your Legacy perk Bountiful Harvest (5/5) raises only the chance of Scarce materials; what it found is in your own skins above"

local function Load(rank)
    local FM = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    FM.LegacyRankNow = function(perk) return perk == "bountifulHarvest" and rank or 0 end
    return FM
end

-- A beast whose logged skins gave Rugged Leather and, now and then, Pristine Leather
local function Row(source, parts)
    return { mobName = "Ironhide Devilsaur", minL = 50, maxL = 52, zone = "Un'Goro Crater", x = 50, y = 50, sure = "yours",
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
    H.eq(Find(Lines(FM, Row("known skin")), "Bountiful Harvest"), nil, "a known skin's guess: no line")
end)

H.test("scarce: a skin of one item names it on the Skin line, marked when it is Scarce", function()
    local FM = Load(0)
    local row = Row(nil, { { key = "249427", rate = 1, value = 150, per = 150 } })
    row.skinKey = "249427"
    local _, skin = Find(Lines(FM, row), "Skin:")
    H.eq(skin:find("(Scarce)", 1, true) ~= nil, true, "marked on the Skin line: " .. tostring(skin))
    H.eq(Find(Lines(FM, row), "a skin x"), nil, "no item lines for one item")
end)

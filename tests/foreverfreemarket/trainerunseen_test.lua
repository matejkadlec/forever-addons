-- ForeverFreeMarket trade/Sources.lua, trade/SkillUp.lua, ui/table: the recipes of trainers you have not opened yet (FRV-534).
-- Rules:
--   * a recipe ForeverArtisan lists as not learned, with no way to learn it (no trainer or vendor you opened, no pattern
--     on the AH, no vendor QuestieDB names), that no pattern item teaches (FM.PATTERN_SPELL) and whose spell is one of
--     vanilla's (under 100,000) gets a way of the kind trainer marked unvisited: no price, the skill estimated
--   * Forever's own trainer recipes (spells from 1,200,000) and every other spell from 100,000 get none: the client's
--     data cannot tell them from leftovers of another game version, they show once their trainer was opened
--   * once the trainer was opened, its saved skill and price are the way, nothing estimated
--   * FM.EstimateLearnSkill: the yellow point for a product that cannot be equipped (stones, keys, rods, buckles),
--     2 x yellow - gray for gear and for a product the client does not know
--   * Learn's Where to get reads "a Blacksmithing trainer, not opened yet"; its footer names them once per profession
--   * Picks never takes such a way (its picks test: no price, an estimate)

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/SkillUpData.lua", "trade/PatternData.lua",
    "trade/SkillUp.lua", "trade/Sources.lua" }
local TABLE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/SkillUpData.lua",
    "trade/PatternData.lua", "trade/SkillUp.lua", "trade/Sources.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE }

local function Plain(text) return text and (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- The products' equip locations as the client's data has them (GetItemInfoInstant); an item not listed is unknown
local EQUIP = {
    [2844] = "INVTYPE_WEAPONMAINHAND", -- Copper Mace
    [2852] = "INVTYPE_LEGS", -- Copper Chain Pants
    [3471] = "INVTYPE_CHEST", -- Copper Chain Vest
    [3478] = "", -- Coarse Grinding Stone
    [3470] = "", -- Rough Grinding Stone
    [250620] = "INVTYPE_FEET", -- Gemmed Copper Boots
}

-- A blacksmith at skill 20 (cap 75) with ForeverArtisan's list of its recipes: Rough Sharpening Stone learned, the rest
-- not. opts.trainer: the first trainer was opened (Copper Chain Pants, skill 15, 50 copper)
local function Load(opts, files)
    opts = opts or {}
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files or FILES)
    FM.InitializeSavedData()
    local function Recipe(spell, itemId, grayAt, learned)
        return { id = spell, itemId = itemId, grayAt = grayAt, learned = learned or false,
            reagents = { { id = 2840, name = "Copper Bar", n = 2 } } }
    end
    env.ForeverArtisanBlacksmithingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 20, skillMax = 75, recipes = {
        ["Rough Sharpening Stone"] = Recipe(2660, 2862, 45, true),
        ["Copper Mace"] = Recipe(2737, 2844, 95), -- gear: yellow 55, gray 95
        ["Coarse Grinding Stone"] = Recipe(3326, 3478, 90), -- a stone: yellow 50, gray 90
        ["Copper Chain Pants"] = Recipe(2662, 2852, 90), -- the first trainer's
        ["Copper Chain Vest"] = Recipe(3321, 3471, 110), -- Plans: Copper Chain Vest (3609) teach it
        ["Gemmed Copper Boots"] = Recipe(1252229, 250620, 40), -- Forever's own
        ["Tempest Gauntlets"] = Recipe(461737, 227870, 335), -- another game version's
    } } } }
    local skills = {}
    if opts.trainer then
        skills[1] = { name = "Copper Chain Pants", skillReq = "Blacksmithing 15", priceCopper = 50, status = "unavailable" }
    end
    env.ForeverArtisanContactsDB = { entries = { ["trainer:259250"] = { kind = "trainer", name = "Alphonse Dumas",
        title = "Journeyman Blacksmith", zone = "Farholde", skills = skills } } }
    env.C_Item = {
        GetItemInfo = function() return nil end,
        RequestLoadItemDataByID = function() end,
        GetItemInfoInstant = function(id)
            local loc = EQUIP[id]
            if not loc then return nil end
            return id, "Item", "Item", loc, 134400, loc == "" and 7 or 4, 0
        end,
    }
    return FM, env
end

-- The ways to learn the recipe of a product
local function Routes(FM, product)
    local craft = FM.BuildSources().byKey[product]
    return craft and craft.learnAll or nil, craft
end

H.test("trainer not opened: a trainer's recipe nothing teaches gets an unvisited trainer way, its skill estimated", function()
    local FM = Load()
    local routes, craft = Routes(FM, "2844")
    H.eq(routes and #routes, 1, "Copper Mace: one way")
    H.same({ routes[1].kind, routes[1].unvisited, routes[1].est, routes[1].price, routes[1].req, routes[1].where },
        { "trainer", true, true, nil, 15, "a Blacksmithing trainer" }, "a trainer not opened yet, no price, skill 2 x 55 - 95")
    H.eq(craft.learn and #craft.learn, 1, "within the cap of 75: learnable")
    routes = Routes(FM, "3478")
    H.eq(routes and routes[1].req, 50, "Coarse Grinding Stone: a stone, taught at its yellow point 50")
    -- no Track: a trainer without a place
    H.eq(routes[1].mapID, nil, "no place to walk to")
end)

H.test("trainer not opened: once the trainer was opened, its saved skill and price are the way", function()
    local FM = Load({ trainer = true })
    local routes = Routes(FM, "2852")
    H.eq(routes and #routes, 1, "Copper Chain Pants: one way")
    H.same({ routes[1].kind, routes[1].unvisited, routes[1].est, routes[1].price, routes[1].req },
        { "trainer", nil, nil, 50, 15 }, "the trainer's own skill 15 and price, nothing estimated")
    -- before the visit it was estimated at 2 x 50 - 90 = 10 (the trainer asks 15)
    routes = Routes(Load(), "2852")
    H.same({ routes[1].unvisited, routes[1].req }, { true, 10 }, "not opened: the estimate")
end)

H.test("trainer not opened: no such way for a recipe a pattern teaches or a spell from 100,000", function()
    local FM = Load()
    H.eq(FM.BuildSources().byKey["3471"], nil, "Copper Chain Vest: its Plans teach it (no pattern seen: no row)")
    H.eq(FM.BuildSources().byKey["250620"], nil, "Gemmed Copper Boots: Forever's own spell 1252229, no row")
    H.eq(FM.BuildSources().byKey["227870"], nil, "Tempest Gauntlets: spell 461737, no row")
    H.eq(FM.TRAINER_SPELL_BELOW, 100000, "vanilla's spells only")
    -- the learned recipe stays a craft
    local learned = FM.BuildSources().byKey["2862"]
    H.eq(learned and learned.learned, true, "Rough Sharpening Stone: learned")
end)

H.test("trainer not opened: the estimate is the yellow point for what cannot be equipped, 2 x yellow - gray for gear", function()
    local FM = Load()
    H.eq(FM.EstimateLearnSkill(3326, 90, "3478"), 50, "Coarse Grinding Stone (yellow 50, gray 90): a stone, 50")
    H.eq(FM.EstimateLearnSkill(3326, 90, 3478), 50, "an item ID as well as a key")
    H.eq(FM.EstimateLearnSkill(2737, 95, "2844"), 15, "Copper Mace (yellow 55, gray 95): gear, 15")
    H.eq(FM.EstimateLearnSkill(3326, 90, "999999"), 10, "a product the client does not know: as gear, 10")
    H.eq(FM.EstimateLearnSkill(3326, 90), 10, "no product: as gear, as before")
    H.eq(FM.EstimateLearnSkill(99, 240, "3478"), 200, "no bands: 40 under gray, whatever the product")
end)

H.test("trainer not opened: Learn's Where to get and its footer name it", function()
    local FM = Load(nil, TABLE_FILES)
    local _, craft = Routes(FM, "2844")
    local row = { key = "2844", craft = craft, route = craft.learnAll[1] }
    H.eq(Plain(FM.TableWhereCell(row)), "a Blacksmithing trainer, not opened yet", "Where to get")
    local stone = { key = "3478", craft = select(2, Routes(FM, "3478")) }
    stone.route = stone.craft.learnAll[1]
    H.eq(FM.TableLearnUnseenText({ row, stone }), "2 Blacksmithing recipes are taught by trainers you have not opened yet",
        "the footer's words")
    H.eq(FM.TableLearnUnseenText({ row }), "1 Blacksmithing recipe is taught by a trainer you have not opened yet", "one")
    local lw = { key = "1", craft = { profName = "Leatherworking" }, route = { kind = "trainer", unvisited = true } }
    H.eq(FM.TableLearnUnseenText({ row, lw, stone }),
        "2 Blacksmithing and 1 Leatherworking recipes are taught by trainers you have not opened yet", "per profession, A to Z")
    local vendor = { key = "2", craft = { profName = "Leatherworking" }, route = { kind = "vendor", unvisited = true } }
    H.eq(FM.TableLearnUnseenText({ vendor }), nil, "a vendor not visited yet is not one")
    -- the row tooltip's way
    local lines = {}
    local tt = { AddDoubleLine = function(_, l, r) lines[#lines + 1] = Plain(l) .. "=" .. Plain(r) end,
        AddLine = function(_, l) lines[#lines + 1] = Plain(l) end }
    FM.TipLearn(tt, row)
    local found
    for _, line in ipairs(lines) do
        if line:find("Trainer:", 1, true) then found = line end
    end
    H.eq(found and found:find("a Blacksmithing trainer, skill 15 (estimated), not opened yet", 1, true) ~= nil, true,
        "the tooltip: " .. tostring(found))
end)

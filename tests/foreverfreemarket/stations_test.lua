-- ForeverFreeMarket: recipes that need a crafting station you do not have, on Picks and Craft (FRV-362).
-- Rules:
--   * a crafting station is a tool of a recipe that ForeverArtisan lists as one of the character's recipes whose product
--     is a camp object by its item ID (Sewing Machine, Tanning Rack), whatever word the client has for the recipe's group
--     (FRV-895); any other tool (the Black Forge) is none
--   * you have a station when its Blueprint is learned (its recipe is), or you hold one (bags, bank or mail) and your
--     skill in its profession reaches what it asks for to be placed: its own tooltip line "Requires Leatherworking
--     (300)", else its Blueprint's skill in the client's data; not known yet: no shortfall
--   * "Include not learned crafting stations" (unchecked by default) lets a recipe count with a station you lack; under it
--     "Over skill level" (unchecked) and its cap (5) one that asks for more skill than yours; every station must pass
--   * Picks: a recipe they do not let count is no pick and its reason says why; one with a station over your skill is
--     information only ("Level for", no gold); the line of a station you lack is red with the skill it misses. Craft
--     leaves such a recipe out, and its row tooltip has the same red line
--   * FRV-407, Picks only: a station you lack that your skill can place and that is on the AH is bought into the plan
--     whatever Include not learned crafting stations says, its line orange; the recipe is a pick only when it pays off
--     after the station's price. None on the AH: unchecked, no pick ("needs a Sewing Machine: none on the AH (Include
--     not learned crafting stations)"); checked, information only (no gold planned)
--   * FRV-454: with Include not learned crafting stations checked a station you lack can come from its Blueprint (the
--     Camping recipe that makes it, learnable now: your skill reaches the Blueprint's): when none is on the AH, or when
--     the Blueprint over 3 days and one station's materials cost the pick less than one on the AH; the pick pays that
--     charge out of its profit and the Blueprint's price must pay back within 3 days of its sales, else none on the AH
--     stays information only. Unchecked, no Blueprint is ever planned, nor learned as a recipe of its own. A later pick
--     rides on the station a pick crafts. Learn lists Blueprints you lack, found by the station's name and the
--     Blueprint's; their tooltip says what the station is for
--   * FRV-740: a station is used up when it is placed and stands 15 minutes. One you hold (bags, bank, mail) or placed is
--     used, nothing to pay: "use your Sewing Machine". With none, also when its Blueprint is learned, the plan gets one:
--     from the AH (in the sniper's list, "buy a Sewing Machine up to 4g 69s 0c and use it"), or by its learned recipe when
--     its materials cost less; its price is the pick's once. Its tooltip line starts with "Station:" and follows what
--     became of it. A recipe without a station has none of this
--   * FRV-407: picks that need the same station share it: bought once, by one of them (the one that pays for it alone,
--     else the best); a pick that pays off only with it shared starts its steps line with "Only do with Pick #2." in
--     orange; the group passes the minimum one pick must, after the price once, in every Picks formula and with Dynamic
--     picks count, and stays in one section (the plan, or "Also good, but out of scope"), never split; each pays the
--     part of the price its profit is of the group's (none at a loss); units you hold (a Stock pick) join no group
--   * FRV-892: another character's recipe uses the stations and tools that character holds (as last read), not yours; with
--     "Stock of all characters" checked yours too. A station another pick gets serves it all the same (one placed stands for
--     whoever is near), a tool only a pick of its own character buys
--   * FRV-779: an accepted pick that uses another pick's station names the pick that gets one now, also in "Only do with
--     Pick #1."; with none it names nobody, and the shared price is told only of the pick its plan named
--   * FRV-1064: of a station the pick crafts what is missing of the materials is the pick's to buy as well: units its own
--     crafts or another pick need do not count, vendor ones are only named, all of them never over one at the AH; none while
--     one is there, stands or is being sniped, or its materials are; a pick frozen before reads them from the recipe
-- Whether ForeverArtisan names the tools and the station's tooltip reads like this in the game is the in-game test's.

local H = require("harness")
local AH = require("test_ah")
local Sn = require("ah_sniper")

local SOURCE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/sources/", "trade/RequirementData.lua" }
local TABLE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/sources/",
    "trade/RequirementData.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE }
local PICK_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/sources/",
    "trade/RequirementData.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/AddPick.lua" }

local SEWING, TANNING, OVEN = "279945", "279941", "279990"
local RED = "|cFFFF5555"

local function Plain(text) return text and (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- The stations' tooltips (each asks for a skill to be placed), the units you hold (held[key]) and those in your mail
local function Stub(FM, env)
    local tips = {
        [tonumber(SEWING)] = { "Sewing Machine", "Requires Leatherworking (300)" },
        [tonumber(TANNING)] = { "Tanning Rack", "Requires Leatherworking (125)" },
        [tonumber(OVEN)] = { "Iron Oven", "Requires Cooking (150)" },
    }
    env.C_TooltipInfo = { GetItemByID = function(id)
        local lines = {}
        for i, text in ipairs(tips[id] or {}) do lines[i] = { leftText = text } end
        return { lines = lines }
    end }
    env.C_Item = { RequestLoadItemDataByID = function() end }
    local held, mail = {}, {}
    FM.Owned = function(key)
        local n = held[key] or 0
        return n, n, n, n
    end
    FM.InMail = function(key)
        local n = mail[key] or 0
        return n, n, n
    end
    return held, mail
end

-- A station as FM.BuildSources gives it to a craft: the Leatherworking ones, your skill 297 by default
local function Station(name, key, learned, skill, prof)
    return { name = name, key = key, prof = prof or "Leatherworking", learned = learned or false, skill = skill or 297 }
end

local function Filters(stations, overSkill, cap)
    return { stations = stations or false, stationOverSkill = overSkill or false, stationOverSkillCap = cap or 5 }
end

---------------------------------------------------------------- the stations of a recipe

H.test("crafting stations: a recipe's tools that ForeverArtisan lists as Camping recipes, learned or not; other tools none", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    local function Recipe(itemId, tool, extra)
        local r = { itemId = itemId, learned = true, reagents = { { id = 4234, n = 2 } } }
        if tool then r.tools = { { name = tool } } end
        for k, v in pairs(extra or {}) do r[k] = v end
        return r
    end
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 297, skillMax = 300, recipes = {
        ["Devilsaur Leggings"] = Recipe(15062, "Sewing Machine"),
        ["Rugged Armor Kit"] = Recipe(15564, "Tanning Rack"),
        ["Forged Belt"] = Recipe(15000, "Black Forge"),
        ["Sewing Machine"] = Recipe(279945, nil, { group = "Camping", name = "Sewing Machine", learned = false }),
        ["Tanning Rack"] = Recipe(279941, nil, { group = "Camping", name = "Tanning Rack" }),
    } } } }
    local byKey = FM.BuildSources().byKey
    H.same(byKey["15062"].stations, { Station("Sewing Machine", SEWING, false, 297) }, "Devilsaur Leggings: the Sewing Machine, not learned")
    H.same(byKey["15564"].stations, { Station("Tanning Rack", TANNING, true, 297) }, "Rugged Armor Kit: the Tanning Rack, learned")
    H.eq(byKey["15000"].stations, nil, "the Black Forge is no Camping recipe: no station")
    H.same(byKey["15000"].tools, { "Black Forge" }, "it stays a tool")
end)

-- FRV-895: ForeverArtisan saves the client's own word for the group
H.test("crafting stations: the product's item ID tells them, whatever the group's word is (FRV-895)", function()
    local function Sources(group, other)
        local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
        FM.InitializeSavedData()
        local function Recipe(itemId, tool, word, learned)
            return { itemId = itemId, learned = learned ~= false, reagents = { { id = 4234, n = 2 } }, group = word,
                tools = tool and { { name = tool } } or nil }
        end
        env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 297, skillMax = 300, recipes = {
            ["Devilsaur Leggings"] = Recipe(15062, "Sewing Machine", other),
            ["Rugged Armor Kit"] = Recipe(15564, "Tanning Rack", other),
            ["Sewing Machine"] = Recipe(279945, nil, group, false),
            ["Tanning Rack"] = Recipe("279941", nil, group), -- an item ID as text
            ["Expert Campfire"] = Recipe(279974, nil, group), -- a campfire kit: no camp feature of the client's table
        } } } }
        local out = {}
        for key, craft in pairs(FM.BuildSources().byKey) do out[key] = { craft.camping or false, craft.stations or false } end
        return out
    end
    local english = Sources("Camping", "Armor")
    H.same(english, { ["15062"] = { false, { Station("Sewing Machine", SEWING, false) } },
        ["15564"] = { false, { Station("Tanning Rack", TANNING, true) } }, [TANNING] = { true, false }, ["279974"] = { true, false } }, "an English client")
    H.same(Sources("Lager", "Rüstung"), english, "a German one")
    H.same(Sources(nil, "Camping"), english, "no word at all, and the word on a recipe that makes no camp object")
end)

H.test("crafting stations: the skill to place one is its own tooltip line, else its Blueprint's in the client's data", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    Stub(FM, env)
    H.eq(FM.StationSkill(Station("Sewing Machine", SEWING)), 300, "Requires Leatherworking (300)")
    -- a station whose item the client has not loaded: its Blueprint, found by its name among the items known
    FM.R().names["273124"] = "Blueprint: Loom"
    FM.PatternSkill = function(key, prof)
        if key == "273124" and prof == "Tailoring" then return 250 end
        return nil
    end
    H.eq(FM.StationSkill(Station("Loom", "279998", false, 0, "Tailoring")), 250, "the Blueprint's skill")
    H.eq(FM.StationSkill(Station("Spinning Wheel", "279997", false, 0, "Tailoring")), nil, "neither known: nil")
    H.eq(FM.StationName("Sewing Machine"), "a Sewing Machine", "a")
    H.eq(FM.StationName("Iron Oven"), "an Iron Oven", "an")
end)

H.test("crafting stations: you have one when its Blueprint is learned or you hold one at its skill", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    local held, mail = Stub(FM, env)
    local function Have(station)
        return FM.CraftStations({ stations = { station } })[1].have
    end
    H.eq(Have(Station("Sewing Machine", SEWING, false, 300)), false, "none held, not learned: no")
    H.eq(Have(Station("Sewing Machine", SEWING, true, 300)), true, "its Blueprint learned: yes")
    held[SEWING] = 1
    H.eq(Have(Station("Sewing Machine", SEWING, false, 300)), true, "one held at 300: yes")
    local s = FM.CraftStations({ stations = { Station("Sewing Machine", SEWING, false, 297) } })[1]
    H.same({ s.have, s.held, s.req, s.gap }, { false, 1, 300, 3 }, "one held at 297: no, 3 points short")
    H.eq(Plain(FM.StationShortText(s)), " It needs Leatherworking 300 to be placed, you have 297.", "the skill it misses")
    held[SEWING] = nil
    mail[SEWING] = 1
    H.eq(Have(Station("Sewing Machine", SEWING, false, 300)), true, "one in the mail counts too")
    mail[SEWING] = nil
    H.eq(FM.CraftStations({ stations = { Station("Sewing Machine", SEWING, false, 300) } }, { ["Sewing Machine"] = true })[1].have,
        true, "one the plan buys before counts")
    -- a skill not known yet is no shortfall
    held["279996"] = 1
    H.eq(Have(Station("Unloaded Station", "279996", false, 1)), true, "held, skill not known: yes")
end)

H.test("crafting stations: the filters let a recipe count, every station must pass, and say why not", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    local held = Stub(FM, env)
    local devilsaur = { stations = { Station("Sewing Machine", SEWING, false, 297) } }
    H.same({ FM.StationsPass(devilsaur, Filters()) }, { false,
        "needs a Sewing Machine (Leatherworking 300, you have 297; Include not learned crafting stations is off)" }, "defaults: left out")
    H.same({ FM.StationsPass(devilsaur, Filters(true)) }, { false,
        "needs a Sewing Machine (Leatherworking 300, you have 297; Over skill level for crafting stations is off)" }, "Over skill level off")
    local ok, why, over = FM.StationsPass(devilsaur, Filters(true, true, 5))
    H.same({ ok, why, over and over.name, over and over.gap }, { true, nil, "Sewing Machine", 3 }, "cap 5: it counts, over your skill")
    H.same({ FM.StationsPass(devilsaur, Filters(true, true, 2)) }, { false,
        "needs a Sewing Machine (Leatherworking 300, you have 297; Over skill level cap for crafting stations is 2)" }, "cap 2: left out")
    -- at the skill it asks for
    local at300 = { stations = { Station("Sewing Machine", SEWING, false, 300) } }
    H.same({ FM.StationsPass(at300, Filters()) }, { false,
        "needs a Sewing Machine you do not have (Include not learned crafting stations)" }, "300, none: left out")
    H.same({ FM.StationsPass(at300, Filters(true)) }, { true }, "300, checked: it counts, nothing over your skill")
    H.same({ FM.StationsPass({ stations = { Station("Sewing Machine", SEWING, true, 300) } }, Filters()) }, { true },
        "its Blueprint learned: it counts with every option off")
    -- held but short: the skill decides, as for a station you lack
    held[SEWING] = 1
    H.eq((FM.StationsPass(devilsaur, Filters())), false, "held at 297: left out")
    H.eq((FM.StationsPass(devilsaur, Filters(true, true, 5))), true, "held at 297, cap 5: it counts")
    held[SEWING] = nil
    -- several stations: each must pass
    local both = { stations = { Station("Tanning Rack", TANNING, true, 297), Station("Sewing Machine", SEWING, false, 297) } }
    H.eq((FM.StationsPass(both, Filters(true, true, 2))), false, "the Tanning Rack learned, the Sewing Machine 3 short of a cap of 2: out")
    H.eq((FM.StationsPass(both, Filters(true, true, 5))), true, "within the cap: it counts")
    local rack = { stations = { Station("Sewing Machine", SEWING, true, 300), Station("Tanning Rack", TANNING, false, 300) } }
    H.same({ FM.StationsPass(rack, Filters()) }, { false,
        "needs a Tanning Rack you do not have (Include not learned crafting stations)" }, "the one you lack names it")
    H.same({ FM.StationsPass({ stations = { Station("Iron Oven", OVEN, false, 150, "Cooking") } }, Filters()) }, { false,
        "needs an Iron Oven you do not have (Include not learned crafting stations)" }, "an Iron Oven")
    H.same({ FM.StationsPass({ tools = { "Black Forge" } }, Filters()) }, { true }, "no station: it counts")
end)

H.test("crafting stations: Picks' rule (FRV-407): one on the AH counts whatever the filter says, none on the AH only with it", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    Stub(FM, env)
    local sewing = Station("Sewing Machine", SEWING, false, 300)
    local function OnAH() return true end
    local function NoneOnAH() return false end
    H.same({ FM.StationsPass({ stations = { sewing } }, Filters(), nil, OnAH) }, { true }, "on the AH: it counts, filter off")
    H.same({ FM.StationsPass({ stations = { sewing } }, Filters(), nil, NoneOnAH) }, { false,
        "needs a Sewing Machine: none on the AH (Include not learned crafting stations)" }, "none on the AH, filter off")
    local ok, why, over, none = FM.StationsPass({ stations = { sewing } }, Filters(true), nil, NoneOnAH)
    H.same({ ok, why, over, none and none.name }, { true, nil, nil, "Sewing Machine" }, "none on the AH, filter on: information only")
    -- a station over your skill keeps FRV-362's rule, on the AH or not
    local short = Station("Sewing Machine", SEWING, false, 297)
    H.same({ FM.StationsPass({ stations = { short } }, Filters(), nil, OnAH) }, { false,
        "needs a Sewing Machine (Leatherworking 300, you have 297; Include not learned crafting stations is off)" },
        "over your skill: the filter still decides")
    -- Craft passes no onAH: FRV-362's words
    H.same({ FM.StationsPass({ stations = { sewing } }, Filters()) }, { false,
        "needs a Sewing Machine you do not have (Include not learned crafting stations)" }, "Craft: unchanged")
end)

---------------------------------------------------------------- Craft

local function LoadTable()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", TABLE_FILES)
    FM.InitializeSavedData()
    Stub(FM, env)
    FM.IsExcluded = function() return false end
    FM.IsFavorite = function() return false end
    FM.ItemQuality = function() return 2 end
    FM.GetSettings().tableNoOutliers = false
    return FM, env
end

local function CraftRow(key, stations)
    local tools = {}
    for i, s in ipairs(stations or {}) do tools[i] = s.name end
    local craft = { makes = 1, recipe = "Recipe " .. key, skillNow = 297, prof = "lw", learned = true, tools = tools,
        stations = stations }
    return { key = key, craft = craft, learned = true, sell = 2000, usual = 2000, cost = 1000, profit = 900, p1g = 9000,
        qty = 50, own = 0, sold12 = 10, parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
end

local function Keys(FM, tab)
    local keys = {}
    for _, r in ipairs(FM.TableRowsOf(tab, "")) do keys[#keys + 1] = r.key end
    table.sort(keys)
    return table.concat(keys, ",")
end

H.test("crafting stations: Craft leaves out Devilsaur Leggings at 297 without a Sewing Machine, the options bring it back", function()
    local FM = LoadTable()
    local plain = CraftRow("801")
    local devilsaur = CraftRow("802", { Station("Sewing Machine", SEWING, false, 297) })
    FM.trade = { crafts = { plain, devilsaur } }
    H.eq(Keys(FM, "latest"), "801", "defaults: left out")
    local F = FM.FilterSet("latest")
    F.stations = true
    H.eq(Keys(FM, "latest"), "801", "Include not learned crafting stations alone: still out, 3 points short")
    F.stationOverSkill = true
    H.eq(Keys(FM, "latest"), "801,802", "Over skill level, cap 5: listed")
    F.stationOverSkillCap = 2
    H.eq(Keys(FM, "latest"), "801", "cap 2: out")
    -- the Sewing Machine's Blueprint learned at 300: listed with every option off
    F.stations, F.stationOverSkill, F.stationOverSkillCap = false, false, 5
    FM.trade = { crafts = { plain, CraftRow("803", { Station("Sewing Machine", SEWING, true, 300) }) } }
    H.eq(Keys(FM, "latest"), "801,803", "learned: listed")
end)

H.test("crafting stations: Craft's row tooltip has the red line of a station you lack, none of one you have", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "trade/sources/", "ui/RowTips.lua" })
    FM.InitializeSavedData()
    local held = Stub(FM, env)
    local function Lines(craft)
        local lines = {}
        FM.TipStations({ AddLine = function(_, text) lines[#lines + 1] = text end }, craft)
        return lines
    end
    local lines = Lines({ stations = { Station("Sewing Machine", SEWING, false, 297) } })
    H.eq(#lines, 1, "one line")
    H.eq(Plain(lines[1]), "Needs a Sewing Machine: you have none. It needs Leatherworking 300 to be placed, you have 297.", "its words")
    H.eq(lines[1]:sub(1, #RED), RED, "in red")
    -- on the AH: from its newest record
    FM.LatestRecord = function(key) return key == SEWING and { "r", "x" } or nil end
    FM.Dec = function() return 46900 end
    FM.MoneyShort = function(copper) return tostring(copper) end
    H.eq(Plain(Lines({ stations = { Station("Sewing Machine", SEWING, false, 300) } })[1]),
        "Needs a Sewing Machine: you have none (on the AH from 46900).", "at 300: the AH price, no shortfall")
    held[SEWING] = 1
    H.eq(Plain(Lines({ stations = { Station("Sewing Machine", SEWING, false, 297) } })[1]),
        "Needs a Sewing Machine: you hold one. It needs Leatherworking 300 to be placed, you have 297.", "held, short")
    H.eq(#Lines({ stations = { Station("Sewing Machine", SEWING, true, 300) } }), 0, "learned: no line")
    H.eq(#Lines({ tools = { "Black Forge" } }), 0, "no station: no line")
end)

---------------------------------------------------------------- Picks

local NOW_MINUTES = 400000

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

local loaded -- the namespace of the last SetupPicks, for StationLine
local function SetupPicks()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", PICK_FILES)
    H.SoldBefore(FM) -- batches larger than a first one (FRV-956)
    loaded = FM
    FM.InitializeSavedData()
    H.ListsAtRow(FM) -- (how a plan is made, not the price rule: FRV-1022)
    local held = Stub(FM, env)
    FM.GetSettings().tablePicksDynamic = false
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 1000000 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.Deposit = function(_, n) return n or 1 end
    FM.R().items["811"] = { d = Records(27) }
    FM.R().names[SEWING] = "Sewing Machine"
    return FM, env, held
end

-- Devilsaur Leggings, learned, needing the station given
local function PickRow(station)
    return { key = "811", craft = { makes = 1, prof = "lw", recipe = "Devilsaur Leggings", profName = "Leatherworking",
        learned = true, tools = { "Sewing Machine" }, stations = { station } }, learned = true, sell = 10000, usual = 10000,
        cost = 1000, profit = 10000 * 0.95 - 1000, qty = 50, own = 0, sold12 = 30,
        parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
end

-- The AH: the material, the Sewing Machine at 4g 69s (or at price; false: none on the AH), each item at its sell price
local function View(price, sells)
    if price == nil then price = 46900 end
    return { Get = function(key)
        if key == "900" then return { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } end
        if key == SEWING then return price and { ladder = { { price, 3 } }, qty = 3, own = 0 } or nil end
        return { ladder = { { sells and sells[key] or 10000, 50 } }, qty = 50, own = 0 }
    end }
end

-- The plan's pick of 811 (or its recipe to level for) and the pass's output
local function Plan(FM, env, station, price)
    local out = { crafts = { PickRow(station) } }
    FM.ComputePicks(out, { view = View(price), sources = { profs = { { short = "lw", skill = 297 } } }, now = env.clock,
        nowMinutes = NOW_MINUTES }, function() end)
    env.FlushTimers()
    for _, list in ipairs({ out.picks or {}, out.pickLevels or {} }) do
        for _, pick in ipairs(list) do
            if pick.key == "811" then return pick, out end
        end
    end
    return nil, out
end

-- Its tooltip line about the Sewing Machine: the text without colors and its color (nil: none, you have it)
local function StationLine(pick)
    for _, r in ipairs(pick.reasons) do
        if r[1] == "t" and pick.stations[r[2]].key == SEWING then
            local text, color = loaded.PickStationText(pick, pick.stations[r[2]])
            return Plain(text), color
        end
    end
    return nil
end

local ORANGE = "|cFFFF9933"

local function Near(a, b, what)
    H.eq(math.abs((a or 0) - (b or 0)) <= 1, true, string.format("%s (%s, %s)", what, tostring(a), tostring(b)))
end

H.test("crafting stations: Picks plans no Devilsaur Leggings at 297 without a Sewing Machine and says why", function()
    local FM, env = SetupPicks()
    local pick, out = Plan(FM, env, Station("Sewing Machine", SEWING, false, 297))
    H.eq(pick, nil, "defaults: no pick")
    H.eq(out.pickWhy["811"],
        "needs a Sewing Machine (Leatherworking 300, you have 297; Include not learned crafting stations is off)", "the reason")
    -- at 300 none on the AH (FRV-407): the filter decides, and names itself
    pick, out = Plan(FM, env, Station("Sewing Machine", SEWING, false, 300), false)
    H.eq(pick, nil, "at 300, none on the AH: no pick")
    H.eq(out.pickWhy["811"], "needs a Sewing Machine: none on the AH (Include not learned crafting stations)", "the reason")
end)

H.test("crafting stations: Picks buys a Sewing Machine on the AH with every option off and plans the craft after its price (FRV-407)", function()
    local FM, env, held = SetupPicks()
    -- one held: what the craft earns with nothing to buy
    held[SEWING] = 1
    local free = Plan(FM, env, Station("Sewing Machine", SEWING, false, 300))
    H.eq(free and free.kind, "craft", "one held: a pick")
    held[SEWING] = nil
    local pick, out = Plan(FM, env, Station("Sewing Machine", SEWING, false, 300))
    H.eq(pick and pick.kind, "craft", "at 300 with one on the AH, the options off: a pick")
    H.eq(out.pickWhy["811"], nil, "no reason against it")
    H.same(pick.toolsToBuy, { "Sewing Machine" }, "the plan buys it")
    local text, color = StationLine(pick)
    H.eq(text, "Sewing Machine, buy one on the AH up to 4g 69s 0c", "its line")
    H.eq(color, ORANGE, "in orange: an extra purchase")
    Near(pick.expected, free.expected - 46900, "Expected after the station's price")
    Near(pick.brings, free.brings - 46900, "and what counts of it for the plan")
    Near(pick.score, pick.brings * pick.conf, "its place in the order x its Confidence")
    H.eq(pick.onlyWith, nil, "it pays for the station alone: no Only do with")
    -- a station that costs more than the craft earns: no pick, the reason says so
    pick, out = Plan(FM, env, Station("Sewing Machine", SEWING, false, 300), math.floor(free.brings) + 1000)
    H.eq(pick, nil, "a dearer station: no pick")
    H.eq((Plain(out.pickWhy["811"]):gsub(" %(.-%)", "")), "the Sewing Machine does not pay off with this recipe, alone or with other picks",
        "the reason")
end)

H.test("crafting stations: Picks with Include not learned crafting stations and none on the AH: information only, no gold (FRV-407)", function()
    local FM, env = SetupPicks()
    FM.FilterSet("picks").stations = true
    local pick, out = Plan(FM, env, Station("Sewing Machine", SEWING, false, 300), false)
    H.eq(pick, nil, "no pick and no recipe to level for")
    H.eq(out.picks[1], nil, "no gold planned")
    H.eq(out.pickWhy["811"], "needs a Sewing Machine: none on the AH now", "why it is no pick")
end)

H.test("crafting stations: Picks with the options: within the cap information only, at the skill the station in the plan, in red", function()
    local FM, env = SetupPicks()
    local F = FM.FilterSet("picks")
    F.stations, F.stationOverSkill = true, true
    local pick, out = Plan(FM, env, Station("Sewing Machine", SEWING, false, 297))
    H.eq(pick and pick.kind, "level", "cap 5: information only")
    H.eq(out.picks[1], nil, "no pick of the plan")
    H.eq(out.pickWhy["811"], "needs Leatherworking 300 for a Sewing Machine (you have 297), one of the best recipes to level for",
        "why it is no pick")
    local text, color = StationLine(pick)
    H.eq(text, "Sewing Machine, buy one on the AH up to 4g 69s 0c. It needs Leatherworking 300 to be placed, you have 297.",
        "its line with the shortfall")
    H.eq(color, RED, "in red")
    F.stationOverSkillCap = 2
    pick, out = Plan(FM, env, Station("Sewing Machine", SEWING, false, 297))
    H.eq(pick, nil, "cap 2: no pick")
    H.eq(out.pickWhy["811"],
        "needs a Sewing Machine (Leatherworking 300, you have 297; Over skill level cap for crafting stations is 2)",
        "the reason names the cap")
    -- at 300 the plan buys it: a craft pick, its line orange (FRV-407: an extra purchase; red stays for the skill)
    pick = Plan(FM, env, Station("Sewing Machine", SEWING, false, 300))
    H.eq(pick and pick.kind, "craft", "a pick")
    text, color = StationLine(pick)
    H.eq(text, "Sewing Machine, buy one on the AH up to 4g 69s 0c", "its line")
    H.eq(color, ORANGE, "in orange")
    H.same(pick.toolsToBuy, { "Sewing Machine" }, "the plan buys it")
end)

H.test("crafting stations: Picks with the Sewing Machine's Blueprint learned at 300: a pick with every option off, no red line", function()
    local FM, env, held = SetupPicks()
    held[SEWING] = 1
    local free = Plan(FM, env, Station("Sewing Machine", SEWING, true, 300))
    H.eq(free and free.kind, "craft", "one held: a pick")
    H.same({ StationLine(free) }, { "Sewing Machine, in your bags" }, "its line, in no color")
    H.same(free.toolsToBuy, {}, "nothing to buy for it")
    -- none held (FRV-740): the Blueprint alone gives none, the plan buys one
    held[SEWING] = nil
    local pick = Plan(FM, env, Station("Sewing Machine", SEWING, true, 300))
    H.eq(pick and pick.kind, "craft", "none held: still a pick")
    H.same({ StationLine(pick) }, { "Sewing Machine, buy one on the AH up to 4g 69s 0c", ORANGE }, "its line")
    H.same(pick.toolsToBuy, { "Sewing Machine" }, "one to buy")
    Near(pick.expected, free.expected - 46900, "its price out of Expected")
    -- none on the AH and no price of its materials known: no cost and no red line, you can craft one
    pick = Plan(FM, env, Station("Sewing Machine", SEWING, true, 300), false)
    H.eq(pick and pick.kind, "craft", "none on the AH: still a pick")
    H.same({ StationLine(pick) }, { "Sewing Machine, craft one", ORANGE }, "craft one")
    Near(pick.expected, free.expected, "no price known, none counted")
end)

H.test("crafting stations: Picks keeps units of it you hold as a Stock pick, a held station short of skill is not bought again", function()
    local FM, env, held = SetupPicks()
    held["811"] = 5
    local pick, out = Plan(FM, env, Station("Sewing Machine", SEWING, false, 297))
    H.eq(pick and pick.kind, "stock", "your units are listed: nothing is made")
    H.eq(out.pickWhy["811"], nil, "it is a pick")
    -- the options on (review round 1): the station over your skill still leaves your units a Stock pick, never only
    -- the information row that would hide them
    local F = FM.FilterSet("picks")
    F.stations, F.stationOverSkill = true, true
    pick, out = Plan(FM, env, Station("Sewing Machine", SEWING, false, 297))
    H.eq(pick and pick.kind, "stock", "the options on: your units are still listed")
    H.eq(out.pickWhy["811"], nil, "the options on: it is a pick")
    held["811"] = nil
    held[SEWING] = 1
    pick = Plan(FM, env, Station("Sewing Machine", SEWING, false, 297))
    H.eq(pick and pick.kind, "level", "information only")
    H.eq(StationLine(pick), "Sewing Machine, you hold one. It needs Leatherworking 300 to be placed, you have 297.",
        "you hold one: no purchase")
end)

---------------------------------------------------------------- one station for several picks (FRV-407)

-- A recipe that needs the Sewing Machine at skill 300 (none learned or held), selling at sell; stations false: none
local function SewRow(FM, key, sell, stations)
    FM.R().items[key] = { d = Records(27) }
    FM.R().names[key] = "Recipe " .. key
    local row = PickRow(Station("Sewing Machine", SEWING, false, 300))
    row.key, row.sell, row.usual, row.profit = key, sell, sell, sell * 0.95 - 1000
    row.craft.recipe = "Recipe " .. key
    if stations == false then row.craft.tools, row.craft.stations = {}, {} end
    return row
end

-- The plan of these rows with the Sewing Machine at price (false: none on the AH) in the formula given: its picks by
-- item and the pass's output
local function PlanRows(FM, env, rows, price, formula)
    local sells = {}
    for _, row in ipairs(rows) do sells[row.key] = row.sell end
    local out = { crafts = rows }
    FM.ComputePicks(out, { view = View(price, sells), sources = { profs = { { short = "lw", skill = 300 } } }, now = env.clock,
        nowMinutes = NOW_MINUTES, formula = formula }, function() end)
    env.FlushTimers()
    local by = {}
    for _, p in ipairs(out.picks or {}) do by[p.key] = p end
    return by, out
end

-- How many picks buy the Sewing Machine
local function Buyers(out)
    local n = 0
    for _, p in ipairs(out.picks or {}) do
        for _, name in ipairs(p.toolsToBuy or {}) do
            if name == "Sewing Machine" then n = n + 1 end
        end
    end
    return n
end

-- What each craft earns with nothing to buy (no station needed): 811 and 812 the same, 813 more
local function FreeScores(FM, env)
    local rows = { SewRow(FM, "811", 10000, false), SewRow(FM, "812", 10000, false), SewRow(FM, "813", 16000, false) }
    local by, out = PlanRows(FM, env, rows, 46900)
    return by["811"].brings, by["812"].brings, by["813"].brings, math.max(200, 0.01 * out.pickBudget / out.pickSlots)
end

H.test("crafting stations: two picks that pay off only together share one Sewing Machine, each Only do with the other (FRV-407)", function()
    local FM, env = SetupPicks()
    local a, b, _, least = FreeScores(FM, env)
    H.eq(a > least and b > least, true, "each earns your minimum with the station free")
    -- the station costs more than either earns, less than both: neither pays for it alone
    local price = math.floor(math.max(a, b)) + 100
    H.eq(a + b - price >= least, true, "together they do")
    for _, formula in ipairs({ "ppg", "optimized", "pph" }) do
        local by, out = PlanRows(FM, env, { SewRow(FM, "811", 10000), SewRow(FM, "812", 10000) }, price, formula)
        local p1, p2 = by["811"], by["812"]
        H.eq(p1 ~= nil and p2 ~= nil, true, formula .. ": both are picks")
        H.same({ p1 and p1.extra or false, p2 and p2.extra or false }, { false, false }, formula .. ": both in the plan")
        H.eq(Buyers(out), 1, formula .. ": the station is bought once")
        H.eq(p1.onlyWith, "Only do with Pick #" .. p2.rank .. ".", formula .. ": 811 needs 812")
        H.eq(p2.onlyWith, "Only do with Pick #" .. p1.rank .. ".", formula .. ": 812 needs 811")
        -- the station's price once, shared: the plan's Expected is what both earn less it
        Near(p1.expected + p2.expected, a + b - price, formula .. ": the plan's Expected after one station")
        H.eq(out.pickWhy["811"], nil, formula .. ": no reason against 811")
        local text, color = StationLine(p1.toolsToBuy and p1 or p2)
        H.eq(text, string.format("Sewing Machine, buy one on the AH up to %s, its price shared by the 2 picks that need it",
            Plain(FM.FormatMoney(price))), formula .. ": the buyer's line")
        H.eq(color, ORANGE, formula .. ": in orange")
    end
end)

H.test("crafting stations: two picks that each pay for the Sewing Machine alone: no Only do with, the station bought once (FRV-407)", function()
    local FM, env = SetupPicks()
    local a, b, _, least = FreeScores(FM, env)
    local price = 20000
    H.eq(a - price >= least and b - price >= least, true, "each pays for it alone")
    local by, out = PlanRows(FM, env, { SewRow(FM, "811", 10000), SewRow(FM, "812", 10000) }, price)
    H.eq(by["811"] ~= nil and by["812"] ~= nil, true, "both are picks")
    H.same({ by["811"].onlyWith, by["812"].onlyWith }, {}, "no Only do with")
    H.eq(Buyers(out), 1, "the station is bought once")
end)

H.test("crafting stations: one pays for the Sewing Machine alone, the other only with it bought: only the second says so (FRV-407)", function()
    local FM, env = SetupPicks()
    local a, _, c, least = FreeScores(FM, env)
    local price = math.floor(a) + 100
    H.eq(c - price >= least and a - price < least, true, "813 pays for it alone, 811 does not")
    local by, out = PlanRows(FM, env, { SewRow(FM, "811", 10000), SewRow(FM, "813", 16000) }, price)
    local p1, p3 = by["811"], by["813"]
    H.eq(p1 ~= nil and p3 ~= nil, true, "both are picks")
    H.same({ p1.extra or false, p3.extra or false }, { false, false }, "both in the plan")
    H.same(p3.toolsToBuy, { "Sewing Machine" }, "813 buys it")
    H.eq(Buyers(out), 1, "the station is bought once")
    H.eq(p3.onlyWith, nil, "813 needs no other")
    H.eq(p1.onlyWith, "Only do with Pick #" .. p3.rank .. ".", "811 needs 813")
    -- its tooltip names the purchase of the other pick, in orange
    local text, color = StationLine(p1)
    H.eq(text, "Sewing Machine, another pick of the plan gets one (" .. Plain(FM.FormatMoney(price))
        .. "), its price shared by the 2 picks that need it", "811's line")
    H.eq(color, ORANGE, "in orange")
end)

H.test("crafting stations: a group shares the station's price by what each brings, no pick of it at a loss (review round 1)", function()
    local FM, env = SetupPicks()
    local a, _, c, least = FreeScores(FM, env)
    -- the station costs more than either earns: neither pays for it alone, together they do
    local price = math.floor(c) + 100
    H.eq(a + c - price >= least and c - price < least, true, "only together")
    local by, out = PlanRows(FM, env, { SewRow(FM, "811", 10000), SewRow(FM, "813", 16000) }, price)
    local p1, p3 = by["811"], by["813"]
    H.eq(p1 ~= nil and p3 ~= nil, true, "both are picks")
    H.eq(Buyers(out), 1, "the station is bought once")
    Near(p1.stationCost, price * a / (a + c), "811's part: as much of the price as of the profit it brings")
    Near(p3.stationCost, price * c / (a + c), "813's part")
    Near(p1.expected + p3.expected, a + c - price, "the plan's Expected after one station")
    H.eq(p1.expected > 0 and p3.expected > 0, true, "neither at a loss")
    H.same({ FM.PickStatus(p1) ~= "loss", FM.PickStatus(p3) ~= "loss" }, { true, true }, "no red cross")
end)

H.test("crafting stations: units you hold of a recipe are a Stock pick that shares no station with another (review round 1)", function()
    local FM, env, held = SetupPicks()
    local _, b, _, least = FreeScores(FM, env)
    local price = math.floor(b) + 100
    H.eq(b - price < least, true, "812 does not pay for the station alone")
    held["811"] = 50 -- they cover its batch: nothing to make, no station
    local by, out = PlanRows(FM, env, { SewRow(FM, "811", 10000), SewRow(FM, "812", 10000) }, price)
    H.eq(by["811"] and by["811"].kind, "stock", "811: your units listed")
    H.eq(by["811"].onlyWith, nil, "with no other pick")
    H.eq(by["812"], nil, "812 is no pick: nothing shares the station with it")
    H.eq(Buyers(out), 0, "no station bought")
end)

H.test("crafting stations: with Let the plan choose the number of picks two picks that pay off only together are planned together (review round 1)", function()
    local FM, env = SetupPicks()
    local a, b, _, least = FreeScores(FM, env)
    local price = math.floor(math.max(a, b)) + 100
    H.eq(a + b - price >= least, true, "together they pay")
    FM.GetSettings().tablePicksDynamic = true
    for _, formula in ipairs({ "ppg", "optimized", "pph" }) do
        local rows = { SewRow(FM, "811", 10000), SewRow(FM, "812", 10000), SewRow(FM, "813", 16000, false) }
        local by, out = PlanRows(FM, env, rows, price, formula)
        local p1, p2 = by["811"], by["812"]
        H.eq(p1 ~= nil and p2 ~= nil, true, formula .. ": both are picks")
        H.eq(by["813"] and by["813"].extra or false, false, formula .. ": the craft without a station in the plan")
        if formula == "pph" then
            -- Profit per hour plans 813 alone here, as it does with the station learned: the pair out of scope together
            H.same({ out.pickSlots, p1.extra or false, p2.extra or false }, { 1, true, true }, formula .. ": both out of scope")
            H.eq(math.abs(p1.rank - p2.rank), 1, formula .. ": next to each other")
        else
            H.same({ p1.extra or false, p2.extra or false }, { false, false }, formula .. ": both in the plan")
            H.eq(out.pickSlots >= 3, true, formula .. ": a count with room for the three (" .. tostring(out.pickSlots) .. ")")
        end
        H.eq(Buyers(out), 1, formula .. ": the station is bought once")
        H.eq(p1.onlyWith, "Only do with Pick #" .. p2.rank .. ".", formula .. ": 811 needs 812")
        Near(p1.expected + p2.expected, a + b - price, formula .. ": the plan's Expected after one station")
    end
end)

H.test("crafting stations: a group that does not fit the plan goes out of scope whole, its numbers the shown ones (FRV-407)", function()
    local FM, env = SetupPicks()
    local a, b, _, least = FreeScores(FM, env)
    FM.GetSettings().tableInvestPicks = 1
    least = math.max(least, 0.01 * 900000) -- one place: 1% of the whole budget
    local price = math.floor(math.max(a, b)) + 100
    H.eq(a + b - price >= least, true, "together they pass one place's minimum")
    -- the plan's one place goes to a craft that needs no station; the group of two cannot have it
    local rows = { SewRow(FM, "811", 10000), SewRow(FM, "812", 10000), SewRow(FM, "813", 16000, false) }
    local by, out = PlanRows(FM, env, rows, price)
    local p1, p2, p3 = by["811"], by["812"], by["813"]
    H.eq(p3 and p3.extra or false, false, "the plan: 813")
    H.eq(p1 ~= nil and p2 ~= nil, true, "the group is shown")
    H.same({ p1.extra, p2.extra }, { true, true }, "both out of scope")
    H.eq(math.abs(p1.rank - p2.rank), 1, "next to each other")
    H.eq(p1.onlyWith, "Only do with Pick #" .. p2.rank .. ".", "811 names 812's number")
    H.eq(p2.onlyWith, "Only do with Pick #" .. p1.rank .. ".", "812 names 811's number")
    H.eq(Buyers(out), 1, "the station once")
end)

H.test("crafting stations: Only do with lists several picks, and the steps line starts with it in orange (FRV-407)", function()
    local FM = LoadTable()
    H.eq(FM.PickOnlyWithText({ 2 }), "Only do with Pick #2.", "one")
    H.eq(FM.PickOnlyWithText({ 2, 5 }), "Only do with Picks #2 and #5.", "two")
    H.eq(FM.PickOnlyWithText({ 2, 3, 5 }), "Only do with Picks #2, #3 and #5.", "three")
    H.eq(FM.PickOnlyWithText({}), nil, "none")
    local text = FM.PickStepsText({ steps = { "buy 80 Thick Leather up to 1g", "make 2" }, onlyWith = "Only do with Pick #2." })
    H.eq(text:find("^" .. ORANGE .. "Only do with Pick #2%.|r ") ~= nil, true, "in orange first")
    H.eq(Plain(text), "Only do with Pick #2. Next: buy 80 Thick Leather up to 1g  >  make 2", "then what is next")
end)

---------------------------------------------------------------- the filters dialog

H.test("crafting stations: the dialog's three options after Include not learned recipes, greyed out as their parents", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "ui/Layers.lua", "ui/Filters.lua" })
    FM.InitializeSavedData()
    local create = env.CreateFrame
    env.CreateFrame = function(kind, name, ...)
        local f = create(kind, name, ...)
        f.shown = true
        if name then env[name] = f end
        f.SetEnabled = function(self, on) self.enabled = on and true or false end
        f.IsEnabled = function(self) return self.enabled ~= false end
        f.SetPoint = function(self, ...) self.pt = { ... } end
        f.SetChecked = function(self, on) self.checked = on and true or false end
        f.GetChecked = function(self) return self.checked end
        return f
    end
    FM.TextCheck = function(parent, text)
        local c = env.CreateFrame("CheckButton", nil, parent)
        c.label = parent:CreateFontString()
        c.label:SetText(text)
        c.Fit = function() end
        return c
    end
    FM.FiltersWanted = function() return true end
    FM.FiltersDialogClosed = function() end
    FM.TableFiltersChanged = function() end
    local function Shown()
        local keys = {}
        for _, row in ipairs(env.ForeverMarketFilters.rows) do
            if row.label:IsShown() then keys[#keys + 1] = row.opt.key end
        end
        return keys
    end
    local function Row(key)
        for _, row in ipairs(env.ForeverMarketFilters.rows) do
            if row.opt.key == key then return row end
        end
    end
    local function After(keys, key)
        for i, k in ipairs(keys) do
            if k == key then return keys[i + 1] end
        end
    end
    local function Enabled(key)
        local row = Row(key)
        return (row.check or row.box):IsEnabled()
    end
    for _, tab in ipairs({ "picks", "latest" }) do
        FM.FiltersDialogSync(tab)
        local keys = Shown()
        H.eq(After(keys, "overRep"), "stations", tab .. ": right after Include not learned recipes and its children")
        H.eq(After(keys, "stations"), "stationOverSkill", tab .. ": then its Over skill level")
        H.eq(After(keys, "stationOverSkill"), "stationOverSkillCap", tab .. ": then its cap")
        H.eq(Row("stations").label:GetText(), "Include not learned crafting stations", tab .. ": its label")
        H.eq(Row("stationOverSkill").label:GetText(), "Over skill level", tab .. ": the child's label")
        H.eq(Row("stationOverSkillCap").label:GetText(), "Over skill level cap", tab .. ": the cap's label")
        H.eq(Row("stations").label.pt[4], Row("learn").label.pt[4], tab .. ": at the level of Include not learned recipes")
        H.eq(Row("stationOverSkill").label.pt[4], Row("overSkill").label.pt[4], tab .. ": indented once")
        H.eq(Row("stationOverSkillCap").label.pt[4], Row("overSkillCap").label.pt[4], tab .. ": indented twice")
        H.eq(Row("stationOverSkillCap").box:GetText(), "5", tab .. ": a cap of 5")
        for _, key in ipairs({ "stations", "stationOverSkill", "stationOverSkillCap" }) do
            H.eq(Row(key).opt.tip ~= nil, true, tab .. ": " .. key .. " has a Shift tip")
        end
        H.same({ Enabled("stations"), Enabled("stationOverSkill"), Enabled("stationOverSkillCap") }, { true, false, false },
            tab .. ": by default only the parent")
        local F = FM.FilterSet(tab)
        F.stations = true
        FM.FiltersDialogSync(tab)
        H.same({ Enabled("stationOverSkill"), Enabled("stationOverSkillCap") }, { true, false }, tab .. ": checked, its child")
        F.stationOverSkill = true
        FM.FiltersDialogSync(tab)
        H.eq(Enabled("stationOverSkillCap"), true, tab .. ": both checked, the cap")
        F.stations = false
        FM.FiltersDialogSync(tab)
        H.same({ Enabled("stationOverSkill"), Enabled("stationOverSkillCap") }, { false, false },
            tab .. ": the parent unchecked greys both")
    end
    -- Picks' Exclude crafting greys them out (craftOnly), Learn has none of them
    local F = FM.FilterSet("picks")
    F.stations, F.noCraft = true, true
    FM.FiltersDialogSync("picks")
    H.eq(Enabled("stations"), false, "Picks with Exclude crafting: off")
    FM.FiltersDialogSync("learn")
    H.eq(Row("stations").label:IsShown(), false, "not on Learn")
end)

H.test("crafting stations: the options' defaults on Picks and Craft, and an older saved set gets them", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua" })
    FM.InitializeSavedData()
    for _, tab in ipairs({ "picks", "latest" }) do
        local F = FM.FilterSet(tab)
        H.same({ F.stations, F.stationOverSkill, F.stationOverSkillCap }, { false, false, 5 }, tab .. ": off, off, 5")
    end
    H.same(FM.FILTER_TABS.stations, { picks = true, latest = true }, "Picks' and Craft's option")
    local s = { tableFilters = { picks = { overSkillCap = 25, stationOverSkillCap = 1500 } } }
    FM.MigrateFilters(s)
    H.same({ s.tableFilters.picks.stations, s.tableFilters.picks.stationOverSkillCap, s.tableFilters.picks.overSkillCap },
        { false, 999, 25 }, "missing: the default; a cap over 999: 999")
end)

---------------------------------------------------------------- a station from its Blueprint (FRV-454)

local BLUEPRINT, THREAD = "279946", "901"

H.test("crafting stations: Blueprint: Sewing Machine on the AH teaches its Camping recipe, a recipe to learn (FRV-454)", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    Stub(FM, env)
    FM.R().names[BLUEPRINT] = "Blueprint: Sewing Machine"
    FM.R().names["279947"] = "Blueprint: Tanning Rack"
    FM.PatternSkill = function(key) return (key == BLUEPRINT and 300) or (key == "279947" and 125) or nil end
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 300, skillMax = 300, recipes = {
        ["Sewing Machine"] = { itemId = 279945, group = "Camping", name = "Sewing Machine", learned = false,
            reagents = { { id = 901, n = 1 } } },
        ["Tanning Rack"] = { itemId = 279941, group = "Camping", name = "Tanning Rack", learned = true,
            reagents = { { id = 902, n = 1 } } },
    } } } }
    local byKey = FM.BuildSources().byKey
    local sewing = byKey[SEWING]
    H.eq(sewing and sewing.learned, false, "the Sewing Machine's recipe: to learn")
    H.eq(sewing and sewing.camping, true, "a Camping recipe")
    local route = sewing and sewing.learn and sewing.learn[1] or {}
    H.same({ #sewing.learn, route.kind, route.key, route.req, route.est }, { 1, "ah", BLUEPRINT, 300, false },
        "learned from its Blueprint on the AH, Leatherworking 300")
    H.same({ byKey[TANNING].learned, byKey[TANNING].camping, byKey[TANNING].learn }, { true, true, nil },
        "the Tanning Rack's, learned: a craft, nothing to learn (not in Learn)")
end)

-- The Sewing Machine's Camping recipe, not learned: its Blueprint on the AH (skill req, 300 by default), one material
-- at mats
local function CampRow(mats, req)
    return { key = SEWING, craft = { makes = 1, prof = "lw", recipe = "Sewing Machine", profName = "Leatherworking",
        learned = false, camping = true, tools = {}, skillNow = 300,
        learn = { { kind = "ah", key = BLUEPRINT, req = req or 300, level = 0 } } }, learned = false, sell = 46900,
        usual = 46900, cost = mats, profit = 46900 * 0.95 - mats, qty = 3, own = 0, sold12 = 1,
        parts = { { key = THREAD, n = 1, unit = mats, src = "ah" } } }
end

H.test("crafting stations: Learn finds a Blueprint by the station's name and its own; its tooltip says what it is for (FRV-454)", function()
    local FM, env = LoadTable()
    FM.GetName = function(key) return ({ [SEWING] = "Sewing Machine", ["811"] = "Devilsaur Leggings" })[key] or ("Item " .. key) end
    local camp = CampRow(2100)
    FM.trade = { learn = { camp }, crafts = {} }
    local function Found(search)
        local rows = FM.TableRowsOf("learn", search)
        return #rows == 1 and rows[1].key or nil
    end
    H.eq(Found("sewing"), SEWING, "\"sewing\": the station's name")
    H.eq(Found("blueprint: sew"), SEWING, "\"blueprint: sew\": the Blueprint's name")
    H.eq(Found("tanning"), nil, "another name: nothing")
    -- its tooltip: the recipes of yours that need one, the best by profit per craft
    FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "trade/sources/", "ui/RowTips.lua" })
    FM.InitializeSavedData()
    FM.trade = {}
    FM.MoneyShort = function(copper) return FM.FormatMoney(copper) end
    FM.LatestRecord = function(key) return key == SEWING and { "r", "x" } or nil end
    FM.Dec = function() return 46900 end
    local a = PickRow(Station("Sewing Machine", SEWING, false, 300))
    local b = PickRow(Station("Sewing Machine", SEWING, false, 300))
    b.key, b.craft.recipe, b.profit = "812", "Devilsaur Gauntlets", 12000
    local other = PickRow(Station("Sewing Machine", SEWING, false, 300))
    other.key, other.learned = "813", false -- one you have not learned: not yours yet
    FM.trade.crafts = { a, b, other, CraftRow("814") }
    local lines = FM.StationUseLines(camp)
    for i, line in ipairs(lines) do lines[i] = Plain(line) end
    H.same(lines, { "Lets you craft your own Sewing Machine instead of buying one (4g 69s 0c). Needed by 2 of your recipes "
        .. "(best: Devilsaur Gauntlets, +1g 20s 0c per craft)." }, "what it is for")
    -- its materials cost more than one on the AH: buying one is cheaper now
    lines = FM.StationUseLines(CampRow(50000))
    H.eq(Plain(lines[2]), "Buying one is cheaper now (its materials cost 5g 0s 0c).", "buying is cheaper")
    FM.trade.crafts = {}
    H.eq(Plain(FM.StationUseLines(camp)[1]), "Lets you craft your own Sewing Machine instead of buying one (4g 69s 0c). Needed by "
        .. "none of your recipes.", "no recipe of yours needs one")
end)

-- The plan of Devilsaur Leggings (811, the Sewing Machine not learned, Leatherworking 300) with the Sewing Machine at
-- price (false: none on the AH) and its Blueprint at bpPrice (its materials mats, 21s by default; req: the skill it asks
-- for). No pick sells Sewing Machines here
local function BlueprintPlan(FM, env, price, bpPrice, mats, req)
    FM.IsExcluded = function(key) return key == SEWING end
    FM.R().names[BLUEPRINT] = "Blueprint: Sewing Machine"
    local out = { crafts = { PickRow(Station("Sewing Machine", SEWING, false, 300)), CampRow(mats or 2100, req) } }
    FM.ComputePicks(out, { view = View(price, { [BLUEPRINT] = bpPrice, [THREAD] = mats or 2100 }),
        sources = { profs = { { short = "lw", skill = 300 } } }, now = env.clock, nowMinutes = NOW_MINUTES }, function() end)
    env.FlushTimers()
    for _, pick in ipairs(out.picks or {}) do
        if pick.key == "811" then return pick, out end
    end
    return nil, out
end

local function Has(list, value)
    for _, v in ipairs(list or {}) do
        if v == value then return true end
    end
    return false
end

H.test("crafting stations: Picks with Include not learned crafting stations off plans no Blueprint (FRV-454)", function()
    local FM, env = SetupPicks()
    local pick, out = BlueprintPlan(FM, env, false, 30000)
    H.eq(pick, nil, "none on the AH: no pick")
    H.eq(out.pickWhy["811"], "needs a Sewing Machine: none on the AH (Include not learned crafting stations)", "FRV-407's reason")
    pick = BlueprintPlan(FM, env, 46900, 30000)
    H.same(pick and pick.toolsToBuy, { "Sewing Machine" }, "one on the AH: bought, never its Blueprint")
    H.eq(pick.stationsMade, nil, "nothing crafted")
    -- nor is the Blueprint a recipe to learn of its own
    FM.IsExcluded = function() return false end
    local out2 = { crafts = { CampRow(2100) } }
    FM.ComputePicks(out2, { view = View(46900, { [BLUEPRINT] = 30000, [THREAD] = 2100 }),
        sources = { profs = { { short = "lw", skill = 300 } } }, now = env.clock, nowMinutes = NOW_MINUTES }, function() end)
    env.FlushTimers()
    H.eq(out2.pickWhy[SEWING], "a crafting station's Blueprint (Include not learned crafting stations)", "the Blueprint: why not")
end)

H.test("crafting stations: Picks with none on the AH learns the Blueprint when it pays off, else information only (FRV-454)", function()
    local FM, env, held = SetupPicks()
    FM.FilterSet("picks").stations = true
    -- the craft with a station held: what it earns with nothing to buy
    held[SEWING] = 1
    local free = Plan(FM, env, Station("Sewing Machine", SEWING, false, 300))
    held[SEWING] = nil
    local pick, out = BlueprintPlan(FM, env, false, 30000)
    H.eq(pick and pick.kind, "craft", "a 3g Blueprint: a pick")
    H.eq(out.pickWhy["811"], nil, "no reason against it")
    local text, color = StationLine(pick)
    H.eq(text, "Sewing Machine, learn its Blueprint (3g 0s 0c) and craft one (materials 21s 0c)", "its line")
    H.eq(color, ORANGE, "in orange")
    H.same(pick.stationsMade, { "Sewing Machine" }, "it crafts the station")
    H.eq(pick.toolsToBuy == nil or #pick.toolsToBuy == 0, true, "it buys none on the AH")
    -- the Blueprint over 3 days and the materials out of Expected; both in the gold it needs
    Near(pick.expected, free.expected - (30000 / 3 + 2100), "Expected after the Blueprint's charge")
    Near(pick.invest, free.invest + 30000 + 2100, "the gold it needs")
    H.eq(Plain(pick.steps[1]), "buy Blueprint: Sewing Machine on the AH (3g 0s 0c) and learn it", "its first step")
    H.eq(Plain(pick.steps[pick.stationStep]), "craft a Sewing Machine (materials 21s 0c) and use it", "crafted after the purchases")
    H.eq(Has(pick.shopping, BLUEPRINT) and Has(pick.shopping, THREAD), true, "the Blueprint and its material to buy")
    -- a Blueprint that does not pay back within 3 days of sales (gold enough for it): information only, as before
    env.GetMoney = function() return 100000000 end
    pick, out = BlueprintPlan(FM, env, false, 5000000)
    H.eq(pick, nil, "a 500g Blueprint: no pick")
    H.eq(Plain(out.pickWhy["811"]), "needs a Sewing Machine: none on the AH now, and its Blueprint (500g 0s 0c) with one's "
        .. "materials (21s 0c) does not pay off with this recipe", "why")
    -- a Blueprint over your skill (FRV-362's rules on its requirement): none, as before
    env.GetMoney = function() return 1000000 end
    pick, out = BlueprintPlan(FM, env, false, 30000, 2100, 305)
    H.eq(pick, nil, "a Blueprint at 305: no pick")
    H.eq(out.pickWhy["811"], "needs a Sewing Machine: none on the AH now", "FRV-407's information")
end)

H.test("crafting stations: Picks with one on the AH takes the cheaper of buying it and its Blueprint (FRV-454)", function()
    local FM, env = SetupPicks()
    FM.FilterSet("picks").stations = true
    -- a 3g Blueprint: 1g over 3 days and 21s of materials, less than the 4g 69s one on the AH
    local pick = BlueprintPlan(FM, env, 46900, 30000)
    H.same(pick and pick.stationsMade, { "Sewing Machine" }, "the Blueprint")
    H.eq(StationLine(pick), "Sewing Machine, learn its Blueprint (3g 0s 0c) and craft one (materials 21s 0c), less for this "
        .. "pick than one on the AH (4g 69s 0c)", "its line")
    -- a 43g Blueprint: 14g 33s over 3 days, more than the one on the AH
    pick = BlueprintPlan(FM, env, 46900, 430000)
    H.same(pick and pick.toolsToBuy, { "Sewing Machine" }, "the one on the AH")
    H.eq(pick.stationsMade, nil, "no Blueprint")
end)

H.test("crafting stations: a pick that needs the Sewing Machine another pick crafts from its Blueprint rides on it (FRV-454)", function()
    local FM, env = SetupPicks()
    FM.FilterSet("picks").stations = true
    FM.IsExcluded = function(key) return key == SEWING end
    local rows = { SewRow(FM, "811", 10000), SewRow(FM, "812", 10000), CampRow(2100) }
    local by, out = PlanRows(FM, env, rows, false)
    -- PlanRows prices every other item at its row's sell price: the Blueprint and its material too
    H.eq(by["811"] ~= nil and by["812"] ~= nil, true, "both are picks")
    local made = 0
    for _, p in ipairs(out.picks or {}) do
        if p.stationsMade then made = made + 1 end
    end
    H.eq(made, 1, "one of them learns the Blueprint and crafts the station")
    local rider = by["811"].stationsMade and by["812"] or by["811"]
    H.eq((StationLine(rider) or ""):find("^Sewing Machine, another pick of the plan gets one") ~= nil, true,
        "the other rides on it")
end)

H.test("crafting stations: a Blueprint that gives no pick leaves the units you hold a Stock pick, or the one on the AH bought (review round 1 of PR 180)", function()
    local FM, env, held = SetupPicks()
    FM.FilterSet("picks").stations = true
    -- none on the AH, a 29g Blueprint (within one pick's 30g, but it does not pay back within 3 days of the crafts' sales):
    -- no craft, the 4 Devilsaur Leggings you hold are still listed
    held["811"] = 4
    local pick, out = BlueprintPlan(FM, env, false, 290000)
    H.eq(pick and pick.kind, "stock", "your units: a Stock pick")
    H.eq(out.pickWhy["811"], nil, "it is a pick")
    -- a 4g Sewing Machine on the AH and a 9g Blueprint (3g over 3 days and 21s, less than 4g): with 12 held only 3 are
    -- crafted, the Blueprint does not pay back within 3 days of their sales (9g / 85s > 9), buying the station does
    held["811"] = 12
    pick, out = BlueprintPlan(FM, env, 40000, 90000)
    H.eq(pick and pick.kind, "craft", "a pick")
    H.same(pick and pick.toolsToBuy, { "Sewing Machine" }, "the one on the AH")
    H.eq(pick and pick.stationsMade, nil, "no Blueprint")
    H.eq(out.pickWhy["811"], nil, "no reason against it")
    -- (review round 2) a budget under 12g 21s: a 4g 50s Sewing Machine and a 12g Blueprint (4g over 3 days and 21s, less
    -- than 4g 50s) the plan cannot afford with its materials; with 4 held that was only their Stock pick, buying the
    -- station crafts
    env.GetMoney = function() return 130000 end
    held["811"] = 4
    pick, out = BlueprintPlan(FM, env, 45000, 120000)
    H.eq(out.pickBudget < 120000 + 2100, true, "the budget is short of the Blueprint and its materials")
    H.eq(pick and pick.kind, "craft", "a pick that crafts")
    H.same(pick and pick.toolsToBuy, { "Sewing Machine" }, "the one on the AH")
end)

-- FRV-463: an out-of-scope pick with a number you set (FM.RemakePick) and the "Add item to Picks..." preview
-- (FM.PreviewPick) judge a station you lack as the plan does: they build the Camping recipes not learned too
-- (FM.PicksCampRows), so with Include not learned crafting stations checked the Blueprint route applies; unchecked,
-- nothing changes
H.test("crafting stations: Add item to Picks... and an edited pick out of scope take the Blueprint route as the plan does (FRV-463)", function()
    local FM, env = SetupPicks()
    FM.FilterSet("picks").stations = true
    local plan, out = BlueprintPlan(FM, env, false, 30000)
    H.same(plan and plan.stationsMade, { "Sewing Machine" }, "the plan learns the Blueprint")
    local ctx = { view = View(false, { [BLUEPRINT] = 30000, [THREAD] = 2100 }),
        sources = { profs = { { short = "lw", skill = 300 } } }, now = env.clock, nowMinutes = NOW_MINUTES }
    local BLUEPRINT_LINE = "Sewing Machine, learn its Blueprint (3g 0s 0c) and craft one (materials 21s 0c)"
    -- Add item to Picks...: 2 Devilsaur Leggings
    local res, why = FM.PreviewPick(out, ctx, "811", "craft", 2)
    local pick = res and res.pick
    H.same(pick and pick.stationsMade, { "Sewing Machine" }, "the preview learns the Blueprint; not " .. tostring(why))
    H.eq(pick and StationLine(pick), BLUEPRINT_LINE, "its line")
    H.eq(pick and Plain(pick.steps[1]), "buy Blueprint: Sewing Machine on the AH (3g 0s 0c) and learn it", "its step")
    H.eq(pick and Has(pick.shopping, BLUEPRINT), true, "the Blueprint to buy")
    -- the plan's pick out of scope, with your number of 2
    plan.extra = true
    local e = { key = "811", n = 2, from = "craft", since = env.clock, at = env.clock, held = 0 }
    local extra, why2 = FM.RemakePick(out, ctx, "811", e)
    H.same(extra and extra.stationsMade, { "Sewing Machine" }, "the edited pick learns the Blueprint; not " .. tostring(why2))
    H.eq(extra and StationLine(extra), BLUEPRINT_LINE, "its line")
    -- its charge: the Blueprint over 3 days and one station's materials, out of Expected as in the preview
    H.eq(extra and pick and extra.expected, pick and pick.expected, "the same Expected as the preview of the same number")
    -- unchecked: neither learns it, the red line of a station you lack stays (as before FRV-463)
    FM.FilterSet("picks").stations = false
    res = FM.PreviewPick(out, ctx, "811", "craft", 2)
    pick = res and res.pick
    H.eq(pick and pick.stationsMade, nil, "the preview: no Blueprint")
    local text, color = StationLine(pick)
    H.same({ text, color }, { "Sewing Machine, you have none, and none is on the AH now", RED }, "the red line")
    out.picks[#out.picks + 1] = { key = "812", extra = true }
    extra = FM.RemakePick(out, ctx, "811", e)
    H.eq(extra and extra.stationsMade, nil, "the edited pick: no Blueprint")
end)

---------------------------------------------------------------- the station in the plan: its step, the sniper, its line (FRV-740)

local SEWING_SPELL = 1307391 -- places a Sewing Machine

-- The plan of Devilsaur Leggings at 300 with what is told of the station: the pick, shown as the marketplace's plan
local function Shown(FM, env, learned, price, crafts)
    local out = { crafts = { PickRow(Station("Sewing Machine", SEWING, learned, 300)) } }
    for _, row in ipairs(crafts or {}) do out.crafts[#out.crafts + 1] = row end
    FM.IsExcluded = function(key) return key == SEWING end -- (no pick makes Sewing Machines here)
    local view = View(price)
    FM.ComputePicks(out, { view = { Get = function(key)
        if key == THREAD then return { ladder = { { 2100, 100 } }, qty = 100, own = 0 } end
        return view.Get(key)
    end }, sources = { profs = { { short = "lw", skill = 300 } } }, now = env.clock, nowMinutes = NOW_MINUTES }, function() end)
    env.FlushTimers()
    FM.trade = { picks = out.picks, pickAt = env.clock }
    for _, pick in ipairs(out.picks or {}) do
        if pick.key == "811" then return pick, out end
    end
    return nil, out
end

-- The Sewing Machine's Camping recipe, learned: its materials at mats
local function OwnRecipe(mats)
    local row = CampRow(mats)
    row.learned, row.craft.learned, row.craft.learn = true, true, nil
    return row
end

-- The station among what a pick still buys (FM.PickBuysLeft)
local function ToBuy(FM, pick)
    for _, b in ipairs(FM.PickBuysLeft(pick)) do
        if b.key == SEWING then return { b.ah, b.top, b.station } end
    end
    return nil
end

local function StepOf(pick, offset) return Plain(pick.steps[pick.makeStep + (offset or 0)]) end

H.test("stations in the plan: one in your bags is a step right before the crafts, nothing bought (FRV-740)", function()
    local FM, env, held = SetupPicks()
    held[SEWING] = 1
    local pick = Shown(FM, env, false)
    H.eq(pick.stationStep, pick.makeStep - 1, "its step: right before make")
    H.eq(StepOf(pick, -1), "use your Sewing Machine", "the step")
    H.eq(StepOf(pick):find("^make ") ~= nil, true, "then the crafts")
    H.eq(FM.PickStationStep(pick), "use your Sewing Machine", "as it is now")
    H.same({ pick.toolsToBuy, pick.stationCost, ToBuy(FM, pick) }, { {} }, "no purchase, no cost")
    H.same({ StationLine(pick) }, { "Sewing Machine, in your bags" }, "its tooltip line")
end)

-- The plan of Bankalt's Devilsaur Leggings; alt: what Bankalt holds, change(row): the row before the plan
local function BankaltPlan(FM, env, alt, change)
    FM.OtherCharsStock = function(key)
        local n = alt[key] or 0
        if n <= 0 then return {}, 0, 0 end
        return { { char = "Bankalt", name = "Bankalt", all = n, free = n, places = { bags = n } } }, n, n
    end
    FM.GetSettings().tableChar = "all"
    FM.IsExcluded = function(key) return key == SEWING end
    local row = PickRow(Station("Sewing Machine", SEWING, false, 300))
    row.craft.other, row.craft.char, row.craft.charName = true, "Bankalt", "Bankalt"
    if change then change(row) end
    local out = { crafts = { row } }
    FM.ComputePicks(out, { view = View(), sources = { profs = { { short = "lw", skill = 300 } } }, now = env.clock,
        nowMinutes = NOW_MINUTES }, function() end)
    env.FlushTimers()
    FM.trade = { picks = out.picks, pickAt = env.clock }
    for _, pick in ipairs(out.picks or {}) do
        if pick.key == "811" then return pick, out end
    end
    return nil, out
end

H.test("stations in the plan: another character's recipe uses the station that character holds, not yours (FRV-892)", function()
    local FM, env, held = SetupPicks()
    local alt = { [SEWING] = 1 }
    local pick = BankaltPlan(FM, env, alt)
    H.same({ pick.char, pick.toolsToBuy, pick.stationCost, ToBuy(FM, pick) }, { "Bankalt", {} }, "Bankalt has one: no purchase, no cost")
    H.same({ StepOf(pick, -1), (StationLine(pick)) }, { "use your Sewing Machine", "Sewing Machine, you hold one" }, "its step and line")
    alt[SEWING] = nil
    H.same({ StationLine(pick) }, { "Sewing Machine, used up, you have none now", ORANGE }, "its line follows Bankalt's")
    -- one only you hold
    held[SEWING] = 1
    pick = BankaltPlan(FM, env, alt)
    H.same({ StepOf(pick, -1), ToBuy(FM, pick) }, { "buy a Sewing Machine up to 4g 69s 0c and use it", { 1, 46900, true } }, "Bankalt needs one")
    -- bought for it since: it waits with you to be sent
    local since = FM.BoughtSince
    FM.BoughtSince = function(key, ...) return key == SEWING and 1 or since and since(key, ...) or 0 end
    H.same({ ToBuy(FM, pick)[1], FM.PickStationStep(pick) }, { 0, "use your Sewing Machine" }, "one bought for it is there")
    FM.BoughtSince = since
    -- everyone's stock counts: yours can be sent
    FM.FilterSet("picks").allStock = true
    pick = BankaltPlan(FM, env, alt)
    H.same({ StepOf(pick, -1), pick.toolsToBuy }, { "use your Sewing Machine", {} }, "with Stock of all characters yours counts")
end)

H.test("stations in the plan: your own recipe does not use a station only another character holds (FRV-892)", function()
    local FM, env = SetupPicks()
    local pick = BankaltPlan(FM, env, { [SEWING] = 1 }, function(row)
        row.craft.other, row.craft.char, row.craft.charName = nil, nil, nil
    end)
    H.same({ pick.char, ToBuy(FM, pick) }, { nil, { 1, 46900, true } }, "you need one, as before")
end)

H.test("tools in the plan: another character's recipe uses the tool that character holds, by its items (FRV-892)", function()
    local HAMMER = "5956"
    local function Hammer(row)
        row.craft.tools, row.craft.stations, row.craft.toolItems = { "Blacksmith Hammer" }, nil, { ["Blacksmith Hammer"] = { 5956 } }
    end
    local function Bought(held, alt, all, own)
        local FM, env, mine = SetupPicks()
        FM.VendorUnit = function(key) return key == HAMMER and 18 or nil end
        FM.FilterSet("picks").allStock = all or false
        if held then mine[HAMMER] = 1 end
        local pick = BankaltPlan(FM, env, alt and { [HAMMER] = 1 } or {}, function(row)
            Hammer(row)
            if own then row.craft.other, row.craft.char, row.craft.charName = nil, nil, nil end
        end)
        return pick.toolCost or 0
    end
    H.eq(Bought(false, true), 0, "Bankalt holds one: none bought")
    H.eq(Bought(true, false), 18, "only you hold one: Bankalt's pick buys one")
    H.eq(Bought(true, false, true), 0, "with Stock of all characters yours counts")
    H.eq(Bought(true, false, false, true), 0, "your own recipe uses yours")
    H.eq(Bought(false, true, false, true), 18, "and not Bankalt's")
end)

H.test("one station serves the picks of two characters, a tool only those of its own (FRV-892)", function()
    -- your recipe 812 and Bankalt's 811, both need the same thing and nobody holds one; both pay for it alone
    local function Two(tool, all)
        local FM, env = SetupPicks()
        FM.VendorUnit = function(key) return key == "5956" and 18 or nil end
        FM.OtherCharsStock = function() return {}, 0, 0 end
        FM.GetSettings().tableChar = "all"
        FM.FilterSet("picks").allStock = all or false
        FM.IsExcluded = function(key) return key == SEWING end
        local rows = { SewRow(FM, "811", 10000), SewRow(FM, "812", 16000) }
        rows[1].craft.other, rows[1].craft.char, rows[1].craft.charName = true, "Bankalt", "Bankalt"
        for _, row in ipairs(tool and rows or {}) do
            row.craft.tools, row.craft.stations, row.craft.toolItems = { "Blacksmith Hammer" }, nil, { ["Blacksmith Hammer"] = { 5956 } }
        end
        local by, out = PlanRows(FM, env, rows, 3000)
        return { by["811"].char, by["811"].toolCost or 0, by["812"].toolCost or 0 }, Buyers(out)
    end
    local costs, buyers = Two(false)
    H.same({ costs[1], costs[2] + costs[3], buyers }, { "Bankalt", 3000, 1 }, "the station once: placed, it serves both")
    H.same((Two(true)), { "Bankalt", 18, 18 }, "a tool in your bags is not in Bankalt's: each buys one")
    H.same((Two(true, true)), { "Bankalt", 0, 18 }, "with Stock of all characters it is everyone's")
end)

H.test("stations in the plan: with none the plan buys one, a station entry for the sniper beside the materials (FRV-740)", function()
    local FM, env, held = SetupPicks()
    local pick = Shown(FM, env, false)
    H.eq(StepOf(pick, -1), "buy a Sewing Machine up to 4g 69s 0c and use it", "its step")
    H.eq(Plain(pick.steps[pick.buyStep]):find("Sewing") == nil, true, "the buy step names the materials alone")
    H.same(ToBuy(FM, pick), { 1, 46900, true }, "one to buy at its price")
    for _, b in ipairs(pick.buys) do H.eq(b.key ~= SEWING, true, "not among the materials its crafts use up") end
    H.eq(Has(pick.shopping, SEWING), true, "on the shopping list")
    H.eq(pick.mainKey, "900", "the main purchase: its material")
    -- held now (bought by hand, crafted, mailed): use it, nothing left to buy
    held[SEWING] = 1
    H.same(ToBuy(FM, pick), { 0, 46900, true }, "held since: none to buy")
    H.eq(FM.PickStationStep(pick), "use your Sewing Machine", "its step follows")
    H.same({ StationLine(pick) }, { "Sewing Machine, in your bags" }, "its line follows")
    held[SEWING] = nil
    -- a purchase on its way
    FM.SnipeInFlight = function(key) return key == SEWING and 1 or 0 end
    H.same({ ToBuy(FM, pick)[1], (StationLine(pick)) }, { 0, "Sewing Machine, bought" }, "on its way")
    FM.SnipeInFlight = nil
    -- bought for this plan, then neither yours nor placed by you
    local since = FM.BoughtSince
    FM.BoughtSince = function(key, ...) return key == SEWING and 1 or since and since(key, ...) or 0 end
    H.same(ToBuy(FM, pick), { 0, 46900, true }, "bought since the plan: none to buy")
    H.same({ StationLine(pick) }, { "Sewing Machine, used up, you have none now", ORANGE }, "bought and gone, nobody saw it placed")
    FM.BoughtSince = since
    -- a completed pick buys nothing more
    local done = FM.PickDone
    FM.PickDone = function() return true end
    H.eq(ToBuy(FM, pick)[1], 0, "completed: none to buy")
    FM.PickDone = done
end)

H.test("stations in the plan: a recipe without a station has the plan it had (FRV-740)", function()
    local FM, env = SetupPicks()
    local by = PlanRows(FM, env, { SewRow(FM, "811", 10000, false) }, 46900)
    local pick = by["811"]
    H.same({ pick.stations, pick.stationStep, pick.stationCost, pick.stationsMade }, {}, "no station")
    H.same({ #pick.steps, pick.buyStep, pick.makeStep }, { 3, 1, 2 }, "buy, make, list")
    for _, b in ipairs(FM.PickBuysLeft(pick)) do H.eq(b.station, nil, "no station to buy") end
    for _, r in ipairs(pick.reasons) do H.eq(r[1] ~= "t", true, "no Station line") end
    H.eq(FM.PickStationStep(pick), nil, "no step")
end)

H.test("stations in the plan: with its recipe learned the cheaper of crafting one and the AH (FRV-740)", function()
    local FM, env, held = SetupPicks()
    held[SEWING] = 1
    local free = Shown(FM, env, true, 46900, { OwnRecipe(2100) })
    held[SEWING] = nil
    -- 21s of materials against 4g 69s
    local pick = Shown(FM, env, true, 46900, { OwnRecipe(2100) })
    H.same({ pick.toolsToBuy, pick.stationsMade }, { {}, { "Sewing Machine" } }, "crafted, not bought")
    H.eq(StepOf(pick, -1), "craft a Sewing Machine (materials 21s 0c) and use it", "its step")
    H.same({ StationLine(pick) }, { "Sewing Machine, craft one (materials 21s 0c), one on the AH costs 4g 69s 0c", ORANGE }, "its line")
    Near(pick.expected, free.expected - 2100, "its materials out of Expected, once")
    Near(pick.invest, free.invest + 2100, "and in the gold it needs")
    H.eq(ToBuy(FM, pick), nil, "no station for the sniper")
    H.same({ Has(pick.shopping, THREAD), Has(pick.shopping, SEWING) }, { true, false }, "its materials on the shopping list")
    -- 5g of materials: the one on the AH
    pick = Shown(FM, env, true, 46900, { OwnRecipe(50000) })
    H.same({ pick.toolsToBuy, pick.stationsMade }, { { "Sewing Machine" } }, "bought")
    -- none on the AH: crafted
    pick = Shown(FM, env, true, false, { OwnRecipe(2100) })
    H.same({ StationLine(pick) }, { "Sewing Machine, craft one (materials 21s 0c)", ORANGE }, "none on the AH: crafted")
end)

H.test("stations in the plan: two picks share one crafted by its learned recipe, its price once (FRV-740)", function()
    local FM, env = SetupPicks()
    local a, b, _, least = FreeScores(FM, env)
    local price = math.floor(math.max(a, b)) + 100
    H.eq(a - price < least and a + b - price >= least, true, "neither pays for it alone, both do")
    FM.IsExcluded = function(key) return key == SEWING end
    local rows = { SewRow(FM, "811", 10000), SewRow(FM, "812", 10000), OwnRecipe(price) }
    rows[1].craft.stations[1].learned, rows[2].craft.stations[1].learned = true, true
    local by, out = PlanRows(FM, env, rows, false)
    local p1, p2 = by["811"], by["812"]
    H.eq(p1 ~= nil and p2 ~= nil, true, "both are picks")
    Near(p1.expected + p2.expected, a + b - price, "one station's materials out of both")
    H.eq(Buyers(out), 0, "none bought")
    H.same({ p1.onlyWith, p2.onlyWith }, { "Only do with Pick #" .. p2.rank .. ".", "Only do with Pick #" .. p1.rank .. "." },
        "each needs the other")
    local rider = p1.stationsMade and p2 or p1
    FM.trade = { picks = out.picks }
    local maker = rider == p1 and p2 or p1
    H.eq(Plain(FM.PickStationStep(rider)), "use the Sewing Machine of pick #" .. maker.rank, "the other uses it")
end)

H.test("stations in the plan: one you placed counts for 15 minutes, then the plan needs another (FRV-740)", function()
    local FM, env = SetupPicks()
    FM.CAMP_USE = { [SEWING_SPELL] = tonumber(SEWING) }
    local buys = Shown(FM, env, false)
    H.eq(FM.StationCast(17636), false, "another cast: no station")
    H.eq(FM.StationPlaced(SEWING), nil, "none placed")
    -- the client tells of the cast; a secret spell ID is passed over
    local secret = 1307392
    FM.CAMP_USE[secret] = tonumber(SEWING)
    local isSecret = FM.IsSecret
    FM.IsSecret = function(value) return value == secret end
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", secret)
    H.eq(FM.StationPlaced(SEWING), nil, "a secret spell ID: nothing read")
    FM.IsSecret = isSecret
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "party1", "cast-2", SEWING_SPELL)
    H.eq(FM.StationPlaced(SEWING), nil, "another player's cast: not yours")
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-3", SEWING_SPELL)
    H.eq(FM.StationPlaced(SEWING), FM.Now() + 900, "placed: it stands 15 minutes")
    -- the plan that was to buy one
    H.eq(ToBuy(FM, buys)[1], 0, "none to buy while it stands")
    H.eq(FM.PickStationStep(buys), "use the Sewing Machine you placed", "its step")
    -- a new plan
    local pick = Shown(FM, env, false)
    H.same({ pick.toolsToBuy, pick.stationCost }, { {} }, "nothing to pay")
    H.eq(StepOf(pick, -1), "use the Sewing Machine you placed", "the new plan's step")
    H.eq((StationLine(pick)):find("^Sewing Machine, placed, it stands until %d%d:%d%d$") ~= nil, true, "its line")
    H.eq(FM.CraftStations(pick.row and pick.row.craft or PickRow(Station("Sewing Machine", SEWING, false, 300)).craft)[1].have, true,
        "Craft counts it too")
    env.clock = env.clock + 901
    H.eq(FM.StationPlaced(SEWING), nil, "gone after 15 minutes")
    H.eq(ToBuy(FM, buys)[1], 1, "one to buy again")
end)

H.test("stations in the plan: a Shift+click sends the station to the sniper with the materials; a purchase accepts the pick (FRV-740)", function()
    local FM, env = LoadTable()
    local held = Stub(FM, env)
    FM.SnipeKind = function() return "commodity" end
    FM.GetSettings().tableTab = "picks"
    local station = { key = SEWING, name = "Sewing Machine", how = "buy", price = 46900 }
    local pick = { key = "811", kind = "craft", rank = 1, amount = 4, listUnits = 4, planAt = env.clock, stations = { station },
        buys = { { key = "900", top = 1000, ah = 4 } }, purchases = { { key = "900", top = 1000, ah = 4, vendor = 0 } }, steps = { "make 4" },
        makeStep = 1, reasons = {} }
    FM.trade = { picks = { pick }, pickAt = env.clock, crafts = {} }
    local function Sent()
        local sent = {}
        local list, _, _, status = FM.TableSnipeTargets(pick)
        for _, t in ipairs(list or {}) do sent[#sent + 1] = { t.key, t.price, t.units } end
        return sent, status
    end
    FM.TableUI.view.tab = "picks"
    H.same((Sent()), { { "900", 1000, 4 }, { SEWING, 46900, 1 } }, "the material and one Sewing Machine")
    -- its steps line and its tooltip say the same, now
    pick.steps, pick.buyStep, pick.stationStep, pick.makeStep = { "buy 4 Hide up to 10s", "(as planned)", "make 4" }, 1, 2, 3
    pick.reasons = { { "h", "Materials", "materials" }, { "t", 1 } }
    H.eq(H.Steps(FM, pick):match("  >  (Buy a .*)"), "Buy a Sewing Machine up to 4g 69s 0c and place it  >  Craft 4 item:811",
        "its step before the crafts")
    local tip = { lines = {} }
    env.GameTooltip = setmetatable(tip, { __index = function(_, key)
        if key == "AddLine" then return function(self, text) self.lines[#self.lines + 1] = Plain(text) end end
        return function() end
    end })
    FM.TableUI.ShowRowTooltip({ row = pick })
    H.eq(Has(tip.lines, "Station:  Sewing Machine, buy one on the AH up to 4g 69s 0c"), true, "its tooltip line: "
        .. table.concat(tip.lines, " / "))
    -- buying the station is a purchase of this pick: it accepts it (trade/PickState.lua)
    H.eq(FM.PickMark(SEWING)[pick], 1, "one left to buy for it")
    -- a pick that buys the station alone
    pick.buys, pick.purchases = {}, {}
    H.same((Sent()), { { SEWING, 46900, 1 } }, "the station alone")
    -- held since: nothing to send
    held[SEWING] = 1
    local list, status = Sent()
    H.same({ list, status }, { {}, "bought" }, "held: nothing to buy")
end)

H.test("stations in the plan: Craft, Learn and Level up name the station you have or can craft (FRV-740)", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "trade/sources/", "trade/Stations.lua", "ui/RowTips.lua" })
    FM.InitializeSavedData()
    local held, mail = Stub(FM, env)
    local function Lines(learned, skill)
        local lines = {}
        FM.TipStations({ AddLine = function(_, text) lines[#lines + 1] = Plain(text) end },
            { stations = { Station("Sewing Machine", SEWING, learned, skill or 300) } })
        return lines
    end
    H.same(Lines(false), { "Needs a Sewing Machine: you have none." }, "none: the red line, as before")
    H.same(Lines(true), { "Station:  Sewing Machine, you have none: craft one" }, "its recipe learned")
    FM.LatestRecord = function(key) return key == SEWING and { "r", "x" } or nil end
    FM.Dec = function() return 46900 end
    H.same(Lines(true), { "Station:  Sewing Machine, you have none: craft one or buy one on the AH (from 4g 69s 0c)" }, "and on the AH")
    mail[SEWING] = 1
    H.same(Lines(false), { "Station:  Sewing Machine, in your mailbox" }, "in your mail")
    held[SEWING] = 1
    H.same(Lines(true), { "Station:  Sewing Machine, in your bags" }, "in your bags")
    H.same(Lines(false, 297), { "Needs a Sewing Machine: you hold one. It needs Leatherworking 300 to be placed, you have 297." },
        "held, short of skill: the red line alone")
end)

H.test("stations in the plan: Snipe materials... has the station it buys, Add item to Picks... names each read-only (FRV-740)", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "trade/sources/", "trade/Stations.lua", "trade/AddPick.lua" })
    FM.InitializeSavedData()
    local held = Stub(FM, env)
    local pick = { key = "811", kind = "craft", mats = { ["900"] = { ah = 4, top = 1000 } },
        stations = { { key = SEWING, name = "Sewing Machine", how = "buy", price = 46900 } } }
    local preview = { pick = pick, row = { parts = { { key = "900", n = 1 } } } }
    local lines = FM.AddPickLines(preview)
    H.same({ #lines, lines[2].key, lines[2].station, Plain(lines[2].text), lines[2].color },
        { 2, SEWING, true, "buy one on the AH up to 4g 69s 0c", ORANGE }, "its line under the material")
    local needs = FM.SnipeNeeds(lines, function() return 0 end)
    H.same(needs.buys, { { key = "900", price = 1000, units = 4 }, { key = SEWING, price = 46900, units = 1 } }, "both for the sniper")
    H.eq(needs.gold, 50900, "the gold of both")
    held[SEWING] = 1
    lines = FM.AddPickLines(preview)
    H.same({ lines[2].ah, lines[2].text }, { 0, "in your bags" }, "held: nothing to buy")
    H.eq(#FM.SnipeNeeds(lines, function() return 0 end).buys, 1, "the material alone")
end)

-- A bought station is used up with its 15 minutes: an accepted pick with crafts left buys another, and nothing counts the
-- old one any more (review round 1 of PR 293)
H.test("stations in the plan: one bought, placed and over is to buy again for an accepted pick with crafts left (FRV-740)", function()
    local FM, env = SetupPicks()
    FM.CAMP_USE = { [SEWING_SPELL] = tonumber(SEWING) }
    local log = {} -- the purchases of Sewing Machines
    FM.BoughtSince = function(key, t)
        local n = 0
        for _, at in ipairs(key == SEWING and log or {}) do if at >= t then n = n + 1 end end
        return n
    end
    local pick = Shown(FM, env, false)
    pick.planAt = env.clock
    local function Need()
        FM.FrozenNeeds({ pick })
        return pick.frozenNeed
    end
    local function Tools() return FM.PickBrings(pick, pick.tools) end
    local full = Need()
    H.eq(full, pick.invest, "nothing bought yet: its whole Invest")
    H.same(Tools(), { "Sewing Machine" }, "the one it is to buy serves the picks after it")
    -- bought, on its way to the mailbox: its gold is spent
    env.clock = env.clock + 60
    log[1] = env.clock
    H.eq(Need(), full - 46900, "bought: its price is needed no more")
    -- placed: still the one it bought
    env.clock = env.clock + 60
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", SEWING_SPELL)
    H.same({ ToBuy(FM, pick)[1], Need(), Tools() }, { 0, full - 46900, { "Sewing Machine" } }, "standing: none to buy, others use it")
    -- its 15 minutes are over
    env.clock = env.clock + 901
    H.eq(ToBuy(FM, pick)[1], 1, "over: another one to buy")
    H.eq(Plain(FM.PickStationStep(pick)), "buy a Sewing Machine up to 4g 69s 0c and use it", "its step")
    H.eq(Need(), full, "its gold is needed again")
    H.same(Tools(), { "Sewing Machine" }, "the picks after it use the one it buys")
    for _, b in ipairs(FM.PickBuysLeft(pick, true)) do
        if b.key == SEWING then H.eq(b.ah, 1, "by the purchase log too: a click on it is this pick's") end
    end
    -- the second one
    log[2] = env.clock
    H.same({ ToBuy(FM, pick)[1], Need() }, { 0, full - 46900 }, "bought again")
    -- saved per character: a /reload forgets neither
    H.eq(FM.R().stationPlaced[FM.PlayerName()][SEWING], env.clock - 901, "when it was placed")
end)

H.test("stations in the plan: a station an accepted pick had and used up serves no other pick (FRV-740)", function()
    local FM, env, held = SetupPicks()
    local known = true
    FM.StockKnown = function() return known end
    local station = { key = SEWING, name = "Sewing Machine", how = "held" }
    local pick = { key = "811", kind = "craft", stations = { station } }
    held[SEWING] = 1
    H.same(FM.PickBrings(pick, { "Sewing Machine", "Anvil" }), { "Sewing Machine", "Anvil" }, "in your bags")
    held[SEWING] = nil
    H.same(FM.PickBrings(pick, { "Sewing Machine", "Anvil" }), { "Anvil" }, "used up: the other tools stay")
    known = false
    H.same(FM.PickBrings(pick, { "Sewing Machine" }), { "Sewing Machine" }, "bags not read yet: as it was")
    known = true
    station.how = "none"
    H.same(FM.PickBrings(pick, { "Sewing Machine" }), {}, "none to be had: it brings none")
    -- one that another pick was to get
    station.how, station.from, station.price = "ride", "812", 46900
    local its = { key = SEWING, name = "Sewing Machine", how = "buy", price = 46900 }
    local other = { key = "812", rank = 1, stations = { its } }
    pick.rank = 2
    FM.trade = { picks = { other, pick } }
    H.eq(Plain(FM.PickStationStep(pick)), "use the Sewing Machine of pick #1", "the other pick gets it")
    local done = FM.PickDone
    FM.PickDone = function(p) return p == other end
    H.eq(Plain(FM.PickStationStep(pick)), "use a Sewing Machine", "completed: no more")
    H.eq((select(3, FM.PickStationText(pick, station))), "you have none now, and no pick of the plan gets one", "its line")
    FM.PickDone = done
    -- out of scope in a later plan (it has a number there too): nobody buys it one
    other.extra = true
    H.eq(Plain(FM.PickStationStep(pick)), "use a Sewing Machine", "out of scope: no more")
    pick.extra = true
    H.eq(Plain(FM.PickStationStep(pick)), "use the Sewing Machine of pick #1", "both out of scope, a group: the other one's")
    other.extra, pick.extra = nil, nil
    other.hiddenNow = true
    H.eq(Plain(FM.PickStationStep(pick)), "use a Sewing Machine", "hidden: no more")
    other.hiddenNow = nil
    -- still in the plan, but it gets none itself any more (review round 3 of PR 293)
    local USE, NONE = "use the Sewing Machine of pick #1", "use a Sewing Machine"
    for how, step in pairs({ buy = USE, craft = USE, blueprint = USE, make = USE, none = NONE, short = NONE, held = NONE, placed = NONE,
        ride = NONE }) do
        its.how = how
        H.eq(Plain(FM.PickStationStep(pick)), step, "the other pick's own: " .. how)
    end
    its.how, its.from = "ride", "811"
    H.eq(Plain(FM.PickStationStep(pick)), NONE, "each was to use the other's: nobody gets one")
    its.how, its.from = "buy", nil
    local since = FM.BoughtSince
    other.planAt = env.clock
    FM.BoughtSince = function(key) return key == SEWING and 1 or 0 end
    H.eq(Plain(FM.PickStationStep(pick)), NONE, "bought, and neither yours nor standing: gone")
    FM.SnipeInFlight = function(key) return key == SEWING and 1 or 0 end
    H.eq(Plain(FM.PickStationStep(pick)), USE, "bought and on its way")
    FM.BoughtSince, FM.SnipeInFlight, other.planAt = since, nil, nil
    other.stations, other.kind = nil, "stock"
    H.eq(Plain(FM.PickStationStep(pick)), NONE, "a Stock pick: it only lists what you hold")
    other.toolsToBuy = { "Sewing Machine" }
    H.eq(Plain(FM.PickStationStep(pick)), USE, "frozen before 1.203: the tools its plan buys")
    other.toolsToBuy = nil
    -- another pick of the plan gets one now: that one is named, one of another character not
    local third = { key = "813", rank = 3, stations = { { key = SEWING, name = "Sewing Machine", how = "craft", price = 2100 } } }
    FM.trade.picks = { other, pick, third }
    H.eq(Plain(FM.PickStationStep(pick)), "use the Sewing Machine of pick #3", "the pick that crafts one now")
    H.eq(Plain((select(3, FM.PickStationText(pick, station)))), "pick #3 gets one", "its line, without the price of the other pick's")
    H.eq(Plain(FM.PickStationStep(pick, true)), USE, "as its plan saw it: the pick it named")
    third.char = "Alt"
    H.eq(Plain(FM.PickStationStep(pick)), NONE, "one that Alt crafts stands where Alt is")
    FM.trade.picks = { pick }
    H.eq(Plain(FM.PickStationStep(pick)), "use a Sewing Machine", "out of the plan: no more")
    H.same(FM.PickBrings(pick, { "Sewing Machine" }), {}, "it brings none")
end)

H.test("stations in the plan: the gold of one an accepted pick crafts is needed until it has it (FRV-740)", function()
    local FM, env, held = SetupPicks()
    local pick = Shown(FM, env, true, 46900, { OwnRecipe(2100) })
    H.same(pick.stationsMade, { "Sewing Machine" }, "it crafts one")
    FM.FrozenNeeds({ pick })
    H.eq(pick.frozenNeed, pick.invest, "to craft: its whole Invest")
    held[SEWING] = 1
    FM.FrozenNeeds({ pick })
    H.eq(pick.frozenNeed, pick.invest - 2100, "crafted: without its materials")
    H.eq(FM.StationsPaid(pick, env.clock), 2100, "as of now")
    FM.CraftedSince = function(key) return key == SEWING and 1 or 0 end
    H.eq(FM.StationsPaid(pick, env.clock - 60), 0, "as of a moment before it was crafted: to pay")
end)

-- One station serves every pick that needs it: a click on a second pick sends no second one (review round 1 of PR 293)
H.test("stations in the plan: a Shift+click on two picks that need the same station sends one (FRV-740)", function()
    local FM, env = LoadTable()
    Stub(FM, env)
    FM.SnipeKind = function() return "commodity" end
    FM.GetSettings().tableTab = "picks"
    FM.TableUI.view.tab = "picks"
    local function Pick(key, rank, mats)
        return { key = key, kind = "craft", rank = rank, extra = not rank or nil, amount = 4, listUnits = 4, planAt = env.clock, makeStep = 1,
            stations = { { key = SEWING, name = "Sewing Machine", how = "buy", price = 46900 } }, steps = { "make 4" }, reasons = {},
            buys = mats and { { key = "900", top = 1000, ah = 4 } } or {}, purchases = mats and { { key = "900", top = 1000, ah = 4, vendor = 0 } } or {} }
    end
    local first, second, alone = Pick("811", 1, true), Pick("812", nil, true), Pick("813", nil, false)
    FM.trade = { picks = { first, second, alone }, pickAt = env.clock, crafts = {} }
    -- the sniper's list: the station's entry
    local entry, traces
    FM.IsSniped = function(key) return key == SEWING and entry ~= nil end
    FM.SnipeSaved = function(key) return key == SEWING and entry or nil end
    FM.SnipeTrace = function(key) return key == SEWING and traces or nil end
    local function Sent(pick)
        local sent = {}
        local list, _, _, status = FM.TableSnipeTargets(pick)
        for _, t in ipairs(list or {}) do sent[#sent + 1] = { t.key, t.units } end
        return sent, status
    end
    local both, mats = { { "900", 4 }, { SEWING, 1 } }, { { "900", 4 } }
    H.same((Sent(second)), both, "nothing sniped: the material and the station")
    -- the first pick's click sent one
    entry, traces = { n = 1, got = 0, p = 46900 }, { { pick = "811", left = 1, at = env.clock, mine = true, sent = 1 } }
    H.same((Sent(second)), mats, "the sniper buys one for the first pick: the second one's material alone")
    H.same({ Sent(alone) }, { {}, "shared" }, "nothing else to send: the click says why")
    local again = FM.TableSnipeTargets(first)
    H.same({ again[2].key, again[2].add, again[2].traced }, { SEWING, 0, true }, "the first pick again: nothing to add")
    -- one of your own number
    entry, traces = { n = 2, got = 1, p = 46900 }, nil
    H.same((Sent(second)), mats, "one you sent yourself is enough too")
    -- all it was to buy is bought, or it was sent for a pick of another character
    entry = { n = 1, got = 1, p = 46900 }
    H.same((Sent(second)), both, "the sniper has none left to buy: one to send")
    entry, traces = { n = 1, got = 0, p = 46900 }, { { pick = "811", left = 1, at = env.clock, mine = false, char = "Alt", sent = 1 } }
    H.same((Sent(second)), both, "one for another character is not yours")
    -- the one it bought for the first pick is used up and the pick needs another: a click on it adds one
    entry, traces = { n = 1, got = 1, p = 46900 }, { { pick = "811", left = 0, at = env.clock, mine = true, sent = 1 } }
    again = FM.TableSnipeTargets(first)
    H.same({ again[2].key, again[2].units, again[2].add }, { SEWING, 1, 1 }, "to buy again: one more")
    entry, traces = { n = 1, got = 0, p = 46900 }, { { pick = "811", left = 1, at = env.clock, mine = true, sent = 1 } }
    H.same({ FM.StationSniped(SEWING) }, { true, false }, "still to buy")
    -- the entry paused: another one would be two once it is resumed, so none is sent, and the click says it is paused
    entry.paused = true
    local list, _, trace = FM.TableSnipeTargets(second)
    H.same({ #list, trace.shared }, { 1, { { key = SEWING, paused = true } } }, "paused: the material, the chat line names the station")
    H.same({ select(4, FM.TableSnipeTargets(alone)) }, { "shared", true }, "nothing else to send: paused")
    -- an entry that waits for its max units buys none: the click sends one (and so gives it its number)
    entry, traces = { got = 0, p = 46900 }, nil
    FM.SnipeNeedsUnits = function(key) return key == SEWING end
    H.same((Sent(second)), both, "without max units: the station too")
    FM.SnipeNeedsUnits = function() return false end
    H.same((Sent(second)), mats, "max units not needed: it buys as many as it finds")
end)

H.test("stations in the plan: the chat line of a click names the station it left out (FRV-740)", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/sources/",
        "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/picks/", "scan/SniperQuote.lua", "scan/sniper/" })
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    FM.InitializeSavedData()
    Stub(FM, env)
    FM.SnipeKind = function() return "commodity" end
    FM.R().names[SEWING], FM.R().names["900"] = "Sewing Machine", "Hide"
    local function Click(paused)
        FM.SnipeFromPlan("Leggings", { { key = "900", price = 1000, units = 4 } }, "900", "add",
            { pick = "812", at = env.clock, shared = { { key = SEWING, paused = paused } } })
        return Plain(env.printed[#env.printed])
    end
    local line = Click(false)
    H.eq(line:find("; Sewing Machine not added: the sniper already buys one", 1, true) ~= nil, true, line)
    line = Click(true)
    H.eq(line:find("; Sewing Machine not added: in the sniper already, paused", 1, true) ~= nil, true, line)
end)

H.test("stations in the plan: Change amount on an accepted pick knows which pick gets its station (FRV-740)", function()
    local FM, env = SetupPicks()
    local rows = { SewRow(FM, "811", 10000), SewRow(FM, "812", 16000) }
    local by, out = PlanRows(FM, env, rows, 10000)
    FM.trade, out.pickAt = out, env.clock
    local buyer = #by["811"].toolsToBuy > 0 and by["811"] or by["812"]
    local rider = buyer == by["811"] and by["812"] or by["811"]
    H.same({ FM.FreezePick(rider.key) }, { true }, "the one that uses the other's station is accepted")
    local ctx = { view = View(10000, { ["811"] = 10000, ["812"] = 16000 }), sources = { profs = { { short = "lw", skill = 300 } } },
        now = env.clock, nowMinutes = NOW_MINUTES, frozen = FM.KeptFrozenPicks() }
    local old = { key = rider.key, from = "craft", since = rider.since }
    local pick, why = FM.RemakeFrozen(out, ctx, old, 0, 2)
    H.eq(pick and pick.stations[1].from, buyer.key, "the pick that buys it; " .. tostring(why))
    H.eq(pick and Plain(FM.PickStationStep(pick)), "use the Sewing Machine of pick #" .. buyer.rank, "its step")
end)

H.test("stations in the plan: Snipe materials... sends no second station while the sniper buys one (FRV-740)", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "trade/sources/", "trade/Stations.lua", "trade/AddPick.lua" })
    FM.InitializeSavedData()
    Stub(FM, env)
    FM.IsSniped = function(key) return key == SEWING end
    FM.SnipeSaved = function(key) return key == SEWING and { n = 1, got = 0 } or nil end
    local pick = { key = "811", kind = "craft", mats = { ["900"] = { ah = 4, top = 1000 } },
        stations = { { key = SEWING, name = "Sewing Machine", how = "buy", price = 46900 } } }
    local none = function() return 0 end
    local needs = FM.SnipeNeeds(FM.AddPickLines({ pick = pick, row = { parts = { { key = "900", n = 1 } } } }), none)
    H.same(needs.buys, { { key = "900", price = 1000, units = 4 } }, "the material alone")
    H.same({ needs.gold, needs.list[2].sniped, needs.list[2].missing }, { 4000, true, 0 }, "its gold, and the station's line")
    needs = FM.SnipeNeeds(FM.AddPickLines({ pick = { key = "811", kind = "craft", stations = pick.stations }, row = {} }), none)
    H.same({ FM.SnipeCheck(needs) }, { false, "nothing left to buy: the sniper already buys the crafting station it needs, "
        .. "one is enough" }, "nothing else")
    -- paused in the sniper: still none sent, and it says so
    FM.SnipeSaved = function(key) return key == SEWING and { n = 1, got = 0, paused = true } or nil end
    needs = FM.SnipeNeeds(FM.AddPickLines({ pick = { key = "811", kind = "craft", stations = pick.stations }, row = {} }), none)
    H.same({ needs.list[1].paused, FM.SnipeCheck(needs) }, { true, false, "nothing left to buy: the sniper has the crafting station it "
        .. "needs, paused: resume it there" }, "paused")
    -- waiting for its max units it buys none: one is sent
    FM.SnipeNeedsUnits = function(key) return key == SEWING end
    needs = FM.SnipeNeeds(FM.AddPickLines({ pick = pick, row = { parts = { { key = "900", n = 1 } } } }), none)
    H.eq(#needs.buys, 2, "without max units: the station too")
end)

H.test("stations in the plan: a new plan beside an accepted pick whose station is used up gets one, not none (FRV-740)", function()
    local FM, env = SetupPicks()
    FM.CAMP_USE = { [SEWING_SPELL] = tonumber(SEWING) }
    FM.StockKnown = function() return true end
    local log = {}
    FM.BoughtSince = function(key, t)
        local n = 0
        for _, at in ipairs(key == SEWING and log or {}) do if at >= t then n = n + 1 end end
        return n
    end
    local rows = { SewRow(FM, "811", 10000), SewRow(FM, "812", 16000) }
    local _, out = PlanRows(FM, env, { rows[1] }, 10000)
    FM.trade, out.pickAt = out, env.clock
    H.eq(out.picks[1] and out.picks[1].toolsToBuy[1], "Sewing Machine", "the first plan buys one")
    H.same({ FM.FreezePick("811") }, { true }, "accepted")
    local function Next()
        local ctx = { view = View(10000, { ["811"] = 10000, ["812"] = 16000 }), sources = { profs = { { short = "lw", skill = 300 } } },
            now = env.clock, nowMinutes = NOW_MINUTES, frozen = FM.KeptFrozenPicks() }
        local new = { crafts = rows }
        FM.ComputePicks(new, ctx, function() end)
        env.FlushTimers()
        local by = {}
        for _, p in ipairs(new.picks) do by[p.key] = p end
        FM.trade, new.pickAt = new, env.clock
        return by["811"], by["812"]
    end
    local function Lines(a, b) return { Plain(FM.PickStationStep(a)), Plain(FM.PickStationStep(b)) } end
    local a, b = Next()
    H.same(Lines(a, b), { "buy a Sewing Machine up to 1g 0s 0c and use it", "use the Sewing Machine of pick #" .. a.rank }, "to buy: one for both")
    local need = a.frozenNeed
    -- bought, placed, its 15 minutes and the cooldown over (FRV-952), crafts left: one of the two buys the next one
    env.clock = env.clock + 60
    log[1] = env.clock
    env.clock = env.clock + 1
    a = Next()
    H.eq(a.frozenNeed, need - 10000, "bought: the new plan has its gold")
    env.clock = env.clock + 60
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", SEWING_SPELL)
    env.clock = env.clock + 3601
    a, b = Next()
    H.same(Lines(a, b), { "buy a Sewing Machine up to 1g 0s 0c and use it", "use the Sewing Machine of pick #" .. a.rank }, "over: to buy again")
    H.eq(a.frozenNeed, need, "with its gold")
    -- one bought again that nobody saw placed (used while the AddOn was off): the new pick buys its own
    log[2] = env.clock
    env.clock = env.clock + 1
    a, b = Next()
    H.same(Lines(a, b), { "use a Sewing Machine", "buy a Sewing Machine up to 1g 0s 0c and use it" }, "gone: the new pick gets its own")
end)

-- Review round 3 of PR 293: the pick that bought the station stays in the plan, but only lists the units it holds
H.test("stations in the plan: an accepted pick names no pick that gets no station any more (FRV-740)", function()
    local FM, env, held = SetupPicks()
    FM.StockKnown = function() return true end
    local rows = { SewRow(FM, "811", 10000), SewRow(FM, "812", 16000) }
    local by, out = PlanRows(FM, env, rows, 10000)
    FM.trade, out.pickAt = out, env.clock
    local buyer = #by["811"].toolsToBuy > 0 and by["811"] or by["812"]
    local rider = buyer == by["811"] and by["812"] or by["811"]
    H.eq(Plain(FM.PickStationStep(rider)), "use the Sewing Machine of pick #" .. buyer.rank, "one plan: the other pick's")
    H.same({ FM.FreezePick(rider.key) }, { true }, "accepted")
    local function Next(price)
        local new = { crafts = rows }
        FM.ComputePicks(new, { view = View(price, { ["811"] = 10000, ["812"] = 16000 }), sources = { profs = { { short = "lw", skill = 300 } } },
            now = env.clock, nowMinutes = NOW_MINUTES, frozen = FM.KeptFrozenPicks() }, function() end)
        env.FlushTimers()
        FM.trade, new.pickAt = new, env.clock
        local picks = {}
        for _, p in ipairs(new.picks) do picks[p.key] = p end
        return picks[rider.key], picks[buyer.key]
    end
    held[buyer.key] = 10
    local mine, other = Next(false)
    H.same({ other and other.kind, other and other.extra }, { "stock" }, "no station on the AH: the other pick lists the 10 you hold")
    H.eq(Plain(FM.PickStationStep(mine)), "use a Sewing Machine", "nobody gets one: its step names no pick")
    H.same({ StationLine(mine) }, { "Sewing Machine, you have none now, and no pick of the plan gets one", ORANGE }, "its line says so")
    held[buyer.key] = nil
    mine, other = Next(10000)
    H.eq(Plain(FM.PickStationStep(mine)), "use the Sewing Machine of pick #" .. other.rank, "one on the AH again: the other pick buys it")
end)

-- FRV-779: "Only do with Pick #..." and the shared price follow the pick that gets the station now, as its step does
H.test("stations in the plan: Only do with and the shared price of an accepted pick follow who gets its station now (FRV-779)", function()
    local FM = LoadTable()
    local WITH = "Only do with Pick #"
    local mine = { key = SEWING, name = "Sewing Machine", how = "ride", from = "812", price = 46900, shared = 2 }
    local its = { key = SEWING, name = "Sewing Machine", how = "buy", price = 46900, shared = 2 }
    local other = { key = "812", rank = 1, stations = { its }, stationWith = { "811" }, steps = {} }
    local pick = { key = "811", rank = 2, frozen = true, stations = { mine }, stationWith = { "812" }, steps = { "make 4" } }
    local third = { key = "813", rank = 3, steps = {}, stations = { { key = SEWING, name = "Sewing Machine", how = "craft", price = 2100 } } }
    local function Shows(...)
        FM.trade = { picks = { ... } }
        FM.PicksOnlyWith(FM.trade.picks)
        return { Plain(FM.PickStepsText(pick)), Plain((select(3, FM.PickStationText(pick, mine)))) }
    end
    local SHARED = "pick #1 gets one (4g 69s 0c), its price shared by the 2 picks that need it"
    H.same(Shows(other, pick), { "Frozen: " .. WITH .. "1. Next: make 4", SHARED }, "as planned")
    H.eq(FM.PickOnlyWith(other), WITH .. "2.", "the pick that buys it: as its plan has it")
    -- pick #1 only lists the units you hold now
    other.kind, other.stations = "stock", nil
    H.same(Shows(other, pick), { "Frozen: Next: make 4", "you have none now, and no pick of the plan gets one" }, "nobody gets one")
    H.same(Shows(other, pick, third), { "Frozen: " .. WITH .. "3. Next: make 4", "pick #3 gets one" }, "pick #3 gets it now: that one alone")
    H.same(Shows(third, pick), { "Frozen: " .. WITH .. "3. Next: make 4", "pick #3 gets one" }, "the pick it named left the plan")
    -- a group of three: the picks its plan named while one of them still gets the station, else as above
    pick.stationWith, mine.shared = { "812", "813" }, 3
    third.stations[1].how, third.stations[1].from = "ride", "812"
    H.eq(Shows(other, pick, third)[1], "Frozen: Next: make 4", "three: nobody gets one")
    third.stations[1].how, third.stations[1].from = "buy", nil
    H.same(Shows(other, pick, third), { "Frozen: " .. WITH .. "3. Next: make 4", "pick #3 gets one" }, "three: pick #3 alone")
    other.kind, other.stations = nil, { its }
    H.eq(Shows(other, pick, third)[1], "Frozen: Only do with Picks #1 and #3. Next: make 4", "three: as planned")
    -- without a plan shown nothing is known of the others
    FM.trade = nil
    H.eq(FM.PickOnlyWith(pick), "Only do with Picks #1 and #3.", "no plan shown: as it was")
end)

H.test("stations in the plan: of a pair that pays off only together the accepted one names no pick once the other only lists units (FRV-779)", function()
    local FM, env, held = SetupPicks()
    FM.StockKnown = function() return true end
    local a, b, _, least = FreeScores(FM, env)
    local price = math.floor(math.max(a, b)) + 100
    H.eq(a + b - price >= least, true, "together they pay")
    local rows = { SewRow(FM, "811", 10000), SewRow(FM, "812", 10000) }
    local by, out = PlanRows(FM, env, rows, price)
    FM.trade, out.pickAt = out, env.clock
    local buyer = #by["811"].toolsToBuy > 0 and by["811"] or by["812"]
    local rider = buyer == by["811"] and by["812"] or by["811"]
    H.eq(FM.PickOnlyWith(rider), "Only do with Pick #" .. buyer.rank .. ".", "one plan: with the other")
    H.eq((StationLine(rider)):find("its price shared by the 2 picks that need it", 1, true) ~= nil, true, "and its shared price")
    H.same({ FM.FreezePick(rider.key) }, { true }, "accepted")
    held[buyer.key] = 10
    local new = { crafts = rows }
    FM.ComputePicks(new, { view = View(false, { ["811"] = 10000, ["812"] = 10000 }), sources = { profs = { { short = "lw", skill = 300 } } },
        now = env.clock, nowMinutes = NOW_MINUTES, frozen = FM.KeptFrozenPicks() }, function() end)
    env.FlushTimers()
    FM.trade, new.pickAt = new, env.clock
    local picks = {}
    for _, p in ipairs(new.picks) do picks[p.key] = p end
    local mine, other = picks[rider.key], picks[buyer.key]
    H.eq(other and other.kind, "stock", "the other pick lists the 10 you hold")
    H.eq(mine and mine.onlyWith, "Only do with Pick #" .. other.rank .. ".", "it is still in the plan")
    H.eq(FM.PickOnlyWith(mine), nil, "but gets no station: not named")
end)

---------------------------------------------------------------- the materials of a station the pick crafts (FRV-1064)

local LEATHER, FINE, WOOD = "2319", "2321", "4470" -- 5 from the AH, 3 and 2 from a vendor

-- The learned recipe of the Sewing Machine as on the ticket's screenshot: 5 Medium Leather at 1s 50c, 3 Fine Thread at 1s and
-- 2 Simple Wood at 50c: 11s 50c. leather: the item its 5 are of
local function MatsRow(leather)
    local row = OwnRecipe(1150)
    row.parts = { { key = leather or LEATHER, n = 5, unit = 150, src = "ah" },
        { key = FINE, n = 3, unit = 100, src = "vendor", vendorUnit = 100 }, { key = WOOD, n = 2, unit = 50, src = "vendor", vendorUnit = 50 } }
    return row
end

-- Your units by item as a test changes them: the links of the plan shown are read again, as after a change of the bags
local function Bags(FM, held)
    return setmetatable({}, { __index = held, __newindex = function(_, key, n)
        held[key] = n
        FM.LinksStale()
    end })
end

-- The plan's pick of 811 whose station the learned recipe crafts, the pass's output and your units by item. o.row: the
-- station's row, o.price: one at the AH, o.ladder: Medium Leather's, o.crafts: more rows
local function MatsPlan(o)
    o = o or {}
    local FM, env, held = SetupPicks()
    FM.StockKnown = function() return true end
    for key, name in pairs({ [LEATHER] = "Medium Leather", [FINE] = "Fine Thread", [WOOD] = "Simple Wood", ["900"] = "Hide" }) do
        FM.R().names[key] = name
    end
    for key, n in pairs(o.held or {}) do held[key] = n end
    FM.IsExcluded = function(key) return key == SEWING end
    local out = { crafts = { PickRow(Station("Sewing Machine", SEWING, true, 300)), o.row or MatsRow() } }
    for _, row in ipairs(o.crafts or {}) do out.crafts[#out.crafts + 1] = row end
    local price = o.price
    if price == nil then price = 46900 end
    local view = View(price)
    FM.ComputePicks(out, { view = { Get = function(key)
        if key == LEATHER then return { ladder = o.ladder or { { 150, 1000 } }, qty = 1000, own = 0 } end
        return view.Get(key)
    end }, sources = { profs = { { short = "lw", skill = 300 } } }, now = env.clock, nowMinutes = NOW_MINUTES }, function() end)
    env.FlushTimers()
    FM.trade, out.pickAt = out, env.clock
    for _, pick in ipairs(out.picks or {}) do
        if pick.key == "811" then return FM, env, Bags(FM, held), pick, out end
    end
    return FM, env, held, nil, out
end

-- What a pick still buys for its station: { { item, units, up to }, ... }
local function MatsLeft(FM, pick)
    local list = {}
    for _, b in ipairs(FM.PickBuysLeft(pick)) do
        if b.mat then list[#list + 1] = { b.key, b.ah, b.top } end
    end
    return list
end

-- The lines of a pick's station materials in its tooltip: { { name, color and text }, ... }
local function Lines(FM, pick)
    local lines = FM.StationMatLines(pick, pick.stations[1])
    for _, l in ipairs(lines) do l[2] = l[2]:sub(1, 10) .. Plain(l[2]) end
    return lines
end

local function Step(FM, pick) return Plain(FM.PickStationStep(pick)) end

H.test("station materials: those missing are the pick's to buy, vendor ones named, the crafts' own never taken (FRV-1064)", function()
    local FM, _, held, pick = MatsPlan()
    H.same(pick.stationsMade, { "Sewing Machine" }, "it crafts one")
    H.same(MatsLeft(FM, pick), { { LEATHER, 5, 150 } }, "none held: 5 Medium Leather")
    H.eq(Step(FM, pick), "buy 5 Medium Leather for the Sewing Machine (from a vendor: 3 Fine Thread, 2 Simple Wood)  >  "
        .. "craft a Sewing Machine and use it", "the step says so first")
    H.eq(StepOf(pick, -1), "craft a Sewing Machine (materials 11s 50c) and use it", "the step as planned")
    H.eq(FM.StationVendorText(pick), "; from a vendor: 3 Fine Thread, 2 Simple Wood", "for the chat line")
    H.same(Lines(FM, pick), {
        { "  Medium Leather", ORANGE .. "5 at the AH up to 1s 50c, 5 to buy" },
        { "  Fine Thread", ORANGE .. "3 from a vendor, 1s 0c each, 3 to buy" },
        { "  Simple Wood", ORANGE .. "2 from a vendor, 50c each, 2 to buy" } }, "its tooltip lines")
    H.same({ Has(pick.shopping, LEATHER), Has(pick.shopping, FINE) }, { true, false }, "the shopping list")
    held[LEATHER], held[FINE] = 2, 3
    H.same(MatsLeft(FM, pick), { { LEATHER, 3, 150 } }, "2 held: 3")
    H.eq(Step(FM, pick), "buy 3 Medium Leather for the Sewing Machine (from a vendor: 2 Simple Wood)  >  craft a Sewing Machine and "
        .. "use it", "the rest")
    H.eq(Lines(FM, pick)[1][2], ORANGE .. "5 at the AH up to 1s 50c, you have 2, 3 to buy", "its line")
    held[LEATHER] = 5
    H.same(MatsLeft(FM, pick), {}, "5 held: none")
    H.eq(Step(FM, pick), "buy 2 Simple Wood from a vendor for the Sewing Machine  >  craft a Sewing Machine and use it", "the vendor alone")
    held[WOOD] = 2
    H.eq(Step(FM, pick), "craft a Sewing Machine and use it", "all there")
    H.eq(FM.StationVendorText(pick), "", "nothing for the vendor")
    -- one that the crafts use too: the units are the crafts' first, and it is bought once, with the sum
    FM, _, held, pick = MatsPlan({ row = MatsRow("900") })
    local crafts = pick.buys[1].ah
    local need, planned = FM.PickBuysOf(pick, "900")
    H.same({ need, planned, FM.PickBuyKeys(pick) }, { crafts + 5, crafts + 5, { "900" } }, "one entry with the sum")
    held["900"] = nil
    -- held at the plan: its crafts take them, the station's are still to buy
    FM, _, held, pick = MatsPlan({ row = MatsRow("900"), held = { ["900"] = 3 } })
    H.eq(FM.PickNeeds(pick, "900"), 3, "the plan's crafts use the 3")
    H.eq(MatsLeft(FM, pick)[1][2], 5, "so the station's 5 are to buy")
    held["900"] = 5
    H.eq(MatsLeft(FM, pick)[1][2], 3, "2 more held: 3")
end)

H.test("station materials: their price is the AH's for the units, together never over one at the AH (FRV-1064)", function()
    local FM, _, _, pick = MatsPlan({ ladder = { { 150, 2 }, { 180, 100 } } })
    H.same(MatsLeft(FM, pick), { { LEATHER, 5, 180 } }, "5 of them cost up to 1s 80c")
    -- one at the AH for 13s: less 4s at the vendor 9s are left for 5
    FM, _, _, pick = MatsPlan({ ladder = { { 150, 2 }, { 180, 1 }, { 400, 100 } }, price = 1300 })
    H.same(pick.stationsMade, { "Sewing Machine" }, "still crafted")
    H.same(MatsLeft(FM, pick), { { LEATHER, 5, 180 } }, "1s 80c each")
    local target = { key = LEATHER, price = 180, units = 5, cap = 180 }
    FM.SnipeThrRule = function() return { pct = 10, amount = 0, logic = "either" } end
    FM.SnipeThrTargets({ target }, "picks", nil)
    H.eq(target.price, 180, "no price threshold raises it over that")
end)

H.test("station materials: none for a station you hold, have in the mail or placed, nor for a completed pick (FRV-1064)", function()
    local FM, env, held, pick = MatsPlan()
    FM.CAMP_USE = { [SEWING_SPELL] = tonumber(SEWING) }
    held[SEWING] = 1
    H.same({ MatsLeft(FM, pick), Step(FM, pick), FM.StationVendorText(pick) }, { {}, "use your Sewing Machine", "" }, "in your bags")
    held[SEWING] = nil
    local mail = FM.InMail
    FM.InMail = function(key) if key == SEWING then return 1, 1, 1 end return mail(key) end
    H.same(MatsLeft(FM, pick), {}, "in your mail")
    FM.InMail = mail
    local followed = 0
    FM.SnipeFollowStock = function() followed = followed + 1 end
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", SEWING_SPELL)
    H.same({ MatsLeft(FM, pick), followed }, { {}, 1 }, "placed: none, and the sniper is told at once")
    env.clock = env.clock + 901
    H.same(MatsLeft(FM, pick), { { LEATHER, 5, 150 } }, "used up with crafts left: again")
    FM.PickDone = function() return true end
    H.same(MatsLeft(FM, pick), {}, "completed: none")
end)

H.test("station materials: a pick frozen before they were saved reads them from the recipe (FRV-1064)", function()
    local FM, _, held, pick = MatsPlan()
    H.eq(FM.FreezePick("811"), true, "frozen")
    pick = FM.FrozenPickEntry("811").pick
    H.same(MatsLeft(FM, pick), { { LEATHER, 5, 150 } }, "frozen with them")
    pick.stations[1].parts = nil
    H.same(MatsLeft(FM, pick), { { LEATHER, 5, 150 } }, "without: from the station's row")
    H.eq(pick.stations[1].parts, nil, "the saved pick stays as it is")
    H.eq(Has(FM.StationKeys(pick.stations[1], false, pick), LEATHER), true, "a change of its units in your bags is noticed too")
    -- no row of it in the crafts shown: the recipe's reagents
    local crafts = FM.trade.crafts
    FM.trade.crafts = { crafts[1] }
    FM.sources = { me = "Tester", byKey = { [SEWING] = { reagents = { { key = LEATHER, n = 5 }, { key = FINE, n = 3 } } } } }
    FM.PickRebuy = function(_, key) return key == FINE and { vendor = true, unit = 100 } or { top = 160, unit = 160 } end
    held[LEATHER] = 1
    H.same(MatsLeft(FM, pick), { { LEATHER, 4, 160 } }, "from its reagents, at today's price")
    H.eq(FM.StationVendorText(pick), "; from a vendor: 3 Fine Thread", "a vendor's too")
    -- nothing tells: as before the change
    FM.sources = nil
    H.same({ MatsLeft(FM, pick), Step(FM, pick) }, { {}, "craft a Sewing Machine (materials 11s 50c) and use it" }, "unknown: as it was")
end)

H.test("station materials: a part the plan crafts itself is bought as what it is made of, else as itself (FRV-1064)", function()
    local CURED = "4233"
    local row = MatsRow()
    row.parts = { { key = CURED, n = 2, unit = 300, src = "craft", makes = 1, parts = { { key = LEATHER, n = 2, unit = 150, src = "ah" } } } }
    row.cost = 600
    local FM, _, held, pick = MatsPlan({ row = row })
    FM.R().names[CURED] = "Cured Hide"
    H.same(MatsLeft(FM, pick), { { LEATHER, 4, 150 } }, "2 of them take 4 Medium Leather")
    H.same({ Has(pick.shopping, LEATHER), Has(pick.shopping, CURED) }, { true, false }, "the shopping list: what is bought")
    local lines = Lines(FM, pick)
    H.same({ lines[1][1], lines[1][2]:sub(11), lines[2][1] }, { "  Cured Hide", "2 crafted, 2 to craft", "    Medium Leather" }, "its lines")
    held[CURED] = 1
    H.same(MatsLeft(FM, pick), { { LEATHER, 2, 150 } }, "one held: 2")
    held[LEATHER] = 2
    H.same(MatsLeft(FM, pick), {}, "and its leather")
    -- cheaper to buy
    row = MatsRow()
    row.parts = { { key = LEATHER, n = 2, unit = 150, src = "ah", parts = nil } }
    FM, _, _, pick = MatsPlan({ row = row })
    H.same(MatsLeft(FM, pick), { { LEATHER, 2, 150 } }, "bought itself")
end)

H.test("station materials: a station from its Blueprint has them too (FRV-1064)", function()
    local FM, env, held = SetupPicks()
    FM.StockKnown = function() return true end
    FM.FilterSet("picks").stations = true
    FM.R().names[THREAD] = "Bolt"
    local pick, out = BlueprintPlan(FM, env, false, 30000)
    FM.trade, out.pickAt = out, env.clock
    H.eq(pick.stations[1].how, "blueprint", "its Blueprint")
    H.same(MatsLeft(FM, pick), { { THREAD, 1, 2100 } }, "its material")
    H.eq(Step(FM, pick), "buy 1 Bolt for the Sewing Machine  >  craft a Sewing Machine and use it", "the step")
    Bags(FM, held)[THREAD] = 1
    H.same(MatsLeft(FM, pick), {}, "held: none")
end)

H.test("station materials: another character's pick counts that character's units and stations (FRV-1064)", function()
    local FM, env, held = SetupPicks()
    held = Bags(FM, held)
    FM.StockKnown = function() return true end
    local alt, log = {}, {}
    FM.BoughtSince = function(key) return log[key] or 0 end
    local row = MatsRow()
    row.craft.other, row.craft.char, row.craft.charName = true, "Bankalt", "Bankalt"
    local compute = FM.ComputePicks
    FM.ComputePicks = function(out, ...) out.crafts[2] = row return compute(out, ...) end
    local pick = BankaltPlan(FM, env, alt, function(r) r.craft.stations[1].learned = true end)
    H.same({ pick.char, pick.stationsMade }, { "Bankalt", { "Sewing Machine" } }, "Bankalt crafts one")
    H.eq(MatsLeft(FM, pick)[1][2], 5, "nobody holds any: 5")
    held[LEATHER] = 5
    H.eq(MatsLeft(FM, pick)[1][2], 5, "yours are not Bankalt's")
    alt[LEATHER] = 2
    H.eq(MatsLeft(FM, pick)[1][2], 3, "Bankalt's 2 are")
    log[LEATHER] = 3
    H.same(MatsLeft(FM, pick), {}, "3 bought since: with you, to be sent")
    log[LEATHER], alt[LEATHER], alt[SEWING] = nil, nil, 1
    H.same(MatsLeft(FM, pick), {}, "Bankalt has a Sewing Machine")
    alt[SEWING] = nil
    held[SEWING] = 1
    H.eq(MatsLeft(FM, pick)[1][2], 5, "one only you hold does not count")
end)

H.test("station materials: the gold an accepted pick still needs goes down as they come in, never twice (FRV-1064)", function()
    local FM, env, held, pick = MatsPlan()
    FM.FrozenNeeds({ pick })
    H.eq(pick.frozenNeed, pick.invest, "none there: its whole Invest, the station's 11s 50c once in it")
    held[LEATHER] = 5
    H.eq(FM.StationsPaid(pick), 750, "the leather there")
    held[FINE], held[WOOD] = 3, 2
    H.eq(FM.StationsPaid(pick), 1150, "all of them there")
    held[SEWING] = 1
    H.eq(FM.StationsPaid(pick), 1150, "crafted: the same")
    held[SEWING] = nil
    FM.BoughtSince = function(key) return key == LEATHER and 5 or 0 end
    H.eq(FM.StationsPaid(pick, env.clock - 60), 400, "as of a moment before the leather was bought")
end)

H.test("station materials: Snipe materials... lists them, one line per item (FRV-1064)", function()
    local FM, _, held, pick, out = MatsPlan()
    local preview = { pick = pick, row = out.crafts[1] }
    local lines = FM.AddPickLines(preview)
    local names = {}
    for i, l in ipairs(lines) do names[i] = l.key end
    H.same(names, { "900", SEWING, LEATHER, FINE, WOOD }, "under the station's line")
    H.same({ lines[3].station, lines[3].missing, Plain(lines[3].text) }, { true, 5, "5 at the AH up to 1s 50c, 5 to buy" }, "read-only")
    local function Buys()
        local list = {}
        for _, b in ipairs(FM.SnipeNeeds(FM.AddPickLines(preview), function(key) return held[key] or 0 end).buys) do
            list[b.key .. (b.camp and " camp" or "")] = b.units
        end
        return list
    end
    local crafts = pick.buys[1].ah
    H.same(Buys(), { ["900"] = crafts, [LEATHER .. " camp"] = 5 }, "for the sniper: no vendor material")
    held[LEATHER] = 2
    H.same(Buys(), { ["900"] = crafts, [LEATHER .. " camp"] = 3 }, "2 held: 3")
    -- the sniper buys a station already
    FM.IsSniped = function(key) return key == SEWING end
    FM.SnipeSaved = function(key) return key == SEWING and { n = 1, got = 0 } or nil end
    H.same(Buys(), { ["900"] = crafts }, "one in the sniper: its materials stay out")
    -- and a pick that would buy a finished one, while the sniper has the materials this pick crafts it from
    FM.IsSniped = function(key) return key == LEATHER end
    FM.SnipeSaved = function(key) return key == LEATHER and { n = 3, got = 0 } or nil end
    FM.SnipeTrace = function(key) return key == LEATHER and { { pick = "811", left = 3, mine = true } } or nil end
    local other = { key = "812", kind = "craft", stations = { { key = SEWING, name = "Sewing Machine", how = "buy", price = 46900 } } }
    local needs = FM.SnipeNeeds(FM.AddPickLines({ pick = other, row = {} }), function() return 0 end)
    H.same({ #needs.buys, needs.list[1].sniped }, { 0, true }, "no finished one beside them")
    -- the crafts take the same item: one line, the station's units on top
    FM, _, held, pick, out = MatsPlan({ row = MatsRow("900") })
    preview = { pick = pick, row = out.crafts[1] }
    lines = FM.AddPickLines(preview)
    H.same({ lines[1].key, lines[1].more, lines[1].moreOf, lines[1].moreFor }, { "900", 5, 5, "Sewing Machine" }, "on its line")
    H.same(Buys(), { ["900"] = pick.buys[1].ah, ["900 camp"] = 5 }, "the station's units a purchase of their own")
    local line = FM.SnipeNeeds(lines, function() return 0 end).list[1]
    H.same({ line.need, line.missing }, { pick.buys[1].ah + 5, pick.buys[1].ah + 5 }, "the sum on it")
end)

-- The real sniper at the test AH (lib/ah_sniper.lua) with the picks 811 and 812, which craft a Sewing Machine each
local function WithSniper()
    local w = Sn.World({ "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua",
        "trade/Cost.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE,
        "scan/SearchQueue.lua", "scan/sniper/", "trade/AddPick.lua" }, { units = true, start = false, money = 1000000000, frame = 0.25,
        items = AH.Goods({ [tonumber(LEATHER)] = "Medium Leather", [tonumber(SEWING)] = "Sewing Machine", [tonumber(FINE)] = "Fine Thread",
            [tonumber(WOOD)] = "Simple Wood" }) })
    local FM, env = w.FM, w.env
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    local held = Bags(FM, (Stub(FM, env)))
    env.C_Item.GetItemMaxStackSizeByID = function() return 20 end
    FM.StockKnown = function() return true end
    FM.ShowPriceGraph, FM.IsFavorite, FM.IsExcluded, FM.TrackTarget = function() end, function() return false end,
        function() return false end, function() return nil end
    FM.CAMP_USE = { [SEWING_SPELL] = tonumber(SEWING) }
    for key, name in pairs({ [LEATHER] = "Medium Leather", [FINE] = "Fine Thread", [WOOD] = "Simple Wood", [SEWING] = "Sewing Machine",
        ["811"] = "Bracers", ["812"] = "Belt" }) do FM.R().names[key] = name end
    FM.StationName = function(name) return "a " .. name end
    FM.SnipeStart()
    local function Pick(key, rank, how)
        return { key = key, kind = "craft", rank = rank, buys = {}, purchases = {}, planAt = env.clock, steps = { "make 4" }, reasons = {},
            stations = { { key = SEWING, name = "Sewing Machine", how = how or "craft", price = how and 46900 or 1150, parts = not how and {
                { key = LEATHER, n = 5, unit = 150, top = 150 }, { key = FINE, n = 3, unit = 100, vendor = true },
                { key = WOOD, n = 2, unit = 50, vendor = true } } or nil } } }
    end
    local a, b = Pick("811", 1), Pick("812", 2)
    FM.trade = { picks = { a, b }, pickAt = env.clock, crafts = {} }
    local function Click(pick)
        env.IsShiftKeyDown, env.printed = function() return true end, {}
        FM.TableRowClick({ row = pick }, "LeftButton")
        return Plain(env.printed[1])
    end
    local function State()
        if not FM.IsSniped(LEATHER) then return nil end
        local s = FM.SnipeItemState(LEATHER)
        return s.left
    end
    return FM, env, held, Pick, Click, State, a, b, w
end

local function Says(line, part) H.eq(line ~= nil and line:find(part, 1, true) ~= nil, true, tostring(line)) end

H.test("station materials: the real sniper gets them once, follows what is missing and the click adds them again (FRV-1064)", function()
    local FM, env, held, Pick, Click, State, a, b = WithSniper()
    local line = Click(a)
    H.eq(State(), 5, "5 Medium Leather")
    Says(line, "; from a vendor: 3 Fine Thread, 2 Simple Wood")
    -- another pick that crafts one, and one that would buy one: nothing more, whichever
    Says(Click(b), "the crafting station it needs, one is enough")
    H.eq(State(), 5, "added once")
    b.stations = Pick("812", 2, "buy").stations
    Says(Click(b), "one is enough")
    H.eq(FM.IsSniped(SEWING), false, "no finished one beside the materials")
    -- 2 held: the sniper is short of 3; the same click again adds nothing
    held[LEATHER] = 2
    FM.SnipeFollowPlan(FM.trade.picks, env.clock, true)
    H.eq(State(), 3, "it follows what is missing")
    Click(a)
    H.eq(State(), 3, "nothing short")
    -- the station is there: its materials leave
    held[SEWING] = 1
    FM.SnipeFollowPlan(FM.trade.picks, env.clock, true)
    H.eq(State(), nil, "one held: they leave the sniper")
    Says(Click(a), "what it needs comes from a vendor or your bags.")
    -- used up with crafts left: only the click adds them again
    held[SEWING], held[LEATHER] = nil, nil
    FM.SnipeFollowPlan(FM.trade.picks, env.clock, true)
    H.eq(State(), nil, "not by itself")
    Click(b)
    H.eq(FM.IsSniped(SEWING), true, "the other pick buys one now")
    Says(Click(a), "one is enough")
    H.eq(State(), nil, "so its materials are not needed")
    FM.SnipeRemove(SEWING)
    Click(a)
    H.eq(State(), 5, "without it: the click adds them")
    -- a purchase of them is one of this pick (trade/PickState.lua)
    H.eq(FM.PickMark(LEATHER)[a], 5, "left to buy for it")
end)

H.test("station materials: a vendor's go to the sniper too, at its price and the addition, and leave with the station (FRV-1319)", function()
    local FM, env, held, _, Click, State, a, b = WithSniper()
    FM.VendorUnit = function(key) return ({ [FINE] = 100, [WOOD] = 50 })[key] end
    local function Of(key) return FM.IsSniped(key) and { FM.SnipeSaved(key).p, FM.SnipeItemState(key).left } or nil end
    local line = Click(a)
    H.same({ State(), Of(FINE), Of(WOOD) }, { 5, { 200, 3 }, { 150, 2 } }, "1s above the vendor each")
    H.eq(line:find("from a vendor", 1, true), nil, line)
    Says(Click(b), "one is enough")
    H.same({ Of(FINE), Of(WOOD) }, { { 200, 3 }, { 150, 2 } }, "another pick's station: nothing more")
    held[FINE] = 2
    FM.SnipeFollowPlan(FM.trade.picks, env.clock, true)
    H.same(Of(FINE), { 200, 1 }, "2 bought at the vendor: 1 left")
    held[SEWING] = 1
    FM.SnipeFollowPlan(FM.trade.picks, env.clock, true)
    H.same({ State(), Of(FINE), Of(WOOD) }, {}, "the station is there: all leave")
end)

H.test("station materials: a vendor's alone are sent once too, for every pick and the dialog (FRV-1319, review round 1)", function()
    local FM, _, held, _, Click, State, a, b = WithSniper()
    FM.VendorUnit = function(key) return ({ [FINE] = 100, [WOOD] = 50 })[key] end
    held[LEATHER] = 5
    Click(a)
    local function Left() return { State() or 0, FM.SnipeItemState(FINE).left, FM.SnipeItemState(WOOD).left } end
    H.same(Left(), { 0, 3, 2 }, "the leather is there")
    Says(Click(b), "one is enough")
    H.same(Left(), { 0, 3, 2 }, "another pick that crafts the same station")
    local needs = FM.SnipeNeeds(FM.AddPickLines({ pick = a, row = {} }), function(key) return held[key] or 0 end, nil, FM.VendorSnipePrice)
    H.eq(#needs.buys, 0, "nor Snipe materials... of the same pick")
    Click(a)
    H.same(Left(), { 0, 3, 2 }, "the same click again")
end)

H.test("station materials: all of a vendor's bought, the station not crafted yet: the clicks and the dialog go on (FRV-1319, review round 2)", function()
    local FM, _, held, _, Click, _, a, b, w = WithSniper()
    FM.VendorUnit = function(key) return ({ [FINE] = 100, [WOOD] = 50 })[key] end
    held[LEATHER] = 5
    Click(a)
    for key, n in pairs({ [FINE] = 3, [WOOD] = 2 }) do
        w.Run(11)
        w.Offer(tonumber(key), 40, n)
        H.eq(w.Step(), n, "the wheel buys " .. key)
        H.same({ w.Quoted(), w.Answered(true) }, { true, true }, "bought")
        w.Offers(tonumber(key), {})
        held[key] = n
        FM.SnipeFollowPlan(FM.trade.picks, w.env.clock, true)
    end
    H.same({ FM.IsSniped(FINE), FM.SnipeItemState(FINE).left, FM.SnipeItemState(WOOD).left }, { true, 0, 0 }, "still listed, nothing to buy")
    H.same({ FM.StationElsewhere(a, SEWING, true, true) }, { false, false }, "the sniper gets nothing for it any more")
    Says(Click(b), "what it needs comes from a vendor or your bags")
    Says(Click(a), "Nothing to snipe")
    H.eq(#FM.SnipeNeeds(FM.AddPickLines({ pick = a, row = {} }), function(key) return held[key] or 0 end, nil, FM.VendorSnipePrice).buys, 0,
        "Snipe materials...")
end)

H.test("station materials: a vendor's bought for another character's pick count while they wait with you (FRV-1319, review round 1)", function()
    local FM, env, held = SetupPicks()
    held = Bags(FM, held)
    FM.StockKnown = function() return true end
    local log = {}
    FM.BoughtSince = function(key) return log[key] or 0 end
    local row = MatsRow()
    row.craft.other, row.craft.char, row.craft.charName = true, "Bankalt", "Bankalt"
    local compute = FM.ComputePicks
    FM.ComputePicks = function(out, ...) out.crafts[2] = row return compute(out, ...) end
    local pick = BankaltPlan(FM, env, {}, function(r) r.craft.stations[1].learned = true end)
    H.eq(FM.VendorNeeds(pick).units[FINE], 3, "nobody holds any: 3")
    log[FM.VendorKey(FINE)] = 2
    H.eq(FM.VendorNeeds(pick).units[FINE], 1, "2 bought, by the sniper or at the vendor: 1 more")
    log[FM.VendorKey(FINE)] = 3
    H.eq(FM.VendorNeeds(pick).units[FINE], nil, "all there, to be sent")
end)

H.test("station materials: with the AH's held and the vendor's missing nothing says that you hold every unit (FRV-1241)", function()
    local FM, _, held, pick, out = MatsPlan()
    local function Why()
        local needs = FM.SnipeNeeds(FM.AddPickLines({ pick = pick, row = out.crafts[1] }), function(key) return held[key] or 0 end)
        return select(2, FM.SnipeCheck(needs))
    end
    held["900"], held[LEATHER] = pick.buys[1].ah + 50, 5
    H.eq(Why(), "nothing to buy at the AH: what it needs comes from a vendor or your bags", "3 Fine Thread and 2 Simple Wood are missing")
    held[FINE], held[WOOD] = 3, 2
    H.eq(Why(), "nothing left to buy: you hold every unit it needs", "with them too")
end)

H.test("station materials: Snipe materials... sends those of one station once, and they leave with it (FRV-1064)", function()
    local FM, env, held, _, Click, State, a, b = WithSniper()
    local function Dialog(pick)
        local needs = FM.SnipeNeeds(FM.AddPickLines({ pick = pick, row = {} }), function(key) return held[key] or 0 end)
        env.printed = {}
        if needs.buys[1] then FM.SnipeFromPlan("Bracers", needs.buys, needs.buys[1].key, "add", nil) end
        return needs, Plain(env.printed[1])
    end
    FM.SnipeSet(LEATHER, 100, 2)
    local _, line = Dialog(a)
    Says(line, "Medium Leather")
    H.eq(State(), 7, "5 on top of the 2 you set")
    local trace = FM.SnipeTrace(LEATHER)
    H.same({ #trace, trace[1].left, trace[1].price, FM.StationTraceName(trace[1].pick) }, { 1, 5, 150, "a Sewing Machine to craft" },
        "the sniper knows what for")
    H.eq(FM.StationTraceName("811"), nil, "a pick has its own name")
    -- the same dialog again, another pick's and a click on either: one station is enough
    local needs = Dialog(a)
    H.same({ #needs.buys, needs.list[1].sniped, (FM.SnipeCheck(needs)) }, { 0, true, false }, "the same dialog adds nothing")
    H.eq(#(Dialog(b)).buys, 0, "nor another pick's")
    Says(Click(a), "one is enough")
    Says(Click(b), "one is enough")
    H.eq(State(), 7, "still 5 and your 2")
    -- 2 of them there: what is left of them still counts
    held[LEATHER] = 2
    H.eq(#(Dialog(a)).buys, 0, "the sniper buys the rest")
    -- a new plan: they follow what their pick is missing, as a click's do
    FM.SnipeFollowPlan(FM.trade.picks, env.clock + 60)
    H.eq(State(), 5, "3 of them and your 2")
    FM.SnipeFollowPlan({ b }, env.clock + 120)
    H.eq(State(), 5, "a plan without the pick changes nothing of them")
    held[SEWING] = 1
    FM.SnipeFollowStock()
    H.eq(State(), 2, "the station is there: they leave, your 2 stay")
    H.eq(FM.SnipeTrace(LEATHER), nil, "with their entry")
    -- without your number the item leaves the list
    held[SEWING], held[LEATHER] = nil, nil
    FM.SnipeRemove(LEATHER)
    Dialog(a)
    H.eq(State(), 5, "used up: the dialog adds them again")
    held[SEWING] = 1
    FM.SnipeFollowStock()
    H.eq(State(), nil, "there again: out of the list")
    -- after a click on the pick itself the dialog adds none on top
    held[SEWING] = nil
    Click(a)
    H.eq(State(), 5, "the click's")
    H.eq(#(Dialog(a)).buys, 0, "the dialog of the same pick")
end)

H.test("station materials: those Snipe materials... sent leave with their pick, a Craft row's stay (FRV-1064, review round 2)", function()
    local FM, env, _, Pick, Click, State, a, b = WithSniper()
    local done = {}
    FM.PickDone = function(pick) return done[pick.key] == true end
    local function Dialog(pick)
        local needs = FM.SnipeNeeds(FM.AddPickLines({ pick = pick, row = {} }), function() return 0 end)
        if needs.buys[1] then FM.SnipeFromPlan("Bracers", needs.buys, needs.buys[1].key, "add", nil) end
    end
    -- all its crafts made at a station another player placed, as by a click
    for how, Send in pairs({ dialog = Dialog, click = Click }) do
        Send(a)
        H.eq(State(), 5, how .. ": sent")
        done["812"] = true
        FM.SnipeFollowStock()
        H.eq(State(), 5, how .. ": another pick completed changes nothing")
        done["811"], done["812"] = true, nil
        FM.SnipeFollowStock()
        H.eq(State(), nil, how .. ": completed, they leave")
        done["811"] = nil
    end
    -- taken out of the list (Mark as completed, Remove from Picks)
    Dialog(a)
    FM.SnipeFollowPlan({ { key = "811", buys = {} } }, env.clock, "811")
    H.eq(State(), nil, "out of the list: they leave")
    -- from a Craft row: the item is no pick, or its pick is completed already; no completed pick takes them away
    done["811"], done["812"] = true, true
    for _, key in ipairs({ "813", "811" }) do
        local preview = Pick(key, 9)
        FM.PickDone = function(pick) return pick ~= preview and done[pick.key] == true end
        Dialog(preview)
        FM.SnipeFollowStock()
        H.eq(State(), 5, key .. ": they stay")
        FM.SnipeFollowPlan({ a, b }, env.clock + 60)
        H.eq(State(), 5, key .. ": in a new plan too")
        FM.R().stationPlaced = { [FM.PlayerName()] = { [SEWING] = env.clock } }
        FM.SnipeFollowStock()
        H.eq(State(), nil, key .. ": until one is placed")
        FM.R().stationPlaced = nil
    end
end)

H.test("station materials: those of a pick that shares a station or buys one end with it too (FRV-1064, review round 3)", function()
    local FM, env, held, Pick, Click, State, a, b, w = WithSniper()
    local done = {}
    FM.PickDone = function(pick) return done[pick.key] == true end
    -- the dialog judges the item alone: one the plan's pick shares or buys is crafted there
    local function Dialog(key)
        local needs = FM.SnipeNeeds(FM.AddPickLines({ pick = Pick(key, 9), row = {} }), function() return 0 end)
        if needs.buys[1] then FM.SnipeFromPlan("Belt", needs.buys, needs.buys[1].key, "add", nil) end
    end
    local function Follow() w.Run(60) FM.LinksStale() FM.SnipeFollowPlan(FM.trade.picks, env.clock) end
    b.stations = { { key = SEWING, name = "Sewing Machine", how = "ride", from = "811" } }
    -- sent for the pick that shares: what the crafting one is missing
    Dialog("812")
    H.eq(State(), 5, "sent")
    Says(Click(a), "one is enough")
    held[LEATHER] = 2
    Follow()
    H.eq(State(), 3, "it follows what the crafting pick is missing")
    held[LEATHER] = nil
    -- whichever is completed first, the other one still needs it
    done["812"] = true
    Follow()
    H.eq(State(), 3, "the crafting pick is left")
    done["811"] = true
    Follow()
    H.eq(State(), nil, "both completed: they leave")
    done["811"], done["812"] = nil, nil
    Dialog("812")
    done["811"] = true
    Follow()
    H.eq(State(), 5, "the sharing pick is left, nothing gets it one")
    done["812"] = true
    FM.SnipeFollowStock()
    H.eq(State(), nil, "both completed after a change in the bags too")
    -- the completed ones leave the plan one after the other
    done["811"], done["812"] = nil, nil
    Dialog("812")
    FM.trade.picks = { a }
    FM.SnipeFollowPlan({ { key = "812", buys = {} }, a }, env.clock + 60)
    H.eq(State(), 5, "the sharing one is gone")
    FM.trade.picks = {}
    FM.SnipeFollowPlan({ { key = "811", buys = {} } }, env.clock + 120)
    H.eq(State(), nil, "then the crafting one")
    -- a pick whose plan buys a finished one, or had one that is used up
    for _, how in ipairs({ "buy", "held" }) do
        b.stations = Pick("812", 2, how).stations
        FM.trade.picks = { b }
        Dialog("812")
        Follow()
        H.eq(State(), 5, how .. ": as sent while the pick needs it")
        FM.SnipeFollowPlan({ a }, env.clock + 60)
        H.eq(State(), 5, how .. ": a list without it changes nothing")
        done["812"] = true
        Follow()
        H.eq(State(), nil, how .. ": completed, they leave")
        done["812"] = nil
        Dialog("812")
        held[SEWING] = 1
        Follow()
        H.eq(State(), nil, how .. ": one is there")
        held[SEWING] = nil
    end
    -- another character's pick shares nothing of this one's materials
    a.char = "Bankalt"
    b.stations = { { key = SEWING, name = "Sewing Machine", how = "ride", from = "811" } }
    FM.trade.picks = { a, b }
    Dialog("812")
    Follow()
    H.eq(State(), 5, "its own")
    done["812"] = true
    Follow()
    H.eq(State(), nil, "which leave with it")
end)

H.test("station materials: another character's leave once a finished one was bought for its pick (FRV-1064, review round 4)", function()
    local FM, env, held, Pick, _, State, a, b, w = WithSniper()
    a.char, b.char = "Bankalt", "Bankalt"
    FM.trade.picks = { a, b }
    local kinds = { craft = Pick("812", 2).stations, buy = Pick("812", 2, "buy").stations,
        ride = { { key = SEWING, name = "Sewing Machine", how = "ride", from = "811" } } }
    for how, stations in pairs(kinds) do
        b.stations = stations
        local bought = 0
        FM.BoughtSince = function(key) return key == SEWING and bought or 0 end
        FM.LinksStale()
        local preview = Pick("812", 9)
        preview.char = "Bankalt"
        local needs = FM.SnipeNeeds(FM.AddPickLines({ pick = preview, row = {} }), function() return 0 end)
        FM.SnipeFromPlan("Belt", needs.buys, needs.buys[1].key, "add", nil)
        H.eq(FM.SnipeTrace(LEATHER)[1].left, 5, how .. ": sent")
        local function Follow() w.Run(60) FM.LinksStale() FM.SnipeFollowPlan(FM.trade.picks, env.clock) end
        -- one you hold for yourself is none of that character's
        held[SEWING] = 1
        Follow()
        H.eq(State(), 5, how .. ": your own one changes nothing")
        bought = 1
        Follow()
        H.eq(State(), nil, how .. ": bought for it, waiting to be sent: they leave")
        held[SEWING] = nil
    end
end)

H.test("station materials: units there count for one pick or station only (FRV-1064, review round 1)", function()
    local FM, env, held, Pick, _, _, a, b = WithSniper()
    -- the second pick crafts another station that takes the same leather
    local RACK = "33460"
    b.stations[1].key, b.stations[1].name = RACK, "Tanning Rack"
    held[LEATHER] = 7
    H.same({ MatsLeft(FM, a), MatsLeft(FM, b) }, { {}, { { LEATHER, 3, 150 } } }, "5 for the first, 2 for the second")
    b.stations = { Pick("812", 2).stations[1], b.stations[1] }
    H.eq(FM.PickBuysOf(b, LEATHER), 3, "the same of two stations of one pick, the first one's by the other pick")
    -- a flip's units are to be sold
    FM.trade.picks = { a, { key = LEATHER, kind = "flip", rank = 2, buys = { { key = LEATHER, ah = 4, top = 150 } }, planAt = env.clock,
        steps = {}, reasons = {} } }
    FM.UnitsBought = function(pick) return pick.kind == "flip" and 4 or 0 end
    FM.LinksStale()
    H.same(MatsLeft(FM, a), { { LEATHER, 2, 150 } }, "4 of the 7 are the flip's")
end)

H.test("station materials: a new plan holds back those an accepted pick has (FRV-1064, review round 1)", function()
    local FM, env, held, pick, out = MatsPlan()
    H.same({ FM.FreezePick("811") }, { true }, "accepted")
    held[LEATHER], held[FINE] = 5, 3
    local belt = SewRow(FM, "813", 10000, false)
    belt.parts = { { key = LEATHER, n = 1, unit = 150, src = "ah" } }
    local view, new = View(46900, { ["813"] = 10000 }), { crafts = { out.crafts[1], out.crafts[2], belt } }
    FM.ComputePicks(new, { view = { Get = function(key)
        if key == LEATHER then return { ladder = { { 150, 1000 } }, qty = 1000, own = 0 } end
        return view.Get(key)
    end }, sources = { profs = { { short = "lw", skill = 300 } } }, now = env.clock, nowMinutes = NOW_MINUTES,
        frozen = FM.KeptFrozenPicks() }, function() end)
    env.FlushTimers()
    FM.trade, new.pickAt = new, env.clock
    FM.LinksStale()
    local by = {}
    for _, p in ipairs(new.picks) do by[p.key] = p end
    local other = by["813"]
    H.eq(other ~= nil and other.kind, "craft", "the other pick crafts with the same leather")
    H.eq(other.buys[1].ah, other.made, "it buys all of its own")
    H.same(MatsLeft(FM, by["811"]), {}, "the accepted pick keeps its 5")
    H.eq(by["811"].invest - FM.StationsPaid(by["811"]), pick.invest - 1050, "which its gold still needed counts as paid")
end)

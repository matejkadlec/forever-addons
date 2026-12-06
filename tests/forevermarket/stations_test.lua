-- ForeverMarket: recipes that need a crafting station you do not have, on Picks and Craft (FRV-362).
-- Rules:
--   * a crafting station is a tool of a recipe that ForeverArtisan lists as one of the character's recipes in the group
--     "Camping" (Sewing Machine, Tanning Rack); any other tool (the Black Forge) is none
--   * you have a station when its Blueprint is learned (its recipe is), or you hold one (bags, bank or mail) and your
--     skill in its profession reaches what it asks for to be placed: its own tooltip line "Requires Leatherworking
--     (300)", else its Blueprint's skill in the client's data; not known yet: no shortfall
--   * "Include not learned crafting stations" (unchecked by default) lets a recipe count with a station you lack; under it
--     "Over skill level" (unchecked) and its cap (5) one that asks for more skill than yours; every station must pass
--   * Picks: a recipe they do not let count is no pick and its reason says why; one with a station over your skill is
--     information only ("Level for", no gold); the line of a station you lack is red with the skill it misses. Craft
--     leaves such a recipe out, and its row tooltip has the same red line
-- Whether ForeverArtisan names the tools and the station's tooltip reads like this in the game is the in-game test's.

local H = require("harness")

local SOURCE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Sources.lua" }
local TABLE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Sources.lua",
    "trade/Places.lua", "trade/Calc.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE }
local PICK_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Sources.lua",
    "trade/Places.lua", "trade/Calc.lua", "trade/Listings.lua", "trade/Picks.lua" }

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
    local FM, env = H.LoadAddon("addons/ForeverMarket", SOURCE_FILES)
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

H.test("crafting stations: the skill to place one is its own tooltip line, else its Blueprint's in the client's data", function()
    local FM, env = H.LoadAddon("addons/ForeverMarket", SOURCE_FILES)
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
    local FM, env = H.LoadAddon("addons/ForeverMarket", SOURCE_FILES)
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
    local FM, env = H.LoadAddon("addons/ForeverMarket", SOURCE_FILES)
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

---------------------------------------------------------------- Craft

local function LoadTable()
    local FM, env = H.LoadAddon("addons/ForeverMarket", TABLE_FILES)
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
    local FM, env = H.LoadAddon("addons/ForeverMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "trade/Sources.lua", "ui/RowTips.lua" })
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

local function SetupPicks()
    local FM, env = H.LoadAddon("addons/ForeverMarket", PICK_FILES)
    FM.InitializeSavedData()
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

local function View()
    return { Get = function(key)
        if key == "900" then return { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } end
        if key == SEWING then return { ladder = { { 46900, 3 } }, qty = 3, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
end

-- The plan's pick of 811 (or its recipe to level for) and the pass's output
local function Plan(FM, env, station)
    local out = { crafts = { PickRow(station) } }
    FM.ComputePicks(out, { view = View(), sources = { profs = { { short = "lw", skill = 297 } } }, now = env.clock,
        nowMinutes = NOW_MINUTES }, function() end)
    env.FlushTimers()
    for _, list in ipairs({ out.picks or {}, out.pickLevels or {} }) do
        for _, pick in ipairs(list) do
            if pick.key == "811" then return pick, out end
        end
    end
    return nil, out
end

-- Its line about the Sewing Machine: the text without colors and its color
local function StationLine(pick)
    for _, r in ipairs(pick.reasons) do
        if r[1] == "n" and tostring(r[2]):find("^Needs a Sewing Machine") then return Plain(r[2]), r[3] end
    end
    return nil
end

H.test("crafting stations: Picks plans no Devilsaur Leggings at 297 without a Sewing Machine and says why", function()
    local FM, env = SetupPicks()
    local pick, out = Plan(FM, env, Station("Sewing Machine", SEWING, false, 297))
    H.eq(pick, nil, "defaults: no pick")
    H.eq(out.pickWhy["811"],
        "needs a Sewing Machine (Leatherworking 300, you have 297; Include not learned crafting stations is off)", "the reason")
    pick, out = Plan(FM, env, Station("Sewing Machine", SEWING, false, 300))
    H.eq(pick, nil, "at 300 without one: no pick")
    H.eq(out.pickWhy["811"], "needs a Sewing Machine you do not have (Include not learned crafting stations)", "the reason")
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
    H.eq(text, "Needs a Sewing Machine: you have none, one is in the plan (4g 69s 0c). It needs Leatherworking 300 to be placed, you have 297.",
        "its line with the shortfall")
    H.eq(color, RED, "in red")
    F.stationOverSkillCap = 2
    pick, out = Plan(FM, env, Station("Sewing Machine", SEWING, false, 297))
    H.eq(pick, nil, "cap 2: no pick")
    H.eq(out.pickWhy["811"],
        "needs a Sewing Machine (Leatherworking 300, you have 297; Over skill level cap for crafting stations is 2)",
        "the reason names the cap")
    -- at 300 the plan buys it: a craft pick, its line red
    pick = Plan(FM, env, Station("Sewing Machine", SEWING, false, 300))
    H.eq(pick and pick.kind, "craft", "a pick")
    text, color = StationLine(pick)
    H.eq(text, "Needs a Sewing Machine: you have none, one is in the plan (4g 69s 0c).", "its line")
    H.eq(color, RED, "in red")
    H.same(pick.toolsToBuy, { "Sewing Machine" }, "the plan buys it")
end)

H.test("crafting stations: Picks with the Sewing Machine's Blueprint learned at 300: a pick with every option off, no red line", function()
    local FM, env = SetupPicks()
    local pick = Plan(FM, env, Station("Sewing Machine", SEWING, true, 300))
    H.eq(pick and pick.kind, "craft", "a pick")
    H.eq(StationLine(pick), nil, "no line about the station")
    H.same(pick.toolsToBuy or {}, {}, "nothing to buy for it")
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
    H.eq(StationLine(pick), "Needs a Sewing Machine: you hold one. It needs Leatherworking 300 to be placed, you have 297.",
        "you hold one: no purchase")
end)

---------------------------------------------------------------- the filters dialog

H.test("crafting stations: the dialog's three options after Include not learned recipes, greyed out as their parents", function()
    local FM, env = H.LoadAddon("addons/ForeverMarket", { "core/Core.lua", "ui/Filters.lua" })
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
    local FM = H.LoadAddon("addons/ForeverMarket", { "core/Core.lua" })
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

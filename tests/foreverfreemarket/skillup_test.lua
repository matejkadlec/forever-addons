-- ForeverFreeMarket trade/SkillUp.lua and the Craft and Learn filters of FRV-291 and FRV-290.
-- Rules:
--   * a recipe's skill-up color at your skill now: orange under its yellow point, yellow from it, green from halfway to
--     gray, gray from its gray point (trade/SkillUpData.lua, the client's SkillLineAbility); a recipe still to learn
--     that needs more skill than you have is red; a recipe whose gray point the profession window reads elsewhere, or
--     that the data lacks, has no bands: its color is the one ForeverArtisan read at your very skill, else not known
--   * Skill up keeps the recipes of at least the color chosen; Gray (0, the default) keeps every recipe, also red ones
--     and those of no known color, the other colors leave those out
--   * Craft's Profitable (checked by default): only crafts that earn at least the minimum profit per item; unchecked,
--     every craft, losing ones too, their PPG in red; Learn's Profitable (unchecked by default): checked, only
--     recipes whose PPG is above 0; Learn has its own Rarities (FRV-290)
--   * the skill a recipe still to learn asks for (FRV-359): its pattern's from the client's data (ItemSparse), else from
--     the pattern's tooltip, else estimated as far under yellow as gray is over it (yellow - (gray - yellow)), else 40
--     under gray; an estimate is never above 300 (the profession's highest skill) nor under 1; Learn's Skill column
--     marks an estimate with a grey "*", a known skill beats an estimate of the same
--   * no point above 300, the profession's highest skill (FRV-380): the line's first point past it reads "never <color>:
--     max skill 300" and the later ones are left out; at 300 every recipe is gray and the line says the skill is maxed
--   * Learn's PPD (FRV-1144, PPH until then, FRV-361): right before PPG, PPG 7d gone; sorted by it, the most first, a
--     sort saved before 1.99.6 dropped once; a row without PPD ("?") sorts last both ways (profitperday_test.lua: its rule)
-- Whether the colors match the client's profession window is the in-game test's.

local H = require("harness")

local SKILL_FILES = { "core/Core.lua", "trade/SkillUpData.lua", "trade/SkillUp.lua" }
local TABLE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
    "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/SkillUpData.lua", "trade/SkillUp.lua", H.MARKET_TABLE }

local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- Cured Rugged Hide (19047): yellow at 225, gray at 235 in the client's data, so green at 230
local HIDE = 19047

H.test("skill up: the data holds the client's yellow and gray points, green halfway", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SKILL_FILES)
    H.same({ FM.SkillUpBands({ spell = HIDE }) }, { 225, 230, 235 }, "Cured Rugged Hide: 225, 230, 235")
    -- Handstitched Leather Boots (2149): 40 and 70, green at 55; Spiritcaller Epaulets (1292975), a Forever recipe
    H.same({ FM.SkillUpBands({ spell = 2149 }) }, { 40, 55, 70 }, "Handstitched Leather Boots")
    H.same({ FM.SkillUpBands({ spell = 1292975 }) }, { 320, 325, 330 }, "a Forever recipe")
    local n = 0
    for spell, packed in pairs(FM.SKILL_UP_BANDS) do
        n = n + 1
        local yellow, gray = math.floor(packed / 1000), packed % 1000
        if not (type(spell) == "number" and yellow <= gray and gray > 0) then H.eq(spell, "a sound entry", "entry " .. tostring(spell)) end
    end
    H.eq(n > 2000, true, "every recipe of the eight professions: " .. n)
    -- Mining's smelts (FRV-537): Smelt Bronze yellow at 65, gray at 115; Smelt Heavy Thorium 300 and 315
    H.same({ FM.SkillUpBands({ spell = 2659 }) }, { 65, 90, 115 }, "Smelt Bronze")
    H.same({ FM.SkillUpBands({ spell = 1306126 }) }, { 300, 307, 315 }, "Smelt Heavy Thorium")
end)

H.test("skill up: the color at a skill, the window's gray point checks the data", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SKILL_FILES)
    local function Level(skill, extra)
        local craft = { spell = HIDE, skillNow = skill, learned = true }
        for k, v in pairs(extra or {}) do craft[k] = v end
        return (FM.SkillUpLevel(craft))
    end
    H.same({ Level(1), Level(224), Level(225), Level(229), Level(230), Level(234), Level(235), Level(300) },
        { 3, 3, 2, 2, 1, 1, 0, 0 }, "orange to 224, yellow 225-229, green 230-234, gray from 235")
    H.eq(Level(226, { grayAt = 235 }), 2, "the window agrees: the data's color")
    -- a patch moved it: no bands; the color ForeverArtisan read at this very skill, else not known
    H.eq(Level(226, { grayAt = 240 }), nil, "the window reads 240: not known")
    H.eq(Level(226, { grayAt = 240, color = "orange", scanSkill = 226 }), 3, "read orange at 226: orange")
    H.eq(Level(227, { grayAt = 240, color = "orange", scanSkill = 226 }), nil, "read at another skill: not known")
    H.eq(Level(226, { spell = 99 }), nil, "a recipe the data lacks: not known")
    H.eq(Level(nil), nil, "no skill: not known")
end)

H.test("skill up: a recipe still to learn above your skill is red, else the color it would have", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SKILL_FILES)
    local craft = { spell = HIDE, skillNow = 220, learned = false,
        learnAll = { { kind = "trainer", req = 225 }, { kind = "vendor", req = 230 } } }
    H.eq((FM.SkillUpLevel(craft)), FM.SKILL_UP_RED, "every way needs more than 220: red")
    craft.skillNow = 226
    H.eq((FM.SkillUpLevel(craft)), FM.SKILL_UP_YELLOW, "learnable at 226: the yellow it would have")
    craft.learnAll = {}
    craft.skillNow = 200
    H.eq((FM.SkillUpLevel(craft)), FM.SKILL_UP_ORANGE, "no known way: its color by the bands")
end)

H.test("skill up: at least the color chosen, Gray keeps every recipe", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SKILL_FILES)
    local function At(skill) return { spell = HIDE, skillNow = skill, learned = true } end
    local red = { spell = HIDE, skillNow = 200, learned = false, learn = { { req = 225 } } }
    local unknown = { spell = 99, skillNow = 200, learned = true }
    local cases = { { At(200), "orange" }, { At(226), "yellow" }, { At(231), "green" }, { At(240), "gray" },
        { red, "red" }, { unknown, "not known" } }
    local expect = {
        [0] = { true, true, true, true, true, true },
        -- (the red one is yellow at the 225 it is learned at, FRV-1335)
        [1] = { true, true, true, false, true, false },
        [2] = { true, true, false, false, true, false },
        [3] = { true, false, false, false, false, false },
    }
    for want = 0, 3 do
        for i, case in ipairs(cases) do
            H.eq(FM.SkillUpPasses(case[1], want), expect[want][i], FM.SKILL_UP_NAMES[want] .. ": " .. case[2])
        end
    end
end)

H.test("skill up: the row tooltip's line names the color and where it changes next, none at Gray (FRV-547)", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SKILL_FILES)
    -- Turtle Scale Gloves (10509): yellow at 200, gray at 220, green at 210
    local function Text(skill, extra)
        local craft = { spell = 10509, skillNow = skill, learned = true }
        for k, v in pairs(extra or {}) do craft[k] = v end
        return Plain(FM.SkillUpText(craft))
    end
    H.eq(Text(190), "Skill up: Orange (yellow at 200)", "orange")
    H.eq(Text(205), "Skill up: Yellow (green at 210)", "yellow")
    H.eq(Text(215), "Skill up: Green (gray at 220)", "green")
    H.eq(FM.SkillUpText({ spell = 10509, skillNow = 225, learned = true }), nil, "gray: no line")
    H.eq(Text(180, { learned = false, learn = { { req = 185 } } }), "Skill up: Red (learnable at 185, then Orange)", "red")
    H.eq(Text(205, { spell = 99, grayAt = 230 }), "Skill up: not known (gray at 230)", "not known")
    H.eq(FM.SkillUpText({ spell = 10509 }), nil, "no skill: no line")
end)

H.test("skill up: no point above 300 in the line, the first past it says never; at 300 the skill is maxed (FRV-380)", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SKILL_FILES)
    local function Text(spell, skill, extra)
        local craft = { spell = spell, skillNow = skill, learned = true }
        for k, v in pairs(extra or {}) do craft[k] = v end
        return Plain(FM.SkillUpText(craft))
    end
    -- 16657: yellow at 290, gray at 310 in the client's data, so green at 300
    H.same({ FM.SkillUpBands({ spell = 16657 }) }, { 290, 300, 310 }, "the data's points past 300")
    -- (FRV-547: only the next point)
    H.eq(Text(16657, 280), "Skill up: Orange (yellow at 290)", "orange")
    H.eq(Text(16657, 295), "Skill up: Yellow (green at 300)", "the ticket's case")
    -- Spiritcaller Epaulets (1292975): 320, 325, 330, every point past 300: only the first one, as never
    H.eq(Text(1292975, 297), "Skill up: Orange (never yellow: max skill 300)", "every point past 300")
    H.eq(Text(1292975, 280, { learned = false, learn = { { req = 290 } } }), "Skill up: Red (learnable at 290, then Orange)",
        "a recipe still to learn")
    H.eq(FM.SkillUpText({ spell = 16657, skillNow = 300, learned = true }), nil, "maxed: no line")
    H.eq(FM.SkillUpText({ spell = 1292975, skillNow = 300, learned = true }), nil, "maxed, an orange one by its points: none")
    -- points at or under 300 read as before
    H.eq(Text(10509, 205), "Skill up: Yellow (green at 210)", "under 300: unchanged")
    -- another character's recipe names that character
    FM.CraftOtherChar = function() return "Bankalt" end
    H.eq(FM.SkillUpText({ spell = 16657, skillNow = 300, learned = true }), nil, "another character's, maxed: no line")
end)

-- FRV-1335, FRV-1340
H.test("skill up: a red recipe counts by its color once it can be learned; the points where the colors change", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SKILL_FILES)
    local function At(skill, req) return { spell = 10509, skillNow = skill, learned = false, learn = { { req = req } } } end
    local function Later(skill, req) return FM.SKILL_UP_NAMES[FM.SkillUpWhenLearned(At(skill, req))] end
    -- 10509: yellow at 200, green at 210, gray at 220
    H.same({ Later(150, 190), Later(150, 200), Later(150, 212), Later(150, 220), Later(150, 300) },
        { "Orange", "Yellow", "Green", "Gray", "Gray" }, "by the skill it is learned at")
    H.same({ FM.SkillUpPasses(At(150, 190), 3), FM.SkillUpPasses(At(150, 200), 3), FM.SkillUpPasses(At(150, 200), 2),
        FM.SkillUpPasses(At(150, 220), 1), FM.SkillUpPasses(At(150, 220), 0) }, { true, false, true, false, true }, "what the filter keeps")
    H.eq(Later(205, 190), "Yellow", "learnable now: the color of now")
    local function Points(need, spell)
        local out = {}
        for i, p in ipairs(FM.SkillUpPoints({ spell = spell or 10509 }, need)) do out[i] = FM.SKILL_UP_NAMES[p[1]] .. " " .. p[2] end
        return table.concat(out, ", ")
    end
    H.eq(Points(190), "Orange 190, Yellow 200, Green 210, Gray 220", "all four")
    H.eq(Points(205), "Yellow 205, Green 210, Gray 220", "learned past its yellow point")
    H.eq(Points(nil), "Yellow 200, Green 210, Gray 220", "a known recipe: no orange point")
    H.eq(Points(280, 16657), "Orange 280, Yellow 290, Green 300", "none above 300")
    H.eq(Points(50, 99), "Orange 50", "only as far as they are known")
end)

H.test("skill up: at 300 every recipe is gray, so Skill up above Gray leaves it out (FRV-380)", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SKILL_FILES)
    local function At(spell, skill) return { spell = spell, skillNow = skill, learned = true } end
    H.eq((FM.SkillUpLevel(At(1292975, 299))), FM.SKILL_UP_ORANGE, "orange at 299 by its points")
    H.eq((FM.SkillUpLevel(At(1292975, 300))), FM.SKILL_UP_GRAY, "gray at 300")
    H.eq((FM.SkillUpLevel(At(16657, 300))), FM.SKILL_UP_GRAY, "green by its points at 300: gray")
    H.eq(FM.SkillUpPasses(At(1292975, 300), FM.SKILL_UP_GRAY), true, "Gray keeps it")
    H.eq(FM.SkillUpPasses(At(1292975, 300), FM.SKILL_UP_GREEN), false, "Green and up leaves it out")
    H.eq(FM.SkillUpPasses(At(1292975, 300), FM.SKILL_UP_ORANGE), false, "Orange leaves it out")
    -- a recipe still to learn above your skill stays red; a color read by ForeverArtisan is gray at 300 as well
    local red = { spell = 1292975, skillNow = 300, learned = false, learn = { { req = 305 } } }
    H.eq((FM.SkillUpLevel(red)), FM.SKILL_UP_RED, "not learnable yet: red")
    H.eq((FM.SkillUpLevel({ spell = 99, skillNow = 300, learned = true, color = "orange", scanSkill = 300 })),
        FM.SKILL_UP_GRAY, "read orange at 300: gray")
end)

---------------------------------------------------------------- the Craft and Learn tabs

-- The table with Craft rows: one earns, one loses, one has no known profit; each with a color at your skill (bands of
-- the test: yellow 100, green 110, gray 120)
local function LoadTable()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", TABLE_FILES)
    FM.InitializeSavedData()
    FM.IsExcluded = function() return false end
    FM.IsFavorite = function() return false end
    FM.ItemQuality = function(key) return ({ ["700"] = 2, ["701"] = 1, ["702"] = 2, ["710"] = 1, ["711"] = 2 })[key] end
    FM.SKILL_UP_BANDS = { [7] = 100120 }
    FM.GetSettings().tableNoOutliers = false
    local function Craft(key, profit, skill)
        local cost = 1000
        return { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, spell = 7, skillNow = skill,
            learned = true }, learned = true, sell = cost + (profit or 0), usual = 10000, cost = cost, profit = profit,
            p1g = profit and profit / cost * 10000 or nil, qty = 50, own = 0, sold12 = 10,
            parts = { { key = "900", n = 1, unit = cost, src = "ah" } } }
    end
    FM.trade = { crafts = { Craft("700", 500, 90), Craft("701", -300, 105), Craft("702", nil, 125) } }
    return FM, env, Craft
end

local function Keys(FM, tab)
    local keys = {}
    for _, r in ipairs(FM.TableRowsOf(tab, "")) do keys[#keys + 1] = r.key end
    table.sort(keys)
    return table.concat(keys, ",")
end

H.test("craft: Profitable is checked by default and lists only what earns; unchecked, losing crafts too", function()
    local FM = LoadTable()
    H.eq(FM.FilterSet("latest").profitable, true, "checked by default")
    H.eq(Keys(FM, "latest"), "700", "only the craft that earns: today's list")
    FM.FilterSet("latest").profitable = false
    H.eq(Keys(FM, "latest"), "700,701,702", "unchecked: the losing craft and the one without a known profit too")
    local footer = Plain(FM.TableFooterText(3, "latest"))
    H.eq(footer:find("losing crafts too", 1, true) ~= nil, true, "the footer says so: " .. footer)
    -- Min. Craft profit of the settings page (FRV-559) counts while it is checked: the craft costs 10s, earns 5s
    FM.FilterSet("latest").profitable = true
    local s = FM.GetSettings()
    footer = Plain(FM.TableFooterText(1, "latest"))
    H.eq(footer:find("min. profit per item 10%", 1, true) ~= nil, true, "the footer names the minimum: " .. footer)
    s.tableMinCraftPct = 50
    H.eq(Keys(FM, "latest"), "700", "50% of 10s = 5s: earned")
    s.tableMinCraftPct = 51
    H.eq(Keys(FM, "latest"), "", "51%: under it")
    s.tableMinCraftPctOn, s.tableMinCraftAmountOn, s.tableMinCraftAmount = false, true, 600
    H.eq(Keys(FM, "latest"), "", "5s profit is under an amount of 6s")
    -- both: 40% = 4s and 4s 50c, the higher, the lower or their sum
    s.tableMinCraftPctOn, s.tableMinCraftPct, s.tableMinCraftAmount = true, 40, 450
    H.eq(Keys(FM, "latest"), "700", "higher (default): 4s 50c")
    s.tableMinCraftAmount = 600
    H.eq(Keys(FM, "latest"), "", "higher: 6s")
    s.tableMinCraftLogic = "lower"
    H.eq(Keys(FM, "latest"), "700", "lower: 4s")
    s.tableMinCraftLogic, s.tableMinCraftAmount = "sum", 100
    H.eq(Keys(FM, "latest"), "700", "sum: 4s + 1s")
    s.tableMinCraftAmount = 101
    H.eq(Keys(FM, "latest"), "", "sum: 4s + 1s 1c")
    -- neither box checked: no minimum, but a craft still earns at least 1c per item
    FM.trade.crafts[#FM.trade.crafts + 1] = select(3, LoadTable())("703", 1, 90)
    s.tableMinCraftPctOn, s.tableMinCraftAmountOn = false, false
    H.eq(Keys(FM, "latest"), "700,703", "no minimum: the 1c craft too")
    footer = Plain(FM.TableFooterText(2, "latest"))
    H.eq(footer:find("min. profit", 1, true), nil, "the footer names none: " .. footer)
    s.tableMinCraftPctOn = true
    s.tableMinCraftPct = 10
    H.eq(Keys(FM, "latest"), "700", "10% of 10s: the 1c craft is under it")
    FM.FilterSet("latest").profitable = false
    H.eq(Keys(FM, "latest"), "700,701,702,703", "Profitable unchecked: no minimum either")
end)

H.test("craft: a loss shows in red, the minus and its numbers; a profit as before", function()
    local FM = LoadTable()
    local RED = "|cFFFF5555"
    H.eq(FM.P1gText(-30000), RED .. "-|r" .. RED .. "3|r|cFFFFD700g|r " .. RED .. "00|r|cFFC7C7CFs|r", "-3g 00s, all red")
    H.eq(FM.P1gText(-45), RED .. "-|r" .. RED .. "45|r|cFFEDA55Fc|r", "-45c")
    H.eq(FM.P1gText(12345), "|cFF33FF66+|r1|cFFFFD700g|r 23|cFFC7C7CFs|r", "a profit: green plus, plain numbers")
end)

H.test("craft: Skill up keeps the recipes of at least its color, with Profitable on or off", function()
    local FM = LoadTable()
    local set = FM.FilterSet("latest")
    set.profitable = false
    H.eq(set.skillUp, 0, "Gray by default")
    H.eq(Keys(FM, "latest"), "700,701,702", "Gray: every craft")
    set.skillUp = FM.SKILL_UP_YELLOW
    H.eq(Keys(FM, "latest"), "700,701", "Yellow, Profitable off: the orange and the yellow craft")
    local footer = Plain(FM.TableFooterText(2, "latest"))
    H.eq(footer:find("skill up Yellow and up", 1, true) ~= nil, true, "the footer says so: " .. footer)
    set.skillUp = FM.SKILL_UP_ORANGE
    H.eq(Keys(FM, "latest"), "700", "Orange: the orange craft alone")
    set.profitable, set.skillUp = true, FM.SKILL_UP_YELLOW
    H.eq(Keys(FM, "latest"), "700", "Yellow, Profitable on: the profitable ones of them")
end)

H.test("learn: Profitable is unchecked by default; checked, no recipe whose PPG is 0 or less; its own Rarities", function()
    local FM, _, Craft = LoadTable()
    local function Recipe(key, profit)
        local row = Craft(key, profit, 100)
        row.learned, row.craft.learned = false, false
        return row
    end
    FM.trade = { learn = { Recipe("710", 400), Recipe("711", -200), Recipe("712", 0.02), Recipe("713", nil) } }
    H.eq(FM.FilterSet("learn").learnProfitable, false, "unchecked by default")
    H.eq(Keys(FM, "learn"), "710,711,712,713", "unchecked: today's list, losing ones too")
    local footer = Plain(FM.TableFooterText(4, "learn"))
    H.eq(footer:find("losing ones too", 1, true) ~= nil, true, "the footer says so: " .. footer)
    FM.FilterSet("learn").learnProfitable = true
    H.eq(Keys(FM, "learn"), "710", "checked: only the recipe that earns (a PPG of 0.2c rounds to 0)")
    footer = Plain(FM.TableFooterText(1, "learn"))
    H.eq(footer:find("losing ones too", 1, true), nil, "checked: the footer has nothing to say: " .. footer)
    -- Rarities (FRV-290): Common unchecked on Learn hides the recipe that makes a Common item; Craft keeps its own
    FM.FilterSet("learn").learnProfitable = false
    H.eq(FM.RARITY_TABS.learn, true, "Learn has Rarities")
    H.eq(FM.SetTableRarity("learn", 1, false), true, "Common unchecked on Learn")
    H.eq(Keys(FM, "learn"), "711,712,713", "the Common product's recipe goes, one of no known quality stays")
    H.eq(FM.TableRaritiesNote("learn"), "  ·  Common hidden", "the footer's note")
    H.eq(FM.TableRarityOn("latest", 1), true, "Craft keeps its own selection")
end)

-- Review round 1 of PR 115: a skill-up makes the colors follow without a scan. The sources carry the skills they were
-- built with; after SKILL_LINES_CHANGED or CHAT_MSG_SKILL a skill ForeverArtisan holds that differs is a change of the
-- data (FM.DataMoved, FRV-673: a pass with Auto-refresh on), whose pass builds them again; the same skill is none
H.test("skill up: a skill-up is a change of the data that builds the sources again, the same skill is none", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "trade/sources/", "trade/SkillUpData.lua", "trade/SkillUp.lua" })
    FM.InitializeSavedData()
    local char = { skill = 230, skillMax = 300, recipes = {
        ["Cured Rugged Hide"] = { itemId = 15407, id = HIDE, learned = true, reagents = { { id = 8171, n = 1 } } } } }
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = char } }
    local s = FM.BuildSources()
    H.eq(s.byKey["15407"].skillNow, 230, "built at 230")
    local passes = {}
    FM.trade = {}
    FM.DataMoved = function(why) passes[#passes + 1] = why end
    env.FireEvent("SKILL_LINES_CHANGED")
    env.FlushTimers()
    H.eq(#passes, 0, "the same skill: nothing told")
    H.eq(FM.sources, s, "the sources stay")
    char.skill = 231 -- ForeverArtisan wrote the skill-up
    env.FireEvent("CHAT_MSG_SKILL", "Your skill in Leatherworking has increased to 231.")
    env.FireEvent("SKILL_LINES_CHANGED")
    env.FlushTimers()
    H.same(passes, { "skill" }, "told once")
    H.eq(FM.sources ~= s, true, "the sources are built again")
    H.eq(FM.BuildSources().byKey["15407"].skillNow, 231, "at the new skill")
    H.eq(FM.SkillUpText(FM.sources.byKey["15407"]):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""),
        "Skill up: Green (gray at 235)", "and its color follows")
    -- a rank trained raises the cap alone (FRV-1307)
    FM.sources = FM.BuildSources()
    local drawn, ticked = 0, false
    FM.RefreshTable, FM.AutoTrigger = function() drawn = drawn + 1 end, function() return ticked end
    local function Event()
        env.clock = env.clock + 60
        env.FireEvent("SKILL_LINES_CHANGED")
        env.FlushTimers()
        FM.sources = FM.BuildSources()
    end
    char.skillMax = 375
    Event()
    H.same({ passes, drawn }, { { "skill", "skill" }, 1 }, "a cap raised at the same skill is a change too, drawn without its trigger")
    char.skill = 232
    Event()
    H.same({ #passes, drawn }, { 3, 1 }, "a skill-up alone draws nothing")
    char.skillMax, ticked = 450, true
    Event()
    H.same({ #passes, drawn }, { 4, 1 }, "its trigger ticked: the pass draws")
end)

---------------------------------------------------------------- the skill a recipe asks for (FRV-359)

H.test("learn skill: a pattern's skill from the client's data, else an estimate from its bands, never above 300", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", SKILL_FILES)
    -- Pattern: Corehound Boots (17022) asks for Leatherworking 295: the Learn tab showed 310 (gray 335 - 25) until 1.99.6
    H.eq(FM.PatternSkill(17022, "Leatherworking"), 295, "Corehound Boots: 295")
    H.eq(FM.PatternSkill("19330", "Leatherworking"), 300, "Lava Belt: 300, by its key")
    H.eq(FM.PatternSkill(17022), 295, "no profession named: the data's")
    H.eq(FM.PatternSkill(17022, "Tailoring"), nil, "another profession's pattern: none")
    H.eq(FM.PatternSkill(4304, "Leatherworking"), nil, "not a pattern: none")
    local n, out = 0, 0
    for _, packed in pairs(FM.PATTERN_SKILL) do
        n = n + 1
        local skill = packed % 1000
        if skill < 1 or skill > FM.PROFESSION_MAX_SKILL or not FM.PATTERN_SKILL_LINES[math.floor(packed / 1000)] then out = out + 1 end
    end
    H.eq(out, 0, "every pattern asks for 1 to 300 of one of the eight professions")
    H.eq(n > 1500, true, "the patterns of the eight professions: " .. n)
    -- Mining's Blueprints (FRV-537): Rock Garden asks for Mining 140, Molten Foundry for 300
    H.same({ FM.PatternSkill(273097, "Mining"), FM.PatternSkill(273122, "Mining") }, { 140, 300 }, "Mining's Blueprints")
    H.eq(FM.PATTERN_SKILL_LINES[186], "Mining", "Mining's skill line")
    -- the estimate: as far under yellow as gray is over it
    H.eq(FM.EstimateLearnSkill(20853, 335), 295, "Corehound Boots (yellow 315, gray 335): 295")
    H.eq(FM.EstimateLearnSkill(1292975, 330), 300, "a Forever recipe (yellow 320, gray 330): 310 capped at 300")
    H.eq(FM.EstimateLearnSkill(99, 240), 200, "no bands, gray at 240: 40 under it")
    H.eq(FM.EstimateLearnSkill(20853, 345), 300, "the window's gray differs from the data: 40 under it, capped at 300")
    H.eq(FM.EstimateLearnSkill(99, 20), 1, "never under 1")
    H.eq(FM.EstimateLearnSkill(99, nil), nil, "nothing known: no estimate")
end)

-- A leatherworker at 290 (cap 300); Corehound Boots and a Forever recipe still to learn, each through a pattern on the
-- AH whose item the client has not loaded (its tooltip has no lines yet)
H.test("learn skill: an AH pattern not loaded yet asks for the data's skill, one the data lacks for a capped estimate", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "trade/sources/", "trade/SkillUpData.lua", "trade/SkillUp.lua" })
    FM.InitializeSavedData()
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 290, skillMax = 300, recipes = {
        ["Corehound Boots"] = { itemId = 16982, id = 20853, grayAt = 335, learned = false, reagents = { { id = 17012, n = 20 } } },
        ["Forever Thing"] = { itemId = 999002, id = 1292975, grayAt = 330, learned = false, reagents = { { id = 17012, n = 2 } } },
    } } } }
    FM.R().names["17022"] = "Pattern: Corehound Boots"
    FM.R().names["999001"] = "Pattern: Forever Thing"
    env.C_Item = { GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end }
    env.C_TooltipInfo = { GetItemByID = function() return { lines = {} } end }
    local s = FM.BuildSources()
    local boots = s.byKey["16982"].learnAll[1]
    H.same({ boots.kind, boots.key, boots.req, boots.est }, { "ah", "17022", 295, false }, "Corehound Boots: 295, known")
    local thing = s.byKey["999002"].learnAll[1]
    H.same({ thing.kind, thing.key, thing.req, thing.est }, { "ah", "999001", 300, true }, "the Forever recipe: estimated, 300")
    H.eq(#s.byKey["999002"].learn, 1, "300 is within the cap: learnable now")
end)

-- The Skill column of Learn takes the lowest skill of every way to learn the recipe, from a full pass
H.test("learn skill: the Skill column shows the lowest skill, a known one before an estimate of the same, a grey \"*\" on an estimate", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua",
        "scan/Ledger.lua", "trade/sources/", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/",
        "trade/SkillUpData.lua", "trade/SkillUp.lua", H.MARKET_TABLE })
    FM.InitializeSavedData()
    FM.VendorUnit = function() return nil end
    FM.SuffixUnknown = function() return false end
    FM.RunSliced = function(list, _, fn, done)
        for i, v in ipairs(list) do fn(v, i) end
        if done then done() end
    end
    local function Later(key, routes)
        return { key = key, learned = false, makes = 1, reagents = { { key = "783", n = 1 } }, recipe = "Recipe " .. key,
            prof = "LW", profName = "Leatherworking", char = "Tester", charName = "Tester", skillNow = 290, learnAll = routes,
            learn = {} }
    end
    local later = {
        Later("2300", { { kind = "ah", key = "9001", req = 295, est = true }, { kind = "trainer", req = 295, price = 100 } }),
        Later("2400", { { kind = "trainer", req = 300, price = 100 }, { kind = "ah", key = "9002", req = 285, est = true } }),
        Later("2500", { { kind = "ah", key = "17022", req = 295, est = false } }),
    }
    FM.BuildSources = function()
        FM.sources = { crafts = {}, byKey = {}, byChar = {}, me = "Tester", later = later, vendors = {}, profs = {} }
        return FM.sources
    end
    FM.R().last = { t = env.clock, fp = {} }
    FM.RequestPass("refresh")
    env.FlushTimers()
    H.eq(FM.trade.err, nil, "the pass ran through")
    local rows = {}
    for _, row in ipairs(FM.trade.learn or {}) do rows[row.key] = row end
    local skill = FM.TableUI.LEARN_COLUMNS[3]
    H.eq(skill.title, "Skill", "the Skill column")
    H.same({ rows["2300"].minSkill, rows["2300"].minSkillEst }, { 295, nil }, "the trainer's 295 beats the estimated 295")
    H.eq(skill.text(rows["2300"]), "|cFFFF5555295|r", "red: over your 290, no \"*\"")
    H.same({ rows["2400"].minSkill, rows["2400"].minSkillEst }, { 285, true }, "the estimated 285 is the lowest")
    H.eq(skill.text(rows["2400"]), "|cFFFFFFFF285|r|cFF9D9D9D*|r", "white: within your 290, a grey \"*\": an estimate")
    H.eq(Plain(skill.text(rows["2500"])), "295", "the pattern's own skill: no \"*\"")
end)

---------------------------------------------------------------- Learn's PPD (FRV-361, FRV-1144)

H.test("learn: PPD right before PPG and no PPG 7d; sorted by PPD, the most first, a row without PPD last both ways", function()
    local FM, _, Craft = LoadTable()
    local titles = {}
    for i, col in ipairs(FM.TableUI.TAB_BY_ID.learn.columns) do titles[i] = col.title end
    H.eq(table.concat(titles, ","), "Recipe,Character,Skill,Cost,Pays back,PPD,PPG,Where to get,Profession", "the columns")
    -- seconds a craft takes, by its spell: 10s, 2s, none known
    local secs = { [1] = 10, [2] = 2 }
    FM.CraftSeconds = function(c) return secs[c.spell] end
    local function Recipe(key, profit, spell, minSkill, buyers)
        local row = Craft(key, profit, 100)
        row.learned, row.craft.learned, row.craft.spell, row.minSkill = false, false, spell, minSkill
        row.buyersDay = buyers or 8 -- 3 sold a day
        return row
    end
    FM.trade = { learn = { Recipe("710", 500, 1, 100), Recipe("711", 300, 2, 100, 16), Recipe("712", 400, 3, 100),
        Recipe("713", nil, 1, 200), Recipe("714", -200, 1, 100) } }
    local function Order()
        local keys = {}
        for _, r in ipairs(FM.TableRowsOf("learn", "")) do keys[#keys + 1] = r.key end
        return table.concat(keys, ",")
    end
    H.eq(Order(), "711,710,714,712,713", "the most per day first (18s, 15s, -6s), the two without PPD last by Skill")
    local ppd = FM.TableUI.TAB_BY_ID.learn.columns[6]
    H.eq(Plain(ppd.text(FM.trade.learn[2])), Plain(FM.P1gText(1800 / (1 + 12 / 3600))), "6 a day at 3s, 12s of crafting")
    H.eq(Plain(ppd.text(FM.trade.learn[5])):sub(1, 1), "-", "a loss: with its minus")
    H.eq(Plain(ppd.text(FM.trade.learn[3])), "?", "no craft time: \"?\"")
    H.eq(Plain(ppd.text(FM.trade.learn[4])), "?", "no profit: \"?\"")
    -- a click on PPD: the most first again; a second click: the least first, the rows without PPD still last
    FM.TableUI.view.tab = "learn"
    FM.TableSortClick(6, false)
    H.eq(Order():sub(1, 11), "711,710,714", "PPD, the most first")
    FM.TableSortClick(6, false)
    local order = Order()
    H.eq(order:sub(1, 11), "714,710,711", "the least first")
    H.eq(order:sub(13), "712,713", "the rows without PPD last: " .. order)
end)

H.test("learn: a sort saved before 1.99.6 is dropped once for PPD, a sort chosen after it is kept", function()
    local FM = LoadTable()
    local s = FM.GetSettings()
    s.tableSort = { learn = { list = { { col = 6, desc = true } }, sig = "Recipe|Skill|Cost|Pays back|PPG|PPG 7d|Where to get|Profession|Character" } }
    local state = FM.TableSortOf("learn")
    H.same({ state.list[1].col, state.list[1].desc, state.list[2].col, state.list[2].desc }, { 6, true, 3, false },
        "the old sort dropped: PPD, the most first, then Skill")
    state.list = { { col = 4, desc = false } } -- Cost chosen after it
    H.eq(FM.TableSortOf("learn").list[1].col, 4, "kept")
end)

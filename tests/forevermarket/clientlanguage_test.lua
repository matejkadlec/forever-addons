-- ForeverMarket trade/Sources.lua on a client that is not English (FRV-433: Forever's realms have French, German,
-- Spanish, Russian and Portuguese players). Rules:
--   * a trainer's skill requirement names the profession in the client's language ("Lederverarbeitung 150", the
--     client's GetTrainerServiceSkillReq as ForeverArtisan Contacts saves it): matched by
--     C_TradeSkillUI.GetTradeSkillDisplayName of the profession's skill line, so its recipes are ways to learn
--   * a vendor's pattern is a recipe item by the client's data (FM.PATTERN_SKILL) or its item class 9
--     (C_Item.GetItemInfoInstant), not only by the English item type "Recipe"; "Already known" is the client's
--     ITEM_SPELL_KNOWN; the skill it asks for comes from the client's data by item ID, else from its requirement line
--     with the profession's name in the client's language ("Benötigt Lederverarbeitung (155)")
--   * the English names keep working on every client
-- A pattern is still found by its English name ("Pattern: ..."): the German name ("Muster: ...") is a later ticket's,
-- so the patterns below keep English names and everything else in German.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Sources.lua" }

-- the German client's names of the seven professions' skill lines
local GERMAN = { [165] = "Lederverarbeitung", [185] = "Kochkunst", [129] = "Erste Hilfe", [197] = "Schneiderei",
    [164] = "Schmiedekunst", [171] = "Alchemie", [202] = "Ingenieurskunst" }

-- A leatherworker with skill 160 (cap 225) on a German client: recipes by their German names, a trainer and a vendor
-- as Trade Contacts saved them there. vendorItems: the vendor's goods (default: the bracers' pattern)
local function Load(vendorItems, seenBy)
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    env.C_TradeSkillUI = { GetTradeSkillDisplayName = function(line) return GERMAN[line] end }
    env.ITEM_SPELL_KNOWN = "Bereits bekannt"
    local function Recipe(itemId) return { itemId = itemId, learned = false, reagents = { { id = 7392, n = 2 } } } end
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 160, skillMax = 225, recipes = {
        ["Grüne Welpenarmschienen"] = Recipe(7387), ["Lehrlingsset"] = Recipe(7390), ["Auktionsstiefel"] = Recipe(7391) } } } }
    local bracers = { itemId = 7451, type = "Rezept", name = "Pattern: Grüne Welpenarmschienen", priceCopper = 2520,
        requires = { "Benötigt Lederverarbeitung (155)" },
        tooltip = { "Pattern: Grüne Welpenarmschienen", "Benötigt Stufe 33", "Benutzen: Lehrt Euch, Grüne Welpenarmschienen herzustellen.",
            "Benötigt Lederverarbeitung (155)" } }
    env.ForeverArtisanContactsDB = { entries = {
        v1 = { kind = "vendor", name = "Händler Bob", zone = "Stadt", seenBy = seenBy, items = vendorItems or { bracers } },
        t1 = { kind = "trainer", name = "Lehrer Tom", zone = "Stadt", skills = {
            { name = "Lehrlingsset", skillReq = "Lederverarbeitung 100", priceCopper = 500, levelReq = 12, status = "available" },
            -- Enchanting is none of the seven: never a way to learn
            { name = "Rune", skillReq = "Verzauberkunst 1", priceCopper = 10, status = "available" } } },
    } }
    -- the item class of the vendor's goods: 9 = Recipe, 7 = Tradeskill
    env.C_Item = {
        GetItemInfoInstant = function(id)
            if id == 7451 or id == 7460 then return id, "Rezept", "Lederverarbeitung", "", 0, 9, 1 end
            if id == 7461 then return id, "Handwerkswaren", "Leder", "", 0, 7, 6 end
        end,
        GetItemInfo = function() return nil end,
        RequestLoadItemDataByID = function() end,
    }
    -- a pattern on the AH, its tooltip in German
    FM.R().names["9000"] = "Pattern: Auktionsstiefel"
    env.C_TooltipInfo = { GetItemByID = function(id)
        if id ~= 9000 then return nil end
        local lines = {}
        for i, text in ipairs({ "Pattern: Auktionsstiefel", "Benutzen: Lehrt Euch, Auktionsstiefel herzustellen.",
            "Benötigt Lederverarbeitung (160)" }) do lines[i] = { leftText = text } end
        return { lines = lines }
    end }
    return FM, env
end

-- Each way to learn a recipe by kind: { [kind] = route }
local function Routes(FM, product)
    local craft = FM.BuildSources().byKey[product]
    local out = {}
    for _, route in ipairs(craft and craft.learnAll or {}) do out[route.kind] = route end
    return out
end

H.test("client language: the professions' names in the client's language and in English (FRV-433)", function()
    local FM = Load()
    H.eq(FM.ProfessionOf("Lederverarbeitung"), "Leatherworking", "German")
    H.eq(FM.ProfessionOf("Erste Hilfe"), "First Aid", "two words")
    H.eq(FM.ProfessionOf("Leatherworking"), "Leatherworking", "English still")
    H.eq(FM.ProfessionOf("Verzauberkunst"), nil, "Enchanting is none of the seven")
    H.eq(FM.ProfessionOf(nil), nil, "nothing")
    -- a client without the function: the English names alone
    FM = H.LoadAddon("addons/ForeverMarket", FILES)
    H.eq(FM.ProfessionOf("Lederverarbeitung"), nil, "no display names known")
    H.eq(FM.ProfessionOf("Tailoring"), "Tailoring", "English")
end)

H.test("client language: a trainer's recipe whose requirement names the profession in German is a way to learn (FRV-433)", function()
    local route = Routes(Load(), "7390").trainer
    H.eq(route ~= nil, true, "the trainer's route")
    H.eq(route.req, 100, "its skill")
    H.eq(route.price, 500, "its price")
    H.eq(Load().VisitsKnown().trainers, true, "a trainer of the seven professions was seen")
end)

H.test("client language: a vendor's pattern by its item class, its German requirement line and Bereits bekannt (FRV-433)", function()
    local route = Routes(Load(), "7387").vendor
    H.eq(route ~= nil, true, "the vendor's route: item type Rezept, item class 9")
    H.eq(route.req, 155, "the skill from Benötigt Lederverarbeitung (155)")
    H.eq(route.prof, "Leatherworking", "its profession by ForeverMarket's name")
    H.eq(route.knownTo, nil, "nobody knows it")
    -- "Bereits bekannt" on another character's visit: a way for this one, marked as known to the visitor
    local known = { itemId = 7451, type = "Rezept", name = "Pattern: Grüne Welpenarmschienen", priceCopper = 2520,
        requires = { "Benötigt Lederverarbeitung (155)" }, tooltip = { "Pattern: Grüne Welpenarmschienen", "Bereits bekannt" } }
    route = Routes(Load({ known }, "Altchar-TestRealm"), "7387").vendor
    H.eq(route and route.knownTo, "Altchar", "known to the visitor")
    -- the skill from the client's data by item ID, whatever the line says
    local FM = Load()
    FM.PatternSkill = function(key, prof) return (key == "7451" and prof == "Leatherworking") and 150 or nil end
    H.eq(Routes(FM, "7387").vendor.req, 150, "the client's data first")
    -- an item of another class with a pattern's name is no pattern
    local leather = { itemId = 7461, type = "Handwerkswaren", name = "Pattern: Grüne Welpenarmschienen", priceCopper = 100,
        requires = { "Benötigt Lederverarbeitung (155)" } }
    H.eq(Routes(Load({ leather }), "7387").vendor, nil, "item class 7: no route")
end)

H.test("client language: a pattern on the AH asks for the skill its German line names (FRV-433)", function()
    local route = Routes(Load(), "7391").ah
    H.eq(route and route.req, 160, "Benötigt Lederverarbeitung (160)")
end)

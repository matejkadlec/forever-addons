-- ForeverFreeMarket trade/sources/ on a client that is not English (FRV-433: Forever's realms have French, German,
-- Spanish, Russian and Portuguese players). Rules:
--   * a trainer's skill requirement names the profession in the client's language ("Lederverarbeitung 150", the
--     client's GetTrainerServiceSkillReq as ForeverArtisan Contacts saves it): matched by
--     C_TradeSkillUI.GetTradeSkillDisplayName of the profession's skill line, so its recipes are ways to learn
--   * a vendor's pattern is a recipe item by the client's data (FM.PATTERN_SKILL) or its item class 9
--     (C_Item.GetItemInfoInstant), not only by the English item type "Recipe"; "Already known" is the client's
--     ITEM_SPELL_KNOWN; the skill it asks for comes from the client's data by item ID, else from its requirement line
--     with the profession's name in the client's language ("Benötigt Lederverarbeitung (155)")
--   * the English names keep working on every client
--   * FRV-458: a pattern is matched to its recipe by the spell its item ID teaches in the client's data
--     (trade/PatternData.lua: FM.PATTERN_SPELL, FM.PATTERN_RECIPE, FM.PATTERN_REP), never by its name: a vendor's
--     pattern, a pattern on the AH, a pattern QuestieDB names and a station's Blueprint are ways to learn with German
--     names ("Muster: ...", "Bauplan: ..."); a recipe ForeverArtisan does not list is built from the data and named by
--     the client (C_Spell.GetSpellName); the specialization and reputation a pattern asks for come from the data too
--     (the faction named by C_Reputation.GetFactionDataByID). The tests up to FRV-458's keep English pattern names and
--     no data: an item the data does not have is still found by its English name

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/sources/" }

-- the German client's names of the eight professions' skill lines (Mining since FRV-537)
local GERMAN = { [165] = "Lederverarbeitung", [185] = "Kochkunst", [129] = "Erste Hilfe", [197] = "Schneiderei",
    [164] = "Schmiedekunst", [171] = "Alchemie", [202] = "Ingenieurskunst", [186] = "Bergbau" }

-- A leatherworker with skill 160 (cap 225) on a German client: recipes by their German names, a trainer and a vendor
-- as Trade Contacts saved them there. vendorItems: the vendor's goods (default: the bracers' pattern)
local function Load(vendorItems, seenBy)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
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
            -- Enchanting is none of the eight: never a way to learn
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
    H.eq(FM.ProfessionOf("Bergbau"), "Mining", "Mining: a smelt's trainer names it (FRV-537)")
    H.eq(FM.ProfessionOf("Leatherworking"), "Leatherworking", "English still")
    H.eq(FM.ProfessionOf("Verzauberkunst"), nil, "Enchanting is none of the eight")
    H.eq(FM.ProfessionOf(nil), nil, "nothing")
    -- a client without the function: the English names alone
    FM = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    H.eq(FM.ProfessionOf("Lederverarbeitung"), nil, "no display names known")
    H.eq(FM.ProfessionOf("Tailoring"), "Tailoring", "English")
end)

H.test("client language: a trainer's recipe whose requirement names the profession in German is a way to learn (FRV-433)", function()
    local route = Routes(Load(), "7390").trainer
    H.eq(route ~= nil, true, "the trainer's route")
    H.eq(route.req, 100, "its skill")
    H.eq(route.price, 500, "its price")
    H.eq(Load().VisitsKnown().trainers, true, "a trainer of the eight professions was seen")
end)

H.test("client language: a vendor's pattern by its item class, its German requirement line and Bereits bekannt (FRV-433)", function()
    local route = Routes(Load(), "7387").vendor
    H.eq(route ~= nil, true, "the vendor's route: item type Rezept, item class 9")
    H.eq(route.req, 155, "the skill from Benötigt Lederverarbeitung (155)")
    H.eq(route.prof, "Leatherworking", "its profession by ForeverFreeMarket's name")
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

---------------------------------------------------------------- patterns by item ID (FRV-458)

local DATA_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/SkillUpData.lua", "trade/SkillUp.lua",
    "trade/PatternData.lua", "trade/sources/", "trade/RequirementData.lua", "scan/Snapshot.lua", "trade/QuestieVendors.lua" }

-- the German client's names of the recipe spells the patterns below teach
local SPELLS = { [9202] = "Grüne Welpenarmschienen", [9195] = "Dunkle Lederhose", [10509] = "Schildkrötenschuppenhandschuhe",
    [10560] = "Wolfskopfhelm", [20853] = "Kernhundstiefel", [1263031] = "Gerbregal" }

-- A leatherworker at 240 (cap 300) on a German client with the client's pattern data: ForeverArtisan lists its recipes by
-- their German names with their spells; a vendor (Händler Bob) sells the bracers' pattern (7451), the Corehound Boots'
-- (17022, Tribal, Thorium Brotherhood Friendly) and Turtle Scale Gloves' (8385, a recipe ForeverArtisan does not list),
-- all named in German; the AH lists the leggings' pattern (7449) and the Tanning Rack's Blueprint (273096); QuestieDB
-- names a vendor of Wolfshead Helm's pattern (8389). The client's tooltips are German and never name a recipe in English
local function LoadGerman()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", DATA_FILES)
    FM.InitializeSavedData()
    env.GetLocale = function() return "deDE" end
    env.C_TradeSkillUI = { GetTradeSkillDisplayName = function(line) return GERMAN[line] end }
    env.ITEM_SPELL_KNOWN = "Bereits bekannt"
    env.C_Spell = { GetSpellName = function(spell) return SPELLS[spell] end }
    env.C_Reputation = { GetFactionDataByID = function(id) return id == 59 and { factionID = 59, name = "Thoriumbruderschaft" } or nil end }
    local function Recipe(id, itemId, extra)
        local r = { id = id, itemId = itemId, learned = false, reagents = { { id = 4234, n = 2 } } }
        for k, v in pairs(extra or {}) do r[k] = v end
        return r
    end
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 240, skillMax = 300, recipes = {
        ["Grüne Welpenarmschienen"] = Recipe(9202, 7386),
        ["Dunkle Lederhose"] = Recipe(9195, 7373),
        ["Wolfskopfhelm"] = Recipe(10560, 8202),
        ["Kernhundstiefel"] = Recipe(20853, 16982),
        -- the Tanning Rack's Camping recipe (its Blueprint teaches it) and a learned craft that needs the rack
        ["Gerbregal"] = Recipe(1263031, 279941, { group = "Lager", name = "Gerbregal" }),
        ["Leichtes Rüstungsset"] = Recipe(2152, 2304, { learned = true, tools = { { name = "Gerbregal" } } }),
    } } } }
    local function Pattern(itemId, name, req)
        return { itemId = itemId, type = "Rezept", name = name, priceCopper = 2520, requires = { "Benötigt Lederverarbeitung (" .. req .. ")" },
            tooltip = { name, "Benutzen: Lehrt Euch, etwas herzustellen.", "Benötigt Lederverarbeitung (" .. req .. ")" } }
    end
    env.ForeverArtisanContactsDB = { entries = { v1 = { kind = "vendor", name = "Händler Bob", zone = "Stadt", items = {
        Pattern(7451, "Muster: Grüne Welpenarmschienen", 165),
        Pattern(17022, "Muster: Kernhundstiefel", 295),
        Pattern(8385, "Muster: Schildkrötenschuppenhandschuhe", 180),
    } } } }
    FM.R().names["7449"] = "Muster: Dunkle Lederhose"
    FM.R().names["273096"] = "Bauplan: Gerbregal"
    env.C_Item = {
        GetItemInfoInstant = function(id) return id, "Rezept", "Lederverarbeitung", "", 0, 9, 1 end,
        GetItemInfo = function() return nil end,
        IsItemDataCachedByID = function() return true end,
        RequestLoadItemDataByID = function() end,
    }
    -- German tooltips: a pattern's name and its German use line only
    env.C_TooltipInfo = { GetItemByID = function(id)
        local name = FM.R().names[tostring(id)]
        if not name then return nil end
        return { lines = { { leftText = name }, { leftText = "Benutzen: Lehrt Euch, etwas herzustellen." } } }
    end }
    -- QuestieDB: the helm's pattern (English names, as QuestieDB has them) and its vendor
    local items = { [8389] = { class = 9, subClass = 1, name = "Pattern: Wolfshead Helm", vendors = { 7852 } } }
    local npcs = { [7852] = { name = "Pratt McGrubben", friendlyToFaction = "A", spawns = { [357] = { { 30.63, 42.71 } } } } }
    local function Entity(rows)
        return setmetatable({ GetAllIds = function() return { 8389 } end }, { __index = function(_, field)
            return function(id) return rows[id] and rows[id][field] end
        end })
    end
    env.LibQuestieDB = { RequireContract = function(n) return n >= 1 and n <= 4 end, Item = Entity(items), Npc = Entity(npcs) }
    env.UnitFactionGroup = function() return "Alliance", "Alliance" end
    return FM, env
end

-- The sources once QuestieDB was read (its read runs in slices and starts with the first build)
local function GermanSources(FM, env)
    FM.BuildSources()
    env.FlushTimers()
    return FM.BuildSources()
end

local function RoutesOf(craft)
    local out = {}
    for _, route in ipairs(craft and craft.learnAll or {}) do out[route.kind] = route end
    return out
end

H.test("client language: a vendor's German pattern is a way to learn by its item ID, skill, spec and reputation from the data (FRV-458)", function()
    local FM, env = LoadGerman()
    local byKey = GermanSources(FM, env).byKey
    local route = RoutesOf(byKey["7386"]).vendor
    H.eq(route ~= nil, true, "Muster: Grüne Welpenarmschienen teaches spell 9202, ForeverArtisan's Grüne Welpenarmschienen")
    H.same({ route.req, route.prof, route.pattern, route.spell, route.spec, route.repReq, route.rep },
        { 165, "Leatherworking", "7451", 9202, nil, nil, nil }, "skill 165 from the data, no spec, no reputation")
    route = RoutesOf(byKey["16982"]).vendor
    H.eq(route ~= nil, true, "Muster: Kernhundstiefel")
    H.same({ route.req, route.spec, route.rep }, { 295, "Tribal", true }, "Tribal by its spell, a reputation")
    H.same(route.repReq, { faction = "Thoriumbruderschaft", standing = 5 }, "Thorium Brotherhood Friendly, named by the client")
    H.same(FM.CraftRep(byKey["16982"]), { faction = "Thoriumbruderschaft", standing = 5 }, "the row tooltips' reputation")
end)

H.test("client language: a recipe ForeverArtisan does not list is built from the data of a German vendor pattern (FRV-458)", function()
    local FM, env = LoadGerman()
    local craft = GermanSources(FM, env).byKey["8187"]
    H.eq(craft ~= nil, true, "Schildkrötenschuppenhandschuhe is a recipe to learn")
    H.same({ craft.recipe, craft.learned, craft.makes, craft.fromPattern, craft.spell },
        { "Schildkrötenschuppenhandschuhe", false, 1, true, 10509 }, "named by the client, from spell 10509's data")
    local keys = {}
    for i, g in ipairs(craft.reagents) do keys[i] = { g.key, g.n } end
    H.same(keys, { { "4304", 6 }, { "8167", 8 }, { "8343", 1 } }, "its materials by item ID")
    H.eq(RoutesOf(craft).vendor and RoutesOf(craft).vendor.req, 180, "Händler Bob's pattern, skill 180")
end)

H.test("client language: a German pattern on the AH and a QuestieDB pattern are ways to learn by item ID (FRV-458)", function()
    local FM, env = LoadGerman()
    local byKey = GermanSources(FM, env).byKey
    local route = RoutesOf(byKey["7373"]).ah
    H.same(route and { route.key, route.req }, { "7449", 140 }, "Muster: Dunkle Lederhose on the AH, skill 140 from the data")
    route = RoutesOf(byKey["8202"]).vendor
    H.same(route and { route.unvisited, route.pattern, route.req, route.npc }, { true, "8389", 215, "Pratt McGrubben" },
        "QuestieDB's vendor of the helm's pattern, matched by spell 10560 to Wolfskopfhelm")
end)

H.test("client language: a station's German Blueprint is a way to learn and gives the station's skill (FRV-458)", function()
    local FM, env = LoadGerman()
    local byKey = GermanSources(FM, env).byKey
    local route = RoutesOf(byKey["279941"]).ah
    H.same(route and { route.key, route.req }, { "273096", 125 }, "Bauplan: Gerbregal on the AH teaches the rack's recipe")
    local station = byKey["2304"].stations[1]
    H.same({ station.name, station.spell }, { "Gerbregal", 1263031 }, "the craft's station and its recipe's spell")
    H.eq(FM.StationSkill(station), 125, "the skill to place it: its Blueprint's, found by spell, not by \"Blueprint: <name>\"")
end)

H.test("client language: a pattern the data does not have is still found by its English name (FRV-458)", function()
    local FM, env = LoadGerman()
    FM.R().names["999001"] = "Pattern: Dunkle Lederhose"
    FM.R().names["7449"] = nil
    local route = RoutesOf(GermanSources(FM, env).byKey["7373"]).ah
    H.eq(route and route.key, "999001", "the English name names ForeverArtisan's recipe")
    -- one that teaches another spell of the same name is no way for it (two recipes named Turtle Scale Gloves)
    FM, env = LoadGerman()
    FM.PATTERN_SPELL[999002] = 439118
    FM.R().names["999002"] = "Muster: Dunkle Lederhose"
    FM.R().names["7449"] = nil
    SPELLS[439118] = "Dunkle Lederhose"
    route = RoutesOf(GermanSources(FM, env).byKey["7373"]).ah
    SPELLS[439118] = nil
    H.eq(route, nil, "spell 439118 is not ForeverArtisan's 9195")
end)

---------------------------------------------------------------- formats with positions and vendors' sentences (FRV-909)

H.test("client language: a format string as a pattern, its values by their positions (FRV-909)", function()
    local FM = Load()
    H.same({ FM.FormatPattern("Requires %s - %s") }, { "^Requires (.+) %- (.+)$", { 1, 2 } }, "in order")
    H.same({ FM.FormatPattern("%2$s (von %1$s) 100%%.") }, { "^(.+) %(von (.+)%) 100%%%.$", { 2, 1 } }, "positions, a percent sign")
    H.same({ FM.FormatPattern("%d x %s") }, { "^(%d+) x (.+)$", { 1, 2 } }, "a number")
    H.eq(FM.FormatPattern("No value"), nil, "no value in it")
    H.eq(FM.FormatPattern(nil), nil, "no text")
    -- the German client's line of a sold auction
    local pattern = FM.FormatPattern("Es wurde ein Käufer für Eure Auktion gefunden: %1$s")
    H.eq(("Es wurde ein Käufer für Eure Auktion gefunden: Kupferbarren"):match(pattern), "Kupferbarren", "the item sold")
end)

H.test("client language: the reputation a pattern asks for, by the client's own format (FRV-909)", function()
    local FM, env = Load()
    env.ITEM_REQ_REPUTATION = "Требуется: %2$s со стороны %1$s"
    env.FACTION_STANDING_LABEL5, env.FACTION_STANDING_LABEL6 = "Дружелюбие", "Уважение"
    H.same({ FM.RepOfLines({ "Требуется: Уважение со стороны Кирин-Тор" }) }, { { faction = "Кирин-Тор", standing = 6 } },
        "the Russian format names the standing first")
    FM, env = Load()
    env.ITEM_REQ_REPUTATION = "Requiere %s: %s"
    env.FACTION_STANDING_LABEL5 = "Amistoso"
    H.same({ FM.RepOfLines({ "Requiere Kirin Tor: Amistoso" }) }, { { faction = "Kirin Tor", standing = 5 } }, "Spanish")
    FM = Load() -- no format told: the English one
    H.same({ FM.RepOfLines({ "Requires Kirin Tor - Friendly" }) }, { { faction = "Kirin Tor", standing = 5 } }, "English")
end)

H.test("client language: a vendor's own reputation line in the realms' languages (FRV-909)", function()
    local FM, env = Load()
    H.same({ FM.RepOfLines({ "Erfordert einen freundlichen Ruf bei dieser Fraktion." }) }, { [2] = 5 }, "the vendor's faction, not named: Friendly")
    H.same({ FM.RepOfLines({ "Requires Honored with this faction." }) }, { [2] = 6 }, "English by its pattern, as before")
    -- a sentence that names its faction: by the client's name of it
    local magram
    for sentence, what in pairs(FM.TradeSources.REP_SENTENCES) do
        H.eq(type(what) == "number" and what >= 5 and what <= 8 or type(what) == "table" and what[1] >= 5 and what[1] <= 8
            and (what[2] == 92 or what[2] == 93), true, sentence .. ": a standing, and a faction it names")
        if type(what) == "table" and what[1] == 6 and what[2] == 93 then magram = magram or sentence end
    end
    H.same({ FM.RepOfLines({ magram }) }, { [2] = 6 }, "the client does not name the faction: one without a name")
    env.C_Reputation = { GetFactionDataByID = function(id) return id == 93 and { name = "Magramklan" } or nil end }
    H.same({ FM.RepOfLines({ magram }) }, { { faction = "Magramklan", standing = 6, vendor = true } }, "Honored with it, this vendor's condition")
end)

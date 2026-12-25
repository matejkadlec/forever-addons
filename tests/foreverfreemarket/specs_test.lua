-- ForeverFreeMarket trade/Sources.lua: specializations of Leatherworking (FRV-110) and Blacksmithing (FRV-536).
-- Rules:
--   * a recipe still to learn that needs a specialization (Leatherworking's Dragonscale, Elemental, Tribal) is gone for
--     a character with another one, and kept but marked (craft.specNeed) for a character without any: Craft and Learn
--     show it with "Requires X specialization", Picks never plans it (trade/Picks.lua)
--   * Blacksmithing chooses twice: Armorsmith or Weaponsmith, then, for a Weaponsmith only, one Master (Swordsmith,
--     Hammersmith, Axesmith). An Armorsmith's Weaponsmith and Master plans are gone; a Weaponsmith without a Master
--     sees the three Masters' plans marked; a Master the other two Masters' gone
--   * with its own specialization a recipe is as before (no mark); recipes without one are as before for everybody;
--     a learned recipe always stays
--   * which recipe needs which: its vendor pattern's lines or its AH pattern's tooltip ("Requires Tribal
--     Leatherworking"), else what its pattern asks for in the WoW: Forever client's data (FM.PATTERN_ABILITY, by the
--     recipe's spell ID), else the four recipes only a specialization's trainer teaches
--   * the character's specializations are their spells (C_SpellBook.IsSpellKnown 10656 / 10658 / 10660 and 9788 / 9787 /
--     17039 / 17040 / 17041); learning one (SPELLS_CHANGED) makes a new plan, the tabs follow without a /reload
--   * they are saved per character (R.charInfo specs) for its recipes while another one is logged in; the lwSpec an
--     earlier version saved is read as the same set
-- Whether the client answers C_SpellBook.IsSpellKnown like this for the specialization spells is the in-game test's.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Characters.lua",
    "trade/PatternData.lua", "trade/Sources.lua" }
local SPELL = { Dragonscale = 10656, Elemental = 10658, Tribal = 10660,
    Armorsmith = 9788, Weaponsmith = 9787, Swordsmith = 17039, Hammersmith = 17040, Axesmith = 17041 }

-- Recipes by product: spell = the recipe's spell ID (ForeverArtisan's id)
local DEVILSAUR = "15063"  -- Devilsaur Gauntlets, Tribal (19084)
local BLACK_DS = "15050"   -- Black Dragonscale Breastplate, Dragonscale (19085)
local VOLCANIC = "15054"   -- Volcanic Leggings, Elemental (19059)
local RUGGED = "15564"     -- Rugged Armor Kit, no specialization (19058)
local LEARNED_DS = "8347"  -- Dragonscale Gauntlets, Dragonscale (10619), already learned
local LATER_TRIBAL = "15062" -- Devilsaur Leggings, Tribal (19097), at a higher skill only
local VENDOR_SPEC = "9001" -- a recipe the table does not know; its vendor pattern says Elemental
local AH_SPEC = "9002"     -- the same, its pattern on the AH says Dragonscale

-- A leatherworker at 260 of 275 with these recipes; spec = the specialization the character knows (nil: none)
local function Load(spec)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    local function Recipe(itemId, id, learned) return { itemId = tonumber(itemId), id = id, learned = learned or false,
        reagents = { { id = 4304, n = 2 } } } end
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 260, skillMax = 275, recipes = {
        ["Devilsaur Gauntlets"] = Recipe(DEVILSAUR, 19084),
        ["Black Dragonscale Breastplate"] = Recipe(BLACK_DS, 19085),
        ["Volcanic Leggings"] = Recipe(VOLCANIC, 19059),
        ["Rugged Armor Kit"] = Recipe(RUGGED, 19058),
        ["Dragonscale Gauntlets"] = Recipe(LEARNED_DS, 10619, true),
        ["Devilsaur Leggings"] = Recipe(LATER_TRIBAL, 19097),
        ["Vendor Spec Vest"] = Recipe(VENDOR_SPEC, 900001),
        ["Auction Spec Helm"] = Recipe(AH_SPEC, 900002),
    } } } }
    -- the ways to learn them: a trainer for the four at 260 and below, a pattern at 290 for the leggings
    local skills = {}
    for _, name in ipairs({ "Devilsaur Gauntlets", "Black Dragonscale Breastplate", "Volcanic Leggings", "Rugged Armor Kit" }) do
        skills[#skills + 1] = { name = name, skillReq = "Leatherworking 250", priceCopper = 500, status = "available" }
    end
    local leggings = { itemId = 15772, type = "Recipe", name = "Pattern: Devilsaur Leggings", priceCopper = 9000,
        requires = { "Requires Tribal Leatherworking", "Requires Leatherworking (290)" }, tooltip = { "Pattern: Devilsaur Leggings" } }
    local vest = { itemId = 9101, type = "Recipe", name = "Pattern: Vendor Spec Vest", priceCopper = 4000,
        requires = { "Requires Elemental Leatherworking", "Requires Leatherworking (250)" }, tooltip = { "Pattern: Vendor Spec Vest" } }
    env.ForeverArtisanContactsDB = { entries = {
        t1 = { kind = "trainer", name = "Trainer Tom", zone = "Town", skills = skills },
        v1 = { kind = "vendor", name = "Vendor Bob", zone = "Town", items = { leggings, vest } },
    } }
    -- the helm's pattern on the AH, its tooltip naming Dragonscale
    FM.R().names["9102"] = "Pattern: Auction Spec Helm"
    env.C_Item = { GetItemInfo = function(id) return "item " .. id end, RequestLoadItemDataByID = function() end }
    env.C_TooltipInfo = { GetItemByID = function(id)
        if id ~= 9102 then return { lines = {} } end
        return { lines = { { leftText = "Pattern: Auction Spec Helm" }, { leftText = "Requires Dragonscale Leatherworking" },
            { leftText = "Requires Leatherworking (255)" } } }
    end }
    env.known = { [SPELL[spec] or 0] = true }
    env.C_SpellBook = { IsSpellKnown = function(id) return env.known[id] == true end }
    return FM, env
end

-- The craft of a product, from the crafts or the recipes for later; nil when it is gone
local function Craft(sources, key)
    if sources.byKey[key] then return sources.byKey[key] end
    for _, craft in ipairs(sources.later) do
        if craft.key == key then return craft end
    end
    return nil
end

H.test("specializations: without one, every recipe stays and the specialization ones are marked", function()
    local FM = Load(nil)
    local s = FM.BuildSources()
    H.eq(next((FM.CharacterSpecs())), nil, "no specialization")
    H.eq(Craft(s, DEVILSAUR).specNeed, "Tribal", "a Tribal recipe: marked Tribal")
    H.eq(Craft(s, BLACK_DS).specNeed, "Dragonscale", "a Dragonscale one")
    H.eq(Craft(s, VOLCANIC).specNeed, "Elemental", "an Elemental one")
    H.eq(s.byKey[LATER_TRIBAL], nil, "the leggings: no craft row (290 is over the cap of 275)")
    H.eq(Craft(s, LATER_TRIBAL).specNeed, "Tribal", "a recipe for a higher skill (Learn only) is marked too")
    H.eq(Craft(s, RUGGED).specNeed, nil, "a recipe without a specialization: no mark")
    H.eq(Craft(s, RUGGED).spec, nil, "and none needed")
    H.eq(next(s.specs), nil, "the sources know there is none")
end)

H.test("specializations: with Tribal, its recipes are as before and the other two specializations' are gone", function()
    local FM = Load("Tribal")
    local s = FM.BuildSources()
    H.eq(FM.CharacterSpecs()[SPELL.Tribal], true, "Tribal")
    H.eq(Craft(s, DEVILSAUR) ~= nil, true, "the Tribal recipe stays")
    H.eq(Craft(s, DEVILSAUR).specNeed, nil, "without a mark")
    H.eq(Craft(s, LATER_TRIBAL).specNeed, nil, "the Tribal one for later too")
    H.eq(Craft(s, BLACK_DS), nil, "the Dragonscale recipe is gone")
    H.eq(Craft(s, VOLCANIC), nil, "the Elemental recipe is gone")
    H.eq(Craft(s, VENDOR_SPEC), nil, "the vendor pattern that says Elemental is gone")
    H.eq(Craft(s, AH_SPEC), nil, "the AH pattern that says Dragonscale is gone")
    H.eq(Craft(s, RUGGED).specNeed, nil, "a recipe without a specialization stays as it was")
    H.eq(Craft(s, LEARNED_DS) ~= nil, true, "a learned recipe always stays")
end)

H.test("specializations: each of the three keeps only its own recipes", function()
    local own = { Dragonscale = { BLACK_DS, AH_SPEC }, Elemental = { VOLCANIC, VENDOR_SPEC }, Tribal = { DEVILSAUR, LATER_TRIBAL } }
    for spec, keys in pairs(own) do
        local s = Load(spec).BuildSources()
        for other, otherKeys in pairs(own) do
            for _, key in ipairs(otherKeys) do
                if other == spec then
                    H.eq(Craft(s, key) and Craft(s, key).specNeed, nil, spec .. ": its own " .. key .. " stays unmarked")
                else
                    H.eq(Craft(s, key), nil, spec .. ": the " .. other .. " recipe " .. key .. " is gone")
                end
            end
        end
        H.eq(Craft(s, RUGGED) ~= nil, true, spec .. ": the recipe without a specialization stays")
    end
end)

H.test("specializations: a pattern's own line names it, before the client data's table", function()
    local FM = Load(nil)
    local s = FM.BuildSources()
    H.eq(Craft(s, VENDOR_SPEC).specNeed, "Elemental", "the vendor pattern's saved line")
    H.eq(Craft(s, AH_SPEC).specNeed, "Dragonscale", "the AH pattern's tooltip")
    H.eq(FM.RecipeSpec(19084), "Tribal", "the table: Devilsaur Gauntlets")
    H.eq(FM.RecipeSpec(10650), "Dragonscale", "Dragonscale Breastplate, taught by the Dragonscale trainers")
    H.eq(FM.RecipeSpec(10632), "Elemental", "Helm of Fire, by the Elemental trainers")
    H.eq(FM.RecipeSpec(10647), "Tribal", "Feathered Breastplate, by the Tribal trainers")
    H.eq(FM.RecipeSpec(19058), nil, "Rugged Armor Kit needs none")
    -- FRV-536: Blacksmithing's, from the same data; Engineering's two are not read yet (FRV-549)
    H.eq(FM.RecipeSpec(16660), "Armorsmith", "Dawnbringer Shoulders, whose second pattern asks for nothing")
    H.eq(FM.RecipeSpec(16995), "Weaponsmith", "Heartseeker")
    H.eq(FM.RecipeSpec(16994), "Master Axesmith", "Arcanite Reaper")
    H.eq(FM.RecipeSpec(23078), nil, "Goblin Jumper Cables XL: Goblin Engineer is no specialization read here")
end)

-- The looks after a changed reading
local function Settle(env)
    for _ = 1, 5 do env.FlushTimers() end
end

H.test("specializations: spells sent again by a layer swap or a loading screen are no change (FRV-633)", function()
    local FM, env = Load("Tribal")
    local sources = FM.BuildSources()
    local plans = 0
    FM.DataMoved = function(why) plans = plans + (why == "spec" and 1 or 100) end
    FM.trade = { t = 1 }
    local version = FM.specVersion or 0
    local looks = {} -- one timer at a time: the spells come back between two looks
    env.C_Timer.After = function(_, fn) looks[#looks + 1] = fn end
    for _, event in ipairs({ "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" }) do
        env.known[SPELL.Tribal] = nil -- none known for a moment
        env.FireEvent("SPELLS_CHANGED")
        env.FireEvent(event)
        H.eq(FM.SettledSpecs()[SPELL.Tribal], true, event .. ": Tribal counts on")
        H.same({ select(2, FM.SettledSpecs()) }, { { SPELL.Tribal } }, "and is what a logout now would save")
        table.remove(looks, 1)() -- the second look still finds none
        env.known[SPELL.Tribal] = true
        env.FireEvent("SPELLS_CHANGED")
        while looks[1] do table.remove(looks, 1)() end
        H.same({ plans, FM.specVersion or 0 }, { 0, version }, event .. ": no new plan, the rows stay")
    end
    H.eq(FM.sources == nil or FM.sources == sources, true, "the recipes are not read again for it")
end)

H.test("specializations: a session starts with those saved for the character", function()
    local FM, env = Load(nil)
    env.UnitGUID = function() return "Player-1-0000000A" end
    FM.R().charInfo[FM.PlayerName()] = { guid = "Player-1-0000000A", specs = { SPELL.Tribal } }
    local plans = 0
    FM.DataMoved = function(why) plans = plans + (why == "spec" and 1 or 100) end
    FM.trade = { t = 1 }
    H.eq(FM.SettledSpecs()[SPELL.Tribal], true, "the spells are not loaded yet: Tribal as saved")
    env.known[SPELL.Tribal] = true
    Settle(env)
    H.eq(plans, 0, "the spells came: nothing changed")
    env.known[SPELL.Tribal] = nil
    env.FireEvent("SPELLS_CHANGED")
    Settle(env)
    H.same({ plans, next((FM.SettledSpecs())) }, { 1 }, "unlearned for good: a change of the data")
end)

H.test("specializations: learning one at the trainer is a change of the data, other spell changes are none", function()
    local FM, env = Load(nil)
    FM.BuildSources()
    local plans = 0
    FM.DataMoved = function(why) plans = plans + (why == "spec" and 1 or 100) end
    FM.trade = { t = 1 }
    env.FireEvent("SPELLS_CHANGED")
    H.eq(plans, 0, "a spell change that is no specialization: nothing")
    env.known[SPELL.Tribal] = true
    env.FireEvent("SPELLS_CHANGED")
    H.eq(plans, 0, "one reading does not count yet (FRV-633)")
    Settle(env)
    H.eq(plans, 1, "Tribal learned: a change of the data, the tabs follow with Auto-refresh on")
    env.FireEvent("SPELLS_CHANGED")
    Settle(env)
    H.eq(plans, 1, "once")
    local s = FM.BuildSources()
    H.eq(Craft(s, BLACK_DS), nil, "the next build has Tribal's recipes only")
end)

---------------------------------------------------------------- Blacksmithing (FRV-536)
-- One recipe of each specialization by product: its real recipe spell, so FM.PATTERN_ABILITY names what it needs
local SMITH = {
    Armorsmith = { "12631", 16655, "Fiery Plate Gauntlets" },
    Weaponsmith = { "12783", 16995, "Heartseeker" },
    Swordsmith = { "12797", 16992, "Frostguard" },
    Hammersmith = { "12794", 16993, "Masterwork Stormhammer" },
    Axesmith = { "12784", 16994, "Arcanite Reaper" },
}
local PLAIN = "12405" -- Thorium Armor (16642): no specialization

-- A blacksmith at 300 with a trainer for all six; known = the specializations its spellbook holds, learned = the
-- recipe it knows already
local function Smith(known, learned)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    local recipes, skills = {}, {}
    local function Add(itemId, spell, name)
        recipes[name] = { itemId = tonumber(itemId), id = spell, learned = name == learned, reagents = { { id = 12359, n = 4 } } }
        skills[#skills + 1] = { name = name, skillReq = "Blacksmithing 285", priceCopper = 500, status = "available" }
    end
    for _, r in pairs(SMITH) do Add(r[1], r[2], r[3]) end
    Add(PLAIN, 16642, "Thorium Armor")
    env.ForeverArtisanBlacksmithingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 300, skillMax = 300, recipes = recipes } } }
    env.ForeverArtisanContactsDB = { entries = { t1 = { kind = "trainer", name = "Trainer Tom", zone = "Town", skills = skills } } }
    env.C_Item = { GetItemInfo = function(id) return "item " .. id end, RequestLoadItemDataByID = function() end }
    env.known = {}
    for _, name in ipairs(known) do env.known[SPELL[name]] = true end
    env.C_SpellBook = { IsSpellKnown = function(id) return env.known[id] == true end }
    return FM, env
end

-- What became of each specialization's recipe: "marked" (specNeed), "free" (no mark) or "gone", in a fixed order
local function Fates(s)
    local out = {}
    for _, name in ipairs({ "Armorsmith", "Weaponsmith", "Swordsmith", "Hammersmith", "Axesmith" }) do
        local craft = Craft(s, SMITH[name][1])
        out[#out + 1] = not craft and "gone" or craft.specNeed and "marked" or "free"
    end
    return table.concat(out, " ")
end

H.test("specializations: a blacksmith's plans follow both choices, Armorsmith or Weaponsmith and then a Master", function()
    local cases = {
        -- chosen, the fate of the Armorsmith, Weaponsmith, Swordsmith, Hammersmith and Axesmith plan
        { {}, "marked marked marked marked marked", "no choice yet" },
        { { "Armorsmith" }, "free gone gone gone gone", "an Armorsmith: no Weaponsmith and no Master plan" },
        { { "Weaponsmith" }, "gone free marked marked marked", "a Weaponsmith without a Master: the three Masters' marked" },
        { { "Weaponsmith", "Axesmith" }, "gone free gone gone free", "a Master Axesmith: the other two Masters' gone" },
        { { "Swordsmith" }, "gone free free gone gone", "a Master is a Weaponsmith, also when only its own spell is read" },
    }
    for _, case in ipairs(cases) do
        local s = Smith(case[1]).BuildSources()
        H.eq(Fates(s), case[2], case[3])
        H.eq(Craft(s, PLAIN) ~= nil and Craft(s, PLAIN).spec, nil, case[3] .. ": a plan without a specialization stays as it was")
    end
end)

H.test("specializations: the mark names the one needed in full, a learned plan always stays", function()
    local FM = Smith({})
    local s = FM.BuildSources()
    H.eq(Craft(s, SMITH.Armorsmith[1]).specNeed, "Armorsmith", "Armorsmith")
    H.eq(Craft(s, SMITH.Axesmith[1]).specNeed, "Master Axesmith", "a Master")
    H.eq(FM.SpecFullName("Master Axesmith"), "Master Axesmith", "Picks' reason: the specialization's own name")
    H.eq(FM.SpecFullName("Tribal"), "Tribal Leatherworking", "Leatherworking's with the profession")
    s = Smith({ "Armorsmith" }, "Arcanite Reaper").BuildSources()
    H.eq(Fates(s), "free gone gone gone free", "an Armorsmith who knows Arcanite Reaper keeps it")
end)

H.test("specializations: another character's are saved, and an earlier version's lwSpec is read as the same set", function()
    local FM, env = Smith({ "Swordsmith" })
    env.UnitGUID = function() return "Player-1-0000000A" end
    FM.PlayerName() -- the character's key and record
    env.FireEvent("PLAYER_LOGOUT")
    local info = FM.R().charInfo[FM.PlayerName()]
    H.eq(type(info) == "table" and table.concat(info.specs or {}, ","), "9787,17039", "saved at logout: Weaponsmith and its Master")
    local set = FM.SavedSpecs(info)
    H.eq(set[SPELL.Weaponsmith] and set[SPELL.Swordsmith], true, "read back")
    H.eq(set[SPELL.Armorsmith], nil, "and nothing else")
    -- the field of 1.99 to 1.160, read only
    H.eq(FM.SavedSpecs({ lwSpec = "Tribal" })[SPELL.Tribal], true, "Tribal as saved until 1.161")
    H.eq(next(FM.SavedSpecs({ lwSpec = "" })), nil, "none")
    H.eq(type(FM.SavedSpecs({ lwSpec = "" })), "table", "but known to be none")
    H.eq(FM.SavedSpecs({ level = 40 }), nil, "never saved: not known")
    H.eq(next(FM.SavedSpecs({ lwSpec = "Tribal", specs = {} })), nil, "once specs is saved, the old field no longer counts")
end)

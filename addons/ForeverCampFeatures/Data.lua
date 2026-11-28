local _, ns = ...

-- Every camp object of WoW: Forever's camping (client 1.60.1), see docs/forever-api-notes.md, Camping.
-- Names, item IDs and recipe spell IDs: the "Camping" section of each profession window on live Forever (the
-- gathering professions' items have no known IDs yet). Durations: the camping wiki says every object stays
-- 15 minutes (not yet verified in game: /fcf debug objects prints each placement spell's own text).
--
-- key: stable short name used in the saved data and in shared messages (never change or reuse one)
-- name: the English object name (the client's own name comes from the recipe, item and placement spell)
-- priority: 1 (highest) to 3 (lowest), fixed, not a setting (FRV-263): it orders the alerts on the screen and in the
-- chat and picks the TomTom arrow's target. By the profession's camp tier in ForeverArtisan_Camping (skill 300 = 1,
-- 140 = 2, 20 = 3; the features a recipe needs nearby are all 300); the campfires: Basic and Journeyman 3, Expert 2
-- item: the camp item that places the object; recipe: the recipe spell that crafts that item (crafting it is no placement)
-- kit: the item is a kit named "... Kit", so its item name is not the object's name
-- probes: recipes known to need the object nearby, tried before the profession window was opened once
-- worldTwin: a permanent world object has the same name (city anvils), so neither the in-range check nor the hover
-- can tell them apart: such an object is only found through placements and shared reports

local DURATION = 15 * 60

ns.OBJECT_DURATION = DURATION

ns.PROFESSIONS = {
    "COOKING", "ALCHEMY", "BLACKSMITHING", "ENCHANTING", "ENGINEERING", "FIRST_AID", "FISHING",
    "HERBALISM", "LEATHERWORKING", "MINING", "SKINNING", "TAILORING"
}

ns.OBJECTS = {
    -- Cooking: the campfires (each its own kit) and two features that need a cooking fire nearby
    { key = "basiccampfire", name = "Basic Campfire", priority = 3, profession = "COOKING", item = 279981, recipe = 1229737, kit = true },
    { key = "journeymancampfire", name = "Journeyman Campfire", priority = 3, profession = "COOKING", item = 279961, recipe = 1283400, kit = true },
    { key = "expertcampfire", name = "Expert Campfire", priority = 2, profession = "COOKING", item = 279974, recipe = 1291341, kit = true },
    { key = "cookiesfeast", name = "Cookie's Feast", priority = 2, profession = "COOKING", item = 279957, recipe = 1262978 },
    -- Lobster Stew (18245) needs the Iron Oven on Forever
    { key = "ironoven", name = "Iron Oven", priority = 1, profession = "COOKING", item = 279982, recipe = 1263067, probes = { 18245 } },
    -- Alchemy
    { key = "manawell", name = "Mana Well", priority = 3, profession = "ALCHEMY", item = 279956, recipe = 1230564 },
    { key = "fermenter", name = "Fermenter", priority = 2, profession = "ALCHEMY", item = 279970, recipe = 1263005 },
    { key = "alchemylab", name = "Alchemy Laboratory", priority = 1, profession = "ALCHEMY", item = 279990, recipe = 1263078 },
    -- Blacksmithing: Arcanite Champion, Arcanite Reaper and Azerothium Legplates need the Master Forge
    { key = "sharpeningwheel", name = "Sharpening Wheel", priority = 3, profession = "BLACKSMITHING", item = 279944, recipe = 1230171 },
    { key = "anvil", name = "Anvil", priority = 2, profession = "BLACKSMITHING", item = 279988, recipe = 1263041, worldTwin = true },
    { key = "masterforge", name = "Master Forge", priority = 1, profession = "BLACKSMITHING", item = 279955, recipe = 1263073,
        probes = { 16990, 16994, 1306539 } },
    -- Enchanting: Brilliant Wand, Torch of Light and the Forever relics need the Arcane Forge
    { key = "enchantedlute", name = "Enchanted Lute", priority = 3, profession = "ENCHANTING", item = 279976, recipe = 1230643 },
    { key = "arcanesalvager", name = "Arcane Salvager", priority = 2, profession = "ENCHANTING", item = 279985, recipe = 1263056 },
    { key = "arcaneforge", name = "Arcane Forge", priority = 1, profession = "ENCHANTING", item = 279987, recipe = 1263082,
        probes = { 1248650, 1306520, 1306524 } },
    -- Engineering: the bots may be creatures rather than objects (their tooltip counts either way)
    { key = "reagentbot", name = "Reagent Bot", priority = 3, profession = "ENGINEERING", item = 279950, recipe = 1230656 },
    { key = "repairbot", name = "Repair Bot", priority = 2, profession = "ENGINEERING", item = 279949, recipe = 1263034 },
    { key = "workbench", name = "Anarchist's Workbench", priority = 1, profession = "ENGINEERING", item = 279989, recipe = 1263083 },
    -- First Aid
    { key = "firstaidkit", name = "First Aid Kit", priority = 3, profession = "FIRST_AID", item = 279968, recipe = 1230117 },
    { key = "toxinstudy", name = "Toxin Study", priority = 2, profession = "FIRST_AID", item = 279940, recipe = 1262996 },
    { key = "plaguelab", name = "Plague Doctor's Laboratory", priority = 1, profession = "FIRST_AID", item = 279951, recipe = 1263001 },
    -- Fishing, Herbalism, Mining and Skinning: names from the camping wiki and ForeverArtisan, IDs not known yet
    { key = "fishbowl", name = "Fish Bowl", priority = 3, profession = "FISHING" },
    { key = "fishingrack", name = "Fishing Rack", priority = 2, profession = "FISHING" },
    { key = "fishinghut", name = "Fishing Hut", priority = 1, profession = "FISHING" },
    { key = "incensecandle", name = "Incense Candle", priority = 3, profession = "HERBALISM" },
    { key = "greenhouse", name = "Greenhouse", priority = 2, profession = "HERBALISM" },
    { key = "seedhybridizer", name = "Seed Hybridizer", priority = 1, profession = "HERBALISM" },
    -- Leatherworking
    { key = "camptent", name = "Camp Tent", priority = 3, profession = "LEATHERWORKING", item = 279978, recipe = 1229432 },
    { key = "tanningrack", name = "Tanning Rack", priority = 2, profession = "LEATHERWORKING", item = 279941, recipe = 1263031 },
    { key = "sewingmachine", name = "Sewing Machine", priority = 1, profession = "LEATHERWORKING", item = 279945, recipe = 1263079 },
    { key = "lodestone", name = "Lodestone", priority = 3, profession = "MINING" },
    { key = "rockgarden", name = "Rock Garden", priority = 2, profession = "MINING" },
    { key = "moltenfoundry", name = "Molten Foundry", priority = 1, profession = "MINING" },
    { key = "campchair", name = "Camp Chair", priority = 3, profession = "SKINNING" },
    { key = "fieldguide", name = "Field Guide", priority = 2, profession = "SKINNING" },
    { key = "trapperworkbench", name = "Trapper's Workbench", priority = 1, profession = "SKINNING" },
    -- Tailoring: each faction has its own banner item; this ID was read on an Alliance character
    { key = "factionbanner", name = "Faction Banner", priority = 3, profession = "TAILORING", item = 279973, recipe = 1263425 },
    { key = "spinningwheel", name = "Spinning Wheel", priority = 2, profession = "TAILORING", item = 279943, recipe = 1263032 },
    { key = "loom", name = "Loom", priority = 1, profession = "TAILORING", item = 279959, recipe = 1263080 },
}

-- The priority an object without one counts as (the lowest)
ns.LOWEST_PRIORITY = 3

-- Lookups by key and by the recipe spells that craft the camp items
ns.OBJECT_BY_KEY = {}
ns.RECIPE_SPELLS = {}
for _, object in ipairs(ns.OBJECTS) do
    object.duration = object.duration or DURATION
    ns.OBJECT_BY_KEY[object.key] = object
    if object.recipe then
        ns.RECIPE_SPELLS[object.recipe] = object
    end
end

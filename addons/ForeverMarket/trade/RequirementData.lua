local _, FM = ...

-- What a recipe needs besides its materials, by ID (FRV-522, FRV-523), from the WoW: Forever client's own tables
-- (build 1.60.1.71346, read through wago.tools, product wowf), so it holds in any client language.
-- Made by tools/build_requirements.py: never edit by hand, run it again after a client patch.

-- The camp feature that serves a recipe's spell focus under another name (SpellCastingRequirements; the
-- generator's aliases), the Camping recipe trade/Sources.lua takes as its station:
--   focus 663 -> item 279990: the focus "Alchemy Lab" (SpellFocusObject 663) is served by the camp feature
--     "Alchemy Laboratory" (item 279990, made by the Alchemy recipe 1263078): warcraft.wiki.gg, Camping: "crafting
--     station for recipes requiring an Alchemy Lab"; not verified in game
-- [recipe spell ID] = the camp feature's item ID
FM.CRAFT_STATION = {
    [17632] = 279990, -- Alchemist's Stone
    [17634] = 279990, -- Flask of Petrification
    [17635] = 279990, -- Flask of the Titans
    [17636] = 279990, -- Flask of Distilled Wisdom
    [17637] = 279990, -- Flask of Supreme Power
    [17638] = 279990, -- Flask of Chromatic Resistance
    [1213544] = 279990, -- Flask of Unyielding Sorrow
    [1213546] = 279990, -- Flask of Ancient Knowledge
    [1213548] = 279990, -- Flask of the Old Gods
    [1213552] = 279990, -- Flask of Madness
    [1293559] = 279990, -- Flask of Natural Accuracy
    [1293560] = 279990, -- Flask of Natural Aggression
    [1293561] = 279990, -- Flask of Natural Precision
    [1293562] = 279990, -- Flask of Natural Swiftness
}

-- The items of a tool a recipe needs that can never be bought (SpellTotems with TotemCategory and ItemSparse
-- TotemCategoryID: every item bound on pickup and made by a recipe), which trade/Picks.lua checks by ID:
-- [recipe spell ID] = { item ID, ... }
FM.CRAFT_TOOL = {
    [11479] = { 9149, 13503 }, -- Transmute: Iron to Gold
    [11480] = { 9149, 13503 }, -- Transmute: Mithril to Truesilver
    [17187] = { 9149, 13503 }, -- Transmute: Arcanite
    [17559] = { 9149, 13503 }, -- Transmute: Air to Fire
    [17560] = { 9149, 13503 }, -- Transmute: Fire to Earth
    [17561] = { 9149, 13503 }, -- Transmute: Earth to Water
    [17562] = { 9149, 13503 }, -- Transmute: Water to Air
    [17563] = { 9149, 13503 }, -- Transmute: Undeath to Water
    [17564] = { 9149, 13503 }, -- Transmute: Water to Undeath
    [17565] = { 9149, 13503 }, -- Transmute: Life to Earth
    [17566] = { 9149, 13503 }, -- Transmute: Earth to Life
    [17634] = { 9149, 13503 }, -- Flask of Petrification
    [22430] = { 9149, 13503 }, -- Refined Scale of Onyxia
    [25146] = { 9149, 13503 }, -- Transmute: Elemental Fire
    [1213544] = { 9149, 13503 }, -- Flask of Unyielding Sorrow
    [1213546] = { 9149, 13503 }, -- Flask of Ancient Knowledge
    [1213548] = { 9149, 13503 }, -- Flask of the Old Gods
    [1213552] = { 9149, 13503 }, -- Flask of Madness
    [1317279] = { 9149, 13503 }, -- Transmute: Legionite
}

-- The camp features (ItemEffect SpellCategoryID 97 "Camping Feature": one cooldown of 60 minutes for all), whose
-- running cooldown FM.CampCooldownLeft reads: [item ID] = true
FM.CAMP_ITEMS = {
    [279938] = true, -- Trapper's Workbench
    [279940] = true, -- Toxin Study
    [279941] = true, -- Tanning Rack
    [279943] = true, -- Spinning Wheel
    [279944] = true, -- Sharpening Wheel
    [279945] = true, -- Sewing Machine
    [279947] = true, -- Seed Hybridizer
    [279948] = true, -- Rock Garden
    [279949] = true, -- Repair Bot
    [279950] = true, -- Reagent Bot
    [279951] = true, -- Plague Doctor's Laboratory
    [279952] = true, -- Molten Foundry
    [279955] = true, -- Master Forge
    [279956] = true, -- Mana Well
    [279957] = true, -- Cookie's Feast
    [279959] = true, -- Loom
    [279960] = true, -- Lodestone
    [279962] = true, -- Incense Candle
    [279964] = true, -- Greenhouse
    [279965] = true, -- Fishing Rack
    [279966] = true, -- Fishing Hut
    [279967] = true, -- Fish Bowl
    [279968] = true, -- First Aid Kit
    [279969] = true, -- Field Guide
    [279970] = true, -- Fermenter
    [279972] = true, -- Faction Banner
    [279973] = true, -- Faction Banner
    [279976] = true, -- Enchanted Lute
    [279978] = true, -- Camp Tent
    [279979] = true, -- Camp Chair
    [279982] = true, -- Iron Oven
    [279985] = true, -- Arcane Salvager
    [279987] = true, -- Arcane Forge
    [279988] = true, -- Anvil
    [279989] = true, -- Anarchist's Workbench
    [279990] = true, -- Alchemy Laboratory
}

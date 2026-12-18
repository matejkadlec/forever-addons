local _, ns = ...

-- The PvP rewards bought with Honor and marks (FRV-676), from the WoW: Forever client's own tables (build
-- 1.60.1.71542, read through wago.tools, product wowf).
-- Made by tools/build_data.py: never edit by hand, run it again after a client patch (AGENTS.md, The data).

ns.DATA_BUILD = "1.60.1.71542"

-- [class file] = its bit in the class masks below
ns.CLASS_BITS = {
    WARRIOR = 1,
    PALADIN = 2,
    HUNTER = 4,
    ROGUE = 8,
    PRIEST = 16,
    SHAMAN = 64,
    MAGE = 128,
    WARLOCK = 256,
    DRUID = 1024,
}

-- [item ID] = { slot, quality (3 blue, 4 epic), faction, classes = the mask of the classes that can use it (none:
-- every class), set = its item set (none: no set), epic = the epic piece a seal makes of this blue one (by name,
-- class and slot), essential = the PvP trinket }. The rank a reward needs: ns.RANKS by its slot (a blue armor piece
-- needs none), an epic armor piece ns.SEALS by its slot
ns.ITEMS = {
    [272452] = { slot = "onehand", quality = 4, faction = "Horde", classes = 399 }, -- Premier High Warlord's Blade
    [272453] = { slot = "feet", quality = 3, faction = "Horde", classes = 128, set = 546, epic = 272504 }, -- Premier Magus Footwraps
    [272454] = { slot = "wrist", quality = 3, faction = "Horde", classes = 128, epic = 272503 }, -- Premier Magus Cuffs
    [272455] = { slot = "hands", quality = 3, faction = "Horde", classes = 128, set = 546, epic = 272505 }, -- Premier Magus Gloves
    [272456] = { slot = "waist", quality = 3, faction = "Horde", classes = 128, epic = 272502 }, -- Premier Magus Belt
    [272457] = { slot = "head", quality = 3, faction = "Horde", classes = 128, set = 546, epic = 272498 }, -- Premier Magus Hood
    [272458] = { slot = "legs", quality = 3, faction = "Horde", classes = 128, set = 546, epic = 272499 }, -- Premier Magus Pants
    [272459] = { slot = "chest", quality = 3, faction = "Horde", classes = 128, set = 546, epic = 272500 }, -- Premier Magus Robes
    [272461] = { slot = "wrist", quality = 3, faction = "Horde", classes = 1024, epic = 273417 }, -- Premier Kodohide Armguards
    [272462] = { slot = "feet", quality = 3, faction = "Horde", classes = 1024, set = 382, epic = 272519 }, -- Premier Dragonhide Boots
    [272463] = { slot = "waist", quality = 3, faction = "Horde", classes = 1024, epic = 272521 }, -- Premier Dragonhide Waistband
    [272464] = { slot = "hands", quality = 3, faction = "Horde", classes = 1024, set = 539, epic = 273419 }, -- Premier Kodohide Gauntlets
    [272465] = { slot = "wrist", quality = 3, faction = "Horde", classes = 8, epic = 272524 }, -- Premier Shadowhide Armguards
    [272467] = { slot = "hands", quality = 3, faction = "Horde", classes = 8, set = 522, epic = 272525 }, -- Premier Shadowhide Vices
    [272468] = { slot = "waist", quality = 3, faction = "Horde", classes = 8, epic = 272522 }, -- Premier Shadowhide Girdle
    [272469] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 1024, set = 382, epic = 272516 }, -- Premier Dragonhide Spaulders
    [272470] = { slot = "legs", quality = 3, faction = "Horde", classes = 1024, set = 382, epic = 272517 }, -- Premier Dragonhide Trousers
    [272471] = { slot = "head", quality = 3, faction = "Horde", classes = 1024, set = 382, epic = 272515 }, -- Premier Dragonhide Helm
    [272472] = { slot = "chest", quality = 3, faction = "Horde", classes = 1024, set = 382, epic = 272514 }, -- Premier Dragonhide Breastplate
    [272473] = { slot = "chest", quality = 3, faction = "Horde", classes = 8, set = 522, epic = 272528 }, -- Premier Shadowhide Hauberk
    [272474] = { slot = "head", quality = 3, faction = "Horde", classes = 8, set = 522, epic = 272526 }, -- Premier Shadowhide Headguard
    [272475] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 8, set = 522, epic = 272527 }, -- Premier Shadowhide Mantle
    [272476] = { slot = "legs", quality = 3, faction = "Horde", classes = 8, set = 522, epic = 272529 }, -- Premier Shadowhide Leggings
    [272477] = { slot = "feet", quality = 3, faction = "Horde", classes = 1, set = 281, epic = 272510 }, -- Premier Mortarplate Boots
    [272478] = { slot = "hands", quality = 3, faction = "Horde", classes = 1, set = 281, epic = 272513 }, -- Premier Mortarplate Gloves
    [272479] = { slot = "chest", quality = 3, faction = "Horde", classes = 1, set = 281, epic = 272506 }, -- Premier Mortarplate Armor
    [272480] = { slot = "head", quality = 3, faction = "Horde", classes = 1, set = 281, epic = 272507 }, -- Premier Mortarplate Headguard
    [272481] = { slot = "legs", quality = 3, faction = "Horde", classes = 1, set = 281, epic = 272508 }, -- Premier Mortarplate Legguards
    [272483] = { slot = "wrist", quality = 3, faction = "Horde", classes = 4, epic = 272535 }, -- Premier Chain Bracers
    [272484] = { slot = "feet", quality = 3, faction = "Horde", classes = 64, set = 2094, epic = 273336 }, -- Premier Mail Walkers
    [272485] = { slot = "hands", quality = 3, faction = "Horde", classes = 64, set = 301, epic = 272539 }, -- Premier Linked Grips
    [272486] = { slot = "head", quality = 3, faction = "Horde", classes = 64, set = 2094, epic = 273341 }, -- Premier Mail Helm
    [272487] = { slot = "chest", quality = 3, faction = "Horde", classes = 64, set = 2094, epic = 273340 }, -- Premier Mail Chestpiece
    [272488] = { slot = "legs", quality = 3, faction = "Horde", classes = 64, set = 301, epic = 272544 }, -- Premier Linked Leggings
    [272489] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 64, set = 301, epic = 272545 }, -- Premier Linked Shoulders
    [272490] = { slot = "chest", quality = 3, faction = "Horde", classes = 4, set = 361, epic = 272530 }, -- Premier Chain Breastplate
    [272491] = { slot = "head", quality = 3, faction = "Horde", classes = 4, set = 361, epic = 272531 }, -- (Champion's Pursuit, not in ItemSparse)
    [272492] = { slot = "legs", quality = 3, faction = "Horde", classes = 4, set = 361, epic = 272532 }, -- Premier Chain Leggings
    [272494] = { slot = "waist", quality = 3, faction = "Horde", classes = 4, epic = 272537 }, -- Premier Chain Girdle
    [272495] = { slot = "hands", quality = 3, faction = "Horde", classes = 4, set = 361, epic = 272536 }, -- Premier Chain Gauntlets
    [272496] = { slot = "feet", quality = 3, faction = "Horde", classes = 4, set = 361, epic = 272534 }, -- Premier Chain Boots
    [272497] = { slot = "wrist", quality = 3, faction = "Horde", classes = 64, epic = 272541 }, -- Premier Linked Wristguards
    [272498] = { slot = "head", quality = 4, faction = "Horde", classes = 128, set = 387 }, -- Premier Warlord's Magus Cowl
    [272499] = { slot = "legs", quality = 4, faction = "Horde", classes = 128, set = 387 }, -- Premier General's Magus Trousers
    [272500] = { slot = "chest", quality = 4, faction = "Horde", classes = 128, set = 387 }, -- Premier Warlord's Magus Raiment
    [272501] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 128, set = 387 }, -- Premier General's Magus Amice
    [272502] = { slot = "waist", quality = 4, faction = "Horde", classes = 128 }, -- Premier Legionnaire's Magus Sash
    [272503] = { slot = "wrist", quality = 4, faction = "Horde", classes = 128 }, -- Premier Legionnaire's Magus Cuffs
    [272504] = { slot = "feet", quality = 4, faction = "Horde", classes = 128, set = 387 }, -- Premier Centurion's Magus Boots
    [272505] = { slot = "hands", quality = 4, faction = "Horde", classes = 128, set = 387 }, -- Premier Champion's Magus Handguards
    [272506] = { slot = "chest", quality = 4, faction = "Horde", classes = 1, set = 383 }, -- Premier Warlord's Mortarplate Armor
    [272507] = { slot = "head", quality = 4, faction = "Horde", classes = 1, set = 383 }, -- Premier Warlord's Mortarplate Headpiece
    [272508] = { slot = "legs", quality = 4, faction = "Horde", classes = 1, set = 383 }, -- Premier General's Mortarplate Leggings
    [272509] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 1, set = 383 }, -- Premier General's Mortarplate Shoulders
    [272510] = { slot = "feet", quality = 4, faction = "Horde", classes = 1, set = 383 }, -- Premier Centurion's Mortarplate Boots
    [272511] = { slot = "wrist", quality = 4, faction = "Horde", classes = 1 }, -- Premier Legionnaire's Mortarplate Armguards
    [272512] = { slot = "waist", quality = 4, faction = "Horde", classes = 1 }, -- Premier Legionnaire's Mortarplate Girdle
    [272513] = { slot = "hands", quality = 4, faction = "Horde", classes = 1, set = 383 }, -- Premier Champion's Mortarplate Gauntlets
    [272514] = { slot = "chest", quality = 4, faction = "Horde", classes = 1024, set = 398 }, -- Premier Warlord's Dragonhide Hauberk
    [272515] = { slot = "head", quality = 4, faction = "Horde", classes = 1024, set = 398 }, -- Premier Warlord's Dragonhide Helmet
    [272516] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 1024, set = 398 }, -- Premier General's Dragonhide Epaulets
    [272517] = { slot = "legs", quality = 4, faction = "Horde", classes = 1024, set = 398 }, -- Premier General's Dragonhide Leggings
    [272518] = { slot = "wrist", quality = 4, faction = "Horde", classes = 1024 }, -- Premier Legionnaire's Dragonhide Bracers
    [272519] = { slot = "feet", quality = 4, faction = "Horde", classes = 1024, set = 398 }, -- Premier Centurion's Dragonhide Boots
    [272520] = { slot = "hands", quality = 4, faction = "Horde", classes = 1024, set = 398 }, -- Premier Champion's Dragonhide Gloves
    [272521] = { slot = "waist", quality = 4, faction = "Horde", classes = 1024 }, -- Premier Legionnaire's Dragonhide Belt
    [272522] = { slot = "waist", quality = 4, faction = "Horde", classes = 8 }, -- Premier Legionnaire's Shadowhide Girdle
    [272523] = { slot = "feet", quality = 4, faction = "Horde", classes = 8, set = 393 }, -- Premier Centurion's Shadowhide Treads
    [272524] = { slot = "wrist", quality = 4, faction = "Horde", classes = 8 }, -- Premier Legionnaire's Shadowhide Armsplints
    [272525] = { slot = "hands", quality = 4, faction = "Horde", classes = 8, set = 393 }, -- Premier Champion's Shadowhide Mitts
    [272526] = { slot = "head", quality = 4, faction = "Horde", classes = 8, set = 393 }, -- Premier Warlord's Shadowhide Helm
    [272527] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 8, set = 393 }, -- Premier General's Shadowhide Spaulders
    [272528] = { slot = "chest", quality = 4, faction = "Horde", classes = 8, set = 393 }, -- Premier Warlord's Shadowhide Breastplate
    [272529] = { slot = "legs", quality = 4, faction = "Horde", classes = 8, set = 393 }, -- Premier General's Shadowhide Legguards
    [272530] = { slot = "chest", quality = 4, faction = "Horde", classes = 4, set = 396 }, -- Premier Warlord's Chain Chestpiece
    [272531] = { slot = "head", quality = 4, faction = "Horde", classes = 4, set = 396 }, -- Premier Warlord's Chain Helmet
    [272532] = { slot = "legs", quality = 4, faction = "Horde", classes = 4, set = 396 }, -- Premier General's Chain Legguards
    [272533] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 4, set = 396 }, -- Premier General's Chain Shoulders
    [272534] = { slot = "feet", quality = 4, faction = "Horde", classes = 4, set = 396 }, -- Premier Centurion's Chain Sabatons
    [272535] = { slot = "wrist", quality = 4, faction = "Horde", classes = 4 }, -- Premier Legionnaire's Chain Wristguards
    [272536] = { slot = "hands", quality = 4, faction = "Horde", classes = 4, set = 396 }, -- Premier Champion's Chain Gloves
    [272537] = { slot = "waist", quality = 4, faction = "Horde", classes = 4 }, -- Premier Legionnaire's Chain Girdle
    [272538] = { slot = "feet", quality = 4, faction = "Horde", classes = 64, set = 386 }, -- Premier Centurion's Linked Boots
    [272539] = { slot = "hands", quality = 4, faction = "Horde", classes = 64, set = 386 }, -- Premier Champion's Linked Gauntlets
    [272540] = { slot = "waist", quality = 4, faction = "Horde", classes = 64 }, -- Premier Legionnaire's Linked Waistband
    [272541] = { slot = "wrist", quality = 4, faction = "Horde", classes = 64 }, -- Premier Legionnaire's Linked Bracers
    [272542] = { slot = "chest", quality = 4, faction = "Horde", classes = 64, set = 386 }, -- Premier Warlord's Linked Armor
    [272543] = { slot = "head", quality = 4, faction = "Horde", classes = 64, set = 386 }, -- Premier Warlord's Linked Helm
    [272544] = { slot = "legs", quality = 4, faction = "Horde", classes = 64, set = 386 }, -- Premier General's Linked Leggings
    [272545] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 64, set = 386 }, -- Premier General's Linked Spaulders
    [272548] = { slot = "chest", quality = 3, faction = "Horde", classes = 256, set = 345, epic = 272560 }, -- Premier Felweave Robe
    [272549] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 256, set = 345, epic = 272558 }, -- Premier Felweave Shoulders
    [272550] = { slot = "waist", quality = 3, faction = "Horde", classes = 256, epic = 272557 }, -- Premier Felweave Belt
    [272551] = { slot = "wrist", quality = 3, faction = "Horde", classes = 256, epic = 272555 }, -- Premier Felweave Bracers
    [272552] = { slot = "feet", quality = 3, faction = "Horde", classes = 256, set = 345, epic = 272554 }, -- Premier Felweave Boots
    [272553] = { slot = "hands", quality = 3, faction = "Horde", classes = 256, set = 345, epic = 272556 }, -- Premier Felweave Gloves
    [272554] = { slot = "feet", quality = 4, faction = "Horde", classes = 256, set = 391 }, -- Premier Centurion's Felweave Boots
    [272555] = { slot = "wrist", quality = 4, faction = "Horde", classes = 256 }, -- Premier Legionnaire's Felweave Bracers
    [272556] = { slot = "hands", quality = 4, faction = "Horde", classes = 256, set = 391 }, -- Premier Champion's Felweave Gloves
    [272557] = { slot = "waist", quality = 4, faction = "Horde", classes = 256 }, -- Premier Legionnaire's Felweave Belt
    [272558] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 256, set = 391 }, -- Premier General's Felweave Mantle
    [272559] = { slot = "head", quality = 4, faction = "Horde", classes = 256, set = 391 }, -- Premier Warlord's Felweave Hood
    [272560] = { slot = "chest", quality = 4, faction = "Horde", classes = 256, set = 391 }, -- Premier Warlord's Felweave Robe
    [272561] = { slot = "legs", quality = 4, faction = "Horde", classes = 256, set = 391 }, -- Premier General's Felweave Pants
    [272562] = { slot = "head", quality = 3, faction = "Horde", classes = 16, set = 549, epic = 272575 }, -- Premier Satin Cowl
    [272563] = { slot = "legs", quality = 3, faction = "Horde", classes = 16, set = 549, epic = 272577 }, -- Premier Satin Trousers
    [272564] = { slot = "chest", quality = 3, faction = "Horde", classes = 16, set = 549, epic = 272576 }, -- Premier Satin Vestments
    [272565] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 16, set = 549, epic = 272574 }, -- Premier Satin Shoulderpads
    [272566] = { slot = "waist", quality = 3, faction = "Horde", classes = 16, epic = 272573 }, -- Premier Satin Sash
    [272567] = { slot = "wrist", quality = 3, faction = "Horde", classes = 16, epic = 272571 }, -- Premier Satin Cuffs
    [272568] = { slot = "feet", quality = 3, faction = "Horde", classes = 16, set = 549, epic = 272570 }, -- Premier Satin Boots
    [272569] = { slot = "hands", quality = 3, faction = "Horde", classes = 16, set = 549, epic = 272572 }, -- Premier Satin Gloves
    [272570] = { slot = "feet", quality = 4, faction = "Horde", classes = 16, set = 390 }, -- Premier Centurion's Satin Boots
    [272571] = { slot = "wrist", quality = 4, faction = "Horde", classes = 16 }, -- Premier Legionnaire's Satin Bracers
    [272572] = { slot = "hands", quality = 4, faction = "Horde", classes = 16, set = 390 }, -- Premier Champion's Satin Gloves
    [272573] = { slot = "waist", quality = 4, faction = "Horde", classes = 16 }, -- Premier Legionnaire's Satin Cinch
    [272574] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 16, set = 390 }, -- Premier General's Satin Mantle
    [272575] = { slot = "head", quality = 4, faction = "Horde", classes = 16, set = 390 }, -- Premier Warlord's Satin Cowl
    [272576] = { slot = "chest", quality = 4, faction = "Horde", classes = 16, set = 390 }, -- Premier Warlord's Satin Robes
    [272577] = { slot = "legs", quality = 4, faction = "Horde", classes = 16, set = 390 }, -- Premier General's Satin Leggings
    [272578] = { slot = "back", quality = 3, faction = "Horde" }, -- Premier Sergeant's Cloak
    [272579] = { slot = "wrist", quality = 3, faction = "Horde", classes = 1, epic = 272511 }, -- Premier Mortarplate Bracers
    [272582] = { slot = "wrist", quality = 3, faction = "Horde", classes = 1024, epic = 272518 }, -- Premier Dragonhide Armguards
    [272589] = { slot = "back", quality = 3, faction = "Horde" }, -- Premier Sergeant's Cape
    [272591] = { slot = "shield", quality = 4, faction = "Horde", classes = 67 }, -- Premier High Warlord's Shield Wall
    [272592] = { slot = "onehand", quality = 4, faction = "Horde", classes = 79 }, -- Premier High Warlord's Cleaver
    [272593] = { slot = "twohand", quality = 4, faction = "Horde", classes = 71 }, -- Premier High Warlord's Battle Axe
    [272594] = { slot = "ranged", quality = 4, faction = "Horde", classes = 13 }, -- Premier High Warlord's Recurve
    [272595] = { slot = "ranged", quality = 4, faction = "Horde", classes = 13 }, -- Premier High Warlord's Crossbow
    [272596] = { slot = "onehand", quality = 4, faction = "Horde", classes = 1501 }, -- Premier High Warlord's Razor
    [272597] = { slot = "mainhand", quality = 4, faction = "Horde", classes = 1101 }, -- Premier High Warlord's Right Claw
    [272598] = { slot = "offhand", quality = 4, faction = "Horde", classes = 77 }, -- Premier High Warlord's Left Claw
    [272599] = { slot = "ranged", quality = 4, faction = "Horde", classes = 13 }, -- Premier High Warlord's Street Sweeper
    [272600] = { slot = "onehand", quality = 4, faction = "Horde", classes = 1115 }, -- Premier High Warlord's Bludgeon
    [272601] = { slot = "twohand", quality = 4, faction = "Horde", classes = 1091 }, -- Premier High Warlord's Pulverizer
    [272602] = { slot = "twohand", quality = 4, faction = "Horde", classes = 1031 }, -- Premier High Warlord's Pig Sticker
    [272603] = { slot = "twohand", quality = 4, faction = "Horde", classes = 1493 }, -- Premier High Warlord's War Staff
    [272604] = { slot = "twohand", quality = 4, faction = "Horde", classes = 7 }, -- Premier High Warlord's Greatsword
    [272606] = { slot = "feet", quality = 3, faction = "Horde", classes = 1024, set = 539, epic = 273418 }, -- Premier Kodohide Treads
    [272608] = { slot = "feet", quality = 3, faction = "Horde", classes = 8, set = 522, epic = 272523 }, -- Premier Shadowhide Walkers
    [272609] = { slot = "feet", quality = 3, faction = "Horde", classes = 64, set = 301, epic = 272538 }, -- Premier Linked Greaves
    [272611] = { slot = "feet", quality = 3, faction = "Horde", classes = 16, set = 2072, epic = 273429 }, -- Premier Silken Walkers
    [272614] = { slot = "hands", quality = 3, faction = "Horde", classes = 1024, set = 382, epic = 272520 }, -- Premier Dragonhide Grips
    [272617] = { slot = "hands", quality = 3, faction = "Horde", classes = 64, set = 2094, epic = 273337 }, -- Premier Mail Vices
    [272619] = { slot = "hands", quality = 3, faction = "Horde", classes = 16, set = 2072, epic = 273431 }, -- Premier Silken Handwraps
    [272625] = { slot = "chest", quality = 3, faction = "Horde", classes = 64, set = 301, epic = 272542 }, -- Premier Linked Hauberk
    [272626] = { slot = "chest", quality = 3, faction = "Horde", classes = 1024, set = 539, epic = 273413 }, -- Premier Kodohide Chestpiece
    [272627] = { slot = "legs", quality = 3, faction = "Horde", classes = 1024, set = 539, epic = 273416 }, -- Premier Kodohide Leggings
    [272630] = { slot = "legs", quality = 3, faction = "Horde", classes = 256, set = 345, epic = 272561 }, -- Premier Felweave Legguards
    [272634] = { slot = "chest", quality = 3, faction = "Horde", classes = 16, set = 2072, epic = 273435 }, -- Premier Silken Tunic
    [272636] = { slot = "legs", quality = 3, faction = "Horde", classes = 64, set = 2094, epic = 273342 }, -- Premier Mail Legguards
    [272637] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 1, set = 281, epic = 272509 }, -- Premier Mortarplate Shoulders
    [272640] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 4, set = 361, epic = 272533 }, -- Premier Chain Shoulders
    [272641] = { slot = "head", quality = 3, faction = "Horde", classes = 1024, set = 539, epic = 273414 }, -- Premier Kodohide Headguard
    [272642] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 1024, set = 539, epic = 273415 }, -- Premier Kodohide Shoulders
    [272643] = { slot = "head", quality = 3, faction = "Horde", classes = 256, set = 345, epic = 272559 }, -- Premier Felweave Cowl
    [272647] = { slot = "head", quality = 3, faction = "Horde", classes = 64, set = 301, epic = 272543 }, -- Premier Linked Headguard
    [272648] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 64, set = 2094, epic = 273343 }, -- Premier Mail Pauldrons
    [272649] = { slot = "head", quality = 3, faction = "Horde", classes = 16, set = 2072, epic = 273434 }, -- Premier Silken Hood
    [272650] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 16, set = 2072, epic = 273433 }, -- Premier Silken Mantle
    [272656] = { slot = "legs", quality = 3, faction = "Alliance", classes = 1024, set = 2081, epic = 273393 }, -- Premier Lunarhide Leggings
    [272657] = { slot = "legs", quality = 3, faction = "Alliance", classes = 256, set = 346, epic = 272803 }, -- Premier Dreadweave Legguards
    [272663] = { slot = "legs", quality = 3, faction = "Horde", classes = 16, set = 2072, epic = 273436 }, -- Premier Silken Legguards
    [272669] = { slot = "head", quality = 3, faction = "Alliance", classes = 1024, set = 2081, epic = 273394 }, -- Premier Lunarhide Headguard
    [272670] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 1024, set = 2081, epic = 273392 }, -- Premier Lunarhide Shoulders
    [272671] = { slot = "head", quality = 3, faction = "Alliance", classes = 256, set = 346, epic = 272802 }, -- Premier Dreadweave Cowl
    [272677] = { slot = "head", quality = 3, faction = "Alliance", classes = 16, set = 2075, epic = 273421 }, -- Premier Mooncloth Hood
    [272678] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 16, set = 2075, epic = 273423 }, -- Premier Mooncloth Mantle
    [272680] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 128, set = 546, epic = 272501 }, -- Premier Magus Mantle
    [272681] = { slot = "mainhand", quality = 4, faction = "Horde", classes = 1115 }, -- Premier High Warlord's Battle Mace
    [272682] = { slot = "twohand", quality = 4, faction = "Horde", classes = 1091 }, -- Premier High Warlord's Destroyer
    [272683] = { slot = "mainhand", quality = 4, faction = "Horde", classes = 1501 }, -- Premier High Warlord's Spellblade
    [272684] = { slot = "onehand", quality = 4, faction = "Horde", classes = 399 }, -- Premier High Warlord's Quickblade
    [272685] = { slot = "held", quality = 4, faction = "Horde" }, -- Premier High Warlord's Tome of Destruction
    [272686] = { slot = "held", quality = 4, faction = "Horde" }, -- Premier High Warlord's Tome of Mending
    [272693] = { slot = "onehand", quality = 4, faction = "Alliance", classes = 399 }, -- Premier Grand Marshal's Longsword
    [272698] = { slot = "back", quality = 3, faction = "Alliance" }, -- Premier Sergeant's Cloak
    [272699] = { slot = "back", quality = 3, faction = "Alliance" }, -- Premier Sergeant's Cape
    [272700] = { slot = "waist", quality = 3, faction = "Alliance", classes = 128, epic = 272748 }, -- Premier Silk Sash
    [272701] = { slot = "feet", quality = 3, faction = "Alliance", classes = 128, set = 343, epic = 272746 }, -- Premier Silk Boots
    [272702] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 128, epic = 272747 }, -- Premier Silk Cuffs
    [272703] = { slot = "hands", quality = 3, faction = "Alliance", classes = 128, set = 343, epic = 272749 }, -- Premier Silk Gloves
    [272704] = { slot = "feet", quality = 3, faction = "Alliance", classes = 8, set = 348, epic = 272755 }, -- Premier Leather Boots
    [272705] = { slot = "feet", quality = 3, faction = "Alliance", classes = 1024, set = 381, epic = 272768 }, -- Premier Beasthide Footwraps
    [272706] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 8, epic = 272769 }, -- Premier Leather Bracers
    [272707] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 1024, epic = 272754 }, -- Premier Beasthide Armsplints
    [272708] = { slot = "hands", quality = 3, faction = "Alliance", classes = 8, set = 348, epic = 272763 }, -- Premier Leather Gauntlets
    [272709] = { slot = "hands", quality = 3, faction = "Alliance", classes = 1024, set = 381, epic = 272757 }, -- Premier Beasthide Gloves
    [272710] = { slot = "waist", quality = 3, faction = "Alliance", classes = 8, epic = 272767 }, -- Premier Leather Belt
    [272711] = { slot = "waist", quality = 3, faction = "Alliance", classes = 1024, epic = 272756 }, -- Premier Beasthide Girdle
    [272712] = { slot = "waist", quality = 3, faction = "Alliance", classes = 4, epic = 272773 }, -- Premier Chainmail Girdle
    [272713] = { slot = "feet", quality = 3, faction = "Alliance", classes = 4, set = 362, epic = 272771 }, -- Premier Chainmail Boots
    [272715] = { slot = "hands", quality = 3, faction = "Alliance", classes = 4, set = 362, epic = 272772 }, -- Premier Chainmail Gauntlets
    [272716] = { slot = "feet", quality = 3, faction = "Alliance", classes = 1, set = 282, epic = 272792 }, -- Premier Plate Boots
    [272717] = { slot = "hands", quality = 3, faction = "Alliance", classes = 1, set = 282, epic = 272793 }, -- Premier Plate Gauntlets
    [272718] = { slot = "feet", quality = 3, faction = "Alliance", classes = 2, set = 2086, epic = 272781 }, -- Premier Chevalier Sabatons
    [272719] = { slot = "hands", quality = 3, faction = "Alliance", classes = 2, set = 2086, epic = 272780 }, -- Premier Chevalier Gauntlets
    [272720] = { slot = "waist", quality = 3, faction = "Alliance", classes = 2, epic = 272779 }, -- Premier Chevalier Cinch
    [272721] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 2, epic = 272778 }, -- Premier Chevalier Armsplints
    [272722] = { slot = "chest", quality = 3, faction = "Alliance", classes = 128, set = 343, epic = 272752 }, -- Premier Silk Raiment
    [272723] = { slot = "legs", quality = 3, faction = "Alliance", classes = 128, set = 343, epic = 272751 }, -- Premier Silk Leggings
    [272724] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 128, set = 343, epic = 272753 }, -- Premier Silk Spaulders
    [272725] = { slot = "head", quality = 3, faction = "Alliance", classes = 128, set = 343, epic = 272750 }, -- Premier Silk Crown
    [272726] = { slot = "chest", quality = 3, faction = "Alliance", classes = 8, set = 348, epic = 272762 }, -- Premier Leather Armor
    [272727] = { slot = "head", quality = 3, faction = "Alliance", classes = 8, set = 348, epic = 272764 }, -- Premier Leather Veil
    [272728] = { slot = "legs", quality = 3, faction = "Alliance", classes = 8, set = 348, epic = 272765 }, -- Premier Leather Legguards
    [272729] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 8, set = 348, epic = 272766 }, -- Premier Leather Spaulders
    [272730] = { slot = "chest", quality = 3, faction = "Alliance", classes = 1024, set = 381, epic = 272761 }, -- Premier Beasthide Tunic
    [272731] = { slot = "legs", quality = 3, faction = "Alliance", classes = 1024, set = 381, epic = 272759 }, -- Premier Beasthide Leggings
    [272732] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 1024, set = 381, epic = 272758 }, -- Premier Beasthide Epaulets
    [272733] = { slot = "head", quality = 3, faction = "Alliance", classes = 1024, set = 381, epic = 272760 }, -- Premier Beasthide Shroud
    [272734] = { slot = "chest", quality = 3, faction = "Alliance", classes = 4, set = 362, epic = 272775 }, -- Premier Chainmail Hauberk
    [272735] = { slot = "legs", quality = 3, faction = "Alliance", classes = 4, set = 362, epic = 272776 }, -- Premier Chainmail Leggings
    [272736] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 4, set = 362, epic = 272777 }, -- Premier Chainmail Pauldrons
    [272737] = { slot = "head", quality = 3, faction = "Alliance", classes = 4, set = 362, epic = 272774 }, -- Premier Chainmail Helmet
    [272738] = { slot = "head", quality = 3, faction = "Alliance", classes = 1, set = 282, epic = 272787 }, -- Premier Plate Helm
    [272739] = { slot = "chest", quality = 3, faction = "Alliance", classes = 1, set = 282, epic = 272786 }, -- Premier Plate Chestguard
    [272740] = { slot = "legs", quality = 3, faction = "Alliance", classes = 1, set = 282, epic = 272788 }, -- Premier Plate Leggings
    [272741] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 1, set = 282, epic = 272789 }, -- Premier Plate Pauldrons
    [272742] = { slot = "chest", quality = 3, faction = "Alliance", classes = 2, set = 2086, epic = 272782 }, -- Premier Chevalier Breastplate
    [272743] = { slot = "head", quality = 3, faction = "Alliance", classes = 2, set = 2086, epic = 272783 }, -- Premier Chevalier Headguard
    [272744] = { slot = "legs", quality = 3, faction = "Alliance", classes = 2, set = 2086, epic = 272784 }, -- Premier Chevalier Leggings
    [272745] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 2, set = 2086, epic = 272785 }, -- Premier Chevalier Shoulders
    [272746] = { slot = "feet", quality = 4, faction = "Alliance", classes = 128, set = 388 }, -- Premier Knight-Champion's Silk Footwraps
    [272747] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 128 }, -- Premier Knight-Captain's Silk Bracers
    [272748] = { slot = "waist", quality = 4, faction = "Alliance", classes = 128 }, -- Premier Knight-Captain's Silk Sash
    [272749] = { slot = "hands", quality = 4, faction = "Alliance", classes = 128, set = 388 }, -- Premier Lieutenant Commander's Silk Gloves
    [272750] = { slot = "head", quality = 4, faction = "Alliance", classes = 128, set = 388 }, -- Premier Field Marshal's Silk Coronet
    [272751] = { slot = "legs", quality = 4, faction = "Alliance", classes = 128, set = 388 }, -- Premier Marshal's Silk Leggings
    [272752] = { slot = "chest", quality = 4, faction = "Alliance", classes = 128, set = 388 }, -- Premier Field Marshal's Silk Vestments
    [272753] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 128, set = 388 }, -- Premier Marshal's Silk Spaulders
    [272754] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 1024 }, -- Premier Knight-Captain's Beasthide Bracers
    [272755] = { slot = "feet", quality = 4, faction = "Alliance", classes = 8, set = 394 }, -- Premier Knight-Champion's Leather Footguards
    [272756] = { slot = "waist", quality = 4, faction = "Alliance", classes = 1024 }, -- Premier Knight-Captain's Beasthide Waistguard
    [272757] = { slot = "hands", quality = 4, faction = "Alliance", classes = 1024, set = 397 }, -- Premier Lieutenant Commander's Beasthide Gauntlets
    [272758] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 1024, set = 397 }, -- Premier Marshal's Beasthide Spaulders
    [272759] = { slot = "legs", quality = 4, faction = "Alliance", classes = 1024, set = 397 }, -- Premier Marshal's Beasthide Legguards
    [272760] = { slot = "head", quality = 4, faction = "Alliance", classes = 1024, set = 397 }, -- Premier Field Marshal's Beasthide Helmet
    [272761] = { slot = "chest", quality = 4, faction = "Alliance", classes = 1024, set = 397 }, -- Premier Field Marshal's Beasthide Breastplate
    [272762] = { slot = "chest", quality = 4, faction = "Alliance", classes = 8, set = 394 }, -- Premier Field Marshal's Leather Chestpiece
    [272763] = { slot = "hands", quality = 4, faction = "Alliance", classes = 8, set = 394 }, -- Premier Lieutenant Commander's Leather Handgrips
    [272764] = { slot = "head", quality = 4, faction = "Alliance", classes = 8, set = 394 }, -- Premier Field Marshal's Leather Mask
    [272765] = { slot = "legs", quality = 4, faction = "Alliance", classes = 8, set = 394 }, -- Premier Marshal's Leather Leggings
    [272766] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 8, set = 394 }, -- Premier Marshal's Leather Epaulets
    [272767] = { slot = "waist", quality = 4, faction = "Alliance", classes = 8 }, -- Premier Knight-Captain's Leather Cinch
    [272768] = { slot = "feet", quality = 4, faction = "Alliance", classes = 1024, set = 397 }, -- Premier Knight-Champion's Beasthide Boots
    [272769] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 8 }, -- Premier Knight-Captain's Leather Armsplints
    [272770] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 4 }, -- Premier Knight-Captain's Chainmail Bracers
    [272771] = { slot = "feet", quality = 4, faction = "Alliance", classes = 4, set = 395 }, -- Premier Knight-Champion's Chainmail Boots
    [272772] = { slot = "hands", quality = 4, faction = "Alliance", classes = 4, set = 395 }, -- Premier Lieutenant Commander's Chainmail Grips
    [272773] = { slot = "waist", quality = 4, faction = "Alliance", classes = 4 }, -- Premier Knight-Captain's Chainmail Girdle
    [272774] = { slot = "head", quality = 4, faction = "Alliance", classes = 4, set = 395 }, -- Premier Field Marshal's Chainmail Helm
    [272775] = { slot = "chest", quality = 4, faction = "Alliance", classes = 4, set = 395 }, -- Premier Field Marshal's Chainmail Breastplate
    [272776] = { slot = "legs", quality = 4, faction = "Alliance", classes = 4, set = 395 }, -- Premier Marshal's Chainmail Legguards
    [272777] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 4, set = 395 }, -- Premier Marshal's Chainmail Spaulders
    [272778] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 2 }, -- Premier Knight-Captain's Chevalier Armguards
    [272779] = { slot = "waist", quality = 4, faction = "Alliance", classes = 2 }, -- Premier Knight-Captain's Chevalier Belt
    [272780] = { slot = "hands", quality = 4, faction = "Alliance", classes = 2, set = 2087 }, -- Premier Lieutenant Commander's Chevalier Gloves
    [272781] = { slot = "feet", quality = 4, faction = "Alliance", classes = 2, set = 2087 }, -- Premier Knight-Champion's Chevalier Boots
    [272782] = { slot = "chest", quality = 4, faction = "Alliance", classes = 2, set = 2087 }, -- Premier Field Marshal's Chevalier Chestplate
    [272783] = { slot = "head", quality = 4, faction = "Alliance", classes = 2, set = 2087 }, -- Premier Field Marshal's Chevalier Faceguard
    [272784] = { slot = "legs", quality = 4, faction = "Alliance", classes = 2, set = 2087 }, -- Premier Marshal's Chevalier Legplates
    [272785] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 2, set = 2087 }, -- Premier Marshal's Chevalier Pauldrons
    [272786] = { slot = "chest", quality = 4, faction = "Alliance", classes = 1, set = 384 }, -- Premier Field Marshal's Plate Armor
    [272787] = { slot = "head", quality = 4, faction = "Alliance", classes = 1, set = 384 }, -- Premier Field Marshal's Plate Helm
    [272788] = { slot = "legs", quality = 4, faction = "Alliance", classes = 1, set = 384 }, -- Premier Marshal's Plate Legguards
    [272789] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 1, set = 384 }, -- Premier Marshal's Plate Shoulderguards
    [272790] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 1 }, -- Premier Knight-Captain's Plate Bracers
    [272791] = { slot = "waist", quality = 4, faction = "Alliance", classes = 1 }, -- Premier Knight-Captain's Plate Girdle
    [272792] = { slot = "feet", quality = 4, faction = "Alliance", classes = 1, set = 384 }, -- Premier Knight-Champion's Plate Boots
    [272793] = { slot = "hands", quality = 4, faction = "Alliance", classes = 1, set = 384 }, -- Premier Lieutenant Commander's Plate Gauntlets
    [272794] = { slot = "feet", quality = 3, faction = "Alliance", classes = 256, set = 346, epic = 272807 }, -- Premier Dreadweave Boots
    [272795] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 256, epic = 272806 }, -- Premier Dreadweave Bracers
    [272796] = { slot = "hands", quality = 3, faction = "Alliance", classes = 256, set = 346, epic = 272808 }, -- Premier Dreadweave Gloves
    [272797] = { slot = "waist", quality = 3, faction = "Alliance", classes = 256, epic = 272809 }, -- Premier Dreadweave Belt
    [272800] = { slot = "chest", quality = 3, faction = "Alliance", classes = 256, set = 346, epic = 272805 }, -- Premier Dreadweave Robe
    [272801] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 256, set = 346, epic = 272804 }, -- Premier Dreadweave Mantle
    [272802] = { slot = "head", quality = 4, faction = "Alliance", classes = 256, set = 392 }, -- Premier Field Marshal's Dreadweave Coronal
    [272803] = { slot = "legs", quality = 4, faction = "Alliance", classes = 256, set = 392 }, -- Premier Marshal's Dreadweave Leggings
    [272804] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 256, set = 392 }, -- Premier Marshal's Dreadweave Shoulders
    [272805] = { slot = "chest", quality = 4, faction = "Alliance", classes = 256, set = 392 }, -- Premier Field Marshal's Dreadweave Robe
    [272806] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 256 }, -- Premier Knight-Captain's Dreadweave Cuffs
    [272807] = { slot = "feet", quality = 4, faction = "Alliance", classes = 256, set = 392 }, -- Premier Knight-Champion's Dreadweave Boots
    [272808] = { slot = "hands", quality = 4, faction = "Alliance", classes = 256, set = 392 }, -- Premier Lieutenant Commander's Dreadweave Gloves
    [272809] = { slot = "waist", quality = 4, faction = "Alliance", classes = 256 }, -- Premier Knight-Captain's Dreadweave Sash
    [272810] = { slot = "feet", quality = 3, faction = "Alliance", classes = 16, set = 344, epic = 272823 }, -- Premier Voidcloth Boots
    [272811] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 16, epic = 272822 }, -- Premier Voidcloth Cuffs
    [272812] = { slot = "hands", quality = 3, faction = "Alliance", classes = 16, set = 344, epic = 272824 }, -- Premier Voidcloth Gloves
    [272813] = { slot = "waist", quality = 3, faction = "Alliance", classes = 16, epic = 272825 }, -- Premier Voidcloth Cord
    [272814] = { slot = "head", quality = 3, faction = "Alliance", classes = 16, set = 344, epic = 272818 }, -- Premier Voidcloth Diadem
    [272815] = { slot = "legs", quality = 3, faction = "Alliance", classes = 16, set = 344, epic = 272819 }, -- Premier Voidcloth Leggings
    [272816] = { slot = "chest", quality = 3, faction = "Alliance", classes = 16, set = 344, epic = 272821 }, -- Premier Voidcloth Robes
    [272817] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 16, set = 344, epic = 272820 }, -- Premier Voidcloth Amice
    [272818] = { slot = "head", quality = 4, faction = "Alliance", classes = 16, set = 389 }, -- Premier Field Marshal's Voidcloth Headdress
    [272819] = { slot = "legs", quality = 4, faction = "Alliance", classes = 16, set = 389 }, -- Premier Marshal's Voidcloth Pants
    [272820] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 16, set = 389 }, -- Premier Marshal's Voidcloth Mantle
    [272821] = { slot = "chest", quality = 4, faction = "Alliance", classes = 16, set = 389 }, -- Premier Field Marshal's Voidcloth Vestments
    [272822] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 16 }, -- Premier Knight-Captain's Voidcloth Bracers
    [272823] = { slot = "feet", quality = 4, faction = "Alliance", classes = 16, set = 389 }, -- Premier Knight-Champion's Voidcloth Sandals
    [272824] = { slot = "hands", quality = 4, faction = "Alliance", classes = 16, set = 389 }, -- Premier Lieutenant Commander's Voidcloth Gloves
    [272825] = { slot = "waist", quality = 4, faction = "Alliance", classes = 16 }, -- Premier Knight-Captain's Voidcloth Sash
    [272828] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 1, epic = 272790 }, -- Premier Plate Wristguards
    [272830] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 4, epic = 272770 }, -- Premier Chainmail Armguards
    [272834] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 1024, epic = 273397 }, -- Premier Dreamhide Armsplints
    [272835] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 1024, epic = 273389 }, -- Premier Lunarhide Armsplints
    [272838] = { slot = "shield", quality = 4, faction = "Alliance", classes = 67 }, -- Premier Grand Marshal's Aegis
    [272839] = { slot = "onehand", quality = 4, faction = "Alliance", classes = 79 }, -- Premier Grand Marshal's Handaxe
    [272840] = { slot = "twohand", quality = 4, faction = "Alliance", classes = 71 }, -- Premier Grand Marshal's Sunderer
    [272841] = { slot = "ranged", quality = 4, faction = "Alliance", classes = 13 }, -- Premier Grand Marshal's Bullseye
    [272842] = { slot = "ranged", quality = 4, faction = "Alliance", classes = 13 }, -- Premier Grand Marshal's Repeater
    [272843] = { slot = "onehand", quality = 4, faction = "Alliance", classes = 1501 }, -- Premier Grand Marshal's Dirk
    [272844] = { slot = "mainhand", quality = 4, faction = "Alliance", classes = 1101 }, -- Premier Grand Marshal's Right Hand Blade
    [272845] = { slot = "offhand", quality = 4, faction = "Alliance", classes = 77 }, -- Premier Grand Marshal's Left Hand Blade
    [272846] = { slot = "ranged", quality = 4, faction = "Alliance", classes = 13 }, -- Premier Grand Marshal's Hand Cannon
    [272847] = { slot = "onehand", quality = 4, faction = "Alliance", classes = 1115 }, -- Premier Grand Marshal's Punisher
    [272848] = { slot = "twohand", quality = 4, faction = "Alliance", classes = 1091 }, -- Premier Grand Marshal's Battle Hammer
    [272849] = { slot = "twohand", quality = 4, faction = "Alliance", classes = 1031 }, -- Premier Grand Marshal's Glaive
    [272850] = { slot = "twohand", quality = 4, faction = "Alliance", classes = 1493 }, -- Premier Grand Marshal's Stave
    [272851] = { slot = "twohand", quality = 4, faction = "Alliance", classes = 7 }, -- Premier Grand Marshal's Claymore
    [272852] = { slot = "chest", quality = 3, faction = "Alliance", classes = 2, set = 401, epic = 273331 }, -- Premier Luminous Breastplate
    [272853] = { slot = "legs", quality = 3, faction = "Alliance", classes = 2, set = 401, epic = 273333 }, -- Premier Luminous Leggings
    [272854] = { slot = "head", quality = 3, faction = "Alliance", classes = 2, set = 401, epic = 273332 }, -- Premier Luminous Headguard
    [272855] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 2, set = 401, epic = 273334 }, -- Premier Luminous Shoulders
    [272856] = { slot = "mainhand", quality = 4, faction = "Alliance", classes = 1501 }, -- Premier Grand Marshal's Mageblade
    [272857] = { slot = "mainhand", quality = 4, faction = "Alliance", classes = 1115 }, -- Premier Grand Marshal's Warhammer
    [272858] = { slot = "twohand", quality = 4, faction = "Alliance", classes = 1091 }, -- Premier Grand Marshal's Demolisher
    [272859] = { slot = "onehand", quality = 4, faction = "Alliance", classes = 399 }, -- Premier Grand Marshal's Swiftblade
    [273324] = { slot = "waist", quality = 3, faction = "Horde", classes = 1, epic = 272512 }, -- Premier Mortarplate Girdle
    [273325] = { slot = "waist", quality = 3, faction = "Alliance", classes = 1, epic = 272791 }, -- Premier Plate Girdle
    [273327] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 2 }, -- Premier Knight-Captain's Luminous Armguards
    [273328] = { slot = "waist", quality = 4, faction = "Alliance", classes = 2 }, -- Premier Knight-Captain's Luminous Belt
    [273329] = { slot = "hands", quality = 4, faction = "Alliance", classes = 2, set = 402 }, -- Premier Lieutenant Commander's Luminous Gloves
    [273330] = { slot = "feet", quality = 4, faction = "Alliance", classes = 2, set = 402 }, -- Premier Knight-Champion's Luminous Boots
    [273331] = { slot = "chest", quality = 4, faction = "Alliance", classes = 2, set = 402 }, -- Premier Field Marshal's Luminous Chestplate
    [273332] = { slot = "head", quality = 4, faction = "Alliance", classes = 2, set = 402 }, -- Premier Field Marshal's Luminous Faceguard
    [273333] = { slot = "legs", quality = 4, faction = "Alliance", classes = 2, set = 402 }, -- Premier Marshal's Luminous Legplates
    [273334] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 2, set = 402 }, -- Premier Marshal's Luminous Pauldrons
    [273336] = { slot = "feet", quality = 4, faction = "Horde", classes = 64, set = 2095 }, -- Premier Centurion's Mail Boots
    [273337] = { slot = "hands", quality = 4, faction = "Horde", classes = 64, set = 2095 }, -- Premier Champion's Mail Gauntlets
    [273338] = { slot = "waist", quality = 4, faction = "Horde", classes = 64 }, -- Premier Legionnaire's Mail Waistband
    [273339] = { slot = "wrist", quality = 4, faction = "Horde", classes = 64 }, -- Premier Legionnaire's Mail Bracers
    [273340] = { slot = "chest", quality = 4, faction = "Horde", classes = 64, set = 2095 }, -- Premier Warlord's Mail Armor
    [273341] = { slot = "head", quality = 4, faction = "Horde", classes = 64, set = 2095 }, -- Premier Warlord's Mail Helm
    [273342] = { slot = "legs", quality = 4, faction = "Horde", classes = 64, set = 2095 }, -- Premier General's Mail Leggings
    [273343] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 64, set = 2095 }, -- Premier General's Mail Spaulders
    [273344] = { slot = "feet", quality = 4, faction = "Horde", classes = 64, set = 2091 }, -- Premier Centurion's Ringmail Boots
    [273345] = { slot = "hands", quality = 4, faction = "Horde", classes = 64, set = 2091 }, -- Premier Champion's Ringmail Gauntlets
    [273346] = { slot = "waist", quality = 4, faction = "Horde", classes = 64 }, -- Premier Legionnaire's Ringmail Waistband
    [273347] = { slot = "wrist", quality = 4, faction = "Horde", classes = 64 }, -- Premier Legionnaire's Ringmail Bracers
    [273348] = { slot = "chest", quality = 4, faction = "Horde", classes = 64, set = 2091 }, -- Premier Warlord's Ringmail Armor
    [273349] = { slot = "head", quality = 4, faction = "Horde", classes = 64, set = 2091 }, -- Premier Warlord's Ringmail Helm
    [273350] = { slot = "legs", quality = 4, faction = "Horde", classes = 64, set = 2091 }, -- Premier General's Ringmail Leggings
    [273351] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 64, set = 2091 }, -- Premier General's Ringmail Spaulders
    [273352] = { slot = "waist", quality = 3, faction = "Horde", classes = 64, epic = 272540 }, -- Premier Linked Girdle
    [273353] = { slot = "wrist", quality = 3, faction = "Horde", classes = 64, epic = 273339 }, -- Premier Mail Wristguards
    [273355] = { slot = "feet", quality = 3, faction = "Horde", classes = 64, set = 2090, epic = 273344 }, -- Premier Ringmail Walkers
    [273356] = { slot = "head", quality = 3, faction = "Horde", classes = 64, set = 2090, epic = 273349 }, -- Premier Ringmail Helm
    [273357] = { slot = "chest", quality = 3, faction = "Horde", classes = 64, set = 2090, epic = 273348 }, -- Premier Ringmail Chestpiece
    [273358] = { slot = "hands", quality = 3, faction = "Horde", classes = 64, set = 2090, epic = 273345 }, -- Premier Ringmail Vices
    [273359] = { slot = "legs", quality = 3, faction = "Horde", classes = 64, set = 2090, epic = 273350 }, -- Premier Ringmail Legguards
    [273360] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 64, set = 2090, epic = 273351 }, -- Premier Ringmail Pauldrons
    [273361] = { slot = "wrist", quality = 3, faction = "Horde", classes = 64, epic = 273347 }, -- Premier Ringmail Wristguards
    [273362] = { slot = "waist", quality = 3, faction = "Horde", classes = 64, epic = 273346 }, -- Premier Ringmail Girdle
    [273363] = { slot = "hands", quality = 3, faction = "Alliance", classes = 2, set = 401, epic = 273329 }, -- Premier Luminous Gauntlets
    [273364] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 2, epic = 273327 }, -- Premier Luminous Armsplints
    [273365] = { slot = "feet", quality = 3, faction = "Alliance", classes = 2, set = 401, epic = 273330 }, -- Premier Luminous Sabatons
    [273366] = { slot = "waist", quality = 3, faction = "Alliance", classes = 2, epic = 273328 }, -- Premier Luminous Cinch
    [273367] = { slot = "waist", quality = 3, faction = "Horde", classes = 1024, epic = 273420 }, -- Premier Kodohide Waistband
    [273368] = { slot = "hands", quality = 3, faction = "Alliance", classes = 1024, set = 2081, epic = 273391 }, -- Premier Lunarhide Gloves
    [273369] = { slot = "waist", quality = 3, faction = "Alliance", classes = 1024, epic = 273390 }, -- Premier Lunarhide Girdle
    [273370] = { slot = "feet", quality = 3, faction = "Alliance", classes = 1024, set = 2081, epic = 273396 }, -- Premier Lunarhide Footwraps
    [273371] = { slot = "chest", quality = 3, faction = "Alliance", classes = 1024, set = 2081, epic = 273395 }, -- Premier Lunarhide Tunic
    [273372] = { slot = "waist", quality = 3, faction = "Horde", classes = 64, epic = 273338 }, -- Premier Mail Girdle
    [273373] = { slot = "legs", quality = 3, faction = "Alliance", classes = 1024, set = 551, epic = 273401 }, -- Premier Dreamhide Leggings
    [273374] = { slot = "head", quality = 3, faction = "Alliance", classes = 1024, set = 551, epic = 273402 }, -- Premier Dreamhide Headguard
    [273375] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 1024, set = 551, epic = 273400 }, -- Premier Dreamhide Shoulders
    [273377] = { slot = "hands", quality = 3, faction = "Alliance", classes = 1024, set = 551, epic = 273399 }, -- Premier Dreamhide Gloves
    [273378] = { slot = "waist", quality = 3, faction = "Alliance", classes = 1024, epic = 273398 }, -- Premier Dreamhide Girdle
    [273379] = { slot = "feet", quality = 3, faction = "Alliance", classes = 1024, set = 551, epic = 273404 }, -- Premier Dreamhide Footwraps
    [273380] = { slot = "chest", quality = 3, faction = "Alliance", classes = 1024, set = 551, epic = 273403 }, -- Premier Dreamhide Tunic
    [273381] = { slot = "wrist", quality = 3, faction = "Horde", classes = 1024, epic = 273409 }, -- Premier Wyrmhide Armguards
    [273382] = { slot = "hands", quality = 3, faction = "Horde", classes = 1024, set = 2080, epic = 273411 }, -- Premier Wyrmhide Gauntlets
    [273383] = { slot = "feet", quality = 3, faction = "Horde", classes = 1024, set = 2080, epic = 273410 }, -- Premier Wyrmhide Treads
    [273384] = { slot = "chest", quality = 3, faction = "Horde", classes = 1024, set = 2080, epic = 273405 }, -- Premier Wyrmhide Chestpiece
    [273385] = { slot = "legs", quality = 3, faction = "Horde", classes = 1024, set = 2080, epic = 273408 }, -- Premier Wyrmhide Leggings
    [273386] = { slot = "head", quality = 3, faction = "Horde", classes = 1024, set = 2080, epic = 273406 }, -- Premier Wyrmhide Headguard
    [273387] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 1024, set = 2080, epic = 273407 }, -- Premier Wyrmhide Shoulders
    [273388] = { slot = "waist", quality = 3, faction = "Horde", classes = 1024, epic = 273412 }, -- Premier Wyrmhide Waistband
    [273389] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 1024 }, -- Premier Knight-Captain's Lunarhide Bracers
    [273390] = { slot = "waist", quality = 4, faction = "Alliance", classes = 1024 }, -- Premier Knight-Captain's Lunarhide Waistguard
    [273391] = { slot = "hands", quality = 4, faction = "Alliance", classes = 1024, set = 2078 }, -- Premier Lieutenant Commander's Lunarhide Gauntlets
    [273392] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 1024, set = 2078 }, -- Premier Marshal's Lunarhide Spaulders
    [273393] = { slot = "legs", quality = 4, faction = "Alliance", classes = 1024, set = 2078 }, -- Premier Marshal's Lunarhide Legguards
    [273394] = { slot = "head", quality = 4, faction = "Alliance", classes = 1024, set = 2078 }, -- Premier Field Marshal's Lunarhide Helmet
    [273395] = { slot = "chest", quality = 4, faction = "Alliance", classes = 1024, set = 2078 }, -- Premier Field Marshal's Lunarhide Breastplate
    [273396] = { slot = "feet", quality = 4, faction = "Alliance", classes = 1024, set = 2078 }, -- Premier Knight-Champion's Lunarhide Boots
    [273397] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 1024 }, -- Premier Knight-Captain's Dreamhide Bracers
    [273398] = { slot = "waist", quality = 4, faction = "Alliance", classes = 1024 }, -- Premier Knight-Captain's Dreamhide Waistguard
    [273399] = { slot = "hands", quality = 4, faction = "Alliance", classes = 1024, set = 2077 }, -- Premier Lieutenant Commander's Dreamhide Gauntlets
    [273400] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 1024, set = 2077 }, -- Premier Marshal's Dreamhide Spaulders
    [273401] = { slot = "legs", quality = 4, faction = "Alliance", classes = 1024, set = 2077 }, -- Premier Marshal's Dreamhide Legguards
    [273402] = { slot = "head", quality = 4, faction = "Alliance", classes = 1024, set = 2077 }, -- Premier Field Marshal's Dreamhide Helmet
    [273403] = { slot = "chest", quality = 4, faction = "Alliance", classes = 1024, set = 2077 }, -- Premier Field Marshal's Dreamhide Breastplate
    [273404] = { slot = "feet", quality = 4, faction = "Alliance", classes = 1024, set = 2077 }, -- Premier Knight-Champion's Dreamhide Boots
    [273405] = { slot = "chest", quality = 4, faction = "Horde", classes = 1024, set = 2079 }, -- Premier Warlord's Wyrmhide Hauberk
    [273406] = { slot = "head", quality = 4, faction = "Horde", classes = 1024, set = 2079 }, -- Premier Warlord's Wyrmhide Helmet
    [273407] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 1024, set = 2079 }, -- Premier General's Wyrmhide Epaulets
    [273408] = { slot = "legs", quality = 4, faction = "Horde", classes = 1024, set = 2079 }, -- Premier General's Wyrmhide Leggings
    [273409] = { slot = "wrist", quality = 4, faction = "Horde", classes = 1024 }, -- Premier Legionnaire's Wyrmhide Bracers
    [273410] = { slot = "feet", quality = 4, faction = "Horde", classes = 1024, set = 2079 }, -- Premier Centurion's Wyrmhide Boots
    [273411] = { slot = "hands", quality = 4, faction = "Horde", classes = 1024, set = 2079 }, -- Premier Champion's Wyrmhide Gloves
    [273412] = { slot = "waist", quality = 4, faction = "Horde", classes = 1024 }, -- Premier Legionnaire's Wyrmhide Belt
    [273413] = { slot = "chest", quality = 4, faction = "Horde", classes = 1024, set = 2076 }, -- Premier Warlord's Kodohide Hauberk
    [273414] = { slot = "head", quality = 4, faction = "Horde", classes = 1024, set = 2076 }, -- Premier Warlord's Kodohide Helmet
    [273415] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 1024, set = 2076 }, -- Premier General's Kodohide Epaulets
    [273416] = { slot = "legs", quality = 4, faction = "Horde", classes = 1024, set = 2076 }, -- Premier General's Kodohide Leggings
    [273417] = { slot = "wrist", quality = 4, faction = "Horde", classes = 1024 }, -- Premier Legionnaire's Kodohide Bracers
    [273418] = { slot = "feet", quality = 4, faction = "Horde", classes = 1024, set = 2076 }, -- Premier Centurion's Kodohide Boots
    [273419] = { slot = "hands", quality = 4, faction = "Horde", classes = 1024, set = 2076 }, -- Premier Champion's Kodohide Gloves
    [273420] = { slot = "waist", quality = 4, faction = "Horde", classes = 1024 }, -- Premier Legionnaire's Kodohide Belt
    [273421] = { slot = "head", quality = 4, faction = "Alliance", classes = 16, set = 2074 }, -- Premier Field Marshal's Mooncloth Headdress
    [273422] = { slot = "legs", quality = 4, faction = "Alliance", classes = 16, set = 2074 }, -- Premier Marshal's Mooncloth Pants
    [273423] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 16, set = 2074 }, -- Premier Marshal's Mooncloth Mantle
    [273424] = { slot = "chest", quality = 4, faction = "Alliance", classes = 16, set = 2074 }, -- Premier Field Marshal's Mooncloth Vestments
    [273425] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 16 }, -- Premier Knight-Captain's Mooncloth Bracers
    [273426] = { slot = "feet", quality = 4, faction = "Alliance", classes = 16, set = 2074 }, -- Premier Knight-Champion's Mooncloth Sandals
    [273427] = { slot = "hands", quality = 4, faction = "Alliance", classes = 16, set = 2074 }, -- Premier Lieutenant Commander's Mooncloth Gloves
    [273428] = { slot = "waist", quality = 4, faction = "Alliance", classes = 16 }, -- Premier Knight-Captain's Mooncloth Sash
    [273429] = { slot = "feet", quality = 4, faction = "Horde", classes = 16, set = 2073 }, -- Premier Centurion's Silken Boots
    [273430] = { slot = "wrist", quality = 4, faction = "Horde", classes = 16 }, -- Premier Legionnaire's Silken Bracers
    [273431] = { slot = "hands", quality = 4, faction = "Horde", classes = 16, set = 2073 }, -- Premier Champion's Silken Gloves
    [273432] = { slot = "waist", quality = 4, faction = "Horde", classes = 16 }, -- Premier Legionnaire's Silken Cinch
    [273433] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 16, set = 2073 }, -- Premier General's Silken Mantle
    [273434] = { slot = "head", quality = 4, faction = "Horde", classes = 16, set = 2073 }, -- Premier Warlord's Silken Cowl
    [273435] = { slot = "chest", quality = 4, faction = "Horde", classes = 16, set = 2073 }, -- Premier Warlord's Silken Robes
    [273436] = { slot = "legs", quality = 4, faction = "Horde", classes = 16, set = 2073 }, -- Premier General's Silken Leggings
    [273443] = { slot = "feet", quality = 3, faction = "Alliance", classes = 16, set = 2075, epic = 273426 }, -- Premier Mooncloth Boots
    [273444] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 16, epic = 273425 }, -- Premier Mooncloth Cuffs
    [273445] = { slot = "hands", quality = 3, faction = "Alliance", classes = 16, set = 2075, epic = 273427 }, -- Premier Mooncloth Gloves
    [273447] = { slot = "legs", quality = 3, faction = "Alliance", classes = 16, set = 2075, epic = 273422 }, -- Premier Mooncloth Leggings
    [273448] = { slot = "chest", quality = 3, faction = "Alliance", classes = 16, set = 2075, epic = 273424 }, -- Premier Mooncloth Robes
    [273449] = { slot = "waist", quality = 3, faction = "Alliance", classes = 16, epic = 273428 }, -- Premier Mooncloth Cord
    [273450] = { slot = "wrist", quality = 3, faction = "Horde", classes = 16, epic = 273430 }, -- Premier Silken Cuffs
    [274176] = { slot = "feet", quality = 3, faction = "Alliance", classes = 64, set = 2096, epic = 274198 }, -- Premier Scalemail Walkers
    [274177] = { slot = "hands", quality = 3, faction = "Alliance", classes = 64, set = 2088, epic = 274184 }, -- Premier Flatmail Grips
    [274178] = { slot = "head", quality = 3, faction = "Alliance", classes = 64, set = 2096, epic = 274203 }, -- Premier Scalemail Helm
    [274179] = { slot = "chest", quality = 3, faction = "Alliance", classes = 64, set = 2096, epic = 274202 }, -- Premier Scalemail Chestpiece
    [274180] = { slot = "legs", quality = 3, faction = "Alliance", classes = 64, set = 2088, epic = 274189 }, -- Premier Flatmail Leggings
    [274181] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 64, set = 2088, epic = 274190 }, -- Premier Flatmail Shoulders
    [274182] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 64, epic = 274186 }, -- Premier Flatmail Wristguards
    [274183] = { slot = "feet", quality = 4, faction = "Alliance", classes = 64, set = 2089 }, -- Premier Knight-Champion's Flatmail Boots
    [274184] = { slot = "hands", quality = 4, faction = "Alliance", classes = 64, set = 2089 }, -- Premier Lieutenant Commander's Flatmail Gauntlets
    [274185] = { slot = "waist", quality = 4, faction = "Alliance", classes = 64 }, -- Premier Knight-Captain's Flatmail Waistband
    [274186] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 64 }, -- Premier Knight-Captain's Flatmail Bracers
    [274187] = { slot = "chest", quality = 4, faction = "Alliance", classes = 64, set = 2089 }, -- Premier Field Marshal's Flatmail Armor
    [274188] = { slot = "head", quality = 4, faction = "Alliance", classes = 64, set = 2089 }, -- Premier Field Marshal's Flatmail Helm
    [274189] = { slot = "legs", quality = 4, faction = "Alliance", classes = 64, set = 2089 }, -- Premier Marshal's Flatmail Leggings
    [274190] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 64, set = 2089 }, -- Premier Marshal's Flatmail Spaulders
    [274192] = { slot = "feet", quality = 3, faction = "Alliance", classes = 64, set = 2088, epic = 274183 }, -- Premier Flatmail Greaves
    [274193] = { slot = "hands", quality = 3, faction = "Alliance", classes = 64, set = 2096, epic = 274199 }, -- Premier Scalemail Vices
    [274194] = { slot = "chest", quality = 3, faction = "Alliance", classes = 64, set = 2088, epic = 274187 }, -- Premier Flatmail Hauberk
    [274195] = { slot = "legs", quality = 3, faction = "Alliance", classes = 64, set = 2096, epic = 274204 }, -- Premier Scalemail Legguards
    [274196] = { slot = "head", quality = 3, faction = "Alliance", classes = 64, set = 2088, epic = 274188 }, -- Premier Flatmail Headguard
    [274197] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 64, set = 2096, epic = 274205 }, -- Premier Scalemail Pauldrons
    [274198] = { slot = "feet", quality = 4, faction = "Alliance", classes = 64, set = 2097 }, -- Premier Knight-Champion's Scalemail Boots
    [274199] = { slot = "hands", quality = 4, faction = "Alliance", classes = 64, set = 2097 }, -- Premier Lieutenant Commander's Scalemail Gauntlets
    [274200] = { slot = "waist", quality = 4, faction = "Alliance", classes = 64 }, -- Premier Knight-Captain's Scalemail Waistband
    [274201] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 64 }, -- Premier Knight-Captain's Scalemail Bracers
    [274202] = { slot = "chest", quality = 4, faction = "Alliance", classes = 64, set = 2097 }, -- Premier Field Marshal's Scalemail Armor
    [274203] = { slot = "head", quality = 4, faction = "Alliance", classes = 64, set = 2097 }, -- Premier Field Marshal's Scalemail Helm
    [274204] = { slot = "legs", quality = 4, faction = "Alliance", classes = 64, set = 2097 }, -- Premier Marshal's Scalemail Leggings
    [274205] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 64, set = 2097 }, -- Premier Marshal's Scalemail Spaulders
    [274206] = { slot = "feet", quality = 4, faction = "Alliance", classes = 64, set = 2093 }, -- Premier Knight-Champion's Linkmail Boots
    [274207] = { slot = "hands", quality = 4, faction = "Alliance", classes = 64, set = 2093 }, -- Premier Lieutenant Commander's Linkmail Gauntlets
    [274208] = { slot = "waist", quality = 4, faction = "Alliance", classes = 64 }, -- Premier Knight-Captain's Linkmail Waistband
    [274209] = { slot = "wrist", quality = 4, faction = "Alliance", classes = 64 }, -- Premier Knight-Captain's Linkmail Bracers
    [274210] = { slot = "chest", quality = 4, faction = "Alliance", classes = 64, set = 2093 }, -- Premier Field Marshal's Linkmail Armor
    [274211] = { slot = "head", quality = 4, faction = "Alliance", classes = 64, set = 2093 }, -- Premier Field Marshal's Linkmail Helm
    [274212] = { slot = "legs", quality = 4, faction = "Alliance", classes = 64, set = 2093 }, -- Premier Marshal's Linkmail Leggings
    [274213] = { slot = "shoulder", quality = 4, faction = "Alliance", classes = 64, set = 2093 }, -- Premier Marshal's Linkmail Spaulders
    [274214] = { slot = "waist", quality = 3, faction = "Alliance", classes = 64, epic = 274185 }, -- Premier Flatmail Girdle
    [274215] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 64, epic = 274201 }, -- Premier Scalemail Wristguards
    [274217] = { slot = "feet", quality = 3, faction = "Alliance", classes = 64, set = 2092, epic = 274206 }, -- Premier Linkmail Walkers
    [274218] = { slot = "head", quality = 3, faction = "Alliance", classes = 64, set = 2092, epic = 274211 }, -- Premier Linkmail Helm
    [274219] = { slot = "chest", quality = 3, faction = "Alliance", classes = 64, set = 2092, epic = 274210 }, -- Premier Linkmail Chestpiece
    [274220] = { slot = "hands", quality = 3, faction = "Alliance", classes = 64, set = 2092, epic = 274207 }, -- Premier Linkmail Vices
    [274221] = { slot = "legs", quality = 3, faction = "Alliance", classes = 64, set = 2092, epic = 274212 }, -- Premier Linkmail Legguards
    [274222] = { slot = "shoulder", quality = 3, faction = "Alliance", classes = 64, set = 2092, epic = 274213 }, -- Premier Linkmail Pauldrons
    [274223] = { slot = "wrist", quality = 3, faction = "Alliance", classes = 64, epic = 274209 }, -- Premier Linkmail Wristguards
    [274224] = { slot = "waist", quality = 3, faction = "Alliance", classes = 64, epic = 274208 }, -- Premier Linkmail Girdle
    [274225] = { slot = "waist", quality = 3, faction = "Alliance", classes = 64, epic = 274200 }, -- Premier Scalemail Girdle
    [274226] = { slot = "feet", quality = 3, faction = "Horde", classes = 2, set = 2084, epic = 274237 }, -- Premier Scaled Sabatons
    [274227] = { slot = "hands", quality = 3, faction = "Horde", classes = 2, set = 2084, epic = 274236 }, -- Premier Scaled Gauntlets
    [274228] = { slot = "waist", quality = 3, faction = "Horde", classes = 2, epic = 274235 }, -- Premier Scaled Cinch
    [274229] = { slot = "wrist", quality = 3, faction = "Horde", classes = 2, epic = 274234 }, -- Premier Scaled Armsplints
    [274230] = { slot = "chest", quality = 3, faction = "Horde", classes = 2, set = 2084, epic = 274238 }, -- Premier Scaled Breastplate
    [274231] = { slot = "head", quality = 3, faction = "Horde", classes = 2, set = 2084, epic = 274239 }, -- Premier Scaled Headguard
    [274232] = { slot = "legs", quality = 3, faction = "Horde", classes = 2, set = 2084, epic = 274240 }, -- Premier Scaled Leggings
    [274233] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 2, set = 2084, epic = 274241 }, -- Premier Scaled Shoulders
    [274234] = { slot = "wrist", quality = 4, faction = "Horde", classes = 2 }, -- Premier Legionnaire's Scaled Armguards
    [274235] = { slot = "waist", quality = 4, faction = "Horde", classes = 2 }, -- Premier Legionnaire's Scaled Belt
    [274236] = { slot = "hands", quality = 4, faction = "Horde", classes = 2, set = 2085 }, -- Premier Champion's Scaled Gloves
    [274237] = { slot = "feet", quality = 4, faction = "Horde", classes = 2, set = 2085 }, -- Premier Centurion's Scaled Boots
    [274238] = { slot = "chest", quality = 4, faction = "Horde", classes = 2, set = 2085 }, -- Premier Warlord's Scaled Chestplate
    [274239] = { slot = "head", quality = 4, faction = "Horde", classes = 2, set = 2085 }, -- Premier Warlord's Scaled Faceguard
    [274240] = { slot = "legs", quality = 4, faction = "Horde", classes = 2, set = 2085 }, -- Premier General's Scaled Legplates
    [274241] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 2, set = 2085 }, -- Premier General's Scaled Pauldrons
    [274244] = { slot = "chest", quality = 3, faction = "Horde", classes = 2, set = 2082, epic = 274252 }, -- Premier Lamellar Breastplate
    [274245] = { slot = "legs", quality = 3, faction = "Horde", classes = 2, set = 2082, epic = 274254 }, -- Premier Lamellar Leggings
    [274246] = { slot = "head", quality = 3, faction = "Horde", classes = 2, set = 2082, epic = 274253 }, -- Premier Lamellar Headguard
    [274247] = { slot = "shoulder", quality = 3, faction = "Horde", classes = 2, set = 2082, epic = 274255 }, -- Premier Lamellar Shoulders
    [274248] = { slot = "wrist", quality = 4, faction = "Horde", classes = 2 }, -- Premier Legionnaire's Lamellar Armguards
    [274249] = { slot = "waist", quality = 4, faction = "Horde", classes = 2 }, -- Premier Legionnaire's Lamellar Belt
    [274250] = { slot = "hands", quality = 4, faction = "Horde", classes = 2, set = 2083 }, -- Premier Champion's Lamellar Gloves
    [274251] = { slot = "feet", quality = 4, faction = "Horde", classes = 2, set = 2083 }, -- Premier Centurion's Lamellar Boots
    [274252] = { slot = "chest", quality = 4, faction = "Horde", classes = 2, set = 2083 }, -- Premier Warlord's Lamellar Chestplate
    [274253] = { slot = "head", quality = 4, faction = "Horde", classes = 2, set = 2083 }, -- Premier Warlord's Lamellar Faceguard
    [274254] = { slot = "legs", quality = 4, faction = "Horde", classes = 2, set = 2083 }, -- Premier General's Lamellar Legplates
    [274255] = { slot = "shoulder", quality = 4, faction = "Horde", classes = 2, set = 2083 }, -- Premier General's Lamellar Pauldrons
    [274256] = { slot = "hands", quality = 3, faction = "Horde", classes = 2, set = 2082, epic = 274250 }, -- Premier Lamellar Gauntlets
    [274257] = { slot = "wrist", quality = 3, faction = "Horde", classes = 2, epic = 274248 }, -- Premier Lamellar Armsplints
    [274258] = { slot = "feet", quality = 3, faction = "Horde", classes = 2, set = 2082, epic = 274251 }, -- Premier Lamellar Sabatons
    [274259] = { slot = "waist", quality = 3, faction = "Horde", classes = 2, epic = 274249 }, -- Premier Lamellar Cinch
    [274444] = { slot = "trinket", quality = 3, faction = "Horde", essential = true }, -- Greater Insignia of the Horde
    [274445] = { slot = "trinket", quality = 3, faction = "Alliance", essential = true }, -- Greater Insignia of the Alliance
    [274968] = { slot = "neck", quality = 3, faction = "Horde" }, -- Premier Senior Sergeant's Insignia
    [274969] = { slot = "neck", quality = 3, faction = "Alliance" }, -- Premier Master Sergeant's Insignia
    [275437] = { slot = "waist", quality = 3, faction = "Horde", classes = 16, epic = 273432 }, -- Premier Silken Sash
    [278157] = { slot = "held", quality = 4, faction = "Alliance" }, -- Premier Grand Marshal's Tome of Restoration
    [278158] = { slot = "held", quality = 4, faction = "Alliance" }, -- Premier Grand Marshal's Tome of Power
    [278468] = { slot = "shield", quality = 4, faction = "Alliance", classes = 67 }, -- Premier Grand Marshal's Barricade
    [278469] = { slot = "shield", quality = 4, faction = "Horde", classes = 67 }, -- Premier High Warlord's Barricade
}

-- [item set ID] = { quality, faction, classes, pieces = item IDs, bonuses = { { pieces = how many are needed,
-- spell, stats = { by the names C_Item.GetItemStats gives }, none for a bonus that is no stat }, ... } }
ns.SETS = {
    [281] = { -- Champion's Battlegear
        quality = 3, faction = "Horde", classes = 1,
        pieces = { 272477, 272478, 272479, 272480, 272481, 272637 },
        bonuses = {
            { pieces = 2, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
            { pieces = 4, spell = 22738 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [282] = { -- Lieutenant Commander's Battlegear
        quality = 3, faction = "Alliance", classes = 1,
        pieces = { 272716, 272717, 272738, 272739, 272740, 272741 },
        bonuses = {
            { pieces = 2, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
            { pieces = 4, spell = 22738 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [301] = { -- Champion's Earthshaker
        quality = 3, faction = "Horde", classes = 64,
        pieces = { 272485, 272488, 272489, 272609, 272625, 272647 },
        bonuses = {
            { pieces = 2, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
            { pieces = 4, spell = 22804 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [343] = { -- Lieutenant Commander's Regalia
        quality = 3, faction = "Alliance", classes = 128,
        pieces = { 272701, 272703, 272722, 272723, 272724, 272725 },
        bonuses = {
            { pieces = 2, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
            { pieces = 4, spell = 23025 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [344] = { -- Lieutenant Commander's Raiment
        quality = 3, faction = "Alliance", classes = 16,
        pieces = { 272810, 272812, 272814, 272815, 272816, 272817 },
        bonuses = {
            { pieces = 2, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
            { pieces = 4, spell = 23044 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [345] = { -- Champion's Threads
        quality = 3, faction = "Horde", classes = 256,
        pieces = { 272548, 272549, 272552, 272553, 272630, 272643 },
        bonuses = {
            { pieces = 2, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
            { pieces = 4, spell = 23047 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [346] = { -- Lieutenant Commander's Threads
        quality = 3, faction = "Alliance", classes = 256,
        pieces = { 272657, 272671, 272794, 272796, 272800, 272801 },
        bonuses = {
            { pieces = 2, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
            { pieces = 4, spell = 23047 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [348] = { -- Lieutenant Commander's Vestments
        quality = 3, faction = "Alliance", classes = 8,
        pieces = { 272704, 272708, 272726, 272727, 272728, 272729 },
        bonuses = {
            { pieces = 2, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
            { pieces = 4, spell = 23048 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [361] = { -- Champion's Pursuit
        quality = 3, faction = "Horde", classes = 4,
        pieces = { 272490, 272491, 272492, 272495, 272496, 272640 },
        bonuses = {
            { pieces = 2, spell = 14384, stats = { ITEM_MOD_AGILITY_SHORT = 20 } },
            { pieces = 4, spell = 23158 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [362] = { -- Lieutenant Commander's Pursuit
        quality = 3, faction = "Alliance", classes = 4,
        pieces = { 272713, 272715, 272734, 272735, 272736, 272737 },
        bonuses = {
            { pieces = 2, spell = 14384, stats = { ITEM_MOD_AGILITY_SHORT = 20 } },
            { pieces = 4, spell = 23158 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [381] = { -- Lieutenant Commander's Sanctuary
        quality = 3, faction = "Alliance", classes = 1024,
        pieces = { 272705, 272709, 272730, 272731, 272732, 272733 },
        bonuses = {
            { pieces = 2, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
            { pieces = 4, spell = 23218 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [382] = { -- Champion's Sanctuary
        quality = 3, faction = "Horde", classes = 1024,
        pieces = { 272462, 272469, 272470, 272471, 272472, 272614 },
        bonuses = {
            { pieces = 2, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
            { pieces = 4, spell = 23218 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [383] = { -- Warlord's Battlegear
        quality = 4, faction = "Horde", classes = 1,
        pieces = { 272506, 272507, 272508, 272509, 272510, 272513 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 22738 },
            { pieces = 6, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
        },
    },
    [384] = { -- Field Marshal's Battlegear
        quality = 4, faction = "Alliance", classes = 1,
        pieces = { 272786, 272787, 272788, 272789, 272792, 272793 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 22738 },
            { pieces = 6, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
        },
    },
    [386] = { -- Warlord's Earthshaker
        quality = 4, faction = "Horde", classes = 64,
        pieces = { 272538, 272539, 272542, 272543, 272544, 272545 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 22804 },
            { pieces = 6, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
        },
    },
    [387] = { -- Warlord's Regalia
        quality = 4, faction = "Horde", classes = 128,
        pieces = { 272498, 272499, 272500, 272501, 272504, 272505 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23025 },
            { pieces = 6, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
        },
    },
    [388] = { -- Field Marshal's Regalia
        quality = 4, faction = "Alliance", classes = 128,
        pieces = { 272746, 272749, 272750, 272751, 272752, 272753 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23025 },
            { pieces = 6, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
        },
    },
    [389] = { -- Field Marshal's Raiment
        quality = 4, faction = "Alliance", classes = 16,
        pieces = { 272818, 272819, 272820, 272821, 272823, 272824 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23044 },
            { pieces = 6, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
        },
    },
    [390] = { -- Warlord's Raiment
        quality = 4, faction = "Horde", classes = 16,
        pieces = { 272570, 272572, 272574, 272575, 272576, 272577 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23044 },
            { pieces = 6, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
        },
    },
    [391] = { -- Warlord's Threads
        quality = 4, faction = "Horde", classes = 256,
        pieces = { 272554, 272556, 272558, 272559, 272560, 272561 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23047 },
            { pieces = 6, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
        },
    },
    [392] = { -- Field Marshal's Threads
        quality = 4, faction = "Alliance", classes = 256,
        pieces = { 272802, 272803, 272804, 272805, 272807, 272808 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23047 },
            { pieces = 6, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
        },
    },
    [393] = { -- Warlord's Vestments
        quality = 4, faction = "Horde", classes = 8,
        pieces = { 272523, 272525, 272526, 272527, 272528, 272529 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23048 },
            { pieces = 6, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
        },
    },
    [394] = { -- Field Marshal's Vestments
        quality = 4, faction = "Alliance", classes = 8,
        pieces = { 272755, 272762, 272763, 272764, 272765, 272766 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23048 },
            { pieces = 6, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
        },
    },
    [395] = { -- Field Marshal's Pursuit
        quality = 4, faction = "Alliance", classes = 4,
        pieces = { 272771, 272772, 272774, 272775, 272776, 272777 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23158 },
            { pieces = 6, spell = 14384, stats = { ITEM_MOD_AGILITY_SHORT = 20 } },
        },
    },
    [396] = { -- Warlord's Pursuit
        quality = 4, faction = "Horde", classes = 4,
        pieces = { 272530, 272531, 272532, 272533, 272534, 272536 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23158 },
            { pieces = 6, spell = 14384, stats = { ITEM_MOD_AGILITY_SHORT = 20 } },
        },
    },
    [397] = { -- Field Marshal's Sanctuary
        quality = 4, faction = "Alliance", classes = 1024,
        pieces = { 272757, 272758, 272759, 272760, 272761, 272768 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23218 },
            { pieces = 6, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
        },
    },
    [398] = { -- Warlord's Sanctuary
        quality = 4, faction = "Horde", classes = 1024,
        pieces = { 272514, 272515, 272516, 272517, 272519, 272520 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23218 },
            { pieces = 6, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
        },
    },
    [401] = { -- Lieutenant Commander's Aegis
        quality = 3, faction = "Alliance", classes = 2,
        pieces = { 272852, 272853, 272854, 272855, 273363, 273365 },
        bonuses = {
            { pieces = 2, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
            { pieces = 4, spell = 23302 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [402] = { -- Field Marshal's Aegis
        quality = 4, faction = "Alliance", classes = 2,
        pieces = { 273329, 273330, 273331, 273332, 273333, 273334 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23302 },
            { pieces = 6, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
        },
    },
    [522] = { -- Champion's Vestments
        quality = 3, faction = "Horde", classes = 8,
        pieces = { 272467, 272473, 272474, 272475, 272476, 272608 },
        bonuses = {
            { pieces = 2, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
            { pieces = 4, spell = 23048 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [539] = { -- Champion's Refuge
        quality = 3, faction = "Horde", classes = 1024,
        pieces = { 272464, 272606, 272626, 272627, 272641, 272642 },
        bonuses = {
            { pieces = 2, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
            { pieces = 4, spell = 23218 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [546] = { -- Champion's Regalia
        quality = 3, faction = "Horde", classes = 128,
        pieces = { 272453, 272455, 272457, 272458, 272459, 272680 },
        bonuses = {
            { pieces = 2, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
            { pieces = 4, spell = 23025 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [549] = { -- Champion's Raiment
        quality = 3, faction = "Horde", classes = 16,
        pieces = { 272562, 272563, 272564, 272565, 272568, 272569 },
        bonuses = {
            { pieces = 2, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
            { pieces = 4, spell = 23044 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [551] = { -- Lieutenant Commander's Refuge
        quality = 3, faction = "Alliance", classes = 1024,
        pieces = { 273373, 273374, 273375, 273377, 273379, 273380 },
        bonuses = {
            { pieces = 2, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
            { pieces = 4, spell = 23218 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [2072] = { -- Champion's Investiture
        quality = 3, faction = "Horde", classes = 16,
        pieces = { 272611, 272619, 272634, 272649, 272650, 272663 },
        bonuses = {
            { pieces = 2, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
            { pieces = 4, spell = 23044 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [2073] = { -- Warlord's Investiture
        quality = 4, faction = "Horde", classes = 16,
        pieces = { 273429, 273431, 273433, 273434, 273435, 273436 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23044 },
            { pieces = 6, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
        },
    },
    [2074] = { -- Field Marshal's Investiture
        quality = 4, faction = "Alliance", classes = 16,
        pieces = { 273421, 273422, 273423, 273424, 273426, 273427 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23044 },
            { pieces = 6, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
        },
    },
    [2075] = { -- Lieutenant Commander's Investiture
        quality = 3, faction = "Alliance", classes = 16,
        pieces = { 272677, 272678, 273443, 273445, 273447, 273448 },
        bonuses = {
            { pieces = 2, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
            { pieces = 4, spell = 23044 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [2076] = { -- Warlord's Refuge
        quality = 4, faction = "Horde", classes = 1024,
        pieces = { 273413, 273414, 273415, 273416, 273418, 273419 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23218 },
            { pieces = 6, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
        },
    },
    [2077] = { -- Field Marshal's Refuge
        quality = 4, faction = "Alliance", classes = 1024,
        pieces = { 273399, 273400, 273401, 273402, 273403, 273404 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23218 },
            { pieces = 6, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
        },
    },
    [2078] = { -- Field Marshal's Wildhide
        quality = 4, faction = "Alliance", classes = 1024,
        pieces = { 273391, 273392, 273393, 273394, 273395, 273396 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23218 },
            { pieces = 6, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
        },
    },
    [2079] = { -- Warlord's Wildhide
        quality = 4, faction = "Horde", classes = 1024,
        pieces = { 273405, 273406, 273407, 273408, 273410, 273411 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23218 },
            { pieces = 6, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
        },
    },
    [2080] = { -- Champion's Wildhide
        quality = 3, faction = "Horde", classes = 1024,
        pieces = { 273382, 273383, 273384, 273385, 273386, 273387 },
        bonuses = {
            { pieces = 2, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
            { pieces = 4, spell = 23218 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [2081] = { -- Lieutenant Commander's Wildhide
        quality = 3, faction = "Alliance", classes = 1024,
        pieces = { 272656, 272669, 272670, 273368, 273370, 273371 },
        bonuses = {
            { pieces = 2, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
            { pieces = 4, spell = 23218 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [2082] = { -- Champion's Aegis
        quality = 3, faction = "Horde", classes = 2,
        pieces = { 274244, 274245, 274246, 274247, 274256, 274258 },
        bonuses = {
            { pieces = 2, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
            { pieces = 4, spell = 23302 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [2083] = { -- Warlord's Aegis
        quality = 4, faction = "Horde", classes = 2,
        pieces = { 274250, 274251, 274252, 274253, 274254, 274255 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23302 },
            { pieces = 6, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
        },
    },
    [2084] = { -- Champion's Vindication
        quality = 3, faction = "Horde", classes = 2,
        pieces = { 274226, 274227, 274230, 274231, 274232, 274233 },
        bonuses = {
            { pieces = 2, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
            { pieces = 4, spell = 23302 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [2085] = { -- Warlord's Vindication
        quality = 4, faction = "Horde", classes = 2,
        pieces = { 274236, 274237, 274238, 274239, 274240, 274241 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23302 },
            { pieces = 6, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
        },
    },
    [2086] = { -- Lieutenant Commander's Vindication
        quality = 3, faction = "Alliance", classes = 2,
        pieces = { 272718, 272719, 272742, 272743, 272744, 272745 },
        bonuses = {
            { pieces = 2, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
            { pieces = 4, spell = 23302 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [2087] = { -- Field Marshal's Vindication
        quality = 4, faction = "Alliance", classes = 2,
        pieces = { 272780, 272781, 272782, 272783, 272784, 272785 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 23302 },
            { pieces = 6, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
        },
    },
    [2088] = { -- Lieutenant Commander's Earthshaker
        quality = 3, faction = "Alliance", classes = 64,
        pieces = { 274177, 274180, 274181, 274192, 274194, 274196 },
        bonuses = {
            { pieces = 2, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
            { pieces = 4, spell = 22804 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [2089] = { -- Field Marshal's Earthshaker
        quality = 4, faction = "Alliance", classes = 64,
        pieces = { 274183, 274184, 274187, 274188, 274189, 274190 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 22804 },
            { pieces = 6, spell = 14049, stats = { ITEM_MOD_ATTACK_POWER_SHORT = 40 } },
        },
    },
    [2090] = { -- Champion's Wartide
        quality = 3, faction = "Horde", classes = 64,
        pieces = { 273355, 273356, 273357, 273358, 273359, 273360 },
        bonuses = {
            { pieces = 2, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
            { pieces = 4, spell = 22804 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [2091] = { -- Warlord's Wartide
        quality = 4, faction = "Horde", classes = 64,
        pieces = { 273344, 273345, 273348, 273349, 273350, 273351 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 22804 },
            { pieces = 6, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
        },
    },
    [2092] = { -- Lieutenant Commander's Wartide
        quality = 3, faction = "Alliance", classes = 64,
        pieces = { 274217, 274218, 274219, 274220, 274221, 274222 },
        bonuses = {
            { pieces = 2, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
            { pieces = 4, spell = 22804 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [2093] = { -- Field Marshal's Wartide
        quality = 4, faction = "Alliance", classes = 64,
        pieces = { 274206, 274207, 274210, 274211, 274212, 274213 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 22804 },
            { pieces = 6, spell = 467550, stats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 15, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 44 } },
        },
    },
    [2094] = { -- Champion's Thunderfist
        quality = 3, faction = "Horde", classes = 64,
        pieces = { 272484, 272486, 272487, 272617, 272636, 272648 },
        bonuses = {
            { pieces = 2, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
            { pieces = 4, spell = 22804 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [2095] = { -- Warlord's Thunderfist
        quality = 4, faction = "Horde", classes = 64,
        pieces = { 273336, 273337, 273340, 273341, 273342, 273343 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 22804 },
            { pieces = 6, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
        },
    },
    [2096] = { -- Lieutenant Commander's Thunderfist
        quality = 3, faction = "Alliance", classes = 64,
        pieces = { 274176, 274178, 274179, 274193, 274195, 274197 },
        bonuses = {
            { pieces = 2, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
            { pieces = 4, spell = 22804 },
            { pieces = 6, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
        },
    },
    [2097] = { -- Field Marshal's Thunderfist
        quality = 4, faction = "Alliance", classes = 64,
        pieces = { 274198, 274199, 274202, 274203, 274204, 274205 },
        bonuses = {
            { pieces = 2, spell = 14467, stats = { ITEM_MOD_STAMINA_SHORT = 20 } },
            { pieces = 3, spell = 22804 },
            { pieces = 6, spell = 14047, stats = { ITEM_MOD_SPELL_POWER_SHORT = 23 } },
        },
    },
}

-- [armor slot] = { item = the seal that makes the blue piece of that slot its epic one, rank = the rank it needs }
ns.SEALS = {
    head = { item = 275241, rank = 13 },
    shoulder = { item = 275229, rank = 12 },
    chest = { item = 275238, rank = 13 },
    wrist = { item = 275240, rank = 8 },
    hands = { item = 275239, rank = 10 },
    waist = { item = 275244, rank = 8 },
    legs = { item = 275242, rank = 12 },
    feet = { item = 275243, rank = 9 },
}

-- [slot] = the rank its reward needs (RenownRewards)
ns.RANKS = {
    trinket = 2,
    back = 3,
    neck = 4,
    onehand = 14,
    mainhand = 14,
    offhand = 14,
    twohand = 14,
    ranged = 14,
    shield = 14,
    held = 14,
}

-- The marks of honor: { item, battleground = its BattlemasterList ID, map = its instance map }
ns.MARKS = {
    { item = 20558, battleground = 2, map = 489 }, -- Warsong Gulch
    { item = 20559, battleground = 3, map = 529 }, -- Arathi Basin
    { item = 20560, battleground = 1, map = 30 }, -- Alterac Valley
    { item = 274895, battleground = 1157, map = 2997 }, -- Darkspear Islands
}

-- Currency IDs (their caps are read in the game)
ns.CURRENCIES = {
    honor = 1792, -- Honor Points
    rankPoints = 3468, -- Rank Points
    real = 3469, -- Tarnished Undermine Real
}
-- The major faction whose renown level is the PvP rank
ns.RANK_FACTION = 2800
-- An item also named Tarnished Undermine Real; in the live game the Reals are the currency above
ns.REAL_ITEM = 226404

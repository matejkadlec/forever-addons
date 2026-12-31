local _, ns = ...

-- The PvP vendors (FRV-677), written by hand: [NPC ID] = { name, title, faction (none: both), map, x, y, sells = the
-- kinds of Data/Prices.lua ("real": for Tarnished Undermine Reals; a key of ns.REPUTATIONS: for the standing with that
-- faction, FRV-1256), place = the key of its place in ns.L.PLACES where the map's own is not it, unverified = not seen in
-- game by the maintainer }
ns.VENDORS = {
    -- Champion's Hall, Stormwind: the maintainer's own vendor records (2026-12-15)
    [12777] = { name = "Captain Dirgehammer", title = "Armor Quartermaster", faction = "Alliance",
        map = 1453, x = 75.9, y = 66.9, sells = { armor = true, seal = true } },
    [12781] = { name = "Master Sergeant Biggins", title = "Officer Accessories Quartermaster", faction = "Alliance",
        map = 1453, x = 75.2, y = 67.3, sells = { accessory = true } },
    [12782] = { name = "Captain O'Neal", title = "Weapons Quartermaster", faction = "Alliance",
        map = 1453, x = 74.5, y = 67.6, sells = { weapon = true } },
    -- Hall of Legends, Orgrimmar: from the web (ForeverDB), unverified
    [12792] = { name = "Lady Palanseer", title = "Armor Quartermaster", faction = "Horde",
        map = 1454, x = 37.2, y = 64.6, sells = { armor = true, seal = true }, unverified = true },
    [12793] = { name = "Brave Stonehide", title = "Officer Accessories Quartermaster", faction = "Horde",
        map = 1454, x = 36.8, y = 65.4, sells = { accessory = true }, unverified = true },
    [14581] = { name = "Sergeant Thunderhorn", title = "Weapons Quartermaster", faction = "Horde",
        map = 1454, x = 36.8, y = 67.0, sells = { weapon = true }, unverified = true },
    -- Booty Bay, Stranglethorn Vale: the maintainer's own vendor record
    [227853] = { name = "Pix Xizzix", title = "Undermine Trader",
        map = 1434, x = 28.5, y = 75.8, sells = { real = true } },
    -- The battlegrounds' factions. The first two: the maintainer's own vendor records (2026-12-31 and 2026-11-16)
    [13217] = { name = "Thanthaldis Snowgleam", title = "Stormpike Supply Officer", faction = "Alliance",
        map = 1416, x = 39.5, y = 81.8, sells = { valley = true } },
    [15127] = { name = "Samuel Hawke", title = "League of Arathor Supply Officer", faction = "Alliance",
        map = 1417, place = "refuge", x = 46.0, y = 45.5, sells = { basin = true } },
    -- the others: from the web (ForeverDB, the titles of the last two from Wowhead), unverified
    [13219] = { name = "Jekyll Flandring", title = "Frostwolf Supply Officer", faction = "Horde",
        map = 1416, x = 62.8, y = 59.4, sells = { valley = true }, unverified = true },
    [14753] = { name = "Illiyana Moonblaze", title = "Silverwing Supply Officer", faction = "Alliance",
        map = 1440, x = 61.5, y = 83.8, sells = { gulch = true }, unverified = true },
    [14754] = { name = "Kelm Hargunth", title = "Warsong Supply Officer", faction = "Horde",
        map = 1413, x = 46.7, y = 8.4, sells = { gulch = true }, unverified = true },
    [15126] = { name = "Rutherford Twing", title = "Defilers Supply Officer", faction = "Horde",
        map = 1417, place = "hammerfall", x = 73.4, y = 29.8, sells = { basin = true }, unverified = true },
    [263569] = { name = "Bryanna Embreeze", title = "Theramore Expeditionary Force Quartermaster", faction = "Alliance",
        map = 1413, place = "northwatch", x = 63.4, y = 58.7, sells = { islands = true }, unverified = true },
    [263570] = { name = "Creeg Bothunk", title = "Darkspear Raiders Quartermaster", faction = "Horde",
        map = 1413, place = "merchant", x = 65.0, y = 34.6, sells = { islands = true }, unverified = true }
}

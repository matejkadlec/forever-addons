local _, ns = ...

-- The PvP vendors (FRV-677), written by hand: [NPC ID] = { name, title, faction (none: both), map, x, y, sells = the
-- kinds of Data/Prices.lua ("real": for Tarnished Undermine Reals), unverified = not seen in game by the maintainer }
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
        map = 1434, x = 28.5, y = 75.8, sells = { real = true } }
}

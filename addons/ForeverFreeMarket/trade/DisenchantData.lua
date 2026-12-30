local _, FM = ...

-- What disenchanting gives (FRV-550). Which weapons and armor, by item level: the WoW: Forever client's own table
-- ItemDisenchantLoot (build 1.60.1.71346, read through wago.tools, product wowf). The materials with their chance and count:
-- Classic's published table (https://warcraft.wiki.gg/wiki/Disenchanting_tables), not measured on Forever: an estimate.
-- Made by tools/build_disenchant.py: never edit by hand, run it again after a client patch.
-- [item class][quality] = { { item level from, to, { material's item ID, chance, least, most }, ... }, ... }
FM.DISENCHANT = {
    [2] = { -- weapons
        [2] = { -- green
            { 5, 15, { 10940, 0.2, 1, 2 }, { 10938, 0.8, 1, 2 } }, -- Strange Dust, Lesser Magic Essence
            { 16, 20, { 10940, 0.2, 2, 3 }, { 10939, 0.75, 1, 2 }, { 10978, 0.05, 1, 1 } }, -- Strange Dust, Greater Magic Essence, Small Glimmering Shard
            { 21, 25, { 10940, 0.15, 4, 6 }, { 10998, 0.75, 1, 2 }, { 10978, 0.1, 1, 1 } }, -- Strange Dust, Lesser Astral Essence, Small Glimmering Shard
            { 26, 30, { 11083, 0.2, 1, 2 }, { 11082, 0.75, 1, 2 }, { 11084, 0.05, 1, 1 } }, -- Soul Dust, Greater Astral Essence, Large Glimmering Shard
            { 31, 35, { 11083, 0.2, 2, 5 }, { 11134, 0.75, 1, 2 }, { 11138, 0.05, 1, 1 } }, -- Soul Dust, Lesser Mystic Essence, Small Glowing Shard
            { 36, 40, { 11137, 0.2, 1, 2 }, { 11135, 0.75, 1, 2 }, { 11139, 0.05, 1, 1 } }, -- Vision Dust, Greater Mystic Essence, Large Glowing Shard
            { 41, 45, { 11137, 0.2, 2, 5 }, { 11174, 0.75, 1, 2 }, { 11177, 0.05, 1, 1 } }, -- Vision Dust, Lesser Nether Essence, Small Radiant Shard
            { 46, 50, { 11176, 0.2, 1, 2 }, { 11175, 0.75, 1, 2 }, { 11178, 0.05, 1, 1 } }, -- Dream Dust, Greater Nether Essence, Large Radiant Shard
            { 51, 55, { 11176, 0.22, 2, 5 }, { 16202, 0.75, 1, 2 }, { 14343, 0.03, 1, 1 } }, -- Dream Dust, Lesser Eternal Essence, Small Brilliant Shard
            { 56, 60, { 16204, 0.22, 1, 2 }, { 16203, 0.75, 1, 2 }, { 14344, 0.03, 1, 1 } }, -- Illusion Dust, Greater Eternal Essence, Large Brilliant Shard
            { 61, 99, { 16204, 0.22, 2, 5 }, { 16203, 0.75, 2, 3 }, { 14344, 0.03, 1, 1 } }, -- Illusion Dust, Greater Eternal Essence, Large Brilliant Shard
        },
        [3] = { -- blue
            { 5, 15, { 10978, 1, 1, 1 } }, -- Small Glimmering Shard
            { 16, 20, { 10978, 1, 1, 1 } }, -- Small Glimmering Shard
            { 21, 25, { 10978, 1, 1, 1 } }, -- Small Glimmering Shard
            { 26, 30, { 11084, 1, 1, 1 } }, -- Large Glimmering Shard
            { 31, 35, { 11138, 1, 1, 1 } }, -- Small Glowing Shard
            { 36, 40, { 11139, 1, 1, 1 } }, -- Large Glowing Shard
            { 41, 45, { 11177, 1, 1, 1 } }, -- Small Radiant Shard
            { 46, 50, { 11178, 1, 1, 1 } }, -- Large Radiant Shard
            { 51, 55, { 14343, 1, 1, 1 } }, -- Small Brilliant Shard
            { 56, 60, { 14344, 0.995, 1, 1 }, { 20725, 0.005, 1, 1 } }, -- Large Brilliant Shard, Nexus Crystal
            { 61, 99, { 14344, 0.995, 1, 1 }, { 20725, 0.005, 1, 1 } }, -- Large Brilliant Shard, Nexus Crystal
        },
        [4] = { -- epic
            { 40, 45, { 11177, 1, 2, 4 } }, -- Small Radiant Shard
            { 46, 50, { 11178, 1, 2, 4 } }, -- Large Radiant Shard
            { 51, 55, { 14343, 1, 2, 4 } }, -- Small Brilliant Shard
            { 56, 60, { 20725, 1, 1, 1 } }, -- Nexus Crystal
            { 61, 99, { 20725, 1, 1, 2 } }, -- Nexus Crystal
        },
    },
    [4] = { -- armor
        [2] = { -- green
            { 5, 15, { 10940, 0.8, 1, 2 }, { 10938, 0.2, 1, 2 } }, -- Strange Dust, Lesser Magic Essence
            { 16, 20, { 10940, 0.75, 2, 3 }, { 10939, 0.2, 1, 2 }, { 10978, 0.05, 1, 1 } }, -- Strange Dust, Greater Magic Essence, Small Glimmering Shard
            { 21, 25, { 10940, 0.75, 4, 6 }, { 10998, 0.15, 1, 2 }, { 10978, 0.1, 1, 1 } }, -- Strange Dust, Lesser Astral Essence, Small Glimmering Shard
            { 26, 30, { 11083, 0.75, 1, 2 }, { 11082, 0.2, 1, 2 }, { 11084, 0.05, 1, 1 } }, -- Soul Dust, Greater Astral Essence, Large Glimmering Shard
            { 31, 35, { 11083, 0.75, 2, 5 }, { 11134, 0.2, 1, 2 }, { 11138, 0.05, 1, 1 } }, -- Soul Dust, Lesser Mystic Essence, Small Glowing Shard
            { 36, 40, { 11137, 0.75, 1, 2 }, { 11135, 0.2, 1, 2 }, { 11139, 0.05, 1, 1 } }, -- Vision Dust, Greater Mystic Essence, Large Glowing Shard
            { 41, 45, { 11137, 0.75, 2, 5 }, { 11174, 0.2, 1, 2 }, { 11177, 0.05, 1, 1 } }, -- Vision Dust, Lesser Nether Essence, Small Radiant Shard
            { 46, 50, { 11176, 0.75, 1, 2 }, { 11175, 0.2, 1, 2 }, { 11178, 0.05, 1, 1 } }, -- Dream Dust, Greater Nether Essence, Large Radiant Shard
            { 51, 55, { 11176, 0.75, 2, 5 }, { 16202, 0.2, 1, 2 }, { 14343, 0.05, 1, 1 } }, -- Dream Dust, Lesser Eternal Essence, Small Brilliant Shard
            { 56, 60, { 16204, 0.75, 1, 2 }, { 16203, 0.2, 1, 2 }, { 14344, 0.05, 1, 1 } }, -- Illusion Dust, Greater Eternal Essence, Large Brilliant Shard
            { 61, 99, { 16204, 0.75, 2, 5 }, { 16203, 0.2, 2, 3 }, { 14344, 0.05, 1, 1 } }, -- Illusion Dust, Greater Eternal Essence, Large Brilliant Shard
        },
        [3] = { -- blue
            { 5, 15, { 10978, 1, 1, 1 } }, -- Small Glimmering Shard
            { 16, 20, { 10978, 1, 1, 1 } }, -- Small Glimmering Shard
            { 21, 25, { 10978, 1, 1, 1 } }, -- Small Glimmering Shard
            { 26, 30, { 11084, 1, 1, 1 } }, -- Large Glimmering Shard
            { 31, 35, { 11138, 1, 1, 1 } }, -- Small Glowing Shard
            { 36, 40, { 11139, 1, 1, 1 } }, -- Large Glowing Shard
            { 41, 45, { 11177, 1, 1, 1 } }, -- Small Radiant Shard
            { 46, 50, { 11178, 1, 1, 1 } }, -- Large Radiant Shard
            { 51, 55, { 14343, 1, 1, 1 } }, -- Small Brilliant Shard
            { 56, 60, { 14344, 0.995, 1, 1 }, { 20725, 0.005, 1, 1 } }, -- Large Brilliant Shard, Nexus Crystal
            { 61, 99, { 14344, 0.995, 1, 1 }, { 20725, 0.005, 1, 1 } }, -- Large Brilliant Shard, Nexus Crystal
        },
        [4] = { -- epic
            { 40, 45, { 11177, 1, 2, 4 } }, -- Small Radiant Shard
            { 46, 50, { 11178, 1, 2, 4 } }, -- Large Radiant Shard
            { 51, 55, { 14343, 1, 2, 4 } }, -- Small Brilliant Shard
            { 56, 60, { 20725, 1, 1, 1 } }, -- Nexus Crystal
            { 61, 99, { 20725, 1, 1, 2 } }, -- Nexus Crystal
        },
    },
}

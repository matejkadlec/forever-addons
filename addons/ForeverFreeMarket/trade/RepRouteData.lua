local _, FM = ...

-- Reputation routes (FRV-509, from the analysis FRV-494): the repeatable turn-ins that buy a standing with items from
-- the AH. Kept by hand, five rows of numbers and no copy of any quest database: the reputation per turn-in and the
-- ranges of the vanilla rows are QuestieDB's quest data as the analysis read it (reputation reward, requiredMinRep /
-- requiredMaxRep), the units per turn-in are in no data source (vanilla's counts until a turn-in on Forever shows
-- them, FRV-512). Only these three factions have one: the other factions' turn-in items are bound on Forever
-- (Timbermaw's feathers and beads, Nightclaw Druids, Earthen Ring, Kirin Tor) or were never on the AH (Argent Dawn,
-- Zandalar Tribe). trade/sources/Reputation.lua reads it (FM.RepRoute)

-- The reputation value at which each standing starts (1 Hated to 8 Exalted, numbered as FM.PATTERN_REP and the
-- client's reaction): Camelot's reputation frame draws a faction's bar from these thresholds (docs/forever-api-notes.md,
-- Reputation)
FM.REP_START = { [1] = -42000, [2] = -6000, [3] = -3000, [4] = 0, [5] = 3000, [6] = 9000, [7] = 21000, [8] = 42000 }

-- FM.REP_ROUTES[factionID] = { name = the faction's English name (the client's own name first, FM.RepFactionID), the
-- turn-ins: { item = key, per = units per turn-in, rep = reputation per turn-in before any bonus, quest, from / to =
-- the reputation values between which the turn-in is known to count (nil: no limit known), npc = NPC ID, name = the
-- NPC's name, where = the place as the vendor routes word it (with its coordinates), level = the level the quest asks
-- for, first = { quest, rep } a one-time first turn-in, confirmed = true only for numbers seen on Forever } }
FM.REP_ROUTES = {
    [576] = {
        name = "Timbermaw Hold",
        -- Blackmaw Pouch: 5 per turn-in in the client's quest cache and in the maintainer's 41 turn-ins of 2026-12-10
        -- (205 pouches, Friendly 1,900 / 6,000 to Honored, +100 each); seen only in that range, the quest data names
        -- no limit. The first quest gives +150 once. Whether Ekkal offers it below Friendly (a new character is
        -- Hostile, -3,500) is not known: that part of a route is not confirmed
        { item = "273050", per = 5, rep = 100, quest = 96246, from = 4900, to = 9000, npc = 235903, name = "Ekkal",
            where = "Ekkal, Ruins of Eldarath, Azshara (42.0, 38.9)", level = 55, first = { quest = 97327, rep = 150 },
            confirmed = true },
    },
    [609] = {
        name = "Cenarion Circle",
        -- Encrypted Twilight Text: +100, no limit in the quest data; 10 per turn-in is vanilla's count
        { item = "20404", per = 10, rep = 100, quest = 8319, npc = 15306, name = "Bor Wildmane",
            where = "Bor Wildmane, Cenarion Hold, Silithus (48.6, 37.8)", level = 57, confirmed = false },
    },
    [59] = {
        name = "Thorium Brotherhood",
        -- Dark Iron Residue: +25 from Friendly to Honored by the quest data; 4 per turn-in is vanilla's count
        { item = "18945", per = 4, rep = 25, quest = 7737, from = 3000, to = 9000, npc = 14624, name = "Master Smith Burninate",
            where = "Master Smith Burninate, Searing Gorge (38.8, 28.5)", level = 45, confirmed = false },
        -- Dark Iron Ore: +50 from 1 by the quest data, no end named; 10 per turn-in is vanilla's count
        { item = "11370", per = 10, rep = 50, quest = 6642, from = 1, npc = 12944, name = "Lokhtos Darkbargainer",
            where = "Lokhtos Darkbargainer, Blackrock Depths", level = 60, confirmed = false },
        -- Blood of the Mountain: +200 from 1 by the quest data, no end named; 1 per turn-in is vanilla's count
        { item = "11382", per = 1, rep = 200, quest = 6646, from = 1, npc = 12944, name = "Lokhtos Darkbargainer",
            where = "Lokhtos Darkbargainer, Blackrock Depths", level = 60, confirmed = false },
    },
}

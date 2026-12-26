local _, ns = ...

-- The PvP quests beside Field of Honor (FRV-1166): those that take marks of honor, those of the battlegrounds, and the
-- people all of them are with. Written by hand from the client's quest cache and Questie's data; what of it holds, which
-- quests are left out and why: docs/forever-api-notes.md, PvP. A name and a task in English stand in while the client
-- does not tell its own

-- The people, as ns.VENDORS has the vendors. place = the key of their place in ns.L.PLACES, where the map's own is the
-- vendors' or covers too much. None was seen in game by the maintainer
local function Giver(name, map, x, y, place)
    return { name = name, map = map, x = x, y = y, place = place, unverified = true }
end
ns.QUEST_GIVERS = {
    [267525] = Giver("Wizzik Dustfizz", 1446, 51.9, 27.2),
    -- those who take marks stand in the other cities of their faction too
    [15351] = Giver("Alliance Brigadier General", 1453, 81.2, 38.3, "stormwind"),
    [15350] = Giver("Horde Warbringer", 1454, 80.7, 30.5, "orgrimmar"),
    -- Arathi Basin and Darkspear Islands
    [14983] = Giver("Field Marshal Oslight", 1417, 45.8, 45.5, "refuge"),
    [15021] = Giver("Deathmaster Dwire", 1417, 73.3, 29.7, "hammerfall"),
    [275273] = Giver("Brelinda McFarry", 1413, 63.3, 58.8, "northwatch"),
    [275276] = Giver("Nizook Boof", 1413, 65.0, 34.9, "merchant"),
    -- Alterac Valley, outside of the battleground
    [13843] = Giver("Lieutenant Rotimer", 1455, 32.2, 63.3),
    [13841] = Giver("Lieutenant Haggerdin", 1416, 39.5, 81.2),
    [13777] = Giver("Sergeant Durgen Stormpike", 1416, 36.8, 77.2),
    [13816] = Giver("Prospector Stonehewer", 1416, 40.7, 79.6),
    [13842] = Giver("Frostwolf Ambassador Rokhstrom", 1454, 49.6, 71.2, "orgrimmar"),
    [13840] = Giver("Warmaster Laggrond", 1416, 62.3, 58.9),
    [13776] = Giver("Corporal Teeka Bloodsnarl", 1416, 65.6, 55.1),
    [13817] = Giver("Voggah Deathgrip", 1416, 63.8, 60.5),
    -- and inside of it
    [13797] = Giver("Mountaineer Boombellow", 1459, 45.6, 16.7),
    [13319] = Giver("Commander Duffy", 1459, 49.0, 14.6),
    [13320] = Giver("Commander Karl Philips", 1459, 50.6, 31.5),
    [13257] = Giver("Murgot Deepforge", 1459, 43.5, 15.5),
    [12096] = Giver("Stormpike Quartermaster", 1459, 43.1, 17.6),
    [13617] = Giver("Stormpike Stable Master", 1459, 42.6, 16.8),
    [13577] = Giver("Stormpike Ram Rider Commander", 1459, 42.1, 17.2),
    [13442] = Giver("Arch Druid Renferal", 1459, 43.9, 12.6),
    [13439] = Giver("Wing Commander Vipore", 1459, 43.3, 18.6),
    [13438] = Giver("Wing Commander Slidore", 1459, 43.0, 18.3),
    [13437] = Giver("Wing Commander Ichman", 1459, 42.8, 18.0),
    [13798] = Giver("Jotek", 1459, 50.8, 81.4),
    [13153] = Giver("Commander Mulfort", 1459, 49.8, 88.9),
    [13154] = Giver("Commander Louis Philips", 1459, 50.7, 65.7),
    [13176] = Giver("Smith Regzar", 1459, 49.5, 82.7),
    [12097] = Giver("Frostwolf Quartermaster", 1459, 46.6, 84.2),
    [13616] = Giver("Frostwolf Stable Master", 1459, 57.2, 82.5),
    [13441] = Giver("Frostwolf Wolf Rider Commander", 1459, 57.1, 82.8),
    [13236] = Giver("Primalist Thurloga", 1459, 50.1, 85.1),
    [13179] = Giver("Wing Commander Guse", 1459, 49.9, 85.6),
    [13180] = Giver("Wing Commander Jeztor", 1459, 49.9, 85.6),
    [13181] = Giver("Wing Commander Mulverick", 1459, 49.8, 85.9)
}

--------------------------------------------------------------------------------
-- Marks of honor
--------------------------------------------------------------------------------

-- The quests that take this many marks, for Honor: of one battleground, or this many of each one
ns.TURN_IN_MARKS = 3
-- Who takes them
ns.TURN_IN_GIVERS = { Alliance = 15351, Horde = 15350 }

-- The brackets of those quests: from this level on (to = the last one, nil: no end) a turn-in pays this much Honor, the
-- first one as much as those after it
local function Brackets(from)
    local list = {}
    for level = from, 60, 10 do
        list[#list + 1] = { level = level, to = level < 60 and level + 9 or nil, honor = level == 60 and 100 or level }
    end
    return list
end

-- [mark] = brackets, and by faction the quests: first = the one a character can do once, again = the one it can do again
-- and again after that; one ID per bracket. all = the quest that takes marks of every battleground. reputation = the key
-- in ns.REPUTATIONS, firstReputation and againReputation what a turn-in gives of it
ns.MARK_QUESTS = {
    [20558] = {
        brackets = { { level = 10, to = 19, honor = 10 }, unpack(Brackets(20)) },
        reputation = { "gulch" }, firstReputation = { 150 }, againReputation = { 100 },
        Alliance = { name = "Fight for Warsong Gulch", first = { 8372, 8399, 8400, 8401, 8402, 8403 },
            again = { 8386, 8404, 8405, 8406, 8407, 8408 } },
        Horde = { name = "Battle of Warsong Gulch", first = { 8368, 8426, 8427, 8428, 8429, 8430 },
            again = { 8389, 8431, 8432, 8433, 8434, 8435 } }
    },
    [20559] = {
        brackets = Brackets(20), reputation = { "basin" }, firstReputation = { 150 }, againReputation = { 100 },
        Alliance = { name = "Claiming Arathi Basin", first = { 8374, 8393, 8394, 8395, 8396 },
            again = { 8384, 8391, 8392, 8397, 8398 } },
        Horde = { name = "Conquering Arathi Basin", first = { 8370, 8436, 8437, 8438, 8439 },
            again = { 8390, 8440, 8441, 8442, 8443 } }
    },
    [20560] = {
        brackets = { { level = 51, honor = 75 } }, reputation = { "valley" }, firstReputation = { 150 },
        againReputation = { 100 },
        Alliance = { name = "Remember Alterac Valley!", first = { 8375 }, again = { 8383 } },
        Horde = { name = "Invaders of Alterac Valley", first = { 8369 }, again = { 8387 } }
    },
    [274895] = {
        brackets = Brackets(30), reputation = { "islands" }, firstReputation = { 150 }, againReputation = { 100 },
        Alliance = { name = "Darkspear Islands Clash", first = { 98895, 98897, 98899, 98901 },
            again = { 98896, 98898, 98900, 98902 } },
        Horde = { name = "Conflict at Darkspear Islands", first = { 98887, 98889, 98891, 98893 },
            again = { 98888, 98890, 98892, 98894 } }
    },
    all = {
        brackets = { { level = 51, honor = 500 } }, reputation = { "valley", "gulch", "basin", "islands" },
        firstReputation = { 200, 150, 150, 150 }, againReputation = { 150, 100, 100, 100 },
        Alliance = { name = "Concerted Efforts", first = { 8371 }, again = { 8385 } },
        Horde = { name = "For Great Honor", first = { 8367 }, again = { 8388 } }
    }
}

--------------------------------------------------------------------------------
-- The quests of the battlegrounds
--------------------------------------------------------------------------------

-- The battlegrounds with quests of their own, in the order of the Quests tab
ns.QUEST_BATTLEGROUNDS = { 1, 3, 1157 }

-- One row: quests = { { quest, level, to }, ... } the same quest for each bracket of levels, of which a character can do
-- one. battleground, name, todo = what to do, giver, taker = who takes it when it is another one, again = it can be done
-- again and again, after = the quest that has to be done before (of one with brackets the ID that is known to count;
-- done in another bracket, the row says that it may need this one), standing = { a key of ns.REPUTATIONS, the reputation
-- needed }. reward = { honor (true: it pays some, how much is not known), reputation = { { a key of ns.REPUTATIONS,
-- amount }, ... }, items = those it gives, choice = those of which it gives one }
local function Row(battleground, quest, level, name, todo, giver, reward, more)
    local row = { battleground = battleground, name = name, todo = todo, giver = giver, reward = reward,
        quests = type(quest) == "table" and quest or { { quest = quest, level = level } } }
    for key, value in pairs(more or {}) do
        row[key] = value
    end
    return row
end

-- Reputation with the battleground's people, and that with the city
local function Valley(people, city, items, choice)
    local reputation = {}
    if people > 0 then
        reputation[1] = { "valley", people }
    end
    reputation[#reputation + 1] = { "city", city }
    return { reputation = reputation, items = items, choice = choice }
end

-- The insignia of Alterac Valley, each traded for the next one: { quest, name, reputation needed, reputation it gives,
-- the insignia it gives }
local function Insignias(rows, giver, before, list)
    for rank, entry in ipairs(list) do
        rows[#rows + 1] = Row(1, entry[1], 51, entry[2], ("Bring your rank %d insignia"):format(rank), giver,
            Valley(rank == #list and 0 or entry[4], entry[4], { entry[5] }),
            { after = before, standing = { "valley", entry[3] } })
        before = entry[1]
    end
end

local HERO_ITEMS = { 19107, 19106, 19108, 20648 }
local AGAIN = { again = true }

local ALLIANCE = {
    Row(1, 7261, 51, "The Sovereign Imperative", "Talk to Lieutenant Haggerdin outside of Alterac Valley", 13843,
        Valley(100, 100), { taker = 13841 }),
    Row(1, 7162, 51, "Proving Grounds", "Find the Stormpike Banner in Icewing Cavern, southwest of Dun Baldar", 13841,
        Valley(100, 100, { 17691, 19484 })),
    Row(1, 7081, 51, "Alterac Valley Graveyards", "Assault a graveyard", 13777, Valley(100, 100)),
    Row(1, 7102, 51, "Towers and Bunkers", "Destroy the banner of an enemy tower or bunker", 13777, Valley(100, 100)),
    Row(1, 7122, 51, "Capture a Mine", "Capture a mine the Stormpike do not hold", 13777, Valley(100, 100)),
    Row(1, 7141, 58, "The Battle of Alterac", "Win Alterac Valley: Drek'Thar has to fall", 13816, Valley(200, 200)),
    Row(1, 8271, 51, "Hero of the Stormpike", "Talk to Prospector Stonehewer after The Battle of Alterac", 13816,
        Valley(10, 10, nil, HERO_ITEMS), { after = 7141 }),
    Row(1, 7121, 51, "The Quartermaster", "Talk to the Stormpike Quartermaster", 13797, Valley(10, 10),
        { taker = 12096 }),
    Row(1, 7301, 51, "Fallen Sky Lords", "Find the Wing Commanders Slidore, Vipore and Ichman in Frostwolf territory",
        13319, Valley(100, 100)),
    Row(1, 7282, 51, "Brotherly Love", "Kill Commander Louis Philips", 13320, Valley(100, 125)),
    Row(1, 7223, 51, "Armor Scraps", "Bring 20 Armor Scraps", 13257, Valley(100, 100)),
    Row(1, 6781, 51, "More Armor Scraps", "Bring 20 Armor Scraps", 13257, Valley(0, 10), { again = true, after = 7223 }),
    Row(1, 5892, 51, "Irondeep Supplies", "Bring 10 Irondeep Supplies from the mine", 12096, Valley(0, 25), AGAIN),
    Row(1, 6982, 51, "Coldtooth Supplies", "Bring 10 Coldtooth Supplies from the mine", 12096, Valley(10, 25), AGAIN),
    Row(1, 7027, 51, "Empty Stables", "Tame an Alterac Ram with the collar and lead it back", 13617, Valley(0, 10), AGAIN),
    Row(1, 7026, 51, "Ram Riding Harnesses", "Bring a Frostwolf Hide", 13577, Valley(0, 10), AGAIN),
    Row(1, 7386, 51, "Crystal Cluster", "Bring 5 Storm Crystals", 13442, Valley(5, 50), AGAIN),
    Row(1, 6881, 51, "Ivus the Forest Lord", "Bring a Storm Crystal", 13442, Valley(0, 10), AGAIN),
    Row(1, 6942, 51, "Call of Air - Slidore's Fleet", "Bring a Frostwolf Soldier's Medal", 13438, Valley(0, 10), AGAIN),
    Row(1, 6941, 51, "Call of Air - Vipore's Fleet", "Bring a Frostwolf Lieutenant's Medal", 13439, Valley(0, 10), AGAIN),
    Row(1, 6943, 51, "Call of Air - Ichman's Fleet", "Bring a Frostwolf Commander's Medal", 13437, Valley(5, 10), AGAIN),
    Row(3, { { quest = 8168, level = 20, to = 29 }, { quest = 8167, level = 30, to = 39 },
        { quest = 8166, level = 40, to = 49 }, { quest = 8105, level = 50 } }, nil, "The Battle for Arathi Basin!",
        "Assault the mine, the lumber mill, the blacksmith and the farm", 14983, { reputation = { { "basin", 200 } } }),
    -- Questie names only the level 50 quest before it, and none before the Horde's: whether the server takes the lower
    -- brackets' too is not known. By Questie who did one of them cannot do 8105 any more
    Row(3, 8114, 60, "Control Four Bases", "Hold 4 bases at once", 14983, { reputation = { { "basin", 200 } } },
        { after = 8105, standing = { "basin", 3000 } }),
    Row(3, 8115, 60, "Control Five Bases", "Hold all 5 bases at once", 14983,
        { reputation = { { "basin", 200 } }, items = { 20132 } }, { standing = { "basin", 42000 } }),
    Row(1157, { { quest = 98903, level = 30, to = 39 }, { quest = 98904, level = 40, to = 49 },
        { quest = 98905, level = 50, honor = 100 } }, nil, "The Battle for Darkspear Islands!",
        "Win a Darkspear Islands battle", 275273, { honor = true, reputation = { { "islands", 200 } } }),
    Row(1157, 98918, 50, "Conquering the Isles", "Win while you hold at least 3 bases at once", 275273,
        { honor = true, reputation = { { "islands", 200 } } }, { standing = { "islands", 3000 } }),
    Row(1157, 98917, 50, "Darkspear Island Domination", "Win while you hold all 4 bases at once", 275273,
        { honor = true, reputation = { { "islands", 200 } }, items = { 276504 } }, { standing = { "islands", 42000 } })
}
Insignias(ALLIANCE, 13841, 7162, {
    { 7168, "Rise and Be Recognized", 3000, 100, 17900 }, { 7169, "Honored Amongst the Guard", 9000, 100, 17901 },
    { 7170, "Earned Reverence", 21000, 150, 17902 }, { 7171, "Legendary Heroes", 42000, 200, 17903 },
    { 7172, "The Eye of Command", 42999, 200, 17904 }
})

local HORDE = {
    Row(1, 7241, 51, "In Defense of Frostwolf", "Talk to Warmaster Laggrond outside of Alterac Valley", 13842,
        Valley(100, 100), { taker = 13840 }),
    Row(1, 7161, 51, "Proving Grounds", "Find the Frostwolf Banner in Wildpaw Cavern, southeast of the main base", 13840,
        Valley(100, 100, { 17690, 19483 })),
    Row(1, 7082, 51, "The Graveyards of Alterac", "Assault a graveyard", 13776, Valley(100, 100)),
    Row(1, 7101, 51, "Towers and Bunkers", "Capture an enemy tower", 13776, Valley(100, 100)),
    Row(1, 7124, 51, "Capture a Mine", "Capture a mine", 13776, Valley(100, 100)),
    Row(1, 7142, 58, "The Battle for Alterac", "Win Alterac Valley: Vanndar Stormpike has to fall", 13817,
        Valley(200, 200)),
    Row(1, 8272, 51, "Hero of the Frostwolf", "Talk to Voggah Deathgrip after The Battle for Alterac", 13817,
        Valley(10, 10, nil, HERO_ITEMS), { after = 7142 }),
    Row(1, 7123, 51, "Speak with our Quartermaster", "Talk to the Frostwolf Quartermaster", 13798, Valley(10, 10),
        { taker = 12097 }),
    Row(1, 7302, 51, "Fallen Sky Lords", "Find the Wing Commanders Guse, Jeztor and Mulverick", 13153, Valley(100, 100)),
    Row(1, 7281, 51, "Brotherly Love", "Kill Commander Karl Philips", 13154, Valley(100, 125)),
    Row(1, 7224, 51, "Enemy Booty", "Bring 20 Armor Scraps", 13176, Valley(100, 100)),
    Row(1, 6741, 51, "More Booty!", "Bring 20 Armor Scraps", 13176, Valley(0, 10), { again = true, after = 7224 }),
    Row(1, 6985, 51, "Irondeep Supplies", "Bring 10 Irondeep Supplies from the mine", 12097, Valley(10, 25), AGAIN),
    Row(1, 5893, 51, "Coldtooth Supplies", "Bring 10 Coldtooth Supplies from the mine", 12097, Valley(0, 25), AGAIN),
    Row(1, 7001, 51, "Empty Stables", "Tame a Frostwolf with the muzzle and lead it back", 13616, Valley(0, 10), AGAIN),
    Row(1, 7002, 51, "Ram Hide Harnesses", "Bring an Alterac Ram Hide", 13441, Valley(0, 10), AGAIN),
    Row(1, 7385, 51, "A Gallon of Blood", "Bring 5 vials of Stormpike Soldier's Blood", 13236, Valley(5, 50), AGAIN),
    Row(1, 6801, 51, "Lokholar the Ice Lord", "Bring a vial of Stormpike Soldier's Blood", 13236, Valley(0, 10), AGAIN),
    Row(1, 6825, 51, "Call of Air - Guse's Fleet", "Bring Stormpike Soldier's Flesh", 13179, Valley(0, 10), AGAIN),
    Row(1, 6826, 51, "Call of Air - Jeztor's Fleet", "Bring Stormpike Lieutenant's Flesh", 13180, Valley(0, 10), AGAIN),
    Row(1, 6827, 51, "Call of Air - Mulverick's Fleet", "Bring Stormpike Commander's Flesh", 13181, Valley(5, 10), AGAIN),
    Row(3, { { quest = 8171, level = 20, to = 29 }, { quest = 8170, level = 30, to = 39 },
        { quest = 8169, level = 40, to = 49 }, { quest = 8120, level = 50 } }, nil, "The Battle for Arathi Basin!",
        "Assault the mine, the lumber mill, the blacksmith and the stable", 15021, { reputation = { { "basin", 200 } } }),
    Row(3, 8121, 60, "Take Four Bases", "Hold 4 bases at once", 15021, { reputation = { { "basin", 200 } } },
        { standing = { "basin", 3000 } }),
    Row(3, 8122, 60, "Take Five Bases", "Hold all 5 bases at once", 15021,
        { reputation = { { "basin", 200 } }, items = { 20131 } }, { standing = { "basin", 42000 } }),
    Row(1157, { { quest = 98906, level = 30, to = 39 }, { quest = 98907, level = 40, to = 49 },
        { quest = 98908, level = 50, honor = 100 } }, nil, "The Battle for Darkspear Islands!",
        "Win a Darkspear Islands battle", 275276, { honor = true, reputation = { { "islands", 200 } } }),
    Row(1157, 98919, 50, "Conquering the Island", "Win while you hold at least 3 bases at once", 275276,
        { honor = true, reputation = { { "islands", 200 } } }, { standing = { "islands", 3000 } }),
    Row(1157, 98916, 50, "Take Full Control", "Win while you hold all 4 bases at once", 275276,
        { honor = true, reputation = { { "islands", 200 } }, items = { 276502 } }, { standing = { "islands", 42000 } })
}
Insignias(HORDE, 13840, 7161, {
    { 7163, "Rise and Be Recognized", 3000, 100, 17905 }, { 7164, "Honored Amongst the Clan", 9000, 100, 17906 },
    { 7165, "Earned Reverence", 21000, 150, 17907 }, { 7166, "Legendary Heroes", 42000, 200, 17908 },
    { 7167, "The Eye of Command", 42999, 200, 17909 }
})

ns.BATTLE_QUESTS = { Alliance = ALLIANCE, Horde = HORDE }

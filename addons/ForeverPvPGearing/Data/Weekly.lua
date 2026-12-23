local _, ns = ...

-- Field of Honor, the weekly PvP quests, and the quests that take marks of honor (FRV-690), written by hand from
-- Wowhead's quest tooltips and Questie's data; what of it holds and what is not known: docs/forever-api-notes.md, PvP.
-- What a quest pays is not here: the AddOn measures it when the player hands it in (Weekly.lua, ns.EndTurnIn)

-- The weeks in their order. Each is offered once the one before it is done. kind = the objective's text
-- (ns.L.WEEKLY_OBJECTIVES), count = how many of it, battleground = where it is done (BattlemasterList ID, nil: in none).
-- Without a kind the objective is not known
ns.WEEKLY_QUESTS = {
    { quest = 96912, kind = "duels", count = 10 },
    { quest = 96913, kind = "battles", count = 3, battleground = 2 },
    { quest = 96914, kind = "kills", count = 25, battleground = 2 },
    { quest = 96915, kind = "battles", count = 3, battleground = 3 },
    { quest = 96916, kind = "kills", count = 25, battleground = 3 },
    { quest = 96917, kind = "battles", count = 3, battleground = 1157 },
    { quest = 96918, kind = "kills", count = 25, battleground = 1157 },
    { quest = 96919, kind = "arena", count = 25 },
    { quest = 96920 },
    { quest = 96921 }
}
-- The level they are offered at, and who gives and takes them (ns.QUEST_GIVERS)
ns.WEEKLY_LEVEL = 60
ns.WEEKLY_GIVER = 267525

-- The quests of level 60 that take this many marks of one battleground: [mark] = { [faction] = { the first time, each
-- time after it } }
ns.TURN_IN_MARKS = 3
ns.MARK_TURN_INS = {
    [20558] = { Alliance = { 8403, 8408 }, Horde = { 8430, 8435 } },
    [20559] = { Alliance = { 8396, 8398 }, Horde = { 8439, 8443 } },
    [20560] = { Alliance = { 8375, 8383 }, Horde = { 8369, 8387 } },
    [274895] = { Alliance = { 98901, 98902 }, Horde = { 98893, 98894 } }
}
-- Who takes them (each stands in the other cities of the faction too)
ns.TURN_IN_GIVERS = { Alliance = 15351, Horde = 15350 }

-- The people those quests are with, as ns.VENDORS has the vendors. place = the key of their place in ns.L.PLACES, where
-- the map's own is the vendors'. None was seen in game by the maintainer
ns.QUEST_GIVERS = {
    [267525] = { name = "Wizzik Dustfizz", map = 1446, x = 51.9, y = 27.2, unverified = true },
    [15351] = { name = "Alliance Brigadier General", map = 1453, place = "stormwind", x = 81.2, y = 38.3,
        unverified = true },
    [15350] = { name = "Horde Warbringer", map = 1454, place = "orgrimmar", x = 80.7, y = 30.5, unverified = true }
}

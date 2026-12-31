local _, ns = ...

-- Field of Honor, the weekly PvP quests (FRV-690), written by hand from Wowhead's quest tooltips, Questie's data and the
-- client's quest cache; what of it holds and what is not known: docs/forever-api-notes.md, PvP. The other PvP quests are
-- in Data/Quests.lua

-- The weeks in their order. Each is offered once the one before it is done. kind = the objective's text
-- (ns.L.WEEKLY_OBJECTIVES), count = how many of it, battleground = where it is done (BattlemasterList ID, nil: in none).
-- Without a kind the objective is not known. reward = { honor, rank = Rank Points, legacy = Legacy Points, more = the rest
-- of it is not known }, nil: not known. What the player's own turn-in gave counts before it (Weekly.lua, ns.EndTurnIn)
ns.WEEKLY_QUESTS = {
    { quest = 96912, kind = "duels", count = 10,
        reward = { honor = 300, rank = 500 } },
    { quest = 96913, kind = "battles", count = 3, battleground = 2,
        reward = { honor = 300, rank = 500 } },
    { quest = 96914, kind = "kills", count = 25, battleground = 2,
        reward = { honor = 300, rank = 500 } },
    { quest = 96915, kind = "battles", count = 3, battleground = 3,
        reward = { honor = 300, rank = 750, legacy = 1 } },
    { quest = 96916, kind = "kills", count = 25, battleground = 3,
        reward = { honor = 300, rank = 750 } },
    { quest = 96917, kind = "battles", count = 3, battleground = 1157,
        reward = { honor = 300, rank = 750 } },
    { quest = 96918, kind = "kills", count = 25, battleground = 1157,
        reward = { honor = 300, rank = 750, legacy = 1 } },
    { quest = 96919, kind = "arena", count = 25,
        reward = { honor = 300, rank = 1000 } },
    { quest = 96920, kind = "kills", count = 200, battleground = 1,
        reward = { honor = 300, rank = 1000 } },
    { quest = 96921,
        reward = { legacy = 1, more = true } }
}
-- The level they are offered at, and who gives and takes them (ns.QUEST_GIVERS)
ns.WEEKLY_LEVEL = 60
ns.WEEKLY_GIVER = 267525

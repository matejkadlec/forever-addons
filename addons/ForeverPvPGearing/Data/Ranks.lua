local _, ns = ...

-- The PvP ranks over a season (FRV-680), written by hand from the client's tables (the curves 103650 and 102601 of
-- faction 2800, build 1.60.1.71427; docs/forever-api-notes.md, PvP)

-- [rank] = the Rank Points it takes in total. The game's own answer counts when it gives one
-- (C_MajorFactions.GetTotalReputationForRenownLevel)
ns.RANK_TOTALS = { 750, 1650, 2700, 3900, 5250, 6750, 8400, 10200, 12150, 14250, 16600, 19100, 21750, 24750 }

-- [season week] = the rank that week's Rank Point cap reaches. The game tells only the running week's.
-- As in the Americas: in Europe the cap is one rank ahead in the same week (seen: Rank 13 in the season's eighth), so
-- never read the season's week from it (ns.SeasonWeek). ns.RankHours counts on from the cap the game tells
ns.RANK_WEEKS = { 3, 5, 6, 7, 8, 9, 11, 12, 13, 14 }

-- [battleground] = true for one that gives no Rank Points, won or lost: Alterac Valley (FRV-1255; seen in game, and players
-- have reported it since 13 November 2026). One that gives the player some all the same counts as giving them
-- (ns.GivesNoRank)
ns.NO_RANK_POINTS = { [1] = true }

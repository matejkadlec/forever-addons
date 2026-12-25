local _, ns = ...

-- The player's spec (FRV-862), which of the talents the reminders ask for the player has (FRV-865), and the rank of one a
-- bar goes by (ns.WatchTalentRank, FRV-989). Forever has one specialization per class in the client's data, so there is
-- no spec to ask for: it is the talent tree with the most points, read the way Blizzard's talent frame fills its three
-- headers (RefreshTreeHeaders in Blizzard_PlayerSpells/Camelot/ClassTalents/Blizzard_ClassTalentsFrame.lua). Which tree
-- leads and which rank counts is decided without game calls (tests/foreverspelltimers/ runs it outside the client).

local ipairs = ipairs
local math_max = math.max
local next = next
local pairs = pairs
local pcall = pcall
local type = type
local string_format = string.format
local table_concat = table.concat
local CreateFrame = CreateFrame

local IsSecret = ns.IsSecret

-- The talent trees of a class by their skill line, which stays the same in every language
ns.TALENT_TREES = {
    PALADIN = { [594] = "Holy", [267] = "Protection", [184] = "Retribution" },
    HUNTER = { [50] = "Beast Mastery", [163] = "Marksmanship", [51] = "Survival" },
    WARRIOR = { [26] = "Arms", [256] = "Fury", [257] = "Protection" },
    DRUID = { [574] = "Balance", [134] = "Feral Combat", [573] = "Restoration" }
}

-- The skill line of the tree with the most points; nil without one: a tie for the lead, no points, a tree that is missing
-- or whose points nobody knows. trees: { skillLine, points } each
function ns.FindSpec(class, trees)
    local points = {}
    for _, tree in ipairs(trees) do
        points[tree.skillLine] = tree.points
    end
    local lead, most = nil, 0
    for skillLine in pairs(ns.TALENT_TREES[class] or {}) do
        local count = points[skillLine]
        if not count then
            return nil
        elseif count > most then
            lead, most = skillLine, count
        elseif count == most then
            lead = nil
        end
    end
    return lead
end

-- The rank of each talent from what the trees say of it: { spellID, rank, isActive } each, one per place that has it; of
-- two talents that share a place only one is active, and the other has rank 0. [spell ID] = rank, a talent that is not
-- listed is not in the answer
function ns.PickTalentRanks(list)
    local ranks = {}
    for _, talent in ipairs(list) do
        local rank = talent.isActive and talent.rank or 0
        ranks[talent.spellID] = math_max(ranks[talent.spellID] or 0, rank)
    end
    return ranks
end

--------------------------------------------------------------------------------
-- What the client tells
--------------------------------------------------------------------------------

local EVENTS = { "PLAYER_ENTERING_WORLD", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED", "ACTIVE_TALENT_GROUP_CHANGED",
    "PLAYER_REGEN_ENABLED" }

local frame = CreateFrame("Frame")
local class = nil         -- the class token whose trees are followed, nil while nobody asks
local trees = {}          -- the last read, in the talent frame's order
local spec = nil          -- its skill line
local barTalents = {}     -- [spell ID] = true for each talent whose rank a bar goes by
local talents = {}        -- [spell ID] = the player's rank in that talent of ns.REMINDER_TALENTS or barTalents, nil: not known
local isReadQueued = false
local isReadMissed = false -- the talents changed in a fight

-- The class's trees with the points spent in them by the talent group in use. The client marks none of these answers as
-- secret; one that is all the same fails here or counts as unknown
local function ReadTrees()
    local names = ns.TALENT_TREES[class]
    local configID = C_SpecializationInfo.GetCombatConfigIDForSpecGroup(C_SpecializationInfo.GetActiveSpecGroup())
    local list, byGroup, groupIDs = {}, {}, {}
    for _, treeID in ipairs(C_Traits.GetConfigInfo(configID).treeIDs) do
        for _, info in ipairs(C_Traits.GetGroupDisplayInfoByTreeID(treeID)) do
            if names[info.skillLineID] then
                -- a tree the client gives no points for has none, as in Blizzard's headers
                local tree = { skillLine = info.skillLineID, points = 0 }
                list[#list + 1], byGroup[info.groupID], groupIDs[#groupIDs + 1] = tree, tree, info.groupID
            end
        end
    end
    for _, info in ipairs(C_Traits.GetGroupCurrencyInfo(configID, groupIDs)) do
        local tree, currency = byGroup[info.traitNodeGroupID], info.currencyInfos[1]
        if tree then
            local points = currency and currency.spent
            tree.points = not IsSecret(points) and type(points) == "number" and points or nil
        end
    end
    return list
end

-- The talents somebody asks for: [spell ID] = true
local function GetWantedTalents()
    local wanted = {}
    for _, spellID in ipairs(ns.REMINDER_TALENTS[class] or {}) do
        wanted[spellID] = true
    end
    for spellID in pairs(barTalents) do
        wanted[spellID] = true
    end
    return wanted
end

-- The player's rank in each of them: of the talent whose definition names the spell (ns.PickTalentRanks)
local function ReadTalents(wanted)
    local list = {}
    if next(wanted) == nil then
        return list
    end
    local configID = C_SpecializationInfo.GetCombatConfigIDForSpecGroup(C_SpecializationInfo.GetActiveSpecGroup())
    for _, treeID in ipairs(C_Traits.GetConfigInfo(configID).treeIDs) do
        for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
            local node = C_Traits.GetNodeInfo(configID, nodeID)
            for _, entryID in ipairs(node and node.entryIDs or {}) do
                local info = C_Traits.GetEntryInfo(configID, entryID)
                local definition = info and info.definitionID and C_Traits.GetDefinitionInfo(info.definitionID)
                local spellID = definition and definition.spellID
                if spellID and wanted[spellID] then
                    list[#list + 1] = { spellID = spellID, rank = node.activeRank,
                        isActive = not node.activeEntry or node.activeEntry.entryID == entryID }
                end
            end
        end
    end
    return ns.PickTalentRanks(list)
end

-- Read the trees and talents out of a fight; in one the last read stays
local function Read()
    if not (class or next(barTalents)) then
        return
    elseif InCombatLockdown() then
        isReadMissed = true
        return
    end
    isReadMissed = false
    local ok, list = pcall(ReadTrees)
    trees = ok and list or {}
    local before, isNews = spec, false
    spec = ns.FindSpec(class, trees)
    -- apart from the trees: one that fails leaves the other. A secret answer fails here too
    local wanted = GetWantedTalents()
    local isRead, found = pcall(ReadTalents, wanted)
    found = isRead and found or {}
    for spellID in pairs(wanted) do
        isNews = isNews or found[spellID] ~= talents[spellID]
    end
    talents = found
    if isNews or spec ~= before then
        ns.UpdateReminders()
    end
end

-- Read once on the next frame, however many events ask for it, and once more later: an event can come before the client
-- answers with the new talents
local function QueueRead()
    if isReadQueued then
        return
    end
    isReadQueued = true
    C_Timer.After(0, function()
        isReadQueued = false
        Read()
        C_Timer.After(ns.SPELLS_AGAIN, Read)
    end)
end

frame:SetScript("OnEvent", function(_, event)
    if event ~= "PLAYER_REGEN_ENABLED" or isReadMissed then
        QueueRead()
    end
end)

-- Listen while somebody asks, and read again
local function Follow()
    frame:UnregisterAllEvents()
    if class or next(barTalents) then
        for _, event in ipairs(EVENTS) do
            frame:RegisterEvent(event)
        end
        QueueRead()
    end
end

-- Follow the talents of a class for its reminders from now on, nil: no longer
function ns.WatchSpec(wanted)
    if class == wanted then
        return
    end
    class = wanted
    -- the ranks the bars go by stay: in a fight they cannot be read again
    local kept = {}
    for spellID in pairs(barTalents) do
        kept[spellID] = talents[spellID]
    end
    trees, spec, talents = {}, nil, kept
    Follow()
end

-- Follow the player's rank in a talent for a bar from now on, or no longer
function ns.WatchTalentRank(spellID, isWanted)
    if (barTalents[spellID] or false) ~= isWanted then
        barTalents[spellID] = isWanted or nil
        Follow()
    end
end

-- The player's rank in that talent, 0 without a point in it; nil while it is not known
function ns.GetTalentRank(spellID)
    return talents[spellID]
end

-- The skill line of the player's spec, nil without one
function ns.GetSpec()
    return spec
end

-- Whether the player has a talent of ns.REMINDER_TALENTS: the client says that he knows its spell, or the talent trees
-- say so; nil while neither is known. Whether a talent's passive spell counts as known is not known (FRV-865)
function ns.HasTalent(spellID)
    if ns.IsKnown(spellID) then
        return true
    end
    local rank = talents[spellID]
    if rank == nil then
        return nil
    end
    return rank > 0
end

-- What both say about each of those talents, for /fst debug reminders: { label, value } each
function ns.DescribeTalents()
    local list = {}
    for index, spellID in ipairs(ns.REMINDER_TALENTS[class] or {}) do
        local inTrees = talents[spellID]
        list[index] = { (ns.GetSpellName(spellID) or "Talent " .. spellID) .. ":", string_format(
            "as a known spell %s, in the talent trees %s", ns.IsKnown(spellID) and "yes" or "no",
            inTrees == nil and "not found" or inTrees > 0 and "yes" or "no") }
    end
    return list
end

-- The trees with their points and the spec, for /fst debug reminders
function ns.DescribeSpec()
    Read()
    if #trees == 0 then
        return "not read, so no spec"
    end
    local names, parts = ns.TALENT_TREES[class], {}
    for index, tree in ipairs(trees) do
        parts[index] = string_format("%s %s", names[tree.skillLine], tree.points or "?")
    end
    return table_concat(parts, ", ") .. ", spec: " .. (names[spec] or "none")
end

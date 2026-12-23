local _, ns = ...

-- The player's spec (FRV-862). Forever has one specialization per class in the client's data, so there is no spec to ask
-- for: it is the talent tree with the most points, read the way Blizzard's talent frame fills its three headers
-- (RefreshTreeHeaders in Blizzard_PlayerSpells/Camelot/ClassTalents/Blizzard_ClassTalentsFrame.lua). Which tree leads is
-- decided without game calls (tests/foreverspelltimers/ runs it outside the client).

local ipairs = ipairs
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
    HUNTER = { [50] = "Beast Mastery", [163] = "Marksmanship", [51] = "Survival" }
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

--------------------------------------------------------------------------------
-- What the client tells
--------------------------------------------------------------------------------

local EVENTS = { "PLAYER_ENTERING_WORLD", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED", "ACTIVE_TALENT_GROUP_CHANGED",
    "PLAYER_REGEN_ENABLED" }

local frame = CreateFrame("Frame")
local class = nil         -- the class token whose trees are followed, nil while nobody asks
local trees = {}          -- the last read, in the talent frame's order
local spec = nil          -- its skill line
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

-- Read the trees out of a fight; in one the last read stays
local function Read()
    if not class then
        return
    elseif InCombatLockdown() then
        isReadMissed = true
        return
    end
    isReadMissed = false
    local ok, list = pcall(ReadTrees)
    trees = ok and list or {}
    local before = spec
    spec = ns.FindSpec(class, trees)
    if spec ~= before then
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

-- Follow the talents of a class from now on, nil: no longer
function ns.WatchSpec(wanted)
    if class == wanted then
        return
    end
    class = wanted
    frame:UnregisterAllEvents()
    trees, spec = {}, nil
    if class then
        for _, event in ipairs(EVENTS) do
            frame:RegisterEvent(event)
        end
        QueueRead()
    end
end

-- The skill line of the player's spec, nil without one
function ns.GetSpec()
    return spec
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

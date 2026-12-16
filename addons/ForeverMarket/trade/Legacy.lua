local _, FM = ...

-- Legacy perks (FRV-410): the account's Legacy window holds three trait trees (Constants.LegacyConsts: Professions 1187,
-- Adventure 1188, Resourcefulness 1189). Four perks of the Professions tree change a number ForeverMarket shows
-- (FRV-400): Bartering (vendor prices, FRV-411), Master Chef (what a Cooking craft makes on average, FRV-412),
-- Bountiful Harvest (only the chance of Scarce skins, a tooltip line, FRV-413) and Working Overtime (the chance of a skill
-- point on a Level up route, FRV-539); and Diplomat of tree 1189 the reputation
-- a turn-in gives (FM.RepGain, a reputation route's turn-ins, FRV-509). This file reads the logged-in
-- character's committed ranks of them and keeps their history per character, so a price another character saw can be
-- read with the rank that character had at the time.
--   * Reading (docs/forever-api-notes.md, Legacy perks): C_Traits.GetConfigIDByTreeID(tree), then the perk's node, found
--     by its spell (a patch can renumber nodes): GetNodeInfo(config, node).entryIDs -> GetEntryInfo(config,
--     entry).definitionID -> GetDefinitionInfo(definition).spellID; the rank is the node's activeRank (currentRank also
--     counts points staged in the open window). No config before the feature unlocks; then nothing is readable
--   * When: at login and again a little later while nothing was readable, and on the trait events, several events of
--     one change collected into one read
--   * History: R.legacy[char][perk] = { { t, rank }, ... } (epoch seconds, oldest first), char = FM.PlayerName(); the
--     first read writes the first entry, a read equal to the newest entry writes nothing
--   * A changed rank builds the sources again and starts a pass of the open table, as a profession change does

local type = type
local ipairs = ipairs
local pcall = pcall
local string_format = string.format

-- The perks ForeverMarket counts, from the client's own tables of build 1.60.1.71309 (FRV-400; Diplomat from build
-- 1.60.1.71346, FRV-494): key, name, tree, node (the build's; the read finds the node by its spell), spell, highest rank
FM.LEGACY_PERKS = {
    { key = "bartering", name = "Bartering", tree = 1187, node = 110286, spell = 1225459, max = 2 },
    { key = "masterChef", name = "Master Chef", tree = 1187, node = 110289, spell = 1225457, max = 5 },
    { key = "bountifulHarvest", name = "Bountiful Harvest", tree = 1187, node = 110291, spell = 1225435, max = 5 },
    -- +4% chance of a skill point per rank (FRV-539: a Level up route's chance, trade/Leveling.lua)
    { key = "workingOvertime", name = "Working Overtime", tree = 1187, node = 110290, spell = 1225451, max = 5 },
    -- +2% reputation per rank (FRV-509: FM.RepGain in trade/Sources.lua)
    { key = "diplomat", name = "Diplomat", tree = 1189, node = 110314, spell = 1225485, max = 5 },
}
local PERK = {}
for _, perk in ipairs(FM.LEGACY_PERKS) do PERK[perk.key] = perk end

local SETTLE = 0.5             -- seconds the events of one change are collected before the read
local LOGIN_RETRY = { 5, 30 }  -- seconds after login to read again while nothing was readable

local ranks          -- [perk key] = rank of the last read; nil before the first read
local readable = false -- whether the last read found the trees at all
local nodeOf = {}    -- [perk key] = the node found by its spell, kept for the session

-- A plain number from the API, nil for a secret or anything else
local function Num(value)
    if FM.IsSecret(value) or type(value) ~= "number" then return nil end
    return value
end

-- One C_Traits call through pcall: its first result, nil on an error or a missing function
local function Call(name, ...)
    local api = C_Traits
    local fn = type(api) == "table" and api[name]
    if type(fn) ~= "function" then return nil end
    local ok, result = pcall(fn, ...)
    if not ok then return nil end
    return result
end

-- Whether one of a node's entries grants the perk's spell
local function NodeHasSpell(config, node, spell)
    local info = Call("GetNodeInfo", config, node)
    local entries = type(info) == "table" and not FM.IsSecret(info.entryIDs) and info.entryIDs
    if type(entries) ~= "table" then return false end
    for _, entry in ipairs(entries) do
        local entryID = Num(entry)
        local entryInfo = entryID and Call("GetEntryInfo", config, entryID)
        local definition = type(entryInfo) == "table" and Num(entryInfo.definitionID)
        local defInfo = definition and Call("GetDefinitionInfo", definition)
        if type(defInfo) == "table" and Num(defInfo.spellID) == spell then return true end
    end
    return false
end

-- The perk's node in the tree, found by its spell: the table's node first, else every node of the tree; nil when none
-- grants it
local function FindNode(config, perk)
    if nodeOf[perk.key] then return nodeOf[perk.key] end
    local found
    if NodeHasSpell(config, perk.node, perk.spell) then
        found = perk.node
    else
        local nodes = Call("GetTreeNodes", perk.tree)
        for _, node in ipairs(type(nodes) == "table" and not FM.IsSecret(nodes) and nodes or {}) do
            local id = Num(node)
            if id and NodeHasSpell(config, id, perk.spell) then
                found = id
                break
            end
        end
    end
    nodeOf[perk.key] = found
    return found
end

-- The ranks now: [perk key] = committed rank (0 when not learned or not found), and whether a tree could be read
local function ReadRanks()
    local out, any, configs = {}, false, {}
    for _, perk in ipairs(FM.LEGACY_PERKS) do
        local config = configs[perk.tree]
        if config == nil then
            config = Num(Call("GetConfigIDByTreeID", perk.tree)) or false
            configs[perk.tree] = config
        end
        local rank = 0
        if config then
            any = true
            local node = FindNode(config, perk)
            local info = node and Call("GetNodeInfo", config, node)
            rank = type(info) == "table" and Num(info.activeRank) or 0
            if rank < 0 then rank = 0 end
            if rank > perk.max then rank = perk.max end
            rank = math.floor(rank)
        end
        out[perk.key] = rank
    end
    return out, any
end

-- A character's history of one perk in this realm's data (nil when none is saved)
local function History(char, perkKey, create)
    local r = FM.R and FM.R()
    if not (r and type(char) == "string" and char ~= "") then return nil end
    if type(r.legacy) ~= "table" then
        if not create then return nil end
        r.legacy = {}
    end
    local own = r.legacy[char]
    if type(own) ~= "table" then
        if not create then return nil end
        own = {}
        r.legacy[char] = own
    end
    local list = own[perkKey]
    if type(list) ~= "table" then
        if not create then return nil end
        list = {}
        own[perkKey] = list
    end
    return list
end

-- The rank a character had of a perk at time t (epoch seconds), from the saved history: the newest entry at or before
-- t; a time before the first entry gets the first entry's rank (what was saved before ForeverMarket knew the ranks
-- counts as made at the first rank it saw); nil for a character ForeverMarket never read
function FM.LegacyRankAt(char, perkKey, t)
    local list = History(char, perkKey, false)
    local first = list and list[1]
    if type(first) ~= "table" or type(first[2]) ~= "number" then return nil end
    local rank = first[2]
    t = tonumber(t)
    if not t then return list[#list][2] end
    for _, entry in ipairs(list) do
        if type(entry) == "table" and type(entry[1]) == "number" and type(entry[2]) == "number" and entry[1] <= t then
            rank = entry[2]
        end
    end
    return rank
end

-- Reads the ranks now and writes what changed into the history. Returns whether any rank differs from what was known
-- before this read (the last read, else the newest history entry, else 0)
function FM.LegacyRead()
    local now, any = ReadRanks()
    local me = FM.PlayerName and FM.PlayerName()
    local changed = false
    for _, perk in ipairs(FM.LEGACY_PERKS) do
        local before
        if ranks then before = ranks[perk.key] else before = FM.LegacyRankAt(me, perk.key) or 0 end
        -- nothing readable: the history keeps what it knows, nothing changes
        if any then
            if now[perk.key] ~= before then changed = true end
            local list = History(me, perk.key, true)
            local newest = list and list[#list]
            if list and not (type(newest) == "table" and newest[2] == now[perk.key]) then
                list[#list + 1] = { FM.Now(), now[perk.key] }
            end
        end
    end
    if any or not ranks then ranks, readable = now, any end
    return changed
end

-- The logged-in character's committed rank of a perk (0 when it is not learned, nor readable) and whether the trees
-- could be read at all. Before the first read of the session it reads once (no pass of the table then)
function FM.LegacyRank(perkKey)
    if not ranks then FM.LegacyRead() end
    return readable and ranks[perkKey] or 0, readable
end

-- The rank prices are read with: the logged-in character's read now; while nothing is readable, the newest rank its
-- history holds (the trees can be unreadable for a moment at login), else 0
function FM.LegacyRankNow(perkKey)
    local rank, ok = FM.LegacyRank(perkKey)
    if ok then return rank end
    return FM.LegacyRankAt(FM.PlayerName and FM.PlayerName(), perkKey) or 0
end

-- "Bartering (2/2)"
function FM.LegacyPerkText(perkKey, rank)
    local perk = PERK[perkKey]
    if not perk then return tostring(perkKey) end
    return string_format("%s (%d/%d)", perk.name, rank or 0, perk.max)
end

-- Master Chef (FRV-412): each rank a 10% chance that a Cooking craft creates an extra result (the client's tables, spell
-- 1225457, FRV-400). An extra result counts as one more unit: every Cooking recipe of the maintainer's data makes 1,
-- where one more unit and the result once more are the same; whether a recipe that makes several gets its whole result
-- again is not verified in game (FM's craft log shows it once one is cooked with the perk), and EXTRA_UNITS is the one
-- number to change then
FM.MASTER_CHEF_CHANCE = 0.10    -- the chance of an extra result per rank
FM.MASTER_CHEF_EXTRA_UNITS = 1  -- units an extra result adds

-- The Master Chef rank a recipe's character has: the logged-in one's now (current), another character's newest in its
-- history, 0 for one ForeverMarket never read
function FM.MasterChefRank(char, current)
    if current then return FM.LegacyRankNow("masterChef") end
    return FM.LegacyRankAt(char, "masterChef") or 0
end

-- What a Cooking craft that makes `makes` makes on average at a rank
function FM.MasterChefYield(makes, rank)
    return makes + FM.MASTER_CHEF_EXTRA_UNITS * FM.MASTER_CHEF_CHANCE * (rank or 0)
end

-- "1.3", "2.5": an average yield with at most two decimals, no trailing zeros
local function YieldText(y)
    local text = string_format("%.2f", y or 0):gsub("0+$", ""):gsub("%.$", "")
    return text
end

-- The grey line of a craft the perk changed (FRV-412: the row tooltips of Picks, Craft and Learn, the item tooltip's
-- craft row): "With your Legacy perk Master Chef (3/5): 1.3 per craft on average", another character's recipe with its
-- name ("With Bankalt's ..."); nil for a craft the perk does not change
function FM.MasterChefText(craft)
    local rank = type(craft) == "table" and craft.chefRank
    if not (type(rank) == "number" and rank > 0 and type(craft.yield) == "number") then return nil end
    local who = craft.other and (craft.charName or craft.char)
    return string_format("With %s Legacy perk %s: %s per craft on average", who and (tostring(who) .. "'s") or "your",
        FM.LegacyPerkText("masterChef", rank), YieldText(craft.yield))
end

-- The Scarce materials (FRV-413, from FRV-400): the nine items whose tooltip says "Scarce" (the client's
-- ItemNameDescription 14483, all of uncommon quality). Bountiful Harvest raises only the chance to find these, never
-- the ordinary leather, ore or herbs
FM.SCARCE = {
    ["249427"] = true, ["249428"] = true, ["249429"] = true, -- Skinning: Pristine Leather, Pristine Hide, Pristine Scale
    ["249391"] = true, ["249425"] = true, ["249426"] = true, -- Mining: Pyrite, Bauxite, Pitchblende
    ["249399"] = true, ["249424"] = true, ["249274"] = true, -- Herbalism: Frilled Lichen, Rosecap, Stranglevine
}

-- Whether an item (its key or ID) is one of the Scarce materials
function FM.IsScarce(key)
    return key ~= nil and FM.SCARCE[tostring(key)] == true
end

-- The Farm tooltip's grey line under a skin's items (FRV-413), under a herb node's with what = "gathers" (FRV-525) and
-- under an ore vein's with what = "veins" (FRV-538): what Bountiful Harvest does there; nil without the perk. The Farm
-- tab values a skin or a node from your own logged skins or gathers, so what the perk found is in them already (no
-- number changes). estimate = the skin is the leather the mob is known for (FRV-664), made without any perk
function FM.BountifulHarvestText(what, estimate)
    local rank = FM.LegacyRankNow("bountifulHarvest")
    if not (type(rank) == "number" and rank > 0) then return nil end
    if estimate then
        return "An estimate without Bountiful Harvest. Your Legacy perk " .. FM.LegacyPerkText("bountifulHarvest", rank)
            .. " raises only the chance of Scarce materials, which it leaves out"
    end
    return "Your Legacy perk " .. FM.LegacyPerkText("bountifulHarvest", rank)
        .. " raises only the chance of Scarce materials; what it found is in your own " .. (what or "skins") .. " above"
end

-- /fm status's line (FRV-410): the learned perks ForeverMarket counts, none of them, or not readable yet
function FM.LegacyStatusText()
    local _, ok = FM.LegacyRank(FM.LEGACY_PERKS[1].key)
    if not ok then return "not available yet" end
    local parts = {}
    for _, perk in ipairs(FM.LEGACY_PERKS) do
        local rank = FM.LegacyRank(perk.key)
        if rank > 0 then parts[#parts + 1] = string_format("%s %d/%d", perk.name, rank, perk.max) end
    end
    if not parts[1] then return "none of the perks FM counts" end
    return table.concat(parts, ", ")
end

-- A read whose ranks changed builds what is built on them again: the sources (vendor prices, FRV-411) and the open
-- table's rows, as a profession change does; the cost tooltips read the prices again (FM.dataVersion)
local function Refresh()
    FM.sources = nil
    FM.dataVersion = (FM.dataVersion or 0) + 1
    if FM.trade and not FM.trade.empty and FM.ComputeTrade then FM.ComputeTrade(false, nil, "legacy") end
end

-- The events of one change (a point spent sends several) are collected into one read
local pending = false
local function ReadSoon()
    if pending then return end
    pending = true
    C_Timer.After(SETTLE, function()
        pending = false
        if FM.LegacyRead() then Refresh() end
    end)
end
FM.LegacyReadSoon = ReadSoon

for _, event in ipairs({ "TRAIT_CONFIG_UPDATED", "TRAIT_TREE_CHANGED", "TRAIT_NODE_CHANGED", "TRAIT_CONFIG_LIST_UPDATED" }) do
    FM.On(event, ReadSoon)
end

-- At login, and again a little later while no tree was readable (the configs can arrive after the world)
local loginRead = false
FM.On("PLAYER_ENTERING_WORLD", function()
    if loginRead then return end
    loginRead = true
    ReadSoon()
    for _, wait in ipairs(LOGIN_RETRY) do
        C_Timer.After(wait, function()
            if not readable then ReadSoon() end
        end)
    end
end)

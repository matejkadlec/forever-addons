-- ForeverFreeMarket trade/Legacy.lua: the Legacy perks' ranks and their history per character (FRV-410).
-- Rules:
--   * a perk's rank is the committed rank (activeRank, not currentRank) of the node that grants its spell in the
--     Professions tree (1187), found by the spell: the table's node first, else every node of the tree (a patch can
--     renumber nodes); not found or not learned: 0
--   * no config for the tree (the feature not unlocked): rank 0 and "not readable"; a secret, nil or malformed value
--     reads as not learned, never an error
--   * the history in the realm's data, R.legacy[char][perk] = { { time, rank }, ... }: the first read writes one entry
--     per perk, a read equal to the newest entry none, a changed rank (also back to 0 after unlearning) a new one;
--     FM.LegacyRankAt(char, perk, t): the newest entry at or before t, the first entry's rank before it, nil for a
--     character never read
--   * the trait events of one change are collected into one read; a changed rank builds the sources again and starts
--     a pass of the open table, an unchanged one does not
--   * /ffm status: "Legacy perks: Bartering 2/2, Master Chef 3/5" (the learned ones), "none of the perks FFM counts", or
--     "not available yet" when the tree cannot be read
-- Whether the client answers like the stubs is the in-game test's job (docs/forever-api-notes.md).

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "trade/Legacy.lua", "core/SlashCommands.lua" }
local CONFIG = 77
local SPELL = { bartering = 1225459, masterChef = 1225457, bountifulHarvest = 1225435, diplomat = 1225485 }
local NODE = { bartering = 110286, masterChef = 110289, bountifulHarvest = 110291, diplomat = 110314 }
local TREE = { [1187] = true, [1189] = true } -- the Professions tree and Diplomat's Progression tree (FRV-509)

-- A stubbed C_Traits: trees 1187 and 1189 with one node per perk (opts.nodes[perk] its node ID, the table's by default)
-- at opts.ranks[perk], one entry and definition each, and opts.extra nodes that grant other spells. opts.config false:
-- no config (not unlocked). calls counts GetConfigIDByTreeID of tree 1187 (one per read)
local function Traits(env, opts)
    opts = opts or {}
    local nodes, entries, defs = {}, {}, {}
    local n = 0
    local function Add(nodeID, spell, rank)
        n = n + 1
        nodes[nodeID] = { entries = { 500 + n }, rank = rank }
        entries[500 + n] = 900 + n
        defs[900 + n] = spell
    end
    for perk, spell in pairs(SPELL) do
        Add((opts.nodes and opts.nodes[perk]) or NODE[perk], spell, (opts.ranks and opts.ranks[perk]) or 0)
    end
    -- other spells' nodes at rank 2: a perk read from one of them would show it
    for nodeID, spell in pairs(opts.extra or {}) do Add(nodeID, spell, 2) end
    local state = { calls = 0, nodes = nodes }
    env.C_Traits = {
        GetConfigIDByTreeID = function(tree)
            if tree == 1187 then state.calls = state.calls + 1 end
            if not TREE[tree] or opts.config == false then return nil end
            return opts.config or CONFIG
        end,
        GetTreeNodes = function(tree)
            local list = {}
            if TREE[tree] then for id in pairs(nodes) do list[#list + 1] = id end end
            table.sort(list)
            return list
        end,
        GetNodeInfo = function(config, nodeID)
            local node = config == CONFIG and nodes[nodeID]
            if not node then return nil end
            -- currentRank also counts a point staged in the open window
            return { ID = nodeID, entryIDs = node.entries, activeRank = node.rank, currentRank = node.rank + 1 }
        end,
        GetEntryInfo = function(_, entryID) return entries[entryID] and { definitionID = entries[entryID] } or nil end,
        GetDefinitionInfo = function(definitionID) return defs[definitionID] and { spellID = defs[definitionID] } or nil end,
    }
    return state
end

-- Sets the rank of a perk's node (at the table's node ID) in a stubbed tree
local function SetRank(state, perk, rank)
    state.nodes[NODE[perk]].rank = rank
end

local function Load(opts)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 1000 * 60
    local state = Traits(env, opts)
    return FM, env, state
end

-- The plain text of a printed line (no color codes)
local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

H.test("legacy: the committed ranks of the three perks, read by their spells", function()
    local FM = Load({ ranks = { bartering = 2, masterChef = 3, bountifulHarvest = 5 } })
    H.same({ FM.LegacyRank("bartering") }, { 2, true }, "Bartering 2, readable")
    H.same({ FM.LegacyRank("masterChef") }, { 3, true }, "Master Chef 3, its activeRank (not the staged currentRank)")
    H.same({ FM.LegacyRank("bountifulHarvest") }, { 5, true }, "Bountiful Harvest 5")
    H.same({ FM.LegacyRank("unknown") }, { 0, true }, "a perk FM does not count: 0")
end)

H.test("legacy: a node renumbered by a patch is found by its spell; another spell on the table's node does not count", function()
    -- Bartering moved to node 200001; the table's node 110286 now grants another spell
    local FM = Load({ ranks = { bartering = 1 }, nodes = { bartering = 200001 }, extra = { [110286] = 4242, [200002] = 4343 } })
    H.same({ FM.LegacyRank("bartering") }, { 1, true }, "found at its new node")
    H.same({ FM.LegacyRank("masterChef") }, { 0, true }, "a perk not learned: 0")
end)

H.test("legacy: no config before the feature unlocks: rank 0 and not readable", function()
    local FM = Load({ config = false, ranks = { bartering = 2 } })
    H.same({ FM.LegacyRank("bartering") }, { 0, false }, "0, not readable")
    H.eq(FM.R().legacy, nil, "nothing written")
    H.eq(FM.LegacyStatusText(), "not available yet", "the status text")
end)

H.test("legacy: secret, nil or malformed values read as not learned, without an error", function()
    local FM, env = Load({ ranks = { bartering = 2, masterChef = 3, bountifulHarvest = 5 } })
    local SECRET = {}
    local isSecret = FM.IsSecret
    FM.IsSecret = function(v) return v == SECRET or isSecret(v) end
    local T = env.C_Traits
    local getNode = T.GetNodeInfo
    T.GetNodeInfo = function(config, nodeID)
        local info = getNode(config, nodeID)
        if nodeID == NODE.bartering then info.activeRank = SECRET end -- a secret rank
        if nodeID == NODE.masterChef then info.entryIDs = "broken" end -- not a list
        if nodeID == NODE.bountifulHarvest then error("client error") end -- the call fails
        return info
    end
    T.GetTreeNodes = function() return nil end
    H.same({ FM.LegacyRank("bartering") }, { 0, true }, "a secret rank: not learned")
    H.same({ FM.LegacyRank("masterChef") }, { 0, true }, "entries not a list: not found, not learned")
    H.same({ FM.LegacyRank("bountifulHarvest") }, { 0, true }, "a failing call: not learned")
    -- a secret config: not readable
    local other, env2 = Load({ ranks = { bartering = 2 } })
    other.IsSecret = FM.IsSecret
    env2.C_Traits.GetConfigIDByTreeID = function() return SECRET end
    H.same({ other.LegacyRank("bartering") }, { 0, false }, "a secret config: not readable")
    -- no C_Traits at all
    local none, env3 = Load()
    env3.C_Traits = nil
    H.same({ none.LegacyRank("bartering") }, { 0, false }, "no C_Traits: not readable")
end)

H.test("legacy: Diplomat is read from its own tree (FRV-509), the Professions tree's perks as before", function()
    local FM = Load({ ranks = { diplomat = 3, bartering = 1 } })
    H.same({ FM.LegacyRank("diplomat") }, { 3, true }, "Diplomat 3/5 from tree 1189")
    H.same({ FM.LegacyRank("bartering") }, { 1, true }, "Bartering as before")
    H.eq(FM.LegacyPerkText("diplomat", 3), "Diplomat (3/5)", "its name and highest rank")
end)

H.test("legacy: the history per character: one entry per perk, a change adds one, unlearning back to 0 too", function()
    local FM, env, state = Load({ ranks = { bartering = 1 } })
    local t0 = env.clock
    FM.LegacyRead()
    local mine = FM.R().legacy.Tester
    H.same(mine, { bartering = { { t0, 1 } }, masterChef = { { t0, 0 } }, bountifulHarvest = { { t0, 0 } },
        workingOvertime = { { t0, 0 } }, diplomat = { { t0, 0 } } }, "the first read: one entry per perk")
    env.clock = t0 + 3600
    H.eq(FM.LegacyRead(), false, "an unchanged read: no change")
    H.same(mine.bartering, { { t0, 1 } }, "and no entry")
    env.clock = t0 + 7200
    SetRank(state, "bartering", 2)
    H.eq(FM.LegacyRead(), true, "a point spent: a change")
    env.clock = t0 + 10800
    SetRank(state, "bartering", 0)
    H.eq(FM.LegacyRead(), true, "unlearned: a change")
    H.same(mine.bartering, { { t0, 1 }, { t0 + 7200, 2 }, { t0 + 10800, 0 } }, "every change kept, back to 0 too")
    H.same(mine.masterChef, { { t0, 0 } }, "the other perks unchanged")
    -- the rank at a time
    H.eq(FM.LegacyRankAt("Tester", "bartering", t0 - 86400), 1, "before the first entry: the first entry's rank")
    H.eq(FM.LegacyRankAt("Tester", "bartering", t0), 1, "at the first entry")
    H.eq(FM.LegacyRankAt("Tester", "bartering", t0 + 7199), 1, "between the first two")
    H.eq(FM.LegacyRankAt("Tester", "bartering", t0 + 7200), 2, "at the second")
    H.eq(FM.LegacyRankAt("Tester", "bartering", t0 + 9000), 2, "between the second and the third")
    H.eq(FM.LegacyRankAt("Tester", "bartering", t0 + 99999), 0, "after the last")
    H.eq(FM.LegacyRankAt("Tester", "bartering"), 0, "no time: the newest")
    H.eq(FM.LegacyRankAt("Nobody", "bartering", t0), nil, "a character never read: nil")
    -- another character of the account keeps its own list
    env.UnitName = function() return "Alt" end
    SetRank(state, "bartering", 2)
    FM.LegacyRead()
    H.same(FM.R().legacy.Alt.bartering, { { t0 + 10800, 2 } }, "its own first entry")
    H.same(mine.bartering[3], { t0 + 10800, 0 }, "the first character's untouched")
end)

H.test("legacy: the events of one change make one read; only a changed rank builds the sources and the table again", function()
    local FM, env, state = Load({ ranks = { bartering = 1 } })
    local passes = 0
    FM.trade = { empty = false }
    FM.DataMoved = function(why) H.eq(why, "legacy", "why") passes = passes + 1 end -- (FRV-673)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FlushTimers()
    H.eq(state.calls, 1, "the login read: one read")
    H.eq(passes, 1, "the first rank seen differs from none saved: one pass")
    state.calls = 0
    -- a point spent sends several events
    SetRank(state, "bartering", 2)
    local old = { built = 1 }
    FM.sources = old
    FM.ForgetSources = function() FM.sources = nil end -- (trade/sources/Build.lua is not loaded)
    env.FireEvent("TRAIT_NODE_CHANGED", NODE.bartering)
    env.FireEvent("TRAIT_TREE_CHANGED", 1187)
    env.FireEvent("TRAIT_CONFIG_UPDATED", CONFIG)
    env.FireEvent("TRAIT_CONFIG_LIST_UPDATED")
    env.FlushTimers()
    H.eq(state.calls, 1, "four events, one read")
    H.same({ passes, FM.sources ~= old }, { 2, true }, "the change: the sources and the table again")
    -- events without a change of the ranks
    FM.sources = { built = 2 }
    env.FireEvent("TRAIT_CONFIG_UPDATED", CONFIG)
    env.FlushTimers()
    H.eq(passes, 2, "no change: no pass")
    H.eq(FM.sources ~= nil, true, "and the sources stay")
end)

H.test("legacy: at login a tree not readable yet is read again a little later", function()
    local FM, env, state = Load({ config = false, ranks = { bartering = 2 } })
    FM.trade = { empty = false }
    local passes = 0
    FM.DataMoved = function() passes = passes + 1 end
    local queued = {}
    env.C_Timer.After = function(_, fn) queued[#queued + 1] = fn end
    env.FireEvent("PLAYER_ENTERING_WORLD")
    -- the first read (collected), then the two later looks
    table.remove(queued, 1)()
    H.same({ FM.LegacyRank("bartering") }, { 0, false }, "nothing yet")
    env.C_Traits.GetConfigIDByTreeID = function() state.calls = state.calls + 1 return CONFIG end
    table.remove(queued, 1)() -- the look 5 s later queues a read
    table.remove(queued)()
    H.same({ FM.LegacyRank("bartering") }, { 2, true }, "read once the config is there")
    H.eq(passes, 1, "the rank changed from none: a pass")
end)

-- FRV-920: the history holds the ranks of the session before, and the first read of a login finds no tree yet
local function LateSession(known, ranks)
    local FM, env, state = Load({ config = false, ranks = ranks })
    local own = {}
    for key, rank in pairs(known) do own[key] = { { env.clock - 86400, rank } } end
    FM.R().legacy = { [FM.PlayerName()] = own }
    local s = { FM = FM, causes = {}, history = own }
    FM.DataMoved = function(why) s.causes[#s.causes + 1] = why end
    local queued = {}
    env.C_Timer.After = function(_, fn) queued[#queued + 1] = fn end
    env.FireEvent("PLAYER_ENTERING_WORLD")
    table.remove(queued, 1)() -- the first read
    H.same({ FM.LegacyRank("bartering") }, { 0, false }, "(not readable yet)")
    H.same(s.causes, {}, "(nothing told)")
    env.C_Traits.GetConfigIDByTreeID = function() state.calls = state.calls + 1 return CONFIG end
    table.remove(queued, 1)() -- the look 5 s later queues a read
    table.remove(queued)()
    return s
end

H.test("legacy: trees that arrive after the first read of a login with the ranks of the history are no change (FRV-920)", function()
    local s = LateSession({ bartering = 2 }, { bartering = 2 })
    H.same({ s.FM.LegacyRank("bartering") }, { 2, true }, "read")
    H.same(s.causes, {}, "no cause: the plan saved at logout stays")
    H.eq(#s.history.bartering, 1, "no new entry in the history")
end)

H.test("legacy: a rank that changed while the trees were not readable is told once they are (FRV-920)", function()
    local s = LateSession({ bartering = 1 }, { bartering = 2 })
    H.same(s.causes, { "legacy" }, "learned: told, once")
    H.same({ #s.history.bartering, s.history.bartering[2][2] }, { 2, 2 }, "and in the history")
    s = LateSession({ bartering = 2 }, {})
    H.same(s.causes, { "legacy" }, "unlearned: told as well")
    H.eq(s.history.bartering[2][2], 0, "with rank 0")
    s = LateSession({}, { bartering = 2 })
    H.same(s.causes, { "legacy" }, "a character without a history gets its first reading")
    H.eq(s.history.bartering[#s.history.bartering][2], 2, "which starts it")
end)

H.test("legacy: /ffm status names the learned perks, none, or not available yet", function()
    local FM, env = Load({ ranks = { bartering = 2, masterChef = 3 } })
    FM.RegisterSlashCommands()
    local function StatusLine()
        env.printed = {}
        env.SlashCmdList.FOREVERFREEMARKET("status")
        for _, line in ipairs(env.printed) do
            local text = Plain(line)
            if text:find("Legacy perks:", 1, true) then return text end
        end
        return nil
    end
    H.eq(StatusLine(), "[FFM] Legacy perks: Bartering 2/2, Master Chef 3/5", "the learned ones")
    local none, env2 = Load()
    none.RegisterSlashCommands()
    env2.printed = {}
    env2.SlashCmdList.FOREVERFREEMARKET("status")
    local found
    for _, line in ipairs(env2.printed) do
        if Plain(line):find("Legacy perks:", 1, true) then found = Plain(line) end
    end
    H.eq(found, "[FFM] Legacy perks: none of the perks FFM counts", "none learned")
    local locked, env3 = Load({ config = false })
    locked.RegisterSlashCommands()
    env3.printed = {}
    env3.SlashCmdList.FOREVERFREEMARKET("status")
    found = nil
    for _, line in ipairs(env3.printed) do
        if Plain(line):find("Legacy perks:", 1, true) then found = Plain(line) end
    end
    H.eq(found, "[FFM] Legacy perks: not available yet", "not unlocked")
end)

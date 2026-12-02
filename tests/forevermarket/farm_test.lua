-- ForeverMarket trade/Farm.lua: which mobs the Farm tab lists (FM.FarmHostile, FM.FarmWorldSpawns,
-- FM.FarmSpawnsListed, the pass FM.ComputeFarm) and where a row's skin comes from. FRV-296, FRV-295.
-- Rules:
--   * hostile, from QuestieDB's raw friendlyToFaction (not Questie's npc.friendly, which is true for nil): nil (hostile
--     to both factions), or only the other faction's letter ("H" for an Alliance character, "A" for a Horde one); "AH"
--     and the own faction's letter are friendly; a faction that cannot be read takes only nil
--   * a mob QuestieDB knows is listed with a spawn point outside dungeons; one whose spawns are all in dungeons never;
--     one with no spawn at all only when you killed it. A row's zone is the one with the most spawn points outside
--     dungeons
--   * a row's skin comes from ForeverArtisan's skinning log when it has the mob, from the farm log's own skins otherwise

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Sources.lua", "scan/FarmLog.lua",
    "trade/Farm.lua" }

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    return FM, env
end

local DUNGEONS = { [2057] = true } -- Scholomance
local function IsDungeon(areaId) return DUNGEONS[areaId] == true end

H.test("farm: hostile from friendlyToFaction for an Alliance and a Horde character", function()
    local FM = Load()
    for _, case in ipairs({
        { nil, "Alliance", true }, { "A", "Alliance", false }, { "H", "Alliance", true }, { "AH", "Alliance", false },
        { nil, "Horde", true }, { "A", "Horde", true }, { "H", "Horde", false }, { "AH", "Horde", false },
        { nil, nil, true }, { "H", nil, false }, { "A", nil, false },
    }) do
        H.eq(FM.FarmHostile(case[1], case[2]), case[3], tostring(case[1]) .. " for " .. tostring(case[2]))
    end
end)

H.test("farm: spawn points outside dungeons decide, with the zone that has the most of them", function()
    local FM = Load()
    local listed, total, zone, count = FM.FarmSpawnsListed(nil, IsDungeon, false)
    H.same({ listed, total, zone, count }, { false, 0, nil, 0 }, "no spawns, not killed")
    listed = FM.FarmSpawnsListed({}, IsDungeon, true)
    H.eq(listed, true, "no spawns, killed")
    listed, total = FM.FarmSpawnsListed({ [2057] = { { -1, -1 } } }, IsDungeon, false)
    H.same({ listed, total }, { false, 0 }, "dungeon spawns only")
    listed = FM.FarmSpawnsListed({ [2057] = { { -1, -1 } } }, IsDungeon, true)
    H.eq(listed, false, "dungeon spawns only, killed: still a dungeon mob")
    listed, total, zone, count = FM.FarmSpawnsListed({ [28] = { { 50, 40 }, { 52, 41 } }, [139] = { { 10, 10 } } },
        IsDungeon, false)
    H.same({ listed, total, zone, count }, { true, 3, 28, 2 }, "world spawns")
    listed, total, zone, count = FM.FarmSpawnsListed({ [2057] = { { -1, -1 }, { -1, -1 }, { -1, -1 } }, [28] = { { 50, 40 } } },
        IsDungeon, false)
    H.same({ listed, total, zone, count }, { true, 1, 28, 1 }, "world and dungeon spawns: the world's")
end)

-- The pass over a Questie stub: npcs[id] = QuestieDB's NPC, drops[itemId][npcId] = Wowhead's rate in percent; every
-- item sells for 1g at a vendor; the character is level 55 with skinning 300
local function Pass(npcs, drops, opts)
    opts = opts or {}
    local FM, env = Load()
    env.ForeverMarketDB = { realms = { ["TestRealm-Alliance"] = { farm = opts.farm or {} } } }
    env.UnitGUID = function() return "Player-6842-00CB83C3" end
    env.UnitLevel = function() return 55 end
    env.UnitFactionGroup = function() return opts.faction or "Alliance" end
    env.GetItemInfo = function() return "Item", nil, nil, nil, nil, nil, nil, nil, nil, nil, 10000 end
    env.ForeverArtisanSkinningDB = opts.skins
    local modules = {
        QuestieDB = { GetNPC = function(_, id) return npcs[id] end },
        DropDB = { tableWowhead = drops },
        ZoneDB = { IsDungeonZone = IsDungeon },
    }
    env.QuestieLoader = { ImportModule = function(_, name) return modules[name] end }
    FM.InitializeSavedData()
    FM.FpView = function() return { Get = function() return nil end } end
    -- scan/Snapshot.lua's slicing, run at once
    FM.RunSliced = function(list, _, fn, onDone)
        for i, entry in ipairs(list) do fn(entry, i) end
        if onDone then onDone() end
    end
    FM.SkinningSkill = function() return 300 end
    FM.ComputeFarm()
    env.FlushTimers()
    local byName = {}
    for _, row in ipairs(FM.farm.rows or {}) do byName[row.mobName] = row end
    return byName, FM
end

local function Npc(name, friendlyToFaction, spawns, extra)
    local npc = { name = name, minLevel = 54, maxLevel = 56, rank = 0, friendlyToFaction = friendlyToFaction,
        spawns = spawns, friendly = true } -- Questie's npc.friendly as it reads for nil and "AH"
    for k, v in pairs(extra or {}) do npc[k] = v end
    return npc
end

H.test("farm pass: hostile mobs of the world are listed, friendly, dungeon and unknown ones are not", function()
    local world = { [139] = { { 40, 50 }, { 42, 52 } } }
    local npcs = {
        [11] = Npc("Scarlet Medic", nil, world),
        [12] = Npc("Horde Guard", "H", world),
        [13] = Npc("Alliance Guard", "A", world),
        [14] = Npc("Neutral Vendor", "AH", world),
        [15] = Npc("Scholomance Student", nil, { [2057] = { { -1, -1 } } }),
        [16] = Npc("Season Ghost", nil, nil),
        [17] = Npc("Elite Giant", nil, world, { rank = 1 }),
        [18] = Npc("Low Rat", nil, world, { minLevel = 10, maxLevel = 11 }),
    }
    local drops = { [18401] = { [11] = 4, [12] = 4, [13] = 4, [14] = 4, [15] = 4, [16] = 4, [17] = 4, [18] = 4 } }
    local rows = Pass(npcs, drops)
    H.eq(rows["Scarlet Medic"] ~= nil, true, "hostile to both: listed")
    H.eq(rows["Horde Guard"] ~= nil, true, "friendly to the Horde only: listed for an Alliance character")
    H.eq(rows["Alliance Guard"], nil, "friendly to the Alliance: not")
    H.eq(rows["Neutral Vendor"], nil, "friendly to both: not")
    H.eq(rows["Scholomance Student"], nil, "a dungeon mob: not")
    H.eq(rows["Season Ghost"], nil, "no spawn point: not")
    H.eq(rows["Elite Giant"], nil, "an elite: not")
    H.eq(rows["Low Rat"], nil, "out of the level range: not")
    local medic = rows["Scarlet Medic"]
    H.same({ medic.zoneId, medic.spawns, medic.x, medic.y }, { 139, 2, 41, 51 }, "its zone and spawns")
    H.eq(medic.dropSource, "Questie", "from Questie's rates")
    local horde = Pass(npcs, drops, { faction = "Horde" })
    H.eq(horde["Horde Guard"], nil, "for a Horde character the Horde's NPC is friendly")
    H.eq(horde["Alliance Guard"] ~= nil, true, "and the Alliance's hostile")
end)

H.test("farm pass: a mob with no spawn point is listed once you killed it, a dungeon mob never", function()
    local npcs = { [16] = Npc("Lone Ghost", nil, nil), [15] = Npc("Scholomance Student", nil, { [2057] = { { -1, -1 } } }) }
    local farm = { mobs = {
        ["16"] = { n = "Lone Ghost", lv = 55, l = 6, k = 6, c = 600, s = 0, d = {}, sk = {} },
        ["15"] = { n = "Scholomance Student", lv = 55, l = 30, k = 30, c = 9000, s = 0, d = {}, sk = {} } } }
    local rows = Pass(npcs, { [18401] = { [16] = 4, [15] = 4 } }, { farm = farm })
    H.eq(rows["Lone Ghost"] ~= nil, true, "killed: listed")
    H.eq(rows["Scholomance Student"], nil, "killed in a dungeon: not")
end)

H.test("farm pass: a skin from ForeverArtisan's log when it has the mob, else from the farm log", function()
    local world = { [139] = { { 40, 50 } } }
    local npcs = { [21] = Npc("Logged Beast", nil, world), [22] = Npc("Unlogged Beast", nil, world),
        [23] = Npc("Scholomance Hound", nil, { [2057] = { { -1, -1 } } }) }
    local farm = { skinRepair = 1, mobs = { -- skins booked after the repair
        ["21"] = { n = "Logged Beast", lv = 55, l = 10, k = 10, c = 0, s = 6, d = {}, sk = { ["4304"] = 12 } },
        ["22"] = { n = "Unlogged Beast", lv = 55, l = 10, k = 10, c = 0, s = 5, d = {}, sk = { ["4304"] = 5 } } } }
    local skins = { raw = {
        { mob = "Logged Beast", level = 55, items = { { id = 8170, n = 1 } } },
        { mob = "Logged Beast", level = 55, items = { { id = 8170, n = 1 } } },
        { mob = "Scholomance Hound", level = 55, items = { { id = 8170, n = 1 } } } },
        zones = { { zone = "Scholomance", mobs = { ["Scholomance Hound"] = { n = 1, minL = 55, maxL = 55 } } } } }
    local rows = Pass(npcs, { [18401] = { [21] = 4, [22] = 4, [23] = 4 } }, { farm = farm, skins = skins })
    local logged, unlogged = rows["Logged Beast"], rows["Unlogged Beast"]
    H.eq(logged.skinSource, "ForeverArtisan", "the mob ForeverArtisan skinned")
    H.eq(logged.skin, 10000, "one leather a skin by its log, not two by the farm log")
    H.eq(unlogged.skinSource, "your skins", "a mob ForeverArtisan has not")
    H.eq(unlogged.skin, 10000, "by the farm log")
    H.eq(rows["Scholomance Hound"], nil, "a dungeon beast gets no skin row by its name either")
end)

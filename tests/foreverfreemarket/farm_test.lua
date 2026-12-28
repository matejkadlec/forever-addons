-- ForeverFreeMarket trade/Farm.lua: which mobs the Farm tab lists (FM.FarmHostile, FM.FarmWorldSpawns,
-- FM.FarmSpawnsListed, the pass FM.ComputeFarm) and where a row's skin comes from. FRV-296, FRV-295.
-- Rules:
--   * hostile, from QuestieDB's raw friendlyToFaction (not Questie's npc.friendly, which is true for nil): nil (hostile
--     to both factions), or only the other faction's letter ("H" for an Alliance character, "A" for a Horde one); "AH"
--     and the own faction's letter are friendly; a faction that cannot be read takes only nil
--   * a mob QuestieDB knows is listed with a spawn point outside dungeons; one whose spawns are all in dungeons never;
--     one with no spawn at all only when you killed it. A row's zone is the one with the most spawn points outside
--     dungeons
--   * a row's skin comes from ForeverArtisan's skinning log when it has the mob, from the farm log's own skins otherwise
--   * the skin of its level (FRV-695): a beast that can be skinned, with under 5 skins in either log,
--     gives what your skins of every other mob within 2 levels gave, from 20 of them, as a guess; not those of mobs
--     known for a special leather, and no item they gave fewer than 3 times. A spider, a vulture, a silithid or a crab
--     (its ID, or Questie names silk, a buzzard's wing or a Gorishi gland for it) has none unless you skinned it
--   * pace (FRV-698): the farm log's cells summed over bands of 5 mob levels (56 to 60), elites apart; a row takes its
--     own band from 30 minutes in it, else the nearest band that has them (two as near: the higher), else the log's
--     pace over every level, else the default. The limit of 12 an hour per spawn point is an area's (farmareas_test.lua)
--   * market depth (FRV-297): what a 2 hour session brings of an AH good sells at its AH price for at most a quarter of
--     its buyers per day, the rest at the vendor price (0 without one); no buyers figure: all at the AH price
--   * Mob level (FRV-298): your level -15 (at least 1) to +2 unless set, a mob shows when any of its levels is in it;
--     rank 0 always, 1 (elite) with the Elites checkbox, 2, 3 and 4 never; an elite's pace is 25 until 30 minutes of
--     your elite kills, the others' 60 until 30 minutes of yours
--   * Conf. (FRV-701; FRV-299): "yours" with 20+ of your kills at your own pace and no skin of other mobs, else "estimate"
--   * areas (FRV-700): with Questie's map the mobs are valued for the areas (FM.farm.mobs) and have no row of their own, but
--     a dungeon's; without Questie your farm log's mobs and ForeverArtisan's beasts are rows
--   * your average (FRV-299): coins and every item of your corpses within 3 levels, AH or vendor, not the items
--     Questie's drop table rates; nil under 10 corpses
--   * special leathers (FRV-300, FRV-761): a beast known for one (Devilsaur Leather's three Devilsaurs, the mobs QuestieDB's
--     npcDrops names for Fel Leather) counts it only once it was counted: 5 skins of its own, 50 of its kind, or other
--     players' 10. Until then its skin is the one of its level and the row names the leather (row.skinLeft), in every row
--   * kinds of loot (FRV-664): other loot and coins from mobs of the row's kind ("coins", "beast", "none"), told by your
--     corpses (looted, or skinned when more), else Questie's cloth from 5%, else whether it is a beast; under 10
--     corpses a mob with coins takes every mob's average, the others none. Special leathers: from 50 skins of all the mobs of one leather what those gave, until
--     100 skins of the mob's own
--   * luck (FRV-693): Gold/h is an ordinary hour. An item your average saw fewer than 3 times, and a drop of your own that
--     came once and is a quarter or more of all the mob's corpses gave (coins and drops), count in the row's luck; an
--     open-world row averages the open world's corpses only, a dungeon row the dungeons' only
--     A rare drop's rate that is your average's reads "(your average)" (FRV-741)
--   * a mob with 5 or more of your kills is valued whatever its rated drops are worth (FRV-741); one that stands in an
--     area always is
--   * a dungeon's beast that can be skinned is valued for a skinner whatever Questie rates it (FRV-838)
--   * Questie's rates (FRV-697): one of 1% or more and over 5 times the median of the item's rates over 20+ mobs is left
--     out; a drop that falls less than once an hour at the row's pace (a dungeon row: at the pace of its rank) is luck
--   * prices (FRV-694): the lower of the listing price and the usual price, after the cut, the vendor's when that is
--     more; the tooltip names a material whose usual price moved by a quarter or more in 7 days
--   * Dungeons (FRV-303): with the checkbox, mobs whose every spawn point is in a dungeon (no battleground), rank 0 or
--     1, with the dungeon as their zone, a value per kill and no rate (no Gold/h, no Kills/h), a guess; sorted by
--     Gold/h they come after every row with a rate, the most per kill first
--   * routes (FRV-703): with Elites an elite no area holds in numbers (farmareas_test.lua has that rule and the limit by
--     its points) has a row: its points in one zone, the elites' pace up to that limit
--   * your dungeon runs (FRV-704; runlog_test.lua has their sums): with Dungeons one row per dungeon, above its mobs

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/sources/", "scan/FarmLog.lua",
    "scan/GatherLog.lua", "scan/RunLog.lua", "trade/MiningData.lua", "trade/FarmPlayers.lua", "trade/FarmAreas.lua",
    "trade/FarmRoutes.lua", "trade/FarmQuestie.lua", "trade/Farm.lua" }

-- with the seed log and the seed's worth (FRV-526, FRV-528): a herb seed at its Best
local SEED_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/sources/", "scan/FarmLog.lua",
    "scan/GatherLog.lua", "scan/SeedLog.lua", "trade/Seeds.lua", "trade/FarmPlayers.lua", "trade/FarmAreas.lua",
    "trade/FarmRoutes.lua", "trade/FarmQuestie.lua", "trade/Farm.lua" }

local function Load(files)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files or FILES)
    return FM, env
end

-- Scholomance, Stratholme, and Alterac Valley: a battleground Questie's dungeon table holds too
local DUNGEONS = { [2057] = true, [2017] = true, [2597] = true }
local DUNGEON_NAMES = { [2057] = "Scholomance", [2017] = "Stratholme", [2597] = "Alterac Valley" }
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

-- The pass over a Questie stub (byName: the mobs it valued, then its rows; no zone has a map size here unless opts.sizes
-- = { [areaId] = { map, w, h } }; opts.noQuestie: without the AddOn): npcs[id] = QuestieDB's NPC, drops[itemId][npcId] = Wowhead's rate in percent; an item
-- sells for 1g at a vendor (opts.vendor[id] another price, 0 none) and, with opts.ah[id], on the AH at that cheapest
-- price (54 listed by others) with opts.buyers[id] buyers a day; the character is level 55 (opts.level) with skinning
-- 300 (opts.skill); opts.filters = the Farm filters; opts.npcDrops[itemId] = QuestieDB's npcDrops of an item;
-- opts.gather = the gather log's lines (FRV-525), opts.herb the character's Herbalism and opts.mine its Mining
-- (FRV-538; none without them);
-- opts.usual[id] = the item's usual price, or { 7 days ago, now } (FRV-694; none without it);
-- opts.players = other players' counts (FRV-699): [npcId] = a mob of DropTablesData, opts.format its layout (1); opts.quest
-- [id] = the item is a quest item; opts.runs = the run log of the character "Tester" and others (FRV-704); opts.unloaded = the items whose data the client has not loaded: [id] = true, its answer
-- comes with the next frame, "never", or "asked" = it comes as soon as its price was asked for (GetItemInfo loads too);
-- opts.seedFiles loads the seed log and the seed's worth too, opts.seeds = the seed log's lines (FRV-526, FRV-528)
local function Pass(npcs, drops, opts)
    opts = opts or {}
    local FM, env = Load(opts.seedFiles and SEED_FILES)
    env.ForeverMarketDB = { realms = { ["TestRealm-Alliance"] = { farm = opts.farm or {}, gather = opts.gather,
        seeds = opts.seeds, runs = opts.runs } } }
    env.UnitGUID = function() return "Player-6842-00CB83C3" end
    env.UnitLevel = function() return opts.level or 55 end
    env.UnitFactionGroup = function() return opts.faction or "Alliance" end
    env.GetItemInfo = function(id)
        local vendor = (opts.vendor or {})[id] or 10000
        return "Item", nil, nil, nil, nil, nil, nil, nil, nil, nil, vendor
    end
    env.ForeverArtisanSkinningDB = opts.skins
    if opts.players then
        env.DropTablesData = { format = opts.format or 1, GetMob = opts.getMob or function(id) return opts.players[id] end }
    end
    env.C_Item = { GetItemInfoInstant = function(id) return id, "", "", "", 1, (opts.quest or {})[id] and 12 or 7, 0 end }
    if opts.unloaded then
        local info = env.GetItemInfo
        env.requested, env.seconds = {}, 0
        env.GetTime = function() return env.seconds end
        env.GetItemInfo = function(id)
            if not opts.unloaded[id] then return info(id) end
            if opts.unloaded[id] == "asked" then opts.unloaded[id] = nil end
        end
        env.C_Item.IsItemDataCachedByID = function(id) return not opts.unloaded[id] end
        env.C_Item.RequestLoadItemDataByID = function(id)
            env.requested[#env.requested + 1] = id
            if opts.unloaded[id] == "never" then return end
            env.C_Timer.After(0, function()
                opts.unloaded[id] = nil
                env.FireEvent("ITEM_DATA_LOAD_RESULT", id, true)
                env.FireEvent("GET_ITEM_INFO_RECEIVED", id, true)
            end)
        end
        local after = env.C_Timer.After -- a frame lasts a tenth of a second
        env.C_Timer.After = function(s, fn) after(s, function() env.seconds = env.seconds + 0.1 fn() end) end
    end
    local modules = {
        QuestieDB = { NPCPointers = npcs, GetNPC = function(_, id) return npcs[id] end,
            QueryItemSingle = function(id, field) return field == "npcDrops" and (opts.npcDrops or {})[id] or nil end },
        DropDB = { tableWowhead = drops },
        ZoneDB = { IsDungeonZone = IsDungeon, GetLocalizedDungeonName = function(_, id) return DUNGEON_NAMES[id] end,
            GetDungeons = function() return DUNGEONS end,
            GetUiMapIdByAreaId = function(_, id) return opts.sizes and opts.sizes[id] and opts.sizes[id][1] or nil end },
    }
    if not opts.noQuestie then env.QuestieLoader = { ImportModule = function(_, name) return modules[name] end } end
    if opts.ready then env.Questie = { API = { isReady = true } } end
    env.C_Map = env.C_Map or {}
    env.C_Map.GetMapWorldSize = function(map)
        for _, size in pairs(opts.sizes or {}) do
            if size[1] == map then return size[2], size[3] end
        end
        return 0, 0
    end
    FM.InitializeSavedData()
    local set = FM.FilterSet("farm")
    for k, v in pairs(opts.filters or {}) do set[k] = v end
    local ah, buyers = opts.ah or {}, opts.buyers or {}
    FM.FpView = function() return { Get = function(key)
        local price = ah[tonumber(key)]
        return price and { ladder = { { price } }, qty = 54, own = 0 } or nil
    end } end
    -- buyers a day by item (trade/calc/FlipRule.lua's FM.Buyers over its records)
    local items = FM.R().items
    for id in pairs(ah) do items[tostring(id)] = { id = id } end
    FM.DetailRecords = function(item) return item end
    FM.Buyers = function(item) return { perDay = buyers[item.id] } end
    if opts.usual then
        FM.UsualPrice = function(key, at)
            local u = opts.usual[tonumber(key)]
            if type(u) == "table" then return at <= FM.Now() - 7 * 86400 and u[1] or u[2] end
            return u
        end
    end
    -- scan/Snapshot.lua's slicing, run at once
    FM.RunSliced = function(list, _, fn, onDone)
        for i, entry in ipairs(list) do
            fn(entry, i)
            if opts.progress then opts.progress[#opts.progress + 1] = FM.FarmProgress() end -- the loader's (FRV-406)
            if opts.during then opts.during(FM, env) end
        end
        if onDone then onDone() end
    end
    FM.SkinningSkill = function() return opts.skill or 300 end
    FM.GatherSkill = function(line)
        return line == FM.GATHER_HERBALISM and opts.herb or line == FM.GATHER_MINING and opts.mine or 0
    end
    FM.MapName = function(map) return ({ [1429] = "Elwynn Forest", [1436] = "Westfall" })[map] end
    FM.ComputeFarm()
    env.FlushTimers()
    local byName = {}
    for _, row in pairs(FM.farm.mobs or {}) do byName[row.mobName] = row end
    for _, row in ipairs(FM.farm.rows or {}) do byName[row.mobName] = row end
    return byName, FM, env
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
    local drops = { [18401] = { [11] = 40, [12] = 40, [13] = 40, [14] = 40, [15] = 40, [16] = 40, [17] = 40, [18] = 40 } }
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

H.test("farm pass: its progress for the loader runs to 1 over its parts, none once it is done (FRV-406)", function()
    local world = { [139] = { { 40, 50 } } }
    local npcs = { [11] = Npc("Scarlet Medic", nil, world), [12] = Npc("Horde Guard", "H", world) }
    local progress = {}
    local _, FM = Pass(npcs, { [18401] = { [11] = 4, [12] = 4 }, [18402] = { [11] = 4 } }, { progress = progress })
    H.same({ progress[1], progress[2] }, { 0.25, 0.5 }, "two items: the first half")
    for i = 3, #progress do H.eq(progress[i] > progress[i - 1], true, "where the mobs stand, then the mobs, growing " .. i) end
    H.eq(progress[#progress], 0.95, "the last mob: only the areas are left")
    H.eq(FM.FarmProgress(), nil, "done: none")
    progress = {}
    _, FM = Pass(npcs, { [18401] = { [11] = 4 } }, { progress = progress, sizes = { [139] = { 1423, 4000, 2700 } } })
    H.eq(progress[#progress], 0.95, "one point makes no area")
end)

H.test("farm pass: one more pass after a filter change keeps the loader's start, a pass of a later frame starts anew (FRV-406)", function()
    local world = { [139] = { { 40, 50 } } }
    local starts, first = {}, nil
    local _, FM, env = Pass({ [11] = Npc("Scarlet Medic", nil, world) }, { [18401] = { [11] = 4 } }, { during = function(FM, env)
        local _, since = FM.FarmProgress()
        starts[#starts + 1] = since
        if not first then
            first = since
            env.clock = env.clock + 0.5 -- the pass runs on
            FM.ComputeFarm() -- a filter changed while it runs: one more pass when it ends
        end
    end })
    H.eq(#starts > 2, true, "the second pass ran")
    for i, since in ipairs(starts) do H.eq(since, first, "the second pass keeps the first one's start " .. i) end
    starts = {}
    env.clock = env.clock + 5
    FM.ComputeFarm()
    env.FlushTimers()
    H.eq(starts[1], env.clock, "a pass of a later frame: its own start")
end)

-- FRV-1208 (trade/calc/Cancel.lua: loaded behind the pass's files, FM.CancelFarm is all that is read here)
H.test("farm pass: a Cancel ends it at any slice, the spots of before stay until Refresh, a changed filter or newer data", function()
    local world = { [139] = { { 40, 50 } } }
    local _, FM, env = Pass({ [11] = Npc("Scarlet Medic", nil, world) }, { [18401] = { [11] = 4 } })
    local chunk = assert(loadfile("addons/ForeverFreeMarket/trade/calc/Cancel.lua"))
    FM.TradeCalc = FM.TradeCalc or { pass = {}, PassEnd = function() end, HOLDINGS = {} }
    setfenv(chunk, env)
    chunk("ForeverFreeMarket", FM)
    FM.HoldInputs = function() end
    FM.AutoTrigger = function() return true end
    FM.R().last = { t = env.clock, fp = {} }
    H.eq(FM.CancelFarm(), false, "nothing to stop")
    -- the slices one at a time
    local slices = {}
    FM.RunSliced = function(list, _, fn, onDone, _, alive)
        local function Slice(i)
            if alive and not alive() then return end
            if i > #list then return onDone and onDone() end
            fn(list[i], i)
            slices[#slices + 1] = function() Slice(i + 1) end
        end
        Slice(1)
    end
    local rows, ended = FM.farm.rows, false
    for at = 0, 60 do
        FM.ComputeFarm()
        for _ = 1, at do
            env.FlushTimers()
            local slice = table.remove(slices, 1)
            if slice then slice() end
        end
        if not FM.FarmBusy() then ended = true break end
        H.eq(FM.CancelFarm(), true, "stopped at slice " .. at)
        while slices[1] do
            table.remove(slices, 1)()
            env.FlushTimers()
        end
        env.FlushTimers()
        H.same({ FM.FarmBusy(), FM.farm.rows == rows, FM.FarmStopped() }, { false, true, true }, "slice " .. at .. ": the spots of before")
        FM.EnsureFarm()
        H.eq(FM.FarmBusy(), false, "its tick starts nothing")
    end
    H.eq(ended, true, "every slice of a pass")
    FM.ComputeFarm()
    FM.CancelFarm()
    FM.R().last = { t = env.clock + 60, fp = {} }
    H.eq(FM.FarmStopped(), false, "a newer snapshot with its trigger ticked")
    FM.AutoTrigger = function() return false end
    H.eq(FM.FarmStopped(), true, "without it: it waits")
    FM.ComputeFarm()
    H.same({ FM.FarmBusy(), FM.farm.stopped }, { true }, "Refresh and a changed filter compute")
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

H.test("farm pass: without Questie your farm log's mobs and the beasts of ForeverArtisan's log are the rows (FRV-701)", function()
    local raw, mobsByName = {}, {}
    for _, name in ipairs({ "Plain Beast", "Low Beast" }) do
        local level = name == "Plain Beast" and 55 or 20
        raw[#raw + 1] = { mob = name, level = level, items = { { id = 8170, n = 1 } } }
        mobsByName[name] = { n = 1, minL = level, maxL = level }
    end
    local opts = { skins = { raw = raw, zones = { { zone = "Feralas", mobs = mobsByName } } }, noQuestie = true,
        farm = { skinRepair = 1, mobs = {
            ["11"] = { n = "Known Medic", z = "Western Plaguelands", lv = 55, l = 20, k = 20, c = 4000, s = 0, d = { ["999"] = 20 }, sk = {} },
            ["12"] = { z = "Western Plaguelands", l = 20, k = 20, c = 4000, s = 0, d = { ["999"] = 20 }, sk = {} } } } }
    local _, FM = Pass({}, {}, opts)
    local names = {}
    for i, row in ipairs(FM.farm.rows) do names[i] = row.mobName .. ", " .. row.zone end
    table.sort(names)
    H.same(names, { "Known Medic, Western Plaguelands", "Plain Beast, Feralas" },
        "a mob whose level the log has, a beast in the range; none without a level")
    H.eq(FM.farm.questie, false, "the tab says what is missing")
    opts.noQuestie = nil
    _, FM = Pass({}, {}, opts)
    H.eq(#FM.farm.rows, 0, "with Questie only what stands somewhere counts")
    H.eq(FM.farm.questie, true, "and nothing is missing")
end)

H.test("farm pass: without Questie 1 to 4 skins do not count a special leather either, 5 do (FRV-761)", function()
    local function Dino(skins, bears, coins)
        local raw = {}
        for i = 1, skins do raw[#raw + 1] = { mob = "Devilsaur", level = 55, items = { { id = 15417, n = 2 } } } end
        for i = 1, bears do raw[#raw + 1] = { mob = "Plain Beast", level = 55, items = { { id = 8170, n = 1 } } } end
        local zones = { { zone = "Un'Goro Crater", mobs = { Devilsaur = { n = skins, minL = 55, maxL = 55 }, ["Plain Beast"] = { n = bears, minL = 55, maxL = 55 } } } }
        return Pass({}, {}, { skins = { raw = raw, zones = zones }, noQuestie = true, vendor = { [15417] = 20000, [8170] = 500 },
            farm = { skinRepair = 1, names = { Devilsaur = "6498" },
                mobs = { ["6498"] = { n = "Devilsaur", lv = 55, l = 5, k = 5, c = coins or 0, s = 0, d = {}, sk = {} } } } })
    end
    local rows = Dino(1, 1)
    H.eq(rows["Devilsaur"], nil, "one skin and nothing else: worth nothing yet, no row")
    H.same({ rows["Plain Beast"].skin, rows["Plain Beast"].skinLeft }, { 500, nil }, "a beast without one counts from the first skin as before")
    local dino = Dino(1, 1, 500)["Devilsaur"]
    H.same({ dino.skin, dino.skinSource, dino.perKill, dino.skinLeft }, { 0, nil, 100, { key = "15417", value = 20000 } },
        "a mob with coins: those alone, the leather named")
    dino = Dino(4, 20)["Devilsaur"]
    H.same({ dino.skinSource, dino.skin, dino.skinLeft.key }, { "its level", 500, "15417" }, "4 skins: the skin of its level, a Rugged Leather")
    dino = Dino(5, 20)["Devilsaur"]
    H.same({ dino.skinSource, dino.skin, dino.skinLeft }, { "ForeverArtisan", 40000, nil }, "5 skins: 2 leathers a skin")
end)

H.test("farm pass: without Questie a mob is known for a special leather by its skins, in the pool and for the farm log's rows (FRV-761)", function()
    local FEL = "248825"
    local function Fel(bears, mobs, names)
        local raw = {}
        local function Skins(mob, n, id) for i = 1, n do raw[#raw + 1] = { mob = mob, level = 57, items = { { id = id, n = 1 } } } end end
        Skins("Hyjal Bear", bears, 248825)
        Skins("Hyjal Stag", 2, 248825)
        Skins("Plain Beast", 1, 8170)
        local zones = { { zone = "Mount Hyjal", mobs = { ["Hyjal Bear"] = { n = bears, minL = 57, maxL = 57 },
            ["Hyjal Stag"] = { n = 2, minL = 57, maxL = 57 }, ["Plain Beast"] = { n = 1, minL = 57, maxL = 57 } } } }
        return Pass({}, {}, { skins = { raw = raw, zones = zones }, noQuestie = true, vendor = { [248825] = 10000, [8170] = 500 },
            farm = { skinRepair = 1, names = names, mobs = mobs or {} } })
    end
    local rows = Fel(30)
    H.same({ rows["Hyjal Bear"].skin, rows["Hyjal Bear"].skinSource }, { 10000, "ForeverArtisan" }, "30 skins of the bear count")
    H.eq(rows["Hyjal Stag"], nil, "the stag's 2 do not, and the bear's are no skin of its level")
    H.same({ rows["Plain Beast"].skin, rows["Plain Beast"].skinSource }, { 500, "ForeverArtisan" }, "nor an ordinary beast's")
    rows = Fel(48)
    H.same({ rows["Hyjal Stag"].skin, rows["Hyjal Stag"].skinSource, rows["Hyjal Stag"].skinN }, { 10000, "its kind", 50 },
        "50 skins of both: the stag's kind")
    -- the farm log's 30 skins of a mob it has no name for are the bear's again, not 30 more
    rows = Fel(30, { ["9000"] = { l = 30, k = 30, c = 0, s = 30, d = {}, sk = { [FEL] = 30 } } })
    H.same({ rows["Hyjal Bear"].skinSource, rows["Hyjal Stag"] }, { "ForeverArtisan", nil }, "32 skins, not 62")
    -- a row of the farm log: the mob has a level from a time with Questie, coins, and no skins of its own there
    local mobs = { ["9001"] = { n = "Hyjal Stag", lv = 57, l = 20, k = 20, c = 4000, s = 0, d = {}, sk = {} } }
    local stag = Fel(30, mobs, { ["Hyjal Stag"] = "9001" })["Hyjal Stag"]
    H.same({ stag.skin, stag.skinSource, stag.coins, stag.skinLeft }, { 0, nil, 200, { key = FEL, value = 10000 } },
        "its coins, the leather named")
end)

H.test("farm pass: skins logged while Questie was off count for their kind once it is back (FRV-761)", function()
    local mobs = { ["6498"] = { l = 60, k = 60, c = 0, s = 60, d = {}, sk = { ["15417"] = 60 } } } -- no name, no level
    local function Saur(name, x) return { name = name, minLevel = 54, maxLevel = 55, rank = 0, spawns = { [490] = { { x, x } } } } end
    local rows = Pass({ [6499] = Saur("Ironhide Devilsaur", 50), [6498] = Saur("Devilsaur", 40) }, {}, { vendor = { [15417] = 20000 }, skins = { raw = {}, zones = {} }, farm = { skinRepair = 1, names = {}, mobs = mobs } })
    local ironhide = rows["Ironhide Devilsaur"]
    H.same({ ironhide.skinSource, ironhide.skin, ironhide.skinN }, { "its kind", 20000, 60 }, "the Devilsaur's 60 skins")
end)

H.test("farm depth: a session's units sell at the AH price up to a quarter of the buyers a day, the rest at the vendor's", function()
    local FM = Load()
    -- under the share: 5 units, 23 buyers (5.75 sell)
    H.same({ FM.FarmDepthValue(5, 300000, 100, 23) }, { 1500000, false, 5 }, "under the share")
    -- over it: 7.6 units, 5.75 at 31g, 1.85 at 1s
    local value, cut, sellable = FM.FarmDepthValue(7.6, 310000, 100, 23)
    H.eq(cut, true, "over the share: cut")
    H.eq(sellable, 5.75, "a quarter of 23")
    H.eq(math.floor(value + 0.5), math.floor(5.75 * 310000 + 1.85 * 100 + 0.5), "5.75 at the AH, the rest at the vendor")
    H.eq(FM.FarmDepthValue(7.6, 310000, 0, 23), 5.75 * 310000, "no vendor price: the rest is worth nothing")
    H.same({ FM.FarmDepthValue(7.6, 310000, 100, nil) }, { 7.6 * 310000, false, 7.6 }, "no buyers figure: all at the AH price")
    H.same({ FM.FarmDepthValue(3, 310000, 100, 0) }, { 300, true, 0 }, "zero buyers: all at the vendor's")
    H.same({ FM.FarmDepthValue(0, 310000, 100, 23) }, { 0, false, 0 }, "no units")
end)

H.test("farm level range: your level -15 to +2 unless set, a mob in it when any of its levels is", function()
    local FM = Load()
    H.same({ FM.FarmLevelRange({ farmMinLevel = 0, farmMaxLevel = 0 }, 60) }, { 45, 62 }, "follows level 60")
    H.same({ FM.FarmLevelRange(nil, 10) }, { 1, 12 }, "at least 1")
    H.same({ FM.FarmLevelRange({ farmMinLevel = 55, farmMaxLevel = 0 }, 60) }, { 55, 62 }, "a from set, the to follows")
    H.same({ FM.FarmLevelRange({ farmMinLevel = 55, farmMaxLevel = 62 }, 40) }, { 55, 62 }, "both set: the level does not matter")
    H.same({ FM.FarmLevelRange({ farmMinLevel = 62, farmMaxLevel = 50 }, 60) }, { 50, 62 }, "a from above the to: swapped")
    H.eq(FM.FarmLevelFits(46, 48, 45, 62), true, "Black Slayer at 60 by default")
    H.eq(FM.FarmLevelFits(46, 48, 55, 62), false, "not with 55 to 62")
    H.eq(FM.FarmLevelFits(53, 55, 55, 62), true, "one level in the range is enough")
    H.eq(FM.FarmLevelFits(63, 63, 55, 62), false, "above it")
end)

H.test("farm ranks: 0 always, 1 with the Elites checkbox, rare elite, boss and rare never", function()
    local FM = Load()
    for _, case in ipairs({ { 0, false, true }, { 0, true, true }, { nil, false, true }, { 1, false, false }, { 1, true, true },
        { 2, true, false }, { 3, true, false }, { 4, true, false }, { 2, false, false }, { 4, false, false } }) do
        H.eq(FM.FarmRankListed(case[1], case[2]), case[3], "rank " .. tostring(case[1]) .. (case[2] and " with elites" or ""))
    end
end)

H.test("farm pace: yours after 30 minutes of farming with a kill, else the default", function()
    local FM = Load()
    H.same({ FM.FarmPace(1799, 40, 60) }, { 60, false }, "under 30 minutes: the default")
    H.same({ FM.FarmPace(1800, 35, 60) }, { 70, true }, "30 minutes, 35 kills: 70 an hour")
    H.same({ FM.FarmPace(3600, 0, 25) }, { 25, false }, "no kill: the default")
    H.same({ FM.FarmPace(nil, nil, 25) }, { 25, false }, "nothing logged")
end)

H.test("farm conf: whose drops, whose skin and whose pace decide it, the weakest of them (FRV-699, FRV-702)", function()
    local FM = Load()
    local worth = {}
    for _, case in ipairs({ { "your kills" }, { "your kills", "ForeverArtisan" }, { "your kills", "your skins" },
        { "your kills", "its kind" }, { "your kills", "players" }, { "your kills", "its level" },
        { "players" }, { "players", "your skins" }, { "players", "its level" }, { "Questie", "your skins" }, { nil, "players" } }) do
        worth[#worth + 1] = FM.FarmWorth(case[1], case[2])
    end
    H.same(worth, { "yours", "yours", "yours", "yours", "players", "estimate", "players", "players", "estimate",
        "estimate", "estimate" }, "what a kill is worth: your skins of its kind are yours, those of its level an estimate")
    H.eq(FM.FarmConf({ worth = "yours", paceOwn = true }), "yours", "a mob's row: your pace at its level is enough")
    H.eq(FM.FarmConf({ worth = "yours", paceOwn = false }), "estimate", "the default pace")
    H.eq(FM.FarmConf({ worth = "yours", noRate = true }), "yours", "a dungeon's mob has no pace to guess")
    H.eq(FM.FarmConf({ worth = "players", paceOwn = true }), "players", "other players' drops")
    H.eq(FM.FarmConf({ worth = "estimate", paceOwn = true }), "estimate", "Questie's rates or an average")
    -- an area's row (FRV-702)
    H.eq(FM.FarmConf({ worth = "yours", area = true, paceOwn = true }), "estimate", "an area whose pace is worked out")
    H.eq(FM.FarmConf({ worth = "yours", area = true, paceHere = true }), "yours", "and one you measured there")
    H.eq(FM.FarmConf({ worth = "players", area = true, paceOwn = true }), "players", "other players' drops at your level's pace")
    H.eq(FM.FarmConf({ worth = "players", area = true, paceHere = true }), "players", "or at your own pace there")
    H.eq(FM.FarmConf({ worth = "players", area = true }), "estimate", "never at the default pace")
end)

H.test("farm average: every item of your corpses within 3 levels, AH-priced gear too, not Questie's rated items", function()
    local FM = Load()
    local mobs = {
        ["1"] = { lv = 55, l = 6, c = 1200, d = { ["10101"] = 3, ["4306"] = 3, ["999"] = 6 } }, -- a green, cloth, a grey
        ["2"] = { lv = 58, l = 4, c = 800, d = { ["999"] = 4 } },
        ["3"] = { lv = 59, l = 30, c = 9000, d = { ["999"] = 30 } }, -- 4 levels away
        ["4"] = { lv = 55, l = 0, k = 5, c = 0, d = {} },            -- killed, never looted
    }
    local avg = FM.FarmAverage(mobs, 55, { ["4306"] = true })
    H.eq(avg.kills, 10, "the corpses within 3 levels")
    H.eq(avg.coins, 200, "coins per corpse")
    H.same(avg.items, { ["10101"] = 3, ["999"] = 10 }, "the green and the grey; cloth that Questie rates is left out")
    H.eq(FM.FarmAverage(mobs, 50, nil), nil, "under 10 corpses: none")
end)

H.test("farm average: an item seen once or twice is luck, one seen three times ordinary loot (FRV-693)", function()
    local FM = Load()
    local mobs = { ["1"] = { lv = 55, l = 6, c = 0, d = { ["1"] = 1, ["2"] = 1, ["3"] = 2, ["4306"] = 1 } },
        ["2"] = { lv = 57, l = 6, c = 0, d = { ["2"] = 1, ["3"] = 1 } } }
    local avg = FM.FarmAverage(mobs, 55, { ["4306"] = true })
    H.same(avg.items, { ["3"] = 3 }, "seen three times over the pool's mobs: ordinary")
    H.same(avg.luck, { ["1"] = 1, ["2"] = 2 }, "once and twice: luck; what Questie rates is in neither")
end)

H.test("farm average: the open world's corpses or the dungeons', told by the log's zone or Questie's spawns (FRV-693)", function()
    local FM = Load()
    local names = { Scholomance = true }
    H.eq(FM.FarmDungeonCorpse("Scholomance", nil, IsDungeon, names), true, "the zone you looted it in, Questie knows no spawn")
    H.eq(FM.FarmDungeonCorpse("Winterspring", { [2057] = { { -1, -1 } } }, IsDungeon, names), true, "every spawn point in a dungeon")
    H.eq(FM.FarmDungeonCorpse("Winterspring", { [618] = { { 5, 5 } }, [2057] = { { -1, -1 } } }, IsDungeon, names), false, "one outside")
    H.eq(FM.FarmDungeonCorpse("Winterspring", nil, IsDungeon, names), false, "nothing known: the open world's")
    H.eq(FM.FarmDungeonCorpse(nil, nil, IsDungeon, nil), false, "no zone, no names")
    local mobs = { ["1"] = { lv = 55, l = 10, c = 1000, z = "Winterspring", d = {} }, ["2"] = { lv = 55, l = 30, c = 9000, z = "Scholomance", d = {} } }
    local function World(_, mob) return not FM.FarmDungeonCorpse(mob.z, nil, IsDungeon, names) end
    H.same({ FM.FarmAverage(mobs, 55).kills, FM.FarmAverage(mobs, 55, nil, nil, nil, World).kills,
        FM.FarmAverage(mobs, 55, nil, nil, nil, World).coins }, { 40, 10, 100 }, "only the corpses that count")
end)

H.test("farm luck: a single drop of your own worth a quarter or more of all the mob gave; one that came twice never (FRV-693)", function()
    local FM = Load()
    H.eq(FM.FarmLuckyDrop(1, 2500, 10000), true, "once, a quarter")
    H.eq(FM.FarmLuckyDrop(1, 2499, 10000), false, "once, less than a quarter")
    H.eq(FM.FarmLuckyDrop(2, 9000, 10000), false, "twice, nearly all of it")
    H.eq(FM.FarmLuckyDrop(1, 0, 0), false, "worth nothing")
end)

H.test("farm rates: the median of an item's rates over 20+ mobs, the artifacts over 5 times it from 1% (FRV-697)", function()
    local FM = Load()
    local function Rates(n, rate)
        local out = {}
        for i = 1, n do out[i] = rate end
        return out
    end
    H.eq(FM.FarmRateMedian(Rates(19, 0.1)), nil, "19 mobs: too few")
    H.eq(FM.FarmRateMedian(Rates(20, 0.1)), 0.1, "20 mobs")
    local rates = Rates(19, 0.1)
    rates[20], rates[21], rates[22] = 0, "?", nil
    H.eq(FM.FarmRateMedian(rates), nil, "a rate of 0 or no number is no mob rated")
    rates = {}
    for i = 1, 21 do rates[i] = i end
    H.eq(FM.FarmRateMedian(rates), 11, "an odd count: the middle one")
    rates[22] = 22
    H.eq(FM.FarmRateMedian(rates), 11.5, "an even count: between the two")
    H.eq(FM.FarmRateArtifact(3.85, 0.06), true, "Scarlet Medic's libram")
    H.eq(FM.FarmRateArtifact(0.99, 0.06), false, "under 1%: kept")
    H.eq(FM.FarmRateArtifact(1, 0.06), true, "1%")
    H.eq(FM.FarmRateArtifact(10, 2), false, "5 times the median: kept")
    H.eq(FM.FarmRateArtifact(10.1, 2), true, "over 5 times")
    H.eq(FM.FarmRateArtifact(39, nil), false, "an item rated on few mobs: never")
    H.same({ FM.FarmRareDrop(0.02, 49), FM.FarmRareDrop(0.02, 50), FM.FarmRareDrop(0.02, 51) }, { true, false, false },
        "less than once an hour: rare")
end)

H.test("farm prices: the lower of the listing and the usual price, the usual price's trend from a quarter (FRV-694)", function()
    local FM = Load()
    H.eq(FM.FarmSellPrice(6000, 1700), 1700, "a spike: the usual price")
    H.eq(FM.FarmSellPrice(1500, 1700), 1500, "listed under it: the listing")
    H.eq(FM.FarmSellPrice(6000, nil), 6000, "no usual price: the listing")
    H.eq(FM.FarmPriceTrend(100, 125), "rising", "a quarter up")
    H.eq(FM.FarmPriceTrend(100, 124), nil, "less")
    H.eq(FM.FarmPriceTrend(100, 75), "falling", "a quarter down")
    H.eq(FM.FarmPriceTrend(100, 76), nil, "less")
    H.same({ FM.FarmPriceTrend(nil, 100), FM.FarmPriceTrend(100, nil), FM.FarmPriceTrend(0, 100) }, {}, "a price missing: none")
end)

H.test("farm loot kind: your corpses first, then Questie's cloth, then whether it is a beast (FRV-664)", function()
    local FM = Load()
    local function Kind(looted, coins, cloth, beast)
        return FM.FarmLootKind(looted and { l = looted, c = coins } or nil, cloth, beast)
    end
    H.eq(Kind(1, 5, nil, true), "coins", "one coin is enough, skinned or not")
    H.eq(Kind(3, 0, 30, false), "none", "3 corpses without a coin win over the cloth")
    H.eq(Kind(3, 0, nil, true), "beast", "... and skinned: a beast")
    H.eq(Kind(2, 0, 5, false), "coins", "2 corpses say nothing yet: cloth from 5%")
    H.eq(Kind(nil, nil, 5, true), "coins", "never killed, with cloth")
    H.eq(Kind(nil, nil, 4.9, true), "beast", "never killed, a little cloth and skinned: a beast")
    H.eq(Kind(nil, nil, nil, true), "beast", "never killed, skinned")
    H.eq(Kind(nil, nil, nil, false), nil, "never killed, nothing tells")
end)

H.test("farm average: of one kind of mob only (FRV-664)", function()
    local FM = Load()
    local mobs = {
        ["1"] = { lv = 55, l = 10, c = 2000, d = { ["4306"] = 10 } },
        ["2"] = { lv = 55, l = 12, c = 0, s = 12, d = { ["999"] = 6 } },
        ["3"] = { lv = 55, l = 9, c = 0, d = { ["777"] = 9 } },
    }
    local function KindOf(_, mob) return FM.FarmLootKind(mob, nil, (mob.s or 0) > 0) end
    local all, beasts = FM.FarmAverage(mobs, 55, nil), FM.FarmAverage(mobs, 55, nil, "beast", KindOf)
    H.eq(all.kills, 31, "without a kind: every corpse")
    H.same({ beasts.kills, beasts.coins, beasts.items }, { 12, 0, { ["999"] = 6 } }, "the beast's corpses, no coins")
    H.eq(FM.FarmAverage(mobs, 55, nil, "coins", KindOf).coins, 200, "coins a corpse of those that drop them")
    H.eq(FM.FarmAverage(mobs, 55, nil, "none", KindOf), nil, "9 corpses: too few")
end)

H.test("farm average: a corpse without loot counts by its skin (FRV-664)", function()
    local FM = Load()
    local mobs = {
        ["1"] = { lv = 55, l = 5, c = 0, s = 13, d = { ["999"] = 8 } }, -- 8 empty corpses, skinned straight away
        ["2"] = { lv = 55, l = 0, c = 0, s = 3, d = {} },               -- only empty ones
        ["3"] = { lv = 55, l = 4, c = 0, s = 2, d = { ["999"] = 2 } },  -- 2 looted ones not skinned
    }
    local avg = FM.FarmAverage(mobs, 55, nil, "beast", function() return "beast" end)
    H.same({ avg.kills, avg.items }, { 20, { ["999"] = 10 } }, "13, 3 and 4 corpses")
    H.eq(FM.FarmAverage({ ["1"] = { lv = 55, l = 0, s = 12, d = {} } }, 55, nil).kills, 12, "skins alone are corpses")
end)

H.test("farm skin pool: the skins of every mob of a leather, none counted twice (FRV-664)", function()
    local FM = Load()
    local pool = FM.FarmSkinPool({
        { artisan = { n = 30, items = { a = 20, b = 10 } }, own = { n = 12, items = { a = 12 } } }, -- the same skins
        { artisan = { n = 2, items = { a = 2 } }, own = { n = 25, items = { a = 15, b = 10 } } },
        { own = { n = 5, items = { b = 5 } } },
        { own = { n = 0, items = {} } },
        {},
    })
    H.same({ pool.n, pool.mobs, pool.items }, { 60, 3, { a = 35, b = 25 } }, "the longer log of each mob")
    H.same({ FM.FarmSkinSource(0, 0, true, 49) or "none", FM.FarmSkinSource(0, 0, true, 50), FM.FarmSkinSource(99, 12, true, 120),
        FM.FarmSkinSource(100, 0, true, 120), FM.FarmSkinSource(0, 100, true, 120) },
        { "none", "its kind", "its kind", "ForeverArtisan", "your skins" }, "from 50 of the kind until 100 of its own")
    H.eq(FM.FarmSkinSource(3, 0, false, 120), "ForeverArtisan", "a mob not known for a leather has no kind")
end)

-- A level 60 farm log: 30 minutes, 50 kills (100 an hour); opts as Pass
local function Pass60(npcs, drops, opts)
    opts = opts or {}
    opts.level = opts.level or 60
    opts.farm = opts.farm or { active = 1800, kills = 50, mobs = {} }
    return Pass(npcs, drops, opts)
end

H.test("farm pass: a level 60 sees the Blasted Lands by default, not with the range set to 55-62 (FRV-298)", function()
    local world = { [4] = { { 40, 50 }, { 42, 52 } } }
    local npcs = { [5982] = Npc("Black Slayer", nil, world, { minLevel = 46, maxLevel = 48 }),
        [31] = Npc("Low Rat", nil, world, { minLevel = 40, maxLevel = 44 }) }
    local drops = { [8396] = { [5982] = 34, [31] = 34 } }
    local rows, FM = Pass60(npcs, drops)
    H.eq(rows["Black Slayer"] ~= nil, true, "46-48 at 60: listed")
    H.eq(rows["Low Rat"], nil, "40-44: below 45")
    H.same({ FM.farm.lo, FM.farm.hi }, { 45, 62 }, "the range in use for the footer")
    rows, FM = Pass60(npcs, drops, { filters = { farmMinLevel = 55, farmMaxLevel = 62 } })
    H.eq(rows["Black Slayer"], nil, "55-62: gone")
    H.same({ FM.farm.lo, FM.farm.hi }, { 55, 62 }, "the range set")
end)

H.test("farm pass: elites only with the checkbox, at 25 kills an hour or your elite pace; rares and bosses never", function()
    local world = {}
    for i = 1, 20 do world[i] = { i, i } end
    world = { [618] = world } -- 20 spawn points: no cap
    local npcs = { [7428] = Npc("Frostmaul Giant", nil, world, { minLevel = 57, maxLevel = 58, rank = 1 }),
        [10197] = Npc("Mezzir the Howler", nil, world, { minLevel = 55, maxLevel = 55, rank = 4 }),
        [10200] = Npc("Rak'shiri", nil, world, { minLevel = 57, maxLevel = 57, rank = 2 }),
        [10201] = Npc("Lady Hederine", nil, world, { minLevel = 61, maxLevel = 61, rank = 3 }),
        [7440] = Npc("Winterfall Den Watcher", nil, world, { minLevel = 56, maxLevel = 57 }) }
    local drops = { [12808] = { [7428] = 40, [10197] = 40, [10200] = 40, [10201] = 40, [7440] = 10 } }
    local rows = Pass60(npcs, drops)
    H.eq(rows["Frostmaul Giant"], nil, "an elite without the checkbox: not")
    H.eq(rows["Winterfall Den Watcher"].kph, 100, "an ordinary mob: your pace")
    rows = Pass60(npcs, drops, { filters = { farmElites = true } })
    local giant = rows["Frostmaul Giant"]
    H.eq(giant ~= nil and giant.elite, true, "with the checkbox: listed, an elite")
    H.same({ giant.kph, giant.paceOwn }, { 25, false }, "25 kills an hour until your elite kills say otherwise")
    H.eq(rows["Mezzir the Howler"], nil, "a rare: never")
    H.eq(rows["Rak'shiri"], nil, "a rare elite: never")
    H.eq(rows["Lady Hederine"], nil, "a boss: never")
    H.eq(rows["Winterfall Den Watcher"].kph, 100, "the ordinary pace unchanged")
    rows = Pass60(npcs, drops, { filters = { farmElites = true },
        farm = { active = 1800, kills = 50, eliteActive = 1800, eliteKills = 15, mobs = {} } })
    H.same({ rows["Frostmaul Giant"].kph, rows["Frostmaul Giant"].paceOwn }, { 30, true }, "your elite pace: 15 in 30 minutes")
end)

H.test("farm pass: a thin market cuts the drop's worth, a deep one or one without a buyers figure is as before (FRV-297)", function()
    local spawns = {}
    for i = 1, 10 do spawns[i] = { i, i } end
    local npcs = { [1832] = Npc("Scarlet Medic", nil, { [28] = spawns }, { minLevel = 54, maxLevel = 55 }),
        [5982] = Npc("Black Slayer", nil, { [4] = spawns }, { minLevel = 46, maxLevel = 48 }) }
    -- Libram of Voracity 3.8% on the medic (23 buyers a day, no vendor price), Vulture Gizzard 34% on the vulture (836),
    -- a third item without a buyers figure
    local drops = { [18333] = { [1832] = 3.8 }, [8396] = { [5982] = 34 }, [4500] = { [5982] = 10 } }
    local rows = Pass60(npcs, drops, { ah = { [18333] = 326317, [8396] = 21900, [4500] = 5001 },
        vendor = { [18333] = 0, [8396] = 0, [4500] = 0 }, buyers = { [18333] = 23, [8396] = 836 } })
    local medic = rows["Scarlet Medic"]
    local libram = medic.parts[1]
    H.eq(libram.value, 326316 * 0.95, "the AH price after the cut")
    H.eq(libram.cut, true, "cut by the depth")
    H.eq(math.floor(libram.units * 10 + 0.5), 76, "100 kills an hour for 2 hours at 3.8%: 7.6")
    local total = 5.75 * libram.value -- 5.75 units sell, the rest at no vendor price
    H.eq(math.floor(libram.per + 0.5), math.floor(total / libram.units * 0.038 + 0.5), "a kill's worth counts what sells")
    H.eq(math.floor(medic.paperGph + 0.5), math.floor(100 * (0.038 * libram.value + medic.coins + medic.loot) + 0.5),
        "on paper: every unit at the AH price")
    H.eq(medic.paperGph > medic.gph, true, "the row's gold per hour is less than on paper")
    H.eq(medic.cutParts, 1, "the tooltip says that one is cut")
    local slayer = rows["Black Slayer"]
    for _, part in ipairs(slayer.parts) do
        H.eq(part.per, part.paper, "the vulture's drops as before: " .. part.key)
    end
    H.eq(slayer.noBuyers, 1, "the item without a buyers figure is counted as one")
end)

H.test("farm pass: a mob you never killed gets your average of all loot at its level, a rated item once (FRV-299)", function()
    local world = { [139] = { { 40, 50 }, { 42, 52 }, { 44, 54 }, { 46, 56 }, { 48, 58 }, { 50, 60 }, { 52, 62 }, { 54, 64 }, { 56, 66 } } }
    local npcs = { [11] = Npc("Scarlet Medic", nil, world), [12] = Npc("Ghoul", nil, world) }
    -- the farm log: 20 corpses of ghouls at 55 (30 minutes, 35 kills: 70 an hour), with coins, a grey, a green (three
    -- times: no luck) and Runecloth, which Questie rates on the medic
    local farm = { active = 1800, kills = 35, mobs = {
        ["12"] = { n = "Ghoul", lv = 55, l = 10, k = 10, c = 2000, s = 0, d = { ["999"] = 10, ["10101"] = 3, ["14047"] = 4 }, sk = {} },
        ["13"] = { n = "Ghast", lv = 56, l = 10, k = 10, c = 4000, s = 0, d = { ["999"] = 10 }, sk = {} } } }
    local drops = { [14047] = { [11] = 25 } }
    local rows = Pass(npcs, drops, { farm = farm, ah = { [10101] = 60001, [14047] = 501 },
        vendor = { [999] = 300, [10101] = 1000, [14047] = 0 }, buyers = { [10101] = 100, [14047] = 1000 } })
    local medic = rows["Scarlet Medic"]
    H.eq(medic.coinsSource, "your average", "coins from your average")
    H.eq(medic.coins, 300, "6000 coins of 20 corpses")
    -- other loot: 20 greys at 3s and 3 greens at 60000 * 0.95 over 20 corpses; the Runecloth of the farm log is not in it
    H.eq(math.floor(medic.loot + 0.5), math.floor((20 * 300 + 3 * 60000 * 0.95) / 20 + 0.5), "the grey and the AH-priced green")
    H.eq(#medic.parts, 1, "Runecloth once, from Questie's rate")
    H.eq(medic.parts[1].key, "14047", "Runecloth")
    local sum = medic.coins + medic.loot + medic.skin
    for _, part in ipairs(medic.parts) do sum = sum + part.per end
    H.eq(math.floor(sum + 0.5), math.floor(medic.perKill + 0.5), "the tooltip's lines add up to Per kill")
    H.eq(medic.conf, "estimate", "Questie's rates and your average of other mobs")
    H.eq(medic.kph, 70, "your pace")
    H.eq(medic.lootCut, 0, "100 buyers a day take the 21 greens of 2 hours")
    -- 4 buyers a day: 1 of the 21 greens sells at the AH price, 20 at the vendor's 10s; the tooltip names it
    rows = Pass(npcs, drops, { farm = farm, ah = { [10101] = 60001, [14047] = 501 },
        vendor = { [999] = 300, [10101] = 1000, [14047] = 0 }, buyers = { [10101] = 4, [14047] = 1000 } })
    medic = rows["Scarlet Medic"]
    H.eq(medic.lootCut, 1, "the green is cut by the depth")
    H.eq(math.floor(medic.lootPaper + 0.5), math.floor((20 * 300 + 3 * 60000 * 0.95) / 20 + 0.5), "on paper as before")
    H.eq(math.floor(medic.loot * 7 + 0.5), math.floor((20 * 300 * 7 + (60000 * 0.95 + 20 * 1000)) / 20 + 0.5),
        "21 greens: one at the AH price, twenty at the vendor's")
end)

H.test("farm pass: 20 of your own kills make a row yours; the default pace an estimate", function()
    local world = { [139] = { { 40, 50 }, { 42, 52 }, { 44, 54 }, { 46, 56 }, { 48, 58 }, { 50, 60 }, { 52, 62 }, { 54, 64 }, { 56, 66 } } }
    local npcs = { [12] = Npc("Ghoul", nil, world) }
    local mobs = { ["12"] = { n = "Ghoul", lv = 55, l = 20, k = 20, c = 4000, s = 0, d = { ["999"] = 20 }, sk = {} } }
    local rows = Pass(npcs, { [14047] = { [12] = 25 } }, { farm = { active = 1800, kills = 35, mobs = mobs } })
    H.eq(rows["Ghoul"].conf, "yours", "your drops, coins and pace")
    H.eq(rows["Ghoul"].dropSource, "your kills", "from your kills")
    rows = Pass(npcs, { [14047] = { [12] = 25 } }, { farm = { mobs = mobs } })
    H.eq(rows["Ghoul"].conf, "estimate", "the default pace: an estimate")
    H.eq(rows["Ghoul"].kph, 60, "60 an hour")
end)

local function Near(actual, expected, what)
    H.eq(type(actual) == "number" and math.abs(actual - expected) < 0.001, true, what .. ": " .. tostring(actual))
end

local TwoZones -- a gather log of two zones, defined with the node tests below

---------------------------------------------------------------- the ordinary hour and luck (FRV-693, FRV-697, FRV-694)

local function Spots(n)
    local out = {}
    for i = 1, n do out[i] = { i, i } end
    return out
end

-- The keys of a list of parts, in order
local function Keys(parts)
    local out = {}
    for i, part in ipairs(parts or {}) do out[i] = part.key end
    return out
end

H.test("farm pass: a lucky ring of your own kills is not in Gold/h but in the row's luck, and does not rank it (FRV-693)", function()
    local npcs = { [1] = Npc("Fleshflay Ravener", nil, { [616] = Spots(20) }), [2] = Npc("Ghoul", nil, { [139] = Spots(20) }) }
    -- 40 ravener kills: 40 coins' worth of silver, a grey each, one ring of 100g and a belt of 1g; the ghoul 2s a kill more
    local farm = { active = 1800, kills = 50, mobs = {
        ["1"] = { n = "Fleshflay Ravener", lv = 55, l = 40, k = 40, c = 40000, s = 0, d = { ["999"] = 40, ["50"] = 1, ["51"] = 1 }, sk = {} },
        ["2"] = { n = "Ghoul", lv = 55, l = 40, k = 40, c = 56000, s = 0, d = { ["999"] = 40, ["52"] = 2 }, sk = {} } } }
    local rows, FM = Pass(npcs, {}, { farm = farm, vendor = { [999] = 500, [50] = 1000000, [51] = 10000, [52] = 10000 } })
    local ravener, ghoul = rows["Fleshflay Ravener"], rows["Ghoul"]
    H.eq(ravener.perKill, 1000 + 500 + 250, "coins, the grey and the belt (once, but 1% of it all)")
    H.eq(ravener.gph, 175000, "100 kills an hour")
    H.same(Keys(ravener.luckParts), { "50" }, "the ring is its luck")
    H.eq(ravener.luckParts[1].average, nil, "by your own kills of it")
    H.same({ ravener.luckKill, ravener.luck }, { 25000, 2500000 }, "100g in 40 kills: 250g an hour on average, apart")
    H.same(Keys(ravener.parts), { "999", "51" }, "its ordinary drops, the ring not among them")
    H.same({ ghoul.perKill, #ghoul.luckParts, ghoul.luck }, { 1400 + 500 + 500, 0, 0 }, "dropped twice: ordinary, no luck")
    H.eq(FM.FarmGphBefore(ghoul, ravener), true, "ranked by the ordinary hour")
    H.eq(ravener.conf, "yours", "luck makes no estimate of it")
end)

H.test("farm pass: your average without single drops and, in the open world, without dungeon corpses (FRV-693)", function()
    local world = { [139] = Spots(20) }
    local npcs = { [11] = Npc("Scarlet Medic", nil, world), [12] = Npc("Ghoul", nil, world),
        [13] = Npc("Scholomance Adept", nil, { [2057] = Spots(3) }, { rank = 1 }),
        [14] = Npc("Scholomance Student", nil, { [2057] = Spots(3) }, { rank = 1 }),
        [15] = Npc("Darkmaster", nil, { [2057] = Spots(1) }, { rank = 3 }) }
    -- 20 ghouls: 10s and a grey of 5s each, two single drops of 100g; 40 corpses of a dungeon with 1g coins and 3 blues
    local farm = { active = 1800, kills = 50, mobs = {
        ["12"] = { n = "Ghoul", z = "Eastern Plaguelands", lv = 55, l = 19, k = 19, c = 19000, s = 0, d = { ["999"] = 19, ["50"] = 1, ["51"] = 1 }, sk = {} },
        ["13"] = { n = "Scholomance Adept", z = "Scholomance", lv = 55, l = 10, k = 10, c = 100000, s = 0, d = { ["60"] = 3 }, sk = {} },
        ["15"] = { n = "Darkmaster", z = "Scholomance", lv = 55, l = 1, k = 1, c = 10000, s = 0, d = { ["61"] = 2 }, sk = {} },
        ["98"] = { n = "Hall Guard", z = "Stratholme", lv = 55, l = 9, k = 9, c = 90000, s = 0, d = { ["61"] = 1 }, sk = {} } } }
    local opts = { farm = farm, filters = { farmDungeons = true },
        vendor = { [999] = 500, [50] = 1000000, [51] = 1000000, [60] = 200000, [61] = 1000, [14047] = 100 } }
    local rows = Pass(npcs, { [14047] = { [11] = 30, [14] = 30 } }, opts)
    local medic = rows["Scarlet Medic"]
    H.same({ medic.coins, medic.loot, medic.lootKills }, { 1000, 500, 19 }, "the ghouls' coins and greys, no dungeon corpse")
    Near(medic.luckKill, 2 * 1000000 / 19, "the two single drops are its luck")
    H.same(Keys(medic.luckParts), { "50", "51" }, "both named")
    H.same({ medic.luckParts[1].average, medic.luckParts[2].average }, { true, true }, "as your average's, not the Medic's own (FRV-741)")
    H.eq(medic.perKill, 1000 + 500 + 30, "Gold/h gets only the rest")
    -- the dungeon row: the dungeons' 20 corpses, a boss' and those of a mob Questie does not know told by the log's zone
    local student = rows["Scholomance Student"]
    H.same({ student.coins, student.lootKills, student.gph, student.luck }, { 10000, 20, nil, nil }, "dungeon corpses only, no rate")
    H.eq(student.loot, (3 * 200000 + 3 * 1000) / 20, "what dropped three times over the dungeons' mobs")
    H.same({ #student.luckParts, student.luckKill }, { 0, 0 }, "nothing rare there")
end)

H.test("farm pass: an artifact of Questie's table is left out, a rare rated drop is luck, a quest item keeps its rate (FRV-697)", function()
    local world = { [139] = Spots(20) }
    local npcs = { [1] = Npc("Scarlet Medic", nil, world), [2] = Npc("Black Slayer", nil, { [4] = Spots(20) }),
        [3] = Npc("Crimson Priest", nil, { [2017] = Spots(1) }, { rank = 1 }) }
    -- a libram rated on 22 mobs at 0.05%, on the medic at 3.85% and on the vulture at 0.5%; the gizzard on two mobs only
    local libram = { [1] = 3.85, [2] = 0.5 }
    for i = 101, 122 do libram[i] = 0.05 end
    local drops = { [18333] = libram, [8396] = { [2] = 34, [102] = 1 }, [14047] = { [1] = 30, [3] = 4 }, [12811] = { [3] = 3.9 } }
    local rows = Pass(npcs, drops, { farm = { active = 1800, kills = 50, mobs = {} }, filters = { farmDungeons = true },
        vendor = { [18333] = 400000, [8396] = 12000, [14047] = 1000, [12811] = 50000 } })
    local medic, slayer, priest = rows["Scarlet Medic"], rows["Black Slayer"], rows["Crimson Priest"]
    H.same(Keys(medic.parts), { "14047" }, "the medic: its cloth")
    H.same({ #medic.luckParts, medic.perKill }, { 0, 300 }, "the libram at 3.85% is nowhere")
    H.same({ Keys(slayer.parts), Keys(slayer.luckParts) }, { { "8396" }, { "18333" } }, "the vulture: the gizzard, the libram as luck")
    Near(slayer.perKill, 4080, "34% of the gizzard")
    Near(slayer.luckKill, 2000, "0.5% of the libram")
    Near(slayer.luck, 200000, "... at 100 kills an hour")
    H.eq(slayer.parts[1].rate, 0.34, "the gizzard at Questie's rate")
    -- a dungeon row has no pace: at an elite's 25 kills an hour 4% falls once an hour, 3.9% does not
    H.same({ Keys(priest.parts), Keys(priest.luckParts), priest.gph, priest.luck }, { { "14047" }, { "12811" }, nil, nil },
        "a dungeon's elite at an elite's pace")
end)

H.test("farm pass: a unit at the lower of its listing and its usual price, the vendor's when that is more (FRV-694)", function()
    local function Value(listed, usual, vendor)
        local rows = Pass60({ [1] = Npc("Dragonkin", nil, { [139] = Spots(20) }, { minLevel = 58, maxLevel = 58 }) }, { [15416] = { [1] = 50 } },
            { ah = { [15416] = listed }, buyers = { [15416] = 10000 }, usual = { [15416] = usual }, vendor = { [15416] = vendor or 0 } })
        return rows["Dragonkin"].parts[1].value
    end
    Near(Value(6001, 1700), 1700 * 0.95, "listed at 60s, usually 17s: 17s after the cut")
    Near(Value(1501, 1700), 1500 * 0.95, "listed under its usual price: one copper under the listing")
    Near(Value(6001, nil), 6000 * 0.95, "no usual price yet: the listing")
    Near(Value(6001, 1700, 2000), 2000, "the vendor pays more than the usual price")
    -- the node rows and the trend, read when the tooltip asks
    local _, FM = Pass({}, {}, { gather = TwoZones(), herb = 200, vendor = { [2447] = 0, [268415] = 0 }, ah = { [2447] = 6001 },
        buyers = { [2447] = 100000 }, usual = { [2447] = { 1000, 1700 } } })
    local herb = FM.farm.rows[1].parts[1]
    Near(herb.value, 1700 * 0.95, "a herb node's item by the same rule")
    H.same({ FM.FarmPartTrend(herb) }, { "rising", 1000, 1700 }, "its usual price 7 days before and now")
    H.eq(FM.FarmPartTrend({ key = "2447" }), nil, "one that sells at a vendor: no trend")
end)

H.test("farm tooltip: the Luck section only with rare drops, a trend under the material that moved (FRV-693, FRV-694)", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua",
        "trade/Places.lua", "trade/Legacy.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/",
        "trade/FarmQuestie.lua", "trade/Farm.lua", H.MARKET_TABLE })
    FM.InitializeSavedData()
    local moved = { ["248824"] = { 21900, 36900 }, ["8170"] = { 1000, 1100 }, ["50"] = { 100, 900 } }
    FM.UsualPrice = function(key, at) return moved[key] and moved[key][at <= FM.Now() - 7 * 86400 and 1 or 2] end
    local function Lines(row)
        local out = {}
        for i, line in ipairs(FM.TableUI.RowLines({ farm = true }, row)) do
            out[i] = (line.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
        end
        return out
    end
    local function Find(lines, text)
        for i, line in ipairs(lines) do if line:find(text, 1, true) then return i end end
    end
    local row = { mobName = "Hyjal Stag", minL = 56, maxL = 57, zone = "Mount Hyjal", conf = "yours", dropSource = "your kills",
        paceOwn = true, kph = 75, gph = 100000, perKill = 2000, coins = 0, items = 0, loot = 0, parts = {}, skin = 2000,
        skinSource = "your skins", skinKey = "248824", luck = 0, luckKill = 0, luckParts = {},
        skinParts = { { key = "248824", rate = 0.03, value = 30000, per = 900, ah = true }, { key = "8170", rate = 0.5, value = 900, per = 450, ah = true } } }
    local lines = Lines(row)
    local hide = Find(lines, "0.03 a skin")
    H.eq(hide ~= nil and lines[hide + 1]:find(": rising (usual 2g 19s", 1, true) ~= nil, true, "under the hide: " .. tostring(lines[hide + 1]))
    H.eq(lines[hide + 1]:find("to 3g 69s", 1, true) ~= nil and lines[hide + 1]:find("in 7 days)", 1, true) ~= nil, true, "to what it is now")
    H.eq(Find(lines, "falling"), nil, "Rugged Leather moved by a tenth: nothing")
    H.eq(select(2, table.concat(lines, "\n"):gsub("rising", "")), 1, "one material named")
    H.eq(Find(lines, "Luck"), nil, "no rare drop: no Luck section")
    -- seven rare drops: the five that add the most, then how many more
    row.luck, row.luckKill = 1500000, 20000
    for i = 1, 7 do row.luckParts[i] = { key = tostring(49 + i), rate = 1 / (35 * i), value = 800000, per = 22857 / i, ah = true } end
    lines = Lines(row)
    local at = Find(lines, "Luck (rare drops, not in Gold/h)")
    H.eq(at ~= nil and at > Find(lines, "Per hour"), true, "the last section")
    H.eq(lines[at + 1]:find("On average:", 1, true) ~= nil and lines[at + 1]:find("more per hour", 1, true) ~= nil, true, lines[at + 1])
    H.eq(lines[at + 2]:find("about 1 in 35 kills, 80g", 1, true) ~= nil, true, "the first: " .. lines[at + 2])
    H.eq(lines[at + 2]:find("your average", 1, true), nil, "the mob's own rate: no word of your average")
    H.eq(lines[at + 7], "  2 more rare drops", "the rest counted")
    row.luckParts[1].average = true
    H.eq(Lines(row)[at + 2]:find("about 1 in 35 kills (your average), 80g", 1, true) ~= nil, true, "your average's rate says so (FRV-741)")
    row.luckParts[1].average = nil
    H.eq(select(2, table.concat(lines, "\n"):gsub("rising", "")), 1, "no trend for a rare drop")
    -- a dungeon's row: per kill, after its note
    row.noRate, row.dungeon, row.luck, row.gph, row.kph = true, true, nil, nil, nil
    lines = Lines(row)
    at = Find(lines, "Luck (rare drops, not in Gold/h)")
    H.eq(at ~= nil and lines[at + 1]:find("more per kill", 1, true) ~= nil, true, "a dungeon row: per kill")
end)

---------------------------------------------------------------- special leathers (FRV-300, FRV-761) and dungeons (FRV-303)

H.test("farm skin source: a mob known for a leather has no skin of its own until 5 were counted (FRV-761)", function()
    local FM = Load()
    H.same({ FM.FarmSkinSource(0, 0, true) or "none", FM.FarmSkinSource(4, 4, true) or "none", FM.FarmSkinSource(0, 5, true),
        FM.FarmSkinSource(5, 0, true), FM.FarmSkinSource(4, 4, true, 49, true, 10) },
        { "none", "none", "your skins", "ForeverArtisan", "players" }, "nothing assumed under 5 skins of yours, but other players'")
    H.same({ FM.FarmSkinSource(1, 0, false), FM.FarmSkinSource(0, 5, false), FM.FarmSkinSource(0, 4, false) },
        { "ForeverArtisan", "your skins", nil }, "without one as before: ForeverArtisan's from the first, the farm log's from 5")
end)

H.test("farm dungeons: every spawn point in a dungeon, rank 0 or 1; a battleground, a world spawn, rares and bosses not", function()
    local FM = Load()
    local scholo = { [2057] = { { -1, -1 }, { -1, -1 } } }
    H.same({ FM.FarmDungeonMob(scholo, IsDungeon, 0) }, { true, 2057, 2 }, "an ordinary dungeon mob")
    H.same({ FM.FarmDungeonMob(scholo, IsDungeon, 1) }, { true, 2057, 2 }, "an elite")
    for _, rank in ipairs({ 2, 3, 4 }) do
        H.eq((FM.FarmDungeonMob(scholo, IsDungeon, rank)), false, "rank " .. rank)
    end
    H.eq((FM.FarmDungeonMob({ [2597] = { { -1, -1 } } }, IsDungeon, 0)), false, "Alterac Valley: a battleground")
    H.eq((FM.FarmDungeonMob({ [2057] = { { -1, -1 } }, [28] = { { 50, 40 } } }, IsDungeon, 0)), false, "a world spawn too")
    H.eq((FM.FarmDungeonMob(nil, IsDungeon, 0)), false, "no spawns")
    H.same({ FM.FarmDungeonMob({ [2057] = { { -1, -1 } }, [2017] = { { -1, -1 }, { -1, -1 } } }, IsDungeon, nil) },
        { true, 2017, 2 }, "two dungeons: the one with the most spawn points")
end)

H.test("farm order by Gold/h: the rows with a rate first by Gold/h, the dungeon rows after them by Per kill", function()
    local FM = Load()
    local rows = { { id = "a", gph = 100, perKill = 9000 }, { id = "b", perKill = 500 }, { id = "c", gph = 300, perKill = 10 },
        { id = "d", perKill = 900 } }
    table.sort(rows, FM.FarmGphBefore)
    local order = {}
    for i, row in ipairs(rows) do order[i] = row.id end
    H.same(order, { "c", "a", "d", "b" }, "c, a by Gold/h; then d, b by Per kill")
end)

H.test("farm pass: a Devilsaur without skins is worth its drops, the leather named for a skinner, never assumed (FRV-761)", function()
    local world = {}
    for i = 1, 20 do world[i] = { i, i } end
    world = { [490] = world } -- Un'Goro Crater, 20 spawn points
    local npcs = { [6498] = Npc("Devilsaur", nil, world, { minLevel = 50, maxLevel = 51, rank = 1 }),
        [6499] = Npc("Ironhide Devilsaur", nil, world, { minLevel = 52, maxLevel = 53, rank = 1 }) }
    local drops = { [12808] = { [6498] = 60 } } -- of the Devilsaur alone
    local function Rows(extra)
        local opts = { vendor = { [15417] = 0, [12808] = 400 }, ah = { [15417] = 50000 }, buyers = { [15417] = 1000 },
            filters = { farmElites = true } }
        for k, v in pairs(extra or {}) do opts[k] = v end
        return Pass60(npcs, drops, opts)
    end
    local rows = Rows()
    local dino = rows["Devilsaur"]
    H.same({ dino.skinSource, dino.skin, dino.perKill, dino.conf, dino.elite }, { nil, 0, 240, "estimate", true }, "its drops alone")
    H.eq(dino.skinLeft.key, "15417", "Devilsaur Leather is named")
    Near(dino.skinLeft.value, 49999 * 0.95, "with its price: 1c under the AH's, after the cut")
    H.eq(rows["Ironhide Devilsaur"], nil, "nothing known of the Ironhide Devilsaur: no row")
    H.eq(Rows({ filters = {} })["Devilsaur"], nil, "an elite: not without the checkbox")
    H.eq(Rows({ skill = 0 })["Devilsaur"].skinLeft, nil, "no skinning: no leather named")
    H.eq(Rows({ skill = 250 })["Devilsaur"].skinLeft, nil, "nor with a skill too low for level 51 (255)")
end)

H.test("farm pass: Mount Hyjal's beasts count Fel Leather only from your 5 skins of the mob (FRV-761)", function()
    local world = {}
    for i = 1, 20 do world[i] = { i, i } end
    world = { [616] = world } -- Mount Hyjal
    local npcs = { [99001] = Npc("Hyjal Bear", nil, world, { minLevel = 58, maxLevel = 60 }),
        [99002] = Npc("Hyjal Stag", nil, world, { minLevel = 58, maxLevel = 60 }) }
    local opts = { vendor = { [248825] = 10000, [248824] = 50000, [12808] = 400 }, npcDrops = { [248825] = { 99001, 99002 } } }
    local drops = { [12808] = { [99001] = 50, [99002] = 50 } }
    local rows = Pass60(npcs, drops, opts)
    for _, name in ipairs({ "Hyjal Bear", "Hyjal Stag" }) do
        local row = rows[name]
        H.same({ row.skinSource, row.skin, row.perKill, row.skinLeft }, { nil, 0, 200, { key = "248825", value = 10000 } },
            name .. ": its drops, Fel Leather named")
    end
    -- 5 skins of your own: they count
    local farm = { active = 1800, kills = 50, skinRepair = 1, mobs = {
        ["99001"] = { n = "Hyjal Bear", lv = 59, l = 5, k = 5, c = 0, s = 5, d = {}, sk = { ["248825"] = 10 } } } }
    opts.farm = farm
    rows = Pass60(npcs, drops, opts)
    H.same({ rows["Hyjal Bear"].skinSource, rows["Hyjal Bear"].skin, rows["Hyjal Bear"].skinLeft }, { "your skins", 20000, nil },
        "two Fel Leather a skin, yours")
    H.same({ rows["Hyjal Stag"].skinSource, rows["Hyjal Stag"].skinLeft.key }, { nil, "248825" }, "not of the stag you never skinned")
    farm.mobs["99001"].s = 4
    rows = Pass60(npcs, drops, opts)
    H.same({ rows["Hyjal Bear"].skinSource, rows["Hyjal Bear"].skinLeft.key }, { nil, "248825" }, "4 skins of yours: not yet")
end)

H.test("farm pass: an area of fel beasts takes the skin of its level and names Fel Leather; 50 skins of the kind count it (FRV-761)", function()
    local function Field(x)
        local list = {}
        for i = 0, 9 do list[i + 1] = { x + i % 5, 40 + math.floor(i / 5) } end
        return { [616] = list }
    end
    local at = { minLevel = 58, maxLevel = 60 }
    local npcs = { [99001] = Npc("Hyjal Bear", nil, Field(20), at), [99002] = Npc("Hyjal Stag", nil, Field(21), at) }
    local drops = { [12808] = { [99001] = 50, [99002] = 50 } }
    local function Area(id, mob)
        local _, FM = Pass60(npcs, drops, { sizes = { [616] = { 1452, 2000, 2000 } }, npcDrops = { [248825] = { 99001, 99002 } },
            vendor = { [248825] = 10000, [8170] = 1000, [12808] = 400 }, farm = { skinRepair = 1, mobs = { [id] = mob } } })
        local row = FM.farm.rows[1]
        local names = {}
        for i, m in ipairs(row.mobs) do names[i] = m.name end
        table.sort(names)
        local byName = {}
        for _, m in ipairs(row.mobs) do byName[m.name] = m.row end
        return row, byName, names
    end
    local function Mob(n, s, sk) return { n = n, lv = 59, l = 0, k = 0, c = 0, s = s, d = {}, sk = sk } end
    local row, mobs, names = Area("1", Mob("Old Bear", 30, { ["8170"] = 30 }))
    H.same({ row.area, names }, { true, { "Hyjal Bear", "Hyjal Stag" } }, "one area of both")
    for _, name in ipairs(names) do
        H.same({ mobs[name].skinSource, mobs[name].skin, mobs[name].skinLeft }, { "its level", 1000, { key = "248825", value = 10000 } },
            name .. ": a Rugged Leather, as any beast of its level")
    end
    -- the tooltip's note: once per leather with its mobs
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua",
        "trade/Places.lua", "trade/Legacy.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/",
        "trade/FarmQuestie.lua", "trade/Farm.lua", "trade/FarmAreas.lua", H.MARKET_TABLE })
    FM.InitializeSavedData()
    local function Notes(r)
        local notes = {}
        for _, line in ipairs(FM.TableUI.RowLines({ farm = true }, r)) do
            local text = line.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            if text:find("not counted", 1, true) then notes[#notes + 1] = text end
        end
        return notes
    end
    local notes = Notes(row)
    H.eq(#notes, 1, "one line")
    H.eq(notes[1]:find("each) of Hyjal Bear, Hyjal Stag is not counted until you have skinned 5 of a mob", 1, true) ~= nil
        or notes[1]:find("each) of Hyjal Stag, Hyjal Bear is not counted until you have skinned 5 of a mob", 1, true) ~= nil, true, notes[1])
    -- an elite with a Route row says it there; more than 3 mobs are counted, not named
    for _, m in ipairs(row.mobs) do m.row.route = true end
    H.eq(#Notes(row), 0, "not of a mob with a Route row")
    local left = { key = "248825", value = 10000 }
    for i, m in ipairs(row.mobs) do m.row.route = nil; m.name = "Mob " .. i end
    for i = 3, 5 do row.mobs[i] = { name = "Mob " .. i, share = 0, row = { perKill = 5, skinLeft = left } } end
    H.eq(Notes(row)[1]:find("of Mob 1, Mob 2, Mob 3 and 2 more is not counted", 1, true) ~= nil, true, "3 names and how many more")
    -- 50 skins of the kind
    row = Area("99001", Mob("Hyjal Bear", 50, { ["248825"] = 25, ["8170"] = 25 }))
    for _, m in ipairs(row.mobs) do
        H.same({ m.row.skinSource, m.row.skin, m.row.skinLeft }, { "its kind", 5500, nil }, m.name .. ": half a Fel and half a Rugged Leather")
    end
end)

H.test("farm pass: a beast never killed is valued without humanoids' loot, its skin by its kind's measured shares (FRV-664)", function()
    local world = {}
    for i = 1, 20 do world[i] = { i, i } end
    world = { [616] = world }
    local levels = { minLevel = 58, maxLevel = 60 }
    local npcs = { [99001] = Npc("Hyjal Bear", nil, world, levels), [99002] = Npc("Hyjal Stag", nil, world, levels),
        [99003] = Npc("Ashen Acolyte", nil, world, levels), [99004] = Npc("Fleshflay Ravener", nil, world, levels) }
    -- the bear: 60 corpses, 60 skins (a Fel Leather every second one, 3 Fel Hides, else Rugged Leather), a fang now and
    -- then; the acolyte: 30 corpses with coins and a green each
    local function Farm(skins)
        return { active = 1800, kills = 50, skinRepair = 1, mobs = {
            ["99001"] = { n = "Hyjal Bear", lv = 59, l = 60, k = 60, c = 0, s = skins, d = { ["777"] = 30 },
                sk = { ["248825"] = skins / 2, ["8170"] = skins / 2 - 3, ["248824"] = 3 } },
            ["99003"] = { n = "Ashen Acolyte", lv = 59, l = 30, k = 30, c = 30000, s = 0, d = { ["10101"] = 30 }, sk = {} } } }
    end
    local opts = { vendor = { [248825] = 10000, [248824] = 50000, [8170] = 1000, [777] = 200, [10101] = 40000 },
        npcDrops = { [248825] = { 99001, 99002 } }, farm = Farm(60) }
    local drops = { [14047] = { [99004] = 30 } } -- Runecloth: the ravener is a humanoid
    local rows = Pass60(npcs, drops, opts)
    local stag = rows["Hyjal Stag"]
    H.eq(stag ~= nil, true, "a row for the stag you never killed")
    H.same({ stag.lootKind, stag.coins, stag.coinsSource, stag.lootKills, stag.conf }, { "beast", 0, nil, 60, "estimate" },
        "the beasts' average, no coins, a guess")
    Near(stag.loot, 100, "half a fang a kill, no green")
    H.same({ stag.skinSource, stag.skinN, stag.skinMobs, stag.skinLeather }, { "its kind", 60, 1, "248825" },
        "the skins of its kind")
    Near(stag.skin, 0.5 * 10000 + 0.05 * 50000 + 0.45 * 1000, "by the measured shares")
    H.eq(rows["Hyjal Bear"].skinSource, "its kind", "the bear's own 60 skins are in it")
    local ravener = rows["Fleshflay Ravener"]
    H.same({ ravener.lootKind, ravener.coins, ravener.loot }, { "coins", 1000, 40000 }, "a humanoid keeps coins and gear, of humanoids")
    H.same({ rows["Ashen Acolyte"].coins, rows["Ashen Acolyte"].dropSource }, { 1000, "your kills" }, "your own kills as before")
    -- 48 skins of the kind: nothing is assumed for the stag (FRV-761)
    opts.farm = Farm(48)
    rows = Pass60(npcs, drops, opts)
    H.same({ rows["Hyjal Stag"].skinSource or "none", rows["Hyjal Bear"].skinSource }, { "none", "your skins" }, "under 50")
    H.same({ rows["Hyjal Stag"].skin, rows["Hyjal Stag"].skinLeft.key }, { 0, "248825" }, "the leather is named")
    -- no corpse of a beast: no other loot rather than the humanoids'
    opts.farm = Farm(48)
    opts.farm.mobs["99001"] = nil
    drops[12808] = { [99002] = 50 }
    stag = Pass60(npcs, drops, opts)["Hyjal Stag"]
    H.same({ stag.loot, stag.lootKills, stag.conf }, { 0, nil, "estimate" }, "no average of beasts: only its drop")
end)

H.test("farm pass: a beast nobody skins is told by its drop or its ID, a mob nothing tells about keeps the average of all (FRV-664)", function()
    local world = {}
    for i = 1, 20 do world[i] = { i, i } end
    world = { [16] = world }
    local levels = { minLevel = 58, maxLevel = 60 }
    local npcs = { [1] = Npc("Timberweb Recluse", nil, world, levels), [2] = Npc("Sky Shadow", nil, world, levels),
        [3] = Npc("Strange Wisp", nil, world, levels), [4] = Npc("Chimaerok", nil, world, levels),
        [8600] = Npc("Plaguebat", nil, world, levels), [221312] = Npc("Dreadfeather Hippogryph", nil, world, levels) }
    local farm = { active = 1800, kills = 50, skinRepair = 1, mobs = {
        ["8"] = { n = "Acolyte", lv = 59, l = 30, k = 30, c = 30000, s = 0, d = { ["10101"] = 30 }, sk = {} },
        -- 10 corpses with loot, 22 skinned: 22 kills
        ["4"] = { n = "Chimaerok", lv = 59, l = 10, k = 9, c = 0, s = 22, d = { ["777"] = 11 }, sk = { ["8170"] = 22 } } } }
    local rows = Pass60(npcs, { [14227] = { [1] = 12 }, [3404] = { [2] = 40 }, [7068] = { [3] = 20 },
        [11404] = { [8600] = 18 }, [4589] = { [221312] = 14 } }, { farm = farm,
        vendor = { [14227] = 20000, [3404] = 10000, [7068] = 10000, [777] = 200, [10101] = 40000, [8170] = 1000,
            [11404] = 10000, [4589] = 10000 } })
    for _, name in ipairs({ "Timberweb Recluse", "Sky Shadow", "Plaguebat", "Dreadfeather Hippogryph" }) do
        local r = rows[name]
        H.same({ r.lootKind, r.coins, r.coinsSource, r.lootKills, r.loot }, { "beast", 0, nil, 22, 100 },
            name .. ": the beasts' 22 corpses, no coins and no gear")
    end
    local wisp = rows["Strange Wisp"]
    H.same({ wisp.lootKind, wisp.lootKills, wisp.coinsSource }, { nil, 52, "your average" }, "nothing tells: every corpse")
    H.same({ rows["Chimaerok"].kills, rows["Chimaerok"].dropSource, rows["Chimaerok"].items }, { 22, "your kills", 100 },
        "22 skins are 22 kills: its drops are its own")
end)

H.test("farm pass: the Dungeons checkbox lists dungeon mobs at 60 with a value per kill and no rate, below the rated rows (FRV-303)", function()
    local world = {}
    for i = 1, 20 do world[i] = { i, i } end
    world = { [618] = world }
    local npcs = {
        [10469] = Npc("Scholomance Necromancer", nil, { [2057] = { { -1, -1 }, { -1, -1 } } }, { minLevel = 59, maxLevel = 60, rank = 1 }),
        [10423] = Npc("Crimson Priest", nil, { [2017] = { { -1, -1 } } }, { minLevel = 59, maxLevel = 60, rank = 1 }),
        [10508] = Npc("Ras Frostwhisper", nil, { [2057] = { { -1, -1 } } }, { minLevel = 62, maxLevel = 62, rank = 3 }),
        [10393] = Npc("Skul", nil, { [2017] = { { -1, -1 } } }, { minLevel = 58, maxLevel = 58, rank = 2 }),
        [11946] = Npc("Alterac Trooper", nil, { [2597] = { { -1, -1 } } }, { minLevel = 60, maxLevel = 60 }),
        [10470] = Npc("Scholomance Neophyte", nil, { [2057] = { { -1, -1 } } }, { minLevel = 40, maxLevel = 41 }),
        [7440] = Npc("Winterfall Den Watcher", nil, world, { minLevel = 56, maxLevel = 57 }),
    }
    local drops = { [20520] = { [10469] = 30, [10508] = 30, [10393] = 30, [11946] = 30, [10470] = 30 }, -- Dark Rune
        [12811] = { [10423] = 8 }, -- Righteous Orb
        [12808] = { [7440] = 10 } }
    local rows = Pass60(npcs, drops)
    H.eq(rows["Scholomance Necromancer"], nil, "without the checkbox: none")
    local FM
    rows, FM = Pass60(npcs, drops, { filters = { farmDungeons = true }, sizes = { [618] = { 1452, 1000, 1000 } } })
    local necro, priest = rows["Scholomance Necromancer"], rows["Crimson Priest"]
    H.eq(necro ~= nil and priest ~= nil, true, "the Necromancer and the Crimson Priest")
    H.same({ necro.zone, necro.zoneId, necro.dungeon, necro.noRate, necro.elite, necro.x }, { "Scholomance", 2057, true, true, true, nil },
        "the dungeon as its zone, no spot of its own map")
    H.same({ necro.gph, necro.kph, necro.paperGph }, { nil, nil, nil }, "no rate")
    H.eq(necro.perKill, 3000, "30% of a 1g Dark Rune a kill")
    H.same({ necro.conf, priest.zone, priest.perKill }, { "estimate", "Stratholme", 800 }, "a guess; Stratholme's Righteous Orb")
    H.eq(rows["Ras Frostwhisper"], nil, "a boss: never")
    H.eq(rows["Skul"], nil, "a rare: never")
    H.eq(rows["Alterac Trooper"], nil, "a battleground: never")
    H.eq(rows["Scholomance Neophyte"], nil, "out of the level range")
    H.eq(rows["Winterfall Den Watcher"].gph ~= nil, true, "the world's row keeps its rate")
    local order = {}
    for i, row in ipairs(FM.farm.rows) do order[i] = row.mobName end
    H.same(order, { "north-west, Winterfall Den Watcher", "Scholomance Necromancer", "Crimson Priest" }, "the rated area first, then by Per kill")
    H.eq(FM.farm.dungeons, true, "the pass knows its filter")
end)

H.test("farm pass: Questie's map makes the areas; friendly elites are no danger, quest givers no mobs (FRV-700)", function()
    local function Around(x, n)
        local list = {}
        for i = 0, n - 1 do list[i + 1] = { x + i % 5, 50 + math.floor(i / 5) } end
        return { [616] = list }
    end
    local level = { minLevel = 57, maxLevel = 58 }
    local function With(extra)
        for k, v in pairs(level) do if extra[k] == nil then extra[k] = v end end
        return extra
    end
    local npcs = {
        [230001] = Npc("Fel Beast", nil, Around(10, 20), With({})), [230002] = Npc("Fel Beast of the West", nil, Around(50, 20), With({})),
        [230003] = Npc("Cenarion Elite", "AH", Around(10, 10), With({ rank = 1 })),
        [230004] = Npc("Blackthorne Courier", nil, Around(50, 5), With({ rank = 1 })),
        [230005] = Npc("Quest Giver", nil, Around(80, 20), With({ questStarts = { 1 } })), -- his faction is missing in Questie
        [230006] = Npc("Cenarion Guard", "AH", Around(80, 20), With({})) }
    local drops = { [12808] = { [230001] = 40, [230002] = 40 } }
    local opts = { sizes = { [616] = { 1234, 2000, 2000 } } }
    local _, FM = Pass60(npcs, drops, opts)
    local seen = {}
    for i, row in ipairs(FM.farm.rows) do
        seen[i] = string.format("%s: %s%s", row.mainMob, row.place, row.danger and " (" .. table.concat(row.danger.names, ", ") .. ", level "
            .. row.danger.minL .. ")" or "")
    end
    H.same(seen, { "Fel Beast: west", "Fel Beast of the West: centre (Blackthorne Courier, level 57)" }, "two areas, the one with the elites last")
    H.same({ FM.farm.rows[1].uiMap, FM.farm.rows[1].zoneId, FM.farm.rows[1].conf }, { 1234, 616, "estimate" }, "where, and whose numbers")
    _, FM = Pass60(npcs, drops, { sizes = { [616] = { 1234, 0, 0 } } })
    H.eq(#FM.farm.rows, 0, "a zone without a map size: no area and no error")
end)

H.test("farm pass: one made while Questie still reads its data runs again once it is done (FRV-701)", function()
    local list = {}
    for i = 1, 10 do list[i] = { 10 + i / 10, 50 } end
    local npcs, later = {}, Npc("Fel Beast", nil, { [616] = list })
    local _, FM = Pass(npcs, { [12808] = { [230001] = 40 } }, { sizes = { [616] = { 1234, 2000, 2000 } } })
    H.same({ #FM.farm.rows, FM.farm.early }, { 0, true }, "a list of no mobs is not read yet")
    local env = getfenv(FM.EnsureFarm)
    FM.EnsureFarm()
    env.FlushTimers()
    H.eq(#FM.farm.rows, 0, "not ready: no new pass")
    npcs[230001] = later
    FM.EnsureFarm()
    env.FlushTimers()
    H.same({ #FM.farm.rows, FM.farm.early }, { 1, false }, "ready: the areas, with Auto-refresh off too")
end)

H.test("farm pass: Questie's drop table comes after its mobs: a pass between the two is no last word either (FRV-701)", function()
    local function Around(x)
        local list = {}
        for i = 1, 10 do list[i] = { x + i / 10, 50 } end
        return { [616] = list }
    end
    -- a quest giver's mob counts only because Questie rates a drop for it
    local npcs = { [230001] = Npc("Fel Beast", nil, Around(10)), [230002] = Npc("Named Fel Beast", nil, Around(60), { questStarts = { 1 } }) }
    local drops = { [12808] = { [230001] = 40, [230002] = 50 } }
    local _, FM = Pass(npcs, nil, { sizes = { [616] = { 1234, 2000, 2000 } } })
    local env = getfenv(FM.EnsureFarm)
    H.same({ #FM.farm.rows, FM.farm.early }, { 0, true }, "the mobs without their drops")
    env.QuestieLoader:ImportModule("DropDB").tableWowhead = drops
    FM.EnsureFarm()
    env.FlushTimers()
    H.same({ #FM.farm.rows, FM.farm.rows[1] and FM.farm.rows[1].mainMob, FM.farm.early }, { 2, "Named Fel Beast", false },
        "with them both areas: the mobs read before were not kept")
    -- a Questie that is ready without a drop table stays without one
    _, FM = Pass(npcs, nil, { sizes = { [616] = { 1234, 2000, 2000 } }, ready = true })
    H.eq(FM.farm.early, false, "ready by its own word: nothing to wait for")
end)

H.test("farm pass: a Questie whose data cannot be read is said so, at once when it calls itself ready, else after 2 minutes (FRV-908)", function()
    local npcs, sizes = {}, { [616] = { 1234, 2000, 2000 } }
    local _, FM = Pass(npcs, {}, { sizes = sizes })
    local env = getfenv(FM.EnsureFarm)
    local from = env.GetTime()
    local now = from
    env.GetTime = function() return now end
    H.eq(FM.farm.early, true, "waited for")
    now = from + 100
    H.eq(FM.QuestieUnread(), false, "100 seconds: it may still come")
    now = from + 121
    H.eq(FM.QuestieUnread(), true, "2 minutes")
    npcs[230001] = Npc("Fel Beast", nil, {})
    H.eq(FM.QuestieUnread(), false, "it came after all")
    _, FM = Pass({}, {}, { sizes = sizes, ready = true })
    H.same({ FM.farm.early, FM.QuestieUnread() }, { true, true }, "ready by its own word without a mob: another shape of data")
    _, FM = Pass({ [230001] = Npc("Fel Beast", nil, {}) }, {}, { sizes = sizes })
    H.same({ FM.farm.early, FM.QuestieUnread() }, { false, false }, "read: nothing to say")
end)

H.test("farm table: sorted by Gold/h either way the dungeon rows stay last, the most per kill first (FRV-303)", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua",
        "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/FarmAreas.lua",
        H.MARKET_TABLE })
    FM.InitializeSavedData()
    FM.farm = { rows = {
        { key = "1", mobName = "Rated Low", gph = 100, kph = 60, perKill = 9000 },
        { key = "2", mobName = "Acolyte", noRate = true, dungeon = true, perKill = 500 },
        { key = "3", mobName = "Rated High", gph = 300, kph = 60, perKill = 10 },
        { key = "4", mobName = "Zealot", noRate = true, dungeon = true, perKill = 900 },
    } }
    local function Order()
        local names = {}
        for i, row in ipairs(FM.TableRowsOf("farm", "")) do names[i] = row.mobName end
        return table.concat(names, ", ")
    end
    H.eq(FM.TableSortOf("farm").list[1].desc, true, "Gold/h, the most first, by default")
    H.eq(Order(), "Rated High, Rated Low, Zealot, Acolyte", "the rated rows by Gold/h, then the dungeon rows by Per kill, not by name")
    FM.TableSortOf("farm").list[1].desc = false
    H.eq(Order(), "Rated Low, Rated High, Zealot, Acolyte", "the least first: the dungeon rows still last")
    -- Min. Craft profit and Min. Flip profit (FRV-559) are Craft's and Flip's: never Farm's
    local s = FM.GetSettings()
    s.tableMinCraftAmountOn, s.tableMinCraftAmount, s.tableMinFlipAmountOn, s.tableMinFlipAmount = true, 99999, true, 99999
    s.tableMinCraftPct, s.tableMinFlipPct = 999, 999
    H.eq(Order(), "Rated Low, Rated High, Zealot, Acolyte", "Farm's rows whatever the minimums")
end)

---------------------------------------------------------------- routes (FRV-703) and dungeon runs (FRV-704)

-- Un'Goro, 2000 x 2000 yards: a field of 20 Ravasaurs with one of the Devilsaur's 3 points in it, a camp of 10 elites
local UNGORO = { sizes = { [490] = { 1449, 2000, 2000 } } }
local function Crater()
    local function Group(n, x, y)
        local list = {}
        for i = 0, n - 1 do list[i + 1] = { x + i % 5, y + math.floor(i / 5) } end
        return list
    end
    return { [6505] = Npc("Ravasaur", nil, { [490] = Group(20, 20, 20) }, { minLevel = 48, maxLevel = 49 }),
        [6498] = Npc("Devilsaur", nil, { [490] = { { 21, 21 }, { 50, 50 }, { 80, 30 }, { -1, -1 } } }, { minLevel = 54, maxLevel = 55, rank = 1 }),
        [6560] = Npc("Stone Guardian", nil, { [490] = Group(10, 20, 80) }, { minLevel = 55, maxLevel = 56, rank = 1 }) }
end

-- The rows as "name: kind", the best first
local function Kinds(FM)
    local out = {}
    for i, row in ipairs(FM.farm.rows) do
        out[i] = (row.mainMob or row.mobName) .. ": " .. (row.area and "area" or row.route and "route" or row.run and "run" or "mob")
    end
    return out
end

H.test("farm pass: an elite that stands nowhere in numbers is a route row, never an area's mob (FRV-703)", function()
    local drops = { [12808] = { [6505] = 10, [6498] = 60, [6560] = 20 } }
    local function Opts(extra)
        local opts = { sizes = UNGORO.sizes, filters = { farmElites = true }, vendor = { [15417] = 20000, [8170] = 500 } }
        for k, v in pairs(extra or {}) do opts[k] = v end
        return opts
    end
    local rows, FM = Pass60(Crater(), drops, Opts())
    H.same(Kinds(FM), { "Devilsaur: route", "Ravasaur: area", "Stone Guardian: area" }, "a route, the ravasaurs' area, the camp")
    local dino = FM.farm.rows[1]
    H.same({ dino.zoneId, dino.spawns, dino.uiMap, #dino.centres, dino.elite }, { 490, 3, 1449, 3, true }, "its 3 points in the zone")
    H.same({ dino.kph, dino.routeCapped, dino.conf }, { 18, true, "estimate" }, "18 an hour, not the elites' 25")
    local mobs = {}
    for i, mob in ipairs(FM.farm.rows[2].mobs) do mobs[i] = mob.name .. (mob.killed and "" or " (not counted)") end
    H.same(mobs, { "Ravasaur", "Devilsaur (not counted)" }, "the area of the ravasaurs without it")
    H.eq(FM.farm.rows[2].danger.names[1], "Devilsaur", "which it warns of")
    -- the leather it is known for is named with its price, not counted
    H.same({ dino.skinSource, dino.skin, dino.skinLeft }, { nil, 0, { key = "15417", value = 20000 } }, "no skin")
    local _, off = Pass60(Crater(), drops, Opts({ filters = {} }))
    H.same(Kinds(off), { "Ravasaur: area" }, "Elites off: no route")
    -- your elite pace of 60 an hour, and 5 gaps of 4 minutes at one of its points
    local at = {}
    for i = 0, 5 do at[i + 1] = 1000 + i * 240 end
    local cell = FM.FarmCell(500, 500)
    local farm = { mobs = { ["6560"] = { n = "Stone Guardian", lv = 55, el = true, l = 0, k = 30, c = 0, s = 0, d = {}, sk = {} } },
        cells = { [1449] = { [cell] = { ["6498"] = { k = 6, t = 1200, at = at } }, [0] = { ["6560"] = { k = 60, t = 3600 } } } } }
    _, FM = Pass60(Crater(), drops, Opts({ farm = farm }))
    dino = FM.farm.rows[1]
    H.same({ dino.mobName, dino.kph, dino.routeKph, dino.respawnGaps }, { "Devilsaur", 45, 60, 5 }, "45 an hour by your own kills")
end)

H.test("farm pass: a route's skin is its own, other players' or the one of its level, with the leather named until then (FRV-703)", function()
    local drops = { [12808] = { [6498] = 60 } }
    local function Dino(extra)
        local opts = { sizes = UNGORO.sizes, filters = { farmElites = true }, vendor = { [15417] = 20000, [8170] = 500 } }
        for k, v in pairs(extra) do opts[k] = v end
        return Pass60(Crater(), drops, opts)["Devilsaur"]
    end
    local function Mob(n, lv, s, sk) return { n = n, lv = lv, l = 0, k = 0, c = 0, s = s, d = {}, sk = sk } end
    local atLevel = Dino({ farm = { skinRepair = 1, mobs = { ["100"] = Mob("Old Bear", 55, 30, { ["8170"] = 30 }) } } })
    H.same({ atLevel.skinSource, atLevel.skin, atLevel.skinLeft.key }, { "its level", 500, "15417" }, "Rugged Leather as any beast of its level")
    local own = Dino({ farm = { skinRepair = 1, mobs = { ["6498"] = Mob("Devilsaur", 54, 10, { ["15417"] = 7 }) } } })
    H.same({ own.skinSource, own.skin, own.skinLeft }, { "your skins", 14000, nil }, "7 leathers of your 10 skins")
end)

H.test("farm pass: your runs of a dungeon are a row above its mobs with the Dungeons checkbox (FRV-704)", function()
    local npcs = { [10400] = Npc("Thuzadin Acolyte", nil, { [2017] = { { -1, -1 } } }, { minLevel = 58, maxLevel = 59, rank = 1 }) }
    local drops = { [12808] = { [10400] = 40 } }
    local runs = { Tester = { done = {
        [329] = { n = "Stratholme", l = { { t = 1000, s = 720, c = 10000, d = { ["14047"] = 20 } }, { t = 5000, s = 840, c = 30000, d = {} } } },
        [289] = { n = "Scholomance", l = { { t = 9000, s = 720, c = 10000, d = {} } } } } },
        Alt = { done = { [230] = { n = "Blackrock Depths", l = { { t = 1, s = 600, c = 1, d = {} }, { t = 2, s = 600, c = 1, d = {} } } } } } }
    local opts = { runs = runs, vendor = { [14047] = 500 }, filters = { farmDungeons = true }, sizes = {} }
    local _, FM, env = Pass60(npcs, drops, opts)
    H.same(Kinds(FM), { "your 2 runs: run", "Thuzadin Acolyte: mob" }, "Stratholme's two; one run and another character's are none")
    local row = FM.farm.rows[1]
    H.same({ row.zone, row.perKill, row.conf, FM.FarmMeasured(row) }, { "Stratholme", 25000, "yours", true }, "half of 2g and 3g")
    Near(row.kph, 3600 / (780 + 60), "13 minutes and one to reset: 4.3 runs an hour")
    Near(row.gph, 25000 * 3600 / 840, "an hour of it")
    opts.filters = {}
    local _, off = Pass60(npcs, drops, opts)
    H.same(Kinds(off), {}, "not without the checkbox")
    -- a click: the entrance where Questie knows it, else the name
    local said = {}
    FM.Print = function(text) said[#said + 1] = text end
    FM.FarmWaypoint(row)
    H.same(said, { "Stratholme (dungeon)" }, "no entrance known")
    env.QuestieLoader.ImportModule(nil, "ZoneDB").GetDungeonLocation = function(_, id) return id == 2017 and { { 139, 31, 15.5 } } or nil end
    FM.FarmWaypoint(row)
    H.eq(said[2]:find("Stratholme (dungeon), its entrance in ", 1, true), 1, "its entrance: " .. said[2])
end)

H.test("farm pass: your runs' items the client has not loaded are waited for, 8 seconds at most (FRV-704)", function()
    local function Runs(unloaded, filters)
        local list = { { t = 1000, s = 720, c = 0, d = { ["2555"] = 10, ["4306"] = 4 } }, { t = 5000, s = 720, c = 0, d = { ["2555"] = 10, ["4306"] = 4 } } }
        -- one mob, so Questie has read its data and the pass waits for the items alone
        local _, FM, env = Pass60({ [1] = Npc("Guard", nil, {}) }, { [4306] = { [99] = 1 } }, { runs = { Tester = { done = { [329] = { n = "Stratholme", l = list } } } },
            vendor = { [2555] = 14, [4306] = 100 }, filters = filters or { farmDungeons = true }, sizes = {}, unloaded = unloaded })
        table.sort(env.requested)
        return FM.farm.rows[1] and FM.farm.rows[1].perKill, env.requested, env.seconds, FM.farm.busy
    end
    H.same({ Runs({}) }, { 540, {}, 0, false }, "all loaded: no request")
    -- 4306 is also rated by Questie, so the pass has asked for its price before
    local gold, requested, seconds = Runs({ [2555] = true, [4306] = true })
    H.same({ gold, requested, seconds < 1 }, { 540, { 2555, 4306 }, true }, "a grey item and a cloth, each asked for once")
    gold, requested, seconds = Runs({ [2555] = "never" })
    H.same({ gold, requested, seconds >= 8 and seconds < 9 }, { 400, { 2555 }, true }, "without an answer it counts nothing")
    H.same({ Runs({ [2555] = true }, {}) }, { nil, {}, 0, false }, "Dungeons off: nothing is asked for")
end)

H.test("farm pass: a new run computes the pass again only while Dungeons lists them (FRV-704)", function()
    local opts = { runs = {}, filters = { farmDungeons = true }, sizes = {} }
    local _, FM = Pass60({}, {}, opts)
    H.AutoRefresh(FM, false)
    H.eq(FM.FarmWaits(), nil, "nothing new")
    FM.runsBooked = 1
    H.eq(FM.FarmWaits(), "a new dungeon run logged", "the tab says it waits")
    opts.filters = {}
    _, FM = Pass60({}, {}, opts)
    H.AutoRefresh(FM, false)
    FM.runsBooked = 1
    H.eq(FM.FarmWaits(), nil, "Dungeons off: no row of it")
end)

H.test("farm tooltip: a route's points, its limit and whose respawn; your runs (FRV-703, FRV-704)", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/RunLog.lua",
        "trade/Places.lua", "trade/Legacy.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/",
        "trade/FarmPlayers.lua", "trade/FarmAreas.lua", "trade/FarmRoutes.lua", "trade/FarmQuestie.lua", "trade/Farm.lua", H.MARKET_TABLE })
    FM.InitializeSavedData()
    local function Text(row)
        local out = {}
        for i, line in ipairs(FM.TableUI.RowLines({ farm = true }, row)) do
            out[i] = (line.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
        end
        return table.concat(out, "\n")
    end
    local function Has(text, part, what) H.eq(text:find(part, 1, true) ~= nil, true, what .. ": " .. text) end
    local function Cells(row)
        local out = {}
        for _, tab in ipairs(FM.TableUI.TABS) do
            for i, col in ipairs(tab.id == "farm" and tab.columns or {}) do out[i] = col.text(row):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
        end
        return out
    end
    local dino = { route = true, mobName = "Devilsaur", npc = 6498, minL = 54, maxL = 55, elite = true, zone = "Un'Goro Crater", x = 50, y = 50,
        spawns = 3, centres = { {}, {}, {} }, conf = "estimate", dropSource = "Questie", paceOwn = false, kph = 18, routeKph = 25, routeMax = 18,
        routeCapped = true, respawn = 600, perKill = 1000, gph = 18000, coins = 0, items = 1000, loot = 0, skin = 0, parts = {}, luck = 0,
        luckKill = 0, luckParts = {}, skinLeft = { key = "15417", value = 7800 }, kills = 0, key = "0" }
    local text = Text(dino)
    Has(text, "A route: 3 spawn points in the zone, shared by everyone on the realm. At most 18 kills an hour.", "the ticket's line")
    Has(text, "a respawn of 10 minutes, until you killed it 6 times at one of its points", "why it is an estimate")
    Has(text, "(25), limited by its spawn points, each back after 10 minutes (assumed)", "the limit")
    Has(text, "(78s", "the leather's price")
    Has(text, "each) is not counted until you have skinned 5 of them", "and that it does not count")
    local cells = Cells(dino)
    H.same({ cells[1], cells[2], cells[5], cells[8] }, { "Route  Un'Goro Crater", "Devilsaur", "18", "3 points" }, "its columns")
    dino.respawn, dino.respawnGaps, dino.kph = 270, 5, 25
    Has(Text(dino), "each back after 4.5 minutes (5 of your waits at one of them)", "measured")
    H.eq(Text(dino):find("a respawn of", 1, true), nil, "no reason for a guess any more")
    dino.spawns = 1
    H.eq(Cells(dino)[8], "1 point", "one")
    local list = {}
    for i = 1, 10 do list[i] = { t = i * 86400, s = 600 + i * 60, c = i * 1000, d = { ["50"] = i } } end
    local run = FM.RunRows({ done = { [329] = { n = "Stratholme", l = list } } }, function() return 100 end)[1]
    text = Text(run)
    Has(text, "10 runs of this character alone", "how many")
    Has(text, "Coins:  55s", "the median run's coins")
    Has(text, "5.5 x 1s", "its items")
    Has(text, "20 minutes  1g 10s", "the newest run")
    Has(text, "2 more runs before", "the older ones counted")
    Has(text, "Runs per hour:  3.6  16 minutes a run (the median) and one to reset, 5 entries an hour at most", "the pace")
    H.eq(text:find("Luck", 1, true), nil, "nothing above the median on average")
    cells = Cells(run)
    H.same({ cells[1], cells[2], cells[3], cells[5], cells[8], cells[9] }, { "Stratholme", "your 10 runs", "", "3.6", "", "Yours" }, "its columns")
end)

---------------------------------------------------------------- herb nodes (FRV-525)

-- Herb nodes: one row per node and zone from 20+ of your gathers (the gather log, every character of the realm), for a
-- character whose Herbalism reaches the lowest skill it was gathered at; the units per gather of each item at their
-- value with the market's depth, an item fewer than 1 in 10 of the node's gathers gave (all zones together) at its rate
-- over every zone; nodes per hour from the zone's active time (gaps up to 5 minutes); the Nodes checkbox (on by
-- default); the lines the seed log marked a plant's result skipped

-- A gather log line of Herbalism (scan/GatherLog.lua's format): t, node, map, skill, items, flag, char
local function GatherLine(t, node, map, skill, items, flag, char)
    return string.format("%d,182,%s,,%d,436,709,%s,%d,%s,%s", t, node, map, char or "Tester", skill, items, flag or "")
end

-- n gathers of a node, gap seconds apart from t0: the items of gather i by items(i)
local function Gathers(list, n, t0, gap, node, map, skill, items, char, flag)
    for i = 1, n do list[#list + 1] = GatherLine(t0 + (i - 1) * gap, node, map, skill, items(i), flag and flag(i), char) end
    return list
end

-- The node rows of a pass, by "node@map"
local function NodeRows(FM)
    local out = {}
    for _, row in ipairs(FM.farm.rows or {}) do
        if row.node then out[row.node .. "@" .. tostring(row.uiMap)] = row end
    end
    return out
end

local T0 = 1797000000
local HERB, SEED = "2447", "268415"
local NODE_VENDOR = { [2447] = 100, [268415] = 5000 } -- the herb sells for 1s, its seed for 50s

-- Elwynn: 20 gathers a minute apart, 2 herbs each, a seed in one; Westfall: 30 by another character 90 seconds
-- apart, 2 herbs each, a seed in one. The seed came in 2 of the node's 50 gathers: 4%, under 1 in 10
function TwoZones()
    local list = {}
    Gathers(list, 20, T0, 60, "1618", 1429, 150, function(i) return i == 7 and (HERB .. ":2/" .. SEED .. ":1") or (HERB .. ":2") end)
    Gathers(list, 30, T0 + 86400, 90, "1618", 1436, 160, function(i) return i == 3 and (HERB .. ":2/" .. SEED .. ":1") or (HERB .. ":2") end, "Alt")
    return list
end

H.test("farm nodes: the rates per gather, a rare item pooled over every zone", function()
    local FM = Load()
    local sums = FM.GatherSums(TwoZones(), 182)
    local rates = FM.FarmNodeRates(sums.nodes["1618@1429"], sums.totals["1618"])
    H.same(rates, { { key = HERB, rate = 2, pooled = false }, { key = SEED, rate = 0.04, pooled = true } },
        "the herb at the zone's 2 a gather, the seed at 2 in 50 gathers, not the zone's 1 in 20")
    -- an item common over all zones counts at the zone's own rate, also where the zone had none of it
    local only = { gathers = 20, items = { [HERB] = 40 }, hauls = { [HERB] = 20 } }
    local total = { gathers = 40, items = { [HERB] = 80, ["2449"] = 20 }, hauls = { [HERB] = 40, ["2449"] = 20 } }
    H.same(FM.FarmNodeRates(only, total), { { key = HERB, rate = 2, pooled = false } }, "a common item the zone never gave: none")
    H.same(FM.FarmNodeRates(only, nil), { { key = HERB, rate = 2, pooled = false } }, "no total: the zone's own")
    H.same(FM.FarmNodeRates(nil, total), {}, "no sum: nothing")
end)

H.test("farm nodes: the pace from the zone's active time, none without one", function()
    local FM = Load()
    H.eq(FM.FarmNodePace({ gathers = 20, paced = 19, active = 1140 }), 60, "19 gathers in 19 minutes: 60 an hour")
    H.eq(FM.FarmNodePace({ gathers = 20, paced = 0, active = 0 }), nil, "every gap over 5 minutes: none")
    H.eq(FM.FarmNodePace(nil), nil, "no zone: none")
end)

H.test("farm nodes: the gate of 20 gathers and the skill gate", function()
    local FM = Load()
    local sum = { gathers = 20, minSkill = 150 }
    H.eq(FM.FarmNodeListed(sum, 150), true, "20 gathers, the skill reached")
    H.eq(FM.FarmNodeListed(sum, 149), false, "a skill under the lowest one it was gathered at")
    H.eq(FM.FarmNodeListed(sum, 0), false, "no Herbalism")
    H.eq(FM.FarmNodeListed({ gathers = 19, minSkill = 150 }, 300), false, "19 gathers")
    H.eq(FM.FarmNodeListed({ gathers = 20 }, 1), true, "no skill known in the log: any Herbalism")
end)

H.test("farm pass: a herb node's row per zone, its value per node with a pooled seed and its pace", function()
    local rows, FM = Pass({}, {}, { gather = TwoZones(), herb = 200, vendor = NODE_VENDOR })
    local nodes = NodeRows(FM)
    local elwynn, westfall = nodes["1618@1429"], nodes["1618@1436"]
    H.eq(elwynn ~= nil and westfall ~= nil, true, "one row in each zone")
    H.eq(elwynn.key, HERB, "named by the item most gathers gave")
    H.same({ elwynn.zone, elwynn.kills, elwynn.minSkill, elwynn.first }, { "Elwynn Forest", 20, 150, T0 }, "its zone, gathers, skill and since when")
    H.same({ elwynn.x, elwynn.y }, { 43.6, 70.9 }, "where you gathered it")
    H.eq(elwynn.perKill, 400, "per node: 2 herbs at 1s and 0.04 seeds at 50s")
    H.eq(elwynn.kph, 60, "60 nodes an hour: 19 gathers in 19 minutes")
    H.eq(elwynn.gph, 24000, "gold per hour = per node x nodes per hour")
    H.same({ elwynn.parts[1].key, elwynn.parts[2].key, elwynn.parts[2].rate, elwynn.parts[2].pooled }, { HERB, SEED, 0.04, true },
        "the seed at its rate over every zone")
    H.eq(westfall.kph, 40, "Westfall's own pace: 29 gathers in 43.5 minutes")
    H.eq(westfall.gph, 16000, "Westfall: 400 a node x 40")
    H.eq(elwynn.conf, "yours", "your own gathers and pace, vendor prices")
    H.eq(rows["Peacebloom"], nil, "nothing by a mob's name")
    H.same({ FM.farm.nodes, FM.farm.herbSkill }, { true, 200 }, "the pass knows its filter and skill")
end)

H.test("farm pass: no herb row under 20 gathers of a node in a zone, one at 20", function()
    local list = Gathers({}, 19, T0, 60, "1618", 1429, 150, function() return HERB .. ":2" end)
    local _, FM = Pass({}, {}, { gather = list, herb = 200, vendor = NODE_VENDOR })
    H.eq(NodeRows(FM)["1618@1429"], nil, "19 gathers: no row")
    list[#list + 1] = GatherLine(T0 + 19 * 60, "1618", 1429, 150, HERB .. ":2")
    _, FM = Pass({}, {}, { gather = list, herb = 200, vendor = NODE_VENDOR })
    local row = NodeRows(FM)["1618@1429"]
    H.eq(row ~= nil, true, "20 gathers: its row")
    H.same({ row.perKill, row.kph, row.gph }, { 200, 60, 12000 }, "its numbers follow from the log")
end)

H.test("farm pass: no herb rows without the skill, mob rows unchanged; the Nodes checkbox", function()
    local world = { [139] = { { 40, 50 } } }
    local npcs = { [11] = Npc("Scarlet Medic", nil, world) }
    local drops = { [18401] = { [11] = 40 } }
    local plain = Pass(npcs, drops)
    local rows, FM = Pass(npcs, drops, { gather = TwoZones(), herb = 0, vendor = NODE_VENDOR })
    H.same(NodeRows(FM), {}, "no Herbalism: no node rows")
    H.eq(rows["Scarlet Medic"].gph, plain["Scarlet Medic"].gph, "the mob's row as without the log")
    _, FM = Pass(npcs, drops, { gather = TwoZones(), herb = 155, vendor = NODE_VENDOR })
    local nodes = NodeRows(FM)
    H.eq(nodes["1618@1429"] ~= nil, true, "Herbalism 155: Elwynn's node, gathered from 150")
    H.eq(nodes["1618@1436"], nil, "but not Westfall's, gathered from 160")
    _, FM = Pass(npcs, drops, { gather = TwoZones(), herb = 200, vendor = NODE_VENDOR, filters = { farmNodes = false } })
    H.same(NodeRows(FM), {}, "Nodes unchecked: none")
    H.eq(FM.farm.nodes, false, "the pass knows its filter")
    H.eq(FM.FILTER_DEFAULTS.farmNodes, true, "Nodes is on by default")
end)

H.test("farm pass: the lines the seed log marked a plant's result are skipped", function()
    -- 20 gathers, one of them a plant's result (flag "p") with three seeds: 19 world gathers, no row
    local flagged = Gathers({}, 20, T0, 60, "1618", 1429, 150, function(i) return i == 20 and (HERB .. ":2/" .. SEED .. ":3") or (HERB .. ":2") end,
        nil, function(i) return i == 20 and "p" or "" end)
    local _, FM = Pass({}, {}, { gather = flagged, herb = 200, vendor = NODE_VENDOR })
    H.eq(NodeRows(FM)["1618@1429"], nil, "19 world gathers: no row")
    flagged[#flagged + 1] = GatherLine(T0 + 20 * 60, "1618", 1429, 150, HERB .. ":2")
    _, FM = Pass({}, {}, { gather = flagged, herb = 200, vendor = NODE_VENDOR })
    local row = NodeRows(FM)["1618@1429"]
    H.eq(row.kills, 20, "20 world gathers: its row")
    H.eq(#row.parts, 1, "the plant's seeds are not in it")
end)

H.test("farm pass: a herb seed a node gave at its Best, planted or sold, never cut by the market's depth (FRV-528)", function()
    -- the seed sells for 50c at a vendor, the Commonplace band's herbs for 1s each: planting it is worth 1s
    local vendor = { [2447] = 100, [765] = 100, [2449] = 100, [268415] = 50 }
    local _, FM = Pass({}, {}, { gather = TwoZones(), herb = 200, vendor = vendor, seedFiles = true })
    local seed = NodeRows(FM)["1618@1429"].parts[2]
    H.same({ seed.key, seed.value, seed.use }, { SEED, 100, "plant" }, "the seed at Plant's guess of 1s, planted")
    H.eq(NodeRows(FM)["1618@1429"].perKill, 204, "per node: 2 herbs at 1s and 0.04 seeds at 1s")
    -- without the seed's worth it is the vendor's 50c
    _, FM = Pass({}, {}, { gather = TwoZones(), herb = 200, vendor = vendor })
    seed = NodeRows(FM)["1618@1429"].parts[2]
    H.same({ seed.value, seed.use }, { 50, nil }, "no seed files: its Sell")
    -- your plants count: 5 plants that each gave 3 Peacebloom weigh like the guess, (5 x 1s + 15s) / 10 = 2s
    local seeds = {}
    for i = 1, 5 do seeds[i] = string.format("p,%d,1,Tester,2447:3", T0 + i * 600) end
    _, FM = Pass({}, {}, { gather = TwoZones(), herb = 200, vendor = vendor, seedFiles = true, seeds = seeds })
    seed = NodeRows(FM)["1618@1429"].parts[2]
    H.same({ seed.value, seed.use }, { 200, "plant" }, "your plants with the guess")
    -- a seed that sells for more than it grows stays at its Sell, and on the AH the market's depth cuts it as before
    local ah = { [268415] = 5000 }
    _, FM = Pass({}, {}, { gather = TwoZones(), herb = 200, vendor = vendor, ah = ah, buyers = { [268415] = 0.1 },
        seedFiles = true })
    seed = NodeRows(FM)["1618@1429"].parts[2]
    H.same({ seed.value, seed.use }, { 4999 * 0.95, nil }, "sold on the AH")
    -- planted, an AH seed with few buyers is not cut: the band's herbs at 1g, the seed's AH price 50c
    vendor = { [2447] = 10000, [765] = 10000, [2449] = 10000, [268415] = 1 }
    _, FM = Pass({}, {}, { gather = TwoZones(), herb = 200, vendor = vendor, ah = { [268415] = 50 },
        buyers = { [268415] = 0.1 }, seedFiles = true })
    seed = NodeRows(FM)["1618@1429"].parts[2]
    H.same({ seed.value, seed.use, seed.cut, seed.per }, { 10000, "plant", nil, 400 }, "planted: no depth cut")
end)

H.test("farm pass: a herb node without a pace has its value per node and no rate", function()
    -- 20 gathers 10 minutes apart: no gap counts
    local list = Gathers({}, 20, T0, 600, "1618", 1429, 150, function() return HERB .. ":2" end)
    local _, FM = Pass({}, {}, { gather = list, herb = 200, vendor = NODE_VENDOR })
    local row = NodeRows(FM)["1618@1429"]
    H.same({ row.perKill, row.gph, row.kph, row.noRate, row.conf }, { 200, nil, nil, true, "yours" }, "value per node, no rate")
end)

-- FRV-673: what starts the Farm pass. Auto-refresh on (the first rows either way): the data; a filter never, it waits
H.test("farm pass: Auto-refresh on computes on new data, off on Refresh alone; a changed filter waits either way", function()
    local list = Gathers({}, 20, T0, 60, "1618", 1429, 150, function() return HERB .. ":2" end)
    for _, auto in ipairs({ true, false }) do
        local what = auto and "on: " or "off: "
        local _, FM, env = Pass({}, {}, { gather = list, herb = 200, vendor = NODE_VENDOR })
        H.AutoRefresh(FM, auto)
        local runs = 0
        local compute = FM.ComputeFarm
        FM.ComputeFarm = function(...) runs = runs + 1 return compute(...) end
        local function Shown()
            FM.EnsureFarm()
            env.FlushTimers()
            return runs
        end
        H.same({ Shown(), FM.FarmWaits() }, { 0, nil }, what .. "nothing changed: no pass, nothing waits")
        FM.FilterSet("farm").farmNodes = false
        FM.FilterSet("farm").farmMinLevel = 3
        H.same({ Shown(), FM.FarmWaits() }, { 0, "filters changed" }, what .. "a filter: no pass, it waits")
        FM.FilterSet("farm").farmNodes, FM.FilterSet("farm").farmMinLevel = true, 0
        H.eq(FM.FarmWaits(), nil, what .. "put back: nothing waits")
        env.clock = env.clock + 3600
        H.same({ Shown(), FM.FarmWaits() }, { 0, nil }, what .. "an hour later: time alone starts nothing")
        FM.farmLooted = (FM.farmLooted or 0) + 3
        H.same({ Shown(), FM.FarmWaits() }, { auto and 1 or 0, not auto and "new kills logged" or nil }, what .. "kills since")
        FM.ComputeFarm()
        env.FlushTimers()
        env.clock, FM.farmLooted = env.clock + 599, FM.farmLooted + 1
        runs = 0
        H.same({ Shown(), FM.FarmWaits() }, { 0, nil }, what .. "a kill on rows under 10 minutes old: not yet")
        local r = FM.R()
        r.last = { t = env.clock, fp = r.last and r.last.fp or {} }
        H.eq(Shown(), auto and 1 or 0, what .. "newer AH data")
        H.eq(FM.FarmWaits(), not auto and "newer AH data" or nil, what .. "what waits")
        FM.ComputeFarm() -- Refresh on the tab (FM.TableRefresh)
        env.FlushTimers()
        H.eq(FM.FarmWaits(), nil, what .. "Refresh: nothing waits any more")
    end
end)

-- The causes of the passes from here on, in their order; Look(): the open tab asks, and what it starts runs to its end
local function Causes(FM, env)
    local causes, compute = {}, FM.ComputeFarm
    FM.ComputeFarm = function(done, why)
        causes[#causes + 1] = why or "refresh"
        return compute(done, why)
    end
    return causes, function()
        FM.EnsureFarm()
        env.FlushTimers()
    end
end

-- FRV-950: with Auto-refresh on each change has its trigger, which the tab's pass names as its cause; unticked it waits
H.test("farm pass: what computes the tab by itself has a trigger, unticked it waits for Refresh, the pass says its cause", function()
    local CASES = {
        { "newer AH data", "scan", "tableAutoScan", function(FM, env) FM.R().last = { t = env.clock, fp = {} } end },
        { "newer AH data", "feed", "tableAutoFeed", function(FM, env) FM.R().last = { t = env.clock, fp = {}, source = "api" } end },
        { "your level changed", "level", "tableAutoCharacter", function(_, env) env.UnitLevel = function() return 59 end end },
        { "new gathers logged", "farm", "tableAutoCharacter", function(FM)
            local log = FM.R().gather
            log[#log + 1] = GatherLine(T0 + 20 * 60, "1618", 1429, 150, HERB .. ":2")
        end },
        { "new kills logged", "farm", "tableAutoCharacter", function(FM, env)
            env.clock = env.clock + 3600
            FM.farmLooted = (FM.farmLooted or 0) + 3
        end },
    }
    for _, case in ipairs(CASES) do
        for _, ticked in ipairs({ true, false }) do
            local what = case[1] .. " (" .. case[2] .. "), " .. (ticked and "only its trigger ticked" or "all but its trigger ticked")
            local _, FM, env = Pass({}, {}, { gather = Gathers({}, 20, T0, 60, "1618", 1429, 150, function() return HERB .. ":2" end),
                herb = 200, vendor = NODE_VENDOR })
            H.AutoRefresh(FM, true)
            for _, trigger in ipairs(FM.AUTO_TRIGGERS) do FM.GetSettings()[trigger.key] = (trigger.key == case[3]) == ticked end
            local causes, Look = Causes(FM, env)
            Look()
            H.same({ #causes, FM.FarmWaits() }, { 0 }, what .. ": nothing new")
            case[4](FM, env)
            Look()
            Look()
            H.same(causes, ticked and { case[2] } or {}, what .. ": what it computes for")
            if ticked then
                H.same({ FM.FarmCause(), FM.FarmWaits() }, { case[2] }, what .. ": the loader's cause, nothing waits")
            else
                H.eq(FM.FarmWaits(), case[1], what .. ": it waits")
                FM.ComputeFarm()
                env.FlushTimers()
                H.same({ FM.FarmCause(), FM.FarmWaits() }, { "refresh" }, what .. ": Refresh has it")
            end
        end
    end
end)

H.test("farm pass: a new gather computes the pass again when the tab asks (FM.EnsureFarm)", function()
    local list = Gathers({}, 20, T0, 60, "1618", 1429, 150, function() return HERB .. ":2" end)
    local _, FM, env = Pass({}, {}, { gather = list, herb = 200, vendor = NODE_VENDOR })
    H.AutoRefresh(FM, true) -- Auto-refresh on
    local at = FM.farm.at
    local runs = 0
    local compute = FM.ComputeFarm
    FM.ComputeFarm = function(...) runs = runs + 1 return compute(...) end
    FM.EnsureFarm()
    H.eq(runs, 0, "nothing new: no pass")
    local log = FM.R().gather
    log[#log + 1] = GatherLine(T0 + 20 * 60, "1618", 1429, 150, HERB .. ":2")
    FM.EnsureFarm()
    env.FlushTimers()
    H.eq(runs, 1, "a new gather: the pass again")
    H.eq(NodeRows(FM)["1618@1429"].kills, 21, "with it")
    H.eq(at ~= nil, true, "the first pass had run")
end)

---------------------------------------------------------------- ore veins (FRV-538)

-- Ore veins: the herb nodes' rules with one vein in place of one gather (its hits are one vein, FM.VeinSums), under the
-- same Nodes checkbox: one row per kind of vein and zone from 20 veins, named by the vein, for a character whose Mining
-- reaches the skill the vein asks for (FM.VEINS), whatever it was mined at; an item in fewer than 1 vein in 10 of the
-- kind (all zones together) at its rate over every zone

local ORE, STONE, GEM = "2770", "2835", "774"
local VEIN_VENDOR = { [2770] = 100, [2835] = 50, [774] = 10000, [2771] = 100 }

-- n veins of an object, gap seconds from one's first hit to the next one's, each mined in three hits 4 s apart: 2 ore,
-- 1 ore and 1 stone, 1 ore; the veins gems says give a gem in their last hit
local function Veins(list, n, t0, gap, node, map, skill, gems, ore)
    ore = ore or ORE
    for i = 1, n do
        local hits = { ore .. ":2", ore .. ":1/" .. STONE .. ":1", (gems or {})[i] and (GEM .. ":1/" .. ore .. ":1") or (ore .. ":1") }
        for h, items in ipairs(hits) do
            list[#list + 1] = string.format("%d,186,%s,%s%04d,%d,436,709,Tester,%d,%s,", t0 + (i - 1) * gap + (h - 1) * 4, node,
                node == "1731" and "AA" or "BB", i, map, skill, items)
        end
    end
    return list
end

-- Elwynn: 20 veins of copper, one a minute, with one gem; Westfall: 30 of another object of the same name, two a minute,
-- with one gem: 2 of 50 veins, 4%
local function TwoVeinZones()
    return Veins(Veins({}, 20, T0, 60, "1731", 1429, 40, { [7] = true }), 30, T0 + 86400, 30, "2055", 1436, 60, { [3] = true })
end

H.test("farm pass: an ore vein's row per kind and zone, its value per vein with a pooled gem and its pace (FRV-538)", function()
    local rows, FM = Pass({}, {}, { gather = TwoVeinZones(), mine = 65, vendor = VEIN_VENDOR })
    local nodes = NodeRows(FM)
    local elwynn, westfall = nodes["1731@1429"], nodes["1731@1436"]
    H.eq(elwynn ~= nil and westfall ~= nil, true, "one row in each zone, the two objects one kind")
    H.same({ elwynn.mobName, elwynn.key, elwynn.vein }, { "Copper Vein", ORE, true }, "named by the vein, with its ore")
    H.same({ elwynn.kills, elwynn.hits, elwynn.minSkill, elwynn.first }, { 20, 60, 1, T0 },
        "20 veins in 60 hits, the skill it asks for, since when")
    H.eq(elwynn.perKill, 850, "per vein: 4 ore at 1s, 1 stone at 50c and 0.04 gems at 1g")
    H.same({ elwynn.parts[1].key, elwynn.parts[1].rate, elwynn.parts[1].pooled }, { ORE, 4, false }, "the ore of all three hits")
    local gem
    for _, p in ipairs(elwynn.parts) do if p.key == GEM then gem = p end end
    H.same({ gem.rate, gem.pooled }, { 0.04, true }, "the gem at its rate over every zone, not 1 in 20")
    -- 19 veins from the last hit before each (52 s) to its own last hit (8 s): 19 in 19 minutes
    H.eq(elwynn.kph, 60, "60 veins an hour, their own hits' time in it")
    H.eq(elwynn.gph, 60 * 850, "gold per hour = per vein x veins per hour")
    H.eq(westfall.kph, 120, "Westfall's own pace")
    H.eq(elwynn.conf, "yours", "your own veins and pace, vendor prices")
    H.eq(rows["Copper Vein"] ~= nil, true, "listed under that name")
    H.same({ FM.farm.nodes, FM.farm.mineSkill, FM.farm.herbSkill }, { true, 65, 0 }, "the pass knows its filter and skills")
end)

H.test("farm pass: 20 veins, not 20 hits; the skill the vein asks for; the Nodes checkbox (FRV-538)", function()
    local function Nodes(list, mine, filters)
        local _, FM = Pass({}, {}, { gather = list, mine = mine, vendor = VEIN_VENDOR, filters = filters })
        return NodeRows(FM)
    end
    H.same(Nodes(Veins({}, 19, T0, 60, "1731", 1429, 40), 300), {}, "19 veins in 57 hits: no row")
    local tin = Veins({}, 20, T0, 60, "1732", 1436, 150, nil, "2771")
    H.same(Nodes(tin, 64), {}, "Tin Vein asks for 65: not at 64")
    H.eq(Nodes(tin, 65)["1732@1436"] ~= nil, true, "at 65 listed, though it was mined at 150")
    H.same(Nodes(tin, 0), {}, "no Mining: none")
    H.same(Nodes(tin, 300, { farmNodes = false }), {}, "Nodes unchecked: none")
    -- an object the table does not know: the lowest skill it was mined at, its item's name
    local unknown = Veins({}, 20, T0, 60, "999999", 1436, 150, nil, "2771")
    H.same(Nodes(unknown, 149), {}, "an unknown vein: the lowest skill it was mined at")
    local row = Nodes(unknown, 150)["999999@1436"]
    H.same({ row.key, row.minSkill }, { "2771", 150 }, "then its row, by its main item")
end)

H.test("farm pass: herb rows are the same with and without veins in the log (FRV-538)", function()
    local list = TwoZones()
    local _, FM = Pass({}, {}, { gather = list, herb = 200, vendor = NODE_VENDOR })
    local before = NodeRows(FM)["1618@1429"]
    local _, FM2 = Pass({}, {}, { gather = Veins(TwoZones(), 20, T0, 60, "1731", 1429, 40), herb = 200, mine = 100, vendor = NODE_VENDOR })
    local after = NodeRows(FM2)["1618@1429"]
    H.same({ after.kills, after.perKill, after.kph, after.gph, after.vein }, { before.kills, before.perKill, before.kph, before.gph, nil },
        "the herb's row")
    H.eq(NodeRows(FM2)["1731@1429"] ~= nil, true, "next to the vein's")
end)

H.test("farm pass: Session hours set how many units a session brings, so the gold per hour and the tooltip (FRV-599)", function()
    local spawns = {}
    for i = 1, 10 do spawns[i] = { i, i } end
    local npcs = { [1832] = Npc("Scarlet Medic", nil, { [28] = spawns }, { minLevel = 54, maxLevel = 55 }) }
    local opts = { ah = { [18333] = 326317 }, vendor = { [18333] = 0 }, buyers = { [18333] = 23 } }
    local per = {}
    for _, hours in ipairs({ 1, 2, 4 }) do
        opts.filters = { farmSession = hours }
        local rows, FM = Pass60(npcs, { [18333] = { [1832] = 3.8 } }, opts)
        local medic = rows["Scarlet Medic"]
        local libram = medic.parts[1]
        H.eq(libram.cut == true, hours > 1, "5.75 units sell a day: 3.8 fit, 7.6 and 15.2 do not")
        if libram.cut then
            H.eq(libram.hours, hours, "the tooltip's hours")
            H.eq(math.floor(libram.units * 10 + 0.5), hours * 38, hours .. " h at 100 kills an hour and 3.8%")
        end
        per[hours] = medic.gph
        -- the pass waits for a new one only while the hours differ from those it ran with
        H.eq(FM.FarmWaits(), nil, "nothing changed")
        FM.FilterSet("farm").farmSession = hours + 1
        H.eq(FM.FarmWaits(), "filters changed", "another length")
    end
    H.eq(per[1] > per[2] and per[2] > per[4], true, "a longer session sells less of it at the AH price")
    -- without a choice: 2 hours, as before
    opts.filters = nil
    H.eq(Pass60(npcs, { [18333] = { [1832] = 3.8 } }, opts)["Scarlet Medic"].gph, per[2], "2 hours by default")
end)

---------------------------------------------------------------- the pace by level and the spawn cap (FRV-698)

-- The farm log's cells with one entry per mob: { [npcID] = { kills, minutes } }, each mob on a cell of its own
local function Cells(list)
    local map, cell = {}, 0
    for npc, e in pairs(list) do
        map[cell] = { [npc] = { k = e[1], t = e[2] * 60 } }
        cell = cell + 1
    end
    return { [1448] = map }
end

H.test("farm pace by level: each 5 levels from 30 minutes of kills, else the nearest that have them (FRV-698)", function()
    local FM = Load()
    local mobs = { ["1"] = { lv = 58 }, ["2"] = { lv = 25 }, ["3"] = { lv = 47 }, ["4"] = { lv = 60, el = true }, ["5"] = {} }
    -- 40 minutes at 55 an hour, 2 hours at 95, 10 minutes of level 47, 30 minutes of an elite, a mob without a level
    local bands, elites = FM.FarmBands(Cells({ ["1"] = { 110 / 3, 40 }, ["2"] = { 190, 120 }, ["3"] = { 5, 10 },
        ["4"] = { 10, 30 }, ["5"] = { 99, 99 } }), mobs)
    local function Pace(list, level)
        local rate, from, to, same = FM.FarmBandPace(list, level)
        return { rate and math.floor(rate + 0.5), from, to, same }
    end
    H.same(Pace(bands, 58), { 55, 56, 60, true }, "level 58: its own 5 levels")
    H.same(Pace(bands, 25), { 95, 21, 25, true }, "level 25: the last level of its five")
    H.same(Pace(bands, 26), { 95, 21, 25, false }, "level 26: the nearest")
    H.same(Pace(bands, 47), { 55, 56, 60, false }, "level 47 has 10 minutes only: the nearest")
    H.same(Pace(bands, 41), { 55, 56, 60, false }, "41 to 45 is three bands below 56 to 60, four above 21 to 25")
    H.same(Pace(bands, 40), { 95, 21, 25, false }, "36 to 40 is three above 21 to 25, four below 56 to 60")
    H.same(Pace(elites, 58), { 20, 56, 60, true }, "elites from elites alone")
    H.same(Pace((FM.FarmBands(Cells({ ["1"] = { 20, 29 } }), mobs)), 58), {}, "29 minutes: none")
    H.same(Pace((FM.FarmBands(Cells({ ["1"] = { 60, 60 }, ["3"] = { 80, 60 } }), mobs)), 53), { 60, 56, 60, false },
        "two as near: the higher")
    H.same({ FM.FarmBands(nil, mobs) }, { {}, {} }, "no cells yet")
end)

H.test("farm pass: a row's pace from the kills at its level; every level's, then the default without them (FRV-698)", function()
    local world = {}
    for i = 1, 20 do world[i] = { i, i } end
    world = { [618] = world } -- 20 spawn points: no cap
    local npcs = { [7440] = Npc("Winterfall Den Watcher", nil, world, { minLevel = 58, maxLevel = 58 }),
        [7441] = Npc("Dustbelcher Ogre", nil, world, { minLevel = 25, maxLevel = 25 }),
        [7428] = Npc("Frostmaul Giant", nil, world, { minLevel = 58, maxLevel = 58, rank = 1 }) }
    local drops = { [12808] = { [7440] = 40, [7441] = 40, [7428] = 40 } }
    local opts = { filters = { farmMinLevel = 20, farmMaxLevel = 62, farmElites = true } }
    local function Farm(cells)
        return { active = 1800, kills = 50, skinRepair = 1, cells = cells, mobs = {
            ["1"] = { n = "Ghoul", lv = 58, l = 0, k = 40, c = 0, s = 0, d = {}, sk = {} },
            ["2"] = { n = "Boar", lv = 25, l = 0, k = 190, c = 0, s = 0, d = {}, sk = {} } } }
    end
    local function Row(r) return { math.floor(r.kph + 0.5), r.paceOwn, r.paceFrom, r.paceTo, r.paceSame } end
    opts.farm = Farm(Cells({ ["1"] = { 110 / 3, 40 }, ["2"] = { 190, 120 } }))
    local rows, FM = Pass60(npcs, drops, opts)
    H.same(Row(rows["Winterfall Den Watcher"]), { 55, true, 56, 60, true }, "level 58")
    H.same(Row(rows["Dustbelcher Ogre"]), { 95, true, 21, 25, true }, "level 25")
    H.same(Row(rows["Frostmaul Giant"]), { 25, false }, "an elite: its default, the others' levels do not count")
    H.same({ math.floor(FM.farm.kph + 0.5), FM.farm.kphOwn }, { 55, true }, "the footer: at the player's level")
    opts.farm = Farm(Cells({ ["1"] = { 9, 10 }, ["2"] = { 190, 120 } }))
    rows = Pass60(npcs, drops, opts)
    H.same(Row(rows["Winterfall Den Watcher"]), { 95, true, 21, 25, false }, "10 minutes at its level: the nearest with 30")
    opts.farm = Farm(Cells({ ["1"] = { 9, 10 } }))
    rows = Pass60(npcs, drops, opts)
    H.same(Row(rows["Winterfall Den Watcher"]), { 100, true }, "no 5 levels with 30 minutes: the pace over every level")
    opts.farm.kills, opts.farm.active = 0, 0
    rows = Pass60(npcs, drops, opts)
    H.same(Row(rows["Winterfall Den Watcher"]), { 60, false }, "nor one: the default")
end)

H.test("farm spawn cap: 12 an hour per point, for an NPC ID under 200000 only (FRV-698)", function()
    local FM = Load()
    H.same({ FM.FarmSpawnCap(1234, 3), FM.FarmSpawnCap(199999, 1) }, { 36, 12 }, "12 an hour per point")
    H.same({ FM.FarmSpawnCap(200000, 3), FM.FarmSpawnCap(1234, 0) }, {}, "places players saw it at, no point: none")
    H.eq(FM.FarmSpawnCap(nil, 3), nil, "no NPC ID: none")
    -- a mob's own value has no limit: what limits you is the area (tests/foreverfreemarket/farmareas_test.lua)
    local rows = Pass60({ [7440] = Npc("Den Watcher", nil, { [618] = { { 1, 1 }, { 2, 2 }, { 3, 3 } } }) }, { [12808] = { [7440] = 40 } })
    H.eq(rows["Den Watcher"].kph, 100, "3 points: valued at your pace")
end)

---------------------------------------------------------------- the skin of a level (FRV-695)

H.test("farm level skins: every other mob within 2 levels, no special leather, no item seen twice, from 20 skins (FRV-695)", function()
    local FM = Load()
    local function Log(name, lv, n, items, special)
        return { name = name, lv = lv, special = special, artisan = { n = n, items = items } }
    end
    local logs = { Log("Bear", 50, 10, { ["8170"] = 4, ["4304"] = 6 }), Log("Cat", 52, 8, { ["8170"] = 2, ["4304"] = 5, ["9"] = 2 }),
        { name = "Wolf", lv = 48, own = { n = 4, items = { ["8170"] = 4 } } }, -- the farm log's alone
        Log("Boar", 47.5, 30, { ["4234"] = 30 }), Log("Devilsaur", 50, 40, { ["15417"] = 40 }, true),
        Log("Raptor", 50, 30, { ["4304"] = 30 }) }
    local pool = FM.FarmLevelSkins(logs, 50, "Raptor")
    H.same(pool, { n = 22, mobs = 3, items = { ["8170"] = 10, ["4304"] = 11 } },
        "levels 48 to 52 without itself, the Devilsaur and the item seen twice")
    logs[2].artisan.n = 5
    H.eq(FM.FarmLevelSkins(logs, 50, "Raptor"), nil, "19 skins: none")
    H.eq(FM.FarmLevelSkins({ Log("Bear", 50, 20, { ["9"] = 2 }) }, 50, "Raptor"), nil, "no item left: none")
end)

H.test("farm skin source: the level's skin until 5 skins of its own in either log, after its kind's (FRV-695, FRV-761)", function()
    local FM = Load()
    H.same({ FM.FarmSkinSource(0, 0, false, nil, true), FM.FarmSkinSource(4, 4, false, nil, true),
        FM.FarmSkinSource(5, 0, false, nil, true), FM.FarmSkinSource(0, 5, false, nil, true) },
        { "its level", "its level", "ForeverArtisan", "your skins" }, "its own from 5")
    H.same({ FM.FarmSkinSource(0, 0, true, nil, true), FM.FarmSkinSource(0, 0, true, 50, true) }, { "its level", "its kind" },
        "a mob known for a leather too, until 50 skins of its kind")
    H.eq(FM.FarmSkinSource(0, 4, false, nil, false), nil, "no pool: no skin, as before")
end)

H.test("farm pass: a beast you never skinned gets the skin of its level, a spider, a humanoid or no skinner none (FRV-695)", function()
    local world = {}
    for i = 1, 20 do world[i] = { i, i } end
    world = { [618] = world }
    local at = { minLevel = 50, maxLevel = 50 }
    local npcs = { [7443] = Npc("Shardtooth Mauler", nil, world, at), [8762] = Npc("Timberweb Recluse", nil, world, at),
        [5856] = Npc("Glassweb Spider", nil, world, at), [60] = Npc("Plain Ogre", nil, world, at),
        [61] = Npc("Skinned Wolf", nil, world, at), [99001] = Npc("Hyjal Bear", nil, world, at) }
    local function Farm(skins)
        return { active = 1800, kills = 50, skinRepair = 1, mobs = {
            ["61"] = { n = "Skinned Wolf", lv = 50, l = 20, k = 20, c = 0, s = skins, d = { ["777"] = 20 }, sk = { ["8170"] = 10, ["4304"] = skins } },
            ["99001"] = { n = "Hyjal Bear", lv = 50, l = 60, k = 60, c = 0, s = 60, d = { ["777"] = 60 }, sk = { ["248825"] = 60 } } } }
    end
    local drops = { [12808] = { [7443] = 40, [60] = 40, [5856] = 40 }, [14227] = { [8762] = 12 }, [14047] = { [60] = 30 } }
    local opts = { farm = Farm(20), npcDrops = { [248825] = { 99001 } }, vendor = { [8170] = 1000, [4304] = 100 },
        filters = { farmMinLevel = 45, farmMaxLevel = 62 } }
    local rows = Pass60(npcs, drops, opts)
    local bear = rows["Shardtooth Mauler"]
    H.same({ bear.skinSource, bear.skinN, bear.skinMobs, bear.conf }, { "its level", 20, 1, "estimate" },
        "the wolf's 20 skins, a guess; not the Fel Leather of Hyjal's bear")
    Near(bear.skin, 0.5 * 1000 + 1 * 100, "half a Rugged and one Thick Leather a skin")
    H.same({ rows["Skinned Wolf"].skinSource, rows["Hyjal Bear"].skinSource }, { "your skins", "its kind" }, "the others as before")
    H.same({ rows["Timberweb Recluse"].lootKind, rows["Timberweb Recluse"].skinSource, rows["Timberweb Recluse"].skin },
        { "beast", nil, 0 }, "a spider by its silk: a beast without a skin")
    H.same({ rows["Glassweb Spider"].lootKind, rows["Glassweb Spider"].skinSource }, { "beast", nil }, "a spider by its ID")
    H.same({ rows["Plain Ogre"].skinSource, rows["Plain Ogre"].skin }, { nil, 0 }, "a humanoid: none")
    opts.farm = Farm(19)
    H.eq(Pass60(npcs, drops, opts)["Shardtooth Mauler"].skinSource, nil, "19 skins at its level: none")
    opts.farm, opts.skill = Farm(20), 200
    H.eq(Pass60(npcs, drops, opts)["Shardtooth Mauler"].skinSource, nil, "Skinning 200: a level 50 beast asks for 250")
end)

H.test("farm pass: ForeverArtisan's skins of a beast count from 5 where its level has a skin (FRV-695)", function()
    local world = { [618] = { { 40, 50 }, { 41, 50 }, { 42, 50 }, { 43, 50 }, { 44, 50 }, { 45, 50 }, { 46, 50 }, { 47, 50 }, { 48, 50 } } }
    local npcs = { [7443] = Npc("Shardtooth Mauler", nil, world), [61] = Npc("Skinned Wolf", nil, world) }
    local function Skins(bears)
        local raw = {}
        for i = 1, 20 do raw[#raw + 1] = { mob = "Skinned Wolf", level = 55, items = { { id = 4304, n = 1 } } } end
        for i = 1, bears do raw[#raw + 1] = { mob = "Shardtooth Mauler", level = 55, items = { { id = 8170, n = 1 } } } end
        return { raw = raw, zones = {} }
    end
    local drops = { [12808] = { [7443] = 40, [61] = 40 } }
    local vendor = { [8170] = 1000, [4304] = 100 }
    local bear = Pass(npcs, drops, { skins = Skins(4), vendor = vendor })["Shardtooth Mauler"]
    H.same({ bear.skinSource, bear.skin, bear.skinN }, { "its level", 100, 20 }, "4 of its own: the level's 20, none of them its own")
    bear = Pass(npcs, drops, { skins = Skins(5), vendor = vendor })["Shardtooth Mauler"]
    H.same({ bear.skinSource, bear.skin }, { "ForeverArtisan", 1000 }, "5 of its own")
end)

H.test("farm pass: a mob you killed 5 times is looked at whatever its rated drops are worth (FRV-741)", function()
    local npcs = {
        [10487] = Npc("Risen Protector", nil, { [2057] = Spots(3) }, { minLevel = 59, maxLevel = 60, rank = 1 }),
        [10488] = Npc("Risen Construct", nil, { [2057] = Spots(3) }, { minLevel = 59, maxLevel = 60, rank = 1 }),
    }
    -- Questie rates a grey of 40c at 5% on both: 2c a kill
    local function Rows(kills)
        return Pass60(npcs, { [3300] = { [10487] = 5, [10488] = 5 } }, { filters = { farmDungeons = true }, vendor = { [3300] = 40 },
            farm = { mobs = { ["10487"] = { n = "Risen Protector", z = "Scholomance", lv = 60, el = true, l = kills, k = kills,
                c = kills * 2000, s = 0, d = {}, sk = {} } } } })
    end
    local rows = Rows(5)
    H.same({ rows["Risen Protector"] and rows["Risen Protector"].coins, rows["Risen Protector"] and rows["Risen Protector"].coinsSource },
        { 2000, "your kills" }, "20s of coins a kill")
    H.eq(rows["Risen Construct"], nil, "never killed: under 5c a kill, not looked at")
    H.eq(Rows(4)["Risen Protector"], nil, "4 kills are too few")
end)

H.test("farm pass: a beast Questie rates no drop of has its place's row for a skinner (FRV-741)", function()
    local points = {}
    for i = 1, 20 do points[i] = { 40 + i % 5, 40 + math.floor(i / 5) } end
    local _, FM = Pass60({ [2926] = Npc("Silvermane Stalker", nil, { [618] = points }, { minLevel = 57, maxLevel = 58 }) },
        { [12808] = { [1] = 10 } }, { sizes = { [618] = { 1452, 1000, 1000 } }, vendor = { [8170] = 500 },
            farm = { skinRepair = 1, mobs = { ["100"] = { n = "Old Bear", lv = 57, l = 0, k = 0, c = 0, s = 30, d = {}, sk = { ["8170"] = 30 } } } } })
    local row = FM.farm.rows[1]
    H.eq(row and row.mobs[1].name, "Silvermane Stalker", "its area")
    H.eq(row.perKill, 500, "worth the skin of its level")
end)

H.test("farm pass: a dungeon's beast without a rated drop has a row for a skinner, none for others (FRV-838)", function()
    local scholo, level = { [2057] = Spots(3) }, { minLevel = 57, maxLevel = 58, rank = 1 }
    -- by their IDs: three beasts and a spider; the wolf's drop is a grey of 40c at 5%, under 5c a kill
    local npcs = { [7443] = Npc("Unrated Bear", nil, scholo, level), [2926] = Npc("Poor Wolf", nil, scholo, level),
        [5856] = Npc("Unrated Spider", nil, scholo, level), [70] = Npc("Unrated Ghost", nil, scholo, level),
        [7444] = Npc("World Bear", nil, { [618] = { { 40, 50 } } }, { minLevel = 57, maxLevel = 58 }) }
    local function Rows(skill, dungeons)
        local _, FM = Pass60(npcs, { [3300] = { [2926] = 5 } }, { filters = { farmDungeons = dungeons }, skill = skill,
            vendor = { [3300] = 40, [8170] = 500 }, sizes = { [618] = { 1452, 1000, 1000 } },
            farm = { skinRepair = 1, mobs = { ["100"] = { n = "Old Bear", lv = 57, l = 0, k = 0, c = 0, s = 30, d = {}, sk = { ["8170"] = 30 } } } } })
        local out = {}
        for i, row in ipairs(FM.farm.rows) do out[i] = string.format("%s, %s: %d %s", row.mobName, row.zone, row.perKill, tostring(row.skinSource)) end
        table.sort(out)
        return out
    end
    H.same(Rows(300, true), { "Poor Wolf, Scholomance: 502 its level", "Unrated Bear, Scholomance: 500 its level" },
        "the two beasts; not the spider, the ghost or a beast of the world that no area holds")
    H.same(Rows(0, true), {}, "no skinner: none")
    H.same(Rows(300, false), {}, "without the checkbox: none")
end)

H.test("farm tooltip: whose pace and which skins a row counts (FRV-695, FRV-698)", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua",
        "trade/Places.lua", "trade/Legacy.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/",
        "trade/FarmQuestie.lua", "trade/Farm.lua", H.MARKET_TABLE })
    FM.InitializeSavedData()
    local row = { mobName = "Shardtooth Mauler", minL = 56, maxL = 57, zone = "Winterspring", conf = "estimate", dropSource = "Questie",
        kph = 55, gph = 100000, perKill = 2000, coins = 0, items = 0, loot = 0, parts = {}, skin = 2000, luck = 0, luckKill = 0,
        luckParts = {}, skinSource = "its level", skinN = 152, skinMobs = 19, skinKey = "8170",
        skinParts = { { key = "8170", rate = 0.5, value = 900, per = 450, ah = true } } }
    local function Text(fields)
        local r = {}
        for k, v in pairs(row) do r[k] = v end
        for k, v in pairs(fields or {}) do r[k] = v end
        local out = {}
        for i, line in ipairs(FM.TableUI.RowLines({ farm = true }, r)) do
            out[i] = (line.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        end
        return table.concat(out, "\n")
    end
    local function Has(text, part, what) H.eq(text:find(part, 1, true) ~= nil, true, what .. ": " .. text) end
    local own = Text({ paceOwn = true, paceFrom = 56, paceTo = 60, paceSame = true })
    Has(own, "your pace for level 56 to 60", "its 5 levels")
    H.eq(own:find("the nearest", 1, true), nil, "no word of a nearest")
    Has(own, "skins of its level, your 152 of the 19 mobs within 2 levels", "the skin's source")
    Has(own, "skins of its level, until 5 of its own", "and why the row is an estimate")
    Has(Text({ paceOwn = true, paceFrom = 46, paceTo = 50, paceSame = false }),
        "your pace for level 46 to 50, the nearest with 30 minutes of your kills", "the nearest")
    Has(Text({ paceOwn = true, paceFrom = 56, paceTo = 60, paceSame = true, elite = true }), "your pace for elites of level 56 to 60", "an elite")
    Has(Text({ paceOwn = true }), "your pace over all levels", "every level's")
    Has(Text({ paceOwn = false }), "default, until 30 minutes of your kills", "the default")
    H.eq(Text({ paceOwn = true, conf = "yours" }):find("Confidence", 1, true), nil, "your own numbers need no word")
end)

---------------------------------------------------------------- other players' counts (FRV-699, trade/FarmPlayers.lua)

-- A mob as Forever Drop Tables Data has it (made-up numbers): what a solo player's kills gave, items = { [id] = { corpses
-- that held it, units } }, skins = { skins, { [id] = { corpses, units } } }
local function Counts(kills, lootable, opened, copper, items, skins)
    local function Items(list)
        local out = {}
        for id, n in pairs(list or {}) do out[id] = { drops = n[1], qty = n[2] } end
        return out
    end
    return { name = "Sand Scorpid", buckets = { [1] = { kills = kills, lootable = lootable, opened = opened, money = { copper = copper, drops = 5 },
        items = Items(items) } }, skins = skins and { skinned = skins[1], items = Items(skins[2]) } or nil }
end

H.test("farm players: per kill = the share of kills that left loot x what a looted corpse held, solo kills only", function()
    local _, FM, env = Pass({}, {}, { players = {} })
    local mobs = {
        [1] = Counts(200, 100, 50, 10000, { [4306] = { 10, 25 }, [99] = { 2, 2 } }, { 20, { [8170] = { 10, 15 }, [15408] = { 1, 1 } } }),
        [2] = Counts(40, 40, 19, 500, { [4306] = { 10, 10 } }, { 4, { [8170] = { 4, 4 } } }),
        [5] = Counts(40, 40, 19, 500, {}, { 5, { [8170] = { 1, 1 } } }),
        [3] = { buckets = { [5] = Counts(900, 900, 900, 90000, {}).buckets[1] } },
    }
    env.DropTablesData.GetMob = function(id) return mobs[id] end
    local mob = FM.FarmPlayersMob(1)
    H.same({ mob.corpse.corpses, mob.corpse.coins }, { 50, 100 }, "half of the kills left loot, 200 copper a looted corpse")
    H.same(mob.corpse.drops, { { key = "99", rate = 0.02, chance = 0.02, seen = 2 }, { key = "4306", rate = 0.25, chance = 0.1, seen = 10 } },
        "units and chance a kill")
    H.same(mob.skins, { n = 20, items = { ["8170"] = 15, ["15408"] = 1 } }, "its skins, the one seen once too")
    H.eq(FM.FarmPlayersMob(2), nil, "under 20 looted corpses and under 5 skins: nothing")
    H.same(FM.FarmPlayersMob(5), { skins = { n = 5, items = { ["8170"] = 1 } } }, "5 skins count, the corpses still from 20 (FRV-798)")
    H.eq(FM.FarmPlayersMob(3), nil, "a group's kills are no measure for one player")
    H.eq(FM.FarmPlayersMob(4), nil, "a mob it does not know")
end)

H.test("farm players: another layout, a missing or broken field or an error gives nothing and no error", function()
    local _, FM, env = Pass({}, {}, { players = {} })
    local mob
    env.DropTablesData.GetMob = function() return mob end
    local function Broken(change)
        mob = Counts(50, 40, 30, 600, { [4306] = { 10, 10 } }, { 12, { [8170] = { 9, 9 } } })
        change(mob, mob.buckets[1])
        local out = FM.FarmPlayersMob(1)
        return out and ((out.corpse and "corpse" or "") .. (out.skins and "skins" or "")) or "nothing"
    end
    H.eq(Broken(function() end), "corpseskins", "whole")
    H.eq(Broken(function(_, solo) solo.opened = nil end), "skins", "no looted corpses")
    H.eq(Broken(function(_, solo) solo.lootable = "40" end), "skins", "a text for a number")
    H.eq(Broken(function(_, solo) solo.money = nil end), "skins", "no money")
    H.eq(Broken(function(_, solo) solo.items = nil end), "skins", "no items")
    H.eq(Broken(function(_, solo) solo.items[4306] = 10 end), "skins", "an item that is a number")
    H.eq(Broken(function(_, solo) solo.items[4306].qty = {} end), "skins", "units that are none")
    H.eq(Broken(function(m) m.buckets = nil end), "skins", "no kills")
    H.eq(Broken(function(m) m.skins.skinned = nil end), "corpse", "no number of skins")
    H.eq(Broken(function(m) m.skins.items = {} end), "corpse", "skins that gave nothing")
    H.eq(Broken(function(m) m.buckets, m.skins = 1, 1 end), "nothing", "neither")
    mob = "a text"
    H.eq(FM.FarmPlayersMob(1), nil, "no table")
    env.DropTablesData.GetMob = function() error("broken") end
    H.eq(FM.FarmPlayersMob(1), nil, "an error in the other AddOn")
    H.same({ FM.FarmPlayersInstalled(), FM.FarmPlayersOn() }, { true, true }, "it is there")
    FM.GetSettings().farmDropTables = false
    H.same({ FM.FarmPlayersInstalled(), FM.FarmPlayersOn() }, { true, false }, "the setting")
    FM.GetSettings().farmDropTables = true
    env.DropTablesData.format = 2
    H.same({ FM.FarmPlayersInstalled(), FM.FarmPlayersOn(), FM.FarmPlayersMob(1) }, { false, false }, "another layout")
    env.DropTablesData = { format = 1 }
    H.eq(FM.FarmPlayersInstalled(), false, "no GetMob")
    env.DropTablesData = nil
    H.same({ FM.FarmPlayersInstalled(), FM.FarmPlayersOn(), FM.FarmPlayersMob(1) }, { false, false }, "not installed")
end)

H.test("farm players: the skins of a leather's mobs count together from 10, however few each has (FRV-798)", function()
    local _, FM, env = Pass({}, {}, { players = {} })
    local mobs = {
        [1] = Counts(9, 9, 9, 0, {}, { 5, { [15417] = { 5, 9 } } }), [2] = Counts(9, 9, 9, 0, {}, { 4, { [15417] = { 3, 7 }, [8170] = { 1, 2 } } }),
        [3] = Counts(9, 9, 9, 0, {}, { 2, {} }), [4] = Counts(9, 9, 9, 0, {}), [5] = { skins = { skinned = "7", items = {} } },
        [7] = Counts(9, 9, 9, 0, {}, { 12, {} }),
    }
    env.DropTablesData.GetMob = function(id) return mobs[id] end
    H.same(FM.FarmPlayersKind({ 1, 2, 3, 4, 5, 6 }), { n = 11, mobs = 3, items = { ["15417"] = 16, ["8170"] = 2 } },
        "11 skins of three mobs, the two that gave nothing counted; no skins, a broken field and an unknown mob add none")
    H.eq(FM.FarmPlayersKind({ 1, 2 }), nil, "9 are too few")
    H.eq(FM.FarmPlayersKind({ 7 }), nil, "12 that gave nothing say nothing")
    env.DropTablesData.format = 2
    H.eq(FM.FarmPlayersKind({ 1, 2, 3 }), nil, "another layout")
end)

-- An item's drops by group size: { [size] = { kills, lootable, opened, drops } } of item 4306
local function Dropper(name, buckets, maps)
    local mob = { name = name, maps = maps, buckets = {} }
    for size, b in pairs(buckets) do
        mob.buckets[size] = { kills = b[1], lootable = b[2], opened = b[3], money = {}, items = b[4] and { [4306] = { drops = b[4], qty = b[4] } } or {} }
    end
    return mob
end

H.test("farm players: an item's chance on every mob that dropped it, all group sizes together, from 20 corpses and 3 drops (FRV-799)", function()
    local _, FM, env = Pass({}, {}, { players = {} })
    local mobs = {
        [1] = Dropper("Rare Loot", { [1] = { 50, 50, 50, 1 }, [3] = { 50, 50, 50, 3 } }, { [15] = 20, [17] = 80 }),
        [2] = Dropper("Half Lootable", { [1] = { 200, 100, 40, 8 } }),
        [3] = Dropper("Two Drops", { [1] = { 100, 100, 100, 2 } }),
        [4] = Dropper("Few Corpses", { [1] = { 15, 15, 15, 3 } }),
        [5] = Dropper("Never", { [1] = { 100, 100, 100 } }),
        [6] = Dropper("Broken", { [1] = { 100, "100", 100, 50 } }),
        [7] = Dropper(nil, { [5] = { 20, 20, 20, 3 } }, { ["18"] = 5 }),
        [8] = "no table",
    }
    env.DropTablesData.mobs = mobs
    env.DropTablesData.GetMob = function(id) return mobs[id] end
    local out = {}
    for i, m in ipairs(FM.FarmPlayersItem("4306")) do
        out[i] = string.format("%s %s %d/%d %s %s", m.npc, tostring(m.name), m.drops, m.corpses, tostring(m.map), m.chance and string.format("%.3f", m.chance) or "-")
    end
    H.same(out, { "7 nil 3/20 18 0.150", "2 Half Lootable 8/40 nil 0.100", "1 Rare Loot 4/100 17 0.040", "4 Few Corpses 3/15 nil -",
        "3 Two Drops 2/100 nil -" }, "the likeliest first, then those with too few to say")
    H.same({ FM.DropChanceText(0.04), FM.DropChanceText(0.0004), FM.DropChanceText(0.8) }, { "1 in 25 kills", "1 in 2,500 kills", "nearly every kill" }, "in words")
    H.same(FM.FarmPlayersItem("99"), {}, "an item nobody saw drop")
    H.eq(#FM.FarmPlayersItem(4306), 5, "by its number too")
    FM.GetSettings().farmDropTables = false
    H.eq(FM.FarmPlayersItem("4306"), nil, "the setting off")
    FM.GetSettings().farmDropTables = true
    env.DropTablesData.format = 2
    H.eq(FM.FarmPlayersItem("4306"), nil, "another layout")
    env.DropTablesData = nil
    H.eq(FM.FarmPlayersItem("4306"), nil, "without the AddOn")
end)

H.test("farm players: the read over all mobs runs once, in slices, and draws the table when it is done (FRV-799)", function()
    local _, FM, env = Pass({}, {}, { players = {} })
    local mobs, asked = {}, 0
    for id = 1, 450 do mobs[id] = Dropper("Mob " .. id, { [1] = { 100, 100, 100, 4 } }) end
    env.DropTablesData.mobs = mobs
    env.DropTablesData.GetMob = function(id) asked = asked + 1 return mobs[id] end
    local frames, drawn, held = 0, 0, {}
    FM.RunSliced = function(list, perFrame, fn, done) -- a frame at a time, as without the client's clock
        for from = 1, #list, perFrame do
            held[#held + 1] = function()
                frames = frames + 1
                for i = from, math.min(#list, from + perFrame - 1) do fn(list[i], i) end
                if from + perFrame > #list then done() end
            end
        end
    end
    FM.RefreshTable = function() drawn = drawn + 1 end
    H.same({ FM.FarmPlayersItem(4306), FM.FarmPlayersItem(4306) }, {}, "nothing while it reads, and only one read")
    H.same({ #held, asked, drawn }, { 3, 0, 0 }, "450 mobs in three frames")
    for _, step in ipairs(held) do step() end
    H.same({ frames, asked, drawn }, { 3, 450, 1 }, "every mob once, then one drawing")
    H.eq(#FM.FarmPlayersItem(4306), 450, "now there")
    asked = 0
    FM.FarmPlayersItem(4306)
    H.same({ asked, #held }, { 0, 3 }, "kept for the session")
    -- a table that is not there, or an AddOn that fails, is nobody's drop and no error
    local _, other, there = Pass({}, {}, { players = {} })
    H.same(other.FarmPlayersItem(4306), {}, "no table of mobs")
    _, other, there = Pass({}, {}, { players = {} })
    there.DropTablesData.mobs = { [1] = mobs[1] }
    there.DropTablesData.GetMob = function() error("broken") end
    H.same(other.FarmPlayersItem(4306), {}, "an error in the other AddOn")
end)

H.test("farm pace of one mob: yours in the cells it was killed in, else the default, never over its spawn points (FRV-799)", function()
    local FM = Load()
    local farm = { mobs = { ["7"] = { el = 1 } }, cells = { [1420] = {
        ["1:1"] = { ["5"] = { k = 20, t = 900 }, ["6"] = { k = 25, t = 900 } }, ["9:9"] = { ["6"] = { k = 500, t = 900 } } },
        [1421] = { ["2:2"] = { ["5"] = { k = 5, t = 600 } } } } }
    local function Pace(...) return { FM.FarmMobPace(...) } end
    H.same(Pace(farm, 5, 0, 0), { 75, true, false }, "50 kills in 40 minutes, the other mob of its cell too")
    H.same(Pace(farm, 5, 0, 4), { 48, true, true }, "4 spawn points give 48 an hour")
    farm.cells[1421] = nil
    H.same(Pace(farm, 5, 0, 0), { 90, true, false }, "30 minutes are enough")
    farm.cells[1420]["1:1"]["6"].t = 899
    H.same(Pace(farm, 5, 0, 0), { 60, false, false }, "less are not: the default")
    H.same({ Pace(farm, 8, 1, 0), Pace(farm, 7, nil, 0), Pace(nil, 8, 0, 100) }, { { 25, false, false }, { 25, false, false }, { 60, false, false } },
        "an elite's default, by Questie or your log; without a log")
    H.same({ FM.FarmMobPace(farm, 5, 4, 0) }, {}, "a rare has none")
end)

H.test("farm skin source: other players' skins after 5 of your own and your skins of its kind, before every guess (FRV-699)", function()
    local FM = Load()
    H.same({ FM.FarmSkinSource(0, 0, false, nil, true, 12), FM.FarmSkinSource(4, 4, false, nil, false, 12),
        FM.FarmSkinSource(0, 0, true, 10, false, 12) }, { "players", "players", "players" }, "before the level's")
    H.same({ FM.FarmSkinSource(5, 0, false, nil, true, 12), FM.FarmSkinSource(0, 5, false, nil, true, 12),
        FM.FarmSkinSource(0, 0, true, 50, false, 12) }, { "ForeverArtisan", "your skins", "its kind" }, "your own first")
    H.eq(FM.FarmSkinSource(1, 0, false, nil, false, nil), "ForeverArtisan", "without them one skin counts, as before")
end)

H.test("farm skin source: other players' skins of a leather's mobs come after those of the mob itself, before its level's (FRV-798)", function()
    local FM = Load()
    H.eq(FM.FarmSkinSource(0, 0, true, 10, true, nil, 11), "players' kind", "before the level's")
    H.eq(FM.FarmSkinSource(4, 4, true, 10, false, nil, 11), "players' kind", "after too few of yours")
    H.eq(FM.FarmSkinSource(0, 0, true, 10, true, 5, 11), "players", "the mob's own first")
    H.same({ FM.FarmSkinSource(5, 0, true, 10, true, nil, 11), FM.FarmSkinSource(0, 5, true, 10, true, nil, 11),
        FM.FarmSkinSource(0, 0, true, 50, true, nil, 11) }, { "ForeverArtisan", "your skins", "its kind" }, "your own before")
    H.same({ FM.FarmSkinSource(0, 0, false, nil, true, nil, 11), FM.FarmSkinSource(0, 0, true, 10, true, nil, nil) },
        { "its level", "its level" }, "not for a mob outside a group, nor without a count of one")
end)

H.test("farm pass: three Devilsaurs with 5, 4 and 2 skins of other players: one its own, two the 11 together (FRV-798)", function()
    local world = {}
    for i = 1, 20 do world[i] = { i, i } end
    world = { [490] = world }
    local npcs = { [6498] = Npc("Devilsaur", nil, world), [6499] = Npc("Ironhide Devilsaur", nil, world), [6500] = Npc("Tyrant Devilsaur", nil, world),
        [70] = Npc("Plain Raptor", nil, world) }
    local drops = { [12808] = { [6498] = 60, [6499] = 60, [6500] = 60, [70] = 60 } }
    local function Rows(tyrant, ironhide, plain, opts)
        opts = opts or {}
        local function Of(n, units) return Counts(40, 40, 40, 0, { [12808] = { 20, 20 } }, { n, { [15417] = { n, units } } }) end
        opts.players = { [6500] = Of(tyrant, 10), [6499] = Of(ironhide, 7), [6498] = Of(plain, 5), [70] = Of(4, 9) }
        opts.vendor = { [15417] = 1100, [12808] = 100 }
        return Pass(npcs, drops, opts)
    end
    local rows = Rows(5, 4, 2)
    local tyrant, ironhide, plain = rows["Tyrant Devilsaur"], rows["Ironhide Devilsaur"], rows["Devilsaur"]
    H.same({ tyrant.skinSource, tyrant.skinN, tyrant.skinMobs, tyrant.skinLeft }, { "players", 5 }, "its own 5")
    Near(tyrant.skin, 2200, "2 leathers a skin")
    for _, row in ipairs({ ironhide, plain }) do
        H.same({ row.skinSource, row.skinN, row.skinMobs, row.skinLeather, row.worth }, { "players", 11, 3, "15417", "players" }, row.mobName .. ": the 11 together")
        H.eq(row.skinLeft, nil, row.mobName .. " names no leather as not counted")
        Near(row.skin, 2200, "22 leathers in 11 skins")
    end
    H.eq(rows["Plain Raptor"].skinSource, nil, "4 skins of a mob outside the groups count for nothing, whatever they gave")
    rows = Rows(4, 3, 2)
    for _, name in ipairs({ "Tyrant Devilsaur", "Ironhide Devilsaur", "Devilsaur" }) do
        H.same({ rows[name].skinSource, rows[name].skin }, { nil, 0 }, name .. ": 9 are too few")
        H.eq(rows[name].skinLeft and rows[name].skinLeft.key, "15417", name .. " names its leather")
    end
    H.same({ Rows(5, 4, 2, { format = 2 })["Devilsaur"].skinSource }, {}, "without the counts none either")
    -- 5 skins of your own first
    rows = Rows(5, 4, 2, { farm = { skinRepair = 1, mobs = { ["6498"] = { n = "Devilsaur", lv = 55, l = 5, k = 5, c = 0, s = 5, d = {}, sk = { ["15417"] = 5 } } } } })
    H.same({ rows["Devilsaur"].skinSource, rows["Ironhide Devilsaur"].skinSource, rows["Ironhide Devilsaur"].skinN }, { "your skins", "players", 11 }, "yours")
    -- the leather is asked for before the rows use its price, though no single mob of them has a count
    local _, _, env = Rows(4, 4, 3, { unloaded = { [15417] = true } })
    H.eq(env.requested[1], 15417, "its data is loaded")
end)

-- A scorpid nobody here killed, an ogre with 20 kills and one with 19, a beast with 3 skins of yours
local PLAYER_NPCS, PLAYER_DROPS, PLAYER_OPTS
do
    local world = {}
    for i = 1, 20 do world[i] = { i, i } end
    world = { [1377] = world }
    PLAYER_NPCS = { [11735] = Npc("Sand Scorpid", nil, world), [60] = Npc("Plain Ogre", nil, world), [61] = Npc("New Ogre", nil, world),
        [62] = Npc("Sand Wolf", nil, world) }
    -- 20401: a quest item Questie rates at 50%; 4306 cloth, which other players' counts know better
    PLAYER_DROPS = { [20401] = { [11735] = 50 }, [4306] = { [11735] = 1, [61] = 40 } }
    local function Own(n, kills, skins)
        return { n = n, lv = 55, l = kills, k = kills, c = kills * 100, s = skins or 0, d = { ["777"] = kills }, sk = skins and { ["8170"] = skins } or {} }
    end
    PLAYER_OPTS = { quest = { [20401] = true }, vendor = { [777] = 10, [20401] = 100, [4306] = 400, [8170] = 1000, [500] = 50000 },
        farm = { active = 1800, kills = 50, skinRepair = 1, mobs = { ["60"] = Own("Plain Ogre", 20), ["61"] = Own("New Ogre", 19),
            ["62"] = Own("Sand Wolf", 20, 3) } },
        players = {
            [11735] = Counts(100, 50, 40, 8000, { [4306] = { 20, 40 }, [500] = { 2, 2 } }, { 10, { [8170] = { 5, 10 } } }),
            [60] = Counts(100, 100, 100, 100000, {}), [61] = Counts(100, 100, 100, 100000, {}),
            [62] = Counts(100, 100, 100, 100000, {}, { 10, { [8170] = { 10, 30 } } }) } }
end

local function PlayersPass(change)
    local opts = {}
    for k, v in pairs(PLAYER_OPTS) do opts[k] = v end
    for k, v in pairs(change or {}) do opts[k] = v end
    return Pass(PLAYER_NPCS, PLAYER_DROPS, opts)
end

H.test("farm pass: a mob you never killed takes corpse and skin from other players' counts, with Questie's quest items (FRV-699)", function()
    local rows = PlayersPass()
    local scorpid = rows["Sand Scorpid"]
    H.same({ scorpid.dropSource, scorpid.dropCorpses, scorpid.coinsSource, scorpid.questItems }, { "players", 40, "players", 1 }, "the source")
    Near(scorpid.coins, 100, "200 copper a looted corpse, half of the kills left one")
    local rates = {}
    for _, part in ipairs(scorpid.parts) do rates[part.key] = part.rate end
    H.same(rates, { ["4306"] = 0.5, ["20401"] = 0.5 }, "their cloth, not Questie's 1%; the quest item at Questie's rate")
    Near(scorpid.items, 0.5 * 400 + 0.5 * 100, "what they are worth")
    H.same({ #scorpid.luckParts, scorpid.luckParts[1].key, scorpid.luckParts[1].rate }, { 1, "500", 0.025 }, "a drop seen twice is luck")
    H.same({ scorpid.loot, scorpid.lootKills }, { 0, nil }, "none of your average on top")
    H.same({ scorpid.skinSource, scorpid.skinN, scorpid.skin }, { "players", 10, 1000 }, "2 leathers in 2 skins")
    H.same({ scorpid.worth, scorpid.conf }, { "players", "players" }, "Conf.: Players")
    local ogre = rows["Plain Ogre"]
    H.same({ ogre.dropSource, ogre.coins, ogre.conf }, { "your kills", 100, "yours" }, "20 kills of yours keep their own")
    H.same({ rows["New Ogre"].dropSource, rows["New Ogre"].coins }, { "players", 1000 }, "19 do not")
    H.same({ rows["Sand Wolf"].dropSource, rows["Sand Wolf"].skinSource, rows["Sand Wolf"].skin, rows["Sand Wolf"].conf },
        { "your kills", "players", 3000, "players" }, "your drops, their skins until 5 of yours")
    H.eq(PlayersPass({ skill = 0 })["Sand Scorpid"].skinSource, nil, "no skin without Skinning")
end)

H.test("farm pass: items of other players' counts the client has not loaded are waited for, 8 seconds at most (FRV-699)", function()
    local all = PlayersPass()["Sand Scorpid"].items
    -- 4306 is also rated by Questie, so the pass has asked for its price before
    local rows, FM, env = PlayersPass({ unloaded = { [4306] = true, [8170] = true } })
    table.sort(env.requested)
    H.same(env.requested, { 4306, 8170 }, "each asked for once, none of the loaded ones")
    Near(rows["Sand Scorpid"].items, all, "their prices are in the row")
    H.eq(rows["Sand Scorpid"].skin, 1000, "the skin's too")
    H.eq(env.seconds < 1, true, "no longer than the answers take")
    H.eq(FM.farm.busy, false, "the pass is over")
    -- 4306 comes by itself after the pass asked for its price and before it waits: not asked for again, but its price is
    local early, _, came = PlayersPass({ unloaded = { [4306] = "asked", [8170] = true } })
    H.same(came.requested, { 8170 }, "one that came meanwhile needs no request")
    Near(early["Sand Scorpid"].items, all, "its price is in the row all the same")
    local never, _, late = PlayersPass({ unloaded = { [4306] = "never" } })
    Near(never["Sand Scorpid"].items, 0.5 * 100, "one without an answer counts nothing")
    H.eq(late.seconds >= 8 and late.seconds < 9, true, "after 8 seconds")
    local _, _, off = PlayersPass({ format = 2, unloaded = { [4306] = true, [500] = true } })
    H.same(off.requested, { 4306 }, "without the counts none of theirs, only what Questie rates (FRV-757)")
    local _, _, many = PlayersPass({ unloaded = {}, players = { [11735] = Counts(100, 100, 100, 0, (function()
        local items = {}
        for id = 1001, 1250 do items[id] = { 10, 10 } end
        return items
    end)()) } })
    H.same(many.requested, {}, "everything loaded: no request")
end)

-- The rows of a pass by mob: what a kill gives, its drops
local function Worth(FM)
    local out = {}
    for _, row in pairs(FM.farm.mobs) do out[row.mobName] = { row.perKill, Keys(row.parts) } end
    return out
end

-- 777 is a drop of your own kills, 20401 and 4306 are Questie's; no other AddOn's counts
H.test("farm pass: your own and Questie's drops the client had not loaded count in a second pass, the rows wait for none (FRV-757)", function()
    local function Late(unloaded, change)
        local opts = { format = 2, unloaded = unloaded, usual = {} }
        for k, v in pairs(change or {}) do opts[k] = v end
        local rowsAt
        local _, FM, env = PlayersPass(opts)
        local first, late, seconds = Worth(FM), FM.farm.late, env.seconds
        local runs, compute = 0, FM.ComputeFarm
        FM.ComputeFarm = function(...) runs = runs + 1 return compute(...) end
        FM.EnsureFarm()
        env.FlushTimers()
        FM.EnsureFarm()
        env.FlushTimers()
        table.sort(env.requested)
        return { first = first, late = late, seconds = seconds, runs = runs, last = Worth(FM), requested = env.requested, FM = FM }
    end
    local all = Late({})
    H.same({ all.late, all.runs, all.requested }, { nil, 0, {} }, "all loaded: one pass, no request")
    local r = Late({ [777] = true, [20401] = true })
    H.eq(r.first["Sand Scorpid"] == nil or r.first["Sand Scorpid"][1] < all.first["Sand Scorpid"][1], true, "the first pass counts them as nothing")
    H.same({ r.late, r.runs, r.requested }, { true, 1, { 777, 20401 } }, "each asked for once, one more pass")
    H.same(r.last, all.first, "which gives the rows of a pass with everything loaded")
    H.eq(r.FM.farm.late, nil, "and is the last word")
    -- loaded by the price's own question before the pass was over
    r = Late({ [777] = "asked", [20401] = "asked" })
    H.same({ r.late, r.runs, r.requested, r.last }, { true, 1, {}, all.first }, "no request, one more pass")
    -- what changes no row starts none
    r = Late({ [20401] = "never" })
    H.same({ r.late, r.runs, r.seconds >= 8 and r.seconds < 9 }, { nil, 0, true }, "no answer: no pass, not waited for longer than 8 seconds")
    r = Late({ [4306] = true }, { ah = { [4306] = 100000 } })
    H.same({ r.late, r.runs, r.requested }, { nil, 0, { 4306 } }, "the AH pays more than its vendor: the rows were right")
end)

H.test("farm pass: late items give a second pass with Auto-refresh off or their trigger ticked, else they wait (FRV-950)", function()
    for _, case in ipairs({ { "off", false, false, true }, { "on, ticked", true, true, true }, { "on, not ticked", true, false, false } }) do
        local _, FM, env = PlayersPass({ format = 2, unloaded = { [777] = true, [20401] = true }, usual = {} })
        H.eq(FM.farm.late, true, case[1] .. ": (late items)")
        H.AutoRefresh(FM, case[2])
        FM.GetSettings().tableAutoLate = case[3]
        local causes, Look = Causes(FM, env)
        Look()
        Look()
        H.same(causes, case[4] and { "late" } or {}, case[1] .. ": what it computes for")
        if not case[4] then
            H.eq(FM.FarmWaits(), "item data that came late", case[1] .. ": what waits")
            FM.ComputeFarm()
            env.FlushTimers()
        end
        H.same({ FM.farm.late, FM.FarmWaits() }, {}, case[1] .. ": then none is late")
    end
end)

H.test("farm pass: Questie ready after the pass gives a second one with Auto-refresh off or the trigger of late data ticked, else it waits (FRV-950)", function()
    local list = {}
    for i = 1, 10 do list[i] = { 10 + i / 10, 50 } end
    for _, case in ipairs({ { "off", false, false, true }, { "on, ticked", true, true, true }, { "on, not ticked", true, false, false } }) do
        local npcs = {}
        local _, FM = Pass(npcs, { [12808] = { [230001] = 40 } }, { sizes = { [616] = { 1234, 2000, 2000 } } })
        local env = getfenv(FM.EnsureFarm)
        H.AutoRefresh(FM, case[2])
        FM.GetSettings().tableAutoLate = case[3]
        local causes, Look = Causes(FM, env)
        Look()
        H.same({ causes, FM.FarmWaits() }, { {} }, case[1] .. ": Questie still reads")
        npcs[230001] = Npc("Fel Beast", nil, { [616] = list })
        H.eq(FM.FarmWaits(), not case[4] and "Questie has read its data" or nil, case[1] .. ": what waits once it is ready")
        Look()
        H.same(causes, case[4] and { "questie" } or {}, case[1] .. ": what it computes for")
        if not case[4] then
            FM.ComputeFarm()
            env.FlushTimers()
        end
        H.same({ #FM.farm.rows, FM.farm.early, FM.FarmWaits() }, { 1, false }, case[1] .. ": then with its area")
    end
end)

H.test("farm pass: an item the pass waits for itself is late too for the mobs valued before that wait (FRV-757)", function()
    -- first and last rows of a pass and of the ones the open tab adds, against a pass with all loaded
    local function Check(pass, name, what)
        local _, all = pass({})
        local _, FM, env = pass({ [4306] = true })
        local first = Worth(FM)[name]
        H.same({ #env.requested, FM.farm.late }, { 1, true }, what .. ": asked for once, its answer changes a row")
        H.eq((first and first[1] or 0) < Worth(all)[name][1], true, what .. ": the mob lacks it at first")
        FM.EnsureFarm()
        env.FlushTimers()
        H.same({ Worth(FM), FM.farm.late, #env.requested }, { Worth(all), nil, 1 }, what .. ": then as with everything loaded")
    end
    -- other players' counts wait for the cloth, an ogre without counts has it from Questie
    local npcs, drops = {}, { [20401] = PLAYER_DROPS[20401], [4306] = { [11735] = 1, [61] = 40, [63] = 40 } }
    for id, npc in pairs(PLAYER_NPCS) do npcs[id] = npc end
    local world = {}
    for i = 1, 20 do world[i] = { i, i } end
    npcs[63] = Npc("Quiet Ogre", nil, { [1377] = world })
    Check(function(unloaded)
        local opts = { unloaded = unloaded }
        for k, v in pairs(PLAYER_OPTS) do opts[k] = v end
        return Pass(npcs, drops, opts)
    end, "Quiet Ogre", "players' counts")
    -- your dungeon runs wait for it, last of all
    local runs = { { t = 1000, s = 720, c = 0, d = { ["4306"] = 4 } }, { t = 5000, s = 720, c = 0, d = { ["4306"] = 4 } } }
    Check(function(unloaded)
        return Pass({ [63] = npcs[63] }, { [4306] = { [63] = 40 } }, { vendor = { [4306] = 100 }, filters = { farmDungeons = true },
            runs = { Tester = { done = { [329] = { n = "Stratholme", l = runs } } } }, unloaded = unloaded })
    end, "Quiet Ogre", "dungeon runs")
end)

H.test("farm pass: Refresh while the late items load leaves no second pass behind, and the areas are read anew (FRV-757)", function()
    local function Around(x)
        local list = {}
        for i = 1, 10 do list[i] = { x + i / 10, 50 } end
        return { [616] = list }
    end
    -- a quest giver's mob is in the areas only because Questie rates a drop worth something for it
    local npcs = { [230001] = Npc("Fel Beast", nil, Around(10)), [230002] = Npc("Named Fel Beast", nil, Around(60), { questStarts = { 1 } }) }
    local drops = { [12808] = { [230001] = 40 }, [12809] = { [230002] = 50 } }
    local unloaded = { [12809] = true }
    local _, FM, env = Pass(npcs, drops, { sizes = { [616] = { 1234, 2000, 2000 } }, unloaded = unloaded })
    H.same({ #FM.farm.rows, FM.farm.late }, { 1, true }, "the named one is missing")
    FM.EnsureFarm()
    env.FlushTimers()
    H.same({ #FM.farm.rows, FM.farm.late }, { 2, nil }, "with its drop's price it has its area: the ones read before were not kept")
    unloaded[12809] = true
    FM.ComputeFarm()
    unloaded[12809] = nil -- it came by itself
    FM.ComputeFarm()
    env.FlushTimers()
    H.same({ #FM.farm.rows, FM.farm.late, FM.farm.busy }, { 2, nil, false }, "a newer pass counted it: nothing waits")
end)

H.test("farm pass: a drop of other players' counts that falls less than once an hour is luck (FRV-699)", function()
    -- 100 kills an hour: 3 of 400 corpses are 0.75 an hour, 5 of them 1.25
    local scorpid = PlayersPass({ players = { [11735] = Counts(400, 400, 400, 0, { [500] = { 3, 3 }, [4306] = { 5, 5 } }) } })["Sand Scorpid"]
    H.same({ #scorpid.luckParts, scorpid.luckParts[1].key }, { 1, "500" }, "the rarer one")
    H.eq(scorpid.parts[1].key, "20401", "the quest item ...")
    H.eq(scorpid.parts[2].key, "4306", "... and the one more common than once an hour are in Gold/h")
end)

H.test("farm pass: without the counts, with another layout or the setting off the rows are the estimates as before (FRV-699)", function()
    local function Sum(rows)
        local out = {}
        for _, name in ipairs({ "Sand Scorpid", "Plain Ogre", "New Ogre", "Sand Wolf" }) do
            local r = rows[name]
            out[#out + 1] = string.format("%s %s %s %s %.2f %.2f", name, r.dropSource, tostring(r.skinSource), r.conf, r.perKill, r.luck)
        end
        return table.concat(out, "; ")
    end
    local rows, plain, env = Pass(PLAYER_NPCS, PLAYER_DROPS, (function()
        local opts = {}
        for k, v in pairs(PLAYER_OPTS) do opts[k] = v end
        opts.players = nil
        return opts
    end)())
    local before = Sum(rows)
    H.eq(rows["Sand Scorpid"].dropSource, "Questie", "Questie's rates")
    H.eq(Sum((PlayersPass({ format = 2 }))), before, "another layout")
    H.eq(Sum((PlayersPass({ players = {} }))), before, "a mob they do not know")
    H.eq(Sum((PlayersPass({ getMob = function() error("broken") end }))), before, "an error in the other AddOn")
    H.eq(Sum((PlayersPass({ players = { [11735] = { buckets = { [1] = { kills = 100 } } } } }))), before, "missing fields")
    H.same({ plain.FarmWaits(), env.DropTablesData }, {}, "nothing waits")
    -- the setting: a change waits for Refresh (FRV-673)
    local _, FM = PlayersPass()
    FM.AutoRefresh = function() return true end
    H.eq(FM.FarmWaits(), nil, "nothing changed")
    FM.GetSettings().farmDropTables = false
    H.eq(FM.FarmWaits(), "settings changed", "switched off: it waits")
    FM.ComputeFarm()
    local off = {}
    for _, row in pairs(FM.farm.mobs) do off[row.mobName] = row end
    H.eq(Sum(off), before, "off: as without the AddOn")
    H.eq(FM.FarmWaits(), nil, "and nothing waits any more")
end)

H.test("farm tooltip: other players' corpses and skins with their numbers, once the credit (FRV-699)", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua",
        "trade/Places.lua", "trade/Legacy.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/",
        "trade/FarmPlayers.lua", "trade/FarmAreas.lua", "trade/FarmQuestie.lua", "trade/Farm.lua", H.MARKET_TABLE })
    FM.InitializeSavedData()
    local CREDIT = "Drop chances from Forever Drop Tables, CC BY-SA 4.0"
    local function Text(r)
        local out = {}
        for i, line in ipairs(FM.TableUI.RowLines({ farm = true }, r)) do
            out[i] = (line.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        end
        return table.concat(out, "\n")
    end
    local function Has(text, part, what) H.eq(text:find(part, 1, true) ~= nil, true, what .. ": " .. text) end
    local mob = { npc = 11735, mobName = "Sand Scorpid", minL = 54, maxL = 56, zone = "Silithus", conf = "players", worth = "players",
        dropSource = "players", dropCorpses = 79, questItems = 1, coinsSource = "players", kills = 0, kph = 60, gph = 60000, perKill = 1000,
        coins = 0, items = 500, loot = 0, parts = {}, skin = 500, skinSource = "players", skinN = 17, skinKey = "8170", luck = 0, luckKill = 0,
        luckParts = {}, skinParts = { { key = "8170", rate = 0.5, value = 1000, per = 500 } }, paceOwn = true }
    local own = Text(mob)
    Has(own, "Confidence:  Players", "Conf.'s word")
    Has(own, "as the drops from 79 corpses of other players, quest items at Questie's rates", "the corpses")
    Has(own, "17 skins of other players", "the skins")
    local _, n = own:gsub(CREDIT:gsub("%p", "%%%0"), "")
    H.eq(n, 1, "the credit once")
    local area = { area = true, id = "1377:11735", zoneId = 1377, zone = "Silithus", place = "north", mainMob = "Sand Scorpid",
        mobName = "north, Sand Scorpid", x = 50, y = 20, minL = 54, maxL = 56, perKill = 1000, kph = 60, gph = 60000, conf = "players",
        worth = "players", killed = 1, spots = 1, centres = {}, luck = 0, paceOwn = true,
        mobs = { { npc = 11735, name = "Sand Scorpid", n = 10, share = 1, killed = true, row = mob } } }
    local text = Text(area)
    Has(text, "(79 corpses of other players, quest items at Questie's rates)", "an area's mob")
    Has(text, "(17 skins of other players)", "and its skin")
    Has(text, "Confidence:  Players  other players' drops, until 20 kills of yours; other players' skins, until 5 of yours", "why")
    Has(text, CREDIT, "the credit")
    -- FRV-798: the skins of every mob known for the leather
    mob.skinN, mob.skinMobs, mob.skinLeather = 11, 3, "15417"
    FM.R().names["15417"] = "Devilsaur Leather"
    Has(Text(mob), "11 skins of other players on the 3 mobs known for Devilsaur Leather", "a leather's mobs together")
    Has(Text(area), "(11 skins of other players on the 3 mobs known for Devilsaur Leather)", "in an area too")
    Has(Text(area), CREDIT, "with the credit")
    mob.dropSource, mob.skinSource, mob.coinsSource = "your kills", "your skins", "your kills"
    H.eq(Text(area):find("Forever Drop Tables", 1, true), nil, "none without their numbers")
end)

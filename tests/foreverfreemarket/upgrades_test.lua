-- ForeverFreeMarket trade/Upgrades.lua: the gear of the latest snapshot a character can wear, scored live by Pawn
-- (FRV-202, with the maintainer's change of 2026-11-25 for FRV-205: every visible scale's result is kept). Rules:
--   * candidates: one per gear item and bonus key of the latest snapshot, its cheapest listing that can still run
--     (snapshot age up to 30 min / 2 h / 12 h / 48 h for time-left band 0 / 1 / 2 / 3); never trinkets, shirts,
--     tabards, bags, quivers, ammo; none while the snapshot has no gear data
--   * wearable: Pawn's CanEquip == false, CanUseItem false at or under the character's level and a unique item it
--     wears drop a row; an item above its level stays with tooHigh
--   * score: one PawnIsItemAnUpgrade call, every visible scale kept: pct (a fraction), empty (PercentUpgrade at
--     PawnBigUpgradeThreshold: nothing worn, or with old = 0 worn gear worth nothing, FRV-884), replaces, value (PawnGetSingleValueFromItem's second return) and gain (value for an
--     empty slot, else value * pct / (1 + pct)); no entry = no row; no item data of Pawn = again a second later, 5 times
--   * loading (FRV-571, FRV-572): an item's required level and rarity are kept in the saved data (FM.GearInfo); a row whose
--     item's are outside the filter is not loaded; an item the client does not have is asked for once, read when its event
--     comes, asked for again after 10 s and given up after 30 s of silence; a later answer is still taken
--   * the scale in use: the one asked for when Pawn shows it, else the first visible; switching it scores nothing again
--   * the session's results go on an equipment change, a level-up and Pawn's PawnResetTooltips (each bumps
--     FM.upgradesVersion); a new snapshot keeps the scores of the ids it still lists
--   * Cost-Benefit: typical = the median price; cbRaw = gain / (price + typical); cb = a whole % of the best (1 at least)
--   * without Pawn everything loads and nothing errors; no Pawn global is read at file load

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua" }

-- The client's item data: id -> { name, quality, minLevel, equipLoc, unique, usable = false }
local ITEMS = {
    [15638] = { name = "Formidable Shoulder Pads", quality = 2, minLevel = 40, equipLoc = "INVTYPE_SHOULDER" },
    [7542] = { name = "Champion's Greaves", quality = 2, minLevel = 38, equipLoc = "INVTYPE_FEET" },
    [11118] = { name = "Archaedic Stone", quality = 2, minLevel = 40, equipLoc = "INVTYPE_FINGER" },
    [13128] = { name = "High Bergg Helm", quality = 3, minLevel = 52, equipLoc = "INVTYPE_HEAD" },
    [9999] = { name = "Some Mace", quality = 2, minLevel = 30, equipLoc = "INVTYPE_WEAPON" },
    [8888] = { name = "Class Robe", quality = 2, minLevel = 30, equipLoc = "INVTYPE_CHEST", usable = false },
    [7777] = { name = "Unique Band", quality = 3, minLevel = 30, equipLoc = "INVTYPE_FINGER", unique = true },
    [2246] = { name = "Myrmidon's Signet", quality = 3, minLevel = 30, equipLoc = "INVTYPE_TRINKET" },
    [2576] = { name = "White Linen Shirt", quality = 1, minLevel = 1, equipLoc = "INVTYPE_BODY" },
    [5976] = { name = "Guild Tabard", quality = 1, minLevel = 1, equipLoc = "INVTYPE_TABARD" },
    [4500] = { name = "Traveler's Backpack", quality = 1, minLevel = 1, equipLoc = "INVTYPE_BAG" },
}

-- Timers that follow the test clock: env.Run() runs every timer due, also the ones they start
local function Timers(env)
    local queue = {}
    env.C_Timer.After = function(delay, fn) queue[#queue + 1] = { at = env.clock + (delay or 0), fn = fn } end
    function env.Run()
        for _ = 1, 10000 do
            local due
            for i, t in ipairs(queue) do
                if t.at <= env.clock then
                    due = table.remove(queue, i)
                    break
                end
            end
            if not due then return end
            due.fn()
        end
        error("timers keep queueing new timers")
    end
end

-- pawn = { ready, scales = { { Name, LocalizedName, IsVisible } }, data[id] = Pawn's item table or nil }
local function StubPawn(env, pawn)
    pawn.calls = 0
    env.PawnBigUpgradeThreshold = 100
    env.PawnIsReady = function() return pawn.ready ~= false end
    env.PawnGetAllScalesEx = function() return pawn.scales end
    env.PawnGetItemData = function(link)
        pawn.calls = pawn.calls + 1
        local id = tonumber(link:match("item:(%d+)"))
        local data = pawn.data[id]
        if type(data) == "function" then return data() end
        return data
    end
    env.PawnIsItemAnUpgrade = function(item) return item.upgrades end
    env.PawnGetSingleValueFromItem = function(item, scale)
        local v = item.values and item.values[scale]
        return v and v + 1, v -- the enchanted value first, the unenchanted one second
    end
    env.PawnResetTooltips = function() end
    return pawn
end

local MM, BM, SV = '"Classic":HUNTER2', '"Classic":HUNTER1', '"Classic":HUNTER3'
local function Scales(visible)
    local list = {}
    for _, s in ipairs({ { MM, "Hunter: Marksmanship" }, { BM, "Hunter: Beast Mastery" }, { SV, "Hunter: Survival" } }) do
        list[#list + 1] = { Name = s[1], LocalizedName = s[2], IsVisible = visible[s[1]] or false }
    end
    -- Pawn sorts the visible ones first
    table.sort(list, function(a, b)
        if a.IsVisible ~= b.IsVisible then return a.IsVisible end
        return a.Name > b.Name
    end)
    return list
end

-- db: the saved data of an earlier session; build: the client's
local function Load(pawn, db, build)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.ForeverMarketDB = db
    env.GetBuildInfo = function() return "1.60.1", build or "71427", "Dec 14 2026", 16001 end
    FM.InitializeSavedData()
    FM.R()
    FM.ItemStacks = function() return false end
    FM.IsGear = function(key) return ITEMS[tonumber(key)] ~= nil end -- trade/sources/ reads the client
    env.clock = FM.EPOCH + 100000 * 60
    Timers(env)
    env.UnitLevel = function() return env.level or 44 end
    env.worn = {}
    env.GetInventoryItemID = function(_, slot) return env.worn[slot] end
    env.C_Item = {
        GetItemInfoInstant = function(id)
            local item = ITEMS[tonumber(id)]
            if not item then return nil end
            return id, "Armor", "Misc", item.equipLoc, 0, 4, 0
        end,
        GetItemInfo = function(itemString)
            local id = tonumber(itemString:match("item:(%d+)"))
            local item = ITEMS[id]
            env.infoCalls = (env.infoCalls or 0) + 1
            if not item or (env.notLoaded and env.notLoaded[id]) then return nil end
            local own = item.variants and item.variants[FM.GearBonusKey(FM.GearVariant(itemString))]
            if own then
                return item.name, "|cff1eff00|H" .. itemString .. "|h[" .. item.name .. "]|h|r", own.quality, 40, own.minLevel
            end
            return item.name, "|cff1eff00|H" .. itemString .. "|h[" .. item.name .. "]|h|r", item.quality, 40, item.minLevel
        end,
        RequestLoadItemDataByID = function(id)
            env.requested = env.requested or {}
            env.requested[#env.requested + 1] = id
        end,
        GetItemUniquenessByID = function(id) return ITEMS[id] and ITEMS[id].unique or false end,
    }
    env.C_PlayerInfo = { CanUseItem = function(id) return not (ITEMS[id] and ITEMS[id].usable == false) end }
    if pawn then StubPawn(env, pawn) end
    -- the AddOn's own frame for its events, then the files under test
    for _, file in ipairs({ "Upgrades", "CostBenefit" }) do
        local chunk = assert(loadfile("addons/ForeverFreeMarket/trade/" .. file .. ".lua"))
        setfenv(chunk, env)
        chunk("ForeverFreeMarket", FM)
    end
    return FM, env
end

-- The latest snapshot: gear[key] entries and plain fingerprints, minutes old
local function Snapshot(FM, env, minutesOld, fp, gear)
    FM.R().last = { t = env.clock - minutesOld * 60, fp = fp, source = "fm", gear = gear }
end

-- Pawn's item table of an upgrade: upgrades = { [scale] = PercentUpgrade }, values = { [scale] = value }
local function Upgrade(upgrades, values, canEquip)
    local list = {}
    for scale, pct in pairs(upgrades) do
        list[#list + 1] = { ScaleName = scale, LocalizedScaleName = scale, PercentUpgrade = pct,
            ExistingItemLink = pct < 100 and "old" or nil }
    end
    return { upgrades = #list > 0 and list or nil, values = values, CanEquip = canEquip ~= false }
end

local function Ids(rows)
    local ids = {}
    for i, row in ipairs(rows) do ids[i] = row.id end
    table.sort(ids)
    return table.concat(ids, " ")
end

local function Find(rows, id)
    for _, row in ipairs(rows) do if row.id == id then return row end end
end

local function Near(actual, expected, what)
    H.eq(math.abs(actual - expected) < 1e-9, true, string.format("%s: expected %s, got %s", what, expected, tostring(actual)))
end

H.test("upgrades: Cost-Benefit of the ticket's rows", function()
    local FM = Load(nil)
    local rows = {}
    for _, r in ipairs({ { 6000, 9.0 }, { 28900, 12.0 }, { 110000, 19.8 }, { 11500, 4.5 }, { 28000, 4.8 }, { 12099, 2.2 },
        { 860000, 18.0 }, { 1400, 0.4 } }) do
        rows[#rows + 1] = { price = r[1], gain = r[2] }
    end
    H.eq(FM.CostBenefit(rows), 20050, "typical: the median price, rounded")
    local cb = {}
    for i, row in ipairs(rows) do cb[i] = row.cb end
    H.eq(table.concat(cb, " "), "100 71 44 41 29 20 6 5", "Cost-Benefit")
    rows[#rows + 1] = { price = 200, gain = 0.6 }
    H.eq(FM.CostBenefit(rows), 12099, "one more row: another median")
    H.eq(rows[1].cb, 100, "the first row stays the best")
    H.eq(rows[9].cb, 10, "the new row")
    H.eq(FM.CostBenefit({}), nil, "no rows")
    local tiny = { { price = 100, gain = 10 }, { price = 100000000, gain = 0.01 }, { price = 100, gain = 0 } }
    FM.CostBenefit(tiny)
    H.eq(tiny[2].cb, 1, "a row above 0 is at least 1")
    H.eq(tiny[3].cb, 0, "no gain, 0")
end)

H.test("upgrades: the scale in use, or why there is none, without errors", function()
    local FM, env = Load(nil)
    local name, why = FM.UpgradeScale()
    H.eq(name, nil, "no Pawn: no scale")
    H.eq(why, "nopawn", "Pawn is not loaded")
    H.eq(FM.UpgradeScore({ link = "item:15638" }), nil, "nothing to score with")
    local pawn = StubPawn(env, { ready = false, scales = Scales({ [MM] = true }), data = {} })
    name, why = FM.UpgradeScale()
    H.eq(why, "notready", "before PawnIsReady()")
    pawn.ready = true
    pawn.scales = Scales({})
    name, why = FM.UpgradeScale()
    H.eq(why, "noscale", "no visible scale")
    pawn.scales = Scales({ [MM] = true, [BM] = true })
    local localized
    name, localized = FM.UpgradeScale()
    H.eq(name, MM, "the first visible scale")
    H.eq(localized, "Hunter: Marksmanship", "by its localized name")
    H.eq(FM.UpgradeScale(BM), BM, "the one asked for when Pawn shows it")
    H.eq(FM.UpgradeScale(SV), MM, "else the first visible one")
end)

H.test("upgrades: Pawn's score of a row: pct, empty slot, gain, no entry", function()
    local pawn = { scales = Scales({ [MM] = true, [BM] = true }), data = {} }
    local FM = Load(pawn)
    pawn.data[11118] = Upgrade({ [MM] = 0.40 }, { [MM] = 16.8 })
    local ring = { link = "item:11118" }
    H.eq(FM.UpgradeScore(ring), true, "an upgrade")
    Near(ring.pct, 0.40, "pct")
    Near(ring.gain, 4.8, "the ring's gain: 16.8 x 0.4 / 1.4")
    Near(ring.value, 16.8, "the unenchanted value")
    H.eq(ring.replaces, "old", "what it replaces")
    H.eq(ring.empty, nil, "a slot with an item")
    pawn.data[15638] = Upgrade({ [MM] = 100 }, { [MM] = 22.5 })
    local shoulders = { link = "item:15638" }
    H.eq(FM.UpgradeScore(shoulders), true, "an empty slot is an upgrade")
    H.eq(shoulders.empty, true, "empty")
    H.eq(shoulders.pct, nil, "no %")
    Near(shoulders.gain, 22.5, "the gain is the whole value")
    pawn.data[7542] = Upgrade({}, { [MM] = 10 })
    H.eq(FM.UpgradeScore({ link = "item:7542" }), false, "no entry: no upgrade")
    pawn.data[9999] = Upgrade({ [MM] = 0.2 }, { [MM] = 10 }, false)
    H.eq(FM.UpgradeScore({ link = "item:9999" }), false, "CanEquip false: none")
    H.eq(FM.UpgradeScore({ link = "item:13128" }), nil, "no item data yet: later")
    -- an upgrade only for a scale that is not the one in use
    pawn.data[13128] = Upgrade({ [BM] = 0.1 }, { [BM] = 30 })
    local helm = { link = "item:13128" }
    H.eq(FM.UpgradeScore(helm), true, "an upgrade for a visible scale")
    H.eq(helm.pct, nil, "the scale in use has nothing for it")
    Near(helm.scores[BM].pct, 0.1, "the other scale's result is kept")
end)

-- FRV-884: worn gear worth nothing on the scale is no empty slot. Pawn's two ways to say it: against the gear you wear its
-- % is (value - 0) / 0.0000000001 with the item's link; with its upgrade tracking on such gear is left out of its list, so
-- it answers PawnBigUpgradeThreshold without a link, as for a slot with nothing in it
H.test("upgrades: worn gear worth nothing on the scale is told from an empty slot, in every slot (FRV-884)", function()
    local pawn = { scales = Scales({ [MM] = true }), data = {} }
    local FM, env = Load(pawn)
    env.GetInventoryItemLink = function(_, slot) return env.worn[slot] and ("item:" .. env.worn[slot]) or nil end
    for _, id in ipairs({ 501, 502, 503 }) do pawn.data[id] = { values = { [MM] = id == 503 and 10 or 0 }, CanEquip = true } end
    local function Ring(tracking, equipLoc)
        local pct = tracking and 100 or 79.9 / 0.0000000001
        pawn.data[11118] = { values = { [MM] = 79.9 }, CanEquip = true, upgrades = { { ScaleName = MM, PercentUpgrade = pct,
            ExistingItemLink = not tracking and "item:501" or nil } } }
        FM.ResetUpgrades() -- what is worn is read again
        local row = { link = "item:11118", equipLoc = equipLoc or "INVTYPE_FINGER" }
        return FM.UpgradeScore(row), row
    end
    for _, tracking in ipairs({ false, true }) do
        local how = tracking and "tracking on: " or "tracking off: "
        env.worn = { [11] = 501, [12] = 502, [1] = 501 }
        for _, equipLoc in ipairs({ "INVTYPE_FINGER", "INVTYPE_HEAD" }) do
            local up, row = Ring(tracking, equipLoc)
            H.same({ up, row.empty, row.old, row.pct, row.replaces, row.gain }, { true, true, 0, nil, "item:501", 79.9 },
                how .. equipLoc .. ": no %, all its points, over the worn item")
        end
    end
    -- one ring slot empty, both empty, an empty head
    for _, worn in ipairs({ { [11] = 501 }, { [12] = 503 }, {} }) do
        env.worn = worn
        local up, row = Ring(true)
        H.same({ up, row.empty, row.old, row.replaces, row.gain }, { true, true, nil, nil, 79.9 }, "an empty ring slot")
    end
    local _, head = Ring(true, "INVTYPE_HEAD")
    H.same({ head.empty, head.old }, { true, nil }, "an empty head slot")
    -- tracking on, a good ring and a worthless one: the worthless one goes
    env.worn = { [11] = 503, [12] = 502 }
    local _, ring = Ring(true)
    H.same({ ring.empty, ring.old, ring.replaces }, { true, 0, "item:502" }, "the ring worth nothing is the one replaced")
    -- tracking on, a one-hander against two worn weapons with points: Pawn answers its threshold without an item for
    -- any of them, so the weaker weapon's points decide
    local function Axe(value)
        pawn.data[601] = { values = { [MM] = value }, CanEquip = true,
            upgrades = { { ScaleName = MM, PercentUpgrade = 100 } } }
        FM.ResetUpgrades()
        local row = { link = "item:601", equipLoc = "INVTYPE_WEAPON" }
        return FM.UpgradeScore(row), row
    end
    pawn.data[504] = { values = { [MM] = 50 }, CanEquip = true }
    pawn.data[505] = { values = { [MM] = 40 }, CanEquip = true }
    local kept = env.worn
    env.worn = { [16] = 504, [17] = 505 }
    local up, axe = Axe(45)
    H.same({ up, axe.empty, axe.old, axe.replaces, axe.gain }, { true, nil, nil, "item:505", 5 }, "45 points over 40: a %")
    Near(axe.pct, 0.125, "its %")
    up, axe = Axe(10)
    H.eq(up, false, "10 points over 40: no upgrade")
    Near(axe.worse[MM].pct, -0.75, "the worse entry's %")
    env.worn = { [16] = 504 }
    up, axe = Axe(10)
    H.same({ up, axe.empty, axe.old }, { true, true, nil }, "the off hand is empty")
    -- tracking off, a ring worth next to nothing is not worth nothing
    env.worn = { [11] = 506, [12] = 506 }
    pawn.data[506] = { values = { [MM] = 0.1 }, CanEquip = true }
    pawn.data[11118] = { values = { [MM] = 79.9 }, CanEquip = true, upgrades = { { ScaleName = MM, PercentUpgrade = 798,
        ExistingItemLink = "item:506" } } }
    FM.ResetUpgrades()
    local loop = { link = "item:11118", equipLoc = "INVTYPE_FINGER" }
    H.same({ FM.UpgradeScore(loop), loop.empty, loop.old }, { true, nil, nil }, "0.1 points: a %")
    Near(loop.pct, 798, "its %")
    env.worn = kept
    -- Pawn has not read what is worn yet: no answer now
    pawn.data[502] = nil
    H.eq(Ring(true), nil, "asked again later")
end)

-- A snapshot of the items above, each one listing; returns the rows the tab gets for the scale
local function Score(FM, env, filter)
    H.eq(FM.EnsureUpgrades(filter or {}), true, "the work starts")
    env.Run()
    H.eq(FM.UpgradesBusy(), false, "the work is done")
    return FM.UpgradeRows(filter or {})
end

-- FRV-564: what a scoring run took (core/Timing.lua, /ffm perf; the other records in perf_test.lua)
H.test("upgrades: a scoring run leaves its record: rows, item data, what Pawn and the client took", function()
    local pawn = { scales = Scales({ [MM] = true }), data = {} }
    local FM, env = Load(pawn)
    for id in pairs(ITEMS) do pawn.data[id] = Upgrade({ [MM] = 0.2 }, { [MM] = 10 }) end
    local ms = 0 -- a made-up clock: 3 ms per look at Pawn's item, 2 ms per item asked of the client
    env.debugprofilestop = function() return ms end
    local getData, getInfo = env.PawnGetItemData, env.C_Item.GetItemInfo
    env.PawnGetItemData = function(...) ms = ms + 3 return getData(...) end
    env.C_Item.GetItemInfo = function(...) ms = ms + 2 return getInfo(...) end
    env.notLoaded = { [7542] = true, [11118] = true } -- one that loads a little later, one that never does
    env.C_Item.RequestLoadItemDataByID = function(id)
        if id == 7542 then env.C_Timer.After(1, function() env.notLoaded[7542] = nil end) end
    end
    local fp = {}
    for _, id in ipairs({ 15638, 7542, 11118, 13128 }) do fp[tostring(id)] = "?:1:" .. FM.Enc(10000 + id) .. ":2" end
    Snapshot(FM, env, 1, fp, {})
    H.eq(FM.EnsureUpgrades({ maxLevel = 44 }), true, "the work starts")
    local start = env.clock
    for _ = 1, 400 do -- the retries of the item that never loads
        env.Run()
        if not FM.UpgradesBusy() then break end
        env.clock = env.clock + 1
    end
    H.eq(FM.UpgradesBusy(), false, "done")
    H.eq(#FM.TimingRecords(), 1, "one record")
    local record = FM.TimingLast("upgrades")
    local c = record.count
    H.same({ c.rows, c.inside, c.asked, c.loaded, c.nodata, c.scored }, { 4, 2, 2, 3, 1, 2 },
        "4 rows, the helm's level out of the filter; two asked for, one of them without data; the two inside scored")
    H.eq(c.infoms, c.info * 2, "the client's calls and their time")
    H.same({ c.pawn >= 2, c.pawnms }, { true, 6 }, "Pawn's: 3 ms for each of the two rows")
    H.same({ record.work, record.wall }, { c.infoms + c.pawnms, env.clock - start }, "all of its work, from its start to its end")
    H.eq(record.frames > 2 and record.longest <= record.work, true, "its frames")
    local lines = table.concat(FM.TimingLines(), "\n")
    H.eq(lines:find("Last scoring run of Upgrades, %d%d:%d%d %(version 0.0.0%-test%): 4 rows, 2 inside the filters") ~= nil, true, lines)
    H.eq(lines:find("  Pawn: 2 rows scored, " .. c.pawn .. " calls in 6 ms, 3 ms a row", 1, true) ~= nil, true, lines)
    H.same({ record.why, record.dropped, c.rescored, c.scales }, { "tab", "", nil, 1 }, "the tab opened, no row had a score before (FRV-866)")
    H.eq(lines:find("  Started by: the tab opened; 0 of the rows had a score before; 1 scale a row", 1, true) ~= nil, true, lines)
    -- your gear and Pawn's scales changed: the scores are dropped at the next Refresh, each row is scored again
    H.AutoRefresh(FM, false)
    env.FireEvent("PLAYER_LOGIN") -- (Pawn's reset is hooked)
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 3, true)
    env.PawnResetTooltips()
    H.eq(#FM.TimingRecords(), 1, "(both wait for Refresh)")
    FM.RefreshUpgrades()
    FM.EnsureUpgrades({ maxLevel = 44 })
    for _ = 1, 400 do
        env.Run()
        if not FM.UpgradesBusy() then break end
        env.clock = env.clock + 1
    end
    record = FM.TimingLast("upgrades")
    H.same({ #FM.TimingRecords(), record.why, record.dropped, record.count.scored, record.count.rescored },
        { 2, "refresh", "gear+scales", 2, 2 }, "what dropped them and the rows scored again")
    lines = table.concat(FM.TimingLines(), "\n")
    H.eq(lines:find("Started by: Refresh; 2 of the rows had a score before, dropped by your gear and Pawn's scales; 1 scale a row", 1, true) ~= nil, true, lines)
    -- a wider filter: only the rows it takes in
    FM.RefreshUpgrades("inputs")
    FM.EnsureUpgrades({})
    for _ = 1, 400 do
        env.Run()
        if not FM.UpgradesBusy() then break end
        env.clock = env.clock + 1
    end
    record = FM.TimingLast("upgrades")
    H.same({ record.why, record.dropped, record.count.rescored }, { "inputs", "", nil }, "a changed filter, nothing scored again")
    local kept = #FM.TimingRecords()
    -- a run given up (the rows reset) leaves none
    FM.ResetUpgrades()
    FM.EnsureUpgrades({})
    FM.ResetUpgrades()
    env.Run()
    H.eq(#FM.TimingRecords(), kept, "a run given up: no record")
end)

H.test("upgrades: candidates, wearable rows and the time a listing can still run", function()
    local pawn = { scales = Scales({ [MM] = true }), data = {} }
    local FM, env = Load(pawn)
    for id in pairs(ITEMS) do pawn.data[id] = Upgrade({ [MM] = 0.2 }, { [MM] = 10 }) end
    pawn.data[9999] = Upgrade({ [MM] = 0.2 }, { [MM] = 10 }, false) -- a mace: never for a hunter
    env.worn[11] = 7777 -- the unique band is worn
    local fp = {}
    for id in pairs(ITEMS) do fp[tostring(id)] = "?:1:" .. FM.Enc(10000 + id) .. ":2" end
    fp["15638"] = "?:1:" .. FM.Enc(5000) .. ":0" -- a short listing
    Snapshot(FM, env, 31, fp, {
        ["7542"] = ":1:12733=" .. FM.Enc(9000) .. ":2:1;:1:12728=" .. FM.Enc(9500) .. ":1:3",
    })
    local candidates = FM.UpgradeCandidates()
    H.eq(Ids(candidates), "11118: 13128: 7542:12728 7542:12733 7777: 8888: 9999:",
        "no trinket, shirt, tabard or bag; one per bonus key; the short listing 31 minutes old is gone")
    local rows = Score(FM, env)
    H.eq(Ids(rows), "11118: 13128: 7542:12728 7542:12733",
        "the mace (CanEquip false), the class robe (CanUseItem false) and the worn unique band are dropped")
    local byId = {}
    for _, row in ipairs(rows) do byId[row.id] = row end
    H.eq(byId["13128:"].tooHigh, true, "level 52 for a level 44 character: kept, too high")
    H.eq(byId["11118:"].tooHigh, nil, "level 40: wearable now")
    H.eq(byId["7542:12733"].price, 9000, "the variant's cheapest buyout")
    H.eq(byId["7542:12733"].n, 2, "its auctions")
    H.eq(byId["7542:12733"].name, "Champion's Greaves", "the item's name from the client")
    H.eq(byId["7542:12733"].link:find("item:7542::::::::44:::" .. ":1:12733", 1, true) ~= nil, true,
        "its link: the variant at the character's level")
    -- the filter: level range and rarities
    rows = FM.UpgradeRows({ minLevel = 39, maxLevel = 45 })
    H.eq(Ids(rows), "11118:", "required level 39 to 45")
    rows = FM.UpgradeRows({ quality = { [3] = true } })
    H.eq(Ids(rows), "13128:", "rare only")
    local done, total = FM.UpgradesProgress()
    H.eq(done, total, "all done")
    H.eq(total, 7, "of seven candidates")
    -- no gear data: no candidates
    FM.R().last.gear = nil
    H.eq(FM.UpgradeCandidates(), nil, "a snapshot without gear data")
end)

-- FRV-817: the Market Data's prices do not tell the "of the ..." variants apart, so theirs stay your own snapshot's
H.test("upgrades: behind the Market Data's prices a variant counts by the age of your own snapshot", function()
    local FM, env = Load(nil)
    local E, item = FM.Enc, "?:1:"
    local own = { t = env.clock - 14 * 3600, source = "fm", fp = { ["7542"] = item .. FM.Enc(9000) .. ":3" },
        gear = { ["7542"] = ":1:12733=" .. E(9000) .. ":2:2;:1:12728=" .. E(9500) .. ":1:3" } }
    FM.R().items["7542"] = { v = 1 }
    FM.R().last = { t = env.clock - 3600, source = "pack", own = own, fp = { ["7542"] = "p:3:" .. E(24000) .. ":3", ["11118"] = "p:1:" .. E(700) .. ":3" },
        gear = { ["7542"] = "=" .. E(8000) .. ":3:3", ["11118"] = "=" .. E(700) .. ":1:3" } }
    local candidates = FM.UpgradeCandidates()
    H.eq(Ids(candidates), "11118: 7542:12728", "the variant with up to 12 hours left has run out in the 14 since your scan")
    local row = Find(candidates, "7542:12728")
    H.same({ row.price, row.listT }, { 9500, own.t }, "your scan's price, seen then")
    row = Find(candidates, "11118:")
    H.same({ row.price, row.listT }, { 700 }, "gear without variants: the pack's, of the rows' snapshot")
end)

H.test("upgrades: only the rows inside the filter are scored, the others are loaded", function()
    local pawn = { scales = Scales({ [MM] = true }), data = {} }
    local FM, env = Load(pawn)
    for id in pairs(ITEMS) do pawn.data[id] = Upgrade({ [MM] = 0.2 }, { [MM] = 10 }) end
    Snapshot(FM, env, 5, { ["15638"] = "?:1:" .. FM.Enc(5000) .. ":2", ["13128"] = "?:1:" .. FM.Enc(5000) .. ":2" }, {})
    H.eq(Ids(Score(FM, env, { maxLevel = 45 })), "15638:", "level 45 at most")
    H.eq(pawn.calls, 1, "one Pawn call: the helm (level 52) was only loaded")
    -- a wider range (FRV-673): it starts nothing, the helm waits for the next change of the data or Refresh
    H.eq(FM.EnsureUpgrades({ maxLevel = 60 }), false, "a wider range starts no scoring")
    env.Run()
    H.same({ Ids(FM.UpgradeRows({ maxLevel = 60 })), pawn.calls }, { "15638:", 1 }, "the helm is not scored")
    H.eq(FM.UpgradeWaits({ maxLevel = 60 }), "filters changed", "what waits")
    H.eq(FM.UpgradeWaits({ maxLevel = 45 }), nil, "nothing for the range of before")
    FM.RefreshUpgrades()
    H.eq(Ids(Score(FM, env, { maxLevel = 60 })), "13128: 15638:", "Refresh: the wider range's helm too")
    H.same({ pawn.calls, FM.UpgradeWaits({ maxLevel = 60 }) }, { 2 }, "and only it")
end)

H.test("upgrades: no item data yet, again a second later, up to 5 times", function()
    local pawn = { scales = Scales({ [MM] = true }), data = {} }
    local FM, env = Load(pawn)
    local tries = 0
    pawn.data[15638] = function()
        tries = tries + 1
        if tries >= 3 then return Upgrade({ [MM] = 0.2 }, { [MM] = 10 }) end
    end
    local never = 0
    pawn.data[7542] = function() never = never + 1 end
    env.notLoaded = { [11118] = true } -- the client never loads the ring
    Snapshot(FM, env, 5, { ["15638"] = "?:1:" .. FM.Enc(5000) .. ":2", ["7542"] = "?:1:" .. FM.Enc(5000) .. ":2",
        ["11118"] = "?:1:" .. FM.Enc(5000) .. ":2" }, {})
    H.eq(FM.EnsureUpgrades({}), true, "the work starts")
    env.Run()
    H.eq(FM.UpgradesBusy(), true, "it waits for Pawn and the client")
    H.eq(env.requested and env.requested[1], 11118, "the ring's data is asked for")
    for _ = 1, 12 do
        env.clock = env.clock + 1
        env.Run()
    end
    H.eq(tries, 3, "the shoulders on the third try")
    H.eq(never, 5, "the greaves five times, then no row")
    H.eq(FM.UpgradesBusy(), true, "the ring is still waited for")
    env.clock = env.clock + 30
    env.Run()
    H.eq(FM.UpgradesBusy(), false, "done")
    H.eq(Ids(FM.UpgradeRows({})), "15638:", "one row")
end)

---------------------------------------------------------------- what is loaded (FRV-571)

-- Every item listed once, the greaves in two suffixes
local function Everything(FM, env)
    local fp = {}
    for id in pairs(ITEMS) do
        fp[tostring(id)] = "?:1:" .. FM.Enc(10000 + id) .. ":2"
        FM.R().items[tostring(id)] = FM.R().items[tostring(id)] or {}
    end
    Snapshot(FM, env, 1, fp, { ["7542"] = ":1:12733=" .. FM.Enc(9000) .. ":2:1;:1:12728=" .. FM.Enc(9500) .. ":1:3" })
end

-- The scored rows with what the tab shows of them
local function Shown(rows)
    local out = {}
    for _, row in ipairs(rows) do
        out[#out + 1] = string.format("%s %s %d %d %.3f %.3f %d", row.id, row.name, row.minLevel, row.quality, row.pct, row.gain, row.price)
    end
    table.sort(out)
    return table.concat(out, "\n")
end

local function Wearables(pawn)
    for id, item in pairs(ITEMS) do pawn.data[id] = Upgrade({ [MM] = item.minLevel / 100 }, { [MM] = 10 + item.minLevel }) end
    return pawn
end

H.test("upgrades: the level and rarity kept per item: a later session loads only what the filter can show (FRV-571)", function()
    local filter = { minLevel = 38, maxLevel = 45, quality = { [2] = true, [3] = true } }
    local FM, env = Load(Wearables({ scales = Scales({ [MM] = true }), data = {} }))
    Everything(FM, env)
    local first = Shown(Score(FM, env, filter))
    H.eq(env.infoCalls, 8, "nothing kept: all eight rows are loaded, as before")
    H.same({ FM.UpgradesProgress() }, { 8, 8 }, "and counted")
    H.eq(select(2, first:gsub("\n", "")), 3, "four rows inside Level 38 to 45")
    H.same(FM.db.gearInfo, { build = "1.60.1.71427", items = { [15638] = 402, [7542] = 382, [11118] = 402, [13128] = 523,
        [9999] = 302, [8888] = 302, [7777] = 303 } }, "kept: level * 10 + rarity of the gear the tab lists")

    local pawn = Wearables({ scales = Scales({ [MM] = true }), data = {} })
    local FM2, env2 = Load(pawn, env.ForeverMarketDB)
    Everything(FM2, env2)
    H.eq(FM2.EnsureUpgrades(filter), true, "the next session")
    H.same({ FM2.UpgradesProgress() }, { 0, 4 }, "the counter: the rows that can matter")
    env2.Run()
    H.same({ env2.infoCalls, pawn.calls }, { 4, 4 }, "only the four inside are loaded and scored")
    H.same({ FM2.UpgradesProgress() }, { 4, 4 }, "all of them done")
    H.eq(Shown(FM2.UpgradeRows(filter)), first, "the same rows with the same numbers")
    H.eq(FM2.UpgradeWaits(filter), nil, "nothing waits")
    -- an item the filter names by key is loaded and scored whatever its level (FRV-207); another range waits for Refresh
    local keyed = { minLevel = 38, maxLevel = 45, quality = filter.quality, keys = { ["13128"] = true } }
    H.eq(FM2.UpgradeWaits(keyed), "filters changed", "a favorite outside the range waits")
    FM2.RefreshUpgrades()
    H.eq(Ids(Score(FM2, env2, keyed)), Ids(FM2.UpgradeRows(filter)), "it is no row of the tab")
    H.same({ env2.infoCalls, pawn.calls }, { 5, 5 }, "but loaded and scored")
    H.eq(FM2.UpgradeWaits({ minLevel = 30, maxLevel = 45 }), "filters changed", "a wider range waits, its items not loaded yet")
    FM2.RefreshUpgrades()
    Score(FM2, env2, { minLevel = 30, maxLevel = 45 })
    H.same({ FM2.UpgradeWaits({ minLevel = 30, maxLevel = 45 }), env2.infoCalls }, { nil, 8 }, "and is loaded then")
end)

H.test("upgrades: the rows inside the filter first, then those nothing is known of", function()
    local pawn = Wearables({ scales = Scales({ [MM] = true }), data = {} })
    local FM, env = Load(pawn)
    Everything(FM, env)
    FM.GearInfoLearn(15638, 40, 2)
    FM.GearInfoLearn(7542, 38, 2)
    FM.GearInfoLearn(13128, 52, 3)
    local order, get = {}, env.C_Item.GetItemInfo
    env.C_Item.GetItemInfo = function(link) order[#order + 1] = link:match("item:(%d+)") return get(link) end
    Score(FM, env, { maxLevel = 45 })
    H.eq(table.concat(order, " "), "15638 7542 7542 11118 7777 8888 9999", "the known ones, the unknown ones, never the helm")
end)

H.test("upgrades: a variant that differs from its item goes by its own level and is loaded from then on", function()
    ITEMS[7542].variants = { ["12728"] = { quality = 3, minLevel = 48 } }
    local ok, err = pcall(function()
        local FM, env = Load(Wearables({ scales = Scales({ [MM] = true }), data = {} }))
        env.debugprofilestop = function() return 0 end
        Everything(FM, env)
        H.eq(Ids(Score(FM, env, { minLevel = 38, maxLevel = 39 })), "7542:12733", "level 38: one variant of the greaves")
        H.eq(Ids(FM.UpgradeRows({ minLevel = 38, maxLevel = 39 })), "7542:12733", "the other one is not")
        H.eq(FM.db.gearInfo.items[7542], -1, "the greaves are marked")
        H.eq(FM.GearInfo(7542), nil, "so the item alone tells nothing")
        H.eq(FM.TimingLast("upgrades").count.varies, 1, "/ffm perf counts it")
        H.eq(table.concat(FM.TimingLines(), "\n"):find("  1 loaded of items whose variants differ in level or rarity", 1, true) ~= nil, true)
        local FM2, env2 = Load(Wearables({ scales = Scales({ [MM] = true }), data = {} }), env.ForeverMarketDB)
        Everything(FM2, env2)
        H.eq(Ids(Score(FM2, env2, { minLevel = 48, maxLevel = 49 })), "7542:12728", "the next session: level 48, the other variant")
        H.eq(env2.infoCalls, 2, "both variants are loaded, nothing else")
    end)
    ITEMS[7542].variants = nil
    if not ok then error(err, 0) end
end)

H.test("upgrades: the kept levels at load: of this build and of stored items only, a broken field made again", function()
    local function After(db, build)
        local FM = Load(nil, db, build)
        return FM.db.gearInfo
    end
    local function Saved(info)
        return { realms = { ["A-Alliance"] = { items = { ["15638"] = {} } }, ["B-Horde"] = { items = { ["7542"] = {} } } }, gearInfo = info }
    end
    local kept = { [15638] = 402, [7542] = -1, [11118] = 402 }
    H.same(After(Saved({ build = "1.60.1.71427", items = kept })), { build = "1.60.1.71427", items = { [15638] = 402, [7542] = -1 } },
        "an item no realm stores goes, a varying one stays")
    H.same(After(Saved({ build = "1.60.1.71427", items = kept }), "71500"), { build = "1.60.1.71500", items = {} }, "another build: all go")
    H.same(After(Saved("broken")), { build = "1.60.1.71427", items = {} }, "a broken field")
    H.same(After(Saved({ build = "1.60.1.71427" })), { build = "1.60.1.71427", items = {} }, "one without items")
    H.same(After(Saved({ build = "1.60.1.71427", items = { [15638] = "x" } })), { build = "1.60.1.71427", items = {} }, "a broken entry")
    H.same(After(nil), { build = "1.60.1.71427", items = {} }, "a fresh install")
end)

---------------------------------------------------------------- waiting for item data (FRV-572)

-- A client that has none of the items and answers when env.Answer(id, success) says so, with both of its events
local function LateClient(FM, env)
    env.notLoaded, env.requested = {}, {}
    for id in pairs(ITEMS) do env.notLoaded[id] = true end
    env.C_Item.IsItemDataCachedByID = function(id) return not env.notLoaded[id] end
    function env.Answer(id, success)
        if success ~= false then env.notLoaded[id] = nil end
        env.FireEvent("ITEM_DATA_LOAD_RESULT", id, success ~= false)
        env.FireEvent("GET_ITEM_INFO_RECEIVED", id, success ~= false)
        env.Run()
    end
    function env.Pass(seconds)
        for _ = 1, seconds do
            env.clock = env.clock + 1
            env.Run()
        end
    end
    function env.Asked(id)
        local n = 0
        for _, asked in ipairs(env.requested) do if asked == id then n = n + 1 end end
        return n
    end
end

H.test("upgrades: a late client: every row is read once when its item's event comes, none is left out (FRV-572)", function()
    local pawn = Wearables({ scales = Scales({ [MM] = true }), data = {} })
    local before, envBefore = Load(Wearables({ scales = Scales({ [MM] = true }), data = {} }))
    Everything(before, envBefore)
    local expected = Shown(Score(before, envBefore, {}))
    local FM, env = Load(pawn)
    Everything(FM, env)
    LateClient(FM, env)
    H.eq(FM.EnsureUpgrades({}), true, "the work starts")
    H.eq(FM.UpgradesLoading(), false, "not looked at yet")
    env.Run()
    H.same({ #env.requested, env.infoCalls }, { 7, nil }, "seven items asked for once, nothing read")
    H.eq(FM.UpgradesLoading(), true, "only item data is missing")
    local left = 8
    for _, id in ipairs({ 13128, 7542, 15638, 11118, 9999, 8888, 7777 }) do
        env.clock = env.clock + 1
        H.same({ FM.UpgradesProgress() }, { 8 - left, 8 }, "the counter")
        env.Answer(id)
        left = left - (id == 7542 and 2 or 1)
    end
    H.same({ FM.UpgradesBusy(), FM.UpgradesLoading() }, { false, false }, "done with the last answer")
    H.same({ env.infoCalls, #env.requested }, { 8, 7 }, "one read per row, no item asked for twice")
    H.eq(Shown(FM.UpgradeRows({})), expected, "the rows a client that has everything gives")
end)

H.test("upgrades: an item without an answer is asked again and given up after 30 s, a late answer still counts", function()
    local pawn = Wearables({ scales = Scales({ [MM] = true }), data = {} })
    local FM, env = Load(pawn)
    env.debugprofilestop = function() return 0 end
    Snapshot(FM, env, 1, { ["15638"] = "?:1:" .. FM.Enc(5000) .. ":2", ["11118"] = "?:1:" .. FM.Enc(5000) .. ":2",
        ["13128"] = "?:1:" .. FM.Enc(5000) .. ":2", ["7542"] = "?:1:" .. FM.Enc(5000) .. ":2" }, {})
    LateClient(FM, env)
    FM.EnsureUpgrades({})
    env.Run()
    env.Answer(15638)
    env.Answer(11118, false) -- no such item
    H.eq(Find(FM.UpgradeCandidates(), "11118:").dropped, true, "answered without success: left out at once")
    env.notLoaded[7542] = nil -- its event is missed
    env.Pass(9)
    H.eq(env.Asked(13128), 1, "9 s: asked for once")
    env.Pass(1)
    H.same({ env.Asked(13128), env.Asked(7542) }, { 2, 1 }, "10 s: the helm again, the greaves are there")
    H.eq(Ids(FM.UpgradeRows({})), "15638: 7542:", "and read without their event")
    env.Pass(19)
    H.eq(FM.UpgradesBusy(), true, "29 s: still waited for")
    env.Pass(1)
    H.eq(FM.UpgradesBusy(), false, "30 s: the run ends without it")
    H.eq(FM.TimingLast("upgrades").count.nodata, 2, "two rows without data")
    H.same({ FM.UpgradesProgress() }, { 4, 4 }, "the counter reached its total")
    H.same({ FM.EnsureUpgrades({}), FM.UpgradeWaits({}) }, { false }, "it is not asked for over and over")
    -- its answer, however late, or Refresh takes it up again
    env.Answer(13128)
    H.eq(Ids(Score(FM, env, {})), "13128: 15638: 7542:", "the answer came: scored")
end)

-- FRV-950: that late answer has a trigger while Auto-refresh is on
H.test("upgrades: a late answer waits for Refresh with Auto-refresh on and its trigger not ticked", function()
    for _, ticked in ipairs({ true, false }) do
        local what = ticked and "ticked" or "not ticked"
        local FM, env = Load(Wearables({ scales = Scales({ [MM] = true }), data = {} }))
        Snapshot(FM, env, 1, { ["15638"] = "?:1:" .. FM.Enc(5000) .. ":2" }, {})
        LateClient(FM, env)
        H.AutoRefresh(FM, true)
        FM.GetSettings().tableAutoLate = ticked
        FM.EnsureUpgrades({})
        env.Run()
        env.Pass(30)
        H.eq(FM.UpgradesBusy(), false, what .. ": (given up)")
        env.Answer(15638)
        H.eq(FM.EnsureUpgrades({}), ticked, what .. ": whether it is scored now")
        H.eq(FM.UpgradeWaits({}), not ticked and "item data that came late" or nil, what .. ": what Refresh glows for")
        if ticked then
            H.eq(FM.UpgradesCause(), "late", what .. ": the run's cause")
        else
            FM.RefreshUpgrades()
            H.eq(FM.EnsureUpgrades({}), true, what .. ": Refresh scores it")
            H.eq(FM.UpgradesCause(), "refresh", what .. ": the run's cause")
        end
        H.eq(Ids(Score(FM, env, {})), "15638:", what .. ": its row")
        H.eq(FM.UpgradeWaits({}), nil, what .. ": nothing waits any more")
    end
end)

H.test("upgrades: new listings found by the run's own redraw are worked at once, not at the next answer", function()
    local FM, env = Load(Wearables({ scales = Scales({ [MM] = true }), data = {} }))
    Snapshot(FM, env, 1, { ["15638"] = "?:1:" .. FM.Enc(5000) .. ":2", ["13128"] = "?:1:" .. FM.Enc(5000) .. ":2" }, {})
    LateClient(FM, env)
    env.notLoaded[11118] = nil
    H.AutoRefresh(FM, true) -- Auto-refresh on: a new snapshot is taken in at once
    FM.TableShown = function() return true end
    FM.RefreshTable = function() FM.EnsureUpgrades({}) end -- the tab on screen asks while it is drawn
    FM.EnsureUpgrades({})
    env.Run()
    H.eq(FM.UpgradesLoading(), true, "only answers are missing")
    -- a new snapshot with the ring, seen first by the redraw of the slice the next answer wakes
    Snapshot(FM, env, 2, { ["15638"] = "?:1:" .. FM.Enc(5000) .. ":2", ["13128"] = "?:1:" .. FM.Enc(5000) .. ":2",
        ["11118"] = "?:1:" .. FM.Enc(5000) .. ":2" }, {})
    env.clock = env.clock + 1
    env.Answer(15638)
    H.eq(Ids(FM.UpgradeRows({})), "11118: 15638:", "the ring is scored in the next frame")
    H.eq(FM.UpgradesLoading(), true, "the helm is still waited for")
end)

H.test("upgrades: an answered item is read even when the client calls it not cached", function()
    local FM, env = Load(Wearables({ scales = Scales({ [MM] = true }), data = {} }))
    Snapshot(FM, env, 1, { ["15638"] = "?:1:" .. FM.Enc(5000) .. ":2" }, {})
    LateClient(FM, env)
    env.C_Item.IsItemDataCachedByID = function() return false end
    FM.EnsureUpgrades({})
    env.Run()
    env.Answer(15638)
    H.same({ FM.UpgradesBusy(), Ids(FM.UpgradeRows({})) }, { false, "15638:" }, "scored, the run ends")
end)

H.test("upgrades: Refresh asks again for an item that was given up", function()
    local FM, env = Load(Wearables({ scales = Scales({ [MM] = true }), data = {} }))
    Snapshot(FM, env, 1, { ["15638"] = "?:1:" .. FM.Enc(5000) .. ":2" }, {})
    LateClient(FM, env)
    FM.EnsureUpgrades({})
    env.Run()
    env.Pass(30)
    H.eq(FM.UpgradesBusy(), false, "given up")
    FM.RefreshUpgrades()
    H.eq(FM.EnsureUpgrades({}), true, "Refresh: it is looked for again")
    env.Run()
    H.eq(env.Asked(15638), 3, "and asked for")
    env.Answer(15638)
    H.eq(Ids(FM.UpgradeRows({})), "15638:", "its row")
end)

H.test("upgrades: while other answers come in a slow item is asked for longer, up to 150 s", function()
    local FM, env = Load(Wearables({ scales = Scales({ [MM] = true }), data = {} }))
    Snapshot(FM, env, 1, { ["15638"] = "?:1:" .. FM.Enc(5000) .. ":2" }, {})
    LateClient(FM, env)
    FM.EnsureUpgrades({})
    env.Run()
    for second = 1, 149 do
        env.Pass(1)
        env.FireEvent("ITEM_DATA_LOAD_RESULT", 2589, true) -- some other item of another AddOn
        H.eq(FM.UpgradesBusy(), true, second .. " s: waited for")
    end
    env.Pass(1)
    H.same({ FM.UpgradesBusy(), env.Asked(15638) }, { false, 5 }, "150 s: the limit, five requests")
end)

H.test("upgrades: at most 25 requests a frame and 100 items asked for at once", function()
    local ids = {}
    for i = 1, 160 do
        ids[i] = 50000 + i
        ITEMS[ids[i]] = { name = "Item " .. i, quality = 2, minLevel = 40, equipLoc = "INVTYPE_HEAD" }
    end
    local ok, err = pcall(function()
        local FM, env = Load(Wearables({ scales = Scales({ [MM] = true }), data = {} }))
        local fp = {}
        for _, id in ipairs(ids) do fp[tostring(id)] = "?:1:" .. FM.Enc(5000) .. ":2" end
        Snapshot(FM, env, 1, fp, {})
        LateClient(FM, env)
        local frames = {}
        env.C_Timer.After = function(delay, fn) frames[#frames + 1] = { delay, fn } end
        local function Frame()
            local now = frames
            frames = {}
            for _, f in ipairs(now) do if f[1] == 0 then f[2]() end end
        end
        FM.EnsureUpgrades({})
        Frame() -- the rows are looked at, the client has none of the items
        for n = 1, 4 do
            Frame()
            H.eq(#env.requested, n * 25, "frame " .. n)
        end
        Frame()
        H.eq(#env.requested, 100, "then it waits for answers")
        for i = 1, 30 do
            env.notLoaded[env.requested[i]] = nil
            env.FireEvent("ITEM_DATA_LOAD_RESULT", env.requested[i], true)
        end
        Frame()
        H.eq(#env.requested, 125, "30 answers in one frame: 25 more")
        Frame()
        H.eq(#env.requested, 130, "and the last 5")
    end)
    for _, id in ipairs(ids) do ITEMS[id] = nil end
    if not ok then error(err, 0) end
end)

H.test("upgrades: an answer for a run given up changes nothing, another filter's run keeps what it asked for", function()
    local pawn = Wearables({ scales = Scales({ [MM] = true }), data = {} })
    local FM, env = Load(pawn)
    Snapshot(FM, env, 1, { ["15638"] = "?:1:" .. FM.Enc(5000) .. ":2", ["13128"] = "?:1:" .. FM.Enc(5000) .. ":2" }, {})
    LateClient(FM, env)
    FM.EnsureUpgrades({})
    env.Run()
    FM.ResetUpgrades() -- you changed your gear
    local version = FM.upgradesVersion
    env.Answer(15638)
    H.same({ FM.upgradesVersion, env.infoCalls, pawn.calls, FM.UpgradesBusy() }, { version, nil, 0, false }, "nothing read or scored")
    -- a new run, then Refresh with a smaller range while it waits: the helm's level is kept by then
    FM.EnsureUpgrades({})
    env.Run()
    H.eq(env.Asked(13128), 2, "the new run asks for the helm itself")
    FM.GearInfoLearn(13128, 52, 3)
    FM.RefreshUpgrades()
    FM.EnsureUpgrades({ maxLevel = 45 })
    env.Run()
    H.eq(env.Asked(13128), 2, "no second request for the same item")
    local done, total = FM.UpgradesProgress()
    env.Answer(13128)
    H.eq(FM.UpgradesBusy(), false, "done")
    H.eq(done >= 1 and total == 2, true, "the counter did not go back: " .. done .. " / " .. total)
    H.eq(Ids(FM.UpgradeRows({ maxLevel = 45 })), "15638:", "the shoulders")
end)

H.test("upgrades: three scales, the scale in use switched without a new Pawn pass", function()
    local pawn = { scales = Scales({ [MM] = true, [BM] = true, [SV] = true }), data = {} }
    local FM, env = Load(pawn)
    pawn.data[15638] = Upgrade({ [MM] = 0.30, [BM] = 0.12 }, { [MM] = 40, [BM] = 33 })
    pawn.data[7542] = Upgrade({ [SV] = 0.05 }, { [SV] = 21 })
    Snapshot(FM, env, 5, { ["15638"] = "?:1:" .. FM.Enc(5000) .. ":2", ["7542"] = "?:1:" .. FM.Enc(4000) .. ":2" }, {})
    local rows = Score(FM, env, { scale = MM })
    H.eq(Ids(rows), "15638:", "Marksmanship: the shoulders")
    Near(rows[1].pct, 0.30, "its %")
    local calls, version = pawn.calls, FM.upgradesVersion
    rows = FM.UpgradeRows({ scale = BM })
    H.eq(Ids(rows), "15638:", "Beast Mastery: the shoulders too")
    Near(rows[1].pct, 0.12, "with Beast Mastery's %")
    Near(rows[1].value, 33, "and value")
    H.eq(FM.upgradesVersion > version, true, "another scale bumps the version")
    rows = FM.UpgradeRows({ scale = SV })
    H.eq(Ids(rows), "7542:", "Survival: the greaves")
    H.eq(pawn.calls, calls, "no new PawnGetItemData call")
    H.eq(FM.EnsureUpgrades({ scale = SV }), false, "nothing more to score for another scale")
end)

H.test("upgrades: gear changed while Auto-refresh was off is scored once it is on, Pawn's scales still wait (FRV-673)", function()
    for _, case in ipairs({ { "your gear", true }, { "Pawn's scales", false } }) do
        local pawn = { scales = Scales({ [MM] = true }), data = {} }
        local FM, env = Load(pawn)
        FM.GetSettings().tablePicksLock = true
        pawn.data[15638] = Upgrade({ [MM] = 0.2 }, { [MM] = 10 })
        Snapshot(FM, env, 5, { ["15638"] = "?:1:" .. FM.Enc(5000) .. ":2" }, {})
        Score(FM, env)
        env.FireEvent("PLAYER_LOGIN")
        local function Look()
            FM.UpgradesCatchUp()
            env.clock = env.clock + 1
            env.Run()
            return #FM.UpgradeRows({})
        end
        if case[2] then env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 3, true) else env.PawnResetTooltips() end
        H.eq(Look(), 1, case[1] .. ": off, the rows stay")
        H.AutoRefresh(FM, true)
        H.eq(Look(), case[2] and 0 or 1, case[1] .. ": on")
        if case[2] then Score(FM, env) end
        H.eq(FM.UpgradeWaits({}), not case[2] and "Pawn's scales changed" or nil, case[1] .. ": what waits")
    end
end)

-- FRV-950: with Auto-refresh on each has its trigger; the run names its cause
H.test("upgrades: your gear, your level and a new snapshot follow their triggers, unticked they wait for Refresh", function()
    local CASES = {
        { "your gear changed", "gear", "tableAutoCharacter", function(_, env) env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 3, true) end },
        { "your level changed", "level", "tableAutoCharacter", function(_, env) env.FireEvent("PLAYER_LEVEL_UP", 45) end },
        { "newer AH data", "scan", "tableAutoScan", function(FM, env)
            env.clock = env.clock + 3600
            Snapshot(FM, env, 1, { ["7542"] = "?:1:" .. FM.Enc(4000) .. ":2" }, {})
        end },
        { "newer AH data", "feed", "tableAutoFeed", function(FM, env)
            env.clock = env.clock + 3600
            Snapshot(FM, env, 1, { ["7542"] = "?:1:" .. FM.Enc(4000) .. ":2" }, {})
            FM.R().last.source = "api"
        end },
    }
    for _, case in ipairs(CASES) do
        for _, ticked in ipairs({ true, false }) do
            local what = case[1] .. " (" .. case[2] .. "), " .. (ticked and "only its trigger ticked" or "all but its trigger ticked")
            local pawn = { scales = Scales({ [MM] = true }), data = {} }
            local FM, env = Load(pawn)
            H.AutoRefresh(FM, true)
            for _, trigger in ipairs(FM.AUTO_TRIGGERS) do FM.GetSettings()[trigger.key] = (trigger.key == case[3]) == ticked end
            pawn.data[15638], pawn.data[7542] = Upgrade({ [MM] = 0.2 }, { [MM] = 10 }), Upgrade({ [MM] = 0.1 }, { [MM] = 8 })
            Snapshot(FM, env, 5, { ["15638"] = "?:1:" .. FM.Enc(5000) .. ":2" }, {})
            H.eq(FM.EnsureUpgrades({}), true, what .. ": (the first scoring)")
            H.eq(FM.UpgradesCause(), "tab", what .. ": the tab opened")
            Score(FM, env)
            env.FireEvent("PLAYER_LOGIN")
            case[4](FM, env)
            env.clock = env.clock + 1
            env.Run() -- (the reset a second after your gear or level changed)
            H.eq(FM.EnsureUpgrades({}), ticked, what .. ": whether it is scored again")
            if ticked then
                H.eq(FM.UpgradesCause(), case[2], what .. ": the run's cause")
            else
                H.eq(FM.UpgradeWaits({}), case[1], what .. ": it waits")
                FM.RefreshUpgrades()
                H.eq(FM.EnsureUpgrades({}), true, what .. ": Refresh scores")
                H.eq(FM.UpgradesCause(), "refresh", what .. ": the run's cause")
            end
            Score(FM, env)
            H.eq(FM.UpgradeWaits({}), nil, what .. ": nothing waits")
        end
    end
end)

-- FRV-673: your gear, your level and a new snapshot are data, scored again by themselves with Auto-refresh on; Pawn's
-- scales are a setting, which waits for Refresh either way
H.test("upgrades: an equipment change and a level-up score again with Auto-refresh on, Pawn's scales only with Refresh", function()
    for _, auto in ipairs({ true, false }) do
        local what = auto and "on: " or "off: "
        local pawn = { scales = Scales({ [MM] = true }), data = {} }
        local FM, env = Load(pawn)
        H.AutoRefresh(FM, auto)
        pawn.data[15638] = Upgrade({ [MM] = 0.2 }, { [MM] = 10 })
        pawn.data[7542] = Upgrade({ [MM] = 0.1 }, { [MM] = 8 })
        local fp = { ["15638"] = "?:1:" .. FM.Enc(5000) .. ":2", ["7542"] = "?:1:" .. FM.Enc(4000) .. ":2" }
        Snapshot(FM, env, 5, fp, {})
        Score(FM, env)
        H.eq(pawn.calls, 2, what .. "two items scored")
        env.FireEvent("PLAYER_LOGIN") -- Pawn's reset is hooked once Pawn is there
        for _, case in ipairs({
            { "your gear changed", auto, function() env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 3, true) end },
            { "your level changed", auto, function() env.FireEvent("PLAYER_LEVEL_UP", 45) end },
            { "Pawn's scales changed", false, function() env.PawnResetTooltips() end },
        }) do
            local why, alone, change = case[1], case[2], case[3]
            local version, calls = FM.upgradesVersion, pawn.calls
            change()
            env.clock = env.clock + 1
            env.Run()
            if not alone then
                H.same({ FM.EnsureUpgrades({}), #FM.UpgradeRows({}), pawn.calls, FM.UpgradeWaits({}) }, { false, 2, calls, why },
                    what .. why .. ": the rows stay and say what waits")
                FM.RefreshUpgrades()
            end
            H.eq(FM.upgradesVersion > version, true, what .. why .. ": the version goes up")
            H.eq(#FM.UpgradeRows({}), 0, what .. why .. ": nothing scored any more")
            Score(FM, env)
            H.same({ pawn.calls, FM.UpgradeWaits({}) }, { calls + 2 }, what .. why .. ": scored again")
        end
        -- a new snapshot: the shoulders at another price, the greaves gone, the helm new
        local calls = pawn.calls
        pawn.data[13128] = Upgrade({ [MM] = 0.5 }, { [MM] = 30 })
        env.clock = env.clock + 3600
        Snapshot(FM, env, 1, { ["15638"] = "?:1:" .. FM.Enc(7000) .. ":2", ["13128"] = "?:1:" .. FM.Enc(9000) .. ":3" }, {})
        if not auto then
            H.same({ FM.EnsureUpgrades({}), Ids(FM.UpgradeRows({})), FM.UpgradeWaits({}) },
                { false, "15638: 7542:", "newer AH data" }, what .. "the rows of the snapshot before stay")
            FM.RefreshUpgrades()
        end
        local rows = Score(FM, env)
        H.eq(Ids(rows), "13128: 15638:", what .. "the rows of the new snapshot")
        H.eq(pawn.calls, calls + 1, what .. "only the helm is scored, the shoulders keep their score")
        for _, row in ipairs(rows) do
            if row.id == "15638:" then H.eq(row.price, 7000, what .. "at the new price") end
        end
    end
end)

H.test("upgrades: without Pawn the file loads and does nothing; no Pawn global is read at load", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    local reads = {}
    local fallback = (getmetatable(env) or {}).__index -- Lua's own globals behind the stubs
    setmetatable(env, { __index = function(_, name)
        if type(name) == "string" and name:match("^Pawn") then reads[#reads + 1] = name end
        if type(fallback) == "table" then return fallback[name] end
        if type(fallback) == "function" then return fallback(env, name) end
    end })
    local chunk = assert(loadfile("addons/ForeverFreeMarket/trade/Upgrades.lua"))
    setfenv(chunk, env)
    chunk("ForeverFreeMarket", FM)
    H.eq(#reads, 0, "no Pawn global read at load")
    env.FireEvent("PLAYER_LOGIN")
    env.FireEvent("ADDON_LOADED", "ForeverFreeMarket")
    local ok, why = FM.EnsureUpgrades({})
    H.eq(ok, false, "nothing starts")
    H.eq(why, "nopawn", "Pawn is not there")
    H.eq(#FM.UpgradeRows({}), 0, "no rows")
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 1, true)
    env.FlushTimers()
end)

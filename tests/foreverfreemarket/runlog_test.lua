-- ForeverFreeMarket scan/RunLog.lua: your dungeon runs alone, timed and valued (FRV-704).
-- Rules:
--   * coming into a dungeon (instance type "party") without a group starts a run, leaving it ends it: the seconds, the
--     coins and the items looted inside, per character, the newest 20 per dungeon. Under 3 minutes: none
--   * a raid, a battleground and the open world start none. Somebody in the group at any moment: the stay is none
--   * a death does not end it: out as a ghost and in again is the same run; alive at a spirit healer ends it at the
--     moment the dungeon was left. Left alive and in again at once: two runs
--   * a /reload goes on with the run, a logout inside drops it, and the stay it comes back to is none
--   * the loot: what the farm log books, each corpse and skin once; a chest once, a vein with every hit. Nothing outside
--   * a value the client keeps secret starts no run and books nothing
--   * nothing is saved before the first run, and nothing is left of a character whose only run was dropped
--   * reading: the median run (of an even number the two in the middle, half of each), its coins and items, what the runs
--     brought on average; one run takes its time and a minute, at most 5 an hour; a dungeon has a row from 2 runs

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Sources.lua", "scan/FarmLog.lua",
    "scan/GatherLog.lua", "scan/RunLog.lua", "trade/MiningData.lua" }

local STRATHOLME, ARENA, ALTERAC = { "party", "Stratholme", 329 }, { "raid", "Molten Core", 409 }, { "pvp", "Alterac Valley", 30 }
local MONEY, ITEM = 2, 1
local ME = "Player-6842-00CB83C3"

-- The AddOn with an empty realm bucket and a world the test moves: env.place (nil outside, else { instance type, name,
-- instance ID }), env.group, env.dead, env.secret = a value the client keeps secret
local function Load(saved)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.ForeverMarketDB = { realms = { ["TestRealm-Alliance"] = saved or {} } }
    env.UnitGUID = function() return ME end
    env.GetRealZoneText = function() return "Stratholme" end
    env.IsInInstance = function() return env.place ~= nil, env.place and env.place[1] or "none" end
    env.GetInstanceInfo = function()
        local p = env.place or { "none", "Eastern Kingdoms", 0 }
        return p[2], p[1], 1, "Normal", 5, 0, false, p[3], 1
    end
    env.IsInGroup = function() return env.group == true end
    env.UnitIsDeadOrGhost = function() return env.dead == true end
    env.loot = {}
    env.GetNumLootItems = function() return #env.loot end
    env.GetLootSlotType = function(slot) return env.loot[slot].coins and MONEY or ITEM end
    env.GetLootSlotLink = function(slot)
        local s = env.loot[slot]
        return s.item and ("|cffffffff|Hitem:" .. s.item .. "::::::::55:::::|h[Item]|h|r") or nil
    end
    env.GetLootSourceInfo = function(slot)
        local s = env.loot[slot]
        return s.guid, s.coins or s.qty or 1
    end
    env.C_Spell = { GetSpellName = function(id) return id == 8613 and "Skinning" or nil end }
    FM.InitializeSavedData()
    FM.IsSecret = function(value) return value ~= nil and value == env.secret end
    env.clock = 100000
    return FM, env, FM.R()
end

-- A loading screen ends at a place (nil: outside); the timers run when 2 seconds have passed
local function To(env, place, login, reload)
    env.place = place
    env.FireEvent("PLAYER_ENTERING_WORLD", login or false, reload or false)
end
local function Wait(env, seconds)
    env.clock = env.clock + seconds
    env.FlushTimers()
end
local function Group(env, yes)
    env.group = yes
    env.FireEvent("GROUP_ROSTER_UPDATE")
end
-- One run from the door back to the door
local function Run(env, seconds, place)
    To(env, place or STRATHOLME)
    Wait(env, seconds)
    To(env, nil)
    Wait(env, 60)
end
-- The runs of a dungeon as their seconds, the oldest first
local function Seconds(r, id, who)
    local out = {}
    local mine = r.runs and r.runs[who or "Tester"]
    for i, run in ipairs(mine and mine.done and mine.done[id or 329] and mine.done[id or 329].l or {}) do out[i] = run.s end
    return out
end
local function Corpse(n) return "Creature-0-5250-329-12-10400-0000AB000" .. n end
local function Object(id, n) return "GameObject-0-5250-329-12-" .. id .. "-0000CD000" .. n end
local function Loot(FM, env, ...)
    env.loot = { ... }
    FM.FarmLootReady()
end

---------------------------------------------------------------- a run

H.test("run log: from the door back to the door, alone in a dungeon (FRV-704)", function()
    local FM, env, r = Load()
    To(env, nil, true)
    H.eq(r.runs, nil, "nothing saved before the first run")
    To(env, STRATHOLME)
    H.same(r.runs, { Tester = { open = { id = 329, n = "Stratholme", t = 100000, c = 0, d = {} } } }, "under way")
    Wait(env, 720)
    H.eq(FM.runsBooked, nil, "none yet")
    To(env, nil)
    H.same(Seconds(r), {}, "a ghost or not: not known in the first second")
    Wait(env, 2)
    H.same(r.runs.Tester, { done = { [329] = { n = "Stratholme", l = { { t = 100000, s = 720, c = 0, d = {} } } } } },
        "12 minutes, not the seconds after it")
    H.eq(FM.runsBooked, 1, "told to the Farm tab")
    Run(env, 840)
    H.same(Seconds(r), { 720, 840 }, "and one of 14")
end)

H.test("run log: a stay under 3 minutes, in a raid or a battleground is no run (FRV-704)", function()
    local _, env, r = Load()
    Run(env, 179)
    H.same(r.runs, {}, "a look inside leaves nothing")
    Run(env, 900, ARENA)
    Run(env, 900, ALTERAC)
    H.same(r.runs, {}, "no dungeon")
    Run(env, 180)
    H.same(Seconds(r), { 180 }, "3 minutes are one")
end)

H.test("run log: a stay with a group is no run, whenever somebody was in it (FRV-704)", function()
    local FM, env, r = Load()
    env.group = true
    Run(env, 900)
    H.eq(r.runs, nil, "in with a group")
    To(env, STRATHOLME)
    Wait(env, 600)
    Group(env, false)
    Wait(env, 600)
    To(env, nil)
    Wait(env, 60)
    H.eq(r.runs, nil, "the group left inside: not from the door")
    To(env, STRATHOLME)
    Wait(env, 600)
    Group(env, true)
    Group(env, false)
    Wait(env, 600)
    To(env, nil)
    Wait(env, 60)
    H.same(r.runs, {}, "somebody joined for a moment")
    To(env, STRATHOLME)
    Wait(env, 600)
    To(env, nil)
    Group(env, true)
    Wait(env, 60)
    H.same({ Seconds(r), FM.runsBooked }, { { 600 }, 1 }, "a group made at the door afterwards: the run was over")
    env.group = false
    -- an event without a group (a raid marker, a role) changes nothing
    To(env, STRATHOLME)
    Wait(env, 100)
    Group(env, false)
    Wait(env, 400)
    To(env, nil)
    Wait(env, 60)
    H.same(Seconds(r), { 600, 500 }, "still alone")
end)

H.test("run log: out as a ghost and in again is one run, a spirit healer ends it where it was left (FRV-704)", function()
    local FM, env, r = Load()
    To(env, STRATHOLME)
    Wait(env, 300)
    env.dead = true
    To(env, nil)
    Wait(env, 120) -- the way back
    H.same(Seconds(r), {}, "still the run")
    Loot(FM, env, { guid = Corpse(1), coins = 999 }) -- nothing of outside
    To(env, STRATHOLME)
    env.dead = false
    env.FireEvent("PLAYER_UNGHOST")
    Wait(env, 300)
    Loot(FM, env, { guid = Corpse(2), coins = 100 })
    To(env, nil)
    Wait(env, 60)
    H.same(Seconds(r), { 720 }, "5 minutes, 2 outside, 5 more")
    H.eq(r.runs.Tester.done[329].l[1].c, 100, "the loot of inside")
    -- the spirit healer
    To(env, STRATHOLME)
    Wait(env, 400)
    env.dead = true
    To(env, nil)
    Wait(env, 200)
    env.dead = false
    env.FireEvent("PLAYER_UNGHOST")
    Wait(env, 2)
    H.same(Seconds(r), { 720, 400 }, "over at the moment the dungeon was left, once")
    To(env, STRATHOLME)
    Wait(env, 500)
    To(env, nil)
    Wait(env, 60)
    H.same(Seconds(r), { 720, 400, 500 }, "the next one is its own")
    -- a ghost who goes into another dungeon: no run of that one
    To(env, STRATHOLME)
    Wait(env, 400)
    env.dead = true
    To(env, nil)
    Wait(env, 60)
    To(env, { "party", "Scholomance", 289 })
    env.dead = false
    Wait(env, 600)
    To(env, nil)
    Wait(env, 60)
    H.same({ Seconds(r), Seconds(r, 289) }, { { 720, 400, 500, 400 }, {} }, "the first is over, the second none")
end)

H.test("run log: left alive and in again at once are two runs (FRV-704)", function()
    local _, env, r = Load()
    To(env, STRATHOLME)
    Wait(env, 600)
    To(env, nil)
    env.clock = env.clock + 1
    To(env, STRATHOLME) -- before the timer ran
    Wait(env, 700)
    H.same(Seconds(r), { 600 }, "the first")
    To(env, nil)
    Wait(env, 60)
    H.same(Seconds(r), { 600, 700 }, "the second, the first one's timer changed nothing")
end)

H.test("run log: a /reload goes on, a logout inside drops the run (FRV-704)", function()
    local _, env, r = Load()
    To(env, STRATHOLME)
    Wait(env, 300)
    local open = r.runs.Tester.open
    -- the file read again
    local FM2, env2, r2 = Load({ runs = { Tester = { open = open } } })
    env2.clock = env.clock
    To(env2, STRATHOLME, false, true)
    Loot(FM2, env2, { guid = Corpse(1), coins = 70 })
    Wait(env2, 400)
    To(env2, nil)
    Wait(env2, 60)
    H.same({ Seconds(r2), r2.runs.Tester.done[329].l[1].c }, { { 700 }, 70 }, "one run over the /reload")
    -- a /reload in a stay without a run starts none, it is not from the door
    To(env2, STRATHOLME, false, true)
    Wait(env2, 400)
    To(env2, nil)
    Wait(env2, 60)
    H.same(Seconds(r2), { 700 }, "none")
    -- logged out inside, in again hours later
    To(env2, STRATHOLME)
    Wait(env2, 900)
    local _, env3, r3 = Load({ runs = r2.runs })
    env3.clock = env2.clock + 7200
    To(env3, STRATHOLME, true)
    H.eq(r3.runs.Tester.open, nil, "dropped")
    Wait(env3, 900)
    To(env3, nil)
    Wait(env3, 60)
    H.same(Seconds(r3), { 700 }, "and the rest of the stay is none")
    Run(env3, 900)
    H.same(Seconds(r3), { 700, 900 }, "the next one counts")
    -- out alive, logged out before the two seconds had passed
    To(env3, STRATHOLME)
    Wait(env3, 600)
    To(env3, nil)
    local _, env4, r4 = Load({ runs = r3.runs })
    env4.clock = env3.clock + 7200
    To(env4, nil, true)
    H.same(Seconds(r4), { 700, 900, 600 }, "it was over")
end)

H.test("run log: the 21st run of a dungeon drops the oldest, another dungeon's stay (FRV-704)", function()
    local _, env, r = Load()
    Run(env, 1000, { "party", "Scholomance", 289 })
    for i = 1, 21 do Run(env, 300 + i) end
    local seconds = Seconds(r)
    H.same({ #seconds, seconds[1], seconds[20], Seconds(r, 289) }, { 20, 302, 321, { 1000 } }, "the newest 20")
end)

H.test("run log: what the client keeps secret starts no run and books no loot (FRV-704)", function()
    for _, secret in ipairs({ "party", "Stratholme", 329 }) do
        local _, env, r = Load()
        env.secret = secret
        Run(env, 900)
        H.eq(r.runs, nil, "secret " .. tostring(secret))
    end
    local FM, env, r = Load()
    env.secret = false -- whether you are in a group
    Run(env, 900)
    H.eq(r.runs, nil, "a group nobody can read")
    env.secret = nil
    To(env, STRATHOLME)
    env.secret = 77
    Loot(FM, env, { guid = Corpse(1), coins = 77 }, { guid = Object(181083, 1), coins = 77 })
    H.eq(r.runs.Tester.open.c, 0, "a secret number of coins")
    env.secret = Object(181083, 2)
    Loot(FM, env, { guid = Object(181083, 2), coins = 50 })
    H.eq(r.runs.Tester.open.c, 0, "a secret GUID")
end)

---------------------------------------------------------------- the loot

H.test("run log: every corpse, skin and chest once, a vein with every hit (FRV-704)", function()
    local FM, env, r = Load()
    Loot(FM, env, { guid = Corpse(1), coins = 10 })
    To(env, STRATHOLME)
    Loot(FM, env, { guid = Corpse(1), coins = 10 }) -- seen outside
    Loot(FM, env, { guid = Corpse(2), coins = 250 }, { guid = Corpse(2), item = 14047, qty = 3 }, { guid = Corpse(3), item = 14047 })
    Loot(FM, env, { guid = Corpse(3), item = 14047 }) -- opened again
    local open = r.runs.Tester.open
    H.same({ open.c, open.d }, { 250, { ["14047"] = 4 } }, "two corpses")
    FM.FarmSpellCast("player", "Cast-1", 8613)
    Loot(FM, env, { guid = Corpse(2), item = 8170, qty = 2 })
    H.same(open.d, { ["14047"] = 4, ["8170"] = 2 }, "a skin")
    local chest, vein = Object(181083, 1), Object(324, 2)
    H.eq(FM.VEINS[324] ~= nil and FM.VEINS[181083] == nil, true, "a thorium vein and a chest")
    for _ = 1, 2 do
        Loot(FM, env, { guid = chest, coins = 1000 }, { guid = chest, item = 13444, qty = 2 })
        env.FireEvent("LOOT_CLOSED")
    end
    H.same({ open.c, open.d["13444"] }, { 1250, 2 }, "the chest once, opened again or not")
    for _ = 1, 3 do
        Loot(FM, env, { guid = vein, item = 10620 })
        FM.FarmLootReady() -- LOOT_READY once more for one window
        env.FireEvent("LOOT_CLOSED")
    end
    H.eq(open.d["10620"], 3, "three hits")
    H.same({ r.farm.mobs["10400"].l, r.farm.mobs["181083"], r.farm.mobs["324"] }, { 3, nil, nil }, "the farm log has the corpses alone")
    Wait(env, 600)
    To(env, nil)
    Loot(FM, env, { guid = Corpse(4), coins = 5 }, { guid = Object(181083, 3), coins = 5 })
    Wait(env, 60)
    H.same(r.runs.Tester.done[329].l, { { t = 100000, s = 600, c = 1250, d = { ["14047"] = 4, ["8170"] = 2, ["13444"] = 2, ["10620"] = 3 } } },
        "what was looted inside")
end)

H.test("run log: a run's character is forgotten with it (FRV-704)", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Characters.lua" })
    env.ForeverMarketDB = { realms = { ["TestRealm-Alliance"] = { charInfo = { Alt = { class = "ROGUE" }, Tester = { class = "HUNTER" } },
        runs = { Alt = { done = {} }, Tester = { done = {} } } } } }
    FM.InitializeSavedData()
    H.eq(FM.ForgetCharacter("Alt"), true, "forgotten")
    H.same(FM.R().runs, { Tester = { done = {} } }, "the other's stay")
end)

---------------------------------------------------------------- reading

local VALUES = { ["14047"] = 400, ["50"] = 10 }
local function ValueOf(key) return VALUES[key] end

H.test("run log: the median run, what the runs brought on average, the newest first (FRV-704)", function()
    local FM = Load()
    local list = { { t = 100, s = 900, c = 1000, d = { ["14047"] = 10 } }, { t = 200, s = 600, c = 90000, d = {} },
        { t = 300, s = 660, c = 2000, d = { ["14047"] = 5, ["50"] = 100, ["777"] = 3 } } }
    local sums = FM.RunSums(list, ValueOf) -- 5000, 90000, 5000 (an item without a price counts nothing)
    H.same({ sums.n, sums.seconds, sums.value }, { 3, 660, 5000 }, "the middle time and the middle gold")
    H.eq(math.floor(sums.mean), 33333, "the good one in the average")
    H.same({ sums.coins, sums.items }, { 2000, { ["14047"] = 5, ["50"] = 100, ["777"] = 3 } }, "the median run's loot")
    H.same({ sums.runs[1].t, sums.runs[2].t, sums.runs[3].t }, { 300, 200, 100 }, "the newest first")
    list[4] = { t = 400, s = 720, c = 7000, d = { ["50"] = 10 } } -- 7100
    sums = FM.RunSums(list, ValueOf)
    H.same({ sums.seconds, sums.value, sums.coins }, { 690, 6050, 4500 }, "of four the two in the middle, half of each")
    H.same(sums.items, { ["14047"] = 2.5, ["50"] = 55, ["777"] = 1.5 }, "their items")
    H.same({ FM.RunSums({}, ValueOf).n, FM.RunSums({ { t = 1, s = 600 } }, ValueOf).value }, { 0, 0 }, "none, and one without loot")
end)

H.test("run log: a run and a minute to reset, at most 5 an hour (FRV-704)", function()
    local FM = Load()
    H.same({ FM.RunsPerHour(540), FM.RunsPerHour(660), FM.RunsPerHour(1140), FM.RunsPerHour(180) }, { 5, 5, 3, 5 },
        "9 minutes would be 6: the game lets you into 5")
end)

H.test("run log: a dungeon's row from 2 runs: 12 and 14 minutes make 4.3 an hour (FRV-704)", function()
    local FM, env, r = Load()
    H.same({ FM.RunRows(nil, ValueOf), FM.RunRows({}, ValueOf) }, { {}, {} }, "no runs")
    To(env, STRATHOLME)
    Loot(FM, env, { guid = Corpse(1), coins = 10000 }, { guid = Corpse(1), item = 14047, qty = 10 })
    Wait(env, 720)
    To(env, nil)
    Wait(env, 60)
    H.same(FM.RunRows(r.runs.Tester, ValueOf), {}, "one says nothing about the next")
    To(env, STRATHOLME)
    Loot(FM, env, { guid = Corpse(2), coins = 20000 })
    Wait(env, 840)
    To(env, nil)
    Wait(env, 60)
    local rows = FM.RunRows(r.runs.Tester, ValueOf)
    local row = rows[1]
    H.same({ #rows, row.zone, row.mobName, row.id, row.conf }, { 1, "Stratholme", "your 2 runs", 329, "yours" }, "one row")
    H.same({ row.run.seconds, string.format("%.1f", row.kph), row.perKill }, { 780, "4.3", 17000 }, "13 minutes, the median run's gold")
    H.eq(math.floor(row.gph + 0.5), math.floor(17000 * 3600 / 840 + 0.5), "an hour of it")
    H.same(row.parts, { { key = "14047", rate = 5, value = 400, per = 2000 } }, "its items")
    H.eq(row.luck, 0, "two runs: the average is the median")
    -- one good drop in three runs: not in the gold an hour
    r.runs.Tester.done[329].l[3] = { t = 1, s = 780, c = 500000, d = {} }
    row = FM.RunRows(r.runs.Tester, ValueOf)[1]
    H.same({ row.perKill, row.luckKill, row.luck }, { 20000, 158000, row.kph * 158000 }, "in Luck")
end)

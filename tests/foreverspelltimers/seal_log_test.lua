local H = require("harness")

-- The seal meter's log without the client (FRV-848): what a fight's swings add up to, the saved log's limit and check,
-- the averages and cycle values that /fst seals prints, and the seal the dynamic mode chooses from them (FRV-843).

local NAMES = { [21084] = "Siegel der Rechtschaffenheit", [25737] = "Siegel der Rechtschaffenheit",
    [20375] = "Siegel des Befehls", [20424] = "Siegel des Befehls", [20283] = "Richturteil" }
local WEAPON = 13017

local function Load()
    return (H.LoadAddon("addons/ForeverSpellTimers", { "Spells.lua", "Core.lua", "SealCycle.lua", "SealLog.lua" }))
end

local function GetName(spellID)
    return NAMES[spellID]
end

-- A fight from a list of swings { at, seal, isLanded, extra fields }, counted by the seal cycle as in play
local function Fight(ns, swings, endAt)
    local cycle = ns.NewSealCycle()
    local fight = { startAt = 100, endAt = endAt, at = 5000, level = 38, weapon = WEAPON, speed = 2.9, swings = {},
        casts = {} }
    for i, entry in ipairs(swings) do
        local stacks, previous = ns.GetAllStacks(cycle, entry[1]), cycle.swings[#cycle.swings]
        ns.OnSwing(cycle, entry[2], entry[1])
        local swing = cycle.swings[#cycle.swings]
        if swing == previous then
            swing = { at = entry[1], seal = entry[2], isExtra = true }
        elseif entry[3] then
            ns.OnAuraChange(cycle, entry[1])
        end
        swing.stacks, swing.holy, swing.hasCast = stacks, entry.holy or 0, entry.hasCast
        fight.swings[i] = swing
    end
    fight.left = ns.GetAllStacks(cycle, endAt)
    return fight
end

H.test("a fight's tally: landed swings per seal, copies released and left, casts", function()
    local ns = Load()
    local fight = Fight(ns, {
        { 100, "righteousness", true, holy = 1 }, { 102.9, "righteousness", true, holy = 1 },
        { 105.8, "righteousness", false }, { 108.7, "righteousness", true, holy = 1 },
        { 111.6, "command", true, holy = 4 }, { 114.5, "righteousness", true, holy = 2, hasCast = true },
        { 117.4, "righteousness", true, holy = 1 }
    }, 120)
    fight.casts = { { at = 110, spellID = 20375 }, { at = 113, spellID = 20271 }, { at = 114.5, spellID = 20271 } }
    H.same(ns.TallyFight(fight, {}), {
        at = 5000, dur = 20, level = 38, weapon = WEAPON, speed = 2.9, group = false,
        swings = { "0.0 righteousness landed h1", "2.9 righteousness landed h1", "5.8 righteousness avoided",
            "8.7 righteousness landed h1", "11.6 command landed r3:righteousness h4",
            "14.5 righteousness landed r1:command h2 cast", "17.4 righteousness landed h1" },
        landed = { righteousness = 5, command = 1 }, released = { righteousness = 3, command = 1 },
        left = { righteousness = 2 }, casts = { [20375] = 1, [20271] = 2 }
    }, "record")
end)

H.test("a fight's tally: a swing that nothing tells of is neither landed nor avoided", function()
    local ns = Load()
    local record = ns.TallyFight(Fight(ns, {
        { 100, nil, false }, -- no seal and no copies: a landed one would change no buff either
        { 103, "righteousness", true }, { 103.05, "righteousness", false }, -- an extra attack
        { 106, nil, true }, -- releases without a seal
        { 109, "command", false } -- the fight ends within its window
    }, 109.1), {})
    H.same(record.swings, { "0.0 none untold", "3.0 righteousness landed", "3.0 righteousness untold",
        "6.0 none landed r1:righteousness", "9.0 command untold" }, "swings")
    H.same(record.landed, { righteousness = 1, none = 1 }, "landed")
    H.same(record.left, {}, "nothing left")
end)

H.test("a tally written again replaces the counts and keeps the totals", function()
    local ns = Load()
    local fight = Fight(ns, { { 100, "righteousness", false } }, 100.1)
    local record = ns.TallyFight(fight, { damage = { [6603] = 10 } })
    H.eq(record.swings[1], "0.0 righteousness untold", "at the end")
    fight.swings[1].landedAt, fight.swings[1].holy = 100.2, 1
    fight.left = { righteousness = 1 }
    ns.TallyFight(fight, record)
    H.same({ record.swings, record.landed, record.left, record.damage },
        { { "0.0 righteousness landed h1" }, { righteousness = 1 }, { righteousness = 1 }, { [6603] = 10 } }, "told late")
end)

H.test("a swing's text is read back", function()
    local ns = Load()
    H.same(ns.ParseSwing("5.8 command landed r3:righteousness h4 cast kill"), { at = 5.8, seal = "command",
        outcome = "landed", released = { righteousness = 3 }, holy = 4, hasCast = true, isKill = true }, "everything")
    H.same(ns.ParseSwing("8.7 none avoided"), { at = 8.7, seal = "none", outcome = "avoided", released = {}, holy = 0,
        hasCast = false, isKill = false }, "the shortest")
    H.eq(ns.ParseSwing("broken"), nil, "no swing")
end)

-- A record of the log as the averages read it
local function Record(changes)
    local record = { at = 5000, dur = 40, weapon = WEAPON, group = false, swings = {}, landed = {}, released = {},
        left = {}, casts = {}, session = 1, sessionDur = 42, damage = {} }
    for key, value in pairs(changes or {}) do record[key] = value end
    return record
end

H.test("the log: at most 200 fights, another shape or version is an empty one", function()
    local ns = Load()
    local log = ns.CleanSealLog(nil)
    H.same(log, { version = 1, fights = {} }, "nothing saved")
    for i = 1, 205 do ns.AddFight(log, Record({ at = i })) end
    H.eq(#log.fights, 200, "the limit")
    H.eq(log.fights[1].at .. " " .. log.fights[200].at, "6 205", "the oldest are dropped")
    H.eq(ns.CleanSealLog(log), log, "a good log stays")
    H.eq(#log.fights, 200, "with its fights")
    for _, broken in ipairs({ "text", {}, { version = 2, fights = { Record() } }, { version = 1, fights = 3 } }) do
        H.same(ns.CleanSealLog(broken), { version = 1, fights = {} }, "not a log")
    end
    H.eq(ns.IsNewerSealLog({ version = 2 }), true, "a newer version's log, whatever it holds")
    for _, saved in ipairs({ log, "text", {}, { version = "2" }, { version = 0 } }) do
        H.eq(ns.IsNewerSealLog(saved), false, "no newer log")
    end
    local mixed = { version = 1, since = "x", fights = { Record(), "text", { at = 1 }, Record({ damage = { [6603] = "x" } }),
        Record({ swings = { 3 } }), Record({ casts = 1 }), Record({ at = 7 }) } }
    H.eq(#ns.CleanSealLog(mixed).fights, 2, "broken fights are left out")
    H.eq(mixed.since, nil, "a broken time too")
    for _ = 1, 250 do mixed.fights[#mixed.fights + 1] = Record() end
    H.eq(#ns.CleanSealLog(mixed).fights, 200, "a saved log over the limit")
end)

H.test("a session of the damage meter belongs to one fight, until its IDs start over", function()
    local ns = Load()
    local log = ns.NewSealLog()
    local first, second = Record({ session = 12 }), Record({ at = 6000 })
    ns.AddFight(log, first)
    H.eq(ns.IsSessionTaken(log, second, 12), true, "taken")
    H.eq(ns.IsSessionTaken(log, first, 12), false, "not by the fight itself")
    H.eq(ns.IsSessionTaken(log, second, 13), false, "a new one")
    log.since = 5500
    H.eq(ns.IsSessionTaken(log, second, 12), false, "an ID from before the login")
end)

H.test("the averages: damage per chance, Holy hits per release, the other spells; what does not count is told", function()
    local ns = Load()
    local fights = {
        Record({ landed = { righteousness = 9, command = 3 }, released = { righteousness = 8, command = 2 },
            damage = { [6603] = 1200, [25737] = 340, [20424] = 500, [20283] = 90 },
            swings = { "5.8 command landed r3:righteousness h4", "8.7 command landed r3:righteousness h3",
                "11.6 command landed r3:righteousness h9 cast", "12 righteousness landed r1:command h2",
                "14 righteousness landed r1:command r2:fury h7", "15 righteousness avoided" } }),
        Record({ landed = { righteousness = 1, none = 2, other = 1 }, damage = { [6603] = 400, [20283] = 10, [7] = 200 } }),
        Record({ group = true, landed = { command = 50 } }),
        (function() local r = Record({ landed = { command = 50 } }) r.damage = nil return r end)(),
        Record({ sessionDur = 46, landed = { command = 50 } }),
        Record({ weapon = 1, landed = { command = 50 } })
    }
    H.same(ns.SealAverages(fights, WEAPON, GetName), {
        fights = 2, landed = 16, leftOut = { group = 1, noTotals = 1, length = 1 }, white = 100,
        seals = { righteousness = { total = 340, chances = 18, perChance = 340 / 18 },
            command = { total = 500, chances = 5, perChance = 100 } },
        releases = { { seal = "command", copies = 1, count = 1, hits = 2 },
            { seal = "righteousness", copies = 3, count = 2, hits = 7 } },
        others = { { spellID = 7, total = 200 }, { spellID = 20283, total = 100 } }
    }, "averages")
    H.eq(ns.SealAverages({}, WEAPON, GetName).white, nil, "nothing to divide")
end)

-- The chances of a fight that is this one swing: "righteousness command", "-" for a seal without any
local function ChancesOf(text)
    local ns = Load()
    local swing = ns.ParseSwing(text)
    local averages = ns.SealAverages({ Record({ swings = { text }, landed = { [swing.seal] = 1 },
        released = swing.released, damage = { [6603] = 200 } }) }, WEAPON, GetName)
    H.eq(averages.landed .. " " .. averages.white, "1 200", "the white hit landed: " .. text)
    local function Of(key) return averages.seals[key] and averages.seals[key].chances or "-" end
    return Of("righteousness") .. " " .. Of("command")
end

H.test("the swing that kills the target gives no chance to a seal with nothing left to hit (FRV-870)", function()
    for text, expected in pairs({
        -- the last swings of the maintainer's first log, whose fights do not tell the death
        ["18.0 righteousness landed"] = "- -", ["15.4 command landed r3:righteousness h2"] = "2 -",
        ["22.6 righteousness landed r2:command"] = "- -", ["19.0 righteousness landed r3:command h2"] = "1 3",
        ["31.9 command landed"] = "- 1",
        -- the death told
        ["31.9 command landed kill"] = "- -", ["31.9 command landed h1 kill"] = "- 1",
        ["9.0 none landed r2:command kill"] = "- -", ["9.0 righteousness landed r2:command kill"] = "- -",
        -- a Holy hit killed it, not the white one: every seal had its chance, also one that did not hit
        ["9.0 righteousness landed h1 kill"] = "1 -", ["9.0 righteousness landed r2:command h1 kill"] = "1 2",
        ["9.0 righteousness landed r2:command h2 kill"] = "1 2", ["9.0 command landed r3:righteousness h3 kill"] = "3 1",
        -- a normal swing
        ["5.8 command landed r3:righteousness h3"] = "3 1", ["5.8 command landed r3:righteousness h4"] = "3 1",
        ["8.7 righteousness landed r1:command h1"] = "1 1", ["8.7 righteousness landed h2 cast"] = "1 -"
    }) do
        H.eq(ChancesOf(text), expected, text)
    end
end)

H.test("the averages look at the newest 100 fights with the weapon", function()
    local ns = Load()
    local fights = {}
    for i = 1, 150 do
        fights[i] = Record({ weapon = i % 5 == 0 and 1 or WEAPON, landed = { command = 1 },
            damage = { [6603] = i <= 25 and 1000 or 10 } })
    end
    local averages = ns.SealAverages(fights, WEAPON, GetName)
    H.eq(averages.fights .. " " .. averages.white, "100 10", "120 with it, the oldest 20 left out")
end)

H.test("the cycles: (2N x a + 2b) / (N + 1) with N stacks, nothing below 30 chances (FRV-947)", function()
    local ns = Load()
    local function Averages(chances)
        return { seals = { righteousness = { perChance = 20, chances = 30 }, command = { perChance = 40, chances = chances } } }
    end
    for count, values in ipairs({ { 60, 60 }, { 160 / 3, 200 / 3 }, { 50, 70 } }) do
        H.eq(ns.CycleValue(Averages(30), "righteousness", "command", count), values[1], "Righteousness stacked, " .. count)
        H.eq(ns.CycleValue(Averages(30), "command", "righteousness", count), values[2], "Command stacked, " .. count)
    end
    H.eq(ns.CycleValue(Averages(29), "command", "righteousness", 3), nil, "too few chances")
    H.eq(ns.CycleValue(Averages(30), "command", "fury", 3), nil, "a seal without data")
end)

H.test("the averages: Judgement and Holy Strike per cast, whatever seal or rank did the damage (FRV-843)", function()
    local ns = Load()
    local fights = {
        -- judged with Righteousness, Command (rank 2 and 3) and Fury, one of them missed; Holy Strike in two ranks
        Record({ casts = { [20271] = 5, [2495] = 2, [20424] = 9 }, damage = { [20283] = 100, [20963] = 60, [20964] = 70,
            [1311650] = 20, [2495] = 300 } }),
        Record({ casts = { [20271] = 1, [5569] = 1 }, damage = { [20283] = 50, [5569] = 60, [7] = 1000 } }),
        Record({ group = true, casts = { [20271] = 50 }, damage = { [20283] = 1 } }),
        Record({ weapon = 1, casts = { [2495] = 50 }, damage = { [2495] = 1 } })
    }
    local averages = ns.SealAverages(fights, WEAPON, GetName)
    H.same(averages.judgement, { total = 300, casts = 6, perCast = 50 }, "Judgement")
    H.same(averages.holyStrike, { total = 360, casts = 3, perCast = 120 }, "Holy Strike")
    averages = ns.SealAverages({ Record({ casts = { [20271] = 2 } }) }, WEAPON, GetName)
    H.same({ averages.judgement, averages.holyStrike }, { { total = 0, casts = 2, perCast = 0 } }, "missed twice, never cast")
end)

H.test("the dynamic mode's seal: the higher damage per chance, 30 chances of both, left only by more than 10% (FRV-843)", function()
    local ns = Load()
    -- righteousness: 20 damage per chance; command: this much
    local function Pick(command, current, righteousnessChances, commandChances)
        return ns.PickMeasuredSeal({ seals = { righteousness = { perChance = 20, chances = righteousnessChances or 30 },
            command = { perChance = command, chances = commandChances or 30 } } }, current)
    end
    for _, case in ipairs({
        -- command's damage per chance, the seal it stacks now, the choice
        { 20.1, nil, "command" }, { 19.9, nil, "righteousness" }, { 20, nil, "righteousness" },
        { 21.9, "righteousness", "righteousness" }, { 22, "righteousness", "righteousness" },
        { 22.1, "righteousness", "command" }, { 18.2, "command", "command" }, { 18.1, "command", "righteousness" },
        { 40, "command", "command" }, { 5, "righteousness", "righteousness" }
    }) do
        H.eq(Pick(case[1], case[2]), case[3], case[1] .. " against 20, now " .. tostring(case[2]))
    end
    -- not both measured: no choice yet, or the one it has
    for _, current in ipairs({ false, "righteousness", "command" }) do
        H.eq(Pick(40, current or nil, 29), current or nil, "too few chances of Righteousness, now " .. tostring(current))
        H.eq(Pick(40, current or nil, 30, 29), current or nil, "too few of Command, now " .. tostring(current))
        H.eq(Pick(0, current or nil), current or nil, "no damage of Command was found, now " .. tostring(current))
    end
    H.eq(ns.PickMeasuredSeal(ns.SealAverages({}, WEAPON, GetName)), nil, "an empty log")
end)

H.test("the log keeps the dynamic mode's choice per weapon, also without its fights; a broken one is dropped (FRV-843)", function()
    local ns = Load()
    local log = ns.NewSealLog()
    ns.AddFight(log, Record({ weapon = 1 }))
    log.choices = { [1] = "command", [2] = "righteousness", [3] = "fury", [4] = 7, x = "command" }
    H.same(ns.CleanSealLog(log).choices, { [1] = "command", [2] = "righteousness" }, "choices")
    log.choices = "command"
    H.eq(ns.CleanSealLog(log).choices, nil, "no table")
    H.eq(#log.fights, 1, "the fights stay")
end)

H.test("swings with Seal of Wisdom or Light are another seal's: they change no choice between the damage seals (FRV-1066, FRV-1206)", function()
    local ns = Load()
    -- first, later: the ranks of the other seal that is up in between, nil for none
    local function Averages(first, later)
        local fights = {}
        for i = 1, 20 do
            local swings, at = {}, 100
            local function Add(seal, count, holy)
                for _ = 1, count do
                    swings[#swings + 1] = { at, seal, true, holy = holy }
                    at = at + 3
                end
            end
            Add("righteousness", 3, 1)
            -- the hit that releases the 3 copies
            swings[#swings + 1] = { at, "command", true, holy = 4 }
            at = at + 3
            -- low mana or health: another seal, whose first hit releases Command's one copy
            swings[#swings + 1] = { at, first and ns.SealKey(first) or nil, true, holy = 1 }
            at = at + 3
            if first then Add(ns.SealKey(later), 4, 0) end
            local record = ns.TallyFight(Fight(ns, swings, at + 1), { damage = { [25737] = 300, [20424] = 200, [6603] = 500 } })
            record.session, record.sessionDur = i, record.dur
            fights[i] = record
        end
        return ns.SealAverages(fights, WEAPON, GetName)
    end
    local without = Averages()
    for _, with in ipairs({ Averages(20166, 20357), Averages(20165, 20349) }) do
        H.eq(with.fights, 20, "the fights count")
        H.eq(with.seals.command.chances, 40, "enough of both seals to choose")
        H.same(with.seals, without.seals, "each damage seal's chances and damage")
        H.same({ with.landed, with.white, with.fights }, { 180, 10000 / 180, 20 }, "the white hits")
        H.same({ with.seals.other, with.seals.wisdom, with.seals.light }, {}, "no value of its own")
        for _, current in ipairs({ "righteousness", "command" }) do
            H.eq(ns.PickMeasuredSeal(with, current), "command", "the choice after " .. current)
            H.eq(ns.PickMeasuredSeal(without, current), "command", "the same without them")
        end
    end
end)

H.test("the averages are the same whether Seal of Wisdom and Light are told apart or logged as another seal (FRV-1252)", function()
    local ns = Load()
    -- one fight at low mana and low health; name: how the log calls each seal
    local function Averages(name)
        local swings, at = {}, 100
        for _, entry in ipairs({ { "righteousness", 3, 1 }, { "wisdom", 3, 0 }, { "righteousness", 3, 1 }, { "command", 1, 4 },
            { "light", 3, 0 }, { "command", 1, 1 }, { "wisdom", 2, 0 } }) do
            for _ = 1, entry[2] do
                swings[#swings + 1] = { at, name(entry[1]), true, holy = entry[3] }
                at = at + 3
            end
        end
        local record = ns.TallyFight(Fight(ns, swings, at + 1), { damage = { [25737] = 300, [20424] = 200, [6603] = 500 } })
        record.session, record.sessionDur = 1, record.dur
        return ns.SealAverages(ns.CleanSealLog({ version = 1, fights = { record } }).fights, WEAPON, GetName), record
    end
    local apart, record = Averages(function(seal) return seal end)
    local before = Averages(function(seal) return ns.CYCLE_SEALS[seal] and seal or "other" end)
    H.same(record.landed, { righteousness = 6, command = 2, wisdom = 5, light = 3 }, "the log tells them apart")
    H.eq(ns.ParseSwing(record.swings[7]).released.wisdom, 3, "and what a damage seal released")
    H.same(apart.seals, before.seals, "each damage seal's chances and damage")
    H.same({ apart.fights, apart.landed, apart.white, apart.others }, { before.fights, before.landed, before.white, before.others }, "the rest")
end)

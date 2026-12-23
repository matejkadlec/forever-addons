local H = require("harness")

-- The Unsealed Wrath seal cycle without the client (FRV-833): the seal pair for a weapon's base speed, the Echo stacks
-- counted from swings and the change of the buffs that a landed one brings (FRV-846) or taken from the buffs, and the
-- next step with the swings it takes.

local function Load()
    return (H.LoadAddon("addons/ForeverSpellTimers", { "Spells.lua", "Core.lua", "SealCycle.lua" }))
end

-- One swing; one that lands changes an Echo buff, and the client tells that change on the swing's own frame
local function Swing(ns, cycle, seal, at, landed)
    ns.OnSwing(cycle, seal, at)
    if landed then ns.OnAuraChange(cycle, at) end
end

-- The next step as "action seal stacks/target"; target: the number of "Switch seals at", 3 by default
local function Step(ns, cycle, pair, active, now, target)
    local step = ns.NextSealStep(cycle, pair, target or 3, active, now)
    return string.format("%s %s %d/%d", step.action, step.seal, step.stacks, step.target)
end

H.test("the pair follows the weapon's base speed", function()
    local ns = Load()
    for _, case in ipairs({
        { 3.8, "command", "righteousness" }, { 3.3, "command", "righteousness" },
        { 3.2, "righteousness", "command" }, { 2.6, "righteousness", "command" },
        { 2.5, "righteousness", "fury" }, { 1.5, "righteousness", "fury" },
        -- a float next to a limit is that limit
        { 3.2999999, "command", "righteousness" }, { 2.5999999, "righteousness", "command" }
    }) do
        local pair = ns.PickSealPair(case[1])
        H.same({ pair.stack, pair.release }, { case[2], case[3] }, "speed " .. case[1])
    end
    H.eq(ns.PickSealPair(nil), nil, "no weapon")
end)

H.test("the pair uses only seals the character knows, in each speed band (FRV-940)", function()
    local ns = Load()
    local CR, RC, RF = "command righteousness", "righteousness command", "righteousness fury"
    -- the seals that are known, then the pair of a slow, a middle and a fast weapon
    for _, case in ipairs({
        { { "righteousness", "command", "fury" }, CR, RC, RF },
        { { "righteousness", "fury" }, RF, RF, RF },
        { { "righteousness", "command" }, CR, RC, RC },
        { { "righteousness" } },
        { { "command", "fury" } },
        { {} }
    }) do
        local known = {}
        for _, key in ipairs(case[1]) do known[key] = true end
        local name = #case[1] > 0 and table.concat(case[1], ", ") or "none"
        for i, speed in ipairs({ 3.6, 2.9, 1.8 }) do
            local pair = ns.PickKnownPair(speed, known)
            H.eq(pair and pair.stack .. " " .. pair.release, case[i + 1], name .. " at " .. speed)
        end
        H.eq(ns.HasKnownPair(known), case[2] ~= nil, name .. ": a pair at all")
        H.eq(ns.PickKnownPair(nil, known), nil, name .. ": no weapon")
    end
end)

H.test("a step's table is filled again when it is given, a new one without it (FRV-945)", function()
    local ns = Load()
    local cycle, pair = ns.NewSealCycle(), ns.PickSealPair(2.8)
    Swing(ns, cycle, "righteousness", 1, true)
    local step = ns.NextSealStep(cycle, pair, 3, "righteousness", 2)
    local again = ns.NextSealStep(cycle, pair, 3, "righteousness", 20, nil, nil, step)
    H.eq(again, step, "the same table")
    H.same(again, ns.NextSealStep(cycle, pair, 3, "righteousness", 20), "with nothing left of the step before")
    H.eq(ns.NextSealStep(cycle, pair, 3, "righteousness", 20) == step, false, "one to keep without it")
end)

H.test("the speed in a tooltip's text, in any language's number format", function()
    local ns = Load()
    H.eq(ns.ParseWeaponSpeed("Speed 3.30"), 3.3, "English")
    H.eq(ns.ParseWeaponSpeed("Tempo 2,60"), 2.6, "a decimal comma")
    for _, text in ipairs({ "Mace", "Two-Hand", "", "Item Level 45", "0.50", "120.5" }) do
        H.eq(ns.ParseWeaponSpeed(text), nil, "no speed: " .. text)
    end
    H.eq(ns.ParseWeaponSpeed(nil), nil, "no text")
end)

H.test("the cycle's seals: every rank is one the seal bar tracks", function()
    local ns = Load()
    local tracked = {}
    for _, entry in ipairs(ns.SPELLS) do
        if entry.key == "paladinSeals" then
            for _, id in ipairs(entry.spellIDs) do tracked[id] = true end
        end
    end
    for key, seal in pairs(ns.CYCLE_SEALS) do
        for _, id in ipairs(seal.spellIDs) do
            H.eq(tracked[id], true, seal.name .. " " .. id)
            H.eq(ns.SealKey(id), key, "the key of " .. id)
        end
    end
    H.eq(ns.SealKey(20164), "other", "Seal of Justice")
    H.eq(ns.SealKey(nil), nil, "no seal")
end)

H.test("a whole cycle: stack, switch, release, start again", function()
    local ns = Load()
    local cycle, pair = ns.NewSealCycle(), ns.PickSealPair(2.8)
    H.eq(Step(ns, cycle, pair, nil, 0), "start righteousness 0/3", "no seal yet")
    H.eq(Step(ns, cycle, pair, "righteousness", 0), "stack righteousness 0/3", "the seal is up")
    Swing(ns, cycle, "righteousness", 1, true)
    H.eq(Step(ns, cycle, pair, "righteousness", 1), "stack righteousness 1/3", "one stack, on the swing's own frame")
    Swing(ns, cycle, "righteousness", 2, true)
    Swing(ns, cycle, "righteousness", 4, true)
    H.eq(Step(ns, cycle, pair, "righteousness", 4), "switch command 3/3", "enough stacks")
    H.eq(Step(ns, cycle, pair, "command", 5), "release command 3/3", "the other seal is up")
    Swing(ns, cycle, "command", 7, false)
    H.eq(Step(ns, cycle, pair, "command", 7.7), "release command 3/3", "a dodge releases nothing")
    Swing(ns, cycle, "command", 10, true)
    H.eq(Step(ns, cycle, pair, "command", 10), "start righteousness 0/3", "released")
    H.eq(ns.GetEchoStacks(cycle, "command", 10.2), 1, "and that hit stored the other seal")
end)

H.test("what adds a stack: only a swing whose buff change came with it, at most 3, for 15 seconds", function()
    local ns = Load()
    local cycle = ns.NewSealCycle()
    local function Stacks(now) return ns.GetEchoStacks(cycle, "command", now) end
    for i = 1, 3 do
        Swing(ns, cycle, "command", i * 3, false)
        H.eq(Stacks(i * 3 + 0.2), 0, "a miss, dodge or parry changes no buff: swing " .. i)
    end
    ns.OnSwing(cycle, "command", 20)
    H.eq(ns.OnAuraChange(cycle, 20.3), false, "a change 0.3 s after the swing is something else's")
    H.eq(Stacks(20.4), 0, "so the swing stays a miss")
    ns.OnSwing(cycle, "command", 22)
    H.eq(ns.OnAuraChange(cycle, 22.11), true, "a change one server tick later is the swing's")
    H.eq(Stacks(22.11), 1, "counted at once")
    H.eq(ns.OnAuraChange(cycle, 22.2), false, "another change right after it")
    H.eq(Stacks(22.2), 1, "counts nothing more")
    for i = 1, 3 do Swing(ns, cycle, "command", 23 + i, true) end
    H.eq(Stacks(26.2), 3, "never more than 3")
    H.eq(Stacks(40.9), 3, "15 seconds from the last hit")
    H.eq(Stacks(41), 0, "then gone")
    Swing(ns, cycle, "command", 50, true)
    H.eq(Stacks(50.2), 1, "a new hit starts at 1")
    Swing(ns, cycle, nil, 53, true)
    H.eq(Stacks(53.2), 0, "a hit without a seal uses them up")
    Swing(ns, cycle, "command", 56, true)
    ns.ClearEchoes(cycle)
    H.eq(Stacks(56.2), 0, "death")
end)

H.test("a release counts only when its swing lands: a miss keeps the stacks, their time and the step (FRV-846)", function()
    local ns = Load()
    local cycle, pair = ns.NewSealCycle(), ns.PickSealPair(2.8)
    for i = 1, 3 do Swing(ns, cycle, "righteousness", i * 2.5, true) end
    H.eq(Step(ns, cycle, pair, "command", 8), "release command 3/3", "ready to release")
    Swing(ns, cycle, "command", 10, false)
    -- the next change of the buffs comes after the swing's own time: another buff, a seal cast
    ns.OnAuraChange(cycle, 10.6)
    H.eq(Step(ns, cycle, pair, "command", 10.7), "release command 3/3", "the missed release keeps them")
    H.eq(ns.NextSealStep(cycle, pair, 3, "command", 10.7).secondsLeft, 12, "and their time")
    Swing(ns, cycle, "command", 12.5, true)
    H.eq(Step(ns, cycle, pair, "command", 12.5), "start righteousness 0/3", "the next hit releases them, at once")
end)

H.test("the player's own cast: its change of the buffs counts only a swing of its frame; an earlier one waits (FRV-846)", function()
    local ns = Load()
    local cycle = ns.NewSealCycle()
    for i = 1, 3 do Swing(ns, cycle, "righteousness", i * 2.5, true) end
    -- a release that was dodged, then a seal cast 0.2 s later: the seal's change comes on the cast's frame
    H.eq(ns.OnSwing(cycle, "command", 10), false, "the release waits")
    H.eq(ns.OnAuraChange(cycle, 10.2, true), false, "the cast's change is not the swing's")
    H.eq(ns.GetEchoStacks(cycle, "righteousness", 10.3), 3, "the stacks stay")
    H.eq(ns.GetEchoStacks(cycle, "command", 10.3), 0, "nothing stored")
    -- a release that landed, its change one server tick later, a cast's change in between
    ns.OnSwing(cycle, "command", 12.5)
    H.eq(ns.OnAuraChange(cycle, 12.55, true), false, "a cast's change first")
    H.eq(ns.OnAuraChange(cycle, 12.6), true, "then the swing's own")
    H.eq(ns.GetEchoStacks(cycle, "righteousness", 12.6), 0, "released")
    -- a swing and a cast on one frame, the cast after the swing
    ns.OnSwing(cycle, "righteousness", 15)
    H.eq(ns.OnAuraChange(cycle, 15, true), true, "the change on that frame counts the swing")
    H.eq(ns.GetEchoStacks(cycle, "righteousness", 15), 1, "counted")
    -- a cast's change just before a swing on its frame is not the swing's
    ns.OnAuraChange(cycle, 17.5, true)
    H.eq(ns.OnSwing(cycle, "righteousness", 17.5), false, "the swing waits for its own change")
    H.eq(ns.OnAuraChange(cycle, 17.6), true, "which counts it")
    H.eq(ns.GetEchoStacks(cycle, "righteousness", 17.6), 2, "two stacks")
end)

H.test("the time left: whole seconds from the last hit that added a stack, 1 in the last one, nil without stacks", function()
    local ns = Load()
    local cycle, pair = ns.NewSealCycle(), ns.PickSealPair(2.8)
    local function Left(now) return ns.GetEchoSecondsLeft(cycle, "righteousness", now) end
    H.eq(Left(1), nil, "no stack yet")
    Swing(ns, cycle, "righteousness", 1.1, true)
    for _, case in ipairs({ { 1.1, 15 }, { 1.4, 15 }, { 2.2, 14 }, { 4.2, 12 }, { 15, 2 }, { 15.2, 1 }, { 16, 1 } }) do
        H.eq(Left(case[1]), case[2], "at " .. case[1])
    end
    H.eq(Left(16.2), nil, "run out")
    Swing(ns, cycle, "righteousness", 4.1, false)
    H.eq(Left(5.2), 11, "a dodge does not start it again")
    Swing(ns, cycle, "righteousness", 7.1, true)
    H.eq(Left(8.2), 14, "a hit does")
    H.eq(ns.NextSealStep(cycle, pair, 3, "command", 8.2).secondsLeft, 14, "the releasing swing: the time of what it releases")
    Swing(ns, cycle, "command", 10.1, true)
    H.eq(ns.NextSealStep(cycle, pair, 3, "command", 11).secondsLeft, nil, "released: the other seal's Echo is not meant")
    -- sums of floats must not show 16
    for i = 1, 200 do
        ns.SetEchoes(cycle, { righteousness = { stacks = 1, expires = i * 1234.567 + 15 } }, 0)
        H.eq(Left(i * 1234.567), 15, "right after a hit, " .. i)
    end
end)

H.test("the buff change: on the swing's frame, a server tick later or just before it on that frame; counted once", function()
    local ns = Load()
    local cycle = ns.NewSealCycle()
    local function Stacks(now) return ns.GetEchoStacks(cycle, "command", now) end
    H.eq(ns.OnSwing(cycle, "command", 1), false, "nothing is told yet")
    H.eq(Stacks(1), 0, "nothing is counted ahead")
    H.eq(ns.OnAuraChange(cycle, 1), true, "the change on the swing's frame")
    H.eq(Stacks(1), 1, "counts at once")
    ns.OnAuraChange(cycle, 1.05)
    H.eq(Stacks(1.1), 1, "and only once")
    ns.OnSwing(cycle, "command", 4)
    ns.OnAuraChange(cycle, 4.6)
    H.eq(Stacks(4.7), 1, "a change long after a dodge adds nothing")
    ns.OnAuraChange(cycle, 7)
    H.eq(ns.OnSwing(cycle, "command", 7), true, "a change told just before the swing's event, on its frame")
    H.eq(Stacks(7), 2, "counts at once too")
    ns.OnAuraChange(cycle, 9.95)
    H.eq(ns.OnSwing(cycle, "command", 10), false, "one on the frame before is something else's")
    H.eq(Stacks(10.7), 2, "so nothing is counted")
    ns.OnSwing(cycle, "command", 13)
    ns.OnAuraChange(cycle, 13.11)
    H.eq(ns.DescribeSwings(cycle), "landed +0.00 s, no buff change, landed +0.00 s, no buff change, landed +0.11 s",
        "for /fst debug")
    H.eq(ns.DescribeSwings(ns.NewSealCycle()), "none", "no swing yet")
end)

H.test("two swings close together: an extra attack stores nothing; a swing whose change never came is a miss", function()
    local ns = Load()
    local cycle = ns.NewSealCycle()
    ns.OnSwing(cycle, "command", 1)
    H.eq(ns.OnSwing(cycle, "command", 1.05), false, "an extra attack")
    ns.OnAuraChange(cycle, 1.05)
    H.eq(ns.GetEchoStacks(cycle, "command", 1.1), 1, "one stack for both")
    ns.OnAuraChange(cycle, 1.1)
    H.eq(ns.GetEchoStacks(cycle, "command", 1.1), 1, "a second change stores nothing either")
    ns.OnSwing(cycle, "command", 3)
    ns.OnSwing(cycle, "command", 5)
    ns.OnAuraChange(cycle, 5)
    H.eq(ns.GetEchoStacks(cycle, "command", 5), 2, "the swing before, without its change, is no hit")
end)

H.test("a readable buff wins over the count and is not counted twice", function()
    local ns = Load()
    local cycle = ns.NewSealCycle()
    Swing(ns, cycle, "command", 1, true)
    ns.SetEchoes(cycle, { command = { stacks = 3, expires = 16 } }, 2)
    H.eq(ns.GetEchoStacks(cycle, "command", 2), 3, "the buff's stacks")
    ns.SetEchoes(cycle, {}, 3)
    H.eq(ns.GetEchoStacks(cycle, "command", 3), 0, "no buff")
    Swing(ns, cycle, "command", 3, true)
    H.eq(ns.SetEchoes(cycle, {}, 4, true), false, "no buff in a fight can mean a hidden one")
    H.eq(ns.GetEchoStacks(cycle, "command", 4), 1, "so the count stays")
    H.eq(ns.SetEchoes(cycle, { command = { stacks = 2, expires = 19 } }, 4, true), true, "a buff in a fight is taken")
    ns.SetEchoes(cycle, {}, 4.5, false)

    -- the first hit of a fight: the buff is read once more, then the client hides it
    ns.OnSwing(cycle, "command", 5)
    ns.SetEchoes(cycle, { command = { stacks = 1, expires = 20 } }, 5)
    ns.OnAuraChange(cycle, 5.1)
    H.eq(ns.GetEchoStacks(cycle, "command", 5.2), 1, "already in the buff")
    ns.OnSwing(cycle, "command", 8)
    ns.SetEchoes(cycle, { command = { stacks = 1, expires = 20 } }, 8)
    ns.OnAuraChange(cycle, 8.1)
    H.eq(ns.GetEchoStacks(cycle, "command", 8.2), 2, "the buff did not have it yet")
end)

H.test("steps: other seals, too few stacks", function()
    local ns = Load()
    local cycle, pair = ns.NewSealCycle(), ns.PickSealPair(2.8)
    ns.SetEchoes(cycle, { righteousness = { stacks = 3, expires = 100 } }, 0)
    H.eq(Step(ns, cycle, pair, nil, 1), "switch command 3/3", "the seal ran out, the stacks are there")
    ns.SetEchoes(cycle, { righteousness = { stacks = 1, expires = 100 } }, 0)
    H.eq(Step(ns, cycle, pair, "other", 1), "release command 1/3", "another seal: the next hit releases it (FRV-878)")
    H.eq(Step(ns, cycle, pair, "command", 1), "release command 1/3", "switched early: the next hit uses it up anyway")
end)

H.test("steps: how many swings are left", function()
    local ns = Load()
    local cycle, pair = ns.NewSealCycle(), ns.PickSealPair(2.8)
    local function Left(active, now) return ns.NextSealStep(cycle, pair, 3, active, now).swings end
    for stacks = 0, 2 do
        ns.SetEchoes(cycle, { righteousness = stacks > 0 and { stacks = stacks, expires = 100 } or nil }, 0)
        H.eq(Left("righteousness", 1), 3 - stacks, stacks .. " stacks")
    end
    H.eq(Left("command", 1), 1, "the releasing swing")
end)

H.test("steps: stacks that would end before the rest of the swings are released, if a swing still can", function()
    local ns = Load()
    local pair = ns.PickSealPair(3.8)
    -- a hit at 0 stores the first stack, it ends at 15; the swings come every 3.8 seconds
    local function Start(speed)
        local cycle = ns.NewSealCycle()
        ns.OnSwing(cycle, "command", 0, speed)
        ns.OnAuraChange(cycle, 0)
        return cycle
    end
    local cycle = Start(3.8)
    H.eq(Step(ns, cycle, pair, "command", 1), "stack command 1/3", "swings at 3.8 and 7.6 are in time")
    for i = 1, 2 do Swing(ns, cycle, "command", i * 3.8, false) end
    H.eq(Step(ns, cycle, pair, "command", 8.3), "switch righteousness 1/3", "two dodges: 11.4 is in time, 15.2 is not")
    H.eq(Step(ns, cycle, pair, "righteousness", 9), "release righteousness 1/3", "the other seal is up")
    H.eq(Step(ns, cycle, pair, nil, 9), "start command 1/3", "without a seal there is nothing to hold on to")
    Swing(ns, cycle, "command", 11.4, false)
    H.eq(Step(ns, cycle, pair, "command", 12.1), "stack command 1/3", "no swing left that could release it")

    cycle = Start(3.8)
    H.eq(Step(ns, cycle, pair, "command", 11), "stack command 1/3", "out of reach: two swings from now on are in time")
    H.eq(Step(ns, cycle, pair, "command", 11.3), "switch righteousness 1/3", "and now they are not")

    -- the client hides the time to the next swing: the weapon's speed stands for it
    cycle = Start(nil)
    H.eq(ns.NextSealStep(cycle, pair, 3, "command", 11.3, 3.8).action, "switch", "the weapon's speed")
    H.eq(ns.NextSealStep(cycle, pair, 3, "command", 11.3).action, "stack", "no speed at all")
    -- haste: the swing's own time counts, not the weapon's
    cycle = Start(2)
    H.eq(ns.NextSealStep(cycle, pair, 3, "command", 11.3, 3.8).action, "stack", "a faster swing")

    -- the swing whose change of the buffs can still come is one of the two that are needed
    cycle = Start(3.8)
    ns.OnSwing(cycle, "command", 11.1, 3.8)
    H.eq(Step(ns, cycle, pair, "command", 11.2), "stack command 1/3", "11.1 and 14.9")
    H.eq(Step(ns, cycle, pair, "command", 11.5), "switch righteousness 1/3", "no change came: 14.9 and 18.7")
end)

H.test("a third stack that the buff shows as refreshed is the last swing's (FRV-848)", function()
    local ns = Load()
    local cycle = ns.NewSealCycle()
    ns.SetEchoes(cycle, { righteousness = { stacks = 3, expires = 110 } }, 100, false)
    ns.OnSwing(cycle, "righteousness", 103)
    ns.SetEchoes(cycle, { righteousness = { stacks = 3, expires = 110 } }, 103, false)
    H.eq(cycle.swings[1].landedAt, nil, "another buff's change")
    ns.SetEchoes(cycle, { righteousness = { stacks = 3, expires = 118 } }, 103, false)
    H.eq(cycle.swings[1].landedAt, 103, "refreshed")
    H.eq(cycle.pending, nil, "and not counted again")
end)

H.test("Switch seals at 1, 2 or 3: every weapon counts to that number (FRV-856)", function()
    local ns = Load()
    for _, speed in ipairs({ 1.8, 2.9, 3.6 }) do
        local pair = ns.PickSealPair(speed)
        for target = 1, 3 do
            local name = speed .. " to " .. target
            local cycle = ns.NewSealCycle()
            for hits = 0, target - 1 do
                H.eq(Step(ns, cycle, pair, pair.stack, hits * speed + 0.1, target),
                    string.format("stack %s %d/%d", pair.stack, hits, target), name)
                H.eq(ns.NextSealStep(cycle, pair, target, pair.stack, hits * speed + 0.1).swings, target - hits,
                    name .. ": swings left after " .. hits)
                Swing(ns, cycle, pair.stack, (hits + 1) * speed, true)
            end
            local now = target * speed + 0.1
            H.eq(Step(ns, cycle, pair, pair.stack, now, target),
                string.format("switch %s %d/%d", pair.release, target, target), name .. ": enough")
            H.eq(Step(ns, cycle, pair, pair.release, now, target),
                string.format("release %s %d/%d", pair.release, target, target), name .. ": the other seal is up")
        end
    end
end)

H.test("Switch seals at: a number lowered below the stacks that are up asks for the other seal (FRV-856)", function()
    local ns = Load()
    local cycle, pair = ns.NewSealCycle(), ns.PickSealPair(2.9)
    for i = 1, 2 do Swing(ns, cycle, "righteousness", i * 2.9, true) end
    H.eq(Step(ns, cycle, pair, "righteousness", 6, 3), "stack righteousness 2/3", "two of three")
    H.eq(Step(ns, cycle, pair, "righteousness", 6, 2), "switch command 2/2", "lowered to 2")
    H.eq(Step(ns, cycle, pair, "righteousness", 6, 1), "switch command 2/1", "lowered to 1")
    H.eq(Step(ns, cycle, pair, "command", 6, 1), "release command 2/1", "all of them are released")
end)

H.test("stacks that would run out early, with 2 stacks to collect (FRV-856)", function()
    local ns = Load()
    local cycle, pair = ns.NewSealCycle(), ns.PickSealPair(3.8)
    ns.OnSwing(cycle, "command", 0, 3.8)
    ns.OnAuraChange(cycle, 0)
    for i = 1, 2 do Swing(ns, cycle, "command", i * 3.8, false) end
    H.eq(Step(ns, cycle, pair, "command", 8.3, 3), "switch righteousness 1/3", "two more swings are too many")
    H.eq(Step(ns, cycle, pair, "command", 8.3, 2), "stack command 1/2", "one more is in time")
end)

H.test("readable buffs: a swing that released another seal's stacks landed, stacks that ran out say nothing (FRV-851)", function()
    local ns = Load()
    -- 2 stacks of righteousness until 110, a swing with this seal at 103, no Echo left at readAt
    local function Swung(seal, readAt, expires)
        local cycle = ns.NewSealCycle()
        ns.SetEchoes(cycle, { righteousness = { stacks = 2, expires = expires or 110 } }, 100, false)
        ns.OnSwing(cycle, seal, 103)
        H.eq(ns.SetEchoes(cycle, {}, readAt, false), true, "the buffs can be read")
        return cycle.swings[1].landedAt, cycle
    end
    for _, seal in ipairs({ "none", "other", "command" }) do
        local landedAt, cycle = Swung(seal ~= "none" and seal or nil, 103.1)
        H.eq(landedAt, 103.1, seal .. ": landed")
        H.eq(cycle.pending, nil, seal .. ": counted once")
        H.eq(ns.OnAuraChange(cycle, 103.15), false, seal .. ": another change adds nothing")
    end
    H.eq(Swung(nil, 103.1, 103.05), nil, "the stacks ran out by time")
    H.eq(Swung(nil, 103.1, 103.2), nil, "or were about to")
    H.eq(Swung(nil, 105), nil, "gone long after the swing: not its doing")
    H.eq(Swung("righteousness", 103.1), nil, "a swing with the stacks' own seal releases none")

    -- the stacks are still there: an avoided swing
    local cycle = ns.NewSealCycle()
    ns.SetEchoes(cycle, { righteousness = { stacks = 2, expires = 110 } }, 100, false)
    ns.OnSwing(cycle, nil, 103)
    ns.SetEchoes(cycle, { righteousness = { stacks = 2, expires = 110 } }, 103.1, false)
    H.eq(cycle.swings[1].landedAt, nil, "nothing was released")
end)

-- A cycle with this many stacks of the seal to stack, the last swing at 100 with 3 seconds to the next one; they last
-- for `left` seconds from 100 on
local function Stacked(ns, pair, stacks, left)
    local cycle = ns.NewSealCycle()
    ns.OnSwing(cycle, pair.stack, 100, 3)
    cycle.pending = nil
    if stacks > 0 then
        cycle.echoes[pair.stack] = { stacks = stacks, expires = 100 + left }
    end
    return cycle
end

H.test("With the wrong seal up: every state for each choice, with Switch seals at on 2 and 3 (FRV-878)", function()
    local ns = Load()
    local pair = ns.PickSealPair(2.9)
    local A, B, OTHER = pair.stack, pair.release, "other"
    local AGAIN = math.huge
    local LAST, SHORT = 14, 4 -- the stacks last, or end after the next swing (3 s) and before the one after it
    for target = 2, 3 do
        for _, from in ipairs(target == 3 and { 1, 2, AGAIN } or { 1, AGAIN }) do
            for stacks = 0, 3 do
                for _, left in ipairs({ LAST, SHORT }) do
                    -- one more swing is in time for SHORT, two are not
                    local isEnough = stacks >= target
                    local isShort = stacks > 0 and left == SHORT and target - stacks > 1
                    local wants = isEnough or isShort
                    local expected = {
                        [A] = wants and "switch" or "stack",
                        [B] = stacks > 0 and (wants or stacks >= from) and "release" or "start",
                        [OTHER] = stacks > 0 and stacks >= from and "release" or wants and "switch" or "start",
                        none = isEnough and "switch" or "start"
                    }
                    for seal, action in pairs(expected) do
                        local cycle = Stacked(ns, pair, stacks, left)
                        local step = ns.NextSealStep(cycle, pair, target, seal ~= "none" and seal or nil, 100.3, nil, from)
                        local name = string.format("%s up, %d/%d for %d s, from %s", seal, stacks, target, left, from)
                        H.eq(step.action, action, name)
                        H.eq(step.seal, (action == "stack" or action == "start") and A or B, name .. ": the seal")
                        H.eq(step.stacks, stacks, name .. ": the stacks")
                    end
                end
            end
        end
    end
end)

H.test("With the wrong seal up: the maintainer's example, 2 stacks and the releasing seal by mistake (FRV-878)", function()
    local ns = Load()
    local pair = ns.PickSealPair(2.9)
    for _, case in ipairs({ { 2, 1, "release" }, { 2, 2, "release" }, { 2, math.huge, "start" }, { 1, 1, "release" },
        { 1, 2, "start" }, { 1, math.huge, "start" } }) do
        local cycle = Stacked(ns, pair, case[1], 14)
        H.eq(ns.NextSealStep(cycle, pair, 3, pair.release, 100.3, nil, case[2]).action, case[3],
            case[1] .. " stacks, from " .. case[2])
    end
    H.eq(ns.NextSealStep(Stacked(ns, pair, 2, 14), pair, 3, pair.release, 100.3).action, "release", "without a number: from 1")
end)

H.test("With the wrong seal up: a release the helper asked for stays one until the next swing, for each choice (FRV-878)", function()
    local ns = Load()
    local pair = ns.PickSealPair(2.9)
    for _, from in ipairs({ 1, 2, math.huge }) do
        for _, case in ipairs({ { 3, 14 }, { 1, 4 } }) do
            local cycle = Stacked(ns, pair, case[1], case[2])
            local name = case[1] .. " stacks, from " .. from
            H.eq(ns.NextSealStep(cycle, pair, 3, pair.stack, 100.3, nil, from).action, "switch", name .. ": asked for")
            -- also when the next swing comes late
            for now = 100.4, 103.9, 0.1 do
                H.eq(ns.NextSealStep(cycle, pair, 3, pair.release, now, nil, from).action, "release", name .. " at " .. now)
            end
        end
    end
end)

H.test("a swing with another seal is none of those that the stacks need, also while its change can still come (FRV-878)", function()
    local ns = Load()
    local pair = ns.PickSealPair(2.9)
    local cycle = Stacked(ns, pair, 1, 8)
    H.eq(ns.NextSealStep(cycle, pair, 3, pair.release, 102.9, nil, math.huge).action, "start", "103 and 106 are in time")
    -- avoided: 106 and 109 are left, and the stack ends at 108
    ns.OnSwing(cycle, pair.release, 103, 3)
    for _, now in ipairs({ 103.1, 103.4 }) do
        H.eq(ns.NextSealStep(cycle, pair, 3, pair.release, now, nil, math.huge).action, "release", "at " .. now)
    end
end)

H.test("the dynamic mode's pairs: either of the two seals stacks, the other releases, only with both known (FRV-843)", function()
    local ns = Load()
    for stack, release in pairs({ command = "righteousness", righteousness = "command" }) do
        local pair = ns.PickMeasuredPair(stack)
        H.same({ pair.stack, pair.release }, { stack, release }, "stacks " .. stack)
    end
    H.eq(ns.PickMeasuredPair(nil), nil, "nothing measured")
    H.eq(ns.IsMeasurable({ command = true, righteousness = true }), true, "both known")
    H.eq(ns.IsMeasurable({ command = true, fury = true }), false, "without Seal of Righteousness")
    H.eq(ns.IsMeasurable({ righteousness = true, fury = true }), false, "without Seal of Command")
end)

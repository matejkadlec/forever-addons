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

H.test("a cast's frame: a swing's late change in the same event counts by what the event carries (FRV-1112)", function()
    local ns = Load()
    local HOLY_STRIKE, SEAL, BLESSING = {}, { changesBuffs = true, seal = "command" }, { changesBuffs = true }
    -- a swing with this seal over these stacks, then a cast this much later whose event carries these kinds of change
    for _, case in ipairs({
        { "a third stack with Holy Strike", { righteousness = 2 }, "righteousness", HOLY_STRIKE, "updated", true },
        { "a first stack with Holy Strike", {}, "righteousness", HOLY_STRIKE, "added", true },
        { "a release with Holy Strike", { righteousness = 3 }, "command", HOLY_STRIKE, "added removed", true },
        { "a release without a seal", { righteousness = 3 }, nil, HOLY_STRIKE, "removed", true },
        { "a dodged release, a buff from Holy Strike's critical hit", { righteousness = 3 }, "command", HOLY_STRIKE, "added", false },
        { "a dodged swing, the same", { righteousness = 2 }, "righteousness", HOLY_STRIKE, "added", false },
        { "a swing without a seal and stacks", {}, nil, HOLY_STRIKE, "added updated removed", false },
        { "a third stack with a seal cast", { righteousness = 2 }, "righteousness", SEAL, "added updated removed", true },
        { "a dodged swing, a seal cast", { righteousness = 2 }, "righteousness", SEAL, "added removed", false },
        { "a stack, the swing's own seal cast again", { command = 2 }, "command", SEAL, "updated", false },
        { "a release and a seal cast look the same", { righteousness = 3 }, "command", SEAL, "added removed", false },
        { "a first stack and a seal cast look the same", {}, "righteousness", SEAL, "added removed", false },
        { "a stack with a blessing", { righteousness = 1 }, "righteousness", BLESSING, "added updated", true },
        { "nothing tells the kinds", { righteousness = 2 }, "righteousness", SEAL, nil, false },
        { "0.3 s after the swing", { righteousness = 2 }, "righteousness", HOLY_STRIKE, "updated", false, 0.3 }
    }) do
        local name, stacks, seal, cast, carried, isCounted, delay = unpack(case, 1, 7)
        local cycle = ns.NewSealCycle()
        for key, count in pairs(stacks) do cycle.echoes[key] = { stacks = count, expires = 20 } end
        ns.OnSwing(cycle, seal, 10)
        local kinds = carried and {}
        for kind in (carried or ""):gmatch("%a+") do kinds[kind] = true end
        local now = 10 + (delay or 0.104)
        H.eq(ns.OnAuraChange(cycle, now, true, ns.ChangeBeyondCast(cycle, cast, kinds)), isCounted, name)
        H.eq(cycle.swings[1].landedAt, isCounted and now or nil, name .. ": when it landed")
        H.eq(cycle.pending ~= nil, not isCounted, name .. ": waits on")
    end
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

-- What the text would say next at low mana, as "action seal stacks"; stacks of the seal to stack, `up` the seal that is
-- up ("wisdom", a seal of the cycle, "none"); from: "With the wrong seal up"
local function LowMana(ns, pair, up, stacks, canCast, from)
    local cycle = Stacked(ns, pair, stacks, 14)
    local key = up ~= "none" and up or nil
    local step = ns.NextSealStep(cycle, pair, 3, key, 100.3, nil, from)
    ns.PreferSeal(cycle, step, "wisdom", up == "wisdom", canCast, 100.3)
    return string.format("%s %s %d", step.action, step.seal, step.stacks), step
end

H.test("low mana: Seal of Wisdom in place of the next seal to cast, a seal that is up is finished first (FRV-1066)", function()
    local ns = Load()
    for _, speed in ipairs({ 3.6, 2.9, 2.0 }) do
        local pair = ns.PickSealPair(speed)
        for _, from in ipairs({ 1, 2, math.huge }) do
            for _, case in ipairs({
                -- the seal that is up, the stacks, the step
                { "none", 0, "start wisdom 0" }, { "none", 3, "start wisdom 3" },
                { pair.stack, 0, "stack " .. pair.stack .. " 0" }, { pair.stack, 2, "stack " .. pair.stack .. " 2" },
                { pair.stack, 3, "start wisdom 3" }, { pair.release, 3, "release " .. pair.release .. " 3" },
                { pair.release, 0, "start wisdom 0" }, { "other", 0, "start wisdom 0" }
            }) do
                H.eq((LowMana(ns, pair, case[1], case[2], true, from)), case[3],
                    string.format("speed %s, %s up, %d stacks, from %s", speed, case[1], case[2], from))
            end
        end
    end
end)

H.test("low mana: not enough for Seal of Wisdom leaves every step as it was (FRV-1066)", function()
    local ns = Load()
    local pair = ns.PickSealPair(2.9)
    for _, up in ipairs({ "none", pair.stack, pair.release, "other" }) do
        for stacks = 0, 3 do
            local plain = ns.NextSealStep(Stacked(ns, pair, stacks, 14), pair, 3, up ~= "none" and up or nil, 100.3)
            local _, step = LowMana(ns, pair, up, stacks, false)
            H.same(step, plain, up .. " up, " .. stacks .. " stacks")
        end
    end
end)

H.test("low mana: with Seal of Wisdom up the stacks are released first, whatever the wrong seal's setting (FRV-1066)", function()
    local ns = Load()
    local pair = ns.PickSealPair(2.9)
    for _, from in ipairs({ 1, 2, math.huge }) do
        for _, canCast in ipairs({ true, false }) do
            for stacks = 1, 3 do
                local text, step = LowMana(ns, pair, "wisdom", stacks, canCast, from)
                H.eq(text, "release wisdom " .. stacks, stacks .. " stacks, from " .. from)
                H.eq(step.secondsLeft, 14, "their time")
            end
            local text, step = LowMana(ns, pair, "wisdom", 0, canCast, from)
            H.eq(text, "mana wisdom 0", "no stacks, from " .. from)
            H.eq(step.secondsLeft, nil, "nothing that runs out")
        end
    end

    -- the copy that the releasing seal's own hit left counts too, Seal of Wisdom's own copies do not
    local cycle = ns.NewSealCycle()
    local function Text(now)
        local step = ns.PreferSeal(cycle, ns.NextSealStep(cycle, pair, 3, "wisdom", now), "wisdom", true, true, now)
        return step.action .. " " .. step.stacks
    end
    Swing(ns, cycle, pair.release, 100, true)
    H.eq(Text(101), "release 1", "one copy of the releasing seal")
    Swing(ns, cycle, "wisdom", 103, false)
    H.eq(Text(104), "release 1", "a miss keeps it")
    Swing(ns, cycle, "wisdom", 106, true)
    H.eq(Text(107), "mana 0", "released")
end)

H.test("low mana: the limits in mana, the first one never where Seal of Wisdom is out of reach (FRV-1066)", function()
    local ns = Load()
    ns.ManaBack = function(settings) return math.max(settings.wisdomBack, settings.wisdomUnder + 1) end
    for _, case in ipairs({
        -- under %, back %, maximum, Seal of Wisdom, the damage seal: the limits
        { 10, 20, 2500, 122, 126, 250, 500 }, { 30, 60, 2500, 122, 126, 750, 1500 },
        -- 5% is 125 mana: one more damage seal and there is none left for Seal of Wisdom
        { 5, 20, 2500, 122, 126, 248, 500 }, { 5, 10, 2500, 122, 126, 248, 373 },
        { 40, 10, 2500, 122, 126, 1000, 1025 }, { 50, 100, 2500, 122, 126, 1250, 2500 },
        { 5, 6, 260, 122, 126, 248, 250.6 }, { 5, 50, 260, 135, 200, 335, 260 }, { 10, 20, 2500, nil, nil, 250, 500 }
    }) do
        local low, high = ns.ManaLimits({ wisdomUnder = case[1], wisdomBack = case[2] }, case[3], case[4], case[5])
        local name = string.format("%d%% and %d%% of %d", case[1], case[2], case[3])
        H.eq(math.abs(low - case[6]) < 0.001, true, name .. ": under " .. low)
        H.eq(math.abs(high - case[7]) < 0.001, true, name .. ": back from " .. high)
    end
end)

H.test("low mana: between the limits, and while nobody can tell, it stays what it was (FRV-1066)", function()
    local ns = Load()
    for _, was in ipairs({ true, false }) do
        H.eq(ns.IsManaLow(was, true, true), true, "under both")
        H.eq(ns.IsManaLow(was, false, true), was, "between")
        H.eq(ns.IsManaLow(was, false, false), false, "over both")
        H.eq(ns.IsManaLow(was, nil, nil), was, "nothing told")
        H.eq(ns.IsManaLow(was, nil, false), false, "enough for the dearer one")
        H.eq(ns.IsManaLow(was, true, nil), true, "too little for the cheaper one")
    end
end)

H.test("low mana by spell costs: the two learned spells closest to the limits, dearer than Seal of Wisdom (FRV-1066)", function()
    local ns = Load()
    local function Pick(list, low, high)
        local costs = {}
        for i, cost in ipairs(list) do costs[i] = { spellID = i, cost = cost } end
        local under, back = ns.PickManaProbes(costs, low, high, 122)
        return under and under.cost, back and back.cost
    end
    H.same({ Pick({ 35, 126, 135, 190, 235, 275, 365 }, 249, 499) }, { 235, 365 }, "a level 44 Paladin")
    H.same({ Pick({ 365, 275, 235, 190, 660, 520 }, 249, 499) }, { 235, 520 }, "in any order")
    H.same({ Pick({ 240, 245 }, 249, 499) }, { 240, 245 }, "both limits need a spell")
    H.same({ Pick({ 240, 240 }, 249, 499) }, {}, "one cost is not two limits")
    H.same({ Pick({ 100, 122, 300 }, 110, 300) }, {}, "none that Seal of Wisdom costs or less")
    H.same({ Pick({}, 249, 499) }, {}, "nothing learned")
end)

H.test("Seal of Wisdom is a seal of its own for the text and the count, never one of the mana's spells (FRV-1066, FRV-1252)", function()
    local ns = Load()
    for _, spellID in ipairs({ 20166, 20356, 20357 }) do
        H.eq(ns.NeedSealKey(spellID), "wisdom", "rank " .. spellID)
        H.eq(ns.SealKey(spellID), "wisdom", "in the count")
    end
    H.eq(ns.NeedSealKey(20375) or ns.NeedSealKey(nil), nil, "Seal of Command, no seal")
    H.eq(ns.GetStepSeal("wisdom").name .. ", " .. ns.GetStepSeal("command").name, "Seal of Wisdom, Seal of Command", "names")
    local seen = {}
    for _, spellID in ipairs(ns.MANA_PROBES) do
        H.eq(seen[spellID], nil, "listed once: " .. spellID)
        H.eq(ns.NeedSealKey(spellID), nil, "not Seal of Wisdom itself")
        seen[spellID] = true
    end
end)

-- What the text would say next at low health, as "action seal stacks"; as LowMana, `up` also "light"; mana: "low" (enough
-- for Seal of Wisdom), "none" (low, not enough for it) or nil
local function LowHealth(ns, pair, up, stacks, canCast, from, mana)
    local cycle = Stacked(ns, pair, stacks, 14)
    local key = up ~= "none" and up or nil
    local step = ns.NextSealStep(cycle, pair, 3, key, 100.3, nil, from)
    if mana then ns.PreferSeal(cycle, step, "wisdom", up == "wisdom", mana == "low", 100.3) end
    ns.PreferSeal(cycle, step, "light", up == "light", canCast, 100.3)
    return string.format("%s %s %d", step.action, step.seal, step.stacks), step
end

H.test("low health: Seal of Light in place of the next seal to cast, a seal that is up is finished first (FRV-1206)", function()
    local ns = Load()
    for _, speed in ipairs({ 3.6, 2.9, 2.0 }) do
        local pair = ns.PickSealPair(speed)
        for _, from in ipairs({ 1, 2, math.huge }) do
            for _, case in ipairs({
                -- the seal that is up, the stacks, the step
                { "none", 0, "start light 0" }, { "none", 3, "start light 3" },
                { pair.stack, 0, "stack " .. pair.stack .. " 0" }, { pair.stack, 2, "stack " .. pair.stack .. " 2" },
                { pair.stack, 3, "start light 3" }, { pair.release, 3, "release " .. pair.release .. " 3" },
                { pair.release, 0, "start light 0" }, { "other", 0, "start light 0" },
                -- up on purpose: never back to stacking
                { "light", 3, "release light 3" }, { "light", 1, "release light 1" }, { "light", 0, "health light 0" }
            }) do
                H.eq((LowHealth(ns, pair, case[1], case[2], true, from)), case[3],
                    string.format("speed %s, %s up, %d stacks, from %s", speed, case[1], case[2], from))
            end
        end
    end
end)

H.test("low health and low mana: Seal of Light while there is mana for it, else Seal of Wisdom's rule (FRV-1206)", function()
    local ns = Load()
    local pair = ns.PickSealPair(2.9)
    for _, case in ipairs({
        -- the seal that is up, the stacks, enough for Seal of Light, the step
        { "none", 0, true, "start light 0" }, { pair.stack, 3, true, "start light 3" },
        { "wisdom", 0, true, "start light 0" }, { "wisdom", 2, true, "release wisdom 2" },
        { "light", 0, true, "health light 0" }, { "light", 0, false, "health light 0" }, { "light", 2, false, "release light 2" },
        { "none", 0, false, "start wisdom 0" }, { "wisdom", 0, false, "mana wisdom 0" }, { pair.stack, 1, true, "stack " .. pair.stack .. " 1" }
    }) do
        H.eq((LowHealth(ns, pair, case[1], case[2], case[3], nil, "low")), case[4],
            string.format("%s up, %d stacks, %s", case[1], case[2], tostring(case[3])))
    end
    -- not enough for either: as without the settings
    for _, up in ipairs({ "none", pair.stack, pair.release, "other" }) do
        for stacks = 0, 3 do
            local plain = ns.NextSealStep(Stacked(ns, pair, stacks, 14), pair, 3, up ~= "none" and up or nil, 100.3)
            local _, step = LowHealth(ns, pair, up, stacks, false, nil, "none")
            H.same(step, plain, up .. " up, " .. stacks .. " stacks")
        end
    end
end)

H.test("Seal of Light is a seal of its own for the text and the count (FRV-1206, FRV-1252)", function()
    local ns = Load()
    for _, spellID in ipairs({ 20165, 20347, 20348, 20349 }) do
        H.eq(ns.NeedSealKey(spellID), "light", "rank " .. spellID)
        H.eq(ns.SealKey(spellID), "light", "in the count")
    end
    H.eq(ns.GetStepSeal("light").name, "Seal of Light", "its name")
end)

--------------------------------------------------------------------------------
-- The stacks of Seal of Wisdom and Seal of Light are released (FRV-1252)
--------------------------------------------------------------------------------

-- A fight with a middle weapon (Righteousness stacks, Command releases), low mana and low health as told by `state`:
-- lowMana, lowHealth; wisdom, light (false: that option is off); poor: [seal key] = true without the mana for it.
-- Returns Up(seal), Hit(isAvoided) and Say(), the next step as "start light" or "mana 1/3" at the state's health; each
-- hit comes 3 s after the last
local function NewFight(state)
    local ns = Load()
    local pair, cycle, up, now = ns.PickSealPair(2.9), ns.NewSealCycle(), nil, 100
    local poor = state.poor or {}
    local function CanCast(key) return not poor[key] end
    local fight = { ns = ns, cycle = cycle, pair = pair }
    function fight.Up(seal) up = seal end
    function fight.Wait(seconds) now = now + seconds end
    function fight.Hit(isAvoided)
        now = now + 3
        Swing(ns, cycle, up, now, not isAvoided)
        now = now + 0.3
    end
    function fight.Say()
        local consumed = { wisdom = state.wisdom ~= false, light = state.light ~= false }
        local step = ns.NextSealStep(cycle, pair, state.switchAt or 3, up, now)
        if state.lowMana then
            ns.PreferSeal(cycle, step, "wisdom", up == "wisdom", CanCast("wisdom"), now, consumed, CanCast)
        end
        if state.lowHealth then
            ns.PreferSeal(cycle, step, "light", up == "light", CanCast("light"), now, consumed, CanCast)
        end
        if step.action == "mana" or step.action == "health" then
            return step.action .. (step.maximum and " " .. step.stacks .. "/" .. step.maximum or ""), step
        end
        return step.action .. " " .. (step.action == "release" and step.stacks or step.seal), step
    end
    return fight
end

H.test("low mana, low health: 3 stacks of the seal for it, then 3 of the damage seal, and so on (FRV-1252)", function()
    for need, state in pairs({ wisdom = { lowMana = true }, light = { lowHealth = true } }) do
        -- also while the damage seals switch earlier
        for switchAt = 1, 3 do
            state.switchAt = switchAt
            local fight = NewFight(state)
            local name = need .. ", switch at " .. switchAt
            local action = fight.ns.NEED_SEALS[need].action
            H.eq(fight.Say(), "start " .. need, name)
            fight.Up(need)
            H.eq(fight.Say(), action .. " 0/3", name)
            for round = 1, 2 do
                for stacks = round == 1 and 1 or 2, 2 do
                    fight.Hit()
                    local text, step = fight.Say()
                    H.eq(text, action .. " " .. stacks .. "/3", name)
                    H.same({ step.swings, step.secondsLeft }, { 3 - stacks, 15 }, name .. ": the hits left, their time")
                end
                fight.Hit()
                H.eq(fight.Say(), "start righteousness", name .. ": 3 stacks")
                fight.Hit()
                H.eq(fight.Say(), "start righteousness", name .. ": and until it is cast")
                fight.Up("righteousness")
                for _ = 1, switchAt do
                    H.eq(fight.Say(), "stack righteousness", name .. ": paid for")
                    fight.Hit()
                end
                H.same(fight.ns.GetAllStacks(fight.cycle, 0), { righteousness = switchAt }, name .. ": the first hit released them")
                H.eq(fight.Say(), "start " .. need, name .. ": still low")
                fight.Up(need)
                H.eq(fight.Say(), "release " .. switchAt, name)
                fight.Hit()
                H.eq(fight.Say(), action .. " 1/3", name .. ": the releasing hit is the first copy")
            end
        end
    end
end)

H.test("low mana and low health: 3 stacks of one are released with the other (FRV-1252)", function()
    -- 3 stacks of Wisdom, collected before the health was low
    local state = { lowMana = true }
    local fight = NewFight(state)
    fight.Up("wisdom")
    for _ = 1, 3 do fight.Hit() end
    H.eq(fight.Say(), "start righteousness", "enough health")
    state.lowHealth = true
    H.eq(fight.Say(), "start light", "low health")
    fight.Up("light")
    H.eq(fight.Say(), "release 3", "Wisdom's stacks")
    state.lowHealth = false
    H.eq(fight.Say(), "start righteousness", "enough health again: never the seal whose stacks are released")
    state.lowHealth = true
    -- 3 of Light
    for stacks = 1, 2 do
        fight.Hit()
        H.eq(fight.Say(), "health " .. stacks .. "/3", "with Light")
    end
    fight.Hit()
    H.eq(fight.Say(), "start wisdom", "Light's are released with Wisdom")
    state.lowHealth = false
    H.eq(fight.Say(), "start wisdom", "the text at enough health names the same seal")
    state.lowHealth = true
    fight.Up("wisdom")
    H.eq(fight.Say(), "release 3", "Light's stacks")
    fight.Hit()
    H.eq(fight.Say(), "start light", "released: Seal of Light comes first, as before (FRV-1206)")
end)

H.test("low health, enough mana: both texts name the same seal at 3 stacks of Light (FRV-1252)", function()
    for _, seal in ipairs({ "light", "none" }) do
        local state = { lowHealth = true }
        local fight = NewFight(state)
        fight.Up("light")
        for _ = 1, 3 do fight.Hit() end
        -- Seal of Light itself can run out before its stacks
        fight.Up(seal ~= "none" and seal or nil)
        local low = fight.Say()
        state.lowHealth = false
        H.same({ low, (fight.Say()) }, { "start righteousness", "start righteousness" }, seal .. " up")
    end
end)

H.test("3 stacks without the mana for the seal that releases them: the hits go on, no cast (FRV-1252)", function()
    for need, state in pairs({ wisdom = { lowMana = true }, light = { lowHealth = true } }) do
        state.poor = { righteousness = true }
        local fight = NewFight(state)
        fight.Up(need)
        for _ = 1, 3 do fight.Hit() end
        local text, step = fight.Say()
        H.eq(text, fight.ns.NEED_SEALS[need].action .. " 3/3", need)
        H.eq(step.seal, need, need .. ": its icon")
        state.poor.righteousness = nil
        H.eq(fight.Say(), "start righteousness", need .. ": enough")
    end
    -- low in both: Light's stacks, enough for the damage seal and not for Wisdom, then for neither
    local state = { lowMana = true, lowHealth = true, poor = { wisdom = true } }
    local fight = NewFight(state)
    fight.Up("light")
    for _ = 1, 3 do fight.Hit() end
    H.eq(fight.Say(), "start righteousness", "not Wisdom")
    state.poor.righteousness = true
    H.eq(fight.Say(), "health 3/3", "neither")
end)

H.test("an avoided swing adds no stack of Wisdom or Light, and after 15 s there are none (FRV-1252)", function()
    for need, state in pairs({ wisdom = { lowMana = true }, light = { lowHealth = true } }) do
        local fight = NewFight(state)
        local action = fight.ns.NEED_SEALS[need].action
        fight.Up(need)
        fight.Hit()
        fight.Hit()
        fight.Hit(true)
        H.eq(fight.Say(), action .. " 2/3", need .. ": avoided")
        fight.Hit()
        H.eq(fight.Say(), "start righteousness", need .. ": the third")
        fight.Hit(true)
        H.eq(fight.Say(), "start righteousness", need .. ": an avoided one keeps them")
        fight.Wait(12)
        H.eq(fight.Say(), action .. " 0/3", need .. ": ran out")
    end
end)

H.test("each option off: that seal's hits have no count and no end, whatever the other one is on (FRV-1252)", function()
    for need, state in pairs({ wisdom = { lowMana = true, wisdom = false }, light = { lowHealth = true, light = false } }) do
        local fight = NewFight(state)
        local action = fight.ns.NEED_SEALS[need].action
        fight.Up(need)
        for hits = 0, 5 do
            local text, step = fight.Say()
            H.eq(text, action, need .. " after " .. hits .. " hits")
            H.same({ step.stacks, step.swings, step.secondsLeft }, { 0, 1 }, need .. ": the step as before")
            fight.Hit()
        end
    end
    -- the stacks of a seal whose option is off are none to release with the other one
    local state = { lowMana = true, wisdom = false }
    local fight = NewFight(state)
    fight.Up("wisdom")
    for _ = 1, 3 do fight.Hit() end
    state.lowHealth = true
    fight.Up("light")
    H.eq(fight.Say(), "health 0/3", "Wisdom's stacks with Seal of Light up")
end)

H.test("the stacks of Wisdom are never those of Light, Justice or the Crusader (FRV-1252)", function()
    local ns = Load()
    -- Seal of Justice, Seal of the Crusader
    for _, spellID in ipairs({ 20164, 21082 }) do
        H.eq(ns.SealKey(spellID), "other", "seal " .. spellID)
    end
    H.same(ns.ECHOES, { righteousness = 1311704, command = 1311703, fury = 1311701, wisdom = 1328206, light = 1328198 }, "the Echo buffs")
    for _, other in ipairs({ "light", "other" }) do
        local fight = NewFight({ lowMana = true })
        fight.Up("wisdom")
        fight.Hit()
        fight.Hit()
        fight.Up(other)
        fight.Hit()
        H.same(ns.GetAllStacks(fight.cycle, 0), { [other] = 1 }, other .. ": a hit with it uses Wisdom's up")
        fight.Up("wisdom")
        fight.Hit()
        H.eq(fight.Say(), "mana 1/3", "from the start again after " .. other)
    end
end)

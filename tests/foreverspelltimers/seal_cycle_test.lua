local H = require("harness")

-- The Unsealed Wrath seal cycle without the client (FRV-833): the seal pair for a weapon's base speed, the Echo stacks
-- counted from swings and their outcomes or taken from the buffs, and the next step with the swings it takes.

local function Load()
    return (H.LoadAddon("addons/ForeverSpellTimers", { "Spells.lua", "Core.lua", "SealCycle.lua" }))
end

-- One swing with its outcome some tenths of a second later, as the hit shows on the screen, counted afterwards
local function Swing(ns, cycle, seal, at, event)
    ns.OnSwing(cycle, seal, at)
    if event then ns.OnHitOutcome(cycle, event, true, at + 0.3) end
    ns.SettleSwing(cycle, at + 0.62)
end

-- The next step as "action seal stacks/target"
local function Step(ns, cycle, pair, active, now)
    local step = ns.NextSealStep(cycle, pair, active, now)
    return string.format("%s %s %d/%d", step.action, step.seal, step.stacks, step.target)
end

H.test("the pair follows the weapon's base speed", function()
    local ns = Load()
    for _, case in ipairs({
        { 3.8, "command", 3, "righteousness" }, { 3.3, "command", 3, "righteousness" },
        { 3.2, "righteousness", 3, "command" }, { 2.6, "righteousness", 3, "command" },
        { 2.5, "righteousness", 3, "fury" }, { 1.5, "righteousness", 3, "fury" },
        -- a float next to a limit is that limit
        { 3.2999999, "command", 3, "righteousness" }, { 2.5999999, "righteousness", 3, "command" }
    }) do
        local pair = ns.PickSealPair(case[1])
        H.same({ pair.stack, pair.target, pair.release }, { case[2], case[3], case[4] }, "speed " .. case[1])
    end
    H.eq(ns.PickSealPair(nil), nil, "no weapon")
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
    Swing(ns, cycle, "righteousness", 1, "WOUND")
    H.eq(Step(ns, cycle, pair, "righteousness", 1.7), "stack righteousness 1/3", "one stack")
    Swing(ns, cycle, "righteousness", 2, "WOUND")
    Swing(ns, cycle, "righteousness", 4, "WOUND")
    H.eq(Step(ns, cycle, pair, "righteousness", 4.7), "switch command 3/3", "enough stacks")
    H.eq(Step(ns, cycle, pair, "command", 5), "release command 3/3", "the other seal is up")
    Swing(ns, cycle, "command", 7, "DODGE")
    H.eq(Step(ns, cycle, pair, "command", 7.7), "release command 3/3", "a dodge releases nothing")
    Swing(ns, cycle, "command", 10, "WOUND")
    H.eq(Step(ns, cycle, pair, "command", 10.7), "start righteousness 0/3", "released")
    H.eq(ns.GetEchoStacks(cycle, "command", 10.2), 1, "and that hit stored the other seal")
end)

H.test("what adds a stack: only a swing that landed, at most 3, for 15 seconds", function()
    local ns = Load()
    local cycle = ns.NewSealCycle()
    local function Stacks(now) return ns.GetEchoStacks(cycle, "command", now) end
    for i, event in ipairs({ "MISS", "DODGE", "PARRY", "IMMUNE", "EVADE" }) do
        Swing(ns, cycle, "command", i * 3, event)
        H.eq(Stacks(i * 3 + 0.2), 0, event)
    end
    ns.OnSwing(cycle, "command", 20)
    ns.OnHitOutcome(cycle, "MISS", true, 20.3)
    H.eq(ns.OnHitOutcome(cycle, "WOUND", false, 20.35), false, "holy damage is no hit of the weapon")
    ns.SettleSwing(cycle, 20.62)
    H.eq(Stacks(20.7), 0, "so the swing stays a miss")
    Swing(ns, cycle, "command", 22, "BLOCK")
    H.eq(Stacks(22.2), 1, "a blocked hit lands")
    Swing(ns, cycle, "command", 23, "ABSORB")
    H.eq(Stacks(23.2), 2, "so does an absorbed one")
    for i = 1, 3 do Swing(ns, cycle, "command", 23 + i, "WOUND") end
    H.eq(Stacks(26.2), 3, "never more than 3")
    H.eq(Stacks(40.9), 3, "15 seconds from the last hit")
    H.eq(Stacks(41), 0, "then gone")
    Swing(ns, cycle, "command", 50, "WOUND")
    H.eq(Stacks(50.2), 1, "a new hit starts at 1")
    Swing(ns, cycle, nil, 53, "WOUND")
    H.eq(Stacks(53.2), 0, "a hit without a seal uses them up")
    Swing(ns, cycle, "command", 56, "WOUND")
    ns.ClearEchoes(cycle)
    H.eq(Stacks(56.2), 0, "death")
end)

H.test("the time left: whole seconds from the last hit that added a stack, 1 in the last one, nil without stacks", function()
    local ns = Load()
    local cycle, pair = ns.NewSealCycle(), ns.PickSealPair(2.8)
    local function Left(now) return ns.GetEchoSecondsLeft(cycle, "righteousness", now) end
    H.eq(Left(1), nil, "no stack yet")
    Swing(ns, cycle, "righteousness", 1.1, "WOUND")
    for _, case in ipairs({ { 1.1, 15 }, { 1.4, 15 }, { 2.2, 14 }, { 4.2, 12 }, { 15, 2 }, { 15.2, 1 }, { 16, 1 } }) do
        H.eq(Left(case[1]), case[2], "at " .. case[1])
    end
    H.eq(Left(16.2), nil, "run out")
    Swing(ns, cycle, "righteousness", 4.1, "DODGE")
    H.eq(Left(5.2), 11, "a dodge does not start it again")
    Swing(ns, cycle, "righteousness", 7.1, "WOUND")
    H.eq(Left(8.2), 14, "a hit does")
    H.eq(ns.NextSealStep(cycle, pair, "command", 8.2).secondsLeft, 14, "the releasing swing: the time of what it releases")
    Swing(ns, cycle, "command", 10.1, "WOUND")
    H.eq(ns.NextSealStep(cycle, pair, "command", 11).secondsLeft, nil, "released: the other seal's Echo is not meant")
    -- sums of floats must not show 16
    for i = 1, 200 do
        ns.SetEchoes(cycle, { righteousness = { stacks = 1, expires = i * 1234.567 + 15 } }, 0)
        H.eq(Left(i * 1234.567), 15, "right after a hit, " .. i)
    end
end)

H.test("outcomes: told late or just before the swing; a hit counts at once, silence counts as a hit", function()
    local ns = Load()
    local cycle = ns.NewSealCycle()
    local function Stacks(now) return ns.GetEchoStacks(cycle, "command", now) end
    H.eq(ns.OnSwing(cycle, "command", 1), false, "nothing is told yet")
    H.eq(ns.OnHitOutcome(cycle, "WOUND", true, 1.5), true, "a hit told half a second later")
    ns.SettleSwing(cycle, 1.5)
    H.eq(Stacks(1.5), 1, "it counts at once")
    ns.SettleSwing(cycle, 1.62)
    H.eq(Stacks(1.7), 1, "and only once")
    ns.OnSwing(cycle, "command", 4)
    H.eq(ns.OnHitOutcome(cycle, "DODGE", true, 4.5) or false, false, "a dodge told that late")
    ns.SettleSwing(cycle, 4.5)
    ns.SettleSwing(cycle, 4.62)
    H.eq(Stacks(4.7), 1, "adds nothing")
    ns.OnHitOutcome(cycle, "WOUND", true, 6.95)
    H.eq(ns.OnSwing(cycle, "command", 7), true, "a hit told just before the swing's event")
    ns.SettleSwing(cycle, 7)
    H.eq(Stacks(7), 2, "counts at once too")
    Swing(ns, cycle, "command", 10)
    H.eq(Stacks(10.7), 3, "nothing told: most swings land")
    H.eq(ns.DescribeSwings(cycle), "WOUND +0.50 s, DODGE +0.50 s, WOUND -0.05 s, nothing told", "for /fst debug")
    H.eq(ns.DescribeSwings(ns.NewSealCycle()), "none", "no swing yet")
end)

H.test("a client that tells nothing for the swings: a special attack that hits next to one changes nothing", function()
    local ns = Load()
    local cycle, pair = ns.NewSealCycle(), ns.PickSealPair(2.8)
    ns.OnSwing(cycle, "righteousness", 1)
    ns.OnHitOutcome(cycle, "WOUND", true, 1.02)
    ns.SettleSwing(cycle, 1.62)
    Swing(ns, cycle, "righteousness", 4)
    H.eq(Step(ns, cycle, pair, "righteousness", 4.7), "stack righteousness 2/3", "the next swing still counts")
end)

H.test("/fst debug: an outcome told just before a swing is that swing's, not the one's before it", function()
    local ns = Load()
    local cycle = ns.NewSealCycle()
    for _, at in ipairs({ 1, 3.5, 6 }) do
        ns.OnHitOutcome(cycle, "WOUND", true, at - 0.02)
        ns.OnSwing(cycle, "command", at)
        ns.SettleSwing(cycle, at)
    end
    H.eq(ns.DescribeSwings(cycle), "WOUND -0.02 s, WOUND -0.02 s, WOUND -0.02 s", "every swing its own")
    ns.OnHitOutcome(cycle, "DODGE", true, 8.48)
    ns.OnSwing(cycle, "command", 8.5)
    ns.SettleSwing(cycle, 9.12)
    H.eq(ns.GetEchoStacks(cycle, "command", 9.2), 3, "a dodge told early adds nothing")
    ns.OnSwing(cycle, "command", 11)
    ns.OnHitOutcome(cycle, "WOUND", true, 11.9)
    H.eq(ns.DescribeSwings(cycle), "WOUND -0.02 s, WOUND -0.02 s, WOUND -0.02 s, DODGE -0.02 s, WOUND +0.90 s",
        "one that comes too late to count still shows")
end)

H.test("in a group: a hit and a miss told for one swing count as a hit, in either order", function()
    local ns = Load()
    for _, told in ipairs({ { "WOUND", "DODGE" }, { "DODGE", "WOUND" }, { "WOUND", "WOUND" } }) do
        local cycle = ns.NewSealCycle()
        ns.OnSwing(cycle, "command", 4)
        ns.OnHitOutcome(cycle, told[1], true, 4.1)
        ns.OnHitOutcome(cycle, told[2], true, 4.3)
        ns.SettleSwing(cycle, 4.62)
        H.eq(ns.GetEchoStacks(cycle, "command", 4.7), 1, told[1] .. ", " .. told[2])
    end
end)

H.test("two swings close together: an extra attack stores nothing, a late count loses nothing", function()
    local ns = Load()
    local cycle = ns.NewSealCycle()
    ns.OnSwing(cycle, "command", 1)
    ns.OnSwing(cycle, "command", 1.05)
    ns.SettleSwing(cycle, 1.62)
    ns.SettleSwing(cycle, 1.67)
    H.eq(ns.GetEchoStacks(cycle, "command", 1.7), 1, "one stack")
    ns.OnSwing(cycle, "command", 1.9)
    ns.OnHitOutcome(cycle, "WOUND", true, 1.9)
    ns.SettleSwing(cycle, 1.9)
    H.eq(ns.OnSwing(cycle, "command", 1.95), false, "an extra attack after its swing was counted")
    ns.SettleSwing(cycle, 2.6)
    H.eq(ns.GetEchoStacks(cycle, "command", 2.6), 2, "stores nothing either")
    ns.OnSwing(cycle, "command", 3)
    ns.OnSwing(cycle, "command", 5)
    H.eq(ns.GetEchoStacks(cycle, "command", 5), 3, "the swing before is counted first")
end)

H.test("a readable buff wins over the count and is not counted twice", function()
    local ns = Load()
    local cycle = ns.NewSealCycle()
    Swing(ns, cycle, "command", 1, "WOUND")
    ns.SetEchoes(cycle, { command = { stacks = 3, expires = 16 } }, 2)
    H.eq(ns.GetEchoStacks(cycle, "command", 2), 3, "the buff's stacks")
    ns.SetEchoes(cycle, {}, 3)
    H.eq(ns.GetEchoStacks(cycle, "command", 3), 0, "no buff")
    Swing(ns, cycle, "command", 3, "WOUND")
    H.eq(ns.SetEchoes(cycle, {}, 4, true), false, "no buff in a fight can mean a hidden one")
    H.eq(ns.GetEchoStacks(cycle, "command", 4), 1, "so the count stays")
    H.eq(ns.SetEchoes(cycle, { command = { stacks = 2, expires = 19 } }, 4, true), true, "a buff in a fight is taken")
    ns.SetEchoes(cycle, {}, 4.5, false)

    -- the first hit of a fight: the buff was read, then the client hides it
    ns.OnSwing(cycle, "command", 5)
    ns.SetEchoes(cycle, { command = { stacks = 1, expires = 20 } }, 5.02)
    ns.SettleSwing(cycle, 5.62)
    H.eq(ns.GetEchoStacks(cycle, "command", 5.7), 1, "already in the buff")
    ns.OnSwing(cycle, "command", 8)
    ns.OnHitOutcome(cycle, "WOUND", true, 8)
    ns.SetEchoes(cycle, { command = { stacks = 1, expires = 20 } }, 8.02)
    ns.SettleSwing(cycle, 8.62)
    H.eq(ns.GetEchoStacks(cycle, "command", 8.2), 2, "the buff did not have it yet")
end)

H.test("steps: other seals, too few stacks", function()
    local ns = Load()
    local cycle, pair = ns.NewSealCycle(), ns.PickSealPair(2.8)
    ns.SetEchoes(cycle, { righteousness = { stacks = 3, expires = 100 } }, 0)
    H.eq(Step(ns, cycle, pair, nil, 1), "switch command 3/3", "the seal ran out, the stacks are there")
    ns.SetEchoes(cycle, { righteousness = { stacks = 1, expires = 100 } }, 0)
    H.eq(Step(ns, cycle, pair, "other", 1), "start righteousness 1/3", "another seal")
    H.eq(Step(ns, cycle, pair, "command", 1), "release command 1/3", "switched early: the next hit uses it up anyway")
end)

H.test("steps: how many swings are left", function()
    local ns = Load()
    local cycle, pair = ns.NewSealCycle(), ns.PickSealPair(2.8)
    local function Left(active, now) return ns.NextSealStep(cycle, pair, active, now).swings end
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
        ns.OnHitOutcome(cycle, "WOUND", true, 0.3)
        ns.SettleSwing(cycle, 0.3)
        return cycle
    end
    local cycle = Start(3.8)
    H.eq(Step(ns, cycle, pair, "command", 1), "stack command 1/3", "swings at 3.8 and 7.6 are in time")
    for i = 1, 2 do Swing(ns, cycle, "command", i * 3.8, "DODGE") end
    H.eq(Step(ns, cycle, pair, "command", 8.3), "switch righteousness 1/3", "two dodges: 11.4 is in time, 15.2 is not")
    H.eq(Step(ns, cycle, pair, "righteousness", 9), "release righteousness 1/3", "the other seal is up")
    H.eq(Step(ns, cycle, pair, nil, 9), "start command 1/3", "without a seal there is nothing to hold on to")
    Swing(ns, cycle, "command", 11.4, "DODGE")
    H.eq(Step(ns, cycle, pair, "command", 12.1), "stack command 1/3", "no swing left that could release it")

    cycle = Start(3.8)
    H.eq(Step(ns, cycle, pair, "command", 11), "stack command 1/3", "out of reach: two swings from now on are in time")
    H.eq(Step(ns, cycle, pair, "command", 11.3), "switch righteousness 1/3", "and now they are not")

    -- the client hides the time to the next swing: the weapon's speed stands for it
    cycle = Start(nil)
    H.eq(ns.NextSealStep(cycle, pair, "command", 11.3, 3.8).action, "switch", "the weapon's speed")
    H.eq(ns.NextSealStep(cycle, pair, "command", 11.3).action, "stack", "no speed at all")
    -- haste: the swing's own time counts, not the weapon's
    cycle = Start(2)
    H.eq(ns.NextSealStep(cycle, pair, "command", 11.3, 3.8).action, "stack", "a faster swing")

    -- the swing that waits for its outcome is one of the two that are needed
    cycle = Start(3.8)
    ns.OnSwing(cycle, "command", 11.1, 3.8)
    H.eq(Step(ns, cycle, pair, "command", 11.2), "stack command 1/3", "11.1 and 14.9")
    ns.OnHitOutcome(cycle, "DODGE", true, 11.4)
    H.eq(Step(ns, cycle, pair, "command", 11.5), "switch righteousness 1/3", "a dodge: 14.9 and 18.7")
end)

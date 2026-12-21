local H = require("harness")

-- The Unsealed Wrath seal cycle without the client (FRV-833): the seal pair for a weapon's base speed, the Echo stacks
-- counted from swings and their outcomes or taken from the buffs, and the next step.

local function Load()
    return (H.LoadAddon("addons/ForeverSpellTimers", { "Spells.lua", "Core.lua", "SealCycle.lua" }))
end

-- One swing with its outcome in the same moment, counted afterwards
local function Swing(ns, cycle, seal, at, event, isPhysical)
    ns.OnSwing(cycle, seal, at)
    if event then ns.OnHitOutcome(cycle, event, isPhysical ~= false, at) end
    ns.SettleSwing(cycle, at + 0.12)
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
        { 3.2, "righteousness", 2, "command" }, { 2.6, "righteousness", 2, "command" },
        { 2.5, "righteousness", 3, "fury" }, { 1.5, "righteousness", 3, "fury" },
        -- a float next to a limit is that limit
        { 3.2999999, "command", 3, "righteousness" }, { 2.5999999, "righteousness", 2, "command" }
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
    H.eq(Step(ns, cycle, pair, nil, 0), "start righteousness 0/2", "no seal yet")
    H.eq(Step(ns, cycle, pair, "righteousness", 0), "stack righteousness 0/2", "the seal is up")
    Swing(ns, cycle, "righteousness", 1, "WOUND")
    H.eq(Step(ns, cycle, pair, "righteousness", 1.2), "stack righteousness 1/2", "one stack")
    Swing(ns, cycle, "righteousness", 4, "WOUND")
    H.eq(Step(ns, cycle, pair, "righteousness", 4.2), "switch command 2/2", "enough stacks")
    H.eq(Step(ns, cycle, pair, "command", 5), "release command 2/2", "the other seal is up")
    Swing(ns, cycle, "command", 7, "DODGE")
    H.eq(Step(ns, cycle, pair, "command", 7.2), "release command 2/2", "a dodge releases nothing")
    Swing(ns, cycle, "command", 10, "WOUND")
    H.eq(Step(ns, cycle, pair, "command", 10.2), "start righteousness 0/2", "released")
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
    Swing(ns, cycle, "command", 20, "WOUND", false)
    H.eq(Stacks(20.2), 0, "holy damage alone is no hit of the weapon")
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

H.test("outcomes: near the swing on either side; silence counts only until the client told one", function()
    local ns = Load()
    local cycle = ns.NewSealCycle()
    local function Stacks(now) return ns.GetEchoStacks(cycle, "command", now) end
    Swing(ns, cycle, "command", 1)
    H.eq(Stacks(1.2), 1, "a client that tells nothing: the swing counts")
    ns.OnHitOutcome(cycle, "DODGE", true, 3.95)
    Swing(ns, cycle, "command", 4)
    H.eq(Stacks(4.2), 1, "a dodge just before the swing's event")
    ns.OnHitOutcome(cycle, "WOUND", true, 5)
    Swing(ns, cycle, "command", 7)
    H.eq(Stacks(7.2), 1, "someone else's hit two seconds ago is not this swing's; silence now means no hit")
    ns.OnSwing(cycle, "command", 10)
    ns.OnHitOutcome(cycle, "DODGE", true, 10)
    ns.OnHitOutcome(cycle, "WOUND", true, 10.05)
    ns.SettleSwing(cycle, 10.05)
    H.eq(Stacks(10.06), 1, "not counted before its time is over")
    ns.SettleSwing(cycle, 10.12)
    H.eq(Stacks(10.2), 2, "a hit and a dodge at once count as a hit")
    H.same({ cycle.landed, cycle.avoided, cycle.silent }, { 1, 1, 2 }, "for /fst debug")
end)

H.test("in a group: someone else's hit or dodge just after a swing takes nothing from it", function()
    local ns = Load()
    for _, case in ipairs({ { "WOUND", 2 }, { "DODGE", 1 } }) do
        local cycle = ns.NewSealCycle()
        Swing(ns, cycle, "command", 1, "WOUND")
        ns.OnSwing(cycle, "command", 4)
        ns.OnHitOutcome(cycle, case[1], true, 4)
        ns.OnHitOutcome(cycle, case[1], true, 4.11)
        ns.SettleSwing(cycle, 4.12)
        H.eq(ns.GetEchoStacks(cycle, "command", 4.2), case[2], case[1])
        H.eq(cycle.silent, 0, case[1] .. ": its outcome is known")
    end
end)

H.test("two swings close together: an extra attack stores nothing, a late count loses nothing", function()
    local ns = Load()
    local cycle = ns.NewSealCycle()
    ns.OnSwing(cycle, "command", 1)
    ns.OnSwing(cycle, "command", 1.05)
    ns.SettleSwing(cycle, 1.12)
    ns.SettleSwing(cycle, 1.17)
    H.eq(ns.GetEchoStacks(cycle, "command", 1.2), 1, "one stack")
    ns.OnSwing(cycle, "command", 3)
    ns.OnSwing(cycle, "command", 5)
    H.eq(ns.GetEchoStacks(cycle, "command", 5), 2, "the swing before is counted first")
end)

H.test("a readable buff wins over the count and is not counted twice", function()
    local ns = Load()
    local cycle = ns.NewSealCycle()
    Swing(ns, cycle, "command", 1, "WOUND")
    ns.SetEchoes(cycle, { command = { stacks = 3, expires = 16 } }, 2)
    H.eq(ns.GetEchoStacks(cycle, "command", 2), 3, "the buff's stacks")
    ns.SetEchoes(cycle, {}, 3)
    H.eq(ns.GetEchoStacks(cycle, "command", 3), 0, "no buff")

    -- the first hit of a fight: the buff was read, then the client hides it
    ns.OnSwing(cycle, "command", 5)
    ns.SetEchoes(cycle, { command = { stacks = 1, expires = 20 } }, 5.02)
    ns.SettleSwing(cycle, 5.12)
    H.eq(ns.GetEchoStacks(cycle, "command", 5.2), 1, "already in the buff")
    ns.OnSwing(cycle, "command", 8)
    ns.OnHitOutcome(cycle, "WOUND", true, 8)
    ns.SetEchoes(cycle, { command = { stacks = 1, expires = 20 } }, 8.02)
    ns.SettleSwing(cycle, 8.12)
    H.eq(ns.GetEchoStacks(cycle, "command", 8.2), 2, "the buff did not have it yet")
end)

H.test("steps: other seals, too many or too few stacks, the texts", function()
    local ns = Load()
    local cycle, pair = ns.NewSealCycle(), ns.PickSealPair(2.8)
    ns.SetEchoes(cycle, { righteousness = { stacks = 3, expires = 100 } }, 0)
    H.eq(Step(ns, cycle, pair, "righteousness", 1), "switch command 3/2", "one more than needed")
    H.eq(Step(ns, cycle, pair, nil, 1), "switch command 3/2", "the seal ran out, the stacks are there")
    ns.SetEchoes(cycle, { righteousness = { stacks = 1, expires = 100 } }, 0)
    H.eq(Step(ns, cycle, pair, "other", 1), "start righteousness 1/2", "another seal")
    H.eq(Step(ns, cycle, pair, "command", 1), "release command 1/2", "switched early: the next hit uses it up anyway")

    local function Text(action, stacks, target)
        return ns.DescribeSealStep({ action = action, stacks = stacks, target = target }, "Seal of X")
    end
    H.eq(Text("start", 0, 3), "Cast Seal of X", "start")
    H.eq(Text("switch", 3, 3), "Cast Seal of X", "switch")
    H.eq(Text("stack", 1, 3), "Keep hitting 1/3", "stack")
    H.eq(Text("release", 3, 3), "Hit to release 3", "release")
    H.eq(ns.IsCastStep({ action = "switch" }) and not ns.IsCastStep({ action = "stack" }), true, "what is a cast")
end)

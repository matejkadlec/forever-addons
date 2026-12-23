local H = require("harness")

-- ForeverSpellTimers' conditions for a text without the client (FRV-875): which one holds in which state, their
-- defaults, the check of saved ones, and when a timed one ends.

local function Load()
    return (H.LoadAddon("addons/ForeverSpellTimers", { "JimsForeverSettings.lua", "Spells.lua", "Core.lua", "SealTexts.lua",
        "Conditions.lua", "SettingsList.lua" }))
end

-- The conditions with every one off but these
local function Only(ns, on)
    local settings = ns.DefaultConditions()
    for key, value in pairs(settings) do
        if type(value) == "boolean" then settings[key] = false end
    end
    for key, value in pairs(on) do settings[key] = value end
    return settings
end

H.test("each condition alone holds in its own state only", function()
    local ns = Load()
    local states = {
        world = {}, outside = { instanceType = "none" }, fight = { inCombat = true, instanceType = "none" },
        stacks = { hasStacks = true }, after = { sinceCombat = 10 }, dungeon = { instanceType = "party" },
        raid = { instanceType = "raid" }, scenario = { instanceType = "scenario" }, battleground = { instanceType = "pvp" },
        arena = { instanceType = "arena" }
    }
    for key, holds in pairs({
        inCombat = { fight = true }, stacksLeft = { stacks = true },
        inDungeon = { dungeon = true, raid = true, scenario = true },
        inBattleground = { battleground = true, arena = true },
        -- it extends "In combat" and does nothing alone
        afterCombat = {}
    }) do
        local settings = Only(ns, { [key] = true })
        for name, state in pairs(states) do
            H.eq(ns.FindCondition(settings, state), holds[name] and key or nil, key .. " in " .. name)
        end
        H.eq(ns.HasCondition(settings), key ~= "afterCombat", key .. " can show the text")
    end
    local always, none = Only(ns, { always = true }), Only(ns, {})
    for name, state in pairs(states) do
        H.eq(ns.FindCondition(always, state), "always", "Always in " .. name)
        H.eq(ns.FindCondition(none, state), nil, "nothing on in " .. name)
    end
    H.eq(ns.HasCondition(always), true, "Always")
    H.eq(ns.HasCondition(none), false, "nothing")
end)

H.test("the defaults: in combat, with stacks left, in a dungeon, raid or battleground, nowhere else", function()
    local ns = Load()
    local settings = ns.DefaultConditions()
    for _, case in ipairs({
        { { inCombat = true }, "inCombat" }, { { hasStacks = true }, "stacksLeft" },
        { { instanceType = "party" }, "inDungeon" }, { { instanceType = "pvp" }, "inBattleground" },
        { { instanceType = "none" } }, { { sinceCombat = 1 } }, { {} },
        -- several at once: the first of the settings' order is the one that is named
        { { inCombat = true, hasStacks = true, instanceType = "raid" }, "inCombat" }
    }) do
        H.eq(ns.FindCondition(settings, case[1]), case[2], tostring(case[2]))
    end
    H.eq(ns.DescribeCondition(settings, { instanceType = "party" }), "shown by \"In a dungeon or raid\"", "/fst debug")
    H.eq(ns.DescribeCondition(settings, {}), "hidden, no condition holds", "/fst debug, none")
end)

H.test("Keep showing after combat: for its seconds, only with In combat, and when it ends", function()
    local ns = Load()
    local settings = Only(ns, { inCombat = true, afterCombat = true })
    H.eq(ns.FindCondition(settings, { sinceCombat = 0 }), "afterCombat", "the fight just ended")
    H.eq(ns.FindCondition(settings, { sinceCombat = 29.9 }), "afterCombat", "29.9 s")
    H.eq(ns.FindCondition(settings, { sinceCombat = 30 }), nil, "30 s")
    H.eq(ns.FindCondition(settings, {}), nil, "no fight yet")
    H.eq(ns.ConditionEndsIn(settings, { sinceCombat = 12 }), 18, "18 s left")
    H.eq(ns.ConditionEndsIn(settings, { sinceCombat = 30 }), nil, "over")
    H.eq(ns.ConditionEndsIn(settings, {}), nil, "nothing that ends")
    H.eq(ns.ConditionEndsIn(settings, { inCombat = true }), nil, "a fight has no known end")
    settings.afterCombatSeconds = 5
    H.eq(ns.FindCondition(settings, { sinceCombat = 6 }), nil, "the number counts")
    settings.inCombat = false
    H.eq(ns.FindCondition(settings, { sinceCombat = 1 }), nil, "without In combat")
    H.eq(ns.ConditionEndsIn(settings, { sinceCombat = 1 }), nil, "nor an end")
end)

H.test("dead, as a ghost or on a flight path nothing shows, also with Always", function()
    local ns = Load()
    for _, settings in ipairs({ ns.DefaultConditions(), Only(ns, { always = true }) }) do
        for _, key in ipairs({ "isDead", "isOnTaxi" }) do
            H.eq(ns.FindCondition(settings, { [key] = true, inCombat = true, instanceType = "party" }), nil, key)
        end
    end
    H.eq(ns.DescribeCondition(ns.DefaultConditions(), { isDead = true }), "hidden, you are dead or a ghost", "dead")
    H.eq(ns.DescribeCondition(ns.DefaultConditions(), { isOnTaxi = true }), "hidden, you are on a flight path", "taxi")
end)

H.test("saved conditions: chosen ones stay, broken and missing ones get their defaults, the number its limits", function()
    local ns = Load()
    local function Clean(saved)
        return ns.CleanSettings({ wrathHelper = { conditions = saved, conditionsMove = 1 } }).wrathHelper.conditions
    end
    H.same(Clean(nil), ns.DefaultConditions(), "nothing saved")
    H.same(Clean("yes"), ns.DefaultConditions(), "no table")
    H.same(Clean({ always = 1, inCombat = "no", afterCombatSeconds = {}, inDungeon = 0 }),
        ns.DefaultConditions(), "broken ones")
    local mine = { always = true, inCombat = false, afterCombat = true, afterCombatSeconds = 45, stacksLeft = false,
        inDungeon = false, inBattleground = false }
    local copy = {}
    for key, value in pairs(mine) do copy[key] = value end
    H.same(Clean(mine), copy, "chosen ones")
    for _, case in ipairs({ { 0, 5 }, { 4, 5 }, { 5, 5 }, { 29.6, 30 }, { 120, 120 }, { 999, 120 }, { "60", 60 },
        { 0 / 0, nil }, { "many", nil } }) do
        H.eq(ns.settings:Check("wrathHelper.conditions.afterCombatSeconds", case[1]), case[2], "seconds " .. tostring(case[1]))
    end
end)

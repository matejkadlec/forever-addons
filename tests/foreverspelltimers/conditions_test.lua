local H = require("harness")

-- ForeverSpellTimers' conditions for a text without the client (FRV-875, FRV-876, FRV-877): which one holds in which
-- state, which hides the text, their defaults, the check of saved ones, and when a timed one ends or starts.

local function Load()
    return (H.LoadAddon("addons/ForeverSpellTimers", { "JimsForeverSettings.lua", "Spells.lua", "Reminders.lua", "Core.lua", "SealTexts.lua",
        "Conditions.lua", "ReminderCore.lua", "SettingsList.lua" }))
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
        arena = { instanceType = "arena" }, group = { groupSeconds = 15 }, enemy = { hasEnemy = true },
        mounted = { isMounted = true }, city = { isResting = true }
    }
    for key, holds in pairs({
        inCombat = { fight = true }, stacksLeft = { stacks = true },
        inDungeon = { dungeon = true, raid = true, scenario = true },
        inBattleground = { battleground = true, arena = true },
        inGroup = { group = true }, enemyTargeted = { enemy = true },
        -- these two hide and never show
        hideMounted = {}, hideResting = {},
        -- it extends "In combat" and does nothing alone
        afterCombat = {}
    }) do
        local settings = Only(ns, { [key] = true })
        for name, state in pairs(states) do
            H.eq(ns.FindCondition(settings, state), holds[name] and key or nil, key .. " in " .. name)
        end
        H.eq(ns.HasCondition(settings), key ~= "afterCombat" and not key:find("^hide"), key .. " can show the text")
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
        { { instanceType = "none" } }, { { sinceCombat = 1 } }, { {} }, { { groupSeconds = 600 } }, { { hasEnemy = true } },
        { { hasStacks = true, isMounted = true } }, { { instanceType = "party", isResting = true } },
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
        inGroup = true, inGroupSeconds = 40, inDungeon = false, inBattleground = false, enemyTargeted = true,
        hideMounted = false, hideResting = false }
    local copy = {}
    for key, value in pairs(mine) do copy[key] = value end
    H.same(Clean(mine), copy, "chosen ones")
    for _, case in ipairs({ { 0, 5 }, { 4, 5 }, { 5, 5 }, { 29.6, 30 }, { 120, 120 }, { 999, 120 }, { "60", 60 },
        { 0 / 0, nil }, { "many", nil } }) do
        H.eq(ns.settings:Check("wrathHelper.conditions.afterCombatSeconds", case[1]), case[2], "seconds " .. tostring(case[1]))
    end
    for _, case in ipairs({ { 0, 0 }, { -3, 0 }, { 60, 60 }, { 61, 60 }, { "15", 15 } }) do
        H.eq(ns.settings:Check("wrathHelper.conditions.inGroupSeconds", case[1]), case[2], "in the group " .. tostring(case[1]))
    end
end)

H.test("In a group: only after its seconds in the group, 0 at once, never without a group (FRV-876)", function()
    local ns = Load()
    local settings = Only(ns, { inGroup = true })
    H.eq(ns.FindCondition(settings, { groupSeconds = 0 }), nil, "just joined")
    H.eq(ns.FindCondition(settings, { groupSeconds = 14.9 }), nil, "14.9 s")
    H.eq(ns.FindCondition(settings, { groupSeconds = 15 }), "inGroup", "15 s")
    H.eq(ns.FindCondition(settings, { groupSeconds = 9000 }), "inGroup", "and on")
    H.eq(ns.FindCondition(settings, {}), nil, "no group")
    H.eq(ns.ConditionStartsIn(settings, { groupSeconds = 4 }), 11, "11 s to wait")
    H.eq(ns.ConditionStartsIn(settings, { groupSeconds = 15 }), nil, "the wait is over")
    H.eq(ns.ConditionStartsIn(settings, {}), nil, "no group to wait for")
    settings.inGroupSeconds = 0
    H.eq(ns.FindCondition(settings, { groupSeconds = 0 }), "inGroup", "0: at once")
    H.eq(ns.ConditionStartsIn(settings, { groupSeconds = 0 }), nil, "0: no wait")
    settings.inGroupSeconds, settings.inGroup = 15, false
    H.eq(ns.FindCondition(settings, { groupSeconds = 20 }), nil, "off")
    H.eq(ns.ConditionStartsIn(settings, { groupSeconds = 4 }), nil, "off: no wait")
    H.eq(ns.FindCondition(Only(ns, { inGroup = true, always = true }), { groupSeconds = 1 }), "always", "with Always")
end)

H.test("the hiding conditions: over whatever shows out of combat, never in combat, never over Always (FRV-877)", function()
    local ns = Load()
    for key, field in pairs({ hideMounted = "isMounted", hideResting = "isResting" }) do
        local settings = ns.DefaultConditions()
        settings.afterCombat, settings.inGroup, settings.enemyTargeted = true, true, true
        for _, state in ipairs({ { sinceCombat = 1 }, { hasStacks = true }, { groupSeconds = 15 }, { instanceType = "party" },
            { instanceType = "pvp" }, { hasEnemy = true } }) do
            local shownBy = ns.FindCondition(settings, state)
            H.eq(shownBy ~= nil, true, "shown without it")
            state[field] = true
            local shown, hiddenBy = ns.FindCondition(settings, state)
            H.eq(shown, nil, key .. " over " .. shownBy)
            H.eq(hiddenBy, key, "which one it is")
            settings[key] = false
            H.eq(ns.FindCondition(settings, state), shownBy, key .. " off")
            settings[key] = true
            state.inCombat = true
            H.eq(ns.FindCondition(settings, state), "inCombat", key .. " in combat")
        end
        settings.inCombat = false
        H.eq(ns.FindCondition(settings, { inCombat = true, hasEnemy = true, [field] = true }), "enemyTargeted",
            key .. " in combat by another condition")
        settings.always = true
        H.eq(ns.FindCondition(settings, { [field] = true }), "always", key .. " with Always")
    end
    H.eq(ns.DescribeCondition(ns.DefaultConditions(), { hasStacks = true, isMounted = true }),
        "hidden by \"Hide while mounted\"", "/fst debug")
    H.eq(ns.DescribeCondition(ns.DefaultConditions(), { isMounted = true }), "hidden, no condition holds", "nothing to hide")
end)

H.test("With an enemy targeted: beside the others, not while dead, not with Always (FRV-877)", function()
    local ns = Load()
    local settings = Only(ns, { enemyTargeted = true, inCombat = true })
    H.eq(ns.FindCondition(settings, { hasEnemy = true }), "enemyTargeted", "out of combat")
    H.eq(ns.FindCondition(settings, { hasEnemy = true, inCombat = true }), "inCombat", "in combat the first one is named")
    H.eq(ns.FindCondition(settings, {}), nil, "no enemy")
    H.eq(ns.FindCondition(settings, { hasEnemy = true, isDead = true }), nil, "dead")
    settings.always = true
    H.eq(ns.FindCondition(settings, { hasEnemy = true }), "always", "with Always")
end)

H.test("conditions of somebody who has only some of them: the missing ones do not count (FRV-857)", function()
    local ns = Load()
    local settings = ns.DefaultReminders().conditions
    H.same(settings, { always = false, inCombat = true, afterCombat = false, afterCombatSeconds = 30, inDungeon = true,
        inBattleground = true }, "the reminders' defaults")
    for _, case in ipairs({ { { inCombat = true }, "inCombat" }, { { instanceType = "raid" }, "inDungeon" },
        { { instanceType = "pvp" }, "inBattleground" }, { {} }, { { hasStacks = true } }, { { groupSeconds = 99 } },
        { { hasEnemy = true } }, { { instanceType = "party", isMounted = true, isResting = true }, "inDungeon" } }) do
        H.eq(ns.FindCondition(settings, case[1]), case[2], tostring(case[2]))
    end
    H.eq(ns.ConditionStartsIn(settings, { groupSeconds = 1 }), nil, "no wait in a group")
    local db = ns.CleanSettings({ reminders = { conditions = { always = true } } })
    H.eq(db.reminders.conditions.always and not db.wrathHelper.conditions.always, true, "saved apart from the helper's")
end)

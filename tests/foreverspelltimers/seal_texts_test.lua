local H = require("harness")

-- The Unsealed Wrath helper's texts and their settings without the client (FRV-834): what each step of the cycle reads
-- like and which kind of text it is, the settings' defaults, what a broken or an older saved table becomes, the limits
-- of the numbers and how often an effect plays.

local function Load()
    return (H.LoadAddon("addons/ForeverSpellTimers", { "JimsForeverSettings.lua", "Spells.lua", "reminders/", "Core.lua", "SealCycle.lua",
        "SealTexts.lua", "Conditions.lua", "ReminderCore.lua", "SettingsList.lua" }))
end

-- The helper's saved settings after the AddOn has loaded them
local function CleanHelper(ns, saved)
    return ns.CleanSettings({ wrathHelper = saved }).wrathHelper
end

H.test("the texts: a cast in and out of a fight, the stacks so far, the last swing a kind of its own", function()
    local ns = Load()
    for _, case in ipairs({
        { "start", 0, 3, true, "Cast Seal of X", "cast" },
        { "switch", 3, 1, true, "Cast Seal of X", "cast" },
        { "start", 0, 3, false, "Pre-cast Seal of X", "cast" },
        { "stack", 0, 3, true, "Keep hitting 0/3", "swing" },
        { "stack", 1, 2, true, "Keep hitting 1/3", "swing" },
        { "stack", 2, 1, true, "Keep hitting 2/3", "last" },
        { "release", 3, 1, true, "Hit to release 3", "last" },
        { "mana", 0, 1, true, "Keep hitting for mana", "swing" }
    }) do
        local step = { action = case[1], stacks = case[2], target = 3, swings = case[3] }
        local text, kind = ns.DescribeSealStep(step, "Seal of X", case[4])
        H.eq(text, case[5], case[1] .. " with " .. case[2])
        H.eq(kind, case[6], "the kind of " .. text)
    end
end)

H.test("the time left ends every text about stacks, and no other", function()
    local ns = Load()
    for _, case in ipairs({
        { "release", 3, 12, "Hit to release 3 (12 seconds left)" }, { "stack", 1, 8, "Keep hitting 1/2 (8 seconds left)" },
        { "stack", 1, 1, "Keep hitting 1/2 (1 second left)" }, { "stack", 0, nil, "Keep hitting 0/2" },
        { "switch", 2, 9, "Cast Seal of X" }, { "mana", 0, nil, "Keep hitting for mana" }, { "start", 1, 9, "Cast Seal of X" }, { "start", 0, nil, "Cast Seal of X" }
    }) do
        local text, _, timeLeft = ns.DescribeSealStep({ action = case[1], stacks = case[2], target = 2, swings = 1,
            secondsLeft = case[3] }, "Seal of X", true)
        H.eq(text .. timeLeft, case[4], case[1] .. " with " .. case[2])
    end
end)

H.test("the defaults: the first draft's look, every text small, white and without an effect, with the icon", function()
    local ns = Load()
    local helper = ns.DefaultSealHelper()
    H.eq(helper.dynamic, true, "dynamic (FRV-843)")
    H.eq(helper.switchAt, 3, "3 stacks (FRV-856)")
    H.eq(helper.wrongSeal, 1, "release from 1 stack (FRV-878)")
    H.same(helper.conditions, ns.DefaultConditions(), "the conditions (FRV-875)")
    H.eq(helper.showIcon, true, "the seal's icon")
    for _, kind in ipairs(ns.TEXT_KINDS) do
        H.same(helper[kind.key], { font = ns.DEFAULT_FONT, size = 15, color = { r = 1, g = 1, b = 1 }, effect = "none",
            repeatMode = "loop", repeatCount = 3, speed = "medium" }, kind.key)
    end
    helper.cast.color.r = 0.5
    H.eq(helper.swing.color.r, 1, "every kind has its own color")
    H.eq(ns.DefaultSealHelper().cast.color.r, 1, "the presets are copied, not shared")
end)

H.test("the icon's size: with the bars' height, never smaller than the text", function()
    local ns = Load()
    for _, case in ipairs({ { 16, 15, 28 }, { 6, 15, 22 }, { 40, 15, 48 }, { 16, 39, 39 }, { 40, 80, 80 } }) do
        H.eq(ns.SealIconSize(case[1], case[2]), case[3], case[1] .. " px bars, " .. case[2] .. " px text")
    end
end)

H.test("a preset's color, a font and every choice is valid; anything else is not", function()
    local ns = Load()
    ns.CleanSettings(nil)
    for _, list in ipairs({ { "effect", ns.TEXT_EFFECTS }, { "repeatMode", ns.TEXT_REPEATS }, { "speed", ns.TEXT_SPEEDS } }) do
        for _, choice in ipairs(list[2]) do
            H.eq(ns.settings:Check("wrathHelper.cast." .. list[1], choice.value), choice.value, list[1] .. " " .. choice.name)
        end
        H.eq(ns.settings:Check("wrathHelper.cast." .. list[1], "spin"), nil, list[1] .. ": an unknown choice")
    end
    for _, preset in ipairs(ns.TEXT_COLORS) do
        H.same(ns.settings:Check("wrathHelper.cast.color", preset), { r = preset.r, g = preset.g, b = preset.b }, preset.name)
    end
    H.eq(ns.settings:Check("wrathHelper.cast.color", { r = 1, g = 0 }), nil, "no color")
    H.eq(ns.settings:Check("wrathHelper.cast.font", ""), nil, "no font")
end)

H.test("Custom repeats: 1 to 99, a typed 0 becomes 1; the font size has its limits too", function()
    local ns = Load()
    ns.CleanSettings(nil)
    for _, case in ipairs({ { 0, 1 }, { 1, 1 }, { "7", 7 }, { 99, 99 }, { 100, 99 }, { 999, 99 }, { -5, 1 } }) do
        H.eq(ns.settings:Check("wrathHelper.cast.repeatCount", case[1]), case[2], "repeat " .. case[1])
    end
    H.eq(ns.settings:Check("wrathHelper.cast.repeatCount", "many"), nil, "not a number")
    H.eq(ns.settings:Check("wrathHelper.cast.repeatCount", 0 / 0), nil, "NaN")
    H.eq(ns.settings:Check("wrathHelper.cast.size", 1), ns.TEXT_SIZE.min, "a tiny text")
    H.eq(ns.settings:Check("wrathHelper.cast.size", 500), ns.TEXT_SIZE.max, "a huge text")
end)

H.test("how often and how fast an effect plays", function()
    local ns = Load()
    H.eq(ns.EffectPlays({ repeatMode = "loop", repeatCount = 5 }), nil, "Loop: on and on")
    H.eq(ns.EffectPlays({ repeatMode = "once", repeatCount = 5 }), 1, "Once")
    H.eq(ns.EffectPlays({ repeatMode = "custom", repeatCount = 5 }), 5, "Custom")
    local last = 0
    for _, speed in ipairs(ns.TEXT_SPEEDS) do
        local factor = ns.EffectSpeed({ speed = speed.value })
        H.eq(factor > last, true, speed.name .. " takes longer than the one before")
        last = factor
    end
    H.eq(ns.EffectSpeed({ speed = "medium" }), 1, "Medium")
end)

H.test("saved settings: those of 2.1 get the defaults, chosen ones stay, broken ones are mended", function()
    local ns = Load()
    local old = { enabled = true, width = 240, height = 18, showIcon = false, unsealedWrath = false, x = 3, y = 4,
        spells = { summonHawk = { enabled = false, color = { r = 0, g = 0, b = 1 } },
            paladinSeals = { enabled = false, color = { r = 1, g = 0, b = 0 } } } }
    local db = ns.CleanSettings(old)
    H.same(db.wrathHelper, ns.DefaultSealHelper(), "the new settings of an older install")
    H.same(db.reminders, ns.DefaultReminders(), "the reminders' too")
    db.wrathHelper, db.reminders = nil, nil
    -- the spells of later versions come with their defaults (core_test.lua)
    for _, entry in ipairs(ns.SPELLS) do
        if entry.class ~= "HUNTER" and entry.class ~= "PALADIN" then
            H.eq(db.spells[entry.key].enabled, entry.enabled, entry.key .. ": its default")
            db.spells[entry.key] = nil
        end
    end
    -- 2.2.0's table held that version's big, green, pulsing defaults
    local tried = ns.CleanSettings({ sealHelper = { preCast = true, cast = { size = 39, effect = "pulse" } } })
    H.eq(tried.sealHelper, nil, "2.2.0's looks are gone")
    H.same(tried.wrathHelper, ns.DefaultSealHelper(), "and do not come back as saved ones")
    H.same(db, { enabled = true, width = 240, height = 18, showIcon = false, shortTotems = true, unsealedWrath = false, x = 3, y = 4,
        warnUnder = 0, warnColor = { r = 1, g = 0.15, b = 0.1 }, warnOpacity = 100,
        spells = { summonHawk = { enabled = false, color = { r = 0, g = 0, b = 1 }, opacity = 100 },
            paladinSeals = { enabled = false, color = { r = 1, g = 0, b = 0 }, opacity = 100 } } }, "everything else as it was")

    local mine = ns.DefaultSealHelper()
    mine.conditions.inCombat, mine.conditions.afterCombatSeconds, mine.showIcon, mine.wrongSeal = false, 45, false, 2
    mine.swing = { font = "Fonts\\MORPHEUS.TTF", size = 20, color = { r = 0.1, g = 0.2, b = 0.3 }, effect = "shake",
        repeatMode = "custom", repeatCount = 12, speed = "verySlow" }
    local copy = ns.DefaultSealHelper()
    copy.conditions.inCombat, copy.conditions.afterCombatSeconds, copy.showIcon, copy.wrongSeal = false, 45, false, 2
    copy.swing = { font = "Fonts\\MORPHEUS.TTF", size = 20, color = { r = 0.1, g = 0.2, b = 0.3 }, effect = "shake",
        repeatMode = "custom", repeatCount = 12, speed = "verySlow" }
    H.same(CleanHelper(ns, mine), copy, "chosen settings stay")

    local broken = CleanHelper(ns, { preCast = "yes", keepStacks = 0, conditions = 7, showIcon = 1, cast = 5,
        last = { font = 7, size = "big", color = { r = 1 }, effect = "spin", repeatCount = 0, speed = "fast" } })
    H.same(broken.conditions, ns.DefaultConditions(), "conditions")
    H.eq(broken.showIcon, true, "showIcon")
    H.same(broken.cast, ns.DefaultSealHelper().cast, "a broken text")
    H.same(broken.swing, ns.DefaultSealHelper().swing, "a missing text")
    local last = ns.DefaultSealHelper().last
    last.repeatCount, last.speed = 1, "fast"
    H.same(broken.last, last, "what is valid of a text stays")
end)

H.test("the old switches move into the conditions once: preCast on is Always, keepStacks keeps its value (FRV-875)", function()
    local ns = Load()
    for _, case in ipairs({
        -- preCast, keepStacks: always, stacksLeft
        { true, true, true, true }, { false, true, false, true }, { true, false, true, false },
        { false, false, false, false }, { nil, nil, false, true }
    }) do
        local name = tostring(case[1]) .. " " .. tostring(case[2])
        local helper = CleanHelper(ns, { switchAt = 2, preCast = case[1], keepStacks = case[2], showIcon = false,
            withBar = false, x = 5, y = 6, meter = false })
        local expected = ns.DefaultSealHelper()
        expected.switchAt, expected.showIcon, expected.withBar, expected.meter = 2, false, false, false
        expected.x, expected.y = 5, 6
        expected.conditions.always, expected.conditions.stacksLeft = case[3], case[4]
        H.same(helper, expected, name .. ": everything else as it was")

        -- what is chosen afterwards stays, also when 2.8 was used in between and wrote its two switches again
        helper.conditions.always, helper.conditions.stacksLeft = not case[3], not case[4]
        helper.preCast, helper.keepStacks = case[3], case[4]
        expected.conditions.always, expected.conditions.stacksLeft = not case[3], not case[4]
        H.same(CleanHelper(ns, helper), expected, name .. ": not moved again")
        helper.conditionsMove, helper.preCast, expected.conditionsMove = 9, case[3], 9
        H.same(CleanHelper(ns, helper), expected, name .. ": the mark of a newer version stays")
    end
end)

H.test("With the wrong seal up: its choices follow Switch seals at, a saved number that it reached stacks again (FRV-878)", function()
    local ns = Load()
    for value = 1, 3 do
        H.eq(CleanHelper(ns, { wrongSeal = value }).wrongSeal, value, "chosen: " .. value)
    end
    for _, value in ipairs({ 0, 4, 1.5, "2", true }) do
        H.eq(CleanHelper(ns, { wrongSeal = value }).wrongSeal, 1, "broken: " .. tostring(value))
    end
    H.eq(CleanHelper(ns, { switchAt = 2 }).wrongSeal, 1, "2.8's settings")
    local function Values(switchAt)
        local list = {}
        for i, choice in ipairs(ns.WrongSealChoices(switchAt)) do list[i] = choice.value end
        return list
    end
    H.same(Values(3), { 1, 2, 3 }, "3 stacks")
    H.same(Values(2), { 1, 3 }, "2 stacks")
    for _, case in ipairs({
        -- switchAt, saved, the choice that counts, the stacks to release from
        { 3, 1, 1, 1 }, { 3, 2, 2, 2 }, { 3, 3, 3, math.huge }, { 2, 1, 1, 1 }, { 2, 2, 3, math.huge },
        { 2, 3, 3, math.huge }, { 1, 1, 1, 1 }, { 1, 2, 1, 1 }, { 1, 3, 1, 1 }
    }) do
        local settings = { switchAt = case[1], wrongSeal = case[2] }
        H.eq(ns.WrongSealChoice(settings), case[3], case[2] .. " with " .. case[1])
        H.eq(ns.ReleaseFrom(settings), case[4], case[2] .. " with " .. case[1] .. ": from")
        H.eq(ns.SwitchAt(settings), case[1], case[2] .. " with " .. case[1] .. ": the stacks")
        -- the dynamic mode uses neither (FRV-843); the page goes on showing the choice
        settings.dynamic = true
        H.same({ ns.SwitchAt(settings), ns.ReleaseFrom(settings), ns.WrongSealChoice(settings) }, { 3, 1, case[3] },
            case[2] .. " with " .. case[1] .. ": dynamic")
    end
end)

H.test("Enable dynamic seal switching: on for saved settings without it, which stay as they were (FRV-843)", function()
    local ns = Load()
    local saved = CleanHelper(ns, { switchAt = 2, wrongSeal = 3, meter = false })
    H.same({ saved.dynamic, saved.switchAt, saved.wrongSeal, saved.meter }, { true, 2, 3, false }, "2.16's settings")
    H.eq(CleanHelper(ns, { dynamic = false }).dynamic, false, "switched off")
    H.eq(CleanHelper(ns, { dynamic = 1 }).dynamic, true, "broken")
end)

H.test("Switch seals at: 1, 2 or 3 stay, saved settings without it or with anything else get 3 (FRV-856)", function()
    local ns = Load()
    for value = 1, 3 do
        H.eq(CleanHelper(ns, { switchAt = value }).switchAt, value, "chosen: " .. value)
    end
    for _, value in ipairs({ 0, 4, 1.5, "2", true }) do
        H.eq(CleanHelper(ns, { switchAt = value }).switchAt, 3, "broken: " .. tostring(value))
    end
    H.eq(CleanHelper(ns, { preCast = true }).switchAt, 3, "2.7's settings")
end)

H.test("the place of its own: none by default, whole and in range, never half of one (FRV-845)", function()
    local ns = Load()
    local helper = CleanHelper(ns, nil)
    H.eq(helper.withBar and helper.x == nil and helper.y == nil, true, "it moves with the bar")
    for _, case in ipairs({ { 10.4, -20, 10, -20 }, { 10, nil, nil, nil }, { "far", 5, nil, nil }, { 9999, 5, nil, nil } }) do
        helper = CleanHelper(ns, { withBar = false, x = case[1], y = case[2] })
        H.eq(helper.withBar, false, "apart")
        H.eq(helper.x, case[3], "x of " .. tostring(case[1]))
        H.eq(helper.y, case[4], "y of " .. tostring(case[1]))
    end
end)

H.test("Prefer Seal of Wisdom when out of mana: on, 10% and 20%, also for saved settings without it (FRV-1066)", function()
    local ns = Load()
    local function Three(helper) return { helper.wisdom, helper.wisdomUnder, helper.wisdomBack, ns.ManaBack(helper) } end
    H.same(Three(ns.DefaultSealHelper()), { true, 10, 20, 20 }, "the defaults")
    for _, case in ipairs({
        { { switchAt = 2 }, { true, 10, 20, 20 }, "2.25's settings" },
        { { wisdom = false, wisdomUnder = 30, wisdomBack = 45 }, { false, 30, 45, 45 }, "chosen" },
        { { wisdom = 1, wisdomUnder = "much", wisdomBack = {} }, { true, 10, 20, 20 }, "broken" },
        { { wisdomUnder = 2, wisdomBack = 400 }, { true, 5, 100, 100 }, "out of range" },
        -- always above the first one; the saved number is kept
        { { wisdomUnder = 25 }, { true, 25, 20, 26 }, "the first one at or over the second" },
        { { wisdomUnder = 50, wisdomBack = 50 }, { true, 50, 50, 51 }, "the same number" }
    }) do
        H.same(Three(CleanHelper(ns, case[1])), case[2], case[3])
    end
end)

H.test("Prefer Seal of Light at low health: on, 35% and 55%, also for saved settings without it, and its texts (FRV-1206)", function()
    local ns = Load()
    local function Three(helper) return { helper.light, helper.lightUnder, helper.lightBack, ns.HealthBack(helper) } end
    H.same(Three(ns.DefaultSealHelper()), { true, 35, 55, 55 }, "the defaults")
    for _, case in ipairs({
        { { wisdomUnder = 12 }, { true, 35, 55, 55 }, "2.28's settings" },
        { { light = false, lightUnder = 20, lightBack = 90 }, { false, 20, 90, 90 }, "chosen" },
        { { light = 1, lightUnder = "much", lightBack = {} }, { true, 35, 55, 55 }, "broken" },
        { { lightUnder = 2, lightBack = 400 }, { true, 10, 100, 100 }, "out of range" },
        { { lightUnder = 95 }, { true, 80, 55, 81 }, "always above the first one, the saved number is kept" }
    }) do
        H.same(Three(CleanHelper(ns, case[1])), case[2], case[3])
    end
    for _, case in ipairs({
        { { action = "start", stacks = 0, target = 3, swings = 1 }, "Cast Seal of Light", "cast" },
        { { action = "release", stacks = 2, target = 3, swings = 1 }, "Hit to release 2", nil },
        { { action = "health", stacks = 0, target = 3, swings = 1 }, "Keep hitting for health", "swing" }
    }) do
        local text, kind, timeLeft = ns.DescribeSealStep(case[1], "Seal of Light", true)
        H.eq(text, case[2], case[1].action)
        if case[3] then H.eq(kind, case[3], "its look") end
        H.eq(timeLeft, "", "no time left")
    end
end)

H.test("Prefer to consume stacks of Wisdom / of Light: on, also for saved settings without them, and the counted texts (FRV-1252)", function()
    local ns = Load()
    local function Both(helper) return { helper.consumeWisdom, helper.consumeLight } end
    H.same(Both(ns.DefaultSealHelper()), { true, true }, "the defaults")
    H.same(Both(CleanHelper(ns, { lightUnder = 40 })), { true, true }, "2.30's settings")
    H.same(Both(CleanHelper(ns, { consumeWisdom = false, consumeLight = 1 })), { false, true }, "chosen, broken")
    for _, case in ipairs({
        -- the action, the stacks, the seconds left, the text, its look
        { "mana", 0, nil, "Keep hitting for mana 0/3", "swing" }, { "mana", 1, 15, "Keep hitting for mana 1/3 (15 seconds left)", "swing" },
        { "health", 2, 9, "Keep hitting for health 2/3 (9 seconds left)", "last" },
        { "health", 3, 1, "Keep hitting for health 3/3 (1 second left)", "swing" }
    }) do
        local text, kind, timeLeft = ns.DescribeSealStep({ action = case[1], stacks = case[2], target = 1, swings = 3 - case[2],
            secondsLeft = case[3], maximum = 3 }, "Seal of X", true)
        H.same({ text .. timeLeft, kind }, { case[4], case[5] }, case[1] .. " with " .. case[2])
    end
end)

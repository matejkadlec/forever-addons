local H = require("harness")

-- The Unsealed Wrath helper's texts and their settings without the client (FRV-834): what each step of the cycle reads
-- like and which kind of text it is, the settings' defaults, what a broken or an older saved table becomes, the limits
-- of the numbers and how often an effect plays.

local function Load()
    return (H.LoadAddon("addons/ForeverSpellTimers", { "Spells.lua", "Core.lua", "SealCycle.lua", "SealTexts.lua" }))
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
        { "release", 3, 1, true, "Hit to release 3", "last" }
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
        { "switch", 2, 9, "Cast Seal of X" }, { "start", 1, 9, "Cast Seal of X" }, { "start", 0, nil, "Cast Seal of X" }
    }) do
        local text, _, timeLeft = ns.DescribeSealStep({ action = case[1], stacks = case[2], target = 2, swings = 1,
            secondsLeft = case[3] }, "Seal of X", true)
        H.eq(text .. timeLeft, case[4], case[1] .. " with " .. case[2])
    end
end)

H.test("the defaults: the first draft's look, every text small, white and without an effect, with the icon", function()
    local ns = Load()
    local helper = ns.DefaultSealHelper()
    H.eq(helper.switchAt, 3, "3 stacks (FRV-856)")
    H.eq(helper.preCast, false, "nothing out of a fight")
    H.eq(helper.keepStacks, true, "but the stacks left after it (FRV-847)")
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
    for _, list in ipairs({ { "effect", ns.TEXT_EFFECTS }, { "repeatMode", ns.TEXT_REPEATS }, { "speed", ns.TEXT_SPEEDS } }) do
        for _, choice in ipairs(list[2]) do
            H.eq(ns.CleanTextOption(list[1], choice.value), choice.value, list[1] .. " " .. choice.name)
        end
        H.eq(ns.CleanTextOption(list[1], "spin"), nil, list[1] .. ": an unknown choice")
    end
    for _, preset in ipairs(ns.TEXT_COLORS) do
        H.same(ns.CleanTextOption("color", preset), { r = preset.r, g = preset.g, b = preset.b }, preset.name)
    end
    H.eq(ns.CleanTextOption("color", { r = 2, g = 0, b = 0 }), nil, "no color")
    H.eq(ns.CleanTextOption("font", ""), nil, "no font")
    H.eq(ns.CleanTextOption("shadow", true), nil, "no such setting")
end)

H.test("Custom repeats: 1 to 99, a typed 0 becomes 1; the font size has its limits too", function()
    local ns = Load()
    for _, case in ipairs({ { 0, 1 }, { 1, 1 }, { "7", 7 }, { 99, 99 }, { 100, 99 }, { 999, 99 }, { -5, 1 } }) do
        H.eq(ns.CleanTextOption("repeatCount", case[1]), case[2], "repeat " .. case[1])
    end
    H.eq(ns.CleanTextOption("repeatCount", "many"), nil, "not a number")
    H.eq(ns.CleanTextOption("repeatCount", 0 / 0), nil, "NaN")
    H.eq(ns.CleanTextOption("size", 1), ns.TEXT_SIZE.min, "a tiny text")
    H.eq(ns.CleanTextOption("size", 500), ns.TEXT_SIZE.max, "a huge text")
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
    local db = ns.CleanSettings(old, ns.SPELLS)
    H.same(db.wrathHelper, ns.DefaultSealHelper(), "the new settings of an older install")
    db.wrathHelper = nil
    -- 2.2.0's table held that version's big, green, pulsing defaults
    local tried = ns.CleanSettings({ sealHelper = { preCast = true, cast = { size = 39, effect = "pulse" } } }, ns.SPELLS)
    H.eq(tried.sealHelper, nil, "2.2.0's looks are gone")
    H.same(tried.wrathHelper, ns.DefaultSealHelper(), "and do not come back as saved ones")
    H.same(db, { enabled = true, width = 240, height = 18, showIcon = false, unsealedWrath = false, x = 3, y = 4,
        spells = { summonHawk = { enabled = false, color = { r = 0, g = 0, b = 1 } },
            paladinSeals = { enabled = false, color = { r = 1, g = 0, b = 0 } } } }, "everything else as it was")

    local mine = ns.DefaultSealHelper()
    mine.preCast, mine.keepStacks, mine.showIcon = true, false, false
    mine.swing = { font = "Fonts\\MORPHEUS.TTF", size = 20, color = { r = 0.1, g = 0.2, b = 0.3 }, effect = "shake",
        repeatMode = "custom", repeatCount = 12, speed = "verySlow" }
    local copy = ns.DefaultSealHelper()
    copy.preCast, copy.keepStacks, copy.showIcon = true, false, false
    copy.swing = { font = "Fonts\\MORPHEUS.TTF", size = 20, color = { r = 0.1, g = 0.2, b = 0.3 }, effect = "shake",
        repeatMode = "custom", repeatCount = 12, speed = "verySlow" }
    H.same(ns.CleanSealHelper(mine), copy, "chosen settings stay")
    mine.keepStacks = nil
    H.eq(ns.CleanSealHelper(mine).keepStacks, true, "2.3's settings get Keep showing stacks, on")

    local broken = ns.CleanSealHelper({ preCast = "yes", keepStacks = 0, showIcon = 1, cast = 5,
        last = { font = 7, size = "big", color = { r = 1 }, effect = "spin", repeatCount = 0, speed = "fast" } })
    H.eq(broken.preCast, false, "preCast")
    H.eq(broken.keepStacks, true, "keepStacks")
    H.eq(broken.showIcon, true, "showIcon")
    H.same(broken.cast, ns.DefaultSealHelper().cast, "a broken text")
    H.same(broken.swing, ns.DefaultSealHelper().swing, "a missing text")
    local last = ns.DefaultSealHelper().last
    last.repeatCount, last.speed = 1, "fast"
    H.same(broken.last, last, "what is valid of a text stays")
end)

H.test("Switch seals at: 1, 2 or 3 stay, saved settings without it or with anything else get 3 (FRV-856)", function()
    local ns = Load()
    for value = 1, 3 do
        H.eq(ns.CleanSealHelper({ switchAt = value }).switchAt, value, "chosen: " .. value)
    end
    for _, value in ipairs({ 0, 4, 1.5, "2", true }) do
        H.eq(ns.CleanSealHelper({ switchAt = value }).switchAt, 3, "broken: " .. tostring(value))
    end
    H.eq(ns.CleanSealHelper({ preCast = true }).switchAt, 3, "2.7's settings")
end)

H.test("the place of its own: none by default, whole and in range, never half of one (FRV-845)", function()
    local ns = Load()
    local helper = ns.CleanSealHelper(nil)
    H.eq(helper.withBar and helper.x == nil and helper.y == nil, true, "it moves with the bar")
    for _, case in ipairs({ { 10.4, -20, 10, -20 }, { 10, nil, nil, nil }, { "far", 5, nil, nil }, { 9999, 5, nil, nil } }) do
        helper = ns.CleanSealHelper({ withBar = false, x = case[1], y = case[2] })
        H.eq(helper.withBar, false, "apart")
        H.eq(helper.x, case[3], "x of " .. tostring(case[1]))
        H.eq(helper.y, case[4], "y of " .. tostring(case[1]))
    end
end)

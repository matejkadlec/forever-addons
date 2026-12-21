local H = require("harness")

-- The Unsealed Wrath helper's texts and their settings without the client (FRV-834): what each step of the cycle reads
-- like and which kind of text it is, the settings' defaults, what a broken or an older saved table becomes, the limits
-- of the numbers and how often an effect plays.

local function Load()
    return (H.LoadAddon("addons/ForeverSpellTimers", { "Spells.lua", "Core.lua", "SealCycle.lua", "SealTexts.lua" }))
end

H.test("the texts: a cast in and out of a fight, the swings left, the last one a kind of its own", function()
    local ns = Load()
    for _, case in ipairs({
        { "start", 0, 3, true, "Cast Seal of X", "cast" },
        { "switch", 3, 1, true, "Cast Seal of X", "cast" },
        { "start", 0, 3, false, "Pre-cast Seal of X", "cast" },
        { "stack", 0, 3, true, "Swing 3 times", "swing" },
        { "stack", 0, 1, true, "Swing 1 time", "last" },
        { "stack", 1, 2, true, "Swing 2 more times", "swing" },
        { "stack", 2, 1, true, "Swing 1 more time", "last" },
        { "release", 3, 1, true, "Swing 1 time", "last" }
    }) do
        local step = { action = case[1], stacks = case[2], swings = case[3] }
        local text, kind = ns.DescribeSealStep(step, "Seal of X", case[4])
        H.eq(text, case[5], case[1] .. " with " .. case[2])
        H.eq(kind, case[6], "the kind of " .. text)
    end
end)

H.test("the defaults: one font and size, a green pulsing cast, a white swing, a yellow last swing", function()
    local ns = Load()
    local helper = ns.DefaultSealHelper()
    H.eq(helper.preCast, false, "nothing out of a fight")
    local rest = { font = ns.DEFAULT_FONT, size = 39, repeatMode = "loop", repeatCount = 3, speed = "medium" }
    for kind, own in pairs({ cast = { "Green", "pulse" }, swing = { "White", "none" }, last = { "Yellow", "none" } }) do
        local color
        for _, preset in ipairs(ns.TEXT_COLORS) do
            if preset.name == own[1] then color = { r = preset.r, g = preset.g, b = preset.b } end
        end
        rest.color, rest.effect = color, own[2]
        H.same(helper[kind], rest, kind)
    end
    helper.cast.color.r = 0.5
    H.eq(ns.DefaultSealHelper().cast.color.r ~= 0.5, true, "the presets are copied, not shared")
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
    H.same(db.sealHelper, ns.DefaultSealHelper(), "the new settings of an older install")
    db.sealHelper = nil
    H.same(db, { enabled = true, width = 240, height = 18, showIcon = false, unsealedWrath = false, x = 3, y = 4,
        spells = { summonHawk = { enabled = false, color = { r = 0, g = 0, b = 1 } },
            paladinSeals = { enabled = false, color = { r = 1, g = 0, b = 0 } } } }, "everything else as it was")

    local mine = ns.DefaultSealHelper()
    mine.preCast = true
    mine.swing = { font = "Fonts\\MORPHEUS.TTF", size = 20, color = { r = 0.1, g = 0.2, b = 0.3 }, effect = "shake",
        repeatMode = "custom", repeatCount = 12, speed = "verySlow" }
    local copy = ns.DefaultSealHelper()
    copy.preCast = true
    copy.swing = { font = "Fonts\\MORPHEUS.TTF", size = 20, color = { r = 0.1, g = 0.2, b = 0.3 }, effect = "shake",
        repeatMode = "custom", repeatCount = 12, speed = "verySlow" }
    H.same(ns.CleanSealHelper(mine), copy, "chosen settings stay")

    local broken = ns.CleanSealHelper({ preCast = "yes", cast = 5,
        last = { font = 7, size = "big", color = { r = 1 }, effect = "spin", repeatCount = 0, speed = "fast" } })
    H.eq(broken.preCast, false, "preCast")
    H.same(broken.cast, ns.DefaultSealHelper().cast, "a broken text")
    H.same(broken.swing, ns.DefaultSealHelper().swing, "a missing text")
    local last = ns.DefaultSealHelper().last
    last.repeatCount, last.speed = 1, "fast"
    H.same(broken.last, last, "what is valid of a text stays")
end)

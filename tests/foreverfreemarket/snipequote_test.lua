-- ForeverFreeMarket scan/SniperQuote.lua: how many of the units asked are there, from the server's quote, and the note of it
-- (FRV-614).
-- Rules:
--   * the server takes a unit above your price only when the ones at or under it ran out, so the quote's total and the rows
--     the last answer showed say how many units at your price are left: exactly when one number fits, else the fewest are
--     sure and the others possible; when none fits nothing is sure and half of the units asked are possible
--   * the real quotes are from the maintainer's log of 2026-12-09 (FRV-610): a purchase right after three of them got
--     exactly the units the sum names
--   * the note follows later answers: more units shown are new ones, fewer take the absent ones off first, then the
--     possible ones; units bought come off what it shows; it runs out 20 s after its quote, later each time it is proven
--     again (the flow with the sniper: sniper_test.lua)
--   * an item whose picks have several prices has a note for each (FRV-927): one says nothing of another price; units bought
--     come off the notes of their price and of the higher ones, which show them too

local H = require("harness")

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "scan/SniperQuote.lua" })
    env.clock = 1795100000
    return FM, env
end

H.test("snipe quote: the units there, from the maintainer's refused quotes (FRV-614)", function()
    local FM = Load()
    local function There(qty, total, below, above)
        return { FM.SnipeUnitsThere(qty, total, below, above) }
    end
    local above = { { 162, 106 }, { 164, 11 }, { 170, 68 }, { 172, 1040 } }
    H.same(There(83, 13433, { { 161, 83 } }, { { 162, 106 } }), { 13, 0 }, "13 of 83")
    H.same(There(96, 15521, { { 155, 2 }, { 161, 94 } }, { { 162, 106 }, { 164, 11 }, { 170, 68 } }), { 19, 12 }, "19 of 96, 12 more possible")
    H.same(There(75, 12149, { { 161, 75 } }, above), { 1, 0 }, "1 of 75")
    H.same(There(20, 3222, { { 161, 20 } }, above), { 18, 0 }, "18 of 20")
    H.same(There(24, 2988, { { 87, 12 }, { 88, 12 } }, { { 161, 33 }, { 162, 106 }, { 164, 11 } }), { 12, 0 }, "12 of 24")
    H.same(There(24, 3888, { { 87, 18 }, { 160, 6 } }, { { 162, 101 } }), { 0, 0 }, "none of 24")
end)

H.test("snipe quote: several numbers fit an ask over several prices: the fewest are sure (FRV-614)", function()
    local FM = Load()
    local below = { { 1240, 15 }, { 1243, 78 }, { 1260, 100 } }
    H.same({ FM.SnipeUnitsThere(160, 202650, below, { { 1290, 60 } }) }, { 100, 15 }, "100 sure, 15 more possible")
    H.same({ FM.SnipeUnitsThere(33, 33 * 162, { { 160, 13 }, { 161, 20 } }, { { 162, 106 } }) }, { 0, 0 }, "all from above: none")
end)

H.test("snipe quote: no number fits: nothing sure, half of the units possible (FRV-614)", function()
    local FM = Load()
    H.same({ FM.SnipeUnitsThere(40, 16000, { { 101, 40 } }, {}) }, { 0, 20 }, "nothing above shown")
    H.same({ FM.SnipeUnitsThere(5, 5000, { { 90, 5 } }, { { 120, 50 } }) }, { 0, 2 }, "dearer than everything shown")
    H.same({ FM.SnipeUnitsThere(1, 500, { { 90, 1 } }, { { 120, 50 } }) }, { 0, 0 }, "one unit: none")
    H.same({ FM.SnipeUnitsThere(10, 903, { { 90, 10 } }, { { 120, 50 } }) }, { 0, 5 }, "between two numbers")
end)

H.test("snipe quote: whatever the server still has of the rows shown, the truth is never under the sure units or over all (FRV-614)", function()
    local FM = Load()
    math.randomseed(614)
    for round = 1, 3000 do
        local below, above, unit = {}, {}, math.random(5, 200)
        for _ = 1, math.random(1, 4) do
            below[#below + 1] = { unit, math.random(1, 12) }
            unit = unit + math.random(1, 9)
        end
        for _ = 1, 3 do
            above[#above + 1] = { unit, math.random(10, 20) }
            unit = unit + math.random(1, 30)
        end
        local shown = 0
        for _, row in ipairs(below) do shown = shown + row[2] end
        local qty = math.random(1, shown)
        -- the server lost units of the rows at your price: it fills the purchase with the cheapest ones it still has
        local there, total, asked = 0, 0, qty
        for _, row in ipairs(below) do
            local n = math.min(math.random(0, row[2]), asked)
            there, total, asked = there + n, total + n * row[1], asked - n
        end
        local dearer = asked > 0
        for _, row in ipairs(above) do
            local n = math.min(row[2], asked)
            total, asked = total + n * row[1], asked - n
        end
        if dearer and asked == 0 then
            local sure, maybe = FM.SnipeUnitsThere(qty, total, below, above)
            if there < sure or there > sure + maybe then
                error(("round %d: %d of %d there, said %d sure and %d possible"):format(round, there, qty, sure, maybe))
            end
        end
    end
end)

H.test("snipe quote: the note follows later answers and purchases, and runs out (FRV-614)", function()
    local FM, env = Load()
    local function Units(shown) return { FM.SnipeNoteUnits("1", shown) } end
    H.same(Units(50), {}, "no note: nil")
    H.eq(FM.SnipeNoteLives("1"), false, "none")
    FM.SnipeNoteQuote("1", 160, 100, 15)
    H.same(Units(160), { 100, false }, "the sure ones")
    H.same(Units(180), { 120, false }, "20 more shown: 20 more there")
    H.same(Units(140), { 120, false }, "40 fewer: of the 45 absent ones")
    H.same(Units(130), { 120, false }, "10 fewer: the last 5 absent ones, then possible ones")
    H.same(Units(120), { 120, false }, "then the other possible ones")
    -- bought: the sure ones, then the possible ones
    FM.SnipeNoteQuote("1", 160, 100, 15)
    FM.SnipeNoteBought("1", 100, nil)
    H.same(Units(60), { 15, true }, "the possible ones")
    FM.SnipeNoteBought("1", 15, true)
    H.same(Units(45), { 0, false }, "only absent ones left")
    H.same(Units(0), { 0, false }, "nothing shown")
    H.same(Units(7), { 7, false }, "new ones")
    H.eq(FM.SnipeNoteLives("1"), true, "still there")
    env.clock = env.clock + 20
    H.same(Units(45), {}, "20 s after its quote: gone")
    FM.SnipeNoteQuote("1", 10, 0, 0)
    FM.SnipeNoteQuote("2", 10, 4, 0)
    FM.SnipeNoteForget("1")
    H.same({ FM.SnipeNoteLives("1"), FM.SnipeNoteLives("2") }, { false, true }, "one item's note forgotten")
    FM.SnipeNoteForget()
    H.eq(FM.SnipeNoteLives("2"), false, "every note")
end)

H.test("snipe quote: a note per price of an item (FRV-927)", function()
    local FM, env = Load()
    local function Units(shown, price) return { FM.SnipeNoteUnits("1", shown, price) } end
    FM.SnipeNoteQuote("1", 3, 0, 0, 4400)
    H.same(Units(3, 4400), { 0, false }, "none of the 3 up to 44s is there")
    H.same(Units(11, 6000), {}, "nothing known of the 11 up to 60s")
    env.clock = env.clock + 5
    FM.SnipeNoteQuote("1", 11, 8, 0, 6000)
    H.same({ Units(3, 4400), Units(11, 6000) }, { { 0, false }, { 8, false } }, "each its own")
    -- 2 bought at up to 60s: not among those up to 44s
    FM.SnipeNoteBought("1", 2, nil, 6000)
    H.same({ Units(5, 4400), Units(9, 6000) }, { { 2, false }, { 6, false } }, "off the higher one; 2 new ones up to 44s")
    -- 2 bought at up to 44s: both show them
    FM.SnipeNoteBought("1", 2, nil, 4400)
    H.same({ Units(3, 4400), Units(7, 6000) }, { { 0, false }, { 4, false } }, "off both")
    env.clock = env.clock + 15
    H.same(Units(3, 4400), {}, "20 s after its quote: gone")
    H.eq(FM.SnipeNoteLives("1"), true, "the other one lasts")
    env.clock = env.clock + 5
    H.eq(FM.SnipeNoteLives("1"), false, "until its own end")
end)

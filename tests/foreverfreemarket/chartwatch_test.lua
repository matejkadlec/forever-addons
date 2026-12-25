-- ForeverFreeMarket ui/Chart.lua and ui/PriceGraph.lua: the price watch's levels on the item history's chart (FRV-148).
-- Rules:
--   * the watch's levels are lines of their own ("Watch: drops to 80s", "Watch: rises to 1g 08s"; for Changes by two
--     faint ones at its reference price plus and minus its step, only on the side its direction watches); a paused
--     watch's lines are grey
--   * a level never stretches the chart's scale: inside the range of the drawn prices it is a line at its height, outside
--     it its label sits at the chart's top or bottom edge with a chevron, and the price line keeps the height it has
--     without the watch; the other lines (break-even, usual price) still widen the scale as before
--   * an item without a watch has no watch line
-- How the lines and the chevrons look is the in-game test's job.

local H = require("harness")

local G, S = 10000, 100 -- copper in a gold and a silver

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "ui/Chart.lua" })
    env.GetCursorPosition = function() return 0, 0 end
    return FM, env
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local PRICES = { 95 * S, 95 * S, 1 * G, 95 * S, 1 * G + 20 * S } -- 95s to 1g 20s

H.test("chart watch: a level far from the prices does not change the scale", function()
    local FM = Load()
    local lo, hi = FM.ChartRange({ values = PRICES, minSpan = 10 })
    local wlo, whi = FM.ChartRange({ values = PRICES, minSpan = 10, refs = { { value = 10 * S, edge = true },
        { value = 50 * G, edge = true } } })
    H.same({ wlo, whi }, { lo, hi }, "the same range with two levels far out")
    local blo = FM.ChartRange({ values = PRICES, minSpan = 10, ref = { value = 10 * S } })
    H.eq(blo < lo, true, "a break-even line far under still widens it, as before")
end)

H.test("chart watch: a level inside the range is a line at its height, outside it a label at the edge", function()
    local FM, env = Load()
    local lo, hi = FM.ChartRange({ values = PRICES, minSpan = 10 })
    H.eq(FM.ChartEdge(1 * G, lo, hi), nil, "1g: inside")
    H.eq(FM.ChartEdge(10 * S, lo, hi), "bottom", "10s: under the range")
    H.eq(FM.ChartEdge(5 * G, lo, hi), "top", "5g: above it")
    local chart = FM.CreateChart(env.UIParent, { w = 600, h = 300, left = 84, right = 18, top = 10, bottom = 26, axisY = 18 })
    chart:Draw({ values = PRICES, minSpan = 10, refs = {
        { value = 1 * G + 8 * S, text = "Watch: rises to 1g 08s", edge = true, dotted = true, below = true, side = "right" },
        { value = 10 * S, text = "Watch: drops to 10s", edge = true, dotted = true, below = true, side = "right" },
    } })
    H.same({ chart.lo, chart.hi }, { lo, hi }, "the price line keeps its scale")
    H.eq(#chart.edgeRefs, 1, "one level at an edge")
    H.same({ chart.edgeRefs[1].text, chart.edgeRefs[1].edge }, { "Watch: drops to 10s", "bottom" }, "Drops to at the bottom edge")
    local labels = {}
    for i = 1, chart.labels.used do labels[Plain(chart.labels[i]:GetText())] = true end
    H.same({ labels["Watch: rises to 1g 08s"], labels["Watch: drops to 10s"] }, { true, true }, "both labels drawn")
    H.eq(chart.dashes.used > 0, true, "the line inside the range is drawn")
end)

H.test("chart watch: the item history's lines of a watch, grey while paused, none without one", function()
    local FM = Load()
    local chunk = assert(loadfile("addons/ForeverFreeMarket/ui/PriceGraph.lua"))
    setfenv(chunk, getfenv(FM.ChartRange))
    chunk("ForeverFreeMarket", FM)
    local watches = {}
    FM.WatchOf = function(key) return watches[key] end
    local function Texts(key)
        local out = {}
        for i, ref in ipairs(FM.PriceGraphWatchRefs(key)) do out[i] = Plain(ref.text) end
        return out
    end
    H.same(Texts("2318"), {}, "no watch: no line")
    watches["2318"] = { d = 80 * S, u = 1 * G + 8 * S }
    H.same(Texts("2318"), { "Watch: drops to 80s", "Watch: rises to 1g 8s" }, "Drops to and Rises to")
    local refs = FM.PriceGraphWatchRefs("2318")
    H.same({ refs[1].edge, refs[1].dotted, refs[1].color[1], refs[1].color[2] }, { true, true, 1, 0.45 }, "dotted edge lines in pink")
    watches["2318"] = { c = 10, ref = 1 * G }
    H.same(Texts("2318"), { "Watch: +10% 1g 10s", "Watch: -10% 90s" }, "Changes by: both sides of its reference price")
    watches["2318"] = { c = 10, cd = "up", cm = 25 * S, ref = 1 * G }
    H.same(Texts("2318"), { "Watch: +10% 1g 25s" }, "up only, at least 25s")
    watches["2318"] = { d = 80 * S, p = true }
    refs = FM.PriceGraphWatchRefs("2318")
    H.same({ Plain(refs[1].text), refs[1].color[1], refs[1].color[2] }, { "Watch (paused): drops to 80s", 0.62, 0.62 }, "paused: grey")
    watches["2318"] = { c = 10 } -- not checked yet: no reference price
    H.same(Texts("2318"), {}, "Changes by without a reference price: no line")
end)

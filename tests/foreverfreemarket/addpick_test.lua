-- ForeverFreeMarket trade/AddPick.lua, trade/picks/, trade/calc/, scan/sniper/, ui/table/*.lua: the row menu's
-- "Add item to Picks..." (FRV-381), "Snipe materials..." (FRV-382) and its groups (FRV-383).
-- Rules (the maintainer's, 2026-12-07):
--   * the dialog's Amount starts at what Picks would plan for the item as a pick, at least 1; each AH material's max
--     price is prefilled with the price Picks would buy it up to for that amount (its ladder for that many units, the
--     "up to" of its plan steps), not capped by a profit minimum; vendor and held materials are read only; a material
--     crafted on the way is shown with its own materials
--   * Confirm adds a set pick (light blue, red when it does not fit the budget) whose steps carry the max prices; it
--     stays in whatever the filters say, the other picks are planned again within the budget. A Learn row's pick learns
--     the recipe first, a Flip row's "material" is the item itself
--   * Snipe materials: per AH material the units still missing (what you hold in bags, bank and mail counts), at the
--     same max price; Confirm greyed when the need is over the sniper's budget left today or nothing is left to buy; a
--     material sold per auction is listed, never sent
--   * a recipe out of reach (skill, character level, reputation; FRV-1305): what you ask for goes by your number alone, the
--     plan itself never picks one; its steps are the materials, the recipe with what it needs, the crafts
--   * the menu in groups with dividers; a group with no entry leaves no divider behind; Track <NPC> without "(learn)",
--     the NPC's name light blue, its tooltip whether it teaches the recipe or sells the item
-- What the dialogs look like is the in-game test's job.

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/picks/", "trade/AddPick.lua", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local G = 10000 -- copper in 1g
local S = 100 -- copper in 1s

-- Four records, 6 hours apart, each with so many units bought in its interval (as setpicks_test.lua)
local function Records(perInterval)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3] = B(10000), B(50)
        f[9] = B(360)
        f[10], f[11] = B(perInterval), B(3)
        f[22] = B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- A learned craft of parts (default: one 900 from the AH at 10g), sold at sell
local function Craft(key, sell, parts)
    parts = parts or { { key = "900", n = 1, unit = 10 * G, src = "ah" } }
    local cost = 0
    for _, p in ipairs(parts) do cost = cost + p.n * p.unit end
    return { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking" },
        learned = true, sell = sell, usual = sell, cost = cost, profit = sell * 0.95 - cost, qty = 50, own = 0,
        sold12 = 200, parts = parts }
end

-- The ladders of the latest scan: 900 at 10g (5), 12g (5) and 15g (1000); 911 at 1g; the products at 16g; nil: none
local LADDERS = {
    ["900"] = { { 10 * G, 5 }, { 12 * G, 5 }, { 15 * G, 1000 } },
    ["911"] = { { 1 * G, 1000 } },
}
local function View()
    return { Get = function(key)
        local ladder = LADDERS[key]
        if ladder then
            local qty = 0
            for _, level in ipairs(ladder) do qty = qty + level[2] end
            return { ladder = ladder, qty = qty, own = 0 }
        end
        if key == "910" or key == "905" or key == "901" then return nil end
        return { ladder = { { 16 * G, 50 } }, qty = 50, own = 0 }
    end }
end

-- Budget 70g (set by hand, your gold 100g), Picks 3; owned[key] = the units in your bags and bank, mail[key] in your mail
local function Setup(owned, mail)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    H.ListsAtRow(FM) -- (how a plan is made, not the price rule: FRV-1022)
    H.AutoRefresh(FM, true) -- Auto-refresh on: an edit plans the others again (off: heldplan_test.lua)
    FM.GetSettings().tablePicksDynamic = false
    FM.GetSettings().tablePicksFormula = "ppg"
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 100 * G end
    owned, mail = owned or {}, mail or {}
    FM.Owned = function(key) local n = owned[key] or 0 return n, n, n, n end
    FM.InMail = function(key) local n = mail[key] or 0 return n, n end
    FM.VendorUnit = function(key) if key == "905" then return 50, { where = "Drac Roughcut, Duskwood" } end return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    local r = FM.R()
    for _, key in ipairs({ "201", "202", "203", "204", "205" }) do r.items[key] = { d = Records(27) } end
    local s = FM.GetSettings()
    s.tableInvestManual, s.tableInvestPctOn, s.tableInvestAmount, s.tableInvestPicks = true, false, 70 * G, 3
    s.snipeVendor = false -- (the vendor items' own test: vendorsnipe_test.lua, FRV-1319)
    return FM, env
end

-- A new plan of the rows, shown in the table (as setpicks_test.lua)
local function NewPlan(FM, env, out)
    local ctx = { view = View(), sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES, set = FM.KeptSetPicks() }
    local done = false
    FM.ComputePicks(out, ctx, function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "the pass finished")
    FM.DropFailedSetPicks(out)
    FM.trade = out
    out.t, out.pickAt, out.pickT = env.clock, env.clock, env.clock
    FM.R().last = { t = env.clock, fp = {} }
    FM.sources = ctx.sources
    if not FM.replanWrapped then
        local replan = FM.ReplanPicks
        FM.ReplanPicks = function(edited, view, extra, place) return replan(edited, view or View(), extra, place) end
        local picksNow = FM.PicksNow
        FM.PicksNow = function(trade, view) return picksNow(trade, view or View()) end
        FM.replanWrapped = true
    end
    return out
end

local function Rows(extra)
    local crafts = { Craft("201", 16 * G), Craft("202", 155000), Craft("203", 15 * G) }
    for _, row in ipairs(extra or {}) do crafts[#crafts + 1] = row end
    return { crafts = crafts }
end

local function Preview(FM, key, from, n, prices)
    return FM.PickPreview(key, from, n, prices, View())
end

local function LineOf(lines, key)
    for _, l in ipairs(lines) do
        if l.key == key then return l end
    end
    return nil
end

local function PickOf(out, key)
    for _, p in ipairs(out.picks) do
        if p.key == key then return p end
    end
    return nil
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function Has(text, part)
    return type(text) == "string" and text:find(part, 1, true) ~= nil
end

H.test("add pick: the max price is the plan's \"up to\" for the amount, its ladder for that many units", function()
    local FM, env = Setup()
    NewPlan(FM, env, Rows())
    local preview = Preview(FM, "203", "craft", 3)
    local line = LineOf(FM.AddPickLines(preview), "900")
    H.same({ preview.n, line.ah, line.top }, { 3, 3, 10 * G }, "3: the 10g level holds them")
    line = LineOf(FM.AddPickLines(Preview(FM, "203", "craft", 7)), "900")
    H.same({ line.ah, line.top }, { 7, 12 * G }, "7: five at 10g, two at 12g: up to 12g")
    line = LineOf(FM.AddPickLines(Preview(FM, "203", "craft", 12)), "900")
    H.same({ line.ah, line.top }, { 12, 15 * G }, "12: up to 15g, though a unit at 15g makes less than it costs")
    local sum = FM.AddPickSummary(Preview(FM, "203", "craft", 12).pick)
    H.eq(sum.bad, false, "on the whole still a profit: " .. tostring(sum.unit))
end)

H.test("add pick: the live line: gold needed, profit per item and in %, red at 0 or less", function()
    local FM, env = Setup()
    NewPlan(FM, env, Rows({ Craft("204", 10 * G) }))
    local sum = FM.AddPickSummary(Preview(FM, "203", "craft", 3).pick)
    H.same({ sum.gold, sum.made, sum.bad }, { 30 * G, 3, false }, "three at 10g: 30g")
    H.eq(math.abs(sum.unit - (15 * G * 0.95 - 10 * G)) < 1, true, "per item: 15g less the cut, less 10g: " .. tostring(sum.unit))
    H.eq(math.abs(sum.pct - sum.unit / (10 * G) * 100) < 0.01, true, "in % of its cost: " .. tostring(sum.pct))
    -- 204 sells at 10g for 10g of material: a loss, red, and still a preview (no profit minimum)
    sum = FM.AddPickSummary(Preview(FM, "204", "craft", 3).pick)
    H.eq(sum.bad, true, "red: " .. tostring(sum.unit))
end)

H.test("add pick: the Amount starts at the plan's own number, at least 1", function()
    local FM, env = Setup()
    NewPlan(FM, env, Rows())
    local preview = Preview(FM, "201", "craft", nil)
    H.eq(preview.own ~= nil and preview.own >= 1, true, "the plan gives X a number of its own: " .. tostring(preview.own))
    H.eq(preview.n, preview.own, "the Amount starts there")
    -- an item the plan picks none of on its own (a loss at 16g for 10g of material is none: 9g a craft) still gets 1
    local loser = Craft("204", 10 * G)
    NewPlan(FM, env, Rows({ loser }))
    preview = Preview(FM, "204", "craft", nil)
    H.same({ preview.own, preview.n }, { nil, 1 }, "none of its own: 1")
end)

H.test("add pick: held, vendor and crafted materials are read only, a crafted one with its own materials", function()
    -- 205: one 900 (AH), one 901 (you hold 20), two 905 (vendor, 50c), one 910 crafted of two 911 (AH, 1g)
    local FM, env = Setup({ ["901"] = 20 })
    local parts = {
        { key = "900", n = 1, unit = 10 * G, src = "ah" },
        { key = "901", n = 1, unit = 1 * G, src = "ah" },
        { key = "905", n = 2, unit = 50, src = "vendor" },
        { key = "910", n = 1, unit = 2 * G, src = "craft", makes = 1, parts = { { key = "911", n = 2, unit = 1 * G, src = "ah" } } },
    }
    NewPlan(FM, env, Rows({ Craft("205", 40 * G, parts) }))
    local lines = FM.AddPickLines(Preview(FM, "205", "craft", 3))
    local keys = {}
    for i, l in ipairs(lines) do keys[i] = l.key .. ":" .. l.depth end
    H.eq(table.concat(keys, " "), "900:0 901:0 905:0 910:0 911:1", "the recipe's order, 911 under the crafted 910")
    local held, vendor, crafted, sub = LineOf(lines, "901"), LineOf(lines, "905"), LineOf(lines, "910"), LineOf(lines, "911")
    H.same({ held.ah, held.held, held.own }, { 0, 3, 20 }, "901: three of your 20, nothing bought")
    H.same({ vendor.ah, vendor.vendor, vendor.vendorUnit }, { 0, 6, 50 }, "905: six at the vendor, 50c")
    H.same({ crafted.ah, crafted.craft }, { 0, 3 }, "910: three crafted")
    H.same({ sub.ah, sub.top }, { 6, 1 * G }, "911: six bought up to 1g")
end)

H.test("add pick: your max price buys no dearer unit, the rest counts at it and the step says up to it", function()
    local FM, env = Setup()
    NewPlan(FM, env, Rows())
    -- 7 with 11g: five at 10g, two not listed at or under 11g counted at 11g
    local preview = Preview(FM, "203", "craft", 7, { ["900"] = 11 * G })
    local line = LineOf(FM.AddPickLines(preview), "900")
    H.same({ line.ah, line.top, line.short }, { 7, 11 * G, 2 }, "seven up to 11g, two of them not listed at it now")
    H.eq(preview.pick.invest, 5 * 10 * G + 2 * 11 * G, "their gold: 5 x 10g + 2 x 11g")
    H.same({ preview.pick.buys[1].key, preview.pick.buys[1].ah, preview.pick.buys[1].top }, { "900", 7, 11 * G },
        "the sniper's purchase: seven up to 11g")
    -- a max price over the plan's: still the cheapest units, the step says your price
    preview = Preview(FM, "203", "craft", 3, { ["900"] = 14 * G })
    H.same({ preview.pick.invest, preview.pick.buys[1].top }, { 3 * 10 * G, 14 * G }, "three at 10g, up to your 14g")
end)

H.test("add pick: Confirm adds a set pick first, in light blue with its max prices; the others are planned again", function()
    local FM, env = Setup()
    local out = NewPlan(FM, env, Rows())
    H.eq(PickOf(out, "203") ~= nil, true, "203 is a pick")
    H.same({ FM.AddSetPick("203", "craft", 2, { ["900"] = 10 * G }, 0) }, { true }, "added")
    env.FlushTimers()
    local e = FM.SetPickEntry("203")
    H.same({ e.n, e.from, e.added, e.prices["900"] }, { 2, "craft", true, 10 * G }, "saved with your number and price")
    H.eq(out.picks[1].key, "203", "it takes the first place")
    H.same({ FM.AmountShown(out.picks[1]) }, { 2, "set" }, "light blue")
    local buy = out.picks[1].steps[out.picks[1].buyStep]
    H.eq(Has(Plain(buy), "buy 2 item:900 up to 10g 00s"), true, "the step carries the max price: " .. tostring(buy))
    H.eq(out.pickNeed <= 70 * G, true, "the plan stays within the 70g")
    -- 9 at 10g a craft: 90g, over the 70g budget
    FM.AddSetPick("203", "craft", 9, { ["900"] = 15 * G }, 0)
    env.FlushTimers()
    local pick = PickOf(out, "203")
    H.same({ FM.AmountShown(pick) }, { 9, "over" }, "over the budget: red")
end)

H.test("add pick: an item removed from the plan comes back when you add it (review round 1 of PR 155)", function()
    local FM, env = Setup()
    local out = NewPlan(FM, env, Rows())
    local key = out.picks[1].key
    FM.SetPickAmount(key, 2)
    env.FlushTimers()
    H.same({ FM.RemoveSetPick(key) }, { true }, "removed")
    env.FlushTimers()
    H.eq(PickOf(out, key), nil, "out of the plan")
    H.same({ FM.AddSetPick(key, "craft", 2, nil, 0) }, { true }, "added again")
    env.FlushTimers()
    H.eq(out.picks[1].key, key, "back in the plan, first")
    H.eq(out.pickRemoved and out.pickRemoved[key], nil, "no longer removed")
end)

-- FRV-622 (review round 1 of PR 231): the character chosen has the recipe still to learn, Bankalt knows it: the pick
-- added is Bankalt's craft, as when the chosen one has no recipe of it at all
H.test("add pick: another character's craft is added while the chosen one has its recipe unlearned", function()
    for _, later in ipairs({ false, true }) do
        local FM, env = Setup()
        local mine, theirs = Craft("204", 16 * G), Craft("204", 16 * G)
        mine.learned, mine.craft.later = false, later or nil
        mine.craft.learn = { { kind = "trainer", req = 300, price = 100, where = "Bob, Town" } }
        theirs.craft.other, theirs.craft.char, theirs.craft.charName = true, "Bankalt", "Bankalt"
        mine.variants = { mine, theirs }
        theirs.variants = mine.variants
        local out = NewPlan(FM, env, Rows({ theirs }))
        H.eq(FM.TableChar(), FM.PlayerName(), "the logged-in character is chosen")
        local preview = Preview(FM, "204", "craft", 2)
        H.same({ preview and preview.kind, preview and preview.pick.char }, { "craft", "Bankalt" }, "the dialog has it")
        H.same({ FM.AddSetPick("204", "craft", 2, nil, 0) }, { true }, "added")
        env.FlushTimers()
        local pick = PickOf(out, "204")
        H.same({ pick and pick.char, pick and pick.made }, { "Bankalt", 2 }, "Bankalt's craft in the plan")
        -- a new plan keeps the number
        pick = PickOf(NewPlan(FM, env, Rows({ theirs })), "204")
        H.same({ pick and pick.char, pick and pick.made }, { "Bankalt", 2 }, "kept by the next plan")
    end
end)

H.test("add pick: a number typed in its Amount keeps its max prices and Edit pick (review round 1 of PR 155)", function()
    local FM, env = Setup()
    local out = NewPlan(FM, env, Rows())
    FM.AddSetPick("203", "craft", 2, { ["900"] = 11 * G }, 0)
    env.FlushTimers()
    H.same({ FM.SetPickAmount("203", 7) }, { true }, "typed 7")
    env.FlushTimers()
    local e = FM.SetPickEntry("203")
    H.same({ e.n, e.added, e.prices and e.prices["900"] }, { 7, true, 11 * G }, "still yours with its 11g")
    local pick = PickOf(out, "203")
    H.same({ pick.buys[1].ah, pick.buys[1].top }, { 7, 11 * G }, "seven up to 11g, not the plan's 12g")
end)

H.test("add pick: a pick added takes the first place also beside a number set on the plan's first pick", function()
    local FM, env = Setup()
    local out = NewPlan(FM, env, Rows())
    local first = out.picks[1].key
    local other = first == "203" and "202" or "203"
    FM.SetPickAmount(first, 1)
    env.FlushTimers()
    H.eq(FM.SetPickEntry(first).pos, 1, "a number set on the first pick: place 1")
    FM.AddSetPick(other, "craft", 1, nil, 0)
    env.FlushTimers()
    H.same({ out.picks[1].key, out.picks[2].key }, { other, first }, "the added pick first, then the other")
end)

H.test("add pick: Edit pick... on the older of two added picks makes it first again, its at stays (FRV-386)", function()
    local FM, env = Setup()
    local out = NewPlan(FM, env, Rows())
    local started = env.clock
    FM.AddSetPick("201", "craft", 1, nil, 0)
    env.FlushTimers()
    env.clock = started + 60
    FM.AddSetPick("203", "craft", 1, nil, 0)
    env.FlushTimers()
    H.same({ out.picks[1].key, out.picks[2].key }, { "203", "201" }, "the newer added pick first")
    -- Edit pick... on 201 and Confirm: the newest Confirm first, its purchases still counted from when it was added
    env.clock = started + 120
    H.same({ FM.AddSetPick("201", "craft", 2, nil, 0) }, { true }, "edited")
    env.FlushTimers()
    H.same({ out.picks[1].key, out.picks[2].key }, { "201", "203" }, "the edited pick first")
    local e = FM.SetPickEntry("201")
    H.same({ e.at, e.addedAt }, { started, started + 120 }, "at unchanged, addedAt the edit")
    -- a number typed in its Amount is no Confirm: the order stays
    env.clock = started + 180
    FM.SetPickAmount("203", 2)
    env.FlushTimers()
    H.eq(FM.SetPickEntry("203").addedAt, started + 60, "203 keeps its Confirm's time")
    H.same({ out.picks[1].key, out.picks[2].key }, { "201", "203" }, "201 stays first")
end)

H.test("add pick: an added pick saved before addedAt is ordered by its at (FRV-386)", function()
    local FM, env = Setup()
    NewPlan(FM, env, Rows())
    FM.SaveSetPick("201", { n = 1, from = "craft", added = true, pos = 1, since = env.clock, at = env.clock + 60 })
    FM.SaveSetPick("203", { n = 1, from = "craft", added = true, pos = 1, since = env.clock, at = env.clock, addedAt = env.clock + 30 })
    local list = FM.SetPickList()
    H.same({ list[1].key, list[1].addedAt, list[2].key }, { "201", env.clock + 60, "203" }, "201 by its at, then 203")
end)

H.test("add pick: a recipe to learn is added from Learn and learns first; a learn set pick keeps its number", function()
    local FM, env = Setup()
    local recipe = Craft("205", 16 * G)
    recipe.learned = false
    recipe.craft.skillNow = 150
    recipe.craft.learn = { { kind = "trainer", price = 5 * G, req = 100, where = "Trainer X, Orgrimmar" } }
    local out = NewPlan(FM, env, Rows({ recipe }))
    local preview = Preview(FM, "205", "learn", 2)
    H.eq(preview.kind, "learn", "its candidate learns")
    H.eq(Has(preview.pick.steps[1], "learn at Trainer X"), true, "first step: " .. tostring(preview.pick.steps[1]))
    H.same({ FM.AddSetPick("205", "learn", 2, nil, 0) }, { true }, "added")
    env.FlushTimers()
    local pick = PickOf(out, "205")
    H.same({ pick and pick.kind, pick and pick.amount, pick and pick.amountEdit, pick and pick.amountSet }, { "learn", 2, true, true },
        "a learn pick with your number, editable")
    H.eq(FM.SetPickList()[1].from, "learn", "kept as a learn set pick")
    -- learned since: its craft, the same number
    recipe.learned = true
    NewPlan(FM, env, Rows({ recipe }))
    pick = PickOf(FM.trade, "205")
    H.same({ pick and pick.kind, pick and pick.amountSet }, { "craft", true }, "now a craft, still yours")
end)

-- The flip of hidepick_test.lua: 2 at 40s and 3 at 60s under a usual price of 1g
local FLIP = { key = "105", kind = "under", sell = 9999, usual = 10000, top = 6000, units = 5, support = 55, wall = 10000, qty = 60,
    sold12 = 10, st = { u72 = 10000, buyers = 108, listed72 = 60, swing = 0.2, fresh = true } }
local FLIP_LADDER = { { 4000, 2 }, { 6000, 3 }, { 10000, 55 } }

H.test("add pick: a flip's material is the item itself: your max price buys only what is listed at or under it", function()
    local FM, env = Setup()
    FM.R().items["105"] = { d = Records(27) }
    FM.trade = { flips = { FLIP }, crafts = {}, picks = {} }
    FM.sources = { profs = {} }
    local view = { Get = function(key)
        if key == "105" then return { ladder = FLIP_LADDER, qty = 60, own = 0 } end
        return nil
    end }
    local lines = FM.AddPickLines((FM.PickPreview("105", "flip", 5, nil, view)))
    H.same({ #lines, lines[1].key, lines[1].ah, lines[1].top, lines[1].flip }, { 1, "105", 5, 6000, true }, "five up to 60s")
    lines = FM.AddPickLines((FM.PickPreview("105", "flip", 5, { ["105"] = 5000 }, view)))
    H.same({ lines[1].ah, lines[1].top }, { 2, 5000 }, "with 50s: the two at 40s, up to 50s")
    H.eq(FLIP.st.under, nil, "the row's signals are not changed")
end)

H.test("snipe materials: the missing units count what you hold in bags, bank and mail, at the max price", function()
    -- two 900 a craft; 2 in your bags, 1 in your mail
    local FM, env = Setup({ ["900"] = 2 }, { ["900"] = 1 })
    NewPlan(FM, env, Rows({ Craft("205", 40 * G, { { key = "900", n = 2, unit = 10 * G, src = "ah" } }) }))
    local lines = FM.AddPickLines(Preview(FM, "205", "craft", 3))
    local needs = FM.SnipeNeeds(lines, function(key) return key == "900" and 3 or 0 end)
    H.same({ needs.list[1].need, needs.list[1].have, needs.list[1].missing, needs.list[1].price }, { 6, 3, 3, 10 * G },
        "six needed, three held, three missing up to 10g")
    H.same(needs.buys, { { key = "900", price = 10 * G, units = 3 } }, "the sniper gets three")
    H.eq(needs.gold, 30 * G, "at most 30g")
    -- units on another character are not here: still missing
    needs = FM.SnipeNeeds({ { key = "900", need = 6, held = 5, ah = 1, top = 10 * G } }, function() return 2 end)
    H.eq(needs.list[1].missing, 4, "five of yours, three of them elsewhere: four missing")
    -- a flip's item: every unit it buys, what you hold goes with them
    needs = FM.SnipeNeeds({ { key = "105", need = 5, held = 0, ah = 5, top = 6000, flip = true } }, function() return 9 end)
    H.same(needs.buys, { { key = "105", price = 6000, units = 5 } }, "a flip snipes its five")
    -- sold per auction: listed, never sent
    needs = FM.SnipeNeeds({ { key = "950", need = 2, held = 0, ah = 2, top = 5 * G } }, function() return 0 end,
        function(key) return key == "950" end)
    H.same({ needs.list[1].auction, #needs.buys, needs.auction }, { true, 0, true }, "listed, not sent")
end)

H.test("snipe materials: Confirm is greyed over the sniper's budget left today or with nothing left to buy", function()
    local FM = Setup()
    local needs = FM.SnipeNeeds({ { key = "900", need = 6, held = 0, ah = 6, top = 10 * G } }, function() return 0 end)
    H.same({ FM.SnipeCheck(needs, 60 * G) }, { true }, "60g left: it may go")
    local ok, why = FM.SnipeCheck(needs, 59 * G)
    H.eq(ok, false, "59g left: greyed")
    H.eq(Has(why, "over the sniper's budget left today"), true, tostring(why))
    H.same({ FM.SnipeCheck(needs, nil) }, { true }, "a budget not known: no check")
    ok, why = FM.SnipeCheck(FM.SnipeNeeds({ { key = "900", need = 6, held = 6, ah = 0, top = 10 * G } }, function() return 6 end), 60 * G)
    H.eq(ok, false, "nothing to buy: greyed")
    H.eq(Has(why, "nothing left to buy"), true, tostring(why))
    needs = FM.SnipeNeeds({ { key = "950", need = 2, held = 0, ah = 2, top = 5 * G } }, function() return 0 end, function() return true end)
    ok, why = FM.SnipeCheck(needs, 60 * G)
    H.eq(Has(why, "sold per auction"), true, "only items sold per auction: " .. tostring(why))
end)

H.test("snipe materials: the sniper's budget left today, also before it started", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "scan/SearchQueue.lua", "scan/sniper/" })
    FM.InitializeSavedData()
    H.AutoRefresh(FM, true) -- Auto-refresh on: an edit plans the others again (off: heldplan_test.lua)
    env.clock = 1795100000
    env.money = 100 * G
    env.GetMoney = function() return env.money end
    H.eq(FM.SnipeBudgetInfo(), nil, "no budget yet today")
    H.eq(FM.SnipeBudgetLeft(), 50 * G, "the cap it would start with: 50% of 100g")
    FM.GetSettings().snipeManual, FM.GetSettings().snipeManualAmount = true, 30 * G
    H.eq(FM.SnipeBudgetLeft(), 30 * G, "the manual amount")
end)

-- FRV-712: what "Add item to sniper" takes for an item's craft is the row the row menu's Snipe materials... uses
H.test("snipe materials: an item's craft for a click anywhere is its Craft or Learn row's, its recipe's before the rows are there", function()
    local FM = Setup()
    local known, unlearned = Craft("201", 16 * G), Craft("202", 16 * G)
    unlearned.learned, unlearned.craft.learned = false, false
    known.p1g, unlearned.p1g = 500, 400
    FM.trade = { crafts = { known }, learn = { unlearned }, flips = { { key = "201", p1g = 9000 }, { key = "203", p1g = 100 } } }
    local T = FM.TableUI
    for _, case in ipairs({ { known, "craft", "latest" }, { unlearned, "learn", "learn" } }) do
        local row = case[1]
        local from, craft = FM.TableCraftUse(row.key)
        H.same({ from, craft == row.craft }, { case[2], true }, row.key)
        H.eq(from, FM.AddPickFrom(T.TAB_BY_ID[case[3]], row), "as its row's menu")
    end
    H.eq(T.RowSource({ key = "202" }, T.TAB_BY_ID.database).id, "learn", "and as the Items row's source")
    H.eq((FM.TableCraftUse("203")), nil, "only a flip: no recipe")
    H.eq((FM.TableCraftUse("999")), nil, "in no tab")
    -- no pass in this session yet (or only the saved plan): the recipes
    FM.sources = { byKey = { ["201"] = { learned = true }, ["202"] = { learned = false } } }
    for _, trade in ipairs({ false, { empty = true }, { rowless = true, picks = {} } }) do
        FM.trade = trade or nil
        H.same({ (FM.TableCraftUse("201")), (FM.TableCraftUse("202")), (FM.TableCraftUse("203")) }, { "craft", "learn", nil }, "no rows yet")
    end
end)

---------------------------------------------------------------- a recipe out of reach (FRV-1305)

local MATS = { { key = "911", n = 2, unit = 1 * G, src = "ah" }, { key = "905", n = 1, unit = 50, src = "vendor" } }

-- A recipe to learn of two 911 (1g on the AH) and one 905 (a vendor's) at skill 58, its pattern on the AH at 16g (every item
-- without a ladder of its own). change(row, route): what keeps it out of reach
local function Unlearned(change)
    local row = Craft("204", 5 * G, MATS)
    row.learned, row.craft.learned = false, false
    row.craft.profName, row.craft.skillNow = "Alchemy", 58
    local route = { kind = "trainer", price = 249 * S, req = 50, level = 0, where = "Trainer X, Orgrimmar (54.1, 38.2)" }
    row.craft.learn = { route }
    if change then change(row, route) end
    return row
end

-- rows: { crafts, learn }: a recipe for a higher skill (craft.later) has a Learn row only
local function PlanWith(FM, env, row)
    local out = Rows(not row.craft.later and { row } or nil)
    out.learn = { row }
    return NewPlan(FM, env, out)
end

-- The reputation functions of trade/sources/Reputation.lua, which are not loaded here
local function Standings(FM)
    FM.RouteRepLocked = function(_, route) return route.rep and not route.rep.met and route.rep or nil end
    FM.RepMet = function(rep) return rep.met == true end
    FM.RepNeedText = function(rep) return "Honored with " .. rep.faction .. " (you are Friendly)" end
    FM.StandingName = function() return "Honored" end
end

local REACH = {
    { what = "above your skill", text = "You can make it from Alchemy 130 (you have 58). Recipe: Trainer X, Orgrimmar, 2g 49s",
        change = function(_, route) route.req = 130 end },
    { what = "for a higher skill, from sources.later", text = "You can make it from Alchemy 130 (you have 58). Recipe: Trainer X, Orgrimmar, 2g 49s",
        change = function(row, route)
            route.req = 130
            row.craft.later, row.craft.learnAll, row.craft.learn = true, row.craft.learn, {}
        end },
    { what = "above your character level", text = "You can make it from level 40 (you are 22). Recipe: Trainer X, Orgrimmar, 2g 49s",
        change = function(_, route) route.level = 40 end },
    { what = "behind a reputation",
        text = "You have not learned it yet. Recipe: Trainer X, Orgrimmar, 2g 49s, needs Honored with Timbermaw Hold (you are Friendly)",
        change = function(_, route) route.rep = { faction = "Timbermaw Hold", standing = 6 } end },
}

H.test("out of reach: each is previewed, its materials sniped and added for the number typed (FRV-1305)", function()
    for _, case in ipairs(REACH) do
        local FM, env = Setup({ ["911"] = 20 })
        Standings(FM)
        env.UnitLevel = function() return 22 end
        local row = Unlearned(case.change)
        local out = PlanWith(FM, env, row)
        H.eq(PickOf(out, "204"), nil, case.what .. ": the plan itself picks none of it")
        local preview, why = Preview(FM, "204", "learn", 160)
        H.eq(preview ~= nil, true, case.what .. ": " .. tostring(why))
        H.same({ preview.kind, preview.n, preview.pick.made }, { "learn", 160, 160 }, case.what .. ": all 160")
        H.eq(Plain(FM.LearnNeedText(preview.need)):gsub("(%d+g %d+s) 00c", "%1"), case.text, case.what .. ": what it takes")
        local lines = FM.AddPickLines(preview)
        local mat, vial = LineOf(lines, "911"), LineOf(lines, "905")
        H.same({ mat.need, mat.held, mat.ah, mat.top, vial.vendor }, { 320, 20, 300, 1 * G, 160 }, case.what .. ": its materials")
        H.same(FM.SnipeNeedsOf(preview).buys, { { key = "911", price = 1 * G, units = 300 } }, case.what .. ": to the sniper, not the recipe")
        H.same({ FM.AddSetPick("204", "learn", 160, nil, 0) }, { true }, case.what .. ": added")
        env.FlushTimers()
        local pick = PickOf(out, "204")
        H.same({ pick and pick.kind, pick and pick.made }, { "learn", 160 }, case.what .. ": in the plan")
        local status, _, _, reason = FM.PickStatus(pick)
        H.same({ status, Plain(reason):gsub("(%d+g %d+s) 00c", "%1") .. "" }, { "warn", case.text }, case.what .. ": orange, with what is missing")
        -- its steps: the materials, the recipe, the crafts
        local steps = {}
        for i, s in ipairs(pick.steps) do steps[i] = Plain(s) end
        H.same({ Has(steps[pick.learnStep], "learn its recipe"), Has(steps[pick.buyStep], "buy 300"), Has(steps[pick.makeStep], "make 160") },
            { true, true, true }, case.what .. ": " .. table.concat(steps, " > "))
        H.eq(pick.useStep < pick.buyStep and pick.buyStep < pick.learnStep and pick.learnStep < pick.makeStep, true,
            case.what .. ": in this order")
    end
end)

H.test("out of reach: a plan without your number is the one it was, with the recipe there or not (FRV-1305)", function()
    local function Plan(row)
        local FM, env = Setup()
        local out = row and PlanWith(FM, env, row) or NewPlan(FM, env, Rows())
        local list = {}
        for i, p in ipairs(out.picks) do list[i] = p.key .. ":" .. tostring(p.amount) .. ":" .. tostring(p.invest) end
        return table.concat(list, " ")
    end
    local before = Plan()
    H.eq(before ~= "", true, "there are picks")
    for i = 1, 2 do H.eq(Plan(Unlearned(REACH[i].change)), before, REACH[i].what) end
end)

H.test("out of reach: the added pick stays over new plans and a reload, and goes on once the skill is there (FRV-1305)", function()
    for i = 1, 2 do
        local FM, env = Setup()
        PlanWith(FM, env, Unlearned(REACH[i].change))
        H.same({ FM.AddSetPick("204", "learn", 10, nil, 0, FM.PlayerName()) }, { true }, "added")
        env.FlushTimers()
        for _ = 1, 2 do
            local pick = PickOf(PlanWith(FM, env, Unlearned(REACH[i].change)), "204")
            H.same({ pick and pick.made, pick and pick.ahead ~= nil }, { 10, true }, REACH[i].what .. ": kept by a new plan")
        end
        H.eq(FM.SetPickEntry("204").crafter, FM.PlayerName(), "with the character of its route")
        FM.SetPickAmount("204", 12)
        env.FlushTimers()
        H.same({ FM.SetPickEntry("204").n, FM.SetPickEntry("204").crafter }, { 12, FM.PlayerName() }, "another number keeps it")
        -- the skill reached: a recipe to learn as any other, which starts with learning it
        local pick = PickOf(PlanWith(FM, env, Unlearned(function(_, route) route.req = 50 end)), "204")
        H.same({ pick.kind, pick.made, pick.ahead, pick.learnStep, (FM.PickStatus(pick)) }, { "learn", 12 }, "in reach")
        H.eq(Has(Plain(pick.steps[1]), "learn at Trainer X"), true, "learned first: " .. tostring(pick.steps[1]))
        -- and learned: its craft
        local known = Craft("204", 5 * G, MATS)
        pick = PickOf(NewPlan(FM, env, Rows({ known })), "204")
        H.same({ pick and pick.kind, pick and pick.made }, { "craft", 12 }, "learned: its crafts")
    end
end)

H.test("out of reach: a loss, no buyers and no price on the AH stop no number, they are said (FRV-1305)", function()
    for _, case in ipairs({
        { "a loss", function(row) row.sell, row.usual, row.profit = 1 * G, 1 * G, 1 * G * 0.95 - row.cost end, "each one loses " },
        { "no buyers", function(row) row.sold12 = 0 end, "hardly anyone buys it" },
        { "never listed", function(row) row.sell, row.usual, row.profit, row.qty = nil, nil, nil, nil end, "the AH has no price for it" },
    }) do
        local FM, env = Setup()
        PlanWith(FM, env, Unlearned(function(row, route)
            route.req = 130
            case[2](row)
        end))
        local preview, why = Preview(FM, "204", "learn", 160)
        H.eq(preview ~= nil, true, case[1] .. ": " .. tostring(why))
        H.same({ preview.pick.made, FM.SnipeNeedsOf(preview).buys[1].units }, { 160, 320 }, case[1] .. ": as asked")
        H.eq(Has(FM.AskedWarning(preview, true), case[3]), true, case[1] .. ": " .. tostring(FM.AskedWarning(preview, true)))
        H.same({ FM.AddSetPick("204", "learn", 160, nil, 0) }, { true }, case[1] .. ": added")
        env.FlushTimers()
        H.eq((PickOf(FM.trade, "204") or {}).made, 160, case[1] .. ": in the plan")
    end
end)

H.test("out of reach: what still refuses names its reason: a material without a price (FRV-1305)", function()
    local FM, env = Setup()
    PlanWith(FM, env, Unlearned(function(row, route)
        route.req = 130
        row.missing, row.cost, row.profit = "912", nil, nil
    end))
    local preview, why = Preview(FM, "204", "learn", 160)
    H.eq(preview, nil, "no numbers")
    H.eq(Has(why, "no price is known for item:912"), true, tostring(why))
end)

H.test("out of reach: a way without a price, no way at all, and the cheapest of several (FRV-1305)", function()
    local FM, env = Setup()
    local function Text(change)
        PlanWith(FM, env, Unlearned(change))
        local preview, why = Preview(FM, "204", "learn", 5)
        H.eq(preview ~= nil, true, tostring(why))
        return FM.LearnNeedText(preview.need)
    end
    H.eq(Text(function(_, route) route.req, route.unvisited, route.price, route.est = 130, true, nil, true end),
        "You can make it from about Alchemy 130 (you have 58). Recipe: Trainer X, Orgrimmar, price not known yet", "a trainer not opened yet")
    H.eq(Text(function(row) row.craft.learn = {} end), "You have not learned it yet. No way to learn its recipe is known", "none known")
    H.eq(Has(Text(function(row, route)
        route.req = 130
        row.craft.learn[2] = { kind = "vendor", price = 100, req = 140, where = "Vendor Y, Ashenvale" }
    end), "Alchemy 140 (you have 58). Recipe: Vendor Y, Ashenvale, "), true, "the cheaper way")
end)

H.test("out of reach: a Level up route's character stays its crafter while another one knows the recipe (FRV-1305)", function()
    local FM, env = Setup()
    local mine, theirs = Unlearned(REACH[2].change), Craft("204", 5 * G, MATS)
    mine.craft.char = FM.PlayerName()
    theirs.craft.other, theirs.craft.char, theirs.craft.charName = true, "Bankalt", "Bankalt"
    mine.variants = { mine, theirs }
    theirs.variants = mine.variants
    local out = Rows({ theirs })
    out.learn = { mine }
    NewPlan(FM, env, out)
    H.eq(Preview(FM, "204", "learn", 5).kind, "craft", "from another tab: who knows it")
    local preview = FM.PickPreview("204", "learn", 5, nil, View(), FM.PlayerName())
    H.same({ preview.kind, preview.pick.char }, { "learn" }, "the route's: yours")
    -- the route is Bankalt's, who has it to learn
    theirs.learned, theirs.craft.learned, theirs.craft.skillNow, theirs.craft.profName = false, false, 90, "Alchemy"
    theirs.craft.learn = mine.craft.learnAll
    preview = FM.PickPreview("204", "learn", 5, nil, View(), "Bankalt")
    H.same({ preview.kind, preview.pick.char }, { "learn", "Bankalt" }, "Bankalt's")
    H.eq(Has(FM.LearnNeedText(preview.need), "Bankalt can make it from Alchemy 130 (Bankalt has 90). Recipe: "), true,
        "the line names Bankalt: " .. FM.LearnNeedText(preview.need))
end)

---------------------------------------------------------------- the menu (FRV-383)

-- The menu as the client builds it: a divider queued (QueueDivider, clearQueue) shows only once an entry follows it
local function MenuOf(FM, env, row)
    local items, queued = {}, nil
    local function Flush()
        for _, d in ipairs(queued or {}) do items[#items + 1] = { label = d } end
        queued = nil
    end
    env.MenuUtil = { CreateContextMenu = function(owner, generate)
        local root = {}
        function root:CreateTitle(text)
            Flush()
            items[#items + 1] = { label = "title " .. tostring(text) }
        end
        function root:CreateButton(label, fn)
            Flush()
            local e = { label = label, fn = fn, enabled = true }
            function e:SetEnabled(on) self.enabled = on end
            function e:SetTooltip(fn2) self.tooltip = fn2 end
            items[#items + 1] = e
            return e
        end
        function root:QueueDivider(clear)
            if clear then queued = nil end
            queued = queued or {}
            queued[#queued + 1] = "---"
        end
        generate(owner, root)
    end }
    env.IsShiftKeyDown = function() return false end
    env.IsAltKeyDown = function() return false end
    env.IsControlKeyDown = function() return false end
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    FM.TableRowClick({ row = row }, "RightButton")
    local labels, byLabel = {}, {}
    for i, e in ipairs(items) do
        labels[i] = Plain(e.label)
        byLabel[labels[i]] = e
    end
    return labels, byLabel, items
end

-- The tooltip a menu entry shows: its title and lines
local function TooltipOf(env, entry)
    local lines = {}
    env.GameTooltip_SetTitle = function(_, text) lines[#lines + 1] = text end
    env.GameTooltip_AddNormalLine = function(_, text) lines[#lines + 1] = text end
    env.GameTooltip_AddErrorLine = function(_, text) lines[#lines + 1] = text end
    entry.tooltip({ AddLine = function(_, text) lines[#lines + 1] = text end }, entry)
    return table.concat(lines, " / ")
end

local function MenuSetup()
    local FM, env = Setup()
    NewPlan(FM, env, Rows())
    FM.ShowPriceGraph = function() end
    FM.IsFavorite = function() return false end
    FM.WatchOpen, FM.Watched = function() end, function() return false end
    FM.SnipeFromTable = function() return true end
    FM.TrackTarget = function() return { npc = "Drac Roughcut" }, "learn" end
    local opened = {}
    FM.AddPickOpen = function(key, from, mode) opened[#opened + 1] = { key, from, mode } end
    return FM, env, opened
end

H.test("menu: a Craft row in groups: Add item to Picks (green) and Snipe materials, the item's, the NPC and the history", function()
    local FM, env, opened = MenuSetup()
    FM.TableSelectTab("latest")
    local row = FM.trade.crafts[3]
    local labels, entry, items = MenuOf(FM, env, row)
    H.eq(table.concat(labels, " | "), "title " .. FM.GetName("203") .. " | Add item to Picks... | Snipe materials... | Watch item price... | --- | "
        .. "Add to Favorites | Ignore this item | --- | Track Drac Roughcut | Show price history | Link item to chat", "the groups")
    H.eq(Has(items[2].label, FM.COLOR.GREEN), true, "Add item to Picks... is green")
    H.eq(Has(entry["Track Drac Roughcut"].label, FM.COLOR.BLUE .. "Drac Roughcut"), true, "the NPC's name light blue")
    H.eq(Has(TooltipOf(env, entry["Track Drac Roughcut"]), "Teaches the recipe"), true, "its tooltip: it teaches the recipe")
    H.eq(entry["Track Drac Roughcut"].enabled, false, "disabled without TomTom")
    H.eq(Has(TooltipOf(env, entry["Track Drac Roughcut"]), "Install TomTom"), true, "and says why")
    entry["Add item to Picks..."].fn()
    entry["Snipe materials..."].fn()
    H.same(opened, { { "203", "craft", "pick" }, { "203", "craft", "snipe" } }, "each opens its dialog")
    -- a vendor that sells it
    FM.TrackTarget = function() return { npc = "Drac Roughcut" }, "buy" end
    labels, entry = MenuOf(FM, env, row)
    H.eq(Has(TooltipOf(env, entry["Track Drac Roughcut"]), "Sells "), true, "a vendor: it sells the item")
end)

H.test("menu: Forget: answered within minutes on every tab, only while the item is marked (FRV-1023)", function()
    local FM, env = MenuSetup()
    local marked, forgot = nil, {}
    FM.AnsweredMark = function(key) return key == marked and { hours = 2 } or nil end
    FM.AnsweredText = function() return "others answer your price within minutes, seen 2h ago (counted until 12/26 14:00)" end
    FM.AnsweredForget = function(key) forgot[#forgot + 1], marked = key, nil end
    local FORGET = "Forget: answered within minutes"
    for _, tab in ipairs({ "latest", "picks", "database" }) do
        FM.TableSelectTab(tab)
        local row = tab == "picks" and FM.trade.picks[1] or tab == "latest" and FM.trade.crafts[3] or { key = "999" }
        local labels, entry = MenuOf(FM, env, row)
        H.eq(entry[FORGET], nil, tab .. ": no mark, no entry")
        marked = row.key
        labels, entry = MenuOf(FM, env, row)
        H.eq(Has(table.concat(labels, " | "), "Ignore this item | " .. FORGET .. " | "), true, tab .. ": after Ignore: " .. table.concat(labels, " | "))
        H.eq(Has(TooltipOf(env, entry[FORGET]), "Others answer your price within minutes, seen 2h ago (counted until 12/26 14:00)."), true, "its tooltip")
        entry[FORGET].fn()
        H.eq(forgot[#forgot], row.key, "a click drops it")
        H.eq(select(2, MenuOf(FM, env, row))[FORGET], nil, "gone from the menu")
    end
    H.eq(#forgot, 3, "once each")
end)

H.test("menu: an ignored item's Add item to Picks is greyed with why; a Vendor flip has nothing to snipe", function()
    local FM, env = MenuSetup()
    FM.TableSelectTab("latest")
    FM.IsExcluded = function() return true end
    local labels, entry, items = MenuOf(FM, env, FM.trade.crafts[3])
    H.eq(entry["Add item to Picks..."].enabled, false, "greyed")
    H.eq(Has(items[2].label, FM.COLOR.GREEN), false, "not green while greyed")
    H.eq(TooltipOf(env, entry["Add item to Picks..."]), "ignored: Items > Ignored", "its tooltip")
    FM.IsExcluded = function() return false end
    FM.TableSelectTab("flips")
    labels, entry = MenuOf(FM, env, { key = "105", kind = "vendor", vendorUnit = 50 })
    H.eq(entry["Add item to Picks..."] ~= nil, true, "a Vendor flip can be added: " .. table.concat(labels, " | "))
    H.eq(entry["Snipe this item..."].enabled, false, "Snipe this item... greyed: it comes from a vendor")
    labels, entry = MenuOf(FM, env, { key = "105", kind = "under", top = 6000, units = 5 })
    H.eq(entry["Snipe this item..."].enabled, true, "an AH flip: Snipe this item...")
end)

H.test("menu: a pick's entries in the order of FRV-627; empty groups leave no divider", function()
    local FM, env = MenuSetup()
    FM.TableSelectTab("picks")
    FM.TrackTarget = function() return nil end
    local pick = FM.trade.picks[1]
    local labels, entry, items = MenuOf(FM, env, pick)
    H.eq(table.concat(labels, " | "), "title " .. FM.GetName(pick.key) .. " | Mark as completed | Hide plan from Picks | --- | "
        .. "Freeze this plan | Add plan to sniper | Change amount | Reset amount | Watch item price... | --- | "
        .. "Add to Favorites | Ignore this item | Show price history | Link item to chat", "the groups")
    -- FRV-405: exactly "Add plan to sniper", white (no color code) and clickable
    H.same({ entry["Add plan to sniper"].label, entry["Add plan to sniper"].enabled }, { "Add plan to sniper", true }, "white, enabled")
    H.eq(entry["Add item to Picks..."], nil, "no Add item to Picks on Picks")
    -- a pick you added: Edit pick... reopens its dialog
    FM.AddSetPick(pick.key, "craft", 2, { ["900"] = 10 * G }, 0)
    env.FlushTimers()
    local opened = {}
    FM.AddPickOpen = function(key, from, mode) opened[#opened + 1] = { key, from, mode } end
    labels, entry = MenuOf(FM, env, FM.trade.picks[1])
    H.eq(table.concat(labels, " | "):find("Reset amount | Edit pick... | Remove from Picks | Watch item price...", 1, true)
        ~= nil, true, "Edit pick... and Remove from Picks after Reset amount: " .. table.concat(labels, " | "))
    entry["Edit pick..."].fn()
    H.same(opened, { { pick.key, "craft", "pick" } }, "Edit pick... opens its dialog")
    -- an Items row without a use and no watch: nothing before Add to Favorites, no divider after the title or at the end
    FM.TableSelectTab("database")
    FM.WatchOpen = nil
    labels = MenuOf(FM, env, { key = "999" })
    H.eq(table.concat(labels, " | "), "title " .. FM.GetName("999") .. " | Add to Favorites | Ignore this item | --- | Show price history | Link item to chat",
        "no empty group's divider")
end)

H.test("menu: Add plan to sniper keeps its label, greyed with why: sniper off, nothing at the AH, already added (FRV-405)", function()
    local FM, env = MenuSetup()
    FM.TableSelectTab("picks")
    local pick = FM.trade.picks[1]
    local function Entry()
        local labels, entry = MenuOf(FM, env, pick)
        for _, label in ipairs(labels) do
            H.eq(Has(label, "Add plan to sniper:"), false, "never a suffix: " .. label)
        end
        return entry["Add plan to sniper"]
    end
    -- the sniper disabled (FRV-253)
    FM.SetPartEnabled("sniper", false)
    local e = Entry()
    H.same({ e.enabled, TooltipOf(env, e) }, { false, "The sniper is disabled / Turn it on in the settings: /ffm options." }, "sniper off")
    FM.SetPartEnabled("sniper", true)
    -- its plan buys nothing at the AH
    local buys = pick.buys
    pick.buys = {}
    e = Entry()
    H.same({ e.enabled, Has(TooltipOf(env, e), "Nothing to buy at the AH") }, { false, true }, "nothing at the AH")
    -- every purchase bought since the plan
    pick.buys = buys
    FM.PickBuysLeft = function(p)
        local left = {}
        for i, b in ipairs(p.buys) do left[i] = { key = b.key, ah = 0, top = b.top } end
        return left
    end
    e = Entry()
    H.same({ e.enabled, Has(TooltipOf(env, e), "Nothing left to buy") }, { false, true }, "all bought")
    FM.PickBuysLeft = nil
    -- every purchase in the sniper already for this pick of this plan, at the prices the click sends (FRV-143; FRV-558:
    -- the plan's with its price threshold, the dynamic one by default)
    local at = FM.trade.pickAt
    local sent = {}
    for _, t in ipairs(FM.TableSnipeTargets(pick)) do sent[t.key] = t.price end
    FM.SnipeTrace = function(key) return { { mine = true, pick = pick.key, at = at, price = sent[key] } } end
    FM.IsSniped = function() return true end
    e = Entry()
    H.same({ e.enabled, Has(TooltipOf(env, e), "Already added to the sniper") }, { false, true }, "already added")
    -- at another price the click sets this plan's: clickable
    FM.SnipeTrace = function() return { { mine = true, pick = pick.key, at = at, price = 1 } } end
    H.eq(Entry().enabled, true, "repriced: enabled")
end)

H.test("menu: Freeze this plan, then Unfreeze this plan on the frozen pick; also one out of scope (FRV-404, FRV-627)", function()
    local FM, env = MenuSetup()
    FM.GetSettings().tablePicksLock = true -- Auto-refresh off
    FM.TableSelectTab("picks")
    FM.TrackTarget = function() return nil end
    local pick = FM.trade.picks[1]
    local _, entry = MenuOf(FM, env, pick)
    H.eq(Has(TooltipOf(env, entry["Freeze this plan"]), "Keeps this pick exactly as shown"), true, "its tooltip")
    entry["Freeze this plan"].fn()
    H.eq(pick.frozen, true, "frozen")
    local labels, items
    labels, entry, items = MenuOf(FM, env, pick)
    H.eq(entry["Freeze this plan"], nil, "Unfreeze in its place: " .. table.concat(labels, " | "))
    H.same({ entry["Change amount"].enabled, entry["Reset amount"].enabled }, { true, false }, "its amount is its target (FRV-626), the plan's (FRV-652)")
    entry["Unfreeze this plan"].fn()
    H.eq(pick.frozen, nil, "unfrozen")
    -- a pick out of scope: not greyed, it joins the plan (freezepick_test.lua)
    pick.extra = true
    _, entry = MenuOf(FM, env, pick)
    H.same({ entry["Freeze this plan"].enabled, Has(TooltipOf(env, entry["Freeze this plan"]), "Takes this pick into the plan") }, { true, true },
        "out of scope: takes it in")
    pick.extra = nil
    -- another tab: Add item to Picks... of a frozen item is greyed
    FM.FreezePick(pick.key)
    FM.TableSelectTab("latest")
    local row
    for _, r in ipairs(FM.trade.crafts) do
        if r.key == pick.key then row = r end
    end
    _, entry, items = MenuOf(FM, env, row)
    H.same({ entry["Add item to Picks..."].enabled, Has(items[2].label, FM.COLOR.GREEN) }, { false, false }, "greyed, not green")
end)

-- ForeverFreeMarket trade/Picks.lua and trade/Crafts.lua: what you crafted counts toward a craft pick (FRV-104). Rules:
--   * a craft pick's Make is its plan's target; the units of its item the logged-in character crafted since the plan
--     was made (the craft log, FM.CraftedSince) count toward it: the tooltip's Make reads "20 / 51" ("0 / 51" before
--     the first craft), the make step "make 31 more", "made 51" once the target is reached (more: "55 / 51")
--   * "Lock plan after refresh" on: the plan is held as it was made, only those lines follow your crafts, and the buy
--     step follows your AH purchases since the plan (review round 1: "buy 31 more ...", the purchase log, FM.BoughtSince;
--     a purchase waits in your mail, which a plan made again would not see)
--   * lock off, an automatic plan (FM.PickCarry, ctx.carry): a pick that stays in the plan keeps its target and its
--     progress; it makes only the rest, the crafted units you hold go to the AH with it and are not units you hold that
--     add to the plan, whatever the room or the batch say now (they were about the target); the materials to buy follow
--     the rest. Once the target is made the pick lists what you hold of it, its make step done first
--   * when such a plan makes fewer than the rest (less gold, fewer units listed, a margin the dearer units miss; FRV-890)
--     the target is what was crafted and what it makes now: the make step, the tooltip and the craft queue never ask for
--     more than its materials make. The plan's own number comes back with the gold or the units
--   * a plan you ask for (Refresh, a Picks input) starts a new target: what you crafted is then units you hold
--   * crafts of other items, of another character or of a batch started before the plan do not count
--   * a pick of another character's recipe (pick.char) counts that character's crafts, not yours, and is completed by them
--     (FRV-892); an automatic plan and a number of yours the same
-- The market: a learned craft that sells at 1g and needs one material at 10s per craft (plenty of it on the AH), 200
-- buyers every 6h (a first batch far above the room), so the room (25% of C/24h) sizes the batch.

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Week.lua", "trade/Calc.lua", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/Cost.lua", "trade/Crafts.lua", "trade/Picks.lua" }
local B = F.Base36
local NOW_MINUTES = 400000

-- Four deep scan records, 6h apart, each with `perInterval` units bought at the lowest price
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

-- Hillman's Cloak ("801"): C/24h circ24, so its room (25%) is circ24 / 4
local function Cloak(circ24)
    return { key = "801", craft = { makes = 1, prof = "lw", recipe = "Hillman's Cloak", profName = "Leatherworking" },
        learned = true, sell = 10000, usual = 10000, cost = 1000, profit = 10000 * 0.95 - 1000, qty = 50, own = 0,
        sold12 = circ24 / 2, parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
end

-- ladder: the material's on the AH (nil: plenty of it at 10s)
local function View(ladder)
    return { Get = function(key)
        if key == "900" and ladder then
            local qty = 0
            for _, l in ipairs(ladder) do qty = qty + l[2] end
            return { ladder = ladder, qty = qty, own = 0 }
        end
        if key == "900" then return { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
end

local function Setup()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    H.SoldBefore(FM) -- batches larger than a first one (FRV-956)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 1000000 end -- 100g: the gold limits nothing
    FM.Owned = function() return 0, 0, 0 end
    FM.StockKnown = function() return false end -- this world does not put what is bought into the bags: not known what is gone (FRV-739)
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.Deposit = function() return 100 end
    local r = FM.R()
    r.items["801"] = { d = Records(200) }
    return FM, env, r
end

-- One Picks pass; carry = what an automatic plan carries over (nil: a plan you asked for)
local function Plan(FM, env, circ24, carry, ladder)
    local out = { crafts = { Cloak(circ24) } }
    local done = false
    FM.ComputePicks(out, { view = View(ladder), sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES, carry = carry },
        function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "the pass finished")
    for _, pick in ipairs(out.picks) do
        if pick.key == "801" then return pick, out end
    end
    return nil, out
end

-- Your Hillman's Cloaks in your bags
local function Hold(FM, n)
    FM.Owned = function(k) if k == "801" then return n, n, n, n end return 0, 0, 0 end
end

-- A craft batch of the logged-in character (or `char`) at `t`
local function Crafted(FM, r, t, units, key, char)
    r.crafts = r.crafts or {}
    r.crafts[#r.crafts + 1] = string.format("%d,%s,%d,%d,%s,1234,900:%d:%d:0", t, key or "801", units, units,
        char or FM.PlayerName(), units, units * 1000)
end

local function Mo(FM, copper)
    return (FM.MoneyShort or FM.FormatMoney)(copper)
end

local function Steps(pick)
    return table.concat(pick.steps, " > ")
end

local function AH(pick, key)
    for _, b in ipairs(pick.buys or {}) do
        if b.key == key then return b.ah end
    end
    return 0
end

local function MakeLine(pick)
    for _, r in ipairs(pick.reasons) do
        if r[1] == "p" then return r[2] end
    end
    return nil
end

H.test("pick progress: make 51, craft 20: \"Make: 20 / 51\" and \"make 31 more\" on the plan the lock holds", function()
    local FM, env, r = Setup()
    local pick = Plan(FM, env, 204) -- room 51
    H.eq(pick.kind, "craft", "Craft and sell")
    H.eq(pick.target, 51, "the target is what the plan makes")
    H.eq(MakeLine(pick), "Make", "the tooltip's Make line is written from the progress")
    H.eq(FM.PickMakeText(pick), "0 / 51", "before the first craft")
    H.eq((FM.PickMakeStep(pick)), "make 51", "the make step")
    H.eq(Steps(pick), "buy 51 item:900 up to " .. Mo(FM, 1000) .. " > make 51 > list at " .. Mo(FM, 10000) .. " for 8h",
        "the plan's steps")
    H.eq(pick.buyStep, 1, "the buy step")
    H.eq(FM.PickBuyStep(pick), nil, "nothing bought since the plan: the step as planned")
    -- 20 bought on the AH (the purchase log) and crafted since the plan; the plan is held (no new pass)
    env.clock = env.clock + 600
    r.buys = { string.format("%d,900,5,5000,%s", pick.since - 60, FM.PlayerName()), -- bought before the plan: not counted
        string.format("%d,900,20,20000,%s", env.clock - 60, FM.PlayerName()) } -- newest last
    local buyText, bought = FM.PickBuyStep(pick)
    H.eq(buyText, "buy 31 more item:900 up to " .. Mo(FM, 1000), "the materials to buy follow the 31 left")
    H.eq(bought, false, "not all bought yet")
    Crafted(FM, r, env.clock, 20)
    Hold(FM, 20)
    H.eq(FM.PickMakeText(pick), "20 / 51", "crafted / target")
    local step, made = FM.PickMakeStep(pick)
    H.eq(step, "make 31 more", "only the rest")
    H.eq(made, false, "not done yet")
    H.eq(FM.PickRunsLeft(pick), 31, "Ctrl+click's count box: the crafts left")
    -- 31 more bought and crafted: the target is made, the listing is next
    r.buys[#r.buys + 1] = string.format("%d,900,31,31000,%s", env.clock + 200, FM.PlayerName())
    buyText, bought = FM.PickBuyStep(pick)
    H.eq(buyText, "bought the materials", "nothing left to buy")
    H.eq(bought, true, "the buy step is done")
    Crafted(FM, r, env.clock + 300, 31)
    H.eq(FM.PickMakeText(pick), "51 / 51, done", "done")
    step, made = FM.PickMakeStep(pick)
    H.eq(step, "made 51", "the make step is done")
    H.eq(made, true, "it and the steps before it are done")
    H.eq(FM.PickRunsLeft(pick), nil, "nothing left to craft")
    -- more than the target breaks nothing
    Crafted(FM, r, env.clock + 400, 4)
    H.eq(FM.PickMakeText(pick), "55 / 51, done", "more than the target")
    H.eq((FM.PickMakeStep(pick)), "made 55", "made 55")
end)

H.test("pick progress: two picks buying one material count each purchase once, the first pick first", function()
    local FM, env, r = Setup()
    r.items["802"] = { d = Records(200) }
    local belt = Cloak(204)
    belt.key, belt.craft = "802", { makes = 1, prof = "lw", recipe = "Belt", profName = "Leatherworking" }
    local out = { crafts = { Cloak(204), belt } }
    FM.ComputePicks(out, { view = View(), sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES },
        function() end)
    env.FlushTimers()
    FM.trade = { picks = out.picks }
    local first, second = out.picks[1], out.picks[2]
    H.eq(first.purchases[1].ah, 51, "pick #1 buys 51")
    H.eq(second.purchases[1].ah, 51, "pick #2 buys 51")
    r.buys = { string.format("%d,900,60,60000,%s", env.clock + 60, FM.PlayerName()) }
    H.eq((FM.PickBuyStep(first)), "bought the materials", "pick #1 takes 51 of the 60")
    H.eq((FM.PickBuyStep(second)), "buy 42 more item:900 up to " .. Mo(FM, 1000), "pick #2 the other 9")
end)

H.test("pick progress: the lock off, an automatic plan keeps the target and makes only the rest", function()
    local FM, env, r = Setup()
    local first, out = Plan(FM, env, 204)
    H.eq(first.target, 51, "make 51")
    env.clock = env.clock + 600
    Crafted(FM, r, env.clock, 20)
    Hold(FM, 20)
    -- the market grew meanwhile (room 100): a plan from scratch would make 80 more; this one stays at its target
    local carry = FM.PickCarry(out.picks)
    H.eq(carry["801"].target, 51, "carried: the target")
    H.eq(carry["801"].since, first.since, "carried: when its plan was made")
    local pick = Plan(FM, env, 400, carry)
    H.eq(pick.kind, "craft", "still Craft and sell")
    H.eq(pick.target, 51, "the target stays")
    H.eq(pick.since, first.since, "and its time")
    H.eq(pick.made, 31, "it makes only the rest")
    H.eq(FM.PickMakeText(pick), "20 / 51", "the progress stays: not 0 / 51")
    H.eq((FM.PickMakeStep(pick)), "make 31 more", "make 31 more, not 51")
    H.eq(AH(pick, "900"), 31, "the materials to buy follow the 31 left")
    H.eq(pick.steps[#pick.steps], "list 51 at " .. Mo(FM, 10000) .. " for 8h (20 you hold)",
        "the 20 crafted go to the AH with the rest, they are no units that add to the plan")
    local hold
    for _, l in ipairs(pick.reasons) do if l[1] == "l" and l[2] == "You hold" then hold = l[3] end end
    H.eq(hold, "20 in your bags, listed with them (20 crafted for this pick)", "the tooltip says so")
    -- another automatic plan after 11 more: still the same target, 20 left
    Crafted(FM, r, env.clock + 300, 11)
    Hold(FM, 31)
    pick = Plan(FM, env, 400, FM.PickCarry({ pick }))
    H.eq(FM.PickMakeText(pick), "31 / 51", "31 / 51")
    H.eq(pick.made, 20, "20 left")
    H.eq(AH(pick, "900"), 20, "materials for 20")
    -- the target made: the pick lists what you hold of it, the make step done first
    Crafted(FM, r, env.clock + 600, 20)
    Hold(FM, 51)
    pick = Plan(FM, env, 400, FM.PickCarry({ pick }))
    H.eq(pick.kind, "stock", "nothing to make or buy: list them")
    H.eq(FM.PickMakeText(pick), "51 / 51, done", "the progress shows")
    H.eq(pick.makeStep, 1, "the make step first")
    H.eq((FM.PickMakeStep(pick)), "made 51", "done")
    H.eq(pick.steps[2], "list your 51 at " .. Mo(FM, 10000) .. " for 8h", "then the listing")
    H.eq(MakeLine(pick), "Make", "its tooltip has the Make line")
    -- listed: nothing left of it, no pick
    Hold(FM, 0)
    local none, done = Plan(FM, env, 400, FM.PickCarry({ pick }))
    H.eq(none, nil, "no pick once its units are gone")
    H.eq(done.pickWhy["801"], "the 51 of its plan are made, none left in your bags, bank or mail to list", "and why")
end)

-- The pick's make step, its tooltip's Make and the crafts for the queue ask for n, the materials n crafts take
local function Makes(FM, pick, n, crafted, what)
    crafted = crafted or 0
    H.same({ pick.target, pick.made, AH(pick, "900") }, { crafted + n, n, n }, what .. ": target, made, bought")
    H.eq((FM.PickMakeStep(pick)), "make " .. n .. (crafted > 0 and " more" or ""), what .. ": the make step")
    H.eq(FM.PickMakeText(pick), crafted .. " / " .. crafted + n, what .. ": the tooltip's Make")
    H.eq(FM.PickRunsLeft(pick), n, what .. ": the crafts Add pick to craft queue takes")
end

H.test("pick progress: an automatic plan that makes fewer of a carried pick asks for no more than those (FRV-890)", function()
    for _, case in ipairs({
        { "less gold", 30000 }, -- 3g: 1g of it, the plan's 33%, pays 10 at 10s
        { "fewer units listed", nil, { { 1000, 12 } } },
        { "a thinner margin", nil, { { 1000, 19 }, { 9400, 1000 } } },
    }) do
        local what, gold, ladder = case[1], case[2], case[3]
        local FM, env, r = Setup()
        local first = Plan(FM, env, 204)
        H.eq(first.target, 51, what .. ": the plan makes 51")
        if gold then env.GetMoney = function() return gold end end
        env.clock = env.clock + 600
        local pick = Plan(FM, env, 204, FM.PickCarry({ first }), ladder)
        local n = pick.made
        H.eq(n >= 1 and n < 51, true, what .. ": it makes fewer now: " .. tostring(n))
        Makes(FM, pick, n, 0, what)
        H.eq(pick.since, first.since, what .. ": it counts from its first plan")
        -- 5 of those crafted: they count, and the plan after it makes no more than its materials allow either
        Crafted(FM, r, env.clock, 5)
        Hold(FM, 5)
        H.eq((FM.PickMakeStep(pick)), "make " .. n - 5 .. " more", what .. ": 5 crafted")
        env.clock = env.clock + 600
        local again = Plan(FM, env, 204, FM.PickCarry({ pick }), ladder)
        Makes(FM, again, again.made, 5, what .. ", again")
        -- the gold or the units are back: the plan's 51, the 5 crafted still count
        env.GetMoney = function() return 1000000 end
        env.clock = env.clock + 600
        Makes(FM, Plan(FM, env, 204, FM.PickCarry({ again })), 46, 5, what .. ", over")
    end
end)

H.test("pick progress: a carried pick that can make none now asks for none (FRV-890)", function()
    local FM, env, r = Setup()
    local first = Plan(FM, env, 204)
    -- none of its material listed, nothing crafted yet, 4 cloaks of yours in your bags: a plain Stock pick
    env.clock = env.clock + 600
    Hold(FM, 4)
    local carry = FM.PickCarry({ first })
    carry["801"].held = 4
    local pick = Plan(FM, env, 204, carry, {})
    H.same({ pick.kind, pick.target, pick.makeStep, FM.PickProgress(pick) }, { "stock", nil, nil, nil }, "nothing to make")
    H.eq(Steps(pick), "list your 4 at " .. Mo(FM, 10000) .. " for 8h", "no \"make 51\"")
    H.eq(FM.PickCarry({ pick }), nil, "and no target of 0 is carried on")
    -- 20 crafted: what was made is its target, the plan's 51 come back with the materials
    Crafted(FM, r, env.clock, 20)
    Hold(FM, 20)
    pick = Plan(FM, env, 204, FM.PickCarry({ first }), {})
    H.same({ pick.kind, FM.PickMakeText(pick), (FM.PickMakeStep(pick)) }, { "stock", "20 / 20, done", "made 20" }, "20 made")
    env.clock = env.clock + 600
    Makes(FM, Plan(FM, env, 204, FM.PickCarry({ pick })), 31, 20, "the material is back")
end)

H.test("pick progress: a plan you ask for starts a new target, what you crafted is units you hold", function()
    local FM, env, r = Setup()
    local first = Plan(FM, env, 204)
    env.clock = env.clock + 600
    Crafted(FM, r, env.clock, 20)
    Hold(FM, 20)
    -- Refresh a minute later: no carry (room 51 as before): the 20 are units you hold, a new target of what it makes now
    env.clock = env.clock + 60
    local pick = Plan(FM, env, 204)
    H.eq(pick.target, 31, "a new target: 51 less the 20 you hold")
    H.eq(pick.since > first.since, true, "from now on")
    H.eq(FM.PickMakeText(pick), "0 / 31", "nothing crafted since this plan")
    H.eq(pick.steps[#pick.steps], "list 51 at " .. Mo(FM, 10000) .. " for 8h (20 you hold)", "the 20 are yours to list")
end)

H.test("pick progress: crafts of another item, another character or before the plan do not count", function()
    local FM, env, r = Setup()
    local pick = Plan(FM, env, 204)
    Crafted(FM, r, pick.since - 60, 7) -- a batch started before the plan
    Crafted(FM, r, pick.since + 60, 5, "802") -- another item
    Crafted(FM, r, pick.since + 120, 9, "801", "Othername") -- another character
    H.eq(FM.CraftedSince("801", pick.since), 0, "none of them")
    H.eq(FM.PickMakeText(pick), "0 / 51", "still 0 / 51")
    Crafted(FM, r, pick.since, 3) -- a batch started at the plan's moment counts
    H.eq(FM.CraftedSince("801", pick.since), 3, "3")
end)

-- The recipe of item 801 is Bankalt's: the plan's pick of it
local function BankaltPlan(FM, env, circ24, carry, set)
    FM.GetSettings().tableChar = "all"
    local row = Cloak(circ24)
    row.craft.other, row.craft.char, row.craft.charName = true, "Bankalt", "Bankalt"
    local out = { crafts = { row } }
    FM.ComputePicks(out, { view = View(), sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES, carry = carry, set = set },
        function() end)
    env.FlushTimers()
    for _, pick in ipairs(out.picks) do
        if pick.key == "801" then return pick, out end
    end
    return nil, out
end

H.test("pick progress: a pick of another character's recipe counts that character's crafts and is completed by them (FRV-892)", function()
    local FM, env, r = Setup()
    local pick, out = BankaltPlan(FM, env, 204)
    H.same({ pick.char, pick.target }, { "Bankalt", 51 }, "Bankalt makes 51")
    Crafted(FM, r, pick.since + 60, 9) -- yours
    H.eq(FM.PickMakeText(pick), "0 / 51", "your 9 are none of it")
    Crafted(FM, r, pick.since + 120, 20, "801", "Bankalt")
    H.eq(FM.PickMakeText(pick), "20 / 51", "Bankalt's 20 are")
    -- an automatic plan
    env.clock = env.clock + 600
    local carried = BankaltPlan(FM, env, 400, FM.PickCarry(out.picks))
    H.same({ carried.char, carried.target, carried.made, FM.PickMakeText(carried) }, { "Bankalt", 51, 31, "20 / 51" },
        "it keeps the target and makes the rest")
    -- accepted: completed by them
    pick.frozen, pick.accepted = true, true
    H.eq(FM.PickDone(pick), false, "20 of 51")
    Crafted(FM, r, env.clock, 31, "801", "Bankalt")
    H.same({ FM.PickGoal(pick) }, { 51, 51 }, "51 of 51")
    H.eq(FM.PickDone(pick), true, "completed")
end)

H.test("pick progress: with Stock of all characters a target another character made stays its own (FRV-892)", function()
    local FM, env, r = Setup()
    FM.FilterSet("picks").allStock = true
    local _, out = BankaltPlan(FM, env, 204)
    env.clock = env.clock + 600
    Crafted(FM, r, env.clock, 51, "801", "Bankalt")
    FM.OtherCharsStock = function(key)
        if key ~= "801" then return {}, 0, 0 end
        return { { char = "Bankalt", name = "Bankalt", all = 51, free = 51 } }, 51, 51
    end
    -- two automatic plans one after the other
    for i = 1, 2 do
        local pick
        pick, out = BankaltPlan(FM, env, 400, FM.PickCarry(out.picks))
        H.same({ pick.kind, pick.target, FM.PickMakeText(pick), (FM.PickMakeStep(pick)) }, { "stock", 51, "51 / 51, done", "made 51" },
            "plan " .. i .. ": made, now to list")
        env.clock = env.clock + 60
    end
end)

H.test("pick progress: a pick is not carried over to another character that makes it now (FRV-892)", function()
    local FM, env, r = Setup()
    local _, out = BankaltPlan(FM, env, 204)
    env.clock = env.clock + 600
    Crafted(FM, r, env.clock, 20, "801", "Bankalt")
    local pick = Plan(FM, env, 204, FM.PickCarry(out.picks))
    H.same({ pick.char, pick.target, pick.made, FM.PickMakeText(pick) }, { nil, 51, 51, "0 / 51" }, "yours starts its own target")
end)

H.test("pick progress: your number for another character's recipe counts that character's crafts (FRV-892)", function()
    local FM, env, r = Setup()
    local pick = BankaltPlan(FM, env, 204)
    FM.trade = { picks = { pick }, crafts = {}, pickAt = env.clock }
    FM.ReplanPicks = function() return true end
    H.eq(FM.SetPickAmount("801", 10), true, "10 of it")
    H.eq(FM.SetPickEntry("801").char, "Bankalt", "saved with whose recipe it is")
    env.clock = env.clock + 600
    Crafted(FM, r, env.clock, 4, "801", "Bankalt")
    Crafted(FM, r, env.clock, 5) -- yours
    H.same({ FM.SetPickLeft(FM.SetPickList()[1]) }, { 6, 4, 4 }, "Bankalt made 4, 6 are left")
    pick = BankaltPlan(FM, env, 204, nil, FM.SetPickList())
    H.same({ pick.amount, pick.made, FM.PickMakeText(pick) }, { 10, 6, "4 / 10" }, "a new plan makes the 6")
    -- all made: it ends at the next plan
    Crafted(FM, r, env.clock + 60, 6, "801", "Bankalt")
    H.eq(FM.PruneSetPicks(), 1, "done")
end)

H.test("pick progress: the pass carries the craft picks over into an automatic plan only (FRV-673)", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua",
        "scan/Snapshot.lua", "scan/Ledger.lua", "trade/Sources.lua", "trade/Places.lua", "trade/Week.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua",
        "trade/Picks.lua" })
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    env.clock = FM.EPOCH + 1000 * 60
    FM.R().last = { t = env.clock, fp = {} }
    local seen = {}
    FM.ComputePicks = function(out, ctx, done)
        seen[#seen + 1] = ctx.carry or false
        out.picks = { { key = "801", kind = "craft", target = 51, since = 1234, heldOwn = 2 },
            { key = "802", kind = "flip" } } -- no target: nothing to carry
        done()
    end
    local function Pass(fn)
        fn()
        env.FlushTimers()
        H.eq(FM.trade.err, nil, "the pass ran through")
    end
    Pass(function() FM.RequestPass("refresh") end)
    H.eq(seen[1], false, "the first plan has nothing to carry")
    H.eq(FM.trade.pickAt, env.clock, "the plan's time")
    -- a second plan in the same second still gets a later time: the sniper's trace tells plans apart by it (review
    -- round 6)
    local first = FM.trade.pickAt
    Pass(function() FM.RequestPass("refresh") end)
    H.eq(FM.trade.pickAt, first + 1, "one second later")
    table.remove(seen)
    H.AutoRefresh(FM, true)
    env.clock = env.clock + 60
    FM.R().last = { t = env.clock, fp = {} }
    Pass(function() FM.RequestPass("scan") end)
    H.eq(type(seen[2]), "table", "Auto-refresh on: an automatic plan carries them")
    H.eq(seen[2]["801"].target, 51, "the target")
    H.eq(seen[2]["801"].since, 1234, "the time of its plan")
    H.eq(seen[2]["801"].held, 2, "what you held then")
    H.eq(seen[2]["802"], nil, "a pick without a target is not carried")
    Pass(function() FM.RequestPass("refresh") end)
    H.eq(seen[3], false, "a plan you ask for starts anew")
    Pass(function() FM.RequestPass("scan") end)
    H.eq(type(seen[4]), "table", "the next change of the data, on the same snapshot: carried again")
    FM.GetSettings().tablePicksLock = true
    Pass(function() FM.RequestPass("scan") end)
    Pass(function() FM.RequestPass("open") end)
    H.eq(#seen, 4, "Auto-refresh off: a scan starts none, the rows alone keep the plan")
end)

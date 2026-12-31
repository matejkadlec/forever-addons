-- ForeverFreeMarket trade/calc/Light.lua (FM.LightPass), trade/picks/ (a plan that is held): the plan shown is held and read
-- again after your mail, bags, a purchase or a craft (FRV-768).
-- Rules:
--   * its picks, their order and numbers stay; where their units come from (use yours, in the mail, buy, craft the rest),
--     their steps, Invest, Expected and the summary's numbers are those of now
--   * each pick is what the planner gives with that number set by you (no second copy of the sourcing rules), your
--     frozen, accepted and set picks are as in every plan; what is saved of them does not change, no pick shows as edited
--   * it computes no row and judges no candidate but the plan's picks, those out of scope and, once, those of the rows with
--     units that came or left (FRV-769); no plan is logged
--   * no loader, nothing is refused while it runs; another such trigger and an edit start it again, a pass that starts
--     takes its place and its cause waits for a plan
--   * a new plan follows by one of four rules, and /ffm perf says which (FRV-769): a pick then has fewer units than the plan
--     gave it (c), the plan's picks need more than the budget (g), the budget the plan leaves grew by a pick's share since it
--     was made (r; never by a purchase for a pick), a row outside the plan with units that came or left now is a pick for a
--     free place or beats the weakest pick of the plan's own choice (n)
--   * gold that changes alone (a vendor sale, a repair, a quest reward) is a change of "Bags and bank"
--   * there is a new plan at once where no plan can be held (none, a change waits, other rows, newer data)
--   * what would only make other rows ends no held plan: a vendor or trainer visited, reputation and its turn-ins, a skill-up,
--     an item's late data, the hour
--   * the sniper keeps what it buys again for units that are gone (FRV-739)

local H = require("harness")
local M = require("passmarket")
local W = require("holdings")
local Frames = require("frames")

-- The market with its first plan and the table's files (its picks' steps)
local function Load(bags, more)
    local files = {}
    for i, file in ipairs(W.FILES) do files[i] = file end
    files[#files + 1] = H.MARKET_TABLE
    for _, file in ipairs(more or {}) do files[#files + 1] = file end
    return W.Load(files, bags)
end

local function PickOf(FM, key)
    for _, p in ipairs(FM.trade.picks) do
        if p.key == key then return p end
    end
end

-- A pick's steps as its row and tooltip have them, those that are done in brackets
local function Row(FM, key) return H.Steps(FM, PickOf(FM, key)) end

-- The leather a pick has
local function Leather(FM, key)
    for _, line in ipairs((FM.PickMaterials(PickOf(FM, key)) or { lines = {} }).lines) do
        if line.key == M.LEATHER then return line.have end
    end
end

-- The plan's own picks in their order with their numbers
local function Plan(FM)
    local list = {}
    for _, p in ipairs(FM.trade.picks) do
        if not p.extra then list[#list + 1] = p.key .. " " .. p.kind .. " " .. tostring(p.target or p.amount) end
    end
    return table.concat(list, ", ")
end

-- A value as text, for comparing: numbers to 6 digits, keys sorted
local function Text(value, seen)
    if type(value) == "number" then return string.format("%.6g", value) end
    if type(value) ~= "table" then return tostring(value) end
    seen = seen or {}
    if seen[value] then return "<seen>" end
    seen[value] = true
    local keys, out = {}, {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for i, key in ipairs(keys) do out[i] = tostring(key) .. "=" .. Text(value[key], seen) end
    seen[value] = nil
    return "{" .. table.concat(out, ",") .. "}"
end

-- Your set and frozen picks as they are saved
local function Saved(FM) return Text(FM.R().setPicks) .. Text(FM.R().frozenPicks) end

local function Flag(w, flag) return W.LastPass(w).flags:find(flag, 1, true) ~= nil end

-- The last event read the plan shown again for `why`: the plan of before (Plan and its time), nothing computed but it
local function Held(w, why, plan, at, what)
    local pass = W.LastPass(w)
    H.same({ pass.why, pass.first, Flag(w, "l"), Flag(w, "x") }, { why, 14, true, false }, what .. ": a light pass")
    H.same({ Plan(w.FM), w.FM.trade.pickAt }, { plan, at }, what .. ": the same plan")
end

-- The last event made a new plan
local function New(w, at, what)
    H.eq(w.FM.trade.pickAt ~= at and not Flag(w, "l"), true, what .. ": a new plan")
end

-- The rule the last light pass ended by, its letter; nil: the plan was held, or that pass is not the last but one
local function Rule(w)
    local records = w.FM.TimingRecords()
    for i = #records, 1, -1 do
        if records[i].flags:find("l", 1, true) then return records[i].flags:match("x(%a?)") end
    end
end

-- The last event made a new plan by this rule
local function Renewed(w, at, letter, what)
    New(w, at, what)
    H.eq(Rule(w), letter, what .. ": by its rule")
    local found
    for _, line in ipairs(w.FM.TimingLines()) do found = found or line:find(w.FM.TIMING_BROKE[letter], 1, true) end
    H.eq(found ~= nil, true, what .. ": /ffm perf names it")
end

-- Gold that comes or leaves, as the client tells it
local function Gold(w, n)
    w.gold = w.gold + n
    w.env.FireEvent("PLAYER_MONEY")
    W.Settle(w)
end

---------------------------------------------------------------- what it shows

H.test("light pass: buy X becomes use X from your bags, the picks, their order and numbers stay", function()
    local w = Load()
    local FM = w.FM
    local trade, plan, at, gold = FM.trade, Plan(FM), FM.trade.pickAt, FM.trade.pickGold
    local vest = PickOf(FM, M.VEST)
    local need, invest, expected, budget = trade.pickNeed, vest.invest, vest.expected, trade.pickBudget
    H.same({ Leather(FM, M.VEST), Row(FM, M.VEST) }, { 25, "Buy 65 Item 7392 on the AH  >  Buy 30 Item 2320 at Vendor Vic (Town)"
        .. "  >  Craft 90 Item 2010  >  Craft 30 Item 2002  >  List 30 at 89s 99c for 8h" }, "25 of yours, the rest to buy")

    w.env.clock = w.env.clock + 60
    W.Loot(w, M.LEATHER, 40)
    Held(w, "stock", plan, at, "40 leather looted")
    H.same({ Leather(FM, M.VEST), Row(FM, M.VEST) }, { 65, "Buy 25 Item 7392 on the AH  >  Buy 30 Item 2320 at Vendor Vic (Town)"
        .. "  >  Craft 90 Item 2010  >  Craft 30 Item 2002  >  List 30 at 89s 99c for 8h" }, "40 fewer to buy: 25")
    vest = PickOf(FM, M.VEST)
    H.eq(vest.invest < invest and vest.expected > expected, true, "it needs less gold and brings more")
    H.same({ trade.pickNeed, trade.pickBudget, trade.pickGold }, { need - (invest - vest.invest), budget, gold }, "the summary: as much less")

    w.env.clock = w.env.clock + 60
    W.Mailbox(w, { id = tonumber(M.LEATHER), n = 25, sender = "Bankalt", subject = "for you" })
    Held(w, "mail", plan, at, "25 in the mailbox")
    H.same({ Leather(FM, M.VEST), Row(FM, M.VEST) }, { 90, "Buy 30 Item 2320 at Vendor Vic (Town)  >  Take 25 Item 7392 from the mailbox"
        .. "  >  Craft 90 Item 2010  >  Craft 30 Item 2002  >  List 30 at 89s 99c for 8h" }, "all of its leather is there")
    W.TakeMail(w)
    Held(w, "mail", plan, at, "taken")
    H.same({ Leather(FM, M.VEST), Row(FM, M.VEST):find("Take", 1, true) }, { 90, nil }, "all of it in the bags")

    -- the pick you buy for is accepted, as before: its count and its steps go on, the others are read again
    w.env.clock = w.env.clock + 60
    need = trade.pickNeed
    W.Buy(w, M.LEATHER, 60, 85)
    Held(w, "buy", plan, at, "the leather of the boots bought")
    H.same({ PickOf(FM, M.BOOTS).frozen, trade.pickGold }, { true, gold - 60 * 85 }, "accepted, the gold of now")
    H.eq(trade.pickNeed < need, true, "the plan needs less")
    H.eq(Row(FM, M.BOOTS):find("[Buy the materials]", 1, true) ~= nil, true, Row(FM, M.BOOTS))

    w.env.clock = w.env.clock + 60
    H.eq(W.Craft(w, M.BELT, 2), 2, "(2 belts made)")
    Held(w, "craft", plan, at, "2 belts made")
    H.eq(Row(FM, M.BELT):find("Craft 38 more", 1, true) ~= nil, true, Row(FM, M.BELT))
    H.eq(Leather(FM, M.VEST), 86, "they took 4 leather of the vests'")
end)

H.test("light pass: no pick shows as edited, no new plan is logged, /ffm perf names it", function()
    local w = Load()
    local FM = w.FM
    local plans, wide = #FM.R().plans, Text(FM.R().plans)
    local before = {}
    for _, p in ipairs(FM.trade.picks) do before[p.key] = Text({ p.amount, p.target, p.kind, p.from, p.listPos, p.status, p.extra, p.why }) end
    local judged, Judge = {}, FM.FlipsJudged
    FM.FlipsJudged = function(key)
        judged[#judged + 1] = key or (FM.TradeBusy() and "too early" or "all")
        return Judge(key)
    end
    W.Loot(w, M.LEATHER, 1)
    H.eq(Flag(w, "l"), true, "(a light pass)")
    H.same(judged, { "all" }, "its flips are judged upwards once it is done (FRV-1124)")
    for _, p in ipairs(FM.trade.picks) do
        H.same({ p.amountSet, p.amountNote, p.amountWhy, p.frozen }, {}, p.key .. ": not yours")
        H.eq(FM.PickStatus(p), nil, p.key .. ": no status icon")
        H.eq(Text({ p.amount, p.target, p.kind, p.from, p.listPos, p.status, p.extra, p.why }), before[p.key], p.key .. ": the plan's numbers")
        for _, reason in ipairs(p.reasons) do
            H.eq(tostring(reason[2]):lower():find("you set", 1, true), nil, p.key .. ": " .. tostring(reason[2]))
        end
    end
    H.same({ #FM.R().plans, Text(FM.R().plans) }, { plans, wide }, "the plan log is as it was")
    H.eq(Saved(FM), Text(nil) .. Text(nil), "nothing is set or frozen")
    local found
    for _, line in ipairs(FM.TimingLines()) do found = found or line:find("the plan shown read again", 1, true) end
    H.eq(found ~= nil, true, "/ffm perf says so")
end)

---------------------------------------------------------------- against the planner

-- What only tells a number you set, or belongs to the plan the pick is of
local OWN = {}
for field in ("amountSet amountWant amountNote amountWhy amountEdit amountStep planAmount planInvest pinN ownPrices rate listPos stationWith "
    .. "onlyWith row goalStart wideShare moreGold rank"):gmatch("%S+") do
    OWN[field] = true
end

-- A field of a pick as text; a flip's tooltip says of a number you set that it decides the buy, of the plan's what does
local function Field(p, field)
    return (Text(p[field]):gsub("The number you set decides the buy", "The buy is every cheap unit under the listing that stays"))
end

-- Before each light pass: the plan's picks as picks you set (w.asked), for what the planner makes of them after it
local function Watch(w)
    local FM = w.FM
    local Light = FM.LightPass
    FM.LightPass = function(...)
        local trade = FM.trade
        w.asked = nil
        if FM.LightStands() then
            local place, set, frozen, own, plan = {}, {}, FM.FrozenPickList(), {}, {}
            for i, p in ipairs(trade.picks) do place[p.key] = i end
            for _, e in ipairs(FM.SetPickList()) do
                if place[e.key] then
                    e.pos = e.extra and e.pos or place[e.key]
                    set[#set + 1] = e
                end
                own[e.key] = true
            end
            for _, e in ipairs(frozen) do
                e.pos = place[e.key] or e.pos
                own[e.key] = true
            end
            for i, p in ipairs(trade.picks) do
                if not p.extra then
                    plan[#plan + 1] = { key = p.key, kind = p.kind, amount = p.amount }
                    if not own[p.key] and p.kind ~= "stock" then
                        local e = FM.PlanPin(p, i, trade.pickNow)
                        e.pin, e.was = nil, nil -- your number, no pin
                        set[#set + 1] = e
                    end
                end
            end
            table.sort(set, function(a, b) return a.pos < b.pos end)
            w.asked = { plan = plan, saved = Saved(FM), ctx = { sources = trade.rowsOf.sources, carry = trade.pickCarry, set = set,
                frozen = frozen, removed = trade.pickRemoved, beforePicks = false, dynamic = trade.pickDynamic == true,
                slots = trade.pickSlots, countWhy = trade.pickCountWhy, minSlots = trade.pickMinSlots, formula = trade.pickFormula } }
        end
        return Light(...)
    end
end

-- The plan after a light pass is what the planner gives with its picks set by you
local function Same(w, what)
    local FM, asked, trade = w.FM, w.asked, w.FM.trade
    local r = FM.R()
    H.eq(Saved(FM), asked.saved, what .. ": your set and frozen picks as they were saved")
    local ctx, out = asked.ctx, {}
    ctx.now, ctx.nowMinutes, ctx.view = trade.pickNow, trade.nowMinutes, FM.FpView(r.last)
    for key, value in pairs(trade) do
        if type(key) == "string" and not key:find("^pick") then out[key] = value end
    end
    -- (what a plan writes: its log, the dips it waits for)
    local plans, dips, done = {}, r.dipWaits, nil
    for i, line in ipairs(r.plans or {}) do plans[i] = line end
    r.dipWaits = nil
    FM.ComputePicks(out, ctx, function(err) done = err or true end)
    M.Settle(FM, w.env)
    r.plans, r.dipWaits = plans, dips
    H.eq(done, true, what .. ": (the planner ran)")
    local with = {}
    for _, p in ipairs(out.picks) do with[p.key] = p end
    for i, was in ipairs(asked.plan) do
        local p, q = trade.picks[i], with[was.key]
        H.same({ p.key, p.kind, p.amount, p.extra }, { was.key, was.kind, was.amount }, what .. ": its pick " .. i)
        -- (a Stock pick takes no number: the planner gives it what you hold by now)
        if p.kind ~= "stock" or q and q.amount == p.amount then
            local fields = {}
            for field in pairs(p) do fields[field] = true end
            for field in pairs(q) do fields[field] = true end
            for field in pairs(fields) do
                if not OWN[field] and not (field == "amount" and p.kind == "learn") then
                    H.eq(Field(p, field), Field(q, field), what .. ": " .. p.key .. "." .. field)
                end
            end
        end
    end
end

-- The markets of the random events: what is in the bags at first, what you did with the plan before them
local MARKETS = {
    { seed = 1 },
    { seed = 6, bags = { [M.HAT] = 20 } }, -- a Stock pick
    { seed = 2, picks = 5 }, -- a flip and a vendor resell in the plan
    { seed = 3, yours = function(FM)
        H.eq(FM.SetPickAmount(M.VEST, 20), true, "(20 vests set)")
        FM.FreezePick(M.BELT)
        H.eq(PickOf(FM, M.BELT).frozen, true, "(the belts frozen)")
    end },
}

for _, market in ipairs(MARKETS) do
    H.test("light pass: after random events it is what the planner gives with the plan's numbers set, market " .. market.seed, function()
        local w = W.Load(nil, market.bags)
        local FM = w.FM
        if market.picks then
            FM.GetSettings().tablePicksDynamic, FM.GetSettings().tableInvestPicks = false, market.picks
            FM.RequestPass("refresh")
            W.Settle(w)
            H.same({ PickOf(FM, M.CLOTH).kind, PickOf(FM, M.CLOTH).extra, PickOf(FM, M.SPICE).kind, PickOf(FM, M.SPICE).extra },
                { "flip", nil, "vendor", nil }, "(a flip and a vendor resell in the plan)")
        end
        if market.yours then market.yours(FM) end
        Watch(w)
        local next, light = W.Random(market.seed), 0
        for i = 1, 18 do
            local event, wait = W.Event(next), next(20) * 60
            local what = string.format("event %d (%s)", i, event[1])
            w.env.clock = w.env.clock + wait
            if i % 3 == 0 then -- (beside it: what only other rows would be made of)
                local aside = W.ASIDE[(market.seed + i / 3) % #W.ASIDE + 1]
                aside[2](w)
                what = what .. " after " .. aside[1]
            end
            local at = FM.trade.pickAt
            w.asked = nil
            event[2](w)
            if w.asked and FM.trade.pickAt == at then
                light = light + 1
                Same(w, what)
            end
        end
        H.eq(light >= 9, true, "light passes: " .. light)
    end)
end

---------------------------------------------------------------- what it computes

H.test("light pass: no row step runs, no candidate but the plan's picks, those out of scope and the rows whose units changed is judged", function()
    local w = Load()
    local FM = w.FM
    local first = W.LastPass(w).record
    local shown = {}
    for _, p in ipairs(FM.trade.picks) do shown[p.key] = true end
    -- every other row tells when the planner looks into it (which recipe makes a crafting station is asked of each)
    local others, reading, read = 0, false, {}
    local compute = FM.ComputePicks
    FM.ComputePicks = function(out, ctx, done)
        reading = ctx.light ~= nil
        return compute(out, ctx, function(...)
            reading = false
            return done(...)
        end)
    end
    for _, field in ipairs({ "crafts", "learn", "vendor", "flips" }) do
        for _, row in ipairs(FM.trade[field] or {}) do
            if not shown[row.key] and not getmetatable(row) then
                others = others + 1
                local real = {}
                for name, value in pairs(row) do real[name] = value end
                for name in pairs(real) do row[name] = nil end
                row.key = real.key
                setmetatable(row, { __index = function(_, name)
                    if reading and name ~= "craft" and name ~= "variants" then read[#read + 1] = real.key .. "." .. tostring(name) end
                    return real[name]
                end })
            end
        end
    end
    H.eq(others > 0, true, "(rows no pick is of)")
    local plan, at, rows = Plan(FM), FM.trade.pickAt, FM.trade.crafts
    for _, key in ipairs({ M.LEATHER, M.CLOTH }) do
        read = {}
        W.Loot(w, key, 10)
        for _, field in ipairs(read) do
            local of, uses = field:match("^[^.]+"), false
            for _, row in ipairs(rows) do
                for _, g in ipairs(row.key == of and row.craft.reagents or {}) do uses = uses or g.key == key end
            end
            H.eq(uses or of == key, true, field .. " was read for units of " .. key)
        end
        Held(w, "stock", plan, at, "10 of " .. key .. " looted")
        H.eq(FM.trade.crafts, rows, "the rows shown")
        local record = W.LastPass(w).record
        H.eq((record.count.evals or 0) < first.count.evals, true,
            "judged: " .. tostring(record.count.evals) .. " of " .. tostring(first.count.evals))
    end
    w.gold = w.gold - 100
    read = {}
    w.env.FireEvent("PLAYER_MONEY")
    W.Settle(w)
    H.eq(table.concat(read, " "), "", "no units changed: no other row is read")
    Held(w, "stock", plan, at, "a small repair")
end)

---------------------------------------------------------------- while it runs

-- The market with frames, one piece of the planner's work each; w.To(): until the light pass has begun and stopped once
local function Framed()
    local w = Load()
    local FM, env = w.FM, w.env
    Frames(env, 0.05)
    env.AllFrames()
    FM.FRAME_BUDGET = { loader = 0, quiet = 0 }
    env.Frame()
    w.starts, w.plans = 0, 0
    local compute = FM.ComputePicks
    FM.ComputePicks = function(out, ctx, done)
        if ctx.light then w.starts = w.starts + 1 else w.plans = w.plans + 1 end
        return compute(out, ctx, done)
    end
    -- units in the bags as the AddOn has read them, their trigger not asked yet
    function w.Put(key, n)
        w.bags[tonumber(key)] = (w.bags[tonumber(key)] or 0) + n
        w.Rebuild()
        FM.BagIndex(true)
        FM.stockVersion = (FM.stockVersion or 0) + 1
    end
    function w.End()
        env.AllFrames()
        H.same({ FM.LightBusy(), FM.TradeBusy(), FM.trade.err }, { false, false, nil }, "it ran through")
    end
    return w
end

H.test("light pass: no loader and nothing refused over its frames, the plan stays until it is done", function()
    local w = Framed()
    local FM, env = w.FM, w.env
    local picks, frames = FM.trade.picks, 0
    w.Put(M.LEATHER, 40)
    H.eq(FM.RequestPass("stock"), true, "asked")
    while FM.LightBusy() do
        frames = frames + 1
        H.same({ FM.TradeBusy(), FM.PlanPending(), FM.TableBusyOf("picks"), FM.TableBusyOf("latest"), FM.trade.picks == picks },
            { false, false, nil, nil, true }, "frame " .. frames .. ": the plan shows, nothing covers it")
        env.Frame()
    end
    H.eq(frames >= 3, true, "over frames: " .. frames)
    H.eq(Leather(FM, M.VEST), 65, "then what is in the bags")
    H.same({ w.starts, w.plans }, { 1, 0 }, "once")
end)

H.test("light pass: another trigger, and an edit, while it runs start it again", function()
    local w = Framed()
    local FM, env = w.FM, w.env
    local done = {}
    w.Put(M.LEATHER, 10)
    FM.RequestPass("stock", function() done[#done + 1] = "stock" end)
    env.Frame()
    w.Put(M.LEATHER, 30)
    FM.RequestPass("mail", function() done[#done + 1] = "mail" end)
    H.eq(FM.LightBusy(), true, "(it runs)")
    w.End()
    H.same({ w.starts, w.plans, table.concat(done, " ") }, { 2, 0, "stock mail" }, "the second one has both")
    H.eq(Leather(FM, M.VEST), 65, "all of the leather")

    w.starts = 0
    w.Put(M.LEATHER, 5)
    FM.RequestPass("stock")
    env.Frame()
    H.eq(FM.SetPickAmount(M.VEST, 20), true, "an amount typed meanwhile is taken")
    w.End()
    H.same({ w.starts, PickOf(FM, M.VEST).amountSet, PickOf(FM, M.VEST).amount }, { 2, true, 20 }, "it read the plan with your number")
    H.eq(FM.SetPickEntry(M.VEST).n, 20, "which is saved")
end)

H.test("light pass: a pass that starts takes its place, its cause waits until a plan has read it", function()
    local w = Framed()
    local FM, env = w.FM, w.env
    local done = 0
    w.Put(M.LEATHER, 40)
    FM.RequestPass("stock", function() done = done + 1 end)
    env.Frame()
    local at = FM.trade.pickAt
    env.clock = env.clock + 60
    FM.RequestPass("refresh")
    H.eq(FM.LightBusy(), false, "it is given up")
    H.eq(FM.TimingLast("pass").flags:match("lx%a?"), "lxo", "its record says that it gave way, not that it needed a new plan (FRV-772)")
    w.End()
    H.same({ w.plans, done, FM.trade.pickAt > at }, { 1, 1, true }, "Refresh: a new plan, what was to run after it ran")
    H.eq(Leather(FM, M.VEST), 65, "with the leather")
    H.eq(FM.PassDue(), nil, "nothing is owed")

    -- a pass that makes no plan does not read them for it: its cause is owed until the changes settled after that pass
    w.plans = 0
    w.Put(M.LEATHER, 5)
    FM.RequestPass("stock")
    env.Frame()
    FM.RequestPass("late")
    H.same({ FM.LightBusy(), FM.PassDue() }, { false, "stock" }, "given up for new rows, its cause is owed")
    while FM.TradeBusy() do env.Frame() end
    H.same({ w.plans, FM.PassDue(), Leather(FM, M.VEST) }, { 0, "stock", 65 }, "the new rows are there, the plan is as it was")
    w.End()
    H.same({ w.plans, FM.PassDue(), Leather(FM, M.VEST) }, { 1, nil, 70 }, "then a plan on them")
end)

---------------------------------------------------------------- what is beside it

H.test("light pass: a vendor, a trainer, reputation, turn-ins, a skill-up, late item data and the hour end no held plan", function()
    local w = Load()
    local FM = w.FM
    local plan, at, rows = Plan(FM), FM.trade.pickAt, FM.trade.crafts
    for _, aside in ipairs(W.ASIDE) do
        W.Loot(w, M.CLOTH, 1)
        w.env.clock = w.env.clock + 60
        aside[2](w)
        H.eq(FM.RowsStand(FM.trade, FM.Now(), "stock"), false, "(" .. aside[1] .. ": a pass would make the rows anew)")
        W.Loot(w, M.LEATHER, 1)
        H.same({ Flag(w, "l"), Flag(w, "x"), Plan(FM), FM.trade.pickAt }, { true, false, plan, at }, aside[1] .. ": the plan is held")
        H.eq(FM.sources ~= nil, true, aside[1] .. ": the recipes are there")
    end
    H.eq(Leather(FM, M.VEST), 32, "read again each time")
    H.eq(FM.trade.crafts, rows, "on the rows of the plan")
    -- the plan that then is needed computes the rows anew
    w.gold = 20000
    W.Loot(w, M.CLOTH, 1)
    New(w, at, "too little gold")
    H.eq(W.LastPass(w).first, 1, "with everything")
end)

H.test("light pass: the sniper keeps what it buys again for units that are gone, and no more once they are back", function()
    local w = Load(nil, { "scan/SearchQueue.lua", "scan/sniper/" })
    local FM = w.FM
    FM.ahOpen = true
    local leather
    for _, b in ipairs(FM.PickBuysLeft(PickOf(FM, M.VEST))) do
        if b.key == M.LEATHER then leather = b.ah end
    end
    H.eq(leather, 65, "(the vests buy 65 leather)")
    H.eq(FM.SnipeFromTable(M.LEATHER, 90, leather, "add", { pick = M.VEST, at = FM.trade.pickAt }), true, "sniped for them")
    H.eq(PickOf(FM, M.VEST).frozen, nil, "(no accepted pick)")
    local function Limit() return FM.SnipeSaved(M.LEATHER).n end
    H.eq(Limit(), 65, "its limit")
    local plan, at = Plan(FM), FM.trade.pickAt
    w.env.clock = w.env.clock + 60
    W.Loot(w, M.LEATHER, -20)
    Held(w, "stock", plan, at, "20 leather gone")
    H.eq(Leather(FM, M.VEST), 5, "the vests use the 5 left")
    H.eq(Limit(), 85, "the sniper buys the 20 again")
    W.Loot(w, M.CLOTH, 1)
    H.eq(Limit(), 85, "and still after another light pass")
    W.Loot(w, M.LEATHER, 20)
    Held(w, "stock", plan, at, "they are back")
    H.eq(Limit(), 65, "no more once they are back")
end)

---------------------------------------------------------------- where the plan cannot be held

H.test("light pass: a new plan follows when a pick then has fewer units than the plan gave it", function()
    -- a Stock pick of 20 hats, 15 of them gone
    local w = Load({ [M.HAT] = 20 })
    local FM = w.FM
    H.same({ PickOf(FM, M.HAT).kind, PickOf(FM, M.HAT).amount }, { "stock", 20 }, "(the hats you hold)")
    local at = FM.trade.pickAt
    w.env.clock = w.env.clock + 60
    W.Loot(w, M.HAT, -15)
    New(w, at, "15 hats gone")
    H.eq((PickOf(FM, M.HAT) or {}).amount ~= 20, true, "no 20 hats any more")
    local flags = {}
    for _, record in ipairs(FM.TimingRecords("pass")) do flags[#flags + 1] = record.flags end
    H.eq(table.concat(flags, " "):find("lx", 1, true) ~= nil, true, "the light pass before it says that it ended so: " .. table.concat(flags, " "))
end)

H.test("light pass: a new plan follows when the plan's picks need more than the budget", function()
    local w = Load()
    local FM = w.FM
    local plan, at = Plan(FM), FM.trade.pickAt
    w.env.clock = w.env.clock + 60
    w.gold = 32000 -- (enough: 28100 of a budget of 28800)
    W.Loot(w, M.CLOTH, 1)
    Held(w, "stock", plan, at, "less gold, still enough")
    w.gold = 20000
    W.Loot(w, M.CLOTH, 1)
    New(w, at, "too little")
    H.eq(FM.trade.pickNeed <= FM.trade.pickBudget, true, "one within it")
end)

H.test("light pass: gold that makes room for another pick gives a new plan, what you buy for a pick never", function()
    local w = Load()
    local FM = w.FM
    local trade, plan, at = FM.trade, Plan(FM), FM.trade.pickAt
    local share = trade.pickBudget / trade.pickSlots
    local part = trade.pickBudget / trade.pickGold -- (the Invest share)
    w.env.clock = w.env.clock + 60
    -- sales collected at the mailbox: not enough for a pick, then enough together
    W.Mailbox(w, { money = math.floor(0.6 * share / part), subject = "Auction successful" })
    W.TakeMail(w)
    Held(w, "mail", plan, at, "gold for half a pick")
    W.Mailbox(w, { money = math.floor(0.6 * share / part), subject = "Auction successful" })
    H.same({ Plan(FM), FM.trade.pickAt }, { plan, at }, "in the mailbox it is not yours yet")
    W.TakeMail(w)
    Renewed(w, at, "r", "with what came before it is a pick's share")
    -- the plan that has it: the same gold is no room again, more loot that needs no gold neither
    plan, at = Plan(FM), FM.trade.pickAt
    w.env.clock = w.env.clock + 60
    Gold(w, 1000)
    Held(w, "stock", plan, at, "a quest reward")
    Gold(w, math.floor(1.1 * FM.trade.pickBudget / FM.trade.pickSlots / part))
    Renewed(w, at, "r", "a big one")

    -- every purchase the plan still names, at its price: the need falls by all of it, the budget by a part
    w = Load()
    FM = w.FM
    FM.GetSettings().tableInvestPct = 40
    FM.RequestPass("refresh")
    W.Settle(w)
    plan, at = Plan(FM), FM.trade.pickAt
    H.eq(FM.trade.pickNeed > 0, true, "(it buys)")
    local bought, need = 0, FM.trade.pickNeed
    for _, p in ipairs(FM.trade.picks) do
        for _, b in ipairs(not p.extra and FM.PickBuysLeft(p) or {}) do
            if (b.ah or 0) > 0 then
                local unit = FM.FpView(FM.R().last).Get(b.key).ladder[1][1]
                bought = bought + b.ah * unit
                W.Buy(w, b.key, b.ah, unit)
                H.same({ FM.trade.pickAt, W.LastPass(w).why, Rule(w) }, { at, "buy" }, b.ah .. " x " .. b.key .. " bought")
            end
        end
    end
    H.eq(bought > 0 and FM.trade.pickNeed < need, true, "bought for " .. bought .. ", the plan needs less")
    -- at a vendor: no purchase log has it, the gold and the need fall together
    plan, at = Plan(FM), FM.trade.pickAt
    W.Loot(w, M.THREAD, 60)
    w.gold = w.gold - 60 * 100
    w.env.FireEvent("PLAYER_MONEY")
    W.Settle(w)
    H.same({ Plan(FM), FM.trade.pickAt }, { plan, at }, "thread bought at a vendor")
end)

H.test("light pass: something new to sell or make gives a new plan with it, a little more of a pick's material does not", function()
    local w = Load()
    local FM = w.FM
    local plan, at = Plan(FM), FM.trade.pickAt
    H.eq(PickOf(FM, M.HAT) == nil or PickOf(FM, M.HAT).extra == true, true, "(no hats in the plan)")
    w.env.clock = w.env.clock + 60
    W.Loot(w, M.CURED, 2)
    Held(w, "stock", plan, at, "2 looted units of a pick's material")
    W.Mailbox(w, { id = tonumber(M.HAT), n = 30, sender = "Bankalt", subject = "for you" })
    Renewed(w, at, "n", "30 hats from an alt")
    local hats = PickOf(FM, M.HAT)
    H.same({ hats.extra, hats.kind, hats.amount }, { nil, "stock", 30 }, "they are in the plan")
    H.eq(Row(FM, M.HAT):lower():find("list your 30", 1, true) ~= nil, true, Row(FM, M.HAT))
    -- the rest of what you do with them: held again
    plan, at = Plan(FM), FM.trade.pickAt
    w.env.clock = w.env.clock + 60
    W.TakeMail(w)
    Held(w, "mail", plan, at, "taken out")
end)

H.test("light pass: gold alone is a change of your bags and bank, settled like units", function()
    local w = Load()
    local FM, env = w.FM, w.env
    local plan, at, gold, budget = Plan(FM), FM.trade.pickAt, FM.trade.pickGold, FM.trade.pickBudget
    env.FireEvent("PLAYER_MONEY") -- (the session's first look at your gold)
    env.clock = env.clock + 60
    Gold(w, -5000)
    Held(w, "stock", plan, at, "a repair")
    H.same({ FM.trade.pickGold, FM.trade.pickBudget < budget }, { gold - 5000, true }, "the summary line of now")
    local function Passes() return #FM.TimingRecords() end
    local n = Passes()
    env.clock = env.clock + 60
    for _ = 1, 5 do -- a merchant's window: many sales
        w.gold = w.gold + 700
        env.FireEvent("PLAYER_MONEY")
    end
    W.Settle(w)
    H.same({ Passes(), FM.trade.pickGold }, { n + 1, gold - 1500 }, "a burst is one pass")
    env.FireEvent("PLAYER_MONEY")
    W.Settle(w)
    H.eq(Passes(), n + 1, "the same gold is no change")
    -- what a purchase, a post or a mail explains has its own trigger
    FM.ahOpen = true
    Gold(w, -300)
    FM.ahOpen = false
    H.eq(Passes(), n + 1, "at the Auction House")
    FM.GetSettings().tableAutoMail = false
    env.FireEvent("MAIL_SHOW")
    Gold(w, -30)
    H.eq(Passes(), n + 1, "postage")
    env.FireEvent("MAIL_CLOSED")
    env.clock = env.clock + 60
    W.Settle(w)
    -- in a fight it waits for its end
    n = Passes()
    env.InCombatLockdown = function() return true end
    Gold(w, 40)
    H.eq(Passes(), n, "gold looted in a fight")
    env.InCombatLockdown = function() return false end
    env.FireEvent("PLAYER_REGEN_ENABLED")
    W.Settle(w)
    H.eq(Passes(), n + 1, "once it is over")
    -- not ticked: nothing, and nothing waits
    FM.GetSettings().tableAutoStock = false
    Gold(w, 5000)
    H.same({ Passes(), FM.PlanWaits() }, { n + 1 }, "not ticked")
end)

H.test("light pass: over random sessions a held plan has every number and fits the budget, a new one says its rule", function()
    local rules = {}
    for seed = 11, 16 do
        local w = W.Load(nil, seed % 2 == 0 and { [M.HAT] = 12 } or nil)
        local FM, next, held = w.FM, W.Random(seed), 0
        for i = 1, 16 do
            local event = W.Event(next)
            if i % 4 == 0 then
                local n = next(12) * (next(2) == 1 and 15000 or -9000)
                event = { "gold " .. n, function() Gold(w, math.max(n, 5000 - w.gold)) end }
            elseif i % 7 == 0 then
                event = { "hats from an alt", function() W.Mailbox(w, { id = tonumber(M.HAT), n = next(30), sender = "Bankalt", subject = "for you" }) end }
            end
            w.env.clock = w.env.clock + next(20) * 60
            local trade, was = FM.trade, {}
            for _, p in ipairs(trade.picks) do
                if not p.extra then was[#was + 1] = { p.key, p.kind, p.amount, p } end
            end
            local at, unused, mark = trade.pickAt, trade.pickUnused, #FM.db.timings
            event[2](w)
            local what = string.format("seed %d, event %d (%s)", seed, i, event[1])
            local records = FM.TimingRecords()
            local light = nil
            for k = mark + 1, #records do
                if records[k].flags:find("l", 1, true) then light = records[k] end
            end
            if light and FM.trade.pickAt == at then
                held = held + 1
                trade = FM.trade
                H.eq(light.flags:find("x", 1, true), nil, what .. ": held")
                for k, p in ipairs(was) do
                    local q = trade.picks[k]
                    H.same({ q.key, q.kind, q.amount }, { p[1], p[2], p[3] }, what .. ": pick " .. k)
                end
                local own = 0
                for _, p in ipairs(trade.picks) do
                    if not p.extra and not p.frozen and not p.done then own = own + (p.invest or 0) end
                end
                H.eq(own <= 0.5 or trade.pickNeed <= trade.pickBudget + 0.5, true, what .. ": it fits the budget")
                local spent = FM.SpentSince(unused.now)
                local budget = FM.PicksBudget(trade.pickGold + spent).budget
                H.eq(budget - trade.pickNeed - spent - unused.left < math.max(1, unused.share), true, what .. ": no room for a pick")
            elseif light then
                local letter = light.flags:match("x(%a?)")
                H.eq(FM.TIMING_BROKE[letter] ~= nil, true, what .. ": a new plan by a rule: " .. light.flags)
                rules[letter] = (rules[letter] or 0) + 1
            end
        end
        H.eq(held >= 5, true, "held in seed " .. seed .. ": " .. held)
    end
    H.eq(rules.r ~= nil and rules.n ~= nil and (rules.c or rules.g) ~= nil, true,
        string.format("the rules met: c %s, g %s, r %s, n %s", tostring(rules.c), tostring(rules.g), tostring(rules.r), tostring(rules.n)))
end)

H.test("light pass: no plan to hold, a change that waits or other rows: a new plan at once", function()
    local w = Load()
    local FM = w.FM
    local at
    local function Event(what, light)
        at = FM.trade.pickAt
        w.env.clock = w.env.clock + 60
        W.Loot(w, M.CLOTH, 1)
        New(w, at, what)
        H.eq(W.LastPass(w).record.light, light, what .. ": its record says why (FRV-866)")
        H.eq(FM.TIMING_LIGHT[light] ~= nil, true, light .. ": in words")
        W.Loot(w, M.CLOTH, 1)
        H.eq(Flag(w, "l"), true, what .. ": then that one is held")
    end
    FM.GetSettings().tableProfitPct = 12 -- ("Filters changed" would plan with it at once)
    Event("a setting changed since the plan", "waits")
    H.eq(FM.PlanWaits(), nil, "which has it now")
    w.env.clock = w.env.clock + 60
    FM.RequestPass("open")
    W.Settle(w)
    Event("rows made since the plan", "rows")
    FM.dataVersion = FM.dataVersion + 1
    Event("newer data of the market", "market")
    FM.GetSettings().tableCircPct = 40
    Event("a setting the rows are made with", "waits") -- (the plan has to read it too: that is asked first)
    for _, p in ipairs(FM.trade.picks) do p.extra = true end
    Event("a plan without a pick", "plan")
end)

H.test("light pass: Auto-refresh off or its trigger not ticked: nothing is read", function()
    for _, key in ipairs({ "tablePicksLock", "tableAutoStock" }) do
        local w = Load()
        local FM = w.FM
        FM.GetSettings()[key] = key == "tablePicksLock"
        local picks = FM.trade.picks
        w.env.clock = w.env.clock + 60
        W.Loot(w, M.LEATHER, 40)
        H.same({ FM.trade.picks == picks, FM.LightBusy() }, { true, false }, key)
    end
end)

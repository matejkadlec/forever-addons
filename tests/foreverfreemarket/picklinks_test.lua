-- ForeverFreeMarket trade/PickLinks.lua, trade/picks/, ui/table/*.lua: one pick of the plan makes what another needs (FRV-722).
-- Rules:
--   * linked, the two stay two picks; the one that needs the units takes them before it buys any, whichever comes first
--     in the plan, and buys only the rest: its buy step, its Invest, the sniper's units and the tooltip's line
--   * the maker keeps them ("keep 1 for pick #2 (...)  >  list 0") and lists the rest; its Expected counts them at what
--     they would have cost the other on the AH
--   * the plan's totals count each unit once, and the plan being made spends the gold saved on its other picks
--   * units made already count too (a completed maker, also once it left the plan), less those posted or gone from the bags
--   * a frozen pick's plan stays as it is; a link only lowers what it still costs
--   * what a pick's crafts used is never bought again, and is the maker's only when that had it by then
--   * a maker on cooldown gives what it has and one cast while it is ready; a hidden maker, one out of scope, one whose
--     units are listed or that waits for a better price than they save gives none
--   * two picks that need each other's item never wait for each other
-- What the craft queue does with linked picks is craftqueue_test.lua's.
local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Cost.lua", "trade/Places.lua",
    "trade/Week.lua", "trade/calc/", "trade/Crafts.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local G = 10000
local MAT, SALT, LEGS, HIDE, CURED, BELT = "900", "201", "202", "203", "204", "205"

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

local PRICE = { [MAT] = 1000, [SALT] = 10000, [LEGS] = 60000, [HIDE] = 30000, [CURED] = 20000, [BELT] = 50000 }
local function Craft(key, parts)
    local cost, list = 0, {}
    for i, part in ipairs(parts) do
        cost = cost + part[2] * PRICE[part[1]]
        list[i] = { key = part[1], n = part[2], unit = PRICE[part[1]], src = "ah" }
    end
    return { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking", skillNow = 150 },
        learned = true, sell = PRICE[key], usual = PRICE[key], cost = cost, profit = PRICE[key] * 0.95 - cost, qty = 50, own = 0,
        sold12 = 43 / 2, parts = list }
end

local function World(amounts, opt)
    opt = opt or {}
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    H.ListsAtRow(FM) -- (how a plan is made, not the price rule: FRV-1022)
    H.SoldBefore(FM) -- batches larger than a first one (FRV-956)
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tablePicksFormula = false, "ppg"
    s.tableInvestManual, s.tableInvestPctOn, s.tableInvestAmount, s.tableInvestPicks = true, false, opt.budget or 100 * G, 5
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 200 * G end
    local w = { FM = FM, env = env, bags = opt.bags or {} }
    FM.Owned = function(key) local n = w.bags[key] or 0 return n, n, n, n end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.IsFavorite = function() return false end
    FM.SuffixUnknown = function() return false end
    for key in pairs(PRICE) do FM.R().items[key] = { d = Records(27) } FM.R().names[key] = "Item " .. key end
    FM.CraftedSince = function(key, since, sure, own)
        local n = 0
        for _, line in ipairs(FM.R().crafts or {}) do
            local t, k, q, runs = line:match("^(%d+),([^,]+),(%d+),(%d+)")
            if k == key and tonumber(t) >= since then
                local part = own and FM.OwnCrafts(key, tonumber(t), FM.PlayerName(), tonumber(runs)) or tonumber(runs)
                n = n + (sure and part * sure or tonumber(q) * part / runs)
            end
        end
        return n
    end
    local VIEW = { Get = function(key) return { ladder = { { PRICE[key], key == MAT and 100000 or 50 } }, qty = 50, own = 0 } end }
    w.view = VIEW
    w.rows = { crafts = { Craft(SALT, { { MAT, 1 } }), Craft(LEGS, { { SALT, 2 }, { MAT, 1 } }), Craft(HIDE, { { SALT, 1 } }) } }
    if opt.rows then opt.rows(w.rows.crafts) end
    FM.sources = { profs = {}, byKey = {} }
    for _, row in ipairs(w.rows.crafts) do FM.sources.byKey[row.key] = row.craft end
    FM.Sources = function() return FM.sources end
    local busy, moment = FM.TradeBusy, FM.PlanMoment
    function w.Plan()
        local out, start = {}, env.clock
        for k, v in pairs(w.rows) do out[k] = v end
        FM.TradeBusy, FM.PlanMoment = function() return true end, function() return start end
        local frozen, _
        frozen, _, out.pickSpent = FM.KeptFrozenPicks()
        FM.ComputePicks(out, { view = VIEW, sources = FM.sources, now = start, nowMinutes = math.floor((start - FM.EPOCH) / 60),
            frozen = frozen, set = FM.KeptSetPicks() }, function() out.done = true end)
        env.FlushTimers()
        FM.TradeBusy, FM.PlanMoment = busy, moment
        H.eq(out.done, true, "the pass finished")
        FM.trade = out
        out.t, out.pickAt, out.pickT = env.clock, env.clock, env.clock
        FM.R().last = { t = env.clock, fp = {} }
        return out
    end
    local replan, picksNow = FM.ReplanPicks, FM.PicksNow
    FM.ReplanPicks = function(edited, v, ...) return replan(edited, v or VIEW, ...) end
    -- (the amounts that follow the AH ask without a view: the plan's own, as old as the plan)
    FM.PicksNow = function(trade, v) return picksNow(trade, v or { t = trade.t, Get = function(key) return VIEW.Get(key) end }) end
    function w.Pick(key)
        for _, p in ipairs(FM.trade.picks) do if p.key == key then return p end end
    end
    function w.Steps(key) return H.Steps(FM, w.Pick(key)) end
    function w.Buy(key, n) FM.LogPurchase(key, n, n * 1000) w.bags[key] = (w.bags[key] or 0) + n env.FlushTimers() end
    -- crafts of a recipe until n units are made, with the craft log's line as trade/Crafts.lua writes it (the units of each
    -- material the batch took)
    function w.Craft(key, n)
        local r, mats, crafts = FM.R(), {}, n
        r.crafts = r.crafts or {}
        for _, row in ipairs(w.recipes or w.rows.crafts) do
            if row.key == key then
                crafts = math.ceil(n / (row.craft and row.craft.makes or 1))
                n = crafts * (row.craft and row.craft.makes or 1)
                for i, p in ipairs(row.parts) do
                    mats[i] = string.format("%s:%d:%d:%d", p.key, p.n * crafts, p.n * crafts * PRICE[p.key], w.bags[p.key] or 0)
                    w.bags[p.key] = (w.bags[p.key] or 0) - p.n * crafts
                end
            end
        end
        r.crafts[#r.crafts + 1] = string.format("%d,%s,%d,%d,%s,1,%s", env.clock, key, n, crafts, FM.PlayerName(), table.concat(mats, "/"))
        w.bags[key] = (w.bags[key] or 0) + n
        FM.PickCrafted(key, env.clock)
        env.FlushTimers()
    end
    function w.Post(key, n)
        local posts = FM.R().posts
        posts[#posts + 1] = table.concat({ FM.Stamp(env.clock), FM.PlayerName(), key, B(n), B(PRICE[key]) }, ",")
        w.bags[key] = (w.bags[key] or 0) - n
        FM.PickPosted(key)
        env.FlushTimers()
    end
    -- what a pick costs and brings as the table shows it, beside its own plan's numbers
    function w.Money(key)
        local p = w.Pick(key)
        return FM.PickInvest(p), p.invest, FM.PickExpected(p), p.expected
    end
    function w.Left(key, item)
        for _, b in ipairs(FM.PickBuysLeft(w.Pick(key))) do if b.key == item then return b.ah end end
        return nil
    end
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    env.IsShiftKeyDown = function() return false end
    FM.TableSelectTab("picks")
    w.Plan()
    env.clock = env.clock + 60
    for _, a in ipairs(amounts or {}) do H.same({ FM.SetPickAmount(a[1], a[2]) }, { true }, "the amount of " .. a[1]) end
    return w
end

-- The crafts of the world: only the maker and one pick that needs it
local function Two(rows) rows[3] = nil end
local function Near(a, b, what) if math.abs(a - b) > 0.6 then error(string.format("%s: expected %s, got %s", what, b, a), 2) end end
-- The plan's totals as its picks' numbers add up, each unit once
local function Totals(w, what)
    local FM, need, expected = w.FM, 0, 0
    for _, p in ipairs(FM.trade.picks) do
        if not p.extra and not p.done then
            need, expected = need + (p.frozen and p.frozenNeed or p.invest), expected + FM.PickExpected(p)
            for _, l in ipairs((FM.LinksOf(p))) do
                if not l.stock then need = need - l.n * l.price end
            end
            for key, n in pairs(p.frozen and p.frozenSpent or {}) do need = need + math.min(n, FM.LinkedUnits(p, key)) * PRICE[key] end
            for _, e in ipairs(FM.PickLost(p)) do need = need + e.n * e.unit end -- what it buys again (FRV-739)
        end
    end
    Near(FM.trade.pickNeed, need, what .. ": the gold it needs")
    Near(FM.trade.pickExpected, expected, what .. ": its Expected")
end

-- Picks by hand for FM.PickLinks: key, kind, what it lists and what it buys { { key, units, cost } }
local function Pick(now, key, list, buys, more)
    local p = { key = key, kind = "craft", planAt = now, since = now, target = list, made = list, listUnits = list, listAt = 10000,
        unitProfit = 9000, unitCost = 500, invest = 0, expected = 1000, deposit = 10, conf = 1, sellShare = 0.5, buys = {}, purchases = {}, mats = {} }
    for i, b in ipairs(buys) do
        p.buys[i], p.purchases[i] = { key = b[1], ah = b[2], top = b[3] }, { key = b[1], ah = b[2], top = b[3], cost = b[2] * b[3] }
        p.mats[b[1]], p.invest = { ah = b[2] }, p.invest + b[2] * b[3]
    end
    for k, v in pairs(more or {}) do p[k] = v end
    return p
end

-- What a pick has of a material and needs: "1/2"
local function Have(FM, pick, key)
    for _, line in ipairs((FM.PickMaterials(pick) or { lines = {} }).lines) do
        if line.key == key then return line.have .. "/" .. line.need end
    end
end

H.test("links: the pick that needs the item takes the other's units first and buys only the rest", function()
    local w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
    local FM = w.FM
    H.eq(w.Steps(SALT), "Buy 1 Item 900 on the AH  >  Craft 1 Item 201  >  Keep 1 for pick #2 (Item 202)", "the maker keeps it")
    H.eq(w.Steps(LEGS), "Buy 1 Item 201 and 1 more on the AH  >  Make 1 Item 201 with pick #1 first  >  Craft 1 Item 202  >  List 1 at 6g 00s for 8h",
        "1 of its 2 is made, 1 bought")
    H.eq(w.Left(LEGS, SALT), 1, "what is left to buy of it")
    -- its Invest: 2 at 1g and 1 at 10s, less 1g; the maker's Expected: the 1g saved less its 10s of material, no sale
    H.same({ w.Money(LEGS) }, { 11000, 21000, w.Pick(LEGS).expected, w.Pick(LEGS).expected }, "Invest")
    local _, _, expected, own = w.Money(SALT)
    Near(expected, 10000 - 1000, "the maker's Expected")
    H.eq(own < expected, true, "its sale would have brought less")
    H.eq(FM.trade.pickNeed, 12000, "the plan: 10s and 1g 10s")
    Near(FM.trade.pickDeposits, w.Pick(LEGS).deposit, "no deposit for what is not listed")
    Totals(w, "the plan")
    -- the sniper gets what is left to buy
    local targets, _, _, status = FM.TableSnipeTargets(w.Pick(LEGS))
    local units = {}
    for _, t in ipairs(targets) do units[t.key] = t.units end
    H.same({ units, status }, { { [SALT] = 1, [MAT] = 1 }, nil }, "Shift+click: all it still buys, and no word that some was bought")
end)

-- The plan cell of an item's line in the Materials section of a pick's tooltip
local function MaterialLine(FM, pick, key)
    FM.TipTextWidth = function() return 0 end
    local lines = {}
    FM.TipMaterials({ AddLine = function(_, text) lines[#lines + 1] = text end }, pick.row, pick)
    for _, text in ipairs(lines) do
        if text:find("Item " .. key, 1, true) then
            return (text:gsub("|T.-|t", "\t"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")):match("([^\t]+)$")
        end
    end
end

H.test("links: the tooltips and the sniper's words", function()
    local w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
    local FM, env = w.FM, w.env
    H.eq(MaterialLine(FM, w.Pick(LEGS), SALT), "pick #1 makes 1, buy 1 up to 1g 00s", "the material's line")
    w.Buy(SALT, 1)
    H.eq(MaterialLine(FM, w.Pick(LEGS), SALT), "pick #1 makes 1", "1 bought")
    H.eq((FM.PickKeepNote(w.Pick(SALT)):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")),
        "The 1 it keeps for your other picks counts at the 1g 0s 0c they would pay for it on the AH, not at a sale.", "the maker's note")
    H.eq(FM.PickKeepNote(w.Pick(LEGS)), nil, "none for the other")
    -- all of it made: nothing to snipe, and that is said as it is
    w = World({ { SALT, 5 }, { HIDE, 2 } }, { rows = function(rows) rows[2], rows[3] = rows[3], nil end })
    FM, env = w.FM, w.env
    H.eq(w.Steps(HIDE), "Make 2 Item 201 with pick #1 first  >  Craft 2 Item 203  >  List 2 at 3g 00s for 8h", "it buys nothing")
    local targets, _, _, status = FM.TableSnipeTargets(w.Pick(HIDE))
    H.same({ targets, status }, { nil, "linked" }, "nothing to snipe")
    env.printed = {}
    env.IsShiftKeyDown = function() return true end
    FM.TableRowClick({ row = w.Pick(HIDE) }, "LeftButton")
    env.IsShiftKeyDown = function() return false end
    local said = (table.concat(env.printed, " / "):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    H.eq(said:find("Nothing to snipe for Item 203: your other picks make what it needs (its steps name them).", 1, true) ~= nil, true, said)
end)

H.test("links: the maker after it in the plan is made first; more units than needed are listed", function()
    local w = World({ { SALT, 5 }, { LEGS, 1 } }, { rows = Two })
    local FM = w.FM
    H.eq(w.Steps(SALT), "Buy 5 Item 900 on the AH  >  Craft 5 Item 201  >  Keep 2 for pick #2 (Item 202)  >  List 3 at 1g 00s for 8h", "lists the rest")
    H.eq(w.Steps(LEGS), "Buy 1 Item 900 on the AH  >  Make 2 Item 201 with pick #1 first  >  Craft 1 Item 202  >  List 1 at 6g 00s for 8h", "buys none")
    local picks = FM.trade.picks
    picks[1], picks[2] = picks[2], picks[1]
    FM.NumberPicks(FM.trade)
    H.eq(H.Steps(FM, w.Pick(LEGS), "link"), "Make 2 Item 201 with pick #2 first", "its maker has the higher number")
    Totals(w, "turned round")
    -- the status: only what it lists moves with the price
    local salt = w.Pick(SALT)
    local _, now = FM.PickStatus(salt, 9000)
    Near(now, FM.PickExpected(salt) - 3 * 1000 * 0.95 * salt.conf, "a lower price: 3 units of it")
end)

H.test("links: two picks need it, each gets its own", function()
    local w = World({ { SALT, 3 }, { LEGS, 1 }, { HIDE, 2 } })
    local FM = w.FM
    H.eq(H.Steps(FM, w.Pick(SALT), "keep"), "Keep 3 for picks #2 and #3", "3 kept")
    local taken = FM.LinkedUnits(w.Pick(LEGS), SALT) + FM.LinkedUnits(w.Pick(HIDE), SALT)
    H.eq(taken, 3, "no unit twice")
    H.eq(w.Left(LEGS, SALT) + w.Left(HIDE, SALT), 1, "1 of the 4 is bought")
    H.eq(FM.trade.pickNeed, 3000 + 11000 + 10000 + 10000 - 20000 + 10000 - 10000 + 1000 - 1000, "and the plan's gold")
    Totals(w, "two picks")
end)

H.test("links: a purchase two picks share goes to what each still has to buy (FRV-736)", function()
    -- made: the frozen pick's crafts used the maker's unit already, or it is still to be made
    for _, made in ipairs({ true, false }) do
        local what = made and "its unit used: " or "its unit to be made: "
        local w = World({ { SALT, 1 }, { HIDE, 2 }, { LEGS, 2 } }, { rows = function(rows) rows[2], rows[3] = rows[3], rows[2] end })
        local FM = w.FM
        H.same({ FM.FreezePick(HIDE) }, { true }, what .. "frozen: 2 salt, 1 of them from the maker")
        if made then
            w.Craft(SALT, 1)
            w.Craft(HIDE, 1)
        end
        local function Left() return w.Left(HIDE, SALT) + w.Left(LEGS, SALT) end
        H.same({ w.Left(HIDE, SALT), w.Left(LEGS, SALT) }, { 1, 4 }, what .. "5 to buy")
        H.eq(FM.KeptUnits(w.Pick(SALT)), 1, what .. "the maker keeps it")
        w.Buy(SALT, 4)
        H.eq(Left(), 1, what .. "4 of them bought for the other pick")
        H.eq(FM.KeptUnits(w.Pick(SALT)), 1, what .. "the maker keeps it still")
        w.Buy(SALT, 1)
        H.eq(Left(), 0, what .. "all bought")
        if not made then
            w.Craft(SALT, 1)
            w.Craft(HIDE, 1)
        end
        H.eq(Left(), 0, what .. "made")
        H.eq(w.bags[SALT], 5, what .. "as many there as the crafts left need")
        w.Craft(HIDE, 1)
        w.Craft(LEGS, 1)
        H.eq(Left(), 0, what .. "used")
        H.eq(w.bags[SALT], 2, what .. "the last craft's")
    end
end)

H.test("links: what is bought for a pick whose crafts used other units is there for the next one (FRV-736)", function()
    local w = World({ { SALT, 1 }, { HIDE, 2 }, { LEGS, 2 } })
    local FM = w.FM
    H.same({ FM.FreezePick(HIDE) }, { true }, "frozen: 2 salt, 1 of them from the maker")
    w.bags[SALT] = 1 -- (looted: no pick has it)
    w.Craft(HIDE, 1)
    H.same({ w.Left(HIDE, SALT), w.Left(LEGS, SALT) }, { 0, 4 }, "the looted one is used, the maker's is for its second craft")
    w.env.clock = w.env.clock + 60
    w.Buy(SALT, 4)
    H.same({ w.Left(HIDE, SALT), w.Left(LEGS, SALT) }, { 0, 0 }, "4 bought for the other pick, the frozen one takes none in its unit's place")
    w.Craft(SALT, 1)
    H.same({ w.Left(HIDE, SALT), w.Left(LEGS, SALT), w.bags[SALT] }, { 0, 0, 5 }, "made: 1 and 4 for the crafts left")
    w.Craft(HIDE, 1)
    w.Craft(LEGS, 2)
    H.same({ w.Left(HIDE, SALT), w.Left(LEGS, SALT), w.bags[SALT] }, { 0, 0, 0 }, "all used")
end)

H.test("links: what was bought for a pick that is completed and used other units is there for the next one (FRV-736)", function()
    local w = World({ { HIDE, 2 }, { LEGS, 2 } }, { rows = function(rows) table.remove(rows, 1) end }) -- (no maker)
    local FM = w.FM
    H.same({ FM.FreezePick(HIDE) }, { true }, "frozen")
    w.bags[SALT] = 1 -- (looted: no pick has it)
    H.same({ w.Left(HIDE, SALT), w.Left(LEGS, SALT) }, { 2, 4 }, "what their plans buy")
    w.Craft(HIDE, 1)
    H.same({ w.Left(HIDE, SALT), w.Left(LEGS, SALT) }, { 1, 4 }, "the looted one is used")
    w.env.clock = w.env.clock + 60
    w.Buy(SALT, 5)
    H.same({ w.Left(HIDE, SALT), w.Left(LEGS, SALT) }, { 0, 0 }, "5 bought: 1 and 4")
    w.Craft(HIDE, 1)
    H.same({ FM.PickDone(w.Pick(HIDE)), w.Left(LEGS, SALT), w.bags[SALT] }, { true, 0, 4 }, "completed: the 4 are the other's")
    w.Craft(LEGS, 2)
    H.same({ w.Left(LEGS, SALT), w.bags[SALT] }, { 0, 0 }, "all used")
end)

H.test("links: crafted, used, posted: the units follow", function()
    local w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
    local FM, env = w.FM, w.env
    w.Buy(MAT, 1)
    w.Craft(SALT, 1)
    FM.LinksFollow()
    H.same({ Have(FM, w.Pick(LEGS), SALT), H.Steps(FM, w.Pick(LEGS), "link") }, { "1/2", "" }, "made")
    H.eq(H.Steps(FM, w.Pick(SALT), "keep"), "Keep 1 for pick #2 (Item 202)", "the completed maker still says so")
    Totals(w, "the maker completed")
    H.eq(FM.trade.pickNeed, 12000, "the gold its plan needs, until the next plan leaves the completed pick out")
    -- you list it after all: the other buys both
    env.clock = env.clock + 60
    w.Post(SALT, 1)
    FM.LinksFollow()
    H.same({ w.Left(LEGS, SALT), (w.Money(LEGS)), FM.trade.pickNeed }, { 2, 21000, 22000 }, "posted: both are bought")
    w.bags[SALT] = 1 -- one from elsewhere is not the one made for it
    FM.LinksStale()
    H.eq(w.Left(LEGS, SALT), 2, "also with another in the bags")
    w.bags[SALT] = 0
    H.eq(w.Steps(SALT):match("%[Craft 1 .*"), "[Craft 1 Item 201]  >  [List 1 at 1g 00s for 8h]", "and the maker listed it")
    -- used by the crafts of the pick that needed it
    w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
    FM, env = w.FM, w.env
    w.Buy(MAT, 1)
    w.Craft(SALT, 1)
    env.clock = env.clock + 60
    w.Buy(SALT, 1)
    H.eq(w.Left(LEGS, SALT), 0, "1 bought, 1 made: nothing left to buy of it")
    w.Buy(MAT, 1)
    H.eq(H.Steps(FM, w.Pick(LEGS), "buy"), "[Buy the materials]", w.Steps(LEGS))
    w.Craft(LEGS, 1)
    FM.LinksFollow()
    H.same({ w.bags[SALT], w.Left(LEGS, SALT) }, { 0, 0 }, "used")
    H.eq(H.Steps(FM, w.Pick(SALT), "keep"), "Keep 1 for pick #2 (Item 202)", "kept, not for sale")
    H.eq(H.Steps(FM, w.Pick(LEGS), "link"), "", "the completed pick needs nothing any more")
    -- gone from the bags some other way: no unit to give
    w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
    w.Craft(SALT, 1)
    w.bags[SALT] = 0
    w.FM.LinksStale() -- (as the bags' own event does)
    H.eq(w.Left(LEGS, SALT), 2, "sent away: it buys both")
end)

-- FRV-722's review, round 1: units of yours no pick counts hid the ones a pick's crafts took
H.test("links: units used by the crafts stay the maker's, whatever else you hold", function()
    for extra = 0, 3 do
        local w = World({ { SALT, 2 }, { HIDE, 2 } }, { rows = function(rows) rows[2], rows[3] = rows[3], nil end })
        local FM, what = w.FM, extra .. " more in the bags"
        local invest = w.Money(HIDE)
        w.Buy(MAT, 2)
        w.Craft(SALT, 2)
        w.bags[SALT] = w.bags[SALT] + extra -- looted since the plan
        FM.LinksStale()
        H.eq(w.Left(HIDE, SALT), 0, what .. ": both made")
        w.Craft(HIDE, 1)
        FM.LinksFollow()
        H.same({ w.Left(HIDE, SALT), FM.LinkedUnits(w.Pick(HIDE), SALT), (w.Money(HIDE)) }, { 0, 2, invest }, what .. ": 1 of 2 used")
        H.eq(H.Steps(FM, w.Pick(SALT), "keep"), "Keep 2 for pick #2 (Item 203)", what .. ": kept")
        Totals(w, what)
        w.Craft(HIDE, 1)
        FM.LinksFollow()
        H.same({ w.Left(HIDE, SALT), FM.LinkedUnits(w.Pick(HIDE), SALT) }, { 0, 2 }, what .. ": both used")
        H.eq(H.Steps(FM, w.Pick(SALT), "keep"), "Keep 2 for pick #2 (Item 203)", what .. ": still kept")
    end
end)

H.test("links: a unit a pick that buys nothing has set aside is not there for another", function()
    local w = World()
    local FM, now = w.FM, w.env.clock
    local maker, taker = Pick(now, SALT, 1, {}), Pick(now, LEGS, 1, { { SALT, 1, 10000 } })
    local holder = Pick(now, HIDE, 1, {}, { took = { stock = { [SALT] = 1 } } })
    holder.purchases = nil
    FM.R().crafts = { string.format("%d,%s,1,1", now, SALT) }
    w.bags[SALT] = 1 -- the one made was sent away: the one there is the holder's
    local picks = { maker, holder, taker }
    for i, p in ipairs(picks) do p.rank = i end
    FM.trade = { picks = picks }
    FM.LinksStale()
    H.eq(FM.LinksText(FM.PickLinks(picks)), "201>203:201=1/0s", "nothing to give, and none to list")
    w.bags[SALT] = 2
    H.eq(FM.LinksText(FM.PickLinks(picks)), "201>202:201=1/0", "both there")
end)

H.test("links: a pick that crafts the item for itself takes none, the others do", function()
    local w = World()
    local FM, now = w.FM, w.env.clock
    local maker = Pick(now, SALT, 4, {})
    local own = Pick(now, HIDE, 1, { { SALT, 1, 10000 } }, { mats = { [SALT] = { ah = 1, craft = 2 } } })
    local taker = Pick(now, LEGS, 1, { { SALT, 4, 10000 } })
    local function Links(picks)
        for i, p in ipairs(picks) do p.rank = i end
        FM.trade = { picks = picks }
        FM.LinksStale()
        return FM.LinksText(FM.PickLinks(picks)) or "none"
    end
    H.eq(Links({ maker, own, taker }), "201>202:201=4/0", "all 4 for the one that only buys it")
    -- without a pick that makes it: what you crafted may be for the one that crafts it itself
    FM.R().crafts = { string.format("%d,%s,2,2", now, SALT) }
    w.bags[SALT] = 2
    H.eq(Links({ own, taker }), "none", "its own")
    H.eq(Links({ taker }), ">202:201=2/0", "nobody's: yours for the pick")
end)

H.test("links: a frozen pick half made: the gold it needs and its red note count what it used since its plan", function()
    local w = World({ { SALT, 4 }, { HIDE, 4 } }, { rows = function(rows) rows[2], rows[3] = rows[3], nil end })
    local FM, env = w.FM, w.env
    H.eq((FM.FreezePick(HIDE)), true, "frozen")
    H.eq((FM.FreezePick(SALT)), true, "its maker too")
    local function Check(what, crafts)
        FM.LinksFollow()
        local p = w.Pick(HIDE)
        H.same({ w.Left(HIDE, SALT), FM.LinkedUnits(p, SALT) }, { 0, 4 }, what .. ": all 4 from the maker")
        -- all it needs of the AH is made: what is left is nothing, however many crafts are done
        local links = FM.PlanLinks()
        H.eq((FM.LinkedTotals(p, links)), 0, what .. ": no gold")
        H.eq(FM.FrozenShortNow(p), nil, what .. ": no red note")
        H.eq(p.frozenSpent and p.frozenSpent[SALT] or 0, crafts, what .. ": used at its last plan")
        Totals(w, what)
    end
    env.clock = env.clock + 600
    w.Plan()
    Check("a new plan", 0)
    w.Buy(MAT, 4)
    w.Craft(SALT, 4)
    w.Craft(HIDE, 1)
    Check("1 of 4 made since", 0)
    table.remove(w.rows.crafts, 1) -- the maker leaves with the next plan, no pick makes it again
    env.clock = env.clock + 600
    w.Plan()
    Check("and a new plan", 1)
    env.clock = env.clock + 60
    w.Craft(HIDE, 1)
    Check("2 of 4 made", 1)
    -- its other two are posted: two to buy again, and the AH lists none at its price
    env.clock = env.clock + 60
    w.Post(SALT, 2)
    FM.LinksFollow()
    local p = w.Pick(HIDE)
    H.eq(w.Left(HIDE, SALT), 2, "posted: 2 to buy")
    H.eq((FM.LinkedTotals(p, FM.PlanLinks())), 2 * PRICE[SALT], "their gold")
    p.frozenShort = { { key = SALT, left = 3, listed = 0, top = PRICE[SALT] } } -- (as of the plan with 1 made)
    H.eq(FM.FrozenShortNow(p)[1].left, 2, "and the red note says 2")
    -- bought (FRV-1210): what it still buys now, no note once that is nothing
    w.Buy(SALT, 1)
    H.same({ w.Left(HIDE, SALT), FM.FrozenShortNow(p)[1].left }, { 1, 1 }, "one bought")
    w.Buy(SALT, 1)
    H.same({ w.Left(HIDE, SALT), FM.FrozenShortNow(p) }, { 0, nil }, "both: no red note")
end)

-- FRV-722's review, round 2: a frozen pick can be older than its maker, and its crafts can use units no pick made
H.test("links: what a frozen pick's crafts took before its maker was planned is not the maker's", function()
    local w = World()
    local FM, now = w.FM, w.env.clock
    -- the taker: 4 crafts, 2 made 5 minutes ago with units you had; its maker's plan is of now
    local function Links(maker, bags, filter)
        local taker = Pick(now - 600, LEGS, 4, { { SALT, 4, 10000 } }, { frozen = true })
        FM.R().crafts = { string.format("%d,%s,2,2", now - 300, LEGS) }
        w.bags[SALT] = bags
        local picks = { taker, maker }
        for i, p in ipairs(picks) do p.rank = i end
        FM.trade = { picks = picks, pickInputs = { tableFilters = { picks = { noStock = filter } } } }
        FM.LinksStale()
        return FM.LinksText(FM.PlanLinks()) or "none", taker
    end
    local function Stock(n) return Pick(now, SALT, n, {}, { kind = "stock", made = 0, held = n }) end
    local text, taker = Links(Stock(2), 2)
    H.eq(text, "201>202:201=2/0 >202:201=2/2", "the 2 it used, and the 2 that are there")
    H.eq(H.Steps(FM, taker, "link"), "", "nothing to make first")
    H.eq(FM.KeptUnits(FM.trade.picks[2]), 2, "kept for it")
    Links(Stock(8), 8)
    H.eq(FM.KeptUnits(FM.trade.picks[2]), 2, "8 there: only the 2 it still needs are kept")
    H.eq((Links(Pick(now, SALT, 4, {}), 0)), "201>202:201=2/0 >202:201=2/2", "a maker that has none yet makes the 2")
    H.eq((Links(Pick(now, SALT, 4, {}), 0, true)), "201>202:201=2/0 >202:201=2/2", "also with Exclude stock for crafting")
    H.eq((Links(nil, 0)), ">202:201=2/2", "no maker: the 2 it used are not bought again")
    -- hidden, its maker gives nothing more
    local hidden = FM.HiddenPicks
    FM.HiddenPicks = function() return { [SALT] = { t = now, till = now + 60 } } end
    H.eq((Links(Stock(2), 2)), ">202:201=2/2", "its maker hidden")
    FM.HiddenPicks = hidden
    -- the units were bought for another pick, which needs them again: no unit counts twice
    local other = Pick(now - 600, HIDE, 2, {}, { took = { stock = { [SALT] = 2 } } })
    H.eq((Links(other, 0)), "none", "2 of the other's: the 4 are bought")
    H.eq((Links(other, 2)), ">202:201=2/2", "the other's are there")
end)

H.test("links: each craft took what was there then, whichever pick comes first", function()
    local w = World()
    local FM, now = w.FM, w.env.clock
    local function Links(crafts, bags, picks)
        FM.R().crafts = {}
        for i, c in ipairs(crafts) do FM.R().crafts[i] = string.format("%d,%s,%d,%d", now + c[1], c[2], c[3], c[3]) end
        w.bags[SALT] = bags
        for i, p in ipairs(picks) do p.rank = i end
        FM.trade = { picks = picks }
        FM.LinksStale()
        return FM.LinksText(FM.PlanLinks()) or "none"
    end
    local function Maker() return Pick(now - 600, SALT, 3, {}) end
    local function Frozen(key, n) return Pick(now - 600, key, n, { { SALT, n, 10000 } }, { frozen = true }) end
    -- 2 made, used by the second pick, then 1 made, used by the first
    H.eq(Links({ { -500, SALT, 2 }, { -400, HIDE, 2 }, { -300, SALT, 1 }, { -200, LEGS, 1 } }, 0, { Maker(), Frozen(LEGS, 1), Frozen(HIDE, 2) }),
        "201>202:201=1/1 201>203:201=2/2", "both the maker's")
    -- used before it was made: not the maker's
    H.eq(Links({ { -500, LEGS, 1 }, { -400, SALT, 3 } }, 3, { Maker(), Frozen(LEGS, 2) }), "201>202:201=1/0 >202:201=1/1", "1 used before, 1 to use")
    -- taken from what another pick has set aside, which needs them again: the maker makes those too
    local other = Pick(now - 600, HIDE, 2, {}, { took = { stock = { [SALT] = 2 } } })
    H.eq(Links({ { -500, LEGS, 2 } }, 0, { Pick(now - 600, SALT, 5, {}), Frozen(LEGS, 4), other }), "201>202:201=4/0", "2 for the other, 2 for itself")
    -- crafted, then its pick hidden: what is left of it is not given, what was used is not bought again
    local hidden = FM.HiddenPicks
    FM.HiddenPicks = function() return { [SALT] = { t = now, till = now + 60 } } end
    H.eq(Links({ { -500, SALT, 3 }, { -400, LEGS, 1 } }, 2, { Frozen(LEGS, 3) }), ">202:201=1/1", "its pick hidden")
    FM.HiddenPicks = hidden
    H.eq(Links({ { -500, SALT, 3 }, { -400, LEGS, 1 } }, 2, { Frozen(LEGS, 3) }), ">202:201=3/1", "it left the plan completed")
end)

-- FRV-722's review, round 3: posts, purchases beyond the step and picks that craft the item themselves
local function Scene()
    local w = World()
    local FM, now = w.FM, w.env.clock
    -- log: { seconds ago, "craft" / "buy" / "post", item, units, the materials a craft took as the craft log names them (none:
    -- a line that does not), who crafted (you), the crafts (one per unit) }, the oldest first; bags: the salt there, others: the other items
    local function Links(log, bags, picks, others)
        local r = FM.R()
        r.crafts, r.buys, r.posts = {}, {}, {}
        for _, l in ipairs(log) do
            local t = now - l[1]
            if l[2] == "craft" then r.crafts[#r.crafts + 1] = string.format("%d,%s,%d,%d", t, l[3], l[4], l[7] or l[4])
                .. (l[5] and "," .. (l[6] or FM.PlayerName()) .. ",1," .. l[5] or "")
            elseif l[2] == "buy" then r.buys[#r.buys + 1] = string.format("%d,%s,%d,%d,%s", t, l[3], l[4], l[4] * 10000, FM.PlayerName())
            else r.posts[#r.posts + 1] = table.concat({ FM.Stamp(t), FM.PlayerName(), l[3], B(l[4]), B(PRICE[l[3]]) }, ",") end
        end
        for key in pairs(w.bags) do w.bags[key] = nil end
        for key, n in pairs(others or {}) do w.bags[key] = n end
        w.bags[SALT] = bags
        for i, p in ipairs(picks) do p.rank = i end
        FM.trade = { picks = picks }
        FM.LinksStale()
        return FM.LinksText(FM.PlanLinks()) or "none"
    end
    local function Made(key, n, buys, more) return Pick(now - 1200, key, n, buys or {}, more) end
    return w, Links, function(n) return Made(SALT, n) end, function(key, n, more)
        more = more or {}
        more.frozen = true
        return Made(key, n, { { SALT, n, 10000 } }, more)
    end, Made
end

H.test("links: make, use, make, post what the row says: the maker keeps what the other still needs", function()
    local w, Links, Maker, Frozen = Scene()
    local FM, maker, legs = w.FM, Maker(10), Frozen(LEGS, 4)
    local log = { { 1000, "craft", SALT, 4 }, { 900, "craft", LEGS, 2 }, { 800, "craft", SALT, 6 } }
    H.eq(Links(log, 8, { maker, legs }), "201>202:201=4/2", "2 used, 2 to use")
    log[4] = { 700, "post", SALT, 6 }
    H.eq(Links(log, 2, { maker, legs }), "201>202:201=4/2", "the 6 it lists are posted")
    H.same({ FM.KeptUnits(maker), w.Left(LEGS, SALT) }, { 4, 0 }, "it still keeps 4, none to buy")
    -- posted before the craft: the craft did not take those
    H.eq(Links({ { 1000, "craft", SALT, 4 }, { 900, "post", SALT, 4 }, { 800, "craft", LEGS, 2 }, { 700, "craft", SALT, 6 } }, 6, { maker, legs }),
        "201>202:201=2/0 >202:201=2/2", "2 of yours used, 2 of the maker's to use")
    -- the same without a maker in the plan: it was completed and left
    H.eq(Links(log, 2, { legs }), ">202:201=4/2", "of those it made")
    H.eq(Links({ { 1000, "craft", LEGS, 1 }, { 900, "craft", SALT, 3 } }, 3, { legs }), ">202:201=1/1 >202:201=3/0", "used before they were made")
    -- more posted than it has left: the posts count first
    H.eq(Links({ { 1000, "craft", SALT, 4 }, { 900, "craft", LEGS, 2 }, { 800, "post", SALT, 4 } }, 0, { Maker(4), legs }), ">202:201=2/2", "none left")
    H.eq(w.Left(LEGS, SALT), 2, "2 to buy")
end)

H.test("links: a used unit another pick crafted for itself is bought again", function()
    local w, Links, Maker, Frozen, Made = Scene()
    local function Own(n, more) return Made(HIDE, n, {}, { mats = { [SALT] = { craft = n } }, frozen = more, amount = more and n }) end
    local legs = Frozen(LEGS, 4)
    local log = { { 1000, "craft", SALT, 1 }, { 900, "craft", LEGS, 1 } }
    H.eq(Links(log, 0, { Own(1), legs }), "none", "the other's 1 was used")
    H.eq(w.Left(LEGS, SALT), 4, "4 to buy: 3 for itself, 1 for the other")
    H.eq(Links(log, 1, { Own(1), legs }), ">202:201=1/1", "one is there for the other: it used one of yours")
    log[3] = { 800, "craft", HIDE, 1 }
    H.eq(Links(log, 0, { Own(2), legs }), ">202:201=1/1", "the other used its own: none of it is missing")
    -- two that craft their own: the older plan's first, no unit for both
    local second = Pick(w.env.clock - 1100, "204", 2, {}, { mats = { [SALT] = { craft = 2 } } })
    H.eq(Links({ { 1000, "craft", SALT, 3 }, { 900, "craft", LEGS, 1 } }, 2, { Own(2), second, legs }), "none", "1 of 3 is gone")
    H.eq(w.Left(LEGS, SALT), 4, "bought again")
    local done = Own(2, true)
    log = { { 1000, "craft", SALT, 2 }, { 900, "craft", HIDE, 2 }, { 800, "craft", LEGS, 1 } }
    H.eq(Links(log, 0, { done, second, legs }), ">202:201=1/1", "the older used its 2, the other made none yet")
    H.eq(Links(log, 0, { second, done, legs }), ">202:201=1/1", "whichever comes first in the plan")
    -- only what was crafted since its plan, and what it took before that was not its own
    local later = Pick(w.env.clock - 700, HIDE, 2, {}, { mats = { [SALT] = { craft = 2 } } })
    H.eq(Links({ { 1000, "craft", SALT, 2 }, { 900, "craft", LEGS, 1 } }, 1, { later, legs }), ">202:201=1/1", "crafted before its plan")
    H.eq(Links({ { 1000, "craft", HIDE, 2 }, { 950, "craft", LEGS, 1 }, { 900, "craft", SALT, 2 } }, 1, { Own(4), legs }), "none",
        "its 2 crafted after 2 of 4 were made: 1 of them is gone")
    -- a maker in the plan: what you craft is its progress first
    H.eq(Links({ { 1000, "craft", SALT, 4 }, { 900, "craft", LEGS, 1 } }, 3, { Maker(4), Own(2), legs }), "201>202:201=4/1", "its 4")
    H.eq(Links({ { 1000, "craft", SALT, 6 }, { 900, "craft", LEGS, 1 } }, 5, { Maker(4), Own(2), legs }), "201>202:201=4/1", "its 4 of 6")
    H.eq(Links({ { 1000, "craft", SALT, 6 } }, 6, { Maker(8), Own(2) }), "none", "none for the one that crafts its own")
    H.eq(Links({ { 1000, "craft", SALT, 6 } }, 8, { Maker(4), Own(2), Made("204", 2, {}, { took = { stock = { [SALT] = 2 } } }) }), "none",
        "its 4, 2 crafted by the second, 2 of yours set aside for the third")
    -- its progress can be older than its plan (you set its amount), and than every other plan
    local now = w.env.clock
    local again = Pick(now - 600, SALT, 1, {}, { since = now - 1200, target = 3, base = 2, held = 2, listUnits = 3 })
    H.eq(Links({ { 1100, "craft", SALT, 2 }, { 500, "craft", SALT, 1 } }, 3, { again, Own(4), legs }), "201>202:201=3/0", "all 3 are the maker's")
    again = Pick(now - 1200, SALT, 2, {}, { since = now - 1800, target = 4, base = 2 })
    H.eq(Links({ { 1500, "craft", SALT, 2 }, { 1100, "craft", SALT, 2 }, { 1000, "craft", SALT, 2 } }, 4, { again, Own(2), legs }),
        "201>202:201=2/0", "2 before its plan and 2 since, the rest is the other's")
    -- completed with the maker's units in place of its own: the maker does not list them
    local maker = Maker(4)
    H.eq(Links({ { 1000, "craft", SALT, 4 }, { 900, "craft", HIDE, 2 } }, 2, { maker, Own(2, true) }), "201>203:201=2/0s", "2 used")
    H.eq(w.FM.KeptUnits(maker), 2, "2 left to list")
end)

H.test("links: a used unit of another pick: the maker gives it, also once more is bought than the step says", function()
    local w, Links, Maker, Frozen, Made = Scene()
    local legs, other = Frozen(LEGS, 4), Made(HIDE, 2, {}, { took = { stock = { [SALT] = 2 } } })
    local log = { { 1000, "craft", LEGS, 2 } }
    H.eq(Links(log, 0, { Maker(5), legs, other }), "201>202:201=4/0", "2 for itself, 2 for the other")
    log[2] = { 900, "buy", SALT, 2 }
    H.eq(Links(log, 2, { Maker(5), legs, other }), "201>202:201=2/0", "2 bought: 2 from the maker")
    H.eq(w.Left(LEGS, SALT), 0, "none to buy")
    H.eq(Links(log, 2, { legs, other }), "none", "no maker")
    H.eq(w.Left(LEGS, SALT), 2, "2 to buy")
    -- the maker's units, set aside by a later plan for the other pick, used by the first
    local later = Pick(w.env.clock - 950, HIDE, 2, {}, { took = { stock = { [SALT] = 2 } } })
    log = { { 1100, "craft", SALT, 2 }, { 900, "craft", LEGS, 1 } }
    H.eq(Links(log, 1, { Maker(2), legs, later }), "201>203:201=2/0s", "both are the other's")
    H.eq(w.Left(LEGS, SALT), 4, "the one used is bought again")
    H.eq(Links(log, 1, { legs, later }), "none", "also once the maker left")
    -- what is bought after the craft stands in for what it took: no more is set aside than its crafts left need
    log = { { 1000, "craft", SALT, 3 }, { 900, "craft", LEGS, 3 }, { 800, "buy", SALT, 3 } }
    H.eq(Links(log, 3, { Maker(3), legs, Made(HIDE, 2, { { SALT, 2, 10000 } }) }), "201>202:201=1/1 201>203:201=2/0", "1 for itself, 2 for the next")
end)

H.test("links: a frozen pick whose crafts used units no pick made: its gold and red note count what a maker gives", function()
    local w = World({ { HIDE, 4 } }, { rows = function(rows) rows[2], rows[3] = rows[3], nil end })
    local FM, env = w.FM, w.env
    local salt = table.remove(w.rows.crafts, 1) -- nothing makes it yet
    H.eq((FM.FreezePick(HIDE)), true, "frozen")
    env.clock = env.clock + 600
    w.Plan()
    H.same({ w.Pick(SALT), w.Left(HIDE, SALT) }, { nil, 4 }, "4 to buy")
    local invest = w.Money(HIDE)
    w.bags[SALT] = 2 -- from another character
    w.Craft(HIDE, 2)
    FM.LinksFollow()
    H.same({ w.Left(HIDE, SALT), (w.Money(HIDE)) }, { 2, invest - 2 * PRICE[SALT] }, "2 made with them, 2 to buy")
    w.rows.crafts[2] = salt
    env.clock = env.clock + 600
    w.Plan()
    H.eq((FM.SetPickAmount(SALT, 4)), true, "a maker of 4")
    FM.LinksFollow()
    local p = w.Pick(HIDE)
    H.same({ p.frozenSpent[SALT], w.Left(HIDE, SALT), FM.KeptUnits(w.Pick(SALT)) }, { 2, 0, 2 }, "2 from the maker")
    H.eq((FM.LinkedTotals(p, FM.PlanLinks())), 0, "no gold")
    p.frozenShort = { { key = SALT, left = 2, listed = 0, top = PRICE[SALT] } }
    H.eq(FM.FrozenShortNow(p), nil, "no red note")
    Totals(w, "the plan")
end)

H.test("links: a frozen pick: bags before buying, its plan unchanged, its cost never raised, over new plans", function()
    local w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
    local FM, env = w.FM, w.env
    H.eq((FM.FreezePick(LEGS)), true, "frozen")
    local before = FM.FrozenCopy(w.Pick(LEGS))
    w.Buy(MAT, 1)
    env.clock = env.clock + 60
    w.Craft(SALT, 1)
    local function Check(what)
        local p = w.Pick(LEGS)
        H.same({ Have(FM, p, SALT), H.Steps(FM, p, "link") }, { "1/2", "" }, what .. ": the unit is there")
        H.same({ p.invest, p.expected, p.purchases }, { before.invest, before.expected, before.purchases }, what .. ": its own plan stays")
        H.eq(FM.PickInvest(p) <= before.invest, true, what .. ": never dearer")
        H.eq(FM.LinkedUnits(p, SALT), 1, what .. ": 1 unit")
        FM.LinksFollow()
        Totals(w, what)
    end
    Check("its maker completed")
    -- the completed maker leaves with the next plan, which lets no other pick have the unit
    w.rows.crafts[3] = Craft(HIDE, { { SALT, 1 } })
    w.rows.crafts[1] = Craft("204", { { MAT, 1 } })
    FM.sources.byKey[HIDE], FM.sources.byKey["204"] = w.rows.crafts[3].craft, w.rows.crafts[1].craft
    env.clock = env.clock + 600
    w.Plan()
    H.same({ w.Pick(SALT), w.Pick(HIDE) ~= nil }, { nil, true }, "the maker left, a new pick needs the item too")
    Check("a new plan")
    H.eq((w.Pick(HIDE).mats[SALT] or {}).stock or 0, 0, "the unit is not the new pick's: " .. w.Steps(HIDE))
    H.eq(FM.LinkedUnits(w.Pick(HIDE), SALT), 0, "nor linked to it")
    H.same({ w.Left(LEGS, MAT), FM.LostUnits(w.Pick(LEGS), MAT) }, { 1, 1 }, "the material bought for it went into its maker's craft: again")
    Near(FM.trade.pickNeed, 11000 + w.Pick("204").invest + w.Pick(HIDE).invest, "the gold of the frozen one: 1 salt and the material")
    -- the item is made again: the unit you have and the one the new pick makes
    w.rows.crafts[4] = Craft(SALT, { { MAT, 1 } })
    FM.sources.byKey[SALT] = w.rows.crafts[4].craft
    env.clock = env.clock + 600
    w.Plan()
    local salt = w.Pick(SALT)
    H.same({ Have(FM, w.Pick(LEGS), SALT), H.Steps(FM, w.Pick(LEGS), "link") }, { "1/2", "Make 1 Item 201 with pick #" .. salt.rank .. " first" }, "both")
    H.same({ salt.held or 0, w.Steps(SALT):match("Keep %d+ for pick") ~= nil }, { 0, true }, "the new pick does not count the one set aside: " .. w.Steps(SALT))
    H.eq(FM.KeptUnits(salt), 1 + FM.LinkedUnits(w.Pick(HIDE), SALT), "and keeps what both need")
    Totals(w, "made again")
    w.rows.crafts[4] = nil
    env.clock = env.clock + 600
    w.Plan()
    -- posted: the frozen pick buys both, no more than it was frozen with
    env.clock = env.clock + 60
    w.Post(SALT, 1)
    FM.LinksFollow()
    H.same({ w.Left(LEGS, SALT), (w.Money(LEGS)) }, { 2, before.invest + 1000 }, "as it was frozen, and the material again")
end)

H.test("links: a new plan's pick that uses a completed maker's unit as your stock: the maker does not list it", function()
    local w = World({ { SALT, 1 } }, { rows = Two })
    local FM, env = w.FM, w.env
    FM.GetSettings().tablePicksHideDone = false
    w.Buy(MAT, 1)
    w.Craft(SALT, 1)
    env.clock = env.clock + 600
    w.Plan()
    local legs = w.Pick(LEGS)
    H.same({ w.Pick(SALT).done, legs.mats[SALT].stock }, { true, 1 }, "the completed pick stays, its unit is the new one's")
    H.eq(H.Steps(FM, w.Pick(SALT), "keep"), "Keep 1 for pick #" .. legs.rank .. " (Item 202)", "which it says")
    H.eq(FM.PickInvest(legs), legs.invest, "paid nothing for it already")
    Totals(w, "as stock")
end)

H.test("links: a new plan's pick that uses what a frozen maker made so far as your stock: the maker does not list it", function()
    local w = World({ { SALT, 4 } }, { rows = Two })
    local FM, env = w.FM, w.env
    H.eq((FM.FreezePick(SALT)), true, "frozen")
    w.Buy(MAT, 4)
    w.Craft(SALT, 2)
    env.clock = env.clock + 600
    w.Plan()
    local legs, salt = w.Pick(LEGS), w.Pick(SALT)
    H.same({ salt.frozen, FM.PickDone(salt), legs.mats[SALT].stock }, { true, false, 2 }, "the new pick uses the 2 made")
    H.eq(FM.KeptUnits(salt), 4, "the maker keeps those and the 2 it still makes: " .. w.Steps(SALT))
    Totals(w, "as stock")
    -- used by its crafts, they are still not listed
    w.Craft(LEGS, 1)
    FM.LinksFollow()
    H.eq(FM.KeptUnits(w.Pick(SALT)), 4, "used: " .. w.Steps(SALT))
    Totals(w, "used")
end)

H.test("links: the maker's cooldown: one cast while it is ready, none while it runs", function()
    local w = World({ { SALT, 3 }, { LEGS, 1 } }, { rows = Two })
    local FM = w.FM
    local wait = 0
    FM.CraftCooldown = function(craft) if craft.recipe == "Recipe " .. SALT then return 255600, nil, wait, "c" end end
    FM.LinksStale()
    H.eq(w.Left(LEGS, SALT), 1, "ready: one is made in time, one bought")
    wait = 3600
    FM.LinksStale()
    H.eq(w.Left(LEGS, SALT), 2, "on cooldown: both are bought")
    H.eq(H.Steps(FM, w.Pick(LEGS), "link"), "", "and its steps say nothing of it")
    H.eq(H.Steps(FM, w.Pick(SALT), "keep"), "", "nor the maker's")
end)

H.test("links: a hidden maker or one out of scope gives nothing", function()
    local w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
    local FM = w.FM
    w.Pick(SALT).extra = true
    FM.NumberPicks(FM.trade)
    H.same({ w.Left(LEGS, SALT), (w.Money(LEGS)), FM.trade.pickNeed }, { 2, 21000, 21000 }, "out of scope")
    w.Pick(SALT).extra = nil
    FM.NumberPicks(FM.trade)
    H.eq(w.Left(LEGS, SALT), 1, "back in the plan")
    FM.HidePick(SALT)
    w.env.FlushTimers()
    FM.LinksFollow()
    H.same({ w.Left(LEGS, SALT), (w.Money(LEGS)) }, { 2, 21000 }, "hidden")
    -- the pick that needs it hidden: its maker lists all again
    w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
    w.FM.HidePick(LEGS)
    w.env.FlushTimers()
    w.FM.LinksFollow()
    H.eq(w.Steps(SALT):match("Craft 1.*"), "Craft 1 Item 201  >  List 1 at 1g 00s for 8h", "nobody to keep it for")
end)

H.test("links: the plan spends the gold they save", function()
    local function Plan(linked)
        local w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
        w.FM.GetSettings().tableInvestAmount = 32000
        w.rows.crafts[3] = Craft(HIDE, { { SALT, 1 } })
        w.FM.sources.byKey[HIDE] = w.rows.crafts[3].craft
        if not linked then w.FM.PickLinks = function() return { list = {}, into = {}, out = {}, missing = {}, stock = {}, order = {}, remade = {} } end end
        w.env.clock = w.env.clock + 600
        w.Plan()
        H.eq(w.FM.trade.pickNeed <= 32000, true, "within the budget")
        return w
    end
    local with, without = Plan(true), Plan(false)
    local a, b = with.Pick(HIDE), without.Pick(HIDE)
    H.same({ b and b.made, a and a.made }, { 1, 2 }, "10s and 2g 10s of 3g 20s: the 1g saved makes one more")
end)

-- FRV-958: two frozen crafts and a pick of the plan's own share a material, 20 units of it are bought for the first frozen
-- one, and 3 crafts of the pick maker use 15 of them. The two need the same 20 units more, whichever of them crafted: when it
-- was the second, it buys the 15 it used again. level: units listed at the material's price, the rest at twice that
local function UsedUp(maker, budget, level, dynamic)
    local w = World({ { SALT, 4 }, { HIDE, 4 } }, { rows = function(rows)
        for i, key in ipairs({ SALT, HIDE, LEGS }) do rows[i] = Craft(key, { { MAT, 5 } }) end
    end })
    local FM, env = w.FM, w.env
    local Get = w.view.Get
    w.view.Get = function(key)
        local v = Get(key)
        if key == MAT and level then v.ladder = { { PRICE[MAT], level }, { 2 * PRICE[MAT], 100000 } } end
        return v
    end
    H.same({ (FM.FreezePick(SALT)), (FM.FreezePick(HIDE)) }, { true, true }, "both frozen")
    w.Buy(MAT, 20)
    env.clock = env.clock + 60
    w.Craft(maker, 3)
    local s = FM.GetSettings()
    s.tableInvestAmount, s.tablePicksDynamic = budget, dynamic == true
    env.clock = env.clock + 600
    w.Plan()
    local p, own = w.Pick(HIDE), w.Pick(LEGS)
    H.eq(p.frozenSpent[MAT], maker == HIDE and 15 or 0, "used of the units bought for the other")
    H.same({ w.Left(SALT, MAT), w.Left(HIDE, MAT) }, { 0, 20 }, "the 20 still to buy")
    H.eq(FM.trade.pickFrozenNeed, 20 * PRICE[MAT], "their gold")
    return w, { own and own.made or 0, own and own.invest or 0, FM.trade.pickNeed, FM.trade.pickSlots }
end

H.test("links: a new plan leaves a frozen pick the gold and the listings of the units it buys again (FRV-958)", function()
    local function Same(what, budget, level, dynamic, made, invest)
        local _, again = UsedUp(HIDE, budget, level, dynamic)
        local _, plain = UsedUp(SALT, budget, level, dynamic)
        H.same(again, plain, what .. ": the plan it is when nothing is bought again")
        H.same({ again[1], again[2] }, { made, invest }, what .. ": the plan's own pick")
        H.eq(again[3], 20 * PRICE[MAT] + invest, what .. ": the gold it needs")
    end
    Same("2g over", 40000, nil, false, 4, 20000)
    Same("all of the budget", 20000, nil, false, 0, 0)
    Same("a number of picks the plan chooses", 60000, nil, true, 8, 40000)
    -- 30 listed at 10s: 20 are the frozen picks', so 10 at 10s and 15 at 20s are left for 4g
    Same("few cheap ones listed", 60000, 30, false, 5, 40000)
end)

H.test("links: an added pick over the gold that the frozen picks after it leave shows it (FRV-958)", function()
    for _, maker in ipairs({ HIDE, SALT }) do
        local w = UsedUp(maker, 60000)
        -- (the 5 units you hold are a frozen pick's: 8 crafts buy 40 for the 4g left, 9 have an Invest of 4g 50s. Until
        -- FRV-1146 9 were light blue, while the summary said over budget)
        for _, a in ipairs({ { 8, "set" }, { 9, "over" }, { 10, "over" } }) do
            H.eq((w.FM.AddSetPick(LEGS, "craft", a[1], nil, 0)), true, "added first")
            w.env.FlushTimers()
            H.eq(w.Pick(LEGS).rank, 1, "before the frozen ones")
            H.same({ w.FM.AmountShown(w.Pick(LEGS)) }, a, a[1] .. " crafts with 4g left")
            H.eq(w.FM.PlanOverBudget(w.FM.trade), a[2] == "over", a[1] .. ": as the summary says")
        end
    end
end)

H.test("links: a dynamic number of picks counts with the gold your set pick needs after the units a frozen pick buys again (FRV-1019)", function()
    for _, maker in ipairs({ HIDE, SALT }) do
        -- 20 units listed at 10s, all for the frozen picks: your 4 crafts buy their 20 at 20s
        local w = UsedUp(maker, 60000, 20, true)
        local FM, env = w.FM, w.env
        H.eq((FM.AddSetPick(LEGS, "craft", 4, nil, 9)), true, "added")
        env.FlushTimers()
        local Count, own = FM.PicksCount, nil
        FM.PicksCount = function(budget, ...)
            own = own or budget
            return Count(budget, ...)
        end
        env.clock = env.clock + 600
        w.Plan()
        local p = w.Pick(LEGS)
        H.same({ p.amountSet, p.made, p.invest }, { true, 4, 40000 }, maker .. ": your pick")
        H.eq(own, 60000 - 20 * PRICE[MAT] - p.invest, maker .. ": the gold left when the number is chosen")
    end
end)

-- A plan of these crafts, 5 of the material each; OwnTake: what the plan's own picks take of your units
local function FiveEach(bags, amounts, keys)
    local w = World(amounts, { bags = { [MAT] = bags }, rows = function(rows)
        for i = #rows, 1, -1 do rows[i] = nil end
        for i, key in ipairs(keys) do rows[i] = Craft(key, { { MAT, 5 } }) end
    end })
    -- n units listed at the material's price, the rest at twice that
    function w.Cheap(n)
        local Get = w.view.Get
        w.view.Get = function(key)
            local v = Get(key)
            if key == MAT then v.ladder = { { PRICE[MAT], n }, { 2 * PRICE[MAT], 100000 } } end
            return v
        end
    end
    function w.OwnTake(what)
        local FM, stock = w.FM, 0
        for _, p in ipairs(FM.trade.picks) do
            if not p.extra and not p.frozen then
                stock = stock + (p.took.stock[MAT] or 0)
                H.same({ FM.LostUnits(p, MAT), FM.PickInvest(p) }, { 0, p.invest }, what .. ": " .. p.key .. " buys nothing again")
            end
        end
        return stock
    end
    return w
end

H.test("links: a new plan's own picks use none of the units a frozen pick's crafts still need (FRV-1017)", function()
    -- the salt's first craft takes 5 of the hides' 10 units; of 25 bought the hides get their 10, the salt 15. 4 hides later
    -- 10 units are left, and the salt needs 15 for 3 crafts: these 10 and 5 to buy
    local w = FiveEach(10, { { HIDE, 4 }, { SALT, 4 } }, { HIDE, SALT })
    local FM, env = w.FM, w.env
    H.same({ (FM.FreezePick(HIDE)), (FM.FreezePick(SALT)) }, { true, true }, "both frozen")
    w.Craft(SALT, 1)
    env.clock = env.clock + 60
    w.Buy(MAT, 25)
    env.clock = env.clock + 60
    w.Craft(HIDE, 4)
    H.same({ w.bags[MAT], w.Left(SALT, MAT), FM.PickDone(w.Pick(HIDE)) }, { 10, 5, true }, "10 left, 5 to buy, the hides completed")
    w.rows.crafts[3] = Craft(LEGS, { { MAT, 5 } }) -- the next plan has a pick of its own
    env.clock = env.clock + 600
    w.Plan()
    H.same({ w.Left(SALT, MAT), w.OwnTake("a new plan") }, { 5, 0 }, "a new plan")
    H.eq(w.Pick(LEGS).extra, nil, "with a pick of its own")
    H.eq((FM.SetPickAmount(LEGS, w.Pick(LEGS).amount + 1)), true, "one more of it")
    env.FlushTimers()
    H.same({ w.Left(SALT, MAT), w.OwnTake("one more") }, { 5, 0 }, "one more of it")
end)

H.test("links: what a frozen pick has beyond its plan, its crafts having used units of nobody, stays its own (FRV-1017)", function()
    -- 5 units from another character go into the first of 4 hides, then 10 are bought: 15 needed, 10 there, 5 to buy
    local w = FiveEach(0, { { HIDE, 4 } }, { HIDE, LEGS })
    local FM, env = w.FM, w.env
    H.eq((FM.FreezePick(HIDE)), true, "frozen")
    w.bags[MAT] = 5
    w.Craft(HIDE, 1)
    env.clock = env.clock + 60
    w.Buy(MAT, 10)
    H.eq(w.Left(HIDE, MAT), 5, "5 to buy")
    env.clock = env.clock + 600
    w.Plan()
    H.same({ w.Left(HIDE, MAT), w.OwnTake("a new plan") }, { 5, 0 }, "still 5, the 10 are its own")
    -- 15 listed at 10s: the frozen pick buys 5 of them, not the 10 its plan had left, so 10 are for the plan's own
    w.Cheap(15)
    env.clock = env.clock + 600
    w.Plan()
    local own = w.Pick(LEGS)
    H.eq(own.made >= 3, true, "more than the cheap listings hold")
    H.eq(own.invest, (10 + 2 * (5 * own.made - 10)) * PRICE[MAT], "its Invest: the listings after the frozen pick's 5")
    -- one more of it is priced as the plan priced it
    H.eq((FM.SetPickAmount(LEGS, own.amount + 1)), true, "one more")
    env.FlushTimers()
    local more = w.Pick(LEGS)
    H.eq(more.made, own.made + 1, "one more of it")
    H.eq(more.invest, (10 + 2 * (5 * more.made - 10)) * PRICE[MAT], "one more: the same listings before it")
    FM.SetPickAmount(LEGS, nil)
    env.FlushTimers()
    -- units it does not need are the plan's
    w.bags[MAT] = 17
    env.clock = env.clock + 600
    w.Plan()
    H.same({ w.Left(HIDE, MAT), w.OwnTake("7 more") }, { 5, 7 }, "7 more in the bags: the plan's own")
end)

H.test("links: a new plan keeps what was bought for one frozen pick beyond its need for the frozen pick that gets it (FRV-1017, review round 1 of PR 380)", function()
    -- 5 units of nobody go into the first of 2 hides, then 10 are bought: the hides need 5 of them, the salt gets the others
    local w = FiveEach(0, { { HIDE, 2 }, { SALT, 2 } }, { HIDE, SALT })
    local FM, env = w.FM, w.env
    H.same({ (FM.FreezePick(HIDE)), (FM.FreezePick(SALT)) }, { true, true }, "both frozen")
    w.bags[MAT] = 5
    w.Craft(HIDE, 1)
    env.clock = env.clock + 60
    w.Buy(MAT, 10)
    H.same({ w.Left(HIDE, MAT), w.Left(SALT, MAT) }, { 0, 5 }, "the salt buys 5")
    w.Cheap(10)
    w.rows.crafts[3] = Craft(LEGS, { { MAT, 5 } })
    env.clock = env.clock + 600
    w.Plan()
    H.same({ w.Left(HIDE, MAT), w.Left(SALT, MAT), w.OwnTake("a new plan") }, { 0, 5, 0 }, "a new plan: the same")
    local own = w.Pick(LEGS)
    H.eq(own.made >= 2, true, "more than the cheap listings hold")
    H.eq(own.invest, (5 + 2 * (5 * own.made - 5)) * PRICE[MAT], "its Invest: the listings after the salt's 5")
    -- the salt's last 5 bought, then one more of the plan's own: the salt keeps all 10
    env.clock = env.clock + 60
    w.Buy(MAT, 5)
    H.eq(w.Left(SALT, MAT), 0, "the salt has all it needs")
    H.eq((FM.SetPickAmount(LEGS, own.amount + 1)), true, "one more")
    env.FlushTimers()
    H.same({ w.Left(HIDE, MAT), w.Left(SALT, MAT), w.OwnTake("one more") }, { 0, 0, 0 }, "none of the salt's units")
end)

H.test("links: a raised amount keeps the units the pick was planned with when more than a frozen pick needs was bought since (FRV-1017, review round 2 of PR 380)", function()
    -- 5 units are the plan's own pick's. Then 5 more come, a hide is crafted and 10 are bought: 5 of them are the salt's
    local w = FiveEach(0, { { HIDE, 2 }, { SALT, 2 } }, { HIDE, SALT })
    local FM, env = w.FM, w.env
    H.same({ (FM.FreezePick(HIDE)), (FM.FreezePick(SALT)) }, { true, true }, "both frozen")
    w.bags[MAT] = 5
    w.rows.crafts[3] = Craft(LEGS, { { MAT, 5 } })
    env.clock = env.clock + 600
    w.Plan()
    H.eq(w.OwnTake("the plan"), 5, "the plan's own pick has the 5")
    env.clock = env.clock + 60
    w.bags[MAT] = 10
    w.Craft(HIDE, 1)
    env.clock = env.clock + 60
    w.Buy(MAT, 10)
    H.same({ w.bags[MAT], w.Left(HIDE, MAT), w.Left(SALT, MAT) }, { 15, 0, 5 }, "15 there: 5 for the hides, 5 for the salt")
    H.eq((FM.SetPickAmount(LEGS, w.Pick(LEGS).amount + 1)), true, "one more")
    env.FlushTimers()
    local own = w.Pick(LEGS)
    H.same({ w.Left(HIDE, MAT), w.Left(SALT, MAT), w.OwnTake("one more") }, { 0, 5, 5 }, "each keeps its 5")
    H.eq(own.invest, (5 * own.made - 5) * PRICE[MAT], "its Invest: without its 5")
end)

H.test("links: a raised amount leaves a frozen pick the listings of what its craft took from that pick since the plan (FRV-1017, review round 1 of PR 380)", function()
    -- the plan's own pick has 5 units of yours, a hide's craft takes them: the hides still buy 20, the cheap ones
    local w = FiveEach(0, { { HIDE, 4 } }, { HIDE, LEGS })
    local FM, env = w.FM, w.env
    H.eq((FM.FreezePick(HIDE)), true, "frozen")
    w.bags[MAT] = 5
    w.Cheap(20)
    env.clock = env.clock + 600
    w.Plan()
    H.same({ w.Left(HIDE, MAT), w.Pick(LEGS).took.stock[MAT] }, { 20, 5 }, "the plan")
    env.clock = env.clock + 60
    w.Craft(HIDE, 1)
    H.eq(w.Left(HIDE, MAT), 20, "15 for its crafts and the 5 it took")
    H.eq((FM.SetPickAmount(LEGS, w.Pick(LEGS).amount + 1)), true, "one more")
    env.FlushTimers()
    local own = w.Pick(LEGS)
    H.eq(w.Left(HIDE, MAT), 20, "the hides buy the same")
    H.eq(own.invest, 2 * (5 * own.made - 5) * PRICE[MAT], "its Invest: the listings after the hides' 20")
end)

H.test("links: the plan's own picks buy from the listings a frozen pick has no price for (FRV-1030)", function()
    -- two frozen picks still buy 10 units each at up to 10s, 12 are listed at that: they get 12 and leave the 10 at 15s
    local w = FiveEach(0, { { HIDE, 2 }, { SALT, 2 } }, { HIDE, SALT })
    local FM, env = w.FM, w.env
    FM.CutSoon = function() end -- (a second later the frozen ones would take the ones at 15s themselves: pickcut_test.lua)
    H.same({ (FM.FreezePick(HIDE)), (FM.FreezePick(SALT)) }, { true, true }, "both frozen")
    w.rows.crafts[3] = Craft(LEGS, { { MAT, 5 } })
    local Get = w.view.Get
    w.view.Get = function(key)
        local v = Get(key)
        if key == MAT then v.ladder = { { PRICE[MAT], 12 }, { 1.5 * PRICE[MAT], 10 }, { 2 * PRICE[MAT], 100000 } } end
        return v
    end
    env.clock = env.clock + 600
    w.Plan()
    local function Invest(what)
        local own = w.Pick(LEGS)
        H.same({ w.Left(HIDE, MAT), w.Left(SALT, MAT) }, { 10, 10 }, what .. ": the frozen ones still buy theirs")
        H.eq(own.made >= 3, true, what .. ": more than the listings at 15s hold")
        H.eq(own.invest, (10 * 1.5 + 2 * (5 * own.made - 10)) * PRICE[MAT], what .. ": the 10 at 15s, the rest at 20s")
        return own.amount
    end
    local n = Invest("a new plan")
    for _, more in ipairs({ 1, -1 }) do
        H.eq((FM.SetPickAmount(LEGS, n + more)), true, "its amount " .. n + more)
        env.FlushTimers()
        Invest(more .. " more")
    end
    H.eq(FM.trade.pickFrozenNeed, 20 * PRICE[MAT], "the gold the frozen ones keep")
end)

H.test("links: a lowered amount uses none of the units a frozen pick after it needs, and buys from the listings after its (FRV-1028)", function()
    -- (known: whether all you hold is read, FM.StockKnown)
    for _, e in ipairs({ { 100000, true }, { 25, true }, { 25, false } }) do
        local cheap, known = e[1], e[2]
        local w = FiveEach(0, { { HIDE, 6 }, { SALT, 4 } }, { HIDE, SALT })
        local FM, env = w.FM, w.env
        H.eq((FM.FreezePick(SALT)), true, "the second one frozen")
        w.Cheap(cheap)
        env.clock = env.clock + 60
        w.Buy(MAT, 15)
        env.clock = env.clock + 600
        w.Plan()
        H.same({ w.Pick(HIDE).rank, w.Pick(SALT).rank, w.Left(SALT, MAT) }, { 1, 2, 5 }, "the frozen one is after the plan's own, 5 to buy")
        FM.StockKnown = function() return known end
        -- 5 of the cheap listings are the frozen pick's
        local function Cost(n) return (math.min(5 * n, cheap - 5) + 2 * math.max(0, 5 * n - cheap + 5)) * PRICE[MAT] end
        for _, n in ipairs({ 6, 3, 14, 5 }) do
            if n ~= 6 then H.eq((FM.SetPickAmount(HIDE, n)), true, "its amount " .. n) end
            env.FlushTimers()
            local p = w.Pick(HIDE)
            H.same({ p.made, w.OwnTake(n .. " of it"), w.Left(SALT, MAT) }, { n, 0, 5 }, n .. " of it: none of the 15")
            H.eq(p.invest, Cost(n), n .. " of it: its Invest")
        end
    end
end)

-- A plan with units of yours (bags), then what happens since it (Since), then one more of the plan's own pick key: it was
-- planned with `own` units of yours, gets `more` of those that are free now and buys the rest; nobody else buys more for it
local function OneMore(what, w, key, own, more, Since)
    local FM, env = w.FM, w.env
    H.eq(w.Pick(key).took.stock[MAT] or 0, own, what .. ": the units it was planned with")
    env.clock = env.clock + 60
    if Since then Since() end
    env.FlushTimers()
    env.clock = env.clock + 60
    local left, amount, lost = {}, w.Pick(key).amount, FM.LostUnits(w.Pick(key), MAT)
    for _, p in ipairs(FM.trade.picks) do if p.key ~= key then left[p.key] = w.Left(p.key, MAT) end end
    H.eq((FM.SetPickAmount(key, amount + 1)), true, what .. ": one more")
    env.FlushTimers()
    local p = w.Pick(key)
    H.eq(p.amount, amount + 1, what .. ": one more of it")
    H.eq(p.took.stock[MAT] or 0, own + more, what .. ": its units of yours")
    H.eq(p.invest, (5 * p.made - own - more) * PRICE[MAT], what .. ": its Invest")
    for _, q in ipairs(FM.trade.picks) do
        if q.key ~= key then H.eq(w.Left(q.key, MAT), left[q.key], what .. ": what " .. q.key .. " buys") end
    end
    H.eq(FM.LostUnits(p, MAT), lost, what .. ": no more of its units missing than before")
end

H.test("links: a raised amount uses none of the units a completed pick used since the plan (FRV-1033)", function()
    -- a frozen pick of 2 crafts has its 10 units, the plan's own pick buys all of its own; also while not all you hold is read
    local w
    for _, known in ipairs({ true, false }) do
        w = FiveEach(0, { { HIDE, 2 }, { LEGS, 11 } }, { HIDE, LEGS })
        H.eq((w.FM.FreezePick(HIDE)), true, "frozen")
        w.Buy(MAT, 10)
        w.env.clock = w.env.clock + 600
        w.Plan()
        H.eq(w.Pick(LEGS).invest, 55 * PRICE[MAT], "the plan: 55 to buy")
        OneMore("both crafted", w, LEGS, 0, 0, function()
            w.Craft(HIDE, 2)
            H.same({ w.bags[MAT], w.FM.PickDone(w.Pick(HIDE)) }, { 0, true }, "completed, the bags are empty")
            w.FM.StockKnown = function() return known end
        end)
        H.eq(w.Pick(LEGS).invest, 60 * PRICE[MAT], "12 of it: 60 to buy")
    end
    -- one of the plan's own that you craft is accepted and completed: its units and its listings, the cheap ones, stay its own
    w = FiveEach(5, { { LEGS, 2 }, { HIDE, 3 } }, { LEGS, HIDE })
    w.Cheap(5)
    w.env.clock = w.env.clock + 600
    w.Plan()
    H.same({ w.Pick(LEGS).invest, w.Pick(HIDE).invest }, { 5 * PRICE[MAT], 30 * PRICE[MAT] }, "the first has the 5 units and the 5 cheap ones")
    w.env.clock = w.env.clock + 60
    w.Buy(MAT, 5)
    w.Craft(LEGS, 2)
    H.eq(w.FM.PickDone(w.Pick(LEGS)), true, "completed")
    H.eq((w.FM.SetPickAmount(HIDE, 4)), true, "one more of the other")
    w.env.FlushTimers()
    H.same({ w.OwnTake("one more"), w.Pick(HIDE).invest }, { 0, 40 * PRICE[MAT] }, "20 to buy at 20s")
    -- one completed before the plan, still shown, has none of its units
    w = FiveEach(10, { { LEGS, 2 }, { HIDE, 3 } }, { LEGS, HIDE })
    w.FM.GetSettings().tablePicksHideDone = false
    H.eq((w.FM.FreezePick(LEGS)), true, "frozen")
    w.Craft(LEGS, 2)
    w.bags[MAT] = 5
    w.env.clock = w.env.clock + 600
    w.Plan()
    H.eq(w.FM.PickDone(w.Pick(LEGS)), true, "still shown")
    OneMore("completed before the plan", w, HIDE, 5, 0)
end)

H.test("links: a raised amount uses none of the units its plan held for a frozen pick, whatever happened since (FRV-1033)", function()
    -- as in the test of what was bought beyond a pick's need: 5 of the 10 bought are the hides', 5 the salt's; what is in the
    -- bags beside them (free) is the plan's own
    local function Case(free, what, salts, Since, released)
        what = what .. ", " .. free .. " more"
        local w = FiveEach(0, { { HIDE, 2 }, { SALT, salts } }, { HIDE, SALT })
        local FM, env = w.FM, w.env
        H.same({ (FM.FreezePick(HIDE)), (FM.FreezePick(SALT)) }, { true, true }, what .. ": both frozen")
        w.bags[MAT] = 5
        w.Craft(HIDE, 1)
        env.clock = env.clock + 60
        w.Buy(MAT, 10)
        w.bags[MAT] = 10 + free
        w.rows.crafts[3] = Craft(LEGS, { { MAT, 5 } })
        env.clock = env.clock + 600
        w.Plan()
        OneMore(what, w, LEGS, free, released or 0, function() Since(w) end)
    end
    for _, free in ipairs({ 0, 5 }) do
        local function To(w, key, n) H.eq((w.FM.SetFrozenAmount(key, n)), true, key .. " set to " .. n) end
        Case(free, "nothing", 2, function() end)
        Case(free, "the salt's craft used them", 2, function(w) w.Craft(SALT, 1) end)
        Case(free, "its craft completed it", 1, function(w) w.Craft(SALT, 1) end)
        Case(free, "5 were sold", 2, function(w) w.bags[MAT] = 5 + free end)
        -- a new target: one more of the hides needs the 5 itself, one less needs 5 fewer: these are free
        Case(free, "one more of the hides", 2, function(w) To(w, HIDE, 3) end)
        Case(free, "the salt's craft, then one more of the hides", 2, function(w) w.Craft(SALT, 1) To(w, HIDE, 3) end)
        Case(free, "one less of the hides", 2, function(w) To(w, HIDE, 1) end, 5)
        Case(free, "one more of the salt", 2, function(w) To(w, SALT, 3) end)
        Case(free, "the salt's craft, then one more of it", 2, function(w) w.Craft(SALT, 1) To(w, SALT, 3) end)
        Case(free, "the salt's craft, then one less of it", 2, function(w) w.Craft(SALT, 1) To(w, SALT, 1) end)
    end
end)

H.test("links: a raised amount uses none of the units a frozen pick used before its new target (FRV-1033)", function()
    -- 15 units: 10 the frozen hides', 5 the salt's. A target of 4, one crafted, a target of 5: the hides used 5 of theirs
    local w = FiveEach(15, { { HIDE, 2 }, { SALT, 4 } }, { HIDE, SALT })
    H.eq((w.FM.FreezePick(HIDE)), true, "frozen")
    w.env.clock = w.env.clock + 600
    w.Plan()
    OneMore("crafted between two new targets", w, SALT, 5, 0, function()
        H.eq((w.FM.SetFrozenAmount(HIDE, 4)), true, "4 of them")
        w.env.clock = w.env.clock + 60
        w.Craft(HIDE, 1)
        w.env.clock = w.env.clock + 60
        H.eq((w.FM.SetFrozenAmount(HIDE, 5)), true, "5 of them")
    end)
end)

H.test("links: a raised amount keeps its units when a frozen pick's new target took what was bought since (FRV-1033)", function()
    -- 5 units are the salt's. 15 are bought, then the hides' new target takes these as its stock: the salt's 5 stay its own
    local w = FiveEach(0, { { HIDE, 2 }, { SALT, 4 } }, { HIDE, SALT })
    H.eq((w.FM.FreezePick(HIDE)), true, "frozen")
    w.bags[MAT] = 5
    w.env.clock = w.env.clock + 600
    w.Plan()
    OneMore("15 bought, then a new target", w, SALT, 5, 0, function()
        w.Buy(MAT, 15)
        w.env.clock = w.env.clock + 60
        H.eq((w.FM.SetFrozenAmount(HIDE, 3)), true, "3 of them")
    end)
end)

H.test("links: a raised amount of a pick you unfroze takes none of the units its plan held for a frozen pick (FRV-1033)", function()
    -- the leggings have 10 units and use 5 of them before the plan; the hides use 5 loose ones, so 5 of the 10 bought for them
    -- are the salt's
    local w = FiveEach(10, { { LEGS, 2 }, { HIDE, 2 }, { SALT, 2 } }, { LEGS, HIDE, SALT })
    local FM, env = w.FM, w.env
    for _, key in ipairs({ LEGS, HIDE, SALT }) do H.eq((FM.FreezePick(key)), true, key .. " frozen") end
    H.eq(w.Pick(LEGS).took.stock[MAT], 10, "the 10 are the leggings'")
    w.Craft(LEGS, 1)
    w.bags[MAT] = w.bags[MAT] + 5
    w.Craft(HIDE, 1)
    env.clock = env.clock + 60
    w.Buy(MAT, 10)
    env.clock = env.clock + 600
    w.Plan()
    H.same({ w.bags[MAT], w.Left(LEGS, MAT), w.Left(HIDE, MAT), w.Left(SALT, MAT) }, { 15, nil, 0, 5 }, "15 there, 5 for each")
    env.clock = env.clock + 60
    H.eq((FM.UnfreezePick(LEGS)), true, "unfrozen")
    H.eq((FM.SetPickAmount(LEGS, 3)), true, "one more")
    env.FlushTimers()
    local p = w.Pick(LEGS)
    H.same({ p.took.stock[MAT], w.Left(LEGS, MAT), w.Left(HIDE, MAT), w.Left(SALT, MAT) }, { 5, 5, 0, 5 }, "its 5 left, 5 to buy, the others as before")
    H.same({ p.invest, FM.LostUnits(p, MAT) }, { 5 * PRICE[MAT], 0 }, "its Invest")
end)

H.test("links: a raised amount gets the units its plan held for a frozen pick that needs fewer since (FRV-1033)", function()
    -- the hides use 10 loose units, so 10 of the 15 bought for them are the salt's, which needs 5 with its new target
    local w = FiveEach(0, { { HIDE, 3 }, { SALT, 2 } }, { HIDE, SALT })
    local FM, env = w.FM, w.env
    H.same({ (FM.FreezePick(HIDE)), (FM.FreezePick(SALT)) }, { true, true }, "both frozen")
    w.bags[MAT] = 10
    w.Craft(HIDE, 2)
    env.clock = env.clock + 60
    w.Buy(MAT, 15)
    w.rows.crafts[3] = Craft(LEGS, { { MAT, 5 } })
    env.clock = env.clock + 600
    w.Plan()
    H.same({ w.bags[MAT], w.Left(HIDE, MAT), w.Left(SALT, MAT) }, { 15, 0, 0 }, "15 there, 5 for the hides, 10 for the salt")
    OneMore("one less of the salt", w, LEGS, 0, 5, function() H.eq((FM.SetFrozenAmount(SALT, 1)), true, "1 of it") end)
end)

H.test("links: a frozen pick hidden and shown again keeps the units its plan gave it, for an amount changed after (FRV-1033)", function()
    -- the leggings use 5 of their 10 units before the plan, which leaves the other 5 to the hides. Hidden after the plan: its
    -- entry stands; hidden while it was made: the hides had all 10, the leggings still need 5
    for _, e in ipairs({ { "after the plan", false, true, 5 }, { "over the plan", true, false, 10 }, { "over it and after", true, true, 10 } }) do
        local what, before, after, own = e[1], e[2], e[3], e[4]
        for _, more in ipairs({ 1, -1 }) do
            local w = FiveEach(15, { { LEGS, 2 }, { HIDE, 3 } }, { LEGS, HIDE })
            local FM, env = w.FM, w.env
            local function Wait() env.FlushTimers() env.clock = env.clock + 60 end
            local function Hide() H.eq((FM.HidePick(LEGS)), true, what .. ": hidden") Wait() end
            local function Show() H.eq(FM.UnhidePick(LEGS), true, what .. ": shown again") Wait() end
            H.eq((FM.FreezePick(LEGS)), true, "frozen")
            w.Craft(LEGS, 1)
            Wait()
            if before then Hide() end
            env.clock = env.clock + 600
            w.Plan()
            H.eq(w.Pick(HIDE).took.stock[MAT], own, what .. ": the units of the other one in the plan")
            Wait()
            if before then Show() end
            if after then Hide() Show() end
            H.eq((FM.SetPickAmount(HIDE, 3 + more)), true, what .. ": " .. more .. " more of it")
            env.FlushTimers()
            local p = w.Pick(HIDE)
            H.same({ p.took.stock[MAT], p.invest }, { 5, 5 * (2 + more) * PRICE[MAT] }, what .. ", " .. more .. " more: 5 of yours, the rest bought")
            H.same({ FM.LostUnits(p, MAT), w.Left(LEGS, MAT) or 0 }, { 0, 0 }, what .. ": nobody buys any again")
        end
    end
end)

H.test("links: a raised amount uses the units that are free now, not those bought for the picks after it (FRV-1033)", function()
    -- bought at a vendor, which accepts no pick: 10 for each of the two after the first. One less of the first frees 5
    local w = FiveEach(10, { { LEGS, 2 }, { HIDE, 2 }, { SALT, 2 } }, { LEGS, HIDE, SALT })
    local FM, env = w.FM, w.env
    local at
    FM.VendorUnit = function(key) return key == MAT and PRICE[MAT] / 2 or nil end
    FM.VendorBoughtSince = function(item, since) return at and item == MAT and since <= at and 20 or 0 end
    env.clock = env.clock + 600
    w.Plan()
    env.clock = env.clock + 60
    at, w.bags[MAT] = env.clock, 30
    local function Has(key)
        local p, bought = w.Pick(key), 0
        for _, e in ipairs(p.purchases or {}) do bought = bought + math.min(e.vendor or 0, FM.UnitsBought(p, FM.VendorKey(e.key), true)) end
        return { p.took.stock[MAT] or 0, bought }
    end
    H.same({ Has(LEGS), Has(HIDE), Has(SALT) }, { { 10, 0 }, { 0, 10 }, { 0, 10 } }, "the plan's units, those bought")
    env.clock = env.clock + 60
    H.eq((FM.SetPickAmount(LEGS, 1)), true, "one less of the first")
    env.FlushTimers()
    H.eq((FM.SetPickAmount(HIDE, 3)), true, "one more of the second")
    env.FlushTimers()
    H.same({ Has(LEGS), Has(HIDE), Has(SALT) }, { { 5, 0 }, { 5, 10 }, { 0, 10 } }, "the 5 free ones are the second's, nothing more to buy")
end)

H.test("links: an added pick keeps the units it was planned with when you change its amount (FRV-1033)", function()
    -- it comes first, so it has the 20 units that the plan's own pick was planned with, too: that one buys them again
    for _, n in ipairs({ 3, 5 }) do
        local w = FiveEach(20, { { SALT, 4 } }, { SALT })
        local FM, env = w.FM, w.env
        w.rows.crafts[2] = Craft(LEGS, { { MAT, 5 } })
        FM.sources.byKey[LEGS] = w.rows.crafts[2].craft
        H.eq((FM.AddSetPick(LEGS, "craft", 4, nil, 0)), true, "added")
        env.FlushTimers()
        H.same({ w.Pick(LEGS).rank, w.Pick(LEGS).took.stock[MAT], w.Left(SALT, MAT) }, { 1, 20, 20 }, "first, with all 20")
        H.eq((FM.SetPickAmount(LEGS, n)), true, n .. " of it")
        env.FlushTimers()
        local own = math.min(20, 5 * n)
        H.same({ w.Pick(LEGS).took.stock[MAT], w.Pick(LEGS).invest, w.Left(SALT, MAT) }, { own, (5 * n - own) * PRICE[MAT], own }, n .. " of it")
        -- the plan's own pick changed: the added one before it keeps its units
        H.eq((FM.SetPickAmount(SALT, 5)), true, "one more of the plan's own")
        env.FlushTimers()
        H.same({ w.Pick(LEGS).took.stock[MAT], w.Pick(SALT).took.stock[MAT] or 0 }, { own, 20 - own }, n .. ": what is left for the other")
    end
    -- the plan's own pick completed: its crafts used 10 of the 20
    for _, n in ipairs({ 3, 5 }) do
        local w = FiveEach(20, { { SALT, 2 } }, { SALT })
        local FM, env = w.FM, w.env
        w.rows.crafts[2] = Craft(LEGS, { { MAT, 5 } })
        FM.sources.byKey[LEGS] = w.rows.crafts[2].craft
        H.eq((FM.AddSetPick(LEGS, "craft", 4, nil, 0)), true, "added")
        env.FlushTimers()
        env.clock = env.clock + 60
        w.Craft(SALT, 2)
        H.eq((FM.SetPickAmount(LEGS, n)), true, n .. " of it, the other completed")
        env.FlushTimers()
        local p = w.Pick(LEGS)
        H.same({ p.took.stock[MAT], p.invest, FM.LostUnits(p, MAT) }, { 10, (5 * n - 10) * PRICE[MAT], 0 }, n .. " of it, the other completed")
    end
    -- with a frozen pick at the end: it has its 15 first, then the added one what is left, the plan's own between them none
    local w = FiveEach(30, { { HIDE, 3 }, { SALT, 3 } }, { HIDE, SALT })
    local FM, env = w.FM, w.env
    w.rows.crafts[3] = Craft(LEGS, { { MAT, 5 } })
    FM.sources.byKey[LEGS] = w.rows.crafts[3].craft
    H.eq((FM.AddSetPick(LEGS, "craft", 5, nil, 0)), true, "added")
    env.FlushTimers()
    H.eq((FM.FreezePick(SALT)), true, "the last one frozen")
    for _, n in ipairs({ 3, 4 }) do
        H.eq((FM.SetPickAmount(LEGS, n)), true, n .. " of the added one")
        env.FlushTimers()
        H.same({ w.Pick(LEGS).took.stock[MAT], w.Pick(LEGS).invest, w.Left(SALT, MAT) or 0 }, { 15, (5 * n - 15) * PRICE[MAT], 0 }, n .. " of the added one")
    end
end)

-- A plan of crafts that need n of CURED each, which they cure two at a time from 1 salt: list = { { key, n }, ... }
local function CuresIt(key, n)
    local row = Craft(key, { { CURED, n } })
    row.parts[1] = { key = CURED, n = n, unit = PRICE[SALT] / 2, src = "craft", makes = 2, recipe = "Cured",
        parts = { { key = SALT, n = 1, unit = PRICE[SALT], src = "ah" } } }
    return row
end
local function Cured(bags, amounts, list)
    local w = World(amounts, { bags = { [CURED] = bags }, rows = function(rows)
        for i = #rows, 1, -1 do rows[i] = nil end
        for i, e in ipairs(list) do rows[i] = CuresIt(e[1], e[2]) end
    end })
    -- of a pick: the units of yours it uses, and those it cures
    function w.Uses(key)
        local p = w.Pick(key)
        return (w.FM.PickNeeds(p, CURED)), p.mats[CURED].craft or 0
    end
    function w.Set(key, n)
        H.eq((w.FM.SetPickAmount(key, n)), true, n .. " of " .. key)
        w.env.FlushTimers()
        w.env.clock = w.env.clock + 60
    end
    return w
end

H.test("links: an added pick keeps the units it was planned with before a Stock pick of them (FRV-1033)", function()
    for _, n in ipairs({ 3, 5 }) do
        local w = World({}, { bags = { [SALT] = 20 }, rows = function(rows) rows[3], rows[2] = nil, nil end })
        local FM, env = w.FM, w.env
        local stock = w.Pick(SALT)
        H.same({ stock.kind, stock.held > 0 }, { "stock", true }, "a Stock pick of the salt")
        stock.listAt = stock.listAt * 1.2
        stock.wait = { T = stock.listAt, p = PRICE[SALT], hours = 10, P48 = 0.5 } -- (one that waits gives none of them away)
        w.rows.crafts[2] = Craft(LEGS, { { SALT, 5 } })
        FM.sources.byKey[LEGS] = w.rows.crafts[2].craft
        H.eq((FM.AddSetPick(LEGS, "craft", 4, nil, 0)), true, "added")
        env.FlushTimers()
        H.eq(w.Pick(LEGS).took.stock[SALT], 20, "it is first: all 20 are for it")
        H.eq((FM.SetPickAmount(LEGS, n)), true, n .. " of it")
        env.FlushTimers()
        local own = math.min(20, 5 * n)
        H.same({ w.Pick(LEGS).took.stock[SALT], w.Pick(LEGS).invest }, { own, (5 * n - own) * PRICE[SALT] }, n .. " of it")
    end
end)

H.test("links: a changed amount counts spare units of crafts as none of yours, and uses those left for it (FRV-1033)", function()
    -- changed twice: the 5 spare ones of its own crafts are not 5 more of yours, which the hides need
    for _, e in ipairs({ { 21, 12 }, { 19, 10 } }) do
        local w = Cured(16, { { LEGS, 10 }, { HIDE, 3 } }, { { LEGS, 1 }, { HIDE, 2 } })
        w.Set(LEGS, 20)
        H.same({ { w.Uses(LEGS) }, { w.Uses(HIDE) } }, { { 10, 10 }, { 6, 0 } }, "20 leggings")
        w.Set(LEGS, e[1])
        H.same({ { w.Uses(LEGS) }, { w.Uses(HIDE) } }, { { 10, e[2] }, { 6, 0 } }, e[1] .. " leggings after it")
    end
    -- a pick frozen since the plan cures all it needs: it takes none of yours
    local w = Cured(10, { { LEGS, 10 }, { HIDE, 8 } }, { { LEGS, 1 }, { HIDE, 1 } })
    H.eq((w.FM.FreezePick(HIDE)), true, "frozen")
    w.Set(LEGS, 12)
    H.same({ { w.Uses(LEGS) }, { w.Uses(HIDE) } }, { { 10, 2 }, { 0, 8 } }, "the frozen pick cures its own")
    -- the leggings before the hides cure 2 for 1: the hides use the other one, as in the next plan
    w = Cured(23, { { LEGS, 11 }, { HIDE, 4 } }, { { LEGS, 1 }, { HIDE, 3 } })
    w.Set(LEGS, 12)
    H.same({ { w.Uses(LEGS) }, { w.Uses(HIDE) } }, { { 11, 2 }, { 12, 0 } }, "a spare one")
    w.Set(HIDE, 9)
    H.same({ w.Uses(HIDE) }, { 13, 14 }, "used")
end)

-- Every amount you change in a plan nothing happened to since: no unit of yours is another pick's too (but those of an added
-- one, which comes before the plan's own), none is left over while the pick cures more, nor a spare one of the picks before it
H.test("links: a changed amount uses each unit once and leaves none over, whatever is frozen and added (random sessions)", function()
    local edits, cured, wrong = 0, 0, {}
    for seed = 1, 80 do
        math.randomseed(seed) for _ = 1, 5 do math.random() end
        local R = math.random
        local bags, need = R(0, 40), { [LEGS] = R(1, 4), [HIDE] = R(1, 3), [BELT] = R(1, 3) }
        local w = Cured(bags, {}, { { LEGS, need[LEGS] }, { HIDE, need[HIDE] } })
        local FM, env, first = w.FM, w.env, false -- first: a pick has units that the plan gave another one too
        for step = 1, 9 do
            local what, key = R(1, 10), ({ LEGS, HIDE, BELT })[R(1, w.Pick(BELT) and 3 or 2)]
            local p = w.Pick(key)
            if what == 1 then
                first = first or p and p.extra
                FM.FreezePick(key)
            elseif what == 2 then FM.UnfreezePick(key)
            elseif what == 3 then env.clock = env.clock + 600 w.Plan()
            elseif what == 4 and seed % 2 == 0 and not w.Pick(BELT) then
                w.rows.crafts[3] = CuresIt(BELT, need[BELT])
                FM.sources.byKey[BELT], first = w.rows.crafts[3].craft, true
                H.eq((FM.AddSetPick(BELT, "craft", R(2, 9), nil, 0)), true, "added")
            elseif p and not p.extra and not p.frozen then
                local n, had = R(1, 14), (w.Uses(key))
                w.Set(key, n)
                local own, craft = w.Uses(key)
                local before, after, spare, there, seen = 0, 0, 0, 0, false
                for _, q in ipairs(FM.trade.picks) do
                    if q.key == key then seen = true elseif not q.extra then
                        local yours, left = (w.Uses(q.key)), select(2, FM.TookOwn(q))[CURED] or 0
                        if q.frozen then left = math.min(left, yours) end -- (it takes fewer of yours for them)
                        if q.frozen or not seen then before = before + yours else after = after + yours end
                        spare, there = spare + left, there + (seen and 0 or left)
                    end
                end
                edits, cured = edits + 1, cured + (craft > 0 and 1 or 0)
                local say = "seed " .. seed .. " step " .. step
                if own > math.max(0, bags + spare - before) or not first and own > had and own + before + after > bags + spare then wrong[#wrong + 1] = say .. ": twice" end
                if craft > 0 and own + before + after < bags + (first and 0 or there) then wrong[#wrong + 1] = say .. ": left over" end
                if own + craft < n * need[key] then wrong[#wrong + 1] = say .. ": too few" end
            end
            env.FlushTimers()
            env.clock = env.clock + 60
        end
    end
    H.eq(table.concat(wrong, ", "), "", "what does not hold")
    H.eq(edits > 200 and cured > 100, true, "enough of them: " .. edits .. ", " .. cured)
end)

-- What you cure yourself and sell after the plan: w.Cure makes 2 cured ones
local function CuredLive(...)
    local w = Cured(...)
    w.recipes = { { key = CURED, craft = { makes = 2 }, parts = { { key = SALT, n = 1 } } } }
    for _, row in ipairs(w.rows.crafts) do table.insert(w.recipes, row) end
    local function Tick()
        w.env.FlushTimers()
        w.env.clock = w.env.clock + 60
    end
    function w.Cure() w.Craft(CURED, 2) Tick() end
    function w.Sell(n) w.bags[CURED] = w.bags[CURED] - n Tick() end
    function w.Freeze(key, off) w.FM[off and "UnfreezePick" or "FreezePick"](key) Tick() end
    function w.NewPlan() w.env.clock = w.env.clock + 600 w.Plan() Tick() end
    return w
end

H.test("links: a changed amount counts a spare unit of crafts once, before and after it is crafted (FRV-1033)", function()
    -- frozen in the plan, then unfrozen: the unit its own crafts leave over is its own too
    local w = CuredLive(3, {}, { { LEGS, 1 } })
    w.Set(LEGS, 4)
    w.Freeze(LEGS)
    w.NewPlan()
    H.same({ w.Uses(LEGS) }, { 3, 2 }, "frozen")
    w.Freeze(LEGS, true)
    w.Set(LEGS, 5)
    H.same({ { w.Uses(LEGS) }, w.Pick(LEGS).invest }, { { 3, 2 }, PRICE[SALT] }, "all 3 units of yours")
    -- the spare unit of a frozen pick is cured already: it is one of those in your bags
    w = CuredLive(3, {}, { { LEGS, 1 }, { HIDE, 1 } })
    w.Set(LEGS, 4)
    w.Freeze(LEGS)
    w.bags[CURED] = 13
    w.NewPlan()
    w.Set(HIDE, 5)
    w.Cure()
    w.Sell(5)
    w.Set(HIDE, 9)
    H.same({ { w.Uses(HIDE) }, w.FM.LostUnits(w.Pick(HIDE), CURED) }, { { 6, 4 }, 0 }, "10 are there, the leggings need 4")
    -- so is the one of the pick you change
    w = CuredLive(13, { { LEGS, 10 }, { HIDE, 4 } }, { { LEGS, 1 }, { HIDE, 1 } })
    H.same({ w.Uses(HIDE) }, { 3, 2 }, "the leggings have 10")
    w.Set(LEGS, 5)
    w.Cure()
    w.Sell(5)
    w.Set(HIDE, 6)
    H.same({ { w.Uses(HIDE) }, w.FM.LostUnits(w.Pick(HIDE), CURED) }, { { 3, 4 }, 0 }, "10 are there, the leggings need 5")
    -- a pick frozen since the plan needs 1 of yours less for its spare unit
    w = CuredLive(1, { { LEGS, 3 }, { HIDE, 4 } }, { { LEGS, 1 }, { HIDE, 1 } })
    w.Set(LEGS, 4)
    H.same({ { w.Uses(LEGS) }, { w.Uses(HIDE) } }, { { 1, 4 }, { 0, 4 } }, "one is spare since")
    w.Freeze(LEGS)
    w.Set(HIDE, 5)
    H.same({ w.Uses(HIDE) }, { 1, 4 }, "for the hides")
    -- a spare unit that stands in for one you sold is not there for the pick
    w = CuredLive(11, { { LEGS, 10 }, { HIDE, 2 } }, { { LEGS, 1 }, { HIDE, 1 } })
    H.same({ { w.Uses(LEGS) }, { w.Uses(HIDE) } }, { { 10, 0 }, { 1, 2 } }, "the hides leave one over")
    w.Freeze(HIDE)
    w.Sell(1)
    H.eq(w.FM.LostUnits(w.Pick(LEGS), CURED) + w.FM.LostUnits(w.Pick(HIDE), CURED), 0, "it makes up for the one sold")
    w.Set(LEGS, 11)
    H.same({ w.Uses(LEGS) }, { 10, 2 }, "one more is cured")
end)

-- Amounts changed before and after a pick is frozen, a new plan is made and it is unfrozen, with units cured, used and sold
-- between: the pick cures as few as it can with the units that are there for it, and none too few
H.test("links: a changed amount cures what is not there and no more, after crafts and sales (random sessions)", function()
    local edits, wrong = 0, {}
    for seed = 1, 90 do
        math.randomseed(seed) for _ = 1, 5 do math.random() end
        local R = math.random
        local need, two = { [LEGS] = R(1, 4), [HIDE] = R(1, 3) }, R(1, 2) == 2
        local w = CuredLive(R(0, 16), {}, { { LEGS, need[LEGS] }, two and { HIDE, need[HIDE] } or nil })
        local FM, loose = w.FM, false -- loose: units were cured that no pick needs, which the plan knew nothing of
        -- of a pick: the units it has a claim on, those its crafts left need, those it still cures, the spare ones of these
        local function Now(p)
            local own, all, used, made, others = FM.PlanLinks().Uses(p, CURED)
            if FM.PickDone(p) then return 0, 0, 0, 0 end
            local cure = math.max(0, (p.mats[CURED].craft or 0) - made)
            local spare = math.min(cure, select(2, FM.TookOwn(p))[CURED] or 0)
            return math.max(0, math.min(own + made - used + others, all - used)), all - used, cure, p.frozen and math.min(spare, own) or spare
        end
        local one = two and R(1, 2) == 2 and HIDE or LEGS
        for step, what in ipairs({ "set", "freeze", "plan", "unfreeze", "set", "set" }) do
            local key = what == "set" and two and R(1, 3) == 1 and (one == LEGS and HIDE or LEGS) or one
            local p = w.Pick(key)
            if what == "freeze" then w.Freeze(key)
            elseif what == "unfreeze" then w.Freeze(key, true)
            elseif what == "plan" then
                w.NewPlan()
                loose = false
            elseif p and not p.extra and not p.frozen and not FM.PickDone(p) then
                local entry = FM.trade.pickFrozenTook and FM.trade.pickFrozenTook[key]
                local had = math.max((Now(p)), entry and entry.stock and entry.stock[CURED] or 0)
                local done = FM.SetPickAmount(key, R(1, 14)) -- (not below what is crafted)
                w.env.FlushTimers()
                w.env.clock = w.env.clock + 60
                p = w.Pick(key)
                local _, needs, cure = Now(p)
                local there, seen = w.bags[CURED], false
                for _, q in ipairs(FM.trade.picks) do
                    seen = seen or q == p
                    if q ~= p and not q.extra then
                        local claim, _, _, spare = Now(q)
                        there = there - claim + ((q.frozen or not seen) and spare or 0)
                    end
                end
                local function Runs(units) return math.max(0, math.ceil((needs - units) / 2)) end
                local runs, say = math.ceil(cure / 2), "seed " .. seed .. " step " .. step
                if done and runs < Runs(math.max(had, there)) then wrong[#wrong + 1] = say .. ": too few" end
                if done and runs > Runs(there) and not loose then wrong[#wrong + 1] = say .. ": too many" end
                edits = edits + (done and 1 or 0)
            end
            local event, crafter = R(1, 8), w.Pick(one)
            if event <= 2 then
                local open = false
                for _, q in ipairs(FM.trade.picks) do open = open or not q.extra and select(3, Now(q)) >= 2 end
                loose = loose or not open
                w.Cure()
            elseif event == 3 and w.bags[CURED] > 0 then w.Sell(math.min(w.bags[CURED], R(1, 5)))
            elseif event == 4 and crafter and not crafter.extra and not FM.PickDone(crafter) and w.bags[CURED] >= need[one] then
                w.Craft(one, 1)
                w.env.FlushTimers()
                w.env.clock = w.env.clock + 60
            end
        end
    end
    H.eq(table.concat(wrong, ", "), "", "what does not hold")
    H.eq(edits > 150, true, "enough of them: " .. edits)
end)

-- What an amount set of a pick makes of it: { its units of yours, its Invest, units of the others missing }
local function SetTo(w, key, n, item)
    H.eq((w.FM.SetPickAmount(key, n)), true, n .. " of " .. key)
    w.env.FlushTimers()
    local p, gone = w.Pick(key), 0
    for _, q in ipairs(w.FM.trade.picks) do gone = gone + w.FM.LostUnits(q, item) end
    return { (w.FM.PickNeeds(p, item)), p.invest, gone }
end

H.test("links: a changed amount keeps the units you crafted that the plan gave the pick while it was frozen (FRV-1033, review round 4 of PR 401)", function()
    -- 17 units crafted for 2 frozen hides that take 10; unfrozen, 4 hides take 20: the 17 and 3 to buy
    local w = FiveEach(0, { { HIDE, 2 } }, { HIDE })
    local FM, env = w.FM, w.env
    local function Tick(secs) env.FlushTimers() env.clock = env.clock + (secs or 60) end
    FM.FreezePick(HIDE)
    Tick()
    w.Craft(MAT, 17)
    Tick(600)
    w.Plan()
    Tick()
    FM.UnfreezePick(HIDE)
    Tick()
    H.same(SetTo(w, HIDE, 4, MAT), { 17, 3 * PRICE[MAT], 0 }, "4 hides")
end)

H.test("links: a changed amount of a pick with a new target since the plan counts what its crafts used and what was bought (FRV-1033)", function()
    -- 12 there for 2 frozen hides, then 3 of them: the first takes 5, 3 are bought. Unfrozen, 5 hides take 25: the 12 and 13 to buy, of
    -- which 3 are bought
    local w = FiveEach(12, { { HIDE, 2 } }, { HIDE })
    local FM, env = w.FM, w.env
    local function Tick() env.FlushTimers() env.clock = env.clock + 60 end
    FM.FreezePick(HIDE)
    Tick()
    H.eq((FM.SetFrozenAmount(HIDE, 3)), true, "3 of it")
    Tick()
    w.Craft(HIDE, 1)
    Tick()
    w.Buy(MAT, 3)
    Tick()
    FM.UnfreezePick(HIDE)
    Tick()
    H.same(SetTo(w, HIDE, 5, MAT), { 12, 13 * PRICE[MAT], 0 }, "5 hides")
    H.eq(w.Left(HIDE, MAT), 10, "3 of the 13 are bought")
end)

H.test("links: a frozen pick's spare unit counts once beside a pick with a new target since the plan (FRV-1033, review round 4 of PR 401)", function()
    -- 4 leggings and 6 hides are frozen; the leggings' spare unit is crafted, 5 are sold: 10 there, 4 of them the leggings'
    local w = CuredLive(3, {}, { { LEGS, 1 }, { HIDE, 1 } })
    w.Set(LEGS, 4)
    w.Freeze(LEGS)
    w.bags[CURED] = 13
    w.NewPlan()
    w.Set(HIDE, 5)
    w.Freeze(HIDE)
    H.eq((w.FM.SetFrozenAmount(HIDE, 6)), true, "6 hides")
    w.env.FlushTimers()
    w.env.clock = w.env.clock + 60
    w.Cure()
    w.Sell(5)
    w.Freeze(HIDE, true)
    w.Set(HIDE, 9)
    local yours = w.Uses(HIDE)
    H.same({ yours, w.Pick(HIDE).invest }, { 6, 2 * PRICE[SALT] }, "9 hides: 6 of yours, 2 crafts")
    w.NewPlan()
    H.eq((w.Uses(HIDE)), 6, "the next plan says the same")
end)

H.test("links: a changed amount counts no spare unit another character's crafts leave, with your own stock counted alone (FRV-1033, review round 4 of PR 401)", function()
    -- Bankalt's one pair of leggings takes 1 of 2 cured; of your 4 the hides use 1, 3 are sold: 3 hides use 1 of yours and cure 2
    local w = CuredLive(4, {}, { { LEGS, 1 }, { HIDE, 1 } })
    local FM, craft = w.FM, w.rows.crafts[1].craft
    craft.other, craft.char, craft.charName = true, "Bankalt", "Bankalt"
    FM.OtherCharsStock = function() return {}, 0, 0 end
    FM.GetSettings().tableChar = FM.CHAR_ALL
    w.NewPlan()
    w.Set(LEGS, 1)
    w.Set(HIDE, 1)
    H.same({ w.Pick(LEGS).char, w.Pick(LEGS).mats[CURED].craft, (w.Uses(HIDE)) }, { "Bankalt", 2, 1 }, "as planned")
    w.Sell(3)
    w.Set(HIDE, 3)
    H.same({ w.Uses(HIDE) }, { 1, 2 }, "3 hides")
end)

H.test("links: a changed amount takes none of the units a Stock pick lists, some of yours sold since the plan (FRV-1033)", function()
    -- 28 there: 11 for the leggings, 11 the Stock pick lists, 6 for 2 hides. 3 are sold, 10 leggings fewer: 25 there, 1 and 11 not for the
    -- hides, so 14 of them (42 units) use 13 and cure the rest
    local w = CuredLive(28, {}, { { LEGS, 1 }, { HIDE, 3 } })
    local FM = w.FM
    w.rows.crafts[3] = { key = CURED, craft = { makes = 2, prof = "lw", recipe = "Cured", profName = "Leatherworking", skillNow = 150 }, learned = true,
        sell = PRICE[CURED], usual = PRICE[CURED], cost = 5000, profit = PRICE[CURED] * 0.95 - 5000, qty = 50, own = 0, sold12 = 43 / 2,
        parts = { { key = SALT, n = 0.5, unit = PRICE[SALT], src = "ah" } } }
    w.NewPlan()
    local stock = w.Pick(CURED)
    H.same({ stock.kind, stock.held, (w.Uses(LEGS)), (w.Uses(HIDE)) }, { "stock", 11, 11, 6 }, "the plan")
    w.Set(HIDE, 10)
    w.Sell(3)
    w.Set(LEGS, 1)
    w.Set(HIDE, 14)
    H.same({ w.Uses(HIDE) }, { 13, 30 }, "14 hides")
end)

H.test("links: a changed amount uses none of yours with \"Exclude stock for crafting\" on (review round 5 of PR 401)", function()
    local w = FiveEach(20, { { HIDE, 2 } }, { HIDE })
    w.FM.FilterSet("picks").noStock = true
    w.Plan()
    H.same(SetTo(w, HIDE, 3, MAT), { 0, 15 * PRICE[MAT], 0 }, "3 hides")
end)

H.test("links: a changed amount uses none of the units another character's pick has (review round 5 of PR 401)", function()
    for _, bought in ipairs({ true, false }) do
        -- 10 units bought for Bankalt's 2 leggings, or 10 of yours its plan set aside
        local w = FiveEach(bought and 0 or 10, { { LEGS, 2 }, { HIDE, 2 } }, { LEGS, HIDE })
        local FM, craft = w.FM, w.rows.crafts[1].craft
        craft.other, craft.char, craft.charName = true, "Bankalt", "Bankalt"
        FM.OtherCharsStock = function() return {}, 0, 0 end
        FM.GetSettings().tableChar = FM.CHAR_ALL
        FM.FilterSet("picks").allStock = not bought
        w.Plan()
        H.eq(SetTo(w, LEGS, 2, MAT)[1], bought and 0 or 10, "Bankalt's leggings")
        if bought then w.Buy(MAT, 10) end
        H.eq(w.Left(LEGS, MAT), bought and 0 or nil, "nothing to buy for them")
        H.same(SetTo(w, HIDE, 3, MAT), { 0, 15 * PRICE[MAT], 0 }, "3 hides, bought " .. tostring(bought))
    end
end)

H.test("links: a changed amount uses what the plan left of an item a Stock pick lists, also with none on the AH (review round 5 of PR 401)", function()
    for _, listed in ipairs({ 0, 3, 50 }) do
        local w = World({}, { bags = { [SALT] = 40 }, rows = function(rows) rows[3], rows[2] = nil, nil end })
        local FM, Get = w.FM, w.view.Get
        w.view.Get = function(key)
            local v = Get(key)
            if key == SALT then v.ladder = { { PRICE[SALT], listed } } end
            return v
        end
        w.Plan()
        w.rows.crafts[2] = Craft(LEGS, { { SALT, 5 } })
        FM.sources.byKey[LEGS] = w.rows.crafts[2].craft
        H.eq((FM.AddSetPick(LEGS, "craft", 2, nil, 9)), true, "added")
        w.env.FlushTimers()
        H.eq(w.Pick(SALT).kind, "stock", "a Stock pick of the salt")
        H.same(SetTo(w, LEGS, 4, SALT), { 20, 0, 0 }, "4 leggings, " .. listed .. " salt on the AH")
        H.same({ w.Pick(LEGS).made, w.Pick(LEGS).amountNote }, { 4 }, "all 4 of them")
    end
end)

H.test("links: an amount lowered below what is bought keeps it all as bought (review round 5 of PR 401)", function()
    for _, n in ipairs({ 11, 13, 14, 20 }) do
        local w = FiveEach(0, { { HIDE, 4 } }, { HIDE })
        w.Buy(MAT, n)
        w.env.clock = w.env.clock + 60
        H.same(SetTo(w, HIDE, 2, MAT), { 0, 10 * PRICE[MAT], 0 }, "2 hides, " .. n .. " bought")
        H.eq(w.Left(HIDE, MAT), 0, "nothing to buy, " .. n .. " bought")
    end
end)

H.test("links: a changed amount takes none of the units you crafted that a frozen pick counts on (FRV-1033)", function()
    -- 4 each for the leggings, 3 each for the hides. 35 are there: 15 for the frozen hides (6 bought, 9 crafted since), 20 for the leggings
    local w = World({}, { bags = { [MAT] = 12 }, rows = function(rows)
        rows[1], rows[2], rows[3] = Craft(LEGS, { { MAT, 4 } }), Craft(HIDE, { { MAT, 3 } }), nil
    end })
    local FM, env = w.FM, w.env
    local function Tick(secs) env.FlushTimers() env.clock = env.clock + (secs or 60) end
    FM.FreezePick(LEGS)
    Tick()
    w.Craft(MAT, 12)
    Tick(600)
    w.Plan()
    Tick()
    FM.SetFrozenAmount(LEGS, 4)
    Tick()
    w.Buy(MAT, 6)
    Tick()
    FM.UnfreezePick(LEGS)
    Tick()
    w.Craft(MAT, 9)
    Tick()
    w.bags[MAT] = w.bags[MAT] - 4
    Tick()
    H.same({ w.bags[MAT], w.Pick(HIDE).frozen, w.Left(HIDE, MAT) }, { 35, true, 18 }, "the hides buy 18 more of their 33")
    H.same(SetTo(w, LEGS, 10, MAT), { 20, 20 * PRICE[MAT], 0 }, "10 leggings")
    H.eq(w.Left(HIDE, MAT), 18, "the hides still buy 18")
end)

H.test("links: a changed amount uses what was bought for a frozen pick before its new target (FRV-1033)", function()
    -- 3 frozen hides buy all their 15, at the AH or from a vendor; then a new target. Unfrozen, 4 hides take 20: these 15 and 5 to buy
    for _, vendor in ipairs({ false, true }) do
        local w = FiveEach(0, { { HIDE, 3 } }, { HIDE })
        local FM, env = w.FM, w.env
        local at
        if vendor then
            FM.VendorUnit = function(key) return key == MAT and PRICE[MAT] / 2 or nil end
            FM.VendorBoughtSince = function(item, since) return at and item == MAT and since <= at and 15 or 0 end
            w.Plan()
        end
        local function Tick() env.FlushTimers() env.clock = env.clock + 60 end
        FM.FreezePick(HIDE)
        Tick()
        if vendor then at, w.bags[MAT] = env.clock, 15 else w.Buy(MAT, 15) end
        Tick()
        H.eq((FM.SetFrozenAmount(HIDE, 2)), true, "2 of it")
        Tick()
        FM.UnfreezePick(HIDE)
        Tick()
        local unit = vendor and PRICE[MAT] / 2 or PRICE[MAT]
        H.same(SetTo(w, HIDE, 4, MAT), { 15, 5 * unit, 0 }, "4 hides, from a vendor " .. tostring(vendor))
    end
end)

H.test("links: a raised amount uses what was bought for a frozen pick that needs fewer since (FRV-1033)", function()
    -- 20 bought for 4 frozen hides, which then are 2: 10 of them are free for the leggings
    local w = FiveEach(0, { { HIDE, 4 }, { LEGS, 2 } }, { HIDE, LEGS })
    local FM, env = w.FM, w.env
    local function Tick() env.FlushTimers() env.clock = env.clock + 60 end
    FM.FreezePick(HIDE)
    Tick()
    w.Buy(MAT, 20)
    Tick()
    H.eq((FM.SetFrozenAmount(HIDE, 2)), true, "2 of them")
    Tick()
    for _, n in ipairs({ 3, 4, 1, 3 }) do -- (again and again: they count once)
        local own = math.min(10, 5 * n)
        H.same(SetTo(w, LEGS, n, MAT), { own, (5 * n - own) * PRICE[MAT], 0 }, n .. " leggings")
        H.eq(w.Left(HIDE, MAT) or 0, 0, "the hides buy nothing again")
        Tick()
    end
end)

H.test("links: a raised amount keeps its own purchases bought beside a frozen pick that needs fewer since (FRV-1085)", function()
    -- 30 bought: 20 for 4 frozen hides, 10 for the leggings. The hides then are 2, so 10 are free: 3 leggings use these and
    -- 5 of the units bought for them, at their price. A hide crafted before that changes nothing: its 5 are the hides'
    for _, crafted in ipairs({ false, true }) do
        local w = FiveEach(0, { { HIDE, 4 }, { LEGS, 2 } }, { HIDE, LEGS })
        local FM, env = w.FM, w.env
        local function Tick() env.FlushTimers() env.clock = env.clock + 60 end
        FM.FreezePick(HIDE)
        Tick()
        w.Buy(MAT, 30)
        Tick()
        if crafted then w.Craft(HIDE, 1) Tick() end
        H.eq((FM.SetFrozenAmount(HIDE, 2)), true, "2 of them")
        Tick()
        local what = crafted and "3 leggings, a hide crafted" or "3 leggings"
        H.same(SetTo(w, LEGS, 3, MAT), { 10, 5 * PRICE[MAT], 0 }, what)
        H.eq(w.Left(LEGS, MAT), 0, what .. ": nothing left to buy")
        -- the hides, unfrozen, are 1: 5 more are free. 4 leggings use 15 and 5 of the units bought for them
        if not crafted then
            Tick()
            FM.UnfreezePick(HIDE)
            Tick()
            H.same(SetTo(w, HIDE, 1, MAT), { 5, 0, 0 }, "1 hide")
            Tick()
            H.same(SetTo(w, LEGS, 4, MAT), { 15, 5 * PRICE[MAT], 0 }, "4 leggings")
            H.same({ w.Left(HIDE, MAT) or 0, w.Left(LEGS, MAT) }, { 0, 0 }, "4 leggings: nothing left to buy")
        end
    end
end)

H.test("links: a lowered amount keeps its own purchases bought beside a frozen pick whose new target has the plan's units (FRV-1085)", function()
    -- the 10 there are the 2 frozen hides', the salts buy 10. The hides then are 3: 15 bought, 5 of them for the hides. 1 salt
    -- uses 5 of its 10, at their price
    local w = FiveEach(10, { { HIDE, 2 }, { SALT, 2 } }, { HIDE, SALT })
    local FM, env = w.FM, w.env
    local function Tick(secs) env.FlushTimers() env.clock = env.clock + (secs or 60) end
    H.same({ (FM.FreezePick(HIDE)), (FM.FreezePick(SALT)) }, { true, true }, "both frozen")
    Tick(600)
    w.Plan()
    Tick()
    H.eq((FM.SetFrozenAmount(HIDE, 3)), true, "3 hides")
    Tick()
    w.Buy(MAT, 15)
    Tick()
    FM.UnfreezePick(SALT)
    Tick()
    H.same(SetTo(w, SALT, 1, MAT), { 0, 5 * PRICE[MAT], 0 }, "1 salt")
    H.same({ w.Left(HIDE, MAT) or 0, w.Left(SALT, MAT) }, { 0, 0 }, "nothing left to buy")
end)

H.test("links: a raised amount buys nothing again that you bought from a vendor and it buys at the AH (FRV-1085)", function()
    -- the cheap units are at the AH, a vendor has the item at half as much again. The hides, 4 of them planned, are 2 then: 10 of
    -- the units bought are free
    local function Bought(amounts, keys, ah, vendor)
        local w = FiveEach(0, amounts, keys)
        local FM, env, at = w.FM, w.env, nil
        w.Cheap(40)
        FM.VendorUnit = function(key) return key == MAT and PRICE[MAT] * 1.5 or nil end
        FM.VendorBoughtSince = function(item, since) return at and item == MAT and since <= at and vendor or 0 end
        local function Tick() env.FlushTimers() env.clock = env.clock + 60 end
        w.Plan()
        FM.FreezePick(HIDE)
        Tick()
        if ah > 0 then w.Buy(MAT, ah) end
        at = env.clock
        w.bags[MAT] = w.bags[MAT] + vendor
        Tick()
        H.eq((FM.SetFrozenAmount(HIDE, 2)), true, "2 hides")
        Tick()
        return w
    end
    -- 20 at the AH for the hides, 10 from the vendor: 3 leggings would buy 5 at the AH again
    local w = Bought({ { HIDE, 4 }, { LEGS, 2 } }, { HIDE, LEGS }, 20, 10)
    H.same(SetTo(w, LEGS, 3, MAT), { 15, 0, 0 }, "3 leggings, the last 10 units from the vendor")
    H.eq(w.Left(LEGS, MAT) or 0, 0, "nothing left to buy")
    -- 30 at the AH, 10 from the vendor: with 5 of the 30 for the leggings the salts after them would buy 5 again
    w = Bought({ { HIDE, 4 }, { LEGS, 2 }, { SALT, 2 } }, { HIDE, LEGS, SALT }, 30, 10)
    H.same(SetTo(w, LEGS, 3, MAT), { 15, 0, 0 }, "3 leggings, the salts after them")
    H.same({ w.Left(LEGS, MAT) or 0, w.Left(SALT, MAT) }, { 0, 0 }, "nothing left to buy for either")
    -- 40 at the AH, 10 from the vendor: enough for both, so the leggings use the 10 the hides leave and buy 5
    w = Bought({ { HIDE, 4 }, { LEGS, 2 }, { SALT, 2 } }, { HIDE, LEGS, SALT }, 40, 10)
    H.same(SetTo(w, LEGS, 3, MAT), { 10, 5 * PRICE[MAT], 0 }, "3 leggings, enough bought at the AH")
    H.same({ w.Left(LEGS, MAT), w.Left(SALT, MAT) }, { 0, 0 }, "nothing left to buy then either")
end)

H.test("links: a raised amount makes as many and crafts nothing when its material is not to buy any more or cheaper to craft by now (FRV-1085, review round 1 of PR 506)", function()
    -- as above, 30 bought and 10 of them free; the newest scan lists none of the material, then 3: with 10 of yours and 5 to
    -- buy only 2 leggings could be made
    for _, left in ipairs({ 0, 3 }) do
        local w = FiveEach(0, { { HIDE, 4 }, { LEGS, 2 } }, { HIDE, LEGS })
        local FM, env, Get = w.FM, w.env, w.view.Get
        local function Tick() env.FlushTimers() env.clock = env.clock + 60 end
        FM.FreezePick(HIDE)
        Tick()
        w.Buy(MAT, 30)
        Tick()
        H.eq((FM.SetFrozenAmount(HIDE, 2)), true, "2 hides")
        Tick()
        w.view.Get = function(key)
            local v = Get(key)
            if key == MAT then v.ladder = left > 0 and { { PRICE[MAT], left } } or {} end
            return v
        end
        H.same(SetTo(w, LEGS, 3, MAT), { 15, 0, 0 }, left .. " listed: all units of yours")
        H.same({ w.Pick(LEGS).made, w.Left(LEGS, MAT) or 0 }, { 3, 0 }, left .. " listed: 3 leggings, nothing to buy")
    end
    -- 12 cured ones bought at 10s for 8 hides and 2 leggings; the hides then are 4, and a cured one costs 2g: the leggings'
    -- own 4 are not cured again, also with the salt for it in the bags
    local w = Cured(0, { { HIDE, 8 }, { LEGS, 2 } }, { { HIDE, 1 }, { LEGS, 2 } })
    local FM, env, Get, price = w.FM, w.env, w.view.Get, 1000
    local function Tick() env.FlushTimers() env.clock = env.clock + 60 end
    w.view.Get = function(key)
        local v = Get(key)
        if key == CURED then v.ladder = { { price, 1000 } } end
        return v
    end
    w.bags[SALT] = 20
    w.Plan()
    Tick()
    H.same({ w.Left(HIDE, CURED), w.Left(LEGS, CURED) }, { 8, 4 }, "bought, not cured")
    FM.FreezePick(HIDE)
    Tick()
    w.Buy(CURED, 12)
    Tick()
    H.eq((FM.SetFrozenAmount(HIDE, 4)), true, "4 hides")
    Tick()
    price = 20000
    H.same(SetTo(w, LEGS, 4, CURED), { 8, 0, 0 }, "4 leggings: all units of yours")
    H.same({ w.Pick(LEGS).made, w.Pick(LEGS).mats[CURED].craft or 0, w.Left(LEGS, CURED) or 0 }, { 4, 0, 0 }, "4 leggings, nothing to cure")
end)

H.test("links: a raised amount uses what a frozen pick that needs fewer since leaves, beside one whose new target took units you gathered (FRV-1033, review round 7 of PR 401)", function()
    -- 20 bought for 4 frozen hides, 15 more gathered, which 3 frozen salts take. The hides then are 2, so 10 are free: 3
    -- leggings use these and buy 5
    local w = FiveEach(0, { { HIDE, 4 }, { SALT, 2 }, { LEGS, 2 } }, { HIDE, SALT, LEGS })
    local FM, env = w.FM, w.env
    local function Tick() env.FlushTimers() env.clock = env.clock + 60 end
    FM.FreezePick(HIDE)
    Tick()
    FM.FreezePick(SALT)
    Tick()
    w.Buy(MAT, 20)
    Tick()
    w.bags[MAT] = w.bags[MAT] + 15
    Tick()
    H.eq((FM.SetFrozenAmount(SALT, 3)), true, "3 salts")
    Tick()
    H.eq((FM.SetFrozenAmount(HIDE, 2)), true, "2 hides")
    Tick()
    H.same(SetTo(w, LEGS, 3, MAT), { 10, 5 * PRICE[MAT], 0 }, "3 leggings")
    H.eq(w.Left(LEGS, MAT), 5, "5 still to buy")
end)

H.test("links: units bought beyond the plan stay bought when you change an amount (FRV-1033)", function()
    -- the leggings use the 5 there, 2 hides buy 10. 30 bought: 3 leggings use the 5 and 10 of these, at their price
    local w = FiveEach(5, { { HIDE, 2 }, { LEGS, 1 } }, { HIDE, LEGS })
    local FM, env = w.FM, w.env
    env.clock = env.clock + 60
    w.Buy(MAT, 30)
    env.clock = env.clock + 60
    H.same(SetTo(w, LEGS, 3, MAT), { 5, 10 * PRICE[MAT], 0 }, "3 leggings")
    H.same({ FM.TookOwn(w.Pick(LEGS))[MAT], w.Left(LEGS, MAT) }, { 5, 0 }, "5 of yours, nothing left to buy")
end)

H.test("links: units bought before a frozen pick's new target and sold since are bought again (FRV-1033)", function()
    -- 20 bought for 4 frozen hides, which then are 2: 3 leggings use the other 10. These sold, 4 leggings buy all their 20
    local w = FiveEach(0, { { HIDE, 4 }, { LEGS, 2 } }, { HIDE, LEGS })
    local FM, env = w.FM, w.env
    local function Tick() env.FlushTimers() env.clock = env.clock + 60 end
    FM.FreezePick(HIDE)
    Tick()
    w.Buy(MAT, 20)
    Tick()
    H.eq((FM.SetFrozenAmount(HIDE, 2)), true, "2 of them")
    Tick()
    H.same(SetTo(w, LEGS, 3, MAT), { 10, 5 * PRICE[MAT], 0 }, "3 leggings")
    w.bags[MAT] = w.bags[MAT] - 10
    Tick()
    H.same(SetTo(w, LEGS, 4, MAT), { 0, 20 * PRICE[MAT], 0 }, "4 leggings")
end)

H.test("links: a changed amount leaves the units bought for another character's pick, some of yours used since (FRV-1033)", function()
    -- 20 bought for your 4 frozen hides, which then are 2 and crafted; then 10 for another character's 2 leggings. Which of
    -- the 20 left are for these is not known: 2 salts buy their 10
    local w = FiveEach(0, { { HIDE, 4 }, { LEGS, 2 }, { SALT, 1 } }, { HIDE, LEGS, SALT })
    local FM, env, craft = w.FM, w.env, w.rows.crafts[2].craft
    craft.other, craft.char, craft.charName = true, "Bankalt", "Bankalt"
    FM.OtherCharsStock = function() return {}, 0, 0 end
    FM.GetSettings().tableChar = FM.CHAR_ALL
    w.Plan()
    local function Tick() env.FlushTimers() env.clock = env.clock + 60 end
    Tick()
    H.eq((FM.FreezePick(HIDE)), true, "frozen")
    Tick()
    w.Buy(MAT, 20)
    Tick()
    H.eq((FM.SetFrozenAmount(HIDE, 2)), true, "2 of them")
    Tick()
    w.Craft(HIDE, 2)
    Tick()
    w.Buy(MAT, 10)
    Tick()
    H.eq(w.bags[MAT], 20, "20 there")
    H.eq((FM.SetPickAmount(SALT, 2)), true, "2 salts")
    Tick()
    H.same({ FM.TookOwn(w.Pick(SALT))[MAT] or 0, w.Pick(SALT).invest }, { 0, 10 * PRICE[MAT] }, "none of them is yours to use")
end)

H.test("links: an amount changed twice counts each unit bought once (FRV-1033)", function()
    -- 25 there for 5 leggings, 30 bought at a vendor for 4 hides and 2 salts. Then 2 leggings, and the hides are crafted: 35
    -- there, 10 of them the leggings'
    local w = FiveEach(25, { { LEGS, 5 }, { HIDE, 4 }, { SALT, 2 } }, { LEGS, HIDE, SALT })
    local FM, env, at = w.FM, w.env, nil
    FM.VendorUnit = function(key) return key == MAT and PRICE[MAT] / 2 or nil end
    FM.VendorBoughtSince = function(item, since) return at and item == MAT and since <= at and 30 or 0 end
    local function Tick(secs) env.FlushTimers() env.clock = env.clock + (secs or 60) end
    Tick(600)
    w.Plan()
    Tick()
    at, w.bags[MAT] = env.clock, 55
    Tick()
    H.eq((FM.SetPickAmount(LEGS, 2)), true, "2 leggings")
    Tick()
    w.Craft(HIDE, 4)
    Tick()
    for _, n in ipairs({ 4, 7, 6 }) do
        H.eq((FM.SetPickAmount(SALT, n)), true, n .. " of the salt")
        Tick()
        local p, buys = w.Pick(SALT), 0
        for _, e in ipairs(p.purchases or {}) do
            if e.key == MAT then buys = buys + math.max(0, (e.vendor or 0) - FM.UnitsBought(p, FM.VendorKey(MAT), true)) end
        end
        H.same({ buys, FM.LostUnits(p, MAT) }, { math.max(0, 5 * n - 25), 0 }, n .. " of the salt: 25 are there for it")
    end
end)

H.test("links: a raised amount uses nothing bought for another character's pick, nor with \"Exclude stock for crafting\" on (FRV-1033)", function()
    -- 20 bought for 4 frozen leggings, which then are 2 (or 5): the hides buy all their 15
    for _, e in ipairs({ { "Bankalt", 2 }, { "Bankalt", 5 }, { nil, 2, true } }) do
        local char, target, noStock = e[1], e[2], e[3]
        local w = FiveEach(0, { { LEGS, 4 }, { HIDE, 2 } }, { LEGS, HIDE })
        local FM, env, craft = w.FM, w.env, w.rows.crafts[1].craft
        if char then
            craft.other, craft.char, craft.charName = true, char, char
            FM.OtherCharsStock = function() return {}, 0, 0 end
            FM.GetSettings().tableChar = FM.CHAR_ALL
        end
        FM.FilterSet("picks").noStock = noStock
        w.Plan()
        local function Tick() env.FlushTimers() env.clock = env.clock + 60 end
        H.eq((FM.FreezePick(LEGS)), true, "frozen")
        Tick()
        w.Buy(MAT, 20)
        Tick()
        H.eq((FM.SetFrozenAmount(LEGS, target)), true, target .. " of them")
        Tick()
        H.same(SetTo(w, HIDE, 3, MAT), { 0, 15 * PRICE[MAT], 0 }, string.format("3 hides, %s's leggings now %d", char or "your", target))
    end
end)

H.test("links: a changed amount is made from your units alone when the AH has none, but for a frozen pick's (FRV-1033)", function()
    -- 30 there, set aside by the plan or crafted for no pick: 2 frozen leggings have 10, so 4 hides get 20
    for _, crafted in ipairs({ false, true }) do
        local what = crafted and ", crafted" or ", set aside"
        local w = FiveEach(crafted and 0 or 30, { { LEGS, 2 }, { HIDE, 2 } }, { LEGS, HIDE })
        local FM, env, Get = w.FM, w.env, w.view.Get
        local function Tick(secs) env.FlushTimers() env.clock = env.clock + (secs or 60) end
        FM.FreezePick(LEGS)
        FM.FreezePick(HIDE)
        Tick()
        if crafted then w.Craft(MAT, 30) end
        Tick(600)
        w.view.Get = function(key) local v = Get(key) if key == MAT then v.ladder = { { PRICE[MAT], 0 } } end return v end
        w.Plan()
        Tick()
        H.eq((FM.SetFrozenAmount(HIDE, 3)), true, "3 of them" .. what)
        Tick()
        FM.UnfreezePick(HIDE)
        Tick()
        for _, n in ipairs({ 4, 6 }) do
            H.same(SetTo(w, HIDE, n, MAT), { 20, 0, 0 }, n .. " hides" .. what)
            H.same({ w.Pick(HIDE).made, w.Left(LEGS, MAT) or 0 }, { 4, 0 }, n .. " hides: 4 can be made, the leggings buy nothing" .. what)
        end
    end
end)

H.test("links: a changed amount with none on the AH leaves another pick the units crafted for no pick since (FRV-1033)", function()
    -- 20 crafted for 4 frozen hides, the leggings buy 10. 10 more crafted since are the leggings', 3 are sold: 17 are left for
    -- the hides
    local w = FiveEach(0, { { HIDE, 4 }, { LEGS, 2 } }, { HIDE, LEGS })
    local FM, env, Get = w.FM, w.env, w.view.Get
    local function Tick(secs) env.FlushTimers() env.clock = env.clock + (secs or 60) end
    FM.FreezePick(HIDE)
    Tick()
    w.Craft(MAT, 20)
    Tick(600)
    w.Plan()
    Tick()
    H.same({ w.Left(HIDE, MAT), w.Left(LEGS, MAT) }, { 0, 10 }, "the plan")
    w.view.Get = function(key) local v = Get(key) if key == MAT then v.ladder = { { PRICE[MAT], 0 } } end return v end
    H.eq((FM.SetFrozenAmount(HIDE, 2)), true, "2 of them")
    Tick()
    w.Craft(MAT, 10)
    Tick()
    w.bags[MAT] = w.bags[MAT] - 3
    FM.UnfreezePick(HIDE)
    Tick()
    H.eq(w.Left(LEGS, MAT), 0, "the leggings have theirs")
    H.same(SetTo(w, HIDE, 6, MAT), { 15, 0, 0 }, "6 hides: 3 can be made")
    H.eq(w.Left(LEGS, MAT), 0, "the leggings keep theirs")
end)

H.test("links: a changed amount of a pick that could only list what it made without its materials (FRV-1033)", function()
    -- none on the AH, 15 there for 3 frozen hides: 1 is made, then 2 are its target. Judged without the 10 left it crafts none
    -- and lists the one made: beside no pick that crafts, FM.PickLinks answers for none
    local w = FiveEach(15, { { HIDE, 3 } }, { HIDE })
    local FM, env, Get = w.FM, w.env, w.view.Get
    w.view.Get = function(key) local v = Get(key) if key == MAT then v.ladder = { { PRICE[MAT], 0 } } end return v end
    local function Tick(secs) env.FlushTimers() env.clock = env.clock + (secs or 60) end
    FM.FreezePick(HIDE)
    Tick()
    w.Craft(HIDE, 1)
    Tick(600)
    w.Plan()
    Tick()
    H.eq((FM.SetFrozenAmount(HIDE, 2)), true, "2 of it")
    Tick()
    FM.UnfreezePick(HIDE)
    Tick()
    H.eq((FM.SetPickAmount(HIDE, 3)), true, "3 of it")
    env.FlushTimers()
    H.same({ w.Pick(HIDE).kind, (FM.PickNeeds(w.Pick(HIDE), MAT)), w.Pick(HIDE).invest }, { "craft", 10, 0 }, "the 2 left to craft from the 10")
end)

H.test("links: a changed amount that your cured units cover has no craft in its Invest (FRV-1033)", function()
    -- 8 there, 1 set aside for 1 hide; 3 sold and 4 cured since: 9 hides are covered
    local w = CuredLive(9, {}, { { HIDE, 1 } })
    w.Set(HIDE, 1)
    w.Sell(4)
    w.Cure()
    w.Cure()
    w.Set(HIDE, 9)
    H.same({ { w.Uses(HIDE) }, w.Pick(HIDE).invest, w.FM.LostUnits(w.Pick(HIDE), CURED) }, { { 9, 0 }, 0, 0 }, "9 hides from the 9 there")
end)

-- (units crafted since the plan wait for the next one: they are crafted before it here)
H.test("links: a changed amount buys what the next plan buys, whatever you bought, used and sold since (random sessions)", function()
    local edits, wrong = 0, {}
    for seed = 1, 120 do
        math.randomseed(seed) for _ = 1, 5 do math.random() end
        local R = math.random
        local w = FiveEach(R(0, 30), { { HIDE, R(2, 6) }, { LEGS, R(2, 6) } }, { HIDE, LEGS })
        local FM, env = w.FM, w.env
        local function Tick(secs) env.FlushTimers() env.clock = env.clock + (secs or 60) end
        -- what both picks still buy of it
        local function Buys() return (w.Left(HIDE, MAT) or 0) + (w.Left(LEGS, MAT) or 0) end
        local function Events(craft)
            for _ = 1, R(1, 3) do
                local what, key = R(craft and 1 or 3, 5), R(1, 2) == 1 and HIDE or LEGS
                local p = w.Pick(key)
                if what <= 2 then w.Craft(MAT, R(1, 12))
                elseif what == 3 and Buys() > 0 then w.Buy(MAT, R(1, Buys()))
                elseif what == 4 and w.bags[MAT] >= 5 and not FM.PickDone(p) and FM.PickProgress(p) < p.made - 1 then w.Craft(key, 1)
                elseif what == 5 then w.bags[MAT] = math.max(0, w.bags[MAT] - R(1, 5)) end
                Tick()
            end
        end
        FM.FreezePick(HIDE)
        Tick()
        Events(true)
        Tick(600)
        w.Plan()
        Tick()
        Events()
        if R(1, 2) == 1 then FM.SetFrozenAmount(HIDE, R(3, 8)) Tick() Events() end
        local key = R(1, 2) == 1 and HIDE or LEGS
        if key == HIDE then FM.UnfreezePick(HIDE) Tick() end
        if FM.SetPickAmount(key, R(4, 12)) then
            Tick()
            edits = edits + 1
            local now = Buys()
            Tick(600)
            w.Plan()
            Tick()
            if w.Pick(HIDE) and w.Pick(LEGS) and now ~= Buys() then wrong[#wrong + 1] = string.format("seed %d: %d, %d after", seed, now, Buys()) end
        end
    end
    H.eq(table.concat(wrong, ", "), "", "what does not hold")
    H.eq(edits > 80, true, "enough of them: " .. edits)
end)

-- (freezing one from out of scope: what it needs is its own once the frozen pick that had it is unfrozen)
H.test("links: a frozen pick from out of scope keeps the units another frozen one had when that one is unfrozen (FRV-1028)", function()
    local w = Cured(3, {}, { { LEGS, 3 }, { HIDE, 3 } })
    local FM = w.FM
    H.same({ w.Pick(LEGS).extra or false, w.Pick(HIDE).extra }, { false, true }, "one is out of scope")
    for _, key in ipairs({ LEGS, HIDE }) do
        H.eq((FM.FreezePick(key)), true, "frozen")
        w.env.FlushTimers()
    end
    FM.UnfreezePick(LEGS)
    w.env.FlushTimers()
    w.Set(LEGS, 7)
    H.same({ { w.Uses(LEGS) }, { w.Uses(HIDE) } }, { { 0, 22 }, { 3, 0 } }, "the 3 are the frozen pick's")
end)

H.test("links: a recipe to learn that waits and gives its units away still pays for the recipe (FRV-748)", function()
    local w = World()
    local FM, now = w.FM, w.env.clock
    -- one listing brings 1000, the recipe costs 300 of it: Expected 700
    local function Expected(units, more)
        local giver = Pick(now, SALT, units, {}, { kind = "learn", wait = { T = 10000 }, expected = 700, waitListing = 1000 })
        for k, v in pairs(more or {}) do giver[k] = v end
        local picks = { giver, Pick(now, LEGS, 1, { { SALT, 1, 10000 } }) }
        for i, p in ipairs(picks) do p.rank = i end
        FM.trade = { picks = picks }
        FM.LinksStale()
        local links = FM.PickLinks(picks)
        H.eq(FM.KeptUnits(giver, links), 1, "one unit kept")
        return FM.PickExpected(giver, links)
    end
    -- the unit kept saves 1g and cost 5s
    Near(Expected(1), 10000 - 500 - 300, "all kept: no listing, the recipe still paid")
    Near(Expected(2), 1000 / 2 + 10000 - 500 - 300, "half kept")
    Near(Expected(1, { kind = "wait", expected = 1000 }), 10000 - 500, "a learned craft that waits")
end)

H.test("links: who gives and what is worth giving", function()
    local w = World()
    local FM, now = w.FM, w.env.clock
    local function Links(picks, ...)
        for i, p in ipairs(picks) do p.rank = i end
        FM.trade = { picks = picks }
        FM.LinksStale()
        return FM.LinksText(FM.PickLinks(picks, ...)) or "none"
    end
    local function Legs(more) return Pick(now, LEGS, 1, { { SALT, 2, 10000 } }, more) end
    H.eq(Links({ Pick(now, SALT, 1, {}), Legs() }), "201>202:201=1/0", "a craft")
    H.eq(Links({ Pick(now, SALT, 1, {}, { kind = "wait", wait = true, listAt = 10400 }), Legs() }), "201>202:201=1/0", "a wait for a little more")
    H.eq(Links({ Pick(now, SALT, 1, {}, { kind = "wait", wait = true, listAt = 20000 }), Legs() }), "none", "a wait for twice as much")
    H.eq(Links({ Pick(now, SALT, 1, {}, { kind = "flip" }), Legs() }), "none", "a flip sells what it buys")
    H.eq(Links({ Pick(now, SALT, 1, {}, { char = "Bankalt" }), Legs() }), "none", "another character's")
    H.eq(Links({ Pick(now, SALT, 1, {}), Legs({ kind = "flip" }) }), "none", "a pick that crafts nothing needs no material")
    H.eq(Links({ Pick(now, SALT, 1, {}), Legs({ mats = { [SALT] = { ah = 2, craft = 1 } } }) }), "none", "one that crafts it itself")
    w.bags[SALT] = 2
    local stock = Pick(now, SALT, 2, {}, { kind = "stock", held = 2, made = 0 })
    stock.target, stock.since = nil, nil
    H.eq(Links({ stock, Legs() }), "201>202:201=2/0", "a Stock pick's units")
    H.eq(FM.LinkSource(FM.PickLinks({ stock, Legs() }).list[1]), "you have (pick #1)", "which you have")
    H.eq(Links({ stock, Legs() }, true), "none", "Exclude stock for crafting: what you hold stays out")
    H.eq(Links({ Pick(now, SALT, 1, {}), Legs() }, true), "201>202:201=1/0", "what a pick makes does not")
    -- a pick frozen before 1.187 has no cost of its purchases: their price it buys up to
    local old = Legs()
    old.purchases[1].cost = nil
    H.eq(FM.PickInvest(old, FM.PickLinks({ Pick(now, SALT, 1, {}), old })), 10000, "its 'up to' price")
end)

H.test("links: never more than there is, never round in a circle (random picks)", function()
    local w = World()
    local FM, now = w.FM, w.env.clock
    for seed = 1, tonumber(os.getenv("LINKS_RUNS")) or 400 do
        math.randomseed(seed)
        local R = math.random
        local items = { "a", "b", "c", "d" }
        local picks = {}
        w.bags = {}
        FM.R().crafts = {}
        FM.CraftCooldown = function(craft) if craft and craft.cd then return 100, nil, craft.cd, "c" end end
        for _, key in ipairs(items) do
            FM.sources.byKey[key] = { makes = 1, cd = R(4) == 1 and R(0, 1) * 50 or nil }
            if R(5) > 1 then
                local buys = {}
                for _, other in ipairs(items) do
                    if other ~= key and R(2) == 1 then buys[#buys + 1] = { other, R(6), 500 * R(20) } end
                end
                local held = R(0, 2)
                w.bags[key] = held
                local p = Pick(now - 100, key, held + R(5), buys, { held = held, listAt = 1000 * R(10), frozen = R(3) == 1 or nil, extra = R(9) == 1 or nil })
                p.made = p.listUnits - held
                p.target = p.made
                if buys[1] and R(6) == 1 then p.mats[buys[1][1]].craft = 1 end
                picks[#picks + 1] = p
                local crafted = R(0, p.made)
                if crafted > 0 then
                    FM.R().crafts[#FM.R().crafts + 1] = string.format("%d,%s,%d,%d", now - 50, key, crafted, crafted)
                    w.bags[key] = held + math.random(0, crafted)
                end
                if R(3) == 1 then w.bags[key] = w.bags[key] + R(4) end -- some no pick knows of
            end
        end
        for i, p in ipairs(picks) do p.rank = i end
        FM.trade = { picks = picks }
        FM.PlanTotals(FM.trade)
        local links = FM.PlanLinks()
        local given, needs = {}, {}
        for _, l in ipairs(links.list) do
            local what = "seed " .. seed .. " " .. l.key
            if not l.stock then
                H.eq(l.n, l.used + l.here + l.todo, what .. ": its parts")
                if l.from then given[l.key] = (given[l.key] or 0) + l.n end
                for _, b in ipairs(l.to.buys) do if b.key == l.key then H.eq(l.n <= b.ah, true, what .. ": more than it needs") end end
                if l.from then H.eq(l.from.extra or l.to.extra, nil, what .. ": out of scope") end
                if l.todo > 0 then needs[l.to.key] = needs[l.to.key] or {} needs[l.to.key][l.from.key] = true end
            end
        end
        for key, n in pairs(given) do
            local p
            for _, q in ipairs(picks) do if q.key == key then p = q end end
            H.eq(n <= p.listUnits, true, "seed " .. seed .. ": " .. key .. " gives more than it has")
        end
        local function Round(key, seen)
            for other in pairs(needs[key] or {}) do
                if seen[other] then error("seed " .. seed .. ": " .. key .. " and " .. other .. " wait for each other") end
                seen[other] = true
                Round(other, seen)
                seen[other] = nil
            end
        end
        for key in pairs(needs) do Round(key, { [key] = true }) end
        for _, p in ipairs(picks) do
            local invest = FM.PickInvest(p)
            H.eq(invest >= 0 and invest <= p.invest, true, "seed " .. seed .. ": Invest of " .. p.key)
            for _, b in ipairs(FM.PickBuysLeft(p)) do
                H.eq(b.ah >= 0, true, "seed " .. seed .. ": buys left")
                if (p.mats[b.key].craft or 0) > 0 then H.eq(FM.LinkedUnits(p, b.key), 0, "seed " .. seed .. ": one that crafts it itself takes none") end
            end
        end
        H.eq(FM.trade.pickDeposits >= 0 and FM.trade.pickNeed >= 0, true, "seed " .. seed .. ": the totals")
    end
end)

-- The maintainer's own chain (Devilsaur Leggings): the salt goes into a hide the leggings cure themselves, two at a time
H.test("links: salt that goes into a hide the leggings cure themselves is used once the hides are cured", function()
    local w = World({ { SALT, 1 }, { LEGS, 4 } }, { rows = function(rows)
        rows[3] = nil
        rows[2].parts[1] = { key = CURED, n = 1, unit = PRICE[SALT] / 2, src = "craft", makes = 2, recipe = "Cured",
            parts = { { key = SALT, n = 1, unit = PRICE[SALT], src = "ah" } } }
    end })
    local FM, env = w.FM, w.env
    w.recipes = { w.rows.crafts[1], w.rows.crafts[2], { key = CURED, craft = { makes = 2 }, parts = { { key = SALT, n = 1 } } } }
    FM.FreezePick(LEGS)
    local function Is(what, left, n, used)
        env.clock = env.clock + 60
        FM.LinksStale()
        local link = (FM.LinksOf(w.Pick(LEGS)))[1]
        H.same({ w.Left(LEGS, SALT), link and link.n, link and link.used }, { left, n, used }, what)
        H.eq(w.Steps(SALT):find("Keep 1 for pick #1", 1, true) ~= nil, n == 1, what .. ": the maker keeps it")
    end
    Is("planned: 2 crafts of hides take 2", 1, 1, 0)
    w.Craft(SALT, 1)
    Is("made", 1, 1, 0)
    w.Buy(SALT, 1)
    Is("the other one bought", 0, 1, 0)
    w.Craft(CURED, 2)
    Is("2 hides cured with the one bought", 0, 1, 0)
    w.Craft(CURED, 2)
    Is("4 hides cured", 0, 1, 1)
    w.Craft(LEGS, 2)
    Is("2 leggings made of them", 0, 1, 1)
    -- 2 hides sold instead: they are cured again, with one more salt
    w.Post(CURED, 2)
    Is("the other 2 hides listed", 1)
end)

-- A craft log line names what its batch took: the links read it, whatever the plan says
H.test("links: what a batch took is read from the craft log, also through two steps and beside another pick's batches", function()
    local w, Links, Maker, _, Made = Scene()
    local FM = w.FM
    -- leggings that cure their hides themselves: the salt is for these
    local function Legs(n, salt, more)
        more = more or {}
        more.frozen, more.mats = true, more.mats or { [CURED] = { craft = n }, [SALT] = { ah = salt } }
        local p = Pick(w.env.clock - 1200, LEGS, n, { { SALT, salt, 10000 } }, more)
        p.mats = more.mats
        return p
    end
    local function Cure(ago, n, salt) return { ago, "craft", CURED, n, SALT .. ":" .. salt .. ":0:0" } end
    local made = { 1100, "craft", SALT, 4 }
    H.same({ Links({ made, Cure(1000, 4, 2) }, 2, { Maker(4), Legs(8, 4) }, { [CURED] = 4 }), w.Left(LEGS, SALT) }, { "201>202:201=4/2", 0 }, "2 of 4 used")
    H.same({ Links({ made, { 1000, "craft", CURED, 4 } }, 4, { Maker(4), Legs(8, 4) }, { [CURED] = 4 }), w.Left(LEGS, SALT) },
        { "201>202:201=4/0", 0 }, "a line without its materials tells of none")
    H.same({ Links({ made, Cure(1000, 4, 2), { 900, "craft", LEGS, 4, CURED .. ":4:0:4" } }, 2, { Maker(4), Legs(8, 4) }), w.Left(LEGS, SALT) },
        { "201>202:201=4/2", 0 }, "the hides are in the leggings")
    H.same({ Links({ made, Cure(1000, 4, 2) }, 2, { Maker(4), Legs(8, 4) }), w.Left(LEGS, SALT) }, { "201>202:201=2/0", 2 },
        "the hides are gone: they are cured again, for 2 more")
    H.same({ Links({ made, { 1000, "craft", CURED, 4, SALT .. ":2:0:0", "Another" } }, 4, { Maker(4), Legs(8, 4) }, { [CURED] = 4 }), w.Left(LEGS, SALT) },
        { "201>202:201=4/0", 0 }, "another character's batch")
    -- salt nobody made, in the hides of leggings you have not acted on yet (their own first craft freezes them)
    local fresh = Legs(8, 4)
    fresh.frozen = nil
    H.same({ Links({ Cure(1000, 4, 2) }, 0, { fresh }, { [CURED] = 4 }), w.Left(LEGS, SALT) }, { ">202:201=2/2", 2 }, "2 of yours used, 2 to buy")
    -- a batch is a pick's only as far as it counts for it
    H.same({ Links({ made, Cure(1000, 8, 4) }, 0, { Maker(4), Legs(4, 4) }, { [CURED] = 8 }), w.Left(LEGS, SALT) }, { "201>202:201=2/2", 2 },
        "8 hides of which it needs 4")
    local function Batch(n) return { 1000, "craft", LEGS, n, SALT .. ":" .. n .. ":0:0" } end
    local frozen = { frozen = true, base = 2, target = 10 }
    H.same({ Links({ { 1100, "craft", SALT, 8 }, Batch(6) }, 2, { Maker(8), Made(LEGS, 8, { { SALT, 8, 10000 } }, frozen) }), w.Left(LEGS, SALT) },
        { "201>202:201=6/4", 2 }, "2 of the 6 were made before its plan")
    H.eq(Links({ made, Batch(4) }, 0, { Maker(4), Made(LEGS, 4, { { SALT, 4, 10000 } }, { frozen = true, target = 2 }) }), "201>202:201=2/2",
        "its amount set to 2 since: the other 2 are not its")
    local two = Made(HIDE, 4, { { SALT, 2, 10000 } }, { frozen = true, amount = 3, target = 3, makes = 2 })
    H.same({ Links({ { 1100, "craft", SALT, 2 }, { 1000, "craft", HIDE, 2, SALT .. ":1:0:0", nil, 1 }, { 900, "craft", HIDE, 2, SALT .. ":1:0:0", nil, 1 } }, 0,
        { Maker(2), two }), w.Left(HIDE, SALT) }, { "201>203:201=2/2", 0 }, "an amount of 3, made in 2 crafts of 2")
    -- hides of yours go first: those it cured are the ones that were listed
    local held = { mats = { [CURED] = { stock = 4, craft = 4 }, [SALT] = { ah = 2 } }, took = { stock = { [CURED] = 4 } } }
    local log = { { 1100, "craft", SALT, 2 }, Cure(1000, 4, 2), { 900, "craft", LEGS, 4, CURED .. ":4:0:8" } }
    H.same({ Links(log, 0, { Maker(2), Legs(8, 2, held) }), w.Left(LEGS, SALT) }, { "none", 2 }, "cured again")
    H.same({ Links(log, 0, { Maker(2), Legs(8, 2, held) }, { [CURED] = 4 }), w.Left(LEGS, SALT) }, { "201>202:201=2/2", 0 }, "still there")
    -- a hide its leggings leave over is free for others, and is not cured again when it is gone
    local function Spare(salt) return Legs(3, salt, { mats = { [CURED] = { craft = 4 }, [SALT] = { ah = salt } }, took = { stock = { [CURED] = 1 }, made = { [CURED] = 2 } } }) end
    local uses = Made(HIDE, 3, { { SALT, 1, 10000 } }, { frozen = true, mats = { [CURED] = { stock = 1, craft = 2 }, [SALT] = { ah = 1 } },
        took = { stock = { [CURED] = 2 }, made = { [CURED] = 1 } } })
    H.same({ Links({ { 1100, "craft", SALT, 3 }, Cure(1000, 6, 3) }, 0, { Maker(3), Spare(2), uses }, { [CURED] = 6 }), w.Left(LEGS, SALT), w.Left(HIDE, SALT) },
        { "201>202:201=2/2 201>203:201=1/1", 0, 0 }, "another pick uses the spare hide")
    for there, n in pairs({ [4] = 0, [3] = 0, [2] = 1, [0] = 2 }) do
        H.same({ Links({ { 1100, "craft", SALT, 2 }, Cure(1000, 4, 2) }, 0, { Maker(2), Spare(2) }, { [CURED] = there }), w.Left(LEGS, SALT) },
            { n == 2 and "none" or "201>202:201=" .. (2 - n) .. "/" .. (2 - n), n }, there .. " of 4 hides there, 3 needed")
    end
    -- a batch that gave more than its recipe makes for sure took all its materials for the sure units
    FM.sources = { byKey = { [CURED] = { makes = 2, yield = 2.4 } } }
    H.same({ Links({ made, { 1000, "craft", CURED, 5, SALT .. ":2:0:0", nil, 2 } }, 2, { Maker(4), Legs(8, 4) }, { [CURED] = 5 }), w.Left(LEGS, SALT) },
        { "201>202:201=4/2", 0 }, "5 hides of 2 crafts that make 2 each")
    FM.sources = nil
    -- hides of another character the plan counts ("Stock of all characters") are not missing from your bags
    FM.OtherCharsStock = function(key) return {}, key == CURED and 2 or 0, 0 end
    local alts = Legs(4, 1, { mats = { [CURED] = { chars = 2, craft = 2 }, [SALT] = { ah = 1 } }, took = { stock = { [CURED] = 2 } } })
    Links({ { 1100, "craft", SALT, 1 }, Cure(1000, 2, 1) }, 0, { Maker(1), alts }, { [CURED] = 2 })
    local l = FM.PickLinks({ Maker(1), alts }, false, true).list[1]
    H.same({ l and l.n, l and l.used }, { 1, 1 }, "its salt is in the 2 hides it cured")
    FM.OtherCharsStock = nil
    -- a pick that makes hides to sell lists what the others leave; its crafts are no other's, also what they make over its amount
    local sells = Made(CURED, 4, {}, { frozen = true, amount = 4 })
    H.same({ Links({ made, Cure(1000, 8, 4) }, 0, { Maker(4), sells, Legs(4, 2) }, { [CURED] = 4 }), w.Left(LEGS, SALT) }, { "201>202:201=2/2", 0 },
        "4 of 8 hides there: the leggings' before those it lists")
    sells = Made(CURED, 6, {}, { frozen = true, amount = 4, target = 4, makes = 3 })
    H.same({ Links({ made, { 1000, "craft", CURED, 6, SALT .. ":6:0:0", nil, 2 } }, 1, { Maker(4), sells, Legs(2, 2) }, { [CURED] = 6 }), w.Left(LEGS, SALT) },
        { "201>202:201=1/0", 1 }, "6 hides made for an amount of 4: all 6 salts went into these")
    -- hides another pick's crafts took: that one buys them again, also at a vendor, until it is completed
    local log2 = { made, Cure(1000, 4, 2), { 900, "craft", HIDE, 2, CURED .. ":2:0:0" } }
    local function Takes(n, buys) return Made(HIDE, n, {}, { frozen = true, amount = n, mats = { [CURED] = { vendor = 4 } }, purchases = buys }) end
    -- a hide another pick's crafts took from a pick that makes hides to sell is that one's: of the leggings' own two, the one
    -- a completed pick took is cured again
    local function Buys(key, n, more)
        more = more or {}
        more.amount, more.mats, more.purchases = n, { [CURED] = { ah = n } }, { { key = CURED, ah = n, top = 5000 } }
        return Made(key, n, {}, more)
    end
    local seller, first, done = Made(CURED, 1, { { SALT, 1, 10000 } }, { frozen = true, amount = 1 }), Buys(HIDE, 2), Buys("205", 1, { frozen = true })
    local log3 = { { 1100, "craft", SALT, 3 }, Cure(1000, 1, 1), Cure(950, 2, 2), { 900, "craft", HIDE, 1, CURED .. ":1:0:0" },
        { 890, "craft", "205", 1, CURED .. ":1:0:0" } }
    H.same({ Links(log3, 0, { Maker(3), seller, Legs(2, 2), done, first }, { [CURED] = 1 }), w.Left(LEGS, SALT), FM.PickDone(done) },
        { "201>202:201=1/1 201>204:201=1/1 204>203:204=1/1", 1, true }, "the hide the other pick used was the seller's")
    for what, buys in pairs({ ah = { key = CURED, ah = 4, top = 5000 }, vendor = { key = CURED, ah = 0, vendor = 4 } }) do
        H.same({ Links(log2, 2, { Maker(4), Legs(4, 2), Takes(4, { buys }) }, { [CURED] = 2 }), w.Left(LEGS, SALT) }, { "201>202:201=2/2", 0 },
            "the other pick buys 4: " .. what)
    end
    H.same({ Links({ made, log2[2], { 900, "craft", HIDE, 3, CURED .. ":3:0:0" }, { 800, "buy", CURED, 3 } }, 2,
        { Maker(4), Legs(4, 2), Takes(4, { { key = CURED, ah = 4, top = 5000 } }) }, { [CURED] = 4 }), w.Left(LEGS, SALT) }, { "201>202:201=2/2", 0 },
        "it took 3 and bought 3 since")
    sells = Made(CURED, 4, {}, { frozen = true, amount = 4 })
    H.same({ Links({ made, Cure(1050, 4, 2), { 1000, "craft", HIDE, 2, CURED .. ":2:0:0" }, Cure(900, 4, 2) }, 0,
        { Maker(4), sells, Legs(4, 2), Takes(4, { { key = CURED, ah = 4, top = 5000 } }) }, { [CURED] = 6 }), w.Left(LEGS, SALT) },
        { "201>202:201=2/2 204>203:204=4/2", 0 }, "the other pick uses those made to sell")
    H.same({ Links(log2, 2, { Maker(4), Legs(4, 2), Takes(2, {}) }, { [CURED] = 2 }), w.Left(LEGS, SALT) }, { "201>202:201=2/1", 0 },
        "a completed pick took 2: they are cured again")
    local over = Made(HIDE, 2, { { SALT, 1, 10000 } }, { frozen = true, amount = 2, mats = { [CURED] = { craft = 2 }, [SALT] = { ah = 1 } } })
    H.same({ Links(log2, 2, { Maker(4), Legs(4, 2), over }, { [CURED] = 2 }), w.Left(LEGS, SALT) }, { "201>202:201=2/1", 0 },
        "nor does a completed one cure those it left out")
    -- (and the salt of hides a completed pick cured stays used, whatever is gone since)
    H.eq(Links({ made, Cure(1000, 6, 3), { 900, "craft", HIDE, 2, CURED .. ":2:0:0" } }, 1, { Maker(4), Legs(4, 2), over }, { [CURED] = 0 }),
        "201>202:201=1/0 201>203:201=1/1", "the other's 4 hides are gone: of 4 salts 1 is there")
    -- the salt goes into an oil, the oil into the hide (and by the other item numbers: no order of theirs decides)
    local OIL = "205"
    PRICE[OIL] = 5000
    for _, ids in ipairs({ { OIL, CURED }, { CURED, OIL } }) do
        local OIL2, HIDE2 = ids[1], ids[2]
        local deep = { [HIDE2] = { craft = 4 }, [OIL2] = { craft = 4 }, [SALT] = { ah = 4 } }
        local oil, cured = { 1050, "craft", OIL2, 4, SALT .. ":4:0:4" }, { 1000, "craft", HIDE2, 4, OIL2 .. ":4:0:4" }
        local legs = { 900, "craft", LEGS, 4, HIDE2 .. ":4:0:4" }
        H.same({ Links({ made, oil }, 0, { Maker(4), Legs(4, 4, { mats = deep }) }, { [OIL2] = 4 }), w.Left(LEGS, SALT) }, { "201>202:201=4/4", 0 }, "oil")
        H.same({ Links({ made, oil, cured }, 0, { Maker(4), Legs(4, 4, { mats = deep }) }, { [HIDE2] = 4 }), w.Left(LEGS, SALT) },
            { "201>202:201=4/4", 0 }, "its oil in the hides")
        H.same({ Links({ made, oil, cured, legs }, 0, { Maker(4), Legs(4, 4, { mats = deep }) }), w.Left(LEGS, SALT) }, { "201>202:201=4/4", 0 },
            "and those in the leggings")
    end
    PRICE[OIL] = nil
    -- two picks that cure their own: what is left of the hides is one's, the older plan's
    local bag = Made(HIDE, 4, { { SALT, 2, 10000 } }, { frozen = true, planAt = w.env.clock - 1100, mats = { [CURED] = { craft = 4 }, [SALT] = { ah = 2 } } })
    log = { { 1150, "craft", SALT, 4 }, Cure(1000, 4, 2), Cure(900, 4, 2) }
    H.same({ Links(log, 0, { Maker(4), Legs(4, 2), bag }, { [CURED] = 8 }), w.Left(LEGS, SALT), w.Left(HIDE, SALT) },
        { "201>202:201=2/2 201>203:201=2/2", 0, 0 }, "all 8 hides there")
    H.same({ Links(log, 0, { Maker(4), Legs(4, 2), bag }, { [CURED] = 4 }), w.Left(LEGS, SALT), w.Left(HIDE, SALT) },
        { "201>202:201=2/2", 0, 2 }, "4 of them listed: one of the two cures again")
end)

-- Several picks that cure their hides themselves, one using the hides another leaves over, or that buy them, carried out in
-- any order: the salt to buy stays what their plans need and the maker does not make, until hides are gone or a pick is done
H.test("links: the hides of several picks, the spare ones too, in any order (random sessions)", function()
    local w, Links, Maker, _, Made = Scene()
    local FM, R = w.FM, math.random
    local THIRD = "205"
    PRICE[THIRD] = 400000
    for seed = tonumber(os.getenv("LINKS_FROM")) or 1, tonumber(os.getenv("LINKS_SESSIONS")) or 200 do
        math.randomseed(seed)
        local makes, bonus = R(3), R(3) == 1
        FM.sources = { byKey = { [CURED] = { makes = makes, yield = bonus and makes + 0.4 or nil } } }
        local held = R(0, 1) * R(0, 4) -- hides you had, which the plans use first
        local picks, list, spare, salt, hides = { false }, {}, held, 0, 0
        for i = 1, R(3) do
            local e = { key = ({ LEGS, HIDE, THIRD })[i], n = R(6), salt = R(4) == 1 and 1 or 0, runs = 0, stock = 0, made = 0, own = 0, done = 0, cured = 0 }
            if i > 1 and R(4) == 1 then
                e.buys = e.n
            else
                -- as the plan takes them: the spare hides first, then a craft more (some are bought beside it)
                local others, own = spare, 0
                if R(3) == 1 then e.part = R(0, e.n - 1) end
                for _ = 1, e.n - (e.part or 0) do
                    if others + own == 0 then e.runs, own, e.made = e.runs + 1, own + makes, e.made + makes - 1 else e.stock = e.stock + 1 end
                    if others > 0 then others, e.own = others - 1, e.own + 1 else own = own - 1 end
                end
                spare = others + own
            end
            local need = e.runs + e.n * e.salt
            local buys = { { SALT, need, 10000 } }
            if (e.buys or e.part or 0) > 0 then buys[2] = { CURED, e.buys or e.part, 5000 } end
            e.p = Made(e.key, e.n, buys, { frozen = true, amount = e.n, took = { stock = { [CURED] = e.stock }, made = { [CURED] = e.made } },
                mats = { [CURED] = { craft = e.runs * makes, stock = e.own, ah = e.buys or e.part }, [SALT] = { ah = need } } })
            e.p.planAt = e.p.planAt + R(0, 5) * 10
            e.p.since = e.p.planAt
            picks[#picks + 1], list[i], salt, hides = e.p, e, salt + need, hides + (e.buys or e.part or 0)
        end
        -- (in some another pick makes hides to sell: what you cure is its progress first)
        local sells = R(3) == 1 and { key = CURED, n = 0, salt = 0, runs = R(3), own = 0, done = 0, cured = 0 } or nil
        if sells then
            sells.p = Made(CURED, sells.runs * makes, { { SALT, sells.runs, 10000 } }, { frozen = true, amount = sells.runs * makes, makes = makes,
                sure = bonus and makes or nil })
            picks[#picks + 1], salt = sells.p, salt + sells.runs
        end
        local makeSalt = R(0, salt)
        picks[1] = Maker(makeSalt)
        local log, text, bags, there, lost, done, ago = { { 1140, "craft", SALT, makeSalt } }, {}, makeSalt, held, 0, false, 1130
        if makeSalt == 0 then log = {} end
        for _ = 1, 24 do
            local e, what = list[R(#list)], R(9)
            ago = ago - 10
            if sells and sells.cured < sells.runs and what <= 5 then e = sells end
            if what == 1 and there > 0 and seed % 2 == 0 then
                there, lost = there - 1, lost + 1
                text[#text + 1] = "a hide is gone"
            elseif what <= 5 and e.cured < e.runs and bags > 0 then
                local runs = R(math.min(bags, e.runs - e.cured))
                local units = runs * makes + (bonus and R(0, runs) or 0)
                log[#log + 1] = { ago, "craft", CURED, units, SALT .. ":" .. runs .. ":0:0", nil, runs }
                e.cured, bags, there = e.cured + runs, bags - runs, there + units
                text[#text + 1] = "cured " .. units .. " in " .. runs
            elseif what > 5 and e.done < e.n and there > 0 and bags >= e.salt then
                local n = R(math.min(there, e.n - e.done, e.salt > 0 and bags or 9))
                log[#log + 1] = { ago, "craft", e.key, n, CURED .. ":" .. n .. ":0:0" .. (e.salt > 0 and "/" .. SALT .. ":" .. n .. ":0:0" or "") }
                e.done, bags, there = e.done + n, bags - n * e.salt, there - n
                done = done or e.done >= e.n
                text[#text + 1] = "made " .. n .. " " .. e.key
            end
            Links(log, bags, picks, { [CURED] = there })
            local left, hidesLeft, need, needHides, took = 0, 0, 0, 0, 0
            for _, q in ipairs(list) do
                left, hidesLeft = left + (w.Left(q.key, SALT) or 0), hidesLeft + (w.Left(q.key, CURED) or 0)
                need, needHides = need + (q.n - q.done) * q.salt, needHides + q.n - q.done
                -- (a completed pick that used others' hides makes or buys none for them any more)
                if q.done == q.n then took = took + (q.buys or q.part or 0) + (q.runs - q.cured) * makes end
            end
            local own = sells and sells.runs - sells.cured or 0
            if sells then left = left + (w.Left(CURED, SALT) or 0) end
            local function Fail(why)
                for _, q in ipairs(list) do
                    text[#text + 1] = string.format("%s: %d of %d, %d hides of %d crafts, %d of others, buys %d hides, salt %d each; salt left %s, hides left %s", q.key, q.done,
                        q.n, q.runs * makes, q.runs, q.own, q.buys or q.part or 0, q.salt, tostring(w.Left(q.key, SALT)), tostring(w.Left(q.key, CURED)))
                end
                error(string.format("seed %d: %s (%d salt made of %d, %d salt and %d hides there)\n        %s", seed, why, makeSalt, salt, bags, there,
                    table.concat(text, "\n        ")), 0)
            end
            need = need + own + math.max(0, math.ceil((needHides - there - hidesLeft) / makes) - own)
            -- (of the hides a plan took as your stock those a completed pick used, or you sold, are not made up for: it neither
            -- buys nor crafts more than it was made with)
            local stock = 0
            for _, q in ipairs(list) do stock = stock + ((lost > 0 or took > 0) and math.min(q.own, q.n - q.done) or 0) end
            if left + bags + stock < need then Fail(need .. " salt needed, " .. left .. " to buy") end
            if left > salt - makeSalt + lost + took then Fail(left .. " salt to buy, its plans buy " .. salt - makeSalt) end
            if not done and lost == 0 and left ~= salt - makeSalt then Fail(left .. " salt to buy, it is " .. salt - makeSalt) end
            -- (a hide more than a craft makes for sure, or one left over, is one less to buy for the pick that used it)
            local coming = there + hidesLeft + own * makes
            for _, q in ipairs(list) do coming = coming + (q.done < q.n and (q.runs - q.cured) * makes or 0) end
            if not done and lost == 0 and (hidesLeft > hides or coming < needHides or hidesLeft < hides and not bonus and spare == 0 and not sells) then
                Fail(hidesLeft .. " hides to buy, its plans buy " .. hides)
            end
        end
    end
    FM.sources, PRICE[THIRD] = nil, nil
end)

H.test("links: a recipe that makes two, a purchase that waits for the server's answer", function()
    local w, Links, Maker, Frozen = Scene()
    local FM = w.FM
    -- the third pick makes 4 salts itself, 2 of them spare: its plan counts those as stock
    local function Own(spare)
        return Pick(w.env.clock - 1200, HIDE, 4, {}, { mats = { [SALT] = { craft = 4 } }, took = { stock = { [SALT] = spare }, made = { [SALT] = spare } } })
    end
    for _, spare in ipairs({ 0, 2 }) do
        H.same({ Links({ { 1000, "craft", SALT, 8 } }, 8, { Maker(4), Own(spare), Frozen(LEGS, 4) }), w.Left(LEGS, SALT) }, { "201>202:201=4/0", 0 },
            spare .. " spare ones are not yours")
    end
    -- and it needs no more than its crafts take: the spare one is there for the others
    local three = Pick(w.env.clock - 1200, HIDE, 3, {}, { mats = { [SALT] = { craft = 4 } }, took = { stock = {}, made = { [SALT] = 1 } } })
    H.same({ Links({ { 1000, "craft", SALT, 5 } }, 4, { Maker(1), three, Frozen(LEGS, 1) }), w.Left(LEGS, SALT) }, { "201>202:201=1/0", 0 },
        "4 there, 3 of them for its crafts")
    three = Pick(w.env.clock - 1200, HIDE, 3, {}, { mats = { [SALT] = { craft = 4 } }, took = { stock = { [SALT] = 1 }, made = { [SALT] = 2 } } })
    H.same({ Links({ { 1000, "craft", SALT, 3 } }, 3, { Maker(1), three, Frozen(LEGS, 1) }), w.Left(LEGS, SALT) }, { "201>202:201=1/0", 0 },
        "3 there, 2 of them crafted for itself so far")
    local log = { { 1000, "craft", SALT, 2 }, { 900, "craft", LEGS, 2 } }
    local function Left(...)
        Links(...)
        return w.Left(LEGS, SALT)
    end
    H.eq(Left(log, 0, { Maker(2), Frozen(LEGS, 4) }), 2, "2 to buy")
    FM.SnipeInFlight = function(key) return key == SALT and 2 or 0 end
    H.eq(Left(log, 0, { Maker(2), Frozen(LEGS, 4) }), 0, "bought, no answer yet")
    FM.SnipeInFlight = nil
    log[3] = { 10, "buy", SALT, 2 }
    H.eq(Left(log, 2, { Maker(2), Frozen(LEGS, 4) }), 0, "and with it")
end)

-- Sessions played through the AddOn's own plans, purchases, crafts and posts, with bags that follow. After each step:
--   * the picks never end short of the item: what they still buy, what is in the bags and what the links say is still made
--     cover all their crafts left
--   * a link never adds to what a pick would buy without it, a purchase takes off what it bought, a craft never adds
--   * at a new plan a frozen pick's gold and its red note say what its buy step says
H.test("links: nobody ends short, whatever was bought, made, used and posted before and after new plans (random sessions)", function()
    for seed = tonumber(os.getenv("LINKS_FROM")) or 1, tonumber(os.getenv("LINKS_SESSIONS")) or 60 do
        math.randomseed(seed)
        local R = math.random
        local log = {}
        -- in some the third pick crafts its salt itself, in others the salt goes into a hide the leggings craft themselves, two
        -- at a time (as Devilsaur Leggings do)
        local chain = R(3) == 1
        local own = not chain and R(2) == 1 or R(6) == 1
        -- (and in some of these a third pick makes such hides to sell)
        local maker = chain and not own and R(2) == 1
        local w = World({}, { bags = { [SALT] = R(0, 2), [MAT] = 1000 }, rows = function(rows)
            if own then
                local part = rows[3].parts[1]
                part.src, part.unit, part.makes, part.recipe = "craft", PRICE[MAT], 1, "Recipe " .. SALT
                part.parts = { { key = MAT, n = 1, unit = PRICE[MAT], src = "ah" } }
            end
            if chain then
                rows[2].parts[1] = { key = CURED, n = 1, unit = PRICE[SALT] / 2, src = "craft", makes = 2, recipe = "Recipe " .. CURED,
                    parts = { { key = SALT, n = 1, unit = PRICE[SALT], src = "ah" } } }
            end
            if maker then
                rows[3] = Craft(CURED, { { SALT, 1 } })
                rows[3].craft.makes, rows[3].cost, rows[3].profit = 2, PRICE[SALT] / 2, PRICE[CURED] * 0.95 - PRICE[SALT] / 2
            end
        end })
        local FM, env, all = w.FM, w.env, w.rows.crafts
        w.recipes = { all[1], all[2], all[3], not maker and { key = CURED, craft = { makes = 2 }, parts = { { key = SALT, n = 1 } } } or nil }
        local EACH = { [LEGS] = chain and 0 or 2, [HIDE] = 1, [CURED] = maker and 0.5 or nil }
        local made2 = 0 -- the hides made to sell: the leggings leave them alone
        local cured = {} -- by pick and plan: the crafts of hides made for it
        local posted, mixed = false, false
        local selfMade = {} -- by pick and plan: the salt it crafted for itself
        local took = {} -- by pick and plan: the units its crafts took that were not its own
        local function Id(p) return p.key .. " " .. tostring(p.planAt) end
        -- the salt a pick still crafts for itself
        local function SelfCrafts(p) return p.mats and p.mats[SALT] and p.mats[SALT].craft or 0 end
        local function SelfLeft(p) return FM.PickDone(p) and 0 or math.max(0, SelfCrafts(p) - (selfMade[Id(p)] or 0)) end
        -- the crafts of hides its plan makes, and those left
        local function Cures(p) return chain and p.key == LEGS and p.mats and p.mats[CURED] and (p.mats[CURED].craft or 0) / 2 or 0 end
        local function CuresLeft(p) return FM.PickDone(p) and 0 or math.max(0, Cures(p) - (cured[Id(p)] or 0)) end
        -- of the salt: what a pick's crafts left need, and what of its own is left for them
        local function Wants(p)
            if FM.PickDone(p) then return 0, 0 end
            local each = EACH[p.key] or 0
            local made = math.min(p.made or 0, math.max(0, (FM.PickProgress(p) or 0) - (p.base or 0)))
            local own = p.took and p.took.stock and p.took.stock[SALT] or 0
            for _, b in ipairs(p.buys or {}) do if b.key == SALT then own = own + math.min(b.ah, FM.UnitsBought(p, SALT)) end end
            local need, used = each * ((p.made or 0) - made) + CuresLeft(p), each * made + (cured[Id(p)] or 0)
            return need, math.max(0, math.min(need, own + (selfMade[Id(p)] or 0) - used + (took[Id(p)] or 0)))
        end
        -- hides are made for a pick that cures its own: the salt they took, its own first
        local function Cured(p, n)
            local _, mine = Wants(p)
            local n2 = math.max(0, n - mine)
            took[Id(p)], cured[Id(p)] = (took[Id(p)] or 0) + n2, (cured[Id(p)] or 0) + n
            return n2
        end
        -- the maker of hides to sell left the plan or has a new one: the hides in the bags are those of the pick that cures them
        local function MakerLeft(legs, hides)
            local p, q = w.Pick(LEGS), w.Pick(CURED)
            if made2 == 0 or q and Id(q) == hides then return end
            mixed = true
            if p and Id(p) == legs then Cured(p, math.min(made2 / 2, CuresLeft(p))) end
            made2 = 0
        end
        local function Free()
            local n = w.bags[SALT] or 0
            for _, p in ipairs(FM.trade.picks) do n = n - select(2, Wants(p)) end
            return math.max(0, n)
        end
        -- units set aside for a pick that another's crafts took: it does not know, with or without links
        local function Gone()
            local n = -(w.bags[SALT] or 0)
            for _, p in ipairs(FM.trade.picks) do n = n + (p.extra and 0 or select(2, Wants(p))) end
            return math.max(0, n)
        end
        -- once a maker left the plan, or a plan counted units a pick crafted for itself as free ones (FRV-737), nobody knows
        -- which of them were crafted for that pick: they count as its own, so one more may be bought, never one less
        local unsure = false
        local function Unknown()
            local n = 0
            for _, p in ipairs(unsure and FM.trade.picks or {}) do n = n + SelfLeft(p) end
            return n
        end
        local function Buys()
            FM.LinksStale()
            local n = 0
            for _, p in ipairs(FM.trade.picks) do n = n + (not p.extra and w.Left(p.key, SALT) or 0) end
            return n
        end
        local function Check(planned, most)
            FM.LinksStale()
            FM.LinksFollow()
            local links, need, cover = FM.PlanLinks(), 0, w.bags[SALT] or 0
            local function Fail(what)
                log[#log + 1] = "links: " .. (FM.LinksText(links) or "none") .. ", bags " .. (w.bags[SALT] or 0)
                for _, p in ipairs(FM.trade.picks) do
                    log[#log + 1] = string.format("%s%s%s made %d of %d (base %d) buys left %s, spent %s", p.key, p.frozen and " frozen" or "",
                        p.extra and " extra" or "", FM.PickProgress(p) or 0, p.made or 0, p.base or 0, tostring(w.Left(p.key, SALT)),
                        tostring(p.frozenSpent and p.frozenSpent[SALT]))
                end
                error("seed " .. seed .. ": " .. what .. "\n        " .. table.concat(log, "\n        "), 0)
            end
            if planned then -- (what the red notes are of, which the pass has cleared)
                local frozen = {}
                for _, p in ipairs(FM.trade.picks) do if p.frozen then frozen[#frozen + 1] = p end end
                FM.FrozenNeeds(frozen)
            end
            for _, p in ipairs(FM.trade.picks) do
                if not p.extra and EACH[p.key] then
                    local left = w.Left(p.key, SALT) or 0
                    need, cover = need + Wants(p), cover + left + SelfLeft(p)
                    cover = cover + (links.remade[p] and links.remade[p][SALT] or 0) -- (what is gone of them it makes again)
                    local ah = 0
                    for _, b in ipairs(p.buys or {}) do if b.key == SALT then ah = b.ah - math.min(b.ah, FM.UnitsBought(p, SALT)) end end
                    if left > ah + FM.LostUnits(p, SALT) then Fail("a link adds to what " .. p.key .. " buys") end
                    if planned and p.frozen and not FM.PickDone(p) then
                        local gold = FM.LinkedTotals(p, links)
                        for _, b in ipairs(FM.PickBuysLeft(p)) do if b.key ~= SALT then gold = gold - b.ah * PRICE[b.key] end end
                        local salt = gold / PRICE[SALT]
                        local function Off(n) return math.abs(n - left) > 0.01 end
                        if Off(salt) then Fail(string.format("%s's gold is for %.2f, it buys %d", p.key, salt, left)) end
                        for _, b in ipairs(p.frozenLeft) do
                            if b.key == SALT then
                                local kept = p.frozenShort
                                p.frozenShort = { { key = SALT, left = b.now, listed = 0, top = PRICE[SALT] } }
                                local short = FM.FrozenShortNow(p)
                                p.frozenShort = kept
                                if Off(short and short[1].left or 0) then Fail(string.format("%s's red note says %d, it buys %d", p.key, short and short[1].left or 0, left)) end
                            end
                        end
                    end
                end
            end
            most = most and most + Unknown() or nil
            if most and Buys() > most then Fail(string.format("%d to buy, at most %d expected", Buys(), most)) end
            -- what the maker still lists is nobody else's: with the crafts left it is in the bags, still to make or to buy
            local salt = w.Pick(SALT)
            -- (not once a pick's crafts took what was bought for another, one planned again has crafts of its plan before, or a
            -- completed one left the plan: whose units those took is not known then)
            mixed = mixed or Gone() > 0
            for _, p in ipairs(FM.trade.picks) do mixed = mixed or (p.base or 0) > 0 end
            if salt and not salt.extra and not mixed and not unsure then
                local done, target = FM.PickProgress(salt)
                local made = math.max(0, (done or 0) - (salt.base or 0))
                local make, list = math.max(0, (salt.made or 0) - made), (salt.listUnits or 0) - FM.KeptUnits(salt)
                if FM.PickDone(salt) and own and target then made = math.max(0, target - (salt.base or 0)) end -- (the rest is another's)
                if FM.PickDone(salt) then make, list = 0, math.min(list, made + (salt.held or 0) - FM.KeptUnits(salt)) end
                list = math.max(0, list - FM.PostedSince(SALT, salt.planAt or salt.goalFrom or env.clock))
                if cover + make + Gone() < need + list then Fail(string.format("%d needed and %d listed, %d there", need, list, cover + make)) end
            end
            for _, l in ipairs(links.list) do if l.key == SALT then cover = cover + l.todo end end
            -- (also what is gone: what a completed pick's crafts took of another's, a unit an edit counted for two, FRV-737, FRV-739)
            if cover < need then Fail(string.format("%d needed, %d covered", need, cover)) end
        end
        for _ = 1, tonumber(os.getenv("LINKS_STEPS")) or 12 do
            env.clock = env.clock + 60
            local buys, gone, most = Buys(), Gone(), nil -- most: what the picks buy at most after it
            -- the plan's picks (one out of scope was judged with units the plan gave to others)
            local what, picks, planned, taken = R(10), {}, false, 0
            for _, q in ipairs(FM.trade.picks) do if not q.extra then picks[#picks + 1] = q end end
            local p = picks[R(math.max(1, #picks))]
            if what == 1 or not p then
                -- a new plan, with or without a maker and the others
                local rows = {}
                for _, key in ipairs({ SALT, LEGS, all[3].key }) do if R(3) > 1 then rows[#rows + 1] = key end end
                w.rows.crafts = {}
                for _, key in ipairs(rows) do for _, row in ipairs(all) do if row.key == key then w.rows.crafts[#w.rows.crafts + 1] = row end end end
                env.clock = env.clock + 600
                for _, q in ipairs(FM.trade.picks) do
                    -- (nor whose salt is in the hides a new plan takes as your stock)
                    mixed = mixed or EACH[q.key] ~= nil and FM.PickDone(q) or not q.frozen and (cured[Id(q)] or 0) > 0
                    unsure = unsure or own and q.key == SALT and (FM.PickProgress(q) or 0) > 0
                end
                local legs, hides = w.Pick(LEGS) and Id(w.Pick(LEGS)), w.Pick(CURED) and Id(w.Pick(CURED))
                w.Plan()
                MakerLeft(legs, hides)
                -- (a maker of your number has counted them as its own progress)
                local salt = w.Pick(SALT)
                if salt and (salt.base or 0) > 0 then selfMade = {} end
                planned = true
                log[#log + 1] = "a new plan of " .. table.concat(rows, ", ")
            elseif what == 2 then
                local n, before = R(4), Id(p)
                local legs, hides = w.Pick(LEGS) and Id(w.Pick(LEGS)), w.Pick(CURED) and Id(w.Pick(CURED))
                local set = FM.SetPickAmount(p.key, n)
                log[#log + 1] = "the amount of " .. p.key .. " set to " .. n .. ": " .. tostring(set)
                -- (the maker's new total counts all that was crafted as its own: "3 are done already, so that is its total")
                if set and p.key == SALT then unsure, selfMade = unsure or next(selfMade) ~= nil, {} end
                -- (hides cured beyond a lower amount are no pick's: what they took of another's is not known to be gone)
                local now = set and w.Pick(p.key)
                if set then MakerLeft(legs, hides) end
                local over = now and math.max(0, (cured[Id(now)] or 0) - Cures(now)) or 0
                -- (one planned again as of now takes them as your stock)
                mixed = mixed or over > 0 or now and Id(now) ~= before and (cured[before] or 0) > 0
            elseif what == 3 then
                log[#log + 1] = "froze " .. p.key .. ": " .. tostring((FM.FreezePick(p.key)))
            elseif what == 4 then
                local n = R(3)
                w.bags[SALT] = (w.bags[SALT] or 0) + n
                log[#log + 1] = n .. " salt from another character"
            elseif what == 5 and Free() > 0 then
                local n = R(Free())
                w.Post(SALT, n)
                posted = true
                log[#log + 1] = "posted " .. n .. " salt"
            elseif what == 6 and w.Left(p.key, SALT) then
                local n = R(w.Left(p.key, SALT) + 2) -- also more than it says
                -- while the purchase waits for the server's answer the plan says the same as after it
                local waits = {}
                FM.SnipeInFlight = function(key) return key == SALT and n or 0 end
                FM.LinksStale()
                for i, q in ipairs(picks) do waits[i] = w.Left(q.key, SALT) end
                FM.SnipeInFlight = nil
                w.Buy(SALT, n)
                FM.LinksStale()
                for i, q in ipairs(picks) do
                    if waits[i] ~= w.Left(q.key, SALT) then
                        log[#log + 1] = string.format("buying %d salt for %s, %s buys %s while it waits, %s after", n, p.key, q.key, tostring(waits[i]),
                            tostring(w.Left(q.key, SALT)))
                        error("seed " .. seed .. ": a purchase that waits for the server\n        " .. table.concat(log, "\n        "), 0)
                    end
                end
                most = math.max(0, buys - n) -- (also of one shared by two that need it, FRV-736)
                log[#log + 1] = "bought " .. n .. " salt for " .. p.key
            elseif what == 7 and SelfLeft(p) > 0 and (not w.Pick(SALT) or w.Pick(SALT).extra or FM.PickDone(w.Pick(SALT))) then
                -- (while a pick makes the item, what you craft is its progress first)
                local n = R(SelfLeft(p))
                selfMade[Id(p)] = (selfMade[Id(p)] or 0) + n
                w.Craft(SALT, n)
                log[#log + 1] = "made " .. n .. " salt for " .. p.key
            elseif what >= 7 and CuresLeft(p) > 0 and (w.bags[SALT] or 0) > 0 and (what < 9 or (w.bags[CURED] or 0) <= made2)
                and (not w.Pick(CURED) or FM.PickDone(w.Pick(CURED))) then
                local n = R(math.min(CuresLeft(p), w.bags[SALT]))
                taken = Cured(p, n)
                w.Craft(CURED, n * 2)
                most = buys + math.max(0, Gone() - gone)
                log[#log + 1] = "cured " .. n * 2 .. " hides for " .. p.key
            else
                local n = math.min(R(2), (p.made or 0) - math.max(0, (FM.PickProgress(p) or 0) - (p.base or 0)))
                if p.key == CURED and n > 0 then n = 2 end
                if (EACH[p.key] or 0) > 0 then n = math.min(n, math.floor((w.bags[SALT] or 0) / EACH[p.key])) end
                if chain and p.key == LEGS then n = math.min(n, (w.bags[CURED] or 0) - made2) end
                if FM.PickDone(p) then n = 0 end
                if n > 0 then
                    local _, own = Wants(p)
                    local remade = FM.PlanLinks().remade[p] -- (what it was to craft again for itself, before this craft)
                    remade = remade and remade[SALT] or 0
                    w.Craft(p.key, n)
                    -- (an accepted pick that makes the item for itself comes before a pick of it you did not start, FRV-739)
                    for who, crafts in pairs(FM.CraftsFor(p.key, env.clock, FM.PlayerName()) or {}) do
                        local q = w.Pick(who)
                        if p.key == CURED then taken, n = taken + Cured(q, crafts), n - 2 * crafts
                        else selfMade[Id(q)], n = (selfMade[Id(q)] or 0) + crafts, n - crafts end
                    end
                    local more = math.max(0, (EACH[p.key] or 0) * n - own)
                    took[Id(p)], taken = (took[Id(p)] or 0) + more, taken + more
                    if p.key == CURED then made2 = made2 + n end
                    -- (units posted before the maker made any count against what it makes: more is bought, never less; what it
                    -- took of another pick's is bought again, so is what one took that was to craft it itself;
                    -- and what the maker makes first stands in for what is gone; completed, it buys or makes none of what its
                    -- crafts took before: the pick it took them from buys them; one that was to craft some again for itself and
                    -- uses units bought for another in their place: that one buys them again)
                    most = not (posted and p.key == SALT) and buys + math.max(0, Gone() - gone) + (SelfCrafts(p) > 0 and taken + remade or 0)
                        + (p.key == SALT and gone or 0) + (FM.PickDone(p) and math.max(gone, took[Id(p)] - more) or 0) or nil
                end
                log[#log + 1] = "made " .. n .. " " .. p.key
            end
            Check(planned, most)
        end
    end
end)

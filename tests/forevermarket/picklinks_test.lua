-- ForeverMarket trade/PickLinks.lua, trade/Picks.lua, ui/table/*.lua: one pick of the plan makes what another needs (FRV-722).
-- Rules:
--   * linked, the two stay two picks; the one that needs the units takes them before it buys any, whichever comes first
--     in the plan, and buys only the rest: its buy step, its Invest, the sniper's units and the tooltip's line
--   * the maker keeps them ("keep 1 for pick #2 (...)  >  list 0") and lists the rest; its Expected counts them at what
--     they would have cost the other on the AH
--   * the plan's totals count each unit once, and the plan being made spends the gold saved on its other picks
--   * units made already count too (a completed maker, also once it left the plan), less those posted or gone from the bags
--   * a frozen pick's plan stays as it is; a link only lowers what it still costs
--   * a maker on cooldown gives what it has and one cast while it is ready; a hidden maker, one out of scope, one whose
--     units are listed or that waits for a better price than they save gives none
--   * two picks that need each other's item never wait for each other
-- What the craft queue does with linked picks is craftqueue_test.lua's.
local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Cost.lua", "trade/Places.lua",
    "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000
local G = 10000
local MAT, SALT, LEGS, HIDE = "900", "201", "202", "203"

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

local PRICE = { [MAT] = 1000, [SALT] = 10000, [LEGS] = 60000, [HIDE] = 30000, ["204"] = 20000 }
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
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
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
    FM.CraftedSince = function(key, since)
        local n = 0
        for _, line in ipairs(FM.R().crafts or {}) do
            local t, k, q = line:match("^(%d+),([^,]+),(%d+)")
            if k == key and tonumber(t) >= since then n = n + tonumber(q) end
        end
        return n
    end
    local VIEW = { Get = function(key) return { ladder = { { PRICE[key], key == MAT and 100000 or 50 } }, qty = 50, own = 0 } end }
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
    FM.ReplanPicks = function(edited, v, extra, place) return replan(edited, v or VIEW, extra, place) end
    FM.PicksNow = function(trade, v) return picksNow(trade, v or VIEW) end
    function w.Pick(key)
        for _, p in ipairs(FM.trade.picks) do if p.key == key then return p end end
    end
    function w.Steps(key) return (FM.PickStepsText(w.Pick(key)):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    function w.Buy(key, n) FM.LogPurchase(key, n, n * 1000) w.bags[key] = (w.bags[key] or 0) + n env.FlushTimers() end
    function w.Craft(key, n)
        local r = FM.R()
        r.crafts = r.crafts or {}
        r.crafts[#r.crafts + 1] = string.format("%d,%s,%d,%d", env.clock, key, n, n)
        w.bags[key] = (w.bags[key] or 0) + n
        for _, row in ipairs(w.rows.crafts) do
            if row.key == key then for _, p in ipairs(row.parts) do w.bags[p.key] = (w.bags[p.key] or 0) - p.n * n end end
        end
        FM.PickCrafted(key)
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

H.test("links: the pick that needs the item takes the other's units first and buys only the rest", function()
    local w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
    local FM = w.FM
    H.eq(w.Steps(SALT), "Buy 1 Item 900 up to 10s 00c  >  make 1  >  keep 1 for pick #2 (Item 202)  >  list 0", "the maker keeps it")
    H.eq(w.Steps(LEGS), "Use 1 Item 201 you make (pick #1)  >  buy 1 Item 201 up to 1g 00s (+1 more)  >  make 1  >  list at 6g 00s for 8h",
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
    H.eq(MaterialLine(FM, w.Pick(LEGS), SALT), "1 you make (pick #1), buy 1 up to 1g 00s", "the material's line")
    w.Buy(SALT, 1)
    H.eq(MaterialLine(FM, w.Pick(LEGS), SALT), "1 you make (pick #1), bought 1", "1 bought")
    H.eq((FM.PickKeepNote(w.Pick(SALT)):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")),
        "The 1 it keeps for your other picks counts at the 1g 0s 0c they would pay for it on the AH, not at a sale.", "the maker's note")
    H.eq(FM.PickKeepNote(w.Pick(LEGS)), nil, "none for the other")
    -- all of it made: nothing to snipe, and that is said as it is
    w = World({ { SALT, 5 }, { HIDE, 2 } }, { rows = function(rows) rows[2], rows[3] = rows[3], nil end })
    FM, env = w.FM, w.env
    H.eq(w.Steps(HIDE), "Use 2 Item 201 you make (pick #1)  >  make 2  >  list at 3g 00s for 8h", "it buys nothing")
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
    H.eq(w.Steps(SALT), "Buy 5 Item 900 up to 10s 00c  >  make 5  >  keep 2 for pick #2 (Item 202)  >  list 3 at 1g 00s for 8h", "lists the rest")
    H.eq(w.Steps(LEGS), "Use 2 Item 201 you make (pick #1)  >  buy 1 Item 900 up to 10s 00c  >  make 1  >  list at 6g 00s for 8h", "buys none")
    local picks = FM.trade.picks
    picks[1], picks[2] = picks[2], picks[1]
    FM.NumberPicks(FM.trade)
    H.eq(w.Steps(LEGS):match("^[^>]+"), "Use 2 Item 201 you make (pick #2, make it first)  ", "its maker has the higher number")
    Totals(w, "turned round")
    -- the status: only what it lists moves with the price
    local salt = w.Pick(SALT)
    local _, now = FM.PickStatus(salt, 9000)
    Near(now, FM.PickExpected(salt) - 3 * 1000 * 0.95 * salt.conf * salt.sellShare, "a lower price: 3 units of it")
end)

H.test("links: two picks need it, each gets its own", function()
    local w = World({ { SALT, 3 }, { LEGS, 1 }, { HIDE, 2 } })
    local FM = w.FM
    H.eq(w.Steps(SALT):match("keep.*"), "keep 3 for picks #2 and #3  >  list 0", "3 kept")
    local taken = FM.LinkedUnits(w.Pick(LEGS), SALT) + FM.LinkedUnits(w.Pick(HIDE), SALT)
    H.eq(taken, 3, "no unit twice")
    H.eq(w.Left(LEGS, SALT) + w.Left(HIDE, SALT), 1, "1 of the 4 is bought")
    H.eq(FM.trade.pickNeed, 3000 + 11000 + 10000 + 10000 - 20000 + 10000 - 10000 + 1000 - 1000, "and the plan's gold")
    Totals(w, "two picks")
end)

H.test("links: crafted, used, posted: the units follow", function()
    local w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
    local FM, env = w.FM, w.env
    w.Buy(MAT, 1)
    w.Craft(SALT, 1)
    FM.LinksFollow()
    H.eq(w.Steps(LEGS):match("^[^>]+"), "Use 1 Item 201 you made (pick #1)  ", "made")
    H.eq(w.Steps(SALT):match("keep.*"), "keep 1 for pick #2 (Item 202)  >  list 0", "the completed maker still says so")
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
    H.eq(w.Steps(SALT):match("made 1.*"), "made 1  >  list at 1g 00s for 8h", "and the maker lists it")
    -- used by the crafts of the pick that needed it
    w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
    FM, env = w.FM, w.env
    w.Buy(MAT, 1)
    w.Craft(SALT, 1)
    env.clock = env.clock + 60
    w.Buy(SALT, 1)
    H.eq(w.Left(LEGS, SALT), 0, "1 bought, 1 made: nothing left to buy of it")
    w.Buy(MAT, 1)
    H.eq(w.Steps(LEGS):match("bought the materials") ~= nil, true, w.Steps(LEGS))
    w.Craft(LEGS, 1)
    FM.LinksFollow()
    H.same({ w.bags[SALT], w.Left(LEGS, SALT) }, { 0, 0 }, "used")
    H.eq(w.Steps(SALT):match("keep.*"), "keep 1 for pick #2 (Item 202)  >  list 0", "kept, not for sale")
    H.eq(w.Steps(LEGS):match("[Uu]se "), nil, "the completed pick uses nothing any more")
    -- gone from the bags some other way: no unit to give
    w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
    w.Craft(SALT, 1)
    w.bags[SALT] = 0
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
        H.eq(w.Steps(SALT):match("keep.*"), "keep 2 for pick #2 (Item 203)  >  list 0", what .. ": kept")
        Totals(w, what)
        w.Craft(HIDE, 1)
        FM.LinksFollow()
        H.same({ w.Left(HIDE, SALT), FM.LinkedUnits(w.Pick(HIDE), SALT) }, { 0, 2 }, what .. ": both used")
        H.eq(w.Steps(SALT):match("keep.*"), "keep 2 for pick #2 (Item 203)  >  list 0", what .. ": still kept")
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
    H.eq(FM.LinksText(FM.PickLinks(picks)), nil, "nothing to give")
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
end)

H.test("links: a frozen pick: bags before buying, its plan unchanged, its cost never raised, over new plans", function()
    local w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
    local FM, env = w.FM, w.env
    H.eq((FM.FreezePick(LEGS)), true, "frozen")
    local before = FM.FrozenCopy(w.Pick(LEGS))
    w.Buy(MAT, 1)
    env.clock = env.clock + 60
    w.Craft(SALT, 1)
    local function Check(what, steps)
        local p = w.Pick(LEGS)
        H.eq(w.Steps(LEGS):match("[Uu]se [^>]+"), steps, what)
        H.same({ p.invest, p.expected, p.purchases }, { before.invest, before.expected, before.purchases }, what .. ": its own plan stays")
        H.eq(FM.PickInvest(p) <= before.invest, true, what .. ": never dearer")
        H.eq(FM.LinkedUnits(p, SALT), 1, what .. ": 1 unit")
        Totals(w, what)
    end
    Check("its maker completed", "use 1 Item 201 you made (pick #1)  ")
    -- the completed maker leaves with the next plan, which lets no other pick have the unit
    w.rows.crafts[3] = Craft(HIDE, { { SALT, 1 } })
    w.rows.crafts[1] = Craft("204", { { MAT, 1 } })
    FM.sources.byKey[HIDE], FM.sources.byKey["204"] = w.rows.crafts[3].craft, w.rows.crafts[1].craft
    env.clock = env.clock + 600
    w.Plan()
    H.same({ w.Pick(SALT), w.Pick(HIDE) ~= nil }, { nil, true }, "the maker left, a new pick needs the item too")
    Check("a new plan", "use 1 Item 201 you made  ")
    H.eq((w.Pick(HIDE).mats[SALT] or {}).stock or 0, 0, "the unit is not the new pick's: " .. w.Steps(HIDE))
    H.eq(FM.LinkedUnits(w.Pick(HIDE), SALT), 0, "nor linked to it")
    Near(FM.trade.pickNeed, 11000 - 1000 + w.Pick("204").invest + w.Pick(HIDE).invest, "the gold of the frozen one: 1 salt (1 material bought)")
    -- the item is made again: the unit you have and the one the new pick makes
    w.rows.crafts[4] = Craft(SALT, { { MAT, 1 } })
    FM.sources.byKey[SALT] = w.rows.crafts[4].craft
    env.clock = env.clock + 600
    w.Plan()
    local salt = w.Pick(SALT)
    H.eq(w.Steps(LEGS):match("[Uu]se [^>]+"), "use 1 Item 201 you made, 1 you make (pick #" .. salt.rank .. ", make it first)  ", "both")
    H.same({ salt.held or 0, w.Steps(SALT):match("keep %d+ for pick") ~= nil }, { 0, true }, "the new pick does not count the one set aside: " .. w.Steps(SALT))
    H.eq(FM.KeptUnits(salt), 1 + FM.LinkedUnits(w.Pick(HIDE), SALT), "and keeps what both need")
    Totals(w, "made again")
    w.rows.crafts[4] = nil
    env.clock = env.clock + 600
    w.Plan()
    -- posted: the frozen pick buys both, no more than it was frozen with
    env.clock = env.clock + 60
    w.Post(SALT, 1)
    FM.LinksFollow()
    H.same({ w.Left(LEGS, SALT), (w.Money(LEGS)) }, { 2, before.invest }, "as it was frozen")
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
    H.eq(w.Steps(SALT):match("keep.*"), "keep 1 for pick #" .. legs.rank .. " (Item 202)  >  list 0", "which it says")
    H.eq(FM.PickInvest(legs), legs.invest, "paid nothing for it already")
    Totals(w, "as stock")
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
    H.eq(w.Steps(LEGS):match("[Uu]se "), nil, "and its steps say nothing of it")
    H.eq(w.Steps(SALT):match("keep"), nil, "nor the maker's")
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
    H.eq(w.Steps(SALT):match("make 1.*"), "make 1  >  list at 1g 00s for 8h", "nobody to keep it for")
end)

H.test("links: the plan spends the gold they save", function()
    local function Plan(linked)
        local w = World({ { SALT, 1 }, { LEGS, 1 } }, { rows = Two })
        w.FM.GetSettings().tableInvestAmount = 32000
        w.rows.crafts[3] = Craft(HIDE, { { SALT, 1 } })
        w.FM.sources.byKey[HIDE] = w.rows.crafts[3].craft
        if not linked then w.FM.PickLinks = function() return { list = {}, into = {}, out = {} } end end
        w.env.clock = w.env.clock + 600
        w.Plan()
        H.eq(w.FM.trade.pickNeed <= 32000, true, "within the budget")
        return w
    end
    local with, without = Plan(true), Plan(false)
    local a, b = with.Pick(HIDE), without.Pick(HIDE)
    H.same({ b and b.made, a and a.made }, { 1, 2 }, "10s and 2g 10s of 3g 20s: the 1g saved makes one more")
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
    -- a pick frozen before 1.184 has no cost of its purchases: their price it buys up to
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

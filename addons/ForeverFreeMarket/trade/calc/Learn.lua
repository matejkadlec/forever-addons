local _, FM = ...

-- The Learn tab's numbers: which recipes fit its limits, what learning one costs, the days until it is paid back; what a
-- craft earns a day (PPD, Craft's too)
local TC = FM.TradeCalc

local type = type
local pairs = pairs
local ipairs = ipairs
local math_max = math.max
local math_min = math.min

-- The limits of a tab's filters for recipes still to learn: the highest skill and the highest character level a way
-- to learn one may ask for ("Over skill level" / "Over character level" and their caps, FRV-89, FRV-91). level nil =
-- your level is not known: no level limit
function FM.RecipeLimits(filters, skillNow, level)
    local skill = (skillNow or 0) + (filters.overSkill and (filters.overSkillCap or 0) or 0)
    local maxLevel = level and (level + (filters.overLevel and (filters.overLevelCap or 0) or 0)) or math.huge
    return skill, maxLevel
end

-- A recipe still to learn passes a tab's limits when one way to learn it fits both the skill and the level (an
-- unknown skill or level counts as none). A recipe without any known way passes: nothing tells it apart. ranks (Craft,
-- FRV-1335): a way over the cap of the character's rank also asks for the level of the ranks up to it
function FM.RecipeFits(craft, maxSkill, maxLevel, ranks)
    local routes = craft.learnAll or craft.learn or {}
    if not routes[1] then return true end
    for _, r in ipairs(routes) do
        if (r.req or 0) <= maxSkill and (r.level or 0) <= maxLevel then
            local _, level = nil, nil
            if ranks and FM.RankFor then _, level = FM.RankFor(craft.profName, craft.skillCap, r.req) end
            if (level or 0) <= maxLevel then return true end
        end
    end
    return false
end

-- What a way to learn a row's recipe costs at the pass's prices (row.learnPrices, CraftRow); a row without them (a
-- material without a price stops CraftRow before) has the way's own price. A vendor not opened yet whose pattern you saw at
-- another one asks what that one does (route.as, trade/Places.lua)
local function LearnRoutePrice(row, route)
    local prices = row.learnPrices
    if prices then return prices[route.as or route] end
    return route.price
end
FM.LearnRoutePrice = LearnRoutePrice -- trade/picks/, ui/RowTips.lua, ui/table/Columns.lua

-- What learning a row's recipe costs: the cheapest of its ways, one of each kind and each from its nearest NPC
-- (FM.LearnWays, FRV-1321); those open at your skill now, for a recipe above it every one. A way that needs a reputation
-- you do not have counts only when every way does (FRV-325)
function FM.LearnCosts(row)
    local craft = row.craft
    row.learnCost, row.learnAH, row.learnItems, row.learnRoute = nil, nil, nil, nil
    row.learnMark = FM.LearnMark(craft)
    local routes, lockedOnly = FM.LearnWays(craft, true), true
    if not routes[1] then routes = FM.LearnWays(craft) end
    for _, route in ipairs(routes) do
        local price = LearnRoutePrice(row, route)
        local locked = price and FM.RouteRepLocked and FM.RouteRepLocked(craft, route) and true or false
        -- the first way you can use replaces a locked one
        if price and ((lockedOnly and not locked) or (lockedOnly or not locked) and (not row.learnCost or price < row.learnCost)) then
            row.learnCost, lockedOnly = price, locked
            -- the cheapest way is the pattern on the AH: the shopping list holds it (FRV-79)
            row.learnAH = route.kind == "ah" and route.key or nil
            row.learnItems = route.costs -- or the items the vendor is paid in (FRV-533)
            row.learnRoute = route -- where it is (FRV-622: which character is nearest, trade/Crafters.lua)
        end
    end
end

-- Where to learn a row's recipe, as Learn shows it: the way it counts, so the NPC and the price are of one way (until
-- FRV-1321 a place beat a cheaper pattern on the AH here, unlike on every other tab). A row that counts none (no price of a
-- material): one your reputation allows, then the cheapest with a price, then an NPC paid in something without one (FRV-533:
-- Merchant's Favor), then a pattern not on the AH now
local function LearnPlace(row)
    local craft = row.craft
    if row.learnRoute then return row.learnRoute end
    local route, routeLocked, routePrice
    for _, r in ipairs(FM.LearnWays(craft)) do
        local locked = FM.RouteRepLocked and FM.RouteRepLocked(craft, r) and true or false
        local price = LearnRoutePrice(row, r)
        local better = not route
        if route and locked ~= routeLocked then
            better = routeLocked
        elseif route and (price == nil) ~= (routePrice == nil) then
            better = price ~= nil
        elseif route and price then
            better = price < routePrice
        elseif route then
            better = route.kind == "ah" and r.kind ~= "ah"
        end
        if better then route, routeLocked, routePrice = r, locked, price end
    end
    return route
end

-- A row as it is read: while you stand in another zone than at its pass, or a standing changed, its nearest NPCs, and with
-- them its price and payback, are others (FRV-1321). Everything that shows a row's way to learn asks here first; the plan
-- keeps what it counted
function FM.LearnFollow(row)
    local craft = row.craft
    if row.learned ~= false or not craft or not row.learnMark or row.learnMark == FM.LearnMark(craft) then return row end
    if row.learnPrices then FM.LearnCosts(row) else row.learnMark = FM.LearnMark(craft) end
    if row.route then row.route = LearnPlace(row) end
    if row.repRoute then
        row.routeRecipe = TC.RecipeAt(row, row.repRoute.standing) or row.routeRecipe
        if type(row.profit) == "number" and row.profit > 0 then row.payback = (row.routeCost + row.routeRecipe) / row.profit end
    else
        row.payback = row.learnCost and type(row.profit) == "number" and row.profit > 0 and row.learnCost / row.profit or nil
    end
    TC.LearnDays(row)
    return row
end

-- The character a recipe's route counts for: another character's key (FRV-12), nil for the logged-in one
local function RouteChar(craft)
    return type(craft) == "table" and craft.other and craft.char or nil
end

---------------------------------------------------------------- the pattern of a recipe still to learn (FRV-1333)
-- Who learns a recipe may buy its pattern on the AH also where a vendor or a trainer is cheaper: a click lists it on the
-- Buying tab (FM.ShoppingList, trade/Buy.lua). The costs count the cheapest way all the same

-- The pattern of a craft its character holds and where, "Pattern: Blue Overalls in your mailbox"; nil for none
function FM.PatternHeld(craft)
    local who = RouteChar(craft)
    for _, route in ipairs(craft.learnAll or craft.learn or {}) do
        local key = route.kind == "ah" and route.key or route.pattern
        -- (a pattern bought out is known from the purchase until you look into the mailbox: FM.InMail counts commodities)
        local bought = key and not who and FM.ItemBoughtSince and FM.ItemBoughtSince(key, FM.mailboxReadAt or 0) or 0
        if key and (bought > 0 or FM.UnitsHeldBy and FM.UnitsHeldBy(key, who) > 0) then
            local place
            if who then
                place = "on " .. tostring(FM.CraftOtherChar(craft) or who)
            else
                local all, _, _, bags = FM.Owned(key)
                place = (bags or 0) > 0 and "in your bags" or (all or 0) > 0 and "in your bank" or "in your mailbox"
            end
            return key, FM.GetName(key) .. " " .. place
        end
    end
    return nil
end

-- The pattern a click on a row lists: the AH sells it, the recipe is not learned and its character holds none
function FM.RowPattern(row)
    if row.learned ~= false or not row.patternPrice or FM.PatternHeld(row.craft) then return nil end
    return row.patternKey
end

-- The same of a pick that learns its recipe (its row, the character's own); second value the row. nil once it is learned,
-- completed, or no longer a row
function FM.PickPattern(pick)
    if pick.kind ~= "learn" and pick.kind ~= "level" or FM.PickDone(pick) then return nil end
    local row = FM.LearnRowOf and FM.LearnRowOf(pick.key, pick.char)
    return row and FM.RowPattern(row), row
end

-- Who teaches a row's recipe for less than its pattern costs on the AH: { who = "Gina MacGregor (Westfall) sells it for",
-- price, approx, costs = the text of what else he is paid in }; nil where the AH is the cheapest way or nobody's price is
-- known. Its text: FM.BuyCheaperText, ui/buy/Bar.lua
function FM.PatternCheaper(row)
    local craft, route, price = row.craft, FM.LearnFollow(row).learnRoute, row.learnCost
    if not (route and price and route.npc) then return nil end
    local near = FM.LearnNear(craft, route)
    return { price = price, approx = route.approx, costs = route.costs and FM.RouteCostsText(route) or nil,
        who = string.format("%s %s it for", near and FM.VendorLabel(near.list[1]) or route.npc,
            route.kind == "trainer" and "teaches" or "sells") }
end

-- Learn tab: the lowest skill and character level any known way teaches it at (minSkillEst: that skill is only an
-- estimate, FRV-359), where to learn it (LearnPlace), and what a piece sold for, cost and earned over the last
-- 7 days (row.week, the weighted week of FRV-746: FM.RecipeWeek, trade/Week.lua; nil with too few days)
local function LearnInfo(row)
    local craft = row.craft
    local minSkill, minEst, minLevel
    for _, r in ipairs(craft.learnAll or craft.learn or {}) do
        -- a known skill beats an estimate of the same skill
        if r.req and (not minSkill or r.req < minSkill or (r.req == minSkill and not r.est)) then
            minSkill, minEst = r.req, r.est and true or false
        end
        if not minLevel or (r.level or 0) < minLevel then minLevel = r.level or 0 end
    end
    row.minSkill, row.minSkillEst, row.minLevel, row.route = minSkill, minEst or nil, minLevel, LearnPlace(row)
    row.learnMark = row.learnMark or FM.LearnMark(craft) -- (a row without a price of its materials)
    row.skillNow = craft.skillNow
    local week = FM.RecipeWeek and FM.RecipeWeek(row)
    row.week = week
    if not week or week.cost <= 0 then return end
    row.sell7, row.cost7, row.profit7 = week.sell, week.cost, week.profit
    row.p1g7 = week.profit / week.cost * 10000
end

---------------------------------------------------------------- Learn: the route to a standing and the days (FRV-510)
-- A recipe whose every way to learn it is locked by a reputation (FM.RepLocked) and whose character has a route to that
-- standing (FM.RepRoute, FRV-509: turn-ins bought on the AH) counts the route: Learn's Cost is the route plus the recipe
-- at the standing the route reaches (a vendor's 10% from Honored, FM.RoutePriceAt), Pays back the crafts until both are
-- back. row.learnCost keeps the recipe's own price: Picks' learn candidates and Craft's name cell are as before. Every
-- Learn row also gets the days its payback takes at the pace you sell (FRV-494): three listings a day of half the 8h
-- buyers, 75% of each sold, measured on the maintainer's own sales (5.6 and 5.5 units a day against 4.9 and 6.3 by
-- this rule). That is the pace of a seller who is always listed; FM.OwnPace says which part of it you reach (FRV-752)
FM.PAYBACK_PACE = 0.375

---------------------------------------------------------------- Learn: the week's numbers and your own pace
-- A recipe pays over days, so a Learn row shows its weighted week (row.week, FM.RecipeWeek, FRV-749) where it has one:
-- Profit, PPG, PPD, Pays back and "Adds per day"; a row without a week the price now. The row is the same table as
-- Craft's and Picks' (row.profit, row.p1g and row.payback stay the price now), so Learn asks these functions. hour =
-- true: the price now whatever the week says (Craft's tooltip)
-- UNDER: the price now this far under the week's listings is named in the tooltip; FELL: this far, it may have
-- fallen for good (FRV-724: from 70% to 95% of the week it came back within 5 days in 72 to 79% of the cases, under
-- 70% in 34%)
FM.LEARN_PRICE = { UNDER = 0.05, FELL = 0.3 }

-- The profit per craft and per 1g a Learn row shows, and its week when they are the week's
function FM.LearnProfit(row, hour)
    local w = not hour and row.week
    if type(w) == "table" and type(w.profit) == "number" then
        local p1g = type(w.cost) == "number" and w.cost > 0 and w.profit / w.cost * 10000 or nil
        return w.profit * FM.CraftYield(row.craft), p1g, w
    end
    return row.profit, row.p1g, nil
end

-- Whether a week was in profit on too few of its weighted days (FM.WEEK.SHARE)
function FM.WeekTooFew(w)
    return type(w) == "table" and type(w.share) == "number" and w.share < FM.WEEK.SHARE - 1e-9
end

-- Learn's Profitable: a PPG of at least 1c, and a row with a week in profit on FM.WEEK.SHARE of its weighted days
function FM.LearnPays(row)
    local _, p1g, w = FM.LearnProfit(row)
    return type(p1g) == "number" and p1g >= 0.5 and not FM.WeekTooFew(w)
end

-- Crafts (not rounded) until the recipe, and the reputation route it needs, is back; nil without a profit or a cost
function FM.LearnPayback(row, hour)
    FM.LearnFollow(row)
    local profit, _, w = FM.LearnProfit(row, hour)
    if not w then return row.payback end
    local cost = row.repRoute and row.routeCost and row.routeRecipe and (row.routeCost + row.routeRecipe) or row.learnCost
    if type(cost) ~= "number" or profit <= 0 then return nil end
    return cost / profit
end

-- How far the price now is under the week's listed price, as a share of it (0.19: 19% under); nil when it is not
-- FM.LEARN_PRICE.UNDER under it, without a week or without a price now. Not against what buyers paid (w.sell, FRV-1291):
-- the price now is a listing, and the two limits were measured on listings, as Picks' wait (FM.ListedWeek)
function FM.LearnPriceUnder(row)
    local w = row.week
    local listed = type(w) == "table" and (w.listed or w.sell)
    if type(listed) ~= "number" or listed <= 0 or type(row.sell) ~= "number" then return nil end
    local under = 1 - row.sell / listed
    return under >= FM.LEARN_PRICE.UNDER - 1e-9 and under or nil
end

-- Your own pace (FRV-752): which part of FM.PAYBACK_PACE you reach on the gear you craft, over the last DAYS days. The
-- pieces you sold of every item posted POSTS times or more in them, over the pieces the rule counts for the same items
-- from each one's first post in the window to now (an item you stopped listing counts on: you did not list it). Nothing
-- with fewer than ITEMS such items or SOLD pieces; MIN to MAX. Measured in FRV-724: 38% (32 items, 1,983 of 5,265)
FM.OWN_PACE = { DAYS = 14, POSTS = 3, ITEMS = 5, SOLD = 50, MIN = 0.1, MAX = 1 }

-- crafted[key] = true: the items you know a recipe for. Returns the factor (nil when not known) and what it was
-- measured on { items, sold, rule }. Reads the logs, writes nothing. pause: called once the logs are read and after each
-- item, where the work may wait for the next frame
function FM.OwnPace(crafted, nowMinutes, pause)
    local P = FM.OWN_PACE
    local since = nowMinutes - P.DAYS * 1440
    local book = FM.ListingsRecord(nowMinutes, { r = FM.R(), from = since, noBatches = true })
    local seen = { items = 0, sold = 0, rule = 0 }
    if pause then pause(true) end
    for key, list in pairs(book.byKey) do
        -- single items only: a stacking product's buyers (potions, thousands a day) would drown the gear's, and no
        -- listing of yours could ever reach the rule there
        if crafted[key] and #list >= P.POSTS and list[1].kind == "i" then
            local perDay = FM.ItemDemand(key, nowMinutes).buyers.perDay
            if type(perDay) == "number" and perDay > 0 then
                local first = nowMinutes
                for _, L in ipairs(list) do first = math_min(first, L.t) end
                seen.items = seen.items + 1
                seen.sold = seen.sold + book.SoldIn(key, since, nowMinutes)
                seen.rule = seen.rule + FM.PAYBACK_PACE * perDay * (nowMinutes - first) / 1440
            end
            if pause then pause() end
        end
    end
    if seen.items < P.ITEMS or seen.sold < P.SOLD or seen.rule <= 0 then return nil, seen end
    return math_max(P.MIN, math_min(P.MAX, seen.sold / seen.rule)), seen
end

-- The pass's own pace (its Learn step): measured once per step of the rows' time (FM.RowsStep) while the same items are
-- crafted, as 14 days of logs take about 30 ms to read and one step hardly moves them; so rows kept have the pace a whole
-- pass would give them (FRV-767). Returns what FM.OwnPace does. pause (FM.PieceBreak, FRV-867): the work may take several
-- frames; an error in it still leaves only the pace unknown (a coroutine of its own: Lua 5.1 cannot pause inside a pcall)
local function InTurns(pause, fn, crafted, nowMinutes)
    if not pause then return pcall(fn, crafted, nowMinutes) end
    local co = coroutine.create(fn)
    local function Stop(step)
        if step or FM.FrameTimeLeft() == false then coroutine.yield() end
    end
    local ok, pace, seen = coroutine.resume(co, crafted, nowMinutes, Stop)
    while ok and coroutine.status(co) ~= "dead" do
        pause(true)
        ok, pace, seen = coroutine.resume(co)
    end
    return ok, pace, seen
end

local paceKept = {}
function FM.OwnPaceNow(crafted, nowMinutes, pause)
    local r, step, n = FM.R(), FM.RowsStep(nowMinutes), 0
    for _ in pairs(crafted) do n = n + 1 end
    local k = paceKept
    if k.r ~= r or k.step ~= step or k.n ~= n then
        local ok, pace, seen = InTurns(pause, FM.OwnPace, crafted, nowMinutes)
        k = { r = r, step = step, n = n, pace = ok and pace or nil, seen = ok and seen or nil }
        paceKept = k
    end
    return k.pace, k.seen
end

-- The days n crafts of a row take to sell at FM.PAYBACK_PACE of its made item's buyers a day (row.buyersDay), times
-- your own pace where it is known (row.ownPace, FRV-752); nil when the buyers are not known
function FM.PaybackDays(crafts, row)
    local perDay = type(row) == "table" and row.buyersDay
    if type(crafts) ~= "number" or type(perDay) ~= "number" or perDay <= 0 then return nil end
    return crafts * FM.CraftYield(row.craft) / (FM.PAYBACK_PACE * perDay * (row.ownPace or 1))
end

-- What a row's way to learn (row.route, Learn's choice) costs at a standing with its vendor; a pattern on the AH and
-- a way without a price: the row's own learn cost
local function RecipeAt(row, standing)
    local route = row.route
    if type(route) == "table" and route.kind ~= "ah" and type(route.price) == "number" then
        return FM.RoutePriceAt(route, standing)
    end
    return row.learnCost
end
TC.RecipeAt = RecipeAt

-- What a Learn row's recipe adds a day (FRV-752): at your own pace (row.ownPace; without one as the second), and if
-- always listed, FM.PAYBACK_PACE of its buyers a day; 0, 0 when it earns nothing or the buyers are not known
function FM.LearnPerDay(row, hour)
    local profit = FM.LearnProfit(row, hour)
    if type(profit) ~= "number" or profit <= 0 or type(row.buyersDay) ~= "number" then return 0, 0 end
    local always = profit * FM.PAYBACK_PACE * row.buyersDay / FM.CraftYield(row.craft)
    return always * (row.ownPace or 1), always
end

-- PPD, profit per day (FRV-1144, in place of a profit per hour of crafting, which counted hours full of crafts nobody buys:
-- +506678g for boots that sell once in five days): the profit of what you sell of a row's item in a day, divided by
-- (1 + the hours of crafting that takes). So a quick craft is worth what its buyers pay, one hour of crafting halves it
-- and a slow craft falls towards its profit per hour. The pieces a day are those of FM.LearnPerDay: the buyers a day
-- (row.buyersDay) x FM.PAYBACK_PACE x your own pace. A losing craft's loss a day counts without the time, else a slow
-- loss would look better than a quick one. learn: at the row's week (FM.LearnProfit), else at the price now
-- Returns the PPD, the pieces a day and the seconds of crafting they take; nil, nil, nil and why while a part of it is
-- not known
function FM.ProfitPerDay(row, learn)
    local profit = row.profit
    if learn then profit = FM.LearnProfit(row) end
    if type(profit) ~= "number" then return nil, nil, nil, "no price yet" end
    if type(row.buyersDay) ~= "number" then return nil, nil, nil, "its buyers are not known yet" end
    local each = FM.CraftRowSeconds(row)
    if not each then return nil, nil, nil, "craft time unknown until the recipe is read in the profession window" end
    local pieces = row.buyersDay * FM.PAYBACK_PACE * (row.ownPace or 1)
    local crafts = pieces / FM.CraftYield(row.craft)
    local gold, seconds = crafts > 0 and profit * crafts or 0, crafts * each
    if gold > 0 then gold = gold / (1 + seconds / 3600) end
    return gold, pieces, seconds
end

-- The days of the payback a Learn row shows
function TC.LearnDays(row)
    local payback = FM.LearnPayback(row)
    row.paybackDays = type(payback) == "number" and payback > 0
        and FM.PaybackDays(math_max(1, math.ceil(payback - 1e-9)), row) or nil
end

-- A Learn row's route and days (in the pass, after LearnInfo): row.repRoute, row.routeCost and row.routeRecipe (the
-- recipe at the standing reached) for a row with a route, row.payback counting them; row.buyersDay (FM.Buyers of the
-- made item) and row.paybackDays (of the payback Learn shows, FM.LearnPayback) for every row with one. view: the pass's
-- prices; nowMinutes: the pass's time
function FM.LearnRoute(row, view, nowMinutes)
    row.repRoute, row.routeCost, row.routeRecipe, row.paybackDays = nil, nil, nil, nil
    local craft = row.craft
    if nowMinutes then
        local ok, d = pcall(FM.ItemDemand, row.key, nowMinutes)
        row.buyersDay = ok and d.buyers.perDay or nil
    end
    local lock = row.learned == false and FM.RepLocked and FM.RepLocked(craft)
    local route = lock and FM.RepRoute and FM.RepRoute(lock, RouteChar(craft), view)
    local recipe = route and RecipeAt(row, route.standing)
    if route and type(recipe) == "number" then
        row.repRoute, row.routeCost, row.routeRecipe = route, route.cost, recipe
        row.payback = nil
        if type(row.profit) == "number" and row.profit > 0 then row.payback = (route.cost + recipe) / row.profit end
    end
    TC.LearnDays(row)
end

-- The other recipes a row's route also unlocks (the tooltip's "Also unlocks"): the Learn rows (rows: FM.trade.learn) of
-- the same character that the same faction locks at the route's standing or a lower one and that earn something; and
-- the days the route and all their recipes (this row's too, each at the standing reached) take to come back from their
-- profit a day together (hour: at the prices now). nil without a route or without such a row; days nil when no profit a
-- day is known
function FM.RouteAlsoUnlocks(row, rows, hour)
    local route = type(row) == "table" and row.repRoute
    if not route then return nil end
    local char = RouteChar(row.craft)
    local list = {}
    FM.EachCrafterRow(rows, function(other) -- (another character's rows among them, FRV-622)
        if other ~= row and other.learned == false and type(other.craft) == "table" and RouteChar(other.craft) == char
            and (FM.LearnProfit(other, hour) or 0) > 0 then
            local lock = FM.RepLocked and FM.RepLocked(other.craft)
            if lock and lock.standing <= route.standing and FM.RepFactionID(lock.faction) == route.faction then
                list[#list + 1] = other
            end
        end
    end)
    if not list[1] then return nil end
    local gold, perDay = route.cost + (row.routeRecipe or RecipeAt(row, route.standing) or 0), (FM.LearnPerDay(row, hour))
    for _, other in ipairs(list) do
        gold = gold + (RecipeAt(other, route.standing) or 0)
        perDay = perDay + (FM.LearnPerDay(other, hour))
    end
    return { rows = list, days = perDay > 0 and gold / perDay or nil }
end

-- Handed on to the files after this one
TC.LearnInfo = LearnInfo

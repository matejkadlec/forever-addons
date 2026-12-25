local _, FM = ...

-- The columns of the tabs whose columns live here (Craft, Flip, Farm, Picks, Favorites and Ignored, Learn): their
-- cells, sort keys and header tooltips, with the cell helpers they share
local T = FM.TableUI

local type = type
local ipairs = ipairs
local tostring = tostring
local math_floor = math.floor
local math_max = math.max
local string_format = string.format

local GREY, GREEN, RED, YELLOW, BLUE, LEVEL_MARK, ORANGE = T.GREY, T.GREEN, T.RED, T.YELLOW, T.BLUE, T.LEVEL_MARK, T.ORANGE
local WHITE, Money, P1g, Count, PPG_TIP, PPH_TIP = T.WHITE, T.Money, T.P1g, T.Count, T.PPG_TIP, T.PPH_TIP
local MIN_TIP, ON_AH_TIP, PICK_ON_AH_TIP, C8_TIP = T.MIN_TIP, T.ON_AH_TIP, T.PICK_ON_AH_TIP, T.C8_TIP
local C24_TIP, LIST_TIP, Sold, IconText, QualityColor = T.C24_TIP, T.LIST_TIP, T.Sold, T.IconText, T.QualityColor
local Name = T.Name

---------------------------------------------------------------- columns

-- Favorite, price watch (an eye, FRV-145) and ignored marks behind a name; the Ignored list's row of a pick you hid
-- "(hidden)" (FRV-218, FRV-627)
local function Marks(row)
    local text = ""
    if FM.IsFavorite(row.key) then text = text .. " |A:auctionhouse-icon-favorite:13:13|a" end
    if FM.WatchMark then text = text .. FM.WatchMark(row.key) end
    if FM.IsExcluded and FM.IsExcluded(row.key) then
        text = text .. GREY .. " (ignored)|r"
    elseif row.hiddenPick then
        text = text .. GREY .. " (hidden)|r"
    end
    return text
end
FM.TableNameMarks = Marks -- for the tests

-- What learning a recipe costs (row.learnCost, the cheapest route); a recipe sold only as a pattern that is not on
-- the AH now: its last seen price, true as the second value (shown grey, as the tooltip's Learn it does, ui/RowTips.lua).
-- withRoute (Learn's Cost and Pays back, FRV-510): a recipe behind a reputation with a route to it costs the route and
-- the recipe at the standing reached (trade/calc/Learn.lua FM.LearnRoute); Craft's name cell keeps the recipe's own price
local function LearnCost(row, withRoute)
    if withRoute and row.repRoute and row.routeCost and row.routeRecipe then return row.routeCost + row.routeRecipe, false end
    if row.learnCost then return row.learnCost, false end
    local route = row.route
    if route and route.kind == "ah" then
        local f = FM.LatestRecord(route.key)
        local price = f and FM.Dec(f[2])
        if type(price) == "number" then return price, true end
    end
    return nil, false
end

-- A learn cost for a cell: grey when it is a last seen price
local function LearnCostText(row, withRoute)
    local cost, seen = LearnCost(row, withRoute)
    if not cost then return nil end
    return Money(cost, seen and GREY or nil)
end

-- Learn's Cost: the cost, else what the way shown in Where to get is paid in (FRV-533: "30 Merchant's Favor"), else "?"
-- (no price known yet, a pattern that only drops)
local function LearnCostCell(row)
    local route = row.route
    if route and route.costs and not FM.LearnRoutePrice(row, route) then return FM.RouteCostsText(route) end
    return LearnCostText(row, true) or (GREY .. "?|r")
end
FM.TableLearnCostCell = LearnCostCell -- for the tests

-- The specialization a recipe needs while you have not chosen it (FRV-110, FRV-536), of a recipe row or a favorite's
-- best use: nil else
local function SpecNeed(row)
    local craft = row.craft or (row.src and row.src.craft)
    return craft and craft.specNeed or nil
end

-- " Tribal" in grey after the name of such a recipe, so it shows without hovering
local function SpecMark(row)
    local spec = SpecNeed(row)
    return spec and (" " .. GREY .. spec .. "|r") or ""
end

-- The craft of a row made by using an item (FRV-544: a Craft row, a craft pick, a favorite's best use), nil for any other
local function UseCraft(row)
    if row.kind and row.kind ~= "craft" and row.kind ~= "wait" then return nil end
    local craft = row.craft or (row.src and row.src.craft) or (type(row.row) == "table" and row.row.craft)
    return type(craft) == "table" and craft.useItem and craft or nil
end
FM.TableUseCraft = UseCraft -- the search (ui/table/Rows.lua)

-- " (Salt Shaker)" in grey after the name of such a row
local function UseMark(row)
    local craft = UseCraft(row)
    return craft and craft.useName and (" " .. GREY .. "(" .. craft.useName .. ")|r") or ""
end

-- A recipe still to learn (Craft): grey name, a blue "learn" and what learning it costs
local function NameCell(row)
    local text = QualityColor(row.key) .. Name(row.key) .. "|r" .. UseMark(row)
    if row.learned == false then
        local cost = LearnCostText(row)
        text = GREY .. Name(row.key) .. "|r " .. BLUE .. "learn|r" .. (cost and (" " .. cost) or "")
    end
    return text .. SpecMark(row) .. Marks(row)
end
FM.TableNameCell = NameCell -- the Watchlist's Item column (ui/Watch.lua)

-- The recipes the picks would take once you have the skill (FM.trade.pickLevels, up to 3)
local function LevelFor(key)
    for _, p in ipairs(FM.trade and FM.trade.pickLevels or {}) do
        if p.key == key then return p end
    end
    return nil
end

-- Learn: every row is a recipe to learn, so its quality color and no "learn"; a green arrow on the ones worth leveling for
local function LearnNameCell(row)
    return QualityColor(row.key) .. Name(row.key) .. "|r" .. (LevelFor(row.key) and LEVEL_MARK or "") .. SpecMark(row) .. Marks(row)
end

local function MaxMatCell(row)
    if not row.maxMat then
        if row.craft and row.cost and not row.mainKey then return GREY .. "vendor|r" end
        return GREY .. "-|r"
    end
    if row.maxMat <= 0 then return IconText(row.mainKey) .. RED .. "none|r" end
    return IconText(row.mainKey) .. Money(row.maxMat)
end

local function OnAH(row)
    local text = Count(row.qty)
    if (row.own or 0) > 0 then text = text .. GREY .. " (" .. FM.FormatCount(row.own) .. ")|r" end
    return text
end
FM.TableOnAH = OnAH -- the Watchlist's On AH column (ui/Watch.lua)

-- Profit of an hour of crafting = profit per 1g / time per 1g (1g per 1g in 30 min = 2g/h, 50s per 1g in
-- 10 min = 3g/h), a column of its own (Picks weighs gold against time by its Picks formula, FRV-368). A material it
-- crafts adds its crafting time, a bought one none (FRV-69)
-- profit: the profit per craft to take in place of the row's price now (Learn's week, FRV-749)
local function ProfitPerHour(r, profit)
    local seconds = FM.CraftRowSeconds(r)
    profit = type(profit) == "number" and profit or r.profit
    if not (seconds and seconds > 0 and profit) then return nil end
    return profit / seconds * 3600
end
FM.CraftProfitPerHour = ProfitPerHour -- the row tooltip's Result per craft (ui/RowTips.lua)

-- The PPH cell of Craft and Learn (FRV-361: Learn's rows are the same craft rows; v: Learn's own number): "?" while it
-- is not known (no profit or no craft time), which sorts last both ways (BuildRows: empty values last)
local function PPHCell(r, v)
    v = v or ProfitPerHour(r)
    return v and P1g(v, r.approx or (r.avg and r.avg.est > 0)) or (GREY .. "?|r")
end

-- "5m", "1h", "1h 25m"
local function Age(seconds)
    local minutes = math_floor(math_max(0, seconds) / 60)
    if minutes < 60 then return minutes .. "m" end
    local hours, rest = math_floor(minutes / 60), minutes % 60
    if rest == 0 then return hours .. "h" end
    return string_format("%dh %dm", hours, rest)
end

-- An NPC's place without its coordinates (the tooltip has them): "Drac Roughcut, Loch Modan"
local function NoCoords(where)
    return ((where or "?"):gsub("%s*%([%d%.]+, [%d%.]+%)$", ""))
end

-- The characters that make or learn a row (FRV-622, trade/Crafters.lua), by name in their class colors: "Shapri",
-- "Shapri, Elfiehu", "Shapri and 2 more"; right after the name (Picks: after Type)
local CHAR_TIP = "Character: who makes it, or learns it. With several the first one is the one it is planned with: the character you play, then one in a capital city (for a recipe to learn: near its vendor or trainer), then the higher skill. The tooltip lists them all."
local function CharColumn(tabId, width)
    return { title = "Character", tip = CHAR_TIP, width = width, align = "LEFT",
        text = function(r) return FM.CraftersText(FM.RowCrafters(r, tabId)) or (GREY .. "-|r") end,
        sort = function(r)
            local list = FM.RowCrafters(r, tabId)
            return list and list[1] and list[1].name or ""
        end }
end

local CRAFT_COLUMNS = {
    { title = "Item", width = 218, align = "LEFT", text = NameCell, sort = function(r) return Name(r.key) end },
    CharColumn("latest", 112),
    { title = "PPH", tip = PPH_TIP, width = 100, text = PPHCell, sort = ProfitPerHour },
    { title = "PPG", tip = PPG_TIP, width = 96, text = function(r) return P1g(r.p1g, r.approx or (r.avg and r.avg.est > 0)) end,
        sort = function(r) return r.p1g end },
    -- a recipe still to learn shows its cost in the name cell (NameCell); sorting by it is on the Learn tab
    { title = "Max mat buy", tip = FM.GuideWordTip("maxMat"), width = 116, text = MaxMatCell, sort = function(r) return r.maxMat end },
    { title = "Min. price", tip = MIN_TIP, width = 96, text = function(r) return Money(r.minSell) end, sort = function(r) return r.minSell end },
    { title = "On AH", tip = ON_AH_TIP, width = 84, text = OnAH, sort = function(r) return r.qty end },
    { title = "C/8h", tip = C8_TIP, width = 55, text = function(r) return Sold(r.sold12, r.soldWide, 8) end, sort = function(r) return r.sold12 end },
    { title = "C/24h", tip = C24_TIP, width = 55, text = function(r) return Sold(r.sold12, r.soldWide, 24) end, sort = function(r) return r.sold12 end }
}

-- Flip (FRV-135, FRV-279): one row per flip the rule finds (FM.FlipRule), the action in plain words. A row whose prices
-- are old for its strategy (FM.FlipStale: 15 minutes Underpriced and Buy-out, an hour a Dip) is grey with "prices from
-- 18:52" (Render). Since 1.89 (FRV-327) the Vendor tab's rows are Flip rows too, "Vendor flip" (FM.VendorFlipRow): bought
-- at a vendor ("5 at 27c"), listed now; the vendor stays in the row tooltip (no Vendor column)
local FLIP_COLUMNS = {
    { title = "Item", width = 214, align = "LEFT", text = function(r)
        local stale, _, at = FM.FlipStale(r)
        return NameCell(r) .. (stale and at and (GREY .. "  prices from " .. date("%H:%M", at) .. "|r") or "")
    end, sort = function(r) return Name(r.key) end },
    { title = "Strategy", tip = "Strategy: Underpriced = " .. FM.GuideWord("underpriced").text .. "; Buy-out = " .. FM.GuideWord("buyout").text
        .. "; Dip = " .. FM.GuideWord("dip").text .. ". The three strategies that held up in backtests on saved prices of the author's realm. Vendor flip = "
        .. FM.GuideWord("vendorFlip").text .. ".", -- the strategies are words of the help page (core/Guide.lua)
        width = 86, align = "LEFT", text = function(r) return r.strategy or "?" end, sort = function(r) return r.strategy or "" end },
    { title = "Buy", tip = "Buy: the units to buy and the price to buy up to (every listing of others up to it); a Vendor flip, the units to buy from the vendor at its price (never more than a limited stock).", width = 150,
        text = function(r)
            return Count(r.units) .. GREY .. (r.kind == "vendor" and " at|r " or " up to|r ") .. Money(r.top)
        end, sort = function(r) return r.cost end },
    { title = "List at", tip = "List at: the price to list them at, now for 8h (Underpriced and Buy-out: just under the cheapest listing that stays; a Vendor flip: its usual list price) or once the price is back (Dip, the hours estimated from the units of others under it).",
        width = 144, text = function(r)
            return Money(r.sell) .. GREY .. (r.kind == "dip" and string_format("  wait ~%dh", r.hours or 0) or "  now, 8h") .. "|r"
        end, sort = function(r) return r.sell end },
    { title = "Sells", tip = "Sells: the chance it sells in that time: an Underpriced flip's listing sells about 55% of an item's units in 8h (80% of a commodity's), a Buy-out's or a Vendor flip's 75% of an item's (40% of a commodity's, a Buy-out in a thin market 60%), a Buy-out over one listing that share of one listing; a Dip, how often the price was back within a day in the backtest on the author's realm (an estimate for yours).",
        width = 110, text = function(r)
            if r.kind == "dip" then return string_format("%d%% back in a day", math_floor((r.p24 or 0) * 100 + 0.5)) end
            -- a buy over one listing (FRV-279): the rest counts at half the list price
            if r.batch and r.units > r.batch then
                return string_format("%d%% of one listing (%s) in 8h", math_floor((r.chance or 0) * 100 + 0.5), Count(r.batch))
            end
            return string_format("%d%% in 8h", math_floor((r.chance or 0) * 100 + 0.5))
        end, sort = function(r) return r.kind == "dip" and r.p24 or r.chance end },
    -- the expected profit; the sort counts a Dip's wait (FM.FlipRule's score: expected x 8 / (8 + the hours))
    { title = "Profit", tip = "Profit: the expected profit of the whole flip after the 5% AH cut: what sells in the listing's time, the rest listed again at 85% with its deposit lost. A Dip: its chance that the price comes back, and what such a listing then brought in the backtest. Sorted by profit per 8 hours: a Dip's wait counts.",
        width = 76, text = function(r) return P1g(r.expected) end, sort = function(r) return r.score end, default = true },
    { title = "Worst", tip = "Worst: nothing sells in time (Underpriced, Buy-out, Vendor flip) or the price does not come back (Dip): sold later at 85%, the deposit lost.",
        width = 76, text = function(r) return P1g(r.worst) end, sort = function(r) return r.worst end },
    { title = "Gold", tip = "Gold: what the buy costs.", width = 76, text = function(r) return Money(r.cost) end,
        sort = function(r) return r.cost end },
}

local function FarmLevel(r)
    if r.minL == r.maxL then return tostring(r.minL) end
    return string_format("%d-%d", r.minL or 0, r.maxL or 0)
end

-- Units per node of a herb node row's item (FRV-525): one decimal from 1 up, two under it
local function PerNode(rate)
    return string_format(rate >= 1 and "%.1f" or "%.2f", rate or 0)
end

-- A farm row's luck an hour (FRV-701) in one unit: "+2.1g", "+35s"; "" under 1s
local function LuckText(copper)
    copper = copper or 0
    if copper < 100 then return "" end
    if copper < 10000 then return string_format("+%ds", math_floor(copper / 100 + 0.5)) end
    return string_format("+%.1fg", copper / 10000)
end

-- Farming areas since 1.192 (FRV-701; a row per mob until then): where, the mobs worth killing there, a kill's value,
-- the kills and the gold of an ordinary hour, the rare drops' share apart, how many spots of the zone are the same, whose
-- numbers. An orange "!" after the place: hostile elites in it or next to it. By zone (FM.FarmZoneRows): the zone, then
-- its best area; Spots says how many come near it, Gold/h sorts by the second-best.
-- The other kinds of row: a herb node's (FRV-525) and an ore vein's (FRV-538) have their zone under Area, the herb or the
-- vein with your gathers under Mobs, the skill under Lvl, a node's value under Per kill and the nodes an hour under
-- Kills/h; a dungeon's mob (FRV-303) the dungeon under Area and neither Gold/h nor Kills/h; your own runs of a dungeon
-- (FRV-704) the dungeon, how many runs, a run's gold under Per kill and the runs an hour under Kills/h; an elite's route
-- (FRV-703) "Route" and its zone, its number of spawn points under Spots; without Questie the mobs you killed, one a row
local FARM_MOBS_LETTERS = 42 -- what fits the Mobs column
local FARM_COLUMNS = {
    { title = "Area", tip = "Area: a circle of 150 yards around a place where many mobs worth killing stand, named by its part of the zone, or by the subzone once you killed there. An orange ! means hostile elites in it or next to it: the row's tooltip names them, and the mobs next to them do not count for your pace. By zone: the zone, then where its best area is. Route: an elite with a few spawn points over the whole zone. On a herb node's or ore vein's row the zone, on a dungeon's the dungeon.",
        width = 202, align = "LEFT", text = function(r)
            if r.route then return WHITE .. "Route|r" .. GREY .. "  " .. (r.zone or "?") .. "|r" end
            if r.run then return WHITE .. (r.zone or "?") .. "|r" end
            if not r.area then return GREY .. (r.zone or "?") .. "|r" end
            local place = (r.place or "?") .. (r.danger and (ORANGE .. " !|r") or "")
            if r.zoneRow then return WHITE .. (r.zone or "?") .. "|r" .. GREY .. ", " .. place .. "|r" end
            return WHITE .. place .. "|r" .. GREY .. "  " .. (r.zone or "?") .. "|r"
        end, sort = function(r)
            return (r.route and "Route " or r.area and not r.zoneRow and (r.place or "") .. " " or "") .. (r.zone or "")
        end },
    { title = "Mobs", tip = "Mobs: the ones worth killing there, the most common first. The row's tooltip lists every mob of the area with what a kill gives, also those to skip. On a herb node's or ore vein's row what you gathered, on a dungeon's the mob, or how many of your own runs it is made of.",
        width = 250, align = "LEFT", text = function(r)
            if r.area then return WHITE .. FM.FarmMobsText(r, FARM_MOBS_LETTERS) .. "|r" end
            if r.run then return WHITE .. (r.mobName or "?") .. "|r" end
            if r.vein then
                return IconText(r.key) .. WHITE .. (r.mobName or "?") .. "|r" .. GREY .. string_format(" (%d mined)", r.kills or 0) .. "|r"
            elseif r.node then
                return IconText(r.key) .. WHITE .. Name(r.key) .. "|r" .. GREY .. string_format(" (%d gathered)", r.kills or 0) .. "|r"
            end
            return WHITE .. (r.mobName or "?") .. "|r" .. ((r.kills or 0) > 0 and (GREY .. string_format(" (%d killed)", r.kills) .. "|r") or "")
        end, sort = function(r) return r.mainMob or r.mobName or "" end },
    { title = "Lvl", tip = "Level: of the mobs worth killing. On a herb node's or ore vein's row the skill it asks for.",
        width = 76, text = function(r)
            if r.node then return GREY .. (r.minSkill and ("skill " .. r.minSkill) or r.vein and "ore" or "herb") .. "|r" end
            if r.run then return "" end
            return FarmLevel(r) .. (r.elite and (GREY .. " elite|r") or "")
        end, sort = function(r) return r.minL end },
    { title = "Per kill", tip = "Per kill: what one kill brings without rare drops, on average over the mobs worth killing by how many of each stand there; on a herb node's or ore vein's row what one node brings, on your dungeon runs' an ordinary run.",
        width = 84, text = function(r) return Money(r.perKill) end, sort = function(r) return r.perKill end },
    { title = "Kills/h", tip = "Kills/h: your own pace in the area after 30 minutes of kills there. Until then your pace on mobs of that level after 30 minutes of kills, else on the nearest levels that have them, else 60 (elites 25); slower where the mobs stand more than 30 yards apart or next to hostile elites, and at most 12 for each spawn point. On a herb node's or ore vein's row the nodes per hour of your own gathering or mining in that zone, on your dungeon runs' the runs per hour, 5 at most. A route: at most what its spawn points give back. The row's tooltip says which.",
        width = 52, text = function(r) return r.noRate and "" or string_format(r.run and "%.1f" or "%.0f", r.kph or 0) end, sort = function(r) return r.kph end },
    -- where its numbers come from (FRV-551: the row tooltip's footnote until 1.152)
    { title = "Gold/h", tip = "Gold/h: an ordinary hour, per kill x kills per hour; empty on a dungeon mob's row. Rare drops are not in it (Luck). By zone: the best area's, sorted by the zone's second-best spot. Drop rates: your own after 20 kills of a mob, before that other players' (Forever Drop Tables Data, when it is installed), else Questie's; a herb node's or ore vein's items from your own gathers, an item fewer than 1 in 10 gave at its rate over all you gathered of that node in every zone, a herb seed at its best use. Prices: the cheapest listing of the last deep scan or the usual price of the last 7 days, the lower one; an AH good counts at its price for a quarter of its buyers a day, the rest of what one session brings (2 hours, or what Filters > Session says) at the vendor's price.",
        width = 88, text = function(r) return r.noRate and "" or Money(r.gph, GREEN) end,
        sort = function(r) return r.zoneRow and r.second or r.gph end, default = true },
    { title = "Luck", tip = "Luck: what rare drops add per hour on average. Most hours bring nothing of it, so Gold/h leaves it out; the row's tooltip lists them.",
        width = 60, text = function(r) return r.noRate and "" or BLUE .. LuckText(r.luck) .. "|r" end,
        sort = function(r) return r.noRate and 0 or r.luck or 0 end },
    { title = "Spots", tip = "Spots: how many areas of the zone have the same mobs worth killing; the row shows the best one's numbers, and the arrow goes to the one nearest to you. By zone: how many of the zone's spots come within 80% of its best one. A route: its spawn points.",
        width = 56, text = function(r)
            if r.route then return string_format("%d point%s", r.spawns, r.spawns == 1 and "" or "s") end
            if not r.area then return "" end
            if r.zoneRow then return string_format("%d%s of %d|r", r.near or 0, GREY, r.spots or 0) end
            return tostring(r.spots or 1)
        end, sort = function(r) return r.zoneRow and r.near or r.spots or r.route and r.spawns or 0 end },
    { title = "Conf.", tip = "Confidence: the weakest source of the row's numbers. Yours: your own loot of each mob worth killing and 30 minutes of your kills in the area; on a herb node's or ore vein's row your own gathers and pace, on your dungeon runs' your own runs. Players: the loot or the skin of a mob comes from other players' kills (Forever Drop Tables Data). Estimate: any of it comes from Questie's drop rates, from your average over other mobs or from the default pace, or your loot is known but not yet your pace in the area. The row's tooltip says which.",
        width = 64, text = function(r)
            if r.conf == "yours" then return GREEN .. "Yours|r" end
            return r.conf == "players" and (BLUE .. "Players|r") or (GREY .. "Estimate|r")
        end, sort = function(r) return FM.FARM_CONF[r.conf] or 1 end },
}

-- A pick's Type by FM.PickKind (trade/picks/Kept.lua): craft = Craft and sell, wait = Craft and wait (FRV-103: make now, list
-- once the price is back), stock = what you hold covers the pick (FRV-89), swait = Stock, wait
local KIND_LABEL = {
    craft = GREEN .. "Craft and sell|r", wait = GREEN .. "Craft and wait|r", learn = BLUE .. "Learn|r",
    level = GREY .. "Level for|r", vendor = YELLOW .. "Vendor|r", flip = YELLOW .. "Flip|r", stock = WHITE .. "Stock|r",
    swait = WHITE .. "Stock, wait|r"
}
local KIND_NAME = { craft = "Craft and sell", wait = "Craft and wait", learn = "Learn", level = "Level for", vendor = "Vendor",
    flip = "Flip", stock = "Stock", swait = "Stock, wait" }

local function PickKind(p)
    return FM.PickKind and FM.PickKind(p) or p.kind
end

local RANK_TIP = "#: the pick's place in the plan, by your Picks formula (the dropdown on the Picks tab): its expected profit against the gold it needs (a pick needing less than a quarter of one pick's share counts as needing that quarter) and, with Optimized profit and Maximize PPH, against its time."
local INVEST_TIP = "Invest: the gold the pick needs now: what you buy on the AH and at vendors, plus a recipe or tool it still needs. What another pick of the plan makes for it is not bought, so it is not in it. The deposit of its listing comes on top (its tooltip)."
local EXPECTED_TIP = FM.GuideWordTip("expected", "A Craft and wait or Stock, wait pick lists later, once the price is back.")
local AMOUNT_TIP = "Amount: what the pick makes (a craft's \"make N\"), buys (a flip, a vendor resell), lists (Stock) or learns (1 recipe). Once you act on a pick (add it to the sniper, search or buy what it needs, craft it) it is accepted: its plan freezes and this shows your progress, \"3/10\"; at 10/10 the row turns green and takes no gold of the plan. Click the number, type yours and press Enter: the pick takes it by the plan's rules (its steps, Invest and Expected follow) and keeps its place; the next new plan shares what is left of the budget around it. It may be more than the room on the AH, the pick's share of the gold or what earns your minimum profit (the icon after Expected says so). Set on a pick out of scope, it stays there and changes nothing. Reset amount (Reset total amount) in the row menu brings the plan's own number back; with Keep edits on, new plans keep your numbers."
local CONF_TIP = FM.GuideWordTip("conf", "The row tooltip says what lowered it.")

-- A pick's icon and name in its quality color; the favorite mark as everywhere
local function PickName(p)
    local text = IconText(p.key) .. QualityColor(p.key) .. Name(p.key) .. "|r"
    if FM.IsFavorite(p.key) then text = text .. " |A:auctionhouse-icon-favorite:13:13|a" end
    if FM.WatchMark then text = text .. FM.WatchMark(p.key) end -- a price watch (FRV-145)
    return text
end

-- Expected: the better listing of the two (pick.expected) with its length grey behind it; with the red cross of a loss
-- as of now (FRV-188, the status column) what it reads at the price now, its minus red. The units it keeps for other picks
-- of the plan count at what those save (FRV-722, trade/PickLinks.lua), as its Invest is less by the units it takes from them
local function PickInvest(p) return FM.PickInvest and FM.PickInvest(p) or p.invest end
local function PickExpected(p) return FM.PickExpected and FM.PickExpected(p) or p.expected end
local function ExpectedCell(p)
    if type(p.expected) ~= "number" then return GREY .. "-|r" end
    local kind, now = FM.TablePickStatus(p)
    return P1g(kind == "loss" and now or PickExpected(p)) .. GREY .. string_format(" %dh", p.listHours or 8) .. "|r"
end

-- A pick's item in the pass shown (FRV-67): a locked plan keeps its pick objects through later passes, but On AH, C/8h
-- and C/24h are the latest snapshot's as on Craft and Flip. Any row of the item has the same numbers (its
-- listings and circulation); an item no tab holds now keeps the numbers the pick was made with (trade/picks/)
local marketTrade, marketRows
local function MarketRow(p)
    local trade = FM.trade
    if trade ~= marketTrade then
        marketTrade, marketRows = trade, {}
        for _, list in ipairs({ trade and trade.crafts, trade and trade.learn, trade and trade.vendor, trade and trade.flips }) do
            for _, row in ipairs(list or {}) do
                if marketRows[row.key] == nil and row.qty ~= nil then marketRows[row.key] = row end
            end
        end
    end
    return marketRows[p.key] or p
end

-- A pick's status as of now (FRV-188, the column after Expected): FM.PickStatus (trade/picks/Progress.lua) with the price of its
-- item in the pass shown when that pass is newer than the plan (the plan kept over a /reload,
-- FRV-633; a frozen plan, FRV-404, after a scan newer than the one it was frozen with)
function FM.TablePickStatus(p)
    local trade = FM.trade
    if not (FM.PickStatus and type(p) == "table") then return nil end
    local planT = p.frozen and p.frozenT or (trade and trade.pickT)
    local newer = trade and trade.t and planT and trade.t ~= planT
    local row = newer and MarketRow(p) or nil
    -- (in a risen market the price for the pick's units, FRV-784)
    return FM.PickStatus(p, row and row ~= p and FM.CountAt(row, p.listUnits) or nil, trade and trade.pickProfit)
end

-- 11 columns in 932 px (FRV-67, FRV-154, FRV-188): the steps line under a pick spans the whole row, so the Pick column gave up
-- its width to On AH, C/8h and C/24h, the numbers of the pick's item (MarketRow); Conf. last (FRV-100); Type for
-- "Craft and sell" and "Craft and wait" (FRV-103); Character right of it (FRV-622: 96 px, half of them from Pick, the
-- rest from the others); Amount between it and Invest (FRV-154). Its `edit`: a click on the number of a pick
-- whose amount can be set (pick.amountEdit: a craft, a vendor resell, a flip) opens an input in its place (FRV-626)
local PICK_COLUMNS = {
    { title = "#", tip = RANK_TIP, width = 34, asc = true, text = function(p) return GREY .. (p.rank or "?") .. "|r" end,
        sort = function(p) return p.rank end },
    { title = "Pick", width = 194, align = "LEFT", text = PickName, sort = function(p) return Name(p.key) end },
    { title = "Type", width = 96, align = "LEFT", text = function(p) return KIND_LABEL[PickKind(p)] or p.kind end,
        sort = function(p) return KIND_NAME[PickKind(p)] or p.kind end },
    CharColumn("picks", 96),
    { title = "Amount", tip = AMOUNT_TIP, width = 70, edit = true, text = function(p) return FM.AmountCell(p) end,
        sort = function(p) return p.amount end },
    { title = "Invest", tip = INVEST_TIP, width = 90, text = function(p) return Money(PickInvest(p)) end, sort = PickInvest },
    { title = "Expected", tip = EXPECTED_TIP, width = 116, text = ExpectedCell, sort = PickExpected },
    -- the pick's status (FRV-188): no header label, an icon (b.status, placed by LayoutColumns) right of Expected's
    -- numbers, which stay where they are; its 18 px came from On AH, C/8h and C/24h
    { title = "", tipTitle = "Status", status = true, width = 18, text = function() return "" end,
        tip = "A warning sign: the pick earns less than your minimum profit (the Profit of the budget row: the % per item, the amount per pick), or a recipe to learn you set was in profit on less than 80% of the last week. A red cross: the pick loses money as of now (its Expected under 0). Empty: it earns what it should. A number you set in Amount can do either, and so can a frozen plan, or one kept over a /reload with Auto-refresh off, once a scan moved the price. Hover the icon for its words.",
        sort = function(p)
            local kind = FM.TablePickStatus(p)
            return kind == "loss" and 2 or (kind == "warn" and 1 or 0)
        end },
    { title = "On AH", tip = PICK_ON_AH_TIP, width = 66, text = function(p) return OnAH(MarketRow(p)) end,
        sort = function(p) return MarketRow(p).qty end },
    { title = "C/8h", tip = C8_TIP, width = 50, text = function(p)
        local r = MarketRow(p)
        return Sold(r.sold12, r.soldWide, 8)
    end, sort = function(p) return MarketRow(p).sold12 end },
    { title = "C/24h", tip = C24_TIP, width = 50, text = function(p)
        local r = MarketRow(p)
        return Sold(r.sold12, r.soldWide, 24)
    end, sort = function(p) return MarketRow(p).sold12 end },
    { title = "Conf.", tip = CONF_TIP, width = 52, text = function(p)
        return type(p.conf) == "number" and string_format("%d%%", math_floor(p.conf * 100 + 0.5)) or (GREY .. "-|r")
    end, sort = function(p) return p.conf end }
}

-- Favorites: one row per item, its best use among the tabs (highest PPG), the market numbers of that row
-- (Vendor went into Flip in 1.89, FRV-327: a vendor resell is a Flip row, "Vendor flip")
local USE_LABEL = { latest = GREEN .. "Craft|r", flips = YELLOW .. "Flip|r", learn = BLUE .. "Learn|r" }
local USE_SHORT = { latest = "Craft", flips = "Flip", learn = "Learn" }

local FAV_COLUMNS = {
    { title = "Item", width = 262, align = "LEFT", text = NameCell, sort = function(r) return Name(r.key) end },
    { title = "Best use", width = 90, text = function(r) return r.use and USE_LABEL[r.use] or (GREY .. "-|r") end,
        sort = function(r) return r.use or "" end },
    { title = "PPG", tip = PPG_TIP, width = 100, text = function(r) return P1g(r.p1g) end, sort = function(r) return r.p1g end, default = true },
    { title = "List at", tip = LIST_TIP, width = 100, text = function(r) return Money(r.sell) end, sort = function(r) return r.sell end },
    { title = "On AH", tip = ON_AH_TIP, width = 90, text = OnAH, sort = function(r) return r.qty end },
    { title = "C/8h", tip = C8_TIP, width = 62, text = function(r) return Sold(r.sold12, r.soldWide, 8) end, sort = function(r) return r.sold12 end },
    { title = "C/24h", tip = C24_TIP, width = 62, text = function(r) return Sold(r.sold12, r.soldWide, 24) end, sort = function(r) return r.sold12 end },
    { title = "In tabs", width = 140, align = "LEFT", text = function(r)
        local names = {}
        for _, id in ipairs(r.tabs or {}) do names[#names + 1] = USE_SHORT[id] end
        return GREY .. (#names > 0 and table.concat(names, ", ") or "none right now") .. "|r"
    end, sort = function(r) return #(r.tabs or {}) end }
}

-- Learn: every recipe you can still learn; skill red when it is above your skill now, a grey "*" after an estimate
-- (FRV-359: no pattern or trainer tells it yet; the "*" every estimate has, no "~" in game texts: the game's font draws
-- it badly)
local function SkillCell(r)
    if not r.minSkill then return GREY .. "?|r" end
    return (((r.skillNow or 0) >= r.minSkill) and WHITE or RED) .. r.minSkill .. "|r" .. (r.minSkillEst and (GREY .. "*|r") or "")
end

-- Where a way to learn is as Learn says it: with other players' counts a dropped pattern's likeliest mob first (FRV-799)
local function WhereText(route) return FM.RouteWhere and FM.RouteWhere(route) or route.where end

-- Where to get it: a place without its coordinates (the tooltip has them), a pattern on the AH (its price is Cost), or
-- what drops the pattern (FRV-535: "drops from Gilnid (The Deadmines)", with its chance where it is known: "drops from
-- Gilnid (The Deadmines, 1 in 25 kills)")
local function WhereCell(r)
    local route = r.route
    if not route then return GREY .. "-|r" end
    -- the standing this way asks for while you lack it, in red (FRV-325): "needs Honored with Timbermaw Hold (you are
    -- Friendly)"; in orange with the turn-ins still to buy when a route buys it (FRV-510): "needs Honored with Timbermaw
    -- Hold: 205 x Blackmaw Pouch"
    local locked = FM.RouteRepLocked and r.craft and FM.RouteRepLocked(r.craft, route)
    local lockText = locked and (GREY .. ", |r" .. RED .. "needs " .. FM.RepNeedText(locked) .. "|r") or ""
    if locked and r.repRoute and FM.RepRouteNeedText then
        lockText = GREY .. ", |r" .. ORANGE .. "needs " .. FM.RepRouteNeedText(r.repRoute) .. "|r"
    end
    if route.kind == "ah" then return GREY .. "Pattern on the AH|r" .. lockText end
    -- a vendor QuestieDB names that you have not opened yet (FRV-199), a trainer's recipe of a trainer you have not
    -- opened yet (FRV-534: "a Blacksmithing trainer, not opened yet"): its price comes with your visit
    local unseen = route.unvisited and (route.kind == "trainer" and ", not opened yet" or ", not visited yet") or ""
    return GREY .. NoCoords(WhereText(route)) .. unseen .. "|r" .. lockText
end
FM.TableWhereCell = WhereCell -- for the tests

-- Crafts until the recipe has paid for itself at the profit per craft of its week, without one now (FM.LearnProfit,
-- FRV-749; from the last seen price of a pattern not on the AH now; with a reputation route, the route too: FRV-510)
local function Payback(r)
    local cost, profit = LearnCost(r, true), (FM.LearnProfit(r))
    if not cost or type(profit) ~= "number" or profit <= 0 then return nil end
    return cost / profit
end

-- Learn's PPG and PPH, of the same profit
local function LearnPPG(r)
    local _, p1g = FM.LearnProfit(r)
    return p1g
end
local function LearnPPH(r)
    return ProfitPerHour(r, (FM.LearnProfit(r)))
end

-- "(8 d)" after the crafts (FRV-510): the days n crafts take to sell (FM.PaybackDays), rounded up, "(99+ d)" above 99;
-- "" when the buyers of the made item are not known
local function DaysText(n, r)
    local days = FM.PaybackDays and FM.PaybackDays(n, r)
    if not days then return "" end
    days = math.ceil(days - 1e-9)
    return days > 99 and " (99+ d)" or string_format(" (%d d)", math_max(1, days))
end

local function PaybackCell(r)
    local cost, seen = LearnCost(r, true)
    if not cost then return GREY .. "?|r" end
    if cost <= 0 then return GREY .. "-|r" end -- nothing to pay back
    if type((FM.LearnProfit(r))) ~= "number" then return GREY .. "?|r" end
    local payback = Payback(r)
    if not payback then return GREY .. "never|r" end -- no profit per craft
    local n = math_max(1, math.ceil(payback - 1e-9))
    return (seen and GREY or "") .. string_format("%s craft%s", FM.FormatCount(n), n == 1 and "" or "s")
        .. (seen and "|r" or "") .. GREY .. DaysText(n, r) .. "|r"
end
FM.TablePaybackCell = PaybackCell -- for the tests

-- PPH before PPG and no PPG 7d (FRV-361, 1.99.6: the usual-price PPG stays in the row tooltip); the default sort by PPH
-- (Tabs.lua). Profession and Character last: shown only while the dropdown says "All professions" (ShownCount;
-- Character also only while more than one of your characters has professions, FRV-12), so the other columns and a
-- saved sort keep their places; Where to get takes their width then (fill). Pays back is as wide as its longest text
-- with the days, "1,234 crafts (99+ d)" (FRV-510: 32 px more, from Where to get), Cost as wide as "30 Merchant's Favor"
-- (FRV-533: 28 px more, from Recipe)
local LEARN_PPH_TIP = "PPH: profit per hour of crafting, once you know the recipe: the profit of one craft on average over the last 7 days (the last 3 count double; with fewer than 3 days of prices: at the prices now), times the crafts that fit in an hour (each takes its cast time + 0.5s, plus the time to craft the materials it makes itself). \"?\": not known yet (no price or no craft time); such rows always sort last."
local LEARN_COLUMNS = {
    { title = "Recipe", width = 186, align = "LEFT", text = LearnNameCell, sort = function(r) return Name(r.key) end },
    CharColumn("learn", 108),
    { title = "Skill", tip = "Skill: the lowest skill any trainer, vendor or pattern asks for (white: you have it, red: not yet; a grey \"*\": estimated, the pattern's skill is not known yet).", width = 50,
        text = SkillCell, sort = function(r) return r.minSkill end, asc = true },
    { title = "Cost", tip = "Cost: what learning the recipe costs, the cheapest trainer, vendor or pattern on the AH. Grey: a pattern not on the AH now, its last seen price. A recipe behind a reputation whose standing you can buy with turn-ins from the AH (Where to get in orange): the turn-ins and the recipe together. A vendor paid in items: their price on the AH, or the items themselves when they have none (30 Merchant's Favor). \"?\": not known yet, or a pattern that only drops.",
        width = 114, text = LearnCostCell, sort = function(r) return (LearnCost(r, true)) end, asc = true },
    { title = "Pays back", tip = "Pays back: crafts until the recipe (and the turn-ins of a reputation it needs) has paid for itself, at its profit per craft over the last 7 days, or at the prices now with fewer than 3 days of prices (\"never\" without a profit; grey: from a last seen price), and the days its sales take at the pace you sold your crafted gear in the last 14 days (while that is not known: if always listed, about 3 of every 8 units the market buys; 99+ d above 99 days; no days when the buyers are not known).",
        width = 116, text = PaybackCell, sort = Payback, asc = true },
    { title = "PPH", tip = LEARN_PPH_TIP, width = 94, text = function(r) return PPHCell(r, LearnPPH(r)) end, sort = LearnPPH },
    { title = "PPG", tip = PPG_TIP .. " Over the last 7 days, or at the prices now with fewer than 3 days of prices; the tooltip has both.", width = 94,
        text = function(r) return P1g(LearnPPG(r)) end, sort = LearnPPG },
    { title = "Where to get", width = 70, align = "LEFT", text = WhereCell, fill = true,
        sort = function(r) return r.route and (WhereText(r.route) or r.route.kind) or "" end },
    { title = "Profession", width = 100, align = "LEFT", hideWithProf = true,
        text = function(r) return r.craft.profName or r.craft.prof or "?" end,
        sort = function(r) return r.craft.profName or r.craft.prof or "" end }
}

-- Handed on to the files after this one
T.LevelFor, T.OnAH, T.Age, T.CRAFT_COLUMNS, T.FLIP_COLUMNS = LevelFor, OnAH, Age, CRAFT_COLUMNS, FLIP_COLUMNS
T.FarmLevel, T.FARM_COLUMNS, T.KIND_LABEL, T.PickKind = FarmLevel, FARM_COLUMNS, KIND_LABEL, PickKind
T.PerNode = PerNode
T.PICK_COLUMNS, T.USE_SHORT, T.FAV_COLUMNS, T.LEARN_COLUMNS = PICK_COLUMNS, USE_SHORT, FAV_COLUMNS, LEARN_COLUMNS

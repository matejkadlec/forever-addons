local _, FM = ...

-- The picks that sell a craft, units you hold or a vendor's goods (EvaluateCraft, StockPick, EvaluateVendor) and the
-- lines of their reasons
local PP = FM.PicksPlan

local type = type
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_sort = table.sort

local AH_CUT, LISTING_HOURS = PP.AH_CUT, PP.LISTING_HOURS
local CHEAP_MATERIALS, MISS_PRICE, UPSIDE = PP.CHEAP_MATERIALS, PP.MISS_PRICE, PP.UPSIDE
local VENDOR_LISTED_SHARE, LEARN_DAYS, EMPTY, M = PP.VENDOR_LISTED_SHARE, PP.LEARN_DAYS, PP.EMPTY, PP.M
local Signed, Name, Count, GREY, ORANGE, WHITE = PP.Signed, PP.Name, PP.Count, PP.GREY, PP.ORANGE, PP.WHITE
local Earns, UnderProfit, Room, Deposit8 = PP.Earns, PP.UnderProfit, PP.Room, PP.Deposit8
local ListingExpected, Demand, Units, Batch = PP.ListingExpected, PP.Demand, PP.Units, PP.Batch
local BatchShort, RoomLines, BuyersPerDay, OwnedOf = PP.BatchShort, PP.RoomLines, PP.BuyersPerDay, PP.OwnedOf
local HeldOf, StockWhere, UseStep = PP.HeldOf, PP.StockWhere, PP.UseStep
local NewTrial, PlanCraft, KeyOfName, Tools = PP.NewTrial, PP.PlanCraft, PP.KeyOfName, PP.Tools
local ShortWhere, MaterialPlan, MainPurchase, AHBuys = PP.ShortWhere, PP.MaterialPlan, PP.MainPurchase, PP.AHBuys
local BuyStep, LearnStep, NoGold, CostUsual, WaitInfo = PP.BuyStep, PP.LearnStep, PP.NoGold, PP.CostUsual, PP.WaitInfo
local Pct, WaitStep, WaitLater, WaitLines = PP.Pct, PP.WaitStep, PP.WaitLater, PP.WaitLines

---------------------------------------------------------------- picks

-- The reasons of a pick that does not bring the least a pick must or whose Expected is not above 0
-- (FRV-1143: with what a pick needs; until 1.232 "expected profit too small (1s 12c for one 8h listing at 60% confidence)"):
-- "one 8h listing would bring about 1g 03s (1 craft, 60% Confidence), a pick needs 1g 62s". brings: its Expected; of: what
-- is listed; less: what else counts against it
local function TooSmall(brings, L, conf, of, less)
    PP.P.underMin = true -- (out of scope a pick needs less, FRV-1141: FM.PicksOutLook)
    if L.rec then
        return string_format("it would bring %s in the end (%s, %d%%: %s)%s, a pick needs %s", brings >= 1 and "about " .. M(brings)
            or "next to nothing", of, Pct(conf), FM.RecordText(L.rec), less or "", M(PP.P.minScore))
    end
    return string_format("one %dh listing would bring %s (%s, %d%% Confidence)%s, a pick needs %s", L.hours,
        brings >= 1 and "about " .. M(brings) or "next to nothing", of, Pct(conf), less or "", M(PP.P.minScore))
end

-- What a wait of some hours makes of a listing's worth (brings), for TooSmall
local function LessForWait(hours, brings)
    return string_format(", counted as %s for the wait of about %dh", M(math_max(0, brings)), math_ceil(hours))
end

-- TooSmall of a craft. p: runs, held (the units you hold in it), expected, brings (what counts of it), learnCost, wait
local function CraftTooSmall(c, L, conf, p)
    local less = c.kind == "learn" and p.learnCost > 0 and string_format(" less %s, a third of the recipe's price", M(p.learnCost / LEARN_DAYS)) or ""
    if p.wait then less = string_format(" once it sells at %s again", M(p.wait.T)) .. less .. LessForWait(p.wait.hours, p.brings) end
    return TooSmall(p.expected, L, conf, Count(p.runs) .. (p.runs == 1 and " craft" or " crafts")
        .. (p.held > 0 and string_format(" and the %s you hold", Count(p.held)) or ""), less)
end

-- Why a listing is no pick at all (FRV-1022): its Confidence is under 15% ("no fair chance to sell: 5% at 49g 89s 97c",
-- rounded down: never 15% itself), or the item's mark alone leaves it no price (FRV-1358: "others answer your price within
-- minutes, seen 13h ago"). nil: it has a fair one, or your record tells how its units end (FRV-1359)
local function NoFairChance(L, conf)
    if L.rec then return nil end
    if L.why == "mark" then return FM.AnsweredSeen(L.line.i.mark) end
    if L.why ~= "fair" and conf >= FM.CONFIDENCE_PRICE.LEAST then return nil end
    return string_format("no fair chance to sell: %d%% at %s", math_floor(conf * 100), M(L.price))
end

-- L = its listing, each = what a unit of it is expected to bring, for an item with a record (FRV-1359)
local function DepositsEat(L, each)
    if L.rec then
        return string_format("expected to lose %s each: %s%s", M(-each), FM.RecordText(L.rec), L.sale < L.price
            and string_format(", at %d%% of the usual price", Pct(L.rec.price)) or "")
    end
    local q = L.q
    return string_format("the deposits of what does not sell eat the profit: its Confidence is %d%%", Pct(q))
end

-- The Confidence section of a pick's tooltip (FRV-1022): the chance, the price and the length it stands for ("75% at 1g 10s 95c
-- for 8h"), a wait's with the chance that its price comes back; under 50%, or while others answer it within minutes, what
-- lowers its listing the most (FM.ConfidenceWhy); of a 2h listing why it is one. L = its listing (FM.PickLength), conf = its Confidence, w = its wait
-- (dip, of: FM.SetPickDepth writes a Dip pick's line again)
local function WaitConfidence(conf, back, of)
    return string_format("%d%%: %d%% that the price comes back, then %s", Pct(conf), Pct(back), of)
end
-- An item with a record (FRV-1359): what became of your units first, then the one listing, then what each is expected to bring
local function ConfidenceLines(list, L, conf, w, each)
    list[#list + 1] = { "h", "Confidence", "conf" }
    local of, one, brings = string_format("%d%% at %s for %dh", Pct(L.q), M(L.price), L.hours), nil, nil
    if L.rec then of, one, brings = FM.RecordLines(L, each, M) end
    list[#list + 1] = { "n", w and WaitConfidence(conf, w.P48, of) or of, WHITE, dip = w and "conf" or nil, of = w and of or nil }
    if one then list[#list + 1] = { "n", one, WHITE } end
    local reason = FM.ConfidenceWhy(L.line, L.one or L.q)
    if reason then list[#list + 1] = { "n", reason:gsub("^%l", string.upper), GREY } end
    if L.hours == 2 then
        local function Money(x) return x < 0.95 and "under 1c" or M(x) end
        list[#list + 1] = { "n", string_format("For 2h an unsold unit loses %s in place of %s; 8h would be %d%%", Money(L.dep),
            Money(L.dep8), Pct((FM.ConfidenceOf(L.line.i, LISTING_HOURS)))), GREY }
    end
    if brings then list[#list + 1] = { "n", brings, WHITE } end
end

-- Behind a reason that names the profit of a unit, when your record has them sell under the list price (FRV-1359)
local function SoldAt(L)
    return L.rec and L.sale < L.price and string_format(" (yours sold at %d%% of the usual price)", Pct(L.rec.price)) or ""
end

-- What a wait's n units would bring listed now, and at which price (its tooltip's "Listing now")
local function ListNow(row, b, n, cost)
    local L = FM.PickLength(row, n, b.listed, cost, EMPTY)
    if L.why then L = FM.PickLength(row, n, b.listed, cost, { at = row.listAt or row.sell }) end
    return (ListingExpected(n, L.price * (1 - AH_CUT) - cost, L.dep, L.q)), L.price
end

-- What the n units of a pick's item you hold cost you (FRV-134), the basis of the item tooltip (FM.PaidBasis in
-- trade/Cost.lua: your pool of the item): the units that cost gold at what they cost, `now` (what one more unit costs
-- the pick now) for the rest, looted ones included (FRV-395: they cost no gold, and today's price is what they could
-- bring). A pick that lists another character's units (P.holder) reads that character's pool (FRV-892). char: the other
-- character whose recipe it is (nil: yours): while everyone's stock counts its units are counted by whose they are, that
-- character's first, then yours. Returns the cost per unit and the units that cost gold
local function HeldUnit(key, n, now, char)
    if n <= 0 or not FM.PaidBasis then return now, 0 end
    local id = FM.PicksStockKey(key) .. ":" .. n .. (char and "@" .. char or "")
    local basis = PP.P.paid[id]
    if not basis then
        basis = { 0, 0 }
        local left = n
        local function Add(units, who)
            units = math_min(left, math_max(0, units))
            if units <= 0 then return end
            left = left - units
            local known, total = FM.PaidBasis(key, units, who)
            basis[1] = basis[1] + math_max(0, math_min(tonumber(known) or 0, units))
            basis[2] = basis[2] + (tonumber(total) or 0)
        end
        if char and not PP.P.holder then
            local o = OwnedOf(key)
            for _, c in ipairs(o[9]) do if c.char == char then Add(c.free or 0, char) end end
            Add(o[2] - o[8])
            for _, c in ipairs(o[9]) do if c.char ~= char then Add(c.free or 0, c.char) end end
        else
            Add(n, PP.P.holder)
        end
        PP.P.paid[id] = basis
    end
    local known, total = basis[1], basis[2]
    if known <= 0 then return now, 0 end
    return (total + (n - known) * now) / n, known
end

-- How that cost is known: "you paid", "you paid for 3, one more now for 2", "one more now"
local function HeldBasisText(n, known)
    if known >= n then return "you paid" end
    if known <= 0 then return "one more now" end
    return string_format("you paid for %s, one more now for %s", Count(known), Count(n - known))
end

-- The tooltip line of your held units next to new ones when what you paid for them is known (FRV-134): "Your 2
-- held: +32s 37c per item against 2g 40s 17c you paid"; mHeld = what one of them earns when it sells
local function HeldLine(list, held, known, heldUnit, mHeld)
    if held <= 0 or known <= 0 then return end
    list[#list + 1] = { "l", string_format("Your %s held", Count(held)), Signed(mHeld) .. GREY .. string_format("  per item "
        .. "against %s: %s|r", M(heldUnit), HeldBasisText(held, known)) }
end

-- The item tooltip's "Sell at least" (FRV-134, FRV-396): the bare floor, what one unit must bring so that after the
-- AH's cut you have what it cost (the average of your units that cost gold; looted ones cost nothing), or what a
-- vendor pays (or disenchanting gives, FRV-550) when that is more; no deposit (Picks' own Expected keeps the deposits). A pick that lists units you hold
-- under it says why, whenever some of them cost gold. The tooltip's own number (FM.CostInfo, all your units, cached
-- per pass in P.least); without it (no trade/Cost.lua, or a pick of another character's recipe, char, that can list units
-- of another character, FRV-892) the held units' own, when all of them cost gold
local function SellAtLeastNote(list, key, n, heldUnit, known, listAt, char)
    if n <= 0 or known <= 0 or not listAt then return end
    local info = PP.P.least[key]
    local theirs = PP.P.holder or char and OwnedOf(key)[8] > 0
    if theirs then
        info = false
    elseif info == nil then
        info = FM.CostInfo and FM.CostInfo(key) or false
        PP.P.least[key] = info
    end
    local least, count, gold, kind
    if info and info.owned and type(info.floor) == "number" then
        least, count, gold, kind = info.floor, info.n, math_floor((info.goldN or 0) + 0.5), info.floorKind
    elseif known >= n then
        least, count, gold = heldUnit / (1 - AH_CUT), n, n
    end
    if not least or listAt >= least then return end
    local what = kind == "vendor" and "what a vendor pays" or kind == "disenchant" and "disenchanting gives ~" .. M(info.disenchant) or gold >= count and "what they cost you"
        or string_format("what the %s of them that cost gold cost you", Count(gold))
    local earn = listAt * (1 - AH_CUT) - heldUnit
    list[#list + 1] = { "n", string_format("List at %s is under %s, the Sell at least of your %s%s "
        .. "(%s, after the cut): %s", M(listAt), M(math_ceil(least - 0.001)), Count(count), theirs and "" or " on the item tooltip", what,
        earn >= 0 and string_format("each one that sells still earns %s, Expected counts the deposits of those that do not.", M(earn))
            or string_format("each one sells at a loss of %s; the pick is chosen for its new units, Expected counts that loss.", M(-earn))),
        ORANGE }
end

-- The Profit's % of a craft of an item holds for what a new unit of its listing is expected to bring (FRV-957), not only for
-- its margin: Confidence x margin less (1 - Confidence) x deposit, the units that do not sell counted. Under it the pick makes
-- fewer crafts, for fewer units sell more surely; each size has its own cost, price, length and Confidence (FM.PickListing). It is
-- looked for by halves (about 7 listings for 100 crafts, not 100), one craft first. Where one of the % and the amount is
-- enough, a pick whose amount holds is not asked. L, items: the whole pick's listing; held, gone, new: as EvaluateCraft's.
-- Returns nil when it holds; else fewer = { runs, units (listed, yours too), whole (of the whole batch), needs, brings (a unit), pct },
-- the most crafts it holds for, or false and why not even one craft does
-- was: the fewer of a pick judged again
local function FewerCrafts(c, b, plan, L, items, held, gone, waiting, new, was)
    local rule, row = PP.P.profit, c.row
    if not rule.pct or b.commodity then return nil end
    local either = rule.amount and rule.logic ~= "both"
    local sure, char = row.craft.makes or 1, FM.CraftOtherChar(row.craft)
    local extra = FM.CraftYield(row.craft) - sure -- what a craft makes more on average (FRV-477)
    local function Judge(runs, of)
        local made = runs * sure + math_max(0, math_floor(runs * extra + 1e-9))
        local n, cost = made + held, plan.at[runs] / made
        local heldGain = held * (cost - HeldUnit(row.key, held, cost, char))
        of = of or FM.PickListing(c, row, b, n, cost - heldGain / n, new and cost, waiting and waiting.T)
        local unit, conf = (of.sale or of.price) * (1 - AH_CUT) - cost, of.q
        if waiting then
            unit = waiting.P48 * unit + (1 - waiting.P48) * (waiting.p * waiting.miss * (1 - AH_CUT) - cost)
            conf = waiting.P48 * of.q
        end
        local brings, needs = FM.ListingBrings(of, 1, unit), rule.pct / 100 * cost
        local none = NoFairChance(of, conf) or (brings <= 0 or of.why) and DepositsEat(of, brings)
        local amount = either and unit * (n + gone) + heldGain >= rule.amount - 1e-6
        return not none and brings >= needs - 1e-6, brings, needs, none, amount, n
    end
    local holds, _, _, _, amount = Judge(plan.runs, L)
    if holds or amount then return nil end
    local fewer, low, high = nil, 0, plan.runs
    while high - low > 1 do
        local runs = low == 0 and 1 or math_floor((low + high) / 2)
        local ok, unit, needs, _, _, n = Judge(runs)
        if ok then
            low, fewer = runs, { runs = runs, units = n, whole = was and was.whole or items, needs = needs, brings = unit, pct = rule.pct }
        else
            high = runs
        end
    end
    if fewer then return fewer end
    local _, unit, needs, none = Judge(1, plan.runs == 1 and L or nil)
    return false, none or string_format("earns under your minimum profit per item once the unsold units and their deposits count: "
        .. "%s a unit expected, %d%% = %s%s", M(unit), rule.pct, M(needs), either and string_format(", and under %s per pick%s",
        M(rule.amount), FM.PickShareNote(plan.stop == "gold")) or "")
end

-- Why a pick with new units and units you hold is none when its Expected is not above 0 (FRV-134): the held units at
-- what you paid when without them (heldPart: what they add to Expected) it would be above 0, else the deposits (L = its
-- listing, of n units)
local function NoExpected(L, n, expected, heldPart, held, known, heldUnit)
    if held > 0 and known > 0 and expected - heldPart > 0 then
        return string_format("your %s held cost %s each (%s): listed with the new ones they lose more than the new ones earn",
            Count(held), M(heldUnit), HeldBasisText(held, known))
    end
    return DepositsEat(L, expected / n)
end

-- What you hold covers the pick (1.29, FRV-89): nothing to make or buy, list n of what you hold (heldAll; "Stock",
-- its Type). Its margin is the sale against what the units cost you (FRV-134, HeldUnit: what you paid where the logs
-- tell, else unitCost, what one more unit would cost the pick now). w
-- (WaitInfo, waiting pays, FRV-103): "Stock, wait", listed at the target price once the price is back; its gold is
-- tied up longer, the score counts 8 / (8 + the hours), its Confidence is the chance that the price comes back x the one of
-- the listing then (FRV-1022). The units of a Dip (w.dip: bought for a Dip pick, held of a
-- Dip or of a Buy-out the gold cannot pay for) count their listing as the Dip's own Expected does (FRV-344)
-- gone: units its plan crafted that are no longer here (listed or sold): they count in the pick's profit (FRV-635)
-- Units of a craft a plan made from held materials alone (P.soldBack, FRV-792) cost what those brought sold back, as in
-- the pick that made them: neither what you paid for the materials nor what one more would cost now
-- Its listing runs 2 or 8 hours (FRV-830, FM.PickListing), a Dip's units 8, as FM.FlipOutcome counts them
local function StockPick(c, row, n, heldAll, d, room, b, unitCost, w, gone)
    local commodity = d.commodity
    local maker = FM.CraftOtherChar(row.craft) -- another character's recipe (FRV-892)
    local paidUnit, known = HeldUnit(row.key, n, unitCost, maker)
    local sold = c.stockOnly and PP.P.soldBack[row.key] or nil
    if sold then
        paidUnit, known, gone = sold.cost, 0, math_max(0, sold.units - n)
    end
    -- its listing: the price, the length and the Confidence (FRV-1022); a wait's at its target
    local L
    if w and w.dip then
        L = FM.PickLength(row, n, b.listed, paidUnit, { hours = LISTING_HOURS, at = w.T, later = true })
    else
        L = FM.PickListing(c, row, b, n, paidUnit, nil, w and w.T)
        L = FM.RecordListing(L, row, n, b.listed, paidUnit, PP.Record(row.key), { hours = c.hours, at = w and w.T }) -- (whatever brought them)
    end
    local q = L.q
    local conf = w and w.P48 * q or q
    local none = NoFairChance(L, conf)
    if none then return nil, none end
    local listAt, sale = L.price, L.sale or L.price
    local m = sale * (1 - AH_CUT) - paidUnit
    local expected
    if w and w.dip then
        -- FM.FlipOutcome's Dip (FRV-341): with P48 each unit of its one listing brings what such listings brought once the
        -- price was back (FLIP.BACK: a share of the target after the cut, less some deposits), else 85% of the price now
        -- less its deposit; less what the units cost
        -- the units over its first batch (w.batch; nil: all are one) as a clean Dip's second (FRV-853)
        expected = FM.FlipOutcome({ kind = "dip", sell = w.T, rp = w.p, wait = { p48 = w.P48, hours = w.hours },
            shallow = w.shallow, batch = w.batch, batches = w.batches }, commodity, b.dep8, n, n * paidUnit)
    elseif w then
        -- the price is back at T (P48), or it is not and the units sell at 85% of the price now (a wait alone, FRV-748:
        -- at the price now, as the pick that made them counted)
        expected = FM.ListingBrings(L, n, (w.P48 * sale + (1 - w.P48) * w.p * (w.miss or MISS_PRICE)) * (1 - AH_CUT) - paidUnit)
    else
        expected = FM.ListingBrings(L, n, m)
    end
    local units = n + (gone or 0)
    if not Earns(m, paidUnit, units) then
        return nil, UnderProfit(m, paidUnit, units) .. (known > 0 and string_format(" (your %s cost %s each: %s)", Count(n),
            M(paidUnit), HeldBasisText(n, known)) or "") .. SoldAt(L)
    end
    if expected <= 0 or L.why then
        -- a Dip's units: no listing that does not sell is to blame (FRV-344)
        if w and w.dip then
            return nil, string_format("no expected profit: what a Dip's listing at %s brings does not pay for the %s (%s each)",
                M(w.T), Count(n), M(paidUnit))
        end
        return nil, DepositsEat(L, expected / n)
    end
    -- what counts of it: its Expected, less for the hours of a wait; the plan's order counts it x its Confidence (FRV-1022)
    local brings = expected * (w and LISTING_HOURS / (LISTING_HOURS + w.hours) or 1)
    if brings < PP.P.minScore then
        return nil, TooSmall(expected, L, conf, "the " .. Count(n) .. " you hold", w and LessForWait(w.hours, brings))
    end
    -- unitCost and marketAt: what one unit costs and the price of the item now, for its status (FM.PickStatus); listConf: the
    -- Confidence of a wait's listing alone, for the plan log
    local pick = { key = row.key, kind = "stock", wait = w, score = brings * conf, brings = brings, conf = conf, listAt = listAt, invest = 0,
        unitProfit = m, unitCost = paidUnit, profitUnits = units, profitAll = m * units,
        marketAt = FM.CountAt(row, n), listConf = L.one or w and q or nil, slow = FM.RecordSlow(L.rec), listHours = L.hours, depositUnit = L.hours == 2 and L.dep or nil,
        held = n, listUnits = n, batch = n, expected = expected,
        cand = c, trial = NewTrial(), steps = {}, shopping = {} }
    if w then pick.steps[1] = WaitStep(w) end
    local list = {
        { "h", "One listing", "listing" },
        { "l", "You hold", string_format("%s in %s%s", Count(heldAll), (StockWhere(heldAll, row.key, true)),
            n < heldAll and string_format(", list %s", Count(n)) or "") },
        { "n", w and "What you hold is the pick: nothing to make or buy, list it once the price is back."
            or "What you hold covers the pick: nothing to make or buy, list them.", GREY },
    }
    list[#list + 1] = { "l", "Profit per item", M(m) .. GREY .. "  against " .. M(paidUnit) .. (known > 0 and (": "
        .. HeldBasisText(n, known)) or sold and ": what the materials you held brought sold back" or " for one more now") .. "|r" }
    if w then WaitLines(list, row, w, nil, nil, ListNow(row, b, n, paidUnit)) end
    -- a Dip's units by what a Dip's listing brought once the price was back (FRV-344)
    if w and w.dip then
        -- a commodity's shallow Dip by its own pair (FRV-375)
        local back = (commodity and w.shallow and FM.FLIP.BACK.shallow) or FM.FLIP.BACK[commodity and "commodity" or "item"]
        list[#list + 1] = { "l", "Once back", string_format("as a Dip's listing in the backtest: "
            .. "%d%% of %s after the cut, less %s deposits per unit%s", Pct(back.yield), M(w.T), tostring(back.deposits),
            w.batch and n > w.batch and string_format("; the units over one batch (%s) at %d%% of that", Count(w.batch),
                Pct(FM.FLIP.SECOND)) or "") }
    end
    pick.demand = { perDay = d.perDay, estimated = d.source == "estimated" or nil, sold72 = b.own.sold72 }
    if c.kind == "flip" then
        -- units of a flip keep the flip's own layout (its row is the Flip tab's)
        list[#list + 1] = { "h", "Sell", "sell" }
        list[#list + 1] = { "l", "List at", M(listAt) }
        SellAtLeastNote(list, row.key, n, paidUnit, known, listAt, maker)
        if d.perDay then list[#list + 1] = { "l", "Buyers", string_format("%s per day", Count(d.perDay)) } end
        if b.own.sold72 > 0 then list[#list + 1] = { "l", "Your sales", string_format("%s in 3 days", Units(b.own.sold72)) } end
        list[#list + 1] = { "l", "Listed by others", Count(row.qty - (row.own or 0)) }
        if b.listed > 0 then list[#list + 1] = { "l", "Yours listed", Count(b.listed) } end
    else
        -- Sell and Market as on the Craft tab and the Vendor flips (FRV-68, ui/RowTips.lua)
        list[#list + 1] = { "s", "sell" }
        SellAtLeastNote(list, row.key, n, paidUnit, known, listAt, maker)
        list[#list + 1] = { "s", "market" }
    end
    RoomLines(list, row, room, b, "list", n)
    ConfidenceLines(list, L, conf, w, expected / n)
    pick.reasons = list
    return pick
end

-- A craft (learned, or learn = the recipe price goes into the plan, or level = info only). Units of it you hold are
-- the pick's own: it makes only the rest of the batch and lists them all. A learned craft in a dip of its price is
-- "Craft and wait" (kind wait) when its materials cost at most 15% over their usual cost now (CHEAP_MATERIALS), else no
-- pick; units you hold of it are "Stock, wait". A recipe to learn waits by the same rules (FRV-748): its kind stays learn,
-- pick.wait says that it waits
-- In a risen market (row.sellSrc "blend", FRV-784) row.sell is the price for one unit: its batch and crafts are planned at
-- the price for as many as it lists (sell, FM.CountAt), and P.most keeps it to that many units, at least one craft's (the
-- smaller tries of EvaluateKind; P.judged tells it the units this one was judged at)
-- half: judged again with new units only up to so many in all, every unit you hold still listed (FRV-873, FM.PickListing);
-- when that gives no pick the whole batch stays
-- fewer: judged again with at most fewer.runs crafts, the most that hold the Profit's % once what does not sell counts
-- (FRV-957, FewerCrafts)
local function EvaluateCraft(c, half, fewer)
    local row = c.row
    local makes = row.craft.makes or 1 -- for sure: the room and the batch must hold one craft
    -- a Legacy perk's extra results (FRV-412, Master Chef): values per unit at the average; the plan's units (the batch,
    -- your amount, a carried target), its crafts and their materials at the sure yield, the extra units on top of them,
    -- listed and counted in Expected (FRV-477: "make 200 (+20%)")
    local yield, avg = FM.CraftYield(row.craft), FM.CraftYieldAverage(row.craft)
    local d = Demand(row.key)
    -- an amount you set for this pick in the table (FRV-154, FRV-188: P.want, what it still makes of your number): it
    -- makes that many, whatever the room, the batch, its share of the gold, the stock listed and your minimum profit say
    -- (your choice; under your minimum profit or at a loss its status says so, FM.PickStatus); the materials still stop it
    local want = c.kind ~= "level" and not c.stockOnly and PP.P.want[row.key] or nil
    local room, noRoom = Room(row, makes, want)
    if not room then return nil, noRoom end
    local others = row.qty - (row.own or 0)
    local sell, sellNet = row.sell, row.sell * (1 - AH_CUT)
    -- judged from the materials you hold alone (FRV-782, EvaluateKind): they count at what they bring sold back
    local look = PP.P.heldLook
    local tableCost = look and look.cost or row.cost / yield
    local dep = Deposit8(row.key, row.listAt or row.sell)
    -- a recipe is bought for what it earns on most days, not at this hour's price (FRV-750); your own number stays, its
    -- status says so (FM.PickStatus)
    local weekShort = c.kind == "learn" and FM.RecipeWeek and FM.WeekShort(FM.RecipeWeek(row)) or nil
    if weekShort and not want then return nil, weekShort .. ": no recipe to buy" end
    -- waiting: a craft, what you hold of it and a recipe to learn (FRV-748); one to level for never waits. One that earns
    -- too little at the price now (dipOnly) is a pick only as a wait, judged alone; the look at held materials (FRV-782)
    -- and your own number fall back to the wait weighed against listing now
    local waits = c.kind == "craft" or c.kind == "learn"
    local w = waits and WaitInfo(row, d, c.dipOnly and not look and tableCost or nil) or nil
    if want and c.dipOnly and not (w and w.pays) and waits then w = WaitInfo(row, d) end
    local waiting = w and w.pays and w or nil
    local onlyHeldWhy -- why no more of it is made, while the units you hold still wait
    if c.dipOnly and not waiting and not look and not want then
        local why = w and w.why or UnderProfit(sellNet - tableCost, tableCost) .. (w and w.also and ("; no wait: " .. w.also) or "")
        -- the week says whether to make more of it: units you hold already wait by the rule of every held stock
        local keeps = c.kind == "craft" and HeldOf(row.key) > 0 and WaitInfo(row, d) or nil
        if not (keeps and keeps.pays) then return nil, why end
        waiting, onlyHeldWhy = keeps, why
    end
    -- the batch's margin is the one of the price its units count at (a wait's: its target)
    local b, noBatch = Batch(row, d, (waiting and waiting.T * (1 - AH_CUT) or sellNet) - tableCost, dep, room, want, tableCost,
        waiting and waiting.T)
    if not b then return nil, noBatch end
    -- (FRV-784) a risen market: the units count at the price for that many of them; a wait lists at its target instead
    local risen = row.sellSrc == "blend" and not waiting
    local most = risen and not want and PP.P.most and math_max(PP.P.most, makes) or nil
    local function CountFor(units)
        sell = FM.CountAt(row, units)
        sellNet = sell * (1 - AH_CUT)
    end
    if risen and not want then
        CountFor(math_min(b.batch, most or b.batch))
        b = Batch(row, d, sellNet - tableCost, dep, room, nil, tableCost)
    end
    local buyers = BuyersPerDay(d, b)
    local saturation = buyers > 0 and others / buyers or 99
    if saturation > 7 and not want then return nil, "over 7 days of stock listed by others" end
    local batch = b.batch
    local vendorOnly = true
    for _, part in ipairs(row.parts) do
        if not FM.FromVendor(part) then vendorOnly = false end
    end
    -- a pick of the plan before that stays in it (an automatic plan, FRV-104): its target stays, and what you crafted of
    -- it since that plan counts toward it, never again as units you hold; the room, the gold share and the batch size
    -- were about that target, so the rest of it is made whatever the batch says now (your listings of its crafts take
    -- room from it)
    local carry = c.kind ~= "level" and not c.stockOnly and FM.PicksCarry(c) or nil
    if vendorOnly and not carry and not want then batch = math_min(batch, math_max(makes, math_floor(VENDOR_LISTED_SHARE * others))) end
    if batch < 1 and not carry and not want then return nil, BatchShort(b, room, makes) end
    if most then batch = math_min(batch, most) end
    -- what you hold first (a recipe to level for is information only: nothing of yours goes into it)
    local heldAll = c.kind ~= "level" and HeldOf(row.key) or 0
    local held = math_min(heldAll, batch)
    if half then b.toHalf, batch = half, math_max(held, math_min(batch, half)) end
    -- a carried pick: the units crafted for it that you still hold go to the AH with it, and of the rest what you held
    -- when its plan was made (heldOwn)
    local crafted, craftedHeld = 0, 0
    local gone = 0 -- of those the ones listed or sold already: the pick's profit counts its whole target (FRV-635)
    local bonus = 0 -- the extra units of a craft that makes more on average (FRV-477), from its plan below
    if carry then
        -- (done: the progress, at the sure yield for one that makes more on average; units: what its crafts made, FRV-477)
        crafted = carry.done
        craftedHeld = math_min(carry.units or crafted, heldAll)
        gone = (carry.units or crafted) - craftedHeld
        held = math_min(heldAll - craftedHeld, carry.held) + craftedHeld
    end
    -- its target and progress (FRV-104): a new pick's target is what it makes now, from now on; a carried one keeps its
    -- own (FM.PickProgress reads them)
    -- (a plan made again after an edit counts from its own moment, P.asOf, FRV-188: what happened since is progress)
    local function Track(pick, made)
        if carry then
            -- (never more than it makes now, whatever the reason: less gold, fewer units listed, a thinner margin (FRV-890),
            -- held materials alone (FRV-782), a risen market (FRV-784): the make step and the craft queue read the target.
            -- One made again after an edit, keep, has units bought since its plan that neither your stock as of the plan
            -- nor the AH shows: the next automatic plan counts them)
            local whole = carry.target
            local can = carry.keep and not (look or most) and whole or crafted + made
            pick.target = math_min(whole, can)
            -- the plan's own number, for the next automatic plan: what is short now can be there again (FM.PickCarry)
            pick.targetWhole = not (look or most) and pick.target < whole and whole or nil
            pick.since, pick.base = carry.since, crafted
        else
            pick.target, pick.since, pick.base = made, PP.P.asOf or PP.P.now, 0
        end
        pick.made, pick.makes, pick.heldOwn, pick.craftedHeld = made, makes, held - craftedHeld, craftedHeld
        -- more on average (FRV-412, FRV-477): its target and progress at the sure yield (sure: what a craft counts,
        -- FM.PickProgress), the average for "+20%" (yield) and the extra units its plan expects
        pick.makesAvg = avg or nil
        pick.sure, pick.yield = avg and makes or nil, avg and yield or nil
        pick.bonus = avg and made > 0 and bonus > 0 and bonus or nil
        pick.planAt = PP.P.asOf or PP.P.now -- its plan: its purchases are counted from here (FM.PickPurchases)
        pick.madeBy = FM.CraftOtherChar(row.craft) -- whose crafts count toward it (FM.PickMaker, FRV-892)
        return pick
    end
    local reasons = {}
    local cap = math_min(PP.P.perPick, PP.P.budgetLeft)
    local learnCost = 0
    if c.kind == "learn" then
        learnCost = c.learnCost
        cap = cap - learnCost
    end
    -- the camp stations it crafts at, its materials' too (FRV-1003); one a material needs that costs something: judged
    -- without it as well (P.campTry, EvaluateKind)
    local camp = c.kind ~= "level" and FM.CampMats(row, c) or nil
    local toolCost, toolsToBuy, st = Tools(row.craft, reasons, c, camp)
    PP.P.campTry = st.try
    -- a station from its Blueprint (FRV-454)
    local bp = c.kind ~= "level" and st.blueprint or nil
    cap = cap - toolCost
    -- (a pick with progress since its plan, carried into the plan made again after an edit: FRV-188, review round 1 of
    -- PR 90, keep: its target stands, the gold is spent already or due)
    if c.kind == "level" or want or (carry and carry.keep) then cap = math.huge end
    -- a Stock pick when what you hold covers the batch or nothing more can be made ("Stock, wait" in a dip); a carried
    -- pick keeps its progress there: the make step comes first, done once its target is reached (FRV-104)
    local function OnlyHeld(why)
        if look then return nil, why end -- (FRV-782) no Stock pick: the look is about a craft of held materials
        if held <= 0 then
            if carry and crafted >= carry.target then
                return nil, string_format("the %s of its plan are made, none left in your bags, bank or mail to list", Count(carry.target))
            end
            return nil, why
        end
        if risen then PP.P.judged = PP.P.judged or not want and held or nil end
        local pick, reason = StockPick(c, row, held, heldAll, d, room, b, tableCost, waiting, gone)
        -- (one that makes none before its first craft: a plain Stock pick, FRV-784, FRV-890. A target of 0 would read as
        -- made and be carried on, and nothing more was made once the buyers or the gold came back. Your number keeps its
        -- own target, and so does one made again after an edit)
        if pick and carry and (crafted > 0 or (want or carry.keep) and not most) then
            Track(pick, 0)
            table.insert(pick.steps, 1, "make") -- written by FM.PickMakeStep
            pick.makeStep = 1
            table.insert(pick.reasons, 2, { "p", "Make" }) -- written by FM.PickMakeText
        end
        return pick, reason
    end
    -- Exclude crafting (FRV-209, review round 3) or a recipe under Skill up's color (FRV-291): only the units you hold,
    -- as a Stock pick
    if c.stockOnly then return OnlyHeld(c.stockWhy or "crafting is off (Exclude crafting)") end
    if onlyHeldWhy then return OnlyHeld(onlyHeldWhy) end
    local runsMax = math_floor((batch - held) / makes)
    if carry then
        runsMax = math_ceil(math_max(0, carry.target - crafted) / makes)
        if most then runsMax = math_min(runsMax, math_max(0, math_floor((most - held) / makes))) end
    end
    if want then runsMax = math_ceil(want / makes) end
    if fewer then runsMax, b.fewer = math_min(runsMax, fewer.runs), fewer end
    -- a recipe with a cooldown (FRV-520): one craft while it is ready (also of your amount and a carried pick's rest),
    -- none while it runs or another pick of the plan has its cast (what you hold is still listed)
    local cdCapped = false
    if runsMax >= 1 and FM.CooldownOwner and FM.CooldownOwner(row.craft) then
        local cdWhy = FM.PicksCooldownWhy(row.craft, nil, row.key)
        if cdWhy then return OnlyHeld(cdWhy) end
        cdCapped, runsMax = runsMax > 1, 1
    end
    local unitsMax = runsMax * makes
    if runsMax < 1 then return OnlyHeld(BatchShort(b, room, makes)) end
    if cap <= 0 then return OnlyHeld(NoGold()) end
    -- (b.dep: the deposit of the batch's length, FRV-830)
    local plan = PlanCraft(row, cap, unitsMax, waiting and waiting.T or sell, want ~= nil or risen, b.dep, held + gone, camp)
    if risen and not want then
        -- the batch the plan would take: what its gold and the materials left make of it, whatever that earns. Its crafts
        -- are planned at the price for that many
        PP.P.judged = math_max(1, plan.items + plan.bonus + held)
        CountFor(PP.P.judged)
        plan = PlanCraft(row, cap, unitsMax, sell, false, b.dep, held + gone, camp)
    end
    PP.P.tried = plan.tried or plan.trial -- what the materials would cost, for the reason of a later drop (FRV-133)
    if plan.runs == 0 then
        if plan.stop == "gold" then return OnlyHeld(NoGold()) end
        if plan.stopText then return OnlyHeld(plan.stopText) end -- (FRV-1003, FRV-1004)
        if look and plan.stop == "margin" then return nil, look.Why(UnderProfit(sellNet - tableCost, tableCost)) end
        local rule = PP.P.profit
        return OnlyHeld(plan.stop == "margin" and (rule.pct and (not rule.amount or rule.logic == "both")
            and string_format("no craft earns your minimum profit per item (%d%%) with the materials on the AH now", rule.pct)
            or "no craft earns more than its deposit with the materials on the AH now")
            or "no craft earns its margin with the materials on the AH now")
    end
    -- its stations as the plan uses them (FRV-1003); one it would get and craft nothing at: without it is the pick
    -- (EvaluateKind)
    if camp and not FM.CampUsed(camp, plan, st, reasons, row) then return nil end
    local made = plan.items
    -- the whole units a Legacy perk's extra results add on average (FRV-477): listed with the others, in Expected and
    -- the cost per item, never in the crafts or the materials
    bonus = plan.bonus
    local items = made + bonus + held
    if risen then CountFor(items) end -- (fewer than planned where a craft no longer earned: never a lower price)
    local costPerItem = plan.value / (made + bonus)
    -- the units you hold at what they cost you (FRV-134): what you paid where the logs tell, else as a new one; they
    -- earn heldGain more (less) per sale than new ones
    local heldUnit, heldKnown = HeldUnit(row.key, held, costPerItem, FM.CraftOtherChar(row.craft))
    local heldGain = held * (costPerItem - heldUnit)
    -- its listing (FRV-1022): the price, the length and the Confidence, at what its units cost together (a wait's at its target)
    local L = FM.PickListing(c, row, b, items, costPerItem - heldGain / items, not carry and costPerItem, waiting and waiting.T, want)
    local tried, judged, try, past = PP.P.tried, PP.P.judged, PP.P.campTry, PP.P.pastPct
    local less = L.half and PP.EvaluateCraft(c, L.half, fewer)
    if less then return less end
    PP.P.tried, PP.P.judged, PP.P.campTry, PP.P.pastPct = tried, judged, try, past
    -- the Profit's % once what does not sell counts (FRV-957); your number and a pick you crafted of keep their units
    local short
    if not want and not (carry and (carry.keep or crafted > 0)) then
        less, short = FewerCrafts(c, b, plan, L, items, held, gone, waiting, not carry, fewer)
        if less then return PP.EvaluateCraft(c, half, less) end
    end
    local q = L.q
    local conf = waiting and waiting.P48 * q or q
    local none = not (want or short and L.why ~= "mark") and NoFairChance(L, conf)
    if none and short then return OnlyHeld(look and look.Why(none) or none) end -- (the mark, before the profit at its price, FRV-1358)
    if none then return nil, none end
    local m, expected, pessProfit, pessSell, costUsual, evu
    if waiting then
        -- craft now only with materials at most 15% over their usual cost (FRV-346: crafting at the dip earned more than
        -- waiting up to there), and only when the upside outweighs the downside three times. A wait alone (FRV-748): when
        -- the two outcomes together, and the week's price, earn your minimum at what the plan pays; a miss sells at the
        -- price now
        costUsual = CostUsual(row)
        -- both per unit at the average yield (FRV-412): costPerItem counts the extra results' whole units only (FRV-477),
        -- which the average exceeds; at a sure yield the two are the same
        local cheap = plan.value / (plan.runs * yield) <= CHEAP_MATERIALS * costUsual
        local up = (L.sale or waiting.T) * (1 - AH_CUT) - costPerItem
        local down = waiting.p * waiting.miss * (1 - AH_CUT) - costPerItem
        evu = waiting.P48 * up + (1 - waiting.P48) * down
        local earns = Earns(evu, costPerItem, items + gone, evu * (items + gone) + heldGain)
        local safe = waiting.P48 * up >= UPSIDE * (1 - waiting.P48) * math_max(0, -down)
        if waiting.alone then
            local unit = waiting.week.sell * (1 - AH_CUT) - costPerItem
            safe = Earns(unit, costPerItem, items + gone, unit * (items + gone) + heldGain)
        end
        if not want and (not cheap or not earns or not safe) then
            if held > 0 then return OnlyHeld() end
            if cheap and not earns and (PP.P.profit.amount or waiting.alone) then
                return nil, UnderProfit(evu, costPerItem, items + gone, evu * (items + gone) + heldGain)
                    .. FM.PickShareNote(plan.stop == "gold")
            end
            return nil, WaitLater(waiting, cheap)
        end
        m = up
        expected = FM.ListingBrings(L, items, evu) + q * heldGain
    else
        -- worst case: selling at the price of its last days (row.history, FRV-780; without it the usual price) when that
        -- is under the price it is judged at: a rise that ends must not make a loss. One dip in a scan is not the price
        -- you must take, you can wait it out
        pessSell = math_min(sell, L.price, row.history or row.usual or row.sellMin or sell)
        pessProfit = pessSell * (1 - AH_CUT) - costPerItem
        if pessProfit <= 0 and not (want or L.rec) then -- (a record tells what yours sold for)
            return nil, row.history and string_format("could lose money at its average price of the last 7 days (%s)", M(row.history))
                or "could lose money at its usual low price"
        end
        m = (L.sale or L.price) * (1 - AH_CUT) - costPerItem
        -- the Profit of the Picks row: its amount on all the units the pick sells, what its plan listed already too
        if not want and not Earns(m, costPerItem, items + gone, m * (items + gone) + heldGain) then
            if look then return nil, look.Why(UnderProfit(m, costPerItem, items + gone, m * (items + gone) + heldGain)) end
            return nil, UnderProfit(m, costPerItem, items + gone, m * (items + gone) + heldGain)
                .. SoldAt(L) .. FM.PickShareNote(plan.stop == "gold")
        end
        expected = FM.ListingBrings(L, items, m) + q * heldGain
    end
    if short then return OnlyHeld(look and look.Why(short) or short) end
    if (expected <= 0 or L.why) and not want then return nil, NoExpected(L, items, expected, q * heldGain, held, heldKnown, heldUnit) end
    local slower = waiting and LISTING_HOURS / (LISTING_HOURS + waiting.hours) or 1 -- the hours a wait adds
    local brings = expected * slower -- what counts of it, in gold; the plan's order counts it x its Confidence (FRV-1022)
    if c.kind == "learn" then
        -- the recipe pays only through what you make: back within 3 days of their sales (a recipe you added to Picks with
        -- your number, FRV-381: your choice, as the minimum profit)
        if not want and (m <= 0 or learnCost / m > LEARN_DAYS * (made + bonus)) then
            return nil, "the recipe would not pay back within 3 days of sales"
        end
        -- (a listing a day, which a wait and its listing fit into too: its hours count in what the recipe leaves)
        brings = expected - learnCost / LEARN_DAYS
        if brings > 0 then brings = brings * slower end
    end
    -- a station from its Blueprint (FRV-454): the Blueprint pays back as a recipe to learn, within 3 days of sales;
    -- else (none on the AH) the recipe stays information only, as before
    local function BlueprintOff()
        local text = string_format("its Blueprint (%s) with one's materials (%s) does not pay off with this recipe",
            M(bp.price), M(bp.mats))
        if c.blueprintNone then return string_format("needs %s: none on the AH now, and %s", FM.StationName(bp.name), text) end
        return string_format("the %s: %s", bp.name, text)
    end
    if bp and not want and (m <= 0 or bp.price / m > LEARN_DAYS * (made + bonus)) then return nil, BlueprintOff() end
    -- the crafting station it buys pays out of its profit (FRV-407): the price, or its group's share of it. Alone it must earn
    -- your minimum after the whole price, in a group (P.stationGroup) after none of it, the group once (Groups in Plan.lua)
    local stationCost = c.kind ~= "level" and st.cost or 0
    local own = brings
    brings = brings - stationCost
    if (PP.P.stationGroup and own or brings) < PP.P.minScore and not want then
        PP.P.underMin = true
        if stationCost > 0 and own >= PP.P.minScore then
            if bp then return nil, BlueprintOff() end
            return nil, string_format("the %s (%s) does not pay off with this recipe, alone or with other picks", st.name, M(st.price))
        end
        return nil, CraftTooSmall(c, L, conf, { runs = plan.runs, held = held, expected = expected, brings = own, learnCost = learnCost, wait = waiting })
    end

    -- a recipe to learn that waits stays kind learn (FRV-748): its goal is the recipe (FM.PickGoal), learned it is planned
    -- again as a craft
    local pick = { key = row.key, kind = waiting and c.kind == "craft" and "wait" or c.kind, wait = waiting, score = brings * conf, brings = brings, conf = conf,
        listAt = L.price, listConf = L.one or waiting and q or nil, slow = FM.RecordSlow(L.rec), marketAt = risen and FM.CountAt(row, items) or row.sell, -- (as StockPick's)
        -- a recipe to level for: what learning it and the stations it lacks would cost (FRV-362: a learned recipe whose
        -- station asks for more skill than yours learns nothing)
        invest = c.kind == "level" and ((c.learnCost or 0) + toolCost) or (plan.capital + learnCost + toolCost),
        unitProfit = m, prof = row.craft.prof,
        learned = row.learned, trial = plan.trial, cand = c, tools = row.craft.tools, held = held, listUnits = items,
        batch = items, runs = plan.runs, -- runs: the crafts of "make N", for Ctrl+click's count box (FRV-132)
        unitCost = costPerItem, -- for its status (FM.PickStatus, FRV-188)
        listHours = L.hours, depositUnit = L.hours == 2 and L.dep or nil, -- its listing's length (FRV-830)
        -- the whole pick's profit (FRV-635): its units, what they earn together and the part of what it makes now
        profitUnits = items + gone, profitAll = m * (items + gone) + heldGain, profitNew = m * (made + bonus),
        -- the sniper's dynamic price (FRV-558, trade/SnipePrice.lua): v = the value per item its Profit check compares
        -- the cost per item with (a wait's: the outcome it weighs), other = what the plan counted for all but its AH
        -- units, div = the items its cost is spread over
        snipeDyn = { v = (waiting and evu or m) + costPerItem, other = math_max(0, plan.value - FM.PickAHCounted(plan.trial)),
            div = made + bonus, units = made + bonus,
            -- what the units it does not buy for earn (FRV-635: the Profit's amount is of the whole pick)
            earned = (waiting and evu or m) * (held + gone) + heldGain },
        -- another character's recipe (FRV-12): its steps start "on Bankalt:" (FM.PickStepsText)
        char = FM.CraftOtherChar(row.craft), charClass = row.craft.other and row.craft.charClass or nil }
    -- one listing of the crafts and what you hold; a recipe to learn pays its price over 3 days
    pick.expected = expected - (c.kind == "learn" and learnCost / LEARN_DAYS or 0) - stationCost
    pick.waitListing = expected -- what its listing brings, before those prices (FM.PickExpected)
    pick.weekShort = weekShort -- a recipe you set whose week is short: its status warns (FM.PickStatus, FRV-750)
    -- FRV-407: the station's price (or share) it pays; one an earlier pick buys that it would not pay for alone ties it
    -- to that pick ("Only do with Pick #1.", stationWith: the items of the picks it needs, FM.PickOnlyWithText)
    pick.stationCost = stationCost > 0 and stationCost or nil
    if st.ride and c.kind ~= "level" and own - (st.price or 0) < PP.P.minScore then pick.stationWith = { st.ride } end
    if st.mats then -- (FRV-1003) the stations of its materials are among the tools it brings the plan (Commit)
        pick.tools = {}
        for _, list in ipairs({ row.craft.tools or EMPTY, st.mats }) do
            for _, name in ipairs(list) do pick.tools[#pick.tools + 1] = name end
        end
    end
    pick.campSecs = camp and camp.secs -- its crafting at each camp station (FRV-1004, FM.CampAdd)
    -- FRV-453: a craft that buys nothing (no material, no tool, no station; none another pick buys): what you hold covers
    -- it, Crafting diversity does not keep it out (HeldCraft in FM.ComputePicks)
    pick.fromHeld = c.kind == "craft" and not PP.P.noStock and plan.capital <= 0 and toolCost <= 0 and stationCost <= 0
        and not st.ride and not st.matRide or nil
    -- what to do, in order (Evaluate adds the listing): learn > use > take > mail > buy > make > wait
    local steps = {}
    if c.kind == "learn" then steps[#steps + 1] = LearnStep(c) end
    -- the station from its Blueprint (FRV-454): "buy Blueprint: Sewing Machine on the AH (43g) and learn it", its station's
    -- step below crafts it (FRV-1064); a later pick that needs it rides on it (Commit: P.stationBuyer)
    if bp then
        local l = bp.learn
        -- (at a vendor with your Bartering: "(43g, -5%)", FRV-477)
        steps[#steps + 1] = string_format("%s (%s%s) and learn it", l.ah
            and string_format("buy %s on the AH", Name(l.pattern)) or string_format("buy Blueprint: %s at %s", bp.name,
            ShortWhere(l.where)), (l.route and l.route.approx and "~" or "") .. M(bp.price), l.paidIn and (", " .. l.paidIn) or not l.ah and FM.BarterSuffix
            and FM.BarterSuffix(l) or "")
    end
    if st.made[1] then pick.stationsMade = st.made end -- (from its Blueprint, or by its learned recipe, FRV-740)
    local use = c.kind ~= "level" and UseStep(plan.trial, nil, nil, pick.char) or nil
    if use then
        steps[#steps + 1] = use
        pick.useStep = #steps -- marked later when the pick is out of scope and plan picks use those units (FRV-133)
    end
    -- the materials that wait only in your mail: a pickup, not a purchase (FRV-309); those another character holds are
    -- mailed to the one that crafts (FRV-622)
    local take = c.kind ~= "level" and UseStep(plan.trial, false, true, pick.char) or nil
    if take then
        steps[#steps + 1] = take
        pick.takeStep = #steps
    end
    local mailed = c.kind ~= "level" and UseStep(plan.trial, false, "mail", pick.char) or nil
    if mailed then
        steps[#steps + 1] = mailed
        pick.mailStep = #steps
    end
    local beforeBuy = #steps
    steps[#steps + 1] = BuyStep(plan.trial, st.tools, pick.char)
    -- the buy step follows your AH purchases since this plan (FRV-104, review round 1: FM.PickPurchases; Evaluate keeps
    -- the plan's purchases for it)
    if c.kind ~= "level" then
        if #steps > beforeBuy then pick.buyStep = #steps end
        pick.toolsToBuy, pick.buyTools, pick.toolItems = toolsToBuy, st.tools, st.tools[1] and row.craft.toolItems or nil -- (all; those that are no station; what will do)
    end
    -- its crafting stations (FRV-740): "use your Tanning Rack", "buy a Tanning Rack up to 2g 10s 0c and use it"; the step
    -- follows what became of them (FM.PickStationStep)
    if st.list[1] then
        pick.stations = st.list
        local step = FM.PickStationStep(pick, true)
        if step then
            steps[#steps + 1] = step
            pick.stationStep = #steps
        end
    end
    -- more on average (FRV-477): "make 200 (+20%)", "make 50 (10 crafts, +20%)"
    steps[#steps + 1] = string_format("make %s", Count(made)) .. FM.MakeExtraText(makes, avg and yield, plan.runs)
    -- the make step follows your crafts (FRV-104: "make 31 more", "made 51"), a recipe to level for has none
    if c.kind ~= "level" then pick.makeStep = #steps end
    if waiting then steps[#steps + 1] = WaitStep(waiting) end
    pick.steps = steps
    -- Shift-click and the row menu snipe every AH purchase of the plan with its units (pick.buys); the sniper
    -- window opens on the main one
    local mainKey = MainPurchase(plan.trial)
    if mainKey and c.kind ~= "level" then
        pick.mainKey = mainKey
        pick.mainTop = plan.trial.top[mainKey]
        pick.buys = AHBuys(plan.trial)
        pick.snipeDyn.spend = FM.PickAHSpend(pick.buys)
    end
    -- the station it buys, or the materials of the one it crafts (FRV-1064), go to the sniper with them (FRV-740): not in
    -- pick.buys, what its crafts use up, but added by FM.PickBuysLeft; the purchase of a pick that buys nothing else
    for _, s in ipairs(c.kind ~= "level" and st.list or EMPTY) do
        local key, top = FM.StationMain(s)
        if key then
            pick.buys = pick.buys or {}
            if not pick.mainKey then pick.mainKey, pick.mainTop = key, top end
        end
    end

    -- the tooltip (FRV-68): the sections it shares with the Craft tab's, { "s", id } (ui/RowTips.lua FM.TipPickSection),
    -- between the plan's own; their numbers from the row as on Craft, the plan's from pick.mats and pick.demand
    local list = { { "s", "recipe" } }
    -- (a learned recipe to level for, FRV-362, waits only for the skill its station asks for: nothing to learn)
    if c.kind == "learn" or (c.kind == "level" and c.where) then
        list[#list + 1] = { "h", "Learn it", "learn" }
        list[#list + 1] = { "l", "Where", c.where }
        -- a way that needs a standing you lack, taken with "Over reputation level" checked (FRV-325): in red
        if c.repNeed then list[#list + 1] = { "l", "Reputation", "|cFFFF5555" .. FM.RepNeedText(c.repNeed) .. "|r" } end
        list[#list + 1] = { "l", "Price", (c.route and c.route.approx and "~" or "") .. M(c.learnCost) .. (c.paidIn and (" (" .. c.paidIn .. ")") or "") }
        -- another character's recipe (FRV-12): who learns it, at its skill and level
        local who = FM.CraftOtherChar(row.craft)
        if who then list[#list + 1] = { "l", "Who", FM.CraftCharLabel(row.craft) } end
        list[#list + 1] = { "l", "Skill", string_format("%d (%s %d)%s", c.req, who and (who .. " has") or "you have", c.skill, c.rank and ", |cFFFF5555needs " .. c.rank .. "|r" or "") }
        if (c.level or 0) > 0 then
            list[#list + 1] = { "l", "Level", c.charLevel and string_format("%d (%s %d)", c.level,
                who and (who .. " is") or "you are", c.charLevel) or tostring(c.level) }
        end
        list[#list + 1] = { "l", "Pays back after", m > 0 and string_format("%d items", math_ceil((c.learnCost or 0) / m))
            or "never at this price" }
    end
    -- (FRV-407: a station with none on the AH, "With a Sewing Machine, one listing could look like")
    list[#list + 1] = { "h", c.kind == "level" and (c.where and "Once learned, one listing could look like"
        or c.none and string_format("With %s, one listing could look like", FM.StationName(c.none.name))
        or "With the skill to place the station, one listing could look like") or "One listing", "listing" }
    if c.kind == "level" then
        list[#list + 1] = { "l", "Make", Count(made) .. (avg and FM.MakeExtraText(makes, yield, plan.runs)
            or makes > 1 and string_format(" (%d crafts)", plan.runs) or "") }
    else
        list[#list + 1] = { "p", "Make" } -- "20 / 51": crafted since the plan / its target (FM.PickMakeText, FRV-104)
    end
    if held > 0 then
        list[#list + 1] = { "l", "You hold", string_format("%s in %s, listed with them%s", Count(held), (StockWhere(held, row.key, true)),
            craftedHeld > 0 and string_format(" (%s crafted for this pick)", Count(craftedHeld)) or "") }
    end
    -- (Gold needed and Expected profit are the Invest and Expected columns, FRV-547)
    -- the crafting station it buys comes out of its Expected (FRV-407): the price, or its share in a group
    if stationCost > 0 then
        list[#list + 1] = { "l", "Station", "-" .. M(stationCost) .. GREY .. (bp and "  its Blueprint over 3 days and one's "
            .. "materials, out of Expected|r" or PP.P.stationGroup and "  its share, out of Expected|r" or "  out of Expected|r") }
    end
    -- the profit per item at the price now is Result per craft's (a craft makes more than one: per craft there); a wait
    -- sells at its target
    if waiting then list[#list + 1] = { "l", "Profit per item", M(m) .. GREY .. "  at " .. M(waiting.T) .. "|r" } end
    HeldLine(list, held, heldKnown, heldUnit, m + costPerItem - heldUnit)
    if pessProfit then
        list[#list + 1] = { "l", "Worst case per item", M(pessProfit) .. GREY .. "  at " .. M(pessSell) .. "|r" }
    end
    -- (none at its whole batch in a risen market, FRV-784: why it has fewer)
    if most then
        list[#list + 1] = { "l", "Price risen", string_format("kept to %s%s", Count(items), items == 1 and " unit" or " units") .. GREY .. "  "
            .. FM.RisenText(row.capped, row.history, row.buyers8, row.usualDays, row.unlisted) .. "|r" }
    end
    -- (a pick a light pass holds, FRV-768: its number is the plan's, so is what ended it)
    pick.stopWhy = plan.stopText or plan.stop or c.set and c.set.pin and c.set.was.stopWhy or nil
    if pick.stopWhy then
        local stops = { margin = "the next craft would earn too little", gold = "your gold share ends there",
            materials = "no more materials at a usable price" }
        list[#list + 1] = { "n", "Stops there: " .. (stops[pick.stopWhy] or pick.stopWhy) .. ".", GREY }
    end
    if waiting then
        WaitLines(list, row, waiting, plan.value / (plan.runs * yield), costUsual, ListNow(row, b, items, costPerItem))
    end
    -- what the plan does with each material, for plan.runs crafts (a recipe to level for: what it would do)
    pick.mats, pick.matRuns = MaterialPlan(row, plan.trial, pick.char), plan.runs
    list[#list + 1] = { "s", "materials" }
    for _, r in ipairs(reasons) do list[#list + 1] = r end
    list[#list + 1] = { "s", "result" }
    list[#list + 1] = { "s", "sell" }
    SellAtLeastNote(list, row.key, held, heldUnit, heldKnown, pick.listAt, FM.CraftOtherChar(row.craft))
    pick.demand = { perDay = d.perDay, estimated = d.source == "estimated" or nil, sold72 = b.own.sold72 }
    list[#list + 1] = { "s", "market" }
    RoomLines(list, row, room, b, "make", made)
    ConfidenceLines(list, L, conf, waiting, expected / items)
    if weekShort then list[#list + 1] = { "n", weekShort, ORANGE } end
    pick.reasons = list
    -- the shopping list of a row click: the plan's AH purchases (FRV-79); a recipe to level for has no plan to buy
    if c.kind == "level" then
        pick.shopping = FM.ShoppingList("craft", row)
        -- (a pattern that is not its cheapest way is asked for at the click: FM.PickPattern, FRV-1333)
        if pick.shopping.pattern and not row.learnAH then table.remove(pick.shopping, 1) end
        pick.shopping.pattern = nil
    else
        local shopping = {}
        if c.ah and c.pattern then shopping[#shopping + 1] = c.pattern end
        -- the items the recipe's vendor is paid in (FRV-533)
        for _, cost in ipairs(c.kind == "learn" and c.costs or EMPTY) do shopping[#shopping + 1] = cost.key end
        for _, buy in ipairs(pick.buys or EMPTY) do shopping[#shopping + 1] = buy.key end
        for _, name in ipairs(st.tools) do shopping[#shopping + 1] = KeyOfName(name) end
        -- its crafting stations (FRV-740): the one it buys, the materials of the one it crafts
        for _, s in ipairs(st.list) do
            if s.how == "buy" then shopping[#shopping + 1] = s.key end
            for _, key in ipairs(FM.StationKeys(s, true)) do shopping[#shopping + 1] = key end
        end
        -- the station's Blueprint on the AH (FRV-454)
        if bp then
            if bp.learn.ah and bp.learn.pattern then shopping[#shopping + 1] = bp.learn.pattern end
            for _, cost in ipairs(bp.learn.costs or EMPTY) do shopping[#shopping + 1] = cost.key end
        end
        pick.shopping = shopping
    end
    pick.toolCost = toolCost
    if c.kind ~= "level" then Track(pick, made) end
    -- a carried pick's target its one craft (FRV-520): the next plan does not carry the casts its cooldown refused
    if cdCapped and carry then pick.target, pick.targetWhole = math_min(pick.target, crafted + made), nil end
    -- fewer than the amount you set: the steps line says what is short in a few words, the input's tooltip in full
    -- (FRV-154, FRV-187). Your minimum profit no longer cuts your number (FRV-188: its status icon warns instead), so
    -- only the materials and its recipe's cooldown (FRV-520) can
    if want and made < want and cdCapped then
        pick.amountNote = "one craft per cooldown"
        pick.amountWhy = string_format("Only %s can be made now: its recipe is crafted once per cooldown (%s)", Count(made),
            (FM.CooldownLine(row.craft) or ""):lower())
    elseif want and made < want then
        pick.amountShort = plan.short and { key = plan.short, units = math_ceil(made / makes), of = math_ceil(want / makes) } -- (FRV-1211)
        pick.amountNote = string_format("no more %s on the AH at a price that still pays", plan.short and Name(plan.short) or "materials")
        pick.amountWhy = string_format("Only %s can be made now: the AH has %s", Count(made), pick.amountNote:gsub(" on the AH", ""))
    end
    return pick
end

-- Vendor resells and flips never wait; units of their item you hold do, as "Stock, wait"
local function HeldWait(row, d)
    local w = WaitInfo(row, d)
    return w and w.pays and w or nil
end

-- half: as EvaluateCraft's (FRV-873)
local function EvaluateVendor(c, half)
    local row = c.row
    local d = Demand(row.key)
    -- an amount you set for this pick in the table (FRV-154, FRV-188: P.want, what it still buys of your number): it
    -- buys that many, whatever the room, the batch, its share of the gold, the stock listed and your minimum profit say;
    -- a vendor's limited stock still holds
    local want = PP.P.want[row.key]
    local room, noRoom = Room(row, 1, want)
    if not room then return nil, noRoom end
    local others = row.qty - (row.own or 0)
    local unit = row.vendorUnit
    local b, noBatch = Batch(row, d, row.sell * (1 - AH_CUT) - unit, Deposit8(row.key, row.sell), room, want, unit)
    if not b then return nil, noBatch end
    local buyers = BuyersPerDay(d, b)
    local saturation = buyers > 0 and others / buyers or 99
    if saturation > 7 and not want then return nil, "over 7 days of stock listed by others" end
    -- the units the pick sells: what you hold first, the vendor's for the rest; vendor goods at most 20% of what
    -- others list
    local units = math_min(b.batch, math_max(1, math_floor(VENDOR_LISTED_SHARE * others)))
    if units < 1 and not want then return nil, BatchShort(b, room, 1) end
    local cap = math_min(PP.P.perPick, PP.P.budgetLeft)
    local heldAll = HeldOf(row.key)
    local held = math_min(heldAll, math_max(0, units))
    if half then b.toHalf, units = half, math_max(held, math_min(units, half)) end
    local n = math_floor(math_min(units - held, row.offer.limited or math.huge, cap / unit))
    if want then n = math_floor(math_min(want, row.offer.limited or math.huge)) end
    if n < 1 then
        if held <= 0 then return nil, NoGold() end
        return StockPick(c, row, held, heldAll, d, room, b, unit, HeldWait(row, d))
    end
    local items = n + held
    -- the units you hold at what they cost you (FRV-134), else at the vendor's price
    local heldUnit, heldKnown = HeldUnit(row.key, held, unit)
    -- its listing (FRV-1022), at what its units cost together
    local L = FM.PickListing(c, row, b, items, unit - held * (unit - heldUnit) / items, unit, nil, want)
    local fewer = L.half and EvaluateVendor(c, L.half)
    if fewer then return fewer end
    local conf = L.q
    local none = not want and NoFairChance(L, conf)
    if none then return nil, none end
    local pessSell = math_min(row.sell, L.price, row.usual or row.sell)
    local pessProfit = pessSell * (1 - AH_CUT) - unit
    if pessProfit <= 0 and not want then return nil, "could lose money at its usual price" end
    local m = L.price * (1 - AH_CUT) - unit
    local all = m * items + held * (unit - heldUnit) -- what the whole pick earns (FRV-635)
    if not want and not Earns(m, unit, items, all) then
        return nil, UnderProfit(m, unit, items, all)
            .. FM.PickShareNote(n < math_min(units - held, row.offer.limited or math.huge))
    end
    local expected = ListingExpected(items, m, L.dep, conf)
    local heldPart = conf * held * (unit - heldUnit)
    expected = expected + heldPart
    if (expected <= 0 or L.why) and not want then return nil, NoExpected(L, items, expected, heldPart, held, heldKnown, heldUnit) end
    if expected < PP.P.minScore and not want then
        return nil, TooSmall(expected, L, conf, Count(items) .. (items == 1 and " unit" or " units"))
    end
    -- offer: the vendor whose price the pick counts (its own for a limited stock)
    local pick = { key = row.key, kind = "vendor", score = expected * conf, brings = expected, conf = conf, listAt = L.price, invest = n * unit,
        unitProfit = m, unitCost = unit, profitUnits = items, profitAll = all, profitNew = m * n, marketAt = row.sell, cand = c, trial = NewTrial(), held = held, listUnits = items,
        batch = items, offer = row.offer, expected = expected,
        listHours = L.hours, depositUnit = L.hours == 2 and L.dep or nil }
    if want and n < want then
        pick.amountNote = "the vendor has no more"
        pick.amountWhy = string_format("Only %s can be bought now: the vendor sells %s at a time", Count(n), Count(row.offer.limited or n))
    end
    pick.steps = { FM.VendorFlipStep(pick) }
    local list = {
        { "h", "One listing", "listing" },
        { "l", "Buy", string_format("%s at %s each", Count(n), M(unit)) },
        { "w", "Where" },
    }
    if held > 0 then
        list[#list + 1] = { "l", "You hold", string_format("%s in %s, listed with them", Count(held), (StockWhere(held, row.key, true))) }
    end
    -- (Gold needed and Expected profit: the Invest and Expected columns, FRV-547)
    HeldLine(list, held, heldKnown, heldUnit, m + unit - heldUnit)
    list[#list + 1] = { "l", "Worst case per item", M(pessProfit) .. GREY .. "  at " .. M(pessSell) .. "|r" }
    if row.offer.limited then list[#list + 1] = { "n", "Limited stock: " .. row.offer.limited .. " at a time.", ORANGE } end
    -- Sell and Market as on the Vendor flips (FRV-68, ui/RowTips.lua)
    list[#list + 1] = { "s", "sell" }
    SellAtLeastNote(list, row.key, held, heldUnit, heldKnown, L.price)
    if row.usual then list[#list + 1] = { "l", "Usual price", M(row.usual) .. FM.UsualDaysText(row.usualDays) } end
    pick.demand = { perDay = d.perDay, estimated = d.source == "estimated" or nil, sold72 = b.own.sold72 }
    list[#list + 1] = { "s", "market" }
    RoomLines(list, row, room, b, "buy", n)
    ConfidenceLines(list, L, conf)
    pick.reasons = list
    return pick
end

-- The levels of a ladder without its `skip` cheapest units (what earlier picks of the plan buy of the item)
local function LadderAfter(ladder, skip)
    if skip <= 0 then return ladder end
    local out = {}
    for _, level in ipairs(ladder) do
        local q = level[2]
        if skip >= q then
            skip = skip - q
        else
            out[#out + 1] = { level[1], q - skip }
            skip = 0
        end
    end
    return out
end

-- The listings of an item seen at `seen`, with the units you bought from `at` on and before that search or snapshot put
-- back at what you paid per unit (FRV-608): a plan made after the sniper bought a part of a flip sized it on the rest and
-- took the purchases off that again
function FM.LadderAsOf(ladder, key, at, seen)
    if not (FM.BoughtLevels and type(at) == "number" and type(seen) == "number" and seen > at) then return ladder end
    local bought = FM.BoughtLevels(key, at, seen)
    if not bought[1] then return ladder end
    local units, prices, out = {}, {}, {}
    for _, list in ipairs({ ladder, bought }) do
        for _, level in ipairs(list) do
            if not units[level[1]] then prices[#prices + 1] = level[1] end
            units[level[1]] = (units[level[1]] or 0) + level[2]
        end
    end
    table_sort(prices)
    for i, price in ipairs(prices) do out[i] = { price, units[price] } end
    return out
end

-- Handed on to the files after this one
PP.NoFairChance, PP.ConfidenceLines, PP.WaitConfidence = NoFairChance, ConfidenceLines, WaitConfidence
PP.TooSmall, PP.LessForWait, PP.HeldUnit, PP.HeldLine, PP.SellAtLeastNote = TooSmall, LessForWait, HeldUnit, HeldLine, SellAtLeastNote
PP.NoExpected, PP.StockPick, PP.EvaluateCraft = NoExpected, StockPick, EvaluateCraft
PP.HeldWait, PP.EvaluateVendor = HeldWait, EvaluateVendor
PP.LadderAfter = LadderAfter

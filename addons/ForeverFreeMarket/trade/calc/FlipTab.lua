local _, FM = ...

-- The Flip tab's rows: the AH flips and the Vendor flips of a pass, and how they follow an AH search
local TC = FM.TradeCalc

local type = type
local pairs = pairs
local ipairs = ipairs
local math_floor = math.floor
local math_min = math.min

local Minutes, FpView = TC.Minutes, TC.FpView
local SoldLatest = TC.SoldLatest
local FLIP = TC.FLIP
local FlipRowNow, AddDeposit = TC.FlipRowNow, TC.AddDeposit

-- A Vendor flip of the Flip tab (FRV-327: the Vendor tab's rows since 1.89): a vendor row with the Flip columns' numbers. Buy = its units at the vendor's price
-- (row.flipMax: the demand rules of a vendor pick, FM.VendorFlipSizer in trade/picks/Remake.lua; never more than the vendor's
-- limited stock), listed now for 8h at the row's List at; Sells, Profit and Worst by FM.FlipOutcome as for the AH
-- flips (one listing of all of it: its units are one batch at most). Returns a copy (kind "vendor", vendorFlip, profit =
-- the expected profit as on the tab's other rows, unitProfit = the row's per unit), or nil when it buys or earns nothing
function FM.VendorFlipRow(row)
    if type(row) ~= "table" or type(row.flipMax) ~= "number" or type(row.sell) ~= "number" or type(row.vendorUnit) ~= "number" then
        return nil
    end
    local units = row.flipMax
    local limited = row.offer and row.offer.limited
    if type(limited) == "number" then units = math_min(units, limited) end
    units = math_floor(units)
    if units < 1 then return nil end
    local copy = {}
    for k, v in pairs(row) do copy[k] = v end
    copy.kind, copy.strategy, copy.vendorFlip = "vendor", FLIP.NAME.vendor, true
    copy.units, copy.top, copy.cost, copy.batch = units, row.vendorUnit, units * row.vendorUnit, units
    local expected, worst, chance = FM.FlipOutcome(copy, row.flipCommodity, row.flipDep, units, copy.cost)
    if expected <= 0 then return nil end
    copy.expected, copy.worst, copy.chance, copy.hours, copy.score = expected, worst, chance, 0, expected
    copy.unitProfit, copy.profit = row.profit, expected
    copy.p1g = copy.cost > 0 and expected / copy.cost * 10000 or 0
    return copy
end

-- The Flip tab's rows (FRV-327): the pass's AH flips (trade.flips) and its Vendor flips (FM.VendorFlipRow over
-- trade.vendor, each at the cheapest of its vendors). opts = { noVendor, noFlip (the tab's Exclude vendor flips / AH
-- flips) }. The Vendor flips are made once per pass (kept on the pass: trade.vendorFlips)
function FM.FlipTabRows(trade, opts)
    opts = opts or {}
    local out = {}
    if type(trade) ~= "table" then return out end
    if not opts.noFlip then
        for _, row in ipairs(trade.flips or {}) do out[#out + 1] = row end
    end
    if opts.noVendor then return out end
    local kept = trade.vendorFlips
    if not (type(kept) == "table" and kept.from == trade.vendor) then
        kept = { from = trade.vendor, rows = {} }
        for _, row in ipairs(trade.vendor or {}) do kept.rows[#kept.rows + 1] = FM.VendorFlipRow(row) end
        trade.vendorFlips = kept
    end
    for _, row in ipairs(kept.rows) do out[#out + 1] = row end
    return out
end

---------------------------------------------------------------- the Flip tab after an AH search (FRV-390, FRV-391)
-- A search answer (scan/Search.lua: a full or empty one, FM.live, or a browse search's cheapest listings, FM.liveMin)
-- judges the Flip tab's rows of its items again at once, as the pass judges them (FlipRowNow): a flip it shows gone
-- leaves the tab (its reason in trade.flipGoneWhy, Picks' "Not in the picks"), a smaller one shows its numbers, one
-- still there is fresh by the search's time. The plan's picks follow on their own (FM.FlipSearched, trade/picks/Flip.lua).
-- A search that comes while a pass runs is judged on its rows and its picks once it is done (followLater; FRV-625: the
-- picks were judged only on the plan before it, so a pick the new plan made from older listings stayed)
local followLater = {}

-- Judges the rows of these items again in trade (the pass's result); returns whether any changed
local function FollowRows(trade, keys)
    if type(trade) ~= "table" or trade.empty or type(trade.flips) ~= "table" then return false end
    local r = FM.R()
    -- a newer snapshot than the rows' is one no pass reads before Refresh (FRV-673; a ticked trigger's pass would run
    -- now), so the item alone is judged on that snapshot and the search
    local t = r.last and r.last.t
    if not (t and type(r.last.fp) == "table") then return false end
    local view = FpView(r.last)
    local now = FM.Now()
    local index = {}
    for _, row in ipairs(trade.flips) do index[row.key] = row end
    local new, added, changed = {}, {}, false
    for _, key in ipairs(keys) do
        local old = index[key]
        -- an item without a row gets one only from a full search (a browse search never makes a flip)
        local p = (old or FM.FlipLive(key, t) or FM.FlipPartial(key, t)) and not (FM.HasVariants(key) or FM.SuffixUnknown(key))
            and not view.pack and view.Get(key) or nil -- (the Market Data's prices are none to flip on, FRV-817)
        if not (p and p.ladder[1]) and old and t ~= trade.t and new[key] == nil then
            -- the newer snapshot lists none of it at all: gone once the search shows none at its price either
            local _, live = FM.FlipLadder(key, t, {})
            local browse = FM.FlipBrowseGone(key, t, old.top)
            local units, known = FM.FlipLiveUnits(live, old.top or 0)
            if browse or live and known and units == 0 then
                new[key], changed = false, true
                trade.flipGoneWhy = trade.flipGoneWhy or {}
                trade.flipGoneWhy[key] = FM.FlipGoneWhy(key, t, browse or live, old.top)
            end
        end
        if p and p.ladder[1] and new[key] == nil then
            local row, _, goneWhy = FlipRowNow(key, p, now, t)
            if row then
                -- what the pass adds to a row, which no search changes: its sales, then the lost deposit
                if old then
                    row.sold12, row.soldWide = old.sold12, old.soldWide
                else
                    row.sold12, row.soldWide = SoldLatest(key, trade.nowMinutes or Minutes(now))
                    added[#added + 1] = row
                end
                pcall(AddDeposit, row)
            end
            new[key] = row or false
            if goneWhy or old then
                trade.flipGoneWhy = trade.flipGoneWhy or {}
                trade.flipGoneWhy[key] = goneWhy
            end
            changed = changed or row ~= nil or old ~= nil
        end
    end
    if not changed then return false end
    local list = {}
    for _, row in ipairs(trade.flips) do
        local judged = new[row.key]
        if judged == nil then
            list[#list + 1] = row
        elseif judged then
            list[#list + 1] = judged
        end
    end
    for _, row in ipairs(added) do list[#list + 1] = row end
    trade.flips = list
    return true
end

-- A search answered for one item (key) or several (a list): the Flip tab follows (above)
function FM.FlipFollowSearch(keys)
    if type(keys) ~= "table" then keys = { keys } end
    if TC.running then
        for _, key in ipairs(keys) do followLater[key] = true end
        return false
    end
    -- (a light pass can have read its picks' listings before: it looks at them again once it is done, FRV-768)
    for _, key in ipairs(FM.LightBusy() and keys or {}) do followLater[key] = true end
    local changed = FollowRows(FM.trade, keys)
    if changed and FM.RefreshTable then FM.RefreshTable() end
    return changed
end

-- The searches that came while a pass ran, judged on its result
local function FollowLater(trade)
    if not next(followLater) then return end
    local keys = {}
    for key in pairs(followLater) do keys[#keys + 1] = key end
    followLater = {}
    local ok, err = pcall(FollowRows, trade, keys)
    if not ok and geterrorhandler then geterrorhandler()(err) end
    for _, key in ipairs(FM.FlipSearched and keys or {}) do
        local done, why = pcall(FM.FlipSearched, key, true) -- (FM.FlipsJudged comes after the sniper followed, FRV-1124)
        if not done and geterrorhandler then geterrorhandler()(why) end
    end
end

-- Handed on to the files after this one
TC.FollowLater = FollowLater

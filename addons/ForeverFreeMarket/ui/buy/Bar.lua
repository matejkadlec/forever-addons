local _, FM = ...

-- The Buying tab's columns, the numbers of its bar (the form: units and Up to), the listings' lines, the row tooltip and the
-- texts of an empty list and the footer
-- (what the files of ui/buy/ share: its first one, Rows.lua)

local string_format = string.format
local math_min = math.min
local table_sort = table.sort
local type = type
local ipairs = ipairs
local pairs = pairs

local BP = FM.BuyParts
local GREY, ORANGE, GREEN, LABEL, HEAD, U = BP.GREY, BP.ORANGE, BP.GREEN, BP.LABEL, BP.HEAD, BP.U
local IsNumber, Money, Count, Name, QualityName = BP.IsNumber, BP.Money, BP.Count, BP.Name, BP.QualityName
local Settings, ListId, SearchText, PriceOf, Ladder = BP.Settings, BP.ListId, BP.SearchText, BP.PriceOf, BP.Ladder
local MoreListed, WholeShown, PauseClicks = BP.MoreListed, BP.WholeShown, BP.PauseClicks

---------------------------------------------------------------- columns

local function CheapestText(r)
    if not IsNumber(r.cheapest) then
        return GREY .. ((r.live and (r.bidOnly > 0 and "only bids" or "none listed")) or "-") .. "|r"
    end
    local color
    if r.old then color = GREY elseif IsNumber(r.upTo) then color = r.cheapest <= r.upTo and GREEN or ORANGE end
    return (r.live and "" or (GREY .. "~ |r")) .. Money(r.cheapest, color)
end

FM.BUY_COLUMNS = {
    -- the eye of a price watch after the name (FRV-145)
    { title = "Item", width = 180, align = "LEFT",
        text = function(r) return QualityName(r.key, r.name) .. (FM.WatchMark and FM.WatchMark(r.key) or "") end,
        sort = function(r) return r.name or Name(r.key) end },
    { title = "Need", tip = "Need: the units still to buy; a purchase counts at once. Plan, and a pick shown on Selection: what the pick's plan buys at the AH less what you bought for it since; Flips: the flip's units; Disenchant: the pieces the latest scan saw at or under Up to, less what you bought here since; a list of yours: the number you typed below, less what you bought from it since you logged in. \"-\": a list without a number (Favorites, Watchlist, Search).",
        width = 55, text = function(r) return IsNumber(r.need) and Count(r.need) or (GREY .. "-|r") end,
        sort = function(r) return r.need end },
    { title = "Up to", tip = "Up to: the most to pay per unit. Plan: the plan's max price; Flips: the price the flip buys up to; Disenchant: what its materials sell for, the AH cut taken off (an estimate); a list of yours: the price you typed; else the \"Drops to\" price of the item's price watch.",
        width = 85, text = function(r) return Money(r.upTo) end, sort = function(r) return r.upTo end },
    { title = "Cheapest", tip = "Cheapest: the cheapest unit of others now. Green: at or under Up to; orange: above it. \"~\": not checked live, the latest snapshot's price or the search's. Select the row, or use Check all. Grey: from before what you just bought, posted or cancelled of it.",
        width = 85, text = CheapestText, sort = function(r) return r.cheapest end },
    { title = "Listed", tip = "Listed: the units of others on the AH (yours are named in the row tooltip). \"60+\": the AH sent only the cheapest part of a longer list.", width = 55,
        text = function(r) return IsNumber(r.listed) and (r.old and GREY or "") .. Count(r.listed) .. (r.more and "+" or "") .. (r.old and "|r" or "") or (GREY .. "-|r") end,
        sort = function(r) return r.listed end },
}

---------------------------------------------------------------- the bar's numbers and the listings

local function InCombat()
    local yes = InCombatLockdown and InCombatLockdown()
    return yes and not FM.IsSecret(yes) and true or false
end

-- Whether Buy waits for the check of the row just selected (FRV-934), whose live price is of time at (nil: none): until an
-- answer changed that, or the check ended without one; at most FM.CHECK_WAIT seconds, a fight not counted
local function FirstCheck(row, at)
    if U.sent then return not (at and FM.Now() - at < FM.PRICE_FRESH) end -- (it goes out in a moment)
    local first = U.first
    if not (first and first.id == row.id) then return false end
    if at ~= first.at or not FM.SearchRequestAsked(row.key, "buy", first.ask or row.bonus) then
        U.first = nil
        return false
    end
    if InCombat() then first.since = GetTime() end
    return GetTime() - first.since < FM.CHECK_WAIT
end

-- The bar's form of the selected row: Need units (1 for a row without a number), its Up to (else the cheapest price
-- now); a value typed keeps until another row is selected (typed units less what a purchase bought of them)
local function Form(row)
    local form = U.form
    if not (form and form.id == row.id) then
        form = { id = row.id, key = row.key }
        U.form = form
    end
    -- a purchase of the row on its way: the bar keeps what it was asked for, also when a new plan changes the row
    local pending = FM.PurchasePending()
    if form.units and pending and pending.id_row == row.id then return form end
    -- not typed: they follow the purchases and the live answers
    if not form.unitsSet then form.units = IsNumber(row.need) and row.need or 1 end
    if not form.upToSet then
        -- a row without a max price of its own: the cheapest price of its first live answer, which only falls by itself:
        -- it rises with the answer to a check you asked for (follow), never with the one after a purchase or another
        -- search's, so the next click buys no dearer listing the bar moved on to. Read from the answer the offer is made
        -- of, not from the row, which the list makes again a moment later: no offer comes without its held price
        local p, at = PriceOf(row.key, row.bonus)
        local ladder = at and Ladder(p, row.bonus)
        local cheapest = ladder and ladder[1] and ladder[1][1]
        local waits = FirstCheck(row, at)
        if U.first and U.first.id == row.id and not U.first.quiet then form.follow = U.first.at or 0 end -- its answer tells the price anew
        if cheapest and not waits then
            if form.follow and at ~= form.follow then form.held, form.follow = nil, nil end
            form.held = math_min(form.held or cheapest, cheapest)
        end
        local upTo = row.upTo or form.held or cheapest or row.cheapest
        -- it rose: a click on its way was meant for what the bar showed before
        if form.upTo and upTo and upTo > form.upTo then PauseClicks() end
        form.upTo, form.at = upTo, at
    end
    return form
end
FM.BuyForm = Form -- for the tests

-- You asked for the selected row's price (Refresh): its default Up to follows the answer, also up
local function FollowAnswer()
    if U.form then U.form.follow = U.form.at or 0 end
end

-- The auctions selected in the panel (FRV-756): U.picked = { [auction ID] = { n = units of its line to buy (0: the units typed
-- do not reach it), unit = its buyout, nil without one } }. nil: none by hand, so Buy takes the cheapest at or under Up to;
-- empty: you unselected every one or the rest of a row was not found (U.ended), so Buy takes none. bonus, loads = its listing's
-- variant and whether that is still loading (FollowPicked). U.pickedTo = the max price you typed since you selected: the dearer
-- ones wait unbought (they are green again once the price allows them: every digit typed is a price of its own)

-- The bar's max price: the form's, or the dearest auction selected when that is above it and you typed none since
local function UpTo(form)
    local upTo = form.upTo
    if U.picked and U.pickedTo then return upTo end
    for _, pick in pairs(form.upTo and U.picked or {}) do
        if pick.n > 0 and pick.unit and pick.unit > upTo then upTo = pick.unit end
    end
    return upTo
end

-- Units shared out over auctions ({ { n, left } } cheapest first): one of each while they last, the rest to the cheapest
local function Share(list, units)
    for _, pick in ipairs(list) do
        pick.n = math_min(1, units)
        units = units - pick.n
    end
    for _, pick in ipairs(list) do
        local more = math_min(units, pick.left - pick.n)
        pick.n, units = pick.n + more, units - more
    end
end

-- The listings of a price info cheapest first, each { state, unit, qty, left, link, auctionID, sum (units of others up to
-- it), cost (their gold), mark (units of it the take reaches), upto (units of others at or under its price), tried (how your
-- last click on it ended without it, FM.AuctionTried), ghost (the server does not find it: in no sum) }. state is
-- what a click on the line does, or why it does nothing (FRV-730):
--   "buy"     an auction you can buy: the next one to buy
--   "level"   a price level of a stackable good: the bar's units and max price down to it
--   "own"     yours
--   "unsure"  its purchase ended without a clear answer: a newer list tells (tried says how, FM.AuctionTried)
--   "bid"     an auction without a buyout (bidOnly, no unit; BidLines below): the next one to bid on
--   "old"     a snapshot's, not checked live
--   "loading" on a variant's row: one whose variant is not known yet (FM.ListingLoads), which may be another one
--   "others"  the last line of a variant's row: n = the auctions of the item's other variants, which are not listed
-- loading: on a row of the whole item such a one is "buy" (a click takes it), but Buy leaves it out by itself
-- p: a search's every listing (an item's auctions with their links) or the snapshot's levels of others and yours; live: it
-- is a search's. take: FM.BuyTake's answer for the bar's units. bonus: of a row of one "of the ..." variant; seen: that
-- variant's snapshot prices (FM.BuySnapshotPrices), its lines until a search tells its listings (the snapshot's levels mix every
-- variant). loads: a variant's row lists those still loading too (not on Selling, which prices by those it knows)
function FM.BuyListingLines(p, take, bonus, live, seen, loads)
    local lines, others = {}, 0
    if type(p) == "table" and type(p.list) == "table" then
        for _, e in ipairs(p.list) do
            local of = e.bonus or FM.ListingBonus(e)
            local loading = FM.ListingLoads(e) or nil
            if bonus ~= nil and of ~= bonus and not (e.own and of == nil or loads and loading) then
                if not e.ghost then others = others + e.qty end
            else
                local how = not e.own and FM.AuctionTried(e.auctionID) or nil
                lines[#lines + 1] = { unit = e.unit, qty = e.qty, left = e.left, link = e.link, auctionID = e.auctionID,
                    minBid = e.minBid, myBid = e.myBid, tried = how, ghost = e.ghost, loading = loading,
                    state = e.own and "own" or loading and bonus ~= nil and "loading" or not live and "old" or p.kind ~= "i" and "level"
                        or e.auctionID and (how and how ~= "again" and "unsure" or "buy") or "old" }
            end
        end
    elseif bonus ~= nil then
        for i, unit in ipairs(not live and seen or {}) do lines[i] = { unit = unit, qty = 0, state = "old" } end
    elseif type(p) == "table" and type(p.ladder) == "table" then
        for _, level in ipairs(p.ladder) do
            lines[#lines + 1] = { unit = level[1], qty = level[2], state = live and p.kind ~= "i" and "level" or "old" }
        end
        for unit, n in pairs(type(p.ownLevels) == "table" and p.ownLevels or {}) do
            lines[#lines + 1] = { unit = unit, qty = n, state = "own" }
        end
        table_sort(lines, function(a, b)
            if a.unit ~= b.unit then return a.unit < b.unit end
            return (a.state == "own" and 1 or 0) < (b.state == "own" and 1 or 0)
        end)
    end
    local units, cost = 0, 0
    local takes, before = take and take.units or 0, 0
    for _, line in ipairs(lines) do -- the auction Buy tries again goes before cheaper ones
        if take and take.first and line.auctionID == take.first then line.mark, takes = 1, takes - 1 end
    end
    for _, line in ipairs(lines) do
        if line.state ~= "own" and line.state ~= "loading" and not line.ghost then
            units = units + line.qty
            cost = cost + line.qty * line.unit
            local left = line.qty - (line.mark or 0) -- (a line can be several identical auctions)
            if line.loading then left = 0 end
            if before < takes and left > 0 and line.state ~= "unsure" then line.mark = (line.mark or 0) + math_min(left, takes - before) end
            before = before + left
        end
        line.sum, line.cost = units, cost
    end
    for i = #lines, 1, -1 do
        local after = lines[i + 1]
        lines[i].upto = after and after.unit == lines[i].unit and after.upto or lines[i].sum
    end
    if others > 0 then lines[#lines + 1] = { state = "others", n = others } end
    return lines
end

-- The auctions without a buyout of a search's answer (FRV-735) after the lines of the priced ones: no sum counts them, those
-- of other variants join the last line's number
local function BidLines(lines, p, key, bonus)
    local others = lines[#lines] and lines[#lines].state == "others" and table.remove(lines) or { state = "others", n = 0 }
    for _, e in ipairs(type(p) == "table" and type(p.bids) == "table" and p.bids or {}) do
        local of = e.bonus or FM.ListingBonus(e)
        local loading = FM.ListingLoads(e) or nil
        if bonus ~= nil and of ~= bonus and not (e.own and of == nil or loading) then
            others.n = others.n + e.qty
        else
            local how = not e.own and FM.AuctionTried(e.auctionID) or nil
            lines[#lines + 1] = { bidOnly = true, qty = e.qty, left = e.left, link = e.link, name = Name(key), auctionID = e.auctionID,
                minBid = e.minBid, myBid = e.myBid, tried = how, loading = loading,
                state = e.own and "own" or loading and bonus ~= nil and "loading" or how and how ~= "again" and "unsure"
                    or e.auctionID and e.minBid and "bid" or "old" }
        end
    end
    if others.n > 0 then lines[#lines + 1] = others end
end

-- The snapshot's prices of a variant's row, cheapest first: what it saw of that variant, else the row's own price
function FM.BuySnapshotPrices(row)
    local prices = {}
    for _, g in ipairs(FM.HouseListings(row.key) or {}) do
        if g.bonus == row.bonus then prices[#prices + 1] = g.buyout end
    end
    if not prices[1] then prices[1] = row.cheapest end
    table_sort(prices)
    return prices
end

local function SelectedRow()
    if not U.selected then return nil end
    for _, row in ipairs(U.rows) do
        if row.id == U.selected then return row end
    end
    return nil
end

-- Who sells or teaches the recipe of a pattern's row for less than it costs here (FRV-1333), "Gina MacGregor (Westfall)
-- sells it for 4s 0c"; nil when nobody does
function FM.BuyCheaperText(row)
    local other = row and row.cheaper
    if not other or IsNumber(row.cheapest) and row.cheapest <= other.price then return nil end
    local cost = (other.approx and "~" or "") .. Money(other.price)
    return ORANGE .. other.who .. "|r " .. (other.costs and other.costs .. " (" .. cost .. ")" or cost)
end

---------------------------------------------------------------- tooltip

local function Line(tip, label, value)
    tip:AddLine(LABEL .. label .. ":|r  " .. (value or ""), 1, 1, 1, true)
end

-- The row tooltip's lines (also a sticky window's)
-- (above: under the item's own tooltip, which has its name)
function FM.BuyTooltipLines(tip, row, above)
    if not above then tip:AddLine(QualityName(row.key, row.name)) end
    if row.groupTitle and not row.saved and row.group ~= "favs" and row.group ~= "watch" and row.group ~= "search" then
        if above then tip:AddLine(" ") end
        tip:AddLine(GREY .. row.groupTitle .. "|r", 1, 1, 1, true)
    end
    local cheaper = FM.BuyCheaperText(row)
    if cheaper then tip:AddLine(cheaper, 1, 1, 1, true) end
    -- Need, Up to and Listed are the columns' (FRV-551): the tooltip holds what no column shows
    tip:AddLine(" ")
    tip:AddLine(HEAD .. "Market|r")
    local p = row.p or PriceOf(row.key, row.bonus)
    local ladder = Ladder(p, row.bonus)
    if ladder and ladder[1] then
        local parts = {}
        for i = 1, math_min(4, #ladder) do parts[#parts + 1] = Money(ladder[i][1]) .. " x" .. Count(ladder[i][2]) end
        Line(tip, "Others now", table.concat(parts, ", ") .. (#ladder > 4 and (GREY .. " ...|r") or ""))
    elseif p and p.browse then
        Line(tip, "Cheapest", Money(p.min) .. GREY .. "  (a browse search's, yours included)|r")
    else
        Line(tip, "Others now", GREY .. (row.live and "none listed" or "not seen") .. "|r")
    end
    if p and IsNumber(p.own) and p.own > 0 then Line(tip, "Yours", Count(p.own)) end
    if ladder and IsNumber(row.upTo) then
        local under = 0
        for _, level in ipairs(ladder) do
            if level[1] <= row.upTo then under = under + level[2] end
        end
        Line(tip, "At or under Up to", Count(under) .. (MoreListed(p, row.upTo) and "+" or "") .. GREY .. " units of others|r")
    end
    tip:AddLine(GREY .. (row.at and ("Prices of a search " .. FM.FormatAge(FM.Now() - row.at) .. " ago" .. (row.old and ": " .. FM.OLD_LIST_TEXT[row.old] or "") .. ".")
        or (p and p.browse and "Prices of a browse search" or "Prices of the latest snapshot")
            .. ", not checked live. Select the row, or use Check all.") .. "|r", 1, 1, 1, true)
end

-- The hints at the bottom of the hover tooltip, each from the help source (FM.GuideHint)
function FM.BuyHints(tip, row, tab)
    local r, g, b = 0.4, 0.75, 1
    FM.HintLine(tip, FM.GuideHint("buy.select", nil, row, tab), r, g, b)
    FM.HintLine(tip, FM.GuideHint("row.link", nil, row, tab), r, g, b)
    FM.RowCommonHints(tip, row, r, g, b, tab)
    FM.HintLine(tip, FM.GuideHint("row.menu", "menu", nil, tab), r, g, b)
end

-- The text of an empty list: why the list shown has no row
function FM.BuyEmptyText()
    local id = ListId()
    local leftOnly = Settings().buyLeftOnly ~= false
    local groups = FM.BuyGroups(id, SearchText())
    if groups[1] and leftOnly then
        return "Everything this list buys is bought: uncheck \"Only what is left to buy\" to see it."
    end
    if id == "plan" then return "The plan buys nothing at the AH: its picks need vendor materials, your bags, or there is no pick yet (Picks)." end
    if id == "flips" then return "No AH flip on the Flip tab right now." end
    if id == "disenchant" then
        local reads, scan = FM.BuyDisenchantReads()
        if not scan then return "No scan of the Auction House yet: the list shows what a deep scan finds." end
        return reads and "Reading the gear of the latest scan..." or "No green or blue gear is listed for less than its materials sell for."
    end
    if id == "favs" then return "No favorites yet: right-click a row in any tab > Add to Favorites." end
    if id == "watch" then return "No price watches yet: right-click a row in any tab > Watch item price..." end
    if id == "selection" then return "Nothing sent here yet: click a row in any tab, or right-click it > Show on Buying tab." end
    if id ~= "search" then return "Nothing on this list yet: right-click a row in any tab > Add to list." end
    local text = SearchText()
    if WholeShown() then
        local _, reads = FM.BuyAllItems()
        return reads and "Reading the prices of the latest scan..."
            or "No scan of the Auction House yet. Type an item's name in the search box or choose a category: Search or Enter asks the Auction House."
    end
    local state = FM.BuyBrowseState(text)
    if state == "asked" then return "The Auction House is asked..." end
    if state == "failed" then return "The AH did not answer: press Search again." end
    if state then return "Nothing on the Auction House matches this search." end
    local filter = FM.BuyFilter()
    if text == "" and not filter.path then
        return "Type an item's name in the search box, or choose a category, then Search: levels and Filter alone do not ask the Auction House."
    end
    if FM.BuyNarrow(filter) then return "Press Search to ask the Auction House." end
    return string_format("No item named like \"%s\" yet.", text) .. (FM.ahOpen and " Press Search to ask the Auction House." or "")
end

-- The footer's count on All items of an AH answer: "120 items, more on scrolling", and of a narrowed one that came
-- whole "All 342 items"; nil: as on every list
function FM.BuyFooterCount(count)
    if ListId() ~= "search" or WholeShown() then return nil end
    local state = FM.BuyBrowseState(SearchText())
    local items = Count(count) .. (count == 1 and " item" or " items")
    if state == "more" then return items .. ", more on scrolling" end
    if state == "failed" then return items .. ". The AH did not answer: press Search again." end
    if state == "all" and count > 1 and FM.BuyBrowseNarrow() then return "All " .. items end
    return nil
end

-- "  ·  12 of 20 checked live" at the AH (the footer, ui/table/Layout.lua), and what Check all waits for
function FM.BuyFooterNote()
    if not FM.ahOpen then return "  ·  prices from the latest snapshot until the AH opens" end
    local live = 0
    for _, row in ipairs(U.rows) do
        if row.live then live = live + 1 end
    end
    if WholeShown() then return "  ·  prices of the latest scan, " .. Count(live) .. " checked live" end
    return string_format("  ·  %d of %d checked live", live, #U.rows) .. (U.all and U.all.waits and "  ·  " .. U.all.waits or "")
end

-- Handed on to the files after this one
BP.InCombat, BP.FirstCheck, BP.Form, BP.FollowAnswer, BP.UpTo = InCombat, FirstCheck, Form, FollowAnswer, UpTo
BP.Share, BP.BidLines, BP.SelectedRow = Share, BidLines, SelectedRow

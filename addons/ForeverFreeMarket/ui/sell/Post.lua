local _, FM = ...

-- What Selling's Post does now and why (PostState): the bar's form of the selected row, the check of its price, the guards
-- (what the files of ui/sell/ share: the first of these, Rows.lua)

local type = type
local ipairs = ipairs
local pcall = pcall
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format

local SP = FM.SellParts
local ORANGE, CUT, ARM_WAIT, LOW_SHARE, SINGLE_FLOOR, MOVED_WAIT, S = SP.ORANGE, SP.CUT, SP.ARM_WAIT, SP.LOW_SHARE, SP.SINGLE_FLOOR, SP.MOVED_WAIT, SP.S
local IsNumber, VendorPays, Gold, Holdings, Held, Stack, Location = SP.IsNumber, SP.VendorPays, SP.Gold, SP.Holdings, SP.Held, SP.Stack, SP.Location
local WHITE, YELLOW = SP.WHITE, SP.HEAD -- (the game's own yellow, as the column headings)
local Kind, AskedSince, Deposit, ProfitOf, Row, HouseOwn, EstimateWhy, WhyLine = SP.Kind, SP.AskedSince, SP.Deposit, SP.ProfitOf, SP.Row, SP.HouseOwn, SP.EstimateWhy, SP.WhyLine

---------------------------------------------------------------- the post bar

local function RowOf(id)
    local h = Held(id)
    return h and Row(h, HouseOwn) or nil
end

-- Whether a bag location still holds the item of key, with at least units at the AH (review round 4 of PR 100: an
-- ItemLocation is only a bag and a slot, so a bag sorted or a stack moved while Confirm waits must not post another
-- item): C_Item.DoesItemExist, C_Item.GetItemID, GetAvailablePostCount
-- The link of the item in a bag slot now (C_Container.GetContainerItemInfo, as the bags are read), nil without one
local function SlotLink(bag, slot)
    if not (C_Container and C_Container.GetContainerItemInfo and bag and slot) then return nil end
    local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
    local link = ok and type(info) == "table" and info.hyperlink or nil
    if type(link) ~= "string" or FM.IsSecret(link) then return nil end
    return link
end

-- Two links of one variant: the same "of the ..." (FM.LinkBonus), else (a name not loaded) the same link
local function SameVariant(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    local va, vb = FM.LinkBonus(a), FM.LinkBonus(b)
    if va and vb then return va == vb end
    return a == b
end

-- link, bag, slot: for an item with variants the stack its price was typed for, which the slot must still hold (review
-- round 6 of PR 100: another variant of the same item in the slot must not go at that price)
local function Holds(loc, key, units, link, bag, slot)
    if not (loc and C_Item and C_Item.DoesItemExist and C_Item.GetItemID) then return false end
    local okExists, exists = pcall(C_Item.DoesItemExist, loc)
    if not (okExists and exists == true) then return false end
    local okID, id = pcall(C_Item.GetItemID, loc)
    if not (okID and IsNumber(id) and id == FM.ItemIDFromKey(key)) then return false end
    if link and not SameVariant(SlotLink(bag, slot), link) then return false end
    local ah = C_AuctionHouse
    if units and ah and ah.GetAvailablePostCount then
        local okCount, count = pcall(ah.GetAvailablePostCount, loc)
        if okCount and IsNumber(count) and count < units then return false end
    end
    return true
end

-- The units the post may take: the AH's count for the item at the AH (GetAvailablePostCount), else your bags', less those
-- of a post on its way
local function MaxUnits(id, loc)
    local h = Held(id)
    local n = h and h.units or 0
    local ah = C_AuctionHouse
    if FM.ahOpen and loc and ah and ah.GetAvailablePostCount then
        local ok, count = pcall(ah.GetAvailablePostCount, loc)
        if ok and IsNumber(count) and count > 0 then n = count end
    end
    return math_max(0, n - FM.SellOnWay(id))
end

-- Whether the bar has a Bid box for an item of this kind ("i": sold per auction; FRV-810, Settings > Marketplace)
local function TakesBid(kind)
    return kind == "i" and FM.GetSettings().tableSellBid == true
end

-- The check of the selected row's price that has no answer yet, nil without one (FRV-933). over: it failed or took too long,
-- Post waits no longer; a late answer still sets the price
local function OpenCheck()
    local c = S.check
    local h = c and c.id == S.selected and Held(c.id)
    if not h then
        S.check = nil
        return nil
    end
    local live, at = FM.LiveAnswer(c.key, h.variants and h.bonus or nil, AskedSince(c.key))
    local ended = not c.page and FM.SearchRequestEnded and FM.SearchRequestEnded(c.key, "sell", c.bonus)
    if live and at >= c.t and (live ~= c.old or at ~= c.oldAt) or ended and (ended.how == "answered" or ended.how == "empty") then
        S.check = nil
        return nil
    end
    if InCombatLockdown and InCombatLockdown() then c.at = GetTime() end -- (the search goes out after the fight)
    c.over = GetTime() - c.at >= FM.CHECK_WAIT
        or not c.page and FM.SearchRequestFailed ~= nil and FM.SearchRequestFailed(c.key, "sell", c.bonus) or false
    return c
end

-- A check of a row starts now; page: Blizzard's Sell page asks for it
local function StartCheck(id, key, bonus, page)
    local old, oldAt = FM.LiveAnswer(key, bonus, AskedSince(key))
    S.check = { id = id, key = key, bonus = bonus, page = page, at = GetTime(), t = FM.Now(), old = old, oldAt = oldAt }
    if S.form and S.form.id == id then S.form.fixed = nil end
end

-- The units of a row Post takes by default, at most `most`: all but those on their way (all of them on their way: Post is
-- off, and the box keeps the row's)
local function FreeUnits(row, most)
    local free = most and row.units - FM.SellOnWay(row.id) or math_min(row.units, MaxUnits(row.id, Location(row.id)))
    return free > 0 and free or row.units
end

-- The form of the selected row: all units, List at, its length; a price set (priceSet: typed, which typed tells, or a click
-- on a listing), a length chosen (lengthSet) and a starting bid typed (bid, nil: none) keep until another row. The price and the length follow the row until its check is
-- answered, then they stay (FRV-933); a price not set is the one of the form's length, by the row's prices of then (form.listing,
-- FM.SellListing's; none = why the rule has none for that length and the price is the stand-in, FRV-1313)
local function FillForm(row)
    local form = S.form
    local length = FM.GetSettings().tableSellLength
    if not (form and form.id == row.id) then
        -- all units by default, at the AH as many as the first stack's post can take
        form = { id = row.id, key = row.key, units = FreeUnits(row), duration = row.duration }
        S.form = form
    elseif form.length ~= length then
        form.duration, form.lengthSet, S.armed = row.duration, nil, nil -- "Selling tab length" changed since (FRV-599): the new one
        if S.shown then S.shown.duration = row.duration end -- your own change: Post does not wait for a look at it
    elseif not form.lengthSet and not form.fixed and form.duration ~= row.duration then
        form.duration, S.armed = row.duration, nil -- the row's moved, with its price (FRV-828)
    end
    form.length = length
    -- a post waiting for its Confirm: the bar shows exactly that post (review round 2 of PR 100: a new price or a change of
    -- the bags must not move it)
    local pending = S.confirm
    if pending and pending.id == row.id then
        form.units, form.price, form.duration, form.bid = pending.units, pending.price, pending.duration, pending.bid
        return form
    end
    -- a variant whose name is not loaded: the price belongs to the stack it was typed for; another one first (bags sorted,
    -- the stack posted) starts the form again (review round 6 of PR 100)
    local first = row.variants and Stack(row) or nil
    if first and not (form.link and SameVariant(first.link, form.link)) then
        form.link, form.price, form.priceSet, form.typed, form.bid, form.fixed = first.link, nil, nil, nil, nil, nil
        form.units = FreeUnits(row)
        S.armed = nil
    end
    form.units = math_min(form.units or row.units, FreeUnits(row, row.units))
    if not form.fixed then
        form.listing = row.listing
        form.estimate = row.estimate and EstimateWhy(row) or nil -- (of this price, whatever the row's becomes)
        form.at = row.at
        form.fixed = OpenCheck() == nil
    end
    form.none = nil
    if not form.priceSet then form.price, form.none = FM.SellPriceFor(form.listing, form.duration) end
    return form
end

-- How old the bar's price is, of a check or of the latest snapshot; nil without either
local function PriceAge(form)
    local last = FM.HouseGear(form.key)
    local at = form.at or last and last.t
    if not IsNumber(at) then return nil end
    local age = math_max(0, FM.Now() - at)
    return age < 60 and string_format("%ds", math_floor(age)) or FM.FormatAge(age)
end

local Note = FM.SellNote -- (the bar's message: ui/sell/Sent.lua)

-- A Confirm whose stack is no longer where it was is dropped; the bar says so and Post starts over
local function ConfirmStillHolds()
    local c = S.confirm
    if not c or Holds(c.args[1], c.key, c.units, c.link, c.bag, c.slot) then return true end
    S.confirm = nil
    Note("Your bags changed while Confirm waited: nothing was posted, post it again.", ORANGE)
    return false
end

-- The AH's throttle is not free: a post would be kept by the client, or lost
local function Busy()
    local ah = C_AuctionHouse
    return ah ~= nil and ah.IsThrottledMessageSystemReady ~= nil and not ah.IsThrottledMessageSystemReady()
end

-- The button asks something else from now on (what: its price or length moved): it takes no click for a moment
local function Turn(what)
    S.movedAt, S.moved = GetTime(), what
    if C_Timer and C_Timer.After then C_Timer.After(MOVED_WAIT, function() FM.SellUpdateBar() end) end
end
local function Turned()
    return S.movedAt ~= nil and GetTime() - S.movedAt < MOVED_WAIT
end

-- What the AH asks to confirm: the text of Blizzard's own popup, which ours takes the place of
local function ConfirmText()
    local text = _G.CONFIRM_AUCTION_POSTING_TEXT
    if type(text) ~= "string" or FM.IsSecret(text) or text == "" then return "The AH asks to confirm this post: click Confirm." end
    return "The AH warns: " .. text:gsub("%s+", " ") .. " Confirm posts it."
end

local BUSY = "The AH is busy (its throttle): a moment."

-- What units bring at a price after the AH's cut (You get), nil without a price
local function TakeOf(units, price)
    return IsNumber(price) and price > 0 and math_floor(price * units * (1 - CUT)) or nil
end

-- Why the bar's price is not posted by one click (FRV-1232), nil when it is: the AddOn filled it in, nobody typed it, and
-- the units would bring less than they cost you (the bar's Profit is red), or, when they cost nothing or it is not known, it
-- is under half of the item's usual price. Also when only the units that cost gold cost more than it brings, the reason a
-- stand-in has then (form.none = "cost"): the others make the whole a profit, those go at a loss (FRV-1313). { line = under the bar, tip = the button's tooltip, ask = the window's words }
local function Doubt(row, form)
    if form.typed or FM.GetSettings().tableSellCheck == false then return nil end
    local units, price = form.units, form.price
    local profit, known, gold = ProfitOf(form.key, units, TakeOf(units, price))
    if profit and profit < 0 then
        local each, lose = math_floor(gold / known + 0.5), FM.FormatMoney(-profit)
        local cost = FM.FormatMoney(each) .. " each"
        -- (the 5% cut alone can make the loss; and only some of the units may have a known cost)
        local cut = price >= each and "After the 5% cut this price" or "This price"
        local some = known < units - 0.0005
            and string_format("the %s of %s units whose cost is known", FM.FormatCount(math_floor(known + 0.5)), FM.FormatCount(units)) or nil
        return { line = (price >= each and "After the 5% cut under" or "Under") .. " what it cost you (" .. cost .. ").",
            tip = string_format("%s is less than the item cost you: at %s%s you lose %s%s.", cut, FM.FormatMoney(price),
                units > 1 and " each" or "", lose, some and (" on " .. some) or ""),
            ask = some and string_format("For %s you paid %s, you lose %s on them.", some, cost, lose)
                or string_format("It cost you %s, you lose %s.", cost, lose) }
    end
    if form.none == "cost" then
        local cost, brings = FM.FormatMoney(math_floor(form.listing.cost + 0.5)), FM.FormatMoney(math_floor(price * (1 - CUT) + 0.5))
        return { line = WhyLine(form.listing, "cost", price, form.duration),
            tip = string_format("This price brings %s each after the 5%% cut, less than the units you paid for cost you (%s each).", brings, cost),
            ask = string_format("The units you paid for cost you %s each, this price brings %s.", cost, brings) }
    end
    if (gold or 0) < 0.5 and IsNumber(row.usual) and price < LOW_SHARE * row.usual then
        local text = "This is under half of its usual price (" .. FM.FormatMoney(row.usual) .. ")."
        return { line = text, tip = text, ask = text }
    end
    return nil
end

-- What a post of the bar's row would be now, nil without a row or its stack: what the window of Check price shows (Ask.lua),
-- and what your yes there is for
local function Offer()
    local form, held = S.form, Held(S.selected)
    local stack = held and Stack(held)
    if not (form and stack and form.id == held.id) then return nil end
    return { id = held.id, key = held.key, units = form.units, price = form.price, duration = form.duration,
        bid = TakesBid(Kind(held.key, Location(held.id))) and form.bid or nil,
        bag = stack.bag, slot = stack.slot, link = held.variants and form.link or nil }
end

local OFFER = { "id", "units", "price", "duration", "bid", "bag", "slot", "link" }
local function SameOffer(a, b)
    if not (a and b) then return false end
    for _, field in ipairs(OFFER) do
        if a[field] ~= b[field] then return false end
    end
    return true
end

-- The button's label and the line beside it while it waits to post what you said yes to (S.yes, FRV-1326)
local function YesTexts(yes)
    local label = "Post at " .. FM.FormatMoney(yes.price)
    return label, (yes.blocked and "The game blocked that click: click " or "Now click ") .. label .. "."
end

-- What the button does now and why: kind = "post", "confirm", "armed" (the second click of a low price), "check" (only a
-- right-click asks to post at this price: Doubt; "post" once you said yes to it there and the bar has to post it), "off"; text = its label; why = the line under it, nil: how old the price is;
-- doubt = Doubt's texts for "check"; color = that line's by what it means (FRV-1257): yellow why the button is off and you can
-- do something about it, white what is over in a moment, orange a warning, nil (grey) without a why
local function PostState()
    Holdings() -- (the selected row's id follows a new reading of the bags)
    local id = S.selected
    local row = RowOf(id)
    if not row then return "off", "Post", "Select a row to post it.", YELLOW end
    local key = row.key
    if not FM.ahOpen then return "off", "Post", "Open the Auction House to post.", YELLOW end
    local fighting = InCombatLockdown and InCombatLockdown()
    if not fighting and S.confirm and S.confirm.id == id then
        if Busy() then return "off", "Confirm", BUSY .. " " .. ConfirmText(), ORANGE end
        return Turned() and "off" or "confirm", "Confirm", ConfirmText(), ORANGE
    end
    local pause = FM.SellPostPause(S.sentAt)
    if pause then return "off", "Post", pause, WHITE end
    local form = FillForm(row)
    if S.yes and not SameOffer(Offer(), S.yes) then S.yes = nil end -- (your yes was for another post)
    local check = OpenCheck()
    -- a late answer changed the price or the length the button offered: a click meant for the old one posts nothing
    local shown = S.shown
    local moved = shown and shown.id == id and (shown.price ~= form.price and not form.priceSet and "price"
        or shown.duration ~= form.duration and not form.lengthSet and "length")
    if moved then
        S.shown = nil
        Turn(moved)
    end
    -- the one check of this row's price
    if check and not check.over then
        return "off", "Post", not check.page and FM.SearchRequestText and FM.SearchRequestText(key, "sell", check.bonus)
            or "Checking the price at the AH...", WHITE
    end
    if fighting then return "off", "Post", "Not in combat: posting waits for its end.", WHITE end
    if Busy() then return "off", "Post", BUSY, WHITE end
    if S.moved and Turned() then return "off", "Post", "The " .. S.moved .. " just changed: look at it.", WHITE end
    local units, price, duration = form.units or 0, form.price or 0, form.duration
    local loc = Location(id)
    local kind = Kind(key, loc)
    if not kind then return "off", "Post", "The item's data is not loaded yet: a moment.", WHITE end
    local max = MaxUnits(id, loc)
    if max < 1 and FM.SellOnWay(id) > 0 then return "off", "Post", "Its units are on their way to the AH.", WHITE end
    if units < 1 or units > max then return "off", "Post", string_format("Units: 1 to %s.", FM.FormatCount(max)), YELLOW end
    if price < 1 then
        return "off", "Post", check and "The AH did not answer: type a price." or "Type a price.", YELLOW
    end
    if kind == "i" and price < SINGLE_FLOOR then
        return "off", "Post", "An item that does not stack needs at least 1s: the AH drops a cheaper post.", YELLOW
    end
    local bid = TakesBid(kind) and form.bid or nil
    if bid and bid < 1 then return "off", "Post", "Bid: at least 1c, or empty.", YELLOW end
    if bid and bid >= price then return "off", "Post", "Bid: less than the price.", YELLOW end
    local vendor = VendorPays(key)
    if vendor and price * (1 - CUT) < vendor then
        return "off", "Post", "A vendor pays more: " .. FM.FormatMoney(vendor) .. " per unit after the 5% cut.", YELLOW
    end
    local deposit = Deposit(key, units, duration, kind, loc)
    local gold = Gold()
    if deposit and gold and deposit > gold then return "off", "Post", "Not enough gold for the deposit (" .. FM.FormatMoney(deposit) .. ").", YELLOW end
    local doubt = Doubt(row, form)
    local yes = S.yes
    if yes and doubt and yes.ask == doubt.ask then
        local label, line = YesTexts(yes)
        return Turned() and "off" or "post", label, line, ORANGE
    end
    S.yes = nil -- (what the units cost you changed, or nothing is left to ask)
    if doubt then return "check", "Check price", doubt.line, ORANGE, doubt end
    local cheapest = row.cheapest
    local armed = S.armed
    armed = armed and armed.id == id and armed.price == price and armed.units == units and armed.duration == duration and armed.bid == bid
        and GetTime() - armed.at < ARM_WAIT
    if IsNumber(cheapest) and price < LOW_SHARE * cheapest then
        if armed then
            return Turned() and "off" or "post", "Post at " .. FM.FormatMoney(price) .. "?", "Under half the cheapest listing (" .. FM.FormatMoney(cheapest) .. "): click again to post.", ORANGE
        end
        return "armed", "Post", "Under half the cheapest listing (" .. FM.FormatMoney(cheapest) .. "): Post asks once more.", ORANGE
    end
    if form.estimate and not form.priceSet then
        -- a guess is not posted by one click (review round 1 of PR 279); a price you typed is yours
        if armed then
            return Turned() and "off" or "post", "Post at " .. FM.FormatMoney(price) .. "?", "An estimate from the other variants: click again to post.", ORANGE
        end
        return "armed", "Post", form.estimate .. ": an estimate, Post asks once more.", ORANGE
    end
    if check then
        local old = PriceAge(form)
        return "post", "Post", "The AH did not answer" .. (old and ": this price is " .. old .. " old." or "."), ORANGE
    end
    -- the price rule has none for this length, the price is the stand-in: posted by one click, with the reason beside it
    if form.none then return "post", "Post", WhyLine(form.listing, form.none, price, duration), ORANGE end
    return "post", "Post", nil
end
FM.SellPostState = PostState -- for the tests

-- What the bar's Deposit, You get and Profit show for a form (FRV-731): the values of the units, price and length in it, by
-- the columns' own rules, so the defaults give the row's numbers
local function BarNumbers(form, kind, loc)
    local units, price = form.units or 0, form.price
    if units < 1 then return nil, nil, nil end
    local get = TakeOf(units, price)
    local profit = ProfitOf(form.key, units, get)
    return Deposit(form.key, units, form.duration, kind, loc), get, profit
end
FM.SellBarNumbers = BarNumbers -- for the tests

-- Handed on to the files after this one
SP.RowOf, SP.TakesBid, SP.FillForm, SP.PriceAge, SP.PostState, SP.BarNumbers, SP.Holds = RowOf, TakesBid, FillForm, PriceAge, PostState, BarNumbers, Holds
SP.MaxUnits, SP.StartCheck, SP.Note, SP.ConfirmStillHolds, SP.BUSY, SP.Turn = MaxUnits, StartCheck, Note, ConfirmStillHolds, BUSY, Turn
SP.Offer, SP.SameOffer, SP.YesTexts = Offer, SameOffer, YesTexts

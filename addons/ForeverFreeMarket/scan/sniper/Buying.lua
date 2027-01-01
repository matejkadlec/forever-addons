local addonName, FM = ...

-- A purchase from the click to the server's answer: the hit it takes, the check of the quote, the confirm, failures and the
-- logs, the calls the game blocks; and the mouse wheel, whose steps are the clicks
local SN = FM.SniperScan

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local math_floor = math.floor
local math_min = math.min
local string_format = string.format
local string_find = string.find
local table_concat = table.concat
local table_remove = table.remove

local BOUGHT_SHOW, QUOTE_TIMEOUT, QUOTE_HOLD = SN.BOUGHT_SHOW, SN.QUOTE_TIMEOUT, SN.QUOTE_HOLD
local CLICK_QUOTE_TIMEOUT, CONFIRM_TIMEOUT = SN.CLICK_QUOTE_TIMEOUT, SN.CONFIRM_TIMEOUT
local MAX_UNANSWERED, MAX_NO_QUOTE, PAIR_GAP = SN.MAX_UNANSWERED, SN.MAX_NO_QUOTE, SN.PAIR_GAP
local TIMES_MAX, SINCE_MAX, BETWEEN_MAX, BUTTON_NAME = SN.TIMES_MAX, SN.SINCE_MAX, SN.BETWEEN_MAX, SN.BUTTON_NAME
local WHY, RESULT, REFUSED, IS_BUSY, S, Refresh = SN.WHY, SN.RESULT, SN.REFUSED, SN.IS_BUSY, SN.S, SN.Refresh
local Name, ChatLine, SniperSound, IsNumber, AddLine = SN.Name, SN.ChatLine, SN.SniperSound, SN.IsNumber, SN.AddLine
local LogLine, LogNumber, Left, Paused, NeedsUnits = SN.LogLine, SN.LogNumber, SN.Left, SN.Paused, SN.NeedsUnits
local WatchFollows = SN.WatchFollows
local Priced = SN.Priced
local Budget, Room, Reserve, Release, CountUnits = SN.Budget, SN.Room, SN.Reserve, SN.Release, SN.CountUnits
local UncountUnits = SN.UncountUnits
local BlizzardBuying, HoldReason, AHObjects, Fresh = SN.BlizzardBuying, SN.HoldReason, SN.AHObjects, SN.Fresh
local RowsText, SizeHit, NoteBought, Offered = SN.RowsText, SN.SizeHit, SN.NoteBought, SN.Offered
local ReadyHit = SN.ReadyHit

---------------------------------------------------------------- buying

local CatcherBlocked -- defined below
local ButtonBlocked -- defined below

-- The newest hit that is still fresh (not of an item that waits for its max units, FRV-506)
local function NewestHit()
    local best
    for _, hit in pairs(S.hits) do
        if Fresh(hit) and not NeedsUnits(hit.key) and (not best or hit.t > best.t) then best = hit end
    end
    return best
end

-- The hit of one item while it is still fresh (a row's Buy button); none while the item waits for its max units (FRV-506:
-- the requirement switched on after its hit was found)
local function FreshHit(key)
    local hit = S.hits[key]
    if hit and Fresh(hit) and not NeedsUnits(key) then return hit end
    return nil
end

-- Every check before gold leaves: a real quote, this purchase's (its unit price is its total divided by the units asked,
-- rounded down), not above the cap of these units (FRV-612: any mix of the offers shown at your price, a cheaper one
-- too) unless all its units cost one price at or under yours (FRV-620: the AH's list can lag behind what the server
-- sells; a total that is no multiple of the units mixes prices, and a unit of it may cost more than yours), unit price
-- and average not above your price (the one the hit was made at, FRV-927), not more units than the item still has to buy at
-- that price, the same budget as when the hit was found, inside it and inside your gold. No side effects: Confirm asks again
local function QuoteOK(buy, total, unit)
    if not IsNumber(total) or total <= 0 or not IsNumber(unit) or unit <= 0 then
        return false, WHY.noValid
    end
    if math_floor(total / buy.qty) ~= math_floor(unit) then return false, WHY.stray end
    local limit = buy.price
    if total > buy.cap and not (unit <= limit and total == unit * buy.qty) then return false, WHY.dearer end
    if BlizzardBuying() then return false, WHY.blizzard end
    if Paused(buy.key) then return false, WHY.paused end
    if NeedsUnits(buy.key) then return false, WHY.noUnits end
    if unit > limit or total > limit * buy.qty then return false, WHY.price end
    local left = Priced.LeftAt(buy.key, limit)
    if left and buy.qty > left then return false, WHY.left end
    if Budget(false) ~= buy.budget then return false, WHY.refreshed end
    if total > Room(buy.budget) then return false, WHY.budget end
    return true
end

-- Stop sniping until "Try again" in the window's banner (FRV-40), or the window or the AH is opened again (the game
-- blocks it, the server does not answer)
local function Halt(reason)
    S.halted = reason
    FM.PrintError("Failed to keep sniping: " .. reason .. ". Sniping stopped.")
    FM.SnipeStop()
end

-- A confirm of the sniper is running (the purchase log leaves it to the sniper, trade/Cost.lua, FRV-102)
function FM.SnipeConfirming()
    return S.calling == "confirm"
end

-- Run a purchase call; a blocked call reports while it runs (OnBlocked reads S.calling)
local function Call(which, fn, ...)
    S.calling = which
    local ok, err = pcall(fn, ...)
    S.calling = nil
    return ok, err
end

-- A quote that got dearer than the offers at your price (FRV-614): its total tells how many of the units asked are there
-- (FM.SnipeUnitsThere), the item's note keeps it, and a hit of those units is ready for the next wheel step. An answer
-- that came since the purchase started is the one it is read against; when every unit asked fits its rows, none is
-- proven gone: no note, the next wheel step asks for that answer's hit. Returns what the chat says of it, nil without
-- the item's answer
local function TooDear(buy)
    local key = buy.key
    local limit, pic = buy.price, S.picture[key]
    if not pic then return nil end
    local rows, shown = Offered(key, pic, limit)
    -- below: what the purchase could take; a row at your price the budget did not reach is one above, as for its cap
    -- (the reach is the one of the answer the purchase was made from, a newer one is split at your price)
    local reach = pic.t == buy.foundAt and buy.reach or limit
    local below, above = {}, {}
    for _, row in ipairs(rows) do
        local list = row[1] <= reach and below or above
        list[#list + 1] = row
    end
    for _, row in ipairs(pic.rows) do
        if row[1] > limit then above[#above + 1] = row end
    end
    local sure, maybe = FM.SnipeUnitsThere(buy.qty, buy.quote, below, above)
    local changed = sure + maybe >= buy.qty
    if not changed then FM.SnipeNoteQuote(key, shown, sure, maybe, limit) end
    local hit = ReadyHit(key)
    if changed then return "the offers changed meanwhile" .. (hit and ", the next wheel step asks again" or "") end
    local n = sure > 0 and sure or maybe
    if n <= 0 then return "the units at your price are gone" end
    local said
    if sure > 0 then
        said = string_format("only %s of the %s units %s%s still there at your price", FM.FormatCount(n),
            FM.FormatCount(buy.qty), n == 1 and "is" or "are", maybe > 0 and " surely" or "")
    else
        said = string_format("at most %s of the %s units may still be there at your price", FM.FormatCount(n), FM.FormatCount(buy.qty))
    end
    if not hit then return said end
    return said .. ", the next wheel step " .. (sure > 0 and "buys " or "tries ")
        .. (hit.qty < n and (FM.FormatCount(hit.qty) .. " of them") or n == 1 and "it" or "them")
end

-- The item's last purchase (what = "bought") or refusal (a key of WHY), for the answers after it (LogListed, FRV-716)
local function NoteDeal(buy, what)
    S.deal[buy.key] = { t = GetTime(), what = what, rows = buy.rows or {}, qty = what == "bought" and buy.qty or nil }
end

-- A purchase failed (FRV-373). The log gets a line every time; the chat only when the item's reason or offer (the units
-- and what the search showed for them) changed since its last failure, so a wheel step that meets the same refusal
-- says nothing new; a purchase that succeeds forgets it. Nothing pauses the item. A quote that got dearer tells what is
-- really there (TooDear); after a refusal of the server's (REFUSED) the item is searched first (FRV-615).
-- verb = "cancelled" (default) or "failed"
local function Failed(buy, why, verb)
    local key = buy.key
    local at = buy.quoteAt or GetTime()
    LogLine(table_concat({ LogNumber(time()), "f", key, LogNumber(buy.qty), LogNumber(buy.expected), LogNumber(buy.minUnit),
        LogNumber(buy.unit), LogNumber(buy.quote), buy.quoteAt and LogNumber((buy.quoteAt - buy.startAt) * 1000) or "",
        buy.foundAt and LogNumber(at - buy.foundAt, "%.1f") or "", RowsText(buy.rows), buy.search or "", why }, ","))
    local said = why == WHY.dearer and TooDear(buy) or why
    local f = S.fails[key]
    local same = f ~= nil and f.qty == buy.qty and f.expected == buy.expected and f.said == said
    if not same then
        S.fails[key] = { qty = buy.qty, expected = buy.expected, said = said }
        FM.Print("Snipe of " .. Name(key) .. " " .. (verb or "cancelled") .. ":", said)
    end
    if REFUSED[why] then
        S.hot[key], S.first = GetTime(), key
        NoteDeal(buy, RESULT[why])
    end
end

-- The milliseconds between two GetTime()s of a timing line, empty when one of them is missing
local function Ms(from, to)
    return from and to and LogNumber((to - from) * 1000 + 0.5) or ""
end

-- What the AH was asked and said until now (scan/AHTraffic.lua), for the timing log
local function Mark()
    return FM.AHTrafficMark and FM.AHTrafficMark() or nil
end

-- What went on at the AH between two marks (FRV-716): "requests;events"
local function Between(from, to)
    if not (FM.AHTrafficRequests and FM.AHTrafficEvents) then return nil end
    return FM.AHTrafficRequests(from, to) .. ";" .. FM.AHTrafficEvents(from, to)
end

-- An attempt ended (FRV-611): its line in R.snipe.times, once. result: a key of WHY, "bought", "noAnswer", "blocked",
-- "error" or "stopped"; answered: the server answered its confirm. Only reads, nothing is decided by it
local function Ended(buy, result, answered)
    if buy.ended then return end
    buy.ended = true
    local Events = FM.AHTrafficEvents
    -- a cancel ends it before its own call: what that sends and gets is the next attempt's between (FRV-716)
    local mark = buy.endMark or Mark()
    S.ended = { at = GetTime(), mark = mark }
    AddLine("times", TIMES_MAX, table_concat({ LogNumber(time()), "a", buy.key, LogNumber(buy.qty), LogNumber(buy.price),
        LogNumber(buy.expected), LogNumber(buy.cap), LogNumber(buy.unit), LogNumber(buy.quote), result, buy.from,
        Ms(buy.sent, buy.answeredAt), Ms(buy.answeredAt, buy.startAt), Ms(buy.startAt, buy.quoteAt),
        Ms(buy.quoteAt, buy.confirmAt), answered and Ms(buy.confirmAt, GetTime()) or "",
        Events and Events(buy.startMark, buy.quoteMark) or "", Events and Events(buy.confirmMark, mark) or "",
        FM.AHTrafficRequests and FM.AHTrafficRequests(buy.startMark, mark) or "", LogNumber(buy.sinceBought, "%.1f"),
        buy.between or "" }, ","))
end

-- The AH's own errors while sniping go into the logs next to the failures (FRV-373: "Internal auction error." on
-- Blizzard's browse list is AUCTION_HOUSE_BROWSE_FAILURE), into the timing log with the request before them (FRV-611)
local function LogAHError(what)
    if not S.active then return end
    local line = LogNumber(time()) .. ",e," .. what
    LogLine(line)
    local kind, age
    if FM.AHTrafficLast then kind, age = FM.AHTrafficLast() end
    AddLine("times", TIMES_MAX, line .. "," .. (kind or "") .. "," .. Ms(age and 0, age))
end

FM.On("AUCTION_HOUSE_BROWSE_FAILURE", function()
    LogAHError("browse")
end)

FM.On("AUCTION_HOUSE_SHOW_ERROR", function(err)
    LogAHError("error," .. LogNumber(err))
    if IsNumber(err) and err == IS_BUSY then AHObjects("busy") end
end)

-- reason: why, for the chat (once per item, reason and offer) and the log (Failed); nil cancels quietly (a change of
-- yours, sniping stopped; result then names it in the timing log, "stopped" when nil)
local function CancelBuy(reason, result)
    local buy = S.buy
    if not buy or buy.stage == "confirm" then return end -- once confirmed, only the server's answer ends it
    S.buy = nil
    -- its quote may still be on the way and would look like the quote of the next purchase (stray: the one that came was
    -- another purchase's)
    if not buy.quote or buy.stray then S.quoteHold = GetTime() + QUOTE_HOLD end
    local ah = C_AuctionHouse
    buy.endMark = Mark()
    if ah and ah.CancelCommoditiesPurchase then pcall(ah.CancelCommoditiesPurchase) end
    Ended(buy, result or RESULT[reason] or "stopped")
    if reason then Failed(buy, reason) end
    Refresh()
end

-- The purchase pending at the server is another caller's now (Blizzard's window, another AddOn): the sniper's own ends
-- without a confirm and without a cancel, which would be the other one's
local function LetGo(why)
    local buy = S.buy
    S.buy = nil
    if not buy.quote then S.quoteHold = GetTime() + QUOTE_HOLD end
    Ended(buy, RESULT[why])
    Failed(buy, why)
    Refresh()
end

-- Another caller started a commodity purchase (FRV-612): the sniper's own that waits for its quote or its confirm step
-- is over, and no new one starts until the server answered that start (HoldReason). A confirmed one waits for its answer
local function ForeignStart()
    local now = GetTime()
    if S.buy and S.buy.stage ~= "confirm" then LetGo(BlizzardBuying() and WHY.blizzard or WHY.other) end
    local f = S.foreign
    S.foreign = { n = (f and now - f.at < QUOTE_TIMEOUT and f.n or 0) + 1, at = now }
end

if FM.OnAHRequest then
    FM.OnAHRequest(function(_, call)
        if call == "StartCommoditiesPurchase" and S.calling ~= "start" then ForeignStart() end
    end)
end

-- One start of another caller has its answer, or never went out (the client dropped the Buying tab's: trade/Purchase.lua)
function FM.SnipeForeignOver()
    local f = S.foreign
    if not f then return end
    f.n = f.n - 1
    if f.n <= 0 then S.foreign = nil end
end

-- A quote (or "no price") came that is not the answer to the sniper's purchase: answers come in order, so it is the late
-- one of a cancelled purchase of its own first, then another caller's
local function StrayAnswer()
    if GetTime() < S.quoteHold then
        S.quoteHold = 0
        return
    end
    FM.SnipeForeignOver()
end

-- Click-confirm mode: the next wheel step confirms the quote
local function EnterClick(buy)
    buy.stage = "click"
    buy.t = GetTime()
    buy.confirmAt, buy.confirmMark = nil, nil -- a confirm the game blocked was none
    local id = buy.id
    C_Timer.After(CLICK_QUOTE_TIMEOUT, function()
        if S.buy and S.buy.id == id and S.buy.stage == "click" then CancelBuy(WHY.noStep) end
    end)
    Refresh()
end

local function Confirm(fromClick)
    local buy = S.buy
    if not buy then return end
    local ok, why = QuoteOK(buy, buy.quote, buy.unit)
    if not ok then
        CancelBuy(why)
        return
    end
    Reserve(buy.budget, buy.key, buy.quote, buy.qty)
    buy.reserved = buy.quote
    CountUnits(buy)
    buy.stage = "confirm"
    buy.clicked = fromClick
    buy.t = GetTime()
    buy.attempt = (buy.attempt or 0) + 1 -- a blocked confirm is tried again from a wheel step
    buy.confirmAt, buy.confirmMark = buy.t, Mark()
    local attempt = buy.attempt
    local called, err = Call("confirm", C_AuctionHouse.ConfirmCommoditiesPurchase, buy.itemID, buy.qty)
    if not called then
        UncountUnits(buy)
        Release(buy.budget, buy.key, buy.reserved, buy.qty)
        buy.stage = "quote"
        CancelBuy(nil, "error")
        FM.PrintError("Failed to buy " .. Name(buy.key) .. ": " .. tostring(err))
        return
    end
    local id = buy.id
    C_Timer.After(CONFIRM_TIMEOUT, function()
        local current = S.buy
        if current and current.id == id and current.stage == "confirm" and current.attempt == attempt then
            -- no answer: its gold stays counted, and its late answer must not be taken for the next purchase
            S.buy = nil
            current.orphanedAt = GetTime()
            S.orphans[#S.orphans + 1] = current
            Ended(current, "noAnswer")
            S.unanswered = S.unanswered + 1
            FM.PrintError(string_format("Failed to get the server's answer for %dx %s. Its %s stay counted in today's budget%s.",
                current.qty, Name(current.key), FM.FormatMoney(current.reserved or 0),
                current.counted ~= nil and ", its units as bought" or ""))
            if S.unanswered >= MAX_UNANSWERED then
                Halt("the server did not answer " .. S.unanswered .. " purchases in a row")
            end
            Refresh()
        end
    end)
    Refresh()
end

-- One wheel step or a row's Buy button (hardware events): confirm a waiting quote in click mode, else start buying
-- the newest hit; key (the Buy button, FRV-40): that item's hit only, and only its own waiting quote
function FM.SnipeBuyClick(key)
    if not S.active or S.halted or not FM.ahOpen or InCombatLockdown() then return end
    local ah = C_AuctionHouse
    if not (ah and ah.StartCommoditiesPurchase and ah.ConfirmCommoditiesPurchase) then return end
    local buy = S.buy
    if buy then
        if buy.stage == "click" and (key == nil or key == buy.key) then
            local left = ah.GetQuoteDurationRemaining and ah.GetQuoteDurationRemaining()
            if BlizzardBuying() then
                -- the pending purchase may be Blizzard's now: leave it alone
                LetGo(WHY.blizzard)
            elseif IsNumber(left) and left <= 0 then
                CancelBuy(WHY.expired)
            else
                Confirm(true)
            end
        end
        return
    end
    if HoldReason() then
        Refresh()
        return
    end
    local hit
    if key ~= nil then hit = FreshHit(key) else hit = NewestHit() end
    if not hit then return end
    local b = Budget(true)
    if not b then return end
    local room = Room(b)
    local left = Priced.LeftAt(hit.key, hit.limit)
    if hit.cap > room or (left and hit.qty > left) then
        -- found while more budget or units were left (another purchase came since): buy what still fits
        local qty, total, top, taken, cap, reach = SizeHit(hit.rows, hit.shown, room, left)
        if qty <= 0 then
            S.hits[hit.key] = nil
            Refresh()
            return
        end
        hit.qty, hit.total, hit.top, hit.rows, hit.cap, hit.reach = qty, total, top, taken, cap, reach
    end
    S.hits[hit.key] = nil -- a hit is used once
    S.buyId = S.buyId + 1
    local now = GetTime()
    -- cap = the most the quote may cost (FRV-612) unless all its units cost one price at or under yours (FRV-620), reach
    -- the dearest price it counts and possible for the note of a refused quote (FRV-614); rows, search, foundAt and
    -- startAt are for the log of a purchase that fails (FRV-373), rows for the units it took (FRV-613); price, from,
    -- sent, answeredAt, startMark, sinceBought and between for the timing log (FRV-611, FRV-716)
    buy = { id = S.buyId, key = hit.key, itemID = hit.itemID, qty = hit.qty, expected = hit.total, cap = hit.cap,
        reach = hit.reach, possible = hit.possible, stage = "quote", minUnit = hit.rows[1][1], t = now, budget = b,
        rows = hit.rows, search = hit.search, foundAt = hit.foundAt, startAt = now, sent = hit.sent, price = hit.limit,
        from = hit.from, answeredAt = hit.answeredAt, startMark = Mark() }
    local boughtAt = S.boughtAt[hit.key]
    if boughtAt and now - boughtAt <= SINCE_MAX then buy.sinceBought = now - boughtAt end
    local ended = S.ended
    if ended and now - ended.at <= BETWEEN_MAX then buy.between = Between(ended.mark, buy.startMark) end
    S.buy = buy
    local ok, err = Call("start", ah.StartCommoditiesPurchase, hit.itemID, hit.qty)
    if not ok then
        if S.buy == buy then S.buy = nil end
        Ended(buy, "error")
        FM.PrintError("Failed to buy " .. Name(hit.key) .. ": " .. tostring(err))
        Refresh()
        return
    end
    local id = buy.id
    C_Timer.After(QUOTE_TIMEOUT, function()
        if S.buy and S.buy.id == id and S.buy.stage == "quote" then
            CancelBuy(WHY.noQuote)
            S.noQuote = S.noQuote + 1
            if S.noQuote >= MAX_NO_QUOTE then Halt("the server sent no price for " .. S.noQuote .. " purchases in a row") end
        end
    end)
    Refresh()
end

-- A row's Buy (or Confirm) button (FRV-40): that row's hit through the same checks as a wheel step. A purchase call
-- the game blocks from it turns the buttons off (ButtonBlocked)
function FM.SnipeBuyRow(key)
    if S.buttonOff or type(key) ~= "string" then return end
    S.button = true
    local ok, err = pcall(FM.SnipeBuyClick, key)
    S.button = nil
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- The Buy buttons are off: the game blocked a purchase call from one this session
function FM.SnipeButtonsOff()
    return S.buttonOff == true
end

FM.On("COMMODITY_PRICE_UPDATED", function(unitPrice, totalPrice)
    local buy = S.buy
    if not buy or (buy.stage ~= "quote" and buy.stage ~= "click") then
        StrayAnswer() -- the late quote of a cancelled purchase or another caller's: the next purchase is safe
        return
    end
    if BlizzardBuying() then
        -- Blizzard's buy window opened meanwhile: this quote may be its own, leave it alone
        LetGo(WHY.blizzard)
        return
    end
    S.noQuote = 0
    local waited = not buy.quote
    buy.quote = totalPrice
    buy.unit = unitPrice
    buy.quoteAt = GetTime()
    buy.quoteMark = Mark()
    local ok, why = QuoteOK(buy, totalPrice, unitPrice)
    if not ok then
        buy.stray = waited and why == WHY.stray -- its own quote may still come (CancelBuy)
        CancelBuy(why)
        return
    end
    if buy.stage == "click" then
        Refresh() -- a newer quote that is still fine: the next wheel step confirms it
        return
    end
    if FM.GetSettings().snipeConfirmClick then
        -- the game wanted a click for confirming before: the next wheel step confirms
        EnterClick(buy)
        return
    end
    Confirm(false)
end)

FM.On("COMMODITY_PRICE_UNAVAILABLE", function()
    local buy = S.buy
    if not buy or buy.stage == "confirm" then
        StrayAnswer() -- the late answer of a cancelled purchase or another caller's
        return
    end
    buy.quote = buy.quote or 0 -- answered: nothing late can follow
    CancelBuy(WHY.gone)
end)

FM.On("COMMODITY_PURCHASE_SUCCEEDED", function()
    if BlizzardBuying() then return end -- Blizzard's own purchase
    if FM.PurchaseAnswers and FM.PurchaseAnswers() then return end -- the Buy tab's (FRV-496)
    -- answers come in order: an earlier confirm that timed out gets this one first
    local orphan = table_remove(S.orphans, 1)
    local buy = orphan
    if not buy then
        buy = S.buy
        if not buy or buy.stage ~= "confirm" then return end
        S.buy = nil
    end
    S.unanswered = 0
    Ended(buy, "bought", true)
    local now = GetTime()
    S.boughtAt[buy.key] = now
    NoteDeal(buy, "bought")
    S.hits[buy.key] = nil -- found before the purchase, the next search sizes it again
    -- the AH's next answers may still list its units; which rows it took is known when it paid what they cost (FRV-613)
    local placed = buy.reserved == buy.expected
    if placed then NoteBought(buy) end
    S.fails[buy.key] = nil -- bought: its last failure is said again (FRV-373)
    S.lastSent = 0 -- look again right away
    S.hot[buy.key], S.first = now, buy.key
    if not orphan then
        -- what its picture still shows at your price is the next wheel step's, with no search in between (FRV-615)
        local pic = S.picture[buy.key]
        if pic and not placed then
            pic.boughtTo = pic.bought > 0 and math_min(pic.boughtTo or buy.price, buy.price) or buy.price
            pic.bought, pic.boughtAt = pic.bought + buy.qty, now
        end
        FM.SnipeNoteBought(buy.key, buy.qty, buy.possible, buy.price)
        ReadyHit(buy.key)
    end
    -- the purchase log (trade/Cost.lua) gets it with the quote this purchase confirmed (FRV-102: its confirm comes
    -- inside this file's handler of the quote, before the log's own handler has seen that quote)
    if FM.LogPurchase and type(buy.reserved) == "number" then FM.LogPurchase(buy.key, buy.qty, buy.reserved, buy.vendor) end
    SniperSound("Purchase", buy.key)
    local info = FM.SnipeBudgetInfo()
    local left, n = Left(buy.key)
    ChatLine(string_format("Bought %dx %s for", buy.qty, Name(buy.key)), FM.FormatMoney(buy.reserved or 0)
        .. (n and string_format(" (%s / %s%s)", FM.FormatCount(n - left), FM.FormatCount(n), left <= 0 and " done" or "") or "")
        .. (info and (" (budget " .. FM.FormatMoney(info.total) .. " of " .. FM.FormatMoney(info.cap) .. ")") or ""))
    -- the banner names it for a moment (FRV-40)
    S.bought = { text = string_format("Bought %s %s for %s", FM.FormatCount(buy.qty), Name(buy.key),
        FM.FormatMoney(buy.reserved or 0)), t = GetTime() }
    C_Timer.After(BOUGHT_SHOW, Refresh)
    Refresh()
    WatchFollows(buy.key) -- its units counted: "done" once it reached its number (FRV-306)
end)

FM.On("COMMODITY_PURCHASE_FAILED", function()
    if BlizzardBuying() then return end -- Blizzard's own purchase (its window stays open after a failure)
    if FM.PurchaseAnswers and FM.PurchaseAnswers() then return end -- the Buy tab's (FRV-496)
    local orphan = table_remove(S.orphans, 1)
    if orphan then
        -- late answer of a confirm that timed out: it can't be told apart from another purchase's answer, so
        -- its gold stays counted (too careful rather than too much spent)
        S.unanswered = 0
        FM.Print("Snipe of " .. Name(orphan.key) .. " failed late:", "its gold stays counted until the daily reset"
            .. (orphan.counted ~= nil and ", its units as bought" or ""))
        Refresh()
        return
    end
    local buy = S.buy
    if not buy then return end
    if buy.stage ~= "confirm" then
        CancelBuy(WHY.failed)
        return
    end
    S.buy = nil
    S.unanswered = 0
    Ended(buy, RESULT[WHY.faster], true)
    S.hits[buy.key] = nil
    S.stale[buy.key] = true -- no hit from the results that show the offer it just refused (FRV-608)
    UncountUnits(buy) -- the server says nothing was bought: give its units and its gold back
    Release(buy.budget, buy.key, buy.reserved, buy.qty)
    S.lastSent = 0
    Failed(buy, WHY.faster, "failed") -- once per offer (FRV-373)
    Refresh()
    WatchFollows(buy.key) -- its units given back: no longer "done" (FRV-306)
    -- a click while it waited counted its units as bought (FRV-608): the item's picks follow the plan shown again
    if FM.SnipeFollowShown then FM.SnipeFollowShown(buy.key) end
end)

-- The game blocked a purchase call of this AddOn. A blocked automatic confirm switches to confirming with
-- the next wheel step (a click); anything else (a blocked start, a blocked click confirm, a forbidden call)
-- means sniping cannot work here, so it stops instead of failing on every wheel step.
local function OnBlocked(forbidden, blockedAddon, functionName)
    if blockedAddon ~= addonName then return end
    local which = S.calling
    if not which and FM.PurchaseCalling and FM.PurchaseCalling() then return end -- the Buy tab's call (trade/Purchase.lua)
    if not which and type(functionName) == "string" then
        if string_find(functionName, "ConfirmCommoditiesPurchase", 1, true) then
            which = "confirm"
        elseif string_find(functionName, "StartCommoditiesPurchase", 1, true) then
            which = "start"
        end
    end
    if not which then return end
    if S.wheel then
        -- a wheel step on the catcher is not a hardware event for this call: the bindings buy from now on
        CatcherBlocked(which)
        return
    end
    if S.button then
        -- a row's Buy button is not accepted for this call: only the wheel buys from now on
        ButtonBlocked(which)
        return
    end
    local buy = S.buy
    if which == "confirm" and buy and buy.stage == "confirm" and not forbidden and not buy.clicked then
        UncountUnits(buy)
        Release(buy.budget, buy.key, buy.reserved, buy.qty)
        buy.reserved = nil
        FM.GetSettings().snipeConfirmClick = true
        -- the settings page's option shows it, and switches it off again (FRV-45; its Sniper tab since FRV-255)
        FM.Print("The game wants a click to confirm purchases: the next wheel step confirms. Options -> AddOns -> Free Market -> Sniper:",
            "Confirm every purchase with a second wheel step")
        EnterClick(buy)
        return
    end
    if buy then
        if buy.stage == "confirm" then
            UncountUnits(buy)
            Release(buy.budget, buy.key, buy.reserved, buy.qty)
        end
        S.buy = nil
        Ended(buy, "blocked")
    end
    Halt("the game " .. (forbidden and "forbids" or "blocked") .. " the purchase call " .. tostring(functionName))
end
FM.On("ADDON_ACTION_BLOCKED", function(...) OnBlocked(false, ...) end)
FM.On("ADDON_ACTION_FORBIDDEN", function(...) OnBlocked(true, ...) end)

---------------------------------------------------------------- mouse wheel

-- The wheel clicks this hidden button while sniping (a click = a hardware event for the purchase calls)
local bindingOwner = CreateFrame("Frame")
local buyButton = CreateFrame("Button", BUTTON_NAME, UIParent)
buyButton:SetSize(1, 1)
buyButton:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -50, 50)
buyButton:EnableMouse(false)
buyButton:RegisterForClicks("AnyDown", "AnyUp")
-- A wheel step reached the sniper, through the catcher or the bindings: the window's light shows it (FRV-128)
local function WheelStep()
    S.wheelAt = GetTime()
    if FM.SnipeWheelSeen then pcall(FM.SnipeWheelSeen) end -- the light never stops the step's purchase
end

-- When the last wheel step reached the sniper (GetTime()), nil before the first one
function FM.SnipeLastWheel()
    return S.wheelAt
end

-- Shift is held: the wheel scrolls the window under the cursor and never buys (FRV-374)
local function ShiftHeld()
    return IsShiftKeyDown ~= nil and IsShiftKeyDown() and true or false -- guide: snipe.shiftWheel
end

-- The wheel buys now: sniping runs and Shift is not held (the sniper window's list scrolls otherwise, FRV-374)
function FM.SnipeWheelBuys()
    return S.active and not ShiftHeld()
end

buyButton:SetScript("OnClick", function(self, _, down)
    -- Shift + wheel never buys (FRV-374), whatever the bindings do: nothing starts, no quote is confirmed, no light
    if ShiftHeld() then return end
    local now = GetTime()
    WheelStep()
    if down == false and self.lastDown and now - self.lastDown < PAIR_GAP then return end
    if down then self.lastDown = now end
    local ok, err = pcall(FM.SnipeBuyClick)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)

-- Shift + wheel (FRV-374): without a keybinding of its own the client would fall back onto the plain wheel's, which is
-- the buy button's while sniping; it gets the plain wheel's own action instead (the camera's zoom by default)
local SHIFT_WHEEL = { MOUSEWHEELUP = "SHIFT-MOUSEWHEELUP", MOUSEWHEELDOWN = "SHIFT-MOUSEWHEELDOWN" }

-- The plain wheel's action for each Shift + wheel key that has no keybinding of its own (override ones included),
-- read before the sniper's own override bindings are set; a Shift + wheel keybinding of yours is left alone
local function ShiftWheelActions()
    local actions = {}
    if not GetBindingAction then return actions end
    for plain, shifted in pairs(SHIFT_WHEEL) do
        local ok, own = pcall(GetBindingAction, shifted, true)
        local okPlain, action = pcall(GetBindingAction, plain)
        if ok and own == "" and okPlain and type(action) == "string" and action ~= "" then actions[shifted] = action end
    end
    return actions
end

local bound = false
local function SetBindings(on)
    if InCombatLockdown() then
        S.bindWanted = on -- bindings cannot change in combat
        return
    end
    S.bindWanted = nil
    if on and not bound then
        local shifted = ShiftWheelActions()
        local ok = pcall(SetOverrideBindingClick, bindingOwner, true, "MOUSEWHEELUP", BUTTON_NAME, "LeftButton") -- guide: snipe.wheel, snipe.confirm
        ok = pcall(SetOverrideBindingClick, bindingOwner, true, "MOUSEWHEELDOWN", BUTTON_NAME, "LeftButton") and ok -- guide: snipe.wheel, snipe.confirm
        bound = ok
        if not ok then FM.PrintError("Failed to put buying on the mouse wheel.") end
        -- set and cleared with the plain ones (ClearOverrideBindings), never in combat
        for key, action in pairs(shifted) do pcall(SetOverrideBinding, bindingOwner, true, key, action) end -- guide: snipe.shiftWheel
    elseif not on and bound then
        pcall(ClearOverrideBindings, bindingOwner)
        bound = false
    end
end

-- FRV-82: a binding fires only where no frame takes the wheel (the market table, a profession window, chat), so
-- while sniping an invisible full-screen frame above every window takes it first: the wheel only, clicks and hover
-- pass through to the windows below. A plain frame, so showing and hiding it is allowed in combat too
local catcher = CreateFrame("Frame", "ForeverMarketSnipeWheelCatcher", UIParent)
catcher:SetAllPoints(UIParent)
catcher:SetFrameStrata("TOOLTIP")
catcher:SetFrameLevel(10000)
catcher:EnableMouseWheel(true)
catcher:SetMouseClickEnabled(false)
catcher:SetMouseMotionEnabled(false)
catcher:Hide()
local catcherOff = false -- the game blocked a purchase call from it: the bindings buy until /reload

catcher:SetScript("OnMouseWheel", function() -- guide: snipe.wheel, snipe.confirm, snipe.shiftWheel
    -- Shift held before the catcher could hide (FRV-374): the step is swallowed, nothing is bought
    if ShiftHeld() then return end
    WheelStep()
    S.wheel = true
    local ok, err = pcall(FM.SnipeBuyClick)
    S.wheel = nil
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)

-- Shown while sniping, unless the game blocked it or Shift is held (FRV-374: then the window under the cursor gets the
-- wheel itself; the sniper never calls another frame's wheel script)
local function ShowCatcher(on)
    if on and not catcherOff and not ShiftHeld() then catcher:Show() else catcher:Hide() end
end

-- Shift pressed or released while sniping (FRV-374): the catcher follows, and the sniper window's list takes the wheel
-- while Shift is held. On MODIFIER_STATE_CHANGED and on every tick, which heals a release the client did not report
local function FollowShift()
    if not S.active then return end
    ShowCatcher(true)
    local shift = ShiftHeld()
    if shift == S.shift then return end
    S.shift = shift
    if FM.SnipeWheelChanged then pcall(FM.SnipeWheelChanged) end
end

FM.On("MODIFIER_STATE_CHANGED", function(key)
    if key == "LSHIFT" or key == "RSHIFT" then FollowShift() end
end)

-- The game blocked a purchase call of a wheel step on the catcher: it goes, the bindings buy again (only where no
-- window takes the wheel, as before 1.30). A blocked start sent nothing; a blocked click confirm waits for the next
-- wheel step again
CatcherBlocked = function(which)
    catcherOff = true
    catcher:Hide()
    local buy = S.buy
    if buy then
        if which == "confirm" and buy.stage == "confirm" then
            UncountUnits(buy)
            Release(buy.budget, buy.key, buy.reserved, buy.qty)
            buy.reserved = nil
            EnterClick(buy)
        elseif which == "start" then
            S.buy = nil
            Ended(buy, "blocked")
        end
    end
    FM.PrintError("Failed to buy with a wheel step over a window: the game does not allow it there. Until /reload the wheel buys only where no window takes it.")
    Refresh()
end

-- The game blocked a purchase call of a row's Buy button (FRV-40; that the client takes its click as a hardware event
-- for these calls: the maintainer's test of the Buy tab's button passed (1.181.3), this one was not looked at on its own,
-- FRV-439): the buttons go until /reload and the wheel buys as before. A blocked
-- start sent nothing; a blocked click confirm counts nothing and waits for a wheel step
ButtonBlocked = function(which)
    S.buttonOff = true
    local buy = S.buy
    if buy then
        if which == "confirm" and buy.stage == "confirm" then
            UncountUnits(buy)
            Release(buy.budget, buy.key, buy.reserved, buy.qty)
            buy.reserved = nil
            EnterClick(buy)
        elseif which == "start" then
            S.buy = nil
            Ended(buy, "blocked")
        end
    end
    FM.PrintError("Failed to buy with the Buy button: the game does not allow it. Until /reload the mouse wheel buys.")
    Refresh()
end

-- Handed on to the files after this one
SN.NewestHit, SN.FreshHit, SN.CancelBuy, SN.SetBindings = NewestHit, FreshHit, CancelBuy, SetBindings
SN.ShowCatcher, SN.FollowShift = ShowCatcher, FollowShift

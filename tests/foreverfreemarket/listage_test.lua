-- ForeverFreeMarket's lists at the AH and their age (FRV-1040), on tests/lib/test_ah.lua with the whole AddOn loaded. Every
-- list carries from its search to the screen when it was asked for, whether the AH sent all of it, and that it is the AH's
-- own. A number is drawn fresh, and gold spent or an auction cancelled, only on a list young enough for it.
-- Scenes:
--   * a list asked for before a purchase and read after it never brings the bought units back (another asker's search, your
--     Refresh); after a purchase the rows are pale until the search that goes out at once is read
--   * a row priced from the first batch of a longer list keeps it, pale, until the search after the purchase is read
--   * "Checked N ago" counts from the search's send, not from its late answer
--   * nothing is read from the client once the AH closed, nor stored on the next visit
--   * a search the client dropped goes out again at once, not after the 3 s of a missing answer
--   * two checks of one item, the second one's answer before the first one's rows are read: both have an end
--   * Selling: a list from before you cancelled an auction of the item is asked for again at once
--   * Cancel undercut leaves a "Yes" of 6 minutes ago alone and says why; after an Undercut scan it cancels
--   * an incomplete list of your auctions books nothing and takes no row away; the complete one after it books each end once

local AH = require("test_ah")
local Sc = require("ah_scene")

local GLADIUS, SACK, CLOTH, HERB = 2488, 4499, 2589, 9001

-- Fixed times in place of the measured spread
local function Fixed(seconds) return { seconds, seconds, seconds } end

---------------------------------------------------------------- Buying

-- 60 Linen Cloth of others, 30 at 1s and 30 at 1s 50c, the row of Need 40 at most 1s 20c selected and priced: Buy 30; a fast AH, so a purchase ends
-- within half a second
local function Cloth(r, seed, prepare)
    local w = r.World(AH.New({ seed = seed, throttleWait = { 0.01, 0.02 },
        delay = { search = Fixed(0.1), quote = Fixed(0.1), confirm = Fixed(0.1) } }))
    w.OtherPosts(CLOTH, 100, 30, "Seller1")
    w.OtherPosts(CLOTH, 150, 30, "Seller2")
    if prepare then prepare(w) end
    w.Open("buy")
    w.FM.BuyShowSelection("Cloth", { { key = tostring(CLOTH), need = 40, upTo = 120 } })
    r.Rule(w.Until(function() return Sc.Buy(w).enabled and Sc.Buy(w).text == "Buy 30" end, 15), "the row is priced and Buy is on",
        Sc.Buy(w).text .. " / " .. Sc.Buy(w).line)
    w.Run(2)
    return w
end

-- The units the row shows as listed, after a new draw, and whether they are pale
local function Listed(w)
    w.FM.RefreshTable(w.FM.AHPageView("buy"))
    local row = Sc.Buy(w).row
    return row and row.listed, row and row.old ~= nil
end

for _, case in ipairs({
    { "another asker's search", 41, function(w) w.FM.SearchRequest(tostring(CLOTH), "c", "flips") end },
    { "your Refresh", 42, function(w) w.Click(Sc.Buy(w).refresh, "Refresh") end },
    -- (its results event comes twice more, during the purchase and after it, FRV-1223)
    { "your Refresh, three results events", 42, function(w)
        w.o.again = { 0.3, 0.9 }
        w.Click(Sc.Buy(w).refresh, "Refresh")
    end },
}) do
    Sc.Scene("FRV-1040: a list asked for before a purchase (" .. case[1] .. ") never brings the bought units back", function(r)
        local w = Cloth(r, case[2])
        local searches = #w.Calls("SendSearchQuery") + #w.Calls("SendSellSearchQuery")
        case[3](w)
        w.Run(0.15)
        r.Rule(#w.Calls("SendSearchQuery") + #w.Calls("SendSellSearchQuery") == searches + 1, "the search went out")
        Sc.PressBuy(w, "Buy 30")
        r.Rule(w.Until(function() return Sc.Bought(w, CLOTH) == 30 end, 5), "the 30 cheapest are bought", w.Said())
        local boughtAt = w.Now()
        w.Until(function() return w.FM.PurchasePending() == nil end, 2)
        r.Rule(w.Now() - boughtAt < 0.5, "(within half a second)", string.format("%.2f s", w.Now() - boughtAt))
        local most, paleAt, freshAt = 0, nil, nil
        for _ = 1, 100 do
            local listed, pale = Listed(w)
            most = math.max(most, listed or 0)
            if pale then paleAt = paleAt or w.Now() elseif paleAt then freshAt = freshAt or w.Now() end
            w.Run(0.05)
        end
        r.Rule(most == 30, "never more than the 30 the AH still lists", "up to " .. most .. " shown")
        r.Rule(paleAt ~= nil, "the rows from before the purchase are pale")
        r.Rule(freshAt and freshAt - boughtAt < 2.5, "a search asked for after it makes them fresh again", freshAt and string.format("after %.1f s", freshAt - boughtAt))
    end)
end

Sc.Scene("FRV-1040: a row priced from the first batch of a longer list keeps it, pale, until the search after a purchase is read", function(r)
    -- a dearer price beyond the two of the first batch
    local w = Cloth(r, 50, function(world)
        world.OtherPosts(CLOTH, 200, 30, "Seller3")
        world.o.batch.commodity = 2
    end)
    w.o.batch.commodity = 1 -- (the answer after the purchase: the 30 at 1s 50c, and again not the whole list)
    local key = tostring(CLOTH)
    r.Rule(w.FM.livePartial[key] ~= nil and w.FM.live[key] == nil, "the answer is a first batch")
    Sc.PressBuy(w, "Buy 30")
    r.Rule(w.Until(function() return Sc.Bought(w, CLOTH) == 30 end, 5), "the 30 cheapest are bought", w.Said())
    local gone, most, pale = 0, 0, 0
    for _ = 1, 80 do
        w.FM.RefreshTable(w.FM.AHPageView("buy"))
        local row = Sc.Buy(w).row
        if not (row and row.live) then gone = gone + 1 end
        if row and row.old then pale = pale + 1 end
        most = math.max(most, row and row.listed or 0)
        w.Run(0.05)
    end
    r.Rule(gone == 0, "the row never falls back to the last scan", gone .. " draws without a live price")
    r.Rule(most == 30 and pale > 0, "30 listed, pale at first", most .. " listed, " .. pale .. " draws pale")
    local _, old = Listed(w)
    r.Rule(not old, "and fresh at the end")
end)

Sc.Scene("FRV-1040: \"Checked N ago\" counts from the search, not from its late answer", function(r)
    local w = Cloth(r, 43)
    w.nextLate.search = 2.5
    local asked = w.Now()
    w.FM.SearchRequest(tostring(CLOTH), "c", "flips")
    w.Run(4)
    local _, at = w.FM.LiveAnswer(tostring(CLOTH), nil, 0, true)
    local age = w.FM.Now() - at
    r.Rule(math.abs(age - (w.Now() - asked)) <= 1.01, "the list is as old as its search", string.format("it says %d s, asked %.1f s ago", age, w.Now() - asked))
end)

Sc.Scene("FRV-1040: nothing is read from the client after the AH closed, nor stored on the next visit", function(r)
    local w = Cloth(r, 44)
    local key = tostring(CLOTH)
    local held, closed = w.FM.live[key], false
    -- the AH closes in the frame the answer comes in: its rows would be read in the next one
    w.FM.On("COMMODITY_SEARCH_RESULTS_UPDATED", function()
        if closed then return end
        closed = true
        w.Close()
    end)
    w.FM.SearchRequest(key, "c", "flips")
    r.Rule(w.Until(function() return closed end, 1), "the search is answered")
    w.Run(1)
    r.Rule(w.FM.live[key] == held and held.qty == 60, "the last list stays the one read at the open AH")
    w.Open("buy")
    r.Rule(w.FM.live[key] == held, "also right after it opens again")
end)

Sc.Scene("FRV-1040: a search the client dropped goes out again at once", function(r)
    local w = r.World(AH.New({ seed = 45, silentFree = 0.3 }))
    w.OtherPosts(CLOTH, 100, 40, "Seller1")
    w.Open("buy")
    w.Run(3)
    local function Searches() return #w.Calls("SendSearchQuery") + #w.Calls("SendSellSearchQuery") end
    local before = Searches()
    w.nextLost.search = true
    w.FM.BuyShowSelection("Cloth", { { key = tostring(CLOTH), need = 10, upTo = 120 } })
    r.Rule(w.Until(function() return Searches() == before + 1 end, 5), "the row's search goes out")
    w.Run(0.1)
    w.Fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED") -- the client says it dropped it
    w.Run(1)
    r.Rule(Searches() == before + 2, "a second one within a second", Searches() - before .. " searches")
    r.Rule(w.Until(function() return Sc.Buy(w).text == "Buy 10" and Sc.Buy(w).enabled end, 2), "and the row is priced", Sc.Buy(w).line)
end)

Sc.Scene("FRV-1040: two checks of one item, the second one's answer before the first one's rows are read: both end", function(r)
    local delay = Fixed(0.3)
    local w = r.World(AH.New({ seed = 46, throttleWait = { 0.2, 0.2 }, delay = { search = delay } }))
    w.OtherPosts(HERB, 300, 50, "Seller1")
    w.OtherPosts(HERB, 310, 50, "Seller2")
    w.o.batch.commodity = 1 -- (a first batch is read 0.6 s after its event, a whole answer at once, FRV-1223)
    w.Open("buy")
    w.Run(3)
    local key, calls = tostring(HERB), #w.calls
    w.FM.SearchRequest(key, "c", "undercut")
    w.Run(0.55) -- answered at 0.3 s, its rows are read at 0.9 s
    r.Rule(w.FM.SearchRequestState(key, "undercut") == "reading", "the first is answered and waits for its rows", tostring(w.FM.SearchRequestState(key, "undercut")))
    delay[1], delay[2], delay[3] = 0.075, 0.075, 0.075
    w.FM.SearchRequest(key, "c", "sell", true, "stack", true)
    w.Run(0.2)
    r.Rule(#w.calls == calls + 2, "the second went out and was answered before that", #w.calls - calls .. " calls")
    w.Run(4)
    for _, who in ipairs({ "undercut", "sell" }) do
        local ended = w.FM.SearchRequestEnded(key, who)
        r.Rule(ended and ended.how == "answered", "\"" .. who .. "\" gets its end", tostring(ended and ended.how))
    end
end)

---------------------------------------------------------------- Selling

Sc.Scene("FRV-1040: Selling: a list from before you cancelled an auction is old, asked for again at once, and Post stays on", function(r)
    local w = r.World(AH.New({ seed = 49, settings = { undercutOnOpen = false } }))
    w.Give(HERB, 40)
    w.OtherPosts(HERB, 300, 50, "Seller1")
    local mine = w.MyAuction(HERB, 290, 20)
    w.Open("auctions")
    w.Run(4) -- (the visit's read of your auctions is over: while Selling is used it waits, FRV-1041)
    r.Rule(#w.Calls("QueryOwnedAuctions") == 1, "your auctions were read")
    w.Page("sell")
    w.FM.SellSelect(tostring(HERB))
    r.Rule(w.Until(function() return Sc.Sell(w).enabled and Sc.Sell(w).text == "Post" end, 15), "the row is priced and Post is on", Sc.Sell(w).note)
    w.Run(2)
    local function Entry() return (w.FM.LiveAnswer(tostring(HERB), nil, 0, true)) end
    local before, off = Entry(), 0
    w.inClick = true
    w.env.C_AuctionHouse.CancelAuction(mine.id) -- (as a click in Blizzard's window or on Cancelling)
    w.inClick = nil
    r.Rule(w.Until(function() return w.FM.ListingsOld(tostring(HERB), nil, Entry()) == "cancel" end, 2), "the list from before it is old")
    for _ = 1, 60 do
        w.Run(0.05)
        if not Sc.Sell(w).enabled then off = off + 1 end
    end
    r.Rule(Entry() ~= before and w.FM.ListingsOld(tostring(HERB), nil, Entry()) == nil, "within 3 s a new one is there")
    r.Rule(off < 30, "Post is off no longer than that search keeps the AH busy", off * 0.05 .. " s")
end)

---------------------------------------------------------------- Cancelling

local function NextText(w) return w.Plain(w.FM.AuctionsNextButton():GetText()) end

Sc.Scene("FRV-1040: Cancel undercut leaves a \"Yes\" of 6 minutes ago alone and says why", function(r)
    local w = r.World(AH.New({ seed = 47, frame = 0.25, settings = { undercutOnOpen = false } }))
    w.MyAuction(SACK, 80000, 1)
    w.OtherPosts(SACK, 79000, 1, "Seller1")
    w.Open("auctions")
    w.Run(4)
    w.Click(Sc.ScanButton(w), "Undercut scan")
    w.Run(6)
    local function Undercut() return tostring(Sc.Cells(w, Sc.Running(w)[1]).Undercut) end
    r.Rule(Undercut() == "Yes" and NextText(w) == "Cancel undercut (1)", "a fresh Yes counts", Undercut() .. " / " .. NextText(w))
    w.Run(6 * 60)
    r.Rule(Undercut() == "Yes 6m", "6 minutes later the Yes shows its age", Undercut())
    r.Rule(NextText(w) == "Cancel undercut (1 old)", "the button counts it apart", NextText(w))
    local said = #w.env.printed
    w.FM.AuctionsNextClicked()
    r.Rule(#w.Calls("CancelAuction") == 0, "nothing is cancelled")
    r.Rule(w.Said(said):find("1 older than 5 minutes: scan first", 1, true) ~= nil, "chat says why", w.Said(said))
    w.Click(Sc.ScanButton(w), "Undercut scan")
    w.Run(6)
    r.Rule(NextText(w) == "Cancel undercut (1)", "after a scan it counts again", NextText(w))
    w.Click(w.FM.AuctionsNextButton(), "Cancel undercut")
    w.Run(3)
    r.Rule(#w.server.cancelled == 1, "and is cancelled", #w.server.cancelled .. " cancelled")
end)

Sc.Scene("FRV-1040: an incomplete list of your auctions books nothing and takes no row away", function(r)
    local w = r.World(AH.New({ seed = 48, settings = { undercutOnOpen = false } }))
    for i = 1, 3 do w.MyAuction(SACK, 80000 + i, 1) end
    w.Open("auctions")
    w.Run(4)
    r.Rule(#Sc.Running(w) == 3, "your three auctions are listed", #Sc.Running(w) .. " rows")
    -- the next list comes in parts and the client goes on saying that it has not all of it
    w.o.ownedPart = 1
    local events = #w.FM.R().events
    r.Rule(w.Owned(), "a newer list was asked for and came")
    w.Run(10)
    local function Booked()
        local n = 0
        for i = events + 1, #w.FM.R().events do
            local kind = w.FM.Split(w.FM.R().events[i], ",")[3]
            if kind == "osold" or kind == "ogone" or kind == "ocancel" or kind == "opart" then n = n + 1 end
        end
        return n
    end
    r.Rule(Booked() == 0, "10 s later nothing is booked", Booked() .. " lines")
    r.Rule(#Sc.Running(w) == 3, "every auction still has its row", #Sc.Running(w) .. " rows")
    local footer = w.Plain(w.FM.AuctionsFooterNote and w.FM.AuctionsFooterNote() or "")
    r.Rule(footer:find("the AH has not sent all of the newer list", 1, true) ~= nil, "the footer says so", footer)
    -- the rest of it comes: it is read by itself, without an event
    w.o.ownedPart = false
    w.Run(6)
    r.Rule(w.FM.R().owned[w.FM.PlayerName()].part == nil and #Sc.Running(w) == 3 and Booked() == 0, "the whole list takes its place", Booked() .. " lines")
end)

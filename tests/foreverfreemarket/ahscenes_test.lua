-- ForeverFreeMarket's Buying, Selling and Cancelling at an Auction House that answers late, never or wrong (FRV-1038): one
-- story per scene on tests/lib/test_ah.lua, with the whole AddOn loaded. The rules are the player's: what a tab says is true,
-- a click counts, Need 1 buys one. A scene that breaks one prints every rule and what happened.
-- Scenes:
--   * FRV-1034, Buying: the answer to a purchase after 12 s, another request's error meanwhile, a dropped call, a call the
--     client does nothing with
--   * FRV-1178, Buying: an answer after 14 s and a cheaper auction meanwhile: Need 1 buys one
--   * FRV-1039, Selling and Cancelling: an answer after 20 s, another request's error or another auction's "created" meanwhile,
--     the AH closed right after the click: no verdict nobody knows, no second post or cancel of the same units
--   * FRV-1016, FRV-1007, FRV-1005, Cancelling: no "No" from a list read before the auction existed, clicks on the ban icon
--     while the AH is busy, the others at exactly your price that the AH sells first
--   * a commodity's quote dearer than its list: under Up to only a second click takes it, above it nothing is bought
--   * a post the AH asks to confirm: nothing is posted before Confirm, then once
-- On the commit before a bug's fix its scene fails (FRV-1034, FRV-1016, FRV-1007 and FRV-1005: c926851a, with the three
-- tests/lib files and this one copied in).

local AH = require("test_ah")
local Sc = require("ah_scene")

local GLADIUS, SACK, CLOTH, HERB = 2488, 4499, 2589, 9001

---------------------------------------------------------------- Buying: a purchase without its answer (FRV-1034)

-- Three Gladius of others, the row of Need 1 selected and priced
local function Gladius(r, seed)
    local w = r.World(AH.New({ seed = seed }))
    local first = w.OtherPosts(GLADIUS, 52999, 1, "Seller1")
    w.OtherPosts(GLADIUS, 53000, 1, "Seller2")
    w.OtherPosts(GLADIUS, 54000, 1, "Seller3")
    w.Open("buy")
    w.FM.BuyShowSelection("FRV-1034", { { key = tostring(GLADIUS), need = 1, upTo = 60000 } })
    local ready = w.Until(function() return Sc.Buy(w).enabled and Sc.Buy(w).text == "Buy 1" end, 15)
    r.Rule(ready, "the row is priced and Buy is on", Sc.Buy(w).text .. " / " .. Sc.Buy(w).line)
    -- how the auction's line reads now
    local function State()
        local line = Sc.BuyLine(w, first.id)
        return line and line.state or "(not in the panel)"
    end
    return w, first, State
end

Sc.Scene("FRV-1034 A: the AH handles a purchase 12 s after the click", function(r)
    local w, _, State = Gladius(r, 11)
    w.nextLate.bid = 12
    Sc.PressBuy(w, "Buy (the cheapest Gladius)")
    w.Run(10.6)
    r.Rule(State() ~= "gone", "no answer is not \"gone\": the server still has the auction", State())
    w.Click(Sc.Buy(w).refresh, "Refresh")
    w.Run(1.2)
    r.Rule(State() ~= "gone", "a newer answer decides: an auction the next search still lists is not gone", State())
    if Sc.Buy(w).enabled then Sc.PressBuy(w, "Buy (what the tab offers next)") end
    w.Run(15)
    r.Rule(Sc.Bought(w, GLADIUS) <= 1, "Need 1 never leads to two purchases", Sc.Bought(w, GLADIUS) .. " bought")
    r.Rule(Sc.Bought(w, GLADIUS) >= 1, "the late purchase went through")
end)

Sc.Scene("FRV-1034 B: another request's error while a purchase waits", function(r)
    local w, _, State = Gladius(r, 12)
    w.nextLate.bid = 3
    Sc.PressBuy(w, "Buy (the cheapest Gladius)")
    w.Run(0.3)
    w.ForeignError(AH.ERR.NotFound)
    w.Run(0.5)
    r.Rule(State() ~= "gone", "an error of another request does not mark an auction", State())
    if Sc.Buy(w).enabled then Sc.PressBuy(w, "Buy (what the tab offers next)") end
    w.Run(8)
    r.Rule(Sc.Bought(w, GLADIUS) <= 1, "Need 1 never leads to two purchases", Sc.Bought(w, GLADIUS) .. " bought")
end)

Sc.Scene("FRV-1034 C: the client drops the purchase's call", function(r)
    local w, _, State = Gladius(r, 13)
    w.env.C_AuctionHouse.QueryOwnedAuctions() -- (another sender keeps the throttle busy)
    w.nextDrop = true
    local at = w.Now()
    Sc.PressBuy(w, "Buy (the cheapest Gladius)")
    w.Until(function() return w.FM.PurchasePending() == nil end, 20)
    r.Rule(w.Now() - at < 2, "a dropped call frees the button at once", string.format("it took %.1f s", w.Now() - at))
    r.Rule(State() ~= "gone", "a dropped call is not \"gone\": nothing was asked", State())
    w.Click(Sc.Buy(w).refresh, "Refresh")
    w.Run(1.2)
    r.Rule(State() == "buy", "after a newer answer the auction can be bought", State())
end)

Sc.Scene("FRV-1034 D: the client takes the purchase's call and does nothing", function(r)
    local w, _, State = Gladius(r, 14)
    w.nextMute.bid = true
    Sc.PressBuy(w, "Buy (the cheapest Gladius)")
    w.Run(2)
    r.Rule(w.FM.PurchasePending() == nil, "a call the client did not take is told within 2 s", "the tab still waits: \"" .. Sc.Buy(w).line .. "\"")
    w.Until(function() return w.FM.PurchasePending() == nil end, 20)
    r.Rule(State() ~= "gone", "an auction the server still has is not called gone", State())
    w.Click(Sc.Buy(w).refresh, "Refresh")
    w.Run(1.5)
    r.Rule(State() == "buy", "after a newer answer the auction can be bought", State())
end)

-- A purchase the AH handles after 14 s: a newer list shows the auction still there, and a cheaper one came meanwhile
Sc.Scene("FRV-1178: an answer after 14 s and a cheaper auction meanwhile: Need 1 buys one", function(r)
    local w = r.World(AH.New({ seed = 42 }))
    local first = w.OtherPosts(SACK, 58000, 1, "Seller1")
    w.Open("buy")
    w.FM.BuyShowSelection("One", { { key = tostring(SACK), need = 1, upTo = 60000 } })
    r.Rule(w.Until(function() return Sc.Buy(w).enabled and Sc.Buy(w).text == "Buy 1" end, 15), "the row is priced and Buy is on", Sc.Buy(w).line)
    w.nextLate.bid = 14
    Sc.PressBuy(w)
    w.Run(3)
    w.OtherPosts(SACK, 57000, 1, "Seller2")
    w.Run(7.5)
    w.Click(Sc.Buy(w).refresh, "Refresh")
    w.Run(1.5)
    local at = w.Now()
    r.Rule(Sc.Buy(w).enabled, "still listed: Buy can be clicked again", Sc.Buy(w).line)
    local total = w.Plain(Sc.Buy(w).bar.total:GetText())
    r.Rule(total:find(w.Plain(w.FM.FormatMoney(58000)), 1, true) ~= nil, "Total is what that click costs", total)
    for _, line in ipairs(w.FM.buyState.lines) do
        r.Rule((line.mark or 0) == (line.auctionID == first.id and 1 or 0), "the panel marks that auction alone", line.unit .. ": " .. tostring(line.mark))
    end
    Sc.PressBuy(w, "Buy (what the tab offers next)")
    local again = w.Calls("PlaceBid")
    r.Rule(#again == 2 and again[2].args[1] == first.id, "for the same auction, not the cheaper one", #again .. " calls")
    w.Run(12)
    r.Rule(Sc.Bought(w, SACK) == 1, "one is bought", string.format("%d bought, the second click at %.1f s", Sc.Bought(w, SACK), at))
end)

---------------------------------------------------------------- Selling: a post without a word (FRV-1039)

for _, case in ipairs({
    { "an answer after 20 s", function() end },
    { "another request's error", function(w) w.ForeignError(AH.ERR.NotFound) end },
    { "another auction's \"created\"", function(w) w.Fire("AUCTION_HOUSE_AUCTION_CREATED", 999999) end },
}) do
    local name, meanwhile = case[1], case[2]
    Sc.Scene("FRV-1039: a post with " .. name .. ": the bags tell, no unit is posted twice", function(r)
        local w = r.World(AH.New({ seed = 34, settings = { undercutOnOpen = false } }))
        w.Give(HERB, 20)
        w.Give(CLOTH, 20)
        w.OtherPosts(HERB, 300, 50, "Seller1")
        w.OtherPosts(CLOTH, 90, 50, "Seller1")
        w.Open("sell")
        w.Run(3)
        w.FM.SellSelect(tostring(HERB))
        r.Rule(w.Until(function() return Sc.Sell(w).enabled and Sc.Sell(w).text == "Post" end, 15), "Post is on", Sc.Sell(w).note)
        w.nextLate.post = 20
        w.Click(Sc.Sell(w).post, "Post")
        w.Run(0.3)
        r.Rule(Sc.Sell(w).note:find("^Sent: ") ~= nil, "the bar says what it knows", Sc.Sell(w).note)
        w.FM.SellSelect(tostring(CLOTH))
        r.Rule(w.FM.sellState.selected == tostring(CLOTH), "another row can be selected meanwhile", tostring(w.FM.sellState.selected))
        meanwhile(w)
        w.Run(2)
        r.Rule(not Sc.Sell(w).note:find("Posted", 1, true) and not Sc.Sell(w).note:find("Failed", 1, true), "no outcome before the bags show one",
            Sc.Sell(w).note)
        w.Run(4)
        r.Rule(Sc.Sell(w).note:find("still in your bags", 1, true) ~= nil, "after 5 s: what the bags show", Sc.Sell(w).note)
        w.Run(14.5)
        r.Rule(Sc.Sell(w).note:find("^Posted ") ~= nil, "after 20 s the units left: posted", Sc.Sell(w).note)
        local units = 0
        for _, post in ipairs(w.server.posted) do units = units + post.qty end
        r.Rule(units + w.env.C_Item.GetItemCount(HERB) == 20 and #w.Calls("PostCommodity") == 1, "posted once", units .. " posted")
    end)
end

---------------------------------------------------------------- Cancelling

Sc.Scene("FRV-1016: no Undercut \"No\" from a list read before the auction was posted", function(r)
    local w = r.World(AH.New({ seed = 21, second = 5, settings = { undercutOnOpen = false } }))
    w.Give(SACK, 1)
    w.OtherPosts(SACK, 80000, 1, "Seller1")
    w.OtherPosts(SACK, 85000, 1, "Seller2")
    w.Open("sell")
    w.FM.SellSelect(tostring(SACK))
    r.Rule(w.Until(function() return Sc.Sell(w).enabled end, 12), "the row is priced and Post is on", Sc.Sell(w).text)
    -- (a click on Post can be lost until FRV-1041: this scene is not about that)
    for _ = 1, 6 do
        if #w.Calls("PostItem") > 0 then break end
        w.Click(Sc.Sell(w).post, "Post (1 Huge Brown Sack)")
        w.Run(0.7)
    end
    w.Until(function() return #w.server.posted > 0 end, 10)
    -- somebody undercuts right after: the AddOn cannot know before it searches again
    w.OtherPosts(SACK, 79000, 1, "Seller3")
    w.Page("auctions")
    w.Run(13) -- (the read of your auctions comes 10 s after a post made on Selling)
    local rows = Sc.Running(w)
    r.Rule(#rows == 1, "your new auction is listed", #rows .. " rows")
    local cells = rows[1] and Sc.Cells(w, rows[1]) or {}
    r.Rule(cells.Undercut ~= "No", "no \"No\" from a list read before the auction existed", "Undercut = \"" .. tostring(cells.Undercut) .. "\"")
    r.Rule(cells.Ahead ~= "0", "no Ahead \"0\" from it either", "Ahead = \"" .. tostring(cells.Ahead) .. "\"")
    w.Click(Sc.ScanButton(w), "Undercut scan")
    w.Run(6)
    rows = Sc.Running(w)
    cells = rows[1] and Sc.Cells(w, rows[1]) or {}
    r.Rule(cells.Undercut == "Yes", "after a search that lists the auction the row tells the truth", "Undercut = \"" .. tostring(cells.Undercut) .. "\"")
end)

Sc.Scene("FRV-1007: every click on a ban icon counts while an Undercut scan keeps the AH busy", function(r)
    local w = r.World(AH.New({ seed = 22, settings = { undercutOnOpen = false } }))
    for i = 1, 12 do
        w.MyAuction(9100 + i, 50000 + i * 100, 1)
        w.OtherPosts(9100 + i, 50000 + i * 100 + (i % 2 == 0 and -50 or 50), 1, "Seller" .. i)
    end
    w.Open("auctions")
    w.Run(4) -- the visit's read of your auctions
    r.Rule(#Sc.Running(w) == 12, "the twelve running auctions are listed", #Sc.Running(w) .. " rows")
    -- an icon that changes between on and off while nothing about its own auction changed
    local flips, last, clicked = 0, {}, {}
    w.OnFrame(function()
        for _, icon in ipairs(w.icons) do
            if icon.row and icon.shown ~= false then
                local aid, on = icon.row.aid, icon.enabled ~= false
                local was = last[icon]
                if was and was.aid == aid and was.on ~= on and not clicked[aid] then flips = flips + 1 end
                last[icon] = { aid = aid, on = on }
            end
        end
    end)
    w.Click(Sc.ScanButton(w), "Undercut scan")
    local clicks, lost, silent, busy = 0, 0, 0, 0
    for n = 1, 8 do
        w.Run(0.9)
        for _, icon in ipairs(Sc.Icons(w)) do
            local aid = icon.row.aid
            if not clicked[aid] then
                clicked[aid] = true
                if not w.env.C_AuctionHouse.IsThrottledMessageSystemReady() then busy = busy + 1 end
                local _, click = w.Click(icon, "ban icon " .. n)
                clicks = clicks + 1
                if click.sent == 0 then
                    lost = lost + 1
                    if #w.env.printed == click.said then silent = silent + 1 end
                end
                break
            end
        end
    end
    w.Run(20)
    r.Rule(clicks == 8 and busy > 0, "eight clicks, some of them on a busy throttle", clicks .. " clicks, " .. busy .. " while busy")
    r.Rule(lost == 0, "a click on a ban icon always counts", lost .. " of " .. clicks .. " clicks cancelled nothing")
    r.Rule(silent == 0, "no click is lost without a word", silent .. " clicks: no call and no line in the chat")
    r.Rule(flips == 0, "no icon changes only because the AH got busy", flips .. " changes")
    r.Rule(#w.server.cancelled == clicks, "each clicked auction is cancelled, once", #w.server.cancelled .. " cancelled for " .. clicks .. " clicks")
end)

Sc.Scene("FRV-1005: Ahead counts the others at exactly your price that the AH sells first", function(r)
    local w = r.World(AH.New({ seed = 23, settings = { undercutOnOpen = false } }))
    -- oldest first: yours, other, yours, other, yours, other, other. The AH sells the newest of one price first
    local truth = {}
    for i, others in ipairs({ 4, 3, 2 }) do
        truth[w.MyAuction(SACK, 498998, 1).id] = others -- (others' auctions made after it: 1 + 1 + 2, 1 + 2, 2)
        w.OtherPosts(SACK, 498998, i == 3 and 2 or 1, "Seller" .. i)
    end
    w.OtherPosts(SACK, 590000, 1, "Seller4")
    w.Open("auctions")
    w.Run(4)
    w.Click(Sc.ScanButton(w), "Undercut scan")
    w.Run(8)
    local rows = Sc.Running(w)
    r.Rule(#rows == 3, "your three auctions are listed", #rows .. " rows")
    for _, row in ipairs(rows) do
        -- (the cell may add how many of them are at your price, "4 (4)": the first number is Ahead)
        local cell, others = Sc.Cells(w, row).Ahead, truth[w.FM.Dec(row.aid)]
        r.Rule(tostring(cell):match("^%d+") == tostring(others), "Ahead of an auction with " .. tostring(others) .. " others before it", "it reads \"" .. tostring(cell) .. "\"")
    end
end)

---------------------------------------------------------------- a quote dearer than the list (FRV-1038)

-- 30 Linen Cloth of others at 1s, the row of Need 10 selected and priced; Buy clicked, and its quote is `dearer` a unit more
local function DearerQuote(r, seed, dearer)
    local w = r.World(AH.New({ seed = seed }))
    w.OtherPosts(CLOTH, 100, 30, "Seller1")
    w.Open("buy")
    w.FM.BuyShowSelection("Cloth", { { key = tostring(CLOTH), need = 10, upTo = 120 } })
    r.Rule(w.Until(function() return Sc.Buy(w).enabled and Sc.Buy(w).text == "Buy 10" end, 15), "the row is priced and Buy is on",
        Sc.Buy(w).text .. " / " .. Sc.Buy(w).line)
    w.nextDearer = dearer
    Sc.PressBuy(w, "Buy 10")
    w.Run(2)
    r.Rule(#w.Calls("ConfirmCommoditiesPurchase") == 0 and Sc.Bought(w, CLOTH) == 0, "a price above the one shown is not taken by itself",
        Sc.Bought(w, CLOTH) .. " bought")
    return w
end

Sc.Scene("a commodity's quote dearer than its list, under Up to: only a second click takes it", function(r)
    local w = DearerQuote(r, 31, 5)
    local gold = w.money
    r.Rule(Sc.Buy(w).enabled and Sc.Buy(w).text:find("Confirm", 1, true) ~= nil, "the button asks for the new total", Sc.Buy(w).text)
    Sc.PressBuy(w, "Confirm")
    w.Run(3)
    r.Rule(Sc.Bought(w, CLOTH) == 10 and gold - w.money == 1050, "the second click buys the ten at the new total",
        Sc.Bought(w, CLOTH) .. " bought for " .. gold - w.money .. "c")
end)

Sc.Scene("a commodity's quote above Up to: nothing is bought and Buy works again", function(r)
    local w = DearerQuote(r, 32, 40)
    local gold = w.money
    w.Run(5)
    r.Rule(w.FM.PurchasePending() == nil and Sc.Bought(w, CLOTH) == 0 and w.money == gold, "nothing is bought", Sc.Bought(w, CLOTH) .. " bought")
    r.Rule(w.Until(function() return Sc.Buy(w).enabled and Sc.Buy(w).text == "Buy 10" end, 20), "Buy is on again", Sc.Buy(w).text .. " / " .. Sc.Buy(w).line)
    Sc.PressBuy(w, "Buy 10")
    w.Run(4)
    r.Rule(Sc.Bought(w, CLOTH) == 10, "at the list's price the next click buys", Sc.Bought(w, CLOTH) .. " bought")
end)

---------------------------------------------------------------- a post that needs its confirm (FRV-1038)

Sc.Scene("a post the AH asks to confirm: nothing is posted before Confirm, then once", function(r)
    local w = r.World(AH.New({ seed = 33 }))
    w.Give(HERB, 40)
    w.OtherPosts(HERB, 300, 50, "Seller1")
    w.Open("sell")
    w.Run(3) -- (the visit's read of your auctions is over)
    w.FM.SellSelect(tostring(HERB))
    local function Posting() return #w.Calls("PostCommodity") end
    r.Rule(w.Until(function() return Sc.Sell(w).enabled and Sc.Sell(w).text == "Post" end, 15), "the row is priced and Post is on",
        Sc.Sell(w).text .. " / " .. Sc.Sell(w).note)
    w.postNeedsConfirm = true
    w.Click(Sc.Sell(w).post, "Post")
    w.Run(1)
    r.Rule(Posting() == 1, "the click asked for the post", Posting() .. " calls")
    r.Rule(#w.server.posted == 0 and w.env.C_Item.GetItemCount(HERB) == 40, "nothing is posted yet and the units are in the bags",
        #w.server.posted .. " posted, " .. w.env.C_Item.GetItemCount(HERB) .. " in the bags")
    r.Rule(Sc.Sell(w).text == "Confirm" and Sc.Sell(w).enabled, "the button reads Confirm", Sc.Sell(w).text .. " / " .. Sc.Sell(w).note)
    w.Click(Sc.Sell(w).post, "Confirm")
    w.Run(3)
    local post = w.server.posted[1]
    r.Rule(#w.server.posted == 1 and Posting() == 1, "Confirm posts it once", #w.server.posted .. " posted, " .. Posting() .. " calls")
    r.Rule(post and w.env.C_Item.GetItemCount(HERB) == 40 - post.qty, "the posted units left the bags", w.env.C_Item.GetItemCount(HERB) .. " in the bags")
end)

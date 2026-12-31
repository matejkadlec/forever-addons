local _, FM = ...

-- Buying and bidding on the Buying tab: what a click on Buy or Bid does (the steps in trade/Purchase.lua), what the bar says
-- of the last purchase and its status line
-- (what the files of ui/buy/ share: its first one, Rows.lua)

local math_max = math.max
local math_min = math.min
local table_sort = table.sort
local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall

local BP = FM.BuyParts
local GREY, ORANGE, GREEN, BOUGHT_AGAIN, SAID_KEEP = BP.GREY, BP.ORANGE, BP.GREEN, BP.BOUGHT_AGAIN, BP.SAID_KEEP
local U, IsNumber, Money, Count, Name, UpdateBar = BP.U, BP.IsNumber, BP.Money, BP.Count, BP.Name, BP.UpdateBar
local Shown, Refresh, AskId, FailedText, CheckText = BP.Shown, BP.Refresh, BP.AskId, BP.FailedText, BP.CheckText
local Ladder, MoreListed, PauseClicks, ClicksPaused = BP.Ladder, BP.MoreListed, BP.PauseClicks, BP.ClicksPaused
local InCombat, FirstCheck, UpTo, SelectedRow = BP.InCombat, BP.FirstCheck, BP.UpTo, BP.SelectedRow
local Touch, Recheck, KeepList, LinkName = BP.Touch, BP.Recheck, BP.KeepList, BP.LinkName

local WORD_SHOWN = 3 -- seconds the bar tells why a click did nothing
local LOAD_WAIT = 3 -- seconds Buy waits for an item the client has not loaded, then it is on all the same (FRV-1265)
local LOAD_ASK = 0.5 -- seconds between two requests to load it
local IGNORED_MANY = 5 -- so many clicks in a row the game ignored: the bar names the AH's own page
local WHITE, YELLOW = BP.WHITE, BP.HEAD -- (the game's own yellow, as the column headings)

---------------------------------------------------------------- buying (FRV-496, trade/Purchase.lua)

-- The reasons below come with their color in the bar (FRV-1257): white for what is over in a moment, nil (yellow) for what
-- you can do something about.
-- What the check of a row waits for, or that it failed; without one of both: other, in color
local function CheckWhy(row, other, color)
    local text = CheckText(row.key, row.bonus)
    if not text then return other, color end
    return text, text ~= FailedText(row.key, row.bonus) and WHITE or nil
end

-- Why nothing can be bought or bid on now with prices of time at (nil: no live ones), nil when it can
local function NotNow(row, at)
    if not row then return "Select a row: its listings show on the right." end
    if not FM.ahOpen then return "Open the Auction House: the prices then update live." end
    if FM.PurchaseBlocked() then
        return "The game did not let the AddOn buy. Buy works again after /reload; until then \"Open in the AH\" lists the item on the Auction House's own Buy page."
    end
    if InCombat() then return "Not in combat: buy once the fight is over.", WHITE end
    local held = FM.PurchaseHeld()
    if held then return "Buy waits: " .. held .. ".", WHITE end
    if FM.PurchaseDeaf(row.key) then
        return "The AH did not take two clicks in a row for this item: \"Open in the AH\" lists it on the Auction House's own Buy page. Refresh tries it here again."
    end
    if FM.PurchaseUndecided(row.key) then
        local failed = FailedText(row.key, row.bonus)
        if failed then return failed end
        if FM.PurchaseUndecided(row.key).how == "unknown" then return "Buy waits: the list is checked.", WHITE end
        return "Buy waits: the list is checked for what the last click did.", WHITE
    end
    if FirstCheck(row, at) then return CheckWhy(row, "Checking the price at the AH...", WHITE) end
    if not at then return CheckWhy(row, "Not checked live yet: Refresh checks the price.") end
    return nil
end

-- Why the auction cannot be bought or bid on although it is listed: the client's list is another item's now, and it sells
-- only from its last item search (FRV-1123, scan/ItemList.lua); nil when it is this item's
local function NotListed(row, auction)
    if FM.ListShows(row.key, auction.bonus) then return nil end
    if FM.ListHeldBy() ~= "buy" then return "Another item was searched at the AH since: Check looks this one up again, then Buy is on." end
    return CheckWhy(row, "Checking the listing at the AH...", WHITE)
end

-- Asks for the item's data, LOAD_ASK seconds apart
local function AskLoad(key)
    local now, asked = GetTime(), U.loadAsked
    if asked and asked.key == key and now - asked.at < LOAD_ASK then return end
    U.loadAsked = { key = key, at = now }
    FM.SearchLoadItem(key)
end

-- Whether Buy waits for the client to load the item again (FRV-1265): asked for while it has not, LOAD_ASK seconds apart. auction:
-- the listing a click is for, nil for a commodity
local function Loading(row, auction)
    local id = auction and auction.auctionID or row.id -- (Buy and Bid can be for two auctions)
    if not FM.AuctionReady or FM.AuctionReady(row.key, auction and auction.auctionID, auction and auction.bonus) then
        U.load[id] = nil
        if U.loadPast == row.id then U.loadPast = nil end
        return false
    end
    local now = GetTime()
    local load = U.load[id] or { since = now }
    U.load[id], load.seen = load, now
    AskLoad(row.key)
    -- (the item waited for in vain once: its next auction does not wait again)
    if now - load.since >= LOAD_WAIT then U.loadPast = row.id end
    return U.loadPast ~= row.id
end
local LOADING = "Loading the item..."
local NAMES_LOAD = "The names of these auctions are still loading: Buy goes on once it is known what they are."

local ENDED = "Selection ended: the rest of that row is gone or not clear. Click an auction."

-- The item of the auction or the units a click is for is kept loaded: looked at every half second (Drive) and as the mouse
-- comes to Buy or Bid
local function KeepLoaded()
    local row, offer, bid = SelectedRow(), U.offer, U.bidOffer
    if not (row and FM.ahOpen) or FM.PurchasePending() then return end
    for id, load in pairs(U.load) do
        if GetTime() - load.seen > LOAD_WAIT then U.load[id] = nil end -- (no click is for it any more)
    end
    if next(U.load) then return UpdateBar() end -- (it draws what the client has by now)
    if offer and Loading(row, offer.auction) or bid and Loading(row, bid.auction) then UpdateBar() end
end

-- The selected row's listings that came without a name get it from the client's list as soon as the item is loaded (FRV-1268),
-- looked at every half second (Drive)
local function NameListings()
    if not (U.selKey and FM.ahOpen) or FM.PurchasePending() then return end
    local read, waits = FM.ReadNames(U.selKey)
    if waits then AskLoad(U.selKey) end
    if read then Refresh() end
end

-- The auctions selected by hand, from the prices shown: those to buy, cheapest first, each { e (its listing), n (units to
-- buy), left, over (above the price you typed: n is 0), pick },
-- and those without a buyout; nil without a selection. One that is not there any more is in neither
local function Picked(p, bonus)
    if not U.picked then return nil end
    local buys, bids = {}, {}
    for i, e in ipairs(FM.PurchaseAuctions(p, bonus)) do
        local pick = U.picked[e.auctionID]
        if pick then
            local left = FM.AuctionLeft(e)
            local over = U.pickedTo ~= nil and e.unit > U.pickedTo
            buys[#buys + 1] = { e = e, n = over and 0 or math_min(pick.n, left), left = left, over = over, pick = pick, pos = i }
        end
    end
    table_sort(buys, function(a, b)
        if a.e.unit ~= b.e.unit then return a.e.unit < b.e.unit end
        return a.pos < b.pos
    end)
    for _, b in ipairs(FM.PurchaseBids(p, bonus)) do
        if U.picked[b.auctionID] then bids[#bids + 1] = b end
    end
    return buys, bids
end

-- The one auction selected, a listing that can be bought or, without a buyout, bid on: the bid box is its; nil with none
-- or several
local function Chosen(buys, bids)
    local one
    for _, b in ipairs(buys or {}) do
        if b.n > 0 then
            if one then return nil end
            one = b.e
        end
    end
    if bids and bids[1] then return not (one or bids[2]) and bids[1] or nil end
    return one
end

-- The selected rows you bought from that the list does not show any more (gone: their auction IDs): what is left of one has
-- another ID (FRV-1264). It takes the row's place in the selection (FRV-1301): the auction at its price, of its variant and with the
-- units that are left, which no list before showed. Returns whether the rest of one is gone or cannot be told from others,
-- and whether one waits for a name that is still loading
local function FollowRest(gone, auctions)
    local known = U.known and U.known.ids or {}
    local ended, waits = false, false
    local function Alike(a, b)
        local x, y = U.picked[a], U.picked[b]
        return x.unit == y.unit and (x.bonus or "") == (y.bonus or "") and FM.AuctionRest(a) == FM.AuctionRest(b)
    end
    for i, id in ipairs(gone) do
        local pick, rest = U.picked[id], FM.AuctionRest(id)
        local fits, loads, wanted = {}, false, 0
        for _, e in ipairs(auctions) do
            if e.unit == pick.unit and e.qty == rest and not known[e.auctionID] and not U.picked[e.auctionID] then
                if FM.ListingLoads(e) then
                    loads = true
                elseif (e.bonus or "") == (pick.bonus or "") then
                    fits[#fits + 1] = e
                end
            end
        end
        for k = i, #gone do -- (the rests of two rows alike: whichever is whose)
            if Alike(id, gone[k]) then wanted = wanted + 1 end
        end
        if loads and not pick.loads then
            waits = true
        elseif fits[1] and #fits <= wanted and not pick.loads then
            U.picked[id], U.picked[fits[1].auctionID] = nil, pick
            pick.n, pick.left = math_min(pick.n, rest), rest
        else
            U.picked[id], ended = nil, true
        end
    end
    return ended, waits
end

-- The auctions a list of the selected row's item showed: none of them is the rest of a row you buy from later
local function Known(p, auctions)
    U.known = U.known or { ids = {} }
    if U.known.p == p then return end
    U.known.p = p
    for _, e in ipairs(auctions or FM.PurchaseAuctions(p)) do U.known.ids[e.auctionID] = true end
end

-- The selection follows the AH's answers: an auction that is not listed any more leaves it, one with fewer units left
-- counts those. With the last one gone the cheapest is next again, and a click on its way to one of them buys nothing. The rest
-- of a row you bought from stays selected (FollowRest); when it is not found and nothing else is selected Buy takes nothing until you
-- choose again (U.ended).
-- live: p is a search's answer; a snapshot lists no auctions, so it takes none away. The first part of a longer list
-- (p.partial) tells only of the auctions under the price it reached (p.upTo, nil when it is not sorted by price)
local function FollowPicked(p, bonus, live)
    local buys, bids = Picked(p, bonus)
    if not (buys and live and next(U.picked)) then
        if live then Known(p) end
        return buys, bids
    end
    local pending, auctions = FM.PurchasePending(), FM.PurchaseAuctions(p)
    local there, gone, lost, waits = {}, {}, false, false
    for _, b in ipairs(buys) do
        there[b.e.auctionID] = true
        b.pick.n = math_min(b.pick.n, b.left)
        b.pick.bonus, b.pick.loads = b.e.bonus, FM.ListingLoads(b.e)
    end
    for _, b in ipairs(bids) do there[b.auctionID] = true end
    for id, pick in pairs(U.picked) do
        local told = not p.partial or pick.unit and p.upTo and pick.unit < p.upTo
        if not there[id] then
            if not told or pending and pending.auctionID == id then -- (its purchase has no answer yet)
                waits = true
            elseif pick.unit and (FM.AuctionRest(id) or 0) > 0 then
                gone[#gone + 1] = id
            else
                U.picked[id], lost = nil, true
            end
        end
    end
    local ended, loads = FollowRest(gone, auctions)
    if not (waits or loads) then Known(p, auctions) end
    if lost or ended then PauseClicks() end
    if not next(U.picked) then
        U.picked, U.pickedTo = ended and {} or nil, nil
        U.ended = U.picked
        if not ended then return nil end
        return {}, {}
    end
    if gone[1] then return Picked(p, bonus) end
    return buys, bids
end

-- Whether auctions you selected wait and none of them can be bought now: a newer snapshot or the first part of a long list
-- does not tell of them, or all are above the price you typed
local function PickedWait(buys)
    for _, b in ipairs(buys or {}) do
        if not b.over then return false end
    end
    for _, pick in pairs(buys and U.picked or {}) do
        if pick.unit then return true end
    end
    return false
end

-- What the selected auctions cost, as FM.BuyTake tells it: every one at its own price, whatever Up to says
local function PickedTake(buys)
    local ladder, units = {}, 0
    for _, b in ipairs(buys) do
        if b.n > 0 then ladder[#ladder + 1], units = { b.e.unit, b.n }, units + b.n end
    end
    return FM.BuyTake(ladder, units, nil, FM.PlayerGold())
end

-- The first listing at or under upTo (nil: any price) that Buy leaves out because its variant is still loading, nil without one
local function FirstLoading(p, upTo)
    for _, e in ipairs(p.list or {}) do
        if FM.ListingLoads(e) and not e.ghost and not (upTo and e.unit > upTo) then return e end
    end
    return nil
end

-- The ladder without the auctions whose variant is still loading, which Buy leaves out (FM.PurchaseNext)
local function WithoutLoading(p, ladder)
    local waits
    for _, e in ipairs(p.list or {}) do
        if not e.ghost and FM.ListingLoads(e) and not FM.PurchaseAgain(e.auctionID) then
            waits = waits or {}
            waits[e.unit] = (waits[e.unit] or 0) + e.qty
        end
    end
    if not waits then return ladder end
    local out = {}
    for _, level in ipairs(ladder) do
        local left = level[2] - (waits[level[1]] or 0)
        if left > 0 then out[#out + 1] = { level[1], left } end
    end
    return out
end

-- What the bar's units cost, in the order Buy takes them: an auction whose late answer can still come goes before cheaper ones
-- (FM.PurchaseNext)
local function BarTake(p, bonus, ladder, units, upTo)
    local first = p and p.kind == "i" and FM.PurchaseNext(p, upTo, bonus)
    local again = first and ladder and FM.PurchaseAgain(first.auctionID)
    -- (a variant's ladder has none of them)
    if p and p.kind == "i" and ladder and bonus == nil then ladder = WithoutLoading(p, ladder) end
    if again then
        local order = { { first.unit, 1 } }
        for _, level in ipairs(ladder) do
            local left = level[2] - (level[1] == first.unit and 1 or 0)
            if left > 0 then order[#order + 1] = { level[1], left } end
        end
        ladder = order
    end
    local take = FM.BuyTake(ladder, units, upTo, FM.PlayerGold())
    take.loads = take.units < 1 and p ~= nil and p.kind == "i" and FirstLoading(p, upTo) ~= nil -- (nothing else at or under Up to)
    take.first = again and take.units > 0 and first.auctionID or nil -- (its line gets the first mark, FM.BuyListingLines)
    return take
end

-- A purchase of an auction ended: one unit less of it to buy, none of one that is not listed any more or that the server
-- does not find. Nothing left of the selection: the cheapest is next again, and not by a click meant for the selection. One
-- that can still be bought stays selected, also one not found before whose click the AH never got
local function PickedDone(p)
    local ghost = p.result == "again" and select(2, FM.AuctionTried(p.auctionID))
    if p.result == "lost" or ghost then PauseClicks() end -- (Buy goes on to another one)
    local pick = U.picked and U.picked[p.auctionID]
    if not pick or not (p.result == "bought" or p.result == "lost" or ghost) then return end
    -- (a row you bought from before: the list has what is left of it under another ID, FollowPicked)
    if p.result == "lost" and (FM.AuctionRest(p.auctionID) or 0) > 0 then return end
    if p.result == "bought" then pick.n = pick.n - 1 end
    if p.result == "lost" or ghost then pick.n = 0 end
    if pick.n < 1 or FM.AuctionLeft({ auctionID = p.auctionID, qty = p.listed }) < 1 then U.picked[p.auctionID] = nil end
    for _, other in pairs(U.picked) do
        if other.n > 0 and not (U.pickedTo and other.unit and other.unit > U.pickedTo) then return end
    end
    U.picked, U.pickedTo = nil, nil
    PauseClicks()
end

-- Buy waits for the name of a listing (FirstLoading): what Offer returns then
local function NamesLoad(row, auction)
    local no, color = NotListed(row, auction) -- (another item's list never tells their names)
    if no then return nil, no, auction, color end
    return nil, NAMES_LOAD, nil, WHITE
end

-- What a click on Buy buys of the selected row, from the prices the bar shows (p: the price info, at: its time, raw: the
-- answer as it came): { kind "c", units, shown (their total), take } or { kind "i", auction (its listing), units (how many
-- clicks are left) }; nil and why when it buys nothing; third the auction it would buy with the client's list (NotListed),
-- fourth the why's color
local function Offer(row, form, p, at, raw)
    local no, color = NotNow(row, at)
    if no then return nil, no, nil, color end
    local units, upTo, gold = form.units or 0, UpTo(form), FM.PlayerGold()
    local buys, bids = Picked(p, row.bonus)
    if buys then
        local first, n = nil, 0
        for _, b in ipairs(buys) do
            if b.n > 0 then
                n = n + b.n
                -- (one whose late answer can still come goes first: FM.PurchaseAgain)
                if not first or FM.PurchaseAgain(b.e.auctionID) and not FM.PurchaseAgain(first.auctionID) then first = b.e end
            end
        end
        if not first then
            -- (the rest of a row you bought from can be one of those without a name: FollowRest waits for it, FRV-1315)
            local loads = not (buys[1] or bids[1]) and next(U.picked) and FirstLoading(p)
            if loads then return NamesLoad(row, loads) end
            return nil, bids[2] and "No buyout: select one of these auctions to bid on it."
                or bids[1] and "No buyout: this auction only takes bids."
                or buys[1] and (buys[1].over and "Nothing you selected is at or under Up to." or "Type how many units to buy.")
                or next(U.picked) and "The auctions you selected are not in the listings shown yet."
                or U.picked == U.ended and ENDED
                or "Nothing selected: click an auction on the right."
        end
        if gold and first.unit > gold then return nil, "Your gold does not pay this auction." end
        no, color = NotListed(row, first)
        if no then return nil, no, first, color end
        if Loading(row, first) then return nil, LOADING, nil, WHITE end
        return { kind = "i", id = row.id, key = row.key, bonus = row.bonus, name = row.name, auction = first, units = n }
    end
    if units < 1 then
        return nil, form.cleared and "Nothing selected: click a price on the right or type how many units to buy."
            or IsNumber(row.need) and row.need <= 0 and "Nothing left to buy of it." or "Type how many units to buy."
    end
    local none = upTo and "Nothing of others at or under Up to." or "Nothing of others listed."
    if row.bidOnly and row.bidOnly > 0 and not IsNumber(row.cheapest) then
        none = "Only auctions without a buyout: click one on the right to bid on it."
    end
    if p.kind == "i" then
        local auction = FM.PurchaseNext(p, upTo, row.bonus)
        if not auction then
            if FM.PurchaseAuctions(p, row.bonus, upTo)[1] then
                none = "The AH lists these auctions but does not find them: click one on the right to try it again."
            end
            local loads = FirstLoading(p, upTo)
            if not loads then return nil, none end
            return NamesLoad(row, loads)
        end
        if gold and auction.unit > gold then return nil, "Your gold does not pay this auction." end
        no, color = NotListed(row, auction)
        if no then return nil, no, auction, color end
        if Loading(row, auction) then return nil, LOADING, nil, WHITE end
        return { kind = "i", id = row.id, key = row.key, bonus = row.bonus, name = row.name, auction = auction, units = units }
    end
    local ladder = Ladder(p, row.bonus)
    local take = FM.BuyTake(ladder, units, upTo, gold)
    if take.units < 1 then return nil, take.poor and "Your gold does not pay one unit." or none end
    if Loading(row) then return nil, LOADING, nil, WHITE end
    return { kind = "c", id = row.id, key = row.key, units = take.units, shown = take.total, upTo = upTo, take = take,
        cap = FM.PurchaseCap(ladder, take.units, upTo), info = raw, more = MoreListed(p, upTo) }
end
FM.BuyOffer = Offer -- for the tests

-- The bid box of the auction you clicked: its lowest bid until you type one. One that rises with a new answer takes no
-- click for a moment: that one was meant for the bid shown before. A bid of yours taken shows until the answer that lists it
local function BidForm(auction)
    if not (auction and IsNumber(auction.minBid)) then
        U.bid = nil
    elseif not (U.bid and U.bid.id == auction.auctionID) then
        U.bid = { id = auction.auctionID, copper = auction.minBid }
    elseif not U.bid.typed and U.bid.copper ~= auction.minBid and not FM.BidState(auction.auctionID) then
        U.bid.copper = auction.minBid
        PauseClicks()
    end
    return U.bid
end

-- What a click on Bid does: { id, key, auction, bid, at }; nil and why not, third and fourth as Offer's
local function BidOffer(row, auction, at)
    local form = U.bid
    if not (row and auction and form) or NotNow(row, at) then return nil end -- (Buy's line says the rest)
    if FM.BidState(auction.auctionID) or auction.myBid then return nil, "Your bid is the highest on this auction." end
    if form.copper < auction.minBid then return nil, "The lowest bid on this auction is " .. FM.FormatMoney(auction.minBid) .. "." end
    if auction.unit and form.copper >= auction.unit then return nil, "Use Buy: the bid reaches the buyout." end
    local gold = FM.PlayerGold()
    if gold and form.copper > gold then return nil, "Your gold does not pay this bid." end
    local no, color = NotListed(row, auction)
    if no then return nil, no, auction, color end
    if Loading(row, auction) then return nil, LOADING, nil, WHITE end
    return { id = row.id, key = row.key, bonus = row.bonus, name = row.name, auction = auction, bid = form.copper, at = at }
end

-- "20 Linen Cloth", an auction's link or name
local function What(p)
    return p.kind == "i" and LinkName(p.link, p.key, p.name) or (Count(p.units) .. " " .. Name(p.key))
end

local function Each(total, units)
    return Money(total) .. " (" .. Money(total / units) .. " each)"
end

-- The AH's own words for an error (p.detail: its number)
local function ErrorText(p)
    local util = _G.AuctionHouseUtil
    local ok, text = pcall(function() return util.GetErrorText(p.detail) end)
    return ok and type(text) == "string" and text ~= "" and (text:gsub("%.$", "")) or nil
end

-- A PlaceBid that ended without a clear answer (trade/Purchase.lua UNDECIDED), and what became of it. was = "Not bought" or
-- "No bid placed", retry = the button that tries it again
local CHECKED = ". The list is checked before anything else is bought."
local function Undecided(was, retry)
    return {
        noanswer = function() return "No answer from the AH yet" .. CHECKED end,
        gone = function() return "The AH did not find that auction" .. CHECKED end,
        refused = function(p) return "The AH says: " .. (ErrorText(p) or "refused") .. CHECKED end,
        again = function(p)
            local _, ghost = FM.AuctionTried(p.auctionID)
            if ghost then
                return was .. ": the AH lists it but does not find it. " .. retry .. " leaves it out until you click it on the right."
            end
            if p.first == "nottaken" and not p.unseen then return "Checked again: click " .. retry .. "." end
            local why = p.first == "gone" and "the AH did not find it" or p.first == "refused" and (ErrorText(p) or "the AH refused it")
                or p.first == "nottaken" and "the AH did not take the click" or "no answer came"
            if p.unseen then return was .. ": " .. why .. ", and your gold is still there." end
            return was .. ": " .. why .. ". It is still listed: " .. retry .. " tries it again."
        end,
        over = function() return was .. ": it is not listed any more." end, -- (no result: "again", and a later list without it)
        lost = function(p)
            if p.sure then return was .. ": it is not listed any more, and your gold is still there." end
            return "The AH gave no answer and shows it no more: your mail tells whether you got it."
        end,
        dropped = function() return "The AH dropped it, click again." end,
        nottaken = function(p)
            if not p.known then return "The AH did not take the click. Checking the listing..." end
            return "The game ignored the click: click " .. retry .. " again."
                .. (FM.PurchaseIgnored(p.key) >= IGNORED_MANY and " \"Open in the AH\" lists it on the Auction House's own Buy page." or "")
        end,
    }
end

-- The bar's words for a purchase that ended, nil when it has none (you chose something else, the AH closed)
local RESULT_TEXT = {
    bought = function(p)
        return GREEN .. "Bought " .. What(p) .. " for|r " .. Money(p.kind == "i" and p.buyout or p.quote or p.shown) .. GREEN .. ".|r"
    end,
    dearer = function(p)
        return "Nothing bought: the AH asks " .. Each(p.quote, p.units)
            .. (p.quote > p.upTo * p.units and ", above your Up to." or ", some of it maybe above your Up to.")
    end,
    gold = function(p) return "Nothing bought: the AH asks " .. Each(p.quote, p.units) .. ", more than your gold." end,
    noquote = function() return "Nothing bought: the AH sent no price." end,
    stray = function() return "Nothing bought: the price that came was not this purchase's." end,
    unavailable = function() return "Nothing bought: the AH no longer sells these units." end,
    expired = function(p) return "Nothing bought: the price of " .. Money(p.quote) .. " ran out before the second click." end,
    failed = function() return "Nothing bought: the AH refused it." end,
    other = function() return "Nothing bought: another window started a purchase." end,
    lost = function() return "No answer came, and your gold is still there: you can buy again." end,
    dropped = function() return "The AH dropped it, click again." end,
    left = function(p) return "Nothing bought: the AH asked " .. Each(p.quote, p.units) .. ", more than the total shown." end,
    -- (a commodity's confirm: an auction's own texts below)
    noanswer = function() return "No answer from the AH: check your mail before you buy it again." end,
    combat = function() return "Nothing bought: a fight started." end,
    error = function() return "Nothing bought: the client refused the call." end,
}
-- The same for a bid
local BID_TEXT = {
    placed = function(p)
        return GREEN .. "Bid|r " .. Money(p.bid) .. GREEN .. " on " .. What(p) .. GREEN .. ": bound until you are outbid or win.|r"
    end,
    error = function() return "No bid placed: the client refused the call." end,
}
local AUCTION_TEXT = Undecided("Not bought", "Buy")
for result, text in pairs(Undecided("No bid placed", "Bid")) do BID_TEXT[result] = text end

-- (FRV-1310: the list that decides it can be there a moment after the click, so "Buy waits" was never seen)
local function ListChanged(p)
    return (p.bid and "No bid placed" or "Nothing bought") .. ": the list had just changed, it was checked again."
end

local function ResultText(p)
    if p.first == "unknown" and (p.result == "again" or p.result == "lost") then -- (nothing was asked)
        return not FM.PurchaseDeaf(p.key) and ListChanged or nil
    end
    -- (after DEAF such clicks the bar's own line says what to do, NotNow)
    if (p.result == "nottaken" or p.result == "again" and p.first == "nottaken") and FM.PurchaseDeaf(p.key) then return nil end
    return p.bid and BID_TEXT[p.result] or p.kind == "i" and AUCTION_TEXT[p.result] or not p.bid and RESULT_TEXT[p.result] or nil
end

-- after these the listings shown are not the AH's any more: the item is checked again at once
local CHECK_AGAIN = { dearer = true, gold = true, noquote = true, stray = true, unavailable = true, expired = true,
    left = true, failed = true, noanswer = true, error = true }

-- Whether the purchase's row is the one the bar shows: selected and still in the list (KeepSelected keeps the selection a
-- moment longer than the row)
local function Seen(p)
    local row = SelectedRow()
    return row ~= nil and row.id == p.id_row
end

-- The item of a purchase is checked again in so many seconds
local function CheckAgain(p, wait)
    U.again[AskId(p.key, p.bonus)] = { key = p.key, bonus = p.bonus, at = GetTime() + wait }
end

-- A purchase of the tab moved on (p.result nil: its stage) or ended
local function OnPurchase(p)
    U.word = nil -- (what the purchase does says more)
    if not p.result then
        -- a dearer total asks for a click on the row you see: another one chosen, the row gone from the list (a search typed)
        -- or the tab hidden meanwhile, it is given up
        if p.stage == "click" and not (Seen(p) and FM.ahOpen and Shown()) then return FM.PurchaseStop("left") end
        return UpdateBar()
    end
    if p.result == "stopped" then return end -- you chose something else: the tab is being drawn for that
    local text = ResultText(p)
    local of = p.result ~= "bought" and p.result ~= "placed" and not Seen(p) and (What(p) .. ": ") or "" -- not the row you see
    local again = p.result == "again" and p.first ~= "unknown" and p or nil
    U.said = text and { text = of .. text(p), t = GetTime(), stays = true, again = again, of = of } or nil
    local undecided = p.kind == "i" and FM.PurchaseUndecided(p.key)
    if undecided and undecided.p == p then -- (a late "bought" of another auction counts at once)
        -- the list tells what happened, from the moment its search can: at once on the row you see, else once
        U.recheckAt = nil
        if Seen(p) then Recheck() else CheckAgain(p, math_max(0, undecided.at - GetTime())) end
    elseif p.result == "bought" then
        FM.BuyBought(p.key, p.units, p.bonus, type(p.id_row) == "string" and p.id_row:match("^[^|]+") or nil)
        local form = U.form
        if form and form.id == p.id_row and form.unitsSet then
            form.units = (form.units or 0) - p.units
            if form.units < 1 then form.unitsSet = nil end -- bought what you typed: Need again
        end
        if p.kind == "c" then PauseClicks() end -- auctions are bought one per click, as fast as you click
        if p.kind == "i" then PickedDone(p) end
        -- (not to the next row while auctions you selected wait)
        if U.selected == p.id_row and not U.picked then U.advance = { pos = p.pos, t = GetTime() } end
        CheckAgain(p, p.kind == "c" and 0 or BOUGHT_AGAIN)
    elseif p.result == "placed" then
        if U.bid and U.bid.id == p.auctionID then U.bid.typed = nil end
        CheckAgain(p, BOUGHT_AGAIN)
    elseif CHECK_AGAIN[p.result] then
        CheckAgain(p, 0)
    end
    if p.kind == "i" and not p.bid and p.result ~= "bought" then PickedDone(p) end
    if Shown() then Refresh() end
    UpdateBar()
end

-- Why a click just did nothing: the bar says it before anything else for a moment (FRV-1041). Always false, the click's result
local function Word(text, seconds)
    U.word = { text = text, till = GetTime() + (seconds or WORD_SHOWN) }
    UpdateBar()
    return false
end

-- The bar offers something else than when the click was aimed: PauseClicks, or a row or an amount that moved since the last draw
local CHANGED, CHANGED_SHOWN = "The bar just changed: look at it, then click again.", 1 -- (what the last purchase did comes back soon)

-- A purchase of the tab went out, or the bar says why not (what changed since it was drawn)
local function Went(ok, p)
    if not ok and not p.result then UpdateBar() end
    return ok
end

-- A click on Buy: the second click of a price that waits for it, else what the bar offers, exactly as it was drawn (what
-- the server asks is checked against it). true when a purchase call went out
function FM.BuyClick()
    local pending = FM.PurchasePending()
    Touch()
    U.word = nil
    if pending then
        if pending.owner ~= "buy" or not Seen(pending) then return Word("Buy waits: another purchase waits for its answer.") end
        if pending.stage ~= "click" then return Word("Buy waits: this purchase is on its way.") end
        if not FM.PurchaseReady() then return Word("The AH's price just changed: read it, then click Confirm.") end
        if FM.AHClickWaits() then return Word(FM.AH_LAST_CLICK) end
        return FM.PurchaseConfirm()
    end
    local offer = U.offer
    if U.lost or offer and offer.kind == "i" and not FM.ListShows(offer.key, offer.auction.bonus) then
        UpdateBar() -- (another item was searched a moment ago, or the button reads "Check")
        KeepList()
        UpdateBar()
        return false
    end
    if ClicksPaused() then return Word(CHANGED, CHANGED_SHOWN) end
    if not (offer and offer.id == U.selected) then return Went(false, {}) end -- (the button was off: the line says why)
    if FM.AHClickWaits() then return Word(FM.AH_LAST_CLICK) end
    U.said, U.first = nil, nil
    if U.form then U.form.follow = nil end -- an answer after this purchase is no reason to pay more
    local p = { owner = "buy", on = OnPurchase, key = offer.key, bonus = offer.bonus, id_row = offer.id, pos = 1 }
    for i, row in ipairs(U.rows) do
        if row.id == offer.id then p.pos = i end -- its place, for the row after it
    end
    if offer.kind == "i" then
        local a = offer.auction
        p.name = offer.name
        p.units, p.auctionID, p.buyout, p.listed, p.link, p.variant = 1, a.auctionID, a.unit, a.listed or a.qty, a.link, a.bonus
        return Went(FM.PurchaseAuction(p), p)
    end
    p.itemID = FM.ItemIDFromKey(offer.key)
    p.units, p.shown, p.cap, p.upTo, p.info = offer.units, offer.shown, offer.cap, offer.upTo, offer.info
    return Went(FM.PurchaseCommodity(p), p)
end

-- A click on Bid: one bid on the auction you clicked, exactly as it was drawn. true when the call went out
function FM.BuyBidClick()
    local offer, form = U.bidOffer, U.bid
    Touch()
    U.word = nil
    if FM.PurchasePending() then return Word("Bid waits: another purchase waits for its answer.") end
    if ClicksPaused() then return Word(CHANGED, CHANGED_SHOWN) end
    if not (offer and form) then return Went(false, {}) end
    if FM.AHClickWaits() then return Word(FM.AH_LAST_CLICK) end
    local money, bar = FM.MoneyInput, U.frame.buyBar
    -- another row or auction meanwhile, or an amount typed that the bar does not know yet
    if offer.id ~= U.selected or not (U.picked and U.picked[offer.auction.auctionID])
        or form.copper ~= offer.bid or money.Read(bar.bidBox) ~= offer.bid or not FM.ListShows(offer.key, offer.auction.bonus) then
        return Word(CHANGED, CHANGED_SHOWN)
    end
    U.said = nil
    local a = offer.auction
    local p = { owner = "buy", on = OnPurchase, key = offer.key, id_row = offer.id, bonus = offer.bonus, units = 1, auctionID = a.auctionID,
        bid = offer.bid, minBid = a.minBid, buyout = a.unit, link = a.link, name = offer.name, variant = a.bonus }
    return Went(FM.PurchaseBid(p), p)
end

local SCAN_LOADS = WHITE .. FM.SCAN_LIST_LOADS .. "|r"

-- The bar's second line: the purchase on its way, what the last one did (until your next click), what the next click buys or
-- why there is none
-- waits: Units is locked for the auctions you selected (PickedWait); color: that of why, bidColor: of bidWhy (yellow without)
local function StatusText(offer, why, at, bidWhy, waits, color, bidColor)
    if U.word and GetTime() < U.word.till then return ORANGE .. U.word.text .. "|r" end
    local pending = FM.PurchasePending()
    if pending and pending.owner == "buy" then
        if pending.stage == "click" then
            return ORANGE .. "The AH asks " .. "|r" .. Each(pending.quote, pending.units) .. ORANGE .. " now, not|r "
                .. Money(pending.shown) .. ORANGE .. ": Confirm buys at it.|r"
        end
        return WHITE .. (pending.bid and "Bidding on " or "Buying ") .. What(pending) .. WHITE .. "...|r"
    end
    local parts = {}
    local alone = U.said ~= nil and GetTime() - U.said.t < SAID_KEEP
    if U.said and (alone or U.said.stays) then parts[1] = U.said.text end
    if bidWhy then
        if not alone then parts[#parts + 1] = FM.InColor(bidColor or YELLOW, bidWhy) end -- why Bid is off, for the auction you clicked
    elseif why then
        -- what the last purchase did says more than that the next price is being checked
        if not (alone and FM.ahOpen) or FM.PurchaseBlocked() or U.lost or waits or why == LOADING or why == ENDED then parts[#parts + 1] = FM.InColor(color or YELLOW, why) end
    elseif FailedText(offer.key, offer.bonus) then
        parts[#parts + 1] = ORANGE .. "The AH did not answer: these prices are " .. FM.FormatAge(FM.Now() - at) .. " old.|r"
    elseif offer.kind == "i" and FM.ScanListLoads() then
        parts[#parts + 1] = SCAN_LOADS
    elseif offer.kind == "i" then
        parts[#parts + 1] = GREY .. "Next: |r" .. LinkName(offer.auction.link, offer.key, offer.name) .. GREY .. " for |r" .. Money(offer.auction.unit)
            .. (offer.units > 1 and (GREY .. ", one per click, " .. Count(offer.units) .. " to go|r") or "")
    else
        local take = offer.take
        if take.short > 0 then
            local more = offer.more and not take.poor -- a first batch: no word of "only"
            parts[#parts + 1] = ORANGE .. (take.poor and "Your gold pays " or more and "" or "Only ") .. Count(take.units)
                .. (take.poor and "" or (offer.upTo and " at or under Up to" or " listed"))
                .. (more and " in the part the AH sent" or "") .. "|r"
        end
        local p = BP.PriceOf(offer.key, offer.bonus)
        local old = FM.ListingsOld(offer.key, offer.bonus, p)
        local loads = FM.ScanListLoads()
        if old or not loads then
            parts[#parts + 1] = GREY .. (old and "Prices " .. FM.OLD_LIST_TEXT[old] or "Checked " .. FM.FormatAge(FM.Now() - at) .. " ago") .. "|r"
        end
        if loads then parts[#parts + 1] = SCAN_LOADS end
    end
    return table.concat(parts, GREY .. "  ·  |r")
end

-- The button opens the item in the AH's own window: a call was blocked, or the client takes no click for it (FRV-1123)
local function OpensAH(key)
    return FM.PurchaseBlocked() or key ~= nil and FM.PurchaseDeaf(key)
end

-- "Open in the AH" stands beside Buy, which goes on trying: the game ignored one click after another (FRV-1265)
local function OffersAH(key)
    return key ~= nil and FM.ahOpen == true and not OpensAH(key) and FM.PurchaseIgnored(key) >= IGNORED_MANY
end

-- Handed on to the files after this one
BP.KeepLoaded, BP.NameListings, BP.OffersAH = KeepLoaded, NameListings, OffersAH
BP.Picked, BP.Chosen, BP.FollowPicked, BP.PickedWait = Picked, Chosen, FollowPicked, PickedWait
BP.PickedTake, BP.BarTake, BP.Offer, BP.BidForm, BP.BidOffer, BP.BID_TEXT = PickedTake, BarTake, Offer, BidForm, BidOffer, BID_TEXT
BP.AUCTION_TEXT, BP.Seen, BP.StatusText, BP.OpensAH, BP.Word = AUCTION_TEXT, Seen, StatusText, OpensAH, Word

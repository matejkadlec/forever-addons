local _, FM = ...

-- Your own trading: posts, your auctions (sold / cancelled / expired), AH chat messages,
-- sale invoices from the mailbox and your gold. This is the ground truth for "how fast does my
-- stuff sell at which price".
--
-- R.posts    "t,char,key,qty,unit,duration,kind[,auctionID[,paid,calc]]"    kind: i item, c commodity, b bid only
--            paid, calc (1.70, FRV-226) = the post's deposit: paid the gold that left you after the post (empty when
--            that could not be told), calc what the client's calculator said at the post (a commodity at least 1c;
--            1.70 to 1.75 raised it to the 1s the AH no longer took since 2026-11-18, FRV-242, and those lines keep
--            it). A line only grows at its end (trade/Pool.lua's mark of the newest post relies on it): the
--            auction ID, then both deposit fields together; without an auction ID its field is empty
-- R.events   "t,char,kind,..."
--              chat:  sold | expired | removed | won | outbid  ,itemName
--              owned: osold | ocancel | ogone ,key,qty,buyout,auctionID,prev[,s[,nth[,mail]]]  (prev = the list
--                     before, 1.15.14 on; "s" (1.38) = an osold line of a row the list showed sold, without it the
--                     auction was gone from the list and could not have run out; nth (1.38.5, FRV-109) = which of the
--                     auction's sold rows of these units and price the line is: a second part of the same size and
--                     price is nth 2, a line written again after a list that lacked the row has the nth of the first;
--                     mail (1.38.8) = when the row's mail goes out (the list's time + its seconds left): the row is
--                     listed until then, so only before it can the same line come again. Since 1.40.6 (FRV-118) a
--                     new sale whose row takes the place of a row of the same units and price whose mail went out
--                     has that row's nth: the same line is the same sale only with a mail time within 2 minutes)
--                     opart ,key,qtySold,buyout,auctionID (part of a commodity auction bought)
--                     ocancel (1.88, FRV-51) also comes at once when the AH says an auction was cancelled
--                     (AUCTION_CANCELED): prev = the list that had it, or its post's time; the auction leaves that list.
--                     Since 1.91.3 (FRV-315) the first read after it takes the units its new sold rows hold (bought
--                     before the cancel) off that line's qty, rewritten in place. The client fires that event for a
--                     sale and an expiry too: until 1.215.0 each of them was logged as a cancel; since then the AH's
--                     own word next to it (nsold, nexpired) tells them apart, and FM.RepairCancels mended the older
--                     lines once (FRV-826)
--                     ogone = vanished while you were away and could have expired: the mail tells which
--                     (oexpire in data from before 1.2.0 meant the same as ogone)
--                     buyout is the unit price for commodities, the auction's buyout for items (an osold line
--                     written from a sold row before 1.38 holds the sale's total instead, FRV-106)
--              mail:  mexpired | mcancelled ,itemName
--              notification (1.88.1, FRV-51): nsold | nexpired ,itemName,auctionID,second  the AH's own word that one
--                     of your auctions sold or expired (AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION, at the AH or anywhere
--                     else while you are online; the client writes its chat line itself, no CHAT_MSG_SYSTEM comes);
--                     auctionID empty when the event gives none; second (1.88.2) = the seconds into the stamp's minute
-- R.invoices "t,char,type,itemName,player,qty,bid,buyout,deposit,ahCut,read"  (t = when the mail was sent,
--            read = when you read it, from 1.15.13; the Profit tab books the money then)
--            on Forever "bid" is the money of the sale (total) and "buyout" holds the quantity for
--            commodity sales, so readers should use bid as the sale total
-- R.gold     "t,char,copper"
-- R.owned[char] = { t = seconds, list = "aid:key:qty:buyout:status:secondsLeft,...", v = 2 }
--            status "s" = sold, its mail not sent yet (secondsLeft = until it is): the client gives such a row the
--            sale's units and its total, and a stack sold in parts one row per part, all with the auction's ID (seen
--            in the maintainer's lists of 2026-11-22). v = 2 (1.38, FRV-106): a sold row's buyout is stored per
--            unit like a running one's; lists without v hold the total there. full (1.38.5, FRV-109) = what
--            C_AuctionHouse.HasFullOwnedAuctionResults said of the list: 1 complete, 0 taken as it was after 5 s of
--            no, nil the client cannot tell. Every sold row the list before did not have (by auction ID, units and
--            price; of that list only the rows whose seconds left reach past the gap between the two, FRV-118) is one
--            osold line marked "s"; the running row's fall beyond the units of those rows is an opart. bonus (1.88.1,
--            FRV-51) = "aid=bonusKey,..." the "of the ..." of each auction whose link was loaded (FM.GearBonusKey of
--            FM.GearVariant, "" for none): the Auctions tab tells a gear variant's Undercut by it. q (1.132, FRV-470)
--            = when the last request for the list went out before this read (C_AuctionHouse.QueryOwnedAuctions, by
--            ForeverFreeMarket or Blizzard's Auctions tab; seconds, 0 when none went out this session): the list holds
--            what you posted before then, so a post made later that it lacks has not ended (scan/Worth.lua). A list
--            without q (before 1.132) counts as asked for when it was read. secondsLeft 0 = the client gave none
--            (timeLeftSeconds is nilable): FM.OwnedRowEnds says how long such a row runs. bids (1.210.5, FRV-755) =
--            "aid,..." the running auctions without a buyout, whose row holds the bid: no price of yours to list at
--            (FM.OwnCheapest); missing when there are none. starts (1.219, FRV-810) = "aid=bid,..." the starting bid of
--            each running auction that has a buyout too and no bidder yet; missing when there are none
-- R.mailVisit[char] (1.88.1, FRV-51) = when the character last opened a mailbox: AH mail that came before is taken

local Enc, Dec = FM.Enc, FM.Dec
local math_floor = math.floor
local table_concat = table.concat
local type = type
local tostring = tostring
local pairs = pairs
local ipairs = ipairs

local function Clean(text)
    if type(text) ~= "string" or FM.IsSecret(text) then return "" end
    return (text:gsub("[,;|]", " "))
end

---------------------------------------------------------------- posts

-- Your posts, auctions and their events go into the bucket of the Auction House they are at (FRV-896, core/House.lua)
local function BucketOf(house)
    return FM.InHouse(house, FM.R)
end

local function LogEvent(r, line)
    r.events[#r.events + 1] = line
    FM.CapList(r.events, FM.LIMITS.eventsMax)
end

local pendingPosts = {} -- indexes into R.posts waiting for their auction ID: { index, at, house }

-- What a post's deposit really was (FRV-226). Until 1.69 every deposit was worked out by a rule (FM.Deposit: a share
-- of the vendor price), which the sale mails showed to be off for about one auction in nine. Two numbers are kept
-- with the post instead:
--   * calc: what the client's own calculator says for the post right when it is made (the number Blizzard's sell
--     page shows): C_AuctionHouse.CalculateCommodityDeposit, at least the 1c a commodity post pays (until 1.75 the
--     1s the AH took until 2026-11-17: FRV-216, FRV-242), C_AuctionHouse.CalculateItemDeposit for single auctions
--   * paid: the gold that left you after the post: every fall of your gold (PLAYER_MONEY) from the post on belongs to
--     it, until the next post, 3 quiet seconds (a post of several auctions makes them one after another: each new
--     auction and each fall starts the 3 s again), the AH closing or a logout. A purchase or a cancel asked for in
--     that time (FM.AHTrafficCount) ends it without a number: its gold cannot be told from the deposit's
-- Which of the two the AH really takes is only seen in the game, so both are saved and the readers take paid, then
-- calc (FM.PostDepositKnown, trade/Cost.lua). The line's fields are appended when the post is settled.
-- The auction ID comes first (review round 1 of PR 94): the AH can answer a post late (a slow AH, a post it asks to
-- confirm), and the ID is what the auction list is matched by. While a post still waits for its ID (ID_WAIT, as
-- before 1.70) the quiet seconds settle nothing; a post that the next one overtakes before its ID came keeps
-- waiting for it and gets no deposit fields (the mails and the rule say its deposit); only the wait's end, the AH
-- closing or a logout write the fields behind an empty ID.
local POST_QUIET = 3   -- seconds without a new auction or a fall of your gold before a post's deposit is settled
local POST_LONGEST = 60 -- and at most this long after the post
local ID_WAIT = 30     -- seconds a post's auction ID is waited for (AUCTION_HOUSE_AUCTION_CREATED)
local DEPOSIT_LEAST = 1 -- 1c: the least a commodity post pays (trade/Cost.lua; 1s until 2026-11-18, FRV-242)
local moneyLast -- your gold at the last PLAYER_MONEY (or at the last post)
local openPost  -- the post the next falls belong to: { index, base, at, touched, paid, calc, buys, cancels, aid, mixed, house }

local function Money()
    local money = GetMoney and GetMoney()
    if type(money) ~= "number" or FM.IsSecret(money) then return nil end
    return money
end

-- The gold the AH takes for a purchase, a post or a cancel leaves you when it answers, a moment after the request: you may
-- have closed the window by then, and the fall looked like a repair ("Bags and bank", FRV-950). So each request that takes
-- gold waits for one fall, at most as long as a post waits for its auction ID (ID_WAIT), and a fall takes the oldest along.
-- Gold that comes in, and a fall no request waits for, is yours. A request the AH refused waits in vain: the next fall
-- within that time counts as its own
local goldWaits = {} -- when each of them was asked for (GetTime()), oldest first
local function WaitForGold(count)
    moneyLast = moneyLast or Money() -- (the session's first fall is seen as one)
    for _ = 1, math.min(type(count) == "number" and count or 1, 200) do goldWaits[#goldWaits + 1] = GetTime() end
end

-- Whether a fall of your gold is what a request waited for
local function AHTookGold()
    while goldWaits[1] and GetTime() - goldWaits[1] >= ID_WAIT do table.remove(goldWaits, 1) end
    return table.remove(goldWaits, 1) ~= nil
end

-- The calculator's answer for a post, nil when it gives none
local function CalculatedDeposit(itemLocation, key, duration, quantity, kind)
    local ah = C_AuctionHouse
    if not ah or type(duration) ~= "number" then return nil end
    local ok, value
    if kind == "c" then
        local id = FM.ItemIDFromKey(key)
        if not (id and ah.CalculateCommodityDeposit) then return nil end
        ok, value = pcall(ah.CalculateCommodityDeposit, id, duration, quantity)
    else
        if not (itemLocation and ah.CalculateItemDeposit) then return nil end
        ok, value = pcall(ah.CalculateItemDeposit, itemLocation, duration, quantity)
    end
    if not ok or type(value) ~= "number" or FM.IsSecret(value) or value ~= value or value < 0 then return nil end
    value = math_floor(value + 0.5)
    if kind == "c" and value < DEPOSIT_LEAST then value = DEPOSIT_LEAST end
    return value
end

-- The open post's line in R.posts: where it was written, else (the log was capped since) the newest line that begins
-- with its first seven fields
local function PostLine(posts, p)
    local function Is(line)
        return type(line) == "string" and (line == p.base or line:sub(1, #p.base + 1) == p.base .. ",")
    end
    if Is(posts[p.index]) then return p.index end
    for i = #posts, math.max(1, #posts - 50), -1 do
        if Is(posts[i]) then return i end
    end
    return nil
end

-- Where the post still waits for its auction ID in pendingPosts, nil once the ID is in its line
local function WaitsForID(p)
    for i, e in ipairs(pendingPosts) do
        if e.index == p.index and e.house == p.house then return i end
    end
    return nil
end

-- Settles the open post: it takes no more gold, and its two deposit fields go to the end of its line, after the
-- auction ID. final = no ID can come any more (the wait is over, the AH closed, a logout): the fields then follow an
-- empty one. Not final and still waiting for its ID: nothing is written, so the ID can still take its place
local function ClosePost(final)
    local p = openPost
    openPost = nil
    if not p then return end
    local paid = (not p.mixed and p.paid and p.paid > 0) and p.paid or nil
    -- a post of several auctions that was not seen to make all of them: what left so far is no whole deposit
    if p.total and (p.created or 0) < p.total then paid = nil end
    if not (paid or p.calc) then return end
    local waiting = WaitsForID(p)
    if waiting and final ~= true and GetTime() - p.at < ID_WAIT then return end
    local posts = BucketOf(p.house).posts
    local i = PostLine(posts, p)
    if not i then return end
    -- only a line without them yet: seven fields, or eight with the auction ID
    local _, commas = posts[i]:gsub(",", "")
    if commas > 7 then return end
    -- no auction ID can follow the deposit fields: the post no longer waits for one
    if waiting then table.remove(pendingPosts, waiting) end
    posts[i] = posts[i] .. (commas == 6 and "," or "") .. "," .. (paid and Enc(paid) or "") .. "," .. (p.calc and Enc(p.calc) or "")
    FM.postsVersion = (FM.postsVersion or 0) + 1
    FM.ViewChanged() -- (the rows count your posts by that number, FRV-767)
    if FM.PerfChanged then FM.PerfChanged() end
end
FM.ClosePost = ClosePost

-- Something of the open post happened (it was made, an auction of it was created, gold left): it is settled after
-- POST_QUIET seconds without another such moment, unless it still waits for its auction ID (its answer is late: the
-- ID and the gold are still to come). One timer per moment, which acts only when it is still the last
local function TouchPost()
    local p = openPost
    if not p then return end
    p.touched = GetTime()
    if not (C_Timer and C_Timer.After) then return end
    C_Timer.After(POST_QUIET, function()
        if openPost ~= p or GetTime() - p.touched < POST_QUIET - 0.05 then return end
        if WaitsForID(p) and GetTime() - p.at < ID_WAIT then return end
        -- a post of several auctions still makes them (its next step comes later than the quiet seconds)
        if p.total and (p.created or 0) < p.total and GetTime() - p.at < POST_LONGEST then return end
        ClosePost()
    end)
end

-- Whether the open post may still take a fall of your gold: not after a purchase or a cancel was asked for, and not
-- after POST_LONGEST (a post of several auctions that still runs then: what left before is only a part). Either way
-- its number is dropped (mixed) and the line keeps the calculator's answer alone (review round 4 of PR 94: the time
-- limit used to keep the partial sum)
local function PostTakes(p)
    if FM.AHTrafficCount and (FM.AHTrafficCount("buy") ~= p.buys or FM.AHTrafficCount("cancel") ~= p.cancels) then
        p.mixed = true
        return false
    end
    if GetTime() - p.at > POST_LONGEST then
        p.mixed = true
        return false
    end
    return true
end

FM.On("PLAYER_MONEY", function()
    local money = Money()
    -- 0 is what GetMoney answers while the character logs out (the gold log skips it too): no fall of your gold
    if not money or money == 0 then return end
    local fall = moneyLast and (moneyLast - money) or 0
    moneyLast = money
    -- gold you took out of your mail: a new plan has it to spend, where its trigger is ticked (FRV-721)
    if fall < 0 and FM.MailOpen() and FM.DataMoved and FM.AutoTrigger("mail") then FM.DataMoved("mail") end
    local p = openPost
    local atAH = fall > 0 and (FM.ahOpen or not FM.MailOpen()) and AHTookGold()
    -- gold alone (FRV-769): no purchase, post or cancel (the AH is closed and owes none) and no mail explains it
    if fall ~= 0 and not (p or atAH or FM.ahOpen or FM.MailOpen()) and FM.GoldMoved then FM.GoldMoved() end
    if not p or fall <= 0 then return end
    if not PostTakes(p) then
        ClosePost()
        return
    end
    p.paid = (p.paid or 0) + fall
    TouchPost()
end)
-- a post of several auctions: each one made keeps the post open, and how many of how many are made tells whether
-- the gold that left is the whole deposit (created, total: ClosePost and the quiet timer read them)
FM.On("AUCTION_MULTISELL_UPDATE", function(created, total)
    local p = openPost
    if p and type(created) == "number" and type(total) == "number" and not FM.IsSecret(created) and not FM.IsSecret(total) then
        p.created, p.total = created, total
    end
    for i = 1, #goldWaits do goldWaits[i] = GetTime() end -- the rest of them take their gold later still
    TouchPost()
end)
-- it ended early: no more auctions come, what left is all that left
FM.On("AUCTION_MULTISELL_FAILURE", function()
    local p = openPost
    if p and p.total then p.total = p.created or 0 end
    TouchPost()
end)
FM.On("AUCTION_HOUSE_CLOSED", function() ClosePost(true) end)
FM.On("PLAYER_LOGOUT", function() ClosePost(true) end)

-- Your posts of this session with their second (the log's stamps are minutes)
local postedNow = {}

-- The units of an item a character listed since `since` (time()): a Stock pick's progress (FRV-626). The log from the
-- next minute on, this session's posts for the minute of `since` itself
function FM.PostedSince(key, since, char)
    local from = math.floor((since - FM.EPOCH) / 60)
    local n = 0
    for _, p in ipairs(postedNow) do
        if p.key == key and p.t >= since and math.floor((p.t - FM.EPOCH) / 60) == from then n = n + p.n end
    end
    char = char or FM.PlayerName()
    for _, r in ipairs(FM.Ledgers(FM.R())) do -- at any Auction House (FRV-896)
        local posts = r.posts or {}
        for i = #posts, 1, -1 do
            local stamp, who, k, qty = posts[i]:match("^([^,]*),([^,]*),([^,]*),([^,]*)")
            local t = stamp and Dec(stamp)
            if t and t <= from then break end
            if t and k == key and who == char then n = n + (Dec(qty) or 0) end
        end
    end
    return n
end

local function RecordPost(itemLocation, duration, quantity, unit, kind)
    local link = C_Item and C_Item.GetItemLink and itemLocation and C_Item.GetItemLink(itemLocation)
    local key = FM.KeyFromLink(link)
    if not key or type(quantity) ~= "number" or type(unit) ~= "number" then return end
    -- the post before this one is settled: the gold that leaves from now on is this one's
    ClosePost()
    local house = FM.openHouse
    local posts = BucketOf(house).posts
    local base = table_concat({ FM.Stamp(), FM.PlayerName(), key, Enc(quantity), Enc(unit),
        tostring(duration or ""), kind }, ",")
    posts[#posts + 1] = base
    postedNow[#postedNow + 1] = { t = FM.Now(), key = key, n = quantity }
    pendingPosts[#pendingPosts + 1] = { index = #posts, at = GetTime(), house = house }
    moneyLast = Money() or moneyLast
    openPost = { index = #posts, base = base, at = GetTime(), house = house, calc = CalculatedDeposit(itemLocation, key, duration, quantity, kind),
        buys = FM.AHTrafficCount and FM.AHTrafficCount("buy") or 0, cancels = FM.AHTrafficCount and FM.AHTrafficCount("cancel") or 0 }
    TouchPost()
    -- a post whose auction ID never comes is settled when the wait for it is over. Only such a post: one that has
    -- its ID is the quiet timer's, which leaves a post of several auctions open while it still makes them (review
    -- round 5 of PR 94: this timer closed such a post at 30 s and its later falls were lost)
    local p = openPost
    if C_Timer and C_Timer.After then
        C_Timer.After(ID_WAIT, function()
            if openPost == p and WaitsForID(p) and GetTime() - p.at >= ID_WAIT - 0.05
                and GetTime() - p.touched >= POST_QUIET - 0.05 then
                ClosePost(true)
            end
        end)
    end
    FM.postsVersion = (FM.postsVersion or 0) + 1
    -- your listings are an input of the picks: with their trigger ticked they are planned again (FRV-721), else Refresh's
    -- tooltip names your posts since the plan
    FM.listingsVersion = (FM.listingsVersion or 0) + 1
    if FM.DataMoved then FM.DataMoved("post") end
    FM.CapList(posts, FM.LIMITS.postsMax)
    FM.InHouse(house, FM.KeepDepth, key, "p")
    if FM.PickPosted then FM.PickPosted(key) end -- its Stock pick is accepted (FRV-626, trade/PickState.lua)
    FM.LearnName(key, link and link:match("%[(.-)%]"))
    if FM.AuctionsChanged then FM.AuctionsChanged() end -- the Auctions tab lists the post at once (FRV-136)
end

local function HookPosting()
    local ah = C_AuctionHouse
    if not ah or FM.postingHooked then return end
    FM.postingHooked = true
    -- what takes gold (WaitForGold), whoever asks for it; a post of several items is one auction and one deposit each
    local function Takes(name, count)
        if ah[name] then hooksecurefunc(ah, name, function(...) WaitForGold(count and count(...) or 1) end) end
    end
    Takes("PostItem", function(_, _, quantity) return quantity end)
    Takes("PostCommodity")
    Takes("ConfirmCommoditiesPurchase")
    Takes("PlaceBid")
    -- a cancel costs something only once a bid is on the auction
    Takes("CancelAuction", function(auctionID)
        local ok, cost = pcall(ah.GetCancelCost, auctionID)
        return ok and not FM.IsSecret(cost) and cost == 0 and 0 or 1
    end)
    for _, name in ipairs({ "ConfirmPostItem", "ConfirmPostCommodity" }) do -- the post asked back: its gold leaves from now on
        if ah[name] then
            hooksecurefunc(ah, name, function()
                if goldWaits[1] then goldWaits[#goldWaits] = GetTime() else WaitForGold() end
            end)
        end
    end
    if ah.PostItem then
        hooksecurefunc(ah, "PostItem", function(itemLocation, duration, quantity, bid, buyout)
            local ok, err = pcall(RecordPost, itemLocation, duration, quantity, buyout or bid, buyout and "i" or "b")
            if not ok and geterrorhandler then geterrorhandler()(err) end
        end)
    end
    if ah.PostCommodity then
        hooksecurefunc(ah, "PostCommodity", function(itemLocation, duration, quantity, unitPrice)
            local ok, err = pcall(RecordPost, itemLocation, duration, quantity, unitPrice, "c")
            if not ok and geterrorhandler then geterrorhandler()(err) end
        end)
    end
end

FM.On("AUCTION_HOUSE_AUCTION_CREATED", function(auctionID)
    if type(auctionID) ~= "number" then return end
    while #pendingPosts > 0 do
        local p = table.remove(pendingPosts, 1)
        local posts = BucketOf(p.house).posts
        if GetTime() - p.at < 30 and posts[p.index] then
            posts[p.index] = posts[p.index] .. "," .. Enc(auctionID)
            FM.postsVersion = (FM.postsVersion or 0) + 1
            TouchPost() -- an auction of the open post was made: its gold may still be on its way
            return
        end
    end
    TouchPost()
end)

---------------------------------------------------------------- your auctions

local OWNED_SOLD = (Enum and Enum.AuctionStatus and Enum.AuctionStatus.Sold) or 1

-- A saved list -> aid -> its running row, else its first sold row (one entry per auction, for the readers that only
-- ask whether an auction is listed and what still runs), and the sold rows one by one, each with its aid: a stack
-- sold in parts has a sold row per part, all with the auction's ID, next to its running rest (FRV-109; until 1.38.5
-- the last row of an auction replaced the others)
local function ParseOwned(list)
    local out, sold = {}, {}
    for _, entry in ipairs(FM.Split(list or "", ",")) do
        local f = FM.Split(entry, ":")
        if f[1] and f[1] ~= "" then
            -- aid:key:qty:buyout:status:left, read from the end (keys before 1.1.1 could contain ":")
            local n = #f
            local row = { aid = f[1], key = table_concat(f, ":", 2, n - 4), qty = f[n - 3], buyout = f[n - 2],
                status = f[n - 1], left = Dec(f[n]) or 0 }
            if row.status == "s" then sold[#sold + 1] = row end
            if not out[f[1]] or (out[f[1]].status == "s" and row.status ~= "s") then out[f[1]] = row end
        end
    end
    return out, sold
end

-- A row's seconds left for ordering: one the client did not give (or a secret value) sorts last
local function LeftOrder(row)
    local left = row.left
    if type(left) ~= "number" or FM.IsSecret(left) then return math.huge end
    return left
end

-- The rows of a list per auction: { run = its running row, sold = { ["qty:buyout"] = { n = rows, row = one, qty,
-- lefts = each row's seconds left, rows = the rows, the soonest mail first } } }. The older sales of one units and
-- price leave the list first, so the k-th row of that order is the sale of nth k and its line takes that row's mail
-- time (FRV-118, review round 1: every line took the first row's). oldFormat: a list from before 1.38 (no v = 2),
-- whose sold rows hold the sale's total in the price
local function OwnedRows(running, sold, oldFormat)
    local rows = {}
    local function Of(aid)
        rows[aid] = rows[aid] or { sold = {} }
        return rows[aid]
    end
    for aid, row in pairs(running) do
        if row.status ~= "s" then Of(aid).run = row end
    end
    for _, row in ipairs(sold) do
        local qty, buyout = Dec(row.qty) or 1, row.buyout
        if oldFormat and qty > 1 then buyout = Enc(math_floor((Dec(buyout) or 0) / qty + 0.5)) end
        local id = row.qty .. ":" .. buyout
        local of = Of(row.aid).sold
        of[id] = of[id] or { n = 0, row = row, qty = qty, lefts = {}, rows = {} }
        of[id].n = of[id].n + 1
        of[id].lefts[of[id].n] = row.left
        of[id].rows[of[id].n] = row
    end
    for _, r in pairs(rows) do
        for _, of in pairs(r.sold) do
            table.sort(of.rows, function(a, b) return LeftOrder(a) < LeftOrder(b) end)
        end
    end
    return rows
end

-- How many of an auction's sold rows of one units and price (OwnedRows' entry) a list taken gap seconds later can
-- still show: a row is listed until its mail goes out, its seconds left (FRV-118)
local function StillListed(of, gap)
    local n = 0
    for _, left in ipairs(of and of.lefts or {}) do
        if type(left) == "number" and left > gap then n = n + 1 end
    end
    return n
end

-- The cancels logged at once from an older list this session (FRV-315): aid -> { line = its fields, text = the line
-- as logged }. Units of a commodity auction bought between that list and the cancel were not cancelled: the first read
-- after it shows them as new sold rows and takes them off the line
local cancelled = {}

-- What becomes of the cancel line (its fields) of an auction the AH said sold or ran out (FRV-826): kind = nsold or
-- nexpired, told = a line of its own tells of it already. An auction of one unit was sold, one that ran out is gone (its
-- mail tells the units), as a read logs them. A stack's line goes (nil): the AH's word gives no amount, its reads and
-- its mails do
local function WordLine(f, kind, told)
    if told or (kind == "nsold" and (Dec(f[5]) or 1) > 1) then return nil end
    local line = {}
    for i = 1, #f do line[i] = f[i] end
    line[3] = kind == "nsold" and "osold" or "ogone"
    return table_concat(line, ",")
end

-- The AH's words about a character's auctions since the time t (R.events nsold / nexpired): aid -> { nsold = true, ... }
local function WordsSince(events, char, t)
    local words = {}
    for i = #events, 1, -1 do
        local f = FM.Split(events[i], ",")
        local kind, at = f[3], FM.Unstamp(f[1])
        -- (a mail's line carries its sent time: it does not end the walk)
        if at and at < t - 60 and kind ~= "mexpired" and kind ~= "mcancelled" then break end
        if at and (kind == "nsold" or kind == "nexpired") and f[2] == char and f[5] and f[5] ~= ""
            and at + (Dec(f[6]) or 0) >= t then
            words[f[5]] = words[f[5]] or {}
            words[f[5]][kind] = true
        end
    end
    return words
end

-- Whether an auction of the client's list has a starting bid under its buyout that nobody has bid on (with a bidder
-- bidAmount is the highest bid; "" is a bidder whose name the client has not loaded)
local function StartingBid(info)
    local bid, buyout, bidder = info.bidAmount, info.buyoutAmount, info.bidder
    if FM.IsSecret(bid) or FM.IsSecret(buyout) or FM.IsSecret(bidder) then return false end
    return type(bid) == "number" and type(buyout) == "number" and bid >= 1 and bid < buyout and bidder == nil
end

-- full: what the client said of the list (1 complete, 0 taken after waiting for it in vain, nil it cannot tell)
local function SnapshotOwned(full)
    local ah = C_AuctionHouse
    if not (ah and ah.GetNumOwnedAuctions and ah.GetOwnedAuctionInfo) then return end
    -- only while the AH is open: an update that arrives as it closes hands out an empty list (seen in the maintainer's
    -- saved variables of 2026-11-22 18:41, FRV-106: the list had no row and 95 running auctions were logged as sold)
    if not FM.ahOpen then return end
    local n = ah.GetNumOwnedAuctions()
    if type(n) ~= "number" or FM.IsSecret(n) then return end
    local r = FM.HouseR() -- the open Auction House's list (FRV-896)
    local char = FM.PlayerName()
    local now = FM.Now()
    local stamp = FM.Stamp(now)
    local entries = {}
    local bonus = {} -- "aid=bonusKey" of each auction whose link is loaded (its "of the ...", FRV-51)
    local bids = {} -- the running auctions without a buyout: the list holds their bid as the price (FRV-755)
    local starts = {} -- "aid=bid" of the running auctions with a starting bid under their buyout (FRV-810)
    local current, currentSold = {}, {}
    for i = 1, n do
        local info = ah.GetOwnedAuctionInfo(i)
        if type(info) == "table" and info.auctionID then
            -- Undercut scan asks for it by this key (FRV-758, one variant's: FRV-759)
            if FM.LearnItemKey then FM.LearnItemKey(info.itemKey, FM.LinkBonus and FM.LinkBonus(info.itemLink)) end
            local key = FM.KeyFromLink(info.itemLink) or FM.KeyFromItemKey(info.itemKey)
            if key then
                local aid = Enc(info.auctionID)
                local status = (info.status == OWNED_SOLD) and "s" or "a"
                local quantity = info.quantity or 1
                local buyout = info.buyoutAmount or info.bidAmount or 0
                -- a sold row holds the sale's total: per unit, as a running row and the events have it (FRV-106)
                if status == "s" and type(quantity) == "number" and type(buyout) == "number"
                    and not FM.IsSecret(quantity) and not FM.IsSecret(buyout) and quantity > 1 then
                    buyout = math_floor(buyout / quantity + 0.5)
                end
                local entry = {
                    aid = aid,
                    key = key,
                    qty = Enc(quantity),
                    buyout = Enc(buyout),
                    status = status,
                    left = info.timeLeftSeconds or 0
                }
                if status == "s" then
                    currentSold[#currentSold + 1] = entry
                elseif info.buyoutAmount == nil then
                    bids[#bids + 1] = aid
                elseif StartingBid(info) then
                    starts[#starts + 1] = aid .. "=" .. Enc(info.bidAmount)
                end
                if not current[aid] or (current[aid].status == "s" and status ~= "s") then current[aid] = entry end
                entries[#entries + 1] = table_concat({ aid, key, entry.qty, entry.buyout, status, Enc(entry.left) }, ":")
                -- the auction's variant ("of the Owl"): a link whose name is empty (not loaded yet) tells nothing
                local link = info.itemLink
                if type(link) == "string" and not FM.IsSecret(link) and not FM.LinkNameless(link) then
                    bonus[#bonus + 1] = aid .. "=" .. FM.GearBonusKey(FM.GearVariant(link))
                end
            end
        end
    end

    local previous = r.owned[char]
    local soldNow = {} -- aid -> the units of its new sold rows
    -- whether the read tells anything new (a sale, an end; the first one of all its auctions); a post and a cancel are
    -- told when you make them, and a read of the same auctions is no change (FRV-673)
    local moved = not (type(previous) == "table" and previous.t) and entries[1] ~= nil
    if type(previous) == "table" and previous.t then
        local beforeRun, beforeSold = ParseOwned(previous.list)
        local before = OwnedRows(beforeRun, beforeSold, previous.v ~= 2)
        local rows = OwnedRows(current, currentSold, false)
        local gap = now - previous.t
        -- the previous list was read during this AH visit: you were watching, so a vanished auction
        -- was cancelled (sold ones stay in the list with the sold status until their mail goes out)
        local watching = FM.ahOpen and FM.ahOpenedAt and previous.t >= FM.ahOpenedAt
        local function log(kind, aid, e, qty, shown, nth)
            -- prev: the list before this one, the change happened between the two; shown: the list shows the sale;
            -- nth: which of the auction's sold rows of these units and price it is, and when the row's mail goes out
            -- (its seconds left, 1.38.8): the row is listed until then, so the same line can only come again before
            local fields = { stamp, char, kind, e.key, qty or e.qty, e.buyout, aid, FM.Stamp(previous.t) }
            if shown then fields[9] = "s" end
            if nth then
                fields[10] = Enc(nth)
                local left = e.left
                if type(left) == "number" and not FM.IsSecret(left) and left > 0 then fields[11] = FM.Stamp(now + left) end
            end
            moved = true
            LogEvent(r, table_concat(fields, ","))
        end
        -- each sold row the list before did not have is one sale: rows of the same units and price are counted, so
        -- two parts of 5 at one price are two sales, the second one's line with nth 2 (FRV-109). Of the list before
        -- only the rows that can still be listed count (FRV-118): a row whose mail went out between the two lists is
        -- gone, and a row of the same units and price in its place is a new sale (its line gets the nth the gone one
        -- had; readers tell the two apart by their mail times)
        for aid, cur in pairs(rows) do
            local old = before[aid]
            local units = 0
            for id, s in pairs(cur.sold) do
                for nth = StillListed(old and old.sold[id], gap) + 1, s.n do
                    log("osold", aid, s.rows[nth] or s.row, nil, true, nth)
                    units = units + s.qty
                end
            end
            soldNow[aid] = units
            -- the running rest fell by more than its new rows sold: a part bought whose row is gone already
            if cur.run and old and old.run then
                local fell = (Dec(old.run.qty) or 0) - (Dec(cur.run.qty) or 0) - units
                if fell > 0 then log("opart", aid, cur.run, Enc(fell)) end
            end
        end
        local words -- what the AH said since the list before, looked up for the first auction that is gone
        for aid, old in pairs(before) do
            local cur = rows[aid]
            if old.run and not (cur and cur.run) then
                -- the running row went: what its new sold rows hold was sold, the rest is gone
                local units = Dec(old.run.qty) or 1
                local rest = units - (soldNow[aid] or 0)
                if rest > 0 then
                    words = words or WordsSince(r.events, char, previous.t)
                    local word = words[aid]
                    local kind
                    if word and word.nexpired then
                        kind = "ogone" -- the AH said it ran out (FRV-826)
                    elseif word and word.nsold and (units == 1 or watching) then
                        kind = "osold" -- the AH said it sold; of a stack that ended while you were away, only a part may have
                    elseif watching and not (old.run.left > 0 and old.run.left <= gap + 120) then
                        -- you were at the AH the whole time and it could not have run out: you cancelled it
                        kind = "ocancel"
                    elseif watching then
                        kind = "ogone" -- it could have run out between the two lists of this visit (FRV-57 asks twice)
                    elseif old.run.left > gap + 120 then
                        kind = "osold" -- gone while you were away, but it could not have run out yet
                    else
                        kind = "ogone"
                    end
                    log(kind, aid, old.run, Enc(rest))
                end
            end
        end
    end
    -- the first read after a cancel logged from an older list (FRV-315): the units its new sold rows hold were bought
    -- before the cancel and come off its ocancel line, rewritten in place (the newest line of that text)
    for aid, c in pairs(cancelled) do
        local cur = current[aid]
        local sold = soldNow[aid] or 0
        if sold > 0 and not (cur and cur.status ~= "s") then
            local units = math.max(1, (Dec(c.line[5]) or 1) - sold)
            c.line[5] = Enc(units)
            local list = r.events
            for i = #list, 1, -1 do
                if list[i] == c.text then
                    list[i] = table_concat(c.line, ",")
                    break
                end
            end
        end
    end
    cancelled = {}
    -- when the list was last asked for (FRV-470): a read that follows no new query (a sale's notification, a cancel)
    -- keeps the time of the query before it, so a post made since is not taken for ended
    local asked = FM.AHTrafficSentAt and FM.AHTrafficSentAt("owned") or 0
    r.owned[char] = { t = now, list = table_concat(entries, ","), v = 2, full = full, bonus = table_concat(bonus, ","),
        q = math.min(asked, now), bids = bids[1] and table_concat(bids, ",") or nil,
        starts = starts[1] and table_concat(starts, ",") or nil }
    FM.listingsVersion = (FM.listingsVersion or 0) + 1 -- your listings changed (an input of the picks)
    if moved and FM.DataMoved then FM.DataMoved("sale") end
    if FM.AuctionsChanged then FM.AuctionsChanged() end -- and the Auctions tab shows the read (FRV-136)
    if FM.SellOwnedRead then FM.SellOwnedRead() end -- the Sell tab's List at knows it (FRV-755)
end

---------------------------------------------------------------- asking for your auctions (FRV-57)
-- Blizzard asks for the list only from its Auctions tab, so a visit that only bought or posted left it as old as
-- the last look at that tab. ForeverFreeMarket asks once per AH visit, a moment after it opens, and again once your
-- posts settle. Never while its deep scan waits for the AH to be free or for the server (the deep scan goes first,
-- FRV-130: the automatic one is queued as the AH opens), Auctionator scans, or the AH's message throttle is
-- busy (the sniper's searches and Auctionator's queue share it): then a few seconds later, for as long as the visit
-- lasts. Not while Blizzard's
-- Auctions tab is shown (it asks itself), and with that tab's own sorts, so its list keeps its order.
-- C_AuctionHouse.QueryOwnedAuctions is verified against the source only (docs/forever-api-notes.md)
local OWNED_DELAY = 1.5   -- seconds after the AH opens
local POSTS_SETTLE = 3    -- seconds after the last auction created
local SELLING_SETTLE = 10 -- the same while Selling shows: the request keeps the AH busy, and Post grey, for a moment (FRV-933)
local OWNED_RETRY = 3     -- seconds between tries while the AH is busy (until it closes)
local visit = 0

-- The sorts of Blizzard's Auctions tab (its saved g_auctionHouseSortsBySearchContext), copied; name and price
-- like Blizzard's default without them
local function OwnedSorts()
    local order = Enum and Enum.AuctionHouseSortOrder
    if not order then return nil end
    local sorts = {}
    local saved = _G.g_auctionHouseSortsBySearchContext
    local context = AuctionHouseSearchContext and AuctionHouseSearchContext.AllAuctions
    local list = type(saved) == "table" and context ~= nil and saved[context]
    if type(list) == "table" then
        for _, s in ipairs(list) do
            if type(s) == "table" and type(s.sortOrder) == "number" then
                sorts[#sorts + 1] = { sortOrder = s.sortOrder, reverseSort = s.reverseSort == true }
            end
        end
    end
    if #sorts == 0 then
        sorts = { { sortOrder = order.Name, reverseSort = false }, { sortOrder = order.Price, reverseSort = false } }
    end
    return sorts
end

local function AHBusy(ah)
    local deep = FM.deep
    -- ReplicateItems waits for the AH to be free (FRV-130) or for the server
    if deep and (deep.state == "queued" or deep.state == "waiting") then return true end
    if FM.aucScanRunning or FM.aucReplicateRunning then return true end
    if ah.IsThrottledMessageSystemReady then
        local ready = ah.IsThrottledMessageSystemReady()
        if FM.IsSecret(ready) or not ready then return true end
    end
    return false
end

local function QueryOwned(forVisit)
    if not FM.ahOpen or forVisit ~= visit then return end
    local ah = C_AuctionHouse
    if not (ah and ah.QueryOwnedAuctions) then return end
    local tab = _G.AuctionHouseFrame and _G.AuctionHouseFrame.AuctionsFrame
    if tab and tab.IsShown and tab:IsShown() then return end
    if AHBusy(ah) then
        -- an Auctionator scan and the deep scan after it can keep the AH busy for minutes: ask again until it closes
        C_Timer.After(OWNED_RETRY, function() QueryOwned(forVisit) end)
        return
    end
    local sorts = OwnedSorts()
    if not sorts then return end
    -- OWNED_AUCTIONS_UPDATED follows: SnapshotOwned writes R.owned
    local ok, err = pcall(ah.QueryOwnedAuctions, sorts)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

FM.On("AUCTION_HOUSE_SHOW", function()
    FM.ahOpenedAt = FM.Now()
    visit = visit + 1
    local thisVisit = visit
    C_Timer.After(OWNED_DELAY, function() QueryOwned(thisVisit) end)
end)

local postsSettle = 0
FM.On("AUCTION_HOUSE_AUCTION_CREATED", function()
    postsSettle = postsSettle + 1
    local mine, thisVisit = postsSettle, visit
    C_Timer.After(FM.AHPageShown and FM.AHPageShown() == "sell" and SELLING_SETTLE or POSTS_SETTLE, function()
        -- the last of a row of posts asks once
        if mine == postsSettle then QueryOwned(thisVisit) end
    end)
end)

-- An auction cancelled at the AH (FRV-51: the Auctions tab's Cancel, or Blizzard's own): it leaves the last list of
-- your auctions at once and its cancel is logged (ocancel, as a read logs one), so no later read takes it for sold or
-- gone, also when the AH closes before the next read or after a /reload. Only its running row goes: the sold rows of
-- a stack sold in parts stay until their mail. An auction posted since the list is logged from its post. The line
-- holds the units of that list or post; the first read after the cancel corrects them (FRV-315, SnapshotOwned)
-- FRV-826: the client fires AUCTION_CANCELED for every auction of yours that sells or runs out while you are online as
-- well, also for a part of a stack that runs on, and says with AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION which it was. In
-- the maintainer's log of 2026-12-13 to 22 832 of 983 cancel lines stand next to such a word on the same auction, in the
-- same minute, the word first in 742 of them; the 151 others match his 150 "Auction cancelled" mails. So each event
-- goes with one word on its auction within WORD_NEAR seconds, whichever comes first: then it is no cancel, nothing is
-- logged for it and the auction stays in the list until the next read, which tells what sold; an event no word came to
-- is your cancel. A word that comes second takes the cancel back (UndoCancel)
local CANCELS_SETTLE = 3 -- seconds after the last cancel of an auction of several units before the list is read
local WORD_NEAR = 5      -- seconds between the event and the AH's word on the same auction
local cancelSettle = 0
local lastWords, lastCancels = {}, {} -- of the last seconds, each { aid, t, ... }: words without an event, events without a word

-- The newest entry on an auction within WORD_NEAR, taken off the list; the older ones go
local function TakeNear(list, aid, now)
    while list[1] and math.abs(now - list[1].t) > WORD_NEAR do table.remove(list, 1) end
    for i = #list, 1, -1 do
        if list[i].aid == aid then return table.remove(list, i) end
    end
    return nil
end

-- The cancel logged for an event the AH's word came after (c: line, snap = the list then, before and after = its text
-- without and with the auction taken out, entry = the auction's row): the auction goes back into the list and the line
-- goes. A read in between listed what is left of it: then the line says what the word says
local function UndoCancel(r, char, c, kind)
    if not c.line then return end -- nothing was logged for it
    local snap = r.owned[char]
    local text = table_concat(c.line, ",") -- as the first read after it may have corrected it (FRV-315)
    local new
    if snap == c.snap then
        if c.entry then
            if snap.list == c.after then
                snap.list = c.before
            else
                snap.list = snap.list ~= "" and (snap.list .. "," .. c.entry) or c.entry
            end
        end
    else
        local told = false
        for i = #r.events, 1, -1 do
            if r.events[i] == text then break end
            local f = FM.Split(r.events[i], ",")
            if f[7] == c.aid and (f[3] == "osold" or f[3] == "ogone") then told = true end
        end
        new = WordLine(c.line, kind, told)
    end
    for i = #r.events, 1, -1 do
        if r.events[i] == text then
            if new then r.events[i] = new else table.remove(r.events, i) end
            break
        end
    end
    if cancelled[c.aid] and cancelled[c.aid].line == c.line then cancelled[c.aid] = nil end
    FM.listingsVersion = (FM.listingsVersion or 0) + 1
end

-- Cancelling hears what the event was (ui/AuctionsCancel.lua, FRV-1007): your cancel, or a sale or an expiry
local function CancelAnswer(aid, cancel)
    if FM.AuctionsCancelAnswer then FM.AuctionsCancelAnswer(aid, cancel) end
end

FM.On("AUCTION_CANCELED", function(auctionID)
    if type(auctionID) ~= "number" or FM.IsSecret(auctionID) then return end
    local char = FM.PlayerName()
    local aid = Enc(auctionID)
    local r = BucketOf(FM.HouseOfAuction(aid))
    local now = FM.Now()
    if TakeNear(lastWords, aid, now) then return CancelAnswer(aid, false) end -- it sold or ran out: logged as nsold / nexpired
    local stamp = FM.Stamp(now)
    local line
    local snap = r.owned[char]
    local event = { aid = aid, t = now, snap = snap, r = r }
    lastCancels[#lastCancels + 1] = event
    if type(snap) == "table" and type(snap.list) == "string" then
        local kept = {}
        for _, entry in ipairs(FM.Split(snap.list, ",")) do
            local f = FM.Split(entry, ":")
            local n = #f
            -- aid:key:qty:buyout:status:left, read from the end (ParseOwned)
            if not line and n >= 6 and f[1] == aid and f[n - 1] ~= "s" then
                line = { stamp, char, "ocancel", table_concat(f, ":", 2, n - 4), f[n - 3], f[n - 2], aid, FM.Stamp(snap.t) }
                event.entry = entry
            else
                kept[#kept + 1] = entry
            end
        end
        if line then
            event.before, event.after = snap.list, table_concat(kept, ",")
            snap.list = event.after
        end
    end
    if not line and type(r.posts) == "table" then
        -- t,char,key,qty,unit,duration,kind,auctionID: a commodity post is one auction of its units, an item post's
        -- auction holds one unit
        for i = #r.posts, 1, -1 do
            local f = FM.Split(r.posts[i], ",")
            if f[2] == char and f[8] == aid then
                line = { stamp, char, "ocancel", f[3], f[7] == "c" and f[4] or Enc(1), f[5], aid, f[1] }
                break
            end
        end
    end
    if not line then return CancelAnswer(aid, true) end
    event.line = line
    local text = table_concat(line, ",")
    LogEvent(r, text)
    FM.listingsVersion = (FM.listingsVersion or 0) + 1 -- your listings changed (an input of the picks)
    if FM.DataMoved then FM.DataMoved("cancel") end
    if FM.AuctionsChanged then FM.AuctionsChanged() end -- the row leaves the Auctions tab (FRV-136)
    -- units of it may have sold since that list (FRV-315): the first read after the cancel takes them off the line;
    -- for an auction of several units a read a few seconds after the last cancel of a row of them, so it comes this visit
    cancelled[aid] = { line = line, text = text }
    if (Dec(line[5]) or 1) > 1 then
        cancelSettle = cancelSettle + 1
        local mine, thisVisit = cancelSettle, visit
        C_Timer.After(CANCELS_SETTLE, function()
            if mine == cancelSettle then QueryOwned(thisVisit) end
        end)
    end
    CancelAnswer(aid, true)
end)

-- The AH's word that one of your auctions sold or expired (FRV-51): AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION(
-- notification, text, auctionID), at the AH or anywhere else while you are online. Blizzard's handler writes the chat
-- line ("A buyer has been found for your auction of ...") into the chat frame itself, so CHAT_MSG_SYSTEM never brings it
-- (no sold or expired chat line in the maintainer's log). Logged as nsold / nexpired with the auction's ID (empty when
-- the event gives none) for the Auctions tab (ui/Auctions.lua); at the AH the list of your auctions is read again a
-- moment later, so the tab shows what the AH lists. It also tells a sale and an expiry from your cancel (FRV-826, above:
-- each of them fires AUCTION_CANCELED too). The event is documented on the forever branch
-- (AuctionHouseDocumentation.lua, auctionID Nilable); all 847 of the maintainer's log carry the auction's ID
local NOTE_READ_DELAY = 2 -- seconds after a notification at the AH before the list of your auctions is read again
local noteRead = false
FM.On("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", function(notification, text, auctionID)
    local kinds = Enum and Enum.AuctionHouseNotification
    if not (FM.realm and kinds) or type(notification) ~= "number" or FM.IsSecret(notification) then return end
    local kind = (notification == kinds.AuctionSold and "nsold") or (notification == kinds.AuctionExpired and "nexpired")
    if not kind then return end
    local name = ""
    if type(text) == "string" and not FM.IsSecret(text) then
        -- the item Blizzard formats into ERR_AUCTION_SOLD_S / ERR_AUCTION_EXPIRED_S: a link's name, else the text
        name = Clean(text:match("|h%[(.-)%]|h") or text)
    end
    local aid = (type(auctionID) == "number" and not FM.IsSecret(auctionID)) and Enc(auctionID) or ""
    -- the seconds into the stamp's minute: the Auctions tab tells a notification from a read of the same minute
    local now = FM.Now()
    local stamp = FM.Stamp(now)
    local second = Enc(math.max(0, now - (FM.Unstamp(stamp) or now)))
    local event
    if aid ~= "" then
        -- the event of the same sale or expiry: taken for a cancel a moment ago, else still to come
        event = TakeNear(lastCancels, aid, now)
        if event then
            UndoCancel(event.r, FM.PlayerName(), event, kind)
        else
            lastWords[#lastWords + 1] = { aid = aid, t = now }
        end
    end
    LogEvent(BucketOf(FM.HouseOfAuction(aid)), table_concat({ stamp, FM.PlayerName(), kind, name, aid, second }, ","))
    FM.listingsVersion = (FM.listingsVersion or 0) + 1 -- one listed unit less (FRV-638), or an auction that ended
    if FM.DataMoved then FM.DataMoved("sale") end
    if FM.AuctionsChanged then FM.AuctionsChanged() end -- the row turns Sold or Expired (FRV-51)
    if FM.ahOpen and not noteRead then
        noteRead = true
        local thisVisit = visit
        C_Timer.After(NOTE_READ_DELAY, function()
            noteRead = false
            QueryOwned(thisVisit)
        end)
    end
    if event then CancelAnswer(aid, false) end
end)

-- Hours of Blizzard's duration menu (index 1 to 3) on Forever, seen in game
local DURATION_HOURS = { ["1"] = 2, ["2"] = 8, ["3"] = 24 }
local LONGEST_LISTING = 86400

-- When an auction of a list read at listT ends (FRV-470: the one rule of scan/Ledger.lua and scan/Worth.lua): at its
-- seconds left. The client may hand an owned auction out without them (timeLeftSeconds is nilable, stored as 0): then
-- it runs for its post's duration from its post's time (postT, hours), or for the longest listing, 24h from the list,
-- when no post tells (or its post's time was over before the list, which still had it); never 0
function FM.OwnedRowEnds(listT, left, postT, hours)
    if type(left) == "number" and left > 0 then return listT + left end
    local ends = postT and postT + (hours or 24) * 3600
    if ends and ends > listT then return ends end
    return listT + LONGEST_LISTING
end

-- The minute FM.LogLines reads a log from, for lines at most `ago` seconds old
local function MinuteBefore(now, ago)
    return math_floor((now - ago - FM.EPOCH) / 60) - 1
end

-- A lookup of the posts of the last 2 days by character and the auction ID their line holds ("char:aid" -> { t,
-- hours }), read from the log at its first use
local function PostsLookup(r, now)
    local byAid
    return function()
        if byAid then return byAid end
        byAid = {}
        local lines = FM.LogLines(r, "posts", MinuteBefore(now, 2 * 86400))
        for i = #lines, 1, -1 do
            local f, t = lines[i].f, FM.EPOCH + lines[i].t * 60
            if now - t > 2 * 86400 then break end
            if f[2] and f[8] and f[8] ~= "" and not byAid[f[2] .. ":" .. f[8]] then
                byAid[f[2] .. ":" .. f[8]] = { t = t, hours = DURATION_HOURS[f[6]] or 24 }
            end
        end
        return byAid
    end
end

-- When an auction of a character's list read at listT ends (FM.OwnedRowEnds); its post is looked up only for a row
-- without its seconds left
local function EndsAt(listT, entry, char, lookup)
    if entry.left > 0 then return listT + entry.left end
    local post = lookup()[char .. ":" .. entry.aid]
    return FM.OwnedRowEnds(listT, 0, post and post.t, post and post.hours)
end

-- Your auctions that should be on the AH right now, by item: the last list of your auctions of each of
-- your characters (still running) plus what was posted after it. Forever's full scan does not tell
-- who sells an auction, so the deep scan recognizes yours by item, unit price and quantity.
-- Returns key -> list of { units = { unit price candidates }, left = quantity }
function FM.BuildOwnPool()
    local r = FM.R()
    local now = FM.Now()
    local pool = {}
    local function add(key, units, qty)
        local list = pool[key]
        if not list then
            list = {}
            pool[key] = list
        end
        list[#list + 1] = { units = units, left = qty }
    end
    local since, inList = {}, {}
    local lookup = PostsLookup(r, now)
    for char, snap in pairs(r.owned) do
        if type(snap) == "table" and snap.t then
            since[char] = snap.t
            local aids = {}
            inList[char] = aids
            for aid, e in pairs(ParseOwned(snap.list)) do
                aids[aid] = true
                local qty = Dec(e.qty) or 1
                local buyout = Dec(e.buyout) or 0
                if e.status ~= "s" and buyout > 0 and EndsAt(snap.t, e, char, lookup) > now then
                    -- buyout is the unit price for commodities and the auction's total for items
                    add(e.key, { buyout, math_floor(buyout / qty + 0.5) }, qty)
                end
            end
        end
    end
    for i = #r.posts, 1, -1 do
        local f = FM.Split(r.posts[i], ",")
        local t = FM.Unstamp(f[1])
        if not t or now - t > 2 * 86400 then break end
        -- stamps have minute precision: a post of the same minute as the list may be in it already, then its
        -- auction ID tells (as in FM.OwnListings); counted twice, its second entry would take a neighbour's auction
        local after = not since[f[2]] or t >= since[f[2]] - 60
        if after and f[8] and inList[f[2]] and inList[f[2]][f[8]] then after = false end
        if f[3] and after then
            local unit = Dec(f[5]) or 0
            if unit > 0 then add(f[3], { unit }, Dec(f[4]) or 1) end
        end
    end
    return pool
end

-- Units you have listed right now, per item, all your characters: each character's last list of its auctions
-- (active ones that have not run out since) plus what it posted after that list and can still be running.
-- The client hands the list out only when something asks for it (Blizzard's Auctions tab), so a list is as old
-- as the last look at that tab and the posts since must count too. What sold since stays counted until its time runs
-- out, unless the AH's word names its auction (nsold, FRV-638: an auction of one unit, or the first auction of an item
-- posted since the list) or a newer snapshot of the AH tells: units last seen before cutT (the
-- caller's latest snapshot, less its lag) are summed in `old` with their unit prices in `units`, so the caller
-- can check them against that snapshot. An auction without a buyout is never `old`: the scans leave those out.
-- Returns byKey[key] = { n = units, list = units from the lists, posts = units posted since, old = units last
-- seen before cutT, units = { [unit price] = units } of the old ones (nil without any), value = what all n are listed
-- at (their unit prices; an auction without a buyout at its posted bid, nothing when no post tells), t = the oldest
-- moment a counted auction was last seen (its list, or its post) } and info = { lists = characters with a list,
-- newest = when the latest list was read }
function FM.OwnListings(cutT)
    local r = FM.R()
    local now = FM.Now()
    local byKey = {}
    local info = { lists = 0 }
    -- prices: the unit prices the auction can show in a scan (nil: without a buyout, in no scan); unit: its unit
    -- price for the value (FRV-89, "Exclude already listed items")
    local function add(key, qty, field, seen, prices, unit)
        local e = byKey[key]
        if not e then
            e = { n = 0, list = 0, posts = 0, old = 0, value = 0 }
            byKey[key] = e
        end
        e.n = e.n + qty
        e[field] = e[field] + qty
        e.value = e.value + qty * (unit or 0)
        if prices and cutT and seen < cutT then
            e.old = e.old + qty
            e.units = e.units or {}
            for _, unit in ipairs(prices) do e.units[unit] = (e.units[unit] or 0) + qty end
        end
        if not e.t or seen < e.t then e.t = seen end
    end
    -- the posts of the last 24h (the longest listing), newest first; those without a buyout by auction ID:
    -- the auction list does not tell a bid from a buyout
    local posts, bidOnly, commodity = {}, {}, {}
    local lines = FM.LogLines(r, "posts", MinuteBefore(now, LONGEST_LISTING))
    for i = #lines, 1, -1 do
        local f, t = lines[i].f, FM.EPOCH + lines[i].t * 60
        if now - t > LONGEST_LISTING then break end
        posts[#posts + 1] = { t = t, f = f }
        -- with its bid: the value of the auction list's entry, which has no buyout (FRV-89)
        if f[7] == "b" and f[8] then bidOnly[f[2] .. ":" .. f[8]] = Dec(f[5]) or true end
        -- how the item was posted last: a commodity's list entry holds its unit price, an item's its total
        if f[3] and commodity[f[3]] == nil and (f[7] == "c" or f[7] == "i") then commodity[f[3]] = f[7] == "c" end
    end
    -- the auctions the AH said sold or ran out in that time: [auction ID] = when (an auction's ID is its own)
    local soldAt, overAt = {}, {}
    lines = FM.LogLines(r, "events", MinuteBefore(now, LONGEST_LISTING))
    for i = #lines, 1, -1 do
        local f, t = lines[i].f, FM.EPOCH + lines[i].t * 60
        if now - t > LONGEST_LISTING then break end
        if f[3] == "nsold" and f[5] and f[5] ~= "" then soldAt[f[5]] = t end
        if f[3] == "nexpired" and f[5] and f[5] ~= "" then overAt[f[5]] = t end
    end
    local since, inList = {}, {}
    local lookup = PostsLookup(r, now)
    for char, snap in pairs(r.owned) do
        if type(snap) == "table" and snap.t then
            since[char] = snap.t
            info.lists = info.lists + 1
            if not info.newest or snap.t > info.newest then info.newest = snap.t end
            local aids = {}
            inList[char] = aids
            for aid, e in pairs(FM.KeptOf("owned", char, snap.list or "", ParseOwned)) do
                aids[aid] = true
                local qty = Dec(e.qty) or 1
                -- (a notice's stamp has minute precision: one of the list's own minute counts too)
                local sold = qty == 1 and soldAt[aid] and soldAt[aid] >= snap.t - 60
                local over = overAt[aid] and overAt[aid] >= snap.t - 60
                if e.status ~= "s" and not sold and not over and EndsAt(snap.t, e, char, lookup) > now then
                    local buyout = Dec(e.buyout) or 0
                    -- buyout is the unit price for commodities and the auction's total for items
                    local perUnit = math_floor(buyout / qty + 0.5)
                    local prices = not bidOnly[char .. ":" .. aid] and buyout > 0 and (perUnit == buyout and { buyout } or { buyout, perUnit }) or nil
                    -- the value: a commodity's unit price, an item's total per unit (not posted lately: more than one
                    -- unit in one auction is a commodity's)
                    local isCommodity = commodity[e.key]
                    if isCommodity == nil then isCommodity = qty > 1 end
                    local value = isCommodity and buyout or perUnit
                    if buyout <= 0 then
                        -- a bid only auction: what its post bid
                        local bid = bidOnly[char .. ":" .. aid]
                        value = type(bid) == "number" and bid or 0
                    end
                    add(e.key, qty, "list", snap.t, prices, value)
                end
            end
        end
    end
    for _, post in ipairs(posts) do
        local f, t = post.f, post.t
        local char, listT = f[2], since[f[2]]
        -- stamps have minute precision: a post of the same minute as the list is told apart by its auction ID
        local after = not listT or t >= listT - 60
        if after and f[8] and inList[char] and inList[char][f[8]] then after = false end
        if f[3] and after and now < t + (DURATION_HOURS[f[6]] or 24) * 3600 then
            local unit = Dec(f[5]) or 0
            -- the post knows its first auction's ID: an item's holds one unit
            local qty = (Dec(f[4]) or 1) - (f[7] == "i" and f[8] and soldAt[f[8]] and 1 or 0)
            if qty > 0 then add(f[3], qty, "posts", t, f[7] ~= "b" and unit > 0 and { unit } or nil, unit) end
        end
    end
    return byKey, info
end

-- A list still loading lacks running auctions, which would then be logged as gone or sold (seen on 2026-11-20 11:16,
-- FRV-109). C_AuctionHouse.HasFullOwnedAuctionResults tells (Blizzard's Auctions tab hands it to its list): while it
-- says no the list is read again every OWNED_FULL_STEP, after OWNED_FULL_WAIT it is taken as it is. Once a wait ran out
-- without the client ever having said yes this session, later lists are taken at once until it does say yes, so a
-- client that never says yes behaves as before 1.38.5 (a short AH visit still gets its list). Verified against the
-- forever branch only (docs/forever-api-notes.md); what it said is kept with the list (R.owned[char].full)
local OWNED_FULL_STEP = 0.5
local OWNED_FULL_WAIT = 5
local ownedSaidFull = false  -- the client said a list was complete this session: it tells, so it is waited for
local ownedNeverFull = false -- a wait ran out and it had never said yes: it may not tell, until it says yes

-- true / false as the client says, nil when it cannot tell
local function OwnedListFull()
    local ah = C_AuctionHouse
    if not (ah and ah.HasFullOwnedAuctionResults) then return nil end
    local ok, full = pcall(ah.HasFullOwnedAuctionResults)
    if not ok or FM.IsSecret(full) or type(full) ~= "boolean" then return nil end
    return full
end

local ownedPending = false
local function TakeOwned(waited)
    local full = OwnedListFull()
    if full == true then ownedSaidFull, ownedNeverFull = true, false end
    if full == false and not ownedNeverFull and FM.ahOpen then
        if waited < OWNED_FULL_WAIT then
            C_Timer.After(OWNED_FULL_STEP, function() TakeOwned(waited + OWNED_FULL_STEP) end)
            return
        end
        if not ownedSaidFull then ownedNeverFull = true end
    end
    ownedPending = false
    local ok, err = pcall(SnapshotOwned, full == true and 1 or full == false and 0 or nil)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

FM.On("OWNED_AUCTIONS_UPDATED", function()
    if ownedPending then return end
    ownedPending = true
    C_Timer.After(0.5, function() TakeOwned(0) end)
end)

-- The list of your auctions is still arriving (read again until the client holds all of it): the deep scan's request
-- waits for it (FM.AHBusyReason, FRV-130)
function FM.OwnedListLoading()
    return ownedPending
end

---------------------------------------------------------------- chat messages

local chatPatterns

-- "A buyer has been found for your auction of %s." -> "^A buyer has been found for your auction of (.+)%.$"
local function PatternFromFormat(format)
    if type(format) ~= "string" then return nil end
    local before, after = format:match("^(.-)%%s(.*)$")
    if not before then return nil end
    local function escape(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
    return "^" .. escape(before) .. "(.+)" .. escape(after) .. "$"
end

local function BuildChatPatterns()
    chatPatterns = {}
    local formats = {
        sold = ERR_AUCTION_SOLD_S,
        expired = ERR_AUCTION_EXPIRED_S,
        removed = ERR_AUCTION_REMOVED_S,
        won = ERR_AUCTION_WON_S,
        outbid = ERR_AUCTION_OUTBID_S
    }
    for kind, format in pairs(formats) do
        local pattern = PatternFromFormat(format)
        if pattern then chatPatterns[#chatPatterns + 1] = { kind = kind, pattern = pattern } end
    end
end

FM.On("CHAT_MSG_SYSTEM", function(message)
    if not FM.realm or type(message) ~= "string" or FM.IsSecret(message) then return end
    if not chatPatterns then BuildChatPatterns() end
    for _, p in ipairs(chatPatterns) do
        local itemName = message:match(p.pattern)
        if itemName then
            FM.Log("events", table_concat({ FM.Stamp(), FM.PlayerName(), p.kind, Clean(itemName) }, ","), FM.LIMITS.eventsMax)
            return
        end
    end
end)

---------------------------------------------------------------- mailbox

local MAIL_DAYS = 30 -- AH mail lives 30 days, so daysLeft tells when it was sent

-- How far the sent minute of a mail may lie from its entry of R.mailSeen: the sent time of the same mail differs by
-- a second or two between two visits to the mailbox (InboxClock), which can cross a minute. 2 since 1.38.4 (10
-- before): within this window an entry left behind by a mail that is gone takes another mail of the same item,
-- units and price for itself (FRV-106)
local MAIL_MATCH_MINUTES = 2
local WATCH_SECONDS = 10 -- how long after a call that takes a mail out its leaving the inbox is taken for that call's

-- Mail already logged: R.mailSeen[char|kind|item||qty|bid|buyout] = "sentMinutes36,..." (one entry per
-- mail, so several identical mails, e.g. three pants sold at the same price, are all counted). The other player's
-- name is not part of the key (the empty field; until 1.37 it was): the client gives an AH mail's name only a moment
-- after the mail is first listed, so the same mail read again seconds later had another key and was logged a second
-- time (FRV-106: 413 of the maintainer's 1,149 sale mails by 2026-11-22). FM.RepairMailLog mends the saved log.
-- An entry stands for a mail that is still in the mailbox: it goes when its mail leaves the inbox after you took it
-- out (WatchMail), and once the whole inbox was listed without it (ScanInbox). Without the name in the key an entry
-- left behind by a mail you collected would otherwise take a later sale of the same item, units and price sent
-- within MAIL_MATCH_MINUTES of it for "logged already", for good
local function MailBase(char, kind, itemName, count, bid, buyout)
    return table_concat({ char, kind, itemName, "", count or "", bid or "", buyout or "" }, "|")
end

-- Whether the AH mail of a logged line (an R.invoices line when invoice, else an R.events mexpired / mcancelled line)
-- is still in the inbox as last seen: an entry of R.mailSeen within MAIL_MATCH_MINUTES of its sent minute (FRV-136:
-- the Auctions tab keeps an ended auction until its mail is taken). nil while no mailbox log is kept yet
function FM.MailInInbox(line, invoice)
    local r = FM.R()
    if type(r.mailSeen) ~= "table" or type(line) ~= "string" then return nil end
    local f = FM.Split(line, ",")
    local minutes = Dec(f[1])
    if not minutes then return false end
    local base = invoice and MailBase(f[2], f[3], f[4], f[6], f[7], f[8]) or MailBase(f[2], f[3], f[4])
    for _, s in ipairs(FM.Split(r.mailSeen[base] or "", ",")) do
        if math.abs((Dec(s) or 0) - minutes) <= MAIL_MATCH_MINUTES then return true end
    end
    return false
end

local function SeedMailSeen(r)
    r.mailSeen = {}
    local function add(base, stamp)
        r.mailSeen[base] = r.mailSeen[base] and (r.mailSeen[base] .. "," .. stamp) or stamp
    end
    for _, record in ipairs(r.invoices) do
        local f = FM.Split(record, ",")
        if f[10] then add(MailBase(f[2], f[3], f[4], f[6], f[7], f[8]), f[1]) end
    end
    for _, record in ipairs(r.events) do
        local f = FM.Split(record, ",")
        if (f[3] == "mexpired" or f[3] == "mcancelled") and f[4] then add(MailBase(f[2], f[3], f[4]), f[1]) end
    end
    r.invSeen = {} -- the old time bucket keys merged identical mails of the same two hours
end

-- Once per realm bucket (r.mailRepair, FRV-106): the AH mail log as it was until 1.37, where a mail whose other
-- player's name arrived after its first reading was logged twice (see MailBase):
--   * of two lines of the same character, kind, item, units and money, one without the name and one with it, the
--     one without the name logged first: the second goes, the first gets its name (the Profit tab booked the mail's
--     money when it was first read). Two lines sent in the same minute pair first, then two a minute apart (the
--     sent time is worked out from the days the mail has left and moves by a minute between two readings)
--   * R.mailSeen is made again from the mended log (SeedMailSeen at the next look into the mailbox): one entry per
--     logged mail, keyed without the name, so a mail still in your mailbox is not logged again
-- r.mailRepaired = { t, dropped, sales = their money after the cut, with the deposits }; a chat line too.
-- 2 (1.38.1): equal minutes pair first. 3 (1.38.3): R.mailSeen from the log; versions 1 and 2 joined the old keys,
-- which left two entries for every mended mail. A bucket an earlier version mended (1.38.0 to 1.38.2 were builds of
-- the same pull request, synced into the maintainer's game) keeps its log as that left it: its second lines are
-- gone, and what is left are mails of their own, which another pass would pair again. Only its R.mailSeen is made
-- again
local MAIL_REPAIR = 3
local TWIN_MINUTES = 1
FM.MAIL_REPAIR = MAIL_REPAIR -- core/Realm.lua: a stray bucket folded into a mended log (FRV-114)

-- The pairing of the repair on one log (R.invoices, changed in place): returns the lines dropped and the money of the
-- sales among them. core/Realm.lua runs it on a stray bucket's own log before it joins a realm's log that was mended
-- already (FRV-114); never twice on one log, a second pass would pair mails of their own
local function PairMailTwins(invoices)
    local blanks, named = {}, {} -- base -> its lines without a name, in log order; the lines with one
    for i, line in ipairs(invoices) do
        local f = type(line) == "string" and FM.Split(line, ",") or {}
        local minutes = Dec(f[1])
        if f[10] and minutes then
            local base = MailBase(f[2], f[3], f[4], f[6], f[7], f[8])
            local entry = { index = i, minutes = minutes, base = base, name = f[5], kind = f[3],
                money = (Dec(f[7]) or 0) - (Dec(f[10]) or 0) + (Dec(f[9]) or 0) }
            if f[5] == "" then
                blanks[base] = blanks[base] or {}
                table.insert(blanks[base], entry)
            else
                named[#named + 1] = entry
            end
        end
    end
    local drop, names = {}, {}
    local dropped, sales = 0, 0
    for gap = 0, TWIN_MINUTES do
        for _, n in ipairs(named) do
            if not n.taken then
                -- the first line without a name before it, that far from it, that no named line took yet
                for _, b in ipairs(blanks[n.base] or {}) do
                    if not b.taken and b.index < n.index and math.abs(b.minutes - n.minutes) == gap then
                        b.taken, n.taken = true, true
                        drop[n.index], names[b.index] = true, n.name
                        dropped = dropped + 1
                        if n.kind == "seller" then sales = sales + n.money end
                        break
                    end
                end
            end
        end
    end
    if dropped > 0 then
        local out = {}
        for i, line in ipairs(invoices) do
            if not drop[i] then
                if names[i] then
                    local f = FM.Split(line, ",")
                    f[5] = names[i]
                    line = table_concat(f, ",")
                end
                out[#out + 1] = line
            end
        end
        for i = 1, math.max(#invoices, #out) do invoices[i] = out[i] end
    end
    return dropped, sales
end
FM.PairMailTwins = PairMailTwins

function FM.RepairMailLog(r)
    if type(r) ~= "table" or (type(r.mailRepair) == "number" and r.mailRepair >= MAIL_REPAIR) then return nil end
    local mended = r.mailRepair == 1 or r.mailRepair == 2
    r.mailRepair = MAIL_REPAIR
    r.mailSeen = nil
    if mended then return nil end
    local dropped, sales = PairMailTwins(type(r.invoices) == "table" and r.invoices or {})
    local result = { t = FM.Now(), dropped = dropped, sales = sales }
    r.mailRepaired = result
    if dropped > 0 and C_Timer and FM.Print then
        C_Timer.After(6, function()
            FM.Print(string.format("AH mail log repaired: %d mails that were logged twice removed, %s of sales the Profit tab had counted twice.",
                dropped, FM.FormatMoney(sales)))
        end)
    end
    return result
end

-- Once per realm bucket (r.cancelsRepair, FRV-826): the cancel lines of 1.88 to 1.215.0, which logged each sale and
-- expiry of an auction while you were online as a cancel (see AUCTION_CANCELED above). Each word of the AH (nsold,
-- nexpired) takes one cancel line of its auction within WORD_MINUTES, one of its own minute first and the line logged
-- first: that line becomes the sale of an auction of one unit (osold) or the end of one that ran out (ogone), or it goes:
-- a stack's sale (its amount is in the reads and the mails) and one another line tells of. A line no word goes with is
-- a cancel and stays. r.cancelsRepaired = { t, sold, gone, dropped, kept }; a chat line too
local CANCELS_REPAIR = 1
local WORD_MINUTES = 1 -- the event and its word came within seconds: at most the next minute
FM.CANCELS_REPAIR = CANCELS_REPAIR -- core/Realm.lua: a stray bucket folded into a mended log

-- The repair on one log of events, changed in place; returns the lines made sales, made ends, dropped and kept
local function MendCancels(events)
    local words, cancels = {}, {}
    local told = { nsold = {}, nexpired = {} } -- the auctions a line of a read tells the same of
    for i, line in ipairs(events) do
        local f = type(line) == "string" and FM.Split(line, ",") or {}
        local kind, t = f[3], Dec(f[1])
        if t and (kind == "nsold" or kind == "nexpired") and f[5] and f[5] ~= "" then
            local id = f[2] .. ":" .. f[5]
            words[id] = words[id] or {}
            table.insert(words[id], { t = t, kind = kind })
        elseif t and f[7] and f[7] ~= "" then
            local id = f[2] .. ":" .. f[7]
            if kind == "ocancel" then
                cancels[#cancels + 1] = { i = i, t = t, f = f, id = id }
            elseif kind == "osold" then
                told.nsold[id] = true
            elseif kind == "ogone" or kind == "oexpire" then
                told.nexpired[id] = true
            end
        end
    end
    local new = {} -- the line's place -> its new text, false = it goes
    local sold, gone, dropped = 0, 0, 0
    for gap = 0, WORD_MINUTES do
        for _, c in ipairs(cancels) do
            if new[c.i] == nil then
                for _, w in ipairs(words[c.id] or {}) do
                    if not w.taken and math.abs(w.t - c.t) == gap then
                        w.taken = true
                        local line = WordLine(c.f, w.kind, told[w.kind][c.id])
                        new[c.i] = line or false
                        if not line then
                            dropped = dropped + 1
                        elseif w.kind == "nsold" then
                            sold = sold + 1
                        else
                            gone = gone + 1
                        end
                        if line then told[w.kind][c.id] = true end
                        break
                    end
                end
            end
        end
    end
    local changed = sold + gone + dropped
    if changed > 0 then
        local n, count = 0, #events
        for i = 1, count do
            local line = new[i]
            if line == nil then line = events[i] end
            if line then
                n = n + 1
                events[n] = line
            end
        end
        for i = n + 1, count do events[i] = nil end
    end
    return sold, gone, dropped, #cancels - changed
end
FM.MendCancels = MendCancels

function FM.RepairCancels(r)
    if type(r) ~= "table" or (type(r.cancelsRepair) == "number" and r.cancelsRepair >= CANCELS_REPAIR) then return nil end
    r.cancelsRepair = CANCELS_REPAIR
    local sold, gone, dropped, kept = MendCancels(type(r.events) == "table" and r.events or {})
    local result = { t = FM.Now(), sold = sold, gone = gone, dropped = dropped, kept = kept }
    r.cancelsRepaired = result
    local changed = sold + gone + dropped
    if changed > 0 then
        FM.listingsVersion = (FM.listingsVersion or 0) + 1
        if C_Timer and FM.Print then
            C_Timer.After(6, function()
                FM.Print(string.format("Log of your auctions repaired: %d sales and expiries had been logged as cancels, %d cancels stay.",
                    changed, kept))
            end)
        end
    end
    return result
end

local mailOpen = false   -- between MAIL_SHOW and MAIL_CLOSED
local mailListed = false -- a read of this visit to the mailbox found mail: its list is loaded
local mailClosedAt       -- GetTime() when it closed

-- Whether the mailbox is open, or closed so lately that a settled look at your units still tells of it (FM.CheckStock);
-- grace = the seconds after the close that count (the craft log's look comes with the bags' own event: 2)
function FM.MailOpen(grace)
    return mailOpen or mailClosedAt ~= nil and GetTime ~= nil and GetTime() - mailClosedAt < (grace or 5)
end

-- The time an inbox read counts from. The days a mail has left are the server's, of the moment it sent the list: they
-- stand still while the client keeps that list, so a sent time worked out from the current time moves forward with
-- every read of the same list (in the maintainer's log, of the mails read twice within seconds 19 moved a minute
-- forward and 3 back), by minutes when the mailbox stays open that long. A read of the list the read before saw
-- (most of its mails are mails of that read: the same subject with the same days left) therefore counts from the
-- time that list was first read; a list with new values counts from now. Right under both ways a client can keep the
-- days left, standing still or counting down. The list is the server's answer to CheckInbox, which the client may
-- only ask for every so often (C_Mail.CanCheckInbox), so a mailbox opened again can show the list of the visit
-- before: what a read saw is kept across visits
local listSeen = { t = nil, mails = {} }

local function InboxClock(now)
    local mails, n, same = {}, 0, 0
    for i = 1, (GetInboxNumItems()) do
        local _, _, _, subject, _, _, daysLeft = GetInboxHeaderInfo(i)
        if type(daysLeft) == "number" and not FM.IsSecret(daysLeft) then
            local key = tostring(daysLeft) .. "|" .. ((type(subject) == "string" and not FM.IsSecret(subject)) and subject or "")
            n = n + 1
            if listSeen.mails[key] then same = same + 1 end
            mails[key] = true
        end
    end
    -- an empty read says nothing: the list may not have come yet
    if n == 0 then return now end
    if not listSeen.t or same * 2 <= n or now < listSeen.t then listSeen.t = now end
    listSeen.mails = mails
    return listSeen.t
end

-- The time the inbox list the client holds is of (InboxClock); of an empty one, whose mails you may all have taken, that of
-- the last list with mail in it (nil: none this session). scan/Worth.lua: a purchase after it cannot be in the list (FRV-739)
function FM.InboxListTime()
    if (GetInboxNumItems()) == 0 then return listSeen.t end
    return InboxClock(FM.Now())
end

-- The AH mail at an inbox index: { base (its R.mailSeen key), sent, minutes, list ("invoices" or "events"), record
-- (the line's fields) }; nil for any other mail. clock = InboxClock's time of this read
local function ReadMail(i, char, clock)
    local _, _, _, subject, _, _, daysLeft = GetInboxHeaderInfo(i)
    if type(daysLeft) ~= "number" or FM.IsSecret(daysLeft) then return nil end
    local sent = clock - math.max(0, MAIL_DAYS - daysLeft) * 86400
    local minutes = math_floor((sent - FM.EPOCH) / 60)
    local invoiceType, itemName, player, bid, buyout, deposit, cut, _, _, _, count = GetInboxInvoiceInfo(i)
    if type(invoiceType) == "string" and type(itemName) == "string" and not FM.IsSecret(itemName) then
        local fields = { char, invoiceType, Clean(itemName), Clean(player), Enc(count or 1), Enc(bid or 0),
            Enc(buyout or 0), Enc(deposit or 0), Enc(cut or 0) }
        return { base = MailBase(fields[1], fields[2], fields[3], fields[5], fields[6], fields[7]), sent = sent,
            minutes = minutes, list = "invoices", record = fields }
    elseif type(subject) == "string" and not FM.IsSecret(subject) then
        local expiredPattern = PatternFromFormat(AUCTION_EXPIRED_MAIL_SUBJECT)
        local cancelledPattern = PatternFromFormat(AUCTION_REMOVED_MAIL_SUBJECT)
        local kind, name
        if expiredPattern then name = subject:match(expiredPattern) kind = "mexpired" end
        if not name and cancelledPattern then name = subject:match(cancelledPattern) kind = "mcancelled" end
        if name then
            return { base = MailBase(char, kind, Clean(name)), sent = sent, minutes = minutes, list = "events",
                record = { char, kind, Clean(name) } }
        end
    end
    return nil
end

-- The separator between a character's first name and its surname in a full-name key (FM.PlayerFullName)
local function SurnameSeparator()
    local consts = Constants and Constants.CharacterNameSeparatorConsts
    return consts and consts.CHARACTERNAME_SURNAME_SEPARATOR or " "
end

-- Returns the mails this read logged (ReadMail's tables)
local function ScanInbox()
    local logged = {}
    if not (GetInboxNumItems and GetInboxHeaderInfo and GetInboxInvoiceInfo) then return logged end
    local r = FM.R()
    if type(r.mailSeen) ~= "table" then SeedMailSeen(r) end
    local now = FM.Now()
    local clock = InboxClock(now)
    local nowMinutes = math_floor((now - FM.EPOCH) / 60)
    local char = FM.PlayerName()
    -- whether this read lists every mail of the inbox: the mailbox is open, the client shows all the server holds
    -- (Blizzard's inbox compares the same two numbers), and the list is loaded (this read or an earlier one of the
    -- visit found mail: an empty first read may be a list that has not come yet). Then an entry of R.mailSeen that no
    -- mail of this read uses is of a mail that is gone
    local shown, total = GetInboxNumItems()
    local numbers = type(shown) == "number" and type(total) == "number" and not FM.IsSecret(shown) and not FM.IsSecret(total)
    if mailOpen and numbers and shown > 0 then mailListed = true end
    local complete = mailOpen and numbers and total <= shown and mailListed
    -- not while a character that shares this one's first name may still hold mail it logged under that name (its
    -- full-name key began less than a mail's life ago, FRV-35): those entries are this key's, the mail is in its inbox
    local surnamed = char .. SurnameSeparator()
    for key, other in pairs(type(r.charInfo) == "table" and r.charInfo or {}) do
        if type(key) == "string" and key ~= char and key:sub(1, #surnamed) == surnamed and type(other) == "table"
            and type(other.since) == "number" and now - other.since < (MAIL_DAYS + 2) * 86400 then
            complete = false
        end
    end
    -- a character keyed by its full name since 1.23 (FRV-35) logged its mail under its first name before: those
    -- entries, of mail sent before its key began, count as seen too, so the mail still in its inbox is not logged a
    -- second time. Later ones are the other character's (it keeps the first name), never this one's
    local first = FM.PlayerFirstName and FM.PlayerFirstName()
    local info = type(r.charInfo) == "table" and r.charInfo[char]
    local since = first and first ~= char and type(info) == "table" and type(info.since) == "number" and info.since
    local alias = since and (first .. "|") or nil
    local aliasBefore = since and math_floor((since - FM.EPOCH) / 60)

    -- this read of the inbox, grouped by identical mail
    local groups, order = {}, {}
    for i = 1, (GetInboxNumItems()) do
        local mail = ReadMail(i, char, clock)
        if mail then
            local g = groups[mail.base]
            if not g then
                g = {}
                groups[mail.base] = g
                order[#order + 1] = mail.base
            end
            g[#g + 1] = mail
        end
    end

    -- log the mails that are not matched one to one with already logged ones
    for _, base in ipairs(order) do
        local mails = groups[base]
        table.sort(mails, function(a, b) return a.minutes < b.minutes end)
        local seen = {}
        for _, s in ipairs(FM.Split(r.mailSeen[base], ",")) do seen[#seen + 1] = { minutes = Dec(s) or 0 } end
        if alias then
            for _, s in ipairs(FM.Split(r.mailSeen[alias .. base:sub(#char + 2)], ",")) do
                local minutes = Dec(s) or 0
                if minutes < aliasBefore then seen[#seen + 1] = { minutes = minutes, alias = true } end
            end
        end
        for _, mail in ipairs(mails) do
            -- the nearest entry no other mail of this read took
            local match, gap
            for _, s in ipairs(seen) do
                local d = math.abs(s.minutes - mail.minutes)
                if not s.used and d <= MAIL_MATCH_MINUTES and (not gap or d < gap) then match, gap = s, d end
            end
            if match then
                match.used = true
            else
                seen[#seen + 1] = { minutes = mail.minutes, used = true }
                local limit = mail.list == "invoices" and FM.LIMITS.invoicesMax or FM.LIMITS.eventsMax
                local line = FM.Stamp(mail.sent) .. "," .. table_concat(mail.record, ",")
                -- an invoice also notes when you read it: its money reaches you then
                if mail.list == "invoices" then line = line .. "," .. FM.Stamp(now) end
                FM.Log(mail.list, line, limit)
                logged[#logged + 1] = mail
                -- a won auction's units are on their way into your pool, sold units no longer come back (FRV-88)
                if mail.list == "invoices" and FM.PoolMail then FM.PoolMail(mail.record) end
                -- a sale can take a bag's own-gear mark: a bag of the item still in a slot is marked again (FRV-222)
                if mail.list == "invoices" and mail.record[2] == "seller" and FM.CheckGearSoon then FM.CheckGearSoon() end
            end
        end
        local keep = {}
        for _, s in ipairs(seen) do
            -- an entry under the first name moves to this key only when one of this character's mails used it; an
            -- entry no mail used goes when the whole inbox was listed
            if (not s.alias or s.used) and (s.used or not complete) then keep[#keep + 1] = Enc(s.minutes) end
        end
        r.mailSeen[base] = table_concat(keep, ",")
    end
    -- and the entries of this character's mails of which the inbox holds none any more
    if complete then
        local own = char .. "|"
        for base in pairs(r.mailSeen) do
            if not groups[base] and base:sub(1, #own) == own then r.mailSeen[base] = nil end
        end
    end

    -- forget mail that cannot exist anymore
    local oldest = nowMinutes - (MAIL_DAYS + 2) * 1440
    for base, list in pairs(r.mailSeen) do
        local keep = {}
        for _, s in ipairs(FM.Split(list, ",")) do
            if (Dec(s) or 0) >= oldest then keep[#keep + 1] = s end
        end
        r.mailSeen[base] = #keep > 0 and table_concat(keep, ",") or nil
    end
    if logged[1] and FM.DataMoved then FM.DataMoved("mail") end -- sales, purchases and returns told by new mails (FRV-673)
    return logged
end

local inboxPending = false -- the inbox changed and the read of it is still to come (a second later)

-- A mail you take out (FRV-106). TakeInboxMoney, TakeInboxItem, AutoLootMailItem and DeleteInboxItem are the calls
-- Blizzard's mail frame makes (Blizzard_MailFrame/MailFrame.lua: a click, Open All, the mail closed after it was
-- emptied); the mail leaves the inbox a moment after the call, with a MAIL_INBOX_UPDATE. After such a call the
-- mails of its kind (the same R.mailSeen key) the inbox lists are watched for WATCH_SECONDS: one that is no longer
-- listed at a change of the inbox has left, and its entry of R.mailSeen goes with it, so no later mail of the same
-- item, units and price is taken for it. A mail that stays listed, emptied or because the call came to nothing (the
-- client was busy, the bags full), keeps its entry and is not logged again.
-- Not yet verified in game that the inbox follows the calls this way; where it does not, the entry stays until the
-- whole inbox was listed without its mail, as before
local watch = {} -- [key] = { minutes = { the sent minutes of its mails listed at the last look }, t = the last call }

-- The sent minutes of the listed mails per key
local function ListedByBase(char, clock)
    local listed = {}
    for i = 1, (GetInboxNumItems()) do
        local mail = ReadMail(i, char, clock)
        if mail then
            listed[mail.base] = listed[mail.base] or {}
            table.insert(listed[mail.base], mail.minutes)
        end
    end
    return listed
end

-- The minutes of before that after no longer holds, one to one: equal minutes pair first, then minutes one apart
-- (a list that came again counts from another second). Never more than the number of mails the list lost
local function MinutesGone(before, after)
    local used, left = {}, {}
    for _, minutes in ipairs(before) do left[#left + 1] = minutes end
    for gap = 0, 1 do
        local rest = {}
        for _, minutes in ipairs(left) do
            local found
            for i, other in ipairs(after) do
                if not used[i] and math.abs(other - minutes) == gap then found = i break end
            end
            if found then used[found] = true else rest[#rest + 1] = minutes end
        end
        left = rest
    end
    local gone = {}
    for i = 1, math.min(#left, #before - #after) do gone[i] = left[i] end
    return gone
end

-- Drops the entries of the watched mails that left the inbox
local function WatchedGone()
    if not next(watch) then return end
    if not (mailOpen and GetInboxNumItems and GetInboxHeaderInfo and GetInboxInvoiceInfo) then
        watch = {}
        return
    end
    local now = FM.Now()
    local listed = ListedByBase(FM.PlayerName(), InboxClock(now))
    local r = FM.R()
    for base, w in pairs(watch) do
        if now - w.t > WATCH_SECONDS or now < w.t then
            watch[base] = nil
        else
            local after = listed[base] or {}
            local stamps = type(r.mailSeen) == "table" and FM.Split(r.mailSeen[base], ",") or {}
            for _, minutes in ipairs(MinutesGone(w.minutes, after)) do
                -- the entry nearest to the mail that left
                local best, gap
                for i, stamp in ipairs(stamps) do
                    local d = math.abs((Dec(stamp) or 0) - minutes)
                    if d <= MAIL_MATCH_MINUTES and (not gap or d < gap) then best, gap = i, d end
                end
                if best then
                    table.remove(stamps, best)
                    r.mailSeen[base] = #stamps > 0 and table_concat(stamps, ",") or nil
                end
            end
            w.minutes = after
        end
    end
end

-- What the reads at the take-out calls saw (FRV-108), so one visit to the mailbox shows in game whether a hooked call
-- still finds its mail listed: R.mailTakes = { since = the first counted call, calls = take-out calls with the
-- mailbox open, ah = those on an AH mail, logged = AH mails first logged by the read at their own call (the read a
-- second after the inbox changed would have come too late or found nothing new), gone = calls whose mail had already
-- left the list when the hook ran: its index lists no mail or another one than the list held there before the call
-- (Open All takes nearly every mail at index 1, where the next mail moves up; such a mail cannot be logged, so any
-- gone means the hook comes too late) }. `/ffm status` shows it
local function Takes(r)
    local takes = r.mailTakes
    if type(takes) ~= "table" then
        takes = { since = FM.Now() }
        r.mailTakes = takes
    end
    for _, field in ipairs({ "calls", "ah", "logged", "gone" }) do takes[field] = tonumber(takes[field]) or 0 end
    return takes
end

-- The mails the inbox listed at its last change or take-out call, by index (false: no mail there), for telling at a
-- call whether its index still holds the mail it held before: { base, minutes, mail = ReadMail's table of an AH mail };
-- n = how many it listed (identical sales a minute apart read as the same mail: a list that got shorter within the
-- call tells those apart)
local listedAt = {}

-- The mail at an inbox index as listedAt keeps it: { subject, minutes (sent), base and mail (an AH mail's key and
-- ReadMail's table, nil while its invoice has not come) }; nil when the index lists no mail
local function MailAt(i, char, clock)
    local _, _, _, subject, _, _, daysLeft = GetInboxHeaderInfo(i)
    if type(daysLeft) ~= "number" or FM.IsSecret(daysLeft) then return nil end
    local mail = ReadMail(i, char, clock)
    local sent = clock - math.max(0, MAIL_DAYS - daysLeft) * 86400
    return { subject = (type(subject) == "string" and not FM.IsSecret(subject)) and subject or "",
        minutes = math_floor((sent - FM.EPOCH) / 60), base = mail and mail.base, mail = mail }
end

-- Whether two readings are the same mail (the sent minute of one mail can move by one between two reads); when one
-- of them has no invoice yet, by its subject
local function SameMail(a, b)
    if not (a and b) or math.abs(a.minutes - b.minutes) > 1 then return false end
    if a.base and b.base then return a.base == b.base end
    return a.subject == b.subject
end

-- How many mails the inbox lists (nil when the client does not say)
local function ListedCount()
    local shown = GetInboxNumItems()
    if type(shown) ~= "number" or FM.IsSecret(shown) then return nil end
    return shown
end

local function KeepListed(char, clock)
    listedAt = { n = ListedCount() }
    for i = 1, (listedAt.n or 0) do listedAt[i] = MailAt(i, char, clock) or false end
end

-- After a call that takes the mail at index out: the inbox is read, and its kind's mails are watched
local function WatchMail(index)
    if not mailOpen or type(index) ~= "number" or not (GetInboxNumItems and GetInboxHeaderInfo and GetInboxInvoiceInfo) then return end
    local takes = Takes(FM.R())
    takes.calls = takes.calls + 1
    local before, countBefore = listedAt[index], listedAt.n -- what the list held before the call
    -- every call reads the inbox before its mail leaves (FRV-108): a mail taken out within the second before the read
    -- after a change of the inbox, and one that read could not log yet (its invoice not there), are logged at the
    -- call. Until 1.39.1 only while that read was still to come
    local logged = ScanInbox()
    WatchedGone()
    local now, char = FM.Now(), FM.PlayerName()
    local clock = InboxClock(now)
    local found, count = MailAt(index, char, clock), ListedCount()
    if not found or (countBefore and count and count < countBefore) or (before and not SameMail(before, found)) then
        -- the call's mail had left already: the list got shorter within the call, or the index holds another mail
        takes.gone = takes.gone + 1
    elseif found.mail then
        local mail = found.mail
        takes.ah = takes.ah + 1
        for _, other in ipairs(logged) do
            if other.base == mail.base and other.minutes == mail.minutes then
                takes.logged = takes.logged + 1
                break
            end
        end
        watch[mail.base] = { minutes = ListedByBase(char, clock)[mail.base] or {}, t = now }
    end
    KeepListed(char, clock)
end

-- The line of `/ffm status` about the reads at the take-out calls (nil before the first call)
function FM.MailTakesText()
    local takes = FM.R().mailTakes
    if type(takes) ~= "table" or not tonumber(takes.calls) then return nil end
    local since = tonumber(takes.since)
    return string.format("%d take-out calls since %s, %d on AH mails, %d of those logged at the call, %d no longer listed",
        tonumber(takes.calls) or 0, since and (FM.FormatDate(since, true) .. date(" %H:%M", since)) or "?", tonumber(takes.ah) or 0,
        tonumber(takes.logged) or 0, tonumber(takes.gone) or 0)
end

local function HookMailbox()
    if FM.mailboxHooked then return end
    FM.mailboxHooked = true
    for _, name in ipairs({ "TakeInboxMoney", "TakeInboxItem", "AutoLootMailItem", "DeleteInboxItem" }) do
        if type(_G[name]) == "function" then
            hooksecurefunc(name, function(index)
                local ok, err = pcall(WatchMail, index)
                if not ok and geterrorhandler then geterrorhandler()(err) end
            end)
        end
    end
end

FM.On("PLAYER_LOGIN", HookMailbox)
FM.On("MAIL_SHOW", function()
    mailOpen, mailListed = true, false
    moneyLast = Money() or moneyLast -- what you take out from here on is a rise of it
    -- the AH mail that came before this visit is in your hands from now on: the Auctions tab lists sold and expired
    -- auctions until then (FRV-51)
    local r = FM.R()
    if type(r.mailVisit) ~= "table" then r.mailVisit = {} end
    r.mailVisit[FM.PlayerName()] = FM.Now()
    if FM.AuctionsChanged then FM.AuctionsChanged() end
    watch = {}
    -- the list the client still holds from the visit before, if any: a new one comes with MAIL_INBOX_UPDATE
    local ok, err = pcall(function()
        listedAt = {}
        if not (GetInboxNumItems and GetInboxHeaderInfo and GetInboxInvoiceInfo) then return end
        local now = FM.Now()
        KeepListed(FM.PlayerName(), InboxClock(now))
    end)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)
FM.On("MAIL_CLOSED", function()
    mailOpen, mailListed, mailClosedAt = false, false, GetTime and GetTime() or nil
    watch = {}
    listedAt = {}
end)

FM.On("MAIL_INBOX_UPDATE", function()
    -- at once: the time this list counts from, a watched mail that just left, and what each index holds now
    local ok, err = pcall(function()
        if not (GetInboxNumItems and GetInboxHeaderInfo and GetInboxInvoiceInfo) then return end
        local clock = InboxClock(FM.Now())
        WatchedGone()
        KeepListed(FM.PlayerName(), clock)
    end)
    if not ok and geterrorhandler then geterrorhandler()(err) end
    if inboxPending then return end
    inboxPending = true
    C_Timer.After(1, function()
        inboxPending = false
        local ok, err = pcall(ScanInbox)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end)
end)

---------------------------------------------------------------- gold

-- force: record even when unchanged (scan moments); otherwise only changes, at most every 10 minutes; atLogout =
-- the record at logout
function FM.RecordGold(force, atLogout)
    if not GetMoney then return end
    local money = GetMoney()
    if type(money) ~= "number" or FM.IsSecret(money) then return end
    -- right after login GetMoney() can still answer 0, and at logout it does (the maintainer's gold log ended every
    -- session with a 0, FRV-106): the gold recorded before stays
    if money == 0 and (atLogout or (FM.loginAt and FM.Now() - FM.loginAt < 30)) then return end
    local r = FM.R()
    r.goldLast = type(r.goldLast) == "table" and r.goldLast or {}
    local char = FM.PlayerName()
    local last = r.goldLast[char]
    local now = FM.Now()
    if not force and last and (last.copper == money or now - last.t < 600) then return end
    r.goldLast[char] = { t = now, copper = money }
    FM.Log("gold", table_concat({ FM.Stamp(now), char, Enc(money) }, ","), FM.LIMITS.goldMax)
end

FM.On("MAIL_CLOSED", function() FM.RecordGold(false) end)
FM.On("AUCTION_HOUSE_CLOSED", function() FM.RecordGold(false) end)
FM.On("PLAYER_LOGOUT", function() FM.RecordGold(false, true) end)

FM.On("PLAYER_LOGIN", function()
    local r = FM.R()
    -- the class file is UnitClass's second return ("a and f()" kept only the first: every entry was true before 1.23)
    local class
    if UnitClass then _, class = UnitClass("player") end
    r.chars[FM.PlayerName()] = (not FM.IsSecret(class) and type(class) == "string") and class or true
    HookPosting()
    local money = Money()
    if money ~= 0 then moneyLast = money end -- (0: not known yet, the first PLAYER_MONEY tells it)
    FM.loginAt = FM.Now()
    C_Timer.After(5, function() FM.RecordGold(true) end)
end)

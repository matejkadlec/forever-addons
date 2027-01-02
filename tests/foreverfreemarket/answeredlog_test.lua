-- ForeverFreeMarket scan/AnsweredLog.lua: the log of your listings of items sold per auction that were answered within minutes
-- (FRV-1020, R.answered). Rules:
--   * one line a listing, "t,key,unit,units,minutes,others,sign[,sold,end]": "o" once a view shows more units of others at a
--     price up to yours than the view before it while yours stands, "c" once you cancel it, both within 30 minutes of its post
--   * a view tells nothing without one before it, or with one from more than 30 minutes before the post
--   * of several posts at one price a sign belongs to the one that made the auction, by the auctions' rising numbers
--   * AUCTION_CANCELED is a cancel until the AH's word makes it a sale or an expiry: then its line goes
--   * once the listing is over and your auctions were read the line says how many units sold and how it ended
--   * at most 500 lines of 30 days; no search or scan of its own; no seller in it
--   * each sign marks the item (R.answeredMarks, FRV-1023) or starts its mark's time again: whole for 24 hours, then evenly less,
--     gone at 72. A cancel that was none takes its sign back; "Forget" drops the mark until the next sign
--   * a sign counts by the part of its listing that did not sell (FRV-1358): sold out is none, and the mark goes by the sign that
--     weighs the most; marks of an older version are judged by the log as well
-- The whole AddOn at the test Auction House (tests/lib/test_ah.lua).

local H = require("harness")
local AH = require("test_ah")

local SACK, CLOTH = 4499, 2589
local KEY = tostring(SACK)

-- The AH open on Blizzard's page, with sacks and cloth to sell
local function Open()
    local w = AH.New({ frame = 0.25 })
    w.Give(SACK, 20)
    w.Give(CLOTH, 40)
    w.Open()
    return w, w.FM, w.FM.R()
end

local function Post(w, unit, units, hours)
    local loc
    for slot, s in ipairs(w.bags) do
        if s.id == SACK then loc = loc or w.env.ItemLocation:CreateFromBagAndSlot(0, slot) end
    end
    local n, posted = units or 1, #w.server.posted
    w.inClick = true
    w.env.C_AuctionHouse.PostItem(loc, hours or 2, n, nil, unit)
    w.inClick = nil
    H.eq(w.Until(function() return #w.server.posted > posted end, 20), true, "(posted)")
    w.Settle()
end

-- Your running auctions of an item on the server, their IDs
local function Mine(w, item)
    local ids = {}
    for id, a in pairs(w.server.auctions) do
        if a.owner == "me" and a.item == (item or SACK) and not a.died then ids[#ids + 1] = id end
    end
    table.sort(ids)
    return ids
end

local function Search(w, item)
    H.eq(w.Search(item or SACK), true, "(answered)")
    w.Run(1)
end

local function Cancel(w, id)
    w.inClick = true
    w.env.C_AuctionHouse.CancelAuction(id)
    w.inClick = nil
    w.Run(2)
end

-- The lines without their time, their numbers readable: "key unit units minutes others sign[ sold end]"
local function Lines(FM, r)
    local out = {}
    for i, line in ipairs(r.answered or {}) do
        local f = FM.Split(line, ",")
        out[i] = table.concat({ f[2], FM.Dec(f[3]), FM.Dec(f[4]), FM.Dec(f[5]), f[6] == "" and "-" or FM.Dec(f[6]), f[7],
            f[8] and FM.Dec(f[8]) or nil, f[9] }, " ")
    end
    return out
end

H.test("answered log: a listing overtaken within minutes has one line, its first sign", function()
    local w, FM, r = Open()
    w.List(SACK, { { 1000, 1 }, { 1200, 2 } })
    Search(w)
    Post(w, 990)
    Search(w)
    H.same(Lines(FM, r), {}, "nothing came")
    w.Run(180)
    w.OtherPosts(SACK, 1100, 1)
    Search(w)
    H.same(Lines(FM, r), {}, "a dearer one is no answer")
    w.OtherPosts(SACK, 990, 2)
    Search(w)
    H.same(Lines(FM, r), { KEY .. " 990 1 3 2 o" }, "two at its price, 3 minutes after the post")
    w.OtherPosts(SACK, 900, 1)
    Search(w)
    Cancel(w, Mine(w)[1])
    H.eq(#Lines(FM, r), 1, "no second line of the same listing")
end)

H.test("answered log: what a view does not tell writes nothing", function()
    -- the first view of the item has none before it
    local w, FM, r = Open()
    w.List(SACK, { { 900, 1 } })
    Post(w, 1000)
    Search(w)
    H.same(Lines(FM, r), {}, "no view before")
    -- what stood under it before the post is no answer
    Search(w)
    H.same(Lines(FM, r), {}, "the same units")
    -- it sold before the view: whether they overtook it is not told
    w.OtherBuys(Mine(w)[1])
    w.OtherPosts(SACK, 950, 1)
    Search(w)
    H.same(Lines(FM, r), {}, "yours is gone")
    -- half an hour later
    Post(w, 990)
    Search(w)
    w.Run(31 * 60)
    w.OtherPosts(SACK, 980, 1)
    Search(w)
    H.same(Lines(FM, r), {}, "31 minutes after the post")
    -- a view from over 30 minutes before the post
    w.Run(31 * 60)
    w.OtherPosts(SACK, 960, 1)
    Post(w, 970)
    Search(w)
    H.same(Lines(FM, r), {}, "the units may be older than the post")
end)

H.test("answered log: a cancel within 30 minutes, with the units of others the newest view shows", function()
    local w, FM, r = Open()
    w.List(SACK, { { 900, 2 }, { 1000, 1 }, { 1200, 5 } })
    Search(w)
    Post(w, 1000)
    w.Run(120)
    Cancel(w, Mine(w)[1])
    H.same(Lines(FM, r), { KEY .. " 1000 1 2 3 c" }, "2 cheaper and 1 at the price")
    Post(w, 1100)
    w.Run(31 * 60)
    Cancel(w, Mine(w)[1])
    H.eq(#Lines(FM, r), 1, "31 minutes after its post: none")
    w.Run(65 * 60)
    Post(w, 950)
    w.Run(60)
    Cancel(w, Mine(w)[1])
    H.same(Lines(FM, r)[2], KEY .. " 950 1 1 - c", "the last view is over 90 minutes old: units not known")
end)

H.test("answered log: of several posts at one price a sign belongs to the one that made the auction", function()
    -- the older one cancelled after its half hour, while the newer one stands
    local w, FM, r = Open()
    Post(w, 1000)
    w.Run(40 * 60)
    Post(w, 1000)
    w.Run(120)
    Cancel(w, Mine(w)[1])
    H.same(Lines(FM, r), {}, "42 minutes after its post, whatever the newer one's age")
    Cancel(w, Mine(w)[1])
    H.same(Lines(FM, r), { KEY .. " 1000 1 2 0 c" }, "the newer one's own cancel")
    -- both within the half hour, the older one first
    w, FM, r = Open()
    Post(w, 1000)
    w.Run(10 * 60)
    Post(w, 1000)
    w.Run(120)
    Cancel(w, Mine(w)[1])
    Cancel(w, Mine(w)[1])
    H.same(Lines(FM, r), { KEY .. " 1000 1 12 0 c", KEY .. " 1000 1 2 0 c" }, "a line each")
    -- a post of several auctions has the number of its first; its others are its own, not the newer post's
    w, FM, r = Open()
    Post(w, 1000, 3)
    w.Run(10 * 60)
    Post(w, 1000, 2)
    w.Run(120)
    Cancel(w, Mine(w)[3])
    H.same(Lines(FM, r), { KEY .. " 1000 3 12 0 c" }, "the third auction of the first post")
    Cancel(w, Mine(w)[4])
    H.same(Lines(FM, r)[2], KEY .. " 1000 2 2 0 c", "the second of the second")
    -- overtaken: the one that sold before is not
    w, FM, r = Open()
    w.List(SACK, { { 2000, 1 } })
    Post(w, 1000)
    w.Run(60)
    w.OtherBuys(Mine(w)[1])
    Search(w)
    w.Run(5 * 60)
    Post(w, 1000)
    w.OtherPosts(SACK, 990, 1)
    w.Run(60)
    Search(w)
    H.same(Lines(FM, r), { KEY .. " 1000 1 1 1 o" }, "the one that stands")
end)

H.test("answered log: a sale and an expiry leave no line, whichever of the AH's words comes first", function()
    for seed = 1, 3 do
        local w = AH.New({ seed = seed, frame = 0.25 })
        local FM = w.FM
        w.Give(SACK, 9)
        w.Open()
        for _ = 1, 3 do Post(w, 1000) end
        for _, id in ipairs(Mine(w)) do
            w.OtherBuys(id)
            w.Run(3)
        end
        H.same(Lines(FM, FM.R()), {}, "three sales")
        Post(w, 1000)
        w.MyExpires(Mine(w)[1])
        w.Run(3)
        H.same(Lines(FM, FM.R()), {}, "an expiry")
    end
    -- the event first, its word a second later
    local w, FM, r = Open()
    w.o.saleFiresCanceled = false
    Post(w, 1000)
    local id = Mine(w)[1]
    w.Fire("AUCTION_CANCELED", id)
    H.eq(#Lines(FM, r), 1, "a cancel so far")
    w.Run(1)
    w.Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", w.env.Enum.AuctionHouseNotification.AuctionSold, "Huge Brown Sack", id)
    H.eq(#Lines(FM, r), 0, "a sale after all")
end)

H.test("answered log: how the listing ended is added once your auctions were read after it", function()
    local w, FM, r = Open()
    w.List(SACK, { { 2000, 1 } })
    Search(w)
    local function Settle()
        w.Run(120)
        H.eq(w.Owned(), true, "(your auctions)")
        w.Run(1)
        FM.ListingsRecord(math.floor((FM.Now() - FM.EPOCH) / 60))
    end
    Post(w, 1000)
    w.OtherPosts(SACK, 1000, 1)
    Search(w)
    Settle()
    H.same(Lines(FM, r), { KEY .. " 1000 1 0 1 o" }, "it still runs")
    w.OtherBuys(Mine(w)[1])
    Settle()
    H.same(Lines(FM, r), { KEY .. " 1000 1 0 1 o 1 s" }, "it sold")
    Post(w, 900)
    w.Run(60)
    Cancel(w, Mine(w)[1])
    Settle()
    H.eq(Lines(FM, r)[2], KEY .. " 900 1 1 0 c 0 c", "cancelled")
    Settle()
    H.eq(#FM.Split(r.answered[2], ","), 9, "once")
end)

H.test("answered log: at most 500 lines, none over 30 days old", function()
    local w, FM, r = Open()
    local now = math.floor((FM.Now() - FM.EPOCH) / 60)
    r.answered = {}
    for i = 1, 520 do r.answered[i] = table.concat({ FM.Enc(now - 2000 + i), "1", "2s", "1", "3", "1", "c" }, ",") end
    Post(w, 1000)
    Cancel(w, Mine(w)[1])
    H.eq(#r.answered, 500, "the newest 500")
    H.eq(FM.Split(r.answered[500], ",")[2], KEY, "with the new one")
    H.eq(FM.Dec(FM.Split(r.answered[1], ",")[1]), now - 2000 + 22, "the oldest left out")
    for i = 1, 499 do r.answered[i] = table.concat({ FM.Enc(now - 30 * 1440 - 250 + i), "1", "2s", "1", "3", "1", "c" }, ",") end
    Post(w, 1100)
    Cancel(w, Mine(w)[1])
    local oldest = FM.Dec(FM.Split(r.answered[1], ",")[1])
    H.eq(oldest >= now - 30 * 1440 and #r.answered < 260 and #r.answered > 240, true, "30 days: " .. #r.answered)
end)

H.test("answered log: it asks the Auction House for nothing and names no seller", function()
    local function Visit(withLog)
        local w, FM, r = Open()
        if not withLog then FM.AnsweredView, FM.AnsweredCancel, FM.AnsweredSettle, FM.AnsweredMark = nil, nil, nil, nil end
        w.List(SACK, { { 1000, 1, seller = "Sneakyseller" } })
        Search(w)
        Post(w, 990)
        w.OtherPosts(SACK, 980, 1, "Sneakyseller")
        Search(w)
        Post(w, 970)
        Cancel(w, Mine(w)[1])
        w.Run(30)
        return w, FM, r
    end
    local w, FM, r = Visit(true)
    H.eq(#r.answered, 1, "a line")
    for _, line in ipairs(r.answered) do
        H.eq(line:match("^%w+,%d+,%w+,%w+,%w+,%w*,[oc]$") ~= nil, true, "its seven fields: " .. line)
        H.eq(line:find(FM.Hash("Sneakyseller"), 1, true), nil, "no seller")
    end
    H.eq(r.answeredMarks[KEY]:match("^%w+,%w+,%w+$") ~= nil, true, "its mark is two times and a number: " .. r.answeredMarks[KEY])
    local without = Visit(false)
    for _, call in ipairs({ "SendSearchQuery", "SendSellSearchQuery", "SendBrowseQuery", "ReplicateItems", "QueryOwnedAuctions" }) do
        H.eq(#w.Calls(call), #without.Calls(call), call .. ": as often as without the log")
    end
end)

H.test("answered log: not of a commodity, of a neutral house or of an item with variants whose units may be another's", function()
    local w, FM, r = Open()
    w.List(SACK, { { 1000, 1 } })
    Search(w)
    Post(w, 990)
    FM.HasVariants = function() return true end
    w.OtherPosts(SACK, 980, 1)
    Search(w)
    H.same(Lines(FM, r), {}, "a view of variants")
    Cancel(w, Mine(w)[1])
    H.same(Lines(FM, r), { KEY .. " 990 1 0 - c" }, "your cancel tells, the others' units do not")
    H.eq(FM.AnsweredMark(KEY, FM.Now()).signs, 1, "one sign, the cancel")
    r.answered, r.answeredMarks = nil, nil
    local loc
    for slot, s in ipairs(w.bags) do
        if s.id == CLOTH then loc = w.env.ItemLocation:CreateFromBagAndSlot(0, slot) end
    end
    w.inClick = true
    w.env.C_AuctionHouse.PostCommodity(loc, 2, 10, 50)
    w.inClick = nil
    w.Run(5)
    Cancel(w, Mine(w, CLOTH)[1])
    H.same({ r.answered, r.answeredMarks }, {}, "a commodity's cancel")
    -- a neutral house: its own data hold the post
    FM.AnsweredCancel({ posts = r.posts, events = r.events }, "1", true)
    H.same({ r.answered, r.answeredMarks }, {}, "another house's")
end)

---------------------------------------------------------------- the mark (FRV-1023)

-- How the item stands: "signs weight" of its mark, "none" without one
local function MarkNow(FM)
    local mark = FM.AnsweredMark(KEY, FM.Now())
    return mark and string.format("%d x%.2f", mark.signs, mark.weight) or "none"
end

H.test("answered mark: a cancel within 30 minutes of the post sets it, a later one does not", function()
    local w, FM, r = Open()
    Post(w, 1000)
    w.Run(31 * 60)
    Cancel(w, Mine(w)[1])
    H.same({ MarkNow(FM), r.answeredMarks }, { "none" }, "after 31 minutes: nothing is saved")
    Post(w, 1000)
    w.Run(29 * 60)
    H.eq(MarkNow(FM), "none", "posted alone is no sign")
    Cancel(w, Mine(w)[1])
    H.eq(MarkNow(FM), "1 x1.00", "after 29 minutes")
    H.eq(FM.AnsweredMark("2589", FM.Now()), nil, "another item has none")
end)

H.test("answered mark: a view that shows you overtaken within 30 minutes sets it, each one more renews it", function()
    local w, FM = Open()
    w.List(SACK, { { 1000, 1 } })
    Search(w)
    Post(w, 990)
    Search(w)
    H.eq(MarkNow(FM), "none", "nobody came")
    w.OtherPosts(SACK, 995, 1)
    Search(w)
    H.eq(MarkNow(FM), "none", "a dearer one")
    w.OtherPosts(SACK, 990, 1)
    Search(w)
    H.eq(MarkNow(FM), "1 x1.00", "one at your price")
    local first = FM.AnsweredMark(KEY, FM.Now()).t
    w.Run(10 * 60)
    Search(w)
    H.eq(MarkNow(FM), "1 x1.00", "the same units are no new sign")
    w.OtherPosts(SACK, 980, 1)
    Search(w)
    H.eq(MarkNow(FM), "2 x1.00", "the listing has its line, the sign still counts")
    H.eq(FM.AnsweredMark(KEY, FM.Now()).t >= first + 600, true, "from now on")
    w.Run(25 * 60)
    w.OtherPosts(SACK, 970, 1)
    Search(w)
    H.eq(MarkNow(FM), "2 x1.00", "35 minutes after the post")
end)

H.test("answered mark: whole for 24 hours after the last sign, half at 48, gone at 72; a new sign starts its time again", function()
    local w, FM, r = Open()
    Post(w, 1000)
    Cancel(w, Mine(w)[1])
    local t = FM.AnsweredMark(KEY, FM.Now()).t
    local function At(hours)
        local mark = FM.AnsweredMark(KEY, t + hours * 3600)
        return mark and mark.weight or "none"
    end
    H.same({ At(0), At(23), At(24), At(36), At(48), At(60), At(71), At(72), At(100) }, { 1, 1, 1, 0.75, 0.5, 0.25, 1 / 48, "none", "none" }, "by the hours")
    H.eq(FM.AnsweredMark(KEY, t + 7200).till, t + 72 * 3600, "its end")
    w.Run(48 * 3600)
    H.eq(MarkNow(FM), "1 x0.50", "two days on")
    Post(w, 1000)
    Cancel(w, Mine(w)[1])
    H.eq(MarkNow(FM), "2 x1.00", "renewed")
    w.Run(72 * 3600)
    H.eq(MarkNow(FM), "none", "over")
    H.eq(r.answeredMarks[KEY] ~= nil, true, "(still saved)")
    FM.listingsVersion = (FM.listingsVersion or 0) + 1
    FM.ListingsRecord(math.floor((FM.Now() - FM.EPOCH) / 60))
    H.eq(r.answeredMarks[KEY], nil, "the next look at your listings takes it out")
    Post(w, 1000)
    Cancel(w, Mine(w)[1])
    H.eq(MarkNow(FM), "1 x1.00", "counted from the start")
end)

H.test("answered mark: a sale does not end it; a cancel that was a sale after all takes its own sign back", function()
    local w, FM = Open()
    w.o.saleFiresCanceled = false
    local function Word(id) w.Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", w.env.Enum.AuctionHouseNotification.AuctionSold, "Huge Brown Sack", id) end
    Post(w, 1000)
    local function Newest() return Mine(w)[#Mine(w)] end -- (the server still lists what only the event ended)
    local first = Newest()
    w.Fire("AUCTION_CANCELED", first)
    H.eq(MarkNow(FM), "1 x1.00", "a cancel so far")
    w.Run(1)
    Word(first)
    H.eq(MarkNow(FM), "none", "it was a sale")
    -- a real sign between a cancel and the word on it
    Post(w, 1000)
    Cancel(w, Newest())
    local before = FM.AnsweredMark(KEY, FM.Now()).t
    w.Run(3600)
    Post(w, 1100)
    local second = Newest()
    w.Fire("AUCTION_CANCELED", second)
    H.eq(MarkNow(FM), "2 x1.00", "two")
    w.Run(1)
    Word(second)
    H.same({ MarkNow(FM), FM.AnsweredMark(KEY, FM.Now()).t }, { "1 x1.00", before }, "the first one's time again")
    w.OtherBuys(second)
    w.Run(3)
    H.eq(MarkNow(FM), "1 x1.00", "sold: the mark stands")
end)

H.test("answered mark: Forget drops it until the next sign", function()
    local w, FM, r = Open()
    Post(w, 1000)
    Post(w, 1000)
    local ids, listings = Mine(w), FM.listingsVersion or 0
    Cancel(w, ids[1])
    FM.AnsweredForget(KEY)
    H.same({ MarkNow(FM), r.answeredMarks[KEY] }, { "none" }, "gone")
    H.eq((FM.listingsVersion or 0) > listings, true, "the next plan and the tooltips read it")
    H.eq(#r.answered, 1, "the log keeps its line")
    Cancel(w, ids[2])
    H.eq(MarkNow(FM), "1 x1.00", "a new sign")
    -- a late word on the cancel from before does not touch it
    w.Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", w.env.Enum.AuctionHouseNotification.AuctionSold, "Huge Brown Sack", ids[1])
    H.eq(MarkNow(FM), "1 x1.00", "that one stays")
end)

H.test("answered mark: in words, by whole hours, and part of what a kept pick goes by", function()
    local w, FM = Open()
    w.env.date = os.date
    Post(w, 1000)
    Cancel(w, Mine(w)[1])
    local now = FM.Now()
    local function Text(hours) return FM.AnsweredText(FM.AnsweredMark(KEY, now + hours * 3600)) end
    local t = FM.AnsweredMark(KEY, now).t
    local till = FM.FormatDate(t + 72 * 3600, true) .. " " .. os.date("%H:%M", t + 72 * 3600)
    H.eq(Text(0), "others answer your price within minutes, seen under 1h ago (counted until " .. till .. ")", "just now")
    H.eq(Text(2), "others answer your price within minutes, seen 2h ago (counted until " .. till .. ")", "2 hours on")
    H.eq(Text(50), "others answer your price within minutes, seen 2d ago (counted until " .. till .. ")", "2 days on")
    local with = FM.ConfidenceMark(KEY, now)
    FM.AnsweredForget(KEY)
    H.eq(FM.ConfidenceMark(KEY, now) ~= with, true, "dropped: judged again")
end)

---------------------------------------------------------------- what the listings of the signs brought (FRV-1358)

-- The marks after the record of your listings is read: signs = { hours ago, units, sold, still up } of one listing each, the oldest
-- first, each 5 minutes after its post; old: the mark as a version before 1.287 wrote it. Returns FM and the book
local function Judged(signs, old, forget)
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/AnsweredLog.lua" })
    FM.InitializeSavedData()
    local now, r, list = 400000, FM.R(), {}
    r.answered, r.answeredMarks = {}, {}
    for i, s in ipairs(signs) do
        local t = now - s[1] * 60
        r.answered[i] = table.concat({ FM.Enc(t), KEY, FM.Enc(900 + i), FM.Enc(s[2]), FM.Enc(5), "", "o" }, ",")
        list[i] = { kind = "i", t = t - 5, unit = 900 + i, n = s[2], sold = s[3], cancelled = 0, open = s[4], finish = s[4] and now + 60 or t + 60, char = "Me" }
    end
    local last = now - signs[#signs][1] * 60
    r.answeredMarks[KEY] = table.concat({ FM.Enc(last), FM.Enc(#signs), not old and FM.Enc(now - (forget or signs[1][1]) * 60) or nil }, ",")
    local book = { now = now, byKey = { [KEY] = list }, looked = { Me = now } }
    FM.AnsweredSettle(book, r)
    local mark = FM.AnsweredMark(KEY, FM.EPOCH + now * 60)
    return mark and string.format("%d: %dh x%.2f", mark.signs, mark.hours, mark.weight) or "none", FM, r, book
end

H.test("answered mark: a listing that sold out is no sign, one sold in part counts by the rest", function()
    for _, old in ipairs({ false, true }) do
        local of = old and " (an older version's mark)" or ""
        H.eq((Judged({ { 2, 4, 4 } }, old)), "none", "sold out" .. of)
        H.eq((Judged({ { 2, 4, 0 } }, old)), "1: 2h x1.00", "came back unsold: as before" .. of)
        H.eq((Judged({ { 2, 4, 3 } }, old)), "1: 2h x0.25", "three of four sold" .. of)
        H.eq((Judged({ { 2, 4, 1, true } }, old)), "1: 2h x1.00", "still up: whole, whatever sold so far" .. of)
        -- two signs, the later one's listing sold out: back to the one before, its own time
        H.eq((Judged({ { 36, 2, 0 }, { 2, 2, 2 } }, old)), "1: 36h x0.75", "the sign before it" .. of)
        H.eq((Judged({ { 36, 2, 2 }, { 2, 2, 0 } }, old)), "1: 2h x1.00", "the earlier one sold out" .. of)
        H.eq((Judged({ { 36, 2, 2 }, { 2, 2, 2 } }, old)), "none", "both" .. of)
        -- the later one weighs less than the one before it
        H.eq((Judged({ { 36, 4, 0 }, { 2, 4, 3 } }, old)), "2: 36h x0.75", "the one that weighs the most" .. of)
    end
end)

H.test("answered mark: judged once more it stays; one from before a Forget does not come back", function()
    local said, FM, r, book = Judged({ { 36, 4, 0 }, { 2, 4, 3 } })
    local was = r.answeredMarks[KEY]
    FM.AnsweredSettle(book, r)
    H.same({ said, r.answeredMarks[KEY] }, { "2: 36h x0.75", was }, "the same mark")
    H.eq((Judged({ { 36, 2, 0 }, { 2, 2, 2 } }, false, 3)), "none", "the sign 36 hours ago was forgotten")
end)

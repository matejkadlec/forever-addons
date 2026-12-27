-- ForeverFreeMarket: a post's deposit as it was really paid (FRV-226). scan/Ledger.lua (the post line's two deposit
-- fields), trade/Cost.lua (FM.PostDepositKnown), scan/Worth.lua (FM.PostDeposit) and trade/Performance.lua.
-- Rules:
--   * a post line is "t,char,key,qty,unit,duration,kind[,auctionID[,paid,calc[,second]]]": paid = the gold that left you after
--     the post, calc = what the client's calculator said at the post (a commodity at least 1c, also under 1s: the AH
--     no longer takes the 1s floor since 2026-11-18, FRV-242). A line only grows at its end; a post whose auction ID
--     never came has an empty one
--   * the gold that leaves from a post on belongs to it, until the next post, 3 quiet seconds, the AH closing or a
--     logout; each auction made and each fall of your gold starts the 3 seconds again (a post of several auctions)
--   * a purchase or a cancel asked for in that time ends it without paid: its gold cannot be told from the deposit's. While
--     the auction ID is still to come the line waits for it, then the calculator's answer follows (FRV-1201)
--   * a post that makes the full log drop its oldest lines gets its auction ID and deposit like any other (FRV-916)
--   * a post's deposit is paid, else calc; a post without them takes it from your sale mails: its sold units at what
--     their mails gave back, its other units at the same per unit; a post that sold nothing at the rate of the item's
--     other posts of the same duration (a commodity: the lowest per unit, at least 1s for a post made before
--     2026-11-18 06:11 CET and 1c since; single auctions: the deposit most mails name); else the rule (FM.Deposit) as
--     of the post's own time
--   * every reader of the line copes with the two fields (they come after the auction ID)
--   * second = the seconds into the stamp's minute, written at the logout behind the other fields: a plan's picks count the
--     posts made after it, to the second, in the session of the post and after a /reload alike (FRV-893)
-- The posts are made at the test Auction House (lib/test_ah.lua): it takes the deposit and gives the auction ID, late or never.
-- What the real AH takes is only seen in the game.
local H = require("harness")
local AH = require("test_ah")
local F = require("fixtures")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/AHTraffic.lua", "scan/Ledger.lua", "scan/Worth.lua",
    "scan/Characters.lua", "trade/Crafts.lua", "trade/Cost.lua", "trade/Basis.lua", "trade/Performance.lua",
    "trade/PickState.lua" }
local NOW = 1795100040 -- epoch seconds, a whole minute
local CUT = 1794978660 -- 2026-11-18 06:11 CET (05:11 UTC): the first post seen without the 1s floor
local LAST_FLOOR = CUT - (7 * 60 + 42) * 60 -- 2026-11-17 22:29 CET: the last post seen with it
local CLOTH, CLOTH_NAME = 4338, "Mageweave Cloth"
local PANTS, PANTS_NAME = 7349, "Fine Leather Pants"
local LINEN = 2589 -- (what another window buys)
local ITEMS = { [CLOTH] = { name = CLOTH_NAME, stack = 20, vendor = 100, class = 7 },
    [PANTS] = { name = PANTS_NAME, stack = 1, vendor = 829, class = 4 } }
local RATE = { [CLOTH] = 20, [PANTS] = 165 } -- the calculator's answer per unit

-- A session of "Ada" at the AH. w.o.deposit = what the calculator answers, w.o.depositTaken = what a post really takes (the
-- same until a test sets it)
local function Session(saved, clock)
    local w = AH.With(FILES, { clock = clock or NOW, wholeSeconds = true, money = 1000000, items = ITEMS,
        deposit = function(item, _, units) return RATE[item] * units end })
    local FM, env = w.FM, w.env
    env.ForeverMarketDB = saved
    env.UnitName = function() return "Ada" end
    env.UnitNameUnmodified = function() return "Ada" end
    env.UnitGUID = function() return "G-A" end
    FM.InitializeSavedData()
    w.Fire("PLAYER_LOGIN") -- hooks the posting calls
    w.open, FM.ahOpen = true, true
    local r = FM.R()
    r.names[tostring(CLOTH)], r.names[tostring(PANTS)] = CLOTH_NAME, PANTS_NAME
    return FM, env, w, r
end

-- The click on Post: qty units out of your bags, at 4s 50c a unit (cloth) or 5g (pants)
local function Sell(w, item, duration, qty)
    w.Give(item, qty)
    local loc
    for slot, s in ipairs(w.bags) do
        if s.id == item then loc = w.env.ItemLocation:CreateFromBagAndSlot(0, slot) end
    end
    if item == CLOTH then
        w.env.C_AuctionHouse.PostCommodity(loc, duration, qty, 450)
    else
        w.env.C_AuctionHouse.PostItem(loc, duration, qty, nil, 50000)
    end
end

-- The next auction is made: its ID; nil when none is within a minute and a half
local function Created(w)
    local before = w.fired.AUCTION_HOUSE_AUCTION_CREATED or 0
    local came = w.Until(function() return (w.fired.AUCTION_HOUSE_AUCTION_CREATED or 0) > before end, 90)
    return came and w.server.posted[#w.server.posted].id or nil
end

-- Gold leaves for something else than the AH (a repair)
local function Repair(w, copper)
    w.money = w.money - copper
    w.Fire("PLAYER_MONEY")
end

local function Fields(line)
    local f = {}
    for field in (line .. ","):gmatch("([^,]*),") do f[#f + 1] = field end
    return f
end

H.test("post deposit: a commodity post keeps the gold that left and the calculator's answer after its auction ID", function()
    local FM, env, w, r = Session(nil)
    local told = {} -- a Stock pick hears of a post (FRV-626)
    FM.PickPosted = function(key) told[#told + 1] = key end
    local since = env.clock
    Sell(w, CLOTH, 2, 20)
    H.eq(#Fields(r.posts[1]), 7, "at the click: the line as before")
    H.same(told, { tostring(CLOTH) }, "told at the click")
    H.same({ FM.PostedSince(tostring(CLOTH), since), FM.PostedSince(tostring(CLOTH), since + 1), FM.PostedSince("1", since) }, { 20, 0, 0 },
        "its progress in the same minute: the units posted from that second on")
    H.same({ FM.PostedSince(tostring(CLOTH), since - 120), FM.PostedSince(tostring(CLOTH), since - 120, "Other") }, { 20, 0 },
        "and later, from the log, of this character")
    local id = Created(w)
    H.eq(#Fields(r.posts[1]), 8, "the auction ID is in the line, the deposit not yet")
    w.Run(3)
    local f = Fields(r.posts[1])
    H.same({ f[2], f[3], f[4], f[5], f[6], f[7], f[8], f[9], f[10] },
        { "Ada", tostring(CLOTH), B(20), B(450), "2", "c", B(id), B(400), B(400) }, "paid and calc at the line's end")
    H.eq(FM.PostDepositKnown(r, 1), 400, "the post's deposit is what left")
    -- gold that leaves later is no longer this post's
    Repair(w, 999)
    w.Run(3)
    H.eq(Fields(r.posts[1])[9], B(400), "a later fall changes nothing")
end)

H.test("post deposit: the calculator's answer for a commodity stands under 1s too, at least 1c; paid stands when it differs", function()
    local FM, _, w, r = Session(nil)
    w.o.deposit = function() return 50 end
    Sell(w, CLOTH, 2, 1)
    Created(w)
    w.Run(3)
    local f = Fields(r.posts[1])
    H.same({ f[9], f[10] }, { B(50), B(50) }, "one Mageweave Cloth: the calculator's 50c, no 1s floor (FRV-242)")
    H.eq(FM.PostDepositKnown(r, 1), 50, "and its deposit is 50c")
    -- an answer of 0 (a vendor price of 0): the 1c a post pays at least
    w.o.deposit, w.o.depositTaken = function() return 0 end, function() return 1 end
    Sell(w, CLOTH, 2, 1)
    Created(w)
    w.Run(3)
    H.same({ Fields(r.posts[2])[9], Fields(r.posts[2])[10] }, { B(1), B(1) }, "0 counts as 1c")
    -- the next post: the calculator says 400, 380 leave
    w.o.deposit, w.o.depositTaken = function() return 400 end, function() return 380 end
    Sell(w, CLOTH, 2, 20)
    Created(w)
    w.Run(3)
    H.same({ Fields(r.posts[3])[9], Fields(r.posts[3])[10] }, { B(380), B(400) }, "both are kept")
    H.eq(FM.PostDepositKnown(r, 3), 380, "the gold that left stands")
end)

H.test("post deposit: a post of several single auctions takes every fall, each new auction keeps it open", function()
    local _, env, w, r = Session(nil)
    w.o.delay.post = { 2, 2, 2 } -- each auction comes 2 s after its request
    local posted = env.clock
    Sell(w, PANTS, 2, 3)
    local id = Created(w)
    Created(w)
    w.Run(2)
    H.same({ #Fields(r.posts[1]), env.clock - posted > 4, #w.server.posted }, { 8, true, 2 },
        "4 s after the post, 2 s after its last auction: still open")
    Created(w)
    w.Run(3)
    local f = Fields(r.posts[1])
    H.same({ f[7], f[8], f[9], f[10] }, { "i", B(id), B(495), B(495) }, "three falls of 1s 65c: 4s 95c")
end)

-- Review round 4 of PR 94: a post of several auctions that one of the time limits cut off was settled with the gold
-- that had left so far, and that partial sum stood before the calculator's answer for the whole post
H.test("post deposit: a post of several auctions that is not seen to make all of them keeps no partial sum", function()
    -- its steps are further apart than the quiet seconds: it stays open and takes every fall
    local _, _, w, r = Session(nil)
    w.o.delay.post = { 6, 6, 6 }
    Sell(w, PANTS, 2, 3)
    Created(w)
    w.Run(5)
    H.same({ #Fields(r.posts[1]), #w.server.posted }, { 8, 1 }, "1 of 3 made, 5 quiet seconds: still open")
    Created(w)
    w.Run(5)
    Created(w)
    w.Run(3)
    H.same({ Fields(r.posts[1])[9], Fields(r.posts[1])[10] }, { B(495), B(495) }, "all three made: the whole deposit")
    -- one whose second step comes after half a minute (review round 5 of PR 94): the wait for an auction ID, which it
    -- has, settles nothing, and all three falls count
    local _, _, w5, r5 = Session(nil)
    Sell(w5, PANTS, 2, 3)
    Created(w5)
    w5.nextLate.post = 32
    w5.Run(31)
    H.same({ #Fields(r5.posts[1]), #w5.server.posted }, { 8, 1 }, "31 s into a post that still makes its auctions: open")
    Created(w5)
    Created(w5)
    w5.Run(3)
    H.same({ Fields(r5.posts[1])[9], Fields(r5.posts[1])[10] }, { B(495), B(495) }, "seen whole within a minute: the whole deposit")
    -- one that still runs after a minute: the falls so far are a part, the calculator's answer stands alone
    local FM2, env2, w2, r2 = Session(nil)
    local posted = env2.clock
    Sell(w2, PANTS, 2, 3)
    local id = Created(w2)
    w2.nextLate.post = 61
    Created(w2)
    H.same({ env2.clock - posted > 60, #w2.server.posted }, { true, 2 }, "(the second one after a minute)")
    local f = Fields(r2.posts[1])
    H.same({ f[8], f[9], f[10] }, { B(id), "", B(495) }, "a fall 61 s into the post: no paid, calc kept")
    H.eq(FM2.PostDepositKnown(r2, 1), 495, "the calculator's answer is the deposit")
    -- one the AH closes on after 1 of 3: no partial sum either
    local _, _, w3, r3 = Session(nil)
    Sell(w3, PANTS, 2, 3)
    Created(w3)
    w3.Fire("AUCTION_HOUSE_CLOSED")
    H.same({ Fields(r3.posts[1])[9], Fields(r3.posts[1])[10] }, { "", B(495) }, "cut off by the AH closing: calc alone")
    -- one that fails after 2 of 3: no more auctions come, what left is all that left
    local _, _, w4, r4 = Session(nil)
    Sell(w4, PANTS, 2, 3)
    Created(w4)
    Created(w4)
    w4.nextRefuse.post = AH.ERR.Database
    w4.Until(function() return w4.fired.AUCTION_MULTISELL_FAILURE ~= nil end, 10)
    w4.Run(3)
    H.same({ Fields(r4.posts[1])[9], Fields(r4.posts[1])[10] }, { B(330), B(495) }, "failed after two: the gold of the two")
end)

H.test("post deposit: the 0 that your gold reads at a logout is no fall", function()
    local _, _, w, r = Session(nil)
    Sell(w, CLOTH, 2, 20)
    Created(w)
    -- a /reload right after the post: GetMoney answers 0 while a PLAYER_MONEY still comes
    w.money = 0
    w.Fire("PLAYER_MONEY")
    w.Fire("PLAYER_LOGOUT")
    H.same({ Fields(r.posts[1])[9], Fields(r.posts[1])[10] }, { B(400), B(400) }, "the purse is not added to the deposit")
end)

H.test("post deposit: the next post settles the one before, the gold from then on is the new one's", function()
    local _, _, w, r = Session(nil)
    Sell(w, CLOTH, 2, 20)
    Created(w)
    w.Settle()
    H.eq(#Fields(r.posts[1]), 8, "(the first is still open)")
    Sell(w, CLOTH, 2, 6)
    H.same({ Fields(r.posts[1])[9], Fields(r.posts[1])[10] }, { B(400), B(400) }, "the first is settled at the second's click")
    local id = Created(w)
    w.Fire("AUCTION_HOUSE_CLOSED")
    H.same({ Fields(r.posts[2])[8], Fields(r.posts[2])[9] }, { B(id), B(120) }, "the second when the AH closes")
end)

H.test("post deposit: a purchase or a cancel in between leaves no paid, the calculator's answer stays", function()
    for _, call in ipairs({ "ConfirmCommoditiesPurchase", "CancelAuction" }) do
        local FM, env, w, r = Session(nil)
        FM.PickMark, FM.PickBought = nil, nil -- (no plan is shown, and what they need of trade/picks/ is not loaded)
        local ah = env.C_AuctionHouse
        local args
        if call == "CancelAuction" then
            args = { w.MyAuction(PANTS, 50000).id }
            w.cancelCosts[args[1]] = 5000 -- (somebody has bid on it)
        else -- another window's purchase, whose price came before the post
            args = { LINEN, 50 }
            w.List(LINEN, { { 100, 50 } })
            ah.StartCommoditiesPurchase(LINEN, 50)
            w.Settle()
        end
        Sell(w, CLOTH, 2, 20)
        local id = Created(w)
        local money = w.money
        ah[call](unpack(args))
        w.Until(function() return w.money < money end, 2.5) -- the purchase's gold (or the deposit's: nobody can tell)
        H.eq(money - w.money, 5000, call .. ": (its gold left within the 3 s)")
        w.Run(3)
        local f = Fields(r.posts[1])
        H.same({ f[8], f[9], f[10] }, { B(id), "", B(400) }, call .. ": no paid, calc kept")
        H.eq(FM.PostDepositKnown(r, 1), 400, "the calculator's answer is the deposit then")
    end
end)

-- A post whose auction the server makes without a word of it: only the gold that left shows
local function SellUnheard(w, item, duration, qty)
    w.nextUnheard.post = true
    Sell(w, item, duration, qty)
    w.Run(0.1)
    w.Fire("PLAYER_MONEY") -- (the client tells of the gold all the same: the test AH keeps every word back)
end

H.test("post deposit: a post whose auction ID never came has an empty one before the deposit", function()
    local _, _, w, r = Session(nil)
    w.o.depositTaken = function() return 1200 end
    SellUnheard(w, CLOTH, 3, 20)
    w.Run(3)
    H.eq(#Fields(r.posts[1]), 7, "3 quiet seconds: the auction ID may still come, nothing is written")
    w.Run(20)
    H.eq(#Fields(r.posts[1]), 7, "nor within the 30 s")
    w.Fire("AUCTION_HOUSE_CLOSED")
    local f = Fields(r.posts[1])
    H.same({ #f, f[8], f[9], f[10] }, { 10, "", B(1200), B(400) }, "once no ID can come the fields keep their places")
    -- an auction ID that comes now is not put behind them (by hand: the test AH never tells later)
    w.Fire("AUCTION_HOUSE_AUCTION_CREATED", 55)
    H.eq(#Fields(r.posts[1]), 10, "the line is settled")
    -- the wait for the ID over (30 s) settles it too
    local _, _, w2, r2 = Session(nil)
    w2.o.depositTaken = function() return 1200 end
    SellUnheard(w2, CLOTH, 3, 20)
    w2.Run(31)
    H.same({ #Fields(r2.posts[1]), Fields(r2.posts[1])[8], Fields(r2.posts[1])[9] }, { 10, "", B(1200) }, "after 30 s without an ID")
end)

-- FRV-1201: PLAYER_MONEY before AUCTION_HOUSE_AUCTION_CREATED, as the test AH tells them; the order in the game has no source
H.test("post deposit: a cancel or a purchase asked for before the post is answered leaves it the ID and the calculator's answer", function()
    for _, call in ipairs({ "CancelAuction", "ConfirmCommoditiesPurchase" }) do
        for _, heard in ipairs({ true, false }) do
            local FM, env, w, r = Session(nil)
            FM.PickMark, FM.PickBought = nil, nil -- (as above)
            local ah = env.C_AuctionHouse
            local args
            if call == "CancelAuction" then
                args = { w.MyAuction(PANTS, 50000).id }
                w.cancelCosts[args[1]] = 5000
            else
                args = { LINEN, 50 }
                w.List(LINEN, { { 100, 50 } })
                ah.StartCommoditiesPurchase(LINEN, 50)
                w.Settle()
            end
            local what = call .. (heard and ": " or ", no word of the auction: ")
            local money = w.money
            w.nextUnheard.post = not heard or nil
            Sell(w, CLOTH, 2, 20)
            ah[call](unpack(args))
            H.eq(#w.server.posted, 0, what .. "(asked for before the post is answered)")
            w.Run(40)
            H.eq(money - w.money, 5400, what .. "(the deposit and the other gold left)")
            local f = Fields(r.posts[1])
            H.same({ #f, f[8], f[9], f[10] }, { 10, heard and B(w.server.posted[1].id) or "", "", B(400) }, what .. "the ID, no paid, calc")
            H.eq(FM.PostDepositKnown(r, 1), 400, what .. "the calculator's answer is the deposit")
        end
    end
end)

-- FRV-916: the log drops its oldest lines once it is more than 100 over its limit, and every line moves
H.test("post deposit: the post that makes the full log drop its oldest lines gets its auction ID and its deposit", function()
    for _, case in ipairs({ { lines = 90, kept = 91 }, { lines = 105, kept = 5 } }) do
        local FM, _, w, r = Session(nil)
        FM.LIMITS.postsMax = 5
        for i = 1, case.lines do
            r.posts[i] = table.concat({ FM.Stamp(NOW - 60), "Ada", tostring(CLOTH), B(1), B(450), "2", "c", B(i), B(20), B(20) }, ",")
        end
        Sell(w, CLOTH, 2, 20)
        H.eq(#r.posts, case.kept, case.lines .. " lines: the log after the post")
        local id = Created(w)
        w.Run(3)
        local f = Fields(r.posts[#r.posts])
        H.same({ f[4], f[8], f[9], f[10] }, { B(20), B(id), B(400), B(400) }, case.lines .. " lines: the ID and the deposit")
    end
end)

H.test("post deposit: a post still waiting for its auction ID when the next one makes the log drop lines gets its own", function()
    local FM, _, w, r = Session(nil)
    FM.LIMITS.postsMax = 5
    for i = 1, 104 do
        r.posts[i] = table.concat({ FM.Stamp(NOW - 60), "Ada", tostring(CLOTH), B(1), B(450), "2", "c", B(i), B(20), B(20) }, ",")
    end
    Sell(w, CLOTH, 2, 6)
    H.eq(#r.posts, 105, "(the first fits)")
    Sell(w, CLOTH, 2, 6) -- the same line in the same minute
    H.eq(#r.posts, 5, "(the second makes the log drop its oldest lines)")
    local first = Created(w)
    H.same({ Fields(r.posts[4])[8], Fields(r.posts[5])[8] }, { B(first) }, "the first one's ID in the first one's line")
    local second = Created(w)
    w.Run(3)
    H.same({ Fields(r.posts[4])[8], Fields(r.posts[5])[8], Fields(r.posts[5])[10] }, { B(first), B(second), B(120) }, "and the second's in its own")
    H.eq(Fields(r.posts[3])[8], B(104), "the line before them is as it was")
end)

-- Review round 1 of PR 94: the AH answers a post late (a slow AH, a post it asks to confirm). The auction ID and the
-- gold come after the 3 quiet seconds: both still reach the line
H.test("post deposit: an answer later than 3 seconds still brings the auction ID and the gold that left", function()
    local _, _, w, r = Session(nil)
    w.nextLate.post = 5.5
    Sell(w, CLOTH, 2, 20)
    w.Run(5)
    H.eq(#Fields(r.posts[1]), 7, "5 s without an answer: the post still waits")
    local id = Created(w)
    w.Run(3)
    local f = Fields(r.posts[1])
    H.same({ f[8], f[9], f[10] }, { B(id), B(400), B(400) }, "the ID, then the gold that left and the calculator's answer")
    -- a post the next one overtakes before its ID came keeps waiting for the ID and gets no deposit fields
    Sell(w, CLOTH, 2, 6)
    Sell(w, CLOTH, 2, 7)
    H.eq(#Fields(r.posts[2]), 7, "overtaken: nothing written yet")
    id = Created(w)
    H.same({ #Fields(r.posts[2]), Fields(r.posts[2])[8] }, { 8, B(id) }, "its ID still takes its place")
    -- and a post without a calculator or a fall keeps taking its ID after the quiet seconds
    local _, _, w3, r3 = Session(nil)
    w3.Lacks("CalculateCommodityDeposit")
    w3.o.depositTaken = function() return 0 end
    w3.nextLate.post = 5.5
    Sell(w3, CLOTH, 2, 20)
    w3.Run(5)
    id = Created(w3)
    w3.Run(3)
    H.same({ #Fields(r3.posts[1]), Fields(r3.posts[1])[8] }, { 8, B(id) }, "nothing known of its deposit: the ID alone")
end)

H.test("post deposit: without a calculator and without a fall the line stays as it was", function()
    local FM, _, w, r = Session(nil)
    w.Lacks("CalculateCommodityDeposit")
    w.o.depositTaken = function() return 0 end
    Sell(w, CLOTH, 2, 20)
    Created(w)
    w.Run(3)
    H.eq(#Fields(r.posts[1]), 8, "nothing known: nothing added")
    H.eq(FM.PostDepositKnown(r, 1), nil, "and the rule says the deposit")
end)

---------------------------------------------------------------- since a plan, to the second (FRV-893)

local KEY = tostring(CLOTH)

-- The next session on the saved data of the one before, five minutes later: a /reload
local function Reload(w)
    w.Fire("PLAYER_LOGOUT")
    return Session(w.env.ForeverMarketDB, w.env.clock + 300)
end

local function PostAt(w, second, qty)
    w.Run(NOW + second - w.env.clock)
    Sell(w, CLOTH, 2, qty)
end

-- The same with the AH's answer, its deposit settled 4 seconds later
local function PostSettled(w, second, qty)
    PostAt(w, second, qty)
    Created(w)
    w.Run(4)
end

H.test("posts since a plan: a Stock pick's units posted in the minute of its plan still count after a /reload", function()
    local FM, _, w = Session(nil)
    FM.PickPosted = function() end -- (no plan is shown: the pick below stands for the accepted one)
    local plan = NOW + 5
    PostAt(w, 20, 20)
    local pick = { key = KEY, kind = "stock", amount = 20, listUnits = 20, planAt = plan, goalFrom = plan, frozen = true,
        frozenAt = plan + 15, accepted = plan + 15, char = "Ada" }
    for session = 1, 3 do
        local what = "session " .. session .. ": "
        H.eq(FM.PostedSince(KEY, plan, "Ada"), 20, what .. "the units listed since the plan")
        H.same({ FM.PickGoal(pick) }, { 20, 20 }, what .. "20 of 20")
        H.eq(FM.PickDone(pick), true, what .. "completed")
        H.eq(FM.PostedSince(KEY, plan, "Bob"), 0, what .. "another character's pick has none of them")
        H.eq(FM.PostsSince(plan), 1, what .. "one post for Refresh's tooltip")
        FM, _, w = Reload(w)
        FM.PickPosted = function() end
    end
end)

H.test("posts since a plan: a post before the plan in the same minute never counts, one in its second does", function()
    local FM, _, w = Session(nil)
    PostSettled(w, 5, 20)
    PostSettled(w, 30, 7)
    PostSettled(w, 70, 3)
    for session = 1, 2 do
        local function Since(second) return FM.PostedSince(KEY, NOW + second, "Ada") end
        local what = "session " .. session
        H.same({ Since(0), Since(5), Since(6), Since(30), Since(31), Since(60), Since(71) }, { 30, 30, 10, 10, 3, 3, 0 }, what .. ": units")
        -- (what a pick's links read as posted between two plans, trade/PickLinks.lua)
        H.eq(Since(3) - Since(20), 20, what .. ": between two plans of one minute")
        H.same({ FM.PostsSince(NOW), FM.PostsSince(NOW + 6), FM.PostsSince(NOW + 71) }, { 3, 2, 0 }, what .. ": posts")
        if session == 1 then FM, _, w = Reload(w) end
    end
end)

H.test("posts since a plan: a /reload within the minute, the posts of both sessions count", function()
    local _, env, w = Session(nil)
    PostAt(w, 10, 20)
    w.Fire("PLAYER_LOGOUT")
    local FM2, _, w2 = Session(env.ForeverMarketDB, NOW + 30)
    PostAt(w2, 40, 20) -- the same line but for its second
    H.eq(FM2.PostedSince(KEY, NOW + 5), 40, "both")
    H.eq(FM2.PostedSince(KEY, NOW + 20), 20, "the later one")
    local FM3 = Reload(w2)
    H.same({ FM3.PostedSince(KEY, NOW + 5), FM3.PostedSince(KEY, NOW + 20) }, { 40, 20 }, "after the next /reload too")
end)

H.test("posts since a plan: the logout writes the second behind whatever the line has, one per post", function()
    local FM, _, w, r = Session(nil)
    PostAt(w, 7, 20)
    Created(w)
    w.Run(4)
    w.Lacks("CalculateCommodityDeposit")
    w.o.depositTaken = function() return 0 end
    w.nextUnheard.post = true
    PostAt(w, 12, 6) -- its auction ID never comes and nothing is known of its deposit
    PostAt(w, 14, 6) -- the same line two seconds later
    Created(w) -- (goes to the older of the two)
    H.same({ #Fields(r.posts[1]), #Fields(r.posts[2]), #Fields(r.posts[3]) }, { 10, 8, 7 }, "in the session: no second yet")
    local before = { r.posts[1], r.posts[2], r.posts[3] }
    w.Fire("PLAYER_LOGOUT")
    H.eq(r.posts[1], before[1] .. "," .. B(7), "behind the auction ID and the deposit")
    H.eq(r.posts[2], before[2] .. ",,," .. B(12), "behind the auction ID: both deposit fields empty")
    H.eq(r.posts[3], before[3] .. ",,,," .. B(14), "no auction ID either")
    H.eq(FM.PostDepositKnown(r, 1), 400, "the deposit reads as before")
    w.Fire("PLAYER_LOGOUT")
    H.eq(#Fields(r.posts[1]), 11, "written once")
end)

H.test("posts since a plan: a log capped since the post, and lines from before the second was kept", function()
    local FM, _, w, r = Session(nil)
    FM.LIMITS.postsMax = 5
    for i = 1, 104 do -- (their deposits known, FRV-226)
        r.posts[i] = table.concat({ FM.Stamp(NOW - 60), "Ada", KEY, B(1), B(450), "2", "c", "", B(400), B(400) }, ",")
    end
    PostSettled(w, 10, 20)
    PostSettled(w, 20, 30) -- the log drops its oldest lines
    H.eq(#r.posts, 5, "capped")
    local FM2 = Reload(w)
    H.eq(FM2.PostedSince(KEY, NOW + 5), 50, "both found in their new places")
    H.eq(FM2.PostedSince(KEY, NOW + 15), 30, "each with its own second")
    H.eq(FM2.PostedSince(KEY, NOW - 60), 50, "a line without its second does not count in the minute asked for")
    H.eq(FM2.PostedSince(KEY, NOW - 61), 53, "from the minute before it does")
end)

---------------------------------------------------------------- posts without the fields: the sale mails

local function Post(FM, r, ago, key, qty, duration, kind, extra)
    r.posts[#r.posts + 1] = table.concat({ FM.Stamp(NOW - ago), "Ada", tostring(key), B(qty), B(450), tostring(duration), kind }, ",")
        .. (extra or "")
    return #r.posts
end

-- A sale's mail of qty units that gives `deposit` back, sent `ago` seconds ago
local function SaleMail(FM, r, ago, name, qty, deposit)
    r.invoices[#r.invoices + 1] = table.concat({ FM.Stamp(NOW - ago), "Ada", "seller", name, "Buyer", B(qty), B(qty * 450),
        B(qty * 450), B(deposit), B(20), FM.Stamp(NOW - ago + 60) }, ",")
end

H.test("post deposit: a post without the fields takes its deposit from its own sale mails", function()
    local FM, _, _, r = Session(nil)
    -- White Spider Meat's case, a post from before 2026-11-18: 3 units, one sold and gave 33c back; the other two expired
    local part = Post(FM, r, 45 * 3600, CLOTH, 3, 2, "c")
    SaleMail(FM, r, 44 * 3600, CLOTH_NAME, 1, 33)
    -- sold out: 20 units in two mails that gave 120c and 280c back
    local sold = Post(FM, r, 20 * 3600, CLOTH, 20, 2, "c")
    SaleMail(FM, r, 18 * 3600, CLOTH_NAME, 6, 120)
    SaleMail(FM, r, 17 * 3600, CLOTH_NAME, 14, 280)
    H.eq(FM.PostDepositKnown(r, sold), 400, "what its mails gave back")
    H.eq(FM.PostDepositKnown(r, part), 99, "33c for the unit sold, 33c each for the two that were not: the 1s of the post")
end)

H.test("post deposit: a post that sold nothing takes the rate of the item's other posts of that duration", function()
    local FM, _, _, r = Session(nil)
    H.eq(NOW - 36 * 3600 < CUT and NOW - 3 * 3600 > CUT, true, "the posts below lie on both sides of 2026-11-18 06:11 CET")
    -- a post from before 2026-11-18 that sold nothing (its mails would have come by now)
    local old = Post(FM, r, 50 * 3600, CLOTH, 2, 2, "c")
    -- before the change too: a big post at 20c a unit and a small one that paid the 1s floor (33c a unit): the lowest
    -- is the rate
    Post(FM, r, 40 * 3600, CLOTH, 20, 2, "c")
    SaleMail(FM, r, 38 * 3600, CLOTH_NAME, 20, 400)
    Post(FM, r, 36 * 3600, CLOTH, 3, 2, "c")
    SaleMail(FM, r, 35 * 3600, CLOTH_NAME, 3, 99)
    local big = Post(FM, r, 3 * 3600, CLOTH, 40, 2, "c")
    local small = Post(FM, r, 2 * 3600, CLOTH, 2, 2, "c")
    local day = Post(FM, r, 3600, CLOTH, 40, 3, "c")
    H.eq(FM.PostDepositKnown(r, big), 800, "40 units at the 20c a unit of the 8h posts")
    H.eq(FM.PostDepositKnown(r, small), 40, "2 units since 2026-11-18: 2 x 20c, no 1s floor")
    H.eq(FM.PostDepositKnown(r, old), 100, "2 units before 2026-11-18: the 1s a commodity post paid at least then")
    H.eq(FM.PostDepositKnown(r, day), nil, "no mail of a 24h post: the rule")
    -- single auctions: the deposit most of their mails name
    Post(FM, r, 50 * 3600, PANTS, 4, 2, "i")
    SaleMail(FM, r, 49 * 3600, PANTS_NAME, 1, 165)
    SaleMail(FM, r, 48 * 3600, PANTS_NAME, 1, 165)
    SaleMail(FM, r, 47 * 3600, PANTS_NAME, 1, 100)
    Post(FM, r, 46 * 3600, PANTS, 1, 2, "i") -- (takes no mail: the fourth unit of the post before expired)
    local pants = Post(FM, r, 1800, PANTS, 2, 2, "i")
    H.eq(FM.PostDepositKnown(r, pants), 330, "2 auctions at the 1s 65c most mails name")
end)

H.test("post deposit: the Profit tab books a post at what is known of it, the rule only for the rest", function()
    local FM, _, _, r = Session(nil)
    FM.Deposit = function() return 7777 end -- the rule's answer, far off
    Post(FM, r, 5 * 3600, CLOTH, 20, 2, "c", "," .. B(9) .. "," .. B(380) .. "," .. B(400)) -- with both fields
    Post(FM, r, 4 * 3600, CLOTH, 20, 2, "c", "," .. B(10) .. ",," .. B(400))               -- calc only
    Post(FM, r, 3 * 3600, PANTS, 1, 2, "i")                                               -- nothing known
    local intake = FM.PerfIntake(r, "Ada", 0)
    local cloth, pants = intake.posts.Ada[tostring(CLOTH)], intake.posts.Ada[tostring(PANTS)]
    H.same({ cloth[1].deposit, cloth[2].deposit, pants[1].deposit }, { 380, 400, 7777 }, "paid, calc, the rule")
    -- the AH's money counts the same deposits
    local series = FM.PerfSeries("day", NOW, "Ada")
    H.eq(series.flows[#series.flows][3], -(380 + 400 + 7777), "the AH's money: the three deposits out")
end)

H.test("post deposit: a commodity post nothing is known of pays the rule of its own time: 1s before 2026-11-18", function()
    local FM, _, _, r = Session(nil)
    r.facts = r.facts or {}
    r.facts[tostring(CLOTH)] = "250:20" -- a vendor pays 2s 50c: one unit's 8h share is 50c
    Post(FM, r, NOW - LAST_FLOOR, CLOTH, 1, 2, "c") -- 2026-11-17 22:29 CET
    Post(FM, r, NOW - CUT, CLOTH, 1, 2, "c")        -- 2026-11-18 06:11 CET
    local cloth = FM.PerfIntake(r, "Ada", 0).posts.Ada[tostring(CLOTH)]
    H.same({ cloth[1].deposit, cloth[2].deposit }, { 100, 50 }, "the Profit tab: 1s before the change, 50c after it")
    local key = tostring(CLOTH)
    H.same({ FM.PostDeposit(key, 1, 2, "c", nil, LAST_FLOOR), FM.PostDeposit(key, 1, 2, "c", nil, CUT),
        FM.PostDeposit(key, 1, 2, "c") }, { 100, 50, 50 }, "FM.PostDeposit by the post's time; without one a post now")
    H.same({ FM.PostDeposit(key, 1, 1, "c", nil, LAST_FLOOR), FM.PostDeposit(key, 1, 1, "c") }, { 100, 12 },
        "a 2h post by the same rule: 1s before the change, 5% of the vendor price after it (FRV-827)")
    H.eq(FM.PostDeposit(key, 1, nil, "c"), 12, "a post without a known length counts as 2h")
end)

-- ForeverFreeMarket: a post's deposit as it was really paid (FRV-226). scan/Ledger.lua (the post line's two deposit
-- fields), trade/Cost.lua (FM.PostDepositKnown), scan/Worth.lua (FM.PostDeposit) and trade/Performance.lua.
-- Rules:
--   * a post line is "t,char,key,qty,unit,duration,kind[,auctionID[,paid,calc[,second]]]": paid = the gold that left you after
--     the post, calc = what the client's calculator said at the post (a commodity at least 1c, also under 1s: the AH
--     no longer takes the 1s floor since 2026-11-18, FRV-242). A line only grows at its end; a post whose auction ID
--     never came has an empty one
--   * the gold that leaves from a post on belongs to it, until the next post, 3 quiet seconds, the AH closing or a
--     logout; each auction made and each fall of your gold starts the 3 seconds again (a post of several auctions)
--   * a purchase or a cancel asked for in that time ends it without paid: its gold cannot be told from the deposit's
--   * a post's deposit is paid, else calc; a post without them takes it from your sale mails: its sold units at what
--     their mails gave back, its other units at the same per unit; a post that sold nothing at the rate of the item's
--     other posts of the same duration (a commodity: the lowest per unit, at least 1s for a post made before
--     2026-11-18 06:11 CET and 1c since; single auctions: the deposit most mails name); else the rule (FM.Deposit) as
--     of the post's own time
--   * every reader of the line copes with the two fields (they come after the auction ID)
--   * second = the seconds into the stamp's minute, written at the logout behind the other fields: a plan's picks count the
--     posts made after it, to the second, in the session of the post and after a /reload alike (FRV-893)
local H = require("harness")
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

-- A session of "Ada" at the AH. state.gold = her gold, state.calc = what the calculator answers per post
local function Session(saved, clock)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local state = { gold = 1000000, calc = { commodity = 400, item = 165 } }
    env.clock = clock or NOW
    env.ForeverMarketDB = saved
    env.UnitName = function() return "Ada" end
    env.UnitNameUnmodified = function() return "Ada" end
    env.UnitGUID = function() return "G-A" end
    env.GetMoney = function() return state.gold end
    env.C_Item = {
        GetItemLink = function(loc) return loc and ("|cffffffff|Hitem:" .. loc.id .. "::::::::60:::::|h[" .. loc.name .. "]|h|r") or nil end,
        GetItemInfo = function() return nil end,
        GetItemMaxStackSizeByID = function(id) return id == CLOTH and 20 or 1 end,
    }
    local ah = env.C_AuctionHouse or {}
    env.C_AuctionHouse = ah
    ah.PostCommodity = function() end
    ah.PostItem = function() end
    ah.ConfirmCommoditiesPurchase = function() end
    ah.CancelAuction = function() end
    ah.CalculateCommodityDeposit = function() return state.calc.commodity end
    ah.CalculateItemDeposit = function() return state.calc.item end
    FM.InitializeSavedData()
    FM.HookAHTraffic()
    env.C_Timer.NewTicker = function() end -- the readings' ticker
    env.FireEvent("PLAYER_LOGIN") -- hooks the posting calls
    env.FlushTimers()
    FM.ahOpen = true
    local r = FM.R()
    r.names[tostring(CLOTH)], r.names[tostring(PANTS)] = CLOTH_NAME, PANTS_NAME
    -- gold leaves: PLAYER_MONEY follows
    function state.Pay(copper)
        state.gold = state.gold - copper
        env.FireEvent("PLAYER_MONEY")
    end
    -- seconds pass and the timers due run
    function state.Wait(seconds)
        env.clock = env.clock + seconds
        env.FlushTimers()
    end
    return FM, env, state, r
end

local CLOTH_LOC = { id = CLOTH, name = CLOTH_NAME }
local PANTS_LOC = { id = PANTS, name = PANTS_NAME }

local function Fields(line)
    local f = {}
    for field in (line .. ","):gmatch("([^,]*),") do f[#f + 1] = field end
    return f
end

H.test("post deposit: a commodity post keeps the gold that left and the calculator's answer after its auction ID", function()
    local FM, env, state, r = Session(nil)
    local told = {} -- a Stock pick hears of a post (FRV-626)
    FM.PickPosted = function(key) told[#told + 1] = key end
    local since = env.clock
    env.C_AuctionHouse.PostCommodity(CLOTH_LOC, 2, 20, 450)
    H.eq(#Fields(r.posts[1]), 7, "at the click: the line as before")
    H.same(told, { tostring(CLOTH) }, "told at the click")
    H.same({ FM.PostedSince(tostring(CLOTH), since), FM.PostedSince(tostring(CLOTH), since + 1), FM.PostedSince("1", since) }, { 20, 0, 0 },
        "its progress in the same minute: the units posted from that second on")
    H.same({ FM.PostedSince(tostring(CLOTH), since - 120), FM.PostedSince(tostring(CLOTH), since - 120, "Other") }, { 20, 0 },
        "and later, from the log, of this character")
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 12345)
    state.Pay(400)
    H.eq(#Fields(r.posts[1]), 8, "the auction ID is in the line, the deposit not yet")
    state.Wait(3)
    local f = Fields(r.posts[1])
    H.same({ f[2], f[3], f[4], f[5], f[6], f[7], f[8], f[9], f[10] },
        { "Ada", tostring(CLOTH), B(20), B(450), "2", "c", B(12345), B(400), B(400) }, "paid and calc at the line's end")
    H.eq(FM.PostDepositKnown(r, 1), 400, "the post's deposit is what left")
    -- gold that leaves later is no longer this post's
    state.Pay(999)
    state.Wait(3)
    H.eq(Fields(r.posts[1])[9], B(400), "a later fall changes nothing")
end)

H.test("post deposit: the calculator's answer for a commodity stands under 1s too, at least 1c; paid stands when it differs", function()
    local FM, env, state, r = Session(nil)
    state.calc.commodity = 50
    env.C_AuctionHouse.PostCommodity(CLOTH_LOC, 2, 1, 450)
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 7)
    state.Pay(50)
    state.Wait(3)
    local f = Fields(r.posts[1])
    H.same({ f[9], f[10] }, { B(50), B(50) }, "one Mageweave Cloth: the calculator's 50c, no 1s floor (FRV-242)")
    H.eq(FM.PostDepositKnown(r, 1), 50, "and its deposit is 50c")
    -- an answer of 0 (a vendor price of 0): the 1c a post pays at least
    state.calc.commodity = 0
    env.C_AuctionHouse.PostCommodity(CLOTH_LOC, 2, 1, 450)
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 8)
    state.Pay(1)
    state.Wait(3)
    H.same({ Fields(r.posts[2])[9], Fields(r.posts[2])[10] }, { B(1), B(1) }, "0 counts as 1c")
    -- the next post: the calculator says 400, 380 leave
    state.calc.commodity = 400
    env.C_AuctionHouse.PostCommodity(CLOTH_LOC, 2, 20, 450)
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 9)
    state.Pay(380)
    state.Wait(3)
    H.same({ Fields(r.posts[3])[9], Fields(r.posts[3])[10] }, { B(380), B(400) }, "both are kept")
    H.eq(FM.PostDepositKnown(r, 3), 380, "the gold that left stands")
end)

H.test("post deposit: a post of several single auctions takes every fall, each new auction keeps it open", function()
    local FM, env, state, r = Session(nil)
    state.calc.item = 495
    env.C_AuctionHouse.PostItem(PANTS_LOC, 2, 3, nil, 50000)
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 101)
    state.Pay(165)
    state.Wait(2)
    env.FireEvent("AUCTION_MULTISELL_UPDATE", 2, 3)
    state.Pay(165)
    state.Wait(2)
    H.eq(#Fields(r.posts[1]), 8, "4 s after the post, 2 s after its last auction: still open")
    env.FireEvent("AUCTION_MULTISELL_UPDATE", 3, 3)
    state.Pay(165)
    state.Wait(3)
    local f = Fields(r.posts[1])
    H.same({ f[7], f[8], f[9], f[10] }, { "i", B(101), B(495), B(495) }, "three falls of 1s 65c: 4s 95c")
end)

-- Review round 4 of PR 94: a post of several auctions that one of the time limits cut off was settled with the gold
-- that had left so far, and that partial sum stood before the calculator's answer for the whole post
H.test("post deposit: a post of several auctions that is not seen to make all of them keeps no partial sum", function()
    -- its steps are further apart than the quiet seconds: it stays open and takes every fall
    local FM, env, state, r = Session(nil)
    state.calc.item = 495
    env.C_AuctionHouse.PostItem(PANTS_LOC, 2, 3, nil, 50000)
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 101)
    env.FireEvent("AUCTION_MULTISELL_UPDATE", 1, 3)
    state.Pay(165)
    state.Wait(5)
    H.eq(#Fields(r.posts[1]), 8, "1 of 3 made, 5 quiet seconds: still open")
    env.FireEvent("AUCTION_MULTISELL_UPDATE", 2, 3)
    state.Pay(165)
    state.Wait(5)
    env.FireEvent("AUCTION_MULTISELL_UPDATE", 3, 3)
    state.Pay(165)
    state.Wait(3)
    H.same({ Fields(r.posts[1])[9], Fields(r.posts[1])[10] }, { B(495), B(495) }, "all three made: the whole deposit")
    -- one whose second step comes after half a minute (review round 5 of PR 94): the wait for an auction ID, which it
    -- has, settles nothing, and all three falls count
    local FM5, env5, state5, r5 = Session(nil)
    state5.calc.item = 495
    env5.C_AuctionHouse.PostItem(PANTS_LOC, 2, 3, nil, 50000)
    env5.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 501)
    env5.FireEvent("AUCTION_MULTISELL_UPDATE", 1, 3)
    state5.Pay(165)
    state5.Wait(31)
    H.eq(#Fields(r5.posts[1]), 8, "31 s into a post that still makes its auctions: open")
    env5.FireEvent("AUCTION_MULTISELL_UPDATE", 2, 3)
    state5.Pay(165)
    env5.FireEvent("AUCTION_MULTISELL_UPDATE", 3, 3)
    state5.Pay(165)
    state5.Wait(3)
    H.same({ Fields(r5.posts[1])[9], Fields(r5.posts[1])[10] }, { B(495), B(495) }, "seen whole within a minute: the whole deposit")
    -- one that still runs after a minute: the falls so far are a part, the calculator's answer stands alone
    local FM2, env2, state2, r2 = Session(nil)
    state2.calc.item = 495
    env2.C_AuctionHouse.PostItem(PANTS_LOC, 2, 3, nil, 50000)
    env2.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 201)
    env2.FireEvent("AUCTION_MULTISELL_UPDATE", 1, 3)
    state2.Pay(165)
    state2.Wait(61)
    state2.Pay(165)
    local f = Fields(r2.posts[1])
    H.same({ f[8], f[9], f[10] }, { B(201), "", B(495) }, "a fall 61 s into the post: no paid, calc kept")
    H.eq(FM2.PostDepositKnown(r2, 1), 495, "the calculator's answer is the deposit")
    -- one the AH closes on after 1 of 3: no partial sum either
    local FM3, env3, state3, r3 = Session(nil)
    state3.calc.item = 495
    env3.C_AuctionHouse.PostItem(PANTS_LOC, 2, 3, nil, 50000)
    env3.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 301)
    env3.FireEvent("AUCTION_MULTISELL_UPDATE", 1, 3)
    state3.Pay(165)
    env3.FireEvent("AUCTION_HOUSE_CLOSED")
    H.same({ Fields(r3.posts[1])[9], Fields(r3.posts[1])[10] }, { "", B(495) }, "cut off by the AH closing: calc alone")
    -- one that fails after 2 of 3: no more auctions come, what left is all that left
    local FM4, env4, state4, r4 = Session(nil)
    state4.calc.item = 495
    env4.C_AuctionHouse.PostItem(PANTS_LOC, 2, 3, nil, 50000)
    env4.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 401)
    env4.FireEvent("AUCTION_MULTISELL_UPDATE", 1, 3)
    state4.Pay(165)
    env4.FireEvent("AUCTION_MULTISELL_UPDATE", 2, 3)
    state4.Pay(165)
    env4.FireEvent("AUCTION_MULTISELL_FAILURE")
    state4.Wait(3)
    H.same({ Fields(r4.posts[1])[9], Fields(r4.posts[1])[10] }, { B(330), B(495) }, "failed after two: the gold of the two")
end)

H.test("post deposit: the 0 that your gold reads at a logout is no fall", function()
    local FM, env, state, r = Session(nil)
    env.C_AuctionHouse.PostCommodity(CLOTH_LOC, 2, 20, 450)
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
    state.Pay(400)
    -- a /reload right after the post: GetMoney answers 0 while a PLAYER_MONEY still comes
    state.gold = 0
    env.FireEvent("PLAYER_MONEY")
    env.FireEvent("PLAYER_LOGOUT")
    H.same({ Fields(r.posts[1])[9], Fields(r.posts[1])[10] }, { B(400), B(400) }, "the purse is not added to the deposit")
end)

H.test("post deposit: the next post settles the one before, the gold from then on is the new one's", function()
    local FM, env, state, r = Session(nil)
    env.C_AuctionHouse.PostCommodity(CLOTH_LOC, 2, 20, 450)
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
    state.Pay(400)
    state.calc.commodity = 120
    env.C_AuctionHouse.PostCommodity(CLOTH_LOC, 2, 6, 450)
    H.same({ Fields(r.posts[1])[9], Fields(r.posts[1])[10] }, { B(400), B(400) }, "the first is settled at the second's click")
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 2)
    state.Pay(120)
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    H.same({ Fields(r.posts[2])[8], Fields(r.posts[2])[9] }, { B(2), B(120) }, "the second when the AH closes")
end)

H.test("post deposit: a purchase or a cancel in between leaves no paid, the calculator's answer stays", function()
    for _, call in ipairs({ "ConfirmCommoditiesPurchase", "CancelAuction" }) do
        local FM, env, state, r = Session(nil)
        env.C_AuctionHouse.PostCommodity(CLOTH_LOC, 2, 20, 450)
        env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
        env.C_AuctionHouse[call]()
        state.Pay(5000) -- the purchase's gold (or the deposit's: nobody can tell)
        state.Wait(3)
        local f = Fields(r.posts[1])
        H.same({ f[8], f[9], f[10] }, { B(1), "", B(400) }, call .. ": no paid, calc kept")
        H.eq(FM.PostDepositKnown(r, 1), 400, "the calculator's answer is the deposit then")
    end
end)

H.test("post deposit: a post whose auction ID never came has an empty one before the deposit", function()
    local FM, env, state, r = Session(nil)
    env.C_AuctionHouse.PostCommodity(CLOTH_LOC, 3, 20, 450)
    state.Pay(1200)
    state.Wait(3)
    H.eq(#Fields(r.posts[1]), 7, "3 quiet seconds: the auction ID may still come, nothing is written")
    state.Wait(28)
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    local f = Fields(r.posts[1])
    H.same({ #f, f[8], f[9], f[10] }, { 10, "", B(1200), B(400) }, "once no ID can come the fields keep their places")
    -- an auction ID that comes now is not put behind them
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 55)
    H.eq(#Fields(r.posts[1]), 10, "the line is settled")
    -- the wait for the ID over (30 s) settles it too
    local FM2, env2, state2, r2 = Session(nil)
    env2.C_AuctionHouse.PostCommodity(CLOTH_LOC, 3, 20, 450)
    state2.Pay(1200)
    state2.Wait(31)
    H.same({ #Fields(r2.posts[1]), Fields(r2.posts[1])[8], Fields(r2.posts[1])[9] }, { 10, "", B(1200) }, "after 30 s without an ID")
end)

-- Review round 1 of PR 94: the AH answers a post late (a slow AH, a post it asks to confirm). The auction ID and the
-- gold come after the 3 quiet seconds: both still reach the line
H.test("post deposit: an answer later than 3 seconds still brings the auction ID and the gold that left", function()
    local FM, env, state, r = Session(nil)
    env.C_AuctionHouse.PostCommodity(CLOTH_LOC, 2, 20, 450)
    state.Wait(5)
    H.eq(#Fields(r.posts[1]), 7, "5 s without an answer: the post still waits")
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 4711)
    state.Pay(400)
    state.Wait(3)
    local f = Fields(r.posts[1])
    H.same({ f[8], f[9], f[10] }, { B(4711), B(400), B(400) }, "the ID, then the gold that left and the calculator's answer")
    -- a post the next one overtakes before its ID came keeps waiting for the ID and gets no deposit fields
    env.C_AuctionHouse.PostCommodity(CLOTH_LOC, 2, 6, 450)
    env.C_AuctionHouse.PostCommodity(CLOTH_LOC, 2, 7, 450)
    H.eq(#Fields(r.posts[2]), 7, "overtaken: nothing written yet")
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 4712)
    H.same({ #Fields(r.posts[2]), Fields(r.posts[2])[8] }, { 8, B(4712) }, "its ID still takes its place")
    -- and a post without a calculator or a fall keeps taking its ID after the quiet seconds
    local FM3, env3, state3, r3 = Session(nil)
    env3.C_AuctionHouse.CalculateCommodityDeposit = nil
    env3.C_AuctionHouse.PostCommodity(CLOTH_LOC, 2, 20, 450)
    state3.Wait(5)
    env3.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 9)
    H.same({ #Fields(r3.posts[1]), Fields(r3.posts[1])[8] }, { 8, B(9) }, "nothing known of its deposit: the ID alone")
end)

H.test("post deposit: without a calculator and without a fall the line stays as it was", function()
    local FM, env, state, r = Session(nil)
    env.C_AuctionHouse.CalculateCommodityDeposit = nil
    env.C_AuctionHouse.PostCommodity(CLOTH_LOC, 2, 20, 450)
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
    state.Wait(3)
    H.eq(#Fields(r.posts[1]), 8, "nothing known: nothing added")
    H.eq(FM.PostDepositKnown(r, 1), nil, "and the rule says the deposit")
end)

---------------------------------------------------------------- since a plan, to the second (FRV-893)

local KEY = tostring(CLOTH)

-- The next session on the saved data of the one before, five minutes later: a /reload
local function Reload(env)
    env.FireEvent("PLAYER_LOGOUT")
    return Session(env.ForeverMarketDB, env.clock + 300)
end

local function PostAt(env, second, qty)
    env.clock = NOW + second
    env.C_AuctionHouse.PostCommodity(CLOTH_LOC, 2, qty, 450)
end

-- The same with the AH's answer, its deposit settled 4 seconds later
local lastID = 50000
local function PostSettled(env, second, qty)
    PostAt(env, second, qty)
    lastID = lastID + 1
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", lastID)
    env.clock = env.clock + 4
    env.FlushTimers()
end

H.test("posts since a plan: a Stock pick's units posted in the minute of its plan still count after a /reload", function()
    local FM, env = Session(nil)
    FM.PickPosted = function() end -- (no plan is shown: the pick below stands for the accepted one)
    local plan = NOW + 5
    PostAt(env, 20, 20)
    local pick = { key = KEY, kind = "stock", amount = 20, listUnits = 20, planAt = plan, goalFrom = plan, frozen = true,
        frozenAt = plan + 15, accepted = plan + 15, char = "Ada" }
    for session = 1, 3 do
        local what = "session " .. session .. ": "
        H.eq(FM.PostedSince(KEY, plan, "Ada"), 20, what .. "the units listed since the plan")
        H.same({ FM.PickGoal(pick) }, { 20, 20 }, what .. "20 of 20")
        H.eq(FM.PickDone(pick), true, what .. "completed")
        H.eq(FM.PostedSince(KEY, plan, "Bob"), 0, what .. "another character's pick has none of them")
        H.eq(FM.PostsSince(plan), 1, what .. "one post for Refresh's tooltip")
        FM, env = Reload(env)
        FM.PickPosted = function() end
    end
end)

H.test("posts since a plan: a post before the plan in the same minute never counts, one in its second does", function()
    local FM, env = Session(nil)
    PostSettled(env, 5, 20)
    PostSettled(env, 30, 7)
    PostSettled(env, 70, 3)
    for session = 1, 2 do
        local function Since(second) return FM.PostedSince(KEY, NOW + second, "Ada") end
        local what = "session " .. session
        H.same({ Since(0), Since(5), Since(6), Since(30), Since(31), Since(60), Since(71) }, { 30, 30, 10, 10, 3, 3, 0 }, what .. ": units")
        -- (what a pick's links read as posted between two plans, trade/PickLinks.lua)
        H.eq(Since(3) - Since(20), 20, what .. ": between two plans of one minute")
        H.same({ FM.PostsSince(NOW), FM.PostsSince(NOW + 6), FM.PostsSince(NOW + 71) }, { 3, 2, 0 }, what .. ": posts")
        if session == 1 then FM, env = Reload(env) end
    end
end)

H.test("posts since a plan: a /reload within the minute, the posts of both sessions count", function()
    local FM, env = Session(nil)
    PostAt(env, 10, 20)
    env.FireEvent("PLAYER_LOGOUT")
    local FM2, env2 = Session(env.ForeverMarketDB, NOW + 30)
    PostAt(env2, 40, 20) -- the same line but for its second
    H.eq(FM2.PostedSince(KEY, NOW + 5), 40, "both")
    H.eq(FM2.PostedSince(KEY, NOW + 20), 20, "the later one")
    local FM3 = Reload(env2)
    H.same({ FM3.PostedSince(KEY, NOW + 5), FM3.PostedSince(KEY, NOW + 20) }, { 40, 20 }, "after the next /reload too")
end)

H.test("posts since a plan: the logout writes the second behind whatever the line has, one per post", function()
    local FM, env, state, r = Session(nil)
    PostAt(env, 7, 20)
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 12345)
    state.Pay(400)
    env.C_AuctionHouse.CalculateCommodityDeposit = nil
    PostAt(env, 12, 6) -- its auction ID never comes and nothing is known of its deposit
    PostAt(env, 14, 6) -- the same line two seconds later
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 12346) -- (goes to the older of the two)
    H.same({ #Fields(r.posts[1]), #Fields(r.posts[2]), #Fields(r.posts[3]) }, { 10, 8, 7 }, "in the session: no second yet")
    local before = { r.posts[1], r.posts[2], r.posts[3] }
    env.FireEvent("PLAYER_LOGOUT")
    H.eq(r.posts[1], before[1] .. "," .. B(7), "behind the auction ID and the deposit")
    H.eq(r.posts[2], before[2] .. ",,," .. B(12), "behind the auction ID: both deposit fields empty")
    H.eq(r.posts[3], before[3] .. ",,,," .. B(14), "no auction ID either")
    H.eq(FM.PostDepositKnown(r, 1), 400, "the deposit reads as before")
    env.FireEvent("PLAYER_LOGOUT")
    H.eq(#Fields(r.posts[1]), 11, "written once")
end)

H.test("posts since a plan: a log capped since the post, and lines from before the second was kept", function()
    local FM, env, _, r = Session(nil)
    FM.LIMITS.postsMax = 5
    for i = 1, 104 do -- (their deposits known, FRV-226)
        r.posts[i] = table.concat({ FM.Stamp(NOW - 60), "Ada", KEY, B(1), B(450), "2", "c", "", B(400), B(400) }, ",")
    end
    PostSettled(env, 10, 20)
    PostSettled(env, 20, 30) -- the log drops its oldest lines
    H.eq(#r.posts, 5, "capped")
    local FM2 = Reload(env)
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

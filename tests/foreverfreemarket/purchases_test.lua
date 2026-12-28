-- ForeverFreeMarket trade/Cost.lua, trade/PurchaseMail.lua and scan/sniper/: every AH purchase is logged with its own price
-- (FRV-102), the log saved before 1.36.3 is mended once from your AH mail, and a purchase the AH took less for than its
-- quote gets the total its won mail names (FRV-914).
-- Rules:
--   * a sniper purchase is logged with the quote the sniper confirmed, also when it rejected a dearer quote just before
--     (it confirms inside its own handler of the quote event, before the log's handler sees that quote)
--   * FRV-373, FRV-612: a sniper purchase at a quote under the offers shown is logged with that quote's total, one at a
--     quote inside the cap of several offers too
--   * FRV-614, FRV-615: what a refused quote or a purchase leaves in the item's last answer is bought by the next wheel
--     step, with no search in between; each purchase is a line of its own (the hits' rules: sniper_test.lua)
--   * any other window's purchase (Blizzard's, Auctionator): the quote that came after its start prices its confirm of
--     the same item and units, also when the confirm comes before the quote; a quote of another purchase never does
--   * the repair: a line gets the total of its purchase's buyer mail (the same character, item, units, sent within
--     15 minutes); a mail of an item the log holds, with no line, after the first line, is added at its time; a line
--     without a mail of a sniped item above the sniper price gets that price; everything else stays; once per bucket;
--     a line without a character (before 1.15.5) takes a mail of any character, so its mail is never added again
--   * then the craft log: a craft's material basis moves by what the mended purchases change (replayed in time order
--     with the log before and after), its unrecorded units keep the price recorded for them, a craft's product passes
--     its new basis on; a material the old replay does not reproduce stays as it was
--   * a bucket the first version (1.36.3) already mended: a line without a character takes its mail's total and the copy
--     of it that version added (the mail's exact minute, character and total) goes; the craft log stays
--   * FRV-914: once the inbox was read, a line is at what its won mail, or the sum of its several mails, says when that is
--     less than the quote, and so is Bought on the Profit tab; a line whose mails add up to it stays, a line never goes
--     up, and one whose mails are not sure (two purchases near each other without theirs, a part of the mails read)
--     stays at its quote
--   * FRV-1214: two purchases of one item within minutes, both for less than their quotes: each is at the only mail near it of
--     exactly its units, as long as no other purchase could have that mail
-- The AH is the shared test AH (lib/test_ah.lua); the in-game test checks a real purchase.

local H = require("harness")
local AH = require("test_ah")
local Sn = require("ah_sniper")
local F = require("fixtures")

local B = F.Base36
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/SearchQueue.lua", "scan/sniper/", "trade/Crafts.lua", "trade/Cost.lua" }
local LEATHER, THICK = 2319, 4304
local GOLD = 1000000

-- The sniper's files at an open AH, the sniper off unless `sniping`
local function Load(sniping)
    local w = Sn.World(FILES, { money = GOLD, start = sniping == true, items = AH.Goods({ [LEATHER] = "Medium Leather", [THICK] = "Thick Leather" }) })
    w.Fire("PLAYER_LOGIN") -- the log hooks the purchase calls
    return w.FM, w.env, w
end

local function LastLine(FM)
    local buys = FM.R().buys
    return buys[#buys]
end

-- The log's line of a purchase that just ended
local function Line(env, id, qty, total) return string.format("%d,%d,%d,%d,Tester", env.clock, id, qty, total) end

-- The answer of a purchase, read before the clock goes on: its line has the second it came
local function Bought(w, line, what)
    local before = #w.bought
    local logged
    w.Until(function()
        if #w.bought > before and not logged then logged = { LastLine(w.FM), Line(w.env, unpack(line)) } end
        return logged ~= nil
    end, 10)
    H.eq(logged and logged[1], logged and logged[2] or Line(w.env, unpack(line)), what)
    w.Settle()
end

-- Another window's purchase (Blizzard's, Auctionator's): the start and its quote; early: confirmed in the same moment
local function Start(w, id, qty, early)
    local api, quotes = w.env.C_AuctionHouse, w.fired.COMMODITY_PRICE_UPDATED or 0
    api.StartCommoditiesPurchase(id, qty)
    if early then api.ConfirmCommoditiesPurchase(id, qty) end
    H.eq(w.Until(function() return (w.fired.COMMODITY_PRICE_UPDATED or 0) > quotes end, 10), true, "a quote")
end

H.test("purchases: a sniper purchase is logged with its own quote, also right after a rejected dearer one", function()
    local FM, _, w = Load(true)
    FM.SnipeSet(tostring(LEATHER), 110)
    w.Offer(LEATHER, 101, 40)
    H.eq(w.Step(), 40, "all 40 asked")
    H.eq(w.Quoted(16000), false, "the dearer quote is not confirmed") -- the units shown went before it was made
    w.Settle()
    w.Offer(LEATHER, 101, 40)
    H.eq(w.Step(), 20, "half of them asked: that quote fits none of the offers shown (FRV-614)")
    H.eq(w.Quoted(), true, "confirmed") -- inside the sniper's own handler
    Bought(w, { LEATHER, 20, 2020 }, "20 for 20s 20c, not the rejected 1g 60s")
    H.eq(#FM.R().buys, 1, "one line")
    H.eq(FM.BoughtUnit(tostring(LEATHER)), 101, "you paid 1s 01c a unit")
end)

H.test("purchases: another window's purchase is logged with the quote of its own start", function()
    local FM, _, w = Load()
    local api = w.env.C_AuctionHouse
    -- Blizzard's buy window: start, its quote, confirm, the answer
    w.Offer(THICK, 400, 20)
    Start(w, THICK, 3)
    api.ConfirmCommoditiesPurchase(THICK, 3)
    Bought(w, { THICK, 3, 1200 }, "its own quote")
    -- an AddOn whose confirm is called before the quote came: the quote after it prices it
    Start(w, THICK, 2, true)
    Bought(w, { THICK, 2, 800 }, "the quote that came after the confirm")
    -- a confirm of other units than the purchase started: no quote of its own, not logged
    w.Offer(LEATHER, 100, 5)
    Start(w, THICK, 2)
    api.ConfirmCommoditiesPurchase(LEATHER, 5)
    w.Run(1)
    w.Fire("COMMODITY_PURCHASE_SUCCEEDED") -- (the server refuses it; a success that comes all the same is no line either)
    H.eq(#FM.R().buys, 2, "no line with a price that is not its own")
end)

H.test("purchases: a sniper purchase is logged with its quote, under the offers shown or over their cheapest units (FRV-373, FRV-612)", function()
    local FM, _, w = Load(true)
    FM.SnipeSet(tostring(LEATHER), 49, 38)
    w.Offer(LEATHER, 49, 371)
    H.eq(w.Step(), 38, "38 asked")
    H.eq(w.Quoted(1482), true, "confirmed") -- under 38 x 49c
    Bought(w, { LEATHER, 38, 1482 }, "38 for 14s 82c, the quote's total")
    H.eq(#FM.R().buys, 1, "one line")
    H.eq(FM.SnipeSaved(tostring(LEATHER)).paid, 1482, "Bought now's gold too")
    -- 10 at 40c and 10 at 48c shown, 10 asked: the server gives them at 44c
    FM.SnipeSet(tostring(THICK), 49, 10)
    w.Offers(THICK, { { 40, 10 }, { 48, 10 } })
    H.eq(w.Step(), 10, "10 asked")
    H.eq(w.Quoted(440), true, "confirmed")
    Bought(w, { THICK, 10, 440 }, "10 for 4s 40c, not the 4s their cheapest cost")
    H.eq(FM.SnipeSaved(tostring(THICK)).paid, 440, "and Bought now's gold")
end)

-- One wheel step whose quote is `total`: the units asked and whether they were bought
local function Step(w, total)
    local qty = w.Step()
    if qty == 0 then return 0, false end
    local bought = w.Quoted(total)
    if bought then w.Answered(true) end
    w.Settle()
    return qty, bought
end

-- A wheel step on the list shown while a newer one is on its way: another window's search left just before the click, so
-- its answer comes before the quote
local function StepAsListed(w, rows)
    w.List(LEATHER, rows)
    w.env.C_AuctionHouse.SendSearchQuery(w.env.C_AuctionHouse.MakeItemKey(LEATHER))
    return w.Step()
end

H.test("purchases: units left in the last answer are bought by the next wheel step, no search in between (FRV-615)", function()
    local FM, _, w = Load(true)
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 100)
    w.Offers(LEATHER, { { 90, 12 } })
    H.eq(StepAsListed(w, { { 90, 12 }, { 95, 30 }, { 120, 100 } }), 12, "12 asked") -- 30 more, while it waits for its quote
    H.eq(w.Quoted(), true, "confirmed")
    H.eq(w.Answered(true), true, "bought")
    local hit = FM.SnipeItemState(key).hit
    H.same({ hit.qty, hit.rows }, { 30, { { 95, 30, 30 } } }, "the 12 bought are off, the 30 are ready")
    H.same({ Step(w) }, { 30, true }, "bought by the next wheel step")
    H.same({ Step(w) }, { 0, false }, "nothing left of that answer: no purchase before the next one")
    H.same(w.Confirmed(), { { LEATHER, 12 }, { LEATHER, 30 } }, "two purchases")
    local lines = FM.R().buys
    H.same({ #lines, LastLine(FM):match(",.*") }, { 2, string.format(",%d,30,2850,Tester", LEATHER) }, "a line each, at its own total")
    local times = FM.SnipeData().times
    H.eq(times[2]:find(",bought,p,,", 1, true) ~= nil, true, "the timing log: from the last purchase, no search")
end)

H.test("purchases: after a purchase whose rows are not known the rest is counted, not guessed (FRV-615)", function()
    local FM, _, w = Load(true)
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 100)
    w.Offers(LEATHER, { { 90, 10 } })
    H.eq(StepAsListed(w, { { 90, 10 }, { 95, 10 } }), 10, "10 asked")
    w.Until(function() return w.Ready() or #w.Calls("SendSearchQuery") > 1 and (w.fired.COMMODITY_SEARCH_RESULTS_UPDATED or 0) > 1 end, 5)
    w.List(LEATHER, { { 89, 10 }, { 95, 10 } }) -- a seller lists his again a copper cheaper: 10 units the list does not show
    H.eq(w.Quoted(), true, "confirmed")
    H.eq(w.Answered(true), true, "bought")
    H.same({ w.bought[1].paid, FM.SnipeItemState(key).hit.qty }, { 890, 10 }, "20 shown, 10 bought: 10 of them ready")
    H.same({ Step(w) }, { 10, true }, "a quote for the dearer ones is inside their cap")
    H.same({ Step(w) }, { 0, false }, "20 bought: nothing left")
end)

H.test("purchases: several buyers took the cheapest units: what is there is bought in two wheel steps (FRV-614)", function()
    local FM, _, w = Load(true)
    local key = tostring(LEATHER)
    FM.SnipeSet(key, 161)
    local rows = { { 155, 2 }, { 161, 94 }, { 162, 106 }, { 164, 11 } }
    local there = 2 * 155 + 17 * 161
    w.Offers(LEATHER, rows)
    w.List(LEATHER, { { 155, 2 }, { 161, 17 }, { 162, 106 }, { 164, 11 } })
    H.same({ Step(w) }, { 96, false }, "96 asked, 19 of them there: refused")
    H.same({ Step(w) }, { 19, true }, "the next wheel step buys the 19")
    H.eq(LastLine(FM):match(",.*"), string.format(",%d,19,%d,Tester", LEATHER, there), "logged at what they cost")
    local times = FM.SnipeData().times
    H.same({ times[1]:find(",dearer,s,", 1, true) ~= nil, times[2]:find(",bought,q,,", 1, true) ~= nil }, { true, true },
        "the timing log: refused from an answer, bought from that quote, no search")
    w.Offers(LEATHER, rows)
    H.same({ Step(w) }, { 12, true }, "the same list again: the 12 that only may be there")
    w.Offers(LEATHER, rows)
    H.same({ Step(w) }, { 0, false }, "and once more: nothing is asked")
    H.same(w.Confirmed(), { { LEATHER, 19 }, { LEATHER, 12 } }, "two purchases")
end)

-- FRV-189: a purchase by hand of an item the sniper buys for picks lets those picks follow it at once
H.test("purchases: a purchase by hand asks the sniper's picks to follow it, a sniper purchase does not (FRV-189)", function()
    local FM, _, w = Load()
    local follows = {}
    FM.SnipeFollowShown = function(key) follows[#follows + 1] = key end -- trade/calc/'s, not loaded here
    w.Offer(THICK, 400, 3)
    Start(w, THICK, 3)
    w.env.C_AuctionHouse.ConfirmCommoditiesPurchase(THICK, 3)
    w.Until(function() return #w.bought == 1 end, 10)
    H.same(follows, { tostring(THICK) }, "bought by hand: the follow is asked for that item, after its line is logged")
    H.eq(#FM.R().buys, 1, "the line")
    w.Settle()
    -- the sniper's own purchase: its own count takes it off its picks
    FM.SnipeStart()
    FM.SnipeSet(tostring(LEATHER), 110)
    w.Offer(LEATHER, 101, 40)
    H.eq(w.Buy(), 40, "bought")
    H.eq(#FM.R().buys, 2, "logged by the sniper")
    H.same(follows, { tostring(THICK) }, "no follow for it")
end)

-- A buyer mail as scan/Ledger.lua saves it: "t,char,buyer,itemName,player,qty,bid,buyout,deposit,ahCut,read"
local function Mail(FM, sent, name, qty, money)
    local minutes = math.floor((sent - FM.EPOCH) / 60)
    return table.concat({ B(minutes), "Tester", "buyer", name, "", B(qty), B(money), B(qty), "0", "0", B(minutes) }, ",")
end

H.test("purchases: the repair takes each line's total from its mail, adds the purchases never logged, caps the rest", function()
    local FM, env = Load()
    local r = FM.R()
    local t0 = FM.EPOCH + 10000 * 60 + 37
    r.names = { [tostring(LEATHER)] = "Medium Leather", [tostring(THICK)] = "Thick Leather", ["2488"] = "Sword" }
    r.snipe = { saved = { [tostring(LEATHER)] = { p = 100 } } }
    r.buys = {
        string.format("%d,%d,1,55", t0 - 86400, LEATHER),          -- before 1.15.5: no character, left alone
        string.format("%d,%d,40,16000,Tester", t0, LEATHER),        -- logged with the quote before: its mail says 4040
        string.format("%d,%d,3,1200,Tester", t0 + 300, THICK),      -- right: its mail says the same
        string.format("%d,%d,5,5000,Tester", t0 + 900, LEATHER),    -- no mail yet, above the sniper price: 5 x 1s
        string.format("%d,%d,2,150,Tester", t0 + 1000, LEATHER),    -- no mail, under it: as it is
    }
    r.invoices = {
        Mail(FM, t0 - 2 * 86400, "Medium Leather", 9, 900), -- before the log's first line: not added
        Mail(FM, t0 + 20, "Medium Leather", 40, 4040),
        Mail(FM, t0 + 300, "Thick Leather", 3, 1200),
        Mail(FM, t0 + 600, "Medium Leather", 153, 15300),   -- never logged (its quote was too old)
        Mail(FM, t0 + 700, "Sword", 1, 50000),              -- a won auction of an item the log has no line of
    }
    r.buysRepair = nil -- FM.R() above already ran it on the empty log of a new bucket
    local result = FM.RepairBuys(r)
    H.same({ result.fixed, result.added, result.capped }, { 1, 1, 1 }, "1 total from its mail, 1 added, 1 capped")
    local added = FM.EPOCH + 10010 * 60 -- the mail's minute
    H.same(r.buys, {
        string.format("%d,%d,1,55,", t0 - 86400, LEATHER),
        string.format("%d,%d,40,4040,Tester", t0, LEATHER),
        string.format("%d,%d,3,1200,Tester", t0 + 300, THICK),
        string.format("%d,%d,153,15300,Tester", added, LEATHER),
        string.format("%d,%d,5,500,Tester", t0 + 900, LEATHER),
        string.format("%d,%d,2,150,Tester", t0 + 1000, LEATHER),
    }, "the mended log in time order")
    H.eq(FM.RepairBuys(r), nil, "once per bucket")
end)

H.test("purchases: a line without a character takes the mail of any character, and its mail is not added again", function()
    local FM = Load()
    local r = FM.R()
    local t0 = FM.EPOCH + 10000 * 60 + 37
    r.names = { [tostring(LEATHER)] = "Medium Leather" }
    r.snipe = { saved = { [tostring(LEATHER)] = { p = 50 } } }
    r.buys = {
        string.format("%d,%d,1,55,Tester", t0 - 600, LEATHER),
        string.format("%d,%d,20,9999", t0, LEATHER), -- before 1.15.5: no character; its mail is Tester's
    }
    r.invoices = { Mail(FM, t0 - 600, "Medium Leather", 1, 55), Mail(FM, t0 + 10, "Medium Leather", 20, 2000) }
    r.buysRepair = nil
    local result = FM.RepairBuys(r)
    H.same({ result.fixed, result.added, result.capped }, { 1, 0, 0 }, "its total from the mail, nothing added or capped")
    H.same(r.buys, {
        string.format("%d,%d,1,55,Tester", t0 - 600, LEATHER),
        string.format("%d,%d,20,2000,", t0, LEATHER),
    }, "one line for the purchase, still without a character")
end)

H.test("purchases: the repair moves the crafts' material basis with the mended purchases, also through an intermediate", function()
    local FM = Load()
    local r = FM.R()
    local t0 = FM.EPOCH + 10000 * 60 + 37
    r.names = { [tostring(LEATHER)] = "Medium Leather" }
    r.snipe = { saved = {} }
    -- 40 bought, logged at the quote before (400 a unit); the mail says 4040 (101 a unit)
    r.buys = { string.format("%d,%d,40,16000,Tester", t0, LEATHER) }
    r.invoices = { Mail(FM, t0 + 10, "Medium Leather", 40, 4040) }
    r.crafts = {
        -- held 50: the purchase covers 40, 10 are unrecorded (the oldest, used first, 50c each when it was made):
        -- 20 used = 10 x 50 + 10 x 400 = 4500 then, 10 x 50 + 10 x 101 = 1510 now
        string.format("%d,5000,1,1,Tester,1,%d:20:4500:50", t0 + 60, LEATHER),
        -- that product as the material of a later craft: its basis follows
        string.format("%d,6000,1,1,Tester,2,5000:1:4500:1", t0 + 120),
        -- a material the old replay does not reproduce (no unrecorded units, another total): kept
        string.format("%d,7000,1,1,Tester,3,%d:5:9999:30", t0 + 180, LEATHER),
    }
    r.buysRepair = nil
    local result = FM.RepairBuys(r)
    H.eq(result.crafts, 2, "two craft lines worked out again")
    H.same(r.crafts, {
        string.format("%d,5000,1,1,Tester,1,%d:20:1510:50", t0 + 60, LEATHER),
        string.format("%d,6000,1,1,Tester,2,5000:1:1510:1", t0 + 120),
        string.format("%d,7000,1,1,Tester,3,%d:5:9999:30", t0 + 180, LEATHER),
    }, "the mended craft log")
end)

H.test("purchases: a bucket the first repair (1.36.3) mended loses the copies it added, its old lines get their mails", function()
    local FM = Load()
    local r = FM.R()
    local t0 = FM.EPOCH + 10000 * 60 + 37
    local minute = FM.EPOCH + 10000 * 60 -- the mail's minute
    r.names = { ["769"] = "Chunk of Boar Meat", [tostring(LEATHER)] = "Medium Leather" }
    r.invoices = { Mail(FM, t0 + 5, "Chunk of Boar Meat", 20, 1400), Mail(FM, t0 + 300, "Medium Leather", 5, 500) }
    r.buys = {
        string.format("%d,769,20,1500,", t0),                     -- before 1.15.5: no character, its old total
        string.format("%d,769,20,1400,Tester", minute),           -- the copy 1.36.3 added from its mail
        string.format("%d,%d,5,500,Tester", t0 + 300, LEATHER),   -- mended by 1.36.3 already
    }
    r.crafts = { string.format("%d,5000,1,1,Tester,1,769:20:9999:20", t0 + 600) }
    r.buysRepair = 1
    local result = FM.RepairBuys(r)
    H.same({ result.fixed, result.dropped, result.after }, { 1, 1, 1 }, "1 old line priced, 1 copy removed")
    H.same(r.buys, {
        string.format("%d,769,20,1400,", t0),
        string.format("%d,%d,5,500,Tester", t0 + 300, LEATHER),
    }, "one line per purchase at its mail's total")
    H.eq(r.crafts[1], string.format("%d,5000,1,1,Tester,1,769:20:9999:20", t0 + 600), "the craft log stays")
    H.eq(r.buysRepair, 3, "marked as the current version (FRV-113 looked for its other copies too)")
    H.eq(FM.RepairBuys(r), nil, "and not again")
end)

-- FRV-113: lines and mails of the maintainer's saved variables of 2026-11-22 22:49 (the character's name replaced),
-- a bucket the repair mended (buysRepair = 2, its run at 11/22 15:19). Rules:
--   * the logged purchases take their mails first, then the lines the repair added (on their mail's minute, no newer
--     than the repair): the nearest mail of the same character, item and units within 15 minutes
--   * (a) an added line without a mail left goes when another line of the same character, item, units and total lies
--     within 15 minutes (it copied a mail logged twice, whose second line FRV-106 removed)
--   * (b) a line without a mail goes when two or more added lines of the same item, each on its mail's minute within
--     2 minutes of it, add up to its units (a purchase of more than 16 stacks came as several mails)
--   * everything else stays: a purchase with its one mail, two real purchases of the same size and total with two
--     mails (one of them on a whole minute), an added line whose mail is gone with no line like it, a line without
--     any mail
local HEAVY, LIGHT, SNAPPER = 4234, 2318, 6289
local REPAIRED_AT = 1795357198

local function SavedBucket(FM)
    local r = FM.R()
    r.names = { [tostring(HEAVY)] = "Heavy Leather", [tostring(LIGHT)] = "Light Leather",
        [tostring(LEATHER)] = "Medium Leather", [tostring(SNAPPER)] = "Raw Longjaw Mud Snapper" }
    r.snipe = { saved = {} }
    r.buysRepair, r.buysRepaired = 2, { t = REPAIRED_AT, fixed = 3, dropped = 14, after = 1 }
    return r
end

H.test("purchases: the copies the repair made of mails logged twice and of a purchase's several mails go (FRV-113)", function()
    local FM, env, w = Load()
    local r = SavedBucket(FM)
    local keep = {
        "1794946456,6289,400,2992,Tester",   -- no mail at all
        "1795269414,4234,18,4122,Tester",    -- 18 Heavy Leather, the purchase's own line
        "1795275720,2318,87,6375,Tester",    -- 407 Light Leather came as two mails: the repair added a line for each
        "1795275720,2318,320,23444,Tester",
        "1795299960,4234,7,1610,Tester",     -- an added line whose mail is gone, no line like it
        "1795332274,4234,3,750,Tester",      -- a purchase with its one mail
        "1795332777,4234,5,1165,Tester",     -- two purchases of 5 Heavy Leather, two mails
        "1795332784,4234,5,1165,Tester",
        "1795333980,2319,1,55,Tester",       -- two purchases of 1 Medium Leather, two mails, one line on their minute
        "1795334036,2319,1,55,Tester",
    }
    local copyA1 = "1795269360,4234,18,4122,Tester"  -- (a): the copy of the 18's mail, which was logged twice
    local copyA2 = "1795332720,4234,5,1165,Tester"   -- (a): a third line of the two purchases of 5
    local copyB = "1795275731,2318,407,5150,Tester"  -- (b): the purchase of 407, its mails stand as their own lines
    r.buys = { keep[1], copyA1, keep[2], keep[3], keep[4], copyB, keep[5], keep[6], copyA2, keep[7], keep[8], keep[9], keep[10] }
    r.invoices = {
        Mail(FM, 1795269360, "Heavy Leather", 18, 4122),
        Mail(FM, 1795275720, "Light Leather", 320, 23444),
        Mail(FM, 1795275720, "Light Leather", 87, 6375),
        Mail(FM, 1795332240, "Heavy Leather", 3, 750),
        Mail(FM, 1795332780, "Heavy Leather", 5, 1165),
        Mail(FM, 1795332780, "Heavy Leather", 5, 1165),
        Mail(FM, 1795333980, "Medium Leather", 1, 55),
        Mail(FM, 1795333980, "Medium Leather", 1, 55),
    }
    local function Sum()
        local sum = 0
        for _, line in ipairs(r.buys) do sum = sum + tonumber(line:match("^%d+,%d+,%d+,(%d+)")) end
        return sum
    end
    local before = Sum()
    FM.RepairBuys(r)
    H.same(r.buys, keep, "the three copies go, nothing else")
    H.eq(before - Sum(), 4122 + 1165 + 5150, "the log's total falls by what they held")
    H.same({ r.buysCopies.dropped, r.buysCopies.total, r.buysCopies.mails }, { 3, 10437, 1 }, "the counts")
    H.eq(r.buysRepair, 3, "marked")
    w.Run(5)
    H.eq(env.printed[#env.printed]:find("3 purchases that stood in it twice removed", 1, true) ~= nil, true, "the chat says so")
    H.eq(FM.RepairBuys(r), nil, "once per bucket")
end)

H.test("purchases: the repair gives a purchase that came as several mails their total and adds none of them (FRV-113)", function()
    local FM = Load()
    local r = FM.R()
    r.names = { [tostring(LIGHT)] = "Light Leather" }
    r.snipe = { saved = {} }
    -- 407 Light Leather logged with the quote before; its mails: 320 + 87 (16 stacks of 20, then the rest)
    r.buys = { "1795275731,2318,407,5150,Tester" }
    r.invoices = { Mail(FM, 1795275720, "Light Leather", 320, 23444), Mail(FM, 1795275720, "Light Leather", 87, 6375) }
    r.buysRepair = nil
    local result = FM.RepairBuys(r)
    H.same({ result.fixed, result.added }, { 1, 0 }, "its total from both mails, no mail added as a purchase")
    H.same(r.buys, { "1795275731,2318,407,29819,Tester" }, "one line at the mails' total")
end)

-- Rule (FRV-113, review round 2): a bucket the FRV-102 repair marked while its log was empty (a new install or realm
-- first loaded by 1.36.5 to 1.40.5: buysRepair = 2, no buysRepaired) holds no line that repair added; every line is a
-- logged purchase and stays, also one that fell on a whole minute next to a purchase of the same size and total
H.test("purchases: a bucket the repair marked with an empty log keeps every purchase (FRV-113)", function()
    local FM, env = Load()
    local r = FM.R()
    r.names = { [tostring(LEATHER)] = "Medium Leather" }
    r.snipe = { saved = {} }
    r.buys = { "1795400040,2319,1,55,Tester", "1795400130,2319,1,55,Tester" } -- the first on a whole minute
    r.invoices = { Mail(FM, 1795400100, "Medium Leather", 1, 55) }           -- the other one's mail still in the mailbox
    r.buysRepair, r.buysRepaired = 2, nil
    env.clock = 1795400200
    FM.RepairBuys(r)
    H.same(r.buys, { "1795400040,2319,1,55,Tester", "1795400130,2319,1,55,Tester" }, "both purchases stay")
    H.eq(r.buysCopies, nil, "nothing removed")
    H.eq(r.buysRepair, 3, "marked")
end)

H.test("purchases: the AH mail is mended before the purchase log, a mail logged twice gives no copy (FRV-113)", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "scan/Ledger.lua", "trade/Crafts.lua", "trade/Cost.lua" })
    FM.InitializeSavedData()
    env.clock = REPAIRED_AT
    local minutes = math.floor((1795269360 - FM.EPOCH) / 60)
    local function Twin(player, read)
        return table.concat({ B(minutes), "Tester", "buyer", "Heavy Leather", player, B(18), B(4122), B(18), "0", "0",
            B(minutes + read) }, ",")
    end
    -- a bucket as 1.35 left it: the mail logged twice (its seller's name came a moment later), the purchase at the
    -- quote before
    FM.db.realms[FM.RealmKey()] = { names = { [tostring(HEAVY)] = "Heavy Leather" }, snipe = { saved = {} },
        buys = { "1795269414,4234,18,7786,Tester" }, invoices = { Twin("", 1), Twin("A Seller", 1) } }
    local r = FM.R()
    H.eq(#r.invoices, 1, "the mail once")
    H.same(r.buys, { "1795269414,4234,18,4122,Tester" }, "the purchase once, at its mail's total")
end)

---------------------------------------------------------------- what the AH took (FRV-914)

local PAID_AT = 1796597673 -- the maintainer's 96 Rugged Leather of 2026-12-06: quoted 13g 34s 40c, the mail says 11g 77s 80c
local RUGGED, EYE = 8170, 730

-- The files that read the inbox and add up Bought. Returns FM, R, Buy(id, qty, quote, after): a purchase logged `after` s
-- past PAID_AT, and Read(mails): the mailbox opened a minute after the newest purchase, holding { name, qty, money, sent }
local function Mailbox()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "scan/Ledger.lua", "scan/Worth.lua", "scan/Characters.lua", "trade/Crafts.lua", "trade/Cost.lua", "trade/Basis.lua",
        "trade/Performance.lua" })
    env.clock = PAID_AT
    FM.InitializeSavedData()
    FM.FairPrice = function() return nil end
    FM.Deposit = function() return 0 end
    local r, inbox = FM.R(), {}
    r.names[tostring(RUGGED)], r.names[tostring(EYE)] = "Rugged Leather", "Murloc Eye"
    env.GetInboxNumItems = function() return #inbox, #inbox end
    env.GetInboxHeaderInfo = function(i)
        return nil, nil, nil, "Auction won: " .. inbox[i][1], 0, 0, 30 - (env.clock - PAID_AT - inbox[i][4]) / 86400, 1
    end
    env.GetInboxInvoiceInfo = function(i)
        return "buyer", inbox[i][1], "", inbox[i][3], inbox[i][3], 0, 0, nil, nil, nil, inbox[i][2]
    end
    local function Buy(id, qty, quote, after)
        env.clock = PAID_AT + (after or 0)
        FM.LogPurchase(tostring(id), qty, quote)
    end
    local function Read(mails)
        inbox = mails
        env.clock = env.clock + 60
        env.FireEvent("MAIL_SHOW")
        env.FireEvent("MAIL_INBOX_UPDATE")
        env.FlushTimers()
        env.FireEvent("MAIL_CLOSED")
        H.eq(#r.invoices >= #mails, true, "the mails are logged")
    end
    return FM, r, Buy, Read, env
end

local function Totals(r)
    local out = {}
    for i, line in ipairs(r.buys) do out[i] = tonumber(line:match("^%d+,[^,]+,%d+,(%d+),Tester$")) end
    return out
end

H.test("purchases: a purchase the AH took less for than its quote is logged at its mail's total (FRV-914)", function()
    local FM, r, Buy, Read, env = Mailbox()
    Buy(RUGGED, 96, 133440)
    H.same(r.buys, { PAID_AT .. ",8170,96,133440,Tester" }, "at the purchase: the quote")
    local function Bought()
        local qty, money = 0, 0
        for _, p in ipairs(FM.PerfSeries("week", env.clock, "char").periods) do
            for _, e in ipairs(p.bought) do qty, money = qty + e.qty, money + e.money end
        end
        return { qty, money }
    end
    H.same(Bought(), { 96, 133440 }, "Bought on the Profit tab before the mail")
    Read({ { "Rugged Leather", 96, 117780, 0 } })
    H.same(r.buys, { PAID_AT .. ",8170,96,117780,Tester" }, "its mail read: what the AH took, everything else as it was")
    H.same(Bought(), { 96, 117780 }, "Bought too, the purchase once")
    Read({ { "Rugged Leather", 96, 117780, 0 } })
    H.same(Totals(r), { 117780 }, "the mail read again changes nothing")
end)

H.test("purchases: a purchase at its quote keeps its line, also over several mails that add up to it (FRV-914)", function()
    local _, r, Buy, Read = Mailbox()
    Buy(RUGGED, 96, 133440)
    Buy(EYE, 407, 29819, 5)
    local before = { r.buys[1], r.buys[2] }
    Read({ { "Rugged Leather", 96, 133440, 0 }, { "Murloc Eye", 320, 23444, 5 }, { "Murloc Eye", 87, 6375, 5 } })
    H.same(r.buys, before, "both lines as they were")
end)

H.test("purchases: a purchase next to one of several mails is still sure of its own mail (FRV-914)", function()
    local _, r, Buy, Read = Mailbox()
    Buy(EYE, 407, 29819)
    Buy(EYE, 1, 160, 30)
    Read({ { "Murloc Eye", 320, 23444, 0 }, { "Murloc Eye", 87, 6375, 0 }, { "Murloc Eye", 1, 88, 30 } })
    H.same(Totals(r), { 29819, 88 }, "the two mails are the first one's, the third says what the second one cost")
end)

H.test("purchases: the several mails of a purchase are added up, once all of them were read (FRV-914)", function()
    local _, r, Buy, Read = Mailbox()
    Buy(EYE, 407, 29819)
    Read({ { "Murloc Eye", 320, 22000, 0 } })
    H.same(Totals(r), { 29819 }, "one of the two mails: the quote stays")
    Read({ { "Murloc Eye", 320, 22000, 0 }, { "Murloc Eye", 87, 6375, 0 } })
    H.same(Totals(r), { 28375 }, "both: their sum")
end)

H.test("purchases: a mail that could be either of two purchases' changes neither (FRV-914)", function()
    local _, r, Buy, Read = Mailbox()
    Buy(EYE, 1, 160)
    Buy(EYE, 1, 150, 60)
    Read({ { "Murloc Eye", 1, 88, 30 } })
    H.same(Totals(r), { 160, 150 }, "two purchases without their mail, one mail: both quotes stay")
    Read({ { "Murloc Eye", 1, 88, 30 }, { "Murloc Eye", 1, 150, 60 } })
    H.same(Totals(r), { 88, 150 }, "the second one's own mail read: the other mail is the first one's")
end)

H.test("purchases: two purchases of one item within minutes, both for less, each get their own mail's total (FRV-1214)", function()
    local _, r, Buy, Read = Mailbox()
    Buy(EYE, 5, 500)
    Buy(EYE, 10, 1000, 60)
    Read({ { "Murloc Eye", 5, 400, 0 }, { "Murloc Eye", 10, 900, 60 } })
    H.same(Totals(r), { 400, 900 }, "told apart by their units")
    -- the second one's mail comes with a later read
    _, r, Buy, Read = Mailbox()
    Buy(EYE, 5, 500)
    Buy(EYE, 10, 1000, 60)
    Read({ { "Murloc Eye", 5, 400, 0 } })
    H.same(Totals(r), { 500, 1000 }, "5 of 10 units could be a part of the other one's: unsure")
    Read({ { "Murloc Eye", 5, 400, 0 }, { "Murloc Eye", 10, 900, 60 } })
    H.same(Totals(r), { 400, 900 }, "both read")
end)

H.test("purchases: two purchases of the same units within minutes stay at their quotes while their mails are unsure (FRV-1214)", function()
    local _, r, Buy, Read = Mailbox()
    Buy(EYE, 5, 500)
    Buy(EYE, 5, 520, 60)
    Read({ { "Murloc Eye", 5, 400, 0 } })
    H.same(Totals(r), { 500, 520 }, "one mail, either's")
    Read({ { "Murloc Eye", 5, 400, 0 }, { "Murloc Eye", 5, 410, 60 } })
    H.same(Totals(r), { 500, 520 }, "two mails, each either's")
    -- a third of other units beside them is sure of its own
    Buy(EYE, 12, 1200, 120)
    Read({ { "Murloc Eye", 5, 400, 0 }, { "Murloc Eye", 5, 410, 60 }, { "Murloc Eye", 12, 1100, 120 } })
    H.same(Totals(r), { 500, 520, 1100 }, "the third one's mail is nobody else's")
end)

H.test("purchases: a mail dearer than the quote, or of other units, far off or of another item, changes no line (FRV-914)", function()
    for what, mail in pairs({ dearer = { "Rugged Leather", 96, 133441, 0 }, units = { "Rugged Leather", 95, 100, 0 },
        far = { "Rugged Leather", 96, 100, -600 }, item = { "Murloc Eye", 96, 100, 0 } }) do
        local _, r, Buy, Read = Mailbox()
        Buy(RUGGED, 96, 133440)
        Read({ mail })
        H.same(Totals(r), { 133440 }, what .. ": the quote stays")
    end
end)

H.test("purchases: another character's purchase takes no mail of yours (FRV-914)", function()
    for _, line in ipairs({ PAID_AT .. ",8170,96,133440,Bee", PAID_AT .. ",8170,96,133440" }) do
        local _, r, _, Read = Mailbox()
        r.buys = { line }
        Read({ { "Rugged Leather", 96, 117780, 0 } })
        H.same(r.buys, { line }, "a line of Bee's, and one without a character, stay")
    end
end)

-- ForeverFreeMarket ui/Auctions.lua: the Auctions tab (FRV-136, revised after the in-game test of FRV-51), your auctions
-- one row each, from the saved data alone. Rules:
--   * three states, each only when it is known (no "Sold?" or "Expired?"): Running with its time left, Sold (green),
--     Expired (red)
--   * running: an auction of the last read of your auctions, or posted since, while its time lasts; Time left counts
--     down from the read's seconds left (a post: its time + its length); "?" when the read gave none; an item post of
--     n makes n auctions. One whose time ran out with no word of how it ended is not listed
--   * Sold: the read lists it sold, a later read found it gone before it could run out (osold), a part bought
--     (opart), or the AH's notification said so (nsold); listed while its money is on its way and after that until you
--     open your mailbox (R.mailVisit), at most 3 days. A sale whose money went out between two reads: only while no
--     visit to a mailbox came since the first of them
--   * a notification turns a running row of the read only when it came after that read (to the second)
--   * Expired: only the AH's notification (nexpired); listed until you open your mailbox
--   * a notification is matched by its auction ID (a running auction, or one a read found gone between its two
--     reads); without an ID by the item's name: an expiry the auction ending then, a sale the cheapest
--   * an auction found gone after it could have run out, or gone from a list that lacked it (a newer read showed a
--     sale of it), is listed only with a notification; a cancelled one never
--   * Undercut / Ahead / Lowest from the newest full view: the latest snapshot, or a search newer than it (a full
--     answer, or the first batch of a longer one: "+" when all of it lies under your price). Ahead = others' units that
--     sell before yours: those under your price and, at exactly your price, those the AH sells first (FRV-1005: the
--     newest auction, the higher auction ID); your own never count, each of several at one price has its own Ahead; where
--     the order is not told (a snapshot, a stackable good, a row of yours and others') Ahead has a "+", never a plain 0; the
--     tooltip tells the units at your price apart
--   * Undercut (FRV-1142) = Yes when any unit of others is known to sell before yours, also at exactly your price; No only
--     when none does; "?" beside a known Ahead while others at your price, or behind a first batch, may sell first
--   * a view speaks of an auction only when it is known to hold it (FRV-1016): an item search that lists it by its ID, a
--     view without IDs from the minute after the post on, a stackable good's answer with all of your units at the price;
--     else "?". "Nobody before yours" is good for 5 minutes, then "?" with what it was in the tooltip; a Yes over 5 minutes old is
--     drawn grey with its age, and Cancel undercut leaves it alone (FRV-1040)
--   * an item with "of the ..." variants is judged on the listings of your auction's variant only (its bonus key
--     from the read): per variant from a search, the cheapest of each variant with its count from the snapshot ("+");
--     not judged without the variant, nor while listings of an unknown variant lie under your price and none of yours
--   * the Battle.net feed's snapshot counts your own auctions of a variant too (FRV-911): they are taken out, of every
--     character, also one cancelled since; behind your own cheaper one others stay "?", never undercut. So does a
--     cheapest at the price of yours that ended before the snapshot was imported (a /reload), whose variant no log tells
--   * Total = your running units of the item; the footer counts running, undercut, sold and expired rows, their gold is the
--     summary's: value, soldMoney and mailMoney, the part of it whose mail came (FRV-1127)
--   * a row keeps its id when a post or a read comes; a full search redraws the tab only for an item you have running
--   * a line a read logged twice counts once (scan/worth/'s rules); Profit from what the units left your bags with
--   * scan/Ledger.lua logs the AH's notifications (nsold / nexpired with the auction's ID), the variant of each
--     running auction of a read (R.owned bonus) and your visits to a mailbox
-- The tab's rules get their posts, reads, words and searches by hand, as the saved data holds them; what scan/Ledger.lua logs
-- of the AH's own answers comes from the shared test AH (lib/test_ah.lua).
-- Whether the tab reads well in the client is the in-game test's job.

local H = require("harness")
local AH = require("test_ah")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Ledger.lua", "trade/Pool.lua",
    "trade/Variants.lua", "ui/Auctions.lua", "ui/AuctionsKept.lua" }
local B = F.Base36
local NOW = 400000 -- minutes since FM.EPOCH
local LEATHER, SWORD, CLOTH = "2318", "2488", "4306"

-- The variants of the sword on the test AH: [suffix] = its name and bonus key
local OWL, BEAR = 1, 2
local ITEMS = { [4306] = { name = "Silk Cloth", stack = 20, vendor = 10, class = 7 },
    [2488] = { name = "Short Sword", stack = 1, vendor = 300, class = 2, gear = true, level = 22, variants = {
        [OWL] = { name = "Short Sword of the Owl", bonus = 12726 }, [BEAR] = { name = "Short Sword of the Bear", bonus = 12751 } } },
    [19043] = { name = "Heavy Belt", stack = 1, vendor = 300, class = 4, gear = true, level = 61 } }

-- atAH: with the test AH, whose world is returned last
local function Load(atAH)
    local w = atAH and AH.With(FILES, { items = ITEMS, wholeSeconds = true })
    local FM, env
    if w then FM, env = w.FM, w.env else FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES) end
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW * 60
    FM.PlayerName = function() return "Tester" end
    local r = FM.R()
    r.names[LEATHER], r.names[SWORD], r.names[CLOTH] = "Light Leather", "Short Sword", "Silk Cloth"
    r.last = { t = env.clock - 600, fp = {} } -- a deep scan 10 minutes ago
    return FM, env, r, w
end

-- You open the Auction House and the list of your auctions is read (1.5 s later)
local function OpenAH(w)
    w.open, w.FM.ahOpen = true, true -- (ForeverFreeMarket's word of it is scan/DeepScan.lua's, not loaded here)
    w.Fire("AUCTION_HOUSE_SHOW")
    w.Run(4)
end

-- A stamp of minutes ago
local function Ago(m)
    return B(NOW - m)
end

local function Post(r, ago, key, qty, unit, duration, kind, aid)
    r.posts[#r.posts + 1] = table.concat({ Ago(ago), "Tester", key, B(qty), B(unit), duration, kind, aid and B(aid) or "" }, ",")
end

-- The read of your auctions minutes ago: { aid, key, qty, buyout, status, seconds left }
local function Read(env, r, ago, entries)
    local list = {}
    for _, e in ipairs(entries) do
        list[#list + 1] = table.concat({ B(e[1]), e[2], B(e[3]), B(e[4]), e[5], B(e[6]) }, ":")
    end
    r.owned.Tester = { t = env.clock - ago * 60, list = table.concat(list, ","), v = 2 }
end

-- An event of a read: kind, minutes ago, key, units, buyout, aid, prev minutes ago, shown ("s"), and of a sold row
-- its nth and its mail time in minutes ago
local function Event(r, kind, ago, key, qty, buyout, aid, prevAgo, shown, nth, mailAgo)
    local f = { Ago(ago), "Tester", kind, key, B(qty), B(buyout), B(aid), Ago(prevAgo) }
    if shown then f[9] = "s" end
    if nth then f[10], f[11] = tostring(nth), Ago(mailAgo) end
    r.events[#r.events + 1] = table.concat(f, ",")
end

-- The AH's notification minutes ago: "nsold" or "nexpired", the item's name, the auction (nil: the event gave none)
local function Note(r, kind, ago, name, aid)
    r.events[#r.events + 1] = table.concat({ Ago(ago), "Tester", kind, name, aid and B(aid) or "" }, ",")
end

-- Your last visit to a mailbox minutes ago
local function Mailbox(env, r, ago)
    r.mailVisit = { Tester = env.clock - ago * 60 }
end

-- Others' auctions in the latest snapshot ({ unit, units } each) and yours
local function Snapshot(r, key, others, own)
    local fps = {}
    for _, a in ipairs(others) do fps[#fps + 1] = F.Fingerprint({ owner = "?", count = a[2], buyout = a[1] * a[2], band = 3 }) end
    for _, a in ipairs(own or {}) do fps[#fps + 1] = F.Fingerprint({ owner = "@", count = a[2], buyout = a[1] * a[2], band = 3 }) end
    r.last.fp[key] = table.concat(fps, ",")
end

local function Col(FM, title)
    for _, col in ipairs(FM.AUCTIONS_COLUMNS) do
        if col.title == title then return col end
    end
    error("no column " .. title)
end

-- The shown text without colors
local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function RowsOf(FM, key)
    local out = {}
    for _, row in ipairs((FM.AuctionsRows())) do
        if row.key == key then out[#out + 1] = row end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

local function ByAid(FM)
    local out = {}
    for _, row in ipairs((FM.AuctionsRows())) do out[row.aid] = row end
    return out
end

-- The units of each state of an item's rows
local function States(FM, key)
    local states = {}
    for _, row in ipairs(RowsOf(FM, key)) do states[row.state] = (states[row.state] or 0) + row.units end
    return states
end

-- A tooltip that keeps its lines without colors
local function Tip()
    local tip = { lines = {} }
    function tip:AddLine(text) self.lines[#self.lines + 1] = Plain(text) end
    return tip
end

local function Has(tip, text)
    for _, line in ipairs(tip.lines) do
        if line:find(text, 1, true) then return true end
    end
    return false
end

H.test("auctions: running ones count down from the read, a post since the read runs for its length; one that ran out with no word is not listed", function()
    local FM, env, r = Load()
    Read(env, r, 30, { { 101, LEATHER, 20, 50, "a", 3600 }, { 102, LEATHER, 5, 52, "a", 0 }, { 103, CLOTH, 4, 90, "a", 600 } })
    Post(r, 10, SWORD, 2, 1500, "1", "i", 202) -- two single auctions for 2h
    local left = Col(FM, "Time left")
    local leather = RowsOf(FM, LEATHER)
    H.eq(#leather, 2, "two auctions of the read")
    H.eq(Plain(left.text(leather[1])), "30m", "an hour from the read 30 minutes ago")
    H.eq(Plain(left.text(leather[2])), "?", "no seconds left from the AH")
    H.eq(leather[1].total, 25, "Total: the item's running units")
    local swords = RowsOf(FM, SWORD)
    H.eq(#swords, 2, "an item post of 2 is two auctions")
    H.eq(swords[1].units, 1, "of one unit each")
    H.eq(Plain(left.text(swords[1])), "1h 50m", "its length from the post")
    H.eq(swords[1].total, 2, "Total of the swords")
    H.eq(#RowsOf(FM, CLOTH), 0, "ran out 20 minutes ago and the AH said nothing of it: not listed")
    env.clock = env.clock + 5 * 60
    H.eq(Plain(left.text(RowsOf(FM, LEATHER)[1])), "25m", "five minutes later")
end)

H.test("auctions: the default sort of Time left puts the running ones first, the longest first", function()
    local FM, env, r = Load()
    Mailbox(env, r, 120)
    Read(env, r, 20, { { 1, LEATHER, 20, 50, "a", 3600 }, { 2, CLOTH, 4, 90, "a", 80000 }, { 3, LEATHER, 4, 50, "s", 2400 } })
    Post(r, 1440 + 60, SWORD, 1, 1500, "3", "c", 4) -- 24h: ended an hour ago, when the AH said it expired
    Event(r, "ogone", 10, SWORD, 1, 1500, 4, 100)
    Note(r, "nexpired", 60, "Short Sword", 4)
    local sort = Col(FM, "Time left").sort
    local rows = FM.AuctionsRows()
    table.sort(rows, function(a, b) return sort(a) > sort(b) end)
    local order = {}
    for _, row in ipairs(rows) do order[#order + 1] = row.key .. ":" .. row.state end
    H.eq(table.concat(order, ","), table.concat({ CLOTH .. ":run", LEATHER .. ":run", SWORD .. ":exp", LEATHER .. ":sold" }, ","),
        "the longest running first, then the ended ones")
end)

H.test("auctions: Undercut and Ahead from the snapshot, your own never ahead, a + for others at your price, ? before the post", function()
    local FM, env, r = Load()
    r.last.t = env.clock - 240
    Post(r, 60, LEATHER, 20, 50, "3", "c", 1)
    Post(r, 60, CLOTH, 4, 100, "3", "c", 2)
    Post(r, 2, SWORD, 1, 1500, "3", "i", 3) -- after the snapshot
    Read(env, r, 30, { { 1, LEATHER, 20, 50, "a", 80000 }, { 2, CLOTH, 4, 100, "a", 80000 } })
    -- others: 48 x3 and 48 x2 under you, 50 x7 at your price, 60 x10 above; yours at 45 never counts
    Snapshot(r, LEATHER, { { 48, 3 }, { 48, 2 }, { 50, 7 }, { 60, 10 } }, { { 45, 20 } })
    Snapshot(r, CLOTH, { { 100, 4 }, { 120, 1 } }, { { 100, 4 } })
    local leather = RowsOf(FM, LEATHER)[1]
    H.eq(leather.undercut, true, "others under your price")
    H.eq(leather.ahead, 5, "Ahead: their units")
    H.eq(leather.aheadAuctions, 2, "in two auctions")
    H.same({ leather.tied, leather.tiedUnknown }, { 7, 7 }, "at your price: a snapshot does not tell their order")
    H.eq(leather.lowest, 48, "Lowest of others")
    H.eq(Plain(Col(FM, "Ahead").text(leather)), "5+ (2+)", "the Ahead cell")
    H.eq(Plain(Col(FM, "Undercut").text(leather)), "Yes", "the Undercut cell")
    local cloth = RowsOf(FM, CLOTH)[1]
    H.eq(cloth.undercut, nil, "others only at your price, their order not told: not known (FRV-1142)")
    H.eq(Plain(Col(FM, "Ahead").text(cloth)), "0+", "no plain 0: the four at your price may sell first")
    H.eq(cloth.tied, 4, "four at your price")
    local sword = RowsOf(FM, SWORD)[1]
    H.eq(sword.undercut, nil, "posted after the snapshot: not known")
    H.eq(Plain(Col(FM, "Undercut").text(sword)), "?", "shown as ?")
    -- a full search newer than the snapshot decides (a commodity search tells no auctions)
    FM.live = { [CLOTH] = { t = env.clock - 60, ladder = { { 90, 3 } }, kind = "c" } }
    cloth = RowsOf(FM, CLOTH)[1]
    H.eq(cloth.undercut, true, "the search: 3 under you")
    H.eq(cloth.ahead, 3, "3 ahead")
    H.eq(cloth.aheadAuctions, nil, "auctions not told")
    H.eq(cloth.view.source, "search", "from the search")
    -- the first batch of a longer answer (cheapest first), newer still: all of it under your price, more may follow
    FM.livePartial = { [CLOTH] = { t = env.clock - 30, ladder = { { 80, 2 }, { 95, 1 } }, kind = "c", partial = true } }
    cloth = RowsOf(FM, CLOTH)[1]
    H.eq(cloth.ahead, 3, "3 ahead in the batch")
    H.eq(Plain(Col(FM, "Ahead").text(cloth)), "3+", "and maybe more")
    FM.livePartial[CLOTH].ladder = { { 80, 2 }, { 130, 1 } }
    H.eq(Plain(Col(FM, "Ahead").text(RowsOf(FM, CLOTH)[1])), "2", "a batch that reaches above your price tells them all")
    FM.livePartial = {}
    -- a search older than the snapshot does not
    FM.live[CLOTH].t = env.clock - 3600
    H.eq(RowsOf(FM, CLOTH)[1].view.source, "scan", "the snapshot is newer")
    -- a view over an hour old: grey
    FM.live = {}
    r.last.t = env.clock - 2 * 3600
    Snapshot(r, CLOTH, { { 90, 3 } })
    Post(r, 200, CLOTH, 1, 100, "3", "c", 4)
    Read(env, r, 30, { { 4, CLOTH, 1, 100, "a", 80000 } })
    local old
    for _, row in ipairs(RowsOf(FM, CLOTH)) do
        if row.aid == B(4) then old = row end
    end
    H.eq(old.old, 7200, "two hours old")
    H.eq(Col(FM, "Undercut").text(old), "|cFF9D9D9DYes 2h|r", "drawn grey, with its age")
end)

H.test("auctions: Sold while its money is on its way and until you open your mailbox; gone and cancelled ones not listed", function()
    local FM, env, r = Load()
    Mailbox(env, r, 400) -- before the read before the sale of 6 (300 minutes ago)
    -- the read 20 minutes ago: 4 leather sold, its money in 20 minutes
    Read(env, r, 20, { { 5, LEATHER, 4, 50, "s", 2400 } })
    -- that read found 3 leather gone that could not have run out (osold without s), a post of silk gone after it could
    -- have run out, and an auction you cancelled
    Event(r, "osold", 20, LEATHER, 3, 55, 6, 300)
    Post(r, 300, CLOTH, 2, 90, "1", "c", 7)
    Event(r, "ogone", 20, CLOTH, 2, 90, 7, 400)
    Post(r, 100, SWORD, 1, 1500, "3", "i", 8)
    Event(r, "ocancel", 20, SWORD, 1, 1500, 8, 60)
    local byAid = ByAid(FM)
    H.eq(byAid[B(5)].state, "sold", "the read's sold row")
    H.eq(byAid[B(5)].tint ~= nil, true, "tinted green")
    H.eq(Plain(Col(FM, "Time left").text(byAid[B(5)])), "Sold", "named Sold, no question mark")
    H.eq(byAid[B(6)].state, "sold", "gone before it could run out: Sold")
    H.eq(byAid[B(7)], nil, "gone after it could have run out, no word of the AH: not listed")
    H.eq(byAid[B(8)], nil, "a cancelled auction is not listed")
    H.eq(Plain(Col(FM, "Undercut").text(byAid[B(5)])), "", "no market values on an ended row")
    local _, info = FM.AuctionsRows()
    H.eq(info.sold, 2, "two sold")
    H.eq(info.expired, 0, "none expired")
    -- you open your mailbox: the money of 6 came before, it is in your hands; 5's is still on its way
    env.FireEvent("MAIL_SHOW")
    H.eq(r.mailVisit.Tester, env.clock, "the visit is kept")
    byAid = ByAid(FM)
    H.eq(byAid[B(6)], nil, "its money taken: gone")
    H.eq(byAid[B(5)].state, "sold", "the one whose money is on its way stays")
    -- its money comes 20 minutes later: listed until you open your mailbox again
    env.clock = env.clock + 25 * 60
    H.eq(ByAid(FM)[B(5)].state, "sold", "its mail came after your visit")
    local tip = Tip()
    FM.AuctionsTooltipLines(tip, ByAid(FM)[B(5)])
    H.eq(Has(tip, "the row goes when you open your mailbox"), true, "the tooltip says when it goes")
    env.FireEvent("MAIL_SHOW")
    H.eq(ByAid(FM)[B(5)], nil, "taken")
    -- without any visit to a mailbox known, a sale whose money went out is not listed (as Blizzard's list)
    local FM2, env2, r2 = Load()
    Event(r2, "osold", 20, LEATHER, 3, 55, 6, 300)
    H.eq(#RowsOf(FM2, LEATHER), 0, "its money went out 20 minutes ago")
    -- review round 2 of PR 125: a visit to a mailbox between the two reads may have taken the money of a sale the
    -- second read found gone (its sold row had left before it), of a part bought, or of a post that read lacked
    local FM3, env3, r3 = Load()
    Mailbox(env3, r3, 120)
    Event(r3, "osold", 20, LEATHER, 3, 55, 6, 300)
    Event(r3, "opart", 20, CLOTH, 2, 90, 9, 300)
    Post(r3, 200, SWORD, 1, 1500, "3", "c", 10)
    Read(env3, r3, 20, { { 11, LEATHER, 1, 50, "a", 80000 } })
    r3.owned.Tester.full = 1
    local byAid3 = ByAid(FM3)
    H.eq(byAid3[B(6)], nil, "the visit 120 minutes ago may have taken it: not listed")
    H.eq(byAid3[B(9)], nil, "nor the part bought")
    H.eq(byAid3[B(10)], nil, "nor the post the read found sold")
    -- with the visit before the read before them they wait in your mailbox
    Mailbox(env3, r3, 310)
    byAid3 = ByAid(FM3)
    H.eq(byAid3[B(6)].state, "sold", "the sale")
    H.eq(byAid3[B(9)].state, "sold", "the part")
    Mailbox(env3, r3, 210)
    H.eq(ByAid(FM3)[B(10)].state, "sold", "the post: listed with the visit before it")
end)

H.test("auctions: the AH's notifications turn a row Sold or Expired, by its auction's ID or by the item's name", function()
    local FM, env, r = Load()
    r.names["9999"] = "Short Sword of the Owl" -- not yours: a suffix after an item's name
    Read(env, r, 30, { { 11, LEATHER, 10, 50, "a", 80000 }, { 12, CLOTH, 2, 90, "a", 1500 }, { 13, SWORD, 1, 1500, "a", 80000 },
        { 14, SWORD, 1, 1400, "a", 80000 } })
    -- an auction a read found gone between its two reads (it could have run out)
    Post(r, 26 * 60, CLOTH, 3, 95, "3", "c", 15)
    Event(r, "ogone", 30, CLOTH, 3, 95, 15, 180)
    Note(r, "nsold", 10, "Light Leather", 11)            -- by its ID
    Note(r, "nexpired", 5, "Silk Cloth")                  -- no ID: the auction of the item ending then
    Note(r, "nsold", 3, "Short Sword")                    -- no ID: the cheapest one
    Note(r, "nexpired", 2, "Short Sword of the Owl", 99)  -- an auction not listed: nothing
    Note(r, "nexpired", 120, "Silk Cloth", 15)            -- between the two reads of the gone auction
    local byAid = ByAid(FM)
    H.eq(byAid[B(11)].state, "sold", "the leather by its ID")
    H.eq(byAid[B(11)].moneyAt, env.clock - 600 + 3600, "its money within the hour after")
    H.eq(byAid[B(11)].maybePart, true, "10 units: maybe a part")
    local tip = Tip()
    FM.AuctionsTooltipLines(tip, byAid[B(11)])
    H.eq(Has(tip, "The AH told you it sold"), true, "the tooltip says the AH told")
    H.eq(Has(tip, "All of it or a part"), true, "and that it may be a part")
    H.eq(byAid[B(12)].state, "exp", "the silk ending 5 minutes ago: Expired")
    H.eq(Plain(Col(FM, "Time left").text(byAid[B(12)])), "Expired", "named Expired")
    H.eq(Col(FM, "Time left").text(byAid[B(12)]):find("|cFFFF5555", 1, true) == 1, true, "in red")
    H.eq(byAid[B(14)].state, "sold", "the cheaper sword sold")
    H.eq(byAid[B(13)].state, "run", "the other still runs")
    H.eq(byAid[B(15)].state, "exp", "the gone silk expired")
    local _, info = FM.AuctionsRows()
    H.eq(info.running, 1, "one running")
    H.eq(info.sold, 2, "two sold")
    H.eq(info.expired, 2, "two expired")
    -- a notification before the auction's read or post is another auction's
    local FM2, env2, r2 = Load()
    Post(r2, 10, LEATHER, 5, 50, "3", "c", 16)
    Note(r2, "nsold", 30, "Light Leather", 16)
    H.eq(RowsOf(FM2, LEATHER)[1].state, "run", "it was posted after that")
    -- an expiry without an ID far from any end matches nothing
    Read(env2, r2, 30, { { 17, CLOTH, 2, 90, "a", 80000 } })
    Note(r2, "nexpired", 5, "Silk Cloth")
    H.eq(RowsOf(FM2, CLOTH)[1].state, "run", "the silk runs for hours yet")
    -- you open your mailbox: the expired ones go
    env.FireEvent("MAIL_SHOW")
    byAid = ByAid(FM)
    H.eq(byAid[B(12)], nil, "its items taken")
    H.eq(byAid[B(15)], nil, "the other one too")
    H.eq(byAid[B(11)].state, "sold", "the sale whose money is on its way stays")
end)

H.test("auctions: a sale's notification turns no running row of a read that came after it (a part of a stack sold at the AH)", function()
    local FM, env, r, w = Load(true)
    FM.realm = FM.realm or "Realm"
    w.MyAuction(4306, 90, 20, 24, { id = 21, left = 80000 })
    w.Run(30) -- half a minute into the stamp's minute
    OpenAH(w)
    H.eq(States(FM, CLOTH).run, 20, "read as you came")
    w.Run(FM.EPOCH + NOW * 60 + 40 - env.clock)
    -- 5 of your 20 silk sell at the AH: the AH's word, and the read of your auctions 2 seconds later
    w.OtherBuys(21, 5)
    w.Run(0.2)
    local word = FM.Split(r.events[#r.events], ",")
    H.same({ word[1], word[3], word[5], word[6] }, { Ago(0), "nsold", B(21), B(40) }, "logged with the seconds into its minute")
    w.Run(5)
    H.eq(FM.Stamp(r.owned.Tester.t), word[1], "read again in the same minute")
    local states = States(FM, CLOTH)
    H.eq(states.run, 15, "the 15 left still run")
    H.eq(states.sold, 5, "the 5 sold, from the read")
    -- a sale after that read turns the running row Sold
    w.Run(60)
    local read = r.owned.Tester.t
    w.OtherBuys(21)
    w.Run(0.2)
    H.eq(r.owned.Tester.t, read, "no newer read yet")
    H.eq(States(FM, CLOTH).sold, 20, "after the read: the rest sold")
    -- a line of 1.88.1 (no seconds) of the read's minute counts as before the read
    local FM2, env2, r2 = Load()
    env2.clock = env2.clock + 30
    r2.owned.Tester = { t = env2.clock, v = 2, list = B(22) .. ":" .. CLOTH .. ":" .. B(15) .. ":" .. B(90) .. ":a:" .. B(80000) }
    Note(r2, "nsold", 0, "Silk Cloth", 22)
    H.eq(States(FM2, CLOTH).run, 15, "the read's minute: before it")
end)

H.test("ledger: the AH's notification of a sale or an expiry is logged with the auction's ID", function()
    local FM, env, r, w = Load(true)
    FM.realm = FM.realm or "Realm"
    w.MyAuction(2318, 50, 5, 24, { id = 4242 })
    w.MyAuction(4306, 90, 2, 24, { id = 4243 })
    -- (of one unit: a stack whose sale's event comes before the word has a read of its own, as after a cancel)
    for id = 4244, 4245 do w.MyAuction(2318, 50, 1, 24, { id = id }) end
    local theirs = w.OtherPosts(2488, 1500, 1, "Other", { bid = 700 })
    OpenAH(w)
    w.Search(2488)
    env.C_AuctionHouse.PlaceBid(theirs.id, 700)
    w.Run(3)
    H.eq(#w.server.bids, 1, "your bid is the highest")
    local before = #r.events
    w.OtherBuys(4242)
    w.MyExpires(4243)
    w.OtherBids(theirs.id, 800)
    w.Run(0.5)
    H.eq(w.fired.AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION, 3, "the AH's words")
    H.eq(#r.events, before + 2, "a sale and an expiry, not the outbid")
    local byKind = {}
    for i = before + 1, #r.events do
        local f = FM.Split(r.events[i], ",")
        byKind[f[3]] = f
    end
    local sold, expired = byKind.nsold, byKind.nexpired
    H.eq(table.concat({ sold[2], sold[3], sold[4], sold[5] }, ","), "Tester,nsold,Light Leather," .. B(4242),
        "the sale: the name and the ID")
    H.eq(sold[1], FM.Stamp(env.clock), "stamped now")
    H.eq(table.concat({ expired[4], expired[5] }, ","), "Silk Cloth," .. B(4243), "the expiry")
    -- by hand: texts the test AH does not write, a whole chat line with the item's link, one with a comma and without an ID
    before = #r.events
    w.Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", env.Enum.AuctionHouseNotification.AuctionSold,
        "A buyer has been found for your auction of |cffffffff|Hitem:2318::::::::|h[Light Leather]|h|r.", 4299)
    w.Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", env.Enum.AuctionHouseNotification.AuctionExpired,
        "Your auction of Silk Cloth, has expired.", nil)
    H.eq(#r.events, before + 2, "both logged")
    sold, expired = FM.Split(r.events[before + 1], ","), FM.Split(r.events[before + 2], ",")
    H.eq(table.concat({ sold[2], sold[3], sold[4], sold[5] }, ","), "Tester,nsold,Light Leather," .. B(4299),
        "the sale: the link's name and the ID")
    H.eq(expired[3], "nexpired", "the expiry")
    H.eq(expired[5] or "", "", "without an ID")
    -- at the AH the list of your auctions is read again a moment later
    w.Run(10)
    local asked = #w.Calls("QueryOwnedAuctions")
    w.OtherBuys(4244)
    w.OtherBuys(4245)
    w.Run(10)
    H.eq(w.fired.AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION, 7, "two more words")
    H.eq(#w.Calls("QueryOwnedAuctions") - asked, 1, "once for notifications of one moment")
end)

H.test("auctions: a variant's row is named with its \"of the ...\", a sold one too, also by the AH's notification (FRV-744)", function()
    local FM, env, r = Load()
    env.C_Item = env.C_Item or {}
    env.C_Item.GetItemInfo = function(item)
        if type(item) == "string" and item:find("^item:2488:.*:1:12726$") then return "Short Sword of the Owl" end
    end
    FM.dataVersion = 0
    FM.MarkVariants(SWORD)
    r.owned.Tester = { t = FM.Now() - 60, v = 2, bonus = B(1) .. "=12726," .. B(2) .. "=12726",
        list = B(1) .. ":" .. SWORD .. ":1:" .. B(1500) .. ":a:" .. B(80000) .. "," .. B(2) .. ":" .. SWORD .. ":1:" .. B(1500) .. ":s:" .. B(3000)
            .. "," .. B(3) .. ":" .. SWORD .. ":1:" .. B(1500) .. ":a:" .. B(80000) }
    local byAid = ByAid(FM)
    H.same({ byAid[B(1)].name, byAid[B(2)].name, byAid[B(3)].name }, { "Short Sword of the Owl", "Short Sword of the Owl", nil },
        "running and sold; not told: the item's name")
    local item = FM.AUCTIONS_COLUMNS[1]
    H.eq(item.text(byAid[B(1)]):find("Short Sword of the Owl", 1, true) ~= nil, true, "the Item cell")
    r.events = {}
    Note(r, "nsold", 0, "Short Sword of the Bear", 3)
    H.eq(ByAid(FM)[B(3)].name, "Short Sword of the Bear", "the AH's notification names it")
end)

H.test("ledger: a read keeps the \"of the ...\" of each running auction whose link was loaded", function()
    local FM, _, r, w = Load(true)
    w.MyAuction(2488, 1500, 1, 24, { id = 31, variant = OWL })
    w.MyAuction(2488, 1500, 1, 24, { id = 32, variant = BEAR, link = (w.Link(2488, BEAR):gsub("%[.-%]", "[]")) }) -- not loaded yet
    w.MyAuction(2318, 50, 5, 24, { id = 33 })
    w.MyAuction(2488, 1500, 1, 24, { id = 34, variant = OWL, left = 3000, sold = true })
    OpenAH(w)
    H.eq(r.owned.Tester.bonus, B(31) .. "=12726," .. B(33) .. "=," .. B(34) .. "=12726",
        "the Owls', the sold one's too (its name, FRV-744), and the leather's none; not the unloaded")
    FM.dataVersion = FM.dataVersion or 0
    FM.MarkVariants(SWORD)
    local byAid = ByAid(FM)
    H.eq(byAid[B(31)].bonus, "12726", "the row's variant")
    H.eq(byAid[B(32)].bonus, nil, "not known")
    -- the keys the AH lists your auctions under are learned for Undercut scan's search (FRV-758)
    local learned = {}
    FM.LearnItemKey = function(itemKey) learned[itemKey.itemID .. ":" .. itemKey.itemLevel] = true end
    w.MyAuction(19043, 1500, 1, 24, { id = 35, link = "" }) -- (without a link its key alone tells the item)
    w.Owned()
    w.Run(1)
    H.eq(learned["19043:61"], true, "its own key")
    H.eq(r.owned.Tester.list:find(B(35) .. ":19043:", 1, true) ~= nil, true, "listed")
end)

H.test("auctions: an item with \"of the ...\" variants is judged on your auction's variant only", function()
    local FM, env, r = Load()
    r.last.t = env.clock - 240
    Post(r, 60, SWORD, 1, 1500, "3", "i", 2)
    Read(env, r, 30, { { 2, SWORD, 1, 1500, "a", 80000 } })
    FM.dataVersion = FM.dataVersion or 0
    FM.MarkVariants(SWORD)
    Snapshot(r, SWORD, { { 900, 1 } })
    -- the read did not tell its variant: not judged
    local sword = RowsOf(FM, SWORD)[1]
    H.eq(sword.variants, true, "marked")
    H.eq(sword.undercut, nil, "not told")
    H.eq(Plain(Col(FM, "Undercut").text(sword)), "?", "Undercut ?")
    H.eq(Plain(Col(FM, "Ahead").text(sword)), "?", "Ahead ?")
    local tip = Tip()
    FM.AuctionsTooltipLines(tip, sword)
    H.eq(Has(tip, "it is judged on its own variant"), true, "the tooltip says why")
    -- the read tells it (of the Owl, bonus 12726); the snapshot: another variant at 9s under you, the Owl's cheapest
    -- at 14s of 3 auctions
    r.owned.Tester.bonus = B(2) .. "=12726"
    r.last.gear = { [SWORD] = table.concat({ ":1:12751=" .. B(900) .. ":" .. B(1) .. ":3",
        ":1:12726=" .. B(1400) .. ":" .. B(3) .. ":3" }, ";") }
    sword = RowsOf(FM, SWORD)[1]
    H.eq(sword.undercut, true, "an Owl under yours")
    H.eq(sword.ahead, 1, "its cheapest")
    H.eq(sword.lowest, 1400, "Lowest of the Owls")
    H.eq(Plain(Col(FM, "Ahead").text(sword)), "1+ (1+)", "more Owls may lie under yours")
    tip = Tip()
    FM.AuctionsTooltipLines(tip, sword)
    H.eq(Has(tip, "Of the listings of this auction's \"of the ...\" only"), true, "the tooltip names the variant")
    H.eq(Has(tip, "Repost at"), false, "no repost price: the item's prices mix its variants")
    H.eq(Has(tip, "Sells in"), false, "nor Sells in")
    local _, info = FM.AuctionsRows()
    H.eq(info.undercut, 1, "counted undercut")
    -- only another variant under yours: not undercut
    r.last.gear[SWORD] = ":1:12751=" .. B(900) .. ":" .. B(1) .. ":3"
    sword = RowsOf(FM, SWORD)[1]
    H.eq(sword.undercut, false, "the 9s sword is another variant")
    H.eq(sword.lowest, nil, "no Owl listed")
    -- listings whose variant was not read lie under yours: not known
    r.last.gear[SWORD] = r.last.gear[SWORD] .. ";=" .. B(1000) .. ":" .. B(2) .. ":3"
    sword = RowsOf(FM, SWORD)[1]
    H.eq(sword.undercut, nil, "an unread one under yours")
    tip = Tip()
    FM.AuctionsTooltipLines(tip, sword)
    H.eq(Has(tip, "whose \"of the ...\" is not known yet are under your price"), true, "the tooltip says so")
    -- a search of the item newer than the snapshot: its listings per variant
    FM.live = { [SWORD] = { t = env.clock - 60, ladder = { { 800, 1 }, { 1450, 2 } }, kind = "i",
        bonus = { ["12726"] = { { 1450, 2 } }, ["12751"] = { { 800, 1 } } }, unread = {} } }
    sword = RowsOf(FM, SWORD)[1]
    H.eq(sword.view.source, "search", "from the search")
    H.eq(sword.ahead, 2, "two Owls under yours")
    H.eq(sword.aheadAuctions, 2, "in two auctions")
    H.eq(sword.aheadPlus, nil, "a search tells them all")
    H.eq(sword.lowest, 1450, "the cheapest Owl")
end)

H.test("auctions: a variant in the Battle.net feed's snapshot: your own auctions, which it counts too, are no competitors (FRV-911)", function()
    local OWL = "12726"
    -- a world with the snapshot 4 minutes ago: the Owl's cheapest and its number of auctions
    local function World()
        local FM, env, r = Load()
        FM.dataVersion = FM.dataVersion or 0
        FM.MarkVariants(SWORD)
        local w = { FM = FM, env = env, r = r }
        -- a character's read minutes ago: { aid, buyout } each, all Owls
        function w.Own(char, ago, ...)
            local list, bonus = {}, {}
            for _, a in ipairs({ ... }) do
                list[#list + 1] = table.concat({ B(a[1]), SWORD, B(1), B(a[2]), "a", B(80000) }, ":")
                bonus[#bonus + 1] = B(a[1]) .. "=" .. (a[3] or OWL)
            end
            r.owned[char] = { t = env.clock - ago * 60, list = table.concat(list, ","), v = 2, bonus = table.concat(bonus, ",") }
        end
        function w.Seen(source, min, n, more)
            r.last = { t = env.clock - 240, fp = {}, source = source,
                gear = { [SWORD] = ":1:" .. OWL .. "=" .. B(min) .. ":" .. B(n) .. ":3" .. (more or "") } }
        end
        -- Undercut, Ahead as shown, tied, Lowest and whether Cancel undercut takes it, of an auction
        function w.Row(aid)
            local row = ByAid(FM)[B(aid)]
            return { tostring(row.undercut), Plain(Col(FM, "Ahead").text(row)), tostring(row.tied), tostring(row.lowest), FM.AuctionsUndercut(row) }, row
        end
        return w
    end
    local w = World()
    Post(w.r, 60, SWORD, 1, 1500, "3", "i", 2)
    Post(w.r, 45, SWORD, 1, 1400, "3", "i", 1)
    w.Own("Tester", 30, { 1, 1400 }, { 2, 1500 })
    w.Seen("api", 1400, 2)
    H.same(w.Row(2), { "false", "0", "0", "nil", false }, "both are yours: nobody else lists an Owl")
    H.same(w.Row(1), { "false", "0", "0", "nil", false }, "nor for the cheaper one")
    -- one more than yours: somebody else's, at your cheapest price or above it
    w.Seen("api", 1400, 3)
    H.same(w.Row(1), { "nil", "0+", "1", "1400", false }, "at the price of the cheaper one at the most: it may sell first")
    local says, row = w.Row(2)
    H.same(says, { "nil", "?", "nil", "nil", false }, "the dearer one: not known, never undercut")
    local tip = Tip()
    w.FM.AuctionsTooltipLines(tip, row)
    H.eq(Has(tip, "whether others are under this one is not known"), true, "the tooltip says why")
    -- somebody else's is the cheapest: undercut, and yours in the count are no "+"
    w.Seen("api", 1300, 3)
    H.same(w.Row(2), { "true", "1 (1)", "0", "1300", true }, "the 13s one alone: the other two are yours")
    w.Seen("api", 1300, 4)
    H.same(w.Row(2), { "true", "1+ (1+)", "0", "1300", true }, "one more somewhere")
    -- the same numbers of a deep scan and of another AddOn's scan are others' alone, as before
    for _, source in ipairs({ "deep", "rep" }) do
        w.Seen(source, 1400, 2)
        H.same(w.Row(2), { "true", "1+ (1+)", "0", "1400", true }, source .. ": yours are not in it")
    end
    -- a second context of the variant with somebody else's 14s 50c
    w.Seen("api", 1400, 2, ";2:1:" .. OWL .. "=" .. B(1450) .. ":" .. B(1) .. ":3")
    H.same(w.Row(2), { "true", "1 (1)", "0", "1450", true }, "that one is under yours")

    -- the cheaper one another character's; one of another variant of yours at that price does not count
    w = World()
    Post(w.r, 60, SWORD, 1, 1500, "3", "i", 2)
    w.Own("Tester", 30, { 2, 1500 })
    w.Own("Alt", 40, { 1, 1400 })
    w.Seen("api", 1400, 2)
    H.same(w.Row(2), { "false", "0", "0", "nil", false }, "your alt's")
    w = World()
    Post(w.r, 60, SWORD, 1, 1500, "3", "i", 2)
    w.Own("Tester", 30, { 2, 1500 }, { 1, 1400, "12751" })
    w.Seen("api", 1400, 2)
    H.same(w.Row(2), { "true", "1 (1)", "0", "1400", true }, "yours at 14s is of another variant")

    -- cancelled after the snapshot: it is still in there; posted after it: it is not
    w = World()
    Post(w.r, 60, SWORD, 1, 1500, "3", "i", 2)
    Post(w.r, 45, SWORD, 1, 1400, "3", "i", 1)
    w.Own("Tester", 30, { 1, 1400 }, { 2, 1500 })
    w.Seen("api", 1400, 2)
    w.Row(2)
    w.Own("Tester", 0, { 2, 1500 })
    H.same(w.Row(2), { "false", "0", "0", "nil", false }, "the 14s one you just cancelled is no competitor")
    w = World()
    Post(w.r, 60, SWORD, 1, 1500, "3", "i", 2)
    Post(w.r, 2, SWORD, 1, 1400, "3", "i", 3)
    w.Own("Tester", 1, { 2, 1500 }, { 3, 1400 })
    w.Seen("api", 1400, 2)
    H.same(w.Row(2), { "true", "1 (1)", "0", "1400", true }, "somebody's 14s was there before you matched it")

    -- the 14s one ended after the snapshot, before the login that imported it: no read of this session ever showed it
    local UNKNOWN, YES = { "nil", "?", "nil", "nil", false }, { "true", "1 (1)", "0", "1400", true }
    local function Ended(kind, ago, char, aid)
        w = World()
        Post(w.r, 60, SWORD, 1, 1500, "3", "i", 2)
        w.Own("Tester", 1, { 2, 1500 })
        w.Seen("api", 1400, 2)
        w.r.events[#w.r.events + 1] = table.concat({ Ago(ago), char or "Tester", kind, SWORD, B(1), B(1400), B(aid or 1), Ago(70) }, ",")
        -- a mail's line carries the time it was sent
        w.r.events[#w.r.events + 1] = table.concat({ Ago(200), "Tester", "mcancelled", "Short Sword" }, ",")
        return w.Row(2)
    end
    for _, kind in ipairs({ "ocancel", "osold", "ogone" }) do H.same(Ended(kind, 3), UNKNOWN, kind .. ": may be yours") end
    H.same(Ended("ocancel", 3, "Alt"), UNKNOWN, "another character's")
    H.same(Ended("ocancel", 4), UNKNOWN, "in the snapshot's own minute")
    says, row = w.Row(2)
    tip = Tip()
    w.FM.AuctionsTooltipLines(tip, row)
    H.eq(Has(tip, "as an auction of yours that has ended since"), true, "the tooltip says why")
    H.same(Ended("ocancel", 5), YES, "it ended before the snapshot: the 14s one is somebody's")
    Ended("ocancel", 2, nil, 5)
    Post(w.r, 3, SWORD, 1, 1400, "3", "i", 5)
    H.same(w.Row(2), YES, "posted and cancelled after the snapshot: not in it")
    Ended("ocancel", 3)
    w.Seen("api", 1300, 3)
    H.same(w.Row(2), { "true", "1+ (1+)", "0", "1300", true }, "somebody's 13s is under yours")
end)

-- A search's answer seconds ago as scan/Search.lua keeps it (FM.live, FM.livePartial with upTo): the listings one by one,
-- { unit, auction ID, own, units, bonus } each, cheapest first; kind "i" (sold per auction) or "c"
local function Search(FM, env, key, kind, ago, rows, upTo)
    local part = upTo ~= nil -- (false: a first batch not sorted by price)
    local e = { t = env.clock - ago, kind = kind, list = {}, ladder = {}, bids = {}, partial = part or nil, upTo = upTo or nil }
    local byBonus
    for _, a in ipairs(rows) do
        local qty = a[4] or 1
        e.list[#e.list + 1] = { unit = a[1], qty = qty, own = a[3] or nil, bonus = a[5], [a[3] and "ownID" or "auctionID"] = a[2] }
        if a[5] then byBonus = byBonus or {} end
        if not a[3] then
            local ladder = e.ladder
            if a[5] then
                byBonus[a[5]] = byBonus[a[5]] or {}
                ladder = byBonus[a[5]]
            end
            local last = ladder[#ladder]
            if last and last[1] == a[1] then last[2] = last[2] + qty else ladder[#ladder + 1] = { a[1], qty } end
        end
    end
    if byBonus then e.bonus, e.unread = byBonus, {} end
    FM.live, FM.livePartial = {}, {}
    FM[part and "livePartial" or "live"][key] = e
end

-- Undercut and Ahead as shown, of the running auctions with these IDs
local function Shown(FM, ...)
    local out, byAid = {}, ByAid(FM)
    for i, aid in ipairs({ ... }) do
        local row = byAid[B(aid)]
        out[i] = Plain(Col(FM, "Undercut").text(row)) .. " " .. Plain(Col(FM, "Ahead").text(row))
    end
    return table.concat(out, ", ")
end

local function TipOf(FM, aid)
    local tip = Tip()
    FM.AuctionsTooltipLines(tip, ByAid(FM)[B(aid)])
    return tip
end

H.test("auctions: Ahead counts others at your price that the AH sells first, each auction of yours by its own place (FRV-1005)", function()
    local FM, env, r = Load()
    local P = 498998 -- 49g 89s 98c, the ticket's list
    for _, aid in ipairs({ 107, 105, 103 }) do Post(r, 60, SWORD, 1, P, "3", "i", aid) end
    Read(env, r, 1, { { 107, SWORD, 1, P, "a", 80000 }, { 105, SWORD, 1, P, "a", 80000 }, { 103, SWORD, 1, P, "a", 80000 } })
    -- the AH's list: the newest first at one price
    local list = { { P, 107, true }, { P, 106 }, { P, 105, true }, { P, 104 }, { P, 103, true }, { P, 102 }, { P, 101 },
        { 498999, 99 }, { 590000, 98 }, { 659999, 97 } }
    Search(FM, env, SWORD, "i", 60, list)
    H.eq(Shown(FM, 107, 105, 103), "No 0, Yes 1 (1), Yes 2 (2)", "nobody cheaper: each by its place in the list")
    local row = ByAid(FM)[B(105)]
    H.same({ row.cheaper, row.tiedBefore, row.tiedBehind, row.tiedUnknown }, { 0, 1, 3, 0 }, "the parts of the second one")
    H.eq(Has(TipOf(FM, 105), "At your price:  1 was listed after yours and sells first, 3 sell after yours"), true, "its tooltip tells them apart")
    H.eq(Has(TipOf(FM, 107), "At your price:  4 sell after yours"), true, "the first one's")
    -- one more, a copper cheaper
    table.insert(list, 1, { P - 1, 90 })
    Search(FM, env, SWORD, "i", 60, list)
    H.eq(Shown(FM, 107, 105, 103), "Yes 1 (1), Yes 2 (2), Yes 3 (3)", "undercut, and one more ahead of each")
    local tip = TipOf(FM, 103)
    H.eq(Has(tip, "Under your price:  1 unit of others"), true, "the tooltip: under the price")
    H.eq(Has(tip, "At your price:  2 were listed after yours and sell first, 2 sell after yours"), true, "and at it")
    -- a snapshot has no auction IDs: what is known with a "+"
    FM.live = {}
    r.last.t = env.clock - 60
    Snapshot(r, SWORD, { { P, 4 }, { 590000, 1 } }, { { P, 3 } })
    H.eq(Shown(FM, 107, 103), "? 0+, ? 0+", "never a plain 0, never a No")
    H.eq(Has(TipOf(FM, 107), "At your price:  4 whose order is not known (the Undercut scan at the AH tells)"), true, "the tooltip says so")
    H.eq(Plain(Col(FM, "Lowest").text(ByAid(FM)[B(107)])), Plain(FM.FormatMoney(P)), "Lowest is known")
    Snapshot(r, SWORD, { { 590000, 1 } }, { { P, 3 } })
    H.eq(Shown(FM, 107), "No 0", "nobody at the price: 0")
end)

H.test("auctions: somebody at exactly your price who listed after you is an undercut, one who listed before you is none (FRV-1142)", function()
    local FM, env, r = Load()
    local P = 499090 -- 49g 90s 90c, the ticket's list
    local own, list = {}, {}
    r.last = nil
    for i, aid in ipairs({ 208, 206, 204, 202, 201 }) do
        Post(r, 60, SWORD, 1, P, "3", "i", aid)
        own[i] = { aid, SWORD, 1, P, "a", 80000 }
    end
    Read(env, r, 1, own)
    for _, e in ipairs({ { 208, true }, { 207 }, { 206, true }, { 205 }, { 204, true }, { 203 }, { 202, true }, { 201, true } }) do
        list[#list + 1] = { P, e[1], e[2] }
    end
    Search(FM, env, SWORD, "i", 60, list)
    H.eq(Shown(FM, 208, 206, 204, 202, 201), "No 0, Yes 1 (1), Yes 2 (2), Yes 3 (3), Yes 3 (3)", "his, other, his, other, ...")
    local _, info = FM.AuctionsRows()
    H.eq(info.undercut, 4, "the footer's four")
    local n = 0
    for _, row in ipairs((FM.AuctionsRows())) do n = n + (FM.AuctionsUndercut(row) and 1 or 0) end
    H.eq(n, 4, "Cancel undercut takes the same four")
    local sort = Col(FM, "Undercut").sort
    H.same({ sort(ByAid(FM)[B(206)]), sort(ByAid(FM)[B(208)]) }, { 2, 0 }, "sorted as a Yes and a No")
    H.eq(Has(TipOf(FM, 204), "At your price:  2 were listed after yours and sell first, 1 sells after yours"), true, "the tooltip says which kind it is")
    -- the Yes is kept as every other one: past 5 minutes grey with its age; the No is not
    Search(FM, env, SWORD, "i", 301, list)
    H.eq(Shown(FM, 208, 206), "? ?, Yes 5m 1 (1)", "past 5 minutes")
    Search(FM, env, SWORD, "i", 61 * 60, list)
    H.eq(Shown(FM, 206), "Yes 1h 1 (1)", "past an hour")
    H.same({ ByAid(FM)[B(206)].old ~= nil, FM.AuctionsUndercut(ByAid(FM)[B(206)]) }, { true, false }, "grey, and left alone")
    -- a first batch that ends at the price before the auction, with none of others at it: they may follow
    Search(FM, env, SWORD, "i", 60, { { P, 208, true }, { P, 206, true } }, P)
    H.eq(Shown(FM, 208, 204), "No 0, ? 0+", "the one it lists, the one it does not reach")
    H.eq(Has(TipOf(FM, 204), "it ends before this auction: others may sell first"), true, "the tooltip says why")
    H.eq(ByAid(FM)[B(204)].untold, true, "and that no scan tells more")
    -- one that ends under the price with your own listings alone
    Search(FM, env, SWORD, "i", 60, { { P - 5, 209, true } }, P - 5)
    H.eq(Shown(FM, 204), "? 0+", "others may follow under the price too")
end)

H.test("auctions: others at your price: gear by its variant, rows of several auctions, a first batch (FRV-1005)", function()
    local FM, env, r = Load()
    local P, OWL, BEAR = 1500, "12726", "12751"
    Post(r, 60, SWORD, 1, P, "3", "i", 105)
    Read(env, r, 1, { { 105, SWORD, 1, P, "a", 80000 } })
    -- a row of three of somebody else has one ID: all of it is where the row stands
    Search(FM, env, SWORD, "i", 60, { { P, 109, nil, 3 }, { P, 105, true }, { P, 101, nil, 2 } })
    H.eq(Shown(FM, 105), "Yes 3 (3)", "the row of three before yours, the row of two after")
    -- a row that holds yours and somebody else's: which of them is first is not told, nor whether the auction is in it
    Search(FM, env, SWORD, "i", 60, { { P, 109 }, { P, nil }, { P, 107, true, 2 } })
    H.eq(Shown(FM, 105), "Yes 1+ (1+)", "one before it, one not known")
    Search(FM, env, SWORD, "i", 60, { { P, nil }, { P, 107, true, 2 } })
    H.eq(Shown(FM, 105), "? 0+", "none known before it, one not known")
    -- the first batch of a longer answer ends at the price without the auction: more may be before it
    Search(FM, env, SWORD, "i", 60, { { 1400, 80 }, { P, 109 } }, P)
    H.eq(Shown(FM, 105), "Yes 2+ (2+)", "at least the two shown")
    Search(FM, env, SWORD, "i", 60, { { 1400, 80 }, { P, 109 }, { P, 105, true } }, P)
    H.eq(Shown(FM, 105), "Yes 2 (2)", "a batch that lists the auction holds all before it")
    -- a first batch sorted by something else (Blizzard's Buy page: Buyout falling) may lack the cheapest: the last full answer
    -- tells, without one nothing does
    Search(FM, env, SWORD, "i", 200, { { 1400, 80 }, { P, 109 }, { P, 105, true }, { 2000, 91 } })
    local full = FM.live
    Search(FM, env, SWORD, "i", 60, { { P, 105, true }, { 1800, 90 }, { 2000, 91 } }, false)
    r.last.t = env.clock - 7200
    H.eq(Shown(FM, 105), "? ?", "no plain No and 0")
    H.eq(not FM.AuctionsUndercut(ByAid(FM)[B(105)]), true, "Cancel undercut does not take it")
    FM.live = full
    H.eq(Shown(FM, 105), "Yes 2 (2)", "by the full answer before it")
    Search(FM, env, SWORD, "i", 60, { { P, 109 }, { P, 105, true } }, false)
    H.eq(Shown(FM, 105), "Yes 1 (1)", "a batch of one price is taken as sorted by it")
    -- gear: only its own variant counts
    FM.dataVersion = FM.dataVersion or 0
    FM.MarkVariants(SWORD)
    r.owned.Tester.bonus = B(105) .. "=" .. OWL
    Search(FM, env, SWORD, "i", 60, { { 900, 80, nil, 1, BEAR }, { P, 109, nil, 1, BEAR }, { P, 108, nil, 1, OWL }, { P, 105, true, 1, OWL },
        { P, 104, nil, 1, BEAR }, { P, 103, nil, 1, OWL } })
    H.eq(Shown(FM, 105), "Yes 1 (1)", "the Owl before it; the Bears are another item")
    H.eq(ByAid(FM)[B(105)].tiedBehind, 1, "the Owl after it")
    -- one at its price whose variant is not known
    FM.live[SWORD].unread = { { P, 1 } }
    H.eq(Shown(FM, 105), "Yes 1+ (1+)", "may be an Owl")
    -- one under its price whose variant is not known: the Owl listed after yours sells first either way (review round 1 of PR 455)
    FM.live[SWORD].unread = { { 900, 1 } }
    H.eq(Shown(FM, 105), "Yes 1+ (1+)", "the Owl before it is known")
    H.eq(FM.AuctionsUndercut(ByAid(FM)[B(105)]), true, "Cancel undercut takes it")
    Search(FM, env, SWORD, "i", 60, { { P, 105, true, 1, OWL }, { P, 103, nil, 1, OWL } })
    FM.live[SWORD].unread = { { 900, 1 } }
    H.eq(Shown(FM, 105), "? ?", "with only an older Owl at the price it is not told")
    -- a Bear alone before it
    Search(FM, env, SWORD, "i", 60, { { P, 109, nil, 1, BEAR }, { P, 105, true, 1, OWL }, { P, 103, nil, 1, OWL } })
    H.eq(Shown(FM, 105), "No 0", "another variant at its price is no undercut")
end)

H.test("auctions: a stackable good at your price: one row per price, its order not told (FRV-1005)", function()
    local FM, env, r = Load()
    Post(r, 60, LEATHER, 20, 50, "3", "c", 1)
    Read(env, r, 1, { { 1, LEATHER, 20, 50, "a", 3600 } })
    Search(FM, env, LEATHER, "c", 60, { { 48, nil, nil, 5 }, { 50, nil, nil, 100 }, { 50, nil, true, 20 }, { 60, nil, nil, 9 } })
    H.eq(Shown(FM, 1), "Yes 5+", "5 under it, 100 at it")
    H.eq(Has(TipOf(FM, 1), "At your price:  100 whose order is not known (the AH does not tell it)"), true, "the tooltip says so")
    -- Sells in follows: in time only when also with those at the price first
    FM.SoldRate = function() return 600 end -- 50 an hour
    H.eq(ByAid(FM)[B(1)].inTime, nil, "25 units in time, 125 not: not known")
    H.eq(Has(TipOf(FM, 1), "for 25+ units at 600 per 12h"), true, "at least 25")
    FM.SoldRate = function() return 6000 end
    H.eq(ByAid(FM)[B(1)].inTime, true, "125 in time too")
    FM.SoldRate = function() return 60 end
    H.eq(ByAid(FM)[B(1)].inTime, false, "25 not in time")
    -- nobody cheaper: the AH never tells who sells first at the price (FRV-1142)
    local others = { { 50, nil, nil, 100 }, { 50, nil, true, 20 }, { 60, nil, nil, 9 } }
    r.last = nil
    Search(FM, env, LEATHER, "c", 60, others)
    H.eq(Shown(FM, 1), "? 0+", "not known")
    local row = ByAid(FM)[B(1)]
    H.same({ row.untold, FM.AuctionsUndercut(row) }, { true, false }, "no scan tells it, Cancel undercut leaves it alone")
    H.eq(Has(TipOf(FM, 1), "At your price:  100 whose order is not known (the AH does not tell it)"), true, "how many")
    Search(FM, env, LEATHER, "c", 12 * 60, others)
    H.eq(Has(TipOf(FM, 1), "Nobody cheaper 12 min ago (your search of the item at the AH), 100 at your price whose order was not known"), true, "later")
    H.eq(Has(TipOf(FM, 1), "The Undercut scan at the AH tells whether somebody is cheaper now."), true, "and no more than that")
    -- a deep scan of it: the Undercut scan could not tell either
    FM.live = {}
    r.last = { t = env.clock - 60, fp = {} }
    Snapshot(r, LEATHER, { { 50, 100 } })
    H.eq(Shown(FM, 1), "? 0+", "a deep scan")
    H.eq(Has(TipOf(FM, 1), "100 whose order is not known (the AH does not tell it)"), true, "promises no scan")
end)

H.test("auctions: ? until a view is known to hold the auction: a search by its ID, others from the minute after the post (FRV-1016)", function()
    local FM, env, r = Load()
    local function World(postAgo)
        FM, env, r = Load()
        r.last = nil
        for _, aid in ipairs({ 201, 202 }) do Post(r, postAgo, SWORD, 1, 1500, "3", "i", aid) end
        Read(env, r, 0, { { 201, SWORD, 1, 1500, "a", 80000 }, { 202, SWORD, 1, 1500, "a", 80000 } })
    end
    -- posted at 13:42:40 (its stamp 13:42), searched at 13:42:10
    World(1)
    Search(FM, env, SWORD, "i", 50, { { 1400, 90 }, { 1600, 80 } })
    H.eq(Shown(FM, 201, 202), "? ?, ? ?", "a search that does not list them")
    H.eq(Has(TipOf(FM, 201), "does not list this auction"), true, "the tooltip says why")
    local row = ByAid(FM)[B(201)]
    H.same({ row.lowest or "none", row.sellsIn or "none", FM.AuctionsUndercut(row) }, { "none", "none", false },
        "no Lowest, no Sells in, and Cancel undercut leaves it alone")
    -- the next search, still in that minute, lists them: known at once
    Search(FM, env, SWORD, "i", 5, { { 1400, 90 }, { 1500, 202, true }, { 1500, 201, true }, { 1600, 80 } })
    H.eq(Shown(FM, 201, 202), "Yes 1 (1), Yes 1 (1)", "a cheaper one: Yes")
    H.eq(FM.AuctionsUndercut(ByAid(FM)[B(201)]), true, "Cancel undercut takes it")
    Search(FM, env, SWORD, "i", 5, { { 1500, 202, true }, { 1500, 201, true }, { 1600, 80 } })
    H.eq(Shown(FM, 201, 202), "No 0, No 0", "none: No")
    -- an answer that lists one of them only: the other sold since the read, or came later
    Search(FM, env, SWORD, "i", 5, { { 1500, 201, true }, { 1600, 80 } })
    H.eq(Shown(FM, 201, 202), "No 0, ? ?", "each by its own ID")
    -- a later search does not list it either: posted long before, still not in the answer
    World(30)
    Search(FM, env, SWORD, "i", 5, { { 1400, 90 } })
    H.eq(Shown(FM, 201), "? ?", "a full answer without it says nothing of it")
    -- a snapshot has no IDs: not in the post's own minute, from the next one on
    World(1)
    r.last = { t = env.clock - 50, fp = {} }
    Snapshot(r, SWORD, { { 1400, 1 } })
    H.eq(Shown(FM, 201), "? ?", "the same minute")
    H.eq(Has(TipOf(FM, 201), "is of the minute this auction was posted in"), true, "the tooltip says so")
    r.last.t = env.clock - 61
    H.eq(Shown(FM, 201), "? ?", "the minute before")
    H.eq(Has(TipOf(FM, 201), "is older than this auction"), true, "older")
    r.last.t = env.clock
    H.eq(Shown(FM, 201), "Yes 1 (1)", "the next minute")
    -- a first batch that ends under your price in the post's minute cannot tell either
    World(1)
    Search(FM, env, SWORD, "i", 50, { { 1400, 90 } }, 1400)
    H.eq(Shown(FM, 201), "? ?", "a first batch of the same minute")
    -- a stackable good: an answer with all of your units at the price is known to hold the auction
    FM, env, r = Load()
    r.last = nil
    Post(r, 1, LEATHER, 20, 50, "3", "c", 1)
    Post(r, 60, LEATHER, 10, 50, "3", "c", 2)
    Read(env, r, 0, { { 1, LEATHER, 20, 50, "a", 80000 }, { 2, LEATHER, 10, 50, "a", 80000 } })
    Search(FM, env, LEATHER, "c", 50, { { 48, nil, nil, 5 }, { 50, nil, true, 10 } })
    H.eq(Shown(FM, 1, 2), "? ?, Yes 5", "10 of your 30: the older auction only")
    Search(FM, env, LEATHER, "c", 50, { { 48, nil, nil, 5 }, { 50, nil, true, 30 } })
    H.eq(Shown(FM, 1, 2), "Yes 5, Yes 5", "all 30: both")
end)

H.test("auctions: nobody before yours is good for 5 minutes, then ? and what it was in the tooltip; a Yes stays (FRV-1016)", function()
    local FM, env, r = Load()
    r.last = nil
    Post(r, 120, SWORD, 1, 1500, "3", "i", 201)
    Read(env, r, 1, { { 201, SWORD, 1, 1500, "a", 80000 } })
    FM.SoldRate = function() return 6 end
    local none = { { 1500, 201, true }, { 1500, 200 }, { 1600, 80 } }
    Search(FM, env, SWORD, "i", 300, none)
    local row = ByAid(FM)[B(201)]
    H.eq(Shown(FM, 201), "No 0", "5 minutes old: still told")
    H.eq(row.lowest, 1500, "with Lowest")
    H.eq(row.sellsIn ~= nil, true, "and Sells in")
    Search(FM, env, SWORD, "i", 301, none)
    H.eq(Shown(FM, 201), "? ?", "older: ?")
    row = ByAid(FM)[B(201)]
    H.same({ Plain(Col(FM, "Lowest").text(row)), row.sellsIn or "none" }, { "?", "none" }, "Lowest and Sells in too")
    Search(FM, env, SWORD, "i", 12 * 60, none)
    H.eq(Has(TipOf(FM, 201), "Not undercut 12 min ago (your search of the item at the AH): others may have posted since."), true, "the tooltip says what it was")
    local cheaper = { { 1400, 90 }, { 1500, 201, true } }
    Search(FM, env, SWORD, "i", 12 * 60, cheaper)
    H.eq(Shown(FM, 201), "Yes 12m 1 (1)", "a Yes stays, with its age")
    H.eq(FM.AuctionsUndercut(ByAid(FM)[B(201)]), false, "but Cancel undercut leaves it alone (FRV-1040)")
    Search(FM, env, SWORD, "i", 300, cheaper)
    H.eq(Shown(FM, 201), "Yes 1 (1)", "5 minutes old: a Yes like any other")
    H.eq(FM.AuctionsUndercut(ByAid(FM)[B(201)]), true, "which Cancel undercut takes")
end)

H.test("auctions: the tooltip of a running auction without any full view of the AH says so", function()
    local FM, env, r = Load()
    r.last = nil -- no deep scan, no feed snapshot, no search
    Post(r, 60, LEATHER, 20, 50, "3", "c", 1)
    Read(env, r, 30, { { 1, LEATHER, 20, 50, "a", 80000 } })
    local leather = RowsOf(FM, LEATHER)[1]
    H.eq(leather.undercut, nil, "no view: not known")
    local tip = Tip()
    local ok, err = pcall(FM.AuctionsTooltipLines, tip, leather)
    H.eq(ok, true, "the tooltip draws without a view (" .. tostring(err) .. ")")
    H.eq(Has(tip, "No full view of the AH yet. A deep scan or the Undercut scan at the AH tells."), true, "and says why")
end)

H.test("auctions: the footer counts running, undercut, sold and expired", function()
    local FM, env, r = Load()
    Mailbox(env, r, 120)
    Post(r, 60, LEATHER, 20, 50, "3", "c", 1)
    Read(env, r, 30, { { 1, LEATHER, 20, 50, "a", 80000 }, { 5, CLOTH, 2, 90, "s", 1200 } })
    Snapshot(r, LEATHER, { { 40, 1 } })
    Post(r, 26 * 60, SWORD, 1, 1500, "3", "c", 6) -- ended 2 hours ago, the read 30 minutes ago no longer had it
    Note(r, "nexpired", 100, "Short Sword", 6)
    FM.AuctionsTabRows()
    H.eq(Plain(FM.AuctionsFooterNote()), "  ·  1 running (20 units), 1 undercut, 1 sold, 1 expired, read 30m ago, your deep scan 10m ago",
        "the footer, never cut short (FRV-27)")
end)

H.test("auctions: a row keeps its id when a post or a read comes, a full search redraws only for an item you have running", function()
    local FM, env, r = Load()
    Post(r, 60, LEATHER, 20, 50, "3", "c", 1)
    Post(r, 60, SWORD, 1, 1500, "3", "i", 2)
    Read(env, r, 30, { { 1, LEATHER, 20, 50, "a", 80000 }, { 2, SWORD, 1, 1500, "a", 80000 } })
    local before, seen = {}, {}
    for _, row in ipairs((FM.AuctionsRows())) do before[row.aid] = row.id end
    -- a new post, a new read in another order, an item post of 2 since
    Post(r, 5, CLOTH, 4, 90, "3", "c", 3)
    Read(env, r, 2, { { 3, CLOTH, 4, 90, "a", 86000 }, { 2, SWORD, 1, 1500, "a", 80000 }, { 1, LEATHER, 20, 50, "a", 80000 } })
    Post(r, 1, SWORD, 2, 1400, "3", "i", 4)
    local n = 0
    for _, row in ipairs((FM.AuctionsRows())) do
        n = n + 1
        if before[row.aid] then H.eq(row.id, before[row.aid], "the same id for auction " .. row.aid) end
        H.eq(seen[row.id], nil, "ids are unique: " .. row.id)
        seen[row.id] = true
    end
    H.eq(n, 5, "five auctions")
    -- a full search redraws the tab only for an item of your running auctions
    local draws = 0
    FM.AHPageShown = function() return "auctions" end
    FM.AHPageView = function() return nil end
    FM.RefreshTable = function() draws = draws + 1 end
    FM.AuctionsTabRows()
    env.FlushTimers()
    draws = 0
    FM.AuctionsChanged("12345")
    env.FlushTimers()
    H.eq(draws, 0, "a search of another item: no redraw")
    FM.AuctionsChanged(LEATHER)
    env.FlushTimers()
    H.eq(draws, 1, "a search of your leather: redrawn")
    FM.AuctionsChanged()
    env.FlushTimers()
    H.eq(draws, 2, "a read or a post: redrawn")
end)

H.test("auctions: a line logged twice counts once, a gone line before a newer line of its auction is not listed", function()
    local FM, env, r = Load()
    Mailbox(env, r, 400)
    Read(env, r, 10, {})
    -- oldest first: a sword gone twice (the read between had it back), silk gone from a list that lacked it and sold
    -- later, leather sold and logged again by the read after one that lacked its row, then the same units sold again
    Event(r, "osold", 300, SWORD, 1, 1500, 24, 310)
    Event(r, "ogone", 200, CLOTH, 2, 90, 23, 210)
    Event(r, "osold", 150, SWORD, 1, 1500, 24, 160)
    Event(r, "osold", 100, LEATHER, 4, 50, 20, 110, true, 1, 60)
    Event(r, "osold", 100, CLOTH, 2, 90, 23, 110, true, 1, 70)
    Event(r, "osold", 80, LEATHER, 4, 50, 20, 90, true, 1, 59)
    Event(r, "osold", 40, LEATHER, 4, 50, 20, 50, true, 1, 15)
    local leather = RowsOf(FM, LEATHER)
    H.eq(#leather, 2, "two sales of the leather, not three")
    H.eq(leather[1].state, "sold", "sold")
    local cloth = RowsOf(FM, CLOTH)
    H.eq(#cloth, 1, "the silk once")
    H.eq(cloth[1].state, "sold", "sold, nothing of the list that lacked it")
    local swords = RowsOf(FM, SWORD)
    H.eq(#swords, 1, "the sword once")
    H.eq(swords[1].state, "sold", "Sold from its newest line")
    H.eq(swords[1].to, env.clock - 150 * 60, "the newest line's time")
    H.eq(swords[1].gone, nil, "not a flip pick's grey gone row")
    local _, info = FM.AuctionsRows()
    H.eq(info.sold, 4, "four sold rows")
    H.eq(info.soldMoney, 2 * 190 + 171 + 1425, "their money once each")
    -- (the leather's second sale: its money comes in 45 minutes... from its line, 15 minutes ago)
    H.eq(info.mailMoney, 2 * 190 + 171 + 1425, "all of it in the mailbox")
end)

H.test("auctions: Profit of units all on the AH from what they left your bags with (trade/Pool.lua)", function()
    local FM, env, r = Load()
    Post(r, 60, LEATHER, 20, 50, "3", "c", 1)
    Read(env, r, 30, { { 1, LEATHER, 20, 50, "a", 80000 } })
    H.eq(RowsOf(FM, LEATHER)[1].profit, nil, "no cost known")
    r.pool = { Tester = { t = env.clock - 86400, items = {}, wait = {}, out = { [LEATHER] = "20|600|" .. (env.clock - 3600) },
        crafts = {} } }
    local leather = RowsOf(FM, LEATHER)[1]
    H.eq(leather.cost, 30, "30c a unit as they left")
    H.eq(leather.profit, 950 - 600, "20 x 50c after the cut, less their 6s")
    -- another character's pool is not yours
    r.pool = { Other = r.pool.Tester }
    H.eq(RowsOf(FM, LEATHER)[1].profit, nil, "not from another character's units")
    -- looted units cost nothing (FRV-395): the auction's Profit is all it brings
    r.pool = { Tester = { t = env.clock - 86400, items = {}, wait = {}, crafts = {},
        out = { [LEATHER] = "20|0|" .. (env.clock - 3600) .. "|l:" .. (env.clock - 7200) .. ":20:0" } } }
    leather = RowsOf(FM, LEATHER)[1]
    H.same({ leather.cost, leather.profit }, { 0, 950 }, "looted only: Profit = 20 x 50c after the cut")
end)

H.test("auctions: the rest of an auction a list lacked is listed only with the AH's word of it", function()
    local FM, env, r = Load()
    Mailbox(env, r, 300)
    Read(env, r, 10, {})
    Post(r, 150, LEATHER, 20, 50, "1", "c", 30) -- 2h: ended 30 minutes ago
    -- an incomplete list lacked it (all 20 gone), the next read showed 5 of them sold and nothing of the other 15
    Event(r, "osold", 120, LEATHER, 20, 50, 30, 130)
    Event(r, "osold", 60, LEATHER, 5, 50, 30, 120, true, 1, 30)
    local states = States(FM, LEATHER)
    H.eq(states.sold, 5, "the 5 sold")
    H.eq(states.gone, nil, "the rest of 15: not known, not listed")
    H.eq(#RowsOf(FM, LEATHER), 1, "one row")
    -- the AH said it expired at its end
    Note(r, "nexpired", 30, "Light Leather", 30)
    states = States(FM, LEATHER)
    H.eq(states.exp, 15, "15 expired")
    H.eq(states.sold, 5, "5 sold")
end)

H.test("auctions: the rest of a part sale while the read that shows it is the newest, a part bought between reads", function()
    -- an incomplete list lacked the auction (all 20 gone), the newest read lists 5 of them sold
    local FM, env, r = Load()
    Mailbox(env, r, 300)
    Post(r, 150, LEATHER, 20, 50, "1", "c", 30) -- 2h: ended 30 minutes ago
    Event(r, "osold", 120, LEATHER, 20, 50, 30, 130)
    Event(r, "osold", 60, LEATHER, 5, 50, 30, 120, true, 1, 30)
    Read(env, r, 60, { { 30, LEATHER, 5, 50, "s", 1800 } })
    local states = States(FM, LEATHER)
    H.eq(states.sold, 5, "5 sold, from the read")
    H.eq(#RowsOf(FM, LEATHER), 1, "the rest of 15 not listed")
    -- a complete read with a fresh part sale: its sold row and the rest gone after its end, logged together
    local FM2, env2, r2 = Load()
    Mailbox(env2, r2, 300)
    Post(r2, 150, LEATHER, 20, 50, "1", "c", 31)
    Event(r2, "osold", 20, LEATHER, 5, 50, 31, 200, true, 1, 0)
    Event(r2, "ogone", 20, LEATHER, 15, 50, 31, 200)
    Read(env2, r2, 20, { { 31, LEATHER, 5, 50, "s", 1200 } })
    states = States(FM2, LEATHER)
    H.eq(states.sold, 5, "5 sold")
    H.eq(#RowsOf(FM2, LEATHER), 1, "the 15 gone after its end: not listed")
    Note(r2, "nexpired", 30, "Light Leather", 31)
    H.eq(States(FM2, LEATHER).exp, 15, "until the AH says they expired")
    -- posted after the read before (no row of it there), 5 sold, the rest ran out before the newest read: only the
    -- sold row was logged
    local FM3, env3, r3 = Load()
    Post(r3, 150, LEATHER, 20, 50, "1", "c", 32)
    Event(r3, "osold", 10, LEATHER, 5, 50, 32, 200, true, 1, -20)
    Read(env3, r3, 10, { { 32, LEATHER, 5, 50, "s", 1200 } })
    states = States(FM3, LEATHER)
    H.eq(states.sold, 5, "5 sold")
    H.eq(#RowsOf(FM3, LEATHER), 1, "the 15 no line names: not listed")
    -- a part of a running stack bought while you were away, its sold row gone before the read: a Sold row of 4; the
    -- rest runs
    local FM4, env4, r4 = Load()
    Mailbox(env4, r4, 300)
    Post(r4, 300, CLOTH, 20, 90, "3", "c", 33)
    r4.events[#r4.events + 1] = table.concat({ Ago(30), "Tester", "opart", CLOTH, B(4), B(90), B(33), Ago(200) }, ",")
    Read(env4, r4, 30, { { 33, CLOTH, 16, 90, "a", 60000 } })
    local cloth = RowsOf(FM4, CLOTH)
    H.eq(#cloth, 2, "the part sold and the running rest")
    states = {}
    for _, row in ipairs(cloth) do states[row.state] = row end
    H.eq(states.sold.units, 4, "4 sold")
    H.eq(states.run.units, 16, "16 still run")
    -- an older gone line of an auction an opart line shows running later: from a list that lacked it, not listed
    local FM5, env5, r5 = Load()
    Mailbox(env5, r5, 300)
    Post(r5, 300, CLOTH, 20, 90, "3", "c", 34)
    Event(r5, "osold", 200, CLOTH, 20, 90, 34, 210)
    r5.events[#r5.events + 1] = table.concat({ Ago(100), "Tester", "opart", CLOTH, B(4), B(90), B(34), Ago(150) }, ",")
    Event(r5, "osold", 40, CLOTH, 16, 90, 34, 50, true, 1, 0)
    Read(env5, r5, 40, { { 34, CLOTH, 16, 90, "s", 2400 } })
    states = States(FM5, CLOTH)
    H.eq(states.sold, 20, "4 and 16 sold")
    H.eq(#RowsOf(FM5, CLOTH), 2, "nothing of the list that lacked it")
end)

-- Review round 2 of PR 125: the tab's saved sort kept the old default (Time left, soonest first) after the default
-- changed, so the new one never showed
H.test("auctions: a sort saved before the default sort changed goes once; one saved after it stays", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua",
        "scan/Ledger.lua", "trade/Pool.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/",
        "trade/Variants.lua", "ui/Auctions.lua", "ui/AuctionsKept.lua", "ui/AuctionsCancel.lua", H.MARKET_TABLE })
    FM.InitializeSavedData()
    local titles = {}
    for i, col in ipairs(FM.AUCTIONS_COLUMNS) do titles[i] = col.tipTitle or col.title end
    -- saved by 1.88.0 with the same columns: the old default
    FM.GetSettings().tableSort = { auctions = { sig = table.concat(titles, "|"), list = { { col = 2, desc = false } } } }
    local state = FM.TableSortOf("auctions")
    H.same(state.list, { { col = 2, desc = true } }, "the new default: Time left, the longest first")
    -- a sort chosen after it stays
    state.list = { { col = 3, desc = false } }
    H.same(FM.TableSortOf("auctions").list, { { col = 3, desc = false } }, "kept")
    H.eq(FM.GetSettings().tableSort.auctions.v, 2, "with the tab's sort version")
end)

H.test("auctions: the tooltip names the starting bid the read told; the row's price stays the buyout (FRV-810)", function()
    local FM, env, r = Load()
    Read(env, r, 30, { { 1, SWORD, 1, 1500, "a", 80000 }, { 2, SWORD, 1, 1600, "a", 80000 } })
    r.owned.Tester.starts = B(1) .. "=" .. B(700)
    local function Lines(id)
        local tip = Tip()
        FM.AuctionsTooltipLines(tip, ByAid(FM)[B(id)])
        return tip
    end
    H.same({ Has(Lines(1), "Starting bid"), Has(Lines(1), Plain(FM.FormatMoney(700))), ByAid(FM)[B(1)].unit }, { true, true, 1500 }, "with one")
    H.eq(Has(Lines(2), "Starting bid"), false, "without")
end)

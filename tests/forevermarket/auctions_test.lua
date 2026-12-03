-- ForeverMarket ui/Auctions.lua: the Auctions tab (FRV-136), your auctions one row each, from the saved data alone.
-- Rules:
--   * running: an auction of the last read of your auctions, or posted since; Time left counts down from the read's
--     seconds left (a post: its time + its length); "?" when the read gave none; an item post of n makes n auctions
--   * Undercut / Ahead / Lowest from the newest full view: the latest snapshot, or a full search newer than it. Ahead =
--     others' units under your price (and their auctions from a snapshot), Undercut = Yes when any; others at exactly
--     your price are "tied", never ahead; your own auctions ("@") never count; "?" while the view is older than the
--     auction's post; a view over an hour old is drawn grey
--   * Sold: the read lists it sold (tinted green), or its sale mail came; Sold?: gone from a read while you were away;
--     Expired?: its time ran out (by the clock, or gone after its end) without a mail; Expired: its expiry mail came; a
--     cancelled auction is not listed; a sale mail of a running commodity auction leaves the rest running
--   * an ended row stays until its mail is taken (its R.mailSeen entry gone), one without mail 3 days after its end
--   * Total = your running units of the item; the footer counts running, undercut, sold and pending rows
--   * the tooltip of a running auction without any full view of the AH says so
--   * a row keeps its id when a post or a read comes; a full search redraws the tab only for an item you have
--     running
--   * a line a read logged twice counts once: a sold row's by its auction, units, price, nth and mail time (another
--     mail time is another sale), a gone line only when no newer gone line of its auction came, less the units newer
--     sold lines of it show, also while the read that shows the sale is the newest; a part bought whose sold row went
--     before the read (opart) is a Sold row; a post no gone line names is gone with the units no sale shows
--   * Profit counts units all on the AH at what they left your bags with (trade/Pool.lua's out book)
--   * an item with "of the ..." variants has no Undercut, Ahead, Lowest or Repost at: their prices mix
-- Whether the tab reads well in the client is the in-game test's job.

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Ledger.lua", "trade/Pool.lua",
    "ui/Auctions.lua" }
local B = F.Base36
local NOW = 400000 -- minutes since FM.EPOCH
local LEATHER, SWORD, CLOTH = "2318", "2488", "4306"

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW * 60
    FM.PlayerName = function() return "Tester" end
    local r = FM.R()
    r.names[LEATHER], r.names[SWORD], r.names[CLOTH] = "Light Leather", "Short Sword", "Silk Cloth"
    r.last = { t = env.clock - 600, fp = {} } -- a deep scan 10 minutes ago
    r.mailSeen = {}
    return FM, env, r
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

-- A sale mail read now, still in the mailbox; returns its R.mailSeen key
local function Invoice(r, ago, name, qty, total)
    r.invoices[#r.invoices + 1] = table.concat({ Ago(ago), "Tester", "seller", name, "Buyer", B(qty), B(total), B(qty), "0",
        "0", Ago(0) }, ",")
    local base = table.concat({ "Tester", "seller", name, "", B(qty), B(total), B(qty) }, "|")
    r.mailSeen[base] = Ago(ago)
    return base
end

-- An expiry mail, still in the mailbox; returns its R.mailSeen key
local function Expiry(r, ago, name)
    r.events[#r.events + 1] = table.concat({ Ago(ago), "Tester", "mexpired", name }, ",")
    local base = table.concat({ "Tester", "mexpired", name, "", "", "", "" }, "|")
    r.mailSeen[base] = Ago(ago)
    return base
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

H.test("auctions: running ones count down from the read, a post since the read runs for its length", function()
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
    local cloth = RowsOf(FM, CLOTH)
    H.eq(cloth[1].state, "exp?", "ran out 20 minutes ago, no mail: Expired?")
    H.eq(Plain(left.text(cloth[1])), "Expired?", "named so")
    env.clock = env.clock + 5 * 60
    H.eq(Plain(left.text(RowsOf(FM, LEATHER)[1])), "25m", "five minutes later")
end)

H.test("auctions: Undercut and Ahead from the snapshot, your own and tied ones not ahead, ? before the post", function()
    local FM, env, r = Load()
    Post(r, 60, LEATHER, 20, 50, "3", "c", 1)
    Post(r, 60, CLOTH, 4, 100, "3", "c", 2)
    Post(r, 5, SWORD, 1, 1500, "3", "i", 3) -- after the snapshot
    Read(env, r, 30, { { 1, LEATHER, 20, 50, "a", 80000 }, { 2, CLOTH, 4, 100, "a", 80000 } })
    -- others: 48 x3 and 48 x2 under you, 50 x7 tied, 60 x10 above; yours at 45 never counts
    Snapshot(r, LEATHER, { { 48, 3 }, { 48, 2 }, { 50, 7 }, { 60, 10 } }, { { 45, 20 } })
    Snapshot(r, CLOTH, { { 100, 4 }, { 120, 1 } }, { { 100, 4 } })
    local leather = RowsOf(FM, LEATHER)[1]
    H.eq(leather.undercut, true, "others under your price")
    H.eq(leather.ahead, 5, "Ahead: their units")
    H.eq(leather.aheadAuctions, 2, "in two auctions")
    H.eq(leather.tied, 7, "tied at your price, not ahead")
    H.eq(leather.lowest, 48, "Lowest of others")
    H.eq(Plain(Col(FM, "Ahead").text(leather)), "5 (2)", "the Ahead cell")
    H.eq(Plain(Col(FM, "Undercut").text(leather)), "Yes", "the Undercut cell")
    local cloth = RowsOf(FM, CLOTH)[1]
    H.eq(cloth.undercut, false, "others only at your price: not undercut")
    H.eq(cloth.ahead, 0, "none ahead")
    H.eq(cloth.tied, 4, "four tied")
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
    -- a search older than the snapshot does not
    FM.live[CLOTH].t = env.clock - 3600
    H.eq(RowsOf(FM, CLOTH)[1].view.source, "scan", "the snapshot is newer")
    -- a view over an hour old: grey
    FM.live = {}
    r.last.t = env.clock - 2 * 3600
    Post(r, 200, CLOTH, 1, 100, "3", "c", 4)
    Read(env, r, 30, { { 4, CLOTH, 1, 100, "a", 80000 } })
    local old
    for _, row in ipairs(RowsOf(FM, CLOTH)) do
        if row.aid == B(4) then old = row end
    end
    H.eq(old.old, true, "two hours old")
    H.eq(Col(FM, "Undercut").text(old):find("|cFF9D9D9D", 1, true) == 1, true, "drawn grey")
end)

H.test("auctions: Sold from the read (green), Sold? and Expired? until the mail tells, cancelled ones not listed", function()
    local FM, env, r = Load()
    -- the read 20 minutes ago: 4 leather sold, its mail in 20 minutes
    Read(env, r, 20, { { 5, LEATHER, 4, 50, "s", 2400 } })
    -- that read found 3 leather gone that could not have run out (osold without s), a post of silk gone after its end
    -- and an auction you cancelled
    Event(r, "osold", 20, LEATHER, 3, 55, 6, 300)
    Post(r, 300, CLOTH, 2, 90, "1", "c", 7)
    Event(r, "ogone", 20, CLOTH, 2, 90, 7, 400)
    Post(r, 100, SWORD, 1, 1500, "3", "i", 8)
    Event(r, "ocancel", 20, SWORD, 1, 1500, 8, 60)
    local byAid = {}
    for _, row in ipairs((FM.AuctionsRows())) do byAid[row.aid] = row end
    H.eq(byAid[B(5)].state, "sold", "the read's sold row")
    H.eq(byAid[B(5)].tint ~= nil, true, "tinted green")
    H.eq(byAid[B(6)].state, "sold?", "gone while you were away: Sold?")
    H.eq(byAid[B(7)].state, "exp?", "gone after its end: Expired?")
    H.eq(byAid[B(8)], nil, "a cancelled auction is not listed")
    local rows, info = FM.AuctionsRows()
    H.eq(#rows, 3, "three rows")
    H.eq(info.sold, 1, "one sold")
    H.eq(info.pending, 2, "two to be told by mail")
    -- the mail tells: the sale of the 3 leather, the silk's expiry
    local sale = Invoice(r, 15, "Light Leather", 3, 165)
    local expiry = Expiry(r, 180, "Silk Cloth (2)")
    byAid = {}
    for _, row in ipairs((FM.AuctionsRows())) do byAid[row.aid] = row end
    H.eq(byAid[B(6)].state, "sold", "its sale mail came: Sold")
    H.eq(byAid[B(6)].tint ~= nil, true, "green")
    H.eq(byAid[B(7)].state, "exp", "its expiry mail came: Expired")
    H.eq(Plain(Col(FM, "Time left").text(byAid[B(7)])), "Expired", "named so")
    -- the mail taken from the mailbox: the rows go
    r.mailSeen[sale], r.mailSeen[expiry] = nil, nil
    byAid = {}
    for _, row in ipairs((FM.AuctionsRows())) do byAid[row.aid] = row end
    H.eq(byAid[B(6)], nil, "its sale mail taken: gone")
    H.eq(byAid[B(7)], nil, "its expiry mail taken: gone")
    H.eq(byAid[B(5)].state, "sold", "the sale whose mail is still to come stays")
end)

H.test("auctions: a sale mail of a running auction, a part of a commodity auction, and rows with no mail for 3 days", function()
    local FM, env, r = Load()
    Read(env, r, 20, { { 9, LEATHER, 10, 50, "a", 20000 } })
    Post(r, 10, SWORD, 1, 1500, "3", "i", 10) -- since the read
    Invoice(r, 5, "Short Sword", 1, 1500)
    Invoice(r, 10, "Light Leather", 4, 200) -- 4 of the 10 since the read
    local leather = RowsOf(FM, LEATHER)[1]
    H.eq(leather.state, "run", "the rest still runs")
    H.eq(leather.units, 6, "6 left")
    H.eq(leather.soldSince, 4, "4 sold since the read")
    H.eq(leather.total, 6, "Total: the running rest")
    H.eq(RowsOf(FM, SWORD)[1].state, "sold", "the sword's sale mail: Sold")
    -- a mail of another price is not this auction's
    local FM2, env2, r2 = Load()
    Read(env2, r2, 20, { { 9, LEATHER, 10, 50, "a", 20000 } })
    Invoice(r2, 10, "Light Leather", 4, 240)
    H.eq(RowsOf(FM2, LEATHER)[1].units, 10, "60c a unit is someone else's price: still 10")
    -- an ended auction whose mail never comes goes 3 days after its end
    local FM3, env3, r3 = Load()
    Read(env3, r3, 20, { { 11, CLOTH, 2, 90, "a", 600 } }) -- ran out 10 minutes ago
    H.eq(RowsOf(FM3, CLOTH)[1].state, "exp?", "Expired?")
    env3.clock = env3.clock + 3 * 86400 - 60 * 15
    H.eq(#RowsOf(FM3, CLOTH), 1, "still listed just under 3 days later")
    env3.clock = env3.clock + 60 * 10
    H.eq(#RowsOf(FM3, CLOTH), 0, "gone after 3 days")
end)

H.test("auctions: a mail of the mailbox log (FM.MailInInbox) and the footer", function()
    local FM, env, r = Load()
    local base = Invoice(r, 30, "Light Leather", 3, 165)
    H.eq(FM.MailInInbox(r.invoices[1], true), true, "its R.mailSeen entry is there")
    r.mailSeen[base] = B(NOW - 28)
    H.eq(FM.MailInInbox(r.invoices[1], true), true, "within 2 minutes of its sent minute")
    r.mailSeen[base] = B(NOW - 20)
    H.eq(FM.MailInInbox(r.invoices[1], true), false, "another mail's minute")
    r.mailSeen = nil
    H.eq(FM.MailInInbox(r.invoices[1], true), nil, "no mailbox log: not known")
    -- the footer: running, undercut, sold, the read
    r.mailSeen = {}
    Post(r, 60, LEATHER, 20, 50, "3", "c", 1)
    Read(env, r, 30, { { 1, LEATHER, 20, 50, "a", 80000 }, { 5, CLOTH, 2, 90, "s", 1200 } })
    Snapshot(r, LEATHER, { { 40, 1 } })
    FM.AuctionsTabRows()
    local note = Plain(FM.AuctionsFooterNote(true))
    H.eq(note, "  ·  1 running, 1 undercut, 1 sold, read 30m ago", "the short footer")
end)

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
    H.eq(Has(tip, "No full view of the AH yet. A deep scan or a search of the item tells."), true, "and says why")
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
    FM.TableTabShown = function() return "auctions" end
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
    H.eq(cloth[1].state, "sold", "sold, no Sold? of the list that lacked it")
    local swords = RowsOf(FM, SWORD)
    H.eq(#swords, 1, "the sword once")
    H.eq(swords[1].state, "sold?", "Sold? from its newest line")
    H.eq(swords[1].to, env.clock - 150 * 60, "the newest line's time")
    H.eq(swords[1].gone, nil, "not a flip pick's grey gone row")
    local _, info = FM.AuctionsRows()
    H.eq(info.sold, 3, "three sold rows")
    H.eq(info.soldMoney, 2 * 190 + 171, "their money once each")
    H.eq(info.pending, 1, "one pending")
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
end)

H.test("auctions: an item with \"of the ...\" variants has no Undercut, Ahead, Lowest or Repost at", function()
    local FM, env, r = Load()
    Post(r, 60, SWORD, 1, 1500, "3", "i", 2)
    Read(env, r, 30, { { 2, SWORD, 1, 1500, "a", 80000 } })
    Snapshot(r, SWORD, { { 900, 1 } })
    H.eq(RowsOf(FM, SWORD)[1].undercut, true, "a sword under yours")
    FM.dataVersion = FM.dataVersion or 0
    FM.MarkVariants(SWORD)
    local sword = RowsOf(FM, SWORD)[1]
    H.eq(sword.undercut, nil, "its variants: not told")
    H.eq(sword.variants, true, "marked")
    H.eq(Plain(Col(FM, "Undercut").text(sword)), "?", "Undercut ?")
    H.eq(Plain(Col(FM, "Ahead").text(sword)), "?", "Ahead ?")
    H.eq(Plain(Col(FM, "Lowest").text(sword)), "?", "Lowest ?")
    local tip = Tip()
    FM.AuctionsTooltipLines(tip, sword)
    H.eq(Has(tip, "variants as one item"), true, "the tooltip says why")
    H.eq(Has(tip, "Repost at"), false, "no repost price")
    local _, info = FM.AuctionsRows()
    H.eq(info.undercut, 0, "not counted undercut")
end)

H.test("auctions: the rest of an auction a list lacked stays listed when a later read shows only a part of it sold", function()
    local FM, env, r = Load()
    Read(env, r, 10, {})
    Post(r, 150, LEATHER, 20, 50, "1", "c", 30) -- 2h: ended 30 minutes ago
    -- an incomplete list lacked it (all 20 gone), the next read showed 5 of them sold and nothing of the other 15
    Event(r, "osold", 120, LEATHER, 20, 50, 30, 130)
    Event(r, "osold", 60, LEATHER, 5, 50, 30, 120, true, 1, 30)
    local leather = RowsOf(FM, LEATHER)
    H.eq(#leather, 2, "the sale of 5 and the rest")
    local sold, rest
    for _, row in ipairs(leather) do
        if row.state == "sold" then sold = row else rest = row end
    end
    H.eq(sold.units, 5, "5 sold")
    H.eq(rest.state, "sold?", "the rest: Sold? until its mail tells")
    H.eq(rest.units, 15, "15 units")
    -- its mail tells: the 15 expired at its end
    Expiry(r, 30, "Light Leather (15)")
    local states = {}
    for _, row in ipairs(RowsOf(FM, LEATHER)) do states[row.state] = (states[row.state] or 0) + row.units end
    H.eq(states.exp, 15, "15 expired")
    H.eq(states.sold, 5, "5 sold")
end)

H.test("auctions: the rest of a part sale while the read that shows it is the newest, a part bought between reads", function()
    -- an incomplete list lacked the auction (all 20 gone), the newest read lists 5 of them sold
    local FM, env, r = Load()
    Post(r, 150, LEATHER, 20, 50, "1", "c", 30) -- 2h: ended 30 minutes ago
    Event(r, "osold", 120, LEATHER, 20, 50, 30, 130)
    Event(r, "osold", 60, LEATHER, 5, 50, 30, 120, true, 1, 30)
    Read(env, r, 60, { { 30, LEATHER, 5, 50, "s", 1800 } })
    local states = {}
    for _, row in ipairs(RowsOf(FM, LEATHER)) do states[row.state] = (states[row.state] or 0) + row.units end
    H.eq(states.sold, 5, "5 sold, from the read")
    H.eq(states["sold?"], 15, "the rest of 15: Sold?")
    -- a complete read with a fresh part sale: its sold row and the rest gone after its end, logged together
    local FM2, env2, r2 = Load()
    Post(r2, 150, LEATHER, 20, 50, "1", "c", 31)
    Event(r2, "osold", 20, LEATHER, 5, 50, 31, 200, true, 1, 0)
    Event(r2, "ogone", 20, LEATHER, 15, 50, 31, 200)
    Read(env2, r2, 20, { { 31, LEATHER, 5, 50, "s", 1200 } })
    states = {}
    for _, row in ipairs(RowsOf(FM2, LEATHER)) do states[row.state] = (states[row.state] or 0) + row.units end
    H.eq(states.sold, 5, "5 sold")
    H.eq(states["exp?"], 15, "15 gone after its end: Expired?")
    -- posted after the read before (no row of it there), 5 sold, the rest ran out before the newest read: only the
    -- sold row was logged
    local FM3, env3, r3 = Load()
    Post(r3, 150, LEATHER, 20, 50, "1", "c", 32)
    Event(r3, "osold", 10, LEATHER, 5, 50, 32, 200, true, 1, -20)
    Read(env3, r3, 10, { { 32, LEATHER, 5, 50, "s", 1200 } })
    states = {}
    for _, row in ipairs(RowsOf(FM3, LEATHER)) do states[row.state] = (states[row.state] or 0) + row.units end
    H.eq(states.sold, 5, "5 sold")
    H.eq(states["exp?"], 15, "the 15 no line names: Expired?")
    -- a part of a running stack bought while you were away, its sold row gone before the read: a Sold row of 4 that
    -- takes its sale mail; the rest runs
    local FM4, env4, r4 = Load()
    Post(r4, 300, CLOTH, 20, 90, "3", "c", 33)
    r4.events[#r4.events + 1] = table.concat({ Ago(30), "Tester", "opart", CLOTH, B(4), B(90), B(33), Ago(200) }, ",")
    Read(env4, r4, 30, { { 33, CLOTH, 16, 90, "a", 60000 } })
    Invoice(r4, 100, "Silk Cloth", 4, 360)
    local cloth = RowsOf(FM4, CLOTH)
    H.eq(#cloth, 2, "the part sold and the running rest")
    states = {}
    for _, row in ipairs(cloth) do states[row.state] = row end
    H.eq(states.sold.units, 4, "4 sold")
    H.eq(states.sold.mails ~= nil, true, "its sale mail")
    H.eq(states.run.units, 16, "16 still run")
    H.eq(states.run.soldSince, nil, "the mail is the part's, not the running rest's")
    -- an older gone line of an auction an opart line shows running later: from a list that lacked it, not listed
    local FM5, env5, r5 = Load()
    Post(r5, 300, CLOTH, 20, 90, "3", "c", 34)
    Event(r5, "osold", 200, CLOTH, 20, 90, 34, 210)
    r5.events[#r5.events + 1] = table.concat({ Ago(100), "Tester", "opart", CLOTH, B(4), B(90), B(34), Ago(150) }, ",")
    Event(r5, "osold", 40, CLOTH, 16, 90, 34, 50, true, 1, 0)
    Read(env5, r5, 40, { { 34, CLOTH, 16, 90, "s", 2400 } })
    states = {}
    for _, row in ipairs(RowsOf(FM5, CLOTH)) do states[row.state] = (states[row.state] or 0) + row.units end
    H.eq(states.sold, 20, "4 and 16 sold")
    H.eq(states["sold?"], nil, "no Sold? of the list that lacked it")
end)

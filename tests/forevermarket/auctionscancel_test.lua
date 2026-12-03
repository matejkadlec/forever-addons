-- ForeverMarket ui/AuctionsCancel.lua and its parts in ui/Auctions.lua and scan/Ledger.lua: cancelling your auctions
-- from the Auctions tab (FRV-51), with a stubbed C_AuctionHouse.
-- Rules:
--   * a row's Cancel cancels exactly its auction, from its click only, one cancel on its way at a time; only an
--     auction of the last read of your auctions (a post since the read waits for the next read)
--   * a bid on it (GetCancelCost above 0) needs a second click within 10 seconds (Confirm), a click of the other
--     button does not count as it
--   * Cancel next undercut cancels one auction per click: the first row as shown that is undercut by a view younger
--     than an hour and too slow to sell in its time; a row that sells in time, is not undercut, has no known rate or
--     an old view is left, and the line says why nothing was cancelled
--   * away from the AH, in combat and while the AH's throttle is not ready nothing is cancelled or searched and the
--     line says why
--   * Check now asks the search queue for each item of your running auctions once, one after another, with its
--     progress; items with "of the ..." variants are left out; a second click stops it
--   * Sells in = Ahead plus your units at the units sold per 12h, against the time left (not known without a rate);
--     the tooltip says it and what a cancel costs (the deposit, the AH's charge for a bid)
--   * AUCTION_CANCELED takes the auction off the last read and logs it as cancelled at once (from its post when the
--     read did not have it yet), so the row goes and a later read takes it for neither sold nor gone; sold rows of a
--     stack sold in parts stay

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Ledger.lua", "trade/Pool.lua",
    "ui/Auctions.lua", "ui/AuctionsCancel.lua" }
local B = F.Base36
local NOW = 400000 -- minutes since FM.EPOCH
local LEATHER, SWORD, CLOTH, LINEN = "2318", "2488", "4306", "2589"

-- The AH open with its throttle ready; every CancelAuction call is kept in env.cancels, a bid's charge comes from
-- env.costs, env.cannot[id] makes CanCancelAuction say no; the units sold per 12h of each item from env.rates
local function Load()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW * 60
    FM.PlayerName = function() return "Tester" end
    local r = FM.R()
    r.names[LEATHER], r.names[SWORD], r.names[CLOTH], r.names[LINEN] = "Light Leather", "Short Sword", "Silk Cloth", "Linen Cloth"
    r.last = { t = env.clock - 600, fp = {} } -- a deep scan 10 minutes ago
    r.mailSeen = {}
    env.cancels, env.costs, env.cannot, env.rates = {}, {}, {}, {}
    env.ready = true
    env.C_AuctionHouse = {
        CancelAuction = function(id) env.cancels[#env.cancels + 1] = id end,
        CanCancelAuction = function(id) return not env.cannot[id] end,
        GetCancelCost = function(id) return env.costs[id] or 0 end,
        IsThrottledMessageSystemReady = function() return env.ready end,
    }
    FM.ahOpen = true
    FM.SellDuration = function(key) return 3, env.rates[key] end -- trade/Calc.lua is not loaded
    FM.TableTipHook = function() end -- ui/Filters.lua neither (the buttons' tooltips)
    return FM, env, r
end

-- The read of your auctions minutes ago: { aid, key, qty, buyout, status, seconds left }
local function Read(env, r, ago, entries)
    local list = {}
    for _, e in ipairs(entries) do
        list[#list + 1] = table.concat({ B(e[1]), e[2], B(e[3]), B(e[4]), e[5], B(e[6]) }, ":")
    end
    r.owned.Tester = { t = env.clock - ago * 60, list = table.concat(list, ","), v = 2 }
end

local function Post(r, ago, key, qty, unit, duration, kind, aid)
    r.posts[#r.posts + 1] = table.concat({ B(NOW - ago), "Tester", key, B(qty), B(unit), duration, kind, aid and B(aid) or "" }, ",")
end

-- Others' auctions in the latest snapshot ({ unit, units } each)
local function Snapshot(r, key, others)
    local fps = {}
    for _, a in ipairs(others) do fps[#fps + 1] = F.Fingerprint({ owner = "?", count = a[2], buyout = a[1] * a[2], band = 3 }) end
    r.last.fp[key] = table.concat(fps, ",")
end

-- The running row of an auction
local function Row(FM, aid)
    for _, row in ipairs((FM.AuctionsRows())) do
        if row.aid == B(aid) and row.state == "run" then return row end
    end
    return nil
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function NoteText(FM)
    local note = FM.auctionsCancelState.note
    return note and Plain(note.text) or nil
end

-- A row of the table with its Cancel button
local function RowButton(FM, env, row)
    local b = env.CreateFrame("Button")
    FM.AuctionsCreateRowButton(b)
    FM.AuctionsShowRowButton(b, row)
    return b.cancel
end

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

H.test("cancel: a row's click cancels exactly its auction, one at a time; the AH's answer takes it off at once", function()
    local FM, env, r = Load()
    Read(env, r, 30, { { 101, LEATHER, 20, 50, "a", 80000 }, { 102, CLOTH, 5, 90, "a", 80000 } })
    local leather, cloth = Row(FM, 101), Row(FM, 102)
    FM.AuctionsCancelTick()
    H.eq(#env.cancels, 0, "nothing is cancelled without a click")
    FM.AuctionsRowClicked(RowButton(FM, env, leather))
    H.eq(table.concat(env.cancels, ","), "101", "exactly the clicked auction, by the AH's number")
    FM.AuctionsRowClicked(RowButton(FM, env, cloth))
    H.eq(#env.cancels, 1, "a second cancel waits for the first one's answer")
    H.eq(NoteText(FM), "A cancel is on its way: one at a time.", "and says so")
    env.FireEvent("AUCTION_CANCELED", 101)
    H.eq(FM.auctionsCancelState.cancel, nil, "the answer ends the cancel")
    H.eq(NoteText(FM), "Cancelled Light Leather x20: the units come back by mail.", "the line")
    H.eq(Row(FM, 101), nil, "the row is gone")
    for _, row in ipairs((FM.AuctionsRows())) do H.eq(row.aid == B(101), false, "no Sold? or Expired? row of it either") end
    H.eq(r.owned.Tester.list:find(B(101) .. ":", 1, true), nil, "off the last read")
    local last = FM.Split(r.events[#r.events], ",")
    H.eq(table.concat({ last[3], last[4], last[5], last[6], last[7] }, ","), table.concat({ "ocancel", LEATHER, B(20), B(50), B(101) }, ","),
        "logged as cancelled")
    FM.AuctionsRowClicked(RowButton(FM, env, Row(FM, 102)))
    H.eq(table.concat(env.cancels, ","), "101,102", "the next one goes")
    -- no answer in 15 seconds ends it
    env.clock = env.clock + 16
    FM.AuctionsCancelTick()
    H.eq(FM.auctionsCancelState.cancel, nil, "given up")
    H.eq(NoteText(FM), "Failed to cancel Silk Cloth: no answer from the AH in 15 seconds.", "and said why")
end)

H.test("cancel: a bid on it needs a second click within 10 seconds, of the same button", function()
    local FM, env, r = Load()
    Read(env, r, 30, { { 201, LEATHER, 20, 50, "a", 80000 } })
    env.costs[201] = 300
    local button = RowButton(FM, env, Row(FM, 201))
    FM.AuctionsRowClicked(button)
    H.eq(#env.cancels, 0, "the first click only asks")
    H.eq(NoteText(FM):find("the AH charges 3", 1, true) ~= nil, true, "the line names the charge")
    FM.AuctionsShowRowButton(button:GetParent(), Row(FM, 201))
    H.eq(button:GetText(), "Confirm", "the button reads Confirm")
    -- Cancel next undercut's click is another button: it does not confirm the row's
    Snapshot(r, LEATHER, { { 40, 500 } })
    env.rates[LEATHER] = 10
    FM.AuctionsNextClicked()
    H.eq(#env.cancels, 0, "a click of the other button asks again instead")
    FM.AuctionsRowClicked(button)
    H.eq(#env.cancels, 0, "the row's Confirm was replaced by that one")
    FM.AuctionsRowClicked(button)
    H.eq(table.concat(env.cancels, ","), "201", "its second click cancels")
    -- too late: the second click asks again
    env.FireEvent("AUCTION_CANCELED", 201)
    Read(env, r, 1, { { 202, LEATHER, 20, 50, "a", 80000 } })
    env.costs[202] = 300
    button = RowButton(FM, env, Row(FM, 202))
    FM.AuctionsRowClicked(button)
    env.clock = env.clock + 11
    FM.AuctionsRowClicked(button)
    H.eq(table.concat(env.cancels, ","), "201", "after 10 seconds the click asks again")
    FM.AuctionsRowClicked(button)
    H.eq(table.concat(env.cancels, ","), "201,202", "and the next one cancels")
end)

H.test("cancel next undercut: the first slow row as shown, one per click; rows that sell in time or are not told are left", function()
    local FM, env, r = Load()
    Read(env, r, 30, {
        { 301, LEATHER, 10, 50, "a", 5400 },  -- undercut, 110 units at 2400 per 12h: about 33 minutes, in time
        { 302, CLOTH, 5, 90, "a", 5400 },     -- nobody under it
        { 303, LINEN, 4, 20, "a", 5400 },     -- undercut, its rate not measured
        { 304, SWORD, 1, 1500, "a", 9000 },   -- undercut, 4 units at 1 per 12h: 48 hours, not in its 2 hours
        { 305, SWORD, 1, 1600, "a", 9000 },   -- the same, later in the list
    })
    Snapshot(r, LEATHER, { { 40, 100 } })
    Snapshot(r, CLOTH, { { 95, 10 } })
    Snapshot(r, LINEN, { { 15, 20 } })
    Snapshot(r, SWORD, { { 1000, 3 } })
    env.rates[LEATHER], env.rates[CLOTH], env.rates[SWORD] = 2400, 50, 1
    H.eq(Row(FM, 301).inTime, true, "Leather sells in time")
    H.eq(Row(FM, 303).inTime, nil, "Linen: not known")
    H.eq(Row(FM, 304).inTime, false, "the sword does not")
    -- the list as shown: the second sword first
    FM.TableRowsOf = function(id)
        H.eq(id, "auctions", "the Auctions tab's list")
        local list = {}
        for _, aid in ipairs({ 301, 302, 303, 305, 304 }) do list[#list + 1] = Row(FM, aid) end -- a cancelled one is gone
        return list
    end
    FM.AuctionsNextClicked()
    H.eq(table.concat(env.cancels, ","), "305", "the first slow row as shown")
    FM.AuctionsNextClicked()
    H.eq(#env.cancels, 1, "one per click: the next waits for the answer")
    env.FireEvent("AUCTION_CANCELED", 305)
    FM.AuctionsNextClicked()
    H.eq(table.concat(env.cancels, ","), "305,304", "the next click the next one")
    env.FireEvent("AUCTION_CANCELED", 304)
    FM.AuctionsNextClicked()
    H.eq(#env.cancels, 2, "nothing more to cancel")
    H.eq(NoteText(FM), "Nothing to cancel: of your 2 undercut auctions, 1 still sells in its time, 1 without a known rate of sales or time left.",
        "and the line says why")
    -- a view over an hour old: Check now first
    local FM2, env2, r2 = Load()
    r2.last.t = env2.clock - 7200
    Read(env2, r2, 180, { { 306, SWORD, 1, 1500, "a", 20000 } })
    Snapshot(r2, SWORD, { { 1000, 3 } })
    env2.rates[SWORD] = 1
    FM2.AuctionsNextClicked()
    H.eq(#env2.cancels, 0, "an old view cancels nothing")
    H.eq(NoteText(FM2), "Nothing to cancel: your one undercut auction has a view over an hour old (Check now first).", "it says so")
end)

H.test("cancel: away from the AH, in combat, with the throttle busy or a post not read yet nothing goes and the line says why", function()
    local FM, env, r = Load()
    Read(env, r, 30, { { 401, SWORD, 1, 1500, "a", 9000 } })
    Post(r, 5, LEATHER, 20, 50, "3", "c", 402) -- posted since the read
    Snapshot(r, SWORD, { { 1000, 3 } })
    env.rates[SWORD] = 1
    local sword = Row(FM, 401)
    local bar = FM.AuctionsCreateBar(env.CreateFrame(), { x = 0, y = 0, w = 900 })
    local function Try(expect, what)
        FM.AuctionsRowClicked(RowButton(FM, env, sword))
        H.eq(NoteText(FM), expect, what .. ": the row's Cancel")
        FM.AuctionsNextClicked()
        H.eq(NoteText(FM), expect, what .. ": Cancel next undercut")
        bar.check.scripts.OnClick()
        H.eq(NoteText(FM), expect, what .. ": Check now")
        H.eq(FM.auctionsCancelState.check, nil, what .. ": no check runs")
        H.eq(#env.cancels, 0, what .. ": nothing cancelled")
    end
    FM.ahOpen = false
    Try("Open the Auction House: cancelling and checking work only there.", "away from the AH")
    FM.ahOpen = true
    env.InCombatLockdown = function() return true end
    Try("Not in combat: it waits for the end of the fight.", "in combat")
    env.InCombatLockdown = function() return false end
    env.ready = false
    Try("The AH is busy (its message throttle): a moment.", "the throttle")
    env.ready = true
    FM.AuctionsRowClicked(RowButton(FM, env, Row(FM, 402)))
    H.eq(NoteText(FM), "Posted since the last read of your auctions: it can be cancelled once the AH lists it, a moment later at the AH.",
        "a post not read yet")
    env.cannot[401] = true
    FM.AuctionsRowClicked(RowButton(FM, env, sword))
    H.eq(NoteText(FM), "The AH does not let you cancel it now: it may have sold or ended, or your auctions are not read yet.",
        "CanCancelAuction says no")
    H.eq(#env.cancels, 0, "nothing cancelled")
end)

H.test("check now: each item of your running auctions once, one after another, with its progress; a second click stops it", function()
    local FM, env, r = Load()
    Read(env, r, 30, { { 501, LEATHER, 20, 50, "a", 80000 }, { 502, LEATHER, 5, 52, "a", 80000 },
        { 503, CLOTH, 4, 90, "a", 80000 }, { 504, SWORD, 1, 1500, "a", 80000 }, { 505, LINEN, 1, 30, "a", 80000 } })
    FM.HasVariants = function(key) return key == LINEN end -- its "of the ..." variants share its listings
    FM.ItemStacks = function(key) return key ~= SWORD end
    local asked, state = {}, {}
    FM.SearchRequest = function(key, kind)
        asked[#asked + 1] = key .. ":" .. kind
        state[key] = "queued"
        return true
    end
    FM.SearchRequestState = function(key) return state[key] end
    local f = env.CreateFrame()
    local bar = FM.AuctionsCreateBar(f, { x = 0, y = 0, w = 900 })
    FM.AuctionsShowBar(f, true)
    bar.check.scripts.OnClick()
    H.eq(#asked, 1, "one item asked")
    H.eq(bar.progress:GetText(), "1 / 3", "its progress")
    H.eq(bar.check:GetText(), "Stop", "the button stops it")
    FM.AuctionsCancelTick()
    H.eq(#asked, 1, "the next waits for the answer")
    for _ = 1, 3 do
        state[asked[#asked]:match("^(%d+)")] = nil -- answered
        FM.AuctionsCancelTick()
    end
    table.sort(asked)
    H.eq(table.concat(asked, ","), table.concat({ LEATHER .. ":c", SWORD .. ":i", CLOTH .. ":c" }, ","),
        "each item once, an item sold per auction as one, without the item with variants")
    H.eq(FM.auctionsCancelState.check, nil, "done")
    H.eq(NoteText(FM), "Checked 3 items at the AH: 0 of your auctions undercut, 0 of them too slow to sell in time.", "it says what it found")
    H.eq(bar.check:GetText(), "Check now", "the button is back")
    bar.check.scripts.OnClick()
    bar.check.scripts.OnClick()
    H.eq(FM.auctionsCancelState.check, nil, "a second click stops it")
    H.eq(NoteText(FM), "Check now stopped.", "and says so")
    FM.AuctionsCancelTick()
    H.eq(#asked, 4, "nothing more is asked")
end)

H.test("sells in: Ahead and your units at the rate, against the time left; the tooltip says it and what a cancel costs", function()
    local FM, env, r = Load()
    Post(r, 60, LEATHER, 10, 50, "3", "c", 601)
    Read(env, r, 30, { { 601, LEATHER, 10, 50, "a", 5400 }, { 602, CLOTH, 4, 90, "a", 5400 }, { 603, SWORD, 1, 1500, "a", 0 } })
    Snapshot(r, LEATHER, { { 40, 14 } })
    Snapshot(r, CLOTH, { { 80, 2 } })
    Snapshot(r, SWORD, { { 1000, 2 } })
    env.rates[LEATHER], env.rates[SWORD] = 48, 6
    local leather = Row(FM, 601)
    H.eq(leather.sellsIn, 6 * 3600, "24 units at 48 per 12h: 6 hours")
    H.eq(leather.inTime, false, "longer than its hour left")
    H.eq(Row(FM, 602).sellsIn, nil, "no rate: not known")
    -- no seconds left from the AH: in time not known while it may still run up to 24h
    H.eq(Row(FM, 603).inTime, nil, "6 hours within the longest listing: not known")
    env.costs[601] = 300
    local tip = Tip()
    FM.AuctionsTooltipLines(tip, leather)
    H.eq(Has(tip, "Sells in:  about 6h  for 24 units at 48 per 12h  not in time"), true, "the tooltip's Sells in")
    H.eq(Has(tip, "If you cancel"), true, "what a cancel costs")
    H.eq(Has(tip, "not returned (nor when it expires); a new listing pays a new one"), true, "the deposit stays with the AH")
    H.eq(Has(tip, "the AH charges 3"), true, "the bid's charge")
    tip = Tip()
    FM.AuctionsTooltipLines(tip, Row(FM, 602))
    H.eq(Has(tip, "Sells in:  not measured yet"), true, "no rate")
    -- the footer counts the slow ones
    FM.AuctionsTabRows()
    H.eq(FM.AuctionsSummary().slow, 1, "one auction Cancel next undercut takes")
    H.eq(Plain(FM.AuctionsFooterNote(false)):find("3 undercut (1 too slow to sell in time)", 1, true) ~= nil, true, "the footer")
end)

H.test("ledger: a cancel leaves the read at once; a later read logs neither sold nor gone; a post not read yet is logged from its post", function()
    local FM, env, r = Load()
    Read(env, r, 30, { { 701, CLOTH, 20, 90, "a", 80000 }, { 701, CLOTH, 5, 90, "s", 1800 }, { 702, CLOTH, 3, 95, "a", 80000 } })
    env.FireEvent("AUCTION_CANCELED", 701)
    H.eq(r.owned.Tester.list, table.concat({ table.concat({ B(701), CLOTH, B(5), B(90), "s", B(1800) }, ":"),
        table.concat({ B(702), CLOTH, B(3), B(95), "a", B(80000) }, ":") }, ","), "the running rest leaves, its sold row stays")
    local events = #r.events
    -- the next visit's read lacks it (and the sold row, whose mail went out): no line of it, the last read no longer
    -- had it running
    env.clock = env.clock + 3600
    local infos = { { auctionID = 702, itemKey = { itemID = 4306 }, status = 0, quantity = 3, buyoutAmount = 95, timeLeftSeconds = 76400 } }
    env.C_AuctionHouse.GetNumOwnedAuctions = function() return #infos end
    env.C_AuctionHouse.GetOwnedAuctionInfo = function(i) return infos[i] end
    env.FireEvent("OWNED_AUCTIONS_UPDATED")
    env.FlushTimers()
    H.eq(#r.events, events, "no sold or gone line of the cancelled auction")
    local states = {}
    for _, row in ipairs((FM.AuctionsRows())) do states[#states + 1] = row.aid .. ":" .. row.state .. ":" .. row.units end
    table.sort(states)
    H.eq(table.concat(states, ","), B(702) .. ":run:3", "only the other auction runs, no Sold? of the cancelled one")
    -- posted since the read: logged from its post, its row goes
    Post(r, 1, LEATHER, 20, 50, "3", "c", 703)
    Post(r, 1, SWORD, 1, 1500, "3", "i", 704)
    env.FireEvent("AUCTION_CANCELED", 703)
    env.FireEvent("AUCTION_CANCELED", 704)
    local a, b = FM.Split(r.events[#r.events - 1], ","), FM.Split(r.events[#r.events], ",")
    H.eq(table.concat({ a[3], a[4], a[5], a[6], a[7] }, ","), table.concat({ "ocancel", LEATHER, B(20), B(50), B(703) }, ","), "the commodity post")
    H.eq(table.concat({ b[3], b[4], b[5], b[6], b[7] }, ","), table.concat({ "ocancel", SWORD, B(1), B(1500), B(704) }, ","), "one item of an item post")
    for _, row in ipairs((FM.AuctionsRows())) do
        H.eq(row.aid == B(703) or row.aid == B(704), false, "the cancelled posts are not listed")
    end
    -- an auction nobody knows: nothing logged
    events = #r.events
    env.FireEvent("AUCTION_CANCELED", 999)
    H.eq(#r.events, events, "an unknown auction logs nothing")
end)

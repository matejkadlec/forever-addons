-- ForeverMarket ui/AuctionsCancel.lua and its parts in ui/Auctions.lua and scan/Ledger.lua: cancelling your auctions
-- from the Auctions tab (FRV-51, revised after the maintainer's in-game test), with a stubbed C_AuctionHouse.
-- Rules:
--   * a row's ban icon cancels exactly its auction, from its click only; only an auction of the last read of your
--     auctions (a post since the read waits for the next read); a second click on an auction whose cancel is on its
--     way sends nothing
--   * cancels do not wait for each other's answer: the next click needs only the AH's message throttle to be ready;
--     the last answered cancel's timing (the answer, the throttle ready again) is kept
--   * a bid on it (GetCancelCost above 0) needs a second click on that auction within 10 seconds (the icon turns
--     orange; Cancel undercut counts as that click while the auction is its next)
--   * Cancel undercut cancels one auction per click: the first row as shown that is undercut by a view younger than an
--     hour and has no cancel on its way; each click the next, until none is left; its number counts them; chat says
--     why nothing was cancelled
--   * away from the AH, in combat and while the AH's throttle is not ready nothing is cancelled, the icons are grey and
--     Cancel undercut is disabled; chat says why when clicked
--   * Undercut scan asks the search queue for each item of your running auctions once (items with "of the ..."
--     variants too), one after another, never while the Sell tab's request waits, its progress on its button; a click
--     while it runs stops it. It starts by itself once per AH visit, after the visit's first read of your auctions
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

-- The last chat line, without colors and the AddOn's prefix
local function Said(env)
    local line = env.printed[#env.printed]
    if not line then return nil end
    return (Plain(line):gsub("^%[[^%]]*%]%s*", ""))
end

local COLOR = { on = "0.90,0.15,0.15", armed = "1.00,0.60,0.20", off = "0.45,0.45,0.45" }

-- A row of the table with its ban icon: its colors and whether it is enabled are kept
local function RowButton(FM, env, row)
    local b = env.CreateFrame("Button")
    local icon = FM.AuctionsCreateRowButton(b)
    for _, t in ipairs(icon.paint) do
        t.SetVertexColor = function(self, red, green, blue) self.rgb = string.format("%.2f,%.2f,%.2f", red, green, blue) end
    end
    icon.SetEnabled = function(self, on) self.enabled = on end
    FM.AuctionsShowRowButton(b, row)
    return icon
end

local function Color(icon)
    return icon.paint[1].rgb
end

-- The bar above the list, shown, its buttons keeping whether they are enabled
local function Bar(FM, env)
    local f = env.CreateFrame()
    local bar = FM.AuctionsCreateBar(f, { x = 0, y = 0, w = 900 })
    for _, button in ipairs({ bar.scan, bar.next }) do button.SetEnabled = function(self, on) self.enabled = on end end
    FM.AuctionsShowBar(f, true)
    return bar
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

H.test("cancel: a ban icon cancels exactly its auction; the next one needs only the throttle, not the answer", function()
    local FM, env, r = Load()
    Read(env, r, 30, { { 101, LEATHER, 20, 50, "a", 80000 }, { 102, CLOTH, 5, 90, "a", 80000 } })
    local leather, cloth = RowButton(FM, env, Row(FM, 101)), RowButton(FM, env, Row(FM, 102))
    H.eq(Color(leather), COLOR.on, "a red icon")
    H.eq(leather.enabled, true, "enabled")
    FM.AuctionsCancelTick()
    H.eq(#env.cancels, 0, "nothing is cancelled without a click")
    FM.AuctionsRowClicked(leather)
    H.eq(table.concat(env.cancels, ","), "101", "exactly the clicked auction, by the AH's number")
    FM.AuctionsShowRowButton(leather:GetParent(), Row(FM, 101))
    H.eq(Color(leather), COLOR.off, "grey while its cancel is on its way")
    FM.AuctionsRowClicked(leather)
    H.eq(#env.cancels, 1, "a second click on it sends nothing")
    H.eq(Said(env), "Its cancel is on its way.", "and chat says why")
    -- the throttle is busy a moment after the cancel went
    env.ready = false
    FM.AuctionsRowClicked(cloth)
    H.eq(#env.cancels, 1, "not while the throttle is busy")
    H.eq(Said(env), "The AH is busy (its message throttle): a moment.", "chat says why")
    env.clock = env.clock + 0.4
    env.ready = true
    FM.AuctionsCancelTick()
    FM.AuctionsRowClicked(cloth)
    H.eq(table.concat(env.cancels, ","), "101,102", "the throttle ready: the next one goes before the first one's answer")
    env.clock = env.clock + 0.8
    env.FireEvent("AUCTION_CANCELED", 101)
    local S = FM.auctionsCancelState
    H.eq(S.pending[B(101)], nil, "the answer ends its cancel")
    H.eq(S.pending[B(102)] ~= nil, true, "the other one still waits")
    H.eq(math.abs(S.last.answer - 1.2) < 1e-6, true, "the AH answered in 1.2 s")
    H.eq(math.abs(S.last.ready - 0.4) < 1e-6, true, "its throttle was ready again after 0.4 s")
    H.eq(Row(FM, 101), nil, "the row is gone")
    for _, row in ipairs((FM.AuctionsRows())) do H.eq(row.aid == B(101), false, "no Sold or Expired row of it either") end
    H.eq(r.owned.Tester.list:find(B(101) .. ":", 1, true), nil, "off the last read")
    local last = FM.Split(r.events[#r.events], ",")
    H.eq(table.concat({ last[3], last[4], last[5], last[6], last[7] }, ","), table.concat({ "ocancel", LEATHER, B(20), B(50), B(101) }, ","),
        "logged as cancelled")
    -- no answer in 15 seconds ends it
    env.clock = env.clock + 16
    FM.AuctionsCancelTick()
    H.eq(S.pending[B(102)], nil, "given up")
    H.eq(Said(env), "Failed to cancel Silk Cloth: no answer from the AH in 15 seconds.", "and chat says why")
    -- an error of the AH ends the oldest cancel on its way
    FM.AuctionsRowClicked(RowButton(FM, env, Row(FM, 102)))
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 3)
    H.eq(S.pending[B(102)], nil, "ended")
    H.eq(Said(env), "Failed to cancel Silk Cloth: the AH said no.", "and said why")
end)

H.test("cancel: a bid on it needs a second click within 10 seconds; the icon turns orange; Cancel undercut confirms its next", function()
    local FM, env, r = Load()
    Read(env, r, 30, { { 201, LEATHER, 20, 50, "a", 80000 } })
    env.costs[201] = 300
    local icon = RowButton(FM, env, Row(FM, 201))
    FM.AuctionsRowClicked(icon)
    H.eq(#env.cancels, 0, "the first click only asks")
    H.eq(Said(env):find("the AH charges 3", 1, true) ~= nil, true, "chat names the charge")
    H.eq(Said(env):find("Click again within 10 seconds", 1, true) ~= nil, true, "and what to do")
    FM.AuctionsShowRowButton(icon:GetParent(), Row(FM, 201))
    H.eq(Color(icon), COLOR.armed, "the icon turns orange")
    FM.AuctionsRowClicked(icon)
    H.eq(table.concat(env.cancels, ","), "201", "its second click cancels")
    -- too late: the second click asks again
    env.FireEvent("AUCTION_CANCELED", 201)
    Read(env, r, 1, { { 202, LEATHER, 20, 50, "a", 80000 } })
    env.costs[202] = 300
    icon = RowButton(FM, env, Row(FM, 202))
    FM.AuctionsRowClicked(icon)
    env.clock = env.clock + 11
    FM.AuctionsRowClicked(icon)
    H.eq(table.concat(env.cancels, ","), "201", "after 10 seconds the click asks again")
    -- Cancel undercut's click on the auction armed is its second click
    r.last.t = env.clock
    Snapshot(r, LEATHER, { { 40, 500 } })
    local bar = Bar(FM, env)
    H.eq(Plain(bar.next:GetText()):find("^Cancel for 3") ~= nil, true, "Cancel undercut names the charge of its next")
    FM.AuctionsNextClicked()
    H.eq(table.concat(env.cancels, ","), "201,202", "and cancels it")
end)

H.test("cancel undercut: every undercut auction one per click in the list's order, without waiting for answers", function()
    local FM, env, r = Load()
    Read(env, r, 30, {
        { 301, LEATHER, 10, 50, "a", 5400 },  -- undercut
        { 302, CLOTH, 5, 90, "a", 5400 },     -- nobody under it
        { 303, LINEN, 4, 20, "a", 5400 },     -- undercut
        { 304, SWORD, 1, 1500, "a", 9000 },   -- undercut
        { 305, SWORD, 1, 1600, "a", 9000 },   -- the same, later in the read
    })
    Snapshot(r, LEATHER, { { 40, 100 } })
    Snapshot(r, CLOTH, { { 95, 10 } })
    Snapshot(r, LINEN, { { 15, 20 } })
    Snapshot(r, SWORD, { { 1000, 3 } })
    -- the list as shown: the second sword first
    FM.TableRowsOf = function(id)
        H.eq(id, "auctions", "the Auctions tab's list")
        local list = {}
        for _, aid in ipairs({ 301, 302, 303, 305, 304 }) do list[#list + 1] = Row(FM, aid) end -- a cancelled one is gone
        return list
    end
    FM.AuctionsTabRows()
    H.eq(FM.AuctionsSummary().toCancel, 4, "four to cancel")
    local bar = Bar(FM, env)
    H.eq(bar.next:GetText(), "Cancel undercut (4)", "its number")
    H.eq(bar.next.enabled, true, "enabled")
    for _ = 1, 4 do FM.AuctionsNextClicked() end
    H.eq(table.concat(env.cancels, ","), "301,303,305,304", "one per click, in the list's order, none waiting for an answer")
    FM.AuctionsNextClicked()
    H.eq(#env.cancels, 4, "nothing more")
    H.eq(Said(env), "The cancels of your undercut auctions are on their way.", "chat says why")
    H.eq(bar.next.enabled, false, "disabled")
    for _, id in ipairs({ 301, 303, 305, 304 }) do env.FireEvent("AUCTION_CANCELED", id) end
    FM.AuctionsNextClicked()
    H.eq(Said(env), "Nothing to cancel: none of your running auctions is undercut (by the views of the AH you have).",
        "none left")
    FM.AuctionsTabRows()
    FM.AuctionsCancelUpdate()
    H.eq(bar.next:GetText(), "Cancel undercut", "without a number")
    -- a view over an hour old: the Undercut scan first
    local FM2, env2, r2 = Load()
    r2.last.t = env2.clock - 7200
    Read(env2, r2, 180, { { 306, SWORD, 1, 1500, "a", 20000 } })
    Snapshot(r2, SWORD, { { 1000, 3 } })
    FM2.AuctionsNextClicked()
    H.eq(#env2.cancels, 0, "an old view cancels nothing")
    H.eq(Said(env2), "Nothing to cancel: 1 undercut by a view over an hour old (Undercut scan first).", "chat says so")
end)

H.test("cancel: away from the AH, in combat, with the throttle busy or a post not read yet nothing goes and chat says why", function()
    local FM, env, r = Load()
    Read(env, r, 30, { { 401, SWORD, 1, 1500, "a", 9000 } })
    Post(r, 5, LEATHER, 20, 50, "3", "c", 402) -- posted since the read
    Snapshot(r, SWORD, { { 1000, 3 } })
    local sword = Row(FM, 401)
    local bar = Bar(FM, env)
    local function Try(expect, what)
        local icon = RowButton(FM, env, sword)
        H.eq(Color(icon), COLOR.off, what .. ": the icon is grey")
        FM.AuctionsRowClicked(icon)
        H.eq(Said(env), expect, what .. ": the row's icon")
        FM.AuctionsNextClicked()
        H.eq(Said(env), expect, what .. ": Cancel undercut")
        H.eq(bar.next.enabled, false, what .. ": Cancel undercut disabled")
        H.eq(#env.cancels, 0, what .. ": nothing cancelled")
    end
    FM.ahOpen = false
    Try("Open the Auction House: cancelling works only there.", "away from the AH")
    FM.ahOpen = true
    env.InCombatLockdown = function() return true end
    Try("Not in combat: it waits for the end of the fight.", "in combat")
    env.InCombatLockdown = function() return false end
    env.ready = false
    Try("The AH is busy (its message throttle): a moment.", "the throttle")
    env.ready = true
    FM.AuctionsRowClicked(RowButton(FM, env, Row(FM, 402)))
    H.eq(Said(env), "Posted since the last read of your auctions: it can be cancelled once the AH lists it, a moment later at the AH.",
        "a post not read yet")
    env.cannot[401] = true
    FM.AuctionsRowClicked(RowButton(FM, env, sword))
    H.eq(Said(env), "The AH does not let you cancel it now: it may have sold or ended, or your auctions are not read yet.",
        "CanCancelAuction says no")
    H.eq(#env.cancels, 0, "nothing cancelled")
end)

-- The search queue stubbed: each request is kept in asked and waits ("queued") until answered
local function Queue(FM)
    local q = { asked = {}, state = {}, sellWaits = false }
    FM.ItemStacks = function(key) return key ~= SWORD end
    FM.SearchRequest = function(key, kind)
        if not FM.ahOpen then return false end
        q.asked[#q.asked + 1] = key .. ":" .. kind
        q.state[key] = "queued"
        return true
    end
    FM.SearchRequestState = function(key) return q.state[key] end
    FM.SearchRequestWaiting = function() return q.sellWaits end
    function q.Answer()
        q.state[q.asked[#q.asked]:match("^(%d+)")] = nil
        FM.AuctionsCancelTick()
    end
    return q
end

H.test("undercut scan: each item of your running auctions once, one after another, its progress on its button; a click stops it", function()
    local FM, env, r = Load()
    Read(env, r, 30, { { 501, LEATHER, 20, 50, "a", 80000 }, { 502, LEATHER, 5, 52, "a", 80000 },
        { 503, CLOTH, 4, 90, "a", 80000 }, { 504, SWORD, 1, 1500, "a", 80000 }, { 505, LINEN, 1, 30, "a", 80000 } })
    FM.dataVersion = FM.dataVersion or 0
    FM.MarkVariants(SWORD) -- its "of the ..." variants: scanned too
    local q = Queue(FM)
    local bar = Bar(FM, env)
    H.eq(bar.scan:GetText(), "Undercut scan", "its name")
    bar.scan.scripts.OnClick()
    H.eq(#q.asked, 1, "one item asked")
    H.eq(bar.scan:GetText(), "Undercut scan 1/4", "its progress on the button")
    FM.AuctionsCancelTick()
    H.eq(#q.asked, 1, "the next waits for the answer")
    q.Answer()
    H.eq(#q.asked, 2, "the next one")
    -- the Sell tab's request waits: it goes first
    q.state[q.asked[2]:match("^(%d+)")] = nil
    q.sellWaits = true
    FM.AuctionsCancelTick()
    H.eq(#q.asked, 2, "the scan waits for the Sell tab's request")
    q.sellWaits = false
    FM.AuctionsCancelTick()
    H.eq(#q.asked, 3, "then goes on")
    q.Answer()
    q.Answer()
    q.Answer()
    local asked = {}
    for i, a in ipairs(q.asked) do asked[i] = a end
    table.sort(asked)
    H.eq(table.concat(asked, ","), table.concat({ LEATHER .. ":c", SWORD .. ":i", LINEN .. ":c", CLOTH .. ":c" }, ","),
        "each item once, an item sold per auction as one, the item with variants too")
    local S = FM.auctionsCancelState
    H.eq(S.scan, nil, "done")
    H.eq(S.scanned.items, 4, "its result for the tooltip")
    H.eq(S.scanned.stopped, nil, "went through")
    H.eq(bar.scan:GetText(), "Undercut scan", "the button is back")
    H.eq(#env.printed, 0, "no chat line")
    bar.scan.scripts.OnClick()
    bar.scan.scripts.OnClick()
    H.eq(S.scan, nil, "a click while it runs stops it")
    H.eq(S.scanned.stopped, "you stopped it", "and its result says so")
    FM.AuctionsCancelTick()
    H.eq(#q.asked, 5, "nothing more is asked")
    -- away from the AH it does not start
    FM.ahOpen = false
    bar.scan.scripts.OnClick()
    H.eq(S.scan, nil, "not started")
    H.eq(Said(env), "Open the Auction House: Undercut scan works only there.", "chat says why")
end)

H.test("undercut scan: starts by itself once per AH visit, after the visit's first read of your auctions", function()
    local FM, env, r = Load()
    Read(env, r, 30, { { 601, LEATHER, 20, 50, "a", 80000 }, { 602, CLOTH, 4, 90, "a", 80000 } })
    local q = Queue(FM)
    env.FireEvent("AUCTION_HOUSE_SHOW")
    FM.AuctionsCancelTick()
    H.eq(#q.asked, 0, "the read of the visit before does not start it")
    Read(env, r, 0, { { 601, LEATHER, 20, 50, "a", 80000 }, { 602, CLOTH, 4, 90, "a", 80000 } })
    FM.AuctionsCancelTick()
    H.eq(#q.asked, 1, "this visit's read starts it")
    q.Answer()
    q.Answer()
    FM.AuctionsCancelTick()
    H.eq(#q.asked, 2, "both items")
    H.eq(FM.auctionsCancelState.scan, nil, "done")
    Read(env, r, 0, { { 601, LEATHER, 20, 50, "a", 80000 } })
    FM.AuctionsCancelTick()
    H.eq(#q.asked, 2, "once per visit: the next read does not start it again")
    -- the next visit
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    env.clock = env.clock + 600
    env.FireEvent("AUCTION_HOUSE_SHOW")
    Read(env, r, 0, { { 601, LEATHER, 20, 50, "a", 80000 } })
    FM.AuctionsCancelTick()
    H.eq(#q.asked, 3, "again at the next visit")
    -- the AH closes while it runs: it stops
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    H.eq(FM.auctionsCancelState.scan, nil, "stopped")
    H.eq(FM.auctionsCancelState.scanned.stopped, "the Auction House closed", "and says why")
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
    FM.AuctionsHints(tip, leather)
    H.eq(Has(tip, "Ban icon: cancel it at the AH"), true, "the hint")
    tip = Tip()
    FM.AuctionsTooltipLines(tip, Row(FM, 602))
    H.eq(Has(tip, "Sells in:  not measured yet"), true, "no rate")
    -- Cancel undercut takes every undercut one, in time or not
    FM.AuctionsTabRows()
    H.eq(FM.AuctionsSummary().toCancel, 3, "three undercut auctions to cancel")
    H.eq(Plain(FM.AuctionsFooterNote(true)):find("3 running, 3 undercut", 1, true) ~= nil, true, "the footer")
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
    H.eq(table.concat(states, ","), B(702) .. ":run:3", "only the other auction runs, no Sold of the cancelled one")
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

-- Review round 2 of PR 125: a cancelled auction's row left the list at once and the rows under it moved up under the
-- pointer, so the next click could cancel another auction than the one it aimed at
H.test("cancel: after a ban icon's click the rows stay where they are until the pointer leaves the list", function()
    local FM, env, r = Load()
    Read(env, r, 30, { { 501, LEATHER, 20, 50, "a", 80000 }, { 502, CLOTH, 5, 90, "a", 70000 }, { 503, LINEN, 5, 10, "a", 60000 } })
    FM.TableTabShown = function() return "auctions" end
    local draws = 0
    -- ui/Table.lua's FM.RefreshTable: it waits while FM.AuctionsHold says so
    FM.RefreshTable = function()
        if FM.AuctionsHold() then return end
        draws = draws + 1
    end
    local icons = { RowButton(FM, env, Row(FM, 501)), RowButton(FM, env, Row(FM, 502)), RowButton(FM, env, Row(FM, 503)) }
    for _, icon in ipairs(icons) do
        local b = icon:GetParent()
        b.IsVisible = function() return true end
        b.IsMouseOver = function(self) return env.hover == self end
    end
    env.hover = icons[1]:GetParent()
    FM.RefreshTable()
    H.eq(draws, 1, "before a click the table draws")
    FM.AuctionsRowClicked(icons[1])
    env.FireEvent("AUCTION_CANCELED", 501)
    env.FlushTimers()
    H.eq(Row(FM, 501), nil, "the auction is cancelled")
    H.eq(draws, 1, "its row stays while the pointer is over the list")
    FM.AuctionsShowRowButton(icons[1]:GetParent(), icons[1].row)
    H.eq(Color(icons[1]), COLOR.off, "its icon grey")
    FM.AuctionsRowClicked(icons[1])
    H.eq(#env.cancels, 1, "a click on it sends nothing")
    H.eq(Said(env), "Cancelled: the row leaves the list when the pointer leaves it.", "chat says why")
    -- the pointer moves to the next row: the icon there is still that row's auction
    env.hover = icons[2]:GetParent()
    FM.AuctionsCancelTick()
    H.eq(draws, 1, "still over the list")
    FM.AuctionsRowClicked(icons[2])
    H.eq(table.concat(env.cancels, ","), "501,502", "the auction it aimed at")
    -- the pointer leaves the list: the redraw that waited
    env.hover = nil
    FM.AuctionsCancelTick()
    H.eq(draws, 2, "drawn once the pointer left")
    FM.RefreshTable()
    H.eq(draws, 3, "no wait without a click")
    -- Cancel undercut never takes an auction cancelled this visit (a list drawn before its answer)
    Snapshot(r, LINEN, { { 5, 3 } })
    local row = Row(FM, 503)
    H.eq(FM.AuctionsNextUndercut().aid, row.aid, "undercut: Cancel undercut's next")
    FM.auctionsCancelState.done[row.aid] = true
    H.eq(FM.AuctionsNextUndercut(), nil, "cancelled this visit: not taken again")
    H.eq(FM.AuctionsRowBlocked(row) ~= nil, true, "nor by its icon")
end)

-- Review round 3 of PR 125: a cancel of Cancel undercut (no ban icon clicked), or one answered after the pointer came
-- back to the list, redrew the list under the pointer
H.test("cancel: a cancel's answer keeps the rows under the pointer too (Cancel undercut, or the pointer back on the list)", function()
    local FM, env, r = Load()
    Read(env, r, 30, { { 601, LEATHER, 20, 50, "a", 80000 }, { 602, CLOTH, 5, 90, "a", 70000 }, { 603, LINEN, 5, 10, "a", 60000 } })
    Snapshot(r, LEATHER, { { 40, 3 } })
    FM.TableTabShown = function() return "auctions" end
    local draws = 0
    FM.RefreshTable = function()
        if FM.AuctionsHold() then return end
        draws = draws + 1
    end
    local icons = { RowButton(FM, env, Row(FM, 601)), RowButton(FM, env, Row(FM, 602)), RowButton(FM, env, Row(FM, 603)) }
    for _, icon in ipairs(icons) do
        local b = icon:GetParent()
        b.IsVisible = function() return true end
        b.IsMouseOver = function(self) return env.hover == self end
    end
    -- Cancel undercut on the bar, then the pointer to the list before the answer
    FM.AuctionsNextClicked()
    H.eq(table.concat(env.cancels, ","), "601", "the undercut leather")
    env.hover = icons[3]:GetParent()
    FM.AuctionsCancelTick()
    env.FireEvent("AUCTION_CANCELED", 601)
    env.FlushTimers()
    H.eq(draws, 0, "the answer does not redraw the rows under the pointer")
    env.hover = nil
    FM.AuctionsCancelTick()
    H.eq(draws, 1, "drawn once the pointer left")
    -- a ban icon's click, the pointer off the list and back before the answer
    env.hover = icons[2]:GetParent()
    FM.AuctionsRowClicked(icons[2])
    env.hover = nil
    FM.AuctionsCancelTick()
    env.hover = icons[3]:GetParent()
    FM.AuctionsCancelTick()
    env.FireEvent("AUCTION_CANCELED", 602)
    env.FlushTimers()
    H.eq(draws, 1, "the answer waits for the pointer to leave")
    -- an answer while the pointer is elsewhere draws at once
    env.hover = nil
    FM.AuctionsCancelTick()
    H.eq(draws, 2, "drawn")
    FM.AuctionsRowClicked(icons[3])
    FM.AuctionsCancelTick()
    env.FireEvent("AUCTION_CANCELED", 603)
    env.FlushTimers()
    H.eq(draws, 3, "the pointer off the list: drawn with the answer")
end)

-- ForeverFreeMarket ui/AuctionsCancel.lua and its parts in ui/Auctions.lua and scan/Ledger.lua: cancelling your auctions
-- from the Auctions tab (FRV-51, revised after the maintainer's in-game test), on the test Auction House (tests/lib/test_ah.lua).
-- Rules:
--   * a row's ban icon cancels exactly its auction, from its click only; only an auction of the last read of your
--     auctions (a post since the read waits for the next read); a second click on an auction whose cancel is on its
--     way sends nothing; a click cancels only the auction its row had when the left button went down: after a redraw
--     before the release (another auction under the icon) nothing goes and chat says so (FRV-315)
--   * a click calls CancelAuction whether the AH's message throttle is busy or not (FRV-1007; what the client does with such a
--     call: ahclicks_test.lua), and
--     cancels do not wait for each other's answer; the last answered one's timing (how long it waited for the throttle, the
--     answer, the throttle ready again) is kept
--   * a cancel ends by AUCTION_CANCELED of its auction or by a list of your auctions, by nothing else (FRV-1039): a dropped
--     message, an error or 15 s without an answer are said and your auctions asked for again (cancelopen_test.lua)
--   * a row's icon has one look per state: red, orange (a bid's second click waits), dots (on its way), the row dimmed with
--     "Cancelled", grey (cannot be cancelled); the busy throttle changes none
--   * a bid on it (GetCancelCost above 0) needs a second click on that auction within 10 seconds (the icon turns
--     orange; Cancel undercut counts as that click while the auction is its next)
--   * Cancel undercut cancels one auction per click: the first row as shown that is undercut by a view of the last 5
--     minutes (FRV-1040), has no cancel on its way and the AH lets go; each click the next, until none is left; its number counts
--     exactly these of the rows shown; chat says why nothing was cancelled. Others at the same price who may sell first are
--     no undercut it takes: where no scan can tell, chat sends you to none (FRV-1142)
--   * away from the AH and in combat nothing is cancelled, the icons are grey and Cancel undercut is disabled; chat says why
--     when clicked
--   * while a cancel is on its way and a moment after a click here background searches wait (FM.AuctionsCancelling; the
--     queue's side: searchqueue_test.lua)
--   * Undercut scan asks the search queue for each item of your running auctions once (items with "of the ..."
--     variants too), one after another, never while the Sell tab's request waits, its progress on its button; a click
--     while it runs stops it. It starts by itself once per AH visit, after the visit's first read of your auctions,
--     unless "Undercut scan when the AH opens" is off (FRV-596); the button starts it either way.
--   * from the AH's opening until that scan is through (or stopped, or nothing came for 30 seconds, a deep scan's time
--     apart, and Auctionator's for 3 minutes of the visit at most, FRV-1094) the icons and Cancel undercut are grey and say why; then they turn red once and stay red, whatever searches
--     and scans follow (FRV-1007, the maintainer's feedback of 25 Dec 2026)
--     Its result counts the items answered in full and names, for its tooltip, those whose answer was only a first
--     batch with all of it under your price and those that got no answer (FRV-315)
--   * "Total on AH: 46s 0c (incoming 1g 2s 3c)" over Cancel undercut (FRV-1127): the sums of every auction, also of rows the
--     search hides; no brackets without a sale, hidden until your auctions were read once; its tooltip splits incoming into
--     what is on its way and what waits in the mailbox (its size and room: ahtexts_test.lua)
--   * Sells in = Ahead plus your units at the units sold per 12h, against the time left (not known without a rate);
--     the tooltip says it and what a cancel costs (the deposit, the AH's charge for a bid)
--   * AUCTION_CANCELED takes the auction off the last read and logs it as cancelled at once (from its post when the
--     read did not have it yet), so the row goes and a later read takes it for neither sold nor gone; sold rows of a
--     stack sold in parts stay. The first read after the cancel takes the units of the auction's new sold rows (bought
--     before the cancel) off its line, once; an auction of several units gets that read a few seconds after the cancel
--     (FRV-315)

local H = require("harness")
local AH = require("test_ah")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "core/FitText.lua", "scan/Diff.lua", "scan/AHTraffic.lua", "scan/AHClicks.lua",
    "scan/Ledger.lua", "scan/SearchQueue.lua", "trade/Pool.lua",
    "trade/Variants.lua", "ui/Auctions.lua", "ui/AuctionsKept.lua", "ui/AuctionsCancel.lua" }
local B = F.Base36
local NOW = 400000 -- minutes since FM.EPOCH
local LEATHER, SWORD, CLOTH, LINEN = "2318", "2488", "4306", "2589"

local FRAME = 1 / 16 -- (a length the clock adds up without rounding, so whole seconds are exact)

-- The AH open with its throttle ready. It takes the next message `free` (0.5) seconds after a cancel went out, and answers
-- the cancel after `answer` (1.25) seconds; the units sold per 12h of each item from env.rates
local function Load(free, answer)
    local w = AH.With(FILES, { wholeSeconds = true, frame = FRAME, silentFree = free or 0.5,
        delay = { cancel = { answer or 1.25, answer or 1.25, answer or 1.25 } }, items = {
            [4306] = { name = "Silk Cloth", stack = 20, vendor = 10, class = 7 },
            [2488] = { name = "Short Sword", stack = 1, vendor = 300, class = 2, gear = true, level = 22 } } })
    local FM, env = w.FM, w.env
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW * 60
    FM.PlayerName = function() return "Tester" end
    local r = FM.R()
    r.names[LEATHER], r.names[SWORD], r.names[CLOTH], r.names[LINEN] = "Light Leather", "Short Sword", "Silk Cloth", "Linen Cloth"
    r.last = { t = env.clock - 120, fp = {} } -- a deep scan 2 minutes ago
    env.rates = {}
    FM.ahOpen = true
    FM.SoldRate = function(key) return env.rates[key] end -- trade/calc/ is not loaded
    FM.TableTipHook = function() end -- ui/Filters.lua neither (the buttons' tooltips)
    FM.TableTip, FM.TableTipAgain = function(frame, show) frame.tipShow = show end, function() end
    -- these two stand for clicks: what they call at the AH is called from one
    for _, name in ipairs({ "AuctionsRowClicked", "AuctionsNextClicked" }) do
        local click = FM[name]
        FM[name] = function(...)
            w.inClick = true
            click(...)
            w.inClick = nil
        end
    end
    return FM, env, r, w
end

-- You open and leave the Auction House (scan/DeepScan.lua, which keeps FM.ahOpen, is not loaded)
local function OpenAH(w)
    w.FM.ahOpen = true
    w.Fire("AUCTION_HOUSE_SHOW")
end
local function CloseAH(w)
    w.FM.ahOpen = false
    w.Fire("AUCTION_HOUSE_CLOSED")
end

-- A long wait, in steps of a second
local function Wait(w, seconds)
    w.o.frame = 1
    w.Run(seconds)
    w.o.frame = FRAME
end

-- The auctions the AH was asked to cancel, in order
local function Cancels(w)
    local ids = {}
    for i, call in ipairs(w.Calls("CancelAuction")) do ids[i] = call.args[1] end
    return ids
end

-- You cancel an auction in Blizzard's own window, and the answer comes
local function CancelElsewhere(w, id)
    w.inClick = true
    w.env.C_AuctionHouse.CancelAuction(id)
    w.inClick = nil
    H.eq(w.Until(function() return w.server.auctions[id].died ~= nil end, 3), true, "cancelled")
end

-- Your auctions on the server are exactly these from now on, { aid, key, qty, buyout, status, seconds left }, and the list
-- of them is asked for and read; the saved read is then set back by `ago` minutes
local function Read(w, r, ago, entries)
    local runs = {}
    for _, e in ipairs(entries) do
        local id, sold = e[1], e[5] == "s"
        if sold or not w.server.auctions[id] then
            w.MyAuction(tonumber(e[2]), e[4], e[3], nil, { id = id, left = e[6], sold = sold })
        end
        if not sold then runs[id] = true end
    end
    for id, a in pairs(w.server.auctions) do
        if not runs[id] and not a.died then a.died = w.env.clock end
    end
    H.eq(w.Owned(), true, "the list came")
    w.Run(0.625) -- (it is read half a second later)
    r.owned.Tester.t = r.owned.Tester.t - ago * 60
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
local DOTS, CANCELLED = ". . .", "Cancelled"

-- A row of the table with its ban icon: its colors and whether it is enabled are kept
local function RowButton(FM, env, row)
    local b = env.CreateFrame("Button")
    b.SetAlpha = function(self, alpha) self.alpha = alpha end
    local icon = FM.AuctionsCreateRowButton(b)
    for _, t in ipairs(icon.paint) do
        t.SetVertexColor = function(self, red, green, blue) self.rgb = string.format("%.2f,%.2f,%.2f", red, green, blue) end
    end
    icon.SetEnabled = function(self, on) self.enabled = on end
    FM.AuctionsShowRowButton(b, row)
    return icon
end

-- What an icon shows: its color, or the words in its place
local function Color(icon)
    local text = Plain(icon.text:GetText())
    H.eq(icon.paint[1]:IsShown(), text == "", "the sign or words, never both")
    return text ~= "" and text or icon.paint[1].rgb
end

-- The bar above the list, shown, its buttons keeping whether they are enabled
local function Bar(FM, env)
    local f = env.CreateFrame()
    local bar = FM.AuctionsCreateBar(f, { x = 0, y = 0, w = 900, totalY = 40, totalFrom = 200 })
    for _, button in ipairs({ bar.scan, bar.next }) do button.SetEnabled = function(self, on) self.enabled = on end end
    bar.IsVisible = function() return true end
    FM.AuctionsShowBar()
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

-- A click on a ban icon: the left mouse button down on its row, then its release (FRV-315: a click cancels only the
-- auction its row had at the press)
local function Click(FM, icon)
    FM.AuctionsRowPressed(icon, "LeftButton")
    FM.AuctionsRowClicked(icon)
end

H.test("cancel: a ban icon cancels exactly its auction; the next one waits for neither the answer nor the throttle", function()
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 101, LEATHER, 20, 50, "a", 80000 }, { 102, CLOTH, 5, 90, "a", 80000 } })
    local leather, cloth = RowButton(FM, env, Row(FM, 101)), RowButton(FM, env, Row(FM, 102))
    H.eq(Color(leather), COLOR.on, "a red icon")
    H.eq(leather.enabled, true, "enabled")
    FM.AuctionsCancelTick()
    H.eq(#Cancels(w), 0, "nothing is cancelled without a click")
    Click(FM, leather)
    H.eq(table.concat(Cancels(w), ","), "101", "exactly the clicked auction, by the AH's number")
    FM.AuctionsShowRowButton(leather:GetParent(), Row(FM, 101))
    H.eq(Color(leather), DOTS, "dots while its cancel is on its way")
    H.eq(leather.enabled, true, "a click on them says what they mean")
    Click(FM, leather)
    H.eq(#Cancels(w), 1, "a second click on it sends nothing")
    H.eq(Said(env), "Already cancelling: its cancel is on its way.", "and chat says why")
    -- the throttle is busy a moment after the cancel went: the next click goes all the same (FRV-1007)
    w.Run(0.125)
    H.eq(env.C_AuctionHouse.IsThrottledMessageSystemReady(), false, "(the throttle is busy)")
    FM.AuctionsShowRowButton(cloth:GetParent(), Row(FM, 102))
    H.eq(Color(cloth), COLOR.on, "the busy throttle changes no icon")
    Click(FM, cloth)
    H.eq(table.concat(Cancels(w), ","), "101,102", "before the first one's answer and with the throttle busy")
    w.nextLost.cancel, w.nextLost.owned = true, true -- (neither the second one's answer nor the list asked for next comes)
    w.Run(1)
    local S = FM.auctionsCancelState
    H.eq(S.pending[B(101)] ~= nil, true, "no answer yet")
    w.Run(0.125)
    H.eq(S.pending[B(101)], nil, "the answer ends its cancel")
    H.eq(S.pending[B(102)] ~= nil, true, "the other one still waits")
    H.eq(S.last.answer, 1.25, "the AH answered in 1.25 s")
    H.eq(S.last.ready, 1, "its throttle was ready again after 1 s: half a second for each of the two messages")
    H.eq(Row(FM, 101), nil, "the row is gone")
    for _, row in ipairs((FM.AuctionsRows())) do H.eq(row.aid == B(101), false, "no Sold or Expired row of it either") end
    H.eq(r.owned.Tester.list:find(B(101) .. ":", 1, true), nil, "off the last read")
    local last = FM.Split(r.events[#r.events], ",")
    H.eq(table.concat({ last[3], last[4], last[5], last[6], last[7] }, ","), table.concat({ "ocancel", LEATHER, B(20), B(50), B(101) }, ","),
        "logged as cancelled")
    -- no answer in 15 seconds since the last one's: said, and it goes on
    w.Run(15)
    FM.AuctionsCancelTick()
    H.eq(Said(env), "Already cancelling: its cancel is on its way.", "15 seconds: nothing said")
    w.Run(1)
    FM.AuctionsCancelTick()
    H.eq(S.pending[B(102)] ~= nil, true, "still on its way")
    H.eq(Said(env), "No answer yet to the cancel of Silk Cloth: your auctions are read again to see.", "chat says what is known")
    -- the game blocked the call (a press of the action key, FRV-505): it can be cancelled again at once
    FM.AuctionsCancelDropped()
    H.same({ S.pending[B(102)] or "none", Said(env) }, { "none", "Failed to cancel Silk Cloth: the game blocked the call." }, "blocked")
    local n = #Cancels(w)
    Click(FM, RowButton(FM, env, Row(FM, 102)))
    H.eq(#Cancels(w), n + 1, "the next click cancels")
end)

H.test("cancel: a bid on it needs a second click within 10 seconds; the icon turns orange; Cancel undercut confirms its next", function()
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 201, LEATHER, 20, 50, "a", 80000 } })
    w.cancelCosts[201] = 300
    local icon = RowButton(FM, env, Row(FM, 201))
    Click(FM, icon)
    H.eq(#Cancels(w), 0, "the first click only asks")
    H.eq(Said(env):find("the AH charges 3", 1, true) ~= nil, true, "chat names the charge")
    H.eq(Said(env):find("Click again within 10 seconds", 1, true) ~= nil, true, "and what to do")
    FM.AuctionsShowRowButton(icon:GetParent(), Row(FM, 201))
    H.eq(Color(icon), COLOR.armed, "the icon turns orange")
    Click(FM, icon)
    H.eq(table.concat(Cancels(w), ","), "201", "its second click cancels")
    -- too late: the second click asks again
    w.Run(1.25)
    H.eq(Row(FM, 201), nil, "cancelled")
    Read(w, r, 1, { { 202, LEATHER, 20, 50, "a", 80000 } })
    w.cancelCosts[202] = 300
    icon = RowButton(FM, env, Row(FM, 202))
    Click(FM, icon)
    w.Run(11)
    Click(FM, icon)
    H.eq(table.concat(Cancels(w), ","), "201", "after 10 seconds the click asks again")
    -- Cancel undercut's click on the auction armed is its second click
    r.last.t = FM.Now()
    Snapshot(r, LEATHER, { { 40, 500 } })
    local bar = Bar(FM, env)
    H.eq(Plain(bar.next:GetText()):find("^Cancel for 3") ~= nil, true, "Cancel undercut names the charge of its next")
    FM.AuctionsNextClicked()
    H.eq(table.concat(Cancels(w), ","), "201,202", "and cancels it")
end)

H.test("cancel: a bid's charge is read again at the second click; another one is told and asks anew (FRV-1040)", function()
    local FM, env, r, w = Load()
    Read(w, r, 1, { { 101, SWORD, 1, 1500, "a", 80000 } })
    w.cancelCosts[101] = 300
    local icon = RowButton(FM, env, Row(FM, 101))
    Click(FM, icon)
    w.Run(4)
    w.cancelCosts[101] = 900 -- a higher bid meanwhile
    FM.AuctionsShowRowButton(icon:GetParent(), Row(FM, 101))
    Click(FM, icon)
    H.eq(#Cancels(w), 0, "nothing goes at a charge nobody was told")
    H.eq(Said(env):find("the AH charges 9", 1, true) ~= nil and Said(env):find("not 3", 1, true) ~= nil, true, "chat names both: " .. Said(env))
    Click(FM, icon)
    H.eq(table.concat(Cancels(w), ","), "101", "the next click takes the one it told")
end)

H.test("cancel undercut: an old Yes that this visit's scan could not renew cancels nothing (FRV-1040)", function()
    local FM, env, r, w = Load()
    Post(r, 180, LEATHER, 20, 50, "3", "c", 101)
    Read(w, r, 1, { { 101, LEATHER, 20, 50, "a", 80000 } })
    r.last.t = env.clock - 59 * 60 -- the only view of the item
    Snapshot(r, LEATHER, { { 40, 3 } })
    local bar = Bar(FM, env)
    FM.AuctionsNextClicked()
    H.eq(#Cancels(w), 0, "nothing cancelled on a view 59 minutes old")
    H.eq(bar.next:GetText(), "Cancel undercut (1 old)", "the button says how many wait for a scan")
end)

H.test("cancel undercut: every undercut auction one per click in the list's order, without waiting for answers", function()
    local FM, env, r, w = Load(0.5, 6)
    Read(w, r, 30, {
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
    local bar = Bar(FM, env)
    H.eq(bar.next:GetText(), "Cancel undercut (4)", "its number")
    H.eq(bar.next.enabled, true, "enabled")
    for _ = 1, 4 do
        FM.AuctionsNextClicked()
        w.Until(function() return not FM.AHClickWaits() end, 2) -- (the client keeps one click's message, FRV-1041)
    end
    H.eq(#w.server.cancelled, 0, "no answer so far")
    H.eq(table.concat(Cancels(w), ","), "301,303,305,304", "one per click, in the list's order, none waiting for an answer")
    FM.AuctionsNextClicked()
    H.eq(#Cancels(w), 4, "nothing more")
    H.eq(Said(env), "Already cancelling: the cancels of your undercut auctions are on their way.", "chat says why")
    H.eq(bar.next.enabled, false, "disabled")
    w.Run(8)
    H.eq(#w.server.cancelled, 4, "all cancelled")
    r.last.t = env.clock - 600
    FM.AuctionsNextClicked()
    H.eq(Said(env), "Nothing to cancel: none of your running auctions is known to be undercut, Undercut of 1 is \"?\" (Undercut scan first).",
        "none left, the silk's view is too old to say nobody is cheaper")
    r.last.t = env.clock - 60
    FM.AuctionsNextClicked()
    H.eq(Said(env), "Nothing to cancel: none of your running auctions is undercut (by the views of the AH you have).",
        "none left")
    FM.AuctionsTabRows()
    FM.AuctionsCancelUpdate()
    H.eq(bar.next:GetText(), "Cancel undercut", "without a number")
    -- a view over 5 minutes old: the Undercut scan first
    local FM2, env2, r2, w2 = Load()
    r2.last.t = env2.clock - 360
    Read(w2, r2, 180, { { 306, SWORD, 1, 1500, "a", 20000 } })
    Snapshot(r2, SWORD, { { 1000, 3 } })
    FM2.AuctionsNextClicked()
    H.eq(#Cancels(w2), 0, "an old view cancels nothing")
    H.eq(Said(env2), "Nothing to cancel: 1 older than 5 minutes: scan first.", "chat says so")
    -- a fresh one beside it: the button takes that one alone and tells of the other (FRV-1040)
    Read(w2, r2, 180, { { 306, SWORD, 1, 1500, "a", 20000 }, { 307, LEATHER, 20, 50, "a", 20000 } })
    FM2.live = { [LEATHER] = { t = env2.clock - 300, kind = "c", ladder = { { 40, 3 } }, qty = 3 } }
    FM2.AuctionsTabRows()
    local bar2 = Bar(FM2, env2)
    H.eq(bar2.next:GetText(), "Cancel undercut (1, 1 old)", "both numbers")
    FM2.AuctionsNextClicked()
    H.eq(table.concat(Cancels(w2), ","), "307", "the one of the last 5 minutes")
    FM2.AuctionsNextClicked()
    H.eq(#Cancels(w2), 1, "never the old one")
    Click(FM2, RowButton(FM2, env2, Row(FM2, 306)))
    H.eq(table.concat(Cancels(w2), ","), "307,306", "its own icon does")
end)

H.test("cancel: away from the AH, in combat or of a post not read yet nothing goes and chat says why", function()
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 401, SWORD, 1, 1500, "a", 9000 } })
    Post(r, 5, LEATHER, 20, 50, "3", "c", 402) -- posted since the read
    Snapshot(r, SWORD, { { 1000, 3 } })
    local sword = Row(FM, 401)
    local bar = Bar(FM, env)
    local function Try(expect, what)
        local icon = RowButton(FM, env, sword)
        H.eq(Color(icon), COLOR.off, what .. ": the icon is grey")
        Click(FM, icon)
        H.eq(Said(env), expect, what .. ": the row's icon")
        FM.AuctionsNextClicked()
        H.eq(Said(env), expect, what .. ": Cancel undercut")
        H.eq(bar.next.enabled, false, what .. ": Cancel undercut disabled")
        H.eq(#Cancels(w), 0, what .. ": nothing cancelled")
    end
    FM.ahOpen = false
    Try("Open the Auction House: cancelling works only there.", "away from the AH")
    FM.ahOpen = true
    env.InCombatLockdown = function() return true end
    Try("Not in combat: it waits for the end of the fight.", "in combat")
    env.InCombatLockdown = function() return false end
    Click(FM, RowButton(FM, env, Row(FM, 402)))
    H.eq(Said(env), "Posted since the last read of your auctions: it can be cancelled once the AH lists it, a moment later at the AH.",
        "a post not read yet")
    w.cannotCancel[401] = true
    Click(FM, RowButton(FM, env, sword))
    H.eq(Said(env), "The AH does not let you cancel it now: it may have sold or ended, or your auctions are not read yet.",
        "CanCancelAuction says no")
    H.eq(#Cancels(w), 0, "nothing cancelled")
    -- nor does Cancel undercut count or take it
    FM.AuctionsCancelUpdate()
    H.same({ bar.next:GetText(), bar.next.enabled }, { "Cancel undercut", false }, "not counted")
    FM.AuctionsNextClicked()
    H.eq(Said(env), "Nothing to cancel: the AH does not let you cancel the undercut ones of your running auctions now (1).", "chat says why")
end)

H.test("cancel: ten quick clicks with the throttle busy cancel ten auctions, once each; their rows say Cancelled (FRV-1007)", function()
    local FM, env, r, w = Load(1)
    local entries = {}
    for i = 1, 10 do entries[i] = { 100 + i, SWORD, 1, 1500 + i, "a", 80000 } end
    Read(w, r, 30, entries)
    w.Hold(true) -- an Undercut scan's search is on its way
    local icons = {}
    for i = 1, 10 do icons[i] = RowButton(FM, env, Row(FM, 100 + i)) end
    H.eq(FM.AuctionsCancelling(), false, "nothing on its way: background searches go")
    -- the client keeps one click's message and sends it a second later: each click follows as soon as the one before it has left
    local start = env.clock
    for i = 1, 10 do
        H.eq(env.C_AuctionHouse.IsThrottledMessageSystemReady(), false, "busy at every click")
        H.eq(Color(icons[i]), COLOR.on, "the next icon stays red")
        w.nextLate.cancel = 8 + 1.5 * i -- (the AH answers one every 2.5 seconds, the first after the last click)
        Click(FM, icons[i])
        FM.AuctionsShowRowButton(icons[i]:GetParent(), icons[i].row)
        H.eq(Color(icons[i]), DOTS, "dots at once")
        Click(FM, icons[i])
        H.eq(Said(env), "Already cancelling: its cancel is on its way.", "a second click on it is told so")
        if i < 10 then
            Click(FM, icons[i + 1])
            H.eq(Said(env), FM.AH_LAST_CLICK, "a click on the next one too soon after it: chat says so (FRV-1041)")
        end
        H.eq(#Cancels(w), i, "each once, those clicks send nothing")
        w.Run(1)
        if i == 1 then w.Hold(false) end
        H.eq(FM.AHClickWaits(), false, "it has left")
    end
    H.eq(#Cancels(w), 10, "ten cancels")
    H.eq(FM.AuctionsCancelling(), true, "background searches wait")
    local S = FM.auctionsCancelState
    -- each is answered in its turn, the last one 23 seconds after it went out: none is given up
    local printed = #env.printed
    for i = 1, 10 do
        while env.clock < start + 8 + 2.5 * i do
            H.eq(#w.server.cancelled, i - 1, "not answered yet")
            w.Run(0.25)
            FM.AuctionsCancelTick()
        end
        FM.AuctionsShowRowButton(icons[i]:GetParent(), icons[i].row)
        H.eq(Color(icons[i]), CANCELLED, "its row says so until it leaves the list")
        H.eq(icons[i]:GetParent().alpha < 1, true, "and is dimmed")
    end
    H.same({ next(S.pending) == nil, #env.printed - printed }, { true, 0 }, "all answered, none failed")
    H.eq(S.last.answer, 33 - 9, "the last one's answer waited for the nine before it")
    H.eq(S.last.waited, 1, "its message a second for the throttle")
    H.eq(FM.AuctionsCancelling(), false, "background searches go on")
    -- another auction in a frame that showed a cancelled one is drawn in full
    Read(w, r, 0, { { 120, SWORD, 1, 1500, "a", 80000 } })
    FM.AuctionsShowRowButton(icons[1]:GetParent(), Row(FM, 120))
    H.same({ Color(icons[1]), icons[1]:GetParent().alpha }, { COLOR.on, 1 }, "in full")
    FM.AuctionsShowRowButton(icons[2]:GetParent(), nil)
    H.eq(icons[2]:GetParent().alpha, 1, "a row of another tab too")
    -- a press alone holds the background for a moment: the click follows
    FM.AuctionsRowPressed(icons[1], "LeftButton")
    H.eq(FM.AuctionsCancelling(), true, "pressed")
    w.Run(1.625)
    H.eq(FM.AuctionsCancelling(), false, "a moment later")
end)

H.test("cancel: a message the AH dropped ends no cancel: chat says it, your auctions are asked for, the answer counts (FRV-1039)", function()
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 101, LEATHER, 20, 50, "a", 80000 }, { 102, CLOTH, 5, 90, "a", 80000 } })
    local asked = 0
    FM.AskOwned = function() asked = asked + 1 end
    local leather, cloth = RowButton(FM, env, Row(FM, 101)), RowButton(FM, env, Row(FM, 102))
    local S = FM.auctionsCancelState
    -- a dropped message while no cancel waits is somebody else's
    local printed = #env.printed
    local function OtherDropped() -- somebody's search on the busy throttle, which the client drops
        w.nextDrop = true
        env.C_AuctionHouse.SendSearchQuery({ itemID = 2589 })
        H.eq(w.nextDrop, nil, "dropped")
    end
    w.Hold(true)
    OtherDropped()
    w.Hold(false)
    H.same({ #env.printed, asked }, { printed, 0 }, "not ours: nothing said")
    Click(FM, leather) -- goes out at once
    w.Run(0.25)
    Click(FM, cloth) -- queued
    OtherDropped()
    H.same({ S.pending[B(101)] ~= nil, S.pending[B(102)] ~= nil, asked }, { true, true, 1 }, "both wait, your auctions are asked for")
    H.eq(Said(env), "The AH dropped a message, maybe the cancel of Silk Cloth: your auctions are read again to see.", "chat says what is known")
    FM.AuctionsShowRowButton(cloth:GetParent(), Row(FM, 102))
    H.eq(Color(cloth), DOTS, "dots until it is known")
    Click(FM, cloth)
    H.same({ table.concat(Cancels(w), ","), Said(env) }, { "101,102", "Already cancelling: no answer yet, your auctions are read again to see." },
        "a click sends no second one")
    w.Run(1.75)
    H.eq(#w.server.cancelled, 2, "both messages went through")
    FM.AuctionsShowRowButton(cloth:GetParent(), cloth.row)
    H.eq(Color(cloth), CANCELLED, "its answer counts")
end)

H.test("cancel: an error of the AH ends no cancel; it is shown when it can be about one the client has sent (FRV-1007, FRV-1039)", function()
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 101, LEATHER, 20, 50, "a", 80000 }, { 102, CLOTH, 5, 90, "a", 80000 } })
    env.AuctionHouseUtil = { GetErrorText = function(code) return "Error " .. code .. "." end }
    FM.AskOwned = function() end
    local S = FM.auctionsCancelState
    local leather, cloth = RowButton(FM, env, Row(FM, 101)), RowButton(FM, env, Row(FM, 102))
    w.Hold(true) -- a search is on its way
    Click(FM, leather)
    local printed = #env.printed
    w.ForeignError(3) -- the search's
    H.same({ S.pending[B(101)] ~= nil, #env.printed - printed }, { true, 0 }, "kept by the client: nothing said")
    -- it went out: the next error can be its answer
    w.Run(0.25)
    w.Hold(false)
    H.eq(S.pending[B(101)].sent ~= nil, true, "no other request since: the message sent is its own")
    Click(FM, cloth)
    w.ForeignError(3)
    H.same({ S.pending[B(101)] ~= nil, S.pending[B(102)] ~= nil }, { true, true }, "both go on")
    H.eq(Said(env), "The AH says: Error 3. Maybe about the cancel of Light Leather: your auctions are read again to see.", "its words")
    w.Run(1.25)
    FM.AuctionsShowRowButton(leather:GetParent(), leather.row)
    H.eq(Color(leather), CANCELLED, "cancelled")
end)

H.test("cancel: a sale fires AUCTION_CANCELED too (FRV-826): its row is not taken for cancelled, a stack's cancel goes on (FRV-1007)", function()
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 101, LEATHER, 20, 50, "a", 80000 }, { 102, SWORD, 1, 1500, "a", 80000 }, { 103, CLOTH, 5, 90, "a", 80000 } })
    local S = FM.auctionsCancelState
    local leather, sword = RowButton(FM, env, Row(FM, 101)), RowButton(FM, env, Row(FM, 102))
    -- a part of a stack is bought: its word and its event by hand, since their order is what this is about (w.open is not set,
    -- so the test AH says nothing of it)
    local function Bought(aid) H.eq(w.OtherBuys(aid, 2), true, "2 units bought") end
    local function Sold(aid)
        w.Fire("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", env.Enum.AuctionHouseNotification.AuctionSold, "Light Leather", aid)
    end
    -- it sells while its cancel is on its way: the word first, then the event
    Click(FM, leather)
    Bought(101)
    Sold(101)
    w.Fire("AUCTION_CANCELED", 101)
    H.same({ S.pending[B(101)] ~= nil, S.done[B(101)] or "no" }, { true, "no" }, "still on its way")
    -- the event first: taken for the cancel until the word comes
    Bought(101)
    w.Fire("AUCTION_CANCELED", 101)
    H.eq(S.done[B(101)] ~= nil, true, "taken for the cancel")
    Sold(101)
    H.same({ S.pending[B(101)] ~= nil, S.done[B(101)] or "no" }, { true, "no" }, "on its way again")
    w.Run(1.25)
    H.eq(w.server.cancelled[1].qty, 16, "the rest is cancelled")
    H.same({ S.pending[B(101)] or "none", S.done[B(101)] ~= nil }, { "none", true }, "its own answer")
    -- one unit: it sold before the cancel came
    w.Run(3) -- (the list those words asked for is read)
    Click(FM, sword)
    w.open = true -- (the test AH tells of this sale itself)
    H.eq(w.OtherBuys(102), true, "bought")
    w.Run(0.125)
    w.open = nil
    H.same({ S.pending[B(102)] or "none", Said(env) }, { "none", "Short Sword sold or ended before its cancel." }, "said so")
    w.Run(3) -- (the AH's error for its cancel comes)
    -- a cancel the AH did not answer, then a part of the stack sells: not cancelled
    local cloth = RowButton(FM, env, Row(FM, 103))
    w.nextLost.cancel, w.o.lost.owned = true, 1 -- (nor does it answer with a list of your auctions, which would tell)
    Click(FM, cloth)
    w.Run(16)
    FM.AuctionsCancelTick()
    H.eq(Said(env), "No answer yet to the cancel of Silk Cloth: your auctions are read again to see.", "no answer")
    Bought(103)
    Sold(103)
    w.Fire("AUCTION_CANCELED", 103)
    FM.AuctionsShowRowButton(cloth:GetParent(), cloth.row)
    H.eq(Color(cloth), DOTS, "its cancel is still open")
end)

H.test("cancel undercut: its number is what it would take from the rows shown; a search narrows both (FRV-1007)", function()
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 301, LEATHER, 10, 50, "a", 5400 }, { 303, LINEN, 4, 20, "a", 5400 }, { 304, SWORD, 1, 1500, "a", 9000 } })
    Snapshot(r, LEATHER, { { 40, 100 } })
    Snapshot(r, LINEN, { { 15, 20 } })
    Snapshot(r, SWORD, { { 1000, 3 } })
    local tips, lines = {}, {}
    FM.TableTipHook = function(widget, fn) tips[widget] = fn end
    env.GameTooltip = setmetatable({ AddLine = function(_, text) lines[#lines + 1] = Plain(text) end },
        { __index = function() return function() end end })
    local view = { search = {} }
    FM.AHPageView = function() return view end
    FM.TableRowsOf = function(_, _, v)
        local list = {}
        for _, row in ipairs((FM.AuctionsRows())) do
            if not v.search.auctions or row.key == LINEN then list[#list + 1] = row end
        end
        return list
    end
    local bar = Bar(FM, env)
    H.eq(bar.next:GetText(), "Cancel undercut (3)", "all three")
    tips[bar.next](bar.next)
    H.eq(table.concat(lines, " "):find("A search is on", 1, true), nil, "no word of a search")
    view.search.auctions = "linen"
    FM.AuctionsCancelUpdate()
    H.eq(bar.next:GetText(), "Cancel undercut (1)", "one of the rows shown")
    tips[bar.next](bar.next)
    H.eq(table.concat(lines, " "):find("A search is on: only the rows it shows are counted and cancelled.", 1, true) ~= nil, true, "the tooltip says so")
    -- the busy throttle neither disables it nor stops it
    w.Hold(true)
    FM.AuctionsCancelUpdate()
    H.eq(bar.next.enabled, true, "enabled")
    FM.AuctionsNextClicked()
    H.eq(table.concat(Cancels(w), ","), "303", "the linen")
    H.same({ bar.next:GetText(), bar.next.enabled }, { "Cancel undercut", false }, "on its way: counted no more, nothing left of the rows shown")
    view.search.auctions = nil
    FM.AuctionsCancelUpdate()
    H.same({ bar.next:GetText(), bar.next.enabled }, { "Cancel undercut (2)", true }, "the other two")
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
    FM.SearchRequestState = function(key, who) return who == "undercut" and q.state[key] or nil end
    -- the item asked last answered: how = nil a full answer (FM.live), "partial" the first batch of a longer one
    -- (FM.livePartial), "none" no answer (the queue gave it up); ladder = others' { unit, units } levels
    function q.Answer(how, ladder)
        local key = q.asked[#q.asked]:match("^(%d+)")
        q.state[key] = nil
        if how ~= "none" then
            local list = how == "partial" and "livePartial" or "live"
            FM[list] = FM[list] or {}
            FM[list][key] = { t = FM.Now(), ladder = ladder or {}, qty = 0, kind = FM.ItemStacks(key) and "c" or "i",
                partial = how == "partial" or nil }
        end
        FM.AuctionsCancelTick()
    end
    return q
end

H.test("undercut scan: each item of your running auctions once, one after another, its progress on its button; a click stops it", function()
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 501, LEATHER, 20, 50, "a", 80000 }, { 502, LEATHER, 5, 52, "a", 80000 },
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
    q.Answer() -- (that a row you look at on Buy or Sell goes first is the queue's rule: searchqueue_test.lua)
    H.eq(#q.asked, 3, "goes on")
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
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 601, LEATHER, 20, 50, "a", 80000 }, { 602, CLOTH, 4, 90, "a", 80000 } })
    local q = Queue(FM)
    OpenAH(w)
    FM.AuctionsCancelTick()
    H.eq(#q.asked, 0, "the read of the visit before does not start it")
    w.Run(3.5) -- (your auctions are asked for 1.5 s after the opening)
    FM.AuctionsCancelTick()
    H.eq(#q.asked, 1, "this visit's read starts it")
    q.Answer()
    q.Answer()
    FM.AuctionsCancelTick()
    H.eq(#q.asked, 2, "both items")
    H.eq(FM.auctionsCancelState.scan, nil, "done")
    Read(w, r, 0, { { 601, LEATHER, 20, 50, "a", 80000 } })
    FM.AuctionsCancelTick()
    H.eq(#q.asked, 2, "once per visit: the next read does not start it again")
    -- the next visit
    CloseAH(w)
    Wait(w, 600)
    OpenAH(w)
    w.Run(3.5)
    FM.AuctionsCancelTick()
    H.eq(#q.asked, 3, "again at the next visit")
    -- the AH closes while it runs: it stops
    CloseAH(w)
    H.eq(FM.auctionsCancelState.scan, nil, "stopped")
    H.eq(FM.auctionsCancelState.scanned.stopped, "the Auction House closed", "and says why")
end)

H.test("undercut scan: none by itself while Undercut scan when the AH opens is off, the button still starts it (FRV-596)", function()
    local FM, env, r, w = Load()
    local bar = Bar(FM, env)
    local q = Queue(FM)
    local function Visit()
        Wait(w, 600)
        OpenAH(w)
    end
    local function ReadNow()
        Read(w, r, 0, { { 601, LEATHER, 20, 50, "a", 80000 } })
        FM.AuctionsCancelTick()
    end
    FM.GetSettings().undercutOnOpen = false
    Visit()
    ReadNow()
    H.eq(#q.asked, 0, "off: nothing by itself")
    bar.scan.scripts.OnClick()
    H.eq(#q.asked, 1, "the button starts it")
    q.Answer()
    CloseAH(w)
    -- switched off between the opening and the read
    FM.GetSettings().undercutOnOpen = true
    Visit()
    FM.GetSettings().undercutOnOpen = false
    ReadNow()
    H.eq(#q.asked, 1, "switched off since the visit began")
    FM.GetSettings().undercutOnOpen = true
    ReadNow()
    H.eq(#q.asked, 1, "on again: from the next visit")
    CloseAH(w)
    Visit()
    ReadNow()
    H.eq(#q.asked, 2, "which scans again")
end)

-- The visit's opening on the shown bar with one row's icon, two items (SWORD undercut by the last deep scan). look() = what
-- both buttons show now: "grey", "red", or both states when they differ
local function Opening()
    local FM, env, r, w = Load()
    local auctions = { { 701, SWORD, 1, 1500, "a", 80000 }, { 702, CLOTH, 4, 90, "a", 80000 } }
    Read(w, r, 30, auctions)
    Post(r, 40, SWORD, 1, 1500, "3", "i", 701) -- before the deep scan: its view holds the auction
    Snapshot(r, SWORD, { { 1000, 3 } })
    local bar, icon, q = Bar(FM, env), RowButton(FM, env, Row(FM, 701)), Queue(FM)
    local function look()
        FM.AuctionsCancelUpdate()
        local a = Color(icon) == COLOR.on and "red" or Color(icon) == COLOR.off and "grey" or Color(icon)
        local b = bar.next.enabled and "red" or "grey"
        H.eq(icon.enabled, a == "red" or a == DOTS, "the icon takes a click only while it is red; one on the dots is told what they mean")
        return a == b and a or a .. " icon, " .. b .. " button"
    end
    local function Tick(seconds)
        Wait(w, seconds or 0)
        FM.AuctionsCancelTick()
    end
    return FM, w, q, look, Tick, function() Read(w, r, 0, auctions) end, bar, icon
end

H.test("cancel: grey from the AH's opening until its Undercut scan is through, then red once and for good (FRV-1007)", function()
    local FM, w, q, look, Tick, ReadNow, bar, icon = Opening()
    H.eq(look(), "red", "before (no visit begun)")
    OpenAH(w)
    H.eq(look(), "grey", "the AH opens")
    H.eq(FM.AuctionsCancelBlocked(), "Your auctions are being read, then the Undercut scan checks them: you can cancel once it is through.", "why")
    Tick(2)
    H.eq(look(), "grey", "your auctions are being read")
    ReadNow()
    Tick()
    H.eq(look(), "grey", "the scan began")
    H.eq(FM.AuctionsCancelBlocked(),
        "The Undercut scan checks your auctions (1 of 2): you can cancel once it is through, or once a click on its button stops it.", "why")
    FM.AuctionsNextClicked()
    H.eq(#Cancels(w), 0, "nothing is cancelled")
    w.Run(2)
    FM.AuctionsRowPressed(icon, "LeftButton")
    H.eq(FM.AuctionsCancelling(), false, "a press on the grey icon does not hold back the scan it waits for")
    for _, ready in ipairs({ false, true, false, true }) do
        w.Hold(not ready)
        H.eq(look(), "grey", "whatever the throttle does")
    end
    q.Answer("none") -- (the deep scan's view stays, so SWORD stays undercut)
    H.eq(look(), "grey", "one of two through")
    q.Answer("none")
    H.eq(look(), "grey", "both asked, the last answer still to be stored")
    Tick(2)
    H.eq(FM.auctionsCancelState.scan, nil, "through")
    H.eq(look(), "red", "red")
    H.eq(FM.AuctionsCancelBlocked(), nil, "no reason left")
    -- and it stays red
    for _, ready in ipairs({ false, true, false }) do
        w.Hold(not ready)
        Tick(1)
        H.eq(look(), "red", "the throttle changes nothing")
    end
    w.Hold(false)
    ReadNow()
    Tick(1)
    H.eq(look(), "red", "nor the next read of your auctions")
    bar.scan.scripts.OnClick()
    H.eq(FM.auctionsCancelState.scan ~= nil, true, "a scan you start")
    H.eq(look(), "red", "stays red")
    FM.AuctionsNextClicked()
    H.same(Cancels(w), { 701 }, "and a click cancels while it runs")
    -- the next visit begins the same way
    w.Run(1.25)
    H.eq(#w.server.cancelled, 1, "cancelled")
    CloseAH(w)
    H.eq(FM.auctionsCancelState.opening, nil, "over with the visit")
    w.Run(60)
    OpenAH(w)
    H.eq(look(), "grey", "the next visit")
end)

H.test("cancel: the opening's grey ends when its scan is stopped, has nothing to do, is switched off or hears nothing (FRV-1007)", function()
    -- a click stops it
    local FM, w, q, look, Tick, ReadNow, bar = Opening()
    OpenAH(w)
    ReadNow()
    Tick()
    bar.scan.scripts.OnClick()
    H.eq(FM.auctionsCancelState.scanned.stopped, "you stopped it", "stopped")
    H.eq(look(), "red", "stopped: red at once")
    -- a click before the read starts it: that scan stands in for the one that starts by itself
    FM, w, q, look, Tick, ReadNow, bar = Opening()
    OpenAH(w)
    bar.scan.scripts.OnClick()
    H.eq(look(), "grey", "started by hand during the opening")
    q.Answer("none")
    q.Answer("none")
    Tick(2)
    H.eq(look(), "red", "through")
    -- the read never comes
    FM, w, q, look, Tick = Opening()
    w.o.lost.owned = 1
    OpenAH(w)
    Tick(29)
    H.eq(look(), "grey", "29 seconds without the read")
    Tick(1)
    H.eq(look(), "red", "30 seconds: it does not stay grey for good")
    -- Auctionator's own scan holds the read back: its time does not count
    for _, flag in ipairs({ "aucScanRunning", "aucReplicateRunning" }) do
        FM, w, q, look, Tick = Opening()
        w.o.lost.owned = 1
        OpenAH(w)
        FM[flag] = true
        for _ = 1, 10 do Tick(10) end
        H.eq(look(), "grey", flag .. ": 100 seconds")
        FM[flag] = false
        Tick(30)
        H.eq(look(), "red", flag .. ": 30 seconds after it")
        -- one whose answer never comes leaves its flag set for the whole visit (FRV-1094)
        FM, w, q, look, Tick = Opening()
        w.o.lost.owned = 1
        OpenAH(w)
        FM[flag] = true
        for _ = 1, 19 do Tick(10) end
        H.eq(look(), "grey", flag .. " set for 190 seconds")
        Tick(20)
        H.eq(look():sub(1, 8), "red icon", flag .. " still set: not grey for good") -- (no view is from the last 5 minutes by now)
    end
    -- an answer never comes; a deep scan's time does not count
    FM, w, q, look, Tick, ReadNow = Opening()
    local deep = false
    FM.SearchDeepScanBusy = function() return deep end
    OpenAH(w)
    ReadNow()
    Tick(20)
    H.eq(#q.asked, 1, "the first item asked")
    deep = true
    for _ = 1, 10 do Tick(10) end
    H.eq(look(), "grey", "a deep scan of 100 seconds holds the search back")
    deep = false
    Tick(29)
    H.eq(look(), "grey", "29 seconds after it")
    Tick(1)
    H.eq(look(), "red", "30 seconds")
    q.Answer("none")
    H.eq(FM.auctionsCancelState.scan ~= nil, true, "the scan goes on")
    H.eq(look(), "red", "and stays red")
    -- none of your auctions runs any more: there is nothing to scan
    FM, w, q, look, Tick = Opening()
    OpenAH(w)
    Read(w, FM.R(), 0, {})
    Tick()
    H.eq(FM.auctionsCancelState.opening, nil, "nothing to scan")
    -- switched off: no scan, no grey; also when it is switched off since the visit began
    FM, w, q, look, Tick, ReadNow = Opening()
    FM.GetSettings().undercutOnOpen = false
    OpenAH(w)
    H.eq(look(), "red", "Undercut scan when the AH opens is off")
    CloseAH(w)
    FM.GetSettings().undercutOnOpen = true
    w.Run(60)
    OpenAH(w)
    H.eq(look(), "grey", "on")
    FM.GetSettings().undercutOnOpen = false
    ReadNow()
    Tick()
    H.eq(look(), "red", "switched off meanwhile")
end)

H.test("cancel undercut: others at your price whose order is not told are left alone; chat names the scan only where it tells (FRV-1142)", function()
    local FM, env, r, w = Load()
    r.last.t = env.clock - 60
    Post(r, 60, LEATHER, 10, 50, "3", "c", 701)
    Post(r, 60, SWORD, 1, 1500, "3", "i", 702)
    Read(w, r, 30, { { 701, LEATHER, 10, 50, "a", 80000 }, { 702, SWORD, 1, 1500, "a", 80000 } })
    Snapshot(r, LEATHER, { { 50, 14 } })
    Snapshot(r, SWORD, { { 1500, 2 } })
    FM.AuctionsNextClicked()
    H.eq(Said(env), "Nothing to cancel: none of your running auctions is known to be undercut, Undercut of 1 is \"?\" (Undercut scan first).",
        "the sword's order a scan tells")
    Snapshot(r, SWORD, { { 1600, 2 } })
    FM.AuctionsNextClicked()
    H.eq(Said(env), "Nothing to cancel: none of your running auctions is known to be undercut; of 1 the AH does not tell whether others at the same price sell first.",
        "the leather's none does")
    H.eq(#Cancels(w), 0, "nothing cancelled")
end)

H.test("sells in: Ahead and your units at the rate, against the time left; the tooltip says it and what a cancel costs", function()
    local FM, env, r, w = Load()
    Post(r, 60, LEATHER, 10, 50, "3", "c", 601)
    Read(w, r, 30, { { 601, LEATHER, 10, 50, "a", 5400 }, { 602, CLOTH, 4, 90, "a", 5400 }, { 603, SWORD, 1, 1500, "a", 0 } })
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
    w.cancelCosts[601] = 300
    local tip = Tip()
    FM.AuctionsTooltipLines(tip, leather)
    H.eq(Has(tip, "Sells in:  about 6h  for 24 units at 48 per 12h  not in time"), true, "the tooltip's Sells in")
    H.eq(Has(tip, "If you cancel"), true, "what a cancel costs")
    H.eq(Has(tip, "not returned (nor when it expires); a new listing pays a new one"), true, "the deposit stays with the AH")
    H.eq(Has(tip, "the AH charges 3"), true, "the bid's charge")
    FM.RowCommonHints = function() end -- (ui/table/Tooltips.lua is not loaded here)
    FM.AuctionsHints(tip, leather)
    H.eq(Has(tip, "Ban icon: cancel it at the AH"), true, "the hint")
    tip = Tip()
    FM.AuctionsTooltipLines(tip, Row(FM, 602))
    H.eq(Has(tip, "Sells in:  not measured yet"), true, "no rate")
    -- Cancel undercut takes every undercut one, in time or not
    FM.AuctionsTabRows()
    H.eq(select(3, FM.AuctionsNextUndercut()), 3, "three undercut auctions to cancel")
    H.eq(Plain(FM.AuctionsFooterNote()):find("3 undercut", 1, true) ~= nil, true, "the footer")
end)

H.test("ledger: a cancel leaves the read at once; a later read logs neither sold nor gone; a post not read yet is logged from its post", function()
    local FM, env, r, w = Load()
    Read(w, r, 0, { { 701, CLOTH, 20, 90, "a", 80000 }, { 701, CLOTH, 5, 90, "s", 1800 }, { 702, CLOTH, 3, 95, "a", 80000 } })
    CancelElsewhere(w, 701)
    -- (without the seconds left; the client lists sold rows last)
    H.eq((r.owned.Tester.list:gsub(":%w+%f[,%z]", "")), table.concat({ table.concat({ B(702), CLOTH, B(3), B(95), "a" }, ":"),
        table.concat({ B(701), CLOTH, B(5), B(90), "s" }, ":") }, ","), "the running rest leaves, its sold row stays")
    local events = #r.events
    -- the next visit's read lacks it (and the sold row, whose mail went out): no line of it, the last read no longer
    -- had it running
    Wait(w, 3600)
    Read(w, r, 0, { { 702, CLOTH, 3, 95, "a" } })
    H.eq(#r.events, events, "no sold or gone line of the cancelled auction")
    local states = {}
    for _, row in ipairs((FM.AuctionsRows())) do states[#states + 1] = row.aid .. ":" .. row.state .. ":" .. row.units end
    table.sort(states)
    H.eq(table.concat(states, ","), B(702) .. ":run:3", "only the other auction runs, no Sold of the cancelled one")
    -- posted since the read: logged from its post, its row goes
    Post(r, 1, LEATHER, 20, 50, "3", "c", 703)
    Post(r, 1, SWORD, 1, 1500, "3", "i", 704)
    w.MyAuction(2318, 50, 20, 24, { id = 703 })
    w.MyAuction(2488, 1500, 1, 24, { id = 704 })
    CancelElsewhere(w, 703)
    CancelElsewhere(w, 704)
    local a, b = FM.Split(r.events[#r.events - 1], ","), FM.Split(r.events[#r.events], ",")
    H.eq(table.concat({ a[3], a[4], a[5], a[6], a[7] }, ","), table.concat({ "ocancel", LEATHER, B(20), B(50), B(703) }, ","), "the commodity post")
    H.eq(table.concat({ b[3], b[4], b[5], b[6], b[7] }, ","), table.concat({ "ocancel", SWORD, B(1), B(1500), B(704) }, ","), "one item of an item post")
    for _, row in ipairs((FM.AuctionsRows())) do
        H.eq(row.aid == B(703) or row.aid == B(704), false, "the cancelled posts are not listed")
    end
    -- an auction nobody knows: nothing logged
    events = #r.events
    w.Fire("AUCTION_CANCELED", 999) -- (by hand: the server has none such)
    H.eq(#r.events, events, "an unknown auction logs nothing")
end)

-- Review round 2 of PR 125: a cancelled auction's row left the list at once and the rows under it moved up under the
-- pointer, so the next click could cancel another auction than the one it aimed at
H.test("cancel: after a ban icon's click the rows stay where they are until the pointer leaves the list", function()
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 501, LEATHER, 20, 50, "a", 80000 }, { 502, CLOTH, 5, 90, "a", 70000 }, { 503, LINEN, 5, 10, "a", 60000 } })
    FM.AHPageShown = function() return "auctions" end
    FM.AHPageView = function() return nil end
    local draws = 0
    -- ui/table/Render.lua's FM.RefreshTable: it waits while FM.AuctionsHold says so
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
    Click(FM, icons[1])
    w.Run(1.5)
    H.eq(Row(FM, 501), nil, "the auction is cancelled")
    H.eq(draws, 1, "its row stays while the pointer is over the list")
    FM.AuctionsShowRowButton(icons[1]:GetParent(), icons[1].row)
    H.eq(Color(icons[1]), CANCELLED, "its row says Cancelled")
    Click(FM, icons[1])
    H.eq(#Cancels(w), 1, "a click on it sends nothing")
    H.eq(Said(env), "Cancelled: the row leaves the list when the pointer leaves it.", "chat says why")
    -- the pointer moves to the next row: the icon there is still that row's auction
    env.hover = icons[2]:GetParent()
    FM.AuctionsCancelTick()
    H.eq(draws, 1, "still over the list")
    Click(FM, icons[2])
    H.eq(table.concat(Cancels(w), ","), "501,502", "the auction it aimed at")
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
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 601, LEATHER, 20, 50, "a", 80000 }, { 602, CLOTH, 5, 90, "a", 70000 }, { 603, LINEN, 5, 10, "a", 60000 } })
    Snapshot(r, LEATHER, { { 40, 3 } })
    FM.AHPageShown = function() return "auctions" end
    FM.AHPageView = function() return nil end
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
    H.eq(table.concat(Cancels(w), ","), "601", "the undercut leather")
    env.hover = icons[3]:GetParent()
    FM.AuctionsCancelTick()
    w.Run(1.5)
    H.eq(Row(FM, 601), nil, "cancelled")
    H.eq(draws, 0, "the answer does not redraw the rows under the pointer")
    env.hover = nil
    FM.AuctionsCancelTick()
    H.eq(draws, 1, "drawn once the pointer left")
    -- a ban icon's click, the pointer off the list and back before the answer
    env.hover = icons[2]:GetParent()
    Click(FM, icons[2])
    env.hover = nil
    FM.AuctionsCancelTick()
    env.hover = icons[3]:GetParent()
    FM.AuctionsCancelTick()
    w.Run(1.5)
    H.eq(Row(FM, 602), nil, "cancelled")
    H.eq(draws, 1, "the answer waits for the pointer to leave")
    -- an answer while the pointer is elsewhere draws at once
    env.hover = nil
    FM.AuctionsCancelTick()
    H.eq(draws, 2, "drawn")
    Click(FM, icons[3])
    FM.AuctionsCancelTick()
    w.Run(1.5)
    H.eq(draws, 3, "the pointer off the list: drawn with the answer")
end)

-- Review round 1 of PR 125 (FRV-315): a redraw between the press and the release (an Undercut scan's answer, Time
-- left's tick, another cancel's answer) put another auction under the icon, and the click cancelled that one
H.test("cancel: a ban icon cancels only the auction its row had at the press; after a redraw nothing goes", function()
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 901, LEATHER, 20, 50, "a", 80000 }, { 902, CLOTH, 5, 90, "a", 80000 } })
    local icon = RowButton(FM, env, Row(FM, 901))
    H.eq(type(icon.scripts.OnMouseDown), "function", "the press is heard")
    icon.scripts.OnMouseDown(icon, "LeftButton")
    -- the list draws again before the release: another auction under the icon
    FM.AuctionsShowRowButton(icon:GetParent(), Row(FM, 902))
    icon.scripts.OnClick(icon)
    H.eq(#Cancels(w), 0, "nothing is cancelled")
    H.eq(Said(env), "The list changed under the pointer: nothing was cancelled. Click again.", "chat says why")
    -- a release without a press on the icon (pressed elsewhere) cancels nothing either
    icon.scripts.OnClick(icon)
    H.eq(#Cancels(w), 0, "no press of its own: nothing")
    -- the right button's press does not count
    icon.scripts.OnMouseDown(icon, "RightButton")
    icon.scripts.OnClick(icon)
    H.eq(#Cancels(w), 0, "a right press: nothing")
    -- pressed and released on the same auction: it goes
    icon.scripts.OnMouseDown(icon, "LeftButton")
    icon.scripts.OnClick(icon)
    H.eq(table.concat(Cancels(w), ","), "902", "the auction pressed")
end)

H.test("undercut scan: its result names the items whose answer was only a first batch under your price, or none", function()
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 911, LEATHER, 20, 50, "a", 80000 }, { 912, CLOTH, 4, 90, "a", 80000 },
        { 913, LINEN, 1, 30, "a", 80000 }, { 914, SWORD, 1, 1500, "a", 80000 } })
    local q = Queue(FM)
    local tips = {}
    FM.TableTipHook = function(widget, fn) tips[widget] = fn end
    local lines = {}
    env.GameTooltip = setmetatable({ AddLine = function(_, text) lines[#lines + 1] = Plain(text) end },
        { __index = function() return function() end end })
    local bar = Bar(FM, env)
    -- Light Leather: a first batch, all of it under your 50; Silk Cloth: a full answer; Linen Cloth: a first batch that
    -- reaches your price (the rest lies above it); Short Sword: no answer
    local how = { [LEATHER] = { "partial", { { 40, 10 } } }, [CLOTH] = { nil, { { 80, 2 } } },
        [LINEN] = { "partial", { { 20, 1 }, { 35, 1 } } }, [SWORD] = { "none" } }
    bar.scan.scripts.OnClick()
    local S = FM.auctionsCancelState
    for _ = 1, 4 do
        local key = q.asked[#q.asked]:match("^(%d+)")
        q.Answer(how[key][1], how[key][2])
    end
    H.eq(S.scan ~= nil, true, "the end waits for the item without an answer")
    w.Run(2)
    FM.AuctionsCancelTick()
    H.eq(S.scan, nil, "done once the wait ran out")
    H.eq(S.scanned.of, 4, "four items asked")
    H.eq(S.scanned.items, 2, "two of them in full")
    H.eq(table.concat(S.scanned.short, ","), "Light Leather", "Light Leather: only its first batch, all under your price")
    H.eq(table.concat(S.scanned.missed, ","), "Short Sword", "Short Sword: no answer")
    H.eq(Row(FM, 911).firstBatch, true, "its row says so")
    H.eq(Row(FM, 913).firstBatch, nil, "not Linen Cloth's: its batch reaches your price")
    tips[bar.scan](bar.scan)
    local text = table.concat(lines, "\n")
    H.eq(text:find("2 of 4 items in full", 1, true) ~= nil, true, "the tooltip counts the full ones")
    H.eq(text:find("Only the first part of the AH's answer came for Light Leather: Ahead counts its cheapest listings only", 1, true) ~= nil,
        true, "names the first batch")
    H.eq(text:find("No answer for Short Sword: Undercut and Ahead are from an older view.", 1, true) ~= nil, true,
        "and the one without an answer")
end)

-- Review round 1 of PR 132: the queue's wait ends at the answer's event, scan/Search.lua stores the answer up to 0.6 s later;
-- the scan ended in between and named its last item as not answered
H.test("undercut scan: its end waits for the last answer to be stored, so a fresh answer is not named missing", function()
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 931, LEATHER, 20, 50, "a", 80000 } })
    local q = Queue(FM)
    local bar = Bar(FM, env)
    bar.scan.scripts.OnClick()
    local S = FM.auctionsCancelState
    -- the answer's event: the queue's wait is over, the answer not stored yet
    q.state[LEATHER] = nil
    FM.AuctionsCancelTick()
    w.Run(0.2)
    FM.AuctionsCancelTick()
    H.eq(S.scan ~= nil, true, "the scan waits for the answer to be stored")
    H.eq(bar.scan:GetText(), "Undercut scan 1/1", "its progress stays on the button")
    -- scan/Search.lua stores it
    w.Run(0.4)
    FM.live = { [LEATHER] = { t = FM.Now(), ladder = { { 60, 5 } }, qty = 5, kind = "c" } }
    FM.AuctionsCancelTick()
    H.eq(S.scan, nil, "then it ends")
    H.eq(S.scanned.items, 1, "the item in full")
    H.eq(#S.scanned.missed, 0, "not named as missing")
    H.eq(#S.scanned.short, 0, "nor as a first batch")
end)

-- Review round 1 of PR 125 (FRV-315): a cancel is logged with the units of the last read, but units of a commodity
-- auction may have been bought since; they were counted as cancelled and as sold
H.test("ledger: units sold before a cancel come off its line at the first read after it; a later read changes nothing", function()
    local FM, env, r, w = Load()
    Read(w, r, 30, { { 921, CLOTH, 20, 90, "a", 80000 }, { 922, LEATHER, 10, 50, "a", 80000 } })
    local before = #w.Calls("QueryOwnedAuctions")
    local function Queried() return #w.Calls("QueryOwnedAuctions") - before end
    H.eq(w.OtherBuys(921, 5), true, "5 are bought before the cancel") -- (and no word of it: w.open is not set)
    CancelElsewhere(w, 921)
    local at = #r.events
    H.eq(FM.Split(r.events[at], ",")[5], B(20), "logged at once with the units of the read")
    H.eq(Queried(), 0, "no read at once")
    w.Run(4)
    H.eq(Queried(), 1, "a read a few seconds after the cancel of an auction of several units")
    w.Run(1)
    local sold
    for i = at + 1, #r.events do
        local f = FM.Split(r.events[i], ",")
        if f[3] == "osold" and f[7] == B(921) then sold = f end
    end
    H.eq(sold and sold[5], B(5), "the 5 logged as sold")
    local line = FM.Split(r.events[at], ",")
    H.eq(table.concat({ line[3], line[4], line[5], line[6], line[7] }, ","), table.concat({ "ocancel", CLOTH, B(15), B(90), B(921) }, ","),
        "the cancel holds the other 15, in its place")
    -- the next read changes it no more
    local events = #r.events
    w.Run(60)
    Read(w, r, 0, { { 922, LEATHER, 10, 50, "a" } })
    H.eq(FM.Split(r.events[at], ",")[5], B(15), "corrected once")
    H.eq(#r.events, events, "no new line")
    -- a cancel whose next read shows no new sold row keeps its units
    CancelElsewhere(w, 922)
    local other = #r.events
    w.Run(5)
    H.eq(r.owned.Tester.list:find(B(922) .. ":", 1, true), nil, "read again")
    H.eq(FM.Split(r.events[other], ",")[5], B(10), "all 10 cancelled")
    -- an item auction's cancel (one unit) asks for no read of its own
    before = #w.Calls("QueryOwnedAuctions")
    Post(r, 1, SWORD, 1, 1500, "3", "i", 923)
    w.MyAuction(2488, 1500, 1, 24, { id = 923 })
    CancelElsewhere(w, 923)
    w.Run(5)
    H.eq(Queried(), 0, "no read for one unit")
end)

H.test("total: what your auctions bring stands over Cancel undercut, incoming in brackets (FRV-1127)", function()
    local FM, env, r, w = Load()
    local bar = Bar(FM, env)
    local tip = Tip()
    function tip:SetOwner() self.lines = {} end
    function tip:NumLines() return #self.lines end
    function tip:Show() end
    env.GameTooltip = tip
    local function Text()
        FM.AuctionsTabRows()
        FM.AuctionsShowBar()
        return bar.total:IsShown() and Plain(bar.total.text:GetText()) or nil
    end
    local function Hover()
        bar.total.tipShow(bar.total)
        return table.concat(tip.lines, " / ")
    end
    H.eq(Text(), nil, "no read of your auctions yet: hidden")
    Read(w, r, 0, { { 801, LEATHER, 20, 50, "a", 80000 }, { 802, CLOTH, 5, 90, "a", 80000 } })
    H.eq(Text(), "Total on AH: 14s 50c", "nothing sold: no brackets")
    H.eq(Hover():find("2 auctions running (25 units), 0 sold.", 1, true) ~= nil, true, Hover())
    H.eq(Hover():find("On its way", 1, true) or Hover():find("In your mailbox", 1, true), nil, "nothing to split")
    -- a search that hides every row changes nothing
    local rowsOf = FM.TableRowsOf
    FM.TableRowsOf = function() return {} end
    H.eq(Text(), "Total on AH: 14s 50c", "the search hides the rows, not the sum")
    FM.TableRowsOf = rowsOf
    -- two sold: the money of one is still on its way (20 minutes), the other's came 10 minutes ago
    r.mailVisit = { Tester = env.clock - 7200 }
    Read(w, r, 30, { { 801, LEATHER, 20, 50, "a", 80000 }, { 802, CLOTH, 5, 90, "a", 80000 },
        { 803, CLOTH, 2, 90, "s", 3000 }, { 804, CLOTH, 4, 100, "s", 1200 } })
    H.eq(Text(), "Total on AH: 14s 50c (incoming 5s 51c)", "running before, sold after the AH's cut")
    H.eq(Hover():find("2 auctions running (25 units), 2 sold. / Still on its way: 1s 71c / In your mailbox: 3s 80c", 1, true) ~= nil, true, Hover())
    H.eq(Hover():find("before the AH's 5% cut", 1, true) ~= nil, true, "which of them the cut is in")
    -- a cancel takes its auction out at once
    CancelElsewhere(w, 801)
    H.eq(Text(), "Total on AH: 4s 50c (incoming 5s 51c)", "one left")
    H.eq(Hover():find("1 auction running (5 units), 2 sold.", 1, true) ~= nil, true, Hover())
    CancelElsewhere(w, 802)
    H.eq(Text(), "Total on AH: 0c (incoming 5s 51c)", "nothing running")
    r.mailVisit.Tester = env.clock
    H.eq(Text(), "Total on AH: 0c (incoming 1s 71c)", "the mailbox opened: what came is taken")
end)

---------------------------------------------------------------- the kept rows (ui/AuctionsKept.lua, FRV-1221)

-- Cancelling's page with its bar, its rows made as the table makes them: w.Draw() = a draw with new rows; w.builds() = how
-- often the rows were made since it was asked last
local function Paged()
    local FM, env, r, w = Load()
    local page = { search = {} }
    FM.AHPageView = function() return page end
    FM.AHPageShown = function() return w.away and "buy" or "auctions" end
    FM.TableRowsOf = function(_, _, v)
        local list = {}
        for _, row in ipairs(FM.AuctionsTabRows()) do
            if not v.search.auctions or row.key == v.search.auctions then list[#list + 1] = row end
        end
        return list
    end
    local builds, Rows = 0, FM.AuctionsRows
    FM.AuctionsRows = function(...)
        builds = builds + 1
        return Rows(...)
    end
    function w.builds()
        local n = builds
        builds = 0
        return n
    end
    function w.Draw()
        page.rowsCache = FM.TableRowsOf("auctions", nil, page)
        FM.AuctionsShowBar()
    end
    return FM, env, r, w, page
end

-- What a list's rows say, in one text
local function Says(list)
    local out = {}
    for i, row in ipairs(list) do
        out[i] = table.concat({ row.state, tostring(row.aid), row.key, tostring(row.units), tostring(row.undercut), tostring(row.ahead),
            row.old and "old" or "-", row.wasNot and "was not" or "-" }, " ")
    end
    return table.concat(out, "\n")
end

H.test("cancel undercut: whatever changes between two draws, its button counts the rows as they would be made now, and makes none while nothing does (FRV-1221)", function()
    local FM, env, r, w, page = Paged()
    Read(w, r, 30, { { 301, LEATHER, 10, 50, "a", 80000 }, { 302, LINEN, 4, 20, "a", 80000 }, { 303, CLOTH, 4, 20, "a", 80000 } })
    Snapshot(r, LEATHER, { { 40, 100 } })
    Snapshot(r, LINEN, { { 90, 20 } })
    local bar = Bar(FM, env)
    w.Draw()
    local function Live(key, unit, ago)
        FM.live = FM.live or {}
        FM.live[key] = { t = FM.Now() - (ago or 0), ladder = { { unit, 50 } }, qty = 50, kind = "c" }
        FM.AuctionsChanged(key) -- (as scan/Search.lua does)
    end
    local function Second()
        for _ = 1, 5 do FM.AuctionsCancelTick() end
    end
    w.builds()
    for _ = 1, 30 do Second() end
    H.eq(w.builds(), 0, "thirty seconds, no row made")
    local texts = {}
    for _, change in ipairs({
        { "a live answer with a cheaper one", function() Live(LINEN, 10) end },
        { "a live answer without", function() Live(LINEN, 90) end },
        { "the latest snapshot", function()
            local fp = r.last.fp
            r.last = { t = env.clock, fp = fp }
            Snapshot(r, CLOTH, { { 5, 9 } })
        end },
        { "the last read of your auctions", function() Read(w, r, 0, { { 301, LEATHER, 10, 50, "a", 80000 }, { 303, CLOTH, 4, 20, "a", 80000 } }) end },
        { "a post", function() Post(r, 0, LINEN, 4, 20, "3", "c", 304) end },
        { "a search typed", function() page.search.auctions = LEATHER end },
        { "and taken out", function() page.search.auctions = nil end },
        { "a view grown old", function() env.clock = env.clock + 301 end },
        { "an auction's end", function() env.clock = env.clock + 90000 end },
        { "the mailbox opened", function() r.mailVisit = { Tester = env.clock } end },
    }) do
        local name, Do = change[1], change[2]
        Do()
        w.builds()
        Second()
        H.eq(w.builds() > 0, true, name .. ": the rows are made again")
        local kept = Says(FM.AuctionsShown())
        H.eq(w.builds(), 0, name .. ": once")
        H.eq(kept, Says(FM.TableRowsOf("auctions", nil, page)), name .. ": as made now")
        w.builds()
        local n = 0
        for _, row in ipairs(FM.AuctionsShown()) do n = n + (FM.AuctionsUndercut(row) and 1 or 0) end
        H.eq((bar.next:GetText():match("%((%d+)")) or "0", tostring(n), name .. ": the number on the button")
        texts[#texts + 1] = n
    end
    local most, least = math.max(unpack(texts)), math.min(unpack(texts))
    H.eq(most > least, true, "(the changes move the number)")
end)

H.test("cancel undercut: a click takes its auction from rows made at the click, not from the kept ones (FRV-1221, FRV-1035)", function()
    local FM, env, r, w = Paged()
    Read(w, r, 30, { { 301, LEATHER, 10, 50, "a", 80000 }, { 302, LINEN, 4, 20, "a", 80000 } })
    Snapshot(r, LEATHER, { { 40, 100 } })
    Snapshot(r, LINEN, { { 90, 20 } })
    local bar = Bar(FM, env)
    w.Draw()
    H.eq(bar.next:GetText(), "Cancel undercut (1)", "the leather")
    -- nobody tells of this change: the button still says what it said, the click looks itself
    FM.live = { [LEATHER] = { t = FM.Now(), ladder = { { 90, 5 } }, qty = 5, kind = "c" },
        [LINEN] = { t = FM.Now(), ladder = { { 10, 5 } }, qty = 5, kind = "c" } }
    w.builds()
    FM.AuctionsNextClicked()
    H.eq(table.concat(Cancels(w), ","), "302", "the linen, undercut now")
    H.eq(w.builds() > 0, true, "its rows were made at the click")
end)

H.test("time left: the rows in view say it anew every 30 seconds, made again once a minute or when something changed (FRV-1221)", function()
    local FM, env, r, w = Paged()
    Read(w, r, 0, { { 301, LEATHER, 10, 50, "a", 80000 } })
    Bar(FM, env)
    local drawn = {}
    FM.RefreshTableRows = function() drawn[#drawn + 1] = "said" end
    FM.RefreshTable = function()
        drawn[#drawn + 1] = "made"
        w.Draw()
    end
    w.Draw()
    Wait(w, 125)
    H.eq(table.concat(drawn, " "), "said made said made", "every 30 seconds, at the minute with new rows")
    -- a change nobody tells of is found at the next of them
    drawn = {}
    r.events[#r.events + 1] = table.concat({ B(NOW), "", "Tester", "x", LEATHER, B(1), B(1), "" }, ",")
    Wait(w, 30)
    H.eq(table.concat(drawn, " "), "made", "made for the change")
    w.away = true
    Wait(w, 90)
    drawn = {}
    Wait(w, 90)
    H.eq(#drawn, 0, "nothing while another page shows")
end)

H.test("undercut scan: the AH closed in the middle: no row is made, nothing drawn, its result without what only rows tell (FRV-1221)", function()
    local FM, env, r, w = Paged()
    Read(w, r, 0, { { 301, LEATHER, 10, 50, "a", 80000 }, { 302, LINEN, 4, 20, "a", 80000 } })
    local q = Queue(FM)
    local bar = Bar(FM, env)
    w.Draw()
    bar.scan.scripts.OnClick(bar.scan)
    H.eq(#q.asked, 1, "(the scan runs)")
    q.Answer(nil, { { 90, 5 } })
    local draws = 0
    FM.RefreshTable = function() draws = draws + 1 end
    w.Run(0.5)
    draws = 0
    w.away = true
    bar.IsVisible = function() return false end
    w.builds()
    CloseAH(w)
    Wait(w, 5)
    H.same({ w.builds(), draws }, { 0, 0 }, "no row, no draw")
    local done = FM.auctionsCancelState.scanned
    H.same({ done.items, done.of, done.stopped, done.undercut or "not told" }, { 1, 2, "the Auction House closed", "not told" }, "its result")
end)

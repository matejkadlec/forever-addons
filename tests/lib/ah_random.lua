-- Random runs through Buying, Selling and Cancelling on the test Auction House (tests/lib/test_ah.lua, FRV-1038): a player
-- who clicks at a human pace while the AH answers late, drops calls or sends errors of other things, and other sellers post,
-- cancel, list again and buy. After every step the rules below are checked; what breaks one is a finding.
--   Random.Run(profile, seed, steps)   one run: its findings, each { kind, detail, at, tail }, and its world. The same
--                                      profile, seed and steps give the same run on every machine
--   Random.PROFILES, Random.ORDER      what the AH does wrong in each profile
--   Random.WantedCount(w, id, from)    purchases and clicks of an auction the player wants (rule twice)
--   Random.CancelledAsSold(w)          whether the ledger has a cancel of yours as a sale (rule verdict)
-- The profile afterscan ("after a scan", FRV-1270) is a run of its own: a deep scan, then ten minutes of the test clock (not a
-- number of steps) while the client loads its list, forgets items and ignores calls for those it does not have.
-- The tests' runs: tests/foreverfreemarket/ahrandom_test.lua; a sweep by hand: tests/ahrandom.sh.
-- The rules (kind: rule), whatever the AH does:
--   error     no Lua error
--   outside   no restricted call (buy, post, cancel) outside a click
--   gone      Buying shows no auction as gone that the server still has, and after the quiet at the end a new search of
--             its item offers every one of them again
--   overbuy   never more units bought than the row's Need
--   silent    a click on a button that looked enabled sends its call, or the tab says why not
--   busy      ... and the button did not go grey between the look and the click because the AH was busy, nor is that the
--             answer to the click. Post is the one exception (FRV-1041): the client sends no post on a busy throttle, so Post
--             follows it, with that reason in the bar, and a click that still lands on it is told "click again"
--   verdict   what Selling, Cancelling and the ledger say of a post or a cancel is what the server did: no "Failed", no "still
--             in your auctions" of one that is gone, no "Posted" of units it did not take, no cancel booked as a sale
--   stuck     after 45 quiet seconds nothing waits any more
--   works     ... and each tab does its job again: one purchase, one post, one cancel
--   books     your auctions' rows are the server's after a fresh read, and so are the buyouts the AddOn counted
-- Those of afterscan alone:
--   ignored   a click whose call the client ignored: within a second the tab says something about it
--   unbought  an auction the player can pay is bought after five clicks on Buy, a second apart; when Buy is off, a Refresh
--             brings it back
--   twice     never more purchases than clicks on Buy, in the whole run and for each auction the player wants (there without the
--             clicks the client ignored)
--   nameless  no tab and no chat line shows "[]" for an item's name

local AH = require("test_ah")
local Sc = require("ah_scene")
local UI = require("ui_stubs")

local Random = {}

local PROFILES = {
    -- the AH as measured on a good hour: no fault at all, a search's results event three times (FRV-1222)
    measured = { again = { 0.3, 0.9 } },
    -- answers that come late, and searches behind the server
    slow = { late = { search = 0.06, bid = 0.10, quote = 0.06, confirm = 0.06, post = 0.08, cancel = 0.10, owned = 0.06 }, lateFor = { 4, 25 }, lag = 2 },
    -- answers that never come
    lossy = { lost = { search = 0.05, bid = 0.06, quote = 0.05, confirm = 0.05, post = 0.06, cancel = 0.06, owned = 0.05 } },
    -- the client drops a call made while its throttle is busy
    drops = { dropChance = 0.3 },
    -- the client takes a call and does nothing (searches: 14 to 15% measured; buyouts: 4 of 18; the rest assumed)
    mute = { mute = { search = 0.14, bid = 0.2, post = 0.1, cancel = 0.1, owned = 0.1 } },
    -- errors of other things (Blizzard's page, another AddOn, an old call)
    errors = { foreignError = 0.04 },
    -- listings the server no longer has, and lists behind it
    ghosts = { ghost = 0.5, lag = 3 },
    -- a bad evening: a little of everything
    evening = { late = { search = 0.03, bid = 0.05, quote = 0.03, confirm = 0.03, post = 0.04, cancel = 0.05, owned = 0.03 }, lateFor = { 4, 20 },
        lost = { search = 0.02, bid = 0.02, post = 0.02, cancel = 0.02 }, dropChance = 0.05, foreignError = 0.01, ghost = 0.2, lag = 1.5,
        again = { 0.3, 0.9 }, againNew = true },
    -- after a scan: the client loads the scan's list for minutes, forgets items and ignores calls for those it does not have
    -- (FRV-1264; what is measured of it and what is assumed: AH.DEFAULTS). scan = seconds the run goes on after the scan was asked for.
    -- With the assumed numbers an item stays for 2.5 s while the list loads. On the code before FRV-1265 and FRV-1267 the client then
    -- ignored 12 of 80 buyouts and 316 of 331 searches (seeds 1 to 4); in the game it was 9 of 16 and 28 of 71 in the worst minute
    afterscan = { scan = 600, replicates = true, forgets = { holds = 400, seconds = 22, load = { 0.05, 0.3 } }, needsItem = { search = true, bid = true },
        listUpdates = { seconds = { 210, 400 }, every = 0.25, flood = 40 } },
}

Random.PROFILES = PROFILES
Random.ORDER = { "measured", "slow", "lossy", "drops", "mute", "errors", "ghosts", "evening", "afterscan" }

local GOODS = { 9001, 9002, 9003 }
local SINGLES = { 9101, 9102, 9103, 2488 }

local function Copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end

-- What the rules read of the AddOn: a run without one of them would hold every rule and prove nothing
local READ = { "AHPageShown", "AHPageView", "BuyShowSelection", "BuySelect", "BuyListingLines", "SellSelect", "SellPostButton",
    "AuctionsNextButton", "AuctionsNextUndercut", "PurchasePending", "PurchaseHeld", "AHBusyReason", "ItemBoughtSince",
    "sellState", "sellSent", "searchQueue" }

-- Every text a frame of ours and what hangs on it shows now (its cells, a list's rows, a bar's line)
local function Texts(frame, out, seen)
    if seen[frame] or frame.shown == false then return out end
    seen[frame] = true
    if type(frame.text) == "string" and frame.text ~= "" then out[#out + 1] = Sc.Plain(frame.text) end
    local function Into(value, deep)
        if type(value) ~= "table" or seen[value] then return end
        if rawget(value, "scripts") and rawget(value, "hooks") then return Texts(value, out, seen) end
        if deep and #value > 0 then -- (a list of frames)
            for _, v in ipairs(value) do Into(v, false) end
        end
    end
    for key, value in pairs(frame) do
        if key ~= "parent" and key ~= "elementData" then Into(value, true) end
    end
    return out
end

-- What came of the clicks on "Buy (wanted)" since from = { clicks, calls, ignored, bought }, how many of each the world had then:
-- how many auctions of item id were bought, of those asked for since (one asked for before can still arrive now), and with how
-- many clicks. A click whose PlaceBid the client ignored buys nothing and does not count: it must not hide a second purchase of
-- the next one (FRV-1311)
function Random.WantedCount(w, id, from)
    local bought, clicked, asked = 0, 0, {}
    for i = from.clicks + 1, #w.clicks do
        if w.clicks[i].what == "Buy (wanted)" and w.clicks[i].how == "clicked" then clicked = clicked + 1 end
    end
    for i = from.ignored + 1, #w.ignored do
        if w.ignored[i].call == "PlaceBid" then clicked = clicked - 1 end
    end
    for i = from.calls + 1, #w.calls do
        if w.calls[i].name == "PlaceBid" then asked[w.calls[i].args[1]] = true end
    end
    for i = from.bought + 1, #w.server.bought do
        local b = w.server.bought[i]
        if b.item == id and asked[b.id] then bought = bought + 1 end
    end
    return bought, clicked
end

-- Whether the ledger has more units of a cancelled auction of yours as sold than the server sold of it: a stack can sell in part
-- before its cancel. What was sold is the server's own record: the units an auction was last seen with miss a sale before the
-- first look at it (FRV-1348)
function Random.CancelledAsSold(w)
    local FM, S = w.FM, w.server
    local sold, booked = {}, {}
    for _, sale in ipairs(S.sales) do sold[sale.id] = (sold[sale.id] or 0) + sale.qty end
    for _, line in ipairs(FM.R().events or {}) do
        local f = FM.Split(line, ",")
        local a = f[3] == "osold" and f[7] and S.auctions[FM.Dec(f[7]) or -1]
        if a and a.owner == "me" and a.why == "cancel" then
            booked[a.id] = (booked[a.id] or 0) + (FM.Dec(f[5]) or 0)
            if booked[a.id] > (sold[a.id] or 0) then return true end
        end
    end
    return false
end

function Random.Run(profile, seed, steps)
    steps = steps or 150
    assert(PROFILES[profile], "no such profile: " .. tostring(profile))
    local options = Copy(PROFILES[profile])
    local scan = options.scan
    options.scan, options.seed = nil, seed
    options.second = seed % 60
    options.settings = { undercutOnOpen = seed % 2 == 0 }
    local w = AH.New(options)
    local FM, env, S = w.FM, w.env, w.server
    for _, name in ipairs(READ) do assert(FM[name] ~= nil, "the rules read FM." .. name .. ", which is not there any more") end
    local rng = AH.Rng(seed * 7919 + 13)
    local found = {} -- { kind, detail }
    local seen = {}
    local function Finding(kind, detail)
        local sig = kind .. "|" .. detail
        if seen[sig] then return end
        seen[sig] = true
        found[#found + 1] = { kind = kind, detail = detail, at = w.Now(), tail = w.Tail(35) }
        w.Trace("FINDING " .. kind .. ": " .. detail)
    end

    ------------------------------------------------------------ the market and the player
    local base = {}
    for i, id in ipairs(GOODS) do
        base[id] = 100 * i + 50
        for k = 0, 3 do w.OtherPosts(id, base[id] + k * 7, rng.int(20, 200), "Seller" .. k) end
    end
    for i, id in ipairs(SINGLES) do
        base[id] = 40000 + 9000 * i
        for k = 0, rng.int(2, 4) do w.OtherPosts(id, base[id] + rng.int(0, 2) * 500, 1, "Seller" .. k) end
    end
    if scan then -- rows of several equal auctions: the rest of one gets another number with each that is bought (FRV-1264)
        for _, id in ipairs(SINGLES) do w.OtherPosts(id, base[id] + 1000, 3, "Row", { together = true }) end
    end
    w.Give(GOODS[1], 60)
    w.Give(GOODS[2], 40)
    w.Give(SINGLES[1], 2)
    w.Give(SINGLES[2], 1)
    w.Give(SINGLES[3], 2)
    w.MyAuction(SINGLES[1], base[SINGLES[1]] + 250, 1)
    w.MyAuction(SINGLES[2], base[SINGLES[2]] - 100, 1)
    w.MyAuction(SINGLES[4], base[SINGLES[4]] + 600, 1)
    w.MyAuction(GOODS[3], base[GOODS[3]] + 3, 30)
    local need = {}
    local rows = {}
    for _, id in ipairs(GOODS) do
        need[id] = rng.int(10, 60)
        rows[#rows + 1] = { key = tostring(id), need = need[id], upTo = base[id] + 40 }
    end
    for _, id in ipairs(SINGLES) do
        need[id] = scan and 12 or rng.int(1, 2)
        rows[#rows + 1] = { key = tostring(id), need = need[id], upTo = base[id] + 3000 }
    end
    w.Open("buy")
    FM.BuyShowSelection("Random", rows)
    w.Run(2)

    -- the deep scan, as its button starts it, until its list came
    local scanned
    if scan then
        w.Safe("StartDeepScan", FM.StartDeepScan, true)
        w.Until(function() return (w.fired.REPLICATE_ITEM_LIST_UPDATE or 0) > 0 end, 60)
        scanned = w.Calls("ReplicateItems")[1]
        assert(scanned and w.fired.REPLICATE_ITEM_LIST_UPDATE, "no deep scan ran")
    end

    ------------------------------------------------------------ the player's hands
    local page = "buy"
    local function Go(id)
        if page ~= id or FM.AHPageShown() ~= id then
            w.Page(id)
            page = id
            w.Run(0.3)
        end
    end
    -- The line a tab explains itself with
    local function Line()
        if page == "buy" then return Sc.Buy(w).line end
        if page == "sell" then return Sc.Sell(w).note end
        return ""
    end
    -- The player sees an enabled button, and clicks a moment later. times: how many clicks, 0.12 s apart. why: what the
    -- button itself says when it is grey (its tooltip), where the tab has no line for it
    local function LookAndClick(button, what, times, why)
        if not button or button.enabled == false or (button.IsVisible and not button:IsVisible()) then return end
        if scan then w.Safe("OnEnter", UI.Fire, button, "OnEnter") end -- (the mouse comes to it before it clicks)
        w.Run(rng.between(0.15, 0.35))
        for n = 1, times or 1 do
            local before = Line()
            local said, ignored = #env.printed, #w.ignored
            local word = FM.sellState.word
            local how, click = w.Click(button, what)
            w.Run(0.12)
            if scan and #w.ignored > ignored and w.ignored[ignored + 1].call == "PlaceBid" then
                local function Told()
                    local line = Line()
                    return line ~= "" and line ~= before and not line:find("^Buying ") and not line:find("^Bidding ") or line:find("ignored the click", 1, true) ~= nil or w.Said(said):find("%S") ~= nil
                end
                if not w.Until(Told, 0.88) then
                    Finding("ignored", what .. ": the client ignored the click and a second later nothing was said (the line stays \"" .. before:gsub("%d+", "N") .. "\")")
                end
            end
            if n == 1 and click.sent == 0 then
                local after = why and how == "disabled" and why() or Line()
                local post = Sc.Sell(w).post == button -- (it may say that the AH is busy, never nothing)
                -- the same answer as to the click before it, said again, is one: the line already reads so (FRV-1221)
                local again = post and FM.sellState.word and FM.sellState.word ~= word
                local words = w.Said(said) .. " " .. ((after ~= before or again) and after or "")
                if how == "disabled" then
                    -- grey because the AH is busy (or without a word) is a finding; grey because the action just ended is not
                    if after == "" or not post and (after:lower():find("busy", 1, true) or after:lower():find("throttle", 1, true)) then
                        Finding("busy", what .. ": the button went grey between the look and the click, 0.15 to 0.35 s (" .. (after ~= "" and after or "no reason shown") .. ")")
                    else
                        w.refused = w.refused or {}
                        local text = what .. " (grey at the click): " .. after:gsub("%d+", "N")
                        w.refused[text] = (w.refused[text] or 0) + 1
                    end
                elseif (words:find("busy", 1, true) or words:find("throttle", 1, true)) and not (post and after == FM.AH_BUSY_CLICK) then
                    Finding("busy", what .. ": the click did nothing: " .. words:gsub("%d+", "N"))
                elseif words:gsub("%s", "") == "" then
                    Finding("silent", what .. ": the click did nothing and nothing was said (the line stays \"" .. before:gsub("%d+", "N") .. "\")")
                else
                    w.refused = w.refused or {}
                    local text = what .. ": " .. words:gsub("%d+", "N")
                    w.refused[text] = (w.refused[text] or 0) + 1
                end
            end
        end
    end
    local function BuyRows()
        local list = {}
        local view = FM.AHPageView("buy")
        for _, row in ipairs(view and view.rowsCache or {}) do
            if row.key then list[#list + 1] = row end
        end
        return list
    end
    local function OthersAuctions(mine)
        local list = {}
        for _, id in ipairs(S.ids) do
            local a = S.auctions[id]
            if a.died == nil and (a.owner == "me") == (mine == true) then list[#list + 1] = a end
        end
        return list
    end

    local ACTIONS = {
        { 10, function()
            Go("buy")
            local list = BuyRows()
            if list[1] then w.Safe("BuySelect", FM.BuySelect, rng.pick(list)) end
        end },
        { 16, function()
            Go("buy")
            LookAndClick(Sc.Buy(w).bar.buy, "Buy", rng.chance(0.2) and 2 or 1)
        end },
        { 4, function()
            Go("buy")
            local refresh = Sc.Buy(w).refresh
            if refresh then w.Click(refresh, "Refresh") end
        end },
        { 8, function()
            Go("sell")
            local view = FM.AHPageView("sell")
            local list = view and view.rowsCache or {}
            if list[1] then w.Safe("SellSelect", FM.SellSelect, rng.pick(list).id) end
        end },
        { 12, function()
            Go("sell")
            LookAndClick(Sc.Sell(w).post, "Post", rng.chance(0.2) and 2 or 1)
        end },
        { 14, function()
            Go("auctions")
            local list = Sc.Icons(w)
            if not list[1] then return end
            local icon = rng.pick(list)
            local auction = S.auctions[FM.Dec(icon.row.aid) or -1]
            LookAndClick(icon, "cancel icon", 1, function()
                return auction and auction.died and "It is sold or gone." or nil -- (nothing left to cancel)
            end)
        end },
        { 4, function()
            Go("auctions")
            LookAndClick(FM.AuctionsNextButton and FM.AuctionsNextButton(), "Cancel undercut", 1, function()
                local _, none = FM.AuctionsNextUndercut()
                return none -- (nil while it has an auction to cancel: then nothing but the AH made it grey)
            end)
        end },
        { 3, function()
            Go("auctions")
            local scan = Sc.ScanButton(w)
            if scan then w.Click(scan, "Undercut scan") end
        end },
        -- the other players
        { 8, function()
            local id = rng.chance(0.5) and rng.pick(GOODS) or rng.pick(SINGLES)
            local cheapest = S.Truth(id)[1]
            local unit = (cheapest and cheapest.unit or base[id]) - rng.int(0, 3)
            w.OtherPosts(id, math.max(2, unit), AH.ITEMS[id].stack > 1 and rng.int(5, 60) or 1)
            w.Trace("(another seller posts " .. AH.ITEMS[id].name .. " at " .. unit .. ")")
        end },
        { 6, function()
            local list = OthersAuctions(false)
            if list[1] then
                local a = rng.pick(list)
                local again = w.OtherRelists(a.id, rng.chance(0.6) and a.unit or a.unit - 1)
                w.Trace("(a seller cancels auction " .. a.id .. " of " .. AH.ITEMS[a.item].name .. " and lists it again as " .. (again and again.id or "?") .. ")")
            end
        end },
        { 5, function()
            local list = OthersAuctions(rng.chance(0.5))
            if list[1] then
                local a = rng.pick(list)
                w.OtherBuys(a.id, AH.ITEMS[a.item].stack > 1 and rng.int(1, a.qty) or 1)
                w.Trace("(somebody buys from auction " .. a.id .. " of " .. AH.ITEMS[a.item].name .. (a.owner == "me" and ", yours" or "") .. ")")
            end
        end },
        { 2, function()
            w.Trace("(the player closes the AH and opens it again)")
            w.Close()
            w.Run(rng.between(0.5, 3))
            w.Open(page)
        end },
        { 8, function() w.Run(rng.between(0.5, 4)) end },
    }
    -- The player wants this one: a row of single auctions is chosen and Buy clicked, up to five times, a second apart; while it
    -- is off he waits for it
    local function WantOne()
        Go("buy")
        local id = rng.pick(SINGLES)
        local row
        for _, r in ipairs(BuyRows()) do
            if r.key == tostring(id) then row = r end
        end
        if not row or Sc.Bought(w, id) >= need[id] then return end
        w.Safe("BuySelect", FM.BuySelect, row)
        w.Run(0.3)
        local bought, clicks = Sc.Bought(w, id), 0
        local from = { clicks = #w.clicks, calls = #w.calls, ignored = #w.ignored, bought = #S.bought }
        -- More bought than clicked for this one: a click that bought nothing earlier in the run must not hide it (FRV-1302)
        local function CheckTwice()
            local got, clicked = Random.WantedCount(w, id, from)
            if got > clicked then Finding("twice", "an auction the player wants: " .. got .. " bought with " .. clicked .. " click(s) on Buy") end
        end
        while clicks < 5 do
            local function On()
                local b = Sc.Buy(w)
                return b.enabled and b.text:find("^Buy %d") ~= nil
            end
            local on = w.Until(On, 10)
            if not on then -- (a list from before the auction was posted: he asks for a new one. It can wait for the deep scan, which
                -- reads its list for up to 40 s after it came)
                w.Click(Sc.Buy(w).refresh, "Refresh (wanted)")
                on = w.Until(On, 45)
            end
            local payable
            for _, a in ipairs(S.Truth(id)) do payable = payable or a.owner ~= "me" and a.unit <= base[id] + 3000 end
            if not payable then return end -- (every one he would pay for is gone: nobody trades meanwhile)
            if not on then
                Finding("unbought", "an auction the player can pay: Buy stays off for 55 s, also after a Refresh (" .. Sc.Buy(w).text .. ", " .. Sc.Buy(w).line:gsub("%d+", "N") .. ")")
                return
            end
            LookAndClick(Sc.Buy(w).bar.buy, "Buy (wanted)", 1)
            clicks = clicks + 1
            if w.Until(function() return Sc.Bought(w, id) > bought end, 1) then
                w.Run(1) -- (a second purchase of the same click comes a moment later)
                return CheckTwice()
            end
        end
        Finding("unbought", "an auction the player can pay is not bought after five clicks (" .. Sc.Buy(w).line:gsub("%d+", "N") .. ")")
    end
    if scan then ACTIONS[#ACTIONS + 1] = { 14, WantOne } end
    local total = 0
    for _, a in ipairs(ACTIONS) do total = total + a[1] end

    ------------------------------------------------------------ the rules checked after every step
    -- What Selling and Cancelling say against what the server did (FRV-1039). A cancel or a post is never "Failed" (only a call
    -- the game blocked is, and none is blocked here); "still in your auctions" is said of one the server has; "Posted" of units
    -- the server took
    local chatSeen, claimed, notes = 0, {}, {}
    local function CheckVerdicts()
        for i = chatSeen + 1, #env.printed do
            local text = w.Plain(env.printed[i]):gsub(FM.AH_NOT_TAKEN, "") -- (known: the client told nothing of the call)
            for _, word in ipairs({ "Failed to", "not cancelled", "click again" }) do
                if text:find(word, 1, true) then Finding("verdict", "the chat says \"" .. word .. "\", which nobody knows") end
            end
            local names = text:find("still in your auctions", 1, true) and text
            if names then
                local there = false
                for _, id in ipairs(S.ids) do -- (one that ended in this very frame was there when the chat said it)
                    local a = S.auctions[id]
                    if a.owner == "me" and (a.died == nil or a.died == env.clock) then
                        there = there or names:find(AH.ITEMS[a.item].name, 1, true) ~= nil
                    end
                end
                if not there then Finding("verdict", "the chat says an auction is still there, and the server has none of that item") end
            end
        end
        chatSeen = #env.printed
    end
    -- in the frame it is said: a moment later the server may have done more
    w.OnFrame(function()
        CheckVerdicts()
        local note = FM.sellState.note
        local p = note and note.post
        if not p or note.bad or notes[note] or not note.text:find("^Posted") then return end
        notes[note] = true
        claimed[p.key] = (claimed[p.key] or 0) + p.units
        local took = 0
        for _, post in ipairs(S.posted) do
            if tostring(post.item or post.id) == p.key then took = took + post.qty end
        end
        if took < claimed[p.key] then Finding("verdict", "Selling says \"Posted\" of units the server did not take") end
    end)
    -- What the ledger wrote of an auction of yours that ended
    local function CheckLedger()
        if Random.CancelledAsSold(w) then Finding("verdict", "a cancelled auction is booked as sold") end
        for _, line in ipairs(FM.R().events or {}) do
            local f = FM.Split(line, ",")
            local a = f[7] and S.auctions[FM.Dec(f[7]) or -1]
            if a and a.owner == "me" and f[3] == "ocancel" and a.why ~= "cancel" then Finding("verdict", "an auction that was not cancelled is booked as cancelled") end
        end
    end
    -- Whether a single auction of the item was bought more than 10 s after the last PlaceBid for it: the AddOn waits that long
    local function AnsweredLate(id)
        for _, b in ipairs(S.bought) do
            local asked
            for _, call in ipairs(w.calls) do
                if b.item == id and call.name == "PlaceBid" and call.args[1] == b.id and call.at <= b.at then asked = call.at end
            end
            if asked and b.at - asked > 10 then return true end
        end
        return false
    end
    -- afterscan: a name is never "[]", nothing is bought without a click
    local chatNamed = 0
    local function CheckScan()
        local view = FM.AHPageView(page)
        for _, text in ipairs(view and view.frame and Texts(view.frame, {}, {}) or {}) do
            if text:find("[]", 1, true) then Finding("nameless", "\"[]\" for a name on the tab " .. page) end
        end
        for i = chatNamed + 1, #env.printed do
            if w.Plain(env.printed[i]):find("[]", 1, true) then Finding("nameless", "\"[]\" for a name in the chat") end
        end
        chatNamed = #env.printed
        local clicks = 0
        for _, click in ipairs(w.clicks) do
            if click.how == "clicked" and click.what:find("^Buy") then clicks = clicks + 1 end
        end
        if #S.bought > clicks then Finding("twice", "more purchases than clicks on Buy") end
    end
    local outsideSeen = 0
    local function Check()
        if scan then CheckScan() end
        if #w.errors > 0 then
            for _, e in ipairs(w.errors) do Finding("error", e.what:gsub("%d+", "N") .. ": " .. tostring(e.err):match("^[^\n]*"):gsub("%d+", "N")) end
        end
        if page == "buy" then
            for _, line in ipairs(Sc.BuyLines(w)) do
                local a = line.state == "gone" and S.auctions[line.auctionID]
                if a and a.died == nil then Finding("gone", "an auction is shown as gone while the server still has it") end
            end
        end
        for id, wanted in pairs(need) do
            local got = Sc.Bought(w, id)
            if got > wanted then
                Finding("overbuy", (AH.ITEMS[id].stack > 1 and "a stackable good" or "an item sold per auction") .. ": more units bought than the row's Need"
                    .. (AnsweredLate(id) and ", one of them more than 10 s after its click" or ""))
            end
        end
        for i = outsideSeen + 1, #w.outside do Finding("outside", w.outside[i].name .. " was called outside a click") end
        outsideSeen = #w.outside
    end

    local step = 0
    while scan and env.clock < scanned.at + scan or not scan and step < steps do
        step = step + 1
        local roll, at = rng.next() * total, 0
        for _, a in ipairs(ACTIONS) do
            at = at + a[1]
            if roll < at then
                a[2]()
                break
            end
        end
        w.Run(rng.between(0.1, 1.5))
        Check()
    end

    ------------------------------------------------------------ the end: a quiet AH, then every tab must work again
    local o = w.o
    o.late, o.lost, o.mute, o.dropChance, o.foreignError, o.ghost, o.lag = {}, {}, {}, 0, 0, 0, 0
    w.o.silent, w.nextSilent = {}, {}
    o.forgets, o.needsItem, o.listUpdates = false, {}, false
    w.nextDrop, w.nextLate, w.nextLost, w.nextMute, w.nextRefuse = nil, {}, {}, {}, {}
    w.Trace("(the faults stop: 45 quiet seconds)")
    w.Run(45)
    Check()
    local pending = FM.PurchasePending()
    if pending then Finding("stuck", "a purchase still waits after 45 quiet seconds (stage " .. tostring(pending.stage) .. ")") end
    local held = FM.PurchaseHeld()
    if held then Finding("stuck", "purchases are held after 45 quiet seconds: " .. tostring(held):gsub("%d+", "N")) end
    if FM.SellSending() then Finding("stuck", "a post still waits after 45 quiet seconds") end
    if next(FM.auctionsCancelState.pending) then Finding("stuck", "a cancel is still open after 45 quiet seconds") end
    if FM.searchQueue.waiting then Finding("stuck", "a search still waits for its answer after 45 quiet seconds") end
    if FM.AHBusyReason() then Finding("stuck", "the AH counts as busy after 45 quiet seconds: " .. tostring(FM.AHBusyReason())) end

    -- a new search decides: every auction of another seller can be bought again
    Go("buy")
    local every = {}
    for i, id in ipairs(SINGLES) do every[i] = { key = tostring(id), need = 50, upTo = 500000 } end
    w.Safe("BuyShowSelection", FM.BuyShowSelection, "Every one", every)
    w.Run(0.5)
    for _, id in ipairs(SINGLES) do
        for _, row in ipairs(BuyRows()) do
            if row.key == tostring(id) then w.Safe("BuySelect", FM.BuySelect, row) end
        end
        w.Run(1)
        w.Until(function() return Sc.Buy(w).refresh.enabled ~= false end, 12)
        w.Click(Sc.Buy(w).refresh, "Refresh (the end's check)")
        -- (a gear's first search can stay without an answer, options.sellSearchOfGear: the tab asks again after 2 s)
        local why
        w.Until(function()
            why = nil
            for _, a in ipairs(S.Truth(id)) do
                local line = Sc.BuyLine(w, a.id)
                if a.owner ~= "me" and not (line and line.state == "buy") then why = line and line.state or "not listed" end
            end
            return why == nil
        end, 20)
        local b = Sc.Buy(w)
        if b.row and b.row.key == tostring(id) then
            if why then Finding("gone", "20 s after a new search an auction the server has cannot be bought (" .. why .. ")") end
        else
            Finding("works", "after the quiet: a row of Buying cannot be selected")
        end
    end

    -- the books, after a fresh visit's read of your auctions
    w.Close()
    w.Run(1)
    w.Open("auctions")
    page = "auctions"
    w.Run(8)
    local view = FM.AHPageView("auctions")
    if view then w.Safe("RefreshTable", FM.RefreshTable, view) end
    local listed, extra, missing = {}, 0, 0
    for _, row in ipairs(view and view.rowsCache or {}) do
        if row.state == "run" and row.aid then
            listed[row.aid] = true
            local a = S.auctions[FM.Dec(row.aid) or -1]
            if not (a and a.died == nil and a.owner == "me") then extra = extra + 1 end
        end
    end
    for _, a in ipairs(OthersAuctions(true)) do
        if not listed[FM.Enc(a.id)] then missing = missing + 1 end
    end
    CheckLedger()
    if extra > 0 then Finding("books", "Cancelling lists a running auction the server no longer has, after a fresh read of your auctions") end
    if missing > 0 then Finding("books", "Cancelling does not list an auction of yours the server has, after a fresh read of your auctions") end
    for _, id in ipairs(SINGLES) do
        -- (FM.ItemBoughtSince counts the buyouts of items sold per auction, this session)
        local counted, got = FM.ItemBoughtSince(tostring(id), 0), Sc.Bought(w, id)
        if counted ~= got then
            Finding("books", "an item sold per auction: the AddOn counts " .. (counted > got and "more" or "fewer") .. " buyouts than the server sold")
        end
    end

    -- each tab does its job again
    -- (a cancel)
    local icons = Sc.Icons(w)
    local alive
    for _, icon in ipairs(icons) do
        local a = S.auctions[FM.Dec(icon.row.aid) or -1]
        if a and a.died == nil and icon.state ~= "wait" then alive = icon end -- (dots: its cancel is on its way)
    end
    if alive then
        local before = #S.cancelled
        local on = w.Until(function() return alive.enabled ~= false end, 15)
        if not on then
            Finding("works", "after the quiet: a running auction's cancel icon stays off")
        else
            w.Click(alive, "cancel icon (the end's check)")
            if not w.Until(function() return #S.cancelled > before end, 20) then Finding("works", "after the quiet: a click on a cancel icon cancels nothing") end
        end
    end
    -- (a post)
    w.OtherPosts(9104, 30000, 1, "Fresh")
    w.OtherPosts(9104, 31000, 1, "Fresh")
    w.Give(9104, 1)
    w.Fire("BAG_UPDATE_DELAYED")
    Go("sell")
    w.Run(1.5)
    w.Safe("SellSelect", FM.SellSelect, "9104")
    do
        local before = #S.posted
        local on = w.Until(function() return Sc.Sell(w).enabled and Sc.Sell(w).text:find("Post", 1, true) ~= nil end, 20)
        if not on then
            Finding("works", "after the quiet: Post stays off for a fresh item (" .. Sc.Sell(w).note:gsub("%d+", "N") .. ")")
        else
            for _ = 1, 3 do
                if #w.Calls("PostItem", env.clock - 5) == 0 then
                    w.Click(Sc.Sell(w).post, "Post (the end's check)")
                    w.Run(0.8)
                end
            end
            if not w.Until(function() return #S.posted > before end, 20) then Finding("works", "after the quiet: Post posts nothing") end
        end
    end
    -- (a purchase)
    w.OtherPosts(9105, 30000, 1, "Fresh")
    Go("buy")
    w.Safe("BuyShowSelection", FM.BuyShowSelection, "The end", { { key = "9105", need = 1, upTo = 40000 } })
    do
        local before = Sc.Bought(w, 9105)
        local on = w.Until(function() return Sc.Buy(w).enabled and Sc.Buy(w).text:find("Buy", 1, true) ~= nil end, 20)
        if not on then
            Finding("works", "after the quiet: Buy stays off for a fresh auction (" .. Sc.Buy(w).line:gsub("%d+", "N") .. ")")
        else
            Sc.PressBuy(w, "Buy (the end's check)")
            if not w.Until(function() return Sc.Bought(w, 9105) > before end, 20) then
                Finding("works", "after the quiet: Buy buys nothing (" .. Sc.Buy(w).line:gsub("%d+", "N") .. ")")
            end
        end
    end
    Check()
    return found, w
end

return Random

-- ForeverFreeMarket scan/OpenCancels.lua, ui/AuctionsCancel.lua and scan/Ledger.lua: a cancel whose answer comes late, after the
-- Auction House closed or never (FRV-1039), on the test Auction House (tests/lib/test_ah.lua).
-- Rules:
--   * only AUCTION_CANCELED of its auction or a list of your auctions asked for after the click ends a cancel. After 15 s, an
--     error or a dropped message chat says "no answer yet" or the AH's words and the list is asked for again: never "Failed",
--     never "not cancelled", no second CancelAuction by a click on its dots
--   * a list that lacks the auction: it is cancelled. One that still has it: chat says so, it can be cancelled again
--   * the wait survives the AH's window: the next visit's list decides, and the ledger logs no sale for an auction with an
--     open cancel that left without the AH's word (FM.EndedKind); a reload in between changes nothing
--   * a kept message counts as sent at the next SENT only when no other request went out and none was kept before it
-- The tests named q2c-... are those of FRV-1035.

local H = require("harness")
local AH = require("test_ah")
local Sc = require("ah_scene")

local SACK, GLOVES = 4499, 9401

-- Cancelling with two running auctions of yours, read and without an Undercut scan
local function World(options)
    options = options or {}
    options.seed, options.settings = options.seed or 5, { undercutOnOpen = false }
    local w = AH.New(options)
    w.env.AuctionHouseUtil = { GetErrorText = function(code) return "Error " .. code .. "." end }
    w.first, w.second = w.MyAuction(SACK, 50000, 1), w.MyAuction(GLOVES, 60000, 1)
    w.Open("auctions")
    w.Run(4)
    function w.Aid(a) return w.FM.Enc(a.id) end
    function w.Icon(a)
        for _, icon in ipairs(Sc.Icons(w)) do
            if icon.row.aid == w.Aid(a) then return icon end
        end
        return nil
    end
    function w.Cancel(a) return w.Click(assert(w.Icon(a), "its row shows"), "ban icon") end
    function w.Look(a)
        for _, row in ipairs(Sc.Running(w)) do
            if row.aid == w.Aid(a) then return w.Icon(a).state end
        end
        return "no row"
    end
    -- the chat's lines with this text since the start
    function w.Chat(text)
        local n, last = 0, nil
        for _, line in ipairs(w.env.printed) do
            if w.Plain(line):find(text, 1, true) then n, last = n + 1, w.Plain(line):gsub("^%[[^%]]*%]%s*", "") end
        end
        return n, last
    end
    function w.Logged(a)
        local kinds = {}
        for _, line in ipairs(w.FM.R().events) do
            local f = w.FM.Split(line, ",")
            if f[7] == w.Aid(a) then kinds[#kinds + 1] = f[3] end
        end
        return table.concat(kinds, ",")
    end
    function w.Pending(a) return w.FM.auctionsCancelState.pending[w.Aid(a)] ~= nil end
    function w.Honest()
        H.same({ (w.Chat("Failed")), (w.Chat("not cancelled")), (w.Chat("click again")) }, { 0, 0, 0 }, "no verdict without proof")
        H.same({ #w.errors, #w.outside }, { 0, 0 }, "no Lua error, no call outside a click")
    end
    return w
end

H.test("open cancels: an answer after 20 s: no answer yet, the list is read again, then it is cancelled (q2c-3)", function()
    local w = World()
    w.nextLate.cancel = 20
    w.Cancel(w.first)
    w.Run(1)
    w.Cancel(w.first)
    H.eq(select(2, w.Chat("Already cancelling")), "Already cancelling: its cancel is on its way.", "a click on the dots says what they mean")
    w.Run(13)
    H.same({ w.Look(w.first), (w.Chat("No answer yet")) }, { "wait", 0 }, "14 s: on its way")
    local lists = #w.Calls("QueryOwnedAuctions")
    w.nextLate.owned = 2 -- (the list comes after nothing else told)
    w.Run(1.6)
    H.eq(select(2, w.Chat("No answer yet")), "No answer yet to the cancel of Huge Brown Sack: your auctions are read again to see.", "said once")
    H.eq(#w.Calls("QueryOwnedAuctions") > lists, true, "and asked for")
    w.Run(12)
    H.same({ #w.server.cancelled, w.Logged(w.first), w.Pending(w.first) }, { 1, "ocancel", false }, "its late answer counts")
    w.Close()
    w.Run(1)
    w.Open("auctions")
    w.Run(4)
    H.same({ w.Look(w.first), w.Look(w.second), #w.Calls("CancelAuction") }, { "no row", "on", 1 }, "the next list: its row is gone, one call")
    w.Honest()
end)

H.test("open cancels: an error of another request ends nothing; Cancel undercut and its icon take the others (q2c-2, q2c-2b)", function()
    local w = World()
    w.OtherPosts(SACK, 49000, 1)
    w.OtherPosts(GLOVES, 59000, 1)
    w.Click(Sc.ScanButton(w), "Undercut scan")
    w.Run(6)
    w.nextLate.cancel = 20
    w.Cancel(w.first)
    w.Run(0.3)
    w.ForeignError(7)
    H.eq(select(2, w.Chat("The AH says")), "The AH says: Error 7. Maybe about the cancel of Huge Brown Sack: your auctions are read again to see.",
        "the AH's words, no verdict")
    H.eq(w.Look(w.first), "wait", "its dots stay")
    w.Click(w.FM.AuctionsNextButton(), "Cancel undercut")
    local calls = w.Calls("CancelAuction")
    H.same({ #calls, calls[2] and calls[2].args[1] }, { 2, w.second.id }, "the next undercut one, not the first again")
    w.Run(30)
    H.eq(#w.server.cancelled, 2, "both cancelled")
    w.Honest()
end)

H.test("open cancels: the AH closed right after the click: its late event counts, and nobody says Failed (q2c-4b)", function()
    local w = World()
    w.nextLate.cancel = 0.6
    w.Cancel(w.first)
    w.Run(0.2)
    w.Close()
    H.eq(w.Pending(w.first), true, "still on its way")
    w.Run(2)
    H.same({ w.Pending(w.first), w.Logged(w.first) }, { false, "ocancel" }, "its answer came")
    w.Honest()
end)

H.test("open cancels: the AH closed and no answer heard: the next visit's list books a cancel, no sale (q2c-4)", function()
    local w = World()
    local char = w.FM.PlayerName()
    w.nextLost.cancel = true
    w.Cancel(w.first)
    w.Run(0.2)
    w.Close()
    H.eq(type(w.FM.R().owned[char].open), "table", "kept with the saved list: a reload does not lose it")
    -- the server did cancel it, its event never came
    w.first.died, w.first.why = w.Now(), "cancel"
    w.Run(600)
    w.Open("auctions")
    w.Run(1)
    H.eq(w.Look(w.first) == "on", false, "not to be cancelled a second time before the list came")
    w.Run(4)
    H.same({ w.Logged(w.first), w.Pending(w.first), w.FM.R().owned[char].open }, { "ocancel", false, nil }, "the list lacks it: cancelled")
    H.eq(w.Look(w.first), "no row", "its row is gone")
    w.Honest()
end)

H.test("open cancels: a cancel that never went through: the list still has it, chat says so and it can be cancelled again", function()
    local w = World()
    w.nextLost.cancel = true
    w.Cancel(w.first)
    w.Run(25)
    H.eq(select(2, w.Chat("still in your auctions")),
        "Huge Brown Sack is still in your auctions: its cancel has not gone through. You can cancel it again.", "what the list shows")
    H.eq(w.Look(w.first), "on", "its icon is red again")
    w.Cancel(w.first)
    w.Run(3)
    H.same({ #w.server.cancelled, w.Logged(w.first) }, { 1, "ocancel" }, "the second click cancels it")
    w.Honest()
end)

H.test("open cancels: a list asked for before the click decides nothing", function()
    local w = World()
    w.nextLate.owned = 1
    w.env.C_AuctionHouse.QueryOwnedAuctions({})
    w.Run(0.3)
    w.nextLate.cancel = 6
    w.Cancel(w.first)
    w.Run(3)
    H.same({ w.Pending(w.first), (w.Chat("still in your auctions")) }, { true, 0 }, "it was asked before")
    w.Run(12)
    H.eq(#w.server.cancelled, 1, "cancelled")
    w.Honest()
end)

H.test("open cancels: a dropped message, five quick cancels: no verdict, the lists tell which went through (q2c-5)", function()
    local w = AH.New({ seed = 9, settings = { undercutOnOpen = false } })
    local mine = {}
    for i = 1, 5 do mine[i] = w.MyAuction(9100 + i, 50000 + i, 1) end
    w.Open("auctions")
    w.Run(4)
    for i = 1, 5 do
        for _, icon in ipairs(Sc.Icons(w)) do
            if icon.row.aid == w.FM.Enc(mine[i].id) then
                w.Click(icon, "ban icon " .. i)
                break
            end
        end
    end
    w.Run(40)
    H.eq(next(w.FM.auctionsCancelState.pending), nil, "every one was told")
    local listed = {}
    for _, row in ipairs(Sc.Running(w)) do listed[row.aid] = true end
    for i = 1, 5 do
        H.eq(listed[w.FM.Enc(mine[i].id)] == true, mine[i].died == nil, "auction " .. i .. ": its row is the server's")
    end
    for _, line in ipairs(w.env.printed) do
        H.eq(w.Plain(line):find("Failed", 1, true) or w.Plain(line):find("not cancelled", 1, true), nil, w.Plain(line))
    end
    H.eq(#w.errors, 0, "no Lua error")
end)

-- One CancelAuction on a busy throttle, its events fired by hand
local function Kept()
    local w = World()
    w.nextLost.owned = true
    w.env.C_AuctionHouse.QueryOwnedAuctions({}) -- the throttle is busy for 5 s
    w.Run(0.1)
    return w, w.FM.auctionsCancelState
end

H.test("open cancels: a kept message is sent at the next SENT, not when another request was made or kept meanwhile (q2c-6)", function()
    local w, S = Kept()
    w.Cancel(w.first)
    local p = S.pending[w.Aid(w.first)]
    H.same({ p.queued, p.sent }, { true, nil }, "kept")
    w.Fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
    H.eq(p.sent ~= nil, true, "its own turn")
    -- another request since
    w, S = Kept()
    w.Cancel(w.first)
    p = S.pending[w.Aid(w.first)]
    w.o.busy.owned.does = "lost" -- (the other request leaves the cancel's place alone)
    w.env.C_AuctionHouse.QueryOwnedAuctions({})
    w.Fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
    H.eq(p.sent, nil, "whose it was is not known")
    w.ForeignError(7)
    H.same({ w.Pending(w.first), (w.Chat("The AH says")) }, { true, 0 }, "nor is the error that follows about it")
    -- another one kept before it
    w, S = Kept()
    w.Fire("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED")
    w.Cancel(w.first)
    p = S.pending[w.Aid(w.first)]
    w.Fire("AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
    H.eq(p.sent, nil, "the first SENT is the earlier one's")
end)

H.test("open cancels: what the ledger books for an auction that left the list", function()
    local w = World()
    local FM = w.FM
    local now = FM.Now()
    local open = { open = { a = now - 600 } }
    local function Kind(snap, word, units, left, gap, watching, full) return FM.EndedKind(snap, "a", word, units, left, gap, watching, full) end
    H.eq(Kind({}, nil, 1, 80000, 600, false, 1), "osold", "no cancel, gone while you were away")
    H.eq(Kind(open, nil, 1, 80000, 600, false, 1), "ocancel", "with an open cancel: no sale would be gone so soon")
    H.eq(Kind(open, nil, 1, 500, 600, false, 1), "ogone", "it may have run out")
    H.eq(Kind(open, nil, 1, 80000, 600, false, 0), "ogone", "a list the client did not have in full")
    H.eq(Kind({ open = { a = now - 7200 } }, nil, 1, 80000, 7300, false, 1), "ogone", "after an hour a sale would be gone too: its mail tells")
    H.eq(Kind(open, { nsold = true }, 1, 80000, 600, false, 1), "osold", "the AH's word goes before")
    H.eq(Kind(open, { nsold = true }, 20, 80000, 600, false, 1), "ogone", "of a stack it says only that a part sold")
    H.eq(Kind(open, { nexpired = true }, 1, 80000, 600, false, 1), "ogone", "it ran out")
    H.eq(Kind({}, nil, 1, 80000, 600, true, 1), "ocancel", "watching, no cancel seen")
    H.eq(Kind({}, nil, 1, 500, 600, true, 1), "ogone", "watching, its time was over")
end)

-- Rule (FRV-1040): an incomplete list ends no cancel, also when the one before it was incomplete too
H.test("open cancels: incomplete lists that lack its auction leave a cancel open, the complete one ends it", function()
    local w = World()
    local api, me = w.env.C_AuctionHouse, w.FM.PlayerName()
    local count, info = api.GetNumOwnedAuctions, api.GetOwnedAuctionInfo
    w.FM.R().owned[me].full = 0 -- (as 1.241 stored one that never came whole)
    w.nextLost.cancel = true
    w.Cancel(w.first)
    local id, whole = w.first.id, false
    api.HasFullOwnedAuctionResults = function() return whole end
    local function Rows()
        local rows = {}
        for i = 1, count() do
            local row = info(i)
            if row.auctionID ~= id then rows[#rows + 1] = row end
        end
        return rows
    end
    api.GetNumOwnedAuctions = function() return #Rows() end
    api.GetOwnedAuctionInfo = function(i) return Rows()[i] end
    for _ = 1, 2 do
        w.Fire("OWNED_AUCTIONS_UPDATED")
        w.Run(8)
    end
    H.same({ w.Pending(w.first), w.Logged(w.first), (w.Chat("sold before")) }, { true, "", 0 }, "still open, nothing booked, no word of a sale")
    H.eq(type(w.FM.R().owned[me].open[w.Aid(w.first)]), "number", "also in the saved list")
    whole = true
    w.Fire("OWNED_AUCTIONS_UPDATED")
    w.Run(3)
    H.same({ w.Pending(w.first), w.Logged(w.first) }, { false, "ocancel" }, "the complete list lacks it: cancelled")
    w.Honest()
end)

for _, full in ipairs({ 1, 0 }) do
    H.test("open cancels: an incomplete list asked for after the click that still has the auction: it can be cancelled again (saved list " .. full .. ")", function()
        local w = World()
        w.FM.R().owned[w.FM.PlayerName()].full = full
        w.nextLost.cancel = true
        w.Cancel(w.first)
        w.env.C_AuctionHouse.HasFullOwnedAuctionResults = function() return false end
        w.Run(35) -- (no answer after 15 s: the list is asked for again, and waited for)
        H.same({ w.Pending(w.first), w.Logged(w.first), (w.Chat("still in your auctions")) }, { false, "", 1 }, "told once")
        H.eq(w.FM.R().owned[w.FM.PlayerName()].open, nil, "no cancel is open")
        w.Cancel(w.first)
        w.Run(3)
        H.eq(w.Logged(w.first), "ocancel", "the second click cancels it")
        w.Honest()
    end)
end

-- ForeverFreeMarket's Buying, Selling and Cancelling in random runs at the test Auction House (FRV-1038): a player who clicks
-- through the three tabs while others trade and the AH answers late, never or wrong. The rules that must always hold are in
-- the head of tests/lib/ah_random.lua.
-- Rules of this file:
--   * a finding that is not in KNOWN fails its profile's test, with the seed and the last 35 lines of the trace. To run one
--     again: tests/ahrandom.sh <profile> <seed> <seed> <folder for the trace>
--   * a finding of KNOWN that does not appear any more fails too: the ticket that fixed it takes its entry out
--   * the profile afterscan really has the minutes after a deep scan: its list is told of for minutes, buyouts and searches are ignored
--   * the same profile and seed give the same trace

local H = require("harness")
local AH = require("test_ah")
local Random = require("ah_random")

local STEPS = 150
-- The seeds of each profile; more of them by hand: tests/ahrandom.sh
local SEEDS = {
    measured = { 2, 9, 13 }, slow = { 2, 9 }, lossy = { 1, 15 }, drops = { 1, 2, 7 },
    mute = { 4, 9, 30 }, errors = { 3, 4, 10 }, ghosts = { 1, 2 }, evening = { 2, 20, 25, 62 }, afterscan = { 6, 12, 53 },
}
-- (afterscan: seeds with ignored buyouts and ignored searches, about 1 in 20 has both since FRV-1265 and FRV-1267)

-- The open findings, each with the ticket that fixes it (those of FRV-1035 are all fixed: FRV-1041 took the last ones out). One is
-- { kind = "busy", text = "Post: ...", ticket = "FRV-<n>", profile = "measured", seeds = { 6, 17 } }: kind and text as the run says them
-- (a part of the text is enough), and where else it was seen (profile, seeds), tried when the seeds above do not show it: a
-- change of anything in a run moves its later steps, so a finding can wander to other seeds without being fixed. story = a
-- function that decides for a rare one: true while it is still there
local KNOWN = {}

local function Known(finding)
    for _, known in ipairs(KNOWN) do
        if finding.kind == known.kind and finding.detail:find(known.text, 1, true) then return known end
    end
    return nil
end

local seen = {}

-- One run: its unknown findings as text, nil when it has none, and its world
local function Unknown(profile, seed)
    local bad
    local found, w = Random.Run(profile, seed, STEPS)
    for _, finding in ipairs(found) do
        local known = Known(finding)
        if known then
            seen[known] = true
        else
            bad = (bad or "") .. string.format("\n%s, seed %d, %.1f s after login: %s: %s\n%s", profile, seed, finding.at, finding.kind,
                finding.detail, finding.tail)
        end
    end
    return bad, w
end

local ignored, told = { PlaceBid = 0, SendSearchQuery = 0 }, {} -- what the runs after a scan had of its faults

for _, profile in ipairs(Random.ORDER) do
    H.test("random runs at the AH, " .. profile .. ": no finding that is not known", function()
        local bad = {}
        for _, seed in ipairs(SEEDS[profile]) do
            local text, w = Unknown(profile, seed)
            bad[#bad + 1] = text
            if profile == "afterscan" then
                for _, call in ipairs(w.ignored) do ignored[call.call] = (ignored[call.call] or 0) + 1 end
                told[#told + 1] = w.fired.REPLICATE_ITEM_LIST_UPDATE
            end
        end
        if bad[1] then error("a new finding (FRV-1038: a bug, or a known one the list words otherwise)" .. table.concat(bad), 0) end
    end)
end

H.test("random runs at the AH, afterscan: the scan's list is told of for minutes, and the client ignores buyouts and searches", function()
    H.eq(#told, #SEEDS.afterscan, "its runs")
    for i, n in ipairs(told) do H.eq(n >= 210 * 3, true, "run " .. i .. ": three and more updates a second for 3.5 minutes at least, " .. n) end
    for call, n in pairs(ignored) do H.eq(n > 0, true, call .. " ignored (none: a change moved the runs, take seeds that have it)") end
end)

H.test("random runs at the AH, afterscan: an ignored click does not hide that the next one bought two (FRV-1311)", function()
    local SACK, from = 4496, { clicks = 1, calls = 1, ignored = 1, bought = 1 }
    -- a world with one click, call, ignored call and purchase from before, then those of the auctions wanted
    local function Count(ignored, calls, bought)
        local w = { clicks = { { what = "Buy (wanted)", how = "clicked" } }, calls = { { name = "PlaceBid", args = { 1 } } },
            ignored = { { call = "PlaceBid", item = SACK } }, server = { bought = { { id = 1, item = SACK } } } }
        for _ = 1, 2 do w.clicks[#w.clicks + 1] = { what = "Buy (wanted)", how = "clicked" } end
        for _, call in ipairs(ignored) do w.ignored[#w.ignored + 1] = { call = call, item = SACK } end
        for _, id in ipairs(calls) do w.calls[#w.calls + 1] = { name = "PlaceBid", args = { id } } end
        for _, id in ipairs(bought) do w.server.bought[#w.server.bought + 1] = { id = id, item = SACK } end
        return { Random.WantedCount(w, SACK, from) }
    end
    H.same(Count({ "PlaceBid" }, { 2, 2, 3 }, { 2, 3 }), { 2, 1 }, "the first ignored, the second bought two: more bought than clicked")
    H.same(Count({ "PlaceBid" }, { 2, 2 }, { 2 }), { 1, 1 }, "the first ignored, the second bought one")
    H.same(Count({ "SendSearchQuery" }, { 2, 3 }, { 2, 3 }), { 2, 2 }, "an ignored search is no click on Buy")
    H.same(Count({}, { 2, 3 }, { 1, 2, 3 }), { 2, 2 }, "one asked for before arrives now: not theirs")
end)

H.test("random runs at the AH: a stack sold in part before its cancel is no cancel booked as sold, a unit more is (FRV-1348)", function()
    local w = AH.New({ seed = 1 })
    local FM = w.FM
    local stack = w.MyAuction(9003, 353, 30).id
    w.Open("auctions")
    w.Run(8)
    w.OtherBuys(stack, 29)
    w.Owned()
    w.Run(8)
    w.Safe("CancelAuction", w.env.C_AuctionHouse.CancelAuction, stack)
    w.Run(8)
    H.eq(w.server.auctions[stack].why, "cancel", "the last unit is cancelled")
    local units = 0
    for _, line in ipairs(FM.R().events) do
        local f = FM.Split(line, ",")
        if f[3] == "osold" and f[7] == FM.Enc(stack) then units = units + FM.Dec(f[5]) end
    end
    H.eq(units, 29, "the ledger has the 29 that were sold")
    H.eq(Random.CancelledAsSold(w), false, "and that is no finding")
    FM.Log("events", table.concat({ FM.Stamp(FM.Now()), "Tester", "osold", "9003", FM.Enc(1), FM.Enc(353), FM.Enc(stack), "" }, ","))
    H.eq(Random.CancelledAsSold(w), true, "the cancelled unit booked as sold too is one")
end)

H.test("random runs at the AH: every known finding still appears", function()
    local gone = {}
    for _, known in ipairs(KNOWN) do
        if not seen[known] and known.story then seen[known] = known.story() end
        for _, seed in ipairs(known.seeds or {}) do
            if seen[known] then break end
            Unknown(known.profile, seed) -- (only for the known one: these seeds are extra)
        end
        if not seen[known] then
            gone[#gone + 1] = known.ticket .. ": " .. known.kind .. ": " .. known.text .. ": did not appear. Fixed: remove it from the list."
                .. " Not fixed: a sweep (tests/ahrandom.sh) tells the seeds that show it now"
        end
    end
    if gone[1] then error(table.concat(gone, "\n      "), 0) end
end)

H.test("random runs at the AH: the same profile and seed give the same trace", function()
    local _, first = Random.Run("evening", 7, 40)
    local _, again = Random.Run("evening", 7, 40)
    H.eq(#first.trace > 50, true, "a trace")
    H.eq(first.Tail() == again.Tail(), true, "the same trace twice")
    local _, other = Random.Run("evening", 8, 40)
    H.eq(first.Tail() == other.Tail(), false, "another seed's trace is the same")
end)

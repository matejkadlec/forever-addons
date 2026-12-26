-- ForeverFreeMarket's Buying, Selling and Cancelling in random runs at the test Auction House (FRV-1038): a player who clicks
-- through the three tabs while others trade and the AH answers late, never or wrong. The rules that must always hold are in
-- the head of tests/lib/ah_random.lua.
-- Rules of this file:
--   * a finding that is not in KNOWN fails its profile's test, with the seed and the last 35 lines of the trace. To run one
--     again: tests/ahrandom.sh <profile> <seed> <seed> <folder for the trace>
--   * a finding of KNOWN that does not appear any more fails too: the ticket that fixed it takes its entry out
--   * the same profile and seed give the same trace

local H = require("harness")
local AH = require("test_ah")
local Sc = require("ah_scene")
local Random = require("ah_random")

local STEPS = 150
local SACK = 4499 -- Huge Brown Sack, sold one per auction
-- The seeds of each profile; more of them by hand: tests/ahrandom.sh
local SEEDS = {
    measured = { 2, 9, 13 }, slow = { 2, 9 }, lossy = { 1, 15 }, drops = { 1, 2, 7 },
    mute = { 4, 9, 30 }, errors = { 3, 4, 10 }, ghosts = { 1, 2 }, evening = { 2, 20, 25 },
}

-- Two findings are rare (1 of 320 runs each), so any change could move them out of the seeds. Each has a story of its own that
-- says whether it is still there
-- A post of two single auctions whose second message the server never answers: the AH counts as busy after 45 quiet seconds
local function PostingSeveral()
    local w = AH.New({ seed = 41, settings = { undercutOnOpen = false } })
    w.Give(SACK, 2)
    w.OtherPosts(SACK, 80000, 1, "Seller1")
    w.Open("sell")
    w.Run(4)
    w.FM.SellSelect(tostring(SACK))
    assert(w.Until(function() return Sc.Sell(w).enabled end, 15), "Post is on: " .. Sc.Sell(w).note)
    w.Click(Sc.Sell(w).post, "Post")
    assert(w.Until(function() return #w.server.posted == 1 end, 5), "the first of the two is posted")
    w.nextLost.post = true
    w.Run(45)
    return #w.server.posted == 1 and w.FM.AHBusyReason() ~= nil
end
-- A purchase the AH handles after 14 s: a newer list shows the auction still there, the tab takes it for not bought and offers
-- a cheaper one that came meanwhile
local function TwoBought()
    local w = AH.New({ seed = 42 })
    w.OtherPosts(SACK, 58000, 1, "Seller1")
    w.Open("buy")
    w.FM.BuyShowSelection("One", { { key = tostring(SACK), need = 1, upTo = 60000 } })
    assert(w.Until(function() return Sc.Buy(w).enabled and Sc.Buy(w).text == "Buy 1" end, 15), "Buy is on: " .. Sc.Buy(w).line)
    w.nextLate.bid = 14
    Sc.PressBuy(w)
    w.Run(3)
    w.OtherPosts(SACK, 57000, 1, "Seller2")
    w.Run(7.5)
    w.Click(Sc.Buy(w).refresh, "Refresh")
    w.Run(1.5)
    if Sc.Buy(w).enabled then Sc.PressBuy(w) end
    w.Run(10)
    assert(Sc.Bought(w, SACK) >= 1, "the late purchase goes through")
    return Sc.Bought(w, SACK) == 2
end

-- The open findings of FRV-1035 (its result, part 4), each with the ticket that fixes it: kind and text as the run says them
-- (a part of the text is enough), and where else it was seen (profile, seeds), tried when the seeds above do not show it: a
-- change of anything in a run moves its later steps, so a finding can wander to other seeds without being fixed. story = the
-- function above that decides for a rare one
local KNOWN = {
    { kind = "silent", text = "Post: the click did nothing and nothing was said", ticket = "FRV-1041", profile = "measured", seeds = { 6, 17, 18 } },
    { kind = "busy", text = "Post: the button went grey between the look and the click", ticket = "FRV-1041", profile = "evening", seeds = { 1, 11, 14 } },
    { kind = "busy", text = "Post: the click did nothing:  The AH is busy", ticket = "FRV-1041", profile = "errors", seeds = { 9, 16, 24 } },
    -- (the cancel takes the place of a purchase, a search or a post that waits: that all kinds share the client's one waiting
    -- place is assumed, AH.BUSY)
    { kind = "denied", text = "the chat says a cancel was not done, and then it goes through", ticket = "FRV-1039", profile = "evening", seeds = { 21 } },
    { kind = "stuck", text = "purchases are held after 45 quiet seconds", ticket = "FRV-1041", profile = "drops", seeds = { 16, 24, 31 } },
    { kind = "stuck", text = "the AH counts as busy after 45 quiet seconds: posting several auctions", ticket = "FRV-1041", story = PostingSeveral },
    -- (what is left of FRV-1034's: only when an answer takes more than 10 s, which nobody has seen. Any other one is new)
    { kind = "overbuy", text = "an item sold per auction: more units bought than the row's Need, one of them more than 10 s after its click", ticket = "FRV-1178", story = TwoBought },
}

local function Known(finding)
    for _, known in ipairs(KNOWN) do
        if finding.kind == known.kind and finding.detail:find(known.text, 1, true) then return known end
    end
    return nil
end

local seen = {}

-- One run: its unknown findings as text, nil when it has none
local function Unknown(profile, seed)
    local bad
    for _, finding in ipairs((Random.Run(profile, seed, STEPS))) do
        local known = Known(finding)
        if known then
            seen[known] = true
        else
            bad = (bad or "") .. string.format("\n%s, seed %d, %.1f s after login: %s: %s\n%s", profile, seed, finding.at, finding.kind,
                finding.detail, finding.tail)
        end
    end
    return bad
end

for _, profile in ipairs(Random.ORDER) do
    H.test("random runs at the AH, " .. profile .. ": no finding that is not known", function()
        local bad = {}
        for _, seed in ipairs(SEEDS[profile]) do bad[#bad + 1] = Unknown(profile, seed) end
        if bad[1] then error("a new finding (FRV-1038: a bug, or a known one the list words otherwise)" .. table.concat(bad), 0) end
    end)
end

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

-- ForeverFreeMarket's Buying, Selling and Cancelling in random runs at the test Auction House (FRV-1038): a player who clicks
-- through the three tabs while others trade and the AH answers late, never or wrong. The rules that must always hold are in
-- the head of tests/lib/ah_random.lua.
-- Rules of this file:
--   * a finding that is not in KNOWN fails its profile's test, with the seed and the last 35 lines of the trace. To run one
--     again: tests/ahrandom.sh <profile> <seed> <seed> <folder for the trace>
--   * a finding of KNOWN that does not appear any more fails too: the ticket that fixed it takes its entry out
--   * the same profile and seed give the same trace

local H = require("harness")
local Random = require("ah_random")

local STEPS = 150
-- The seeds of each profile; more of them by hand: tests/ahrandom.sh
local SEEDS = {
    measured = { 2, 4, 9 }, slow = { 1, 2, 9 }, lossy = { 3, 9, 14 }, drops = { 1, 2, 8 },
    mute = { 3, 6, 9 }, errors = { 1, 4, 10 }, ghosts = { 1, 2, 9 }, evening = { 2, 7, 16 },
}

-- The open findings of FRV-1035 (its result, part 4), each with the ticket that fixes it: kind and text as the run says them
-- (a part of the text is enough), and where else it was seen (profile, seeds), tried when the seeds above do not show it: a
-- change of anything in a run moves its later steps, so a finding can wander to other seeds without being fixed
local KNOWN = {
    { kind = "silent", text = "Post: the click did nothing and nothing was said", ticket = "FRV-1041", profile = "measured", seeds = { 11, 18, 20 } },
    { kind = "busy", text = "Post: the button went grey between the look and the click", ticket = "FRV-1041", profile = "measured", seeds = { 34 } },
    { kind = "busy", text = "Post: the click did nothing:  The AH is busy", ticket = "FRV-1041", profile = "errors", seeds = { 9, 16, 24 } },
    -- (needs a post and a cancel to share the client's one waiting place: assumed, AH.BUSY.post)
    { kind = "denied", text = "the chat says a cancel was not done, and then it goes through", ticket = "FRV-1039", profile = "evening", seeds = { 21 } },
    { kind = "stuck", text = "purchases are held after 45 quiet seconds", ticket = "FRV-1041", profile = "drops", seeds = { 17, 26, 36 } },
    { kind = "stuck", text = "the AH counts as busy after 45 quiet seconds: posting several auctions", ticket = "FRV-1041", profile = "lossy", seeds = {} },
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
        for _, seed in ipairs(known.seeds) do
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

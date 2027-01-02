local _, FM = ...

-- A flip pick: its live listings (FM.FlipLiveState) and its judging (EvaluateFlip)
local PP = FM.PicksPlan

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format

local AH_CUT, LISTING_HOURS, EMPTY, M, Count, Median = PP.AH_CUT, PP.LISTING_HOURS, PP.EMPTY, PP.M, PP.Count, PP.Median
local GREY, ORANGE, WHITE = PP.GREY, PP.ORANGE, PP.WHITE
local Earns, UnderProfit, Ladder, Yours, Room = PP.Earns, PP.UnderProfit, PP.Ladder, PP.Yours, PP.Room
local ListingNote, Deposit8, Demand, Batch = PP.ListingNote, PP.Deposit8, PP.Demand, PP.Batch
local HeldOf, StockWhere = PP.HeldOf, PP.StockWhere
local NewTrial, TrialPut, TrialAdd = PP.NewTrial, PP.TrialPut, PP.TrialAdd
local AHBuys, NoGold, Pct, WhenText = PP.AHBuys, PP.NoGold, PP.Pct, PP.WhenText
local TooSmall, LessForWait, HeldUnit, HeldLine, SellAtLeastNote = PP.TooSmall, PP.LessForWait, PP.HeldUnit, PP.HeldLine, PP.SellAtLeastNote
local NoExpected, StockPick, HeldWait = PP.NoExpected, PP.StockPick, PP.HeldWait
local NoFairChance, ConfidenceLines, WaitConfidence = PP.NoFairChance, PP.ConfidenceLines, PP.WaitConfidence
local LadderAfter = PP.LadderAfter

---------------------------------------------------------------- live listings of a flip (FRV-214)
-- A deep scan is a look at the AH minutes before you buy, and its cheapest listings go first (measured on FRV-214: of
-- the flip picks searched about 2 minutes after their scan, 13% had lost their cheap units; at the next scan, about 1.5
-- hours later, 73%). So a flip pick is judged on the listings of a full AH search of its item that is newer than the
-- snapshot when there is one (scan/Search.lua FM.live: confirmed), else on the snapshot, and says that nothing confirmed it.
-- Its Confidence is the one of its listing alone (FRV-1022; x 0.85 until a search confirmed it before)

local CONFIRM_FRESH = 300 -- a confirming search counts for 5 minutes (review round 2: 28% of the cheapest listings go
                          -- within 5 to 10 minutes); at the AH the check searches each flip again after 2

-- FM.FlipLive (the live listings of others of an item newer than a snapshot), FM.FlipLadder, FM.FlipBrowseGone and
-- FM.FlipGoneWhy are in trade/calc/Reading.lua: the Flip tab judges its rows by them too (FRV-390)

-- "18:52"
local function Clock(t)
    return date("%H:%M", t)
end

-- Units of an item this character bought since a time: commodities from trade/Cost.lua's purchase log, items sold per
-- auction from this session's buyouts (scan/Search.lua, review round 2)
local function BoughtSince(key, since)
    return (FM.BoughtSince and FM.BoughtSince(key, since or 0) or 0)
        + (FM.ItemBoughtSince and FM.ItemBoughtSince(key, since or 0) or 0)
end

-- All you took off its listings since then: also what the sniper bought in a vendor's place (FRV-1319)
local function TakenOff(key, since)
    return BoughtSince(key, since) + (FM.SnipedVendorSince and FM.SnipedVendorSince(key, since) or 0)
end

-- The units a search shows at or under a price, and whether it knows them all: a partial answer (FRV-625,
-- FM.FlipPartial) knows only the listings under its dearest price, the rest of its ladder is what was known before
function FM.FlipLiveUnits(live, top)
    local n = 0
    for _, level in ipairs(type(live) == "table" and live.ladder or EMPTY) do
        if level[1] > top then break end
        n = n + level[2]
    end
    return n, not (live and live.partial) or live.upTo > top
end

-- A confirming search still counts: at most CONFIRM_FRESH old
local function Fresh(live)
    return live ~= nil and FM.Now() - live.t <= CONFIRM_FRESH
end

-- A flip pick of the plan shown against the newest search of its item (FRV-214): "confirmed" while that search, newer
-- than the snapshot the pick came from, still shows the units it buys at its prices (of others, at most its highest
-- price) or you bought them since that snapshot (review round 1: your own purchase is no "gone"; one the sniper
-- confirmed and the server has not answered yet counts too), "gone" when there are fewer, or when a browse search since
-- shows its cheapest listing above the pick's price (FRV-391, FM.FlipBrowseGone: it never confirms one); nil without
-- such a search. A partial answer counts as far as it tells (FRV-625, FM.FlipLiveUnits): the units it shows are enough,
-- or it shows every listing up to the pick's price; else the last full one decides. Also the search, the units it counts
-- and the units the pick needs. A frozen pick counts what its own plan buys and has bought (FM.FrozenFlipBought)
function FM.FlipLiveState(pick)
    if type(pick) ~= "table" or pick.kind ~= "flip" or not pick.mainTop then return nil end
    local since = pick.seenAt or 0
    local _, live = FM.FlipLadder(pick.key, since, EMPTY)
    local browse = FM.FlipBrowseGone(pick.key, since, pick.mainTop)
    if not (live or browse) then return nil end
    local need, have
    local flight = FM.InFlightOf and FM.InFlightOf(pick.key) or 0
    if pick.frozen or pick.boughtAt then
        need, have = 0, FM.FrozenFlipBought(pick, pick.key, nil, nil, flight)
        for _, b in ipairs(type(pick.buys) == "table" and pick.buys or EMPTY) do
            if b.key == pick.key then need = need + (b.ah or 0) end
        end
    else
        need = math_max(1, (pick.listUnits or 0) - (pick.held or 0))
        have = BoughtSince(pick.key, pick.seenAt) + flight
    end
    if browse and have < need then return "gone", browse, have, need end
    if not live then return nil end
    local units, known = FM.FlipLiveUnits(live, pick.mainTop)
    if not known and have + units < need then
        live = FM.FlipLive(pick.key, since)
        if not live then return nil end
        units = FM.FlipLiveUnits(live, pick.mainTop)
    end
    have = have + units
    return have >= need and "confirmed" or "gone", live, have, need
end

-- What the buy step of a flip pick adds (ui/table/PicksRow.lua's steps line): "(not confirmed yet)" until a search confirms it,
-- "(confirmed 18:52)", "" for any other pick. Before it the units that search shows beyond the plan's (FRV-1124, FM.FlipsJudged):
-- "(2 more since the plan, confirmed 18:52)" the pick buys them too, "(2 more at this price, ...)" your number leaves them
function FM.FlipBuyNote(pick)
    if type(pick) ~= "table" or pick.kind ~= "flip" or FM.PickDone(pick) then return "" end
    local state, live = FM.FlipLiveState(pick)
    local more = (pick.grown or 0) > 0 and Count(pick.grown) .. " more since the plan, " or ""
    if state == "confirmed" then
        if pick.more then
            more = Count(pick.more.n) .. (pick.more.same and " more at this price, "
                or pick.more.n == 1 and " more cheap one, " or " more cheap ones, ")
        end
        -- an old confirmation says when it was (review round 2): away from the AH nothing confirms it again
        if Fresh(live) then return " (" .. more .. "confirmed " .. Clock(live.t) .. ")" end
        return " (" .. more .. "not confirmed since " .. Clock(live.t) .. ")"
    end
    if state == "gone" then return "" end
    return " (" .. more .. "not confirmed yet)"
end

-- The tooltip note of a flip pick's live state: one line of pick.reasons, marked live (review round 2: an out of scope
-- pick gets lines put in front of its reasons, so FM.FlipSearched finds it by the mark, not by its place)
local function LiveNote(pick, state, live, have, need)
    if state == "confirmed" then
        return { "n", string_format("Confirmed by the AH search at %s: its cheap listings are there.", Clock(live.t)), GREY,
            live = true }
    elseif state == "gone" then
        -- (FRV-625: it leaves, or is cut to what is left, a second later: FM.PicksSettle)
        return { "n", string_format("Gone: the AH search at %s shows %s of its %s cheap units.", Clock(live.t),
            Count(have or 0), Count(need or 1)), "|cFFFF5555", live = true }
    end
    return { "n", string_format("Seen in the %s of %s, not confirmed yet: cheap listings go fast. While the AH is open FFM searches it within seconds.",
        pick.seenSource == "api" and "feed snapshot" or "deep scan", Clock(pick.seenAt or FM.Now())), ORANGE, live = true }
end

-- Where the amount of a Dip pick comes from (FRV-853): the rule's one batch, or the two of a commodity's clean Dip. line = its
-- size line (n = the units it buys, batch = the units of one, batches = 1 or 2; a pick frozen before FRV-853 has only n; single =
-- why a clean Dip buys one all the same, FRV-1235)
local SINGLE = { expected = "a second one would not add to its expected profit",
    minimum = "with a second one it would be under your minimum profit", pick = "with a second one it would be no pick" }
local function DipSize(line, d)
    if not line.batch then return "The buy is one listing's worth: " .. Count(line.n) end
    local most = line.batches * line.batch
    if line.n > most then
        return string_format("The buy is %s, more than the rule's %s: %s", Count(line.n),
            line.batches > 1 and "two batches" or "one batch", Count(most))
    end
    return string_format("The buy is %s, %s%s", Count(line.n), line.n < most and "at most " or "",
        line.batches > 1 and "two batches: a short wait and no slide before it" or SINGLE[line.single] and "one batch: " .. SINGLE[line.single]
        or string_format("one batch: %s of the buyers of 8h (%s a day)", d.commodity and "6%" or "half", Count(d.buyers)))
end

-- What a Dip pick says of its wait, by the units of others under its list price (FRV-831). pick.dip = { depth, hours =
-- those units and their hours of buyers, buyers (a day), commodity, p8, p24 (pick.chance: within 48h), at = the time of
-- the AH search they were counted from (nil: the plan's own), slid, usual = a commodity's slide before it (FM.FlipSlid) and
-- its usual price, which keep a new count in the same column of cells (FRV-852), plan = { depth, p, hours, conf, expected,
-- score = as planned, all, worst = its expected profit and its worst case, listing = the Confidence of its listing at the
-- target (FRV-1022; none in a pick frozen before, whose conf was another number) } }.
-- Sets the count and writes everything that follows from it: the wait step, the tooltip's lines marked dip ("list",
-- "sells", "conf", "size", "note"), the hours and chances (FM.FlipWait), the Confidence (the chance of the depth now x the
-- listing's) and Expected: what the chance of the depth now
-- leaves of the profit the plan expected, never more than planned (a smaller depth shows its hours and chances, its
-- profit counts from the next plan on). Behind more than FLIP.DEPTH_MAX hours the rule makes no Dip (it lost there): the
-- pick says so in orange and nothing is expected of it. A pick judged before can share its tables with this one (Again
-- below): new ones are set, none is changed
function FM.SetPickDepth(pick, depth, at)
    local d = pick.dip
    local plan, most = d.plan, FM.FLIP.DEPTH_MAX
    -- (a pick frozen before FRV-852 knows no usual price: its list price is 95% of it)
    local usual = d.usual or pick.listAt / FM.FLIP.TARGET
    local cell, hours, depthHours = FM.FlipWait(d.commodity, depth, d.buyers, d.slid, usual)
    pick.dip = { depth = depth, hours = depthHours, p8 = cell.p8, p24 = cell.p24, at = at, buyers = d.buyers,
        commodity = d.commodity, slid = d.slid, usual = usual, plan = plan }
    local over = depthHours > most
    local share = 1
    if over then
        share = 0
    elseif cell.p48 ~= plan.p and plan.all > 0 and plan.p > 0 then
        share = math_max(0, math_min(1, (plan.worst + cell.p48 / plan.p * (plan.all - plan.worst)) / plan.all))
    end
    pick.chance, pick.waitHours = cell.p48, hours
    pick.conf, pick.expected = plan.conf * share, plan.expected * share
    pick.score = plan.score * share * ((LISTING_HOURS + plan.hours) / (LISTING_HOURS + hours))
    if plan.listing then
        pick.conf = over and 0 or cell.p48 * plan.listing
        pick.brings = pick.expected * LISTING_HOURS / (LISTING_HOURS + hours)
        pick.score = pick.brings * pick.conf
    end
    local about = math_floor(depthHours + 0.5)
    if over then about = math_max(about, most + 1) end -- (24h 10m of buyers is over 24, not "24h")
    if type(pick.steps) == "table" and pick.steps[2] then
        pick.steps[2] = over and string_format("wait until the price is %s (%sno longer a Dip: %dh of buyers under it|r)",
                M(pick.listAt), ORANGE, about)
            or string_format("wait until the price is %s (estimated %dh, %d%% within a day; %s of others under it)",
                M(pick.listAt), hours, Pct(cell.p24), Count(depth))
    end
    local reasons, note = {}, nil
    for _, line in ipairs(pick.reasons or EMPTY) do
        if line.dip == "list" then
            line = { "l", line[2], M(pick.listAt) .. GREY .. string_format("  once the price is back, estimated %dh|r", hours),
                dip = "list" }
        elseif line.dip == "sells" then
            -- the chances come from the backtest on the author's realm: an estimate for yours (FRV-428); none was
            -- measured behind more than 24h of buyers
            line = { "l", line[2], string_format("%swithin 8h %s %d%%, a day %d%%, 2 days %d%%", line[2] == "Sells" and "back " or "",
                over and "at most" or "about", Pct(cell.p8), Pct(cell.p24), Pct(cell.p48)) .. GREY .. " (measured on the author's realm)|r"
                .. string_format("; %s of others under it (about %dh of buyers)", Count(depth), about), dip = "sells" }
        elseif line.dip == "conf" then
            line = { "n", over and "0%: no longer a Dip" or WaitConfidence(pick.conf, cell.p48, line.of), line[3], dip = "conf", of = line.of }
        elseif line.dip == "size" then
            line = { "n", string_format("%s. Under your price stay %s of others: about %dh of buyers", DipSize(line, d), Count(depth),
                about), line[3], dip = "size", n = line.n, batch = line.batch, batches = line.batches, single = line.single }
        end
        if line.dip ~= "note" then reasons[#reasons + 1] = line end
    end
    pick.reasons = reasons
    if over then
        note = string_format("No longer a Dip: %dh of buyers under the target (%s units of others%s). A Dip waits behind %dh at most: behind more, it lost.",
            about, Count(depth), at and ", the AH search at " .. Clock(at) or "", most)
    elseif share < 1 and depth > plan.depth then -- (fewer: a pick frozen before FRV-852, by the cells since)
        note = string_format("The AH search at %s shows %s of others under your price, %s when it was planned: the price comes back later.",
            Clock(at or FM.Now()), Count(depth), Count(plan.depth))
    end
    if note then
        local place = #reasons
        for i, line in ipairs(reasons) do
            if line.live then place = i end
        end
        table.insert(reasons, place + 1, { "n", note, ORANGE, dip = "note" })
    end
end

-- The units of others under a Dip pick's list price counted again on the AH search that confirms it (FRV-831): live,
-- have and need = FM.FlipLiveState's answer; the units it still buys of those are its own. A partial answer that ends
-- under the price (FRV-625) knows only a part: it can show more of them than known, never fewer. Returns whether the
-- pick changed. A Dip pick frozen by a build before FRV-831 has no pick.dip and keeps its numbers
function FM.FlipRecount(pick, live, have, need)
    local d = pick.flipKind == "dip" and pick.dip
    if type(d) ~= "table" or type(live) ~= "table" or type(live.ladder) ~= "table" then return false end
    local cheap = FM.FlipLiveUnits(live, pick.mainTop)
    local depth = 0
    for _, level in ipairs(live.ladder) do
        if level[1] < pick.listAt then depth = depth + level[2] end
    end
    depth = depth - math_min(cheap, math_max(0, (need or 0) - ((have or 0) - cheap)))
    if depth == d.depth then return false end
    local known = not live.partial or live.upTo >= pick.listAt or FM.FlipLive(pick.key, pick.seenAt or 0) ~= nil
    if not known and depth < d.depth then return false end
    FM.SetPickDepth(pick, depth, live.t)
    return true
end

-- A search of an item came (scan/Search.lua): a flip pick of it in the plan shown follows in place, no pass (a search is
-- no new AH data, FRV-455): confirmed or gone (grey; it leaves a second
-- later, or stays with what is left of it, FRV-625: FM.PickGone in trade/PickState.lua). A frozen pick (FRV-404) shows
-- confirmed or gone too. Every answer that confirms a Dip counts the units of others under its price again
-- (FM.FlipRecount, FRV-831), a frozen one's too, also in its saved copy: the answers are gone after a /reload. Last the
-- item's picks are judged upwards (FM.FlipsJudged, FRV-1124); later: the pass that is just done does that for all of them
function FM.FlipSearched(key, later)
    local trade = FM.trade
    if not (trade and trade.picks) then return end
    local changed = false
    for _, pick in ipairs(trade.picks) do
        if pick.kind == "flip" and pick.key == key then
            local state, live, have, need = FM.FlipLiveState(pick)
            -- the plan goes on without it on every answer that shows it gone, also one after a plan that could not
            if state == "gone" and FM.PickGone then FM.PickGone(key) end
            -- only a new answer changes anything (review round 1: a pick confirmed again plans nothing again)
            local before = pick.expected or 0
            local other = state and state ~= pick.liveState
            local counted = state == "confirmed" and FM.FlipRecount(pick, live, have, need)
            local saved = counted and pick.frozen and FM.FrozenPickEntry(key)
            if saved and saved.pick ~= pick then FM.FlipRecount(saved.pick, live, have, need) end
            -- the plan's expected follows (review round 1)
            if state == "confirmed" and not (pick.extra or pick.done) and type(trade.pickExpected) == "number" then
                trade.pickExpected = trade.pickExpected + pick.expected - before
            end
            if other or counted then
                changed = true
                pick.liveState = state
                pick.gone = state == "gone" and live.t or nil
                for i, line in ipairs(pick.reasons or EMPTY) do
                    if line.live then pick.reasons[i] = LiveNote(pick, state, live, have, need) end
                end
            end
        end
    end
    if changed and FM.RefreshTable then FM.RefreshTable() end
    if not later then FM.FlipsJudged(key) end
end

---------------------------------------------------------------- more units than a flip pick buys (FRV-1124)
-- An AH search judges a flip pick upwards too: units of others under the price its rule lists at (Wall: a pick lists at the
-- price rule's, FRV-1022) that it does not buy are left to others. While there are more of them than it still buys, the flip rule runs again on the listings found, for one
-- listing's worth at most (a Buy-out two) with what you bought of it, and with your gold less what your other frozen and
-- accepted picks still buy; over the budget is fine, the next plan evens it out.
--   * the rule buys more than the pick has left: the pick is made again with that number, its "up to" and its list price
--     (pick.grown: the units it got since its plan), also an accepted one and one completed: 1/1 becomes 1/3
--   * a number you typed and a plan you froze from the menu (pick.menuFrozen: acted on since) stay, their buy step names the
--     units (pick.more)
--   * no flip any more, with your gold or for the market: the pick says so and buys nothing (pick.noFlip), never a part of
--     them; it is a pick again once a search shows another picture
-- Only the units beyond its own start it, so nothing moves while the AH does not. A Dip buys its listing's worth (one batch,
-- a commodity's clean one two, FRV-853) already

-- The gold there is for a flip pick of an item
local function GoldFor(key)
    local gold = FM.PicksGold(FM.TableFilters("picks").allGold)
    local funds = FM.PicksBudget(gold)
    if funds.over then gold = math_max(gold, funds.budget) end -- ("Allow a budget over your gold")
    local hidden, list = FM.HiddenPicks and FM.HiddenPicks() or EMPTY, {}
    for _, e in ipairs(FM.FrozenPickList()) do
        local p = not hidden[e.key] and FM.FrozenPassPick(e, nil)
        if p and not p.done then list[#list + 1] = p end
    end
    FM.FrozenNeeds(list) -- with its own: they share the purchases
    for _, p in ipairs(list) do
        if p.key ~= key then gold = gold - (p.frozenNeed or 0) end
    end
    return math_max(0, gold)
end

-- What the other picks of the plan shown still buy of an item: the cheapest of its listings are theirs
local function OthersBuy(key)
    local n = 0
    for _, p in ipairs(FM.trade.picks) do
        if p.key ~= key and not (p.extra or p.hiddenNow) then
            for _, b in ipairs(FM.PickBuysLeft(p, true)) do
                if b.key == key then n = n + b.ah end
            end
        end
    end
    return n
end

-- The units a flip pick still buys and those its plan buys in all
local function OwnBuys(pick)
    local left, planned = 0, 0
    for _, b in ipairs(FM.PickBuysLeft(pick, true)) do
        if b.key == pick.key then left = left + b.ah end
    end
    for _, b in ipairs(type(pick.buys) == "table" and pick.buys or EMPTY) do
        if b.key == pick.key then planned = planned + (b.ah or 0) end
    end
    return left, planned
end

-- The price a flip pick's rule clears the market to: every unit of others under it is part of the buy (a pick frozen before FRV-1022 listed
-- at it)
local function Wall(pick)
    return pick.wall or pick.listAt
end

-- What the newest AH search of a flip pick's item says of the units under that price: { live, left (it still buys), more
-- (units of others beyond those), same (all of them at its "up to" price), and with more of them one of: fixed (its number
-- stays), units (what the rule buys now, more than it has left), none (no flip any more: { all, pays }, pays nil: the
-- market is none) }. nil when nothing can be said: no such search, a purchase on its way or since it, or a partial
-- answer that ends under it. strict: also a purchase in the search's own second (which of the two came
-- first is not known; right after an answer it holds that purchase already)
local function MoreOf(pick, strict)
    local r, TC, key, wall = FM.R(), FM.TradeCalc, pick.key, Wall(pick)
    if not (pick.flipKind == "under" or pick.flipKind == "buyout") or pick.hiddenNow or type(wall) ~= "number"
        or not (r.last and type(r.last.t) == "number") or FM.FlipLiveState(pick) ~= "confirmed" then return nil end
    local since = math_max(pick.seenAt or 0, r.last.t)
    local p = type(r.last.fp) == "table" and TC.FpView(r.last).Get(key) or nil
    local ladder, live = FM.FlipLadder(key, since, p and p.ladder or EMPTY)
    if not live or live.partial and live.upTo < wall or FM.FlipBrowseGone(key, since, pick.mainTop)
        or FM.SnipeInFlight and FM.SnipeInFlight(key) > 0 or TakenOff(key, live.t + (strict and 0 or 1)) > 0 then return nil end
    ladder = LadderAfter(ladder, OthersBuy(key))
    local under, cheap = 0, 0
    for _, level in ipairs(ladder) do
        if level[1] >= wall then break end
        under = under + level[2]
        if level[1] <= pick.mainTop then cheap = cheap + level[2] end
    end
    local left = OwnBuys(pick)
    local e = { live = live, left = left, more = math_max(0, under - left), same = cheap == under }
    if e.more < 1 then return e end
    e.fixed = pick.amountSet or FM.SetPickEntry(key) ~= nil or pick.frozen and (pick.menuFrozen or not pick.accepted)
    if e.fixed then return e end
    -- the signals of the item, as its row on the Flip tab has them
    local st = p and TC.FlipSignalsOf(key, r.last.t, p)
    for _, row in ipairs(not st and type(FM.trade.flips) == "table" and FM.trade.flips or EMPTY) do
        if row.key == key then st = row.st end
    end
    st = st or pick.row and pick.row.st
    if not st then return nil end
    st = setmetatable({ floor = FM.MinListPrice and FM.MinListPrice(key, p) or 1, list = FM.FlipLister(key, FM.Now(), st) }, { __index = st })
    local whole, sold = FM.FlipOf(key, ladder, st)
    if sold or not whole and live.partial then return nil end -- (what a partial answer does not show can be the wall)
    if whole and whole.kind == "dip" then return e end
    if whole then
        local gold = GoldFor(key)
        local limit = (whole.kind == "buyout" and FM.FLIP.BUYOUT or 1) * whole.batch - (FM.PickGoal(pick) or 0)
        local f = limit >= 1 and FM.FlipOf(key, ladder, st, { maxUnits = limit, maxCost = gold })
        if f and f.kind ~= "dip" and f.units > left then e.units = f.units end
        -- (one that only its limit of units stops goes on as it is)
        if f or FM.FlipOf(key, ladder, st, { maxCost = gold }) then return e end
        local pays, cost = 0, 0
        for _, level in ipairs(ladder) do
            if level[1] >= wall then break end
            local n = math_min(level[2], math_floor((gold - cost) / level[1]))
            pays, cost = pays + n, cost + n * level[1]
            if n < level[2] then break end
        end
        e.none = { all = under, pays = pays }
    else
        e.none = { all = under }
    end
    if left < 1 then e.none = nil end -- (completed: it buys nothing anyway)
    return e
end

-- A flip pick of the plan's own number made again with n units (FM.ReplanPicks), its count from now on: one of
-- FM.PlanPin's, no number of yours
local function PinOf(pick, n)
    local now = FM.Now()
    local pin = FM.PlanPin(pick, pick.rank or 1, now)
    pin.n, pin.at, pin.grow = n, now, n - pick.amount
    return pin
end

-- The pick takes the units the rule buys now. Returns whether it has them
local function Raise(pick, e)
    local key, was, frozen, grown = pick.key, pick.amount, pick.frozen, pick.grown or 0
    local done = FM.PickGoal(pick) or 0
    if frozen then
        if not FM.SetFrozenAmount(key, nil, done + e.units) then return false end
    else
        -- (one you unfroze keeps what was bought for it until the next plan)
        if done > 0 then return false end
        if not FM.ReplanPicks(key, nil, pick.extra, nil, PinOf(pick, was + e.units - e.left)) then return false end
    end
    for _, p in ipairs(FM.trade.picks) do
        if p.key == key then
            if frozen then
                p.grown = grown + p.amount - was
                FM.FrozenPickEntry(key).pick.grown = p.grown -- (kept over a new plan and a /reload)
            end
            if FM.SnipeGrow then FM.SnipeGrow(key, p.amount - was, (OwnBuys(p))) end
        end
    end
    return true
end

-- A flip pick of the plan shown buys another number in place (none any more, or cut: trade/PickState.lua CutFlip): the
-- plan's totals, the sniper and the table follow
function FM.FlipFollowed(key)
    FM.PlanTotals(FM.trade)
    if FM.SnipeFollowShown then FM.SnipeFollowShown(key) end
    if FM.RefreshTable then FM.RefreshTable() end
end

-- One flip pick of the plan shown judged on the newest search of its item. Returns whether the table changed
local function JudgeMore(pick, strict)
    local e = MoreOf(pick, strict)
    if not e then return false end
    local key = pick.key
    if e.units then
        if TakenOff(key, FM.Now()) > 0 then -- a purchase of this very second: a second later (its count starts anew)
            if FM.PickGone then FM.PickGone(key) end
            return false
        end
        if Raise(pick, e) then return true end
    end
    local more = (e.fixed or e.units) and e.more > 0 and { n = e.more, same = e.same } or nil
    local none = e.none
    if none then
        local left, planned = OwnBuys(pick)
        local units = math_max(1, tonumber(pick.listUnits) or 1)
        -- the share of its Invest and its Expected that still counts: of the units you have
        none.t, none.more = e.live.t, e.more
        none.invest = planned > 0 and (planned - left) / planned or 0
        none.expected = math_max(0, units - left) / units
    end
    local function Same(a, b, fields)
        if not (a and b) then return a == b end
        for _, field in ipairs(fields) do
            if a[field] ~= b[field] then return false end
        end
        return true
    end
    local moved = not Same(pick.noFlip, none, { "all", "pays", "more", "invest", "expected" })
    local changed = moved or not Same(pick.more, more, { "n", "same" })
    pick.more, pick.noFlip = more, none
    for i, line in ipairs((moved or none) and pick.reasons or EMPTY) do
        if line.live then
            pick.reasons[i] = none and { "n", FM.FlipNoneText(pick), ORANGE, live = true } or LiveNote(pick, "confirmed", e.live)
        end
    end
    if moved then FM.FlipFollowed(key) end
    return changed
end

-- The flip picks of the plan shown judged upwards: those of an item after its search (FM.FlipSearched), or all of them once
-- a plan is made or read again (trade/calc/Pass.lua, Light.lua). Not while a pass runs: its end asks again
function FM.FlipsJudged(key)
    if FM.CutSoon then FM.CutSoon() end -- the craft picks' amounts follow too (FRV-1211, trade/PickCut.lua)
    local trade = FM.trade
    if not (type(trade) == "table" and type(trade.picks) == "table") or FM.TradeBusy and FM.TradeBusy() then return end
    local list, changed = {}, false
    for _, pick in ipairs(trade.picks) do
        if pick.kind == "flip" and (not key or pick.key == key) then list[#list + 1] = pick end
    end
    for _, pick in ipairs(list) do -- (a raise puts another pick in its place)
        local ok, res = pcall(JudgeMore, pick, not key)
        if ok then
            changed = res or changed
        elseif geterrorhandler then
            geterrorhandler()(res)
        end
    end
    if changed and FM.RefreshTable then FM.RefreshTable() end
end

-- The steps line of a flip pick that is none any more: "No flip now: your gold pays for 1 of the 3 listed under its price of
-- 4g 40s (AH search at 21:46)."
function FM.FlipNoneText(pick)
    local none = pick.noFlip
    return string_format("No flip now: %s listed under its price of %s (AH search at %s).",
        none.pays and string_format("your gold pays for %s of the %s", Count(none.pays), Count(none.all)) or Count(none.more) .. " more",
        M(Wall(pick)), Clock(none.t))
end

-- A pick's Invest or Expected (field) as it counts now: of a flip that is none any more only the units you have
function FM.FlipCounts(pick, field)
    local n, none = tonumber(pick[field]), pick.noFlip
    return n and none and n * none[field] or n
end

-- A flip pick of the plan's own number with fewer units left at its price than it buys (trade/PickState.lua Settle), made
-- again: one that got units since its plan with those that are left, its share of the plan's gold would not pay for them;
-- else, or when they are no flip, by its own numbers. As FM.ReplanPicks returns
function FM.FlipLower(pick)
    if (pick.grown or 0) > 0 and not (pick.amountSet or FM.SetPickEntry(pick.key)) then
        local _, _, have, need = FM.FlipLiveState(pick)
        local n = pick.amount - math_max(0, (need or 0) - (have or 0))
        if n >= 1 and FM.ReplanPicks(pick.key, nil, pick.extra, nil, PinOf(pick, n)) then return true end
    end
    return FM.ReplanPicks(pick.key, nil, pick.extra, nil, nil, true)
end

-- Whether a flip's price falls today (FRV-239): judged on what stays after the flip's buy, never on the cheap listings
-- it buys, which are the minimum of every scan while they are listed (until 1.70 the median of today's scans' minimums
-- refused every dip that lasted a few scans). left = the listings of others left for it, top = the dearest unit the
-- flip buys (the Flip tab's rule on them). Falling when the cheapest listing that stays above top is under 80% of the
-- usual price, or when today's scans whose minimum was above top (a scan that shows the market under the dip: the
-- records keep only their minimum, not the ladder) had a median minimum under it. todayMins = each of today's scans'
-- minimum (Demand). Returns the reason ("price falling today: what stays after its buy starts at 7g 50s, 69% of the
-- usual price"), or nil. A field, not a local: the one file's main chunk was at Lua's 200 locals until FRV-1069
function FM.FlipFalling(left, top, usual, todayMins)
    local falling = 0.8 * usual
    local price, what
    for _, level in ipairs(left) do
        if level[1] > top then
            if level[1] < falling then price, what = level[1], "what stays after its buy starts at" end
            break
        end
    end
    if not price then
        local above = {}
        for _, minPrice in ipairs(todayMins or EMPTY) do
            if minPrice > top then above[#above + 1] = minPrice end
        end
        local today = Median(above)
        if today and today < falling then price, what = today, "today's scans above its buy were at" end
    end
    if not price then return nil end
    return string_format("price falling today: %s %s, %d%% of the usual price", what, M(price), Pct(price / usual))
end

-- A flip pick: the flip rule of the Flip tab (FM.FlipRule in trade/calc/FlipRule.lua, FRV-135, FRV-279) on the listings left for
-- it, within this pick's gold (and your number). The rule sizes the buy (FRV-280): Underpriced buys whole price levels
-- under the listings that stay; a Buy-out every unit under the price it clears the market to; both list now; a Dip buys one
-- listing's worth of the cheapest units with the margin (a commodity's clean Dip two batches of them, FRV-853) and waits for
-- the price to come back at 95% of usual, its gold tied up longer (its score counts 8 / (8 + the hours), as a Stock, wait).
-- A pick whose gold does not pay for the rule's buy is none (the units it cannot buy would stay under that price). Picks'
-- batch and room no longer cut or refuse it: they give how many of the units you hold it lists (without sales
-- of yours the rule's one listing, not a first batch's 10: FRV-956). One that lists now lists as every pick (FRV-1022):
-- the price rule's price and Confidence among the listings that stay after its buy, Expected from both. A Dip's Expected is
-- the rule's (FM.FlipOutcome), its Confidence the chance that the price comes back x the one of its listing at the target;
-- the worst case is the rule's; the Profit minimum is checked on Expected per item. one: a Dip's one batch only, and why (SINGLE);
-- P.dipTwo: why the two batches it judged are no pick (EvaluateFlip)
local function JudgeFlip(c, one)
    local row = c.row
    -- The Size section of a flip pick's tooltip (FRV-280): the flip rule's own numbers, which size its buy; Picks' batch,
    -- first batch and room do not (they would cut a Buy-out short or refuse a flip the rule's gates passed). f = the rule's
    -- row, st its signals, n the units bought, b Picks' batch (what you list), want your number (FRV-188), one pick.dipOne
    -- (local to EvaluateFlip: the main chunk was at Lua's 200 locals until FRV-1069)
    local function SizeLines(list, row, f, st, n, b, want, one)
        list[#list + 1] = { "h", "Room on the AH", "room" } -- "Size" until 1.150 (FRV-547: as every pick's)
        local b8 = (st.buyers or 0) * LISTING_HOURS / 24
        list[#list + 1] = { "n", string_format("One listing sells about %s (%s of the %s buyers of 8h)", Count(f.batch),
            st.commodity and "6%" or "half", Count(b8)), WHITE }
        if want then
            list[#list + 1] = { "n", string_format("The number you set decides the buy: %s", Count(n)), WHITE }
        elseif f.kind == "buyout" then
            list[#list + 1] = { "n", string_format("The buy is every unit under %s: %s (two listings' worth at most: %s)",
                M(f.clear), Count(n), Count(FM.FLIP.BUYOUT * f.batch)), WHITE }
        elseif f.kind == "dip" then
            -- (FM.SetPickDepth writes it; a pick of the plan read again with its own number stays the one batch it was)
            local single = one and n <= one.batch and one.why or nil
            list[#list + 1] = { "n", "", WHITE, dip = "size", n = n, batch = f.batch, batches = single and 1 or f.batches, single = single }
        else
            list[#list + 1] = { "n", string_format("The buy is every cheap unit under the listing that stays: %s", Count(n)), WHITE }
        end
        list[#list + 1] = { "n", ListingNote(row.key, b.listed) }
    end

    -- Why a flip's expected profit per item is under your minimum (FRV-280): "expected 8s 95c per item (7.7%) is under your
    -- minimum profit per item, 15% = 17s 53c"
    -- (the amount, FRV-635: "it is expected to earn 45c on its 10 units, under 1g per pick")
    local function ExpectedUnderProfit(perItem, unitCost, units, total)
        if PP.P.profit.amount then return UnderProfit(perItem, unitCost, units, total, "is expected to earn") end
        local pct = unitCost > 0 and string_format("%.1f", perItem / unitCost * 100):gsub("%.0$", "") or "0"
        return string_format("expected %s per item (%s%%) is %s", M(math_floor(perItem + 0.5)), pct, UnderProfit(perItem, unitCost))
    end
    -- FRV-248: units bought for a Dip pick of an item no longer on the Flip tab wait at the Dip's target (z) as a Stock,
    -- wait, with the rule's chance, until the price is back there or 48 hours after the plan that had the Dip pick; a
    -- commodity's shallow Dip (s) by its own pair (FRV-375)
    local e = c.dipHeld
    if e then
        local ladder = Ladder(row.key)
        local cheapest = ladder[1] and ladder[1][1] or nil
        if cheapest and cheapest >= e.z then return nil, "the price is back at the Dip's target: list them" end
        local d = Demand(row.key)
        local room, noRoom = Room(row, 1)
        if not room then return nil, noRoom end
        local price = cheapest or row.sell
        local b, noBatch = Batch(row, d, e.z * (1 - AH_CUT) - price, Deposit8(row.key, e.z), room, nil, nil, nil, true)
        if not b then return nil, noBatch end
        local heldAll = HeldOf(row.key)
        -- a commodity's Dip may have bought two batches (FRV-853): both wait, the units over the first count as the second
        local one = math_max(1, b.batch)
        local most = one
        if d.commodity then
            local batch = math_max(1, math_floor(FM.FLIP.BATCH.commodity * (b.b8 or 0)))
            one, most = math_max(one, batch), math_max(one, FM.FLIP.DIP_BATCHES * batch)
        end
        local held = math_min(heldAll, most)
        local untilT = e.t + 48 * 3600
        local left = math_max(1, (untilT - PP.P.now) / 3600)
        local w = { pays = true, dip = true, U = row.usual, p = price, T = e.z, P48 = tonumber(e.p) or 0.5,
            hours = math_min(left, math_max(1, (tonumber(e.h) or left) - (PP.P.now - e.t) / 3600)), freshUntil = untilT,
            shallow = e.s == true or nil, batch = one, batches = FM.FLIP.DIP_BATCHES }
        local pick, why = StockPick(c, row, held, heldAll, d, room, b, price, w)
        if pick then
            table.insert(pick.reasons, 2, { "n", string_format("Bought for a Dip pick of the plan at %s: the market is no Dip "
                .. "any more, so the units wait at its target until %s (%dh left), then they are ordinary stock.",
                WhenText(e.t), WhenText(untilT), math_floor(left)), GREY })
        end
        return pick, why
    end
    -- an amount you set for this pick in the table (FRV-154, FRV-188: P.want, what it still buys of your number): it
    -- buys up to that many, whatever the market's mood, its share of the gold and your minimum profit say; the flip
    -- rule's prices still hold (whole price levels listed under what stays; a dip's margin; a commodity's shallow dip
    -- its units up to 84% of usual, FLIP.SHALLOW_BUY, while your number passes its 10g gate: FRV-340, FRV-376)
    local want = PP.P.want[row.key]
    if Yours(row.key) > 0 and not want then return nil, "you list it yourself" end
    local d = Demand(row.key)
    -- the listings of a search newer than the snapshot when there is one (FRV-214), else the snapshot's: the Flip tab's
    -- own judgement (FM.FlipLadder, trade/calc/Reading.lua, FRV-390)
    local ladder, live = FM.FlipLadder(row.key, PP.P.view.t, Ladder(row.key))
    -- as of the plan's moment, as your stock is (OwnedOf): what you bought since is back in it and comes off the pick's
    -- purchase instead (buysAt, FM.PickBuysLeft, FRV-608). Your number counts from when you set it (ShowSet): what you
    -- bought before that is gone from the listings it can buy
    local from = math_max(PP.P.asOf or PP.P.now, c.set and c.set.from == "flip" and c.set.at or 0)
    ladder = FM.LadderAsOf(ladder, row.key, from, live and live.t or PP.P.view.t)
    -- the listings left for this pick: without the units earlier picks of the plan buy
    local left = LadderAfter(ladder, PP.P.used[row.key] or 0)
    -- the item's signals, on a copy (the row's are kept for the next pass), and how its units are listed (FRV-1025): as below
    PP.P.markets = PP.P.markets or {}
    local st = setmetatable({ floor = FM.MinListPrice and FM.MinListPrice(row.key, PP.P.view.Get(row.key)) or 1,
        under = row.under or false, list = FM.FlipLister(row.key, PP.P.now, row.st or EMPTY, { listed = Yours(row.key), markets = PP.P.markets }) }, { __index = row.st })
    -- your max price of a flip you added (FRV-381): only the listings at or under it are bought, as under a vendor's
    -- price (the rule's st.under); its buy step says "up to" it
    local capTop = PP.P.caps and PP.P.caps[row.key]
    if capTop and (not st.under or capTop + 1 < st.under) then st.under = capTop + 1 end
    -- (what you hold fills a commodity's two batches first, FRV-853; your number is bought whatever you hold)
    local heldAll = HeldOf(row.key)
    local anyLim = want and { any = true } or { held = heldAll, one = one }
    -- the Flip tab's rule on them, without this pick's gold: the flip of the item now
    local whole, noWhole, _, unfair = FM.FlipRule(left, st, anyLim)
    local kind = whole and whole.kind or row.kind
    local dip = kind == "dip"
    -- Exclude dip flips (FRV-259): no Dip buy, also of an item whose listings left for it now make a Dip; your number
    -- keeps it. A Buy-out lists now: the option does not touch it (FRV-279). Units of a Dip you hold buy nothing: they
    -- stay a Stock, wait at the Dip's target (review round 1 of PR 105)
    local dipOff = dip and PP.P.filters.noDip and not want
    if dipOff and heldAll <= 0 then return nil, "dip flips are off (Exclude dip flips)" end
    -- an Underpriced flip needs the usual price to hold today: no falling price (judged on what stays after the flip's
    -- buy, FRV-239), no flood of new listings. A Buy-out and a Dip are the falling price: they passed the Dip's gates
    if kind == "under" and not want then
        local falling = FM.FlipFalling(left, whole and whole.top or row.top or 0, row.usual, d.todayMins)
        if falling then return nil, falling end
        if d.avgQty and row.qty > 2 * d.avgQty then return nil, "twice as many listed as usual" end
    end
    -- the room on the AH is no limit of a flip (FRV-280): its circulation still has to be known
    local room, noRoom = Room(row, 0, want)
    if not room then return nil, noRoom end
    local cheapest = ladder[1] and ladder[1][1] or row.top
    local cap = math_min(PP.P.perPick, PP.P.budgetLeft)
    -- a Dip's one listing (the rule's one or two batches, its last level bought in part anyway): what you hold of the item
    -- fills it first and the Dip buys only the rest, so a Dip you hold already waits as a Stock, wait (review round 1 of
    -- PR 102). A commodity's two batches wait together also where the market allows only one by now: bought while the Dip
    -- was clean, before a slide or more listings (FRV-853)
    -- Underpriced and a Buy-out buy whole price levels: what you hold goes with them and cuts nothing (FRV-280)
    local batches = st.commodity and FM.FLIP.DIP_BATCHES or 1
    local heldDip = dip and not want and whole and math_min(heldAll, batches * whole.batch) or nil
    local dipLeft = heldDip and whole.batches * whole.batch - heldDip or nil
    -- the rule within this pick's gold (or your number): its own size, whole price levels, never a buy that leaves units
    -- of others under its own price (FRV-280); the third value is the market's flip the gold did not pay for
    local f, fWhy, market, fUnfair
    if not dipOff and not (dipLeft and dipLeft < 1) then
        f, fWhy, market, fUnfair = FM.FlipRule(left, st, { maxUnits = want or dipLeft,
            maxCost = not want and cap or nil, any = want and true or nil, held = not want and heldAll or nil, one = one })
    end
    -- the plan's own number is none of yours, it makes no Dip past Exclude dip flips (FRV-1347): a held plan's (pin) keeps only the Dip
    -- it was, a frozen pick's own total (own: Reset total amount) none, as the same on a pick that is not frozen
    local set = c.set or EMPTY
    if f and f.kind == "dip" and PP.P.filters.noDip
        and (set.own or set.pin and not set.mark and (set.was or EMPTY).flipKind ~= "dip") then
        return nil, "dip flips are off (Exclude dip flips)"
    end
    -- the price the rule clears the market to: every unit of others under it is bought (a Dip's: its target)
    local sell = f and f.clear or (whole and whole.clear) or row.clear or row.sell
    -- Picks' batch (FRV-103): not the size of a flip, but the units of it you hold that go with the
    -- buy, one at least (a commodity's first batch can be under one unit: review round 1 of PR 112); "too few scans with
    -- sales of it yet" says its buyers are not known
    local b, noBatch = Batch(row, d, sell * (1 - AH_CUT) - cheapest, Deposit8(row.key, sell), room, want, nil, nil, true)
    if not b then return nil, noBatch end
    local held = heldDip or math_min(heldAll, math_max(1, b.batch))
    local trial = NewTrial()
    local n, cost = 0, 0
    -- a search newer than the snapshot holds no flip any more, whatever this pick could buy: gone (FRV-214; a flip
    -- that is only too big for its gold keeps the reasons below); so does a browse search since whose cheapest listing
    -- is above the market's flip (FRV-391). The reason is the Flip tab's (FM.FlipGoneWhy: units you bought yourself
    -- since the snapshot are no "gone")
    if held <= 0 and not whole and unfair then return nil, noWhole end -- (its listing makes it none, FRV-1025)
    local browse = held <= 0 and whole and FM.FlipBrowseGone(row.key, PP.P.view.t, whole.top) or nil
    if held <= 0 and ((live and not f and not whole) or browse) then
        return nil, FM.FlipGoneWhy(row.key, PP.P.view.t, browse or live, whole and whole.top)
    end
    if f then
        n, cost = f.units, f.cost
        TrialPut(trial, "used", row.key, n)
        TrialPut(trial, "top", row.key, capTop or f.top)
    elseif not dipOff then
        -- no buy within the gold that earns the margin (an Underpriced one or a Buy-out listed under every listing that
        -- stays): what it could buy of the market's flip, for the reason
        local ref = market or whole or row
        for _, level in ipairs(left) do
            if level[1] > (ref.top or 0) then break end
            local take = want and math_min(level[2], want - n) or math_min(level[2], math_floor((cap - cost) / level[1]))
            if take <= 0 then break end
            n = n + take
            cost = cost + take * level[1]
            TrialAdd(trial, "used", row.key, take)
            TrialPut(trial, "top", row.key, level[1])
        end
    end
    PP.P.tried = trial -- what the flip would buy, for the reason of a later drop (FRV-133)
    if n < 1 or not f then
        if held > 0 then
            -- what you hold at the cheapest price on the AH now, which a flip would pay for one more. Nothing is
            -- bought, so every listing of others stays: your units list under the cheapest of them, not at the
            -- flip's price above it (FRV-172)
            local under = row
            if left[1] and left[1][1] <= row.sell then
                under = setmetatable({ sell = math_max(st.floor, left[1][1] - 1) }, { __index = row })
            end
            -- units of a Dip you hold (its batch, bought for it): they wait for the price as the rule says, its target,
            -- chance and hours (review round 1 of PR 102: Picks' own wait wants a record at 95% of usual within the
            -- day, which a dip the rule takes may not have, and listed them at once at the dip price)
            local rule = whole or row
            local w = HeldWait(under, d)
            if dip and rule.kind == "dip" then
                -- nothing is bought: every unit of others under the target is listed before yours, also those the rule's
                -- row would buy, so the chance and the hours are of that depth (over 24 hours of buyers too: they wait on)
                local U = rule.U or row.usual
                local cell, hours = FM.FlipWait(st.commodity, rule.depth + rule.units, st.buyers, rule.slid, U)
                -- shallow: a commodity's shallow Dip counts its listing by its own pair (FRV-375)
                w = { pays = true, dip = true, U = U, p = rule.rp or cheapest, T = rule.clear or rule.sell,
                    P48 = cell.p48, hours = hours, freshUntil = PP.P.now + 48 * 3600, shallow = rule.shallow,
                    batch = heldDip and whole.batch or nil, batches = batches }
            elseif rule.kind == "buyout" then
                -- a Buy-out this pick's gold cannot pay for (FRV-279, review rounds 4 and 5 of PR 112): the market
                -- passed the Dip's gates, so what you hold waits at the Dip's target as a Dip would, behind every unit of
                -- others under it (the cheap ones and thin listings the Buy-out lists under), its cell by that depth;
                -- over 24 hours of buyers no Dip waits (the rule's DEPTH_MAX), nor where an item's price swings too much
                -- for a Dip, which its Buy-out may (FRV-1286): Picks' own wait stays
                local F = FM.FLIP
                local U = rule.U or row.usual
                local T = math_floor(F.TARGET * U)
                local depth = 0
                for _, level in ipairs(left) do
                    if level[1] >= T then break end
                    depth = depth + level[2]
                end
                local cell, hours, depthHours = FM.FlipWait(st.commodity, depth, st.buyers, FM.FlipSlid(st, U), U)
                if depthHours <= F.DEPTH_MAX and (want or not FM.FlipSwings(st)) then
                    w = { pays = true, dip = true, U = U, p = rule.rp or cheapest, T = T, P48 = cell.p48, hours = hours,
                        freshUntil = PP.P.now + 48 * 3600 }
                end
            end
            return StockPick(c, under, held, heldAll, d, room, b, cheapest, w)
        end
        if fUnfair then return nil, fWhy end
        if n < 1 then return nil, NoGold() end
        if dip then return nil, "a dip pick of this gold earns no margin (" .. tostring(fWhy) .. ")" end
        -- the units of others under the list price that this pick cannot buy
        local sell = market and market.clear or sell
        local stay = -n
        for _, level in ipairs(left) do
            if level[1] >= sell then break end
            stay = stay + level[2]
        end
        if stay < 1 then return nil, "no profit left under the cheapest listing that stays" end
        return nil, string_format("%s cheaper listing%s would stay under %s: this pick can buy %s of the %s", Count(stay),
            stay == 1 and "" or "s", M(sell), Count(n), Count(stay + n))
    end
    dip = f.kind == "dip"
    if dip and not want and f.batches > 1 then PP.P.dipTwo = "pick" end
    local buyout = f.kind == "buyout"
    -- a buy not confirmed by a search newer than the snapshot, or by one more than 5 minutes old, says so (FRV-214)
    local confirmed = Fresh(live)
    if confirmed and live.partial then -- a partial answer that shows its units (FRV-625)
        local shown, known = FM.FlipLiveUnits(live, f.top)
        confirmed = known or shown >= n
    end
    local items = n + held
    local unitCost = cost / n
    -- what you hold at what it cost you (FRV-134), else at what the flip pays per unit now: the outcome counts
    -- them at the flip's price, the difference is theirs
    local heldUnit, heldKnown = HeldUnit(row.key, held, unitCost)
    local heldPart = held * (unitCost - heldUnit)
    -- its listing (FRV-1022): a Dip's at its target, once the price is back; any other among the listings that stay after the
    -- buy (your number is one at any chance: at the flip rule's price where the price rule has none)
    local paid, after = unitCost - heldPart / items, not dip and LadderAfter(left, n) or nil
    local L = FM.PickLength(row, items, b.listed, paid, { hours = LISTING_HOURS, at = dip and sell or nil, later = dip, ladder = after })
    if L.why and want then L = FM.PickLength(row, items, b.listed, paid, { hours = LISTING_HOURS, at = sell, ladder = after }) end
    local dep = L.dep
    if dip then dep = st.deposit and st.deposit(items, sell) or nil end
    local expected, worst, back, hours = FM.FlipOutcome(dip and f or { kind = f.kind, sell = L.price, chance = L.q }, st.commodity,
        dep, items, cost + held * unitCost)
    -- (back: the chance that a Dip's price comes back)
    local q = L.q
    local conf = dip and back * q or q
    local none = not want and NoFairChance(L, conf)
    if none then return nil, none end
    local net = L.price * (1 - AH_CUT)
    local m = net - unitCost
    worst = worst + heldPart
    if not dip then heldPart = q * heldPart end
    expected = expected + heldPart
    if not want and (net <= (trial.top[row.key] or 0) or L.why or (expected <= 0 and expected - heldPart <= 0)) then
        return nil, "no profit left after the cut and deposits"
    end
    -- what you hold at what you paid makes it none (FRV-134): that is the reason
    if expected <= 0 and not want then return nil, NoExpected(q, expected, heldPart, held, heldKnown, heldUnit) end
    -- the Profit of the Picks row (FRV-126) holds for flips on what the pick expects to earn per item (FRV-280: at the list
    -- price a Dip that may not come back passed it), but not for your number (FRV-188: its status warns)
    local perItem = expected / items
    if not want and not Earns(perItem, unitCost, items, expected) then
        PP.P.dipTwo = PP.P.dipTwo and "minimum"
        return nil, ExpectedUnderProfit(perItem, unitCost, items, expected) .. FM.PickShareNote(market ~= nil)
    end
    local brings = expected * LISTING_HOURS / (LISTING_HOURS + hours)
    if brings < PP.P.minScore and not want then
        return nil, TooSmall(expected, L, conf, Count(items) .. (items == 1 and " unit" or " units"), hours > 0 and LessForWait(hours, brings))
    end
    -- unitProfit: the expected profit per item, what the status checks against your minimum (FM.PickStatus)
    -- wall: the price the flip rule clears the market to, every unit under it is bought (FM.FlipsJudged)
    local pick = { key = row.key, kind = "flip", flipKind = f.kind, score = brings * conf, brings = brings, conf = conf, listAt = L.price, invest = cost,
        unitProfit = perItem, unitCost = unitCost, profitUnits = items, profitAll = expected, profitNew = perItem * n,
        wall = not dip and sell or nil, listConf = dip and q or nil, listHours = L.hours ~= LISTING_HOURS and L.hours or nil,
        depositUnit = L.hours ~= LISTING_HOURS and L.dep or nil,
        cand = c, trial = trial, held = held, listUnits = items, batch = items, expected = expected,
        -- the sniper's dynamic price (FRV-558): every unit at the buy price x earns perItem + unitCost - x per item (what
        -- you hold counted at x too, the worst case)
        snipeDyn = { v = perItem + unitCost, other = 0, div = n },
        worst = worst, chance = dip and back or q, waitHours = hours > 0 and hours or nil, shallow = f.shallow, -- a commodity's shallow Dip (FRV-375)
        seenAt = PP.P.view.t, seenSource = PP.P.view.source, -- the snapshot it came from (FRV-214)
        buysAt = PP.P.asOf or PP.P.now, -- its purchases count from here (FM.PickBuysLeft, FRV-608), as a craft's planAt
        liveState = confirmed and "confirmed" or nil }
    if want and n < want then
        pick.amountNote = "no more available for flipping"
        pick.amountWhy = string_format("Only %s can be bought now: more would leave cheaper listings under the list price or "
            .. "earn no margin", Count(n))
    end
    pick.steps = { string_format("buy %s up to %s", Count(n), M(trial.top[row.key])) }
    -- a Dip lists once the price is back (Evaluate adds the list step); a Buy-out and Underpriced list now. What it says
    -- of its wait is written by FM.SetPickDepth below, again when an AH search counts its depth anew (FRV-831)
    if dip then
        pick.steps[2] = "wait"
        pick.dip = { buyers = st.buyers or 0, commodity = st.commodity and true or nil, slid = f.slid, usual = f.U,
            plan = { depth = f.depth, p = back, hours = hours, conf = conf, expected = expected, score = pick.score,
                all = expected, worst = worst, listing = q } }
    end
    pick.mainKey = row.key -- Shift-click and the row menu snipe its units at the plan's highest price
    pick.mainTop = trial.top[row.key]
    pick.buys = AHBuys(trial)
    pick.snipeDyn.spend = FM.PickAHSpend(pick.buys)
    local strategy = (dip and "  the price is under usual and comes back")
        or (buyout and f.thin and "  a thin market: its units at 40% of usual or under, listed now")
        or (buyout and "  the price is under usual: every cheap unit, listed now")
        or "  cheap listings under the price that stays"
    pick.reasons = {
        { "h", "One listing", "listing" },
        { "l", "Strategy", FM.FLIP.NAME[f.kind] .. GREY .. strategy .. "|r" },
        { "l", "Buy", string_format("%s up to %s", Count(n), M(trial.top[row.key])) },
    }
    if held > 0 then
        pick.reasons[#pick.reasons + 1] = { "l", "You hold", string_format("%s in %s, listed with them", Count(held),
            (StockWhere(held, row.key, true))) }
    end
    HeldLine(pick.reasons, held, heldKnown, heldUnit, m + unitCost - heldUnit)
    SellAtLeastNote(pick.reasons, row.key, held, heldUnit, heldKnown, L.price)
    -- grouped as every pick's (FRV-547): One listing, Market, Room on the AH, Confidence; Gold needed, Expected profit
    -- and Expected per item are the Invest and Expected columns
    for _, line in ipairs({
        -- listed now: the cheapest listing of others that stays after the buy, and the units up to the next real price
        -- level, or those it lists over; a Dip: once the price is back
        { "l", "List at", dip and "" or M(L.price) .. GREY .. "  " .. FM.FlipNextText(f, L.price) .. "|r", dip = dip and "list" or nil },
        dip and { "l", "Price back", "", dip = "sells" } or false,
        { "l", "Worst case", M(worst) .. GREY .. (dip and "  the price does not come back"
            or "  nothing sells in 8h: later at 85%") .. "|r" },
        { "l", "Profit per item", M(m) .. GREY .. "  at the list price|r" },
        { "h", "Market", "market" },
        { "l", "Usual price", M(row.usual) .. FM.UsualDaysText(row.usualDays) .. GREY .. "  the lower of 72h and 7 days|r" },
        { "l", "Today", d.todayMedian and M(d.todayMedian) or "?" },
        { "l", "Buyers", d.perDay and string_format("%s per day", Count(d.perDay)) or "?" },
    }) do pick.reasons[#pick.reasons + 1] = line or nil end
    -- why it is one batch of a clean Dip, { why (SINGLE), batch = its units } (FRV-1235): with a number the rule does not ask, so an
    -- entry of ctx.set has the one of the pick it was (FM.PlanPin; a number of yours too, for "Reset total amount")
    pick.dipOne = dip and (f.single and { why = f.single, batch = f.batch } or c.set and c.set.dipOne) or nil
    SizeLines(pick.reasons, row, f, st, n, b, not (c.set and (c.set.pin or c.set.own)) and want, pick.dipOne)
    -- its own section (FRV-546), so Market off does not hide the confidence and the notes on it
    ConfidenceLines(pick.reasons, L, conf, dip and { P48 = back } or nil)
    pick.reasons[#pick.reasons + 1] = LiveNote(pick, confirmed and "confirmed" or nil, live) -- what the AH search says of its buy (FRV-214)
    if dip then FM.SetPickDepth(pick, f.depth) end
    return pick
end

-- A flip pick (JudgeFlip). A Dip whose two batches are none, most often under your Profit minimum, is judged with one (FRV-1235):
-- its second batch alone never takes it out of Picks; what is none with one either keeps the reason of the two
local function EvaluateFlip(c)
    PP.P.dipTwo = nil
    local pick, why = JudgeFlip(c)
    if pick or not PP.P.dipTwo then return pick, why end
    local tried = PP.P.tried
    pick = JudgeFlip(c, PP.P.dipTwo)
    if pick then return pick end
    PP.P.tried = tried
    return nil, why
end

-- FRV-248: the plan's Dip picks are remembered (R.dipWaits[key .. "@" .. character] = { k = key, c = character,
-- one entry per item and character (review round 2 of PR 109), t = the plan's time, z = its
-- target, p = the rule's chance, h = its hours, s = a commodity's shallow Dip (1.110, FRV-375: its own pair of
-- FLIP.BACK; an entry without it counts by the commodity's), b = bought since: set at a buyout of an item,
-- scan/Search.lua, whose count lasts only the session; a commodity's purchases are in R.buys }), so units bought
-- for one still wait at its target once the item is no Flip row. A Dip pick again keeps the entry's time while
-- units were bought since it; entries 48 hours old go. plan: the picks of the plan being made (FM.PlanPass)
function FM.RememberDips(plan)
    local r, me = FM.R(), FM.PlayerName()
    local dips = type(r.dipWaits) == "table" and r.dipWaits or {}
    FM.MendDipWaits(dips)
    for id, e in pairs(dips) do
        -- 48 hours old, or one that could not be mended: gone
        if type(e) ~= "table" or type(e.t) ~= "number" or type(e.k) ~= "string" or PP.P.now - e.t >= 48 * 3600 then
            dips[id] = nil
        end
    end
    for _, p in ipairs(plan) do
        if p.kind == "flip" and p.flipKind == "dip" and type(p.listAt) == "number" then
            local id = p.key .. "@" .. me
            local e = dips[id]
            if not (e and (e.b or BoughtSince(p.key, e.t) > 0)) then e = { k = p.key, c = me, t = PP.P.now } end
            e.z, e.p, e.h, e.s = p.listAt, p.chance, p.waitHours, p.shallow
            dips[id] = e
        end
    end
    r.dipWaits = next(dips) and dips or nil
end

-- Handed on to the files after this one
PP.Clock, PP.BoughtSince, PP.LiveNote, PP.EvaluateFlip = Clock, BoughtSince, LiveNote, EvaluateFlip

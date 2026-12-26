local _, FM = ...

-- The picks an item of the sniper is sniped for (their trace: how many units each still gets, FRV-143), and what a unit may
-- cost for each of them (FRV-927); scan/sniper/Base.lua's overview has the rules
local SN = FM.SniperScan

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_min = math.min
local math_max = math.max
local table_concat = table.concat
local table_sort = table.sort

local MAX_UNITS, Data, Copper, ItemPrice, Left = SN.MAX_UNITS, SN.Data, SN.Copper, SN.ItemPrice, SN.Left

---------------------------------------------------------------- the picks an item is sniped for (FRV-143)

-- The id of a traced pick in saved.picks (FRV-169): the pick's key and the character that sent it (item keys start
-- with digits and no character name holds an "@")
local function TraceId(pick, char)
    return char and (pick .. "@" .. char) or pick
end

-- A traced pick as it is stored: n = units still to buy for it, at = its plan, char = the character it belongs to,
-- pick = its item key where the id is not the key itself, sent = its units when at was set (review round 2 of PR 73),
-- lost = the units among what it needed then that it buys again, as they are gone from your bags (FRV-739; nil: none),
-- p = the most one of its units may cost (FRV-927)
local function TraceEntry(id, pick, n, at, char, sent, lost, p)
    return { n = n, at = at, char = char, pick = id ~= pick and pick or nil, sent = sent, lost = (lost or 0) > 0 and lost or nil, p = p }
end

-- The traced picks of an item in a fixed order (by pick, then character), each { id, pick, char, n, at, p } as stored
-- (n as of tracedGot); an entry saved before 1.46 has no character and its pick's key as its id, one saved before 1.226
-- no price: the item's
local function TraceList(saved)
    local list = {}
    if type(saved) ~= "table" or type(saved.picks) ~= "table" then return list end
    local price = Copper(saved.p) or 1
    for id, t in pairs(saved.picks) do
        if type(id) == "string" and type(t) == "table" and tonumber(t.n) then
            list[#list + 1] = { id = id, pick = type(t.pick) == "string" and t.pick or id,
                char = type(t.char) == "string" and t.char or nil,
                n = math_max(0, math_floor(tonumber(t.n))), at = tonumber(t.at),
                sent = tonumber(t.sent) and math_max(0, math_floor(tonumber(t.sent))) or nil,
                lost = math_max(0, math_floor(tonumber(t.lost) or 0)), p = Copper(t.p) or price }
        end
    end
    table_sort(list, function(a, b)
        if a.pick ~= b.pick then return a.pick < b.pick end
        return (a.char or "") < (b.char or "")
    end)
    return list
end

-- This character's entry of a pick in a TraceList (FRV-169): its own, else one saved without a character
local function MyTrace(list, pick, me)
    local legacy
    for _, t in ipairs(list) do
        if t.pick == pick then
            if t.char ~= nil and t.char == me then return t end
            if t.char == nil then legacy = t end
        end
    end
    return legacy
end

-- What the trace does with the prices of its picks (FRV-927), by name in one table: the one file was at Lua 5.1's 200
-- locals until FRV-1071
local Priced = {}

-- Units bought at `price` or less come off the picks that pay that much: the ones with the lowest such price first (what
-- they need is found less often), within one price in proportion to their units (the remainder one by one in the list's
-- order). Returns the units no pick took
function Priced.TakeOff(list, units, price)
    while units > 0 do
        local at, sum = nil, 0
        for _, t in ipairs(list) do
            if t.left > 0 and t.p >= price and (not at or t.p < at) then at = t.p end
        end
        if not at then break end
        for _, t in ipairs(list) do
            if t.p == at then sum = sum + t.left end
        end
        local take, taken = math_min(sum, units), 0
        for _, t in ipairs(list) do
            if t.p == at then
                local share = math_floor(take * t.left / sum)
                t.left = t.left - share
                taken = taken + share
            end
        end
        for _, t in ipairs(list) do
            if taken >= take then break end
            if t.p == at and t.left > 0 then
                t.left = t.left - 1
                taken = taken + 1
            end
        end
        units, price = units - take, at + 1
    end
    return units
end

-- What clicks asked for at each price of an item's picks and is not bought yet: { [price] = units }, from saved.asked (as of
-- tracedGot, kept while the picks have several prices), never under what the picks of that price still have. One price: the
-- item's ceiling (pool, TracedNow)
function Priced.Rights(saved, list, pool)
    local rights, left, base = {}, {}, {}
    local asked = type(saved) == "table" and type(saved.asked) == "table" and saved.asked or {}
    for _, t in ipairs(list) do
        base[t.p], left[t.p] = (base[t.p] or 0) + t.n, (left[t.p] or 0) + t.left
    end
    for price, n in pairs(base) do
        rights[price] = math_max(left[price], math_floor(tonumber(asked[price]) or n) - (n - left[price]))
    end
    local price = next(left)
    if price and next(left, price) == nil then rights[price] = pool end
    return rights
end

-- What each traced pick still has to buy now: the units bought since tracedGot come off them (Priced.TakeOff), first the ones
-- bought above the lowest price (saved.dear, FRV-927: they were for the picks that pay that much; purchases beyond the
-- picks' units are your own part's). Returns the list with .left per pick, their sum, and the most the item's picks may
-- still buy together: tracedMax (what they were sent with less what was bought for them, as of tracedGot; review round 3:
-- one ceiling for the item, so a cut between picks never lets it grow) less what was bought for them since, never under
-- what they still have; last the same per price (Priced.Rights)
local function TracedNow(saved)
    local list = TraceList(saved)
    local sum = 0
    for _, t in ipairs(list) do
        sum = sum + t.n
        t.left = t.n
    end
    local got = math_max(0, math_floor(tonumber(saved and saved.got) or 0))
    local pool = math_max(sum, math_floor(tonumber(saved and saved.tracedMax) or sum))
    local units = math_max(0, got - math_floor(tonumber(saved and saved.tracedGot) or got))
    local dear = {}
    for price, n in pairs(list[1] and type(saved.dear) == "table" and saved.dear or {}) do dear[#dear + 1] = { price, n } end
    table_sort(dear, function(a, b) return a[1] > b[1] end)
    for _, d in ipairs(dear) do
        local n = math_min(units, d[2])
        Priced.TakeOff(list, n, d[1])
        units = units - n
    end
    Priced.TakeOff(list, units, 1)
    local left = 0
    for _, t in ipairs(list) do left = left + t.left end
    pool = pool - (sum - left)
    return list, left, pool, Priced.Rights(saved, list, pool)
end

local function ClearTrace(saved)
    if type(saved) ~= "table" then return end
    saved.picks, saved.tracedGot, saved.tracedMax, saved.traceId, saved.dear, saved.asked = nil, nil, nil, nil, nil, nil
end

-- The trace written again, as of the units bought until now: max = the item's ceiling, rights = the same per price
function Priced.Write(saved, picks, max, rights)
    local asked, first, several = {}, nil, false
    for _, t in pairs(picks) do
        asked[t.p] = rights[t.p]
        first = first or t.p
        several = several or t.p ~= first
    end
    saved.picks, saved.tracedMax, saved.asked, saved.dear = picks, max, several and asked or nil, nil
    saved.tracedGot = math_max(0, math_floor(tonumber(saved.got) or 0))
end

-- A traced pick as it is now (TracedNow's), to be stored again
function Priced.Kept(t)
    return TraceEntry(t.id, t.pick, t.left, t.at, t.char, t.sent, t.lost, t.p)
end

---------------------------------------------------------------- what a unit may cost (FRV-927)

-- What an item still buys, by price: { { p = price, n = units still to buy at up to it }, ... }, the lowest price first:
-- each pick's units at its own price, what is left of the limit (your part, or no number at all: n = nil) at the item's
-- price. Nothing left to buy: the item's price with 0. nil without a price
function FM.SnipePrices(key)
    local own = ItemPrice(key)
    if not own then return nil end
    local saved = FM.SnipeSaved(key)
    local left = Left(key)
    if type(saved.picks) ~= "table" or not left then return { { p = own, n = left } } end
    local list, traced = TracedNow(saved)
    local at, out = {}, {}
    if left > traced then at[own] = left - traced end
    for _, t in ipairs(list) do
        if t.left > 0 then at[t.p] = (at[t.p] or 0) + t.left end
    end
    for p, n in pairs(at) do out[#out + 1] = { p = p, n = n } end
    table_sort(out, function(a, b) return a.p < b.p end)
    return out[1] and out or { { p = own, n = 0 } }
end

-- The most a unit of a sniped item may cost now: the highest price it still buys at; nil without a price
function FM.SnipePrice(key)
    local list = FM.SnipePrices(key)
    return list and list[#list].p
end

-- The units of an item that may still cost `price` each: what is still to buy for the picks that pay that much, and your
-- part when the item's price is that high; nil = no limit
function Priced.LeftAt(key, price)
    local units = 0
    for _, e in ipairs(FM.SnipePrices(key) or {}) do
        if e.p >= price then
            if not e.n then return nil end
            units = units + e.n
        end
    end
    return units
end

-- "2s 75c", with several prices "2s 75c for 5 and 3s for 3": what the units still to buy may cost
function FM.SnipePriceText(key)
    local list, parts = FM.SnipePrices(key), {}
    if not list or not list[2] then return FM.FormatMoney(list and list[1].p) end
    for i, e in ipairs(list) do parts[i] = FM.FormatMoney(e.p) .. " for " .. FM.FormatCount(e.n) end
    return table_concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]
end

-- One price for every unit of the item from now on: typed in the window, or sent without units (FRV-927)
function Priced.One(saved, price)
    for _, t in pairs(type(saved) == "table" and type(saved.picks) == "table" and saved.picks or {}) do
        if type(t) == "table" then t.p = price end
    end
    if type(saved) == "table" then saved.asked, saved.dear = nil, nil end
end

-- A trace started anew (a new item, a restart, the first pick of an item) gets its own id: a purchase counted while
-- it ran can give its units back to it alone (GiveBack)
local traceSeq = 0
local function NewTraceId()
    traceSeq = traceSeq + 1
    return tostring(FM.Now()) .. ":" .. traceSeq
end

-- A purchase failed after the trace was written again (tracedGot above got now): tracedGot comes down by its units
-- (shift), so later purchases come off the picks first again, and the d of them the trace took off its picks go back to
-- them and to the item's ceiling (review rounds 4 and 5: else they became your own part, which no plan lowers; what it
-- took off your own part stays there): to each pick those it had (took[id], FRV-927: a purchase at the lowest price is for
-- the picks of every price), the ones of a pick that left the trace meanwhile in proportion to the picks of the lowest
-- price that is as high as `price`, the most a unit of the purchase might cost (none: of the highest one)
local function GiveBack(saved, d, shift, price, took)
    saved.tracedGot = math_max(0, math_floor(tonumber(saved.tracedGot) or 0) - shift)
    local all, at = TraceList(saved), nil
    if not all[1] or d <= 0 then return end
    local total, list, sum, given = 0, {}, 0, 0
    for _, t in ipairs(all) do total = total + t.n end
    saved.tracedMax = math_max(total, math_floor(tonumber(saved.tracedMax) or total)) + d
    local asked = type(saved.asked) == "table" and saved.asked or {}
    for _, t in ipairs(all) do
        local own = math_min(d, took and took[t.id] or 0)
        if own > 0 then
            t.n, d = t.n + own, d - own
            saved.picks[t.id].n = t.n
            if asked[t.p] then asked[t.p] = asked[t.p] + own end
        end
    end
    if d <= 0 then return end
    for _, t in ipairs(all) do
        local fits, best = t.p >= price, at and at >= price
        if not at or fits and (not best or t.p < at) or not fits and not best and t.p > at then at = t.p end
    end
    for _, t in ipairs(all) do
        if t.p == at then list[#list + 1], sum = t, sum + t.n end
    end
    for _, t in ipairs(list) do
        local share = sum > 0 and math_floor(d * t.n / sum) or 0
        saved.picks[t.id].n = t.n + share
        given = given + share
    end
    -- the remainder one by one in pick order (all to the first pick when every pick is at 0)
    local rest = d - given
    for _, t in ipairs(list) do
        if rest <= 0 then break end
        if sum <= 0 or t.n > 0 then
            local add = sum <= 0 and rest or 1
            saved.picks[t.id].n = saved.picks[t.id].n + add
            rest = rest - add
        end
    end
    if asked[at] then asked[at] = asked[at] + d end
end

-- The picks of a sniped item with what each still has to buy: { { pick = key, left, at, char, mine, price }, ... }, or nil
-- without any (the market table's and the sniper window's tooltips). price = the most a unit for it may cost (FRV-927), char = the character
-- it was sent by (nil for one saved before 1.46), mine = false for a pick of another character (FRV-169: the tooltips name it)
function FM.SnipeTrace(key)
    local saved = FM.SnipeSaved(key)
    local list = TracedNow(saved)
    if not list[1] then return nil end
    local me = FM.PlayerName()
    local out = {}
    for i, t in ipairs(list) do
        out[i] = { pick = t.pick, left = t.left, at = t.at, char = t.char, mine = t.char == nil or t.char == me, sent = t.sent,
            price = t.p }
    end
    return out
end

-- Whether the sniper still buys an item for a pick of the logged-in character that is(its key or FM.StationTrace) names; the
-- second value: that item is paused
function FM.SnipeTraced(is)
    local s, me = Data(), FM.PlayerName()
    for _, key in ipairs(s and s.list or {}) do
        for _, t in ipairs((TracedNow(s.saved[key]))) do
            if t.left > 0 and is(t.pick) and (t.char == nil or t.char == me) then return true, s.saved[key].paused == true end
        end
    end
    return false, false
end

-- Whether an item is sniped for a pick of the logged-in character
function FM.SnipeTracing()
    local s, me = Data(), FM.PlayerName()
    for _, key in ipairs(s and s.list or {}) do
        for _, t in ipairs(TraceList(s.saved[key])) do
            if t.char == nil or t.char == me then return true end
        end
    end
    return false
end

-- The units a newer plan gives traced picks (wanted[pick], the plan's AH units), so that the item's picks together never
-- ask for more than they were sent with less what was bought for them (`ceil` = TracedNow's third value, less what the
-- picks the plan does not change still have): what no click asked for is not bought (FRV-608: the next click on a pick it
-- leaves short adds the rest). One pick may get more than before where another needs less. Over that cap each pick keeps
-- what it has left, up to what it needs now (FRV-608: cut in proportion, a pick you sent lost units to one you had not
-- clicked), and the rest goes in proportion to what each lacks (whole units, the remainder one by one in pick order).
-- list = TracedNow's, wanted and the result by the picks' ids
local function Capped(list, wanted, ceil)
    local cap, sum = ceil, 0
    local want = {}
    for _, t in ipairs(list) do
        if wanted[t.id] ~= nil then
            want[t.id] = math_max(0, math_floor(tonumber(wanted[t.id]) or 0))
            sum = sum + want[t.id]
        else
            cap = cap - t.left
        end
    end
    cap = math_max(0, cap)
    if sum <= cap then return wanted end
    local out, rest = {}, cap
    for _, t in ipairs(list) do
        if want[t.id] then
            out[t.id] = math_min(want[t.id], t.left, rest)
            rest = rest - out[t.id]
        end
    end
    local lack, share = sum - cap + rest, rest
    for _, t in ipairs(list) do
        if want[t.id] and share > 0 then
            local more = math_floor((want[t.id] - out[t.id]) * share / lack)
            out[t.id] = out[t.id] + more
            rest = rest - more
        end
    end
    for _, t in ipairs(list) do
        if rest <= 0 then break end
        if want[t.id] and out[t.id] < want[t.id] then
            out[t.id] = out[t.id] + 1
            rest = rest - 1
        end
    end
    return out
end

-- The units a follow gives the picks of an item (shares, by id), with their prices (FRV-927): a plan hands what you bought
-- to its picks in its own order, whatever it cost, so the units bought for the pick with the higher price would be the
-- other one's, and the sniper would buy the dear ones again. So the picks of a price get no more than clicks asked for at
-- that price or a higher one, less what was bought there (rights, Priced.Rights, which follow: what a lower price takes
-- over is gone at the higher one) and the units of theirs that are gone (gone, FRV-739); what they lack the picks with a
-- lower price keep, up to what they had. free = the pick you clicked: it gets what the plan says. The dearest price first;
-- over = the units that go to a lower price
function Priced.Follow(list, shares, rights, gone, free)
    local order = {}
    for _, t in ipairs(list) do
        if shares[t.id] ~= nil then order[#order + 1] = t end
    end
    table_sort(order, function(a, b)
        if a.p ~= b.p then return a.p > b.p end
        return a.id < b.id
    end)
    local out, prices, used, over, i = {}, {}, {}, 0, 1
    while order[i] do
        local price, last, want = order[i].p, i, 0
        while order[last + 1] and order[last + 1].p == price do last = last + 1 end
        for j = i, last do
            local t = order[j]
            local units = math_max(0, math_floor(tonumber(shares[t.id]) or 0))
            out[t.id], want = units, want + units
            rights[price] = rights[price] + math_max(0, t.pick == free and units - t.left or gone[t.id] or 0)
        end
        local room = rights[price]
        for _, p in ipairs(prices) do room = room + rights[p] - used[p] end
        -- too many at this price: each keeps what it had first (the last in the order gives up first)
        local cut = math_max(0, want - room)
        for _, floor in ipairs({ true, false }) do
            for j = last, i, -1 do
                local t = order[j]
                local less = math_min(cut, math_max(0, out[t.id] - (floor and t.left or 0)))
                out[t.id], cut, over, want = out[t.id] - less, cut - less, over + less, want - less
            end
        end
        -- what the dearer picks lack: these buy it at their own price instead, up to what they had
        for j = i, last do
            local t = order[j]
            local more = math_max(0, math_min(over, room - want, t.left - out[t.id]))
            out[t.id], over, want = out[t.id] + more, over - more, want + more
        end
        for j = #prices, 1, -1 do
            local p = prices[j]
            local take = math_max(0, math_min(want - rights[price], rights[p] - used[p]))
            rights[p], rights[price] = rights[p] - take, rights[price] + take
        end
        prices[#prices + 1], used[price] = price, want
        i = last + 1
    end
    return out
end

-- New units for the traced picks of an item from a newer plan: wanted[id] = what the plan asks of the pick with that
-- id (TraceList's), Capped (above). A pick the plan still asks for stays traced also at 0 (review round 2: the cap left
-- it nothing; a click on it fills it, Topped); one the plan no longer asks for (0) leaves the trace and takes what it
-- still had off the item's ceiling. Your part of the limit and the picks not in wanted stay. A pick in wanted is the
-- logged-in character's from now on (FRV-169: the plan is that character's; only one saved without a character changes
-- hands so). keep[id] = true: a pick whose amount you set in the table stays traced, at 0 when it has nothing to buy of
-- the item now (FRV-154, review rounds 5 and 6): an amount can be taken back within the same plan, so its entry must be
-- there for its number put back to give the rest back. Returns the new limit, or 0 when nothing is left to buy and
-- nothing was bought (the item then leaves the list, with a kept entry too: review round 7).
-- lost[id] = the units of it the pick buys again now because they are gone from your bags (FRV-739, FM.PickLost): those gone
-- since its entry was written are needed on top of what it was sent with, so the item's ceiling grows by them; within a
-- plan (within) it comes down again by those that are back, not by the ones bought meanwhile (TracedNow took them off).
-- The prices stay, and what each pick gets follows them (Priced.Follow; free: the pick you clicked). waits: a confirmed purchase
-- of the item waits for the server's answer (FRV-928): a pick the plan asks nothing for stays traced at 0 until then, so
-- that a refusal gives it its units back (UncountUnits); the next follow drops it
local function Retrace(saved, wanted, at, keep, lost, within, free, waits)
    local list, traced, ceil, rights = TracedNow(saved)
    local got = math_max(0, math_floor(tonumber(saved.got) or 0))
    local gone, goneOf = 0, {}
    for _, t in ipairs(list) do
        if wanted[t.id] ~= nil then
            goneOf[t.id] = (lost[t.id] or 0) - t.lost
            gone = gone + goneOf[t.id]
        end
    end
    if gone < 0 then gone = within and math_min(0, gone + math_max(0, got - math_floor(tonumber(saved.tracedGot) or 0))) or 0 end
    ceil = math_max(0, ceil + gone)
    local shares = Capped(list, wanted, ceil)
    if next(rights) and next(rights, (next(rights))) then shares = Priced.Follow(list, shares, rights, goneOf, free) end
    local n = tonumber(saved.n)
    local own = n and math_max(0, math_floor(n) - got - traced) or 0
    local me = FM.PlayerName()
    local picks = {}
    for _, t in ipairs(list) do
        local asked = wanted[t.id]
        if asked == nil then
            picks[t.id] = Priced.Kept(t)
        else
            local units = math_max(0, math_floor(tonumber(shares[t.id]) or 0))
            local needs = units >= 1 or math_floor(tonumber(asked) or 0) >= 1 or (keep and keep[t.id])
            if not needs then ceil, rights[t.p] = ceil - t.left, rights[t.p] - t.left end
            if needs or waits then
                -- within the plan it was sent for (an amount you set, a purchase by hand: FRV-188, FRV-189), what the
                -- sniper bought for it stays in its sent (review round 1 of PR 90: the table's ClickUnits reads it)
                local sent = units
                if t.at == at and t.sent then sent = units + math_max(0, t.sent - t.left) end
                picks[t.id] = TraceEntry(t.id, t.pick, units, at, me or t.char, sent, lost[t.id], t.p)
            end
        end
    end
    local sum = 0
    for _, t in pairs(picks) do sum = sum + t.n end
    if next(picks) then Priced.Write(saved, picks, math_max(sum, ceil), rights) else ClearTrace(saved) end
    return math_min(MAX_UNITS, got + own + sum)
end

-- A click on a pick the item is traced for already (FRV-608): its entry (id, TraceList's) has `units` still to buy from
-- now on, of the plan made at `at`, and what clicks asked for (its sent, the item's ceiling) follows; within the plan it
-- was sent for, what the sniper bought for it stays in its sent. The other picks and your part of the limit stay, and so
-- does the count: 4 / 4 becomes 4 / 9. Returns the new limit and the units added (negative: an older plan's number was
-- higher). lost = the units among them it buys again (FRV-739, TraceEntry), price = the click's for them (FRV-927)
local function Topped(saved, id, units, at, lost, price)
    local list, sum, ceil, rights = TracedNow(saved)
    local got = math_max(0, math_floor(tonumber(saved.got) or 0))
    local n = tonumber(saved.n)
    local own = n and math_max(0, math_floor(n) - got - sum) or 0
    local me = FM.PlayerName()
    local picks, left = {}, 0
    for _, t in ipairs(list) do
        if t.id == id then
            left = t.left
            local bought = t.at == at and t.sent and math_max(0, t.sent - t.left) or 0
            picks[id] = TraceEntry(id, t.pick, units, at, me or t.char, units + bought, lost, price)
            rights[t.p] = rights[t.p] - t.left
            rights[price] = (rights[price] or 0) + units
        else
            picks[t.id] = Priced.Kept(t)
        end
    end
    local more = units - left
    Priced.Write(saved, picks, math_max(sum + more, ceil + math_max(0, more)), rights)
    return math_min(MAX_UNITS, got + own + sum + more), more
end

-- Handed on to the files after this one
SN.TraceId, SN.TraceEntry, SN.TraceList, SN.MyTrace, SN.Priced = TraceId, TraceEntry, TraceList, MyTrace, Priced
SN.TracedNow, SN.ClearTrace, SN.NewTraceId, SN.GiveBack = TracedNow, ClearTrace, NewTraceId, GiveBack
SN.Retrace, SN.Topped = Retrace, Topped

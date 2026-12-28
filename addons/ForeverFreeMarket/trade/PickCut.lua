local _, FM = ...

-- The amount of a craft pick follows what can be made (FRV-1211). While the AH lists fewer units of one of its materials at the
-- "up to" price than it still buys, the pick is planned again on the listings of now, by the Profit setting of the Picks row for the
-- pick as a whole, never by the single material's price:
--   1. its whole number still pays at the prices they cost now: it stays, only the "up to" prices rise
--   2. else the largest number that pays: 0/10 becomes 0/7, with all that goes by it (Invest, Expected, its steps, Buying, the
--      sniper, the craft queue). Never under what is made and what can be made of what it holds (FM.PickSureUnits), and up again,
--      to the number it was planned with (pick.cut.of), once enough is listed
--   3. none: the number stays, its row and tooltip say what the AH has not
-- A number you typed stays too, in red with the warning, as one that was too high when you typed it (FRV-188): what the pick does
-- goes by what can be made of it, never over your own max prices. It happens a second after what can change it: a plan, a scan or an AH
-- search (FM.FlipsJudged), your bags and mail (trade/sources/Owned.lua); never while a purchase waits for the server.
-- pick.cut (saved with a frozen pick): { of = the number it was planned with, key = the material the AH has too few of, buys =
-- { { key, left, now, top }, ... } what the whole number and the one of now still had to buy, over = { [key] = units } what it holds beyond the crafts
-- left }. pick.limit (never saved): the warning, as FM.PickLimit returns it

local ipairs = ipairs
local next = next
local math_ceil = math.ceil
local math_floor = math.floor
local math_huge = math.huge
local math_max = math.max
local math_min = math.min
local pairs = pairs
local select = select
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort
local tonumber = tonumber
local tostring = tostring
local type = type

local EMPTY = {}
local CUTS = { craft = true, wait = true }
local WAIT = 1 -- seconds after what can change it
local STEPS = 8 -- the most tries for a number between two known ones
local FEW = 6 -- so few numbers are all tried, from the top
local ROUNDS = 3 -- the most looks at all picks at once: one that changed can take units of another's
local SEEN = 12 -- the price levels of a material that tell one picture of the AH from another

local judged = {} -- by pick, the last judgement: { picture, limit }; the same picture is not judged again
local waiting = false
local running -- the look at all picks that goes on over some frames (Step)
local waitedAt -- the moment a judgement last waited for a purchase

---------------------------------------------------------------- what the AH lists now

-- The picks that take their materials before a pick: the frozen ones first, then the plan's own, each in their order
local function Before(pick)
    local before, mine = {}, false
    for _, p in ipairs(FM.trade.picks) do
        if p.key == pick.key then
            mine = true
        elseif not (p.extra or p.hiddenNow) and (p.frozen and not pick.frozen
            or not mine and (p.frozen or false) == (pick.frozen or false)) then
            before[#before + 1] = p
        end
    end
    return before
end

-- The units of an item some picks still buy at the AH
local function Buy(picks, key)
    local n = 0
    for _, p in ipairs(picks) do n = n + (FM.PickBuysOf(p, key) or 0) end
    return n
end

-- A ladder without its cheapest units
local function Without(ladder, n)
    if n <= 0 then return ladder end
    local out = {}
    for _, level in ipairs(ladder) do
        local take = math_min(n, level[2])
        n = n - take
        if level[2] > take then out[#out + 1] = { level[1], level[2] - take } end
    end
    return out
end

-- The listings the plan shown was made on with those of the newest AH search of each of these items, less what you bought since
-- and what the picks before this one still buy (left: the pass that makes it again takes nothing more off them). others: its
-- materials it does not buy as planned, which it could (one it crafts, listed by now)
local function ViewOf(view, pick, buys, others)
    local ladders, before, list = {}, Before(pick), {}
    for _, b in ipairs(buys) do list[#list + 1] = b end
    for _, b in ipairs(others) do list[#list + 1] = b end
    for _, b in ipairs(list) do
        local v = view.Get(b.key)
        local ladder, live = FM.FlipLadder(b.key, view.t or 0, v and v.ladder or EMPTY)
        ladder = Without(ladder, FM.TakenSince(b.key, live and live.t or view.t or 0, live))
        b.ladder = Without(ladder, Buy(before, b.key))
        local shown = {}
        for k, x in pairs(v or { qty = 0, own = 0 }) do shown[k] = x end
        shown.ladder = b.ladder
        ladders[b.key] = shown
    end
    return { source = view.source, t = view.t, left = ladders, Get = function(key) return ladders[key] or view.Get(key) end }
end

-- The same for a pick of the plan's own, which is made again as of the plan's moment (FM.RemakePick): what it got since is not in
-- your stock of then. It bought these units, so they stand before the listings, at the prices of the scan's cheapest
local function AsPlanned(view, view0, pick)
    local got = FM.PickGotSince(pick)
    if next(got) == nil then return view end
    return { source = view.source, t = view.t, left = view.left, Get = function(key)
        local v = view.Get(key)
        if not (v and got[key]) then return v end
        local was, n, ladder, shown = view0.Get(key), got[key], {}, {}
        for _, level in ipairs(was and was.ladder or EMPTY) do
            if n <= 0 then break end
            ladder[#ladder + 1] = { level[1], math_min(n, level[2]) }
            n = n - level[2]
        end
        if n > 0 then ladder[#ladder + 1] = { ladder[1] and ladder[#ladder][1] or v.ladder[1] and v.ladder[1][1] or 1, n } end
        for _, level in ipairs(v.ladder) do ladder[#ladder + 1] = level end
        for k, x in pairs(v) do shown[k] = x end
        shown.ladder = ladder
        return shown
    end }
end

---------------------------------------------------------------- what a pick still buys

-- The number a craft pick is for, what it made already among it
local function Goal(pick)
    return math_floor(tonumber((select(2, FM.PickProgress(pick)))) or tonumber(pick.amount) or 0)
end

-- The units of a line one craft of the pick takes
local function PerCraft(line)
    return line.n * (line.above and PerCraft(line.above) / (line.above.makes or 1) or 1)
end

-- What a pick still has to buy at the AH for the number it was planned with, total: { { key, left, now, top }, ... }; then its other
-- materials: { { key, left = 0, need }, ... }
local function BuysOf(pick, now, total)
    local list, by = {}, {}
    for _, b in ipairs(pick.cut and pick.cut.buys or EMPTY) do
        by[b.key] = { key = b.key, left = b.left, top = b.top, was = b.now or 0 }
        list[#list + 1] = by[b.key]
    end
    for _, line in ipairs(now.lines) do
        if line.ah > 0 then
            local b = by[line.key]
            if not b then
                b = { key = line.key, left = 0 }
                by[line.key], list[#list + 1] = b, b
            end
            b.now, b.top = (b.now or 0) + line.ah, line.top or b.top
        end
    end
    for _, b in ipairs(list) do
        b.now = b.now or 0
        b.left = math_max(b.now, b.left - math_max(0, (b.was or 0) - b.now)) -- (less what was bought since the number fell)
    end
    -- your number that was too high as you typed it: what the crafts it cannot make would take
    local short = not pick.cut and type(pick.amountShort) == "table" and pick.amountShort
    local more = short and math_ceil((total - Goal(pick)) / now.makes) or 0
    for _, line in ipairs(more > 0 and now.lines or EMPTY) do
        local b = by[line.key]
        if not b and line.key == short.key then
            b = { key = line.key, left = 0, now = 0, top = line.top }
            by[line.key], list[#list + 1] = b, b
        end
        if b then b.left = b.left + math_ceil(more * PerCraft(line) - 1e-9) end
    end
    local others = {}
    for _, line in ipairs(now.lines) do
        if not by[line.key] then
            others[#others + 1] = { key = line.key, left = 0, need = line.need }
            by[line.key] = others[#others]
        end
    end
    return list, others
end

local function UnitsTo(ladder, top)
    local n = 0
    for _, level in ipairs(ladder) do
        if top and level[1] > top then break end
        n = n + level[2]
    end
    return n
end

-- The crafts a line's units and these are enough for, one a pick crafts itself through the material above it
local function EnoughFor(line, more)
    local units = math_floor((line.have + more) / line.n + 1e-9)
    if not line.above then return units end
    return EnoughFor(line.above, units * (line.above.makes or 1))
end

-- The material the AH has too few of at its "up to" price: the one for the fewest crafts; nil when it has them all
local function Shortest(now, buys)
    local worst
    for _, b in ipairs(buys) do
        b.listed = UnitsTo(b.ladder, b.top)
        if b.listed < b.left then
            local crafts = math_huge
            for _, line in ipairs(now.lines) do
                if line.key == b.key and line.n > 0 then crafts = math_min(crafts, EnoughFor(line, b.listed)) end
            end
            if crafts == math_huge then crafts = 0 end
            if not worst or crafts < worst.enough then
                worst = b
                b.enough = crafts
            end
        end
    end
    return worst
end

---------------------------------------------------------------- the number that pays

-- A look at a pick with another number: the units it would have and whether it earns your Profit then. One that does not earn
-- it as it is (the item sells for less by now) is asked only not to lose money
local function Looks(pick, view, made)
    local rule = FM.trade.pickProfit or FM.PicksProfit()
    local as = FM.PickStatus(pick, nil, rule)
    return function(n)
        local ctx = FM.PicksNow(FM.trade, view)
        if not ctx then return 0, false end
        ctx.frozen = FM.FrozenPickList()
        local p = FM.RemakeFrozen(FM.trade, ctx, pick, made, n, nil, true)
        if not p then return 0, false end
        local status = FM.PickStatus(p, nil, rule)
        return math_floor(tonumber(p.amount) or 0), not status or status == as
    end
end

-- The largest number up to `total` that can be made and pays, 0 for none over `made`; sure: what needs nothing more from the
-- AH; makes: the units of a craft, which are not split
local function Largest(Look, made, sure, total, makes)
    if sure >= total then return total end
    local n, pays = Look(total)
    if pays and n >= total then return total end
    if pays and n > sure then return n end
    -- the crafts over `sure` between one that will do and one that will not
    local low, high = 0, math_ceil((math_min(total, n > sure and n or total) - sure) / makes)
    if high <= FEW then
        for try = high - 1, 1, -1 do
            n, pays = Look(sure + try * makes)
            if pays and n >= sure + try * makes then return sure + try * makes end
        end
    else
        for _ = 1, STEPS do
            local try = math_floor((low + high) / 2)
            if try <= low then break end
            n, pays = Look(sure + try * makes)
            if pays and n >= sure + try * makes then low = try else high = try end
        end
    end
    local best = sure + low * makes
    return best > made and best or 0
end

---------------------------------------------------------------- the pick follows

-- The units each material of a pick is there in, with what it held beyond its need before
local function HeldBy(pick, now)
    local held = {}
    for key, n in pairs(pick.cut and pick.cut.over or EMPTY) do held[key] = n end
    for _, line in ipairs(now.lines) do held[line.key] = (held[line.key] or 0) + line.have end
    return held
end

local function OverOf(held, pick)
    local now = FM.PickMaterials(pick)
    local over = {}
    for key, n in pairs(held) do over[key] = n end
    for _, line in ipairs(now and now.lines or EMPTY) do over[line.key] = over[line.key] and over[line.key] - line.need end
    for key, n in pairs(over) do
        if n <= 0 then over[key] = nil end
    end
    return over
end

local function Shown(key)
    for _, p in ipairs(FM.trade.picks) do
        if p.key == key then return p end
    end
end

-- The pick made again with n units on these listings; its number is the plan's own. own: n is your number, as if you typed it again:
-- the pick makes what it can of it. Returns the pick shown then, nil when it cannot be
local function Follow(pick, n, view, own, view0)
    local key, bought = pick.key, {}
    for _, b in ipairs(FM.PickBuysLeft(pick)) do bought[b.key] = (bought[b.key] or 0) + (b.ah or 0) end
    local ok
    if not pick.frozen then view = AsPlanned(view, view0, pick) end
    if own then
        ok = FM.SetPickAmount(key, n, view)
    elseif pick.frozen then
        ok = FM.SetFrozenAmount(key, nil, n, view)
    else
        local now = FM.Now()
        local pin = FM.PlanPin(pick, pick.rank or 1, now)
        pin.n, pin.grow, pin.whole = n, n - Goal(pick), true -- (whole: all of them or none)
        ok = FM.ReplanPicks(key, view, pick.extra, nil, pin)
    end
    local p = ok and Shown(key)
    if not p then return nil end
    -- (the sniper buys what it needs more; what it needs less follows by itself)
    for _, b in ipairs(FM.SnipeGrow and FM.PickBuysLeft(p) or EMPTY) do
        local more = (b.ah or 0) - (bought[b.key] or 0)
        if more > 0 then FM.SnipeGrow(b.key, more, b.ah) end
    end
    return p
end

-- The warning of a pick: b = the material (BuysOf, or what pick.cut remembers), n = the number that can be made (0: none more),
-- total = the one it was planned with; own = that one is yours
local function LimitOf(pick, b, n, total, own)
    local makes = math_max(1, tonumber(pick.makes) or 1)
    local goal = Goal(pick)
    local l = { key = b.key, units = math_ceil(n / makes), of = math_ceil(total / makes), left = b.left, top = b.top, own = own,
        listed = b.ladder and UnitsTo(b.ladder, b.top) or b.listed or 0 }
    if goal < total and not own then l.from, l.to = total, goal end
    return l
end

-- What tells one picture from another: the listings of what it buys as far as it needs them, what it has, its price and number
local function Picture(pick, now, buys, others, made)
    local bits = { tostring(FM.trade.t), tostring(FM.trade.pickAt), Goal(pick), made, now.now, tostring(pick.unitProfit), tostring(pick.frozen),
        tostring(pick.amountSet), FM.PicksProfitText(FM.trade.pickProfit or FM.PicksProfit(), nil, "pick") }
    for _, list in ipairs({ buys, others }) do
        for _, b in ipairs(list) do
            local n, far = 0, math_max(b.left, b.need or 0) * 2
            bits[#bits + 1] = b.key .. ":" .. b.left .. ":" .. tostring(b.top)
            for i, level in ipairs(b.ladder) do
                if i > SEEN or n >= far then break end
                n = n + level[2]
                bits[#bits + 1] = level[1] .. "x" .. level[2]
            end
        end
    end
    return table_concat(bits, " ")
end

-- Whether a purchase of one of these items is on its way, or of this very second: its count is not known yet
local function Buying(buys)
    local pending = FM.PurchasePending and FM.PurchasePending()
    if pending and pending.stage ~= "click" then return true end
    for _, b in ipairs(buys) do
        if FM.TakenSince(b.key, FM.Now()) > 0 then return true end
    end
    return false
end

-- The pick takes the number that can be made, or its whole one at the prices of now. Returns the pick shown then, nil when it
-- cannot be
local function Take(pick, best, total, own, now, buys, short, view, view0)
    local held = HeldBy(pick, now)
    local cut
    if best < total then
        local known = pick.cut or type(pick.amountShort) == "table" and pick.amountShort
        cut = { of = total, key = short and short.key or known and known.key or buys[1].key, buys = {} }
    end
    local p = pick
    if best ~= Goal(pick) or short and (short.now or 0) > short.listed then
        p = Follow(pick, own and total or best, view, own, view0)
        if not p then return nil end
    end
    if cut then
        cut.over = OverOf(held, p)
        local after, tops = {}, {}
        for _, line in ipairs((FM.PickMaterials(p) or { lines = EMPTY }).lines) do
            after[line.key], tops[line.key] = (after[line.key] or 0) + line.ah, line.ah > 0 and line.top or tops[line.key]
        end
        for i, b in ipairs(buys) do
            local top = math_max(tonumber(b.top) or 0, tonumber(tops[b.key]) or 0)
            cut.buys[i] = { key = b.key, left = b.left, now = after[b.key] or 0, top = top > 0 and top or nil }
        end
    end
    p.cut = cut
    local entry = p.frozen and FM.FrozenPickEntry(p.key)
    if entry then entry.pick.cut = FM.FrozenCopy(cut) end
    return p
end

-- One craft pick judged; view0: the listings the plan shown was made on; final: no look follows this one. Returns "wait" while
-- a purchase is on its way, else whether what it shows changed, whether it was made again and whether numbers were tried
local function Judge(pick, view0, final)
    local was = pick.limit
    local now = FM.PickMaterials(pick)
    local own = pick.amountSet or FM.SetPickEntry(pick.key) ~= nil
    local total = pick.cut and pick.cut.of or math_max(Goal(pick), own and tonumber(pick.amountWant) or 0)
    local buys, others = EMPTY, EMPTY
    if now then buys, others = BuysOf(pick, now, total) end
    if not buys[1] then
        pick.limit = nil
        return was ~= nil
    end
    if Buying(buys) then return "wait" end
    local view = ViewOf(view0, pick, buys, others)
    local short = Shortest(now, buys)
    if not short and not pick.cut and total <= Goal(pick) then
        pick.limit = nil
        return was ~= nil
    end
    local made = math_floor(tonumber((FM.PickProgress(pick))) or 0)
    local picture, last = Picture(pick, now, buys, others, made), judged[pick.key]
    if last and last.picture == picture then
        pick.limit = last.limit
        return (was ~= nil) ~= (last.limit ~= nil)
    end
    -- (never over your max prices; one you unfroze after some of its crafts is made again as of its plan, which knows none of them)
    local stays = own and pick.ownPrices or not pick.frozen and made > (tonumber(pick.base) or 0)
    local best, tried
    if stays then
        best = short and math_min(total, made + short.enough * now.makes) or math_min(total, Goal(pick))
        if best <= made then best = 0 end
    else
        tried = true
        best = Largest(Looks(pick, view, made), made, math_min(total, FM.PickSureUnits(pick)), total, now.makes)
    end
    local p, limit = pick, nil
    if best <= 0 or stays and best < total then
        if short then limit = LimitOf(pick, short, best, total, own and best > 0) end
        for _, b in ipairs(not short and pick.cut and buys or EMPTY) do
            if b.key == pick.cut.key then limit = LimitOf(pick, b, best, total, own) end
        end
    else
        p = Take(pick, best, total, own, now, buys, short, view, view0) or pick
        if p ~= pick then -- (the picture of the pick as it is now)
            now = FM.PickMaterials(p)
            buys, others = EMPTY, EMPTY
            if now then buys, others = BuysOf(p, now, total) end
            ViewOf(view0, p, buys, others)
            picture = now and Picture(p, now, buys, others, made) or nil
            short = now and Shortest(now, buys)
        end
        for _, b in ipairs(p.cut and buys or EMPTY) do
            if b.key == p.cut.key then limit = LimitOf(p, b, best, total, own) end
        end
        if short and not p.cut then -- (its new number could not be had, or it took units another pick counts on: look again)
            if p ~= pick and not final then picture = nil end
            limit = LimitOf(p, short, math_min(total, made + short.enough * now.makes), total, own)
        end
    end
    p.limit = limit
    judged[p.key] = picture and { picture = picture, limit = limit } or nil
    return true, p ~= pick, tried
end

-- The craft picks of the plan shown to look at, the frozen ones first: they buy before the plan's own
local function Keys()
    local keys = {}
    for _, frozen in ipairs({ true, false }) do
        for _, p in ipairs(FM.trade.picks) do
            if CUTS[p.kind] and p.mats and (p.frozen or false) == frozen and not (p.extra or p.hiddenNow or p.waits) and not FM.PickDone(p) then
                keys[#keys + 1] = p.key
            end
        end
    end
    return keys
end

-- The craft picks of the plan shown, each that needs numbers tried in a frame of its own (some hundredths of a second). run =
-- { trade, view, keys, at, round, again, changed, wait, asked }. It ends when a pass runs, whose end asks again
local function Step(run)
    if FM.trade ~= run.trade or FM.TradeBusy and FM.TradeBusy() or FM.LightBusy and FM.LightBusy() then
        running = nil
        if FM.trade ~= run.trade then FM.CutSoon() end
        return
    end
    while true do
        run.at = run.at + 1
        local key, tried = run.keys[run.at], false
        local pick = key and Shown(key) -- (a pick made again is another table; one can leave meanwhile)
        if pick then
            local ok, res, made, looked = pcall(Judge, pick, run.view, run.round >= ROUNDS)
            if not ok then
                if geterrorhandler then geterrorhandler()(res) end
            elseif res == "wait" then
                run.wait = true
            else
                run.changed, run.again, tried = res or run.changed, made or run.again, looked
            end
        elseif not key then
            if not run.again or run.round >= ROUNDS then break end
            run.keys, run.at, run.round, run.again = Keys(), 0, run.round + 1, false -- (gold one no longer needs can bring in another)
        end
        if tried then return C_Timer.After(0, function() Step(run) end) end
    end
    running = nil
    if run.changed and FM.RefreshTable then FM.RefreshTable() end
    if run.asked then FM.CutSoon() end
    if run.wait and waitedAt ~= FM.Now() then -- (again a second later, as long as time goes on)
        waitedAt = FM.Now()
        FM.CutSoon()
    end
end

-- A look at all craft picks of the plan shown. Nothing while a pass runs: its end asks again
local function JudgeAll()
    waiting = false
    local trade = FM.trade
    if not (type(trade) == "table" and type(trade.picks) == "table") or FM.TradeBusy and FM.TradeBusy() or FM.LightBusy and FM.LightBusy() then return end
    -- after a Cancel a newer scan waits for Refresh (FRV-1208): the plan's own then, with the AH searches since; a saved plan
    -- shown without its rows has none, so it waits with it
    local own
    if FM.Cancelled and FM.Cancelled() then
        own = type(trade.rowsOf) == "table" and trade.rowsOf.last or nil
        if not own and trade.t ~= (FM.R().last or EMPTY).t then return end
    end
    local ctx = FM.PicksNow(trade, own and FM.FpView(own) or nil)
    if not ctx then return end
    running = { trade = trade, view = ctx.view, keys = Keys(), at = 0, round = 1 }
    Step(running)
end

-- Something changed that the amounts can follow: a second later they do
function FM.CutSoon()
    if running then running.asked = true end -- (after the look that goes on)
    if waiting or running or not (C_Timer and C_Timer.After) then return end
    waiting = true
    C_Timer.After(WAIT, JudgeAll)
end

---------------------------------------------------------------- what the pick shows

-- What the AH has too few of for a pick, nil for nothing: { key, units = the crafts it is enough for, of = those the pick is for,
-- left, listed, top = the units it needs more, those listed up to its price; own = your number, which stays; from, to = the
-- number before and now }; plain: of a flip or a station (left and listed alone); left, listed nil: not looked at since
function FM.PickLimit(pick)
    if type(pick) ~= "table" or FM.PickDone(pick) then return nil end
    if pick.limit then return pick.limit end
    local s = pick.amountSet and pick.amountNote and pick.amountShort -- (your number, more than could be made as you typed it)
    if type(s) == "table" then return { key = s.key, units = s.units, of = s.of, own = true } end
    for _, s in ipairs(pick.frozenShort and FM.FrozenShortNow(pick) or EMPTY) do
        if not (CUTS[pick.kind] and type(pick.mats) == "table" and pick.mats[s.key]) then
            return { plain = true, key = s.key, left = s.left, listed = s.listed, top = s.top }
        end
    end
    return nil
end

-- The materials a pick holds beyond the crafts left since its amount fell, as far as they are still there: "Left over: 24 Heavy
-- Leather, 3 Raptor Hide, free for your other picks."; nil for none
function FM.PickOverText(pick)
    local over = type(pick.cut) == "table" and pick.cut.over
    if type(over) ~= "table" or FM.PickDone(pick) then return nil end
    local now = FM.PickMaterials(pick)
    local list = {}
    for key, n in pairs(over) do
        local have = 0
        for _, line in ipairs(now and now.lines or EMPTY) do have = have + (line.key == key and line.have or 0) end
        local there = select(1, FM.Owned(key)) or 0
        there = there + (FM.InMail and (FM.InMail(key)) or 0) - have
        n = math_min(n, there)
        if n > 0 then list[#list + 1] = { key = key, n = n } end
    end
    if not list[1] then return nil end
    table_sort(list, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.key < b.key
    end)
    local names = {}
    for i = 1, math_min(3, #list) do names[i] = FM.FormatCount(list[i].n) .. " " .. tostring(FM.GetName(list[i].key)) end
    return string_format("Left over: %s%s, free for your other picks.", table_concat(names, ", "),
        #list > 3 and string_format(" (+%d more)", #list - 3) or "")
end

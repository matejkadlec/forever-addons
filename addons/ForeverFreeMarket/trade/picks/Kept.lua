local _, FM = ...

-- What a plan keeps of its candidates and picks for the next one, the order of its picks (Rate) and their totals, the
-- plan log, why a pick is out of scope, and the budget (FM.PicksBudget)
local PP = FM.PicksPlan

local Dec = FM.Dec
local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_sort = table.sort
local table_concat = table.concat

local PCT_MAX, OVER_PCT_MAX, COUNT, RATE_FLOOR = PP.PCT_MAX, PP.OVER_PCT_MAX, PP.COUNT, PP.RATE_FLOOR
local PLAN_DAYS, PLAN_MAX, PLAN_SAME_MINUTES, EMPTY = PP.PLAN_DAYS, PP.PLAN_MAX, PP.PLAN_SAME_MINUTES, PP.EMPTY
local Name, Clamp = PP.Name, PP.Clamp
local ItemCount, Yours, ListingNote, OwnedOf, StockOf = PP.ItemCount, PP.Yours, PP.ListingNote, PP.OwnedOf, PP.StockOf
local Pct = PP.Pct
local ShareRefused, Evaluate = PP.ShareRefused, PP.Evaluate

---------------------------------------------------------------- what a plan keeps of its candidates and picks (FRV-770)
-- Making a candidate of a craft and judging one on its own notes what it asks (P.asked): the items whose units, sales or
-- listings it read, each by the character whose stock it was (FM.PicksStockKey). While every one of them has the same
-- answer (Answer) and the rest it can read is the same (Rest; judging: also the gold and the tools of the plan so far,
-- State), the same comes out again, so it is not made again. Kept in FM.kept.picks = { of = the crafts of the rows it is
-- about, by = { [row] = its entry } }, an entry = { rest, out, asked = { item, answer, ... } (nil: it read the clock or
-- where your characters are, made each time), c = the candidate as made, why, looks = the picks judged of it, newest first }.
-- What a plan writes into a candidate or a pick it writes into its own copy. Not kept: flips and waits (they go by the
-- clock), a pick with an amount of yours or carried by its plan. New code that judges a pick and reads something of yours
-- notes the item (P.asked), and what else it reads belongs into Rest or State: else an old reading comes back.
-- A plan that can be made anew with another camp station (OtherStation in FM.PlanPass) keeps every look of its passes until it
-- is done (FRV-1296, FM.PicksTried): most candidates need no station and none of the same materials, and are asked the same
do
    -- of one candidate: on its own and after the plan's picks, both again from what you hold alone, and on its own with the
    -- smallest score out of scope (FRV-1141)
    local LOOKS = 5

    local function Copy(t)
        if type(t) ~= "table" then return t end
        local c = {}
        for k, v in pairs(t) do c[k] = v end
        return c
    end

    -- What every item's judging reads besides the item and the plan's state, once per plan
    local function Rest()
        if PP.P.rest then return PP.P.rest end
        local sources = FM.kept.sources
        if not sources or sources.of ~= PP.P.sources then
            sources = { of = PP.P.sources, n = (sources and sources.n or 0) + 1 }
            FM.kept.sources = sources
        end
        PP.P.rest = table_concat({ sources.n, tostring(PP.P.view.t), tostring(FM.RowsVersion and FM.RowsVersion()), FM.RowsStep and FM.RowsStep(PP.P.nowMinutes) or PP.P.nowMinutes, PP.P.today,
            tostring(PP.P.me), tostring(PP.P.level), tostring(PP.P.asOf), tostring(PP.P.formula), tostring(PP.P.dynamic),
            tostring(FM.recipesVersion), tostring(FM.visitsVersion), tostring(FM.ReputationVersion and FM.ReputationVersion()), tostring(FM.specVersion),
            tostring(FM.itemsVersion), tostring(FM.PlanSettings and FM.PlanSettings()),
            FM.DisenchantPrices and FM.DisenchantPrices() or "" }, " ") -- (the Sell at least a pick names, FRV-550)
        return PP.P.rest
    end

    -- What the plan before noted of a craft made from held materials alone (P.soldBack, FRV-792)
    local function SoldBack(key)
        local e = PP.P.soldBack[key]
        return e and " sold back " .. e.cost .. " " .. e.units or ""
    end

    -- What an item (sk, as noted in P.asked) answers now, in one text: your units and where they are, what the plan so far
    -- took of them and of its listings; the item itself also what you list of it, sold, paid and pay as deposit. The first
    -- part is the same for the whole plan (P.answers). A table: the vendor a step names (FM.PicksAtVendor), or who a recipe
    -- is learned from (FM.PicksLearnWays); "market <item>":
    -- what its Confidence goes by (FRV-1022, FM.PickLength)
    local function Answer(sk)
        if type(sk) == "table" and sk.learn then
            local list = {}
            for i, way in ipairs(FM.LearnWays(sk.learn)) do list[i] = way.kind .. tostring(way.id or way.npc) end
            return table_concat(list, " ")
        end
        if type(sk) == "table" then return FM.AtVendor(unpack(sk, 1, 5)) end
        local market = sk:match("^market (.*)$")
        if market then
            PP.P.answers[sk] = PP.P.answers[sk] or FM.ConfidenceMark(market, PP.P.now)
            return PP.P.answers[sk]
        end
        local at = sk:find("@", 1, true)
        local key, holder = at and sk:sub(1, at - 1) or sk, at and sk:sub(at + 1) or nil
        local still = PP.P.answers[sk]
        if not still then
            local list, was = {}, PP.P.holder
            PP.P.holder = holder
            local o = OwnedOf(key)
            for i = 1, 8 do list[i] = tostring(o[i]) end
            local r = FM.R()
            local pools = type(r.pool) == "table" and r.pool or EMPTY
            for _, c in ipairs(o[9] or EMPTY) do
                list[#list + 1] = tostring(((pools[c.char] or EMPTY).items or EMPTY)[key]) -- what they cost it (HeldUnit, FRV-892)
                list[#list + 1] = tostring(c.char) .. ":" .. tostring(c.all) .. ":" .. tostring(c.free)
                for _, place in ipairs({ "bags", "bank", "mailbox" }) do list[#list + 1] = tostring((c.places or EMPTY)[place]) end
            end
            PP.P.holder = was
            if not holder then
                local e, own, pool = PP.P.listings[key] or EMPTY, PP.P.book.Proven(key), pools[PP.P.me] or EMPTY
                for _, v in ipairs({ ItemCount(key), Yours(key), tostring(e.n), tostring(e.list), tostring(e.posts), tostring(e.old),
                    tostring(e.value), own.proven, tostring(own.ranOut), tostring(own.at), own.sold72, tostring(own.pace),
                    -- (of 1,000 units too, for 8h and 2h: the length rule reads the deposit of the whole listing, FRV-830)
                    tostring(PP.P.deposits[Name(key)]), tostring(FM.Deposit and FM.Deposit(key, 1, 2)),
                    tostring(FM.Deposit and FM.Deposit(key, 1000, 2)), tostring(FM.Deposit and FM.Deposit(key, 1000, 1)), tostring((pool.items or EMPTY)[key]),
                    tostring((pool.out or EMPTY)[key]), tostring((r.batches or EMPTY)[key]),
                    FM.EndRecordMark(key, PP.P.nowMinutes, PP.P.book), tostring(FM.StationPlaced and FM.StationPlaced(key)) }) do
                    list[#list + 1] = v
                end
            end
            still = table_concat(list, " ")
            PP.P.answers[sk] = still
        end
        if not (PP.P.stockLeft[sk] or PP.P.used[key] or PP.P.taken[sk]) then return still end
        local list = { still, tostring(PP.P.stockLeft[sk]), tostring(PP.P.used[key]) }
        for _, t in ipairs(PP.P.taken[sk] or EMPTY) do list[#list + 1] = t.rank .. ":" .. t.n .. ":" .. tostring(t.char) end
        return table_concat(list, " ")
    end

    -- Runs fn(a, b) with your units read only to compare kept apart: they are no part of what the plan read (out.pickOwned)
    local function Apart(fn, a, b)
        local p = PP.P
        local owned, counted, answers, apart = p.owned, p.counted, p.answers, p.apart
        if not apart then
            local function Beside(read)
                local more = {}
                return setmetatable({}, { __index = function(_, k) return read[k] or more[k] end, __newindex = more })
            end
            apart = { owned = Beside(owned), counted = Beside(counted), answers = {} }
            p.apart = apart
        end
        p.owned, p.counted, p.answers = apart.owned, apart.counted, apart.answers
        local ok, result = pcall(fn, a, b)
        p.owned, p.counted, p.answers = owned, counted, answers
        if not ok then error(result, 0) end
        return result
    end

    local function Answers(asked)
        local answers = {}
        for sk in pairs(asked) do answers[#answers + 1], answers[#answers + 2] = sk, Answer(sk) end
        return answers
    end

    -- Runs fn(arg) noting what it asks; rows: the crafts it is about, whose stations FM.CraftStations counts itself; apart:
    -- the answers are read so. Returns its results (an error is the caller's) and the answers; nil: not to be kept
    local function Noted(fn, arg, rows, apart)
        local asked = {}
        local function Stations(craft)
            for _, s in ipairs(craft and type(craft.stations) == "table" and craft.stations or EMPTY) do
                if s.key then asked[s.key] = true end
                if s.key and craft.other and craft.char then asked[s.key .. "@" .. craft.char] = true end
            end
        end
        for _, row in ipairs(rows) do
            Stations(row.craft)
            for _, part in ipairs(row.craft and row.parts or EMPTY) do Stations(FM.CampPart(part)) end -- (FRV-1003)
        end
        PP.P.asked = asked
        local ok, a, b = pcall(fn, arg)
        PP.P.asked = nil
        if not ok then error(a, 0) end
        if asked.clock then return a, b end
        return a, b, apart and Apart(Answers, asked) or Answers(asked)
    end

    -- Whether all of them answer as they did. If not, the units read only to compare are forgotten: what a plan made anew
    -- does not ask for is no part of what it read (out.pickOwned)
    local function SameAnswers(answers)
        local read = {}
        for i = 1, #answers, 2 do
            local sk = answers[i]
            if type(sk) == "string" and not PP.P.answers[sk] then
                read[#read + 1] = { sk, owned = not PP.P.owned[sk], counted = not PP.P.counted[sk] }
            end
            if Answer(sk) ~= answers[i + 1] then
                for _, r in ipairs(read) do
                    PP.P.answers[r[1]] = nil
                    if r.owned then PP.P.owned[r[1]] = nil end
                    if r.counted then PP.P.counted[r[1]] = nil end
                end
                return false
            end
        end
        return true
    end

    -- Whether two candidates of a row are alike: a new one is then the one before, and what was judged of it stays
    local function Alike(a, b, depth)
        if a == b then return true end
        if type(a) ~= "table" or type(b) ~= "table" or depth > 3 then return false end
        for k, v in pairs(a) do
            if not Alike(v, b[k], depth + 1) then return false end
        end
        for k in pairs(b) do
            if a[k] == nil then return false end
        end
        return true
    end

    -- The entry of a row of out
    function FM.PicksKept(out, row)
        local kept = FM.kept.picks
        if not kept or kept.of ~= out.crafts then
            kept = { of = out.crafts, by = {} }
            FM.kept.picks = kept
        end
        local e = kept.by[row]
        if not e then
            e = { looks = {} }
            kept.by[row] = e
        end
        return e
    end

    -- The candidate of a craft's row, or nil and why none is: make(base) makes it
    function FM.PicksCandidate(out, base, make)
        local e = FM.PicksKept(out, base)
        local rest = Rest() .. SoldBack(base.key) .. (FM.IsExcluded(base.key) and " x " or " ") .. tostring((FM.TableRarityHidden("picks", base.key)))
        if not (e.asked and e.rest == rest and SameAnswers(e.asked)) then
            FM.TimingCount(PP.P.timing, "cands")
            local c, why, asked = Noted(make, base, { base })
            if not (c and e.c and Alike(c, e.c, 1)) then e.c, e.looks = c, {} end
            e.rest, e.why, e.asked = rest, why, asked
        end
        if not e.c then return nil, e.why end
        local c = Copy(e.c)
        c.orStock, c.kept = Copy(c.orStock), e
        return c
    end

    -- What judging reads of the plan's state: the gold and what one pick may take of it, the tools and stations bought, the
    -- camp stations it could craft at (FRV-1003)
    local function State(c)
        local list = { Rest(), PP.P.perPick, PP.P.budget, PP.P.budgetLeft, PP.P.goldLeft, PP.P.goldAhead, PP.P.places, PP.P.slots, PP.P.minScore,
            tostring(PP.P.heldOnly), tostring(c.heldWhy), SoldBack(c.row.key), FM.CampState(c.row) }
        local tools = {}
        for name in pairs(PP.P.campNo or EMPTY) do tools[#tools + 1] = "no " .. name end -- (ChooseStations)
        for name in pairs(PP.P.toolsBought) do tools[#tools + 1] = name .. "=" .. tostring(PP.P.stationBuyer[name]) end
        table_sort(tools)
        return table_concat(list, " ") .. table_concat(tools, " ")
    end

    -- A pick judged before as the plan's own: counted from this plan's moment, its listings' age as of now, c its candidate
    local function Again(look, c)
        local pick = Copy(look.pick)
        for _, field in ipairs({ "since", "planAt", "goalFrom", "buysAt" }) do
            if pick[field] == look.now then pick[field] = PP.P.now end
        end
        pick.steps, pick.reasons = Copy(pick.steps), Copy(pick.reasons)
        for i, line in ipairs(pick.reasons or EMPTY) do
            if line.seen then
                local note, color = ListingNote(pick.key, line.seen)
                pick.reasons[i] = { "n", note, color, seen = line.seen }
            end
        end
        pick.cand = look.stock and c.orStock or c
        if look.stock then c.orStock.of = c end
        return pick
    end

    -- Whether a candidate is judged anew each time: no entry to keep it in, or your number, progress or a shared station counts
    local function Anew(c)
        local key = c.row.key
        return not c.kept or c.set or PP.P.stationGroup or PP.P.want[key] or PP.P.carry and PP.P.carry[key]
    end

    -- The look of a list made in this state whose items answer the same, nil for none
    local function Find(list, state)
        for _, look in ipairs(list) do
            if look.state == state and SameAnswers(look.asked) then return look end
        end
    end

    -- A candidate judged now (Evaluate): its pick, why, and the look to keep, nil for none (apart: as Noted)
    local function Judge(c, state, apart)
        local pick, why, asked = Noted(Evaluate, c, { c.row, c.orStock and c.orStock.row }, apart)
        if not asked or pick and pick.wait then return pick, why end
        local look = { state = state, asked = asked, why = why, tried = PP.P.tried, heldWhy = c.heldWhy, now = PP.P.asOf or PP.P.now,
            underMin = not pick and PP.P.underMin or nil, pick = pick, stock = pick and pick.cand ~= c, holder = PP.P.holder }
        return pick and Again(look, c), why, look
    end

    -- What a look gave, for the candidate c
    local function Given(look, c)
        PP.P.tried, c.heldWhy, PP.P.underMin, PP.P.holder = look.tried, look.heldWhy, look.underMin, look.holder
        if not look.pick then return nil, look.why end
        return Again(look, c), look.why
    end

    -- The looks of a candidate (as made, FM.PicksCandidate) in this state in all passes of a plan that can try another station
    -- (P.looks = ctx.looks, FM.PlanPass), nil for any other plan
    local function Tried(c, state)
        local all, of = PP.P.looks, c.kept.c or c.kept
        if not all then return nil end
        local by = all[of]
        if not by then
            by = {}
            all[of] = by
        end
        by[state] = by[state] or {}
        return by[state]
    end

    -- A candidate judged in the plan's state now (Evaluate), or what that gave before in the same state. c.underMin: it is no
    -- pick, and the smallest score refused it (P.underMin)
    function FM.PicksJudge(c)
        c.underMin = nil
        if Anew(c) then
            local pick, why = Evaluate(c)
            c.underMin = not pick and PP.P.underMin or nil
            return pick, why
        end
        local looks, state = c.kept.looks, State(c)
        local look, pick, why = Find(looks, state), nil, nil
        if look then
            pick, why = Given(look, c)
        else
            local tried = Tried(c, state)
            look = tried and Find(tried, state)
            if look then
                pick, why = Given(look, c)
            else
                pick, why, look = Judge(c, state)
                if look and tried then tried[#tried + 1] = look end
            end
            if look then
                table.insert(looks, 1, look)
                looks[LOOKS + 1] = nil
            end
        end
        c.underMin = not pick and PP.P.underMin or nil
        return pick, why
    end

    -- The same for every other look of a plan, kept only while it can try another station: else Evaluate
    function FM.PicksTried(c)
        if not PP.P.looks or Anew(c) then return Evaluate(c) end
        local state = State(c)
        local tried = Tried(c, state)
        local look = Apart(Find, tried, state)
        if look then return Given(look, c) end
        local pick, why
        pick, why, look = Judge(c, state, true)
        tried[#tried + 1] = look
        return pick, why
    end

    -- A new plan is made: of the picks judged only those it shows out of scope are asked for again (a light pass)
    function FM.PicksKeepLooks(picks)
        local mine = {}
        for _, p in ipairs(picks) do
            local c = p.cand and (p.cand.of or p.cand)
            if p.extra and c and c.kept then mine[c.kept] = true end
        end
        for _, e in pairs(FM.kept.picks and FM.kept.picks.by or EMPTY) do
            if not mine[e] then e.looks = {} end
        end
    end
end

-- The order of the plan (FRV-103): the score per gold the pick puts in; one that needs less than a quarter of one
-- pick's share counts as needing that quarter (a pick of 10c does not jump the queue). The share of Y picks
-- (P.rateShare): a plan planned again with fewer places (FRV-240) keeps the order's floor. The Picks formula (FRV-368,
-- P.theta over 0): score / (gold^(1 - theta) x seconds^theta), the floor on the gold part; theta 0 (Maximize PPG) is the
-- score per gold as before
local function Rate(pick)
    local gold = math_max(pick.invest or 0, RATE_FLOOR * (PP.P.rateShare or PP.P.perPick), 1)
    local theta = PP.P.theta or 0
    if theta <= 0 then return pick.score / gold end
    return pick.score / (gold ^ (1 - theta) * math_max(1, pick.secs or 1) ^ theta)
end

-- The pick that goes first (FRV-1359): best, the one with the highest rate, unless its units take longer to sell than one listing
-- (pick.slow) and the gold left does not pay for it beside the one that is best once those days count; then that one. Gold
-- that lies idle costs nothing, so with enough for both the days cost it no place. Returns its index
function FM.PicksFirst(best, cache, candidates, taken)
    if not (best and cache[best].slow) then return best end
    local first = best
    local function Slowed(i) return cache[i].rate * (cache[i].slow or 1) end
    for i, c in ipairs(candidates) do
        if cache[i] and not taken[i] and c.kind ~= "level" and Slowed(i) > Slowed(first) then first = i end
    end
    local both = (cache[best].invest or 0) + (cache[first].invest or 0)
    return first ~= best and both > PP.P.budgetLeft + 0.5 and first or best
end

-- A pick's kind as the plan log and the Type column name it
local function PlanKind(p)
    if p.kind == "stock" then return p.wait and "swait" or "stock" end
    return p.kind
end
FM.PickKind = PlanKind

-- The plan log (FRV-103): every plan's picks, so the order by score per gold and the plan can be measured against
-- what sold later (FRV-125: the listings report of tools/fm_analyze.py). R.plans, one line per pick:
-- "t,char,key,kind,batch,invest,expected,conf,rank,x,s,f,h,price,listing" (t = FM.Stamp; kind: craft (Craft and sell), wait (Craft and
-- wait), stock, swait (Stock, wait), learn, vendor, flip; batch = the units of its listing; invest and expected in
-- copper; conf in %; x = "x" for a pick outside the plan, "also good"; FRV-188 adds to it "e" for a pick whose amount
-- you set and "r" for a pick planned around your amounts (a plan with set picks in it, or made again after an edit:
-- around), "xe" and "xr" out of scope, so the formula is measured on its own choices only (FRV-404: a frozen pick is
-- "e" too, and the picks of a plan with one are "r"); FRV-135 adds ",s" to a flip:
-- its strategy, "under", "buyout" (FRV-279) or "dip"; FRV-368 adds ",f" to every line: the plan's Picks formula, "ppg",
-- "optimized" or "pph", its 11th field then empty when the pick is no flip; a line without it is of a plan before
-- 1.103, ordered by score per gold; FRV-830 adds ",2" to a pick listed for 2h, a line without it is of an 8h listing;
-- FRV-1022 adds the planned price per unit in copper and the Confidence of the listing at it in %, the 13th field then
-- empty for 8h: conf is the same, a wait's times the chance that its price comes back, or of an item you sold before the chance
-- that its units sell in the end (FRV-1359). A line without them is of a plan
-- before 1.259 or a pick frozen then, whose conf was how far its numbers could be trusted).
-- A plan with the same formula, picks,
-- kinds, batches, lengths and marks as the one its character logged last is logged again only after an hour, also in another
-- session (FRV-891: R.planLast = { [character] = { sig, at } }, an entry for its hour); lines older than 14 days go.
-- one: the line of one pick made again alone (FM.RemakePick), which never counts as the plan logged last; the same line
-- again before the next plan is not logged for an hour either (lastOne)
local lastOne = { sig = nil, at = 0 }
local function LogPlan(all, around, one)
    local r = FM.R()
    if type(r.plans) ~= "table" then r.plans = {} end
    local picks = {}
    for _, p in ipairs(all) do
        if not p.done then picks[#picks + 1] = p end -- a completed pick is none of the plan's (FRV-626)
    end
    local parts, marks = {}, {}
    for i, p in ipairs(picks) do
        marks[i] = ((p.extra or p.waits) and "x" or "") .. ((p.amountSet or p.frozen) and "e" or (around and "r" or ""))
        parts[#parts + 1] = table_concat({ p.key, PlanKind(p), tostring(math_floor(p.batch or 0)), marks[i], p.listHours == 2 and "2" or nil }, ":")
    end
    local formula = PP.P.formula or "ppg"
    local sig = formula .. "|" .. table_concat(parts, ";")
    local stamp, char = FM.Stamp(PP.P.now), FM.PlayerName()
    local function InHour(e)
        local age = type(e) == "table" and type(e.at) == "number" and PP.P.now - e.at
        return age and age >= 0 and age < PLAN_SAME_MINUTES * 60
    end
    local last = type(r.planLast) == "table" and r.planLast or {}
    local before = lastOne
    if not one then before = last[char] end
    if InHour(before) and before.sig == sig then return end
    if one then
        lastOne.sig, lastOne.at = sig, PP.P.now
    else
        lastOne.sig = nil
        for who, e in pairs(last) do
            if not InHour(e) then last[who] = nil end
        end
        last[char] = { sig = sig, at = PP.P.now }
        r.planLast = last
    end
    for i, p in ipairs(picks) do
        local fields = { stamp, char, p.key, PlanKind(p), tostring(math_floor(p.batch or 0)),
            tostring(math_floor((p.invest or 0) + 0.5)), tostring(math_floor((p.expected or 0) + 0.5)),
            tostring(Pct(p.conf or 0)), tostring(p.rank or 0), marks[i] }
        -- a flip's strategy (FRV-135): "under" (Underpriced), "buyout" (Buy-out, FRV-279) or "dip", for
        -- tools/fm_analyze.py flips (FRV-139); then the plan's formula (FRV-368)
        fields[11] = p.kind == "flip" and p.flipKind or ""
        fields[12] = formula
        if p.listHours == 2 then fields[13] = "2" end
        if p.brings and p.listAt then -- (only a pick of FRV-1022 has brings)
            fields[13], fields[14], fields[15] = fields[13] or "", tostring(math_floor(p.listAt + 0.5)), tostring(Pct(p.listConf or p.conf or 0))
        end
        r.plans[#r.plans + 1] = table_concat(fields, ",")
    end
    -- the oldest lines first: drop what is older than 14 days, then cap the count
    local oldest = math_floor((PP.P.now - FM.EPOCH) / 60) - PLAN_DAYS * 1440
    local drop = 0
    for _, line in ipairs(r.plans) do
        local minutes = Dec(line:match("^(%w+),"))
        if minutes and minutes >= oldest then break end
        drop = drop + 1
    end
    if drop > 0 then
        local keep = {}
        for i = drop + 1, #r.plans do keep[#keep + 1] = r.plans[i] end
        r.plans = keep
    end
    FM.CapList(r.plans, PLAN_MAX)
end

-- What a pick takes from the pass, applied: took = { used = AH units by item, stock = your units used as material,
-- made = spare units its crafts make, held = the units of its own item it lists, invest, tools = the tools it buys }.
-- rank: the pick's place in the plan (what it takes of your units is named in later picks' material lines); char: the
-- character whose recipe it is (FRV-12), whose own units it takes first (StockWhere, FRV-354)
local function Apply(took, key, rank, char)
    FM.PicksHolder(char) -- whose stock it takes (FRV-622)
    local SK = FM.PicksStockKey
    local before = {}
    local function Left(k)
        local left = PP.P.stockLeft[SK(k)] or StockOf(k)
        if before[SK(k)] == nil then before[SK(k)] = left end
        return left
    end
    for k, n in pairs(took.used) do PP.P.used[k] = (PP.P.used[k] or 0) + n end
    for k, n in pairs(took.stock) do PP.P.stockLeft[SK(k)] = Left(k) - n end
    for k, n in pairs(took.made) do PP.P.stockLeft[SK(k)] = Left(k) + n end
    -- what you hold of its item goes to the AH with it: no later pick uses it as material
    if took.held > 0 then PP.P.stockLeft[SK(key)] = math_max(0, Left(key) - took.held) end
    for k, was in pairs(before) do
        local n = was - (PP.P.stockLeft[k] or was)
        if n > 0 then
            PP.P.taken[k] = PP.P.taken[k] or {}
            PP.P.taken[k][#PP.P.taken[k] + 1] = { rank = rank, n = n, char = char }
        end
    end
    PP.P.budgetLeft = PP.P.budgetLeft - took.invest
    PP.P.goldLeft = PP.P.goldLeft - took.invest - took.deposit -- the deposit of its listing is paid from your gold (FRV-250)
    -- (a station by its name, a tool by its name and whose stock it joins, FRV-892: Tools)
    for _, name in ipairs(took.tools or EMPTY) do
        PP.P.toolsBought[name], PP.P.toolsBought[name .. "@" .. (PP.P.holder or "")] = true, true
    end
end

-- What a pick just judged takes from the pass (pick.took)
function FM.TrialTook(pick)
    local trial = pick.trial
    local short = trial.short or EMPTY
    local took = { used = {}, stock = {}, made = {}, invest = pick.invest or 0, deposit = pick.deposit or 0,
        held = ((pick.held or 0) > 0 and not PP.P.noStock) and pick.held or 0,
        tools = (pick.toolCost or 0) > 0 and FM.PickBrings(pick, pick.tools) or nil }
    -- the units no listing holds at your max price (FRV-381) leave the AH's listings to the picks after it
    for key, n in pairs(trial.used or EMPTY) do took.used[key] = n - (short[key] or 0) end
    for key, n in pairs(trial.stock or EMPTY) do took.stock[key] = n end
    for key, n in pairs(trial.made or EMPTY) do took.made[key] = n end
    return took
end

-- A pick joins the plan: what it takes is applied to the pass and kept on it
local function Commit(pick, rank)
    pick.took = FM.TrialTook(pick)
    Apply(pick.took, pick.key, rank, pick.char)
    -- the crafting stations it buys (FRV-407): a later pick that needs one rides on it (Tools)
    for _, name in ipairs(pick.toolsToBuy or EMPTY) do
        if PP.P.stationBuyer[name] == nil then PP.P.stationBuyer[name] = pick.key end
    end
    -- and the one it crafts from its Blueprint (FRV-454)
    for _, name in ipairs(pick.stationsMade or EMPTY) do
        if PP.P.stationBuyer[name] == nil then PP.P.stationBuyer[name] = pick.key end
    end
    -- the recipe cooldowns it casts (FRV-520): no later pick casts them
    for owner, recipe in pairs(pick.trial.cd or EMPTY) do
        if not PP.P.cooldownUsed[owner] then PP.P.cooldownUsed[owner] = { key = pick.key, recipe = recipe } end
    end
    FM.CampAdd(pick.campSecs) -- its crafting at a camp station leaves the picks after it the rest (FRV-1004)
end

-- A pick as the table keeps it: the market numbers of the row it was made from (FRV-67: On AH with yours, C/8h, C/24h:
-- the product of a craft or a recipe to learn, the item of a vendor resell or a flip), that row itself for the
-- sections its tooltip shares with the row's tab (FRV-68, ui/RowTips.lua), the kind of its candidate (from: what a set
-- pick is planned as again, FRV-188), and the pass's own tables gone
local function Finish(p)
    local c = p.cand
    local row = c and c.row
    if row then p.qty, p.own, p.sold12, p.soldWide = row.qty, row.own, row.sold12, row.soldWide end
    p.row = row or p.row
    p.from = c and c.kind or p.from
    p.trial, p.cand = nil, nil
end

-- The plan's number of picks: its rows without those out of scope, the completed ones (FRV-626) and yours that wait for their
-- crafting station (FRV-1215). Alone for a pick you
-- unfroze: its gold and Expected wait for the next plan, the number follows the rows at once (FRV-1018)
function FM.CountPicks(out)
    local n = 0
    for _, p in ipairs(out.picks or EMPTY) do
        if not (p.extra or p.waits or p.done) then n = n + 1 end
    end
    out.pickPlan = n
end

-- The plan's totals for the summary line: its picks, the gold they need, the deposits of their listings (FRV-250) and
-- the sum of their Expected; a completed pick (FRV-626) is none of them. pickFrozenNeed: the part of the gold your
-- frozen and accepted picks need (FRV-627; tools/check_saved.lua checks it). A unit one pick makes and
-- another uses counts once (FRV-722, trade/PickLinks.lua); pickLinked: the links they were summed up with. One of yours that
-- waits for its crafting station (FRV-1215) holds its gold back and brings nothing yet
local function Totals(out)
    local need, frozen, deposits, expected = 0, 0, 0, 0
    FM.LinksStale()
    local links = FM.PlanLinks(out)
    for _, p in ipairs(out.picks or EMPTY) do
        if not p.extra and not p.done then
            local own, deposit, earns = FM.LinkedTotals(p, links) -- a frozen pick what it still needs (FRV-404)
            need = need + own
            if p.frozen then frozen = frozen + own end
            deposits = deposits + deposit
            if not p.waits then expected = expected + earns end
        end
    end
    out.pickLinked = FM.LinksText(links)
    out.pickNeed, out.pickDeposits, out.pickExpected, out.pickFrozenNeed = need, deposits, expected, frozen
    FM.CountPicks(out)
end
FM.PlanTotals = Totals -- a pick taken out of the plan shown (trade/calc/)

-- The picks a pick that shares a crafting station needs (FRV-407): "Only do with Pick #2." by their numbers
function FM.PicksOnlyWith(picks)
    local rankOf = {}
    for _, p in ipairs(picks) do rankOf[p.key] = p.rank end
    for _, p in ipairs(picks) do
        local nums = {}
        for _, key in ipairs(p.stationWith or EMPTY) do nums[#nums + 1] = rankOf[key] end
        table_sort(nums)
        p.onlyWith = FM.PickOnlyWithText(nums)
    end
end

-- Camp features share one cooldown (FRV-523, trade/sources/CraftStations.lua FM.AddCampNotes): a note on your own picks of each further
-- station of the plan, and the time left on the first station's picks while it runs. A note only: amounts, order and
-- confidence stay
function FM.CampRemark(picks)
    if not FM.AddCampNotes then return end
    local ok, err = pcall(FM.AddCampNotes, picks, FM.CampCooldownLeft)
    if ok and FM.StationTimeNotes then ok, err = pcall(FM.StationTimeNotes, picks) end -- your own that take longer (FRV-1004)
    if ok then ok, err = pcall(FM.CampLaterNotes, picks) end -- those that wait for their station (FRV-1215)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- The picks of the plan shown numbered again after one left it, joined it or was made again alone (FRV-646), with what
-- reads their numbers and the plan's totals; a count set by hand is never less than the picks it has now
function FM.NumberPicks(out)
    out.pickRank, out.pickExtra = {}, {}
    FM.CampLast(out.picks)
    for i, p in ipairs(out.picks) do
        p.rank = i
        out.pickRank[p.key] = i
        if p.extra or p.waits then out.pickExtra[p.key] = true end
    end
    FM.CampRemark(out.picks)
    FM.PicksOnlyWith(out.picks)
    Totals(out)
    if type(out.pickSlots) == "number" then out.pickSlots = math_max(out.pickSlots, out.pickPlan) end
end

---------------------------------------------------------------- the smallest score out of scope (FRV-1141)
-- What a pick of the plan must bring (P.minScore: 1% of one pick's share) is more the fewer picks the plan has. A row "Also
-- good, but out of scope" needs only the least that any plan asks for, 1% of a share of the most picks (at least 2s), so one
-- big pick in the plan hides none of them. The plan's own picks are judged as before: what follows only fills that list
FM.PICK_UNDER_PLAN = "the plan earns more per time without it"

local function LeastScore() return math_min(PP.P.minScore, math_max(PP.MIN_SCORE, 0.01 * PP.P.budget / PP.MAX_PICKS)) end

-- A candidate judged (fn) with that minimum in place of the plan's; an error is the caller's
local function WithLeast(fn, c)
    local was = PP.P.minScore
    PP.P.minScore = LeastScore()
    local ok, pick, why = pcall(fn, c)
    PP.P.minScore = was
    if not ok then error(pick, 0) end
    return pick, why
end

-- A candidate judged on its own, not for the plan (a pick out of scope made again, the number "Add item to Picks..." starts
-- with, a frozen pick's own number): as the plan judges it, and with the smaller minimum where only the plan's refused it
function FM.PicksAlone(c)
    local pick, why = Evaluate(c)
    if pick or not PP.P.underMin then return pick, why end
    return WithLeast(Evaluate, c)
end

-- The first look's picks out of scope that only the plan's own minimum refused: they join first (its picks by candidate),
-- c.under = true, their note in c.drop; one that is none with the smaller minimum either keeps why (c.underWhy). Not an item
-- that has a pick already, nor a second recipe of a cooldown (FRV-521: the plan's own pick has it, else the best).
-- Groups(places, alone): the groups that buy a crafting station together, those of the plan's minimum first; KeptOut(pick):
-- why a pick is kept out of the plan, else nil. Returns the groups out of scope
function FM.PicksOutLook(candidates, first, Groups, KeptOut, Break)
    local groups, has, owners = Groups(PP.MAX_SHOWN, true), {}, {}
    for i, c in ipairs(candidates) do
        if first[i] and c.kind ~= "level" then
            has[c.row.key] = true
            local owner = c.kind == "craft" and first[i].kind ~= "stock" and FM.CooldownOwner and FM.CooldownOwner(c.row.craft)
            if owner then owners[owner] = true end
        end
    end
    for _, g in ipairs(groups) do
        for _, p in ipairs(g.picks) do has[p.key] = true end
    end
    local picks, lost, keptOut, any = {}, {}, {}, false
    local tried = PP.P.tried
    for i, c in ipairs(candidates) do
        if c.underMin and not first[i] and c.kind ~= "level" and not has[c.row.key] then
            Break()
            local ok, pick, why = pcall(WithLeast, FM.PicksJudge, c)
            if not ok then
                if geterrorhandler then geterrorhandler()(pick) end
                pick, why = nil, nil
            end
            local owner = pick and c.kind == "craft" and pick.kind ~= "stock" and FM.CooldownOwner and FM.CooldownOwner(c.row.craft)
            if not (owner and owners[owner]) then
                picks[i], c.underWhy, keptOut[i], any = pick, why, KeptOut(pick) or nil, true
            end
        end
    end
    PP.P.tried = tried
    if not any then return groups end
    FM.PicksCooldownChoice(candidates, picks, lost, keptOut)
    for i, c in ipairs(candidates) do
        local pick = picks[i]
        if pick then
            pick.rate = Rate(pick)
            first[i], c.under = pick, true
            c.drop = { why = keptOut[i] or FM.PICK_UNDER_PLAN, after = 0, gold = false }
        end
        c.underWhy = not pick and (lost[i] or c.underWhy) or nil
    end
    local was = PP.P.minScore
    PP.P.minScore = LeastScore() -- (no pcall: Groups waits for the next frame between two of its candidates)
    local more = Groups(PP.MAX_SHOWN, true)
    PP.P.minScore = was
    for _, g in ipairs(more) do
        local new = true
        for _, p in ipairs(g.picks) do new = new and not has[p.key] end
        for _, p in ipairs(new and g.picks or EMPTY) do
            local c = p.cand.of or p.cand
            c.under, c.drop = true, c.drop or { why = KeptOut(p) or FM.PICK_UNDER_PLAN, after = 0, gold = false }
        end
        if new then groups[#groups + 1] = g end
    end
    return groups
end

-- Why such an item is not shown (its tooltip on Craft, Vendor and Flip), as the list has it: one that is a pick there found
-- no row free, any other names the smaller minimum. One refused for its share of the gold keeps that reason
function FM.PicksUnderWhy(candidates, why, shown)
    for _, c in ipairs(candidates) do
        local key = c.row.key
        if c.under and not shown[key] then
            why[key] = c.keptOut or "a good candidate, but others earn more"
        elseif c.underWhy and not shown[key] and not ShareRefused(why[key]) then
            why[key] = c.underWhy
        end
    end
end

---------------------------------------------------------------- why a pick is out of scope (FRV-133)
-- A set pick out of scope (FRV-188), its note under the name (FRV-547: one line)
FM.PICK_AMOUNT_OUT = "Your amount: outside the plan's gold."
-- What out of scope means: the tooltip of the heading row "Also good, but out of scope" (FRV-547; under each such
-- pick's name until 1.150)
FM.PICK_OUT_TIP = "Judged on its own with one pick's share of the gold, as if the plan did not exist: it can take the "
    .. "place of a plan pick, not be one more."
-- The plan is greedy: each next pick is judged after the picks before it took their materials (your stock left, the
-- AH ladder they bought from), and it ends when no candidate is a pick any more, slots and gold left or not. A pick
-- "Also good, but out of scope" is judged on its own (with one pick's share of the gold, as if the plan did not
-- exist): an alternative to a plan pick, not one more. Its tooltip says why it is not in the plan.

-- The first note of a pick out of scope: why it is not in the plan, one sentence (FRV-547: the cause and at most one
-- pick by its number). drop (from Step) = { why, after = the plan picks before the step it dropped out at }: "Not in
-- the plan: after pick #10 your gold left (48s 32c) does not pay for it." Without a drop it was a pick to the end: the
-- plan's picks ranked higher by its Picks formula (they filled the places of the pass, FRV-240; the words of
-- COUNT.EARN: per gold with Maximize PPG), or they used the budget up
local function OutsideNote(p, drop, chosen)
    if not drop then
        if #chosen >= PP.P.places then
            -- (a pick of the gold left after the count's own, FRV-751, took no place from it)
            local n = math_min(#chosen, PP.P.places)
            return string_format("Not in the plan: its %s%d pick%s %s.", n < #chosen and "first " or "", n, n == 1 and " earns" or "s earn",
                COUNT.EARN[PP.P.formula] or COUNT.EARN.ppg)
        end
        if PP.P.light and PP.P.budgetLeft > 0 then -- (FRV-768) a plan that is held takes no pick more
            return "Not in the plan: there is room for it now, the next new plan can take it."
        end
        return "Not in the plan: its picks use up the budget."
    end
    local after = math_min(drop.after or 0, #chosen)
    -- (the deposit's own amount is the One listing's Deposit line)
    local why = (drop.why or "it is no pick"):gsub(" with the deposit of its listing %b()", "")
    if after < 1 then return "Not in the plan: " .. why .. "." end
    return string_format("Not in the plan: after pick #%d %s.", chosen[after].rank or after, why)
end

-- Why the plan has fewer picks than "Picks [Y]" (FRV-133): "budget" (its gold is used up, or every good candidate
-- left wants more than the share it would get), "diversity" (Crafting diversity kept a good candidate out, FRV-364),
-- "station" (each one left needs a crafting station its character cannot place now, FRV-952),
-- "earn" (the good candidates left are no pick after these, or earn less than a pick of the plan must, FRV-1141), "none"
-- (no other good candidate). nil when the plan fills its slots. why: the first reading's reasons by item, for a plan with no pick at all
local function ShortReason(candidates, taken, chosen, why)
    if #chosen >= PP.P.slots then return nil end
    if PP.P.budgetLeft <= 0 or PP.P.goldLeft <= 0 then return "budget" end
    local left, gold, kept, camp, refused, under = 0, 0, 0, 0, false, false
    for i, c in ipairs(candidates) do
        if not taken[i] and c.kind ~= "level" then
            if c.valid then
                left = left + 1
                if c.campOut and not c.campHeld then
                    camp = camp + 1
                else
                    if c.drop and c.drop.gold then gold = gold + 1 end
                    if c.keptOut then kept = kept + 1 end
                end
            else
                under = under or c.under
                refused = refused or #chosen == 0 and why and ShareRefused(why[c.row.key])
            end
        end
    end
    -- no good candidate: a plan with no pick whose candidates were refused for their share of the gold names the
    -- budget (FRV-417: a few copper leave every candidate unread, so none is good)
    if left == 0 then return refused and "budget" or under and "earn" or "none" end
    if kept > 0 then return "diversity" end
    if camp == left then return "station" end
    return gold == left - camp and "budget" or "earn"
end

-- The gold the plan counts (FRV-36): yours now, and with "Gold of all characters" (a Picks filter) also your other
-- characters' of this realm and faction as last recorded (R.goldLast through FM.Characters: /ffm forget drops one).
-- Returns the copper and the characters counted, yours first: { key, name, class, copper, t (nil = now), current }
function FM.PicksGold(all)
    local now = GetMoney and GetMoney() or 0
    if type(now) ~= "number" or FM.IsSecret(now) then now = 0 end
    local me = { key = FM.PlayerName(), copper = now, current = true }
    me.name = me.key
    local chars, total = { me }, now
    for _, c in ipairs(FM.Characters and FM.Characters() or EMPTY) do
        if c.current then
            me.name, me.class = c.name, c.class
        elseif all and type(c.gold) == "number" then
            chars[#chars + 1] = { key = c.key, name = c.name, class = c.class, copper = c.gold, t = c.goldT }
            total = total + c.gold
        end
    end
    return total, chars
end

-- The highest "[X] %" of the Picks row (FRV-95, FRV-250): 100 (your whole gold; the plan keeps the deposits of its
-- listings within it, Evaluate), 999 with "Allow a budget over your gold" (settings panel)
function FM.PicksPctMax(s)
    s = s or FM.GetSettings()
    return s.tablePicksOverGold == true and OVER_PCT_MAX or PCT_MAX
end

-- The plan's budget of this gold (FRV-95, FRV-126): X % of it ("%" checked, tableInvestPctOn, the default:
-- tableInvestPct, at most FM.PicksPctMax, an older X above it counts as the most), the amount set by hand ("[g] [s]
-- [c]" checked: tableInvestManual, tableInvestAmount in copper, which without "Allow a budget over your gold" is
-- capped at the gold, FRV-250; at 90% of it until 1.75), or both: tableInvestLogic "both" (the default) stays within
-- both budgets (the smaller one), "either" within one of them (the larger). Settings saved before FRV-126 have no
-- tableInvestPctOn: the % then counts when the amount is not checked. Returns { budget, gold, mode = "pct" | "manual"
-- | "both", pct, pctBudget, amount, manualBudget, logic (with both), capped (the amount capped and in use), cap = the
-- gold, over }
function FM.PicksBudget(gold, s)
    s = s or FM.GetSettings()
    gold = math_max(0, tonumber(gold) or 0)
    local over = s.tablePicksOverGold == true
    local b = { gold = gold, over = over, cap = gold }
    local manualOn = s.tableInvestManual == true
    local pctOn = s.tableInvestPctOn
    if pctOn == nil then pctOn = not manualOn end
    pctOn = pctOn == true or not manualOn -- one box at least
    local capped
    if pctOn then
        local pct = math_floor(tonumber(s.tableInvestPct) or PCT_MAX)
        b.pct = Clamp(pct, 1, FM.PicksPctMax(s))
        b.pctBudget = gold * b.pct / 100
    end
    if manualOn then
        local amount = math_max(0, math_floor(tonumber(s.tableInvestAmount) or 0))
        b.amount = amount
        if not over and amount > b.cap then
            b.manualBudget, capped = b.cap, true
        else
            b.manualBudget = amount
        end
    end
    if pctOn and manualOn then
        b.mode = "both"
        b.logic = s.tableInvestLogic == "either" and "either" or "both"
        local pick = b.logic == "both" and math_min or math_max
        b.budget = pick(b.pctBudget, b.manualBudget)
        b.used = b.budget == b.pctBudget and "pct" or "manual" -- which one the budget is (the % on a tie)
        b.capped = (capped and b.used == "manual") or nil
    elseif manualOn then
        b.mode, b.budget, b.capped = "manual", b.manualBudget, capped
    else
        b.mode, b.budget = "pct", b.pctBudget
    end
    return b
end

-- The budget a plan made now has: FM.PicksBudget of the gold it counts, with the characters counted (chars) and whether
-- those are all of yours (all). As of `now`, as your stock is (OwnedOf): what you paid at the AH since is gold of that plan,
-- whose picks buy those units (FRV-608: they cost their gold twice). Second value: the gold. The Craft rows are priced for
-- the crafts it pays for (FRV-1143, trade/calc/CraftRows.lua)
function FM.PlanFunds(now, s)
    local all = FM.TableFilters("picks").allGold
    local gold, chars = FM.PicksGold(all)
    local spent = FM.SpentSince and FM.SpentSince(now) or 0
    gold, chars[1].copper = gold + spent, chars[1].copper + spent
    local funds = FM.PicksBudget(gold, s)
    funds.chars, funds.all = chars, all and true or false
    return funds, gold
end

-- Handed on to the files after this one
PP.Rate, PP.LogPlan, PP.Apply, PP.Commit, PP.Finish, PP.Totals = Rate, LogPlan, Apply, Commit, Finish, Totals
PP.OutsideNote, PP.ShortReason = OutsideNote, ShortReason

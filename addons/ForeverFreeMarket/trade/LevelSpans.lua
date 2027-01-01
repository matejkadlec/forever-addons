local _, FM = ...

-- The spans of a Level up route (FRV-1338, FRV-1339): what each costs and brings, the other recipes you could craft there,
-- and the ones you chose. trade/Leveling.lua finds the route, ui/LevelUp.lua lists it, ui/LevelTicks.lua has the boxes.
--   * A span is a part of the route from one skill to another: { from, to, own = the candidate the search took (nil: you
--     chose), ticks = the candidates crafted there }, or a gap. One candidate's numbers stand on the span itself
--     (FM.LevelStretch); with more, span.shares holds each one's and the span their sums
--   * Several candidates: each crafts an equal part of what it would take alone, in whole crafts (25 among 2: 13 and 12)
--   * Options (FM.LevelOptions): the search's recipe first, then the others that can be learned where the span starts and
--     give a point up to its end, by what the mode goes by for this span alone; what the route bought or sold before counts
--   * Your choices are saved per character and profession: R.levelPicks[char][profession] = { { f = from, t = to, s = {
--     spells }, k = { item keys }, m = nil } }, until the skill is at their end. The next route keeps such a span and its end
--     (search.pins); a recipe that is no candidate now is left out of it, and the route says which (route.lost)
--   * The span you are in stays too while you craft through it: each mode's first span is saved the same way, with m = the
--     mode, and counts once the skill is past its start. It is no choice of yours: the search's recipe on it is its own

local type = type
local ipairs = ipairs
local pairs = pairs
local next = next
local tostring = tostring
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local table_sort = table.sort
local table_remove = table.remove

local EPS = 1e-6

---------------------------------------------------------------- the numbers

-- The crafts of each candidate of a list that shares the skills from one to another
function FM.LevelCrafts(list, from, to)
    if not list[2] then return { list[1].sum[to] - list[1].sum[from] } end
    local out, all, given = {}, 0, 0
    for i, c in ipairs(list) do
        all = all + (c.sum[to] - c.sum[from]) / #list
        out[i] = math_max(0, math_ceil(all - EPS) - given)
        given = given + out[i]
    end
    return out
end

-- The numbers of a stretch st ({ from, to }) crafted with candidate c in so many crafts, written onto it: { cand, key,
-- craft, crafts, materials, back, sold (units on the AH), vendorUnits, recipe (its price, the first stretch of a recipe),
-- learnUnknown, result, seconds, trip (of them, the way to who teaches it), secondsEst (an estimate), chanceFrom,
-- chanceTo }; had: the units of it the route sold on the AH before (nil: its first stretch, which pays for the recipe; not
-- when no craft is left for it there)
function FM.LevelStretch(st, c, crafts, had, vendorOnly)
    local net, back, ah = FM.LevelNet(c, crafts, vendorOnly, c.cap and c.cap - (had or 0))
    if crafts <= 0 then had = 0 end
    st.cand, st.key, st.craft, st.crafts = c, c.key, c.craft, crafts
    st.materials, st.back, st.sold = crafts * c.cost, back, ah
    st.vendorUnits = crafts * c.makes - ah
    st.disenchant = not vendorOnly and c.disenchant or nil -- they are disenchanted, at this each
    st.recipe = had and 0 or c.learnCost
    st.learnUnknown = not had and c.way.unknown or nil
    st.result = -net - st.recipe
    st.trip = not had and c.away > 0 and c.away or nil
    st.seconds, st.secondsEst = crafts * c.time + (st.trip or 0), c.timeEst
    st.chanceFrom, st.chanceTo = c.ch[st.from], c.ch[st.to - 1]
    return st
end

-- What is crafted on a span, one stretch per candidate (none on a gap)
function FM.LevelShares(span)
    return span.gap and {} or span.shares or { span }
end

local SUMS = { "crafts", "materials", "back", "sold", "vendorUnits", "recipe", "result", "seconds" }

-- The numbers of every span of a route by what is ticked on it, in the route's order (a recipe is paid for once, and its
-- units on the AH count over the whole route), and route.total = { materials, back, recipes, learn (how many recipes to
-- learn), result, seconds, secondsEst, crafts, gaps (points without a recipe), short (stretches that are too short) }
function FM.LevelSum(route)
    local total = { materials = 0, back = 0, recipes = 0, learn = 0, result = 0, seconds = 0, crafts = 0, gaps = 0,
        short = route.total and route.total.short }
    local sold = {}
    for _, span in ipairs(route.stretches) do
        if span.gap then
            total.gaps = total.gaps + span.to - span.from
        else
            local list = span.ticks
            local crafts = FM.LevelCrafts(list, span.from, span.to)
            span.shares = list[2] and {} or nil
            for i, c in ipairs(list) do
                local had = sold[c]
                local st = span.shares and { from = span.from, to = span.to } or span
                FM.LevelStretch(st, c, crafts[i], had, route.vendorOnly)
                if crafts[i] > 0 then
                    sold[c] = (had or 0) + st.sold
                    if c.learn and not had then total.learn = total.learn + 1 end
                end
                if span.shares then span.shares[i] = st end
            end
            if span.shares then
                span.cand, span.key, span.craft, span.disenchant, span.trip = nil, nil, nil, nil, nil
                span.chanceFrom, span.chanceTo, span.secondsEst, span.learnUnknown = nil, nil, nil, nil
                for _, name in ipairs(SUMS) do span[name] = 0 end
                for _, st in ipairs(span.shares) do
                    for _, name in ipairs(SUMS) do span[name] = span[name] + st[name] end
                    span.secondsEst = span.secondsEst or st.secondsEst
                    span.learnUnknown = span.learnUnknown or st.learnUnknown
                end
            end
            total.materials, total.back = total.materials + span.materials, total.back + span.back
            total.recipes, total.result = total.recipes + span.recipe, total.result + span.result
            total.crafts, total.seconds = total.crafts + span.crafts, total.seconds + span.seconds
            total.secondsEst = total.secondsEst or span.secondsEst
        end
    end
    route.total, route.optionsFor = total, nil
    return route
end

---------------------------------------------------------------- the options

-- Each span's options (span.options = { { st = its numbers (FM.LevelStretch), ticked }, ... }): so many in all, those
-- ticked always among them. mode: what orders them, the least loss (Fastest: the least time, Balanced: the loss with the
-- price of a second its route was found at, route.perSecond)
function FM.LevelOptions(route, count, mode)
    local key = tostring(count) .. tostring(mode)
    if route.optionsFor == key then return end
    route.optionsFor = key
    local perLoss, perSecond = mode == "fastest" and 0 or 1, mode == "fastest" and 1 or mode == "balanced" and route.perSecond or 0
    local sold = {}
    for _, span in ipairs(route.stretches) do
        if not span.gap then
            local from, to = span.from, span.to
            local shares, ticked, order, score, other = FM.LevelShares(span), {}, {}, {}, {}
            for _, st in ipairs(shares) do ticked[st.cand] = st end
            for _, c in ipairs(route.cands) do
                if ticked[c] or c.lo <= from and (c.ch[to - 1] or 0) > 0 then
                    local crafts, had = c.sum[to] - c.sum[from], sold[c]
                    local loss = FM.LevelNet(c, crafts, route.vendorOnly, c.cap and c.cap - (had or 0)) + (had and 0 or c.learnCost)
                    local seconds = crafts * c.time + (had and 0 or c.away)
                    score[c] = perLoss * loss + perSecond * seconds
                    other[c] = perLoss > 0 and seconds or loss
                    order[#order + 1] = c
                end
            end
            table_sort(order, function(a, b)
                if a == b then return false end
                if a == span.own or b == span.own then return a == span.own end
                if score[a] ~= score[b] then return score[a] < score[b] end
                if other[a] ~= other[b] then return other[a] < other[b] end
                return tostring(a.key) < tostring(b.key)
            end)
            local room = count - #shares
            span.options = {}
            for _, c in ipairs(order) do
                local st = ticked[c]
                if not st and room > 0 then
                    room = room - 1
                    st = FM.LevelStretch({ from = from, to = to }, c, c.sum[to] - c.sum[from], sold[c], route.vendorOnly)
                end
                if st then span.options[#span.options + 1] = { st = st, ticked = ticked[c] ~= nil } end
            end
            for _, st in ipairs(shares) do
                if st.crafts > 0 then sold[st.cand] = (sold[st.cand] or 0) + st.sold end
            end
        end
    end
end

---------------------------------------------------------------- your choices

-- The saved choices of a character's profession (p: an entry of FM.sources.profs), by their first skill; make: also when
-- there is none yet
local function Saved(p, make)
    local r = FM.R()
    if type(r) ~= "table" or type(p) ~= "table" or not p.char then return nil end
    if type(r.levelPicks) ~= "table" then
        if not make then return nil end
        r.levelPicks = {}
    end
    local of = r.levelPicks[p.char]
    if type(of) ~= "table" then
        if not make then return nil end
        of = {}
        r.levelPicks[p.char] = of
    end
    if type(of[p.name]) ~= "table" then
        if not make then return nil end
        of[p.name] = {}
    end
    return of[p.name]
end

-- Nothing chosen leaves no table behind
local function Tidy(p)
    local all = FM.R().levelPicks
    local of = all and all[p.char]
    if not of then return end
    if of[p.name] and not next(of[p.name]) then of[p.name] = nil end
    if not next(of) then all[p.char] = nil end
    if not next(all) then FM.R().levelPicks = nil end
end

-- Whether anything is chosen for that profession
function FM.LevelPicked(p)
    for _, e in ipairs(Saved(p) or {}) do
        if type(e) == "table" and not e.m then return true end
    end
    return false
end

-- The choices as the search takes them, from the character's skill to the target: pins = { { from, to, list = candidates },
-- ... } in order, and lost = { { from, to, key }, ... }, the recipes chosen that are no candidate now (they count again once
-- they are). A choice whose end the skill has reached is over and leaves the saved data. mode: whose span you are in counts,
-- its pin with own = its candidate
function FM.LevelPins(p, cands, from, target, mode)
    local pins, lost, saved = {}, {}, Saved(p)
    if not saved then return pins, lost end
    local bySpell = {}
    for _, c in ipairs(cands) do
        if c.craft.spell then bySpell[c.craft.spell] = c end
    end
    for i = #saved, 1, -1 do
        local e = saved[i]
        if type(e) ~= "table" or type(e.f) ~= "number" or type(e.t) ~= "number" or type(e.s) ~= "table" or e.t <= (p.skill or 0) then
            table_remove(saved, i)
        end
    end
    Tidy(p)
    local inside
    for _, e in ipairs(saved) do
        local a, b = math_max(e.f, from), math_min(e.t, target)
        if e.m then
            local c = e.m == mode and e.f < from and a < b and bySpell[e.s[1]]
            if c and (c.learnAt or 0) <= a and c.gray >= b then inside = { from = a, to = b, list = { c }, own = c } end
        elseif a < b then
            local list = {}
            for i, spell in ipairs(e.s) do
                local c = bySpell[spell]
                if c and (c.learnAt or 0) <= a and c.gray >= b then
                    list[#list + 1] = c
                else
                    lost[#lost + 1] = { from = a, to = b, key = type(e.k) == "table" and e.k[i] or nil }
                end
            end
            if list[1] then pins[#pins + 1] = { from = a, to = b, list = list } end
        end
    end
    -- the span you are in, unless you chose something there
    if inside and not (pins[1] and pins[1].from < inside.to) then table.insert(pins, 1, inside) end
    return pins, lost
end

-- The span a new route starts with is the one you craft through next (one you are in already stays as it was saved)
function FM.LevelKeepFirst(p, route, mode)
    local first = route.stretches[1]
    if not first or first.gap or not first.own or not first.own.craft.spell or not p.char then return end
    local saved = Saved(p, true)
    if not saved then return end
    for i = #saved, 1, -1 do
        if saved[i].m == mode then
            if saved[i].f < first.from and saved[i].t == first.to and saved[i].s[1] == first.own.craft.spell then return end
            table_remove(saved, i)
        end
    end
    saved[#saved + 1] = { f = first.from, t = first.to, s = { first.own.craft.spell }, m = mode }
end

-- The choice of a span saved, in place of every one that covers some of its skills; what the search took itself is none
local function Save(p, span)
    local saved = Saved(p, true)
    for i = #saved, 1, -1 do
        if not saved[i].m and saved[i].f < span.to and span.from < saved[i].t then table_remove(saved, i) end
    end
    if span.ticks[2] or span.ticks[1] ~= span.own then
        local e = { f = span.from, t = span.to, s = {}, k = {} }
        for i, c in ipairs(span.ticks) do e.s[i], e.k[i] = c.craft.spell, c.key end
        saved[#saved + 1] = e
        table_sort(saved, function(a, b) return a.f < b.f end)
    end
    Tidy(p)
end

-- A tick on candidate c of a route's span: on or off, or only: this one alone. One always stays. The route's numbers follow
-- at once; its other spans stay as they are until the next route. Returns whether anything changed
function FM.LevelTick(p, route, span, c, only)
    local ticks, found = {}, false
    for _, t in ipairs(span.ticks) do
        if t == c then found = true elseif not only then ticks[#ticks + 1] = t end
    end
    if only and found and not span.ticks[2] or not only and found and not ticks[1] then return false end
    if only or not found then ticks[#ticks + 1] = c end
    span.ticks = ticks
    Save(p, span)
    -- (a choice there that was not possible is replaced)
    for i = #(route.lost or {}), 1, -1 do
        if route.lost[i].from < span.to and span.from < route.lost[i].to then table_remove(route.lost, i) end
    end
    FM.LevelSum(route)
    FM.LevelRoutesDrop(route)
    return true
end

-- "Reset choices": the search's recipe on every span again; a route with a span that an earlier choice made (no own) is
-- worked out anew
function FM.LevelResetPicks(p, route)
    if not FM.LevelPicked(p) then return false end
    local saved = Saved(p)
    for i = #saved, 1, -1 do
        if not saved[i].m then table_remove(saved, i) end
    end
    Tidy(p)
    for _, span in ipairs(route and route.stretches or {}) do
        if not span.gap and not span.own then route = nil break end
    end
    if route then
        for _, span in ipairs(route.stretches) do
            if not span.gap then span.ticks = { span.own } end
        end
        route.lost = nil
        FM.LevelSum(route)
    end
    FM.LevelRoutesDrop(route)
    return true
end

local _, FM = ...

-- Linked picks (FRV-722): one pick of the plan makes (or lists from your bags) an item another pick buys at the AH as a
-- material. The two stay two picks, but the one that needs it takes those units before it buys any: Refined Deeprock Salt
-- made with the Salt Shaker goes into Devilsaur Leggings, it is not listed while the leggings buy the same salt.
--
-- trade/Picks.lua judges each pick on its own, as if it bought all its materials and listed all it makes; nothing of that
-- changes here, and no field of a pick is written (a frozen pick's saved copy stays as you froze it). What is linked is
-- worked out from the plan's picks whenever it is asked for (FM.PickLinks; the plan shown: FM.PlanLinks), so it follows
-- what you buy, craft and post: the salt you list is no salt for the leggings any more, they buy theirs again.
--
--   * who takes: a craft pick (or a recipe to learn) of the plan, in the order the plan shares its purchases: your frozen
--     and accepted picks first, then by their number. What it can take is what its plan buys at the AH less what was bought
--     for it. One that crafts the material itself takes none
--   * who gives: a craft pick, a recipe to learn or a Stock pick of the item, by the same character. First the units in your
--     bags, bank or mail (what it held when it was planned and crafted since, less what was posted), then those it still
--     makes: of a recipe with a cooldown one craft while it is ready, none while it runs. A pick that waits for a better
--     price keeps what would bring more on the AH than it saves. A hidden pick and one out of scope give nothing
--   * before those: the units of the item you crafted since the pick that needs it was planned and no pick counts as its
--     own (their maker is completed and left the plan)
--   * never more than you hold: the units picks have set aside from your stock are theirs. "Exclude stock for crafting"
--     keeps out what you held, never what a pick of the plan makes
--
-- Money (FM.PickInvest, FM.PickExpected, FM.PlanTotals): the taker's Invest is less by what those units would have cost it,
-- the giver's Expected counts them at that price instead of their sale after the AH cut, and the deposit of its listing is
-- only of what it lists. So the plan's totals count each unit once. The plan being made spends the gold saved on its other
-- picks (Settle in FM.PlanPass)

local ipairs = ipairs
local math_floor = math.floor
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local pairs = pairs
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort
local tonumber = tonumber
local tostring = tostring
local type = type

local EMPTY = {}
local AH_CUT = 0.05
local TAKES = { craft = true, wait = true, learn = true }
local GIVES = { craft = true, wait = true, learn = true, stock = true }

local function Int(n)
    return math_max(0, math_floor(tonumber(n) or 0))
end

-- The time a pick was planned: its purchases, crafts and posts count from there
local function PlannedAt(p)
    return tonumber(p.planAt) or tonumber(p.goalFrom)
end

-- The units a pick's plan buys of an item at the AH (its entry of pick.purchases), nil for none
local function Purchase(p, key)
    for _, e in ipairs(type(p.purchases) == "table" and p.purchases or EMPTY) do
        if e.key == key and (e.ah or 0) > 0 then return e end
    end
    return nil
end

-- What one of those units counts at in the pick's Invest (a pick frozen before 1.184: its "up to" price)
local function UnitPrice(e)
    if type(e.cost) == "number" and e.ah > 0 then return e.cost / e.ah end
    return tonumber(e.top) or 0
end

-- Whether a pick crafts a material of it itself
local function CraftsIt(p, key)
    local m = type(p.mats) == "table" and p.mats[key]
    return type(m) == "table" and (tonumber(m.craft) or 0) > 0
end

-- Of an item a pick needs as a material: own = the units of yours its plan set aside and those bought for it, used = the
-- units its crafts so far took
local function Needs(p, key)
    local took = type(p.took) == "table" and type(p.took.stock) == "table" and p.took.stock or EMPTY
    local stock, planned, bought = Int(took[key]), 0, 0
    for _, e in ipairs(type(p.purchases) == "table" and p.purchases or EMPTY) do
        if e.key == key then
            if (e.ah or 0) > 0 then
                planned = planned + e.ah
                bought = bought + math_min(e.ah, FM.UnitsBought(p, key))
            end
            if (e.vendor or 0) > 0 then
                planned = planned + e.vendor
                bought = bought + math_min(e.vendor, FM.UnitsBought(p, FM.VendorKey(key), true))
            end
        end
    end
    local all = stock + planned
    local made, crafted = tonumber(p.made) or 0, FM.PickProgress(p)
    local used = 0
    if all > 0 and crafted and made > 0 then
        local left = math_max(0, math_min(1, 1 - (crafted - math_max(0, tonumber(p.base) or 0)) / made))
        used = all - math_ceil(left * all - 0.001)
    end
    return stock + bought, used
end

-- The item keys this character crafted since a time
local function CraftedItems(since)
    local keys, r = {}, FM.R()
    local crafts = type(r) == "table" and type(r.crafts) == "table" and r.crafts or EMPTY
    for i = #crafts, 1, -1 do
        local t, key = tostring(crafts[i]):match("^(%d+),([^,]+),")
        t = tonumber(t)
        if t and t < since then break end
        if key then keys[key] = true end
    end
    return keys
end

-- The units of an item a giver still makes
local function ToMake(p)
    local made = tonumber(p.made) or 0
    if made <= 0 or FM.PickDone(p) then return 0 end
    local left = math_max(0, made - (FM.CraftedSince and FM.CraftedSince(p.key, PlannedAt(p), p.sure) or 0))
    local craft = type(p.row) == "table" and p.row.craft or FM.sources and FM.sources.byKey and FM.sources.byKey[p.key]
    if left > 0 and craft and FM.CraftCooldown then
        local secs, _, wait = FM.CraftCooldown(craft)
        if secs then left = (wait or 0) > 0 and 0 or math_min(left, math_max(1, tonumber(craft.makes) or 1)) end
    end
    return left
end

-- The units of an item this character has: bags, bank and mail (with "Stock of all characters" every character's); nil
-- when it is another character's pick, whose bags are only known as last read
local function Holds(key, char, allStock)
    if char ~= FM.PlayerName() or not FM.Owned then return nil end
    local n = (tonumber((FM.Owned(key))) or 0) + (FM.InMail and tonumber((FM.InMail(key))) or 0)
    if allStock and FM.OtherCharsStock then n = n + (tonumber((select(2, FM.OtherCharsStock(key)))) or 0) end
    return n
end

-- The units of an item this character crafted and the ones `char` posted since a time
local function Logged(key, at, char)
    return FM.CraftedSince and FM.CraftedSince(key, at) or 0, FM.PostedSince and FM.PostedSince(key, at, char) or 0
end

-- The links between picks (a plan's, in their order): { list = { link, ... }, into = { [pick] = its links as the taker },
-- out = { [pick] = its links as the giver } }, a link = { key, n = units, to = the pick that takes them, from = the one
-- that gives them (nil: units you crafted, no pick of the plan), price = what a unit counts at for the taker, used = of n
-- those its crafts took already, here = those waiting in your bags, bank or mail, free = of these the ones the giver did
-- not set aside to list, todo = those still to make }. A link with stock = true has no price: units of a giver (a
-- completed pick) the taker's plan counts as your stock already. held = true: the giver made none since its plan, you had
-- them. noStock, allStock: the plan's filters
function FM.PickLinks(picks, noStock, allStock)
    local links = { list = {}, into = {}, out = {} }
    local me = FM.PlayerName()
    local hidden = FM.HiddenPicks and FM.HiddenPicks() or EMPTY
    local takers, givers, makes, first = {}, {}, {}, nil
    for i, p in ipairs(type(picks) == "table" and picks or EMPTY) do
        if type(p) == "table" and type(p.key) == "string" and not p.extra and not p.hiddenNow and not hidden[p.key] and PlannedAt(p) then
            if GIVES[p.kind] and Int(p.listUnits) > 0 then givers[p.key] = p end
            if TAKES[p.kind] and type(p.purchases) == "table" and type(p.planAt) == "number" then
                takers[#takers + 1] = { p = p, i = i, frozen = p.frozen and true or false }
                first = math_min(first or p.planAt, p.planAt)
            end
            for key, m in pairs(type(p.mats) == "table" and p.mats or EMPTY) do
                if type(m) == "table" and (tonumber(m.craft) or 0) > 0 then makes[key] = true end
            end
        end
    end
    if not first then return links end
    local crafted = CraftedItems(first)
    table_sort(takers, function(a, b)
        if a.frozen ~= b.frozen then return a.frozen end
        return a.i < b.i
    end)

    -- What there is of an item: room = the units in your bags, bank and mail no pick has set aside or bought (nil: another
    -- character's, not known now), and of the giver's: here = there, gone = not there any more (a taker's crafts took them),
    -- todo = still to make, fresh = of here those it did not set aside to list, over = units posted beyond what it had;
    -- loose = the units without a giver given so far
    local pools = {}
    local function Pool(key, giver, char)
        local pool = pools[key]
        if pool then return pool end
        local room = Holds(key, char, allStock)
        for _, t in ipairs(room and takers or EMPTY) do
            if (t.p.char or me) == char and not FM.PickDone(t.p) then
                local own, used = Needs(t.p, key)
                room = room - math_max(0, own - used)
            end
        end
        pool = { room = room and math_max(0, room), here = 0, gone = 0, todo = 0, fresh = 0, over = 0, loose = 0 }
        pools[key] = pool
        if giver then
            local made, posted = Logged(key, PlannedAt(giver), char)
            local units = (not noStock and Int(giver.held) or 0) + made - posted
            pool.over = math_max(0, -units)
            units = math_max(0, units)
            pool.here = math_min(units, pool.room or units)
            pool.gone, pool.todo, pool.held = units - pool.here, ToMake(giver), made <= 0
            pool.fresh = FM.PickDone(giver) and pool.here or math_min(pool.here, math_max(0, made - posted))
            if pool.room then pool.room = pool.room - pool.here end
        end
        return pool
    end
    -- The units of an item you crafted since a taker's plan that its giver does not count (nil: no pick makes it): made for
    -- a pick that is completed and left the plan, before the giver was planned, and neither posted nor held by it
    local function Loose(p, key, giver, pool)
        if noStock or not crafted[key] or (p.char or me) ~= me then return 0 end
        local made, posted = Logged(key, p.planAt, me)
        if giver then
            local at = math_max(p.planAt, PlannedAt(giver))
            local since, listed = Logged(key, at, me)
            made, posted = made - since, posted - listed + pool.over + Int(giver.held)
        end
        return math_max(0, made - posted - pool.loose)
    end
    -- Whether pick a waits for something pick b still makes, also by way of others: b never waits for a then
    local function Waits(a, b, seen)
        for _, l in ipairs(links.into[a] or EMPTY) do
            if l.todo > 0 and l.from and not seen[l.from] then
                seen[l.from] = true
                if l.from == b or Waits(l.from, b, seen) then return true end
            end
        end
        return false
    end
    local function Add(link)
        links.list[#links.list + 1] = link
        links.into[link.to] = links.into[link.to] or {}
        table.insert(links.into[link.to], link)
        if link.from then
            links.out[link.from] = links.out[link.from] or {}
            table.insert(links.out[link.from], link)
        end
    end

    for _, t in ipairs(takers) do
        local p = t.p
        local char, done = p.char or me, FM.PickDone(p)
        for _, e in ipairs(p.purchases) do
            local key = e.key
            local short = (e.ah or 0) > 0 and key ~= p.key and not makes[key] and not hidden[key] and (givers[key] or crafted[key])
                and math_max(0, e.ah - FM.UnitsBought(p, key)) or 0 -- planned, not bought for it
            if short > 0 then
                local price = UnitPrice(e)
                local giver = givers[key]
                if giver and (giver.char or me) ~= char then giver = nil end
                local pool = Pool(key, giver, char)
                local own, used = Needs(p, key)
                local spent = math_min(short, math_max(0, used - own)) -- its crafts took them, they were not bought
                local left = done and 0 or short - spent
                -- first what you crafted for it already, then the giver's
                local loose = Loose(p, key, giver, pool)
                if loose > 0 then
                    local there = math_min(loose, pool.room or loose)
                    local link = { key = key, to = p, price = price, used = math_min(spent, loose - there), here = math_min(left, there), todo = 0 }
                    link.n, link.free = link.used + link.here, link.here
                    if link.n > 0 then
                        spent, left = spent - link.used, left - link.here
                        pool.loose = pool.loose + link.n
                        if pool.room then pool.room = pool.room - link.here end
                        Add(link)
                    end
                end
                if giver and not (giver.wait and (tonumber(giver.listAt) or 0) * (1 - AH_CUT) > price) then
                    local link = { key = key, to = p, from = giver, price = price, held = pool.held,
                        used = math_min(spent, pool.gone), here = math_min(left, pool.here) }
                    left = left - link.here
                    link.free = math_min(link.here, pool.fresh)
                    link.todo = left > 0 and pool.todo > 0 and not Waits(giver, p, {}) and math_min(left, pool.todo) or 0
                    link.n = link.used + link.here + link.todo
                    if link.n > 0 then
                        pool.gone, pool.here, pool.todo = pool.gone - link.used, pool.here - link.here, pool.todo - link.todo
                        pool.fresh = pool.fresh - link.free
                        Add(link)
                    end
                end
            end
        end
    end
    -- a giver's units that are not free any more because a pick's plan counts them as your stock: they are not listed either
    for _, t in ipairs(takers) do
        for key, n in pairs(type(t.p.took) == "table" and type(t.p.took.stock) == "table" and t.p.took.stock or EMPTY) do
            local giver = givers[key]
            if giver and giver ~= t.p and not makes[key] and (giver.char or me) == (t.p.char or me) and FM.PickDone(giver) then
                local pool = Pool(key, giver, t.p.char or me)
                local took = math_min(Int(n), pool.gone)
                if took > 0 then
                    pool.gone = pool.gone - took
                    Add({ key = key, to = t.p, from = giver, stock = true, n = took, used = 0, here = took, free = 0, todo = 0 })
                end
            end
        end
    end
    return links
end

---------------------------------------------------------------- the plan shown

local memo = {}

-- The plan shown changed: its links are worked out again
function FM.LinksStale() memo = {} end

-- The links of a plan (nil: the plan shown), worked out once a frame and whenever what they read moved
function FM.PlanLinks(trade)
    trade = trade or FM.trade
    if type(trade) ~= "table" or type(trade.picks) ~= "table" then return { list = {}, into = {}, out = {} } end
    local r = FM.R() or EMPTY
    local function Last(log) return type(log) == "table" and #log .. "|" .. tostring(log[#log]) or "" end
    local state = table_concat({ tostring(type(GetTime) == "function" and GetTime() or 0), FM.Now(), #trade.picks, trade.pickEdit or 0,
        FM.stockVersion or 0, Last(r.buys), Last(r.crafts), Last(r.posts) }, "\1")
    if memo.links and memo.trade == trade and memo.picks == trade.picks and memo.shown == FM.trade and memo.state == state then
        return memo.links
    end
    local filters = type(trade.pickInputs) == "table" and type(trade.pickInputs.tableFilters) == "table"
        and trade.pickInputs.tableFilters.picks or FM.TableFilters and FM.TableFilters("picks") or EMPTY
    memo = { links = FM.PickLinks(trade.picks, filters.noStock == true, filters.allStock == true and filters.noStock ~= true),
        trade = trade, picks = trade.picks, shown = FM.trade, state = state }
    return memo.links
end

-- The links of a pick of the plan shown: those it takes from and those it gives to (empty lists for none)
local function Of(pick, links)
    links = links or FM.PlanLinks()
    return links.into[pick] or EMPTY, links.out[pick] or EMPTY
end
FM.LinksOf = Of

-- The units of an item a pick of the plan shown takes from your other picks in place of buying them
function FM.LinkedUnits(pick, key)
    local n = 0
    for _, l in ipairs((Of(pick))) do
        if l.key == key and not l.stock then n = n + l.n end
    end
    return n
end

-- The units of its item a pick keeps for other picks of the plan shown: it does not list them
function FM.KeptUnits(pick, links)
    local _, out = Of(pick, links)
    local n = 0
    for _, l in ipairs(out) do n = n + l.n end
    return math_min(n, Int(pick.listUnits))
end

---------------------------------------------------------------- money

-- A pick's Invest: less what the units it takes from your other picks would have cost it
function FM.PickInvest(pick, links)
    local invest = tonumber(pick.invest)
    if not invest then return nil end
    for _, l in ipairs((Of(pick, links))) do
        if not l.stock then invest = invest - l.n * l.price end
    end
    return math_max(0, math_floor(invest + 0.5))
end

-- The gold a pick of the plan still needs, for the plan's totals: a frozen one what it still buys (FM.FrozenNeeds)
local function Need(pick, links)
    if not (pick.frozen and pick.frozenNeed) then return FM.PickInvest(pick, links) or 0 end
    local need = pick.frozenNeed
    for _, l in ipairs((Of(pick, links))) do
        if not l.stock then need = need - (l.n - l.used) * l.price end
    end
    return math_max(0, math_floor(need + 0.5))
end

-- The share of a pick's listing it still lists (1: it keeps nothing for other picks)
local function Listed(pick, links)
    local units = Int(pick.listUnits)
    if units <= 0 then return 1 end
    return (units - FM.KeptUnits(pick, links)) / units
end

-- A pick's Expected: the units it keeps for other picks count at what those would have paid for them, less what they cost
-- (no listing, so no share that sells and no confidence); the rest as one listing
function FM.PickExpected(pick, links)
    local expected = tonumber(pick.expected)
    if not expected then return nil end
    local _, out = Of(pick, links)
    if not out[1] then return expected end
    local units, kept = math_max(1, Int(pick.listUnits)), FM.KeptUnits(pick, links)
    local net, unit = (tonumber(pick.listAt) or 0) * (1 - AH_CUT), tonumber(pick.unitProfit) or 0
    -- what its listing brings: Expected before a recipe's or a station's price, which stays whole
    local listing = expected
    if (pick.kind == "learn" or pick.stationCost) and not pick.wait then
        local q = tonumber(pick.sellShare) or 0
        listing = (tonumber(pick.conf) or 1) * (q * units * unit - (1 - q) * (tonumber(pick.deposit) or 0))
    end
    expected = expected - listing * kept / units
    local cost = tonumber(pick.unitCost) or net - unit
    for _, l in ipairs(out) do expected = expected + l.n * ((l.stock and net or l.price) - cost) end
    return expected
end

-- What the links save of a plan's gold: at the AH, and of the deposits of its listings (a completed pick counts in neither)
function FM.LinkSaved(links)
    local gold, deposits = 0, 0
    for pick in pairs(links.into) do
        if not FM.PickDone(pick) then
            gold = gold + math_max(0, (pick.frozen and pick.frozenNeed or tonumber(pick.invest) or 0) - Need(pick, links))
        end
    end
    for pick in pairs(links.out) do
        if not FM.PickDone(pick) then deposits = deposits + (tonumber(pick.deposit) or 0) * (1 - Listed(pick, links)) end
    end
    return gold, deposits
end

-- A pick's part of its plan's totals (trade/Picks.lua Totals): the gold it needs, its deposit and its Expected
function FM.LinkedTotals(pick, links)
    return Need(pick, links), (tonumber(pick.deposit) or 0) * Listed(pick, links), FM.PickExpected(pick, links) or 0
end

-- The links as one text: the plan's totals are summed up again once it changed
function FM.LinksText(links)
    local parts = {}
    for i, l in ipairs(links.list) do
        parts[i] = string_format("%s>%s:%s=%d/%d%s", l.from and l.from.key or "", l.to.key, l.key, l.n, l.used, l.stock and "s" or "")
    end
    table_sort(parts)
    return parts[1] and table_concat(parts, " ") or nil
end

-- What you bought, crafted or posted changed the links of the plan shown: its totals follow (before they are drawn)
function FM.LinksFollow()
    local trade = FM.trade
    if type(trade) ~= "table" or type(trade.picks) ~= "table" or not FM.PlanTotals then return end
    if FM.LinksText(FM.PlanLinks(trade)) ~= trade.pickLinked then FM.PlanTotals(trade) end
end

---------------------------------------------------------------- what the row says

local function Name(key) return FM.GetName(key) end
local function Count(n) return FM.FormatCount(n) end

-- Where the units of a link come from: "you make (pick #1)", "you made", "you have (pick #3)"; one whose maker has a
-- higher number than the pick itself: "you make (pick #4, make it first)"
function FM.LinkSource(l)
    local what = l.todo > 0 and "you make" or l.held and "you have" or "you made"
    if not l.from then return what end
    local later = l.todo > 0 and (l.from.rank or 0) > (l.to.rank or 0)
    return string_format("%s (pick #%d%s)", what, l.from.rank or 0, later and ", make it first" or "")
end

-- The step of a pick that takes units from your other picks, before it buys the rest: "use 1 Refined Deeprock Salt you make
-- (pick #1)", "use 1 Refined Deeprock Salt you made, 1 you make (pick #1)"; nil for none, or once its crafts are made
function FM.PickLinkStep(pick)
    local parts, last = {}, nil
    local _, _, left = FM.PickProgress(pick)
    if left and left <= 0 then return nil end
    for _, l in ipairs((Of(pick))) do
        local n = l.n - l.used
        if n > 0 and not l.stock then
            parts[#parts + 1] = string_format("%s%s %s", Count(n), l.key == last and "" or " " .. Name(l.key), FM.LinkSource(l))
            last = l.key
        end
    end
    return parts[1] and "use " .. table_concat(parts, ", ") or nil
end

-- The list step of a pick that keeps units for other picks: "keep 1 for pick #2 (Devilsaur Leggings)" and "list 0" (step: as
-- planned, "list at 15g 11s for 8h"); nil when it lists all
function FM.PickListStep(pick, step)
    local kept = FM.KeptUnits(pick)
    if kept <= 0 or type(step) ~= "string" or not step:find("^list ") then return nil end
    local _, out = Of(pick)
    local ranks, to = {}, {}
    for _, l in ipairs(out) do
        if not to[l.to] then
            to[l.to] = true
            ranks[#ranks + 1] = l.to
        end
    end
    table_sort(ranks, function(a, b) return (a.rank or 0) < (b.rank or 0) end)
    local whom
    if #ranks == 1 then
        whom = string_format("pick #%d (%s)", ranks[1].rank or 0, Name(ranks[1].key))
    else
        for i, p in ipairs(ranks) do ranks[i] = "#" .. (p.rank or 0) end
        whom = "picks " .. table_concat(ranks, ", ", 1, #ranks - 1) .. " and " .. ranks[#ranks]
    end
    local rest = Int(pick.listUnits) - kept
    local at = rest > 0 and step:match(" (at .+ for %d+h)") or nil
    return string_format("keep %s for %s", Count(kept), whom), "list " .. (rest > 0 and Count(rest) or "0") .. (at and " " .. at or "")
end

-- The tooltip's line of such a pick: what the units it keeps count at in its Expected
function FM.PickKeepNote(pick)
    local _, out = Of(pick)
    local n, value = 0, 0
    for _, l in ipairs(out) do
        if not l.stock then n, value = n + l.n, value + l.n * l.price end
    end
    if n <= 0 then return nil end
    return string_format("The %s it keeps for your other picks count%s at the %s%s they would pay for %s on the AH, not at a sale.", Count(n),
        n == 1 and "s" or "", FM.FormatMoney(math_floor(value / n + 0.5)), n == 1 and "" or " each", n == 1 and "it" or "them")
end

-- What a frozen pick can no longer buy (pick.frozenShort, as of its last plan) less the units it takes from your other
-- picks: nil when the AH has the rest
function FM.FrozenShortNow(pick)
    local short = type(pick) == "table" and pick.frozenShort
    if type(short) ~= "table" or type(short[1]) ~= "table" then return nil end
    local list = {}
    for _, s in ipairs(short) do
        local left = (s.left or 0) - FM.LinkedUnits(pick, s.key)
        if left > (s.listed or 0) then list[#list + 1] = { key = s.key, left = left, listed = s.listed, top = s.top } end
    end
    return list[1] and list or nil
end

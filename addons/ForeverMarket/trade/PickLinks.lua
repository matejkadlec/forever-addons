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
--     for it. One that crafts the material itself takes none (the others do)
--   * what a taker's crafts took is read from the craft log (each batch names its materials), also the batches of what it
--     crafts for itself: the salt goes into the hide the leggings cure
--   * what they took and was not its own (bought or set aside for it) by then came from what was there at the time (made and
--     not posted by then): the giver's units stay charged to it, whatever else you hold; any other was yours,
--     it is not bought again either. What is not there any more for a pick that had set it aside, bought it or crafted it for
--     itself is made or bought again, until the taker is completed
--   * who gives: a craft pick, a recipe to learn or a Stock pick of the item, by the same character. First the units in your
--     bags, bank or mail (what it held when it was planned and crafted since, less what was posted), then those it still
--     makes: of a recipe with a cooldown one craft while it is ready, none while it runs. A pick that waits for a better
--     price keeps what would bring more on the AH than it saves. A hidden pick and one out of scope give nothing more
--   * before those: the units of the item you crafted since the pick that needs it was planned and no pick counts as its
--     own (their maker is completed and left the plan); none while a pick crafts the item for itself, they may be its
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

-- What a unit of one of a pick's purchases at the AH counts at in its Invest (a pick frozen before 1.185: its "up to" price)
local function UnitPrice(e)
    if type(e.cost) == "number" and e.ah > 0 then return e.cost / e.ah end
    return tonumber(e.top) or 0
end

-- Whether a giver gives its units at what they save (one that waits for a better price keeps what brings more then)
local function Gives(giver, price)
    return giver ~= nil and not (giver.wait and (tonumber(giver.listAt) or 0) * (1 - AH_CUT) > price)
end

-- Whether a pick crafts a material of it itself
local function CraftsIt(p, key)
    local m = type(p.mats) == "table" and p.mats[key]
    return type(m) == "table" and (tonumber(m.craft) or 0) > 0
end

-- Of an item a pick needs as a material: the units of yours its plan set aside, all its crafts take, and the spare units of
-- what it crafts of it itself (a recipe that makes two), which they leave over. Its plan counts these as stock too: they are
-- none of yours
local function Needs(p, key)
    local took = type(p.took) == "table" and p.took or EMPTY
    local m = type(p.mats) == "table" and type(p.mats[key]) == "table" and p.mats[key] or EMPTY
    local stock, craft = Int(type(took.stock) == "table" and took.stock[key]), Int(m.craft)
    local spare = 0
    if craft > 0 then
        local yours = math_min(stock, Int(m.stock) + Int(m.mail) + Int(m.chars))
        spare = math_min(craft, math_max(0, Int(type(took.made) == "table" and took.made[key]) - (stock - yours)))
        stock = yours
    end
    local all = craft - spare
    for _, e in ipairs(type(p.purchases) == "table" and p.purchases or EMPTY) do
        if e.key == key then all = all + Int(e.ah) + Int(e.vendor) end
    end
    return stock, stock + all, spare
end

-- The units a pick's crafts come to for its target: whole crafts (3 of a recipe that makes two are 4)
local function WholeTarget(p)
    local target, makes = tonumber(p.target) or Int(p.made), math_max(1, tonumber(p.makes) or 1)
    return math_ceil(target / makes - 0.001) * makes
end

-- The units of an item a pick had of its own: those its plan set aside, those bought for it and those it crafted for itself
-- (mine: Split). upTo: as of before then
local function Own(p, key, upTo, mine)
    local own = Needs(p, key)
    for _, e in ipairs(type(p.purchases) == "table" and p.purchases or EMPTY) do
        if e.key == key then
            -- (as of then without a purchase that waits for the server's answer now)
            if Int(e.ah) > 0 then own = own + math_min(e.ah, FM.UnitsBought(p, key, upTo and true, upTo)) end
            if Int(e.vendor) > 0 then own = own + math_min(e.vendor, FM.UnitsBought(p, FM.VendorKey(key), true, upTo)) end
        end
    end
    for _, c in ipairs(mine or EMPTY) do
        if not upTo or c.at < upTo then own = own + c.n end
    end
    return own
end

-- The batches this character crafted since a time, by item, the oldest first: { at, units, crafts, sure = the units its crafts
-- make for sure, as plans count them (Master Chef adds to these), mats = { [item] = the units they took } (nil: the line does
-- not say) }
local function CraftedItems(since, me)
    local items, sure, r = {}, {}, FM.R()
    local crafts = type(r) == "table" and type(r.crafts) == "table" and r.crafts or EMPTY
    local from = #crafts + 1
    while from > 1 and (tonumber(tostring(crafts[from - 1]):match("^(%d+),")) or since) >= since do from = from - 1 end
    for i = from, #crafts do
        local at, key, units, runs, rest = tostring(crafts[i]):match("^(%d+),([^,]+),(%d+),(%d+)(.*)$")
        local who, used = (rest or ""):match("^,([^,]*),%d*,(.*)$")
        if at and (not who or who == me) then
            if not items[key] then items[key], sure[key] = {}, FM.sources and FM.SureMakesOf and FM.SureMakesOf(key) end
            local batch = { at = tonumber(at), units = tonumber(units), crafts = tonumber(runs) }
            batch.sure = math_min(batch.units, sure[key] and batch.crafts * sure[key] or batch.units)
            for part in (used or ""):gmatch("[^/]+") do
                local mat, n = part:match("^([^:]+):(%d+)")
                if mat then
                    batch.mats = batch.mats or {}
                    batch.mats[mat] = (batch.mats[mat] or 0) + tonumber(n)
                end
            end
            table.insert(items[key], batch)
        end
    end
    return items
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

-- The units of an item this character has: bags, bank, mail and a purchase that waits for the server's answer (with "Stock
-- of all characters" every character's); nil when it is another character's pick, whose bags are only known as last read
local function Holds(key, char, allStock)
    if char ~= FM.PlayerName() or not FM.Owned then return nil end
    local n = (tonumber((FM.Owned(key))) or 0) + (FM.InMail and tonumber((FM.InMail(key))) or 0)
        + (FM.SnipeInFlight and FM.SnipeInFlight(key) or 0)
    if allStock and FM.OtherCharsStock then n = n + (tonumber((select(2, FM.OtherCharsStock(key)))) or 0) end
    return n
end

-- The units of an item this character crafted since a time and the ones `char` posted since it (before: both before then)
local function Logged(key, at, char, before)
    local made = FM.CraftedSince and FM.CraftedSince(key, at) or 0
    local posted = FM.PostedSince and FM.PostedSince(key, at, char) or 0
    if before and made > 0 then made = made - FM.CraftedSince(key, math_max(at, before)) end
    if before and posted > 0 then posted = posted - FM.PostedSince(key, math_max(at, before), char) end
    return made, posted
end

-- The links between picks (a plan's, in their order): { list = { link, ... }, into = { [pick] = its links as the taker },
-- out = { [pick] = its links as the giver } }, a link = { key, n = units, to = the pick that takes them, from = the one
-- that gives them (nil: units you crafted, no pick of the plan), price = what a unit counts at for the taker, used = of n
-- those its crafts took already, here = those waiting in your bags, bank or mail, free = of these the ones the giver did
-- not set aside to list, todo = those still to make }. A link with stock = true has no price: units of a giver (a
-- completed or half made pick) the taker's plan counts as your stock already. held = true: the giver made none since its plan, you had
-- them. yours = true: units its crafts took that neither its plan bought nor a pick made (looted, from an alt, of a pick that
-- left): nobody's to give, but it needs them no more. noStock, allStock: the plan's filters
function FM.PickLinks(picks, noStock, allStock)
    local links = { list = {}, into = {}, out = {} }
    local me = FM.PlayerName()
    local hidden = FM.HiddenPicks and FM.HiddenPicks() or EMPTY
    -- crafters: every pick that needs materials, also one that buys none; makers: those by their product; makes: the items one
    -- of them crafts for itself
    local takers, givers, crafters, makers, makes, first = {}, {}, {}, {}, {}, nil
    for i, p in ipairs(type(picks) == "table" and picks or EMPTY) do
        if type(p) == "table" and type(p.key) == "string" and not p.extra and not p.hiddenNow and not hidden[p.key] and PlannedAt(p) then
            if GIVES[p.kind] and Int(p.listUnits) > 0 then givers[p.key] = p end
            if TAKES[p.kind] then
                crafters[#crafters + 1], makers[p.key] = p, p
                first = math_min(first or PlannedAt(p), PlannedAt(p), tonumber(p.since) or PlannedAt(p))
            end
            if TAKES[p.kind] and type(p.purchases) == "table" and type(p.planAt) == "number" then
                takers[#takers + 1] = { p = p, i = i, frozen = p.frozen and true or false }
            end
            for key, m in pairs(type(p.mats) == "table" and p.mats or EMPTY) do
                if type(m) == "table" and (tonumber(m.craft) or 0) > 0 then makes[key] = true end
            end
        end
    end
    if not first then return links end
    local crafted = CraftedItems(first, me)
    table_sort(takers, function(a, b)
        if a.frozen ~= b.frozen then return a.frozen end
        return a.i < b.i
    end)

    -- Whose the batches of an item are: first its own pick's (from, to: the part of its crafts that counts for it, units of its
    -- progress), then those of the picks that craft it for themselves, each up to what its plan crafts, the older plan first.
    -- mine = { [pick] = { { at, n = units, batch }, ... } } of these, all = them in one list
    local splits = {}
    local function Each(p, key, from, to, Batch)
        local pos, since = 0, tonumber(p.since) or PlannedAt(p)
        for _, b in ipairs((p.char or me) == me and crafted[key] or EMPTY) do
            local q = b.at >= since and (p.sure and b.crafts * p.sure or b.units) or 0
            Batch(b, q > 0 and math_max(0, math_min(pos + q, to) - math_max(pos, from)) / q or 0, q)
            pos = pos + q
        end
    end
    local function Split(key, char)
        if not makes[key] or char ~= me then return EMPTY, EMPTY end
        if splits[key] then return splits[key].mine, splits[key].all end
        local mine, all, order = {}, {}, {}
        splits[key] = { mine = mine, all = all }
        for i, p in ipairs(crafters) do
            if CraftsIt(p, key) and (p.char or me) == char then
                mine[p], order[#order + 1] = {}, { p = p, i = i, at = PlannedAt(p), left = Int(p.mats[key].craft) }
            end
        end
        table_sort(order, function(a, b)
            if a.at ~= b.at then return a.at < b.at end
            return a.i < b.i
        end)
        local function Rest(b, part)
            local n = b.sure - math_floor(b.sure * part + 0.5)
            for _, o in ipairs(order) do
                local of = b.at >= o.at and math_min(n, o.left) or 0
                if of > 0 then
                    o.left, n = o.left - of, n - of
                    local c = { at = b.at, n = of, batch = b }
                    table.insert(mine[o.p], c)
                    all[#all + 1] = c
                end
            end
        end
        local maker = makers[key]
        if maker and (maker.char or me) == char then
            Each(maker, key, 0, WholeTarget(maker), Rest)
        else
            for _, b in ipairs(crafted[key] or EMPTY) do Rest(b, 0) end
        end
        return mine, all
    end
    -- What a giver had made and posted of its item since its plan, before a time (nil: so far), without what the picks that
    -- craft it for themselves made
    local function Given(pool, key, giver, char, before)
        local at = PlannedAt(giver)
        local made, posted = Logged(key, at, char, before)
        for _, c in ipairs(pool.selfMade) do
            if c.at >= at and (not before or c.at < before) then made = made - c.n end
        end
        return made, posted
    end
    -- What a character has of an item: units = the giver's, crafted or held and not posted, less those the takers' crafts
    -- took since its plan (nobody knows which of your units a craft took: one not bought for it was its maker's), used =
    -- these, start = what it held when it was planned, todo = those it still makes, over = units posted beyond what it had,
    -- loose = the units without a giver given so far, rest = those the crafts took that none of these were
    local pools = {}
    local function Pool(key, giver, char)
        local id = key .. "\1" .. char
        local pool = pools[id]
        if pool then return pool end
        pool = { units = 0, start = 0, todo = 0, over = 0, loose = 0, used = 0, rest = 0 }
        pools[id] = pool
        pool.selfMade = select(2, Split(key, char))
        if giver then
            local made, posted = Given(pool, key, giver, char)
            pool.start = not noStock and Int(giver.held) or 0
            local units = pool.start + made - posted
            pool.units, pool.over = math_max(0, units), math_max(0, -units)
            pool.todo, pool.held, pool.own = ToMake(giver), made <= 0, math_max(0, made - posted)
        end
        return pool
    end
    -- The batches whose materials a pick used, the oldest first: { at, mats, share = its part of the batch, part = of all its
    -- crafts (nil: a material it crafted itself) }: those of its product and those of what it crafted for itself. Worked out
    -- for all picks at once, item by item. What is missing of an item they craft for themselves is made again: what they still
    -- need of it, less what is there, what they still craft of it and what they still buy. So many units of these batches
    -- count as not made
    local batches, Taken = nil, nil
    local function Used(list, key, all)
        local n = 0
        for _, b in ipairs(list) do n = n + (b.mats and (b.mats[key] or 0) * b.share or all * (b.part or 0)) end
        return n
    end
    local function AllBatches()
        batches = {}
        local mine = {}
        for _, p in ipairs(crafters) do
            local list, base, made = {}, math_max(0, tonumber(p.base) or 0), tonumber(p.made) or 0
            batches[p] = list
            if made > 0 and (p.char or me) == me then
                mine[#mine + 1] = p
                if type(p.target) == "number" and type(p.since) == "number" then
                    -- (never more than its target: one whose amount you set to what is done keeps its plan's number)
                    Each(p, p.key, base, math_min(base + made, WholeTarget(p)), function(b, share, q)
                        if share > 0 then list[#list + 1] = { at = b.at, mats = b.mats, share = share, part = share * q / made } end
                    end)
                end
            end
        end
        -- (an item that goes into another they craft comes after that one: its batches took it too)
        local left = {}
        for key in pairs(makes) do
            local _, all = Split(key, me)
            if all[1] then left[key] = all end
        end
        local function Next()
            for key in pairs(left) do
                local needed = false
                for other, all in pairs(left) do
                    for _, c in ipairs(other ~= key and all or EMPTY) do needed = needed or c.batch.mats ~= nil and c.batch.mats[key] ~= nil end
                end
                if not needed then return key end
            end
            return (next(left))
        end
        local function Sort()
            for _, list in pairs(batches) do table_sort(list, function(a, b) return a.at < b.at end) end
        end
        -- What picks still buy of an item they need, as their links (below) will have it, while the picks miss units of their
        -- own (gone > 0): of the units their crafts took that were not their own, those of its giver and those beyond what is
        -- missing are not bought again; when more are missing, as many of the giver's are
        local function Buying(key, gone)
            local giver = givers[key]
            if giver and (giver.char or me) ~= me then giver = nil end
            local pool = giver and Pool(key, giver, me)
            local units, used, n, wants, taken = pool and pool.units or 0, 0, 0, {}, {}
            for _, t in ipairs(takers) do
                local p = t.p
                for _, e in ipairs((p.char or me) == me and p.purchases or EMPTY) do
                    if e.key == key then
                        local ah = Int(e.ah) > 0 and math_max(0, e.ah - FM.UnitsBought(p, key)) or 0
                        local all = Int(e.vendor) > 0 and math_max(0, e.vendor - FM.UnitsBought(p, FM.VendorKey(key), true)) or 0
                        -- (one that crafts the item too has no link for what it buys)
                        if CraftsIt(p, key) or key == p.key then all, ah = all + ah, 0 end
                        if not FM.PickDone(p) then n = n + all end
                        if ah > 0 then
                            local want = { p = p, left = ah, rest = 0, used = 0, link = Gives(giver, UnitPrice(e)) }
                            wants[#wants + 1] = want
                            for _, u in ipairs((select(2, Taken(p, key)))) do taken[#taken + 1] = { at = u.at, n = u.n, want = want, i = #taken + 1 } end
                        end
                    end
                end
            end
            table_sort(taken, function(a, b)
                if a.at ~= b.at then return a.at < b.at end
                return a.i < b.i
            end)
            local rest = 0
            for _, u in ipairs(taken) do
                local want = u.want
                local of = math_min(u.n, want.left)
                want.left = want.left - of
                if want.link and u.at >= PlannedAt(giver) then
                    local made, posted = Given(pool, key, giver, me, u.at + 1)
                    local its = math_min(of, units, math_max(0, pool.start + made - posted - used))
                    units, used, want.used, of = units - its, used + its, want.used + its, of - its
                end
                want.rest, rest = want.rest + of, rest + of
            end
            local back = math_max(0, gone - rest)
            rest = math_max(0, rest - gone)
            for _, want in ipairs(wants) do
                local yours = math_min(want.rest, rest)
                rest = rest - yours
                if not FM.PickDone(want.p) then
                    local again = math_min(want.used, back)
                    back, n = back - again, n + want.left + want.rest - yours + again
                end
            end
            return n
        end
        while next(left) do
            local key = Next()
            left[key] = nil
            Sort()
            local split = Split(key, me)
            -- (gone: the units picks have of their own that are not there; none or fewer: nothing is missing)
            local holds = Holds(key, me, allStock) or 0
            local gone = -holds
            for _, p in ipairs(crafters) do
                if (p.char or me) == me and not FM.PickDone(p) then gone = gone + Taken(p, key) end
            end
            local lost = gone > 0 and -holds - Buying(key, gone) or 0
            for _, p in ipairs(gone > 0 and mine or EMPTY) do
                if not FM.PickDone(p) then
                    local _, all = Needs(p, key)
                    lost = lost + math_max(0, all - Used(batches[p], key, all))
                    if split[p] then lost = lost - Int(p.mats[key].craft) end
                    for _, c in ipairs(split[p] or EMPTY) do lost = lost + c.n end
                end
            end
            for j = #mine, 1, -1 do -- (the last pick that crafts it makes it again)
                local p = mine[j]
                local list, crafts = batches[p], split[p] or EMPTY
                for i = #crafts, 1, -1 do
                    local c = crafts[i]
                    local n = c.n
                    if lost > 0 and not FM.PickDone(p) then
                        n = math_max(0, n - lost)
                        lost = lost - (c.n - n)
                    end
                    if n > 0 and c.batch.mats then list[#list + 1] = { at = c.at, mats = c.batch.mats, share = n / c.batch.sure } end
                end
            end
        end
        Sort()
    end
    local function Batches(p)
        if not batches then AllBatches() end
        return batches[p] or EMPTY
    end
    -- The units of an item a pick's crafts took that were not its own at the time (one bought after a craft was not in it), by
    -- batch, the oldest first: { { at = when, n = units }, ... }; before them, what its crafts left of its own units, never
    -- more than its crafts left need (what is bought after such a craft stands in for what it took). Which units a batch took
    -- is what the craft log says of it; of a line without its materials the pick's plan says it
    function Taken(p, key)
        local _, all = Needs(p, key)
        local mine = (Split(key, p.char or me))[p]
        local list, used, sum, exact = {}, 0, 0, 0
        if all <= 0 then return 0, list end
        for _, b in ipairs(Batches(p)) do
            exact = exact + Used({ b }, key, all)
            local now = math_min(all, math_floor(exact + 0.001))
            if now > used then
                used = now
                local n = used - Own(p, key, b.at + 1, mine) - sum
                if n > 0 then sum, list[#list + 1] = sum + n, { at = b.at, n = n } end
            end
        end
        return math_min(Own(p, key, nil, mine) - used + sum, all - used), list
    end
    -- What of it is there, once every taker has been given what its crafts took: room = the units in your bags, bank and
    -- mail no pick has set aside, bought or crafted for itself (nil: another character's, not known now), here = the giver's
    -- among them, fresh = of these the ones it did not set aside to list, missing = its units that are not there for a taker,
    -- gone = the units picks have set aside, bought or crafted for themselves that are not there: another pick's crafts took
    -- them, back = of these the ones that count as the giver's or as loose ones
    local function There(pool, key, giver, char)
        if pool.here then return pool end
        local room = Holds(key, char, allStock)
        for _, p in ipairs(room and crafters or EMPTY) do
            if (p.char or me) == char and not FM.PickDone(p) then
                room = room - Taken(p, key)
            end
        end
        pool.gone = room and math_max(0, -room) or 0
        pool.back = math_max(0, pool.gone - pool.rest)
        room = room and math_max(0, room)
        pool.here = math_min(pool.units, room or pool.units)
        pool.missing = pool.units - pool.here
        pool.fresh = giver and (FM.PickDone(giver) and pool.here or math_min(pool.here, math_max(0, pool.own - pool.used))) or 0
        pool.room = room and room - pool.here
        return pool
    end
    -- The units of an item you crafted since a taker's plan that its giver does not count (nil: no pick makes it): made for
    -- a pick that is completed and left the plan, before the giver was planned, and neither posted nor held by it. None
    -- while a pick crafts the item for itself (those may be that one's) or its own pick is hidden. before: those that were
    -- there then
    local function Loose(p, key, giver, pool, before)
        if noStock or makes[key] or hidden[key] or not crafted[key] or (p.char or me) ~= me then return 0 end
        local function Left(upTo)
            local made, posted = Logged(key, p.planAt, me, upTo)
            return made - posted
        end
        local till = giver and math_max(p.planAt, PlannedAt(giver)) or nil
        local n = Left(till) - (giver and pool.over + Int(giver.held) or 0)
        if before and not (till and before >= till) then n = math_min(n, Left(before)) end
        return math_max(0, n - pool.loose)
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

    -- what each taker's plan buys at the AH and was not bought for it, in their order
    local wants, taken, wanted = {}, {}, {}
    for _, t in ipairs(takers) do
        local p = t.p
        local char = p.char or me
        for _, e in ipairs(p.purchases) do
            local key = e.key
            local giver = givers[key]
            if giver and (giver.char or me) ~= char then giver = nil end
            local short = (e.ah or 0) > 0 and key ~= p.key and (giver or crafted[key] or Batches(p)[1]) and not CraftsIt(p, key)
                and math_max(0, e.ah - FM.UnitsBought(p, key)) or 0
            local took = short > 0 and select(2, Taken(p, key)) or EMPTY
            if short > 0 and (giver or crafted[key] or took[1]) then
                local price = UnitPrice(e)
                local want = { p = p, key = key, char = char, giver = giver, pool = Pool(key, giver, char), left = short, rest = 0,
                    loose = { key = key, to = p, price = price, used = 0, here = 0, free = 0, todo = 0 } }
                if Gives(giver, price) then
                    want.link = { key = key, to = p, from = giver, price = price, held = want.pool.held, used = 0, here = 0, free = 0, todo = 0 }
                end
                wants[#wants + 1] = want
                wanted[p] = wanted[p] or {}
                wanted[p][key] = true
                for _, u in ipairs(took) do
                    u.want, u.i = want, #taken + 1
                    taken[u.i] = u
                end
            end
        end
    end
    -- first what the crafts so far took, the oldest craft first, each of what was there then (made, not posted and not used
    -- by then): what you crafted without a giver, the giver's (its plan counted them as of when it was made), the rest was
    -- nobody's
    table_sort(taken, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.i < b.i
    end)
    for _, u in ipairs(taken) do
        local want, pool, before = u.want, u.want.pool, u.at + 1
        local n = math_min(u.n, want.left)
        want.left = want.left - n
        local of = math_min(n, Loose(want.p, want.key, want.giver, pool, before))
        want.loose.used, pool.loose, n = want.loose.used + of, pool.loose + of, n - of
        if want.link and u.at >= PlannedAt(want.giver) then
            local made, posted = Given(pool, want.key, want.giver, want.char, before)
            of = math_min(n, pool.units, math_max(0, pool.start + made - posted - pool.used))
            want.link.used, pool.units, pool.used, n = want.link.used + of, pool.units - of, pool.used + of, n - of
        end
        want.rest, pool.rest = want.rest + n, pool.rest + n
    end
    for _, want in ipairs(wants) do
        if FM.PickDone(want.p) then want.left = 0 end
    end
    -- then what is there, first what you crafted for it already, and what its giver still makes
    for _, want in ipairs(wants) do
        local pool, loose, link = There(want.pool, want.key, want.giver, want.char), want.loose, want.link
        -- what its crafts took of nobody's: not to be bought again, unless it was bought, set aside or crafted for another
        -- pick: that one needs it again
        local yours = math_min(want.rest, math_max(0, pool.rest - pool.gone))
        pool.rest = pool.rest - yours
        -- (one of those is bought again: a unit you make does as well)
        if not FM.PickDone(want.p) then
            want.left = want.left + want.rest - yours
            for _, l in ipairs({ link or loose, link and loose }) do
                local back = math_min(l.used, pool.back)
                l.used, pool.back, want.left = l.used - back, pool.back - back, want.left + back
                if l == loose then pool.loose = pool.loose - back else pool.missing = pool.missing + back end
            end
        end
        if yours > 0 then
            Add({ key = want.key, to = want.p, price = loose.price, yours = true, n = yours, used = yours, here = 0, free = 0, todo = 0 })
        end
        local free = Loose(want.p, want.key, want.giver, pool)
        loose.here = math_min(want.left, free, pool.room or free)
        loose.n, loose.free = loose.used + loose.here, loose.here
        pool.loose, want.left = pool.loose + loose.here, want.left - loose.here
        if pool.room then pool.room = pool.room - loose.here end
        if loose.n > 0 then Add(loose) end
        if link then
            link.here = math_min(want.left, pool.here)
            want.left = want.left - link.here
            link.free = math_min(link.here, pool.fresh)
            link.todo = want.left > 0 and pool.todo > 0 and not Waits(want.giver, want.p, {}) and math_min(want.left, pool.todo) or 0
            link.n = link.used + link.here + link.todo
            pool.here, pool.todo, pool.fresh = pool.here - link.here, pool.todo - link.todo, pool.fresh - link.free
            if link.n > 0 then Add(link) end
        end
    end
    -- a giver's units that are not free any more: a pick's plan counts them as your stock (one that buys nothing too), or a
    -- completed pick's crafts took them in place of those it was to craft itself or buy from a vendor. They are not listed
    for _, p in ipairs(crafters) do
        local char = p.char or me
        for key, giver in pairs(givers) do
            local n, all = Needs(p, key)
            if all > 0 and giver ~= p and (giver.char or me) == char then
                local pool = There(Pool(key, giver, char), key, giver, char)
                if not (wanted[p] and wanted[p][key]) and FM.PickDone(p) then
                    for _, u in ipairs((select(2, Taken(p, key)))) do n = n + u.n end
                end
                local took = math_min(n, pool.missing)
                if took > 0 then
                    pool.missing = pool.missing - took
                    Add({ key = key, to = p, from = giver, stock = true, n = took, used = 0, here = took, free = 0, todo = 0 })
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

-- The units of an item a pick of the plan shown takes from your other picks in place of buying them, and those of yours
-- its crafts took (made: without these)
function FM.LinkedUnits(pick, key, made)
    local n = 0
    for _, l in ipairs((Of(pick))) do
        if l.key == key and not l.stock and not (made and l.yours) then n = n + l.n end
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

-- Of what a frozen pick still had to buy of an item at its last plan (FM.FrozenNeeds), the units your other picks give it:
-- all it takes from them but those its crafts had taken by then (pick.frozenSpent), and what such a unit counts at
local function GivenSince(pick, key, links)
    local n, price = 0, 0
    for _, l in ipairs((Of(pick, links))) do
        if l.key == key and not l.stock then n, price = n + l.n, l.price end
    end
    return math_max(0, n - Int(type(pick.frozenSpent) == "table" and pick.frozenSpent[key])), price
end

-- The gold a pick of the plan still needs, for the plan's totals: a frozen one what it still buys (FM.FrozenNeeds)
local function Need(pick, links)
    if not (pick.frozen and pick.frozenNeed) then return FM.PickInvest(pick, links) or 0 end
    local need, seen = pick.frozenNeed, {}
    for _, l in ipairs((Of(pick, links))) do
        if not seen[l.key] then
            seen[l.key] = true
            local n, price = GivenSince(pick, l.key, links)
            need = need - n * price
        end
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
-- higher number than the pick itself: "you make (pick #4, make it first)"; "of yours" for what its crafts took of nobody's
function FM.LinkSource(l)
    if l.yours then return "of yours" end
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
        local left = (s.left or 0) - GivenSince(pick, s.key)
        if left > (s.listed or 0) then list[#list + 1] = { key = s.key, left = left, listed = s.listed, top = s.top } end
    end
    return list[1] and list or nil
end

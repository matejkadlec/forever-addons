local _, FM = ...

-- What the items you hold from the AH cost you (FRV-106), for the Profit tab (trade/Performance.lua) and what you
-- hold (scan/worth/). Until 1.37 the tab counted the bought units you held at the usual AH price and knew nothing
-- of your crafts: the materials a craft used up left what you held (a loss on the day you crafted) and the sale of
-- its product counted in full (a gain on the day it sold). Now every unit counts at what it cost you, and a craft
-- moves the cost of its materials into its product:
--   * a purchase (R.buys, or a won auction's mail) is a lot of its units at its price
--   * a craft (R.crafts, trade/Crafts.lua) takes its materials from their lots, the oldest first, and makes a lot of
--     its product at what they cost. The units of a material beyond your lots (skinned, looted, from a vendor: the
--     craft line says how many you held) cost nothing here and are used first, as the craft log counts them
--   * a sale (a seller mail, when you read it: the tab books its money then) takes the oldest units of its item's
--     lots. Units no lot covers cost nothing (loot), unless you craft the item (FM.MadeRecipe): then that craft was
--     not recorded (before the craft log of 1.21, or one it missed: in the maintainer's data of 2026-11-22 it held
--     no craft of five recipes ForeverArtisan had counted) and its materials leave their lots now, by its recipe
--   * own gear (FRV-93) has no lot: FM.PerfIntake leaves its units out
--   * a sale to a vendor (FRV-469, scan/Vendor.lua) takes the oldest units of its item's lots like an AH sale (book
--     .vendorSold = the units the lots covered, .vendorSaleCost = what they cost); units no lot covers (loot) count
--     nothing. A purchase from a vendor is a lot of its own, outside what you hold (vendor lots): an AH sale takes the
--     units its AH lots do not cover from them, the oldest first, at the vendor's price (book.vendorCost)
-- So buying, crafting and posting move nothing, and a sale moves the Realized result by its money less what its units
-- cost. The deposits of your posts count while their auctions can still sell: FM.PostDeposit at the post, less the
-- share of every sale's mail (when it is read: its money brings the deposit back), the rest gone when the auction
-- ends.
--
-- What the logs cannot see: bought units that left without a sale or a recorded craft (a pattern you learned, a bag
-- you use, food you ate, a craft nobody recorded whose product never sold on the AH). The first reading of what you
-- really hold (R.heldBase, scan/worth/) tells: lot units it did not find (FM.LotsHeld: neither held nor in a
-- product of an unrecorded craft) are gone, and count as gone from the moment they were bought or made, so they
-- were never held and the days before that reading are not left with items you no longer have.
--
-- FM.BasisBook(r, char, intake) -> { lots = { [key] = { { qty, unit, t }, ... } } oldest first: what the logs say
--   you hold now; HeldAt(t) = the cost of all lots plus the deposits still out before t; cost = { [sale] = what its
--   units cost } keyed by the invoices of intake; Recipe(key) = the recipe of an item you craft, per unit };
--   char = nil: all your characters together. Without intake (scan/worth/) the book of the logs as they are,
--   kept until one of them changes
--
-- The fates of the units (1.130, FRV-467, FM.UnitFates): the same replay with your posts in it, for the Profit tab's
-- "Ignore non-profit purchases" (trade/Performance.lua FM.OwnUse). Every lot then knows which purchases its units come
-- from (a craft's product carries its materials' purchases) and how many of them were listed: a post lists the units
-- that came back unsold first (an expired or cancelled auction), then the newest units not listed yet (you list what
-- you just bought or made), a sale takes the listed units first, of any lot (a sale without a logged post lists them
-- too), a craft the units not listed first, of any lot (the listed ones are on the AH). A purchase's unit that was
-- listed or sold, or is a material of a product that was, is traded, for good

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local math_floor = math.floor
local math_min = math.min
local math_max = math.max
local table_sort = table.sort
local table_remove = table.remove

local POST_HOURS = { [1] = 2, [2] = 8, [3] = 24 } -- posts store the duration index
local MAIL_LATE = 2 * 3600 -- a sale's mail goes out up to this long after its auction's end
local TINY = 1e-6 -- units below this are none (recipes of several units per craft take fractions)

-- Takes n units off the lots, the oldest first. Returns what they cost and how many there were. o (optional):
-- o.piece(lot, q) sees each piece taken; with the fates (FM.UnitFates) the lots carry parts = { [purchase] = its
-- units in the lot } and listed = how many of the lot's units were listed, and o.each(lot, purchase, units, free) gets
-- each purchase's units taken and of them those that were not listed (free). With the fates, o.listedFirst (a sale)
-- takes the listed units of every lot first, the newest first (a post lists the newest units); any other take (a
-- craft, the units a reading no longer found) takes the units not listed of every lot first, the oldest first: the
-- listed ones are on the AH, sold or on their way back, and a reading counts them (FM.OwnUse)
local function TakeOldest(list, n, o)
    local cost, left = 0, n
    -- with the fates: q units off list[i], fromListed of them listed
    local function Take(i, q, fromListed)
        local lot = list[i]
        cost = cost + q * lot.unit
        if o.piece then o.piece(lot, q) end
        local share, free = q / lot.qty, (q - fromListed) / q
        for p, units in pairs(lot.parts) do
            local u = units * share
            lot.parts[p] = units - u
            if o.each then o.each(lot, p, u, u * free) end
        end
        lot.listed, lot.qty, left = lot.listed - fromListed, lot.qty - q, left - q
        if lot.qty <= TINY then table_remove(list, i) end
    end
    -- the lots of the book without fates have no parts: theirs is the oldest first alone
    if o and list and o.listedFirst then
        for i = #list, 1, -1 do
            if left <= TINY then break end
            local q = list[i].parts and math_min(list[i].listed, left) or 0
            if q > TINY then Take(i, q, q) end
        end
    elseif o and list then
        local i = 1
        while list[i] and left > TINY do
            local lot = list[i]
            local q = lot.parts and math_min(lot.qty - lot.listed, left) or 0
            if q > TINY then Take(i, q, 0) end
            if list[i] == lot then i = i + 1 end
        end
    end
    -- what is left: the oldest first (with the fates the other kind of units, the passes above took theirs)
    while list and list[1] and left > TINY do
        local lot = list[1]
        local q = math_min(lot.qty, left)
        cost = cost + q * lot.unit
        if o then
            if o.piece then o.piece(lot, q) end
            if lot.parts then
                local listed = lot.listed or 0
                local fromListed = o.listedFirst and math_min(listed, q) or math_max(0, q - (lot.qty - listed))
                local share, free = q / lot.qty, (q - fromListed) / q
                for p, units in pairs(lot.parts) do
                    local u = units * share
                    lot.parts[p] = units - u
                    if o.each then o.each(lot, p, u, u * free) end
                end
                lot.listed = listed - fromListed
            end
        end
        lot.qty = lot.qty - q
        left = left - q
        if lot.qty <= TINY then table_remove(list, 1) end
    end
    return cost, n - left
end
FM.LotTake = TakeOldest

local function Units(list)
    local n = 0
    for _, lot in ipairs(list or {}) do n = n + lot.qty end
    return n
end
FM.LotUnits = Units

-- What the newest n units of the lots cost (the units you still hold are your newest, as the craft log takes them)
function FM.LotCost(list, n)
    local cost, left = 0, n
    for i = #(list or {}), 1, -1 do
        if left <= TINY then break end
        local q = math_min(list[i].qty, left)
        cost = cost + q * list[i].unit
        left = left - q
    end
    return cost
end

-- What you hold, set against your lots: held = { [key] = units } (bags, bank, mail, auctions).
--   * of every item with lots, the units you hold (at most the lots' units) count at what the newest lots cost
--   * units of an item you craft (Recipe(key)) beyond its lots were made in a craft nobody recorded: its materials
--     left your bags but not their lots, so what the missing material units (the oldest of their lots) cost counts
--     for those units, at most what is missing, until the sale's mail takes the materials out of their lots
-- Returns the sum, the items { key, units = counted, have, lots, value, made = an unrecorded craft } and
-- gone = { [key] = lot units neither held nor in such a product }
function FM.LotsHeld(lots, Recipe, held)
    local sum, items, spare = 0, {}, {}
    for key, list in pairs(lots) do
        local lotUnits = Units(list)
        local have = math_min(lotUnits, held[key] or 0)
        if have > 0 then
            local value = FM.LotCost(list, have)
            sum = sum + value
            items[#items + 1] = { key = key, units = have, have = held[key], lots = lotUnits, value = value }
        end
        if lotUnits - have > TINY then
            spare[key] = { units = lotUnits - have, cost = FM.LotCost(list, lotUnits) - FM.LotCost(list, have) }
        end
    end
    local keys = {}
    for key, n in pairs(held) do
        if n > Units(lots[key]) then keys[#keys + 1] = key end
    end
    table_sort(keys)
    for _, key in ipairs(keys) do
        local recipe = Recipe and Recipe(key)
        local lotUnits = recipe and Units(lots[key])
        local value = 0
        for _, m in ipairs(recipe or {}) do
            local e = spare[m.key]
            if e and e.units > TINY then
                local take = math_min(e.units, m.n * (held[key] - lotUnits))
                local cost = e.cost * take / e.units
                e.units, e.cost = e.units - take, e.cost - cost
                value = value + cost
            end
        end
        if value > 0 then
            sum = sum + value
            items[#items + 1] = { key = key, units = held[key] - lotUnits, have = held[key], lots = lotUnits, value = value,
                made = true }
        end
    end
    local gone = {}
    for key, e in pairs(spare) do
        if e.units > TINY then gone[key] = e.units end
    end
    return sum, items, gone
end

-- The first reading of what a character (id "*": all of them together) really held: R.heldBase[id] =
-- "t|key=units;..." (scan/worth/ writes it once per rule, R.heldRule) -> t, { [key] = units }; nil without one
function FM.HeldBase(r, id)
    -- one taken under another rule of what a reading counts is not this one's (scan/worth/ takes it again)
    if r.heldRule ~= FM.HELD_RULE then return nil end
    local text = type(r.heldBase) == "table" and r.heldBase[id]
    if type(text) ~= "string" then return nil end
    local stamp, list = text:match("^(%w+)|(.*)$")
    local t = stamp and FM.Unstamp(stamp)
    if not t then return nil end
    local units = {}
    for key, n in list:gmatch("([^=;]+)=(%w+)") do units[key] = FM.Dec(n) end
    return t, units
end

-- { t, change } points -> sorted, with running sums in [3]
local function Summed(points)
    table_sort(points, function(a, b)
        if a[1] ~= b[1] then return a[1] < b[1] end
        return a[4] < b[4]
    end)
    local sum = 0
    for _, p in ipairs(points) do
        sum = sum + p[2]
        p[3] = sum
    end
    return points
end

-- The sum of the points before t (sorted, summed)
local function Before(points, t)
    local lo, hi, found = 1, #points, nil
    while lo <= hi do
        local mid = math_floor((lo + hi) / 2)
        if points[mid][1] < t then
            found = points[mid]
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    return found and found[3] or 0
end

-- The recipe of an item you are known to craft, per unit made: { { key, n }, ... }, or nil. Known = a line of the
-- craft log (logged[key], its first one's materials), else a learned recipe that ForeverArtisan saw you craft (its
-- own count, trade/sources/: a learned recipe alone does not say that you make the item, e.g. Heavy Leather
-- from Medium Leather for a skinner who sells what he skins). The logged-in character's recipes only, as before 1.99:
-- another character's (FRV-12, sources.byKey) would count your materials as used for what only it crafts. A character
-- without professions has no byChar entry and so no recipe (FRV-354), the rule of Calc's passCrafts
local function OwnCrafts(sources)
    return sources.byChar and (sources.byChar[sources.me] or {}) or sources.byKey
end

local function MadeRecipe(key, logged)
    if logged and logged[key] then return logged[key] end
    local sources = FM.sources or (FM.Sources and FM.Sources())
    local own = sources and OwnCrafts(sources)
    local craft = own and own[key]
    if not (craft and craft.learned and (craft.made or 0) > 0) then return nil end
    local recipe = {}
    for i, g in ipairs(craft.reagents or {}) do recipe[i] = { key = g.key, n = (g.n or 1) / (craft.makes or 1) } end
    return recipe
end

-- The first recipe of every product in the craft log (of char, or of every character): materials per unit made. A
-- line with fewer units than crafts is short (until 1.142 units that left the bags while the batch ran were taken off
-- it, FRV-507: Wild Leather Shoulders of 2026-12-05, 2 units of 5 crafts, gave 2.5 times the recipe): the product's
-- first line that is not short is its recipe, the short one only when it has no other
local function LoggedRecipes(r, char, pause)
    local recipes, short = {}, {}
    for _, line in ipairs(type(r.crafts) == "table" and r.crafts or {}) do
        if pause and pause() then break end
        local c = FM.ParseCraft and FM.ParseCraft(line)
        if c and (char == nil or c.char == char) and (not recipes[c.key] or short[c.key]) and c.units > 0
            and #c.mats > 0 then
            local isShort = c.units < c.crafts
            if not recipes[c.key] or not isShort then
                local recipe = {}
                for i, m in ipairs(c.mats) do recipe[i] = { key = m.key, n = m.units / c.units } end
                recipes[c.key], short[c.key] = recipe, isShort or nil
            end
        end
    end
    return recipes
end
FM.LoggedRecipes = LoggedRecipes -- for the tests (tests/foreverfreemarket/crafts_test.lua)

-- track (FM.UnitFates, FRV-467): the lots carry the purchases their units come from and how many were listed; a
-- post lists the newest units not listed yet (you list what you just bought or made), and an auction that comes back
-- unsold (an expired mail, a cancel) lists them no longer: the next post lists those first, not a newer purchase of
-- the item; units that leave without a sale (the first reading did not find them, a craft that made nothing)
-- go to their purchase's fates = { { units, from, to, key, exact }, ... } (units not listed; from = when their lot
-- came, to = when they were gone at the latest; exact: a known time, not an estimate); track.arrivals[key] = the times lots of the item came, oldest first
-- stops (FM.LotsOverTime, FRV-473): { times = { t, ... } oldest first, fn(t, lots) } sees the lots as they are at each
-- of the times (the events before it done), in their order
-- pause (FM.BasisBookAhead, FRV-1217): called between two entries, where the work may wait for the next frame; true says
-- that a log changed meanwhile: the replay is given up (nil)
local function Replay(r, char, intake, track, stops, pause)
    local nameKeys = intake.nameKeys
    local lots = {}
    local costs, deposits = {}, {}
    local function Change(points, t, delta)
        if delta ~= 0 then points[#points + 1] = { t, delta, 0, #points } end
    end
    local function Lot(key, qty, unit, t, parts, raw)
        if qty <= TINY then return end
        local list = lots[key]
        if not list then
            list = {}
            lots[key] = list
        end
        local lot = { qty = qty, unit = unit, t = t }
        if track then
            -- raw: the purchase whose own lot it is
            -- back: units that came back unsold and were not listed again
            lot.parts, lot.listed, lot.back, lot.key, lot.raw = parts or {}, 0, 0, key, raw
            local arrivals = track.arrivals[key]
            if not arrivals then
                arrivals = {}
                track.arrivals[key] = arrivals
            end
            arrivals[#arrivals + 1] = t
        end
        list[#list + 1] = lot
    end
    -- units that left without a sale: those not listed are the purchase's fate, gone by to at the latest
    local function Gone(lot, p, _, free, to)
        if free > TINY then
            p.fates = p.fates or {}
            p.fates[#p.fates + 1] = { units = free, from = lot.t, to = to, key = lot.key, exact = true }
        end
    end
    -- a sale lists the units it takes that no logged post listed
    local saleTake = track and { listedFirst = true, each = function(_, p, _, free) p.traded = (p.traded or 0) + free end }
    local madeTake = track and { each = saleTake.each }

    -- everything in time order; within one moment purchases, then crafts, then posts and returns (the fates only),
    -- then sales, each in its log's order
    local events = {}
    local function Push(t, rank, kind, data)
        events[#events + 1] = { t = t, rank = rank, n = #events, kind = kind, data = data }
    end
    for _, b in ipairs(intake.buys) do
        if b.qty > 0 then Push(b.t, 1, "buy", b) end
    end
    -- vendors (FRV-469): a purchase before anything else of its moment, a sale with the AH's
    local vendor = intake.vendor or { sales = {}, buys = {} }
    for _, v in ipairs(vendor.buys) do Push(v.t, 1, "vbuy", v) end
    for _, v in ipairs(vendor.sales) do Push(v.t, 3, "vsale", v) end
    local sales = {}
    for _, inv in ipairs(intake.invoices) do
        if inv.won then
            -- an item no saved name tells (inv.key, FM.MailKey) is never seen in your bags: no lot
            if inv.key then Push(inv.t, 1, "won", inv) end
        elseif inv.kind == "seller" then
            Push(inv.t, 3, "sale", inv)
            sales[#sales + 1] = inv
        end
    end
    -- the crafts of the character (all of them together: of every character)
    local logged = LoggedRecipes(r, char, pause)
    for _, line in ipairs(type(r.crafts) == "table" and r.crafts or {}) do
        if pause and pause() then return nil end
        local c = FM.ParseCraft and FM.ParseCraft(line)
        if c and (char == nil or c.char == char) and c.t >= intake.cover then Push(c.t, 2, "craft", c) end
    end
    if track then
        -- a post's time is its minute (FM.Stamp), a purchase's and a craft's their second: a post goes after those of
        -- its own minute, so the units bought or made just before it are the ones it lists
        for _, byKey in pairs(intake.posts) do
            for key, list in pairs(byKey) do
                for _, post in ipairs(list) do Push(post.t + 59, 2.5, "post", { key = key, qty = post.qty }) end
            end
        end
        -- auctions that came back unsold: an expired mail ("Light Leather (20)") and a cancel (ocancel, its key and
        -- units; a cancelled auction's mail is rarely logged). At a neutral Auction House (FRV-896) the cancels alone:
        -- the mails are your faction's bucket's
        for i, ledger in ipairs(FM.Ledgers(r)) do
            for line in FM.AllEvents(ledger) do
                local f = FM.Split(line, ",")
                local t = f[3] and (f[3] == "ocancel" or f[3] == "mexpired" and i == 1)
                    and (char == nil and FM.LedgerHas(ledger, f[2]) or f[2] == char) and FM.Unstamp(f[1])
                if t and t >= intake.cover and f[4] then
                    local key, qty
                    if f[3] == "ocancel" then
                        key, qty = f[4], FM.Dec(f[5] or "")
                    else
                        local name, count = f[4]:match("^(.-) %((%d+)%)$")
                        key, qty = FM.MailKey(nameKeys, name or f[4]), tonumber(count) or 1
                    end
                    if key and qty and qty > 0 then Push(t + 59, 2.6, "back", { key = key, qty = qty }) end
                end
            end
        end
    end
    table_sort(events, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.n < b.n
    end)

    -- n units of an item you craft that no lot covers: their craft was not recorded, its materials leave their
    -- lots now (a material you craft as well, e.g. a cured hide, the same way, a few levels deep at most)
    local function Unrecorded(key, n, depth)
        local recipe = depth <= 3 and MadeRecipe(key, logged)
        local moved = 0
        for _, m in ipairs(recipe or {}) do
            local need = m.n * n
            local took, got = TakeOldest(lots[m.key], need, madeTake)
            moved = moved + took
            if need - got > TINY then moved = moved + Unrecorded(m.key, need - got, depth + 1) end
        end
        return moved
    end

    -- the first reading of what you really held: the lot units it did not find are gone, from when they were
    -- bought or made (see the top)
    local baseT, baseUnits = FM.HeldBase(r, char or "*")
    local function Base()
        local _, _, gone = FM.LotsHeld(lots, function(key) return MadeRecipe(key, logged) end, baseUnits)
        local at = baseT
        -- the fates: the units not listed go first (the reading counts your auctions and their sales on the way; that
        -- of all your characters only the logged-in one's sales, R.heldBase is kept as it was read)
        local o = { piece = function(lot, q) Change(costs, lot.t, -q * lot.unit) end }
        if track then o.each = function(lot, p, u, free) Gone(lot, p, u, free, at) end end
        for key, n in pairs(gone) do TakeOldest(lots[key], n, o) end
        baseT = nil
    end

    -- the stops before the moment upto: the first reading's gone units leave before a stop after it
    local stop = 1
    local function Stops(upto)
        while stops and stops.times[stop] and stops.times[stop] < upto do
            if baseT and stops.times[stop] > baseT then Base() end
            stops.fn(stops.times[stop], lots)
            stop = stop + 1
        end
    end

    local cost = {}
    local vlots = {} -- key -> the vendor purchases' lots (FRV-469), oldest first
    local vendorSold, vendorSaleCost, vendorCost = {}, {}, {}
    for _, e in ipairs(events) do
        if pause and pause() then return nil end
        Stops(e.t)
        if baseT and e.t > baseT then Base() end
        local d = e.data
        if e.kind == "buy" then
            Lot(d.key, d.qty, d.total / d.qty, e.t, track and { [d] = d.qty }, d)
            Change(costs, e.t, d.total)
        elseif e.kind == "won" then
            Lot(d.key, d.qty, d.money / d.qty, e.t, track and { [d] = d.qty }, d)
            Change(costs, e.t, d.money)
        elseif e.kind == "craft" then
            local moved = 0
            -- the fates: the purchases the materials carry go into the product
            local into = track and {}
            local o = track and { each = function(_, p, u) into[p] = (into[p] or 0) + u end }
            for _, m in ipairs(d.mats) do
                local list = lots[m.key]
                local have = Units(list)
                -- units you held beyond your lots are not from the AH: they go first and cost nothing
                local other = m.held and math_max(0, m.held - have) or 0
                moved = moved + TakeOldest(list, math_min(have, math_max(0, m.units - other)), o)
            end
            if d.units > 0 then
                Lot(d.key, d.units, moved / d.units, e.t, into)
            else
                Change(costs, e.t, -moved) -- nothing came out: the materials are gone
                for p, u in pairs(into or {}) do Gone({ t = e.t, key = d.key }, p, u, u, e.t) end
            end
        elseif e.kind == "vbuy" then
            -- bought from a vendor: a lot outside what you hold, for an AH sale of units your AH lots do not cover
            vlots[d.key] = vlots[d.key] or {}
            table.insert(vlots[d.key], { qty = d.qty, unit = d.money / d.qty, t = e.t })
        elseif e.kind == "vsale" then
            -- sold to a vendor: its units leave their lots (listed or not: what was on the AH is not in your bags), the
            -- vendor's money counts for those the lots covered (trade/Performance.lua)
            local sold, got = TakeOldest(lots[d.key], d.qty, madeTake)
            if got > TINY then
                vendorSold[d], vendorSaleCost[d] = got, sold
                Change(costs, e.t, -sold)
            end
        elseif e.kind == "back" then
            -- units that came back unsold are listed no longer (their purchases stay traded): the oldest listed ones
            local left = d.qty
            for _, lot in ipairs(lots[d.key] or {}) do
                if left <= TINY then break end
                local u = math_min(lot.listed, left)
                if u > TINY then lot.listed, lot.back, left = lot.listed - u, lot.back + u, left - u end
            end
        elseif e.kind == "post" then
            -- units listed now: those that came back unsold first (a post again), then the newest not listed yet (you
            -- list what you just bought or made); their purchases are traded
            local list, left = lots[d.key] or {}, d.qty
            local function List(lot, u)
                for p, units in pairs(lot.parts) do p.traded = (p.traded or 0) + units * u / lot.qty end
                lot.listed, left = lot.listed + u, left - u
            end
            for _, lot in ipairs(list) do
                if left <= TINY then break end
                local u = math_min(lot.back, lot.qty - lot.listed, left)
                if u > TINY then
                    lot.back = lot.back - u
                    List(lot, u)
                end
            end
            for i = #list, 1, -1 do
                if left <= TINY then break end
                local u = math_min(list[i].qty - list[i].listed, left)
                if u > TINY then List(list[i], u) end
            end
        else
            local key = d.key
            local sold = 0
            if key then
                local got
                sold, got = TakeOldest(lots[key], d.qty, saleTake)
                -- units your AH lots do not cover: bought from a vendor (FRV-469, at its price), else crafted unrecorded
                if d.qty - got > TINY and vlots[key] then
                    local paid, from = TakeOldest(vlots[key], d.qty - got)
                    if from > TINY then
                        vendorCost[d] = paid
                        got = got + from
                    end
                end
                if d.qty - got > TINY then sold = sold + Unrecorded(key, d.qty - got, 1) end
            end
            cost[d] = sold
            Change(costs, e.t, -sold)
        end
    end
    Stops(math.huge)
    if baseT then Base() end

    -- the deposits: each sale's mail takes the units of the oldest post of its character and item that it can be of
    -- (posted before the mail, not ended long before it), what no mail took is gone at the auction's end
    table_sort(sales, function(a, b) return (a.sent or a.t) < (b.sent or b.t) end)
    for _, byKey in pairs(intake.posts) do
        for _, list in pairs(byKey) do
            for _, post in ipairs(list) do
                post.left = post.qty
                post.ends = post.t + (POST_HOURS[post.duration or 3] or 24) * 3600
                Change(deposits, post.t, post.deposit or 0)
            end
        end
    end
    for _, inv in ipairs(sales) do
        if pause and pause() then return nil end
        local key = inv.key
        local list = key and intake.posts[inv.who] and intake.posts[inv.who][key]
        local need, sent = inv.qty, inv.sent or inv.t
        for _, post in ipairs(list or {}) do
            if need <= 0 then break end
            if post.left > 0 and post.t <= sent and post.ends + MAIL_LATE >= sent then
                local take = math_min(post.left, need)
                post.left, need = post.left - take, need - take
                -- when the book takes a post's deposits off, for the Expected line (trade/ExpectedLine.lua, FRV-1128)
                if intake.takes then
                    post.takes = post.takes or {}
                    post.takes[#post.takes + 1] = { inv = inv, n = take }
                end
                Change(deposits, inv.t, -(post.deposit or 0) * take / math_max(post.qty, 1))
            end
        end
    end
    for _, byKey in pairs(intake.posts) do
        for _, list in pairs(byKey) do
            for _, post in ipairs(list) do
                if post.left > 0 then Change(deposits, post.ends, -(post.deposit or 0) * post.left / math_max(post.qty, 1)) end
            end
        end
    end
    Summed(costs)
    Summed(deposits)
    return {
        lots = lots,
        cost = cost,
        vendorSold = vendorSold,
        vendorSaleCost = vendorSaleCost,
        vendorCost = vendorCost,
        Recipe = function(key) return MadeRecipe(key, logged) end,
        HeldAt = function(t) return Before(costs, t) + Before(deposits, t) end,
        LotsAt = function(t) return Before(costs, t) end,
        DepositsAt = function(t) return Before(deposits, t) end,
    }
end

-- A log's size and newest line
local function Tail(list)
    if type(list) ~= "table" then return "-" end
    return #list .. ":" .. tostring(list[#list])
end

-- The recipes MadeRecipe finds, as a number that changes with them: a pass makes the sources anew each time, mostly with the
-- same recipes (FRV-868: until then every pass had both books replayed)
local madeOf, madeText, madeNumber = nil, nil, 0
local function MadeRecipes()
    local sources = FM.sources or (FM.Sources and FM.Sources())
    if not sources then return "-" end
    if madeOf == sources then return madeNumber end
    local list = {}
    for key, craft in pairs(OwnCrafts(sources) or {}) do
        if craft.learned and (craft.made or 0) > 0 then
            local parts = { key, tostring(craft.makes or 1) }
            for _, g in ipairs(craft.reagents or {}) do parts[#parts + 1] = tostring(g.key) .. "=" .. tostring(g.n or 1) end
            list[#list + 1] = table.concat(parts, ":")
        end
    end
    table_sort(list)
    local text = table.concat(list, ";")
    if text ~= madeText then madeText, madeNumber = text, madeNumber + 1 end
    madeOf = sources
    return madeNumber
end

local kept = {} -- "char" or "*" -> { r, sig, book }

-- What a character's book is made of (char = nil: of all of them), in one text: another one, another book
local function BookSig(r, char)
    local parts = { tostring(FM.dataVersion), tostring(MadeRecipes()), tostring(type(r.heldBase) == "table" and r.heldBase[char or "*"]) }
    for _, name in ipairs({ "buys", "invoices", "crafts", "posts", "gear", "vendor" }) do parts[#parts + 1] = Tail(r[name]) end
    local neutral = FM.NeutralBucket() -- your posts at a neutral Auction House (FRV-896)
    if neutral then parts[#parts + 1] = Tail(neutral.posts) end
    return table.concat(parts, "|")
end

-- The book kept for them, nil when it is of an older signature
local function KeptBook(r, char, sig)
    local c = kept[char or "*"]
    return c and c.r == r and c.sig == sig and c.book or nil
end

function FM.BasisBook(r, char, intake)
    if intake then return Replay(r, char, intake) end
    if not FM.PerfIntake then return nil end
    local sig = BookSig(r, char)
    local book = KeptBook(r, char, sig)
    if book then return book end
    local cover = FM.CoveredFrom and FM.CoveredFrom(r, char) or 0
    book = Replay(r, char, FM.PerfIntake(r, char, cover))
    kept[char or "*"] = { r = r, sig = sig, book = book }
    return book
end

-- Makes the same book over many frames, inside FM.InPieces, so that the next FM.BasisBook finds it (FRV-1217: the reading
-- after a login, scan/WorthTimes.lua). Whoever asks meanwhile gets a book of its own at once. A log that changed between
-- two pieces: from the start again, at most AHEAD_TRIES times (then it is left to the next one who asks), so a book is
-- never made of two states of the logs
local AHEAD_TRIES = 3
function FM.BasisBookAhead(r, char)
    if not FM.PerfIntake then return end
    for _ = 1, AHEAD_TRIES do
        local sig, moved = BookSig(r, char), false
        if KeptBook(r, char, sig) then return end
        local function Pause()
            if not moved and FM.PieceBreak() then moved = BookSig(r, char) ~= sig end
            return moved
        end
        local cover = FM.CoveredFrom and FM.CoveredFrom(r, char) or 0
        local intake = FM.PerfIntake(r, char, cover, Pause)
        FM.PieceBreak(true)
        local book = intake and Replay(r, char, intake, nil, nil, Pause)
        if book and not moved and BookSig(r, char) == sig then
            kept[char or "*"] = { r = r, sig = sig, book = book }
            return
        end
    end
end

-- The lots of a character (char = nil: all your characters together) at each of the moments times (oldest first,
-- FRV-473: FM.FillExpected): fn(t, lots) sees them as the logs say they were then; lots = { [key] = { { qty, unit,
-- t }, ... } } changes after fn returns, so fn takes what it needs (FM.LotUnits, FM.LotCost)
function FM.LotsOverTime(r, char, times, fn)
    if not FM.PerfIntake then return end
    local cover = FM.CoveredFrom and FM.CoveredFrom(r, char) or 0
    Replay(r, char, FM.PerfIntake(r, char, cover), nil, { times = times, fn = fn })
end

-- The fates of the units of intake (FM.PerfIntake of all your characters, FRV-467): the replay with your posts, see
-- the top. Returns the book, whose lots carry parts and listed, with arrivals = { [key] = { t, ... } } (when lots of
-- the item came, oldest first); every purchase of intake (a line of intake.buys, a won auction of intake.invoices)
-- then has traded (its units listed or sold, also as a material) and fates (its units gone unlisted so far)
function FM.UnitFates(r, intake)
    local track = { arrivals = {} }
    local book = Replay(r, nil, intake, track)
    book.arrivals = track.arrivals
    return book
end

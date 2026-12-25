local _, FM = ...

-- What a refused quote tells the sniper (FRV-614, scan/Sniper.lua). The AH's search can show units the server no longer
-- sells: ones just bought, or held by another buyer's purchase (FRV-610: 49 quotes asked for 1,502 units, 215 were
-- there). The quote is the truth: the server took units above your price only because it ran out at or under it, so its
-- total says how many of the units asked are really there.
--   FM.SnipeUnitsThere   the units there, from a quote and the rows of the item's last answer (pure)
--   the note             per item, in memory only: of the units an answer shows at your price, how many are not there
--                        (absent) and how many may be (maybe); the rest surely are. It follows every later answer and
--                        purchase, and ends ABSENT_KEEP after the quote that made it: the AH shows what is gone only for
--                        a while, and units listed since could hide behind it. When the next quote after that proves
--                        units absent again, the item's next note is kept twice as long, at most ABSENT_MAX, until a
--                        note ends without that (a purchase goes through, or no such quote in as long as it was kept)
-- It took the place of the ghost listings of 1.139 to 1.167 (FRV-482, FRV-616), which left an offer out for 48 hours
-- after two refusals: mostly units that were only just sold or held.

local ipairs = ipairs
local pairs = pairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min

local ABSENT_KEEP = 20   -- seconds a note is kept after the quote that made it
local ABSENT_MAX = 600   -- the longest one that is proven again and again is kept

-- [0] = 0, [n] = what the first n units of rows ({ unit, units }) cost, at most max of them; dearest: from the last row on
local function Sums(rows, max, dearest)
    local sums, n, cost = { [0] = 0 }, 0, 0
    for i = 1, #rows do
        local row = rows[dearest and #rows + 1 - i or i]
        for _ = 1, math_min(row[2], max - n) do
            n, cost = n + 1, cost + row[1]
            sums[n] = cost
        end
    end
    return sums
end

-- Of the qty units asked, how many are there at the prices of below, by the server's total: the units surely there, and
-- how many more may be. below / above = the answer's rows ({ unit, units }, cheapest first) the purchase could take and
-- the dearer ones. x units of the quote came from above, cheapest first, when the other qty - x cost something between
-- the cheapest and the dearest qty - x units of below. One x fits: exactly that many are there. Several fit (the ask
-- spans several prices): the fewest are sure, the others possible. None fits (the rows are older than the server's
-- offers): nothing is sure, half of the units asked are possible
function FM.SnipeUnitsThere(qty, total, below, above)
    local cheap, dear, over = Sums(below, qty), Sums(below, qty, true), Sums(above, qty)
    local least, most
    for x = 0, qty do
        if not over[x] then break end -- more than the answer shows above
        local low, rest = cheap[qty - x], total - over[x]
        if low and low <= rest and rest <= dear[qty - x] then
            least, most = least or x, x
        end
    end
    if not most then return 0, math_floor(qty / 2) end
    return qty - most, most - least
end

---------------------------------------------------------------- the note

-- An item whose picks have several prices (FRV-927) has a note per price: what is shown at one is another count than at the
-- next. price nil = the item has one only
local notes = {} -- [key][price] = { shown = units at your price it knows of, absent, maybe, t = GetTime() of its quote, keep }
local ended = {} -- [key][price] = { at = when the last note ran out, keep } until a purchase or another note

-- The item's note at a price while it lasts, and the item's two tables
local function Note(key, price)
    if not notes[key] then notes[key], ended[key] = {}, {} end
    local of, old = notes[key], ended[key]
    local note = of[price or 0]
    if note and GetTime() - note.t >= note.keep then
        of[price or 0], old[price or 0] = nil, { at = note.t + note.keep, keep = note.keep }
        note = nil
    end
    return note, of, old
end

-- A refused quote: of the shown units at your price, sure are there and maybe more may be
function FM.SnipeNoteQuote(key, shown, sure, maybe, price)
    local note, of, old = Note(key, price)
    price = price or 0
    local now, last, keep = GetTime(), old[price], note and note.keep or ABSENT_KEEP
    -- absent again soon after the last note ran out: the AH keeps showing them
    if not note and last and now - last.at <= last.keep then keep = math_min(last.keep * 2, ABSENT_MAX) end
    sure = math_min(sure, shown)
    maybe = math_min(maybe, shown - sure)
    old[price] = nil
    of[price] = { shown = shown, absent = shown - sure - maybe, maybe = maybe, t = now, keep = keep }
end

-- The units of the item to ask for when an answer shows this many at your price: the ones surely there, else the ones
-- that may be (second value true); nil without a note. Fewer shown than before: the absent ones went first, then the
-- possible ones; more shown: the new ones are there
function FM.SnipeNoteUnits(key, shown, price)
    local note = Note(key, price)
    if not note then return nil end
    local gone = math_max(0, note.shown - shown)
    local absent = math_min(gone, note.absent)
    note.absent = note.absent - absent
    note.maybe = math_max(0, note.maybe - (gone - absent))
    note.shown = shown
    local sure = shown - note.absent - note.maybe
    if sure > 0 then return sure, false end
    return note.maybe, note.maybe > 0
end

-- The sniper bought units of the item at up to a price; possible: ones that only may have been there. They are among what a
-- higher price shows too, not among a lower one's: that had none left to buy
function FM.SnipeNoteBought(key, qty, possible, price)
    local _, of, old = Note(key, price)
    price = price or 0
    if not of[price] then old[price] = nil end -- the units its last note left out were there
    for at in pairs(of) do
        local note = at >= price and Note(key, at)
        if note then
            note.shown = math_max(0, note.shown - qty)
            if possible and at == price then note.maybe = math_max(0, note.maybe - qty) end
            -- an answer that came while it was bought may have counted them out already
            note.absent = math_min(note.absent, note.shown)
            note.maybe = math_min(note.maybe, note.shown - note.absent)
        end
    end
end

-- Whether the item has a note now, at any price
function FM.SnipeNoteLives(key)
    for at in pairs(notes[key] or {}) do
        if Note(key, at) then return true end
    end
    return false
end

-- A changed price, a pause, the item out of the list: its note goes; without a key every note (sniping starts)
function FM.SnipeNoteForget(key)
    if key then
        notes[key], ended[key] = nil, nil
        return
    end
    for _, list in ipairs({ notes, ended }) do
        for k in pairs(list) do list[k] = nil end
    end
end

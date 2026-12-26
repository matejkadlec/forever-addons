local _, FM = ...

-- What an item's search answer offers: its picture, the hit made from it, sized to the budget and the units left and with the
-- most its quote may cost (FRV-612), and the AH's answers as they come
local SN = FM.SniperScan

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local math_floor = math.floor
local math_min = math.min
local math_max = math.max
local table_concat = table.concat
local table_sort = table.sort

local SAVE_GAP, SHADOW_KEEP, READY_KEEP = SN.SAVE_GAP, SN.SHADOW_KEEP, SN.READY_KEEP
local LOG_SEARCH_ROWS, TIMES_MAX, SINCE_MAX, S = SN.LOG_SEARCH_ROWS, SN.TIMES_MAX, SN.SINCE_MAX, SN.S
local Refresh, Name, OfferFlash, SniperSound = SN.Refresh, SN.Name, SN.OfferFlash, SN.SniperSound
local IsNumber, AddLine, LogNumber, Paused = SN.IsNumber, SN.AddLine, SN.LogNumber, SN.Paused
local NeedsUnits = SN.NeedsUnits
local Priced = SN.Priced
local Budget, Room = SN.Budget, SN.Room
local PaceAnswered, AHObjects, AskedAsWatch, SafeTick = SN.PaceAnswered, SN.AHObjects, SN.AskedAsWatch, SN.SafeTick

-- Rows ({ unit, qty }, cheapest first) as the log keeps them, "49:38/50:2", at most max of them (FRV-373)
local function RowsText(rows, max)
    local parts = {}
    for i, row in ipairs(rows or {}) do
        if max and i > max then break end
        parts[i] = tostring(row[1]) .. ":" .. tostring(row[2])
    end
    return table_concat(parts, "/")
end

-- Take units from rows (cheapest first, each { unit, qty }), at most maxQty: qty, total, top, taken (each { unit, units
-- taken, units listed at that unit }: the offer, FRV-482)
local function TakeUnits(rows, maxQty)
    local qty, total, top, taken = 0, 0, 0, {}
    for _, row in ipairs(rows) do
        local take = math_min(row[2], maxQty - qty)
        if take <= 0 then break end
        qty = qty + take
        total = total + take * row[1]
        top = row[1]
        taken[#taken + 1] = { row[1], take, row[3] or row[2] }
    end
    return qty, total, top, taken
end

-- The cap (FRV-612): the most qty units may cost while the server takes them from the offers at your price (rows
-- { unit, qty }, cheapest first), whichever of them it takes: the dearest units of the rows; units the rows do not have
-- count at their dearest price
function FM.SnipeCap(rows, qty)
    local dearest = rows[#rows]
    if not dearest then return 0 end
    local cost = 0
    for i = #rows, 1, -1 do
        local take = math_min(rows[i][2], qty)
        cost = cost + take * rows[i][1]
        qty = qty - take
        if qty <= 0 then break end
    end
    return cost + qty * dearest[1]
end

-- The most units of the rows whose cap fits room copper: their dearest units first, as the cap counts them
local function CapUnits(rows, room)
    local qty = 0
    for i = #rows, 1, -1 do
        local unit, listed = rows[i][1], rows[i][2]
        local take = math_min(listed, math_floor(room / unit))
        qty = qty + take
        room = room - take * unit
        if take < listed then break end
    end
    return qty
end

-- The rows whose units cost at most room copper each
local function Payable(rows, room)
    local out = {}
    for _, row in ipairs(rows) do
        if row[1] > room then break end
        out[#out + 1] = row
    end
    return out
end

-- A hit's units: the cheapest of the offers it takes, at most left (nil = no limit), as many as fit the budget's room
-- at their cap, so a quote inside the cap is never over the budget (FRV-612): qty, total, top, taken, cap and reach, the
-- dearest price the cap counts. An offer of which the room does not pay one unit is out of reach like one above your
-- price: it neither counts in the cap nor keeps the cheaper ones from being bought
local function SizeHit(offers, shown, room, left)
    offers, shown = Payable(offers, room), Payable(shown, room)
    local most = CapUnits(shown, room)
    if left then most = math_min(most, left) end
    local qty, total, top, taken = TakeUnits(offers, most)
    return qty, total, top, taken, FM.SnipeCap(shown, qty), shown[1] and shown[#shown][1] or 0
end

-- A purchase went through (FRV-613): the units it took of each row, next to what the AH showed there before it. A price
-- it bought from before, still shown with the same units, adds up, also later when the AH gave no answer since
local function NoteBought(buy)
    local now, pic = GetTime(), S.picture[buy.key]
    local notes = S.shadow[buy.key] or {}
    S.shadow[buy.key] = notes
    for _, row in ipairs(buy.rows or {}) do
        local unit, n, shown = row[1], row[2], row[3] or row[2]
        local before = notes[unit]
        if before and before.shown == shown and (now - before.t <= SHADOW_KEEP or (pic and before.t >= pic.t)) then
            n = n + before.n
        end
        notes[unit] = { n = n, shown = shown, t = now }
    end
end

-- The notes an answer's rows (every row of others, one per price) have not caught up with, nil without any (FRV-613).
-- A price with another number of units, or none, shows the AH after the purchase: its note goes, as an old one does
-- (at = when the answer came: one that is older than the purchase cannot know of it, however long ago that was)
local function StillListed(key, rows, at)
    local notes = S.shadow[key]
    if not notes then return nil end
    local now, listed = GetTime(), {}
    for _, row in ipairs(rows) do listed[row[1]] = row[2] end
    for unit, note in pairs(notes) do
        if (now - note.t > SHADOW_KEEP and note.t < at) or listed[unit] ~= note.shown then notes[unit] = nil end
    end
    if next(notes) == nil then
        S.shadow[key] = nil
        return nil
    end
    return notes
end

-- The rows at or under the price, less the units just bought that they still list: { unit, units, units listed }
local function AtPrice(rows, limit, bought)
    local out = {}
    for _, row in ipairs(rows) do
        if row[1] > limit then break end
        local left = row[2] - (bought and bought[row[1]] and bought[row[1]].n or 0)
        if left > 0 then out[#out + 1] = { row[1], left, row[2] } end
    end
    return out
end

-- The units of rows ({ unit, units }, cheapest first) at or under the price
local function UnitsAt(rows, limit)
    local n = 0
    for _, row in ipairs(rows) do
        if row[1] > limit then break end
        n = n + row[2]
    end
    return n
end

-- The item's picture at a price (FRV-614): the rows less the units just bought (AtPrice), and how many units that are,
-- those bought since of which the rows are not known left out too (not at a price under the one they were bought at)
local function Offered(key, pic, limit)
    local rows = AtPrice(pic.rows, limit, StillListed(key, pic.rows, pic.t))
    return rows, math_max(0, UnitsAt(rows, limit) - ((pic.boughtTo or 0) <= limit and pic.bought or 0))
end

-- The item's hit from its picture: units of others at or under the price, cheapest first, as many as the note of a
-- refused quote says are there (FRV-614, scan/SniperQuote.lua; every one without a note), the item's units still to buy
-- and the budget (at their cap) allow. from = what it starts from: "s" a search answer, "q" a refused quote, "p" the
-- picture after a purchase (FRV-615); the last two need no search in between and live READY_KEEP, or until the next
-- answer. An item whose picks have several prices (FRV-927) starts at the lowest one, whose offers are for everything it
-- still buys; only when none is there to buy, the next price, for what the picks that pay it still buy (Priced.LeftAt): so a
-- purchase never mixes units of which some would be too dear for a pick, and its quote is held to one price. limit = that
-- price. Returns the hit (nil for none, and for an item that is paused, FRV-101, waits for its max units, FRV-506, or
-- is being bought right now) and whether only the budget is short for a unit
local function MakeHit(key, from)
    local prices, pic = FM.SnipePrices(key), S.picture[key]
    if not (prices and pic) then return nil, false end
    local b = Budget(true)
    local room = b and Room(b) or 0
    local limit, rows, possible, short = nil, nil, nil, false
    local qty, total, top, taken, cap, reach = 0, nil, nil, nil, nil, nil
    for _, e in ipairs(prices) do
        local most, there
        limit = e.p
        rows, most = Offered(key, pic, limit)
        there, possible = FM.SnipeNoteUnits(key, most, limit)
        most = math_min(there or most, Priced.LeftAt(key, limit) or most)
        -- the cap goes by every offer shown at the price: the server may give any of them
        qty, total, top, taken, cap, reach = SizeHit(rows, rows, room, most)
        if qty > 0 then break end
        short = short or most > 0
    end
    local held = Paused(key) or NeedsUnits(key)
    if qty <= 0 or held or (S.buy and S.buy.key == key) then return nil, short and qty <= 0 and not held end
    local now, answer = GetTime(), from == "s"
    S.hot[key] = now
    -- possible = units that only may be there (FRV-614); search = the first rows of others in the answer, foundAt = when it
    -- came, for the log of a purchase that fails (FRV-373); sent = when the sniper sent that answer's search, nil for
    -- another's, answeredAt = when it came, or when this hit was made without one (FRV-611)
    return { key = key, itemID = pic.itemID, limit = limit, qty = qty, total = total, cap = cap, top = top, reach = reach, rows = taken,
        shown = rows, t = now, keep = not answer and READY_KEEP or nil, from = from, possible = possible or nil,
        search = RowsText(pic.rows, LOG_SEARCH_ROWS), foundAt = pic.t, sent = answer and pic.sent or nil,
        answeredAt = answer and pic.answeredAt or now }, false
end

-- A hit ready for the next wheel step without a search in between, after a refused quote (FRV-614) or a purchase
-- (FRV-615): "q" while the item has a note, else "p"
local function ReadyHit(key)
    local hit = S.active and MakeHit(key, FM.SnipeNoteLives(key) and "q" or "p") or nil
    S.hits[key] = hit
    return hit
end

-- A search answer, or the results the client holds looked at again: the item's picture, and its hit from it (MakeHit)
local function Evaluate(itemID)
    local key = tostring(itemID)
    if not FM.IsSniped(key) then return end
    local limit = FM.SnipePrice(key)
    if not limit then return end
    local ah = C_AuctionHouse
    local n = ah.GetNumCommoditySearchResults(itemID)
    if not IsNumber(n) then return end
    local rows = {}
    for i = 1, n do
        local r = ah.GetCommoditySearchResultInfo(itemID, i)
        if type(r) == "table" then
            local unit, qty, own = r.unitPrice, r.quantity, r.numOwnerItems
            if IsNumber(unit) and IsNumber(qty) then
                if not IsNumber(own) then
                    -- unknown share of your own units: count the whole row as yours (you cannot buy those)
                    own = (r.containsOwnerItem == false) and 0 or qty
                end
                local others = qty - own
                if unit > 0 and others > 0 then rows[#rows + 1] = { unit, others } end
            end
        end
    end
    table_sort(rows, function(a, b) return a[1] < b[1] end)
    -- one row per price
    local merged = {}
    for _, row in ipairs(rows) do
        local last = merged[#merged]
        if last and last[1] == row[1] then last[2] = last[2] + row[2] else merged[#merged + 1] = row end
    end
    rows = merged
    local now, no, old = GetTime(), S.answerNo[itemID], S.picture[key]
    local pic = { rows = rows, itemID = itemID, no = no, t = now, sent = S.answer[itemID] or nil,
        answeredAt = S.answeredAt[itemID], bought = 0 }
    if old and old.no == no then
        -- the same answer looked at again: what was bought since stays off it
        pic.t, pic.bought, pic.boughtAt, pic.boughtTo = old.t, old.bought, old.boughtAt, old.boughtTo
    elseif old and old.bought > 0 and now - old.boughtAt <= SHADOW_KEEP and FM.SnipeNoteLives(key)
        and UnitsAt(rows, limit) == UnitsAt(old.rows, limit) then
        -- units bought while it has a note, the AH still shows as many as before: they are no new ones (FRV-613's lag,
        -- for a purchase of which the rows are not known)
        pic.bought, pic.boughtAt, pic.boughtTo = old.bought, old.boughtAt, old.boughtTo
    end
    S.picture[key] = pic
    local had = S.hits[key] ~= nil
    local hit, short = MakeHit(key, "s")
    S.hits[key] = hit
    -- the cheapest price and the units at your price as the AH shows them; short: the budget left pays for none of them
    S.seen[key] = { min = rows[1] and rows[1][1] or nil, units = UnitsAt(rows, limit), t = now, short = short }
    if hit and not had and not S.buy then
        SniperSound("Offer", key)
        OfferFlash()
    end
    Refresh()
end

-- Search.lua asks before it logs a search: while sniping, a sniped item is logged once per 10 minutes, and so is the
-- answer to the sniper's own search of a watched item (FRV-151)
function FM.SnipeSkipCapture(key)
    if not S.active or not (FM.IsSniped(key) or AskedAsWatch(key)) then return false end
    local last = S.lastSave[key]
    return last ~= nil and GetTime() - last < SAVE_GAP
end

-- Search.lua logged a search of this item
function FM.SnipeCaptured(key)
    if S.active and (FM.IsSniped(key) or AskedAsWatch(key)) then S.lastSave[key] = GetTime() end
end

-- An answer (just evaluated) of an item the sniper bought, or the server refused, at most SINCE_MAX ago: its line in
-- R.snipe.times (FRV-716), what it lists at the prices that purchase took or asked for. Only reads
local function LogListed(itemID)
    local key = tostring(itemID)
    local deal, pic = S.deal[key], S.picture[key]
    if not deal then return end
    local ago = GetTime() - deal.t
    if ago > SINCE_MAX then
        S.deal[key] = nil
        return
    end
    if not pic or pic.no ~= S.answerNo[itemID] then return end -- not evaluated: no longer sniped
    local at, shadow = {}, S.shadow[key] or {} -- the notes this answer left (StillListed)
    for _, row in ipairs(pic.rows) do at[row[1]] = row[2] end
    local prices, listed, before, off = {}, {}, {}, {}
    for i, row in ipairs(deal.rows) do
        local unit = row[1]
        local n, note = at[unit] or 0, shadow[unit]
        prices[i], listed[i], before[i] = LogNumber(unit), LogNumber(n), LogNumber(row[3] or row[2])
        off[i] = LogNumber(note and math_min(note.n, n) or 0)
    end
    AddLine("times", TIMES_MAX, table_concat({ LogNumber(time()), "l", key, deal.what, LogNumber(ago * 1000 + 0.5),
        table_concat(prices, "/"), table_concat(listed, "/"), table_concat(before, "/"), LogNumber(deal.qty),
        table_concat(off, "/"), FM.SnipeNoteLives(key) and 1 or 0, S.answer[itemID] and 1 or 0 }, ","))
end

FM.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
    if not IsNumber(itemID) then return end
    local waiting = S.waiting
    -- the answer the client holds for the item now: to the sniper's own search, sent then, or to another's (Blizzard's
    -- pages, another AddOn: its time of sending is not known)
    S.answer[itemID] = waiting ~= nil and waiting.itemID == itemID and waiting.sent or false
    S.answeredAt[itemID] = GetTime()
    S.answerNo[itemID] = (S.answerNo[itemID] or 0) + 1
    S.stale[tostring(itemID)] = nil
    if waiting and waiting.itemID == itemID then
        S.waiting = nil
        PaceAnswered(waiting)
    end
    if S.active then
        Evaluate(itemID)
        LogListed(itemID)
    end
end)

-- A sniped item that comes back as per-auction results is not a commodity
FM.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
    local waiting = S.waiting
    if not (waiting and type(itemKey) == "table") then return end
    local itemID = itemKey.itemID
    if not IsNumber(itemID) or itemID ~= waiting.itemID then return end
    S.waiting = nil
    PaceAnswered(waiting)
    if waiting.watch then return end -- a watched item sold per auction (FRV-151): scan/Search.lua reads its answer
    if S.kind[waiting.key] ~= "item" then
        S.kind[waiting.key] = "item"
        FM.PrintError("Failed to snipe " .. Name(waiting.key) .. ": the AH sells it per auction, only stackable items (commodities) can be sniped.")
        Refresh()
    end
end)

FM.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
    if S.active then SafeTick() end
end)

FM.On("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
    AHObjects("dropped")
end)

-- Handed on to the files after this one
SN.RowsText, SN.SizeHit, SN.NoteBought, SN.Offered = RowsText, SizeHit, NoteBought, Offered
SN.ReadyHit, SN.Evaluate = ReadyHit, Evaluate

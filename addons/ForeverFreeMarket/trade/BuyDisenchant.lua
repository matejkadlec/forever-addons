local _, FM = ...

-- The Buying tab's list "Disenchant" (FRV-1327): the green and blue gear of the latest snapshot that is listed for less than
-- its materials sell for (trade/Disenchant.lua). Offered only while one of your characters is an enchanter.
--   * A row per item, one per "of the ..." variant where the snapshot tells them apart. Up to = what the materials bring,
--     which has the AH cut in it already; Need = the units listed at or below that, less what you bought here since
--   * Largest gain per piece first (that value less the snapshot's cheapest price, so the order stays while you buy), at
--     most ROWS_MAX rows with something left. The heading adds up the rows: the pieces left and what they bring more than they cost
--   * No epics: one wrong estimate costs more there than the whole list earns. No item you ignore
--   * Which gear it is, is read a few items per frame, once per snapshot and only while the list is asked for. Only the client
--     knows an item's level, and it forgets items again within seconds: one it has not loaded is asked for once and its
--     answer kept (core/ItemAnswers.lua), so the list can grow in its first seconds. The prices are compared at every draw

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local math_floor = math.floor
local math_min = math.min
local string_format = string.format
local table_sort = table.sort

local ROWS_MAX = 200    -- the most rows of the list
local SLICE_MS = 6      -- of a frame's time
local SLICE_ITEMS = 100 -- per frame without the client's clock
local SLICE_ASKS = 20   -- items per frame the client is asked to load
local WAIT_ROUNDS = 20  -- looks at the items asked for, a second apart; then the next snapshot asks again
local GREEN, BLUE = 2, 3

-- read = the gear of the last snapshot read ({ of, t, fp = that snapshot, pieces = { { key, band, fps, list = its listings per
-- variant } } }); work = the one being read, also what it waits for; told = what to call when there is more to show;
-- bought[key|variant] = { { at, n }, ... }: units bought on the tab
local D = { read = nil, work = nil, told = nil, bought = {} }
FM.buyDisenchant = D -- for the tests

---------------------------------------------------------------- reading the snapshot

local function IsOf(list, last)
    return list ~= nil and list.of == last and list.t == last.t and list.fp == last.fp
end

-- Adds an item to the gear read when it is green or blue and can be disenchanted. known: only what the client told already.
-- Returns false while its answer is still to come
local function Take(work, key, known)
    local band, quality = FM.DisenchantGear(key, known)
    if band == nil then return false end
    if band and (quality == GREEN or quality == BLUE) then
        local of = FM.HouseGear(key) -- (behind a stand-in your own snapshot, for its variants)
        work.pieces[#work.pieces + 1] = { key = key, band = band, fps = of and of.fp[key], list = FM.HouseListings(key) }
    end
    return true
end

-- Looks again at the items the client was asked for, a second apart, until each is answered
local function Wait(work)
    if D.work ~= work then return end
    local left, before = {}, #work.pieces
    for _, key in ipairs(work.wait) do
        if not Take(work, key, true) and not FM.DisenchantAsked(key) then left[#left + 1] = key end
    end
    work.wait, work.rounds = left, work.rounds + 1
    local done = not left[1] or work.rounds >= WAIT_ROUNDS
    if done then D.work = nil end
    if D.told and (done or #work.pieces > before) then D.told() end
    if not done then C_Timer.After(1, function() Wait(work) end) end
end

-- One frame's items
local function Slice(work)
    if D.work ~= work then return end
    local clock = debugprofilestop
    local began, n, asks = clock and clock(), 0, 0
    while work.index <= #work.all and asks < SLICE_ASKS do
        local key = work.all[work.index]
        if not Take(work, key) then
            work.wait[#work.wait + 1] = key
            asks = asks + 1
        end
        work.index, n = work.index + 1, n + 1
        if began and clock() - began >= SLICE_MS or not began and n >= SLICE_ITEMS then break end
    end
    if work.index <= #work.all then
        C_Timer.After(0, function() Slice(work) end)
        return
    end
    D.read = work
    if work.wait[1] then
        C_Timer.After(1, function() Wait(work) end)
    else
        D.work = nil
    end
    if D.told then D.told() end
end

-- The gear of the latest snapshot; while it is read that of the one before (nil without one). Second value true while it
-- reads or waits for the client
local function Gear()
    local last = FM.HouseR().last
    if not (type(last) == "table" and last.t and type(last.fp) == "table") then return nil, false end
    if not (IsOf(D.read, last) or IsOf(D.work, last)) then
        local work = { of = last, t = last.t, fp = last.fp, all = {}, index = 1, pieces = {}, wait = {}, rounds = 0 }
        local quality = FM.R().quality
        for key in pairs(last.fp) do
            -- the quality saved of an item spares the question about a white or epic one
            local saved = type(quality) == "table" and quality[key]
            if type(key) == "string" and (type(saved) ~= "number" or saved == GREEN or saved == BLUE) then
                work.all[#work.all + 1] = key
            end
        end
        D.work = work
        C_Timer.After(0, function() Slice(work) end)
    end
    return D.read, D.work ~= nil
end

---------------------------------------------------------------- the rows

-- An item's units listed at or below top, shared out among its variants that are: { { bonus, min, prices = { { price, units },
-- ... } cheapest first }, ... }. The snapshot has the price levels of the item as a whole, and of each variant its cheapest
-- price and how many auctions it has: each gets its cheapest one, the other levels go to the variants with room for them,
-- first those whose cheapest price it is, then the cheapest. So the rows of an item add up to what is listed of it
local function Share(piece, top)
    local info = FM.ParseFps(piece.fps)
    local levels = {}
    for _, level in ipairs(info and info.ladder or {}) do
        if level[1] > 0 and level[1] <= top then levels[#levels + 1] = { level[1], level[2] } end
    end
    local list = piece.list
    if not list then list = levels[1] and { { bonus = "", buyout = levels[1][1], n = info.qty } } or {} end -- (no variants read)
    -- a variant whose links differ in more than its bonus IDs is one row
    local out, at = {}, {}
    for _, listing in ipairs(list) do
        if listing.buyout < top then
            local row = at[listing.bonus]
            if not row then
                row = { bonus = listing.bonus, min = listing.buyout, room = 0, prices = {} }
                at[listing.bonus] = row
                out[#out + 1] = row
            end
            -- the only one has every unit: the Market Data's stand-in counts those at the cheapest price alone (scan/MarketData.lua)
            row.min, row.room = math_min(row.min, listing.buyout), list[2] and row.room + listing.n or info.qty
        end
    end
    table_sort(out, function(a, b)
        if a.min ~= b.min then return a.min < b.min end
        return a.bonus < b.bonus
    end)
    local function Give(row, level, n)
        row.prices[#row.prices + 1] = { level[1], n }
        row.room, level[2] = row.room - n, level[2] - n
    end
    for _, row in ipairs(out) do
        for _, level in ipairs(levels) do
            if level[1] == row.min and level[2] > 0 then
                Give(row, level, 1)
                break
            end
        end
    end
    for _, level in ipairs(levels) do
        for _, own in ipairs({ true, false }) do -- a variant with that cheapest price before the others
            for _, row in ipairs(out) do
                local n = (row.min == level[1] or not own and row.min < level[1]) and math_min(row.room, level[2]) or 0
                if n > 0 then Give(row, level, n) end
            end
        end
    end
    -- a plain item has no variant to tell
    if #out == 1 and out[1].bonus == "" and #list == 1 then out[1].bonus = nil end
    return out
end

local function BoughtId(key, bonus)
    return key .. "|" .. (bonus or "")
end

-- Units of an item (of this variant) bought since the snapshot of time t
local function BoughtSince(key, bonus, t)
    local n = 0
    for _, b in ipairs(D.bought[BoughtId(key, bonus)] or {}) do
        if b.at >= t then n = n + b.n end
    end
    return n
end

-- The units and the gain left of a row's prices once the cheapest `bought` of them are gone
local function Left(prices, top, bought)
    local need, gain = 0, 0
    for _, level in ipairs(prices) do
        local gone = math_min(bought, level[2])
        bought = bought - gone
        need, gain = need + level[2] - gone, gain + (level[2] - gone) * (top - level[1])
    end
    return need, gain
end

-- Units of an item (of this variant) just bought on the tab (FM.BuyBought)
function FM.BuyDisenchantBought(key, units, bonus)
    local id = BoughtId(key, bonus)
    D.bought[id] = D.bought[id] or {}
    table.insert(D.bought[id], { at = FM.Now(), n = units })
end

-- Whether the list still reads the latest snapshot or waits for the client, and whether there is a snapshot at all
function FM.BuyDisenchantReads()
    local gear, reads = Gear()
    return reads, gear ~= nil or reads
end

-- The list as the tab's groups. Told: called when there is more to show
function FM.BuyDisenchantGroups(Told)
    if not FM.HasEnchanter() then return {} end
    D.told = Told or D.told
    local gear = Gear()
    if not gear then return {} end
    local tops, rows = {}, {} -- tops[band] = the most one of its pieces may cost, false without a price
    for _, piece in ipairs(gear.pieces) do
        local top = tops[piece.band]
        if top == nil then
            local value = FM.DisenchantBandValue(piece.band)
            top = value and math_floor(value) or false
            tops[piece.band] = top
        end
        if top and not FM.IsExcluded(piece.key) then
            if piece.top ~= top then piece.top, piece.rows = top, Share(piece, top) end
            for _, row in ipairs(piece.rows) do
                rows[#rows + 1] = { key = piece.key, bonus = row.bonus, price = row.min, upTo = top, gain = top - row.min, prices = row.prices }
            end
        end
    end
    table_sort(rows, function(a, b)
        if a.gain ~= b.gain then return a.gain > b.gain end
        return BoughtId(a.key, a.bonus) < BoughtId(b.key, b.bonus)
    end)
    if not rows[1] then return {} end
    -- a row with nothing left stays on the list (the tab hides it) and takes none of the places
    local items, filled, pieces, gold = {}, 0, 0, 0
    for _, row in ipairs(rows) do
        if filled >= ROWS_MAX then break end
        local need, gain = Left(row.prices, row.upTo, BoughtSince(row.key, row.bonus, gear.t))
        row.need, row.prices = need, nil
        filled, pieces, gold = filled + (need > 0 and 1 or 0), pieces + need, gold + gain
        if row.bonus then row.name = FM.VariantName(row.key, row.bonus) or FM.GetName(row.key) end
        items[#items + 1] = row
    end
    local title = FM.BUY_LIST_NAMES.disenchant
    return { { id = "disenchant", title = title, items = items, byGain = true,
        heading = string_format("%s: %s piece%s, about %s", title, FM.FormatCount(pieces), pieces == 1 and "" or "s", FM.FormatMoney(gold)) } }
end

local _, FM = ...

-- What "All items" of the Buying tab lists while its search box is empty (FRV-936): every item of the latest snapshot of the
-- Auction House with its cheapest price and units of others. ui/buy/Rows.lua makes the rows.
--   * A snapshot has thousands of items with a string of their auctions each (R.last.fp, scan/Diff.lua): they are read a
--     few per frame, once per snapshot, and only while that list is asked for. Until a new snapshot is read the last one's
--     items stay
--   * Only the two numbers are kept, by the same reading as trade/calc/Prices.lua's FM.ParseFps; the row you select reads its whole
--     ladder there

local type = type
local ipairs = ipairs
local pairs = pairs
local string_gmatch = string.gmatch
local math_floor = math.floor
local table_sort = table.sort

local SLICE_MS = 6       -- of a frame's time
local SLICE_ITEMS = 100  -- per frame without the client's clock

-- read = the items of the last snapshot read ({ of, t, fp = that snapshot, keys = by name, set = { [key] = true }, min =
-- { [key] = copper }, qty = { [key] = units } }); work = the one being read; told = what to call when it is
local A = { read = nil, work = nil, told = nil }
FM.buyAll = A -- for the tests

-- The cheapest unit of others (nil: only yours) and their units in an item's auctions; nil, nil when nothing is listed
local function Read(fps)
    local min, qty, any = nil, 0, false
    for tag, c, b in string_gmatch(type(fps) == "string" and fps or "", "([^:,]*):([^:,]*):([^:,]*):%d") do
        local count = FM.Dec(c) or 1
        if count > 0 then
            any = true
            if tag ~= "@" then
                local unit = math_floor((FM.Dec(b) or 0) / count + 0.5)
                qty = qty + count
                if not min or unit < min then min = unit end
            end
        end
    end
    if not any then return nil, nil end
    return min, qty
end

local function IsOf(list, last)
    return list ~= nil and list.of == last and list.t == last.t and list.fp == last.fp
end

local function Finish(work)
    local names = {}
    for _, key in ipairs(work.keys) do names[key] = FM.GetName(key) end
    table_sort(work.keys, function(a, b)
        if names[a] ~= names[b] then return names[a] < names[b] end
        return a < b
    end)
    A.read, A.work = work, nil
    if A.told then A.told() end
end

-- One frame's items
local function Slice(work)
    if A.work ~= work then return end
    local clock = debugprofilestop
    local began, n = clock and clock(), 0
    while work.index <= #work.all do
        local key = work.all[work.index]
        local min, qty = Read(work.fp[key])
        if qty then
            work.keys[#work.keys + 1] = key
            work.set[key], work.min[key], work.qty[key] = true, min, qty
        end
        work.index, n = work.index + 1, n + 1
        if began and clock() - began >= SLICE_MS or not began and n >= SLICE_ITEMS then break end
    end
    if work.index > #work.all then return Finish(work) end
    C_Timer.After(0, function() Slice(work) end)
end

-- The items of the latest snapshot; while they are read those of the one before (nil without one), and Told is called when
-- they are there. Second value true while it reads
function FM.BuyAllItems(Told)
    local last = FM.HouseR().last
    if not (type(last) == "table" and last.t and type(last.fp) == "table") then return nil, false end
    A.told = Told or A.told
    if IsOf(A.read, last) then return A.read, false end
    if not IsOf(A.work, last) then
        local work = { of = last, t = last.t, fp = last.fp, all = {}, index = 1, keys = {}, set = {}, min = {}, qty = {} }
        for key in pairs(last.fp) do
            if type(key) == "string" then work.all[#work.all + 1] = key end
        end
        A.work = work
        C_Timer.After(0, function() Slice(work) end)
    end
    return A.read, true
end

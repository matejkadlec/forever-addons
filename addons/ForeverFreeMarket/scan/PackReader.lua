local _, FM = ...

-- Reads a pack of the Market Data AddOn (FRV-817): the prices of one auction house as the feed server writes them from
-- Blizzard's Battle.net API, one text with a head and a line per item. The format: services/forever-market-feed/README.md,
-- The Market Data pack (one of its lines: "2589|4g,14,5k|20,2s,5k,2s,2s,3f|3a,2s,5;2s,2s,5"). Text in, numbers out: no
-- game call and nothing saved; read inside FM.InPieces it takes the frames it needs (FM.PieceBreak, core/Timing.lua). Which house is yours and what the prices are used for: scan/MarketData.lua. Tests:
-- marketdata_test.lua, on the same fixture as the server's (tests/fixtures/pack_cases.txt)

local Dec = FM.Dec
local tonumber = tonumber
local string_find = string.find
local string_gmatch = string.gmatch
local string_match = string.match
local string_rep = string.rep
local math_floor = math.floor

local VERSION = 1
FM.PACK_VERSION = VERSION -- of the pack's text and of the AddOn that brings it
local SOURCE = "Blizzard Battle.net API"
local MAX_AGE = 30 * 86400 -- an older pack says nothing of today's market
local MAX_AHEAD = 86400    -- a pack from later than this is no pack of now (a wrong clock on either side)
local MAX_DAYS = 30
local PIECE = 20           -- lines between two looks at the frame's time

local HEAD = "^v=(%d+)|region=(%l+)|house=(%d+)|faction=(%a+)|name=([^|\n]*)|rulesets=[%d,]*|generated=(%d+)|t=(%d+)"
    .. "|day=(%d+)|days=(%d+)|items=(%d+)|source=([^|\n]*)()\n"
local N = "[%l%d]*" -- one number in base 36, nothing when unknown
local BODY = "^" .. N .. string_rep(",?" .. N, 2) .. "|" .. N .. string_rep(",?" .. N, 5) .. "|[%l%d,;]*$"
local TOO_LONG = string_rep("%w", 9) -- (the largest price is 8 digits)

-- The head of a pack: { region, house, faction, name, generated, t, day, days, items, at = where its line ends }, or nil
-- and why the pack is not used
function FM.PackHead(text, now)
    if type(text) ~= "string" then return nil, "it holds no text" end
    local version = tonumber(string_match(text, "^v=(%d+)|"))
    if version and version ~= VERSION then
        return nil, string.format("its format is %d and this version of the AddOn reads %d", version, VERSION)
    end
    local _, region, house, faction, name, generated, t, day, days, items, source, at = string_match(text, HEAD)
    if not region then return nil, "its head cannot be read" end
    if source ~= SOURCE then return nil, "its source is not Blizzard's Battle.net API" end
    local head = { region = region, house = house, faction = faction, name = name, generated = tonumber(generated),
        t = tonumber(t), day = tonumber(day), days = tonumber(days), items = tonumber(items), at = at }
    if head.day ~= math_floor((head.t - FM.EPOCH) / 86400) or head.days > MAX_DAYS or head.items == 0
        or head.t > head.generated + 3600 then
        return nil, "its head does not fit together"
    end
    if now - head.t > MAX_AGE then return nil, "it is older than 30 days" end
    if head.t - now > MAX_AHEAD then return nil, "it is from the future: check the date of your PC" end
    return head
end

-- A price or a count of a line: nil when unknown
local function Number(s)
    if s == nil or s == "" then return nil end
    local n = Dec(s)
    return n and n > 0 and n or nil
end

-- One item's line as numbers: min = the cheapest unit price of the newest snapshot, near = the units within 5% of it,
-- qty = the units listed; of the 72 hours before it: scans = the snapshots that list the item, usual = the middle of its
-- prices (the flip rule's: a lone unit far under the rest does not count alone), listed = the middle of the units listed,
-- p10 and p90 = the price a tenth of the snapshots are under and over; ref = the average cheapest price of the last 8
-- hours (FRV-196); days = { [day since FM.EPOCH, UTC] = { avg, low, bought } }. What is not known is nil
local function Decode(body, day)
    local now, stats, list = string_match(body, "^([^|]*)|([^|]*)|(.*)$")
    local item = { days = {} }
    local min, near, qty = string_match(now, "^(%w*),?(%w*),?(%w*)$")
    item.min, item.near, item.qty = Number(min), Number(near), Number(qty)
    local scans, usual, listed, p10, p90, ref = string_match(stats, "^(%w*),?(%w*),?(%w*),?(%w*),?(%w*),?(%w*)$")
    item.scans, item.usual, item.listed = Number(scans) or 0, Number(usual), Number(listed)
    item.p10, item.p90, item.ref = Number(p10), Number(p90), Number(ref)
    local at = day
    for group in string_gmatch(list .. ";", "([^;]*);") do
        local avg, low, bought = string_match(group, "^(%w*),?(%w*),?(%w*)$")
        avg = Number(avg)
        if avg then item.days[at] = { avg = avg, low = Number(low) or avg, bought = Number(bought) or 0 } end
        at = at - 1
    end
    return item
end

-- Which days before the pack's own any item has a price of: the snapshots of a day the server missed are in no line
local function DaysCovered(lines, days)
    local covered, n, looked = {}, 0, 0
    for _, body in pairs(lines) do
        looked = looked + 1
        if looked % PIECE == 0 then FM.PieceBreak() end
        local ago, at = 0, string_find(body, "|[^|]*$") + 1
        while at do
            local stop = string_find(body, ";", at, true)
            if ago > 0 and not covered[ago] and (stop or #body + 1) > at then
                covered[ago] = true
                n = n + 1
            end
            ago, at = ago + 1, stop and stop + 1
        end
        if n == days then break end
    end
    return covered, n
end

-- A pack ready to be asked, or nil and why it is not used: what fails one check is not read at all. Every character of
-- the text belongs to the head or to a whole item line, so a cut or damaged file fails.
-- pack = its head's fields, key = "eu-110", covered = { [days before the pack's] = true }, full = how many of those,
-- lines = { [item ID] = its line }, Get(key) = the item's numbers (Decode), nil for an item the house never had
function FM.ReadPack(text, now)
    local pack, why = FM.PackHead(text, now)
    if not pack then return nil, why end
    local lines, n, read = {}, 0, pack.at
    local tooMany = "^" .. string_rep("[^;]*;", pack.days + 1)
    for id, body in string_gmatch(text, "\n([1-9]%d*)|([%l%d,;|]*)") do
        if lines[id] or not string_find(body, BODY) or string_find(body, TOO_LONG) or string_find(body, tooMany) then
            return nil, "the line of item " .. id .. " cannot be read"
        end
        lines[id] = body
        n, read = n + 1, read + #id + #body + 2
        if n % PIECE == 0 then FM.PieceBreak() end
    end
    if n ~= pack.items or read ~= #text then
        return nil, string.format("it holds %d whole lines where its head names %d", n, pack.items)
    end
    pack.key = pack.region .. "-" .. pack.house
    pack.lines = lines
    pack.covered, pack.full = DaysCovered(lines, pack.days)
    -- the rules ask for the same item several times in a row: the last answer is kept
    local lastKey, last
    function pack.Get(key)
        if key == lastKey then return last end
        local body = lines[key]
        lastKey, last = key, body and Decode(body, pack.day) or nil
        return last
    end
    return pack
end

-- How many of your prices ({ [item ID] = unit price }) the newest prices of a pack's text hold to the copper, and how many
-- of those items it lists at all: what tells your house from the others of your region (scan/MarketData.lua)
function FM.PackMatch(text, prices)
    local same, compared, n = 0, 0, 0
    for id, low in string_gmatch(text, "\n(%d+)|([%l%d]+)") do
        local mine = prices[id]
        n = n + 1
        if n % (10 * PIECE) == 0 then FM.PieceBreak() end -- (a line costs a tenth of what reading it does)
        if mine then
            compared = compared + 1
            if Dec(low) == mine then same = same + 1 end
        end
    end
    return same, compared
end

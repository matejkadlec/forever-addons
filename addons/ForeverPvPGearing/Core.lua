local _, ns = ...

-- The pure logic, no game calls (tested in tests/foreverpvpgearing/): the saved settings' defaults and cleanup, the
-- saved data with its table per character, what a reward is and costs (FRV-677), what a character owns, its purchases
-- and seals from two readings and its Rank Points per week (FRV-678), and the parsing of /fpg.

local ipairs = ipairs
local pairs = pairs
local select = select
local tonumber = tonumber
local tostring = tostring
local type = type
local strsplit = strsplit
local strtrim = strtrim
local math_abs = math.abs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local string_lower = string.lower
local table_concat = table.concat
local table_sort = table.sort

ns.COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000"
}

--------------------------------------------------------------------------------
-- Saved data
--------------------------------------------------------------------------------

-- Account-wide settings (ForeverPvPGearingSettings)
ns.DEFAULTS = {
    enabled = true
}

-- The format of ForeverPvPGearingDB: { version, characters = { ["<realm>-<name>"] = {} }, prices = {} }; what a
-- character's table and a price hold: AGENTS.md, Saved data
ns.DB_VERSION = 1

-- The saved settings with the defaults filled in, a value of another type put back to its default and what is no
-- setting dropped (a saved file can hold anything after an edit)
function ns.CleanSettings(saved)
    if type(saved) ~= "table" then
        saved = {}
    end
    for key, value in pairs(ns.DEFAULTS) do
        if type(saved[key]) ~= type(value) then
            saved[key] = value
        end
    end
    local unknown = {}
    for key in pairs(saved) do
        if ns.DEFAULTS[key] == nil then
            unknown[#unknown + 1] = key
        end
    end
    for _, key in ipairs(unknown) do
        saved[key] = nil
    end
    return saved
end

-- The saved data with its version, its characters and the prices seen; a newer build's version number stays (a later migration
-- compares with >=, AGENTS.md), and so does whatever else that build saved
function ns.CleanDB(saved)
    if type(saved) ~= "table" then
        saved = {}
    end
    if type(saved.version) ~= "number" then
        saved.version = ns.DB_VERSION
    end
    if type(saved.characters) ~= "table" then
        saved.characters = {}
    end
    if type(saved.prices) ~= "table" then
        saved.prices = {}
    end
    return saved
end

-- A character's key: the realm, as the server's number in the character's GUID (GetRealmName() is empty on
-- Forever), and the name with its surname; nil while either is not known
function ns.CharacterKey(guid, name)
    local realm = type(guid) == "string" and guid:match("^Player%-(%d+)%-")
    if not realm or type(name) ~= "string" or name == "" then
        return nil
    end
    return realm .. "-" .. name
end

-- A character's table in the saved data, created once
function ns.CharacterTable(store, key)
    if not key then
        return nil
    end
    if type(store.characters[key]) ~= "table" then
        store.characters[key] = {}
    end
    return store.characters[key]
end

--------------------------------------------------------------------------------
-- The rewards
--------------------------------------------------------------------------------

-- The order the slots are listed in
ns.SLOT_ORDER = { "head", "shoulder", "chest", "wrist", "hands", "waist", "legs", "feet", "trinket", "back", "neck",
    "onehand", "mainhand", "offhand", "twohand", "ranged", "shield", "held" }
ns.KIND_ORDER = { "armor", "seal", "accessory", "weapon" }

-- [seal item] = its slot, [mark item] = its battleground, [epic armor piece] = the blue one it is made of
ns.SEAL_SLOT, ns.MARK_BATTLEGROUND, ns.BLUE_OF = {}, {}, {}
for slot, seal in pairs(ns.SEALS) do
    ns.SEAL_SLOT[seal.item] = slot
end
for _, mark in ipairs(ns.MARKS) do
    ns.MARK_BATTLEGROUND[mark.item] = mark.battleground
end
for id, item in pairs(ns.ITEMS) do
    if item.epic then
        ns.BLUE_OF[item.epic] = id
    end
end

-- The items a reading of the bags counts: rewards, seals and marks
function ns.IsTracked(id)
    return (ns.ITEMS[id] or ns.SEAL_SLOT[id] or ns.MARK_BATTLEGROUND[id]) ~= nil
end

-- What an item is at the vendor: its kind (a key of ns.PRICES) and slot; nil for an item no vendor sells, an epic armor
-- piece (the blue one and its seal) among them
function ns.KindOf(id)
    if ns.SEAL_SLOT[id] then
        return "seal", ns.SEAL_SLOT[id]
    end
    local item = ns.ITEMS[id]
    if not item then
        return nil
    elseif ns.PRICES.accessory[item.slot] then
        return "accessory", item.slot
    elseif ns.PRICES.weapon[item.slot] then
        return "weapon", item.slot
    elseif item.quality == 3 then
        return "armor", item.slot
    end
    return nil
end

-- An item's ID from its link or item string
function ns.LinkItem(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

--------------------------------------------------------------------------------
-- Prices (FRV-677)
--------------------------------------------------------------------------------

-- A merchant gives 10% off at Honored, so the same price in gold differs that much between two characters
local HONORED_FACTOR = 0.9

local function SameGold(a, b)
    a, b = a or 0, b or 0
    return a == b or math_abs(math_max(a, b) * HONORED_FACTOR - math_min(a, b)) <= 1
end

-- Whether two prices are the same: Honor and every mark, the gold but for the reputation discount
function ns.SamePrice(a, b)
    if (a.honor or 0) ~= (b.honor or 0) or not SameGold(a.gold, b.gold) then
        return false
    end
    for mark in pairs(ns.MARK_BATTLEGROUND) do
        if ((a.marks or {})[mark] or 0) ~= ((b.marks or {})[mark] or 0) then
            return false
        end
    end
    return true
end

-- An offer's price from its gold and its cost entries ({ value, currency or item }): { honor, marks, gold }. nil when
-- an entry is not whole or asks for something that is neither Honor nor a mark, so half a price is never kept
function ns.PriceFromCost(gold, entries)
    local price = { honor = 0 }
    if type(gold) == "number" and gold > 0 then
        price.gold = gold
    end
    for _, entry in ipairs(entries) do
        if type(entry.value) ~= "number" or entry.value <= 0 then
            return nil
        elseif entry.currency == ns.CURRENCIES.honor then
            price.honor = price.honor + entry.value
        elseif entry.item and ns.MARK_BATTLEGROUND[entry.item] then
            price.marks = price.marks or {}
            price.marks[entry.item] = (price.marks[entry.item] or 0) + entry.value
        else
            return nil
        end
    end
    if price.honor == 0 and not price.marks and not price.gold then
        return nil
    end
    return price
end

-- What an item costs and whether a vendor showed that price (else it is the shipped one); nil for an item without one
function ns.PriceOf(prices, id)
    local seen = type(prices) == "table" and prices[id]
    if type(seen) == "table" and type(seen.honor) == "number" then
        return seen, true
    end
    local kind, slot = ns.KindOf(id)
    return kind and ns.PRICES[kind][slot], false
end

-- Keep an offer read at a vendor in prices. Returns the price known until now when the vendor asks another one
function ns.RecordPrice(prices, id, price)
    local known = ns.PriceOf(prices, id)
    prices[id] = price
    if known and not ns.SamePrice(known, price) then
        return known
    end
    return nil
end

-- 12345 as "12,345"
function ns.Thousands(number)
    local text, changed = tostring(math_floor(number + 0.5)), nil
    repeat
        text, changed = text:gsub("^(%-?%d+)(%d%d%d)", "%1,%2")
    until changed == 0
    return text
end

-- A price as text: "4,500 Honor + 10 Warsong Gulch marks + 1g 50s"
function ns.PriceText(price)
    local L, parts = ns.L, {}
    if (price.honor or 0) > 0 then
        parts[#parts + 1] = string_format(L.PRICE_HONOR, ns.Thousands(price.honor))
    end
    for _, mark in ipairs(ns.MARKS) do
        local count = (price.marks or {})[mark.item]
        if count then
            parts[#parts + 1] = string_format(L.PRICE_MARKS, count, L.BATTLEGROUNDS[mark.battleground])
        end
    end
    local gold = price.gold or 0
    if gold > 0 then
        local coins = {}
        for _, coin in ipairs({ { 10000, "g" }, { 100, "s" }, { 1, "c" } }) do
            local count = math_floor(gold / coin[1])
            gold = gold - count * coin[1]
            if count > 0 then
                coins[#coins + 1] = ns.Thousands(count) .. coin[2]
            end
        end
        parts[#parts + 1] = table_concat(coins, " ")
    end
    return table_concat(parts, " + ")
end

-- Whether a class (its bit) is in a mask of classes; no mask: every class
local function HasClass(mask, bit)
    return not mask or math_floor(mask / bit) % 2 == 1
end

-- The prices of everything a class of a faction can buy, in the order of the kinds and slots: { { kind, slot, price,
-- confirmed = how many of its items a vendor showed at it, total = how many there are }, ... }. Items of one slot at
-- one price are one line
function ns.PriceList(prices, class, faction)
    local bit = ns.CLASS_BITS[class]
    local lines, byKey = {}, {}
    local function Add(id)
        local kind, slot = ns.KindOf(id)
        if not kind then
            return
        end
        local price, confirmed = ns.PriceOf(prices, id)
        local key = kind .. slot .. ns.PriceText(price)
        local line = byKey[key]
        if not line then
            line = { kind = kind, slot = slot, price = price, confirmed = 0, total = 0 }
            byKey[key], lines[#lines + 1] = line, line
        end
        line.total = line.total + 1
        line.confirmed = line.confirmed + (confirmed and 1 or 0)
    end
    for id, item in pairs(ns.ITEMS) do
        if bit and item.faction == faction and HasClass(item.classes, bit) then
            Add(id)
        end
    end
    for _, seal in pairs(ns.SEALS) do
        Add(seal.item)
    end
    local place = {}
    for i, kind in ipairs(ns.KIND_ORDER) do
        place[kind] = i * 100
    end
    for i, slot in ipairs(ns.SLOT_ORDER) do
        place[slot] = i
    end
    table_sort(lines, function(a, b)
        local placeA, placeB = place[a.kind] + place[a.slot], place[b.kind] + place[b.slot]
        if placeA ~= placeB then
            return placeA < placeB
        end
        return ns.PriceText(a.price) < ns.PriceText(b.price)
    end)
    return lines
end

-- The vendor of a faction that sells a kind, nil when there is none
function ns.VendorOf(kind, faction)
    for id, vendor in pairs(ns.VENDORS) do
        if vendor.sells[kind] and (not vendor.faction or vendor.faction == faction) then
            return vendor, id
        end
    end
    return nil
end

--------------------------------------------------------------------------------
-- A character's gear, purchases and seals (FRV-678)
--------------------------------------------------------------------------------

-- What a character holds: { [item] = how many } of the rewards, seals and marks worn, in the bags and in the bank
-- (as last read)
function ns.HeldItems(char)
    local held = {}
    for _, link in pairs(char.worn or {}) do
        local id = ns.LinkItem(link)
        if id and ns.IsTracked(id) then
            held[id] = (held[id] or 0) + 1
        end
    end
    for _, place in ipairs({ char.bags or {}, char.bank or {} }) do
        for id, count in pairs(place) do
            held[id] = (held[id] or 0) + count
        end
    end
    return held
end

-- The rewards a character owns: { [item] = true }. An epic piece counts as owning the blue one it was made of
function ns.OwnedRewards(char)
    local owned = {}
    for id in pairs(ns.HeldItems(char)) do
        if ns.ITEMS[id] then
            owned[id] = true
            if ns.BLUE_OF[id] then
                owned[ns.BLUE_OF[id]] = true
            end
        end
    end
    return owned
end

-- How long one half of a purchase (the item, or the Honor gone) waits for the other, in seconds
ns.PURCHASE_WAIT = 5

local function Copy(counts)
    local copy = {}
    for id, count in pairs(counts) do
        copy[id] = count
    end
    return copy
end

-- A watch for purchases, from the reading { honor, held } when the merchant opens
function ns.StartWatch(reading)
    return { honor = reading.honor, held = Copy(reading.held) }
end

-- The next reading while the watch runs: { { item, count }, ... } bought since, none most of the time. A purchase is a
-- reward or seal more and less Honor. The game tells the two one after the other, so the half that came first waits for
-- the other for PURCHASE_WAIT seconds (watch.since is set meanwhile); then it was none (an item bought back for gold)
function ns.StepWatch(watch, reading, now)
    -- more Honor or an item less (sold, a seal used, a purchase refunded) is where the next purchase starts from
    if reading.honor and (not watch.honor or reading.honor > watch.honor) then
        watch.honor = reading.honor
    end
    for id, count in pairs(watch.held) do
        watch.held[id] = math_min(count, reading.held[id] or 0)
    end
    local bought = {}
    for id, count in pairs(reading.held) do
        local before = watch.held[id] or 0
        if count > before and ns.KindOf(id) then
            bought[#bought + 1] = { item = id, count = count - before }
        end
    end
    local spent = reading.honor ~= nil and reading.honor < watch.honor
    if #bought > 0 and spent then
        watch.honor, watch.held, watch.since = reading.honor, Copy(reading.held), nil
        table_sort(bought, function(a, b) return a.item < b.item end)
        return bought
    end
    if #bought == 0 and not spent then
        watch.since = nil
    elseif not watch.since then
        watch.since = now
    elseif now - watch.since >= ns.PURCHASE_WAIT then
        watch.honor, watch.held, watch.since = reading.honor or watch.honor, Copy(reading.held), nil
    end
    return {}
end

-- The seals used between two readings of what a character holds: { { item = the epic piece, from = the blue one }, ... },
-- a blue piece gone and its epic one there
function ns.SealsUsed(before, after)
    local used = {}
    for id, count in pairs(before) do
        local epic = ns.ITEMS[id] and ns.ITEMS[id].epic
        if epic and (after[id] or 0) < count and (after[epic] or 0) > (before[epic] or 0) then
            used[#used + 1] = { item = epic, from = id }
        end
    end
    table_sort(used, function(a, b) return a.item < b.item end)
    return used
end

--------------------------------------------------------------------------------
-- Rank Points per week (FRV-678)
--------------------------------------------------------------------------------

local WEEK = 7 * 24 * 3600
-- The pace is the average of at most this many weeks before the running one
local PACE_WEEKS = 4

-- Keep a reading of the total Rank Points in weeks: { [the week's end, epoch seconds] = { start, last, partial, drop } }.
-- A week starts where the week read before it ended; the first one read is partial, how it began is not known
function ns.NoteWeek(weeks, weekEnd, total)
    local week, before
    for at, known in pairs(weeks) do
        -- the end is worked out anew each time, so it may be a second off (an hour when the clocks change)
        if math_abs(at - weekEnd) < WEEK / 2 then
            week = known
        elseif at < weekEnd and (not before or at > before) then
            before = at
        end
    end
    if not week then
        local start = before and weeks[before].last or total
        week = { start = start, last = start, partial = not before or nil }
        weeks[weekEnd] = week
    end
    -- a new season starts again from nothing; one low reading alone (drop) may be one the client had not loaded
    if total < week.start then
        if not week.drop then
            week.drop = total
            return
        end
        week.start = math_min(week.drop, total)
    end
    week.drop = nil
    week.last = total
end

-- The Rank Points gained per week, and over how many whole weeks: the average of the last weeks before the running one
-- (weekEnd), a week without a reading counted as 0. Before the first whole week it is the most one week has shown so
-- far and 0 weeks; nil when nothing is known
function ns.RankPace(weeks, weekEnd)
    local gains, oldest, most = {}, nil, 0
    for at, week in pairs(weeks or {}) do
        local ago = math_floor((weekEnd - at) / WEEK + 0.5)
        -- 0.2.1 could save a week without its last reading
        local gain = (week.last or week.start) - week.start
        gains[ago] = gain
        most = math_max(most, gain)
        if week.partial then
            ago = ago - 1
        end
        oldest = math_max(oldest or ago, ago)
    end
    local count = math_min(oldest or 0, PACE_WEEKS)
    if count < 1 then
        if most > 0 then
            return most, 0
        end
        return nil
    end
    local sum = 0
    for ago = 1, count do
        sum = sum + (gains[ago] or 0)
    end
    return sum / count, count
end

--------------------------------------------------------------------------------
-- /fpg
--------------------------------------------------------------------------------

-- What a typed /fpg asks for: the subcommand's entry and its arguments, or nil with "unknown" or "arguments" and the
-- word typed. Nothing typed is the help
function ns.ParseCommand(text, subcommands)
    text = string_lower(strtrim(text or ""))
    if text == "" then
        return subcommands.help, ""
    end
    local word, args = strsplit(" ", text, 2)
    args = strtrim(args or "")
    local command = subcommands[word]
    if not command then
        return nil, "unknown", word
    end
    local count = args == "" and 0 or select("#", strsplit(" ", args))
    if count ~= command.args then
        return nil, "arguments", word
    end
    return command, args
end

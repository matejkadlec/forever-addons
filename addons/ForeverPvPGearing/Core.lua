local _, ns = ...

-- The pure logic, no game calls (tested in tests/foreverpvpgearing/): the settings' defaults and limits, the
-- saved data with its table per character, what a reward is and costs (FRV-677), what a character owns, its purchases
-- and seals from two readings and its Rank Points per week (FRV-678), the battleground games and what they pay
-- (FRV-679), the enchants of a slot by their worth (FRV-684), and the parsing of /fpg. The plan is in Plan.lua.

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
local math_huge = math.huge
local math_max = math.max
local math_min = math.min
local string_format = string.format
local string_lower = string.lower
local table_concat = table.concat
local table_remove = table.remove
local table_sort = table.sort

-- Every color of the texts, { r, g, b }: orange is a warning (in the chat only the prefix), green what can be done now or
-- a battleground won, red one lost, blue what is still to do or missing in a chat line (paler than a rare item's link)
ns.TEXT_COLORS = {
    ORANGE = { 1, 0.5, 0 },
    YELLOW = { 1, 1, 0 },
    WHITE = { 1, 1, 1 },
    BLUE = { 0.5, 0.85, 1 },
    GREEN = { 0.1, 1, 0.1 },
    RED = { 1, 0.1, 0.1 },
    GREY = { 0.6, 0.6, 0.6 },
    ERROR = { 1, 0, 0 }
}
-- The same colors as the codes of a chat line
ns.COLOR = {}
for name, color in pairs(ns.TEXT_COLORS) do
    ns.COLOR[name] = string_format("|cFF%02X%02X%02X", math_floor(color[1] * 255 + 0.5), math_floor(color[2] * 255 + 0.5),
        math_floor(color[3] * 255 + 0.5))
end

-- What is still to do or missing, inside the white part of a chat line. The texts shared with the frames take it as their
-- todo; without one they stay plain
function ns.ToDo(text)
    return ns.COLOR.BLUE .. text .. ns.COLOR.WHITE
end
function ns.Plain(text)
    return text
end

--------------------------------------------------------------------------------
-- Saved data
--------------------------------------------------------------------------------

-- The settings' defaults (ForeverPvPGearingSettings); what each one is: SettingsList.lua
ns.DEFAULTS = {
    enabled = true,
    -- the PvP trinket is the plan's aim until it is owned (FRV-680)
    trinketFirst = true,
    -- picks not bought with Honor compete in the plan (FRV-683)
    includePicks = true,
    -- the epic pieces, made of blue ones with a seal, can be the aim; what lies in the bank pays for the plan (FRV-688)
    aimEpics = true,
    countBank = true,
    -- where a PvP item is sold, on its tooltip (FRV-775)
    soldByTooltip = true,
    -- an item's place in the plan, on its tooltip (FRV-687)
    planTooltip = true,
    -- the tracker (FRV-687); its scale and opacity in percent (ns.LIMITS)
    showTracker = true,
    lockTracker = false,
    hideTrackerInCombat = false,
    trackerScale = 100,
    trackerOpacity = 100,
    -- the Battlegrounds tab's Honor an hour counts the queues' wait (FRV-686)
    queueTime = true,
    -- battlegrounds are recorded, and those at the Honor cap left out of the averages (FRV-688)
    recordGames = true,
    leaveCapped = true,
    -- the best enchants beside a reward and in their own tab, and only those a character of the player's can make
    -- (FRV-685)
    enchantAdvice = true,
    onlyMyEnchants = false,
    -- the alerts (ns.ALERTS, FRV-682)
    alertAim = true,
    alertText = true,
    alertSound = true,
    alertSoundKit = "IG_QUEST_LIST_COMPLETE",
    alertGame = true,
    alertHonor = true,
    honorWarning = 90,
    alertMarks = true,
    marksWarning = 28,
    alertRank = true,
    -- a line at login while a Field of Honor week is open (FRV-690)
    alertWeekly = true,
    highlightAim = true
}

-- The settings that are a number: the lowest and the highest one
ns.LIMITS = {
    trackerScale = { min = 50, max = 200, unit = "%" },
    trackerOpacity = { min = 20, max = 100, unit = "%" },
    -- percent of the Honor (or Reals) one can hold, and marks of one battleground (of ns.MAX_MARKS)
    honorWarning = { min = 50, max = 100, unit = "%" },
    marksWarning = { min = 10, max = 30 }
}

-- The format of ForeverPvPGearingDB: { version, characters = { ["<realm>-<name>"] = {} }, prices = {} }; what a
-- character's table and a price hold: AGENTS.md, Saved data
ns.DB_VERSION = 1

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

-- The items' names kept in the saved data (Names.lua): { [item] = { name, quality, link } }. They are in one language of the
-- client, another one starts anew
function ns.SavedNames(store, locale)
    local names = store.names
    if type(names) ~= "table" or type(names.items) ~= "table" or names.locale ~= locale then
        names = { locale = locale, items = {} }
        store.names = names
    end
    for id, item in pairs(names.items) do
        if type(item) ~= "table" or type(item.name) ~= "string" then
            names.items[id] = nil
        end
    end
    return names.items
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

-- The server's number and the name in a character's key, nil for anything else
function ns.KeyParts(key)
    if type(key) ~= "string" then
        return nil
    end
    return key:match("^(%d+)%-(.+)$")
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

-- Whether nothing but the GUID is saved of a character
local function IsEmpty(char)
    for field in pairs(char) do
        if field ~= "guid" then
            return false
        end
    end
    return true
end

-- Take the saved table of the character with this GUID out of where it was kept: under a name it had before, or in
-- store.replaced. One saved before tables had a GUID is known by its former names (a list). Of several the one read last
local function TakeFormer(store, key, guid, former)
    local from, at, newest
    local function Consider(tables, index)
        local time = tonumber(tables[index].time) or 0
        if not from or time > newest then
            from, at, newest = tables, index, time
        end
    end
    for other, char in pairs(store.characters) do
        if other ~= key and type(char) == "table" and char.guid == guid then
            Consider(store.characters, other)
        end
    end
    if type(store.replaced) == "table" and type(store.replaced[guid]) == "table" then
        Consider(store.replaced, guid)
    end
    if not from then
        for _, name in ipairs(former) do
            local other = ns.CharacterKey(guid, name)
            local char = store.characters[other]
            if other ~= key and type(char) == "table" and char.guid == nil then
                Consider(store.characters, other)
            end
        end
    end
    if not from then
        return nil
    end
    local char = from[at]
    from[at] = nil
    return char
end

-- The table of the character that logs in (FRV-1089), found by its GUID: a renamed character's moves to its new key, and
-- another character's under this key (deleted, or renamed and not seen since) makes way into store.replaced, by its
-- GUID. One saved without a GUID is taken for this character's
function ns.ClaimCharacter(store, key, guid, former)
    local characters = store.characters
    local char = characters[key]
    if type(char) == "table" and type(char.guid) == "string" and char.guid ~= guid then
        if not IsEmpty(char) then
            store.replaced = type(store.replaced) == "table" and store.replaced or {}
            store.replaced[char.guid] = char
        end
        characters[key], char = nil, nil
    end
    if type(char) ~= "table" or IsEmpty(char) then
        characters[key] = TakeFormer(store, key, guid, former) or char
    end
    char = ns.CharacterTable(store, key)
    char.guid = guid
    return char
end

--------------------------------------------------------------------------------
-- The rewards
--------------------------------------------------------------------------------

-- The order the slots are listed in
ns.SLOT_ORDER = { "head", "shoulder", "chest", "wrist", "hands", "waist", "legs", "feet", "trinket", "back", "neck",
    "onehand", "mainhand", "offhand", "twohand", "ranged", "shield", "held" }
ns.KIND_ORDER = { "armor", "seal", "accessory", "weapon" }

-- [seal item] = its slot, [mark item] = its battleground, [epic armor piece] = the blue one it is made of,
-- [instance map] = its battleground, [battleground] = its mark item
ns.SEAL_SLOT, ns.MARK_BATTLEGROUND, ns.BLUE_OF, ns.MAP_BATTLEGROUND, ns.BATTLEGROUND_MARK = {}, {}, {}, {}, {}
for slot, seal in pairs(ns.SEALS) do
    ns.SEAL_SLOT[seal.item] = slot
end
for _, mark in ipairs(ns.MARKS) do
    ns.MARK_BATTLEGROUND[mark.item] = mark.battleground
    ns.MAP_BATTLEGROUND[mark.map] = mark.battleground
    ns.BATTLEGROUND_MARK[mark.battleground] = mark.item
end
for id, item in pairs(ns.ITEMS) do
    if item.epic then
        ns.BLUE_OF[item.epic] = id
    end
end

-- The items a reading of the bags counts: rewards, seals, marks, the picks Honor does not buy and what their quests ask
function ns.IsTracked(id)
    return (ns.ITEMS[id] or ns.SEAL_SLOT[id] or ns.MARK_BATTLEGROUND[id] or ns.PICKS[id] or ns.QUEST_ITEMS[id]) ~= nil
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

-- What an item costs: the price a vendor showed, else the shipped one; nil for an item without one
function ns.PriceOf(prices, id)
    local seen = type(prices) == "table" and prices[id]
    if type(seen) == "table" and type(seen.honor) == "number" then
        return seen
    end
    local kind, slot = ns.KindOf(id)
    return kind and ns.PRICES[kind][slot]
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

-- Copper as text: "1g 50s"
local function CoinsText(copper)
    local L, coins = ns.L, {}
    for _, coin in ipairs({ { 10000, L.PRICE_GOLD }, { 100, L.PRICE_SILVER }, { 1, L.PRICE_COPPER } }) do
        local count = math_floor(copper / coin[1])
        copper = copper - count * coin[1]
        if count > 0 then
            coins[#coins + 1] = string_format(coin[2], ns.Thousands(count))
        end
    end
    return table_concat(coins, " ")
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
    if (price.gold or 0) > 0 then
        parts[#parts + 1] = CoinsText(price.gold)
    end
    return table_concat(parts, " + ")
end

-- A price as short text, for a tooltip: "10 WSG Marks + 7,500 Honor"
function ns.ShortPriceText(price)
    local L, parts = ns.L, {}
    for _, mark in ipairs(ns.MARKS) do
        local count = (price.marks or {})[mark.item]
        if count then
            parts[#parts + 1] = string_format(count == 1 and L.SHORT_MARK or L.SHORT_MARKS, count,
                L.BATTLEGROUNDS_SHORT[mark.battleground])
        end
    end
    if (price.honor or 0) > 0 then
        parts[#parts + 1] = string_format(L.PRICE_HONOR, ns.Thousands(price.honor))
    end
    if (price.gold or 0) > 0 then
        parts[#parts + 1] = CoinsText(price.gold)
    end
    return table_concat(parts, " + ")
end

-- Whether a class (its bit) is in a mask of classes; no mask: every class
local function HasClass(mask, bit)
    return not mask or math_floor(mask / bit) % 2 == 1
end

-- Whether a class of a faction can use a reward
function ns.IsForClass(id, class, faction)
    local item, bit = ns.ITEMS[id], ns.CLASS_BITS[class]
    return item ~= nil and bit ~= nil and item.faction == faction and HasClass(item.classes, bit)
end

-- The prices of everything a class of a faction can buy, in the order of the kinds and slots: { { kind, slot, price },
-- ... }. Items of one slot at one price are one line
function ns.PriceList(prices, class, faction)
    local lines, byKey = {}, {}
    local function Add(id)
        local kind, slot = ns.KindOf(id)
        if not kind then
            return
        end
        local price = ns.PriceOf(prices, id)
        local key = kind .. slot .. ns.PriceText(price)
        if not byKey[key] then
            byKey[key], lines[#lines + 1] = true, { kind = kind, slot = slot, price = price }
        end
    end
    for id in pairs(ns.ITEMS) do
        if ns.IsForClass(id, class, faction) then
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

-- What a character holds: { [item] = how many } of the items tracked (ns.IsTracked) worn, in the bags and in the bank
-- (as last read); noBank: without the bank
function ns.HeldItems(char, noBank)
    local held = {}
    for _, link in pairs(char.worn or {}) do
        local id = ns.LinkItem(link)
        if id and ns.IsTracked(id) then
            held[id] = (held[id] or 0) + 1
        end
    end
    for _, place in ipairs({ char.bags or {}, not noBank and char.bank or {} }) do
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
-- the other for PURCHASE_WAIT seconds (watch.since is set meanwhile); then it was none (an item bought back for gold).
-- prices: the ones seen at vendors (ns.PriceOf). More Honor gone than the items cost is the first half of another purchase
function ns.StepWatch(watch, reading, now, prices)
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
        local left = watch.honor
        for _, item in ipairs(bought) do
            local price = ns.PriceOf(prices, item.item)
            -- without its price the item explains all that is gone
            left = price and price.honor and left - price.honor * item.count or reading.honor
        end
        watch.honor, watch.held = math_max(left, reading.honor), Copy(reading.held)
        watch.since = watch.honor > reading.honor and now or nil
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

-- Keep a reading of the total Rank Points in weeks: { [the week's end, epoch seconds] = { start, last, partial, missed,
-- drop } }. A week starts where the week before it ended. The first one read, and one after weeks without a reading, is
-- partial: how it began is not known, so it starts at its first reading; missed = what came in since the last one before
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
        local last = before and weeks[before].last
        if last and weekEnd - before < 1.5 * WEEK then
            week = { start = last, last = last }
        else
            week = { start = last or before and weeks[before].start or total, partial = true }
        end
        weeks[weekEnd] = week
    end
    -- a new season starts again from nothing; one low reading alone (drop) may be one the client had not loaded
    if total < week.start then
        if not week.drop then
            week.drop = total
            return
        end
        week.start = math_min(week.drop, total)
    elseif week.partial and not week.last then
        week.missed = total > week.start and total - week.start or nil
        week.start = total
    end
    week.drop = nil
    week.last = total
end

-- The Rank Points gained per week, and over how many whole weeks: the average of the last weeks before the running one
-- (weekEnd), a week without a reading counted as 0 and what came in then with the week read next. Before the first whole
-- week it is the most one week has shown so far and 0 weeks; nil when nothing is known
function ns.RankPace(weeks, weekEnd)
    local gains, oldest, most = {}, nil, 0
    for at, week in pairs(weeks or {}) do
        local ago = math_floor((weekEnd - at) / WEEK + 0.5)
        -- 0.2.1 could save a week without its last reading
        local gain = (week.last or week.start) - week.start
        gains[ago] = gain + (week.missed or 0)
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
-- Battleground games (FRV-679)
--------------------------------------------------------------------------------

-- A character keeps its newest games only
ns.MAX_GAMES = 500
-- A character can carry this many marks of one battleground: a game that fills them pays less than it would
ns.MAX_MARKS = 30

-- What a game is measured by, from a character's last reading: { honor, honorCap, rank, rankCap = this week's, marks =
-- { [mark] = in the bags and the bank (noBank: in the bags alone) } }
function ns.GameReading(char, noBank)
    local honor, rank, marks, bank = char.honor or {}, char.rank or {}, {}, not noBank and char.bank or {}
    for _, mark in ipairs(ns.MARKS) do
        marks[mark.item] = ((char.bags or {})[mark.item] or 0) + (bank[mark.item] or 0)
    end
    return { honor = honor.amount, honorCap = honor.cap, rank = rank.total, rankCap = rank.weekCap, marks = marks }
end

-- A game that begins. before: the reading as the player enters; it stays in the game while it runs (AGENTS.md, Saved
-- data), so a /reload inside does not lose it
function ns.StartGame(battleground, now, before)
    return { battleground = battleground, entered = now, seen = now, before = before, last = before }
end

-- The Rank Points a game gave until a reading. Fewer than before are ones the client has not loaded
local function ReadRank(game, before, reading)
    if reading.rank and before.rank and reading.rank >= before.rank then
        game.rank = reading.rank - before.rank
        game.rankCapped = reading.rankCap ~= nil and reading.rank >= reading.rankCap or nil
    end
end

-- Another reading of a game. What it gave is what is there now against before. Returns false, the game left as it was,
-- once Honor or a mark got less: the player has spent something, so the reading is not the game's any more
function ns.ReadGame(game, reading, now)
    local before, last = game.before, game.last
    if reading.honor and last.honor and reading.honor < last.honor then
        return false
    end
    for mark, count in pairs(last.marks) do
        if (reading.marks[mark] or 0) < count then
            return false
        end
    end
    if reading.honor and before.honor then
        game.honor = reading.honor - before.honor
        game.capped = reading.honorCap ~= nil and reading.honor >= reading.honorCap or nil
    end
    ReadRank(game, before, reading)
    game.marks, game.marksFull = nil, nil
    for mark, count in pairs(reading.marks) do
        if count > (before.marks[mark] or 0) then
            game.marks = game.marks or {}
            game.marks[mark] = count - (before.marks[mark] or 0)
        end
        if count >= ns.MAX_MARKS and mark == ns.BATTLEGROUND_MARK[game.battleground] then
            game.marksFull = true
        end
    end
    game.last, game.seen = reading, now
    return true
end

-- Who won: "win", "loss" or "draw" from the sides the client names (0 Horde, 1 Alliance), "unknown" when it names none.
-- winners and sides are lists of answers, false for a missing one; the first that is a side counts
function ns.GameResult(winners, sides)
    local function Side(answers)
        local told = false
        for _, answer in ipairs(answers) do
            if answer == 0 or answer == 1 then
                return answer, true
            end
            told = told or answer ~= false
        end
        return nil, told
    end
    local winner, told = Side(winners)
    local side = Side(sides)
    if winner and side then
        return winner == side and "win" or "loss"
    end
    return told and not winner and "draw" or "unknown"
end

-- The fields of the player's own scoreboard row that are kept, by their name in the client's answer
ns.SCORE_FIELDS = { killingBlows = "kills", honorableKills = "honorable", deaths = "deaths", damageDone = "damage",
    healingDone = "healing" }

-- Keep the player's scoreboard row in a game: each field only when it is a number that isHidden does not call hidden.
-- Returns whether every one was
function ns.KeepScore(game, row, isHidden)
    local all = true
    for field, name in pairs(ns.SCORE_FIELDS) do
        local value = row[field]
        if not isHidden(value) and type(value) == "number" then
            game[name] = value
        else
            all = false
        end
    end
    return all
end

-- [field] = the name under which the player's place by it is kept
local PLACES = { damageDone = "damagePlace", healingDone = "healingPlace" }

-- Keep the player's place in the own team by damage and healing (FRV-1163): 1 = the most, equal numbers share the better
-- place, and team = of how many. Nothing dealt or healed has no place. own: the player's row, rows: the scoreboard's.
-- Returns false, nothing kept, while a number of the own team is hidden: a place among only some of them would be wrong
function ns.KeepPlaces(game, rows, own, isHidden)
    if isHidden(own.faction) or own.faction == nil then
        return false
    end
    local team, better = 0, {}
    for _, row in ipairs(rows) do
        if isHidden(row.faction) then
            return false
        elseif row.faction == own.faction then
            team = team + 1
            for field in pairs(PLACES) do
                local value, mine = row[field], own[field]
                if isHidden(value) or isHidden(mine) or type(value) ~= "number" or type(mine) ~= "number" then
                    return false
                end
                better[field] = (better[field] or 0) + (value > mine and 1 or 0)
            end
        end
    end
    if team == 0 then
        return false
    end
    game.team = team
    for field, name in pairs(PLACES) do
        game[name] = own[field] > 0 and better[field] + 1 or nil
    end
    return true
end

-- A game that is over, put at the end of games (the oldest above MAX_GAMES go). left: when the player left it. Returns
-- the saved game and what its late readings are compared with ({ before, last })
function ns.EndGame(games, game, left)
    local rest = { before = game.before, last = game.last }
    game.left = math_max(left, game.entered)
    game.result = game.result or "left"
    game.before, game.last, game.seen = nil, nil, nil
    games[#games + 1] = game
    while #games > ns.MAX_GAMES do
        table_remove(games, 1)
    end
    return game, rest
end

-- A reading after the player has left: marks and the end's Honor can be told late. False once the player has spent some or
-- handed marks in (rest.spent): then only its Rank Points still count, which neither changes (FRV-1255)
function ns.ReadGameLate(game, rest, reading)
    if not rest.spent then
        game.before, game.last = rest.before, rest.last
        rest.spent = not ns.ReadGame(game, reading)
        rest.last = game.last
        game.before, game.last = nil, nil
    end
    if rest.spent then
        ReadRank(game, rest.before, reading)
    end
    return not rest.spent
end

--------------------------------------------------------------------------------
-- What the games pay (FRV-679)
--------------------------------------------------------------------------------

-- The newest games of a battleground the rates are made of, and from how many played to their end on they count alone
ns.RATE_GAMES = 20
ns.RATE_KNOWN = 3
-- The built-in estimate until then: the marks for a win and for any other end (what other players report), and the share
-- of wins before the player's own is known
local MARKS_WIN, MARKS_LOSS, WIN_SHARE = 3, 1, 0.5

-- The wait for the i-th game in seconds, nil when it was not read: only what was waited after the game before, so a
-- queue that ran during that one is not counted twice
local function GameWait(games, i)
    local game, before = games[i], games[i - 1]
    if not game.queue then
        return nil
    end
    return math_max(0, math_min(game.queue, before and game.entered - before.left or game.queue))
end

-- What the newest games of a battleground (nil: of all) gave, or with since (epoch seconds) every one entered from then
-- on: { games, wins, losses, draws, left, known, winRate (nil without a result), minutes = in a game, wait = minutes in
-- its queue, honor, rank, marks }, the last three { game = a game's average, hour, queued = an hour with the queue's
-- wait, count = the games it is made of }, nil when no game tells it, and capped = { honor, rank, marks }, how many games
-- are left out of each. Games at the Honor cap do not count for Honor
-- (withCapped: they do), those at the week's Rank Point cap not for Rank Points, and those that filled the marks not for
-- marks. When none of the games has its wait read, averageWait (minutes, that of all battlegrounds) stands in for it and
-- waitEstimate is true (FRV-1162); without one either wait is nil and queued is the same as hour
function ns.GameRates(games, battleground, since, withCapped, averageWait)
    local capped = { honor = 0, rank = 0, marks = 0 }
    local rates = { games = 0, wins = 0, losses = 0, draws = 0, left = 0, capped = capped }
    local sums = { honor = { 0, 0, 0 }, rank = { 0, 0, 0 }, marks = { 0, 0, 0 } }
    local hours, wait, waits = 0, 0, 0
    local function Add(sum, amount, time)
        sum[1], sum[2], sum[3] = sum[1] + amount, sum[2] + time, sum[3] + 1
    end
    for i = #games, 1, -1 do
        local game = games[i]
        if (not battleground or game.battleground == battleground) and game.entered >= (since or 0) then
            rates.games = rates.games + 1
            local result = ({ win = "wins", loss = "losses", draw = "draws", left = "left" })[game.result]
            if result then
                rates[result] = rates[result] + 1
            end
            local time, waited = (game.left - game.entered) / 3600, GameWait(games, i)
            hours = hours + time
            if waited then
                wait, waits = wait + waited / 3600, waits + 1
            end
            if game.honor and (withCapped or not game.capped) then
                Add(sums.honor, game.honor, time)
            end
            if game.rank and not game.rankCapped then
                Add(sums.rank, game.rank, time)
            end
            if not game.marksFull then
                local marks = 0
                for _, count in pairs(game.marks or {}) do
                    marks = marks + count
                end
                Add(sums.marks, marks, time)
            end
            capped.honor = capped.honor + (game.capped and not withCapped and 1 or 0)
            capped.rank = capped.rank + (game.rankCapped and 1 or 0)
            capped.marks = capped.marks + (game.marksFull and 1 or 0)
            if not since and rates.games == ns.RATE_GAMES then
                break
            end
        end
    end
    rates.known = rates.games - rates.left >= ns.RATE_KNOWN
    local decided = rates.wins + rates.losses + rates.draws
    rates.winRate = decided > 0 and rates.wins / decided or nil
    if rates.games > 0 then
        rates.minutes = hours * 60 / rates.games
    end
    if waits > 0 then
        rates.wait = wait / waits * 60
    elseif rates.games > 0 and averageWait then
        rates.wait, rates.waitEstimate = averageWait, true
    end
    for name, sum in pairs(sums) do
        local amount, time, count = sum[1], sum[2], sum[3]
        if count > 0 and time > 0 then
            rates[name] = { game = amount / count, hour = amount / time,
                queued = amount / (time + count * (rates.wait or 0) / 60), count = count }
        end
    end
    return rates
end

-- The rates of every battleground and of all together: { [battleground] = ns.GameRates, all = ... }. Each battleground
-- counts the average wait of all while its own was never read, and has estimate = the marks of a game by the built-in
-- estimate and the player's share of wins, for as long as its own games do not tell them. withCapped: as ns.GameRates
function ns.AllRates(games, withCapped)
    local all = ns.GameRates(games, nil, nil, withCapped)
    local rates = { all = all }
    local share = all.known and all.winRate or WIN_SHARE
    for _, mark in ipairs(ns.MARKS) do
        local one = ns.GameRates(games, mark.battleground, nil, withCapped, all.wait)
        one.estimate = MARKS_WIN * share + MARKS_LOSS * (1 - share)
        rates[mark.battleground] = one
    end
    return rates
end

-- The hours of battlegrounds a week, queues counted, over at most the last PACE_WEEKS weeks, and whether they are
-- measured: before the first week since the oldest game is over they are at least the built-in 10
local WEEK_HOURS, LEAST_WEEK_HOURS = 10, 1
function ns.WeekHours(games, now)
    local since, hours = now - PACE_WEEKS * WEEK, 0
    for i, game in ipairs(games) do
        if game.entered >= since then
            hours = hours + (game.left - game.entered + (GameWait(games, i) or 0)) / 3600
        end
    end
    local weeks = games[1] and math_min(PACE_WEEKS, (now - games[1].entered) / WEEK) or 0
    if weeks < 1 then
        return math_max(WEEK_HOURS, hours), false
    end
    return math_max(LEAST_WEEK_HOURS, hours / weeks), true
end

--------------------------------------------------------------------------------
-- The game's sounds, for the alert's (FRV-688)
--------------------------------------------------------------------------------

-- Words a sound's name keeps in capitals
local SOUND_ACRONYMS = { UI = true, IG = true, GS = true, PVP = true, LFG = true, NPC = true, AH = true }

-- A SOUNDKIT key as a readable name: "RAID_WARNING" -> "Raid Warning"
function ns.SoundName(key)
    local words = {}
    for word in key:gmatch("[^_]+") do
        words[#words + 1] = SOUND_ACRONYMS[word:upper()] and word:upper() or word:sub(1, 1):upper() .. word:sub(2):lower()
    end
    return table_concat(words, " ")
end

-- Every sound of a SOUNDKIT table, A-Z: { { key, name }, ... }
function ns.SoundList(soundKit)
    local list = {}
    for key, id in pairs(type(soundKit) == "table" and soundKit or {}) do
        if type(key) == "string" and type(id) == "number" then
            list[#list + 1] = { key = key, name = ns.SoundName(key) }
        end
    end
    table_sort(list, function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.key < b.key
    end)
    return list
end

--------------------------------------------------------------------------------
-- Enchants (FRV-684)
--------------------------------------------------------------------------------

-- The best enchants of a slot that are shown
ns.TOP_ENCHANTS = 3

-- [enchantment] = the first of its spells in ns.ENCHANTS (the amounts are the enchantment's, so any of them will do)
ns.ENCHANT_SPELL = {}
for spell, enchant in pairs(ns.ENCHANTS) do
    ns.ENCHANT_SPELL[enchant.enchant] = math_min(ns.ENCHANT_SPELL[enchant.enchant] or spell, spell)
end

-- [slot of Data/Items.lua] = the one Data/Enchants.lua names it by, where the two differ
local ENCHANT_SLOT = { mainhand = "onehand", offhand = "onehand" }
function ns.EnchantSlot(slot)
    return ENCHANT_SLOT[slot] or slot
end
-- The slots an enchant goes on, in the order they are listed
ns.ENCHANT_SLOTS = { "head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs", "feet", "onehand",
    "twohand", "ranged", "shield", "held" }

-- How a profile fights: "ranged", "magic" or "melee"
function ns.FighterOf(profile)
    local weights = ns.WEIGHTS[profile].stats
    return weights.RANGED_DPS and "ranged" or weights.SPELL_POWER and "magic" or "melee"
end

-- [a chance or speed of one kind of attack] = the stat it is, and who has it
local PERCENTS = {
    CRIT_PERCENT = { "CRIT_RATING", melee = true, ranged = true },
    SPELL_CRIT_PERCENT = { "CRIT_RATING", magic = true },
    HIT_PERCENT = { "HIT_RATING", melee = true, ranged = true },
    SPELL_HIT_PERCENT = { "HIT_RATING", magic = true },
    HASTE_PERCENT = { "HASTE_RATING", melee = true, ranged = true },
    MELEE_HASTE_PERCENT = { "HASTE_RATING", melee = true },
    RANGED_HASTE_PERCENT = { "HASTE_RATING", ranged = true },
    SPELL_HASTE_PERCENT = { "HASTE_RATING", magic = true },
    DODGE_PERCENT = { "DODGE_RATING", melee = true, ranged = true, magic = true }
}

-- An enchant's stats as ns.StatsValue knows them, for a profile and class: a percent as its rating, weapon damage as
-- damage per second, health and mana as the stat that gives them, a school only for who uses it. own: only for a Pawn
-- scale, { [a spell chance] = true } for those it weighs apart from the other attacks' (they keep their name, as every
-- school does: the scale says what it is worth)
function ns.EnchantStats(spell, slot, profile, class, own)
    local stats, fighter = {}, ns.FighterOf(profile)
    local function Add(stat, amount)
        stats[stat] = (stats[stat] or 0) + amount
    end
    for stat, amount in pairs(ns.ENCHANTS[spell].stats) do
        local percent, school = PERCENTS[stat], stat:match("^(%u+)_DAMAGE$")
        if own and (school or own[stat]) then
            Add(stat, amount)
        elseif percent then
            if percent[fighter] then
                Add(percent[1], amount * ns.RATINGS[percent[1]])
            end
        elseif stat == "WEAPON_DAMAGE" then
            Add(slot == "ranged" and "RANGED_DPS" or "MELEE_DPS", amount / (ns.WEAPON_SPEEDS[slot] or 1))
        elseif school then
            if (ns.CLASS_SCHOOLS[class] or {})[school] then
                Add("SPELL_DAMAGE_DONE", amount)
            end
        elseif ns.STAT_AS[stat] then
            Add(ns.STAT_AS[stat][1], amount / ns.STAT_AS[stat][2])
        else
            Add(stat, amount)
        end
    end
    return stats
end

-- What an enchant is worth in a slot, nil while its amount is not known. by: { profile = the built-in one (for a Pawn
-- scale the one that fights as the scale does), class, worth = a function giving stats their points (nil: the
-- profile's), own = as ns.EnchantStats takes it, factor = how those points compare with the profile's (nil: 1) }
function ns.EnchantValue(spell, slot, by)
    local enchant = ns.ENCHANTS[spell]
    local flat = ns.ENCHANT_VALUES[enchant.enchant]
    if enchant.unknown and not flat then
        return nil
    end
    local stats = ns.EnchantStats(spell, slot, by.profile, by.class, by.own)
    local value = by.worth and by.worth(stats) or ns.StatsValue(stats, ns.WEIGHTS[by.profile].stats)
    if type(flat) == "table" then
        flat = flat[by.profile]
    end
    return value + (flat or 0) * (by.factor or 1)
end

-- Two values this close are the same
local SAME_VALUE = 0.001

-- The enchants of a slot for a class, the best first: { { spell, value }, ... }; of the same worth the lower skill
-- comes first, one from a quest or a drop last. Those whose amount is not known follow without a value, those worth
-- nothing are left out, and so are those of content that is not open (ns.ENCHANTS_NOT_OPEN); notOpen: only these.
-- kind: the weapon's subclass (nil: any); allowed(spell): whether one may be listed (nil: all)
function ns.RankEnchants(slot, by, kind, allowed, notOpen)
    slot = ns.EnchantSlot(slot)
    local list, bit = {}, ns.CLASS_BITS[by.class]
    for spell, enchant in pairs(ns.ENCHANTS) do
        local fits = HasClass(enchant.classes, bit or 1) and (not (enchant.kinds and kind) or enchant.kinds[kind])
            and (ns.ENCHANTS_NOT_OPEN[spell] ~= nil) == (notOpen == true)
        for _, place in ipairs(fits and enchant.slots or {}) do
            if place == slot and (not allowed or allowed(spell)) then
                local value = ns.EnchantValue(spell, slot, by)
                if not value or value > SAME_VALUE then
                    -- whole steps, so that the order is one
                    list[#list + 1] = { spell = spell, value = value, skill = enchant.skill or math_huge,
                        step = value and math_floor(value / SAME_VALUE + 0.5) or -1 }
                end
            end
        end
    end
    table_sort(list, function(a, b)
        if a.step ~= b.step then
            return a.step > b.step
        elseif a.skill ~= b.skill then
            return a.skill < b.skill
        end
        return a.spell < b.spell
    end)
    for _, entry in ipairs(list) do
        entry.skill, entry.step = nil, nil
    end
    return list
end

-- The enchantment an item's link carries, nil for none
function ns.LinkEnchant(link)
    local enchant = type(link) == "string" and tonumber(link:match("item:%d+:(%d+)"))
    return enchant and enchant > 0 and enchant or nil
end

-- How a worn piece stands: "none" (no enchant on it), "better" (there is a better one), "done" (it has the best one, or
-- one of content that is not open where nothing else is worth anything), or
-- "unknown" (nobody knows what the one on it is worth, or there is none to compare it with). Also the slot's best
-- enchant ({ spell, value }), nil for none
function ns.EnchantStatus(link, slot, by, kind, allowed)
    local best = ns.RankEnchants(slot, by, kind, allowed)[1]
    if best and not best.value then
        best = nil
    end
    local enchant = ns.LinkEnchant(link)
    if not enchant then
        return "none", best
    end
    local spell = ns.ENCHANT_SPELL[enchant]
    local value = spell and ns.EnchantValue(spell, ns.EnchantSlot(slot), by)
    if value and value > SAME_VALUE and not best and ns.ENCHANTS_NOT_OPEN[spell] then
        -- from content that is not open: what can be had now has nothing for this slot
        return "done"
    end
    if not (value and best) then
        return "unknown", best
    end
    return best.value > value + SAME_VALUE and "better" or "done", best
end

-- The best enchant of a slot when it is worth more than the one on the item, nil when it is not, or when nobody knows
-- what the one on it is worth
function ns.BetterEnchant(link, slot, by, kind, allowed)
    local status, best = ns.EnchantStatus(link, slot, by, kind, allowed)
    return (status == "none" or status == "better") and best or nil
end

--------------------------------------------------------------------------------
-- /fpg
--------------------------------------------------------------------------------

-- What a typed /fpg asks for: the subcommand's entry and its arguments, or nil with "unknown" or "arguments" and the
-- word typed. Nothing typed is the entry "". An entry's args: how many words it takes, "text" for one or more as one text,
-- "any" for that or none
function ns.ParseCommand(text, subcommands)
    text = string_lower(strtrim(text or ""))
    if text == "" then
        return subcommands[""], ""
    end
    local word, args = strsplit(" ", text, 2)
    args = strtrim(args or "")
    local command = subcommands[word]
    if not command then
        return nil, "unknown", word
    end
    local count = args == "" and 0 or select("#", strsplit(" ", args))
    local wrong = command.args ~= "any" and count ~= command.args
    if command.args == "text" then
        wrong = count == 0
    end
    if wrong then
        return nil, "arguments", word
    end
    return command, args
end

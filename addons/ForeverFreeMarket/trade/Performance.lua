local _, FM = ...

-- Numbers of the Profit tab (ui/Performance.lua): your Realized result at the end of each day, week or month and
-- what happened in it. Realized result = the AH's money (sales after the cut and their deposit back, less purchases,
-- won auctions and deposits paid) + what you hold from the AH at what it cost you (FRV-106, trade/Basis.lua: the
-- units you bought there, the units you crafted from them at their materials' cost, your running auctions'
-- deposits, the money of sold auctions on its way). So buying, crafting and posting don't move it; a sale moves it
-- by its money less what its units cost, a lost deposit and bought units that left without a sale by what they
-- cost; loot, quests and trainers never count (vendors: below). The line starts at 0 at the first dot shown. What happened:
-- what sold, what you bought, what expired unsold and the real losses (sold under what it cost, paid over the usual
-- price, lost deposits).
--
-- Vendors (1.134, FRV-469, scan/Vendor.lua R.vendor): a unit you bought on the AH (or crafted from what you bought
-- there) and sold to a vendor counts as sold at the vendor's money against what it cost, at the sale, in both views
-- (it is no own use); a unit you bought from a vendor and sold on the AH counts against the vendor's price at its sale
-- (a vendor flip). Looted units sold to a vendor, and the vendor units you never sell on the AH, still count nothing.
--
-- Your own use (1.130, FRV-467, "Ignore non-profit purchases", checked by default): only crafting and flipping count.
-- A purchase whose units nobody lists again, nor crafts into something listed (FM.OwnUse below, from the units' fates
-- of trade/Basis.lua), leaves the tab: out of the AH's money, Bought and "Paid over the usual price", and out of what
-- you hold. Unchecked, every purchase counts as it did before; the two views are two series, each with its own key.
--
-- What you held, over time: from the first reading of 1.38 on (what it saw ends in the rule, scan/Worth.lua) the readings
-- of what you really hold, step by step; before it the logs alone (the cost of the lots and the deposits out,
-- FM.BasisBook's HeldAt): the readings of 1.15 to 1.37 counted units at the usual AH price and a sold stack's
-- money several times over, and what your bags held then is not saved, so they no longer count. The step from the
-- logs onto the first reading counts nothing.
--
-- One character or all of them (1.24, FRV-37): with more than one character with AH logs the tab counts all your
-- characters of this realm and faction together ("All characters", the default) or the logged-in one alone ("This
-- character", as before 1.24). Together: the AH's money of all of them, and what they hold together from the
-- readings' joint part (scan/Worth.lua: bought by any, held by any), so an item one character buys and another
-- sells counts as that sale against that purchase.

local Dec = FM.Dec
local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_min = math.min
local math_max = math.max
local math_abs = math.abs
local table_sort = table.sort
local table_insert = table.insert

local MAX_PERIODS = 5000 -- the periods back to the start of tracking, a bound only (a Daily of 13 years)
local MODES = {
    day = { label = "Daily", count = 30 },
    week = { label = "Weekly", count = 26 },
    month = { label = "Monthly", count = 12 }
}
FM.PERF_MODES = MODES
FM.PERF_MODE_ORDER = { "day", "week", "month" }

local OVERPAY = 1.10 -- up to 10% over the usual price is normal noise, not a loss
local EXPIRE_MATCH = 50 * 3600 -- an expired auction's mail matches a post of the item this long before it at most
local MAIL_MATCH = 12 * 3600 -- a won auction's mail matches a logged purchase this close to it
local POST_HOURS = { [1] = 2, [2] = 8, [3] = 24 }

---------------------------------------------------------------- periods (local time)

local function DayStart(t)
    local d = date("*t", t)
    d.hour, d.min, d.sec, d.isdst = 0, 0, 0, nil
    return time(d)
end

-- Start of the day, week (Monday) or month that t is in
local function Start(mode, t)
    local s = DayStart(t)
    if mode == "week" then
        local d = date("*t", s)
        d.day, d.isdst = d.day - (d.wday + 5) % 7, nil -- wday 1 = Sunday, 2 = Monday
        return time(d)
    elseif mode == "month" then
        local d = date("*t", s)
        d.day, d.isdst = 1, nil
        return time(d)
    end
    return s
end

local function NextStart(mode, s)
    local d = date("*t", s)
    if mode == "week" then
        d.day = d.day + 7
    elseif mode == "month" then
        d.month = d.month + 1
    else
        d.day = d.day + 1
    end
    d.hour, d.min, d.sec, d.isdst = 0, 0, 0, nil
    return time(d)
end
FM.PerfStart, FM.PerfNextStart = Start, NextStart

---------------------------------------------------------------- history

-- Your gold over time (for the percent of a change): { { t, copper }, ... } from the ledger's gold records and
-- the readings, oldest first
local function GoldPoints(r, char, readings)
    local points = {}
    for _, line in ipairs(type(r.gold) == "table" and r.gold or {}) do
        local stamp, who, copper = line:match("^(%w+),([^,]*),(%w+)$")
        if who == char then
            local t, c = FM.Unstamp(stamp), Dec(copper)
            if t and c then points[#points + 1] = { t, c } end
        end
    end
    for _, reading in ipairs(readings) do points[#points + 1] = { reading[1], reading[2] } end
    table_sort(points, function(a, b) return a[1] < b[1] end)
    return points
end

-- Readings of what a character holds from the AH since from: { { t, gold, held, seen, order, all, saw, n, counts,
-- reset }, ... } oldest first (1.15.0-1.15.1 readings of all items, without the "h", are left out); all, saw = what
-- all your characters held together and what that saw (1.24 on, nil before); counts = a reading of what you hold at
-- cost by the current rule (FRV-106: what it saw ends in FM.HELD_RULE) that is not left out ("x": it rose without a
-- purchase to match, scan/Worth.lua);
-- reset ("r") = the step onto it counts nothing. The others still tell your gold
local function Readings(r, char, from)
    local points = {}
    local list = type(r.worth) == "table" and r.worth[char]
    for _, line in ipairs(type(list) == "table" and list or {}) do
        local f = FM.Split(line, ",")
        local t, gold, held = FM.Unstamp(f[1]), Dec(f[2]), Dec(f[3])
        if t and t >= from and gold and held and (f[4] or ""):sub(1, 1) == "h" then
            local saw = f[6] ~= "" and f[6] or nil
            local rule = FM.HELD_RULE
            local counts = rule ~= nil and f[4]:sub(-#rule) == rule and f[7] ~= "x"
            points[#points + 1] = { t, gold, held, f[4], #points, saw and Dec(f[5]) or nil, saw, 0, counts, f[7] == "r" }
        end
    end
    -- minute stamps can tie (an anchor and the next reading): the order they were saved in decides
    table_sort(points, function(a, b) return a[1] < b[1] or (a[1] == b[1] and a[5] < b[5]) end)
    return points
end

-- The last point before t (points sorted), nil before the first
local function At(points, t)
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
    return found
end

-- Your gold at t: every character's last record before it, added up (nil before the first record)
local function GoldAt(golds, t)
    local sum
    for _, points in pairs(golds) do
        local g = At(points, t)
        if g then sum = (sum or 0) + g[2] end
    end
    return sum
end

-- The AH's money up to t: flows sorted by time with running sums
local function FlowAt(flows, t)
    local f = At(flows, t)
    return f and f[3] or 0
end

---------------------------------------------------------------- what happened

-- name -> { qty, money } into a period list
local function Add(list, name, qty, money)
    local e = list[name]
    if not e then
        e = { name = name, qty = 0, money = 0 }
        list[name] = e
    end
    e.qty = e.qty + (qty or 0)
    e.money = e.money + (money or 0)
end

local function AddLoss(p, kind, name, qty, money)
    Add(p.losses[kind], name, qty, money)
    p.lossTotal = p.lossTotal + money
end

-- Your purchases since from (R.buys "t,key,qty,total,char"), of char or without one of all your characters:
-- key -> { { t, qty, total, who, ref }, ... } and all of them. A line without a character (before 1.15.5) is its
-- writer's (FM.BuyOwner, core/Store.lua, FRV-230: until 1.63 it counted for every character, so a character made
-- later showed the first one's old purchases as a loss); who = that character, ref = the character field as the line
-- has it, which an own-gear mark of the purchase names (FM.GearRef)
local function Purchases(r, char, from)
    local byKey, all = {}, {}
    for index, line in ipairs(type(r.buys) == "table" and r.buys or {}) do
        local t, key, qty, total, ref = line:match("^(%d+),([^,]+),(%d+),(%d+),?([^,]*)$")
        t, qty, total = tonumber(t), tonumber(qty), tonumber(total)
        if t and t >= from and qty and qty > 0 and total then
            local who = FM.BuyOwner(r, t, ref)
            if who == "" or not char or who == char then
                -- id: the line, the same in every view (FM.OwnUse)
                local b = { t = t, key = key, qty = qty, total = total, who = who, ref = ref, id = "b" .. index }
                byKey[key] = byKey[key] or {}
                byKey[key][#byKey[key] + 1] = b
                all[#all + 1] = b
            end
        end
    end
    return byKey, all
end

-- Your posts since from, of char or without one of all your characters, by character and item:
-- who -> key -> { { t, qty, duration, kind }, ... } (an expired mail belongs to a post of its own character)
local function PostsOf(r, char, from, byChar)
    for index, line in ipairs(type(r.posts) == "table" and r.posts or {}) do
        local f = FM.Split(line, ",")
        if f[2] and f[3] and (not char and FM.LedgerHas(r, f[2]) or f[2] == char) then
            local t = FM.Unstamp(f[1])
            if t and t >= from then
                byChar[f[2]] = byChar[f[2]] or {}
                local byKey = byChar[f[2]]
                byKey[f[3]] = byKey[f[3]] or {}
                local list = byKey[f[3]]
                -- known: what the post or your sale mails say its deposit was (FRV-226, trade/Cost.lua)
                list[#list + 1] = { t = t, qty = Dec(f[4]) or 1, duration = tonumber(f[6]), kind = f[7],
                    known = FM.PostDepositKnown and FM.PostDepositKnown(r, index) or nil }
            end
        end
    end
end

-- At your faction's Auction House, then at the neutral ones (FRV-896)
local function Posts(r, char, from)
    local byChar = {}
    for _, ledger in ipairs(FM.Ledgers(r)) do PostsOf(ledger, char, from, byChar) end
    return byChar
end

-- The post an expired mail of t (count units) belongs to: not matched yet, posted at most EXPIRE_MATCH before
-- and ended by then; one of at least count units first, then the one whose end is nearest to the mail
local function MatchPost(list, t, count)
    if not list then return nil end
    local best, bestScore
    for _, post in ipairs(list) do
        local ends = post.t + (POST_HOURS[post.duration or 3] or 24) * 3600
        if not post.used and post.t <= t and post.t >= t - EXPIRE_MATCH and ends <= t + 3600 then
            local score = math_abs(ends - t) + ((count and post.qty < count) and 1e9 or 0)
            if not bestScore or score < bestScore then best, bestScore = post, score end
        end
    end
    if best then best.used = true end
    return best
end

-- name -> entry maps of a period into lists sorted by money (largest first)
local function Sorted(map)
    local list = {}
    for _, e in pairs(map) do list[#list + 1] = e end
    table_sort(list, function(a, b)
        if a.money ~= b.money then return a.money > b.money end
        return a.name < b.name
    end)
    return list
end

---------------------------------------------------------------- the series

-- A log's size and newest line
local function Tail(list)
    if type(list) ~= "table" then return "-" end
    return #list .. ":" .. tostring(list[#list])
end

-- The logs' size and newest line: when none changed, the periods and what happened in them stay the same
-- (char = nil: the readings of all characters)
local function Signature(r, char, mode, lastStart)
    local parts = { mode, tostring(lastStart), tostring(FM.dataVersion) }
    local worth = type(r.worth) == "table" and r.worth or {}
    if char then
        parts[#parts + 1] = Tail(worth[char])
    else
        local names = {}
        for who in pairs(worth) do names[#names + 1] = who end
        table_sort(names)
        for _, who in ipairs(names) do parts[#parts + 1] = who .. "=" .. Tail(worth[who]) end
    end
    for _, name in ipairs({ "gold", "invoices", "buys", "events", "posts", "gear", "crafts", "vendor" }) do parts[#parts + 1] = Tail(r[name]) end
    local neutral = FM.NeutralBucket()
    if neutral then parts[#parts + 1] = Tail(neutral.posts) .. "|" .. Tail(neutral.events) end
    return table.concat(parts, "|")
end

-- What the tab counts of your AH logs since cover, of char or (char = nil) of all your characters together: the
-- purchases (R.buys; own gear, FRV-93, taken out), your AH mails (a won auction that is no logged purchase's mail is
-- a purchase too: won), your posts with their deposits, the own-gear marks to take back in what you held (fixes), and
-- what you sold to and bought from vendors (vendor = { sales, buys }, FRV-469: { t, key, qty, money, who, name }).
-- trade/Basis.lua works out what your units cost from the same lists
local function Intake(r, char, cover)
    local all = char == nil
    local nameKeys = FM.NameKeys(r)
    local buysByKey, buys = Purchases(r, char, cover)
    local posts = Posts(r, char, cover)
    -- mail money counts when you read the mail (before 1.15.13: when it was sent): until then the readings still
    -- hold the auction or its sold money, and a won item isn't in your bags yet
    local invoices = {}
    for index, line in ipairs(type(r.invoices) == "table" and r.invoices or {}) do
        local f = FM.Split(line, ",")
        local sent = FM.Unstamp(f[1])
        local t = FM.Unstamp(f[11]) or sent
        if f[2] and (all or f[2] == char) and t and t >= cover then
            -- key: the mail's item, nil while its name tells none (FM.MailKey: a variant's mail is its item's, FRV-929)
            invoices[#invoices + 1] = { t = t, sent = sent, stamp = f[1], who = f[2], kind = f[3], name = f[4] or "?",
                key = FM.MailKey(nameKeys, f[4]), id = "i" .. index,
                qty = Dec(f[6]) or 1, money = Dec(f[7]) or 0, deposit = Dec(f[9]) or 0, cut = Dec(f[10]) or 0 }
        end
    end
    -- own gear (FRV-93, scan/Worth.lua): the units of a purchase one of your characters equipped leave the tab (its
    -- money, Bought, the cost of a later sale); Own takes them off a purchase of qty units, fixes keeps
    -- their marks for what you held (Build). Purchases with the same ref share its marks in order
    local gear = FM.OwnGear and FM.OwnGear(r) or {}
    local fixes = {}
    local function Own(ref, item, qty, arrival, who)
        local e = gear[ref .. "|" .. item]
        if not e or e.units <= 0 then return 0 end
        local n = math_min(qty, e.units)
        e.units = e.units - n
        if not e.fixed then
            e.fixed = true
            fixes[#fixes + 1] = { arrival = arrival, who = who, marks = e.list }
        end
        return n
    end
    -- won auctions from your mail; a commodity purchase is in the purchase log already (its mail is skipped)
    for _, inv in ipairs(invoices) do
        if inv.kind == "buyer" then
            for _, b in ipairs(inv.key and buysByKey[inv.key] or {}) do
                if not b.mailed and b.qty == inv.qty and (b.who == "" or b.who == inv.who)
                    and math_abs(b.t - inv.sent) <= MAIL_MATCH then
                    b.mailed, inv.logged = true, true
                    break
                end
            end
        end
    end
    -- a purchase of more than 16 stacks came as several mails (FM.SplitMails, core/Store.lua; FRV-113): its line takes
    -- them, until 1.40.6 each counted as a won auction and the purchase twice
    local open = {} -- key -> the buyer mails no line took
    for _, inv in ipairs(invoices) do
        local key = inv.kind == "buyer" and not inv.logged and inv.key
        if key then
            open[key] = open[key] or {}
            table_insert(open[key], inv)
        end
    end
    for key, list in pairs(open) do
        for _, b in ipairs(buysByKey[key] or {}) do
            if not b.mailed then
                local candidates = {}
                for _, inv in ipairs(list) do
                    if not inv.logged and (b.who == "" or b.who == inv.who) then candidates[#candidates + 1] = inv end
                end
                local parts = FM.SplitMails(candidates, b.qty, b.t)
                if parts then
                    b.mailed = true
                    for _, inv in ipairs(parts) do inv.logged = true end
                end
            end
        end
    end
    for _, inv in ipairs(invoices) do
        if inv.kind == "buyer" then
            local key = inv.key
            local logged = inv.logged
            local own = not logged and inv.stamp and Own(FM.GearRef("i", inv.stamp, inv.who), inv.name, inv.qty, inv.t, inv.who) or 0
            if own > 0 then
                inv.money = inv.money * (inv.qty - own) / inv.qty
                inv.qty = inv.qty - own
            end
            if not logged and inv.qty > 0 then
                inv.won = true
                if key then
                    -- taken (mailed), so the next won auction's mail of the item can't take it for a logged purchase
                    -- and drop out (FRV-75)
                    buysByKey[key] = buysByKey[key] or {}
                    table_insert(buysByKey[key], { t = inv.sent, qty = inv.qty, total = inv.money, who = inv.who, mailed = true })
                end
            end
        end
    end
    -- own gear of the purchase log (after the mails found their purchases: they match its full quantity)
    for _, b in ipairs(buys) do
        local own = Own(FM.GearRef("b", b.t, b.ref), b.key, b.qty, b.t, b.who)
        if own > 0 then
            b.total = b.total * (b.qty - own) / b.qty
            b.qty = b.qty - own
        end
    end
    -- the deposit paid at each post (it comes back with the sale)
    for _, byKey in pairs(posts) do
        for key, list in pairs(byKey) do
            for _, post in ipairs(list) do
                post.deposit = FM.PostDeposit and FM.PostDeposit(key, post.qty, post.duration, post.kind, post.known, post.t) or 0
            end
        end
    end
    -- vendors (FRV-469, scan/Vendor.lua)
    local vendor = { sales = {}, buys = {} }
    for _, line in ipairs(type(r.vendor) == "table" and r.vendor or {}) do
        local e = FM.ParseVendorLine and FM.ParseVendorLine(line)
        if e and e.qty > 0 and e.t >= cover and (all or e.who == char) then
            e.name = FM.GetName and FM.GetName(e.key) or e.key
            local list = e.kind == "s" and vendor.sales or vendor.buys
            list[#list + 1] = e
        end
    end
    return { cover = cover, nameKeys = nameKeys, buys = buys, posts = posts, invoices = invoices, fixes = fixes,
        vendor = vendor }
end
FM.PerfIntake = Intake

---------------------------------------------------------------- own use (FRV-467)

-- "Ignore non-profit purchases" (checked by default): the tab counts only what you buy to trade, by crafting or
-- flipping. A purchase's units are traded when they were listed on the AH again by any of your characters, sold, or
-- crafted into something that was (trade/Basis.lua FM.UnitFates); the rest is your own use:
--   * consumables, ammo, recipes, mounts and companion pets (by item class: C_Item.GetItemInfoInstant, no server
--     query) not listed within USE_WINDOW of their purchase: own use from then on, held or not. Forever has no toy box
--     (Blizzard_Collections does not load for it), so a toy is an item like any other below
--   * everything else (materials, gear, bags, ...) is held at cost while you hold it; once units leave your hands
--     without ever having been listed (used, worn, destroyed, crafted into something that is itself never listed)
--     they are own use
--   * a crafting station (a Camping recipe's product, a station a recipe of yours names, an item whose "Blueprint:"
--     the AddOn knows) is a cost of your crafting, as Picks plans it (FRV-362, the maintainer's answer on FRV-467):
--     never own use. Its Blueprint is a recipe like any other
--   * a unit listed after all, later than the window, is traded again with its purchase cost (point 5 of the ticket)
--   * one character's view: a unit it mailed to another of yours (R.mailed, MailedOut) keeps the rule of every
--     purchase there, as the ticket asks; all characters together it is judged like any other
-- Own use leaves the tab: its purchase is out of the AH's money, Bought and "Paid over the usual price", its units out
-- of what you held. The readings of what you held (scan/Worth.lua) counted those units from their arrival until they
-- left, so both steps are taken back as the own-gear marks' are (FRV-93): the arrival's at once, the leaving's where it
-- most likely was, since no reading tells which item left when: recipes, mounts, pets, gear and bags at once (they are
-- learned or worn), the rest evenly over the readings (your time logged in) between its lot's arrival (or the first
-- reading of what you held, when that found them) and the next lot of the same item (or now; a character you are not
-- logged in with: its last reading). Units still held count exactly: their step is taken back and stays so
local USE_WINDOW = 3600
FM.OWN_USE_WINDOW = USE_WINDOW
-- Enum.ItemClass: Consumable 0, Container 1, Weapon 2, Armor 4, Projectile 6, Recipe 9, Quiver 11, Miscellaneous 15
-- (its subclasses Companion Pets 2, Mount 5)
local USE_CLASS = { [0] = "use", [6] = "use", [9] = "learn", [1] = "wear", [2] = "wear", [4] = "wear", [11] = "wear" }
local MISC_CLASS, MISC_LEARN = 15, { [2] = true, [5] = true }

-- What an item is to the rule: "use" (consumables, ammo), "learn" (recipes, mounts, pets: both "use" and gone at once
-- when they leave), "wear" (gear, bags, quivers: gone at once), false (the rest); kept per key
local kinds = {}
local function Kind(key)
    local k = kinds[key]
    if k ~= nil then return k end
    k = false
    local id = tonumber(key)
    local instant = C_Item and C_Item.GetItemInfoInstant
    if id and instant then
        local ok, _, _, _, _, _, classID, subClassID = pcall(instant, id)
        if ok and type(classID) == "number" then
            k = USE_CLASS[classID] or (classID == MISC_CLASS and MISC_LEARN[subClassID] and "learn") or false
        end
    end
    kinds[key] = k
    return k
end
FM.OwnUseKind = Kind

-- The crafting stations among your items: a Camping recipe's product, the stations your recipes name (FRV-362,
-- trade/Sources.lua), and an item whose "Blueprint: <name>" the AddOn knows by name
local function Stations(r, nameKeys)
    local set = {}
    local sources = FM.sources or (FM.Sources and FM.Sources())
    for _, craft in pairs(type(sources) == "table" and type(sources.crafts) == "table" and sources.crafts or {}) do
        if type(craft) == "table" then
            if craft.camping and craft.key then set[craft.key] = true end
            for _, s in ipairs(type(craft.stations) == "table" and craft.stations or {}) do
                if s.key then set[s.key] = true end
            end
        end
    end
    for _, name in pairs(type(r.names) == "table" and r.names or {}) do
        local station = type(name) == "string" and name:match("^Blueprint: (.+)$")
        if station and nameKeys[station] then set[nameKeys[station]] = true end
    end
    return set
end

-- The first time in a sorted list after t, nil for none
local function After(list, t)
    local lo, hi, found = 1, #(list or {}), nil
    while lo <= hi do
        local mid = math_floor((lo + hi) / 2)
        if list[mid] > t then
            found = list[mid]
            hi = mid - 1
        else
            lo = mid + 1
        end
    end
    return found
end

-- Your purchases that were your own use, of all your characters (the rule above): { byId = { [purchase id] = { units,
-- held = units still held, gone = { { units, from, to, after, once, exact }, ... }, kind, key, name, unit } },
-- list = the same in purchase order }. held = { [key] = units } all your characters hold right now (bags, bank, mail, auctions and
-- sold auctions whose mail is not read yet), nil when not known: then no unit counts as gone (a consumable past the
-- window is held). now = the moment of the rule
function FM.OwnUse(r, now, held)
    if not FM.UnitFates then return nil end
    local intake = Intake(r, nil, FM.CoveredFrom and FM.CoveredFrom(r, nil, now) or 0)
    local book = FM.UnitFates(r, intake)
    local nameKeys = intake.nameKeys
    local stations = Stations(r, nameKeys)
    local arrivals = book.arrivals
    -- the lot units you no longer hold: the oldest of each item's lots (the newest are those held, scan/Worth.lua),
    -- those not listed first (held counts your auctions, running, sold or on their way back: OwnHeld): what is not
    -- known to be gone stays held
    if held then
        local _, _, gone = FM.LotsHeld(book.lots, book.Recipe, held)
        -- the first reading found them (it took those it did not find): they left after it
        local baseT = FM.HeldBase and FM.HeldBase(r, "*")
        local o = { each = function(lot, p, _, free)
            if free > 1e-6 then
                p.fates = p.fates or {}
                p.fates[#p.fates + 1] = { units = free, from = lot.t, to = After(arrivals[lot.key], lot.t) or now, key = lot.key,
                    after = baseT }
            end
        end }
        for key, n in pairs(gone) do FM.LotTake(book.lots[key], n, o) end
    end
    -- the units of a purchase still in its own lot and not listed
    local raw = {}
    for _, list in pairs(book.lots) do
        for _, lot in ipairs(list) do
            if lot.raw then raw[lot.raw] = (raw[lot.raw] or 0) + math_max(0, lot.qty - lot.listed) end
        end
    end
    local out = { byId = {}, list = {} }
    local function Judge(p, key, name, t, qty, total)
        if not key or stations[key] or qty <= 0 then return end
        local kind = Kind(key)
        local gone, units = {}, 0
        for _, f in ipairs(p.fates or {}) do
            if not stations[f.key] then
                local fk = Kind(f.key)
                gone[#gone + 1] = { units = f.units, from = f.from, to = f.to or f.from, after = f.after,
                    once = fk == "learn" or fk == "wear", exact = f.exact }
                units = units + f.units
            end
        end
        -- a consumable, ammo, recipe, mount or pet still held and not listed within the window: own use while held
        local heldOwn = 0
        if (kind == "use" or kind == "learn") and now - t >= USE_WINDOW then heldOwn = raw[p] or 0 end
        units = units + heldOwn
        -- what was listed or sold is traded, whatever else happened to it (a material of a product gone unlisted)
        local free = qty - math_min(qty, p.traded or 0)
        if units > free then
            local scale = free / units
            for _, g in ipairs(gone) do g.units = g.units * scale end
            heldOwn, units = heldOwn * scale, free
        end
        -- whole units: a purchase's own use is a count of what you bought
        local whole = math_floor(units + 0.5)
        if whole <= 0 then return end
        local scale = whole / units
        for _, g in ipairs(gone) do g.units = g.units * scale end
        local e = { id = p.id, units = whole, held = heldOwn * scale, gone = gone, kind = kind, key = key, name = name,
            unit = total / qty, t = t }
        out.byId[p.id] = e
        out.list[#out.list + 1] = e
    end
    for _, b in ipairs(intake.buys) do Judge(b, b.key, nil, b.t, b.qty, b.total) end
    for _, inv in ipairs(intake.invoices) do
        if inv.won then Judge(inv, inv.key, inv.name, inv.t, inv.qty, inv.money) end
    end
    table_sort(out.list, function(a, b) return a.t < b.t end)
    return out
end

-- One character's view (FRV-467): the units of its own use it mailed to another of your characters keep the rule of
-- every purchase (that character used them, not this one). R.mailed (scan/Characters.lua, 1.130 on) gives the mails.
-- A mail takes the character's units of the item from before the end of its minute, the newest first (the units you
-- hold are your newest): its purchases, traded or own use, and its crafts of the item. Not the units it still holds
-- now (the logged-in character's reading: its newest units), nor own use known to be gone before the mail (the first
-- reading did not find it, a craft that made nothing). A purchase's mailed units are the ones it did not trade first.
-- Units no logged purchase or craft can give (looted, from a vendor) take nothing: their own-use units follow the
-- rule of all your characters. Returns { [purchase] = units that stay }; char = nil: none
local function MailedOut(r, char, intake, own)
    local keep = {}
    local lines = char and type(r.mailed) == "table" and r.mailed[char]
    if type(lines) ~= "table" or #lines == 0 then return keep end
    -- the character's units of each item: its purchases and its crafts, oldest first
    local byKey = {}
    local function Add(p, key, t, qty)
        if not (key and qty > 0) then return end
        local list = byKey[key]
        if not list then
            list = {}
            byKey[key] = list
        end
        local e = p and own.byId[p.id]
        list[#list + 1] = { p = p, t = t, room = qty, sent = 0, traded = e and qty - e.units or qty, e = e }
    end
    for _, b in ipairs(intake.buys) do Add(b, b.key, b.t, b.qty) end
    for _, inv in ipairs(intake.invoices) do
        if inv.won then Add(inv, inv.key, inv.t, inv.qty) end
    end
    for _, line in ipairs(type(r.crafts) == "table" and r.crafts or {}) do
        local c = FM.ParseCraft and FM.ParseCraft(line)
        if c and c.char == char and c.t >= intake.cover then Add(nil, c.key, c.t, c.units) end
    end
    for _, list in pairs(byKey) do table_sort(list, function(a, b) return a.t < b.t end) end
    -- what the logged-in character holds now are its newest units: no mail took them
    local held = own.mine and FM.PlayerName and char == FM.PlayerName() and own.mine
    for key, list in pairs(held and byKey or {}) do
        local h = held[key] or 0
        for i = #list, 1, -1 do
            if h <= 0 then break end
            local u = math_min(list[i].room, h)
            list[i].room, h = list[i].room - u, h - u
        end
    end
    -- the own use of a purchase known to be gone before t
    local function GoneBefore(b, t)
        local n = 0
        for _, g in ipairs(b.e and b.e.gone or {}) do
            if g.exact and g.to < t then n = n + g.units end
        end
        return n
    end
    for _, line in ipairs(lines) do
        local stamp, items
        if type(line) == "string" then stamp, items = line:match("^(%w+)|(.*)$") end
        -- the end of the mail's minute (FM.Stamp): a purchase or craft of that minute came before it
        local t = stamp and FM.Unstamp(stamp)
        t = t and t + 59
        for id, count in (t and items or ""):gmatch("(%w+):(%w+)") do
            local list = byKey[tostring(Dec(id))] or {}
            local n = Dec(count) or 0
            for i = #list, 1, -1 do
                if n <= 0 then break end
                local b = list[i]
                if b.t <= t then
                    local take = math_min(math_max(0, b.room - b.sent - GoneBefore(b, t)), n)
                    b.sent, n = b.sent + take, n - take
                end
            end
        end
    end
    for _, list in pairs(byKey) do
        for _, b in ipairs(list) do
            local stay = b.e and math_min(b.e.units, math_max(0, b.sent - b.traded)) or 0
            if stay > 0 then keep[b.p] = stay end
        end
    end
    return keep
end

-- Your own use (FM.OwnUse) out of intake: each purchase loses its own-use units (its money, Bought, the over-price
-- loss, its lot), as own gear does; keep = { [purchase] = own-use units that stay, MailedOut }. Returns what the
-- readings' steps need: { { arrival, unit, units, share, e } }
local function TakeOwn(intake, own, keep)
    local out = {}
    local function Take(p, arrival, qty, money)
        local e = own.byId[p.id]
        if not (e and qty > 0) then return nil end
        local n = math_min(qty, e.units - (keep[p] or 0))
        if n <= 0 then return nil end
        local unit = money / qty
        out[#out + 1] = { arrival = arrival, unit = unit, units = n, share = n / e.units, e = e }
        return n, unit
    end
    for _, b in ipairs(intake.buys) do
        local n, unit = Take(b, b.t, b.qty, b.total)
        if n then b.qty, b.total = b.qty - n, b.total - n * unit end
    end
    for _, inv in ipairs(intake.invoices) do
        if inv.won then
            local n, unit = Take(inv, inv.t, inv.qty, inv.money)
            if n then
                inv.qty, inv.money = inv.qty - n, inv.money - n * unit
                if inv.qty <= 0 then inv.won = nil end
            end
        end
    end
    return out
end

-- Periods with the AH's money, the steps of what you held (the reading of right now is added per call), and what
-- happened in them, of char or (char = nil) of all your characters together. own = your own use (FM.OwnUse) to leave
-- out ("Ignore non-profit purchases", FRV-467), nil: every purchase counts
local function Build(r, char, mode, now, own)
    local all = char == nil
    -- only the span all logs cover: a dropped sale or deposit would show as a loss
    local cover = FM.CoveredFrom and FM.CoveredFrom(r, char, now) or 0
    -- the readings of the character, or of every character that has any (their gold; what they held below)
    local lists = {}
    if all then
        for who, list in pairs(type(r.worth) == "table" and r.worth or {}) do
            if type(list) == "table" then lists[who] = Readings(r, who, cover) end
        end
    else
        lists[char] = Readings(r, char, cover)
    end
    -- the readings that count for what you held, oldest first: { t, held, saw, reset }. One character: its own;
    -- all characters: what they held together, in one line (readings of the same minute keep the characters' order,
    -- then the order they were saved in)
    local counted = {}
    do
        local names = {}
        for who in pairs(lists) do names[#names + 1] = who end
        table_sort(names)
        for n, who in ipairs(names) do
            for _, reading in ipairs(lists[who]) do
                if reading[9] and (not all or reading[6]) then
                    counted[#counted + 1] = { t = reading[1], held = all and reading[6] or reading[3],
                        saw = all and reading[7] or reading[4], reset = reading[10], n = n, order = reading[5] }
                end
            end
        end
        table_sort(counted, function(a, b)
            if a.t ~= b.t then return a.t < b.t end
            if a.n ~= b.n then return a.n < b.n end
            return a.order < b.order
        end)
    end
    local earliest -- the first reading of any of them
    local golds = {}
    for who, list in pairs(lists) do
        local t = list[1] and list[1][1]
        if t and (not earliest or t < earliest) then earliest = t end
        golds[who] = GoldPoints(r, who, list)
    end
    local series = { mode = mode, all = all, periods = {}, heldSince = earliest, golds = golds, ignoreOwn = own and true or nil }
    local intake = Intake(r, char, cover)
    local nameKeys, buys, posts, invoices = intake.nameKeys, intake.buys, intake.posts, intake.invoices
    -- any AH purchase, post or AH mail logged of the character (or of any): without one the tab says what it will show
    -- in the graph's place (FRV-425)
    series.activity = buys[1] ~= nil or next(posts) ~= nil or invoices[1] ~= nil
    -- your own use leaves the purchases before anything counts them (FRV-467)
    local owned = own and TakeOwn(intake, own, MailedOut(r, char, intake, own)) or {}
    -- what your units cost and what the logs say you held (trade/Basis.lua; without the file, after a /reload that
    -- did not load it yet, nothing is held)
    local book = FM.BasisBook and FM.BasisBook(r, char, intake) or { cost = {}, HeldAt = function() return 0 end }
    local flows = {} -- { t, copper } of the AH's money
    for _, inv in ipairs(invoices) do
        if inv.won then flows[#flows + 1] = { inv.t, -inv.money } end
    end
    for _, byKey in pairs(posts) do
        for _, list in pairs(byKey) do
            for _, post in ipairs(list) do
                -- the deposit paid at posting: the AH's money (it comes back with the sale)
                if post.deposit > 0 then flows[#flows + 1] = { post.t, -post.deposit } end
            end
        end
    end
    for _, inv in ipairs(invoices) do
        -- the sale and its deposit back
        if inv.kind == "seller" then flows[#flows + 1] = { inv.t, inv.money - inv.cut + inv.deposit } end
    end
    for _, b in ipairs(buys) do
        if b.qty > 0 then flows[#flows + 1] = { b.t, -b.total } end
    end
    -- vendors (FRV-469): the vendor's money for the units of a sale your lots covered, and the vendor's price of the
    -- units an AH sale took from what you bought at a vendor
    local vendorSold = book.vendorSold or {}
    for _, v in ipairs(intake.vendor.sales) do
        local units = vendorSold[v] or 0
        if units > 0 then flows[#flows + 1] = { v.t, v.money * units / v.qty } end
    end
    for inv, cost in pairs(book.vendorCost or {}) do
        if cost > 0 then flows[#flows + 1] = { inv.t, -cost } end
    end
    table_sort(flows, function(a, b) return a[1] < b[1] end)
    local sum = 0
    for _, f in ipairs(flows) do
        sum = sum + f[2]
        f[3] = sum
    end
    series.flows = flows

    -- the periods back from now, starting with the one of the first AH money or reading: all of them, also those
    -- before the range shown, whose Realized result is the base of the first dot's percent (FRV-284, review round 2 of PR
    -- 119); only the last MODES[mode].count stay (the end of Build). At most MAX_PERIODS, a bound only
    local firstT = flows[1] and flows[1][1]
    if earliest and (not firstT or earliest < firstT) then firstT = earliest end
    firstT = firstT or now
    local starts = {}
    local s = Start(mode, now)
    for _ = 1, MAX_PERIODS do
        table_insert(starts, 1, s)
        if s <= firstT then break end
        s = Start(mode, s - 1)
    end
    local periods = series.periods
    for i, from in ipairs(starts) do
        local p = { from = from, to = NextStart(mode, from), sold = {}, bought = {}, expired = {},
            losses = { under = {}, over = {}, deposit = {} }, lossTotal = 0, heldDelta = 0 }
        p.flow, p.gold = FlowAt(flows, p.to), GoldAt(golds, p.to)
        periods[i] = p
    end
    local from = periods[1].from
    series.startFlow, series.startGold = FlowAt(flows, from), GoldAt(golds, from)
    -- the start of tracking: the dots' tooltips give the Realized result since then (series.before + the dot's value)
    series.since = math_max(firstT, from)

    -- which period a moment is in
    local first, last = periods[1].from, periods[#periods].to
    local function PeriodOf(t)
        if not t or t < first or t >= last then return nil end
        local lo, hi = 1, #periods
        while lo < hi do
            local mid = math_floor((lo + hi + 1) / 2)
            if periods[mid].from <= t then lo = mid else hi = mid - 1 end
        end
        return periods[lo]
    end

    -- what you held from the AH. Up to the first reading that counts (or until now without one): what the logs say,
    -- the cost of your lots and the deposits out (the readings of 1.15 to 1.37 no longer count, see the top). From it
    -- on: step by step between readings that saw the same (h, bank, mailbox; all characters: every one's), each step
    -- in the period of its later reading; that first reading is the baseline, and a step across a change of what
    -- they saw (the first look at the bank, or at another character's) or onto a reset reading counts nothing
    local switch = counted[1] and counted[1].t or now
    for _, p in ipairs(periods) do
        if p.from < switch then p.heldDelta = book.HeldAt(math_min(p.to, switch)) - book.HeldAt(p.from) end
    end
    for k = 2, #counted do
        local a, b = counted[k - 1], counted[k]
        local p = PeriodOf(b.t)
        if p and a.saw == b.saw and not b.reset then p.heldDelta = p.heldDelta + (b.held - a.held) end
    end
    -- the reading a live one is set against: its value and what it saw
    local reading = counted[#counted]
    if reading then series.lastHeld, series.lastSaw, series.lastT = reading.held, reading.saw, reading.t end
    -- and the one before it, when the step between the two counted: a live reading may rise back by a fall without
    -- a sale (FM.HeldFall)
    local earlier = counted[#counted - 1]
    if earlier and earlier.saw == reading.saw and not reading.reset then
        series.prevHeld, series.prevT = earlier.held, earlier.t
    end

    -- own gear in what you held (FRV-93): the readings counted its units, at what they cost, from when they reached
    -- you (the purchase, a won auction's mail read) until they were equipped. Both steps are taken back where they
    -- landed (the first reading at or after the moment, or the reading of right now: series.liveFix), the arrival's
    -- with the mark's value off, the equipping's with it back; none when no reading lies between them. A step that
    -- counted nothing (the first reading, a change of what it saw, a reset) is not taken back either: before the
    -- first reading the logs counted what you held, and they leave own gear out from the start. Gear the login check
    -- found worn (m.login) was equipped at a moment nobody saw, so no step is taken back for it: its steps stay where
    -- they landed (its arrival's gain and its equipping's drop add up to nothing), and a step back can neither move
    -- one into the wrong period nor take back a drop no reading had (bought and equipped before the first reading)
    series.liveFix = 0
    local function FirstFrom(t)
        local lo, hi = 1, #counted + 1
        while lo < hi do
            local mid = math_floor((lo + hi) / 2)
            if counted[mid].t >= t then hi = mid else lo = mid + 1 end
        end
        return lo
    end
    local function Fix(k, delta)
        if k > #counted then
            series.liveFix = series.liveFix + delta
            return
        end
        if k < 2 then return end
        local a, b = counted[k - 1], counted[k]
        local p = a.saw == b.saw and not b.reset and PeriodOf(b.t)
        if p then p.heldDelta = p.heldDelta + delta end
    end
    for _, fix in ipairs(intake.fixes) do
        for _, m in ipairs(fix.marks) do
            local value = m.value * m.units
            if value > 0 and not m.login then
                local kA, kM = FirstFrom(fix.arrival), FirstFrom(m.t)
                if kA ~= kM then
                    Fix(kA, -value)
                    Fix(kM, value)
                end
            end
        end
    end
    -- your own use in what you held (FRV-467, FM.OwnUse): the readings counted its units at cost from their arrival
    -- until they left. The arrival's step is taken back; the leaving's at the reading where the rule places it (at once,
    -- or spread evenly over the readings of its span: adds[k], summed from its start), none for units still held. A
    -- character you are not logged in with has no reading of right now: what it no longer holds left by its last one
    series.ownHeld = 0
    local adds = {}
    local lastK = (all or char == FM.PlayerName()) and #counted + 1 or #counted
    local function Spread(kS, kE, value)
        kE = math_min(kE, lastK)
        if kE < kS then kE = kS end
        local each = value / (kE - kS + 1)
        adds[kS] = (adds[kS] or 0) + each
        adds[kE + 1] = (adds[kE + 1] or 0) - each
    end
    for _, o in ipairs(owned) do
        local value = o.units * o.unit
        Fix(FirstFrom(o.arrival), -value)
        series.ownHeld = series.ownHeld + o.e.held * o.share * o.unit
        for _, g in ipairs(o.e.gone) do
            -- units the first reading of what you held found left after it (after); the step onto the first reading
            -- counts nothing (Fix), like their arrival's before it
            local kS = FirstFrom(g.from)
            if g.after then kS = math_max(kS, FirstFrom(g.after + 1)) end
            Spread(kS, g.once and kS or FirstFrom(g.to), g.units * o.share * o.unit)
        end
    end
    if next(adds) then
        local run = 0
        for k = 1, #counted + 1 do
            run = run + (adds[k] or 0)
            if run > 1e-6 or run < -1e-6 then Fix(k, run) end
        end
    end

    for _, inv in ipairs(invoices) do
        local p = PeriodOf(inv.t)
        if p and inv.won then
            Add(p.bought, inv.name, inv.qty, inv.money)
        elseif p and inv.kind == "seller" then
            -- sales, and the ones under what their units cost you (bought, or crafted from bought materials)
            local net = inv.money - inv.cut
            Add(p.sold, inv.name, inv.qty, net)
            -- what its units cost: from your AH lots, and the vendor's price of those you bought at a vendor (FRV-469)
            local cost = book.cost[inv]
            local vendorCost = book.vendorCost and book.vendorCost[inv]
            if vendorCost then cost = (cost or 0) + vendorCost end
            if cost and cost - net >= 1 then AddLoss(p, "under", inv.name, inv.qty, cost - net) end
        end
    end
    -- sales to a vendor of units your lots covered (FRV-469): "Item (vendor)" in Sold, under their cost a real loss
    for _, v in ipairs(intake.vendor.sales) do
        local units = vendorSold[v] or 0
        local p = units > 0 and PeriodOf(v.t)
        if p then
            local name = v.name .. " (vendor)"
            local money = v.money * units / v.qty
            Add(p.sold, name, units, money)
            local cost = book.vendorSaleCost and book.vendorSaleCost[v]
            if cost and cost - money >= 1 then AddLoss(p, "under", name, units, cost - money) end
        end
    end
    -- commodity purchases, judged against the usual price before them
    for _, b in ipairs(buys) do
        local p = b.qty > 0 and PeriodOf(b.t)
        if p then
            local name = FM.GetName and FM.GetName(b.key) or b.key
            Add(p.bought, name, b.qty, b.total)
            local fair = FM.FairPrice and FM.FairPrice(b.key, b.t, true)
            if fair then
                local over = b.total - fair * OVERPAY * b.qty
                if over >= 1 then AddLoss(p, "over", name, b.qty, over) end
            end
        end
    end
    -- auctions that expired unsold: the mail's units, their share of the post's deposit is lost
    for _, line in ipairs(type(r.events) == "table" and r.events or {}) do
        local f = FM.Split(line, ",")
        if f[2] and (all or f[2] == char) and f[3] == "mexpired" and f[4] then
            local t = FM.Unstamp(f[1])
            local p = t and t >= cover and PeriodOf(t)
            if p then
                -- the mail's subject names a stack as "Light Leather (20)"
                local name, count = f[4]:match("^(.-) %((%d+)%)$")
                name, count = name or f[4], tonumber(count)
                local key = FM.MailKey(nameKeys, name)
                local post = key and posts[f[2]] and MatchPost(posts[f[2]][key], t, count)
                local qty = count or (post and post.qty) or 0
                local deposit = post and post.deposit * math_min(qty, post.qty) / math_max(post.qty, 1)
                Add(p.expired, name, qty, deposit or 0)
                if deposit and deposit >= 1 then AddLoss(p, "deposit", name, qty, deposit) end
            end
        end
    end
    -- the range shown: the last MODES[mode].count periods; the Realized result of those before it is series.before (0 while
    -- the range holds all of tracking), the values count from the first dot shown
    local count = MODES[mode].count
    series.before = 0
    if #periods > count then
        local prevFlow = series.startFlow
        local drop = #periods - count
        for i = 1, drop do
            local p = periods[i]
            series.before = series.before + (p.flow - prevFlow) + p.heldDelta
            prevFlow = p.flow
        end
        local kept = {}
        for i = drop + 1, #periods do kept[#kept + 1] = periods[i] end
        periods = kept
        series.periods = kept
        series.startFlow, series.startGold = prevFlow, GoldAt(golds, kept[1].from)
    end
    for _, p in ipairs(periods) do
        p.sold, p.bought, p.expired = Sorted(p.sold), Sorted(p.bought), Sorted(p.expired)
        p.losses.under, p.losses.over, p.losses.deposit = Sorted(p.losses.under), Sorted(p.losses.over), Sorted(p.losses.deposit)
    end
    return series
end

---------------------------------------------------------------- one character or all of them

-- Your characters with AH logs (posts, purchases, AH mail), sorted by key; read again when a log grew
local logged = {}
function FM.PerfCharacters()
    local r = FM.R()
    local sig = Tail(r.posts) .. "|" .. Tail(r.invoices) .. "|" .. Tail(r.buys)
    if logged.r == r and logged.sig == sig then return logged.list end
    local seen = {}
    for _, name in ipairs({ "posts", "invoices" }) do
        for _, line in ipairs(type(r[name]) == "table" and r[name] or {}) do
            local who = line:match("^[^,]*,([^,]+),")
            if who then seen[who] = true end
        end
    end
    for _, line in ipairs(type(r.buys) == "table" and r.buys or {}) do
        local who = line:match("^%d+,[^,]+,%d+,%d+,([^,]+)$")
        if who then seen[who] = true end
    end
    local list = {}
    for who in pairs(seen) do list[#list + 1] = who end
    table_sort(list)
    logged = { r = r, sig = sig, list = list }
    return list
end

-- Whose Realized result the tab shows (1.69, FRV-231: the character dropdown): "*" = all your characters of this realm and
-- faction together, the default, else the key of one of them, the logged-in one or another. The choice is the
-- logged-in character's own setting (perfChar, FRV-228). Until one is made, "This character" of the switch until 1.68
-- (perfScope "char") stays this character. A character that is no longer known (/ffm forget) falls back to all
function FM.PerfWho()
    local s = FM.GetSettings()
    local who = s.perfChar
    if type(who) ~= "string" or who == "" then
        who = s.perfScope == "char" and FM.PlayerName() or "*"
    end
    if who ~= "*" and FM.Characters then
        local known = false
        for _, c in ipairs(FM.Characters()) do
            if c.key == who then known = true end
        end
        if not known then who = "*" end
    end
    return who
end

-- "*" or a character's key
function FM.PerfSetWho(who)
    FM.GetSettings().perfChar = (type(who) == "string" and who ~= "") and who or "*"
end

-- "all" while the tab shows all your characters together, else "char" (scan/Worth.lua's /ffm held: the breakdown of
-- all of them, or the logged-in character's own)
function FM.PerfScope()
    return FM.PerfWho() == "*" and "all" or "char"
end

local cache = {} -- scope, mode and "Ignore non-profit purchases" -> { r, char, sig, series, waiting, shown }

-- The rule of your own use (FRV-467) in the series' key: a series of an earlier rule is built again
local OWN_RULE = 1

-- What all your characters hold right now for FM.OwnUse: the live reading's units with the sold auctions of every
-- character (their mail is not read yet), nil without a reading
local function OwnHeld(parts)
    local all = type(parts) == "table" and parts.all
    if not (all and type(all.units) == "table") then return nil end
    local held = {}
    for key, n in pairs(all.units) do held[key] = n end
    for _, sold in ipairs({ all.sold or {}, all.othersSold or {} }) do
        for _, e in ipairs(sold) do
            if e.key then held[e.key] = (held[e.key] or 0) + (e.qty or 0) end
        end
    end
    return held
end
FM.PerfOwnHeld = OwnHeld -- trade/Expected.lua (FRV-473): your own use among the units waiting for a post

-- "Ignore non-profit purchases" (FRV-467): the logged-in character's own choice like the character dropdown's
-- (perfOwn, FM.CHAR_FILTERS), checked by default
function FM.PerfIgnoreOwn()
    return FM.GetSettings().perfOwn ~= false
end

function FM.PerfSetIgnoreOwn(on)
    FM.GetSettings().perfOwn = on and true or false
end

-- /ffm held (FRV-467): what of your characters' items the tab's "Held from the AH" leaves out right now as your own use
-- (a consumable, ammo or recipe kept past the window): { { key, units, value }, ... } largest first, and their sum.
-- parts: FM.WorthNow's
function FM.PerfOwnHeldNow(parts, now)
    local own = FM.OwnUse(FM.R(), now or FM.Now(), OwnHeld(parts))
    local items, byKey, sum = {}, {}, 0
    for _, e in ipairs(own.list) do
        if e.held > 0 then
            local item = byKey[e.key]
            if not item then
                item = { key = e.key, units = 0, value = 0 }
                byKey[e.key] = item
                items[#items + 1] = item
            end
            item.units = item.units + e.held
            item.value = item.value + e.held * e.unit
            sum = sum + e.held * e.unit
        end
    end
    table_sort(items, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.key < b.key
    end)
    return items, sum
end

-- A dot's percent (FRV-284): its change against the Realized result before it (the grey "since" amount of its tooltip less
-- its change), e.g. +18g 59s on 206g 40s = +9.0%; a loss the same way with its minus. nil where the result before is 0
-- or less: the first dot (growth from nothing has no percentage) and a dot after a result at or under 0. Until 1.82
-- (FRV-17) the percent was of the dot's capital: all that was spent on the AH by its end plus the result before
function FM.PerfPercent(change, before)
    if type(change) ~= "number" or type(before) ~= "number" or before <= 0 then return nil end
    return change / before * 100
end

-- The percent of a change as the tab shows it (FRV-216): one decimal under 10%, none from there on, with its sign.
-- A result that is not 0 never reads as 0.0%: under 0.05% in size it is "+0.1%" or "-0.1%"; an exact 0 is "0.0%";
-- nil (no result before to set it against) is ""
function FM.PerfPercentText(pct)
    if type(pct) ~= "number" or pct ~= pct then return "" end
    if pct == 0 then return "0.0%" end
    local size = math_abs(pct)
    local sign = pct > 0 and "+" or "-"
    if size < 0.05 then return sign .. "0.1%" end
    if size < 9.95 then return sign .. string.format("%.1f%%", size) end
    return sign .. string.format("%.0f%%", size)
end

-- { mode, all, periods = { { from, to, value, change, pct, flow, heldDelta, gold, sold, bought, expired, losses,
-- lossTotal } }, change, since, heldSince, heldNow, goldNow, updating, char, live, heldT, activity }: value = the AH
-- result since the first dot's start; activity = any AH purchase, post or AH mail in the logs it counts (FRV-425).
-- who = "*" (or "all") all your characters together, a character's key (or "char": the logged-in one) that character
-- alone; default FM.PerfWho. ignoreOwn (FRV-467): true leaves your own use out, false counts every purchase; default
-- FM.PerfIgnoreOwn (series.ignoreOwn says which). The last period ends now, with a live reading when the
-- logged-in character is part of it (live); another character's ends with its last saved reading (heldT = when it
-- was taken) and its gold as last recorded (FRV-231).
-- updating (FRV-216) = numbers are on their way: a post's deposit waits for its item's data (trade/Cost.lua). Until
-- they are there (a few seconds at most) the series is the last finished one, so a dot never shows a value that is
-- about to change; without a finished one yet (the first look after a login) it is what is known so far
function FM.PerfSeries(modeId, now, scope, ignoreOwn)
    now = now or FM.Now()
    local mode = MODES[modeId] and modeId or "day"
    local r = FM.R()
    local me = FM.PlayerName()
    local who = scope or FM.PerfWho()
    local all = who == "all" or who == "*"
    local char = not all and (who == "char" and me or who) or nil
    -- what is held right now can only be read of the logged-in character
    local live = all or char == me
    -- "Ignore non-profit purchases" (FRV-467): its own series, and a rule of its own in the key
    if ignoreOwn == nil then ignoreOwn = FM.PerfIgnoreOwn() end
    -- the reading of right now (the logged-in character's, and all of them together): the last period's step, and what
    -- your characters hold for the rule of your own use
    local liveGold, liveHeld, liveSeen, liveAll, liveSaw, liveParts
    if (live or ignoreOwn) and FM.WorthNow then liveGold, liveHeld, liveSeen, liveAll, liveSaw, liveParts = FM.WorthNow(true) end
    -- the own-use series is built again once what you hold can be read (right after a login it cannot)
    local sig = Signature(r, char, mode, Start(mode, now))
        .. (ignoreOwn and ("|own:" .. OWN_RULE .. (liveParts and "" or "?")) or "|every")
    local id = (char or "*") .. ":" .. mode .. (ignoreOwn and ":own" or "")
    local c = cache[id]
    if not (c and c.r == r and c.char == char and c.sig == sig) then
        local own = ignoreOwn and FM.OwnUse(r, now, OwnHeld(liveParts)) or nil
        -- what the logged-in character holds now: the units its mails cannot have taken (MailedOut)
        if own then own.mine = liveParts and liveParts.own and liveParts.own.units end
        local built = Build(r, char, mode, now, own)
        local waiting = FM.DepositsPending and FM.DepositsPending() or false
        local same = c and c.r == r and c.char == char
        c = { r = r, char = char, sig = sig, series = built, waiting = waiting,
            shown = (not waiting) and built or (same and c.shown or nil), liveStep = same and c.liveStep or nil }
        cache[id] = c
    elseif c.waiting and not (FM.DepositsPending and FM.DepositsPending()) then
        -- the wait is over without a new answer (one that never comes): what is known counts
        c.waiting, c.shown = false, c.series
    end
    local series = c.shown or c.series
    series.updating = c.waiting or nil
    local periods = series.periods
    local last = periods[#periods]
    -- the last period: the AH's money until now, and a reading of right now as one more step after the last one
    last.flow = FlowAt(series.flows, now + 1)
    if not live then liveGold, liveHeld, liveSeen, liveAll, liveSaw, liveParts = nil, nil, nil, nil, nil, nil end
    if all then liveHeld, liveSeen = liveAll, liveSaw end
    -- a live reading made while a deposit is still unknown holds less than the next one will: the step of the last
    -- finished one stands until then, so the dot stays where it was
    local liveWaits = FM.DepositsPending and FM.DepositsPending() or false
    if liveWaits then series.updating = true end
    -- own gear equipped since the last reading: its drop in the live step is taken back (series.liveFix, FRV-93)
    local liveStep = (liveGold and series.lastSaw and series.lastSaw == liveSeen)
        and (liveHeld - series.lastHeld + (series.liveFix or 0)) or 0
    -- a live reading that rose by more than your purchases explain is a mistake, never a gain (FRV-106): no step
    if liveStep > 0 and liveParts and FM.HeldJump then
        local sold = 0
        for _, e in ipairs(liveParts.own.sold) do sold = sold + e.money end
        local back = FM.HeldFall(r, char, series.prevT, series.lastT, series.prevHeld, series.lastHeld)
        if FM.HeldJump(r, char, series.lastT, series.lastHeld, liveHeld, sold, all and liveParts.all.others or 0, back) > 0 then
            liveStep, series.liveLeftOut = 0, true
        else
            series.liveLeftOut = nil
        end
    end
    if liveWaits then liveStep = c.liveStep or 0 else c.liveStep = liveStep end
    if all then
        -- your gold: this character's right now, the others' as last recorded
        local gold = liveGold
        for who, e in pairs(type(r.goldLast) == "table" and r.goldLast or {}) do
            if (who ~= me or not liveGold) and type(e) == "table" and type(e.copper) == "number" then
                gold = (gold or 0) + e.copper
            end
        end
        last.gold = gold
    else
        last.gold = liveGold or GoldAt(series.golds, now + 1)
    end
    series.heldNow = liveGold and liveHeld or series.lastHeld
    -- without your own use still held (FRV-467: a consumable past the window is no longer held from the AH)
    if series.heldNow and series.ownHeld and series.ownHeld > 0 then
        series.heldNow = math_max(0, series.heldNow - math_floor(series.ownHeld + 0.5))
    end
    series.goldNow = last.gold
    -- whose it is, and whether what is held was read right now or is the last saved reading (heldT: when); the live
    -- reading's parts for the Expected view (FRV-474: trade/Expected.lua reads the same reading again)
    series.char, series.live, series.heldT = char, liveGold ~= nil, (not liveGold) and series.lastT or nil
    series.liveParts = liveGold and liveParts or nil
    -- change against the end of the period before (the first: against its start); the percent is that change against
    -- the Realized result before the dot since the start of tracking (FRV-284: the grey "since" amount less the change; the
    -- result before the range shown, series.before, counts too), none where that is 0 or less
    local prevFlow = series.startFlow
    local value = 0
    for _, p in ipairs(periods) do
        p.change = (p.flow - prevFlow) + p.heldDelta + (p == last and liveStep or 0)
        p.pct = FM.PerfPercent(p.change, (series.before or 0) + value)
        value = value + p.change
        p.value = value
        prevFlow = p.flow
    end
    series.change = value
    return series
end

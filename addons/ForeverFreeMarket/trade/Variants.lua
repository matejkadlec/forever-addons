local _, FM = ...

-- The prices of one "of the ..." variant (FRV-504, FRV-744). On Forever every variant of a piece of gear shares one item
-- ID, so the item's prices mix a Gorilla's axe with a Whale's; a variant is told by the bonus IDs of its link
-- (FM.GearBonusKey, core/Codec.lua: "bonus" here). The Sell tab prices each variant you hold from here (FM.VariantPrice),
-- the Auctions tab names it (FM.VariantName).
--   * What is listed of a variant: the newest search of the item or of the variant alone (FM.LiveAnswer), else the latest
--     snapshot's gear (FM.GearListings). A listing whose variant its link did not tell counts for none
--   * What a variant cost before: r.gearDays, one price per variant and day (the cheapest of others in the day's first
--     snapshot with gear data), kept as long as the usual price looks back (FM.UsualDay's days). Recorded since 1.191:
--     a snapshot's gear is gone with the next one, and the records of an item (item.d, item.r) mix its variants
--   * A variant nobody lists and nobody listed in those days: an estimate from its sister variants, marked as one

local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local string_gmatch = string.gmatch
local table_concat = table.concat
local table_sort = table.sort

local SINGLE_FLOOR = 100 -- 1s: the least an auction of an item that does not stack may ask (trade/sources/)
local CUT = 0.05         -- the AH's cut of a sale
local SLICE_MS = 4       -- work of one frame while a day is recorded

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v) and v == v
end

local function Median(values)
    local n = #values
    if n == 0 then return nil end
    table_sort(values)
    if n % 2 == 1 then return values[(n + 1) / 2] end
    return (values[n / 2] + values[n / 2 + 1]) / 2
end

---------------------------------------------------------------- which variant an item is

-- The bonus IDs of an item link ("" = none), nil while its name is not loaded: what it holds is not known then
function FM.LinkBonus(link)
    if type(link) ~= "string" or FM.IsSecret(link) or FM.LinkNameless(link) then return nil end
    return FM.GearBonusKey(FM.GearVariant(link))
end

-- The name in an item link, nil without one
function FM.LinkName(link)
    if type(link) ~= "string" or FM.IsSecret(link) then return nil end
    local name = link:match("|h%[(.-)%]|h")
    return name and name ~= "" and name or nil
end

-- Whether an item of this link is one variant of several, so that the prices of its item ID are not its own: variants
-- were seen of the ID, or gear not checked for them whose link, or the latest snapshot, has bonus IDs; gear checked and
-- found without variants is plain
function FM.IsVariant(key, link)
    if FM.HasVariants(key) then return true end
    if not FM.SuffixUnknown(key) then return false end
    local bonus = FM.LinkBonus(link)
    if bonus and bonus ~= "" then return true end
    for _, listing in ipairs(FM.GearListings(key) or {}) do
        if listing.bonus ~= "" then return true end
    end
    return false
end

-- An item string of a variant with its bonus IDs, as the client takes it for an item's link; nil for none and for a stand-in
-- (scan/VariantKeys.lua)
function FM.VariantLink(key, bonus)
    if type(bonus) ~= "string" or bonus == "" or bonus:find("^s") then return nil end
    local ids = FM.Split(bonus, ".")
    return FM.GearLink(key, ":" .. #ids .. ":" .. table_concat(ids, ":"))
end

-- The name of a variant by its bonus IDs ("Bandit Cloak of the Eagle"), as the client names an item string with them
-- (the call of the Upgrades tab); nil while the client has not loaded it
local names = {}
function FM.VariantName(key, bonus)
    if type(bonus) ~= "string" or bonus == "" then return nil end
    local id = tostring(key) .. "/" .. bonus
    if names[id] then return names[id] end
    if bonus:find("^s") then return FM.VariantStandInName(FM.ItemIDFromKey(key), bonus) end -- (scan/VariantKeys.lua)
    local getInfo = C_Item and C_Item.GetItemInfo
    if not getInfo then return nil end
    local ok, name = pcall(getInfo, FM.VariantLink(key, bonus))
    if not ok or type(name) ~= "string" or FM.IsSecret(name) or name == "" then
        if FM.SearchLoadItem then FM.SearchLoadItem(key) end -- (named at the next look)
        return nil
    end
    names[id] = name
    return name
end

---------------------------------------------------------------- the prices of the last days

-- The days looked back, the days before today of which a usual price needs a price, as the item's own
local function Days()
    local rules = FM.FLIP or {}
    return rules.USUAL_DAYS or 7, rules.USUAL_MIN_DAYS or 3
end

-- [key] = { days = { [bonus] = { the days' prices } }, byDay = { [bonus] = { [FM.UsualDay] = price } }, today = { [bonus] = price } }
local history, historyOf, historyDay = {}, nil, nil

local function Forget()
    history, historyOf = {}, nil
end

-- The prices per variant of an item on the days before today, and today's
local function History(key)
    local all = FM.R().gearDays
    if type(all) ~= "table" then return nil end
    local today = FM.UsualDay(FM.Now())
    if historyOf ~= all or historyDay ~= today then history, historyOf, historyDay = {}, all, today end
    local h = history[key]
    if h then return h end
    h = { days = {}, byDay = {}, today = {} }
    history[key] = h
    local back = Days()
    for day, items in pairs(all) do
        local ago = today - (tonumber(day) or 0)
        local entry = ago >= 0 and ago <= back and type(items) == "table" and items[key]
        for bonus, price in string_gmatch(type(entry) == "string" and entry or "", "([%d.]+):(%w+)") do
            price = FM.Dec(price)
            if price and price > 0 then
                if ago == 0 then
                    h.today[bonus] = price
                else
                    h.days[bonus], h.byDay[bonus] = h.days[bonus] or {}, h.byDay[bonus] or {}
                    table.insert(h.days[bonus], price)
                    h.byDay[bonus][today - ago] = price
                end
            end
        end
    end
    return h
end

-- What a variant usually costs: the median of its days before today, today's price while there is no earlier day; second
-- value on how many of those days it was listed, third its price on each ({ [FM.UsualDay] = copper }, nil without one)
function FM.VariantUsual(key, bonus)
    local h = bonus and History(key)
    if not h then return nil, 0 end
    local days = h.days[bonus]
    if days and days[1] then return Median(days), #days, h.byDay[bonus] end
    return h.today[bonus], 0
end

-- The day's price of every variant, once a day from the first snapshot of it that has gear data (scan/Snapshot.lua,
-- scan/Feed.lua). last: r.last of that snapshot. A few ms a frame; a /reload in the middle leaves the day to the next
-- snapshot
local recording = false
function FM.RecordVariantDay(last)
    local r = FM.R()
    if recording or type(last) ~= "table" or type(last.gear) ~= "table" or not IsNumber(last.t) then return end
    if type(r.gearDays) ~= "table" then r.gearDays = {} end
    local day = tostring(FM.UsualDay(last.t))
    if r.gearDays[day] then return end
    recording = true
    local gear, out = last.gear, {}
    local key, entry
    local Step
    local function Run()
        local ok, err = pcall(Step)
        if ok then return end
        recording = false
        if geterrorhandler then geterrorhandler()(err) end
    end
    function Step()
        local began = debugprofilestop and debugprofilestop()
        local n = 0
        while true do
            key, entry = next(gear, key)
            if not key then break end
            if type(entry) == "string" then
                local best, order = {}, {}
                for variant, min in string_gmatch(entry, "([%d:]*)=(%w+):%w+:%d") do
                    local bonus = FM.GearBonusKey(variant)
                    local price = bonus ~= "" and FM.Dec(min)
                    if price and price > 0 and (not best[bonus] or price < best[bonus]) then
                        if not best[bonus] then order[#order + 1] = bonus end
                        best[bonus] = price
                    end
                end
                for i, bonus in ipairs(order) do order[i] = bonus .. ":" .. FM.Enc(best[bonus]) end
                if order[1] then out[key] = table_concat(order, ";") end
            end
            n = n + 1
            if began and n % 20 == 0 and debugprofilestop() - began > SLICE_MS and C_Timer and C_Timer.After then
                C_Timer.After(0, Run)
                return
            end
        end
        recording = false
        r.gearDays[day] = out
        local oldest = FM.UsualDay(FM.Now()) - Days()
        for old in pairs(r.gearDays) do
            if (tonumber(old) or 0) < oldest then r.gearDays[old] = nil end
        end
        Forget()
    end
    Run()
end

---------------------------------------------------------------- the price of one variant

-- The variants' cheapest listings but this one's: { lowest, highest, how many variants, median }, nil without any
local function Sisters(prices)
    local n = #prices
    if n == 0 then return nil end
    local median = Median(prices) -- (sorts them)
    return { low = prices[1], high = prices[n], n = n, median = median }
end

-- What the newest search tells: { ladder, ownMin, at, unread, sisters }; nil without one as new as the latest snapshot.
-- told = false: it is the first part of a longer answer without this variant, which may list it further on; upTo = the
-- price up to which that part shows every listing
-- (what is listed is the open Auction House's, FM.HouseR; usual prices and estimates are your faction's, FRV-896)
local function Searched(key, bonus, partSince)
    local last = FM.HouseR().last
    local live, at = FM.LiveAnswer(key, bonus, partSince)
    if not live or at < (last and last.t or 0) then return nil end
    local ladder = live.bonus and bonus and live.bonus[bonus] or {}
    local out = { ladder = ladder, at = at, unread = 0, told = true }
    for _, level in ipairs(live.unread or {}) do out.unread = out.unread + level[2] end
    for _, e in ipairs(live.list or {}) do
        if e.own and bonus and FM.ListingBonus(e) == bonus and (not out.ownMin or e.unit < out.ownMin) then out.ownMin = e.unit end
    end
    local prices = {}
    for other, levels in pairs(live.bonus or {}) do
        if other ~= bonus and other ~= "" and levels[1] then prices[#prices + 1] = levels[1][1] end
    end
    out.sisters = Sisters(prices)
    if live.partial and not ladder[1] then out.told, out.upTo = false, live.upTo end
    return out
end

local posted = {} -- { { key, bonus, unit, t }, ... }: the Sell tab's posts no read of your auctions tells of yet
local LISTED = 2 -- seconds: a read asked for this long after a post holds it (scan/Ledger.lua asks 3 s after the last one)

-- The Sell tab posted units of an item (bonus: of that variant) at a price per unit
function FM.OwnPosted(key, bonus, unit)
    posted[#posted + 1] = { key = key, bonus = bonus, unit = unit, t = FM.Now() }
end

-- Your running auctions of an item (bonus: of that variant) a read of one of your characters' auctions lists, each told to
-- fn(price, when it ends); one without a buyout has no price here. Returns the variant of each auction by its ID
local function EachOwn(snap, key, bonus, fn)
    local of, bids = {}, {}
    for aid in string_gmatch(type(snap.bids) == "string" and snap.bids or "", "[^,]+") do bids[aid] = true end
    for aid, b in string_gmatch(bonus and type(snap.bonus) == "string" and snap.bonus or "", "([^,=]+)=([^,]*)") do of[aid] = b end
    for aid, k, _, buyout, status, left in string_gmatch(snap.list, "([^:,]+):([^:,]+):([^:,]*):([^:,]*):(%a):([^:,]*)") do
        if k == key and status == "a" and not bids[aid] and (not bonus or of[aid] == bonus) then
            local price = FM.Dec(buyout)
            if price and price > 0 then fn(price, FM.OwnedRowEnds(snap.t, FM.Dec(left))) end
        end
    end
    return of
end

-- Your cheapest running auction of an item (bonus: of that variant), as the last reads of your auctions have it
-- (scan/Ledger.lua). at = when the AH's answer that prices it came: a read of your auctions after it counts whole, it has
-- what you posted since (FRV-755). A read before it, or any read without at, counts from the price `from` up: the answer
-- showed every listing under that, so a cheaper auction is gone (another character's read may be days old); from nil: the
-- answer showed them all, so such a read counts for nothing. An auction without a buyout (snap.bids) has no price here.
-- What you just posted on the Sell tab counts at once (FM.OwnPosted)
function FM.OwnCheapest(key, bonus, at, from)
    local owned = FM.HouseR().owned
    local best
    for _, snap in pairs(type(owned) == "table" and owned or {}) do
        local read = type(snap) == "table" and type(snap.list) == "string" and IsNumber(snap.t)
        local least = read and (at and snap.t > at and 0 or from)
        if least and (not bonus or type(snap.bonus) == "string") then
            EachOwn(snap, key, bonus, function(price, ends)
                if ends > FM.Now() and price >= least and (not best or price < best) then best = price end
            end)
        end
    end
    if posted[1] then
        local mine = type(owned) == "table" and owned[FM.PlayerName()]
        local asked = type(mine) == "table" and mine.full ~= 0 and IsNumber(mine.q) and mine.q or 0
        for i = #posted, 1, -1 do
            local p = posted[i]
            -- told by a read asked for since; after a minute the item's price is checked again, and that search shows it
            if asked - p.t >= LISTED or FM.Now() - p.t >= FM.PRICE_FRESH then
                table.remove(posted, i)
            elseif p.key == key and (not bonus or p.bonus == bonus) and (not best or p.unit < best) then
                best = p.unit
            end
        end
    end
    return best
end

-- Your auctions of a variant, all your characters', that the latest snapshot counts among the listings of others when it is
-- the Battle.net feed's, which cannot tell them (a deep scan leaves them out; FRV-911): { [price] = auctions }. From the
-- last read of each character's auctions: those that still ran at the snapshot, less those posted after it. One you
-- cancelled or sold since is still in the snapshot: the most auctions any read showed this session count. Those that
-- ended before the snapshot was imported are in no read of the session, only in the log of events, which does not tell
-- their variant: second value = the prices of the item's auctions that ended after the snapshot ({ [price] = true })
local inFeed = { n = {} } -- of = the snapshot, n = { ["key/bonus"] = { ["char:price"] = { price, auctions } } }
function FM.OwnInFeed(key, bonus)
    local r = FM.HouseR()
    local last = FM.OwnLast(r) -- (the Market Data's prices may stand before it, FRV-817)
    if inFeed.of ~= last then inFeed = { of = last, n = {} } end
    local later = {} -- what was posted of the item after the snapshot
    for i = #(r.posts or {}), 1, -1 do
        local f = FM.Split(r.posts[i], ",")
        local t = FM.Unstamp(f[1])
        if not t or t <= last.t then break end
        if f[3] == key then later[#later + 1] = f end
    end
    local ended, events = {}, type(r.events) == "table" and r.events or {}
    for i = #events, 1, -1 do
        local f = FM.Split(events[i], ",")
        local t, kind = FM.Unstamp(f[1]), f[3]
        -- (a stamp is the start of its minute; a mail's line carries its sent time: it does not end the walk)
        if t and t + 60 <= last.t and kind ~= "mexpired" and kind ~= "mcancelled" then break end
        if t and t + 60 > last.t and f[4] == key and (kind == "ocancel" or kind == "osold" or kind == "ogone") then
            local after = false -- posted after the snapshot: not in it
            for _, p in ipairs(later) do after = after or (f[7] ~= nil and f[7] ~= "" and p[8] == f[7]) end
            local price = FM.Dec(f[6])
            if price and not after then ended[price] = true end
        end
    end
    local id = key .. "/" .. bonus
    local most = inFeed.n[id] or {}
    inFeed.n[id] = most
    for char, snap in pairs(type(r.owned) == "table" and r.owned or {}) do
        if type(snap) == "table" and type(snap.list) == "string" and IsNumber(snap.t) then
            local now = {}
            local of = EachOwn(snap, key, bonus, function(price, ends)
                if ends > last.t then now[price] = (now[price] or 0) + 1 end
            end)
            for _, f in ipairs(later) do
                local price, variant = FM.Dec(f[5]), of[f[8] or ""]
                if f[2] == char and price and now[price] and (variant == nil or variant == bonus) then
                    now[price] = now[price] - (FM.Dec(f[4]) or 1)
                end
            end
            for price, n in pairs(now) do
                local at = char .. ":" .. price
                if n > 0 and not (most[at] and most[at][2] >= n) then most[at] = { price, n } end
            end
        end
    end
    local own = {}
    for _, e in pairs(most) do own[e[1]] = (own[e[1]] or 0) + e[2] end
    return own, ended
end

-- What the latest snapshot tells, as Searched (nil without gear data of the item). atLeast: a listing of the variant
-- under it is gone (a search showed every listing under that price)
local function Scanned(key, bonus, atLeast)
    local listings = FM.HouseListings(key)
    if not listings then return nil end
    local best, unread, cheapest = nil, 0, {}
    for _, l in ipairs(listings) do
        if l.variant == "" then
            unread = unread + (l.n or 0)
        elseif l.bonus == bonus then
            if l.buyout >= (atLeast or 0) then
                best = best or {}
                best[#best + 1] = { l.buyout, l.n or 1 }
            end
        elseif l.bonus ~= "" and (not cheapest[l.bonus] or l.buyout < cheapest[l.bonus]) then
            cheapest[l.bonus] = l.buyout
        end
    end
    local ladder = {}
    if best then
        -- (the snapshot has the cheapest price and the count of each context of the variant, no ladder)
        table_sort(best, function(a, b) return a[1] < b[1] end)
        local n = 0
        for _, level in ipairs(best) do n = n + level[2] end
        ladder[1] = { best[1][1], n }
    end
    local prices = {}
    for _, price in pairs(cheapest) do prices[#prices + 1] = price end
    return { ladder = ladder, unread = unread, sisters = Sisters(prices) }
end

-- The vendor's floor: the least a listing may ask to net what a vendor pays, at least 1s
local function Floor(key)
    local id = FM.ItemIDFromKey(key)
    local getInfo = C_Item and C_Item.GetItemInfo
    local vendor
    if id and getInfo then
        local ok, _, _, _, _, _, _, _, _, _, _, sell = pcall(getInfo, id)
        if ok and IsNumber(sell) and sell > 0 then vendor = math.ceil(sell / (1 - CUT)) end
    end
    return math_max(SINGLE_FLOOR, vendor or 0)
end

-- What nobody's listing and no earlier day tells: the median of the sister variants' cheapest listings now, else of what
-- they cost in the last days, else the item's own usual or last price; never under the vendor's floor
-- atLeast: the variant is not listed under that price
local function Estimate(key, bonus, sisters, atLeast)
    local value = sisters and sisters.median
    if not value then
        local h, prices = History(key), {}
        for other in pairs(h and h.days or {}) do
            if other ~= bonus then prices[#prices + 1] = (FM.VariantUsual(key, other)) end
        end
        if not prices[1] then
            for other, price in pairs(h and h.today or {}) do
                if other ~= bonus then prices[#prices + 1] = price end
            end
        end
        value = Median(prices)
    end
    value = value or (FM.UsualPrice(key, FM.Now())) or FM.LastPrice(key) or 0
    return math_max(Floor(key), math_floor(value), atLeast or 0)
end

-- The price of one variant (bonus nil: an item whose "of the ..." is not told, "": one that has none): { listAt, src,
-- usual, days, floor, ladder, ownMin, at (of the search, nil: the snapshot), unread, sisters, short (the search brought
-- only the cheapest part of a longer list, without the variant: it may be listed further on), why }. src as FM.SellListAt's ("ah" 1c under the cheapest
-- auction of others of this variant, "blend" with why, "own"), "history" = none listed, its usual price, "est" = an
-- estimate from the other variants; listAt is never nil. partSince: FM.LiveAnswer's
function FM.VariantPrice(key, bonus, partSince)
    local found = Searched(key, bonus, partSince)
    local upTo = found and not found.told and found.upTo or nil -- the variant is not listed under this price
    local scanned
    if not found or not found.told or not found.sisters then scanned = Scanned(key, bonus, upTo) end
    local from = found
    if not found or (not found.told and scanned and scanned.ladder[1]) then from = scanned or found end
    from = from or { ladder = {}, unread = 0 }
    local short = found ~= nil and from == found and not found.told
    local out = { ladder = from.ladder, at = found and from == found and found.at or nil, unread = from.unread or 0,
        ownMin = found and found.ownMin or nil, sisters = found and found.sisters or scanned and scanned.sisters, short = short or nil }
    -- a short answer has the cheapest variants only: the snapshot tells what the others cost, the last read of your
    -- auctions whether one of yours is further on
    if short and scanned and scanned.sisters then out.sisters = scanned.sisters end
    -- ... and what you posted since the answer is in no answer: a newer read of your auctions tells (FRV-755)
    if bonus then
        local own = FM.OwnCheapest(key, bonus, found and found.at, (short or not out.at) and (upTo or 0) or nil)
        if own and (not out.ownMin or own < out.ownMin) then out.ownMin = own end
    end
    local usual, days, byDay = FM.VariantUsual(key, bonus)
    out.usual, out.days, out.floor = usual, days, SINGLE_FLOOR
    local sell, src, under
    if from.ladder[1] then
        sell, src = math_max(SINGLE_FLOOR, from.ladder[1][1] - 1), "ah"
        under = sell
        -- over the variant's own last days it lists as an item does (FM.RisenListPrice, FRV-783); why names the buyers of
        -- the item: its records do not tell which variant was bought
        local past = byDay and FM.WeighDays(byDay, usual, FM.UsualDay(FM.Now()))
        local list = FM.RisenListPrice(sell, past, SINGLE_FLOOR)
        if list < sell then
            local bought = FM.ItemDemand(key, math_floor((FM.Now() - FM.EPOCH) / 60)).buyers.last8
            out.why = FM.RisenText(sell, past, bought, days)
            sell, src = list, "blend"
        end
    elseif not out.ownMin then
        if usual then
            sell, src = math_max(SINGLE_FLOOR, math_floor(usual)), "history"
        else
            sell, src = Estimate(key, bonus, out.sisters, upTo), "est"
        end
    end
    -- the feed cannot tell your auctions from others' (a deep scan and a search leave yours out): its cheapest at your
    -- own price is taken for yours
    local source = (FM.HouseGear(key) or {}).source -- (the Market Data's neither)
    local mine = out.ownMin and not out.at and (source == "api" or source == "pack") and from.ladder[1]
        and from.ladder[1][1] == out.ownMin
    -- (nor does the way back to the last days go under yours while yours is the cheapest, as FM.SellListAt)
    local cheapest = out.ownMin and src == "blend" and out.ownMin <= under
    if out.ownMin and (not sell or mine or cheapest or out.ownMin < sell) then sell, src, out.why = out.ownMin, "own", nil end
    out.listAt, out.src = sell, src
    return out
end

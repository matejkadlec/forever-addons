local _, FM = ...

-- The Market Data AddOn (FRV-817): prices of every auction house, read from Blizzard's Battle.net API by the feed server
-- and released with CurseForge, so a new player has prices and a week of history before his first scan. The AddOn loads
-- on demand: an index and a folder per region with a pack per house (services/forever-market-feed/README.md, The Market
-- Data AddOn); a pack's text is read by scan/PackReader.lua.
--
-- Which house is yours: the client tells the region (GetCurrentRegionName) and your faction, nothing names the house
-- (GetRealmName() is empty on Forever), which leaves up to four of a region. It is told by its prices: those of your own
-- first scan stand in one pack to the copper and in no other (FindHouse), once, then it is saved (R.packHouse). The
-- realms in KNOWN were told so already and need no scan. Until the house is known no pack is used, and a scan that does
-- not fit the house drops it again.
--
-- When it is read (FRV-1225): from the frame after the login on, in pieces, for about a second (FM.PackReading). Until then
-- there is no pack (FM.pack is nil) and every pass waits (trade/calc/Steps.lua, FM.BackgroundHeld), so no row is made without
-- its prices only to be made again.
--
-- What it is used for, your own data always first (a scan, a search or the Data Feed of the same item and time):
--   * FM.PackItem(key): the item's numbers, which the rules ask where your own records say nothing yet: a day without a
--     scan (trade/calc/Usual.lua, FlipRule.lua), buyers and sales (FlipRule.lua, CraftRows.lua), a material's 8 hours
--     (Prices.lua), the price graph (trade/PriceHistory.lua), an item you have no data of (trade/Database.lua)
--   * the newest prices: with no snapshot of yours, or one FM.STAND_IN_AGE older than the pack, a stand-in made of the pack's
--     prices takes the place of R.last ({ source = "pack", t = the pack's time, own = your snapshot }), so every tab reads
--     it like a scan. It lives in memory only: the logout puts yours back (FM.PackLogout), and what must be yours (the
--     next scan's diff, your auctions, the price watches) asks FM.OwnLast (core/Realm.lua)
-- Nothing of a pack is saved but the name of the house. Tests: marketdata_test.lua

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local math_abs = math.abs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local string_gmatch = string.gmatch
local string_match = string.match

local INDEX_ADDON = "ForeverFreeMarket_MarketData"
local HOURS = { ["1"] = 2, ["2"] = 8, ["3"] = 24 } -- Blizzard's duration menu on Forever (scan/Ledger.lua)
local PART_DAY = 6 * 3600   -- the pack's own day counts as a day of the week from this much of it on
local BOUGHT_SHARE = 0.3    -- of the units that left the house in a day, those bought (FM.BoughtUnits' share for a record
                            -- that cannot tell a purchase from a cancel)

-- What tells your house (measured on the maintainer's scans against all 36 packs of 2026-12-26): of the prices that are
-- no round number, your house has 28% to the copper an hour after your scan, 6% a day later and 2% after two and a half,
-- every other house at most 1.05%
local MIN_PRICE = 1000                          -- under 10 silver two houses agree by chance too often
local ROUND = { [0] = true, [50] = true, [99] = true } -- ... and on a price that ends in these coppers
local MIN_SHARE, MIN_SAME, LEAD = 0.02, 20, 2   -- its share, that many prices, and twice the share of the next house
-- A snapshot of yours this close to the pack's time with under MIN_SHARE of that many prices is of another house
local CHECK_WITHIN, MIN_COMPARED = 86400, 500

-- The houses of realms told by such a match on real scans: the number in a character's GUID ("Player-6842-...") and the
-- faction
local KNOWN = { ["6842-Alliance"] = "eu-110" }

FM.pack = nil -- the pack of your house in use (FM.ReadPack)
local reading = false -- the pack is being read (Login)
local scanned -- a deep scan of yours was saved meanwhile
local PIECE = 20 -- items between two looks at the frame's time (FM.PieceBreak)
local waiting -- { [house key] = text } of the houses that can be yours, until your first scan tells which
local why = "it is not installed" -- no pack in use: the reason

---------------------------------------------------------------- what the rules ask

-- Your faction's house alone has a pack in use: nothing at a neutral one (core/House.lua)
local function Pack()
    return not FM.houseScope and FM.pack or nil
end

-- The numbers of an item in the pack of your house (FM.ReadPack's Get), and the pack; nil without
function FM.PackItem(key)
    local pack = Pack()
    if not pack then return nil end
    return pack.Get(key), pack
end

-- fn(day, average, lowest) for each day before the pack's that has a price of the item, and for the pack's own once a
-- quarter of it was seen; day since FM.EPOCH, UTC, as in a daily rollup
function FM.PackDays(key, fn)
    local item, pack = FM.PackItem(key)
    if not item then return end
    local own = pack.t - FM.EPOCH - pack.day * 86400 >= PART_DAY
    for day, d in pairs(item.days) do
        if day < pack.day or own then fn(day, d.avg, d.low, d.bought) end
    end
end

-- The units of an item that left the house on an average full day of the pack, those of them that were bought, on how many
-- of its days some left, and the units of all of them; nil without a pack or a full day in it. An item the house never
-- had: none
function FM.PackPerDay(key)
    local item, pack = FM.PackItem(key)
    if not pack or pack.full < 1 then return nil end
    local left, sales = 0, 0
    for day, d in pairs(item and item.days or {}) do
        if day < pack.day and d.bought > 0 then left, sales = left + d.bought, sales + 1 end
    end
    return left / pack.full, left / pack.full * BOUGHT_SHARE, sales, left
end

-- The item's numbers while the pack's prices are at most that many hours from endT, else nil
function FM.PackRecent(key, endT, hours)
    local item, pack = FM.PackItem(key)
    if item and math_abs(endT - pack.t) <= hours * 3600 then return item, pack end
    return nil
end

-- The last price of an item in the pack: its newest one, else the average of its newest day with one; price, its day (as
-- PackDays), when it was seen (a day: its noon). nil without
function FM.PackLast(key)
    local item, pack = FM.PackItem(key)
    if not item then return nil end
    if item.min then return item.min, pack.day, pack.t end
    local newest
    for day in pairs(item.days) do newest = math_max(newest or day, day) end
    if not newest then return nil end
    return item.days[newest].avg, newest, math_min(FM.EPOCH + newest * 86400 + 43200, pack.t)
end

---------------------------------------------------------------- the stand-in for your snapshot

-- Your auctions a pack of time `at` can hold: key -> { { units = unit price candidates, left = units }, ... }. One the logs
-- leave in doubt is not among them, so that no unit of another seller is taken for yours (what sold while you were offline no
-- log tells). They are the running rows of the last list of each character's auctions and the posts no list tells of, without:
--   * one without a buyout: it is in no price
--   * one that had run out by then, or that the AH said sold or expired, or you cancelled, by then and after the list (of
--     a stack the AH's word tells no amount: all of it is in doubt)
--   * one posted later (a stamp is the start of its minute). A list read since has it too: a post's line holds the ID of its first
--     auction alone, so its units go off the rows of its price, the highest IDs first
local function OwnAt(r, at)
    local Dec, pool = FM.Dec, {}
    local from = math_floor((at - 86400 - FM.EPOCH) / 60) - 2 -- (no auction runs longer than a day)
    local ended, posted, rows = {}, {}, {}
    for _, line in ipairs(FM.LogLines(r, "events", from)) do
        local f = line.f
        local aid = (f[3] == "nsold" or f[3] == "nexpired") and f[5] or f[3] == "ocancel" and f[7]
        if aid and aid ~= "" then
            local id = f[2] .. ":" .. aid
            ended[id] = ended[id] or {}
            table.insert(ended[id], FM.EPOCH + line.t * 60) -- (a stack sells in parts, each with a word)
        end
    end
    local function Over(id, since)
        for _, t in ipairs(ended[id] or {}) do
            if t >= since and t <= at then return true end
        end
        return false
    end
    local posts = FM.LogLines(r, "posts", from)
    for _, line in ipairs(posts) do
        local f = line.f
        if f[2] and f[8] and f[8] ~= "" then posted[f[2] .. ":" .. f[8]] = line end
    end
    for char, snap in pairs(type(r.owned) == "table" and r.owned or {}) do
        if type(snap) == "table" and type(snap.list) == "string" and type(snap.t) == "number" then
            local bids = "," .. (type(snap.bids) == "string" and snap.bids or "") .. ","
            local of = { t = snap.t, listed = {} }
            rows[char] = of
            for aid, e in pairs(FM.KeptOf("owned", char, snap.list, FM.ledger.ParseOwned)) do
                of.listed[aid] = true
                local id, qty, buyout = char .. ":" .. aid, Dec(e.qty) or 1, Dec(e.buyout) or 0
                local post = posted[id]
                local ends = FM.OwnedRowEnds(snap.t, e.left, post and FM.EPOCH + post.t * 60, post and HOURS[post.f[6]])
                if e.status ~= "s" and buyout > 0 and not bids:find("," .. aid .. ",", 1, true) and ends > at
                    and not Over(id, snap.t - (qty == 1 and 60 or 0)) then
                    -- buyout is the unit price for commodities and the auction's total for items
                    of[#of + 1] = { id = Dec(aid) or 0, aid = aid, key = e.key, left = qty,
                        units = { buyout, math_floor(buyout / qty + 0.5) } }
                end
            end
            table.sort(of, function(a, b) return a.id > b.id end)
        end
    end
    local function Add(key, e)
        pool[key] = pool[key] or {}
        table.insert(pool[key], e)
    end
    for _, line in ipairs(posts) do
        local f, t = line.f, FM.EPOCH + line.t * 60
        local char, key, n, unit, aid = f[2], f[3], Dec(f[4]) or 1, Dec(f[5]) or 0, f[8] ~= "" and f[8] or nil
        local of, later = rows[char], t + 60 > at
        -- (a post of the list's own minute is told by its auction ID, as in FM.BuildOwnPool)
        local listed = of and (t < of.t - 60 or aid and of.listed[aid])
        if listed and later then
            for _, e in ipairs(of) do
                -- a commodity's post is one auction, an item's one per unit
                local its = e.key == key and (e.units[1] == unit or e.units[2] == unit) and (f[7] ~= "c" or not aid or e.aid == aid)
                local take = its and math_min(n, e.left) or 0
                e.left, n = e.left - take, n - take
            end
        elseif not listed and not later and key and unit > 0 and f[7] ~= "b" and t + (HOURS[f[6]] or 24) * 3600 > at
            and not (aid and Over(char .. ":" .. aid, t)) then
            Add(key, { units = { unit }, left = n })
        end
    end
    for _, of in pairs(rows) do
        for _, e in ipairs(of) do
            if e.left > 0 then Add(e.key, e) end
        end
    end
    return pool
end

-- Your own auctions of an item out of its prices: the pack cannot tell them from others'. Each comes off the units near its
-- price; returns what came off, as entries of yours ("@"). One under the cheapest price is not in the pack: it was gone by
-- then (1c is the rounding of a stack's unit price). With none of yours at the cheapest price, one unit there is another's
local function TakeOwn(ladder, own, min)
    local entries, first = {}, false
    for _, e in ipairs(own) do
        -- the unit price of a list's entry stands as the auction's price or a unit's of it: the one nearer the market
        local unit
        for _, u in ipairs(e.units) do
            if u > 0 and (not unit or math_abs(u - min) < math_abs(unit - min)) then unit = u end
        end
        if unit and unit >= min - 1 then
            entries[#entries + 1] = { unit = unit, left = e.left }
            first = first or unit <= min + 1
        end
    end
    local parts = {}
    for _, e in ipairs(entries) do
        local left, near = e.left, e.unit <= min * 1.05
        for i, level in ipairs(ladder) do
            if (level[1] <= min * 1.05) == near then
                local take = math_min(left, math_max(0, level[2] - (i == 1 and not first and 1 or 0)))
                level[2], left = level[2] - take, left - take
            end
        end
        local taken = e.left - left
        if taken > 0 then parts[#parts + 1] = "@:" .. FM.Enc(taken) .. ":" .. FM.Enc(e.unit * taken) .. ":3" end
    end
    return parts
end

-- The pack's newest prices as a snapshot (scan/Snapshot.lua's R.last): a ladder of each item from its cheapest price, the
-- units within 5% of it, the units listed and the usual price, as an old record's is estimated. Its gear is worked out when
-- asked for: the cheapest of an item, as one whose suffix was not read (an item your own snapshot behind it tells "of the ..."
-- variants of is answered from that, FM.GearLast)
local function StandIn(pack)
    local ok, pool = pcall(OwnAt, FM.R(), pack.t)
    if not ok or type(pool) ~= "table" then pool = {} end
    local Enc, Dec, Ladder = FM.Enc, FM.Dec, FM.TradeCalc.ApproxLadder
    local fp, looked = {}, 0
    for key, body in pairs(pack.lines) do
        looked = looked + 1
        if looked % PIECE == 0 then FM.PieceBreak() end
        local low, near, listed, usual = string_match(body, "^(%w+),?(%w*),?(%w*)|%w*,?(%w*)")
        local min = low and Dec(low)
        if min and min > 0 then
            near, listed = Dec(near) or 1, Dec(listed) or 1
            -- (a lone cheapest unit: the estimate's two steps near the price take two at least)
            local lone = near < 2 and 1 or 0
            local ladder = Ladder(min, math_max(near, listed) - lone, near - lone, near - lone, math_max(Dec(usual) or 0, min))
            local parts = pool[key] and TakeOwn(ladder, pool[key], min) or {}
            for _, level in ipairs(ladder) do
                if level[2] > 0 then
                    parts[#parts + 1] = "p:" .. Enc(level[2]) .. ":" .. Enc(level[1] * level[2]) .. ":3"
                end
            end
            fp[key] = table.concat(parts, ",")
        end
    end
    local gear = setmetatable({}, { __index = function(_, key)
        local info = FM.ParseFps(fp[key])
        local level = info and info.ladder[1]
        return level and "=" .. Enc(level[1]) .. ":" .. Enc(level[2]) .. ":3" or ""
    end })
    return { t = pack.t, fp = fp, gear = gear, source = "pack" }
end

-- Whether the pack's prices take the place of your snapshot: it is missing or too old
local function NeedsStandIn(r, pack)
    local own = FM.OwnLast(r)
    return not (own and pack.t - (tonumber(own.t) or 0) < FM.STAND_IN_AGE)
end

-- What the Upgrades tab's line on its snapshot of time t adds while that is a stand-in: how old its "of the ..." gear is
function FM.PackGearNote(t)
    local last = FM.R().last
    local own = type(last) == "table" and last.source == "pack" and last.t == t and last.own
    if not own or type(own.gear) ~= "table" then return "" end
    return ", \"of the ...\" gear from your own one " .. FM.FormatAge(FM.Now() - own.t) .. " old"
end

-- Your own snapshot back in its place, before the game saves the data (ForeverFreeMarket.lua)
function FM.PackLogout()
    local r = FM.realm
    if r then r.last = FM.OwnLast(r) end
end

---------------------------------------------------------------- which house is yours

-- The cheapest unit price of each item in a snapshot, as far as it tells a house apart: { [item ID] = copper }, count
local function TellingPrices(last)
    local prices, n, looked = {}, 0, 0
    for key, fps in pairs(type(last) == "table" and type(last.fp) == "table" and last.fp or {}) do
        local min
        looked = looked + 1
        if looked % PIECE == 0 then FM.PieceBreak() end
        for count, buyout in string_gmatch(fps, "[^:,]*:([^:,]*):([^:,]*):%d") do
            count, buyout = FM.Dec(count) or 1, FM.Dec(buyout) or 0
            local unit = count > 0 and math_floor(buyout / count + 0.5) or 0
            if unit > 0 and (not min or unit < min) then min = unit end
        end
        if min and min >= MIN_PRICE and not ROUND[min % 100] then
            prices[key] = min
            n = n + 1
        end
    end
    return prices, n
end

-- The one of the houses whose newest prices are your snapshot's, nil when none is clearly it
local function FindHouse(texts, last)
    local prices = TellingPrices(last)
    local best, bestShare, nextShare, bestSame = nil, 0, 0, 0
    for key, text in pairs(texts) do
        local same, compared = FM.PackMatch(text, prices)
        local share = compared > 0 and same / compared or 0
        if share > bestShare then
            best, bestShare, nextShare, bestSame = key, share, bestShare, same
        elseif share > nextShare then
            nextShare = share
        end
    end
    if best and bestShare >= MIN_SHARE and bestSame >= MIN_SAME and bestShare >= LEAD * nextShare then return best end
    return nil
end
FM.PackFindHouse = FindHouse -- for the tests

-- Whether a snapshot of yours close to the pack's time says that the pack is of another house; nil when it says nothing
local function OtherHouse(pack, text, last)
    if type(last) ~= "table" or math_abs((tonumber(last.t) or 0) - pack.t) > CHECK_WITHIN then return nil end
    local prices, n = TellingPrices(last)
    if n < MIN_COMPARED then return nil end
    local same, compared = FM.PackMatch(text, prices)
    if compared < MIN_COMPARED then return nil end
    return same / compared < MIN_SHARE
end

-- The pack of the house that is yours in use from now on; text: its pack. In pieces all of it is made ready first and taken
-- into use at once: nothing sees half a pack
local function Use(r, key, text)
    local pack, reason = FM.ReadPack(text, FM.Now())
    if pack and pack.key ~= key then pack, reason = nil, "it is the pack of " .. pack.key .. ", not of " .. key end
    waiting = nil
    if not pack then
        why = "it is ignored: " .. reason
        return false
    end
    local last = NeedsStandIn(r, pack) and StandIn(pack) or nil
    if FM.realm ~= r then -- (your data was deleted meanwhile)
        why = "your data changed while it was read: it is used after your next /reload"
        return false
    end
    r.packHouse, FM.pack, why = key, pack, nil
    pack.standsIn = last ~= nil and NeedsStandIn(r, pack) -- (a Data Feed import may have brought a newer snapshot by now)
    if pack.standsIn then
        last.own = FM.OwnLast(r)
        r.last = last
    end
    FM.dataVersion = FM.dataVersion + 1 -- the rows and the caches read the data again
    return true
end

local UNKNOWN = "which Auction House is yours is not known yet: your next deep scan tells it"

-- Your first scan with the packs waiting for it, before the marketplace works with it (scan/Snapshot.lua): the house it
-- is of. With a pack in use since login: whether it fits that house, else it is dropped until the next login
function FM.PackScanned(r)
    if not FM.realm or FM.realm ~= r then return end
    if reading then
        scanned = true -- looked at once the pack is read
        return
    end
    if waiting then
        local key = FindHouse(waiting, r.last)
        if key then Use(r, key, waiting[key]) else why = "your deep scan fits none of the houses in it" end
    elseif FM.pack and FM.pack.text then
        local other = OtherHouse(FM.pack, FM.pack.text, r.last)
        if other then
            FM.pack, r.packHouse = nil, nil
            why = "your deep scan does not fit its house: after your next /reload the right one is looked for"
            FM.dataVersion = FM.dataVersion + 1
        end
    end
    if FM.pack then FM.pack.text = nil end
end

---------------------------------------------------------------- the AddOn at login

-- Loads a load-on-demand AddOn: true, or false and why not
local function Load(name)
    local addons = C_AddOns
    if not (addons and addons.LoadAddOn) then return false, "the client loads no AddOn on demand" end
    if addons.DoesAddOnExist and not addons.DoesAddOnExist(name) then return false, "it is not installed" end
    local ok, loaded, reason = pcall(addons.LoadAddOn, name)
    if ok and loaded then return true end
    return false, "the game did not load " .. name .. " (" .. tostring(ok and reason or loaded) .. ")"
end

-- The index of the packs, nil and why without a usable one. It stays the AddOn's global until TakeTexts has it
local function LoadIndex()
    local ok, reason = Load(INDEX_ADDON)
    if not ok then return nil, reason end
    local data = _G.ForeverFreeMarketMarketData
    if type(data) ~= "table" or type(data.houses) ~= "table" or type(data.packs) ~= "table" then
        return nil, "it is ignored: its index cannot be read"
    end
    if data.v ~= FM.PACK_VERSION then
        return nil, string_format("it is ignored: its format is %s and this version of the AddOn reads %d", tostring(data.v), FM.PACK_VERSION)
    end
    return data
end

-- "eu" as the packs name the region; nil when the client does not tell
local function Region()
    local name = GetCurrentRegionName and GetCurrentRegionName()
    return type(name) == "string" and name ~= "" and name:lower() or nil
end

-- The packs' texts of the houses that can be yours, by region and faction: { [house key] = text }, count
local function TakeTexts(data, region, faction)
    local texts, n, loaded = {}, 0, {}
    for _, house in ipairs(data.houses) do
        if type(house) == "table" and house.region == region and house.faction == faction and type(house.addon) == "string" then
            if loaded[house.addon] == nil then loaded[house.addon] = Load(house.addon) end
            local key = region .. "-" .. tostring(house.house)
            local text = data.packs[key]
            if type(text) == "string" then
                texts[key] = text
                n = n + 1
            end
        end
    end
    return texts, n
end

-- The number of your realm and your faction, as KNOWN names them
local function RealmID(faction)
    local server = string_match(FM.PlayerGUID and FM.PlayerGUID() or "", "^Player%-(%d+)%-")
    return server and server .. "-" .. faction or nil
end

-- Reads the pack of your house (in pieces, FM.InPieces)
local function Login()
    -- off with both the marketplace and the sniper: nothing reads a price
    if not (FM.MarketEnabled() or FM.SniperEnabled()) then why = "the marketplace and the sniper are off" return end
    local r = FM.R()
    if not r or FM.realm ~= r then why = "your realm is not known yet" return end
    local data, reason = LoadIndex()
    if not data then why = reason return end
    FM.PieceBreak(true) -- the region's folder in a frame of its own: the client reads its file in one go
    local region, faction = Region(), UnitFactionGroup and UnitFactionGroup("player")
    if FM.IsSecret(faction) then faction = nil end
    if not region or not faction then why = "the client does not tell your region or faction" return end
    local texts, n = TakeTexts(data, region, faction)
    -- every other house's prices leave the memory with the AddOn's global
    data, _G.ForeverFreeMarketMarketData = nil, nil
    FM.PieceBreak(true)
    -- a house still to be told is told by your newest snapshot, which a Data Feed import may be about to bring
    while not r.packHouse and FM.feedImporting and FM.PieceBreak(true) do end
    if n == 0 then why = "it has no house of your region (" .. region:upper() .. ") and faction" return end
    local own = FM.OwnLast(r)
    local key = r.packHouse or KNOWN[RealmID(faction) or ""]
    if key and texts[key] then
        local text = texts[key]
        -- does your last snapshot say another house? (nil: it says nothing.) A house already saved was told by a scan: no
        -- second look at every login, your first scan is the check
        local head, other = nil, nil
        if not r.packHouse then head = FM.PackHead(text, FM.Now()) end
        if head then other = OtherHouse(head, text, own) end
        if not other then
            if Use(r, key, text) and other == nil then FM.pack.text = text end -- (for the first scan's check)
            return
        end
        r.packHouse = nil
    end
    waiting = texts
    key = own and FindHouse(texts, own)
    if key then Use(r, key, texts[key]) else why = UNKNOWN end
end

FM.On("PLAYER_LOGIN", function()
    reading, scanned, why = true, nil, "it is being read"
    FM.InPieces(Login, nil, function(err)
        reading = false
        _G.ForeverFreeMarketMarketData = nil
        if err then waiting, FM.pack, why = nil, nil, "it could not be read" end
        if scanned then FM.PackScanned(FM.R()) end
        -- a marketplace opened meanwhile without any prices has them now
        if FM.pack and FM.TableAnyShown and FM.TableAnyShown() then
            FM.EnsureTrade()
            if FM.RefreshTable then FM.RefreshTable() end
        end
    end)
end)

-- Whether the pack is being read, a moment after the login: whoever makes rows waits for it
function FM.PackReading() return reading end

---------------------------------------------------------------- what the player is told

-- "Alliance Auction House, eu-110: 7,913 items, 7 days, prices 14h old", or why no pack is used (/ffm debug, /ffm status)
function FM.PackStatus()
    local pack = FM.pack
    if not pack then return "not used: " .. (why or UNKNOWN) end
    return string_format("%s (%s): %s items, %d full days, prices %s old%s", pack.name, pack.key, FM.FormatCount(pack.items),
        pack.full, FM.FormatAge(FM.Now() - pack.t),
        FM.R().last and FM.R().last.source == "pack" and ", used as the latest snapshot" or "")
end

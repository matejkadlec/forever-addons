local _, FM = ...

-- Targeted searches: whenever the AH shows the auctions of one item (Auctionator's selling and
-- buying tabs do this all the time) the full price ladder is saved. Consecutive searches of the same
-- item are diffed by auction ID, which is exact: an auction that vanished long before its time ran out
-- was bought (or cancelled; cancels followed by a new listing of the same owner count as reposts).
--
-- Search record "s<time>,kind,full,auctions,ladder,gap,sold,soldValue,reposted,new"
--   kind: c = commodity, i = item; full: 1 when the AH sent every auction; ladder: "u:q/..."
-- item.a keeps the auctions of the last search: "<time>|<full>|aid:qty:buyout:secondsLeft:owner,..."
--
-- Live listings (FRV-214): FM.live[key] holds the listings of others of the newest full search of each item this
-- session ({ t = FM.Now() when the search went out, sent = GetTime() then (scan/SearchSent.lua, FRV-1040), ladder =
-- { { unit, qty }, ... }, qty, own, ownMin, kind }: own and ownMin your units and cheapest
-- unit price, FRV-50; an item sold per auction also bonus = { [bonusKey] = ladder } of each "of the ..." variant and
-- unread = the ladder of the listings whose link had no name yet, FRV-51, and bonusAt = { [bonusKey] = time } of the
-- variants searched alone since, FRV-727, with bonusSent as sent), also of a sniped item the log skips. A flip pick is
-- judged on them while they are newer than the snapshot it came from (FM.FlipLive, trade/calc/Reading.lua). While the AH is
-- open the flip picks of the plan shown are searched here, one every few seconds, when nothing else uses the AH
-- (FlipCheck below); a deep scan can be minutes old by the time you buy: the measurements are on FRV-214.

local Enc, Dec = FM.Enc, FM.Dec
local math_floor = math.floor
local table_concat = table.concat
local type = type
local tostring = tostring
local pairs = pairs
local ipairs = ipairs

local DEBOUNCE = 0.6
local MAX_DIFF_GAP = 24 * 3600
local pending = {}
local visit = 0 -- counts the AH openings and closings: an answer is read in the visit it came in
local KeySig = FM.SearchKeySig -- (scan/SearchSent.lua)
FM.live = FM.live or {}
FM.livePartial = FM.livePartial or {} -- the first batch of a longer answer, the same shape (the Sell tab, FRV-50)
FM.liveVariant = FM.liveVariant or {} -- variants searched alone, of an item no full search told (FRV-727), the same shape
-- An item's cheapest listing, yours included, from the newest browse search that showed it (FRV-391, below):
-- FM.liveMin[key] = { t, min, qty }; it can only end a flip (FM.FlipBrowseGone, trade/calc/Reading.lua), never confirm one
FM.liveMin = FM.liveMin or {}

local function OwnerTag(owners, containsOwner)
    if containsOwner then return "@" end
    local first = type(owners) == "table" and owners[1]
    if first == "player" then return "@" end
    if type(first) ~= "string" or first == "" or FM.IsSecret(first) then return "?" end
    if FM.IsOwnChar(first) then return "@" end
    return FM.Hash(first)
end

local function ParseAuctions(str)
    if type(str) ~= "string" or str == "" then return nil end
    local t, full, list = str:match("^([^|]*)|([^|]*)|(.*)$")
    if not t then return nil end
    local auctions = {}
    for _, entry in ipairs(FM.Split(list, ",")) do
        local f = FM.Split(entry, ":")
        if f[1] and f[1] ~= "" then
            auctions[f[1]] = { qty = Dec(f[2]) or 1, buyout = Dec(f[3]) or 0, left = Dec(f[4]) or 0, owner = f[5] or "?" }
        end
    end
    return { t = FM.Unstamp(t), full = full == "1", auctions = auctions }
end

---------------------------------------------------------------- the unit of an item search's row (FRV-276)
-- Up to 1.76, a row of an item search was saved with buyoutAmount as its buyout: the price of one of the auctions the
-- row groups, read as the price of all of them, so its unit price was that divided by the row's count (Craftsman's
-- Writ: Golden Rod, 9 auctions at 59s: "buy up to 6s 56c"). Once per bucket (r.itemSearchRepair) the auctions of each
-- item's last search (item.a) are mended where an item search wrote them: each row's buyout times its count, exact.
-- The search records ("s...", item.s) of item searches before the repair cannot be mended (a ladder level sums rows of
-- one unit and grouped ones alike) and stay as they are: their readers take from them only a level of one unit, which
-- a single auction made (FM.OldItemSearch, FM.SearchLevelQty). Bump the mark when this logic changes after a build
-- with it was synced
local ITEM_SEARCH_REPAIR = 1
FM.ITEM_SEARCH_REPAIR = ITEM_SEARCH_REPAIR

-- Whether item.s holds the record of an item search at this minute's stamp (the search that wrote item.a)
local function ItemSearchAt(s, stamp)
    return string.find(";" .. s, ";s" .. stamp .. ",i,", 1, true) ~= nil
end

function FM.RepairItemSearches(r)
    if type(r) ~= "table" or (type(r.itemSearchRepair) == "number" and r.itemSearchRepair >= ITEM_SEARCH_REPAIR) then return end
    local mended = 0
    for _, item in pairs(type(r.items) == "table" and r.items or {}) do
        local a = type(item) == "table" and item.a
        local stamp, full, list
        if type(a) == "string" then stamp, full, list = a:match("^([^|]*)|([^|]*)|(.*)$") end
        if stamp and type(item.s) == "string" and ItemSearchAt(item.s, stamp) then
            local entries = FM.Split(list, ",")
            for i, entry in ipairs(entries) do
                local f = FM.Split(entry, ":")
                local qty, buyout = Dec(f[2] or ""), Dec(f[3] or "")
                if qty and qty > 1 and buyout and buyout > 0 then
                    f[3] = Enc(buyout * qty)
                    entries[i] = table_concat(f, ":")
                    mended = mended + 1
                end
            end
            item.a = stamp .. "|" .. full .. "|" .. table_concat(entries, ",")
        end
    end
    r.itemSearchRepair = ITEM_SEARCH_REPAIR
    r.itemSearchRepaired = { t = FM.Now(), rows = mended }
    if mended > 0 then FM.dataVersion = (FM.dataVersion or 0) + 1 end
end

-- Whether a search record (its kind and time) is one of an item search from before that repair
function FM.OldItemSearch(kind, t)
    local r = FM.R()
    local repaired = r and type(r.itemSearchRepaired) == "table" and r.itemSearchRepaired.t
    return kind == "i" and type(t) == "number" and type(repaired) == "number" and t < repaired
end

-- The units of a record's ladder ("u:q/...") at this unit price, 0 without that level
function FM.SearchLevelQty(ladder, unit)
    for u, q in string.gmatch(type(ladder) == "string" and ladder or "", "([^:/]+):([^:/]+)") do
        if Dec(u) == unit then return Dec(q) or 0 end
    end
    return 0
end

-- rows: array of { aid, qty, buyout (total), left (seconds), owner }
local function Save(key, kind, rows, full)
    local now = FM.Now()
    local nowMinutes = math_floor((now - FM.EPOCH) / 60)
    local item = FM.Item(key)

    local levels = {}
    local entries = {}
    -- the cheapest unit price of others for the price graph (FRV-76): rows not yours, or a commodity row with more
    -- units than yours (one row holds every seller at its price); only from a full result, a partial one may not
    -- hold the cheapest unit
    local othersMin
    for i, row in ipairs(rows) do
        local unit = FM.UnitPrice(row.qty, row.buyout)
        levels[unit] = (levels[unit] or 0) + row.qty
        local others = row.owner ~= "@" or (row.othersQty or 0) > 0
        if full and others and (not othersMin or unit < othersMin) then othersMin = unit end
        entries[i] = Enc(row.aid) .. ":" .. Enc(row.qty) .. ":" .. Enc(row.buyout) .. ":" .. Enc(row.left) .. ":" .. row.owner
    end
    local ladder = FM.EncodeLadder(FM.SortedLevels(levels), 20)

    -- exact diff against the previous search of this item
    local prev = ParseAuctions(item.a)
    local diffFields = ""
    if prev and prev.full and full and now - prev.t > 0 and now - prev.t <= MAX_DIFF_GAP then
        local gap = now - prev.t
        local current = {}
        local newOwners = {}
        local newByQty = {} -- new auctions of unknown sellers, to spot cancel + cheaper repost
        local newQty = 0
        for _, row in ipairs(rows) do
            local id = Enc(row.aid)
            current[id] = row
            if not prev.auctions[id] then
                newOwners[row.owner] = true
                newQty = newQty + row.qty
                if row.owner == "?" then
                    local list = newByQty[row.qty]
                    if not list then
                        list = {}
                        newByQty[row.qty] = list
                    end
                    list[#list + 1] = row
                end
            end
        end
        local function LikelyRepost(old)
            local list = newByQty[old.qty]
            if not list then return false end
            local unit = FM.UnitPrice(old.qty, old.buyout)
            for _, row in ipairs(list) do
                local u = FM.UnitPrice(row.qty, row.buyout)
                if not row.matched and u < unit and u >= unit * 0.7 then
                    row.matched = true
                    return true
                end
            end
            return false
        end
        local sold, soldValue, reposted = 0, 0, 0
        for id, old in pairs(prev.auctions) do
            local still = current[id]
            if still then
                if still.qty < old.qty then -- partial buy of a commodity auction
                    local unit = FM.UnitPrice(old.qty, old.buyout)
                    sold = sold + (old.qty - still.qty)
                    soldValue = soldValue + (old.qty - still.qty) * unit
                end
            elseif old.left > gap + 60 then
                if (old.owner ~= "?" and newOwners[old.owner]) or (old.owner == "?" and LikelyRepost(old)) then
                    reposted = reposted + old.qty
                else
                    sold = sold + old.qty
                    soldValue = soldValue + old.buyout
                end
            end
        end
        diffFields = table_concat({ Enc(math_floor(gap / 60 + 0.5)), Enc(sold), Enc(soldValue), Enc(reposted), Enc(newQty) }, ",")
    end

    -- the diff's five fields stay in place (empty without a diff), others' cheapest is the 11th
    FM.AppendSearch(key, table_concat({ "s" .. Enc(nowMinutes), kind, full and "1" or "0", Enc(#rows), ladder,
        diffFields ~= "" and diffFields or ",,,,", Enc(othersMin) }, ","), nowMinutes)
    item.a = Enc(nowMinutes) .. "|" .. (full and "1" or "0") .. "|" .. table_concat(entries, ",")
    -- a full search is the freshest price we have of this item: Auctionator's tooltip line follows it
    -- too. A partial result may not hold the cheapest unit, so it is left alone rather than guessed.
    if full then
        local minUnit, totalQty = nil, 0
        for unit, qty in pairs(levels) do
            if not minUnit or unit < minUnit then minUnit = unit end
            totalQty = totalQty + qty
        end
        if minUnit then FM.FeedAuctionatorItem(key, minUnit, totalQty) end
    end
    FM.KeepDepth(key, "s")
    FM.ViewChanged() -- (the Flip rows follow the answer on their own, FM.FlipFollowSearch; no other row reads a search)
end

-- The listings of others of a full search (FRV-214): FM.live[key], newest first; a partial result may lack the
-- cheapest units and changes nothing there: it goes to FM.livePartial[key], which the Sell and Buy tabs read for their
-- own searches sorted by price (FRV-50, FRV-97). The plan shown hears of a full one (FM.FlipSearched, trade/picks/Flip.lua).
-- entry.list: every listing, yours too, cheapest first ({ unit, qty, own, left, link, auctionID, bonus }: an item's
-- auction with its link and its "of the ...", FRV-97; the last two of others' auctions only, FRV-496), for the Buy tab's
-- listings panel and its purchases; each auction's next bid that counts (minBid) and whether yours is the highest (myBid).
-- entry.bids: an item's auctions without a buyout (FRV-735), cheapest bid first ({ minBid, myBid, qty, own, left, link,
-- auctionID, bonus }), apart from the list: no ladder, count or price of the item reads them.
-- A partial answer sorted by price tells all listings under the dearest one it shows (entry.upTo, UpTo): flips are
-- judged on those too (FRV-625, FM.FlipPartial in trade/calc/Reading.lua), nothing else is

-- Into the bucket of the open Auction House (FRV-896)
Save = FM.AtHouse(Save)

-- The unit price up to which a partial answer shows every listing: the price of its last row when its rows are in
-- ascending order of price (an item's, whose list can be sorted by other columns: with two prices at least), else nil
local function UpTo(rows, kind)
    local last, prices = nil, 0
    for _, row in ipairs(rows) do
        local unit = FM.UnitPrice(row.qty, row.buyout)
        if last and unit < last then return nil end
        if unit ~= last then prices = prices + 1 end
        last = unit
    end
    return (prices >= 2 or kind ~= "i") and last or nil
end

-- The Flip tab's rows and the plan's flip picks of an item (or several, a browse answer) follow an answer; an error
-- there leaves the rest of the capture going
local function FlipsFollow(keys)
    if FM.openHouse then return end -- they are your faction's listings (FRV-896)
    if FM.FlipFollowSearch then
        local ok, err = pcall(FM.FlipFollowSearch, keys)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
    if FM.FlipSearched then
        for _, key in ipairs(type(keys) == "table" and keys or { keys }) do FM.FlipSearched(key) end
    end
end

-- The listings of an answer's rows, cheapest first, as entry.list. Yours keep their auction ID as ownID, never as auctionID:
-- a listing's auctionID is one to buy. It tells which of your auctions the answer holds and which of several at one price
-- the AH sells first (ui/Auctions.lua, FRV-1005, FRV-1016)
local function ListOf(rows)
    local list = {}
    for _, row in ipairs(rows) do
        local n = row.owner ~= "@" and row.qty or (row.othersQty or 0)
        local unit = FM.UnitPrice(row.qty, row.buyout)
        if n > 0 then
            -- (its auction ID and its "of the ..." for a click that buys it, FRV-496)
            list[#list + 1] = { unit = unit, qty = n, left = row.left, link = row.link, auctionID = row.auctionID, bonus = row.bonus,
                minBid = row.minBid, myBid = row.myBid }
        end
        if row.qty > n then
            list[#list + 1] = { unit = unit, qty = row.qty - n, own = true, ownID = row.auctionID, left = row.left, link = row.link,
                minBid = row.minBid }
        end
    end
    return list
end

-- The live entry of these listings ("i": an item sold per auction, "c": a stackable good) at time t; bids: the item's
-- auctions without a buyout (nil: none)
local function EntryOf(list, kind, t, bids)
    table.sort(list, function(a, b)
        if a.unit ~= b.unit then return a.unit < b.unit end
        return (a.own and 1 or 0) < (b.own and 1 or 0)
    end)
    local item = kind == "i"
    local levels, qty = {}, 0
    local own, ownMin = 0, nil -- your own units and your cheapest unit price (the Sell tab never undercuts it, FRV-50)
    local aids = item and {} or nil -- an item's auctions of others, for your buyouts of them (review round 2)
    -- an item's listings of others per "of the ..." variant, and those whose variant the link did not tell (FRV-51: the
    -- Auctions tab's Undercut of a gear variant)
    local byBonus, unread = {}, {}
    for _, e in ipairs(list) do
        if e.own then
            own = own + e.qty
            if not ownMin or e.unit < ownMin then ownMin = e.unit end
        else
            levels[e.unit] = (levels[e.unit] or 0) + e.qty
            qty = qty + e.qty
            if aids and e.auctionID then aids[e.auctionID] = e.qty end
            local into = unread
            if e.bonus then
                byBonus[e.bonus] = byBonus[e.bonus] or {}
                into = byBonus[e.bonus]
            end
            into[e.unit] = (into[e.unit] or 0) + e.qty
        end
    end
    local entry = { t = t, ladder = FM.SortedLevels(levels), qty = qty, aids = aids, own = own, ownMin = ownMin,
        kind = kind or "c", list = list }
    if item and bids and bids[1] then
        table.sort(bids, function(a, b)
            if (a.minBid or 0) ~= (b.minBid or 0) then return (a.minBid or 0) < (b.minBid or 0) end
            return (a.auctionID or 0) < (b.auctionID or 0)
        end)
        entry.bids = bids
    end
    if item then
        entry.bonus = {}
        for bonus, of in pairs(byBonus) do entry.bonus[bonus] = FM.SortedLevels(of) end
        entry.unread = FM.SortedLevels(unread)
    end
    return entry
end

-- The price watch of an item on what an answer listed; a neutral Auction House's prices are not the ones it watches (FRV-896)
local function Watched(key, ...)
    if FM.openHouse or not (FM.WatchOf and FM.WatchOf(key)) then return end
    local ok, err = pcall(FM.WatchSearched, key, ...)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

-- upTo: the price up to which a partial answer shows every listing, where the caller knows it (nil: read from the rows);
-- sent: when the answer's search went out (GetTime; nil: not known, so now), the time of the list (FRV-1040)
local function Live(key, rows, full, kind, bids, upTo, sent)
    local entry = EntryOf(ListOf(rows), kind, FM.SearchTime(sent), bids)
    entry.sent = sent or GetTime()
    if not full then
        -- the first batch of a longer answer: sorted by price it holds the cheapest listings, which the Sell tab prices
        -- from (FRV-50, review round 1 of PR 100)
        entry.partial, entry.upTo = true, upTo or UpTo(rows, kind)
        FM.livePartial[key] = entry
        if entry.upTo then FlipsFollow(key) end
        if FM.SellSearched then FM.SellSearched(key) end
        if FM.BuySearched then FM.BuySearched(key, nil, sent) end -- the Buy tab's row and listings (FRV-97, ui/buy/Frames.lua)
        if FM.AuctionsChanged then FM.AuctionsChanged(key) end -- its cheapest listings for your auctions of it (FRV-51)
        return
    end
    FM.livePartial[key], FM.liveVariant[key] = nil, nil
    if FM.AnsweredView then FM.AnsweredView(key, FM.live[key], entry) end -- a listing of yours overtaken (FRV-1020)
    FM.live[key] = entry
    -- the item's price watch (FRV-145, trade/Watch.lua) on the ladder of others of every full search, also the sniper's
    -- searches that are logged only once per 10 minutes (FRV-149); a partial one may lack the cheapest units
    Watched(key, entry.ladder)
    -- the Flip tab's row of the item is judged on it at once, as Picks judges it (FRV-390, trade/calc/)
    FlipsFollow(key)
    if FM.SellSearched then FM.SellSearched(key) end -- the Sell tab prices the item from it (FRV-50, ui/sell/Events.lua)
    if FM.BuySearched then FM.BuySearched(key, nil, sent) end -- the Buy tab's row and listings (FRV-97, ui/buy/Frames.lua)
    if FM.AuctionsChanged then FM.AuctionsChanged(key) end -- Undercut and Ahead of your auctions of it (FRV-136)
end
FM.SearchLive = Live -- for the tests

-- The bonus IDs of a listing: of others as read, of yours from its link (nil: not told)
local function BonusOf(e)
    if e.bonus or not (e.own and type(e.link) == "string") or FM.LinkNameless(e.link) then return e.bonus end
    return FM.GearBonusKey(FM.GearVariant(e.link))
end
FM.ListingBonus = BonusOf

-- The entry was ({} of none) with these listings (bids: those without a buyout) in place of the variant's, whose search went
-- out at sent: the rest stays
local function WithVariant(was, list, bonus, t, bids, sent)
    local ids, merged = {}, {}
    for i, e in ipairs(list) do
        merged[i] = e
        if e.auctionID then ids[e.auctionID] = true end
    end
    for _, e in ipairs(type(was.list) == "table" and was.list or {}) do
        -- (a listing whose variant was not read yet is the same auction)
        if BonusOf(e) ~= bonus and not (e.auctionID and ids[e.auctionID]) then merged[#merged + 1] = e end
    end
    local without = {}
    for i, e in ipairs(bids) do
        without[i] = e
        if e.auctionID then ids[e.auctionID] = true end
    end
    for _, e in ipairs(type(was.bids) == "table" and was.bids or {}) do
        if BonusOf(e) ~= bonus and not (e.auctionID and ids[e.auctionID]) then without[#without + 1] = e end
    end
    local entry = EntryOf(merged, "i", t, without)
    entry.sent, entry.bonusAt, entry.bonusSent = was.sent, {}, {}
    for other, at in pairs(was.bonusAt or {}) do entry.bonusAt[other] = at end
    for other, at in pairs(was.bonusSent or {}) do entry.bonusSent[other] = at end
    entry.bonusAt[bonus], entry.bonusSent[bonus] = FM.SearchTime(sent), sent or GetTime()
    return entry
end

-- The one bonus the rows' links tell, nil without any; second value whether they tell several
local function ToldBonus(rows, bids)
    local bonus
    for _, of in ipairs({ rows, bids }) do
        for _, row in ipairs(of) do
            if row.bonus and bonus and row.bonus ~= bonus then return nil, true end
            bonus = bonus or row.bonus
        end
    end
    return bonus, false
end

-- The listings of one variant (bonus; "" those without a suffix) in the item's live entry, or without one in FM.liveVariant
local function KeepVariant(key, itemKey, list, bonus, bids, sent)
    local live = FM.live[key]
    if type(live) == "table" and live.kind == "i" then
        local entry = WithVariant(live, list, bonus, live.t, bids, sent)
        FM.live[key] = entry
        -- the other variants are as old as the entry: a later snapshot tells the item's cheapest better
        local last = FM.HouseR().last
        -- (one part of a check of the whole item tells the watch nothing by itself, FM.SearchUnion does at its end)
        local part = FM.SearchPartOfItem and FM.SearchPartOfItem(itemKey)
        if not part and not (last and last.t and last.t > live.t) then Watched(key, entry.ladder) end
        FlipsFollow(key)
    else
        local entry = WithVariant(FM.liveVariant[key] or {}, list, bonus, FM.SearchTime(sent), bids, sent)
        entry.only = true
        FM.liveVariant[key] = entry
    end
    if FM.SellSearched then FM.SellSearched(key) end
    if FM.BuySearched then FM.BuySearched(key, bonus, sent) end
    if FM.AuctionsChanged then FM.AuctionsChanged(key) end
end

-- The rows ({}: none listed) of the item's key without a suffix, searched by itself beside its variants (FRV-1123)
local function PlainAlone(itemKey, rows, bids, sent)
    if FM.SearchPartOfItem and FM.SearchPartOfItem(itemKey) then return end
    local list = ListOf(rows)
    for _, of in ipairs({ list, bids or {} }) do
        for _, e in ipairs(of) do
            if not e.own then e.bonus = e.bonus or "" end
        end
    end
    KeepVariant(tostring(itemKey.itemID), itemKey, list, "", bids or {}, sent)
end

-- One variant's answer (FRV-727): a search of "Gladius of the Boar" by its own key, the search queue's or Blizzard's Buy
-- page's, says nothing of "of the Gorilla". Its rows take the place of the variant's in the item's live entry, whose own
-- time stays (entry.bonusAt[bonus]: when a variant was searched after it). Without such an entry the variant goes into
-- FM.liveVariant[key] (entry.only: no word of any other variant), which only readers of one variant look at
-- (FM.LiveAnswer, core/Store.lua): nothing there is judged as the item's listings. No record is saved of either. The
-- first batch of a longer answer changes nothing: that search may be sorted by something else than the price.
-- rows: the answer's, {} for none listed; bids: those without a buyout. Returns whether the answer is kept: nothing
-- changes while it is not known which variant the key names. The search queue knows it of its own searches (FM.SearchWants,
-- FRV-759): a row of that key whose link tells nothing is the variant it asked for
local function LiveVariant(itemKey, rows, full, bids, sent)
    local key = FM.KeyFromItemKey(itemKey)
    bids = bids or {}
    local bonus, several = ToldBonus(rows, bids)
    if bonus then FM.LearnVariantKey(itemKey, bonus) end
    local waits, want = false, nil
    if FM.SearchWants then waits, want = FM.SearchWants(itemKey) end
    if want or (several and waits) then
        bonus = want or FM.VariantBonus(itemKey)
    elseif several then
        return false
    elseif not bonus then
        bonus = FM.VariantBonus(itemKey)
        if bonus and bonus:find("^s") and not waits then bonus = nil end -- (its stand-in: only for the queue's own)
    end
    if not (full and key and bonus) or bonus == "" then return false end
    local list, standIn = ListOf(rows), bonus:find("^s") ~= nil
    for _, of in ipairs({ list, bids }) do
        for _, e in ipairs(of) do
            -- (a link that tells another variant is believed: Buy must never offer it as this one)
            if not e.own and (standIn or not e.bonus) then e.bonus = bonus end
        end
    end
    KeepVariant(key, itemKey, list, bonus, bids, sent)
    return true
end

-- What the search queue put together from the answers of an item's variants (FRV-759): rows and bids of them all. upTo nil:
-- every variant listed was read, so it is the item's whole list; else every listing up to that price is in it. No record
-- is saved: the answers came one after another. The item's price watch reads such a part too (FRV-778): its cheapest
-- listings are there. sent: when the first of its searches went out. Returns how many of the rows tell a price (0 with upTo:
-- nothing is kept)
function FM.SearchUnion(key, rows, bids, upTo, sent)
    if upTo then
        local kept = {}
        for _, row in ipairs(rows) do
            if FM.UnitPrice(row.qty, row.buyout) <= upTo then kept[#kept + 1] = row end
        end
        rows = kept
        if not rows[1] then return 0 end
    end
    Live(key, rows, upTo == nil, "i", bids, upTo, sent)
    if upTo then Watched(key, FM.livePartial[key].ladder, nil, true) end
    return #rows
end

-- A complete browse answer of the item's name (its search sent at sent) did not list this variant: none of it is listed (FRV-759)
function FM.SearchVariantAbsent(key, bonus, sent)
    local into = type(FM.live[key]) == "table" and FM.live[key].kind == "i" and FM.live or FM.liveVariant
    local was = into[key]
    local entry = WithVariant(was or {}, {}, bonus, into == FM.live and was.t or FM.SearchTime(sent), {}, sent)
    entry.only = into == FM.liveVariant or nil
    into[key] = entry
    if FM.SellSearched then FM.SellSearched(key) end
    if FM.BuySearched then FM.BuySearched(key, bonus, sent) end
    if FM.AuctionsChanged then FM.AuctionsChanged(key) end
end

---------------------------------------------------------------- answers that find nothing, browse searches (FRV-391)
-- An answer with nothing listed is news as well: a flip of the item is gone. A commodity's empty full answer always
-- counted (review round 4 of FRV-214). An item search answered empty counts only when the search is one that finds
-- the item: a sell search by its bare item ID (SendSellSearchQuery, seen in game answering with every "of the ..."
-- variant: the Sell tab, the Upgrades buy window and the flip check below), or a search of an item key a browse search
-- listed (Blizzard's Buy page and Auctionator's buy view search the AH's own key, with its item level) when that item
-- search itself asked for no level range: Blizzard's Buy page sends the search bar's saved range with it
-- (AuctionHouseFrameMixin:QueryItem, RefreshSearchResults; review round 1 of PR 158), and such an answer may leave the
-- item out. A bare item ID's SendSearchQuery of an item sold per auction is not verified in game: its empty answer is
-- left alone.

local ASKED_WAIT = 10 -- a search answered within this long is that search's answer
local sellAsked = {}  -- [itemID] = GetTime() of a SendSellSearchQuery of it (ours or anyone's); a variant's: [its KeySig]
local browseKeys = {} -- [itemID:itemLevel:itemSuffix] = true: the item keys a browse search listed this session
local keyAsked = {}   -- [itemID:itemLevel:itemSuffix] = { at = GetTime(), levels = a level range asked } of the
                      -- newest SendSearchQuery / RefreshItemSearchResults of that key

local function Number(v)
    return type(v) == "number" and not FM.IsSecret(v)
end

-- An item key the AH showed itself (the search queue searches it, FRV-744): its search finds the item, as a browse row's
function FM.SearchKeyKnown(itemKey)
    browseKeys[KeySig(itemKey)] = true
end

-- An item search answered with nothing listed: an empty live entry when the search is one that finds the item. found: it
-- found auctions of it, none with a buyout (FRV-625): bids, them (FRV-735). One variant's key: that variant has nothing
-- listed (FRV-727)
local function EmptyItemAnswer(itemKey, found, bids)
    local id = itemKey.itemID
    if not Number(id) then return end
    local whole = FM.WholeItemKey(itemKey)
    local ok, full = pcall(C_AuctionHouse.HasFullItemSearchResults, itemKey)
    full = ok and full == true
    -- the search queue's own request of an item whose kind nobody knows: one empty answer proves nothing (FRV-726)
    local verdict = whole and full and not found and FM.SearchEmpty and FM.SearchEmpty(id, "i")
    local stored = false
    if full and verdict ~= "hold" then
        local sig, now = KeySig(itemKey), GetTime()
        -- (a sell search is answered under its bare key: an answer with an item level is another search's, FRV-758)
        local bare = not whole or (itemKey.itemLevel or 0) == 0
        local asked = bare and sellAsked[whole and id or sig]
        local search = keyAsked[sig]
        local byKey = browseKeys[sig] and search and now - search.at < ASKED_WAIT and not search.levels
        stored = found or verdict == "both" or (asked and now - asked < ASKED_WAIT) or byKey and true or false
    end
    if not whole then
        stored = stored and LiveVariant(itemKey, {}, true, bids, FM.SearchSentAt(itemKey))
        if FM.SearchRead then FM.SearchRead(itemKey, 0, full, stored, {}, bids) end
        return
    end
    -- (the key without a suffix of an item with variants: one part of the queue's check, not the item)
    local part = FM.SearchPart and FM.SearchPart(id)
    if stored and not part then Live(tostring(id), {}, true, "i", bids, nil, FM.SearchSentAt(itemKey)) end
    if stored and part then PlainAlone(itemKey, {}, bids, FM.SearchSentAt(itemKey)) end
    if FM.SearchRead then FM.SearchRead(id, 0, full, stored, {}, bids) end
end
FM.SearchEmptyItem = EmptyItemAnswer -- for the tests

-- Browse searches (Blizzard's Browse page, Auctionator's Shopping): a browse row shows an item's cheapest listing
-- (minPrice, yours included) and its count, not its ladder. Every row is kept in FM.liveMin and its item key in
-- browseKeys. An unfiltered search whose term is an item's whole name (Auctionator's exact search "Name" sends the name
-- and keeps the rows of that name itself; Blizzard's search box sends what you typed) is judged once its answer is
-- complete (HasFullBrowseResults): a flip of the Flip tab or the plan whose item has that name and is not among its
-- rows has nothing listed, an empty live entry. A level range, a category, a filter other than the qualities (or
-- qualities without the item's) or a part of a name prove nothing
local browse = { query = nil, seen = {}, judged = true, at = nil } -- at: when the query went out (GetTime)

-- The item quality each quality filter of Enum.AuctionHouseFilter keeps
local QUALITY_OF
local function QualityOf(filter)
    if not QUALITY_OF then
        local F = Enum and Enum.AuctionHouseFilter or {}
        QUALITY_OF = { [F.PoorQuality or 6] = 0, [F.CommonQuality or 7] = 1, [F.UncommonQuality or 8] = 2,
            [F.RareQuality or 9] = 3, [F.EpicQuality or 10] = 4, [F.LegendaryQuality or 11] = 5,
            [F.ArtifactQuality or 12] = 6 }
    end
    return QUALITY_OF[filter]
end

-- A browse query that names an item exactly and narrows nothing: { term (lower case), qualities (nil: every
-- quality) }, else nil
local function ExactQuery(query)
    if type(query) ~= "table" then return nil end
    local term = query.searchString
    if type(term) ~= "string" or FM.IsSecret(term) then return nil end
    term = strtrim(term)
    term = term:match('^"(.*)"$') or term -- the quotes of an exact search typed into Blizzard's box
    if term == "" then return nil end
    for _, level in ipairs({ query.minLevel or 0, query.maxLevel or 0 }) do
        if not Number(level) or level > 0 then return nil end
    end
    if type(query.itemClassFilters) == "table" and next(query.itemClassFilters) ~= nil then return nil end
    local exact = Enum and Enum.AuctionHouseFilter and Enum.AuctionHouseFilter.ExactMatch or 5
    local qualities
    for _, filter in ipairs(type(query.filters) == "table" and query.filters or {}) do
        local quality = QualityOf(filter)
        if quality then
            qualities = qualities or {}
            qualities[quality] = true
        elseif filter ~= exact and filter ~= 0 then
            return nil -- a filter that narrows the answer (usable only, uncollected, ...)
        end
    end
    return { term = string.lower(term), qualities = qualities }
end

-- Whether the item is named exactly as the query's term (any case) and of a quality it keeps
local function NamedAs(id, q)
    local item = C_Item
    if not (item and item.GetItemNameByID) then return false end
    local ok, name = pcall(item.GetItemNameByID, id)
    if not ok or type(name) ~= "string" or FM.IsSecret(name) or string.lower(name) ~= q.term then return false end
    if not q.qualities then return true end
    local okQ, quality = pcall(item.GetItemQualityByID, id)
    return okQ and Number(quality) and q.qualities[quality] == true
end

-- The rows of a browse answer into FM.liveMin and browseKeys; returns the keys whose cheapest listing it gave
local function BrowseRows(rows)
    local now, keys, mins = FM.SearchTime(browse.at), {}, {}
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        local itemKey = type(row) == "table" and row.itemKey
        local id = type(itemKey) == "table" and itemKey.itemID
        if Number(id) then
            browse.seen[id] = true
            browseKeys[KeySig(itemKey)] = true
            FM.LearnItemKey(itemKey)
            local price, qty = row.minPrice, row.totalQuantity
            FM.VariantSeen(itemKey, price, qty)
            if FM.WholeItemKey(itemKey) and Number(price) and price > 0 then
                local key = tostring(id)
                if not mins[key] then keys[#keys + 1] = key end
                if not mins[key] or price < mins[key].min then
                    mins[key] = { t = now, min = price, qty = Number(qty) and qty or nil }
                end
            end
        end
    end
    for key, e in pairs(mins) do FM.liveMin[key] = e end
    return keys
end

-- The keys of the Flip tab's rows and the plan's flips that a complete exact name search did not show: none listed
local function BrowseAbsent()
    local q = browse.query
    if browse.judged or not q then return {} end
    local ok, full = pcall(C_AuctionHouse.HasFullBrowseResults)
    if not ok or full ~= true then return {} end
    browse.judged = true
    local trade, wanted, gone = FM.trade, {}, {}
    for _, row in ipairs(type(trade) == "table" and type(trade.flips) == "table" and trade.flips or {}) do
        wanted[row.key] = true
    end
    for _, pick in ipairs(type(trade) == "table" and type(trade.picks) == "table" and trade.picks or {}) do
        if pick.kind == "flip" then wanted[pick.key] = true end
    end
    for key in pairs(wanted) do
        local id = FM.ItemIDFromKey(key)
        if id and tostring(id) == key and not browse.seen[id] and NamedAs(id, q) then gone[#gone + 1] = key end
    end
    return gone
end

-- A browse answer (its first rows, or the rows a later batch added)
local function OnBrowse(rows)
    local keys = BrowseRows(rows)
    for _, key in ipairs(BrowseAbsent()) do
        Live(key, {}, true, FM.SearchKind and FM.SearchKind(key) or "i", nil, nil, browse.at)
    end
    if FM.SearchBrowsed then FM.SearchBrowsed() end -- the search queue's own query (FRV-759)
    if not keys[1] then return end
    -- the Flip tab's rows and the plan's flip picks of these items follow (a cheapest listing above a flip's price)
    FlipsFollow(keys)
end
FM.SearchBrowse = OnBrowse -- for the tests

FM.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
    local ah = C_AuctionHouse
    if not (ah and ah.GetBrowseResults) then return end
    local ok, rows = pcall(ah.GetBrowseResults)
    if not ok then return end
    local okRun, err = pcall(OnBrowse, rows)
    if not okRun and geterrorhandler then geterrorhandler()(err) end
end)

FM.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(added)
    local ok, err = pcall(OnBrowse, added)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)

-- Who searched what: a sell search of an item (its empty answer counts), an item search of a key (with or without a
-- level range), a browse query (its term), a search of favorites or of item keys (a browse answer by no name). Hooked,
-- never called here
local searchesHooked = false
local function HookSearches()
    local ah = C_AuctionHouse
    if searchesHooked or not (ah and hooksecurefunc) then return end
    searchesHooked = true
    if ah.SendSellSearchQuery then
        hooksecurefunc(ah, "SendSellSearchQuery", function(itemKey)
            local id = type(itemKey) == "table" and itemKey.itemID
            if not Number(id) then return end
            sellAsked[FM.WholeItemKey(itemKey) and id or KeySig(itemKey)] = GetTime()
            FM.SearchAsked(itemKey)
        end)
    end
    -- an item search of a key, and whether it asked for a level range (min or max above 0; a value not read counts as one)
    local function Levels(minLevel, maxLevel)
        for _, level in ipairs({ minLevel or 0, maxLevel or 0 }) do
            if not Number(level) or level > 0 then return true end
        end
        return false
    end
    for _, name in ipairs({ "SendSearchQuery", "RefreshItemSearchResults" }) do
        if ah[name] then
            local levelsAt = name == "SendSearchQuery" and 4 or 2 -- (itemKey, sorts, separateOwnerItems, min, max), (itemKey, min, max)
            hooksecurefunc(ah, name, function(itemKey, ...)
                if type(itemKey) ~= "table" or not Number(itemKey.itemID) then return end
                local args = { ... }
                keyAsked[KeySig(itemKey)] = { at = GetTime(), levels = Levels(args[levelsAt - 1], args[levelsAt]) }
                FM.SearchAsked(itemKey)
            end)
        end
    end
    if ah.RefreshCommoditySearchResults then
        hooksecurefunc(ah, "RefreshCommoditySearchResults", function(itemID)
            if Number(itemID) then FM.SearchAsked({ itemID = itemID }) end
        end)
    end
    if ah.SendBrowseQuery then
        hooksecurefunc(ah, "SendBrowseQuery", function(query)
            browse.query, browse.seen, browse.judged, browse.at = ExactQuery(query), {}, false, FM.SearchStamp()
            FM.VariantBrowse()
        end)
    end
    for _, name in ipairs({ "SearchForFavorites", "SearchForItemKeys" }) do
        if ah[name] then
            hooksecurefunc(ah, name, function()
                browse.query, browse.seen, browse.judged, browse.at = nil, {}, true, FM.SearchStamp()
                FM.VariantBrowse()
            end)
        end
    end
end
FM.SearchHook = HookSearches -- for the tests

local function CaptureCommodity(itemID)
    -- while sniping, a sniped item is searched every few seconds: log it once per 10 minutes only (its live listings
    -- are kept every time)
    local skip = (FM.SnipeSkipCapture and FM.SnipeSkipCapture(tostring(itemID)))
        or (FM.FlipCheckSkipSave and FM.FlipCheckSkipSave(tostring(itemID)))
    local ah = C_AuctionHouse
    if not (ah and ah.GetNumCommoditySearchResults and ah.GetCommoditySearchResultInfo) then return end
    local n = ah.GetNumCommoditySearchResults(itemID)
    if type(n) ~= "number" or FM.IsSecret(n) then return end
    local full = ah.HasFullCommoditySearchResults and ah.HasFullCommoditySearchResults(itemID) or false
    local sent = FM.SearchSentAt({ itemID = itemID })
    if FM.IsSecret(full) then full = false end
    if n <= 0 then
        -- none listed at all (review round 4): a full answer is an empty ladder for the live check of a flip pick (an
        -- item sold per auction: EmptyItemAnswer above)
        local stored = full and not (FM.SearchEmpty and FM.SearchEmpty(itemID, "c") == "hold")
        if stored then Live(tostring(itemID), {}, true, nil, nil, nil, sent) end
        if FM.SearchRead then FM.SearchRead(itemID, 0, full, stored) end
        return
    end
    local rows = {}
    for i = 1, n do
        local r = ah.GetCommoditySearchResultInfo(itemID, i)
        if type(r) == "table" and type(r.unitPrice) == "number" and type(r.quantity) == "number" and r.quantity > 0
            and not FM.IsSecret(r.unitPrice) then
            local mine = r.numOwnerItems
            rows[#rows + 1] = {
                aid = r.auctionID or i,
                qty = r.quantity,
                buyout = r.unitPrice * r.quantity,
                left = r.timeLeftSeconds or 0,
                owner = OwnerTag(r.owners, (mine or 0) > 0),
                -- units of others in a row that holds yours too (the price graph's cheapest of others)
                othersQty = (type(mine) == "number" and not FM.IsSecret(mine) and mine > 0) and (r.quantity - mine) or nil
            }
        end
    end
    if #rows > 0 then
        Live(tostring(itemID), rows, full, nil, nil, nil, sent)
        if FM.SearchRead then FM.SearchRead(itemID, #rows, full, true) end
        if skip then return end
        Save(tostring(itemID), "c", rows, full)
        if FM.SnipeCaptured then FM.SnipeCaptured(tostring(itemID)) end
        if FM.FlipCheckSaved then FM.FlipCheckSaved(tostring(itemID)) end
    end
end

-- The next bid that counts of an item search's row and whether the highest one is yours (FRV-735)
local function BidOf(r)
    local minBid, bidder, me = r.minBid, r.bidder, UnitGUID and UnitGUID("player")
    if type(minBid) ~= "number" or FM.IsSecret(minBid) or minBid <= 0 then minBid = nil end
    local mine = type(bidder) == "string" and not FM.IsSecret(bidder) and type(me) == "string" and not FM.IsSecret(me) and bidder == me
    return minBid, mine or nil
end

-- A row without a buyout as a listing of entry.bids
local function BidRow(r)
    local link = type(r.itemLink) == "string" and not FM.IsSecret(r.itemLink) and r.itemLink or nil
    local qty = type(r.quantity) == "number" and not FM.IsSecret(r.quantity) and r.quantity > 0 and r.quantity or 1
    local own = not FM.IsSecret(r.containsOwnerItem) and r.containsOwnerItem or nil
    local minBid, mine = BidOf(r)
    local id = type(r.auctionID) == "number" and not FM.IsSecret(r.auctionID) and r.auctionID or nil
    return { minBid = minBid, myBid = mine, qty = qty, own = own, ownID = own and id or nil, link = link,
        left = r.timeLeftSeconds or FM.BAND_MIN_SECONDS[r.timeLeft or 0] or 0,
        bonus = link and not FM.LinkNameless(link) and FM.GearBonusKey(FM.GearVariant(link)) or nil,
        auctionID = not own and id or nil }
end

local function CaptureItem(itemKey)
    local whole = FM.WholeItemKey(itemKey) -- else one "of the ..." variant's answer (FRV-727)
    local ah = C_AuctionHouse
    if not (ah and ah.GetNumItemSearchResults and ah.GetItemSearchResultInfo) then return end
    local n = ah.GetNumItemSearchResults(itemKey)
    if type(n) ~= "number" or FM.IsSecret(n) then return end
    if n <= 0 then return EmptyItemAnswer(itemKey) end -- nothing listed (FRV-391)
    local full = ah.HasFullItemSearchResults and ah.HasFullItemSearchResults(itemKey) or false
    local byKey, bids = {}, {} -- [key] = the rows with a buyout, those without one
    local names = {}
    local unread = false -- a row whose buyout the client did not tell
    for i = 1, n do
        local r = ah.GetItemSearchResultInfo(itemKey, i)
        local buyout = type(r) == "table" and r.buyoutAmount
        if type(r) ~= "table" or FM.IsSecret(buyout) then
            unread = true
        elseif type(buyout) ~= "number" or buyout <= 0 then
            local key = FM.KeyFromLink(r.itemLink) or FM.KeyFromItemKey(itemKey)
            if key then
                bids[key] = bids[key] or {}
                table.insert(bids[key], BidRow(r))
            end
        end
        if type(r) == "table" and type(r.buyoutAmount) == "number" and r.buyoutAmount > 0
            and not FM.IsSecret(r.buyoutAmount) then
            local key = FM.KeyFromLink(r.itemLink) or FM.KeyFromItemKey(itemKey)
            if key then
                -- different names under one item ID: random suffix variants
                local name = type(r.itemLink) == "string" and not FM.IsSecret(r.itemLink) and r.itemLink:match("%[(.-)%]")
                if name and name ~= "" then -- an empty name (item data not loaded) is no name (FRV-138)
                    if not names[key] then
                        names[key] = name
                    elseif names[key] ~= name then
                        FM.MarkVariants(key)
                    end
                end
                local qty = (type(r.quantity) == "number" and r.quantity > 0 and not FM.IsSecret(r.quantity)) and r.quantity or 1
                local left = r.timeLeftSeconds or FM.BAND_MIN_SECONDS[r.timeLeft or 0] or 0
                local rows = byKey[key]
                if not rows then
                    rows = {}
                    byKey[key] = rows
                end
                -- a row groups `quantity` auctions of one unit each and buyoutAmount is the price of one of them (FRV-276,
                -- docs/forever-api-notes.md): the row's buyout here is all of them, as a commodity row's is
                -- its "of the ..." (FRV-51), nil when the link's name is empty: its variant is not known yet
                local link = r.itemLink
                local bonus = (type(link) == "string" and not FM.IsSecret(link) and not FM.LinkNameless(link))
                    and FM.GearBonusKey(FM.GearVariant(link)) or nil
                if type(r.itemKey) == "table" then
                    FM.LearnItemKey(r.itemKey, bonus)
                end
                -- one row of yours and others' at one price (a search that does not ask for yours apart, FRV-744): at least
                -- one unit per other seller is theirs
                local owners = r.totalNumberOfOwners
                if type(owners) ~= "number" or FM.IsSecret(owners) then owners = type(r.owners) == "table" and #r.owners or 1 end
                local mixed = r.containsOwnerItem and owners > 1 and qty > 1
                local minBid, myBid = BidOf(r)
                rows[#rows + 1] = { aid = r.auctionID or i, qty = qty, buyout = r.buyoutAmount * qty, left = left,
                    owner = OwnerTag(r.owners, r.containsOwnerItem), bonus = bonus,
                    othersQty = mixed and math.min(owners - 1, qty - 1) or nil, minBid = minBid, myBid = myBid,
                    link = (type(link) == "string" and not FM.IsSecret(link)) and link or nil, -- the Buy tab's listing (FRV-97)
                    -- (which of a mixed row's auctions the ID names is not told: it may be yours)
                    auctionID = not mixed and type(r.auctionID) == "number" and not FM.IsSecret(r.auctionID) and r.auctionID or nil }
            end
        end
    end
    -- only auctions without a buyout (FRV-625): nothing to buy, the same news as none listed
    if next(byKey) == nil and not unread then return EmptyItemAnswer(itemKey, true, bids[FM.KeyFromItemKey(itemKey)]) end
    if not whole then
        local key = FM.KeyFromItemKey(itemKey)
        local rows = byKey[key]
        local stored = rows and LiveVariant(itemKey, rows, full == true, bids[key], FM.SearchSentAt(itemKey)) or false
        if FM.SearchRead then FM.SearchRead(itemKey, rows and #rows or 0, full == true, stored, rows or {}, bids[key]) end
        return
    end
    local own = Number(itemKey.itemID) and tostring(itemKey.itemID)
    if own and byKey[own] and FM.SearchPart and FM.SearchPart(itemKey.itemID) then
        if full == true then PlainAlone(itemKey, byKey[own], bids[own], FM.SearchSentAt(itemKey)) end
        FM.SearchRead(itemKey.itemID, #byKey[own], full == true, full == true, byKey[own], bids[own])
        return
    end
    for key, rows in pairs(byKey) do
        -- the answer to the flip check's own search is logged once per 10 minutes (review round 5), so is the sniper's
        -- search of a watched item sold per auction (FRV-151)
        if not ((FM.FlipCheckSkipSave and FM.FlipCheckSkipSave(key)) or (FM.SnipeSkipCapture and FM.SnipeSkipCapture(key))) then
            Save(key, "i", rows, full)
            if FM.FlipCheckSaved then FM.FlipCheckSaved(key) end
            if FM.SnipeCaptured then FM.SnipeCaptured(key) end
        end
        Live(key, rows, full, "i", bids[key], nil, FM.SearchSentAt(itemKey))
    end
    -- the search queue's request of the item is answered (FRV-726)
    local rows = own and byKey[own]
    if rows and FM.SearchRead then FM.SearchRead(itemKey.itemID, #rows, full, true) end
end

local function Debounced(id, fn, arg)
    if pending[id] then return end
    pending[id] = true
    local house, mine = FM.openHouse, visit
    C_Timer.After(DEBOUNCE, function()
        if visit ~= mine then return end -- the AH closed since: the client's list is no answer any more (FRV-1040)
        pending[id] = nil
        if FM.openHouse ~= house then return end -- the answer of a neutral house that closed since, or the one before it
        local ok, err = pcall(fn, arg)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end)
end

local function NewVisit() visit, pending = visit + 1, {} end
FM.On("AUCTION_HOUSE_SHOW", NewVisit)
FM.On("AUCTION_HOUSE_CLOSED", NewVisit)

FM.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
    if Number(itemID) then FM.SearchAnswerCame({ itemID = itemID }) end
    if type(itemID) == "number" then Debounced("c" .. itemID, CaptureCommodity, itemID) end
end)

FM.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
    if type(itemKey) == "table" and itemKey.itemID then
        if Number(itemKey.itemID) then FM.SearchAnswerCame(itemKey) end
        Debounced("i" .. (FM.KeyFromItemKey(itemKey) or itemKey.itemID) .. ":" .. tostring(itemKey.itemLevel or 0)
            .. ":" .. tostring(itemKey.itemSuffix or 0), CaptureItem, itemKey)
    end
end)

---------------------------------------------------------------- live check of flip picks (FRV-214)
-- While the marketplace shows at the AH (and "Check the plan's flips at the AH" is on, settings.flipCheck; FRV-729), the
-- flip picks of the plan shown (the first CHECK_PICKS of them, plan first) are checked one by one, each again after
-- CHECK_AGAIN: one background request at a time in the search queue
-- (scan/SearchQueue.lua, "flips"; FRV-728, until 1.185 its own sends), which sends it, waits for its answer and goes on
-- without it, so it never holds back a row you look at. No new one is asked while the sniper searches, a deep scan wants
-- the AH or reads it, a pass plans, the AH waits for an answer (FM.AHBusyReason), in combat, or while Blizzard shows a Buy
-- or Sell page, its buy dialog or its Auctions tab (a search of another item would replace that page's list). Results
-- come back through the capture above like any search's

local CHECK_TICK = 1     -- the loop looks this often
local CHECK_AGAIN = 120  -- a flip pick is searched again after this long while the AH stays open
local CHECK_PICKS = 6    -- the first this many flip picks of the plan shown
local CHECK_SAVE_GAP = 600 -- the answer to a search of ours is logged once per 10 minutes per item (review round 5:
                           -- an item keeps 40 search records, the check's searches every 2 minutes pushed out days)
local check = { ticker = nil, key = nil, asked = {}, savedAt = {} } -- key: the flip asked last

-- An item's search was logged (Save above): when, for the gap below
function FM.FlipCheckSaved(key)
    check.savedAt[key] = FM.Now()
end

-- The answer to the check's own search of this item, logged less than 10 minutes ago: its live listings are kept, the
-- log skips it (as the sniper's own searches are logged once per 10 minutes)
function FM.FlipCheckSkipSave(key)
    if not (FM.SearchOnlyFor and FM.SearchOnlyFor(key, "flips")) then return false end
    local at = check.savedAt[key]
    return at ~= nil and FM.Now() - at < CHECK_SAVE_GAP
end

local function Shown(frame)
    if type(frame) ~= "table" or type(frame.IsShown) ~= "function" then return false end
    local ok, shown = pcall(frame.IsShown, frame)
    return ok and not FM.IsSecret(shown) and shown == true
end

-- Blizzard shows a page whose list a search of another item would replace: its Buy or Sell page, its buy dialog, its
-- Auctions tab (its item and commodity lists follow the search results too, review round 1)
local function PageInTheWay()
    local ah = _G.AuctionHouseFrame
    if type(ah) ~= "table" then return false end
    return Shown(ah.CommoditiesBuyFrame) or Shown(ah.ItemBuyFrame) or Shown(ah.CommoditiesSellFrame)
        or Shown(ah.ItemSellFrame) or Shown(ah.BuyDialog) or Shown(ah.AuctionsFrame)
end

-- Why no check is asked for now (nil = it may be)
local function CheckHeld()
    if InCombatLockdown and InCombatLockdown() then return "in combat" end
    if FM.SnipeIsActive and FM.SnipeIsActive() then return "the sniper searches" end
    if FM.SearchDeepScanBusy() then return "a deep scan" end
    if FM.TradeBusy and FM.TradeBusy() then return "a pass plans" end
    if FM.AHBusyReason and FM.AHBusyReason() then return "the AH is busy" end
    if PageInTheWay() then return "a Blizzard page" end
    return nil
end

-- The next flip pick to check: one without live listings newer than its snapshot, or one checked CHECK_AGAIN ago
local function NextFlip(nowT)
    local trade = FM.trade
    local seen = 0
    for _, pick in ipairs(trade and trade.picks or {}) do
        if pick.kind == "flip" then
            seen = seen + 1
            if seen > CHECK_PICKS then return nil end
            local live = FM.FlipLive and FM.FlipLive(pick.key, pick.seenAt or 0)
            local asked = check.asked[pick.key]
            if not (asked and nowT - asked < CHECK_AGAIN) and not (live and nowT - live.t < CHECK_AGAIN) then return pick.key end
        end
    end
    return nil
end

-- One step of the loop: the next flip pick asked for when nothing holds it back. Returns its key
function FM.FlipCheckTick()
    if not FM.ahOpen then return nil end
    -- the marketplace off (FRV-253), its window closed or the check switched off (FRV-729): its plan's flips are not
    -- checked; nor while the sniper searches, nor at a neutral Auction House, which lists others (FRV-896)
    if FM.openHouse or (FM.MarketEnabled and not FM.MarketEnabled()) or not FM.GetSettings().flipCheck or not (FM.TableShown and FM.TableShown())
        or (FM.SnipeIsActive and FM.SnipeIsActive()) then
        FM.SearchRequestDrop("flips")
        return nil
    end
    if check.key and FM.SearchRequestState(check.key, "flips") then return nil end -- one at a time
    if CheckHeld() then return nil end
    local nowT = FM.Now()
    local key = NextFlip(nowT)
    if not key then return nil end
    local kind, told = FM.SearchKind(key)
    if not FM.SearchRequest(key, kind, "flips", false, told) then return nil end
    check.key, check.asked[key] = key, nowT
    return key
end

-- Your buyouts of items sold per auction this session (review round 2): trade/Cost.lua logs commodity purchases
-- only, so an item auction you buy is noted here. PlaceBid (HasRestrictions: only hooked, never called here) names an
-- auction an item search showed (FM.live[key].aids); AUCTION_HOUSE_PURCHASE_COMPLETED with that auction ID makes it a
-- purchase of one unit: Blizzard's buy list buys a row with PlaceBid(auctionID, buyoutAmount), one auction at the price
-- of one, also when the row groups several (FRV-276). A flip pick counts them as its own (FM.ItemBoughtSince,
-- trade/picks/). An amount under the auction's buyout, or on one without a buyout, is a bid (FRV-735): no purchase, its
-- unit is bought when you win it and books its cost when its mail is read (FM.PoolMail, trade/Pool.lua)
local bids, itemBuys, bidsHooked = {}, {}, false

local function IsBid(e, auctionID, amount)
    if type(amount) ~= "number" or FM.IsSecret(amount) then return false end
    for _, a in ipairs(type(e.list) == "table" and e.list or {}) do
        if a.auctionID == auctionID then return amount < a.unit end
    end
    return false
end

local function HookBids()
    if bidsHooked or not (C_AuctionHouse and C_AuctionHouse.PlaceBid and hooksecurefunc) then return end
    bidsHooked = true
    hooksecurefunc(C_AuctionHouse, "PlaceBid", function(auctionID, amount)
        if type(auctionID) ~= "number" or FM.IsSecret(auctionID) then return end
        bids[auctionID] = nil
        -- a full answer's auctions, else those of a longer one's first batch (FRV-625)
        for _, answers in ipairs({ FM.live, FM.livePartial, FM.liveVariant }) do
            for key, e in pairs(answers) do
                if type(e) == "table" and e.aids and e.aids[auctionID] then
                    if IsBid(e, auctionID, amount) then return end
                    local known = type(amount) == "number" and not FM.IsSecret(amount)
                    bids[auctionID] = { key = key, qty = 1, unit = known and amount or nil }
                    return
                end
            end
        end
    end)
end

-- The auction of a buyout is yours: its own answer came, or your gold paid for it (trade/Purchase.lua, FRV-1034). Once each
function FM.BookBuyout(auctionID)
    local b = type(auctionID) == "number" and not FM.IsSecret(auctionID) and bids[auctionID]
    if not b then return end
    bids[auctionID] = nil
    local list = itemBuys[b.key] or {}
    itemBuys[b.key] = list
    list[#list + 1] = { t = FM.Now(), qty = b.qty, unit = b.unit }
    FM.ListingsTouched(b.key, "purchase")
    if FM.DataMoved then FM.DataMoved("buy") end -- as a commodity's purchase (FM.LogPurchase, FRV-673)
    if FM.PickBought then FM.PickBought(b.key, nil, b.qty) end -- the pick it was bought for (FRV-626, trade/PickState.lua)
    -- a buyout for a Dip pick (FRV-248, trade/picks/ R.dipWaits): marked in its entry, since this count lasts only
    -- the session (review round 1 of PR 109)
    local dips = FM.R().dipWaits
    if FM.MendDipWaits then FM.MendDipWaits(dips) end -- entries of 1.76.0 to 1.76.3 (trade/picks/Count.lua)
    local e = type(dips) == "table" and dips[b.key .. "@" .. FM.PlayerName()]
    if type(e) == "table" and type(e.t) == "number" and FM.Now() >= e.t then e.b = true end
end
FM.On("AUCTION_HOUSE_PURCHASE_COMPLETED", FM.BookBuyout)

-- Units of an item you bought out per auction this session since a time
function FM.ItemBoughtSince(key, since)
    local n = 0
    for _, b in ipairs(itemBuys[key] or {}) do
        if b.t >= (since or 0) then n = n + b.qty end
    end
    return n
end

-- The same, each buyout: { { key, t, n }, ... }, the oldest first (a pick that is accepted keeps its own, FRV-626)
function FM.ItemBuyouts(key, since)
    local out = {}
    for _, b in ipairs(itemBuys[key] or {}) do
        if b.t >= since then out[#out + 1] = { key = key, t = b.t, n = b.qty } end
    end
    return out
end

-- The same from `since` on and before `upTo` as price levels, { price, units } each (FM.BoughtLevels)
function FM.ItemBoughtLevels(key, since, upTo)
    local out = {}
    for _, b in ipairs(itemBuys[key] or {}) do
        if b.unit and b.t >= since and b.t < upTo then out[#out + 1] = { b.unit, b.qty } end
    end
    return out
end

-- What those buyouts cost from `since` on (FM.SpentSince)
function FM.ItemSpentSince(since)
    local spent = 0
    for _, list in pairs(itemBuys) do
        for _, b in ipairs(list) do
            if b.unit and b.t >= since then spent = spent + b.unit * b.qty end
        end
    end
    return spent
end

local function StopCheck()
    if check.ticker then
        check.ticker:Cancel()
        check.ticker = nil
    end
    check.key = nil
end

FM.On("AUCTION_HOUSE_SHOW", function()
    HookBids()
    HookSearches() -- FRV-391: sell searches, browse queries
    StopCheck()
    check.asked = {} -- a new visit searches every flip pick again
    if C_Timer and C_Timer.NewTicker then
        check.ticker = C_Timer.NewTicker(CHECK_TICK, function()
            local ok, err = pcall(FM.FlipCheckTick)
            if not ok and geterrorhandler then geterrorhandler()(err) end
        end)
    end
end)

FM.On("AUCTION_HOUSE_CLOSED", StopCheck)

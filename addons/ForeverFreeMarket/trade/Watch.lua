local _, FM = ...

-- Price watches (FRV-145; the analysis FRV-123): one per item of this realm and faction (R.watchlist[key], shared by its
-- characters; the variants of one item ID are one watch, as the table's rows), with up to six conditions, each on or
-- off:
--   d  "Drops to X": at least n units of others are listed at or under X (the nth cheapest unit of others is X or less)
--   u  "Rises to X": fewer than n units of others are listed under X, also when nobody else lists the item
--   c  "Changes by P %" (cd = "both", "up" or "down"; cm = "and at least M copper", then both must hold) against ref,
--      the price at the last notification (the first time: the price when the watch was set)
-- and three that follow the market by themselves, no price typed in (FRV-150):
--   b  "N % under its usual price" (a dip): the Flip tab's dip test at that depth (FM.FlipDip on FM.FlipSignals and its
--      usual price FM.FlipUsual, trade/calc/FlipRule.lua: one rule for both; the robust price of the ladder, a fresh dip, no
--      flood, an item's steady price), and the price that counts at most (100 - N) % of the usual price too; 25 % by default,
--      the Flip tab's dip depth FLIP.DIP
--   y  "Cheapest of the last N days": the price is at or under the lowest price of others of those days (today and the
--      N - 1 before it, the data checked left out: per-scan records, daily rollups, your searches; an item with fewer
--      days of data uses the days it has)
--   a  "Listed again": others list the item again (at least n units) after a check found none: once per return
-- n = min. units: the price that counts is the price of the nth cheapest unit of others; your own auctions never count
-- (the raw ladder of others, not the tooltip's Confirmed rule: a far-off price is the news, n guards against a bait
-- unit). Checked after every deep scan and feed import (FM.WatchCheckSnapshot: the latest snapshot's ladder of others,
-- FM.FpView) and after a full search of the item (FM.WatchSearched, scan/Search.lua). Without spam:
--   * a condition notifies when it becomes true; then it is met (m[cond] = when) and silent until a later check finds
--     the price 3 % away from it (Drops to: above X x 1.03 or none listed; Rises to: under X x 0.97). Changes by moves
--     ref to the notified price, so a steady slide notifies once per P %; its met mark lasts the quiet time
--   * at most one notification per watch per quiet time (the setting watchQuietMin, every watch), also after it
--     re-armed: a condition that turns true inside it is not marked and notifies at the first check after it
--   * one notification per check however many watches it trips: a chat line (three items by name, then "+N more",
--     naming its source and its age), the text on the screen, a sound and the taskbar flash (FRV-147, each a setting,
--     ui/WatchAlert.lua); held back in combat and for a few seconds after a loading screen, then one text, one sound
--     and one flash for all that waited; never a popup
--   * the sniper (FRV-149, scan/sniper/Base.lua FM.SnipeHold): while it snipes the item (in its list, not paused, not done)
--     Drops to is silent and the state says "sniped", its banner and ping being the signal; once the snipe bought its
--     max. units, Drops to stays off ("done: the sniper bought 144") until Save in the dialog switches it on again
--     (so); a paused or removed snipe leaves the watch live. Rises to and Changes by are never held
-- A watch: d, u, c, cd, cm, b, y, a, n, p (paused), t (when set), ref, m = { d, u, c, b, y, a = when notified }, at (the
-- last notification), so (Drops to switched on again over a done snipe), ag (Listed again: a check found none listed
-- since the last notification), and the last check: pr (the price that counted; false = fewer than n units of others
-- listed), un (the units of others at or under X of Drops to), us (the usual price of b; false = none yet), dr (the
-- ladder's robust price of b's dip test), dw (why the dip test says no dip although the price is under: a new price, a
-- flood, a swinging price), lo (the low of y; false = no price of those days), ct (the time of the data checked), cs
-- (its source: "scan", "feed", "search"). Plain Lua without the client
-- (tests/foreverfreemarket/watch_test.lua, watchsniper_test.lua); the dialog, the chat links and the Watchlist (Items) are
-- ui/Watch.lua.

local type = type
local pairs = pairs
local ipairs = ipairs
local next = next
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local string_sub = string.sub
local math_abs = math.abs
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_sort = table.sort
local table_concat = table.concat

local MAX = 100 -- watches per realm and faction
local REARM = 0.03 -- a met condition notifies again once the price has left it by this much
local NAMED = 3 -- items named in one chat line
local HOLD_AFTER_LOADING = 5 -- seconds after a loading screen before a held line is printed
local CONDS = { "d", "u", "c", "b", "y", "a" }
local ORANGE, YELLOW = FM.COLOR.ORANGE, FM.COLOR.YELLOW
local LINK = "addon:ForeverFreeMarket:" -- the chat links of the line (LinkTypes.AddOn, ui/Watch.lua handles the clicks)

FM.WATCH_MAX = MAX
-- The defaults and ranges of the conditions that need no price (FRV-150): a dip 25 % under the usual price (the Flip
-- tab's: a dip's robust price is at most FLIP.DIP of usual), the cheapest of 7 days (the daily rollups reach LIMITS.rollupDays)
FM.WATCH_DIP_PCT = FM.FLIP and FM.FLIP.DIP and math_floor((1 - FM.FLIP.DIP) * 100 + 0.5) or 25
FM.WATCH_LOW_DAYS = 7
FM.WATCH_RANGE = { b = { 1, 99 }, y = { 1, FM.LIMITS.rollupDays } } -- y: the daily rollups there are (60 until 1.290)
FM.WATCH_DIRS = { "both", "up", "down" }
FM.WATCH_DIR_TEXT = { both = "up or down", up = "up", down = "down" }
FM.WATCH_LINK = LINK

---------------------------------------------------------------- the list

-- R.watchlist of this realm and faction ({} before the saved data is there)
local function List()
    local r = FM.R and FM.R()
    return r and type(r.watchlist) == "table" and r.watchlist or {}
end

-- The watch of an item, or nil
function FM.WatchOf(key)
    local w = type(key) == "string" and List()[key]
    return type(w) == "table" and w or nil
end

-- Whether an item has a watch (the eye in its name cell on every tab)
function FM.Watched(key)
    return FM.WatchOf(key) ~= nil
end

-- The keys of every watch, sorted (the sniper checks them in turn, FRV-151): made again when a watch is added or
-- removed (keysVersion) or the list is another one (a realm, a wipe)
local keysOf, keysAt, keysVersion, keysList = nil, nil, 0, {}
function FM.WatchKeys()
    local list = List()
    if keysOf ~= list or keysAt ~= keysVersion then
        keysList = {}
        for key, w in pairs(list) do
            if type(w) == "table" then keysList[#keysList + 1] = key end
        end
        table_sort(keysList)
        keysOf, keysAt = list, keysVersion
    end
    return keysList
end

-- The eye after a watched item's name (a Blizzard atlas of the objective tracker's group finder button, which exists on
-- forever: Blizzard_ObjectiveTrackerShared.xml), "" for any other
function FM.WatchMark(key)
    return FM.Watched(key) and " |A:socialqueuing-icon-eye:13:13|a" or ""
end

-- How the sniper holds an item (FRV-149, scan/sniper/Base.lua): "sniped", "done" (and the units it bought), "paused" or nil
-- (not in its list, or the sniper not loaded)
local function SnipeHold(key)
    if not FM.SnipeHold then return nil end
    return FM.SnipeHold(key)
end

-- Whether the sniper silences a watch's Drops to now, as the state says it: "sniped" while it snipes the item, "done"
-- and the units once the snipe bought its max. units (unless Save in the dialog switched Drops to on again: so); nil
-- for a watch without Drops to, a paused snipe and an item the sniper does not hold
local function Silenced(key, w)
    if type(w) ~= "table" or not w.d then return nil end
    local hold, got = SnipeHold(key)
    if hold == "sniped" then return "sniped" end
    if hold == "done" and not w.so then return "done", got end
    return nil
end
FM.WatchSilenced = Silenced

-- Whether a watch is met now: a condition notified and not re-armed since (skip: a condition left out, Drops to while
-- the sniper silences it)
local function MetAt(w, skip)
    if type(w) ~= "table" then return nil end
    local at
    for _, cond in ipairs(CONDS) do
        local t = cond ~= skip and type(w.m) == "table" and tonumber(w.m[cond])
        if t and (not at or t > at) then at = t end
    end
    return at
end
FM.WatchMetAt = MetAt

-- How many watches there are, and how many of them are met (the Watchlist's label in Items' dropdown and its footer)
function FM.WatchCount()
    local n, met = 0, 0
    for key, w in pairs(List()) do
        if type(w) == "table" then
            n = n + 1
            if not w.p and MetAt(w, Silenced(key, w) and "d" or nil) then met = met + 1 end
        end
    end
    return n, met
end

---------------------------------------------------------------- prices

-- The price of the nth cheapest unit of a ladder ({ { unit, qty }, ... } ascending), nil with fewer than n units
function FM.WatchNthPrice(ladder, n)
    local count = 0
    n = math_max(1, tonumber(n) or 1)
    for _, level in ipairs(type(ladder) == "table" and ladder or {}) do
        count = count + (tonumber(level[2]) or 0)
        if count >= n then return level[1] end
    end
    return nil
end

-- The units of a ladder at or under a price
function FM.WatchUnitsUnder(ladder, price)
    local units = 0
    for _, level in ipairs(type(ladder) == "table" and ladder or {}) do
        if level[1] > price then break end
        units = units + (tonumber(level[2]) or 0)
    end
    return units
end

-- "2s 50c", "1g 08s", "90c", "4s": the short money of the labels, with the coin letters in their colors
local function Money(copper)
    copper = math_floor((tonumber(copper) or 0) + 0.5)
    local g, s, c = math_floor(copper / 10000), math_floor((copper % 10000) / 100), copper % 100
    local G, S, C = "|cFFFFD700g|r", "|cFFC7C7CFs|r", "|cFFEDA55Fc|r"
    if g > 0 then return s > 0 and string_format("%d%s %02d%s", g, G, s, S) or string_format("%d%s", g, G) end
    if s > 0 then return c > 0 and string_format("%d%s %02d%s", s, S, c, C) or string_format("%d%s", s, S) end
    return string_format("%d%s", c, C)
end
FM.WatchMoney = Money

---------------------------------------------------------------- labels

-- One condition's words: "drops to 2s 50c", "rises to 1g 08s", "changes by 10%" ("up", "down", "and at least 50c"),
-- "25% under usual", "cheapest of 7 days" ("cheapest today" for 1), "listed again"
local function CondLabel(w, cond)
    if cond == "d" then return "drops to " .. Money(w.d) end
    if cond == "u" then return "rises to " .. Money(w.u) end
    if cond == "b" then return tostring(w.b) .. "% under usual" end
    if cond == "y" then return (tonumber(w.y) or 0) <= 1 and "cheapest today" or ("cheapest of " .. tostring(w.y) .. " days") end
    if cond == "a" then return "listed again" end
    local text = "changes by " .. tostring(w.c) .. "%"
    if w.cd == "up" or w.cd == "down" then text = text .. " " .. w.cd end
    if tonumber(w.cm) and w.cm > 0 then text = text .. " and at least " .. Money(w.cm) end
    return text
end
FM.WatchCondLabel = CondLabel

-- A watch's label: its conditions, all named ("drops to 2s 50c, changes by 10%"), "(20+)" for min. units 20
function FM.WatchLabel(w)
    if type(w) ~= "table" then return "" end
    local parts = {}
    for _, cond in ipairs(CONDS) do
        if w[cond] then parts[#parts + 1] = CondLabel(w, cond) end
    end
    local text = table_concat(parts, ", ")
    local n = tonumber(w.n) or 1
    if n > 1 then text = text .. " (" .. n .. "+)" end
    return text
end

local function Clock(t)
    local date = date or (os and os.date)
    return date and date("%H:%M", t) or tostring(t)
end

-- The price at or under which "N % under its usual price" holds, nil while the item has no usual price (FRV-150)
local function DipPrice(w)
    local usual = tonumber(w.us)
    if not (usual and tonumber(w.b)) then return nil end
    return usual * (1 - w.b / 100)
end
FM.WatchDipPrice = DipPrice

-- How far a condition is from being met, as a share of its own price (0 or less: it holds), and the words for it
local function Distance(w, cond, price)
    if cond == "b" then
        local dip = DipPrice(w)
        if not (price and dip and dip > 0) or w.dw then return nil end
        local over = (math_max(price, tonumber(w.dr) or price) - dip) / dip
        return over, string_format("%d%% above the dip price", math_floor(over * 100 + 0.5))
    elseif cond == "y" then
        local low = tonumber(w.lo)
        if not (price and low and low > 0) then return nil end
        local over = (price - low) / low
        return over, string_format("%d%% above the %s low", math_floor(over * 100 + 0.5),
            (tonumber(w.y) or 0) <= 1 and "day's" or (tostring(w.y) .. "-day"))
    elseif cond == "a" then
        return nil -- listed or not: the state says so below
    elseif cond == "d" then
        if not price then return nil end
        local over = (price - w.d) / w.d
        return over, string_format("%d%% above", math_floor(over * 100 + 0.5))
    elseif cond == "u" then
        if not price then return nil end
        local under = (w.u - price) / w.u
        return under, string_format("%d%% below", math_floor(under * 100 + 0.5))
    end
    local ref = tonumber(w.ref)
    if not (price and ref and ref > 0) then return nil end
    local change = (price - ref) / ref
    local moved = (w.cd == "up" and change) or (w.cd == "down" and -change) or math_abs(change)
    return w.c / 100 - moved, string_format("%s%d%% so far", change < 0 and "-" or "+", math_floor(math_abs(change) * 100 + 0.5))
end

-- A watch's state in words and its kind: "paused", "met 14:05" (met), "sniped" / "done: the sniper bought 144" (its
-- Drops to held by the sniper, FRV-149; key = the item, without it the sniper is not asked), "quiet until 15:05" (a
-- condition holds inside the quiet time), "17% above" / "5% below" / "+4% so far" (the condition nearest to being
-- met), "none listed", "not checked yet" (new)
function FM.WatchState(w, now, key)
    if type(w) ~= "table" then return "", "new" end
    if w.p then return "paused", "paused" end
    local silenced, got
    if key then silenced, got = Silenced(key, w) end
    local met = MetAt(w, silenced and "d" or nil)
    if met then return "met " .. Clock(met), "met" end
    if silenced == "sniped" then return "sniped", "sniped" end
    if silenced == "done" then return "done: the sniper bought " .. FM.FormatCount(got or 0), "done" end
    if w.ct == nil then return "not checked yet", "new" end
    local price = w.pr or nil
    local best, text
    for _, cond in ipairs(CONDS) do
        if w[cond] then
            local d, words = Distance(w, cond, price)
            if d and (not best or d < best) then best, text = d, words end
        end
    end
    local quiet = (tonumber(FM.GetSettings().watchQuietMin) or 60) * 60
    if best and best <= 0 and w.at and now and now - w.at < quiet then return "quiet until " .. Clock(w.at + quiet), "quiet" end
    if not price then return "none listed", "far" end
    if not text then
        -- only conditions that cannot tell yet (FRV-150): no usual price, no price of those days, listed and not gone
        if w.b and w.us == false then return "no usual price yet", "far" end
        if w.b and w.dw then return "no dip: " .. w.dw, "far" end
        if w.y and w.lo == false then return "no prices of those days yet", "far" end
        if w.a then return "listed: met once gone and back", "far" end
    end
    return text or "", "far"
end

---------------------------------------------------------------- the check

local function Holds(w, cond, price)
    if cond == "d" then return price ~= nil and price <= w.d end
    if cond == "u" then return price == nil or price >= w.u end
    if cond == "b" then
        -- the Flip tab's dip test at this depth (its robust price under the dip price, a fresh dip, no flood, a steady
        -- price), and the price that counts under the dip price too (Min. units)
        local dip, robust = DipPrice(w), tonumber(w.dr)
        return price ~= nil and dip ~= nil and robust ~= nil and robust <= dip and price <= dip and not w.dw
    end
    if cond == "y" then
        local low = tonumber(w.lo)
        return price ~= nil and low ~= nil and price <= low
    end
    if cond == "a" then return price ~= nil and w.ag == true end
    local ref = tonumber(w.ref)
    if price == nil or not ref or ref <= 0 then return false end
    local diff = price - ref
    local need = ref * w.c / 100
    local least = tonumber(w.cm) or 0
    local up = diff >= need and diff >= least
    local down = -diff >= need and -diff >= least
    local dir = w.cd or "both"
    return (dir ~= "down" and up) or (dir ~= "up" and down)
end

-- A met Drops to, Rises to, dip or low whose price has left it by 3 % (its price gone, the usual price or the low not
-- known any more: re-armed); Listed again once nobody lists the item
local function Rearmed(w, cond, price)
    if cond == "d" then return price == nil or price > w.d * (1 + REARM) end
    if cond == "u" then return price ~= nil and price < w.u * (1 - REARM) end
    if cond == "b" then
        local dip = DipPrice(w)
        return price == nil or dip == nil or math_max(price, tonumber(w.dr) or price) > dip * (1 + REARM)
    end
    if cond == "y" then
        local low = tonumber(w.lo)
        return price == nil or low == nil or price > low * (1 + REARM)
    end
    return price == nil -- a
end

-- The usual price of the Flip tab at time t (FRV-150: one rule for the Flip tab and the watch), nil without one
function FM.WatchUsual(key, t)
    if not (FM.FlipSignals and FM.FlipUsual) then return nil end
    return FM.FlipUsual(FM.FlipSignals(key, t))
end

-- The lowest price of others of the last `days` local days (today and the days before it, as the Flip tab counts
-- days) seen before the minute of beforeT (records and searches are stamped by the minute: the data being checked is
-- left out): the per-scan records, the daily rollups (at their day's noon) and your AH searches with others' cheapest.
-- Returns it and how many days had one; nil, 0 without any (FRV-150)
function FM.WatchLow(key, days, beforeT, now)
    local r = FM.R and FM.R()
    local item = r and type(r.items) == "table" and r.items[key]
    if type(item) ~= "table" or not FM.UsualDay or not tonumber(beforeT) then return nil, 0 end
    now = now or beforeT
    local from = FM.UsualDay(now) - math_max(1, math_floor(tonumber(days) or 1)) + 1
    local cut = FM.EPOCH + math_floor((beforeT - FM.EPOCH) / 60) * 60
    local low, seen, n = nil, {}, 0
    local function Add(t, p)
        if not (t and p and p > 0 and t < cut) then return end
        local day = FM.UsualDay(t)
        if day < from then return end
        if not low or p < low then low = p end
        if not seen[day] then
            seen[day] = true
            n = n + 1
        end
    end
    local Dec = FM.Dec
    for line in (item.r or ""):gmatch("[^;]+") do
        local f = FM.Split(line, ",")
        local utcDay = Dec(string_sub(f[1] or "", 2))
        local _, lowest = FM.RollupOthers(f)
        if utcDay then Add(FM.EPOCH + utcDay * 86400 + 43200, lowest) end
    end
    for _, f in ipairs(FM.DetailRecords(item)) do
        local p = FM.OthersMin(f, key)
        Add(FM.Unstamp(string_sub(f[1] or "", 2)), p)
    end
    for line in (item.s or ""):gmatch("[^;]+") do
        local f = FM.Split(line, ",")
        local t, p = FM.Unstamp(string_sub(f[1] or "", 2)), Dec(f[11])
        -- an item search from before FRV-276's repair: its cheapest only when a single auction of one made it
        if p and FM.OldItemSearch and FM.OldItemSearch(f[2], t) and FM.SearchLevelQty and FM.SearchLevelQty(f[5], p) ~= 1 then p = nil end
        Add(t, p)
    end
    return low, n
end

-- One check of one watch against a ladder of others (nil: nobody else lists the item) from data of time dataT; returns
-- its notification { key, price, conds } or nil. Data older than what the watch was last checked with changes nothing.
-- part: the ladder holds every listing of others up to its dearest price only (gear checked by its cheapest variants,
-- FRV-778): with too few units in it nothing is known, so nothing changes, and it tells no dip (that test reads the ladder)
function FM.WatchCheck(key, w, ladder, dataT, source, now, quiet, part)
    if type(w) ~= "table" then return nil end
    dataT = tonumber(dataT) or now
    if tonumber(w.ct) and dataT < w.ct then return nil end
    local price = FM.WatchNthPrice(ladder, w.n)
    if part and not price then return nil end
    w.pr = price or false
    w.un = w.d and FM.WatchUnitsUnder(ladder, w.d) or nil
    -- the conditions that follow the market (FRV-150): the usual price and the low at the data's moment; Listed again
    -- remembers that nobody listed the item
    w.us, w.lo, w.dr, w.dw = nil, nil, nil, nil
    if w.b then
        -- the Flip tab's signals and usual price at the data's moment, and its dip test at the watch's depth
        local st = FM.FlipSignals and FM.FlipSignals(key, dataT)
        local usual = FM.FlipUsual and FM.FlipUsual(st)
        w.us = usual or false
        if usual and part then
            if price <= DipPrice(w) then w.dw = "only its cheapest variants were checked" end
        elseif usual and FM.FlipDip then
            local _, why, robust = FM.FlipDip(ladder, st, usual, 1 - w.b / 100)
            w.dr, w.dw = robust, why
        end
    end
    if w.y then w.lo = FM.WatchLow(key, w.y, dataT, dataT) or false end
    if w.a and price == nil then w.ag = true end
    w.ct, w.cs = dataT, source
    if type(w.m) ~= "table" then w.m = {} end
    -- the price of a change counts from the first price known
    if w.c and not tonumber(w.ref) and price then w.ref = price end
    if w.p then return nil end
    -- Drops to switched on again over a done snipe (so) lasts until the item is sniped anew or leaves the sniper's list
    local hold = w.so and SnipeHold(key) or nil
    if w.so and hold ~= "done" and hold ~= "paused" then w.so = nil end
    -- the sniper holds Drops to (FRV-149): it is neither met nor notified, so it notifies again once the snipe is
    -- paused or removed
    local silenced = Silenced(key, w)
    if silenced then w.m.d = nil end
    for _, cond in ipairs({ "d", "u", "b", "y", "a" }) do
        if w.m[cond] and (not w[cond] or Rearmed(w, cond, price)) then w.m[cond] = nil end
    end
    if w.m.c and (not w.c or now - w.m.c >= quiet) then w.m.c = nil end
    local due = {}
    for _, cond in ipairs(CONDS) do
        if w[cond] and not w.m[cond] and not (cond == "d" and silenced) and Holds(w, cond, price) then
            due[#due + 1] = cond
        end
    end
    if #due == 0 then return nil end
    if tonumber(w.at) and now - w.at < quiet then return nil end -- once per quiet time, also after it re-armed
    for _, cond in ipairs(due) do
        w.m[cond] = now
        if cond == "c" then w.ref = price end -- the next change counts from here
        if cond == "a" then w.ag = nil end -- again only after it was gone
    end
    w.at = now
    return { key = key, price = price, conds = due }
end

local function Quiet()
    return math_max(0, tonumber(FM.GetSettings().watchQuietMin) or 60) * 60
end

-- After a deep scan or a feed import (trade/calc/Pass.lua FM.OnDeepScanSaved): every watch against the latest snapshot's
-- ladder of others, one chat line for all it trips. Nothing while the marketplace is off (FRV-253)
function FM.WatchCheckSnapshot(now)
    if FM.MarketEnabled and not FM.MarketEnabled() then return nil end
    local r = FM.R and FM.R()
    local list, last = r and r.watchlist, FM.OwnLast(r) -- (never the Market Data's: hours old, no news for a watch)
    if not (last and last.t and type(list) == "table" and next(list)) then return nil end
    now = now or FM.Now()
    local view = FM.FpView(last)
    local source = last.source == "api" and "feed" or "scan"
    local hits, quiet = {}, Quiet()
    for key, w in pairs(list) do
        local info = view.Get(key)
        local hit = FM.WatchCheck(key, w, info and info.ladder or nil, last.t, source, now, quiet)
        if hit then hits[#hits + 1] = hit end
    end
    FM.WatchNotify(hits, source, last.t, now)
    if FM.WatchChanged then FM.WatchChanged() end
    return hits
end

-- After every full search of one item (scan/Search.lua), the sniper's own searches too (FRV-149): its watch against
-- that search's ladder of others. The sniper searches an item every few seconds, so the marketplace and the dialog are
-- shown again only when the watch's price, its units or its met marks changed. part: WatchCheck's
function FM.WatchSearched(key, ladder, now, part)
    if FM.MarketEnabled and not FM.MarketEnabled() then return nil end
    local w = FM.WatchOf(key)
    if not w then return nil end
    now = now or FM.Now()
    local before = tostring(w.pr) .. ":" .. tostring(w.un) .. ":" .. tostring(MetAt(w))
    local hit = FM.WatchCheck(key, w, ladder, now, "search", now, Quiet(), part)
    FM.WatchNotify(hit and { hit } or {}, "search", now, now)
    local after = tostring(w.pr) .. ":" .. tostring(w.un) .. ":" .. tostring(MetAt(w))
    if FM.WatchChanged and (hit or after ~= before) then FM.WatchChanged() end
    return hit
end

-- A watch saved or changed in the dialog: checked at once against the newest data of its item, a full search of this
-- session (FM.live) when it is newer than the latest snapshot
function FM.WatchCheckNow(key, now)
    if FM.MarketEnabled and not FM.MarketEnabled() then return nil end
    local w = FM.WatchOf(key)
    local r = FM.R and FM.R()
    if not (w and r) then return nil end
    now = now or FM.Now()
    local live = (FM.HomeLive("live") or {})[key]
    local last = FM.OwnLast(r)
    local snapT = last and tonumber(last.t) or nil
    local hit, source, dataT
    if type(live) == "table" and tonumber(live.t) and (not snapT or live.t >= snapT) then
        source, dataT = "search", live.t
        hit = FM.WatchCheck(key, w, live.ladder, dataT, source, now, Quiet())
    elseif snapT then
        local info = FM.FpView(last).Get(key)
        source, dataT = last.source == "api" and "feed" or "scan", snapT
        hit = FM.WatchCheck(key, w, info and info.ladder or nil, dataT, source, now, Quiet())
    end
    FM.WatchNotify(hit and { hit } or {}, source, dataT, now)
    if FM.WatchChanged then FM.WatchChanged() end
    return hit
end

---------------------------------------------------------------- saving

-- A watch saved from the dialog. spec = { d, u, c, cd, cm, b, y, a, n } (copper, percent, percent, days, true, units; a
-- condition off is nil; b and y clamped to FM.WATCH_RANGE). A condition whose value changed starts over (not met,
-- Changes by from the price now, Listed again waiting for the item to be gone); the quiet time starts over too.
-- Returns true, or nil and why: "none" (no condition on), "limit" (MAX watches already)
function FM.WatchSave(key, spec, now)
    local r = FM.R and FM.R()
    if not (r and type(key) == "string" and type(spec) == "table") then return nil, "none" end
    if type(r.watchlist) ~= "table" then r.watchlist = {} end
    local d, u, c = tonumber(spec.d), tonumber(spec.u), tonumber(spec.c)
    if d and d <= 0 then d = nil end
    if u and u <= 0 then u = nil end
    if c and c <= 0 then c = nil end
    -- 0 or less is off, as for the others; else within its range
    local function InRange(value, range)
        value = tonumber(value)
        if not value or value ~= value or value <= 0 then return nil end
        return math_min(range[2], math_max(range[1], math_floor(value)))
    end
    local b, y = InRange(spec.b, FM.WATCH_RANGE.b), InRange(spec.y, FM.WATCH_RANGE.y)
    local a = spec.a and true or nil
    if not (d or u or c or b or y or a) then return nil, "none" end
    local w = r.watchlist[key]
    if type(w) ~= "table" then
        if FM.WatchCount() >= MAX then return nil, "limit" end
        w = { t = now or FM.Now(), m = {} }
        r.watchlist[key] = w
        keysVersion = keysVersion + 1
    end
    if type(w.m) ~= "table" then w.m = {} end
    local cd = (spec.cd == "up" or spec.cd == "down") and spec.cd or "both"
    local cm = tonumber(spec.cm)
    if cm and cm <= 0 then cm = nil end
    local n = math_max(1, math_floor(tonumber(spec.n) or 1))
    local nChanged = n ~= (tonumber(w.n) or 1)
    if w.d ~= d or nChanged then w.m.d = nil end
    if w.u ~= u or nChanged then w.m.u = nil end
    if w.c ~= c or w.cd ~= cd or w.cm ~= cm or nChanged then
        w.m.c = nil
        w.ref = nil -- from the price now (FM.WatchCheckNow), as a new watch
    end
    if w.b ~= b or nChanged then w.m.b = nil end
    if w.y ~= y or nChanged then w.m.y = nil end
    if w.a ~= a or nChanged then
        w.m.a = nil
        w.ag = nil -- waits for a check that finds the item gone
    end
    w.d, w.u, w.c, w.n = d, u, c, n
    w.b, w.y, w.a = b, y, a
    if not b then w.us, w.dr, w.dw = nil, nil, nil end
    if not y then w.lo = nil end
    w.cd = c and cd or nil
    w.cm = c and cm or nil
    w.at = nil
    w.ct = nil -- the next check takes the newest data there is, also when it is older than the last one checked
    -- saved over a snipe that bought its max. units, Drops to is on again (FRV-149: "until you switch it on again in
    -- the dialog"); a paused snipe keeps the switch for when it is resumed
    local hold = d and SnipeHold(key) or nil
    if hold == "done" then
        w.so = true
    elseif hold ~= "paused" then
        w.so = nil
    end
    return true
end

function FM.WatchRemove(key)
    local r = FM.R and FM.R()
    if r and type(r.watchlist) == "table" then r.watchlist[key] = nil end
    keysVersion = keysVersion + 1
end

-- Paused: checked (its price stays current) but never met and silent; resumed, a condition that holds notifies
function FM.WatchSetPaused(key, paused)
    local w = FM.WatchOf(key)
    if not w then return end
    w.p = paused and true or nil
    if w.p and type(w.m) == "table" then w.m = {} end
end

---------------------------------------------------------------- the sniper (FRV-149)

-- Whether the sniper takes an item: not one the AH sells per auction (gear, a recipe); an item the client does not
-- know yet is asked like the table's Snipe does
local function Snipeable(key)
    return FM.SnipeKind ~= nil and FM.SnipeKind(key) ~= "item"
end
FM.WatchSnipeable = Snipeable

-- The buyout "Snipe at" offers from a watch: its Drops to price, only for an item the sniper takes
function FM.WatchSnipePrice(key)
    local w = FM.WatchOf(key)
    local d = w and tonumber(w.d)
    if not (d and d > 0 and Snipeable(key)) then return nil end
    return d
end

-- "Snipe at 2s 50c" (the row menu, the dialog): the item into the sniper at that buyout, or its buyout updated when it
-- is there already, its max. units and what it bought kept (FM.SnipeFromTable without units, FRV-128). A snipe paused
-- in the sniper window snipes again once it is set: you asked to buy at that price. An item without max units is an
-- item without a plan (FRV-506): the Amount dialog asks for its number first (Esc adds nothing and keeps a pause), or
-- the sniper window opens for it, as Settings > Sniper says. price nil: the watch's Drops to. Returns true when it
-- snipes (false while the dialog asks)
function FM.WatchSnipe(key, price)
    price = tonumber(price) or FM.WatchSnipePrice(key)
    if not (price and price > 0 and FM.SnipeFromTable) then return false end
    if FM.SniperEnabled and not FM.SniperEnabled() then
        FM.PrintPartOff("sniper")
        return false
    end
    return FM.SnipeFromTable(key, math_floor(price + 0.5), nil, nil, nil, true) and true or false
end

-- "Watch price instead" on a sniper row: the snipe is paused (its buyout, max. units and what it bought stay), the
-- item gets a Drops to at its buyout; a watch it has already keeps its other conditions and a Drops to of its own (a
-- paused one is resumed: you asked to watch it). Returns true, or nil and why: "price" (no buyout), "limit" (MAX
-- watches already)
function FM.WatchFromSnipe(key, now)
    local price = FM.SnipePrice and FM.SnipePrice(key) -- (with picks of several prices the highest one, FRV-927)
    if not price then return nil, "price" end
    local w = FM.WatchOf(key)
    if not w and FM.WatchCount() >= MAX then return nil, "limit" end
    now = now or FM.Now()
    -- paused first, so the watch is saved over a snipe that no longer holds it
    if FM.SnipeSetPaused then FM.SnipeSetPaused(key, true) end
    if not (w and w.d) then
        local spec = { d = math_floor(price), n = tonumber(FM.GetSettings().watchMinUnits) or 1 }
        if w then
            -- its other conditions stay (FRV-150's too: a key missing from the spec is a condition off)
            spec.u, spec.c, spec.cd, spec.cm, spec.n = w.u, w.c, w.cd, w.cm, w.n
            spec.b, spec.y, spec.a = w.b, w.y, w.a
        end
        local ok, why = FM.WatchSave(key, spec, now)
        if not ok then return nil, why end
    end
    if FM.WatchOf(key).p then FM.WatchSetPaused(key, false) end
    return true
end

---------------------------------------------------------------- the chat line

-- "deep scan", "search", "feed, 40 min ago" (a scan older than 10 minutes names its age too: a watch saved long after
-- the last one)
local function Age(seconds)
    seconds = math_max(0, seconds or 0)
    if seconds < 60 then return "a moment ago" end
    if seconds < 3600 then return string_format("%d min ago", math_floor(seconds / 60)) end
    if seconds < 2 * 86400 then return string_format("%d h ago", math_floor(seconds / 3600)) end
    return string_format("%d days ago", math_floor(seconds / 86400))
end
FM.WatchAge = Age

function FM.WatchSourceText(source, dataT, now)
    local age = (now and dataT) and now - dataT or 0
    if source == "feed" then return "feed, " .. Age(age) end
    if source == "search" then return "search" end
    return age >= 600 and ("deep scan, " .. Age(age)) or "deep scan"
end

-- An item's link from the client, else its name in orange
local function ItemText(key, name)
    local id = tonumber(key)
    local getInfo = id and ((C_Item and C_Item.GetItemInfo) or GetItemInfo)
    if getInfo then
        local ok, _, link = pcall(getInfo, id)
        if ok and type(link) == "string" and not FM.IsSecret(link) then return link .. YELLOW end
    end
    return ORANGE .. (name or FM.GetName(key)) .. YELLOW
end

-- A check's met watches as they are named, by name: { key, name, price (nil: none listed), conds = their words }
local function Items(hits)
    local list = {}
    for _, hit in ipairs(hits) do
        local w = FM.WatchOf(hit.key) or {}
        local conds = {}
        for _, cond in ipairs(hit.conds or {}) do conds[#conds + 1] = CondLabel(w, cond) end
        list[#list + 1] = { key = hit.key, name = FM.GetName(hit.key), price = hit.price, conds = conds }
    end
    table_sort(list, function(a, b) return a.name < b.name end)
    return list
end

-- The chat line of named items: "Watchlist" opens Items with its Watchlist, an item's price its history (addon: links)
local function LineOf(items, sourceText)
    local parts = {}
    for i = 1, math_min(#items, NAMED) do
        local item = items[i]
        local price = item.price and Money(item.price) or "none listed"
        parts[i] = string_format("%s %s|H%shistory:%s|h%s|h%s (%s)", ItemText(item.key, item.name), ORANGE, LINK,
            item.key, price, YELLOW, table_concat(item.conds, ", "))
    end
    if #items > NAMED then parts[#parts + 1] = "+" .. (#items - NAMED) .. " more" end
    return string_format("%s[%s] |H%swatchlist|hWatchlist|h%s: %s (%s)|r", ORANGE, FM.ADDON_PREFIX, LINK, YELLOW,
        table_concat(parts, ", "), sourceText)
end

-- The one line of a check: "[FFM] Watchlist: Heavy Leather 2s 10c (drops to 2s 50c), Wool Cloth 85c (drops to 90c),
-- +3 more (deep scan)"; items by name
function FM.WatchLine(hits, source, dataT, now)
    if type(hits) ~= "table" or #hits == 0 then return nil end
    return LineOf(Items(hits), FM.WatchSourceText(source, dataT, now))
end

-- The text on the screen (FRV-147): the chat line's summary without links, its first item and how many more,
-- "Watchlist: Heavy Leather 2s 10c (drops to 2s 50c), +3 more (deep scan)". entries = the checks that wait, oldest
-- first ({ items, source }): an item met by two of them counts once, at its newest price; the newest source is named
function FM.WatchSummary(entries)
    local byKey, items, source = {}, {}, nil
    for _, entry in ipairs(type(entries) == "table" and entries or {}) do
        for _, item in ipairs(entry.items or {}) do byKey[item.key] = item end
        source = entry.source or source
    end
    for _, item in pairs(byKey) do items[#items + 1] = item end
    if #items == 0 then return nil end
    table_sort(items, function(a, b) return a.name < b.name end)
    local first = items[1]
    local text = string_format("Watchlist: %s %s (%s)", first.name, first.price and Money(first.price) or "none listed",
        table_concat(first.conds, ", "))
    if #items > 1 then text = text .. ", +" .. (#items - 1) .. " more" end
    return text .. (source and (" (" .. source .. ")") or "")
end

-- A sample notification with the settings as they are (the settings page's Test, FRV-147): Heavy Leather met at
-- 2s 10c by "drops to 2s 50c", now and never held back
function FM.WatchTest()
    local items = { { key = "4234", name = "Heavy Leather", price = 210, conds = { "drops to " .. Money(250) } } }
    local entries = { { line = LineOf(items, "test"), items = items, source = "test" } }
    if FM.GetSettings().watchChat ~= false then print(entries[1].line) end
    if FM.WatchAlert then FM.WatchAlert(FM.WatchSummary(entries)) end
    return entries[1].line
end

-- Whether a met watch says so anywhere: the chat line, the text on the screen, the sound or the taskbar flash
local function AnyChannel()
    local s = FM.GetSettings()
    return s.watchChat ~= false or s.watchText ~= false or s.watchSound ~= false or s.watchFlash == true
end

-- The checks waiting for the end of a fight or a loading screen: never in the way. One entry per check: { line = its
-- chat line, items = its met watches as named, source = where its prices come from, in words }
local pending = {}
local held = { loading = true } -- the login's loading screen, until a few seconds after it

local function Held()
    if held.loading then return true end
    if held.untilT and GetTime and GetTime() < held.untilT then return true end
    return InCombatLockdown ~= nil and InCombatLockdown() and true or false
end

-- What waited, once nothing holds it back: each check's chat line (unless "Chat line when a watch is met" is off),
-- then one text on the screen, one sound and one flash for all of them (FRV-147, ui/WatchAlert.lua, each as its
-- setting says when it shows)
function FM.WatchFlush()
    if #pending == 0 or Held() then return end
    local entries = pending
    pending = {}
    if FM.GetSettings().watchChat ~= false then
        for _, entry in ipairs(entries) do print(entry.line) end
    end
    if FM.WatchAlert then FM.WatchAlert(FM.WatchSummary(entries)) end
end

-- One check's notification, unless every way of telling is off
function FM.WatchNotify(hits, source, dataT, now)
    if type(hits) ~= "table" or #hits == 0 or not AnyChannel() then return end
    local items = Items(hits)
    if #items == 0 then return end
    local sourceText = FM.WatchSourceText(source, dataT, now)
    pending[#pending + 1] = { line = LineOf(items, sourceText), items = items, source = sourceText }
    FM.WatchFlush()
end

-- The holds: a loading screen and a few seconds after it, a fight
local function LoadingDone()
    held.loading = false
    held.untilT = (GetTime and GetTime() or 0) + HOLD_AFTER_LOADING
    if C_Timer and C_Timer.After then C_Timer.After(HOLD_AFTER_LOADING + 0.1, FM.WatchFlush) end
end
FM.WatchLoadingDone = LoadingDone -- for the tests

FM.On("LOADING_SCREEN_ENABLED", function()
    held.loading, held.sawScreen = true, true
end)
FM.On("LOADING_SCREEN_DISABLED", LoadingDone)
-- a client that sent no loading screen event: the hold ends a while after entering the world
FM.On("PLAYER_ENTERING_WORLD", function()
    if C_Timer and C_Timer.After then
        C_Timer.After(15, function()
            if held.loading and not held.sawScreen then LoadingDone() end
        end)
    end
end)
FM.On("PLAYER_REGEN_ENABLED", function() FM.WatchFlush() end)

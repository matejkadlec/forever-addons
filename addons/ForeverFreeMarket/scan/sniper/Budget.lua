local _, FM = ...

-- The sniper's gold: this character's budget of the day, what it still allows, and the gold and units a confirmed purchase
-- counts (given back when the server refuses it)
local SN = FM.SniperScan

local type = type
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_min = math.min
local math_max = math.max

local ORPHAN_KEEP, S, Refresh, IsNumber, Data = SN.ORPHAN_KEEP, SN.S, SN.Refresh, SN.IsNumber, SN.Data
local ClampPct = SN.ClampPct
local TracedNow, GiveBack = SN.TracedNow, SN.GiveBack

---------------------------------------------------------------- gold

local function Money()
    local money = GetMoney and GetMoney()
    if not IsNumber(money) or money < 0 then return nil end
    return money
end

-- Seconds until the daily reset (Blizzard's when known, else local midnight)
local function SecondsToReset()
    local api = C_DateAndTime and C_DateAndTime.GetSecondsUntilDailyReset
    local ok, seconds = false, nil
    if api then ok, seconds = pcall(api) end
    if ok and IsNumber(seconds) and seconds > 0 and seconds <= 2 * 86400 then
        return seconds
    end
    local t = date("*t")
    return math_max(60, (24 - t.hour) * 3600 - t.min * 60 - t.sec)
end

-- This character's budget; create = true starts a new one (baseline = gold now) when none is running
local function Budget(create)
    local s = Data()
    if not s then return nil end
    local name = FM.PlayerName()
    local b = s.budget[name]
    local now = FM.Now()
    if type(b) == "table" and (type(b.reset) ~= "number" or now >= b.reset) then
        b = nil -- the daily reset passed
        s.budget[name] = nil
    end
    if type(b) ~= "table" then
        if not create then return nil end
        local money = Money()
        if not money then return nil end
        b = { base = money, since = now, reset = now + SecondsToReset(), total = 0, day = 0, spent = {}, units = {} }
        s.budget[name] = b
    end
    if type(b.spent) ~= "table" then b.spent = {} end
    if type(b.units) ~= "table" then b.units = {} end
    b.base = tonumber(b.base) or 0
    b.total = tonumber(b.total) or 0
    -- saved before 1.34 (FRV-94): one count only, since the budget started, which was the day's as far as it knew
    b.day = tonumber(b.day) or b.total
    return b
end

-- The budget's cap: the manual amount (FRV-94), or the % of base (pct nil with the manual amount)
local function Cap(b)
    local settings = FM.GetSettings()
    if settings.snipeManual then
        local amount = tonumber(settings.snipeManualAmount)
        return (amount and amount == amount and amount > 0) and math_floor(amount) or 0, nil
    end
    local pct = ClampPct(settings.snipeUniversalPct)
    return math_floor(b.base * pct / 100), pct
end

-- Gold all items may still spend by the bookkeeping: remaining, cap, pct (one budget for all, FRV-42)
local function Allowance(b)
    local cap, pct = Cap(b)
    return math_max(0, cap - b.total), cap, pct
end

-- Gold a purchase may cost right now: the bookkeeping, your gold, and the floor (base minus the cap) that
-- sniping never takes your gold under
local function Room(b)
    local money = Money()
    if not money then return 0 end
    local remaining, cap = Allowance(b)
    return math_max(0, math_min(remaining, money, money - (b.base - cap)))
end

-- Budget numbers for the window (nil before the budget first started today). total = spent since the last refresh,
-- day = spent by the sniper today, remaining = cap - total, room = what a purchase may cost right now; pct is nil
-- with the manual amount (manual = true)
function FM.SnipeBudgetInfo()
    local b = Budget(false)
    if not b then return nil end
    local remaining, cap, pct = Allowance(b)
    return { base = b.base, since = b.since, total = b.total, day = b.day, remaining = remaining, cap = cap, pct = pct,
        manual = pct == nil, floor = b.base - cap, room = Room(b), spent = b.spent, units = b.units }
end

-- What the sniper may still spend today (FRV-382, the row menu's "Snipe materials..."): the budget's remaining, or before
-- it started today the cap it starts with (your gold now; the manual amount). nil when your gold is not known
function FM.SnipeBudgetLeft()
    local b = Budget(false)
    if b then return (Allowance(b)) end
    local money = Money()
    if not money then return nil end
    return (Cap({ base = money }))
end

-- Start the budget again from your gold now (with the manual amount: that amount from now on); what the sniper
-- spent and bought today stays (FRV-94: only the daily reset zeroes it). Not while a purchase waits for the server's
-- answer, whose gold belongs to the budget it was confirmed in. quiet: no chat line when it can't (the window's
-- automatic refresh). Returns true when the budget was refreshed
function FM.SnipeRefreshBudget(quiet)
    if (S.buy and S.buy.stage == "confirm") or S.orphans[1] then
        if not quiet then FM.PrintError("Failed to refresh the budget: a purchase is still waiting for the server's answer.") end
        return false
    end
    local s = Data()
    local money = Money()
    if not (s and money) then return false end
    local old = Budget(false)
    local now = FM.Now()
    s.budget[FM.PlayerName()] = { base = money, since = now, reset = old and old.reset or now + SecondsToReset(),
        total = 0, day = old and old.day or 0, spent = old and old.spent or {}, units = old and old.units or {} }
    wipe(S.hits) -- sized for the budget before: the next search of each item sizes them again
    Refresh()
    return true
end

-- A confirmed purchase counts against the budget and into the day's gold and units
local function Reserve(b, key, amount, qty)
    b.total = (tonumber(b.total) or 0) + amount
    b.day = (tonumber(b.day) or 0) + amount
    b.spent[key] = (tonumber(b.spent[key]) or 0) + amount
    b.units[key] = (tonumber(b.units[key]) or 0) + (qty or 0)
end

-- The server says a confirmed purchase failed: its gold and units are given back
local function Release(b, key, amount, qty)
    if type(b) ~= "table" or type(amount) ~= "number" or amount <= 0 then return end
    b.total = math_max(0, (tonumber(b.total) or 0) - amount)
    b.day = math_max(0, (tonumber(b.day) or 0) - amount)
    local left = (tonumber(b.spent[key]) or 0) - amount
    b.spent[key] = left > 0 and left or nil
    if type(b.units) == "table" then
        local units = (tonumber(b.units[key]) or 0) - (qty or 0)
        b.units[key] = units > 0 and units or nil
    end
end

-- A confirmed purchase counts its units as bought (and their gold as paid), with or without a number (FRV-128: the
-- window's "Bought now")
local function CountUnits(buy)
    local saved = FM.SnipeSaved(buy.key)
    if not saved then return end
    -- the trace it may be taken off (FRV-143), and how many of its units: the picks' still to buy come first. Bought above
    -- the lowest price of the picks it is for the ones that pay that much (saved.dear, FRV-927)
    local list, left = TracedNow(saved)
    buy.traceId = type(saved.picks) == "table" and saved.traceId or nil
    buy.dear = nil
    for _, t in ipairs(list) do buy.dear = buy.dear or t.p < buy.price and buy.price or nil end
    if buy.dear then
        if type(saved.dear) ~= "table" then saved.dear = {} end
        saved.dear[buy.dear] = (tonumber(saved.dear[buy.dear]) or 0) + buy.qty
    end
    saved.got = (tonumber(saved.got) or 0) + buy.qty
    local rest, after = TracedNow(saved)
    buy.traceQty, buy.took = left - after, {} -- (the units of each pick among them, for a refusal: the list's order is fixed)
    buy.vendor = 0 -- and those for a pick's vendor share (FRV-1319)
    for i, t in ipairs(rest) do
        buy.took[t.id] = list[i].left - t.left
        if (FM.ShopTraceOf and FM.ShopTraceOf(t.pick) or "") ~= "" then buy.vendor = buy.vendor + buy.took[t.id] end
    end
    saved.paid = (tonumber(saved.paid) or 0) + (buy.reserved or 0)
    buy.counted = S.countSet[buy.key] or 0 -- the count it went into
end

-- The server says it failed: its units are not bought (unless the item's count started again since)
local function UncountUnits(buy)
    if buy.counted == nil then return end
    local counted = buy.counted
    buy.counted = nil
    if counted ~= (S.countSet[buy.key] or 0) then return end
    local saved = FM.SnipeSaved(buy.key)
    if not saved then return end
    saved.got = math_max(0, (tonumber(saved.got) or 0) - buy.qty)
    saved.paid = math_max(0, (tonumber(saved.paid) or 0) - (buy.reserved or 0))
    -- a trace written since counted these units as bought: they come off its tracedGot, and the ones it took off its
    -- picks (the trace they were counted in) go back to them (review rounds 4 and 5)
    local tracedGot = tonumber(saved.tracedGot)
    if type(saved.picks) == "table" and tracedGot and tracedGot > saved.got then
        local shift = math_min(buy.qty, tracedGot - saved.got)
        local same = buy.traceId and saved.traceId == buy.traceId
        GiveBack(saved, same and math_min(buy.traceQty or 0, shift) or 0, shift, buy.price, buy.took)
    elseif buy.dear and type(saved.dear) == "table" and saved.traceId == buy.traceId then
        local n = (tonumber(saved.dear[buy.dear]) or 0) - buy.qty
        saved.dear[buy.dear] = n > 0 and n or nil
        if next(saved.dear) == nil then saved.dear = nil end
    end
end

-- The units of an item in purchases the sniper confirmed and the server has not answered yet (FRV-608): bought as far as
-- the sniper knows (CountUnits), not in the purchase log until the answer. One without an answer counts as long as its
-- late answer may still come
-- vendor: only those of them for a pick's vendor share (FRV-1319)
function FM.SnipeInFlight(key, vendor)
    local field, n = vendor and "vendor" or "qty", 0
    if S.buy and S.buy.stage == "confirm" and S.buy.key == key then n = S.buy[field] or 0 end
    local now = GetTime()
    for _, buy in ipairs(S.orphans) do
        if buy.key == key and now - buy.orphanedAt <= ORPHAN_KEEP then n = n + (buy[field] or 0) end
    end
    return n
end

-- Those for a pick's vendor share alone
function FM.SnipeVendorFlight(key) return FM.SnipeInFlight(key, true) end

-- Handed on to the files after this one
SN.Budget, SN.Allowance, SN.Room, SN.Reserve, SN.Release = Budget, Allowance, Room, Reserve, Release
SN.CountUnits, SN.UncountUnits = CountUnits, UncountUnits

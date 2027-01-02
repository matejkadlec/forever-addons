local _, FM = ...

-- What you hold from the AH, over time, for the Profit tab (trade/Performance.lua adds the AH's money).
-- Buying on the AH, crafting and posting turn gold into items and a deposit (it comes back with a sale), so the
-- items you bought there or crafted from them and still hold count at what they cost you (FRV-106, trade/Basis.lua;
-- the usual AH price until 1.37) and running auctions with their deposit; only selling under cost, the AH cut, lost
-- deposits and bought units that leave without a sale make the Realized result fall. Loot, quests, trainers and the like
-- don't count: an item you didn't buy on the AH counts when it sells there (vendors: trade/Performance.lua, FRV-469).
--
-- R.worth[char]   = { "t,gold,held,hseen,all,saw[,mark]", ... }  t = FM.Stamp minutes, about one line per hour (its
--   last reading; the first reading that saw something new stays as its own line);
--   held = of each item with lots (bought on the AH or crafted from what you bought, not sold since: FM.BasisBook)
--   the units you still hold (bags, bank, mailbox, purchases still in the mail, your auctions) at what they cost,
--   plus the deposits of your running auctions and the money of sold ones still on its way by mail;
--   seen = "h" + "b" (the bank seen) + "m" (the mailbox seen) + the rule the reading was made by (FM.HELD_RULE, "c4":
--   counted at cost, 1.38; only readings of the current rule count for what you held): held counts in a change only
--   between readings that saw the same, so the first look at the bank is no gain (readings without "h" are from
--   1.15.0-1.15.1);
--   all, saw (1.24, FRV-37; older lines have neither) = the same of all your characters of this realm and faction
--   together, as known at that moment: the lots of all of them, still held by any of them (this character live; the
--   others from their saved bags, bank and mailbox, mail on its way between them, the account bank), plus the
--   auctions of all of them; saw = a short hash of which readings that counted (per character "h" bags, "b" bank,
--   "m" mailbox, and the account bank): all counts in a change only between readings that saw the same, so the first
--   look at another character's bank is no gain;
--   mark (1.38) = "x" left out of the Profit tab (it rose by more than your purchases explain, FM.HeldJump) or "r" a
--   new baseline (the step onto it counts nothing)
-- R.heldBase[char], R.heldBase["*"] = "t|key=units;..."  the units of the first reading at cost, of the character and
--   of all of them: what it did not find of your lots was gone by then (trade/Basis.lua)
-- R.heldRule = the rule R.heldBase and R.heldLog were made by: under another rule both start again
-- R.heldLog[char] = { "t|mark|scope|total|deposits|sold|key:units:value:places:made;...[|list]", ... }  the parts of
--   the last readings, for /ffm held (list, 1.132: the list of your auctions read for it, ListField below)
-- R.bank[char]    = "t|id:all:free,..."     your bank as last seen
-- R.mailbox[char] = "t|money|id:count,..."  your mailbox as last seen
-- R.mailboxFull[char] = the second of that reading when it showed every mail (1.108, FRV-397: the inbox showed all
--   the server holds, read after a MAIL_INBOX_UPDATE while the mailbox was open); nil when it did not. The item cost
--   pool reads it (trade/Pool.lua): only a complete reading tells that a purchase's units have left the mail
-- R.mailboxLate[char] = "t|t:id:n,..." (1.188, FRV-739, optional, base 36): the second of that reading, and the AH
--   purchases of before it whose mail it does not hold yet (second, item ID, units; StillComing below): still on their way
-- R.sent[char]    = { "t|id:count,...", ... }  mail from your other characters on its way to char (scan/Characters.lua)
-- R.gear          = { "t|wearer|id|units|value|ref|item", ... }  AH purchases equipped as own gear (FRV-93, below)

local Dec = FM.Dec
local type = type
local ipairs = ipairs
local pairs = pairs
local tonumber = tonumber
local math_floor = math.floor
local string_sub = string.sub
local table_sort = table.sort

-- The rule a reading is made by: "c" (counted at cost, FRV-106) and its number. Only readings of the current rule count
-- for what you held, and R.heldBase / R.heldLog start again under a new one. Bump the number whenever what a reading
-- counts changes after a build ran on real saved variables: 1.38.0, a build of this pull request that was synced into
-- the maintainer's game, wrote "c" (an auction gone from a list still counted as sold there); 1.38.1 to 1.38.3 wrote
-- "c2" (until 1.38.2 an auction gone although it could not have run out lost its units at the next look into the
-- mailbox); "c3" 1.38.4 to 1.57.7; "c4" since 1.58.0 (FRV-216): until then a running auction's deposit counted only
-- while the client had its item loaded (so a reading after a /reload held less, and the next one "rose" back and was
-- left out), and an item that does not stack counted 1s per auction where the AH takes its share of the vendor
-- price (trade/Cost.lua). 1.76.0 (FRV-242) keeps "c4": the 1s commodity floor left calc and the estimates for posts
-- since 2026-11-18, but a reading counts only posts of the last POSTS_BACK days, whose lines carry paid or calc since
-- 1.70 and are not rewritten; only a post without both (no calculator answer) can count up to 99c less, once.
-- 1.132.0 (FRV-470, FRV-471) keeps "c4" too: its readings also count the running auctions a reading missed and every
-- auction's share of its post's deposit, so they hold more than the ones before; a new rule would drop every reading
-- before it from the Profit tab, while the step onto the first of them is a rise the guard judges like any other.
-- 1.216.0 (FRV-827) keeps "c4" as well: a 2h post without paid and calc counts its deposit as the AH rounds it, less than
-- 1c an auction from the quarter of the 8h one it was. 1.225.0 (FRV-929) keeps "c4" once more: its readings also hold the
-- won auctions of gear with a random suffix at what they cost, a rise by a purchase, as the guard expects one
local RULE = "c4"
FM.HELD_RULE = RULE

local FAIR_HOURS = 72 -- the usual price looks at the snapshots of this many hours before a moment
local FAIR_MIN = 3 -- snapshots needed to judge a purchase
local WORTH_MAX = 10000 -- hourly readings kept per character

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v) and v == v
end

---------------------------------------------------------------- fair price

local mins, minsVersion = {}, nil -- key -> { { minutes, price, weight }, ... } per data version

-- Every lowest price of others for an item (your own auctions left out): detail records one by one, older
-- days as their rollup's average (weighted by its number of snapshots, at midday)
local function Mins(key)
    if minsVersion ~= FM.dataVersion then
        mins, minsVersion = {}, FM.dataVersion
    end
    local list = mins[key]
    if list then return list end
    list = {}
    local item = FM.R().items[key]
    if item then
        for _, f in ipairs(FM.DetailRecords(item)) do
            -- deep records: othersMin (21); without it and with none of yours (20), the minimum (2)
            local others, yours = Dec(f[21]), Dec(f[20])
            local p = others or (not yours and Dec(f[2])) or nil
            local m = Dec(string_sub(f[1] or "", 2))
            -- weighs as the scans the record holds (a merged record, FRV-436)
            if m and p and p > 0 then list[#list + 1] = { m, p, FM.RecordScans(f) } end
        end
        for roll in (item.r or ""):gmatch("[^;]+") do
            local f = FM.Split(roll, ",")
            local day, nMin, sumMin = Dec(string_sub(f[1] or "", 2)), Dec(f[3]), Dec(f[5])
            if day and nMin and nMin > 0 and sumMin then list[#list + 1] = { day * 1440 + 720, sumMin / nMin, nMin } end
        end
    end
    mins[key] = list
    return list
end

-- The usual AH price of an item at time t (default now): the median of the lowest prices of all snapshots in
-- the 72 hours before t, so one odd snapshot doesn't move it. strict: nil with fewer than 3 snapshots (too
-- little to judge a purchase); otherwise 1-2 snapshots still give a price, and none the latest one before t.
function FM.FairPrice(key, t, strict)
    local list = Mins(key)
    local to = math_floor(((t or FM.Now()) - FM.EPOCH) / 60)
    local from = to - FAIR_HOURS * 60
    local picked, n = {}, 0
    for _, e in ipairs(list) do
        if e[1] > from and e[1] <= to then
            picked[#picked + 1] = e
            n = n + e[3]
        end
    end
    if n >= FAIR_MIN or (not strict and n > 0) then
        table_sort(picked, function(a, b) return a[2] < b[2] end)
        local half, acc = n / 2, 0
        for _, e in ipairs(picked) do
            acc = acc + e[3]
            if acc >= half then return e[2] end
        end
    end
    if strict then return nil end
    local best
    for _, e in ipairs(list) do
        if e[1] <= to and (not best or e[1] > best[1]) then best = e end
    end
    if best or t then return best and best[2] or nil end
    -- last listed before the daily rollups: about what its month says (FRV-882)
    local _, price = FM.MonthSeen(FM.R().items[key], math_floor(to / 1440), true)
    return price
end

---------------------------------------------------------------- what you hold

-- "id:a:b,..." -> calls fn(id, a, b)
local function EachEntry(list, fn)
    for entry in (list or ""):gmatch("[^,]+") do
        local id, a, b = entry:match("^(%w+):(%w+):?(%w*)$")
        id, a, b = Dec(id), Dec(a), Dec(b)
        if id and a then fn(id, a, b) end
    end
end

-- Deposit of a post (duration index 1 = 2h, 2 = 8h, 3 = 24h; kind = the post's kind, "c" a commodity, else single
-- auctions): known = what the post itself or your sale mails say it was (FM.PostDepositKnown, trade/Cost.lua, FRV-226),
-- which stands; else measured or estimated by the rule (trade/Cost.lua) as of the post's time t (a commodity post
-- before 2026-11-18 paid at least 1s, FRV-242); a post without a known duration counts as a 2h one; 0 while unknown
-- (the item's data is asked for then, FM.DepositsPending)
local function PostDeposit(key, qty, duration, kind, known, t)
    if type(known) == "number" then return known end
    if not FM.Deposit then return 0 end
    kind = kind or "?" -- a post of a kind nobody recorded: the item's stack size decides
    return FM.Deposit(key, qty, (duration == 2 or duration == 3) and duration or 1, kind, t) or 0
end
FM.PostDeposit = PostDeposit

-- From when your AH logs are complete: a log at its cap has dropped its oldest lines and covers only from its first
-- line on (an invoice: from when it was read), purchases are kept a year. Nothing older counts in the Profit tab
-- or as bought, so a dropped sale can't make its purchase look held again. Without a character: of all your
-- characters together (every character's readings).
function FM.CoveredFrom(r, char, now)
    local from = (now or FM.Now()) - (FM.BUYS_KEEP_DAYS or 365) * 86400
    local function Check(list, max, stampOf)
        if type(list) == "table" and list[1] and #list >= max then
            local t = stampOf(list[1])
            if t and t > from then from = t end
        end
    end
    local function First(line) return FM.Unstamp(line:match("^(%w+),")) end
    Check(r.invoices, FM.LIMITS.invoicesMax, function(line)
        local f = FM.Split(line, ",")
        return FM.Unstamp(f[11] or f[1])
    end)
    Check(r.posts, FM.LIMITS.postsMax, First)
    Check(r.buys, FM.BUYS_MAX or 10000, function(line) return tonumber(line:match("^(%d+),")) end)
    Check(r.vendor, FM.VENDOR_MAX or 10000, function(line) return tonumber(line:match("^(%d+),")) end)
    if char then
        Check(type(r.worth) == "table" and r.worth[char], WORTH_MAX, First)
    else
        for _, list in pairs(type(r.worth) == "table" and r.worth or {}) do Check(list, WORTH_MAX, First) end
    end
    return from
end

-- Handed on to the files after this one (scan/worth/)
FM.WorthParts = {
    IsNumber = IsNumber, EachEntry = EachEntry, PostDeposit = PostDeposit, RULE = RULE, WORTH_MAX = WORTH_MAX,
}

local _, FM = ...

-- The readings over time: when one counts, what the guard leaves out, the lines they are saved as
local WP = FM.WorthParts

local Enc, Dec = FM.Enc, FM.Dec
local type = type
local ipairs = ipairs
local pairs = pairs
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_sub = string.sub
local table_concat = table.concat
local table_sort = table.sort

local IsNumber, PostDeposit, RULE, WORTH_MAX = WP.IsNumber, WP.PostDeposit, WP.RULE, WP.WORTH_MAX

---------------------------------------------------------------- readings

local MIN_GAP = 600 -- seconds between readings that are not forced
local lastAt = 0
local GUARD_MIN = 10000 -- a rise within 1g of what explains it is no jump ...
local GUARD_SHARE = 0.05 -- ... or within 5% of what you held before
local GUARD_GIVE_UP = 12 * 3600 -- readings left out for this long: their level becomes the new baseline
local HELD_LOG = 8 -- readings whose parts are kept for /ffm held
local HELD_LOG_ITEMS = 12 -- items kept of each
local PLACES = { { "bags", "b" }, { "bank", "k" }, { "mail", "m" }, { "auctions", "a" }, { "others", "o" } }
FM.HELD_PLACES = PLACES

-- What a reading line saw: this character's "hbmc4" and the hash of all of them together ("" before 1.24)
local function Saw(line)
    local f = FM.Split(line, ",")
    return (f[4] or "") .. "," .. (f[6] or "")
end

-- A reading line's mark: "x" left out of the Profit tab (it rose without a purchase to match), "r" the step onto
-- it counts nothing, "" neither
local function Mark(line)
    return FM.Split(line, ",")[7] or ""
end

-- What can make what you hold rise since a moment: your AH purchases, the won auctions' mails you read and the
-- deposits of your posts (of char, or of all your characters). since is a reading's time, a whole minute, and so
-- are a mail's read time and a post's time: one of the reading's own minute may have come after it and counts
-- (FRV-216: the maintainer's reading of 2026-11-27 13:53 was taken seconds before 28 won auctions' mails of 39g
-- were read in the same minute; the next readings, which held their items, were left out for three hours). upto
-- (FRV-468, the repair of the marks): only what came up to that reading's minute, else up to now
local function SpentSince(r, char, since, upto)
    local last = upto and upto + 59 or math.huge
    local sum = 0
    for i = #(r.buys or {}), 1, -1 do
        local t, total, who = r.buys[i]:match("^(%d+),[^,]+,%d+,(%d+),?([^,]*)$")
        if not t or tonumber(t) <= since then break end
        -- a line without a character is its writer's (FM.BuyOwner, FRV-230)
        if char then who = FM.BuyOwner(r, t, who) end
        if tonumber(t) <= last and (not char or who == "" or who == char) then sum = sum + tonumber(total) end
    end
    for i = #(r.invoices or {}), 1, -1 do
        local f = FM.Split(r.invoices[i], ",")
        local read = FM.Unstamp(f[11]) or FM.Unstamp(f[1])
        if not read or read < since - 86400 then break end -- the log is in the order the mails were read
        if f[3] == "buyer" and read >= since and read <= last and (not char or f[2] == char) then
            sum = sum + (Dec(f[7]) or 0)
        end
    end
    for _, ledger in ipairs(FM.Ledgers(r)) do
        for i = #(ledger.posts or {}), 1, -1 do
            local f = FM.Split(ledger.posts[i], ",")
            local t = FM.Unstamp(f[1])
            if not t or t < since then break end
            if f[3] and t <= last and (not char and FM.LedgerHas(ledger, f[2]) or f[2] == char) then
                sum = sum + PostDeposit(f[3], Dec(f[4]) or 1, tonumber(f[6]), f[7],
                    FM.PostDepositKnown and FM.PostDepositKnown(ledger, i) or nil, t)
            end
        end
    end
    return sum
end

-- The list of your auctions a reading was made from (FRV-470), for its part: "t:full:asked:rows:zero" (t its stamp,
-- full 1 complete / 0 not / "" the client cannot tell, asked = how many seconds before the read it was asked for, "n"
-- when it followed no query this session, "" a list saved before 1.132; rows its running rows, zero those of them
-- without their seconds left), "" without a list
local function ListField(list)
    if type(list) ~= "table" or not list.t then return "" end
    local asked = ""
    if list.q == 0 then
        asked = "n"
    elseif type(list.q) == "number" then
        asked = Enc(math_max(0, math_floor(list.t - list.q + 0.5)))
    end
    return table_concat({ FM.Stamp(list.t), list.full == 1 and "1" or list.full == 0 and "0" or "", asked,
        Enc(list.rows or 0), Enc(list.zero or 0) }, ":")
end

-- One part of a reading for /ffm held: "scope|total|deposits|sold|key:units:value:places:made;...|list" with its
-- largest items (places = a letter and the units per place, FM.HELD_PLACES, joined by "." as the letters are base36
-- digits too: "b9.k4t" = 9 in the bags, 173 in the bank) and the list of your auctions it was made from (ListField,
-- 1.132; lines before have no list field)
local function PartLine(scope, part)
    local sold = 0
    for _, e in ipairs(part.sold or {}) do sold = sold + e.money end
    local items = {}
    for i, item in ipairs(part.items) do items[i] = item end
    table_sort(items, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.key < b.key
    end)
    local out = {}
    for i = 1, math_min(HELD_LOG_ITEMS, #items) do
        local item = items[i]
        local places = {}
        for _, p in ipairs(PLACES) do
            local n = item.where and item.where[p[1]]
            if n and n > 0 then places[#places + 1] = p[2] .. Enc(math_floor(n + 0.5)) end
        end
        out[i] = table_concat({ item.key, Enc(math_floor(item.units + 0.5)), Enc(math_floor(item.value + 0.5)),
            table_concat(places, "."), item.made and "1" or "" }, ":")
    end
    return table_concat({ scope, Enc(part.total), Enc(math_floor((part.deposits or 0) + (part.others or 0) + 0.5)),
        Enc(math_floor(sold + 0.5)), table_concat(out, ";"), ListField(part.list) }, "|")
end

-- "key=units;..." of what a part held, the units of its sold auctions (their money is on its way) with them: the
-- first reading's units tell which lot units were gone by then (R.heldBase, trade/Basis.lua)
local function BaseUnits(units, sold)
    local all = {}
    for key, n in pairs(units) do all[key] = n end
    for _, e in ipairs(sold or {}) do all[e.key] = (all[e.key] or 0) + e.qty end
    local out = {}
    for key, n in pairs(all) do
        if n > 0 then out[#out + 1] = key .. "=" .. Enc(math_floor(n + 0.5)) end
    end
    table_sort(out)
    return table_concat(out, ";")
end

-- The guard (FRV-106): what you hold only rises by what you bought on the AH, by the deposits you paid and by the
-- money of sold auctions on its way (sold; others = that of your other characters' auctions, in a reading of all of
-- them), or back to what it was (back, FM.HeldFall). How much more than that (and a small tolerance) it rose since
-- the reading of since that held was: above 0 the new reading is a mistake, never a gain. upto: the new reading's
-- time when it was not made just now (FM.RepairHeldMarks), so what came after it does not count
function FM.HeldJump(r, char, since, was, held, sold, others, back, upto)
    return held - was - SpentSince(r, char, since, upto) - (sold or 0) - (others or 0) - (back or 0)
        - math_max(GUARD_MIN, GUARD_SHARE * was)
end

-- What a reading may rise by to come back to the level before it (FRV-468): the fall from the reading before (before
-- held at from) to it (was held at to), less what the logs say left you between the two (of char, or of all your
-- characters): the lots and deposits that left (FM.BasisBook: sold units at their mail's read, a deposit at its sale's
-- mail or its auction's end, net of what was bought and posted) or the money of the sales whose mail was read (it went
-- into your gold), the larger of the two. The rest of the fall is a reading that missed units (a list of your auctions
-- that lacked running ones, a bank not read yet) or units that left without a sale; coming back from it is no gain,
-- and counting it heals the fall. What a sale took out is out for good: nothing comes back from that. Until 1.132 a
-- fall with any sale's mail read in it healed nothing (12/09: a reading that missed 146g of running auctions, and every
-- reading after it, were left out)
function FM.HeldFall(r, char, from, to, before, was)
    if not (from and to and before and was) or before <= was then return 0 end
    local money = 0
    for i = #(r.invoices or {}), 1, -1 do
        local f = FM.Split(r.invoices[i], ",")
        local read = FM.Unstamp(f[11]) or FM.Unstamp(f[1])
        if not read or read < from - 86400 then break end -- the log is in the order the mails were read
        if f[3] == "seller" and read > from and read <= to and (not char or f[2] == char) then
            -- the sale's money, its deposit back, less the AH's cut
            money = money + (Dec(f[7]) or 0) + (Dec(f[9]) or 0) - (Dec(f[10]) or 0)
        end
    end
    -- stamps are whole minutes, and so are the readings: what happened after from's minute up to to's
    local book = FM.BasisBook and FM.BasisBook(r, char)
    local left = book and book.HeldAt and book.HeldAt(from + 1) - book.HeldAt(to + 1) or 0
    return math_max(0, before - was - math_max(left, money))
end

local warned = false -- the chat line about a reading left out is printed once per session

-- One reading of your worth; force = even within 10 minutes of the last one; atLogout = the reading at logout
function FM.RecordWorth(force, atLogout)
    -- trade/Basis.lua is new in 1.38: after a /reload without a restart the client has not loaded it, and a reading
    -- made without the lots would be saved as one at cost
    if not FM.BasisBook then return end
    -- nor from bags that read empty: their containers may not be loaded yet or be gone already (FRV-73), and a reading
    -- that misses what they hold would count as a fall
    if FM.BagIndex and next(FM.BagIndex()) == nil then return end
    local now = FM.Now()
    if not force and now - lastAt < MIN_GAP then return end
    if not IsNumber(GetMoney and GetMoney()) then return end
    -- nor while a running auction's deposit waits for its item's data (trade/Cost.lua asks the client, FRV-216): a
    -- reading without it would hold less, and the next one would rise back by it. Once more in a few seconds; the
    -- wait ends by itself (FM.DepositsPending). Asked before the reading too, which would be made for nothing (FRV-868); the
    -- reading itself is what asks the client first
    local function Waits() return FM.DepositsPending and FM.DepositsPending() or false end
    local gold, held, seen, all, saw, parts
    local waits = Waits()
    if not waits then
        gold, held, seen, all, saw, parts = FM.WorthNow(true)
        waits = Waits()
    end
    if waits then
        if not atLogout and C_Timer and C_Timer.After then C_Timer.After(3, function() FM.ReadWorth(force) end) end
        return
    end
    local _
    -- right after login GetMoney() can still answer 0
    if gold == 0 and FM.loginAt and now - FM.loginAt < 30 then return end
    local r = FM.R()
    local char = FM.PlayerName()
    -- at logout GetMoney() answers 0 (seen in the maintainer's readings, FRV-106): the last gold the client told then
    if gold == 0 and atLogout then gold = FM.GoldAtLogout() or 0 end
    lastAt = now
    if type(r.worth) ~= "table" then r.worth = {} end
    if type(r.worth[char]) ~= "table" then r.worth[char] = {} end
    local list = r.worth[char]
    -- the first reading of what you really hold, of this character and of all of them: what it did not find of your
    -- lots is gone (trade/Basis.lua). Under a new rule it is taken again, and the readings' parts start again
    if r.heldRule ~= RULE then r.heldBase, r.heldLog, r.missing, r.heldRule = {}, {}, {}, RULE end
    if type(r.heldBase) ~= "table" then r.heldBase = {} end
    do
        local wrote = false
        if not r.heldBase[char] then
            r.heldBase[char] = FM.Stamp(now) .. "|" .. BaseUnits(parts.own.units, parts.own.sold)
            wrote = true
        end
        if not r.heldBase["*"] then
            r.heldBase["*"] = FM.Stamp(now) .. "|" .. BaseUnits(parts.all.units, parts.all.sold)
            wrote = true
        end
        -- what you hold counts the lots as they are now (the gold stays as read above)
        if wrote then _, held, seen, all, saw, parts = FM.WorthNow(true) end
    end
    -- the guard (FRV-106): what you hold only rises by what you bought, by the deposits you paid and by the money
    -- of sold auctions on its way, or back to where it was before a fall without a sale. A reading that rises by
    -- more over the last one that counts and saw the same is a mistake of this reading, never a gain: it is left out
    -- of the Profit tab ("x") and the chat says so once. Left out for GUARD_GIVE_UP, its level is taken as it is: the
    -- step onto it counts nothing ("r")
    local what = seen .. "," .. saw
    local mark = ""
    local before, earlier, streak
    for i = #list, 1, -1 do
        local m = Mark(list[i])
        if m == "x" then
            if not before then streak = FM.Unstamp(list[i]:match("^(%w+),")) end
        elseif not before then
            before = list[i]
        else
            earlier = list[i]
            break
        end
    end
    if before and Saw(before) == what then
        local f = FM.Split(before, ",")
        local t, wasHeld, wasAll = FM.Unstamp(f[1]), Dec(f[3]) or 0, Dec(f[5]) or 0
        local sold = 0
        for _, e in ipairs(parts.own.sold) do sold = sold + e.money end
        -- the fall onto that reading from the one before it, when both saw the same and it is no new baseline
        local backOwn, backAll = 0, 0
        if earlier and Saw(earlier) == what and Mark(before) ~= "r" then
            local e = FM.Split(earlier, ",")
            local from = FM.Unstamp(e[1])
            backOwn = FM.HeldFall(r, char, from, t, Dec(e[3]) or 0, wasHeld)
            backAll = FM.HeldFall(r, nil, from, t, Dec(e[5]) or 0, wasAll)
        end
        local rise = math_max(FM.HeldJump(r, char, t, wasHeld, held, sold, 0, backOwn),
            FM.HeldJump(r, nil, t, wasAll, all, sold, parts.all.others, backAll))
        if rise > 0 then
            mark = (streak and now - streak > GUARD_GIVE_UP) and "r" or "x"
            if not warned then
                warned = true
                FM.Print("Profit: what you hold from the AH rose by " .. FM.FormatMoney(rise)
                    .. " more than your purchases explain. The reading is left out of the Profit tab; /ffm held shows what it is made of.")
            end
        end
    end
    local fields = { FM.Stamp(now), Enc(gold), Enc(held), seen, Enc(all), saw }
    if mark ~= "" then fields[7] = mark end
    local line = table_concat(fields, ",")
    -- the parts of the reading the Profit tab shows, for /ffm held
    local scope = (FM.PerfScope and FM.PerfScope() == "all") and "all" or "own"
    local detail = FM.Stamp(now) .. "|" .. mark .. "|" .. PartLine(scope, parts[scope])
    if type(r.heldLog) ~= "table" then r.heldLog = {} end
    if type(r.heldLog[char]) ~= "table" then r.heldLog[char] = {} end
    local log = r.heldLog[char]
    -- one line per hour: a later reading of the same hour replaces it when it and the one before it saw the same
    -- (this character and all of them together) and carry the same mark; the first reading that saw something new
    -- (e.g. the first look at the mailbox, or at another character's bank) is kept as the anchor of the steps after
    -- it. A reading that holds less than the line of its hour never replaces it: the line keeps the level before the
    -- fall, which a reading that comes back from it is set against (FM.HeldFall)
    local last, prev = list[#list], list[#list - 1]
    local lastT = last and FM.Unstamp(last:match("^(%w+),"))
    local lastFields = last and FM.Split(last, ",") or {}
    local fell = held < (Dec(lastFields[3]) or 0) or all < (Dec(lastFields[5]) or 0)
    if lastT and math_floor(lastT / 3600) == math_floor(now / 3600) and Saw(last) == what
        and (not prev or Saw(prev) == what) and Mark(last) == mark and mark ~= "r" and not fell then
        list[#list] = line
        if log[#log] and log[#log]:match("^(%w+)|") == last:match("^(%w+),") then log[#log] = detail else log[#log + 1] = detail end
    else
        FM.CapList(list, WORTH_MAX)
        list[#list + 1] = line
        log[#log + 1] = detail
    end
    while #log > HELD_LOG do table.remove(log, 1) end
    -- the Profit tab's Expected result of the day (FRV-473, trade/Expected.lua): from a reading that counts
    if mark ~= "x" and FM.ExpectedRecord then FM.ExpectedRecord(r, char, now, parts) end
    -- and the units of your lots it did not find, for the Expected line (FRV-1128, trade/ExpectedLine.lua)
    if mark ~= "x" and FM.MissingRecord then FM.MissingRecord(r, char, now, parts) end
end

-- The one-time repair of the guard's marks (FRV-468, R.heldRepair; a bucket at this number or above is left alone):
-- until 1.132 a fall with a sale's mail read in it healed nothing, so a reading that came back from a fall no sale
-- explained was left out ("x"), every reading after it was set against the false low and left out too, and after 12
-- hours the low became a new baseline ("r"). Each character's readings of the current rule are judged again in order by
-- today's guard, a left-out or baseline one against the last one that counts, as FM.RecordWorth does: one the guard
-- counts loses its mark, in R.heldLog too. The money of sold auctions on its way is not saved with a reading and
-- counts as none here, stricter than at the time: a mark only goes, none is added. Returns the readings whose mark went
local HELD_REPAIR = 1
FM.HELD_REPAIR = HELD_REPAIR -- the test of FRV-437 marks a bucket one above it

function FM.RepairHeldMarks(r)
    if type(r) ~= "table" or (type(r.heldRepair) == "number" and r.heldRepair >= HELD_REPAIR) then return 0 end
    r.heldRepair = HELD_REPAIR
    local fixed = 0
    for char, list in pairs(type(r.worth) == "table" and r.worth or {}) do
        if type(list) == "table" then
            local before, earlier
            local gone = {} -- the stamps of the readings whose mark went
            for i, line in ipairs(list) do
                local f = FM.Split(line, ",")
                if (f[7] == "x" or f[7] == "r") and string_sub(f[4] or "", -#RULE) == RULE then
                    local counts = true
                    if before and Saw(before) == Saw(line) then
                        local b = FM.Split(before, ",")
                        local t, wasHeld, wasAll = FM.Unstamp(b[1]), Dec(b[3]) or 0, Dec(b[5]) or 0
                        local backOwn, backAll = 0, 0
                        if earlier and Saw(earlier) == Saw(line) and Mark(before) ~= "r" then
                            local e = FM.Split(earlier, ",")
                            local from = FM.Unstamp(e[1])
                            backOwn = FM.HeldFall(r, char, from, t, Dec(e[3]) or 0, wasHeld)
                            backAll = FM.HeldFall(r, nil, from, t, Dec(e[5]) or 0, wasAll)
                        end
                        -- what was bought and posted up to this reading, not since
                        local upto = FM.Unstamp(f[1])
                        counts = (t and upto) and math_max(FM.HeldJump(r, char, t, wasHeld, Dec(f[3]) or 0, 0, 0, backOwn, upto),
                            FM.HeldJump(r, nil, t, wasAll, Dec(f[5]) or 0, 0, 0, backAll, upto)) <= 0 or false
                    end
                    if counts then
                        gone[f[1]] = true
                        f[7] = nil
                        line = table_concat(f, ",")
                        list[i] = line
                        fixed = fixed + 1
                    end
                end
                if Mark(line) ~= "x" then before, earlier = line, before end
            end
            -- the readings' parts carry the mark too
            local log = type(r.heldLog) == "table" and r.heldLog[char]
            for i, detail in ipairs(type(log) == "table" and log or {}) do
                local stamp, rest = detail:match("^(%w+)|%a*|(.*)$")
                if stamp and gone[stamp] then log[i] = stamp .. "||" .. rest end
            end
        end
    end
    return fixed
end

-- Handed on to the files after this one
WP.PLACES, WP.HELD_LOG_ITEMS = PLACES, HELD_LOG_ITEMS

local _, FM = ...

-- What the units you hold cost you: a moving average cost per item (FRV-88), the item tooltip's cost section
-- (trade/Cost.lua, ui/Tooltip.lua) and Picks' held units. Until 1.61 "you paid" averaged your newest purchases until
-- they covered the units you hold, without knowing which of them were used, sold or vendored since, nor which units
-- were looted: 147 Small Lustrous Pearls bought lately at about 2s 30c read 2s 88c, because dearer purchases of pearls
-- long gone filled up the 147.
--
-- A unit costs the gold that was spent on it (FRV-395, the decision of FRV-392): looted, skinned, gathered, quest and
-- received units cost nothing. Until 1.104 they entered at their AH price of the moment they came, so their "Sell at
-- least" sat above the AH price by construction and went stale with it.
--
-- The pool of an item (per character, like the purchases): the units you hold in your bags and bank, what they cost
-- together, and where they came from. No stack is followed, so splitting and merging stacks changes nothing.
--   * Units come in: new average = (held x old average + new units x their cost) / all units
--       - an AH purchase at its price. The price is recorded at the purchase (FM.LogPurchase; a won auction's when
--         its mail is read), the units enter when they reach your bags: until then they wait (book.wait), because
--         units you use or sell meanwhile are not the bought ones. They come out of the mailbox, and the mailbox
--         reading tells how many can have (FRV-397, below; without a complete reading only a rise seen while the
--         mailbox was open takes them). Units looted while a purchase waits are looted units
--       - crafted units at their materials' cost from the craft log (trade/Crafts.lua)
--       - units back from an auction that did not sell with what they left with, their origins included (book.out),
--         out of the mailbox too. Units count as posted when they leave within a minute of the look that found their
--         post line (posting)
--       - units another character of yours mailed (FRV-398): with the parts they left that character with, so
--         crafted stays crafted, bought stays bought and looted stays looted. They wait in this character's book
--         (book.wait, kind m) and arrive by the same rule as purchases
--       - units from a vendor at the vendor's price (bags that changed at a merchant: what that merchant's list asks
--         for the item, FM.MerchantUnit, limited stock too; else a vendor price ForeverMarket knows)
--       - anything else (looted, skinned, gathered, traded, mail from someone else, cash on delivery mail): an item a
--         vendor sells without limit at the vendor's price, everything else looted at no cost. Every unit enters:
--         none waits for a price
--   * Units go out (used in a craft, sold, vendored, destroyed, mailed, posted): the count falls, the average stays,
--     and every origin gives its share. Units mailed to another character of yours give their share to it: they
--     wait in its book (FM.PoolSent, from scan/Characters.lua when the server confirms the mail)
--   * Arrival by the mailbox reading (FRV-397): until 1.107 a waiting purchase arrived only with a rise seen at the
--     mailbox, so units that arrived while others left between two looks (a craft running, a post) never did; their
--     line waited a month and priced the next purchase's units. Now the last complete reading (R.mailbox and
--     R.mailboxFull, scan/Worth.lua: the inbox showed every mail) decides: of an item's waiting lines as old as it
--     or older, all units but those it still holds can have arrived. A rise takes waiting lines only up to that
--     number, wherever the look runs, and after the look lines that can have arrived and no rise took (they came and
--     left between two looks) enter at what they cost and leave again, once the reading is ARRIVE_SECONDS newer or
--     an earlier complete reading of the session held all their units (FM.PoolMailRead: their mail had arrived)
--   * The pool is set against what you really hold whenever your bags or bank changed (FM.CheckStock, 2 s after the
--     last change, not in combat): a rise is explained in the order above, a fall takes units out. Units that left
--     and are back within half a minute come back with what they left with (a bag read before its container was
--     loaded would else throw their cost away); no look in the first seconds after a login
--   * It starts once per character from the data of that moment: the units you hold at the craft log's estimate
--     (FM.HeldLots: your purchases and crafts less what your crafts used), the rest by the rule for units nobody
--     recorded (FM.UnrecordedUnit): an item a vendor sells without limit from a vendor at the vendor's price, everything
--     else held before the pool started (kind h, FRV-423: at no cost like looted units, but a new player's logs are
--     empty, so most of his inventory was "looted or gathered" until 1.112), and the purchases made after the last
--     look into the mailbox wait
--
-- R.pool[char] = {
--   t = when it started, at = the last look, post = the newest post line seen,
--   items = { [key] = "units|cost|kind:t:units:cost;..." }  the units held and their cost in copper, then where they
--           came from: kind b bought on the AH (t = the purchase), v from a vendor, c crafted (its materials' cost),
--           l looted or the like (always at cost 0), h held when the pool started with no purchase or craft in the
--           logs (always at cost 0, counted as l everywhere but its label; only pools that start after FRV-423:
--           older pools keep their start as l, nothing is rewritten), o from earlier (only pools saved before 1.105
--           hold it: the start, returns from the AH and purchases older than a week were "older" then; nothing new
--           enters as o)
--   wait  = { "t,key,units,copper,kind", ... }  purchases whose units have not arrived (c commodity, w won auction),
--           and "t,key,units,copper,m,kind:t:units:cost;..." units another character of yours mailed (1.108,
--           FRV-398: t = when the server confirmed the mail, copper = what they cost, then the parts they left with);
--           30 days (a mail's life), 300 lines at most
--   out   = { [key] = "units|cost|t|kind:t:units:cost;..." }  units posted on the AH with what they left with, and the
--           origins they came from (a line of before 1.105, "units|cost|t", reads as one o part); 30 days
--   crafts = { ["t:key"] = units }  craft lines whose units entered already; a day }
-- r.poolRepair = 1 (1.105, FRV-395): the saved pools of every character of the bucket were mended once, every l part's
-- cost set to 0 and the pool's cost lowered by it (FM.RepairPool)

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_min = math.min
local math_max = math.max
local string_format = string.format
local table_concat = table.concat
local table_remove = table.remove
local table_sort = table.sort

local WAIT_DAYS = 30 -- a mail lives 30 days: a purchase older than that is no longer on its way
local WAIT_MAX = 300
local OUT_DAYS = 30
local CRAFT_SEEN = 86400 -- a craft line counts as new for a day
local WEEK = 7 * 86400 -- purchases older than this merge into one bought part
local RECENT_MAX = 6 -- bought parts kept apart at most; the oldest merge into one
local WINDOW_GRACE = 2 -- seconds after the mailbox or a merchant closed that a bag change still counts as from it
local LOGIN_QUIET = 10 -- seconds after login without a look: the bags' containers may still be loading (FRV-73)
local BACK_SECONDS = 30 -- units that left and are back within this long are the same units (a bag read too early,
                        -- an item put into a mail or a trade and taken back, sold to a vendor and bought back)
local POST_SECONDS = 60 -- posted units count as posted for this long after the look that found their post line: the
                        -- line is written at the click on Post, the units leave when the server answers (FRV-232)
local POOL_REPAIR = 1 -- r.poolRepair: the saved pools' looted parts mended to cost nothing (FRV-395)
FM.POOL_REPAIR = POOL_REPAIR -- the test of FRV-437 marks a bucket one above it
local ARRIVE_SECONDS = 60 -- a waiting line counts as arrived unseen only by a reading this much newer than it: the
                          -- mail of a purchase may still be on its way (FRV-397)
local SEND_SECONDS = 60 -- units count as mailed to another character of yours when they leave within this long of the
                        -- server's confirm (FRV-398)
local EPS = 0.0005

local function IsNumber(v)
    return type(v) == "number" and not FM.IsSecret(v) and v == v
end

-- A number as text with at most 3 decimals ("12", "2.5")
local function Num(v)
    local text = string_format("%.3f", v)
    text = text:gsub("0+$", ""):gsub("%.$", "")
    return text
end

---------------------------------------------------------------- the saved pool

-- The character's pool table (created when create is set)
local function Book(r, char, create)
    if type(r.pool) ~= "table" then
        if not create then return nil end
        r.pool = {}
    end
    local book = r.pool[char]
    if type(book) ~= "table" then
        if not create then return nil end
        book = {}
        r.pool[char] = book
    end
    for _, name in ipairs({ "items", "wait", "out", "crafts" }) do
        if type(book[name]) ~= "table" then book[name] = {} end
    end
    return book
end

-- "kind:t:units:cost;..." -> { { kind, t, n, cost }, ... }
local function ReadParts(text)
    local parts = {}
    for part in (text or ""):gmatch("[^;]+") do
        local kind, t, units, copper = part:match("^(%a):(%d+):([%d%.]+):([%d%.]+)$")
        if kind then
            parts[#parts + 1] = { kind = kind, t = tonumber(t), n = tonumber(units) or 0, cost = tonumber(copper) or 0 }
        end
    end
    return parts
end

-- The parts as text (parts under the precision left out)
local function WriteParts(parts)
    local out = {}
    for _, part in ipairs(parts) do
        if part.n >= EPS then
            out[#out + 1] = part.kind .. ":" .. tostring(math_floor(part.t or 0)) .. ":" .. Num(part.n) .. ":" .. Num(part.cost)
        end
    end
    return table_concat(out, ";")
end

-- "units|cost|parts" -> { n, cost, parts = { { kind, t, n, cost }, ... } }, an empty pool for anything else
local function Read(text)
    local p = { n = 0, cost = 0, parts = {} }
    if type(text) ~= "string" then return p end
    local n, cost, parts = text:match("^([%d%.]+)|([%d%.]+)|(.*)$")
    p.n, p.cost = tonumber(n) or 0, tonumber(cost) or 0
    p.parts = ReadParts(parts)
    return p
end

-- The pool as text, nil for an empty one
local function Write(p)
    if p.n < EPS then return nil end
    return Num(p.n) .. "|" .. Num(math_max(0, p.cost)) .. "|" .. WriteParts(p.parts)
end

-- An out line "units|cost|t|parts" -> { n, cost, t, parts }, nil for anything else. A line written before 1.105
-- ("units|cost|t") kept no origins: one part "from earlier"
local function ReadOut(text)
    if type(text) ~= "string" then return nil end
    local n, cost, t, parts = text:match("^([%d%.]+)|([%d%.]+)|(%d+)|?(.*)$")
    n, cost, t = tonumber(n), tonumber(cost), tonumber(t)
    if not (n and cost and t) then return nil end
    local o = { n = n, cost = cost, t = t, parts = ReadParts(parts) }
    if parts == "" and n >= EPS then o.parts = { { kind = "o", t = 0, n = n, cost = cost } } end
    return o
end

-- The out line as text, nil when no unit is left
local function WriteOut(o)
    if not o or o.n < EPS then return nil end
    return Num(o.n) .. "|" .. Num(math_max(0, o.cost)) .. "|" .. tostring(math_floor(o.t or 0)) .. "|" .. WriteParts(o.parts)
end

-- Every part scaled by f (what stays of them)
local function Scale(parts, f)
    for _, part in ipairs(parts) do part.n, part.cost = part.n * f, part.cost * f end
end

-- A copy of the parts, share f of each
local function Share(parts, f)
    local share = {}
    for i, part in ipairs(parts) do
        share[i] = { kind = part.kind, t = part.t, n = part.n * f, cost = part.cost * f }
    end
    return share
end

-- A wait line -> { t, key, n, copper, kind, parts }, nil for anything else: "t,key,units,copper,kind" a purchase (c, w),
-- "t,key,units,copper,m,parts" units mailed by another character of yours (FRV-398)
local function ReadWait(line)
    if type(line) ~= "string" then return nil end
    local t, key, units, copper, kind, parts = line:match("^(%d+),([^,]+),([%d%.]+),([%d%.]+),(%a),?([^,]*)$")
    t, units, copper = tonumber(t), tonumber(units), tonumber(copper)
    if not (t and units and copper) then return nil end
    local w = { t = t, key = key, n = units, copper = copper, kind = kind }
    if kind == "m" then w.parts = ReadParts(parts) end
    return w
end

-- The wait line as text
local function WriteWait(w)
    local text = string_format("%d,%s,%s,%s,%s", w.t, w.key, Num(w.n), Num(math_max(0, w.copper)), w.kind)
    if w.kind == "m" then text = text .. "," .. WriteParts(w.parts or {}) end
    return text
end

-- Parts added into a list that keeps one part per kind (out lines, units gone a moment ago)
local function Merge(into, parts)
    for _, part in ipairs(parts) do
        local same
        for _, have in ipairs(into) do
            if have.kind == part.kind then same = have end
        end
        if same then
            same.n, same.cost, same.t = same.n + part.n, same.cost + part.cost, math_max(same.t or 0, part.t or 0)
        else
            into[#into + 1] = { kind = part.kind, t = part.t or 0, n = part.n, cost = part.cost }
        end
    end
end

-- Units into a pool at a price per unit; looted units (kind l) and units held before the pool started (h) always at
-- 0. A kind has one part, except the purchases of the last week, which stay apart (one per purchase, units of the same
-- purchase back from the AH join it) while there are few of them; older ones, and the oldest of too many, merge into
-- one bought part
local function In(p, kind, t, n, unit, now)
    if n < EPS then return end
    if kind == "l" or kind == "h" then unit = 0 end
    p.n = p.n + n
    p.cost = p.cost + n * unit
    local parts = p.parts
    for _, part in ipairs(parts) do
        if part.kind == kind and (kind ~= "b" or part.t == (t or 0)) then
            part.n, part.cost = part.n + n, part.cost + n * unit
            part.t = math_max(part.t or 0, t or 0)
            return
        end
    end
    parts[#parts + 1] = { kind = kind, t = t or 0, n = n, cost = n * unit }
    local recent = {}
    for _, part in ipairs(parts) do
        if part.kind == "b" then recent[#recent + 1] = part end
    end
    table_sort(recent, function(a, b) return a.t < b.t end)
    local merged
    for i, part in ipairs(recent) do
        if (now and part.t < now - WEEK) or #recent - i >= RECENT_MAX then
            if merged then
                merged.n, merged.cost, merged.t = merged.n + part.n, merged.cost + part.cost, math_max(merged.t, part.t)
                part.merged = true
            else
                merged = part
            end
        end
    end
    if merged then
        local kept = {}
        for _, part in ipairs(parts) do
            if not part.merged then kept[#kept + 1] = part end
        end
        p.parts = kept
    end
end

-- The parts of a list into a pool, share f of each (units back from the AH, units back a moment after they left)
local function InParts(p, parts, f, now)
    for _, part in ipairs(parts) do
        local n = part.n * f
        if n >= EPS then In(p, part.kind, part.t, n, part.cost / part.n, now) end
    end
end

-- Units out of a pool: the count falls, the average stays, and every part gives its share. Returns what they cost
-- and the parts they took
local function Out(p, n)
    n = math_min(n, p.n)
    if n < EPS then return 0, {} end
    local cost = p.cost * n / p.n
    local share = n / p.n
    local taken = {}
    for _, part in ipairs(p.parts) do
        taken[#taken + 1] = { kind = part.kind, t = part.t, n = part.n * share, cost = part.cost * share }
        part.n, part.cost = part.n * (1 - share), part.cost * (1 - share)
    end
    p.n, p.cost = p.n - n, p.cost - cost
    if p.n < EPS then p.n, p.cost, p.parts = 0, 0, {} end
    return cost, taken
end

-- The units of a list of parts that cost gold (all but looted ones and those held before the pool started), their
-- copper, and the units at no cost (l and h)
local function Gold(parts)
    local goldN, gold, freeN = 0, 0, 0
    for _, part in ipairs(parts) do
        if part.kind == "l" or part.kind == "h" then
            freeN = freeN + part.n
        else
            goldN, gold = goldN + part.n, gold + part.cost
        end
    end
    return goldN, gold, freeN
end

---------------------------------------------------------------- what came since the last look

-- Lines older than the pool keeps go: waiting purchases after a mail's life, units out on the AH after the same,
-- seen craft lines after a day
local function Prune(book, now)
    local wait = book.wait
    local i = 1
    while wait[i] do
        local t = tonumber(wait[i]:match("^(%d+),"))
        if not t or t < now - WAIT_DAYS * 86400 then table_remove(wait, i) else i = i + 1 end
    end
    while #wait > WAIT_MAX do table_remove(wait, 1) end
    for key, text in pairs(book.out) do
        local o = ReadOut(text)
        if not o or o.t < now - OUT_DAYS * 86400 then book.out[key] = nil end
    end
    for id in pairs(book.crafts) do
        local t = tonumber(tostring(id):match("^(%d+):"))
        if not t or t < now - CRAFT_SEEN then book.crafts[id] = nil end
    end
end

-- The units of an item this character posted since the last look (R.posts lines after the newest one seen then):
-- key -> units. The newest line becomes the mark
local function NewPosts(r, char, book)
    local posts = type(r.posts) == "table" and r.posts or {}
    local found = {}
    for i = #posts, 1, -1 do
        local line = posts[i]
        if line == book.post then break end
        -- the line's auction ID is added a moment after it was written: the same post then
        if book.post and line:sub(1, #book.post + 1) == book.post .. "," then break end
        local f = FM.Split(line, ",")
        -- the mark is gone (the log dropped it): no post from before the last look counts
        local t = FM.Unstamp(f[1])
        if t and book.at and t < book.at - 120 then break end
        if f[2] == char and f[3] then found[f[3]] = (found[f[3]] or 0) + (FM.Dec(f[4]) or 1) end
    end
    book.post = posts[#posts]
    return found
end

-- The units of an item this character crafted that have not entered its pool, with what they cost: the craft
-- lines of the last day whose units grew since they were last looked at. Returns units, copper (nil while a
-- material had no price at the craft) and marks them seen
local function NewCrafts(r, char, book, key, now)
    local units, cost, priced = 0, 0, true
    local crafts = type(r.crafts) == "table" and r.crafts or {}
    for i = #crafts, 1, -1 do
        local c = FM.ParseCraft and FM.ParseCraft(crafts[i])
        if not c or c.t < now - CRAFT_SEEN or c.t < (book.t or 0) then break end
        if c.key == key and c.char == char and c.units > 0 then
            local id = c.t .. ":" .. key
            local fresh = c.units - (book.crafts[id] or 0)
            if fresh > 0 then
                units = units + fresh
                if c.total then cost = cost + c.total * fresh / c.units else priced = false end
                book.crafts[id] = c.units
            end
        end
    end
    return units, priced and cost or nil
end

-- Takes up to n units of an item from its waiting lines, the oldest first: which = "buy" the purchases, "mail" the
-- units your other characters mailed, nil both; latest = only lines with t at most this (nil: all). Calls
-- take(units, line, share) for each, share = the part of the line taken, before the line shrinks. Returns the units
-- taken
local function TakeWaiting(book, key, n, which, latest, take)
    local wait = book.wait
    local got, i = 0, 1
    while wait[i] and n - got > EPS do
        local w = ReadWait(wait[i])
        local kindOk = w and (which == nil or (which == "mail") == (w.kind == "m"))
        if kindOk and w.key == key and w.n > EPS and (not latest or w.t <= latest) then
            local part = math_min(w.n, n - got)
            take(part, w, part / w.n)
            got = got + part
            if w.n - part < EPS then
                table_remove(wait, i)
            else
                local f = (w.n - part) / w.n
                w.n, w.copper = w.n - part, w.copper * f
                if w.parts then Scale(w.parts, f) end
                wait[i] = WriteWait(w)
                i = i + 1
            end
        else
            i = i + 1
        end
    end
    return got
end

-- The character's last mailbox reading when it showed every mail (FRV-397, scan/Worth.lua: R.mailbox and
-- R.mailboxFull): { t = its second, held = { [key] = units in the mail } }, nil without one (no reading yet, more mail
-- on the server than the inbox showed, or the reading of a build before 1.108, which saved no second)
local function FullReading(r, char)
    local t = type(r.mailboxFull) == "table" and r.mailboxFull[char]
    local text = type(r.mailbox) == "table" and r.mailbox[char]
    if not (IsNumber(t) and type(text) == "string") then return nil end
    local stamp, _, list = text:match("^(%w*)|(%w*)|(.*)$")
    -- the second belongs to the saved reading only when they share their minute
    if stamp ~= FM.Stamp(t) then return nil end
    local held = {}
    for entry in (list or ""):gmatch("[^,]+") do
        local id, count = entry:match("^(%w+):(%w+)$")
        id, count = FM.Dec(id), FM.Dec(count)
        if id and count then held[tostring(id)] = (held[tostring(id)] or 0) + count end
    end
    return { t = t, held = held }
end

-- The units of an item's waiting lines (purchases and mail from your characters) that can have arrived by the
-- reading: the units of the lines as old as it or older, less the units of the item it still holds, at least 0. Its
-- own second counts: a won auction's line is written when its mail is read, and the reading after a take can carry
-- the second of the take that wrote it
local function CanHaveArrived(book, key, reading)
    local older = 0
    for _, line in ipairs(book.wait) do
        local w = ReadWait(line)
        if w and w.key == key and w.t <= reading.t then older = older + w.n end
    end
    return math_max(0, older - (reading.held[key] or 0))
end

-- Item name -> key (the mails name an item): the stored names, read again when their number changed
local nameKeys, nameCount, nameRealm
local function KeyOfName(r, name)
    local names = type(r.names) == "table" and r.names or {}
    local count = 0
    for _ in pairs(names) do count = count + 1 end
    if nameRealm ~= r or nameCount ~= count then
        nameKeys, nameCount, nameRealm = {}, count, r
        for key, n in pairs(names) do
            if type(n) == "string" and not nameKeys[n] then nameKeys[n] = key end
        end
    end
    return nameKeys[name]
end

---------------------------------------------------------------- purchases and AH mail

-- A purchase whose units are on their way: kind "c" a commodity purchase (FM.LogPurchase), "w" a won auction
function FM.PoolBought(key, qty, total, kind)
    if type(key) ~= "string" or not IsNumber(qty) or qty <= 0 or not IsNumber(total) or total < 0 then return end
    local r = FM.R()
    local book = Book(r, FM.PlayerName(), false)
    if not (book and book.t) then return end -- not started yet: the start takes the purchases still in the mail
    book.wait[#book.wait + 1] = WriteWait({ t = FM.Now(), key = key, n = qty, copper = total, kind = kind == "w" and "w" or "c" })
    while #book.wait > WAIT_MAX do table_remove(book.wait, 1) end
end

-- Units mailed to another character of yours (FRV-398): a line in that character's wait with the parts they left
-- with, t = when the server confirmed the mail. Its book is made when it has none yet (its first look starts it)
local function SendTo(r, to, key, n, parts, t)
    if n < EPS then return end
    local copper = 0
    for _, part in ipairs(parts) do copper = copper + part.cost end
    local book = Book(r, to, true)
    book.wait[#book.wait + 1] = WriteWait({ t = t, key = key, n = n, copper = copper, kind = "m", parts = parts })
    while #book.wait > WAIT_MAX do table_remove(book.wait, 1) end
end

-- An AH mail was read (scan/Ledger.lua, the invoice's fields: char, type, item name, player, units, money, ...):
--   * "buyer": a won auction. A commodity purchase was recorded when it was made, and its mail is skipped: one
--     whose units a waiting commodity purchase of the item still covers. Any other is a purchase of its own now
--   * "seller": units you posted have sold: they no longer come back, each origin gives its share
function FM.PoolMail(record)
    if type(record) ~= "table" then return end
    local r = FM.R()
    local char = FM.PlayerName()
    if record[1] ~= char then return end
    local book = Book(r, char, false)
    if not (book and book.t) then return end
    local key = type(record[3]) == "string" and KeyOfName(r, record[3])
    local qty, money = FM.Dec(record[5]) or 1, FM.Dec(record[6]) or 0
    if not key or qty <= 0 then return end
    if record[2] == "buyer" then
        -- (a purchase of more than 16 stacks comes as several mails, FRV-113: each of them is covered)
        for _, line in ipairs(book.wait) do
            local w = ReadWait(line)
            if w and w.key == key and w.kind == "c" and w.n >= qty - EPS then return end
        end
        FM.PoolBought(key, qty, money, "w")
    elseif record[2] == "seller" then
        local o = ReadOut(book.out[key])
        if o and o.n > EPS then
            local left = math_max(0, o.n - qty)
            Scale(o.parts, left / o.n)
            o.cost, o.n = o.cost * left / o.n, left
            book.out[key] = WriteOut(o)
        end
    end
end

---------------------------------------------------------------- the look

-- The windows units come through, the mailbox and a merchant: moved = your bags changed while it was open (or
-- within WINDOW_GRACE of its closing: a take arrives a moment after the click) since the last look. The look
-- itself comes 2 s after the last change, or after a fight, so what it sees is judged by where the change happened.
-- at = the second of the last such change, visit = counts the times it opened in this session
local function Window(show, close)
    local w = { open = false, moved = false, visit = 0 }
    FM.On(show, function()
        w.open = true
        w.visit = w.visit + 1
    end)
    FM.On(close, function()
        if w.open then w.closedAt = GetTime() end
        w.open = false
    end)
    return w
end
local mailbox = Window("MAIL_SHOW", "MAIL_CLOSED")
local merchant = Window("MERCHANT_SHOW", "MERCHANT_CLOSED")
FM.On("BAG_UPDATE_DELAYED", function()
    local now = GetTime()
    for _, w in ipairs({ mailbox, merchant }) do
        if w.open or (w.closedAt and now - w.closedAt < WINDOW_GRACE) then
            w.moved = true
            w.at = FM.Now()
        end
    end
end)

-- The settled look found your bags and bank unchanged (FM.CheckStock, trade/Sources.lua): the bag events since the
-- last look moved no unit (an item put into another slot, a stack split at the open mailbox or merchant), so they
-- explain no rise that comes later, somewhere else
function FM.PoolSettled()
    mailbox.moved, merchant.moved = false, false
end

-- What a unit nobody recorded costs (FM.UnrecordedUnit, trade/Crafts.lua): an item a vendor sells without limit at
-- the vendor's price ("v"), everything else looted at no cost ("l")
local function OtherUnit(key)
    local unit, src
    if FM.UnrecordedUnit then unit, src = FM.UnrecordedUnit(key) end
    if src == "v" and IsNumber(unit) then return unit, "v" end
    return 0, "l"
end

-- The first look of a character: the units it holds at the craft log's estimate, the purchases after its last look
-- into the mailbox waiting
local function Start(r, char, book, units, now)
    book.t, book.at = now, now
    for key, held in pairs(units) do
        local p = { n = 0, cost = 0, parts = {} }
        local lots = FM.HeldLots and FM.HeldLots(key, held) or {}
        for _, lot in ipairs(lots) do
            local qty, unit, src = lot[1], lot[2], lot[3]
            if qty > 0 then
                if (src == "b" or src == "c" or src == "v") and unit then
                    -- the lots do not keep their time: purchases merge into one bought part
                    In(p, src, 0, qty, unit, now)
                else
                    -- units nobody recorded of an item no vendor sells without limit (FM.HeldLots gives those of
                    -- one "v" at the vendor's price, above), and crafted units whose craft line had no price for a
                    -- material: held before the pool started, no cost known (FRV-423: not "looted", they may have
                    -- been bought)
                    In(p, "h", 0, qty, 0, now)
                end
            end
        end
        book.items[key] = Write(p)
    end
    local mailbox = type(r.mailbox) == "table" and r.mailbox[char]
    local mailT = type(mailbox) == "string" and FM.Unstamp(mailbox:match("^(%w*)|"))
    if mailT then
        for _, line in ipairs(type(r.buys) == "table" and r.buys or {}) do
            local t, key, qty, total, who = line:match("^(%d+),([^,]+),(%d+),(%d+),?([^,]*)$")
            if tonumber(t) and tonumber(t) > mailT and who == char then
                book.wait[#book.wait + 1] = string_format("%s,%s,%s,%s,c", t, key, qty, total)
            end
        end
    end
    local posts = type(r.posts) == "table" and r.posts or {}
    book.post = posts[#posts]
    return true
end

local lastUnits -- what the character held at the last look of this session (nil before the first)
-- key -> { n, cost, at, parts, visit } units that left at the last looks of this session, for BACK_SECONDS; visit =
-- the mailbox's visit when they left the bags at it (attached to a mail: FM.PoolSent takes them from here)
local gone = {}
-- key -> { n, at } units posted that no fall has taken yet (FRV-232). NewPosts moves its mark past a post line at the
-- look that finds it, and a look can come between the click on Post and the units leaving (two posts 2 s apart, one
-- post of several auctions made over more than a look): until 1.65 those units then left as "gone" and came back from
-- an unsold auction as looted units. They stay here for the next looks, POST_SECONDS at most, so units that leave
-- later without a post (used, vendored, mailed) are not taken for them. Session only
local posting = {}
-- { { key, n, at, to }, ... } units of mails to your other characters the server confirmed that no fall has taken yet
-- (FRV-398): a fall within SEND_SECONDS of the confirm gives their parts to that character. Session only
local sending = {}
-- key -> the second of a complete mailbox reading of this session that held at least all the units of the item's
-- waiting lines as old as it (FRV-397): the mail of those lines had arrived by then, so they need no ARRIVE_SECONDS
-- to end when they came and left unseen. Session only
local arrivedBy = {}

-- A complete mailbox reading of the logged-in character (scan/Worth.lua, after R.mailboxFull is set): t = its second,
-- held = { [item ID] = units in the mail }. Notes the items whose waiting lines it proves arrived (arrivedBy)
function FM.PoolMailRead(t, held)
    if not (IsNumber(t) and type(held) == "table") then return end
    local book = Book(FM.R(), FM.PlayerName(), false)
    if not (book and book.t) then return end
    local older = {}
    for _, line in ipairs(book.wait) do
        local w = ReadWait(line)
        if w and w.t <= t then older[w.key] = (older[w.key] or 0) + w.n end
    end
    for key, n in pairs(older) do
        local units = held[tonumber(key)]
        if IsNumber(units) and units + EPS >= n and t > (arrivedBy[key] or 0) then arrivedBy[key] = t end
    end
end

-- A mail to another character of yours was confirmed (FRV-398; scan/Characters.lua on MAIL_SEND_SUCCESS, never for
-- cash on delivery mail): items = { [item ID] = units }. What the units cost goes with them: units that already left
-- the bags at this visit of the mailbox (an item attached to the mail leaves the bags at once) give their parts to
-- that character now, the rest when a look sees them leave, within SEND_SECONDS. Nothing while this character's pool
-- has not started (what they cost is not known)
function FM.PoolSent(to, items)
    if type(to) ~= "string" or type(items) ~= "table" then return end
    local r = FM.R()
    local char = FM.PlayerName()
    if to == char then return end
    local book = Book(r, char, false)
    if not (book and book.t) then return end
    local now = FM.Now()
    for id, count in pairs(items) do
        local key = tostring(id)
        local n = IsNumber(count) and count or 0
        local g = gone[key]
        if n > EPS and g and g.n > EPS and g.visit and g.visit == mailbox.visit then
            local take = math_min(g.n, n)
            local f = take / g.n
            SendTo(r, to, key, take, Share(g.parts, f), now)
            Scale(g.parts, 1 - f)
            g.cost, g.n = g.cost * (1 - f), g.n - take
            n = n - take
        end
        if n > EPS then sending[#sending + 1] = { key = key, n = n, at = now, to = to } end
    end
    for i = #sending, 1, -1 do
        if sending[i].n < EPS or now - sending[i].at > SEND_SECONDS then table_remove(sending, i) end
    end
end

-- Sets the pools of the logged-in character against what it holds. Returns whether anything was looked at
function FM.PoolUpdate()
    local r = FM.R()
    if not (r and FM.StockUnits) then return false end
    local units = FM.StockUnits()
    -- bags that read empty: their containers may not be loaded yet (FRV-73), and every pool would empty
    if type(units) ~= "table" or next(units) == nil then return false end
    local char = FM.PlayerName()
    local now = FM.Now()
    if FM.loginAt and now - FM.loginAt < LOGIN_QUIET then return false end
    local book = Book(r, char, true)
    if not book.t then
        lastUnits = units
        mailbox.moved, merchant.moved = false, false -- what is held now is the start: no change is left to explain
        return Start(r, char, book, units, now)
    end
    Prune(book, now)
    -- the units posted since the last look join the ones no fall has taken yet; what is too old goes
    for key, n in pairs(NewPosts(r, char, book)) do
        local c = posting[key]
        if not c or now - c.at > POST_SECONDS then
            c = { n = 0 }
            posting[key] = c
        end
        c.n, c.at = c.n + n, now
    end
    for key, c in pairs(posting) do
        if c.n < EPS or now - c.at > POST_SECONDS then posting[key] = nil end
    end
    for i = #sending, 1, -1 do
        if sending[i].n < EPS or now - sending[i].at > SEND_SECONDS then table_remove(sending, i) end
    end
    -- where the bags changed since the last look. The first look of a session cannot know (mail collected right
    -- before a /reload or a logout): what waits may have arrived
    local atMail, atMerchant = mailbox.moved or lastUnits == nil, merchant.moved
    -- the last complete mailbox reading tells how many waiting units can have arrived (FRV-397). One older than a bag
    -- change at the mailbox since the last look may not have seen that take yet: this look goes without it
    local reading = FullReading(r, char)
    if reading and mailbox.moved and mailbox.at and reading.t < mailbox.at then reading = nil end
    local latest = reading and reading.t -- the waiting lines a rise may take: as old as the reading or older
    local unexplained = {} -- { key, pool, units } rises nothing recorded explains
    local keys = {}
    for key in pairs(book.items) do keys[key] = true end
    for key in pairs(units) do keys[key] = true end
    local pools = {}
    for key in pairs(keys) do
        local p = Read(book.items[key])
        local held = units[key] or 0
        local d = held - p.n
        if d > EPS then
            -- crafted units first: the craft log wrote their line before this look
            local crafted, cost = NewCrafts(r, char, book, key, now)
            if crafted > 0 then
                local take = math_min(crafted, d)
                if cost then
                    In(p, "c", now, take, cost / crafted, now)
                else
                    -- a material had no price at the craft (a line written before the pool started): no cost known,
                    -- like units nobody recorded
                    local unit, kind = OtherUnit(key)
                    In(p, kind, now, take, unit, now)
                end
                d = d - take
            end
            -- then, out of the mail, the purchases on their way, the oldest first: as many as the reading lets arrive
            -- (FRV-397), wherever the look runs; without a complete reading, a rise at the mailbox takes them
            local room = reading and CanHaveArrived(book, key, reading)
            if d > EPS and (room or atMail) then
                local got = TakeWaiting(book, key, room and math_min(d, room) or d, "buy", latest,
                    function(n, w) In(p, "b", w.t, n, w.copper / w.n, now) end)
                d = d - got
                if room then room = room - got end
            end
            -- then units back from the AH, with what they left with and their origins
            if d > EPS and atMail then
                local o = ReadOut(book.out[key])
                if o and o.n > EPS then
                    local take = math_min(o.n, d)
                    InParts(p, o.parts, take / o.n, now)
                    d = d - take
                    local left = o.n - take
                    Scale(o.parts, left / o.n)
                    o.cost, o.n = o.cost * left / o.n, left
                    book.out[key] = WriteOut(o)
                end
            end
            -- then units your other characters mailed (FRV-398), the oldest first, by the same rule as purchases, with
            -- the parts they left with
            if d > EPS and (room or atMail) then
                d = d - TakeWaiting(book, key, room and math_min(d, room) or d, "mail", latest,
                    function(_, w, share) InParts(p, w.parts, share, now) end)
            end
            -- then units that left a moment ago: the same ones, with what they left with
            local g = gone[key]
            if d > EPS and g and now - g.at <= BACK_SECONDS and g.n > EPS then
                local take = math_min(g.n, d)
                InParts(p, g.parts, take / g.n, now)
                d = d - take
                Scale(g.parts, (g.n - take) / g.n)
                g.cost, g.n = g.cost * (g.n - take) / g.n, g.n - take
            end
            if d > EPS then
                unexplained[#unexplained + 1] = { key = key, p = p, n = d,
                    new = lastUnits ~= nil and held > (lastUnits[key] or 0) }
            end
        elseif d < -EPS then
            -- units left: those you posted wait on the AH with what they cost, the rest is gone
            local out = -d
            local cost, taken = Out(p, out)
            local c = posting[key]
            local listed = math_min(out, c and c.n or 0)
            if c then c.n = c.n - listed end
            if listed > EPS then
                local o = ReadOut(book.out[key]) or { n = 0, cost = 0, parts = {} }
                Merge(o.parts, Share(taken, listed / out))
                o.n, o.cost, o.t = o.n + listed, o.cost + cost * listed / out, now
                book.out[key] = WriteOut(o)
            end
            -- units of a confirmed mail to another character of yours (FRV-398): their share of every part waits in
            -- that character's book
            local rest = out - listed
            for _, s in ipairs(sending) do
                if rest > EPS and s.key == key and s.n > EPS and now - s.at <= SEND_SECONDS then
                    local mailed = math_min(s.n, rest)
                    SendTo(r, s.to, key, mailed, Share(taken, mailed / out), s.at)
                    s.n, rest = s.n - mailed, rest - mailed
                end
            end
            -- the rest may be back in a moment. Units that left the bags at the open mailbox are kept through more
            -- falls at the same visit, however long ago they left: attached to a mail, they go with it when the
            -- server confirms it (FM.PoolSent)
            if rest > EPS then
                local g = gone[key]
                local visit = mailbox.moved and mailbox.visit or nil
                if not g or (now - g.at > BACK_SECONDS and not (visit and g.visit == visit)) then
                    g = { n = 0, cost = 0, parts = {} }
                    gone[key] = g
                end
                local f = rest / out
                Merge(g.parts, Share(taken, f))
                g.n, g.cost, g.at = g.n + rest, g.cost + cost * f, now
                g.visit = visit or g.visit
            end
        end
        pools[key] = p
    end
    -- what nothing recorded explains: bought from a vendor (what that merchant's list asks, else a vendor price
    -- ForeverMarket knows; your gold is no measure: it also pays repairs and AH purchases between two looks), else
    -- the rule for units nobody recorded (a vendor's price without limit, else looted at no cost)
    for _, u in ipairs(unexplained) do
        local unit, kind
        if atMerchant and u.new then
            unit = (FM.MerchantUnit and FM.MerchantUnit(u.key)) or (FM.VendorUnit and FM.VendorUnit(u.key, true)) or nil
            kind = unit and "v" or nil
        end
        if not unit then unit, kind = OtherUnit(u.key) end
        In(u.p, kind, now, u.n, unit, now)
    end
    -- units that arrived unseen (FRV-397): waiting units the reading says can have arrived but no rise took (they came
    -- and left between two looks: used or posted at once) enter at what they cost and leave again, so their line ends
    -- and the average moves as it would have. Only lines ARRIVE_SECONDS older than the reading, the mail of a newer
    -- one may still be on its way, or lines an earlier reading of this session saw in the mail (arrivedBy: units
    -- collected and used within a minute of their purchase)
    if reading then
        local waiting = {}
        for _, line in ipairs(book.wait) do
            local w = ReadWait(line)
            if w then waiting[w.key] = true end
        end
        for key in pairs(waiting) do
            local left = CanHaveArrived(book, key, reading)
            if left > EPS then
                local p = pools[key] or Read(book.items[key])
                pools[key] = p
                local upto = math_max(reading.t - ARRIVE_SECONDS, math_min(arrivedBy[key] or 0, reading.t))
                TakeWaiting(book, key, left, nil, upto, function(n, w, share)
                    if w.kind == "m" then InParts(p, w.parts, share, now) else In(p, "b", w.t, n, w.copper / w.n, now) end
                    Out(p, n)
                end)
            end
        end
    end
    for key, p in pairs(pools) do book.items[key] = Write(p) end
    book.at = now
    book.money = nil -- written by 1.62.0 to 1.62.3 (your gold at the last look), no longer used
    lastUnits = units
    mailbox.moved, merchant.moved = false, false
    return true
end

---------------------------------------------------------------- the one-time repair (FRV-395)

-- Once per realm bucket (r.poolRepair, from FM.R): until 1.104 looted units entered a pool at their AH price of that
-- moment. Every character's saved pools are mended: an l part's cost becomes 0 and the pool's cost falls by it. Nothing
-- else is rewritten: o parts, out lines and c parts stay (a c part made before keeps a material cost that may hold
-- looted materials at the AH price of then; a pool cannot be replayed). Returns how many pools changed, nil once marked
function FM.RepairPool(r)
    if type(r) ~= "table" or (type(r.poolRepair) == "number" and r.poolRepair >= POOL_REPAIR) then return nil end
    r.poolRepair = POOL_REPAIR
    local changed = 0
    for _, book in pairs(type(r.pool) == "table" and r.pool or {}) do
        local items = type(book) == "table" and type(book.items) == "table" and book.items or {}
        for key, text in pairs(items) do
            local p = Read(text)
            local mended = false
            for _, part in ipairs(p.parts) do
                if part.kind == "l" and part.cost > 0 then
                    p.cost = math_max(0, p.cost - part.cost)
                    part.cost = 0
                    mended = true
                end
            end
            if mended then
                items[key] = Write(p)
                changed = changed + 1
            end
        end
    end
    return changed
end

---------------------------------------------------------------- readers

-- Whether the logged-in character's pool has started
function FM.PoolActive()
    local r = FM.R()
    local book = r and Book(r, FM.PlayerName(), false)
    return book ~= nil and book.t ~= nil
end

-- The pool of an item of the logged-in character, nil without one: { n = units, cost, unit = the average, parts,
-- goldN = the units that cost gold (every part but l and h), gold = their copper, freeN = the units at no cost: looted
-- ones and those held before the pool started }
function FM.PoolOf(key)
    local r = FM.R()
    local book = r and Book(r, FM.PlayerName(), false)
    local text = book and book.t and book.items[key]
    if not text then return nil end
    local p = Read(text)
    if p.n < EPS then return nil end
    p.unit = p.cost / p.n
    p.goldN, p.gold, p.freeN = Gold(p.parts)
    return p
end

-- What the logged-in character's units on the AH of an item cost (book.out: the posts of the last 30 days, sold ones
-- until their mail is read), nil without any: { n = units, cost, unit = the average, parts, goldN, gold, freeN } at
-- what they left the pool with when they were posted (the Auctions tab's Profit, ui/Auctions.lua; the item tooltip's
-- "You have", trade/Cost.lua)
function FM.PoolPosted(key)
    local r = FM.R()
    local book = r and Book(r, FM.PlayerName(), false)
    local o = book and book.t and ReadOut(book.out[key])
    if not o or o.n < EPS then return nil end
    o.unit = o.cost / o.n
    o.goldN, o.gold, o.freeN = Gold(o.parts)
    return o
end

-- Whether your units of an item on the AH are crafts of yours (Picks' Crafting diversity, FRV-364): the out lines of
-- every character of the bucket (book.out: the units posted with the origins they left the pool with) hold at least
-- half a crafted unit (kind c). Where they cannot tell (no out line: posted by a character whose pool has not started,
-- or before the pool; or units "from earlier", o, which pools saved before 1.105 hold) the craft log decides: the item
-- counts when any of your characters crafted it in the last year (crafted = FM.CraftedKeys()). Units that came only
-- from the AH, a vendor or looting, or were held at the pool's start with no craft in the logs (b, v, l, h), never
-- count
function FM.PostedCrafted(key, crafted)
    local r = FM.R()
    local pools = r and type(r.pool) == "table" and r.pool or {}
    local made, unknown, seen = 0, 0, false
    for _, book in pairs(pools) do
        local o = type(book) == "table" and type(book.out) == "table" and ReadOut(book.out[key]) or nil
        if o and o.n >= EPS then
            seen = true
            for _, part in ipairs(o.parts) do
                if part.kind == "c" then
                    made = made + part.n
                elseif part.kind == "o" then
                    unknown = unknown + part.n
                end
            end
        end
    end
    if made >= 0.5 then return true end
    if seen and unknown < 0.5 then return false end
    crafted = crafted or (FM.CraftedKeys and FM.CraftedKeys()) or {}
    return crafted[key] == true
end

-- At login the first look runs once the bags are loaded (a later one follows every change of bags or bank)
FM.On("PLAYER_LOGIN", function()
    if C_Timer and C_Timer.After then
        C_Timer.After(15, function()
            if InCombatLockdown and InCombatLockdown() then return end
            local ok, err = pcall(FM.PoolUpdate)
            if not ok and geterrorhandler then geterrorhandler()(err) end
        end)
    end
end)

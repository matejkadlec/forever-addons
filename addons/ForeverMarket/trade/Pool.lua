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
--       - units from a vendor at the price you paid: only the purchases scan/Vendor.lua recorded (R.vendor lines of
--         kind b, FRV-469: the units that reached your bags after a click on a merchant's offer for gold), written
--         since the last look (FRV-492); a rise takes them right after crafted units. Until 1.140 a rise while a
--         merchant's window was open, or closed less than 2 s before, counted as bought there at what its list asked
--         (limited stock too), else at any vendor price ForeverMarket knew, so a quest's reward or a container opened
--         at a merchant read "from a vendor": a Black Lotus at 50g
--       - anything else (looted, skinned, gathered, a quest's reward, traded, mail from someone else, cash on delivery
--         mail): looted at no cost. Every unit enters: none waits for a price. Until 1.140 an item a vendor sells
--         without limit entered at the vendor's price here too; since every purchase from a vendor is recorded, a
--         unit no purchase line covers was not bought there (17 Roasted Quail looted read "from a vendor, 7s 58c")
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
--     recorded (FM.UnrecordedUnit): an item a vendor sells without limit from a vendor at the vendor's price (no log
--     tells where units held before the pool came from; this guess stays at the start only), everything else held
--     before the pool started (kind h, FRV-423: at no cost like looted units, but a new player's logs are empty, so
--     most of his inventory was "looted or gathered" until 1.112), and the purchases made after the last look into the
--     mailbox wait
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
--   crafts = { ["t:key"] = units }  craft lines whose units entered already; a day
--   vbuys  = { ["t:key"] = units }  units of this character's vendor purchase lines of that second a look has seen
--           (1.140.2, FRV-492: they entered then, or had left before it); kept while their lines are not older than
--           the last look }
-- r.poolRepair (FM.RepairPool, each step once per bucket):
--   1 (1.105, FRV-395): every l part's cost set to 0 and the pool's cost lowered by it
--   2 (1.140.2, FRV-492): the v parts no vendor purchase line explains are looted units at no cost
--   3 (1.224.0, FRV-929): out lines keep only the units that can still be on the AH or come back from it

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
local table_insert = table.insert
local table_sort = table.sort

local WAIT_DAYS = 30 -- a mail lives 30 days: a purchase older than that is no longer on its way
local WAIT_MAX = 300
local OUT_DAYS = 30
local CRAFT_SEEN = 86400 -- a craft line counts as new for a day
local WEEK = 7 * 86400 -- purchases older than this merge into one bought part
local RECENT_MAX = 6 -- bought parts kept apart at most; the oldest merge into one
local WINDOW_GRACE = 2 -- seconds after the mailbox closed that a bag change still counts as from it
local LOGIN_QUIET = 10 -- seconds after login without a look: the bags' containers may still be loading (FRV-73)
local BACK_SECONDS = 30 -- units that left and are back within this long are the same units (a bag read too early,
                        -- an item put into a mail or a trade and taken back, sold to a vendor and bought back)
local POST_SECONDS = 60 -- posted units count as posted for this long after the look that found their post line: the
                        -- line is written at the click on Post, the units leave when the server answers (FRV-232)
local POOL_REPAIR = 3 -- r.poolRepair: 1 the saved pools' looted parts mended to cost nothing (FRV-395), 2 their
                      -- vendor parts no purchase line explains made looted (FRV-492), 3 the out book's units that are
                      -- no longer on the AH taken out (FRV-929)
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
    for _, name in ipairs({ "items", "wait", "out", "crafts", "vbuys" }) do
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
-- seen craft lines after a day, the marks of vendor purchase lines older than the last look (no rise takes them)
local function Prune(book, now)
    for id in pairs(book.vbuys) do
        local t = tonumber(tostring(id):match("^(%d+):"))
        if not t or t < (book.at or 0) then book.vbuys[id] = nil end
    end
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
-- key -> units. The newest line becomes the mark: book.post, and book.postN for the posts at a neutral Auction House
-- (FRV-896)
local function NewPostsOf(posts, mark, char, book, found)
    for i = #posts, 1, -1 do
        local line = posts[i]
        if line == book[mark] then break end
        -- the line's auction ID is added a moment after it was written: the same post then
        if book[mark] and line:sub(1, #book[mark] + 1) == book[mark] .. "," then break end
        local f = FM.Split(line, ",")
        -- the mark is gone (the log dropped it): no post from before the last look counts
        local t = FM.Unstamp(f[1])
        if t and book.at and t < book.at - 120 then break end
        if f[2] == char and f[3] then found[f[3]] = (found[f[3]] or 0) + (FM.Dec(f[4]) or 1) end
    end
    book[mark] = posts[#posts]
end

local function EachPosts(r, fn)
    for i, ledger in ipairs(FM.Ledgers(r)) do
        fn(type(ledger.posts) == "table" and ledger.posts or {}, i == 1 and "post" or "postN")
    end
end

local function NewPosts(r, char, book)
    local found = {}
    EachPosts(r, function(posts, mark) NewPostsOf(posts, mark, char, book, found) end)
    return found
end

-- The units of an item this character crafted that have not entered its pool, with what they cost: the craft
-- lines of the last day whose units grew since they were last looked at, the oldest first, up to room units (the
-- rise of the bags). Returns units, copper (nil while a material had no price at the craft) and marks what it took
-- seen: a line's units beyond the rise stay new for the next look, as they do when the bags did not rise at all (a
-- product that arrives after the next craft closed its batch, whose line counts it already, FRV-507; until 1.142 the
-- whole line was marked and such a unit came in at no cost). A line of more units than its crafts can make (written
-- before 1.224.0, when units taken from the mail during a batch counted as made, FRV-905) gives only what they can: the
-- others are no crafted units, and each crafted one costs its share of the materials
local function NewCrafts(r, char, book, key, now, room)
    local fresh = {}
    local crafts = type(r.crafts) == "table" and r.crafts or {}
    for i = #crafts, 1, -1 do
        local c = FM.ParseCraft and FM.ParseCraft(crafts[i])
        if not c or c.t < now - CRAFT_SEEN or c.t < (book.t or 0) then break end
        if c.key == key and c.char == char and c.units > 0 then
            local id = c.t .. ":" .. key
            local most = c.units > c.crafts and c.crafts > 0 and FM.CraftMost and FM.CraftMost(c.spell)
            local made = most and math_min(c.units, c.crafts * most) or c.units
            local n = made - (book.crafts[id] or 0)
            if n > 0 then table_insert(fresh, 1, { id = id, c = c, n = n, made = made }) end
        end
    end
    local units, cost, priced = 0, 0, true
    for _, f in ipairs(fresh) do
        local take = math_min(f.n, room - units)
        if take <= 0 then break end
        units = units + take
        if f.c.total then cost = cost + f.c.total * take / f.made else priced = false end
        book.crafts[f.id] = (book.crafts[f.id] or 0) + take
    end
    return units, priced and cost or nil
end

-- This character's purchases from a vendor a look can take (FRV-492): the lines of kind b of scan/Vendor.lua
-- (R.vendor, oldest first, written when the units reached your bags) as new as the last look or newer, those of one
-- second and item together, less what the looks before saw of them (book.vbuys: a line of the last look's second is
-- in this window too). Returns key -> { { id, units, money, fresh }, ... } oldest first, and id -> the same entry. A
-- look sees every line it can take at its full units (FM.PoolUpdate marks them at its end): units it did not take
-- were used or left before it, so a line explains a rise only at the first look after it was written
local function NewVendorBuys(r, char, book)
    local list = type(r.vendor) == "table" and r.vendor or {}
    local since = math_max(book.t or 0, book.at or 0)
    local byKey, byId = {}, {}
    for i = #list, 1, -1 do
        local t = tonumber(tostring(list[i]):match("^(%d+),"))
        if not t or t < since then break end
        local e = FM.ParseVendorLine and FM.ParseVendorLine(list[i])
        if e and e.kind == "b" and e.who == char and e.qty > 0 then
            local id = e.t .. ":" .. e.key
            local s = byId[id]
            if not s then
                s = { id = id, units = 0, money = 0 }
                byId[id] = s
                byKey[e.key] = byKey[e.key] or {}
                table_insert(byKey[e.key], 1, s)
            end
            s.units, s.money = s.units + e.qty, s.money + e.money
        end
    end
    for _, s in pairs(byId) do s.fresh = s.units - (book.vbuys[s.id] or 0) end
    return byKey, byId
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

-- The key of the item an AH mail names (FM.MailKey: a variant's mail is its item's, FRV-929): the saved names, read again
-- when their number changed
local nameKeys, nameCount, nameRealm
local function KeyOfName(r, name)
    local names = type(r.names) == "table" and r.names or {}
    local count = 0
    for _ in pairs(names) do count = count + 1 end
    if nameRealm ~= r or nameCount ~= count then
        nameKeys, nameCount, nameRealm = FM.NameKeys(r), count, r
    end
    return FM.MailKey(nameKeys, name)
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

-- The window units come through, the mailbox: moved = your bags changed while it was open (or within WINDOW_GRACE of
-- its closing: a take arrives a moment after the click) since the last look. The look itself comes 2 s after the
-- last change, or after a fight, so what it sees is judged by where the change happened. at = the second of the last
-- such change, visit = counts the times it opened in this session. A merchant's window explains nothing since 1.140.2
-- (FRV-492): its purchases are recorded (scan/Vendor.lua, NewVendorBuys)
local mailbox = { open = false, moved = false, visit = 0 }
FM.On("MAIL_SHOW", function()
    mailbox.open = true
    mailbox.visit = mailbox.visit + 1
end)
FM.On("MAIL_CLOSED", function()
    if mailbox.open then mailbox.closedAt = GetTime() end
    mailbox.open = false
end)
FM.On("BAG_UPDATE_DELAYED", function()
    if mailbox.open or (mailbox.closedAt and GetTime() - mailbox.closedAt < WINDOW_GRACE) then
        mailbox.moved = true
        mailbox.at = FM.Now()
    end
end)

-- The settled look found your bags and bank unchanged (FM.CheckStock, trade/Sources.lua): the bag events since the
-- last look moved no unit (an item put into another slot, a stack split at the open mailbox), so they explain no rise
-- that comes later, somewhere else
function FM.PoolSettled()
    mailbox.moved = false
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
    EachPosts(r, function(posts, mark) book[mark] = posts[#posts] end)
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
        mailbox.moved = false -- what is held now is the start: no change is left to explain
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
    local atMail = mailbox.moved or lastUnits == nil
    -- the last complete mailbox reading tells how many waiting units can have arrived (FRV-397). One older than a bag
    -- change at the mailbox since the last look may not have seen that take yet: this look goes without it
    local reading = FullReading(r, char)
    if reading and mailbox.moved and mailbox.at and reading.t < mailbox.at then reading = nil end
    local latest = reading and reading.t -- the waiting lines a rise may take: as old as the reading or older
    local vendorBuys, vendorSeen = NewVendorBuys(r, char, book)
    local keys = {}
    for key in pairs(book.items) do keys[key] = true end
    for key in pairs(units) do keys[key] = true end
    local pools = {}
    for key in pairs(keys) do
        local p = Read(book.items[key])
        local held = units[key] or 0
        local d = held - p.n
        if d > EPS then
            -- crafted units first: the craft log wrote their line before this look (as many as the rise, FRV-507)
            local crafted, cost = NewCrafts(r, char, book, key, now, d)
            if crafted > 0 then
                local take = crafted
                if cost then
                    In(p, "c", now, take, cost / crafted, now)
                else
                    -- a material had no price at the craft (a line written before the pool started): no cost known,
                    -- like units nobody recorded
                    In(p, "l", now, take, 0, now)
                end
                d = d - take
            end
            -- then the purchases from a vendor (FRV-492): the lines scan/Vendor.lua wrote when their units reached
            -- your bags, the oldest first, at the price paid
            for _, s in ipairs(vendorBuys[key] or {}) do
                local take = math_min(s.fresh, d)
                if take > EPS then
                    In(p, "v", now, take, s.money / s.units, now)
                    s.fresh, d = s.fresh - take, d - take
                end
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
            -- what nothing recorded explains (looted, skinned, gathered, a quest's reward, a container opened, traded,
            -- mail from someone else): no cost, also at a merchant and for an item a vendor sells (FRV-492)
            if d > EPS then In(p, "l", now, d, 0, now) end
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
    -- every vendor purchase line this look could take is seen at its full units (NewVendorBuys)
    for id, s in pairs(vendorSeen) do book.vbuys[id] = s.units end
    book.at = now
    book.money = nil -- written by 1.62.0 to 1.62.3 (your gold at the last look), no longer used
    lastUnits = units
    mailbox.moved = false
    return true
end

---------------------------------------------------------------- the one-time repairs (FRV-395, FRV-492, FRV-929)

-- Step 1 (1.105, FRV-395): until 1.104 looted units entered a pool at their AH price of that moment. An l part's cost
-- becomes 0 and the pool's cost falls by it. Nothing else is rewritten: o parts, out lines and c parts stay (a c part
-- made before keeps a material cost that may hold looted materials at the AH price of then; a pool cannot be
-- replayed). Calls mark(book, key) for each pool it changed
local function MendLooted(r, mark)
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
                mark(book, key)
            end
        end
    end
end

-- Step 2 (1.140.2, FRV-492): until 1.140 a rise at a merchant's window entered as bought there (at what its list or
-- any vendor asked, limited stock too), and a rise of an item a vendor sells without limit as bought anywhere: a looted
-- Black Lotus read "from a vendor, 50g". Since 1.134 (FRV-469) every purchase from a vendor is recorded (R.vendor lines
-- of kind b), from the bucket's oldest R.vendor line on at the latest. A v part (of a pool or an out line) whose
-- newest unit came after that line keeps as many units as the recorded purchases of the item cover, at its own price:
-- first the character's own, then what the other characters' purchases leave (units mailed between your characters
-- keep their origin, FRV-398); the rest are looted units at no cost and the cost falls by them. A part whose newest
-- unit came before (or a bucket with no R.vendor line yet) is left as it was: no purchase was recorded then. A part's
-- units are shares of every unit that entered it, so this is the most that can be told without a replay. Characters
-- and items in name order, so a run always gives the same result. Calls mark(book, key) for each line it changed
local function MendVendor(r, mark)
    local log = type(r.vendor) == "table" and r.vendor or {}
    local first = log[1] and tonumber(tostring(log[1]):match("^(%d+),"))
    if not first then return end
    local bought = {} -- "char\1key" -> the units of the character's recorded purchases not yet given to a part
    for _, line in ipairs(log) do
        local e = FM.ParseVendorLine and FM.ParseVendorLine(line)
        if e and e.kind == "b" then
            local id = e.who .. "\1" .. e.key
            bought[id] = (bought[id] or 0) + e.qty
        end
    end
    -- every line with a v part as new as the log: the units held first, then those out on the AH, per character
    local lines = {}
    local chars = {}
    for char, book in pairs(type(r.pool) == "table" and r.pool or {}) do
        if type(book) == "table" and type(char) == "string" then chars[#chars + 1] = char end
    end
    table_sort(chars)
    for _, char in ipairs(chars) do
        local book = r.pool[char]
        for _, out in ipairs({ false, true }) do
            local list = out and book.out or book.items
            if type(list) == "table" then
                local keys = {}
                for key in pairs(list) do keys[#keys + 1] = key end
                table_sort(keys, function(x, y) return tostring(x) < tostring(y) end)
                for _, key in ipairs(keys) do
                    local p
                    if out then p = ReadOut(list[key]) else p = Read(list[key]) end
                    local parts = {}
                    for _, part in ipairs(p and p.parts or {}) do
                        if part.kind == "v" and part.n >= EPS and (part.t or 0) >= first then parts[#parts + 1] = part end
                    end
                    if parts[1] then
                        lines[#lines + 1] = { char = char, book = book, list = list, key = key, out = out, p = p,
                            parts = parts, covered = {} }
                    end
                end
            end
        end
    end
    -- the character's own purchases first
    for _, l in ipairs(lines) do
        local id = l.char .. "\1" .. l.key
        for i, part in ipairs(l.parts) do
            local take = math_min(part.n, bought[id] or 0)
            bought[id] = (bought[id] or 0) - take
            l.covered[i] = take
        end
    end
    -- then what all purchases of the item left, for units another character of yours mailed
    local spare = {} -- key -> units
    for id, n in pairs(bought) do
        local key = id:match("\1(.*)$")
        if key and n > 0 then spare[key] = (spare[key] or 0) + n end
    end
    for _, l in ipairs(lines) do
        local p, mended = l.p, false
        for i, part in ipairs(l.parts) do
            local take = math_min(part.n - l.covered[i], spare[l.key] or 0)
            if take > 0 then spare[l.key] = spare[l.key] - take end
            local covered = l.covered[i] + take
            local loot = part.n - covered
            if loot >= EPS then
                local cost = part.cost * loot / part.n
                part.n, part.cost = covered, part.cost - cost
                p.cost = math_max(0, p.cost - cost)
                Merge(p.parts, { { kind = "l", t = part.t, n = loot, cost = 0 } })
                mended = true
            end
        end
        if mended then
            l.list[l.key] = l.out and WriteOut(p) or Write(p)
            mark(l.book, l.key)
        end
    end
end

-- What the saved data proves of a character's units on the AH, for step 3. listed[key] = the units its newest lists of its
-- auctions hold (running, or sold with the mail not sent yet). most[key] = the units that can be out at most; nil when
-- nothing proves it: it takes a complete list at each Auction House it posts at and a complete mailbox reading. Besides
-- the listed units these can be out: those posted after the list was asked for, those of an auction that left the lists
-- without a sale and can have ended after the mailbox reading (its mail may still wait), those of a sale the lists saw
-- whose row is gone and whose mail can have come after the reading (FM.PoolMail takes them when it is read), and those
-- the reading held; less the sales whose mail was sent after the list and is read
local POST_HOURS = { [1] = 2, [2] = 8, [3] = 24 }
local CAME_BACK = { ocancel = true, ogone = true, osold = true } -- (an osold no list showed, "s", may have run out)
local SALE_MAIL = 2 * 3600 -- a sale's mail may go out this long after a list saw it, where its line does not say when
local function OnAuction(r, char, names, now)
    local listed, most = {}, {}
    local reading = FullReading(r, char)
    local complete = reading ~= nil
    local listT -- the time of the newest list
    local function Add(map, key, n) map[key] = (map[key] or 0) + n end
    for i, ledger in ipairs(FM.Ledgers(r)) do
        local owned = type(ledger.owned) == "table" and ledger.owned[char]
        local running, soldRows = {}, {} -- auction ID -> it runs in the list, the units of its sold rows there
        local ends = {} -- auction ID -> when its post runs out
        local asked
        if type(owned) == "table" and type(owned.list) == "string" and IsNumber(owned.t) then
            asked = IsNumber(owned.q) and owned.q > 0 and owned.q or owned.t
            listT = math_max(listT or 0, owned.t)
            -- a list that broke off or followed no request of this session (q 0) tells not of every auction
            if owned.full ~= 1 or owned.q == 0 then complete = false end
            for entry in owned.list:gmatch("[^,]+") do
                -- aid:key:qty:buyout:status:left, read from the end
                local f = FM.Split(entry, ":")
                local n = #f
                if n >= 6 then
                    local units = FM.Dec(f[n - 3]) or 1
                    if f[n - 1] == "s" then Add(soldRows, f[1], units) else running[f[1]] = true end
                    Add(listed, table_concat(f, ":", 2, n - 4), units)
                end
            end
        elseif i == 1 then
            complete = false
        end
        local posts = type(ledger.posts) == "table" and ledger.posts or {}
        for k = #posts, 1, -1 do
            local f = FM.Split(posts[k], ",")
            local t = FM.Unstamp(f[1])
            if not t or t < now - OUT_DAYS * 86400 then break end
            if f[2] == char and f[3] then
                if not asked then complete = false end
                local aid = f[8] or ""
                if aid ~= "" then ends[aid] = t + (POST_HOURS[tonumber(f[6]) or 3] or 24) * 3600 end
                if asked and t + 60 > asked and not (running[aid] or soldRows[aid]) then Add(most, f[3], FM.Dec(f[4]) or 1) end
            end
        end
        local sales = {} -- auction ID -> its item and the units of its sales whose mail can have come after the reading
        for _, line in ipairs(reading and type(ledger.events) == "table" and ledger.events or {}) do
            local f = FM.Split(line, ",")
            local kind = f[2] == char and f[4] and f[3]
            local sale = kind == "opart" or kind == "osold" and f[9] == "s"
            local t = (sale or CAME_BACK[kind]) and FM.Unstamp(f[1])
            local aid, units = f[7] or "", FM.Dec(f[5]) or 1
            if t and sale then
                if (FM.Unstamp(f[11]) or t + SALE_MAIL) + 60 > reading.t then
                    sales[aid] = sales[aid] or { key = f[4], n = 0 }
                    sales[aid].n = sales[aid].n + units
                end
            elseif t and t + 60 > reading.t and not running[aid] and (ends[aid] or t) + 60 > reading.t then
                Add(most, f[4], units)
            end
        end
        -- (the rows the list still shows sold are listed units already)
        for aid, sale in pairs(sales) do Add(most, sale.key, math_max(0, sale.n - (soldRows[aid] or 0))) end
    end
    if not complete then return listed, nil end
    for key, n in pairs(listed) do Add(most, key, n) end
    for key, n in pairs(reading.held) do Add(most, key, n) end
    for _, line in ipairs(type(r.invoices) == "table" and r.invoices or {}) do
        local f = FM.Split(line, ",")
        local sent = f[2] == char and f[3] == "seller" and FM.Unstamp(f[1])
        local key = sent and sent > listT + 120 and FM.MailKey(names, f[4])
        if key then Add(most, key, -(FM.Dec(f[6]) or 1)) end
    end
    return listed, most
end

-- Step 3 (1.224.0, FRV-929): until 1.223 the sale mail of gear with a random suffix ("Wild Leather Helmet of the Owl")
-- matched no item, so its units stayed in the out book for good, and units taken from the mail as crafted (FRV-905) left
-- their out line behind. An out line keeps at most the units that can be out (OnAuction). Where the saved data does not
-- prove that, the units of the variants' sale mails since the pool started go, down to what the newest list still holds.
-- The parts keep their shares. What such a unit cost when it came back or was bought at no cost stays: a pool cannot be
-- replayed. Calls mark(book, key) for each line it changed
local function MendOut(r, mark)
    local names = FM.NameKeys(r)
    local now = FM.Now()
    for char, book in pairs(type(r.pool) == "table" and r.pool or {}) do
        local out = type(book) == "table" and type(book.out) == "table" and book.out or {}
        if next(out) ~= nil then
            local listed, most = OnAuction(r, char, names, now)
            local sold = {} -- key -> the units of its variants' sale mails
            for _, line in ipairs(not most and type(r.invoices) == "table" and r.invoices or {}) do
                local f = FM.Split(line, ",")
                local sent = f[2] == char and f[3] == "seller" and f[4] and not names[f[4]] and FM.Unstamp(f[1])
                local key = sent and sent >= (book.t or 0) and FM.MailKey(names, f[4])
                if key then sold[key] = (sold[key] or 0) + (FM.Dec(f[6]) or 1) end
            end
            for key, text in pairs(out) do
                local o = ReadOut(text)
                local left = o and o.n or 0
                if most then
                    left = math_min(left, math_max(0, most[key] or 0))
                elseif sold[key] then
                    left = math_min(left, math_max(listed[key] or 0, left - sold[key]))
                end
                if o and o.n - left > EPS then
                    Scale(o.parts, left / o.n)
                    o.cost, o.n = o.cost * left / o.n, left
                    out[key] = WriteOut(o)
                    mark(book, key)
                end
            end
        end
    end
end

-- Once per realm bucket (r.poolRepair, from FM.R): the steps the bucket's mark has not had yet. Returns how many
-- pools changed (an item of a character's pool or out book counts once), nil once marked
function FM.RepairPool(r)
    if type(r) ~= "table" then return nil end
    local done = type(r.poolRepair) == "number" and r.poolRepair or 0
    if done >= POOL_REPAIR then return nil end
    r.poolRepair = POOL_REPAIR
    local changed, seen = 0, {}
    local function mark(book, key)
        seen[book] = seen[book] or {}
        if not seen[book][key] then
            seen[book][key] = true
            changed = changed + 1
        end
    end
    if done < 1 then MendLooted(r, mark) end
    if done < 2 then MendVendor(r, mark) end
    if done < 3 then MendOut(r, mark) end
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

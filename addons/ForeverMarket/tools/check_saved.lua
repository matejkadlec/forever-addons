-- Checks a COPY of ForeverMarket's saved data against what must always hold of it (FRV-930; the invariants that the bug
-- hunt of FRV-859 found worth keeping). Run it from the repository's root:
--   lua5.1 addons/ForeverMarket/tools/check_saved.lua <copy of ForeverMarket.lua> [--examples N]
-- One line per invariant: ok, KNOWN (only problems of an open bug, KNOWN below), PROBLEM (at least one that is not) or
-- REPORT (numbers to look at, never a problem), how much it checked, then the first examples.
-- Exit code: 0 no problem that is not known, 1 at least one, 2 the file or the arguments cannot be read.
-- It opens the one file it is given, for reading, and writes nothing. It never looks for the game's folder: copy
-- WTF/Account/<account>/SavedVariables/ForeverMarket.lua out of it first (a running game rewrites the file).
-- The AddOn's own functions run on a second copy in memory, through the tests' harness (tests/lib/harness.lua).
-- Days are the local days of this computer, as in the game: with another time zone than the player's set TZ.

package.path = "tests/lib/?.lua;" .. package.path

local Check = {}

-- Open bugs whose traces the saved data may hold. A problem that has the trace of one is counted under it and does not
-- fail the run. The fix of a bug takes its line out of here: from then on the same trace is a new problem
Check.KNOWN = {
    ["FRV-886"] = "the usual price reads the day three days ago only from the scans still in the 72 hours of records",
    ["FRV-889"] = "a new plan goes over its budget when a pick with your number shares a material with picks before it",
    ["FRV-916"] = "a full post log saves every 101st post without its auction ID",
    ["FRV-924"] = "a saved number above 2^32-1 reads back as 2^32-1 in the game",
}

local EPOCH = 1767225600
local DAY = 86400
local LIMIT32 = 4294967295 -- what the game reads for every larger base36 number (FRV-924)
local HOURS = { ["1"] = 2, ["2"] = 8, ["3"] = 24 } -- a post's duration index
local POSTS_FULL = 10000 -- FM.LIMITS.postsMax: from here on the post log drops its oldest lines
local REALM_NEUTRAL = "Neutral" -- FM.NEUTRAL_HOUSE: the bucket of the neutral Auction House

---------------------------------------------------------------- reading the saved lines

local function Dec(s)
    if s == nil or s == "" then return nil end
    return tonumber(s, 36)
end

-- base36 minutes -> epoch seconds
local function Unstamp(s)
    local minutes = Dec(s)
    return minutes and EPOCH + minutes * 60 or nil
end

local function Split(s, sep)
    local out, start = {}, 1
    if type(s) ~= "string" or s == "" then return out end
    while true do
        local at = string.find(s, sep, start, true)
        out[#out + 1] = string.sub(s, start, at and at - 1)
        if not at then return out end
        start = at + 1
    end
end

local function List(t) return type(t) == "table" and t or {} end

local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end

local function Keys(t)
    local keys = {}
    for k in pairs(List(t)) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end

local function Date(t) return t and os.date("%m-%d %H:%M", t) or "?" end

local function Money(c)
    if type(c) ~= "number" then return "?" end
    local sign = c < 0 and "-" or ""
    c = math.floor(math.abs(c) + 0.5)
    return string.format("%s%dg %02ds %02dc", sign, math.floor(c / 10000), math.floor(c / 100) % 100, c % 100)
end

-- A price the code can work with: a number above 0, not NaN and not infinite
local function IsPrice(x) return type(x) == "number" and x == x and x > 0 and x < math.huge end

---------------------------------------------------------------- one realm of the file

-- What the checks share: r = the realm's bucket as saved, neutral = the one of its neutral Auction House or nil,
-- posts, buys = their logs read, KeyOf(mail's name) = the item keys a name can mean (as FM.MailKey reads it, but every item
-- of that name)
local function Realm(db, key)
    local realm = { key = key, db = db, r = db.realms[key], name = key:match("^(.*)%-[^%-]*$") or key, faction = key:match("%-([^%-]*)$") }
    realm.neutral = db.realms[realm.name .. "-" .. REALM_NEUTRAL]
    local r = realm.r
    realm.names = List(r.names)

    realm.houses = { r }
    if type(realm.neutral) == "table" then realm.houses[2] = realm.neutral end

    realm.posts = {}
    for h, bucket in ipairs(realm.houses) do
        for i, line in ipairs(List(bucket.posts)) do
            local f = Split(line, ",")
            realm.posts[#realm.posts + 1] = { i = i, line = line, neutral = h == 2, t = Unstamp(f[1]), char = f[2], key = f[3], qty = Dec(f[4]) or 1,
                unit = Dec(f[5]) or 0, duration = f[6], hours = HOURS[f[6]] or 24, kind = f[7], aid = f[8] ~= "" and f[8] or nil,
                paid = Dec(f[9]), calc = Dec(f[10]) }
        end
    end

    realm.buys = {}
    for i, line in ipairs(List(r.buys)) do
        local t, item, qty, total, char = string.match(line, "^(%d+),([^,]+),(%d+),(%d+),?([^,]*)")
        if t then
            realm.buys[#realm.buys + 1] = { i = i, line = line, t = tonumber(t), key = item, qty = tonumber(qty), total = tonumber(total), char = char }
        end
    end

    -- the item an AH mail means: the exact name, else the longest stored name the mail's begins with (a gear variant,
    -- "Wild Leather Helmet of the Owl")
    local byName, longest = {}, {}
    for item, name in pairs(realm.names) do
        if type(name) == "string" then
            if not byName[name] then
                byName[name] = {}
                longest[#longest + 1] = name
            end
            table.insert(byName[name], tostring(item))
        end
    end
    table.sort(longest, function(a, b) return #a > #b end)
    local memo = {}
    function realm.KeyOf(name)
        if byName[name] then return byName[name] end
        local found = memo[name]
        if found == nil then
            found = false
            for _, stored in ipairs(longest) do
                if string.sub(name, 1, #stored + 1) == stored .. " " then
                    found = byName[stored]
                    break
                end
            end
            memo[name] = found
        end
        return found or {}
    end
    function realm.Name(item) return realm.names[tostring(item)] or ("item " .. tostring(item)) end
    return realm
end

-- Newest moment anything in the bucket was saved at: the clock the AddOn's functions get
local function SavedAt(realm)
    local r, newest = realm.r, 0
    local function See(t) if type(t) == "number" and t > newest then newest = t end end
    See(type(r.last) == "table" and r.last.t)
    for _, log in ipairs({ "posts", "events", "gold" }) do
        local list = List(r[log])
        See(Unstamp(string.match(tostring(list[#list] or ""), "^(%w+),")))
    end
    for _, log in ipairs({ "buys", "crafts", "vendor", "gather" }) do
        local list = List(r[log])
        See(tonumber(string.match(tostring(list[#list] or ""), "^(%d+),")))
    end
    for _, e in pairs(List(r.goldLast)) do See(type(e) == "table" and e.t) end
    for _, e in pairs(List(r.pool)) do See(type(e) == "table" and e.at) end
    return newest
end

-- The character seen last: the one the AddOn's functions run as
local function LastCharacter(r)
    local best, at
    for char, e in pairs(List(r.goldLast)) do
        local t = type(e) == "table" and tonumber(e.t) or 0
        if not at or t > at or (t == at and char < best) then best, at = char, t end
    end
    return best or Keys(r.chars)[1] or "Tester"
end

-- Every file of the .toc that is no window
local function AddonFiles()
    local files = {}
    for line in io.lines("addons/ForeverMarket/ForeverMarket.toc") do
        local file = line:match("^([%w_]+\\[%w_\\]+%.lua)%s*$")
        file = file and file:gsub("\\", "/")
        if file and (file:match("^core/") or file:match("^scan/") or file:match("^trade/")) and file ~= "core/SlashCommands.lua" then
            files[#files + 1] = file
        end
    end
    return files
end

-- The AddOn on db (changed in place, so always a copy) at the time t, logged in as the realm's last character
local function Session(realm, db, t)
    local H = require("harness")
    local char = LastCharacter(realm.r)
    local info = List(List(realm.r.charInfo)[char])
    local FM, env = H.LoadAddon("addons/ForeverMarket", AddonFiles(), function(env)
        env.GetRealmName = function() return realm.name end
        env.UnitFactionGroup = function() return realm.faction end
        env.UnitName = function() return char end
        env.UnitGUID = function() return info.guid end
        env.UnitLevel = function() return info.level or 1 end
        -- the client the data was saved by: another one empties what is kept per build (gearInfo)
        local version, build = string.match(tostring(List(db.gearInfo).build or ""), "^(.-)%.(%d+)$")
        env.GetBuildInfo = function() return version or "1.60.1", build or "0" end
        env.debugprofilestop = function() return 0 end
        env.C_Timer.NewTicker = function() return { Cancel = function() end } end
    end)
    env.clock = t
    env.ForeverMarketDB = db
    FM.InitializeSavedData()
    local r = FM.R()
    assert(r == db.realms[realm.key], "the AddOn opened another realm than " .. realm.key)
    return FM, env, r
end

---------------------------------------------------------------- the invariants

local CHECKS = {}
local function Add(name, fn) CHECKS[#CHECKS + 1] = { name = name, fn = fn } end

-- 1. Logs. { log, its time's field, base, exact doubles are an error }: equal mails (several equal auctions sold), equal
-- vendor lines (the same stack bought again within the second) and equal gold readings are real
local LOGS = { { "posts", 1, 36, true }, { "buys", 1, 10, true }, { "crafts", 1, 10, true }, { "gather", 1, 10, true },
    { "invoices", 11, 36 }, { "vendor", 1, 10 }, { "gold", 1, 36 } }

Add("Logs in time order, no line twice", function(realm, out)
    for _, bucket in ipairs(realm.houses) do
        for _, log in ipairs(LOGS) do
            local before, seen = nil, {}
            for i, line in ipairs(List(bucket[log[1]])) do
                out.n = out.n + 1
                local f = Split(line, ",")
                -- (an old mail without the minute it was read: the one it was sent)
                local t = tonumber(f[log[2]] or "", log[3]) or tonumber(f[1] or "", log[3])
                if not t then
                    out:Bad(string.format("%s #%d has no time: %s", log[1], i, tostring(line)))
                else
                    if before and t < before then out:Bad(string.format("%s #%d is older than the line before it: %s", log[1], i, line)) end
                    before = t
                end
                if log[4] and seen[line] then out:Bad(string.format("%s #%d is the same line as #%d: %s", log[1], i, seen[line], line)) end
                seen[line] = i
            end
        end
        -- the events: a mail's line (mexpired, mcancelled) has the time it was sent, the others are in order; an
        -- auction's end is written twice only when its post was several auctions of one ID
        local units = {}
        for _, p in ipairs(realm.posts) do if p.aid then units[p.aid] = p.qty end end
        local before, ends = nil, {}
        for i, line in ipairs(List(bucket.events)) do
            out.n = out.n + 1
            local f = Split(line, ",")
            local t, kind = Dec(f[1]), f[3] or ""
            if not t then
                out:Bad(string.format("events #%d has no time: %s", i, tostring(line)))
            elseif kind ~= "mexpired" and kind ~= "mcancelled" then
                if before and t < before then out:Bad(string.format("events #%d is older than the line before it: %s", i, line)) end
                before = t
            end
            if kind == "osold" or kind == "ocancel" or kind == "ogone" then
                ends[line] = (ends[line] or 0) + 1
                local most = units[f[7] or ""] or 1
                if ends[line] > 1 and ends[line] * (Dec(f[5]) or 1) > most then
                    out:Bad(string.format("events #%d: the same end of one auction again: %s", i, line))
                end
            end
        end
    end
end)

Add("Farm log: names and drops belong to a mob of the log", function(realm, out)
    local farm = List(realm.r.farm)
    local mobs = List(farm.mobs)
    for _, npc in ipairs(Keys(mobs)) do
        local mob = mobs[npc]
        out.n = out.n + 1
        if (tonumber(mob.l) or 0) == 0 and (next(List(mob.d)) ~= nil or (tonumber(mob.c) or 0) > 0) then
            out:Bad(string.format("%s (%s) has drops or coins and no looted corpse", tostring(mob.n), npc))
        end
    end
    for _, name in ipairs(Keys(farm.names)) do
        out.n = out.n + 1
        local mob = mobs[farm.names[name]]
        if not mob or mob.n ~= name then out:Bad(string.format("the name %s points at %s, no mob of that name", name, tostring(farm.names[name]))) end
    end
end)

-- The sale mails, each with the post it can be of: { mail fields, post or nil, near = a post of the item at another price }
local function SaleMails(realm)
    if realm.sales then return realm.sales end
    local byKey, first = {}, nil
    for _, p in ipairs(realm.posts) do
        byKey[p.key] = byKey[p.key] or {}
        table.insert(byKey[p.key], p)
        if p.t and (not first or p.t < first) then first = p.t end
    end
    -- mails of auctions from before the post log: a day at its start, a mail's whole life once the log dropped lines
    local from = first and first + (#List(realm.r.posts) >= POSTS_FULL and 33 * DAY or 26 * 3600)
    local sales = {}
    for i, line in ipairs(List(realm.r.invoices)) do
        local f = Split(line, ",")
        if f[3] == "seller" then
            local sale = { i = i, line = line, sent = Unstamp(f[1]) or 0, char = f[2], name = f[4], qty = Dec(f[6]) or 1, total = Dec(f[7]) or 0, cut = Dec(f[10]) or 0 }
            sale.judged = from and sale.sent >= from and sale.name ~= ""
            local unit = sale.total / math.max(1, sale.qty)
            for _, key in ipairs(realm.KeyOf(sale.name)) do
                for _, p in ipairs(byKey[key] or {}) do
                    -- an item's mail is sent within the hour after the sale, a commodity's has the minute it was read
                    local inTime = p.t and p.t <= sale.sent + 120
                        and (p.kind == "c" and p.t >= sale.sent - 33 * DAY or p.kind ~= "c" and p.t + p.hours * 3600 + 3720 >= sale.sent)
                    if inTime and math.abs(p.unit - unit) < 0.5 then
                        if p.char == sale.char then
                            sale.post = p
                            break
                        end
                        sale.other = p
                    end
                end
            end
            sales[#sales + 1] = sale
        end
    end
    realm.sales = sales
    return sales
end

-- 2. Sale mails, the AH's cut, the AH's words
Add("Every sale mail has a post of its own character", function(realm, out)
    for _, sale in ipairs(SaleMails(realm)) do
        if sale.judged then
            out.n = out.n + 1
            if not sale.post then
                out:Bad(string.format("mail #%d of %s, %s x%d for %s, sent %s: %s", sale.i, tostring(sale.char), sale.name, sale.qty, Money(sale.total), Date(sale.sent),
                    sale.other and ("only " .. tostring(sale.other.char) .. " posted it at that price") or "no post at that price in time"))
            end
        end
    end
end)

Add("The AH's cut is 5% on every sale mail (15% at a neutral one)", function(realm, out)
    for _, sale in ipairs(SaleMails(realm)) do
        out.n = out.n + 1
        local share = sale.post and sale.post.neutral and 0.15 or 0.05
        if math.abs(sale.cut - sale.total * share) > 1 then
            out:Bad(string.format("mail #%d, %s x%d for %s, sent %s: cut %s", sale.i, sale.name, sale.qty, Money(sale.total), Date(sale.sent), Money(sale.cut)))
        end
    end
end)

Add("Sold and expired notifications have their auction ID, posts once their log is full", function(realm, out)
    for _, bucket in ipairs(realm.houses) do
        for i, line in ipairs(List(bucket.events)) do
            local f = Split(line, ",")
            if f[3] == "nsold" or f[3] == "nexpired" then
                out.n = out.n + 1
                if (f[5] or "") == "" then out:Bad(string.format("events #%d: %s", i, line)) end
            end
        end
    end
    -- a post can miss its ID when the AH never told it (rare: a note), but not one after the other once the log is full
    -- and drops its oldest lines (FRV-916)
    local full, without = #List(realm.r.posts) >= POSTS_FULL, 0
    for _, p in ipairs(realm.posts) do
        if (p.paid or p.calc) and not p.aid then
            without = without + 1
            if full then out:Bad(string.format("posts #%d: %s", p.i, p.line), "FRV-916") end
        end
        if full then out.n = out.n + 1 end
    end
    if without > 0 and not full then out:Note(without .. " posts without an auction ID (the post log is not full yet)") end
end)

-- 3. Deposits
Add("Every paid deposit is what FM.Deposit says", function(realm, out, ctx)
    local FM, unknown = ctx.FM, 0
    for _, p in ipairs(realm.posts) do
        if p.paid then
            local rule = FM.Deposit(p.key, p.qty, tonumber(p.duration), p.kind, p.t)
            if rule then
                out.n = out.n + 1
                if rule ~= p.paid then
                    out:Bad(string.format("posts #%d, %s x%d for %dh, %s: paid %s, the rule says %s", p.i, realm.Name(p.key), p.qty, p.hours, Date(p.t), Money(p.paid), Money(rule)))
                end
            else
                unknown = unknown + 1
            end
        end
    end
    if unknown > 0 then out:Note(unknown .. " posts of items without a saved vendor price are not judged") end
end)

-- The auctions of a character's list as last read: { aid, key, qty, unit, sold, bucket's list }
local function Owned(snap)
    local rows = {}
    for _, entry in ipairs(Split(List(snap).list, ",")) do
        local f = Split(entry, ":")
        local n = #f
        if n >= 6 and f[1] ~= "" then
            rows[#rows + 1] = { aid = f[1], key = table.concat(f, ":", 2, n - 4), qty = Dec(f[n - 3]) or 1, unit = Dec(f[n - 2]) or 0, sold = f[n - 1] == "s" }
        end
    end
    return rows
end

-- 4. Stock
-- Units of an item by key in a mailbox reading "stamp|...|id:units[:...],..." (base36)
local function Mailbox(text)
    local units = {}
    for entry in string.gmatch(string.match(tostring(text or ""), "^%w*|%w*|(.*)$") or "", "[^,]+") do
        local id, n = entry:match("^(%w+):(%w+)")
        id, n = Dec(id), Dec(n)
        if id and n then units[tostring(id)] = (units[tostring(id)] or 0) + n end
    end
    return units
end

-- (the pools as loaded: a repair of this version has mended what an older one left, FM.RepairPool)
Add("Units \"on the AH\" have an auction or a mail on its way", function(realm, out, ctx)
    for _, char in ipairs(Keys(ctx.r.pool)) do
        local there, complete = {}, false
        local function See(key, n) if key then there[key] = (there[key] or 0) + n end end
        local visit = tonumber(List(realm.r.mailVisit)[char]) or 0
        local readAt = 0
        for _, bucket in ipairs(realm.houses) do
            local snap = List(List(bucket.owned)[char])
            for _, row in ipairs(Owned(snap)) do See(row.key, row.qty) end
            if snap.list then complete, readAt = true, math.max(readAt, tonumber(snap.q) or tonumber(snap.t) or 0) end
            -- ended since the mailbox was last open (a sale's mail comes an hour later): its mail is on its way
            for _, line in ipairs(List(bucket.events)) do
                local f = Split(line, ",")
                if f[2] == char and (f[3] == "osold" or f[3] == "opart" or f[3] == "ogone" or f[3] == "ocancel")
                    and (Unstamp(f[1]) or 0) >= visit - 3660 then
                    See(f[4], Dec(f[5]) or 1)
                end
            end
        end
        for key, n in pairs(Mailbox(List(realm.r.mailbox)[char])) do See(key, n) end
        for _, p in ipairs(realm.posts) do
            if p.char == char and p.t and p.t + 60 > readAt then See(p.key, p.qty) end
        end
        local book = List(ctx.r.pool[char])
        -- (a character whose auctions were never listed cannot be judged)
        for _, key in ipairs(complete and Keys(book.out) or {}) do
            out.n = out.n + 1
            local units, cost, t = string.match(tostring(book.out[key]), "^([%d%.]+)|([%d%.]+)|(%d+)")
            units = tonumber(units) or 0
            if units > (there[key] or 0) + 0.01 then
                out:Bad(string.format("%s: %g %s (cost %s) since %s, listed or on the way: %d", char, units, realm.Name(key), Money(tonumber(cost)),
                    Date(tonumber(t)), there[key] or 0))
            end
        end
    end
end)

Add("Stock lots add up and none is larger than its purchase", function(realm, out)
    local bought = {}
    for _, b in ipairs(realm.buys) do
        local id = b.key .. ":" .. b.t
        bought[id] = (bought[id] or 0) + b.qty
    end
    local used = {}
    for _, char in ipairs(Keys(realm.r.pool)) do
        local book = List(realm.r.pool[char])
        for _, part in ipairs({ "items", "out" }) do
            for _, key in ipairs(Keys(book[part])) do
                local text = tostring(book[part][key])
                local units, cost, lots = text:match("^([%d%.]+)|([%d%.]+)|(.*)$")
                if part == "out" and lots then lots = lots:match("^%d+|(.*)$") or "" end
                out.n = out.n + 1
                units, cost = tonumber(units), tonumber(cost)
                if not units then
                    out:Bad(string.format("%s, %s: %s cannot be read: %s", char, realm.Name(key), part, text))
                elseif lots ~= "" then
                    local n, copper = 0, 0
                    for kind, t, u, c in lots:gmatch("(%a):(%d+):([%d%.]+):([%d%.]+)") do
                        n, copper = n + tonumber(u), copper + tonumber(c)
                        if kind == "b" and bought[key .. ":" .. t] then
                            local id = key .. ":" .. t
                            used[id] = (used[id] or 0) + tonumber(u)
                            if used[id] > bought[id] + 0.01 then
                                out:Bad(string.format("%s: lots of %g %s from the purchase of %s, which was %d", char, used[id], realm.Name(key), Date(tonumber(t)), bought[id]))
                            end
                        end
                    end
                    if math.abs(n - units) > 0.01 or math.abs(copper - cost) > math.max(1, cost * 0.001) then
                        out:Bad(string.format("%s, %s: %g units for %s, its lots %g for %s", char, realm.Name(key), units, Money(cost), n, Money(copper)))
                    end
                end
            end
        end
    end
end)

-- 5. Auctions
Add("Every running auction has its post", function(realm, out)
    local byId = {}
    for _, p in ipairs(realm.posts) do if p.aid then byId[p.char .. ":" .. p.aid] = p end end
    for _, bucket in ipairs(realm.houses) do
        for _, char in ipairs(Keys(bucket.owned)) do
            local snap = List(bucket.owned[char])
            local bids = "," .. tostring(snap.bids or "") .. ","
            for _, row in ipairs(Owned(snap)) do
                if not row.sold then
                    out.n = out.n + 1
                    local p = byId[char .. ":" .. row.aid]
                    -- several single auctions of one post have an ID each: a post of the item at the price that still runs
                    for i = #realm.posts, 1, -1 do
                        if p then break end
                        local q = realm.posts[i]
                        if q.char == char and q.key == row.key and q.unit == row.unit and q.t and q.t <= (snap.t or 0) + 60
                            and q.t + q.hours * 3600 > (snap.t or 0) - 60 then
                            p = q
                        end
                    end
                    local text = string.format("%s: %s x%d at %s, auction %s", char, realm.Name(row.key), row.qty, Money(row.unit), row.aid)
                    if not p then
                        out:Bad(text .. " has no post")
                    elseif p.key ~= row.key or p.qty < row.qty or (p.unit ~= row.unit and not bids:find("," .. row.aid .. ",", 1, true)) then
                        out:Bad(text .. " is not what its post says: " .. p.line)
                    end
                end
            end
        end
    end
end)

-- 6. The sniper
-- Its purchase attempts (snipe.times lines "t,a,key,qty,price,expected,cap,unit,total,result,...")
local function Attempts(realm)
    local list = {}
    for _, line in ipairs(List(List(realm.r.snipe).times)) do
        local f = Split(line, ",")
        if f[2] == "a" then
            list[#list + 1] = { line = line, t = tonumber(f[1]) or 0, key = f[3], qty = tonumber(f[4]) or 0, price = tonumber(f[5]) or 0, cap = tonumber(f[7]),
                unit = tonumber(f[8]) or 0, total = tonumber(f[9]) or 0, bought = f[10] == "bought" }
        end
    end
    -- the purchase log's line of each: the same item, units and gold within 3 seconds
    local used = {}
    for _, a in ipairs(list) do
        if a.bought then
            for i, b in ipairs(realm.buys) do
                if not used[i] and b.key == a.key and b.qty == a.qty and b.total == a.total and math.abs(b.t - a.t) <= 3 then
                    used[i], a.buy = true, b
                    break
                end
            end
        end
    end
    return list, used
end

Add("Sniper: every purchase logged once, inside its limit and cap", function(realm, out)
    local list, used = Attempts(realm)
    local first = realm.buys[1] and realm.buys[1].t or math.huge
    for _, a in ipairs(list) do
        if a.bought then
            out.n = out.n + 1
            local text = string.format("%s x%d for %s, %s", realm.Name(a.key), a.qty, Money(a.total), Date(a.t))
            if not a.buy and a.t >= first then out:Bad(text .. ": no line in the purchase log") end
            for i, b in ipairs(realm.buys) do
                if a.buy and not used[i] and b.key == a.key and b.qty == a.qty and b.total == a.total and math.abs(b.t - a.t) <= 3 then
                    out:Bad(text .. ": twice in the purchase log")
                    break
                end
            end
            if a.unit > a.price or a.total > a.price * a.qty then out:Bad(string.format("%s: above its limit of %s", text, Money(a.price))) end
            -- (one price for every unit at or under the limit goes through above the cap, FRV-620)
            if a.cap and a.total > a.cap and a.total ~= a.unit * a.qty then out:Bad(string.format("%s: above its cap of %s", text, Money(a.cap))) end
        end
    end
end)

Add("Sniper: a day's budget equals the purchases of the day", function(realm, out)
    local list = Attempts(realm)
    local times = List(List(realm.r.snipe).times)
    local oldest = tonumber(string.match(tostring(times[1] or ""), "^(%d+)")) or math.huge
    for _, char in ipairs(Keys(List(realm.r.snipe).budget)) do
        local b = List(realm.r.snipe.budget[char])
        local reset = tonumber(b.reset) or 0
        local from = reset - DAY
        -- the timing log keeps its newest lines only: a day it no longer reaches is not judged
        if oldest <= from or (tonumber(b.day) or 0) == 0 then
            out.n = out.n + 1
            local sum, gold = 0, {}
            for _, a in ipairs(list) do
                if a.bought and a.t >= from and a.t < reset and (not a.buy or a.buy.char == char) then
                    sum = sum + a.total
                    gold[a.key] = (gold[a.key] or 0) + a.total
                end
            end
            if sum ~= (tonumber(b.day) or 0) then out:Bad(string.format("%s: %s counted for the day, its purchases are %s", char, Money(tonumber(b.day)), Money(sum))) end
            for _, key in ipairs(Keys(b.spent)) do
                if (gold[key] or 0) ~= b.spent[key] then
                    out:Bad(string.format("%s, %s: %s counted, its purchases are %s", char, realm.Name(key), Money(b.spent[key]), Money(gold[key] or 0)))
                end
            end
        else
            out:Note(char .. ": the timing log no longer reaches the budget's day")
        end
    end
end)

-- 7. The plan
Add("The saved plan's totals are its rows' and inside its budget", function(realm, out)
    for _, char in ipairs(Keys(realm.r.savedPlans)) do
        local plan = List(List(realm.r.savedPlans[char]).plan)
        if type(plan.picks) == "table" then
            out.n = out.n + 1
            local count, need, deposits, expected, own, yours, edited = 0, 0, 0, 0, 0, false, false
            for _, p in ipairs(plan.picks) do
                if not p.extra and not p.done then
                    local invest = p.frozen and tonumber(p.frozenNeed) or tonumber(p.invest) or 0
                    -- a frozen pick also buys again what its crafts took from another pick's units (FM.FrozenNeeds)
                    for _, b in ipairs(p.frozen and p.frozenNeed and List(p.buys) or {}) do
                        invest = invest + (tonumber(List(p.frozenSpent)[b.key]) or 0) * (tonumber(b.top) or 0)
                    end
                    count, need = count + 1, need + invest
                    deposits, expected = deposits + (tonumber(p.deposit) or 0), expected + (tonumber(p.expected) or 0)
                    if p.amountSet then yours = true elseif not p.frozen then own = own + invest end
                    edited = edited or (p.frozen and p.amountEdit)
                end
            end
            -- a unit one pick makes for another counts once (pickLinked, "maker>user:item=..."): then the rows are the most
            -- it can be; units a pick buys again (its "pick:item-N") are in no row: then only the deposits are judged
            local linked, again = plan.pickLinked ~= nil, false
            for part in string.gmatch(tostring(plan.pickLinked or ""), "%S+") do again = again or not part:find(">", 1, true) end
            local function Total(what, saved, sum, room)
                saved = tonumber(saved) or 0
                if saved > sum + room or (not linked and saved < sum - room) then
                    out:Bad(string.format("%s: %s %s, its rows %s", char, what, Money(saved), Money(sum)))
                end
            end
            if not again then Total("the gold needed", plan.pickNeed, need, count + 1) end
            Total("the deposits", plan.pickDeposits, deposits, count + 1)
            if not linked then Total("Expected", plan.pickExpected, expected, count + 1) end
            if tonumber(plan.pickPlan) ~= count then out:Bad(string.format("%s: %s picks in the plan, its rows %d", char, tostring(plan.pickPlan), count)) end
            -- what you froze and what you typed yourself may cost more than the budget; the plan's own picks may not
            local budget = tonumber(plan.pickBudget)
            if budget and own > 0.5 and (tonumber(plan.pickNeed) or 0) > budget + 1 and not edited then
                out:Bad(string.format("%s: the plan needs %s of a budget of %s", char, Money(tonumber(plan.pickNeed)), Money(budget)), yours and "FRV-889" or nil)
            end
        end
    end
end)

Add("Expected result: one line per character and day", function(realm, out)
    for _, char in ipairs(Keys(realm.r.expected)) do
        local seen, before = {}, nil
        for i, line in ipairs(List(realm.r.expected[char])) do
            out.n = out.n + 1
            local t = Unstamp(string.match(tostring(line), "^(%w+),"))
            local day = t and os.date("%Y-%m-%d", t)
            if not t then
                out:Bad(string.format("%s #%d has no time: %s", char, i, tostring(line)))
            else
                if seen[day] then out:Bad(string.format("%s: %s has the lines #%d and #%d", char, day, seen[day], i)) end
                if before and t < before then out:Bad(string.format("%s #%d is older than the line before it: %s", char, i, line)) end
                seen[day], before = i, t
            end
        end
    end
end)

-- 8. Prices
Add("Prices: none is 0 or not a number", function(realm, out, ctx)
    local FM, r, now = ctx.FM, ctx.r, ctx.now
    local today = FM.UsualDay(now)
    local at = type(r.last) == "table" and r.last.t or now
    for _, key in ipairs(Keys(r.items)) do
        out.n = out.n + 1
        local records = FM.DetailRecords(r.items[key])
        local function Judge(what, price)
            if price ~= nil and not IsPrice(price) then out:Bad(string.format("%s (%s): %s is %s", realm.Name(key), key, what, tostring(price))) end
        end
        for _, f in ipairs(records) do
            if (f[2] or "") ~= "" then Judge("a scan's lowest price", Dec(f[2]) or f[2]) end
        end
        local usual, recent, todays = FM.UsualPrice(key, now, records)
        Judge("the usual price", usual)
        Judge("the last 2 days' price", recent)
        Judge("today's price", todays)
        local days = FM.DayPrices(key, now)
        for _, price in pairs(days) do Judge("a day's price", price) end
        Judge("the weighted week", (FM.WeighDays(days, usual, today)))
        Judge("the material's reference price", (FM.MaterialRef(key, at)))
        local signals = FM.FlipSignals(key, at, nil, records)
        Judge("the 72 hours' price", signals and signals.u72)
        Judge("the 7 days' price", signals and signals.u7d)
    end
end)

Add("Prices: a day's lowest price is not above its mean", function(realm, out)
    for _, bucket in ipairs(realm.houses) do
        for _, key in ipairs(Keys(bucket.items)) do
            for roll in string.gmatch(tostring(List(bucket.items[key]).r or ""), "[^;]+") do
                out.n = out.n + 1
                local f = Split(roll, ",")
                -- { priced scans, lowest, sum } of all sellers, then of the others
                for _, at in ipairs({ 3, 11 }) do
                    local n, low, sum = Dec(f[at]) or 0, Dec(f[at + 1]), Dec(f[at + 2]) or 0
                    if n > 0 and low and low * n > sum + n then
                        out:Bad(string.format("%s (%s), day %s: %s", realm.Name(key), key, os.date("!%m-%d", EPOCH + (Dec(string.sub(f[1], 2)) or 0) * DAY), roll),
                            (low >= LIMIT32 or sum >= LIMIT32) and "FRV-924" or nil)
                    end
                end
            end
        end
    end
end)

Add("Prices: the usual price stays the same while no scan is added", function(realm, out, ctx)
    local FM, env, r, now = ctx.FM, ctx.env, ctx.r, ctx.now
    -- the last hour of the same local day: until then only the fold of the 72 hours moves (FM.PruneDetail)
    local later = now
    while FM.UsualDay(later + 3600) == FM.UsualDay(now) do later = later + 3600 end
    local laterMinutes = math.floor((later - EPOCH) / 60)
    for _, key in ipairs(Keys(r.items)) do
        local before = FM.UsualPrice(key, now)
        if before then
            out.n = out.n + 1
            local saved = r.items[key]
            local again = FM.UsualPrice(key, now)
            r.items[key] = Copy(saved)
            env.clock = later
            FM.PruneDetail(r.items[key], laterMinutes, key)
            local after = FM.UsualPrice(key, later)
            local folded = r.items[key].d ~= saved.d
            local moved = not after or math.abs(after - before) >= 0.5
            local daysAfter = moved and FM.DayPrices(key, later)
            env.clock = now
            r.items[key] = saved
            if again ~= before then
                out:Bad(string.format("%s (%s): %s, asked again %s", realm.Name(key), key, Money(before), Money(again)))
            elseif moved then
                -- the known bug: the day read from all its scans is the same, only the usual price's reading of it moved
                local same = folded
                for day, price in pairs(FM.DayPrices(key, now)) do
                    if not daysAfter[day] or math.abs(daysAfter[day] - price) >= 0.5 then same = false end
                end
                out:Bad(string.format("%s (%s): %s, at %s %s", realm.Name(key), key, Money(before), os.date("%H:%M", later), Money(after)), same and "FRV-886" or nil)
            end
        end
    end
end)

-- 9. Names
Add("The AddOn knows the item of every AH mail", function(realm, out, ctx)
    local keys = ctx.FM.NameKeys(ctx.r)
    for i, line in ipairs(List(realm.r.invoices)) do
        local name = Split(line, ",")[4] or ""
        if name ~= "" then
            out.n = out.n + 1
            if not ctx.FM.MailKey(keys, name) then out:Bad(string.format("mail #%d: %s", i, name)) end
        end
    end
end)

-- 10. Passes
Add("Every recorded pass had a cause the settings allow", function(realm, out, ctx)
    -- the records name no character and the settings of then are not saved: allowed = ticked today, account-wide or for
    -- any character
    local sets = { List(realm.db.settings) }
    for _, own in pairs(List(realm.r.settings)) do sets[#sets + 1] = List(own) end
    local trigger = {}
    for _, t in ipairs(ctx.FM.AUTO_TRIGGERS) do
        for _, why in ipairs(t.why) do trigger[why] = t.key end
    end
    local function Allowed(why)
        -- the opening, Refresh and the causes without a trigger always may
        if not trigger[why] then return ctx.FM.TIMING_WHY[why] ~= nil end
        for _, set in ipairs(sets) do
            if set[trigger[why]] == true then return true end
        end
        return false
    end
    for i, line in ipairs(List(realm.db.timings)) do
        local f = Split(line, ",")
        if f[1] == "pass" then
            out.n = out.n + 1
            for why in string.gmatch(f[4] or "", "[^+]+") do
                if not Allowed(why) then
                    out:Bad(string.format("timings #%d, %s: %s", i, Date(tonumber(f[2])), why))
                elseif trigger[why] and not string.find(f[5] or "", "a", 1, true) then
                    out:Bad(string.format("timings #%d, %s: %s while Auto-refresh was off", i, Date(tonumber(f[2])), why))
                end
            end
        end
    end
end)

-- 11. Loading
-- Every difference between two values as { path, was, now }
local function Diff(a, b, path, list)
    if type(a) == "table" and type(b) == "table" then
        for k, x in pairs(a) do Diff(x, b[k], path .. "." .. tostring(k), list) end
        for k, x in pairs(b) do if a[k] == nil then Diff(nil, x, path .. "." .. tostring(k), list) end end
    elseif a ~= b then
        list[#list + 1] = { path = path, was = a, now = b }
    end
    return list
end

local function Short(v)
    local s = tostring(v)
    return #s > 60 and string.sub(s, 1, 60) .. "..." or s
end

-- The marks of one-time repairs and migrations (r.buysRepair, db.version, ...): a load that raises one mends older data
local function Marks(db, realm)
    local marks = {}
    for _, bucket in ipairs({ db, db.realms[realm.key] }) do
        for k, v in pairs(bucket) do
            local name = tostring(k)
            if type(v) == "number" and (name:match("Repair$") or name:match("Fill$") or name:match("[vV]ersion$") or name == "autoTriggers") then
                marks[(bucket == db and "db." or "") .. name] = v
            end
        end
    end
    return marks
end

Add("Loading the data adds new settings only", function(realm, out, ctx)
    out.n = 2
    local raised = {}
    for name, mark in pairs(ctx.marksAfter) do
        if mark > (ctx.marksBefore[name] or 0) then raised[#raised + 1] = name end
    end
    table.sort(raised)
    if raised[1] then
        out:Note("saved by an older version, mended by this one: " .. table.concat(raised, ", ") .. "; only its second load is judged")
    else
        local added = {}
        for _, d in ipairs(ctx.first) do
            local setting = string.match(d.path, "^db%.settings%.([^%.]+)")
            if setting and d.was == nil then added[#added + 1] = setting else
                out:Bad(string.format("%s was %s, now %s", d.path, Short(d.was), Short(d.now)))
            end
        end
        table.sort(added)
        if added[1] then out:Note("new settings: " .. table.concat(added, ", ")) end
    end
    for _, d in ipairs(ctx.second) do out:Bad(string.format("a second load: %s was %s, now %s", d.path, Short(d.was), Short(d.now))) end
end)

Add("The login's clean-up 62 days ahead runs without an error", function(realm, out, ctx)
    local FM, env, r = Session(realm, Copy(realm.db), ctx.now + 62 * DAY)
    out.n = #Keys(r.items)
    local done
    local ok, err = pcall(function()
        FM.SweepItems(function(changed) done = changed or false end)
        env.FlushTimers()
    end)
    if not ok then out:Bad(tostring(err)) elseif not done then out:Bad("it did not run to its end") end
end)

-- 12. Gold: a report. Between two readings of a character's gold the logged purchases, won auctions, sale mails, deposits
-- and vendor trades should explain the change. What is not logged (repairs, quests, trades, the mail's postage) and
-- readings that carry an older amount (FRV-913) leave windows open, so it is never a problem
-- from: readings from here on (vendor trades are logged since 1.40: before the first one nothing would add up)
local function GoldWindows(realm, char, from)
    local r, reads, moves = realm.r, {}, {}
    local function Move(t, copper) moves[#moves + 1] = { t = t, c = copper } end
    local lines = {}
    for _, line in ipairs(List(r.gold)) do
        local f = Split(line, ",")
        local t, gold = Unstamp(f[1]), Dec(f[3])
        if f[2] == char and t and t >= from and gold and gold > 0 then
            reads[#reads + 1] = { t = t, g = gold }
            lines[#lines + 1] = reads[#reads]
        end
    end
    local bought = {}
    for _, b in ipairs(realm.buys) do
        if b.char == char then
            Move(b.t, -b.total)
            bought[b.key] = bought[b.key] or {}
            table.insert(bought[b.key], { t = b.t, left = b.qty })
        end
    end
    for _, line in ipairs(List(r.invoices)) do
        local f = Split(line, ",")
        if f[2] == char then
            local sent, qty, money = Unstamp(f[1]) or 0, Dec(f[6]) or 1, Dec(f[7]) or 0
            if f[3] == "seller" then
                Move((Unstamp(f[11]) or sent) + 30, money + (Dec(f[9]) or 0) - (Dec(f[10]) or 0))
            elseif f[3] == "buyer" then
                -- the mail of a logged purchase moved no more gold: one of exactly its units, else one with as many left
                local covered = false
                for _, exact in ipairs({ true, false }) do
                    for _, key in ipairs(realm.KeyOf(f[4] or "")) do
                        for _, b in ipairs(bought[key] or {}) do
                            if not covered and math.abs(b.t - sent) <= 300 and (exact and b.left == qty or not exact and b.left >= qty) then
                                b.left, covered = b.left - qty, true
                            end
                        end
                    end
                end
                if not covered then Move(sent + 30, -money) end
            end
        end
    end
    for _, p in ipairs(realm.posts) do
        if p.char == char and p.t then Move(p.t + 30, -(p.paid or p.calc or 0)) end
    end
    for _, line in ipairs(List(r.vendor)) do
        local f = Split(line, ",")
        if f[6] == char then Move(tonumber(f[1]) or 0, (f[2] == "s" and 1 or -1) * (tonumber(f[5]) or 0)) end
    end
    table.sort(moves, function(a, b) return a.t < b.t end)
    -- the readings of the stock's worth hold the gold too; one at logout may repeat the newest gold line although gold
    -- moved since (FRV-913): left out
    local stale = 0
    for _, line in ipairs(List(List(r.worth)[char])) do
        local f = Split(line, ",")
        local t, gold = Unstamp(f[1]), Dec(f[2])
        if t and t >= from and gold and gold > 0 then
            local last
            for _, e in ipairs(lines) do
                if e.t > t then break end
                last = e
            end
            local moved = 0
            if last and last.g == gold then
                for _, m in ipairs(moves) do
                    if m.t >= last.t and m.t < t + 60 then moved = moved + m.c end
                end
            end
            if moved ~= 0 then stale = stale + 1 else reads[#reads + 1] = { t = t, g = gold } end
        end
    end
    table.sort(reads, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.g < b.g end)
    local windows, at = {}, 1
    while moves[at] and reads[1] and moves[at].t < reads[1].t do at = at + 1 end
    for i = 2, #reads do
        local a, b = reads[i - 1], reads[i]
        local w = { from = a.t, to = b.t, rest = b.g - a.g, n = 0 }
        while moves[at] and moves[at].t < b.t + 60 do
            w.rest, w.n = w.rest - moves[at].c, w.n + 1
            at = at + 1
        end
        if w.n > 0 or w.rest ~= 0 then windows[#windows + 1] = w end
    end
    -- a movement in the minute of a reading may belong to either side: two neighbours that cancel are one window
    local joined = {}
    for _, w in ipairs(windows) do
        local p = joined[#joined]
        local both = p and p.rest + w.rest
        if p and p.rest ~= 0 and w.rest ~= 0 and math.abs(both) < math.min(math.abs(p.rest), math.abs(w.rest)) then
            p.to, p.rest, p.n = w.to, both, p.n + w.n
        else
            joined[#joined + 1] = w
        end
    end
    return joined, stale
end

Add("Gold readings explained by the logged movements", function(realm, out)
    out.report = true
    local from = tonumber(string.match(tostring(List(realm.r.vendor)[1] or ""), "^(%d+)"))
    if not from then return out:Note("no vendor trade is logged yet") end
    local chars = {}
    for _, line in ipairs(List(realm.r.gold)) do chars[Split(line, ",")[2] or ""] = true end
    for _, char in ipairs(Keys(chars)) do
        local windows, stale = GoldWindows(realm, char, from)
        local moved, exact, rest, worst = 0, 0, 0, nil
        for _, w in ipairs(windows) do
            if w.n > 0 then moved = moved + 1 end
            if w.n > 0 and w.rest == 0 then exact = exact + 1 end
            rest = rest + math.abs(w.rest)
            if not worst or math.abs(w.rest) > math.abs(worst.rest) then worst = w end
        end
        out.n = out.n + moved
        if worst then
            out:Note(string.format("%s: %d of %d windows with logged movements explained to the copper, %s not explained in all windows, the most %s (%s to %s); %d readings at an older amount left out (FRV-913)",
                char, exact, moved, Money(rest), Money(worst.rest), Date(worst.from), Date(worst.to), stale))
        end
    end
end)

---------------------------------------------------------------- running them

-- Every invariant on a saved data table (left as it is): a list of { realm, name, n, problems = { text, ... } (not
-- known), known = { [ticket] = { text, ... } }, notes, report }
function Check.Run(db)
    local results = {}
    for _, key in ipairs(Keys(List(db).realms)) do
        if type(db.realms[key]) == "table" and not string.match(key, "%-" .. REALM_NEUTRAL .. "$") then
            local realm = Realm(db, key)
            local now = SavedAt(realm) + 60
            -- the AddOn on a copy, loaded twice: what the first load and what the second one changed
            local copy = Copy(db)
            local ctx = { now = now, marksBefore = Marks(copy, realm) }
            Session(realm, copy, now)
            ctx.first, ctx.marksAfter = Diff(db, copy, "db", {}), Marks(copy, realm)
            local loaded = Copy(copy)
            ctx.FM, ctx.env, ctx.r = Session(realm, copy, now)
            ctx.second = Diff(loaded, copy, "db", {})
            for _, check in ipairs(CHECKS) do
                local out = { realm = key, name = check.name, n = 0, problems = {}, known = {}, notes = {} }
                function out:Bad(text, ticket)
                    local list = self.problems
                    if ticket and Check.KNOWN[ticket] then
                        list = self.known[ticket] or {}
                        self.known[ticket] = list
                    end
                    list[#list + 1] = text
                end
                function out:Note(text) self.notes[#self.notes + 1] = text end
                -- a check that stops is a problem of its own: the ones after it still run
                local ok, err = pcall(check.fn, realm, out, ctx)
                if not ok then out:Bad("the check stopped: " .. tostring(err)) end
                results[#results + 1] = out
            end
        end
    end
    return results
end

-- The results as text lines, and whether one has a problem that is not known
function Check.Report(results, examples)
    local lines, failed, realm = {}, false, nil
    local function Examples(list, indent)
        for i = 1, math.min(#list, examples) do lines[#lines + 1] = indent .. list[i] end
        if #list > examples then lines[#lines + 1] = indent .. "... " .. (#list - examples) .. " more" end
    end
    for _, out in ipairs(results) do
        if out.realm ~= realm then
            realm = out.realm
            lines[#lines + 1] = "== " .. realm
        end
        local tickets, known = Keys(out.known), 0
        for _, ticket in ipairs(tickets) do known = known + #out.known[ticket] end
        local word = out.report and "REPORT" or #out.problems > 0 and "PROBLEM" or known > 0 and "KNOWN" or "ok"
        if word == "PROBLEM" then failed = true end
        lines[#lines + 1] = string.format("%-8s%s: %d checked, %d problems%s", word, out.name, out.n, #out.problems + known,
            known > 0 and string.format(" (%d known, %d new)", known, #out.problems) or "")
        Examples(out.problems, "            ")
        for _, ticket in ipairs(tickets) do
            lines[#lines + 1] = string.format("          %s, %d: %s", ticket, #out.known[ticket], Check.KNOWN[ticket])
            Examples(out.known[ticket], "            ")
        end
        for _, note in ipairs(out.notes) do lines[#lines + 1] = "          " .. note end
    end
    return lines, failed
end

-- The saved data of a file: its chunk runs with no function at hand and only sets its variable
function Check.Read(path)
    local chunk, err = loadfile(path)
    if not chunk then return nil, err end
    local env = {}
    setfenv(chunk, env)
    local ok, why = pcall(chunk)
    if not ok then return nil, tostring(why) end
    if type(env.ForeverMarketDB) ~= "table" or type(env.ForeverMarketDB.realms) ~= "table" then return nil, path .. " holds no ForeverMarketDB with realms" end
    return env.ForeverMarketDB
end

function Check.Main(args)
    local path, examples = nil, 3
    local i = 1
    while args[i] do
        if args[i] == "--examples" then
            examples = tonumber(args[i + 1])
            i = i + 1
        elseif not path then
            path = args[i]
        else
            path = nil
            break
        end
        i = i + 1
    end
    if not path or not examples or examples < 0 then
        io.stderr:write("Usage, from the repository's root: lua5.1 addons/ForeverMarket/tools/check_saved.lua <copy of ForeverMarket.lua> [--examples N]\n")
        return 2
    end
    local db, err = Check.Read(path)
    if not db then
        io.stderr:write("Cannot read the saved data: " .. tostring(err) .. "\n")
        return 2
    end
    local lines, failed = Check.Report(Check.Run(db), examples)
    print(table.concat(lines, "\n"))
    return failed and 1 or 0
end

-- a test loads the file with "module" to call its parts
if ... == "module" then return Check end
os.exit(Check.Main(arg))

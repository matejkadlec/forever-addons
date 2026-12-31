local _, FM = ...

-- The logs behind what you hold, taken apart once per change of them (FRV-868): your posts, the mails of your sales and
-- returns, what the lists of your auctions saw change, and the list itself. A reading of what you hold (Now.lua, Auctions.lua)
-- and the check of your own gear (Gear.lua) ran through all of them each time, thousands of lines for the same answer
local WP = FM.WorthParts

local Dec = FM.Dec
local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_huge = math.huge
local math_min = math.min
local string_find = string.find
local table_concat = table.concat
local table_sort = table.sort

---------------------------------------------------------------- what a kept answer goes by

-- What it is made of, as a list of values: strings are compared, tables by which one they are. A place never holds nil
local function Same(a, b)
    if not a or #a ~= #b then return false end
    for i = 1, #b do
        if a[i] ~= b[i] then return false end
    end
    return true
end

-- A log in such a list: it only grows at its end and loses its oldest lines at its cap (FM.CapList), so its length, its
-- first and its last line tell a change. What rewrites a line between them raises a version, which Versions adds
local function AddLog(key, list)
    local n = type(list) == "table" and #list or 0
    key[#key + 1] = type(list) == "table" and list or false
    key[#key + 1] = n
    key[#key + 1] = n > 0 and list[1] or false
    key[#key + 1] = n > 0 and list[n] or false
end

--   * postsVersion: a post got its auction ID or its deposit (scan/Ledger.lua)
--   * listingsVersion: a line of the lists' changes was corrected (UndoCancel there)
--   * dataVersion: a repair, an import, deleted data
local function AddVersions(key)
    key[#key + 1] = FM.postsVersion or 0
    key[#key + 1] = FM.listingsVersion or 0
    key[#key + 1] = FM.dataVersion or 0
end

---------------------------------------------------------------- the names of items

-- The map of FM.NameKeys, made again only when a saved name came, changed or went. No version tells that, so the names are
-- compared with those it was made of: that costs a walk over them, no new table
local names = { version = 0 } -- { of = R.names, copy = its content, n, map, version }
local function Names(r)
    local list = type(r.names) == "table" and r.names or {}
    local same, copy = names.of == list, names.copy
    if same then
        local n = 0
        for key, name in pairs(list) do
            if copy[key] ~= name then
                same = false
                break
            end
            n = n + 1
        end
        same = same and n == names.n
    end
    if not same then
        local n = 0
        copy = {}
        for key, name in pairs(list) do
            copy[key] = name
            n = n + 1
        end
        names = { of = list, copy = copy, n = n, map = FM.NameKeys(r), version = names.version + 1 }
    end
    return names.map, names.version
end

-- The map for a reader of the logs (trade/Intake.lua, Cost.lua, Units.lua, PurchaseMail.lua): read only
function FM.KeptNameKeys(r)
    return (Names(r))
end

---------------------------------------------------------------- until when a reading stands

-- Time changes a reading too: an auction runs out, a post is older than what is looked at, a mail expires. Whoever goes by
-- the time names the moment his answer changes; a reading is kept until the first of them (FM.WorthNow)
local changes = math_huge
local function Until(t)
    if t < changes then changes = t end
end

-- The first moment named since the last call
local function FirstChange()
    local t = changes
    changes = math_huge
    return t
end

---------------------------------------------------------------- a character's auctions

local MOVES = { osold = true, opart = true, ocancel = true, ogone = true }

-- The character's posts, newest first, back to the first line older than since (their time falls out of the window as it
-- goes on). least = the oldest time of the lines from the log's end to the post: a reader stops where it is too old
local function Posts(r, char, since)
    local out, least = {}, math_huge
    for i = #(r.posts or {}), 1, -1 do
        local f = FM.Split(r.posts[i], ",")
        local t = FM.Unstamp(f[1])
        if not t or t < since then break end
        least = math_min(least, t)
        if f[2] == char and f[3] then
            local post = { t = t, key = f[3], qty = Dec(f[4]) or 1, unit = Dec(f[5]), duration = tonumber(f[6]),
                kind = f[7], aid = f[8], known = FM.PostDepositKnown and FM.PostDepositKnown(r, i) or nil, least = least }
            -- its auctions: an item post's units each, a commodity post's one
            post.auctions = (post.kind == "i" or post.kind == "b") and post.qty or 1
            out[#out + 1] = post
        end
    end
    return out
end

-- The mails you read of each item, oldest first: sales (invoices) and returns (expired, cancelled), key -> { { t = sent,
-- qty, sale, used }, ... }; and what the lists saw change (moves), in the log's order
local function MailsAndMoves(r, char)
    local nameKeys = Names(r)
    local mails, moves = {}, {}
    local function Mail(name, qty, t, sale)
        local key = FM.MailKey(nameKeys, name)
        if key and t then
            mails[key] = mails[key] or {}
            local list = mails[key]
            list[#list + 1] = { t = t, qty = qty, sale = sale, used = 0 }
        end
    end
    -- the logs hold every character's lines: only the ones that name this one are taken apart
    local named = "," .. char .. ","
    for _, line in ipairs(r.invoices or {}) do
        local f = string_find(line, named, 1, true) and FM.Split(line, ",")
        if f and f[2] == char and f[3] == "seller" and f[4] then Mail(f[4], Dec(f[6]) or 1, FM.Unstamp(f[1]), true) end
    end
    for _, line in ipairs(r.events or {}) do
        local f = string_find(line, named, 1, true) and FM.Split(line, ",") or {}
        local kind, t = f[3], FM.Unstamp(f[1])
        if f[2] == char and f[4] and t then
            if kind == "mexpired" or kind == "mcancelled" then
                local name, count = f[4]:match("^(.-) %((%d+)%)$")
                Mail(name or f[4], tonumber(count) or 1, t)
            elseif MOVES[kind] then
                -- shown: a sold row a list showed; nth and mail: which of its auction's rows, and its mail's time
                moves[#moves + 1] = { t = t, kind = kind, key = f[4], qty = Dec(f[5]) or 1, price = Dec(f[6]) or 0, aid = f[7],
                    prev = FM.Unstamp(f[8]), shown = f[9] == "s", nth = f[10] or "", mail = FM.Unstamp(f[11]) }
            end
        end
    end
    for _, list in pairs(mails) do table_sort(list, function(a, b) return a.t < b.t end) end
    return mails, moves
end

local kept = setmetatable({}, { __mode = "k" }) -- r or the neutral house's ledger -> [char] = { postsOf, posts, mailsOf, mails, moves }

-- What the logs say of the character's auctions: { posts, mails, moves } as above. A reading marks what it matched in them
-- (a post's taken and deposit, a mail's used): the marks of the one before are gone when it asks. since: no post before it
-- is needed, now nor later; now: the moment of the reading
function WP.AuctionLogs(r, char, since, now)
    local all = kept[r]
    if not all then
        all = {}
        kept[r] = all
    end
    local k = all[char]
    if not k then
        k = {}
        all[char] = k
    end
    -- the sale mails tell an older post's deposit (FM.PostDepositKnown)
    local of = {}
    AddLog(of, r.posts)
    AddLog(of, r.invoices)
    AddVersions(of)
    if not Same(k.postsOf, of) or now < k.at then k.posts, k.postsOf, k.at = Posts(r, char, since), of, now end
    of = { (select(2, Names(r))) }
    AddLog(of, r.invoices)
    local events = r.events
    AddLog(of, events)
    of[6] = 0 -- (which table the lines are in says nothing: the neutral house's are put together for each reader, FM.Ledgers)
    AddVersions(of)
    if not Same(k.mailsOf, of) then
        k.mails, k.moves = MailsAndMoves(r, char)
        k.mailsOf = of
    end
    for _, post in ipairs(k.posts) do post.taken, post.deposit = 0, nil end
    for _, list in pairs(k.mails) do
        if list.touched then
            list.touched = nil
            for _, m in ipairs(list) do m.used = 0 end
        end
    end
    return k
end

-- The rows of a saved list of your auctions (R.owned[char]): { rows = { { aid, key, qty, unit, status, left }, ... }, inList,
-- soldAid, runningAid }, read only. inList[auction ID] = it is in the list; soldAid, runningAid = the units of its sold
-- rows, and of its running row
local lists = setmetatable({}, { __mode = "k" }) -- the saved list -> { text, v, list }
function WP.OwnedRows(owned)
    local k = type(owned) == "table" and lists[owned]
    if k and k.text == owned.list and k.v == owned.v then return k.list end
    local out = { rows = {}, inList = {}, soldAid = {}, runningAid = {} }
    if not (type(owned) == "table" and type(owned.t) == "number" and type(owned.list) == "string") then return out end
    local soldAid, runningAid = out.soldAid, out.runningAid
    for entry in owned.list:gmatch("[^,]+") do
        local f = FM.Split(entry, ":")
        local n = #f
        if n >= 6 then
            -- aid:key:qty:buyout:status:left (read from the end)
            local aid, key = f[1], table_concat(f, ":", 2, n - 4)
            local qty, buyout, status, left = Dec(f[n - 3]) or 1, Dec(f[n - 2]) or 0, f[n - 1], Dec(f[n]) or 0
            out.inList[aid] = true
            -- a sold row holds the sale's total: lists since 1.38 (v = 2) store its price per unit, older ones the
            -- total itself (FRV-106: counted as the unit price it made a stack's money many times over); a stack
            -- sold in parts has a row per part, all with the auction's ID
            local unit = buyout
            if status == "s" and owned.v ~= 2 and qty > 1 then unit = buyout / qty end
            out.rows[#out.rows + 1] = { aid = aid, key = key, qty = qty, unit = unit, status = status, left = left }
            if status == "s" then
                soldAid[aid] = (soldAid[aid] or 0) + qty
            else
                runningAid[aid] = (runningAid[aid] or 0) + qty
            end
        end
    end
    lists[owned] = { text = owned.list, v = owned.v, list = out }
    return out
end

---------------------------------------------------------------- gear bought on the AH

-- Which lines of the purchase log and of the AH mails are of an item, so the gear check takes apart only those of what you
-- wear: buys[itemID] and mails[the mail's item name] = the lines' places, oldest first; byID[itemID] = the names that are
-- that item's own (a variant's, "... of the Owl", are none: the gear check asks by the name it reads on the item)
local lines
function WP.GearLines(r)
    local nameKeys, version = Names(r)
    local of = { r, version }
    AddLog(of, r.buys)
    AddLog(of, r.invoices)
    AddVersions(of)
    if lines and Same(lines.of, of) then return lines, nameKeys end
    lines = { of = of, buys = {}, mails = {}, byID = {} }
    local function Add(map, key, value)
        local list = map[key]
        if not list then
            list = {}
            map[key] = list
        end
        list[#list + 1] = value
        return #list == 1
    end
    for i, line in ipairs(type(r.buys) == "table" and r.buys or {}) do
        local key = line:match("^%d+,([^,]+),%d+,%d+,?[^,]*$")
        local id = key and FM.ItemIDFromKey(key)
        if id then Add(lines.buys, id, i) end
    end
    for i, line in ipairs(type(r.invoices) == "table" and r.invoices or {}) do
        local name = line:match("^[^,]*,[^,]*,[^,]*,([^,]*)")
        if name and Add(lines.mails, name, i) and nameKeys[name] then
            local id = FM.ItemIDFromKey(nameKeys[name])
            if id then Add(lines.byID, id, name) end
        end
    end
    return lines, nameKeys
end

-- Handed on to the files after this one
WP.Same, WP.AddLog, WP.AddVersions, WP.Names, WP.Until, WP.FirstChange = Same, AddLog, AddVersions, Names, Until, FirstChange

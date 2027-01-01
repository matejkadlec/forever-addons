local _, FM = ...

-- When you posted, to the second: how much of an item a character listed since a plan (FM.PostedSince), how many posts
-- came after it (FM.PostsSince). It came out of scan/Ledger.lua (FRV-893), whose post log it reads and whose RecordPost
-- tells it of each post (FM.ledger.NotePost).
-- The log's stamps are minutes, a plan is made at a second: of the posts of the plan's own minute only those after it
-- count. Also what takes a post the game blocked out of the log again (FM.PostNotSent, FRV-1326). A session keeps the second of each of its posts here, and the logout writes it behind the other fields of the
-- post's line, so the next session counts the same; until 1.245.1 the posts of that minute were lost at a /reload. A line
-- without its second (written before) may have come before the plan: in the plan's own minute it does not count

local Enc, Dec = FM.Enc, FM.Dec
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local table_remove = table.remove
local string_rep = string.rep
local ipairs = ipairs

local L = FM.ledger -- (scan/Ledger.lua)

local FIELDS_BEFORE = 10 -- the fields of a post line in front of its second (R.posts, scan/Ledger.lua)
local SECOND = "^" .. string_rep("[^,]*,", FIELDS_BEFORE) .. "(%w+)"

-- Your posts of this session, oldest first: { house, base = the line as it was written, minute = its stamp, second = the
-- seconds into it, char, key, qty = the line's fields }
local postedNow = {}

-- A post's line (its first seven fields) went into the log of the house it was made at
function L.NotePost(house, base)
    local stamp, char, key, qty = base:match("^([^,]*),([^,]*),([^,]*),([^,]*)")
    postedNow[#postedNow + 1] = { house = house, base = base, minute = Dec(stamp), char = char, key = key, qty = qty,
        second = math_max(0, FM.Now() - FM.Unstamp(stamp)) }
end

-- The newest post of the log (its table of scan/Ledger.lua), nil without one this session
function FM.PostLogged()
    return L.newest
end

-- The game blocked the call of a post, and the log's hook on it ran all the same (FRV-1326): p (FM.PostLogged) leaves the
-- log, with all that waits for it: its auction ID (the next "created" is another post's), its deposit and its second. Only
-- for a block the client told of: a post that is merely not answered may still be made
function FM.PostNotSent(p)
    if not p or p.undone then return end
    p.undone, p.calc, p.paid = true, nil, nil
    local posts = FM.InHouse(p.house, FM.R).posts
    local i = L.PostLine(posts, p)
    if p == L.newest then
        FM.ClosePost() -- (it has nothing to write any more, and takes no more gold)
        for _ = 1, math_min(p.waits, #L.goldWaits, 200) do table_remove(L.goldWaits) end
    end
    for n = #L.pendingPosts, 1, -1 do
        local e = L.pendingPosts[n]
        if e == p then
            table_remove(L.pendingPosts, n)
        elseif i and e.index > i and e.house == p.house then
            e.index = e.index - 1
        end
    end
    for n = #postedNow, 1, -1 do
        if postedNow[n].base == p.base and postedNow[n].house == p.house then
            table_remove(postedNow, n)
            break
        end
    end
    if not i then return end
    table_remove(posts, i)
    FM.postsVersion = (FM.postsVersion or 0) + 1
    FM.listingsVersion = (FM.listingsVersion or 0) + 1
    if FM.DataMoved then FM.DataMoved("post") end
    if FM.AuctionsChanged then FM.AuctionsChanged() end
end

-- Calls fn(char, key, qty, ledger) for each post made at `since` (time()) or later, at any Auction House (FRV-896); no
-- ledger: a post of this session in the minute of `since`, whose line has no second yet
local function EachSince(since, fn)
    local from = math_floor((since - FM.EPOCH) / 60)
    local second = since - FM.EPOCH - from * 60
    for _, p in ipairs(postedNow) do
        if p.minute == from and p.second >= second then fn(p.char, p.key, p.qty) end
    end
    for _, ledger in ipairs(FM.Ledgers(FM.R())) do
        local posts = ledger.posts or {}
        for i = #posts, 1, -1 do
            local stamp, char, key, qty = posts[i]:match("^([^,]*),([^,]*),([^,]*),([^,]*)")
            local minute = stamp and Dec(stamp)
            if minute and minute < from then break end
            if minute and (minute > from or (Dec(posts[i]:match(SECOND)) or -1) >= second) then fn(char, key, qty, ledger) end
        end
    end
end

-- The units of an item a character listed since `since` (time()): a Stock pick's progress (FRV-626)
function FM.PostedSince(key, since, char)
    char = char or FM.PlayerName()
    local n = 0
    EachSince(since, function(who, k, qty)
        if k == key and who == char then n = n + (Dec(qty) or 0) end
    end)
    return n
end

-- How many posts your characters made since `since`
function FM.PostsSince(since)
    local n = 0
    EachSince(since, function(who, _, _, ledger)
        if not ledger or FM.LedgerHas(ledger, who) then n = n + 1 end
    end)
    return n
end

-- The logout writes the seconds, after scan/Ledger.lua's own handler, which settles the last deposit: nothing else comes
-- to these lines any more. The fields a line lacks (no auction ID, nothing known of its deposit) stay empty. The newest
-- post first and each from the line before the last one found, so equal posts of a minute get one each, and a log that
-- was capped since moves none
FM.On("PLAYER_LOGOUT", function()
    local at = {} -- a house's log -> the line to look at next
    for n = #postedNow, 1, -1 do
        local p = postedNow[n]
        local posts = FM.InHouse(p.house, FM.R).posts
        local i = at[posts] or #posts
        while i > 0 and (posts[i] .. ","):sub(1, #p.base + 1) ~= p.base .. "," do i = i - 1 end
        if i > 0 then
            at[posts] = i - 1
            local _, commas = posts[i]:gsub(",", "")
            if commas < FIELDS_BEFORE then posts[i] = posts[i] .. string_rep(",", FIELDS_BEFORE - commas) .. Enc(p.second) end
        end
    end
    postedNow = {}
end)

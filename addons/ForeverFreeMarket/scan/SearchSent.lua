local _, FM = ...

-- When a search went out, for the answer it brings (FRV-1040). An answer comes a moment after its search and is read after
-- its event: what you bought, posted or cancelled in between is not in it. So every list carries the time its search was
-- sent, as "checked" on screen and in every "is it newer than ...":
--   * GetTime() of the send (entry.sent, entry.bonusSent[bonus] of a variant searched alone) tells to the frame whether a
--     list is newer than a purchase, a post or a cancel (FM.AnswerSent)
--   * FM.Now() of the send (entry.t, entry.bonusAt[bonus]) is the age on screen and what a snapshot's time is held against
--     (FM.SearchTime)
-- Also which items' lists are from before something you did to them (FM.ListingsTouched, FM.ListingsOld): Buying and Selling
-- draw such a list pale and ask for a new one.
-- And what the results events of one search brought (FRV-1223; seen in game: one to three of them, up to a second apart): how
-- many came, whether the answer was complete at the first, and whether a later one tells anything new.
-- Loaded before scan/Search.lua, which hooks the searches and stores the answers.

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local table_concat = table.concat
local table_remove = table.remove

local ASKED_WAIT = 10  -- a search answered within this long is that search's answer
local ASKED_MAX = 20   -- the searches of one item kept without an answer
local AGAIN_WAIT = 10  -- seconds between two searches of an item whose list is from before what you did to it ...
local AGAIN_MAX = 3    -- ... and how many of them at most: then only you ask
local READ_KEPT = 60   -- seconds a search's readings wait for its line of R.searchLog

-- stamps[GetTime() of a send] = FM.Now() then, of this AH visit; asks[itemID] = the searches without an answer yet, oldest
-- first, each { at = GetTime(), sig = its key }; newest = the last of them, { list, ask }; came[KeySig] = that key's newest
-- answer: { at = when its search went out, events = its results events so far, whole = complete at the first of them (nil: the
-- client did not say), rows = its complete list as read last (FM.SearchRepeats), log, base, line = its line of R.searchLog
-- without and with what follows it, read = its readings (FM.SearchLogLine) }
local stamps, asks, newest, came = {}, {}, nil, {}
-- what the client had loaded at the last searches, oldest first: { at = GetTime() of the send, text }
local reads = {}
-- touched[key] = { at = GetTime() of what you did last to the item's listings, why = "purchase", "post" or "cancel", n = the
-- searches FM.TouchedDue let go since, askedAt = when the last one went }
local touched = {}

function FM.SearchKeySig(itemKey)
    return tostring(itemKey.itemID) .. ":" .. tostring(itemKey.itemLevel or 0) .. ":" .. tostring(itemKey.itemSuffix or 0)
end
local KeySig = FM.SearchKeySig

-- A search goes out now: its GetTime(), whose FM.Now() is kept
function FM.SearchStamp()
    local now = GetTime()
    stamps[now] = stamps[now] or FM.Now()
    return now
end

-- A search of the item is about to go out (itemKey: of this key, nil the plain one): what the client has loaded now is kept
-- for its line (FRV-1266). Returns GetTime()
function FM.SearchGoes(key, itemKey)
    local now = GetTime()
    while reads[1] and now - reads[1].at >= READ_KEPT do table_remove(reads, 1) end
    if FM.SearchReadings then reads[#reads + 1] = { at = now, text = FM.SearchReadings(FM.ItemIDFromKey(key), itemKey) } end
    return now
end

local function ReadAt(sentAt)
    for i = #reads, 1, -1 do
        if reads[i].at == sentAt then return reads[i].text end
    end
    return ",,"
end

-- The FM.Now() of a send (GetTime); nil: not known, so now
function FM.SearchTime(sent)
    if type(sent) ~= "number" then return FM.Now() end
    return stamps[sent] or FM.Now() - (GetTime() - sent)
end

-- A search of an item key (or { itemID = id }) went out
function FM.SearchAsked(itemKey)
    local list = asks[itemKey.itemID] or {}
    asks[itemKey.itemID] = list
    local ask = { at = FM.SearchStamp(), sig = KeySig(itemKey) }
    list[#list + 1] = ask
    newest = { list = list, ask = ask }
    while #list > ASKED_MAX do table_remove(list, 1) end
end

-- A line of R.searchLog with what its search's results events told so far
local function WithEvents(c)
    c.line = c.base .. "," .. c.events .. "," .. (c.whole == nil and "" or c.whole and "1" or "0") .. "," .. c.read
    return c.line
end

-- The line of the search that went out at sentAt as R.searchLog (log) keeps it: base, how many results events came and
-- whether the answer was complete at the first (1 or 0), both empty without an answer; an event after this is counted too. Then
-- what the client had loaded as it went out (FM.SearchReadings): the item's data, its item key's, the updates of the full list
function FM.SearchLogLine(log, sentAt, base)
    for _, c in pairs(came) do
        if c.at == sentAt then
            c.log, c.base, c.read = log, base, ReadAt(sentAt)
            return WithEvents(c)
        end
    end
    return base .. ",,," .. ReadAt(sentAt)
end

-- A results event came in (whole: the client holds the complete answer now). The answers come in the order of their searches,
-- and none names its own: the oldest search of its key that still waits (else of the item: the AH may name another item level)
-- was its search. One that waits longer than ASKED_WAIT got none, unless it is the only one. An event nobody asked for (a later
-- one of the same answer, Blizzard's list changed by itself) is as old as the one before it
function FM.SearchAnswerCame(itemKey, whole)
    local list, sig = asks[itemKey.itemID] or {}, KeySig(itemKey)
    while #list > 1 and GetTime() - list[1].at >= ASKED_WAIT do table_remove(list, 1) end
    local at = list[1] and 1 or nil
    for i = #list, 1, -1 do
        if list[i].sig == sig then at = i end
    end
    local c = came[sig]
    if at then
        came[sig] = { at = table_remove(list, at).at, events = 1, whole = whole }
    elseif c then
        c.events = c.events + 1
        for i = c.log and #c.log or 0, 1, -1 do
            if c.log[i] == c.line then
                c.log[i] = WithEvents(c)
                break
            end
        end
    end
end

-- When the search of the newest answer of an item key (or { itemID = id }) went out (GetTime), nil when nobody saw it
function FM.SearchSentAt(itemKey)
    local c = came[KeySig(itemKey)]
    return c and c.at
end

-- The parts of a listing that make a list another one: its auction, units, price, whose it is, and gear's "of the ..."
local PARTS = { "aid", "auctionID", "ownID", "qty", "buyout", "minBid", "myBid", "othersQty", "own", "bonus" }

local function RowsText(rows)
    local out = {}
    for _, row in ipairs(rows) do
        for _, part in ipairs(PARTS) do
            local v = row[part]
            if FM.IsSecret(v) then return nil end
            out[#out + 1] = tostring(v)
        end
        out[#out + 1] = tostring(row.owner == "@")
    end
    return table_concat(out, ":")
end

-- An answer's list is read (rows: every listing of it, nil when it is not complete or a row did not tell its price): whether
-- the same search brought these very rows before, so there is nothing to save or draw
function FM.SearchRepeats(itemKey, rows)
    local c = came[KeySig(itemKey)]
    if not c then return false end
    local before = c.rows
    c.rows = rows and RowsText(rows) or nil
    return before ~= nil and before == c.rows
end

-- No answer of the last search that went out comes: the client ignored it (scan/SearchTaken.lua) or dropped it
function FM.SearchNotSent()
    if not newest then return end
    local list = newest.list
    if list[#list] == newest.ask then list[#list] = nil end
    newest = nil
end

-- The client dropped the last message it was given: was that a search?
FM.On("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
    if FM.AHTrafficLast and FM.AHTrafficLast() == "search" then FM.SearchNotSent() end
end)

local function Forget() stamps, asks, newest, came, reads = {}, {}, nil, {}, {} end
FM.On("AUCTION_HOUSE_SHOW", Forget)
FM.On("AUCTION_HOUSE_CLOSED", function() asks, newest, came = {}, nil, {} end) -- (an answer read a moment ago is still timed)

---------------------------------------------------------------- lists from before what you did

-- The units of a list of purchases ({ { at = GetTime() of its end, n = units }, ... }) that a list asked for at sent does not
-- know of (nil: not known, all of them)
function FM.BoughtAfter(list, sent)
    local n = 0
    for _, b in ipairs(list or {}) do
        if not sent or sent < b.at then n = n + b.n end
    end
    return n
end

-- When the search of an answer (an entry of FM.live, livePartial or liveVariant; bonus: what it tells of that variant) went
-- out, nil when it does not say
function FM.AnswerSent(entry, bonus)
    if type(entry) ~= "table" then return nil end
    local at = not entry.only and entry.sent or nil
    local alone = bonus and type(entry.bonusSent) == "table" and entry.bonusSent[bonus]
    if alone and (not at or alone > at) then at = alone end
    return at
end

-- You bought, posted or cancelled units of the item: every list asked for before now is old (why: which of them)
function FM.ListingsTouched(key, why)
    if type(key) == "string" then touched[key] = { at = GetTime(), why = why, n = 0 } end
end

-- Whether the answer was asked for before the last thing you did to the item's listings: what that was, else nil
function FM.ListingsOld(key, bonus, entry)
    local by, sent = touched[key], FM.AnswerSent(entry, bonus)
    if by and sent and sent < by.at then return by.why end
    return nil
end

-- Whether a tab that shows such a list asks for a new one now: at once, then every AGAIN_WAIT seconds while none comes,
-- AGAIN_MAX times. A yes counts as one of them
function FM.TouchedDue(key, bonus, entry)
    if not FM.ListingsOld(key, bonus, entry) then return false end
    local by, now = touched[key], GetTime()
    if by.n >= AGAIN_MAX or by.askedAt and now - by.askedAt < AGAIN_WAIT then return false end
    by.n, by.askedAt = by.n + 1, now
    return true
end

-- The words for such a list
FM.OLD_LIST_TEXT = { purchase = "from before your purchase", post = "from before your post", cancel = "from before an auction of yours ended" }

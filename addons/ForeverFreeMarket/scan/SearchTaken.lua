local _, FM = ...

-- Whether the client takes a search of the search queue (scan/SearchQueue.lua, FRV-1267). For minutes after a deep scan's list
-- came it ignores one search in four: the call returns, none of the throttle's events comes in its frame, nothing was asked and
-- no answer ever comes (docs/forever-api-notes.md, Auction House, with the measured share). So:
--   * a search waits until the client has its item, the item's data and what the AH shows of its key (FM.ItemReady), at most
--     ITEM_WAIT seconds; then it goes out all the same. The wait is ended by the client's events, or by a look every CHECK
--     seconds
--   * one the client ignored was not sent: the item is asked for again and the search goes out AGAIN seconds later, SENDS times
--     in all. It takes no place in the AddOn's count of searches a minute and is no try of its request. The last one ends the
--     request as "ignored", which every tab treats as it does one without an answer (FM.SearchUnanswered)
-- The sniper's own searches of its items take no part: they follow each other every few seconds anyway.
-- Loaded right before the queue, which takes these from FM.searchTaken. Q: the queue's state, r: one of its requests, both as
-- told there; a request's fields of this file: awaits (the item it waits for), awaitsAt (since when), ignored (how many of its
-- searches in a row were), againAt (when the next one goes), unsent (its last search was given up as ignored)

local GetTime = GetTime
local ipairs = ipairs
local pairs = pairs

local ITEM_WAIT = 1  -- a search waits this long for its item at most
local CHECK = 0.1    -- ... and looks for it this often
local AGAIN = 0.3    -- an ignored search goes out again after this long
local SENDS = 3      -- the searches in a row the client may ignore before the request ends
local REST = 1.5     -- no search in the background for this long after that: a client that takes none is not flooded with them
local EPS = 1e-6     -- (the sums of GetTime differences are not exact)

local T = { CHECK = CHECK, AGAIN = AGAIN }
FM.searchTaken = T

local asked = {} -- [itemID] = true: its data was asked for with a request (T.Load) and did not come yet

-- A request's item is asked for as the request enters the list, before its turn
function T.Load(key)
    local itemID = FM.ItemIDFromKey(key)
    if itemID then asked[itemID] = true end
    FM.SearchLoadItem(key)
end

-- The request waits for its item now
function T.Waits(r)
    return r.awaits ~= nil and GetTime() - r.awaitsAt < ITEM_WAIT - EPS
end

-- Whether the request's next search may go out for its item (itemKey: the key it asks for, nil the plain one): the client has
-- it, or it was waited for long enough, also since its data was asked for with the request (loadAt) when it has not come since
-- (what came and is gone again is asked for and waited for anew). An ignored search waited already
function T.ItemHere(r, itemKey)
    local itemID = FM.ItemIDFromKey(r.key)
    if r.ignored or not FM.ItemReady or FM.ItemReady(itemID, itemKey) then
        r.awaits = nil
        return true
    end
    if not r.awaits then
        r.awaits, r.awaitsAt = itemID, r.tries == 0 and asked[itemID] and r.loadAt or GetTime()
        FM.LoadItemData(itemID)
    end
    return not T.Waits(r)
end

-- The request's ignored search goes out again in a moment
function T.Rests(r)
    return r.againAt ~= nil and GetTime() < r.againAt - EPS
end

-- What a search changes in the queue and in its request, kept right before it for T.Ignored
local OF_REQUEST = { "tries", "sentAt", "sentFirst", "answeredAt", "mark", "form", "sig", "number" }
local OF_QUEUE = { "lastSent", "by", "requestSent", "credit", "creditAt" }
function T.Before(Q, r)
    local was = { r = {}, Q = {} }
    for _, field in pairs(OF_REQUEST) do was.r[field] = r[field] end
    for _, field in pairs(OF_QUEUE) do was.Q[field] = Q[field] end
    if r.sent then
        was.sent = {}
        for form in pairs(r.sent) do was.sent[form] = true end
    end
    return was
end

-- Whether the client took the search that just went out: ask in the frame of its call. Clears what the ones before it left
function T.Taken(r)
    if r.mark and FM.AHCallTaken and not FM.AHCallTaken(r.mark) then return false end
    r.awaits, r.ignored, r.againAt, r.unsent = nil, nil, nil, nil
    return true
end

-- The client ignored it (was: T.Before's): everything is as if it had not gone out. True: it goes out again at r.againAt;
-- false: it was the last one. log(how) writes its line, while the request still tells of it
function T.Ignored(Q, r, was, log)
    r.ignored = (r.ignored or 0) + 1
    local again = r.ignored < SENDS
    log(again and "again" or "ignored")
    Q.waiting = nil
    if r.form ~= "browse" then FM.SearchNotSent() end
    for _, field in pairs(OF_REQUEST) do r[field] = was.r[field] end
    for _, field in pairs(OF_QUEUE) do Q[field] = was.Q[field] end
    r.sent = was.sent
    if r.tries == 0 then r.sig, r.number = nil, nil end -- (no search of this kind waits for a late answer)
    r.awaits = nil
    if again then
        r.againAt = GetTime() + AGAIN
        FM.LoadItemData(FM.ItemIDFromKey(r.key))
        return true
    end
    r.ignored, r.againAt, r.unsent = nil, nil, true
    Q.lastSent, Q.by = GetTime(), r.who -- (the next search keeps its distance)
    if not (r.asked or r.turn) then Q.restTill = GetTime() + REST end
    return false
end

-- The queue's list (Q.requests) is looked at by tick: after a moment (T.Soon), before its own next tick, and when the client
-- loaded an item a search waits for (its events come by the hundred a frame while a deep scan's list loads). Never inside the
-- event itself: the client can fire it in the very call that asks for the item, in the middle of a look at the list
function T.Wake(Q, tick)
    local at -- when the next look is due
    function T.Soon(seconds)
        local now = GetTime()
        if not (C_Timer and C_Timer.After) or at and at >= now and at <= now + seconds then return end
        at = now + seconds
        C_Timer.After(seconds, function()
            at = nil
            tick()
        end)
    end
    for _, event in ipairs({ "ITEM_KEY_ITEM_INFO_RECEIVED", "GET_ITEM_INFO_RECEIVED", "ITEM_DATA_LOAD_RESULT" }) do
        FM.On(event, function(itemID)
            if itemID == nil or FM.IsSecret(itemID) then return end
            asked[itemID] = nil
            for _, r in ipairs(Q.requests) do
                if r.awaits == itemID then return T.Soon(0) end
            end
        end)
    end
end

-- Whether a request that ended this way (FM.SearchRequestEnded) got no answer
function FM.SearchUnanswered(how)
    return how == "silent" or how == "refused" or how == "ignored"
end

local _, FM = ...

-- The cancels of your auctions whose outcome is not known yet (FRV-1039). A cancel's answer can come late, after the Auction
-- House closed or not at all, so a click on Cancel is written down here and stays open until something names its auction:
-- AUCTION_CANCELED with its ID, or a list of your auctions asked for after the click (C_AuctionHouse.QueryOwnedAuctions, by
-- ForeverFreeMarket or Blizzard's Auctions tab) that has it or lacks it. An error, a timer and the window closing end nothing.
--   * R.owned[char].open = { [auction ID] = the click's time in seconds }, with the last list of your auctions and carried on
--     by the next one while it lasts: a reload or another day does not lose it. Every caller's cancel counts (a hook)
--   * scan/Ledger.lua reads each list and asks here what became of an auction that left it (FM.EndedKind): one with an open
--     cancel is no sale without the AH's word. Until 1.239 one that left while the AH was closed was logged as sold
--   * Cancelling (ui/AuctionsCancel.lua) hears what a list said of each (FM.AuctionsCancelsRead)

local pairs = pairs
local next = next
local type = type

local SOLD_LISTED = 55 * 60 -- a sold auction stays in your list about an hour (until its mail): gone sooner, it was no sale

-- asked[aid] = how many times the list of your auctions had been asked for at the click (this session); ended[aid] = the
-- time of a cancel AUCTION_CANCELED ended: a word on the auction can still make that a sale (FM.CancelHeard)
local asked, ended = {}, {}

local function ListsAsked()
    return FM.AHTrafficCount and FM.AHTrafficCount("owned") or 0
end

-- The last list of your auctions at a house, nil without one
local function Snap(r)
    local snap = type(r) == "table" and type(r.owned) == "table" and r.owned[FM.PlayerName()]
    return type(snap) == "table" and snap or nil
end

local function Open(snap, aid, t)
    if not snap then return end
    if type(snap.open) ~= "table" then snap.open = {} end
    snap.open[aid] = t
end

local function Close(snap, aid)
    local t = snap and type(snap.open) == "table" and snap.open[aid] or nil
    if not t then return nil end
    snap.open[aid] = nil
    if next(snap.open) == nil then snap.open = nil end
    return t
end

-- A cancel was sent (the auction's number)
local function Sent(id)
    if type(id) ~= "number" or FM.IsSecret(id) then return end
    local aid = FM.Enc(id)
    asked[aid], ended[aid] = ListsAsked(), nil
    Open(Snap(FM.HouseR()), aid, FM.Now())
end

local hooked = false
local function Hook()
    local ah = C_AuctionHouse
    if hooked or not (ah and hooksecurefunc and type(ah.CancelAuction) == "function") then return end
    hooked = true
    hooksecurefunc(ah, "CancelAuction", Sent)
end

FM.On("AUCTION_HOUSE_SHOW", Hook)
Hook()

-- The call never went out (the game blocked it): there is no cancel
function FM.CancelNotSent(aid)
    Close(Snap(FM.HouseR()), aid)
end

-- AUCTION_CANCELED of an auction, as scan/Ledger.lua reads it (r: its house's data): your cancel, or (cancel false) a sale or
-- an expiry. A sale of a part of a stack leaves its cancel open, also when its word came after the event
function FM.CancelHeard(r, aid, cancel)
    if cancel then
        ended[aid] = Close(Snap(r), aid)
    elseif ended[aid] then
        Open(Snap(r), aid, ended[aid])
        ended[aid] = nil
    end
    if FM.AnsweredCancel then FM.AnsweredCancel(r, aid, cancel) end -- one within minutes of its post (FRV-1020)
end

-- What became of a running auction that a list of yours lacks, the word the ledger logs: "osold", "ocancel" or "ogone" (its
-- mail tells). snap = the list before; word = what the AH said of it since ({ nsold, nexpired }); units = the auction's then;
-- left = its seconds left then; gap = the seconds between the two lists; watching = both are of this AH visit, so a sale would
-- still be listed as sold; full = 0: the client did not have the whole list
function FM.EndedKind(snap, aid, word, units, left, gap, watching, full)
    if word and word.nexpired then return "ogone" end -- the AH said it ran out (FRV-826)
    -- the AH said it sold; of a stack that ended while you were away, only a part may have
    if word and word.nsold and (units == 1 or watching) then return "osold" end
    local ranOut = left > 0 and left <= gap + 120
    local cancel = type(snap.open) == "table" and snap.open[aid]
    if cancel then -- (never a sale without the AH's word: FRV-1039)
        if full == 0 or ranOut or word and word.nsold or FM.Now() - cancel >= SOLD_LISTED then return "ogone" end
        return "ocancel"
    end
    -- you were at the AH the whole time: it ran out between the two lists (FRV-57 asks twice), or you cancelled it
    if watching then return ranOut and "ogone" or "ocancel" end
    -- gone while you were away: sold when it could not have run out yet
    return left > gap + 120 and "osold" or "ogone"
end

-- An incomplete list came and the saved one (snap) stays (FRV-1040; run = the new one's auctions, by ID): a cancel whose auction
-- still runs in it, asked for after the click, has not gone through. One it lacks stays open: the list may just not have it yet
function FM.CancelsListed(snap, run)
    local told
    for aid in pairs(type(snap.open) == "table" and snap.open or {}) do
        if run[aid] and run[aid].status ~= "s" and ListsAsked() > (asked[aid] or 0) then
            told = told or {}
            told[aid] = "listed"
        end
    end
    if not told then return end
    for aid in pairs(told) do Close(snap, aid) end
    if FM.AuctionsCancelsRead then FM.AuctionsCancelsRead(told) end
end

-- A list was read: before and now = the two (R.owned[char]), run = its running auctions, by ID, kinds = what the ledger logged
-- of those that left (ID -> "ocancel", "ogone" or "osold"). An open cancel ends when its auction is gone, or when the list was
-- asked for after the click and still has it; else it goes on with the new list, also when that one came incomplete and lacks
-- the auction (FRV-1040)
function FM.CancelsRead(before, now, run, kinds)
    local open = type(before) == "table" and type(before.open) == "table" and before.open
    if not open then return end
    local told
    for aid, t in pairs(open) do
        local here = run[aid] and run[aid].status ~= "s"
        if here and ListsAsked() <= (asked[aid] or 0) or not here and now.full == 0 then
            Open(now, aid, t)
        else
            told = told or {}
            told[aid] = here and "listed" or kinds[aid] or "osold" -- (all its units in sold rows)
        end
    end
    if told and FM.AuctionsCancelsRead then FM.AuctionsCancelsRead(told) end
end

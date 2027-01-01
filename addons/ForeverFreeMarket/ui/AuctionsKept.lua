local _, FM = ...

-- When the rows of Cancelling (ui/Auctions.lua makes them, FM.AuctionsRows) are made again and drawn (FRV-1221). Making them
-- reads your posts, events and every view of your items, so they are kept while nothing they are made of has changed:
--   * the last read of your auctions, your posts, the logged events, your last mailbox visit, the latest snapshot (MadeOf)
--   * a live answer of one of your items, a post, a cancel: FM.AuctionsChanged tells (S.stamp)
--   * the time (Due): an auction ends, a view grows too old to act on, and a minute at most for everything else
-- The bar above the list (ui/AuctionsCancel.lua Update, once a second) counts from the kept rows (FM.AuctionsShown). A click
-- never does: Cancel undercut makes the rows anew and takes its auction from those.
-- Loaded right after ui/Auctions.lua, before ui/AuctionsCancel.lua.

local type = type
local ipairs = ipairs
local math_floor = math.floor

local TICK = 30   -- seconds between redraws of Time left while the tab shows
local MINUTE = 60 -- seconds rows are kept at most

-- info = the summary of the rows made last; keys = the items you have running; stamp = moves with every change told here;
-- made = what the rows made last were made of (MadeOf); ticking, refreshing = a redraw is due.
-- drawn, drawnOf = the rows the page shows (its rowsCache) and what they were made of; list, of, search = the rows
-- FM.AuctionsShown gave last, what they were made of and the search they were made for
local S = { ticking = false, refreshing = false, stamp = 0 }

-- Whether Cancelling's page shows
local function Shows()
    return FM.AHPageShown ~= nil and FM.AHPageShown() == "auctions"
end

local function Page()
    return FM.AHPageView and FM.AHPageView("auctions") or nil
end

-- What the rows are made of now, to be compared piece by piece (false: there is none)
local function MadeOf()
    local r, char = FM.HouseR(), FM.PlayerName()
    local snap = type(r.owned) == "table" and r.owned[char] or false
    local posts, events = type(r.posts) == "table" and r.posts or {}, type(r.events) == "table" and r.events or {}
    local last = FM.OwnLast(r) or false
    return { r, char, S.stamp, snap, snap and snap.t or false, snap and snap.list or false, #posts, posts[#posts] or false,
        #events, events[#events] or false, type(r.mailVisit) == "table" and r.mailVisit[char] or false, last, last and last.t or false }
end

-- When time alone changes what the rows say
local function Due(rows, now)
    local due = now + MINUTE
    local function At(t)
        if t > now and t < due then due = t end
    end
    for _, row in ipairs(rows) do
        if row.state == "run" then
            At(row.ends or row.latest)
            for _, age in ipairs(row.view and FM.AUCTIONS_VIEW_AGES or {}) do At(math_floor(row.view.t + age) + 1) end
        end
    end
    return due
end

-- Whether rows made of that are still right
local function Still(made)
    if not made or FM.Now() >= made.due then return false end
    for i, piece in ipairs(MadeOf()) do
        if made[i] ~= piece then return false end
    end
    return true
end

-- Time left counts down while the tab shows: the rows that are still right only say it anew
local function Follow()
    if S.ticking or not (C_Timer and C_Timer.After) then return end
    S.ticking = true
    C_Timer.After(TICK, function()
        S.ticking = false
        if not (Shows() and FM.RefreshTable) then return end
        if Still(S.drawnOf) then
            FM.RefreshTableRows(Page())
            Follow()
        else
            FM.RefreshTable(Page())
        end
    end)
end

-- The rows of the tab (ui/table/Rows.lua filters, searches and sorts them); keeps Time left counting while the tab shows
function FM.AuctionsTabRows()
    local now, made = FM.Now(), MadeOf()
    local rows, info = FM.AuctionsRows(now)
    made.due = Due(rows, now)
    S.info, S.made = info, made
    S.keys = {}
    for _, row in ipairs(rows) do
        if row.state == "run" then S.keys[row.key] = true end
    end
    Follow()
    return rows
end

-- The page was drawn (ui/table/Render.lua): new rows it shows were made just now
function FM.AuctionsDrawn()
    local page = Page()
    local list = page and page.rowsCache
    if not list or list == S.drawn then return end
    S.drawn, S.drawnOf = list, S.made
    S.list, S.of, S.search = list, S.made, page.search.auctions
end

-- The rows as the page lists them (its search and sort), made again only when they are no longer right; nil without the
-- table. To show a number or a state, never to act on
function FM.AuctionsShown()
    local page = Page()
    if not (page and FM.TableRowsOf) then return nil end
    local search = page.search.auctions
    if not (S.list and S.search == search and Still(S.of)) then
        S.list = FM.TableRowsOf("auctions", nil, page)
        S.of, S.search = S.made, search
    end
    return S.list
end

-- The summary of the rows made last (FM.AuctionsRows' second value), nil before the tab was drawn
function FM.AuctionsSummary()
    return S.info
end

-- Your auctions changed (a read at the AH, a post, a cancel), or a full search of an item came (key: only when one of your
-- running auctions is of it): the tab, when it shows, at once (several changes of one moment draw it once)
function FM.AuctionsChanged(key)
    if key and not (S.keys and S.keys[key]) then return end
    S.stamp = S.stamp + 1
    if S.refreshing or not Shows() then return end
    if not (C_Timer and C_Timer.After) then
        if FM.RefreshTable then FM.RefreshTable(Page()) end
        return
    end
    S.refreshing = true
    C_Timer.After(0.2, function()
        S.refreshing = false
        if Shows() and FM.RefreshTable then FM.RefreshTable(Page()) end
    end)
end

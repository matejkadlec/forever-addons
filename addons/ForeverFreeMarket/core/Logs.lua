local _, FM = ...

local type = type

-- The append-only logs of a bucket (R.events, R.gold, R.scans, ...): a line added, the oldest dropped at the log's limit
-- (FM.LIMITS, core/Core.lua). Out of core/Store.lua (FRV-926)

-- Keep only the newest max entries of an append-only list (trimmed in batches)
function FM.CapList(list, max)
    local n = #list
    if n <= max + 100 then return end
    local drop = n - max
    for i = 1, max do
        list[i] = list[i + drop]
    end
    for i = n, max + 1, -1 do
        list[i] = nil
    end
end

function FM.Log(listName, record, max)
    local r = FM.R()
    local list = r[listName]
    list[#list + 1] = record
    if listName == "events" then FM.CapEvents(r) else FM.CapList(list, max) end
end

---------------------------------------------------------------- the events of your auctions
-- R.events fills up in about 10 days, mostly with lines only the newest days are read of (what a list showed sold or gone,
-- the AH's words). An auction that came back unsold is read as long as its post: the Profit tab's expired deposit
-- (trade/Performance.lua) and what your units cost (trade/Basis.lua). So these lines go on to R.eventsKept when the log
-- drops them, up to the post log's limit (FRV-926; until 1.245.14 they were lost, and every week lost its expired
-- deposits once it was about 10 days old). The readers of the newest days keep reading R.events alone
local KEPT = { mexpired = true, mcancelled = true, ocancel = true }

-- Keeps the newest lines of a bucket's R.events (FM.LIMITS.eventsMax, trimmed in batches as FM.CapList does)
function FM.CapEvents(r)
    local list, max = r.events, FM.LIMITS.eventsMax
    local drop = #list - max
    if drop <= 100 then return end
    if type(r.eventsKept) ~= "table" then r.eventsKept = {} end
    local kept = r.eventsKept
    for i = 1, drop do
        local line = list[i]
        if type(line) == "string" and KEPT[line:match("^[^,]*,[^,]*,([^,]*)") or ""] then kept[#kept + 1] = line end
    end
    FM.CapList(kept, FM.LIMITS.postsMax)
    FM.CapList(list, max)
end

-- Every line of a bucket's events, those kept longer first: for line in FM.AllEvents(r) do
function FM.AllEvents(r)
    local kept = type(r.eventsKept) == "table" and r.eventsKept or {}
    local list = type(r.events) == "table" and r.events or {}
    local n, i = #kept, 0
    return function()
        i = i + 1
        if i <= n then return kept[i] end
        return list[i - n]
    end
end

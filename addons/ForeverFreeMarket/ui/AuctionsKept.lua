local _, FM = ...

-- When the rows of Cancelling (ui/Auctions.lua makes them, FM.AuctionsRows) are made again and drawn. Loaded right after
-- ui/Auctions.lua, before ui/AuctionsCancel.lua.

local ipairs = ipairs

local TICK = 30               -- seconds between redraws of Time left while the tab shows

local S = { ticking = false, refreshing = false }

-- Whether Cancelling's page shows
local function Shows()
    return FM.AHPageShown ~= nil and FM.AHPageShown() == "auctions"
end

-- The rows of the tab (ui/table/Rows.lua filters, searches and sorts them); keeps Time left counting while the tab shows
function FM.AuctionsTabRows()
    local rows, info = FM.AuctionsRows()
    S.info = info
    S.keys = {}
    for _, row in ipairs(rows) do
        if row.state == "run" then S.keys[row.key] = true end
    end
    if not S.ticking and C_Timer and C_Timer.After then
        S.ticking = true
        C_Timer.After(TICK, function()
            S.ticking = false
            if Shows() and FM.RefreshTable then FM.RefreshTable(FM.AHPageView("auctions")) end
        end)
    end
    return rows
end

-- The summary of the rows drawn last (FM.AuctionsRows' second value), nil before the tab was drawn
function FM.AuctionsSummary()
    return S.info
end

-- Your auctions changed (a read at the AH, a post, a cancel), or a full search of an item came (key: only when one of your
-- running auctions is of it): the tab, when it shows, at once (several changes of one moment draw it once)
function FM.AuctionsChanged(key)
    if S.refreshing or not Shows() then return end
    if key and not (S.keys and S.keys[key]) then return end
    if not (C_Timer and C_Timer.After) then
        if FM.RefreshTable then FM.RefreshTable(FM.AHPageView("auctions")) end
        return
    end
    S.refreshing = true
    C_Timer.After(0.2, function()
        S.refreshing = false
        if Shows() and FM.RefreshTable then FM.RefreshTable(FM.AHPageView("auctions")) end
    end)
end

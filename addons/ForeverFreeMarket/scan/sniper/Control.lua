local _, FM = ...

-- Sniping starts and stops with the window and the AH, and what the window shows of it: the banner's text and each item's
-- state
local SN = FM.SniperScan

local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local string_format = string.format
local table_concat = table.concat

local TICK, BOUGHT_SHOW, WHY, S, Refresh, Name = SN.TICK, SN.BOUGHT_SHOW, SN.WHY, SN.S, SN.Refresh, SN.Name
local ItemPrice, Left, Paused, UnitsRequired = SN.ItemPrice, SN.Left, SN.Paused, SN.UnitsRequired
local NeedsUnits = SN.NeedsUnits
local Budget, Allowance = SN.Budget, SN.Allowance
local Kind = SN.Kind
local BuyPageItem, BlizzardPageInTheWay, HoldReason = SN.BuyPageItem, SN.BlizzardPageInTheWay, SN.HoldReason
local DeepScanBusy, Searchable, WritePace = SN.DeepScanBusy, SN.Searchable, SN.WritePace
local CountSearchable, CountWatches, WatchPageShown = SN.CountSearchable, SN.CountWatches, SN.WatchPageShown
local WatchedText, SafeTick = SN.WatchedText, SN.SafeTick
local NewestHit, FreshHit, CancelBuy, SetBindings = SN.NewestHit, SN.FreshHit, SN.CancelBuy, SN.SetBindings
local ShowCatcher = SN.ShowCatcher

---------------------------------------------------------------- start / stop

local ticker

function FM.SnipeIsActive()
    return S.active
end

-- The items of the list that wait for their max units (FRV-506), named in one chat line at the first start of sniping in a
-- session while the requirement is on (an item saved without a number used to buy what the budget allowed)
local unitsNamed = false
local function NameWaitingForUnits()
    if unitsNamed or not UnitsRequired() then return end
    unitsNamed = true
    local names = {}
    for _, key in ipairs(FM.SnipeList()) do
        if Kind(key) ~= "item" and NeedsUnits(key) then names[#names + 1] = Name(key) end
    end
    if not names[1] then return end
    local one = #names == 1
    FM.Print(string_format("%d sniped item%s without max units %s nothing until you set %s (click its row in the sniper "
        .. "window): %s. Settings > Sniper: Every sniped item needs max units.", #names, one and "" or "s", one and "buys" or "buy",
        one and "it" or "them", table_concat(names, ", ")))
end

-- The guided tour explains the sniper window (FRV-1169, ui/Tour.lua): nothing is searched and the wheel buys nothing
-- meanwhile. Read from the tour's own state each time, so no end of the tour can leave the sniper paused
local function TourPauses()
    return FM.TourPausesSniper ~= nil and FM.TourPausesSniper()
end

-- Sniping runs while the snipe window is open at the Auction House
function FM.SnipeStart()
    S.tourPaused = TourPauses()
    if S.tourPaused then
        if S.active then FM.SnipeStop() end
        S.halted = nil -- opening the window is a new start, as below
        Refresh()
        return
    end
    -- the sniper off (FRV-253): no searches, nothing on the mouse wheel
    if S.active or not FM.ahOpen or not FM.snipeWindowShown or (FM.SniperEnabled and not FM.SniperEnabled()) then
        Refresh()
        return
    end
    S.active = true
    S.halted = nil
    S.unanswered = 0
    S.noQuote = 0
    wipe(S.fails)
    wipe(S.answer) -- the answers the client held are not known to be the sniper's
    FM.SnipeNoteForget() -- what earlier quotes told is old (FRV-614)
    wipe(S.hot)
    wipe(S.held)
    S.first, S.lastKey = nil, nil
    S.shift = nil -- the sniper window's list follows Shift from the first tick (FRV-374)
    S.waiting = nil
    S.lastSent = 0
    S.watchSent = 0
    S.roundStart, S.roundTime, S.watchAgain = nil, nil, nil
    Budget(true)
    SetBindings(true)
    ShowCatcher(true)
    if ticker then ticker:Cancel() end
    ticker = C_Timer.NewTicker(TICK, SafeTick)
    Refresh()
    NameWaitingForUnits()
end

function FM.SnipeStop()
    S.active = false
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
    SetBindings(false)
    ShowCatcher(false)
    S.waiting = nil
    S.wheelAt = nil -- the window's light is off, also when sniping starts again within its half second (FRV-128)
    wipe(S.hits)
    if S.buy and S.buy.stage ~= "confirm" then CancelBuy() end
    WritePace()
    Refresh()
end

-- The tour came to its sniper steps or left them (ui/Tour.lua, at every look): sniping stops, or goes on by itself while
-- the window is open. A stop of its own (S.halted) stays one
function FM.SnipeFollowTour()
    local pauses = TourPauses()
    if pauses == (S.tourPaused or false) then return end
    S.tourPaused = pauses
    if pauses then
        FM.SnipeStop()
    elseif S.halted then
        Refresh()
    else
        FM.SnipeStart()
    end
end

FM.On("AUCTION_HOUSE_SHOW", function()
    if FM.snipeWindowShown then FM.SnipeStart() end
end)

FM.On("AUCTION_HOUSE_CLOSED", function()
    FM.SnipeStop()
    S.slow = nil -- the next visit starts at the AH's own pace again (FRV-715)
end)

FM.On("PLAYER_REGEN_DISABLED", function()
    if S.buy and S.buy.stage ~= "confirm" then CancelBuy(WHY.combat) end
    Refresh()
end)

FM.On("PLAYER_REGEN_ENABLED", function()
    if S.bindWanted ~= nil then SetBindings(S.bindWanted and S.active) end
    Refresh()
end)

---------------------------------------------------------------- window info

-- "(2s 10c each)", or "(2s 10c to 2s 20c each)" when the hit takes units of several prices
local function EachText(hit)
    local low = hit.rows and hit.rows[1] and hit.rows[1][1] or hit.top
    if not low or low == hit.top then return "(" .. FM.FormatMoney(hit.top) .. " each)" end
    return "(" .. FM.FormatMoney(low) .. " to " .. FM.FormatMoney(hit.top) .. " each)"
end

-- The banner of the window (FRV-40): text and its kind, which the window colors: "hit" (green, large), "bought"
-- (green), "buying" (blue), "paused" (orange), "stopped" (red, with "Try again" when sniping itself stopped:
-- FM.SnipeHalted), "sniping" (plain; "watching" until 1.80, FRV-144) and "idle" (plain, nothing runs)
function FM.SnipeStatus()
    local list = FM.SnipeList()
    -- away from the AH a stop does not matter: opening the window there starts sniping again (FM.SnipeStart)
    if not FM.ahOpen then return "Open the Auction House to snipe items.", "idle" end
    if S.halted then return "Stopped: " .. S.halted .. ".", "stopped" end
    if S.tourPaused and not S.buy and not InCombatLockdown() then return "Paused during the tutorial.", "paused" end
    -- the watched items the round checks (FRV-151): with them an empty list still searches
    local watching = S.active and CountWatches(Budget(false)) or 0
    if #list == 0 and watching == 0 then return "Add an item to start sniping.", "idle" end
    if InCombatLockdown() then return "Paused in combat.", "paused" end
    local buy = S.buy
    if buy then
        if buy.stage == "click" then
            return string_format("%s: %s %s for %s", S.buttonOff and "Scroll once more to confirm"
                or "Scroll once more or click Confirm", FM.FormatCount(buy.qty), Name(buy.key),
                FM.FormatMoney(buy.quote or buy.expected)), "hit"
        end
        return string_format("Buying %s %s ...", FM.FormatCount(buy.qty), Name(buy.key)), "buying"
    end
    if S.bought and GetTime() - S.bought.t < BOUGHT_SHOW then return S.bought.text, "bought" end
    if not S.active then return "Sniping is off.", "idle" end
    local hold = HoldReason()
    if hold then return "Paused: " .. hold .. ".", "paused" end
    -- a hit can be bought during a deep scan and on any page (only the searches pause then): it comes first
    local hit = NewestHit()
    if hit then
        return string_format("%s: %s %s for %s %s", S.buttonOff and "Scroll to buy" or "Scroll or click Buy",
            FM.FormatCount(hit.qty), Name(hit.key), FM.FormatMoney(hit.total), EachText(hit)), "hit"
    end
    if DeepScanBusy() then return "Paused while the deep scan runs.", "paused" end
    local page = BlizzardPageInTheWay()
    if page == "selling" then
        return "Paused while Selling shows, so that Post stays ready. Another tab goes on.", "paused"
    elseif page == "buying" then
        return "Paused while you buy an item sold per auction, until a minute after your last click there.", "paused"
    elseif page == "sell" then
        return "Paused while the AH shows a Sell page. Go back to the item list.", "paused"
    elseif page == "buy" then
        return "Paused while the AH shows the Buy page of an item you don't snipe. Go back to the item list.", "paused"
    end
    if #list == 0 then
        -- only watched items (FRV-151): they wait on any Blizzard page, the Auctions tab too
        if WatchPageShown() then return "Paused while the AH shows one of its pages. Go back to the item list.", "paused" end
        return "Checking " .. WatchedText(watching), "sniping"
    end
    local b = Budget(false)
    if b then
        local any = false
        for _, key in ipairs(list) do
            if Searchable(key, b) then
                any = true
                break
            end
        end
        if not any then
            -- an item that could still be bought waits for the budget; else every item is done, paused, waits for its
            -- max units (FRV-506) or is no commodity
            local waits, paused, bare = false, false, false
            for _, key in ipairs(list) do
                local left = Left(key)
                if Paused(key) then
                    paused = true
                elseif NeedsUnits(key) and Kind(key) ~= "item" then
                    bare = true
                elseif Kind(key) ~= "item" and ItemPrice(key) and not (left and left <= 0) then
                    waits = true
                    break
                end
            end
            -- the watched items are checked all the same (FRV-151)
            local also = watching > 0 and ("  ·  checking " .. WatchedText(watching)) or ""
            if not waits and watching > 0 then
                return "Checking " .. WatchedText(watching) .. "  ·  no sniped item to search (paused, done, "
                    .. (bare and "without max units " or "") .. "or not a commodity)", "sniping"
            elseif not waits and bare then
                return "Every item is paused, done, without max units or cannot be sniped. Click a row to set its max units, or add another.", "idle"
            elseif not waits and paused then
                return "Every item is paused, done (its number bought) or cannot be sniped. Resume one or add another.", "idle"
            elseif not waits then
                return "Every item is done (its number bought) or cannot be sniped. Refresh a done item to buy its number again, or add another.", "idle"
            end
            local remaining, cap = Allowance(b)
            if remaining > 0 then
                return string_format("Your gold is down to what the budget keeps (%s). Sniping waits until you have more.",
                    FM.FormatMoney(math_max(0, b.base - cap))) .. also, "stopped"
            end
            return "The budget is spent. Sniping waits for the daily reset or a refresh of the budget." .. also, "stopped"
        end
        for _, key in ipairs(list) do
            local seen = S.seen[key]
            if seen and seen.short then
                return "Offers at your price, but the budget left is too small for one unit.", "paused"
            end
        end
    end
    local pageItem = BuyPageItem()
    if pageItem and Paused(tostring(pageItem)) then
        -- the Buy page keeps sniping to its item, which is paused: nothing is searched
        return "Paused: " .. Name(tostring(pageItem)) .. " is paused. Resume it, or go back to the item list for the others.", "paused"
    elseif pageItem and NeedsUnits(tostring(pageItem)) then
        -- the same for an item that waits for its max units (FRV-506, review round 1 of PR 203): nothing is searched
        return "No max units: " .. Name(tostring(pageItem)) .. " buys nothing until you set them in its row, or go back to the item list for the others.", "paused"
    elseif pageItem then
        -- the Buy page of a sniped item: only that one is searched
        return "Sniping " .. Name(tostring(pageItem)) .. " on its Buy page" .. (#list > 1 and
            ". Go back to the item list for the others." or " ..."), "sniping"
    end
    -- what runs: how many items are searched in turn, and how long a round over them took last time
    local n = b and CountSearchable(b) or #list
    return string_format("Sniping %d item%s%s%s", n, n == 1 and "" or "s", S.roundTime
        and string_format("  ·  a round takes about %d s", math_max(1, math_floor(S.roundTime + 0.5))) or " ...",
        watching > 0 and ("  ·  also checking " .. WatchedText(watching)) or ""), "sniping"
end

-- Sniping stopped by itself (the game blocked it, the server did not answer): the banner's "Try again" starts it
-- again (FM.SnipeStart clears it), FRV-40
function FM.SnipeHalted()
    return S.halted ~= nil
end

-- State of one sniped item for the window's list: hit, seen, kind, budget info, what the sniper bought of it today
-- (units, spent; FRV-40), whether its quote waits for a confirm (confirm), its "buy at most" (n, left, done; nil
-- without a number), what it bought since its count was last reset (got, paid; with or without a number, FRV-128),
-- whether it is paused (paused, FRV-101; only you pause an item, FRV-482), whether it waits for its max units
-- (needsUnits, FRV-506), the most a unit may cost now (price) and what it still buys at which price (prices: Prices,
-- FRV-927)
function FM.SnipeItemState(key)
    local hit = FreshHit(key)
    local seen = S.seen[key]
    local left, n = Left(key)
    local saved = FM.SnipeSaved(key)
    local budget = FM.SnipeBudgetInfo()
    local buy = S.buy
    local prices = FM.SnipePrices(key)
    return {
        price = prices and prices[#prices].p,
        prices = prices or {},
        hit = hit,
        seen = seen,
        seenAge = seen and (GetTime() - seen.t) or nil,
        kind = Kind(key),
        buying = buy ~= nil and buy.key == key,
        confirm = buy ~= nil and buy.key == key and buy.stage == "click",
        budget = budget,
        units = budget and tonumber(budget.units[key]) or 0,
        spent = budget and tonumber(budget.spent[key]) or 0,
        n = n,
        got = saved and math_max(0, math_floor(tonumber(saved.got) or 0)) or 0,
        paid = saved and tonumber(saved.paid) or 0,
        left = left,
        done = left ~= nil and left <= 0,
        paused = Paused(key),
        needsUnits = NeedsUnits(key) -- waits for its max units (FRV-506)
    }
end

local _, FM = ...

-- The live check of flip picks (FRV-214; a part of scan/Search.lua until 1.256).
-- While the marketplace shows at the AH (and "Check the plan's flips at the AH" is on, settings.flipCheck; FRV-729), the
-- flip picks of the plan shown (the first CHECK_PICKS of them, plan first) are checked one by one, each again after
-- CHECK_AGAIN: one background request at a time in the search queue
-- (scan/SearchQueue.lua, "flips"; FRV-728, until 1.185 its own sends), which sends it, waits for its answer and goes on
-- without it, so it never holds back a row you look at. No new one is asked while the sniper searches, a deep scan wants
-- the AH or reads it, a pass plans, the AH waits for an answer (FM.AHBusyReason), in combat, or while Blizzard shows a Buy
-- or Sell page, its buy dialog or its Auctions tab (a search of another item would replace that page's list).
-- The loop runs only while there is something for it: flip picks in the plan the open marketplace shows (FRV-1223). Results
-- come back through the capture of scan/Search.lua like any search's

local type = type
local ipairs = ipairs
local pcall = pcall

local CHECK_TICK = 1     -- the loop looks this often
local CHECK_AGAIN = 120  -- a flip pick is searched again after this long while the AH stays open
local CHECK_PICKS = 6    -- the first this many flip picks of the plan shown
local CHECK_SAVE_GAP = 600 -- the answer to a search of ours is logged once per 10 minutes per item (review round 5:
                           -- an item keeps 40 search records, the check's searches every 2 minutes pushed out days)
local check = { ticker = nil, key = nil, asked = {}, savedAt = {} } -- key: the flip asked last

-- An item's search was logged (Save in scan/Search.lua): when, for the gap below
function FM.FlipCheckSaved(key)
    check.savedAt[key] = FM.Now()
end

-- The answer to the check's own search of this item, logged less than 10 minutes ago: its live listings are kept, the
-- log skips it (as the sniper's own searches are logged once per 10 minutes)
function FM.FlipCheckSkipSave(key)
    if not (FM.SearchOnlyFor and FM.SearchOnlyFor(key, "flips")) then return false end
    local at = check.savedAt[key]
    return at ~= nil and FM.Now() - at < CHECK_SAVE_GAP
end

local function Shown(frame)
    if type(frame) ~= "table" or type(frame.IsShown) ~= "function" then return false end
    local ok, shown = pcall(frame.IsShown, frame)
    return ok and not FM.IsSecret(shown) and shown == true
end

-- Blizzard shows a page whose list a search of another item would replace: its Buy or Sell page, its buy dialog, its
-- Auctions tab (its item and commodity lists follow the search results too, review round 1)
local function PageInTheWay()
    local ah = _G.AuctionHouseFrame
    if type(ah) ~= "table" then return false end
    return Shown(ah.CommoditiesBuyFrame) or Shown(ah.ItemBuyFrame) or Shown(ah.CommoditiesSellFrame)
        or Shown(ah.ItemSellFrame) or Shown(ah.BuyDialog) or Shown(ah.AuctionsFrame)
end

-- Why no check is asked for now (nil = it may be)
local function CheckHeld()
    if InCombatLockdown and InCombatLockdown() then return "in combat" end
    if FM.SnipeIsActive and FM.SnipeIsActive() then return "the sniper searches" end
    if FM.SearchDeepScanBusy() then return "a deep scan" end
    if FM.TradeBusy and FM.TradeBusy() then return "a pass plans" end
    if FM.AHBusyReason and FM.AHBusyReason() then return "the AH is busy" end
    if PageInTheWay() then return "a Blizzard page" end
    return nil
end

-- The next flip pick to check: one without live listings newer than its snapshot, or one checked CHECK_AGAIN ago
local function NextFlip(nowT)
    local trade = FM.trade
    local seen = 0
    for _, pick in ipairs(trade and trade.picks or {}) do
        if pick.kind == "flip" then
            seen = seen + 1
            if seen > CHECK_PICKS then return nil end
            local live = FM.FlipLive and FM.FlipLive(pick.key, pick.seenAt or 0)
            local asked = check.asked[pick.key]
            if not (asked and nowT - asked < CHECK_AGAIN) and not (live and nowT - live.t < CHECK_AGAIN) then return pick.key end
        end
    end
    return nil
end

-- One step of the loop: the next flip pick asked for when nothing holds it back. Returns its key
function FM.FlipCheckTick()
    if not FM.ahOpen then return nil end
    -- the marketplace off (FRV-253), its window closed or the check switched off (FRV-729): its plan's flips are not
    -- checked; nor while the sniper searches, nor at a neutral Auction House, which lists others (FRV-896)
    if FM.openHouse or (FM.MarketEnabled and not FM.MarketEnabled()) or not FM.GetSettings().flipCheck or not (FM.TableShown and FM.TableShown())
        or (FM.SnipeIsActive and FM.SnipeIsActive()) then
        FM.SearchRequestDrop("flips")
        return nil
    end
    if check.key and FM.SearchRequestState(check.key, "flips") then return nil end -- one at a time
    if CheckHeld() then return nil end
    local nowT = FM.Now()
    local key = NextFlip(nowT)
    if not key then return nil end
    local kind, told = FM.SearchKind(key)
    if not FM.SearchRequest(key, kind, "flips", false, told) then return nil end
    check.key, check.asked[key] = key, nowT
    return key
end

-- Whether the marketplace shows a plan with flip picks at the AH (a neutral one lists others: none are checked there)
local function FlipsShow()
    if not FM.ahOpen or FM.openHouse or not (FM.TableShown and FM.TableShown()) then return false end
    for _, pick in ipairs(FM.trade and FM.trade.picks or {}) do
        if pick.kind == "flip" then return true end
    end
    return false
end

local function StopCheck()
    if check.ticker then
        check.ticker:Cancel()
        check.ticker = nil
    end
    check.key = nil
end

local function Tick()
    if FlipsShow() then return FM.FlipCheckTick() end
    FM.SearchRequestDrop("flips")
    StopCheck()
end

-- The table was drawn (ui/table/Render.lua: the window opened, or another plan): the loop starts when flip picks show, its
-- own next step ends it when they do no more
function FM.FlipCheckFollow()
    if check.ticker or not FlipsShow() or not (C_Timer and C_Timer.NewTicker) then return end
    check.ticker = C_Timer.NewTicker(CHECK_TICK, function()
        local ok, err = pcall(Tick)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end)
end

FM.On("AUCTION_HOUSE_SHOW", function()
    StopCheck()
    check.asked = {} -- a new visit searches every flip pick again
    FM.FlipCheckFollow()
end)

FM.On("AUCTION_HOUSE_CLOSED", StopCheck)

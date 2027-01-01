local _, FM = ...

-- What Selling follows: the answers of searches, the bags, the AH's events, the bar's clock, and a bag item given to the AH's Sell page
-- (what the files of ui/sell/ share: the first of these, Rows.lua)

local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall

local SP = FM.SellParts
local Page, Shows, S, Holdings, ConfirmStillHolds, UpdateBar, HideBlizzardWarning = SP.Page, SP.Shows, SP.S, SP.Holdings, SP.ConfirmStillHolds, SP.UpdateBar, SP.HideBlizzardWarning

---------------------------------------------------------------- events

-- The answer of a search of an item you hold (scan/Search.lua): its row is priced from it
function FM.SellSearched(key)
    -- (the answer may have told that the item has variants: the rows are made again)
    S.holdings = nil
    if not Shows() then return end
    for _, h in pairs(Holdings()) do
        if h.key == key then
            if FM.RefreshTable then FM.RefreshTable(Page()) end
            return
        end
    end
end

-- A read of your auctions came in (scan/Ledger.lua): List at follows it
function FM.SellOwnedRead()
    if Shows() and FM.RefreshTable then FM.RefreshTable(Page()) end
end

local function Refresh()
    if Shows() and FM.RefreshTable then FM.RefreshTable(Page()) else UpdateBar() end
end

FM.On("BAG_UPDATE_DELAYED", function()
    S.holdings = nil
    FM.SellBagsChanged()
    ConfirmStillHolds() -- a Confirm whose stack moved or shrank is dropped (review round 4)
    Refresh()
end)

FM.On("AUCTION_HOUSE_POST_WARNING", function()
    -- the warning of our own post: the button confirms it, Blizzard's popup goes (it shows after this handler: also on
    -- the next frame)
    if not (S.confirm or S.posting or FM.SellSending()) then return end
    HideBlizzardWarning()
    if C_Timer and C_Timer.After then C_Timer.After(0, HideBlizzardWarning) end
end)

-- Each visit starts without a selected row, as Blizzard's Sell page starts empty: its price would be the last visit's, and
-- nothing is searched by itself when the AH opens (FRV-729)
local function Unselect()
    S.selected, S.form, S.confirm, S.armed, S.await, S.shown, S.movedAt, S.check, S.word, S.yes = nil, nil, nil, nil, nil, nil, nil, nil, nil, nil
    UpdateBar()
end

-- The clock of Tick (below)
local clock = CreateFrame("Frame")
clock:Hide()

FM.On("AUCTION_HOUSE_CLOSED", Unselect) -- (a post on its way goes on: the bags tell)

FM.On("AUCTION_HOUSE_SHOW", function()
    FM.SellNoteVisit()
    Unselect()
    clock:Show()
end)

for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_MONEY" }) do
    FM.On(event, UpdateBar)
end

-- Post follows the AH's throttle: each of its events may have made it busy or free (FRV-1041). Not in the middle of a post's
-- own call, whose click draws the bar
for _, event in ipairs({ "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED", "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" }) do
    FM.On(event, function()
        if not S.posting then UpdateBar() end
    end)
end

-- A post whose units stay in the bags is said once; the bar follows a check without an answer and the age of its price (once
-- a second while it shows)
local function Tick()
    FM.SellSentTick()
    if S.bar and S.bar:IsVisible() then UpdateBar() end
end
FM.SellTick = Tick -- for the tests

-- It runs while the AH is open, and after its close until the bags told of the last post on its way (FRV-1221)
local elapsed = 0
clock:SetScript("OnUpdate", function(self, dt)
    elapsed = elapsed + dt
    if elapsed < 1 then return end
    elapsed = 0
    Tick()
    if not FM.ahOpen and not FM.SellSentWaits() then self:Hide() end
end)

---------------------------------------------------------------- the AH's Sell page

-- A bag item right-clicked at the AH (or dropped on its Sell page) goes to AuctionHouseFrame:SetPostItem: its row is
-- selected here too (FRV-733). Blizzard's page came to the front with it, and Selling takes its place, whatever page showed
-- before (FRV-808, FRV-1231: Blizzard's fills in 1.5 times the vendor price until its search is answered). It stays when
-- "Right-click an item while the AH is open" says so (FRV-1239), Selling is off or has no row for the item, and
-- for an item dropped on its slot: that page was opened on purpose.
-- Blizzard's Sell page keeps the item in its slot (and locked in your bags) until another one is right-clicked or the AH
-- closes: it can be posted from here all the same. Hooked once, after Blizzard's own code; nothing of its frames is changed

-- Whether the item being given was dropped on the slot: the left button, or, when the client names none, an item on the
-- cursor (Blizzard's page lets go of it only after the call). Neither can be told: no drop
local function Dropped()
    local ok, button = pcall(GetMouseButtonClicked)
    if ok and not FM.IsSecret(button) then
        if button == "LeftButton" then return true end -- guide: sell.bag
        if button == "RightButton" then return false end -- guide: sell.bag
    end
    if not (C_Cursor and C_Cursor.GetCursorItem) then return false end
    local okItem, item = pcall(C_Cursor.GetCursorItem)
    return okItem and item ~= nil
end

local pageHooked = false
local function HookSellPage()
    local ah = _G.AuctionHouseFrame
    if pageHooked or not (type(ah) == "table" and ah.SetPostItem) then return end
    pageHooked = true
    hooksecurefunc(ah, "SetPostItem", function(_, loc) -- guide: sell.bag
        if type(loc) ~= "table" or not FM.MarketEnabled() then return end
        local okValid, valid = pcall(loc.IsValid, loc)
        if not (okValid and valid == true) then return end
        local ok, link = pcall(C_Item.GetItemLink, loc)
        if ok and type(link) == "string" and not FM.IsSecret(link) then
            -- (a tab of ours in front until this click: there was no slot to drop on)
            FM.SellSelectLink(link, FM.AHRightClickSells() and (FM.AHPageLeft() ~= nil or not Dropped()))
        end
    end)
end
FM.On("PLAYER_LOGIN", HookSellPage)
FM.On("ADDON_LOADED", function(name)
    if name == "Blizzard_AuctionHouseUI" then HookSellPage() end
end)

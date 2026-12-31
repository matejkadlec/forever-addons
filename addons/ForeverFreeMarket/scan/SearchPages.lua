local _, FM = ...

-- Which page of Blizzard's Auction House window is open, for the search queue (scan/SearchQueue.lua, out of which it came,
-- FRV-1267): whether it shows an item, and whether a search in the background would replace its list. It only reads the
-- pages. Loaded right before the queue, which takes both from FM.searchPages

local type = type
local ipairs = ipairs
local pcall = pcall

local function Shown(frame)
    if type(frame) ~= "table" or type(frame.IsShown) ~= "function" then return false end
    local ok, shown = pcall(frame.IsShown, frame)
    return ok and not FM.IsSecret(shown) and shown == true
end

-- The item a page of Blizzard's shows, nil while it is closed or does not tell (only reads the page)
local function ItemOf(page)
    if not Shown(page) then return nil end
    local ok, itemID = pcall(function()
        if type(page.itemKey) == "table" then return page.itemKey.itemID end -- an item's Buy page
        if type(page.GetItemID) == "function" then -- a commodity's Buy page (its list's item until its link is known)
            return page:GetItemID() or type(page.ItemList) == "table" and page.ItemList.itemID or nil
        end
        local loc = type(page.GetItem) == "function" and page:GetItem() -- the two Sell pages: the bag item's place
        return loc and C_Item.DoesItemExist(loc) and C_Item.GetItemID(loc) or nil
    end)
    return ok and type(itemID) == "number" and not FM.IsSecret(itemID) and itemID or nil
end

local PAGES = { "CommoditiesBuyFrame", "CommoditiesSellFrame", "ItemBuyFrame", "ItemSellFrame" }

-- The item is the one a Buy or Sell page of Blizzard's shows
local function OnPage(key)
    local ahFrame, itemID = _G.AuctionHouseFrame, FM.ItemIDFromKey(key)
    if type(ahFrame) ~= "table" or not itemID then return false end
    for _, name in ipairs(PAGES) do
        if ItemOf(ahFrame[name]) == itemID then return true end
    end
    return false
end

-- A page of Blizzard's whose list a background search would replace (kind "i": of an item sold per auction): a
-- commodity's Sell page, any commodity's Buy page (the sniper's own pause lets the one of a sniped item be, where it
-- searches that item only; review round 1 of PR 100), and for an item sold per auction its Buy and Sell pages
local function PageHolds(kind)
    if FM.SnipePageInTheWay and FM.SnipePageInTheWay() then return true end
    local ahFrame = _G.AuctionHouseFrame
    if type(ahFrame) ~= "table" then return false end
    if Shown(ahFrame.CommoditiesBuyFrame) then return true end
    return kind == "i" and (Shown(ahFrame.ItemBuyFrame) or Shown(ahFrame.ItemSellFrame))
end

-- Handed on to scan/SearchQueue.lua
FM.searchPages = { OnPage = OnPage, PageHolds = PageHolds }

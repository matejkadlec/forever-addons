local _, FM = ...

-- "Buying" in the Auction House window (FRV-806; until 1.216 the marketplace's Buy tab): Buy's list, listings panel and bar
-- (ui/Buy.lua) on a page of its own, a second view of the marketplace's table (ui/table/) that always shows Buy. Its tab and what
-- the pages share are ui/ah/Host.lua's.

local T = FM.TableUI

FM.AHPage({ id = "buy", tabId = "ForeverMarket_Buy", text = "Buying", title = "Forever Free Market - Buying",
    instead = "AuctionatorTabs_Shopping",
    Make = function(ah)
        local v, geo = T.CreatePage(ah, "buy", true)
        geo.listW = FM.BUY_LIST_W
        FM.BuyCreate(v, geo)
        return v
    end })

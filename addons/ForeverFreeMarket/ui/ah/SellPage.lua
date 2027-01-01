local _, FM = ...

-- "Selling" in the Auction House window (FRV-808; until 1.217 the marketplace's Sell tab): what your bags hold, the listings panel
-- and the post bar (ui/sell/) on a page of its own. Its tab and what the pages share are ui/ah/Host.lua's.

local T = FM.TableUI

FM.AHPage({ id = "sell", tabId = "ForeverMarket_Sell", text = "Selling", title = "Forever Free Market - Selling",
    instead = "AuctionatorTabs_Selling",
    Make = function(ah)
        local v, geo = T.CreatePage(ah, "sell", false)
        local f, x = v.frame, 14 + FM.SELL_LIST_W + 18
        FM.SellCreateBar(f, { x = 14, y = geo.barY, w = geo.w })
        f.sellPanel = FM.SellCreatePanel(f, { x = x, top = geo.top, bottom = geo.barY - 4, w = 14 + geo.w - x })
        FM.SellCreateIgnored(f, geo)
        return v
    end })

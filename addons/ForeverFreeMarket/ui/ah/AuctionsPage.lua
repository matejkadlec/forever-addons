local _, FM = ...

-- "Cancelling" in the Auction House window (FRV-808; until 1.217 the marketplace's Auctions tab): your auctions (ui/Auctions.lua)
-- with Undercut scan, Cancel undercut and what they all bring above them (ui/AuctionsCancel.lua) on a page of its own. Its
-- tab and what the pages share are ui/ah/Host.lua's.

local T = FM.TableUI

FM.AHPage({ id = "auctions", tabId = "ForeverMarket_Auctions", text = "Cancelling", title = "Forever Free Market - Cancelling",
    instead = "AuctionatorTabs_Cancelling",
    Make = function(ah)
        local v, geo = T.CreatePage(ah, "auctions", true)
        v.footerLarger = true
        FM.AuctionsCreateBar(v.frame, { x = 14, y = geo.lineY, w = geo.w, totalY = geo.searchY, totalFrom = geo.searchEnd })
        return v
    end })

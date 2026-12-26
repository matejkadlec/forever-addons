local _, FM = ...

-- "Buying" in the Auction House window (FRV-806; until 1.216 the marketplace's Buy tab): Buy's list, listings panel and bar
-- (ui/buy/) on a page of its own, a second view of the marketplace's table (ui/table/) that always shows Buy. Its tab and what
-- the pages share are ui/ah/Host.lua's.

local T = FM.TableUI

FM.AHPage({ id = "buy", tabId = "ForeverMarket_Buy", text = "Buying", title = "Forever Free Market - Buying",
    instead = "AuctionatorTabs_Shopping",
    Make = function(ah)
        local v, geo = T.CreatePage(ah, "buy", true)
        geo.listW = FM.BUY_LIST_W
        FM.BuyCreate(v, geo)
        -- what the guided tour's Buy steps cover of the window: our page's own parts, never Blizzard's (its title bar, X,
        -- gold and tabs; core/Tour.lua, FRV-1169). The page itself is what comes to the front
        local f = v.frame
        local function Zone(left, top, right, bottom)
            local zone = CreateFrame("Frame", nil, f)
            zone:SetPoint("TOPLEFT", f, "TOPLEFT", left, top)
            zone:SetPoint("BOTTOMRIGHT", f, "TOPLEFT", right, bottom)
            return zone
        end
        local w, h = geo.pageW, geo.pageH
        FM.TourAnchor("table.buyPage", f)
        FM.TourAnchor("table.buyGround", Zone(6, -55, w - 6, geo.barY - 46))
        FM.TourAnchor("table.buySearch", Zone(64, -24, w - 6, -55))
        FM.TourAnchor("table.buyFooter", Zone(170, geo.barY - 46, w - 6, -h + 6))
        return v
    end })

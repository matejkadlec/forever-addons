local _, FM = ...

-- "FM Buy" in the Auction House window (FRV-806; until 1.215 the marketplace's Buy tab): Buy's list, listings panel and bar
-- (ui/Buy.lua) on a page of its own, a second view of the marketplace's table (ui/table/) that always shows Buy. Its tab is
-- ui/ah/Host.lua's.
-- Blizzard's window is 800 x 538: its portrait takes the top left corner (the search box starts right of it), its gold the
-- bottom left one (the footer starts right of it).

local T = FM.TableUI

local W, H = 790, 538
local PORTRAIT, MONEY = 64, 170 -- where the search box and the footer start
local SEARCH_Y = -28
local ROW_H = T.ROW_H

-- rows: the search line, the bar's two and 16 of the list
local GEO = { w = W, rows = 19, top = -83, lineY = -68, footerX = MONEY }

FM.AHPage({ id = "buy", tabId = "ForeverMarket_Buy", text = "FM Buy", title = "Forever Marketplace - Buy",
    instead = "AuctionatorTabs_Shopping",
    Make = function(ah)
        local v = T.CreateView(ah, "buy", GEO)
        local f = v.frame
        f:SetSize(W, H)
        f:SetPoint("TOPLEFT", ah, "TOPLEFT", 4, 0)
        f.footer:ClearAllPoints()
        f.footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", MONEY, 11)
        local header, barY = GEO.top + 24 - ROW_H, GEO.top - (GEO.rows - 2) * ROW_H - 2
        -- the dark ground of the marketplace's window under the list, the panel and the bar
        local ground = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
        ground:SetFrameLevel(f:GetFrameLevel())
        ground:SetPoint("TOPLEFT", f, "TOPLEFT", 6, header + 1)
        ground:SetPoint("BOTTOMRIGHT", f, "TOPLEFT", W - 6, barY - 46)
        T.CreateSearch(v, PORTRAIT, SEARCH_Y)
        FM.BuyCreate(v, { listW = FM.BUY_LIST_W, lineY = GEO.lineY, top = header, barY = barY, w = W - 28 })
        f:SetScript("OnShow", function()
            FM.EnsureTrade() -- the Plan and Flips lists, also when the marketplace was not opened yet
            FM.RefreshTable(v)
        end)
        FM.LayoutWindow(f) -- its texts are looked at like the other windows' (FRV-793)
        return v
    end })

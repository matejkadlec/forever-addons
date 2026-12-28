-- The two sums on the pages in the Auction House window, on frames with real places (tests/lib/geometry.lua). Rules:
--   * Cancelling (FRV-1127): "Total on AH: ... (incoming ...)" ends where Cancel undercut ends, over it, right of the search
--     box, also with the largest sums
--   * Buying (FRV-1131): "Total" and its amount have the size of the numbers in the Up to boxes, "(... each)" stays small
--     behind it on the same baseline; the total is never cut: without room for both the price per unit is left out and stands
--     in the tooltip; "none at or under Up to" has the larger size too, the smaller one where it does not fit
-- What a sum counts: auctionscancel_test.lua, buyclick_test.lua. How it looks in the client is the in-game test's job.

local H = require("harness")
local AH = require("test_ah")
local Geometry = require("geometry")
local Plain = Geometry.Plain

local CLOTH = "901"

local function World(page)
    local w = AH.New({ strict = true, frame = 0.1, money = 999999999, geometry = true, items = AH.Goods({ [901] = "Silk Cloth" }) })
    w.List(901, { { 70, 20 } })
    w.FM.OnDeepScanSaved()
    w.Run(0.1)
    w.Open()
    H.eq(w.FM.AHTabSelect(page), true, "(the page)")
    w.Run(0.1)
    w.page = w.FM.AHPageView(page)
    return w
end

H.test("Cancelling: the sum ends over Cancel undercut and never reaches the search box", function()
    local w = World("auctions")
    local FM = w.FM
    local f, bar = w.page.frame, FM.auctionsCancelState.bar
    local zone = bar.total
    local info
    FM.AuctionsSummary = function() return info end
    for _, money in ipairs({ 0, 4154192, 99999999 }) do
        for sold = 0, 1 do
            info = { readT = 1, running = 46, units = 460, value = money, sold = sold, soldMoney = money, mailMoney = 0, undercut = 0, expired = 0 }
            FM.AuctionsShowBar()
            local text = Plain(zone.text:GetText())
            local sum = Plain(FM.FormatMoney(money))
            H.eq(text, "Total on AH: " .. sum .. (sold > 0 and " (incoming " .. sum .. ")" or ""), "the text")
            H.eq(FM.CutText(zone.text), nil, text .. ": whole")
            H.eq(zone.text:GetRight(), bar.next:GetRight(), text .. ": ends where Cancel undercut ends")
            H.eq(zone:GetBottom() >= bar.next:GetTop(), true, text .. ": over it")
            H.eq(zone:GetLeft() > f.search:GetRight(), true, text .. ": right of the search box")
            H.eq(zone:GetTop() <= f.search:GetTop(), true, text .. ": in the search box's row, under the title bar")
            H.eq(#FM.LayoutCheck(f), 0, text .. ": nothing past the window")
        end
    end
end)

H.test("Buying: the total is as large as the numbers in the Up to boxes, the price per unit small behind it", function()
    local w = World("buy")
    local FM = w.FM
    local bar = w.page.frame.buyBar
    local function Show(need, unit, upTo)
        w.List(901, { { unit, 50 } })
        FM.BuyShowSelection("One", { { key = CLOTH, need = need, upTo = upTo } })
        w.Run(65) -- (the price of the one before is no fresh one any more)
        return Plain(bar.total:GetText()), bar.each:IsShown() and Plain(bar.each:GetText()) or nil
    end
    local function Size(fs) return (select(2, fs:GetFont())) end
    local box = FM.MoneyInput.Boxes(bar.upTo)[1]
    H.same({ Size(box), Size(bar.each) }, { 14, 10 }, "(the two sizes)")
    -- both fit
    H.same({ Show(7, 2899, 2899) }, { "Total  2g 2s 93c", "(28s 99c each)" }, "7 at 28s 99c")
    H.eq(Size(bar.total), Size(box), "the size of the boxes' numbers")
    H.same({ FM.CutText(bar.total), FM.CutText(bar.each) }, {}, "both whole")
    H.eq(bar.each:GetLeft() >= bar.total:GetRight(), true, "right behind it")
    H.eq(bar.each:GetRight() <= bar.buy:GetLeft(), true, "before Buy")
    H.eq(bar.each:GetBottom() > bar.total:GetBottom(), true, "the smaller letters stand on the larger ones' baseline")
    -- no room for both: the whole total, the price per unit in the tooltip
    local total, each = Show(10, 1234567, 1234567)
    H.same({ total, each }, { "Total  " .. Plain(FM.FormatMoney(12345670)), nil }, "the price per unit is left out")
    H.eq(Size(bar.total), Size(box), "still large")
    H.eq(bar.total:IsTruncated(), false, "the total is not cut")
    H.eq(bar.total:GetRight() <= bar.buy:GetLeft(), true, "before Buy")
    H.eq(Plain(FM.CutText(bar.total)), total .. "  (" .. Plain(FM.FormatMoney(1234567)) .. " each)", "the tooltip has both")
    -- nothing to buy
    H.same({ Show(5, 900, 100) }, { "Total  none at or under Up to" }, "no price per unit")
    H.same({ Size(bar.total), bar.total:IsTruncated() }, { Size(box), false }, "large too, where it fits")
    -- without room for it in the larger size
    bar.totalRoom = 170
    H.same({ Show(5, 900, 101) }, { "Total  none at or under Up to" }, "the same words")
    H.same({ Size(bar.total), bar.total:IsTruncated() }, { Size(bar.each), false }, "in the smaller size, whole")
end)

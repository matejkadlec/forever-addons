-- ForeverFreeMarket ui/Tooltip.lua: what an item's tooltip keeps between two looks at it (FRV-1226). The client builds a bag
-- item's tooltip again 5 times a second, so the AH price and the cost section are kept for 10 seconds. Rules:
--   * the same item with nothing new asks for its price once, for all of its lines
--   * a new price (a search of the item), a purchase and a post each show in the very next tooltip, not 10 seconds later
-- The whole AddOn at the test Auction House, its own tooltip hook, what the lines say.

local H = require("harness")
local AH = require("test_ah")
local Sc = require("ah_scene")

local HERB, CLOTH = 9001, 2589 -- (AH.ITEMS)
local KEY = tostring(HERB)

H.test("item tooltip: a new price, a purchase and a post show at once, nothing new asks for no price", function()
    local w = AH.New({ strict = true, settings = { undercutOnOpen = false } })
    local FM, env = w.FM, w.env
    local Hook
    env.Enum.TooltipDataType = { Item = 0 }
    env.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) Hook = fn end }
    local lines, Cleared = {}, nil
    local tip = setmetatable({ AddLine = function(_, text) lines[#lines + 1] = text end,
        AddDoubleLine = function(_, left, right) lines[#lines + 1] = left .. " = " .. right end,
        HookScript = function(_, script, fn) if script == "OnTooltipCleared" then Cleared = fn end end }, { __index = env.GameTooltip })
    env.GameTooltip = tip
    env.GetMoneyString = function(copper) return copper .. "c" end
    FM.tooltipsHooked = nil -- (hooked at the login, with the stubs' tooltip)
    FM.HookTooltips()
    local asked, Price = 0, FM.FreshUnitPrice
    FM.FreshUnitPrice = function(...)
        asked = asked + 1
        return Price(...)
    end
    -- the tooltip filled again: its line that starts with `start`, without colors
    local function Line(start, item)
        Cleared(tip)
        lines, asked = {}, 0
        Hook(tip, { id = item or HERB })
        for _, text in ipairs(lines) do
            text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            if text:sub(1, #start) == start then return text end
        end
    end

    w.OtherPosts(HERB, 100, 50, "Seller1")
    w.Give(HERB, 20)
    w.Open("buy")
    w.Search(HERB)
    w.Run(1)
    H.eq(Line("Auction"), "Auction = 100c", "the price of the search")
    H.eq(asked, 1, "asked for once by all lines")
    Line("Auction")
    H.eq(asked, 0, "the client fills it again: nothing asked")

    -- a new price
    w.OtherPosts(HERB, 70, 50, "Seller2")
    w.Run(30) -- (what the visit asked for by itself is answered)
    Line("Auction")
    local at = env.GetTime()
    w.Search(HERB)
    w.Until(function() return FM.FreshUnitPrice(KEY) == 70 end, 5)
    H.eq(env.GetTime() - at < 5, true, "(within the 10 seconds)")
    H.eq(Line("Auction"), "Auction = 70c", "a cheaper listing the next search saw")

    -- a purchase, the moment it is logged
    H.eq(Line("You last bought it at", CLOTH), nil, "never bought")
    FM.LogPurchase(tostring(CLOTH), 5, 350)
    H.eq((Line("You last bought it at", CLOTH) or ""):find("70c", 1, true) ~= nil, true, "a purchase")
    FM.LogPurchase(tostring(CLOTH), 7, 630)
    H.eq((Line("You last bought it at", CLOTH) or ""):find("90c", 1, true) ~= nil, true, "and the one after it")
    H.same({ FM.LastBought(tostring(CLOTH)) }, { 90, 7, math.floor(FM.Now()) }, "(as logged)")

    -- a post
    w.Page("sell")
    w.Run(3)
    FM.SellSelect(KEY)
    H.eq(w.Until(function() return Sc.Sell(w).enabled and Sc.Sell(w).text == "Post" end, 15), true, "(Post is on)")
    if not FM.PoolActive() then FM.PoolUpdate() end
    FM.dataVersion = FM.dataVersion + 1
    H.eq(Line("You have"), "You have 20", "none is listed")
    at = env.GetTime()
    w.Click(Sc.Sell(w).post, "Post")
    w.Until(function() return #w.server.posted > 0 end, 5)
    w.Run(1)
    H.eq(env.GetTime() - at < 10, true, "(within the 10 seconds)")
    H.eq(Line("You have") ~= "You have 20", true, "a post: they are not in your bags any more")
end)

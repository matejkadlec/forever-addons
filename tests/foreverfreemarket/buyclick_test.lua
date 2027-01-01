-- ForeverFreeMarket ui/table/Actions.lua and ui/buy/: a click on a row at the AH opens the Buy tab (FRV-503), and the
-- tab's Buy button buys (FRV-496): the whole AddOn loaded as the client loads it on the shared
-- test Auction House (tests/lib/test_ah.lua): prices come from its search answers, quotes and purchases from its server.
-- Rules:
--   * a pick opens the Plan list on its group, its first row with something to buy selected, and is accepted; a craft, a
--     flip, an item, an Upgrades row, a set bundle the Selection list with what they buy (a flip's units and price, one
--     piece of an Upgrades row's variant); Favorites' "Search all at the AH" the Favorites list
--   * a recipe to learn lists its pattern first while the AH sells it, also where a vendor is cheaper, who is named; on a
--     pick it is no part of its sums (FRV-1333)
--   * Shift+click on a row (and Shift+right-click) at the AH snipes it, whatever page of the AH window shows and whether the
--     sniper window was never opened, closed by hand or is open: the window shows (a craft's once its number is typed), the AH window keeps its page (FRV-949)
--   * away from the AH the click says to open it and the tab stays; with the Buy tab hidden in Settings > Tabs the click
--     searches the same in Blizzard's own AH window (FRV-738; FM.SearchAH itself: ahsearch_test.lua)
--   * the button: "Buy 20" one click, "Confirm <new total>" when the quote is dearer, off until the row's one
--     price check is answered (FRV-934, buycheck_test.lua), off with a reason in combat, with nothing at or under Up to, with another purchase on its way; the units are
--     what is left at or under Up to and what your gold pays
--   * "Confirm" counts for the row you see, once its total showed for half a second, Units and Up to locked; another row or
--     tab chosen, or a search typed that takes the row off the list, before or after a dearer price came: nothing is bought
--   * after a purchase the list stays; Need, Cheapest and Listed follow; at Need 0 the next row with something to buy is
--     selected; an item sold per auction: one auction per click, the cheapest or the one clicked
--   * an auction that failed (FRV-1034): its line grey and Buy off until a newer list tells; still listed, a click buys it
--     again; the bar says what happened until the next click; not found twice, Buy goes on to the next one
--   * several units selected of one row of equal auctions (FRV-1301): what is left of it has another ID after each purchase and
--     stays selected; gone, or not to be told from another auction, Buy takes nothing until you choose, and the bar says so
--   * a blocked call: the button opens the item on Blizzard's own Buy page instead
--   * no file of the AddOn names Auctionator's search; only that search changes the page of Blizzard's AH window
--   * the boxes take what you type also with the game's stack split window open, and while prices come in; a stack split
--     after that takes the cursor out of the box; a locked box has no cursor, and the line says why (FRV-963)
-- The rules of the purchase itself: purchase_test.lua. What the live client does with the calls is the in-game test's job.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("test_ah")
local Window = require("ah_window")
local F = require("fixtures")

local ADDON = "addons/ForeverFreeMarket"
local NOW_MINUTES = 400000
local NAMES = { ["801"] = "Hillman's Cloak", ["802"] = "Hillman's Belt", ["900"] = "Heavy Leather", ["901"] = "Silk Cloth",
    ["2488"] = "Gladius", ["7542"] = "Champion's Greaves" }
local LEATHER, SWORD = 900, 2488
local NOT_FOUND, OTHER_ERROR = AH.ERR.NotFound, AH.ERR.HigherBid
-- the bonus IDs of two "of the ..." variants of the greaves, as a link tells them; the AH's items beside its own
local POWER, EAGLE = "6661", "6662"
local ITEMS = AH.Goods({ [900] = NAMES["900"], [901] = NAMES["901"] })
ITEMS[801], ITEMS[802] = { name = NAMES["801"], stack = 1, vendor = 100, class = 4 }, { name = NAMES["802"], stack = 1, vendor = 100, class = 4 }
local VARIANTS = { [POWER] = 61, [EAGLE] = 62 }
ITEMS[7542] = { name = NAMES["7542"], stack = 1, vendor = 100, class = 4, gear = true, level = 40, variants = {
    [61] = { name = "Champion's Greaves of Power", bonus = 6661 }, [62] = { name = "Champion's Greaves of the Eagle", bonus = 6662 } } }

local FILES = Window.FILES -- every file of the .toc, the tab library too

local function Records()
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. F.Base36(NOW_MINUTES - i * 360)
        f[2], f[3] = F.Base36(10000), F.Base36(50)
        f[9] = F.Base36(360)
        f[10], f[11] = F.Base36(200), F.Base36(3)
        f[22] = F.Base36(200)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- A learned craft that sells at 1g and needs one material at 10s
local function Craft(key)
    return { key = key, craft = { makes = 1, prof = "lw", recipe = NAMES[key], profName = "Leatherworking" },
        learned = true, sell = 10000, usual = 10000, cost = 1000, profit = 10000 * 0.95 - 1000, qty = 50, own = 0,
        sold12 = 102, parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
end

-- The AddOn logged in at the AH with a plan of two picks that both buy Heavy Leather, the marketplace on Picks
local function World()
    local w = AH.New({ strict = true, frame = 0.1, money = 10000000, items = ITEMS, wholeSeconds = true }) -- 1000g
    local FM, env = w.FM, w.env
    -- what the AddOn asked of the AH: ah.started, ah.confirmed { item, units }, ah.bids { auction, amount }, ah.cancelled how often
    local asked = { started = "StartCommoditiesPurchase", confirmed = "ConfirmCommoditiesPurchase", bids = "PlaceBid" }
    w.ah = setmetatable({}, { __index = function(_, what)
        if what == "cancelled" then return #w.Calls("CancelCommoditiesPurchase") end
        local out = {}
        for i, call in ipairs(w.Calls(asked[what])) do out[i] = call.args end
        return out
    end })
    -- Up to's value callback: the client calls it after the write, not inside it (Blizzard's MoneyInputFrame.lua)
    env.MoneyInputFrame_SetOnValueChangedFunc = function(frame, fn)
        if frame == env.ForeverMarketBuyUpTo or frame.name == "ForeverMarketBuyUpTo" then w.UpToChanged = fn end
    end
    local r = FM.R()
    r.items["801"], r.items["802"] = { d = Records() }, { d = Records() }
    FM.OnDeepScanSaved()
    w.Run()
    w.Open()
    FM.OpenTable("picks")
    w.Run()
    FM.EnsureTrade()
    w.Run()
    local out = FM.trade
    out.crafts = { Craft("801"), Craft("802") }
    local view = { Get = function(key)
        if key == "900" then return { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
    FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES }, function() end)
    w.Run()
    out.pickAt, out.pickT = FM.Now(), out.t
    local PicksNow = FM.PicksNow -- (a craft's row asks for its materials as of the same scan)
    FM.PicksNow = function(trade, v) return PicksNow(trade, v or view) end
    H.eq(#out.picks, 2, "(the plan has two picks)")
    FM.RefreshTable()
    w.page = FM.AHPageView("buy") -- Buying, in the Auction House window
    w.bar = w.page.frame.buyBar
    env.IsShiftKeyDown, env.IsControlKeyDown, env.IsAltKeyDown = function() return false end, function() return false end, function() return false end
    -- the page of ours the Auction House window shows, else the marketplace's tab
    function w.Tab() return FM.AHPageShown() or FM.TableUI.view.tab end
    function w.Click(row)
        local from = #env.printed
        FM.TableRowClick({ row = row }, "LeftButton")
        w.Run()
        local lines = {}
        for i = from + 1, #env.printed do lines[#lines + 1] = (env.printed[i]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
        return table.concat(lines, "\n")
    end
    -- Others' auctions of an item are these from now on: { auction ID, unit, qty, bonus } each; one that is there already stays
    function w.Auctions(key, ...)
        local id, wanted = tonumber(key), {}
        for _, a in ipairs({ ... }) do wanted[a[1]] = a end
        for _, a in ipairs(w.server.Truth(id)) do
            local want = wanted[a.id]
            if want then
                a.qty, want.there = want[3], true
            else
                w.OtherCancels(a.id)
            end
        end
        for _, a in ipairs({ ... }) do
            if not a.there then
                w.OtherPosts(id, a[2], a[3], nil, { id = a[1], together = true, bid = false, variant = VARIANTS[a[4]] })
            end
            a.there = nil
        end
    end
    -- The AddOn reads an answer about the item asked for from now on: the tab's own check when one is on its way (a row of one
    -- variant: always that), else somebody's search (Blizzard's page, another AddOn). Ends as its rows are read, before the
    -- list is drawn with them
    function w.Answer(key)
        local at, bonus = env.clock, FM.buyState.selKey == key and FM.buyState.selBonus or nil
        local function Read()
            for _, answers in ipairs({ FM.live, FM.livePartial, FM.liveVariant }) do
                if (FM.AnswerSent(answers[key], bonus) or 0) >= at then return true end
            end
            return false
        end
        w.Until(function() return Read() or not (bonus or FM.SearchRequestState(key, "buy")) end, 10)
        for _ = 1, 3 do -- (an answer after a lost search counts as that one's: old)
            if not Read() then w.Search(tonumber(key)) end
            w.Until(Read, 2)
        end
        H.eq(Read(), true, "(the answer about " .. key .. " is read)")
    end
    -- what the AH lists of an item now, and a search's answer that tells it: a commodity's levels, an item's auctions
    -- { id, unit, qty, bonus }
    function w.Live(key, ladder)
        w.List(tonumber(key), ladder)
        w.Answer(key)
        w.Draw()
        w.Run(0.6) -- (Up to rose: Buy comes on half a second later)
    end
    function w.LiveAuctions(key, ...)
        w.Auctions(key, ...)
        w.Answer(key)
        w.Draw()
        if not w.hasty then w.Run(0.6) end
    end
    function w.Draw()
        w.Run()
        FM.RefreshTable()
        w.Run()
    end
    -- the Buy tab's rows and the selected one: "key:need:up to"
    function w.Rows()
        local rows, selected = {}, nil
        for _, row in ipairs(FM.AHPageView("buy").rowsCache or FM.TableRowsOf("buy")) do
            if row.key then
                rows[#rows + 1] = row.key .. ":" .. tostring(row.need) .. ":" .. tostring(row.upTo)
                if FM.BuyIsSelected(row) then selected = row end
            end
        end
        return table.concat(rows, " "), selected
    end
    function w.Selected()
        local _, row = w.Rows()
        return row and row.id
    end
    function w.Button()
        local text = w.bar.buy:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        return text, w.bar.buy.enabled == true
    end
    function w.Line() return (w.bar.line:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    -- the button's click, also while it is off (the AddOn has to refuse it itself)
    local fired = {}
    function w.Press()
        for event, n in pairs(w.fired) do fired[event] = n end
        w.inClick = true
        UI.Fire(w.bar.buy, "OnClick")
        w.inClick = nil
    end
    -- ... whose bid the server answers with that error, though the auction is there (it lists some it does not find, FRV-1034)
    function w.PressRefused(code)
        w.nextRefuse.bid = code
        w.Press()
        w.Till("AUCTION_HOUSE_SHOW_ERROR")
    end
    -- ... that the client drops, its throttle busy with somebody's search of the item
    function w.PressDropped()
        w.Settle()
        env.C_AuctionHouse.SendSearchQuery(env.C_AuctionHouse.MakeItemKey(SWORD, w.items[SWORD].level))
        w.nextDrop = true
        w.Press()
        w.Till("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
    end
    -- until the client tells this event of the last press
    function w.Till(event)
        H.eq(w.Until(function() return (w.fired[event] or 0) > (fired[event] or 0) end, 20), true, "(" .. event .. " came)")
    end
    -- the units cost this much at the server by now (other than the list says: somebody bought the cheap ones), and its quote comes
    function w.Quote(total, units)
        local item = w.ah.started[#w.ah.started][1]
        local left, cost, rest = units, 0, {}
        for _, a in ipairs(w.server.Truth(item)) do
            local take = math.min(left, a.qty)
            left, cost = left - take, cost + take * a.unit
            if a.unit * units >= total then rest[#rest + 1] = { a.unit, a.qty } end
        end
        if left > 0 or cost ~= total then
            w.Costs(item, units, total)
            for _, row in ipairs(rest) do w.OtherPosts(item, row[1], row[2]) end
        end
        w.Till("COMMODITY_PRICE_UPDATED")
    end
    function w.Select(key)
        for _, row in ipairs(FM.AHPageView("buy").rowsCache) do
            if row.key == key then return FM.BuySelect(row) end
        end
        error("no row " .. key)
    end
    -- another tab's click: the tab's own row shape, the marketplace on that tab
    function w.ClickOn(tab, row)
        if FM.AHPageShown() then Window.Leave(env) end
        FM.OpenTable(tab)
        w.Run()
        local said = w.Click(row)
        H.eq(FM.TableUI.view.tab, FM.TableTabOf(tab), "the marketplace stays on its tab")
        return said
    end
    return w
end

-- The AddOn's red lines in the chat and its Lua errors
local function Errors(w)
    local out = {}
    for _, e in ipairs(w.errors) do out[#out + 1] = e.what .. ": " .. e.err end
    for _, line in ipairs(w.env.printed) do
        if line:find("|cFFFF0000", 1, true) then out[#out + 1] = line end
    end
    return out
end

H.test("a click on a pick at the AH: the Buy tab on its group of the plan, its first purchase selected, accepted", function()
    local w = World()
    local FM = w.FM
    local second = FM.trade.picks[2]
    H.eq(w.Click(second), "", "no chat line")
    H.same({ w.Tab(), FM.GetSettings().buyList }, { "buy", "plan" }, "the Buy tab's Plan list")
    H.eq(w.Selected(), "pick:" .. second.key .. "|900", "the second pick's leather, not the first one's")
    H.eq(second.accepted ~= nil or FM.trade.picks[2].accepted ~= nil, true, "accepted, as any pick you act on")
    -- a pick the plan shown has no group for (out of its scope): its own list
    w = World()
    local out = { key = "2488", kind = "craft", extra = true, buys = { { key = "901", ah = 4, top = 70 } }, shopping = { "901" }, rank = 9 }
    w.Click(out)
    H.same({ w.Tab(), w.FM.GetSettings().buyList, (w.Rows()) }, { "buy", "selection", "901:4:70" }, "as a selection with its units")
    H.same(Errors(w), {}, "no error in the chat")
end)

H.test("Shift+click at the AH: the sniper opens with what the row buys, the AH window keeps its page (FRV-949)", function()
    for _, sniper in ipairs({ "never opened", "closed by hand", "open" }) do
        for _, page in ipairs({ "blizzard", "buy", "sell", "auctions" }) do
            for _, button in ipairs({ "LeftButton", "RightButton" }) do
                local w = World()
                local FM, env = w.FM, w.env
                local what = "sniper " .. sniper .. ", page " .. page .. ", " .. button
                if sniper ~= "never opened" then FM.ShowSnipe() end
                if sniper == "closed by hand" then FM.HideSnipe() end
                if page ~= "blizzard" then FM.AHTabSelect(page) end
                w.Run()
                H.same({ FM.SnipeShown(), FM.AHPageShown() }, { sniper == "open", page ~= "blizzard" and page or nil }, "(" .. what .. ")")
                local list = FM.GetSettings().buyList
                env.IsShiftKeyDown = function() return true end
                env.IsModifiedClick = function(name) return name == "CHATLINK" and button == "LeftButton" end
                local function Snipes(tab, row, key)
                    FM.OpenTable(tab)
                    w.Run()
                    FM.TableRowClick({ row = row }, button)
                    if tab == "latest" then
                        -- a craft asks how many items to make (FRV-1233), Enter sends their materials (craftsnipe_test.lua)
                        local dialog = env.ForeverMarketSnipeAmount
                        H.eq(FM.SnipeAmountAsked() and FM.SnipeAmountAsked().key, row.key, what .. ": the number is asked for")
                        dialog.box:SetText("5")
                        UI.Fire(dialog.box, "OnEnterPressed")
                    end
                    w.Run()
                    H.same({ FM.SnipeShown(), FM.IsSniped(key) }, { true, true }, what .. ", " .. tab .. ": sniped, the window shows")
                    H.same({ FM.AHPageShown(), FM.GetSettings().buyList }, { page ~= "blizzard" and page or nil, list }, what .. ", " .. tab .. ": the page stays")
                    FM.SnipeRemove(key)
                    if sniper ~= "open" then FM.HideSnipe() end
                end
                Snipes("picks", FM.trade.picks[1], "900")
                Snipes("latest", FM.trade.crafts[1], "900")
                Snipes("flips", { key = "901", kind = "under", units = 12, top = 80 }, "901")
                H.same(Errors(w), {}, what .. ": no error in the chat")
            end
        end
    end
end)

H.test("a row's frame at the AH: Shift let go before the mouse button still snipes, on its Amount and status icon too (FRV-949)", function()
    for _, part in ipairs({ "row", "amountHit", "status" }) do
        local w = World()
        local FM, env = w.FM, w.env
        local shift = false
        env.IsShiftKeyDown = function() return shift end
        FM.OpenTable("picks")
        w.Run()
        local frame
        for _, b in ipairs(FM.TableUI.view.list.box.rows) do
            if b.row == FM.trade.picks[1] then frame = b end
        end
        local target = part == "row" and frame or frame[part]
        local release = part == "status" and "OnMouseUp" or "OnClick"
        shift = true
        UI.Fire(target, "OnMouseDown", "LeftButton")
        shift = false
        UI.Fire(target, release, "LeftButton")
        w.Run()
        H.same({ FM.SnipeShown(), FM.IsSniped("900"), FM.AHPageShown() }, { true, true, nil }, part .. ": the sniper, not the Buy tab")
        FM.HideSnipe()
        UI.Fire(target, "OnMouseDown", "LeftButton")
        UI.Fire(target, release, "LeftButton")
        w.Run()
        H.same({ FM.SnipeShown(), FM.AHPageShown() }, { false, part ~= "amountHit" and "buy" or nil }, part .. ": a plain click as before")
        H.same(Errors(w), {}, part .. ": no error in the chat")
    end
end)

H.test("a click on any other row at the AH: the Buy tab's Selection with what the row buys", function()
    local w = World()
    local FM = w.FM
    w.ClickOn("latest", FM.trade.crafts[1])
    H.same({ w.Tab(), FM.GetSettings().buyList, (w.Rows()) }, { "buy", "selection", "900:nil:nil" }, "a craft: its material, not the item")
    H.eq(w.Selected(), "selection|900", "selected")
    w.ClickOn("flips", { key = "901", kind = "under", units = 12, top = 80 })
    H.eq((w.Rows()), "901:12:80", "a flip: its units up to its price")
    w.ClickOn("flips", { key = "901", kind = "vendor", units = 12 })
    H.eq((w.Rows()), "901:nil:nil", "a vendor flip: the item, its units come from the vendor")
    w.ClickOn("database", { key = "2488" })
    H.eq((w.Rows()), "2488:nil:nil", "an Items row: the item")
    -- Upgrades: one piece of the row's variant at its price; a set bundle its pieces, one bought before left out
    local power = { id = "7542:" .. POWER, key = "7542", bonus = POWER, name = "Champion's Greaves of Power", price = 9000 }
    w.ClickOn("upgrades", power)
    local _, row = w.Rows()
    H.same({ row.key, row.bonus, row.name, row.need, row.cheapest }, { "7542", POWER, "Champion's Greaves of Power", 1, 9000 }, "an Upgrades row")
    local sword = { id = "2488:", key = "2488", bonus = "", name = "Gladius", price = 500 }
    w.ClickOn("upgrades", { bundle = true, name = "Set", pieces = { power, { key = "901", owned = true }, sword } })
    H.eq((w.Rows()), "7542:1:nil 2488:1:nil", "a set bundle: the pieces it buys")
    -- a variant's row reads only its own listings
    FM.R().items["7542"] = { d = "", v = 1 } -- (a deep scan saw its variants)
    w.ClickOn("database", { key = "7542" })
    w.LiveAuctions("7542", { 1, 4000, 1, EAGLE }, { 2, 9500, 1, POWER }, { 3, 9900, 2, POWER })
    H.eq(#FM.live["7542"].list, 3, "(the item's own row: the answer tells every variant)")
    w.ClickOn("upgrades", power)
    w.Answer("7542")
    w.Draw()
    w.Run(0.6)
    _, row = w.Rows()
    H.same({ row.cheapest, row.listed, (w.Button()) }, { 9500, 3, "Buy 1" }, "of Power: not the cheaper other suffix")
    w.Press()
    H.same(w.ah.bids, { { 2, 9500 } }, "and buys that one")
    -- nothing to buy at the AH
    H.eq(w.ClickOn("latest", { key = "801", craft = { makes = 1, prof = "lw", reagents = {} }, parts = { { key = "900", src = "vendor" } } })
        :find("Nothing to buy on the AH for Hillman's Cloak", 1, true) ~= nil, true, "vendor materials only: the chat says so")
    H.same({ w.Tab(), Errors(w) }, { "latest", {} }, "and the tab stays")
end)

-- A recipe to learn whose pattern (Silk Cloth here) a vendor sells for 4s and the AH from 12s
local function ToLearn(key, pattern)
    pattern = pattern or "901"
    local row = Craft(key)
    local vendor = { kind = "vendor", npc = "Gina MacGregor", price = 400, where = "Gina MacGregor, Westfall", req = 0, pattern = pattern }
    row.learned = false
    row.craft.learnAll = { vendor, { kind = "ah", key = pattern, req = 0 } }
    row.craft.learn = row.craft.learnAll
    row.patternKey, row.patternPrice, row.learnRoute, row.learnCost = pattern, 1200, vendor, 400
    return row
end

H.test("a recipe to learn: its pattern first on Buying though a vendor is cheaper, who is named; alone with the rest in the bags (FRV-1333)", function()
    local w = World()
    local FM = w.FM
    local row = ToLearn("801")
    H.eq(w.ClickOn("latest", row), "", "no chat line")
    H.same({ FM.GetSettings().buyList, (w.Rows()) }, { "selection", "901:nil:nil 900:nil:nil" }, "the pattern, then the material")
    H.eq(w.Selected(), "selection|901", "the pattern is selected")
    w.Live("901", { { 1200, 3 } })
    H.eq(w.Line():find("Gina MacGregor sells it for 4s 0c", 1, true), 1, "the line names the vendor: " .. w.Line())
    local _, shown = w.Rows()
    local lines = {}
    FM.BuyTooltipLines({ AddLine = function(_, l) lines[#lines + 1] = l end, AddDoubleLine = function() end }, shown)
    H.eq(table.concat(lines, "\n"):find("Gina MacGregor sells it for", 1, true) ~= nil, true, "its tooltip too")
    w.Live("901", { { 300, 3 } })
    H.eq(w.Line():find("Gina MacGregor", 1, true), nil, "the AH at 3s now: nobody is cheaper")
    -- every material of a vendor: the pattern alone, no "Nothing to buy"
    row.parts[1].src = "vendor"
    H.same({ w.ClickOn("latest", row), (w.Rows()) }, { "", "901:nil:nil" }, "the pattern alone")
    row.patternPrice = nil
    H.eq(w.ClickOn("latest", row):find("Nothing to buy on the AH for Hillman's Cloak", 1, true) ~= nil, true, "no pattern listed: the chat says so")
    H.same(Errors(w), {}, "no error in the chat")
end)

H.test("a pick to learn at a vendor: the pattern is an extra row, outside its sums and the sniper; held, the step says so (FRV-1333)", function()
    local w = World()
    local FM = w.FM
    local pick = FM.trade.picks[1]
    local group = FM.BuyGroups("plan")[1]
    local need, steps = group.items[1].need, FM.PickBuysLeft(pick)
    local row = ToLearn(pick.key)
    FM.trade.learn, FM.trade.crafts = { row }, {}
    pick.kind = "learn"
    group = FM.BuyGroups("plan")[1]
    H.same({ group.items[1].key, group.items[1].need, group.items[1].pattern }, { "901", nil, true }, "the pattern, without a number")
    H.same({ group.items[2].key, group.items[2].need, #group.items }, { "900", need, 2 }, "the plan's purchase as before")
    H.same(FM.PickBuysLeft(pick), steps, "what the sums and the sniper read is the same")
    H.eq(FM.ShoppingList("pick", pick)[1], "901", "the click's list has it first")
    w.Click(pick)
    H.eq(w.Selected(), "pick:" .. pick.key .. "|900", "the first row with something to buy is selected")
    FM.GetSettings().buyLeftOnly = true
    w.Draw()
    H.eq((w.Rows()):find("901:nil:nil", 1, true) ~= nil, true, "not hidden by Only what is left to buy")
    -- in the mailbox: no row, and the step says to learn it
    local InMail = FM.InMail
    FM.InMail = function(key) return key == "901" and 1 or InMail(key) end
    H.eq(FM.BuyGroups("plan")[1].items[1].key, "900", "held: no row")
    H.eq(FM.PickLearnText(pick, 1, "learn at Gina MacGregor (4s)"), "learn Silk Cloth in your mailbox", "the step")
    H.same(Errors(w), {}, "no error in the chat")
end)

H.test("a pattern just bought: no second one is offered before the mailbox is opened, in the plan and a clicked recipe's list (FRV-1333)", function()
    for _, from in ipairs({ "plan", "latest" }) do
        local w = World()
        local FM = w.FM
        local pick = FM.trade.picks[1]
        local row = ToLearn(pick.key, "2488")
        FM.trade.learn, FM.trade.crafts, pick.kind = { row }, {}, "learn"
        if from == "plan" then w.Click(pick) else w.ClickOn("latest", row) end
        local pattern
        for _, r in ipairs(FM.AHPageView("buy").rowsCache or FM.TableRowsOf("buy")) do
            if r.pattern and (from == "latest" or r.group == "pick:" .. pick.key) then pattern = r end
        end
        H.eq(pattern and pattern.key, "2488", from .. ": the pattern is listed")
        FM.BuySelect(pattern)
        w.Run()
        w.LiveAuctions("2488", { 1, 1200, 1 }, { 2, 1300, 1 })
        w.Press()
        w.Run(2)
        w.Draw()
        H.same({ #w.ah.bids, FM.ItemBoughtSince("2488", 0) }, { 1, 1 }, from .. ": bought once")
        H.eq((w.Rows()):find("2488:nil", 1, true), nil, from .. ": its row is gone or needs none")
        local _, selected = w.Rows()
        H.eq(selected and selected.key, "900", from .. ": the material is next")
        H.eq(FM.PickLearnText(pick, 1, "learn at Gina MacGregor (4s)"), "learn Gladius in your mailbox", from .. ": the step")
        H.same(Errors(w), {}, from .. ": no error in the chat")
    end
end)

H.test("Favorites' Search all at the AH: the Buy tab's Favorites; away from the AH and with the tab hidden the chat says why", function()
    local w = World()
    local FM, env = w.FM, w.env
    Window.Leave(env)
    FM.OpenTable("favs")
    w.Run()
    local search = FM.TableUI.SearchFavorites
    search()
    H.eq(env.printed[#env.printed]:find("No favorites yet", 1, true) ~= nil, true, "none yet")
    FM.GetSettings().favorites = { ["900"] = true, ["901"] = true }
    search()
    w.Run()
    H.same({ w.Tab(), FM.GetSettings().buyList, (w.Rows()) }, { "buy", "favs", "900:nil:nil 901:nil:nil" }, "every favorite")
    -- away from the AH
    w.Close()
    FM.OpenTable("latest")
    w.Run()
    H.eq(w.Click({ key = "901", kind = "under", units = 2, top = 80 }):find("Open the Auction House", 1, true) ~= nil, true, "the AH closed")
    H.eq(w.Tab(), "latest", "the tab stays")
    search()
    H.eq(env.printed[#env.printed]:find("Open the Auction House", 1, true) ~= nil, true, "Favorites' button too")
end)

H.test("the Buy tab hidden: a click searches what the row buys in Blizzard's own AH window, on every tab (FRV-738)", function()
    local w = World()
    local FM, env = w.FM, w.env
    local frame, box, modes = env.AuctionHouseFrame, nil, 0
    Window.Leave(env)
    env.AuctionHouseFrameDisplayMode = { Buy = { "BrowseResultsFrame" }, ItemSell = { "ItemSellFrame" } }
    frame.displayMode = env.AuctionHouseFrameDisplayMode.ItemSell
    frame.GetDisplayMode = function(self) return self.displayMode end
    frame.SetDisplayMode = function(self, mode) self.displayMode, modes = mode, modes + 1 end
    frame.SetSearchText = function(_, text) box = text end
    -- what was searched since the last call: the names of the browse searches; the items of the last search by item ID
    local from = #w.calls
    local function Names()
        local names, ids = {}, nil
        for i = from + 1, #w.calls do
            local call = w.calls[i]
            if call.name == "SendBrowseQuery" then names[#names + 1] = call.args[1] end
            if call.name == "SearchForItemKeys" then
                ids = {}
                for _, k in ipairs(call.args[2]) do -- (gear has several keys, one after another)
                    if ids[#ids] ~= k.itemID then ids[#ids + 1] = k.itemID end
                end
            end
        end
        from = #w.calls
        return names, ids
    end
    -- (listed: a search that finds nothing goes out a second time, FRV-762)
    for _, id in ipairs({ LEATHER, 901, SWORD }) do w.List(id, { { 500, 1 } }) end
    w.List(7542, { { 9000, 1, variant = VARIANTS[POWER] } })
    FM.SetTableTabChecked("buy", false)
    w.Run()
    H.eq(FM.TableTabChecked("buy"), false, "(hidden)")
    -- every tab whose click led to the Buy tab: one item by its name, the Buy list shown once, the marketplace's tab stays
    local pick = FM.trade.picks[2]
    local power = { id = "7542:" .. POWER, key = "7542", bonus = POWER, name = "Champion's Greaves of Power", price = 9000 }
    for _, case in ipairs({ { "picks", pick, NAMES["900"] }, { "latest", FM.trade.crafts[1], NAMES["900"] },
        { "flips", { key = "901", kind = "under", units = 12, top = 80 }, NAMES["901"] }, { "database", { key = "2488" }, NAMES["2488"] },
        { "upgrades", power, "Champion's Greaves of Power" } }) do
        box = nil
        w.Settle()
        H.eq(w.ClickOn(case[1], case[2]), "", case[1] .. ": no chat line")
        H.same({ (Names()), box, w.Tab() }, { { case[3] }, case[3], case[1] }, case[1] .. ": searched by name")
    end
    H.eq(modes, 1, "Blizzard's Buy list shown once")
    H.eq(pick.accepted ~= nil or FM.trade.picks[2].accepted ~= nil, true, "the pick is accepted, as on the Buy tab")
    -- several items: one search by item ID
    w.Settle()
    w.ClickOn("upgrades", { bundle = true, name = "Set", pieces = { power, { key = "2488", name = "Gladius", bonus = "", price = 500 } } })
    local names, ids = Names()
    H.same({ names, ids, box }, { {}, { 7542, 2488 }, "" }, "a set bundle: its pieces, the box empty")
    FM.GetSettings().favorites = { ["901"] = true, ["900"] = true }
    w.Settle()
    FM.TableUI.SearchFavorites()
    names, ids = Names()
    H.same({ ids, w.Tab() }, { { 900, 901 }, "upgrades" }, "Favorites' Search all at the AH")
    -- the row's hint says so
    H.same({ FM.GuideHint("row.search"), FM.GuideHint("row.snipe", "snipe") }, { "LMB: search it on the AH", "Shift+LMB: snipe" }, "the hints")
    -- nothing to buy, and away from the AH: the chat says so, never that Buy is hidden
    H.eq(w.ClickOn("latest", { key = "801", craft = { makes = 1, prof = "lw", reagents = {} }, parts = { { key = "900", src = "vendor" } } })
        :find("Nothing to buy on the AH for Hillman's Cloak", 1, true) ~= nil, true, "vendor materials only")
    w.Close()
    Names()
    H.eq(w.ClickOn("latest", FM.trade.crafts[1]):find("Open the Auction House to search it.", 1, true) ~= nil, true, "the AH closed")
    names, ids = Names()
    H.same({ names, ids }, { {}, nil }, "nothing searched")
    H.same(Errors(w), {}, "no error")
    -- shown again: the Buy tab's hint is back
    FM.SetTableTabChecked("buy", true)
    H.eq(FM.GuideHint("row.search"), "LMB: buy it on the Buying tab", "the tab shown")
end)

H.test("the Buy button: a commodity at one click, a second one when dearer; then the next pick's row", function()
    local w = World()
    local FM, env, ah = w.FM, w.env, w.ah
    w.Run(1) -- (a purchase in the login's own second is none since it)
    w.Click(FM.trade.picks[1])
    local _, row = w.Rows()
    local need, top = row.need, row.upTo
    H.eq(need > 1 and top >= 1000, true, "(the pick buys leather)")
    H.same({ w.Button() }, { "Buy", false }, "before a live answer")
    w.Live("900", { { 990, 5 }, { 1000, 100000 } })
    H.same({ w.Button() }, { "Buy " .. need, true }, "the Need of the row")
    local total = 5 * 990 + (need - 5) * 1000
    w.Press()
    w.Press()
    H.same(ah.started, { { LEATHER, need } }, "one call, also for a double click")
    H.same({ w.Button() }, { "Buying...", false }, "waiting")
    w.Quote(total, need)
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    w.Run(0.3) -- (the list is drawn again)
    H.same(ah.confirmed, { { LEATHER, need } }, "bought at the total shown")
    H.eq(w.Line():find("Bought " .. need .. " Heavy Leather for", 1, true) ~= nil, true, "the bar says so: " .. w.Line())
    -- its Need is 0: the second pick's leather is next, on the same button, at the prices that are left
    local rows
    rows, row = w.Rows()
    H.same({ w.Tab(), row and row.group }, { "buy", "pick:" .. FM.trade.picks[2].key }, "the next pick's row, the list stays: " .. rows)
    H.same({ row.cheapest, row.listed }, { 1000, 100005 - need }, "Cheapest and Listed less what you bought")
    local next = row.need
    H.same({ w.Button() }, { "Buy", false }, "its button, off while the list from before the purchase is checked again")
    w.Press()
    H.eq(#ah.started, 1, "a double click does not buy the next item")
    H.eq(w.Until(function() return (select(2, w.Button())) end, 3), true, "the tab checks it by itself")
    H.same({ w.Button() }, { "Buy " .. next, true }, "then it can be bought without a search of yours")
    -- dearer than shown, within Up to
    w.Live("900", { { 990, 20 }, { 1000, 100000 } })
    w.Press()
    w.Quote(next * 1000, next) -- the 20 cheaper ones went to someone else
    local text, on = w.Button()
    H.same({ #ah.confirmed, text:gsub("%s", ""), on },
        { 1, ("Confirm " .. FM.FormatMoney(next * 1000)):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s", ""), false }, "the new total on the button")
    w.Press()
    H.eq(#ah.confirmed, 1, "a double click does not take it")
    H.eq(w.bar.units.enabled, false, "Units are locked: Confirm buys what was asked for")
    w.Run(0.6)
    H.eq(select(2, w.Button()), true, "half a second later the button is on")
    w.List(LEATHER, {}) -- (by now they all went to others)
    w.Press()
    H.eq(#ah.confirmed, 2, "the second click confirms")
    w.Till("COMMODITY_PURCHASE_FAILED")
    w.Run()
    H.eq(w.Line():find("Nothing bought", 1, true) ~= nil, true, "refused: " .. w.Line())
    _, row = w.Rows()
    H.eq(row.need, next, "its Need stays")
    -- above Up to: nothing is bought
    w.Live("900", { { 1000, 100000 } })
    w.Press()
    w.Quote(next * 90000, next)
    w.Run()
    H.same({ #ah.confirmed, w.Line():find("above your Up to", 1, true) ~= nil }, { 2, true }, "above Up to: " .. w.Line())
    H.same(Errors(w), {}, "no error in the chat")
end)

H.test("a dearer total that comes after another row was chosen or the tab was hidden buys nothing and holds nothing", function()
    local w = World()
    local FM, env, ah = w.FM, w.env, w.ah
    FM.BuyShowSelection("Two", { { key = "900", need = 10, upTo = 200 }, { key = "901", need = 4, upTo = 300 } })
    w.Run()
    w.Live("900", { { 100, 50 } })
    w.Live("901", { { 250, 50 } })
    H.eq(w.Selected(), "selection|900", "(leather)")
    -- another row before the price came
    w.Press()
    w.Select("901")
    w.Quote(1500, 10)
    w.Run(0.6)
    H.eq(FM.PurchasePending(), nil, "leather's dearer price is given up")
    H.same({ (w.Button()) }, { "Buy 4" }, "the button is the new row's")
    H.eq(w.Line():find("10 Heavy Leather: Nothing bought: the AH asked", 1, true) ~= nil, true, "and the bar names what was not bought: " .. w.Line())
    H.same({ #ah.confirmed, ah.cancelled }, { 0, 1 }, "cancelled")
    -- at the total shown it is what you clicked, whatever row you see by then
    w.Select("900")
    w.Live("900", { { 100, 50 } })
    w.Press()
    w.Select("901")
    w.Quote(1000, 10)
    H.same(ah.confirmed, { { LEATHER, 10 } }, "bought at the total shown")
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    w.Run()
    H.eq(w.Selected(), "selection|901", "the row you chose stays")
    -- a search typed: the row leaves the list, before the price came and while it waits for the click
    for _, waits in ipairs({ false, true }) do
        local what = waits and "Confirm waits: " or "before the price: "
        FM.BuyShowSelection("Two", { { key = "900", need = 10, upTo = 200 }, { key = "901", need = 4, upTo = 300 } })
        w.Run(0.6)
        w.Live("900", { { 100, 50 } })
        if not waits then w.nextLate.quote = 3 end
        w.Press()
        if waits then
            -- a new plan changes the row meanwhile: the bar keeps what the purchase was asked for
            local _, row = w.Rows()
            row.need, row.upTo = 3, 120
            w.FM.BuyShow(FM.AHPageView("buy").frame, true)
            H.same({ w.bar.units:GetText(), FM.BuyForm(row).upTo }, { "10", 200 }, what .. "Units and Up to of the purchase")
            w.Quote(1500, 10)
            w.Run(0.6)
            H.eq(select(2, w.Button()), true, what .. "(the button is on)")
        end
        local search = FM.AHPageView("buy").frame.search
        search:SetFocus()
        UI.Type(search, "silk")
        w.Run(0.6)
        H.eq((w.Rows()):find("900", 1, true), nil, what .. "(leather is off the list)")
        if not waits then
            H.eq(w.Line():find("Buying 10 Heavy Leather", 1, true) ~= nil, true, what .. "still on its way: " .. w.Line())
            w.Quote(1500, 10)
            w.Run(0.6)
            H.eq(w.Line():find("10 Heavy Leather: Nothing bought", 1, true) ~= nil, true, what .. "the bar names it: " .. w.Line())
        end
        H.same({ FM.PurchasePending(), w.Button() }, { nil, "Buy", false }, what .. "given up, no Confirm")
        w.Press()
        H.eq(#ah.confirmed, 1, what .. "a click buys nothing")
        search:ClearFocus()
    end
    -- the tab hidden before the price came
    FM.BuyShowSelection("One", { { key = "901", need = 4, upTo = 300 } })
    w.Run()
    w.Live("901", { { 250, 50 } })
    w.Press()
    Window.Leave(env)
    w.Run()
    w.Quote(1100, 4)
    w.Run()
    H.same({ FM.PurchasePending(), FM.PurchaseHoldsSniper() }, { nil, nil }, "given up, the sniper is free")
    H.eq(#ah.confirmed, 1, "nothing bought")
    H.same(Errors(w), {}, "no error in the chat")
end)

H.test("the first batch of a longer answer: \"60+\" listed, no word of \"Only\" unless it reaches above Up to (FRV-899)", function()
    local w = World()
    local FM, env = w.FM, w.env
    local listed
    for _, col in ipairs(FM.BUY_COLUMNS) do if col.title == "Listed" then listed = col.text end end
    -- 10 at 10s, 20 at 11s, 30 at 12s and more dearer ones, of an answer that is all there is (full) or its first batch; what
    -- the tab says
    w.List(LEATHER, { { 1000, 10 }, { 1100, 20 }, { 1200, 30 }, { 9000, 40 } })
    local function Says(upTo, full)
        w.o.batch.commodity = not full and 3 or nil
        if full then w.List(LEATHER, { { 1000, 10 }, { 1100, 20 }, { 1200, 30 } }) end
        FM.BuyShowSelection("Leather", { { key = "900", need = 500, upTo = upTo } })
        w.Run()
        w.Answer("900")
        w.Run(0.6)
        local _, row = w.Rows()
        local info = w.page.frame.buyPanel.info:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        return { listed(row), info:match("(%S+ listed)"), (w.Button()), w.Line():match("^(.-)%s+·") }
    end
    local PART = "60 at or under Up to in the part the AH sent"
    H.same(Says(2000, false), { "60+", "60+ listed", "Buy 60", PART }, "a first batch: more may be listed under Up to")
    H.same(Says(1200, false), { "60+", "60+ listed", "Buy 60", PART }, "also at its last price")
    H.same(Says(1199, false), { "60+", "60+ listed", "Buy 30", "Only 30 at or under Up to" }, "it reaches above Up to: 30 are all")
    H.same(Says(2000, true), { "60", "60 listed", "Buy 60", "Only 60 at or under Up to" }, "a full answer")
    H.same(Errors(w), {}, "no error in the chat")
end)

H.test("the Buy button is off with a reason: old prices, combat, nothing at or under Up to, the sniper; units by gold", function()
    local w = World()
    local FM, env = w.FM, w.env
    FM.GetSettings().favorites = { ["900"] = true }
    FM.BuyShowList("favs")
    w.Run()
    H.same({ w.Button(), w.Line() }, { "Buy", w.Line() }, "nothing selected")
    H.eq(w.Line():find("Select a row", 1, true) ~= nil, true, "says to select one")
    w.Select("900")
    w.Live("900", { { 100, 5 }, { 110, 10 }, { 150, 20 } })
    local function Type(box, text)
        box:SetFocus()
        UI.Type(box, text)
    end
    Type(w.bar.units, "30")
    FM.BuyForm(select(2, w.Rows())).upTo, FM.BuyForm(select(2, w.Rows())).upToSet = 120, true
    w.Draw()
    H.same({ w.Button() }, { "Buy 15", true }, "30 typed, 15 at or under Up to")
    H.eq(w.Line():find("Only 15 at or under Up to", 1, true) ~= nil, true, w.Line())
    w.money = 750 -- 5 at 100 and 2 of 110
    env.FireEvent("PLAYER_MONEY")
    H.same({ w.Button(), w.Line():find("Your gold pays 7", 1, true) ~= nil }, { "Buy 7", true }, "what your gold pays: " .. w.Line())
    w.money = 50
    env.FireEvent("PLAYER_MONEY")
    H.same({ w.Button(), w.Line():find("Your gold does not pay one unit", 1, true) ~= nil }, { "Buy", true }, w.Line())
    w.money = 1000000
    FM.BuyForm(select(2, w.Rows())).upTo = 90
    w.Draw()
    H.same({ w.Button() }, { "Buy", false }, "none at or under 90c")
    H.eq(w.Line():find("Nothing of others at or under Up to", 1, true) ~= nil, true, w.Line())
    FM.BuyForm(select(2, w.Rows())).upTo = 120
    w.combat = true
    env.FireEvent("PLAYER_REGEN_DISABLED")
    H.same({ w.Button() }, { "Buy", false }, "in combat")
    w.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.same({ w.Button() }, { "Buy 15", true }, "after it")
    -- the sniper's purchase waits
    local busy = FM.SnipeBusyReason
    FM.SnipeBusyReason = function() return "the sniper's purchase waits for its answer" end
    w.Draw()
    H.same({ w.Button(), w.Line():find("Buy waits: the sniper's purchase", 1, true) ~= nil }, { "Buy", true }, w.Line())
    FM.SnipeBusyReason = busy
    w.Draw()
    -- ten minutes later: still on (FRV-934). Typed units go down with a purchase
    w.Run(600)
    w.bar.units:ClearFocus()
    w.Draw()
    H.same({ w.Button() }, { "Buy 15", true }, "old prices can be bought at")
    w.Live("900", { { 100, 50 } })
    w.Press()
    H.same(w.ah.started, { { LEATHER, 30 } }, "30 typed")
    w.Quote(3000, 30)
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    w.Run()
    H.same({ FM.BuyForm(select(2, w.Rows())).units, w.Button() }, { 1, "Buy 1", false }, "bought: back to the row's own")
    w.Press()
    H.eq(#w.ah.started, 1, "a double click buys once, also on a row without a Need")
    w.Run(0.6)
    w.Press()
    H.eq(#w.ah.started, 2, "a later click buys again")
end)

H.test("the Buy button: an item sold per auction, one per click; the one clicked; one not found waits for a newer list", function()
    local w = World()
    local FM, env, ah = w.FM, w.env, w.ah
    FM.BuyShowSelection("Flips", { { key = "2488", need = 3, upTo = 600 }, { key = "900", need = 5, upTo = 1000 } })
    w.Run()
    H.eq(w.Selected(), "selection|2488", "the first row")
    w.LiveAuctions("2488", { 11, 500, 1 }, { 10, 500, 1 }, { 12, 520, 1 }, { 13, 540, 1 }, { 14, 900, 1 })
    H.same({ w.Button() }, { "Buy 1", true }, "one auction")
    H.eq(w.Line():find("one per click, 3 to go", 1, true) ~= nil, true, w.Line())
    w.Press()
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    w.Run()
    w.OtherBuys(10) -- the other one of that price went to somebody else
    w.Press()
    H.same(ah.bids, { { 11, 500 }, { 10, 500 } }, "clicks on one spot: the next of that price")
    w.Till("AUCTION_HOUSE_SHOW_ERROR")
    local _, row = w.Rows()
    H.eq(row.need, 2, "one bought")
    H.eq(w.Line(), "The AH did not find that auction. The list is checked before anything else is bought.", "what happened")
    -- the panel: its line is grey; nothing is bought until a newer list tells
    local lines = FM.BuyListingLines(row.p, nil, nil, true)
    H.same({ lines[1].auctionID, lines[1].state, lines[2].state, w.Button() }, { 10, "unsure", "buy", "Buy", false }, "grey, Buy off")
    H.eq(FM.BuyLineClick(lines[1]), false, "it cannot be chosen")
    w.Press()
    H.eq(#ah.bids, 2, "and nothing else is bought meanwhile")
    w.Run(1)
    w.LiveAuctions("2488", { 12, 520, 1 }, { 13, 540, 1 }, { 14, 900, 1 })
    w.Run(0.6)
    w.Draw()
    H.same({ w.Button() }, { "Buy 1", true }, "the list without it: the next one")
    H.eq(w.Line():find("Not bought: it is not listed any more, and your gold is still there.", 1, true), 1, w.Line())
    -- a click on a line chooses the auction
    _, row = w.Rows()
    lines = FM.BuyListingLines(row.p, nil, nil, true)
    H.eq(FM.BuyLineClick(lines[2]), true, "13 chosen")
    w.Press()
    H.same(ah.bids[3], { 13, 540 }, "the one clicked")
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    w.Run()
    w.Press()
    H.eq(#ah.bids, 3, "the selection is bought: no click meant for it buys the cheapest")
    w.Run(0.6)
    w.Press()
    H.same(ah.bids[4], { 12, 520 }, "half a second later the cheapest again")
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    w.Run()
    H.same({ w.Selected(), FM.ItemBoughtSince("2488", 0) }, { "selection|900", 3 }, "3 bought: the next row")
    H.same(Errors(w), {}, "no error in the chat")
end)

H.test("the Buy button: no answer, dropped, not found: the bar says so until the next click, the same auction is bought (FRV-1034)", function()
    local w = World()
    local FM, env, ah = w.FM, w.env, w.ah
    FM.BuyShowSelection("Sword", { { key = "2488", need = 1, upTo = 600 } })
    w.Run()
    local function List()
        w.LiveAuctions("2488", { 11, 500, 1 }, { 12, 520, 1 })
        w.Run(0.6)
        w.Draw()
    end
    local function State(i) return FM.buyState.lines[i].state end
    List()
    w.nextLost.bid, w.o.lost.search = true, 1 -- no search is answered either
    w.Press()
    w.Run(10.1)
    w.Draw()
    H.same({ State(1), w.Line(), w.Button() }, { "unsure",
        "No answer from the AH yet. The list is checked before anything else is bought.", "Buy", false }, "no answer")
    w.Run(15)
    w.Draw()
    H.eq(w.Line():find("No answer from the AH yet.", 1, true), 1, "it stays: " .. w.Line())
    w.Press()
    H.eq(#ah.bids, 1, "Need 1: no other auction meanwhile")
    w.o.lost.search = 0
    List()
    H.same({ State(1), w.Button() }, { "buy", "Buy 1", true }, "still listed: Buy is on for it")
    H.eq(w.Line():find("Not bought: no answer came. It is still listed: Buy tries it again.", 1, true), 1, "the bar: " .. w.Line())
    H.eq(FM.BuyLineTip(FM.buyState.lines[1]):find("Your last click did not buy it, and the AH still lists it.", 1, true) ~= nil, true, "its line's tooltip")
    w.Run(20)
    List()
    H.eq(w.Line():find("Not bought: no answer came. It is still listed: Buy tries it again.  ·  Next: ", 1, true), 1, "until the next click: " .. w.Line())
    -- the client drops it: free at once
    w.PressDropped()
    H.same(ah.bids[2], { 11, 500 }, "the same auction")
    w.Run(0.6)
    w.Draw()
    H.same({ State(1), (w.Line():match("^[^·]+again%.")), w.Button() }, { "buy", "The AH dropped it, click again.", "Buy 1", true }, "dropped")
    -- not found, twice: the next one is offered, the first only by hand
    for try = 1, 2 do
        w.PressRefused(NOT_FOUND)
        H.eq(ah.bids[2 + try][1], 11, "try " .. try)
        w.Run(1.1)
        List()
    end
    H.eq(w.Line():find("Not bought: the AH lists it but does not find it. Buy leaves it out until you click it on the right.", 1, true), 1, w.Line())
    H.eq(FM.buyState.offer.auction.auctionID, 12, "the next one")
    H.eq(FM.BuyLineClick(FM.buyState.lines[1]), true, "clicked by hand")
    w.Run(0.6)
    w.Draw()
    H.eq(FM.buyState.offer.auction.auctionID, 11, "it is tried again")
    w.Press()
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    w.Run()
    H.same({ #ah.bids, FM.ItemBoughtSince("2488", 0) }, { 5, 1 }, "one bought for Need 1")
    H.same(Errors(w), {}, "no error in the chat")
end)

H.test("the Buy button: \"click again\" is for the auction you clicked, a late \"bought\" counts beside another try, no word stays that is over (FRV-1034)", function()
    local function Start()
        local w = World()
        w.FM.BuyShowSelection("Sword", { { key = "2488", need = 1, upTo = 600 } })
        w.Run()
        function w.Lists(...)
            w.LiveAuctions("2488", ...)
            w.Run(0.6)
            w.Draw()
        end
        function w.Next() return w.FM.buyState.offer and w.FM.buyState.offer.auction.auctionID end
        return w
    end
    local A, B, C = { 11, 500, 1 }, { 12, 520, 1 }, { 13, 540, 1 }
    -- one the server did not find twice, chosen by hand, and the client drops the click
    local w = Start()
    local FM, env, ah = w.FM, w.env, w.ah
    w.Lists(A, B)
    for _ = 1, 2 do
        w.PressRefused(NOT_FOUND)
        w.Run(1.1)
        w.Lists(A, B)
    end
    H.eq(w.Next(), 12, "(left out)")
    FM.BuyLineClick(FM.buyState.lines[1])
    w.Run(0.6)
    w.Draw()
    w.PressDropped()
    w.Run(0.6)
    w.Draw()
    H.same({ w.Line():match("^[^·]+again%."), w.Next() }, { "The AH dropped it, click again.", 11 }, "the same one, not the dearer next")
    -- not found once more: left out again
    w.PressRefused(NOT_FOUND)
    w.Run(1.1)
    w.Lists(A, B)
    H.same({ ah.bids[#ah.bids][1], w.Next() }, { 11, 12 }, "tried, and left out again")
    -- the first try is bought late while the second one is not decided: Need 1 is met
    w = Start()
    FM, env, ah = w.FM, w.env, w.ah
    w.Lists(A, B)
    w.nextLost.bid = true
    w.Press()
    w.Run(10.1)
    w.Lists(B)
    w.PressRefused(OTHER_ERROR)
    w.Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 11) -- (by hand: at the test AH an auction bought late is listed until then)
    local _, row = w.Rows()
    H.eq(row == nil or row.need == 0, true, "it is taken off Need at once")
    w.Run(1.1)
    w.Lists(B, C)
    w.Press()
    H.same({ #ah.bids, FM.ItemBoughtSince("2488", 0) }, { 2, 1 }, "no second one is bought")
    -- still listed, then not any more: the bar does not go on saying that Buy tries it again
    w = Start()
    FM, env, ah = w.FM, w.env, w.ah
    w.Lists(A, B)
    w.nextLost.bid = true
    w.Press()
    w.Run(10.1)
    w.Lists(A, B)
    H.eq(w.Line():find("It is still listed: Buy tries it again.", 1, true) ~= nil, true, w.Line())
    w.hasty = true -- a click right after the answer
    w.LiveAuctions("2488", B)
    w.Press()
    H.eq(#ah.bids, 1, "a click meant for it buys no other")
    H.eq(w.Line(), "The bar just changed: look at it, then click again.", "and the bar says why")
    w.Run(1.1)
    w.Draw()
    H.same({ w.Line():find("Not bought: it is not listed any more.", 1, true), w.Next() }, { 1, 12 }, w.Line())
    H.same(Errors(w), {}, "no error in the chat")
end)

H.test("a click on a line of the panel: a price level sets Units and Up to, an auction above Up to is bought all the same (FRV-730)", function()
    local w = World()
    local FM, env, ah = w.FM, w.env, w.ah
    FM.BuyShowSelection("Two", { { key = "900", need = 12, upTo = 100 }, { key = "2488", need = 3, upTo = 500 } })
    w.Run()
    w.Select("900")
    w.Live("900", { { 100, 5 }, { 110, 10 }, { 150, 20 } })
    local function Lines() return FM.BuyListingLines((FM.BuyPriceOf(FM.buyState.selKey)), nil, nil, true) end
    local function Form() return FM.BuyForm(select(2, w.Rows())) end
    H.same({ w.Button() }, { "Buy 5", true }, "(5 at or under Up to)")
    H.eq(FM.BuyLineClick(Lines()[2]), true, "down to 1s 10c")
    H.same({ Form().units, Form().upTo, w.Button() }, { 12, 110, "Buy 12", true }, "15 units there, at most the row's Need")
    H.eq(w.bar.units:GetText(), "12", "the box shows it")
    env.IsShiftKeyDown = function() return true end
    FM.BuyLineClick(Lines()[2])
    H.same({ Form().units, w.Button() }, { 15, "Buy 15", true }, "Shift held: all of them")
    env.IsShiftKeyDown = function() return false end
    FM.BuyLineClick(Lines()[1])
    H.same({ Form().units, Form().upTo }, { 5, 100 }, "the cheapest level: its units")
    -- not while a purchase is on its way
    w.Press()
    H.same({ FM.BuyLineClick(Lines()[3]), Form().units }, { false, 5 }, "the bar shows what was asked for")
    H.eq(w.Line(), "A purchase is on its way: choose again when it is answered.", "and says so")
    w.Quote(500, 5)
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    w.Run(1)
    -- a favorite has no Need: the whole level
    FM.GetSettings().favorites = { ["900"] = true }
    FM.BuyShowList("favs")
    w.Run()
    w.Select("900")
    w.Live("900", { { 100, 5 }, { 110, 10 }, { 150, 20 } })
    FM.BuyLineClick(Lines()[3])
    H.same({ Form().units, Form().upTo }, { 35, 150 }, "no Need: every unit down to it")
    -- an item sold per auction
    FM.BuyShowSelection("Gladius", { { key = "2488", need = 3, upTo = 500 } })
    w.Run()
    w.LiveAuctions("2488", { 11, 500, 1 }, { 12, 520, 1 }, { 13, 700, 1 })
    FM.BuyLineClick(Lines()[3])
    H.eq(w.Line():find("Next: ", 1, true) ~= nil and FM.buyState.offer.auction.auctionID, 13, "the one clicked, above Up to")
    H.eq(FM.MoneyInput.Read(w.bar.upTo), 700, "Up to shows its price")
    w.UpToChanged()
    H.eq(Form().upTo, 500, "nobody typed it: the row's own stays under it")
    H.eq(FM.BuyLineClick(Lines()[3], "RightButton"), true, "unselected")
    w.UpToChanged()
    H.same({ w.Button(), w.Line(), FM.MoneyInput.Read(w.bar.upTo) }, { "Buy", "Nothing selected: click an auction on the right.", 500 },
        "none selected: nothing to buy, the row's Up to")
    FM.BuyLineClick(Lines()[3])
    w.UpToChanged()
    w.Press()
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    w.Run()
    w.UpToChanged()
    H.same({ ah.bids, FM.buyState.offer.auction.auctionID, FM.MoneyInput.Read(w.bar.upTo) }, { { { 13, 700 } }, 11, 500 }, "bought, then the cheapest again")
    -- the one clicked is missing from the next answer: none above the row's Up to in its place, and no click at once
    w.LiveAuctions("2488", { 12, 520, 1 }, { 14, 700, 1 })
    H.same({ w.Button() }, { "Buy", false }, "(none at or under Up to)")
    FM.BuyLineClick(Lines()[2])
    H.same({ w.Button() }, { "Buy 1", true }, "(14, above Up to)")
    local bids = #ah.bids
    w.hasty = true -- clicks right after an answer
    w.LiveAuctions("2488", { 12, 520, 1 })
    w.UpToChanged()
    w.Press()
    H.same({ #ah.bids - bids, w.Button() }, { 0, "Buy", false }, "14 is gone: 12 is not bought for it")
    H.same({ FM.buyState.picked, FM.MoneyInput.Read(w.bar.upTo) }, { nil, 500 }, "the row's Up to is back")
    w.LiveAuctions("2488", { 15, 500, 1 }, { 16, 700, 1 })
    w.Run(0.6)
    w.Draw()
    FM.BuyLineClick(Lines()[2])
    w.LiveAuctions("2488", { 15, 500, 1 })
    w.Press()
    H.eq(#ah.bids, bids, "nor the cheapest by a click meant for it")
    w.Run(0.6)
    w.Press()
    H.same(ah.bids[#ah.bids], { 15, 500 }, "half a second later")
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    w.Run()
    -- a typed price counts
    FM.MoneyInput.Write(w.bar.upTo, 650)
    w.UpToChanged()
    H.eq(Form().upTo, 650, "typed")
    -- lines that take no click say why; those that do, what it does
    for state, text in pairs({ own = "Your own auction.", old = "A snapshot's price. Refresh checks it live.",
        buy = "Shift+RMB: while it is green", level = "LMB: buy down to this price", others = "not what this row buys" }) do
        H.eq((FM.BuyLineTip({ state = state }) or ""):find(text, 1, true) ~= nil, true, state .. ": " .. tostring(FM.BuyLineTip({ state = state })))
        if state ~= "buy" and state ~= "level" then H.eq(FM.BuyLineClick({ state = state }), false, state .. " takes no click") end
    end
    H.same(Errors(w), {}, "no error in the chat")
end)

H.test("a row without an Up to: the next click never buys a dearer listing by itself (FRV-729)", function()
    local w = World()
    local FM, env, ah = w.FM, w.env, w.ah
    FM.GetSettings().favorites = { ["2488"] = true, ["900"] = true }
    FM.BuyShowList("favs")
    w.Run()
    w.Select("2488")
    w.LiveAuctions("2488", { 11, 500, 1 }, { 12, 5000, 1 })
    w.UpToChanged()
    H.same({ w.Button(), FM.MoneyInput.Read(w.bar.upTo) }, { "Buy 1", 500 }, "(the cheapest)")
    w.Press()
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    w.Run()
    w.UpToChanged()
    w.Press()
    H.same({ #ah.bids, w.Button() }, { 1, "Buy", false }, "bought: the one at 50s is not next")
    -- a click on its line, or on the row again, takes it
    w.Select("2488")
    w.Draw()
    H.same({ w.Button() }, { "Buy 1", true }, "the row clicked again: the cheapest now")
    -- the cheapest one gone in a new answer
    w.LiveAuctions("2488", { 13, 400, 1 }, { 12, 5000, 1 })
    w.Select("2488")
    w.Draw()
    H.eq(FM.MoneyInput.Read(w.bar.upTo), 400, "(13)")
    w.LiveAuctions("2488", { 12, 5000, 1 })
    w.Press()
    H.same({ #ah.bids, w.Button() }, { 1, "Buy", false }, "not the dearer one")
    -- a stackable good the same; a click on the row again checks it: the cheapest then
    w.Select("900")
    w.Live("900", { { 100, 5 }, { 900, 5 } })
    w.Live("900", { { 900, 5 } })
    w.Press()
    H.same({ #ah.started, w.Button() }, { 0, "Buy", false }, "dearer units")
    w.Run(60)
    w.Draw()
    H.same({ w.Button() }, { "Buy", false }, "a minute later too")
    w.Live("900", { { 900, 5 } })
    H.same({ w.Button() }, { "Buy", false }, "another search's answer raises nothing")
    w.Run(60)
    w.Select("900")
    w.Live("900", { { 900, 5 } })
    H.same({ w.Button(), FM.MoneyInput.Read(w.bar.upTo) }, { "Buy 1", 900 }, "checked again: the cheapest then")
end)

H.test("a row without an Up to: a purchase as its price turns a minute old, and an answer the list shows late (FRV-729)", function()
    local w = World()
    local FM, env, ah = w.FM, w.env, w.ah
    FM.GetSettings().favorites = { ["2488"] = true, ["900"] = true }
    FM.BuyShowList("favs")
    w.Run()
    w.hasty = true
    w.Select("2488")
    w.LiveAuctions("2488", { 11, 500, 1 }, { 12, 5000, 1 })
    w.Run(0.6)
    w.Run(58)
    w.Draw()
    w.Press()
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    w.Run(3)
    w.Run(2)
    w.Draw()
    w.LiveAuctions("2488", { 12, 5000, 1 })
    w.Run(0.6)
    w.Draw()
    w.Press()
    H.same({ #ah.bids, w.Button() }, { 1, "Buy", false }, "the check after the purchase raises nothing")
    -- Refresh does, off for a moment
    w.Run(2)
    w.Draw()
    UI.Fire(FM.AHPageView("buy").frame.buyPanel.refresh, "OnClick")
    w.LiveAuctions("2488", { 12, 5000, 1 })
    H.same({ w.Button() }, { "Buy 1", false }, "Refresh: at the price now, a moment later")
    w.Press()
    H.eq(#ah.bids, 1, "no click meant for the last price")
    w.Run(0.6)
    w.Draw()
    H.same({ w.Button() }, { "Buy 1", true }, "then on")
    -- the row clicked again: the bar is drawn with the answer before the list is
    w.Select("900")
    w.Live("900", { { 100, 5 } })
    w.Run(61)
    w.Draw()
    w.Select("900")
    H.same({ w.Button() }, { "Buy", false }, "(old, checked again)")
    w.List(LEATHER, { { 900, 5 } })
    w.Answer("900")
    FM.BuyUpdateBar()
    w.Draw()
    w.Press()
    H.eq(#ah.started, 0, "dearer than what the bar showed: no click for a moment")
    w.Run(0.6)
    w.Press()
    H.eq(#ah.started, 1, "the next one does")
end)

H.test("a row without an Up to: Buy clicked on an answer the list does not show yet; the row clicked during a purchase (FRV-729)", function()
    local w = World()
    local FM, env, ah = w.FM, w.env, w.ah
    FM.GetSettings().favorites = { ["2488"] = true }
    FM.BuyShowList("favs")
    w.Run()
    w.hasty = true
    w.Select("2488")
    local rows = FM.AHPageView("buy").rowsCache
    local refresh = FM.RefreshTable
    FM.RefreshTable = function() end -- (the list comes later)
    w.Auctions("2488", { 11, 500, 1 }, { 12, 5000, 1 })
    w.Answer("2488")
    FM.BuyUpdateBar()
    H.eq(FM.AHPageView("buy").rowsCache, rows, "(the old rows)")
    w.Run(0.6)
    w.Press()
    H.same(ah.bids[1], { 11, 500 }, "the cheapest")
    FM.RefreshTable = refresh
    w.Draw()
    w.Select("2488")
    w.Draw()
    H.eq(FM.MoneyInput.Read(w.bar.upTo), 500, "clicked during the purchase: Up to stays")
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    w.Run(0.6)
    w.Draw()
    w.Press()
    H.same({ #ah.bids, w.Button() }, { 1, "Buy", false }, "the one at 50s is not next")
end)

-- Answers, redraws, clicks, purchases and time in any order: with nothing asked for since the last purchase, the next one
-- costs at most what Up to was then, and every one at most what the bar showed
H.test("a row without an Up to: random steps never buy above the last purchase's Up to unasked (FRV-729)", function()
    local seeds, steps, bought = tonumber(os.getenv("FM_BUY_SEEDS")) or 12, 120, 0
    for seed = 1, seeds do
        math.randomseed(seed)
        local w = World()
        local FM, env, ah = w.FM, w.env, w.ah
        FM.GetSettings().favorites = { ["2488"] = true }
        FM.BuyShowList("favs")
        w.Run()
        w.Select("2488")
        local id, limit, log = 100, nil, {}
        local kinds = {
            answer = function() -- the AH changed: some gone, some new; the AddOn does not always see it at once
                for _, a in ipairs(w.server.Truth(SWORD)) do if math.random(3) == 1 then w.OtherCancels(a.id) end end
                for _ = 1, math.random(0, 3) do
                    id = id + 1
                    w.OtherPosts(SWORD, math.random(3, 90) * 100, 1, nil, { id = id, bid = false })
                end
                if math.random(4) > 1 and w.server.Truth(SWORD)[1] then w.Answer("2488") end
                if math.random(2) == 1 then FM.BuyUpdateBar() end
            end,
            bar = function() FM.BuyUpdateBar() end,
            late = function() if w.UpToChanged then w.UpToChanged() end end,
            drive = function() FM.BuyDrive() end,
            wait = function() w.Run(math.random(1, 9) / 10) end,
            long = function()
                w.o.frame = 0.5
                w.Run(math.random(20, 70))
                w.o.frame = 0.1
            end,
            draw = function() w.Draw() end,
            done = function() w.Until(function() return not FM.PurchasePending() end, 12) end,
            refresh = function()
                UI.Fire(FM.AHPageView("buy").frame.buyPanel.refresh, "OnClick")
                limit = nil
            end,
            select = function()
                if FM.PurchasePending() then return end
                w.Select("2488")
                limit = nil
            end,
            press = function()
                local shown, n = FM.MoneyInput.Read(w.bar.upTo), #ah.bids
                w.Press()
                if #ah.bids == n then return end
                local unit, steps_ = ah.bids[n + 1][2], "seed " .. seed .. ": " .. table.concat(log, " ")
                H.eq(unit <= shown, true, "at most what the bar showed: " .. unit .. " / " .. shown .. " " .. steps_)
                if limit then H.eq(unit <= limit, true, "at most the last Up to: " .. unit .. " / " .. limit .. " " .. steps_) end
                limit, bought = shown, bought + 1
            end,
        }
        local often = { "answer", "answer", "answer", "bar", "late", "drive", "wait", "wait", "long", "draw", "done", "done", "done",
            "press", "press", "press", "press", "press", "refresh", "select" }
        for _ = 1, steps do
            local kind = often[math.random(#often)]
            log[#log + 1] = kind
            kinds[kind]()
        end
    end
    H.eq(bought > seeds, true, "(it did buy: " .. bought .. ")")
end)

H.test("the Buy button: a blocked call turns buying off, the button opens the item on Blizzard's own Buy page", function()
    local w = World()
    local FM, ah = w.FM, w.ah
    FM.BuyShowSelection("Gladius", { { key = "2488", need = 3, upTo = 600 } })
    w.Run()
    w.LiveAuctions("2488", { 11, 500, 1 }, { 12, 520, 1 })
    w.nextBlocked.PlaceBid = "BLOCKED"
    w.Press()
    w.Run()
    H.same({ w.fired.ADDON_ACTION_BLOCKED, #ah.bids }, { 1, 0 }, "(the client blocked the call)")
    H.same({ w.Button() }, { "Open in the AH", true }, "the button changes")
    H.eq(w.Line():find("Buy works again after /reload", 1, true) ~= nil, true, w.Line())
    w.Settle()
    w.Press()
    local searches = w.Calls("SearchForItemKeys")
    H.same({ w.fired.ADDON_ACTION_BLOCKED, #ah.bids, #searches, searches[1] and searches[1].args[1].itemID }, { 1, 0, 1, SWORD },
        "a search of the item, no more purchases")
end)

-- (scan/Auctionator.lua only hooks the three searches of Auctionator's API, FRV-812)
H.test("only the search without the Buying tab uses Auctionator's search or changes Blizzard's page (FRV-503, FRV-738, FRV-807)", function()
    local found = {}
    for _, file in ipairs(FILES) do
        local handle = assert(io.open(ADDON .. "/" .. file, "r"))
        local source = file:find("^Libs/") and "" or handle:read("*a"):gsub("%-%-[^\n]*", "") -- (the library's own aside)
        handle:close()
        for _, word in ipairs({ "MultiSearchExact", "SetDisplayMode" }) do
            if source:find(word, 1, true) then found[#found + 1] = file .. ": " .. word end
        end
    end
    H.same(found, { "scan/Auctionator.lua: MultiSearchExact", "ui/AHButton.lua: MultiSearchExact", "ui/AHButton.lua: SetDisplayMode" }, "no other file")
end)

---------------------------------------------------------------- the lines selected by hand (FRV-756)

-- What the panel shows green: "<auction>x<units>", a price level's as "<price>x<units>"
local function Green(w)
    local out = {}
    for _, l in ipairs(w.FM.buyState.lines) do
        if l.mark then out[#out + 1] = (l.auctionID or l.unit) .. "x" .. l.mark end
    end
    return table.concat(out, " ")
end

-- A click on the panel's line of an auction or of a price level, through its frame; held: Shift; right: the right button
local function ClickLine(w, id, right, held)
    for _, frame in ipairs(w.FM.AHPageView("buy").frame.buyPanel.box.rows) do
        if frame.line.auctionID == id or frame.line.auctionID == nil and frame.line.unit == id then
            w.env.IsShiftKeyDown = function() return held == true end
            UI.Fire(frame, "OnClick", right and "RightButton" or "LeftButton")
            w.env.IsShiftKeyDown = function() return false end
            w.UpToChanged()
            return
        end
    end
    error("no line " .. tostring(id))
end
local RIGHT, SHIFT = true, true

H.test("select: a click one auction, Shift+click down to it, right-click one off, Shift+right-click it and those below (FRV-756)", function()
    local w = World()
    local FM = w.FM
    FM.BuyShowSelection("Gladius", { { key = "2488", need = 2, upTo = 600 } })
    w.Run()
    w.LiveAuctions("2488", { 11, 500, 1 }, { 12, 520, 1 }, { 13, 540, 1 }, { 14, 900, 1 }, { 15, 950, 1 })
    H.same({ Green(w), w.bar.units:GetText() }, { "11x1 12x1", "2" }, "nothing clicked: what Need and Up to take")
    ClickLine(w, 14)
    H.same({ Green(w), w.bar.units:GetText(), FM.MoneyInput.Read(w.bar.upTo) }, { "14x1", "1", 900 }, "a click: that one alone, above Up to")
    ClickLine(w, 14)
    H.eq(Green(w), "14x1", "clicked again: still that one")
    ClickLine(w, 13, false, SHIFT)
    H.same({ Green(w), w.bar.units:GetText() }, { "11x1 12x1 13x1", "3" }, "Shift: it and all above, also over the Need")
    ClickLine(w, 11, false, SHIFT)
    H.eq(Green(w), "11x1", "Shift with none above: as a plain click")
    ClickLine(w, 15, false, SHIFT)
    ClickLine(w, 12, RIGHT)
    H.eq(Green(w), "11x1 13x1 14x1 15x1", "right-click: that one off")
    ClickLine(w, 12, RIGHT)
    H.eq(Green(w), "11x1 13x1 14x1 15x1", "one that is not green: nothing happens")
    ClickLine(w, 12, RIGHT, SHIFT)
    H.eq(Green(w), "11x1 13x1 14x1 15x1", "nor with Shift")
    ClickLine(w, 14, RIGHT, SHIFT)
    H.eq(Green(w), "11x1 13x1", "Shift+right-click: it and the green ones below")
    ClickLine(w, 13, RIGHT, SHIFT)
    H.eq(Green(w), "11x1", "with none below: as a plain right-click")
    ClickLine(w, 11, RIGHT)
    H.same({ Green(w), w.bar.units:GetText(), FM.MoneyInput.Read(w.bar.upTo), w.Button() }, { "", "0", 600, "Buy", false }, "none left: nothing to buy")
    H.eq(w.Line(), "Nothing selected: click an auction on the right.", "and the line says so")
    w.Press()
    H.eq(#w.ah.bids, 0, "no purchase")
    w.LiveAuctions("2488", { 11, 500, 1 }, { 12, 520, 1 })
    H.same({ Green(w), w.Button() }, { "", "Buy", false }, "also after a new answer")
    -- green without a click of yours
    FM.BuyShowSelection("Again", { { key = "901", need = 1, upTo = 600 }, { key = "2488", need = 2, upTo = 600 } })
    w.Run()
    w.Select("901")
    w.Select("2488")
    w.Run(2.5) -- (its list is the client's again)
    H.eq(Green(w), "11x1 12x1", "another row and back: what Need takes")
    ClickLine(w, 11, RIGHT)
    H.same({ Green(w), w.Button() }, { "12x1", "Buy 1", true }, "the cheapest off: the other one stays")
    H.same(Errors(w), {}, "no error in the chat")
end)

H.test("select: Buy takes the selected auctions one per click, cheapest first, also over the Need; then the next row (FRV-756)", function()
    local w = World()
    local FM, env, ah = w.FM, w.env, w.ah
    FM.BuyShowSelection("Two", { { key = "2488", need = 1, upTo = 600 }, { key = "900", need = 5, upTo = 1000 } })
    w.Run()
    w.LiveAuctions("2488", { 11, 500, 1 }, { 12, 520, 1 }, { 13, 540, 1 }, { 14, 900, 1 })
    ClickLine(w, 14, false, SHIFT)
    ClickLine(w, 12, RIGHT)
    H.same({ w.Button() }, { "Buy 1", true }, "one per click")
    H.eq(w.Line():find("one per click, 3 to go", 1, true) ~= nil, true, w.Line())
    H.eq(w.bar.total:GetText():find(FM.FormatMoney(500 + 540 + 900), 1, true) ~= nil, true, "the total of the three: " .. w.bar.total:GetText())
    for i, id in ipairs({ 11, 13, 14 }) do
        w.Press()
        H.eq(ah.bids[i] and ah.bids[i][1], id, "click " .. i)
        w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
        w.Run()
        w.UpToChanged()
        if i < 3 then H.eq(w.Selected(), "selection|2488", "its row stays, Need 0 after the first") end
    end
    H.same({ w.Selected(), FM.buyState.picked }, { "selection|900", nil }, "the last one bought: the next row")
    w.Press()
    H.eq(#ah.bids, 3, "a fourth click buys nothing")
    H.same(Errors(w), {}, "no error in the chat")
end)

H.test("select: a line of several units counts what the row needs; units typed are shared out; a price typed drops the dearer (FRV-756)", function()
    local w = World()
    local FM, env, ah = w.FM, w.env, w.ah
    FM.BuyShowSelection("Bags", { { key = "2488", need = 3, upTo = 600 } })
    w.Run()
    w.LiveAuctions("2488", { 11, 500, 62 }, { 12, 520, 1 }, { 13, 540, 5 })
    local function Type(n)
        w.bar.units:SetText(tostring(n))
        UI.Fire(w.bar.units, "OnTextChanged", true)
    end
    ClickLine(w, 11)
    H.eq(Green(w), "11x3", "its 3 of 62")
    ClickLine(w, 13, false, SHIFT)
    H.eq(Green(w), "11x1 12x1 13x1", "one of each covers the Need")
    Type(10)
    H.eq(Green(w), "11x8 12x1 13x1", "10 typed: the rest from the cheapest")
    Type(2)
    H.eq(Green(w), "11x1 12x1", "2 typed")
    Type("")
    H.same({ Green(w), w.Line() }, { "", "Type how many units to buy." }, "none typed")
    Type(4)
    H.eq(Green(w), "11x2 12x1 13x1", "4 typed: the same three lines")
    w.bar.units:ClearFocus()
    w.Press()
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    w.Run()
    H.eq(Green(w), "11x1 12x1 13x1", "one bought of the first line")
    FM.MoneyInput.Write(w.bar.upTo, 530)
    w.UpToChanged()
    H.eq(Green(w), "11x1 12x1", "a price typed under the dearest one: not that one")
    FM.MoneyInput.Write(w.bar.upTo, 100)
    FM.buyState.said = nil -- (what the last purchase did)
    w.UpToChanged()
    H.same({ Green(w), w.Line(), w.Button() }, { "", "Nothing you selected is at or under Up to.", "Buy", false }, "under all of them")
    Type(3)
    H.same({ Green(w), w.bar.units.enabled, w.Button() }, { "", false, "Buy", false }, "units typed do not turn the cheapest on")
    H.eq(#ah.bids, 1, "nothing else bought")
    -- digit by digit: each is a price of its own on the way to the one meant
    ClickLine(w, 13, false, SHIFT)
    ClickLine(w, 11, RIGHT)
    for _, price in ipairs({ 5, 53, 530 }) do
        FM.MoneyInput.Write(w.bar.upTo, price)
        w.UpToChanged()
    end
    H.same({ Green(w), FM.MoneyInput.Read(w.bar.upTo) }, { "12x1", 530 }, "530 typed: the selected one under it, not 11 unselected before")
    ClickLine(w, 13, false, SHIFT)
    ClickLine(w, 11, RIGHT)
    FM.MoneyInput.Write(w.bar.upTo, 530)
    w.UpToChanged()
    ClickLine(w, 12, RIGHT)
    H.same({ Green(w), FM.buyState.picked[13] ~= nil }, { "", true }, "a right-click leaves the one that waits")
    ClickLine(w, 13, false, SHIFT)
    ClickLine(w, 11, RIGHT)
    FM.MoneyInput.Write(w.bar.upTo, 530)
    w.UpToChanged()
    Type(0)
    Type(1)
    w.bar.units:ClearFocus()
    H.eq(Green(w), "12x1", "units typed go to the ones under it")
    w.Press()
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    w.Run()
    H.eq(FM.buyState.picked, nil, "bought: the one above the price does not hold the selection")
end)

H.test("select: auctions that change or vanish with a new answer (FRV-756)", function()
    local w = World()
    local FM, ah = w.FM, w.ah
    FM.BuyShowSelection("Gladius", { { key = "2488", need = 3, upTo = 600 } })
    w.Run()
    w.LiveAuctions("2488", { 11, 500, 1 }, { 12, 520, 5 }, { 13, 540, 1 })
    ClickLine(w, 12)
    H.eq(Green(w), "12x3", "(three of its five)")
    w.LiveAuctions("2488", { 10, 400, 1 }, { 11, 500, 1 }, { 12, 520, 2 }, { 13, 540, 1 })
    H.same({ Green(w), w.Button() }, { "12x2", "Buy 1", true }, "fewer left: those, not the new cheaper one")
    ClickLine(w, 13, false, SHIFT)
    ClickLine(w, 10, RIGHT)
    w.hasty = true
    w.LiveAuctions("2488", { 12, 520, 2 }, { 13, 540, 1 })
    H.same({ Green(w), select(2, w.Button()) }, { "12x1 13x1", false }, "11 is gone: no click for a moment")
    w.Press()
    H.eq(#ah.bids, 0, "that click was meant for 11")
    w.Run(0.6)
    w.Press()
    H.same(ah.bids, { { 12, 520 } }, "half a second later the next selected one")
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    w.Run(0.6)
    -- (what is left of 12 has another number, 17, and is not selected any more)
    -- a deep scan finished meanwhile: its snapshot lists no auctions and takes none away
    w.hasty = false
    w.LiveAuctions("2488", { 17, 520, 1 }, { 13, 540, 1 }, { 14, 700, 1 }, { 15, 800, 1 })
    ClickLine(w, 15, false, SHIFT)
    ClickLine(w, 17, RIGHT)
    ClickLine(w, 13, RIGHT)
    H.eq(Green(w), "14x1 15x1", "(two, not the cheapest)")
    w.Run(5)
    FM.R().last = { t = w.FM.Now(), fp = {}, source = "fm" }
    w.Draw()
    H.same({ w.Button() }, { "Buy", false }, "the snapshot is newer than the check")
    H.eq(w.bar.units:GetText(), "2", "they wait")
    w.bar.units:SetText("")
    UI.Fire(w.bar.units, "OnTextChanged", true)
    H.same({ w.bar.units:GetText(), w.bar.units.enabled }, { "2", false }, "no units typed over a selection that waits")
    w.Run(1)
    w.LiveAuctions("2488", { 17, 520, 1 }, { 13, 540, 1 }, { 14, 700, 1 }, { 15, 800, 1 })
    H.same({ Green(w), w.Button() }, { "14x1 15x1", "Buy 1", true }, "the new answer lists both: still selected")
    -- the first part of a long list tells only of those under the price it reached
    w.o.batch.item, FM.buyState.said = 1, nil
    w.LiveAuctions("2488", { 17, 520, 1 }, { 16, 710, 1 }, { 15, 800, 1 })
    local picked = FM.buyState.picked
    H.same({ picked[14] ~= nil, picked[15] ~= nil, Green(w) }, { true, true, "" }, "a part of one price does not tell how far it reached: none is taken away")
    w.o.batch.item = 2
    w.LiveAuctions("2488", { 17, 520, 1 }, { 16, 710, 1 }, { 15, 800, 1 })
    picked = FM.buyState.picked
    H.same({ picked[14], picked[15] ~= nil, Green(w) }, { nil, true, "" }, "14 is gone, 15 is dearer than the part tells")
    H.eq(w.Line(), "The auctions you selected are not in the listings shown yet.", "nothing else is bought for it")
    w.o.batch.item = nil
    w.LiveAuctions("2488", { 17, 520, 1 }, { 16, 710, 1 }, { 15, 800, 1 })
    H.eq(Green(w), "15x1", "the rest came in")
end)

-- The Gladius row with this Need, its three units of a row of five at 5s 20c selected, a cheaper and a dearer auction beside it
local function RowOfFive(need, units)
    local w = World()
    w.FM.BuyShowSelection("Gladius", { { key = "2488", need = need, upTo = 600 } })
    w.Run()
    w.LiveAuctions("2488", { 11, 500, 1 }, { 12, 520, 5 }, { 13, 540, 1 })
    ClickLine(w, 12)
    if units then
        w.bar.units:SetText(tostring(units))
        UI.Fire(w.bar.units, "OnTextChanged", true)
        w.bar.units:ClearFocus()
    end
    -- what the server sold you: "price price ..."
    function w.Paid()
        local out = {}
        for i, b in ipairs(w.server.bought) do out[i] = b.paid end
        return table.concat(out, " ")
    end
    return w
end
local ENDED = "Selection ended: the rest of that row is gone or not clear. Click an auction."

H.test("select: several units of one row: its rest has another ID after each purchase and stays selected (FRV-1301)", function()
    for _, restID in ipairs({ true, false }) do
        local w = RowOfFive(3)
        w.o.restID = restID
        H.eq(Green(w), "12x3", "(three of its five)")
        for i = 1, 3 do
            w.Press()
            w.Run(4)
            w.UpToChanged()
            H.eq(w.Paid(), ("520 "):rep(i):sub(1, -2), "click " .. i .. ", 4 s apart: one of the row")
        end
        H.eq(w.FM.buyState.picked, nil, "all three bought: the selection is over")
        H.same(Errors(w), {}, "no error in the chat")
    end
    -- clicks that come before the new list is there buy nothing else
    local w = RowOfFive(3)
    for _ = 1, 12 do
        w.Press()
        w.Run(0.7)
        if not w.FM.buyState.picked then break end
    end
    H.eq(w.Paid(), "520 520 520", "0.7 s apart")
    -- one of the same price and units the list showed before is not the rest
    w = RowOfFive(3)
    w.LiveAuctions("2488", { 11, 500, 1 }, { 12, 520, 5 }, { 13, 540, 1 }, { 14, 520, 4 })
    w.Press()
    w.Run(4)
    H.same({ w.FM.buyState.picked[14], w.Button() }, { nil, "Buy 1", true }, "14 was there before: the rest is the other one")
end)

H.test("select: the rest of a row is gone or not sure: Buy takes nothing until you choose, and the bar says so (FRV-1301)", function()
    local function Rest(w)
        for _, a in ipairs(w.server.Truth(SWORD)) do if a.unit == 520 then return a.id end end
    end
    for _, case in ipairs({ "bought by others", "fewer left", "another one like it" }) do
        for _, need in ipairs({ 3, 1 }) do
            local w = RowOfFive(need, 3)
            local where = case .. ", Need " .. need
            w.Press()
            w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
            local rest = Rest(w)
            if case == "another one like it" then
                w.OtherPosts(SWORD, 520, 4, nil, { together = true, bid = false })
            else
                w.OtherCancels(rest)
                if case == "fewer left" then w.OtherPosts(SWORD, 520, 2, nil, { together = true, bid = false }) end
            end
            for _ = 1, 3 do
                w.Run(4)
                w.Press()
            end
            w.Run(1)
            H.eq(w.Paid(), "520", where .. ": no click buys one you did not select")
            H.same({ Green(w), w.Button() }, { "", "Buy", false }, where .. ": Buy is off")
            H.eq(w.Line():find(ENDED, 1, true) ~= nil, true, where .. ": " .. w.Line())
            ClickLine(w, 11)
            w.Press()
            w.Run(4)
            H.eq(w.Paid(), "520 500", where .. ": the one you click")
            H.same(Errors(w), {}, "no error in the chat")
        end
    end
    -- units typed: the cheapest again
    local w = RowOfFive(3)
    w.Press()
    w.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    w.OtherCancels(Rest(w))
    w.Run(4)
    w.bar.units:SetText("1")
    UI.Fire(w.bar.units, "OnTextChanged", true)
    H.eq(Green(w), "11x1", "units typed end it too")
end)

H.test("select: the rests of two rows alike both stay selected, one that is gone leaves the other (FRV-1301)", function()
    local w = World()
    w.FM.BuyShowSelection("Gladius", { { key = "2488", need = 4, upTo = 600 } })
    w.Run()
    w.LiveAuctions("2488", { 11, 500, 1 }, { 12, 520, 3 }, { 13, 520, 3 })
    ClickLine(w, 12, false, SHIFT)
    ClickLine(w, 11, RIGHT)
    w.bar.units:SetText("4")
    UI.Fire(w.bar.units, "OnTextChanged", true)
    w.bar.units:ClearFocus()
    H.eq(Green(w), "13x3 12x1", "(the two rows, not the cheaper one)")
    for _ = 1, 20 do
        w.Press()
        w.Run(0.7)
        if not w.FM.buyState.picked then break end
    end
    local paid = {}
    for i, b in ipairs(w.server.bought) do paid[i] = b.paid end
    H.same(paid, { 520, 520, 520, 520 }, "all four of the two rows, never the cheaper one")
end)

H.test("select: a stackable item's prices: down to the one clicked, a right-click takes it and the dearer ones off (FRV-756)", function()
    local w = World()
    local FM, env, ah = w.FM, w.env, w.ah
    FM.BuyShowSelection("Leather", { { key = "900", need = 60, upTo = 200 } })
    w.Run()
    w.Live("900", { { 100, 5 }, { 110, 10 }, { 120, 20 }, { 150, 40 } })
    H.eq(Green(w), "100x5 110x10 120x20 150x25", "(what Need takes)")
    ClickLine(w, 150, RIGHT)
    H.same({ Green(w), w.bar.units:GetText(), FM.MoneyInput.Read(w.bar.upTo) }, { "100x5 110x10 120x20", "35", 120 }, "the dearest off")
    ClickLine(w, 150, RIGHT)
    H.eq(Green(w), "100x5 110x10 120x20", "not green: nothing happens")
    ClickLine(w, 110, RIGHT, SHIFT)
    H.same({ Green(w), w.Button() }, { "100x5", "Buy 5", true }, "a price in the middle: the dearer one below goes too")
    ClickLine(w, 120, false, SHIFT)
    H.eq(Green(w), "100x5 110x10 120x20", "Shift+click: down to it, as a click")
    ClickLine(w, 100, RIGHT)
    H.same({ Green(w), w.bar.units:GetText(), w.Button() }, { "", "0", "Buy", false }, "the cheapest off: nothing left")
    H.eq(w.Line():find("Nothing selected", 1, true) ~= nil, true, w.Line())
    w.Press()
    H.eq(#ah.started, 0, "no purchase")
    ClickLine(w, 110)
    w.Press()
    H.same(ah.started, { { 900, 15 } }, "what is green is what is asked for")
    ClickLine(w, 110, RIGHT)
    H.eq(w.bar.units:GetText(), "15", "not while it is on its way")
    H.same(Errors(w), {}, "no error in the chat")
end)

H.test("select: whatever is clicked, typed, answered and bought, only a green auction is bought, at its price (random, FRV-756)", function()
    local seed = tonumber(os.getenv("FM_SEED")) or 756
    for run = 1, tonumber(os.getenv("FM_RUNS")) or 6 do
        math.randomseed(seed + run)
        local w = World()
        local FM, env, ah = w.FM, w.env, w.ah
        local at = "seed " .. (seed + run)
        local favorite = math.random(2) == 1
        if favorite then
            FM.GetSettings().favorites = { ["2488"] = true, ["900"] = true }
            FM.BuyShowList("favs")
        else
            FM.BuyShowSelection("S", { { key = "2488", need = math.random(4), upTo = math.random(4) > 1 and 400 + math.random(200) or nil },
                { key = "900", need = 5, upTo = 1000 } })
        end
        w.Run()
        w.Select("2488")
        local nextId = 10
        local model -- the auctions selected by hand, kept by the rules alone: { [auction ID] = its price }, nil: none yet
        local shown = {} -- the auctions the lists showed so far, but for those that came while a selected one was not listed
        local restGone = false -- the last answer had no sure rest of a row bought from
        local waiting = false -- a snapshot newer than the answer, or the first part of one
        -- fn brings an answer; an auction it shows a second time without the server finding it leaves the selection (FRV-1034)
        local Sold
        local function Ghosts(fn)
            local was, live = {}, FM.live["2488"]
            restGone = false
            for id in pairs(model or {}) do was[id] = select(2, FM.AuctionTried(id)) end
            fn()
            if FM.live["2488"] ~= live then Sold(math.huge) end -- (also an answer to a search of the tab's own)
            for id, ghost in pairs(was) do
                if model and not ghost and select(2, FM.AuctionTried(id)) then
                    model[id] = nil
                    if not next(model) then model = nil end
                end
            end
        end
        -- A row one was bought from: its rest has another number (FRV-1264). With an answer that reaches past its price the rest takes
        -- its place, told by its price, its units and a number no list showed before; with none, or more than rows like it, the selection
        -- loses it, and with nothing else selected Buy takes nothing (FRV-1301)
        function Sold(reached)
            if not model or not next(model) then return end -- (none selected, or every one taken off by hand)
            local rests, listed = {}, {}
            for _, l in ipairs(FM.buyState.lines) do if l.auctionID then listed[l.auctionID] = true end end
            for id, unit in pairs(model) do
                local a = w.server.auctions[id]
                if a.died and unit < reached and not listed[id] then -- (an answer from before the purchase still lists it)
                    model[id] = nil
                    if a.sold and a.qty > 1 then rests[#rests + 1] = { unit = unit, qty = a.qty - 1 } end
                end
            end
            while rests[1] do
                local of, alike, fits, others = rests[1], 0, {}, {}
                for _, r in ipairs(rests) do
                    if r.unit == of.unit and r.qty == of.qty then alike = alike + 1 else others[#others + 1] = r end
                end
                for _, l in ipairs(FM.buyState.lines) do
                    if l.state == "buy" and l.unit == of.unit and l.qty == of.qty and not shown[l.auctionID] then fits[#fits + 1] = l.auctionID end
                end
                if #fits <= alike then for _, id in ipairs(fits) do model[id] = of.unit end end
                if #fits ~= alike then restGone = true end
                rests = others
            end
            if not next(model) then model = restGone and {} or nil end
        end
        local function Part() -- the first half of a longer answer
            local rows = w.server.Truth(SWORD)
            local n = #rows
            if n < 2 then return end
            w.Run(1)
            w.o.batch.item = math.max(1, math.floor(n / 2))
            Ghosts(function() w.Answer("2488") end)
            w.o.batch.item = nil
            w.Draw()
            waiting = true
            local last = rows[math.max(1, math.floor(n / 2))].unit
            if last > rows[1].unit then Sold(last) end -- (a part of one price does not tell how far it reached)
        end
        local function Same(text)
            local picked = FM.buyState.picked
            H.eq(picked ~= nil, model ~= nil, text .. ": a selection or none")
            for id in pairs(model or {}) do H.eq(picked[id] ~= nil, true, text .. ": " .. id .. " stays selected") end
            for id in pairs(picked or {}) do H.eq(model[id] ~= nil, true, text .. ": " .. id .. " is none you selected") end
        end
        local function Gone(there) -- auctions left the list
            if not model or not next(model) then return end
            for id in pairs(model) do if not there[id] then model[id] = nil end end
            if not next(model) then model = restGone and {} or nil end
        end
        local function Answer()
            local out = {}
            for _, a in ipairs(w.server.Truth(SWORD)) do if math.random(5) > 1 then out[#out + 1] = { a.id, a.unit, a.qty } end end
            while #out < 3 or #out < 8 and math.random(3) > 1 do
                nextId = nextId + 1
                out[#out + 1] = { nextId, 300 + 10 * math.random(40), math.random(4) == 1 and math.random(5) or 1 }
            end
            table.sort(out, function(a, b) if a[2] ~= b[2] then return a[2] < b[2] end return a[1] < b[1] end)
            w.hasty = math.random(2) == 1
            local undecided = FM.PurchaseUndecided("2488")
            Ghosts(function() w.LiveAuctions("2488", unpack(out)) end)
            waiting = false
            local there = {}
            for _, a in ipairs(out) do there[a[1]] = true end
            Gone(there)
            -- (the click it decides ends the selection when only auctions above Up to are left)
            if undecided and not FM.buyState.picked then
                for _, unit in pairs(model or {}) do H.eq(unit > FM.MoneyInput.Read(w.bar.upTo), true, at .. ": only those that wait were left") end
                model = nil
            end
        end
        Answer()
        for step = 1, 60 do
            local what = math.random(13)
            if w.Selected() == nil or not w.Selected():find("2488", 1, true) then
                if not pcall(w.Select, "2488") then break end -- bought out and gone from the list
                model = nil
                w.Run(0.6)
                w.Draw()
            end
            local rows = FM.AHPageView("buy").frame.buyPanel.box.rows
            if what <= 5 and rows[1] then
                local line = rows[math.random(#rows)].line
                if line.auctionID then
                    local before = {}
                    for _, l in ipairs(FM.buyState.lines) do if l.mark then before[l.auctionID] = l.mark end end
                    local right, held, clicked = math.random(2) == 1, math.random(2) == 1, line.state == "buy"
                    ClickLine(w, line.auctionID, right, held)
                    -- the rules, told over again from the lines shown
                    local pos
                    for i, l in ipairs(FM.buyState.lines) do if l.auctionID == line.auctionID then pos = i end end
                    for i, l in ipairs(FM.buyState.lines) do
                        local want = before[l.auctionID] ~= nil
                        if clicked and not right then
                            want = i == pos or held and i < pos
                        elseif clicked and before[line.auctionID] then
                            want = want and i ~= pos and not (held and i > pos)
                        end
                        H.eq(l.mark ~= nil, want and l.state == "buy", at .. " step " .. step .. ": line " .. i .. " after a click on " .. pos)
                    end
                    local lines = FM.buyState.lines
                    if clicked and not right then
                        model = {}
                        for i = held and 1 or pos, pos do if lines[i].state == "buy" then model[lines[i].auctionID] = lines[i].unit end end
                    elseif clicked and before[line.auctionID] then
                        if not model then
                            model = {}
                            for _, l in ipairs(lines) do if before[l.auctionID] then model[l.auctionID] = l.unit end end
                        end
                        model[line.auctionID] = nil
                        for i = held and pos or #lines + 1, #lines do if lines[i].auctionID then model[lines[i].auctionID] = nil end end
                        for id, unit in pairs(held and model or {}) do if unit > line.unit then model[id] = nil end end
                    end
                end
            elseif what == 6 then
                Answer()
            elseif what == 7 then
                if model and not next(model) then model = nil end -- (every one unselected: the cheapest again)
                w.bar.units:SetText(tostring(math.random(0, 6)))
                UI.Fire(w.bar.units, "OnTextChanged", true)
                w.bar.units:ClearFocus()
            elseif what == 11 then
                FM.MoneyInput.Write(w.bar.upTo, 300 + math.random(400))
                w.UpToChanged()
                for _, l in ipairs(FM.buyState.lines) do
                    H.eq(l.mark ~= nil and l.unit ~= nil and l.unit > FM.MoneyInput.Read(w.bar.upTo), false, at .. " step " .. step .. ": green above the price typed")
                end
            elseif what == 12 and not waiting then
                Ghosts(function() w.Run(1) end)
                FM.R().last = { t = w.FM.Now(), fp = {}, source = "fm" }
                w.Draw()
                waiting = true
            elseif what == 13 and not waiting then
                Part()
            elseif what == 8 then
                Ghosts(function() w.Run(math.random(3) == 1 and 61 or 0.6) end)
                w.Draw()
            else
                local green, price, n = {}, {}, #ah.bids
                for _, l in ipairs(FM.buyState.lines) do
                    if l.mark and l.state == "buy" then green[l.auctionID], price[l.auctionID] = l.mark, l.unit end
                end
                local cheapest
                for id, unit in pairs(price) do if not cheapest or unit < cheapest then cheapest = unit end end
                local refused = math.random(4) == 1
                w.nextRefuse.bid = refused and NOT_FOUND or nil
                w.Press()
                H.eq(#ah.bids - n <= 1, true, at .. " step " .. step .. ": at most one call a click")
                local bid = ah.bids[n + 1]
                if bid then
                    H.eq(green[bid[1]] ~= nil and price[bid[1]] == bid[2] and bid[2] == cheapest, true,
                        at .. " step " .. step .. ": bought " .. bid[1] .. " at " .. bid[2] .. ", green and the cheapest of the green")
                    H.eq(not model or model[bid[1]] ~= nil, true, at .. " step " .. step .. ": one you selected")
                    Ghosts(function() w.Till(refused and "AUCTION_HOUSE_SHOW_ERROR" or "AUCTION_HOUSE_PURCHASE_COMPLETED") end)
                    w.Run()
                    w.UpToChanged()
                    if FM.PurchaseUndecided("2488") then
                        w.Press()
                        H.eq(#ah.bids, n + 1, at .. " step " .. step .. ": nothing is bought while the last click is not decided")
                    else
                        -- the one bought may leave the selection, and the selection ends once only those that wait are left
                        local picked = FM.buyState.picked
                        if model and not (picked and picked[bid[1]]) then model[bid[1]] = nil end
                        if not picked then model = nil end
                    end
                end
            end
            if w.Selected() and w.Selected():find("2488", 1, true) then Same(at .. " step " .. step .. " (" .. what .. ")") end
            local listed, all = {}, true
            for _, l in ipairs(FM.buyState.lines) do if l.auctionID then listed[l.auctionID] = true end end
            for id in pairs(model or {}) do all = all and listed[id] end
            for id in pairs(all and listed or {}) do shown[id] = true end
        end
    end
end)

---------------------------------------------------------------- the named lists (FRV-500; their data: buylists_test.lua)

-- A menu's entries as they are made: { label, fn, enabled, sub = its own entries }; find(label, ...) goes down by labels
local function MenuRoot()
    local root = { entries = {} }
    local function Entry(self, label, fn)
        local e = MenuRoot()
        e.label, e.fn, e.enabled = (label:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")), fn, true
        self.entries[#self.entries + 1] = e
        return e
    end
    root.CreateButton, root.CreateTitle = Entry, function(self, label) Entry(self, label).title = true end
    function root:CreateRadio(label, IsSelected, SetSelected, value)
        local e = Entry(self, label, function() SetSelected(value) end)
        e.radio = IsSelected(value)
        return e
    end
    function root:CreateDivider() end
    function root:QueueDivider() end
    function root:SetScrollMode() end
    function root:SetTooltip() end
    function root:SetEnabled(on) self.enabled = on end
    function root:Labels()
        local out = {}
        for i, e in ipairs(self.entries) do out[i] = e.label .. (e.enabled and "" or " (off)") end
        return table.concat(out, "|")
    end
    function root:Find(label, ...)
        for _, e in ipairs(self.entries) do
            if e.label == label then return (...) and e:Find(...) or e end
        end
        error("no entry " .. label .. " in " .. self:Labels())
    end
    return root
end

-- w.RowMenu(tab, row): that row's right-click menu; w.ListMenu(): the List dropdown's; w.Said(): the chat since the last call
local function Lists()
    local w = World()
    local FM, env = w.FM, w.env
    function w.RowMenu(tab, row)
        FM.OpenTable(tab)
        w.Run()
        local root = MenuRoot()
        env.MenuUtil = { CreateContextMenu = function(owner, generate) generate(owner, root) end }
        FM.TableRowClick({ row = row, tableView = tab == "buy" and w.page or nil }, "RightButton")
        return root
    end
    function w.ListMenu()
        local root = MenuRoot()
        local function Set(id) if FM.GetSettings().buyList ~= id then FM.BuySetList(id) end end
        FM.BuyListMenu(root, function(id) return FM.GetSettings().buyList == id end, Set, FM.GetSettings().buyList)
        return root
    end
    function w.Said()
        local lines = {}
        for i = (w.from or 0) + 1, #env.printed do lines[#lines + 1] = (env.printed[i]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
        w.from = #env.printed
        return table.concat(lines, "\n")
    end
    function w.Type(box, text)
        box:SetText(text)
        UI.Fire(box, "OnTextChanged", true)
        w.Run()
    end
    function w.Ok()
        UI.Fire(env.ForeverMarketBuyList.ok, "OnClick")
        w.Run()
    end
    function w.Note() return (env.ForeverMarketBuyList.note:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    w.Said()
    return w
end

H.test("named lists: New list from a row's menu, filled from two tabs, shown on Buy; Remove from list (FRV-500)", function()
    local w = Lists()
    local FM, env = w.FM, w.env
    local menu = w.RowMenu("latest", Craft("801"))
    H.eq(menu:Find("Add to list"):Labels(), "New list...", "no list yet")
    menu:Find("Add to list", "New list...").fn()
    w.Run()
    local dialog = env.ForeverMarketBuyList
    H.eq(dialog:IsShown(), true, "its name is asked for")
    w.Ok()
    H.same({ dialog:IsShown(), w.Note() }, { true, "Enter a name." }, "no name: it says so and stays")
    dialog.nameBox:SetText("Raid")
    w.Ok()
    H.eq(dialog:IsShown(), false, "done")
    H.eq(w.Said():find("Hillman's Cloak added to the new list Raid.", 1, true) ~= nil, true, "said")
    local row = { key = "2488", bonus = "12.7", name = "Gladius of the Bear", id = "2488:12.7", price = 900, slot = 16 }
    w.RowMenu("upgrades", row):Find("Add to list", "Raid").fn()
    H.eq(w.Said():find("Gladius of the Bear added to the list Raid.", 1, true) ~= nil, true, "the variant, from another tab")
    H.eq(w.RowMenu("latest", Craft("801")):Find("Add to list"):Labels(), "Raid (off)|New list...", "there already: greyed")
    -- on the Buy tab
    FM.OpenTable("buy")
    w.Run()
    H.eq(w.ListMenu():Labels(), "Raid (2)|New list...|Import list...", "under the tab's own lists")
    w.ListMenu():Find("Raid (2)").fn()
    w.Draw()
    H.eq((w.Rows()), "2488:nil:nil 801:nil:nil", "its rows, no number")
    H.eq(w.ListMenu():Labels(), "Raid (2)|New list...|Import list...|Rename list...|Export list...|Delete list", "and what is done with the one shown")
    menu = w.RowMenu("buy", FM.AHPageView("buy").rowsCache[1])
    H.eq(menu:Find("Remove from list").enabled, true, "a row's own entry there")
    menu:Find("Remove from list").fn()
    w.Draw()
    H.eq((w.Rows()), "801:nil:nil", "the variant is off it")
    H.eq(w.RowMenu("latest", Craft("801")):Labels():find("Remove from list", 1, true), nil, "not on another tab")
    H.same(Errors(w), {}, "no error")
end)

H.test("named lists: the number and price typed on the bar are kept, what you buy counts; another list keeps its own (FRV-500)", function()
    local w = Lists()
    local FM = w.FM
    local id, other = FM.BuyListCreate("Raid"), FM.BuyListCreate("Alts")
    for _, list in ipairs({ id, other }) do FM.BuyListAdd(list, "900") FM.BuyListAdd(list, "901") end
    FM.BuyShowList(id)
    w.Run()
    w.Live("900", { { 80, 500 } })
    w.Live("901", { { 40, 500 } })
    w.Select("900")
    w.Type(w.bar.units, "2")
    w.Type(w.bar.units, "20")
    FM.MoneyInput.Write(w.bar.upTo, 95)
    w.UpToChanged()
    w.Run(0.6)
    H.eq((w.Rows()), "900:20:95 901:nil:nil", "kept with the row at once")
    H.eq(w.Button(), "Buy 20", "and what the bar buys")
    w.Press()
    w.Quote(1600, 20)
    w.Till("COMMODITY_PURCHASE_SUCCEEDED")
    w.Draw()
    H.eq((FM.BuyGroups(id)[1].items[1].need), 0, "bought: nothing left for now")
    H.eq(FM.GetSettings().buyLists[1].items[1].need, 20, "the list still says 20")
    FM.BuySetList(other)
    w.Draw()
    H.eq((w.Rows()), "900:nil:nil 901:nil:nil", "the other list has none of it")
    -- an emptied box takes the number away; a price of the listings chosen is not typed, so it is not kept
    w.Select("901")
    w.Live("901", { { 40, 500 }, { 45, 10 } })
    w.Type(w.bar.units, "7")
    H.eq((w.Rows()), "900:nil:nil 901:7:nil", "7")
    FM.BuyLineClick(FM.buyState.lines[2], "LeftButton")
    w.Draw()
    H.eq((w.Rows()), "900:nil:nil 901:7:nil", "a price level clicked sets the bar alone")
    w.Type(w.bar.units, "")
    H.eq((w.Rows()), "900:nil:nil 901:nil:nil", "none")
end)

H.test("named lists: Import from Auctionator only with it, a list of yours asked about once (FRV-811)", function()
    local w = Lists()
    local FM, env = w.FM, w.env
    FM.R().names["900"], FM.R().names["901"] = "Heavy Leather", "Thick Leather"
    FM.OpenTable("buy")
    w.Run()
    H.eq(w.ListMenu():Labels():find("Auctionator", 1, true), nil, "not without Auctionator")
    local lists = { ["My very long raid shopping list"] = { "Heavy Leather", "x" }, Raid = { "Heavy Leather", "Thick Leather" }, Odd = { "x", "y" },
        Plan = { "Heavy Leather" } }
    env.Auctionator = { API = { v1 = {
        GetShoppingListItems = function(_, name) return lists[name] or error("none") end,
        ConvertFromSearchString = function(_, search) return { searchString = search, quantity = 20 } end,
    } } }
    H.eq(w.ListMenu():Labels(), "New list...|Import list...|Import from Auctionator...", "with it")
    local dialog
    local function Import(name)
        if not (dialog and dialog:IsShown()) then
            w.ListMenu():Find("Import from Auctionator...").fn()
            w.Run()
            dialog = env.ForeverMarketBuyList
        end
        w.Said()
        dialog.nameBox:SetText(name)
        w.Ok()
        return dialog:IsShown() and w.Note() or w.Said()
    end
    H.eq(Import(" "), "Enter the name of a list in Auctionator.", "no name")
    H.eq(Import("Nope"), "Auctionator has no list of this name (capital letters count).", "an unknown one")
    H.eq(Import("Odd"), "Nothing imported: 2 lines skipped, none is the exact name of an item Forever Free Market knows.", "no item in it")
    H.eq(Import("Plan"), "The Buying tab has a list of this name already. Rename it in Auctionator first.", "a name of the tab's own")
    H.eq(#FM.BuyLists(), 0, "no list made yet")
    H.eq(Import("My very long raid shopping list"):find("List My very long raid shopping lis: 1 item imported, 1 line skipped", 1, true) ~= nil, true,
        "imported, and what was not")
    w.Draw()
    H.same({ FM.GetSettings().buyList, (w.Rows()) }, { "list:1", "900:20:nil" }, "the new list shows")
    local id = FM.BuyListCreate("raid")
    FM.BuyListAdd(id, "900")
    H.eq(Import("Raid"), "You have a list raid already. Click Import again to add 2 items to it.", "it asks")
    H.eq(#FM.BuyListItems(id), 1, "nothing added yet")
    H.eq(Import("Raid"):find("List raid: 1 item added, 1 already on it.", 1, true) ~= nil, true, "then it adds what is missing")
    H.eq(#FM.BuyListItems(id), 2, "both on it")
    H.eq(Import("Raid"):find("already. Click", 1, true) ~= nil, true, "asked again the next time")
    FM.GetSettings().useAuctionatorTabs = true
    H.eq(w.ListMenu():Labels():find("Auctionator", 1, true), nil, "nor with its tabs in use")
    H.same(Errors(w), {}, "no error")
end)

H.test("named lists: rename, export, import and delete from the List menu; delete asks once (FRV-500)", function()
    local w = Lists()
    local FM, env = w.FM, w.env
    local id = FM.BuyListCreate("Raid")
    FM.BuyListAdd(id, "900")
    FM.BuyListSet(FM.BuyGroups(id)[1].items[1].saved, "need", 20)
    FM.BuyShowList(id)
    w.Run()
    w.ListMenu():Find("Rename list...").fn()
    w.Run()
    local dialog = env.ForeverMarketBuyList
    H.eq(dialog.nameBox:GetText(), "Raid", "its name to change")
    dialog.nameBox:SetText("Plan")
    w.Ok()
    H.eq(w.Note(), "The Buying tab has a list of this name already.", "not one of the tab's own")
    dialog.nameBox:SetText("Tuesday")
    w.Ok()
    H.eq(FM.BuyListName(id), "Tuesday", "renamed")
    w.ListMenu():Find("Export list...").fn()
    w.Run()
    local text = dialog.text.EditBox:GetText()
    H.eq(text, "900, 20, , Heavy Leather", "its text")
    w.Ok()
    w.ListMenu():Find("Import list...").fn()
    w.Run()
    H.same({ dialog.text.EditBox:GetText(), dialog.nameBox:GetText() }, { "", "" }, "empty boxes")
    w.Ok()
    H.eq(w.Note(), "Paste a list first.", "nothing pasted")
    dialog.text.EditBox:SetText("leather\ncloth")
    dialog.nameBox:SetText("Copy")
    w.Ok()
    H.eq(w.Note(), "Nothing imported: 2 lines could not be read.", "nothing readable: no list is made")
    dialog.text.EditBox:SetText(text .. "\n901, x\n901, 5")
    w.Said()
    w.Ok()
    H.eq(w.Said():find("List Copy: 2 items imported, 1 line could not be read and was skipped.", 1, true) ~= nil, true, "what came, and what not")
    w.Draw()
    H.same({ FM.GetSettings().buyList, (w.Rows()) }, { "list:2", "900:20:nil 901:5:nil" }, "the new list shows")
    local ask = w.ListMenu():Find("Delete list")
    H.eq(ask:Labels(), "Delete Copy?|Its items and their numbers go with it.|Yes, delete it", "it asks")
    ask:Find("Yes, delete it").fn()
    w.Draw()
    H.same({ #FM.BuyLists(), FM.GetSettings().buyList }, { 1, "plan" }, "gone, the tab on Plan")
    H.eq(FM.BuyEmptyText ~= nil and Errors(w)[1], nil, "no error")
end)

---------------------------------------------------------------- the boxes and the keyboard (FRV-963)

local function Press(w, ...)
    for _, key in ipairs({ ... }) do UI.Key(w.env, key) end
    w.Run()
end

-- A stackable item selected on Favorites, its first price level (343 units) clicked
local function LevelClicked()
    local w = World()
    local FM = w.FM
    FM.GetSettings().favorites = { ["900"] = true }
    FM.BuyShowList("favs")
    w.Run()
    w.Select("900")
    w.Live("900", { { 818, 343 }, { 900, 400 } })
    FM.BuyLineClick(FM.buyState.lines[1])
    w.Run(0.6)
    H.same({ w.bar.units:GetText(), w.bar.units:HasFocus(), w.Button() }, { "343", false, "Buy 343", true }, "all units down to the level")
    return w
end

H.test("Units: 343 of a price level is cleared and overwritten, with the stack split window open and while prices come in (FRV-963)", function()
    for _, open in ipairs({ false, true }) do
        local w = LevelClicked()
        local FM, units = w.FM, w.bar.units
        local split = UI.StackSplit(w.env)
        if open then split:OpenStackSplitFrame(20) end
        local what = open and "split window open: " or "split window closed: "
        units:SetFocus()
        Press(w, "BACKSPACE")
        H.same({ units:GetText(), units:HasFocus(), w.Button() }, { "", true, "Buy", false }, what .. "cleared")
        Press(w, "2")
        w.Live("900", { { 810, 5 }, { 818, 343 }, { 900, 400 } })
        H.same({ units:GetText(), units:HasFocus() }, { "2", true }, what .. "new prices leave what you type")
        Press(w, "0")
        H.same({ units:GetText(), w.Button() }, { "20", "Buy 20", true }, what .. "the button follows")
        H.same({ FM.buyState.lines[1].mark, FM.buyState.lines[2].mark }, { 5, 15 }, what .. "the green lines too")
        H.eq(w.bar.total:GetText():find(FM.FormatMoney(5 * 810 + 15 * 818), 1, true) ~= nil, true, what .. "and the total")
        H.same(split.keys, {}, what .. "it got no key")
        units:ClearFocus()
        H.eq(units:GetFrameStrata(), "MEDIUM", what .. "the box is back in its window's layer")
        H.same(Errors(w), {}, what .. "no error in the chat")
    end
end)

H.test("a stack split while you type takes the cursor out of the box: its number stays, the keys are the split window's (FRV-963)", function()
    local w = LevelClicked()
    local units = w.bar.units
    local split = UI.StackSplit(w.env)
    units:SetFocus()
    Press(w, "2", "0")
    split:OpenStackSplitFrame(20)
    H.eq(units:HasFocus(), false, "no cursor in Units")
    Press(w, "5")
    H.same({ units:GetText(), split.keys }, { "20", { "5" } }, "the split window takes what you type now")
    -- another stack while it is open, the cursor back in Units before that
    units:SetFocus()
    Press(w, "3")
    H.eq(units:GetText(), "3", "a click in Units: the keys are its again")
    split:OpenStackSplitFrame(10)
    H.eq(units:HasFocus(), false, "the next stack, the split window still open")
    -- a call that opens nothing leaves the box alone
    split:Hide()
    units:SetFocus()
    split:OpenStackSplitFrame(0)
    H.eq(units:HasFocus(), true, "no split window, no change")
end)

H.test("every box of Buying stands above the split window while you type in it, and under it after that (FRV-963)", function()
    local w = LevelClicked()
    local bar, c = w.bar, w.page.frame.buyControls
    local boxes = { units = bar.units, min = c.min, max = c.max, search = w.page.frame.search }
    for _, coin in ipairs({ "gold", "silver", "copper" }) do
        boxes["upTo " .. coin], boxes["bid " .. coin] = bar.upTo[coin], bar.bidBox[coin]
    end
    for name, box in pairs(boxes) do
        box:SetEnabled(true)
        box:SetFocus()
        H.same({ name, box:GetFrameStrata() }, { name, "DIALOG" }, "typed into")
        box:ClearFocus()
        H.same({ name, box:GetFrameStrata() }, { name, "MEDIUM" }, "left")
    end
end)

H.test("locked boxes look locked: no cursor while a purchase or a selection waits, and the line says why (FRV-963)", function()
    local w = LevelClicked()
    local bar = w.bar
    bar.units:SetFocus()
    w.Press()
    H.same({ bar.units.enabled, bar.units:HasFocus(), bar.units.alpha }, { false, false, 0.45 }, "a purchase on its way")
    H.eq(w.Line():find("Buying", 1, true) ~= nil, true, "the line says so: " .. w.Line())
    bar.units:SetFocus() -- a click on it
    H.eq(bar.units:HasFocus(), false, "a locked box takes no cursor")
    w.Till("COMMODITY_PRICE_UPDATED")
    w.List(LEATHER, {}) -- all of it went to others just before
    w.Till("COMMODITY_PURCHASE_FAILED")
    w.Run(1)
    H.same({ bar.units.enabled, bar.units.alpha }, { true, 1 }, "open again")
    w = LevelClicked()
    bar = w.bar
    bar.upTo.copper:SetFocus()
    w.Press()
    H.same({ bar.upTo.copper.enabled, bar.upTo.copper:HasFocus() }, { false, false }, "Up to")
    -- auctions you selected that the shown listings do not tell of, right after a message of the last purchase
    w = World()
    w.FM.GetSettings().favorites = { ["2488"] = true }
    w.FM.BuyShowList("favs")
    w.Run()
    w.Select("2488")
    w.LiveAuctions("2488", { 11, 500, 1 }, { 12, 520, 1 })
    w.FM.BuyLineClick(w.FM.buyState.lines[2])
    w.Run(5)
    w.bar.units:SetFocus()
    w.FM.R().last = { t = w.FM.Now(), fp = {}, source = "fm" }
    w.FM.buyState.said = { t = w.env.GetTime(), text = "Bought it." }
    w.Draw()
    H.same({ w.bar.units.enabled, w.bar.units:HasFocus() }, { false, false }, "the selection waits")
    H.same({ w.Line():find("Bought it.", 1, true) ~= nil, w.Line():find("Not checked live yet", 1, true) ~= nil }, { true, true },
        "the message and why: " .. w.Line())
end)

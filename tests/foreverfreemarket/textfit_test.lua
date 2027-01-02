-- Every text of the Marketplace and the sniper stays inside its window (FRV-793), and the snapshot's age sits right next to
-- the title bar's controls on every tab (FRV-794). The windows are built whole from stub frames with real places
-- (tests/lib/geometry.lua), so:
--   * FM.LayoutCheck finds nothing past an edge, on every tab, in every dialog and in the sniper, with the longest data
--   * no font string can grow with its text: each has a width, an anchor on both sides or FM.FitText's room; the only ones
--     without are fixed words of the source
--   * the same with every text replaced by a very long one
-- A new window or tab with a font string that nothing holds fails here, with the lines that made it.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("ah_window")
local Geometry = require("geometry")

local ADDON = "addons/ForeverFreeMarket"
local FILES = AH.FILES -- every file of the .toc, the tab library too
local TABS = { "picks", "latest", "flips", "learn", "learn:levelup", "farm", "upgrades", "perf",
    "database", "database:watch", "database:favs", "database:favs:gear", "database:ignored", "database:ignored:gear" }

local function Timers(env)
    local queue = {}
    env.C_Timer.After = function(delay, fn) queue[#queue + 1] = { at = env.clock + (tonumber(delay) or 0), fn = fn } end
    function env.Settle()
        for _ = 1, 100000 do
            local due
            for i, timer in ipairs(queue) do
                if timer.at <= env.clock then due = i break end
            end
            if not due then return end
            table.remove(queue, due).fn()
        end
        error("timers keep queueing new timers")
    end
end

-- A tooltip that keeps its lines: { text, wrap }
local function Recorder()
    local tip = { lines = {} }
    function tip:SetOwner() self.lines = {} end
    function tip:AddLine(text, _, _, _, wrap) self.lines[#self.lines + 1] = { text = text, wrap = wrap } end
    function tip:AddDoubleLine(left) self:AddLine(left) end
    function tip:NumLines() return #self.lines end
    function tip:Hide() self.lines = {} end
    return setmetatable(tip, { __index = function() return function() end end })
end

local function Load()
    local FM, env = H.LoadAddon(ADDON, {})
    UI.Install(env, { geometry = true })
    env.GameTooltip = Recorder()
    Timers(env)
    env.UnitName = function() return "Wwwwwwwwwwww" end
    env.GetMoney = function() return 99999 * 10000 + 9999 end
    for _, file in ipairs(FILES) do
        local chunk = assert(loadfile(ADDON .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverFreeMarket", FM)
    end
    env.clock = FM.EPOCH + 400000 * 60
    env.FireEvent("ADDON_LOADED", "ForeverFreeMarket")
    env.FireEvent("PLAYER_LOGIN")
    env.Settle()
    FM.R().last = { t = env.clock, fp = {}, source = "fm" }
    FM.OnDeepScanSaved()
    env.Settle()
    AH.Frame(env)
    env.FireEvent("AUCTION_HOUSE_SHOW")
    env.Settle()
    return FM, env
end

local function Select(FM, env, id)
    local tab, list, gear = id:match("^([^:]+):?([^:]*):?([^:]*)$")
    local settings = FM.GetSettings()
    if tab == "database" then
        FM.SetTableItemsList(list ~= "" and list or "all")
        settings.favoritesView = gear ~= "" and "gear" or nil
        settings.ignoredView = gear ~= "" and "gear" or nil
    elseif tab == "learn" then
        FM.SetTableLearnList(list ~= "" and list or "learn")
    end
    FM.TableSelectTab(tab)
    env.Settle()
end


local KEY = "2589"
local LONG = ("Wide words that never end "):rep(30)

-- Selling's "Are you sure?" (ui/sell/Ask.lua): a stack in the bags at a price the AddOn filled in, far under what it cost
local function SellAsk(FM, env)
    local units, S = 99999, FM.sellState
    FM.BagSlots = function() return { { bag = 0, slot = 1, id = tonumber(KEY), count = units } } end
    FM.PaidBasis = function(_, n) return n, 99999999999, 0 end
    FM.SearchKind = function() return "c" end
    env.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
    env.C_Item = { DoesItemExist = function() return true end, GetItemID = function() return tonumber(KEY) end }
    H.eq(FM.AHTabSelect("sell"), true, "(Selling)")
    env.Settle()
    S.holdings, S.selected, S.check = nil, KEY, nil
    S.form = { id = KEY, key = KEY, units = units, price = 99999, priceSet = true, fixed = true, duration = 2,
        length = FM.GetSettings().tableSellLength }
    FM.SellUpdateBar()
    local kind, _, why = FM.SellPostState()
    H.eq(kind, "check", "(Post reads Check price) " .. tostring(why))
    UI.Fire(S.bar.post, "OnClick", "RightButton")
    env.Settle()
    local window = FM.SellAskFrame()
    H.eq(window ~= nil and window:IsShown(), true, "(the window is open)")
    H.eq(window.text:GetText():find(FM.R().names[KEY], 1, true) ~= nil, true, "(with the long name)")
end

-- The windows' states a player can open: { name, open }
local function Dialogs(FM, env)
    return {
        { "price history", function() FM.ShowPriceGraph(KEY) end },
        { "price watch", function() FM.WatchOpen(KEY) end },
        { "add to picks", function() FM.AddPickOpen(KEY, "craft") end },
        { "buy list", function() FM.BuyListDialog("new") end },
        { "help", function() FM.HelpToggle() end },
        { "filters", function()
            Select(FM, env, "picks")
            FM.TableUI.view.frame.filtersButton.scripts.OnClick(FM.TableUI.view.frame.filtersButton)
        end },
        { "sticky tooltip", function() FM.StickyOpen("x", "picks", "Picks", { { text = LONG, r = 1, g = 1, b = 1 } }) end },
        { "upgrade buy", function()
            FM.UpgradeBuyOpen({ key = KEY, itemID = 2589, name = LONG, bonus = "", unit = 9999999 })
        end },
        { "sniper", function() FM.ShowSnipe(KEY) end },
        { "sniper: max units", function() FM.SnipeAskAmount(KEY, 100, "add") end },
        { "sniper: items to make", function() FM.SnipeAskItems(KEY, "craft", "add", "latest", 12) end },
        { "selling: are you sure", function() SellAsk(FM, env) end },
        { "item list", function()
            FM.VendorUnit = function() return 99999999999 end
            FM.UsualPrice = function() return 99999999999 end
            FM.ItemListAdd("sell", KEY)
            FM.ItemListOpen("sell")
        end },
        { "item list: import", function() env.ForeverMarketItemList.import.scripts.OnClick(env.ForeverMarketItemList.import) end },
    }
end

-- Data as long as it gets: a long item name, large sums, every line of the graphs filled
local function LongData(FM, env)
    FM.R().names[KEY] = "Superlongname of the Extraordinarily Long and Winding Itemname of the Whale"
    local HUGE = 99999999999
    local perf = FM.PerfSeries
    FM.PerfSeries = function(...)
        local series = perf(...)
        series.heldNow, series.goldNow, series.change = HUGE, HUGE, HUGE
        series.activity, series.updating, series.heldSince = true, true, env.clock - 86400
        return series
    end
    FM.PriceSeries = function(_, mode)
        local periods = {}
        for i = 1, 14 do
            local from = env.clock - (15 - i) * 86400
            periods[i] = { from = from, to = from + 86400, value = i * HUGE / 14, low = 1, n = 1, searches = 0, car = 0,
                units = 1, change = 1, pct = 1, gone = 1, goneVal = 1, goneKnown = true }
        end
        return { mode = mode, periods = periods, first = periods[1].from, last = periods[14].from, lastPrecision = "time",
            notListed = env.clock }
    end
    FM.PickPreview = function(key)
        return { row = {}, n = 5, own = 5, pick = { kind = "flip", key = key, trial = { used = { [key] = 5 }, top = { [key] = HUGE } },
            steps = { "Buy " .. LONG, "Sell" }, invest = HUGE, unitProfit = HUGE, unitCost = 1, amount = 3, amountNote = LONG } }
    end
    FM.PriceBreakEven = function() return HUGE, "a rather long word for the recipe's break-even price" end
end

local function Offenders(FM, where)
    local out = {}
    for _, window in ipairs(FM.LayoutWindows()) do
        for _, e in ipairs(window:IsShown() and FM.LayoutCheck(window) or {}) do
            out[#out + 1] = string.format("%s: %d px past the %s edge: %s", where, e.over, e.side, Geometry.Plain(e.text):sub(1, 60))
        end
    end
    return out
end

local function NoneOver(FM, where)
    H.eq(table.concat(Offenders(FM, where), "\n"), "", "texts past their window")
end

-- Every font string under a frame; shown: only what the player sees
local function EachText(frame, shown, fn)
    for _, part in ipairs(frame.parts or {}) do
        if not shown or part:IsShown() then
            if part.kind == "FontString" then fn(part) else EachText(part, shown, fn) end
        end
    end
end

-- Runs fn(name) in every state: each tab, then each dialog (what is open stays open)
local function EachState(FM, env, fn)
    FM.OpenTable("picks")
    env.Settle()
    local T = FM.TableUI
    for _, id in ipairs(TABS) do
        Select(FM, env, id)
        if id ~= "perf" and id ~= "learn:levelup" then -- (Level up's rows are stretches of a route, one cell each)
            -- a row with long texts and its steps line, whatever the tab lists
            local row = { key = KEY, id = KEY, name = LONG, steps = { LONG }, action = LONG, amount = 99999 }
            T.view.rowsCache = { row, { stepsOf = row } }
            T.Render()
        end
        fn(id)
    end
    -- the pages in the Auction House window (FRV-806, FRV-808), the marketplace closed: each with a long row
    T.view.frame:Hide()
    H.eq(FM.AHTabSelect("buy"), true, "(Buying)")
    env.Settle()
    local page = FM.AHPageView("buy")
    fn("Buying")
    page.rowsCache = { { key = KEY, id = KEY, name = LONG, group = "plan", groupTitle = LONG, need = 99999, upTo = 99999999, listed = 99999,
        cheapest = 99999999, live = true } }
    T.Render(page)
    fn("Buying, a long row")
    for _, id in ipairs({ "sell", "auctions" }) do
        H.eq(FM.AHTabSelect(id), true, "(" .. id .. ")")
        env.Settle()
        fn("FM " .. id)
        page = FM.AHPageView(id)
        page.rowsCache = { { key = KEY, id = KEY, name = LONG, units = 99999, listAt = 99999999, duration = 2, youGet = 9999999999,
            deposit = 99999999, profit = 9999999999, profitUnits = 99999, unit = 99999999, total = 99999, state = "running" } }
        T.Render(page)
        fn("FM " .. id .. ", a long row")
    end
    T.view.frame:Show()
    for _, dialog in ipairs(Dialogs(FM, env)) do
        dialog[2]()
        env.Settle()
        fn(dialog[1])
    end
end

H.test("no text reaches past its window, on any tab, in any dialog and in the sniper", function()
    local FM, env = Load()
    LongData(FM, env)
    EachState(FM, env, function(where) NoneOver(FM, where) end)
    -- (the sniper's two questions are one window)
    H.eq(#FM.LayoutWindows(), 3 + #Dialogs(FM, env), "every window was made, the Auction House window's pages too")
end)

H.test("the same with every text a very long one", function()
    local FM, env = Load()
    LongData(FM, env)
    local room, fit = {}, FM.FitText
    FM.FitText = function(fs, text, maxWidth, short)
        room[fs] = maxWidth
        return fit(fs, text, maxWidth, short)
    end
    EachState(FM, env, function(where)
        for _, window in ipairs(FM.LayoutWindows()) do
            if window:IsShown() then
                -- the texts with a place of their own: all at once, none moves another
                local old, fitted = {}, {}
                EachText(window, true, function(fs)
                    if room[fs] then
                        fitted[#fitted + 1] = fs
                    elseif Geometry.Bounded(fs) then
                        old[fs] = fs.text or ""
                        fs:SetText(LONG)
                    end
                end)
                NoneOver(FM, where)
                for fs, text in pairs(old) do fs:SetText(text) end
                -- those FM.FitText gives a width: one at a time, as wide as it may get
                for _, fs in ipairs(fitted) do
                    local text, width = fs.text, fs.width
                    fit(fs, LONG, room[fs])
                    NoneOver(FM, where .. " (" .. fs.madeAt .. ")")
                    fs:SetText(text)
                    fs:SetWidth(width)
                end
            end
        end
    end)
end)

H.test("no font string of a window can grow with its text", function()
    local FM, env = Load()
    LongData(FM, env)
    local lines, all = {}, {}
    for _, file in ipairs(FILES) do
        local n = 0
        for line in io.lines(ADDON .. "/" .. file) do
            n = n + 1
            lines[file:match("[^/]+$") .. ":" .. n] = line
            all[#all + 1] = line
        end
    end
    local source = table.concat(all, "\n")
    local free = {}
    EachState(FM, env, function()
        for _, window in ipairs(FM.LayoutWindows()) do
            EachText(window, false, function(fs)
                if Geometry.Bounded(fs) or fs.ofButton then return end -- (a button's label: the client's own)
                local parent = fs:GetParent()
                -- a page of the Auction House window is made with it and drawn when its tab is selected: looked at once it has a text
                for _, id in ipairs({ "buy", "sell", "auctions" }) do
                    local page = FM.AHPageView(id)
                    if page and window == page.frame and (fs.text or "") == "" then return end
                end
                if (fs == parent.TitleText or fs == parent.CharCount) and (fs.text or "") == "" then return end -- a template's
                local made = fs.madeAt:match("^[^ ]+")
                if (lines[made] or ""):find("local probe", 1, true) then return end -- measures texts, shows none
                local text = Geometry.Plain(fs.text)
                if text ~= "" and (source:find('"' .. text .. '"', 1, true) or source:find('"' .. text .. '|r"', 1, true)) then
                    return -- fixed words
                end
                free[fs.madeAt .. " " .. text:sub(1, 60)] = true
            end)
        end
    end)
    local out = {}
    for text in pairs(free) do out[#out + 1] = text end
    table.sort(out)
    H.eq(table.concat(out, "\n"), "", "font strings without a width (use FM.FitText)")
end)

-- FRV-1292: the profession dropdown's entries are long, the character's as long as a name gets
H.test("the filter row's controls never overlap on Picks, Craft, Learn and Level up; its dropdowns in full where there is room", function()
    local FM, env = Load()
    FM.CharacterChoices = function() return { { key = "Wwwwwwwwwwww", name = "Wwwwwwwwwwww", current = true } } end
    FM.ProfessionChoices = function() return { { value = "BS", name = "Blacksmithing" }, { value = "LW", name = "Leatherworking" } } end
    FM.OpenTable("picks")
    env.Settle()
    local T = FM.TableUI
    local f = T.view.frame
    local function Fill(dd)
        dd.fillMenu(dd, setmetatable({}, { __index = function() return function() end end }))
    end
    f.prof.GenerateMenu, f.char.GenerateMenu = Fill, Fill
    for _, all in ipairs({ false, true }) do
        FM.GetSettings().tableChar = all and "all" or nil
        for _, id in ipairs({ "picks", "latest", "learn", "learn:levelup" }) do
            Select(FM, env, id)
            T.Render()
            -- a click on each opens its menu, which the client fills again, with no draw after it
            Fill(f.prof)
            Fill(f.char)
            local shown = {}
            local function Add(name, part)
                if part and part:IsShown() and part:GetLeft() then shown[#shown + 1] = { name, part:GetLeft(), part:GetRight() } end
            end
            for _, name in ipairs({ "search", "learnList", "filtersButton", "rarities", "levelMode", "formula", "prof", "char", "refresh" }) do
                Add(name, f[name])
            end
            for _, key in ipairs({ "profitable", "skillUp", "learnProfitable" }) do
                local control = FM.FilterRowControl(key)
                Add(key .. "'s text", control.label)
                Add(key, control.check or control.dropdown)
            end
            Add("Target skill's text", f.levelUp.label)
            Add("Target skill", f.levelUp.target)
            table.sort(shown, function(a, b) return a[2] < b[2] end)
            for i = 2, #shown do
                H.eq(shown[i][2] >= shown[i - 1][3], true, string.format("%s: %s (to %d) and %s (from %d)", id, shown[i - 1][1],
                    shown[i - 1][3], shown[i][1], shown[i][2]))
            end
            H.eq(#shown >= 7, true, id .. ": its controls were looked at")
            H.eq(f.prof:GetWidth() >= 90 and f.char:GetWidth() >= 90, true, id .. ": neither dropdown under 90 px")
            if id == "picks" then
                H.same({ f.prof:GetWidth(), f.char:GetWidth() }, { f.prof.fitWidth, f.char.fitWidth }, "Picks has the room: in full")
            end
        end
    end
end)

H.test("the snapshot's age sits right left of Auto-refresh, or of the ? on a tab without it", function()
    local FM, env = Load()
    FM.OpenTable("picks")
    env.Settle()
    local f = FM.TableUI.view.frame
    local busy, with, without = FM.TradeBusy, 0, 0
    for _, computing in ipairs({ false, true }) do
        FM.TradeBusy = function() return computing end
        for _, id in ipairs(TABS) do
            Select(FM, env, id)
            local auto = f.autoRefresh:IsShown()
            if auto then with = with + 1 else without = without + 1 end
            local beside = auto and f.autoRefresh.label or f.help
            H.eq(beside:IsShown(), true, id .. ": the control beside it shows")
            H.eq(beside:GetLeft() - f.status:GetRight(), 12, id .. ": the gap")
            if id ~= "database:watch" and id ~= "picks" then
                H.eq(f.status:GetText():find("computing", 1, true) ~= nil, computing, id .. ": computing...")
            end
        end
    end
    H.eq(with > 0 and without > 0, true, "tabs with Auto-refresh and without")
    FM.TradeBusy = busy
end)

-- A font string of its own in a window of its own, for the helper's tests
local function One(FM, env)
    local window = env.CreateFrame("Frame", "TestWindow", env.UIParent)
    window:SetSize(300, 100)
    window:SetPoint("CENTER")
    local fs = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", window, "LEFT", 10, 0)
    return window, fs
end

H.test("FM.FitText: as wide as its text, at most the room; the short form where the text does not fit", function()
    local FM, env = Load()
    local _, fs = One(FM, env)
    H.eq(FM.FitText(fs, "Short", 200), 30, "5 letters of 5.6 px and 2 px")
    H.eq(fs:GetWidth(), 30, "the width it got")
    H.eq(FM.CutText(fs), nil, "nothing is cut")
    FM.FitText(fs, LONG, 200)
    H.eq(fs:GetWidth(), 200, "never wider than its room")
    H.eq(fs:CanWordWrap(), false, "one line")
    H.eq(FM.CutText(fs), LONG, "the whole text stays readable")
    FM.FitText(fs, LONG, 200, function() return "in short" end)
    H.eq(fs:GetText(), "in short", "the short form")
    H.eq(FM.CutText(fs), LONG, "its whole text")
    fs:SetText("something else")
    H.eq(FM.CutText(fs), "something else", "a text set past it: never the whole of the older one")
    H.eq(FM.FitText(fs, "", 200), 1, "an empty one takes no room")
end)

H.test("FM.LargerText: a point larger, in its own size when only that shows the whole text (FRV-1257)", function()
    local FM, env = Load()
    local _, fs = One(FM, env)
    fs:SetWordWrap(false)
    fs:SetWidth(200)
    local function Fill(letters)
        FM.LargerText(fs, ("x"):rep(letters), 200)
        return { (select(2, fs:GetFont())), FM.CutText(fs) ~= nil }
    end
    H.same(Fill(10), { 11, false }, "a short one")
    H.same(Fill(32), { 11, false }, "197 px")
    H.same(Fill(35), { 10, false }, "216 px, 196 in its own size: not cut")
    H.same(Fill(36), { 11, true }, "too long for both: large, its tooltip shows it")
    H.same(Fill(10), { 11, false }, "a short one again")
end)

-- The texts under the lists of the pages in the Auction House window at their longest, with five digits of gold
local MESSAGES = {
    sell = { "A vendor pays more: 99999g 99s 99c per unit after the 5% cut.", "A vendor pays more: 7s 50c per unit after the 5% cut.",
        "Not enough gold for the deposit (99999g 99s 99c).", "Type a price.", "Units: 1 to 99,999.", "Bid: less than the price.",
        "After the 5% cut under what it cost you (99999g 99s 99c each).", "Under half the cheapest listing (99999g 99s 99c): Post asks once more.",
        "The game blocked that click: click Post at 99999g 99s 99c.",
        "Checking the price at the AH...", "The AH is busy (its throttle): a moment.", "Price of the last scan, 23h ago.", LONG },
    buy = { "The AH did not answer the check of this item. Refresh tries again.", "The lowest bid on this auction is 99999g 99s 99c.",
        "Only auctions without a buyout: click one on the right to bid on it.", "Checking the price at the AH...",
        "The AH did not take the click. Checking the listing...",
        "Selection ended: the rest of that row is gone or not clear. Click an auction.", LONG }, -- (only its old size fits beside the bid box)
}

H.test("the message under the list of Selling, Buying and Cancelling is larger, and none is cut that fitted before (FRV-1257)", function()
    local FM, env = Load()
    LongData(FM, env)
    -- the line's font size with a text, checked against the room the page has for it
    local function Look(fs, text, where)
        local plain = Geometry.Plain(text)
        local room, _, size = fs:GetWidth(), fs:GetFont()
        local large, small = #plain * 11 * 0.56 + 2 <= room, #plain * 5.6 <= room
        H.eq(Geometry.Plain(fs:GetText()), plain, where .. ": the text")
        H.eq(size, (large or not small) and 11 or 10, where .. ": the size of " .. plain:sub(1, 60))
        H.eq(FM.CutText(fs) ~= nil, not small, where .. ": cut only when it was before: " .. plain:sub(1, 60))
    end
    local function Center(f) return (f:GetTop() + f:GetBottom()) / 2 end
    -- Selling, without and with the Bid box
    SellAsk(FM, env)
    FM.SellAskClose()
    local S = FM.sellState
    local bar = S.bar
    for _, kind in ipairs({ "c", "i" }) do
        FM.SearchKind = function() return kind end
        FM.GetSettings().tableSellBid = true
        for _, text in ipairs(MESSAGES.sell) do
            S.word = { text = text, at = env.GetTime() }
            FM.SellUpdateBar()
            H.eq(bar.bid:IsShown(), kind == "i", "(the Bid box)")
            Look(bar.line, text, "Selling, " .. kind)
        end
        H.eq(bar.line:GetLeft() - bar:GetLeft(), kind == "i" and 226 or 4, "right of the Bid box")
        local cells = { bar.deposit:GetParent(), bar.get:GetParent(), bar.profit:GetParent() }
        for i, x in ipairs({ 352, 486, 626 }) do
            H.same({ cells[i]:GetLeft() - bar:GetLeft(), Center(cells[i]) }, { x, Center(bar.line) }, "Deposit, You get and Profit beside it")
        end
        H.eq(bar.line:GetRight(), cells[1]:GetLeft() - 8, "it ends before Deposit")
    end
    -- Buying, without and with the bid box
    H.eq(FM.AHTabSelect("buy"), true, "(Buying)")
    env.Settle()
    bar = FM.AHPageView("buy").frame.buyBar
    bar:Show()
    local function Messages(bid, lineEnd)
        local where = bid and "Buying, the bid box" or "Buying"
        for _, text in ipairs(MESSAGES.buy) do
            FM.buyState.word = { text = text, till = env.GetTime() + 3 }
            FM.BuyUpdateBar()
            H.same({ bar.bid:IsShown(), bar.bidBox:IsShown() }, { bid, bid }, "(the bid box)")
            H.eq(bar:GetRight() - bar.line:GetRight(), lineEnd, where .. ": where the line ends")
            Look(bar.line, text, where)
        end
    end
    Messages(false, 184)
    -- one auction without a buyout, selected
    FM.live[KEY] = { t = env.clock, kind = "i", ladder = {}, qty = 0, own = 0, list = {},
        bids = { { auctionID = 7, minBid = 300, qty = 1 } } }
    H.eq(FM.BuyShowSelection("List", { { key = KEY, need = 1 } }), true, "(its row)")
    env.Settle()
    FM.buyState.picked = { [7] = { n = 1 } }
    Messages(true, 436)
    H.eq(bar.line:GetRight() <= bar.bidBox:GetLeft(), true, "it ends before the bid box")
    -- Cancelling: its one line under the list
    H.eq(FM.AHTabSelect("auctions"), true, "(Cancelling)")
    env.Settle()
    local v = FM.AHPageView("auctions")
    H.eq(select(2, v.frame.footer:GetFont()) >= 10, true, "Cancelling")
    FM.TableUI.ShowFooter(v, "1-12 of 12 auctions  ·  12 running (340 units), 3 undercut, read 2m ago")
    H.same({ (select(2, v.frame.footer:GetFont())), FM.CutText(v.frame.footer) }, { 11 }, "Cancelling")
    FM.TableUI.ShowFooter(v, ("x"):rep(105)) -- (588 of its 590 px in its own size)
    H.same({ (select(2, v.frame.footer:GetFont())), FM.CutText(v.frame.footer) }, { 10 }, "a long one: not cut")
    H.eq(select(2, FM.AHPageView("buy").frame.footer:GetFont()), 10, "Buying's footer stays: its message is the line in the bar")
end)

H.test("a cut text's tooltip shows it whole and wrapped, one that fits has none", function()
    local FM, env = Load()
    local _, fs = One(FM, env)
    local zone = FM.FitTip(fs)
    FM.FitText(fs, LONG, 200)
    zone.scripts.OnEnter(zone)
    H.same(env.GameTooltip.lines, { { text = LONG, wrap = true } }, "the whole text")
    zone.scripts.OnLeave(zone)
    FM.FitText(fs, "Short", 200)
    zone.scripts.OnEnter(zone)
    H.same(env.GameTooltip.lines, {}, "nothing cut, no tooltip")
end)

H.test("Profit's footer and the texts on its right stay in the window and show whole on hover", function()
    local FM, env = Load()
    LongData(FM, env)
    FM.OpenTable("picks")
    Select(FM, env, "perf")
    local f = FM.TableUI.view.frame
    H.eq(FM.CutText(f.footer), FM.PerfFooter(), "the footer is cut, its whole text kept")
    H.eq(f.footer:GetRight() <= f:GetRight() - 16, true, "it ends inside the window")
end)

H.test("First steps' lines scroll above the tutorial's buttons, never under them; what Continue lacks fits beside them (FRV-1283)", function()
    local FM, env = Load()
    FM.SnipeIsActive = function() return true end -- the page's longest: with the line about the wheel
    for i = 1, 90 do FM.GUIDE.steps[#FM.GUIDE.steps + 1] = { text = "Step " .. i .. ". " .. LONG } end -- more than fits
    FM.HelpOpen("steps")
    local f = env.ForeverMarketHelp
    local foot = f.foot
    H.eq(f.child:GetHeight() > f.scroll:GetHeight(), true, "the lines do not fit: they scroll")
    H.eq(f.scroll:GetBottom() >= foot:GetTop(), true, "the list ends above the buttons")
    H.eq(foot:GetBottom() > f:GetBottom(), true, "the buttons are inside the window")
    H.eq(foot.start:GetRight(), foot:GetRight(), "Begin tutorial at the right")
    FM.TourStart(FM.Tour(), true)
    FM.RefreshTourButtons()
    H.same({ foot.go:GetRight() == foot:GetRight(), foot.start:GetRight() < foot.go:GetLeft() }, { true, true },
        "Continue at the right, Start over left of it")
    -- every window the steps wait for, in two lines at most
    for _, wait in ipairs({ "Open the Auction House to go on.", "Open the Auction House for the Buying tab to go on.",
        "Open the sniper (/ffm snipe) to go on.", "Open the marketplace (/ffm) to go on." }) do
        foot.note:SetText(wait)
        H.eq(foot.note:GetUnboundedStringWidth() <= 2 * foot.note:GetWidth() * 0.9, true,
            wait .. ": " .. foot.note:GetUnboundedStringWidth() .. " in twice " .. foot.note:GetWidth())
    end
    local wide = foot:GetWidth()
    FM.HelpOpen("words")
    H.same({ foot:IsShown(), f.scroll:GetBottom() < foot:GetTop(), wide > 0 }, { false, true, true }, "another section: the whole height")
end)

H.test("Level up's Skill column holds its longest stretch beside the icon, its rows as in the narrowest window (FRV-1340)", function()
    local FM, env = Load()
    FM.OpenTable("picks")
    env.Settle()
    Select(FM, env, "learn:levelup")
    local T = FM.TableUI
    local row = { stretch = { from = 225, to = 300, gap = true }, levelUp = true, mode = "cheapest", prof = "Tailoring" }
    T.view.rowsCache = { row }
    T.Render()
    local cell
    for _, window in ipairs(FM.LayoutWindows()) do
        EachText(window, true, function(fs)
            if fs:GetText() == "225 - 300" then cell = fs end
        end)
    end
    H.eq(cell ~= nil, true, "the row is drawn")
    H.eq(cell:GetUnboundedStringWidth() <= cell:GetWidth(), true, cell:GetUnboundedStringWidth() .. " in " .. cell:GetWidth())
end)

H.test("Shift over a row adds the whole of its cut texts to its tooltip", function()
    local FM, env = Load()
    LongData(FM, env)
    FM.OpenTable("picks")
    Select(FM, env, "latest")
    local T = FM.TableUI
    local row = { key = KEY, id = KEY, name = LONG }
    T.view.rowsCache = { row }
    T.Render()
    local button
    for _, window in ipairs(FM.LayoutWindows()) do
        EachText(window, true, function(fs)
            if fs:GetParent().row == row then button = fs:GetParent() end
        end)
    end
    button.cells[1]:SetText(LONG)
    local function Has()
        for _, line in ipairs(env.GameTooltip.lines) do
            if line.text == LONG and line.wrap then return true end
        end
        return false
    end
    env.IsShiftKeyDown = function() return false end
    T.ShowRowTooltip(button)
    H.eq(Has(), false, "without Shift")
    env.IsShiftKeyDown = function() return true end
    T.ShowRowTooltip(button)
    H.eq(Has(), true, "with Shift")
    FM.GetSettings().rowTips, FM.GetSettings().rowTipShiftFull = false, false
    T.ShowRowTooltip(button)
    H.same(env.GameTooltip.lines, { { text = LONG, wrap = true } }, "with the row tooltips off: the text alone")
end)

H.test("/ffm debug layout lists the texts past an open window's edge", function()
    local FM, env = Load()
    local said = {}
    FM.Print = function(...) said[#said + 1] = table.concat({ ... }, " ") end
    FM.PrintLayout()
    H.eq(said[1]:find("no window is open", 1, true) ~= nil, true, "nothing open: " .. said[1])
    local window, fs = One(FM, env)
    FM.LayoutWindow(window)
    fs:SetText(LONG)
    FM.PrintLayout()
    H.eq(#said, 2, "one line per text")
    H.eq(said[2]:find("px past the right edge", 1, true) ~= nil, true, said[2])
    FM.FitText(fs, LONG, 200)
    FM.PrintLayout()
    H.eq(said[3]:find("no text past its window's edge (1 window open)", 1, true) ~= nil, true, said[3])
end)

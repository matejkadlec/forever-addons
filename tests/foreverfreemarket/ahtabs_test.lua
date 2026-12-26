-- ForeverFreeMarket ui/ah/Host.lua: Forever Free Market's tabs in the Auction House window and Auctionator's next to them (FRV-806,
-- FRV-807), with the embedded LibAHTab itself on a stub of Blizzard's window (tests/lib/ah_window.lua).
-- Rules:
--   * Buying, Selling and Cancelling, always in this order; each page shows its own parts alone (FRV-808)
--   * the tab comes at the first Auction House, right of Blizzard's; nothing is written on AuctionHouseFrame or its Tabs, and
--     only the library sets its display mode
--   * Buying off in Settings > Tabs, the marketplace off or "Use Auctionator tabs" on hides it at once; its page stays until
--     another tab is clicked; nothing leaves a gap in the row, whichever AddOn made its tabs first
--   * with one of ours shown Auctionator's four are hidden, else shown again; a hidden one that gets selected hands over to
--     ours, ours to Auctionator's when the setting is checked
--   * tabs laid out in another way than the library's version 5 are left alone: Auctionator's stay shown
--   * a page that cannot be made says so once and the rest goes on
--   * a click on a row with Auctionator's tabs used searches there, falls back to Blizzard's list when it cannot
--   * the window opens on the page of "Open the Auction House on" at every visit, on Blizzard's Buy when its tab does not show
--     (FRV-809)
--   * what another AddOn sends to Auctionator's search shows on Buying while Auctionator's tabs are hidden (FRV-812)
--   * the window's title on our pages is centered between the portrait and the leftmost "FFM:" button that shows, on every
--     other page where Blizzard has it (FRV-1145)
-- Whether the client selects a hidden button's page without a flash and stays free of taint is in-game QA.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("ah_window")

local ADDON = "addons/ForeverFreeMarket"
local THEIRS = { "Shopping", "Selling", "Cancelling", "Auctionator" }

-- The AddOn logged in with a scan saved, away from the Auction House. w.Auctionator(): Auctionator's four tabs, as it makes them
-- at its Auction House (with the shared library). options: UI.Install's
local function World(options)
    local FM, env = H.LoadAddon(ADDON, {})
    UI.Install(env, options)
    local w, queue = { FM = FM, env = env, theirs = {} }, {}
    env.C_Timer.After = function(delay, fn) queue[#queue + 1] = { at = env.clock + (tonumber(delay) or 0), fn = fn } end
    function w.Settle()
        for _ = 1, 100000 do
            local due
            for i, timer in ipairs(queue) do
                if timer.at <= env.clock then
                    due = i
                    break
                end
            end
            if not due then return end
            table.remove(queue, due).fn()
        end
        error("timers keep queueing new timers")
    end
    env.GetMoney = function() return 1000000 end
    env.InCombatLockdown = function() return false end
    for _, name in ipairs({ "IsShiftKeyDown", "IsControlKeyDown", "IsAltKeyDown" }) do env[name] = function() return false end end
    env.C_AuctionHouse = env.C_AuctionHouse or {}
    w.browsed = {}
    env.C_AuctionHouse.SendBrowseQuery = function(query) w.browsed[#w.browsed + 1] = query.searchString end
    for _, file in ipairs(AH.FILES) do
        local chunk = assert(loadfile(ADDON .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverFreeMarket", FM)
    end
    env.clock = FM.EPOCH + 400000 * 60
    env.FireEvent("ADDON_LOADED", "ForeverFreeMarket")
    env.FireEvent("PLAYER_LOGIN")
    w.Settle()
    FM.R().names = { ["901"] = "Silk Cloth" }
    FM.R().last = { t = env.clock, fp = {}, source = "fm" }
    FM.OnDeepScanSaved()
    w.Settle()
    w.lib = env.LibStub("LibAHTab-1-0")
    function w.Auctionator()
        FM.AuctionatorInstalled = function() return true end
        for _, name in ipairs(THEIRS) do
            local page = env.CreateFrame("Frame", nil, env.AuctionHouseFrame)
            w.theirs[name] = page
            w.lib:CreateTab("AuctionatorTabs_" .. name, page, name, "Auctionator")
        end
    end
    -- the Auction House opens; first: Auctionator makes its tabs before us (its own handler ran first)
    function w.Open(first)
        AH.Frame(env)
        if first then w.Auctionator() end
        env.FireEvent("AUCTION_HOUSE_SHOW")
        w.Settle()
    end
    function w.Click(tabId) UI.Fire(w.lib:GetButton(tabId), "OnClick") w.Settle() end
    function w.Set(key, value)
        FM.GetSettings()[key] = value
        FM.RefreshTable() -- (what every setting's checkbox does)
        w.Settle()
    end
    -- a tab's checkbox in Settings > Tabs: saved, then the redraw its click makes (settingspanel_test.lua)
    function w.Check(id, on)
        FM.SetTableTabChecked(id, on)
        FM.RefreshTable()
        w.Settle()
    end
    -- the page shown: "buy", a tab of Auctionator's, or "blizzard"
    function w.Page()
        for name, page in pairs(w.theirs) do if page:IsVisible() then return name end end
        return FM.AHPageShown() or #env.AuctionHouseFrame.displayMode > 0 and "blizzard" or nil
    end
    function w.Errors()
        local out = {}
        for _, line in ipairs(env.printed) do if line:find("|cFFFF0000", 1, true) then out[#out + 1] = line end end
        return out
    end
    return w
end

H.test("AH tabs: Buying comes at the first Auction House; the window's own fields and tabs stay Blizzard's", function()
    local w = World()
    local FM, env = w.FM, w.env
    H.same({ FM.AHTabSelect("buy"), FM.AHPageView("buy") }, { false, nil }, "away from the AH: nothing made")
    local ah = AH.Frame(env)
    -- what is written on the window from here on: only the library's display mode
    local before, writes = {}, {}
    for key, value in pairs(ah) do before[key] = value end
    local tabs = {}
    for i, tab in ipairs(ah.Tabs) do
        tabs[i] = {}
        for key, value in pairs(tab) do tabs[i][key] = value end
    end
    env.FireEvent("AUCTION_HOUSE_SHOW")
    w.Settle()
    H.eq(AH.Row(env), "Buying,Selling,Cancelling", "right of Blizzard's three")
    H.eq(w.Page(), "blizzard", "Blizzard's page stays the one shown")
    w.Click("ForeverMarket_Buy")
    H.same({ w.Page(), ah.title, w.lib:GetButton("ForeverMarket_Buy").lit }, { "buy", "Forever Free Market - Buying", true }, "a click shows it")
    for key, value in pairs(ah) do
        -- displayMode and title: SetSelected's (the library's); parts: the stub's own list of children, if it keeps one
        if before[key] ~= value and key ~= "SetDisplayMode" then writes[#writes + 1] = key end
    end
    table.sort(writes)
    H.eq(table.concat(writes, " "):gsub("displayMode ?", ""):gsub("title ?", ""), "", "no field of ours on AuctionHouseFrame")
    H.eq(#ah.Tabs, 3, "no tab in its list")
    for i, tab in ipairs(ah.Tabs) do
        for key, value in pairs(tab) do
            H.eq(key == "lit" or tabs[i][key] == value, true, "nothing on Blizzard's tab " .. i .. ": " .. tostring(key))
        end
    end
    -- closed and opened again: one tab, Blizzard's page
    AH.Reopen(env)
    w.Settle()
    H.same({ AH.Row(env), w.Page(), #w.Errors() }, { "Buying,Selling,Cancelling", "blizzard", 0 }, "the next visit")
end)

H.test("AH tabs: off in Settings > Tabs, and with the marketplace off: hidden at once, a page shown stays until another tab", function()
    local w = World()
    local FM, env = w.FM, w.env
    w.Open()
    w.Click("ForeverMarket_Buy")
    w.Check("buy", false)
    H.same({ AH.Row(env), w.Page(), FM.BuyTabOn() }, { "Selling,Cancelling", "buy", false }, "unchecked: the tab goes, the page stays")
    AH.Leave(env)
    H.eq(w.Page(), "blizzard", "another tab clicked")
    H.eq(FM.AHTabSelect("buy"), false, "it cannot be opened")
    w.Check("buy", true)
    H.eq(AH.Row(env), "Buying,Selling,Cancelling", "checked again: at its place")
    for _, id in ipairs({ "sell", "auctions" }) do
        w.Check(id, false)
        H.eq(AH.Row(env), id == "sell" and "Buying,Cancelling" or "Buying,Selling", id .. " off: gone at once, no gap")
        w.Check(id, true)
    end
    FM.SetTableGroupChecked("ah", false) -- (All Auction House tabs)
    FM.RefreshTable()
    H.eq(AH.Row(env), "", "the group off: all three")
    FM.SetTableGroupChecked("ah", true)
    FM.RefreshTable()
    FM.SetPartEnabled("market", false)
    w.Settle()
    H.eq(AH.Row(env), "", "the marketplace off")
    FM.SetPartEnabled("market", true)
    w.Settle()
    H.eq(AH.Row(env), "Buying,Selling,Cancelling", "and on")
    -- off before the first visit: never made
    local other = World()
    other.FM.SetTableGroupChecked("ah", false)
    other.Open()
    H.same({ other.FM.AHPageView("buy"), other.lib.internalState }, { nil, nil }, "nothing made while all are off")
    -- one on: all made, so one turned on later keeps its place
    other.Check("auctions", true)
    H.eq(AH.Row(other.env), "Cancelling", "one on")
    other.Check("buy", true)
    H.eq(AH.Row(other.env), "Buying,Cancelling", "the next one left of it")
end)

H.test("AH tabs: one set shows, no gap, whichever AddOn made its tabs first (FRV-807)", function()
    for _, first in ipairs({ true, false }) do
        local what = first and "Auctionator first: " or "ours first: "
        local w = World()
        local FM, env = w.FM, w.env
        w.Open(first)
        if not first then w.Auctionator() end
        H.eq(AH.Row(env), "Buying,Selling,Cancelling", what .. "ours, Auctionator's hidden")
        w.Set("useAuctionatorTabs", true)
        H.eq(AH.Row(env), "Shopping,Selling,Cancelling,Auctionator", what .. "checked: Auctionator's")
        w.Set("useAuctionatorTabs", false)
        H.eq(AH.Row(env), "Buying,Selling,Cancelling", what .. "unchecked: ours")
        FM.SetTableGroupChecked("ah", false)
        FM.RefreshTable()
        H.eq(AH.Row(env), "Shopping,Selling,Cancelling,Auctionator", what .. "none of ours on: Auctionator's come back")
        FM.SetTableGroupChecked("ah", true)
        FM.RefreshTable()
        AH.Reopen(env)
        w.Settle()
        H.same({ AH.Row(env), #w.Errors() }, { "Buying,Selling,Cancelling", 0 }, what .. "the next visit")
        -- a tab of a third AddOn stays
        w.lib:CreateTab("Other_Tab", env.CreateFrame("Frame", nil, env.AuctionHouseFrame), "Other")
        H.eq(AH.Row(env), "Buying,Selling,Cancelling,Other", what .. "another AddOn's tab stays, side by side")
    end
end)

H.test("AH tabs: a hidden tab that gets selected hands over to the one shown for the same job", function()
    for _, first in ipairs({ true, false }) do
        local w = World()
        w.Open(first)
        if not first then w.Auctionator() end
        -- Auctionator's default tab, its Alt+click on a bag item: it selects its own hidden tab
        w.Click("AuctionatorTabs_Shopping")
        H.eq(w.Page(), "buy", "Shopping: Buying")
        AH.Leave(w.env)
        w.Click("AuctionatorTabs_Selling")
        H.eq(w.Page(), "sell", "Selling: Selling")
        w.Click("AuctionatorTabs_Cancelling")
        H.eq(w.Page(), "auctions", "Cancelling: Cancelling")
        w.Click("AuctionatorTabs_Auctionator")
        H.eq(w.Page(), "buy", "Auctionator's own tab: the first of ours")
        -- checked with our page shown: Auctionator's for its job; one of Auctionator's stays as it is
        w.Set("useAuctionatorTabs", true)
        H.eq(w.Page(), "Shopping", "checked: Shopping in Buying's place")
        w.Click("AuctionatorTabs_Cancelling")
        H.eq(w.Page(), "Cancelling", "its own tabs work as before")
        w.Set("useAuctionatorTabs", false)
        H.eq(w.Page(), "auctions", "unchecked while Cancelling shows: Cancelling")
        H.eq(#w.Errors(), 0, "no error")
    end
end)

H.test("AH tabs: a row laid out in another way than the library's version 5 is left alone", function()
    local w = World()
    AH.Frame(w.env)
    w.Auctionator()
    local moved = w.lib:GetButton("AuctionatorTabs_Selling")
    moved:SetPoint("LEFT", w.lib:GetButton("AuctionatorTabs_Shopping"), "RIGHT", 9, 0)
    w.env.FireEvent("AUCTION_HOUSE_SHOW")
    w.Settle()
    local shown = {}
    for _, tab in ipairs(w.lib.internalState.Tabs) do if tab:IsShown() then shown[#shown + 1] = tab:GetText() end end
    H.eq(table.concat(shown, ","), "Shopping,Selling,Cancelling,Auctionator,Buying,Selling,Cancelling", "nothing hidden, ours after them")
    H.same({ (moved:GetPoint(1)) }, { "LEFT" }, "and nothing moved")
end)

H.test("AH tabs: a page that cannot be made says so once, a click then searches in Blizzard's window", function()
    local w = World()
    local FM = w.FM
    local create = FM.TableUI.CreateView
    FM.TableUI.CreateView = function() error("no view") end
    w.Open()
    AH.Reopen(w.env)
    w.Settle()
    FM.RefreshTable()
    H.eq(#w.Errors(), 3, "one line per page: " .. tostring(w.Errors()[1]))
    H.eq(FM.AHTabSelect("buy"), false, "it cannot be selected")
    FM.TableUI.CreateView = create
end)

H.test("a click on a row with Auctionator's tabs used: its Shopping tab, Blizzard's list when that fails (FRV-807)", function()
    local w = World()
    local FM, env = w.FM, w.env
    w.Open(true)
    local searched, refuse = {}, false
    env.Auctionator = { API = { v1 = { MultiSearchExact = function(caller, names)
        if refuse then error("not this name") end
        searched[#searched + 1] = caller .. ": " .. table.concat(names, ",")
    end } } }
    env.AuctionHouseFrame.SetSearchText = function() end
    FM.OpenTable("flips")
    w.Settle()
    local row = { key = "901", kind = "under", units = 12, top = 80 }
    local function Click()
        searched, w.browsed = {}, {}
        FM.TableRowClick({ row = row }, "LeftButton")
        w.Settle()
        return searched[1], w.browsed[1]
    end
    H.same({ Click() }, { nil, nil }, "off: neither")
    H.eq(w.Page(), "buy", "Buying")
    AH.Leave(env)
    w.Set("useAuctionatorTabs", true)
    H.same({ Click() }, { "ForeverFreeMarket: Silk Cloth", nil }, "on: Auctionator's search by its exact name")
    H.eq(FM.GuideHint("row.search"), "LMB: search it on the AH", "the row's hint")
    refuse = true
    H.same({ Click() }, { nil, "Silk Cloth" }, "refused: Blizzard's list")
    refuse = false
    -- the Buying tab alone off: Blizzard's list, as before (FRV-738)
    w.Set("useAuctionatorTabs", false)
    w.Check("buy", false)
    H.same({ Click() }, { nil, "Silk Cloth" }, "the tab off, the setting off: Blizzard's list")
    H.same({ FM.TableTabShown(), #w.Errors() }, { "flips", 0 }, "the marketplace's tab stays")
end)

H.test("the marketplace opened on a saved or named Buy tab: the first tab, Buying in the Auction House window (FRV-806)", function()
    local w = World()
    local FM, env = w.FM, w.env
    FM.GetSettings().tableTab = "buy"
    FM.OpenTable()
    w.Settle()
    H.eq(FM.TableTabShown(), "picks", "saved by an earlier version: the first tab")
    FM.TableUI.view.frame:Hide()
    local from = #env.printed
    FM.OpenTable("buy")
    H.same({ FM.TableUI.view.frame:IsShown(), #env.printed > from and env.printed[#env.printed]:find("Open the Auction House", 1, true) ~= nil },
        { false, true }, "away from the AH: the chat says to open it")
    w.Open()
    FM.OpenTable("buy")
    w.Settle()
    H.same({ w.Page(), FM.TableUI.view.frame:IsShown() }, { "buy", false }, "at the AH: its tab, the marketplace stays closed")
end)

H.test("AH tabs: while you type in a box of Buying no tooltip shows, as in the marketplace (review round 1 of PR 334)", function()
    local w = World()
    local FM, env = w.FM, w.env
    w.Open()
    w.Click("ForeverMarket_Buy")
    FM.GetSettings().tableShiftTips = true
    local focus
    env.GetCurrentKeyBoardFocus = function() return focus end
    H.eq(FM.TableTipWanted("hover"), true, "no focus: on hover")
    local inner = env.CreateFrame("Frame", nil, FM.AHPageView("buy").frame)
    focus = env.CreateFrame("EditBox", nil, inner)
    env.IsShiftKeyDown = function() return true end
    H.same({ FM.TableTipWanted("hover"), FM.TableTipWanted("shift") }, { false, false }, "a box of the page: none, Shift or not")
    focus = env.CreateFrame("EditBox", nil, env.AuctionHouseFrame)
    H.eq(FM.TableTipWanted("hover"), true, "a box of Blizzard's own window: as before")
end)

-- FRV-808: Sell and Auctions left the marketplace; what they had around their list is on their page alone
H.test("AH tabs: Selling with its panel and bar, Cancelling with its bar, nothing past the window; the marketplace has neither", function()
    local w = World()
    local FM = w.FM
    FM.OpenTable("picks")
    w.Open()
    local market = FM.TableUI.view.frame
    local bars = { sell = FM.sellState.bar, auctions = FM.auctionsCancelState.bar }
    for _, id in ipairs({ "sell", "auctions", "buy" }) do
        H.eq(FM.AHTabSelect(id), true, "(" .. id .. ")")
        w.Settle()
        local f = FM.AHPageView(id).frame
        H.same({ f:IsVisible(), f.search:IsVisible(), f.footer:IsVisible() }, { true, true, true }, id .. ": its list's controls")
        for name, bar in pairs(bars) do H.eq(bar:IsVisible(), name == id, id .. ": the bar of " .. name) end
        H.eq(FM.sellState.panel:IsVisible(), id == "sell", id .. ": Sell's listings panel")
        for _, name in ipairs({ "budget", "formula", "autoRefresh", "filtersButton", "rarities", "itemsList" }) do
            H.eq(f[name] == nil or not f[name]:IsVisible(), true, id .. ": no " .. name)
        end
    end
    H.same({ market.sellPanel, FM.TableTabShown() }, { nil, "picks" }, "the marketplace: Picks, no panel of Sell")
    -- the columns fit their list
    local function Width(columns)
        local n = 0
        for _, col in ipairs(columns) do n = n + col.width end
        return n
    end
    H.eq(Width(FM.SELL_COLUMNS), FM.SELL_LIST_W, "Sell's columns fill its list")
    H.eq(Width(FM.AUCTIONS_COLUMNS) <= 762, true, "Auctions' columns fit the page")
end)

H.test("AH tabs: after a ban icon's click only Cancelling waits for the pointer, the marketplace is drawn (FRV-808)", function()
    local w = World()
    local FM = w.FM
    FM.OpenTable("picks")
    w.Open()
    w.Click("ForeverMarket_Auctions")
    local page, market = FM.AHPageView("auctions"), FM.TableUI.view
    FM.AuctionsHold = function() return true end
    page.rowsCache, market.rowsCache = page.rowsCache or {}, "old"
    local kept = page.rowsCache
    FM.RefreshTable()
    H.same({ page.rowsCache == kept, market.rowsCache ~= "old" }, { true, true }, "its rows stay, the marketplace has new ones")
    FM.RefreshTable(page)
    H.eq(page.rowsCache == kept, true, "asked for alone: it waits too")
    FM.AuctionsHold = function() return false end
    FM.RefreshTable()
    H.eq(page.rowsCache ~= kept, true, "the pointer gone: drawn")
end)

H.test("AH tabs: the window opens on the tab you chose, each time; Blizzard's Buy when that tab does not show (FRV-809)", function()
    for _, id in ipairs({ "buy", "sell", "auctions" }) do
        local w = World()
        w.FM.GetSettings().ahOpensOn = id
        local function Blizzard() -- whether a page of Blizzard's shows
            local mode = w.env.AuctionHouseFrame.displayMode
            return mode ~= nil and #mode > 0
        end
        AH.Frame(w.env)
        w.env.FireEvent("AUCTION_HOUSE_SHOW")
        H.eq(w.Page(), "blizzard", id .. ": not before Blizzard's own page is set")
        w.Settle()
        H.same({ w.Page(), Blizzard() }, { id, false }, id .. ": the first visit, Blizzard's page gone")
        AH.Reopen(w.env)
        w.Settle()
        H.same({ w.Page(), Blizzard() }, { id, false }, id .. ": the second")
        AH.Leave(w.env)
        w.Settle()
        H.eq(w.Page(), "blizzard", id .. ": another tab is a click away")
        w.Check(id, false)
        AH.Reopen(w.env)
        w.Settle()
        H.eq(w.Page(), "blizzard", id .. " off in Settings > Tabs")
        w.Check(id, true)
        w.Auctionator()
        w.Set("useAuctionatorTabs", true)
        AH.Reopen(w.env)
        w.Settle()
        H.eq(w.Page(), "blizzard", id .. ": Auctionator's tabs used")
        w.Set("useAuctionatorTabs", false)
        AH.Reopen(w.env)
        w.env.AuctionHouseFrame:Hide()
        w.env.FireEvent("AUCTION_HOUSE_CLOSED")
        w.Settle()
        H.same({ w.Page(), #w.Errors() }, { "blizzard", 0 }, id .. ": closed again in the same moment, nothing selected")
    end
end)

-- Auctionator's public searches: each opens its Shopping tab, as the real ones do
local function Searches(w)
    local calls, v1 = {}, {}
    for _, name in ipairs({ "MultiSearch", "MultiSearchExact", "MultiSearchAdvanced" }) do
        v1[name] = function(caller)
            calls[#calls + 1] = name .. " " .. caller
            w.lib:SetSelected("AuctionatorTabs_Shopping")
        end
    end
    w.env.Auctionator = { API = { v1 = v1 } }
    return v1, calls
end

-- Buying's list as it shows: "<list> <title>: <key>x<units> ..."
local function BuyList(FM)
    local id = FM.GetSettings().buyList
    local group = FM.BuyGroups(id, FM.AHPageView("buy").search.buy)[1]
    local out = {}
    for i, item in ipairs(group and group.items or {}) do out[i] = item.key .. (item.need and "x" .. item.need or "") end
    return id .. " " .. tostring(group and group.title) .. ": " .. table.concat(out, " ")
end

H.test("AH tabs: a search sent to Auctionator shows on Buying while Auctionator's tabs are hidden (FRV-812)", function()
    local w = World()
    local FM, env = w.FM, w.env
    for key, name in pairs({ ["2770"] = "Copper Ore", ["2771"] = "Tin Ore", ["11"] = "Twin Ring", ["12"] = "Twin Ring" }) do
        FM.R().names[key] = name
    end
    local v1 = Searches(w)
    w.Open(true)
    local function Said() return (tostring(FM.buyState.said and FM.buyState.said.text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    v1.MultiSearchExact("Test", { "Copper Ore", "Tin Ore" })
    w.Settle()
    H.same({ w.Page(), BuyList(FM), Said() }, { "buy", "selection Test: 2770 2771", "nil" }, "two exact names")
    v1.MultiSearchAdvanced("Crafter", { { searchString = "tin ore", quantity = 12, isExact = true }, { searchString = "Silk Cloth", quantity = 0 },
        { searchString = "Ore", minLevel = 5 }, { searchString = "Twin Ring" } })
    w.Settle()
    H.same({ BuyList(FM), Said() }, { "selection Crafter: 2771x12 901", "2 of 4 searches left out: they name no single item" },
        "the units; a part of a name and a name of two items are counted")
    v1.MultiSearch("Test", { "Copper Ore", "Nothing Known" })
    w.Settle()
    H.eq(Said(), "1 of 2 searches left out: it names no single item", "one of them")
    -- one term that is no item: searched by its text
    w.browsed = {}
    env.C_AuctionHouse.GetBrowseResults = function() return {} end
    v1.MultiSearch("Test", { "Ore" })
    w.Settle()
    H.same({ BuyList(FM), w.browsed[1] }, { "search All items: 2770 2771", "Ore" }, "the names with it, and the AH asked")
    -- a filter string and terms that are nothing
    v1.MultiSearch("Test", { "Copper Ore;;1;5" })
    w.Settle()
    H.eq(BuyList(FM), "selection Test: 2770", "its name before the filters")
    for _, terms in ipairs({ {}, { "" }, { {} }, { 5 } }) do v1.MultiSearch("Test", terms) end
    v1.MultiSearch("Test")
    w.Settle()
    H.same({ BuyList(FM), #w.Errors() }, { "selection Test: 2770", 0 }, "nothing to show: nothing changes")
end)

H.test("AH tabs: a search sent to Auctionator is its own with its tabs in use, Buying off, the AH closed or the functions missing (FRV-812)", function()
    local w = World()
    local FM, env = w.FM, w.env
    local v1, calls = Searches(w)
    v1.MultiSearchAdvanced = nil
    w.Open(true)
    H.eq(BuyList(FM), "plan nil: ", "Buying's own list")
    w.Set("useAuctionatorTabs", true)
    v1.MultiSearchExact("Test", { "Silk Cloth" })
    w.Settle()
    H.same({ w.Page(), BuyList(FM) }, { "Shopping", "plan nil: " }, "Auctionator's tabs in use: its Shopping tab")
    w.Set("useAuctionatorTabs", false)
    w.Check("buy", false)
    v1.MultiSearchExact("Test", { "Silk Cloth" })
    w.Settle()
    H.eq(BuyList(FM), "plan nil: ", "Buying hidden")
    local printed = #env.printed
    H.eq(env.printed[printed]:find("Buying is hidden: Settings > Tabs", 1, true) ~= nil, true, "the chat says so")
    v1.MultiSearchExact("Test", {})
    H.eq(#env.printed, printed, "nothing sent: no line")
    w.Check("buy", true)
    AH.Reopen(env)
    w.Settle()
    local show, shows = FM.BuyShowSent, 0
    FM.BuyShowSent = function(...) shows = shows + 1 return show(...) end
    v1.MultiSearchExact("Test", { "Silk Cloth" })
    w.Settle()
    H.eq(shows, 1, "hooked once, whatever the visits")
    H.same({ BuyList(FM), #calls, #w.Errors() }, { "selection Test: 901", 4, 0 }, "and again with it")
    env.AuctionHouseFrame:Hide()
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    v1.MultiSearchExact("Late", { "Silk Cloth" })
    H.eq(BuyList(FM), "selection Test: 901", "the AH closed")
    -- its tabs shown beside ours (a row laid out in another way, so none is hidden): its own Shopping tab
    local both = World()
    local own = Searches(both)
    AH.Frame(both.env)
    both.Auctionator()
    both.lib:GetButton("AuctionatorTabs_Selling"):SetPoint("LEFT", both.lib:GetButton("AuctionatorTabs_Shopping"), "RIGHT", 9, 0)
    both.env.FireEvent("AUCTION_HOUSE_SHOW")
    both.Settle()
    own.MultiSearchExact("Test", { "Silk Cloth" })
    both.Settle()
    H.same({ both.Page(), BuyList(both.FM) }, { "Shopping", "plan nil: " }, "Auctionator's tabs not hidden")
    -- without the API, or without Auctionator
    for _, auctionator in ipairs({ { API = {} }, {}, false }) do
        local other = World()
        other.env.Auctionator = auctionator or nil
        other.Open()
        H.same({ other.Page(), #other.Errors() }, { "blizzard", 0 }, "no API")
    end
end)

---------------------------------------------------------------- the window's title (FRV-1145)

-- The title's middle and right end, px from the window's left edge, with the edge of the leftmost button that shows (nil: none)
local function TitlePlace(env)
    local left, right = AH.Title(env)
    local edge
    for _, name in ipairs({ "ForeverMarketAHButton", "ForeverMarketAHScanButton", "ForeverMarketAHTableButton" }) do
        local button = env[name]
        if button:IsShown() then edge = math.min(edge or 9999, button:GetLeft() - env.AuctionHouseFrame:GetLeft()) end
    end
    return (left + right) / 2, right, edge
end

local BLIZZARD_MIDDLE = (58 + 800 - 24) / 2 -- PortraitFrameTemplate's title in a window of 800

H.test("AH title: on our pages centered between the portrait and the leftmost button, for every set of buttons shown (FRV-1145)", function()
    local w = World({ geometry = true })
    local FM, env = w.FM, w.env
    w.Open()
    local middle, _, edge = TitlePlace(env)
    H.same({ middle, env.AuctionHouseFrame.TitleContainer.moves }, { BLIZZARD_MIDDLE, 1 }, "Blizzard's Buy page: never touched")
    for _, page in ipairs({ "Buy", "Sell", "Auctions" }) do
        w.Click("ForeverMarket_" .. page)
        local all = {}
        -- the sniper's button goes with the sniper, the table's with the marketplace (whose pages stay until another tab is
        -- clicked), all three with "Show the FFM: buttons on the Auction House window"
        for _, sniper in ipairs({ true, false }) do
            for _, market in ipairs({ true, false }) do
                for _, buttons in ipairs({ true, false }) do
                    FM.SniperEnabled = function() return sniper end
                    FM.MarketEnabled = function() return market end
                    FM.GetSettings().ahButtons = buttons
                    FM.UpdateAHButton()
                    local what = page .. (sniper and " snipe" or "") .. (market and " table" or "") .. (buttons and "" or " all off")
                    local right
                    middle, right, edge = TitlePlace(env)
                    if buttons then
                        H.eq(right < edge, true, what .. ": ends left of the buttons")
                        H.eq(math.abs(middle - (58 + edge - 6) / 2) < 0.01, true, what .. ": centered up to them")
                        all[edge] = true
                    else
                        H.same({ edge, middle }, { nil, BLIZZARD_MIDDLE }, what .. ": Blizzard's place")
                    end
                end
            end
        end
        local places = 0
        for _ in pairs(all) do places = places + 1 end
        H.eq(places, 4, page .. ": four sets of buttons, four edges")
        FM.SniperEnabled, FM.MarketEnabled = function() return true end, function() return true end
        FM.GetSettings().ahButtons = true
        FM.UpdateAHButton()
    end
end)

H.test("AH title: Blizzard's place on its own tabs and Auctionator's, ours again on ours, also at the next visit (FRV-1145)", function()
    local w = World({ geometry = true })
    local FM, env = w.FM, w.env
    w.Open(true)
    w.Click("ForeverMarket_Buy")
    local ours = TitlePlace(env)
    H.eq(ours < BLIZZARD_MIDDLE, true, "our page: left of the buttons")
    local moves = env.AuctionHouseFrame.TitleContainer.moves
    FM.UpdateAHButton()
    H.eq(env.AuctionHouseFrame.TitleContainer.moves, moves, "nothing changed: not moved again")
    for _, mode in ipairs({ "Buy", "ItemSell", "Auctions" }) do
        env.AuctionHouseFrame:SetDisplayMode(env.AuctionHouseFrameDisplayMode[mode])
        H.same({ (TitlePlace(env)), env.AuctionHouseFrame.title }, { BLIZZARD_MIDDLE, "Auction House" }, "Blizzard's " .. mode)
        w.Click("ForeverMarket_Auctions")
        H.eq((TitlePlace(env)), ours, "back on ours")
        w.Click("ForeverMarket_Sell")
        H.eq((TitlePlace(env)), ours, "from one of ours to another")
    end
    -- the window closed on our page and opened again on Blizzard's, then ours
    AH.Reopen(env)
    w.Settle()
    H.eq((TitlePlace(env)), BLIZZARD_MIDDLE, "the next visit: Blizzard's page")
    w.Click("ForeverMarket_Buy")
    H.eq((TitlePlace(env)), ours, "and ours")
    -- Auctionator's pages have Blizzard's place too
    w.Set("useAuctionatorTabs", true)
    H.same({ w.Page(), (TitlePlace(env)) }, { "Shopping", BLIZZARD_MIDDLE }, "Auctionator's page")
    H.eq(#w.Errors(), 0, "no error")
end)

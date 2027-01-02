-- ForeverFreeMarket: a guard against getting slower again, counted without a clock (FRV-1228, from the analysis FRV-1207).
-- The whole AddOn runs on the stub client, plays short scenes on a small market, and how often it does something is
-- counted. Rules:
--   * no count is over its ceiling in CEILINGS; the message names the count, the value and the ceiling
--   * a ceiling is the number the AddOn is meant to keep ("stays"), or today's value on this market with the ticket that
--     lowers it: that ticket lowers the ceiling here in its own pull request
--   * every count of the table is counted by a scene, and every counter is proved first: a scene in which it must count
--     something, so that a renamed function fails the test and does not read as 0
-- What is counted is wrapped from here; the AddOn has nothing for it. How a ceiling is changed: tests/README.md. What needs
-- a clock (milliseconds, a frame's length, memory) is in "Performance budgets" of addons/ForeverFreeMarket/REFERENCE.md.

local H = require("harness")
local UI = require("ui_stubs")
local AHW = require("ah_window")
local AH = require("test_ah")
local Sc = require("ah_scene")
local Sn = require("ah_sniper")
local M = require("passmarket")
local W = require("holdings")
local F = require("fixtures")

---------------------------------------------------------------- the ceilings

-- name = { what is counted, ceiling, who lowers it to what ("stays": nobody) }
local CEILINGS = {
    -- a pass (trade/calc/Pass.lua)
    itemRequests = { "item requests in a second pass on unchanged data", 0, "stays" },
    filterPasses = { "whole passes after a changed filter, where the rows could stay", 0, "stays" },
    buyPasses = { "whole passes after a purchase with nothing else new", 0, "stays" },
    mailPasses = { "whole passes after a mail with nothing else new", 0, "stays" },
    craftPasses = { "whole passes after a craft with nothing else new", 0, "stays" },
    startRows = { "times the rows are built at a pass's start", 1, "FRV-867 to 0" },
    parses = { "times a record is parsed by the trade pass and the Items pass together", 1, "stays" },
    trialTables = { "tables made per trial of a plan", 1, "stays" },
    -- the marketplace's window (ui/table/)
    openRenders = { "renders per opening", 1, "stays" },
    cellsAgain = { "cells placed again in a second render with the same columns", 0, "stays" },
    menus = { "dropdown menus made per render with nothing new", 0, "stays" },
    providers = { "new data providers per refresh of the same shape", 0, "stays" },
    passRenders = { "renders while a pass computes", 0, "stays" },
    idleRenders = { "renders in 30 idle seconds with the window open", 0, "stays" },
    worthReads = { "readings of what you hold per redraw of Profit with nothing new", 1, "FRV-868 to 0" },
    -- at the Auction House
    showHandlers = { "handlers run by AUCTION_HOUSE_SHOW", 22, "stays" }, -- (22 since FRV-1042: the record's, which has to be the first)
    closeHandlers = { "handlers run by AUCTION_HOUSE_CLOSED", 21, "stays" },
    showRequests = { "requests sent inside AUCTION_HOUSE_SHOW", 0, "stays" },
    closeRequests = { "requests sent inside AUCTION_HOUSE_CLOSED", 0, "stays" },
    clickSearches = { "searches for a click on a row", 1, "stays" },
    clickAgain = { "searches for a click on the row again within a minute", 0, "stays" },
    cancelRows = { "row builds of Cancelling in 30 s with nothing changed", 0, "stays" },
    queueTicks = { "ticks of the search queue in 30 s with an empty list", 0, "stays" },
    buyStarts = { "purchases started for Buy of a stackable good", 1, "stays" },
    buyConfirms = { "purchases confirmed for Buy of a stackable good", 1, "stays" },
    buySearches = { "searches for Buy of a stackable good", 1, "stays" },
    posts = { "posts for a click on Post", 1, "stays" },
    stepStarts = { "purchases started per wheel step of the sniper", 1, "stays" },
    stepConfirms = { "purchases confirmed per wheel step of the sniper", 1, "stays" },
    -- away from it
    clocks = { "OnUpdate scripts running with the Auction House never opened", 0, "stays" },
    cooldownReads = { "cooldown reads in a fight of 20 global cooldowns", 0, "stays" },
    tooltipPrices = { "price lookups per refresh of an unchanged item tooltip", 0, "stays" },
    hintUses = { "searches for the best use of an Items row per list of its click hints", 1, "stays" },
    channelWork = { "passes, data changes and redraws after 50 channel messages", 0, "stays" },
    importPasses = { "calls of FM.OnDeepScanSaved per import", 1, "stays" },
    importAppends = { "calls of FM.AppendDetail per record appended by an import", 1, "stays" },
}

-- What is wrong with a value of a count, nil when it keeps to its ceiling
local function Over(name, value)
    local what, ceiling, by = unpack(CEILINGS[name])
    if value <= ceiling then return nil end
    return ("%s (%s): %s, its ceiling is %d (%s)"):format(what, name, tostring(value), ceiling, by)
end

local counted = {}
local function Count(name, value)
    if not CEILINGS[name] then error("no ceiling for the count " .. tostring(name)) end
    counted[name] = value
    if os.getenv("COUNTS") then print(("  %-14s %4s of %d"):format(name, tostring(value), CEILINGS[name][2])) end
    H.eq(Over(name, value), nil, "over a ceiling")
end

---------------------------------------------------------------- the counters

-- Counts the calls of owner[name] from now on; returns a function that gives them and starts again at 0
local function Calls(owner, name)
    local real, n = owner[name], 0
    if type(real) ~= "function" then error("nothing to count: " .. name .. " is gone", 2) end
    owner[name] = function(...)
        n = n + 1
        return real(...)
    end
    return function()
        local calls = n
        n = 0
        return calls
    end
end

-- A counter that must have counted something in the scene before (it is proved, and starts again at 0)
local function Proved(taken, what)
    H.eq(taken > 0, true, "(the counter works: " .. what .. ")")
end

-- An item the client answers for again and again, though its data say nothing new: a pattern whose tooltip has no skill
local PATTERN = 990001
local function Answering(FM, env, Later)
    FM.R().names[tostring(PATTERN)] = "Pattern: Boots"
    env.C_TooltipInfo = { GetItemByID = function(id)
        if id == PATTERN then return { lines = { { leftText = "Pattern: Boots" } } } end
    end }
    env.C_Item.IsItemDataCachedByID = function() return true end
    env.C_Item.RequestLoadItemDataByID = function(id)
        Later(function() env.FireEvent("ITEM_DATA_LOAD_RESULT", id, true) end)
    end
    return Calls(env.C_Item, "RequestLoadItemDataByID")
end

-- The whole AddOn on the small market (passmarket.lua) at the door of the test Auction House, logged in, its passes over.
-- w: the Auction House's world with FM, env, Settle() (the passes asked for are over) and the counters menus() and
-- providers()
local function Market()
    local w, menus
    local FM, env = M.Load(AHW.FILES, function(env)
        w = AH.Into(env, { ui = true, frame = 0.05, clock = 1767225600 + 400000 * 60 })
        env.UnitClass = env.UnitClass or function() return "Hunter", "HUNTER", 3 end
        -- every look at the clock takes a millisecond: a pass goes over many frames and is written into the timing records
        local ms = 0
        env.debugprofilestop = function()
            ms = ms + 1
            return ms
        end
        -- the stubs' dropdown has no GenerateMenu, which the AddOn asks for first
        local dropdown = { Generate = function() end }
        menus = Calls(dropdown, "Generate")
        local Create = env.CreateFrame
        env.CreateFrame = function(kind, name, parent, template)
            local frame = Create(kind, name, parent, template)
            if template == "WowStyle1DropdownTemplate" then
                frame.GenerateMenu = function() dropdown.Generate() end
                frame.SetupMenu = function(self, generator) self.menuGenerator = generator end
                frame.SetSelectionText = function(self, text) self.selectionFunc = text end
            end
            return frame
        end
    end)
    w.FM, w.menus, w.providers = FM, menus, Calls(env, "CreateDataProvider")
    w.requests = Answering(FM, env, function(answer) env.C_Timer.After(0.1, answer) end)
    function w.Settle()
        w.Run(0.1)
        H.eq(w.Until(function() return not FM.TradeBusy() and not FM.DatabaseBusy() end, 60), true, "(the passes end)")
        w.Run(1)
    end
    w.Fire("PLAYER_LOGIN")
    w.Run(1)
    w.Settle()
    w.Run(30)
    w.Settle()
    return w
end

-- Renders of the marketplace's window: each asks once whether the shown tab's settings changed
local function Renders(w)
    local taken = Calls(w.FM, "FollowTabInputs")
    w.FM.RefreshTable()
    H.eq(taken(), 1, "(the counter works: a refresh is one render)")
    return taken
end

-- The marketplace open on a tab, everything drawn
local function Open(w, tab)
    w.FM.OpenTable(tab)
    w.Settle()
end

-- How many functions of the AddOn an event calls
local function Handlers(FM, event)
    for i = 1, 60 do
        local name, value = debug.getupvalue(FM.On, i)
        if name == "handlers" then return #value[event] end
        if not name then break end
    end
    error("core/Core.lua's FM.On keeps its handlers elsewhere: count them there")
end

---------------------------------------------------------------- the check itself

H.test("counts: a count over its ceiling fails with its name, its value and its ceiling", function()
    H.eq(Over("openRenders", CEILINGS.openRenders[2]), nil, "at its ceiling")
    CEILINGS.madeUp = { "made up", 2, "FRV-1 to 0" }
    H.eq(Over("madeUp", 1), nil, "under it")
    H.eq(Over("madeUp", 3), "made up (madeUp): 3, its ceiling is 2 (FRV-1 to 0)", "over it")
    CEILINGS.madeUp = nil
end)

---------------------------------------------------------------- a pass

H.test("counts: a second pass on unchanged data", function()
    local w = Market()
    Proved(w.requests(), "the login's pass asked for the pattern")
    for _ = 1, 2 do
        w.requests()
        w.FM.TableRefresh()
        w.Settle()
    end
    Count("itemRequests", w.requests())
end)

-- The passes that computed every row since the n-th timing record: they begin with the first step
local function WholePasses(FM, n)
    local whole = 0
    local records = FM.TimingRecords()
    for i = n + 1, #records do
        if records[i].kind == "pass" and records[i].steps[1][1] == 1 then whole = whole + 1 end
    end
    return whole
end

H.test("counts: whole passes after a filter, a purchase, a mail and a craft", function()
    for name, Do in pairs({
        filterPasses = function(w)
            w.FM.FilterSet("picks").noVendor = true
            w.FM.RequestPass("inputs")
            W.Settle(w)
        end,
        buyPasses = function(w) W.Buy(w, M.HAT, 30, 100) end,
        mailPasses = function(w)
            W.Mailbox(w, { id = tonumber(M.HAT), n = 30, sender = "Bankalt", subject = "for you" })
            W.TakeMail(w)
        end,
        craftPasses = function(w) H.eq(W.Craft(w, M.HAT, 30), 30, "(made)") end,
    }) do
        local w = W.Load(nil, { [M.LEATHER] = 60, [M.THREAD] = 30 })
        local FM, env = w.FM, w.env
        Answering(FM, env, function(answer) env.C_Timer.After(0, answer) end)
        local before = #FM.TimingRecords()
        FM.RequestPass("refresh")
        W.Settle(w)
        Proved(WholePasses(FM, before), "Refresh is a whole pass")
        env.clock = env.clock + 60
        before = #FM.TimingRecords()
        Do(w)
        H.eq(#FM.TimingRecords() > before, true, "(" .. name .. ": something was computed)")
        Count(name, WholePasses(FM, before))
    end
end)

H.test("counts: rows at a pass's start, renders while it computes and in an idle window", function()
    local w = Market()
    local FM = w.FM
    Open(w, "picks")
    local renders = Renders(w)
    -- the rows built: what the view is given for its rows (view.rowsCache), nothing else in it changes hands
    local view, built = FM.TableUI.view, 0
    local rows = view.rowsCache
    H.eq(type(rows), "table", "(the view keeps its rows in rowsCache)")
    view.rowsCache = nil
    setmetatable(view, { __index = function(_, k) if k == "rowsCache" then return rows end end,
        __newindex = function(t, k, value)
            if k ~= "rowsCache" then return rawset(t, k, value) end
            if value then built = built + 1 end
            rows = value
        end })
    FM.RefreshTable()
    Proved(built, "a refresh builds the rows")
    renders()
    built = 0
    -- a slice of the pass a frame, as in the game: this world runs all that is due at once, a slice's After(0) too
    w.env.C_Timer.After = (function(After) return function(s, fn) After(math.max(s, 0.01), fn) end end)(w.env.C_Timer.After)
    FM.RequestPass("refresh")
    H.eq(FM.TradeBusy(), true, "(the pass goes over the frames)")
    Count("startRows", built)
    renders()
    local during = 0
    while true do
        w.Run(0.05)
        if not FM.TradeBusy() then break end
        during = during + renders()
    end
    Count("passRenders", during)
    w.Settle()
    Proved(renders(), "the pass's end draws")
    w.Run(30)
    Count("idleRenders", renders())
end)

H.test("counts: a record's parses by the trade pass and the Items pass", function()
    local w = Market()
    local FM = w.FM
    local parses, Records = {}, FM.DetailRecords
    FM.DetailRecords = function(item)
        if item and (item.d or "") ~= "" then parses[item] = (parses[item] or 0) + 1 end
        return Records(item)
    end
    local items = #FM.TimingRecords()
    FM.R().last.t = w.env.clock
    FM.dataVersion = FM.dataVersion + 1 -- as a saved scan leaves it
    FM.OnDeepScanSaved("scan")
    w.Settle()
    local kinds = {}
    for i = items + 1, #FM.TimingRecords() do kinds[FM.TimingRecords()[i].kind] = true end
    H.same(kinds, { pass = true, items = true }, "(both ran)")
    local most = 0
    for _, n in pairs(parses) do most = math.max(most, n) end
    Proved(most, "the records were read")
    Count("parses", most)
end)

H.test("counts: the tables of a trial", function()
    local plan = W.Load().FM.PicksPlan
    -- the trial and the tables in it, those that an earlier trial had already left out
    local seen, tables = {}, 0
    local function New(value)
        if type(value) ~= "table" or seen[value] then return end
        seen[value], tables = true, tables + 1
    end
    for _ = 1, 2 do
        tables = 0
        local trial = plan.NewTrial()
        New(trial)
        for _, value in pairs(trial) do New(value) end
    end
    Count("trialTables", tables)
end)

---------------------------------------------------------------- the marketplace's window

H.test("counts: the window's opening and a second render with nothing new", function()
    local w = Market()
    local FM = w.FM
    w.menus()
    w.providers()
    Open(w, "picks")
    Proved(w.menus(), "the opening makes the dropdown menus")
    Proved(w.providers(), "the opening gives the list its rows")
    local renders = Renders(w)
    FM.OpenTable() -- (open already)
    renders()
    FM.TableUI.view.frame:Hide()
    FM.OpenTable()
    Count("openRenders", renders())
    -- the whole UI is hidden (Alt+Z): the frame's OnShow does not come, the window is drawn all the same
    local frame = FM.TableUI.view.frame
    frame:Hide()
    local OnShow = frame:GetScript("OnShow")
    frame:SetScript("OnShow", nil)
    FM.OpenTable()
    frame:SetScript("OnShow", OnShow)
    H.eq(renders(), 1, "drawn without an OnShow")
    FM.OpenTable()
    renders()
    w.Settle()
    w.menus()
    w.providers()
    FM.RefreshTable()
    Count("menus", w.menus())
    Count("providers", w.providers())
    -- the rows as they are, drawn again: the stubs make new row frames for a new provider, so the rows stay here
    local cells, rows = {}, FM.TableUI.view.list.box.rows
    for _, row in ipairs(rows) do
        for _, cell in ipairs(row.cells) do
            cells[#cells + 1] = Calls(cell, "SetPoint")
        end
    end
    H.eq(#rows > 0 and #cells > #rows, true, "(there are rows with cells)")
    renders()
    -- how many cells a render of the rows the window has places
    local function Placed()
        w.Fire("AUCTION_HOUSE_CLOSED") -- draws the window with the rows it has
        H.eq(renders(), 1, "(one render)")
        H.eq(FM.TableUI.view.list.box.rows, rows, "(the same rows)")
        local placed = 0
        for _, taken in ipairs(cells) do placed = placed + (taken() > 0 and 1 or 0) end
        return placed
    end
    local first = FM.TableUI.TAB_BY_ID.picks.columns[1]
    first.width = first.width + 10
    Proved(Placed(), "a wider first column moves the cells")
    Count("cellsAgain", Placed())
end)

H.test("counts: a redraw of Profit", function()
    local w = Market()
    local reads = Calls(w.FM, "WorthNow")
    Open(w, "perf")
    Proved(reads(), "the opening reads what you hold")
    w.FM.RefreshTable()
    Count("worthReads", reads())
end)

---------------------------------------------------------------- at the Auction House

local HERB, CLOTH, SACK = 9001, 2589, 4499 -- (AH.ITEMS)

-- The calls the AddOn made of the Auction House since the n-th, by name; the searches of one item only: a list's other rows
-- are checked in the background
local function Asked(w, n, item)
    local asked = setmetatable({}, { __index = function() return 0 end })
    for i = n + 1, #w.calls do
        local name, of = w.calls[i].name, w.calls[i].args[1]
        if type(of) == "table" then of = of.itemID end
        if name ~= "SendSearchQuery" or of == item then asked[name] = asked[name] + 1 end
    end
    return asked
end

H.test("counts: the Auction House opens, stands open and closes", function()
    local w = AH.New({ strict = true })
    local FM, env = w.FM, w.env
    Count("showHandlers", Handlers(FM, "AUCTION_HOUSE_SHOW"))
    Count("closeHandlers", Handlers(FM, "AUCTION_HOUSE_CLOSED"))
    local inside, Fire = {}, env.FireEvent
    env.FireEvent = function(event, ...)
        local before = #w.calls
        Fire(event, ...)
        inside[event] = (inside[event] or 0) + #w.calls - before
    end
    local ticks, NewTicker = 0, env.C_Timer.NewTicker
    env.C_Timer.NewTicker = function(every, fn, times)
        if debug.getinfo(fn, "S").source:find("scan/SearchQueue.lua", 1, true) then
            local Tick = fn
            fn = function(...)
                ticks = ticks + 1
                return Tick(...)
            end
        end
        return NewTicker(every, fn, times)
    end
    w.OtherPosts(CLOTH, 90, 50, "Seller1")
    for i = 1, 3 do w.MyAuction(CLOTH, 500 + i, 5, 8) end
    w.Open("auctions")
    w.Run(20)
    Proved(#w.calls, "the visit asked for something")
    Count("showRequests", inside.AUCTION_HOUSE_SHOW)
    Proved(ticks, "the queue ran")
    local builds = Calls(FM, "AuctionsRows")
    FM.RefreshTable()
    Proved(builds(), "a refresh builds Cancelling's rows")
    ticks = 0
    w.Run(30)
    Count("cancelRows", builds())
    Count("queueTicks", ticks)
    w.Close()
    Count("closeRequests", inside.AUCTION_HOUSE_CLOSED)
end)

-- The row of an item on Buying
local function BuyingRow(w, key)
    for _, row in ipairs(w.FM.AHPageView("buy").list.box.rows) do
        if row.row and row.row.key == key then return row end
    end
end

H.test("counts: a click on a row, Buy and Post", function()
    local w = AH.New({ strict = true, settings = { undercutOnOpen = false } })
    local FM = w.FM
    w.OtherPosts(HERB, 100, 50, "Seller1")
    w.OtherPosts(CLOTH, 90, 50, "Seller1")
    w.Give(HERB, 20)
    w.Open("buy")
    FM.BuyShowSelection("counts", { { key = tostring(CLOTH), need = 5, upTo = 200 }, { key = tostring(HERB), need = 5, upTo = 200 } })
    w.Run(100) -- (the list's own checks are over, and older than a minute)
    local before = #w.calls
    H.eq(w.Click(BuyingRow(w, tostring(HERB)), "the herb's row"), "clicked", "(its row)")
    w.Run(10)
    Proved(Asked(w, before, HERB).SendSearchQuery, "the click searched")
    Count("clickSearches", Asked(w, before, HERB).SendSearchQuery)
    before = #w.calls
    w.Click(BuyingRow(w, tostring(HERB)), "the herb's row again")
    w.Run(10)
    Count("clickAgain", Asked(w, before, HERB).SendSearchQuery)
    -- Buy
    H.eq(Sc.Buy(w).enabled, true, "(priced: " .. tostring(Sc.Buy(w).line) .. ")")
    before = #w.calls
    Sc.PressBuy(w)
    w.Run(10)
    local asked = Asked(w, before, HERB)
    H.eq(Sc.Bought(w, HERB) > 0, true, "(bought)")
    Count("buyStarts", asked.StartCommoditiesPurchase)
    Count("buyConfirms", asked.ConfirmCommoditiesPurchase)
    Count("buySearches", asked.SendSearchQuery)
    -- Post
    w.Page("sell")
    w.Run(3)
    FM.SellSelect(tostring(HERB))
    H.eq(w.Until(function() return Sc.Sell(w).enabled and Sc.Sell(w).text == "Post" end, 15), true, "(Post is on)")
    before = #w.calls
    w.Click(Sc.Sell(w).post, "Post")
    w.Run(10)
    asked = Asked(w, before, HERB)
    H.eq(#w.server.posted > 0, true, "(posted)")
    Count("posts", asked.PostCommodity + asked.PostItem)
end)

H.test("counts: a wheel step of the sniper", function()
    local w = Sn.World({ "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/AHTraffic.lua", "scan/SearchQueue.lua",
        "scan/sniper/" }, { frame = 0.1, items = AH.Goods({ [HERB] = "Herb" }) })
    w.FM.SnipeSet(tostring(HERB), 200, 20)
    H.eq(w.Offer(HERB, 100, 5), true, "(an offer)")
    H.eq(w.Step() > 0, true, "(the step buys)")
    H.eq(#w.Confirmed(), 0, "the start comes first")
    H.eq(w.Quoted(), true, "(confirmed)")
    w.Answered(true)
    Count("stepStarts", #w.Started())
    Count("stepConfirms", #w.Confirmed())
end)

---------------------------------------------------------------- away from the Auction House

H.test("counts: the scripts of every frame, and a fight, with the Auction House never opened", function()
    local running, Fire = {}, UI.Fire
    UI.Fire = function(frame, script, ...)
        if script == "OnUpdate" and frame.scripts.OnUpdate then running[frame] = true end
        return Fire(frame, script, ...)
    end
    local ok, err = pcall(function()
        local w = AH.New({ strict = true })
        w.Run(30)
        running = {}
        local probe = w.env.CreateFrame("Frame")
        probe:SetScript("OnUpdate", function() end)
        w.Run(1)
        H.eq(running[probe], true, "(a running script is seen)")
        local n = -1
        for _ in pairs(running) do n = n + 1 end
        Count("clocks", n)
        -- nor more of them once it was open and closed again
        w.Open("buy")
        w.Run(3)
        w.Close()
        w.Run(3)
        running = {}
        w.Run(1)
        local after = -1
        for _ in pairs(running) do after = after + 1 end
        H.eq(after, n, "as many after a visit")
        -- a fight: the client says that the bags' cooldowns changed with every global cooldown
        local reads = Calls(w.FM, "UseCooldownRead")
        w.combat = true
        for _ = 1, 20 do
            w.Fire("BAG_UPDATE_COOLDOWN")
            w.Run(1.5)
        end
        local inFight = reads()
        w.combat = false
        w.Fire("PLAYER_REGEN_ENABLED")
        w.Fire("BAG_UPDATE_COOLDOWN")
        w.Run(3)
        Proved(reads(), "after the fight they are read")
        Count("cooldownReads", inFight)
    end)
    UI.Fire = Fire
    if not ok then error(err, 0) end
end)

H.test("counts: an item's tooltip that the client fills again", function()
    local w = Market()
    local FM, env = w.FM, w.env
    local Hook, Cleared
    env.Enum = env.Enum or {}
    env.Enum.TooltipDataType = { Item = 0 }
    env.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) Hook = fn end }
    local lines = 0
    local function Line() lines = lines + 1 end
    local tip = { AddLine = Line, AddDoubleLine = Line,
        HookScript = function(_, script, fn) if script == "OnTooltipCleared" then Cleared = fn end end }
    env.GameTooltip = tip
    FM.tooltipsHooked = nil -- (hooked at the login, with the stubs' tooltip)
    FM.HookTooltips()
    local prices = Calls(FM, "FreshUnitPrice")
    local function Fill()
        Cleared(tip)
        lines = 0
        Hook(tip, { id = tonumber(M.LEATHER) })
        return lines
    end
    H.eq(Fill() > 0, true, "(it has our lines)")
    Proved(prices(), "the first hover looks the price up")
    H.eq(Fill() > 0, true, "(and again)")
    Count("tooltipPrices", prices())
    -- the click hints of an Items row (Shift held): each hint asks what the row is on the other tabs
    Open(w, "database")
    local uses = Calls(FM, "FlipTabRows") -- (once per search through the tabs' rows, KeptRows)
    local row = { key = M.LEATHER, sell = 100, qty = 3 }
    lines = 0
    FM.TableRowHints(row)
    H.eq(lines > 3, true, "(the hints)")
    local once = uses()
    Proved(once, "the hints look the item up")
    Count("hintUses", once)
end)

H.test("counts: messages on the shared channel", function()
    local w = Market()
    local FM, env = w.FM, w.env
    Open(w, "picks")
    FM.db.shareAnswer = { answer = "yes", terms = FM.SHARE_TERMS }
    env.UnitGUID = function() return "Player-6842-00CB83C3" end
    env.UnitFactionGroup = function() return "Alliance" end
    local passes, changes = Calls(FM, "RequestPass"), Calls(FM, "DataMoved")
    FM.TableRefresh()
    Proved(passes(), "Refresh asks for a pass")
    FM.LogPurchase(M.HAT, 1, 100)
    Proved(changes(), "a purchase changes the data")
    w.Run(FM.SETTLE_SECONDS + 1) -- (the pass the purchase may ask for)
    w.Settle()
    passes()
    changes()
    local taken = { Renders(w), passes, changes }
    local version, heard = FM.dataVersion, Calls(FM.ShareProtocol, "Read")
    local P = FM.ShareProtocol
    local text = P.Write("h", P.HouseTag("Player-6842-00CB83C3", "Alliance"), P.Hello("1.235.0"))
    for i = 1, 50 do
        env.FireEvent("CHAT_MSG_ADDON", "ForeverFreeMkt", text, "CHANNEL", "Other" .. i .. "-Realm", "", 0, 5, FM.ShareChannel.NAME, 0)
        w.Run(0.5)
    end
    H.eq(heard(), 50, "(every message was read)")
    local work = FM.dataVersion - version
    for _, calls in ipairs(taken) do work = work + calls() end
    Count("channelWork", work)
end)

H.test("counts: an import of the feed", function()
    local RECORDS = 30
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua",
        "scan/Diff.lua", "scan/Snapshot.lua", "scan/Feed.lua" })
    FM.InitializeSavedData()
    FM.R()
    FM.ItemStacks = function() return false end
    FM.FeedAuctionatorKeys = function() end
    FM.OnDeepScanSaved = function() end -- (trade/calc/Pass.lua's)
    local t = FM.EPOCH + 400000 * 60
    env.clock = t + 600
    local records = {}
    for i = 1, RECORDS do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1], f[2], f[3], f[9] = "r" .. F.Base36(400000), F.Base36(100 + i), F.Base36(5), F.Base36(60)
        records[i] = i .. "|" .. table.concat(f, ",")
    end
    env.C_AddOns.DoesAddOnExist = function() return true end
    env.C_AddOns.LoadAddOn = function()
        env.ForeverMarketFeedData = { v = 1, faction = "Alliance", bucket = "", variants = "",
            snapshots = { { t = t, n = RECORDS, items = RECORDS, recs = table.concat(records, ";") } }, last = { t = t, fp = {} } }
        return true
    end
    local saved, appended = Calls(FM, "OnDeepScanSaved"), Calls(FM, "AppendDetail")
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    local items = 0
    for _ in pairs(FM.R().items) do items = items + 1 end
    H.eq(items, RECORDS, "(imported)")
    local passes, appends = saved(), appended()
    Proved(passes, "the import tells that its data are saved")
    Proved(appends, "the import appends its records")
    Count("importPasses", passes)
    Count("importAppends", appends / RECORDS)
end)

H.test("counts: every ceiling was held against a value", function()
    local missing = {}
    for name in pairs(CEILINGS) do
        if not counted[name] then missing[#missing + 1] = name end
    end
    table.sort(missing)
    H.same(missing, {}, "without a scene that counts them")
end)

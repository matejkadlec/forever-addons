local _, FM = ...

-- The guided tour, "the tutorial" in every text the player sees (FRV-1283; FRV-159 to FRV-161; the design: docs/foreverfreemarket-introduction.md, section 4): its chapters and
-- steps in one table, the rules that decide what shows now, where a bubble sits next to its widget, the anchor
-- registry and the saved state. Tables and functions only: no frame and no client call, so tests/ loads it with
-- core/Core.lua and core/Guide.lua alone (tests/foreverfreemarket/tour_test.lua). The bubble and the driver that runs the
-- tour are ui/Tour.lua.
--
-- The texts name keys, clicks and tabs only through placeholders read from the help source (core/Guide.lua), so a
-- renamed tab or a moved key changes the tour with it. A step points at a widget by an anchor id that the UI file
-- creating the widget registers (FM.TourAnchor); the test fails while a step names an id nobody registers.

local ipairs = ipairs
local pairs = pairs
local type = type
local math_max = math.max
local math_min = math.min

FM.TOUR_VERSION = 1

---------------------------------------------------------------- chapters and steps

-- The chapters in their order: the bubble's top line names the current one and has one pip per chapter
FM.TOUR_CHAPTERS = {
    { id = "start", title = "Welcome" },
    { id = "ah", title = "Auction House" },
    { id = "table", title = "Marketplace" },
    { id = "picks", title = "Picks" },
    { id = "buy", title = "Buy" },
    { id = "sniper", title = "Sniper" },
    { id = "finish", title = "Help" },
}

-- The steps in the tour's order. Fields:
--   id        unique and stable: it is saved (tour.step, tour.seen)
--   chapter   a chapter id
--   title, text   what the bubble says, with placeholders (FM.TourText)
--   variants  optional { when = "<predicate>", title, text, button }: the first whose predicate holds replaces those
--   needs     optional, all must hold for the step to show: "ah" (the Auction House open), "table" (the marketplace
--             shown), "tab:<id>" (that tab selected; a tab hidden in Settings > Tabs passes the step, a tab of the
--             Auction House group waits for the Auction House, FRV-464), "page:<id>" (that tab of the Auction House window
--             selected, whether the marketplace is shown or not; the same for a hidden one, FRV-806), "snipe" (the sniper window shown), "idle" (the
--             marketplace is not computing: its busy overlay is not up)
--   unless    optional predicate of FM.TOUR_WHEN: while it holds the step is passed (seen "skipped")
--   anchor    optional anchor id (FM.TourAnchor); none: a bubble at the top center without an arrow
--   fallback  optional anchor id pointed at while anchor is not on screen (FM.TourAnchorOn)
--   around    optional anchor id of a window the bubble keeps off: it sits beside that window's edge, its arrow at the
--             window's edge next to the anchor (FM.TourPlace)
--   avoid     optional anchor id of another window the bubble keeps off while it is shown (FM.TourPlace, FRV-465)
--   sides, align  where the bubble may sit next to its anchor, in order of preference ("top", "bottom", "left",
--             "right"), and along that edge ("start", "center", "end"): FM.TourPlace
--   advance   "next" (a button ends the step) or a predicate of FM.TOUR_WHEN (the step ends by itself when it holds)
--   button    the primary button's label (default "Next"; "OK" on a step with ok; none on a step that ends by itself)
--   ok        true: an OK button hides the step while it keeps waiting for its advance predicate
--   missing   the needs met but no anchor on screen: "skip" (the default) or "float" (shown without an arrow)
--   extra     optional second button { label, action }: action runs and the step stays up
--   status    optional function(w) returning a line under the text and its color { r, g, b }
--   cover     optional (FRV-1169): what is greyed and takes no mouse while the step shows, all but the part it points at: a
--             list of anchor ids, and front, the anchor id of the window brought above every other one meanwhile
--             (ui/TourCover.lua). None on a step that waits for a click of the player
--   example   true: without its anchor on screen the marketplace draws an example row to point at (ui/table/Example.lua)

-- The Auction House chapter's bubbles sit above the AH window, else right of it, else below it (FRV-162), and keep off
-- an open sniper window, which opens at the AH's right edge (avoid, FRV-465). The sniper's wheel and add steps sit
-- beside its window, right of it, else left of it, which is over the Auction House when the window opened at its right
-- edge (FRV-167, FRV-465: never below it, far from the light); its budget step may also sit below it
local AH_SIDES = { "top", "right", "bottom" }
local SNIPE_SIDES = { "right", "left" }
local SNIPE_BUDGET_SIDES = { "right", "bottom", "left" }

-- What the steps cover (FRV-1169): the marketplace with the tabs that hang under it; of the Auction House window only the
-- parts of our Buying page, never Blizzard's own (its X, title, gold and tabs stay free); the sniper window
local TABLE_COVER = { front = "table.window", "table.window", "table.tabs" }
local BUY_COVER = { front = "table.buyPage", "table.buyGround", "table.buySearch", "table.buyFooter" }
local SNIPE_COVER = { front = "snipe.window", "snipe.window" }

-- The first scan's status line, 5 times a second (FRV-162): why a scan cannot start now (FM.DeepScanRefusal: running
-- with its percent, waiting, the 15 minutes with the time left) in orange, else that the automatic one is about to
-- start; nothing while automatic scans are off and one could start (the variant's text says to click FFM: scan)
local ORANGE_RGB, GREY_RGB = { 1, 0.5, 0.2 }, { 0.8, 0.8, 0.8 }
local function ScanStatus(w)
    if type(w.scanText) == "string" and w.scanText ~= "" then return w.scanText, ORANGE_RGB end
    if w.autoScan ~= false then return "A scan is about to start...", GREY_RGB end
    return nil
end

FM.TOUR_STEPS = {
    { id = "welcome", chapter = "start", advance = "next", button = "Begin tutorial",
        title = "Welcome to Forever Free Market",
        text = "Forever Free Market records the Auction House and works out from it what to craft, buy and resell, and what your items are worth. A short tutorial shows you around: about three minutes, and you can close it at any time. Everything it says is also on the help page." },

    -- Auction House (FRV-162): a new player has no data, so the first stop is the Auction House and its first scan. With
    -- a scan saved its steps are passed away from the Auction House: /ffm tutorial in the wild goes on at open-table
    { id = "go-to-ah", chapter = "ah", unless = "snapshot", advance = "ah", ok = true,
        title = "First stop: an Auction House",
        text = "Forever Free Market knows nothing about your realm yet: it learns by scanning the Auction House. On your way, open each of your profession windows once, so their recipes are read. The tutorial goes on by itself when the Auction House opens." },
    { id = "ah-buttons", chapter = "ah", needs = { "ah" }, advance = "next",
        anchor = "ah.scan", around = "ah.window", avoid = "snipe.window", sides = AH_SIDES, align = "start",
        variants = { { when = "ahTabHidden",
            text = "Forever Free Market adds these to the Auction House. FFM: table opens the marketplace. FFM: scan reads every auction at once. FFM: snipe opens the sniper, your bargain hunter." } },
        title = "Three new buttons",
        text = "Forever Free Market adds these to the Auction House. FFM: table opens the marketplace. FFM: scan reads every auction at once. FFM: snipe opens the sniper, your bargain hunter. The Auction House window also has three new tabs: {tab:buy}, {tab:sell} and {tab:auctions}." },
    -- the tour never clicks FFM: scan: it waits for the automatic scan or the player's; without the button on screen (an
    -- AddOn that replaces the AH window) it floats, so the tour still waits for the scan
    { id = "first-scan", chapter = "ah", needs = { "ah" }, advance = "snapshot", status = ScanStatus, missing = "float",
        anchor = "ah.scan", around = "ah.window", avoid = "snipe.window", sides = AH_SIDES, align = "start",
        variants = { { when = "noAutoScanNoButtons",
            text = "Automatic scans are switched off in the settings. Type /ffm scan to read the Auction House now." },
            { when = "noAutoScan",
            text = "Automatic scans are switched off in the settings. Click FFM: scan to read the Auction House now." } },
        title = "The first scan",
        text = "A scan starts by itself a few seconds after the Auction House opens, at most every 15 minutes, and takes a few seconds. Nothing to click. Keep the Auction House open until it is saved: closing it stops the scan." },
    { id = "open-table", chapter = "ah", advance = "table", missing = "float",
        anchor = "ah.table", around = "ah.window", avoid = "snipe.window", sides = AH_SIDES, align = "start",
        variants = { { when = "noAh", text = "{Press:FOREVERMARKET_TABLE} to open the marketplace." },
            { when = "noSnapshotNoButtons",
            text = "Skipped: item tooltips show an Auction House price once a scan is saved. Now open the marketplace: {press:FOREVERMARKET_TABLE} anywhere in the game." },
            { when = "noSnapshot",
            text = "Skipped: item tooltips show an Auction House price once a scan is saved. Now open the marketplace: click FFM: table, or {press:FOREVERMARKET_TABLE} anywhere in the game." },
            { when = "noButtons",
            text = "Scanned: item tooltips show an Auction House price from now on. Now open the marketplace: {press:FOREVERMARKET_TABLE} anywhere in the game." } },
        title = "Open the marketplace",
        text = "Scanned: item tooltips show an Auction House price from now on. Now open the marketplace: click FFM: table, or {press:FOREVERMARKET_TABLE} anywhere in the game." },

    -- Marketplace (FRV-163): the window shown
    { id = "table-intro", chapter = "table", needs = { "table" }, advance = "next",
        cover = TABLE_COVER,
        anchor = "table.status", sides = { "bottom", "top" }, align = "end",
        title = "The marketplace",
        text = "Everything Forever Free Market worked out from its scans. Up here: how old the prices are, yellow from 2 hours, red from 8. Refresh brings the numbers up to date with the newest scan; with Auto-refresh, above it, they follow each deep scan by themselves." },
    { id = "tabs", chapter = "table", needs = { "table" }, advance = "next",
        cover = TABLE_COVER,
        anchor = "table.tabs", sides = { "bottom", "top" }, align = "center",
        variants = { { when = "groupsHiddenShift", title = "Groups of tabs", text = "{groups}\nHold Shift over a tab for what it shows." },
            { when = "groupsHidden", title = "Groups of tabs" },
            { when = "shiftTips", text = "{groups}\nHold Shift over a tab for what it shows." } },
        title = "Three groups of tabs",
        text = "{groups}\nHover a tab for what it shows." },
    -- with "Enable row tooltips" off a hover shows nothing (FRV-546); the sticky click still opens the row's tooltip as a window
    { id = "rows", chapter = "table", needs = { "table", "idle" }, advance = "next",
        cover = TABLE_COVER, example = true,
        anchor = "table.firstRow", missing = "float", sides = { "bottom", "top" }, align = "start",
        variants = { { when = "noRowTipsShift",
            text = "{click:row.search} on a row at the Auction House to search what it needs. {click:row.menu} on it for everything else: watch its price, make it a favorite, ignore it, see its price history. {click:row.sticky} on it for how its numbers were worked out; buttons, boxes and dropdowns show their tips while you hold Shift." },
            { when = "noRowTips",
            text = "{click:row.search} on a row at the Auction House to search what it needs. {click:row.menu} on it for everything else: watch its price, make it a favorite, ignore it, see its price history. {click:row.sticky} on it for how its numbers were worked out; buttons, boxes and dropdowns show their tips on hover." },
            { when = "shiftTips",
            text = "{click:row.search} on a row at the Auction House to search what it needs. {click:row.menu} on it for everything else: watch its price, make it a favorite, ignore it, see its price history. Hover it for how its numbers were worked out; buttons, boxes and dropdowns show their tips while you hold Shift." } },
        title = "Rows are buttons",
        text = "{click:row.search} on a row at the Auction House to search what it needs. {click:row.menu} on it for everything else: watch its price, make it a favorite, ignore it, see its price history. Hover it for how its numbers were worked out; buttons, boxes and dropdowns show their tips on hover." },

    -- Picks (FRV-163): the tour selects the tab when the chapter begins
    { id = "picks-plan", chapter = "picks", needs = { "table", "tab:picks", "idle" }, advance = "next",
        cover = TABLE_COVER,
        anchor = "table.summary", missing = "float", sides = { "top", "bottom" }, align = "start",
        variants = { { when = "noPicks",
            text = "Picks is the plan: the best ways to turn your gold into more. It is empty for now, and the text in the list says why: Refresh makes it, and mostly it needs scans over about two hours, each 15 minutes to 8 hours after the one before (a longer gap does not count), to see what really sells." } },
        title = "Picks: your plan",
        text = "Picks is the plan: the best ways to turn your gold into more, crafts, vendor goods and flips together. This line sums it up: what it needs and what it should earn. Each pick has its steps on a second line: what to buy, make and list." },
    { id = "picks-budget", chapter = "picks", needs = { "table", "tab:picks" }, advance = "next",
        cover = TABLE_COVER,
        anchor = "table.budget", sides = { "bottom", "top" }, align = "start",
        variants = { { when = "noDynamicPicks",
            text = "Invest: how much of your gold the plan may use, as a share or an amount. Profit: the least a pick must earn, as a share on each item or an amount for the whole pick. Picks: how many picks the plan may have. Change a value and press Enter: with Auto-refresh the new plan comes by itself, else click Refresh." } },
        title = "The budget row",
        text = "Invest: how much of your gold the plan may use, as a share or an amount. Profit: the least a pick must earn, as a share on each item or an amount for the whole pick. The number of picks is chosen for you. Change a value and press Enter: with Auto-refresh the new plan comes by itself, else click Refresh." },
    { id = "picks-refresh", chapter = "picks", needs = { "table", "tab:picks" }, advance = "next",
        cover = TABLE_COVER,
        anchor = "table.refresh", sides = { "bottom", "left" }, align = "end",
        title = "When a new plan comes",
        text = "Refresh makes a new plan. With Auto-refresh, the checkbox above it, new Auction House data, a changed filter and a new recipe make one by themselves. What you buy, craft or collect from the mail shows in the steps with the next plan, so click Refresh after it. Settings > General has each of them, also to have your mail, purchases, crafts and bags update the steps by themselves." },

    -- Buy (FRV-495, FRV-806): a tab of the Auction House window, so away from it the first step waits there with a Skip,
    -- which passes the chapter (at the Auction House that step is passed unseen); the marketplace is not needed. The tour
    -- selects the tab, it never buys or searches. A new
    -- player gets here right after the first scan, hours before the plan has a pick: the Plan list is empty then (noPicks)
    { id = "buy-go", chapter = "buy", unless = "buyHidden", advance = "ah",
        title = "Buy, at the Auction House",
        text = "{tab:buy} is a tab of the Auction House window: your shopping list, with prices checked live. Open the Auction House: the tutorial goes on by itself. Skip goes on to the sniper." },
    { id = "buy-list", chapter = "buy", needs = { "page:buy", "idle" }, advance = "next",
        cover = BUY_COVER,
        anchor = "table.buyList", sides = { "bottom", "top" }, align = "start",
        variants = { { when = "noPicks",
            text = "What to buy now. The first list is the plan's: what its picks need, empty until Picks has one. Until then type an item's name in the search box and press Enter: the list shows what it finds. Select a row to check its price live, or check all of them with Check all; the list stays while you buy." } },
        title = "Buy: your shopping list",
        text = "What to buy now: at first what the plan's picks need, each with the units still to buy and the most to pay. Choose another list here (Flips, Favorites, Watchlist, lists of your own), or type an item's name in the search box. Select a row to check its price live, or check all of them with Check all; the list stays while you buy." },
    { id = "buy-listings", chapter = "buy", needs = { "page:buy" }, advance = "next",
        cover = BUY_COVER,
        anchor = "table.buyPanel", sides = { "right", "left", "bottom" }, align = "start",
        variants = { { when = "noPicks",
            text = "{click:buy.select} on a row once the list has one, for example from a search: its listings show here, the cheapest first. In the bar below, set how many units you want and the most to pay for one: the listings they come from are marked, and the bar shows the total. {click:buy.buy} buys them: stackable goods all at once, gear one auction per click." } },
        title = "Its listings, and the bar",
        text = "{click:buy.select} on a row: its listings show here, the cheapest first. In the bar below, set how many units you want and the most to pay for one: the listings they come from are marked, and the bar shows the total. {click:buy.buy} buys them: stackable goods all at once, gear one auction per click." },

    -- Sniper (FRV-167): the tour never opens its window (at the Auction House that arms the wheel), the player does;
    -- Skip on sniper-open passes the chapter. The bubbles in the window sit beside it, never on its banner, list or a
    -- Buy button
    { id = "sniper-open", chapter = "sniper", advance = "snipe", missing = "float",
        anchor = "ah.snipe", around = "ah.window", sides = AH_SIDES, align = "start",
        variants = { { when = "noButtons",
            text = "The sniper watches stackable goods you name (cloth, leather, herbs, ore) and lets you buy them the moment they are listed at or under your price. It spends gold, so read the next step before you scroll. Open it: {press:FOREVERMARKET_SNIPE}." } },
        title = "The sniper",
        text = "The sniper watches stackable goods you name (cloth, leather, herbs, ore) and lets you buy them the moment they are listed at or under your price. It spends gold, so read the next step before you scroll. Open it: click FFM: snipe, or {press:FOREVERMARKET_SNIPE}." },
    { id = "sniper-wheel", chapter = "sniper", needs = { "snipe" }, advance = "next",
        cover = SNIPE_COVER,
        anchor = "snipe.light", fallback = "snipe.banner", around = "snipe.window", sides = SNIPE_SIDES, align = "center",
        title = "The mouse wheel buys",
        text = "While this window is open at the Auction House, every step of your mouse wheel, anywhere on the screen, buys the newest offer at or under your price. This light says when. Hold Shift to scroll or zoom: Shift + wheel never buys. Close the window and the wheel is yours again. During these steps the sniper is paused and buys nothing." },
    { id = "sniper-add", chapter = "sniper", needs = { "snipe" }, advance = "next",
        cover = SNIPE_COVER,
        anchor = "snipe.addRow", around = "snipe.window", sides = SNIPE_SIDES, align = "center",
        variants = { { when = "noRequireUnits",
            text = "Type an item's name or drag it here from your bags. Set the most you pay for one and, if you like, how many at most, then click Add. The sniper never pays more than your price. In the marketplace, {click:row.snipe} on a row of {tab:picks}, {tab:latest} or {tab:flips} adds what it buys." } },
        title = "Add an item",
        text = "Type an item's name or drag it here from your bags. Set the most you pay for one and how many at most (an item without that number buys nothing), then click Add. The sniper never pays more than your price. In the marketplace, {click:row.snipe} on a row of {tab:picks}, {tab:latest} or {tab:flips} adds what it buys." },
    -- the budget as scan/sniper/Budget.lua has it: snipeUniversalPct (50) % of your gold when it was last refreshed, refreshed
    -- at every opening of the window while "Automatically refresh budget" (snipeAutoRefresh) is on, else at the daily reset
    { id = "sniper-budget", chapter = "sniper", needs = { "snipe" }, advance = "next",
        cover = SNIPE_COVER,
        anchor = "snipe.budget", around = "snipe.window", sides = SNIPE_BUDGET_SIDES, align = "center",
        title = "The budget",
        text = "Budget is the most the sniper may spend before it stops: half of the gold you have when this window opens, unless you set another share or an amount here. It starts again each time you open the window; uncheck \"Automatically refresh budget\" to make it one budget for the day." },

    { id = "done", chapter = "finish", advance = "next", button = "Done",
        cover = TABLE_COVER,
        anchor = "table.help", sides = { "bottom", "left" }, align = "end", missing = "float",
        extra = { label = "Open help", action = function() if FM.HelpOpen then FM.HelpOpen() end end },
        variants = { { when = "noItemClicks",
            text = "The help page lists every tab, every click and key, and every command: the ? in the marketplace's title bar, or /ffm help. The gear next to it opens the settings. /ffm tutorial shows this tutorial again. Good luck at the Auction House!" } },
        title = "That's the tutorial",
        text = "The help page (the ? in the marketplace's title bar, or /ffm help) lists every tab, click, key and command; the gear next to it opens the settings. On any item in the game, {click:item.find} opens it in the marketplace and {click:item.history} shows its price history: Settings > General > Keybinds changes both. /ffm tutorial shows this tutorial again. Good luck at the Auction House!" },
}

-- The named predicates of advance and variants, each a function of the world state w (below)
FM.TOUR_WHEN = {
    ah = function(w) return w.ah == true end,
    noAh = function(w) return w.ah ~= true end,
    snapshot = function(w) return w.snapshot == true end,
    noSnapshot = function(w) return w.snapshot ~= true end,
    noSnapshotNoButtons = function(w) return w.snapshot ~= true and w.ahButtons == false end, -- Skip on the first scan (FRV-908)
    table = function(w) return w.table == true end,
    snipe = function(w) return w.snipe == true end,
    noPicks = function(w) return (w.picks or 0) == 0 end,
    -- the Buying tab hidden in Settings > Tabs or Auctionator's used in its place (w.ahTabs has those that can show)
    buyHidden = function(w) return type(w.ahTabs) == "table" and not w.ahTabs.buy end,
    -- one of the Auction House window's three tabs hidden, or Auctionator's used in their place
    ahTabHidden = function(w)
        return type(w.ahTabs) == "table" and not (w.ahTabs.buy and w.ahTabs.sell and w.ahTabs.auctions)
    end,
    -- the settings a text depends on, each with its default when w does not say
    noItemClicks = function(w) return w.itemClicks == false end,     -- "Open item in ..." or "Show price history" on an item without a click
    noAutoScan = function(w) return w.autoScan == false end,         -- "Deep scan when the AH opens" off
    noButtons = function(w) return w.ahButtons == false end,         -- "Show the FFM: buttons on the Auction House window" off
    noAutoScanNoButtons = function(w) return w.autoScan == false and w.ahButtons == false end, -- both
    shiftTips = function(w) return w.shiftTips == true end,          -- "Tooltips only while Shift is held" on
    noRowTips = function(w) return w.rowTips == false end,           -- "Enable row tooltips" off
    noRowTipsShift = function(w) return w.rowTips == false and w.shiftTips == true end, -- both
    noDynamicPicks = function(w) return w.dynamicPicks == false end, -- "Let the plan choose the number of picks" off
    noRequireUnits = function(w) return w.requireUnits == false end, -- "Every sniped item needs max units" off
    groupsHidden = function(w) return w.groupsHidden == true end,    -- a group of tabs hidden in Settings > Tabs
    groupsHiddenShift = function(w) return w.groupsHidden == true and w.shiftTips == true end, -- and "shiftTips"
}

-- The needs a step can have besides "tab:<id>" and "page:<id>"
FM.TOUR_NEEDS = { ah = true, table = true, snipe = true, idle = true }

-- The needs and advances that are a window the player opens: what the tour waits for, and what a Skip declines
local WINDOWS = { ah = true, table = true, snipe = true }

-- The world state w, built a few times a second by ui/Tour.lua (FM.TourWorld) and by hand in the tests:
--   ah, snapshot (a scan is saved), scans (how many, the scan log's lines), scanText (FM.DeepScanRefusal's sentence at
--   the Auction House), table, tab (the tab shown), tabs (set of the tab ids the strip shows), page (the page of the
--   Auction House window shown, FM.AHPageShown), ahTabs (set of the ids of the tabs that show only at the Auction House,
--   in the strip or in its window, and are on in Settings > Tabs), busy (the marketplace
--   computes), snipe, picks (picks in the plan, nil without a plan), combat, buying (the sniper holds an offer or buys,
--   a buy window or a Blizzard popup is up), anchors (set of anchor ids on screen now), keys = { [binding] = key },
--   autoScan, ahButtons, shiftTips, rowTips, dynamicPicks, requireUnits (those settings), itemClicks (an item's two clicks are bound), groupsHidden

---------------------------------------------------------------- lookups

-- A step's index by its id (rebuilt when the step table is replaced, as the tests do)
local indexOf, indexFor = {}, nil
local function Index(id)
    if indexFor ~= FM.TOUR_STEPS then
        indexOf, indexFor = {}, FM.TOUR_STEPS
        for i, step in ipairs(FM.TOUR_STEPS) do indexOf[step.id] = i end
    end
    return id ~= nil and indexOf[id] or nil
end

-- A step by its id, nil for an unknown one
function FM.TourStep(id)
    local i = Index(id)
    return i and FM.TOUR_STEPS[i] or nil
end

-- A chapter's index and entry by its id
local function Chapter(id)
    for i, chapter in ipairs(FM.TOUR_CHAPTERS) do
        if chapter.id == id then return i, chapter end
    end
    return nil, nil
end

local function When(name, w)
    local fn = FM.TOUR_WHEN[name]
    return fn ~= nil and fn(w) and true or false
end

---------------------------------------------------------------- placeholders

-- The key a binding has ("U"), else the command that does the same ("/ffm", "/ffm snipe"); nil for no key entry. Second
-- value: whether it is a key
local function KeyText(binding, w)
    local entry = FM.GUIDE.keys[binding]
    if not entry then return nil end
    local key = type(w) == "table" and type(w.keys) == "table" and w.keys[binding] or nil
    if type(key) == "string" and key ~= "" then return key, true end
    return FM.SLASH_COMMAND .. ((entry.command or "") ~= "" and (" " .. entry.command) or ""), false
end

-- "press U" with the key bound, else "type /ffm" (FRV-162); capital: "Press U" / "Type /ffm" at a sentence's start
local function PressText(binding, w, capital)
    local text, isKey = KeyText(binding, w)
    if not text then return nil end
    local verb = isKey and "press " or "type "
    if capital then verb = verb:sub(1, 1):upper() .. verb:sub(2) end
    return verb .. text
end

-- A tab's label as the strip has it (a list of Items too), nil for an unknown tab or with the window's files absent
local function TabText(id)
    local byId = FM.TableUI and FM.TableUI.TAB_BY_ID
    local tab = byId and byId[id]
    if not (tab and FM.GUIDE.tabs[id]) then return nil end
    return tab.label
end

-- The groups of the tab strip in its order ({ id, name, color }), without a group whose tabs are all hidden in
-- Settings > Tabs (FRV-163); nil with the window's files absent. Second value: how many groups the strip has
function FM.TourShownGroups()
    local groups = FM.TableTabGroups and FM.TableTabGroups()
    if type(groups) ~= "table" then return nil, 0 end
    local shown = {}
    for _, group in ipairs(groups) do
        local on = not (FM.TableGroupTabs and FM.TableTabChecked)
        if not on then
            for _, tab in ipairs(FM.TableGroupTabs(group.id)) do
                if FM.TableTabChecked(tab.id) then
                    on = true
                    break
                end
            end
        end
        if on then shown[#shown + 1] = group end
    end
    return shown, #groups
end

-- The group lines of the help source, each after its group's name, in the strip's order
local function GroupsText()
    local groups = FM.TourShownGroups()
    if type(groups) ~= "table" or not groups[1] then return nil end
    local lines = {}
    for _, group in ipairs(groups) do
        local entry = FM.GUIDE.groups[group.id]
        if not entry then return nil end
        lines[#lines + 1] = group.name .. ": " .. entry.text:sub(1, 1):lower() .. entry.text:sub(2)
    end
    return table.concat(lines, "\n")
end

-- What a step says for a row's click that is not bound (FRV-709): the sticky tooltip's numbers show on Shift, the rest is
-- in the row's right-click menu
local function UnboundClick(id)
    return id == "row.sticky" and "Hold Shift" or FM.GuideKeys("row.menu")
end

local PLACEHOLDERS = {
    key = function(arg, w) return (KeyText(arg, w)) end,
    press = function(arg, w) return PressText(arg, w, false) end,
    Press = function(arg, w) return PressText(arg, w, true) end,
    click = function(arg) return FM.GuideClick(arg) and (FM.GuideKeys(arg) or UnboundClick(arg)) or nil end,
    tab = function(arg) return TabText(arg) end,
}

-- A title or text with its placeholders filled: {key:<BINDING>} the bound key or its command, {press:<BINDING>} "press
-- U" or "type /ffm" ({Press:...} capitalized), {click:<id>} the keys of that click entry (as bound now), {tab:<id>} the tab's label,
-- {groups} the group lines. Returns the text and the list of the placeholders it could not fill (left as they are; the
-- tests fail on one)
function FM.TourText(text, w)
    local missing = {}
    if type(text) ~= "string" then return "", missing end
    local out = text:gsub("{(%a+):?([%w_%.]*)}", function(kind, arg)
        local value
        if kind == "groups" and arg == "" then
            value = GroupsText()
        elseif PLACEHOLDERS[kind] and arg ~= "" then
            value = PLACEHOLDERS[kind](arg, w)
        end
        if value == nil then
            missing[#missing + 1] = "{" .. kind .. (arg ~= "" and (":" .. arg) or "") .. "}"
            return nil -- the placeholder stays
        end
        return value
    end)
    return out, missing
end

-- What the tour waits for, as a chat line says it: "open the marketplace (U)"
function FM.TourWaitText(waitsFor, w)
    if waitsFor == "ah" then return "open the Auction House" end
    if waitsFor == "table" then return "open the marketplace (" .. (KeyText("FOREVERMARKET_TABLE", w) or FM.SLASH_COMMAND) .. ")" end
    if waitsFor == "snipe" then
        return "open the sniper (" .. (KeyText("FOREVERMARKET_SNIPE", w) or (FM.SLASH_COMMAND .. " snipe")) .. ")"
    end
    return nil
end

-- A tab's label, else its id with a capital (the window's files absent)
local function TabName(id)
    return TabText(id) or (id:sub(1, 1):upper() .. id:sub(2))
end

-- What a view of FM.TourView that shows nothing waits for, as a chat line says it (FRV-464): its window
-- (FM.TourWaitText), "open the Auction House for the Buying tab" for a tab of its window, "click the Picks
-- tab in the marketplace" while its tab is not selected (the tour selects it once per step: a click on another tab
-- stays; a tab of the Auction House window is selected again after the AH closed and opened, FRV-478); nil when it
-- waits for nothing the player can open
function FM.TourViewWait(view, w)
    if type(view) ~= "table" then return nil end
    local wait = FM.TourWaitText(view.waitsFor, w)
    if wait and type(view.tab) == "string" then return wait .. " for the " .. TabName(view.tab) .. " tab" end
    if wait then return wait end
    if type(view.selectTab) == "string" then
        return "click the " .. TabName(view.selectTab) .. " tab in the " .. (view.page and "Auction House window" or "marketplace")
    end
    return nil
end

---------------------------------------------------------------- the view

-- The anchor a step points at now: its anchor while that is on screen, else its fallback while that is, else nil
function FM.TourAnchorOn(step, w)
    local on = type(w) == "table" and type(w.anchors) == "table" and w.anchors or {}
    if step.anchor and on[step.anchor] then return step.anchor end
    if step.fallback and on[step.fallback] then return step.fallback end
    return nil
end

-- A step's view as the bubble shows it: its variant and placeholders applied. anchored: the anchor id the view points
-- at (FM.TourAnchorOn), or true for the step's anchor; nil or false: it floats. Fields: show, step, chapter,
-- chapterTitle, chapterIndex, chapters, title, text, button, ok, skippable, extra, anchor, around, avoid, sides, align,
-- status, statusColor, cover, example (it floats and has an example row to point at instead)
function FM.TourStepView(step, w, anchored)
    w = w or {}
    local title, text, button = step.title, step.text, step.button
    for _, variant in ipairs(step.variants or {}) do
        if When(variant.when, w) then
            title = variant.title or title
            text = variant.text or text
            button = variant.button or button
            break
        end
    end
    if not button then
        if step.ok then button = "OK" elseif step.advance == "next" then button = "Next" end
    end
    local chapterIndex, chapter = Chapter(step.chapter)
    local view = {
        show = true, step = step.id, chapter = step.chapter, chapterTitle = chapter and chapter.title or "",
        chapterIndex = chapterIndex or 1, chapters = #FM.TOUR_CHAPTERS,
        title = (FM.TourText(title, w)), text = (FM.TourText(text, w)), button = button, ok = step.ok == true,
        -- a step that ends by itself can be skipped; one with OK cannot (it waits for its window, OK hides it)
        skippable = step.advance ~= "next" and not step.ok,
        extra = step.extra, sides = step.sides, align = step.align, cover = step.cover,
    }
    if type(anchored) == "string" then
        view.anchor = anchored
    elseif anchored and step.anchor then
        view.anchor = step.anchor
    end
    if view.anchor then view.around, view.avoid = step.around, step.avoid end
    if not view.anchor and step.example then view.example = true end
    if type(step.status) == "function" then view.status, view.statusColor = step.status(w) end
    return view
end

-- The tab a need names, second value: a page of the Auction House window ("page:<id>"), not a tab of the strip
local function NeededTab(need)
    local tab = need:match("^tab:(.+)$")
    if tab then return tab, false end
    return need:match("^page:(.+)$"), true
end

-- The first need of a step that w does not meet, nil when all hold. A tab need also needs the marketplace shown:
-- the tour never opens the window for it
local function Unmet(step, w)
    for _, need in ipairs(step.needs or {}) do
        local tab, page = NeededTab(need)
        if tab and page then
            if w.page ~= tab then return need end
        elseif tab then
            if w.table ~= true then return "table" end
            if w.tab ~= tab then return need end
        elseif need == "idle" then
            if w.busy == true then return need end
        elseif w[need] ~= true then
            return need
        end
    end
    return nil
end

-- The first tab of a step's needs that shows only while the Auction House is open (w.ahTabs), nil when it
-- needs none (FRV-464)
local function AhTab(step, w)
    if type(w) ~= "table" or type(w.ahTabs) ~= "table" then return nil end
    for _, need in ipairs(step.needs or {}) do
        local tab = NeededTab(need)
        if tab and w.ahTabs[tab] then return tab end
    end
    return nil
end

-- Whether a step needs a window (a tab need counts as the marketplace, a tab of the Auction House group as the
-- Auction House too)
local function NeedsWindow(step, window, w)
    for _, need in ipairs(step.needs or {}) do
        if need == window or (window == "table" and need:find("^tab:")) then return true end
    end
    return window == "ah" and AhTab(step, w) ~= nil
end

-- What to show now, or nil. Nothing in combat or while buying (and nothing advances), nothing while the tour is not
-- active. Else from tour.step on: a step whose advance predicate already holds is passed (seen), one whose unless
-- predicate holds too (seen "skipped"); a step whose needs are not met shows nothing and says what the tour waits for
-- (waitsFor "ah", "table" or "snipe"; "ah" with tab for a tab of the Auction House group while it is closed, whatever
-- else the step needs, FRV-464), is passed when it needs the Auction House and a scan is saved or needs a tab the strip
-- does not show (w.tabs: hidden in Settings > Tabs), selects its tab (selectTab) or waits for the computing to end
-- (idle); a step with OK
-- that was acknowledged waits silently (acked); a step with neither its anchor nor its fallback on screen floats
-- (missing = "float") or is passed (seen "skipped"); else its view (FM.TourStepView). Passing the last step ends the
-- tour (state "done")
function FM.TourView(tour, w)
    if type(tour) ~= "table" or tour.state ~= "active" then return nil end
    w = w or {}
    if w.combat or w.buying then return nil end
    local steps = FM.TOUR_STEPS
    local index = Index(tour.step)
    if not index then return nil end
    if type(tour.seen) ~= "table" then tour.seen = {} end
    if type(tour.ack) ~= "table" then tour.ack = {} end
    while true do
        local step = steps[index]
        if not step then
            tour.state = "done"
            return nil
        end
        tour.step = step.id
        local pass = false
        if step.advance ~= "next" and When(step.advance, w) then
            tour.seen[step.id] = true
            pass = true
        elseif step.unless and When(step.unless, w) then
            tour.seen[step.id] = "skipped"
            pass = true
        else
            local need = Unmet(step, w)
            local tab, page
            if need then tab, page = NeededTab(need) end
            local shown -- the tabs that can be selected
            if page then shown = w.ahTabs else shown = w.tabs end
            local anchor = FM.TourAnchorOn(step, w)
            local ahTab = w.ah ~= true and AhTab(step, w) or nil
            if ahTab then
                -- Buying, Selling or Cancelling: shown only at the Auction House, never passed for a saved scan
                return { step = step.id, waitsFor = "ah", tab = ahTab }
            elseif (need == "ah" and w.snapshot == true) or (tab and type(shown) == "table" and not shown[tab]) then
                -- the Auction House chapter has done its job; a tab hidden in Settings > Tabs is never selected
                tour.seen[step.id] = "skipped"
                pass = true
            elseif need and WINDOWS[need] then
                return { step = step.id, waitsFor = need }
            elseif tab then
                return { step = step.id, selectTab = tab, page = page or nil }
            elseif need == "idle" then
                return { step = step.id, idle = true }
            elseif step.ok and tour.ack[step.id] then
                return { step = step.id, acked = true, waitsFor = WINDOWS[step.advance] and step.advance or nil }
            elseif step.anchor and not anchor then
                if step.missing == "float" then return FM.TourStepView(step, w, false) end
                tour.seen[step.id] = "skipped"
                pass = true
            else
                return FM.TourStepView(step, w, anchor)
            end
        end
        if pass then index = index + 1 end
    end
end

-- Next or Skip was pressed: the step is seen ("skipped" when it ends by itself) and the next one is current; after the
-- last one the tour is done. Skip on a step that waits for a window ("ah", "table", "snipe") means "not now": every
-- following step that needs that window is passed too ("skipped"), so the tour never waits for a window just declined
function FM.TourNext(tour, w)
    if type(tour) ~= "table" then return end
    if type(tour.seen) ~= "table" then tour.seen = {} end
    local steps = FM.TOUR_STEPS
    local index = Index(tour.step) or 1
    local step = steps[index]
    if not step then
        tour.state = "done"
        return
    end
    local skipped = step.advance ~= "next"
    tour.seen[step.id] = skipped and "skipped" or true
    local window = skipped and WINDOWS[step.advance] and step.advance or nil
    index = index + 1
    while window and steps[index] and NeedsWindow(steps[index], window, w) do
        tour.seen[steps[index].id] = "skipped"
        index = index + 1
    end
    if steps[index] then
        tour.step = steps[index].id
    else
        tour.state = "done"
    end
end

-- OK was pressed on a step with ok: it hides while it keeps waiting for its advance predicate
function FM.TourOk(tour)
    if type(tour) ~= "table" or not tour.step then return end
    if type(tour.ack) ~= "table" then tour.ack = {} end
    tour.ack[tour.step] = true
end

-- The tour from its first step. begun: a button or a command asked for it, so its first step, the welcome, which only
-- asks whether to begin, is passed (FRV-1283). One that was finished stays so (FM.TourFinished)
function FM.TourStart(tour, begun)
    if type(tour) ~= "table" then return end
    if tour.state == "done" then tour.finished = true end
    local steps = FM.TOUR_STEPS
    tour.state = "active"
    tour.step = steps[1] and steps[1].id or nil
    tour.seen, tour.ack = {}, {}
    tour.how = nil
    if begun and steps[2] then
        tour.seen[steps[1].id] = true
        tour.step = steps[2].id
    end
end

-- The step an unfinished tour goes on at (FRV-1283), nil when there is none to go on with: never begun, closed at its
-- welcome, or finished. The saved step; when it does not exist any more, the first one not seen yet, else the first
-- one after the welcome
function FM.TourResumeStep(tour)
    if type(tour) ~= "table" or (tour.state ~= "active" and tour.state ~= "closed") then return nil end
    local index = Index(tour.step)
    if index then return index > 1 and tour.step or nil end
    if type(tour.seen) ~= "table" or next(tour.seen) == nil then return nil end
    local steps = FM.TOUR_STEPS
    for i = 2, #steps do
        if not tour.seen[steps[i].id] then return steps[i].id end
    end
    return steps[2] and steps[2].id or nil
end

-- An unfinished tour goes on where it was, the steps seen kept; a step hidden by its OK shows again. False when there
-- is none to go on with
function FM.TourResume(tour)
    local step = FM.TourResumeStep(tour)
    if not step then return false end
    tour.state, tour.step, tour.how = "active", step, nil
    if type(tour.ack) == "table" then tour.ack[step] = nil end
    return true
end

-- FM.TourView of an unfinished tour as it would go on now, a fight or a purchase aside: read on a copy, so nothing
-- advances. nil when there is none to go on with, or it would end
function FM.TourLook(tour, w)
    local copy = { state = "closed" }
    if type(tour) == "table" then
        copy.state, copy.step, copy.seen, copy.ack = tour.state, tour.step, {}, {}
        for id, seen in pairs(type(tour.seen) == "table" and tour.seen or {}) do copy.seen[id] = seen end
    end
    if not FM.TourResume(copy) then return nil end
    return FM.TourView(copy, setmetatable({ combat = false, buying = false }, { __index = w }))
end

-- Whether the tour was finished once, also when it runs again (the help page's First steps)
function FM.TourFinished(tour)
    return type(tour) == "table" and (tour.state == "done" or tour.finished == true)
end

-- The tour closed; how: "x" (its close button), "command" (/ffm tutorial stop), "error"
function FM.TourStop(tour, how)
    if type(tour) ~= "table" then return end
    tour.state = "closed"
    tour.how = how
end

---------------------------------------------------------------- placement

-- The bubble's edge stays this far from its widget: the arrow (GlowBoxArrowTemplate, 21 px deep, its center 5 px
-- outside the edge as HelpTip's ArrowOffsets have it) then ends about 4 px from the widget
FM.TOUR_GAP = 20
-- The arrow's center stays this far from a corner of the bubble while the widget leaves room for it
local ARROW_MARGIN = 30
local ARROW_MIN = 14 -- and never closer than this

local function Clamp(value, low, high)
    if high < low then return low end
    return math_max(low, math_min(high, value))
end

-- The bubble next to target on one side, aligned along that edge
local function SideRect(target, w, h, side, align)
    local gap = FM.TOUR_GAP
    if side == "top" or side == "bottom" then
        local left
        if align == "start" then
            left = target.left
        elseif align == "end" then
            left = target.right - w
        else
            left = (target.left + target.right) / 2 - w / 2
        end
        local top = side == "bottom" and (target.bottom - gap) or (target.top + gap + h)
        return { left = left, right = left + w, top = top, bottom = top - h }
    end
    local top
    if align == "start" then
        top = target.top
    elseif align == "end" then
        top = target.bottom + h
    else
        top = (target.top + target.bottom) / 2 + h / 2
    end
    local left = side == "right" and (target.right + gap) or (target.left - gap - w)
    return { left = left, right = left + w, top = top, bottom = top - h }
end

-- A rectangle moved into the screen along x and/or y (the left and the top win when it is larger than the screen)
local function Slide(rect, screen, alongX, alongY)
    local dx, dy = 0, 0
    if alongX then
        if rect.right > screen.right then dx = screen.right - rect.right end
        if rect.left + dx < screen.left then dx = screen.left - rect.left end
    end
    if alongY then
        if rect.bottom < screen.bottom then dy = screen.bottom - rect.bottom end
        if rect.top + dy > screen.top then dy = screen.top - rect.top end
    end
    return { left = rect.left + dx, right = rect.right + dx, top = rect.top + dy, bottom = rect.bottom + dy }
end

local function Inside(rect, screen)
    return rect.left >= screen.left and rect.right <= screen.right and rect.top <= screen.top and rect.bottom >= screen.bottom
end

-- Where on the bubble's edge the arrow sits: on a top or bottom side its x from the bubble's left, on a left or right
-- side its y down from the bubble's top. It points at the widget's middle, kept off the bubble's corners, and always
-- into the widget where the two overlap
local function ArrowAt(target, rect, side)
    local low, high, wLow, wHigh, center
    if side == "top" or side == "bottom" then
        low, high, wLow, wHigh = rect.left, rect.right, target.left, target.right
        center = (target.left + target.right) / 2
    else
        -- along y, measured downward from the top
        low, high, wLow, wHigh = -rect.top, -rect.bottom, -target.top, -target.bottom
        center = -(target.top + target.bottom) / 2
    end
    local at = Clamp(center, low + ARROW_MARGIN, high - ARROW_MARGIN)
    if at < wLow or at > wHigh then
        at = Clamp(Clamp(center, wLow, wHigh), low + ARROW_MIN, high - ARROW_MIN)
    end
    return at - low
end

-- What a side places against when the bubble keeps off a window (around, FRV-162, FRV-167): the window's edge on that
-- side with the widget's extent along it, so the bubble sits beside the window and its arrow points at the window's
-- edge next to the widget. Without a window: the widget
local function Beside(target, around, side)
    if type(around) ~= "table" then return target end
    if side == "top" or side == "bottom" then
        return { left = target.left, right = target.right,
            top = math_max(target.top, around.top), bottom = math_min(target.bottom, around.bottom) }
    end
    return { left = math_min(target.left, around.left), right = math_max(target.right, around.right),
        top = target.top, bottom = target.bottom }
end

-- Whether two rectangles overlap (touching edges do not)
local function Overlap(a, b)
    return a.left < b.right and a.right > b.left and a.bottom < b.top and a.top > b.bottom
end

-- Where the bubble sits next to its widget. target, screen, around (optional: a window the bubble keeps off, Beside)
-- and avoid (optional: another window it keeps off while that is shown, FRV-465) are rectangles { left, right, top,
-- bottom } (y up, as GetTop / GetBottom), size { w, h }. The first side of sides where the bubble fits on the screen
-- (moved along that edge where it would cross the screen's edge) and misses avoid; else, with avoid, the first side
-- right next to the widget, over around, that misses it, in the step's align, else in another (the sniper at the
-- Auction House's right edge on a small screen: under the button, over the AH's list); else the first side that fits;
-- none fits: the first side, pushed back inside the screen. Returns the side, the bubble's rectangle and the arrow's
-- place on its edge (ArrowAt)
function FM.TourPlace(target, size, screen, sides, align, around, avoid)
    if type(sides) ~= "table" or not sides[1] then sides = { "bottom", "top", "right", "left" } end
    if type(avoid) ~= "table" then avoid = nil end
    local w, h = size.w, size.h
    -- the bubble on a side of edge in an alignment, when it fits on the screen (and misses avoid, unless free)
    local function Fit(edge, side, alignment, free)
        local vertical = side == "top" or side == "bottom"
        local rect = Slide(SideRect(edge, w, h, side, alignment), screen, vertical, not vertical)
        if Inside(rect, screen) and (free or not avoid or not Overlap(rect, avoid)) then return rect end
        return nil
    end
    for _, side in ipairs(sides) do
        local edge = Beside(target, around, side)
        local rect = Fit(edge, side, align, false)
        if rect then return side, rect, ArrowAt(edge, rect, side) end
    end
    if avoid then
        local aligns = { align or "center" }
        for _, other in ipairs({ "start", "center", "end" }) do
            if other ~= aligns[1] then aligns[#aligns + 1] = other end
        end
        for _, side in ipairs(sides) do
            for _, alignment in ipairs(aligns) do
                local rect = Fit(target, side, alignment, false)
                if rect then return side, rect, ArrowAt(target, rect, side) end
            end
        end
        for _, side in ipairs(sides) do
            local edge = Beside(target, around, side)
            local rect = Fit(edge, side, align, true)
            if rect then return side, rect, ArrowAt(edge, rect, side) end
        end
    end
    local side = sides[1]
    local edge = Beside(target, around, side)
    local rect = Slide(SideRect(edge, w, h, side, align), screen, true, true)
    return side, rect, ArrowAt(edge, rect, side)
end

---------------------------------------------------------------- the anchor registry

-- A UI file registers each widget a step points at, once, where it creates it: a frame, texture or font string, or a
-- function that returns one (a list whose rows are pooled). The rule (addons/ForeverFreeMarket/AGENTS.md): a change that
-- moves, renames or removes such a widget keeps its FM.TourAnchor line and checks the step's text
local anchors = {}
function FM.TourAnchor(id, region)
    anchors[id] = region
end

-- The region of an anchor id, nil when it is not registered or its function fails
function FM.TourRegion(id)
    local region = anchors[id]
    if type(region) == "function" then
        local ok, got = pcall(region)
        if ok then return got end
        return nil
    end
    return region
end

-- Whether an anchor id is registered (/ffm tutorial check)
function FM.TourRegistered(id)
    return anchors[id] ~= nil
end

-- Every registered anchor id
function FM.TourAnchorIds()
    local ids = {}
    for id in pairs(anchors) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
end

---------------------------------------------------------------- the saved state

-- ForeverMarketDB.tour = { v, state = "new" | "active" | "done" | "closed", step, seen = {}, ack = {}, news, how,
-- finished (true: it was finished before it was started again) }, at
-- the root of the saved data (one for the account; the settings' Defaults and /ffm wipe confirm leave it). Called by
-- FM.InitializeSavedData with whether ForeverMarketDB existed before it: a new install gets "new" (the tour offers
-- itself), an account that already used the AddOn "closed" with news (one chat line about the tour, never pushed into
-- it). A broken record is mended: not a table, an unknown state ("closed"), a step that no longer exists (none; while
-- active the one it goes on at, FM.TourResumeStep, else the first one). /ffm tutorial reset leaves db.tourReset, which reads as no saved data. On saved data of a newer build
-- (FM.SavedDataNewer) a record is only made where there is none. A second run changes nothing
local STATES = { new = true, active = true, done = true, closed = true }
function FM.TourInit(db, existed)
    if type(db) ~= "table" then return nil end
    local tour = db.tour
    if tour == nil then
        local fresh = not existed or db.tourReset ~= nil
        db.tour = { v = FM.TOUR_VERSION, state = fresh and "new" or "closed", seen = {}, ack = {}, news = (not fresh) or nil }
        db.tourReset = nil
        return db.tour
    end
    db.tourReset = nil
    if FM.SavedDataNewer and FM.SavedDataNewer() and type(tour) == "table" then return tour end
    if type(tour) ~= "table" then
        tour = { state = "closed" }
        db.tour = tour
    end
    if type(tour.v) ~= "number" then tour.v = FM.TOUR_VERSION end
    if not STATES[tour.state] then tour.state = "closed" end
    if type(tour.seen) ~= "table" then tour.seen = {} end
    if type(tour.ack) ~= "table" then tour.ack = {} end
    if tour.news ~= true then tour.news = nil end
    if tour.step ~= nil and not FM.TourStep(tour.step) then tour.step = nil end
    if tour.step == nil and tour.state == "active" then
        tour.step = FM.TourResumeStep(tour) or (FM.TOUR_STEPS[1] and FM.TOUR_STEPS[1].id) or nil
    end
    return tour
end

-- The saved state, nil before the saved data is loaded or after /ffm tutorial reset
function FM.Tour()
    local db = FM.db
    if type(db) ~= "table" or type(db.tour) ~= "table" then return nil end
    return db.tour
end

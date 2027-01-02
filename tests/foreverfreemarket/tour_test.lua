-- ForeverFreeMarket's guided tour: core/Tour.lua (FRV-159: the step table, its rules, the placement, the anchor registry
-- and the saved state) and ui/Tour.lua (FRV-160: the bubble, the world state; FRV-161: the driver, the welcome, the
-- news line, combat and purchases, the done step); the chapters Auction House (FRV-162), Marketplace and Picks
-- (FRV-163), Buy (FRV-495) and Sniper (FRV-167).
-- Rules:
--   * every step and variant: a unique id, a known chapter, known predicates and needs, a title of at most 40
--     characters and a text of at most 400 after its placeholders, every placeholder resolved, none of the words
--     "Claude", "Anthropic" or a stand-alone "AI"
--   * every anchor a step names (its anchor, fallback, window, the window it keeps off, what it covers) is registered by exactly one
--     FM.TourAnchor("<id>" line of the Lua files the .toc lists
--   * the rules of FM.TourView, FM.TourNext, FM.TourOk, FM.TourStart and FM.TourStop on a step list of this test's own;
--     FRV-464: a step on a tab of the Auction House group waits for the Auction House and says so, Skip on the AH
--     passes it, a tab hidden in Settings > Tabs passes it, a tab not selected says what to click (FM.TourViewWait)
--   * FM.TourInit: a new install "new", an account with saved data "closed" with news, a broken record mended, a second
--     run changes nothing
--   * the chapters on the real steps: nothing saved sends the player to the AH, the first scan with its status line and
--     its variant, away from the AH with a scan saved the tour goes on at the marketplace, the marketplace's steps and
--     variants, Picks selected and passed while its tab is hidden, Buy shown at the AH only (away from it a step that
--     waits with Skip, which passes the chapter; also passed with its tab hidden or the marketplace declined; FRV-495),
--     the sniper's steps beside its window (the wheel and the add row right or left of it, never below it, FRV-465), the
--     wheel's fallback, Skip on the sniper passes the chapter; {press:} and {Press:}; the groups without a hidden group
--   * FM.TourPlace: each side and alignment, the next side where one does not fit, the push back at a screen edge, the
--     arrow into the widget, beside a window; FRV-465: off an open sniper window at the Auction House (below the AH on
--     a large screen, under the button over the AH's list on a small one), the sniper's wheel left of its window on a
--     16:9 screen at UI scale 1
--   * ui/Tour.lua under the stubs: the bubble shows and hides; a new install's welcome after the loading screen, Start
--     the tour, Done; the close button's line; the news line once; nothing in combat or while buying; a resumed tour's
--     line; the done step floating, then at the ?, with "Open help"; /ffm tutorial at a step whose tab shows only at the
--     Auction House says what to do instead of starting again (FRV-464)
--   * FRV-1283: an unfinished tour goes on where it was closed (also after a /reload, also when its step is gone); the
--     buttons Begin tutorial, Start over and Continue tutorial in each state; Continue opens the marketplace, never the
--     Auction House or the sniper; no text a player sees says "tour"
-- What the bubble looks like and where it sits on the live screen is the in-game test's job.

local H = require("harness")

local ADDON = "addons/ForeverFreeMarket"

-- The marketplace's files too, so a {tab:<id>} and {groups} resolve as in the game
local TABLE_FILES = { "core/Core.lua", "core/Tour.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua",
    "scan/Snapshot.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua",
    "trade/picks/", "trade/Upgrades.lua", "ui/Layers.lua", "ui/UpgradeChecks.lua", "ui/Upgrades.lua", "ui/Chart.lua", H.MARKET_TABLE,
    "ui/Filters.lua", "core/SlashCommands.lua" }

local function Core()
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "core/Tour.lua" })
    return FM, env
end

-- With the bubble and the driver: saved = ForeverMarketDB before the load (nil: a new install); setup(FM) runs before
-- the saved data is read
local function WithUI(saved, setup)
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "core/Tour.lua", "core/SlashCommands.lua", "ui/TourCover.lua",
        "ui/Tour.lua" })
    if setup then setup(FM) end
    env.ForeverMarketDB = saved
    FM.InitializeSavedData()
    FM.RegisterSlashCommands()
    return FM, env
end

local function Copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = Copy(v) end
    return out
end

local function Has(list, text)
    for _, line in ipairs(list) do
        if line:find(text, 1, true) then return true end
    end
    return false
end

---------------------------------------------------------------- the step table

H.test("tour: every step and variant has a known chapter, predicates and needs, short texts and resolved placeholders", function()
    local FM = H.LoadAddon(ADDON, TABLE_FILES)
    FM.InitializeSavedData()
    local chapters = {}
    for _, chapter in ipairs(FM.TOUR_CHAPTERS) do chapters[chapter.id] = true end
    H.eq(#FM.TOUR_CHAPTERS, 7, "seven chapters")
    H.eq(#FM.TOUR_STEPS >= 2, true, "the welcome and the done step at least")
    H.eq(FM.TOUR_STEPS[1].id, "welcome", "the welcome first")
    H.eq(FM.TOUR_STEPS[#FM.TOUR_STEPS].id, "done", "the done step last")
    local w = { keys = {} }
    local function Text(what, text, max)
        local out, missing = FM.TourText(text, w)
        H.same(missing, {}, what .. ": every placeholder resolves")
        H.eq(#out <= max, true, what .. ": at most " .. max .. " characters")
        for _, word in ipairs({ "Claude", "Anthropic" }) do
            H.eq(out:find(word, 1, true), nil, what .. ": no " .. word)
        end
        H.eq(out:find("%f[%w]AI%f[%W]"), nil, what .. ": no stand-alone AI")
    end
    local ids = {}
    for _, step in ipairs(FM.TOUR_STEPS) do
        local id = step.id
        H.eq(type(id) == "string" and not ids[id], true, tostring(id) .. ": an id, once")
        ids[id] = true
        H.eq(chapters[step.chapter], true, id .. ": a known chapter")
        H.eq(step.advance == "next" or FM.TOUR_WHEN[step.advance] ~= nil, true, id .. ": a known advance")
        for _, need in ipairs(step.needs or {}) do
            local tab = need:match("^tab:(.+)$") or need:match("^page:(.+)$")
            H.eq(FM.TOUR_NEEDS[need] or (tab ~= nil and FM.GUIDE.tabs[tab] ~= nil) or false, true, id .. ": need " .. need)
        end
        H.eq(step.missing == nil or step.missing == "skip" or step.missing == "float", true, id .. ": missing")
        H.eq(step.unless == nil or FM.TOUR_WHEN[step.unless] ~= nil, true, id .. ": a known unless")
        H.eq((step.fallback == nil and step.around == nil and step.avoid == nil) or step.anchor ~= nil, true,
            id .. ": fallback, around and avoid with an anchor")
        -- FRV-1169: a step that waits for a click of the player leaves every window usable
        H.eq(step.cover == nil or (step.advance == "next" and step.cover.front ~= nil and #step.cover > 0), true,
            id .. ": a cover only on a step with Next, with the window to hold in front")
        H.eq(step.example == nil or step.missing == "float", true, id .. ": an example row where the step may float")
        H.eq(step.status == nil or type(step.status) == "function", true, id .. ": status")
        Text(id .. " title", step.title, 40)
        Text(id .. " text", step.text, 400)
        for i, variant in ipairs(step.variants or {}) do
            H.eq(FM.TOUR_WHEN[variant.when] ~= nil, true, id .. " variant " .. i .. ": a known predicate")
            if variant.title then Text(id .. " variant " .. i .. " title", variant.title, 40) end
            if variant.text then Text(id .. " variant " .. i .. " text", variant.text, 400) end
        end
    end
end)

H.test("tour: every anchor a step names is registered once in the files of the .toc", function()
    local FM = Core()
    local source = {}
    for line in io.lines(ADDON .. "/ForeverFreeMarket.toc") do
        local file = line:match("^([%w_\\]+%.lua)%s*$")
        if file then
            local handle = assert(io.open(ADDON .. "/" .. file:gsub("\\", "/"), "r"))
            source[#source + 1] = handle:read("*a")
            handle:close()
        end
    end
    source = table.concat(source, "\n")
    H.eq(source:find("ui\\Tour.lua", 1, true), nil, "(the source, not the .toc)")
    local named = 0
    for _, step in ipairs(FM.TOUR_STEPS) do
        local ids = { anchor = step.anchor, fallback = step.fallback, around = step.around, avoid = step.avoid }
        for i, id in ipairs(step.cover or {}) do ids["cover " .. i] = id end
        ids["cover's window"] = step.cover and step.cover.front
        for field, id in pairs(ids) do
            named = named + 1
            local needle = 'FM.TourAnchor("' .. id .. '"'
            local count, at = 0, 1
            while true do
                local found = source:find(needle, at, true)
                if not found then break end
                count, at = count + 1, found + 1
            end
            H.eq(count, 1, step.id .. ": its " .. field .. " " .. id .. " registered once")
        end
    end
    H.eq(named >= 20, true, "(the chapters' anchors are all looked at)")
end)

H.test("tour: placeholders read the help source: a bound key or its command, a click, a tab, the groups", function()
    local FM = H.LoadAddon(ADDON, TABLE_FILES)
    FM.InitializeSavedData()
    local w = { keys = { FOREVERMARKET_TABLE = "U" } }
    H.eq((FM.TourText("Press {key:FOREVERMARKET_TABLE}.", w)), "Press U.", "a bound key")
    H.eq((FM.TourText("Press {key:FOREVERMARKET_SNIPE}.", w)), "Press /ffm snipe.", "unbound: its command")
    H.eq((FM.TourText("Press {key:FOREVERMARKET_TABLE}.", {})), "Press /ffm.", "the bare command")
    H.eq((FM.TourText("{click:row.sticky} a row", w)), "Ctrl+Alt+LMB a row", "a click's keys")
    H.eq((FM.TourText("{tab:picks}", w)), FM.TableUI.TAB_BY_ID.picks.label, "a tab's label")
    local groups = FM.TourText("{groups}", w)
    local lines = 0
    for _ in groups:gmatch("[^\n]+") do lines = lines + 1 end
    H.eq(lines, 3, "three group lines: the strip's")
    H.eq(groups:find("^Market: what to do with your gold now") ~= nil, true, "each after its group's name")
    local out, missing = FM.TourText("{key:NO_SUCH} {click:no.such} {tab:nosuch} {what:ever}", w)
    H.same(missing, { "{key:NO_SUCH}", "{click:no.such}", "{tab:nosuch}", "{what:ever}" }, "unknown ones are reported")
    H.eq(out, "{key:NO_SUCH} {click:no.such} {tab:nosuch} {what:ever}", "and left as they are")
    H.eq(FM.TourWaitText("table", w), "open the marketplace (U)", "what the tour waits for, the key as bound")
    H.eq(FM.TourWaitText("snipe", w), "open the sniper (/ffm snipe)", "the sniper without a key")
    H.eq(FM.TourWaitText("ah", w), "open the Auction House", "the Auction House")
    -- a view that shows nothing, as /ffm tour says it (FRV-464): its window, the AH for one of its tabs, a tab to click
    H.eq(FM.TourViewWait({ step = "x", waitsFor = "table" }, w), "open the marketplace (U)", "a window")
    H.eq(FM.TourViewWait({ step = "x", waitsFor = "ah", tab = "auctions" }, w),
        "open the Auction House for the " .. FM.TableUI.TAB_BY_ID.auctions.label .. " tab", "an AH tab: the AH")
    H.eq(FM.TourViewWait({ step = "x", selectTab = "picks" }, w),
        "click the " .. FM.TableUI.TAB_BY_ID.picks.label .. " tab in the marketplace", "a tab not selected")
    H.same({ FM.TourViewWait({ step = "x", idle = true }, w), FM.TourViewWait(nil, w) }, { nil, nil }, "nothing to open")
    -- {press:}: "press U" with the key bound, else "type" and the command; {Press:} at a sentence's start (FRV-162)
    H.eq((FM.TourText("Or {press:FOREVERMARKET_TABLE}. {Press:FOREVERMARKET_SNIPE}.", w)), "Or press U. Type /ffm snipe.",
        "press with a key, type with a command")
    H.eq((FM.TourText("{Press:FOREVERMARKET_TABLE}", {})), "Type /ffm", "the bare command")
    H.same(select(2, FM.TourText("{press:NO_SUCH}", w)), { "{press:NO_SUCH}" }, "an unknown binding is reported")
    -- a group whose tabs are all hidden in Settings > Tabs is left out (FRV-163)
    local hidden = {}
    for _, tab in ipairs(FM.TableGroupTabs("character")) do hidden[tab.id] = false end
    FM.GetSettings().tableTabs = hidden
    local shown, all = FM.TourShownGroups()
    H.same({ #shown, all }, { 2, 3 }, "two groups of three")
    groups = FM.TourText("{groups}", w)
    H.same({ groups:find("Character:", 1, true), groups:find("Overview:", 1, true) ~= nil }, { nil, true },
        "the hidden group's line left out")
end)

---------------------------------------------------------------- the rules

-- The test's own steps: a welcome, the Auction House (passed with a snapshot), one that waits for its scan with OK,
-- opening the marketplace, a tab at an anchor, a step that floats with a variant, the sniper, the end
local function Steps(FM)
    FM.TOUR_STEPS = {
        { id = "a", chapter = "start", advance = "next", title = "A", text = "Press {key:FOREVERMARKET_TABLE}." },
        { id = "b", chapter = "ah", needs = { "ah" }, advance = "next", title = "B", text = "At the AH." },
        { id = "b2", chapter = "ah", needs = { "ah" }, ok = true, advance = "snapshot", title = "B2", text = "Wait." },
        { id = "c", chapter = "table", advance = "table", title = "C", text = "Open it." },
        { id = "d", chapter = "table", needs = { "tab:picks" }, anchor = "x.one", advance = "next", title = "D", text = "D." },
        { id = "e", chapter = "picks", needs = { "table", "idle" }, anchor = "x.two", missing = "float", advance = "next",
            variants = { { when = "noPicks", title = "E0", text = "No picks." } }, title = "E", text = "Picks." },
        { id = "f", chapter = "sniper", needs = { "snipe" }, anchor = "x.three", advance = "next", title = "F", text = "F." },
        { id = "g", chapter = "finish", advance = "next", button = "Done", title = "G", text = "G." },
    }
end

H.test("tour: nothing shows while the tour is not active, in combat or while buying, and nothing advances then", function()
    local FM = Core()
    Steps(FM)
    for _, state in ipairs({ "new", "closed", "done" }) do
        H.eq(FM.TourView({ state = state, step = "a", seen = {}, ack = {} }, {}), nil, state)
    end
    local tour = {}
    FM.TourStart(tour)
    H.same({ tour.state, tour.step }, { "active", "a" }, "started at the first step")
    H.eq(FM.TourView(tour, { combat = true }), nil, "in combat")
    H.eq(FM.TourView(tour, { buying = true, table = true }), nil, "while buying")
    tour.step = "c"
    H.eq(FM.TourView(tour, { combat = true, table = true }), nil, "c's advance holds in combat")
    H.eq(tour.step, "c", "but nothing advanced")
end)

H.test("tour: start, Next to the end; the key as bound; the chapter's index; a reload goes on at the same step", function()
    local FM = Core()
    Steps(FM)
    local tour = { seen = { old = true }, ack = { old = true }, how = "x" }
    FM.TourStart(tour)
    H.same({ tour.seen, tour.ack, tour.how }, { {}, {}, nil }, "seen and ack emptied")
    local view = FM.TourView(tour, { keys = { FOREVERMARKET_TABLE = "U" } })
    H.same({ view.step, view.text, view.button, view.skippable, view.chapterIndex, view.chapters, view.chapterTitle },
        { "a", "Press U.", "Next", false, 1, 7, "Welcome" }, "the first step")
    H.eq(view.anchor, nil, "no anchor")
    H.eq(FM.TourView(tour, {}).text, "Press /ffm.", "no key bound: the command")
    FM.TourNext(tour, {})
    H.same({ tour.step, tour.seen.a }, { "b", true }, "Next: seen, the next one")
    -- a /reload: the same table again goes on where it was
    local saved = Copy(tour)
    local w = { ah = true }
    H.eq(FM.TourView(saved, w).step, "b", "after a reload")
    tour.step = "g"
    view = FM.TourView(tour, {})
    H.same({ view.button, view.chapterIndex }, { "Done", 7 }, "the last step's own button")
    FM.TourNext(tour, {})
    H.eq(tour.state, "done", "Next on the last step ends the tour")
    H.eq(FM.TourView(tour, {}), nil, "nothing after it")
end)

H.test("tour: needs not met wait for their window; the AH need is passed with a snapshot; OK hides a waiting step", function()
    local FM = Core()
    Steps(FM)
    local tour = {}
    FM.TourStart(tour)
    tour.step = "b"
    local view = FM.TourView(tour, {})
    H.same({ view.step, view.waitsFor, view.show }, { "b", "ah", nil }, "the AH closed: nothing shows, it waits")
    view = FM.TourView(tour, { ah = true })
    H.same({ view.step, view.show }, { "b", true }, "the AH open: b shows")
    FM.TourNext(tour, { ah = true })
    view = FM.TourView(tour, { ah = true })
    H.same({ view.step, view.button, view.ok, view.skippable }, { "b2", "OK", true, false }, "b2 with OK, no Skip")
    FM.TourOk(tour)
    view = FM.TourView(tour, { ah = true })
    H.same({ view.step, view.acked, view.show }, { "b2", true, nil }, "OK: it hides and keeps waiting")
    view = FM.TourView(tour, { ah = true, snapshot = true })
    H.same({ view.step, tour.seen.b2 }, { "c", true }, "its advance holds: passed, c shows")
    H.same({ view.skippable, view.button }, { true, nil }, "c ends by itself: Skip and no button")
    -- a new tour on an account with a snapshot: the AH chapter has done its job
    FM.TourStart(tour)
    tour.step = "b"
    view = FM.TourView(tour, { snapshot = true })
    H.same({ view.step, tour.seen.b, tour.seen.b2 }, { "c", "skipped", true }, "the AH need passed with a snapshot")
end)

H.test("tour: a step passed when its advance holds; a tab selected; idle waits; anchors skipped or floated; variants", function()
    local FM = Core()
    Steps(FM)
    local tour = {}
    FM.TourStart(tour)
    tour.step = "c"
    local view = FM.TourView(tour, { table = true, tab = "latest" })
    H.same({ view.step, view.selectTab, tour.seen.c }, { "d", "picks", true }, "c passed, d selects its tab")
    view = FM.TourView(tour, { table = true, tab = "picks", anchors = { ["x.one"] = true } })
    H.same({ view.step, view.anchor, view.show }, { "d", "x.one", true }, "d at its anchor")
    view = FM.TourView(tour, { table = true, tab = "picks", anchors = {}, busy = true })
    H.same({ view.step, view.idle, tour.seen.d }, { "e", true, "skipped" }, "d's anchor gone: skipped; e waits for idle")
    view = FM.TourView(tour, { table = true, anchors = {} })
    H.same({ view.step, view.anchor, view.title, view.text }, { "e", nil, "E0", "No picks." }, "e floats, no picks")
    view = FM.TourView(tour, { table = true, anchors = { ["x.two"] = true }, picks = 3 })
    H.same({ view.anchor, view.title, view.text }, { "x.two", "E", "Picks." }, "at its anchor, with picks")
    -- a tab need without the marketplace waits for the marketplace: the tour never opens it
    tour.step = "d"
    view = FM.TourView(tour, { tab = "picks" })
    H.same({ view.step, view.waitsFor, view.selectTab }, { "d", "table", nil }, "no window: it waits")
end)

H.test("tour: Skip on a step that waits for a window passes the steps that need it; Stop keeps how", function()
    local FM = Core()
    Steps(FM)
    local tour = {}
    FM.TourStart(tour)
    tour.step = "c"
    FM.TourNext(tour, {})
    H.same({ tour.step, tour.seen.c, tour.seen.d, tour.seen.e }, { "f", "skipped", "skipped", "skipped" },
        "Skip on opening the marketplace: its steps are passed too")
    H.eq(FM.TourView(tour, {}).waitsFor, "snipe", "f waits for the sniper")
    FM.TourStop(tour, "command")
    H.same({ tour.state, tour.how }, { "closed", "command" }, "stopped")
    H.eq(FM.TourView(tour, { snipe = true }), nil, "nothing shows")
end)

-- Steps on tabs (FRV-464): one that waits for the AH with OK, one on Sell (a tab of the Auction House group), one on
-- Picks, the end
local function TabSteps(FM)
    FM.TOUR_STEPS = {
        { id = "a", chapter = "start", advance = "next", title = "A", text = "A." },
        { id = "go", chapter = "ah", advance = "ah", ok = true, title = "Go", text = "Go." },
        { id = "s", chapter = "table", needs = { "table", "tab:sell" }, advance = "next", title = "S", text = "S." },
        { id = "p", chapter = "picks", needs = { "table", "tab:picks" }, advance = "next", title = "P", text = "P." },
        { id = "z", chapter = "finish", advance = "next", title = "Z", text = "Z." },
    }
end

H.test("tour: a step on an Auction House tab waits for the AH and says so; a hidden tab passes it (FRV-464)", function()
    local FM = Core()
    TabSteps(FM)
    local tour = {}
    FM.TourStart(tour)
    tour.step = "s"
    local ahTabs = { sell = true, auctions = true }
    -- the AH closed: the strip has no Sell, but it is checked in Settings > Tabs: the step waits for the AH first,
    -- before the marketplace it also needs, and a saved scan does not pass it (as it passes the AH chapter)
    local view = FM.TourView(tour, { snapshot = true, tabs = { picks = true }, ahTabs = ahTabs })
    H.same({ view.step, view.waitsFor, view.tab, view.show, tour.seen.s }, { "s", "ah", "sell", nil, nil },
        "it waits for the AH, nothing shows")
    H.eq(FM.TourViewWait(view, {}), "open the Auction House for the Sell tab", "and says why")
    -- at the AH: the marketplace, then the tab selected
    view = FM.TourView(tour, { ah = true, tabs = { picks = true, sell = true }, ahTabs = ahTabs })
    H.same({ view.step, view.waitsFor, view.tab }, { "s", "table", nil }, "then the marketplace")
    view = FM.TourView(tour, { ah = true, table = true, tab = "picks", tabs = { picks = true, sell = true }, ahTabs = ahTabs })
    H.same({ view.step, view.selectTab }, { "s", "sell" }, "then Sell is selected")
    view = FM.TourView(tour, { ah = true, table = true, tab = "sell", tabs = { picks = true, sell = true }, ahTabs = ahTabs })
    H.same({ view.step, view.show }, { "s", true }, "on Sell: it shows")
    -- Sell hidden in Settings > Tabs: neither in the strip nor among the checked AH tabs: passed, at or away from the AH
    view = FM.TourView(tour, { table = true, tab = "picks", tabs = { picks = true }, ahTabs = { auctions = true } })
    H.same({ tour.seen.s, view.step, view.show }, { "skipped", "p", true }, "a hidden tab passes the step")
    -- Picks not selected after the tour selected it once (another tab clicked): /ffm tour says what to click
    tour.step = "p"
    view = FM.TourView(tour, { table = true, tab = "latest", tabs = { picks = true, latest = true } })
    H.same({ view.step, view.selectTab }, { "p", "picks" }, "it waits for Picks")
    H.eq(FM.TourViewWait(view, {}), "click the Picks tab in the marketplace", "and says what to click")
    -- Skip on the step that waits for the AH ("not now"): the step on Sell needs the AH too and is passed with it
    FM.TourStart(tour)
    tour.step = "go"
    FM.TourNext(tour, { ahTabs = ahTabs })
    H.same({ tour.step, tour.seen.go, tour.seen.s }, { "p", "skipped", "skipped" }, "Skip on the AH passes Sell")
    -- Sell not checked in Settings > Tabs: Skip on the AH leaves it (FM.TourView passes it as a hidden tab)
    FM.TourStart(tour)
    tour.step = "go"
    FM.TourNext(tour, { ahTabs = {} })
    H.eq(tour.step, "s", "with Sell not checked it is not the AH's step")
end)


---------------------------------------------------------------- the chapters (the real steps)

-- The world with these anchors on screen
local function On(w, ...)
    w.anchors = {}
    for _, id in ipairs({ ... }) do w.anchors[id] = true end
    return w
end

H.test("tour: the Auction House chapter: nothing saved sends you there, its buttons, the first scan, the marketplace", function()
    local FM = Core()
    local tour = {}
    FM.TourStart(tour)
    FM.TourNext(tour, {})
    local keys = { FOREVERMARKET_TABLE = "U" }
    local view = FM.TourView(tour, { keys = keys })
    H.same({ view.step, view.chapter, view.button, view.ok, view.skippable, view.anchor },
        { "go-to-ah", "ah", "OK", true, false, nil }, "nothing saved: first stop the Auction House, with OK")
    FM.TourOk(tour)
    view = FM.TourView(tour, { keys = keys })
    H.same({ view.acked, view.waitsFor, view.show }, { true, "ah", nil }, "OK hides it, it waits for the AH")
    -- at the AH: its three buttons, the bubble above the window, else right of it, else below it
    local w = On({ ah = true, keys = keys }, "ah.scan", "ah.table", "ah.snipe", "ah.window")
    view = FM.TourView(tour, w)
    H.same({ tour.seen["go-to-ah"], view.step, view.anchor, view.around, view.sides, view.align, view.button },
        { true, "ah-buttons", "ah.scan", "ah.window", { "top", "right", "bottom" }, "start", "Next" }, "the buttons")
    H.eq(view.avoid, "snipe.window", "off an open sniper window (FRV-465)")
    FM.TourNext(tour, w)
    -- the first scan: no button, its status 5 times a second
    view = FM.TourView(tour, w)
    H.same({ view.step, view.button, view.skippable, view.anchor, view.status, view.statusColor },
        { "first-scan", nil, true, "ah.scan", "A scan is about to start...", { 0.8, 0.8, 0.8 } }, "waiting for the scan")
    H.eq(view.text:find("starts by itself", 1, true) ~= nil, true, "the automatic scan's text")
    w.scanText = "A deep scan is already running: reading the list, 40%."
    view = FM.TourView(tour, w)
    H.same({ view.status, view.statusColor }, { w.scanText, { 1, 0.5, 0.2 } }, "why no scan starts, in orange")
    w.scanText, w.autoScan = nil, false
    view = FM.TourView(tour, w)
    H.same({ view.text:find("switched off", 1, true) ~= nil, view.status }, { true, nil }, "automatic scans off")
    -- the AH closed before the scan was saved: it waits for the AH; without the button it floats
    view = FM.TourView(tour, { keys = keys })
    H.same({ view.step, view.waitsFor }, { "first-scan", "ah" }, "it waits for the AH again")
    view = FM.TourView(tour, { ah = true, anchors = {} })
    H.same({ view.step, view.show, view.anchor }, { "first-scan", true, nil }, "no button on screen: it floats")
    -- saved: open the marketplace, FFM: table or the key
    w = On({ ah = true, snapshot = true, keys = keys }, "ah.table", "ah.window")
    view = FM.TourView(tour, w)
    H.same({ tour.seen["first-scan"], view.step, view.anchor, view.around, view.avoid, view.button, view.skippable },
        { true, "open-table", "ah.table", "ah.window", "snipe.window", nil, true }, "the scan saved: open the marketplace")
    H.eq(view.text:find("click FFM: table, or press U anywhere in the game.", 1, true) ~= nil, true, "the key as bound")
    view = FM.TourView(tour, { snapshot = true, anchors = {} })
    H.same({ view.anchor, view.around, view.avoid, view.text }, { nil, nil, nil, "Type /ffm to open the marketplace." },
        "away from the AH: it floats and says what to type without a key")
    -- Skip on the first scan (FRV-908): nothing was scanned
    view = FM.TourView(tour, On({ ah = true, keys = keys }, "ah.table", "ah.window"))
    H.same({ view.step, view.text }, { "open-table", "Skipped: item tooltips show an Auction House price once a scan is saved. "
        .. "Now open the marketplace: click FFM: table, or press U anywhere in the game." }, "no scan saved")
    view = FM.TourView(tour, { ah = true, ahButtons = false, keys = keys, anchors = {} })
    H.eq(view.text, "Skipped: item tooltips show an Auction House price once a scan is saved. "
        .. "Now open the marketplace: press U anywhere in the game.", "without the AH buttons")
    view = FM.TourView(tour, On({ snapshot = true, table = true }, "table.status"))
    H.same({ tour.seen["open-table"], view.step, view.chapter }, { true, "table-intro", "table" }, "opened: on")
end)

H.test("tour: with a scan saved the Auction House chapter is passed away from the AH and shows its buttons at it", function()
    local FM = Core()
    local tour = {}
    FM.TourStart(tour)
    FM.TourNext(tour, {})
    local view = FM.TourView(tour, { snapshot = true })
    H.same({ tour.seen["go-to-ah"], tour.seen["ah-buttons"], tour.seen["first-scan"], view.step, view.anchor },
        { "skipped", "skipped", true, "open-table", nil }, "/ffm tour in the wild goes on at the marketplace")
    FM.TourStart(tour)
    FM.TourNext(tour, {})
    view = FM.TourView(tour, On({ ah = true, snapshot = true }, "ah.scan", "ah.window"))
    H.same({ tour.seen["go-to-ah"], view.step }, { true, "ah-buttons" }, "at the AH: its buttons")
    FM.TourNext(tour, {})
    view = FM.TourView(tour, On({ ah = true, snapshot = true }, "ah.table", "ah.window"))
    H.same({ tour.seen["first-scan"], view.step }, { true, "open-table" }, "the first scan passed: one is saved")
end)

H.test("tour: the marketplace chapter: the status, the groups, the rows with their variants; idle waits", function()
    local FM = Core()
    local tour = {}
    FM.TourStart(tour)
    tour.step = "table-intro"
    local view = FM.TourView(tour, { snapshot = true })
    H.same({ view.step, view.waitsFor }, { "table-intro", "table" }, "it waits for the marketplace")
    local w = On({ table = true }, "table.status", "table.tabs")
    view = FM.TourView(tour, w)
    H.same({ view.step, view.anchor, view.sides, view.align, view.button }, { "table-intro", "table.status",
        { "bottom", "top" }, "end", "Next" }, "the status line, the bubble under it at its right end")
    FM.TourNext(tour, w)
    view = FM.TourView(tour, w)
    H.same({ view.step, view.anchor, view.title, view.align }, { "tabs", "table.tabs", "Three groups of tabs", "center" },
        "the tabs")
    w.groupsHidden = true
    H.eq(FM.TourView(tour, w).title, "Groups of tabs", "a group hidden in Settings > Tabs: no count")
    -- a tab's tooltip waits for Shift with the setting on (FRV-937), with and without a hidden group
    local function Says(text) return FM.TourView(tour, w).text:find(text, 1, true) ~= nil end
    H.same({ Says("Hover a tab"), Says("Hold Shift over a tab") }, { true, false }, "tips on plain hover")
    w.shiftTips = true
    H.same({ FM.TourView(tour, w).title, Says("Hold Shift over a tab") }, { "Groups of tabs", true }, "tips with Shift, a group hidden")
    w.groupsHidden = nil
    H.same({ FM.TourView(tour, w).title, Says("Hold Shift over a tab") }, { "Three groups of tabs", true }, "tips with Shift")
    FM.TourNext(tour, w)
    w = On({ table = true, busy = true }, "table.firstRow")
    view = FM.TourView(tour, w)
    H.same({ view.step, view.idle }, { "rows", true }, "the rows wait for the computing to end")
    w.busy = false
    view = FM.TourView(tour, w)
    H.same({ view.anchor, view.sides, view.align }, { "table.firstRow", { "bottom", "top" }, "start" }, "the first row")
    H.eq(view.text:find("LMB on a row at the Auction House", 1, true) == 1, true, "the click from the help source")
    H.eq(view.text:find("show their tips on hover.", 1, true) ~= nil, true, "the tips on plain hover (the setting off)")
    w.shiftTips = true
    local text = FM.TourView(tour, w).text
    H.same({ text:find("while you hold Shift.", 1, true) ~= nil, text:find("Hover it for how", 1, true) ~= nil },
        { true, true }, "the tips with Shift")
    w.shiftTips = false
    H.eq(FM.TourView(tour, w).text, view.text, "switched off: the first text")
    -- "Enable row tooltips" off (FRV-546): a hover shows nothing, the sticky click opens the tooltip as a window
    w.rowTips = false
    text = FM.TourView(tour, w).text
    H.same({ text:find("Hover it", 1, true), text:find("Ctrl+Alt+LMB on it for how", 1, true) ~= nil,
        text:find("show their tips on hover.", 1, true) ~= nil }, { nil, true, true }, "no row tooltips, tips on plain hover")
    w.shiftTips = true
    text = FM.TourView(tour, w).text
    H.same({ text:find("Hover it", 1, true), text:find("Ctrl+Alt+LMB on it for how", 1, true) ~= nil,
        text:find("while you hold Shift.", 1, true) ~= nil }, { nil, true, true }, "no row tooltips, tips with Shift")
    view = FM.TourView(tour, { table = true, anchors = {} })
    H.same({ view.step, view.anchor, view.show }, { "rows", nil, true }, "an empty list: it floats")
end)

H.test("tour: the Picks chapter selects its tab, waits for idle, floats without a plan; a hidden tab passes it", function()
    local FM = Core()
    local tour = {}
    FM.TourStart(tour)
    tour.step = "picks-plan"
    local view = FM.TourView(tour, { table = true, tab = "latest" })
    H.same({ view.step, view.selectTab }, { "picks-plan", "picks" }, "the tour selects Picks")
    view = FM.TourView(tour, { table = true, tab = "picks", busy = true })
    H.same({ view.step, view.idle }, { "picks-plan", true }, "and waits while it computes")
    view = FM.TourView(tour, { table = true, tab = "picks", anchors = {} })
    H.same({ view.anchor, view.text:find("It is empty for now", 1, true) ~= nil }, { nil, true },
        "no plan yet: it floats and says why")
    local w = On({ table = true, tab = "picks", picks = 4 }, "table.summary", "table.budget", "table.refresh")
    view = FM.TourView(tour, w)
    H.same({ view.anchor, view.sides, view.text:find("This line sums it up", 1, true) ~= nil },
        { "table.summary", { "top", "bottom" }, true }, "a plan: at its summary")
    FM.TourNext(tour, w)
    view = FM.TourView(tour, w)
    H.same({ view.step, view.anchor, view.text:find("chosen for you", 1, true) ~= nil }, { "picks-budget", "table.budget",
        true }, "the budget row, the count dynamic")
    w.dynamicPicks = false
    H.eq(FM.TourView(tour, w).text:find("Picks: how many picks the plan may have.", 1, true) ~= nil, true,
        "the count set by hand")
    FM.TourNext(tour, w)
    view = FM.TourView(tour, w)
    H.same({ view.step, view.anchor, view.sides, view.align }, { "picks-refresh", "table.refresh", { "bottom", "left" },
        "end" }, "Refresh")
    FM.TourNext(tour, w)
    H.eq(tour.step, "buy-go", "then Buy")
    -- Picks hidden in Settings > Tabs: never selected (FM.OpenTable would refuse it), the chapter is passed
    FM.TourStart(tour)
    tour.step = "picks-plan"
    view = FM.TourView(tour, { table = true, tab = "latest", tabs = { latest = true, flips = true } })
    H.same({ tour.seen["picks-plan"], tour.seen["picks-budget"], tour.seen["picks-refresh"], view.step, view.selectTab },
        { "skipped", "skipped", "skipped", "buy-go", nil }, "a hidden Picks tab passes the chapter")
end)

H.test("tour: the Buy chapter shows at the AH, waits with Skip away from it, and is passed while its tab is hidden (FRV-495)", function()
    local FM = H.LoadAddon(ADDON, TABLE_FILES) -- (its label)
    FM.InitializeSavedData()
    local tour = {}
    local function At(step)
        FM.TourStart(tour)
        tour.step = step
    end
    local function Seen() return { tour.seen["buy-go"], tour.seen["buy-list"], tour.seen["buy-listings"] } end
    local strip, checked = { picks = true, latest = true }, { buy = true, sell = true, auctions = true }
    -- away from the AH (the strip has no Buy): a bubble without an arrow says where the tab is, with Skip and no button
    At("buy-go")
    local away = { table = true, tab = "picks", tabs = strip, ahTabs = checked, snapshot = true, anchors = {} }
    local view = FM.TourView(tour, away)
    H.same({ view.step, view.show, view.anchor, view.button, view.skippable }, { "buy-go", true, nil, nil, true },
        "away from the AH: it says where Buy is")
    H.eq(view.text:find("Buying is a tab of the Auction House window", 1, true), 1, "which window it is in")
    -- Skip passes the chapter: the tour does not wait for the AH it was just told about
    FM.TourNext(tour, away)
    H.same({ tour.step, Seen() }, { "sniper-open", { "skipped", "skipped", "skipped" } }, "Skip passes the chapter")
    -- the marketplace closed meanwhile: the same, the page does not need it
    At("buy-go")
    view = FM.TourView(tour, { tabs = strip, ahTabs = checked, anchors = {} })
    H.same({ view.step, view.waitsFor, view.show }, { "buy-go", nil, true }, "the marketplace closed: the bubble all the same")
    -- at the AH: the first step is passed unseen, the tour selects Buy
    local ah = On({ ah = true, table = true, picks = 4, tab = "picks", tabs = { picks = true }, ahTabs = checked },
        "table.buyList", "table.buyPanel")
    view = FM.TourView(tour, ah)
    H.same({ view.step, view.selectTab, tour.seen["buy-go"] }, { "buy-list", "buy", true }, "at the AH: Buying is selected")
    H.eq(FM.TourViewWait(view, {}), "click the Buying tab in the Auction House window", "and /ffm tour says where it is")
    ah.page = "buy"
    ah.busy = true
    H.eq(FM.TourView(tour, ah).idle, true, "it waits while the marketplace computes")
    ah.busy = false
    view = FM.TourView(tour, ah)
    H.same({ view.step, view.anchor, view.chapterTitle, view.button }, { "buy-list", "table.buyList", "Buy", "Next" },
        "the lists")
    H.eq(view.text:find("what the plan's picks need", 1, true) ~= nil, true, "the plan has picks")
    -- a first visit: the scan is saved, the plan has no pick for hours, so the Plan list is empty
    ah.picks = 0
    H.eq(FM.TourView(tour, ah).text:find("empty until Picks has one", 1, true) ~= nil, true, "no pick: how to fill the list")
    FM.TourNext(tour, ah)
    H.eq(FM.TourView(tour, ah).text:find("LMB on a row once the list has one", 1, true), 1, "no pick: a row from a search")
    ah.picks = 4
    view = FM.TourView(tour, ah)
    H.same({ view.step, view.anchor, view.sides }, { "buy-listings", "table.buyPanel", { "right", "left", "bottom" } },
        "the listings")
    H.same({ view.text:find("LMB on a row: its listings", 1, true), view.text:find("Buy buys them", 1, true) ~= nil },
        { 1, true }, "the clicks from the help source")
    -- the AH closed in the middle: nothing shows, /ffm tour says what it waits for (FRV-464)
    view = FM.TourView(tour, away)
    H.same({ view.step, view.waitsFor, view.tab, view.show }, { "buy-listings", "ah", "buy", nil }, "the AH closed: it waits")
    H.eq(FM.TourViewWait(view, {}), "open the Auction House for the Buying tab", "and says for what")
    FM.TourNext(tour, ah)
    H.eq(tour.step, "sniper-open", "then the sniper")
    -- Buy hidden in Settings > Tabs: passed at the AH and away from it
    local hidden = { sell = true, auctions = true }
    At("buy-go")
    view = FM.TourView(tour, { table = true, tab = "picks", tabs = strip, ahTabs = hidden, anchors = {} })
    H.same({ view.step, Seen() }, { "sniper-open", { "skipped", "skipped", "skipped" } }, "hidden, away from the AH")
    At("buy-go")
    view = FM.TourView(tour, { ah = true, table = true, tab = "picks", tabs = strip, ahTabs = hidden, anchors = {} })
    H.same({ view.step, tour.seen["buy-list"], tour.seen["buy-listings"], view.selectTab },
        { "sniper-open", "skipped", "skipped", nil }, "hidden, at the AH")
    -- Skip on opening the marketplace passes the steps that need it: not this chapter, whose page is in the AH's window
    At("open-table")
    FM.TourNext(tour, { ahTabs = checked, anchors = {} })
    H.same({ tour.step, Seen() }, { "buy-go", {} }, "the marketplace declined, away from the AH")
    At("open-table")
    FM.TourNext(tour, { ah = true, ahTabs = checked, anchors = {} })
    view = FM.TourView(tour, { ah = true, ahTabs = checked, anchors = {} })
    H.same({ view.step, view.selectTab }, { "buy-list", "buy" }, "and at the AH")
end)

H.test("tour: the sniper chapter beside its window, the wheel's light or banner; Skip passes it; nothing while buying", function()
    local FM = Core()
    local tour = {}
    FM.TourStart(tour)
    tour.step = "sniper-open"
    local keys = { FOREVERMARKET_SNIPE = "Y" }
    local view = FM.TourView(tour, { keys = keys, anchors = {} })
    H.same({ view.step, view.anchor, view.button, view.skippable }, { "sniper-open", nil, nil, true },
        "away from the AH: it floats, Skip")
    H.eq(view.text:find("click FFM: snipe, or press Y.", 1, true) ~= nil, true, "the sniper's key")
    view = FM.TourView(tour, On({ ah = true, keys = {} }, "ah.snipe", "ah.window"))
    H.same({ view.anchor, view.around }, { "ah.snipe", "ah.window" }, "at FFM: snipe")
    H.eq(view.text:find("click FFM: snipe, or type /ffm snipe.", 1, true) ~= nil, true, "no key: the command")
    -- the wheel and the add row right of the window, else left of it, never below it (FRV-465)
    local sides = { "right", "left" }
    local w = On({ ah = true, snipe = true }, "snipe.light", "snipe.banner", "snipe.window", "snipe.addRow", "snipe.budget")
    view = FM.TourView(tour, w)
    H.same({ tour.seen["sniper-open"], view.step, view.anchor, view.around, view.sides, view.align },
        { true, "sniper-wheel", "snipe.light", "snipe.window", sides, "center" }, "opened: the wheel at its light")
    w.anchors["snipe.light"] = nil
    H.eq(FM.TourView(tour, w).anchor, "snipe.banner", "no light: the banner")
    w.buying = true
    H.eq(FM.TourView(tour, w), nil, "nothing while buying")
    w.buying = nil
    w.anchors["snipe.light"] = true
    FM.TourNext(tour, w)
    view = FM.TourView(tour, w)
    H.same({ view.step, view.anchor, view.around, view.sides }, { "sniper-add", "snipe.addRow", "snipe.window", sides },
        "the add row")
    H.eq(view.text:find("Shift+LMB on a row of ", 1, true) ~= nil, true, "the click from the help source")
    H.eq(view.text:find("an item without that number buys nothing", 1, true) ~= nil, true, "the number is needed (FRV-506)")
    w.requireUnits = false
    H.eq(FM.TourView(tour, w).text:find("if you like, how many at most", 1, true) ~= nil, true,
        "\"Every sniped item needs max units\" off: the number is the player's choice")
    -- the window closed in the middle: nothing shows, the tour waits for it and goes on at the same step
    view = FM.TourView(tour, { ah = true, anchors = {} })
    H.same({ view.step, view.waitsFor, view.show }, { "sniper-add", "snipe", nil }, "closed: it waits for the sniper")
    H.eq(FM.TourView(tour, w).step, "sniper-add", "opened again: the same step")
    FM.TourNext(tour, w)
    view = FM.TourView(tour, w)
    H.same({ view.step, view.anchor, view.title, view.sides }, { "sniper-budget", "snipe.budget", "The budget",
        { "right", "bottom", "left" } }, "the budget, which may also sit below the window")
    FM.TourNext(tour, w)
    H.eq(FM.TourView(tour, w).step, "done", "then the end")
    -- the wheel's step without the light and the banner is passed
    tour.step = "sniper-wheel"
    view = FM.TourView(tour, On({ snipe = true }, "snipe.window", "snipe.addRow"))
    H.same({ tour.seen["sniper-wheel"], view.step }, { "skipped", "sniper-add" }, "neither: passed")
    -- Skip on opening the sniper: its steps are passed, the end comes next
    FM.TourStart(tour)
    tour.step = "sniper-open"
    FM.TourNext(tour, {})
    H.same({ tour.step, tour.seen["sniper-open"], tour.seen["sniper-wheel"], tour.seen["sniper-add"],
        tour.seen["sniper-budget"] }, { "done", "skipped", "skipped", "skipped", "skipped" }, "Skip: the chapter passed")
end)

H.test("tour: a step points at its anchor, else its fallback; its window only with an anchor", function()
    local FM = Core()
    local step = { id = "x", chapter = "start", advance = "next", title = "X", text = "X.", anchor = "a", fallback = "b",
        around = "c" }
    H.same({ FM.TourAnchorOn(step, { anchors = { a = true, b = true } }), FM.TourAnchorOn(step, { anchors = { b = true } }),
        FM.TourAnchorOn(step, { anchors = {} }), FM.TourAnchorOn(step, {}) }, { "a", "b", nil, nil }, "anchor, fallback, none")
    local view = FM.TourStepView(step, {}, "b")
    H.same({ view.anchor, view.around }, { "b", "c" }, "at the fallback, beside the window")
    view = FM.TourStepView(step, {}, false)
    H.same({ view.anchor, view.around }, { nil, nil }, "floating: no window")
    H.eq(FM.TourStepView(step, {}, true).anchor, "a", "true: the step's anchor")
end)

---------------------------------------------------------------- the saved state

H.test("tour: a new install gets new, an account with saved data closed with news; a second run changes nothing", function()
    local FM, env = Core()
    env.ForeverMarketDB = nil
    FM.InitializeSavedData()
    H.same(env.ForeverMarketDB.tour, { v = 1, state = "new", seen = {}, ack = {} }, "a new install")
    local before = Copy(env.ForeverMarketDB.tour)
    FM.InitializeSavedData()
    H.same(env.ForeverMarketDB.tour, before, "a second load changes nothing")

    FM, env = Core()
    env.ForeverMarketDB = { settings = {} }
    FM.InitializeSavedData()
    H.same(env.ForeverMarketDB.tour, { v = 1, state = "closed", seen = {}, ack = {}, news = true }, "saved data before")
    before = Copy(env.ForeverMarketDB.tour)
    FM.InitializeSavedData()
    H.same(env.ForeverMarketDB.tour, before, "a second load changes nothing")
end)

H.test("tour: a broken record is mended; the reset mark reads as a new install; newer saved data is left alone", function()
    local FM = Core()
    local db = { tour = "broken" }
    H.same(FM.TourInit(db, true), { v = 1, state = "closed", seen = {}, ack = {} }, "not a table")
    db = { tour = { state = "weird", seen = 3, news = "yes" } }
    H.same(FM.TourInit(db, true), { v = 1, state = "closed", seen = {}, ack = {} }, "an unknown state, broken fields")
    db = { tour = { v = 1, state = "active", step = "gone", seen = {}, ack = {} } }
    H.eq(FM.TourInit(db, true).step, "welcome", "a step that no longer exists: the first one")
    db = { tour = { v = 1, state = "closed", step = "gone", seen = {}, ack = {} } }
    H.eq(FM.TourInit(db, true).step, nil, "not active: no step")
    db = { tourReset = true }
    H.same(FM.TourInit(db, true), { v = 1, state = "new", seen = {}, ack = {} }, "after /ffm tour reset")
    H.eq(db.tourReset, nil, "the mark is read once")
    FM.dataNewer = true
    db = { tour = { v = 2, state = "future", seen = {}, ack = {} } }
    H.same(FM.TourInit(db, true), { v = 2, state = "future", seen = {}, ack = {} }, "newer saved data: as it is")
end)

---------------------------------------------------------------- placement

local SCREEN = { left = 0, right = 1000, top = 800, bottom = 0 }
local SIZE = { w = 300, h = 120 }
local TARGET = { left = 400, right = 500, top = 500, bottom = 470 }

H.test("tour: placement on each side and alignment, the arrow at the widget", function()
    local FM = Core()
    local side, rect, at = FM.TourPlace(TARGET, SIZE, SCREEN, { "bottom" }, "center")
    H.same({ side, rect, at }, { "bottom", { left = 300, right = 600, top = 450, bottom = 330 }, 150 }, "below, centered")
    side, rect, at = FM.TourPlace(TARGET, SIZE, SCREEN, { "top" }, "center")
    H.same({ side, rect, at }, { "top", { left = 300, right = 600, top = 640, bottom = 520 }, 150 }, "above")
    side, rect, at = FM.TourPlace(TARGET, SIZE, SCREEN, { "right" }, "center")
    H.same({ side, rect, at }, { "right", { left = 520, right = 820, top = 545, bottom = 425 }, 60 }, "right of it")
    side, rect, at = FM.TourPlace(TARGET, SIZE, SCREEN, { "left" }, "center")
    H.same({ side, rect, at }, { "left", { left = 80, right = 380, top = 545, bottom = 425 }, 60 }, "left of it")
    side, rect, at = FM.TourPlace(TARGET, SIZE, SCREEN, { "bottom" }, "start")
    H.same({ rect.left, at }, { 400, 50 }, "start: the left ends together")
    side, rect, at = FM.TourPlace(TARGET, SIZE, SCREEN, { "bottom" }, "end")
    H.same({ rect.right, at }, { 500, 250 }, "end: the right ends together")
    side, rect, at = FM.TourPlace(TARGET, SIZE, SCREEN, { "right" }, "start")
    H.same({ rect.top, at }, { 500, 30 }, "start on a side: the tops together, the arrow off the corner and on the widget")
    side = FM.TourPlace(TARGET, SIZE, SCREEN, nil, nil)
    H.eq(side, "bottom", "no sides: below first")
end)

H.test("tour: placement takes the next side where one does not fit and slides along a screen edge", function()
    local FM = Core()
    -- near the bottom: below does not fit, above does
    local side, rect = FM.TourPlace({ left = 400, right = 500, top = 100, bottom = 70 }, SIZE, SCREEN, { "bottom", "top" })
    H.same({ side, rect.bottom }, { "top", 120 }, "the next side")
    -- near the right edge: still below, slid left, the arrow into the widget
    local at
    side, rect, at = FM.TourPlace({ left = 950, right = 990, top = 500, bottom = 470 }, SIZE, SCREEN, { "bottom" })
    H.same({ side, rect.left, rect.right, at }, { "bottom", 700, 1000, 270 }, "slid to the screen's edge")
    H.eq(rect.left + at >= 950 and rect.left + at <= 990, true, "the arrow points into the widget")
    -- a small widget at the left edge: the arrow leaves the corner's margin to stay on it
    side, rect, at = FM.TourPlace({ left = 0, right = 24, top = 500, bottom = 470 }, SIZE, SCREEN, { "bottom" })
    H.same({ rect.left, at }, { 0, 14 }, "the arrow on the widget, off the corner")
    -- on a side near the top: slid down
    side, rect, at = FM.TourPlace({ left = 400, right = 500, top = 790, bottom = 760 }, SIZE, SCREEN, { "right" })
    H.same({ side, rect.top, at }, { "right", 800, 30 }, "slid down, the arrow at the widget")
    -- nothing fits: the first side, pushed back inside the screen
    local small = { left = 0, right = 300, top = 200, bottom = 0 }
    side, rect, at = FM.TourPlace({ left = 100, right = 200, top = 150, bottom = 50 }, SIZE, small, { "bottom", "top" })
    H.same({ side, rect, at }, { "bottom", { left = 0, right = 300, top = 120, bottom = 0 }, 150 }, "pushed back")
end)


H.test("tour: placement beside a window: the bubble keeps off it, the arrow at its edge next to the widget", function()
    local FM = Core()
    -- a button low in the window's top area: above the window, not just above the button
    local window = { left = 100, right = 700, top = 600, bottom = 200 }
    local button = { left = 500, right = 580, top = 560, bottom = 540 }
    local side, rect, at = FM.TourPlace(button, SIZE, SCREEN, { "top", "right", "bottom" }, "start", window)
    H.same({ side, rect, at }, { "top", { left = 500, right = 800, top = 740, bottom = 620 }, 40 }, "above the window")
    side, rect = FM.TourPlace(button, SIZE, SCREEN, { "top" }, "start")
    H.eq(rect.bottom < window.top, true, "(without the window it would cover it)")
    -- no room above: right of the window, level with the widget, the arrow on the widget's height
    window = { left = 100, right = 500, top = 750, bottom = 200 }
    button = { left = 400, right = 480, top = 740, bottom = 720 }
    side, rect, at = FM.TourPlace(button, SIZE, SCREEN, { "top", "right", "bottom" }, "start", window)
    H.same({ side, rect, at }, { "right", { left = 520, right = 820, top = 740, bottom = 620 }, 14 }, "right of the window")
    H.eq(rect.top - at <= button.top and rect.top - at >= button.bottom, true, "the arrow level with the widget")
    -- no room above or right: below the window
    window = { left = 100, right = 900, top = 750, bottom = 300 }
    side, rect = FM.TourPlace(button, SIZE, SCREEN, { "top", "right", "bottom" }, "start", window)
    H.same({ side, rect.top }, { "bottom", 280 }, "below the window")
    -- the sniper at the screen's right edge, reaching low: left of it, over the Auction House
    window = { left = 700, right = 1000, top = 600, bottom = 100 }
    button = { left = 720, right = 980, top = 500, bottom = 470 }
    side, rect = FM.TourPlace(button, SIZE, SCREEN, { "right", "bottom", "left" }, "center", window)
    H.same({ side, rect.right }, { "left", 680 }, "left of the sniper")
end)

-- The Auction House (800 x 538 at the screen's left, 116 under its top, as UIParent places a left panel), its FFM: scan
-- button left of FFM: snipe and the close button, and the sniper window (620 x 428) at the AH's right edge, clamped to
-- the screen; the screens of a 16:9 display at UI scale 1 (1365 x 768) and at about 0.75 (1820 x 1024)
local function AtTheAh(width, height)
    local top = height - 116
    local ah = { left = 16, right = 816, top = top, bottom = top - 538 }
    local left = math.min(ah.right + 4, width - 620)
    return { left = 0, right = width, top = height, bottom = 0 }, ah,
        { left = 620, right = 696, top = top - 2, bottom = top - 22 },
        { left = left, right = left + 620, top = top, bottom = top - 428 }
end

H.test("tour: placement keeps the AH chapter's bubble off an open sniper window (FRV-465)", function()
    local FM = Core()
    local size = { w = 300, h = 140 }
    local step = FM.TourStep("ah-buttons")
    -- a large screen: right of the AH is the sniper, so the bubble goes below the AH
    local screen, ah, scan, snipe = AtTheAh(1820, 1024)
    local side, rect = FM.TourPlace(scan, size, screen, step.sides, step.align, ah)
    H.same({ side, rect.left }, { "right", 836 }, "(without the sniper: right of the AH)")
    side, rect = FM.TourPlace(scan, size, screen, step.sides, step.align, ah, snipe)
    H.same({ side, rect.top, rect.left }, { "bottom", ah.bottom - FM.TOUR_GAP, scan.left }, "the sniper open: below the AH")
    H.eq(rect.top <= snipe.bottom or rect.right <= snipe.left, true, "clear of the sniper")
    -- 16:9 at UI scale 1: no side beside the AH is free, so the bubble sits under the button, over the AH's list,
    -- its right end at the button's, the arrow on the button
    screen, ah, scan, snipe = AtTheAh(1365, 768)
    side, rect = FM.TourPlace(scan, size, screen, step.sides, step.align, ah)
    H.eq(side, "right", "(without the sniper: right of the AH, where the sniper sits)")
    local at
    side, rect, at = FM.TourPlace(scan, size, screen, step.sides, step.align, ah, snipe)
    H.same({ side, rect.top, rect.right }, { "bottom", scan.bottom - FM.TOUR_GAP, scan.right }, "under the button")
    H.eq(rect.right <= snipe.left and rect.left >= screen.left, true, "clear of the sniper, on the screen")
    H.eq(rect.left + at >= scan.left and rect.left + at <= scan.right, true, "the arrow on the button")
    -- FFM: table further left: under it, centered
    local tableButton = { left = 540, right = 616, top = scan.top, bottom = scan.bottom }
    side, rect = FM.TourPlace(tableButton, size, screen, step.sides, step.align, ah, snipe)
    H.same({ side, rect.left, rect.right <= snipe.left }, { "bottom", 428, true }, "under FFM: table, centered")
    -- no room clear of it anywhere: the first side that fits, as without it
    side = FM.TourPlace(scan, size, screen, step.sides, step.align, ah, screen)
    H.eq(side, "right", "nothing is clear: as before")
end)

H.test("tour: the sniper's wheel and add steps sit beside its window, left of it on a 16:9 screen (FRV-465)", function()
    local FM = Core()
    local size = { w = 300, h = 140 }
    local screen, _, _, snipe = AtTheAh(1365, 768)
    local light = { left = snipe.right - 60, right = snipe.right - 24, top = snipe.top - 30, bottom = snipe.top - 52 }
    local addRow = { left = snipe.left + 14, right = snipe.left + 560, top = snipe.top - 74, bottom = snipe.top - 96 }
    for _, case in ipairs({ { "sniper-wheel", light }, { "sniper-add", addRow } }) do
        local step, target = FM.TourStep(case[1]), case[2]
        local side, rect, at = FM.TourPlace(target, size, screen, step.sides, step.align, snipe)
        H.same({ side, rect.right }, { "left", snipe.left - FM.TOUR_GAP }, case[1] .. ": left of the window")
        H.eq(rect.top - at <= target.top and rect.top - at >= target.bottom, true, case[1] .. ": the arrow level with it")
    end
    -- the budget may still sit below the window, where its row is
    local budget = { left = snipe.left + 14, right = snipe.left + 300, top = snipe.bottom + 60, bottom = snipe.bottom + 36 }
    local step = FM.TourStep("sniper-budget")
    local side = FM.TourPlace(budget, size, screen, step.sides, step.align, snipe)
    H.eq(side, "bottom", "the budget below the window")
end)

---------------------------------------------------------------- the anchor registry

H.test("tour: anchors are registered as regions or functions; a failing function is no region", function()
    local FM = Core()
    local region = {}
    FM.TourAnchor("x.frame", region)
    FM.TourAnchor("x.fn", function() return region end)
    FM.TourAnchor("x.bad", function() error("gone") end)
    H.eq(FM.TourRegion("x.frame"), region, "a region")
    H.eq(FM.TourRegion("x.fn"), region, "a function's region")
    H.eq(FM.TourRegion("x.bad"), nil, "a failing function")
    H.eq(FM.TourRegion("x.none"), nil, "not registered")
    H.same({ FM.TourRegistered("x.fn"), FM.TourRegistered("x.none") }, { true, false }, "registered")
    H.same(FM.TourAnchorIds(), { "x.bad", "x.fn", "x.frame" }, "every id, sorted")
end)

---------------------------------------------------------------- the bubble and the driver

-- One look of the driver after the bubble's delay: two ticks just over 0.3 s apart
local function Settle(FM, env)
    FM.TourTick()
    env.clock = env.clock + 0.31
    FM.TourTick()
end

H.test("tour: ui/Tour.lua loads under the stubs; the bubble shows a view and hides", function()
    local FM, env = WithUI({ settings = {} })
    H.eq(FM.TourBubble.Shown(), false, "nothing at first")
    local view = FM.TourStepView(FM.TourStep("welcome"), FM.TourWorld(), false)
    FM.TourBubble.Show(view, {})
    local f = env.ForeverMarketTour
    H.same({ FM.TourBubble.Shown(), f.title.text, f.primary.text, f:GetFrameStrata() },
        { true, "Welcome to Forever Free Market", "Begin tutorial", "FULLSCREEN_DIALOG" }, "the welcome")
    H.eq(f.top.text, "Tutorial \194\183 Welcome", "the top line names the chapter")
    H.same({ f.skip:IsShown(), f.extra:IsShown() }, { false, false }, "no Skip, no second button")
    FM.TourBubble.Hide()
    H.same({ FM.TourBubble.Shown(), FM.TourBubble.Current() }, { false, nil }, "hidden")
    -- the world from the client: nothing open, no snapshot, the stubs' frames have no rectangle
    local w = FM.TourWorld()
    H.same({ w.ah, w.snapshot, w.table, w.snipe, w.combat, w.buying }, { false, false, false, false, false, false },
        "the world state")
    H.same({ w.autoScan, w.shiftTips, w.dynamicPicks, w.groupsHidden, w.scanText, w.tabs },
        { true, true, true, false, nil, nil }, "the settings' defaults; no scan text away from the AH, no tab strip")
    local s = FM.GetSettings()
    s.autoDeepScan, s.tableShiftTips, s.tablePicksDynamic = false, false, false
    w = FM.TourWorld()
    H.same({ w.autoScan, w.shiftTips, w.dynamicPicks }, { false, false, false }, "the settings changed")
end)

H.test("tour: at the AH the first scan's bubble shows why no scan starts, refreshed while it is up", function()
    local FM, env = WithUI({ settings = {} })
    local tour = FM.Tour()
    FM.TourStart(tour)
    tour.step = "first-scan"
    FM.ahOpen = true
    local refusal = "A deep scan is already running: reading the list, 40%."
    FM.DeepScanRefusal = function() return refusal, "running" end
    Settle(FM, env)
    local f = env.ForeverMarketTour
    H.same({ FM.TourBubble.Shown(), f.title.text, f.status.text, FM.TourBubble.Current().anchor },
        { true, "The first scan", refusal, nil }, "its status line; no button on screen in the stubs: it floats")
    refusal = "A deep scan is already running: reading the list, 80%."
    FM.TourTick()
    H.eq(f.status.text, refusal, "the next look reads it again")
    FM.DeepScanRefusal = function() error("broken") end
    FM.TourTick()
    H.eq(f.status.text, "A scan is about to start...", "a failing call is no text")
end)

H.test("tour: a new install's welcome after the loading screen, Start the tour, the first stop, the done step, Done", function()
    local FM, env = WithUI(nil)
    H.eq(FM.Tour().state, "new", "a new install")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    H.eq(FM.TourDriverRuns(), false, "not at once")
    env.FlushTimers()
    H.eq(FM.TourDriverRuns(), true, "after its delay the driver runs")
    FM.TourTick()
    H.eq(FM.TourBubble.Shown(), false, "the bubble waits 0.3 s")
    env.clock = env.clock + 0.3
    FM.TourTick()
    local f = env.ForeverMarketTour
    H.same({ FM.TourBubble.Shown(), f.title.text }, { true, "Welcome to Forever Free Market" }, "the welcome")
    local printed = #env.printed
    f.primary.scripts.OnClick(f.primary)
    H.same({ FM.Tour().state, FM.Tour().step, FM.TourBubble.Shown() }, { "active", "go-to-ah", false }, "Begin tutorial")
    Settle(FM, env)
    H.same({ f.title.text, f.primary.text, f.skip:IsShown(), FM.TourBubble.Current().anchor },
        { "First stop: an Auction House", "OK", false, nil }, "nothing saved: the Auction House first, with OK")
    f.primary.scripts.OnClick(f.primary)
    Settle(FM, env)
    H.same({ FM.Tour().step, FM.TourBubble.Shown() }, { "go-to-ah", false }, "OK: hidden, it waits for the AH")
    FM.Tour().step = "done"
    Settle(FM, env)
    H.same({ f.title.text, f.primary.text, f.extra.text, FM.TourBubble.Current().anchor },
        { "That's the tutorial", "Done", "Open help", nil }, "the done step floats without the marketplace")
    local opened = 0
    FM.HelpOpen = function() opened = opened + 1 end
    f.extra.scripts.OnClick(f.extra)
    H.same({ opened, FM.TourBubble.Shown(), FM.Tour().state }, { 1, true, "active" }, "Open help: the step stays up")
    f.primary.scripts.OnClick(f.primary)
    H.same({ FM.Tour().state, FM.TourBubble.Shown(), FM.TourDriverRuns() }, { "done", false, false }, "Done ends it")
    H.eq(#env.printed, printed, "without a line")
end)

H.test("tour: the done step points at the ? while the marketplace shows it", function()
    local FM = WithUI({ settings = {} })
    local tour = FM.Tour()
    FM.TourStart(tour)
    tour.step = "done"
    local view = FM.TourView(tour, { anchors = {} })
    H.same({ view.step, view.anchor }, { "done", nil }, "floating")
    view = FM.TourView(tour, { anchors = { ["table.help"] = true } })
    H.same({ view.anchor, view.sides, view.align, view.extra.label }, { "table.help", { "bottom", "left" }, "end", "Open help" },
        "below the ?, with Open help")
    local opened = 0
    FM.HelpOpen = function() opened = opened + 1 end
    view.extra.action()
    H.eq(opened, 1, "Open help opens the help page")
end)

H.test("tour: the welcome's close button closes it for good with one line; the welcome waits for a fight's end", function()
    local FM, env = WithUI(nil)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FlushTimers()
    env.FireEvent("PLAYER_REGEN_DISABLED")
    Settle(FM, env)
    H.eq(FM.TourBubble.Shown(), false, "no welcome during a fight")
    env.FireEvent("PLAYER_REGEN_ENABLED")
    env.FlushTimers()
    Settle(FM, env)
    H.eq(FM.TourBubble.Shown(), true, "after it")
    local f = env.ForeverMarketTour
    f.close.scripts.OnClick(f.close)
    H.same({ FM.Tour().state, FM.Tour().how, FM.TourBubble.Shown() }, { "closed", "x", false }, "closed")
    H.eq(env.printed[#env.printed]:find("Tutorial closed. /ffm tutorial begins it.", 1, true) ~= nil, true, "its line")
    H.eq(FM.TourDriverRuns(), false, "the driver stops")
end)

H.test("tour: an account with saved data gets the news line once and no bubble", function()
    local FM, env = WithUI({ settings = {} })
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FlushTimers()
    H.eq(Has(env.printed, "New: a tutorial for Forever Free Market. /ffm tutorial begins it."), true, "the line")
    H.same({ FM.Tour().news, FM.Tour().state, FM.TourDriverRuns() }, { nil, "closed", false }, "once, no bubble")
    local printed = #env.printed
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FlushTimers()
    H.eq(#env.printed, printed, "not again")
end)

H.test("tour: combat hides the bubble at once and brings it back after the fight; a purchase or a popup hides it", function()
    local FM, env = WithUI({ settings = {} })
    FM.TourCommand("")
    Settle(FM, env)
    H.eq(FM.TourBubble.Shown(), true, "the tour's first bubble")
    env.FireEvent("PLAYER_REGEN_DISABLED")
    H.eq(FM.TourBubble.Shown(), false, "hidden at once")
    Settle(FM, env)
    H.eq(FM.TourBubble.Shown(), false, "nothing in the fight")
    env.FireEvent("PLAYER_REGEN_ENABLED")
    Settle(FM, env)
    H.eq(FM.TourBubble.Shown(), false, "not before a second after it")
    env.FlushTimers()
    Settle(FM, env)
    H.eq(FM.TourBubble.Shown(), true, "back")
    -- the sniper holds an offer, a purchase waits for its confirm, a popup is up
    FM.SnipeShown = function() return true end
    FM.SnipeStatus = function() return "Scroll or click Buy", "hit" end
    FM.TourTick()
    H.eq(FM.TourBubble.Shown(), false, "the sniper's offer")
    FM.SnipeStatus = function() return "Sniping", "sniping" end
    Settle(FM, env)
    H.eq(FM.TourBubble.Shown(), true, "back after it")
    FM.SnipeConfirming = function() return true end
    FM.TourTick()
    H.eq(FM.TourBubble.Shown(), false, "a purchase waits for its confirm")
    FM.SnipeConfirming = nil
    env.StaticPopup_IsAnyDialogShown = function() return true end
    FM.TourTick()
    H.eq(FM.TourBubble.Shown(), false, "a popup")
    env.StaticPopup_IsAnyDialogShown = nil
    local buy = env.CreateFrame("Frame", "ForeverMarketUpgradeBuy")
    buy:Show()
    FM.TourTick()
    H.eq(FM.TourBubble.Shown(), false, "the Upgrades buy window")
end)

H.test("tour: a tour in the middle says once what it waits for after the loading screen", function()
    -- d needs a tab of the marketplace: without the marketplace it waits for it
    local FM, env = WithUI({ settings = {}, tour = { v = 1, state = "active", step = "d", seen = {}, ack = {} } }, Steps)
    H.eq(FM.Tour().step, "d", "the saved step")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    H.eq(FM.TourDriverRuns(), true, "the driver runs at once")
    env.FlushTimers()
    H.eq(Has(env.printed, "Tutorial: open the marketplace (/ffm) to go on. /ffm tutorial stop ends it."), true, "the line")
end)

H.test("tour: /ffm tutorial at a tab that is not selected selects it again, at one of the AH says to open the AH (FRV-464)", function()
    local opened = {}
    local shownTab = "latest"
    local FM, env = WithUI({ settings = {}, tour = { v = 1, state = "active", step = "p", seen = {}, ack = {} } },
        function(FM)
            TabSteps(FM)
            -- the marketplace shown on another tab; its strip: Picks and Latest, Sell only at the AH
            FM.TableUI = { TAB_BY_ID = { picks = { id = "picks", label = "Picks" }, latest = { id = "latest", label = "Latest" },
                sell = { id = "sell", label = "Selling", ahPage = true } } }
            FM.TableTabChecked = function() return true end
            FM.TableTabVisible = function(id) return id ~= "sell" or FM.ahOpen == true end
            FM.TableShown = function() return true end
            FM.TableTabShown = function() return shownTab end
            -- the selection does not happen (a click on another tab, a refusal)
            FM.OpenTable = function(id) opened[#opened + 1] = id end
        end)
    local w = FM.TourWorld()
    H.same({ w.tabs, w.ahTabs }, { { picks = true, latest = true }, { sell = true } }, "the world's tabs")
    Settle(FM, env)
    H.same({ opened, FM.TourBubble.Shown() }, { { "picks" }, false }, "Picks selected once, no bubble")
    FM.TourCommand("")
    Settle(FM, env)
    H.same({ FM.Tour().step, opened }, { "p", { "picks", "picks" } }, "/ffm tutorial selects it again and does not start over")
    shownTab = "picks"
    Settle(FM, env)
    H.eq(FM.TourBubble.Current().step, "p", "Picks clicked: the step shows")
    -- a step on Sell away from the AH
    FM.Tour().step = "s"
    Settle(FM, env)
    H.eq(FM.TourBubble.Shown(), false, "it waits for the AH")
    FM.TourCommand("")
    H.same({ FM.Tour().step, env.printed[#env.printed]:find("Tutorial: open the Auction House for the Selling tab to go on.", 1,
        true) ~= nil }, { "s", true }, "/ffm tour says to open the AH for Sell")
    FM.TourCommand("")
    H.eq(FM.Tour().step, "s", "again: still there")
    FM.TourCommand("restart")
    H.eq(FM.Tour().step, "go", "restart: from the beginning, past the welcome")
end)

H.test("tour: a step on an Auction House tab selects it again after the AH closed and opened (FRV-478)", function()
    local opened = {}
    local shownTab = "picks"
    local FM, env = WithUI({ settings = {}, tour = { v = 1, state = "active", step = "s", seen = {}, ack = {} } },
        function(FM)
            TabSteps(FM)
            FM.TableUI = { TAB_BY_ID = { picks = { id = "picks", label = "Picks" },
                sell = { id = "sell", label = "Selling", ahPage = true } } }
            FM.TableTabChecked = function() return true end
            FM.TableTabVisible = function(id) return id ~= "sell" or FM.ahOpen == true end
            FM.TableShown = function() return true end
            FM.TableTabShown = function() return shownTab end
            -- the selection works: the strip shows the tab asked for
            FM.OpenTable = function(id) opened[#opened + 1] = id; shownTab = id end
        end)
    FM.ahOpen = true
    Settle(FM, env)
    H.same(opened, { "sell" }, "at the AH: Sell selected")
    Settle(FM, env)
    H.same({ opened, FM.TourBubble.Current().step }, { { "sell" }, "s" }, "once per step; its bubble shows")
    -- the AH closes: the strip falls back to its first tab, the step waits for the AH
    FM.ahOpen, shownTab = false, "picks"
    Settle(FM, env)
    H.same({ opened, FM.TourBubble.Shown() }, { { "sell" }, false }, "away from the AH: nothing selected, no bubble")
    -- it opens again: Sell is selected again without a click
    FM.ahOpen = true
    Settle(FM, env)
    H.same(opened, { "sell", "sell" }, "the AH again: Sell selected again")
    Settle(FM, env)
    H.eq(FM.TourBubble.Current().step, "s", "and its bubble shows")
    -- a click on another tab at the open AH still stays
    shownTab = "picks"
    Settle(FM, env)
    H.same({ opened, FM.TourBubble.Shown() }, { { "sell", "sell" }, false }, "a click on Picks stays")
end)

---------------------------------------------------------------- begin, start over, continue (FRV-1283)

-- The buttons of one place, as the settings page and the help page make them; done counts the clicks that leave the page
local function Buttons(FM, env)
    local place = { start = env.CreateFrame("Button"), go = env.CreateFrame("Button"), note = env.CreateFrame(), left = 0 }
    for _, button in ipairs({ place.start, place.go }) do
        function button:SetEnabled(on) self.enabled = on and true or false end
    end
    place.done = function() place.left = place.left + 1 end
    FM.TourBindButtons(place)
    function place.Now()
        local shown = place.go:IsShown()
        return { place.start.text, shown and place.go.text or "-", shown and place.go.enabled or false, place.note.text }
    end
    function place.Click(which) place[which].scripts.OnClick(place[which]) end
    function place.Tip(which)
        local lines = {}
        env.GameTooltip = { SetOwner = function() end, Show = function() end, Hide = function() end,
            AddLine = function(_, text) lines[#lines + 1] = text end }
        place[which].scripts.OnEnter(place[which])
        return lines
    end
    return place
end

local function Saved(state, step, seen)
    return { settings = {}, tour = { v = 1, state = state, step = step, seen = seen or {}, ack = {} } }
end

H.test("tour: the buttons in every state: never begun, closed at the welcome, finished, closed, waiting, on screen", function()
    local BEGIN, GO = { "Begin tutorial", "-", false, "" }, { "Start over", "Continue tutorial", true, "" }
    for name, saved in pairs({ ["never begun"] = Saved("closed"), ["a new install"] = Saved("new"),
        ["closed at the welcome"] = Saved("closed", "welcome"), ["finished"] = Saved("done", "done", { welcome = true }),
        ["an account of an older version"] = { settings = {} } }) do
        local FM, env = WithUI(saved)
        H.same(Buttons(FM, env).Now(), BEGIN, name)
    end
    for name, saved in pairs({ closed = Saved("closed", "tabs", { welcome = true }), waiting = Saved("active", "tabs", { welcome = true }),
        ["its step gone"] = Saved("closed", "gone", { welcome = true }) }) do
        local FM, env = WithUI(saved)
        H.same(Buttons(FM, env).Now(), GO, name)
    end
    -- each change shows at once, also on a second place
    local FM, env = WithUI({ settings = {} })
    local one, two = Buttons(FM, env), Buttons(FM, env)
    one.Click("start")
    H.same({ FM.Tour().state, FM.Tour().step, FM.Tour().seen }, { "active", "go-to-ah", { welcome = true } },
        "Begin passes the welcome over")
    H.same({ one.left, two.left }, { 1, 0 }, "the page clicked on closes")
    H.same(one.Now(), GO, "begun, its bubble not up yet")
    Settle(FM, env)
    H.same({ one.Now(), two.Now() }, { { "Start over", "Continue tutorial", false, "" }, { "Start over", "Continue tutorial", false, "" } },
        "its bubble up: Continue greyed")
    H.same(one.Tip("go"), { "Continue tutorial", "It is on your screen. Its X closes it." }, "and says why")
    env.FireEvent("PLAYER_REGEN_DISABLED")
    H.same(one.Now(), GO, "a fight takes the bubble away")
    env.FireEvent("PLAYER_REGEN_ENABLED")
    env.FlushTimers()
    Settle(FM, env)
    local f = env.ForeverMarketTour
    f.close.scripts.OnClick(f.close)
    H.same(one.Now(), GO, "closed with its X")
    H.eq(env.printed[#env.printed]:find("Tutorial closed. /ffm tutorial continues it.", 1, true) ~= nil, true, "its line")
    H.same(one.Tip("go"), { "Continue tutorial", "Goes on at \"First stop: an Auction House\"." }, "the step it goes on at")
    FM.Tour().state, FM.Tour().step = "active", "done"
    FM.TourNext(FM.Tour(), {})
    FM.RefreshTourButtons()
    H.same(one.Now(), BEGIN, "finished")
end)

H.test("tour: closed in the middle, a /reload, Continue: the same step, seen kept, its OK forgotten", function()
    local FM, env = WithUI(nil)
    local tour = FM.Tour()
    FM.TourStart(tour, true)
    FM.TourOk(tour)
    tour.seen.x = "skipped"
    FM.TourStop(tour, "x")
    FM, env = WithUI(Copy(env.ForeverMarketDB))
    local place = Buttons(FM, env)
    place.Click("go")
    tour = FM.Tour()
    H.same({ tour.state, tour.step, tour.seen, tour.ack, tour.how }, { "active", "go-to-ah", { welcome = true, x = "skipped" }, {} },
        "as it was, the OK gone")
    Settle(FM, env)
    H.same({ FM.TourBubble.Current().step, place.left }, { "go-to-ah", 1 }, "its bubble shows, the page closes")
end)

H.test("tour: Continue opens the marketplace for its step; the Auction House and the sniper it only names", function()
    local shown, opened = false, 0
    local function Setup(FM)
        FM.TableShown = function() return shown end
        FM.OpenTable = function() opened, shown = opened + 1, true end
    end
    local FM, env = WithUI(Saved("closed", "tabs", { welcome = true }), Setup)
    local place = Buttons(FM, env)
    place.Click("go")
    H.same({ opened, place.left, place.note.text, FM.Tour().step }, { 1, 1, "", "tabs" }, "the marketplace opened, the page closes")
    -- switched off it does not open: said, as for the others
    shown, opened = false, 0
    FM, env = WithUI(Saved("closed", "tabs", { welcome = true }), Setup)
    FM.OpenTable = function() opened = opened + 1 end
    place = Buttons(FM, env)
    place.Click("go")
    H.same({ opened, place.left, place.note.text }, { 1, 0, "Open the marketplace (/ffm) to go on." }, "it did not open")

    for step, text in pairs({ ["first-scan"] = "Open the Auction House to go on.",
        ["sniper-add"] = "Open the sniper (/ffm snipe) to go on." }) do
        shown, opened = false, 0
        FM, env = WithUI(Saved("closed", step, { welcome = true }), Setup)
        place = Buttons(FM, env)
        place.Click("go")
        H.same({ opened, place.left, place.note.text, FM.Tour().state, FM.Tour().step }, { 0, 0, text, "active", step },
            step .. ": the page stays and says what is missing")
        H.same(place.Now(), { "Start over", "Continue tutorial", true, text }, step .. ": it can be clicked again")
        FM.ahOpen = true
        FM.SnipeShown = function() return true end
        Settle(FM, env)
        H.same(place.Now(), { "Start over", "Continue tutorial", false, "" }, step .. ": there: the line goes, the bubble shows")
    end
    -- closed while it waits: the line goes with it
    FM, env = WithUI(Saved("closed", "first-scan", { welcome = true }), Setup)
    place = Buttons(FM, env)
    place.Click("go")
    FM.TourCommand("stop")
    H.eq(place.note.text, "", "stopped")
end)

H.test("tour: a step that is gone goes on at the first one not seen, with all seen from the beginning", function()
    local FM, env = WithUI(Saved("closed", "gone", { welcome = true, ["go-to-ah"] = true, ["ah-buttons"] = "skipped" }))
    Buttons(FM, env).Click("go")
    H.same({ FM.Tour().state, FM.Tour().step, FM.Tour().seen["ah-buttons"] }, { "active", "first-scan", "skipped" }, "the first not seen")
    FM = WithUI(Saved("active", "gone", { welcome = true, ["go-to-ah"] = true }))
    H.eq(FM.Tour().step, "ah-buttons", "one that ran goes on there by itself")
    local all = {}
    for _, step in ipairs(FM.TOUR_STEPS) do all[step.id] = true end
    FM, env = WithUI(Saved("closed", "gone", all))
    Buttons(FM, env).Click("go")
    H.same({ FM.Tour().state, FM.Tour().step }, { "active", "go-to-ah" }, "all seen: the beginning")
    -- saved data of a newer build is left as it is, and no button breaks on it
    for _, tour in ipairs({ { state = "future" }, { state = "closed", step = 7, seen = "x" }, { state = "active", step = {} } }) do
        FM, env = WithUI({ settings = {} })
        FM.db.tour = tour
        H.eq(Buttons(FM, env).Now()[1], "Begin tutorial", "nothing to go on with")
    end
end)

H.test("tour: a button clicked in a fight: no bubble and no error, one line, the bubble after the fight", function()
    for _, which in ipairs({ "start", "go" }) do
        local FM, env = WithUI(Saved("closed", "go-to-ah", { welcome = true }))
        local place = Buttons(FM, env)
        env.InCombatLockdown = function() return true end
        env.FireEvent("PLAYER_REGEN_DISABLED")
        place.Click(which)
        Settle(FM, env)
        H.same({ FM.TourBubble.Shown(), FM.Tour().state, place.left }, { false, "active", 1 }, which .. ": in the fight")
        H.eq(env.printed[#env.printed]:find("Tutorial: it goes on after the fight.", 1, true) ~= nil, true, which .. ": said")
        env.InCombatLockdown = function() return false end
        env.FireEvent("PLAYER_REGEN_ENABLED")
        env.FlushTimers()
        Settle(FM, env)
        H.eq(FM.TourBubble.Shown(), true, which .. ": after it")
    end
end)

H.test("tour: a finished one stays finished when it is started again", function()
    local FM = WithUI(Saved("done", "done", { welcome = true }))
    H.eq(FM.TourFinished(FM.Tour()), true, "finished")
    FM.TourCommand("")
    H.same({ FM.Tour().state, FM.TourFinished(FM.Tour()) }, { "active", true }, "again")
    FM = WithUI({ settings = {} })
    FM.TourCommand("")
    H.eq(FM.TourFinished(FM.Tour()), false, "never finished")
end)

-- The string literals of a Lua source, its comments left out
local function Literals(source)
    local list, i = {}, 1
    while i <= #source do
        local c = source:sub(i, i)
        if source:find("^%-%-%[=*%[", i) or source:find("^%[=*%[", i) then
            local from, to, level = source:find("^%-?%-?%[(=*)%[", i)
            local close = "]" .. level .. "]"
            local stop = source:find(close, to + 1, true) or #source
            if source:sub(from, from) == "[" then list[#list + 1] = source:sub(to + 1, stop - 1) end
            i = stop + #close
        elseif source:find("^%-%-", i) then
            i = (source:find("\n", i, true) or #source) + 1
        elseif c == '"' or c == "'" then
            local j = i + 1
            while j <= #source and source:sub(j, j) ~= c do j = j + (source:sub(j, j) == "\\" and 2 or 1) end
            list[#list + 1] = source:sub(i + 1, j - 1)
            i = j + 1
        else
            i = i + 1
        end
    end
    return list
end

local function SaysTour(text)
    return text:lower():find("%f[%w_]tours?%f[^%w_]") ~= nil
end

H.test("tour: no text a player sees says tour: it is the tutorial", function()
    H.same(Literals([==[local a = "one" -- "two"
        --[[ "three" ]] local b = 'fo\'ur' .. [[five]] ]==]), { "one", "fo\\'ur", "five" }, "(literals, no comments)")
    H.same({ SaysTour("Start the tour."), SaysTour("TOUR_STEPS ForeverMarketTour contour") }, { true, false }, "(the word alone)")
    local files = 0
    for line in io.lines(ADDON .. "/ForeverFreeMarket.toc") do
        local path = line:match("^%s*([^#%s].-%.lua)%s*$")
        if path and not path:find("^Libs") then
            files = files + 1
            for _, text in ipairs(Literals(assert(io.open(ADDON .. "/" .. path:gsub("\\", "/"), "r")):read("*a"))) do
                -- the command's second word, in the help source, is the one place left
                H.eq(SaysTour(text) and text ~= "tour", false, path .. ": " .. text)
            end
        end
    end
    H.eq(files > 100, true, "the files of the .toc")
    H.eq(SaysTour(assert(io.open(ADDON .. "/README.md", "r")):read("*a")), false, "README.md, the CurseForge page's text")
end)

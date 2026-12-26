-- ForeverFreeMarket's guided tour against the windows it points into (FRV-168): the whole AddOn loaded as the client loads
-- it (every Lua file of the .toc) on the richer frames of tests/lib/ui_stubs.lua, and the windows built as the game
-- builds them: the Auction House's buttons at AUCTION_HOUSE_SHOW (a stub of Blizzard's AuctionHouseFrame), the
-- marketplace by FM.OpenTable on the tab a step needs, the sniper window by FM.ShowSnipe, at the Auction House and away
-- from it. The saved state is one scan and a plan made by the planner: without a pick, or with two picks.
-- Rules:
--   * every step with an anchor: in the windows its needs ask for and its anchor's own window (the id's first part: ah,
--     table, snipe), its anchor, fallback and window are each registered by then, visible (shown, every parent shown)
--     and on screen for FM.TourWorld (a rectangle), and FM.TourView shows the step at its anchor; a step that needs the
--     marketplace on no particular tab and never floats has its widget on every tab the strip shows (at the AH: its
--     tabs too); a step on a tab of the Auction House group at the Auction House; the sniper's steps at the Auction
--     House and away from it
--   * where a step says its widget may be missing, both states: open-table and sniper-open float away from the Auction
--     House (before the first visit and after it closed), first-scan while another AddOn's window replaces the AH's;
--     rows floats on Picks with the plan without a pick; done floats with the marketplace closed; sniper-wheel points
--     at the banner while the light is hidden
--   * the texts that depend on a setting follow it as FM.TourWorld reads it: rows (Enable row tooltips), sniper-add
--     (Every sniped item needs max units)
--   * a step without an anchor is one of the steps that have none on purpose (NO_ANCHOR), so a step that lost its
--     anchor fails; every anchor the built windows register is one a step points at (anchor, fallback or window) or covers
--   * one walk through the whole tour, the world read by FM.TourWorld from these windows and the player doing what each
--     step asks (Next, OK, opening the AH, the scan saved, a click on FFM: table and FFM: snipe): every step shows in the
--     order of FM.TOUR_STEPS at its anchor, none is skipped, the tour ends done; only buy-go stays unseen, it waits for
--     the Auction House, which is open by then (FRV-495)
-- What stays the in-game test's job: where a bubble ends up on the screen, that it covers nothing it should not, the
-- mouse wheel and the clicks on the real widgets.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("ah_window")
local F = require("fixtures")

local ADDON = "addons/ForeverFreeMarket"
local NOW_MINUTES = 400000 -- the test clock, in minutes since the AddOn's epoch

-- The steps that point at no widget on purpose: their bubble sits at the top center
local NO_ANCHOR = { welcome = true, ["go-to-ah"] = true, ["buy-go"] = true }

-- The AddOn's Lua files in the .toc's order
local FILES = AH.FILES -- every file of the .toc, the tab library too

---------------------------------------------------------------- the AddOn and its saved state

-- C_Timer.After by the test clock: Settle runs every timer whose time has come, also the ones they queue for now (the
-- numbers' pass runs step by step), so a timer that queues itself again a second later waits for the clock
local function Timers(env)
    local queue = {}
    env.C_Timer.After = function(delay, fn) queue[#queue + 1] = { at = env.clock + (tonumber(delay) or 0), fn = fn } end
    function env.Settle()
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
end

-- The whole AddOn, logged in: its files, ADDON_LOADED (the saved data, a new install) and PLAYER_LOGIN
local function Load()
    local FM, env = H.LoadAddon(ADDON, {})
    UI.Install(env)
    Timers(env)
    env.GetMoney = function() return 1000000 end -- 100g
    for _, file in ipairs(FILES) do
        local chunk = assert(loadfile(ADDON .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverFreeMarket", FM)
    end
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.FireEvent("ADDON_LOADED", "ForeverFreeMarket")
    env.FireEvent("PLAYER_LOGIN")
    env.Settle()
    return FM, env
end

-- Four deep scan records of an item, 6h apart, each with 200 units bought at 1g (pickprogress_test.lua's market)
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

-- One scan saved, as a deep scan saves it (r.last), then what follows it (FM.OnDeepScanSaved); the records of the two
-- items the plan crafts
local function SaveScan(FM, env)
    local r = FM.R()
    r.items["801"], r.items["802"] = { d = Records() }, { d = Records() }
    r.last = { t = env.clock, fp = {}, source = "fm" }
    FM.OnDeepScanSaved()
    env.Settle()
end

-- A learned craft that sells at 1g and needs one material at 10s (plenty of it on the AH)
local function Craft(key, recipe)
    return { key = key, craft = { makes = 1, prof = "lw", recipe = recipe, profName = "Leatherworking" },
        learned = true, sell = 10000, usual = 10000, cost = 1000, profit = 10000 * 0.95 - 1000, qty = 50, own = 0,
        sold12 = 102, parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
end

-- The plan with two picks: the planner (FM.ComputePicks, trade/picks/) on the pass's numbers with two such crafts,
-- the plan's time and snapshot set as the pass sets them; the marketplace draws it
local function PlanTwoPicks(FM, env)
    FM.EnsureTrade() -- the numbers, if the marketplace was not opened since the scan (FRV-673)
    env.Settle()
    local out = FM.trade
    out.crafts = { Craft("801", "Hillman's Cloak"), Craft("802", "Hillman's Belt") }
    local view = { Get = function(key)
        if key == "900" then return { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
    FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES }, function() end)
    env.Settle()
    out.pickAt, out.pickT = env.clock, out.t
    H.eq(#out.picks, 2, "(the plan has two picks)")
    FM.RefreshTable()
end

---------------------------------------------------------------- the windows

-- Blizzard's Auction House window (Blizzard_AuctionHouseFrame.xml: PortraitFrameTemplate, a child of UIParent, hidden
-- until the AH opens): the game shows it at AUCTION_HOUSE_SHOW before the AddOns' handlers run and hides it at
-- AUCTION_HOUSE_CLOSED
local function OpenAH(env)
    local ah = env.AuctionHouseFrame
    if not ah then
        ah = AH.Frame(env)
        ah:Hide()
    end
    ah:SetPoint("TOPLEFT", env.UIParent, "TOPLEFT", 16, -116) -- where ShowUIPanel puts the first panel
    ah:Show()
    ah:SetDisplayMode(env.AuctionHouseFrameDisplayMode.Buy) -- (its OnShow)
    env.FireEvent("AUCTION_HOUSE_SHOW")
    env.Settle()
end

local function CloseAH(env)
    env.AuctionHouseFrame:Hide()
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    env.Settle()
end

-- The windows of a scene, each built as the game builds it: the scan saved (scan, unless false), the Auction House
-- open (ah), the marketplace (table: a tab id, or true for the tab it opens on) with the plan of two picks or the
-- plan without a pick (plan = "empty"), the sniper window (snipe)
local function Scene(spec)
    local FM, env = Load()
    if spec.scan ~= false then SaveScan(FM, env) end
    if spec.ah then OpenAH(env) end
    if spec.table then
        FM.OpenTable(spec.table ~= true and spec.table or nil)
        env.Settle()
        if FM.TableTabShown() == "picks" then FM.TableRefresh() end -- the plan without a pick (FRV-721: no view makes one)
        env.Settle()
        if spec.plan ~= "empty" then PlanTwoPicks(FM, env) end
    end
    if spec.page then -- a tab of ours in the Auction House window
        H.eq(FM.AHTabSelect(spec.page), true, "(the tab " .. spec.page .. ")")
        env.Settle()
        if spec.plan ~= "empty" then PlanTwoPicks(FM, env) end
    end
    if spec.snipe then
        FM.ShowSnipe()
        env.Settle()
    end
    return FM, env
end

-- The scene a step shows at its anchor in: the windows its needs ask for and its anchor's own window (the id's first
-- part), the Auction House for a step on one of its tabs (ahTabs: the set of their ids), before the first scan for a
-- step that waits for it
local function SceneOf(step, ahTabs)
    local spec = {}
    for _, need in ipairs(step.needs or {}) do
        local tab, page = need:match("^tab:(.+)$"), need:match("^page:(.+)$")
        if page then
            spec.ah, spec.page = true, page
        elseif tab then
            spec.table = tab
            spec.ah = spec.ah or ahTabs[tab] -- a tab of the Auction House window
        elseif need == "table" then
            spec.table = spec.table or true
        elseif need ~= "idle" then
            spec[need] = true
        end
    end
    local window = step.anchor:match("^(%a+)%.")
    H.eq(window == "ah" or window == "table" or window == "snipe", true, step.id .. ": the window of its anchor " .. step.anchor)
    if window ~= "table" then spec[window] = true elseif not spec.page then spec.table = spec.table or true end
    H.eq(spec[step.advance] == nil, true, step.id .. ": its anchor is not in the window it waits for")
    if step.advance == "snapshot" then spec.scan = false end
    return spec
end

-- No error line in the chat (FM.PrintError, red): a window that failed to build says so there
local function NoErrors(env, what)
    local errors = {}
    for _, line in ipairs(env.printed) do
        if line:find("|cFFFF0000", 1, true) then errors[#errors + 1] = line end
    end
    H.same(errors, {}, what .. ": no error in the chat")
end

-- A step's anchor, fallback and window each registered by now, visible and on screen; the tour shows the step at its
-- anchor
local function Check(FM, env, step, where)
    NoErrors(env, step.id .. " (" .. where .. ")")
    local w = FM.TourWorld()
    local ids = { anchor = step.anchor, fallback = step.fallback, around = step.around }
    for i, id in ipairs(step.cover or {}) do ids["cover " .. i] = id end
    ids["cover's window"] = step.cover and step.cover.front
    for field, id in pairs(ids) do
        local what = string.format("%s (%s): its %s %s", step.id, where, field, id)
        local region = FM.TourRegion(id)
        H.eq(region ~= nil, true, what .. " is registered by now")
        H.eq(region:IsVisible(), true, what .. " is visible")
        H.eq(w.anchors[id], true, what .. " is on screen")
    end
    local view = FM.TourView({ state = "active", step = step.id, seen = {}, ack = {} }, w)
    H.same({ view and view.step, view and view.show, view and view.anchor }, { step.id, true, step.anchor },
        string.format("%s (%s): the tour shows it at its anchor", step.id, where))
end

-- What the tour shows now at a step, with the world from the windows
local function ViewAt(FM, id)
    return FM.TourView({ state = "active", step = id, seen = {}, ack = {} }, FM.TourWorld())
end

---------------------------------------------------------------- the steps

H.test("tour anchors: a step without an anchor is one that has none on purpose, and every anchor has its step", function()
    local FM = Load()
    local named, pointed, problems = {}, {}, {}
    for _, step in ipairs(FM.TOUR_STEPS) do
        named[step.id] = true
        if not step.anchor and not NO_ANCHOR[step.id] then problems[#problems + 1] = step.id .. " has no anchor" end
        if step.anchor and NO_ANCHOR[step.id] then problems[#problems + 1] = step.id .. " has an anchor" end
        for _, field in ipairs({ "anchor", "fallback", "around" }) do
            if step[field] then pointed[step[field]] = true end
        end
        -- or one it covers (FRV-1169)
        for _, id in ipairs(step.cover or {}) do pointed[id] = true end
        if step.cover then pointed[step.cover.front] = true end
    end
    for id in pairs(NO_ANCHOR) do
        if not named[id] then problems[#problems + 1] = id .. " is no step of the tour" end
    end
    -- every anchor the built windows register is one a step points at (its anchor, fallback or window)
    FM = Scene({ ah = true, table = true, snipe = true })
    for _, id in ipairs(FM.TourAnchorIds()) do
        if not pointed[id] then problems[#problems + 1] = id .. " is registered, but no step points at it" end
    end
    H.eq(table.concat(problems, "; "), "", "the steps and their anchors")
end)

H.test("tour anchors: each step's anchor, fallback and window are on screen in the windows it needs, and it shows there", function()
    local FM = Load()
    local checked = 0
    local ahTabs = {}
    for _, tab in ipairs(FM.TableUI.TABS) do ahTabs[tab.id] = tab.ahPage and true or nil end
    for _, step in ipairs(FM.TOUR_STEPS) do
        if step.anchor then
            local spec = SceneOf(step, ahTabs)
            local anyTab = spec.table == true and step.missing ~= "float"
            if spec.snipe then
                -- the sniper window at the Auction House and away from it
                for _, ah in ipairs({ true, false }) do
                    spec.ah = ah
                    local SFM, env = Scene(spec)
                    Check(SFM, env, step, ah and "the sniper at the AH" or "the sniper away from the AH")
                end
            elseif anyTab then
                -- on every tab the strip shows, at the Auction House
                spec.ah = true
                local SFM, env = Scene(spec)
                local strip, tabs, shown = SFM.TourWorld().tabs, 0, 0
                for _ in pairs(strip) do shown = shown + 1 end
                for _, tab in ipairs(SFM.TableUI.TABS) do
                    if strip[tab.id] then
                        SFM.OpenTable(tab.id)
                        env.Settle()
                        H.eq(SFM.TourWorld().tab, tab.id, step.id .. ": the marketplace on " .. tab.id)
                        Check(SFM, env, step, "the marketplace on " .. tab.id)
                        tabs = tabs + 1
                    end
                end
                H.eq(tabs > 1 and tabs == shown, true, step.id .. ": every tab the strip shows (" .. tabs .. ")")
            else
                local SFM, env = Scene(spec)
                Check(SFM, env, step, spec.table and ("the marketplace on " .. tostring(spec.table)) or "its windows")
            end
            checked = checked + 1
        end
    end
    local without = 0
    for _ in pairs(NO_ANCHOR) do without = without + 1 end
    H.eq(checked + without, #FM.TOUR_STEPS, "(every step looked at)")
end)

---------------------------------------------------------------- where a step's widget may be missing

H.test("tour anchors: open-table, sniper-open and first-scan float without the Auction House's buttons", function()
    -- before the first visit: the buttons are not made yet
    local FM, env = Scene({})
    for _, id in ipairs({ "open-table", "sniper-open" }) do
        local view = ViewAt(FM, id)
        H.same({ view.step, view.show, view.anchor }, { id, true, nil }, id .. ": floats before the first visit to the AH")
    end
    H.eq(FM.TourRegion("ah.table"), nil, "(FFM: table is not made yet)")
    -- after a visit: made, hidden with the AH window
    OpenAH(env)
    CloseAH(env)
    H.eq(FM.TourRegion("ah.table"):IsVisible(), false, "FFM: table hidden with the AH")
    for _, id in ipairs({ "open-table", "sniper-open" }) do
        local view = ViewAt(FM, id)
        H.same({ view.step, view.show, view.anchor }, { id, true, nil }, id .. ": floats after the AH closed")
    end
    -- another AddOn's window in place of the AH's: the AH open, its window and the buttons hidden; the first scan waits
    FM, env = Scene({ scan = false })
    OpenAH(env)
    env.AuctionHouseFrame:Hide()
    local view = ViewAt(FM, "first-scan")
    H.same({ view.step, view.show, view.anchor }, { "first-scan", true, nil }, "first-scan floats without FFM: scan")
end)

H.test("tour anchors: rows floats on Picks with the plan without a pick, and points at the first pick with two", function()
    local FM = Scene({ table = "picks", plan = "empty" })
    H.same({ #FM.trade.picks, FM.TourWorld().picks }, { 0, 0 }, "the plan without a pick")
    H.eq(FM.TourRegion("table.firstRow"), nil, "no first row")
    local view = ViewAt(FM, "rows")
    H.same({ view.step, view.show, view.anchor, view.example }, { "rows", true, nil, true },
        "rows has no row to point at: the example row (tourcover_test.lua)")
    view = ViewAt(FM, "picks-plan")
    H.same({ view.anchor, view.text:find("It is empty for now", 1, true) ~= nil }, { "table.summary", true },
        "picks-plan at the summary, saying why the plan is empty")
    local env
    FM, env = Scene({ table = "picks" })
    local row = FM.TourRegion("table.firstRow")
    H.eq(row and row.row and row.row.key, FM.trade.picks[1].key, "with two picks: the first pick's row")
    H.eq(ViewAt(FM, "rows").anchor, "table.firstRow", "rows at it")
    H.eq(env.ForeverMarketTable ~= nil, true, "(the marketplace window)")
end)

H.test("tour anchors: done floats with the marketplace closed and points at its ? while it is open", function()
    local FM, env = Scene({ table = true })
    H.eq(ViewAt(FM, "done").anchor, "table.help", "the marketplace open: at its ?")
    FM.ToggleTable() -- its key: closed
    env.Settle()
    H.same({ FM.TourWorld().table, FM.TourRegion("table.help"):IsVisible() }, { false, false }, "closed: the ? hidden")
    local view = ViewAt(FM, "done")
    H.same({ view.step, view.show, view.anchor }, { "done", true, nil }, "done floats")
end)

H.test("tour anchors: sniper-wheel points at the light, at the banner while the light is hidden", function()
    local FM, env = Scene({ ah = true, snipe = true })
    H.eq(ViewAt(FM, "sniper-wheel").anchor, "snipe.light", "at the light")
    env.ForeverMarketSnipe.banner.light:Hide()
    local view = ViewAt(FM, "sniper-wheel")
    H.same({ view.step, view.anchor, view.around }, { "sniper-wheel", "snipe.banner", "snipe.window" },
        "the light hidden: at the banner, beside the window")
end)

H.test("tour anchors: the texts follow the settings as FM.TourWorld reads them: row tooltips, max units (FRV-495)", function()
    local FM = Scene({ ah = true, table = "picks", snipe = true })
    local function Says(id, text) return ViewAt(FM, id).text:find(text, 1, true) ~= nil end
    H.same({ Says("rows", "Hover it for how"), Says("sniper-add", "without that number buys nothing") }, { true, true },
        "as installed")
    FM.GetSettings().rowTips, FM.GetSettings().snipeRequireUnits = false, false
    H.same({ Says("rows", "Ctrl+Alt+LMB on it for how"), Says("rows", "Hover it for how") }, { true, false },
        "Enable row tooltips off: the sticky window instead of a hover")
    H.same({ Says("sniper-add", "if you like, how many at most"), Says("sniper-add", "buys nothing") }, { true, false },
        "Every sniped item needs max units off: the number is the player's choice")
end)

-- FRV-596: "Show the FFM: buttons on the Auction House window" off: no text sends the player to a button that is not there
H.test("tour anchors: with the FFM: buttons hidden the tour passes them and names the keys and commands instead", function()
    local FM, env = Scene({ scan = false })
    OpenAH(env)
    local function Text(id) return ViewAt(FM, id).text end
    H.eq(Text("open-table"):find("click FFM: table", 1, true) ~= nil, true, "shown: the button is named")
    FM.GetSettings().ahButtons = false
    FM.UpdateAHButton()
    H.eq(ViewAt(FM, "ah-buttons").step ~= "ah-buttons", true, "the step about the buttons is passed")
    for _, id in ipairs({ "open-table", "sniper-open" }) do
        local view = ViewAt(FM, id)
        H.same({ view.step, view.anchor }, { id, nil }, id .. ": floats")
        H.eq(view.text:find("FFM: ", 1, true), nil, id .. ": " .. view.text)
        H.eq(view.text:find("press ", 1, true) ~= nil or view.text:find("type /ffm", 1, true) ~= nil, true, id .. ": how to open it")
    end
    H.eq(Text("first-scan"):find("FFM: scan", 1, true), nil, "the automatic scan's text: " .. Text("first-scan"))
    FM.GetSettings().autoDeepScan = false
    H.eq(Text("first-scan"):find("Type /ffm scan", 1, true) ~= nil, true, "no automatic scan: the command")
    FM.GetSettings().ahButtons = true
    H.eq(Text("first-scan"):find("Click FFM: scan", 1, true) ~= nil, true, "shown again: the button")
end)

H.test("tour anchors: the sniper's add step names tabs whose rows Shift+click snipes; Buy's steps fit an empty plan (FRV-495)", function()
    local FM, env = Scene({ ah = true, page = "buy", plan = "empty" })
    H.eq(FM.TourWorld().page, "buy", "(on Buying, as the tour leaves it)")
    local view = ViewAt(FM, "buy-list")
    H.same({ view.anchor, view.text:find("empty until Picks has one", 1, true) ~= nil }, { "table.buyList", true },
        "a plan without a pick: how to fill the list")
    view = ViewAt(FM, "buy-listings")
    H.same({ view.anchor, (view.text:find("LMB on a row once the list has one", 1, true)) }, { "table.buyPanel", 1 },
        "its listings")
    local snipes = {}
    for _, id in ipairs(FM.GuideClick("row.snipe").tabs) do snipes[id] = true end
    snipes.picks = FM.GuideClick("pick.snipe") ~= nil -- a pick's has its own entry (FRV-626)
    H.eq(snipes.buy, nil, "(Shift+click on a Buy row links it)")
    local step, named = FM.TourStep("sniper-add"), 0
    for _, text in ipairs({ step.text, step.variants[1].text }) do
        for id in text:gmatch("{tab:(%w+)}") do
            H.eq(snipes[id], true, "sniper-add: Shift+click snipes on " .. id)
            named = named + 1
        end
    end
    H.eq(named, 6, "three tabs named in each text")
    NoErrors(env, "the Buy tab with an empty plan")
end)

---------------------------------------------------------------- the walk

H.test("tour anchors: a walk through the whole tour on the built windows shows every step in order, none skipped", function()
    local FM, env = Load()
    local tour = FM.Tour()
    FM.TourStart(tour)
    -- what the player does for a step that ends by itself, or for the window the tour waits for
    local function Act(what)
        if what == "ah" then
            OpenAH(env)
        elseif what == "snapshot" then
            SaveScan(FM, env)
            PlanTwoPicks(FM, env) -- the plan the walk goes on with
        elseif what == "table" then
            UI.Fire(env.ForeverMarketAHTableButton, "OnClick") -- FFM: table
        elseif what == "snipe" then
            UI.Fire(env.ForeverMarketAHButton, "OnClick") -- FFM: snipe
        else
            error("nothing to do for " .. tostring(what))
        end
        env.Settle()
    end
    local shown = {}
    for _ = 1, 100 do
        local w = FM.TourWorld()
        local view = FM.TourView(tour, w)
        if tour.state ~= "active" then break end
        local step = FM.TourStep(tour.step)
        H.eq(view ~= nil, true, tour.step .. ": the tour shows it or says what it waits for")
        if view.show then
            if shown[#shown] ~= view.step then shown[#shown + 1] = view.step end
            H.eq(view.anchor, step.anchor, view.step .. ": at its anchor")
            if step.advance == "next" then
                FM.TourNext(tour, w) -- Next
            elseif step.ok then
                FM.TourOk(tour) -- OK: it hides and waits for its window
            else
                Act(step.advance)
            end
        elseif view.selectTab then
            FM.OpenTable(view.selectTab) -- as the driver selects a step's tab
            env.Settle()
        elseif view.waitsFor then
            Act(view.waitsFor)
        else
            H.eq(view.idle, true, tour.step .. ": waits for the marketplace's computing")
            env.Settle()
        end
    end
    NoErrors(env, "the walk")
    -- buy-go waits for the Auction House, which is open by then: passed, its bubble never up
    local ids = {}
    for _, step in ipairs(FM.TOUR_STEPS) do
        H.eq(tour.seen[step.id], true, step.id .. ": seen, not skipped")
        if step.id ~= "buy-go" then ids[#ids + 1] = step.id end
    end
    H.same(shown, ids, "the steps shown, in their order")
    H.eq(tour.state, "done", "the tour ends done")
    H.same({ FM.TourWorld().ah, FM.TourWorld().snipe, FM.TourWorld().picks }, { true, true, 2 },
        "(at the AH, the sniper window open, a plan with two picks)")
end)

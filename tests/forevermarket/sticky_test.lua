-- ForeverMarket ui/StickyTooltip.lua: when a sticky row tooltip (FRV-80) takes new content.
-- Rule: with "Lock plan after refresh" on (tablePicksLock, the default) a window updates only with a new plan (the
-- refresh button, a change of a Picks input: FM.trade.pickAt changes); automatic passes leave it as it is. Off, it
-- updates after every new pass (a new FM.trade). A pass still running (busy) updates nothing. A row no longer in
-- its tab keeps its last content and is marked gone. One window per item: Alt+click on it again brings the same
-- window to the front; a closed window is reused.
-- FRV-553: a window's All switch, off in every window Alt+click opens, asks FM.StickyContent for the full tooltip,
-- keeps its state through refreshes, and a second click shows the chosen sections again; Shift+Alt+click opens a
-- window with All on, or switches an open one of the row on with its lines built again; a reused window starts off.
-- The windows' frames are stubs here: what they look like, their position and Esc are the in-game test's.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/Calc.lua", "trade/Crafters.lua", "ui/Layers.lua", "ui/StickyTooltip.lua" }

local function Lines(text)
    return { { text = text, r = 1, g = 1, b = 1, wrap = false } }
end

-- The AddOn with a pass of the table's data; content = what the row's tooltip says now (nil: the row is gone); auto =
-- Auto-refresh (FRV-673), which decides when a pass runs and nothing about the window
local function Setup(auto)
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksLock = not auto
    env.clock = 1000
    local state = { content = Lines("v2") }
    FM.StickyContent = function() return state.content end
    FM.trade = { t = 1, pickAt = 900 }
    return FM, env, state
end

-- A new pass of the table's data: plan = true makes a new plan (Refresh), else the plan of the pass before stays
local function Pass(FM, env, plan, busy)
    env.clock = env.clock + 60
    local before = FM.trade
    FM.trade = { t = before.t + 1, pickAt = plan and env.clock or before.pickAt, busy = busy }
    FM.StickyRefresh()
end

-- FRV-154: an amount set for a pick changes its row within the plan shown (the plan's time stays)
H.test("sticky: an amount you set for a pick of the plan updates the window, Auto-refresh on or off", function()
    for _, auto in ipairs({ true, false }) do
        local FM, env, state = Setup(auto)
        local w = FM.StickyOpen("100", "picks", "Picks", Lines("v1"))
        FM.StickyRefresh()
        H.eq(w.lines[1].text, "v1", "the table drawn again without a change: unchanged")
        FM.trade.pickEdit = 1 -- FM.SetPickAmount counts the edit; the pass and the plan's time are the same
        FM.StickyRefresh()
        H.eq(w.lines[1].text, "v2", "after the edit: the pick's new content")
        state.content = Lines("v3")
        FM.StickyRefresh()
        H.eq(w.lines[1].text, "v2", "the same edit count again: unchanged")
        FM.trade.pickEdit = 2
        FM.StickyRefresh()
        H.eq(w.lines[1].text, "v3", "the next edit updates it again")
    end
end)

-- FRV-673: until 1.174 a pass with the plan held left the window; no pass runs by itself with Auto-refresh off now
H.test("sticky: every new pass updates the window, Auto-refresh on or off, a running one does not", function()
    for _, auto in ipairs({ true, false }) do
        local what = auto and "on: " or "off: "
        local FM, env, state = Setup(auto)
        local w = FM.StickyOpen("100", "latest", "Craft", Lines("v1"))
        H.eq(w.lines[1].text, "v1", what .. "the row's tooltip as it was clicked")
        Pass(FM, env, false, true)
        H.same({ w.lines[1].text, w.at }, { "v1", 1000 }, what .. "a pass still running: unchanged, as of the click")
        Pass(FM, env, false)
        H.same({ w.lines[1].text, w.at }, { "v2", 1120 }, what .. "the pass is done: updated")
        state.content = Lines("v3")
        FM.StickyRefresh()
        H.eq(w.lines[1].text, "v2", what .. "the table drawn again without new data: unchanged")
        Pass(FM, env, true)
        H.eq(w.lines[1].text, "v3", what .. "Refresh: the new content")
    end
end)

H.test("sticky: a row gone after a refresh keeps its last content and is marked gone, until it is back", function()
    local FM, env, state = Setup(true)
    local w = FM.StickyOpen("100", "picks", "Picks", Lines("v1"))
    state.content = nil
    Pass(FM, env, true)
    H.eq(w.lines[1].text, "v1", "the last content")
    H.eq(w.goneAt, 1060, "gone since this refresh")
    H.eq(w.at, 1000, "still as of the click")
    state.content = Lines("v4")
    Pass(FM, env, true)
    H.eq(w.lines[1].text, "v4", "a pick again: its new content")
    H.eq(w.goneAt, nil, "no longer gone")
end)

H.test("sticky: one window per item, several items at once, a closed window is reused", function()
    local FM = Setup(true)
    local a = FM.StickyOpen("100", "latest", "Craft", Lines("a"))
    local again = FM.StickyOpen("100", "flips", "Flip", Lines("other tab"))
    H.eq(again, a, "the same item: its window to the front")
    H.eq(a.lines[1].text, "a", "with its own content")
    local b = FM.StickyOpen("200", "latest", "Craft", Lines("b"))
    H.eq(b ~= a, true, "another item: a window of its own")
    H.eq(a:IsShown() and b:IsShown(), true, "both open")
    a:Hide() -- its X
    local c = FM.StickyOpen("100", "latest", "Craft", Lines("c"))
    H.eq(c, a, "the closed window is reused")
    H.eq(c.lines[1].text, "c", "with the new content")
end)

H.test("sticky: a Farm window follows the farm passes and the refresh", function()
    local FM, env, state = Setup(false)
    FM.farm = { rows = {} }
    local w = FM.StickyOpen("farm:42", "farm", "Farm", Lines("v1"))
    FM.StickyRefresh()
    H.eq(w.lines[1].text, "v1", "nothing new: unchanged")
    FM.farm.rows = {} -- a farm pass: the same table, new rows
    FM.StickyRefresh()
    H.eq(w.lines[1].text, "v2", "a farm pass: updated")
    state.content = Lines("v3")
    Pass(FM, env, true) -- Refresh
    H.eq(w.lines[1].text, "v3", "the refresh button: updated")
end)

H.test("sticky: a window out of sight with the whole UI (Alt+Z) is still the item's", function()
    local FM = Setup(true)
    local a = FM.StickyOpen("100", "latest", "Craft", Lines("a"))
    a.scripts.OnHide(a) -- the UI hidden: OnHide while the window is still shown
    H.eq(FM.StickyOpen("100", "latest", "Craft", Lines("again")), a, "no second window for the item")
end)

H.test("sticky: the All switch shows the full tooltip, survives refreshes; Shift+Alt+click opens or switches it on (FRV-553)", function()
    local FM, env = Setup(true)
    local asked = {}
    FM.StickyContent = function(_, _, full)
        asked[#asked + 1] = full and true or false
        return Lines(full and "full" or "short")
    end
    local w = FM.StickyOpen("100", "picks", "Picks", Lines("short"))
    H.eq(w.full, false, "the sticky click: All off")
    w.all.scripts.OnClick(w.all)
    H.same({ w.full, w.lines[1].text, asked[#asked] }, { true, "full", true }, "All on: the full tooltip asked for")
    Pass(FM, env, true)
    H.same({ w.lines[1].text, asked[#asked] }, { "full", true }, "a new plan: still the full tooltip")
    w.all.scripts.OnClick(w.all)
    H.same({ w.full, w.lines[1].text }, { false, "short" }, "a second click: the chosen sections again")
    -- Shift+Alt+click on the open window: All on, its lines built again
    local again = FM.StickyOpen("100", "picks", "Picks", Lines("full now"), true)
    H.eq(again, w, "the same window")
    H.same({ w.full, w.lines[1].text }, { true, "full now" }, "the open window switches to All")
    -- plain Alt+click on it: to the front as it is
    FM.StickyOpen("100", "picks", "Picks", Lines("short again"))
    H.same({ w.full, w.lines[1].text }, { true, "full now" }, "plain sticky click keeps its All")
    -- closed and reused by a plain Alt+click: All off; a new one by Shift+Alt+click: on
    w:Hide()
    local reused = FM.StickyOpen("200", "latest", "Craft", Lines("b"))
    H.eq(reused, w, "the closed window is reused")
    H.eq(reused.full, false, "a reused window starts with All off")
    local other = FM.StickyOpen("300", "latest", "Craft", Lines("c"), true)
    H.eq(other.full, true, "the full one: a new window with All on")
    -- its row gone: the click keeps the content and says so
    FM.StickyContent = function() return nil end
    reused.all.scripts.OnClick(reused.all)
    H.same({ reused.full, reused.lines[1].text, reused.goneAt ~= nil }, { true, "b", true }, "a gone row keeps its content")
end)

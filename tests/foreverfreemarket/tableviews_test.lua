-- ForeverFreeMarket ui/table/: the table works on a view (FRV-805), what exists once per list: its frame, tab, search texts,
-- places, rows and sizes. The window is built as the game builds it (every Lua file of the .toc on tests/lib/ui_stubs.lua),
-- a second view made next to it with T.CreateView.
-- Rules:
--   * two views show two tabs at once, each with its own rows, sort, search text, place, width and number of rows
--   * a draw, a refresh or a header click of one leaves the other's rows and place as they are
--   * a row's button knows its view: a click, its menu and its tooltip are those of the tab of its list, whatever the
--     marketplace shows
-- Where they sit and what they look like stays in-game QA.

local H = require("harness")
local UI = require("ui_stubs")

local ADDON = "addons/ForeverFreeMarket"
local ROW_H = 22

-- The AddOn as the game loads it, the marketplace open on Craft; the rows of Craft and Flip are the
-- test's (Rows)
local function Load()
    local FM, env = H.LoadAddon(ADDON, {})
    UI.Install(env)
    for line in io.lines(ADDON .. "/ForeverFreeMarket.toc") do
        local file = line:match("^([%w_\\]+%.lua)%s*$")
        if file then
            local chunk = assert(loadfile(ADDON .. "/" .. file:gsub("\\", "/")))
            setfenv(chunk, env)
            chunk("ForeverFreeMarket", FM)
        end
    end
    env.clock = FM.EPOCH + 400000 * 60
    env.FireEvent("ADDON_LOADED", "ForeverFreeMarket")
    env.FireEvent("PLAYER_LOGIN")
    env.clock = env.clock + 60 -- the first seconds after the login, in which background work waits, are over
    env.FlushTimers()
    FM.OpenTable("latest")
    env.FlushTimers()
    FM.GetSettings().tableNoOutliers = false
    FM.TableFilters("latest").profitable = false -- the rows have no numbers
    FM.TableMinProfit = function() return 0 end
    local source = { latest = {}, flips = {} }
    FM.CrafterSource = function(_, id) return source[id] or {} end
    FM.CrafterRow = function(row) return row end
    FM.FlipTabRows = function() return source.flips end
    FM.testSource = source
    return FM, env, FM.TableUI
end

-- A tab's rows from the test, 40 of them unless told otherwise, named "<prefix> 1", "<prefix> 2", ... (the item's saved
-- name: the search goes by it)
local FIRST_KEY = { latest = 1000, flips = 2000 }
local function Rows(FM, id, prefix, count)
    local rows = {}
    for i = 1, count or 40 do
        local key = tostring(FIRST_KEY[id] + i)
        FM.R().names[key] = prefix .. " " .. i
        rows[i] = { key = key, id = key, name = prefix .. " " .. i }
    end
    FM.testSource[id] = rows
end

local function Second(FM, env, T)
    local parent = env.CreateFrame("Frame", nil, env.UIParent)
    local v = T.CreateView(parent, "flips", { w = 700, rows = 10, top = -60 })
    FM.RefreshTable(v)
    return v, parent
end

local function Names(v)
    local out = {}
    for i, row in ipairs(v.rowsCache or {}) do out[i] = row.name end
    return table.concat(out, ",")
end

-- The first row's button of a view's list
local function FirstButton(v)
    return v.list.box.rows[1]
end

H.test("table views: two views show two tabs, each with its own frame, rows and sizes", function()
    local FM, env, T = Load()
    Rows(FM, "latest", "Craft", 5)
    Rows(FM, "flips", "Flip", 3)
    FM.RefreshTable()
    local market = T.view
    local v = Second(FM, env, T)
    H.eq(T.CurrentTab().id, "latest", "the marketplace's tab")
    H.eq(T.CurrentTab(v).id, "flips", "the other's")
    H.eq(#market.rowsCache, 5, "the marketplace's rows")
    H.eq(#v.rowsCache, 3, "the other's")
    H.eq(market.frame ~= v.frame and market.list.box ~= v.list.box, true, "a frame and a list each")
    H.eq(v.list.right, 700 - 14, "as wide as its view")
    H.eq(market.list.right, T.W - 14, "the marketplace's as its window")
    -- as many rows as its size says: the list from its top to its last row's line
    H.eq(market.list.top - market.list.bottom, market.rows * ROW_H, "the marketplace's list")
    H.eq(v.list.top - v.list.bottom, 10 * ROW_H, "the other's")
    H.eq(v.list.top, -60, "where it starts")
    H.eq(FM.TableShows(T.TAB_BY_ID.latest) and FM.TableShows(T.TAB_BY_ID.flips, v), true, "what each shows")
    H.eq(FM.TableShows(T.TAB_BY_ID.flips), false, "not the other's tab")
    H.eq(FM.TableTabShown() .. " " .. FM.TableTabShown(v), "latest flips", "by id")
end)

H.test("table views: new data draws both, a refresh or a header click of one leaves the other's rows and place", function()
    local FM, env, T = Load()
    Rows(FM, "latest", "Craft")
    Rows(FM, "flips", "Flip")
    FM.RefreshTable()
    local market, v = T.view, Second(FM, env, T)
    local kept, buttons = market.rowsCache, market.list.box.rows
    FM.RefreshTable(v)
    H.eq(market.rowsCache == kept, true, "the marketplace keeps its rows")
    H.eq(market.list.box.rows == buttons, true, "and is not drawn")
    -- new data (no view named): every view the player sees, one hidden keeps its rows (FRV-806)
    kept = v.rowsCache
    FM.RefreshTable()
    H.eq(v.rowsCache ~= kept and market.rowsCache ~= nil, true, "both drawn")
    kept = v.rowsCache
    v.frame:Hide()
    FM.RefreshTable()
    H.eq(v.rowsCache == kept, true, "hidden: not drawn")
    v.frame:Show()
    -- each its own place
    market.list.box.height, v.list.box.height = market.rows * ROW_H, 10 * ROW_H
    market.frame.scripts.OnMouseWheel(market.frame, -1)
    H.eq(market.list.box:GetDerivedScrollOffset(), 3 * ROW_H, "the wheel over the marketplace")
    H.eq(v.list.box:GetDerivedScrollOffset(), 0, "moves its list only")
    v.frame.scripts.OnMouseWheel(v.frame, -1)
    v.frame.scripts.OnMouseWheel(v.frame, -1)
    H.eq(v.list.box:GetDerivedScrollOffset(), 6 * ROW_H, "the wheel over the other")
    H.eq(market.list.box:GetDerivedScrollOffset(), 3 * ROW_H, "moves that one only")
    -- each its own sort: a click on the second view's header
    kept = market.rowsCache
    local function Sort(id)
        local out = {}
        for _, level in ipairs(T.SortState(T.TAB_BY_ID[id]).list) do
            for k, value in pairs(level) do out[#out + 1] = tostring(k) .. "=" .. tostring(value) end
        end
        table.sort(out)
        return table.concat(out, " ")
    end
    local craft, flip = Sort("latest"), Sort("flips")
    v.frame.headers[1].scripts.OnClick(v.frame.headers[1])
    H.eq(market.rowsCache == kept, true, "a header click of the other keeps the marketplace's rows")
    H.eq(Sort("latest"), craft, "and its sort")
    H.eq(Sort("flips") ~= flip, true, "the other's changed")
    H.eq(v.list.box:GetDerivedScrollOffset(), 0, "its own list from the first row")
    H.eq(market.list.box:GetDerivedScrollOffset(), 3 * ROW_H, "the marketplace where it was")
end)

H.test("table views: each has its own search text", function()
    local FM, env, T = Load()
    Rows(FM, "latest", "Craft")
    Rows(FM, "flips", "Flip")
    local market, v = T.view, Second(FM, env, T)
    v.search.flips = "flip 7"
    market.search.latest = "craft 12"
    FM.RefreshTable(v)
    FM.RefreshTable()
    H.eq(Names(v), "Flip 7", "the other's")
    H.eq(Names(market), "Craft 12", "the marketplace's")
    -- the same tab in both: the text is the view's, not the tab's
    v.tab = "latest"
    FM.RefreshTable(v)
    H.eq(#v.rowsCache, 40, "the same tab without a text there")
    H.eq(#FM.TableRowsOf("latest"), 1, "FM.TableRowsOf means the marketplace's")
    H.eq(#FM.TableRowsOf("latest", nil, v), 40, "or the view named")
end)

H.test("table views: a row's click, menu and tooltip are those of its own list's tab", function()
    local FM, env, T = Load()
    Rows(FM, "latest", "Craft")
    Rows(FM, "flips", "Flip")
    FM.RefreshTable()
    local market, v = T.view, Second(FM, env, T)
    local own, other = FirstButton(market), FirstButton(v)
    H.eq(T.ViewOf(own) == market and T.ViewOf(other) == v, true, "each button knows its view")
    H.eq(T.ViewOf({}) == market, true, "the marketplace's where none is known")
    -- what a click runs is asked with the tab of the row's list
    local asked = {}
    local action = FM.RowClickAction
    FM.RowClickAction = function(click, row, tab)
        asked[#asked + 1] = tab and tab.id or "none"
        return action(click, row, tab)
    end
    FM.TableRowClick(other, "LeftButton")
    FM.TableRowClick(own, "LeftButton")
    H.eq(table.concat(asked, " "), "flips latest", "the clicks")
    -- the tooltip: every hint asked about the row's tab, with Shift held (FRV-948)
    asked = {}
    env.IsShiftKeyDown = function() return true end
    T.ShowRowTooltip(other)
    H.eq(#asked > 0, true, "the hints ask what a click does")
    for _, id in ipairs(asked) do H.eq(id, "flips", "the tooltip of the other's row") end
end)

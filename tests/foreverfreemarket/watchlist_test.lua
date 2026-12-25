-- ForeverFreeMarket ui/Watch.lua, ui/table/*.lua: the Watchlist (FRV-146; a tab until 1.88, a list of the Items tab since
-- FRV-328) and the price watch's way in from every tab (FRV-145).
-- Rules:
--   * Items' dropdown shows it (no tab of its own: its old id "watch" opens Items with it) and it lists every watch of
--     this realm and faction, one row each, also of an item you ignored; met watches first, whatever the columns sort
--     by; the search box narrows it as on the other tabs
--   * its entry in the dropdown counts the watches and the met ones ("Watchlist (3)", "Watchlist (3, 1 met)"), the
--     Favorites entry the favorites that are not ignored; the
--     footer says how many are watched and met and how to add one; the status line when the prices were checked and
--     from where
--   * the row menu of every tab has "Watch item price..." after Snipe, "Edit price watch..." for an item with a watch,
--     and both open the item's dialog; a watched item's name has the eye on every tab
-- How the tab and its dialog look in the client is the in-game test's job.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/Picks.lua", "trade/Watch.lua", "ui/Watch.lua", "ui/Database.lua", H.MARKET_TABLE }
local LEATHER, CLOTH, HAT = "4234", "2592", "4239"

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|A.-|a", "[eye]"))
end

-- Three watches: Heavy Leather met, Wool Cloth 17 % above its price, the Comfortable Hat paused and ignored
local function Setup()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 400000 * 60
    local r = FM.R()
    r.names[LEATHER], r.names[CLOTH], r.names[HAT] = "Heavy Leather", "Wool Cloth", "Comfortable Hat"
    FM.WatchLoadingDone()
    env.clock = env.clock + 10
    FM.WatchSave(LEATHER, { d = 250 }, env.clock)
    FM.WatchSave(CLOTH, { d = 90 }, env.clock)
    FM.WatchSave(HAT, { u = 10800 }, env.clock)
    FM.WatchSearched(LEATHER, { { 210, 38 } }, env.clock)
    FM.WatchSearched(CLOTH, { { 105, 400 } }, env.clock)
    FM.WatchSetPaused(HAT, true)
    -- the hat is ignored (trade/Sources.lua's FM.IsExcluded, not loaded here)
    FM.IsExcluded = function(key) return key == HAT end
    FM.ExcludedCount = function() return 1 end
    FM.IsFavorite = function() return false end
    FM.SetFavorite = function() end
    FM.trade = {}
    return FM, env
end

local function Keys(rows)
    local keys = {}
    for i, row in ipairs(rows) do keys[i] = row.key end
    return keys
end

H.test("watchlist: a list of Items, one row per watch, met first, ignored items too", function()
    local FM = Setup()
    local ids = {}
    for i, t in ipairs(FM.TableTabs) do ids[i] = t.id end
    H.eq(table.concat(ids, " "):find("watch", 1, true), nil, "no tab of its own")
    H.same({ FM.TableTabOf("watch") }, { "database", "watch" }, "its id opens Items with it")
    H.same(Keys(FM.TableRowsOf("watch")), { LEATHER, HAT, CLOTH }, "the met one, then by name; the ignored hat stays")
    -- sorted by the item backwards: the met one stays first
    FM.TableSortOf("watch").list = { { col = 1, desc = true } }
    H.same(Keys(FM.TableRowsOf("watch")), { LEATHER, CLOTH, HAT }, "met first whatever the sort")
    H.same(Keys(FM.TableRowsOf("watch", "wool")), { CLOTH }, "the search box narrows it")
    H.same(Keys(FM.TableRowsOf("favs", "")), {}, "no favorite rows from it")
end)

H.test("watchlist: its cells, its entry in Items' dropdown, footer and status line", function()
    local FM, env = Setup()
    local rows = FM.TableRowsOf("watch", "")
    local cells = {}
    for i, col in ipairs(FM.WATCH_COLUMNS) do cells[i] = Plain(col.text(rows[1])) end
    H.same({ cells[2], cells[3], cells[6] }, { "drops to 2s 50c", "2s 10c (38)", "met " .. os.date("%H:%M", env.clock) },
        "Watch, Cheapest now with the units at or under X, State")
    H.eq(rows[1].met, true, "met")
    H.eq(Plain(FM.WATCH_COLUMNS[6].text(rows[2])), "paused", "a paused watch")
    H.eq(Plain(FM.WATCH_COLUMNS[6].text(rows[3])), "17% above", "how far from its condition")
    H.eq(FM.ItemsListLabel("watch"), "Watchlist (3, 1 met)", "the entry counts the watches and the met ones")
    FM.WatchRemove(LEATHER)
    H.eq(FM.ItemsListLabel("watch"), "Watchlist (2)", "none met: the watches alone")
    -- Favorites counts the favorites that are not ignored: an ignored one is listed under Ignored only (review round 1
    -- of PR 127)
    FM.GetSettings().favorites = { [LEATHER] = true, [CLOTH] = true, [HAT] = true }
    H.eq(FM.ItemsListLabel("favs"), "Favorites (2)", "the ignored hat left out")
    H.eq(FM.ItemsListLabel("all"), "All items", "All items has no count")
    H.eq(Plain(FM.TableFooterText(2, "watch")),
        "2 watched  ·  0 met  ·  hold Shift over a button, box or dropdown for its tip",
        "the footer")
    H.eq(Plain(FM.WatchStatusText()), "checked just now (search)", "the status line")
    env.clock = env.clock + 50 * 60
    FM.R().last = { t = env.clock - 50 * 60, fp = {}, source = "api" }
    FM.WatchCheckSnapshot(env.clock)
    H.eq(Plain(FM.WatchStatusText()), "checked 50 min ago (feed)", "feed data and its age")
    for key in pairs(FM.R().watchlist) do FM.WatchRemove(key) end
    H.eq(FM.WatchEmptyText():find("right-click a row in any tab > Watch item price...", 1, true) ~= nil, true, "how to add the first")
end)

-- FRV-432: the Battle.net feed is the maintainer's own; a player without its AddOn (ForeverFreeMarket_DataFeed) reads the texts
-- without the feed, a player with it as before. FM.FeedInstalled asks the client for the AddOn scan/Feed.lua names. The
-- status line is short (FRV-673: Auto-refresh stands right of it), its tooltip says what checks the watches
H.test("watchlist: the texts name the feed only while its AddOn is installed", function()
    local files = {}
    for i, file in ipairs(FILES) do files[i] = file end
    table.insert(files, 4, "scan/Feed.lua")
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files)
    FM.InitializeSavedData()
    local asked = {}
    local installed = false
    env.C_AddOns.DoesAddOnExist = function(name)
        asked[#asked + 1] = name
        return installed
    end
    H.eq(Plain(FM.WatchStatusText()), "not checked yet", "no check yet")
    H.eq(FM.IfFeed("with the feed", "without it"), "without it", "without the feed")
    H.eq(asked[#asked], "ForeverFreeMarket_DataFeed", "asked for the feed's AddOn")
    installed = true
    H.eq(FM.IfFeed("with the feed", "without it"), "with the feed", "with the feed: as before")
    env.C_AddOns.DoesAddOnExist = nil
    H.eq(FM.FeedInstalled(), false, "a client without the call: not installed")
    -- the status line's tooltip (ui/table/Frame.lua) asks it
    local source = assert(io.open("addons/ForeverFreeMarket/ui/table/Frame.lua", "r")):read("*a")
    H.eq(source:find('FM.IfFeed("a deep scan, the feed (/reload reads it again) or a search.", "a deep scan or a search.")', 1, true) ~= nil,
        true, "the tooltip's two texts")
end)

-- The labels of a row's right-click menu (the menu stubbed as hidepick_test.lua does)
local function Menu(FM, env, row)
    local entries = {}
    env.MenuUtil = { CreateContextMenu = function(owner, generate)
        local root = { CreateTitle = function() end }
        function root:CreateButton(label, fn)
            local e = { label = label, fn = fn }
            function e:SetEnabled() end
            function e:SetTooltip() end
            entries[#entries + 1] = e
            return e
        end
        generate(owner, root)
    end }
    env.IsShiftKeyDown = function() return false end
    env.IsAltKeyDown = function() return false end
    env.IsControlKeyDown = function() return false end
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    FM.ShowPriceGraph = function() end
    FM.TrackTarget = function() return nil end
    FM.TableRowClick({ row = row }, "RightButton")
    return entries
end

H.test("watchlist: the row menu of every tab opens the price watch, Edit for a watched item", function()
    local FM, env = Setup()
    local opened = {}
    FM.WatchOpen = function(key) opened[#opened + 1] = key end
    FM.TableSelectTab("favs")
    local labels = {}
    for _, e in ipairs(Menu(FM, env, { key = "2589" })) do labels[#labels + 1] = e.label end
    -- FRV-383: the watch closes the first group, Add to Favorites and Ignore follow in the next
    H.eq(table.concat(labels, "|"):find("Watch item price...|Add to Favorites|Ignore this item", 1, true) ~= nil, true,
        "the watch, then Add to Favorites and Ignore: " .. table.concat(labels, "|"))
    for _, e in ipairs(Menu(FM, env, { key = "2589" })) do
        if e.label == "Watch item price..." then e.fn() end
    end
    FM.TableSelectTab("watch")
    local edit
    for _, e in ipairs(Menu(FM, env, FM.TableRowsOf("watch", "")[1])) do
        if e.label == "Edit price watch..." then edit = e end
    end
    H.eq(edit ~= nil, true, "a watched item: Edit price watch...")
    edit.fn()
    H.same(opened, { "2589", LEATHER }, "each opens its item's dialog")
end)

H.test("watchlist: a watched item's name has the eye on every tab", function()
    local FM = Setup()
    H.eq(Plain(FM.TableNameMarks({ key = LEATHER })):find("[eye]", 1, true) ~= nil, true, "the name cell's marks")
    H.eq(Plain(FM.TableNameMarks({ key = "2589" })):find("[eye]", 1, true), nil, "not on another item")
    H.eq(FM.WatchMark(CLOTH), " |A:socialqueuing-icon-eye:13:13|a", "Blizzard's eye atlas")
end)

-- Review round 1 of PR 116: the dialog's line under its title names the cheapest unit of others now, the usual price
-- and the range of the last 3 days (both of FM.PriceRange3d's prices)
H.test("watchlist: the price watch dialog's line names cheapest now, usual and the 3 days' range", function()
    local FM = Setup()
    FM.UsualPrice = function() return 280 end
    FM.PriceRange3d = function() return 205, 310, 12 end
    FM.R().last = { t = FM.Now() - 600, fp = {}, source = "rep" }
    FM.live = { [LEATHER] = { t = FM.Now(), ladder = { { 210, 38 } }, qty = 38 } } -- a full search of this session
    H.eq(Plain(FM.WatchInfoText(LEATHER, FM.Now())), "Cheapest now 2s 10c  ·  usual 2s 80c  ·  3 days 2s 05c to 3s 10c",
        "the search of this session, newer than the snapshot; the usual price; the range")
    FM.UsualPrice = function() return nil end
    FM.PriceRange3d = function() return nil end
    H.eq(Plain(FM.WatchInfoText("2589", FM.Now())), "Cheapest now none listed", "none listed in the snapshot, no history")
end)

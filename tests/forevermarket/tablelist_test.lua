-- ForeverMarket ui/table/List.lua, the empty states of ui/table/Render.lua, the status line's age color of
-- ui/table/Layout.lua and the tab tooltips of ui/table/Tabs.lua (FRV-27).
-- Rules:
--   * the rows are one element each, a row and a section heading one row high; a pick and its steps line under it are
--     one element two rows high (they never part), a steps line alone is its pick's element too
--   * the footer's range is the elements more than half in view
--   * each tab keeps its place: after new rows the list starts at the row it showed first, as far into it as before
--     (never past its end), while that row is still listed; else at the same height; at the top without a place, and
--     a list at its top stays at its top (FRV-360)
--   * a sort (a header click) and a filter change start the tab at its first row; another tab keeps its place (FRV-360)
--   * a row frame the list lets go ends an Amount input being typed in without applying its number (review round 1 of
--     PR 142: new rows let every frame go)
--   * a tab with no rows says why, one reason in this order: a search that matched nothing, filters that hid every row
--     (named), no recipe known on Craft and Learn (ForeverArtisan's data missing, or no profession window opened on this
--     character), the Picks summary line's reason; the Items lists how to add their first item
--   * the latest snapshot's age is white under 2 hours, yellow from 2 hours, red from 8 hours
--   * every tab button has a tooltip that says what the tab is; the Items tab's names the list its dropdown shows
-- Where the list sits, how it scrolls and that the bar shows only when the rows do not fit is the in-game test's job:
-- the stubs cannot build a scroll box.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "trade/Sources.lua", "trade/Places.lua",
    "trade/Calc.lua", "trade/Listings.lua", "trade/Picks.lua", "trade/SkillUpData.lua", "trade/SkillUp.lua",
    "trade/Watch.lua", "ui/Watch.lua", "ui/Database.lua", H.MARKET_TABLE }

local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- The table with Craft rows: one earns 5s a craft, one loses, one has no known profit
local function Load()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    FM.IsExcluded = function() return false end
    FM.IsFavorite = function() return false end
    FM.GetSettings().tableNoOutliers = false
    local function Craft(key, profit)
        local cost = 1000
        return { key = key, craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, spell = 7, skillNow = 100,
            learned = true }, learned = true, sell = cost + (profit or 0), usual = 10000, cost = cost, profit = profit,
            p1g = profit and profit / cost * 10000 or nil, qty = 50, own = 0, sold12 = 10,
            parts = { { key = "900", n = 1, unit = cost, src = "ah" } } }
    end
    FM.trade = { crafts = { Craft("700", 500), Craft("701", -300), Craft("702", nil) } }
    return FM, env
end

---------------------------------------------------------------- the list's elements

H.test("list: a pick and its steps line are one element two rows high, a row and a section one row", function()
    local FM = Load()
    local ROW = FM.TableUI.ROW_H
    local a, b, c = { key = "1" }, { key = "2" }, { key = "3" }
    local elements = FM.TableListElements({ { section = "good" }, a, { stepsOf = a }, b, c, { stepsOf = c } })
    local seen = {}
    for _, e in ipairs(elements) do
        seen[#seen + 1] = table.concat({ e.index, e.top, e.h, e.section or e.row.key, e.steps and "steps" or "-" }, " ")
    end
    H.same(seen, {
        "1 0 " .. ROW .. " good -",
        "2 " .. ROW .. " " .. 2 * ROW .. " 1 steps", -- the pick with its steps: one element
        "3 " .. 3 * ROW .. " " .. ROW .. " 2 -",
        "4 " .. 4 * ROW .. " " .. 2 * ROW .. " 3 steps",
    }, "four elements, each where the one before ends")
    elements = FM.TableListElements({ { stepsOf = b } })
    H.same({ #elements, elements[1].row, elements[1].steps, elements[1].h }, { 1, b, true, 2 * ROW },
        "a steps line without its pick before it: the pick's element")
    H.eq(#FM.TableListElements({}), 0, "no rows: no elements")
end)

H.test("list: the footer's range is the elements more than half in view", function()
    local FM = Load()
    local ROW = FM.TableUI.ROW_H
    local rows = {}
    for i = 1, 10 do rows[i] = { key = tostring(i) } end
    local elements = FM.TableListElements(rows)
    H.same({ FM.TableListRange(elements, 0, 5 * ROW) }, { 1, 5 }, "at the top: the first five")
    H.same({ FM.TableListRange(elements, ROW / 2, 5 * ROW) }, { 2, 5 }, "half of the first and of the sixth: neither")
    H.same({ FM.TableListRange(elements, ROW / 2 - 1, 5 * ROW) }, { 1, 5 }, "a pixel more of the first: it counts")
    H.same({ FM.TableListRange(elements, ROW / 2 + 1, 5 * ROW) }, { 2, 6 }, "a pixel more of the sixth: it counts")
    H.same({ FM.TableListRange(elements, 8 * ROW, 5 * ROW) }, { 9, 10 }, "the end: the last two")
    H.same({ FM.TableListRange({}, 0, 5 * ROW) }, {}, "no elements: no range")
    -- a pick of two lines counts once more than one of them shows
    local a = { key = "a" }
    local picks = FM.TableListElements({ a, { stepsOf = a }, { key = "b" } })
    H.same({ FM.TableListRange(picks, ROW - 1, 2 * ROW) }, { 1, 2 }, "the pick's second line and a pixel: it counts")
    H.same({ FM.TableListRange(picks, ROW, 2 * ROW) }, { 2, 2 }, "only its second line: it does not")
end)

H.test("list: each tab keeps its place, at the row it showed first while it is listed, else at the same height", function()
    local FM = Load()
    local ROW = FM.TableUI.ROW_H
    local tab = FM.TableUI.TAB_BY_ID.latest
    local rows = {}
    for i = 1, 10 do rows[i] = { key = tostring(700 + i) } end
    local elements = FM.TableListElements(rows)
    H.eq(FM.TableListOffset(tab, elements, nil), 0, "no place yet: the top")
    H.eq(FM.TableListOffset(tab, elements, { id = "705", into = 7, offset = 30 }), 4 * ROW + 7, "the row and how far into it")
    -- new rows: two above it went away, so it is two rows higher up the list
    table.remove(rows, 1)
    table.remove(rows, 1)
    elements = FM.TableListElements(rows)
    H.eq(FM.TableListOffset(tab, elements, { id = "705", into = 7, offset = 4 * ROW + 7 }), 2 * ROW + 7, "it follows the row")
    H.eq(FM.TableListOffset(tab, elements, { id = "705", into = 99, offset = 4 * ROW }), 3 * ROW - 1, "never past the row's end")
    H.eq(FM.TableListOffset(tab, elements, { id = "701", into = 3, offset = 50 }), 50, "the row is gone: the same height")
    -- a section heading of Picks is found by its name
    local picks = FM.TableListElements({ { key = "1" }, { section = "good" }, { key = "2" } })
    H.eq(FM.TableListOffset(FM.TableUI.TAB_BY_ID.picks, picks, { id = "section:good", into = 0, offset = 2 * ROW }), ROW,
        "a section: by its name")
end)

H.test("list: a list at its top stays at its top when new rows put another row first (FRV-360)", function()
    local FM = Load()
    local tab = FM.TableUI.TAB_BY_ID.latest
    local rows = {}
    for i = 1, 10 do rows[i] = { key = tostring(700 + i) } end
    -- the row that was first is the fifth now (a new pass, a plan made again after a filter change)
    table.insert(rows, 1, table.remove(rows, 5))
    table.insert(rows, 5, table.remove(rows, 2))
    local elements = FM.TableListElements(rows)
    H.eq(FM.TableListOffset(tab, elements, { id = "701", into = 0, offset = 0 }), 0, "at the top: still at the top")
    H.eq(FM.TableListOffset(tab, elements, { id = "701", into = 3, offset = 3 }), 4 * FM.TableUI.ROW_H + 3,
        "scrolled a little: it follows its row as before (FRV-27)")
end)

H.test("list: a sort and a filter change start the tab at its first row; another tab keeps its place (FRV-360)", function()
    local FM = Load()
    local view = FM.TableUI.view
    local function Places()
        view.scroll.latest = { id = "705", into = 0, offset = 200 }
        view.scroll.learn = { id = "x", into = 0, offset = 300 }
        view.scroll.flips = { id = "y", into = 0, offset = 400 }
    end
    -- a header clicked on Craft: Craft's place gone, its sort by that column, the other tabs keep theirs
    view.tab = "latest"
    Places()
    FM.TableSortClick(3, false)
    H.eq(view.scroll.latest, nil, "the sorted tab: from its first row")
    H.eq(FM.TableSortOf("latest").list[1].col, 3, "sorted by the column clicked")
    H.eq(view.scroll.learn ~= nil and view.scroll.flips ~= nil, true, "the other tabs keep their places")
    -- Shift+click: a further level, from the first row too
    Places()
    FM.TableSortClick(2, true)
    H.eq(view.scroll.latest, nil, "a further sort level: from its first row")
    H.eq(#FM.TableSortOf("latest").list, 2, "two levels")
    -- a filter of the tab shown (its dialog, the filter row, Rarities)
    Places()
    FM.TableFiltersChanged("latest")
    H.eq(view.scroll.latest, nil, "a filter change: from its first row")
    H.eq(view.scroll.learn ~= nil, true, "another tab keeps its place")
    -- a filter set of another name than the tab shown (Items' Rarities while a list of Items shows): both forgotten
    Places()
    view.tab = "learn"
    FM.TableFiltersChanged("flips")
    H.eq(view.scroll.flips, nil, "the set's tab")
    H.eq(view.scroll.learn, nil, "the tab shown")
    H.eq(view.scroll.latest ~= nil, true, "a third tab keeps its place")
    -- a shared filter (the profession dropdown) names every tab it filters
    Places()
    FM.TableFromTop("latest", "learn", "picks")
    H.eq(view.scroll.latest == nil and view.scroll.learn == nil, true, "Craft and Learn from their first row")
    H.eq(view.scroll.flips ~= nil, true, "Flip keeps its place")
end)

H.test("list: a row frame let go ends the Amount input being typed in without applying the number", function()
    local FM = Load()
    local applied = 0
    FM.SetPickAmount = function() applied = applied + 1 return true end
    FM.AmountShown = function() return 20, "plan" end
    -- an editable pick: "1" against the shown 20 is a number to set, so only restore keeps it from being applied
    local pick = { key = "700", amountEdit = true }
    local amount = { editing = true, key = "700", pick = pick, text = "1", cleared = 0 }
    function amount:GetText() return self.text end
    function amount:SetText(text) self.text = text end
    function amount:SetCursorPosition() end
    function amount:SetTextColor() end
    function amount:HighlightText() end
    -- the input's focus scripts as the row builds them: focus lost applies unless restore is set
    function amount:ClearFocus()
        self.cleared = self.cleared + 1
        self.editing = nil
        FM.TableUI.AmountApply(self)
    end
    FM.TableListRelease({ amount = amount })
    H.eq(amount.cleared, 1, "its focus cleared")
    H.eq(applied, 0, "the half-typed number not applied")
    H.eq(amount.text, "20", "the plan's number back in it")
    FM.TableListRelease({ amount = amount })
    H.eq(amount.cleared, 1, "an input not typed in: nothing to end")
    FM.TableListRelease({})
end)

---------------------------------------------------------------- why a tab is empty

H.test("empty states: a search, the filters by name, recipes missing, the Picks summary and the Items lists", function()
    local FM, env = Load()
    H.eq(FM.TableEmptyText("latest", 1), nil, "rows: no text")
    -- a search that matches nothing
    H.eq(#FM.TableRowsOf("latest", "zzz"), 0, "nothing named zzz")
    H.eq(FM.TableEmptyText("latest"), "No match for \"zzz\".", "the search says so")
    -- filters that hid every row: named
    FM.TableRowsOf("latest", "")
    FM.GetSettings().tableMinProfit = 600
    H.eq(#FM.TableRowsOf("latest", ""), 0, "a minimum of 6s hides the 5s craft, Is profitable the others")
    local text = FM.TableEmptyText("latest")
    H.eq(text:find("^Everything here is hidden by your filters: ") ~= nil, true, "the filters say so: " .. text)
    H.eq(text:find("Is profitable", 1, true) ~= nil and text:find("Minimum profit", 1, true) ~= nil, true,
        "each filter that hid a row named: " .. text)
    -- the filters and a search: the search first, it matched nothing of what the filters left
    FM.TableRowsOf("latest", "Recipe")
    H.eq(FM.TableEmptyText("latest"), "Everything here is hidden by your filters: Minimum profit, Is profitable.",
        "a search that matched rows the filters hid: the filters")
    FM.GetSettings().tableMinProfit = 0
    FM.TableRowsOf("latest", "")
    -- no recipes: ForeverArtisan's data missing, then no profession window opened on this character
    FM.trade = { crafts = {}, learn = {} }
    FM.TableRowsOf("latest", "")
    H.eq(FM.RecipesMissing(), "artisan", "no ForeverArtisan data")
    H.eq(FM.TableEmptyText("latest"):find("ForeverArtisan has no profession data", 1, true) ~= nil, true, "Craft says so")
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Bankalt-TestRealm-1"] = { skill = 100, recipes = { ["Recipe 700"] = {} } } } }
    H.eq(FM.RecipesMissing(), "window", "another character's data only")
    FM.TableRowsOf("learn", "")
    H.eq(FM.TableEmptyText("learn"):find("open each profession window once", 1, true) ~= nil, true, "Learn says so")
    env.ForeverArtisanLeatherworkingDB.chars["Tester-TestRealm-1"] = { skill = 100, recipes = { ["Recipe 700"] = {} } }
    H.eq(FM.RecipesMissing(), nil, "this character's recipes are known")
    H.eq(FM.TableEmptyText("latest"), "Nothing here right now.", "nothing to say then")
    -- Picks: its summary line's reason
    FM.trade.picks = { list = {} }
    FM.TableRowsOf("picks", "")
    H.eq(FM.TableEmptyText("picks"), "No pick fits these parameters now: hover the line above for why.", "Picks points at its line")
    -- the lists of Items: how to add the first item
    H.eq(FM.TableEmptyText("watch"), "No items on your Watchlist yet: right-click a row in any tab > Watch item price..., or /fm watch <item>.",
        "an empty Watchlist")
    H.eq(FM.TableEmptyText("favs"), "No items in your Favorites yet: right-click a row in any tab > Favorize this item.",
        "no Favorites")
    H.eq(FM.TableEmptyText("ignored"), "No items on your Ignored list yet: right-click a row in any tab > Ignore this item.",
        "nothing ignored")
end)

-- FRV-421: without Questie no mob gets a level, so the Farm tab cannot fill from your kills; it says what it needs
H.test("empty states: Farm without Questie names the AddOn it needs, never your kills", function()
    local FM = Load()
    FM.farm = { questie = false }
    local text = FM.TableEmptyText("farm")
    H.eq(text, "Farm needs the Questie AddOn: it brings the mobs' levels, drops and places. Install and enable Questie to see farming spots.",
        "names Questie")
    H.eq(text:find("kills", 1, true), nil, "no promise of your kills")
    H.eq(FM.TableFooterText(2, "farm"):find("mobs need Questie", 1, true) ~= nil, true, "the footer says it under skin rows")
    FM.farm = { questie = true }
    H.eq(FM.TableEmptyText("farm"), "Nothing here right now.", "with Questie: the usual text")
    H.eq(FM.TableFooterText(2, "farm"):find("Questie", 1, true), nil, "with Questie: the footer as before")
end)

---------------------------------------------------------------- the status line and the tab tooltips

H.test("status line: the snapshot's age is white under 2 hours, yellow from 2, red from 8", function()
    local FM, env = Load()
    local WHITE, YELLOW, RED = FM.TableUI.WHITE, FM.TableUI.YELLOW, FM.TableUI.RED
    H.eq(FM.TableSnapshotColor(0), WHITE, "just now")
    H.eq(FM.TableSnapshotColor(2 * 3600 - 1), WHITE, "a second under 2 hours")
    H.eq(FM.TableSnapshotColor(2 * 3600), YELLOW, "2 hours")
    H.eq(FM.TableSnapshotColor(8 * 3600 - 1), YELLOW, "a second under 8 hours")
    H.eq(FM.TableSnapshotColor(8 * 3600), RED, "8 hours")
    FM.R().last = { t = env.clock - 3 * 3600, fp = {} }
    local text = FM.TableStatusText()
    H.eq(text:find(YELLOW .. "3h", 1, true) ~= nil, true, "the age in the title bar in its color: " .. text)
    H.eq(Plain(text), "Latest snapshot 3h ago", "the words as before")
end)

H.test("tab tooltips: every tab says what it is; Items names the list its dropdown shows", function()
    local FM, env = Load()
    for _, tab in ipairs(FM.TableUI.TABS) do
        if tab.id ~= "database" and tab.id ~= "auctions" then
            local lines = FM.TableTabTipLines(tab.id)
            H.eq(type(lines) == "table" and #lines > 0, true, tab.id .. ": its tooltip's lines")
        end
    end
    H.eq(type(FM.AuctionsTabTip), "nil", "Auctions' own tooltip comes with ui/Auctions.lua (not loaded here)")
    local lines = {}
    env.GameTooltip = { SetOwner = function() end, Show = function() end,
        AddLine = function(_, text) lines[#lines + 1] = text end }
    FM.DatabaseTabTip({})
    H.eq(lines[1], "Items", "its name first")
    local count = #lines
    FM.SetTableItemsList("watch")
    lines = {}
    FM.DatabaseTabTip({})
    H.eq(#lines, count + 1, "the Watchlist shown: one more line")
    H.eq(lines[#lines]:find("^Watchlist: your price watches") ~= nil, true, "what the Watchlist is")
end)

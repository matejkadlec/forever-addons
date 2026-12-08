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
--     character), on Picks why its plan has no pick (FRV-417, FRV-402: no recipes read, too few scans, the budget,
--     Crafting diversity, else the general line); the Items lists how to add their first item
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
    -- Picks: why its plan has no pick (FRV-417); with scans over 12 hours and no reason to name, the general line
    FM.ScanCover = function() return 12, 720, 120 end
    FM.trade.picks = {}
    FM.TableRowsOf("picks", "")
    H.eq(FM.TableEmptyText("picks"), "No pick fits these parameters now.", "Picks: the general line")
    FM.trade.pickLeft = { { key = "700", why = "you list it yourself" } }
    H.eq(FM.TableEmptyText("picks"), "No pick fits these parameters now: hover the line above for why.",
        "a pick left the plan: the line above names it, so the text points at it")
    -- the lists of Items: how to add the first item
    H.eq(FM.TableEmptyText("watch"), "No items on your Watchlist yet: right-click a row in any tab > Watch item price..., or /fm watch <item>.",
        "an empty Watchlist")
    H.eq(FM.TableEmptyText("favs"), "No items in your Favorites yet: right-click a row in any tab > Favorize this item.",
        "no Favorites")
    H.eq(FM.TableEmptyText("ignored"), "No items on your Ignored list yet: right-click a row in any tab > Ignore this item.",
        "nothing ignored")
end)

-- FRV-417, FRV-402: a plan without any pick says why in the empty list, the first reason that applies: no recipes read
-- (what Craft says), too few scans for sales rates (how many over what time), the budget (your gold and Invest),
-- Crafting diversity; else the general line. It points at the summary line only when the line's tooltip says more
H.test("empty states: a plan without picks says why: no recipes, too few scans, the budget, Crafting diversity", function()
    local FM, env = Load()
    env.clock = FM.EPOCH + 100000 * 60
    -- the scans saved, minutes before now: deep scans ("r", the feed's too) and Auctionator's ("b", no sales rates)
    local function Scans(list)
        local r = FM.R()
        r.scans = {}
        for _, s in ipairs(list) do r.scans[#r.scans + 1] = s[1] .. FM.Enc(100000 - s[2]) .. "," .. (s[3] or "fm") .. ",1,1" end
    end
    FM.trade = { crafts = {}, picks = {}, pickPlan = 0, pickGold = 50, pickBudget = 45, pickShort = "budget",
        pickFunds = { mode = "pct", pct = 90, budget = 45, gold = 50 } }
    FM.TableRowsOf("picks", "")
    Scans({ { "r", 0 } })
    -- 1. a character whose recipes are not read: what Craft says
    H.eq(FM.RecipesMissing(), "artisan", "no ForeverArtisan data")
    FM.TableRowsOf("latest", "")
    H.eq(FM.TableEmptyText("picks"), FM.TableEmptyText("latest"), "Picks says what Craft says")
    H.eq(FM.TableEmptyText("picks"), "No recipes: ForeverArtisan has no profession data. Check that it is installed and enabled.",
        "ForeverArtisan's data missing")
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Bankalt-TestRealm-1"] = { skill = 100, recipes = { ["Recipe 700"] = {} } } } }
    H.eq(FM.TableEmptyText("picks"), FM.RECIPES_MISSING_TEXT.window, "no profession window opened on this character")
    env.ForeverArtisanLeatherworkingDB.chars["Tester-TestRealm-1"] = { skill = 100, recipes = { ["Recipe 700"] = {} } }
    -- 2. one scan saved: sales rates need more, with how many there are and over what time
    H.eq(FM.TableEmptyText("picks"),
        "Too few scans yet: 1 scan so far; sales rates need scans over about 2 hours. Picks fill in as more scans come in.", "one scan")
    Scans({ { "r", 40 }, { "r", 0 } })
    H.eq(FM.TableEmptyText("picks"),
        "Too few scans yet: 2 scans over 40 minutes; sales rates need scans over about 2 hours. Picks fill in as more scans come in.",
        "two scans 40 minutes apart")
    -- a feed import counts, Auctionator's scans do not; an interval over 8 hours does not count, nor a scan of 4 days ago
    Scans({ { "r", 4 * 1440 }, { "r", 700 }, { "r", 100, "api" }, { "b", 50 }, { "r", 30 }, { "r", 0 } })
    H.same({ FM.ScanCover() }, { 4, 100, 120 }, "4 scans of the last 3 days; 70 + 30 minutes count")
    H.eq(FM.TableEmptyText("picks"):find("4 scans over 1 hour 40 minutes;", 1, true) ~= nil, true, FM.TableEmptyText("picks"))
    Scans({})
    H.eq(FM.TableEmptyText("picks"):find("^Too few scans yet: no scan in the last 3 days;") ~= nil, true, FM.TableEmptyText("picks"))
    -- 3. scans over 2 hours and 50 copper: the budget, with your gold and the Invest setting
    Scans({ { "r", 120 }, { "r", 60 }, { "r", 0 } })
    H.same({ FM.ScanCover() }, { 3, 120, 120 }, "2 hours covered")
    H.eq(Plain(FM.TableEmptyText("picks")),
        "The budget is too small for any pick. Budget: 90% of your gold = 45c; your gold: 50c. Raise Invest in the row above, or come back with more gold.",
        "the budget")
    -- 4. Crafting diversity kept every good craft out (FRV-402)
    FM.trade.pickShort = "diversity"
    H.eq(FM.TableEmptyText("picks"), "No pick fits these parameters now: Crafting diversity is full (hover the line above for why).",
        "Crafting diversity")
    -- every good candidate is no pick after all: the tooltip says where to read why
    FM.trade.pickShort = "earn"
    H.eq(FM.TableEmptyText("picks"), "No pick fits these parameters now: hover the line above for why.", "earn: the line's tooltip")
    -- no reason to name: the general line, not pointing at a tooltip without a reason
    FM.trade.pickShort = "none"
    H.eq(FM.TableEmptyText("picks"), "No pick fits these parameters now.", "the general line")
end)

-- FRV-418: Picks shown with a held plan that has no pick plans again once the numbers are of a newer snapshot than the
-- plan; a plan with a pick, a plan of this snapshot and a pass that runs do not
H.test("empty states: Picks shown with a held plan without picks of an older snapshot plans once (FRV-418)", function()
    local FM = Load()
    local planned = 0
    FM.PlanPicks = function() planned = planned + 1 end
    FM.trade = { t = 2000, picks = {}, pickPlan = 0, pickT = 1000 }
    H.eq(FM.TableEnsurePlan("picks"), true, "an empty plan of an older snapshot: a new plan")
    H.eq(planned, 1, "asked for once")
    FM.trade.pickT = 2000
    H.eq(FM.TableEnsurePlan("picks"), false, "planned for this snapshot already: shown as it is")
    FM.trade.pickT = 1000
    FM.trade.picks = { { key = "700" } }
    H.eq(FM.TableEnsurePlan("picks"), false, "a plan with a pick is held")
    FM.trade.picks, FM.trade.busy = {}, true
    H.eq(FM.TableEnsurePlan("picks"), false, "not while a pass runs")
    FM.trade.busy = nil
    H.eq(FM.TableEnsurePlan("latest"), false, "Craft shown: nothing")
    H.eq(planned, 1, "nothing else asked for")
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

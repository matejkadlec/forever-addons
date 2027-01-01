-- ForeverFreeMarket ui/table/List.lua, the empty states of ui/table/Render.lua, the status line's age color of
-- ui/table/Layout.lua and the tab tooltips of ui/table/Tabs.lua (FRV-27).
-- Rules:
--   * the rows are one element each, a row and a section heading one row high; a pick and its steps line under it are
--     one element two rows high (they never part), a steps line alone is its pick's element too
--   * new rows of the same shape (as many elements, the same of them two rows high) go into the elements there are, which
--     keep their places; any other shape changes nothing and makes a new list (FRV-1219)
--   * the cells are placed again only when a column's place, width, side or kind changed (FRV-1219)
--   * the footer's range is the elements more than half in view
--   * each tab keeps its place: after new rows the list starts at the row it showed first, as far into it as before
--     (never past its end), while that row is still listed; else at the same height; at the top without a place, and
--     a list at its top stays at its top (FRV-360)
--   * a sort (a header click) and a filter change start the tab at its first row; another tab keeps its place (FRV-360)
--   * a row frame the list lets go ends an Amount input being typed in without applying its number (review round 1 of
--     PR 142: new rows let every frame go)
--   * a tab with no rows says why, one reason in this order: a search that matched nothing, filters that hid every row
--     (named), no recipe known on Craft and Learn (FRV-420: ForeverArtisan's profession modules missing, none of the seven
--     professions it reads, or no profession window opened on this character, the seven named), Learn while no trainer
--     was seen (FRV-424: open trainers and vendors once), Flip while the data is short of what a flip needs (FRV-419: the
--     scans and days there are against the rule's constants) or no vendor was seen, on Picks why its plan has no pick
--     (FRV-417, FRV-402: no recipes read, too few scans, the budget, Crafting diversity, else the general line); the
--     Items lists how to add their first item
--   * before the first snapshot every tab but Upgrades, Auctions and Sell says what to do (FRV-415): one deep scan of the
--     AH, by itself when it opens or by "FFM: scan" and /ffm scan, after the server's 15 minutes when they still run, at
--     the AH the scan's state or its wait; then the tab's own text that needs no snapshot; the footer says it in short
--   * the latest snapshot's age is white under 2 hours, yellow from 2 hours, red from 8 hours
--   * every tab button has a tooltip that says what the tab is; the Items tab's names the list its dropdown shows
-- Where the list sits, how it scrolls and that the bar shows only when the rows do not fit is the in-game test's job:
-- the stubs cannot build a scroll box.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "trade/sources/", "trade/Places.lua",
    "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/SkillUpData.lua", "trade/SkillUp.lua",
    "trade/Watch.lua", "ui/Watch.lua", "ui/Database.lua", H.MARKET_TABLE }

local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- The table with Craft rows: one earns 5s a craft, one loses, one has no known profit
local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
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

-- FRV-1335: a search for an item a filter hides names the filter
H.test("empty list: a search that finds only what a filter hides says which filter, else No match for", function()
    local FM = Load()
    local r = FM.R()
    r.names["700"], r.names["701"], r.names["702"] = "Soul Pouch", "Soul Bag", "Linen Cloak"
    local filters = FM.TableFilters("latest")
    filters.skillUp, filters.profitable = 0, true
    local function Search(text)
        return #FM.TableRowsOf("latest", text), FM.TableEmptyText("latest")
    end
    local n, text = Search("soul bag")
    H.same({ n, text }, { 0, "Hidden by your filters: Soul Bag (Profitable)." }, "hidden by one filter")
    n = Search("soul")
    H.eq(n, 1, "one found: the list shows it")
    n, text = Search("nothing like it")
    H.same({ n, text:find("Hidden by", 1, true), text:find("No match for", 1, true) ~= nil }, { 0, nil, true }, "found nowhere")
end)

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

H.test("list: new rows of the same shape go into the elements there are, another shape changes none (FRV-1219)", function()
    local FM = Load()
    local ROW = FM.TableUI.ROW_H
    local function Rows(...)
        local rows = {}
        for _, what in ipairs({ ... }) do
            local name, kind = what:match("^(%a+)(.*)$")
            if kind == "=" then
                rows[#rows + 1] = { section = name, sectionText = name .. " text" }
            else
                rows[#rows + 1] = { key = name }
                if kind == "+" then rows[#rows + 1] = { stepsOf = rows[#rows] } end
            end
        end
        return rows
    end
    local function Shown(elements)
        local out = {}
        for i, e in ipairs(elements) do
            out[i] = table.concat({ e.index, e.top, e.h, e.section or e.row.key, e.text or "-", e.steps and "steps" or "-" }, " ")
        end
        return out
    end
    local elements, tall = FM.TableListElements(Rows("good=", "a+", "b", "c+"))
    H.eq(tall, true, "a pick with its steps: not one height for all")
    H.eq(select(2, FM.TableListElements(Rows("a", "b"))), false, "rows of one line: one height")
    local first = { unpack(elements) }
    local other = Rows("poor=", "x+", "y", "z+")
    H.eq(FM.TableListKeep(elements, other), true, "the same shape: kept")
    H.same(Shown(elements), Shown((FM.TableListElements(other))), "as a new list would have them")
    for i, e in ipairs(elements) do H.eq(e, first[i], "the same element " .. i .. ", which its row frame holds") end
    H.eq(elements[3].top, 3 * ROW, "at its place")
    -- a section and a row are one row high each: they may change places
    H.eq(FM.TableListKeep(elements, Rows("q", "a+", "good=", "c+")), true, "a section for a row: kept")
    H.same({ elements[1].section, elements[1].text, elements[3].row }, {}, "nothing of the one before is left")
    local before = Shown(elements)
    for name, rows in pairs({ longer = Rows("q", "a+", "b", "c+", "d"), shorter = Rows("q", "a+", "b"), none = {},
        higher = Rows("q+", "a+", "b", "c+"), moved = Rows("q", "a", "b+", "c+") }) do
        H.eq(FM.TableListKeep(elements, rows), false, name .. ": a new list")
        H.same(Shown(elements), before, name .. ": the elements as they were")
    end
    H.eq(FM.TableListKeep({}, {}), true, "none again")
end)

H.test("list: the cells are placed again only when a column's place, width, side or kind changed (FRV-1219)", function()
    local FM = Load()
    local function Columns(change, value)
        local cols = { { x = 0, width = 100, align = "LEFT" }, { x = 100, width = 60, align = "RIGHT", status = true }, false }
        if change then cols[2][change] = value end
        return cols
    end
    H.eq(FM.TableSameColumns(nil, Columns()), false, "never placed")
    H.eq(FM.TableSameColumns(Columns(), Columns()), true, "the same columns")
    for change, value in pairs({ x = 90, width = 70, align = "LEFT", status = false, edit = true }) do
        H.eq(FM.TableSameColumns(Columns(), Columns(change, value)), false, "another " .. change)
    end
    local shown = Columns()
    shown[3] = { x = 160, width = 10, align = "RIGHT" }
    H.eq(FM.TableSameColumns(Columns(), shown), false, "one more column")
    H.eq(FM.TableSameColumns(shown, Columns()), false, "one less")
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

-- The Amount's input of a row as the row builds it (FRV-626): its focus gone ends the edit, only Enter (apply) sets
local function AmountBox(FM)
    local amount = { text = "", cleared = 0, shown = false }
    function amount:GetText() return self.text end
    function amount:SetText(text) self.text = text end
    function amount:SetShown(on) self.shown = on and true or false end
    function amount:Show() self.shown = true end
    function amount:Hide() self.shown = false end
    function amount:SetFocus() self.editing = true end
    function amount:ClearFocus()
        self.cleared = self.cleared + 1
        self.editing = nil
        FM.TableUI.AmountApply(self)
    end
    function amount:Enter() self.apply = true self:ClearFocus() end
    return amount
end

H.test("list: a click on a pick's Amount opens the input with its number; Enter sets, anything else cancels (FRV-626)", function()
    local FM = Load()
    local set = {}
    FM.SetPickAmount = function(key, n) set[#set + 1] = { key, n } return true end
    local pick = { key = "700", kind = "craft", amountEdit = true, amount = 20 }
    local amount = AmountBox(FM)
    H.eq(FM.TableUI.AmountOpen(amount, { key = "701", kind = "stock", amount = 4 }), false, "a Stock pick's is no input")
    H.eq(FM.TableUI.AmountOpen(amount, pick), true, "opened")
    H.same({ amount.shown, amount.editing, amount.text }, { true, true, "20" }, "in its place, the number in it")
    amount.text = "5"
    amount:ClearFocus() -- Escape, or a click elsewhere
    H.same({ #set, amount.shown }, { 0, false }, "cancelled: nothing set, the number is text again")
    FM.TableUI.AmountOpen(amount, pick)
    H.eq(amount.text, "20", "its number again, not the one dropped")
    amount.text = "5"
    amount:Enter()
    H.same({ set, amount.shown }, { { { "700", 5 } }, false }, "Enter sets it")
    FM.TableUI.AmountOpen(amount, pick)
    amount:Enter()
    H.eq(#set, 1, "Enter on the number it has: nothing to set")
    FM.TableUI.AmountOpen(amount, pick)
    amount.text = "x"
    amount:Enter()
    H.eq(#set, 1, "no number: nothing to set")
    -- emptied on a pick whose amount you set: the plan's number back
    pick.amountSet, pick.amountWant = true, 20
    FM.TableUI.AmountOpen(amount, pick)
    amount.text = ""
    amount:Enter()
    H.same(set[2], { "700" }, "emptied: the plan's number back")
end)

H.test("list: a row frame let go ends the Amount input being typed in without applying the number", function()
    local FM = Load()
    local applied = 0
    FM.SetPickAmount = function() applied = applied + 1 return true end
    local amount = AmountBox(FM)
    FM.TableUI.AmountOpen(amount, { key = "700", kind = "craft", amountEdit = true, amount = 20 })
    amount.text = "1"
    FM.TableListRelease({ amount = amount })
    H.same({ amount.cleared, amount.shown }, { 1, false }, "its focus cleared, the input gone")
    H.eq(applied, 0, "the half-typed number not applied")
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
    local s = FM.GetSettings()
    s.tableMinCraftPctOn, s.tableMinCraftAmountOn, s.tableMinCraftAmount = false, true, 600
    H.eq(#FM.TableRowsOf("latest", ""), 0, "a minimum of 6s hides the 5s craft, Profitable the others")
    local text = FM.TableEmptyText("latest")
    H.eq(text:find("^Everything here is hidden by your filters: ") ~= nil, true, "the filters say so: " .. text)
    H.eq(text:find("Profitable", 1, true) ~= nil and text:find("Min. Craft profit (Settings)", 1, true) ~= nil, true,
        "each filter that hid a row named: " .. text)
    -- the filters and a search: the search first, it matched nothing of what the filters left
    FM.TableRowsOf("latest", "Recipe")
    H.eq(FM.TableEmptyText("latest"), "Everything here is hidden by your filters: Min. Craft profit (Settings), Profitable.",
        "a search that matched rows the filters hid: the filters")
    s.tableMinCraftPctOn, s.tableMinCraftAmountOn = true, false
    FM.TableRowsOf("latest", "")
    -- no recipes (FRV-420): ForeverArtisan's profession modules missing, no entry of this character yet, none of the
    -- eight professions it reads (Mining since FRV-537), a profession with a skill whose window was never opened
    FM.trade = { crafts = {}, learn = {} }
    FM.TableRowsOf("latest", "")
    H.eq(FM.RecipesMissing(), "artisan", "no profession module of ForeverArtisan loaded")
    H.eq(FM.TableEmptyText("latest"):find("^No recipes: none of ForeverArtisan's profession modules is loaded%.") ~= nil, true,
        "Craft says so")
    H.eq(FM.TableEmptyText("latest"):find("ForeverArtisan_<Profession>", 1, true) ~= nil, true, "it names the modules' folders")
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Bankalt-TestRealm-1"] = { skill = 100, recipes = { ["Recipe 700"] = {} } } } }
    H.eq(FM.RecipesMissing(), "window", "another character's data only: no entry of this one yet")
    FM.TableRowsOf("learn", "")
    H.eq(FM.TableEmptyText("learn"), "No recipes known on this character yet. Forever Free Market reads Alchemy, Blacksmithing, "
        .. "Cooking, Engineering, First Aid, Leatherworking, Mining and Tailoring: open the window of each one you have once, "
        .. "so ForeverArtisan reads its recipes.", "Learn says so, with the eight professions")
    -- ForeverArtisan's entries of this character (made at login) with no skill in any of the eight: nothing to open
    env.ForeverArtisanLeatherworkingDB.chars["Tester-TestRealm-1"] = { recipes = {} }
    env.ForeverArtisanTailoringDB = { chars = { ["Tester-TestRealm-1"] = { recipes = {} } } }
    H.eq(FM.RecipesMissing(), "none", "none of the eight professions")
    H.eq(FM.TableEmptyText("latest"), "No recipes: this character has none of the professions Forever Free Market reads "
        .. "(Alchemy, Blacksmithing, Cooking, Engineering, First Aid, Leatherworking, Mining and Tailoring). Open the window of "
        .. "each other profession it has once: what it can craft there counts too.", "Craft says what can still be done (FRV-638)")
    FM.R().windowCrafts = { Tester = { ["Camp Chair"] = { id = 1229517 } } }
    H.eq(FM.RecipesMissing(), nil, "a craft its Skinning window listed: there are recipes")
    FM.R().windowCrafts = nil
    -- ForeverArtisan's account record names Tailoring for this character: its window is what is missing
    env.UnitGUID = function() return "Player-1-0000000A" end
    env.ForeverArtisanSettings = { account = { chars = { ["Tester--0000000A"] = { name = "Tester", trades = { tailoring = 75 } } } } }
    H.eq(FM.RecipesMissing(), "window", "the account record knows the profession")
    env.ForeverArtisanSettings = { account = { chars = { ["Tester--0000000A"] = { name = "Tester", trades = { enchanting = 75 } } } } }
    H.eq(FM.RecipesMissing(), "none", "a profession that is not read: still none")
    -- a skill and an empty recipe list (the window never opened): the window's text, not "Nothing here right now."
    env.ForeverArtisanTailoringDB.chars["Tester-TestRealm-1"] = { skill = 75, recipes = {} }
    H.eq(FM.RecipesMissing(), "window", "a profession with a skill and no recipe read")
    H.eq(FM.TableEmptyText("latest"), FM.RECIPES_MISSING_TEXT.window, "Craft says to open its window")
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
    H.eq(FM.TableEmptyText("watch"), "No items on your Watchlist yet: right-click a row in any tab > Watch item price..., or /ffm watch <item>.",
        "an empty Watchlist")
    H.eq(FM.TableEmptyText("favs"), "No items in your Favorites yet: right-click a row in any tab > Add to Favorites.",
        "no Favorites")
    H.eq(FM.TableEmptyText("ignored"), "No items on your Ignored list yet: right-click a row in any tab > Ignore this item.",
        "nothing ignored")
end)

-- FRV-415: before the first snapshot every tab's list says what to do: one deep scan of the AH first, by itself when the
-- AH opens (never "click" then) or by "FFM: scan" and /ffm scan, after the server's 15 minutes when they still run; at the AH the scan's state or its wait in FM.DeepScanRefusal's words. A
-- tab's own text that needs no snapshot follows (an empty list's first item, Craft's and Learn's "No recipes")
H.test("empty states: before the first snapshot every tab says what to do, at the AH the scan's state (FRV-415)", function()
    local FM = Load()
    FM.trade = { empty = true }
    local s = FM.GetSettings()
    H.eq(s.autoDeepScan and s.rescanWhileOpen and true or false, true, "the defaults: the automatic scan and its repeat on")
    local HEAD = "Forever Free Market needs one deep scan of the Auction House first. "
    local AWAY = HEAD .. "It starts by itself when you open the Auction House and again every 15 minutes while it stays open. "
        .. "It takes a few seconds: keep the Auction House open until it is saved."
    -- away from the AH, nothing saved: no tab is blank (Items without any price: trade/Database.lua's list is empty)
    local itemRows = {}
    FM.DatabaseRows = function() return itemRows end
    for _, id in ipairs({ "picks", "flips", "farm" }) do
        FM.TableRowsOf(id, "")
        H.eq(FM.TableEmptyText(id), AWAY, id .. ": what to do")
    end
    H.eq(FM.TableEmptyText("database"), AWAY, "Items: what to do")
    H.eq(FM.TableEmptyText("latest"), AWAY .. "\n\n" .. FM.RECIPES_MISSING_TEXT.artisan, "Craft: and its recipes")
    H.eq(FM.TableEmptyText("learn"), AWAY .. "\n\n" .. FM.RECIPES_MISSING_TEXT.artisan, "Learn: and its recipes")
    H.eq(FM.TableEmptyText("watch"), AWAY .. "\n\nNo items on your Watchlist yet: right-click a row in any tab > Watch item price..., or /ffm watch <item>.",
        "the Watchlist: and how to add its first item")
    H.eq(FM.TableEmptyText("favs"), AWAY .. "\n\nNo items in your Favorites yet: right-click a row in any tab > Add to Favorites.",
        "Favorites")
    H.eq(FM.TableEmptyText("ignored"), AWAY .. "\n\nNo items on your Ignored list yet: right-click a row in any tab > Ignore this item.",
        "Ignored")
    H.eq(FM.TableEmptyText("farm", 3), nil, "rows: no text")
    H.eq(FM.TableEmptyText("sell"):find(HEAD, 1, true), nil, "Sell keeps its own words: what you hold needs no snapshot")
    itemRows[1] = { key = "700" }
    H.eq(FM.TableEmptyText("database"), "Every item is hidden by Rarities or Level.",
        "Items with prices from another source: its own words (its search, its filters)")
    itemRows[1] = nil
    H.eq(FM.TableFirstScanText(true), "No deep scan yet: it starts by itself when you open the Auction House.",
        "the footer in short, no \"click\"")
    -- a scan stopped by closing the AH: the server's 15 minutes still run
    FM.DeepScanNextIn = function() return "14:20" end
    H.eq(FM.TableEmptyText("flips"):find(HEAD .. "The server allows the next one in 14:20, then it starts by itself when you open the Auction House.", 1, true) ~= nil,
        true, FM.TableEmptyText("flips"))
    H.eq(FM.TableFirstScanText(true), "No deep scan yet: the server allows the next one in 14:20.", "the footer")
    -- the automatic scan off: "FFM: scan" and /ffm scan
    s.autoDeepScan = false
    H.eq(FM.TableEmptyText("flips"):find("; then click \"FFM: scan\" at the Auction House or type /ffm scan there.", 1, true) ~= nil,
        true, FM.TableEmptyText("flips"))
    FM.DeepScanNextIn = function() return nil end
    H.eq(FM.TableEmptyText("flips"):find(HEAD .. "At the Auction House, click \"FFM: scan\" or type /ffm scan. It takes a few seconds", 1, true) ~= nil,
        true, FM.TableEmptyText("flips"))
    H.eq(FM.TableFirstScanText(true), "No deep scan yet: at the Auction House, click \"FFM: scan\" or type /ffm scan.", "the footer")
    -- the "FFM:" buttons hidden (FRV-596): only the command
    FM.GetSettings().ahButtons = false
    H.eq(FM.TableFirstScanText(true), "No deep scan yet: at the Auction House, type /ffm scan.", "the footer without the button")
    H.eq(FM.TableEmptyText("flips"):find("FFM: scan", 1, true), nil, "nor does the tab name it")
    FM.GetSettings().ahButtons = true
    -- at the AH: the scan's state or its wait, as FM.DeepScanRefusal words them (scan/DeepScan.lua)
    s.autoDeepScan = true
    FM.ahOpen = true
    local refusal, kind
    FM.DeepScanRefusal = function() return refusal, kind end
    refusal, kind = "A deep scan is already running: reading the list, 42%.", "running"
    H.eq(FM.TableEmptyText("picks"), HEAD .. refusal .. " Keep the Auction House open until it is saved.", "the running scan")
    H.eq(FM.TableFirstScanText(true), "Deep scan running: keep the Auction House open until it is saved.", "the footer")
    refusal, kind = "The server allows a deep scan every 15 minutes, next one in 12:40.", "window"
    FM.DeepScanNextIn = function() return "12:40" end
    H.eq(FM.TableEmptyText("picks"), HEAD .. refusal .. " It starts by itself then while the Auction House stays open.",
        "the wait with its time left")
    H.eq(FM.TableFirstScanText(true), "No deep scan yet: the next one in 12:40, it starts by itself then.", "the footer")
    s.rescanWhileOpen = false
    H.eq(FM.TableEmptyText("picks"), HEAD .. refusal .. " Then click \"FFM: scan\" or type /ffm scan.", "no repeat: the button then")
    refusal, kind = nil, nil
    FM.DeepScanNextIn = function() return nil end
    H.eq(FM.TableEmptyText("picks"), HEAD .. "Click \"FFM: scan\" or type /ffm scan. It takes a few seconds: keep the Auction House open until it is saved.",
        "nothing running and nothing to wait for: the button")
    -- the first snapshot: every tab's own text again (an empty Flip: what a flip waits for, FRV-419)
    FM.ahOpen = false
    FM.trade = { crafts = {} }
    FM.TableRowsOf("flips", "")
    H.eq(FM.TableEmptyText("flips"):find(HEAD, 1, true), nil, "after the first snapshot: no first scan's text")
    H.eq(FM.TableEmptyText("flips"):find("^Flips wait for more scans%.") ~= nil, true, "Flip's own text")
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
    H.eq(FM.TableEmptyText("picks"), FM.RECIPES_MISSING_TEXT.artisan, "ForeverArtisan's profession modules missing")
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Bankalt-TestRealm-1"] = { skill = 100, recipes = { ["Recipe 700"] = {} } } } }
    H.eq(FM.TableEmptyText("picks"), FM.RECIPES_MISSING_TEXT.window, "no profession window opened on this character")
    env.ForeverArtisanLeatherworkingDB.chars["Tester-TestRealm-1"] = { skill = 100, recipes = { ["Recipe 700"] = {} } }
    -- 2. one scan saved: sales rates need more, with how many there are and over what time
    H.eq(FM.TableEmptyText("picks"),
        "Too few scans yet: 1 scan so far; sales rates need scans over about 2 hours, each at most 8 hours after the one before. Picks fill in as more scans come in.", "one scan")
    Scans({ { "r", 40 }, { "r", 0 } })
    H.eq(FM.TableEmptyText("picks"),
        "Too few scans yet: 2 scans over 40 minutes; sales rates need scans over about 2 hours, each at most 8 hours after the one before. Picks fill in as more scans come in.",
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

-- FRV-721: no view makes a plan. Picks without one says what does, a plan without picks keeps its reason
H.test("empty states: Picks without a plan names what makes one, a plan without picks stays", function()
    local FM = Load()
    local planned = 0
    FM.RequestPass = function() planned = planned + 1 end
    FM.trade = { t = 2000 }
    FM.GetSettings().tablePicksLock = true
    H.eq(FM.TableEmptyText("picks"), "No plan yet. Press Refresh to make one.", "Auto-refresh off")
    FM.GetSettings().tablePicksLock = false
    H.eq(FM.TableEmptyText("picks"), "No plan yet. Press Refresh to make one, or wait for an Auto-refresh trigger.", "on, the default triggers")
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do FM.GetSettings()[trigger.key] = trigger.id == "scan" end
    H.eq(FM.TableEmptyText("picks"), "No plan yet. Press Refresh to make one, or wait for a deep scan.", "on, one trigger")
    FM.GetSettings().tableAutoBuy = true
    H.eq(FM.TableEmptyText("picks"), "No plan yet. Press Refresh to make one, or wait for a deep scan or a purchase.", "two")
    FM.GetSettings().tableAutoCraft = true
    H.eq(FM.TableEmptyText("picks"), "No plan yet. Press Refresh to make one, or wait for an Auto-refresh trigger.", "more")
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do FM.GetSettings()[trigger.key] = false end
    H.eq(FM.TableEmptyText("picks"), "No plan yet. Press Refresh to make one.", "on without a trigger")
    FM.SavedPlanOutdated = function() return true end
    H.eq(FM.TableEmptyText("picks"), "No plan yet: the one you had was made by another version of Forever Free Market. Press Refresh to make one.",
        "after an update")
    FM.trade = { t = 2000, picks = {}, pickPlan = 0, pickT = 1000 }
    H.eq(FM.TableEmptyText("picks"):find("No plan yet", 1, true), nil, "an empty plan of an older snapshot: its own reason")
    H.eq(planned, 0, "nothing asked for")
end)

-- FRV-421, FRV-701: without Questie there is no map of where mobs stand, and no mob gets a level from your kills
H.test("empty states: Farm without Questie names the AddOn it needs; with it, what to change when no area is there", function()
    local FM = Load()
    local area = { area = true, id = "616:1", zoneId = 616, zone = "Mount Hyjal", place = "north", key = "1", gph = 100, centres = {}, mobs = {} }
    local herb = { node = "1618", uiMap = 1429, zone = "Elwynn Forest", mobName = "Peacebloom", key = "2447", gph = 50 }
    FM.farm = { questie = false }
    H.eq(FM.TableEmptyText("farm"), FM.FARM_NO_MAP, "names Questie")
    H.eq(FM.FARM_NO_MAP:find("Questie", 1, true) ~= nil, true, "in the text")
    FM.farm = { questie = false, rows = { herb } }
    local Line, farm = FM.TableUI.FlipStaleText, { farm = true, id = "farm" }
    H.eq(Line(farm):find(FM.FARM_NO_MAP, 1, true) ~= nil, true, "above the rows it still has")
    FM.farm = { questie = true, rows = {} }
    H.eq(FM.TableEmptyText("farm"), "No area for these levels. Widen Mob level or switch on Elites in Filters.", "with Questie: nothing in range")
    H.eq(Line(farm), nil, "no line above an empty list")
    FM.farm.early = true
    local unread = false
    FM.QuestieUnread = function() return unread end
    H.eq(FM.TableEmptyText("farm"):find("still reading its data", 1, true) ~= nil, true, "Questie not ready yet: no word of the filters")
    unread = true
    H.eq(FM.TableEmptyText("farm"), "Questie's data could not be read, so Farm has no areas. Update Questie and Forever Free Market.",
        "it never gets ready (FRV-908)")
    FM.farm = { questie = true, rows = { herb }, elites = true }
    H.eq(FM.TableEmptyText("farm"), "No area for these levels. Widen Mob level in Filters.", "Elites is on already")
    FM.farm = { questie = true, rows = { area }, kphOwn = false }
    H.eq(Line(farm):find("These are estimates. Kill and loot, and the rows learn your pace and your drops.", 1, true) ~= nil, true,
        "no pace of yours yet: the line above the list")
    FM.farm.kphOwn = true
    H.eq(Line(farm), nil, "with it: none")
end)

-- FRV-673: with Auto-refresh off the rows can be of an older scan than the newest one; their age line is theirs
H.test("flip age line: the age of the scan the rows are of, not of a newer one (FRV-673)", function()
    local FM, env = Load()
    local now = 1795000000
    env.clock = now
    local flips = FM.TableUI.TAB_BY_ID.flips
    FM.R().last = { t = now - 60 }
    FM.trade = { t = now - 4 * 3600, flips = {} }
    H.eq(FM.TableUI.FlipStaleText(flips):find("old (from " .. os.date("%H:%M", now - 4 * 3600) .. ")", 1, true) ~= nil, true,
        "rows of 4 hours ago")
    FM.trade.t = now - 60
    H.eq(FM.TableUI.FlipStaleText(flips), nil, "rows of the newest scan: no line")
end)

-- FRV-419: Flip without a row says what a flip waits for, with what the data has: the scans of the last 72 hours and
-- the time they cover (an AH flip: 24 records of the item, buyers from 2 hours of scans), the days of the 7 before today
-- with a scan (a Vendor flip: 3) and whether a vendor was seen. Enough data and a vendor: the usual text; rows, a
-- search and filters win as on every tab
H.test("empty states: Flip without rows says what a flip waits for and how much data there is (FRV-419)", function()
    local FM, env = Load()
    -- noon of a local day, as trade/calc/ counts days (from local midnight of 2020-01-01)
    local DAY0 = os.time({ year = 2020, month = 1, day = 1, hour = 0 })
    env.clock = DAY0 + 2500 * 86400 + 12 * 3600
    local NOW = math.floor((env.clock - FM.EPOCH) / 60) -- minutes since FM.EPOCH
    -- the scans saved, minutes before now
    local function Scans(list)
        local r = FM.R()
        r.scans = {}
        for _, ago in ipairs(list) do r.scans[#r.scans + 1] = "r" .. FM.Enc(NOW - ago) .. ",fm,1,1" end
    end
    local function Every(step, from, to)
        local list = {}
        for ago = from, to, -step do list[#list + 1] = ago end
        return list
    end
    FM.trade = { crafts = {}, flips = {} }
    FM.TableRowsOf("flips", "")
    -- one scan: what a flip waits for, how much is there, no vendor seen
    Scans({ 0 })
    H.eq(FM.TableEmptyText("flips"), "Flips wait for more scans. So far: 1 scan in the last 72 hours; no scan on the 7 days "
        .. "before today.\n\nAn AH flip needs the item's usual price, from 24 scans of it within 72 hours, and its buyers, from "
        .. "the sales seen over at least 2 hours of scans. A Vendor flip needs prices on 3 of the 7 days before today and a "
        .. "vendor you opened once (none yet). Flips fill in as more scans come in.", "one scan")
    -- the numbers come from the rule's constants
    FM.FLIP.MIN_RECORDS = 30
    H.eq(FM.TableEmptyText("flips"):find("from 30 scans of it within 72 hours", 1, true) ~= nil, true, "FLIP.MIN_RECORDS")
    FM.FLIP.MIN_RECORDS = 24
    -- a scan every 15 minutes for the last 14 hours: AH flips have their data, the days do not (yesterday from 22:00)
    Scans(Every(15, 840, 0))
    H.same({ FM.ScanCover() }, { 57, 840, 120 }, "57 scans covering 14 hours")
    H.eq(FM.ScanDays(), 1, "yesterday's evening")
    H.eq(FM.TableEmptyText("flips"):find("^No AH flip right now, and Vendor flips wait for more days of scans%. So far: 57 scans "
        .. "in the last 72 hours, covering 14 hours; scans on 1 of the 7 days before today%.") ~= nil, true, FM.TableEmptyText("flips"))
    -- a scan every hour of the last 5 days: enough for both; no vendor seen yet
    Scans(Every(60, 5 * 1440, 0))
    H.eq(FM.ScanDays(), 5, "5 days before today")
    H.eq(FM.TableEmptyText("flips"), "No flip right now. Vendor flips need vendors you opened once: Forever Free Market and "
        .. "ForeverArtisan remember what each vendor you open sells.", "only the vendors missing")
    -- a vendor seen (your own reading of a merchant): the usual text
    FM.R().vendorSeen = { ["2320"] = "10,1,Drac Roughcut,Tester," }
    H.eq(FM.TableEmptyText("flips"), "Nothing here right now.", "enough data and a vendor: as before")
    H.eq(FM.TableEmptyText("flips", 2), nil, "rows: no text")
    -- a search that matched nothing still wins
    FM.R().vendorSeen = nil
    Scans({ 0 })
    FM.TableRowsOf("flips", "zzz")
    H.eq(FM.TableEmptyText("flips"), "No match for \"zzz\".", "the search says so")
    -- a scan 9 days ago counts for neither; one of today counts for the 72 hours, not for the days before today
    Scans({ 9 * 1440, 60 })
    H.eq(FM.ScanDays(), 0, "9 days ago and today: no day of the 7 before today")
    -- FRV-487: the window is the 7 days before today (8 until 1.139): a scan 8 days ago is out of it, 7 days ago in it
    Scans({ 8 * 1440 })
    H.eq(FM.ScanDays(), 0, "8 days ago: out of the window")
    Scans({ 7 * 1440 })
    H.eq(FM.ScanDays(), 1, "7 days ago: in it")
    -- the tab button's tooltip names the same needs in one sentence
    local tip = FM.TableTabTipLines("flips")
    H.eq(tip[#tip], "They need data first: an AH flip the item's usual price from 24 scans of it within 72 hours and its "
        .. "buyers; a Vendor flip prices on 3 of the 7 days before today and a vendor you opened once.", "the tooltip")
end)

-- FRV-424: Learn while no trainer was seen says that a trainer's or vendor's recipes show once you opened them, and the
-- patterns on the AH after a scan (naming ForeverArtisan_Contacts while it is not loaded); a trainer of the seven
-- professions seen: as before (a class trainer, which Trade Contacts keep too, is none: review round 1 of PR 174)
H.test("empty states: Learn without a trainer seen says to open trainers and vendors once (FRV-424)", function()
    local FM, env = Load()
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 100, recipes = { ["Recipe 700"] = {} } } } }
    FM.trade = { crafts = {}, learn = {} }
    FM.TableRowsOf("learn", "")
    H.eq(FM.TableEmptyText("learn"), "Nothing to learn yet: a trainer's recipes show here after you opened that trainer once, "
        .. "a vendor's patterns after you opened that vendor (ForeverArtisan_Contacts remembers both: install or enable it), "
        .. "and patterns on the AH after a scan.", "Trade Contacts not loaded")
    env.ForeverArtisanContactsDB = { entries = {} }
    local TEXT = "Nothing to learn yet: a trainer's recipes show here after you opened that trainer once, a vendor's patterns "
        .. "after you opened that vendor (ForeverArtisan remembers both), and patterns on the AH after a scan."
    H.eq(FM.TableEmptyText("learn"), TEXT, "Trade Contacts without a visit")
    env.ForeverArtisanContactsDB.entries.v1 = { kind = "vendor", name = "Drac Roughcut", items = {} }
    H.eq(FM.TableEmptyText("learn"), TEXT, "a vendor seen is no trainer")
    H.same(FM.VisitsKnown(), { contacts = true, trainers = false, vendors = true }, "what the visits know")
    -- before the first snapshot: after the first scan's text
    FM.trade = { empty = true }
    H.eq(FM.TableEmptyText("learn"):find("\n\n" .. TEXT, 1, true) ~= nil, true, "and before the first snapshot")
    FM.trade = { crafts = {}, learn = {} }
    -- a class trainer (Trade Contacts keep it as kind "trainer" too) and an Enchanting trainer teach none of the seven
    env.ForeverArtisanContactsDB.entries.c1 = { kind = "trainer", name = "Class Trainer", skills = {
        { name = "Fireball", levelReq = 12, status = "available" } } }
    env.ForeverArtisanContactsDB.entries.e1 = { kind = "trainer", name = "Enchanter", skills = {
        { name = "Enchant Bracer - Minor Health", skillReq = "Enchanting 1", status = "available" } } }
    H.eq(FM.TableEmptyText("learn"), TEXT, "a class or Enchanting trainer: still the text")
    -- a trainer of a profession that is read: as before
    env.ForeverArtisanContactsDB.entries.t1 = { kind = "trainer", name = "Trainer Tom", skills = {
        { name = "Learn Cheap", skillReq = "Leatherworking 100", priceCopper = 500, status = "available" } } }
    H.eq(FM.TableEmptyText("learn"), "Nothing here right now.", "a trainer seen: the usual text")
    H.eq(FM.TableEmptyText("latest"), "Nothing here right now.", "Craft keeps its text")
    -- the tab buttons' tooltips say it too: Learn's recipes after a visit, Craft's vendor materials from vendors opened
    local learn = FM.TableTabTipLines("learn")
    H.eq(learn[#learn]:find("after you opened that trainer or vendor once", 1, true) ~= nil, true, "Learn's tooltip")
    local craft = FM.TableTabTipLines("latest")
    H.eq(craft[#craft]:find("^Vendor materials are priced from the vendors you opened once") ~= nil, true, "Craft's tooltip")
end)

-- FRV-426 gave Learn a note on a client that is not English (patterns were found by their English names); FRV-458 finds
-- them by item ID in every language, so the note is gone: every client has the English client's texts
H.test("empty states: Learn has the same texts on a client that is not English (FRV-426, FRV-458)", function()
    local FM, env = Load()
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 100, recipes = { ["Recipe 700"] = {} } } } }
    env.ForeverArtisanContactsDB = { entries = { t1 = { kind = "trainer", name = "Lehrer Tom", skills = {
        { name = "Lehrlingsset", skillReq = "Leatherworking 100", priceCopper = 500, status = "available" } } } } }
    FM.trade = { crafts = {}, learn = {} }
    FM.TableRowsOf("learn", "")
    for _, locale in ipairs({ "deDE", "frFR", "enUS" }) do
        env.GetLocale = function() return locale end
        H.eq(FM.TableEmptyText("learn"), "Nothing here right now.", locale .. ": a trainer seen, no learn route")
        local tip = FM.TableTabTipLines("learn")
        H.eq(tip[#tip]:find("after you opened that trainer or vendor once", 1, true) ~= nil, true, locale .. ": the tooltip")
    end
    -- no trainer seen yet: the trainers and vendors to open, nothing after them
    env.GetLocale = function() return "deDE" end
    env.ForeverArtisanContactsDB = { entries = {} }
    H.eq(FM.TableEmptyText("learn"), "Nothing to learn yet: a trainer's recipes show here after you opened that trainer once, "
        .. "a vendor's patterns after you opened that vendor (ForeverArtisan remembers both), and patterns on the AH after a scan.",
        "deDE, no trainer seen")
    H.eq(FM.LearnLanguageText, nil, "no language note any more")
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

-- ForeverFreeMarket ui/table/Tabs.lua, ui/Chart.lua: Blizzard's tabs at the bottom edge of the marketplace (FRV-25), in four
-- colored groups (FRV-329), each of them hideable (FRV-330).
-- Rules:
--   * the tabs in their order, each entry with its group: Market (Picks, Craft, Flip) | Auction House (Sell, Auctions)
--     | Character (Learn, Farm, Upgrades) | Overview (Profit, Items); Vendor is Flip's Vendor flips (FRV-327), Favorites,
--     Watchlist and Ignored are lists of Items (FRV-328); a new tab is one entry with its group
--   * each group has its color (gold, blue, green, purple: never orange or red), a tab's label and art take it
--   * they are PanelTabButtonTemplate tabs under the window (the first one's top left at the window's bottom left, x 11,
--     2 px up), each as wide as its text (PanelTemplates_TabResize); a group's tabs are one piece (FRV-333): right
--     against each other, an inner tab edge hidden (alpha 0) with the tiled middle run to the button's edge, a thin line
--     in the group's color where two of them meet; 3 + 14 px between two groups; a hidden tab is left out (its group's
--     tabs shown join, the first and last of them take the outer edges), and a group with no tab shown has no gap either
--   * the selected tab is as high as its group (FRV-334): the normal pieces, never the taller active art, its label on
--     the others' line, and the template's hover highlight drawn all the time in its group's color; an unselected tab's
--     highlight shows on hover only, in white
--   * while the row is wider than the window, first the group gaps narrow (down to 4), then every tab's padding (down
--     to -8); a label is never shortened and no second row starts
--   * Settings > Tabs (settings.tableTabs[id] = false): every tab on by default; Sell and Auctions show only while the
--     AH is open; one tab outside the AH group always stays on (its checkbox and the group's are locked), saved data with
--     none on reads Picks as on; a group's checkbox turns its tabs on or off; a hidden tab gives way to the first tab
--     shown; an id of before 1.89 opens its tab now ("vendor" Flip, "favs", "watch", "ignored" Items with that list);
--     opening a hidden tab says "<Tab> is hidden: Settings > Tabs" and opens nothing
--   * saved data of before 1.89: tableTab "vendor" becomes "flips", "favs" / "watch" / "ignored" "database" with that
--     list, the Vendor tab's sort goes
--   * Profit's Daily / Weekly / Monthly (and the price graph's): the mode shown is held lit and stays enabled, a click
--     on it changes nothing
-- How the tabs look and whether the measured widths fit in the client is the in-game test's job.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/Upgrades.lua", "ui/UpgradeChecks.lua", "ui/Upgrades.lua",
    "ui/Chart.lua", "ui/Database.lua", H.MARKET_TABLE }

local function Load(saved)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.ForeverMarketDB = saved
    FM.InitializeSavedData()
    return FM, env
end

-- Stub tabs with a text, a width the stubbed PanelTemplates_TabResize sets (charWidth px per letter + 20 + padding,
-- at least side px) and their anchor; hidden: the indexes of tabs TAB_STRIP.Refresh hid
local function Tabs(env, labels, groups, charWidth, side, hidden)
    env.PanelTemplates_TabResize = function(tab, padding)
        tab.width = math.max(side, #tab.text * charWidth + 20 + (padding or 0))
    end
    local tabs = {}
    for i, label in ipairs(labels) do
        local tab = { text = label, group = groups[i], hidden = hidden and hidden[i] or nil }
        function tab:GetWidth() return self.width or 0 end
        function tab:ClearAllPoints() self.anchor = nil end
        function tab:SetPoint(...) self.anchor = { ... } end
        tabs[i] = tab
    end
    return { Tabs = tabs }
end

local TODAY = { "Picks", "Craft", "Flip", "Buying", "Selling", "Cancelling", "Learn", "Farm", "Upgrades", "Profit", "Items" }
local TODAY_GROUPS = { "market", "market", "market", "ah", "ah", "ah", "character", "character", "character", "overview", "overview" }

H.test("tabs: eleven tabs in four groups, a new tab is one entry", function()
    local FM = Load()
    local labels, ids, groups = {}, {}, {}
    for i, t in ipairs(FM.TableTabs) do labels[i], ids[i], groups[i] = t.label, t.id, t.group end
    H.eq(table.concat(labels, " "), table.concat(TODAY, " "), "the order")
    H.eq(table.concat(ids, " "), "picks latest flips buy sell auctions learn farm upgrades perf database", "the ids: Items keeps database")
    H.eq(table.concat(groups, " "), table.concat(TODAY_GROUPS, " "), "the groups")
    local names = {}
    for i, g in ipairs(FM.TableTabGroups(true)) do names[i] = g.id .. "=" .. g.name end
    H.eq(table.concat(names, " "), "market=Market ah=Auction House character=Character overview=Overview", "the groups' names")
    names = {}
    for i, g in ipairs(FM.TableTabGroups()) do names[i] = g.id end
    H.eq(table.concat(names, " "), "market character overview", "the strip's groups: the Auction House's tabs are in its window (FRV-808)")
    local src = H.MarketTableSource()
    H.eq(src:find('CreateFrame("Button", nil, f, "PanelTabButtonTemplate")', 1, true) ~= nil, true, "Blizzard's tab template")
    H.eq(src:find("PanelTemplates_SetNumTabs(f, #f.Tabs)", 1, true) ~= nil, true, "the tab count")
    H.eq(src:find("PanelTemplates_SetTab(f, id)", 1, true) ~= nil, true, "the tab shown is the selected one")
    H.eq(src:find("f:SetClampRectInsets(0, 0, 0, -math.ceil(TAB_STRIP.hang * scale))", 1, true) ~= nil, true,
        "the clamp holds the tabs, at their scale (FRV-332)")
    H.eq(src:find("TAB_STRIP.Paint(b, t.group)", 1, true) ~= nil, true, "each tab painted in its group's color")
end)

H.test("tabs: each group has its color, never orange or red; a tab's label and art take it", function()
    local FM, env = Load()
    local colors = {}
    for _, g in ipairs(FM.TableTabGroups(true)) do
        local c = g.color
        colors[g.id] = c
        -- orange and red: red high, green clearly lower, little blue
        H.eq(c[1] > 0.9 and c[2] < 0.7 and c[3] < 0.4, false, g.name .. ": not orange or red")
    end
    H.same(colors.market, { 1, 0.82, 0 }, "Market: gold")
    H.eq(colors.ah[3] > colors.ah[1] and colors.ah[3] > colors.ah[2], true, "Auction House: blue")
    H.eq(colors.character[2] > colors.character[1] and colors.character[2] > colors.character[3], true, "Character: green")
    H.eq(colors.overview[1] > colors.overview[2] and colors.overview[3] > colors.overview[2], true, "Overview: purple")
    local fonts = {}
    env.GameFontNormalSmall = {}
    env.CreateFont = function(name)
        local font = { name = name }
        function font:CopyFontObject(obj) self.from = obj end
        function font:SetTextColor(r, g, b) self.color = { r, g, b } end
        fonts[#fonts + 1] = font
        return font
    end
    local function Art()
        local t = {}
        function t:SetVertexColor(r, g, b) self.color = { r, g, b } end
        return t
    end
    local b = { Left = Art(), Middle = Art(), Right = Art() }
    function b:SetNormalFontObject(font) self.font = font end
    FM.TableTabStrip.Paint(b, "overview")
    H.same({ b.font.name, b.font.from == env.GameFontNormalSmall }, { "ForeverMarketTabFont_overview", true }, "the template's font, copied")
    H.same(b.font.color, colors.overview, "the label in the group's color")
    H.eq(b.Middle.color[3] > b.Middle.color[2], true, "the art tinted toward it")
    local b2 = { Left = Art(), Middle = Art(), Right = Art() }
    function b2:SetNormalFontObject(font) self.font = font end
    FM.TableTabStrip.Paint(b2, "overview")
    H.eq(b2.font, b.font, "one font object per group")
end)

H.test("tabs: under the window, a group's tabs against each other, 3 + 14 px between groups, each as wide as its text", function()
    local FM, env = Load()
    local strip = FM.TableTabStrip
    local f = Tabs(env, TODAY, TODAY_GROUPS, 6, 30)
    local width, gap, padding = strip.Layout(f)
    H.same({ gap, padding }, { 14, 0 }, "it fits: the full gaps, no padding taken")
    local tabs = f.Tabs
    H.same({ tabs[1].anchor[1], tabs[1].anchor[2] == f, tabs[1].anchor[3], tabs[1].anchor[4], tabs[1].anchor[5] },
        { "TOPLEFT", true, "BOTTOMLEFT", 11, 2 }, "the first tab under the window's bottom left")
    H.same({ tabs[2].anchor[1], tabs[2].anchor[2] == tabs[1], tabs[2].anchor[3], tabs[2].anchor[4] }, { "TOPLEFT", true, "TOPRIGHT", 0 },
        "within a group: right against the tab before (FRV-333)")
    H.eq(tabs[4].anchor[4], 17, "between groups: 3 + 14 px")
    H.eq(tabs[6].width, #"Cancelling" * 6 + 20, "as wide as its text")
    H.eq(tabs[3].width, 44, "Flip too")
    H.eq(width <= 938, true, "the row ends inside the window")
    H.eq(f.tabPadding, 0, "the template's own resizes take the same padding")
end)

H.test("tabs: a hidden tab is left out of the row, a group with none shown has no gap", function()
    local FM, env = Load()
    -- the AH closed (Buy, Sell, Auctions hidden) and Craft hidden in Settings > Tabs
    local f = Tabs(env, TODAY, TODAY_GROUPS, 6, 30, { [2] = true, [4] = true, [5] = true, [6] = true })
    FM.TableTabStrip.Layout(f)
    local tabs = f.Tabs
    H.same({ tabs[2].anchor, tabs[4].anchor, tabs[5].anchor, tabs[6].anchor }, { nil, nil, nil, nil }, "the hidden tabs are not placed")
    H.same({ tabs[3].anchor[2] == tabs[1], tabs[3].anchor[4] }, { true, 0 }, "Flip right against Picks")
    H.same({ tabs[7].anchor[2] == tabs[3], tabs[7].anchor[4] }, { true, 17 }, "Learn after Flip: one group gap, none for the AH group")
    -- the first tab hidden: the next one shown starts the row
    f = Tabs(env, TODAY, TODAY_GROUPS, 6, 30, { [1] = true })
    FM.TableTabStrip.Layout(f)
    H.same({ f.Tabs[2].anchor[2] == f, f.Tabs[2].anchor[4] }, { true, 11 }, "Craft at the window's bottom left")
end)

H.test("tabs: too wide, the gaps narrow first, then the padding; labels stay whole", function()
    local FM, env = Load()
    local strip = FM.TableTabStrip
    local labels = { "Picks", "Favorites", "Watchlist (2)", "Ignored (123)", "Craft", "Vendor", "Flip", "Sell", "Auctions",
        "Learn", "Farm", "Upgrades", "Profit" }
    local groups = { 1, 1, 1, 1, 2, 2, 2, 3, 3, 4, 4, 4, 5 }
    -- 13 tabs at 6 px per letter fit with the full gaps
    local f = Tabs(env, labels, groups, 6, 30)
    local width, gap, padding = strip.Layout(f)
    H.same({ gap, padding }, { 14, 0 }, "13 tabs at 6 px per letter: no narrowing needed")
    H.eq(width <= 938, true, "and inside the window")
    -- a wider font: the gaps go first
    f = Tabs(env, labels, groups, 7, 30)
    width, gap, padding = strip.Layout(f)
    H.eq(gap, 9, "the group gaps narrow")
    H.eq(padding, 0, "the padding stays while the gaps are enough")
    H.eq(width <= 938, true, "it fits")
    -- wider still: the gaps at their least, then the padding
    f = Tabs(env, labels, groups, 8, 30)
    width, gap, padding = strip.Layout(f)
    H.eq(gap, 4, "the gaps at their least")
    H.eq(padding < 0 and padding >= -8, true, "then a narrower padding")
    H.eq(width <= 938, true, "it fits")
    for i, tab in ipairs(f.Tabs) do H.eq(tab.text, labels[i], "the label is never shortened") end
    -- as narrow as it goes: it stops there (no second row)
    f = Tabs(env, labels, groups, 12, 30)
    width, gap, padding = strip.Layout(f)
    H.same({ gap, padding }, { 4, -8 }, "the least gap and padding")
    H.eq(f.Tabs[13].anchor[2], f.Tabs[12], "still one row")
end)

-- Today's eleven tabs and the planned Invest (FRV-322) in Market: one row inside the window, also with a larger font
H.test("tabs: today's eleven tabs and Invest in Market stay one row inside the window", function()
    local FM, env = Load()
    local strip = FM.TableTabStrip
    local labels = { "Picks", "Craft", "Flip", "Invest", "Buy", "Sell", "Auctions", "Learn", "Farm", "Upgrades", "Profit", "Items" }
    local groups = { "market", "market", "market", "market", "ah", "ah", "ah", "character", "character", "character", "overview",
        "overview" }
    for _, charWidth in ipairs({ 6, 6.6, 8 }) do
        local f = Tabs(env, labels, groups, charWidth, 30)
        local width, gap = strip.Layout(f)
        H.eq(width <= 938, true, charWidth .. " px per letter: inside the window")
        H.eq(gap, 14, charWidth .. " px per letter: the full gaps")
        H.eq(f.Tabs[12].anchor[2], f.Tabs[11], charWidth .. " px per letter: one row")
    end
end)

H.test("tabs: every tab on by default; Buying, Selling and Cancelling are never tabs of the strip", function()
    local FM = Load()
    for _, t in ipairs(FM.TableTabs) do H.eq(FM.TableTabChecked(t.id), true, t.id .. " checked") end
    for _, open in ipairs({ false, true }) do
        FM.ahOpen = open
        H.same({ FM.TableTabVisible("picks"), FM.TableTabVisible("buy"), FM.TableTabVisible("sell"), FM.TableTabVisible("auctions") },
            { true, false, false, false }, "the AH " .. (open and "open" or "closed") .. ": the same tabs (FRV-806, FRV-808)")
    end
    H.same({ FM.BuyTabOn(), FM.AHTabOn("sell"), FM.AHTabOn("auctions") }, { true, true, true }, "they are on in the AH's window")
    for _, tab in ipairs(FM.TableUI.STRIP_TABS) do H.eq((tab.group or "") ~= "ah", true, "not in the strip's tabs") end
    -- "Use Auctionator tabs" (FRV-807): with Auctionator none of ours shows at the AH, each keeps its own choice
    FM.GetSettings().useAuctionatorTabs = true
    FM.AuctionatorInstalled = function() return false end
    H.same({ FM.BuyTabOn(), FM.AHTabOn("sell") }, { true, true }, "checked without Auctionator: counts as off")
    FM.AuctionatorInstalled = function() return true end
    H.same({ FM.BuyTabOn(), FM.AHTabOn("sell"), FM.AHTabOn("auctions"), FM.TableTabVisible("picks") },
        { false, false, false, true }, "with it: Auctionator's in their place")
    H.same({ FM.TableTabChecked("buy"), FM.TableTabChecked("sell"), next(FM.GetSettings().tableTabs or {}) }, { true, true, nil }, "the choices stay")
    FM.GetSettings().useAuctionatorTabs = nil
    H.eq(FM.BuyTabOn(), true, "off again")
    H.same({ FM.TableTabVisible("favs"), FM.TableTabVisible("vendor"), FM.TableTabChecked("watch") }, { false, false, false },
        "a list of Items and an old id are no tab of the strip")
    H.eq(FM.CHAR_SETTINGS.tableTabs, true, "the Settings scope covers the tabs shown")
end)

H.test("tabs: one tab outside the AH group always stays on, its group's checkbox too", function()
    local FM = Load()
    FM.ahOpen = true
    for _, g in ipairs({ "market", "character" }) do H.eq(FM.SetTableGroupChecked(g, false), true, g .. " off") end
    H.same({ FM.TableGroupLocked("overview"), FM.TableTabLocked("perf"), FM.TableTabLocked("database") }, { true, false, false },
        "Overview holds the last two: the group locked, each tab may go")
    H.eq(FM.SetTableGroupChecked("overview", false), false, "the group stays on")
    H.eq(FM.SetTableTabChecked("perf", false), true, "Profit off")
    H.same({ FM.TableTabLocked("database"), FM.TableGroupLocked("overview") }, { true, false }, "Items, the last one, locked")
    H.eq(FM.SetTableTabChecked("database", false), false, "refused")
    H.eq(FM.TableTabChecked("database"), true, "Items stays on")
    H.same({ FM.TableTabLocked("sell"), FM.TableGroupLocked("ah") }, { false, false }, "the AH tabs never count")
    H.eq(FM.SetTableGroupChecked("ah", false), true, "the AH group off")
    H.eq(FM.TableTabLocked("database"), true, "Items still the last one")
    H.eq(FM.SetTableTabChecked("farm", true), true, "Farm on")
    H.same({ FM.TableTabLocked("database"), FM.SetTableTabChecked("database", false) }, { false, true }, "now Items may go")
    H.eq(FM.TableTabLocked("farm"), true, "and Farm is the last one")
    H.same(FM.GetSettings().tableTabs, { picks = false, latest = false, flips = false, learn = false, upgrades = false,
        perf = false, database = false, buy = false, sell = false, auctions = false }, "saved: only what is off")
end)

H.test("tabs: saved data with no tab on outside the AH group reads Picks as on", function()
    local saved = { settings = { tableTabs = { picks = false, latest = false, flips = false, learn = false, farm = false,
        upgrades = false, perf = false, database = false } } }
    local FM = Load(saved)
    H.same({ FM.TableTabChecked("picks"), FM.TableTabLocked("picks"), FM.TableTabChecked("latest") }, { true, true, false },
        "Picks stands in, locked")
    H.eq(FM.TableTabStrip.First(), "picks", "the first tab shown")
    H.eq(FM.SetTableTabChecked("farm", true), true, "Farm on")
    H.same({ FM.TableTabChecked("picks"), FM.GetSettings().tableTabs.picks }, { true, nil }, "Picks now on for real")
    H.eq(FM.SetTableTabChecked("picks", false), true, "and may go")
    local FM2 = Load({ settings = { tableTabs = "broken" } })
    for _, t in ipairs(FM2.TableTabs) do H.eq(FM2.TableTabChecked(t.id), true, t.id .. ": a broken value reads as all on") end
end)

H.test("tabs: a hidden tab gives way to the first tab shown", function()
    local FM = Load()
    FM.ahOpen = false
    local strip = FM.TableTabStrip
    H.eq(strip.First(), "picks", "Picks first")
    FM.SetTableTabChecked("picks", false)
    H.eq(strip.First(), "latest", "Picks hidden: Craft")
    FM.SetTableGroupChecked("market", false)
    H.eq(strip.First(), "learn", "Market hidden: Learn")
    FM.ahOpen = true
    H.eq(strip.First(), "learn", "at the AH too")
end)

H.test("tabs: an id of before 1.89 opens its tab now", function()
    local FM = Load()
    H.same({ FM.TableTabOf("vendor") }, { "flips" }, "Vendor: Flip")
    H.same({ FM.TableTabOf("favs") }, { "database", "favs" }, "Favorites: Items with its list")
    H.same({ FM.TableTabOf("watch") }, { "database", "watch" }, "Watchlist")
    H.same({ FM.TableTabOf("ignored") }, { "database", "ignored" }, "Ignored")
    H.same({ FM.TableTabOf("favsGear") }, { "database", "favs" }, "a Gear view: its list")
    H.same({ FM.TableTabOf("picks") }, { "picks" }, "a tab: itself")
    H.same({ FM.TableTabOf("mats") }, {}, "an unknown id: nothing")
end)

H.test("tabs: opening a hidden tab says so in one chat line and opens nothing", function()
    local FM, env = Load()
    FM.SetTableTabChecked("flips", false)
    FM.SetTableTabChecked("database", false)
    local before = #env.printed
    FM.OpenTable("vendor")
    H.eq(#env.printed, before + 1, "one line")
    H.eq(env.printed[#env.printed]:find("Flip is hidden: Settings > Tabs", 1, true) ~= nil, true, "Vendor opens Flip, hidden")
    FM.OpenTable("watch")
    H.eq(env.printed[#env.printed]:find("Items is hidden: Settings > Tabs", 1, true) ~= nil, true, "the Watchlist: Items")
    local ok, why = FM.TableFind("4234")
    H.same({ ok, why }, { false, "hidden" }, "a Ctrl+Alt+click finds nothing")
    H.eq(env.printed[#env.printed]:find("Items is hidden: Settings > Tabs", 1, true) ~= nil, true, "and says so")
    H.eq(FM.TableShown(), false, "no window")
end)

H.test("tabs: saved data of before 1.89 opens the tab its id became", function()
    local CASES = { { "vendor", "flips", "all" }, { "favs", "database", "favs" }, { "watch", "database", "watch" },
        { "ignored", "database", "ignored" }, { "learn", "learn", "all" } }
    for _, case in ipairs(CASES) do
        local FM = Load({ settings = { tableTab = case[1], tableSort = { vendor = { { col = 2 } }, flips = { { col = 3 } } } } })
        local s = FM.GetSettings()
        H.same({ s.tableTab, FM.TableItemsList() }, { case[2], case[3] }, case[1] .. ": the tab and the list")
        H.same({ s.tableSort.vendor, s.tableSort.flips }, { nil, { { col = 3 } } }, case[1] .. ": the Vendor tab's sort goes, Flip's stays")
    end
end)

H.test("tabs: Profit's Daily / Weekly / Monthly, the mode shown is lit and stays enabled", function()
    local FM, env = Load()
    FM.PERF_MODE_ORDER = { "day", "week", "month" } -- ui/Performance.lua's
    FM.PERF_MODES = { day = { label = "Daily" }, week = { label = "Weekly" }, month = { label = "Monthly" } }
    local clicked = {}
    local made = {}
    env.CreateFrame = function()
        local b = { scripts = {} }
        function b:SetSize() end
        function b:SetText(t) self.text = t end
        function b:SetPoint() end
        function b:SetScript(name, fn) self.scripts[name] = fn end
        function b:SetEnabled(on) self.enabled = on end
        function b:LockHighlight() self.lit = true end
        function b:UnlockHighlight() self.lit = false end
        made[#made + 1] = b
        return b
    end
    local buttons = FM.ChartModeButtons({}, {}, 0, 0, function(id) clicked[#clicked + 1] = id end)
    local first, second = FM.PERF_MODE_ORDER[1], FM.PERF_MODE_ORDER[2]
    FM.ChartShowMode(buttons, first)
    H.same({ buttons[first].lit, buttons[first].enabled }, { true, true }, "the mode shown: lit and enabled")
    H.same({ buttons[second].lit, buttons[second].enabled }, { false, true }, "another: not lit, enabled")
    buttons[first].scripts.OnClick(buttons[first])
    H.same(clicked, {}, "a click on the mode shown changes nothing")
    buttons[second].scripts.OnClick(buttons[second])
    H.same(clicked, { second }, "a click on another switches to it")
end)

-- Stub art of a PanelTabButtonTemplate tab: alpha (the template's: 1, its Highlight pieces 0.4) and anchors recorded,
-- CreateTexture for the join line
local function Art(alpha)
    local t = { alpha = alpha or 1, points = {} }
    function t:SetAlpha(a) self.alpha = a end
    function t:GetAlpha() return self.alpha end
    function t:ClearAllPoints() self.points = {} end
    function t:SetPoint(point, rel, relPoint) self.points[point] = { rel = rel, relPoint = relPoint } end
    function t:SetSize() end
    function t:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
    function t:SetShown(on) self.shown = on end
    return t
end
local PIECES = { "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive", "LeftHighlight", "RightHighlight" }
local function WithArt(f)
    for _, tab in ipairs(f.Tabs) do
        for _, key in ipairs(PIECES) do tab[key] = Art(key:find("Highlight", 1, true) and 0.4 or nil) end
        function tab:CreateTexture() return Art() end
    end
    return f
end

H.test("tabs: a group's tabs are one piece, inner edges hidden, a line where two meet; a hidden tab's neighbors take the ends", function()
    local FM, env = Load()
    local strip = FM.TableTabStrip
    local f = WithArt(Tabs(env, TODAY, TODAY_GROUPS, 6, 30))
    strip.Layout(f)
    local picks, craft, flip, buy, auctions = f.Tabs[1], f.Tabs[2], f.Tabs[3], f.Tabs[4], f.Tabs[6]
    H.same({ picks.Left.alpha, picks.LeftActive.alpha, picks.LeftHighlight.alpha, picks.Right.alpha, picks.RightActive.alpha,
        picks.RightHighlight.alpha }, { 1, 1, 0.4, 0, 0, 0 }, "Picks, the group's first: its left edge only, its hover at the template's 0.4")
    H.same({ craft.Left.alpha, craft.Right.alpha, craft.LeftHighlight.alpha, craft.RightActive.alpha }, { 0, 0, 0, 0 },
        "Craft, inside the group: no edge")
    H.same({ flip.Left.alpha, flip.Right.alpha, flip.RightActive.alpha, flip.RightHighlight.alpha }, { 0, 1, 1, 0.4 },
        "Flip, the group's last: its right edge only, its hover at 0.4")
    H.same({ buy.Left.alpha, buy.Right.alpha, auctions.Left.alpha, auctions.Right.alpha }, { 1, 0, 0, 1 },
        "the next group starts its own piece")
    -- the tiled middle runs to the button's edge at an inner edge, between the template's pieces at an outer one
    H.same({ picks.Middle.points.TOPLEFT.rel == picks.Left, picks.Middle.points.TOPRIGHT.rel == picks, picks.Middle.points.TOPRIGHT.relPoint },
        { true, true, "TOPRIGHT" }, "Picks' middle: from its left edge to its right side")
    H.same({ craft.Middle.points.TOPLEFT.rel == craft, craft.Middle.points.TOPRIGHT.rel == craft, craft.MiddleActive.points.TOPLEFT.rel == craft },
        { true, true, true }, "Craft's middle (and its selected one) across the whole button")
    H.eq(flip.Middle.points.TOPRIGHT.rel, flip.Right, "Flip's middle up to its right edge")
    -- the line where two tabs of a group meet, in the group's color
    H.same({ picks.joinLine, craft.joinLine.shown, flip.joinLine.shown, buy.joinLine, auctions.joinLine.shown }, { nil, true, true, nil, true },
        "a line before every tab but a group's first")
    local gold = FM.TableTabGroups()[1].color
    H.same(craft.joinLine.color, { gold[1], gold[2], gold[3], 0.6 }, "in the group's color")
    -- Flip hidden (Settings > Tabs): Craft is the group's last and takes the right edge
    f = WithArt(Tabs(env, TODAY, TODAY_GROUPS, 6, 30, { [3] = true }))
    strip.Layout(f)
    H.same({ f.Tabs[2].Right.alpha, f.Tabs[2].Middle.points.TOPRIGHT.rel == f.Tabs[2].Right }, { 1, true }, "Craft takes the right edge")
    -- Picks hidden: Craft is the first and takes the left edge, its line hidden
    f = WithArt(Tabs(env, TODAY, TODAY_GROUPS, 6, 30, { [1] = true }))
    strip.Layout(f)
    local first = f.Tabs[2]
    H.same({ first.Left.alpha, first.joinLine }, { 1, nil }, "Craft takes the left edge, no line before it")
    -- a tab that was inside and becomes the first: its line is hidden again
    f = WithArt(Tabs(env, TODAY, TODAY_GROUPS, 6, 30))
    strip.Layout(f)
    f.Tabs[1].hidden = true
    strip.Layout(f)
    H.same({ f.Tabs[2].Left.alpha, f.Tabs[2].LeftHighlight.alpha, f.Tabs[2].joinLine.shown }, { 1, 0.4, false },
        "its line hidden, its left edge back at the template's alpha (its hover 0.4, not 1)")
end)

H.test("tabs: the selected tab keeps its group's height, lit in its group's color; the others lit on hover only", function()
    local FM, env = Load()
    local strip = FM.TableTabStrip
    local f = WithArt(Tabs(env, TODAY, TODAY_GROUPS, 6, 30))
    f.tabs = {}
    for i, tab in ipairs(f.Tabs) do
        tab.group, tab.tabId = TODAY_GROUPS[i], FM.TableTabs[i].id
        function tab:GetID() return i end
        tab.MiddleHighlight = Art(0.4)
        for _, key in ipairs({ "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive",
            "LeftHighlight", "MiddleHighlight", "RightHighlight" }) do
            local t = tab[key]
            function t:Show() self.shown = true end
            function t:Hide() self.shown = false end
            function t:SetDrawLayer(layer) self.layer = layer end
            function t:SetVertexColor(r, g, b) self.vertex = { r, g, b } end
        end
        f.tabs[tab.tabId] = tab
    end
    strip.Layout(f)
    -- Blizzard's PanelTemplates_SetTab (SharedUIPanelTemplates.lua on forever): SelectTab shows the taller active art
    -- instead of the normal pieces, DeselectTab the other way round
    env.PanelTemplates_SetTab = function(frame, id)
        for i, tab in ipairs(frame.Tabs) do
            for _, key in ipairs({ "Left", "Middle", "Right" }) do tab[key].shown = i ~= id end
            for _, key in ipairs({ "LeftActive", "MiddleActive", "RightActive" }) do tab[key].shown = i == id end
        end
    end
    local function Layers(tab)
        return { tab.LeftHighlight.layer, tab.MiddleHighlight.layer, tab.RightHighlight.layer }
    end
    FM.TableSelectTab("latest") -- Craft, inside the Market group
    strip.Select(f)
    local craft, flip = f.Tabs[2], f.Tabs[3]
    H.same({ craft.Left.shown, craft.Middle.shown, craft.Right.shown }, { true, true, true },
        "the selected tab: the normal pieces, as high as the rest of its group")
    H.same({ craft.LeftActive.shown, craft.MiddleActive.shown, craft.RightActive.shown }, { false, false, false },
        "never the taller active art")
    H.same(Layers(craft), { "ARTWORK", "ARTWORK", "ARTWORK" }, "its highlight drawn all the time")
    local gold = FM.TableTabGroups()[1].color
    H.same(craft.MiddleHighlight.vertex, { gold[1], gold[2], gold[3] }, "in its group's color")
    H.same({ craft.Left.alpha, craft.LeftHighlight.alpha, craft.Right.alpha, craft.RightHighlight.alpha }, { 0, 0, 0, 0 },
        "its inner edges stay hidden (Join)")
    H.same({ Layers(flip), flip.MiddleHighlight.vertex, flip.Middle.shown }, { { "HIGHLIGHT", "HIGHLIGHT", "HIGHLIGHT" },
        { 1, 1, 1 }, true }, "an unselected tab: its normal pieces, lit in white on hover only")
    -- the selection moves to Flip, the group's last: Craft's highlight back on hover only
    FM.TableSelectTab("flips")
    strip.Select(f)
    H.same({ Layers(craft), craft.MiddleHighlight.vertex }, { { "HIGHLIGHT", "HIGHLIGHT", "HIGHLIGHT" }, { 1, 1, 1 } },
        "Craft: lit on hover only again, in white")
    H.same({ flip.Right.shown, flip.RightActive.shown, flip.Right.alpha, flip.RightHighlight.alpha, flip.MiddleHighlight.layer },
        { true, false, 1, 0.4, "ARTWORK" }, "Flip: its outer edge, its highlight at the template's 0.4, drawn all the time")
    local src = H.MarketTableSource()
    H.eq(src:find("b.selectedTextY = 2", 1, true) ~= nil, true, "the selected label on the others' line (DeselectTab's 2, not -3)")
end)

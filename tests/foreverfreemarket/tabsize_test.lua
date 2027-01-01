-- ForeverFreeMarket ui/table/Tabs.lua: Tab size and Font size of the marketplace's tabs (FRV-332, Settings > Tabs > Tab buttons).
-- Rules:
--   * five steps of one table, Tiny, Small, Medium (the default: the look until 1.90), Large, Giant; a tab size is the
--     template's tab at a scale, a font size the label's pixels on the screen
--   * a font fits a tab size when it stays inside the tab's room (20 px at Medium, times the scale, 1 px kept above and
--     below): Medium, Large and Giant tabs hold every font, Tiny and Small tabs up to Large
--   * a smaller tab size steps the font down to the largest it holds (Giant + Medium -> Small gives Large); a larger one
--     never raises it
--   * a tab size fits when the row of the strip's tabs on in Settings > Tabs (not the Auction House window's, FRV-808), each at its narrowest (the template's 72 px minimum at the scale) with the largest font the size holds, is no
--     wider than the window; Giant with all eight tabs on fits, with one more is too wide (the tests give a tab a long name)
--   * what does not fit is refused with its reason (the dropdowns grey it); a tab more on steps a tab size too wide
--     down; at draw time the saved values pass the same rules (an unknown id reads as Medium)
--   * a tab takes its size by its scale: anchors and the label's font at the scale, the clamp to the screen as deep as
--     the tabs reach
-- How the tabs look at each size and whether the labels fit in the client is the in-game test's job.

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

local IDS = { "tiny", "small", "medium", "large", "giant" }

-- The fonts a tab size holds, by FM.TableTabFontBlocked at that size
local function FontsAt(FM, size)
    FM.GetSettings().tableTabSize = size
    local list = {}
    for _, id in ipairs(IDS) do
        if not FM.TableTabFontBlocked(id) then list[#list + 1] = id end
    end
    return table.concat(list, " ")
end

H.test("tab size: five steps of one table, Medium by default", function()
    local FM = Load()
    local names = {}
    for i, size in ipairs(FM.TableTabSizes()) do names[i] = size.id .. "=" .. size.name end
    H.eq(table.concat(names, " "), "tiny=Tiny small=Small medium=Medium large=Large giant=Giant", "the steps")
    local medium = FM.TableTabSizes()[3]
    H.same({ medium.scale, medium.font }, { 1, 10 }, "Medium: the template's tab and its 10 px font")
    H.same({ FM.TableTabSize(), FM.TableTabFont() }, { "medium", "medium" }, "the defaults")
    H.same({ FM.DEFAULTS.tableTabSize, FM.DEFAULTS.tableTabFont }, { "medium", "medium" }, "saved defaults")
    H.same({ FM.CHAR_SETTINGS.tableTabSize, FM.CHAR_SETTINGS.tableTabFont }, { true, true }, "the Settings scope covers them")
end)

H.test("tab size: the fonts each tab size holds", function()
    local FM = Load()
    H.eq(FontsAt(FM, "tiny"), "tiny small medium large", "Tiny tabs: up to Large")
    H.eq(FontsAt(FM, "small"), "tiny small medium large", "Small tabs: up to Large")
    H.eq(FontsAt(FM, "medium"), "tiny small medium large giant", "Medium tabs: every font")
    H.eq(FontsAt(FM, "large"), "tiny small medium large giant", "Large tabs too")
    H.eq(FontsAt(FM, "giant"), "tiny small medium large giant", "Giant tabs too")
    FM.GetSettings().tableTabSize = "small"
    H.eq(FM.TableTabFontBlocked("giant"), "Too large for Small tabs", "the reason names the tab size")
    FM.GetSettings().tableTabSize = "tiny"
    H.eq(FM.TableTabFontBlocked("giant"), "Too large for Tiny tabs", "at Tiny too")
    H.eq(FM.TableTabFontBlocked("nonsense"), "Unknown size.", "an unknown id")
end)

H.test("tab size: a smaller tab size steps the font down, a larger one never raises it", function()
    local FM = Load()
    local s = FM.GetSettings()
    H.eq(FM.SetTableTabFont("giant"), true, "Giant font on Medium tabs")
    H.same({ FM.TableTabSize(), FM.TableTabFont() }, { "medium", "giant" }, "both in use")
    H.eq(FM.SetTableTabSize("small"), true, "Small tabs")
    H.same({ FM.TableTabSize(), FM.TableTabFont(), s.tableTabSize, s.tableTabFont }, { "small", "large", "small", "large" },
        "the font stepped down to Large, saved so")
    H.eq(FM.SetTableTabFont("giant"), false, "Giant refused on Small tabs")
    H.eq(s.tableTabFont, "large", "nothing saved")
    H.eq(FM.SetTableTabSize("medium"), true, "Medium tabs again")
    H.same({ FM.TableTabSize(), FM.TableTabFont() }, { "medium", "large" }, "the font stays Large: never raised")
    H.eq(FM.SetTableTabSize("medium"), false, "the size in use again: no change")
    H.eq(FM.SetTableTabFont("tiny"), true, "a smaller font")
    H.eq(FM.SetTableTabSize("large"), true, "Large tabs")
    H.same({ FM.TableTabSize(), FM.TableTabFont() }, { "large", "tiny" }, "the font stays Tiny")
    H.eq(FM.SetTableTabSize("nonsense"), false, "an unknown id changes nothing")
end)

H.test("tab size: the row at its narrowest, each tab at least the template's minimum at its scale", function()
    local FM = Load()
    local strip = FM.TableTabStrip
    local labels = { { text = "AAAA", group = "a" }, { text = "BBBBBBBB", group = "a" }, { text = "C", group = "b" } }
    local function Measure(text, px) return #text * px end
    -- Medium (scale 1, 10 px): 72 (40 + 12 < 72), 92 (80 + 20 - 8), 72, one group break of 3 + 4
    H.eq(strip.RowWidth(3, 3, labels, Measure), 72 + 92 + 72 + 7, "Medium")
    -- Giant tabs (scale 1.3) with the Giant font (16 px): 93.6, 128 + 15.6, 93.6, the break
    H.eq(math.abs(strip.RowWidth(5, 5, labels, Measure) - (93.6 + 143.6 + 93.6 + 7)) < 1e-9, true, "Giant")
    -- a label the client cannot measure (0): every tab at its minimum
    H.eq(math.abs(strip.RowWidth(4, 5, labels, function() return 0 end) - (3 * 72 * 1.15 + 7)) < 1e-9, true,
        "unmeasured: the minimum")
end)

-- Items with a name so long that Giant tabs are too wide with it on
local function LongTab(FM)
    FM.TableTabStrip.Measure = function(text) return text == "Items" and 270 or 0 end
end

H.test("tab size: Giant is too wide with a long tab on, fits without it; the Auction House window's tabs never count", function()
    local FM = Load()
    H.eq(FM.TableTabSizeBlocked("giant"), nil, "all eight on: Giant fits (FRV-808)")
    LongTab(FM)
    local why = FM.TableTabSizeBlocked("giant")
    H.eq(why, "Too wide for the window with the 8 tabs on above. Turn tabs off to use it.", "a long tab: the reason counts the strip's tabs")
    for _, id in ipairs({ "tiny", "small", "medium", "large" }) do
        H.eq(FM.TableTabSizeBlocked(id), nil, id .. " fits")
    end
    H.eq(FM.SetTableTabSize("giant"), false, "refused")
    H.eq(FM.GetSettings().tableTabSize, "medium", "nothing saved")
    FM.SetTableGroupChecked("ah", false)
    H.eq(FM.TableTabSizeBlocked("giant"), why, "the Auction House window's tabs take no room")
    FM.SetTableTabChecked("database", false)
    H.eq(FM.SetTableTabSize("giant"), true, "the long one off: picked")
    H.same({ FM.TableTabSize(), FM.TableTabFont() }, { "giant", "medium" }, "the font stays")
    FM.ahOpen = true
    H.eq(FM.TableTabSize(), "giant", "opening the AH changes nothing")
    H.eq(FM.TableTabSizeBlocked("nonsense"), "Unknown size.", "an unknown id")
end)

H.test("tab size: a tab more on steps a tab size too wide down, the font with it when it must", function()
    local FM = Load()
    local s = FM.GetSettings()
    LongTab(FM)
    FM.SetTableTabChecked("farm", false)
    FM.SetTableTabChecked("database", false)
    FM.SetTableTabSize("giant")
    FM.SetTableTabFont("giant")
    H.eq(FM.SetTableTabChecked("farm", true), true, "Farm on")
    H.same({ s.tableTabSize, s.tableTabFont }, { "giant", "giant" }, "Giant still fits")
    H.eq(FM.SetTableTabChecked("database", true), true, "the long one on")
    H.same({ s.tableTabSize, s.tableTabFont }, { "large", "giant" }, "stepped down to Large, saved; Large holds Giant")
    H.same({ FM.TableTabSize(), FM.TableTabFont() }, { "large", "giant" }, "in use")
    -- labels so wide that nothing fits: Tiny at the least, its font at the largest it holds
    s.tableTabSize = "giant"
    local strip = FM.TableTabStrip
    local t, f = strip.InUse(function() return 400 end)
    H.same({ strip.sizes[t].id, strip.sizes[f].id }, { "tiny", "large" }, "Tiny, the font stepped to Large")
    H.eq(strip.Settle(function() return 400 end), true, "saved so")
    H.same({ s.tableTabSize, s.tableTabFont }, { "tiny", "large" }, "the saved values")
    H.eq(strip.Settle(function() return 400 end), false, "a second time: no change")
end)

H.test("tab size: saved values pass the same rules at draw time", function()
    local FM = Load({ settings = { tableTabSize = "huge", tableTabFont = 7 } })
    H.same({ FM.TableTabSize(), FM.TableTabFont() }, { "medium", "medium" }, "unknown values: Medium")
    FM = Load({ settings = { tableTabSize = "small", tableTabFont = "giant" } })
    H.same({ FM.TableTabSize(), FM.TableTabFont() }, { "small", "large" }, "a font the size cannot hold: stepped down")
    FM = Load({ settings = { tableTabSize = "giant", tableTabFont = "giant" } })
    LongTab(FM)
    H.same({ FM.TableTabSize(), FM.TableTabFont() }, { "large", "giant" }, "a size too wide for the tabs on: stepped down")
    H.same({ FM.GetSettings().tableTabSize, FM.GetSettings().tableTabFont }, { "giant", "giant" }, "the saved values stay")
end)

-- Stub tabs as tabs_test.lua's, with what Apply sets: the scale, the label's height, the fonts
local function Tabs(env, labels, groups, hidden)
    env.PanelTemplates_TabResize = function(tab, padding)
        tab.width = math.max(72, #tab.text * 6 + 20 + (padding or 0))
    end
    local f = { Tabs = {} }
    function f:SetClampRectInsets(...) self.clamp = { ... } end
    for i, label in ipairs(labels) do
        local tab = { text = label, group = groups[i], hidden = hidden and hidden[i] or nil, Text = {} }
        function tab:GetWidth() return self.width or 0 end
        function tab:ClearAllPoints() self.anchor = nil end
        function tab:SetPoint(...) self.anchor = { ... } end
        function tab:SetScale(scale) self.scale = scale end
        function tab:SetNormalFontObject(font) self.font = font end
        function tab:SetHighlightFontObject(font) self.highlight = font end
        function tab.Text:SetHeight(h) self.height = h end
        f.Tabs[i] = tab
    end
    return f
end

local function Fonts(env)
    local fonts = {}
    env.GameFontNormalSmall = { GetFont = function() return "Fonts\\FRIZQT__.TTF", 10, "" end }
    env.GameFontHighlightSmall = {}
    env.CreateFont = function(name)
        local font = { name = name }
        function font:CopyFontObject(obj) self.from = obj end
        function font:SetTextColor() end
        function font:SetFont(file, px, flags) self.file, self.px, self.flags = file, px, flags end
        fonts[name] = font
        return font
    end
    return fonts
end

H.test("tab size: the tabs take the size in use by their scale", function()
    local FM, env = Load()
    local fonts = Fonts(env)
    FM.SetTableGroupChecked("ah", false)
    FM.SetTableTabSize("giant")
    FM.SetTableTabFont("giant")
    local labels = { "Picks", "Craft", "Flip", "Sell", "Auctions", "Learn", "Farm", "Upgrades", "Profit", "Items" }
    local groups = { "market", "market", "market", "ah", "ah", "character", "character", "character", "overview", "overview" }
    local f = Tabs(env, labels, groups, { [4] = true, [5] = true })
    local width, gap = FM.TableTabStrip.Layout(f)
    local tabs = f.Tabs
    for i, tab in ipairs(tabs) do H.eq(tab.scale, 1.3, labels[i] .. ": Giant's scale") end
    H.eq(math.abs(tabs[1].anchor[4] - 11 / 1.3) < 1e-9, true, "the first tab 11 px from the window's left on the screen")
    H.eq(math.abs(tabs[1].anchor[5] - 2 / 1.3) < 1e-9, true, "and 2 px up")
    H.eq(tabs[2].anchor[4], 0, "a group's tabs touch")
    H.eq(math.abs(tabs[6].anchor[4] - (3 + gap) / 1.3) < 1e-9, true, "the group gap on the screen")
    local sum = 0
    for i, tab in ipairs(tabs) do
        if i ~= 4 and i ~= 5 then sum = sum + tab.width * 1.3 end
    end
    H.eq(math.abs(width - (sum + 2 * (3 + gap))) < 1e-9, true, "the row's width on the screen")
    H.eq(width <= 938, true, "inside the window")
    H.same(f.clamp, { 0, 0, 0, -math.ceil(32 * 1.3) }, "the clamp as deep as the tabs reach")
    H.eq(math.abs(fonts.ForeverMarketTabFont_market.px - 16 / 1.3) < 1e-9, true, "the label 16 px on the screen")
    H.eq(math.abs(fonts.ForeverMarketTabFont_highlight.px - 16 / 1.3) < 1e-9, true, "the white font too")
    H.eq(fonts.ForeverMarketTabFont_highlight.from, env.GameFontHighlightSmall, "copied from the template's white")
    H.same({ tabs[1].font, tabs[1].highlight }, { fonts.ForeverMarketTabFont_market, fonts.ForeverMarketTabFont_highlight },
        "a tab's fonts: its group's and the white one")
    H.eq(tabs[1].Text.height, math.ceil(16 / 1.3), "the label's region as high as its font")
    -- Medium again: the look until 1.90
    FM.SetTableTabSize("medium")
    FM.SetTableTabFont("medium")
    FM.TableTabStrip.Layout(f)
    H.same({ tabs[1].scale, tabs[1].anchor[4], tabs[1].anchor[5], tabs[1].Text.height }, { 1, 11, 2, 10 }, "Medium: as before")
    H.same(f.clamp, { 0, 0, 0, -32 }, "the clamp as before")
    H.eq(fonts.ForeverMarketTabFont_market.px, 10, "10 px")
end)

H.test("tab size: the strip lays out again when the size or the font in use changes", function()
    local FM, env = Load()
    Fonts(env)
    FM.ahOpen = true
    local labels, groups = {}, {}
    for i, t in ipairs(FM.TableTabs) do labels[i], groups[i] = t.label, t.group end
    local f = Tabs(env, labels, groups)
    for i, t in ipairs(FM.TableTabs) do
        local tab = f.Tabs[i]
        tab.tabId = t.id
        function tab:SetShown(on) self.shown = on end
    end
    H.eq(FM.TableTabStrip.Refresh(f), true, "the first time")
    H.eq(FM.TableTabStrip.Refresh(f), false, "nothing changed")
    FM.SetTableTabFont("small")
    H.eq(FM.TableTabStrip.Refresh(f), true, "another font")
    FM.SetTableTabSize("large")
    H.eq(FM.TableTabStrip.Refresh(f), true, "another size")
    H.eq(f.Tabs[1].scale, 1.15, "Large's scale")
end)

-- ForeverFreeMarket ui/Filters.lua: the filters dialog of the market table (FRV-89; the Flip tab's from 1.74, FRV-259, to
-- 1.88), kept in step by the table, and the filter row's controls (FRV-326: Craft's, Learn's and Flip's main filters).
-- Rule: the dialog is shown while the table wants it (its "Filters" button was clicked and it was
-- not closed since) on a tab with filters; a change of an option or a tab switch shows it again with that tab's set,
-- a tab without filters hides it until you are back; closing it yourself (X, Esc) is the only thing that ends the
-- table's wish. The client creates a frame shown, so the stub frames here start shown too.

local H = require("harness")
local Dropdown = require("dropdown")

local FILES = { "core/Core.lua", "ui/Layers.lua", "ui/Filters.lua" }

-- The AddOn with the table's side of the dialog: view.open = the table wants it, a change renders again
local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    local create = env.CreateFrame
    env.CreateFrame = function(kind, name, ...)
        local f = create(kind, name, ...)
        f.shown = true -- as the client creates it
        if name then env[name] = f end
        -- enabled until disabled, as in the client (the options greyed out, FRV-209)
        f.SetEnabled = function(self, on) self.enabled = on and true or false end
        f.IsEnabled = function(self) return self.enabled ~= false end
        return f
    end
    local view = { open = false, tab = "picks" }
    FM.TextCheck = function(parent, text)
        local c = env.CreateFrame("CheckButton", nil, parent)
        c.label = parent:CreateFontString()
        c.label:SetText(text)
        c.Fit = function() end
        return c
    end
    FM.FiltersWanted = function() return view.open end
    FM.FiltersDialogClosed = function() view.open = false end
    -- the table renders again after a change: the dialog follows
    FM.TableFiltersChanged = function() FM.FiltersDialogSync(view.tab) end
    return FM, env, view
end

H.test("filters dialog: the first open stays open through renders and tab switches", function()
    local FM, env, view = Load()
    view.open = true
    FM.FiltersDialogSync("picks")
    H.eq(FM.FiltersDialogShown(), true, "open on Picks")
    H.eq(view.open, true, "creating it is no close")
    FM.FiltersDialogSync("picks")
    H.eq(FM.FiltersDialogShown(), true, "still open after the next render")
    FM.FiltersDialogSync("latest")
    H.eq(FM.FiltersDialogShown(), true, "a tab switch shows Craft's filters")
end)

H.test("filters dialog: a tab without filters hides it until you are back, closing it ends it", function()
    local FM, env, view = Load()
    view.open = true
    FM.FiltersDialogSync("picks")
    FM.FiltersDialogSync(nil)
    H.eq(FM.FiltersDialogShown(), false, "hidden on Vendor")
    H.eq(view.open, true, "the table still wants it")
    FM.FiltersDialogSync("learn")
    H.eq(FM.FiltersDialogShown(), true, "back on Learn")
    env.ForeverMarketFilters:Hide() -- its X, or Esc
    H.eq(view.open, false, "you closed it")
    FM.FiltersDialogSync("learn")
    H.eq(FM.FiltersDialogShown(), false, "the next render leaves it closed")
end)

-- FRV-209: Exclude crafting above Exclude vendor flips, Exclude AH flips below it, both Picks only. In Picks' dialog the
-- options for crafting (Include not learned recipes and its children, Exclude stock for crafting) are off while Exclude
-- crafting is checked. FRV-277: no global set, so no "(Picks only)" style marks and no "Used by" subtitle anywhere
local function RowOf(env, key)
    for _, row in ipairs(env.ForeverMarketFilters.rows) do
        if row.opt.key == key then return row end
    end
end

local function Enabled(row)
    return (row.check or row.box or row.dropdown):IsEnabled()
end

H.test("filters dialog: the two new options sit around Exclude vendor flips, Picks only", function()
    local FM, env, view = Load()
    view.open = true
    FM.FiltersDialogSync("picks")
    local order = {}
    for _, row in ipairs(env.ForeverMarketFilters.rows) do order[#order + 1] = row.opt.key end
    local at = {}
    for i, key in ipairs(order) do at[key] = i end
    -- FRV-291: Skill up and Exclude stock for crafting between them, under Exclude crafting; FRV-364: Crafting diversity
    -- first under it
    H.same({ at.noCraft + 1, at.noCraft + 2, at.noCraft + 3, at.noCraft + 4 },
        { at.craftDiversity, at.skillUp, at.noStock, at.noVendor },
        "Exclude crafting, its Crafting diversity, Skill up and Exclude stock for crafting, then Exclude vendor flips")
    H.eq(at.noVendor + 1, at.noFlip, "Exclude AH flips right below it")
    H.eq(RowOf(env, "noCraft").label:GetText(), "Exclude crafting", "Picks' own dialog: no mark")
    view.tab = "latest"
    FM.FiltersDialogSync("latest")
    H.eq(RowOf(env, "noCraft").label:IsShown(), false, "not on Craft")
    H.eq(RowOf(env, "noFlip").label:IsShown(), false, "nor Exclude AH flips")
    H.eq(env.ForeverMarketFilters.title:GetText(), "Craft filters", "Craft's own set")
    for _, row in ipairs(env.ForeverMarketFilters.rows) do
        H.eq(tostring(row.label:GetText()):find("(", 1, true), nil, row.opt.key .. ": no tab mark")
    end
    H.eq(env.ForeverMarketFilters.used, nil, "no subtitle of the tabs that use a set")
end)

H.test("filters dialog: Exclude crafting greys out the options for crafting in Picks' own dialog only", function()
    local FM, env, view = Load()
    view.open = true
    FM.FiltersDialogSync("picks")
    local craftOnly = { "learn", "overSkill", "overSkillCap", "noStock", "skillUp" }
    for _, key in ipairs(craftOnly) do H.eq(Enabled(RowOf(env, key)), true, key .. " on by default") end
    FM.FilterSet("picks").noCraft = true
    FM.FiltersDialogSync("picks")
    for _, key in ipairs(craftOnly) do H.eq(Enabled(RowOf(env, key)), false, key .. " off with Exclude crafting") end
    H.eq(Enabled(RowOf(env, "noVendor")), true, "Exclude vendor flips stays on")
    H.eq(Enabled(RowOf(env, "noListed")), true, "Exclude already listed items stays on")
    -- Craft's own dialog: Picks' Exclude crafting does not reach it
    view.tab = "latest"
    FM.FiltersDialogSync("latest")
    for _, key in ipairs({ "learn", "overSkill", "overSkillCap" }) do H.eq(Enabled(RowOf(env, key)), true, key .. " on in Craft's dialog") end
end)

-- The dialog measured: label positions, sizes, checks and text widths (6 px a character, colour codes left out) kept,
-- where the stubs make them no-ops
local function LoadMeasured()
    local FM, env, view = Load()
    local create = env.CreateFrame
    env.CreateFrame = function(...)
        local f = create(...)
        f.SetPoint = function(self, ...) self.pt = { ... } end
        f.ClearAllPoints = function() end
        f.SetSize = function(self, w, h) self.w, self.h = w, h end
        f.SetChecked = function(self, on) self.checked = on and true or false end
        f.GetChecked = function(self) return self.checked end
        f.GetStringWidth = function(self)
            local text = tostring(self.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            return #text * 6
        end
        return f
    end
    return FM, env, view
end

-- FRV-259: Exclude dip flips right below Exclude AH flips, checked by default; FRV-261: not indented and always
-- clickable, also while Exclude AH flips is checked (it still decides the Flip tab); on the Flip tab's own filters it
-- stands alone at the top
H.test("filters dialog: Exclude dip flips sits below Exclude AH flips, not indented, always clickable, on by default", function()
    local FM, env, view = LoadMeasured()
    view.open = true
    FM.FiltersDialogSync("picks")
    local at = {}
    for i, row in ipairs(env.ForeverMarketFilters.rows) do at[row.opt.key] = i end
    H.eq(at.noFlip + 1, at.noDip, "right below Exclude AH flips")
    local flip, dip = RowOf(env, "noFlip"), RowOf(env, "noDip")
    -- (FRV-456: in the right column of Picks' two, at its left edge as Exclude vendor flips)
    local edge = RowOf(env, "noVendor").label.pt[4]
    H.same({ flip.label.pt[4], dip.label.pt[4] }, { edge, edge }, "not indented: both at the column's left edge")
    H.eq(dip.label:GetText(), "Exclude dip flips", "Picks' own dialog: no mark")
    H.eq(dip.check:GetChecked(), true, "checked by default")
    H.eq(Enabled(dip), true, "on while Exclude AH flips is unchecked")
    -- Exclude AH flips checked: still clickable, its value its own
    FM.FilterSet("picks").noDip = false
    FM.FilterSet("picks").noFlip = true
    FM.FiltersDialogSync("picks")
    H.eq(Enabled(dip), true, "still clickable with Exclude AH flips checked")
    H.same({ dip.check:GetChecked(), FM.FilterSet("picks").noDip }, { false, false }, "its own value shown")
    -- the Flip tab has no dialog since FRV-326: its filters are in the filter row
    H.eq(FM.FiltersInDialog("flips"), false, "no Filters button on Flip")
    H.same(FM.FILTER_ROW.flips, { "noDip", "noVendor", "noFlip" }, "Flip's row: Exclude dip, vendor and AH flips")
end)

-- FRV-260: a money row's width counts the g / s / c after its boxes: the "c" of "Listed items value threshold" stays
-- inside the frame
H.test("filters dialog: the window is wide enough for the copper label of the money row", function()
    local FM, env, view = LoadMeasured()
    view.open = true
    FM.FiltersDialogSync("picks")
    local row = RowOf(env, "listedValue")
    local right = row.label.pt[4] + row.label:GetStringWidth()
    for i, b in ipairs(row.boxes) do right = right + 10 + (i == 1 and 28 or 20) + 2 + b.coin:GetStringWidth() end
    H.eq(env.ForeverMarketFilters.w >= right + 14, true, "the frame reaches past the copper label: "
        .. tostring(env.ForeverMarketFilters.w) .. " against " .. right)
end)

-- FRV-291, FRV-290: "Profitable" first on Craft (checked by default) and on Learn (unchecked), the same words; "Skill
-- up" last on Craft, a dropdown of Gray to Orange; on Picks Skill up and Exclude stock for crafting sit indented under
-- Exclude crafting and are off while it is checked; a choice in the dropdown applies to the tab shown
local function Shown(env)
    local keys = {}
    for _, row in ipairs(env.ForeverMarketFilters.rows) do
        if row.label:IsShown() then keys[#keys + 1] = row.opt.key end
    end
    return keys
end

H.test("filters dialog: Craft and Learn keep their other filters, Skill up indented on Picks", function()
    local FM, env, view = LoadMeasured()
    view.open = true
    view.tab = "latest"
    FM.FiltersDialogSync("latest")
    -- FRV-326: Profitable and Skill up moved into Craft's filter row
    local keys = Shown(env)
    H.eq(keys[1], "learn", "Include not learned recipes first on Craft")
    H.same({ RowOf(env, "profitable").label:IsShown(), RowOf(env, "skillUp").label:IsShown() }, { false, false },
        "no Profitable or Skill up in Craft's dialog")
    view.tab = "learn"
    FM.FiltersDialogSync("learn")
    keys = Shown(env)
    H.eq(keys[1], "overLevel", "Over character level first on Learn")
    H.eq(RowOf(env, "learnProfitable").label:IsShown(), false, "no Profitable in Learn's dialog")
    H.eq(RowOf(env, "skillUp").label:IsShown(), false, "no Skill up on Learn")
    view.tab = "picks"
    FM.FiltersDialogSync("picks")
    H.eq(RowOf(env, "learnProfitable").label:IsShown() or RowOf(env, "profitable").label:IsShown(), false, "no Profitable on Picks")
    H.eq(RowOf(env, "skillUp").label:IsShown(), true, "Picks keeps Skill up in its dialog")
    local edge = RowOf(env, "noCraft").label.pt[4]
    H.same({ RowOf(env, "skillUp").label.pt[4], RowOf(env, "noStock").label.pt[4] },
        { edge + 18, edge + 18 }, "Skill up and Exclude stock for crafting indented under Exclude crafting")
    H.eq(Enabled(RowOf(env, "skillUp")), true, "on while Exclude crafting is unchecked")
    FM.FilterSet("picks").noCraft = true
    FM.FiltersDialogSync("picks")
    H.same({ Enabled(RowOf(env, "skillUp")), Enabled(RowOf(env, "noStock")) }, { false, false }, "both off with Exclude crafting")
    -- which tabs still have a dialog (the Filters button)
    H.same({ FM.FiltersInDialog("picks"), FM.FiltersInDialog("latest"), FM.FiltersInDialog("learn"), FM.FiltersInDialog("farm"),
        FM.FiltersInDialog("flips"), FM.FiltersInDialog("sell") }, { true, true, true, true, false, false }, "Picks, Craft, Learn and Farm")
end)

-- FRV-364: "Crafting diversity" sits first under Exclude crafting (indented, above Skill up), a 2 digit box with 8 by
-- default, Picks only, off while Exclude crafting is checked; a value typed in applies to Picks' set (0 or empty: 0)
H.test("filters dialog: Crafting diversity under Exclude crafting, above Skill up, 8 by default", function()
    local FM, env, view = LoadMeasured()
    local create = env.CreateFrame
    env.CreateFrame = function(...) -- the boxes keep their hooks (the stubs drop them)
        local f = create(...)
        f.HookScript = function(self, script, fn)
            self.hooks = self.hooks or {}
            self.hooks[script] = fn
        end
        return f
    end
    local changed
    FM.TableFiltersChanged = function(setName)
        changed = setName
        FM.FiltersDialogSync(view.tab)
    end
    view.open = true
    FM.FiltersDialogSync("picks")
    local row = RowOf(env, "craftDiversity")
    local edge = RowOf(env, "noCraft").label.pt[4]
    H.same({ row.label:GetText(), row.label.pt[4], RowOf(env, "skillUp").label.pt[4] }, { "Crafting diversity", edge + 18,
        edge + 18 }, "indented under Exclude crafting like Skill up")
    H.eq(row.box.text, "12", "12 by default (FRV-453)")
    H.eq(Enabled(row), true, "on while Exclude crafting is unchecked")
    FM.FilterSet("picks").noCraft = true
    FM.FiltersDialogSync("picks")
    H.eq(Enabled(row), false, "off with Exclude crafting")
    FM.FilterSet("picks").noCraft = false
    FM.FiltersDialogSync("picks")
    row.box.text = ""
    row.box.hooks.OnEditFocusLost(row.box)
    H.same({ FM.FilterSet("picks").craftDiversity, changed }, { 0, "picks" }, "emptied: no limit, the plan follows")
    for _, tab in ipairs({ "latest", "learn", "farm" }) do
        view.tab = tab
        FM.FiltersDialogSync(tab)
        H.eq(RowOf(env, "craftDiversity").label:IsShown(), false, "not on " .. tab)
    end
end)

-- FRV-389, FRV-587: under "Exclude already listed items" one line of text, then the four thresholds in this order, each
-- always there with a box of its own (the settings page's Thresholds group until 1.172): ticked it is used, unticked its
-- value's box is grey and keeps its value. A tick saves the setting and plans again; all of it is grey, also their
-- boxes, while the option is unchecked
local LISTED = { { key = "listedCount", use = "tableListedCountOn", on = true, label = "at least", suffix = "units," },
    { key = "listedValue", use = "tableListedValueOn", on = false, label = "worth at least" },
    { key = "listedShare8", use = "tableListedShare8On", on = true, label = "at least", suffix = "% of its C/8h" },
    { key = "listedShare24", use = "tableListedShare24On", on = false, label = "at least", suffix = "% of its C/24h" } }

H.test("filters dialog: the four thresholds of Exclude already listed items, each with a box of its own", function()
    local FM, env, view = LoadMeasured()
    local changed = {}
    FM.TableFiltersChanged = function(setName)
        changed[#changed + 1] = setName
        FM.FiltersDialogSync(view.tab)
    end
    view.open = true
    FM.FiltersDialogSync("picks")
    local at = {}
    for i, key in ipairs(Shown(env)) do at[key] = i end
    H.eq(at.listedNote, at.noListed + 1, "the line of text right under the option")
    H.eq(RowOf(env, "listedNote").label:GetText(), "once your auctions of it reach every ticked threshold:", "what it says")
    local s, picks = FM.GetSettings(), FM.FilterSet("picks")
    local tall = env.ForeverMarketFilters.h
    for i, want in ipairs(LISTED) do
        local row = RowOf(env, want.key)
        H.eq(at[want.key], at.noListed + 1 + i, want.key .. " in its place")
        H.same({ row.label:GetText(), row.suffix and row.suffix:GetText(), row.use:GetChecked(), s[want.use] },
            { want.label, want.suffix, want.on, want.on }, want.key .. ": its words and its box's default")
        H.eq(row.label.pt[4], RowOf(env, "noListed").label.pt[4] + 18 + 24, want.key .. ": indented, past its box")
        H.eq(FM.FilterRowPresent("picks", want.key), true, want.key .. " is there, ticked or not")
        H.eq(FM.FilterRowPresent("latest", want.key), false, "not on Craft")
        -- Exclude already listed items is unchecked by default: everything under it is grey
        H.eq(row.use:IsEnabled(), false, want.key .. ": its box grey while the option is unchecked")
    end
    H.eq(FM.FilterRowPresent("latest", "listedNote"), false, "nor the line of text")
    H.eq(FM.FilterRowPresent("flips", "noDip"), false, "a filter row's option has no dialog row")
    picks.noListed = true
    picks.listedShare24 = 7
    FM.FiltersDialogSync("picks")
    for _, want in ipairs(LISTED) do
        local row = RowOf(env, want.key)
        local box = row.box or row.boxes[1]
        H.same({ row.use:IsEnabled(), box:IsEnabled() }, { true, want.on }, want.key .. ": its value only while it is ticked")
        row.use.checked = not want.on
        row.use.scripts.OnClick(row.use)
        H.eq(s[want.use], not want.on, want.key .. ": the click saves its setting")
        H.same({ row.use:GetChecked(), box:IsEnabled() }, { not want.on, not want.on }, want.key .. ": the value's box follows")
    end
    H.same(changed, { "picks", "picks", "picks", "picks" }, "each planned the picks again")
    H.eq(env.ForeverMarketFilters.h, tall, "no row comes or goes")
    H.same({ picks.listedShare24, RowOf(env, "listedShare24").box.text }, { 7, "7" }, "its value stayed")
    H.same({ picks.listedCount, picks.listedShare8 }, { 1, 15 }, "unticked: their values stay")
end)

-- FRV-1087: the line of text and the tooltips follow the choice of Settings > Picks, at the next draw
local function TipOf(env, frame)
    local lines = {}
    local function Nothing() end
    env.GameTooltip = { SetOwner = Nothing, Show = Nothing, Hide = Nothing, AddLine = function(_, text) lines[#lines + 1] = text end }
    env.IsShiftKeyDown = function() return true end -- a box's tooltip shows while Shift is held
    frame.scripts.OnEnter(frame)
    return table.concat(lines, "\n")
end

H.test("filters dialog: Exclude already listed items says whether all ticked thresholds must apply or one (FRV-1087)", function()
    local FM, env, view = LoadMeasured()
    view.open = true
    FM.FiltersDialogSync("picks")
    local note, option, count = RowOf(env, "listedNote").label, RowOf(env, "noListed").check, RowOf(env, "listedCount")
    local value = RowOf(env, "listedValue").boxes[1]
    H.eq(note:GetText(), "once your auctions of it reach every ticked threshold:", "all by default")
    H.eq(TipOf(env, option):find("reach every ticked threshold below", 1, true) ~= nil, true, "the option's tooltip")
    H.eq(TipOf(env, option):find("Settings > Picks", 1, true) ~= nil, true, "where to change it")
    H.eq(TipOf(env, count.box):find("the item is never left out", 1, true) ~= nil, true, "the count is a minimum")
    H.eq(TipOf(env, value):find("a minimum too", 1, true) ~= nil, true, "so is the value")
    FM.GetSettings().tableListedLogic = "any"
    FM.FiltersDialogSync("picks") -- the page's change draws the table, which brings the dialog along
    H.eq(note:GetText(), "once your auctions of it reach at least one ticked threshold:", "the open dialog follows")
    H.eq(TipOf(env, option):find("reach at least one ticked threshold below", 1, true) ~= nil, true, "the option's tooltip")
    H.eq(TipOf(env, count.box):find("never left out", 1, true), nil, "the count is no minimum")
    H.eq(TipOf(env, value):find("minimum", 1, true), nil, "nor the value")
    FM.FiltersRestoreDefaults("picks")
    H.eq(FM.GetSettings().tableListedLogic, "any", "Restore defaults leaves the choice of the settings page")
end)

H.test("filters dialog: a second number of units for items that stack (FRV-1122)", function()
    local FM, env, view = LoadMeasured()
    local create = env.CreateFrame
    env.CreateFrame = function(...) -- the boxes keep their hooks (the stubs drop them)
        local f = create(...)
        f.HookScript = function(self, script, fn)
            self.hooks = self.hooks or {}
            self.hooks[script] = fn
        end
        return f
    end
    local changed = 0
    FM.TableFiltersChanged = function()
        changed = changed + 1
        FM.FiltersDialogSync(view.tab)
    end
    view.open = true
    FM.FiltersDialogSync("picks")
    local row, picks, s = RowOf(env, "listedCount"), FM.FilterSet("picks"), FM.GetSettings()
    H.same({ row.label:GetText(), row.box.text, row.suffix:GetText(), row.box2.text, row.suffix2:GetText() },
        { "at least", "1", "units,", "", "of an item that stacks" }, "the row, its second number empty")
    H.eq(row.box2:IsEnabled(), false, "grey while the option is unchecked")
    picks.noListed = true
    FM.FiltersDialogSync("picks")
    H.eq(row.box2:IsEnabled(), true, "on with the row's box")
    H.eq(TipOf(env, row.box2):find("gear: 5, food and leather: 200", 1, true) ~= nil, true, "its tooltip gives an example")
    local function Type(text)
        row.box2.text = text
        row.box2.hooks.OnEditFocusLost(row.box2)
    end
    Type("200")
    H.same({ picks.listedCountStack, picks.listedCount, row.box2.text, changed }, { 200, 1, "200", 1 }, "saved on its own, the plan follows")
    Type("0")
    H.same({ picks.listedCountStack, row.box2.text }, { 0, "" }, "0 is none: an empty box")
    Type("150")
    s.tableListedCountOn = false
    FM.FiltersDialogSync("picks")
    H.same({ row.box:IsEnabled(), row.box2:IsEnabled(), picks.listedCountStack }, { false, false, 150 },
        "the row's box switches both, the value stays")
    H.eq(FM.FilterRowPresent("picks", "listedCountStack"), true, "Picks' dialog holds it")
    FM.FiltersRestoreDefaults("picks")
    H.same({ picks.listedCountStack, row.box2.text }, { 0, "" }, "Restore defaults empties it")
    view.tab = "latest"
    FM.FiltersDialogSync("latest")
    H.same({ row.box2:IsShown(), row.suffix2:IsShown() }, { false, false }, "not on Craft")
end)

-- FRV-622: whose stock a craft uses, right above whose gold it spends; off while no stock is used at all
H.test("filters dialog: Stock of all characters above Gold of all characters, off with Exclude stock for crafting", function()
    local FM, env, view = LoadMeasured()
    view.open = true
    FM.FiltersDialogSync("picks")
    local keys = Shown(env)
    H.same({ keys[#keys - 2], keys[#keys - 1] }, { "allStock", "allGold" }, "the last two rows of the right column")
    local row = RowOf(env, "allStock")
    H.same({ row.label:GetText(), Enabled(row), FM.FilterSet("picks").allStock }, { "Stock of all characters", true, false },
        "unchecked by default")
    FM.FilterSet("picks").noStock = true
    FM.FiltersDialogSync("picks")
    H.eq(Enabled(row), false, "greyed: the plan buys every material")
    FM.FilterSet("picks").noStock = false
    FM.FiltersDialogSync("picks")
    H.eq(Enabled(row), true, "back")
end)

-- A dropdown whose menu the test can open: its generator and its selection text kept
local function MenuFrames(env)
    local create = env.CreateFrame
    env.CreateFrame = function(...)
        local f = create(...)
        f.SetupMenu = function(self, gen) self.gen = gen end
        f.SetSelectionText = function(self, fn) self.selection = fn end
        return f
    end
end

local function Radios(dd)
    local radios = {}
    dd.gen(nil, { CreateRadio = function(_, text, IsSelected, SetSelected, value)
        radios[#radios + 1] = { text = text, IsSelected = IsSelected, SetSelected = SetSelected, value = value }
    end })
    return radios
end

H.test("filters dialog: Skill up's dropdown lists Gray to Orange and a choice applies to Picks' own set", function()
    local FM, env, view = Load()
    MenuFrames(env)
    local changed
    FM.TableFiltersChanged = function(setName) changed = setName end
    view.open, view.tab = true, "picks"
    FM.FiltersDialogSync("picks")
    local radios = Radios(RowOf(env, "skillUp").dropdown)
    local values = {}
    for i, r in ipairs(radios) do values[i] = r.value end
    H.same(values, { 0, 1, 2, 3 }, "Gray, Green, Yellow, Orange")
    H.eq(radios[1].IsSelected(0), true, "Gray by default")
    radios[3].SetSelected(2)
    H.same({ FM.FilterSet("picks").skillUp, changed }, { 2, "picks" }, "Yellow on Picks, the plan follows")
    H.eq(FM.FilterSet("latest").skillUp, 0, "Craft keeps its own")
end)

H.test("a dropdown's menu is made again only when an entry, the selection or the button's text changed (FRV-1218)", function()
    local FM = Load()
    local made, text = 0, "Mine"
    local entries, on = { "Gray", "Green" }, 1
    local dd = { GenerateMenu = function() made = made + 1 end }
    dd.menuGenerator = function(_, root)
        if root.SetScrollMode then root:SetScrollMode(400) end
        for i, entry in ipairs(entries) do
            local radio = root:CreateRadio(entry, function(value) return value == on end, function() error("never called") end, i)
            if radio and radio.SetTooltip then radio:SetTooltip(function() end) end
        end
        root:CreateButton("Forget"):CreateTitle("Sure?")
    end
    dd.selectionFunc = function() return text end
    local function Made()
        local before = made
        FM.MenuFollow(dd)
        return made - before
    end
    H.same({ Made(), Made(), Made() }, { 1, 0, 0 }, "made once")
    on = 2 -- a setting changed elsewhere
    H.same({ Made(), Made() }, { 1, 0 }, "another selection")
    entries = { "Gray", "Green", "Yellow" }
    H.same({ Made(), Made() }, { 1, 0 }, "one entry more")
    entries[3] = "Orange"
    H.same({ Made(), Made() }, { 1, 0 }, "an entry's text")
    text = "Theirs"
    H.same({ Made(), Made() }, { 1, 0 }, "the button's own text")
    -- a menu that cannot be told beforehand is made each time, as before
    dd.menuGenerator = function() error("unknown") end
    H.same({ Made(), Made() }, { 1, 1 }, "in doubt made again")
    dd.GenerateMenu = nil
    FM.MenuFollow(dd) -- (a client without it)
end)

-- FRV-326: the main filters of Craft, Learn and Flip sit in the table's filter row, right of Rarities in their order;
-- the same keys and sets as the dialog, a change applies at once to the tab shown; a tab without them shows none
local function FilterRow(FM, env)
    local f = env.CreateFrame("Frame")
    f.search = env.CreateFrame("EditBox")
    FM.FilterRowCreate(f)
    return f
end

H.test("filter row: Craft's Profitable and Skill up right of Rarities, in that order, with their values", function()
    local FM, env = LoadMeasured()
    MenuFrames(env)
    local changed
    FM.TableFiltersChanged = function(setName) changed = setName end
    local f = FilterRow(FM, env)
    local rarities = env.CreateFrame("DropdownButton")
    local last = FM.FilterRowLayout(f, "latest", rarities)
    local profitable, skillUp = FM.FilterRowControl("profitable"), FM.FilterRowControl("skillUp")
    H.same({ profitable.label:IsShown(), skillUp.label:IsShown(), skillUp.dropdown:IsShown() }, { true, true, true }, "both shown")
    H.eq(profitable.label.pt[2], rarities, "Profitable right of Rarities")
    H.eq(skillUp.label.pt[2], profitable.check, "Skill up right of Profitable")
    H.eq(last, skillUp.dropdown, "the last control: Skill up's dropdown")
    H.eq(profitable.label:GetText(), "Profitable", "its label")
    H.eq(profitable.check:GetChecked(), true, "Craft's Profitable checked by default")
    H.eq(FM.FilterRowControl("learnProfitable").label:IsShown(), false, "not Learn's")
    for _, key in ipairs({ "noDip", "noVendor", "noFlip" }) do H.eq(FM.FilterRowControl(key).check:IsShown(), false, key .. " not on Craft") end
    -- a click: Craft's own set, the table follows; Learn's stays
    profitable.check.checked = false
    profitable.check.scripts.OnClick(profitable.check)
    H.same({ FM.FilterSet("latest").profitable, changed }, { false, "latest" }, "unchecked on Craft")
    H.eq(FM.FilterSet("learn").learnProfitable, false, "Learn's own value untouched")
    local radios = Radios(skillUp.dropdown)
    H.eq(#radios, 4, "Gray to Orange")
    radios[4].SetSelected(3)
    H.same({ FM.FilterSet("latest").skillUp, FM.FilterSet("picks").skillUp }, { 3, 0 }, "Orange on Craft, Picks keeps its own")
    H.eq(skillUp.dropdown.selection(), FM.SkillUpName and FM.SkillUpName(3) or "3", "the dropdown names Craft's choice")
    -- a value saved before carries over: Learn's Profitable checked shows checked
    FM.FilterSet("learn").learnProfitable = true
    FM.FilterRowLayout(f, "learn", rarities)
    local learn = FM.FilterRowControl("learnProfitable")
    H.same({ learn.label:IsShown(), learn.check:GetChecked(), learn.label.pt[2] }, { true, true, rarities }, "Learn: its own, checked, right of Rarities")
    H.eq(profitable.label:IsShown(), false, "Craft's hidden on Learn")
    -- a tab without row filters, and the graph: none shown
    H.eq(FM.FilterRowLayout(f, "picks", rarities), nil, "Picks: none (its row is full)")
    H.eq(learn.check:IsShown(), false, "hidden on Picks")
    FM.FilterRowLayout(f, nil)
    H.eq(skillUp.dropdown:IsShown(), false, "none without a tab")
end)

H.test("filter row: Skill up's dropdown says the tab's choice, also after Blizzard wrote another one itself (FRV-1351)", function()
    local FM, env = LoadMeasured()
    local create = env.CreateFrame
    env.CreateFrame = function(kind, ...)
        local f = create(kind, ...)
        return kind == "DropdownButton" and Dropdown.Client(f) or f
    end
    local f = FilterRow(FM, env)
    local rarities = env.CreateFrame("DropdownButton")
    local dd = FM.FilterRowControl("skillUp").dropdown
    local function Draw()
        FM.FilterRowLayout(f, "latest", rarities)
        return dd:GetText()
    end
    FM.FilterSet("latest").skillUp = 0
    local gray = Draw()
    FM.FilterSet("latest").skillUp = 2
    local yellow = Draw()
    H.eq(gray ~= yellow, true, "two texts")
    local made = dd.made
    Draw()
    H.eq(dd.made, made, "nothing changed: no menu is made")
    FM.FilterRowLayout(f, "picks", rarities) -- hidden
    FM.FilterSet("latest").skillUp = 0
    dd:Shown()
    H.eq(dd:GetText(), gray, "Blizzard's own text")
    FM.FilterSet("latest").skillUp = 2
    H.eq(Draw(), yellow, "the choice of the last draw again")
end)

H.test("filter row: Flip's Exclude dip, vendor and AH flips right of Rarities, each tab its own values", function()
    local FM, env = LoadMeasured()
    local changed
    FM.TableFiltersChanged = function(setName) changed = setName end
    local f = FilterRow(FM, env)
    local rarities = env.CreateFrame("DropdownButton")
    local last = FM.FilterRowLayout(f, "flips", rarities)
    local dip, vendor, ah = FM.FilterRowControl("noDip"), FM.FilterRowControl("noVendor"), FM.FilterRowControl("noFlip")
    H.same({ dip.label.pt[2], vendor.label.pt[2], ah.label.pt[2], last }, { rarities, dip.check, vendor.check, ah.check },
        "in a row after Rarities")
    H.same({ dip.check:GetChecked(), vendor.check:GetChecked(), ah.check:GetChecked() }, { true, false, false },
        "Exclude dip flips on by default, the other two off")
    vendor.check.checked = true
    vendor.check.scripts.OnClick(vendor.check)
    H.same({ FM.FilterSet("flips").noVendor, FM.FilterSet("picks").noVendor, changed }, { true, false, "flips" },
        "Flip's own Exclude vendor flips; Picks keeps its own")
end)

-- FRV-456: more than 12 rows stand in two columns, split between whole groups (a parent never apart from its children),
-- read down the left column and then the right one; the dialog grows wider, not taller. Picks' dialog: Include not learned
-- recipes, Include not learned crafting stations and Exclude crafting with their children on the left, Exclude vendor
-- flips and the rest on the right (FRV-587's five rows under Exclude already listed items moved the split). 12 rows or
-- fewer stay one column
H.test("filters dialog: more than 12 rows in two columns, a parent with its children", function()
    local FM, env, view = LoadMeasured()
    view.open = true
    FM.FiltersDialogSync("picks")
    local w = env.ForeverMarketFilters
    local rows = Shown(env)
    H.eq(#rows > 12, true, "Picks' dialog has more than 12 rows: " .. #rows)
    local leftX = RowOf(env, "learn").label.pt[4]
    local function Col(key) return RowOf(env, key).label.pt[4] >= RowOf(env, "noVendor").label.pt[4] and "right" or "left" end
    H.eq(leftX, 14, "Include not learned recipes at the left edge")
    H.eq(RowOf(env, "noVendor").label.pt[4] > 200, true, "Exclude vendor flips starts the right column")
    H.same({ RowOf(env, "learn").label.pt[5], RowOf(env, "noVendor").label.pt[5] }, { -(30 + 13), -(30 + 13) },
        "both columns start below the title")
    for _, key in ipairs({ "learn", "overSkill", "overSkillCap", "stations", "stationOverSkill", "noCraft", "craftDiversity",
        "skillUp", "noStock", "keepEdits" }) do
        H.eq(Col(key), "left", key .. " in the left column")
    end
    for _, key in ipairs({ "noVendor", "noFlip", "noDip", "noListed", "listedNote", "listedCount", "listedValue",
        "listedShare8", "listedShare24", "allStock", "allGold" }) do
        H.eq(Col(key), "right", key .. " in the right column")
    end
    -- the left column top to bottom, then the right one: each column's rows one below the other in the options' order;
    -- FRV-621: both end on the same row, Keep edits beside Gold of all characters, the right one with free rows above its
    -- Stock of all characters
    H.eq(RowOf(env, "keepEdits").label.pt[5], RowOf(env, "allGold").label.pt[5], "Keep edits on the row of Gold of all characters")
    local free = 0
    local lastY = {}
    for _, key in ipairs(rows) do
        local side, y = Col(key), RowOf(env, key).label.pt[5]
        if key == "allStock" then
            free = (lastY[side] - y) / 26 - 1
            H.eq(free > 0, true, "free rows above Stock of all characters: " .. free)
        elseif lastY[side] then
            H.eq(y, lastY[side] - 26, key .. " right below the row before it")
        end
        lastY[side] = y
    end
    -- as tall as its taller column
    local left, right = 0, 0
    for _, key in ipairs(rows) do
        if Col(key) == "left" then left = left + 1 else right = right + 1 end
    end
    H.eq(w.h, 30 + math.max(left, right) * 26 + 18 + 14 - 4, "as tall as its taller column and the line under it")
    H.eq(w.note.text, "These filters are this character's own", "whose filters they are (FRV-674)")
    H.eq(left, right + free, "the free rows make up the difference")
    H.eq(w.w > RowOf(env, "noVendor").label.pt[4], true, "wide enough for the right column")
    -- Craft's dialog has 12 rows or fewer: one column
    view.tab = "latest"
    FM.FiltersDialogSync("latest")
    local craftRows = Shown(env)
    H.eq(#craftRows <= 12, true, "Craft's dialog has 12 rows or fewer: " .. #craftRows)
    for _, key in ipairs(craftRows) do
        H.eq(RowOf(env, key).label.pt[4] < 14 + 3 * 18 + 1, true, key .. " in the one column")
    end
end)

-- FRV-621: Keep edits is a setting (tablePicksLockManual, on by default) in Picks' dialog: a click saves it and draws the
-- table again, no plan is made and the tab's filters stay as they are
H.test("filters dialog: Keep edits is Picks' setting, a click saves it and plans nothing", function()
    local FM, env, view = LoadMeasured()
    local planned, drawn = 0, 0
    FM.TableFiltersChanged = function() planned = planned + 1 end
    FM.RefreshTable = function() drawn = drawn + 1 end
    view.open = true
    FM.FiltersDialogSync("picks")
    local row = RowOf(env, "keepEdits")
    H.same({ row.label:GetText(), row.check:GetChecked(), Enabled(row) }, { "Keep edits", true, true }, "checked by default")
    row.check.checked = false
    row.check.scripts.OnClick(row.check)
    local s = FM.GetSettings()
    H.same({ s.tablePicksLockManual, planned, drawn, FM.FilterSet("picks").keepEdits }, { false, 0, 1, nil },
        "the setting off, the table drawn, nothing planned, nothing in the set")
    FM.FiltersDialogSync("picks")
    H.eq(row.check:GetChecked(), false, "shown unchecked")
    s.tablePicksLockManual = nil
    FM.FiltersDialogSync("picks")
    H.eq(row.check:GetChecked(), true, "not saved: on")
    for _, tab in ipairs({ "latest", "learn", "farm" }) do
        FM.FiltersDialogSync(tab)
        H.eq(row.label:IsShown(), false, "not on " .. tab)
    end
end)

-- FRV-385: "Restore defaults" on the title line, left of the X, sets every filter of the tab's set that its dialog holds
-- and its filter row shows back to its default, as one change (FM.TableFiltersChanged once); the four thresholds of
-- "Exclude already listed items" with their own boxes too (FRV-587); the other tabs' sets and the other settings stay
H.test("filters dialog: Restore defaults sets the tab's filters back to their defaults at once, nothing else", function()
    local FM, env, view = LoadMeasured()
    local calls = {}
    FM.TableFiltersChanged = function(setName)
        calls[#calls + 1] = setName
        FM.FiltersDialogSync(view.tab)
    end
    view.open = true
    FM.FiltersDialogSync("picks")
    local w = env.ForeverMarketFilters
    local restore = w.restore
    H.eq(restore.text, "Restore defaults", "its text")
    local close = restore.pt[2]
    H.same({ restore.pt[1], restore.pt[3], close.pt[1], close.pt[2] == w, close.pt[3] }, { "RIGHT", "LEFT", "TOPRIGHT", true,
        "TOPRIGHT" }, "right next to the X at the top right")
    H.eq(type(restore.scripts.OnEnter), "function", "a tooltip on hover")
    -- Picks: checkboxes, number boxes, the Skill up dropdown and the thresholds changed, two of their boxes too
    local picks = FM.FilterSet("picks")
    picks.learn, picks.noVendor, picks.noDip, picks.noListed = false, true, false, true
    picks.overLevelCap, picks.craftDiversity, picks.listedShare8, picks.skillUp = 9, 3, 40, 2
    picks.listedValue, picks.listedShare24 = 50000, 7
    local s = FM.GetSettings()
    s.tableListedCountOn, s.tableListedValueOn, s.tableNoOutliers = false, true, false
    local craft = FM.FilterSet("latest")
    craft.profitable, craft.skillUp, craft.overSkillCap = false, 3, 20
    FM.FilterSet("learn").learnProfitable = true
    FM.FiltersDialogSync("picks")
    restore.scripts.OnClick(restore)
    H.same(calls, { "picks" }, "one change: Picks plans again once")
    for key, tabs in pairs(FM.FILTER_TABS) do
        if tabs.picks and FM.FilterRowPresent("picks", key) then
            H.eq(picks[key], FM.FILTER_DEFAULTS[key], key .. " back to its default")
        end
    end
    H.same({ picks.listedValue, picks.listedShare24 }, { 1, 5 }, "a threshold not in use gets its default too")
    H.same({ s.tableListedCountOn, s.tableListedValueOn, s.tableListedShare8On, s.tableListedShare24On },
        { true, false, true, false }, "their boxes back to count and share of C/8h")
    H.same({ RowOf(env, "learn").check.checked, RowOf(env, "overLevelCap").box.text, RowOf(env, "listedShare8").box.text },
        { true, "5", "15" }, "the dialog shows the defaults")
    H.same({ craft.profitable, craft.skillUp, craft.overSkillCap, FM.FilterSet("learn").learnProfitable }, { false, 3, 20, true },
        "the other tabs' sets are untouched")
    H.eq(s.tableNoOutliers, false, "the other settings are untouched")
    -- Keep edits (FRV-621) is in the dialog, so it comes back too, without a new plan
    local drawn = 0
    FM.RefreshTable = function() drawn = drawn + 1 end
    s.tablePicksLockManual = false
    H.eq(FM.FiltersRestoreDefaults("latest") > 0 and s.tablePicksLockManual, false, "Craft's dialog does not hold it")
    craft.profitable, craft.skillUp, craft.overSkillCap = false, 3, 20
    calls[2] = nil
    H.eq(FM.FiltersRestoreDefaults("picks"), 1, "one value")
    H.same({ s.tablePicksLockManual, drawn, #calls }, { true, 1, 1 }, "on again, the table drawn, nothing planned")
    -- Craft: its filter row's Profitable and Skill up come back too
    view.tab = "latest"
    FM.FiltersDialogSync("latest")
    restore.scripts.OnClick(restore)
    H.same(calls, { "picks", "latest" }, "Craft's set, once")
    H.same({ craft.profitable, craft.skillUp, craft.overSkillCap }, { true, 0, 10 }, "the row's filters and the dialog's")
    H.eq(picks.noVendor, false, "Picks' set as its restore left it")
    -- every value at its default already: no change, no new plan
    H.eq(FM.FiltersRestoreDefaults("latest"), 0, "nothing to restore")
    H.same(calls, { "picks", "latest" }, "no call without a change")
    -- Farm: Mob level follows your level again
    local farm = FM.FilterSet("farm")
    farm.farmMinLevel, farm.farmElites = 40, true
    H.eq(FM.FiltersRestoreDefaults("farm"), 2, "two values")
    H.same({ farm.farmMinLevel, farm.farmElites, calls[3] }, { 0, false, "farm" }, "Farm computes again")
end)

H.test("filters dialog: the title, Restore defaults and the X fit side by side on the narrowest dialog", function()
    local FM, env, view = LoadMeasured()
    view.open = true
    view.tab = "learn"
    FM.FiltersDialogSync("learn")
    local w = env.ForeverMarketFilters
    local need = 14 + w.title:GetStringWidth() + 8 + w.restoreW + 2 + 24 + 3
    H.eq(w.w >= need, true, "no overlap: " .. tostring(w.w) .. " against " .. need)
    H.eq(w.restore.w, w.restoreW, "the button as wide as measured")
end)

-- FRV-1322: Level up's own dialog: a heading with its three boxes, two of its set, and Vendor only, a setting off by default
H.test("filters dialog: Level up has a set of its own, with Sell products to vendors only", function()
    local FM, env, view = LoadMeasured()
    local calls = {}
    FM.TableFiltersChanged = function(setName)
        calls[#calls + 1] = setName
        FM.FiltersDialogSync(view.tab)
    end
    view.open, view.tab = true, "levelup"
    H.eq(FM.FiltersInDialog("levelup"), true, "a Filters button")
    FM.FiltersDialogSync("levelup")
    local w, s = env.ForeverMarketFilters, FM.GetSettings()
    H.eq(w.title:GetText(), "Level up filters", "its title")
    H.same(Shown(env), { "levelFrom", "levelVendor", "levelTrainer", "levelAH", "levelCraftOver", "levelLearnOver", "levelVendorOnly",
        "levelReset" }, "its rows in order")
    local edge = RowOf(env, "levelFrom").label.pt[4]
    H.same({ RowOf(env, "levelVendor").label.pt[4], RowOf(env, "levelAH").label.pt[4], RowOf(env, "levelCraftOver").label.pt[4] },
        { edge + 18, edge + 18, edge }, "the three under Recipes from")
    local function Checked()
        local out = {}
        for i, key in ipairs({ "levelVendor", "levelTrainer", "levelAH", "levelCraftOver", "levelLearnOver", "levelVendorOnly" }) do
            out[i] = RowOf(env, key).check.checked
        end
        return out
    end
    H.same(Checked(), { true, true, true, true, false, false }, "the defaults")
    H.eq(Enabled(RowOf(env, "levelVendor")), true, "clickable")
    -- Reset choices (FRV-1339): a button, grey while nothing is ticked by you
    local reset, chosen = RowOf(env, "levelReset").button, false
    H.same({ reset:GetText(), reset.enabled }, { "Reset choices", false }, "no choice yet")
    FM.LevelUpHasChoices = function() return chosen end
    FM.LevelUpResetChoices = function() chosen = false end
    chosen = true
    FM.FiltersDialogSync("levelup")
    H.eq(reset.enabled, true, "a choice: clickable")
    reset.scripts.OnClick(reset)
    H.same({ chosen, reset.enabled }, { false, false }, "reset, and grey again")
    local function Click(key, on)
        local c = RowOf(env, key).check
        c:SetChecked(on)
        c.scripts.OnClick(c)
    end
    Click("levelVendorOnly", true)
    H.same({ s.levelUpVendorOnly, calls[1] }, { true, "levelup" }, "saved where it was, the route follows")
    Click("levelVendorOnly", false)
    H.eq(s.levelUpVendorOnly, nil, "off: nothing saved")
    Click("levelAH", false)
    Click("levelLearnOver", true)
    Click("levelVendorOnly", true)
    H.same(Checked(), { true, true, false, true, true, true }, "changed")
    calls = {}
    H.eq(FM.FiltersRestoreDefaults("levelup"), 3, "Restore defaults: three values")
    H.same({ calls, Checked(), s.levelUpVendorOnly or false }, { { "levelup" }, { true, true, true, true, false, false }, false }, "at once, one change")
    -- the other dialogs show none of it
    for _, tab in ipairs({ "learn", "picks", "latest", "farm" }) do
        view.tab = tab
        FM.FiltersDialogSync(tab)
        for _, key in ipairs(Shown(env)) do H.eq(key:find("^level"), nil, tab .. ": " .. key) end
    end
end)

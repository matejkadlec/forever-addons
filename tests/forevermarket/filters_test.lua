-- ForeverMarket ui/Filters.lua: the filters dialog of the market table (FRV-89; the Flip tab's since 1.74, FRV-259), kept in
-- step by the table.
-- Rule: the dialog is shown while the table wants it (its "Filters" button was clicked and it was
-- not closed since) on a tab with filters; a change of an option or a tab switch shows it again with that tab's set,
-- a tab without filters hides it until you are back; closing it yourself (X, Esc) is the only thing that ends the
-- table's wish. The client creates a frame shown, so the stub frames here start shown too.

local H = require("harness")

local FILES = { "core/Core.lua", "ui/Filters.lua" }

-- The AddOn with the table's side of the dialog: view.open = the table wants it, a change renders again
local function Load()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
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
    FM.TextCheck = function(parent)
        local c = env.CreateFrame("CheckButton", nil, parent)
        c.label = parent:CreateFontString()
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
    -- FRV-291: Skill up and Exclude stock for crafting between them, under Exclude crafting
    H.same({ at.noCraft + 1, at.noCraft + 2, at.noCraft + 3 }, { at.skillUp, at.noStock, at.noVendor },
        "Exclude crafting, its Skill up and Exclude stock for crafting, then Exclude vendor flips")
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
    H.same({ flip.label.pt[4], dip.label.pt[4] }, { 14, 14 }, "not indented: both at the left edge")
    H.eq(dip.label:GetText(), "Exclude dip flips", "Picks' own dialog: no mark")
    H.eq(dip.check:GetChecked(), true, "checked by default")
    H.eq(Enabled(dip), true, "on while Exclude AH flips is unchecked")
    -- Exclude AH flips checked: still clickable, its value its own
    FM.FilterSet("picks").noDip = false
    FM.FilterSet("picks").noFlip = true
    FM.FiltersDialogSync("picks")
    H.eq(Enabled(dip), true, "still clickable with Exclude AH flips checked")
    H.same({ dip.check:GetChecked(), FM.FilterSet("picks").noDip }, { false, false }, "its own value shown")
    FM.FilterSet("picks").noFlip = false
    FM.FiltersDialogSync("picks")
    -- the Flip tab's own filters: Exclude dip flips alone, at the top
    view.tab = "flips"
    FM.FiltersDialogSync("flips")
    H.eq(env.ForeverMarketFilters.title:GetText(), "Flip filters", "the Flip tab's own set")
    H.same({ flip.label:IsShown(), dip.label:IsShown() }, { false, true }, "only Exclude dip flips")
    H.eq(dip.label.pt[4], 14, "at the top: no parent on this tab")
    H.same({ Enabled(dip), dip.check:GetChecked() }, { true, true }, "on, checked by default")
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

-- FRV-291, FRV-290: "Is profitable" first on Craft (checked by default) and on Learn (unchecked), the same words; "Skill
-- up" last on Craft, a dropdown of Gray to Orange; on Picks Skill up and Exclude stock for crafting sit indented under
-- Exclude crafting and are off while it is checked; a choice in the dropdown applies to the tab shown
local function Shown(env)
    local keys = {}
    for _, row in ipairs(env.ForeverMarketFilters.rows) do
        if row.label:IsShown() then keys[#keys + 1] = row.opt.key end
    end
    return keys
end

H.test("filters dialog: Is profitable first on Craft and Learn, Skill up last on Craft, both indented on Picks", function()
    local FM, env, view = LoadMeasured()
    view.open = true
    view.tab = "latest"
    FM.FiltersDialogSync("latest")
    local keys = Shown(env)
    H.eq(keys[1], "profitable", "Is profitable first on Craft")
    H.eq(keys[#keys], "skillUp", "Skill up last on Craft")
    H.eq(RowOf(env, "profitable").label:GetText(), "Is profitable", "its label")
    H.eq(RowOf(env, "profitable").check:GetChecked(), true, "checked by default on Craft")
    H.eq(RowOf(env, "skillUp").label.pt[4], 14, "Skill up not indented on Craft: no Exclude crafting there")
    H.eq(Enabled(RowOf(env, "skillUp")), true, "on")
    view.tab = "learn"
    FM.FiltersDialogSync("learn")
    keys = Shown(env)
    H.eq(keys[1], "learnProfitable", "Is profitable first on Learn")
    H.eq(RowOf(env, "learnProfitable").label:GetText(), "Is profitable", "the same label")
    H.eq(RowOf(env, "learnProfitable").check:GetChecked(), false, "unchecked by default on Learn")
    H.eq(RowOf(env, "skillUp").label:IsShown(), false, "no Skill up on Learn")
    H.eq(RowOf(env, "profitable").label:IsShown(), false, "nor Craft's Is profitable")
    view.tab = "picks"
    FM.FiltersDialogSync("picks")
    H.eq(RowOf(env, "learnProfitable").label:IsShown() or RowOf(env, "profitable").label:IsShown(), false, "no Is profitable on Picks")
    H.same({ RowOf(env, "noCraft").label.pt[4], RowOf(env, "skillUp").label.pt[4], RowOf(env, "noStock").label.pt[4] },
        { 14, 32, 32 }, "Skill up and Exclude stock for crafting indented under Exclude crafting")
    H.eq(Enabled(RowOf(env, "skillUp")), true, "on while Exclude crafting is unchecked")
    FM.FilterSet("picks").noCraft = true
    FM.FiltersDialogSync("picks")
    H.same({ Enabled(RowOf(env, "skillUp")), Enabled(RowOf(env, "noStock")) }, { false, false }, "both off with Exclude crafting")
end)

H.test("filters dialog: Skill up's dropdown lists Gray to Orange and a choice applies to the tab shown", function()
    local FM, env, view = Load()
    local create = env.CreateFrame
    env.CreateFrame = function(...)
        local f = create(...)
        f.SetupMenu = function(self, gen) self.gen = gen end
        f.SetSelectionText = function(self, fn) self.selection = fn end
        return f
    end
    local changed
    FM.TableFiltersChanged = function(setName) changed = setName end
    view.open, view.tab = true, "latest"
    FM.FiltersDialogSync("latest")
    local dd = RowOf(env, "skillUp").dropdown
    local radios = {}
    dd.gen(nil, { CreateRadio = function(_, text, IsSelected, SetSelected, value)
        radios[#radios + 1] = { text = text, IsSelected = IsSelected, SetSelected = SetSelected, value = value }
    end })
    local values = {}
    for i, r in ipairs(radios) do values[i] = r.value end
    H.same(values, { 0, 1, 2, 3 }, "Gray, Green, Yellow, Orange")
    H.eq(radios[1].IsSelected(0), true, "Gray by default")
    radios[3].SetSelected(2)
    H.same({ FM.FilterSet("latest").skillUp, changed }, { 2, "latest" }, "Yellow on Craft, the table follows")
    H.eq(FM.FilterSet("picks").skillUp, 0, "Picks keeps its own")
end)

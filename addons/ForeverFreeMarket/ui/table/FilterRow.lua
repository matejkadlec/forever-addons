local _, FM = ...

-- The window's widget helpers (Text, Button, FM.TextCheck), the filter row's layout and its dropdowns at the right end:
-- the Picks formula, the profession and the character
local T = FM.TableUI

local type = type
local ipairs = ipairs
local tostring = tostring
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max


---------------------------------------------------------------- frame

local function Text(parent, font, point, x, y, relative, relPoint)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetPoint(point, relative or parent, relPoint or point, x or 0, y or 0)
    return fs
end

local function Button(parent, label, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(label)
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end

-- A checkbox with its text first, like the boxes ("Invest [95]", FRV-89): the label, then the box right of it; a
-- click on the text toggles it too. Place it by its label (c.label:SetPoint), the box follows
function FM.TextCheck(parent, label, font)
    local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(22, 22)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetText(label)
    c.label = fs
    c:SetPoint("LEFT", fs, "RIGHT", 2, 0)
    local function Fit()
        local width = fs:GetStringWidth()
        if type(width) ~= "number" or width <= 0 then width = #(fs:GetText() or "") * 7 end
        c:SetHitRectInsets(-math.ceil(width) - 2, 0, 0, 0)
    end
    Fit()
    c.Fit = Fit
    -- greyed out with its text while disabled
    hooksecurefunc(c, "SetEnabled", function(self, on)
        local v = on and 1 or 0.5
        fs:SetTextColor(v, v, v)
    end)
    return c
end

-- Filter row of Picks, Craft, Learn and Farm (FRV-298): "Filters" right of the search box (FRV-89; on Learn right of its
-- list dropdown, FRV-539) where the tab has
-- filters for the dialog, Rarities right of it on Picks, Craft, Flip and Learn (FRV-278, FRV-290; on Flip right of the
-- search box), then the tab's own row filters (FRV-326, ui/RowFilters.lua: Craft's Profitable and Skill up, Learn's Is
-- profitable, Flip's Exclude dip / vendor / AH flips, Farm's Zone, By zone and Only what I measured, FRV-701, FRV-702); the dropdowns of the recipe tabs line up from Refresh to the
-- left: the character, the profession, on Picks the formula (FRV-622), on Level up the route's mode (FRV-629)
local function On(w)
    return w ~= nil and w:IsShown()
end

-- The width of one of two dropdowns that are `over` px too wide together: half of it less, at least 90; what the other
-- cannot give up without going under 90 comes off this one too, so the two never reach over their neighbour (FRV-1292:
-- the profession's entries are far longer than a character's name)
local NARROW_LEAST = 90
function FM.NarrowPair(width, other, over)
    if over <= 0 then return width end
    local half = over / 2
    local short = math_max(0, half - math_max(0, other - NARROW_LEAST))
    return math_max(NARROW_LEAST, math_floor(width - half - short))
end

-- v: the view whose filter row it is; a control its frame has none of is passed over. The tabs' row filters (ui/RowFilters.lua)
-- exist once, in the marketplace's window
local function LayoutFilters(v, tab)
    local f = v.frame
    if not f.search then return end
    -- Items and Learn: their list's dropdown right of the search box (FRV-328, FRV-539), the rest of the row right of it
    local left = f.search
    for _, name in ipairs({ "itemsList", "learnList" }) do
        local dd = f[name]
        if dd then
            dd:ClearAllPoints()
            dd:SetPoint("LEFT", f.search, "RIGHT", 12, 0)
            if dd:IsShown() then left = dd end
        end
    end
    -- Favorites has no filters: its search button takes their place
    for _, name in ipairs({ "filtersButton", "searchAll" }) do
        if f[name] then
            f[name]:ClearAllPoints()
            f[name]:SetPoint("LEFT", left, "RIGHT", 12, 0)
        end
    end
    if f.rarities then
        f.rarities:ClearAllPoints()
        if On(f.filtersButton) then
            f.rarities:SetPoint("LEFT", f.filtersButton, "RIGHT", 8, 0)
        else
            f.rarities:SetPoint("LEFT", left, "RIGHT", 14, 0)
        end
    end
    -- the tab's row filters right of Rarities (FRV-326); Level up: Target skill right of the Filters button
    -- (FRV-539, ui/LevelUp.lua)
    local last = v == T.view and FM.FilterRowLayout and FM.FilterRowLayout(f, tab and tab.id, On(f.rarities) and f.rarities
        or On(f.filtersButton) and f.filtersButton or nil) or nil -- Farm has no Rarities (FRV-701)
    last = FM.LevelUpLayout and FM.LevelUpLayout(f) or last
    local rightmost = f.refresh
    for k, name in ipairs({ "char", "prof", "formula", "levelMode" }) do
        local dd = f[name]
        if On(dd) and rightmost then
            dd:ClearAllPoints()
            dd:SetPoint("RIGHT", rightmost, "LEFT", k == 1 and -10 or -6, 0)
            dd:SetWidth(dd.fitWidth or 120)
            rightmost = dd
        end
    end
    -- the profession and the character are as wide as their longest entry, narrower where the controls left of them
    -- (Craft's row filters, Level up's Target skill) need the room
    local before = last or (On(f.rarities) and f.rarities or nil)
    local both = before and On(f.prof) and On(f.char) and rightmost
    local right, left = both and before:GetRight(), both and rightmost:GetLeft()
    if type(right) == "number" and type(left) == "number" and not FM.IsSecret(right) and not FM.IsSecret(left) then
        f.char:SetWidth(FM.NarrowPair(f.char.fitWidth or 120, f.prof.fitWidth or 120, right + 12 - left))
        f.prof:SetWidth(FM.NarrowPair(f.prof.fitWidth or 120, f.char.fitWidth or 120, right + 12 - left))
    end
    -- Upgrades: Level, Rarities, Slots, Spec, Upgrade, BIS, BCS, Set right of the search box (ui/Upgrades.lua)
    if FM.UpgradesLayoutFilters then FM.UpgradesLayoutFilters(f) end
    -- Database: Level right of Rarities (FRV-77, ui/Database.lua)
    if FM.DatabaseLayoutFilters then FM.DatabaseLayoutFilters(f) end
    -- Buy: Recent, List and Only what is left to buy right of the search box (FRV-97, ui/buy/Frames.lua)
    if FM.BuyLayoutFilters then FM.BuyLayoutFilters(f) end
end

-- The width a dropdown needs for the longest of these texts (FRV-622; the template's text starts 8 px in and ends at its
-- arrow), at least `least`, kept as dd.fitWidth: LayoutFilters sets it on every draw. A menu's own function only
-- measures: the client also runs it when the player opens the menu, with no draw after it, so a width set there would
-- undo the narrowing (FRV-1292)
local function MeasureDropdown(dd, texts, least)
    local all = table.concat(texts, "\n")
    if dd.measured == all then return end
    dd.measured = all
    local measure = dd.measure
    if not measure then
        measure = dd:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        measure:Hide()
        dd.measure = measure
    end
    local width = least
    for _, text in ipairs(texts) do
        measure:SetText(text)
        local w = measure.GetUnboundedStringWidth and measure:GetUnboundedStringWidth() or measure:GetStringWidth()
        if type(w) == "number" and not FM.IsSecret(w) then width = math_max(width, math_ceil(w) + 42) end
    end
    dd.fitWidth = width
end

-- The same, and the dropdown gets that width
local function FitDropdown(dd, texts, least)
    MeasureDropdown(dd, texts, least)
    dd:SetWidth(dd.fitWidth)
end

-- What a change of the profession or the character does: the tabs of recipes from their first row (FRV-360), the table
-- drawn; Picks has it with the next plan (FRV-673)
local function RecipesChosen()
    FM.TableFromTop("latest", "learn", "levelup", "picks")
    FM.RefreshTable()
end

-- text: a string, or a function that gives it
local function DropdownTip(dd, title, text)
    FM.TableTipHook(dd, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title)
        GameTooltip:AddLine(type(text) == "function" and text() or text, 1, 1, 1, true)
        GameTooltip:AddLine(FM.FILTER_OWN, 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end, "shift") -- a dropdown
end

-- Whether the marketplace shows Learn's Level up, whose profession is its own (FRV-1260, ui/LevelUp.lua)
local function OnLevelUp()
    return T.CurrentTab ~= nil and T.CurrentTab().levelUp == true and FM.LevelUpProf ~= nil
end

local NO_PROFESSION = "No profession"
local PROF_TIP = FM.RowChoice({ tabs = { "picks", "latest", "learn" }, label = "Profession", tip = "Only crafts and recipes of this profession, of the character left of Refresh; vendor flips and AH flips on Picks stay. The two Any profession entries set both dropdowns: this character shows every profession of one character (the one chosen there, else the one you play), all characters every profession of all of them." }).tip -- (FRV-1354: noted for the settings page's search)
local PROF_TIP_LEVEL = FM.RowChoice({ tabs = { "levelup" }, label = "Profession", tip = "The profession the route is for, one of the character left of Refresh. Level up keeps its own choice: the other tabs do not change with it." }).tip
local CHAR_TIP = FM.RowChoice({ tabs = { "picks", "latest", "learn", "levelup" }, label = "Character",
    tip = "Whose recipes count: one character's with its professions, skill, level and reputations, or All characters, where a craft counts when any of them passes the filters. Default: the character you play. Without a profession chosen, the dropdown left of it follows: Any profession (this character) or (all characters)." }).tip

-- The profession dropdown of Picks, Craft, Learn and Level up (FRV-622): the two "any" entries (FM.PROF_ANY, FRV-1292:
-- they set the character dropdown too), then every profession any of your characters has, once (FM.ProfessionChoices);
-- whose recipes count is the character dropdown's choice. On Level up only the professions of the character chosen, no
-- "any" entry, and greyed without one (FRV-1260). Under them the professions whose recipes ForeverArtisan never read (no
-- window opened on that character yet). It is one frame for all of them: every draw fills it again (ShowControls)
local function ProfDropdown(f)
    local dd = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    FitDropdown(dd, { FM.PROF_ANY[1].name }, 130)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local level = OnLevelUp()
            local function IsSelected(value)
                if not level then return FM.ProfessionEntry() == value end
                local p = FM.LevelUpProf()
                return p ~= nil and p.value == value
            end
            local function SetSelected(value)
                if level then
                    FM.SetLevelUpProf(value)
                elseif FM.SetProfessionEntry(value) then
                    RecipesChosen()
                end
            end
            local sources, char = FM.Sources(), level and FM.TableChar() or nil
            local names = {}
            local function Entry(e)
                names[#names + 1] = e.name
                root:CreateRadio(e.name, IsSelected, SetSelected, e.value)
            end
            if not level then
                for _, e in ipairs(FM.PROF_ANY) do Entry(e) end
            end
            for _, p in ipairs(FM.ProfessionChoices(sources, char)) do Entry(p) end
            dd:SetEnabled(names[1] ~= nil)
            MeasureDropdown(dd, names[1] and names or { NO_PROFESSION }, 130)
            local unread = FM.ProfessionsUnread(sources, char)
            if unread[1] and root.CreateTitle then
                root:CreateTitle("Recipes not read yet: open the window once on")
                for _, u in ipairs(unread) do
                    local who = u.current and "this character" or FM.CharacterLabel({ name = u.char, class = u.class })
                    root:CreateTitle(u.prof .. ": " .. who)
                end
            end
        end)
        -- nil: the entry selected
        if dd.SetSelectionText then
            dd:SetSelectionText(function() return OnLevelUp() and not FM.LevelUpProf() and NO_PROFESSION or nil end)
        end
    end
    DropdownTip(dd, "Profession", function() return OnLevelUp() and PROF_TIP_LEVEL or PROF_TIP end)
    return dd
end

-- Under the characters of a dropdown (the table's and the Profit tab's): "Forget <name>..." for each but the logged-in
-- one (FRV-631), a submenu that says what goes and what stays and asks once. after: what the view does then
function FM.ForgetMenu(root, after)
    if not root.CreateDivider then return end
    local divided = false
    for _, c in ipairs(FM.Characters and FM.Characters() or {}) do
        if not c.current then
            if not divided then
                root:CreateDivider()
                divided = true
            end
            local ask = root:CreateButton("Forget " .. c.name .. "...")
            if ask and ask.CreateTitle then
                ask:CreateTitle("Forget " .. c.name .. "?")
                ask:CreateTitle(FM.COLOR.WHITE .. "Deleted: its saved bags, bank, mailbox, auctions,|r")
                ask:CreateTitle(FM.COLOR.WHITE .. "gold, recipes, settings, plan and sniper budget.|r")
                ask:CreateTitle(FM.COLOR.WHITE .. "Kept: its logs and its share of Profit.|r")
                ask:CreateTitle(FM.COLOR.WHITE .. "It comes back when you log in with it.|r")
                ask:CreateButton("Yes, forget " .. c.name, function()
                    local ok, why = FM.ForgetAndSay(c.key, c.name)
                    if not ok then FM.PrintError("Failed to forget " .. c.name .. ": " .. tostring(why) .. ".") end
                    if ok and after then after() end
                end)
            end
        end
    end
end

-- The character dropdown left of Refresh (FRV-622, trade/Crafters.lua): "All characters", then each of your characters
-- of this realm and faction by name, in its class color; the logged-in one by default (nothing saved)
local function CharDropdown(f)
    local dd = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    FitDropdown(dd, { "All characters" }, 110)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(value) return FM.TableChar() == value end
            local function SetSelected(value)
                if FM.SetTableChar(value) then RecipesChosen() end
            end
            root:CreateRadio("All characters", IsSelected, SetSelected, FM.CHAR_ALL)
            local names = { "All characters" }
            for _, c in ipairs(FM.CharacterChoices()) do
                names[#names + 1] = c.name
                root:CreateRadio(FM.CharacterLabel(c), IsSelected, SetSelected, c.key)
            end
            MeasureDropdown(dd, names, 110)
            FM.ForgetMenu(root)
        end)
    end
    DropdownTip(dd, "Character", CHAR_TIP)
    dd:Hide()
    return dd
end

-- The Picks formula (FRV-369; the plan's side is FRV-368, FM.PicksFormula and theta in trade/picks/): Blizzard's
-- dropdown left of the profession's, on Picks only, its entries in this order. A change waits for the next plan (a Picks
-- input, FRV-673); the entry already chosen changes nothing. Per character through the Settings scope
FM.PICKS_FORMULA_UI = {
    order = { "optimized", "ppg", "pph" },
    name = { optimized = "Optimized profit", ppg = "Maximize PPG", pph = "Maximize PPH" },
    line = {
        optimized = "A pick must raise the plan's profit by more than half of what it adds to the plan's time. Fewer picks than Maximize PPG, most of its profit.",
        ppg = "The most profit per gold. Time does not count: more and smaller picks.",
        pph = "The most profit per hour: few, quick picks. Some gold may stay unused.",
    },
    tip = "How the plan weighs your gold against your time. Select 'Maximize PPG' if you have spare time for crafting, 'Maximize PPH' if you want to save time at the cost of profit efficiency, or 'Optimized profit' to balance between PPG and PPH.",
}

FM.RowChoice({ tabs = { "picks" }, label = "Picks formula", tip = function()
    local UI = FM.PICKS_FORMULA_UI
    local lines = { UI.tip }
    for _, value in ipairs(UI.order) do lines[#lines + 1] = UI.name[value] .. ": " .. UI.line[value] end
    return table.concat(lines, "\n")
end, choices = function()
    local names = {}
    for _, value in ipairs(FM.PICKS_FORMULA_UI.order) do names[#names + 1] = FM.PICKS_FORMULA_UI.name[value] end
    return names
end })

-- The name the dropdown shows: the formula read (an unknown saved value reads as Optimized profit)
function FM.PICKS_FORMULA_UI.Label()
    return FM.PICKS_FORMULA_UI.name[FM.PicksFormula()]
end

-- An entry chosen: saved for the next plan (FRV-673); returns whether anything changed
function FM.PICKS_FORMULA_UI.Choose(value)
    if not FM.PICKS_FORMULAS[value] or FM.PicksFormula() == value then return false end
    FM.GetSettings().tablePicksFormula = value
    FM.RefreshTable()
    return true
end

local function FormulaDropdown(f)
    local UI = FM.PICKS_FORMULA_UI
    local dd = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    local names = {}
    for _, value in ipairs(UI.order) do names[#names + 1] = UI.name[value] end
    FitDropdown(dd, names, 145) -- "Optimized profit" in full (FRV-622)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local function IsSelected(value) return FM.PicksFormula() == value end
            local function SetSelected(value) UI.Choose(value) end
            for _, value in ipairs(UI.order) do root:CreateRadio(UI.name[value], IsSelected, SetSelected, value) end
        end)
        if dd.SetSelectionText then dd:SetSelectionText(function() return UI.Label() end) end
    end
    FM.TableTipHook(dd, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Picks formula")
        GameTooltip:AddLine(UI.tip, 1, 1, 1, true)
        for _, value in ipairs(UI.order) do
            GameTooltip:AddLine("|cFFFFD100" .. UI.name[value] .. ":|r " .. UI.line[value], 1, 1, 1, true)
        end
        GameTooltip:AddLine(FM.SavedForText(), 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end, "shift") -- a dropdown, as the others
    dd:Hide()
    return dd
end

-- Handed on to the files after this one
T.Text, T.Button, T.LayoutFilters, T.FormulaDropdown = Text, Button, LayoutFilters, FormulaDropdown
T.ProfDropdown, T.CharDropdown, T.FitDropdown = ProfDropdown, CharDropdown, FitDropdown

local _, FM = ...

-- The window's widget helpers (Text, Button, FM.TextCheck), the filter row's layout and the place dropdowns
-- (Continent, Zone)
local T = FM.TableUI

local type = type
local ipairs = ipairs
local tostring = tostring
local math_floor = math.floor
local math_max = math.max

local view = T.view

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
-- search box), then the tab's own row filters (FRV-326, ui/Filters.lua: Craft's Is profitable and Skill up, Learn's Is
-- profitable, Flip's Exclude dip / vendor / AH flips), then Continent and Zone on Picks and Flip; the profession
-- dropdown and the other buttons line up from Refresh to the left, so nothing floats in the middle
local function LayoutFilters(f, tab)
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
    f.filtersButton:ClearAllPoints()
    f.filtersButton:SetPoint("LEFT", left, "RIGHT", 12, 0)
    -- Favorites has no filters: its search button takes their place
    f.searchAll:ClearAllPoints()
    f.searchAll:SetPoint("LEFT", left, "RIGHT", 12, 0)
    f.rarities:ClearAllPoints()
    if f.filtersButton:IsShown() then
        f.rarities:SetPoint("LEFT", f.filtersButton, "RIGHT", 8, 0)
    else
        f.rarities:SetPoint("LEFT", left, "RIGHT", 14, 0)
    end
    -- the tab's row filters right of Rarities (FRV-326)
    local last = FM.FilterRowLayout and FM.FilterRowLayout(f, tab and tab.id, f.rarities:IsShown() and f.rarities or nil)
    -- Continent and Zone (FRV-99): right of the row filters, else of Rarities, on Picks and Flip
    f.continent:ClearAllPoints()
    if last or f.rarities:IsShown() then
        f.continent:SetPoint("LEFT", last or f.rarities, "RIGHT", 12, 0)
    else
        f.continent:SetPoint("LEFT", f.search, "RIGHT", 14, 0)
    end
    f.zone:ClearAllPoints()
    f.zone:SetPoint("LEFT", f.continent, "RIGHT", 6, 0)
    -- the profession left of Refresh, the Picks formula left of the profession (Picks only, FRV-369)
    local rightmost = f.refresh
    if f.prof:IsShown() then
        f.prof:ClearAllPoints()
        f.prof:SetPoint("RIGHT", f.refresh, "LEFT", -10, 0)
        rightmost = f.prof
    end
    if f.formula and f.formula:IsShown() then
        f.formula:ClearAllPoints()
        f.formula:SetPoint("RIGHT", rightmost, "LEFT", -6, 0)
        rightmost = f.formula
    end
    -- Continent and Zone share what the controls left of them (Flip's three checkboxes, Picks' Rarities) leave of the
    -- row up to the dropdowns right of them (or Refresh), narrower when they must
    local cw, zw = 120, 130
    local before = last or (f.rarities:IsShown() and f.rarities or nil)
    local right, left = before and f.continent:IsShown() and before:GetRight(), rightmost:GetLeft()
    if type(right) == "number" and type(left) == "number" and not FM.IsSecret(right) and not FM.IsSecret(left) then
        local room = math_floor(left - right - 12 - 6 - 10)
        if room < cw + zw then
            cw = math_max(80, math_floor(room * 120 / 250))
            zw = math_max(80, room - cw)
        end
    end
    f.continent:SetWidth(cw)
    f.zone:SetWidth(zw)
    -- Upgrades: Level, Rarities, Slots, Spec, Upgrade, BiS, Set, Owned right of the search box (ui/Upgrades.lua)
    if FM.UpgradesLayoutFilters then FM.UpgradesLayoutFilters(f) end
    -- Database: Level right of Rarities (FRV-77, ui/Database.lua)
    if FM.DatabaseLayoutFilters then FM.DatabaseLayoutFilters(f) end
    -- Buy: Recent, List and Only what is left to buy right of the search box (FRV-97, ui/Buy.lua)
    if FM.BuyLayoutFilters then FM.BuyLayoutFilters(f) end
    -- Level up: Target skill and Vendor only right of Learn's list dropdown (FRV-539, ui/LevelUp.lua)
    if FM.LevelUpLayout then FM.LevelUpLayout(f) end
end

-- The place filter of Vendor and Picks (FRV-99): two of Blizzard's dropdowns, Continent and Zone, on the tab shown.
-- Their entries are the continents and zones of the vendor resells' vendors (FM.PlaceOptions), a zone's own maps
-- indented under it; Zone starts with "Where I am". A zone sets the continent to its own; another continent resets
-- a zone that is not on it, "Any" continent both. A change on Picks plans again (a Picks input, also when locked)
local PLACE_INDENT = "    "

local function PlaceChange(c, z)
    local tabId = view.tab
    local now = FM.PlaceOf(tabId)
    if now.c == c and now.z == z then return end -- the entry already chosen: nothing changed, a locked plan stays
    FM.SetPlace(tabId, c, z)
    FM.TableFromTop(tabId) -- from the first row (FRV-360)
    if tabId == "picks" then FM.PlanPicks() end
    FM.RefreshTable()
end

-- The continent a tab's place is on (a zone's own, Where I am's where you are), or nil for "Any"
local function PlaceContinent(p)
    if p.z == FM.PLACE_HERE then
        local zone = FM.PlayerZoneMap()
        return zone and FM.MapContinent(zone) or nil
    end
    if p.z then return FM.MapContinent(p.z) or p.c end
    return p.c
end

local function PlaceDropdowns(f)
    local function Options()
        return FM.PlaceOptions(FM.PlaceOffers(FM.trade and FM.trade.vendor))
    end
    local function Tip(dd, title, text)
        FM.TableTipHook(dd, function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(title)
            GameTooltip:AddLine(text, 1, 1, 1, true)
            if not self:IsEnabled() then
                GameTooltip:AddLine("Off while vendor flips are excluded (Exclude vendor flips on this tab): there is no vendor flip to place.", 1, 0.82, 0, true)
            end
            GameTooltip:Show()
        end, "shift") -- a dropdown
        if dd.SetMotionScriptsWhileDisabled then dd:SetMotionScriptsWhileDisabled(true) end
    end
    local continent = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    continent:SetWidth(120)
    local zone = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    zone:SetWidth(130)
    if continent.SetupMenu then
        continent:SetupMenu(function(_, root)
            local p = FM.PlaceOf(view.tab)
            local shown = PlaceContinent(p)
            local function IsSelected(id) return (shown or false) == id end
            local function SetSelected(id)
                if (shown or false) == id then return end -- the continent shown already: nothing changes
                if not id then return PlaceChange(nil, nil) end -- Any continent: anywhere
                local z = p.z
                if z == FM.PLACE_HERE then
                    local here = FM.PlayerZoneMap()
                    if not (here and FM.MapContinent(here) == id) then z = nil end
                elseif z and FM.MapContinent(z) ~= id then
                    z = nil -- a zone not on it goes back to Any
                end
                PlaceChange(id, z)
            end
            root:CreateRadio("Any continent", IsSelected, SetSelected, false)
            for _, c in ipairs(Options()) do root:CreateRadio(c.name, IsSelected, SetSelected, c.id) end
        end)
        continent:SetSelectionText(function()
            local id = PlaceContinent(FM.PlaceOf(view.tab))
            return id and (FM.MapName(id) or tostring(id)) or "Any continent"
        end)
    end
    if zone.SetupMenu then
        zone:SetupMenu(function(_, root)
            local p = FM.PlaceOf(view.tab)
            local function IsSelected(id) return (p.z or false) == id end
            local function SetSelected(id)
                if not id then return PlaceChange(PlaceContinent(p), nil) end -- Any zone of the continent
                if id == FM.PLACE_HERE then return PlaceChange(nil, FM.PLACE_HERE) end
                PlaceChange(FM.MapContinent(id), id)
            end
            local here = FM.PlayerZoneMap()
            root:CreateRadio("Where I am" .. (here and (" (" .. (FM.MapName(here) or "?") .. ")") or ""), IsSelected, SetSelected,
                FM.PLACE_HERE)
            root:CreateRadio("Any zone", IsSelected, SetSelected, false)
            local shown = PlaceContinent(p) -- the zones of the continent shown, every continent's with "Any"
            local options = Options()
            for _, c in ipairs(options) do
                if not shown or c.id == shown then
                    -- with Continent "Any" every zone, grouped by continent
                    if not shown then root:CreateTitle(c.name) end
                    for _, z in ipairs(c.zones) do
                        root:CreateRadio(string.rep(PLACE_INDENT, z.depth) .. z.name, IsSelected, SetSelected, z.id)
                    end
                end
            end
            if root.SetScrollMode then root:SetScrollMode(400) end
        end)
        zone:SetSelectionText(function()
            local p = FM.PlaceOf(view.tab)
            if p.z == FM.PLACE_HERE then return "Where I am" end
            return p.z and (FM.MapName(p.z) or tostring(p.z)) or "Any zone"
        end)
    end
    Tip(continent, "Continent", "Only what vendors on this continent sell, for the Vendor flips only: on Flip the Vendor flip rows buy at the cheapest vendor there, on Picks the vendor flips buy only there; crafts and AH flips stay as they are. Saved per tab.")
    Tip(zone, "Zone", "Only what vendors in this zone sell, for the Vendor flips only; a zone holds the maps inside it (Teldrassil holds Dolanaar, and Darnassus when the game's map puts it there). Where I am follows you as you travel. On Flip: the Vendor flip rows buy at the cheapest vendor there, the AH flips stay. On Picks: vendor flips buy only there, and with Auto-refresh off the plan keeps its vendors until Refresh. Saved per tab.")
    continent:Hide()
    zone:Hide()
    return continent, zone
end

-- The Picks formula (FRV-369; the plan's side is FRV-368, FM.PicksFormula and theta in trade/Picks.lua): Blizzard's
-- dropdown left of the profession's, on Picks only, its entries in this order. A change plans again (a Picks input,
-- also when locked); the entry already chosen changes nothing. Per character through the Settings scope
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

-- The name the dropdown shows: the formula read (an unknown saved value reads as Optimized profit)
function FM.PICKS_FORMULA_UI.Label()
    return FM.PICKS_FORMULA_UI.name[FM.PicksFormula()]
end

-- An entry chosen: saved and planned again from the first row; returns whether anything changed
function FM.PICKS_FORMULA_UI.Choose(value)
    if not FM.PICKS_FORMULAS[value] or FM.PicksFormula() == value then return false end
    FM.GetSettings().tablePicksFormula = value
    FM.TableFromTop("picks") -- from the first row (FRV-360)
    FM.PlanPicks()
    FM.RefreshTable()
    return true
end

local function FormulaDropdown(f)
    local UI = FM.PICKS_FORMULA_UI
    local dd = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    dd:SetWidth(130)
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
T.Text, T.Button, T.LayoutFilters, T.PlaceDropdowns, T.FormulaDropdown = Text, Button, LayoutFilters, PlaceDropdowns, FormulaDropdown

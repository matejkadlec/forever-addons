local _, FM = ...

-- The main filters of a tab in the marketplace's filter row (FRV-326; in ui/Filters.lua, the dialog's file, until
-- FRV-1122): their controls, made once with the table, and their places. Which tab has which is FM.FILTER_ROW, their words
-- are those of the dialog's options (FM.FILTER_OPTIONS), both in ui/Filters.lua

local ipairs = ipairs
local pairs = pairs
local tostring = tostring

local OPTION_BY_KEY = FM.FILTER_OPTIONS

-- A row option's tooltip where the dialog's words fit another tab (Picks): Flip's own
local ROW_TIP = {
    flips = {
        noDip = "Hides the Dip rows: flips that buy in a dip and list only once the price is back. A Buy-out lists now and stays (default on).",
        noVendor = "Hides the Vendor flip rows: items a vendor sells, bought from it and listed on the AH (default off).",
        noFlip = "Hides the AH flips: Underpriced, Buy-out and Dip, bought on the AH and listed again (default off).",
    },
}
local ROW_GAP = 12        -- between the row's controls
local ROW_DROPDOWN_W = 96 -- Skill up's dropdown in the row
local rowWidgets          -- key -> { label, check } or { label, dropdown }, made once with the table
local rowTab              -- the tab the row's controls show

-- A row control's value changed: into the set of the tab shown, then the table (and Picks' plan) follow
local function RowApply(key, value)
    if not rowTab then return end
    local set, name = FM.TableFilters(rowTab)
    if set[key] == value then return end
    set[key] = value
    FM.TableFiltersChanged(name)
end

-- What a row option's tooltip says on a tab (the settings page's search reads it too)
function FM.FilterRowTip(tabId, opt)
    local own = tabId and ROW_TIP[tabId]
    return own and own[opt.key] or opt.tip
end

-- A row control's tooltip, while Shift is held like the dialog's: its label and what it does on this tab
local function RowTip(opt)
    return function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(opt.label)
        GameTooltip:AddLine(FM.FilterRowTip(rowTab, opt), 1, 1, 1, true)
        GameTooltip:Show()
    end
end

-- The row's controls, made once with the table (ui/table/Frame.lua CreateTable): a checkbox with its text first, or a
-- label and dropdown (Skill up: a radio per color, as in the dialog; Farm's Zone: one per zone)
function FM.FilterRowCreate(f)
    rowWidgets = {}
    for _, keys in pairs(FM.FILTER_ROW) do
        for _, key in ipairs(keys) do
            local opt = OPTION_BY_KEY[key]
            if opt and not rowWidgets[key] then
                if opt.choices then
                    local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
                    label:SetText(opt.label)
                    local dd = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
                    dd:SetWidth(opt.width or ROW_DROPDOWN_W)
                    dd:SetPoint("LEFT", label, "RIGHT", 6, 0)
                    if dd.SetupMenu then
                        dd:SetupMenu(function(_, root)
                            if opt.width and root.SetScrollMode then root:SetScrollMode(400) end -- a long list (Zone)
                            local function IsSelected(value) return rowTab ~= nil and FM.TableFilters(rowTab)[key] == value end
                            local function SetSelected(value) RowApply(key, value) end
                            for _, c in ipairs(opt.choices()) do root:CreateRadio(c.text, IsSelected, SetSelected, c.value) end
                        end)
                        dd:SetSelectionText(function()
                            local value = rowTab and FM.TableFilters(rowTab)[key]
                            for _, c in ipairs(opt.choices()) do
                                if c.value == value then return c.text end
                            end
                            return tostring(value)
                        end)
                    end
                    FM.TableTipHook(dd, RowTip(opt), "shift") -- a dropdown: its template has scripts of its own
                    label:Hide()
                    dd:Hide()
                    rowWidgets[key] = { label = label, dropdown = dd }
                else
                    local c = FM.TextCheck(f, opt.label)
                    c:SetScript("OnClick", function(self) RowApply(key, self:GetChecked() and true or false) end)
                    FM.TableTip(c, RowTip(opt), "shift") -- a checkbox
                    c.label:Hide()
                    c:Hide()
                    rowWidgets[key] = { label = c.label, check = c }
                end
            end
        end
    end
end

-- A row control by its key ({ label, check } or { label, dropdown }), for the tests
function FM.FilterRowControl(key)
    return rowWidgets and rowWidgets[key]
end

-- The row's controls of a tab (nil: none) shown with their values, left to right after anchor (Rarities), the others
-- hidden. Returns the last control placed, nil when the tab has none
function FM.FilterRowLayout(f, tabId, anchor)
    if not rowWidgets then return nil end
    rowTab = tabId
    local keys = tabId and FM.FILTER_ROW[tabId] or {}
    local on = {}
    for _, key in ipairs(keys) do on[key] = true end
    for key, w in pairs(rowWidgets) do
        local shown = on[key] and true or false
        w.label:SetShown(shown)
        if w.check then w.check:SetShown(shown) end
        if w.dropdown then w.dropdown:SetShown(shown) end
    end
    if not keys[1] then return nil end
    local set = FM.TableFilters(tabId)
    local last
    for _, key in ipairs(keys) do
        local w = rowWidgets[key]
        if w then
            w.label:ClearAllPoints()
            if last or anchor then
                w.label:SetPoint("LEFT", last or anchor, "RIGHT", ROW_GAP, 0)
            else
                w.label:SetPoint("LEFT", f.search, "RIGHT", 14, 0)
            end
            if w.check then
                w.check:SetChecked(set[key] == true)
                w.check.Fit()
                last = w.check
            else
                FM.MenuFollow(w.dropdown) -- the selection text of this tab's set
                last = w.dropdown
            end
        end
    end
    return last
end

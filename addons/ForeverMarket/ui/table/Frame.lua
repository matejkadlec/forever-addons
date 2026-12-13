local _, FM = ...

-- The window itself: CreateTable builds it (title bar, filter row, budget row, headers, rows, footer); opening,
-- closing and toggling it
local T = FM.TableUI

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format

local FRAME_NAME, W, ROW_H, ROWS, TOP, FILTER_Y = T.FRAME_NAME, T.W, T.ROW_H, T.ROWS, T.TOP, T.FILTER_Y
local LINE_Y, SUMMARY_Y, MAX_COLUMNS, H, GREY, view = T.LINE_Y, T.SUMMARY_Y, T.MAX_COLUMNS, T.H, T.GREY, T.view
local Money, P1g, Count, Name = T.Money, T.P1g, T.Count, T.Name
local TABS, TAB_STRIP, TAB_BY_ID = T.TABS, T.TAB_STRIP, T.TAB_BY_ID
local Settings, CurrentTab, ProfFilter = T.Settings, T.CurrentTab, T.ProfFilter
local HINT_R, HINT_G, HINT_B, TabTip = T.HINT_R, T.HINT_G, T.HINT_B, T.TabTip
local SearchFavorites = T.SearchFavorites
local Text, Button, PlaceDropdowns, FormulaDropdown = T.Text, T.Button, T.PlaceDropdowns, T.FormulaDropdown
local FlipStaleText, StatusText = T.FlipStaleText, T.StatusText
local SHORT_TEXT, SHORT_TIP, ProfitTooltip, BudgetTooltip = T.SHORT_TEXT, T.SHORT_TIP, T.ProfitTooltip, T.BudgetTooltip
local SincePlan = T.SincePlan
local Render, SelectTab, Scroll = T.Render, T.SelectTab, T.Scroll
local CreateList, ListForget = T.CreateList, T.ListForget

local function CreateTable()
    local ok, f = pcall(CreateFrame, "Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then
        f = CreateFrame("Frame", FRAME_NAME, UIParent)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.88)
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
    end
    T.frame = f
    f:SetSize(W, H)
    -- its layer comes from "Marketplace window priority" (FM.LayerRegister at the end, ui/Layers.lua; HIGH until 1.59)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end) -- guide: window.drag
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        Settings().tablePos = { point, relPoint, x, y }
    end)
    local pos = Settings().tablePos
    f:ClearAllPoints()
    if type(pos) == "table" and pos[1] then
        f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end
    tinsert(UISpecialFrames, FRAME_NAME) -- guide: window.esc

    local title = Text(f, "GameFontNormal", "TOP", 0, -6)
    title:SetText("|cFFFF8000Forever|r Marketplace")
    if type(f.TitleText) == "table" and f.TitleText.SetText then f.TitleText:SetText("") end
    local version = Text(f, "GameFontDisableSmall", "TOPLEFT", 12, -9)
    version:SetText("v" .. FM.GetVersion())

    -- title bar, right: the gear left of the X (FRV-249) opens the Marketplace settings. The same size and height as
    -- the X, over the frame's edge like it, 2 px apart as the sniper window's "?" sits by its X; a gold gear (the quest
    -- log's settings gear, questlog-icon-setting) on Blizzard's grey square button (SquareIconButtonTemplate's
    -- UI-SquareButton textures), pushed and highlighted like that template
    local close = f.CloseButton
    local gear = CreateFrame("Button", nil, f)
    gear:SetSize(close and close:GetWidth() or 24, close and close:GetHeight() or 24)
    if close then
        gear:SetPoint("RIGHT", close, "LEFT", -2, 0)
        gear:SetFrameLevel(close:GetFrameLevel())
    else
        gear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -24, 2)
    end
    gear:SetNormalTexture("Interface\\Buttons\\UI-SquareButton-Up")
    gear:SetPushedTexture("Interface\\Buttons\\UI-SquareButton-Down")
    gear:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    gear.icon = gear:CreateTexture(nil, "ARTWORK")
    gear.icon:SetAtlas("questlog-icon-setting")
    gear.icon:SetSize(16, 16)
    gear.icon:SetPoint("CENTER", 0, 0)
    gear:SetScript("OnMouseDown", function(self) self.icon:SetPoint("CENTER", -1, -1) end)
    gear:SetScript("OnMouseUp", function(self) self.icon:SetPoint("CENTER", 0, 0) end)
    gear:SetScript("OnClick", function()
        -- Settings opens only from a click and never in combat (FM.OpenSettings says so in the chat); with "Above
        -- anything" the window would cover the settings (their HIGH strata, Blizzard_SettingsPanel.xml), so it closes
        if InCombatLockdown() then
            FM.OpenSettings()
            return
        end
        if FM.WindowPriority and FM.WindowPriority("market") == "anything" then f:Hide() end
        FM.OpenSettings()
    end)
    -- buttons show their tooltip on hover, without Shift (FRV-186)
    FM.TableTip(gear, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Settings")
        GameTooltip:AddLine("Open the Marketplace settings (" .. FM.SLASH_COMMAND .. " options).", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end, "hover")
    f.gear = gear

    -- the ? left of the gear (FRV-449): the help page (ui/Help.lua), on the same grey square button and of its size, a
    -- gold ? as the sniper window's
    local help = CreateFrame("Button", nil, f)
    help:SetSize(gear:GetWidth(), gear:GetHeight())
    help:SetPoint("RIGHT", gear, "LEFT", -2, 0)
    help:SetFrameLevel(gear:GetFrameLevel())
    help:SetNormalTexture("Interface\\Buttons\\UI-SquareButton-Up")
    help:SetPushedTexture("Interface\\Buttons\\UI-SquareButton-Down")
    help:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    help.mark = help:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    help.mark:SetPoint("CENTER", 0, 0)
    help.mark:SetText("?")
    help:SetScript("OnMouseDown", function(self) self.mark:SetPoint("CENTER", -1, -1) end)
    help:SetScript("OnMouseUp", function(self) self.mark:SetPoint("CENTER", 0, 0) end)
    help:SetScript("OnClick", function() FM.HelpToggle() end) -- guide: table.help
    FM.TableTip(help, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Help")
        GameTooltip:AddLine("Every tab, click, key and command.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end, "hover")
    f.help = help
    FM.TourAnchor("table.help", help) -- the tour's last step points at it (core/Tour.lua)

    -- how old the market data is, left of the ?: its age white, yellow from 2 hours, red from 8 (FRV-27,
    -- ui/table/Layout.lua StatusText); on hover why the colors
    f.status = Text(f, "GameFontDisableSmall", "TOPRIGHT", -32, -9)
    f.status:ClearAllPoints()
    f.status:SetPoint("RIGHT", help, "LEFT", -4, 0)
    f.status:SetJustifyH("RIGHT")
    local statusZone = CreateFrame("Frame", nil, f)
    statusZone:SetPoint("TOPLEFT", f.status, "TOPLEFT", -2, 3)
    statusZone:SetPoint("BOTTOMRIGHT", f.status, "BOTTOMRIGHT", 2, -3)
    statusZone:EnableMouse(true)
    FM.TourAnchor("table.status", statusZone) -- the guided tour's table-intro step (core/Tour.lua, FRV-163)
    FM.TableTip(statusZone, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        if CurrentTab().watch then
            GameTooltip:AddLine("Watchlist")
            GameTooltip:AddLine("When the watches were last checked against the prices, and from where: "
                .. FM.IfFeed("a deep scan, the feed or a search.", "a deep scan or a search."), 1, 1, 1, true) -- FRV-432
        else
            local word = FM.GuideWord("snapshot") -- the help source's Words (core/Guide.lua, FRV-449)
            GameTooltip:AddLine(word.word)
            GameTooltip:AddLine(FM.GuideWordText(word), 1, 1, 1, true)
            GameTooltip:AddLine(string_format("Yellow from %d hours: cheap listings go within minutes, so some of what the tabs count on is sold by now.", FM.SNAPSHOT_OLD / 3600), 1, 0.82, 0, true)
            GameTooltip:AddLine(string_format("Red from %d hours: even the shortest listings (8 hours) may have run out since, so the prices are a guess. A deep scan brings fresh ones.", FM.SNAPSHOT_STALE / 3600), 1, 0.33, 0.33, true)
        end
        GameTooltip:Show()
    end, "hover") -- a text: on hover (FRV-186)

    -- Blizzard's tabs at the bottom edge (FRV-25; until 1.71 tinted panel buttons in a row under the title bar, the
    -- tab shown greyed out like a disabled button): the tab shown lit all the time in its group's color, as high as the
    -- others (FRV-334, TAB_STRIP.Flat), the others lit on hover; each as wide as its text. The template puts each into
    -- f.Tabs (parentArray "Tabs")
    f.tabs = {}
    for i, t in ipairs(TABS) do
        local b = CreateFrame("Button", nil, f, "PanelTabButtonTemplate")
        if not (f.Tabs and f.Tabs[#f.Tabs] == b) then -- a client without the template's parentArray
            f.Tabs = f.Tabs or {}
            f.Tabs[#f.Tabs + 1] = b
        end
        b:SetID(i)
        b:SetText(t.label)
        b.group, b.tabId = t.group, t.id
        -- selected, its label on the unselected line (PanelTemplates_SelectTab's own offset, -3, fits only the taller
        -- active art, which TAB_STRIP.Flat hides; DeselectTab's is 2)
        b.selectedTextY = 2
        TAB_STRIP.Paint(b, t.group) -- its group's color (FRV-329)
        b:SetScript("OnClick", function()
            if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
            SelectTab(t.id)
        end)
        -- what the tab is and how its numbers are worked out (FRV-27: the footer's sentences until 1.97; Items with the
        -- list it shows, FRV-77, FRV-328; Auctions, FRV-136), also over the selected (disabled) tab (the template keeps
        -- motion scripts on)
        FM.TableTip(b, TabTip, "hover")
        f.tabs[t.id] = b
    end
    if PanelTemplates_SetNumTabs then PanelTemplates_SetNumTabs(f, #f.Tabs) end
    -- the row of tabs shown, from the first to the last (TAB_STRIP.Layout anchors it): the guided tour's tabs step
    -- outlines it (core/Tour.lua, FRV-163)
    f.tabZone = CreateFrame("Frame", nil, f)
    FM.TourAnchor("table.tabs", f.tabZone)
    -- only the tabs Settings > Tabs and the AH leave shown (FRV-330), at the tab size and font in use (FRV-332); its
    -- layout also sets the window's clamp to the screen, which holds the tabs too (TAB_STRIP.Apply: hang at the scale)
    TAB_STRIP.Refresh(f)

    -- filter row: Blizzard's search box (FRV-26: magnifier, "Search" until you type, its clear button; its own scripts
    -- stay, ours are hooked). Its text belongs to the tab it was typed on (view.search; Render shows the tab's own)
    local search = CreateFrame("EditBox", nil, f, "SearchBoxTemplate")
    search:SetSize(140, 22)
    search:SetPoint("TOPLEFT", f, "TOPLEFT", 22, FILTER_Y)
    search:SetAutoFocus(false)
    search:HookScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        local shown = CurrentTab()
        local key = shown.gearOf or shown.id -- a list of Items (FRV-328) and a Gear view keep their own text
        if text == (view.search[key] or "") then return end -- Render showing the tab's own text
        view.search[key] = text ~= "" and text or nil
        if key == "database" then view.found = nil end -- typed: the item a Ctrl+Alt+click found is no longer lit
        ListForget(shown.id) -- the tab's rows from their top (FRV-27)
        FM.RefreshTable()
    end)
    FM.TableTipHook(search, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Search")
        GameTooltip:AddLine(CurrentTab().farm and "Shows the mobs whose name or zone has this text. Each tab keeps its own search."
            or "Shows the items whose name has this text. Each tab keeps its own search.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift") -- an input
    f.search = search
    -- Items: All items or one of your lists, right of the search box (FRV-328, ui/Database.lua)
    if FM.ItemsListCreate then FM.ItemsListCreate(f) end
    if FM.LevelUpCreate then FM.LevelUpCreate(f) end -- Learn's list dropdown, Target skill, Vendor only (FRV-539)

    -- the filters of Picks, Craft, Flip (FRV-259) and Learn (FRV-89): each tab its own (FRV-277); the button opens the
    -- one dialog (ui/Filters.lua) on the tab's set, a click again closes it
    local function FilterTip(button, title, text, kind)
        FM.TableTip(button, function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(title)
            GameTooltip:AddLine(text, 1, 1, 1, true)
            GameTooltip:Show()
        end, kind)
    end
    f.filtersButton = Button(f, "Filters", 70, function() -- guide: filters.open
        view.filtersOpen = not (view.filtersOpen and FM.FiltersDialogShown and FM.FiltersDialogShown())
        Render()
    end)
    FilterTip(f.filtersButton, "Filters", "This tab's own filters: recipes to learn and how far above your skill and level, on Picks what the plan leaves out, on Farm the mobs' levels and elites. They change only this tab; the main ones sit in this row (Is profitable, Skill up on Craft).", "hover")
    -- Rarities of Picks, Craft, Flip and Learn (FRV-278, FRV-290): the Upgrades tab's dropdown (ui/Upgrades.lua),
    -- each tab its own selection; a change applies at once (Picks plans again)
    f.rarities = FM.RaritiesDropdown(f, function(q) return FM.TableRarityOn(view.tab, q) end, function(q)
        if FM.SetTableRarity(view.tab, q, not FM.TableRarityOn(view.tab, q)) then FM.TableFiltersChanged(view.tab) end
    end, function()
        return "Which item qualities this tab lists: the crafted, resold or listed item, not its materials. " .. FM.SavedForText()
    end)
    -- the tab's main filters in this row (FRV-326, ui/Filters.lua), right of Rarities
    if FM.FilterRowCreate then FM.FilterRowCreate(f) end
    -- Flip and Picks: where the vendors are (FRV-99, trade/Places.lua): Continent and Zone, each tab its own, saved
    f.continent, f.zone = PlaceDropdowns(f)
    -- Favorites: "Search all at the AH" (FRV-47), every favorite in one search (Auctionator's shopping list, else
    -- Blizzard's Buy list)
    f.searchAll = Button(f, "Search all at the AH", 150, SearchFavorites)
    FM.TableTip(f.searchAll, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Search all at the AH")
        GameTooltip:AddLine("Searches every favorite at once (the Auction House must be open): with Auctionator in its Shopping tab, where the list stays while you buy, else in Blizzard's Buy list, where a click on one opens its Buy page. Or snipe them (Shift+click a row here).", 1, 1, 1, true)
        GameTooltip:Show()
    end, "hover")
    -- Picks' budget row (FRV-95, FRV-126), on the line above the summary: "Picks [Y] Invest [X] % [x] | [g] [s] [c] [ ]
    -- Profit [P] % [x] | [g] [s] [c] [ ]"; Y = the picks the plan has at most, the budget X % of your gold and / or the
    -- amount set, the minimum profit per item P % of a unit's cost and / or the amount set. The two checkboxes of a pair:
    -- one or both checked (the last checked one stays, FM.PicksToggle; with both, the settings panel's logic combines
    -- them), an unchecked one's boxes greyed out. Every box applies on Enter or a lost focus, Esc shows the saved value
    -- again, a change plans again
    local budget = CreateFrame("Frame", nil, f)
    budget:SetPoint("LEFT", f, "TOPLEFT", 14, LINE_Y)
    budget:SetPoint("RIGHT", f, "TOPRIGHT", -14, LINE_Y)
    budget:SetHeight(ROW_H)
    budget:Hide()
    f.budget = budget
    -- a widget's tooltip: its title and text, then what the plan shown (or a plan now) uses
    -- Extra: lines of the widget's state after its text (FRV-250: a value snapped to the most)
    local function RowTip(widget, title, text, Details, Extra, kind)
        local function Show(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            -- the Picks input while the count is dynamic (FRV-268, kind "hover"): its three lines and nothing else
            if kind and kind() == "hover" then
                for i, line in ipairs(FM.PICKS_COUNT_UI.slotsTip) do
                    if i == 1 then GameTooltip:AddLine(line) else GameTooltip:AddLine(line, 1, 1, 1) end
                end
                GameTooltip:Show()
                return
            end
            GameTooltip:AddLine(title)
            GameTooltip:AddLine(text, 1, 1, 1, true)
            if Extra then Extra() end
            GameTooltip:AddLine(" ")
            Details()
            GameTooltip:Show()
        end
        FM.TableTip(widget, Show, kind or "shift") -- the budget row holds only inputs and checkboxes
        if widget.SetMotionScriptsWhileDisabled then widget:SetMotionScriptsWhileDisabled(true) end
        if kind then f.slotsShow = Show end
    end
    local function BudgetTip(widget, title, text, Extra, kind)
        RowTip(widget, title, text, function()
            BudgetTooltip(FM.trade and FM.trade.pickFunds or nil, FM.trade and FM.trade.pickFunds and "The plan shown" or "A plan now")
        end, Extra, kind)
    end
    local function ProfitTip(widget, title, text)
        RowTip(widget, title, text, function()
            local shown = FM.trade and FM.trade.pickProfit
            GameTooltip:AddLine(shown and "The plan shown" or "A plan now")
            ProfitTooltip(shown or (FM.PicksProfit and FM.PicksProfit(Settings())))
        end)
    end
    local function Replan()
        FM.PlanPicks() -- the picks plan again
        FM.RefreshTable()
    end
    local slotsMax = FM.PICKS_MAX or 12
    local slotsLabel = Text(budget, "GameFontHighlight", "LEFT", 4, 0)
    slotsLabel:SetText("Picks")
    local slots = FM.NumberBox(budget, 2)
    slots:SetPoint("LEFT", slotsLabel, "RIGHT", 10, 0)
    slots:HookScript("OnEditFocusLost", function(self)
        if self.restore then
            self.restore = nil
            self:SetText(tostring(Settings().tableInvestPicks or 3))
            return
        end
        local n = math_floor(tonumber(self:GetText() or "") or Settings().tableInvestPicks or 3)
        n = math_max(1, math_min(slotsMax, n))
        self:SetText(tostring(n))
        if n == Settings().tableInvestPicks then return end
        Settings().tableInvestPicks = n
        Replan()
    end)
    slots:SetScript("OnEscapePressed", function(self)
        self.restore = true
        self:ClearFocus()
    end)
    BudgetTip(slots, "Picks", string_format("The plan has up to this many picks (default 3, 1 to %d). Each pick gets a fair share of the budget that is left; what one does not use goes to the later ones. 1 = everything into the best pick. The picks out of scope are sized with one pick's share. Enter or click elsewhere to apply.", slotsMax),
        nil, FM.PICKS_COUNT_UI.Kind)
    f.slots = slots
    -- while the count is dynamic (FRV-268) a cover over the greyed box takes the mouse and shows its three lines on
    -- hover (no Shift); hidden, the box is yours with its own tooltip
    f.slotsCover = CreateFrame("Frame", nil, budget)
    f.slotsCover:SetAllPoints(slots)
    f.slotsCover:SetFrameLevel(slots:GetFrameLevel() + 3)
    f.slotsCover:EnableMouse(true)
    FM.TableTip(f.slotsCover, f.slotsShow, FM.PICKS_COUNT_UI.Kind)
    f.slotsCover:Hide()
    -- one pair: "Label [X] % [x] | [g] [s] [c] [ ]" right of `after` (the maintainer's layout, 2026-11-22: the % right
    -- after the label, the money boxes behind the one separator). The money boxes are the sniper's (MoneyInputFrameTemplate,
    -- FM.MoneyInput in ui/SniperPanel.lua), narrower (the template's 70 / 48 / 48 px fit 7 digits of gold and leave
    -- silver and copper half empty): gold up to spec.goldDigits digits (FM.SETTING_RANGE; at most 4, 9999g, which its
    -- box is just wide enough for, FRV-221), silver and copper 2 each, every box with its coin icon
    local money = FM.MoneyInput
    -- the boxes' widths (FRV-221): gold just wide enough for 4 digits, silver and copper for 2, each with its coin
    -- icon (13 px and its margins); 60 and 34 until 1.58
    local MONEY_GOLD_W, MONEY_COIN_W = 46, 31
    local function Pair(spec)
        local w = { pair = spec.pair, pctKey = spec.pctKey, pctDefault = spec.pctDefault, amountKey = spec.amountKey,
            snaps = spec.snaps }
        -- the Invest pair (FRV-250): a % typed above the most or an amount above your gold snaps to it and shows in orange
        -- until the next change, its tooltip says how to allow more
        local function SnapLine(which)
            return function()
                if FM.TableBudgetSnapped(w, which) then GameTooltip:AddLine(FM.TABLE_SNAP_LINE, 1, 0.6, 0.2, true) end
            end
        end
        local label = Text(budget, "GameFontHighlight", "LEFT", 16, 0, spec.after, "RIGHT")
        label:SetText(spec.label)
        local pct = FM.NumberBox(budget, 3)
        pct:SetPoint("LEFT", label, "RIGHT", 10, 0)
        pct:HookScript("OnEditFocusLost", function(self)
            local saved = tonumber(Settings()[spec.pctKey]) or spec.pctDefault
            if self.restore then
                self.restore = nil
                self:SetText(tostring(saved))
                return
            end
            local typed = math_floor(tonumber(self:GetText() or "") or saved)
            local n = math_max(spec.pctMin, math_min(spec.PctMax(), typed))
            self:SetText(tostring(n))
            w.pctSnapped = (spec.snaps and typed > n) and n or nil
            Render() -- the orange of a snapped value, or its end
            if n == Settings()[spec.pctKey] then return end
            Settings()[spec.pctKey] = n
            Replan()
        end)
        pct:SetScript("OnEscapePressed", function(self)
            self.restore = true
            self:ClearFocus()
        end)
        spec.Tip(pct, spec.pctTitle, spec.pctTip, spec.snaps and SnapLine("pct") or nil)
        w.pct = pct
        local sign = Text(budget, "GameFontHighlight", "LEFT", 4, 0, pct, "RIGHT")
        sign:SetText("%")
        w.sign = sign
        local pctCheck = CreateFrame("CheckButton", nil, budget, "UICheckButtonTemplate")
        pctCheck:SetSize(22, 22)
        pctCheck:SetPoint("LEFT", sign, "RIGHT", 2, 0)
        spec.Tip(pctCheck, spec.pctTitle, spec.pctTip)
        w.pctCheck = pctCheck
        local sep = Text(budget, "GameFontDisable", "LEFT", 12, 0, pctCheck, "RIGHT")
        sep:SetText("|")
        local manual = CreateFrame("Frame", spec.moneyName, budget, "MoneyInputFrameTemplate")
        manual:SetPoint("LEFT", sep, "RIGHT", 16, 0)
        if manual.gold and manual.silver and manual.copper then
            manual.gold:SetWidth(MONEY_GOLD_W)
            manual.gold:SetMaxLetters(spec.goldDigits)
            manual.silver:SetWidth(MONEY_COIN_W)
            manual.copper:SetWidth(MONEY_COIN_W)
            manual:SetWidth(MONEY_GOLD_W + 10 + MONEY_COIN_W + 10 + MONEY_COIN_W)
        end
        for _, box in ipairs(money and money.Boxes(manual) or {}) do
            box:HookScript("OnEditFocusLost", function()
                if manual.restore then
                    manual.restore = nil
                elseif not money.Empty(manual) then
                    local value = FM.SettingClamp(spec.amountKey, money.Read(manual))
                    -- without Allow a budget over your gold an amount over your gold is your gold (FRV-250)
                    local most = value and spec.snaps and FM.TableBudgetGold()
                    w.amountSnapped = nil
                    if most and value > most then value, w.amountSnapped = most, most end
                    if value and value ~= Settings()[spec.amountKey] then
                        Settings()[spec.amountKey] = value
                        -- it counts only while its box is checked
                        if Settings()[FM.PICK_PAIRS[spec.pair].manual] then Replan() end
                    end
                end
                local amount = tonumber(Settings()[spec.amountKey]) or 0
                if not money.Focused(manual) and money.Read(manual) ~= amount then money.Write(manual, amount) end
            end)
            box:SetScript("OnEscapePressed", function(self)
                manual.restore = true
                self:ClearFocus()
            end)
            spec.Tip(box, spec.manualTitle, spec.manualTip, spec.snaps and SnapLine("amount") or nil)
        end
        w.manual = manual
        local manualCheck = CreateFrame("CheckButton", nil, budget, "UICheckButtonTemplate")
        manualCheck:SetSize(22, 22)
        manualCheck:SetPoint("LEFT", manual.copper or manual, "RIGHT", 6, 0)
        spec.Tip(manualCheck, spec.manualTitle, spec.manualTip)
        w.manualCheck = manualCheck
        -- a click checks or unchecks its box; unchecking the last checked box of the pair is refused (Render shows it
        -- checked again)
        local function Toggle(side)
            if FM.PicksToggle(Settings(), spec.pair, side) then Replan() else Render() end
        end
        pctCheck:SetScript("OnClick", function() Toggle("pct") end)
        manualCheck:SetScript("OnClick", function() Toggle("manual") end)
        return w
    end
    local INVEST_BOTH = " Both boxes checked: Invest under \"When % and amount are both checked\" (settings, Picks tab) combines them (default Both must apply: the plan stays within both, the smaller budget; Either must apply: the larger)."
    f.investPair = Pair({ label = "Invest", after = slots, pair = "invest", pctKey = "tableInvestPct", pctDefault = 90, pctMin = 1,
        PctMax = function() return FM.PicksPctMax and FM.PicksPctMax() or 100 end, amountKey = "tableInvestAmount",
        moneyName = "ForeverMarketPicksInvest", goldDigits = 4, Tip = BudgetTip, snaps = true,
        pctTitle = "Budget: % of your gold",
        pctTip = "The budget is this share of your gold (checked, the default): 1 to 100 (default 90), 1 to 999 with Allow a budget over your gold (settings, Picks tab). The deposits of the plan's listings are paid from your gold too, so a plan of 100% never needs more than you have. With Gold of all characters (Filters) your gold is that of all your characters." .. INVEST_BOTH .. " Enter or click elsewhere to apply.",
        manualTitle = "Budget: set manually",
        manualTip = "The budget is this amount (checked): the plan is sized for it whatever your gold. Without Allow a budget over your gold (settings, Picks tab) an amount over your gold is capped there (orange), and this tooltip says so." .. INVEST_BOTH .. " Enter or click elsewhere to apply, Esc keeps the saved amount." })
    local PROFIT_WHAT = "Minimum profit per item: a pick must earn at least this much on each unit it sells (after the AH cut). %: of what one unit costs you."
    local PROFIT_BOTH = " Both boxes checked: Profit under \"When % and amount are both checked\" (settings, Picks tab) combines them (default Either must apply: a pick meeting one of them passes, the lower minimum; Both must apply: the higher)."
    f.profitPair = Pair({ label = "Profit", after = f.investPair.manualCheck, pair = "profit", pctKey = "tableProfitPct", pctDefault = 10,
        pctMin = 0, PctMax = function() return 999 end, amountKey = "tableProfitAmount", moneyName = "ForeverMarketPicksProfit",
        goldDigits = 3, Tip = ProfitTip,
        pctTitle = "Profit: % of a unit's cost",
        pctTip = PROFIT_WHAT .. " This % (checked, the default): 0 to 999, default 10." .. PROFIT_BOTH .. " Enter or click elsewhere to apply.",
        manualTitle = "Profit: amount per item",
        manualTip = PROFIT_WHAT .. " This amount (checked; default 10c, unchecked)." .. PROFIT_BOTH .. " Enter or click elsewhere to apply, Esc keeps the saved amount." })
    -- the budget row's inputs, from Picks to Profit's last checkbox: the guided tour's picks-budget step outlines them
    -- (core/Tour.lua, FRV-163); shown and hidden with the row
    local budgetZone = CreateFrame("Frame", nil, budget)
    budgetZone:SetPoint("TOPLEFT", budget, "TOPLEFT")
    budgetZone:SetPoint("BOTTOMRIGHT", f.profitPair.manualCheck, "BOTTOMRIGHT")
    FM.TourAnchor("table.budget", budgetZone)
    -- profession filter: Blizzard's dropdown with every profession of this character, and of your other characters
    -- (FRV-12: "Tailoring (Bankalt)", once per character that has it; the value "LW@Bankalt", FM.CraftInProf). Under
    -- them the professions whose recipes ForeverArtisan never read (no window opened on that character yet)
    local prof = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    prof:SetWidth(130)
    if prof.SetupMenu then
        prof:SetupMenu(function(_, root)
            local function IsSelected(value) return (ProfFilter() or false) == value end
            local function SetSelected(value)
                if (ProfFilter() or false) == (value or false) then return end
                Settings().tableProf = value or nil
                -- the tabs it filters from their first row (FRV-360)
                FM.TableFromTop("latest", "learn", "levelup", "picks")
                FM.PlanPicks() -- the picks plan again: crafts and recipes of that profession only
                FM.RefreshTable()
            end
            root:CreateRadio("All professions", IsSelected, SetSelected, false)
            local sources = FM.Sources()
            for _, p in ipairs(sources.profs or {}) do
                root:CreateRadio(p.label or p.name or p.short, IsSelected, SetSelected, p.value or p.short)
            end
            local unread = sources.unread or {}
            if unread[1] and root.CreateTitle then
                root:CreateTitle("Recipes not read yet: open the window once on")
                for _, u in ipairs(unread) do
                    local who = u.current and "this character" or FM.CharacterLabel({ name = u.char, class = u.class })
                    root:CreateTitle(u.prof .. ": " .. who)
                end
            end
        end)
    end
    f.prof = prof
    -- Picks: the Picks formula left of the profession (FRV-369, ui/table/FilterRow.lua)
    f.formula = FormulaDropdown(f)
    -- recompute: Blizzard's round arrow button (the AH has the same one)
    local refresh = CreateFrame("Button", nil, f, "RefreshButtonTemplate")
    refresh:SetSize(26, 26)
    refresh:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, FILTER_Y + 2)
    refresh:SetScript("OnClick", FM.TableRefresh)
    f.refresh = refresh -- the shown buttons line up from it to the left (LayoutFilters)
    FM.TourAnchor("table.refresh", refresh) -- the guided tour's picks-refresh step (core/Tour.lua, FRV-163)
    -- Upgrades: Level, Rarities, Slots, Spec, Upgrade, BIS, BCS and Set (FRV-203, FRV-205, FRV-289, FRV-605; ui/Upgrades.lua)
    if FM.UpgradesCreateFilters then FM.UpgradesCreateFilters(f) end
    -- Database: Level (FRV-77; ui/Database.lua)
    if FM.DatabaseCreateFilters then FM.DatabaseCreateFilters(f) end
    -- Favorites and Ignored: Marketplace / Gear left of Refresh (FRV-207; ui/Upgrades.lua)
    if FM.TableViewCreate then FM.TableViewCreate(f) end
    -- Sell: the post bar in the last two rows of the list (FRV-50, ui/Sell.lua)
    if FM.SellCreateBar then FM.SellCreateBar(f, { x = 14, y = TOP - (ROWS - 2) * ROW_H - 2, w = W - 28 }) end
    -- Buy: Recent, List and Only what is left to buy in the filter row, the listings panel right of the list from the
    -- header row down, the bar in the last two rows (FRV-97, ui/Buy.lua)
    if FM.BuyCreate then
        FM.BuyCreate(f, { listW = FM.BUY_LIST_W, top = TOP + 24, barY = TOP - (ROWS - 2) * ROW_H - 2, w = W - 28 })
    end
    -- Auctions: Undercut scan and Cancel undercut in the line above its header (FRV-51, ui/AuctionsCancel.lua)
    if FM.AuctionsCreateBar then FM.AuctionsCreateBar(f, { x = 14, y = LINE_Y, w = W - 28 }) end
    FM.TableTipHook(refresh, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Refresh")
        GameTooltip:AddLine("Reads your recipes and vendors again (after learning a recipe) and plans Picks again from the data now.", 1, 1, 1, true)
        if FM.PicksLocked() then
            GameTooltip:AddLine("The other tabs refresh by themselves after every deep scan; Picks keeps its plan until you refresh it (Auto-refresh is off).", 1, 1, 1, true)
        else
            -- FRV-455: Auto-refresh plans again only after new AH data, the rest waits for Refresh as with the plan held
            GameTooltip:AddLine("The numbers, Picks too, refresh by themselves after every deep scan (Auto-refresh is on); your posts, auctions, bags, bank and mail wait for Refresh.", 1, 1, 1, true)
        end
        local since = SincePlan()
        if since then GameTooltip:AddLine(since .. " since the plan.", 1, 0.82, 0, true) end
        GameTooltip:Show()
    end, "hover")

    -- header
    f.headers = {}
    for i = 1, MAX_COLUMNS do
        local header = CreateFrame("Button", nil, f)
        header.text = Text(header, "GameFontNormal", "RIGHT", -2, 0)
        header.arrow = header:CreateTexture(nil, "OVERLAY")
        header.arrow:SetSize(12, 12)
        -- sorted from the first row (FRV-360, ui/table/Render.lua)
        header:SetScript("OnClick", function()
            FM.TableSortClick(i, IsShiftKeyDown and IsShiftKeyDown()) -- guide: header.sort, header.sortNext
        end)
        FM.TableTip(header, function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            local col = CurrentTab().columns[i]
            if col and col.tip then
                GameTooltip:AddLine(col.tipTitle or col.title)
                GameTooltip:AddLine(col.tip, 1, 1, 1, true)
                GameTooltip:AddLine(" ")
            end
            GameTooltip:AddLine(FM.GuideHint("header.sort")) -- the sort hints from the help source (FRV-450)
            GameTooltip:AddLine(FM.GuideHint("header.sortNext"), 1, 1, 1, true)
            GameTooltip:Show()
        end, "hover")
        f.headers[i] = header
    end
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.15)
    line:SetPoint("TOPLEFT", f, "TOPLEFT", 14, TOP + 1)
    line:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, TOP + 1)
    line:SetHeight(1)
    f.headerLine = line
    -- Picks: the plan's summary under its budget row, Flip: its age line (the header and the list move down there);
    -- hovering Picks' summary shows the budget and whose gold (FRV-36, FRV-95)
    f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.summary:SetPoint("LEFT", f, "TOPLEFT", 18, LINE_Y)
    f.summary:SetJustifyH("LEFT")
    f.summary:SetWordWrap(false)
    f.summary:Hide()
    local summaryZone = CreateFrame("Frame", nil, f)
    summaryZone:SetPoint("LEFT", f, "TOPLEFT", 14, SUMMARY_Y)
    summaryZone:SetPoint("RIGHT", f, "TOPRIGHT", -14, SUMMARY_Y)
    summaryZone:SetHeight(ROW_H)
    summaryZone:EnableMouse(true)
    FM.TableTip(summaryZone, function(self)
        local funds = FM.trade and FM.trade.pickFunds
        if not funds then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        BudgetTooltip(funds, "The plan's budget")
        ProfitTooltip(FM.trade.pickProfit)
        -- the plan's totals too: with both boxes of a pair checked and a short plan the line can run past the window's
        -- width and lose its end (FRV-126, FRV-133)
        if (FM.trade.pickPlan or 0) > 0 then
            GameTooltip:AddDoubleLine("Needs", Money(FM.trade.pickNeed), 1, 0.82, 0, 1, 1, 1)
            -- the deposits of its listings, paid from your gold too (FRV-250)
            if (FM.trade.pickDeposits or 0) > 0 then
                GameTooltip:AddDoubleLine("Deposits", Money(FM.trade.pickDeposits), 1, 0.82, 0, 1, 1, 1)
            end
            -- over budget with your set picks (FRV-188)
            if (FM.trade.pickNeed or 0) > (FM.trade.pickBudget or math.huge) + 0.5 then
                GameTooltip:AddLine("Over budget: the amounts you set need more than the budget (your choice).", 1, 0.6, 0.2, true)
            end
            GameTooltip:AddDoubleLine("Expected", P1g(FM.trade.pickExpected), 1, 0.82, 0, 1, 1, 1)
        end
        -- fewer picks than "Picks [Y]" (FRV-133): why; a dynamic count (FRV-268): why it chose that many
        local short = FM.trade.pickShort
        local n = FM.trade.pickPlan or 0
        if FM.trade.pickDynamic then
            local why = FM.trade.pickCountWhy
            if n > 0 and FM.PICKS_COUNT_UI.Text(why, n) and FM.PICKS_COUNT_UI.Tip(why) then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(string_format("%d pick%s, chosen dynamically: %s", n, n == 1 and "" or "s", FM.PICKS_COUNT_UI.Text(why, n)))
                GameTooltip:AddLine(FM.PICKS_COUNT_UI.Tip(why), 1, 1, 1, true)
            end
        elseif short and SHORT_TIP[short] and n > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string_format("%d of %d picks: %s", FM.trade.pickPlan, FM.trade.pickSlots or 0, SHORT_TEXT[short]))
            GameTooltip:AddLine(SHORT_TIP[short], 1, 1, 1, true)
        end
        -- no pick at all (FRV-417, FRV-402): the reason that applies (no recipes, too few scans, the budget, Crafting
        -- diversity), as the empty list says it
        local empty = n == 0 and FM.PICKS_COUNT_UI.Empty(FM.trade)
        if empty and empty.tip then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(empty.head)
            GameTooltip:AddLine(empty.tip, 1, 1, 1, true)
        end
        -- FRV-282: the picks the plan before had that this one dropped, and why
        local nLeft, leftLine = FM.PICKS_COUNT_UI.Left(FM.trade)
        if leftLine then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(leftLine, 1, 0.6, 0.2, true)
            for i, e in ipairs(nLeft > 1 and FM.trade.pickLeft or {}) do
                if i > 6 then break end -- a few are enough to say why
                GameTooltip:AddLine(string_format("%s: %s", FM.GetName(e.key) or e.key, tostring(e.why)), 1, 1, 1, true)
            end
        end
        -- FRV-243: a candidate refused for its share judged again with the gold of the empty places, and the result
        local wide = type(FM.trade.pickWide) == "table" and FM.trade.pickWide or nil
        if wide then
            for key, share in pairs(wide.got or {}) do
                GameTooltip:AddLine(string_format("%s took the gold of the empty places: one pick's share (%s) did not pay for it.",
                    FM.GetName(key) or key, Money(share)), 1, 1, 1, true)
            end
            local shown = 0
            for key, gold in pairs(wide.no or {}) do
                shown = shown + 1
                if shown > 3 then break end -- a few are enough to say why
                GameTooltip:AddLine(string_format("%s is no pick even with the gold of the empty places (%s).",
                    FM.GetName(key) or key, Money(gold)), 0.6, 0.6, 0.6, true)
            end
        end
        if FM.trade.pickAt then
            -- FRV-455: with Auto-refresh on only new AH data makes a new plan
            GameTooltip:AddLine(string_format(FM.PicksLocked()
                and "Planned at %s: with Auto-refresh off the plan keeps this gold and budget until you refresh it."
                or "Planned at %s: the plan keeps this gold and budget until the next deep scan or until you refresh it.",
                date("%H:%M", FM.trade.pickAt)), 0.6, 0.6, 0.6, true)
        end
        GameTooltip:Show()
    end, "hover")
    summaryZone:Hide()
    f.summaryZone = summaryZone
    FM.TourAnchor("table.summary", summaryZone) -- the guided tour's picks-plan step (core/Tour.lua, FRV-163)
    -- Picks: "Auto-refresh" and "Keep edits" side by side at the right end of the budget row (FRV-221), each with its
    -- text first (FRV-89). Until 1.58 they were "Lock plan after refresh" there and "Lock manual plan changes" at the
    -- end of the summary line, where it covered the line's end
    -- Keep edits (FRV-188, "Lock manual plan changes" until 1.58; tablePicksLockManual, on by default)
    f.keepEdits = FM.TextCheck(f, "Keep edits")
    f.keepEdits.label:SetPoint("RIGHT", f, "TOPRIGHT", -14 - 22 - 2, LINE_Y)
    f.keepEdits:SetScript("OnClick", function(self)
        Settings().tablePicksLockManual = self:GetChecked() and true or false
        FM.RefreshTable()
    end)
    FM.TableTip(f.keepEdits, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Keep edits")
        GameTooltip:AddLine("Checked (default): the amounts you typed into picks stay when the plan is made again, each pick with your number and in its place, until you empty the amount, the pick is done or you remove it (right-click > Remove from Picks).", 1, 1, 1, true)
        GameTooltip:AddLine("Unchecked: the next new plan starts from its own numbers and drops yours.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift") -- a checkbox
    f.keepEdits:Hide()
    f.keepEdits.label:Hide()
    -- Auto-refresh (FRV-63, "Lock plan after refresh" until 1.58 with the meaning turned around: checked = the plan is
    -- not held). The saved setting is still tablePicksLock (true or nil = held), so a saved choice keeps its behaviour
    -- and the default stays held: Auto-refresh unchecked
    f.autoRefresh = FM.TextCheck(f, "Auto-refresh")
    f.autoRefresh.label:SetPoint("RIGHT", f.keepEdits.label, "LEFT", -14 - 22 - 2, 0)
    f.autoRefresh:SetScript("OnClick", function(self)
        Settings().tablePicksLock = not self:GetChecked()
        -- checked: Picks plans by itself again, from now on, keeping what you crafted of its picks (FRV-104);
        -- unchecked: the plan shown now is held
        if not Settings().tablePicksLock then FM.PlanPicks(true) end
        FM.RefreshTable()
    end)
    FM.TableTip(f.autoRefresh, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Auto-refresh")
        GameTooltip:AddLine("Unchecked (default): the plan stays as it is while you buy, craft and post it, until you press Refresh or change a Picks setting; Refresh's tooltip says what came since. The other tabs keep refreshing.", 1, 1, 1, true)
        GameTooltip:AddLine("Checked: Picks makes a new plan by itself after every deep scan (new AH data). Your posts, auctions, bags, bank and mail wait for Refresh.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift") -- a checkbox
    f.autoRefresh:Hide()
    f.autoRefresh.label:Hide()

    -- the rows: Blizzard's scroll list with its bar (FRV-27, ui/table/List.lua); the wheel anywhere over the window
    -- scrolls it
    CreateList(f)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta) Scroll(delta) end) -- guide: table.wheel

    f.empty = Text(f, "GameFontHighlight", "TOP", 0, TOP - 60)
    f.empty:SetWidth(W - 160) -- Upgrades' texts about Pawn wrap inside the window
    f.empty:SetWordWrap(true)
    f.footer = Text(f, "GameFontHighlightSmall", "BOTTOMLEFT", 16, 14)
    f.footer:SetJustifyH("LEFT")
    -- Picks: "  ·  2 hidden" after the footer's line (FRV-193): the flip picks you hid; a click shows them all again
    -- and plans again, its tooltip lists them
    local hiddenPicks = CreateFrame("Button", nil, f)
    hiddenPicks:SetHeight(14)
    hiddenPicks:SetPoint("LEFT", f.footer, "RIGHT", 0, 0)
    hiddenPicks.text = Text(hiddenPicks, "GameFontHighlightSmall", "LEFT", 0, 0)
    hiddenPicks.text:SetTextColor(HINT_R, HINT_G, HINT_B) -- the light blue of the click hints: it can be clicked
    hiddenPicks:SetScript("OnClick", function()
        local n = #FM.TableHiddenFlips()
        FM.ShowHiddenFlips()
        FM.Print(n == 1 and "1 hidden flip pick shown again." or string_format("%d hidden flip picks shown again.", n))
        FM.PlanPicks()
        FM.RefreshTable()
    end)
    FM.TableTip(hiddenPicks, function(self)
        local list = FM.TableHiddenFlips()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(#list == 1 and "1 flip pick hidden" or string_format("%d flip picks hidden", #list))
        for _, h in ipairs(list) do
            GameTooltip:AddDoubleLine(Name(h.key), "up to " .. Money(h.e.top or h.e.levels[#h.e.levels]) .. GREY .. "  hidden " .. date("%H:%M", h.e.t) .. "|r",
                1, 1, 1, 1, 1, 1)
        end
        GameTooltip:AddLine("Each comes back by itself once its flip buys at another price (a new cheaper listing), or 24 hours after you hid it.", 0.6, 0.6, 0.6, true)
        GameTooltip:AddLine(FM.GuideHint("hidden.show"), HINT_R, HINT_G, HINT_B, true)
        GameTooltip:Show()
    end, "hover") -- a button, as Refresh: its tooltip on plain hover (FRV-186)
    hiddenPicks:Hide()
    f.hiddenPicks = hiddenPicks

    -- "x min ago" stays fresh, and the numbers follow a newer snapshot while the table stays open
    local elapsed = 0
    f:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 15 then
            elapsed = 0
            -- a snapshot newer than the numbers: compute again (returns at once when nothing changed)
            FM.EnsureTrade()
            f.status:SetText(StatusText())
            -- Flip and Upgrades: the age line comes, goes and counts up with the latest snapshot
            local tab = CurrentTab()
            if (tab.id == "flips" or tab.upgrades) and FlipStaleText(tab) ~= view.stale then Render() end
        end
    end)
    -- closing the table closes the filters dialog; opening it again opens only the table (not on Alt+Z: the table is
    -- still shown then)
    f:SetScript("OnHide", function(self)
        if self:IsShown() then return end
        view.filtersOpen = false
        if FM.FiltersDialogSync then FM.FiltersDialogSync(nil) end
    end)
    f:SetScript("OnShow", function()
        FM.EnsureTrade()
        if CurrentTab().farm and FM.EnsureFarm then FM.EnsureFarm() end
        T.rowsCache = nil
        Render()
    end)
    f:Hide()
    -- after its own OnShow / OnHide: the layer of "Marketplace window priority", raised when clicked (FRV-219)
    if FM.LayerRegister then FM.LayerRegister(f, "market", true) end
end

function FM.OpenTable(tab)
    -- the marketplace off (FRV-253): every way in (U, the AH's button, /fm, /fm upgrades, the settings page) says so
    if FM.MarketEnabled and not FM.MarketEnabled() then
        FM.PrintPartOff("market")
        return
    end
    -- a tab asked for by its id, also an id of before 1.89 (FRV-327, FRV-328: "vendor", "favs", "watch", "ignored");
    -- a tab hidden in Settings > Tabs opens nothing and says so in one chat line (FRV-330)
    local id, list
    if tab then
        id, list = FM.TableTabOf(tab)
        if id and not FM.TableTabChecked(id) then
            FM.TableHiddenLine(id)
            return
        end
    end
    if not FM.realm then FM.R() end
    if not T.frame then
        local ok, err = pcall(CreateTable)
        if not ok then
            FM.PrintError("Failed to create the marketplace window: " .. tostring(err))
            return
        end
    end
    if id then view.tab = id end
    -- a list of Items, or Learn's Level up (FRV-539)
    if list and id == "learn" then
        if FM.SetTableLearnList then FM.SetTableLearnList(list) end
    elseif list and FM.SetTableItemsList then
        FM.SetTableItemsList(list)
    end
    T.frame:Show()
    T.rowsCache = nil
    Render()
end

-- "<Tab> is hidden: Settings > Tabs" (FRV-330), for whatever would open a hidden tab
function FM.TableHiddenLine(id)
    local tab = TAB_BY_ID[id]
    FM.Print((tab and tab.label or tostring(id)) .. " is hidden: Settings > Tabs")
end

-- The Auction House group shows only while the AH is open (FRV-330): the strip follows at once (FM.ahOpen is set by
-- scan/DeepScan.lua's handlers, registered before these)
FM.On("AUCTION_HOUSE_SHOW", function() if T.frame and T.frame:IsShown() then Render() end end)
FM.On("AUCTION_HOUSE_CLOSED", function() if T.frame and T.frame:IsShown() then Render() end end)

-- The marketplace turned off (FRV-253): its window closes (its filters dialog with it)
function FM.CloseTable()
    if T.frame and T.frame:IsShown() then T.frame:Hide() end
end

function FM.ToggleTable()
    if T.frame and T.frame:IsShown() then
        T.frame:Hide()
    else
        if not T.frame then
            -- the tab saved last (an id of before 1.89 as the strip has it now: FM.TableTabOf); one hidden since, or an
            -- AH tab while the AH is closed, gives way to the first tab shown (Render)
            local id = FM.TableTabOf(Settings().tableTab)
            if id then view.tab = id end
        end
        FM.OpenTable()
    end
end

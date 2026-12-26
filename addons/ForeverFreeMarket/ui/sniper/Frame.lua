local _, FM = ...

-- The sniper window itself: where it opens, its parts made and laid out, opening and closing it, also with the AH
local SW = FM.SniperWindow

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local pcall = pcall
local math_max = math.max
local math_ceil = math.ceil
local string_lower = string.lower

local FRAME_NAME, PRICE_NAME, MANUAL_NAME, MIN_W, H = SW.FRAME_NAME, SW.PRICE_NAME, SW.MANUAL_NAME, SW.MIN_W, SW.H
local ROW_H, ROWS, LIST_LEFT, LIST_TOP, LIST_RIGHT = SW.ROW_H, SW.ROWS, SW.LIST_LEFT, SW.LIST_TOP, SW.LIST_RIGHT
local LIST_RIGHT_BAR, SCROLL_BAR_X, HINT_ROWS, HINT_H = SW.LIST_RIGHT_BAR, SW.SCROLL_BAR_X, SW.HINT_ROWS, SW.HINT_H
local HINT_W, CLEAR_W, CLEAR_GAP, CLEAR_WHAT = SW.HINT_W, SW.CLEAR_W, SW.CLEAR_GAP, SW.CLEAR_WHAT
local SEARCH_X, SEARCH_W, UNITS_W, ADD_W, ADD_GAP = SW.SEARCH_X, SW.SEARCH_W, SW.UNITS_W, SW.ADD_W, SW.ADD_GAP
local ADD_RIGHT, ADD_ROW_W, COL, NAME_X, NAME_W = SW.ADD_RIGHT, SW.ADD_ROW_W, SW.COL, SW.NAME_X, SW.NAME_W
local COL_GAP, ROW_TAIL, COLUMNS, GREY, hintKeys = SW.COL_GAP, SW.ROW_TAIL, SW.COLUMNS, SW.GREY, SW.hintKeys
local Settings, Name, IsNumber, Text, Button, Panel = SW.Settings, SW.Name, SW.IsNumber, SW.Text, SW.Button, SW.Panel
local Tooltip, HideTooltip, MoneyBoxes, UpdateNote = SW.Tooltip, SW.HideTooltip, SW.MoneyBoxes, SW.UpdateNote
local ClearMessage = SW.ClearMessage
local ExactKey, HideHints, MarkHint, Select = SW.ExactKey, SW.HideHints, SW.MarkHint, SW.Select
local ShowHints, UpdateAddButton, TakeCursorItem = SW.ShowHints, SW.UpdateAddButton, SW.TakeCursorItem
local OnInsertLink, SubmitSnipe, ShowHelp = SW.OnInsertLink, SW.SubmitSnipe, SW.ShowHelp
local InitRow = SW.InitRow
local SaveBudgetPct, ShowManual, SaveManual = SW.SaveBudgetPct, SW.ShowManual, SW.SaveManual
local BudgetTooltip, ClearClicked, ClearSomeClicked = SW.BudgetTooltip, SW.ClearClicked, SW.ClearSomeClicked
local ClearTooltip = SW.ClearTooltip

local W = MIN_W           -- the window's width: at least MIN_W, wider when the columns need it (Layout, FRV-128)
local LIST_W = W - LIST_LEFT - LIST_RIGHT_BAR -- the narrower list, with its scroll bar (Layout sets it again)
local manualRestore = false -- Esc in the manual budget: show the saved amount again
local reopenWithAH = false  -- the window hid because the AH closed: it comes back when the AH opens again
local hidingForAH = false

---------------------------------------------------------------- frame

-- Where it opens: a dragged position, else at the AH's right edge while the AH is open, else the screen's center
local function Place()
    local pos = Settings().snipePos
    if type(pos) == "table" and pos[1] then
        FM.WindowRestore(SW.frame, pos)
        return
    end
    local ah = _G.AuctionHouseFrame
    if FM.ahOpen and type(ah) == "table" and ah.IsShown and ah:IsShown() then
        local right, top = ah:GetRight(), ah:GetTop()
        local scale = ah:GetEffectiveScale() / UIParent:GetEffectiveScale()
        if IsNumber(right) and IsNumber(top) and IsNumber(scale) then
            FM.WindowPlace(SW.frame, "TOPLEFT", "BOTTOMLEFT", right * scale + 4, top * scale)
            return
        end
    end
    FM.WindowPlace(SW.frame, "CENTER", "CENTER", 0, 40)
end

-- The item box, the price, "max units" and Add in one row; Tab runs item > gold > silver > copper > units > item
local function CreateAddRow(f)
    local search = CreateFrame("EditBox", nil, f, "SearchBoxTemplate")
    search:SetSize(SEARCH_W, 22)
    search:SetPoint("TOPLEFT", f, "TOPLEFT", SEARCH_X, -74)
    search:SetMaxLetters(80)
    search.Instructions:SetText("Add an item")
    search:SetAltArrowKeyMode(false) -- the arrow keys reach OnArrowPressed (Blizzard's AutoComplete does the same)
    search:HookScript("OnTextChanged", function(self, userInput)
        if SW.settingText then return end
        if userInput then
            ClearMessage()
            if SW.selected and self:GetText() ~= SW.selectedText and string_lower(Name(SW.selected)) ~= string_lower(self:GetText() or "") then
                SW.selected = nil
            end
            ShowHints(self:GetText())
        elseif (self:GetText() or "") == "" then
            Select(nil) -- its clear button: the row empties
        end
        UpdateAddButton()
        UpdateNote()
    end)
    search:HookScript("OnEditFocusGained", function(self)
        if not SW.selected then ShowHints(self:GetText()) end
    end)
    search:HookScript("OnEditFocusLost", function()
        SW.searchLostAt = GetTime()
        C_Timer.After(0.2, function() -- let a click on a suggestion land first
            if SW.frame and not SW.frame.search:HasFocus() then HideHints() end
        end)
    end)
    search:HookScript("OnEscapePressed", HideHints)
    -- Enter: the marked suggestion (or the first), the focus goes to the price
    search:SetScript("OnEnterPressed", function(self)
        if SW.frame.hints:IsShown() and hintKeys[1] then
            Select(hintKeys[SW.marked > 0 and SW.marked or 1], true)
            return
        end
        local key = SW.selected or ExactKey(self:GetText())
        if key then Select(key, true) else self:ClearFocus() end
    end)
    search:SetScript("OnArrowPressed", function(_, arrow)
        local n = #hintKeys
        if not SW.frame.hints:IsShown() or n == 0 then return end
        if arrow == "DOWN" then
            MarkHint(SW.marked >= n and 1 or SW.marked + 1)
        elseif arrow == "UP" then
            MarkHint(SW.marked <= 1 and n or SW.marked - 1)
        end
    end)
    search:SetScript("OnReceiveDrag", TakeCursorItem) -- guide: snipe.drop
    search:HookScript("OnMouseUp", function()
        if CursorHasItem and CursorHasItem() then TakeCursorItem() end
    end)
    f.search = search

    local price = CreateFrame("Frame", PRICE_NAME, f, "MoneyInputFrameTemplate")
    price:SetPoint("LEFT", search, "RIGHT", 18, 0)
    MoneyInputFrame_SetOnValueChangedFunc(price, function()
        ClearMessage()
        UpdateNote()
    end)
    -- Enter in a price box adds or updates (Blizzard's own Enter moves the focus first)
    for _, box in ipairs(MoneyBoxes(price)) do
        box:HookScript("OnEnterPressed", function() SubmitSnipe() end)
    end
    f.price = price

    local units = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    units:SetSize(UNITS_W, 22)
    units:SetPoint("LEFT", price, "RIGHT", 14, 0)
    units:SetAutoFocus(false)
    units:SetNumeric(true)
    units:SetMaxLetters(5)
    units:SetJustifyH("RIGHT") -- numbers line up to the right (FRV-128)
    units:SetTextInsets(0, 4, 0, 0)
    units.hint = units:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    units.hint:SetPoint("LEFT", units, "LEFT", 1, 0)
    units.hint:SetText("max units")
    units:HookScript("OnTextChanged", function(self, userInput)
        self.hint:SetShown((self:GetText() or "") == "")
        if userInput then ClearMessage() end
    end)
    units:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        SubmitSnipe()
    end)
    units:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    units:SetScript("OnTabPressed", function()
        if IsShiftKeyDown() then price.copper:SetFocus() else search:SetFocus() end -- guide: snipe.keys
    end)
    units:SetScript("OnEnter", function(self)
        -- FRV-506: required by default, an item without it buys nothing
        local required = FM.SnipeUnitsRequired and FM.SnipeUnitsRequired()
        Tooltip(self, "ANCHOR_TOP", "Buy at most", (required
            and "Required (Settings > Sniper: Every sniped item needs max units): an item without it buys nothing."
            or "Empty: no limit but the budget.")
            .. " Sniping stops once that many units of the item are bought now (across days too). Update keeps what was bought, also with a new number or buyout; Refresh starts the count again at 0 and keeps the number.")
    end)
    units:SetScript("OnLeave", HideTooltip)
    f.units = units

    search:SetScript("OnTabPressed", function()
        if IsShiftKeyDown() then units:SetFocus() else price.gold:SetFocus() end -- guide: snipe.keys
    end)
    MoneyInputFrame_SetPreviousFocus(price, search)
    MoneyInputFrame_SetNextFocus(price, units)

    f.add = Button(f, "Add", ADD_W, function() SubmitSnipe() end)
    f.add:SetPoint("TOPRIGHT", f, "TOPRIGHT", -ADD_RIGHT, -74)
    -- the whole add row, from the item box to Add: the guided tour's sniper-add step outlines it (core/Tour.lua, FRV-167)
    local addRow = CreateFrame("Frame", nil, f)
    addRow:SetPoint("TOPLEFT", search, "TOPLEFT")
    addRow:SetPoint("BOTTOMRIGHT", f.add, "BOTTOMRIGHT")
    FM.TourAnchor("snipe.addRow", addRow)
    -- Refresh left of Update, only while an item of the list is loaded (FRV-153): the same save, Bought now from 0
    f.refresh = Button(f, "Refresh", ADD_W, function() SubmitSnipe(true) end)
    f.refresh:SetPoint("RIGHT", f.add, "LEFT", -ADD_GAP, 0)
    f.refresh:SetScript("OnEnter", function(self)
        Tooltip(self, "ANCHOR_TOP", "Refresh", "Save this item and start its Bought now count again at 0. Max units stay.")
    end)
    f.refresh:SetScript("OnLeave", HideTooltip)
    f.refresh:Hide()

    f.note = Text(f, "GameFontHighlightSmall", "TOPLEFT", 24, -104)
    f.note:SetWidth(W - 48)
    f.note:SetJustifyH("LEFT")
    f.note:SetWordWrap(false)
    FM.FitTip(f.note)

    -- suggestions under the item box, above everything else
    local hints = Panel(f)
    hints:SetFrameLevel(f:GetFrameLevel() + 30)
    hints:SetWidth(HINT_W)
    hints:SetPoint("TOPLEFT", search, "BOTTOMLEFT", -6, -2)
    hints.rows = {}
    for i = 1, HINT_ROWS do
        local b = CreateFrame("Button", nil, hints)
        b:SetSize(HINT_W - 8, HINT_H)
        b:SetPoint("TOPLEFT", hints, "TOPLEFT", 4, -3 - (i - 1) * HINT_H)
        b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(16, 16)
        b.icon:SetPoint("LEFT", b, "LEFT", 2, 0)
        b.price = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.price:SetPoint("RIGHT", b, "RIGHT", -4, 0)
        b.price:SetJustifyH("RIGHT")
        b.price:SetWidth(1) -- FM.FitText gives it its own once it has a price
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
        b.text:SetPoint("RIGHT", b.price, "LEFT", -8, 0)
        b.text:SetJustifyH("LEFT")
        b.text:SetWordWrap(false)
        FM.CutTip(b, b.text)
        b:SetScript("OnClick", function() if hintKeys[i] then Select(hintKeys[i], true) end end)
        hints.rows[i] = b
    end
    hints:Hide()
    f.hints = hints
end

-- The columns' x and width (COL) and the window's width (W, LIST_W), FRV-128: each column after the name as wide as
-- the widest of its header and its values, measured in their fonts (GetUnboundedStringWidth on a probe without
-- text afterwards), so nothing in it is cut with "..."; the window at least MIN_W wide, wide enough that the state
-- ends left of Buy also in the narrower list with its scroll bar, and wide enough for the add row with Refresh and
-- Update (FRV-153)
local function Layout(f)
    local probe = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local function Width(font, text)
        probe:SetFontObject(font)
        probe:SetText(text)
        local w = probe.GetUnboundedStringWidth and probe:GetUnboundedStringWidth()
        return IsNumber(w) and w or 0
    end
    COL.name, COL.nameW = NAME_X, NAME_W
    local x = NAME_X + NAME_W + COL_GAP
    for _, c in ipairs(COLUMNS) do
        local w = c.header and Width("GameFontNormalSmall", c.header) or 0
        for _, text in ipairs(c.samples()) do w = math_max(w, Width("GameFontHighlightSmall", text)) end
        w = w > 0 and math_ceil(w) + 2 or c.fallback
        COL[c.id], COL[c.id .. "W"] = x, w
        x = x + w + COL_GAP
    end
    probe:SetText("")
    W = math_max(MIN_W, ADD_ROW_W, LIST_LEFT + x + ROW_TAIL + LIST_RIGHT_BAR)
    LIST_W = W - LIST_LEFT - LIST_RIGHT_BAR
end

-- The headers' tooltips (FRV-128)
local HEADER_TIPS = {
    price = "The most the sniper pays per unit: the price you set in the add row, or the one a pick was sent with. A + after it: its picks have several prices, this is the highest one; the row's tooltip says how many units each is for.",
    cheap = "The cheapest unit of others in the item's last search; in green how many units are at or under your buyout.",
    now = "Units bought since the item's count was last reset, against its limit when it has one (190/300). Update keeps the count; Refresh starts it again at 0 with the limit kept, so does adding the item to the list again.",
    today = "Every unit of the item the sniper bought today on this character, whatever its limit or count.",
}

-- The list: a header and Blizzard's ScrollBox with its bar (it shows only with more than 8 items)
local function CreateList(f)
    f.headers = {}
    local function Header(label, x, tip)
        local fs = Text(f, "GameFontNormalSmall", "TOPLEFT", LIST_LEFT + x, -124)
        fs:SetText(label)
        f.headers[#f.headers + 1] = fs
        if not tip then return end
        local zone = CreateFrame("Frame", nil, f)
        zone:SetPoint("TOPLEFT", fs, "TOPLEFT", -2, 3)
        zone:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 2, -3)
        zone:EnableMouse(true)
        zone:SetScript("OnEnter", function(self) Tooltip(self, "ANCHOR_TOP", label, tip) end)
        zone:SetScript("OnLeave", HideTooltip)
    end
    Header("Item", COL.name)
    Header("Buyout", COL.price, HEADER_TIPS.price)
    Header("Cheapest now", COL.cheap, HEADER_TIPS.cheap)
    Header("Bought now", COL.now, HEADER_TIPS.now)
    Header("Bought today", COL.today, HEADER_TIPS.today)
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.45, 0.45, 0.45, 0.6)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", f, "TOPLEFT", LIST_LEFT, -138)
    line:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -138)

    local box = CreateFrame("Frame", nil, f, "WowScrollBoxList")
    local bottom = LIST_TOP - ROWS * ROW_H
    local bar = CreateFrame("EventFrame", nil, f, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", f, "TOPRIGHT", -SCROLL_BAR_X, LIST_TOP)
    bar:SetPoint("BOTTOMLEFT", f, "TOPRIGHT", -SCROLL_BAR_X, bottom)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_H)
    view:SetElementInitializer("Button", InitRow)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    -- the bar shows only with more than 8 items; without it the list (and every row's remove button) reaches the end
    -- of the header line (FRV-101), with it the list makes room for it (Blizzard's managed visibility, ScrollUtil.lua)
    local topLeft = CreateAnchor("TOPLEFT", f, "TOPLEFT", LIST_LEFT, LIST_TOP)
    ScrollUtil.AddManagedScrollBarVisibilityBehavior(box, bar,
        { topLeft, CreateAnchor("BOTTOMRIGHT", f, "TOPRIGHT", -LIST_RIGHT_BAR, bottom) },
        { topLeft, CreateAnchor("BOTTOMRIGHT", f, "TOPRIGHT", -LIST_RIGHT, bottom) })
    f.scrollBox = box
    f.scrollBar = bar

    f.empty = Text(f, "GameFontDisable", "CENTER", 0, 0, box, "CENTER")
    f.empty:SetWidth(LIST_W - 40)
    f.empty:SetText("No items yet. Add one above, or send a row of the marketplace here (its right-click menu, or Shift+LMB).")
end

-- The budget at the bottom (FRV-94): "Automatically refresh budget", the budget row, "Set budget manually"
local function CreateBudget(f)
    local auto = FM.TextCheck(f, "Automatically refresh budget", "GameFontHighlightSmall")
    auto.label:SetPoint("LEFT", f, "BOTTOMLEFT", 22, 92)
    auto:SetScript("OnClick", function(self)
        Settings().snipeAutoRefresh = self:GetChecked() and true or false
    end)
    auto:SetScript("OnEnter", function(self)
        Tooltip(self, "ANCHOR_TOP", "Automatically refresh budget", "Refresh budget when you reopen the snipe window.")
    end)
    auto:SetScript("OnLeave", HideTooltip)
    f.autoCheck = auto

    -- "Clear done", "Clear paused" and "Clear all" at the right end of that row (FRV-223, in place of FRV-171's
    -- "Clear"), one group whose right edge is on the refresh icon's below; Clear all after a second click within 3 s
    f.clear = Button(f, "Clear all", CLEAR_W, ClearClicked) -- guide: snipe.clearAll
    f.clear:SetPoint("RIGHT", f, "BOTTOMRIGHT", -16, 92)
    f.clearPaused = Button(f, CLEAR_WHAT.paused.label, CLEAR_W, function() ClearSomeClicked("paused") end)
    f.clearPaused:SetPoint("RIGHT", f.clear, "LEFT", -CLEAR_GAP, 0)
    f.clearDone = Button(f, CLEAR_WHAT.done.label, CLEAR_W, function() ClearSomeClicked("done") end)
    f.clearDone:SetPoint("RIGHT", f.clearPaused, "LEFT", -CLEAR_GAP, 0)
    for which, b in pairs({ all = f.clear, done = f.clearDone, paused = f.clearPaused }) do
        local kind = which ~= "all" and which or nil
        b:SetMotionScriptsWhileDisabled(true) -- the count also over a disabled button
        b:SetScript("OnEnter", function(self) ClearTooltip(self, kind) end)
        b:SetScript("OnLeave", HideTooltip)
    end

    -- hovering the budget row explains it
    local zone = CreateFrame("Frame", nil, f)
    zone:SetPoint("LEFT", f, "BOTTOMLEFT", 16, 62)
    zone:SetPoint("RIGHT", f, "BOTTOMRIGHT", -50, 62)
    zone:SetHeight(24)
    zone:EnableMouse(true)
    zone:SetScript("OnEnter", BudgetTooltip)
    zone:SetScript("OnLeave", HideTooltip)
    FM.TourAnchor("snipe.budget", zone) -- the guided tour's sniper-budget step (core/Tour.lua, FRV-167)
    local label = Text(zone, "GameFontNormalSmall", "LEFT", 6, 0)
    label:SetText("Budget")
    f.budgetPct = FM.NumberBox(f, 3)
    f.budgetPct:SetPoint("LEFT", label, "RIGHT", 12, 0)
    f.budgetPct:SetFrameLevel(zone:GetFrameLevel() + 2)
    f.budgetPct:HookScript("OnEditFocusLost", SaveBudgetPct)
    f.budgetPct:SetScript("OnEnter", BudgetTooltip)
    f.budgetPct:SetScript("OnLeave", HideTooltip)
    f.pctSign = Text(zone, "GameFontNormalSmall", "LEFT", 4, 0, f.budgetPct, "RIGHT")
    f.pctSign:SetText("%")
    local bar = CreateFrame("StatusBar", nil, zone)
    bar:SetPoint("LEFT", f.pctSign, "RIGHT", 10, 0)
    bar:SetPoint("RIGHT", zone, "RIGHT", -2, 0)
    bar:SetHeight(16)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    local barBg = bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints()
    barBg:SetColorTexture(0.15, 0.15, 0.15, 1)
    bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.text:SetPoint("LEFT", bar, "LEFT", 4, 0)
    bar.text:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
    bar.text:SetWordWrap(false)
    f.budgetBar = bar
    f.budgetNote = Text(zone, "GameFontHighlightSmall", "LEFT", 10, 0, f.pctSign, "RIGHT")
    f.budgetNote:SetText(GREY .. "starts when sniping starts at the AH|r")
    -- the refresh icon (the market table's): the budget again from your gold now, today's spending stays
    local refresh = CreateFrame("Button", nil, f, "RefreshButtonTemplate")
    refresh:SetSize(26, 26)
    refresh:SetPoint("RIGHT", f, "BOTTOMRIGHT", -16, 62)
    refresh:SetScript("OnClick", function() FM.SnipeRefreshBudget() end)
    refresh:HookScript("OnEnter", function(self)
        Tooltip(self, "ANCHOR_RIGHT", "Refresh budget",
            "The budget starts again from your gold now (or the manual amount). What the sniper spent today stays.")
    end)
    refresh:HookScript("OnLeave", HideTooltip)

    local manualCheck = FM.TextCheck(f, "Set budget manually", "GameFontHighlightSmall")
    manualCheck.label:SetPoint("LEFT", f, "BOTTOMLEFT", 22, 32)
    manualCheck:SetScript("OnClick", function(self)
        Settings().snipeManual = self:GetChecked() and true or false
        FM.RefreshSnipe()
    end)
    manualCheck:SetScript("OnEnter", function(self)
        Tooltip(self, "ANCHOR_TOP", "Set budget manually", "On: the budget is the amount right of it instead of the % of your gold (default off).")
    end)
    manualCheck:SetScript("OnLeave", HideTooltip)
    f.manualCheck = manualCheck
    local manual = CreateFrame("Frame", MANUAL_NAME, f, "MoneyInputFrameTemplate")
    manual:SetPoint("LEFT", manualCheck, "RIGHT", 16, 0)
    for _, box in ipairs(MoneyBoxes(manual)) do
        box:HookScript("OnEditFocusLost", function()
            if manualRestore then
                manualRestore = false
            else
                SaveManual()
            end
            ShowManual()
        end)
        -- Esc shows the saved amount again (its own handler would apply what was typed while clearing the focus)
        box:SetScript("OnEscapePressed", function(self)
            manualRestore = true
            self:ClearFocus()
        end)
        box:SetScript("OnEnter", function(self)
            Tooltip(self, "ANCHOR_TOP", "Budget: amount", "What all sniped items may spend together while Set budget manually is checked. Enter or click elsewhere to apply, Esc keeps the saved amount.")
        end)
        box:SetScript("OnLeave", HideTooltip)
    end
    f.manual = manual
end

local function CreateWindow()
    local ok, f = pcall(CreateFrame, "Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then
        f = CreateFrame("Frame", FRAME_NAME, UIParent)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 1)
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
        f.CloseButton = close
    end
    SW.frame = f
    Layout(f)
    f:SetSize(W, H)
    -- the guided tour's sniper steps keep their bubbles beside this window (core/Tour.lua, FRV-167)
    FM.TourAnchor("snipe.window", f)
    -- fully opaque, so nothing shows through or takes its clicks; its layer comes from "Sniper window priority"
    -- (FM.LayerRegister at the end, ui/Layers.lua; always DIALOG, above the market table, until 1.59)
    local solid = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    solid:SetPoint("TOPLEFT", 2, -2)
    solid:SetPoint("BOTTOMRIGHT", -2, 2)
    solid:SetColorTexture(0.05, 0.05, 0.05, 1)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        Settings().snipePos = FM.WindowPoint(self)
    end)
    -- an item dragged onto the window goes into the add row (FRV-41)
    f:SetScript("OnReceiveDrag", TakeCursorItem) -- guide: snipe.drop
    f:SetScript("OnMouseUp", function()
        if CursorHasItem and CursorHasItem() then TakeCursorItem() end
    end)
    tinsert(UISpecialFrames, FRAME_NAME) -- guide: window.esc, snipe.close

    local title = Text(f, "GameFontNormal", "TOP", 0, -6)
    FM.FitText(title, "|cFFFF8000Forever|r Free Market Sniper", 240)
    if type(f.TitleText) == "table" and f.TitleText.SetText then f.TitleText:SetText("") end

    -- the gear left of the X (FRV-597), the marketplace's (FRV-249): Settings > Sniper
    local gear = FM.SettingsGear(f, "sniper", "Sniper") -- guide: snipe.settings
    gear:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Settings")
        GameTooltip:AddLine("Open the sniper's settings.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    gear:SetScript("OnLeave", HideTooltip)
    f.gear = gear

    -- the ? left of it shows the sniper's help on hover; a click opens or closes the help page (FRV-449, ui/Help.lua)
    local help = CreateFrame("Button", nil, f)
    help:SetSize(20, 20)
    help:SetPoint("RIGHT", gear, "LEFT", -2, 0)
    help:SetFrameLevel(f:GetFrameLevel() + 5)
    local q = help:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    q:SetPoint("CENTER")
    q:SetText("?")
    help:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    help:SetScript("OnEnter", ShowHelp)
    help:SetScript("OnLeave", HideTooltip)
    help:SetScript("OnClick", function() FM.HelpToggle("sniper") end) -- guide: snipe.help

    -- the banner under the title (FRV-40)
    local banner = CreateFrame("Frame", nil, f)
    banner:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -28)
    banner:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -28)
    banner:SetHeight(38)
    banner.bg = banner:CreateTexture(nil, "BACKGROUND")
    banner.bg:SetAllPoints()
    banner.text = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    banner.text:SetPoint("LEFT", banner, "LEFT", 10, 0)
    banner.text:SetPoint("RIGHT", banner, "RIGHT", -10, 0)
    banner.text:SetJustifyH("LEFT")
    banner.text:SetJustifyV("MIDDLE")
    banner.text:SetHeight(36)
    FM.FitTip(banner.text) -- (two lines, then it is cut)
    -- the wheel light at the banner's right end, above Add (FRV-128); "Try again" left of it
    local light = CreateFrame("Frame", nil, banner)
    light:SetSize(36, 22)
    light:SetPoint("RIGHT", banner, "RIGHT", -6, 0)
    light:EnableMouse(true)
    light.text = light:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    light.text:SetPoint("CENTER")
    light:SetScript("OnEnter", function(self)
        Tooltip(self, "ANCHOR_BOTTOM", "Mouse wheel: " .. (self.on and "ON" or "OFF"),
            "Lights up while your mouse wheel steps reach the sniper. Hold Shift to scroll a window instead: Shift + wheel never buys.")
    end)
    light:SetScript("OnLeave", HideTooltip)
    banner.light = light
    -- the guided tour's sniper-wheel step points at the light, else at the banner (core/Tour.lua, FRV-167)
    FM.TourAnchor("snipe.light", light)
    FM.TourAnchor("snipe.banner", banner)
    banner.retry = Button(banner, "Try again", 96, function() FM.SnipeStart() end)
    banner.retry:SetPoint("RIGHT", light, "LEFT", -6, 0)
    banner.retry:Hide()
    banner.pulse = banner:CreateAnimationGroup()
    local fade = banner.pulse:CreateAnimation("Alpha")
    fade:SetFromAlpha(0.3)
    fade:SetToAlpha(1)
    fade:SetDuration(0.45)
    f.banner = banner

    CreateAddRow(f)
    CreateList(f)
    CreateBudget(f)

    -- Shift+click an item while the item box has the focus (FRV-41; ChatEdit_InsertLink is its deprecated alias)
    if type(ChatFrameUtil) == "table" and type(ChatFrameUtil.InsertLink) == "function" then
        hooksecurefunc(ChatFrameUtil, "InsertLink", OnInsertLink) -- guide: snipe.shiftClick
    end

    f:SetScript("OnShow", function()
        Place()
        FM.snipeWindowShown = true
        -- "Automatically refresh budget": the budget starts again from your gold whenever the window opens (FRV-94)
        if Settings().snipeAutoRefresh then FM.SnipeRefreshBudget(true) end
        FM.SnipeStart()
        FM.RefreshSnipe()
    end)
    f:SetScript("OnHide", function()
        FM.snipeWindowShown = false
        if not hidingForAH then reopenWithAH = false end -- closed by hand (x, Esc, the key): it stays closed
        SW.clearUntil = nil -- a Clear all waiting for its second click is forgotten
        HideHints()
        FM.SnipeStop()
    end)
    f:Hide()
    -- after its own OnShow / OnHide: the layer of "Sniper window priority", raised when clicked (FRV-219)
    if FM.LayerRegister then FM.LayerRegister(f, "sniper", true, Place) end
    return f
end

-- Open the window (key: load that item into the add row; focus "units": its max units box gets the focus, FRV-506: an
-- item added without a plan; "price": its price box, FRV-712: an item to add or edit); the sniper off (FRV-253): one line instead
function FM.ShowSnipe(key, focus)
    if FM.SniperEnabled and not FM.SniperEnabled() then
        FM.PrintPartOff("sniper")
        return
    end
    if not SW.frame then CreateWindow() end
    if not SW.frame:IsShown() then SW.frame:Show() end
    if key then Select(key, focus == "price") end
    if key and focus == "units" then SW.frame.units:SetFocus() end
    FM.RefreshSnipe()
end

function FM.ToggleSnipe()
    if SW.frame and SW.frame:IsShown() then
        SW.frame:Hide()
    else
        FM.ShowSnipe()
    end
end

-- Whether the sniper window is shown (the tour, ui/Tour.lua)
function FM.SnipeShown()
    return SW.frame ~= nil and SW.frame:IsShown() and true or false
end

-- The sniper turned off (FRV-253): its window closes as if by hand (it does not come back with the AH), sniping stops
function FM.HideSnipe()
    reopenWithAH = false
    if SW.frame and SW.frame:IsShown() then SW.frame:Hide() end
end


-- It follows the AH (FRV-39): it hides when the AH closes and comes back when the AH opens again in this session
-- (unless Settings > Sniper > Sniper window switches that off, FRV-596), but not when it was closed by hand meanwhile. A
-- frame later: Esc closes the AH before the special frames (CloseWindows, then CloseSpecialWindows), so an Esc that closes both hides it by hand first and it stays closed
FM.On("AUCTION_HOUSE_CLOSED", function()
    C_Timer.After(0, function()
        if FM.ahOpen or not (SW.frame and SW.frame:IsShown()) then return end
        hidingForAH = true
        SW.frame:Hide()
        hidingForAH = false
        reopenWithAH = true
    end)
end)

FM.On("AUCTION_HOUSE_SHOW", function()
    if not reopenWithAH or (SW.frame and SW.frame:IsShown()) then return end
    -- the sniper off, or "Reopen it with the Auction House" (FRV-596): it stays closed
    if (FM.SniperEnabled and not FM.SniperEnabled()) or not FM.GetSettings().snipeReopen then
        reopenWithAH = false
        return
    end
    reopenWithAH = false
    -- a moment later, once Blizzard has shown the AH frame it opens next to
    C_Timer.After(0, function()
        if FM.ahOpen and not (SW.frame and SW.frame:IsShown()) then FM.ShowSnipe() end
    end)
end)

-- A never seen item's name arrived: the item box and the list show it
FM.On("GET_ITEM_INFO_RECEIVED", function(itemID)
    if not (SW.frame and SW.frame:IsShown()) or not IsNumber(itemID) then return end
    local key = tostring(itemID)
    if SW.selected == key and SW.frame.search:GetText() == SW.selectedText then
        SW.selectedText = Name(key)
        SW.settingText = true
        SW.frame.search:SetText(SW.selectedText)
        SW.settingText = false
        SW.frame.search:SetCursorPosition(0)
        UpdateNote()
    end
    if SW.selected == key or FM.IsSniped(key) then FM.RefreshSnipe() end
end)

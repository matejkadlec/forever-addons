local _, ns = ...

local L = ns.L
local COLOR = ns.COLOR

-- The binding table: a normal movable window (not the Settings panel, which takes the game's input), so the game
-- stays playable while it is open. One row per keyboard key of the table: the key, the action it runs now (icon and
-- name), the gamepad button or chord (click it and press the pad, or right-click it for a list; the X clears it), the
-- status and a minus that removes the row. Add a row takes the next key pressed (FRV-594). The window edits a copy of the
-- saved rows: Save writes it (ForeverGamepadRebind.lua: ns.Save), Revert drops the edits, Reset to default layout puts
-- back the table of FRV-227.

local CreateFrame = CreateFrame
local ipairs = ipairs
local type = type
local string_format = string.format

local FRAME_NAME = "ForeverGamepadRebindFrame"
local W, H = 746, 540
local ROW_H = 22
local LIST_TOP = -62
local LIST_BOTTOM = 96
-- Column x positions inside a row and their widths
local KEY_X, KEY_W = 6, 112
local ACTION_X, ACTION_W = 122, 240
local CHORD_X, CHORD_W = 368, 132
local CLEAR_X = 502
local STATUS_X, STATUS_W = 528, 144
local REMOVE_X = 676
-- Seconds a press is waited for after a click on a gamepad cell or on Add a row
local CAPTURE_TIMEOUT = 10

local frame
local rowFrames = {}
-- The rows being edited ({ [key] = chord or "" }) and the saved ones they started from
local edit
local editBase
-- The keyboard key whose row waits for a press on the pad, or whether Add a row waits for a key; the triggers held during
-- it, and the capture's number (for its timeout)
local captureKey
local isAdding = false
local heldTriggers = {}
local captureToken = 0
-- The keyboard key of the marked row: the one added last, or found when its key was pressed again
local selectedKey

local Refresh

-- The rows the window shows: the edits, else what is saved. Edits of a table that was replaced since (an import, another
-- set in use) are gone with it
local function EditRows()
    if not edit or not ns.SameRows(editBase, ns.SavedRows()) then
        edit = ns.CopyRows(ns.SavedRows())
        editBase = ns.CopyRows(edit)
    end
    return edit
end

-- True while the edits differ from what is saved
local function IsDirty()
    return edit ~= nil and not ns.SameRows(edit, ns.SavedRows())
end

--------------------------------------------------------------------------------
-- Pressing a chord on the pad, or the key of a new row
--------------------------------------------------------------------------------

-- keepsKeyboard: a key went down just now; the window keeps the keyboard until it is up again (OnKeyRelease), so the
-- game sees no half of that press (CustomBindingButtonMixin does the same)
local function StopCapture(keepsKeyboard)
    if not (captureKey or isAdding) then
        return
    end
    captureKey = nil
    isAdding = false
    heldTriggers = {}
    frame:EnableGamePadButton(false)
    if not keepsKeyboard then
        frame:EnableKeyboard(false)
    end
end

-- Stop waiting when nothing was pressed in time
local function StartTimeout()
    captureToken = captureToken + 1
    local token = captureToken
    C_Timer.After(CAPTURE_TIMEOUT, function()
        if (captureKey or isAdding) and captureToken == token then
            StopCapture()
            Refresh()
        end
    end)
end

-- Give a key's row a chord ("" clears it); the row may be gone since the click (a pick list still open)
local function SetChord(key, chord)
    StopCapture()
    local rows = EditRows()
    if rows[key] then
        rows[key] = chord
    end
    Refresh()
end

-- A pad button went down while a cell waits: a trigger is held for the chord, any other button makes it
local function OnCapturePress(_, button)
    if not captureKey or type(button) ~= "string" then
        return
    end
    if ns.TRIGGERS[button] then
        heldTriggers[button] = true
        return
    end
    local held = ns.HeldModifiers()
    local mods = {
        ALT = held.ALT,
        SHIFT = held.SHIFT or heldTriggers.PADLTRIGGER == true,
        CTRL = held.CTRL or heldTriggers.PADRTRIGGER == true
    }
    local chord = ns.BuildChord(button, mods)
    if not ns.IsChord(chord) then
        -- not a pad button (a key or the mouse): keep waiting
        return
    end
    SetChord(captureKey, chord)
end

local function OnCaptureRelease(_, button)
    if type(button) == "string" then
        heldTriggers[button] = nil
    end
end

-- Wait for a press on the pad for a key's row (the window takes the pad's buttons until then)
local function StartCapture(key)
    StopCapture()
    captureKey = key
    frame:EnableGamePadButton(true)
    StartTimeout()
    Refresh()
end

-- Wait for the key of a new row (the window takes the keyboard until then)
local function StartAdding()
    StopCapture()
    isAdding = true
    frame:EnableKeyboard(true)
    StartTimeout()
    Refresh()
end

-- Bring a key's row into view
local function ScrollToRow(key)
    local scroll = frame.scroll
    if scroll.UpdateScrollChildRect then
        scroll:UpdateScrollChildRect() -- a row was added: the list is longer
    end
    local offset, height = scroll:GetVerticalScroll(), scroll:GetHeight()
    if type(offset) ~= "number" or type(height) ~= "number" then
        return
    end
    for index, row in ipairs(ns.RowList(EditRows())) do
        if row.key == key then
            local top = (index - 1) * ROW_H
            if top < offset then
                scroll:SetVerticalScroll(top)
            elseif top + ROW_H > offset + height then
                scroll:SetVerticalScroll(top + ROW_H - height)
            end
        end
    end
end

-- Add a row without a gamepad button for a pressed key, or mark the row the key has already
local function AddRow(key)
    local rows = EditRows()
    if rows[key] == nil and not ns.IsDefaultKey(key) and #ns.AddedKeys(rows) >= ns.MAX_ADDED then
        ns.PrintError(string_format(L.ERROR_ROWS_FULL, ns.KeyLabel(key), ns.MAX_ADDED))
        Refresh()
        return
    end
    rows[key] = rows[key] or ""
    selectedKey = key
    Refresh()
    ScrollToRow(key)
end

-- A key went down while Add a row waits: a modifier alone is held for the key, Escape cancels
local function OnKeyPress(_, key)
    if not isAdding or ns.IsSecret(key) then
        return
    end
    if key == "ESCAPE" then
        StopCapture(true)
        Refresh()
        return
    end
    local pressed = ns.PressedKey(key, ns.HeldModifiers())
    if pressed then
        StopCapture(true)
        AddRow(pressed)
    end
end

local function OnKeyRelease()
    if not isAdding then
        frame:EnableKeyboard(false)
    end
end

-- The Add a row button: the left button starts and stops the waiting, another one is the pressed key while it waits
local function OnAddClick(_, mouseButton)
    local isWaiting = isAdding
    if mouseButton == "LeftButton" then
        if isWaiting then
            StopCapture()
            Refresh()
        else
            StartAdding()
        end
        return
    end
    local pressed = isWaiting and ns.PressedKey(mouseButton, ns.HeldModifiers())
    if pressed then
        StopCapture()
        AddRow(pressed)
    end
end

-- Take a row out of the table; Save removes the keybinding this AddOn wrote for it
local function RemoveRow(key)
    StopCapture()
    EditRows()[key] = nil
    if selectedKey == key then
        selectedKey = nil
    end
    Refresh()
end

--------------------------------------------------------------------------------
-- The pick list
--------------------------------------------------------------------------------

-- The list of pad buttons, alone and with the left trigger, the right one or both, for a key's row
local function OpenPickList(owner, key)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, rootDescription)
        rootDescription:CreateTitle(string_format(L.PICK_TITLE, ns.KeyLabel(key)))
        for _, mods in ipairs(ns.PICK_MODIFIERS) do
            local group = rootDescription:CreateButton(ns.PickLabel(mods))
            for _, button in ipairs(ns.BUTTONS) do
                local chord = ns.BuildChord(button, mods)
                group:CreateButton(ns.ChordLabel(chord), function()
                    SetChord(key, chord)
                end)
            end
        end
        rootDescription:CreateDivider()
        rootDescription:CreateButton(L.PICK_CLEAR, function()
            SetChord(key, "")
        end)
    end)
end

--------------------------------------------------------------------------------
-- Rows
--------------------------------------------------------------------------------

-- Show a tooltip with a title and lines of text
local function ShowTooltip(owner, title, ...)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 1, 1)
    for i = 1, select("#", ...) do
        local line = select(i, ...)
        if line then
            GameTooltip:AddLine(line, nil, nil, nil, true)
        end
    end
    GameTooltip:Show()
end

local function HideTooltip()
    GameTooltip:Hide()
end

local function CreateRow(parent, index)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(W - 50, ROW_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * ROW_H)
    -- row.rowKey: the keyboard key it shows now (UpdateRow)

    -- the marked row: just added, or found when its key was pressed again
    local mark = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    mark:SetAllPoints()
    mark:SetColorTexture(1, 0.5, 0, 0.25)
    mark:Hide()
    row.mark = mark

    -- every other row a little lighter, so the eye keeps its line
    if index % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.04)
    end

    local key = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    key:SetPoint("LEFT", row, "LEFT", KEY_X, 0)
    key:SetWidth(KEY_W)
    key:SetJustifyH("LEFT")
    key:SetWordWrap(false)
    row.key = key

    -- the action: icon and name, with a tooltip (the right mouse button's row says what it does not cover)
    local action = CreateFrame("Frame", nil, row)
    action:SetPoint("LEFT", row, "LEFT", ACTION_X, 0)
    action:SetSize(ACTION_W, ROW_H)
    local icon = action:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", action, "LEFT", 0, 0)
    local name = action:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    name:SetPoint("LEFT", icon, "RIGHT", 4, 0)
    name:SetWidth(ACTION_W - 22)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    action.icon = icon
    action.name = name
    action:SetScript("OnEnter", function(self)
        if self.tooltip then
            ShowTooltip(self, self.title or "", self.tooltip)
        end
    end)
    action:SetScript("OnLeave", HideTooltip)
    row.action = action

    -- the gamepad cell: click and press the pad, right-click for the list
    local chord = CreateFrame("Button", FRAME_NAME .. "Chord" .. index, row, "UIPanelButtonTemplate")
    chord:SetSize(CHORD_W, ROW_H - 2)
    chord:SetPoint("LEFT", row, "LEFT", CHORD_X, 0)
    chord:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    chord:SetScript("OnClick", function(self, mouseButton)
        if mouseButton == "RightButton" then
            OpenPickList(self, row.rowKey)
        elseif captureKey == row.rowKey then
            StopCapture()
            Refresh()
        else
            StartCapture(row.rowKey)
        end
    end)
    chord:SetScript("OnEnter", function(self)
        ShowTooltip(self, L.COLUMN_CHORD, string_format(L.CHORD_TOOLTIP, ns.ModLabel("SHIFT"), ns.ModLabel("CTRL")),
            L.CHORD_TOOLTIP_PICK)
    end)
    chord:SetScript("OnLeave", HideTooltip)
    row.chord = chord

    local clear = CreateFrame("Button", FRAME_NAME .. "Clear" .. index, row, "UIPanelCloseButtonNoScripts")
    clear:SetSize(20, 20)
    clear:SetPoint("LEFT", row, "LEFT", CLEAR_X, 0)
    clear:SetScript("OnClick", function()
        SetChord(row.rowKey, "")
    end)
    clear:SetScript("OnEnter", function(self)
        ShowTooltip(self, L.CLEAR_TOOLTIP)
    end)
    clear:SetScript("OnLeave", HideTooltip)
    row.clear = clear

    -- the status, with its full text in a tooltip
    local status = CreateFrame("Frame", nil, row)
    status:SetPoint("LEFT", row, "LEFT", STATUS_X, 0)
    status:SetSize(STATUS_W, ROW_H)
    local text = status:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    text:SetAllPoints()
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    status.text = text
    status:SetScript("OnEnter", function(self)
        if self.full then
            ShowTooltip(self, L.COLUMN_STATUS, self.full)
        end
    end)
    status:SetScript("OnLeave", HideTooltip)
    row.status = status

    local remove = CreateFrame("Button", FRAME_NAME .. "Remove" .. index, row)
    remove:SetSize(16, 16)
    remove:SetPoint("LEFT", row, "LEFT", REMOVE_X, 0)
    remove:SetNormalTexture("Interface\\Buttons\\UI-MinusButton-UP")
    remove:SetPushedTexture("Interface\\Buttons\\UI-MinusButton-DOWN")
    remove:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
    remove:SetScript("OnClick", function()
        HideTooltip()
        RemoveRow(row.rowKey)
    end)
    remove:SetScript("OnEnter", function(self)
        ShowTooltip(self, L.REMOVE_TOOLTIP, string_format(L.REMOVE_TOOLTIP_TEXT, frame.writeButton))
    end)
    remove:SetScript("OnLeave", HideTooltip)
    row.remove = remove
    return row
end

-- The actions with a keybinding of this AddOn that a plan removes (a row cleared or moved, or the AddOn off)
local function RemovingActions(plan)
    local actions = {}
    for _, entry in ipairs(plan.remove) do
        actions[entry.action] = true
    end
    return actions
end

-- button: the one that writes the keybindings, Save or Apply; isOff: the AddOn is off
local function UpdateRow(row, r, removing, saved, button, isOff)
    row.rowKey = r.key
    row.mark:SetShown(r.key == selectedKey)
    -- a row that is not saved yet is yellow, as an edited chord is
    row.key:SetText((saved[r.key] == nil and COLOR.YELLOW or COLOR.WHITE) .. ns.KeyLabel(r.key) .. "|r")

    local isRightClick = r.key == ns.RIGHT_CLICK_KEY
    local actionName = ns.ActionName(r.action)
    if isRightClick then
        actionName = string_format(L.RIGHT_CLICK_ACTION, actionName)
    end
    local icon = r.action ~= "" and ns.ActionIcon(r.action) or nil
    row.action.icon:SetTexture(icon or nil)
    row.action.icon:SetShown(icon ~= nil)
    row.action.name:ClearAllPoints()
    if icon then
        row.action.name:SetPoint("LEFT", row.action.icon, "RIGHT", 4, 0)
    else
        row.action.name:SetPoint("LEFT", row.action, "LEFT", 0, 0)
    end
    row.action.name:SetText(r.action ~= "" and actionName or (COLOR.GREY .. L.NOTHING .. "|r"))
    row.action.title = actionName
    row.action.tooltip = isRightClick and L.RIGHT_CLICK_TOOLTIP or nil

    -- the cell's text: waiting for a press, the chord (yellow while it is an unsaved edit) or "-"
    local chordText
    if captureKey == r.key then
        chordText = COLOR.YELLOW .. L.CHORD_PRESS .. "|r"
    elseif r.chord == "" then
        chordText = L.CHORD_NONE
    else
        chordText = ns.ChordLabel(r.chord)
        if (saved[r.key] or "") ~= r.chord then
            chordText = COLOR.YELLOW .. chordText .. "|r"
        end
    end
    row.chord:SetText(chordText)
    row.clear:SetEnabled(r.chord ~= "")

    local text, color = ns.RowStatus(r, ns.ActionName, removing[r.action] == true, button, isOff)
    row.status.text:SetText(color .. text .. "|r")
    row.status.full = text
end

-- Sync the window with the edits and the keybindings in use
Refresh = function()
    if not (frame and frame:IsShown()) then
        return
    end
    local rows = EditRows()
    local plan = ns.CurrentPlan(rows)
    local isOff = not ns.IsEnabled()
    -- what the button changes in the keybindings: while the AddOn is off it only takes out what is still written
    local target = isOff and ns.CurrentPlan(ns.ClearedRows()) or plan
    local removing = RemovingActions(target)
    local saved = ns.SavedRows()
    local asksFirst = ns.AsksFirst()
    -- a character's own table reaches the account keybindings, and an AddOn that is off leaves any, only by Apply
    local usesApply = asksFirst or isOff and #target.remove > 0
    frame.writeButton = usesApply and L.APPLY or L.SAVE
    for index, r in ipairs(plan.rows) do
        rowFrames[index] = rowFrames[index] or CreateRow(frame.content, index)
        UpdateRow(rowFrames[index], r, removing, saved, frame.writeButton, isOff)
        rowFrames[index]:Show()
    end
    for index = #plan.rows + 1, #rowFrames do
        rowFrames[index]:Hide()
    end
    frame.content:SetHeight(math.max(1, #plan.rows * ROW_H))
    frame.add:SetText(isAdding and COLOR.YELLOW .. L.ADD_PRESS .. "|r" or L.ADD_ROW)

    -- the state line: Add a row waiting for its key, unsaved (also edits made after a Save that still waits), a Save
    -- waiting, off, a gamepad menu, combat, and where Save writes or what Apply removes
    local parts = {}
    if isAdding then
        parts[1] = COLOR.YELLOW .. L.STATE_ADDING .. "|r"
    end
    if IsDirty() then
        parts[#parts + 1] = COLOR.ORANGE .. (InCombatLockdown() and L.STATE_UNSAVED_COMBAT or L.STATE_UNSAVED) .. "|r"
    elseif ns.SavePending() then
        parts[#parts + 1] = COLOR.ORANGE .. L.STATE_PENDING .. "|r"
    end
    if isOff then
        parts[#parts + 1] = COLOR.ORANGE .. string_format(L.STATE_OFF, ns.SLASH_COMMAND) .. "|r"
        if #target.remove > 0 then
            parts[#parts + 1] = string_format(L.STATE_OFF_APPLY, #target.remove,
                ns.CharacterSet() and L.OFFER_CHARACTER or L.OFFER_ACCOUNT)
        end
    else
        local overrideState = ns.OverrideState()
        if overrideState == "menu" then
            parts[#parts + 1] = COLOR.ORANGE .. L.STATE_MENU .. "|r"
        elseif overrideState == "combat" then
            parts[#parts + 1] = COLOR.ORANGE .. L.STATE_COMBAT_OVERRIDES .. "|r"
        end
        parts[#parts + 1] = ns.CharacterSet() and L.STATE_SET_CHARACTER or asksFirst and L.STATE_SET_OWN
            or L.STATE_SET_ACCOUNT
    end
    frame.state:SetText(table.concat(parts, "  |  "))

    -- Save works when there is something to save or write; Revert while there are edits. Where Apply writes, edits are
    -- saved first and written with a second click: then the button is Apply
    local dirty = IsDirty()
    frame.isApply = usesApply and not dirty
    frame.save:SetText(frame.isApply and L.APPLY or L.SAVE)
    frame.save:SetEnabled(dirty or #target.write > 0 or #target.remove > 0)
    frame.revert:SetEnabled(dirty)
end
ns.RefreshWindow = Refresh

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------

local function CreateHeader(parent, text, x, width)
    local header = parent:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    header:SetPoint("TOPLEFT", parent, "TOPLEFT", 14 + x, LIST_TOP + 16)
    header:SetWidth(width)
    header:SetJustifyH("LEFT")
    header:SetText(text)
    return header
end

local function CreateButton(parent, name, text, width, onClick)
    local button = CreateFrame("Button", name, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 24)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

local function CreateWindow()
    local ok, f = pcall(CreateFrame, "Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then
        f = CreateFrame("Frame", FRAME_NAME, UIParent)
        local background = f:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints()
        background:SetColorTexture(0, 0, 0, 0.88)
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
    end
    frame = f
    f:SetSize(W, H)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetDontSavePosition(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        ns.SetWindowPosition({ point = point, relPoint = relPoint, x = x, y = y })
    end)
    f:SetScript("OnShow", Refresh)
    f:SetScript("OnHide", function()
        StopCapture()
        f:EnableKeyboard(false)
        selectedKey = nil
        HideTooltip()
    end)
    f:SetScript("OnGamePadButtonDown", OnCapturePress)
    f:SetScript("OnGamePadButtonUp", OnCaptureRelease)
    f:SetScript("OnKeyDown", OnKeyPress)
    f:SetScript("OnKeyUp", OnKeyRelease)
    -- the pad's presses reach the window only while a cell waits for one (EnableGamePadButton in StartCapture), the
    -- keyboard's only while Add a row does (EnableKeyboard in StartAdding); after the scripts, in case setting one
    -- turns its input on
    f:EnableGamePadButton(false)
    f:EnableKeyboard(false)
    tinsert(UISpecialFrames, FRAME_NAME)

    local position = ns.GetWindowPosition()
    if position then
        f:SetPoint(position.point, UIParent, position.relPoint, position.x, position.y)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", f, "TOP", 0, -6)
    title:SetText(L.WINDOW_TITLE)
    if type(f.TitleText) == "table" and f.TitleText.SetText then
        f.TitleText:SetText("")
    end

    CreateHeader(f, L.COLUMN_KEY, KEY_X, KEY_W)
    CreateHeader(f, L.COLUMN_ACTION, ACTION_X, ACTION_W)
    CreateHeader(f, L.COLUMN_CHORD, CHORD_X, CHORD_W)
    CreateHeader(f, L.COLUMN_STATUS, STATUS_X, STATUS_W)

    -- the rows in a scroll frame (the default layout is taller than the window); Refresh makes their frames
    local scroll = CreateFrame("ScrollFrame", "ForeverGamepadRebindScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 14, LIST_TOP)
    scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -32, LIST_BOTTOM)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(W - 50, #ns.DEFAULT_ROWS * ROW_H)
    scroll:SetScrollChild(content)
    f.scroll = scroll
    f.content = content

    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.45, 0.45, 0.45, 0.6)
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, LIST_BOTTOM - 4)
    line:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, LIST_BOTTOM - 4)

    local hint = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 14, LIST_BOTTOM - 10)
    hint:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -14, LIST_BOTTOM - 10)
    hint:SetJustifyH("LEFT")
    hint:SetText(L.WINDOW_HINT)

    local state = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    state:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 14, LIST_BOTTOM - 40)
    state:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -14, LIST_BOTTOM - 40)
    state:SetJustifyH("LEFT")
    f.state = state

    local save = CreateButton(f, FRAME_NAME .. "Save", L.SAVE, 110, function()
        StopCapture()
        if frame.isApply then
            ns.Apply()
            Refresh()
            return
        end
        ns.Save(EditRows())
        -- once saved the window shows what is saved (or what waits for the end of combat)
        edit = nil
        selectedKey = nil
        Refresh()
    end)
    save:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 12)
    f.save = save

    local revert = CreateButton(f, FRAME_NAME .. "Revert", L.REVERT, 110, function()
        StopCapture()
        edit = nil
        selectedKey = nil
        Refresh()
    end)
    revert:SetPoint("LEFT", save, "RIGHT", 8, 0)
    f.revert = revert

    local add = CreateButton(f, FRAME_NAME .. "Add", L.ADD_ROW, 130, OnAddClick)
    add:SetPoint("LEFT", revert, "RIGHT", 8, 0)
    add:RegisterForClicks("AnyUp")
    add:SetScript("OnEnter", function(self)
        ShowTooltip(self, L.ADD_ROW, L.ADD_TOOLTIP, L.ADD_TOOLTIP_MOUSE)
    end)
    add:SetScript("OnLeave", HideTooltip)
    f.add = add

    local reset = CreateButton(f, FRAME_NAME .. "Reset", L.RESET, 190, function()
        StopCapture()
        -- an open window has its edits; with them stays which saved table they are of
        EditRows()
        edit = ns.DefaultRows()
        selectedKey = nil
        Refresh()
    end)
    reset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 12)
    f.reset = reset

    f:Hide()
end

-- Show the window (the menu of Jim's Forever AddOns, the settings page's button)
function ns.ShowWindow()
    if not frame then
        CreateWindow()
    end
    frame:Show()
    frame:Raise()
end

-- Show or hide the window (/fgr, the key binding)
function ns.ToggleWindow()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        ns.ShowWindow()
    end
end

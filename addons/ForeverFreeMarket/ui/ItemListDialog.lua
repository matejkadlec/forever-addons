local _, FM = ...

-- The dialog of a list of items (trade/ItemLists.lua), one for "Vendor items to snipe" (FRV-1320, Settings > Sniper) and
-- "Removed from Selling" (FRV-1342, "Show ignored" on Selling): a search with suggestions, Add to list, the items with their
-- prices, Clear list (asks first), Export and Import in a window of their own. Opened from the settings it is lifted above them
-- (FM.LayerLift). FM.ItemListOpen(id, fromSettings) opens or closes it

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tonumber = tonumber
local type = type
local string_format = string.format
local math_max = math.max

local NAME, TEXT_NAME = "ForeverMarketItemList", "ForeverMarketItemListText"
local WIDTH, HEIGHT, PAD = 520, 440, 14
local HINTS, HINT_H, ROW_H = 10, 20, 22
local COL_VENDOR, COL_AVG = 250, 356 -- where the two prices start; the name before them, the remove icon after them
local GREY, RED, GREEN, WHITE = "|cFF9D9D9D", "|cFFFF5555", FM.COLOR.GREEN, FM.COLOR.WHITE

local dialog, window -- the list, its text window
local flash          -- the row lit up: an item that is on the list already

local function Count(n, what) return FM.FormatCount(n) .. " " .. what .. (n == 1 and "" or "s") end

local function QualityName(key, name)
    local quality = FM.ItemQuality and FM.ItemQuality(key)
    if type(quality) == "number" and C_Item and C_Item.GetItemQualityColor then
        local ok, _, _, _, hex = pcall(C_Item.GetItemQualityColor, quality)
        if ok and type(hex) == "string" then return "|c" .. hex .. name .. "|r" end
    end
    return WHITE .. name .. "|r"
end

local function Icon(key)
    return FM.TableItemIcon and FM.TableItemIcon(key) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function Say(text) dialog.note:SetText(text or "") end

local function Tip(frame, title, text)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title)
        if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

-- A movable, opaque window that Esc closes
local function Window(name, width, height, place)
    local w = CreateFrame("Frame", name, UIParent, "TooltipBackdropTemplate")
    w:Hide()
    if FM.OpaqueBack then FM.OpaqueBack(w) end
    w:SetSize(width, height)
    w:SetMovable(true)
    w:EnableMouse(true)
    w:SetClampedToScreen(true)
    w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
    w:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    local close = CreateFrame("Button", nil, w, "UIPanelCloseButtonNoScripts")
    close:SetPoint("TOPRIGHT", w, "TOPRIGHT", -3, -3)
    close:SetScript("OnClick", function() w:Hide() end)
    w.title = w:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    w.title:SetPoint("TOPLEFT", w, "TOPLEFT", PAD, -11)
    w.title:SetPoint("RIGHT", close, "LEFT", -4, 0)
    w.title:SetJustifyH("LEFT")
    w.title:SetWordWrap(false)
    FM.FitTip(w.title)
    tinsert(UISpecialFrames, name) -- guide: window.esc
    if FM.LayerRegister then FM.LayerRegister(w, "market", false, place) end
    return w
end

local function Show(w, lift)
    w:Show()
    if FM.LayerShown then FM.LayerShown(w) else w:Raise() end
    if lift and FM.LayerLift then FM.LayerLift(w) end
end

---------------------------------------------------------------- the list

local function ShowRows(keep)
    local w = dialog
    local rows = FM.ItemListSort(FM.ItemListRows(w.id), w.sortBy, w.sortDown)
    w.rows = rows
    for by, head in pairs(w.heads) do
        head.text:SetText(head.label .. (by == w.sortBy and (w.sortDown and " v" or " ^") or ""))
    end
    w.empty:SetShown(#rows == 0)
    w.clear:SetEnabled(#rows > 0)
    w.export:SetEnabled(#rows > 0)
    w.title:SetText(FM.ITEM_LISTS[w.id].title .. GREY .. "  " .. Count(#rows, "item") .. "|r")
    if CreateDataProvider and w.box.SetDataProvider then
        w.box:SetDataProvider(CreateDataProvider(rows), keep and ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition or nil)
    end
end

local function FillRow(b, row)
    if not b.name then
        b.light = b:CreateTexture(nil, "BACKGROUND")
        b.light:SetAllPoints()
        b.light:SetColorTexture(1, 0.82, 0, 0.3)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(18, 18)
        b.icon:SetPoint("LEFT", b, "LEFT", 2, 0)
        b.name = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.name:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
        b.name:SetPoint("RIGHT", b, "LEFT", COL_VENDOR - 6, 0)
        b.name:SetJustifyH("LEFT")
        b.name:SetWordWrap(false)
        b.vendor = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.vendor:SetPoint("LEFT", b, "LEFT", COL_VENDOR, 0)
        b.vendor:SetPoint("RIGHT", b, "LEFT", COL_AVG - 6, 0)
        b.avg = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.avg:SetPoint("LEFT", b, "LEFT", COL_AVG, 0)
        b.avg:SetPoint("RIGHT", b, "RIGHT", -24, 0)
        for _, text in ipairs({ b.vendor, b.avg }) do
            text:SetJustifyH("LEFT")
            text:SetWordWrap(false)
        end
        b.remove = CreateFrame("Button", nil, b)
        b.remove:SetSize(16, 16)
        b.remove:SetPoint("RIGHT", b, "RIGHT", -4, 0)
        b.remove:SetNormalTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
        b.remove:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Highlight", "ADD")
        Tip(b.remove, "Remove from the list")
        b:SetScript("OnEnter", function(self)
            local id = self.key and FM.ItemIDFromKey(self.key)
            if not id then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(id)
            FM.AddCutText(GameTooltip, self.name, self.vendor, self.avg) -- what its column cuts off, whole
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    b.key = row.key
    b.light:SetShown(flash == row.key)
    b.icon:SetTexture(Icon(row.key))
    b.name:SetText(QualityName(row.key, row.name))
    b.vendor:SetText(row.vendor and FM.FormatMoney(row.vendor) or GREY .. "not known yet|r")
    b.avg:SetText(row.avg and FM.FormatMoney(row.avg) or GREY .. "-|r")
    b.remove:SetScript("OnClick", function()
        GameTooltip:Hide()
        FM.ItemListRemove(dialog.id, row.key)
        Say(row.name .. " removed.")
    end)
end

---------------------------------------------------------------- the search

local function HideHints()
    dialog.hints:Hide()
    dialog.marked = 0
end

local function Mark(index)
    dialog.marked = index
    for i, b in ipairs(dialog.hints.rows) do
        if i == index then b:LockHighlight() else b:UnlockHighlight() end
    end
end

-- The item Add to list adds: a suggestion taken, an item dropped or linked; nil: none
local function Choose(key)
    local w = dialog
    w.chosen = key
    HideHints()
    if key then
        w.search:SetText(FM.GetName(key) or key)
        w.search:SetCursorPosition(0)
    end
    w.add:SetEnabled(key ~= nil)
end

local function ShowHints()
    local w = dialog
    w.found = FM.ItemListFind(w.id, w.search:GetText())
    for i, b in ipairs(w.hints.rows) do
        local item = w.found[i]
        b:SetShown(item ~= nil)
        if item then
            b.icon:SetTexture(Icon(item.key))
            b.text:SetText(item.name .. (FM.ItemListHas(w.id, item.key) and GREY .. "  on the list|r" or ""))
        end
    end
    Mark(0)
    w.hints:SetHeight(#w.found * HINT_H + 6)
    w.hints:SetShown(w.found[1] ~= nil)
end

-- The chosen item onto the list; one that is there lights its row up
local function Add()
    local w, key = dialog, dialog.chosen
    if not key then return end
    local name = FM.GetName(key) or key
    w.search:SetText("")
    Choose(nil)
    flash = nil
    if FM.ItemListAdd(w.id, key) then
        Say(GREEN .. name .. " added.|r")
        return
    end
    Say(name .. " is on the list already.")
    flash = key
    ShowRows(true)
    for i, row in ipairs(w.rows) do
        if row.key == key and w.box.ScrollToElementDataIndex then w.box:ScrollToElementDataIndex(i) end
    end
    C_Timer.After(2, function()
        if flash ~= key then return end
        flash = nil
        if w:IsShown() then ShowRows(true) end
    end)
end

-- An item from outside (dragged here, Shift+click): chosen, when the list can have it
local function Take(itemID)
    local key = type(itemID) == "number" and string_format("%.0f", itemID) or nil
    if not key then return end
    local why = FM.ItemListRefuses(dialog.id, key)
    Say(why and RED .. why .. "|r" or "")
    if not why then Choose(key) end
end

local function TakeCursor()
    local kind, id = GetCursorInfo()
    if kind ~= "item" then return end
    ClearCursor()
    Take(id)
end

-- Shift+click on an item while the search has the focus (a chat box can take it in the same frame, as in ui/sniper/AddRow.lua)
local function OnInsertLink(text)
    local w = dialog
    if not (w and w:IsShown() and type(text) == "string") then return end
    if not (w.search:HasFocus() or w.lostAt == GetTime()) then return end
    Take(tonumber(text:match("item:(%d+)")))
end

local function CreateSearch(w)
    local search = CreateFrame("EditBox", nil, w, "SearchBoxTemplate")
    search:SetSize(280, 22)
    search:SetPoint("TOPLEFT", w, "TOPLEFT", PAD + 6, -36)
    search:SetAutoFocus(false)
    search:SetAltArrowKeyMode(false) -- the arrow keys reach OnArrowPressed
    -- (the client tells of a text the AddOn set only in the next frame: what the player typed alone ends a choice)
    search:HookScript("OnTextChanged", function(self, userInput)
        if userInput then
            Choose(nil)
            ShowHints()
        elseif (self:GetText() or "") == "" then
            Choose(nil) -- the box's clear button
        end
    end)
    search:HookScript("OnEditFocusLost", function()
        w.lostAt = GetTime()
        C_Timer.After(0.2, function() if not search:HasFocus() then HideHints() end end) -- (a click on a suggestion lands first)
    end)
    search:SetScript("OnEscapePressed", function(self)
        if w.hints:IsShown() then return HideHints() end
        self:ClearFocus()
        w:Hide()
    end)
    search:SetScript("OnEnterPressed", function()
        local item = w.hints:IsShown() and w.found[math_max(1, w.marked)]
        if item then Choose(item.key) else Add() end
    end)
    search:SetScript("OnArrowPressed", function(_, arrow) -- guide: itemlist.keys
        local n = w.hints:IsShown() and #w.found or 0
        if n == 0 then return end
        if arrow == "DOWN" then Mark(w.marked >= n and 1 or w.marked + 1) end
        if arrow == "UP" then Mark(w.marked <= 1 and n or w.marked - 1) end
    end)
    search:SetScript("OnReceiveDrag", TakeCursor) -- guide: itemlist.drop
    search:HookScript("OnMouseUp", function() if CursorHasItem and CursorHasItem() then TakeCursor() end end)
    w.search = search
    w.add = Button(w, "Add to list", 100, Add)
    w.add:SetPoint("LEFT", search, "RIGHT", 10, 0)

    local hints = CreateFrame("Frame", nil, w, "TooltipBackdropTemplate")
    if FM.OpaqueBack then FM.OpaqueBack(hints) end
    hints:SetFrameLevel(w:GetFrameLevel() + 30)
    hints:SetWidth(300)
    hints:SetPoint("TOPLEFT", search, "BOTTOMLEFT", -6, -2)
    hints.rows = {}
    for i = 1, HINTS do
        local b = CreateFrame("Button", nil, hints)
        b:SetSize(292, HINT_H)
        b:SetPoint("TOPLEFT", hints, "TOPLEFT", 4, -3 - (i - 1) * HINT_H)
        b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(16, 16)
        b.icon:SetPoint("LEFT", b, "LEFT", 2, 0)
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
        b.text:SetPoint("RIGHT", b, "RIGHT", -4, 0)
        b.text:SetJustifyH("LEFT")
        b.text:SetWordWrap(false)
        b:SetScript("OnClick", function() if w.found[i] then Choose(w.found[i].key) end end)
        hints.rows[i] = b
    end
    hints:Hide()
    w.hints, w.found, w.marked = hints, {}, 0
end

---------------------------------------------------------------- export and import

local function TextWindow()
    if window then return window end
    local w = Window(TEXT_NAME, 440, 330, function(self) FM.WindowPlace(self, "CENTER", "CENTER", 0, 0) end)
    window = w
    local text = CreateFrame("ScrollFrame", nil, w, "InputScrollFrameTemplate")
    text:SetSize(440 - 2 * PAD - 16, 210)
    text:SetPoint("TOPLEFT", w, "TOPLEFT", PAD + 6, -40)
    if text.CharCount then text.CharCount:Hide() end
    text.EditBox:SetWidth(440 - 2 * PAD - 36)
    text.EditBox:SetMaxLetters(0)
    w.text = text
    w.note = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.note:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", PAD, 42)
    w.note:SetPoint("RIGHT", w, "RIGHT", -PAD, 0)
    w.note:SetJustifyH("LEFT")
    local function Import(replace)
        local keys = FM.ItemListRead(text.EditBox:GetText())
        if not keys[1] then return end
        local added = FM.ItemListImport(w.id, keys, replace)
        w:Hide()
        Say(GREEN .. (replace and "The list is now the imported one: " .. Count(#keys, "item") .. "."
            or Count(added, "item") .. " added" .. (added < #keys and ", " .. FM.FormatCount(#keys - added) .. " already on the list." or ".")) .. "|r")
    end
    w.replace = Button(w, "Replace the list", 130, function() Import(true) end)
    w.replace:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -PAD, 12)
    w.addAll = Button(w, "Add to the list", 130, function() Import(false) end)
    w.addAll:SetPoint("RIGHT", w.replace, "LEFT", -6, 0)
    w.done = Button(w, "Close", 94, function() w:Hide() end)
    w.done:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -PAD, 12)
    -- what the pasted text holds, as it stands
    w.Judge = function()
        if w.mode ~= "import" then return end
        local keys, skipped = FM.ItemListRead(text.EditBox:GetText())
        w.addAll:SetEnabled(keys[1] ~= nil)
        w.replace:SetEnabled(keys[1] ~= nil)
        if not keys[1] and skipped == 0 then
            w.note:SetText(GREY .. "Paste a list: one line per item, \"14341, Rune Thread\". Only the item ID is read.|r")
        else
            w.note:SetText(Count(#keys, "item") .. " found" .. (skipped > 0 and ", " .. RED .. Count(skipped, "line") .. " could not be read|r" or "") .. ".")
        end
    end
    text.EditBox:HookScript("OnTextChanged", w.Judge)
    return w
end

local function OpenText(mode)
    local w = TextWindow()
    local import = mode == "import"
    w.mode, w.id = mode, dialog.id
    w.title:SetText((import and "Import: " or "Export: ") .. FM.ITEM_LISTS[w.id].title)
    w.addAll:SetShown(import)
    w.replace:SetShown(import)
    w.done:SetShown(not import)
    w.text.EditBox:SetText(import and "" or FM.ItemListExport(w.id))
    if import then w.Judge() else w.note:SetText(GREY .. "Ctrl+C copies it. Import reads it.|r") end
    Show(w, dialog.lifted)
    C_Timer.After(0, function()
        if not w:IsShown() then return end
        w.text.EditBox:SetFocus()
        w.text.EditBox:HighlightText()
    end)
end

---------------------------------------------------------------- the dialog

local function Place(w)
    local x, y = FM.WindowBeside(w, WIDTH)
    if x then
        FM.WindowPlace(w, "TOPLEFT", "BOTTOMLEFT", x, y)
    else
        FM.WindowPlace(w, "CENTER", "CENTER", 0, 0)
    end
end

-- Clear list's question, in the place of the buttons under the list; on: it shows
local function Ask(on)
    local w = dialog
    for _, b in ipairs({ w.clear, w.export, w.import }) do b:SetShown(not on) end
    w.yes:SetShown(on)
    w.no:SetShown(on)
    Say(on and "Remove all " .. Count(FM.ItemListCount(w.id), "item") .. " from the list?" or "")
end

local function Create()
    local w = Window(NAME, WIDTH, HEIGHT, Place)
    dialog = w
    CreateSearch(w)
    w.sortBy = "name"
    w.heads = {}
    for _, h in ipairs({ { "name", "Item", 0, COL_VENDOR - 6 }, { "vendor", "Vendor price", COL_VENDOR, COL_AVG - COL_VENDOR - 6 },
        { "avg", "Avg. AH price", COL_AVG, 100 } }) do
        local by = h[1]
        local head = CreateFrame("Button", nil, w)
        head:SetSize(h[4], 18)
        head:SetPoint("TOPLEFT", w, "TOPLEFT", PAD + h[3], -66)
        head.text = head:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        head.text:SetPoint("LEFT")
        head.text:SetWidth(h[4])
        head.text:SetJustifyH("LEFT")
        head.text:SetWordWrap(false)
        head.label = h[2]
        head:SetScript("OnClick", function()
            w.sortDown = w.sortBy == by and not w.sortDown
            w.sortBy = by
            ShowRows()
        end)
        w.heads[by] = head
    end
    local box = CreateFrame("Frame", nil, w, "WowScrollBoxList")
    box:SetPoint("TOPLEFT", w, "TOPLEFT", PAD, -86)
    box:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -PAD - 14, 66)
    w.box = box
    if CreateScrollBoxListLinearView and ScrollUtil then
        local bar = CreateFrame("EventFrame", nil, w, "MinimalScrollBar")
        bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 4, 0)
        bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 4, 0)
        bar:SetHideIfUnscrollable(true)
        local view = CreateScrollBoxListLinearView()
        view:SetElementExtent(ROW_H)
        view:SetElementInitializer("Button", FillRow)
        ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    end
    w.empty = w:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    w.empty:SetPoint("TOPLEFT", w, "TOPLEFT", PAD + 4, -92)
    w.empty:SetPoint("RIGHT", w, "RIGHT", -PAD, 0)
    w.empty:SetJustifyH("LEFT")
    w.empty:SetText("The list is empty. Search an item above, or drag one into the box.")
    w.note = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    w.note:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", PAD, 44)
    w.note:SetPoint("RIGHT", w, "RIGHT", -PAD, 0)
    w.note:SetJustifyH("LEFT")
    w.clear = Button(w, "Clear list", 100, function() Ask(true) end)
    w.clear:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", PAD, 12)
    w.import = Button(w, "Import", 90, function() OpenText("import") end)
    w.import:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -PAD, 12)
    w.export = Button(w, "Export", 90, function() OpenText("export") end)
    w.export:SetPoint("RIGHT", w.import, "LEFT", -6, 0)
    w.yes = Button(w, "Remove all", 100, function()
        FM.ItemListClear(w.id)
        Ask(false)
    end)
    w.yes:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", PAD, 12)
    w.no = Button(w, "Cancel", 90, function() Ask(false) end)
    w.no:SetPoint("LEFT", w.yes, "RIGHT", 6, 0)
    w:SetScript("OnReceiveDrag", TakeCursor) -- guide: itemlist.drop
    w:HookScript("OnMouseUp", function() if CursorHasItem and CursorHasItem() then TakeCursor() end end)
    w:HookScript("OnHide", function() if window then window:Hide() end end)
    if type(ChatFrameUtil) == "table" and type(ChatFrameUtil.InsertLink) == "function" then
        hooksecurefunc(ChatFrameUtil, "InsertLink", OnInsertLink) -- guide: itemlist.shiftClick
    end
    return w
end

-- A list changed, or the scope its list follows: the dialog open on it shows it (id nil: whichever it shows)
function FM.ItemListShown(id)
    if dialog and dialog:IsShown() and (id == nil or dialog.id == id) then ShowRows(true) end
    if FM.VendorListText then FM.VendorListText() end -- (the settings page's button)
end

-- Opens the dialog on a list, or closes it when it shows that one; fromSettings: above the settings panel
function FM.ItemListOpen(id, fromSettings)
    local w = dialog or Create()
    if w:IsShown() and w.id == id then return w:Hide() end
    if window then window:Hide() end
    w.id, w.lifted, flash = id, fromSettings or nil, nil
    w.search:SetText("")
    Choose(nil)
    Ask(false)
    ShowRows()
    if not w:IsShown() then Place(w) end
    Show(w, fromSettings)
    return w
end

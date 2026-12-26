local _, FM = ...

-- The named lists of the Buy tab on the screen (FRV-500; trade/BuyLists.lua holds them):
--   * "Add to list" of every item row's menu (FM.BuyListAddMenu, ui/table/Actions.lua): your lists, then "New list..."; and
--     "Remove from list" on a row of the list shown
--   * the List dropdown's entries under the tab's own lists (FM.BuyListMenu, ui/buy/Frames.lua): your lists by name, "New
--     list...", "Import list...", with Auctionator loaded "Import from Auctionator..." (FRV-811) and, for the one shown,
--     "Rename list...", "Export list..." and "Delete list", which asks once
--   * one dialog for a name, an export and the two imports (FM.BuyListDialog), Esc closes it

local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local string_format = string.format

local NAME = "ForeverMarketBuyList"
local PAD, WIDTH = 14, 440
local RED, HINT, WHITE = "|cFFFF5555", FM.COLOR.HINT, FM.COLOR.WHITE
local SCROLL_FROM = 12 -- lists: the menu scrolls from here on

local dialog

local function Count(n, what)
    return FM.FormatCount(n) .. " " .. what .. (n == 1 and "" or "s")
end

local function Changed()
    if FM.RefreshTable then FM.RefreshTable() end -- (the List dropdown's text with it)
end

---------------------------------------------------------------- the dialog

-- What the dialog does in each mode: its title, button, the note under its inputs, whether it has a name (anyName: one of
-- any length) and a text box, its height, and the click: nil when it is done, else why not
local MODES = {
    new = { title = "New list", button = "Create", name = true, height = 112, note = "A list of your own on the Buying tab, for every character.",
        Run = function(w)
            local id, why = FM.BuyListCreate(w.nameBox:GetText())
            if not id then return why end
            local add = w.add
            if add then
                FM.BuyListAdd(id, add.key, add.bonus, add.name)
                FM.Print(add.name .. " added to the new list " .. FM.BuyListName(id) .. ".")
            else
                FM.BuySetList(id)
            end
        end },
    rename = { title = "Rename list", button = "Rename", name = true, height = 112, note = "The items stay.",
        Run = function(w)
            local ok, why = FM.BuyListRename(w.id, w.nameBox:GetText())
            return not ok and why or nil
        end },
    import = { title = "Import list", button = "Import", name = true, text = true, height = 350,
        note = "One line per item: item ID, number, price. \"2318, 20, 1g 50s\"; number and price may be empty.",
        Run = function(w)
            local items, skipped = FM.BuyListRead(w.text.EditBox:GetText())
            local bad = skipped > 0 and (Count(skipped, "line") .. " could not be read") or nil
            if not items[1] then return bad and ("Nothing imported: " .. bad .. ".") or "Paste a list first." end
            local id, why = FM.BuyListCreate(w.nameBox:GetText(), items)
            if not id then return why end
            FM.BuySetList(id)
            FM.Print("List " .. FM.BuyListName(id) .. ": " .. Count(#items, "item") .. " imported"
                .. (bad and (", " .. bad .. " and " .. (skipped == 1 and "was" or "were") .. " skipped.") or "."))
        end },
    auctionator = { title = "Import from Auctionator", button = "Import", name = true, anyName = true, height = 126,
        note = "The name of a shopping list in Auctionator. Its exact item names and quantities become a list of your own.",
        Run = function(w)
            local name = w.nameBox:GetText():match("^%s*(.-)%s*$")
            if name == "" then return "Enter the name of a list in Auctionator." end
            local items, skipped = FM.BuyListReadAuctionator(name)
            if not items then return skipped end
            local bad = skipped > 0 and (Count(skipped, "line") .. " skipped") or nil
            if not items[1] then return "Nothing imported: " .. bad .. ", none is the exact name of an item Forever Free Market knows." end
            local mine = FM.BuyListShortName(name)
            local id = FM.BuyListOfName(mine)
            if id and w.asked ~= id then
                w.asked = id
                return "You have a list " .. FM.BuyListName(id) .. " already. Click Import again to add " .. Count(#items, "item") .. " to it."
            end
            local said
            if id then
                local added = FM.BuyListMerge(id, items)
                said = Count(added, "item") .. " added" .. (added < #items and (", " .. FM.FormatCount(#items - added) .. " already on it") or "")
            else
                local why
                id, why = FM.BuyListCreate(mine, items)
                if not id then return why .. " Rename it in Auctionator first." end
                said = Count(#items, "item") .. " imported"
            end
            FM.BuySetList(id)
            FM.Print("List " .. FM.BuyListName(id) .. ": " .. said .. (bad and (", " .. bad .. " (no exact item name).") or "."))
        end },
    export = { title = "Export list", button = "Close", text = true, height = 322,
        note = "Ctrl+C copies it. Import list... of the Buying tab's List reads it.", Run = function() end },
}

-- Right of the marketplace, else the screen's center
local function Place(w)
    local x, y = FM.WindowBeside(w, WIDTH)
    if x then
        FM.WindowPlace(w, "TOPLEFT", "BOTTOMLEFT", x, y)
    else
        FM.WindowPlace(w, "CENTER", "CENTER", 0, 0)
    end
end

local function Confirm(w)
    local why = MODES[w.mode].Run(w)
    if why then
        w.note:SetText(RED .. why .. "|r")
        return
    end
    w:Hide()
    Changed()
end

local function Create()
    local w = CreateFrame("Frame", NAME, UIParent, "TooltipBackdropTemplate")
    w:Hide()
    dialog = w
    if FM.OpaqueBack then FM.OpaqueBack(w) end
    w:SetSize(WIDTH, MODES.new.height)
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
    w.title:SetWordWrap(false) -- (cut at the X, whole in its tooltip: FRV-793)
    FM.FitTip(w.title)

    w.nameLabel = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.nameLabel:SetPoint("LEFT", w, "TOPLEFT", PAD, -42)
    w.nameLabel:SetText("Name")
    local name = CreateFrame("EditBox", nil, w, "InputBoxTemplate")
    name:SetSize(250, 20)
    name:SetPoint("LEFT", w, "TOPLEFT", PAD + 56, -42)
    name:SetAutoFocus(false)
    name:SetMaxLetters(FM.BUY_LIST_NAME_MAX)
    name:SetScript("OnEscapePressed", function() w:Hide() end)
    name:SetScript("OnEnterPressed", function() Confirm(w) end)
    w.nameBox = name

    -- the text of an export or import: Blizzard's scrolling input box, as wide as it is once it has its size
    local text = CreateFrame("ScrollFrame", nil, w, "InputScrollFrameTemplate")
    text:SetSize(WIDTH - 2 * PAD - 16, 210)
    if text.CharCount then text.CharCount:Hide() end
    text.EditBox:SetWidth(WIDTH - 2 * PAD - 36)
    text.EditBox:SetMaxLetters(0)
    w.text = text

    w.note = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.note:SetPoint("BOTTOMLEFT", w, "BOTTOMLEFT", PAD, 14)
    w.note:SetPoint("RIGHT", w, "RIGHT", -PAD - 104, 0)
    w.note:SetJustifyH("LEFT")
    local ok = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    ok:SetSize(94, 22)
    ok:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", -PAD, 12)
    ok:SetScript("OnClick", function() Confirm(w) end)
    w.ok = ok

    tinsert(UISpecialFrames, NAME) -- guide: window.esc
    if FM.LayerRegister then FM.LayerRegister(w, "market", false, Place) end
    return w
end

-- The dialog in a mode of MODES; id: the list it is about; add = { key, bonus, name }: an item for the new list
function FM.BuyListDialog(mode, id, add)
    local w, of = dialog or Create(), MODES[mode]
    w.mode, w.id, w.add, w.asked = mode, id, add, nil
    local list = id and FM.BuyListName(id)
    w.title:SetText(of.title .. (list and (": " .. WHITE .. list .. "|r") or ""))
    w:SetHeight(of.height)
    w.nameLabel:SetShown(of.name == true)
    w.nameBox:SetShown(of.name == true)
    w.nameBox:SetMaxLetters(of.anyName and 0 or FM.BUY_LIST_NAME_MAX)
    w.nameBox:SetText(mode == "rename" and list or "")
    w.text:SetShown(of.text == true)
    w.text:ClearAllPoints()
    w.text:SetPoint("TOPLEFT", w, "TOPLEFT", PAD + 6, of.name and -68 or -40)
    w.text.EditBox:SetText(mode == "export" and FM.BuyListExport(id) or "")
    w.note:SetText(HINT .. of.note .. "|r")
    w.ok:SetText(of.button)
    if not w:IsShown() then
        Place(w)
        w:Show()
    end
    if FM.LayerShown then FM.LayerShown(w) else w:Raise() end
    -- (the menu closes first: the box would lose its focus with it)
    C_Timer.After(0, function()
        if not w:IsShown() then return end
        local box = of.name and w.nameBox or w.text.EditBox
        box:SetFocus()
        box:HighlightText()
    end)
    return w
end

---------------------------------------------------------------- the menus

-- "Add to list" of a row's menu: your lists (one that has the item greyed), then "New list..."; saved: the list's item of a
-- row of a named list on the Buy tab, which also gets "Remove from list". add: the menu's (text, onClick), returns the entry
function FM.BuyListAddMenu(add, key, bonus, name, saved)
    if type(key) ~= "string" then return end
    name = name or FM.GetName(key)
    local item = { key = key, bonus = bonus, name = name }
    local entry = add("Add to list")
    if entry and entry.CreateButton then
        local lists = FM.BuyLists()
        for _, list in ipairs(lists) do
            local one = entry:CreateButton(list.name, function()
                if not FM.BuyListAdd(list.id, key, bonus, name) then return end
                FM.Print(name .. " added to the list " .. list.name .. ".")
                Changed()
            end)
            if FM.BuyListHas(list.id, key, bonus) and one and one.SetEnabled then one:SetEnabled(false) end
        end
        if lists[1] and entry.CreateDivider then entry:CreateDivider() end
        entry:CreateButton("New list...", function() FM.BuyListDialog("new", nil, item) end)
        if #lists > SCROLL_FROM and entry.SetScrollMode then entry:SetScrollMode(400) end
    end
    if saved then
        local shown = FM.GetSettings().buyList
        add("Remove from list", function()
            if not FM.BuyListRemove(shown, saved.key, saved.bonus) then return end
            FM.Print(name .. " removed from the list " .. tostring(FM.BuyListName(shown)) .. ".")
            Changed()
        end)
    end
end

-- The List dropdown's part under the tab's own lists; shown: the ID of the list shown
function FM.BuyListMenu(root, IsSelected, SetSelected, shown)
    local lists = FM.BuyLists()
    if lists[1] and root.CreateDivider then root:CreateDivider() end
    for _, list in ipairs(lists) do
        root:CreateRadio(string_format("%s |cFF9D9D9D(%s)|r", list.name, FM.FormatCount(list.count)), IsSelected, SetSelected, list.id)
    end
    if root.CreateDivider then root:CreateDivider() end
    root:CreateButton("New list...", function() FM.BuyListDialog("new") end)
    root:CreateButton("Import list...", function() FM.BuyListDialog("import") end)
    if FM.BuyListAuctionator() then root:CreateButton("Import from Auctionator...", function() FM.BuyListDialog("auctionator") end) end
    if not FM.BUY_LIST_NAMES[shown] then
        local name = FM.BuyListName(shown)
        root:CreateButton("Rename list...", function() FM.BuyListDialog("rename", shown) end)
        root:CreateButton("Export list...", function() FM.BuyListDialog("export", shown) end)
        local ask = root:CreateButton("Delete list")
        if ask and ask.CreateTitle then
            ask:CreateTitle("Delete " .. name .. "?")
            ask:CreateTitle(WHITE .. "Its items and their numbers go with it.|r")
            ask:CreateButton("Yes, delete it", function()
                if not FM.BuyListDelete(shown) then return end
                FM.Print("List " .. name .. " deleted.")
                FM.BuySetList("plan")
                Changed()
            end)
        end
    end
    if #lists > SCROLL_FROM and root.SetScrollMode then root:SetScrollMode(400) end
end

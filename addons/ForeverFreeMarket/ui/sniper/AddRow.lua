local _, FM = ...

-- The sniper window's add row: the item box with its suggestions, an item picked, dropped or linked into it, Add and Update, and
-- the ? (the help source's lines)
local SW = FM.SniperWindow

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local string_lower = string.lower
local string_find = string.find
local string_sub = string.sub
local table_sort = table.sort

local HINT_ROWS, HINT_H, GREY, GREEN, RED, hintKeys = SW.HINT_ROWS, SW.HINT_H, SW.GREY, SW.GREEN, SW.RED, SW.hintKeys
local Name, IsNumber, Try, ItemIcon, RequestItem = SW.Name, SW.IsNumber, SW.Try, SW.ItemIcon, SW.RequestItem
local ReadMoney, WriteMoney, UpdateNote, Message = SW.ReadMoney, SW.WriteMoney, SW.UpdateNote, SW.Message

---------------------------------------------------------------- item box and suggestions

-- The suggestions for the text in the item box (FRV-41): empty = the earlier snipes (saved, not in the list now) with
-- their saved price, by name; 2+ letters = known names containing it (those starting with it first), without items
-- known to be sold per auction, with the cheapest price now. At most HINT_ROWS
local function FindItems(text)
    local found = {}
    text = string_lower(text or "")
    if text == "" then
        local s = FM.SnipeData and FM.SnipeData()
        for key, saved in pairs(s and s.saved or {}) do
            local p = type(saved) == "table" and tonumber(saved.p)
            if p and p >= 1 and FM.ItemIDFromKey(key) and not FM.IsSniped(key) then
                found[#found + 1] = { key = key, name = Name(key), price = p, earlier = true }
            end
        end
        table_sort(found, function(a, b) return a.name < b.name end)
        for i = #found, HINT_ROWS + 1, -1 do found[i] = nil end
        return found
    end
    if #text < 2 then return found end
    local candidates = {}
    for key, name in pairs(FM.R().names) do candidates[key] = name end
    for _, key in ipairs(FM.SnipeList()) do candidates[key] = candidates[key] or Name(key) end
    local matches = {}
    for key, name in pairs(candidates) do
        if type(name) == "string" and string_sub(name, 1, 5) ~= "item:" then
            local at = string_find(string_lower(name), text, 1, true)
            if at then matches[#matches + 1] = { key = key, name = name, starts = at == 1 } end
        end
    end
    table_sort(matches, function(a, b)
        if a.starts ~= b.starts then return a.starts end
        if #a.name ~= #b.name then return #a.name < #b.name end
        return a.name < b.name
    end)
    for _, m in ipairs(matches) do
        if FM.SnipeKind(m.key) ~= "item" then
            m.price = Try(FM.FreshUnitPrice, m.key)
            found[#found + 1] = m
            if #found >= HINT_ROWS then break end
        end
    end
    return found
end

-- Exact (case-insensitive) name match, for a typed name without picking a suggestion
local function ExactKey(text)
    text = string_lower(text or "")
    if text == "" then return nil end
    for key, name in pairs(FM.R().names) do
        if type(name) == "string" and string_lower(name) == text then return key end
    end
    for _, key in ipairs(FM.SnipeList()) do
        if string_lower(Name(key)) == text then return key end
    end
    return nil
end

local function HideHints()
    if SW.frame then SW.frame.hints:Hide() end
    SW.marked = 0
end

local function MarkHint(index)
    SW.marked = index
    for i, b in ipairs(SW.frame.hints.rows) do
        if i == index then b:LockHighlight() else b:UnlockHighlight() end
    end
end

local Select -- defined below

local function ShowHints(text)
    local found = FindItems(text)
    local hints = SW.frame.hints
    wipe(hintKeys)
    if #found == 0 then
        HideHints()
        return
    end
    for i, b in ipairs(hints.rows) do
        local f = found[i]
        if f then
            hintKeys[i] = f.key
            b.icon:SetTexture(ItemIcon(f.key))
            b.text:SetText(f.name .. ((FM.IsSniped(f.key) and (GREY .. "  sniped|r")) or (f.earlier and (GREY .. "  earlier|r")) or ""))
            FM.FitText(b.price, IsNumber(f.price) and FM.FormatMoney(f.price) or "", 120)
            b:Show()
        else
            b:Hide()
        end
    end
    MarkHint(0)
    hints:SetHeight(#found * HINT_H + 6)
    hints:Show()
end

-- "Update" for an item in the list (it keeps what was bought, FRV-128) with "Refresh" left of it (FRV-153: the count
-- starts again), "Add" alone for a new one (its count starts at 0 anyway)
local function UpdateAddButton()
    local editing = SW.selected ~= nil and FM.IsSniped(SW.selected)
    FM.PutText(SW.frame.add, editing and "Update" or "Add")
    FM.PutShown(SW.frame.refresh, editing)
end

-- Load an item into the add row (its price, the highest one with picks of several (FRV-927), and number, if it was sniped
-- before); focusPrice: the focus moves to
-- the price (a picked suggestion, Shift+click, drag), else it leaves the item box. nil empties the row
Select = function(key, focusPrice)
    if not SW.frame then return end
    SW.selected = key
    HideHints()
    SW.selectedText = key and Name(key) or ""
    SW.settingText = true
    SW.frame.search:SetText(SW.selectedText)
    SW.settingText = false
    SW.frame.search:SetCursorPosition(0)
    local saved = key and FM.SnipeSaved(key)
    WriteMoney(SW.frame.price, key and FM.SnipePrice(key))
    local n = saved and tonumber(saved.n)
    SW.frame.units:SetText(n and n >= 1 and tostring(math_floor(n)) or "")
    SW.frame.units:SetCursorPosition(0)
    SW.messageText = nil
    if key then RequestItem(key) end
    if focusPrice then
        SW.frame.price.gold:SetFocus()
    elseif SW.frame.search:HasFocus() then
        SW.frame.search:ClearFocus()
    end
    UpdateAddButton()
    UpdateNote()
end

-- An item from outside (Shift+click, drag): the item ID is its key, also for an item never scanned
local function PickItem(key)
    if not (SW.frame and SW.frame:IsShown()) then return end
    Select(key, true)
end

-- The item on the cursor (dragged from the bags) goes into the add row; it stays in the bag
local function TakeCursorItem()
    local kind, id = GetCursorInfo()
    if kind ~= "item" or not IsNumber(id) then return false end
    ClearCursor()
    PickItem(tostring(id))
    return true
end

-- Shift+click an item (bags, a chat link, a row of the AH) while the item box has the focus. With the classic chat
-- style Blizzard's function hands the focus to the chat box first, in the same frame (SW.searchLostAt)
local function OnInsertLink(text)
    if not (SW.frame and SW.frame:IsShown() and type(text) == "string") then return end
    if not (SW.frame.search:HasFocus() or SW.searchLostAt == GetTime()) then return end
    local id = tonumber(text:match("item:(%d+)"))
    if id then PickItem(tostring(id)) end
end

-- Add or Update (the price boxes' and the units box's Enter too), or Refresh (restart = true, FRV-153): the same save,
-- and the item's Bought now starts again at 0 with the limit the box shows
local function SubmitSnipe(restart)
    local text = SW.frame.search:GetText() or ""
    local key = SW.selected
    if key and text ~= SW.selectedText and string_lower(Name(key)) ~= string_lower(text) then key = nil end
    if not key then key = ExactKey(text) end
    if not key then
        Message("Pick an item from the suggestions, Shift+LMB on one or drag it here.", RED)
        return
    end
    if FM.SnipeKind(key) == "item" then
        Message("Only stackable items (commodities) can be sniped.", RED)
        return
    end
    local price = ReadMoney(SW.frame.price)
    if price < 1 then
        Message("Enter a price per unit.", RED)
        return
    end
    -- what the box shows is the limit (empty = none, only while max units are not required: FRV-506); Update keeps what
    -- was bought (FRV-128: 190 of 200, 300 typed = 190 of 300), only Refresh starts the count again (FRV-153). A new
    -- item's count starts at 0 anyway
    local required = FM.SnipeUnitsRequired and FM.SnipeUnitsRequired()
    local typed = SW.frame.units:GetText() or ""
    local units = false
    if typed ~= "" then
        local shown = tonumber(typed)
        if not shown or shown < 1 then
            Message("Max units: a number of units, 1 or more" .. (required and "." or " (empty = no limit)."), RED)
            return
        end
        units = math_floor(shown)
    elseif required then
        Message("Max units: a number of units, 1 or more (Settings > Sniper: Every sniped item needs max units).", RED)
        SW.frame.units:SetFocus()
        return
    end
    local wasSniped = FM.IsSniped(key)
    local reset = restart == true and wasSniped -- Refresh shows only for an item of the list
    if FM.SnipeSet(key, price, units, reset) then
        local saved = FM.SnipeSaved(key)
        local n = saved and tonumber(saved.n)
        local got = FM.SnipeItemState(key).got
        -- the row empties; after a new item the focus goes back to the item box for the next one, after an edit
        -- it leaves the row (Blizzard's own Enter in a price box has moved it on already)
        Select(nil)
        if wasSniped then
            MoneyInputFrame_ClearFocus(SW.frame.price)
            SW.frame.units:ClearFocus()
        else
            SW.frame.search:SetFocus()
        end
        local count = ""
        if reset then
            count = ", count started again"
        elseif wasSniped then
            count = ", " .. FM.FormatCount(got) .. " bought now"
        end
        Message((wasSniped and "Updated: " or "Sniping: ") .. Name(key) .. " at up to " .. FM.SnipePriceText(key)
            .. (n and (", at most " .. FM.FormatCount(n) .. " units") or "") .. count, GREEN)
    end
end

---------------------------------------------------------------- help

local function ShowHelp(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("|cFFFF8000Forever|r Free Market Sniper")
    for i, line in ipairs(FM.GUIDE.sniper) do -- the help source's lines (core/Guide.lua, FRV-448)
        GameTooltip:AddLine(i .. ". " .. line, 1, 1, 1, true)
    end
    -- a click opens the help page (FRV-449, ui/Help.lua): the light blue of the marketplace's click hints
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(FM.GuideHint("snipe.help"), 0.4, 0.75, 1, true)
    GameTooltip:Show()
end

-- Handed on to the files after this one
SW.ExactKey, SW.HideHints, SW.MarkHint, SW.Select = ExactKey, HideHints, MarkHint, Select
SW.ShowHints, SW.UpdateAddButton, SW.TakeCursorItem = ShowHints, UpdateAddButton, TakeCursorItem
SW.OnInsertLink, SW.SubmitSnipe, SW.ShowHelp = OnInsertLink, SubmitSnipe, ShowHelp

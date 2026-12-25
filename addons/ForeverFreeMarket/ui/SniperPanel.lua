local _, FM = ...

-- The snipe window (/ffm snipe, the key Y, "FFM: snipe" at the AH). Sniping itself lives in scan/Sniper.lua and runs
-- while this window is open at the Auction House. One frame (FRV-39), top to bottom:
--   banner    what sniping does now, colored by its state (FRV-40): an offer to buy large and green with a pulse,
--             buying blue, paused orange, stopped red (with "Try again" when sniping stopped itself), a purchase
--             named for 3 seconds, else how many items it snipes and how long a round over them takes; at its
--             right end the wheel light (FRV-128): a green "ON" for half a second after each wheel step that reached
--             the sniper, else a red "OFF" (so it stays red while another frame takes the wheel, and away from the AH;
--             Shift + wheel never reaches it, FRV-374)
--   add row   the item box (Blizzard's SearchBoxTemplate: type a name, Shift+click or drag an item onto the window;
--             8 suggestions with Up / Down and Enter, the earlier snipes while it is empty), the buyout per unit
--             (Blizzard's MoneyInputFrameTemplate), "max units" (buy at most, right-aligned), Add for a new item;
--             for an item of the list Refresh and Update side by side (FRV-153): Update keeps what was bought (FRV-128),
--             Refresh saves the same and starts Bought now again at 0 with the limit kept (180/12 -> 0/12; until 1.45
--             an x by "max units" cleared the limit for the next Update). Under it the picked item's cheapest and usual
--             price (and a vendor's price when yours is not under it), or the form's message for 5 seconds (FRV-41)
--   list      the sniped items in Blizzard's ScrollBox (8 rows, a scroll bar with more): item, buyout, cheapest now
--             (with the units at or under your buyout), bought now (against the limit, "490/600", or since the count
--             was last reset), bought today, the state in words, a Buy button on a row with an offer (FRV-40), pause /
--             resume (FRV-101: a paused row is greyed with "paused"; only you pause an item, FRV-482), x = stop
--             sniping it, the two at the row's right end; a click loads the item into the add row, a right-click opens
--             its menu: "Watch price instead" pauses the snipe and watches the item's price at its buyout (FRV-149).
--             Without the scroll bar the rows reach the end of the header line (FRV-101). Each column is as wide as its widest value (FRV-128, Layout:
--             measured in the row's font when the window is made, the window widened for them), a long name takes a
--             second line. While sniping the list takes the wheel only with Shift held (FRV-374)
--   budget    "Automatically refresh budget" with "Clear done", "Clear paused" and "Clear all" at the row's right end
--             (FRV-223: the done items, the paused ones, all of them; a button with nothing to remove is disabled; Clear
--             all, FRV-171's "Clear", after a second click on "Confirm" within 3 seconds), "Budget [%] [bar] [refresh]",
--             "Set budget manually [] [g s c]" (FRV-94); hovering the budget row says what it is, what the sniper spent
--             today and what is left
-- It opens next to the AH (until it is dragged), hides when the AH closes and comes back with it unless it was closed
-- by hand; away from the AH it is a window for editing the list. The ? shows the help source's sniper lines.

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local math_floor = math.floor
local math_min = math.min
local math_max = math.max
local math_ceil = math.ceil
local string_format = string.format
local string_lower = string.lower
local string_find = string.find
local string_sub = string.sub
local table_sort = table.sort
local table_concat = table.concat

local FRAME_NAME = "ForeverMarketSnipe"
local PRICE_NAME = "ForeverMarketSnipePrice"   -- MoneyInputFrameTemplate names its boxes after its frame
local MANUAL_NAME = "ForeverMarketSnipeManual"
local MIN_W, H = 620, 428
local W = MIN_W           -- the window's width: at least MIN_W, wider when the columns need it (Layout, FRV-128)
local ROW_H, ROWS = 22, 8
local LIST_LEFT, LIST_TOP = 14, -142
local LIST_RIGHT = 16     -- the list's right end without its scroll bar: the end of the header line
local LIST_RIGHT_BAR = 34 -- with the scroll bar (more than 8 items), which sits in the room between
local SCROLL_BAR_X = 26   -- the scroll bar's left edge, from the frame's right
local LIST_W = W - LIST_LEFT - LIST_RIGHT_BAR -- the narrower list, with its scroll bar (Layout sets it again)
local HINT_ROWS, HINT_H, HINT_W = 8, 20, 340
local MESSAGE_SECONDS = 5
local CLEAR_CONFIRM = 3 -- seconds Clear all waits as "Confirm" for its second click (FRV-171)
-- Clear done, Clear paused, Clear all (FRV-223): one group at the right end of the "Automatically refresh budget" row
local CLEAR_W, CLEAR_GAP = 90, 4
local CLEAR_WHAT = {
    done = { label = "Clear done", one = "done item", tip = "whose Bought now reached its limit" },
    paused = { label = "Clear paused", one = "paused item", tip = "you paused" }
}
-- The add row (FRV-153): the item box, the buyout (MoneyInputFrameTemplate is 176 px wide,
-- Blizzard_MoneyFrame/Mainline/MoneyInputFrame.xml), "max units", then Refresh and Update at the right end. The window
-- is at least ADD_ROW_W wide (Layout), so the two buttons never reach the "max units" box
local SEARCH_X, SEARCH_W, MONEY_W, UNITS_W = 22, 190, 176, 60
local ADD_W, ADD_GAP, ADD_RIGHT = 70, 4, 16
local ADD_ROW_W = SEARCH_X + SEARCH_W + 18 + MONEY_W + 14 + UNITS_W + 12 + ADD_W + ADD_GAP + ADD_W + ADD_RIGHT
local BAR_WARN = 0.75 -- the budget bar turns yellow from this share spent
local WHEEL_LIGHT = 0.5 -- seconds the wheel light stays on after a wheel step reached the sniper (FRV-128)

-- Columns of a list row (x and width inside the row) and of the header above it, set by Layout; at the right of the
-- row the Buy button, pause / resume and remove take the last ROW_TAIL px (FRV-101), so the state ends left of Buy
-- also with the bar
local COL = {}
local NAME_X, NAME_W = 24, 150 -- the item's name wraps onto a second line rather than being cut
local COL_GAP = 8
local ROW_TAIL = 92

-- The columns after the name, each as wide as the widest of its header and values (FRV-128: nothing is cut with
-- "..."); fallback = the width where the client cannot measure. A buyout up to 999g 99s 99c, units up to the box's
-- 99,999 and thousands separators as everywhere in the AddOn
local function MoneySample()
    return FM.FormatMoney(999 * 10000 + 99 * 100 + 99)
end
local COLUMNS = {
    { id = "price", header = "Buyout", fallback = 92, samples = function() return { MoneySample() .. " +" } end },
    { id = "cheap", header = "Cheapest now", fallback = 140,
        samples = function() return { MoneySample() .. "  (99,999)", "none listed" } end },
    { id = "now", header = "Bought now", fallback = 84, samples = function() return { "99,999/99,999" } end },
    { id = "today", header = "Bought today", fallback = 72, samples = function() return { "999,999" } end },
    { id = "state", fallback = 82, samples = function()
        return { "not stackable", "done", "paused", "set max units", "confirm", "buying", "at your price", "budget spent",
            "over budget" }
    end },
}

-- Blizzard's own play / pause pair (the stopwatch's, Blizzard_TimeManager)
local PAUSE_TEXTURE = "Interface\\TimeManager\\PauseButton"
local RESUME_TEXTURE = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"

local GREY = "|cFF9D9D9D"
local WHITE = "|cFFFFFFFF"
local GREEN = "|cFF33FF66"
local RED = "|cFFFF5555"
local ORANGE = "|cFFFF9933"

-- The banner's colors per state (FM.SnipeStatus)
local BANNER = {
    hit = { bg = { 0.05, 0.3, 0.1 }, text = { 0.45, 1, 0.55 }, large = true },
    bought = { bg = { 0.05, 0.3, 0.1 }, text = { 0.45, 1, 0.55 } },
    buying = { bg = { 0.05, 0.18, 0.4 }, text = { 0.55, 0.82, 1 } },
    paused = { bg = { 0.4, 0.2, 0.02 }, text = { 1, 0.7, 0.3 } },
    stopped = { bg = { 0.4, 0.05, 0.05 }, text = { 1, 0.45, 0.45 } },
    sniping = { bg = { 0.12, 0.12, 0.12 }, text = { 0.85, 0.85, 0.85 } },
    idle = { bg = { 0.12, 0.12, 0.12 }, text = { 1, 0.82, 0 } },
}

local frame
local selected        -- key loaded into the add row
local selectedText = "" -- what Select wrote into the item box (a never seen item shows "item:<id>" until its name loads)
local settingText = false -- the item box is being written by this file, not typed in
local clearUntil      -- GetTime() until which a second click on Clear stops sniping every item (FRV-171)
local hintKeys = {}
local marked = 0      -- the suggestion Up / Down marked (0: none, Enter takes the first)
local messageText, messageUntil = nil, 0
local searchLostAt    -- GetTime() when the item box lost the focus (a chat box can take it during a Shift+click)
local listSig         -- the sniped keys the list shows, to rebuild its data only when they change
local lastHitText     -- the banner's hit, to pulse once per new offer
local manualRestore = false -- Esc in the manual budget: show the saved amount again
local reopenWithAH = false  -- the window hid because the AH closed: it comes back when the AH opens again
local hidingForAH = false

local function Settings()
    return FM.GetSettings()
end

local function Name(key)
    return FM.GetName(key)
end

local function IsNumber(value)
    return type(value) == "number" and not FM.IsSecret(value) and value == value
end

-- A price helper of another module, nil when it fails (the window must keep working while it is typed in)
local function Try(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if ok then return value end
    return nil
end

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

-- Dark panel with a thin border (the suggestions)
local function Panel(parent)
    local p = CreateFrame("Frame", nil, parent)
    local bg = p:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.04, 0.04, 0.04, 1)
    local function edge(a1, a2, w, h)
        local t = p:CreateTexture(nil, "BORDER")
        t:SetColorTexture(0.45, 0.45, 0.45, 1)
        t:SetPoint(a1)
        t:SetPoint(a2)
        if w then t:SetWidth(w) else t:SetHeight(h) end
    end
    edge("TOPLEFT", "TOPRIGHT", nil, 1)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
    edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
    return p
end

local function Tooltip(owner, anchor, title, text)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    GameTooltip:AddLine(title)
    if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
    GameTooltip:Show()
end

local function HideTooltip()
    GameTooltip:Hide()
end

local function ItemIcon(key)
    local id = FM.ItemIDFromKey(key)
    local icon = id and C_Item and C_Item.GetItemIconByID and Try(C_Item.GetItemIconByID, id)
    if type(icon) ~= "number" and type(icon) ~= "string" then icon = 134400 end -- question mark
    return icon
end

-- The item's name in its quality color: the client's quality, else the saved one (FRV-275, core/Store.lua)
local function QualityName(key)
    local name = Name(key)
    local quality = FM.ItemQuality and FM.ItemQuality(key)
    if IsNumber(quality) and C_Item and C_Item.GetItemQualityColor then
        local ok, _, _, _, hex = pcall(C_Item.GetItemQualityColor, quality)
        if ok and type(hex) == "string" then return "|c" .. hex .. name .. "|r" end
    end
    return WHITE .. name .. "|r"
end

-- A never seen item (Shift+click, drag): ask the client for its name
local function RequestItem(key)
    local id = FM.ItemIDFromKey(key)
    if id and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
end

---------------------------------------------------------------- price boxes (MoneyInputFrameTemplate)

local function MoneyBoxes(money)
    return { money.gold, money.silver, money.copper }
end

local function ReadMoney(money)
    local copper = MoneyInputFrame_GetCopper(money)
    return IsNumber(copper) and math_floor(copper) or 0
end

-- Nothing typed in any of the three boxes
local function MoneyEmpty(money)
    for _, box in ipairs(MoneyBoxes(money)) do
        if (box:GetText() or "") ~= "" then return false end
    end
    return true
end

local function WriteMoney(money, copper)
    MoneyInputFrame_ResetMoney(money)
    if IsNumber(copper) and copper >= 1 then MoneyInputFrame_SetCopper(money, math_floor(copper)) end
end

local function MoneyFocused(money)
    for _, box in ipairs(MoneyBoxes(money)) do
        if box:HasFocus() then return true end
    end
    return false
end

-- Enabled or disabled and greyed out
local function MoneyEnabled(money, on)
    for _, box in ipairs(MoneyBoxes(money)) do box:SetEnabled(on) end
    money:SetAlpha(on and 1 or 0.45)
end

-- The same money boxes elsewhere (the market table's Picks budget, FRV-95: the same inputs as the manual budget here)
FM.MoneyInput = { Boxes = MoneyBoxes, Read = ReadMoney, Write = WriteMoney, Empty = MoneyEmpty, Focused = MoneyFocused,
    Enabled = MoneyEnabled }

---------------------------------------------------------------- the line under the add row

-- The form's message for 5 seconds, else the picked item's prices: "Cheapest now 2s 10c  ·  usual price 2s 80c",
-- orange "a vendor sells it for 50c" when the typed price is not under an unlimited vendor offer (FRV-41)
local function UpdateNote()
    if not frame then return end
    if messageText and GetTime() < messageUntil then
        frame.note:SetText(messageText)
        return
    end
    messageText = nil
    if not selected then
        frame.note:SetText("")
        return
    end
    local parts = {}
    local fresh = Try(FM.FreshUnitPrice, selected)
    local fair = Try(FM.FairPrice, selected)
    if IsNumber(fresh) then parts[#parts + 1] = "Cheapest now " .. FM.FormatMoney(fresh) end
    if IsNumber(fair) then parts[#parts + 1] = "usual price " .. FM.FormatMoney(fair) end
    local text = GREY .. (#parts > 0 and table_concat(parts, "  ·  ") or "no AH data yet") .. "|r"
    local vendor = Try(FM.VendorUnit, selected, false)
    local typed = ReadMoney(frame.price)
    if IsNumber(vendor) and typed > 0 and typed >= vendor then
        text = text .. GREY .. "  ·  |r" .. ORANGE .. "a vendor sells it for " .. FM.FormatMoney(vendor) .. "|r"
    end
    frame.note:SetText(text)
end

local function Message(text, color)
    messageText = (color or WHITE) .. (text or "") .. "|r"
    messageUntil = GetTime() + MESSAGE_SECONDS
    C_Timer.After(MESSAGE_SECONDS + 0.1, UpdateNote)
    UpdateNote()
end

-- The next input clears the message
local function ClearMessage()
    if messageText then
        messageText = nil
        UpdateNote()
    end
end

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
    if frame then frame.hints:Hide() end
    marked = 0
end

local function MarkHint(index)
    marked = index
    for i, b in ipairs(frame.hints.rows) do
        if i == index then b:LockHighlight() else b:UnlockHighlight() end
    end
end

local Select -- defined below

local function ShowHints(text)
    local found = FindItems(text)
    local hints = frame.hints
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
    local editing = selected ~= nil and FM.IsSniped(selected)
    frame.add:SetText(editing and "Update" or "Add")
    frame.refresh:SetShown(editing)
end

-- Load an item into the add row (its price, the highest one with picks of several (FRV-927), and number, if it was sniped
-- before); focusPrice: the focus moves to
-- the price (a picked suggestion, Shift+click, drag), else it leaves the item box. nil empties the row
Select = function(key, focusPrice)
    if not frame then return end
    selected = key
    HideHints()
    selectedText = key and Name(key) or ""
    settingText = true
    frame.search:SetText(selectedText)
    settingText = false
    frame.search:SetCursorPosition(0)
    local saved = key and FM.SnipeSaved(key)
    WriteMoney(frame.price, key and FM.SnipePrice(key))
    local n = saved and tonumber(saved.n)
    frame.units:SetText(n and n >= 1 and tostring(math_floor(n)) or "")
    frame.units:SetCursorPosition(0)
    messageText = nil
    if key then RequestItem(key) end
    if focusPrice then
        frame.price.gold:SetFocus()
    elseif frame.search:HasFocus() then
        frame.search:ClearFocus()
    end
    UpdateAddButton()
    UpdateNote()
end

-- An item from outside (Shift+click, drag): the item ID is its key, also for an item never scanned
local function PickItem(key)
    if not (frame and frame:IsShown()) then return end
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
-- style Blizzard's function hands the focus to the chat box first, in the same frame (searchLostAt)
local function OnInsertLink(text)
    if not (frame and frame:IsShown() and type(text) == "string") then return end
    if not (frame.search:HasFocus() or searchLostAt == GetTime()) then return end
    local id = tonumber(text:match("item:(%d+)"))
    if id then PickItem(tostring(id)) end
end

-- Add or Update (the price boxes' and the units box's Enter too), or Refresh (restart = true, FRV-153): the same save,
-- and the item's Bought now starts again at 0 with the limit the box shows
local function SubmitSnipe(restart)
    local text = frame.search:GetText() or ""
    local key = selected
    if key and text ~= selectedText and string_lower(Name(key)) ~= string_lower(text) then key = nil end
    if not key then key = ExactKey(text) end
    if not key then
        Message("Pick an item from the suggestions, Shift+LMB on one or drag it here.", RED)
        return
    end
    if FM.SnipeKind(key) == "item" then
        Message("Only stackable items (commodities) can be sniped.", RED)
        return
    end
    local price = ReadMoney(frame.price)
    if price < 1 then
        Message("Enter a price per unit.", RED)
        return
    end
    -- what the box shows is the limit (empty = none, only while max units are not required: FRV-506); Update keeps what
    -- was bought (FRV-128: 190 of 200, 300 typed = 190 of 300), only Refresh starts the count again (FRV-153). A new
    -- item's count starts at 0 anyway
    local required = FM.SnipeUnitsRequired and FM.SnipeUnitsRequired()
    local typed = frame.units:GetText() or ""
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
        frame.units:SetFocus()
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
            MoneyInputFrame_ClearFocus(frame.price)
            frame.units:ClearFocus()
        else
            frame.search:SetFocus()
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

---------------------------------------------------------------- list

local function RowTooltip(self)
    local key = self.key
    if not key then return end
    local state = FM.SnipeItemState(key)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(QualityName(key))
    -- its picks' prices with the units each is for (FRV-927), one price for all of them as before
    local several = state.prices[2] ~= nil
    for i, e in ipairs(several and state.prices or {}) do
        GameTooltip:AddDoubleLine(i == 1 and "Buyout" or " ", FM.FormatCount(e.n) .. (e.n == 1 and " unit" or " units") .. " up to "
            .. FM.FormatMoney(e.p), 1, 0.82, 0, 1, 1, 1)
    end
    if several then
        GameTooltip:AddLine("Each pick has its own price. One typed in the add row is for every unit.", 0.6, 0.6, 0.6, true)
    else
        GameTooltip:AddDoubleLine("Buyout", FM.FormatMoney(state.price), 1, 0.82, 0, 1, 1, 1)
    end
    if state.kind == "item" then
        GameTooltip:AddLine(FM.GuideWordTip("perAuction"), 1, 0.35, 0.35, true) -- the help source's Words (FRV-449)
    end
    if state.paused then
        GameTooltip:AddLine("Paused: not searched or bought until you resume it.", 0.6, 0.6, 0.6, true)
    end
    if state.needsUnits then
        -- FRV-506: Every sniped item needs max units is on and the item has no number
        GameTooltip:AddLine("No max units: not searched or bought until you set them. Click the row, type max units, Update.",
            1, 0.6, 0.2, true)
    end
    -- what it bought since its count was last reset, against the limit when it has one (FRV-128)
    if state.n or state.got > 0 then
        local v = state.done and 0.6 or 1
        local now = state.n and (FM.FormatCount(state.got) .. " of " .. FM.FormatCount(state.n)) or FM.FormatCount(state.got)
        GameTooltip:AddDoubleLine("Bought now", now .. " for " .. FM.FormatMoney(state.paid or 0) .. (state.done and "  (done)" or ""),
            1, 0.82, 0, v, v, v)
    end
    local seen = state.seen
    if seen then
        GameTooltip:AddDoubleLine("Cheapest now", seen.min and FM.FormatMoney(seen.min) or "none listed", 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("At or under your price", FM.FormatCount(seen.units), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("Searched", string_format("%ds ago", math_floor(state.seenAge or 0)), 1, 0.82, 0, 0.7, 0.7, 0.7)
    end
    if state.hit then
        GameTooltip:AddLine(string_format("%s %s for %s", FM.SnipeButtonsOff() and "Scroll to buy" or "Scroll or click Buy:",
            FM.FormatCount(state.hit.qty), FM.FormatMoney(state.hit.total)), 0.2, 1, 0.4)
    end
    if state.units > 0 then
        GameTooltip:AddDoubleLine("Bought today", FM.FormatCount(state.units) .. " for " .. FM.FormatMoney(state.spent),
            1, 0.82, 0, 1, 1, 1)
    end
    -- the picks of the market table it is sniped for and what each still has to buy (FRV-143), your own part after them
    local trace = FM.SnipeTrace and FM.SnipeTrace(key)
    if trace then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Sniped for", 1, 0.82, 0)
        local at = FM.trade and FM.trade.pickAt
        local sum = 0
        for _, t in ipairs(trace) do
            sum = sum + t.left
            -- a pick another character sent is named with it (FRV-169); its plan is not this character's to compare
            local who = not t.mine and t.char and (GREY .. "  (" .. t.char .. ")|r") or ""
            -- a pick the plan gave more than you sent has nothing here until you click it (FRV-608): not "all bought"
            GameTooltip:AddDoubleLine("  " .. (FM.GetName and FM.GetName(t.pick) or t.pick) .. who,
                (t.left > 0 and FM.FormatCount(t.left) .. (several and " up to " .. FM.FormatMoney(t.price) or "")
                    or t.sent == 0 and "none" or "all bought") .. (t.mine and t.at ~= at and "  (older plan)" or ""),
                1, 1, 1, 1, 1, 1)
        end
        local own = state.left and math_max(0, state.left - sum) or 0
        if own > 0 then
            local saved = several and FM.SnipeSaved(key)
            GameTooltip:AddDoubleLine("  Set by you", FM.FormatCount(own) .. (saved and " up to " .. FM.FormatMoney(saved.p) or ""),
                0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
        end
    end
    FM.AddCutText(GameTooltip, self.name, self.price, self.cheap, self.now, self.today, self.state)
    GameTooltip:Show()
end

-- The state in words and its look: text, color, tint of the row (r, g, b) or nil, dim (greyed out). A done item
-- says "done" also while it is paused (FRV-101), a paused one "paused" also without max units (FRV-506)
local function RowState(state)
    if state.kind == "item" then return "not stackable", GREY, nil, true end
    if state.done then return "done", GREY, nil, true end
    if state.paused then return "paused", GREY, nil, true end
    if state.needsUnits then return "set max units", ORANGE, nil, true end -- buys nothing until it has a number (FRV-506)
    if state.confirm then return "confirm", GREEN, { 0.1, 0.6, 0.2 } end
    if state.buying then return "buying", "|cFF66CCFF", { 0.1, 0.35, 0.7 } end
    if state.hit then return "at your price", GREEN, { 0.1, 0.6, 0.2 } end
    if state.budget and state.budget.room <= 0 then return "budget spent", GREY, nil, true end
    if state.seen and state.seen.short then return "over budget", ORANGE end
    return "", WHITE
end

-- One row with today's numbers of its item
local function FillRow(row)
    local key = row.key
    if not key then return end
    local state = FM.SnipeItemState(key)
    row.icon:SetTexture(ItemIcon(key))
    row.name:SetText(QualityName(key))
    row.price:SetText(FM.FormatMoney(state.price) .. (state.prices[2] and GREY .. " +|r" or "")) -- + = its picks have several (FRV-927)
    local seen = state.seen
    if not seen then
        row.cheap:SetText(GREY .. "-|r")
    elseif not seen.min then
        row.cheap:SetText(GREY .. "none listed|r")
    else
        row.cheap:SetText(FM.FormatMoney(seen.min) .. (seen.units > 0 and (GREEN .. "  (" .. FM.FormatCount(seen.units) .. ")|r") or ""))
    end
    -- bought now: against the limit ("490/600"), without one since the count was last reset ("490"); bought today:
    -- every unit of it the sniper bought today (FRV-128); a 0 in grey
    local now = FM.FormatCount(state.got) .. (state.n and ("/" .. FM.FormatCount(state.n)) or "")
    row.now:SetText(state.got > 0 and now or (GREY .. now .. "|r"))
    row.today:SetText(state.units > 0 and FM.FormatCount(state.units) or (GREY .. "0|r"))
    local word, color, tint, dim = RowState(state)
    row.state:SetText(color .. word .. "|r")
    if tint then
        row.tint:SetColorTexture(tint[1], tint[2], tint[3], 0.22)
        row.tint:Show()
    else
        row.tint:Hide()
    end
    row:SetAlpha(dim and 0.6 or 1)
    -- Buy on a row with an offer (Confirm while its quote waits for a second step), unless the game refused them
    local canBuy = (state.hit or state.confirm) and not FM.SnipeButtonsOff()
    row.buy:SetText(state.confirm and "Confirm" or "Buy")
    row.buy:SetShown(canBuy and true or false)
    row.buy:SetEnabled(state.confirm or not state.buying)
    -- pause shows what a click does: pause while it snipes, resume while it is paused
    local texture = state.paused and RESUME_TEXTURE or PAUSE_TEXTURE
    row.pause:SetNormalTexture(texture)
    row.pause:SetPushedTexture(texture)
end

-- The pause button's tooltip: what a click does now
local function PauseTooltip(self)
    local key = self:GetParent().key
    if not key then return end
    if FM.SnipePaused(key) then
        Tooltip(self, "ANCHOR_RIGHT", "Resume sniping this item", "It is searched and bought again at its price and limits.")
    else
        Tooltip(self, "ANCHOR_RIGHT", "Pause sniping this item", "Not searched or bought until you resume it; its price, limits and what it bought stay.")
    end
end

-- The right-click menu of a row (FRV-149): "Watch price instead" pauses the snipe and watches the item's price at its
-- buyout (ui/Watch.lua FM.WatchInsteadOfSnipe); resuming the row snipes it again, the watch stays
local function RowMenu(row)
    if not (MenuUtil and MenuUtil.CreateContextMenu and FM.WatchInsteadOfSnipe) then return end
    local key = row.key
    GameTooltip:Hide()
    MenuUtil.CreateContextMenu(row, function(_, root)
        root:CreateTitle(Name(key))
        local entry = root:CreateButton("Watch price instead", function()
            if FM.WatchInsteadOfSnipe(key) then
                Message("Paused sniping " .. Name(key) .. ": its price is watched instead.", WHITE)
            end
        end)
        if entry.SetTooltip then
            entry:SetTooltip(function(tooltip)
                GameTooltip_SetTitle(tooltip, "Watch price instead")
                GameTooltip_AddNormalLine(tooltip, "Pauses sniping this item (its buyout, max. units and what it bought stay) and watches its price instead: a Drops to at its buyout tells you when it is there. A price watch it has already keeps its own conditions. Resume the row to snipe it again; the watch stays.")
            end)
        end
    end)
end

local function BuildRow(row)
    row.made = true
    row:SetHeight(ROW_H)
    row.tint = row:CreateTexture(nil, "BACKGROUND")
    row.tint:SetAllPoints()
    row:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
    local function Cell(x, width)
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("LEFT", row, "LEFT", x, 0)
        fs:SetWidth(width)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        return fs
    end
    row.name = Cell(COL.name, COL.nameW)
    row.name:SetWordWrap(true) -- a long name takes a second line instead of "..." (FRV-128)
    row.name:SetMaxLines(2)
    row.price = Cell(COL.price, COL.priceW)
    row.cheap = Cell(COL.cheap, COL.cheapW)
    row.now = Cell(COL.now, COL.nowW)
    row.today = Cell(COL.today, COL.todayW)
    row.state = Cell(COL.state, COL.stateW)
    -- a right-click opens the row's menu (FRV-149): "Watch price instead"
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button) -- guide: snipe.edit
        if button == "RightButton" then -- guide: snipe.rowMenu
            if self.key then RowMenu(self) end
            return
        end
        if TakeCursorItem() then return end
        if self.key then Select(self.key) end
    end)
    row:SetScript("OnReceiveDrag", TakeCursorItem) -- guide: snipe.drop
    row:SetScript("OnEnter", RowTooltip)
    row:SetScript("OnLeave", HideTooltip)
    -- the row's own Buy: that row's offer, through the same checks as a wheel step (FRV-40); left of pause and remove
    local buy = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    buy:SetSize(50, 18)
    buy:SetPoint("RIGHT", row, "RIGHT", -40, 0)
    buy:SetNormalFontObject("GameFontNormalSmall")
    buy:SetHighlightFontObject("GameFontHighlightSmall")
    buy:SetDisabledFontObject("GameFontDisableSmall")
    buy:SetScript("OnClick", function() FM.SnipeBuyRow(row.key) end) -- guide: snipe.buy
    buy:Hide()
    row.buy = buy
    local remove = CreateFrame("Button", nil, row)
    remove:SetSize(16, 16)
    remove:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    remove:SetNormalTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
    remove:SetHighlightTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up", "ADD")
    remove:SetScript("OnClick", function()
        local key = row.key
        if not key then return end
        FM.SnipeRemove(key)
        if selected == key then UpdateAddButton() end
        Message("Stopped sniping " .. Name(key) .. ".", WHITE)
        GameTooltip:Hide()
    end)
    remove:SetScript("OnEnter", function(self)
        Tooltip(self, "ANCHOR_RIGHT", "Stop sniping " .. Name(row.key),
            "Its buyout and number are remembered for next time; what it bought counts from 0 when you add it again.")
    end)
    remove:SetScript("OnLeave", HideTooltip)
    -- pause / resume (FRV-101), left of remove: the item stays in the list with its price and limits
    local pause = CreateFrame("Button", nil, row)
    pause:SetSize(20, 20)
    pause:SetPoint("RIGHT", remove, "LEFT", 0, 0)
    pause:SetNormalTexture(PAUSE_TEXTURE)
    pause:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    pause:SetScript("OnClick", function(self)
        local key = row.key
        if not key then return end
        local on = not FM.SnipePaused(key)
        FM.SnipeSetPaused(key, on)
        Message((on and "Paused sniping " or "Resumed sniping ") .. Name(key) .. ".", WHITE)
        if GameTooltip:IsOwned(self) then PauseTooltip(self) end
    end)
    pause:SetScript("OnEnter", PauseTooltip)
    pause:SetScript("OnLeave", HideTooltip)
    row.pause = pause
end

-- The scroll box's initializer: rows are reused, so a row gets its parts once
local function InitRow(row, data)
    if not row.made then BuildRow(row) end
    row.key = data and data.key
    FillRow(row)
end

-- While sniping no list takes the wheel: a wheel step buys (it scrolls by its bar then); with Shift held, or away from
-- the AH, it scrolls (FRV-374: scan/Sniper.lua calls it when Shift changes while sniping)
local function UpdateListWheel()
    if not frame then return end
    local wheel = not FM.SnipeWheelBuys()
    frame.scrollBox:EnableMouseWheel(wheel)
    frame.scrollBar:EnableMouseWheel(wheel)
end
FM.SnipeWheelChanged = UpdateListWheel

local function RefreshList()
    local keys = FM.SnipeList()
    local sig = table_concat(keys, ",")
    if sig ~= listSig then
        listSig = sig
        local data = {}
        for i, key in ipairs(keys) do data[i] = { key = key } end
        frame.scrollBox:SetDataProvider(CreateDataProvider(data), ScrollBoxConstants.RetainScrollPosition)
    else
        frame.scrollBox:ForEachFrame(function(row) FillRow(row) end)
    end
    frame.empty:SetShown(#keys == 0)
    UpdateListWheel()
end

---------------------------------------------------------------- banner

local function RefreshBanner()
    local text, kind = FM.SnipeStatus()
    local style = BANNER[kind] or BANNER.sniping
    local banner = frame.banner
    banner.bg:SetColorTexture(style.bg[1], style.bg[2], style.bg[3], 1)
    banner.text:SetFontObject(style.large and "GameFontNormalLarge" or "GameFontHighlight")
    banner.text:SetTextColor(style.text[1], style.text[2], style.text[3])
    banner.text:SetText(text or "")
    -- "Try again" only where it can start sniping again: at the AH, after sniping stopped itself
    local retry = kind == "stopped" and FM.SnipeHalted() and FM.ahOpen and true or false
    banner.retry:SetShown(retry)
    banner.text:SetPoint("RIGHT", banner.light, "LEFT", retry and -110 or -10, 0)
    -- a short pulse when an offer shows up
    if kind == "hit" and text ~= lastHitText then banner.pulse:Play() end
    lastHitText = kind == "hit" and text or nil
end

-- The wheel light (FRV-128): "ON" in green for WHEEL_LIGHT seconds after a wheel step reached the sniper (its catcher
-- or its bindings, scan/Sniper.lua), "OFF" in red otherwise; while it is on, its OnUpdate turns it off in time
local function WheelOn()
    local at = FM.SnipeLastWheel and FM.SnipeLastWheel()
    return FM.SnipeIsActive() and IsNumber(at) and GetTime() - at < WHEEL_LIGHT or false
end

local function UpdateLight()
    if not frame then return end
    local light = frame.banner.light
    local on = WheelOn()
    if on == light.on then return end
    light.on = on
    light.text:SetText(on and "ON" or "OFF")
    if on then light.text:SetTextColor(0.2, 1, 0.4) else light.text:SetTextColor(1, 0.3, 0.3) end
    light:SetScript("OnUpdate", on and UpdateLight or nil)
    if GameTooltip:IsOwned(light) then light:GetScript("OnEnter")(light) end
end

-- scan/Sniper.lua calls it on every wheel step that reaches the sniper
function FM.SnipeWheelSeen()
    if frame and frame:IsShown() then UpdateLight() end
end

---------------------------------------------------------------- budget

-- A % outside 1 to 100 becomes the nearest of them, the box shows it and one chat line says so (FRV-586; until 1.163
-- it was dropped without a word); an empty box keeps the saved %
local function SaveBudgetPct()
    local value = tonumber(frame.budgetPct:GetText())
    if value then
        local pct = FM.SnipeClampPct(value)
        Settings().snipeUniversalPct = pct
        if value < 1 or value > 100 then
            FM.Print(string_format("The sniper's budget is 1 to 100%% of your gold: %d%% became %d%%.", value, pct))
        end
    end
    frame.budgetPct:SetText(tostring(FM.SnipeClampPct(Settings().snipeUniversalPct)))
    frame.budgetPct:SetCursorPosition(0)
    FM.RefreshSnipe()
end

-- The manual budget's boxes show the saved amount (not while one of them is typed in)
local function ShowManual()
    if MoneyFocused(frame.manual) then return end
    local amount = tonumber(Settings().snipeManualAmount) or 0
    if ReadMoney(frame.manual) ~= amount then WriteMoney(frame.manual, amount) end
end

-- Enter or a lost focus applies the typed amount (nothing typed keeps the saved one)
local function SaveManual()
    if MoneyEmpty(frame.manual) then return end
    local value = FM.SettingClamp("snipeManualAmount", ReadMoney(frame.manual))
    if value then Settings().snipeManualAmount = value end
    FM.RefreshSnipe()
end

-- "Set budget manually": the money boxes on and the % greyed out, or the other way round
local function UpdateBudgetControls()
    local settings = Settings()
    local manual = settings.snipeManual and true or false
    frame.autoCheck:SetChecked(settings.snipeAutoRefresh and true or false)
    frame.manualCheck:SetChecked(manual)
    frame.budgetPct:SetEnabled(not manual)
    frame.budgetPct:SetAlpha(manual and 0.45 or 1)
    frame.pctSign:SetAlpha(manual and 0.45 or 1)
    MoneyEnabled(frame.manual, manual)
end

-- "Budget [75] %  [bar: spent since the last refresh, of the budget]  [refresh]"; before the budget first started
-- today the bar gives way to a note
local function RefreshBudget()
    if not frame.budgetPct:HasFocus() then
        frame.budgetPct:SetText(tostring(FM.SnipeClampPct(Settings().snipeUniversalPct)))
        frame.budgetPct:SetCursorPosition(0)
    end
    ShowManual()
    UpdateBudgetControls()
    local info = FM.SnipeBudgetInfo()
    local bar = frame.budgetBar
    if not info then
        bar:Hide()
        frame.budgetNote:Show()
        return
    end
    frame.budgetNote:Hide()
    bar:Show()
    local share = info.cap > 0 and math_min(1, info.total / info.cap) or 1
    bar:SetValue(share)
    if info.total >= info.cap then
        bar:SetStatusBarColor(0.8, 0.15, 0.15)
    elseif share >= BAR_WARN then
        bar:SetStatusBarColor(0.85, 0.7, 0)
    else
        bar:SetStatusBarColor(0.15, 0.6, 0.25)
    end
    bar.text:SetText(FM.FormatMoney(info.total) .. " of " .. FM.FormatMoney(info.cap))
end

-- Three lines (FRV-94): what the budget is, what the sniper spent today, what is left of the budget
local function BudgetTooltip(self)
    local info = FM.SnipeBudgetInfo()
    local settings = Settings()
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    if settings.snipeManual then
        GameTooltip:AddLine("Set manually: " .. FM.FormatMoney(tonumber(settings.snipeManualAmount) or 0))
    elseif info then
        GameTooltip:AddLine(string_format("%d%% of your gold at %s", info.pct, date("%H:%M", info.since or FM.Now())))
    else
        GameTooltip:AddLine(string_format("%d%% of your gold when sniping starts", FM.SnipeClampPct(settings.snipeUniversalPct)))
    end
    GameTooltip:AddDoubleLine("Spent by the sniper today", FM.FormatMoney(info and info.day or 0), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine("Left", info and FM.FormatMoney(info.remaining) or "-", 1, 0.82, 0, 1, 1, 1)
    if not settings.snipeManual then
        GameTooltip:AddLine("The % of your gold all items may spend together: 1 to 100 (default 50).", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

-- The Clear buttons (FRV-171, FRV-223): Clear all is "Confirm" while its first click waits for the second
-- (CLEAR_CONFIRM seconds), "Clear all" otherwise; each button is disabled while it has nothing to remove
local function UpdateClearButton()
    if not frame then return end
    local any = #FM.SnipeList() > 0
    if not (any and clearUntil and GetTime() < clearUntil) then clearUntil = nil end
    frame.clear:SetText(clearUntil and "Confirm" or "Clear all")
    frame.clear:SetEnabled(any)
    frame.clearDone:SetEnabled(FM.SnipeClearCount("done") > 0)
    frame.clearPaused:SetEnabled(FM.SnipeClearCount("paused") > 0)
end

-- Items removed: the add row empties when it was editing one of them; the message says how many
local function Cleared(which)
    local editing = selected ~= nil and FM.IsSniped(selected) and selected or nil
    local n = FM.SnipeClear(which)
    if editing and not FM.IsSniped(editing) then Select(nil) end
    local what = which and CLEAR_WHAT[which].one or "item"
    Message(string_format("Stopped sniping %s %s%s.", FM.FormatCount(n), what, n == 1 and "" or "s"), WHITE)
end

-- Clear all: the first click arms it, the second one within CLEAR_CONFIRM seconds stops sniping every item (their
-- buyouts and numbers stay remembered, FM.SnipeClear)
local function ClearClicked()
    if clearUntil and GetTime() < clearUntil then
        clearUntil = nil
        Cleared(nil)
    else
        clearUntil = GetTime() + CLEAR_CONFIRM
        C_Timer.After(CLEAR_CONFIRM + 0.05, UpdateClearButton)
    end
    UpdateClearButton()
end

-- Clear done and Clear paused (FRV-223): one click, they remove only what they name
local function ClearSomeClicked(which)
    clearUntil = nil -- a Clear all waiting for its second click is forgotten
    if FM.SnipeClearCount(which) > 0 then Cleared(which) end
    UpdateClearButton()
end

-- Their tooltips say how many items they remove ("Removes 3 done items"), also over a disabled button
local function ClearTooltip(self, which)
    local n = FM.SnipeClearCount(which)
    local what = which and CLEAR_WHAT[which] or nil
    local count
    if n == 0 then
        count = what and ("No " .. what.one .. "s to remove.") or "No items to remove."
    else
        count = string_format("Removes %s %s%s", FM.FormatCount(n), what and what.one or "item", n == 1 and "" or "s")
            .. (what and (": the items " .. what.tip .. ".") or ", paused ones too.")
    end
    Tooltip(self, "ANCHOR_TOP", what and what.label or "Clear all",
        count .. " Their buyouts and numbers are remembered for when you add them again."
        .. (what and "" or " Click again within 3 seconds to confirm."))
end

---------------------------------------------------------------- refresh

function FM.RefreshSnipe()
    if not (frame and frame:IsShown()) then return end
    RefreshBanner()
    UpdateLight()
    RefreshList()
    RefreshBudget()
    UpdateAddButton()
    UpdateClearButton()
end

---------------------------------------------------------------- frame

-- Where it opens: a dragged position, else at the AH's right edge while the AH is open, else the screen's center
local function Place()
    local pos = Settings().snipePos
    if type(pos) == "table" and pos[1] then
        FM.WindowRestore(frame, pos)
        return
    end
    local ah = _G.AuctionHouseFrame
    if FM.ahOpen and type(ah) == "table" and ah.IsShown and ah:IsShown() then
        local right, top = ah:GetRight(), ah:GetTop()
        local scale = ah:GetEffectiveScale() / UIParent:GetEffectiveScale()
        if IsNumber(right) and IsNumber(top) and IsNumber(scale) then
            FM.WindowPlace(frame, "TOPLEFT", "BOTTOMLEFT", right * scale + 4, top * scale)
            return
        end
    end
    FM.WindowPlace(frame, "CENTER", "CENTER", 0, 40)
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
        if settingText then return end
        if userInput then
            ClearMessage()
            if selected and self:GetText() ~= selectedText and string_lower(Name(selected)) ~= string_lower(self:GetText() or "") then
                selected = nil
            end
            ShowHints(self:GetText())
        elseif (self:GetText() or "") == "" then
            Select(nil) -- its clear button: the row empties
        end
        UpdateAddButton()
        UpdateNote()
    end)
    search:HookScript("OnEditFocusGained", function(self)
        if not selected then ShowHints(self:GetText()) end
    end)
    search:HookScript("OnEditFocusLost", function()
        searchLostAt = GetTime()
        C_Timer.After(0.2, function() -- let a click on a suggestion land first
            if frame and not frame.search:HasFocus() then HideHints() end
        end)
    end)
    search:HookScript("OnEscapePressed", HideHints)
    -- Enter: the marked suggestion (or the first), the focus goes to the price
    search:SetScript("OnEnterPressed", function(self)
        if frame.hints:IsShown() and hintKeys[1] then
            Select(hintKeys[marked > 0 and marked or 1], true)
            return
        end
        local key = selected or ExactKey(self:GetText())
        if key then Select(key, true) else self:ClearFocus() end
    end)
    search:SetScript("OnArrowPressed", function(_, arrow)
        local n = #hintKeys
        if not frame.hints:IsShown() or n == 0 then return end
        if arrow == "DOWN" then
            MarkHint(marked >= n and 1 or marked + 1)
        elseif arrow == "UP" then
            MarkHint(marked <= 1 and n or marked - 1)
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
    frame = f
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
        clearUntil = nil -- a Clear all waiting for its second click is forgotten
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
    if not frame then CreateWindow() end
    if not frame:IsShown() then frame:Show() end
    if key then Select(key, focus == "price") end
    if key and focus == "units" then frame.units:SetFocus() end
    FM.RefreshSnipe()
end

function FM.ToggleSnipe()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        FM.ShowSnipe()
    end
end

-- Whether the sniper window is shown (the tour, ui/Tour.lua)
function FM.SnipeShown()
    return frame ~= nil and frame:IsShown() and true or false
end

-- The sniper turned off (FRV-253): its window closes as if by hand (it does not come back with the AH), sniping stops
function FM.HideSnipe()
    reopenWithAH = false
    if frame and frame:IsShown() then frame:Hide() end
end

---------------------------------------------------------------- the Amount dialog (FRV-506)

-- An item without a plan sent to the sniper (the marketplace's Shift+click and Snipe entry of a row that sends no units,
-- a watch's "Snipe at", a pick without AH purchases; scan/Sniper.lua FM.SnipeFromTable) while "After adding an item
-- without a plan to the sniper" is "Show Amount dialog" (the default): a small window with the item's name as its title,
-- "Amount" and a box of digits that has the focus, no buttons. Enter adds the item with that number as its max units, at
-- the price its path gave (FM.SnipeFromTable again, with the number); empty or 0 closes it and adds nothing, so does
-- Esc. One at a time: a second item takes the place of the first
local AMOUNT_NAME = "ForeverMarketSnipeAmount"
local amount -- the dialog, made on first use; amount.ask = { key, price, mode, resume } of the item it asks for

local function CloseAmount()
    if not amount then return end
    amount.ask = nil
    amount.box:ClearFocus()
    amount:Hide()
end

-- Enter: the number typed is the item's max units; nothing typed or 0 adds nothing
local function SubmitAmount()
    local ask = amount and amount.ask
    local n = tonumber(amount and amount.box:GetText() or "")
    CloseAmount()
    if not ask then return end
    if not n or n < 1 then
        FM.Print("Nothing added to the sniper: no amount for " .. Name(ask.key) .. ".")
        return
    end
    FM.SnipeFromTable(ask.key, ask.price, math_floor(n), ask.mode, nil, ask.resume)
end

local function CreateAmount()
    local f = CreateFrame("Frame", AMOUNT_NAME, UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(220, 72)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
    f:SetFrameStrata("FULLSCREEN_DIALOG") -- above both windows, also at "Above all windows" (DIALOG, ui/Layers.lua)
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    if f.CloseButton then f.CloseButton:Hide() end -- no buttons: Enter adds, Esc closes
    if type(f.TitleText) == "table" and f.TitleText.SetText then f.TitleText:SetText("") end
    f.title = Text(f, "GameFontNormal", "TOP", 0, -6)
    f.title:SetWidth(196)
    if f.title.SetWordWrap then f.title:SetWordWrap(false) end
    FM.FitTip(f.title)
    local label = Text(f, "GameFontHighlight", "BOTTOMLEFT", 22, 20)
    label:SetText("Amount")
    local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    box:SetSize(80, 22)
    box:SetPoint("LEFT", label, "RIGHT", 14, 0)
    box:SetAutoFocus(false)
    box:SetNumeric(true) -- digits only
    box:SetMaxLetters(5) -- the sniper's most, 99,999
    box:SetJustifyH("RIGHT")
    box:SetTextInsets(0, 4, 0, 0)
    box:SetScript("OnEnterPressed", SubmitAmount)
    box:SetScript("OnEscapePressed", CloseAmount)
    f.box = box
    f:SetScript("OnHide", function(self) self.ask = nil end)
    -- Esc closes it also when the box lost its focus
    tinsert(UISpecialFrames, AMOUNT_NAME) -- guide: snipe.amount
    FM.LayoutWindow(f)
    f:Hide()
    return f
end

-- Ask for the max units of an item without a plan (FRV-506): price = the path's buyout, mode = FM.SnipeFromTable's
-- ("add" or "restart"), resume = a paused snipe of it snipes again once it is added (a watch's "Snipe at")
function FM.SnipeAskAmount(key, price, mode, resume)
    if type(key) ~= "string" then return end
    if not amount then amount = CreateAmount() end
    amount.ask = { key = key, price = price, mode = mode, resume = resume }
    amount.title:SetText(QualityName(key))
    amount.box:SetText("")
    FM.WindowScaleApply(amount, "sniper") -- as large as the sniper window (FRV-597)
    amount:Show()
    amount:Raise()
    amount.box:SetFocus()
end

-- The item the Amount dialog asks for, nil while it is closed (the tests)
function FM.SnipeAmountAsked()
    return amount and amount:IsShown() and amount.ask or nil
end

-- It follows the AH (FRV-39): it hides when the AH closes and comes back when the AH opens again in this session
-- (unless Settings > Sniper > Sniper window switches that off, FRV-596), but not when it was closed by hand meanwhile. A
-- frame later: Esc closes the AH before the special frames (CloseWindows, then CloseSpecialWindows), so an Esc that closes both hides it by hand first and it stays closed
FM.On("AUCTION_HOUSE_CLOSED", function()
    C_Timer.After(0, function()
        if FM.ahOpen or not (frame and frame:IsShown()) then return end
        hidingForAH = true
        frame:Hide()
        hidingForAH = false
        reopenWithAH = true
    end)
end)

FM.On("AUCTION_HOUSE_SHOW", function()
    if not reopenWithAH or (frame and frame:IsShown()) then return end
    -- the sniper off, or "Reopen it with the Auction House" (FRV-596): it stays closed
    if (FM.SniperEnabled and not FM.SniperEnabled()) or not FM.GetSettings().snipeReopen then
        reopenWithAH = false
        return
    end
    reopenWithAH = false
    -- a moment later, once Blizzard has shown the AH frame it opens next to
    C_Timer.After(0, function()
        if FM.ahOpen and not (frame and frame:IsShown()) then FM.ShowSnipe() end
    end)
end)

-- A never seen item's name arrived: the item box and the list show it
FM.On("GET_ITEM_INFO_RECEIVED", function(itemID)
    if not (frame and frame:IsShown()) or not IsNumber(itemID) then return end
    local key = tostring(itemID)
    if selected == key and frame.search:GetText() == selectedText then
        selectedText = Name(key)
        settingText = true
        frame.search:SetText(selectedText)
        settingText = false
        frame.search:SetCursorPosition(0)
        UpdateNote()
    end
    if selected == key or FM.IsSniped(key) then FM.RefreshSnipe() end
end)

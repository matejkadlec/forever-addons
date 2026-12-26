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

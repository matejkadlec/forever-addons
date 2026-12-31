local _, FM = ...

-- The Amount dialog, which asks for the max units of an item sent to the sniper without a plan (FRV-506), or for how many
-- items to make of a craft whose materials it sends (FRV-1233) or whose recipe goes into the craft queue (FRV-1306)
local SW = FM.SniperWindow

local type = type
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max

local Name, Text, QualityName = SW.Name, SW.Text, SW.QualityName

local AMOUNT_NAME = "ForeverMarketSnipeAmount"
local WIDTH, ITEMS_WIDTH, HEIGHT = 220, 260, 72 -- ITEMS_WIDTH: "Items to make" and the line that says why nothing was sent
local RED = "|cFFFF5555"

---------------------------------------------------------------- the Amount dialog (FRV-506, FRV-1233)

-- A small window with the item's name as its title, one box of digits that has the focus and the X every window has. It asks
--   * "Amount": the max units of an item without a plan sent to the sniper (the marketplace's Shift+click on a row that buys
--     the item itself and sends no units, a watch's "Snipe at", a pick without AH purchases; scan/sniper/List.lua
--     FM.SnipeFromTable) while "After adding an item without a plan to the sniper" is "Ask for its max units" (the default).
--     Enter adds the item with that number at the price its path gave (FM.SnipeFromTable again, with the number)
--   * "Items to make": a craft's row (FM.SnipeAskItems), whatever that setting says. Enter sends the materials for so many items
--     (trade/AddPick.lua FM.SnipeMaterials); when nothing can be sent the window stays and a line under the box says why
--   * "Items to make" of a recipe of Learn for the craft queue (FM.QueueAskItems), in the same way
-- Empty or 0 closes it and adds nothing, so do Esc and the X. One at a time: a second item takes the place of the first, its
-- box starts without the number typed for the first
local amount -- the dialog, made on first use; amount.ask = { key, price, mode, resume } of the item it asks for, a craft's
-- { key, items = true, from, mode, tab, crafter }, one for the craft queue { key, items = true, queue = what Enter does }

local function CloseAmount()
    if not amount then return end
    amount.ask = nil
    amount.box:ClearFocus()
    amount:Hide()
end

-- The line under the box and the window's height with it; nil: no line
local function ShowNote(text)
    amount.note:SetText(text and (RED .. text .. "|r") or "")
    amount.note:SetShown(text ~= nil)
    local height = text and amount.note:GetStringHeight()
    amount:SetHeight(HEIGHT + (text and math_max(12, math_floor(tonumber(height or 0) or 0)) + 6 or 0))
end

-- Enter: the number typed; nothing typed or 0 adds nothing
local function SubmitAmount()
    local ask = amount and amount.ask
    if not ask then return CloseAmount() end
    local n = tonumber(amount.box:GetText() or "")
    if not n or n < 1 then
        CloseAmount()
        FM.Print("Nothing added to the " .. (ask.queue and "craft queue" or "sniper") .. ": no amount for " .. Name(ask.key) .. ".")
        return
    end
    if ask.items then
        local ok, why
        if ask.queue then ok, why = ask.queue(math_floor(n)) else ok, why = FM.SnipeMaterials(ask.key, ask.from, math_floor(n), ask.mode, ask.tab, ask.crafter, ask) end
        if ok then CloseAmount() else ShowNote(why .. ".") end
        return
    end
    CloseAmount()
    FM.SnipeFromTable(ask.key, ask.price, math_floor(n), ask.mode, nil, ask.resume)
end

local function CreateAmount()
    local f = CreateFrame("Frame", AMOUNT_NAME, UIParent, "BasicFrameTemplateWithInset")
    if FM.LayerGuest then FM.LayerGuest(f) end
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
    f:SetFrameStrata("FULLSCREEN_DIALOG") -- above both windows, also at "Above all windows" (DIALOG, ui/Layers.lua)
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    if f.CloseButton then f.CloseButton:SetScript("OnClick", CloseAmount) end -- the X, as Esc
    if type(f.TitleText) == "table" and f.TitleText.SetText then f.TitleText:SetText("") end
    f.title = Text(f, "GameFontNormal", "TOP", 0, -6)
    if f.title.SetWordWrap then f.title:SetWordWrap(false) end
    FM.FitTip(f.title)
    f.label = Text(f, "GameFontHighlight", "TOPLEFT", 22, -40)
    local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    box:SetSize(80, 22)
    box:SetPoint("LEFT", f.label, "RIGHT", 14, 0)
    box:SetAutoFocus(false)
    box:SetNumeric(true) -- digits only
    box:SetMaxLetters(5) -- the sniper's most, 99,999
    box:SetJustifyH("RIGHT")
    box:SetTextInsets(0, 4, 0, 0)
    box:SetScript("OnEnterPressed", SubmitAmount)
    box:SetScript("OnEscapePressed", CloseAmount)
    box:SetScript("OnTextChanged", function(_, typed) if typed then ShowNote(nil) end end) -- another number: not judged yet
    f.box = box
    f.note = Text(f, "GameFontHighlightSmall", "TOPLEFT", 22, -62)
    f.note:SetWidth(ITEMS_WIDTH - 44)
    f.note:SetJustifyH("LEFT")
    f:SetScript("OnHide", function(self) self.ask = nil end)
    -- Esc closes it also when the box lost its focus
    tinsert(UISpecialFrames, AMOUNT_NAME) -- guide: snipe.amount
    FM.LayoutWindow(f)
    f:Hide()
    return f
end

-- Open for what ask says, the number in the box (nil: empty)
local function Ask(ask, label, number)
    if not amount then amount = CreateAmount() end
    amount.ask = ask
    amount:SetWidth(ask.items and ITEMS_WIDTH or WIDTH)
    amount.title:SetWidth((ask.items and ITEMS_WIDTH or WIDTH) - 56) -- (the X beside it)
    amount.title:SetText(QualityName(ask.key))
    amount.label:SetText(label)
    amount.box:SetText(number and tostring(number) or "")
    ShowNote(nil)
    FM.WindowScaleApply(amount, "sniper") -- as large as the sniper window (FRV-597)
    amount:Show()
    amount:Raise()
    amount.box:SetFocus()
    if number and amount.box.HighlightText then amount.box:HighlightText() end -- a number typed replaces it
end

-- Ask for the max units of an item without a plan (FRV-506): price = the path's buyout, mode = FM.SnipeFromTable's
-- ("add" or "restart"), resume = a paused snipe of it snipes again once it is added (a watch's "Snipe at")
function FM.SnipeAskAmount(key, price, mode, resume)
    if type(key) ~= "string" then return end
    Ask({ key = key, price = price, mode = mode, resume = resume }, "Amount")
end

-- Ask how many items to make of a craft's row (FRV-1233): from = FM.AddPickFrom's ("craft" or "learn"), mode as above, tab =
-- the id of the tab clicked (its price threshold), number = the box's number to start with (a Level up stretch's), crafter =
-- whose recipe it is (its route's character, nil: any)
function FM.SnipeAskItems(key, from, mode, tab, number, crafter)
    if type(key) ~= "string" then return end
    if not FM.SniperEnabled() then return FM.PrintPartOff("sniper") end
    Ask({ key = key, items = true, from = from, mode = mode, tab = tab, crafter = crafter }, "Items to make", number)
end

-- Ask how many items to make of a recipe for the craft queue (FRV-1306): queue(n) queues them, false and why keeps the window
function FM.QueueAskItems(key, queue)
    Ask({ key = key, items = true, queue = queue }, "Items to make")
end

-- The item the Amount dialog asks for, nil while it is closed (the tests)
function FM.SnipeAmountAsked()
    return amount and amount:IsShown() and amount.ask or nil
end

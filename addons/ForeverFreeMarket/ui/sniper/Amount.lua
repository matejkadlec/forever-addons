local _, FM = ...

-- The Amount dialog, which asks for the max units of an item sent to the sniper without a plan (FRV-506)
local SW = FM.SniperWindow

local type = type
local tonumber = tonumber
local math_floor = math.floor

local Name, Text, QualityName = SW.Name, SW.Text, SW.QualityName

---------------------------------------------------------------- the Amount dialog (FRV-506)

-- An item without a plan sent to the sniper (the marketplace's Shift+click and Snipe entry of a row that sends no units,
-- a watch's "Snipe at", a pick without AH purchases; scan/sniper/List.lua FM.SnipeFromTable) while "After adding an item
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
    if FM.LayerGuest then FM.LayerGuest(f) end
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

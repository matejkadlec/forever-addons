local _, FM = ...

-- The frames of Selling's bar with their tooltips, Refresh and the listings panel
-- (what the files of ui/sell/ share: the first of these, Rows.lua)

local type = type
local ipairs = ipairs
local tonumber = tonumber
local string_format = string.format

local SP = FM.SellParts
local HOURS, LENGTHS, PRICE_NAME, BID_NAME, Shows, S, Held = SP.HOURS, SP.LENGTHS, SP.PRICE_NAME, SP.BID_NAME, SP.Shows, SP.S, SP.Held
local Location, Hours, LengthWhy, RowOf, MaxUnits, SETS_PRICE, UpdateBar = SP.Location, SP.Hours, SP.LengthWhy, SP.RowOf, SP.MaxUnits, SP.SETS_PRICE, SP.UpdateBar
local Check, PostClicked, AskOpen = SP.Check, SP.PostClicked, SP.AskOpen

local POST_TIP = "Posts the selected row at the AH with these units, price and length. Its price is checked once when you select it, the line under the bar says how long ago; Refresh over the listings checks it again. Never in combat. A price that was filled in for you and is under what the units cost you is never posted by one click: the button then reads Check price. A price under half the cheapest listing, or an estimate you did not change, asks once more; a single item under 1s and a price under what a vendor pays are refused."

local DEPOSIT_X = 352 -- where Deposit starts in the bar, right of its message

---------------------------------------------------------------- the bar's frames

local function Text(parent, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- The bar under the list (geo: x, y of its top left in the table frame, w): line 1 the item, Units with its box and Max,
-- Price, Length and the button, line 2 what the button does or the last post's message, right of it Deposit, You get and
-- Profit of what line 1 holds (FRV-731). Its parts fill the 762 px of Selling's page (FRV-808). With the starting bid on
-- (FRV-810) line 2 of an item sold per auction starts with the Bid box, the message right of it
function FM.SellCreateBar(f, geo)
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", geo.x, geo.y)
    bar:SetSize(geo.w, 44)
    local line = bar:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.15)
    line:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
    line:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
    line:SetHeight(1)

    bar.title = Text(bar, "GameFontHighlight")
    bar.title:SetPoint("LEFT", bar, "TOPLEFT", 4, -12)
    bar.title:SetWidth(166)

    local unitsLabel = Text(bar, "GameFontNormalSmall")
    unitsLabel:SetText("Units")
    unitsLabel:SetPoint("LEFT", bar, "TOPLEFT", 176, -12)
    local units = FM.NumberBox(bar, 5)
    units:SetSize(58, 20) -- (5 digits)
    units:SetJustifyH("RIGHT")
    units:SetTextInsets(0, 4, 0, 0)
    FM.AHInput(units)
    units:SetPoint("LEFT", unitsLabel, "RIGHT", 8, 0)
    units:HookScript("OnTextChanged", function(self, userInput)
        if not (userInput and S.form) then return end
        S.form.units = tonumber(self:GetText()) or 0
        S.armed = nil
        UpdateBar()
    end)
    bar.units = units
    -- all units again: as many as the bags hold and one post takes
    local max = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    max:SetSize(44, 20)
    max:SetPoint("LEFT", units, "RIGHT", 4, 0)
    max:SetText("Max")
    max:SetScript("OnClick", function()
        local form = S.form
        local n = form and not S.confirm and MaxUnits(form.id, Location(form.id)) or 0
        if n < 1 then return end
        form.units = n
        S.armed = nil
        units:ClearFocus()
        UpdateBar()
    end)
    max:SetMotionScriptsWhileDisabled(true)
    bar.max = max

    local priceLabel = Text(bar, "GameFontNormalSmall")
    priceLabel:SetText("Price")
    priceLabel:SetPoint("LEFT", bar, "TOPLEFT", 326, -12)
    local price = CreateFrame("Frame", PRICE_NAME, bar, "MoneyInputFrameTemplate")
    price:SetPoint("LEFT", priceLabel, "RIGHT", 10, 0)
    if MoneyInputFrame_SetOnValueChangedFunc then
        MoneyInputFrame_SetOnValueChangedFunc(price, function()
            if not S.form or not FM.MoneyInput then return end
            -- also called for what UpdateBar writes into the boxes, after the write: that is no typed price
            local value = FM.MoneyInput.Read(price)
            if value == (S.form.price or 0) then return end
            S.form.price = value
            S.form.priceSet = true
            -- typed by you, with the cursor in a box: a price of your own is not asked about (FRV-1232)
            S.form.typed = S.form.typed or FM.MoneyInput.Focused(price)
            S.armed = nil
            UpdateBar()
        end)
    end
    bar.price = price

    local bidLabel = Text(bar, "GameFontNormalSmall")
    bidLabel:SetText("Bid")
    bidLabel:SetPoint("LEFT", bar, "TOPLEFT", 4, -33)
    bar.bidLabel = bidLabel
    local bid = CreateFrame("Frame", BID_NAME, bar, "MoneyInputFrameTemplate")
    bid:SetPoint("LEFT", bidLabel, "RIGHT", 10, 0)
    if MoneyInputFrame_SetOnValueChangedFunc then
        MoneyInputFrame_SetOnValueChangedFunc(bid, function()
            if not S.form or not FM.MoneyInput or not bid:IsShown() then return end
            -- (also called for what UpdateBar writes: the form holds that already)
            local value = nil
            if not FM.MoneyInput.Empty(bid) then value = FM.MoneyInput.Read(bid) end
            if value == S.form.bid then return end
            S.form.bid, S.armed = value, nil
            UpdateBar()
        end)
    end
    bidLabel:Hide()
    bid:Hide()
    bar.bid = bid

    local length = CreateFrame("DropdownButton", nil, bar, "WowStyle1DropdownTemplate")
    length:SetWidth(96)
    length:SetPoint("LEFT", bar, "TOPLEFT", 550, -12)
    if length.SetupMenu then
        length:SetupMenu(function(_, root)
            local function IsSelected(d) return S.form ~= nil and S.form.duration == d end
            local function SetSelected(d)
                if not S.form then return end
                S.form.duration, S.form.lengthSet = d, true
                S.armed = nil
                UpdateBar()
            end
            for _, d in ipairs(LENGTHS) do root:CreateRadio(HOURS[d] .. " hours", IsSelected, SetSelected, d) end
        end)
        length:SetSelectionText(function() return S.form and (HOURS[S.form.duration] .. " hours") or "Length" end)
    end
    bar.length = length

    -- a label and its value in a frame of their own (for the tooltip), at x, w wide
    local function Value(x, w, label)
        local cell = CreateFrame("Frame", nil, bar)
        cell:SetPoint("LEFT", bar, "TOPLEFT", x, -33)
        cell:SetSize(w, 18)
        cell:EnableMouse(true)
        local name = Text(cell, "GameFontNormalSmall")
        name:SetText(label)
        name:SetPoint("LEFT", cell, "LEFT", 0, 0)
        local value = Text(cell, "GameFontHighlight")
        value:SetPoint("LEFT", name, "RIGHT", 6, 0)
        value:SetPoint("RIGHT", cell, "RIGHT", 0, 0)
        return value, cell
    end
    local depositCell, getCell, profitCell
    bar.deposit, depositCell = Value(DEPOSIT_X, 128, "Deposit")
    bar.get, getCell = Value(486, 134, "You get")
    bar.profit, profitCell = Value(626, 134, "Profit")

    local post = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    post:SetSize(108, 22)
    post:SetPoint("RIGHT", bar, "TOPRIGHT", -2, -12)
    post:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    post:SetScript("OnClick", function(_, button)
        if button == "RightButton" then return AskOpen() end -- guide: sell.check
        PostClicked() -- guide: sell.post
    end)
    post:SetMotionScriptsWhileDisabled(true)
    bar.post = post

    bar.line = Text(bar)
    bar.line:SetPoint("LEFT", bar, "TOPLEFT", 4, -33)
    bar.line:SetPoint("RIGHT", depositCell, "LEFT", -8, 0)
    bar.lineEnd = DEPOSIT_X - 8 -- (where it ends in the bar: FM.LargerText's room)
    FM.FitTip(bar.title)
    FM.FitTip(bar.line)

    -- tooltips: all with Shift (FRV-186, the buttons since FRV-937)
    local function Tip(widget, title, text, kind, hint)
        FM.TableTipHook(widget, function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(title)
            GameTooltip:AddLine(type(text) == "function" and text() or text, 1, 1, 1, true)
            if hint then FM.HintLine(GameTooltip, hint(), 0.6, 0.6, 0.6) end
            GameTooltip:Show()
        end, kind)
    end
    Tip(units, "Units", "How many units to post: all you hold in your bags by default.", "shift")
    Tip(max, "Max", function()
        local form = S.form
        if not form then return "All units in your bags." end
        local held = Held(form.id)
        local n, all = MaxUnits(form.id, Location(form.id)), held and held.units or 0
        if n < all then return string_format("%s of the %s in your bags: one post takes no more.", FM.FormatCount(n), FM.FormatCount(all)) end
        return "All " .. FM.FormatCount(n) .. " in your bags."
    end, "shift")
    Tip(depositCell, "Deposit", "What listing these units for this length costs, back when they sell.", "shift")
    Tip(getCell, "You get", "These units at this price, after the AH's 5% cut.", "shift")
    Tip(profitCell, "Profit", "You get less the gold these units cost you; \"-\" while that is not known.", "shift")
    for _, box in ipairs(FM.MoneyInput and FM.MoneyInput.Boxes(price) or {}) do
        FM.AHInput(box)
        Tip(box, "Price", "The price per unit: List at by default, from the check of the price when you select the row, until you type one.", "shift")
    end
    for _, box in ipairs(FM.MoneyInput and FM.MoneyInput.Boxes(bid) or {}) do
        FM.AHInput(box)
        Tip(box, "Bid", "The starting bid per item, under the price: the price stays the buyout. Empty: no bids, a buyout only.", "shift")
    end
    Tip(length, "Length", function()
        local row = S.form and RowOf(S.form.id)
        return "How long the auction runs: the row's Length until you choose one here. A longer one costs a higher deposit."
            .. (row and ("\n" .. Hours(row.duration) .. ": " .. LengthWhy(row)) or "")
    end, "shift")
    FM.TableTipHook(post, function(self)
        local doubt = S.doubt
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if doubt then
            GameTooltip:AddLine("Check price")
            GameTooltip:AddLine(doubt.tip, 1, 1, 1, true)
            GameTooltip:AddLine("Change the price, or right-click to sell at this price anyway.", 1, 1, 1, true)
        else
            GameTooltip:AddLine("Post")
            GameTooltip:AddLine(POST_TIP, 1, 1, 1, true)
            if FM.AHKeyHint then FM.HintLine(GameTooltip, FM.AHKeyHint(), 0.6, 0.6, 0.6) end
        end
        GameTooltip:Show()
    end, function() return S.doubt and "hover" or "shift" end) -- (why it does not post shows without Shift)
    bar:HookScript("OnHide", FM.SellAskDrop)
    bar:Hide()
    S.bar = bar
    return bar
end

-- Refresh: the selected row's price is checked again, also a fresh one
function FM.SellCheckAgain()
    if not S.selected then return end
    Check(S.selected, true)
    UpdateBar()
end

-- The listings panel right of the table (geo: x, top, bottom, w in the table frame; ui/Listings.lua)
function FM.SellCreatePanel(f, geo)
    S.panel = FM.ListingsPanel(f, geo, { cols = { 4, 96, 160 }, othersW = 205, takes = SETS_PRICE, foot = 18,
        Click = FM.SellLineClick, Tip = FM.SellLineTip, refreshTip = "Checks the selected item's price at the Auction House again now.",
        Item = function() return FM.AHRowItem(RowOf(S.selected)) end, Refresh = FM.SellCheckAgain })
    return S.panel
end

-- "Show ignored (5)" above the panel's Refresh: the items removed from Selling (FRV-1342), in the dialog of item lists
function FM.SellCreateIgnored(f, geo)
    local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    b:SetSize(130, 22)
    b:SetPoint("RIGHT", f, "TOPLEFT", 14 + geo.w, geo.searchY)
    b:SetScript("OnClick", function() FM.ItemListOpen("sell") end) -- guide: sell.ignored
    FM.TableTipHook(b, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Show ignored")
        GameTooltip:AddLine("The items you removed from Selling: bring one back, add others, export or import the list. Your Ignored list (Items) is another one: its items stay on Selling.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift")
    S.ignored = b
end

-- The page was drawn (ui/table/Render.lua): the bar and the panel with it
function FM.SellShowBar()
    if not S.bar then return end
    if S.ignored then S.ignored:SetText("Show ignored (" .. FM.FormatCount(FM.ItemListCount("sell")) .. ")") end
    S.bar:Show()
    if S.panel then S.panel:Show() end
    -- selected while another page showed, and Blizzard's Sell page got no answer for it: checked now, once
    if S.check and S.check.late and S.check.id == S.selected and Shows() then Check(S.selected) end
    UpdateBar()
end

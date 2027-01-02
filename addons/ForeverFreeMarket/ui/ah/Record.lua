local _, FM = ...

-- The record of the last minutes at the Auction House (FRV-1042, core/Record.lua) on our three pages: which of their buttons
-- are heard, and the red dot in their corner that saves one, as /ffm record does.
--   * A button is heard by its PreClick: that runs before its OnClick, so the click's line comes before the call it makes. A
--     disabled one gets no click: its OnMouseDown tells (not yet verified in game that it gets that one)
--   * The action key runs a button's OnClick by itself (ui/ah/ActionKey.lua) and says so with FM.RecordKey
--   * The rows, the listing lines and the ban icons are made as they are needed: they tell it in their own click

local pairs = pairs
local pcall = pcall
local type = type

local CIRCLE_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local DOT = 10 -- px

local heard = {} -- button -> function(how, on) that writes its line

local function KeyOfRow(id)
    local held = id and FM.SellHeld(id)
    return held and held.key
end

-- What a click on a button is about: the item's key, the auction's ID, whether to ask if the client knows that auction
local function Bought()
    local U = FM.buyState
    local p = FM.PurchasePending()
    local offer = U.offer
    return U.selKey, p and p.auctionID or offer and offer.auction and offer.auction.auctionID, true
end
local function Bid()
    local U = FM.buyState
    local offer = U.bidOffer
    return U.selKey, offer and offer.auction.auctionID or U.bid and U.bid.id, true
end
local function Selected() return FM.buyState.selKey end
local function Posted() return KeyOfRow(FM.sellState.selected) end

-- Writes a line for every click on a button of a tab, with the label it has then (or a fixed one). of: what it is about
function FM.RecordButton(button, tab, of, label)
    if not button or heard[button] then return end
    local function Say(how, on)
        local ok, item, auctionID, ask = true, nil, nil, nil
        if of then ok, item, auctionID, ask = pcall(of) end
        if not ok then item, auctionID, ask = nil, nil, nil end
        local known
        if on and ask and type(auctionID) == "number" then known = FM.AuctionKnown(auctionID) end
        FM.RecordClick(tab, label or button:GetText(), on, how, item, auctionID, known)
    end
    heard[button] = Say
    button:HookScript("PreClick", function(_, mouse) Say(mouse, true) end)
    button:HookScript("OnMouseDown", function(self, mouse)
        if not self:IsEnabled() then Say(mouse, false) end
    end)
end

-- The action key presses a button
function FM.RecordKey(button)
    local Say = heard[button]
    if Say then Say("key", true) end
end

-- A click on a row of the table: its tab's, when that is one of ours here
function FM.RecordRow(tab, click, row)
    if tab ~= "buy" and tab ~= "sell" and tab ~= "auctions" then return end
    FM.RecordClick(tab, "a row", true, click, row.key, type(row.aid) == "string" and FM.Dec(row.aid) or nil)
end

-- A click on a line of a listings panel (ui/Listings.lua)
function FM.RecordLine(line, mouse)
    local tab = FM.AHPageShown()
    if tab ~= "buy" and tab ~= "sell" then return end
    local item = tab == "buy" and Selected() or tab == "sell" and Posted() or nil
    FM.RecordClick(tab, "a listing" .. (line and line.unit and " at " .. FM.FormatMoney(line.unit) or ""), true, mouse, item, line and line.auctionID)
end

-- The buttons of each page: function(the page's frame) -> { button, of, label }, ...
local BUTTONS = {
    buy = function(f)
        local bar, controls = f.buyBar, f.buyControls
        return { { bar.buy, Bought }, { bar.bid, Bid }, { bar.openAH, Selected }, { controls.searchButton }, { controls.checkAll },
            { f.buyPanel.refresh, Selected } }
    end,
    sell = function(f)
        local S = FM.sellState
        return { { S.bar.post, Posted }, { S.bar.max, Posted }, { S.ignored }, { f.sellPanel.refresh, Posted } }
    end,
    auctions = function()
        local bar = FM.auctionsCancelState.bar
        return { { bar.scan }, { bar.next } }
    end,
}

-- The red dot in the page's bottom right corner
local function CreateDot(f)
    local b = CreateFrame("Button", nil, f)
    b:SetSize(16, 16)
    b:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 8)
    for i, color in ipairs({ { 0, 0, 0, 0.8 }, { 0.85, 0.15, 0.15, 1 } }) do
        local dot = b:CreateTexture(nil, "ARTWORK", nil, i)
        dot:SetTexture("Interface\\Buttons\\WHITE8X8")
        dot:SetVertexColor(color[1], color[2], color[3], color[4])
        dot:SetSize(DOT + 4 - 2 * i, DOT + 4 - 2 * i)
        dot:SetPoint("CENTER", b, "CENTER", 0, 0)
        local mask = b:CreateMaskTexture()
        mask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(dot)
        dot:AddMaskTexture(mask)
    end
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    b:SetScript("OnClick", function() FM.RecordCommand() end) -- guide: ah.record
    FM.TableTipHook(b, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Record")
        GameTooltip:AddLine("Something went wrong here? Click right after it: your last minutes at the Auction House are saved (your clicks, what was asked, what the Auction House answered, what the tabs said), for a report of the problem. The same as /ffm record.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift")
    return b
end

-- A page was made (ui/ah/Host.lua)
function FM.RecordPage(id, view)
    local f = view.frame
    for _, b in pairs(BUTTONS[id] and BUTTONS[id](f) or {}) do FM.RecordButton(b[1], id, b[2], b[3]) end
    f.record = CreateDot(f)
    f:HookScript("OnShow", function() FM.RecordPageShown(id, true) end)
    f:HookScript("OnHide", function() FM.RecordPageShown(id, false) end)
end

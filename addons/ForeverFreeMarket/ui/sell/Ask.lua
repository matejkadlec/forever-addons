local _, FM = ...

-- "Are you sure?" (FRV-1232): a right-click on Selling's "Check price" asks whether to post at a price the AddOn filled in
-- that is under what the units cost you (Post.lua, Doubt), once more and with the numbers
-- (what the files of ui/sell/ share: the first of these, Rows.lua)
--   * a window of the AddOn's own, never one of Blizzard's shared popups (StaticPopup), as ui/ShareAsk.lua
--   * Confirm posts from its own click (the post calls need a real one) exactly what the window shows; the AH's own question,
--     when it has one, is the bar's Confirm as after Post
--   * no key confirms; Back and Esc close it. It reads Esc itself: the game's own list of windows (UISpecialFrames) closes the
--     Auction House and the bags with it
--   * it closes by itself, and nothing is posted, as soon as anything it shows is not so any more: another row, price, length,
--     bid or number of units, the stack gone from its slot, the cost, a check that runs, a fight, the page or the AH closed.
--     While the AH is busy it stays and Confirm is grey

local CreateFrame = CreateFrame
local ipairs = ipairs
local type = type
local math_ceil = math.ceil
local string_format = string.format

local SP = FM.SellParts
local S, Held, Stack, Location, Holds, Hours, QualityName = SP.S, SP.Held, SP.Stack, SP.Location, SP.Holds, SP.Hours, SP.QualityName
local Kind, TakesBid = SP.Kind, SP.TakesBid
local PostState, UpdateBar, BUSY, SendPost, Clicked, Word = SP.PostState, SP.UpdateBar, SP.BUSY, SP.SendPost, SP.Clicked, SP.Word

local NAME = "ForeverMarketSellAsk"
local WIDTH = 380
local PAD = 18
local BUTTON_W, BUTTON_H = 120, 24

local window
local asked -- what the window shows: { id, key, units, price, duration, bid, bag, slot, link, text }; nil while it is closed

-- What a right-click now would ask, nil without a row or its stack
local function Question(doubt)
    local form, held = S.form, Held(S.selected)
    local stack = held and Stack(held)
    if not (form and stack and form.id == held.id) then return nil end
    local bid = TakesBid(Kind(held.key, Location(held.id))) and form.bid or nil
    return { id = held.id, key = held.key, units = form.units, price = form.price, duration = form.duration, bid = bid,
        bag = stack.bag, slot = stack.slot, link = held.variants and form.link or nil,
        text = string_format("%s x %s at %s each%s for %s.\n%s", FM.FormatCount(form.units), QualityName(held.key, held.name),
            FM.FormatMoney(form.price), bid and (", bids from " .. FM.FormatMoney(bid)) or "", Hours(form.duration),
            doubt.ask) }
end

local FIELDS = { "id", "units", "price", "duration", "bid", "bag", "slot", "link" }

-- Whether all the window shows is still so: "yes", "busy" (it is, and the AH takes nothing this moment) or nil
local function Still(kind, why, doubt)
    local busy = kind == "off" and why == BUSY
    if not busy and kind ~= "check" then return nil end
    local now = Question(doubt or { ask = "" })
    if not now or S.confirm then return nil end
    for _, field in ipairs(FIELDS) do
        if now[field] ~= asked[field] then return nil end
    end
    if not Holds(Location(asked.id), asked.key, nil, asked.link, asked.bag, asked.slot) then return nil end
    if busy then return "busy" end
    return now.text == asked.text and "yes" or nil -- (what they cost you)
end

function FM.SellAskClose()
    asked = nil
    if window then window:Hide() end
end

-- The bar was drawn (Draw.lua) with this state of its button
function FM.SellAskFollow(kind, why, doubt)
    if not asked then return end
    local still = Still(kind, why, doubt)
    if not still then return FM.SellAskClose() end
    window.confirm:SetEnabled(still == "yes")
end

local function Confirm()
    if not asked then return end
    Clicked()
    UpdateBar() -- (your bags and the price as they are now: it closes the window when they are not what it shows)
    local kind, _, why, _, doubt = PostState()
    local still = asked and Still(kind, why, doubt)
    if still == "busy" then return Word(FM.AH_BUSY_CLICK) end
    FM.SellAskClose()
    if not still then return Word("Not posted: what the window showed has changed.") end
    S.word = nil
    SendPost()
end

local function Create()
    local w = CreateFrame("Frame", NAME, UIParent, "TooltipBackdropTemplate")
    w:Hide()
    if FM.OpaqueBack then FM.OpaqueBack(w) end
    w:SetSize(WIDTH, 150)
    w:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    w:SetFrameStrata("DIALOG")
    w:SetToplevel(true)
    w:SetClampedToScreen(true)
    w:EnableMouse(true)

    w.title = w:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    w.title:SetPoint("TOP", w, "TOP", 0, -PAD)
    w.title:SetText("Are you sure?")
    w.text = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.text:SetPoint("TOPLEFT", w, "TOPLEFT", PAD, -PAD - 28)
    w.text:SetWidth(WIDTH - 2 * PAD)
    w.text:SetJustifyH("LEFT")
    w.text:SetWordWrap(true)

    w.back = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    w.back:SetPoint("BOTTOMRIGHT", w, "BOTTOM", -8, PAD - 2)
    w.back:SetText("Back")
    w.back:SetScript("OnClick", FM.SellAskClose)
    w.confirm = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    w.confirm:SetPoint("BOTTOMLEFT", w, "BOTTOM", 8, PAD - 2)
    w.confirm:SetText("Confirm")
    w.confirm:SetScript("OnClick", Confirm)
    for _, button in ipairs({ w.back, w.confirm }) do button:SetSize(BUTTON_W, BUTTON_H) end

    -- Esc is the window's, every other key goes on to the game (never in a fight, where the window does not show)
    w:EnableKeyboard(true)
    w:SetPropagateKeyboardInput(true)
    w:SetScript("OnKeyDown", function(self, key) -- guide: window.esc
        if InCombatLockdown() then return end
        self:SetPropagateKeyboardInput(key ~= "ESCAPE")
        if key == "ESCAPE" then FM.SellAskClose() end
    end)
    FM.LayoutWindow(w) -- its texts are looked at like the other windows' (core/FitText.lua)
    return w
end

-- A right-click on the button: asks while it reads Check price, does nothing otherwise
local function AskOpen()
    local kind, _, _, _, doubt = PostState()
    local question = kind == "check" and Question(doubt)
    if not question then return end
    Clicked()
    window = window or Create()
    asked = question
    window.text:SetText(question.text)
    window.confirm:SetEnabled(true)
    window:Show()
    -- the text's height is known once it is shown
    local height = window.text:GetStringHeight()
    if type(height) == "number" and not FM.IsSecret(height) and height > 0 then
        window:SetHeight(math_ceil(PAD + 28 + height + 20 + BUTTON_H + PAD))
    end
    UpdateBar()
end

FM.On("PLAYER_REGEN_DISABLED", FM.SellAskClose) -- (InCombatLockdown is not true yet)

-- The window's frame, nil until it was up (the tests)
function FM.SellAskFrame()
    return window
end

-- Handed on to the files after this one
SP.AskOpen = AskOpen

local _, FM = ...

-- The dialog that offers the deal for shared market data (FRV-1171; the answer: share/Consent.lua, the text:
-- FM.GUIDE.shareAsk in core/Guide.lua), once per account:
--   * a window of the AddOn's own, never one of Blizzard's shared popups (StaticPopup), whose frames AddOns taint
--   * some seconds after the first loading screen, never in a fight, over the tour (its welcome included) or while the
--     marketplace is off: it waits for the end, and goes away and comes back when one of them starts while it is up
--   * two buttons of the same size, none preselected, no key answers it
--   * Esc closes it without an answer: nothing is shared, and it comes again at the next login or /reload

local CreateFrame = CreateFrame
local ipairs = ipairs
local type = type
local math_ceil = math.ceil

local NAME = "ForeverMarketShareAsk"
local WIDTH = 460
local PAD = 18
local BUTTON_W, BUTTON_H = 150, 24
local FIRST_LOOK = 8 -- seconds after the loading screen; a new install's tour welcome comes after 6
local LOOK = 2 -- seconds between two looks while it waits or is up

local dialog
local asked = false -- it was up since the login
local fighting = false -- from PLAYER_REGEN_DISABLED on, when InCombatLockdown is not true yet

local function Create()
    local w = CreateFrame("Frame", NAME, UIParent, "TooltipBackdropTemplate")
    w:Hide()
    if FM.OpaqueBack then FM.OpaqueBack(w) end
    w:SetSize(WIDTH, 300)
    w:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    w:SetFrameStrata("DIALOG")
    w:SetToplevel(true)
    w:SetClampedToScreen(true)
    w:SetMovable(true)
    w:EnableMouse(true)
    w:RegisterForDrag("LeftButton")
    w:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
    w:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

    w.title = w:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    w.title:SetPoint("TOP", w, "TOP", 0, -PAD)
    w.title:SetText(FM.GUIDE.shareAsk.title)
    w.text = w:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.text:SetPoint("TOPLEFT", w, "TOPLEFT", PAD, -PAD - 28)
    w.text:SetWidth(WIDTH - 2 * PAD)
    w.text:SetJustifyH("LEFT")
    w.text:SetWordWrap(true)
    w.text:SetText(FM.ShareAskText())

    -- the same size and look for both, at the same distance from the middle
    w.yes = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    w.yes:SetPoint("BOTTOMRIGHT", w, "BOTTOM", -8, PAD - 2)
    w.yes:SetText(FM.GUIDE.shareAsk.yes)
    w.yes:SetScript("OnClick", function() FM.SetShareAnswer(true) end)
    w.no = CreateFrame("Button", nil, w, "UIPanelButtonTemplate")
    w.no:SetPoint("BOTTOMLEFT", w, "BOTTOM", 8, PAD - 2)
    w.no:SetText(FM.GUIDE.shareAsk.no)
    w.no:SetScript("OnClick", function() FM.SetShareAnswer(false) end)
    for _, button in ipairs({ w.yes, w.no }) do button:SetSize(BUTTON_W, BUTTON_H) end

    tinsert(UISpecialFrames, NAME) -- guide: window.esc
    return w
end

local function Shown()
    return dialog ~= nil and dialog:IsShown() and true or false
end

local function Open()
    dialog = dialog or Create()
    dialog:Show()
    -- the text's height is known once it is shown
    local height = dialog.text:GetStringHeight()
    if type(height) == "number" and not FM.IsSecret(height) and height > 0 then
        dialog:SetHeight(math_ceil(PAD + 28 + height + 20 + BUTTON_H + PAD))
    end
end

-- Whether the tour has the screen: its welcome is due or up, it runs (also while it waits for a window), or a step is shown
local function TourUp()
    local tour = FM.Tour and FM.Tour()
    if tour and (tour.state == "new" or tour.state == "active") then return true end
    return FM.TourBubble ~= nil and FM.TourBubble.Shown()
end

local function MustWait()
    return fighting or InCombatLockdown() or not FM.MarketEnabled() or TourUp()
end

-- One look: ask, wait, or take the question away while something it must not cover is there. The looks end with an
-- answer, or when the player closed it
local function Look()
    if FM.ShareAnswer() then return end
    if MustWait() then
        if Shown() then
            dialog:Hide()
            asked = false
        end
    elseif not asked then
        asked = true
        Open()
    elseif not Shown() then
        return
    end
    C_Timer.After(LOOK, Look)
end

-- Answered, in the dialog or in the settings
function FM.ShareAskClose()
    if dialog then dialog:Hide() end
end

local entered = false
FM.On("PLAYER_ENTERING_WORLD", function()
    if entered then return end
    entered = true
    C_Timer.After(FIRST_LOOK, Look)
end)

FM.On("PLAYER_REGEN_DISABLED", function()
    fighting = true
    if Shown() then
        dialog:Hide()
        asked = false
    end
end)
FM.On("PLAYER_REGEN_ENABLED", function() fighting = false end)

-- The dialog's frame, nil until it was up (the tests)
function FM.ShareAskFrame()
    return dialog
end

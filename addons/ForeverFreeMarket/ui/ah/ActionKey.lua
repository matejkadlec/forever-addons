local _, FM = ...

-- The action key at the Auction House (FRV-505): one key presses the main button of the tab of ours that shows in its window,
-- Buy on Buying, Post on Selling and Cancel undercut on Cancelling. The key itself is the setting ahKey (core/Clicks.lua
-- FM.AHKey, Settings > Marketplace "Action key at the AH", Space by default).
--   * It is a priority override binding that clicks a hidden button, set only while one of the three pages shows at the open
--     AH and out of combat: anywhere else the key keeps its own action. FM.AHKeyApply sets and clears it (a page shown or
--     hidden, ui/ah/Host.lua; the AH, a fight, every redraw of the table once a setting changed)
--   * A press runs the shown button's own OnClick, once: the same function, guards and second press as a click. A greyed
--     button does nothing, nor does any press while a text box has the keyboard
--   * The game blocks a call the press made (ADDON_ACTION_BLOCKED naming ForeverFreeMarket): the key is off until /reload and
--     the chat says so once; the buttons go on working (trade/Purchase.lua asks FM.AHKeyBlocked)

local type = type
local ipairs = ipairs
local pcall = pcall
local string_find = string.find

local BUTTON_NAME = "ForeverMarketActionKeyButton"
local REPEAT = 1      -- a key held down that comes again within this many seconds of its last press is the same press
local BLOCK_LATE = 0.5 -- a blocked call named this long after a press is the press's

-- The calls a press can make: the ones the game takes from a click or a key press alone
local CALLS = { "StartCommoditiesPurchase", "PlaceBid", "PostItem", "PostCommodity", "ConfirmPostItem",
    "ConfirmPostCommodity", "CancelAuction" }

-- Per page: its main button, and what lets go of a post or a cancel the game blocked (nothing of it went out)
local PAGES = {
    buy = { Button = function()
        local view = FM.AHPageView("buy")
        local bar = view and view.frame.buyBar
        return bar and bar.buy
    end },
    sell = { Button = function() return FM.SellPostButton() end, Dropped = function(during)
        if not during then FM.SellPostBlocked() end -- (ui/sell/Clicks.lua sees one during its call by itself: its newest post is another)
    end },
    auctions = { Button = function() return FM.AuctionsNextButton() end, Dropped = function() FM.AuctionsCancelDropped() end },
}

local owner = CreateFrame("Frame")
local bound          -- the key the binding is on now, nil for none
local failed         -- the key the client refused (said once)
local off = false    -- a call of a press was blocked: no key until /reload
local fight = false  -- from PLAYER_REGEN_DISABLED (just before the lockdown) to PLAYER_REGEN_ENABLED
local held, downAt   -- the key is down, since its last press or repeat
local pressing       -- the page whose button a press runs now
local pressedAt, pressedPage

local function InCombat()
    local yes = InCombatLockdown and InCombatLockdown()
    return yes and not FM.IsSecret(yes) and true or false
end

-- The key the binding belongs on now, nil for none
local function Wanted()
    if off or fight or InCombat() or not PAGES[FM.AHPageShown() or ""] then return nil end
    return FM.AHKey()
end

-- Sets, moves or clears the binding; nothing when it is right already
function FM.AHKeyApply()
    local key = Wanted()
    if key == bound or InCombat() then return end -- bindings cannot change in combat: PLAYER_REGEN_ENABLED comes back here
    if bound then
        if not pcall(ClearOverrideBindings, owner) then return end
        bound, held = nil, nil
    end
    if not key then return end
    if pcall(SetOverrideBindingClick, owner, true, key, BUTTON_NAME, "LeftButton") then -- guide: ah.key
        bound = key
    elseif failed ~= key then
        failed = key
        FM.PrintError("Failed to use " .. FM.AHKeyText() .. " as the action key at the Auction House.")
    end
end

-- The key on the binding now, nil for none (the tests)
function FM.AHKeyBound()
    return bound
end

-- The line of the three buttons' tooltips that names the key, nil without one
function FM.AHKeyHint()
    local key = not off and FM.AHKeyText()
    return key and (key .. ": presses this button (Settings > Marketplace: Action key at the AH).") or nil
end

-- A post or a cancel whose call was blocked never gets an answer. during: the game said so while the press ran
local function Drop(page, during)
    local dropped = page and PAGES[page].Dropped
    if dropped then dropped(during) end
end

-- One press: the shown page's button as a click on it
local function Press()
    local page = FM.AHPageShown()
    if not PAGES[page or ""] or off or InCombat() then return end
    if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() then return end -- you are typing
    local button = PAGES[page].Button()
    if not (button and button:IsVisible() and button:IsEnabled()) then return end
    if FM.TourCovers and FM.TourCovers(button) then return end -- the guided tour explains the page (FRV-1169)
    local click = button:GetScript("OnClick")
    if not click then return end
    if FM.RecordKey then FM.RecordKey(button) end
    pressing, pressedAt, pressedPage = page, GetTime(), page
    local ok, err = pcall(click, button, "LeftButton")
    pressing = nil
    if off then Drop(page, true) end -- blocked during the call
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

local hiddenButton = CreateFrame("Button", BUTTON_NAME, UIParent)
hiddenButton:SetSize(1, 1)
hiddenButton:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -50, 50)
hiddenButton:EnableMouse(false)
hiddenButton:RegisterForClicks("AnyDown", "AnyUp")
-- The press acts, the release only ends it: a key held down buys, posts or cancels once
hiddenButton:SetScript("OnClick", function(_, _, down)
    if down == false then
        held = nil
        return
    end
    local now = GetTime()
    local again = held and now - downAt < REPEAT
    held, downAt = true, now
    if not again then Press() end
end)

-- Whether a call the game blocked came from a press of the key: made by it now, or named right after it
function FM.AHKeyBlocked(func)
    if pressing then return true end
    if not pressedAt or GetTime() - pressedAt >= BLOCK_LATE or type(func) ~= "string" then return false end
    for _, name in ipairs(CALLS) do
        if string_find(func, name, 1, true) then return true end
    end
    return false
end

local function OnBlocked(addon, func)
    if addon ~= FM.ADDON_FULL_NAME or off or not FM.AHKeyBlocked(func) then return end
    off = true
    if not pressing then Drop(pressedPage) end
    pressedAt = nil -- what is blocked from now on is a click's
    FM.AHKeyApply()
    FM.PrintError("Failed to use the action key at the Auction House: the game blocked it. It is off until /reload, the buttons go on working.")
end
FM.On("ADDON_ACTION_BLOCKED", OnBlocked)
FM.On("ADDON_ACTION_FORBIDDEN", OnBlocked)

FM.On("AUCTION_HOUSE_SHOW", FM.AHKeyApply)
FM.On("AUCTION_HOUSE_CLOSED", FM.AHKeyApply)
FM.On("PLAYER_REGEN_DISABLED", function()
    fight = true
    FM.AHKeyApply()
end)
FM.On("PLAYER_REGEN_ENABLED", function()
    fight = false
    FM.AHKeyApply()
end)

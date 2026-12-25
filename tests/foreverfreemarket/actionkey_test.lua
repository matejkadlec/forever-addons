-- ForeverFreeMarket ui/ah/ActionKey.lua: one key for Buy, Post and Cancel undercut at the Auction House (FRV-505), on a stub of
-- Blizzard's window with every file of the AddOn loaded (tests/lib/ah_window.lua).
-- Rules:
--   * the binding is there only while Buying, Selling or Cancelling shows at the open AH, out of combat; Blizzard's page,
--     Auctionator's, the AH closed, a fight and "none" clear it; another key moves it at once
--   * a press runs the shown page's button once, its release and a key held down nothing; a greyed button, a text box with the
--     keyboard and a fight nothing either
--   * a blocked call of a press: the key is off until /reload, said once, and the buttons go on buying, posting, cancelling
--   * the three buttons' tooltips name the key, not once it is off
-- Whether the game takes these calls from the key is in-game QA.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("ah_window")

local ADDON = "addons/ForeverFreeMarket"
local TABS = { { "buy", "ForeverMarket_Buy" }, { "sell", "ForeverMarket_Sell" }, { "auctions", "ForeverMarket_Auctions" } }

-- The AddOn logged in at an open Auction House. w.Key(): the key on the binding; w.Down(), w.Up(): the key pressed and
-- released as the client does it, nothing while no binding is there; w.clicks: what ran, by page
local function World(open)
    local FM, env = H.LoadAddon(ADDON, {})
    UI.Install(env)
    local w = { FM = FM, env = env, clicks = {}, queue = {} }
    env.C_Timer.After = function(delay, fn) w.queue[#w.queue + 1] = { at = env.clock + (tonumber(delay) or 0), fn = fn } end
    function w.Settle()
        for _ = 1, 100000 do
            local due
            for i, timer in ipairs(w.queue) do
                if timer.at <= env.clock then
                    due = i
                    break
                end
            end
            if not due then return end
            table.remove(w.queue, due).fn()
        end
        error("timers keep queueing new timers")
    end
    env.GetMoney = function() return 1000000 end
    env.InCombatLockdown = function() return w.lockdown == true end
    env.GetCurrentKeyBoardFocus = function() return w.focus end
    env.GetBindingText = function(key) return key == "SPACE" and "Spacebar" or key end
    for _, name in ipairs({ "IsShiftKeyDown", "IsControlKeyDown", "IsAltKeyDown" }) do env[name] = function() return false end end
    env.C_AuctionHouse = env.C_AuctionHouse or {}
    -- the client's override bindings by owner; changing them in the lockdown is an error
    local bindings = {}
    env.SetOverrideBindingClick = function(owner, priority, key, button, mouse)
        assert(not w.lockdown, "a binding set in combat")
        bindings[owner] = bindings[owner] or {}
        bindings[owner][key] = { button = button, mouse = mouse, priority = priority }
    end
    env.ClearOverrideBindings = function(owner)
        assert(not w.lockdown, "a binding cleared in combat")
        bindings[owner] = nil
    end
    function w.Key()
        local keys = {}
        for _, list in pairs(bindings) do
            for key, b in pairs(list) do
                if b.button == "ForeverMarketActionKeyButton" then
                    H.same({ b.mouse, b.priority }, { "LeftButton", true }, "a left click, over the key's own action")
                    keys[#keys + 1] = key
                end
            end
        end
        H.eq(#keys <= 1, true, "one key at most")
        return keys[1]
    end
    function w.Down() if w.Key() then UI.Fire(env.ForeverMarketActionKeyButton, "OnClick", "LeftButton", true) end end
    function w.Up() if w.Key() then UI.Fire(env.ForeverMarketActionKeyButton, "OnClick", "LeftButton", false) end end
    function w.Press()
        w.Down()
        w.Up()
    end
    for _, file in ipairs(AH.FILES) do
        local chunk = assert(loadfile(ADDON .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverFreeMarket", FM)
    end
    env.clock = FM.EPOCH + 400000 * 60
    env.FireEvent("ADDON_LOADED", "ForeverFreeMarket")
    env.FireEvent("PLAYER_LOGIN")
    w.Settle()
    function w.Click(tabId)
        UI.Fire(env.LibStub("LibAHTab-1-0"):GetButton(tabId), "OnClick")
        w.Settle()
    end
    function w.Open()
        AH.Frame(env)
        env.FireEvent("AUCTION_HOUSE_SHOW")
        w.Settle()
    end
    function w.Button(id)
        if id == "buy" then return FM.AHPageView("buy").frame.buyBar.buy end
        return id == "sell" and FM.SellPostButton() or FM.AuctionsNextButton()
    end
    -- a page of ours with its button ready to click (nothing is selected in these tests: the page's redraw greys it)
    function w.Show(tab)
        w.Click(tab[2])
        w.Button(tab[1]):GetParent():Show()
        w.Button(tab[1]):SetEnabled(true)
    end
    -- the pages' buttons count their clicks
    function w.Count()
        for _, tab in ipairs(TABS) do
            local id = tab[1]
            w.Button(id):SetScript("OnClick", function(_, mouse) w.clicks[#w.clicks + 1] = id .. ":" .. mouse end)
        end
    end
    function w.Clicks()
        local out = table.concat(w.clicks, " ")
        w.clicks = {}
        return out
    end
    function w.Said(text)
        local n = 0
        for _, line in ipairs(env.printed) do if line:find(text, 1, true) then n = n + 1 end end
        return n
    end
    if open ~= false then w.Open() end
    return w
end

H.test("action key: bound only while one of our three pages shows at the open AH", function()
    local w = World(false)
    local FM, env = w.FM, w.env
    H.eq(w.Key(), nil, "away from the AH")
    w.Open()
    H.eq(w.Key(), nil, "Blizzard's page")
    for _, tab in ipairs(TABS) do
        w.Click(tab[2])
        H.same({ FM.AHPageShown(), w.Key() }, { tab[1], "SPACE" }, tab[1])
    end
    AH.Leave(env)
    H.eq(w.Key(), nil, "Blizzard's page again")
    w.Click("ForeverMarket_Sell")
    env.AuctionHouseFrame:Hide()
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    H.eq(w.Key(), nil, "the AH closed")
    env.AuctionHouseFrame:Show()
    env.FireEvent("AUCTION_HOUSE_SHOW")
    H.eq(w.Key() ~= nil, FM.AHPageShown() ~= nil, "opened again: as the page that shows says")
    -- another AddOn's page
    local page = env.CreateFrame("Frame", nil, env.AuctionHouseFrame)
    env.LibStub("LibAHTab-1-0"):CreateTab("Other_Tab", page, "Other", "Other")
    w.Click("ForeverMarket_Buy")
    H.eq(w.Key(), "SPACE", "ours")
    w.Click("Other_Tab")
    H.eq(w.Key(), nil, "another AddOn's")
end)

H.test("action key: a fight gives the key back before the lockdown, its end takes it again", function()
    local w = World()
    local env = w.env
    w.Click("ForeverMarket_Buy")
    env.FireEvent("PLAYER_REGEN_DISABLED") -- (the client fires it just before the lockdown)
    H.eq(w.Key(), nil, "cleared")
    w.lockdown = true
    w.Click("ForeverMarket_Sell")
    H.eq(w.Key(), nil, "another page in the fight")
    w.lockdown = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(w.Key(), "SPACE", "after it")
    -- the AH closed during the fight
    env.FireEvent("PLAYER_REGEN_DISABLED")
    w.lockdown = true
    env.AuctionHouseFrame:Hide()
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    w.lockdown = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(w.Key(), nil, "closed meanwhile: not taken")
end)

H.test("action key: the setting moves it, switches it off and stays saved", function()
    local w = World()
    local FM = w.FM
    w.Click("ForeverMarket_Buy")
    FM.SetAHKey("CTRL-F")
    H.same({ w.Key(), FM.AHKeyText(), w.env.ForeverMarketDB.settings.ahKey }, { "CTRL-F", "CTRL-F", "CTRL-F" }, "another key at once")
    FM.SetAHKey(nil)
    H.same({ w.Key() or "none", FM.AHKeyText() or "none", w.env.ForeverMarketDB.settings.ahKey }, { "none", "none", "NONE" }, "off")
    w.Click("ForeverMarket_Sell")
    H.eq(w.Key(), nil, "on another page too")
    -- a reset of the settings redraws the table: the key follows
    FM.GetSettings().ahKey = "SPACE"
    FM.RefreshTable()
    H.eq(w.Key(), "SPACE", "a changed setting follows the next redraw")
    FM.GetSettings().ahKey = 5
    H.eq(FM.AHKey(), "SPACE", "a broken value is the default")
    -- a press's key: the modifiers in the order of the bindings, none for a modifier alone
    H.same({ FM.AHKeyOf("F", true, true, true), FM.AHKeyOf("SPACE"), FM.AHKeyOf("LSHIFT", false, false, true) or "none",
        FM.AHKeyOf("UNKNOWN") or "none" }, { "ALT-CTRL-SHIFT-F", "SPACE", "none", "none" }, "FM.AHKeyOf")
end)

H.test("action key: a press runs the shown page's button once, as a click", function()
    local w = World()
    local env = w.env
    w.Count()
    for _, tab in ipairs(TABS) do
        w.Show(tab)
        w.Press()
        H.eq(w.Clicks(), tab[1] .. ":LeftButton", tab[1] .. ": one press, one click")
    end
    w.Press()
    w.Press()
    H.eq(w.Clicks(), "auctions:LeftButton auctions:LeftButton", "pressed again, as fast as you like")
    -- held down: the client may send the press again and again
    w.Down()
    for _ = 1, 40 do
        env.clock = env.clock + 0.1
        w.Down()
    end
    H.eq(w.Clicks(), "auctions:LeftButton", "held for 4 seconds: once")
    w.Up()
    w.Press()
    H.eq(w.Clicks(), "auctions:LeftButton", "released: the next press counts")
    -- a release that never came (another window took it) does not swallow a later press
    w.Down()
    env.clock = env.clock + 2
    w.Down()
    H.eq(w.Clicks(), "auctions:LeftButton auctions:LeftButton", "a lost release")
    w.Up()
    w.Button("auctions"):SetEnabled(false)
    w.Press()
    H.eq(w.Clicks(), "", "a greyed button")
    w.Button("auctions"):SetEnabled(true)
    w.focus = {}
    w.Press()
    H.eq(w.Clicks(), "", "while you type")
    w.focus = nil
    w.lockdown = true
    UI.Fire(env.ForeverMarketActionKeyButton, "OnClick", "LeftButton", true)
    w.lockdown = false
    H.eq(w.Clicks(), "", "in a fight")
end)

-- Buy's button starts a purchase through trade/Purchase.lua; the game blocks the call while w.block
local function Buying(w)
    local FM, env = w.FM, w.env
    w.starts = 0
    env.C_AuctionHouse.StartCommoditiesPurchase = function()
        w.starts = w.starts + 1
        if w.block then env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverFreeMarket", "C_AuctionHouse.StartCommoditiesPurchase()") end
    end
    env.C_AuctionHouse.ConfirmCommoditiesPurchase = function() end
    env.C_AuctionHouse.CancelCommoditiesPurchase = function() end
    w.Button("buy"):SetScript("OnClick", function()
        w.out = FM.PurchaseCommodity({ key = "901", itemID = 901, units = 1, shown = 100, cap = 100, owner = "test",
            on = function(p) w.result = p.result end })
    end)
end

H.test("action key: a blocked call switches the key off until /reload, said once; the button still buys", function()
    local w = World()
    local FM, env = w.FM, w.env
    w.Count()
    Buying(w)
    w.Show(TABS[1])
    w.block = true
    w.Press()
    H.same({ w.starts, w.result, w.Key() or "none", FM.PurchaseBlocked() }, { 1, "blocked", "none", false }, "the key goes, buying stays")
    H.eq(w.Said("Failed to use the action key at the Auction House"), 1, "said")
    H.eq(FM.AHKeyHint(), nil, "no tooltip names it")
    w.Click("ForeverMarket_Sell")
    env.FireEvent("AUCTION_HOUSE_SHOW")
    FM.SetAHKey("F")
    H.eq(w.Key(), nil, "off until /reload, another key too")
    -- the button
    w.Click("ForeverMarket_Buy")
    w.block = nil
    UI.Fire(w.Button("buy"), "OnClick", "LeftButton")
    H.same({ w.starts, w.out }, { 2, true }, "a click still buys")
    FM.purchase.pending = nil
    w.block = true
    UI.Fire(w.Button("buy"), "OnClick", "LeftButton")
    H.eq(FM.PurchaseBlocked(), true, "a click that is blocked ends buying, as before")
    H.eq(w.Said("Failed to use the action key at the Auction House"), 1, "and says nothing of the key")
end)

H.test("action key: a block named right after a press is the key's, any other is not", function()
    local w = World()
    local FM, env = w.FM, w.env
    w.Count()
    w.Show(TABS[3])
    env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverFreeMarket", "C_AuctionHouse.CancelAuction()")
    H.eq(w.Key(), "SPACE", "no press before it")
    w.Press()
    env.FireEvent("ADDON_ACTION_BLOCKED", "SomeAddOn", "C_AuctionHouse.CancelAuction()")
    env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverFreeMarket", "SomeFrame:Show()")
    H.eq(w.Key(), "SPACE", "another AddOn's, and another call")
    env.clock = env.clock + 1
    env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverFreeMarket", "C_AuctionHouse.CancelAuction()")
    H.eq(w.Key(), "SPACE", "a second later")
    w.Press()
    env.clock = env.clock + 0.1
    env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverFreeMarket", "C_AuctionHouse.CancelAuction()")
    H.eq(w.Key(), nil, "right after the press")
end)

H.test("action key: the three buttons' tooltips name it", function()
    local w = World()
    local FM, env = w.FM, w.env
    local tip = {}
    env.GameTooltip = setmetatable({ AddLine = function(_, text) tip[#tip + 1] = text end },
        { __index = function() return function() end end })
    local function Names(id)
        tip = {}
        UI.Fire(w.Button(id), "OnEnter")
        local n = 0
        for _, line in ipairs(tip) do if tostring(line):find("presses this button", 1, true) then n = n + 1 end end
        return n
    end
    w.Click(TABS[1][2])
    H.eq(Names(TABS[1][1]), 0, "a button's tooltip waits for Shift (FRV-937)")
    env.IsShiftKeyDown = function() return true end
    for _, tab in ipairs(TABS) do
        w.Click(tab[2])
        H.eq(Names(tab[1]), 1, tab[1])
    end
    H.eq(FM.AHKeyHint():find("Spacebar: ", 1, true), 1, "by its name in the game")
    FM.SetAHKey(nil)
    for _, tab in ipairs(TABS) do H.eq(Names(tab[1]), 0, tab[1] .. ": no key") end
end)

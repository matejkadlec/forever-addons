local _, FM = ...

-- The Inventory actions (FRV-711, FRV-712, FRV-713; the analysis FRV-636): what a click, or a key of Options >
-- Keybindings, does on an item anywhere in the game: Open item in Forever Free Market, Add item to sniper, Show price
-- history, Open price watch. Which click runs which is core/Clicks.lua's (group "inventory", Settings > General >
-- Keybinds); here is how a click on an item is seen. Hooks only (hooksecurefunc, HookScript): the game's own clicks and
-- other AddOns' stay as they are, and nothing is written on their frames.
--   * Route A, left and right clicks with a modifier: the game's modified item click (HandleModifiedItemClick: bags,
--     bank, chat links, the character window, loot, the profession window's product, bag AddOns whose buttons use it),
--     the AH's browse list and Buy page, the profession window's reagents
--   * Route B, the middle and extra buttons, which Blizzard's item buttons do not register: GLOBAL_MOUSE_DOWN and _UP,
--     listened to only while an action has such a button. The item is the one GameTooltip shows for the frame under the
--     mouse, at the press and still there at the release
--   * never on the marketplace's own rows: their clicks are the Marketplace actions (ui/table/Actions.lua)
--   * a key acts on the item under the mouse: a marketplace row's, else the tooltip's as in route B
-- Every answer of a frame that is not ours is checked for a secret value; a secret or missing one is no item, no error.
-- The last item click is kept for /ffm status, so a frame where it does not work can be reported.

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tonumber = tonumber
local type = type

local IsSecret = FM.IsSecret

---------------------------------------------------------------- what the actions do

-- "Add item to sniper" (FRV-712): the Snipe materials dialog for an item you craft, as the two options say
-- (FM.ClickSnipesMaterials, trade/AddPick.lua), else the sniper window with the item in its add row and the cursor in
-- the price: no price and no number is chosen for you
function FM.ItemSnipe(key)
    if FM.SniperEnabled and not FM.SniperEnabled() then
        FM.PrintPartOff("sniper")
        return
    end
    local from, craft = FM.TableCraftUse(key)
    if from and FM.ClickSnipesMaterials(craft, FM.GetSettings()) then
        -- no numbers in this session yet: they are asked for, as the table opening does; the dialog waits for them
        local trade = FM.trade
        if (type(trade) ~= "table" or trade.empty or trade.rowless) and FM.EnsureTrade and FM.MarketEnabled() then FM.EnsureTrade() end
        FM.AddPickOpen(key, from, "snipe")
    elseif FM.SnipeKind(key) == "item" then
        FM.PrintError("Failed to snipe " .. FM.GetName(key) .. ": only stackable items (commodities) can be sniped.")
    else
        FM.ShowSnipe(key, "price")
    end
end

-- item: { key = the item's key as its row has it, id = its item ID as a key }. item.find returns whether the marketplace
-- opened (not while it is off or Items is hidden)
local RUN = {
    ["item.find"] = function(item) return FM.DatabaseFind(item.id) end, -- guide: item.find
    ["item.snipe"] = function(item) FM.ItemSnipe(item.id) end, -- guide: item.snipe
    ["item.history"] = function(item) FM.ShowPriceGraph(item.key) end, -- guide: item.history
    ["item.watch"] = function(item) FM.WatchOpen(item.key) end, -- guide: item.watch
}
FM.ItemClickRuns = RUN -- for the tests: every action of the group has its function

---------------------------------------------------------------- asking frames that are not ours

-- What a method of a frame returns, nil for a forbidden frame, an error or a secret value
local function Ask(frame, method)
    if IsSecret(frame) or type(frame) ~= "table" then return nil end
    if frame.IsForbidden then
        local forbidden = frame:IsForbidden()
        if IsSecret(forbidden) or forbidden then return nil end
    end
    if type(frame[method]) ~= "function" then return nil end
    local ok, a, b = pcall(frame[method], frame)
    if not ok then return nil end
    if IsSecret(a) then a = nil end
    if IsSecret(b) then b = nil end
    return a, b
end

-- The frame itself, then its parents up to the screen's root (UIParent and WorldFrame are no item's frame)
local function Root(frame)
    return frame == _G.UIParent or frame == _G.WorldFrame
end
local function Within(frame, ancestor)
    local depth = 0
    while frame and not Root(frame) and depth < 40 do
        if frame == ancestor then return true end
        frame, depth = Ask(frame, "GetParent"), depth + 1
    end
    return false
end

-- The frames under the mouse, the topmost first
local function Foci()
    local foci = GetMouseFoci and GetMouseFoci()
    if IsSecret(foci) or type(foci) ~= "table" then return {} end
    local list = {}
    for _, region in ipairs(foci) do
        if not IsSecret(region) and type(region) == "table" and not Root(region) then list[#list + 1] = region end
    end
    return list
end

-- Whether the mouse is on a tooltip's owner: on it, on a part of it, or on the frame it is a part of
local function MouseOn(owner)
    for _, region in ipairs(Foci()) do
        if Within(region, owner) or Within(owner, region) then return true end
    end
    return false
end

-- A row of the marketplace under the mouse: true and the row it shows (nil for a section heading)
local function RowUnderMouse()
    if not FM.TableRowOf then return false end
    for _, region in ipairs(Foci()) do
        local depth = 0
        while region and not Root(region) and depth < 40 do
            local is, row = FM.TableRowOf(region)
            if is then return true, row end
            region, depth = Ask(region, "GetParent"), depth + 1
        end
    end
    return false
end

-- The item GameTooltip shows for the frame under the mouse: its key and the tooltip's owner, or nil, the owner (nil
-- without one) and why there is none
local function TooltipItem()
    local tip = _G.GameTooltip
    if not Ask(tip, "IsShown") then return nil, nil, "no tooltip is shown" end
    local owner = Ask(tip, "GetOwner")
    if not owner or Root(owner) then return nil, nil, "the tooltip belongs to no button" end
    if not MouseOn(owner) then return nil, owner, "the mouse is not on the tooltip's button" end
    local _, link = Ask(tip, "GetItem")
    local key = FM.DatabaseKeyOf(link)
    if not key then return nil, owner, "the tooltip shows no item" end
    return key, owner
end

-- The item under the mouse for a key press (FRV-713): a hovered marketplace row's, else the tooltip's; nil without one
function FM.ItemUnderMouse()
    local _, row = RowUnderMouse()
    local key = row and FM.TableUI.ItemOf(row)
    if key then return { key = key, id = tostring(FM.ItemIDFromKey(key)) } end
    key = TooltipItem()
    return key and { key = key, id = key } or nil
end

-- A key of Options > Keybindings (Bindings.xml, ForeverFreeMarket.lua): the action on the item under the mouse, as its click
-- runs it. "Also apply for gear items" is no matter here: a key opens no Dressing Room
function FM.ItemKeyAction(id)
    local item = FM.ItemUnderMouse()
    if not item then
        FM.Print("No item under the mouse.")
        return
    end
    RUN[id](item)
end

---------------------------------------------------------------- the Dressing Room

-- When each Dressing Room was last opened: one that opened in the click being handled is that click's
local shownAt = {}
local function Now() return GetTime and GetTime() or 0 end

local function HookDressingRoom()
    for _, name in ipairs({ "DressUpFrame", "SideDressUpFrame" }) do
        local frame = _G[name]
        if frame and frame.HookScript and not shownAt[frame] then
            shownAt[frame] = -1
            frame:HookScript("OnShow", function(self) shownAt[self] = Now() end)
        end
    end
end

-- The Dressing Rooms this click opened
local function Opened()
    local list = {}
    for frame, at in pairs(shownAt) do
        if at == Now() and Ask(frame, "IsShown") then list[#list + 1] = frame end
    end
    return list
end

local function Dressable(key)
    if not (C_Item and C_Item.IsDressableItemByID) then return false end
    local ok, can = pcall(C_Item.IsDressableItemByID, tonumber(key))
    return ok and not IsSecret(can) and can == true
end

---------------------------------------------------------------- a click

-- The last item click, for /ffm status: { click, route, owner = the tooltip's button by name, key, action, why }
local last = nil

-- One action per click and item: two ways that see the same click (a bag AddOn's button and the game's, both routes) run
-- once
local done = { key = nil, at = nil }
local function Once(key)
    if done.key == key and done.at == Now() then return false end
    done.key, done.at = key, Now()
    return true
end

-- A click as the registry names it, with the modifiers held now
local function ClickNow(button)
    return FM.ClickOf(button, IsAltKeyDown and IsAltKeyDown(), -- guide: none, the clicks of core/Clicks.lua
        IsControlKeyDown and IsControlKeyDown(), IsShiftKeyDown and IsShiftKeyDown()) -- guide: none, the same
end

-- Whether a click is one of the game's ("CHATLINK", "DRESSUP", "EXPANDITEM"), by the click the game has for it now
local function IsGameClick(click, name)
    return GetModifiedClick ~= nil and GetModifiedClick(name) == click
end

-- A click on an item. hooked: the game handles that click right now (route A), so IsModifiedClick can be asked too
local function ItemClicked(click, action, key, hooked)
    local openedNow = Opened()
    local run, close = FM.ItemClickPlan({
        action = action.id,
        typing = FM.ChatTyping(),
        chatLink = IsGameClick(click, "CHATLINK") or hooked and FM.ChatLinkClick(),
        dressUp = IsGameClick(click, "DRESSUP") or hooked and IsModifiedClick ~= nil and IsModifiedClick("DRESSUP"), -- guide: item.find
        dressable = Dressable(key),
        gear = FM.GetSettings().clickFindGear ~= false,
        opened = openedNow[1] ~= nil,
        combat = InCombatLockdown and InCombatLockdown(),
    })
    if not run then return false end
    if not Once(key) then return true end
    local opened = RUN[action.id]({ key = key, id = key })
    -- the marketplace off or Items hidden: nothing opened, so the Dressing Room stays (the chat says why)
    if close and opened then
        for _, frame in ipairs(openedNow) do HideUIPanel(frame) end
    end
    return true
end

-- Route A: a click one of the hooks below saw; button nil: the game's own answer for the click being handled
local function Hooked(item, button)
    if not button and GetMouseButtonClicked then
        local ok, name = pcall(GetMouseButtonClicked)
        if ok and not IsSecret(name) and name ~= "" then button = name end
    end
    local click = ClickNow(button or "LeftButton")
    local action = FM.ClickActions(click, "inventory")[1]
    local key = action and FM.DatabaseKeyOf(item)
    if not key then return end
    last = { click = click, route = "the game's item click", key = key, action = action }
    if not ItemClicked(click, action, key, true) then
        last.why = FM.ChatTyping() and "the click links it to the chat" or "gear: the click is the Dressing Room's"
    end
end
FM.ItemClickHooked = Hooked -- for the tests

-- The game's modified item click: after the game's own handling
local function OnModifiedItemClick(link)
    Hooked(link)
end

-- The AH's own lists: its browse list (the item's row) and the item shown at the top of a Buy page
local ahHooked = false
local function HookAH()
    local ah = _G.AuctionHouseFrame
    if ahHooked or not ah then return end
    ahHooked = true
    local browse = ah.BrowseResultsFrame
    if browse and browse.OnBrowseResultSelected then
        hooksecurefunc(browse, "OnBrowseResultSelected", function(_, result)
            if type(result) == "table" then Hooked(FM.KeyFromItemKey(result.itemKey)) end
        end)
    end
    local displays = {
        ah.ItemBuyFrame and ah.ItemBuyFrame.ItemDisplay,
        ah.CommoditiesBuyFrame and ah.CommoditiesBuyFrame.BuyDisplay and ah.CommoditiesBuyFrame.BuyDisplay.ItemDisplay,
    }
    for _, display in pairs(displays) do
        if display and display.HookScript then
            local function Clicked(_, button)
                local ok, itemKey = pcall(display.GetItemKey, display)
                if ok then Hooked(FM.KeyFromItemKey(itemKey), button) end
            end
            display:HookScript("OnClick", Clicked)
            -- its icon passes a click on as a method call (AuctionHouseItemDisplayItemButtonMixin:OnClick), which runs
            -- no script of the display: hooked too (review round 2 of PR 119); one action per click either way
            if display.ItemButton and display.ItemButton.HookScript then display.ItemButton:HookScript("OnClick", Clicked) end
        end
    end
end

-- The profession window's reagents: their buttons link only on Shift (Professions.HandleFixedReagentLink), so each
-- gets its own hook once, on the mouse button's release (the form sets their OnClick again for every recipe)
local reagentHooked = setmetatable({}, { __mode = "k" })
local function HookReagent(button)
    if not button or reagentHooked[button] or not button.HookScript then return end
    reagentHooked[button] = true
    button:HookScript("OnMouseUp", function(self, mouseButton)
        local ok, reagent = pcall(self.GetReagent, self)
        if ok and type(reagent) == "table" then Hooked(reagent.itemID, mouseButton) end
    end)
end

local professionsHooked = false
local function HookProfessions()
    local page = _G.ProfessionsFrame and _G.ProfessionsFrame.CraftingPage
    local form = page and page.SchematicForm
    if professionsHooked or not (form and form.Init and form.GetSlots) then return end
    professionsHooked = true
    hooksecurefunc(form, "Init", function(self)
        local ok, slots = pcall(self.GetSlots, self)
        if not ok or type(slots) ~= "table" then return end
        for _, slot in ipairs(slots) do HookReagent(slot.Button) end
    end)
end

---------------------------------------------------------------- route B: the middle and extra buttons

local press = nil -- the button held and what was under the mouse when it went down: { button, key, owner, why }

-- Left and right are route A's
local function Extra(button)
    return type(button) == "string" and button ~= "LeftButton" and button ~= "RightButton" -- guide: none, route A has them
end

local function MouseDown(button)
    press = nil
    if not Extra(button) or RowUnderMouse() then return end
    local key, owner, why = TooltipItem()
    press = { button = button, key = key, owner = owner, why = why }
end

local function MouseUp(button)
    local held = press
    if not held or held.button ~= button then return end
    press = nil
    local click = ClickNow(button)
    local action = FM.ClickActions(click, "inventory")[1]
    if not action then return end
    last = { click = click, route = "the mouse button", owner = held.owner and Ask(held.owner, "GetName"), key = held.key,
        action = action, why = held.why }
    if not held.key then return end
    if not MouseOn(held.owner) then
        last.why = "the mouse left it before the button was released"
    elseif not ItemClicked(click, action, held.key) then
        last.why = FM.ChatTyping() and "the click links it to the chat" or "gear: the click is the Dressing Room's"
    end
end

-- Its own frame: ui/Layers.lua listens to the same event for as long as the AddOn runs
local mouse = CreateFrame("Frame")
mouse:SetScript("OnEvent", function(_, event, button)
    if IsSecret(button) then return end
    if event == "GLOBAL_MOUSE_DOWN" then MouseDown(button) else MouseUp(button) end
end)
local listens = false

-- The mouse events only while an Inventory action has the middle or an extra button; asked at login and after every
-- change of a click (core/Clicks.lua FM.SetClickBinding, the settings' Defaults and Undo). Returns whether it listens
function FM.ItemClicksListen()
    local need = false
    for _, action in ipairs(FM.CLICK_ACTIONS) do
        local button = action.group == "inventory" and tonumber(FM.ClickBinding(action.id):match("BUTTON(%d+)$"))
        need = need or (button or 0) > 2
    end
    if need ~= listens then
        listens = need
        local method = need and "RegisterEvent" or "UnregisterEvent"
        mouse[method](mouse, "GLOBAL_MOUSE_DOWN")
        mouse[method](mouse, "GLOBAL_MOUSE_UP")
        press = nil
    end
    return need
end

---------------------------------------------------------------- what the settings page and /ffm status say

local function Loaded(addon)
    local addons = _G.C_AddOns
    if not (addons and addons.IsAddOnLoaded) then return false end
    local ok, loaded = pcall(addons.IsAddOnLoaded, addon)
    return ok and loaded == true
end

-- What else an action's click does on an item, as the game and the loaded AddOns have it now: { "link to chat", ... }
function FM.ItemClickNotes(id)
    local click, list = FM.ClickBinding(id), {}
    if click == FM.CLICK_NONE then return list end
    if IsGameClick(click, "CHATLINK") then list[#list + 1] = "link to chat, AH search, split a stack" end
    -- item.find has its option for gear items instead
    if id ~= "item.find" and IsGameClick(click, "DRESSUP") then list[#list + 1] = "Dressing Room" end
    if IsGameClick(click, "EXPANDITEM") then list[#list + 1] = "the game's item details" end
    if click == "ALT-BUTTON1" then
        if Loaded("Auctionator") then list[#list + 1] = "Auctionator posts a bag item at the AH" end
        if Loaded("Bagnon") then list[#list + 1] = "Bagnon flashes the same items" end
    end
    return list
end

-- The last item click this session, for /ffm status: "Middle click (the mouse button), ContainerFrame1Item3, Linen Cloth:
-- Show price history" or why nothing ran
function FM.ItemClickStatus()
    if not last then return "none yet" end
    local text = FM.ClickBindingText(last.click) .. " (" .. last.route .. ")"
    if last.owner then text = text .. ", " .. last.owner end
    text = text .. ", " .. (last.key and FM.GetName(last.key) or "no item") .. ": "
    return text .. (last.why and "nothing, " .. last.why or last.action.name)
end

---------------------------------------------------------------- the hooks

-- the game's function exists before any AddOn loads: hooked at once, so an AddOn that keeps it in a local later
-- calls the hooked one
if type(_G.HandleModifiedItemClick) == "function" then hooksecurefunc("HandleModifiedItemClick", OnModifiedItemClick) end -- guide: none, every Inventory action
FM.On("PLAYER_LOGIN", function()
    HookAH()
    HookProfessions()
    HookDressingRoom()
    FM.ItemClicksListen()
end)
FM.On("ADDON_LOADED", function(name)
    if name == "Blizzard_AuctionHouseUI" then HookAH() end
    if name == "Blizzard_Professions" then HookProfessions() end
end)

local _, FM = ...

-- The clicks on the marketplace's rows (FRV-709) and on items anywhere in the game (FRV-711): every action a click can
-- do, the click it has by default and the one you gave it (Settings > General > Keybinds, FRV-710; its Defaults clears
-- the setting). A row's click asks here which actions hold it (ui/table/Actions.lua OnRowClick), an item's click too
-- (ui/ItemClicks.lua); the row tooltips' hints, the help page and the tour read the click's name here (core/Guide.lua
-- FM.GuideKeys). Plain Lua: no frame and no client call when the file loads, so a test loads it alone.
--
-- A binding is a string in the game's key format: the modifiers held, in this order, then the button:
-- "ALT-CTRL-SHIFT-BUTTON1". BUTTON1 is the left button, BUTTON2 the right, BUTTON3 the middle one, BUTTON4 and more the
-- extra ones; "NONE" is not bound. Modifiers match exactly: "SHIFT-BUTTON1" is no click with Ctrl held too.
--
-- Saved is only what differs from the defaults: settings.clicks[action id] = binding, the same for every character.

local type = type
local ipairs = ipairs
local tonumber = tonumber

local NONE = "NONE"
FM.CLICK_NONE = NONE

-- Where the actions of a marketplace row apply: tab ids (a Gear view counts as Upgrades, FM.ClickTab)
local ITEM_TABS = { "latest", "flips", "learn", "levelup", "database", "watch", "favs", "ignored" }
local SNIPE_TABS = { "picks", "latest", "flips", "learn", "levelup", "database", "watch", "favs", "ignored" }

-- The actions in the order the settings page lists them. group: the actions that share their clicks ("market": a row of
-- the marketplace, "inventory": an item anywhere else; the two may hold the same click); tabs: the tabs it works on, nil for every row; guide = its entry of FM.GUIDE.clicks; on / does: how a
-- tooltip names the tabs and the action when another action shares its click; tip: the settings tooltip; over: the action
-- it goes before on its tabs with the same click, which runs there when this one has nothing to do (FRV-1306)
FM.CLICK_ACTIONS = {
    { id = "pick.snipe", name = "Add plan to sniper", group = "market", tabs = { "picks" }, default = "SHIFT-BUTTON1",
        guide = "pick.snipe", on = "Picks", does = "adds the plan to the sniper",
        tip = "On Picks: sends what the pick's plan still buys at the AH to the sniper. On a completed pick it hides the pick." },
    { id = "row.snipe", name = "Snipe item", group = "market", tabs = ITEM_TABS, default = "SHIFT-BUTTON1",
        guide = "row.snipe", on = "Craft, Flip, Learn and Items", does = "snipes the item",
        tip = "On Craft, Flip, Learn (Level up too) and Items with its lists: snipes what the row buys at the AH. A craft asks how many items to make and snipes their materials. Any other row with nothing to snipe links its item to the chat with the game's own click for that." },
    { id = "row.snipeRestart", name = "Snipe again from 0", group = "market", tabs = SNIPE_TABS, default = "SHIFT-BUTTON2",
        guide = "row.snipeRestart", on = "Picks, Craft, Flip, Learn and Items", does = "snipes again from 0",
        tip = "On the rows of the two above: snipes the same with Bought now back at 0." },
    { id = "pick.freeze", name = "Freeze or unfreeze plan", group = "market", tabs = { "picks" }, default = "ALT-BUTTON1",
        guide = "pick.freeze", on = "Picks", does = "freezes or unfreezes the plan",
        tip = "On Picks: the pick stays exactly as shown while the others update; again: it updates with them." },
    { id = "row.sticky", name = "Make tooltip sticky", group = "market", default = "ALT-CTRL-BUTTON1",
        guide = "row.sticky", does = "makes the tooltip sticky",
        tip = "On every row: opens the row's tooltip as a window that stays." },
    { id = "row.stickyFull", name = "Make full tooltip sticky", group = "market", default = "ALT-CTRL-SHIFT-BUTTON1",
        guide = "row.stickyFull", does = "makes the full tooltip sticky",
        tip = "On every row: the same with every section, whatever Settings > Tooltips shows." },
    { id = "row.watch", name = "Open price watch", group = "market", default = NONE,
        guide = "row.watch", does = "opens the price watch",
        tip = "On every row with an item: opens its price watch, as \"Watch item price...\" in the row's menu." },
    { id = "row.history", name = "Show price history", group = "market", default = "BUTTON3",
        guide = "row.history", does = "shows the price history",
        tip = "On every row with an item: opens the window with its prices over time." },
    { id = "row.queue", name = "Add row to craft queue", group = "market", tabs = { "learn", "levelup" }, default = "CTRL-BUTTON1",
        guide = "row.queue", on = "Learn", does = "adds the recipe to the craft queue (with Forever Craft Queue)", over = "row.recipe",
        tip = "On Learn: puts a Level up row's crafts into Forever Craft Queue, a row of Recipes after asking how many items to make. Also a recipe you have not learned yet: the queue passes over it until you do." },
    { id = "row.recipe", name = "Open recipe", group = "market", tabs = ITEM_TABS, default = "CTRL-BUTTON1",
        guide = "row.recipe", on = "Craft, Flip, Learn and Items", does = "opens the recipe",
        tip = "On Craft, Flip, Learn (Level up too) and Items with its lists: opens the profession window on the recipe." },
    { id = "pick.recipe", name = "Open pick's recipe", group = "market", tabs = { "picks" }, default = "BUTTON1",
        guide = "pick.recipe", on = "Picks", does = "opens a craft pick's recipe away from the Auction House",
        tip = "On a craft pick away from the Auction House: opens the profession window on its recipe with the plan's crafts. At the Auction House a plain click shows what it buys there." },
    { id = "pick.queue", name = "Add pick to craft queue", group = "market", tabs = { "picks" }, default = "CTRL-BUTTON1",
        guide = "pick.queue", on = "Picks", does = "adds the pick to the craft queue",
        tip = "On a craft pick: puts what the plan still crafts into Forever Craft Queue, its materials first." },
    { id = "upgrade.buy", name = "Buy listing", group = "market", tabs = { "upgrades" }, default = "SHIFT-BUTTON1",
        guide = "upgrade.buy", on = "Upgrades", does = "buys the listing at the Auction House",
        tip = "On Upgrades at the Auction House: opens the buy window on that listing (a set: its next piece)." },
    { id = "upgrade.tryOn", name = "Try on", group = "market", tabs = { "upgrades" }, default = "CTRL-BUTTON1",
        guide = "upgrade.tryOn", on = "Upgrades", does = "tries the item on",
        tip = "On Upgrades: shows the item in the Dressing Room." },
    -- an item anywhere but on the marketplace's rows (FRV-711, FRV-712; ui/ItemClicks.lua)
    { id = "item.find", name = "Open item in Forever Free Market", group = "inventory", default = "CTRL-BUTTON1",
        guide = "item.find", does = "opens the item in the marketplace",
        tip = "On an item anywhere (bags, bank, the character window, a chat link, the Auction House, the profession window): opens the marketplace on Items with that item found." },
    { id = "item.snipe", name = "Add item to sniper", group = "inventory", default = NONE,
        guide = "item.snipe", does = "adds the item to the sniper",
        tip = "On an item anywhere: opens Snipe materials... for its recipe, or the sniper window with the item in its add row, as the two options below say. Nothing is added before you confirm it." },
    { id = "item.history", name = "Show price history", group = "inventory", default = "BUTTON3",
        guide = "item.history", does = "shows the item's price history",
        tip = "On an item anywhere: opens the window with its prices over time." },
    { id = "item.watch", name = "Open price watch", group = "inventory", default = NONE,
        guide = "item.watch", does = "opens the item's price watch",
        tip = "On an item anywhere: opens its price watch, as \"Watch item price...\" in a row's menu." },
}

local byId = {}
for _, action in ipairs(FM.CLICK_ACTIONS) do byId[action.id] = action end

-- An action by its id, nil for an unknown one
function FM.ClickAction(id)
    return byId[id]
end

---------------------------------------------------------------- bindings

-- The modifiers of a binding, in the order they stand in it, and its button's number; nil for what is no binding.
-- "NONE" has no button: 0
local ORDER = { "ALT", "CTRL", "SHIFT" }
local function Parse(binding)
    if type(binding) ~= "string" then return nil end
    if binding == NONE then return {}, 0 end
    local held, rest = {}, binding
    for _, name in ipairs(ORDER) do
        if rest:sub(1, #name + 1) == name .. "-" then
            held[name] = true
            rest = rest:sub(#name + 2)
        end
    end
    local button = tonumber(rest:match("^BUTTON(%d+)$"))
    if not button or button < 1 then return nil end
    return held, button
end

-- The clicks a group's actions never have, and why: the game's own plain clicks on an item, the row's menu
local REFUSED = {
    market = { BUTTON2 = "it opens the row menu" },
    inventory = { BUTTON1 = "it picks the item up", BUTTON2 = "it uses the item" },
}
local function Refused(action, binding)
    local list = REFUSED[action.group]
    return list and list[binding] or nil
end

-- The binding of a click: button as OnClick names it ("LeftButton", "Button4"), the modifiers held. nil for a button the
-- game names otherwise (a key)
local BUTTONS = { LeftButton = 1, RightButton = 2, MiddleButton = 3 }
function FM.ClickOf(button, alt, ctrl, shift)
    if type(button) ~= "string" then return nil end
    local n = BUTTONS[button] or tonumber(button:match("^Button(%d+)$"))
    if not n then return nil end
    return (alt and "ALT-" or "") .. (ctrl and "CTRL-" or "") .. (shift and "SHIFT-" or "") .. "BUTTON" .. n
end

-- A binding as the player reads it, short enough for its button in the settings (FRV-764): "LMB", "Shift+RMB",
-- "Ctrl+Alt+MMB", "MB4" (the left, right and middle mouse button, the fourth one), "Not bound"
local BUTTON_TEXT = { "LMB", "RMB", "MMB" }
function FM.ClickBindingText(binding)
    local held, button = Parse(binding)
    if not held or button == 0 then return "Not bound" end
    return (held.CTRL and "Ctrl+" or "") .. (held.ALT and "Alt+" or "") .. (held.SHIFT and "Shift+" or "")
        .. (BUTTON_TEXT[button] or "MB" .. button)
end

-- What you changed: settings.clicks, nil while nothing is saved (or no settings are there yet)
local function Saved()
    local settings = FM.GetSettings and FM.GetSettings()
    local saved = settings and settings.clicks
    return type(saved) == "table" and saved or nil
end

-- The binding of an action in use: yours, else its default (also for a saved value that is none or is refused)
function FM.ClickBinding(id)
    local action = byId[id]
    if not action then return NONE end
    local saved = Saved()
    local own = saved and saved[id]
    if own ~= nil and Parse(own) and not Refused(action, own) then return own end
    return action.default
end

-- The click of an action as the player reads it, "Not bound" without one
function FM.ClickText(id)
    return FM.ClickBindingText(FM.ClickBinding(id))
end

---------------------------------------------------------------- which action runs

-- The tab id the actions know a tab of the marketplace by: the Gear views of Favorites and Ignored are Upgrades lists
function FM.ClickTab(tab)
    return tab and (tab.upgrades and "upgrades" or tab.id) or nil
end

local function Covers(action, tabId)
    for _, id in ipairs(action.tabs or {}) do
        if id == tabId then return true end
    end
    return false
end

-- The actions of a group a click asks for on a tab, in the order they are tried: the tab's own first, then those of
-- every row. One that has nothing to do on the row clicked is passed over (OnRowClick)
function FM.ClickActions(binding, group, tabId)
    local list = {}
    if not binding or binding == NONE then return list end
    for _, action in ipairs(FM.CLICK_ACTIONS) do
        if action.group == group and action.tabs and Covers(action, tabId) and FM.ClickBinding(action.id) == binding then
            list[#list + 1] = action
        end
    end
    for _, action in ipairs(FM.CLICK_ACTIONS) do
        if action.group == group and not action.tabs and FM.ClickBinding(action.id) == binding then list[#list + 1] = action end
    end
    return list
end

-- Whether an action of every row holds a click: one of the marketplace's fixed clicks (a plain click, the chat link) is
-- then no longer what its hint says
function FM.ClickTakenByAll(binding, group)
    local list = FM.ClickActions(binding, group, nil)
    return list[1] ~= nil
end

-- The actions that share an action's click: { action, ... }. Only a tab's own and one of every row can (see Clash): on
-- that tab the tab's own runs; and an action with the one it goes before (over)
function FM.ClickSharedWith(id)
    local action, list = byId[id], {}
    local binding = FM.ClickBinding(id)
    if not action or binding == NONE then return list end
    for _, other in ipairs(FM.CLICK_ACTIONS) do
        if other ~= action and other.group == action.group and FM.ClickBinding(other.id) == binding
            and ((other.tabs == nil) ~= (action.tabs == nil) or other.over == id or action.over == other.id) then
            list[#list + 1] = other
        end
    end
    return list
end

---------------------------------------------------------------- changing them

-- Whether two actions cannot have the same click: both on every row, or on a tab in common. A tab's own action beside one
-- of every row can, it goes first on its tab, and so can one that goes before the other (over)
local function Clash(a, b)
    if a.group ~= b.group or a.over == b.id or b.over == a.id then return false end
    if not a.tabs and not b.tabs then return true end
    if not a.tabs or not b.tabs then return false end
    for _, id in ipairs(a.tabs) do
        if Covers(b, id) then return true end
    end
    return false
end

-- Saves a binding, or nothing where it is the default
local function Save(id, binding)
    local settings = FM.GetSettings()
    local saved = Saved()
    if binding == byId[id].default then
        if saved then saved[id] = nil end
        return
    end
    if not saved then
        saved = {}
        settings.clicks = saved
    end
    saved[id] = binding
end

-- Gives an action a click ("NONE": none). An action that cannot share it and held it is not bound any more. Returns true
-- and the actions that lost it, or false and why, with nothing changed
function FM.SetClickBinding(id, binding)
    local action = byId[id]
    if not action then return false, "there is no such action" end
    local held, button = Parse(binding)
    if not held then return false, "this is no mouse click" end
    local why = Refused(action, binding)
    if why then return false, why end
    local lost = {}
    if button > 0 then
        for _, other in ipairs(FM.CLICK_ACTIONS) do
            if other ~= action and Clash(action, other) and FM.ClickBinding(other.id) == binding then lost[#lost + 1] = other end
        end
    end
    for _, other in ipairs(lost) do Save(other.id, NONE) end
    Save(id, binding)
    if FM.ItemClicksListen then FM.ItemClicksListen() end -- the mouse events follow the inventory's clicks (FRV-711)
    return true, lost
end

---------------------------------------------------------------- the game's chat link click

-- The game's own click for a chat link ("CHATLINK", Shift and the left button by default; Blizzard's Bindings.xml):
-- IsModifiedClick reads the click being handled, with the modifiers held now. click: its binding with those of its press
-- (a row's, FRV-949), which counts too
function FM.ChatLinkClick(click)
    if click and GetModifiedClick and GetModifiedClick("CHATLINK") == click then return true end
    return IsModifiedClick ~= nil and IsModifiedClick("CHATLINK") and true or false -- guide: row.link
end

-- Whether you are typing in the chat: that click is then the chat's alone
function FM.ChatTyping()
    local chat = _G.ChatFrameUtil
    return chat and chat.GetActiveWindow and chat.GetActiveWindow() and true or false
end

---------------------------------------------------------------- a click on an item anywhere (FRV-711)

-- What a click on an item does, from what is known of it. c: action = the Inventory action's id that has the click (nil:
-- none); typing, chatLink: you are typing in the chat, it is the game's chat link click (the item's link, nothing of
-- ours); dressUp: it is the game's Dressing Room click; dressable: the item can be tried on; gear: "Also apply for gear
-- items"; opened: this click opened the Dressing Room; combat. Returns whether the action runs, and whether the Dressing
-- Room closes again once the item is open (only for item.find, never in combat)
function FM.ItemClickPlan(c)
    if not c.action or (c.typing and c.chatLink) then return false, false end
    if c.action ~= "item.find" or not c.dressUp then return true, false end
    if c.dressable and not c.gear then return false, false end
    return true, (c.opened and not c.combat) and true or false
end

---------------------------------------------------------------- the action key at the Auction House

-- The key of Settings > Marketplace "Action key at the AH" (FRV-505, settings.ahKey) as a binding ("SPACE",
-- "CTRL-F"), nil for none
function FM.AHKey()
    local settings = FM.GetSettings and FM.GetSettings()
    local key = settings and settings.ahKey
    if type(key) ~= "string" or key == "" then key = FM.DEFAULTS.ahKey end
    if key == NONE then return nil end
    return key
end

-- That key as the player reads it, nil for none
function FM.AHKeyText()
    local key = FM.AHKey()
    if not key then return nil end
    return GetBindingText and GetBindingText(key) or key
end

-- The binding of a key press: key as OnKeyDown names it, the modifiers held. nil for a modifier alone and an unknown key
local NO_KEY = { LALT = true, RALT = true, LCTRL = true, RCTRL = true, LSHIFT = true, RSHIFT = true, LMETA = true,
    RMETA = true, UNKNOWN = true }
function FM.AHKeyOf(key, alt, ctrl, shift)
    if type(key) ~= "string" or key == "" or NO_KEY[key] then return nil end
    return (alt and "ALT-" or "") .. (ctrl and "CTRL-" or "") .. (shift and "SHIFT-" or "") .. key
end

-- Another key, nil for none; it works at once
function FM.SetAHKey(key)
    FM.GetSettings().ahKey = key or NONE
    if FM.AHKeyApply then FM.AHKeyApply() end
end

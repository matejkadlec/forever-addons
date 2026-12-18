local _, FM = ...

-- The clicks on the marketplace's rows (FRV-709): every action a click can do, the click it has by default and the one
-- you gave it (Settings > General > Keybinds, FRV-710; its Defaults clears the setting). A row's click asks here which actions hold it
-- (ui/table/Actions.lua OnRowClick); the row tooltips' hints, the help page and the tour read the click's name here
-- (core/Guide.lua FM.GuideKeys). Plain Lua: no frame and no client call when the file loads, so a test loads it alone.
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
-- the marketplace); tabs: the tabs it works on, nil for every row; guide = its entry of FM.GUIDE.clicks; on / does: how a
-- tooltip names the tabs and the action when another action shares its click; tip: the settings tooltip
FM.CLICK_ACTIONS = {
    { id = "pick.snipe", name = "Add plan to sniper", group = "market", tabs = { "picks" }, default = "SHIFT-BUTTON1",
        guide = "pick.snipe", on = "Picks", does = "adds the plan to the sniper",
        tip = "On Picks: sends what the pick's plan still buys at the AH to the sniper. On a completed pick it hides the pick." },
    { id = "row.snipe", name = "Snipe item", group = "market", tabs = ITEM_TABS, default = "SHIFT-BUTTON1",
        guide = "row.snipe", on = "Craft, Flip, Learn and Items", does = "snipes the item",
        tip = "On Craft, Flip, Learn (Level up too) and Items with its lists: snipes what the row buys at the AH. A row with nothing to snipe links its item to the chat with the game's own click for that." },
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

-- The binding of a click: button as OnClick names it ("LeftButton", "Button4"), the modifiers held. nil for a button the
-- game names otherwise (a key)
local BUTTONS = { LeftButton = 1, RightButton = 2, MiddleButton = 3 }
function FM.ClickOf(button, alt, ctrl, shift)
    if type(button) ~= "string" then return nil end
    local n = BUTTONS[button] or tonumber(button:match("^Button(%d+)$"))
    if not n then return nil end
    return (alt and "ALT-" or "") .. (ctrl and "CTRL-" or "") .. (shift and "SHIFT-" or "") .. "BUTTON" .. n
end

-- A binding as the player reads it: "Shift+Click", "Ctrl+Alt+Click", "Middle click", "Shift+Right-click", "Button 4",
-- "Not bound"
function FM.ClickBindingText(binding)
    local held, button = Parse(binding)
    if not held or button == 0 then return "Not bound" end
    local text = button == 1 and "Click" or button == 2 and "Right-click" or button == 3 and "Middle click"
        or "Button " .. button
    return (held.CTRL and "Ctrl+" or "") .. (held.ALT and "Alt+" or "") .. (held.SHIFT and "Shift+" or "") .. text
end

-- What you changed: settings.clicks, nil while nothing is saved (or no settings are there yet)
local function Saved()
    local settings = FM.GetSettings and FM.GetSettings()
    local saved = settings and settings.clicks
    return type(saved) == "table" and saved or nil
end

-- The binding of an action in use: yours, else its default (also for a saved value that is none)
function FM.ClickBinding(id)
    local action = byId[id]
    if not action then return NONE end
    local saved = Saved()
    local own = saved and saved[id]
    if own ~= nil and Parse(own) then return own end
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
-- that tab the tab's own runs
function FM.ClickSharedWith(id)
    local action, list = byId[id], {}
    local binding = FM.ClickBinding(id)
    if not action or binding == NONE then return list end
    for _, other in ipairs(FM.CLICK_ACTIONS) do
        if other ~= action and other.group == action.group and FM.ClickBinding(other.id) == binding
            and (other.tabs == nil) ~= (action.tabs == nil) then
            list[#list + 1] = other
        end
    end
    return list
end

---------------------------------------------------------------- changing them

-- Whether two actions cannot have the same click: both on every row, or on a tab in common. A tab's own action beside one
-- of every row can, it goes first on its tab
local function Clash(a, b)
    if a.group ~= b.group then return false end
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
    if binding == "BUTTON2" then return false, "it opens the row menu" end
    local lost = {}
    if button > 0 then
        for _, other in ipairs(FM.CLICK_ACTIONS) do
            if other ~= action and Clash(action, other) and FM.ClickBinding(other.id) == binding then lost[#lost + 1] = other end
        end
    end
    for _, other in ipairs(lost) do Save(other.id, NONE) end
    Save(id, binding)
    return true, lost
end

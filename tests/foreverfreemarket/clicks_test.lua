-- ForeverFreeMarket core/Clicks.lua (the registry of the marketplace's row clicks, FRV-709) and the dispatch of a row's
-- click (ui/table/Actions.lua FM.TableRowClick).
-- Rules:
--   * a binding is the modifiers held in the order ALT-, CTRL-, SHIFT- and BUTTON<n>, matched exactly; "NONE" = not bound
--   * the defaults; saved is only what differs from them (settings.clicks), a broken saved value reads as the default
--   * two actions of the same rows never have the same click: the new one takes it, the other is not bound any more; an
--     action of one tab and one of every row may share it, the tab's goes first there. A plain right-click is refused
--   * a click on a row: a plain right-click the menu; while you type in the chat the game's chat link click links; the
--     action of the tab, then the one of every row; the chat link click; the plain click's main action. An action with
--     nothing to do on the row is passed over
--   * the click's modifiers are those held when the mouse button went down; with none held then, those at its release

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/calc/",
    "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE }

local function Registry()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua" })
    FM.InitializeSavedData()
    return FM
end

local function Ids(list)
    local ids = {}
    for i, action in ipairs(list) do ids[i] = action.id end
    return table.concat(ids, " ")
end

---------------------------------------------------------------- the registry

H.test("clicks: the binding of a click and how it reads", function()
    local FM = Registry()
    H.eq(FM.ClickOf("LeftButton"), "BUTTON1", "a plain click")
    H.eq(FM.ClickOf("RightButton", false, false, true), "SHIFT-BUTTON2", "Shift and the right button")
    H.eq(FM.ClickOf("MiddleButton", true, true, true), "ALT-CTRL-SHIFT-BUTTON3", "every modifier, in the game's order")
    H.eq(FM.ClickOf("Button5", nil, true), "CTRL-BUTTON5", "an extra button")
    H.eq(FM.ClickOf("ENTER"), nil, "no mouse button")
    for binding, text in pairs({ ["BUTTON1"] = "LMB", ["SHIFT-BUTTON1"] = "Shift+LMB", ["ALT-CTRL-BUTTON1"] = "Ctrl+Alt+LMB",
        ["ALT-CTRL-SHIFT-BUTTON1"] = "Ctrl+Alt+Shift+LMB", ["BUTTON3"] = "MMB", ["SHIFT-BUTTON2"] = "Shift+RMB",
        ["BUTTON4"] = "MB4", ["ALT-BUTTON12"] = "Alt+MB12", ["NONE"] = "Not bound" }) do
        H.eq(FM.ClickBindingText(binding), text, binding)
    end
end)

H.test("clicks: the defaults, as the maintainer set them, share no click on the same rows", function()
    local FM = Registry()
    local defaults = {}
    for _, action in ipairs(FM.CLICK_ACTIONS) do
        defaults[action.id] = FM.ClickText(action.id)
        H.same({ type(action.name), type(action.tip), type(action.does), action.group }, { "string", "string", "string", action.id:find("^item%.") and "inventory" or "market" },
            action.id)
        H.eq((action.tabs == nil) == (action.on == nil), true, action.id .. ": the tabs' names with its tabs")
    end
    H.same(defaults, {
        ["pick.snipe"] = "Shift+LMB", ["row.snipe"] = "Shift+LMB", ["row.snipeRestart"] = "Shift+RMB",
        ["pick.freeze"] = "Alt+LMB", ["row.sticky"] = "Ctrl+Alt+LMB", ["row.stickyFull"] = "Ctrl+Alt+Shift+LMB",
        ["row.watch"] = "Not bound", ["row.history"] = "MMB", ["row.recipe"] = "Ctrl+LMB",
        ["row.queue"] = "Ctrl+LMB",
        ["pick.recipe"] = "LMB", ["pick.queue"] = "Ctrl+LMB", ["upgrade.buy"] = "Shift+LMB", ["upgrade.tryOn"] = "Ctrl+LMB",
        ["item.find"] = "Ctrl+LMB", ["item.snipe"] = "Not bound", ["item.history"] = "MMB", ["item.watch"] = "Not bound",
    }, "the defaults")
    -- setting each to what it has takes nothing from another
    for _, action in ipairs(FM.CLICK_ACTIONS) do
        local ok, lost = FM.SetClickBinding(action.id, action.default)
        H.same({ ok, lost }, { true, {} }, action.id)
    end
    H.same(FM.GetSettings().clicks, {}, "a default is not saved")
end)

H.test("clicks: which actions a click asks for: the tab's own first, then those of every row", function()
    local FM = Registry()
    H.eq(Ids(FM.ClickActions("SHIFT-BUTTON1", "market", "picks")), "pick.snipe", "Picks")
    H.eq(Ids(FM.ClickActions("SHIFT-BUTTON1", "market", "watch")), "row.snipe", "the Watchlist")
    H.eq(Ids(FM.ClickActions("SHIFT-BUTTON1", "market", "upgrades")), "upgrade.buy", "Upgrades")
    H.eq(Ids(FM.ClickActions("SHIFT-BUTTON1", "market", "sell")), "", "Sell: none")
    H.eq(Ids(FM.ClickActions("ALT-BUTTON1", "market", "latest")), "", "Alt+LMB outside Picks: none")
    H.eq(Ids(FM.ClickActions("NONE", "market", "picks")), "", "not bound is no click")
    FM.SetClickBinding("row.history", "CTRL-BUTTON1")
    H.eq(Ids(FM.ClickActions("CTRL-BUTTON1", "market", "picks")), "pick.queue row.history", "the tab's own first")
    H.eq(Ids(FM.ClickActions("CTRL-BUTTON1", "market", "farm")), "row.history", "a tab without one of its own")
    H.eq(FM.ClickTab({ id = "favsGear", upgrades = true }), "upgrades", "a Gear view counts as Upgrades")
end)

H.test("clicks: a click taken from another action of the same rows; a tab's and every row's may share one", function()
    local FM = Registry()
    local saved = function() return FM.GetSettings().clicks end
    -- every row's action takes it from every row's
    local ok, lost = FM.SetClickBinding("row.watch", "BUTTON3")
    H.same({ ok, Ids(lost) }, { true, "row.history" }, "MMB was the history's")
    H.same(saved(), { ["row.watch"] = "BUTTON3", ["row.history"] = "NONE" }, "both saved")
    H.eq(FM.ClickText("row.history"), "Not bound", "not bound now")
    -- a tab's action beside one of every row: both keep it
    ok, lost = FM.SetClickBinding("pick.freeze", "BUTTON3")
    H.same({ ok, Ids(lost) }, { true, "" }, "shared")
    H.eq(Ids(FM.ClickSharedWith("pick.freeze")), "row.watch", "who shares it")
    H.eq(Ids(FM.ClickSharedWith("row.watch")), "pick.freeze", "and the other way")
    -- the tabs overlap: row.snipeRestart is on Picks and on the item rows, so both actions there lose it
    ok, lost = FM.SetClickBinding("row.snipeRestart", "SHIFT-BUTTON1")
    H.same({ ok, Ids(lost) }, { true, "pick.snipe row.snipe" }, "two lose it, Upgrades' Buy listing keeps its own")
    H.eq(FM.ClickText("upgrade.buy"), "Shift+LMB", "no tab in common")
    -- back to its default, given up by nobody: nothing saved for it
    FM.SetClickBinding("row.snipeRestart", "SHIFT-BUTTON2")
    H.eq(saved()["row.snipeRestart"], nil, "the default is not saved")
    -- none
    ok, lost = FM.SetClickBinding("row.recipe", "NONE")
    H.same({ ok, Ids(lost), FM.ClickText("row.recipe") }, { true, "", "Not bound" }, "two can be without a click")
    H.eq(FM.ClickText("row.snipe"), "Not bound", "(it takes nothing from the others that have none)")
end)

H.test("clicks: Add row to craft queue goes before Open recipe on Learn and shares its click (FRV-1306)", function()
    local FM = Registry()
    H.eq(Ids(FM.ClickActions("CTRL-BUTTON1", "market", "learn")), "row.queue row.recipe", "Recipes")
    H.eq(Ids(FM.ClickActions("CTRL-BUTTON1", "market", "levelup")), "row.queue row.recipe", "Level up")
    H.eq(Ids(FM.ClickActions("CTRL-BUTTON1", "market", "latest")), "row.recipe", "Craft as before")
    H.eq(Ids(FM.ClickSharedWith("row.queue")), "row.recipe", "the settings say so")
    H.eq(Ids(FM.ClickSharedWith("row.recipe")), "row.queue", "for both")
    -- another click for the recipe and back: the queue keeps its own
    FM.SetClickBinding("row.recipe", "ALT-BUTTON1")
    H.eq(Ids(FM.ClickActions("ALT-BUTTON1", "market", "levelup")), "row.recipe", "a click of its own on Learn")
    local ok, lost = FM.SetClickBinding("row.recipe", "CTRL-BUTTON1")
    H.same({ ok, Ids(lost), FM.ClickText("row.queue") }, { true, "", "Ctrl+LMB" }, "and back")
    -- another action of Learn's rows takes it from both
    ok, lost = FM.SetClickBinding("row.snipe", "CTRL-BUTTON1")
    H.same({ ok, Ids(lost) }, { true, "row.queue row.recipe" }, "as from any other")
end)

H.test("clicks: what is refused, and a broken saved value", function()
    local FM = Registry()
    H.same({ FM.SetClickBinding("row.watch", "BUTTON2") }, { false, "it opens the row menu" }, "a plain right-click")
    for _, bad in ipairs({ "", "SHIFT-ALT-BUTTON1", "SHIFT-K", "BUTTON0", "BUTTON", "shift-BUTTON1" }) do
        H.eq((FM.SetClickBinding("row.watch", bad)), false, "no binding: " .. bad)
    end
    H.eq((FM.SetClickBinding("row.nosuch", "BUTTON3")), false, "an unknown action")
    H.same(FM.GetSettings().clicks, {}, "nothing changed")
    FM.GetSettings().clicks = { ["row.sticky"] = "SHIFT-K", ["pick.freeze"] = 7, ["row.history"] = "BUTTON4" }
    H.same({ FM.ClickText("row.sticky"), FM.ClickText("pick.freeze"), FM.ClickText("row.history") },
        { "Ctrl+Alt+LMB", "Alt+LMB", "MB4" }, "a broken value reads as the default")
    FM.GetSettings().clicks = "gone"
    H.eq(FM.ClickText("row.history"), "MMB", "no table: the defaults")
    H.eq((FM.SetClickBinding("row.history", "BUTTON5")), true, "and a change makes one")
    H.same(FM.GetSettings().clicks, { ["row.history"] = "BUTTON5" }, "saved")
end)

H.test("clicks: a hint goes with its click, and when another action has it on the tab shown", function()
    local FM = Registry()
    local tab = { id = "latest" }
    FM.TableUI = { CurrentTab = function() return tab end }
    H.eq(FM.GuideHint("row.history"), "MMB: price history", "the default")
    FM.SetClickBinding("row.history", "ALT-BUTTON3")
    H.eq(FM.GuideHint("row.history"), "Alt+MMB: price history", "your click")
    FM.SetClickBinding("row.history", "NONE")
    H.eq(FM.GuideHint("row.history"), nil, "not bound")
    -- Craft's own recipe click goes first on Craft, not on Sell
    FM.SetClickBinding("row.history", "CTRL-BUTTON1")
    H.eq(FM.GuideHint("row.history"), nil, "on Craft it opens the recipe")
    tab = { id = "sell" }
    H.eq(FM.GuideHint("row.history"), "Ctrl+LMB: price history", "on Sell the history")
    -- a fixed click given to an action of every row
    H.eq(FM.GuideHint("sell.select"), "LMB: select it for the post bar", "the plain click")
    FM.SetClickBinding("row.watch", "BUTTON1")
    H.eq(FM.GuideHint("sell.select"), nil, "it opens the price watch now")
end)

---------------------------------------------------------------- the dispatch

-- The marketplace on a tab with what its clicks call recorded; w.Click(row, button, "alt ctrl shift") returns it
local function World()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    FM.trade = { picks = {} }
    local log, held, chatOpen = {}, {}, false
    local function Log(text) log[#log + 1] = text end
    env.IsAltKeyDown = function() return held.alt == true end
    env.IsControlKeyDown = function() return held.ctrl == true end
    env.IsShiftKeyDown = function() return held.shift == true end
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    env.ChatFrameUtil = { GetActiveWindow = function() return chatOpen and {} or nil end }
    env.ChatEdit_InsertLink = function(link) Log("link " .. tostring(link):match("item:(%d+)")) end
    env.C_Item = { GetItemInfo = function(id) return "Item " .. id, "|Hitem:" .. id .. "|h[Item " .. id .. "]|h" end }
    env.MenuUtil = { CreateContextMenu = function() Log("menu") end }
    FM.StickyOpen = function(_, _, _, _, full) Log(full and "sticky full" or "sticky") end
    FM.StickyRefresh = function() end
    FM.ShowPriceGraph = function(key) Log("history " .. key) end
    FM.WatchOpen = function(key) Log("watch " .. key) end
    FM.FreezePick = function(key) Log("freeze " .. key) return true end
    FM.UnfreezePick = function(key) Log("unfreeze " .. key) return false, "the plan is being made" end
    FM.PickDone = function(pick) return pick.isDone == true end
    FM.CompletePick = function(key) Log("hide " .. key) return true end
    FM.AcceptPick = function() return false end
    FM.SnipeKind = function(key) return key == "105" and "item" or "commodity" end
    FM.PickBuysLeft = function(pick) return pick.buys end
    FM.SnipeFromTable = function(key, _, _, mode) Log("snipe " .. key .. " " .. mode) end
    FM.CraftTarget = function(tab, row)
        if row.noCraft then return nil, "not a craft" end
        return { craft = {}, profName = "Leatherworking" }
    end
    FM.OpenRecipe = function() Log("recipe") end
    FM.QueuePick = function(pick) Log("queue " .. pick.key) end
    FM.BuyShowSelection = function(name) Log("buy tab") return true end
    FM.BuyShowPlan = function() Log("buy plan") return true end
    FM.BuySelect = function(row) Log("buy row " .. row.key) end
    FM.SellSelect = function(id) Log("sell row " .. id) end
    FM.FarmWaypoint = function() Log("waypoint") end
    FM.UpgradeBuyOpen = function(row) Log("buy listing " .. row.key) end
    FM.UpgradeTryOn = function() Log("try on") end
    FM.ahOpen = true
    local w = { FM = FM, env = env }
    function w.Tab(id) FM.TableUI.view.tab = id end
    function w.Chat(on) chatOpen = on end
    local function Hold(keys)
        held = {}
        for key in (keys or ""):gmatch("%a+") do held[key] = true end
    end
    -- pressed: the modifiers when the button (pressedButton: another one) went down, nil for a click without its press
    function w.Click(row, button, keys, pressed, pressedButton)
        log = {}
        local frame = { row = row }
        env.clickedButton = button or "LeftButton"
        if pressed then
            Hold(pressed)
            FM.TableRowPressed(frame, pressedButton or button or "LeftButton")
        end
        Hold(keys)
        local printed = #env.printed
        FM.TableRowClick(frame, button or "LeftButton")
        H.eq(frame.pressed, nil, "the press is used up")
        for i = printed + 1, #env.printed do Log(env.printed[i]:match("Nothing to snipe") or env.printed[i]:match("Failed to %a+") or "?") end
        return table.concat(log, "; ")
    end
    return w
end

local function Pick(key, done)
    return { key = key, kind = "flip", buys = { { key = key, top = 6000, ah = 1 } }, mainKey = key, mainTop = 6000, isDone = done }
end

H.test("row click: the defaults on Picks", function()
    local w = World()
    w.Tab("picks")
    local pick = Pick("106")
    H.eq(w.Click(pick, "LeftButton", "shift"), "snipe 106 add", "Shift+LMB: the plan to the sniper")
    H.eq(w.Click(pick, "RightButton", "shift"), "snipe 106 restart", "Shift+RMB: from 0")
    H.eq(w.Click(pick, "LeftButton", "alt"), "freeze 106", "Alt+LMB: frozen")
    pick.frozen = true
    H.eq(w.Click(pick, "LeftButton", "alt"), "unfreeze 106; Failed to unfreeze", "again: unfrozen, a refusal in the chat")
    H.eq(w.Click({ key = "106", stepsOf = pick }, "LeftButton", "alt"), "unfreeze 106; Failed to unfreeze", "its steps line too")
    H.eq(w.Click(pick, "LeftButton", "ctrl"), "queue 106", "Ctrl+LMB: the craft queue")
    H.eq(w.Click(pick, "LeftButton", "ctrl alt"), "sticky", "Ctrl+Alt+LMB")
    H.eq(w.Click(pick, "LeftButton", "ctrl alt shift"), "sticky full", "with Shift")
    H.eq(w.Click(pick, "MiddleButton"), "history 106", "MMB")
    H.eq(w.Click(pick, "RightButton"), "menu", "a plain right-click")
    H.eq(w.Click(pick), "buy plan", "a click at the AH: the Buy tab")
    H.eq(w.Click(pick, "Button4"), "", "a button without an action: nothing")
    -- a completed one: the same click hides it, and there is nothing to count from 0: the menu, as until 1.181
    local done = Pick("107", true)
    H.eq(w.Click(done, "LeftButton", "shift"), "hide 107", "a completed pick")
    H.eq(w.Click(done, "RightButton", "shift"), "menu", "nothing to start again")
    -- away from the AH a craft pick opens its recipe, one without a craft goes on to the main action
    w.FM.ahOpen = false
    H.eq(w.Click(pick), "recipe", "a craft pick")
    local flip = Pick("108")
    flip.noCraft = true
    H.eq(w.Click(flip):find("recipe", 1, true), nil, "a flip: passed over")
    H.eq(w.Click(pick, "LeftButton", "shift"), "snipe 106 add", "the sniper also away from the AH")
end)

H.test("row click: the defaults on the other tabs", function()
    local w = World()
    w.Tab("flips")
    local flip = { key = "106", kind = "under", top = 500, units = 3, buy = 500 }
    H.eq(w.Click(flip, "LeftButton", "shift"), "snipe 106 add", "Flip: Shift+LMB")
    w.FM.ahOpen = false
    H.eq(w.Click(flip, "LeftButton", "shift"), "snipe 106 add", "and away from the AH (FRV-709)")
    H.eq(w.Click({ key = "105", kind = "under", top = 500, units = 1 }, "LeftButton", "shift"), "Nothing to snipe", "sold per auction: why")
    H.eq(w.Click({ key = "109", kind = "vendor" }, "LeftButton", "shift"), "link 109", "nothing to snipe: the link")
    H.eq(w.Click({ key = "109", kind = "vendor" }, "RightButton", "shift"), "menu", "nothing to start again: the menu")
    H.eq(w.Click(flip, "LeftButton", "alt"), "", "Alt+LMB outside Picks: nothing")
    H.eq(w.Click(flip, "LeftButton", "ctrl"), "recipe", "Ctrl+LMB: the recipe")
    flip.noCraft = true
    H.eq(w.Click(flip, "LeftButton", "ctrl"), "Failed to open", "without a craft: why")
    w.FM.ahOpen = true
    for _, tab in ipairs({ "sell", "buy", "auctions" }) do
        w.Tab(tab)
        H.eq(w.Click({ key = "106" }, "LeftButton", "shift"), "link 106", tab .. ": Shift+LMB links")
        H.eq(w.Click({ key = "106", id = "106" }), tab == "sell" and "sell row 106" or tab == "buy" and "buy row 106" or "buy tab", tab .. ": its click")
        H.eq(w.Click({ key = "106" }, "MiddleButton"), "history 106", tab .. ": the history")
        H.eq(w.Click({ key = "106" }, "LeftButton", "ctrl"), "", tab .. ": nothing on Ctrl+LMB")
    end
    w.Tab("farm")
    H.eq(w.Click({ key = "106" }), "waypoint", "Farm: its click")
    H.eq(w.Click({ key = "0" }, "MiddleButton"), "", "a place without an item has no history")
    H.eq(w.Click({ key = "106" }, "RightButton"), "", "Farm has no menu")
    w.Tab("levelup")
    H.eq(w.Click({ stretch = {} }, "MiddleButton"), "", "a stretch without a recipe: no history")
    H.eq(w.Click({ stretch = {} }, "LeftButton", "shift"), "", "no link")
    H.eq(w.Click({ stretch = {} }), "", "no main action")
    H.eq(w.Click({ stretch = {} }, "RightButton"), "", "no menu")
end)

H.test("row click: while you type in the chat the game's chat link click links, on every tab", function()
    local w = World()
    w.Chat(true)
    w.Tab("picks")
    H.eq(w.Click(Pick("106"), "LeftButton", "shift"), "link 106", "a pick at the AH: the link alone")
    H.eq(w.Click(Pick("106"), "LeftButton", "alt"), "freeze 106", "another click as ever")
    H.eq(w.Click(Pick("106"), "RightButton", "shift"), "snipe 106 restart", "and the right button")
    w.Tab("flips")
    H.eq(w.Click({ key = "106", kind = "under", top = 500, units = 3 }, "LeftButton", "shift"), "link 106", "Flip")
    w.Tab("upgrades")
    H.eq(w.Click({ key = "7542:1", link = "item:7542" }, "LeftButton", "shift"), "link 7542", "Upgrades: the row's own link")
    w.Chat(false)
    H.eq(w.Click({ key = "7542:1", link = "item:7542" }, "LeftButton", "shift"), "buy listing 7542:1", "the chat closed: Buy listing")
    w.FM.ahOpen = false
    H.eq(w.Click({ key = "7542:1", link = "item:7542" }, "LeftButton", "shift"), "link 7542", "away from the AH: the link")
end)

H.test("row click: a click you changed moves the action; a tab's own goes before every row's", function()
    local w = World()
    local FM = w.FM
    local flip = { key = "106", kind = "under", top = 500, units = 3 }
    FM.SetClickBinding("row.watch", "ALT-BUTTON1")
    w.Tab("picks")
    H.eq(w.Click(Pick("106"), "LeftButton", "alt"), "freeze 106", "Picks: its own")
    w.Tab("flips")
    H.eq(w.Click(flip, "LeftButton", "alt"), "watch 106", "elsewhere the price watch")
    -- Buy listing has nothing to do away from the AH: the action of every row is next
    FM.SetClickBinding("row.history", "SHIFT-BUTTON1")
    w.Tab("upgrades")
    H.eq(w.Click({ key = "7542:1", link = "item:7542" }, "LeftButton", "shift"), "buy listing 7542:1", "at the AH: Buy listing")
    FM.ahOpen = false
    H.eq(w.Click({ key = "7542:1", link = "item:7542" }, "LeftButton", "shift"), "history 7542:1", "away from it: passed over")
    -- the snipe without a click: the game's chat link click is free again
    FM.SetClickBinding("row.history", "NONE")
    FM.SetClickBinding("row.snipe", "NONE")
    w.Tab("flips")
    H.eq(w.Click(flip, "LeftButton", "shift"), "link 106", "not bound: the link")
end)

-- The review of FRV-709: a fixed click (the plain click, the chat link) given to an action of the tab had two hints
H.test("row click: a tooltip names each click once, with what it runs on that very row", function()
    local w = World()
    local FM = w.FM
    local lines
    w.env.GameTooltip = setmetatable({ AddLine = function(_, text) lines[#lines + 1] = text end },
        { __index = function() return function() end end })
    local function Of(keys, row)
        lines = {}
        FM.TableRowHints(row)
        local found = {}
        for _, line in ipairs(lines) do
            if line:sub(1, #keys + 1) == keys .. ":" then found[#found + 1] = line:sub(#keys + 3) end
        end
        return table.concat(found, " | ")
    end
    local flip = { key = "106", kind = "under", top = 500, units = 3 }
    local vendor = { key = "109", kind = "vendor" }
    w.Tab("flips")
    H.eq(Of("Shift+LMB", flip):find("^snipe ") ~= nil, true, "the default: the snipe alone")
    H.eq(Of("Shift+LMB", vendor), "link to chat", "nothing to snipe: the link")
    -- Snipe item on a plain click: the Buy tab only where the click still opens it
    FM.SetClickBinding("row.snipe", "BUTTON1")
    H.same({ Of("LMB", flip):find("^snipe ") ~= nil, Of("LMB", flip):find("Buy tab", 1, true) }, { true, nil }, "the snipe alone")
    H.eq(w.Click(flip), "snipe 106 add", "and the click does it")
    H.eq(Of("LMB", vendor), "buy it on the Buying tab", "nothing to snipe: the Buy tab")
    H.eq(w.Click(vendor), "buy tab", "and the click does it")
    H.eq(Of("Shift+LMB", flip), "link to chat", "Shift+LMB is the link again")
    -- Freeze on Shift+click, which Add plan to sniper loses
    w.Tab("picks")
    FM.SetClickBinding("pick.freeze", "SHIFT-BUTTON1")
    H.eq(Of("Shift+LMB", Pick("106")), "freeze this plan", "no link beside it")
    H.eq(w.Click(Pick("106"), "LeftButton", "shift"), "freeze 106", "and the click does it")
    -- Upgrades: Buy listing only at the AH, Try on always
    w.Tab("upgrades")
    local gear = { key = "7542:1", link = "item:7542" }
    H.eq(FM.GuideHint("row.link", nil, gear), nil, "at the AH Buy listing has Shift+LMB")
    FM.ahOpen = false
    H.eq(FM.GuideHint("row.link", nil, gear), "Shift+LMB: link to chat", "away from it the link")
    FM.SetClickBinding("upgrade.tryOn", "SHIFT-BUTTON1")
    H.eq(FM.GuideHint("row.link", nil, gear), nil, "Try on has it everywhere")
    -- an action of every row behind one that passes the row over
    FM.SetClickBinding("upgrade.buy", "ALT-BUTTON1")
    FM.SetClickBinding("row.history", "ALT-BUTTON1")
    H.eq(FM.GuideHint("row.history", nil, gear), "Alt+LMB: price history", "away from the AH")
    FM.ahOpen = true
    H.eq(FM.GuideHint("row.history", nil, gear), nil, "at the AH it buys")
end)

H.test("row click: every action of the rows has its function", function()
    local w = World()
    local n, rows = 0, 0
    for _, action in ipairs(w.FM.CLICK_ACTIONS) do
        if action.group == "market" then -- (an item's: itemclicks_test.lua)
            H.eq(type(w.FM.TableClickRuns[action.id]), "function", action.id)
            rows = rows + 1
        end
    end
    for _ in pairs(w.FM.TableClickRuns) do n = n + 1 end
    H.eq(n, rows, "and none is left over")
end)

H.test("row click: the modifiers of the press count, also when they are let go before the button (FRV-949)", function()
    local w = World()
    w.env.GetModifiedClick = function(name) return name == "CHATLINK" and "SHIFT-BUTTON1" or nil end
    w.Tab("picks")
    local pick = Pick("106")
    H.eq(w.Click(pick, "LeftButton", "", "shift"), "snipe 106 add", "Shift let go first: the sniper, not the Buy tab")
    H.eq(w.Click(pick, "RightButton", "", "shift"), "snipe 106 restart", "Shift+RMB: from 0, not the menu")
    H.eq(w.Click(pick, "LeftButton", "", "alt"), "freeze 106", "Alt")
    H.eq(w.Click(pick, "LeftButton", "", "ctrl"), "queue 106", "Ctrl")
    H.eq(w.Click(pick, "LeftButton", "shift", "ctrl alt shift"), "sticky full", "one of three still held")
    H.eq(w.Click(pick, "LeftButton", "shift", ""), "snipe 106 add", "pressed after the button: as held at the release")
    H.eq(w.Click(pick, "LeftButton", "", ""), "buy plan", "none at all: a plain click")
    H.eq(w.Click(pick, "LeftButton", "", "shift", "RightButton"), "buy plan", "the press of another button is not this click's")
    -- while you type in the chat such a click still links and does nothing else
    w.Chat(true)
    H.eq(w.Click(pick, "LeftButton", "", "shift"), "link 106", "the chat link click")
end)

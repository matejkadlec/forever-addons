-- ForeverMarket ui/ItemClicks.lua (the Inventory actions on an item anywhere: FRV-711, FRV-712, FRV-713), with the
-- decisions in core/Clicks.lua (FM.ItemClickPlan) and trade/AddPick.lua (FM.ClickCraftable, FM.ClickSnipesMaterials).
-- Rules:
--   * Ctrl+Click opens the item on Items, Middle click its price history; Add item to sniper and Open price watch have no
--     click. The marketplace's rows may have the same clicks. A plain click and a plain right-click are refused
--   * while you type in the chat the game's chat link click only links
--   * gear on the Dressing Room's click: "Also apply for gear items" on, the action runs and a Dressing Room this click
--     opened closes again, never in combat, never one open before, never while the marketplace is off or Items hidden
--     (nothing opened); off, only the Dressing Room
--   * one action per click and item, whichever ways see the click
--   * the middle and extra buttons: the item of the GameTooltip of the frame under the mouse, at the press and still
--     there at the release, never a marketplace row; a secret answer is no item. Listened to only while such a click is bound
--   * Add item to sniper: the craft's materials only for a recipe, with the first option on, and with the second one on
--     only when this character can craft it; a station it can place by skill counts
--   * a key: the hovered marketplace row's item, else the tooltip's, else one chat line
-- The hooks on the real frames and what the client answers are the in-game test's job.

local H = require("harness")

local ADDON = "addons/ForeverMarket"
local CLOTH, VEST = "2592", "2470"
local function Link(id) return "|cffffffff|Hitem:" .. id .. "::::::::25:::::|h[Item " .. id .. "]|h|r" end

-- The AddOn with the item clicks and what they open written down in w.ran ("find 2592"); the game's own frames are plain
-- tables. w.held: the modifiers; w.foci: the frames under the mouse; w.tip: the tooltip's owner and link
local function World(saved)
    local w = { ran = {}, held = {}, foci = {}, tip = {}, typing = false, combat = false, dressable = { [2470] = true }, events = {} }
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/AddPick.lua" }, function(env)
        env.ForeverMarketDB = saved
        env.HandleModifiedItemClick = function(link)
            -- the game's own handling first: the Dressing Room on Ctrl+Click
            if w.held.ctrl and not w.held.alt and w.dressable[tonumber(link:match("item:(%d+)"))] then env.DressUpFrame:Open() end
        end
    end)
    w.FM, w.env = FM, env
    FM.InitializeSavedData()
    env.IsAltKeyDown = function() return w.held.alt == true end
    env.IsControlKeyDown = function() return w.held.ctrl == true end
    env.IsShiftKeyDown = function() return w.held.shift == true end
    env.InCombatLockdown = function() return w.combat end
    w.game = { CHATLINK = "SHIFT-BUTTON1", DRESSUP = "CTRL-BUTTON1", EXPANDITEM = "SHIFT-BUTTON2" }
    env.GetModifiedClick = function(name) return w.game[name] end
    env.IsModifiedClick = function(name)
        return w.game[name] == FM.ClickOf(w.button or "LeftButton", w.held.alt, w.held.ctrl, w.held.shift)
    end
    env.GetMouseButtonClicked = function() return w.button or "LeftButton" end
    env.ChatFrameUtil = { GetActiveWindow = function() return w.typing and {} or nil end }
    env.C_Item = { IsDressableItemByID = function(id) return w.dressable[id] == true end }
    env.GetMouseFoci = function() return w.foci end
    local function Room()
        local room = { shown = false, hooks = {} }
        function room:HookScript(name, fn) self.hooks[name] = fn end
        function room:IsShown() return self.shown end
        function room:Open()
            if self.shown then return end
            self.shown = true
            if self.hooks.OnShow then self.hooks.OnShow(self) end
        end
        return room
    end
    env.DressUpFrame, env.SideDressUpFrame = Room(), Room()
    env.HideUIPanel = function(frame) frame.shown = false end
    env.GameTooltip = {
        IsShown = function() return w.tip.owner ~= nil end,
        GetOwner = function() return w.tip.owner end,
        GetItem = function() return "Item", w.tip.link end,
    }
    for _, file in ipairs({ "ui/Database.lua", "ui/ItemClicks.lua" }) do
        local chunk = assert(loadfile(ADDON .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverMarket", FM)
    end
    local function Runs(name) return function(key) w.ran[#w.ran + 1] = name .. " " .. tostring(key) end end
    local find = Runs("find")
    FM.TableFind = function(key) -- as ui/table/Render.lua: false while the marketplace is off or Items hidden (w.closed)
        find(key)
        if w.closed then return false, w.closed end
        return true
    end
    FM.ShowPriceGraph, FM.WatchOpen = Runs("history"), Runs("watch")
    env.clock = 100
    env.FireEvent("PLAYER_LOGIN")
    return w
end

-- A left or right click the game reports (route A), at a new moment; returns what ran since
local function Click(w, id, keys, button)
    w.env.clock = w.env.clock + 1
    w.held, w.button, w.ran = {}, button, {}
    for key in (keys or ""):gmatch("%a+") do w.held[key] = true end
    w.env.HandleModifiedItemClick(Link(id))
    return table.concat(w.ran, ", ")
end

-- A frame with a name and a parent
local function Frame(name, parent)
    return { GetName = function() return name end, GetParent = function() return parent end, IsForbidden = function() return false end }
end

-- The middle or an extra button pressed and released (route B); between: what happens while it is down
local function Press(w, button, between)
    w.env.clock = w.env.clock + 1
    w.held, w.button, w.ran = {}, nil, {}
    w.env.FireEvent("GLOBAL_MOUSE_DOWN", button)
    if between then between() end
    w.env.FireEvent("GLOBAL_MOUSE_UP", button)
    return table.concat(w.ran, ", ")
end

---------------------------------------------------------------- the registry's inventory group

H.test("item clicks: the defaults, a click shared with the marketplace's rows, the refused plain clicks", function()
    local FM = World().FM
    local defaults = {}
    for _, action in ipairs(FM.CLICK_ACTIONS) do
        if action.group == "inventory" then
            defaults[action.id] = FM.ClickText(action.id)
            H.eq(type(FM.ItemClickRuns[action.id]), "function", action.id .. " has its function")
        end
    end
    H.same(defaults, { ["item.find"] = "Ctrl+Click", ["item.snipe"] = "Not bound", ["item.history"] = "Middle click",
        ["item.watch"] = "Not bound" }, "as the maintainer set them")
    H.eq(FM.ClickActions("CTRL-BUTTON1", "inventory")[1].id, "item.find", "Ctrl+Click on an item")
    H.eq(FM.ClickActions("CTRL-BUTTON1", "market", "latest")[1].id, "row.recipe", "and on a row of Craft")
    H.same({ FM.SetClickBinding("item.watch", "BUTTON1") }, { false, "it picks the item up" }, "a plain click")
    H.same({ FM.SetClickBinding("item.watch", "BUTTON2") }, { false, "it uses the item" }, "a plain right-click")
    FM.GetSettings().clicks = { ["item.history"] = "BUTTON1" }
    H.eq(FM.ClickText("item.history"), "Middle click", "a saved one that is refused reads as the default")
    FM.GetSettings().clicks = {}
    local ok, lost = FM.SetClickBinding("item.snipe", "CTRL-BUTTON1")
    H.same({ ok, #lost, lost[1].id, FM.ClickText("item.find"), FM.ClickText("row.recipe") },
        { true, 1, "item.find", "Not bound", "Ctrl+Click" }, "taken within the group, the rows keep theirs")
end)

H.test("item clicks: an install that had the Ctrl+Alt+click off has Open item without a click, once", function()
    local w = World({ settings = { databaseClick = false } })
    local FM, db = w.FM, w.env.ForeverMarketDB
    H.same({ FM.ClickText("item.find"), FM.GetSettings().databaseClick, db.itemClick }, { "Not bound", nil, 1 }, "off stays off, the key is gone")
    FM.SetClickBinding("item.find", "ALT-BUTTON1")
    FM.InitializeSavedData()
    H.eq(FM.ClickText("item.find"), "Alt+Click", "a click given since stays at the next login")
    db.settings.databaseClick, db.settings.clicks, db.itemClick = false, {}, 2
    FM.InitializeSavedData()
    H.eq(FM.ClickText("item.find"), "Ctrl+Click", "marked by a newer build: left alone")
    for _, saved in ipairs({ { settings = { databaseClick = true } }, { settings = {} } }) do
        H.eq(World(saved).FM.ClickText("item.find"), "Ctrl+Click", "on, or never changed: the default")
    end
    local own = World({ settings = { databaseClick = false, clicks = { ["item.find"] = "SHIFT-BUTTON4" } } })
    H.eq(own.FM.ClickText("item.find"), "Shift+Button 4", "a click of its own stays")
end)

---------------------------------------------------------------- what a click does

H.test("item clicks: the plan: the chat, the gear option, the Dressing Room closed only when this click opened it", function()
    local Plan = World().FM.ItemClickPlan
    local function Is(c, run, close, what) H.same({ Plan(c) }, { run, close }, what) end
    Is({}, false, false, "no action")
    Is({ action = "item.find", typing = true, chatLink = true, gear = true }, false, false, "the chat link click while you type")
    Is({ action = "item.find", chatLink = true, gear = true }, true, false, "the same click without the chat")
    Is({ action = "item.find", typing = true, gear = true }, true, false, "another click while you type")
    local gear = { action = "item.find", dressUp = true, dressable = true, gear = true, opened = true }
    Is(gear, true, true, "gear: runs, the Dressing Room closes")
    gear.combat = true
    Is(gear, true, false, "in combat it stays open")
    gear.combat, gear.opened = false, false
    Is(gear, true, false, "open before: it stays")
    gear.gear, gear.opened = false, true
    Is(gear, false, false, "the option off: only the Dressing Room")
    gear.dressable = false
    Is(gear, true, true, "an item that cannot be tried on: the option says nothing")
    Is({ action = "item.find", dressable = true, gear = false }, true, false, "another click than the Dressing Room's")
    Is({ action = "item.watch", dressUp = true, dressable = true, opened = true }, true, false, "another action never closes it")
end)

H.test("item clicks: the game's modified item click, after its own handling: Ctrl+Click finds, Ctrl+Alt no longer", function()
    local w = World()
    H.eq(Click(w, CLOTH, "ctrl"), "find 2592", "Ctrl+Click")
    H.eq(Click(w, CLOTH, "ctrl alt"), "", "Ctrl+Alt+Click")
    H.eq(Click(w, CLOTH), "", "a plain click")
    H.eq(Click(w, CLOTH, "ctrl", "RightButton"), "", "Ctrl+Right-click")
    w.typing = true
    w.FM.SetClickBinding("item.watch", "SHIFT-BUTTON1")
    H.eq(Click(w, CLOTH, "shift"), "", "Shift+Click while you type: the link only")
    H.eq(w.FM.ItemClickStatus():find("nothing, the click links it to the chat", 1, true) ~= nil, true, w.FM.ItemClickStatus())
    w.typing = false
    H.eq(Click(w, CLOTH, "shift"), "watch 2592", "without the chat")
    -- gear: the Dressing Room the click opened closes, one open before stays
    H.eq(Click(w, VEST, "ctrl"), "find 2470", "gear")
    H.eq(w.env.DressUpFrame.shown, false, "no Dressing Room left")
    w.env.DressUpFrame:Open()
    Click(w, VEST, "ctrl")
    H.eq(w.env.DressUpFrame.shown, true, "one open before stays")
    w.env.DressUpFrame.shown, w.combat = false, true
    H.same({ Click(w, VEST, "ctrl"), w.env.DressUpFrame.shown }, { "find 2470", true }, "in combat it is not closed")
    w.env.DressUpFrame.shown, w.combat = false, false
    w.FM.GetSettings().clickFindGear = false
    H.same({ Click(w, VEST, "ctrl"), w.env.DressUpFrame.shown }, { "", true }, "the option off: the Dressing Room only")
    H.eq(Click(w, CLOTH, "ctrl"), "find 2592", "other items as before")
end)

H.test("item clicks: the marketplace off or Items hidden: the Dressing Room of a click on gear stays (review round 1 of PR 288)", function()
    local w = World()
    for _, why in ipairs({ "off", "hidden", false }) do
        w.closed, w.env.DressUpFrame.shown = why or nil, false
        H.eq(Click(w, VEST, "ctrl"), "find 2470", "asked once")
        H.eq(w.env.DressUpFrame.shown, why ~= false, tostring(why) .. ": open only when the item did not open")
    end
end)

H.test("item clicks: one action per click and item", function()
    local w = World()
    Click(w, CLOTH, "ctrl")
    w.env.HandleModifiedItemClick(Link(CLOTH)) -- a bag AddOn's button reporting the same click
    H.eq(table.concat(w.ran, ", "), "find 2592", "once")
    w.env.HandleModifiedItemClick(Link("2997"))
    H.eq(table.concat(w.ran, ", "), "find 2592, find 2997", "another item")
    -- both routes: a bag AddOn whose button takes the middle click too
    local slot = Frame("BagSlot1", w.env.UIParent)
    w.foci, w.tip = { slot }, { owner = slot, link = Link(CLOTH) }
    H.eq(Press(w, "MiddleButton", function()
        w.button = "MiddleButton"
        w.env.HandleModifiedItemClick(Link(CLOTH))
    end), "history 2592", "seen twice, run once")
end)

H.test("item clicks: the AH's browse list, a Buy page's item and its icon, the profession window's reagents", function()
    local w = World()
    local env = w.env
    local function Scripted()
        local frame = { hooks = {} }
        function frame:HookScript(name, fn) self.hooks[name] = fn end
        return frame
    end
    local display = Scripted()
    display.ItemButton = Scripted()
    function display:GetItemKey() return { itemID = 4234 } end
    local browse = { OnBrowseResultSelected = function() end }
    env.AuctionHouseFrame = { BrowseResultsFrame = browse, ItemBuyFrame = { ItemDisplay = display } }
    env.FireEvent("ADDON_LOADED", "Blizzard_AuctionHouseUI")
    local reagent = Scripted()
    function reagent:GetReagent() return { itemID = 2318 } end
    local form = { Init = function() end, GetSlots = function() return { { Button = reagent } } end }
    env.ProfessionsFrame = { CraftingPage = { SchematicForm = form } }
    env.FireEvent("ADDON_LOADED", "Blizzard_Professions")
    form:Init()
    w.held = { ctrl = true }
    env.clock = 200
    browse:OnBrowseResultSelected({ itemKey = { itemID = 2997 } })
    env.clock = 201
    display.ItemButton.hooks.OnClick(display.ItemButton, "LeftButton")
    display.hooks.OnClick(display, "LeftButton") -- the same click
    env.clock = 202
    display.hooks.OnClick(display, "RightButton")
    env.clock = 203
    reagent.hooks.OnMouseUp(reagent, "LeftButton")
    w.held = {}
    env.clock = 204
    browse:OnBrowseResultSelected({ itemKey = { itemID = 2997 } })
    H.eq(table.concat(w.ran, ", "), "find 2997, find 4234, find 2318", "each once; no plain click and no right-click")
end)

---------------------------------------------------------------- the middle and extra buttons

H.test("item clicks: the middle button: the tooltip's item of the frame under the mouse, at the press and the release", function()
    local w = World()
    local bag = Frame("Bag", w.env.UIParent)
    local slot = Frame("BagSlot1", bag)
    local icon = Frame(nil, slot)
    w.foci, w.tip = { slot }, { owner = slot, link = Link(CLOTH) }
    H.eq(Press(w, "MiddleButton"), "history 2592", "on the tooltip's button")
    H.eq(w.FM.ItemClickStatus(), "Middle click (the mouse button), BagSlot1, item:2592: Show price history", "/fm status")
    w.foci = { icon }
    H.eq(Press(w, "MiddleButton"), "history 2592", "on a part of it")
    w.foci = { bag }
    H.eq(Press(w, "MiddleButton"), "history 2592", "on the frame it is a part of")
    w.foci = { slot }
    H.eq(Press(w, "Button4"), "", "a button nobody has")
    H.eq(Press(w, "LeftButton"), "", "the left one is the game's click")
    H.eq(Press(w, "MiddleButton", function() w.foci = { Frame("Elsewhere", w.env.UIParent) } end), "", "the mouse left it")
    H.eq(Press(w, "MiddleButton"), "", "a tooltip of something else than what is under the mouse")
    w.foci, w.tip = { slot }, {}
    H.eq(Press(w, "MiddleButton"), "", "no tooltip")
    H.eq(w.FM.ItemClickStatus(), "Middle click (the mouse button), no item: nothing, no tooltip is shown", "and /fm status says why")
    w.tip = { owner = slot }
    H.eq(Press(w, "MiddleButton"), "", "a tooltip without an item")
    w.foci, w.tip = { w.env.UIParent }, { owner = w.env.UIParent, link = Link(CLOTH) }
    H.eq(Press(w, "MiddleButton"), "", "the world's tooltip")
    -- a press that another one replaced
    w.foci, w.tip = { slot }, { owner = slot, link = Link(CLOTH) }
    H.eq(Press(w, "MiddleButton", function() w.env.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton") end), "", "another button pressed meanwhile")
end)

H.test("item clicks: a secret or failing answer of a frame is no item and no error", function()
    local w = World()
    local SECRET = {}
    w.env.issecretvalue = function(v) return v == SECRET end
    local slot = Frame("BagSlot1", w.env.UIParent)
    local function None(what) H.same({ Press(w, "MiddleButton"), w.FM.ItemUnderMouse() }, { "", nil }, what) end
    w.foci, w.tip = { slot }, { owner = slot, link = SECRET }
    None("a secret link")
    w.tip = { owner = SECRET, link = Link(CLOTH) }
    None("a secret owner")
    w.foci, w.tip = SECRET, { owner = slot, link = Link(CLOTH) }
    None("secret frames under the mouse")
    w.foci = { SECRET }
    None("a secret frame among them")
    local forbidden = Frame("Forbidden", slot)
    forbidden.IsForbidden = function() return true end
    forbidden.GetParent = function() error("forbidden") end
    w.foci = { forbidden }
    None("a forbidden frame")
    w.foci, w.env.GameTooltip.GetItem = { slot }, function() error("no item") end
    None("an error")
end)

H.test("item clicks: the mouse is listened to only while an action has the middle or an extra button", function()
    local w = World()
    local FM = w.FM
    H.eq(FM.ItemClicksListen(), true, "Middle click is the default")
    FM.SetClickBinding("item.history", "ALT-BUTTON1")
    H.eq(FM.ItemClicksListen(), false, "none has one")
    local slot = Frame("BagSlot1", w.env.UIParent)
    w.foci, w.tip = { slot }, { owner = slot, link = Link(CLOTH) }
    H.eq(Press(w, "MiddleButton"), "", "nothing runs")
    FM.SetClickBinding("row.watch", "BUTTON4")
    H.eq(FM.ItemClicksListen(), false, "a row's click needs none")
    FM.SetClickBinding("item.watch", "BUTTON5")
    H.eq(FM.ItemClicksListen(), true, "an extra button")
    H.eq(Press(w, "Button5"), "watch 2592", "at once")
end)

---------------------------------------------------------------- the item under the mouse: keys

H.test("item clicks: a key takes the hovered row's item, else the tooltip's, else says so; rows have no Inventory clicks", function()
    local w = World()
    local FM, env = w.FM, w.env
    local row = Frame("Row", env.UIParent)
    local cell = Frame(nil, row)
    local shown = { key = "7542:12733" }
    FM.TableRowOf = function(frame) if frame == row then return true, shown end return false end
    FM.TableUI = { ItemOf = function(r) return not r.bundle and r.key or nil end }
    w.foci, w.tip = { cell }, { owner = row, link = Link(CLOTH) }
    H.same(FM.ItemUnderMouse(), { key = "7542:12733", id = "7542" }, "the row's, before the tooltip's")
    H.eq(Press(w, "MiddleButton"), "", "its middle click is the Marketplace action's")
    local slot = Frame("BagSlot1", env.UIParent)
    w.foci, w.tip = { slot }, { owner = slot, link = Link(CLOTH) }
    H.same(FM.ItemUnderMouse(), { key = CLOTH, id = CLOTH }, "the tooltip's")
    -- each binding of Bindings.xml calls its action
    local chunk = assert(loadfile(ADDON .. "/ForeverMarket.lua"))
    setfenv(chunk, env)
    chunk("ForeverMarket", FM)
    FM.ItemSnipe = function(key) w.ran[#w.ran + 1] = "snipe " .. key end
    w.ran = {}
    local xml = assert(io.open(ADDON .. "/Bindings.xml", "r")):read("*a")
    for _, name in ipairs({ "FIND", "SNIPE", "HISTORY", "WATCH" }) do
        local call = xml:match('name="FOREVERMARKET_ITEM_' .. name .. '".->%s*([%w_]+)%(%);')
        H.eq(type(env[call]), "function", name .. ": " .. tostring(call))
        env[call]()
    end
    H.eq(table.concat(w.ran, ", "), "find 2592, snipe 2592, history 2592, watch 2592", "each its own")
    w.ran, w.tip = {}, {}
    local lines = #env.printed
    env.ForeverMarket_ItemFind()
    H.same({ #w.ran, #env.printed - lines }, { 0, 1 }, "nothing under the mouse: one line")
    H.eq(env.printed[#env.printed]:find("No item under the mouse.", 1, true) ~= nil, true, env.printed[#env.printed])
end)

---------------------------------------------------------------- Add item to sniper

H.test("item clicks: craftable: this character knows the recipe, every station is there or placeable by skill", function()
    local FM = World().FM
    local stations = {}
    FM.CraftStations = function() return stations end
    local function Is(craft, can, what) H.eq(FM.ClickCraftable(craft), can, what) end
    local craft = { learned = true }
    Is(nil, false, "no recipe")
    Is(craft, true, "known, no station")
    Is({ learned = false }, false, "not learned")
    Is({ learned = true, other = true, charName = "Bee" }, false, "another character's")
    stations = { { have = true, gap = 0 } }
    Is(craft, true, "a station learned or held")
    stations = { { have = false, gap = 0 } }
    Is(craft, true, "placeable by skill, or its skill not known yet")
    stations = { { have = false, gap = 3 } }
    Is(craft, false, "over the skill")
    stations = { { have = true, gap = 12 } }
    Is(craft, true, "its Blueprint learned")
    stations = { { have = true, gap = 0 }, { have = false, gap = 1 } }
    Is(craft, false, "every one counts")
end)

H.test("item clicks: the materials or the item, for each choice of the two options", function()
    local FM = World().FM
    FM.CraftStations = function() return {} end
    local known, other, unlearned = { learned = true }, { learned = true, other = true, char = "B" }, { learned = false }
    local function Is(materials, craftable, want, what)
        local s = { clickSnipeMaterials = materials, clickSnipeCraftable = craftable }
        H.same({ FM.ClickSnipesMaterials(known, s), FM.ClickSnipesMaterials(other, s), FM.ClickSnipesMaterials(unlearned, s),
            FM.ClickSnipesMaterials(nil, s) }, want, what)
    end
    Is(true, true, { true, false, false, false }, "both on: only what you can craft")
    Is(true, false, { true, true, true, false }, "the second off: every recipe")
    Is(false, true, { false, false, false, false }, "the first off: the item")
    Is(false, false, { false, false, false, false }, "both off: the item")
    H.same({ FM.DEFAULTS.clickSnipeMaterials, FM.DEFAULTS.clickSnipeCraftable }, { true, true }, "both on by default")
end)

H.test("item clicks: Add item to sniper opens the dialog or the window, never both; per auction and the sniper off only say so", function()
    local w = World()
    local FM = w.FM
    local use, kind, opened = { "craft", { learned = true } }, "commodity", {}
    FM.CraftStations = function() return {} end
    FM.TableCraftUse = function() return use[1], use[2] end
    FM.SnipeKind = function() return kind end
    FM.AddPickOpen = function(...) opened[#opened + 1] = table.concat({ "dialog", ... }, " ") end
    FM.ShowSnipe = function(...) opened[#opened + 1] = table.concat({ "window", ... }, " ") end
    local passes = 0
    FM.EnsureTrade = function() passes = passes + 1 end
    local function Opens()
        opened = {}
        local lines = #w.env.printed
        FM.ItemSnipe(CLOTH)
        return table.concat(opened, ", "), #w.env.printed - lines
    end
    H.same({ Opens() }, { "dialog 2592 craft snipe", 0 }, "a craft you know")
    H.eq(passes, 1, "no numbers in this session yet: they are asked for")
    FM.trade = { crafts = {} }
    Opens()
    H.eq(passes, 1, "with numbers nothing is")
    kind = "item"
    H.same({ Opens() }, { "dialog 2592 craft snipe", 0 }, "gear you craft: its materials")
    use = { "learn", { learned = false } }
    H.same({ Opens() }, { "", 1 }, "not learned and sold per auction: one line")
    kind = "commodity"
    H.same({ Opens() }, { "window 2592 price", 0 }, "not learned: the item")
    FM.GetSettings().clickSnipeCraftable = false
    H.same({ Opens() }, { "dialog 2592 learn snipe", 0 }, "only when craftable off: its materials")
    FM.GetSettings().clickSnipeMaterials = false
    H.same({ Opens() }, { "window 2592 price", 0 }, "materials off: the item")
    use, kind = {}, "unknown"
    H.same({ Opens() }, { "window 2592 price", 0 }, "no recipe, its kind not known yet")
    FM.SetPartEnabled("sniper", false)
    H.same({ Opens() }, { "", 1 }, "the sniper off: its line")
end)

---------------------------------------------------------------- the notes on the settings page

H.test("item clicks: what else a click does on an item, as the game and the loaded AddOns have it", function()
    local w = World()
    local FM, loaded = w.FM, {}
    w.env.C_AddOns = { IsAddOnLoaded = function(name) return loaded[name] == true end }
    local function Notes(id, binding)
        FM.SetClickBinding(id, binding)
        return table.concat(FM.ItemClickNotes(id), "; ")
    end
    H.eq(Notes("item.find", "CTRL-BUTTON1"), "", "the gear option covers the Dressing Room")
    H.eq(Notes("item.watch", "CTRL-BUTTON1"), "Dressing Room", "the others")
    H.eq(Notes("item.watch", "SHIFT-BUTTON1"), "link to chat, AH search, split a stack", "the chat link")
    H.eq(Notes("item.watch", "SHIFT-BUTTON2"), "the game's item details", "the item details")
    H.eq(Notes("item.watch", "ALT-BUTTON1"), "", "Alt+Click, neither AddOn loaded")
    loaded = { Auctionator = true, Bagnon = true }
    H.eq(Notes("item.watch", "ALT-BUTTON1"), "Auctionator posts a bag item at the AH; Bagnon flashes the same items", "both loaded")
    w.game.CHATLINK = "CTRL-SHIFT-BUTTON1"
    H.eq(Notes("item.watch", "SHIFT-BUTTON1"), "", "the game's click moved: read live")
    H.eq(Notes("item.watch", "NONE"), "", "not bound")
end)

local _, FM = ...

-- The help source (FRV-448, analysis FRV-307 in docs/forevermarket-introduction.md): every tab and list of Items,
-- every tab group, both key bindings, every click, modified click, mouse gesture and key the AddOn reads, every /fm
-- word and the sniper's help lines, in one place. /fm is dispatched from it (core/SlashCommands.lua), Settings > Tabs,
-- the default keys and the sniper's ? read it, and the help page and the tour show it. Tables only: no frame and no
-- client call, so a test loads it alone.
--
-- The rule (addons/ForeverMarket/AGENTS.md): a change that adds, renames or removes a tab, a key binding, a modified
-- click, a mouse gesture or a slash command updates this file in the same change; tests/forevermarket/guide_test.lua
-- fails while an entry is missing.

local GUIDE = {}
FM.GUIDE = GUIDE

---------------------------------------------------------------- tabs and groups

-- One entry per tab id of FM.TableTabs (ui/table/Tabs.lua) and per list of Items (TAB_BY_ID's listOf entries; the
-- Gear views of Favorites and Ignored are views of those lists, not lists of their own). text: what it is for, one
-- sentence (Settings > Tabs shows it as the checkbox's tooltip); needs: what it shows nothing without (optional)
GUIDE.tabs = {
    picks = { text = "The plan: what to craft, flip, buy from vendors or list from your bags with your budget.",
        needs = "scans over about two hours for sales rates, and your recipes read" },
    latest = { text = "Every recipe you know (and those to learn while Include not learned recipes is checked) with what a craft earns.",
        needs = "your recipes read" },
    flips = { text = "Items to buy and list again: AH flips (Underpriced, Buy-out, Dip) and Vendor flips, items vendors sell for less than the AH pays.",
        needs = "about a day of prices, and for Vendor flips the vendors you opened once" },
    sell = { text = "What you hold with a price to list at, posted from the table.",
        needs = "the Auction House open" },
    auctions = { text = "Your auctions on this character: running, sold and ended ones, with Undercut and Ahead.",
        needs = "the Auction House open, and your mailbox for sold and expired ones" },
    learn = { text = "Every recipe still to learn, with what it costs and how it pays back.",
        needs = "your recipes read, and the trainers and vendors you opened once" },
    farm = { text = "Mobs to farm, from Questie's drop data and your own farm log.",
        needs = "Questie (TomTom for the arrow)" },
    upgrades = { text = "Gear on the AH that beats what you wear, scored by Pawn.",
        needs = "Pawn" },
    perf = { text = "The graph of your AH result: the AH's money and what you hold from the AH.",
        needs = "your sales and purchases at the Auction House" },
    database = { text = "Every item with prices; its dropdown lists your Watchlist, Favorites or Ignored items instead.",
        needs = "one scan" },
    -- the lists of Items (FRV-328)
    watch = { text = "Your price watches; right-click any row on any tab > Watch item price... adds one." },
    favs = { text = "The items you favorized; right-click any row > Favorize this item adds one." },
    ignored = { text = "Items hidden from the other tabs and the picks; right-click a row > Stop ignoring this item brings one back." },
}

-- One line per group of the tab strip (TAB_STRIP.groups): what the group's tabs are for
GUIDE.groups = {
    market = { text = "What to do with your gold now: the plan, crafts and flips." },
    ah = { text = "What you can post and what you have listed, only while the Auction House is open." },
    character = { text = "Recipes to learn, mobs to farm and gear to buy." },
    overview = { text = "Your profit, and every item with its prices." },
}

---------------------------------------------------------------- key bindings

-- One entry per <Binding> of Bindings.xml: key = the default key it is given (ForeverMarket.lua DEFAULT_KEYS), order =
-- its place in lists
GUIDE.keys = {
    FOREVERMARKET_TABLE = { key = "U", order = 1, text = "Opens or closes the marketplace." },
    FOREVERMARKET_SNIPE = { key = "Y", order = 2, text = "Opens or closes the sniper window." },
}

---------------------------------------------------------------- clicks, gestures and keys

-- The help page's groups of clicks, in their order
GUIDE.clickSections = {
    { id = "game", name = "Anywhere in the game" },
    { id = "market", name = "The marketplace" },
    { id = "rows", name = "The marketplace's rows" },
    { id = "sniper", name = "The sniper" },
    { id = "items", name = "Item tooltips and chat" },
}

-- Every click, modified click, mouse gesture and key the AddOn reads, under the ids of the analysis's table "Clicks
-- and gestures". section: the help page's group; where: where it works; keys: the gesture ("Shift+click"); hint: the
-- short text of a tooltip's hint line where one reads it; text: the help page's sentence; tabs: the tabs a row click
-- works on (ids of FM.TableTabs and lists of Items), where not every tab has it; binding: a key binding's entry, shown
-- as it is bound now; shared: the shared file JimsForeverAddOns.lua reads it, not this AddOn's own code
GUIDE.clicks = {
    -- anywhere in the game
    { id = "key.table", section = "game", where = "Anywhere", keys = GUIDE.keys.FOREVERMARKET_TABLE.key,
        binding = "FOREVERMARKET_TABLE", text = "Opens or closes the marketplace." },
    { id = "key.snipe", section = "game", where = "Anywhere", keys = GUIDE.keys.FOREVERMARKET_SNIPE.key,
        binding = "FOREVERMARKET_SNIPE", text = "Opens or closes the sniper window." },
    { id = "item.find", section = "game", where = "Any item: bags, bank, a chat link, the Auction House, the profession window",
        keys = "Ctrl+Alt+click", text = "Opens the marketplace on Items with the item found (not with Shift held; Settings > Marketplace switches it off)." },
    { id = "ah.buttons", section = "game", where = "The Auction House's title bar", keys = "FM: table, FM: scan, FM: snipe",
        text = "Open or close the marketplace, start a deep scan by hand, open or close the sniper window." },
    { id = "window.esc", section = "game", where = "Every window of the AddOn", keys = "Esc",
        text = "Closes it (all sticky tooltips at once)." },
    { id = "window.drag", section = "game", where = "Every window of the AddOn", keys = "Left-drag",
        text = "Moves it; not in combat." },
    { id = "minimap.click", section = "game", where = "The Jim's Forever AddOns minimap button", keys = "Click",
        hint = "overview", text = "Opens the overview page of Jim's Forever AddOns.", shared = true },
    { id = "minimap.menu", section = "game", where = "The Jim's Forever AddOns minimap button", keys = "Right-click",
        hint = "open an AddOn's settings", text = "A menu of the AddOns' settings: Marketplace opens this AddOn's.", shared = true },
    { id = "minimap.drag", section = "game", where = "The Jim's Forever AddOns minimap button", keys = "Drag",
        text = "Moves it around the minimap.", shared = true },

    -- the marketplace
    { id = "table.wheel", section = "market", where = "The marketplace's list", keys = "Mouse wheel",
        text = "Scrolls the list." },
    { id = "header.sort", section = "market", where = "A column header", keys = "Click", hint = "sort by this column",
        text = "Sorts by the column; a second click flips the direction." },
    { id = "header.sortNext", section = "market", where = "A column header", keys = "Shift+click",
        hint = "sort by it next (after the columns already sorted); again to flip it",
        text = "Adds the column as the next sort level, after the columns already sorted; again flips it." },
    { id = "tip.shift", section = "market", where = "The marketplace's boxes, dropdowns and checkboxes", keys = "Shift held",
        text = "Shows their tooltips (Settings > Marketplace: Input tooltips only while Shift is held)." },
    { id = "box.enter", section = "market", where = "Number and money boxes", keys = "Enter, Esc",
        text = "Enter or a click elsewhere applies the value, Esc puts the saved one back." },
    { id = "hidden.show", section = "market", where = "\"N hidden\" in Picks' footer", keys = "Click",
        hint = "show them all again", text = "Shows the flip picks you hid again." },
    { id = "pick.amount", section = "market", where = "A pick's Amount on Picks", keys = "Click, type, Enter",
        text = "Your own amount for the pick: the plan is made again around it. Empty and Enter: the plan's number; Esc: the old one." },
    { id = "chart.dot", section = "market", where = "Profit and the price history", keys = "Hover a dot",
        text = "Shows the period's numbers; on Profit, Shift held lists every entry." },
    { id = "sell.post", section = "market", where = "Sell's post bar", keys = "Post",
        text = "Posts the auction; a price under half the cheapest listing needs a second click." },
    { id = "auctions.cancel", section = "market", where = "A running auction on Auctions", keys = "Ban icon",
        hint = "cancel it at the AH", text = "Cancels the auction at the AH; one with a bid on it needs a second click within 10 seconds." },
    { id = "auctions.cancelNext", section = "market", where = "Auctions", keys = "Cancel undercut",
        text = "Cancels your next undercut auction, one per click." },
    { id = "auctions.scan", section = "market", where = "Auctions", keys = "Undercut scan",
        text = "Searches each of your items once for fresh prices; again while it runs stops it." },
    { id = "watch.type", section = "market", where = "The price watch dialog", keys = "Typing into a condition's box",
        text = "Checks that condition." },

    -- the marketplace's rows
    { id = "row.search", section = "rows", where = "A row", keys = "Click", hint = "search at the AH",
        tabs = { "picks", "latest", "flips", "learn", "upgrades", "auctions", "database", "watch", "favs", "ignored" },
        text = "Searches what the row buys at the Auction House (in Auctionator's Shopping tab when it is loaded); away from it a line in the chat." },
    { id = "row.snipe", section = "rows", where = "A row, at the Auction House", keys = "Shift+click",
        hint = "snipe", tabs = { "picks", "latest", "flips", "learn", "database", "watch", "favs", "ignored" },
        text = "Snipes what the row buys: a pick every AH purchase of its plan, a Craft or Learn row its main material." },
    { id = "row.snipeRestart", section = "rows", where = "A row, at the Auction House", keys = "Shift+right-click",
        tabs = { "picks", "latest", "flips", "learn", "database", "watch", "favs", "ignored" },
        text = "Snipes the same with Bought now from 0." },
    { id = "row.link", section = "rows", where = "A row", keys = "Shift+click", hint = "link to chat",
        text = "Links the item in the chat box: away from the Auction House or with nothing to snipe; on Sell and Auctions always; on Farm the best drop." },
    { id = "row.recipe", section = "rows", where = "A row whose item this character can craft", keys = "Ctrl+click",
        tabs = { "picks", "latest", "flips", "learn", "database", "watch", "favs", "ignored" },
        text = "Opens the profession window on the recipe, a pick's crafts in the count box." },
    { id = "row.sticky", section = "rows", where = "A row", keys = "Alt+click", hint = "make this tooltip sticky",
        text = "Opens the row's tooltip as a window of its own that stays." },
    { id = "row.menu", section = "rows", where = "A row", keys = "Right-click", hint = "for more options",
        tabs = { "picks", "latest", "flips", "sell", "auctions", "learn", "upgrades", "database", "watch", "favs", "ignored" },
        text = "Opens the row's menu: watch its price, favorize or ignore it, snipe its materials, its price history and more." },
    { id = "farm.waypoint", section = "rows", where = "A Farm row", keys = "Click", tabs = { "farm" },
        text = "A TomTom arrow to the spawns or the dungeon's entrance; without TomTom the place in the chat." },
    { id = "upgrade.buy", section = "rows", where = "An Upgrades row, at the Auction House", keys = "Shift+click",
        hint = "find this listing and buy it", tabs = { "upgrades" },
        text = "Opens the buy window on that listing (a set: its next piece)." },
    { id = "upgrade.tryOn", section = "rows", where = "An Upgrades row", keys = "Ctrl+click", hint = "try it on",
        tabs = { "upgrades" }, text = "Shows it in the Dressing Room." },
    { id = "upgrade.compare", section = "rows", where = "An Upgrades row", keys = "Shift held", tabs = { "upgrades" },
        text = "Shows the item you wear beside the tooltip." },
    { id = "sell.select", section = "rows", where = "A Sell row", keys = "Click", hint = "select it for the post bar",
        tabs = { "sell" }, text = "Selects the row for the post bar; at the Auction House its price is checked." },

    -- the sniper
    { id = "snipe.wheel", section = "sniper", where = "Anywhere on the screen while sniping runs", keys = "Mouse wheel",
        text = "Buys the newest offer at or under your price: one step, up or down, without Shift." },
    { id = "snipe.confirm", section = "sniper", where = "The same", keys = "A second wheel step",
        text = "Confirms the purchase, with Confirm every purchase with a second wheel step on (Settings > Sniper)." },
    { id = "snipe.shiftWheel", section = "sniper", where = "The same", keys = "Shift + mouse wheel",
        text = "Never buys: scrolls and zooms as usual." },
    { id = "snipe.buy", section = "sniper", where = "A sniper row", keys = "Buy",
        text = "Buys that row's offer." },
    { id = "snipe.edit", section = "sniper", where = "A sniper row", keys = "Click",
        text = "Loads the item into the add row." },
    { id = "snipe.rowMenu", section = "sniper", where = "A sniper row", keys = "Right-click",
        text = "Watch price instead: a price watch in place of the snipe." },
    { id = "snipe.drop", section = "sniper", where = "The sniper window", keys = "Drag an item onto it",
        text = "Puts the item into the add row." },
    { id = "snipe.shiftClick", section = "sniper", where = "Bags, a chat link, an Auction House row", keys = "Shift+click",
        text = "Puts the item into the add row while its item box has the focus." },
    { id = "snipe.keys", section = "sniper", where = "The add row", keys = "Up, Down, Enter, Tab",
        text = "Up and Down mark a suggestion, Enter takes it and then adds; Tab and Shift+Tab walk item, gold, silver, copper, max units." },
    { id = "snipe.clearAll", section = "sniper", where = "The sniper", keys = "Clear all, twice",
        text = "Empties the list: a second click within 3 seconds." },
    { id = "snipe.close", section = "sniper", where = "The sniper window", keys = "Its X, Esc or its key",
        text = "Closed by hand, it does not come back by itself when the Auction House opens." },

    -- item tooltips and chat
    { id = "item.shift", section = "items", where = "An item's tooltip", keys = "Shift held",
        text = "Adds the grey detail lines of its cost section: hold Shift, then point at the item." },
    { id = "chat.history", section = "items", where = "A price watch's chat line", keys = "Click a price",
        text = "Opens the item's price history." },
    { id = "chat.watchlist", section = "items", where = "A price watch's chat line", keys = "Click Watchlist",
        text = "Opens Items with its Watchlist." },
    { id = "chat.versions", section = "items", where = "The [JFA] login line", keys = "Click [versions]",
        text = "Lists the loaded Jim's Forever AddOns with their versions.", shared = true },
}

---------------------------------------------------------------- slash commands

-- Every word /fm takes, in the order of its help list (/fm help, the settings page's About tab): word, args (shown
-- after it), text (its help line), level (first: what a new player needs; more: later; debug: what is stored and why),
-- usage (the help line's own form where one line covers two words). alias: a second word of the same command (its
-- word's entry), no help line of its own. core/SlashCommands.lua has one handler per word
GUIDE.commands = {
    { word = "", text = "Open or close the marketplace", level = "first" },
    { word = "table", alias = "" },
    { word = "on", text = "Turn the marketplace and the sniper on", level = "first" },
    { word = "off", text = "Turn the marketplace and the sniper off (the scans, logs and tooltips go on)", level = "first" },
    { word = "market", args = "<on|off>", text = "Turn the marketplace on or off: the market table and its plan", level = "first" },
    { word = "sniper", args = "<on|off>", text = "Turn the sniper on or off: its window and its searches", level = "first" },
    { word = "snipe", text = "Open or close the snipe window (sniping runs while it is open at the AH)", level = "first" },
    { word = "upgrades", text = "Open the marketplace on Upgrades: gear on the AH that beats what you wear (needs Pawn)", level = "more" },
    { word = "watch", args = "<item link or ID>", text = "Watch an item's price: its price watch (or right-click a row > Watch item price...)", level = "more" },
    { word = "watchlist", text = "Open the marketplace on the Watchlist: your price watches", level = "more" },
    { word = "status", text = "What is stored, last scans", level = "debug" },
    { word = "scan", text = "Deep scan now (AH open, once per 15 min)", level = "first" },
    { word = "scanlog", args = "[n]", text = "The last deep scan attempts (10 without n): what the AH was busy with and what came back", level = "debug" },
    { word = "exclude", usage = "exclude / include", args = "<item links or IDs>",
        text = "Ignore items in the marketplace and its picks (or right-click a row > Ignore this item)", level = "more" },
    { word = "include", alias = "exclude" },
    { word = "excluded", text = "List ignored items", level = "more" },
    { word = "chars", text = "Your characters on this realm and faction: gold, last seen, saved bags, bank and mailbox", level = "more" },
    { word = "forget", args = "<name>", text = "Forget a deleted, renamed or moved character (its logs stay)", level = "more" },
    { word = "item", args = "<item link or ID>", text = "Market summary of one item (and your crafts of it) and its history window", level = "more" },
    { word = "held", text = "What the Profit tab's \"Held from the AH\" is made of, now and in its last readings", level = "debug" },
    { word = "tooltip", args = "<on|off>", text = "Show auction house pricing on item tooltips", level = "more" },
    { word = "autoscan", args = "<on|off>", text = "Deep scan when the AH opens", level = "more" },
    { word = "rescan", args = "<on|off>", text = "Deep scan again every 15 min while the AH is open", level = "more" },
    { word = "auctionator", args = "<on|off>", text = "Feed Auctionator from Forever Marketplace", level = "more" },
    { word = "options", text = "Open the settings panel", level = "first" },
    { word = "config", alias = "options" },
    { word = "wipe", args = "confirm", text = "Delete all market data of this realm and faction", level = "more" },
    { word = "help", text = "This list", level = "first" },
}

-- A command's help line as /fm help prints it after "/fm ": its word (or usage) and its args
function FM.GuideCommandLine(entry)
    local usage = entry.usage or entry.word
    if entry.args then usage = (usage ~= "" and (usage .. " ") or "") .. entry.args end
    return usage
end

---------------------------------------------------------------- the sniper's help

-- The lines of the sniper window's ? (ui/SniperPanel.lua), in their order
GUIDE.sniper = {
    "Runs while this window is open at the Auction House; pauses in combat and during a deep scan.",
    "Scroll the mouse wheel anywhere to buy the newest offer at or under your price, or click Buy in its row. Hold Shift to scroll a window instead: Shift + wheel never buys.",
    "Never pays more than your price, the offers you saw or the budget.",
    "Only stackable items; your own auctions are never bought.",
    "Marketplace: Shift+click a row, or in its right-click menu Snipe materials... (Add plan to sniper on Picks).",
}

---------------------------------------------------------------- lookups

-- A click entry by its id, nil for an unknown id
local clickById
function FM.GuideClick(id)
    if not clickById then
        clickById = {}
        for _, entry in ipairs(GUIDE.clicks) do clickById[entry.id] = entry end
    end
    return clickById[id]
end

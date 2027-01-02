local _, FM = ...

-- The help source (FRV-448, analysis FRV-307 in docs/foreverfreemarket-introduction.md): every tab and list of Items,
-- every tab group, both key bindings, every click, modified click, mouse gesture and key the AddOn reads, every /ffm
-- word and the sniper's help lines, in one place. /ffm is dispatched from it (core/SlashCommands.lua), Settings > Tabs,
-- the default keys and the sniper's ? read it, and the help page and the tour show it. Tables only: no frame and no
-- client call, so a test loads it alone.
--
-- The rule (addons/ForeverFreeMarket/AGENTS.md): a change that adds, renames or removes a tab, a key binding, a modified
-- click, a mouse gesture or a slash command updates this file in the same change; tests/foreverfreemarket/guide_test.lua
-- fails while an entry is missing.

local GUIDE = {}
FM.GUIDE = GUIDE

-- The help page's text of Auto-refresh (table.autoRefresh below) before and after the data feed's place in it
local AUTO_REFRESH_BEFORE = "Checked (the default), what you tick in Settings > General > Auto-refresh triggers makes a new Picks plan and computes the other tabs, as Refresh does: at first a finished deep scan, "
local AUTO_REFRESH_AFTER = "a changed filter (of any tab: the Picks row, a level range, a dropdown), your recipes, skills and characters, and item data the game loaded late (the rows alone, no new plan). You can also tick your mail, purchases, crafts and your bags and gold (these keep the plan and read its steps again; a new one comes when a pick no longer works out, the gold has room for one more, or something new is worth selling or making), your level, gear and farming (Farm and Upgrades alone), a login and your auctions. Until you do, they wait for the next plan: after a purchase \"buy 20\" becomes \"use 20 from your bags\" when you press Refresh, whose tooltip says what came since the plan. A filter that hides and shows rows applies at once either way. A ticked purchase, craft, post, mail or change of your bags is computed about 10 seconds after the last one, so it can start just after you closed the Auction House; the loader says what started it. Unchecked, only Refresh makes a new plan: no scan, Auction House visit, mail, login, /reload, filter or setting does. /ffm perf lists what started the last plans."

---------------------------------------------------------------- tabs and groups

-- One entry per tab id of FM.TableTabs (ui/table/Tabs.lua) and per list of a tab (TAB_BY_ID's listOf entries: Items'
-- lists, Learn's Level up; the Gear views of Favorites and Ignored are views of those lists, not lists of their own).
-- text: what it is for, one sentence (Settings > Tabs shows it as the checkbox's tooltip); needs: what it shows nothing
-- without (optional; the tooltip and the help page add it); more: the details, { name, text } each, which only the help
-- page shows, a line each under the tab's (optional, FRV-902)
GUIDE.tabs = {
    picks = { text = "The plan: what to craft, flip, buy from vendors or list from your bags with your budget.",
        needs = "scans over about two hours for sales rates, each at most 8 hours after the one before, and your recipes read" },
    latest = { text = "Every recipe the character chosen left of Refresh knows (and those to learn while Include not learned recipes is checked) with what a craft earns.",
        needs = "your recipes read" },
    flips = { text = "Items to buy and list again: AH flips (Underpriced, Buy-out, Dip) and Vendor flips, items vendors sell for less than the AH pays.",
        needs = "24 scans of an item within 72 hours (6 hours at the Auction House), and for Vendor flips prices on 3 of the 7 days before today and the vendors you opened once" },
    buy = { text = "A tab of the Auction House window: what to buy (the plan's AH purchases, flips, gear to disenchant, your favorites, watches and own lists, a search) with live prices that stay while you buy.",
        needs = "the Auction House open",
        more = {
            { name = "Disenchant", text = "With an enchanter among your characters the List menu has Disenchant: the green and blue gear the latest scan saw for less than its materials sell for, the largest gain per piece first. Up to is what the materials bring after the AH cut, an estimate, so Buy never pays more than that." },
        } },
    sell = { text = "A tab of the Auction House window: what you hold with a price to list at, and the button that posts it.",
        needs = "the Auction House open" },
    auctions = { text = "A tab of the Auction House window: your auctions on this character: running, sold and ended ones, with Undercut and Ahead.",
        needs = "the Auction House open, and your mailbox for sold and expired ones" },
    learn = { text = "Every recipe the character chosen left of Refresh can still learn, with what it costs and how it pays back; a recipe behind a reputation with the turn-ins that buy the standing. Its dropdown shows Level up instead.",
        needs = "your recipes read, and the trainers and vendors you opened once",
        more = {
            { name = "Vendors and trainers", text = "Every tab, step, tooltip and Track names the same one: the nearest to you that is known to sell the item or teach the recipe, first in your zone, then on your continent, then the others. It follows you into another zone without a Refresh. Whether a recipe is learned from a trainer, a vendor or the Auction House is chosen by price. A trainer you have not opened yet shows only as \"maybe\" in the tooltip (with Questie)." },
        } },
    farm = { text = "Places to farm, the best first: areas where many mobs worth killing stand together, with the gold an ordinary hour brings, your herb nodes and ore veins, and the dungeons you run alone.",
        more = {
            { name = "Columns", text = "Gold/h is an ordinary hour. Luck is what rare drops add on average. Conf. says whose numbers they are." },
            { name = "Areas", text = "An area is a circle of 150 yards with 8 or more spawns of mobs in your level range, from Questie's map; the row names the mobs worth killing there, its tooltip also those to skip. Areas of a zone with the same mobs are one row with the number of spots. Zone lists one zone, By zone one line per zone, first the one whose second-best spot brings the most." },
            { name = "Kills/h", text = "Your own pace in the area after 30 minutes of kills there, until then your pace at that level, slower where the mobs stand far apart, at most 12 for each spawn point, and only for the mobs that stand clear of hostile elites (an orange ! after the place)." },
            { name = "Elites and Dungeons", text = "With Elites on, an elite with a few spawn points over the whole zone, as Un'Goro's devilsaurs, has a Route row of its own: at most the kills those points give back. With Dungeons on, a dungeon you ran alone twice or more shows the gold of an ordinary run and your runs per hour." },
            { name = "Drops", text = "Drop rates: Questie, or other players' counts with the AddOn Forever Drop Tables Data, replaced by your own after 20 kills. Until then other loot is your average of mobs like it at that level: a beast (skinned, or with a drop only beasts have) gets that of beasts, not the coins, cloth and gear of humanoids, and a mob nothing tells about that of all mobs; a beast known for its leather counts your skins of all such beasts once they are 50." },
            { name = "Rare drops", text = "One your average saw fewer than 3 times, a single one worth a quarter or more of all a mob gave you, or one that falls less than once an hour by Questie's rate is the row's Luck, listed in its tooltip." },
            { name = "Herb nodes and ore veins", text = "They come from your own gathers: their items (a vein with all its hits), an item fewer than 1 in 10 gave at its rate over all you gathered of that node in every zone, a herb seed at its best use." },
            { name = "Prices", text = "The cheapest listing of the last deep scan or the usual price of the last 7 days, the lower one; an AH good counts at its price for a quarter of its buyers a day, the rest of what one session brings (2 hours, or what Filters > Session says) at the vendor's price." },
        },
        needs = "Questie (TomTom for the arrow)" },
    upgrades = { text = "Gear on the AH that beats what you wear, scored by Pawn.",
        needs = "Pawn" },
    perf = { text = "The graph of your result at the AH. Realized: the AH's money (and a vendor's for what you bought on the AH) and what you hold from the AH, at cost. Expected: goods count from the day you first put them up for sale, with what they brought when they sold or what they should still bring (an estimate), so it falls only when something is really lost. Ignore non-profit purchases (on by default) leaves out what you bought for your own use.",
        needs = "your sales and purchases at the Auction House" },
    database = { text = "Every item with prices; its dropdown lists your Watchlist, Favorites or Ignored items instead.",
        needs = "one scan" },
    -- the lists of Items (FRV-328)
    watch = { text = "Your price watches; right-click any row on any tab > Watch item price... adds one." },
    favs = { text = "Your favorite items; right-click any row > Add to Favorites adds one." },
    ignored = { text = "Items hidden from the other tabs and the picks, not from Selling (it has a list of its own); right-click a row > Stop ignoring this item brings one back." },
    -- Learn's list (FRV-539)
    levelup = { text = "The route from your skill in a profession to a target skill, the most gold or the least time as its dropdown says: which recipes you can craft from which skill to which, the best ticked and others to tick instead or as well, how many crafts, what the materials cost and what comes back, and where the next rank (Journeyman, Expert, Artisan) has to be trained.",
        needs = "a crafting profession, your recipes read, and prices" },
}

-- The lists of Items in the order of its dropdown, as the help page lists them (FRV-449)
GUIDE.lists = { "watch", "favs", "ignored" }
-- The lists of the other tabs, the help page's lines under their tab: Learn's Level up (FRV-539)
GUIDE.tabLists = { learn = { "levelup" } }

-- One line per group of tabs (FM.TableTabGroups(true)): what the group's tabs are for
GUIDE.groups = {
    market = { text = "What to do with your gold now: the plan, crafts and flips." },
    ah = { text = "Tabs of the Auction House window, right of its own: what to buy, what you can post and what you have listed." },
    character = { text = "Recipes to learn, areas to farm and gear to buy." },
    overview = { text = "Your profit, and every item with its prices." },
}

---------------------------------------------------------------- key bindings

-- One entry per <Binding> of Bindings.xml: key = the default key it is given (ForeverFreeMarket.lua DEFAULT_KEYS), nil for one
-- without a default, order = its place in lists, command = the /ffm word that does the same (the help page names it while
-- no key is bound), nil without one
GUIDE.keys = {
    FOREVERMARKET_TABLE = { key = "U", order = 1, command = "", text = "Opens or closes the marketplace." },
    FOREVERMARKET_SNIPE = { key = "Y", order = 2, command = "snipe", text = "Opens or closes the sniper window." },
    FOREVERMARKET_ITEM_FIND = { order = 3, text = "Opens the marketplace on Items with the item under the mouse." },
    FOREVERMARKET_ITEM_SNIPE = { order = 4, text = "Adds the item under the mouse to the sniper." },
    FOREVERMARKET_ITEM_HISTORY = { order = 5, text = "Shows the price history of the item under the mouse." },
    FOREVERMARKET_ITEM_WATCH = { order = 6, text = "Opens the price watch of the item under the mouse." },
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
-- and gestures". section: the help page's group; where: where it works; keys: the gesture ("Shift+LMB", the names of FM.ClickBindingText); hint: the
-- short text of a tooltip's hint line where one reads it; text: the help page's sentence; tabs: the tabs a row click
-- works on (ids of FM.TableTabs and lists of Items), where not every tab has it; binding: a key binding's entry, shown
-- as it is bound now; shared: the shared file JimsForeverAddOns.lua reads it, not this AddOn's own code
-- setting: "ahKey" (FRV-505): the key is that setting's, so none stands here
-- action (FRV-709): the click is one of FM.CLICK_ACTIONS (core/Clicks.lua), so its keys are the binding in use and none
-- stand here (nor for a key binding without a default key); click: a fixed click of the rows as a binding, whose hint goes when you gave that click to an action of
-- every row
GUIDE.clicks = {
    -- anywhere in the game
    { id = "key.table", section = "game", where = "Anywhere", keys = GUIDE.keys.FOREVERMARKET_TABLE.key,
        binding = "FOREVERMARKET_TABLE", text = "Opens or closes the marketplace." },
    { id = "key.snipe", section = "game", where = "Anywhere", keys = GUIDE.keys.FOREVERMARKET_SNIPE.key,
        binding = "FOREVERMARKET_SNIPE", text = "Opens or closes the sniper window." },
    { id = "item.find", section = "game", where = "Any item: bags, bank, a chat link, the Auction House, the profession window",
        action = "item.find", text = "Opens the marketplace on Items with the item found. On gear the Dressing Room the click opens closes again; with \"Also apply for gear items\" unchecked it opens instead." },
    { id = "item.snipe", section = "game", where = "Any item: bags, bank, a chat link, the Auction House, the profession window",
        action = "item.snipe", text = "Opens Snipe materials... for an item you can craft, else the sniper window with the item, for you to type its max price and units." },
    { id = "item.history", section = "game", where = "Any item: bags, bank, a chat link, the Auction House, the profession window",
        action = "item.history", text = "Opens the window with its prices over time." },
    { id = "item.watch", section = "game", where = "Any item: bags, bank, a chat link, the Auction House, the profession window",
        action = "item.watch", text = "Opens its price watch." },
    { id = "key.itemFind", section = "game", where = "An item under the mouse, a marketplace row's too", binding = "FOREVERMARKET_ITEM_FIND",
        text = "A key of Options > Keybindings: opens the marketplace on Items with the item found." },
    { id = "key.itemSnipe", section = "game", where = "An item under the mouse, a marketplace row's too", binding = "FOREVERMARKET_ITEM_SNIPE",
        text = "A key of Options > Keybindings: adds the item to the sniper, as the click does." },
    { id = "key.itemHistory", section = "game", where = "An item under the mouse, a marketplace row's too", binding = "FOREVERMARKET_ITEM_HISTORY",
        text = "A key of Options > Keybindings: shows its price history." },
    { id = "key.itemWatch", section = "game", where = "An item under the mouse, a marketplace row's too", binding = "FOREVERMARKET_ITEM_WATCH",
        text = "A key of Options > Keybindings: opens its price watch." },
    { id = "ah.buttons", section = "game", where = "The Auction House's title bar", keys = "FFM: table, FFM: scan, FFM: snipe",
        text = "Open or close the marketplace, start a deep scan by hand, open or close the sniper window. Settings > General hides them; the marketplace or the sniper switched off has no button." },
    { id = "settings.bind", section = "game", where = "Settings > General > Keybinds", keys = "LMB, then the new click",
        text = "Gives an action of the marketplace's rows, or of an item anywhere, another click: the next one on the button, with the modifiers held. Right-click leaves the action without one, Esc keeps the old one." },
    { id = "settings.ahKey", section = "game", where = "Settings > Marketplace: Action key at the AH", keys = "LMB, then the new key",
        text = "Gives the action key at the Auction House another key: the next one pressed, with the modifiers held. Right-click switches it off, Esc keeps the old one." },
    { id = "window.esc", section = "game", where = "Every window of the AddOn", keys = "Esc",
        text = "Closes it (all sticky tooltips at once)." },
    { id = "window.drag", section = "game", where = "Every window of the AddOn", keys = "Drag with LMB",
        text = "Moves it; not in combat." },
    { id = "minimap.click", section = "game", where = "The Jim's Forever AddOns minimap button", keys = "LMB",
        hint = "overview", text = "Opens the overview page of Jim's Forever AddOns.", shared = true },
    { id = "minimap.menu", section = "game", where = "The Jim's Forever AddOns minimap button", keys = "RMB",
        hint = "open an AddOn's settings", text = "A menu of the AddOns' settings: Free Market opens this AddOn's.", shared = true },
    { id = "minimap.drag", section = "game", where = "The Jim's Forever AddOns minimap button", keys = "Drag",
        text = "Moves it around the minimap.", shared = true },

    -- the marketplace
    { id = "table.help", section = "market", where = "The ? left of the gear in the title bar", keys = "LMB",
        text = "Opens or closes this page." },
    { id = "table.wheel", section = "market", where = "The marketplace's list", keys = "Mouse wheel",
        text = "Scrolls the list." },
    { id = "header.sort", section = "market", where = "A column header", keys = "LMB", hint = "sort by this column",
        text = "Sorts by the column; a second click flips the direction." },
    { id = "header.sortNext", section = "market", where = "A column header", keys = "Shift+LMB",
        hint = "sort by it next (after the columns already sorted); again to flip it",
        text = "Adds the column as the next sort level, after the columns already sorted; again flips it." },
    { id = "tip.shift", section = "market", where = "A button, tab, box, dropdown or checkbox of the marketplace or of its Auction House tabs", keys = "Shift held",
        text = "Shows its tooltip. Settings > Tooltips: Tooltips only while Shift is held (on by default); unticked, they show on hover." },
    { id = "tip.cut", section = "market", where = "A line cut with ... (the footer, a title, a summary)", keys = "Hover",
        text = "Shows the whole text." },
    { id = "box.enter", section = "market", where = "Number and money boxes", keys = "Enter, Esc",
        text = "Enter or a click elsewhere applies the value, Esc puts the saved one back." },
    { id = "filters.open", section = "market", where = "The filter row of Picks, Craft, Learn (its list Level up too) and Farm", keys = "Filters",
        text = "Opens or closes a window with the tab's other filters, each character's own. Craft and Learn's recipes follow a change at once, Picks, Level up and Farm the next time they compute (Refresh, or by itself with Auto-refresh and its trigger Filters changed)." },
    { id = "table.refresh", section = "market", where = "The marketplace, right of its filters", keys = "Refresh",
        text = "Computes the tab shown again from the data, your filters and settings now: Picks (a new plan), Craft, Flip and Learn together, Farm, Upgrades and Items each on its own. It glows while something waits for it; its tooltip says what." },
    { id = "table.autoRefresh", section = "market", where = "The marketplace's title bar", keys = "Auto-refresh",
        text = AUTO_REFRESH_BEFORE .. AUTO_REFRESH_AFTER, feed = AUTO_REFRESH_BEFORE .. "a data feed import, " .. AUTO_REFRESH_AFTER },
    { id = "hidden.show", section = "market", where = "\"N hidden\" in Picks' footer", keys = "LMB",
        hint = "show them all again", text = "Ends the time of the picks you hid: the next plan looks at them again, a frozen one or one with your own amount is back at once." },
    { id = "pick.amount", section = "market", where = "A pick's Amount on Picks", keys = "LMB, type, Enter",
        text = "Your own amount for the pick; the plan's last picks make room if your budget needs it, the others stay until the next plan. On an accepted pick (\"3/10\") it is the new target, the progress stays. A Cooking recipe with Master Chef: what its crafts make for sure, the extra on top. Empty and Enter: the plan's number; Esc or a click elsewhere: the old one." },
    { id = "chart.dot", section = "market", where = "Profit and the price history", keys = "Hover a dot",
        text = "Shows the period's numbers; on Profit, Shift held lists every entry." },
    { id = "buy.search", section = "market", where = "The search on Buying", keys = "Enter or Search",
        text = "Asks the Auction House for the items whose name holds the text, in the category and with the level and Filter chosen under the search box (a category alone will do), and keeps the search in Recent. Scroll to the end of a long list for more. The items Forever Free Market knows show as you type." },
    { id = "buy.refresh", section = "market", where = "The Buying tab's listings panel", keys = "Refresh",
        text = "Checks the selected item's listings at the Auction House again now." },
    { id = "buy.checkAll", section = "market", where = "The filter row on Buying", keys = "Check all",
        text = "Checks the price of every row of the list shown at the Auction House once, one after another; a second click stops it. Otherwise only the row you select is checked, nothing by itself." },
    { id = "buy.buy", section = "market", where = "The Buying tab's bar", keys = "Buy",
        text = "Buys the selected row: a stackable item's units at one click (a second one confirms when the Auction House asks more than the total shown), an item sold per auction one auction per click, the cheapest first. Never above Up to, not in combat. The price is checked once when you select the row; Buy is grey until the answer comes. While you buy an item sold per auction, the sniper and other price checks rest until a minute after your last click here; \"Check\" on the button looks the item up again first. For a few minutes after a deep scan the game ignores some clicks: click again. After five in a row \"Open in the AH\" beside Buy lists the item on the Auction House's own Buy page." },
    { id = "buy.auction", section = "market", where = "An auction in the Buying tab's listings panel", keys = "LMB", hint = "Buy takes this auction",
        text = "Selects this auction alone: it turns green and Buy buys it, also above Up to. With several selected, Buy takes one per click, the cheapest first. Nothing selected by you: Buy takes the cheapest at or under Up to, which are green too. The only auction selected that takes bids also gets its bid box beside Buy, one without a buyout only that. Yours, one that is gone and a snapshot's price take no click: the line's tooltip says so." },
    { id = "buy.auctionAll", section = "market", where = "An auction in the Buying tab's listings panel", keys = "Shift+LMB", hint = "this auction and all above it",
        text = "Selects this auction and every one above it." },
    { id = "buy.unselect", section = "market", where = "A green line in the Buying tab's listings panel", keys = "RMB", hint = "while it is green, unselect it",
        text = "Unselects an auction; the other green ones stay selected. A price of a stackable item goes together with the dearer ones below it: the Auction House always sells the cheapest units first, so one price cannot be left out." },
    { id = "buy.unselectAll", section = "market", where = "A green auction in the Buying tab's listings panel", keys = "Shift+RMB", hint = "while it is green, unselect it and all below it",
        text = "Unselects this auction and every selected one below it." },
    { id = "buy.bid", section = "market", where = "The Buying tab's bar, with one auction selected in the listings panel", keys = "Bid",
        text = "Places the bid in the box on that auction, one bid per click: at least its lowest bid, less than its buyout, never in combat. The price is checked once when you select the row, as for Buy. A bid is no purchase: the gold is bound until someone outbids you (it comes back by mail) or you win the item." },
    { id = "buy.level", section = "market", where = "A price of a stackable item in the Buying tab's listings panel", keys = "LMB", hint = "buy down to this price",
        text = "Sets the bar to buy down to this price: all units up to it, at most what the row still needs (Shift held: all of them), and the price as Up to." },
    { id = "sell.bag", section = "market", where = "An item in your bags at the Auction House", keys = "RMB",
        text = "Selling shows with the item's row selected and its price checked, whatever page of the Auction House showed; with Settings > General > \"Right-click an item while the AH is open\" on Blizzard's Sell, the game's own Sell page shows with the item in it. That page also shows when Selling is off or can't list the item, and for an item you drag onto that page." },
    { id = "sell.refresh", section = "market", where = "The Selling tab's listings panel", keys = "Refresh",
        text = "Checks the selected item's price at the Auction House again now." },
    { id = "sell.listing", section = "market", where = "A listing in the Selling tab's listings panel", keys = "LMB", hint = "list 1c under this price",
        text = "Sets the bar's price 1c under this listing, yours at its own price; the line under the list says where your price stands." },
    { id = "sell.post", section = "market", where = "The Selling tab's post bar", keys = "Post",
        text = "Posts the auction; a price under half the cheapest listing, or an estimate you did not change, needs a second click. A price that was filled in for you and is under what the item cost you is not posted: the button reads Check price." },
    { id = "sell.check", section = "market", where = "\"Check price\" in the Selling tab's post bar", keys = "RMB",
        text = "Asks whether to sell at a price that is under what the item cost you (without a known cost: under half of its usual price); Confirm in that window posts it, or, when the game blocks that click, the button then reads Post at with the price and posts it. Changing the price brings Post back." },
    { id = "sell.ignored", section = "market", where = "The Selling tab", keys = "Show ignored",
        text = "Opens the items you removed from Selling (\"Remove from Selling tab\" in a row's menu): bring one back, add others, also ones you do not hold, clear, export or import the list. A right-click on such an item in your bags still opens its row. Your Ignored list is another one: it hides nothing on Selling." },
    { id = "itemlist.keys", section = "market", where = "The search of \"Removed from Selling\" and of \"Vendor items to snipe\" (Settings > Sniper)", keys = "Up, Down, Enter",
        text = "Up and Down mark a suggestion, Enter takes it, a second Enter adds it to the list." },
    { id = "itemlist.drop", section = "market", where = "The same windows", keys = "Drag an item onto it",
        text = "Puts the item into the search box; Add to list adds it." },
    { id = "itemlist.shiftClick", section = "market", where = "Bags, a chat link, an Auction House row", keys = "Shift+LMB",
        text = "Puts the item into that search box while it has the focus." },
    { id = "auctions.cancel", section = "market", where = "A running auction on Cancelling", keys = "Ban icon",
        hint = "cancel it at the AH", text = "Cancels the auction at the AH, also while the AH is busy: dots until it is done, then the row says Cancelled. One with a bid on it needs a second click within 10 seconds." },
    { id = "auctions.cancelNext", section = "market", where = "Cancelling", keys = "Cancel undercut",
        text = "Cancels the next undercut auction of the rows shown, one per click." },
    { id = "ah.key", section = "market", where = "Buying, Selling and Cancelling", setting = "ahKey",
        text = "The action key: presses the main button of the tab, once per press, as a click on it does. Buy on Buying, Post on Selling, Cancel undercut on Cancelling. The key does nothing else while one of the three shows (with Space you do not jump); in a fight and everywhere else it keeps its own action, and in a text box it types. Settings > Marketplace: Action key at the AH changes it or switches it off." },
    { id = "ah.record", section = "market", where = "Buying, Selling and Cancelling", keys = "The red dot in the bottom right corner",
        text = "Saves your last minutes at the Auction House for a report of a problem, as /ffm record does: click it right after something went wrong, then /reload and name the number the chat gives." },
    { id = "auctions.scan", section = "market", where = "Cancelling", keys = "Undercut scan",
        text = "Searches each of your items once for fresh prices; again while it runs stops it. It also runs by itself when the Auction House opens (Settings > General switches that off); the cancel buttons stay grey until it is through." },
    { id = "watch.type", section = "market", where = "The price watch dialog", keys = "Typing into a condition's box",
        text = "Checks that condition." },

    -- the marketplace's rows
    { id = "row.search", section = "rows", where = "A row", keys = "LMB", click = "BUTTON1", hint = "buy it on the Buying tab",
        hintNoBuy = "search it on the AH", -- without that tab (FM.BuyTabOn; FRV-738, FRV-807)
        tabs = { "picks", "latest", "flips", "learn", "levelup", "upgrades", "auctions", "database", "watch", "favs", "ignored" },
        text = "At the Auction House: opens the Buying tab of its window on what the row buys there, a pick on its group of the plan, with live prices and a Buy button. With that tab hidden (Settings > Tabs) the Auction House's own list searches it, with Auctionator's tabs in use its Shopping tab. Away from the Auction House a line in the chat." },
    -- a craft pick's clicks (FRV-647)
    { id = "pick.recipe", section = "rows", where = "A craft pick on Picks, away from the Auction House", action = "pick.recipe",
        hint = "open in the profession window", tabs = { "picks" },
        text = "Opens the profession window on the recipe with the plan's crafts in the count box." },
    { id = "pick.queue", section = "rows", where = "A craft pick on Picks", action = "pick.queue", hint = "add to the craft queue",
        tabs = { "picks" },
        text = "Adds the crafts the plan has left to Forever Craft Queue's queue, the bars, cured leather and other materials its steps craft before it. A recipe queued already gets the plan's number, never more on top. The row menu's \"Add plan to queue\" does the same. Needs the AddOn Forever Craft Queue." },
    { id = "row.snipe", section = "rows", where = "A row", action = "row.snipe",
        hint = "snipe", tabs = { "latest", "flips", "learn", "levelup", "database", "watch", "favs", "ignored" },
        text = "Snipes what the row buys at the Auction House, open or not. A craft's row (Craft, Learn, Level up, or an item whose best use is a craft) asks how many items to make and snipes all materials still missing for them, as \"Snipe materials...\" in its menu, those of a vendor too (Settings > Sniper > Vendor items). The price sent is the row's plus its tab's price threshold (Settings > Sniper > Price thresholds)." },
    -- a pick's, with the Auction House open or not (FRV-626); pick.done is the same click on a completed one
    { id = "pick.snipe", section = "rows", where = "A pick on Picks", action = "pick.snipe", hint = "add plan to sniper",
        tabs = { "picks" },
        text = "Sends every AH purchase of its plan, what it needs from a vendor (Settings > Sniper > Vendor items), and the crafting station it buys or the materials of the one it crafts, to the sniper (clicked again, only what the sniper is short of) and accepts the pick: its plan freezes and Amount shows your progress, \"3/10\". The price sent is the plan's plus the Picks price threshold (Settings > Sniper > Price thresholds)." },
    { id = "pick.done", section = "rows", where = "A completed pick (green) on Picks", action = "pick.snipe", hint = "hide it",
        tabs = { "picks" }, text = "Hides the completed pick; so does Mark as completed in its menu, and the next new plan (Settings > Picks: Hide completed plans automatically)." },
    { id = "row.snipeRestart", section = "rows", where = "A row", action = "row.snipeRestart",
        tabs = { "picks", "latest", "flips", "learn", "levelup", "database", "watch", "favs", "ignored" },
        text = "Snipes the same with Bought now from 0." },
    { id = "row.link", section = "rows", where = "A row", keys = "Shift+LMB", click = "SHIFT-BUTTON1", hint = "link to chat",
        tabs = { "latest", "flips", "buy", "sell", "auctions", "learn", "levelup", "farm", "upgrades", "database", "watch", "favs", "ignored" },
        text = "Links the item in the chat, with the game's own click for a chat link: on every tab while you are typing in the chat, else on a row with nothing to snipe (a craft's row always asks how many items to make); on Buying, Selling and Cancelling always; on Farm the best drop. Also Link item to chat in the row's menu." },
    { id = "row.recipe", section = "rows", where = "A row whose item this character can craft", action = "row.recipe",
        tabs = { "latest", "flips", "learn", "levelup", "database", "watch", "favs", "ignored" },
        text = "Opens the profession window on the recipe. On Picks a click does it, away from the Auction House. On Learn the click adds the recipe to Forever Craft Queue while you have that AddOn; there \"Open recipe\" in the row's menu opens it." },
    { id = "row.queue", section = "rows", where = "A row on Learn", action = "row.queue", hint = "add to the craft queue",
        tabs = { "learn", "levelup" },
        text = "Adds a Level up row's crafts to Forever Craft Queue's queue; a row of Recipes asks how many items to make first. The bars, bolts and other materials you craft for it go before it. Also a recipe you have not learned yet: the queue shows it in red and passes over it until you learn it. Clicked again, the row's number is set, never added on top; a recipe in two stretches of the route gets the sum of both. Needs the AddOn Forever Craft Queue." },
    -- Level up's boxes (FRV-1339)
    { id = "levelup.tick", section = "rows", where = "The box of a Level up row", keys = "LMB", hint = "tick or untick it", tabs = { "levelup" },
        text = "Puts its recipe on the route or takes it off; the last one of a span stays. Several ticked craft an equal part of the span each, and the line above the list and the later spans count with it. Your choice is kept until your skill is past the span; Reset choices in the Filters ticks the best ones again." },
    { id = "levelup.tickOnly", section = "rows", where = "The box of a Level up row", keys = "Ctrl+LMB", hint = "only this recipe", tabs = { "levelup" },
        text = "Ticks only this recipe of its span." },
    -- the row tooltip's sections (FRV-546)
    { id = "row.hover", section = "rows", where = "A row", keys = "Hover",
        text = "Shows its tooltip: how its numbers were worked out. Settings > Tooltips chooses what each tab's row tooltip shows." },
    -- the click hints and the full tooltip on demand (FRV-948, FRV-553); the tooltip's one line without Shift
    { id = "row.shiftFull", section = "rows", where = "A row", keys = "Hold Shift", hint = "to show details",
        text = "Lists what each click does at the bottom of the row's tooltip, and shows the full tooltip: every section, also those unticked in Settings > Tooltips; with Enable row tooltips off, the only way a row shows its tooltip. Settings > Tooltips: Click hints, and Show full tooltip while holding Shift (off: the clicks alone)." },
    { id = "row.cut", section = "rows", where = "A row with a text cut with ...", keys = "Shift held",
        text = "Adds the whole of each cut text to the row's tooltip." },
    { id = "row.sticky", section = "rows", where = "A row", action = "row.sticky", hint = "make this tooltip sticky",
        text = "Opens the row's tooltip as a window of its own that stays; its All switch shows every section there, also those unticked in Settings > Tooltips." },
    { id = "row.stickyFull", section = "rows", where = "A row", action = "row.stickyFull", hint = "make the full tooltip sticky",
        text = "Opens the row's full tooltip as a window of its own, with All on, whatever Settings > Tooltips says; a window of the row already open switches to All." },
    { id = "pick.freeze", section = "rows", where = "A pick on Picks", action = "pick.freeze", hint = "freeze this plan",
        tabs = { "picks" },
        text = "Freezes the pick's plan: it stays exactly as shown while the other picks update. On a frozen or accepted one it unfreezes it. The row menu's \"Freeze this plan\" and \"Unfreeze this plan\" do the same." },
    { id = "row.watch", section = "rows", where = "A row with an item", action = "row.watch", hint = "price watch",
        text = "Opens the item's price watch, as \"Watch item price...\" in the row's menu." },
    { id = "row.history", section = "rows", where = "A row with an item", action = "row.history", hint = "price history",
        text = "Opens the item's price history, as \"Show price history\" in the row's menu." },
    { id = "row.menu", section = "rows", where = "A row", keys = "RMB", hint = "for more options",
        tabs = { "picks", "latest", "flips", "buy", "sell", "auctions", "learn", "levelup", "upgrades", "database", "watch", "favs", "ignored" },
        text = "Opens the row's menu: add the item to Picks with your own amount and max prices, snipe its materials, show it on the Buying tab, watch its price, add it to Favorites or a list of your own, ignore it, its price history, link it to chat and more. On Picks: mark a pick as completed, hide it for a while, freeze its plan, add it to the craft queue or the sniper, change its amount and more." },
    { id = "farm.waypoint", section = "rows", where = "A Farm row", keys = "LMB", click = "BUTTON1", tabs = { "farm" },
        text = "A TomTom arrow to the area (of several spots, or a route's spawn points, the one nearest to you), the dungeon's entrance or where you gathered a herb node or mined a vein; without TomTom the place in the chat." },
    { id = "upgrade.buy", section = "rows", where = "An Upgrades row, at the Auction House", action = "upgrade.buy",
        hint = "find this listing and buy it", tabs = { "upgrades" },
        text = "Opens the buy window on that listing (a set: its next piece)." },
    { id = "upgrade.tryOn", section = "rows", where = "An Upgrades row", action = "upgrade.tryOn", hint = "try it on",
        tabs = { "upgrades" }, text = "Shows it in the Dressing Room." },
    { id = "upgrade.compare", section = "rows", where = "An Upgrades row", keys = "Shift held", tabs = { "upgrades" },
        text = "Shows the item you wear beside the tooltip, and names every character of yours that can craft or learn the item." },
    { id = "buy.select", section = "rows", where = "A row of Buying", keys = "LMB", click = "BUTTON1", hint = "select it: its listings on the right, the bar under them",
        tabs = { "buy" }, text = "Selects the row for the listings panel and the bar; at the Auction House its price is checked, unless it was within the last minute." },
    { id = "sell.select", section = "rows", where = "A row of Selling", keys = "LMB", click = "BUTTON1", hint = "select it for the post bar",
        tabs = { "sell" }, text = "Selects the row for the post bar and the listings panel; at the Auction House its price is checked, unless it was within the last minute." },

    -- the sniper
    { id = "snipe.wheel", section = "sniper", where = "Anywhere on the screen while sniping runs", keys = "Mouse wheel",
        text = "Buys the newest offer at or under your price: one step, up or down, without Shift." },
    { id = "snipe.confirm", section = "sniper", where = "The same", keys = "A second wheel step",
        text = "Confirms the purchase, with Confirm every purchase with a second wheel step on (Settings > Sniper)." },
    { id = "snipe.shiftWheel", section = "sniper", where = "The same", keys = "Shift + mouse wheel",
        text = "Never buys: scrolls and zooms as usual." },
    { id = "snipe.buy", section = "sniper", where = "A sniper row", keys = "Buy",
        text = "Buys that row's offer." },
    { id = "snipe.edit", section = "sniper", where = "A sniper row", keys = "LMB",
        text = "Loads the item into the add row." },
    { id = "snipe.rowMenu", section = "sniper", where = "A sniper row", keys = "RMB",
        text = "Watch price instead: a price watch in place of the snipe." },
    { id = "snipe.drop", section = "sniper", where = "The sniper window", keys = "Drag an item onto it",
        text = "Puts the item into the add row." },
    { id = "snipe.shiftClick", section = "sniper", where = "Bags, a chat link, an Auction House row", keys = "Shift+LMB",
        text = "Puts the item into the add row while its item box has the focus." },
    { id = "snipe.amount", section = "sniper", where = "The Amount dialog", keys = "Enter, Esc or its X",
        text = "An item without a plan (sent without units, and not in the list with max units) asks for its max units here, a craft's row for how many items to make: Enter adds it, or the craft's materials for that many. Esc, the X or an empty box adds nothing. Settings > Sniper > Max units." },
    { id = "snipe.keys", section = "sniper", where = "The add row", keys = "Up, Down, Enter, Tab",
        text = "Up and Down mark a suggestion, Enter takes it and then adds; Tab and Shift+Tab walk item, gold, silver, copper, max units." },
    { id = "snipe.clearAll", section = "sniper", where = "The sniper", keys = "Clear all, twice",
        text = "Empties the list: a second click within 3 seconds." },
    { id = "snipe.close", section = "sniper", where = "The sniper window", keys = "Its X, Esc or its key",
        text = "Closed by hand, it does not come back by itself when the Auction House opens." },
    { id = "snipe.settings", section = "sniper", where = "The gear left of the sniper window's X", keys = "LMB",
        hint = "open the sniper's settings", text = "The settings page on its Sniper tab." },
    { id = "snipe.help", section = "sniper", where = "The ? left of that gear", keys = "LMB", hint = "open the help page",
        text = "Opens or closes this page; pointing at it shows the sniper's rules." },

    -- item tooltips and chat
    { id = "item.shift", section = "items", where = "An item's tooltip", keys = "Shift held",
        text = "Adds a price to list it at for 2, 8 and 24 hours with its Confidence, the chance that it sells in that time, and with \"Show what it can give\" off (Settings > Tooltips) the materials under Disenchant: hold Shift, then point at the item." },
    { id = "chat.history", section = "items", where = "A price watch's chat line", keys = "LMB on a price",
        text = "Opens the item's price history." },
    { id = "chat.watchlist", section = "items", where = "A price watch's chat line", keys = "LMB on Watchlist",
        text = "Opens Items with its Watchlist." },
    { id = "settings.tabs", section = "game", where = "The row of tabs of the settings page", keys = "Mouse wheel, or its arrows",
        text = "Moves the row by one tab while the tabs are wider than the page." },
    { id = "settings.search", section = "game", where = "Search settings, at the top right of the settings page", keys = "LMB on a result",
        text = "Goes to the setting and lights its row for a moment; one of the marketplace's choices opens its tab. A click on the box brings the results back, Esc empties it." },
    { id = "chat.undo", section = "items", where = "The chat line after Defaults in the settings", keys = "LMB on [Undo]",
        text = "Brings back every setting that Defaults changed, until the next /reload." },
    { id = "chat.versions", section = "items", where = "The [JFA] login line", keys = "LMB on [versions]",
        text = "Lists the loaded Jim's Forever AddOns with their versions.", shared = true },
}

---------------------------------------------------------------- slash commands

-- Every word /ffm takes, in the order of its help list (/ffm help, the settings page's About tab): word, args (shown
-- after it), text (its help line), level (first: what a new player needs; more: later; debug: what is stored and why),
-- usage (the help line's own form where one line covers two words). alias: a second word of the same command (its
-- word's entry), no help line of its own. core/SlashCommands.lua has one handler per word
GUIDE.commands = {
    { word = "", text = "Open or close the marketplace", level = "first" },
    { word = "table", alias = "" },
    { word = "on", text = "Turn the marketplace and the sniper on", level = "first" },
    { word = "off", text = "Turn the marketplace and the sniper off (the scans, logs and tooltips go on, the shared channel is left)", level = "first" },
    { word = "market", args = "<on|off>", text = "Turn the marketplace on or off: its window and its plan", level = "first" },
    { word = "sniper", args = "<on|off>", text = "Turn the sniper on or off: its window and its searches", level = "first" },
    { word = "snipe", text = "Open or close the sniper window (sniping runs while it is open at the AH)", level = "first" },
    { word = "upgrades", text = "Open the marketplace on Upgrades: gear on the AH that beats what you wear (needs Pawn)", level = "more" },
    { word = "watch", args = "<item link or ID>", text = "Watch an item's price: its price watch (or right-click a row > Watch item price...)", level = "more" },
    { word = "watchlist", text = "Open the marketplace on the Watchlist: your price watches", level = "more" },
    { word = "status", text = "What is stored, last scans", level = "debug" },
    { word = "scan", text = "Deep scan now (AH open, once per 15 min)", level = "first" },
    { word = "scanlog", args = "[n]", text = "The last deep scan attempts (10 without n): what the AH was busy with and what came back", level = "debug" },
    { word = "perf", args = "[on|off]", text = "What started the last computings of the marketplace, with Auto-refresh on or off and whether each made a new Picks plan; how long the last one and the last gear scoring took, step by step, and the last ones by kind and by what started them; on: a chat line after each one", level = "debug" },
    { word = "debug", args = "layout|market", text = "layout: lists every text that reaches past the edge of a window you have open; market: whether the Market Data AddOn's prices are used, of which Auction House, or why not", level = "debug" },
    { word = "share", args = "[probe]", text = "Shared market data: whether sharing is on and the channel joined, what was sent and received and how many players were heard; probe tests how many messages the game lets through", level = "debug" },
    { word = "record", args = "[note]", text = "Save your last minutes at the Auction House (your clicks, what was asked, what came back, what Buying, Selling and Cancelling said) for a report of a problem; then /reload and name the number it gives", level = "debug" },
    { word = "exclude", usage = "exclude / include", args = "<item links or IDs>",
        text = "Ignore items in the marketplace and its picks (or right-click a row > Ignore this item)", level = "more" },
    { word = "include", alias = "exclude" },
    { word = "excluded", text = "List ignored items", level = "more" },
    { word = "chars", text = "Your characters on this realm and faction: gold, last seen, saved bags, bank and mailbox", level = "more" },
    { word = "forget", args = "<name>", text = "Forget a deleted, renamed or moved character (its logs stay); also in the character dropdowns", level = "more" },
    { word = "item", args = "<item link or ID>", text = "Market summary of one item (and your crafts of it) and its history window", level = "more" },
    { word = "held", text = "What the Profit tab's \"Held from the AH\" is made of, now and in its last readings, and what it leaves out as your own use", level = "debug" },
    { word = "tooltip", args = "<on|off>", text = "Show Forever Free Market's lines on item tooltips", level = "more" },
    { word = "autoscan", args = "<on|off>", text = "Deep scan when the AH opens", level = "more" },
    { word = "rescan", args = "<on|off>", text = "Deep scan again every 15 min while the AH is open", level = "more" },
    { word = "auctionator", args = "<on|off>", text = "Feed Auctionator from Forever Free Market", level = "more" },
    { word = "options", text = "Open the settings panel", level = "first" },
    { word = "config", alias = "options" },
    { word = "tutorial", args = "[restart / stop]", text = "The tutorial: begins it, or continues one you did not finish (also in the settings and on the help page's First steps)", level = "first" },
    { word = "tour", alias = "tutorial" },
    { word = "wipe", args = "confirm", text = "Delete all data of this realm and faction: the market data, your own logs, the Profit history, your picks and the sniper's list", level = "more" },
    { word = "help", text = "This list, and the help page", level = "first" },
}

-- A command's help line as /ffm help prints it after "/ffm ": its word (or usage) and its args
function FM.GuideCommandLine(entry)
    local usage = entry.usage or entry.word
    if entry.args then usage = (usage ~= "" and (usage .. " ") or "") .. entry.args end
    return usage
end

---------------------------------------------------------------- the sniper's help

-- The lines of the sniper window's ? (ui/sniper/AddRow.lua), in their order
GUIDE.sniper = {
    "Runs while this window is open at the Auction House; pauses in combat and during a deep scan.",
    "Scroll the mouse wheel anywhere to buy the newest offer at or under your price, or click Buy in its row. Hold Shift to scroll a window instead: Shift + wheel never buys.",
    "Never pays more than your price or the budget: the server's price is checked before any gold leaves.",
    "Only stackable items; your own auctions are never bought.",
    "Marketplace: Shift+LMB on a row (Settings > General > Keybinds can change the click), or in its right-click menu Snipe materials... (Add plan to sniper on Picks). It goes in a little over the row's price: Settings > Sniper > Price thresholds.",
    "Sounds for a new offer and for a purchase: Settings > Sniper > Purchases (off by default).",
    "Every item needs its max units (Settings > Sniper: Every sniped item needs max units): one without them buys nothing and its row says set max units; an item without a plan asks for them in the Amount dialog.",
}

-- The help page's first line while sniping runs (FRV-459): the sniper's wheel buys over every window, the page too
GUIDE.helpWheel = "Sniping runs: the mouse wheel buys, also over this page. Scroll it with Shift + mouse wheel or its scroll bar."

---------------------------------------------------------------- shared data

-- What the AddOn shares with its other players (FRV-819; the texts of FRV-804): the help page's Shared data. Never a
-- line in the chat (FRV-1168). README.md says the same in more words and CHANGELOG.md names what a version starts to
-- send: change them together, and never let them say less than what is sent
GUIDE.shared = {
    { name = "Your choice", text = "Share and receive, or neither. With your yes, your copy and those of the other players on your realm and faction exchange hidden data messages over a channel of their own; nobody sees them in the chat. Without it your copy does not join the channel, sends nothing and receives nothing; everything else in the AddOn works the same. The AddOn asks once; \"Share market data\" in Settings > General changes it at any time. The channel is also left while the marketplace is off (/ffm off)." },
    { name = "Sent now", text = "The version number of your copy, nothing else." },
    { name = "Sent by later versions", text = "With the same yes: the prices your full scans see, how your own listings ended (once a day: item, price, units, how many sold) and the vendor prices you saw. The changelog names the version that starts with it. A version that sends anything beyond this asks you again." },
    { name = "Never sent", text = "Your purchases, what anything cost you, your profit and gold, the names of buyers and sellers, your bags, bank, recipes and professions, and what you search for, watch or snipe." },
    { name = "What cannot be hidden", text = "The game puts your character's name on every message and lists your character in the channel while you are online, so other players can see that you use the AddOn. Forever Free Market neither shows nor saves these names." },
    { name = "/ffm share", text = "Shows whether sharing is on, and what was sent and received." },
}

-- The question of the first login (FRV-1171, ui/ShareAsk.lua) and, with the same text, the tooltip of the settings'
-- checkbox. It names every kind of data that is planned (FRV-820, FRV-822, FRV-824), so nobody is asked once per
-- version: what a version sends beyond it needs a new text and a higher FM.SHARE_TERMS (share/Consent.lua). It never says
-- that a changed copy is noticed or shut out: no AddOn can (FRV-804)
GUIDE.shareAsk = {
    title = "Share market data?",
    yes = "Share and receive",
    no = "No, thanks",
    setting = "Share market data", -- the checkbox's label
    { text = "Forever Free Market can share the prices your Auction House scans see, and give you those of everyone else on your realm and faction." },
    { { name = "Now:", text = "only the version number of your copy is sent. The first prices come with a later update." },
        { name = "Then you send:", text = "prices from your full scans, vendor prices you saw, and how your own listings ended." },
        { name = "Never sent:", text = "your purchases, costs, profit or gold." } },
    { text = "The game puts your character's name on the data. None of it appears in your chat." },
    { text = "It works both ways: if you do not share, you get nothing from the others. Everything else in the AddOn works the same. You can change this in the settings at any time." },
}

-- That text in one string: its paragraphs with an empty line between them, the names in orange
function FM.ShareAskText()
    local paragraphs = {}
    for i, paragraph in ipairs(GUIDE.shareAsk) do
        local lines = {}
        for j, line in ipairs(paragraph) do lines[j] = FM.COLOR.ORANGE .. line.name .. "|r " .. line.text end
        paragraphs[i] = paragraph.text or table.concat(lines, "\n")
    end
    return table.concat(paragraphs, "\n\n")
end

---------------------------------------------------------------- first steps

-- The help page's First steps (FRV-449, the analysis's section 3), in their order. text: the step; "{key:<binding>}"
-- in it is the bound key ("Press U") or, with no key, its command ("Type /ffm"). mark: the saved fact that tells the
-- step is done (ui/Help.lua reads it: "recipes" = recipes read on this character, "snapshot" = a snapshot saved,
-- "plan" = a plan with a pick, "tutorial" = the tutorial finished once); none where nothing saved can tell (the mailbox, the bank, other characters)
GUIDE.steps = {
    { text = "Open each of your profession windows once: their recipes are read then.", mark = "recipes" },
    { text = "Go to an Auction House and keep it open for a few seconds: the first scan runs by itself.", mark = "snapshot" },
    { text = "{key:FOREVERMARKET_TABLE}: the marketplace. Items works at once." },
    { text = "Visit your trainers and recipe vendors, open your mailbox and your bank once and log in your other characters: Learn, the Vendor flips and what you hold come from them." },
    { text = "Come back after about two hours of scans, one per 15 minutes while the Auction House is open: the sales columns and the first plan need them. Picks makes its plan after a scan by itself; with Auto-refresh unchecked, press Refresh. A scan counts only when it comes at most 8 hours after the one before.",
        mark = "plan" },
    { text = "Flip fills once an item has 24 scans within 72 hours (6 hours at the Auction House), its Vendor flips once there are prices on 3 of the 7 days before today." },
    { text = "Before you use the sniper, read its section: the mouse wheel buys." },
    { text = "The tutorial shows you around in about three minutes: the button below, or /ffm tutorial.", mark = "tutorial" },
}

---------------------------------------------------------------- words

-- The help page's Words (FRV-449): the terms that stand in several places, in their order. word: the term; text: the
-- sentence of the tooltip that defines it today, after "<word>: " (no new wording). The tooltips that are that
-- sentence read it from here (FM.GuideWordTip, FM.GuideWord): the columns of ui/table/Base.lua and Columns.lua,
-- Items' Usual and On AH (ui/Database.lua), the Watchlist's On AH (ui/Watch.lua), Undercut and Ahead
-- (ui/Auctions.lua), the sniper row's "Sold per auction" (ui/sniper/List.lua), Profit's "Held from the AH"
-- (ui/Performance.lua), the marketplace's status (ui/table/Frame.lua), the deep scan button (ui/AHButton.lua).
-- feed: the sentence while the Battle.net feed's AddOn is installed, text the one without it (FRV-432: a player from
-- CurseForge has no feed); FM.GuideWordText picks one
GUIDE.words = {
    { id = "snapshot", word = "Latest snapshot",
        text = "How old the newest market data is: the latest deep scan at the Auction House, or the Market Data AddOn's prices (from Blizzard's Battle.net API) when they are 12 hours newer.",
        feed = "How old the newest market data is: a deep scan at the Auction House or a Battle.net snapshot from the feed, whichever is newer, or the Market Data AddOn's prices (from Blizzard's Battle.net API) when they are 12 hours newer." },
    { id = "deepScan", word = "Deep scan",
        text = "Reads every auction of the AH at once and saves it for the marketplace, the picks and the item tooltips (and Auctionator's prices when that option is on). The server allows one every 15 minutes. Also /ffm scan." },
    { id = "c8", word = "C/8h",
        text = "units that leave the AH in about 8 hours, bought or taken down (Forever hides sellers)." },
    { id = "c24", word = "C/24h", text = "the same over about 24 hours, so it says whether a 24h listing sells." },
    { id = "conf", word = "Conf.",
        text = "the Confidence: the chance that a unit of the listing sells within its hours at the price it lists at (measured on the author's realm). It falls with more units than buyers, with sellers who answer faster than buyers come, with a price over the usual one, with cheaper auctions of others and with auctions of yours that did not sell in the last 3 days. Of a pick that waits: that chance times the one that its price comes back. Under 15% nothing is a pick or a flip. Of a craft you sold at least 4 units of in the last 14 days or got back: the chance that it sells in the end, over all its listings, by what became of them." },
    { id = "ppg", word = "PPG", text = "profit per 1g invested (materials, or what you buy to resell)." },
    { id = "ppd", word = "PPD",
        text = "profit per day = the profit of what you sell of it in a day / (1 + the hours of crafting that takes): an hour of crafting halves it, a quick craft is worth what its buyers pay. What you sell in a day: its buyers at the pace you sold your crafted gear in the last 14 days (while that is not known: about 3 of every 8 units the market buys). A loss counts without the crafting time." },
    { id = "pph", word = "PPH",
        text = "profit per hour, what the Picks formula Maximize PPH goes by: a pick's expected profit for the time it takes, buying, crafting, listing and the mail." },
    { id = "expected", word = "Expected",
        text = "the profit of one listing of the pick's units, for the hours behind it (2h or 8h, the one that brings more; a flip 8h): the share of them that its Confidence says earns the profit at the list price, the rest loses its deposit, a quarter as much for 2h. Picks stand in the order of Expected x Confidence, for the gold or the time they take as the Picks formula says: a sure small profit comes before a large one that hardly sells." },
    { id = "listAt", word = "List at", text = "the price per unit to list at now. On Selling, for a pick and for a flip listed now: of the prices the market leaves, never under what the units cost, the one with the most profit x Confidence. In a craft row's tooltip: a copper under the cheapest listing, and when that is over the item's average of the last 7 days half way between the two, at most 150% of that average. What a unit counts at in a craft's profit can be less: the fewer were bought in the last 8 hours, the closer to that average." },
    { id = "usual", word = "Usual",
        text = "the usual price, the median of the daily low prices of the last 7 days (at least 3 of them; the tooltips say from how many when it is not all 7). Only with all 7 does Picks wait for a price under it to come back." },
    { id = "onAH", word = "On AH", text = "units listed in the latest snapshot or deep scan (yours in brackets)." },
    { id = "minPrice", word = "Min. price",
        text = "the lowest price per unit that still pays, after the 5% AH cut and one lost deposit for a stack, of a 2h or an 8h listing, the one that leaves more (the row tooltip says which and why)." },
    { id = "maxMat", word = "Max mat buy",
        text = "the highest price for the main AH material that still leaves 10% profit (its icon shows which material)." },
    { id = "perAuction", word = "Sold per auction", text = "only stackable items can be sniped." },
    { id = "undercut", word = "Undercut",
        text = "Yes when units of someone else sell before yours: listed under your price, or at exactly your price after you (the AH sells the newest auction first); No when none do. From the newest full view of the item: a deep scan or a search of the item at the AH (the Undercut scan). \"?\": no view since you posted the auction tells, others are at your price and the view does not tell who sells first (of a stackable item the AH never does), or nobody sold before yours in one over 5 minutes old.",
        feed = "Yes when units of someone else sell before yours: listed under your price, or at exactly your price after you (the AH sells the newest auction first); No when none do. From the newest full view of the item: a deep scan, the Battle.net feed's snapshot or a search of the item at the AH (the Undercut scan). \"?\": no view since you posted the auction tells, others are at your price and the view does not tell who sells first (of a stackable item the AH never does), or nobody sold before yours in one over 5 minutes old." },
    { id = "ahead", word = "Ahead",
        text = "units of others that sell before yours: those under your price and, at exactly your price, those the AH sells first, the newest auction first (in brackets their auctions, where the view tells them; \"+\": at least, the view does not hold all of them or not their order). \"?\" while no view tells." },
    { id = "held", word = "Held from the AH",
        text = "items bought there or crafted from them (at cost) and your auctions' deposits" },
    -- the Flip strategies, as the Strategy column's tooltip names them (ui/table/Columns.lua)
    { id = "underpriced", word = "Underpriced", text = "cheap listings under the price that stays, bought and listed again now" },
    { id = "buyout", word = "Buy-out",
        text = "the whole market is under its usual price and all its cheap units fit two listings: buy them all, list now" },
    { id = "dip", word = "Dip",
        text = "the whole market is under its usual price: buy one listing's worth now (of a commodity up to two), list once the price is back" },
    { id = "vendorFlip", word = "Vendor flip",
        text = "an item a vendor sells, bought from the vendor and listed now (the vendor is in the row's tooltip); as many units as a Vendor pick would buy: one 8h listing of its buyers less what you list, within your share of C/24h (settings), at most 20% of the units others list, none with over 7 days of stock listed by others" },
}

---------------------------------------------------------------- settings

-- The help page's Settings (FRV-585): what the short tooltips of the settings page, the Picks row and the filters leave
-- out. name: the control's label and where it is; text: the details, not what its tooltip says
GUIDE.settingsNote = "The details behind some of the settings and filters; each control's tooltip says what it does."
GUIDE.settings = {
    { name = "Material price (Settings > Marketplace)",
        text = "Each price counts for the time until the next one, so cheap units that are bought within minutes weigh little; a price that rose counts at what the AH asks now. With fewer than 3 prices in that time it looks further back, up to 24 hours; still fewer: the latest scan alone. Craft, Learn, Picks and the item tooltips follow it; the buy steps of Picks name what the AH asks now, and the sniper keeps its prices." },
    { name = "Buy a material you could craft (Settings > Marketplace)",
        text = "The time that counts is the cast time plus 0.5 seconds between crafts, per unit. Craft, Picks and the item tooltips follow it. A material whose cast time is not known yet (its recipe not read in the profession window) takes the cheaper way." },
    { name = "Keybinds (Settings > General)",
        text = "Click a button, then click it again with the mouse button and the modifiers you want: the next click on it is the new one. Right-click it for no click at all, Esc keeps what it was. A plain right-click always opens the row's menu. Two actions of the same rows cannot have the same click: the one that had it is not bound any more. An action of one tab and one of every row can: on that tab its own goes first. The Inventory actions work on items everywhere else, so they may have a click of the rows too; a plain click and a plain right-click stay the game's there. Orange text names what else a click does on an item. Keys for the item under the mouse are in Options > Keybindings > Jim's Forever AddOns. While you are typing in the chat, the game's click for a chat link (Shift+LMB) always links the item. LMB, RMB and MMB are the left, right and middle mouse button, MB4 and more the extra ones." },
    { name = "Chat lines for automatic scans (Settings > General)",
        text = "Off silences the deep scans that start by themselves, also one that closing the Auction House stopped, and the scans of other AddOns it reads along. A scan that failed always says so." },
    { name = "Count my other characters (Settings > Marketplace)",
        text = "What they hold is what their bags, bank and mailbox held when you were last on them; their professions are read from ForeverArtisan. The character dropdown of Picks, Craft and Learn chooses whose recipes count: the character you play by default, All characters for every recipe any of them can make or learn. Of several the first one is planned with: the one you play, then one in a capital city (for a recipe to learn: near its vendor or trainer), then the higher skill. Stock of all characters (Picks > Filters) chooses whose materials count." },
    { name = "Feed Auctionator (Settings > General)",
        text = "The prices are stored the way Auctionator's own full scan stores them: its tooltip line, its selling tab and its price history use them. Also /ffm auctionator on or off." },
    { name = "Use Auctionator tabs on the auction house (Settings > Tabs)",
        text = "Forever Free Market and Auctionator both add tabs to the Auction House window, so only one set shows. Unchecked (the default): Forever Free Market's, and Auctionator's tabs are hidden while at least one of the Auction House group is on. Checked: Auctionator's, and a click on a row searches on its Shopping tab. Auctionator itself goes on as before." },
    { name = "Open the Auction House on (Settings > General)",
        text = "Each time you open the Auction House its window shows this page: Blizzard's Buy (the default), Buying, Selling or Cancelling. A tab that is off in Settings > Tabs cannot be chosen; if you turn the chosen one off, the window opens on Blizzard's Buy. Greyed with Use Auctionator tabs on: Auctionator has its own option." },
    { name = "Starting bid on the Selling tab (Settings > Marketplace)",
        text = "Off by default. On, Selling's bar has a Bid box for an item sold per auction: buyers can bid from that amount up, or buy it at your price at once. It must be under the price; empty, the auction has a buyout only. Stackable items take no bids." },
    { name = "Show full tooltip while holding Shift (Settings > Tooltips)",
        text = "With Enable row tooltips off, a row shows its tooltip only while Shift is held. Unticked, Shift lists what the clicks do and leaves the sections as they are; with Click hints off too it changes nothing." },
    { name = "Disenchanting (Settings > Tooltips)",
        text = "The value on an item's tooltip is an estimate: for each material its chance x its average count x what one brings when you sell it, with Classic's chances. Green: it brings as much as selling the piece, or more. White: a little less, by no more than the choice allows. Red: less than that. A small loss can be worth it, for disenchanting also gives skill points up to Enchanting 60; from there on Optimized counts as Maximize profit, by the skill of the character you play, or of your lowest enchanter when it has none. Grey: a material has no price yet. The choice changes the color only, no plan and no price." },
    { name = "Budget and Profit (the Picks row)",
        text = "The deposits of the plan's listings are paid from your gold too, so a plan of 100% never needs more than you have. With Gold of all characters (Filters) your gold is that of all your characters; it has to be mailed to this character first, and the sniper always spends this character's gold. Profit's % also counts what does not sell: a craft sold per auction lists only as many units as are each expected to bring it once the unsold ones and their deposits are counted, and is no pick when not even one is. Turning Allow a budget over your gold off brings a % over 100 back to 100." },
    { name = "Let the plan choose the number of picks (Settings > Picks)",
        text = "Gold a pick cannot use goes to the picks that can. What is left once the plan has its number can still buy one more: an item one pick's share did not pay for, at most half of your budget each. The summary's tooltip names it and the gold it got." },
    { name = "Lists of your own (the Buying tab's List)",
        text = "A row's menu > Add to list puts an item on one, New list... makes one; every character of the account has them. The units and the price you type below the Buying tab's list are kept with the item. What you buy from a list leaves its Need until you log out or reload, then the whole number counts again. Export list... writes one line per item: item ID, number, price, name (\"2318, 20, 1g 50s, Light Leather\"); Import list... makes a new list of such lines, number and price may be empty, and says how many lines it could not read. Import from Auctionator... (while Auctionator is loaded) asks for the name of one of its shopping lists and makes a list of the same name: a search that is an item's exact name becomes that item with its quantity, any other is skipped and counted." },
    { name = "Include not learned crafting stations (Filters)",
        text = "You have a station when you learned its Blueprint, or when you hold one in your bags, bank or mail and your skill reaches what it needs to be placed. A station is used up when you place it and stands 15 minutes, so a pick uses one of yours, or buys one on the AH whatever the filter says (with its Blueprint learned it crafts one when that is cheaper); its steps and its tooltip's Station line say which. A plan needs at most one station that a character has to place, since they share a cooldown of 1 hour: the one whose picks bring the most together, or the one of a pick you accepted or set. A pick you accepted that needs another one waits out of scope with all it has, and is back in the plan once its station can be placed. Checked, it also buys and learns a Blueprint and crafts the station when none is on the AH or that costs the pick less, and the Blueprint pays back within 3 days of its sales; otherwise a recipe with no station on the AH is information only." },
    { name = "Crafting diversity (Picks > Filters)",
        text = "Flips, vendor resells and items you bought or gathered do not count, nor does listing crafted units you hold (a Stock pick), nor a craft whose materials you hold (it buys nothing)." },
    { name = "Skill up (Filters)",
        text = "A recipe you cannot learn yet (red) counts by the color it has once you can learn it, nearly always orange: with Orange, Over skill level and its cap list what you can level with next. One whose color is not known shows only with Gray." },
    { name = "Exclude stock for crafting (Picks > Filters)",
        text = "Tools you own still count while it is checked. Unchecked, materials waiting in the mail count too (in the mailbox, or bought on the AH and on their way); the steps say what comes from the bags and what to take from the mailbox. Units of the pick's own item that you hold make the pick that many fewer. Materials you hold count at what they bring sold back on the AH after the cut, not at what you paid: a craft the AH's material prices rule out is still a pick of the crafts they cover when it earns your minimum that way; when it does not, its row's tooltip on Craft names both numbers." },
    { name = "Over reputation level (Filters)",
        text = "On Learn the AH's turn-ins buy a standing with Timbermaw Hold, the Cenarion Circle and the Thorium Brotherhood: the row counts what is still to buy." },
    { name = "Exclude BoP (Learn > Filters)",
        text = "A pattern of a normal dungeon that binds when picked up is left out like one of a raid. A pattern whose binding is not known shows. The line at the bottom says how many recipes only this filter hides." },
    { name = "Exclude already listed items (Picks > Filters)",
        text = "Each threshold counts only while its box is ticked; your auctions have to reach all the ticked ones, or at least one of them: Settings > Picks chooses. With all of them (at first), the count and the value are a minimum next to a share threshold: with fewer units, or worth less, the item is never left out. The units have a second number for items that stack, for example 5 for gear and 200 for food and leather; while it is empty, the first one counts for everything. While an item's C/8h or C/24h is not known yet (?), its share leaves nothing out. A C/24h share at or above what a pick sells at most (Settings > Picks, 25% by default) changes nothing: a plan adds no more units there anyway." },
    { name = "Nodes (Farm > Filters)",
        text = "The gathers of every character of this realm count. An herb shows while your Herbalism reaches the lowest skill you gathered it at, a vein while your Mining reaches the skill it asks for. Per kill holds every item your gathers gave (herbs, seeds, ore, stone, gems, Scarce materials), a vein with all its hits, an item fewer than 1 in 10 gave at its rate over every zone." },
    { name = "Dynamic snipe thresholds (Settings > Sniper)",
        text = "The highest price counts every unit the pick buys at that price. A craft pick raises all its AH materials by the same share, a flip pick prices on its Expected. A pick you added with your own max prices keeps them." },
    { name = "After adding an item without a plan (Settings > Sniper)",
        text = "With the cursor in its max units box the item is added and the sniper window opens on it; while every sniped item needs max units it buys nothing until you type them. Added without max units it buys whatever the budget allows. A pick without AH purchases is such an item too." },
    { name = "Check watched items while the sniper window is open (Settings > Watchlist)",
        text = "One watched item is searched per round after the sniped items, so a round takes one search longer; with nothing to snipe one about every 2 seconds, while a sniped item has offers one about every 30 seconds. About 30 watched items are checked within a minute beside the snipes, more of them more slowly; the deep scan covers all of them every 15 minutes anyway. They wait while a hit waits for the wheel (30 seconds at most), in combat, during a deep scan and on Blizzard's Buy and Sell pages." },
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

-- An entry's keys (an id or the entry) as they are now: an action's click is the one in use (FRV-709, core/Clicks.lua),
-- nil while it has none; the others have theirs written down
function FM.GuideKeys(entry)
    if type(entry) ~= "table" then entry = FM.GuideClick(entry) end
    if not entry then return nil end
    if entry.setting == "ahKey" then return FM.AHKeyText() end -- the action key at the AH (FRV-505)
    if not entry.action then return entry.keys end
    if FM.ClickBinding(entry.action) == FM.CLICK_NONE then return nil end
    return FM.ClickText(entry.action)
end

-- Whether a row's click does something else on the tab shown: a fixed click (a plain click, the chat link) an action has
-- now, or an action of every row whose click an action of the tab has too, which goes first. With the row: what the click
-- itself would run on it (ui/table/Actions.lua FM.RowClickAction), else by the tab alone. tab: the tab of the row's list
-- (the marketplace's when nil, FRV-805)
local function Overruled(entry, row, tab)
    local click = entry.click or entry.action and FM.ClickBinding(entry.action)
    if row and click and FM.RowClickAction then
        local runs = FM.RowClickAction(click, row, tab)
        return runs ~= nil and runs.id ~= entry.action
    end
    if entry.click then return FM.ClickTakenByAll(entry.click, "market") end
    local action = entry.action and FM.ClickAction(entry.action)
    if not action or action.tabs then return false end
    local T = FM.TableUI
    tab = tab or T and T.CurrentTab and T.CurrentTab()
    local first = tab and FM.ClickActions(FM.ClickBinding(action.id), action.group, FM.ClickTab(tab))[1]
    return first ~= nil and first ~= action
end

-- A tooltip's click hint (FRV-450): the entry's keys and its hint, "Ctrl+Alt+LMB: make this tooltip sticky", or the
-- caller's text where the line depends on the row ("Shift+LMB: snipe Heavy Leather x20"); a text that starts with
-- "for " or "to " follows the keys without a colon ("RMB for more options", "Hold Shift to show details"). nil for an action that is not bound, or
-- whose click does something else on the tab shown, on that very row when the caller gives it (FRV-709): no line
-- (FM.HintLine skips it). Every hint line of the
-- AddOn is built here (tests/foreverfreemarket/guide_test.lua finds a hand-written one), and an unknown id is an error
function FM.GuideHint(id, text, row, tab)
    local entry = FM.GuideClick(id)
    if not entry then error("FM.GuideHint: no click entry " .. tostring(id), 2) end
    local keys = FM.GuideKeys(entry)
    if not keys or Overruled(entry, row, tab) then return nil end
    text = text or entry.hintNoBuy and not FM.BuyTabOn() and entry.hintNoBuy or entry.hint
    if text:sub(1, 4) == "for " or text:sub(1, 3) == "to " then return keys .. " " .. text end
    return keys .. ": " .. text
end

-- Adds a hint to a tooltip, nothing for nil
function FM.HintLine(tip, hint, r, g, b)
    if hint then tip:AddLine(hint, r, g, b, true) end
end

-- The sticky tooltip's hint of a row tooltip; while Shift held shows the full tooltip (FRV-553, ui/RowTips.lua) the full
-- one's
function FM.RowStickyHint(row, tab)
    if FM.RowTipShiftHeld and FM.RowTipShiftHeld() then return FM.GuideHint("row.stickyFull", nil, row, tab) end
    return FM.GuideHint("row.sticky", nil, row, tab)
end

-- A word's or a click's sentence: with the feed while its AddOn is installed (FRV-432, FRV-901), else the one without it
function FM.GuideWordText(entry)
    if entry.feed and FM.FeedInstalled and FM.FeedInstalled() then return entry.feed end
    return entry.text
end

-- A word's entry by its id, nil for an unknown id
local wordById
function FM.GuideWord(id)
    if not wordById then
        wordById = {}
        for _, entry in ipairs(GUIDE.words) do wordById[entry.id] = entry end
    end
    return wordById[id]
end

-- A column's tooltip that is a word's sentence: "PPG: profit per 1g invested (...)", and more after it where the
-- tooltip says more
function FM.GuideWordTip(id, more)
    local entry = FM.GuideWord(id)
    return entry.word .. ": " .. FM.GuideWordText(entry) .. (more and (" " .. more) or "")
end

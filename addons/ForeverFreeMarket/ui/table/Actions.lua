local _, FM = ...

-- What a row's clicks do: what it buys on the Buy tab (or in the AH's own search), link in chat, the actions of core/Clicks.lua (snipe, the sticky
-- tooltip, the recipe, ...; FRV-709) and the right-click menu
local T = FM.TableUI

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring

local INFO_COLOR, ItemLink, Name = T.INFO_COLOR, T.ItemLink, T.Name
local Settings, CurrentTab, ViewOf = T.Settings, T.CurrentTab, T.ViewOf
local RowSource, SnipeTargets, SnipeLabel, NothingLeft = T.RowSource, T.SnipeTargets, T.SnipeLabel, T.NothingLeft
local SnipeRow, RowLines, RowId, SnipedForPlan, ItemOf = T.SnipeRow, T.RowLines, T.RowId, T.SnipedForPlan, T.ItemOf

---------------------------------------------------------------- actions

-- tab in the functions below: the tab of the list the row belongs to (its button's view, FRV-805)

-- What a click lists on the Buying tab: only what you would buy at the AH (FRV-79, trade/picks/Candidates.lua FM.ShoppingList): a
-- pick its plan's AH purchases, a craft or recipe its AH materials (never the item), a flip, a vendor resell or
-- an item without a craft the item itself, an AH flip with its units and the price it buys up to; an Upgrades or gear
-- row one piece of its variant ("of the Bear", FRV-271) at its price; a set bundle of Upgrades (FRV-289) the pieces it buys
local function Piece(row)
    return { key = row.key, name = row.name, bonus = row.bonus, price = row.price, need = 1 }
end

local function ShoppingList(row, tab)
    if tab.upgrades and row.bundle then
        local keys = {}
        for _, piece in ipairs(FM.UpgradeBundleListings(row)) do keys[#keys + 1] = Piece(piece) end
        return keys
    end
    if tab.upgrades and type(row.key) == "string" then return { Piece(row) } end
    -- a Database row (FRV-77): the item itself, whatever its best use
    if tab.database then return FM.ShoppingList("item", row) end
    local use, src = RowSource(row.stepsOf or row, tab)
    if use and use.picks then return FM.ShoppingList("pick", src) end
    if use and (use.crafts or use.learn) and src.craft then return FM.ShoppingList("craft", src) end
    if use and use.id == "flips" and src.kind ~= "vendor" and src.units and src.top then return { { key = src.key, need = src.units, upTo = src.top } } end
    return FM.ShoppingList("item", src)
end

-- The Buying tab did not show (FM.BuyShowSelection and its kin): why, in one chat line
local function SayNotShown(why)
    if why == "hidden" then
        FM.TableHiddenLine("buy")
    elseif why == "closed" then
        FM.Print("Open the Auction House: what it buys there then opens on its Buying tab.")
    end
end

-- A plain click on a row (FRV-503): the Buying tab of the open Auction House window, a pick on its group of the Plan list,
-- any other row (and a pick the plan shown buys nothing for, as one out of its scope) as the Selection list. The marketplace
-- keeps its own tab (FRV-806). Without that tab (Settings > Tabs) Blizzard's own list or Auctionator searches the same
-- (FM.SearchAtAH, ui/AHButton.lua; FRV-738, FRV-807). Away from the AH it says to open it
local function OpenOnBuy(row, tab)
    local here = FM.BuyTabOn()
    if not FM.ahOpen then
        if here then return SayNotShown("closed") end
        FM.SearchAtAH({})
        return
    end
    local name = row.bundle and row.name or tab.upgrades and row.name or Name(row.key)
    local keys = ShoppingList(row, tab)
    if not keys[1] then
        FM.Print("Nothing to buy on the AH for " .. name .. ": what it needs comes from a vendor or your bags.")
        return
    end
    local pick = tab.picks and (row.stepsOf or row) or nil
    local ok, why
    if not here then
        ok = FM.SearchAtAH(keys) ~= nil
    elseif pick then
        ok, why = FM.BuyShowPlan(pick.key)
    end
    if here and not ok and (not pick or why == "none") then ok, why = FM.BuyShowSelection(name, keys, pick) end
    if not ok then return SayNotShown(why) end
    -- a pick you go to buy for is one you act on: accepted (FRV-626)
    if pick and FM.AcceptPick then FM.AcceptPick(pick.key) end
end

-- "Link item to chat" of every row's menu (FRV-627; an Upgrades row: its own link, with the suffix): into the chat's
-- open input, else the chat input opened with it. Blizzard's InsertLink alone (what Shift+click uses) puts the name into
-- the Auction House's search box while no chat input is open, and the click on the menu closes an empty one
local function LinkToChat(link)
    if type(link) ~= "string" then return end
    local chat = _G.ChatFrameUtil
    if type(chat) ~= "table" then return end
    if chat.GetActiveWindow and chat.GetActiveWindow() then
        chat.InsertLink(link)
    elseif chat.OpenChat then
        chat.OpenChat(link)
    end
end

-- Favorites' "Search all at the AH" (FRV-47, FRV-503): the Buying tab on its Favorites list with its Check all
-- started (FRV-729; ignored items are none of its rows). Without that tab all of them in one search (FM.SearchAtAH)
local function SearchFavorites()
    local here = FM.BuyTabOn()
    if here and not FM.ahOpen then return SayNotShown("closed") end
    local entries = {}
    for key, on in pairs(type(Settings().favorites) == "table" and Settings().favorites or {}) do
        if on and not FM.IsExcluded(key) then entries[#entries + 1] = key end
    end
    if FM.ahOpen and not entries[1] then
        FM.Print("No favorites yet: right-click a row in any tab > Add to Favorites.")
    elseif here then
        local ok, why = FM.BuyShowList("favs", true)
        if not ok then SayNotShown(why) end
    else
        table.sort(entries)
        FM.SearchAtAH(entries)
    end
end

-- A set bundle's menu (FRV-289): at the AH "Buy <piece>" for each piece it buys, "Try them on"; a bundle is no item, so
-- nothing of an item's own (favorite, ignore, watch, history: each piece's own row has them)
local function ShowBundleMenu(button, row)
    MenuUtil.CreateContextMenu(button, function(_, root)
        root:CreateTitle(row.name or "Set bundle")
        if FM.ahOpen and FM.UpgradeBuyOpen then
            for _, piece in ipairs(FM.UpgradeBundleListings(row)) do
                root:CreateButton("Buy " .. (piece.name or Name(piece.key)), function() FM.UpgradeBuyOpen(piece) end)
            end
        end
        root:CreateButton("Try them on", function() FM.UpgradeTryOn(row) end)
    end)
end

local GREEN, BLUE = FM.COLOR.GREEN, FM.COLOR.BLUE

-- A menu entry's tooltip: its title and one line
local function Tip(entry, title, text)
    if entry.SetTooltip and title then
        entry:SetTooltip(function(tooltip)
            GameTooltip_SetTitle(tooltip, title)
            if text and GameTooltip_AddNormalLine then GameTooltip_AddNormalLine(tooltip, text, true) end
        end)
    end
end

-- A menu entry greyed out with a tooltip that says why
local function Disable(entry, title, text)
    if entry.SetEnabled then entry:SetEnabled(false) end
    Tip(entry, title, text)
end

-- An entry of a pick whose plan is frozen (FRV-404): it waits until you unfreeze it
local function FrozenOff(entry)
    Disable(entry, "Unfreeze the plan first", "Its plan is frozen: right-click > Unfreeze this plan, then this works again.")
end

-- The pick of the plan shown now by its item: the sniper may have bought, and a new plan come, while a menu was open
local function PickNow(pick)
    for _, p in ipairs(FM.trade and FM.trade.picks or {}) do
        if p.key == pick.key then return p end
    end
    return pick
end

-- A pick to the sniper (FRV-143; the menu's "Add plan to sniper" and the click pick.snipe, "restart" row.snipeRestart): every
-- AH purchase its plan still has to buy, and the pick is accepted (FRV-626), with the AH open or not
local function PickToSniper(pick, mode, tab)
    if FM.SniperEnabled and not FM.SniperEnabled() then
        FM.PrintPartOff("sniper") -- off (FRV-253): nothing happens
        return
    end
    pick = PickNow(pick)
    local targets, of, trace, status, paused = SnipeTargets(pick, mode, tab)
    if targets then
        SnipeRow(targets, of, mode, trace, tab)
    elseif status == "bought" then
        NothingLeft(of) -- everything bought since the plan (FRV-185)
    elseif status == "noflip" then
        FM.Print("Nothing to snipe for " .. Name(of.key) .. ". " .. FM.FlipNoneText(of)) -- (FRV-1124)
    elseif status == "linked" then
        FM.Print("Nothing to snipe for " .. Name(pick.key) .. ": your other picks make what it needs (its steps name them).")
    elseif status == "shared" then
        FM.Print("Nothing to snipe for " .. Name(pick.key) .. ": " .. FM.StationSnipedText(paused) .. ".")
    elseif status == "auction" then
        -- all it buys at the AH is sold per auction (FRV-192)
        FM.Print("Nothing to snipe for " .. Name(pick.key) .. ": what it buys at the AH is sold per auction, only stackable"
            .. " items (commodities) can be sniped. Nothing added.")
    else
        FM.Print("Nothing to snipe for " .. Name(pick.key) .. ": what it needs comes from a vendor or your bags"
            .. FM.VendorLeftText(pick) .. ".")
    end
    if FM.AcceptPick and FM.AcceptPick(pick.key) then FM.RefreshTable() end
end

-- Something a pick's menu or click asked for that failed, in the chat
local function Failed(what, pick, ok, why)
    if not ok then FM.PrintError("Failed to " .. what .. " " .. Name(pick.key) .. ": " .. tostring(why) .. ".") end
end

-- A row's menu in groups (a group without an entry leaves no divider): add(text, onClick) an entry, group() the divider
-- before the next one
local function Grouped(root)
    local any = false
    return function(text, onClick)
        any = true
        return root:CreateButton(text, onClick)
    end, function()
        if any and root.QueueDivider then root:QueueDivider(true) end
    end
end

-- Track <NPC> (its name in light blue, its tooltip whether it teaches the recipe or sells the item; greyed without
-- TomTom); a recipe only on the AH says so instead
local function AddTrack(root, add, key, own)
    local place, why = FM.TrackTarget(key, own)
    if place then
        local who = place.npc or (why == "learn" and "the trainer" or "the vendor")
        local track = add("Track " .. BLUE .. who .. "|r", function() FM.TrackVendor(key, own) end)
        local tomtom = _G.TomTom
        local noTomTom = not (tomtom and tomtom.AddWaypoint)
        if noTomTom and track.SetEnabled then track:SetEnabled(false) end
        if track.SetTooltip then
            track:SetTooltip(function(tooltip)
                GameTooltip_SetTitle(tooltip, "Track " .. who)
                if GameTooltip_AddNormalLine then
                    GameTooltip_AddNormalLine(tooltip, why == "learn" and ("Teaches the recipe of " .. Name(key) .. ".")
                        or why == "drop" and ("Drops the recipe of " .. Name(key) .. ".")
                        or ("Sells " .. Name(key) .. "."), true)
                end
                if noTomTom then
                    if GameTooltip_AddErrorLine then
                        GameTooltip_AddErrorLine(tooltip, "Install TomTom to enable NPC tracking", true)
                    else
                        tooltip:AddLine("Install TomTom to enable NPC tracking", 1, 0.33, 0.33, true)
                    end
                end
            end)
        end
        return true
    elseif FM.RecipeOnAH and FM.RecipeOnAH(key) then
        -- a pattern on the AH has no NPC to walk to: say where the recipe comes from instead
        root:CreateTitle("Recipe on AH", INFO_COLOR)
        return true
    end
    return false
end

-- Show on Buying tab (FRV-97, ui/buy/Queue.lua): what a click on the row lists there, always as the Buy tab's Selection list; a
-- pick's (pick) with what is still to buy and its max prices, and it accepts the pick (FRV-626)
local function AddShowOnBuy(add, title, keys, pick)
    local show = add("Show on Buying tab", function()
        local ok, why = FM.BuyShowSelection(title, keys, pick)
        if ok and pick and FM.AcceptPick then
            FM.AcceptPick(pick.key)
        elseif not ok then
            SayNotShown(why)
        end
    end)
    if not keys[1] then
        Disable(show, "Nothing to buy on the AH", "What it needs comes from a vendor or your bags.")
    elseif FM.UseAuctionatorTabs() then
        Disable(show, "Auctionator's tabs are used", "Settings > Tabs: uncheck \"Use Auctionator tabs on the auction house\" to have the Buying tab.")
    elseif not FM.BuyTabOn() then
        Disable(show, "The Buying tab is hidden", "Settings > Tabs shows it again.")
    elseif not FM.ahOpen then
        Disable(show, "Open the Auction House", "Buying is a tab of the Auction House window.")
    else
        Tip(show, "Show on Buying tab", "Lists what this row buys at the AH on the Buying tab of the Auction House window, with live prices.")
    end
end

-- Favorites, the named lists (FRV-500, ui/BuyLists.lua; a row of one "of the ..." variant: that variant), Ignore, and while an
-- item is marked as answered within minutes (FRV-1023, scan/AnsweredLog.lua) the click that drops the mark: the same entries
-- in every row's menu
local function AddFavoriteIgnore(add, key, row, tab)
    local favorite = FM.IsFavorite(key)
    add(favorite and "Remove from Favorites" or "Add to Favorites", function()
        FM.SetFavorite(key, not favorite)
        FM.Print(Name(key) .. (favorite and " removed from the favorites." or " added to the favorites."))
        FM.RefreshTable()
    end)
    if FM.BuyListAddMenu then
        local saved = row and tab.buy and row.saved or nil
        local bonus = saved and saved.bonus or row and row.bonus or nil
        FM.BuyListAddMenu(add, key, bonus, bonus and row.name, saved)
    end
    local ignored = FM.IsExcluded(key)
    add(ignored and "Stop ignoring this item" or "Ignore this item", function()
        FM.SetExcluded(key, not ignored)
        FM.Print(ignored and (Name(key) .. " is back in the marketplace.")
            or (Name(key) .. " ignored: hidden from the other tabs and the picks, not from Selling. Items > Ignored lists it."))
        FM.PicksHeldSync() -- it leaves the plan shown, the next one counts without it (FRV-646, FRV-673)
        FM.RefreshTable()
    end)
    local mark = FM.AnsweredMark and FM.AnsweredMark(key, FM.Now())
    if mark then
        local text = FM.AnsweredText(mark):gsub("^%l", string.upper)
        Tip(add("Forget: answered within minutes", function()
            FM.AnsweredForget(key)
            FM.Print(Name(key) .. " counts as any other item again, from the next plan on. A new sign marks it again.")
            FM.RefreshTable()
        end), "Forget: answered within minutes", text .. ". Until then those at the cheapest prices count as cheaper than yours. This drops it.")
    end
end

-- The row's recipe in its profession window (FRV-132, ui/OpenRecipe.lua); a row without a craft you know says why
local function OpenRowRecipe(row, tab)
    local target, why = FM.CraftTarget(RowSource(row.stepsOf or row, tab))
    if target then
        FM.OpenRecipe(target)
    else
        local key = (row.stepsOf or row).key
        FM.PrintError("Failed to open a recipe" .. (type(key) == "string" and (" for " .. Name(key)) or "") .. ": " .. tostring(why) .. ".")
    end
end

-- Right-click menu of a pick (FRV-627), the maintainer's order, two dividers:
--   * Mark as completed (green while the pick is done; FM.CompletePick: it leaves the plan shown, FRV-626), Hide plan
--     from Picks (for "Hide plan for", FM.HidePick; every kind of pick), Show on Buy tab (none while that tab is hidden)
--   * Freeze this plan or Unfreeze this plan (FRV-404; one out of scope joins the plan, FM.FreezePick), Add plan to
--     queue (as Ctrl+click, only with Forever Craft Queue loaded, greyed with why, FRV-651), Add plan to sniper (always
--     this label in white, FRV-405, greyed with why when the click would add nothing), Change amount (the number opens in
--     its row, FRV-626), Reset amount (greyed while the total is the plan's own; both "... total amount" while the row
--     shows its progress, "8/15", FRV-652), then what only some picks have: Edit pick... (one you added,
--     FRV-381), Remove from Picks (one whose amount you set, FRV-188), Track <NPC>, Snipe at <price> (FRV-149); Watch
--     item price...
--   * Add to Favorites, Add to list, Ignore this item, Forget: answered within minutes (only while the item is marked,
--     FRV-1023), Show price history, Link item to chat
local function ShowPickMenu(button, row, tab)
    local pick = row.stepsOf or row
    local key = pick.key
    local targets, _, trace, status, paused = SnipeTargets(pick, nil, tab)
    local done = FM.PickDone(pick)
    MenuUtil.CreateContextMenu(button, function(_, root)
        root:CreateTitle(Name(key))
        local Add, Group = Grouped(root)
        Tip(Add(done and (GREEN .. "Mark as completed|r") or "Mark as completed", function()
            Failed("take out", pick, FM.CompletePick(key))
        end), "Mark as completed", done and "Hides this completed pick."
            or "It leaves the plan now, " .. FM.PickEditText(true) .. ". A later plan may choose its item again.")
        Tip(Add("Hide plan from Picks", function() Failed("hide the pick of", pick, FM.HidePick(key)) end), "Hide plan from Picks",
            "No pick of it for " .. FM.HideTimeText(FM.HidePickMinutes()) .. ", " .. FM.PickEditText(true)
            .. "; then it comes back with the next plan. Settings > Picks: Hide plan for sets how long.")
        if FM.BuyShowSelection and FM.BuyTabOn() then
            AddShowOnBuy(Add, Name(key), ShoppingList(row, tab), pick)
        end
        Group()
        if pick.frozen then
            Tip(Add("Unfreeze this plan", function() Failed("unfreeze the plan of", pick, FM.UnfreezePick(key)) end),
                "Unfreeze this plan", "The pick updates again from the next plan on (" .. FM.NextPlanText() .. "); what is done already counts on.")
        else
            Tip(Add("Freeze this plan", function() Failed("freeze the plan of", pick, FM.FreezePick(key)) end), "Freeze this plan",
                pick.campLater and "Keeps this pick as shown. It joins the plan once its crafting station can be placed."
                or pick.extra and "Takes this pick into the plan and keeps it as shown. The plan's last picks make room for it if your budget needs it."
                or ("Keeps this pick exactly as shown: its amount, Invest, Expected and steps. The other picks keep updating; "
                    .. "it still counts in the budget."))
        end
        if FM.CraftQueueLoaded and FM.CraftQueueLoaded() then
            local queue = Add("Add plan to queue", function() FM.QueuePick(PickNow(pick)) end)
            local why, left = FM.QueueBlocked(pick)
            if why then
                Disable(queue, "Cannot be queued", why:sub(1, 1):upper() .. why:sub(2) .. ".")
            else
                Tip(queue, "Add plan to queue", "Puts the plan's " .. FM.FormatCount(left) .. " into Forever Craft Queue, the "
                    .. "materials it crafts first. Queued already: set to that number, never added on top.")
            end
        end
        local snipe = Add("Add plan to sniper", function() PickToSniper(pick, "add", tab) end)
        local sniped, repriced
        if targets then sniped, repriced = SnipedForPlan(targets, trace) end
        if FM.SniperEnabled and not FM.SniperEnabled() then
            -- the sniper is off (FRV-253): it would refuse the plan
            Disable(snipe, "The sniper is disabled", "Turn it on in the settings: /ffm options.")
        elseif status == "bought" then
            -- every AH purchase bought since the plan (FRV-185): nothing to send
            Disable(snipe, "Nothing left to buy", "Its plan's AH purchases were all bought since the plan.")
        elseif status == "noflip" then
            Disable(snipe, "Nothing to buy now", FM.FlipNoneText(pick)) -- (FRV-1124)
        elseif status == "linked" then
            Disable(snipe, "Nothing to buy at the AH", "Your other picks make what it needs: its steps name them.")
        elseif status == "shared" then
            Disable(snipe, "Nothing more to buy", "Its plan buys nothing else: " .. FM.StationSnipedText(paused) .. ".")
        elseif status == "auction" then
            -- all it buys at the AH is sold per auction (FRV-192): the sniper would refuse it
            Disable(snipe, "Sold per auction", "Only stackable items (commodities) can be sniped. This one is sold per auction.")
        elseif not targets then
            -- its plan buys nothing at the AH (vendor materials, your bags): nothing to send
            Disable(snipe, "Nothing to buy at the AH", "Its plan buys nothing at the AH: what it needs comes from a vendor or your bags.")
        elseif sniped and not repriced then
            -- the sniper has all this pick still has to buy (FRV-143, FRV-608): the click adds nothing; with other
            -- prices the click sets this plan's, so it stays
            local again = FM.GuideKeys("row.snipeRestart") -- nil: that click is not bound (FRV-709)
            Disable(snipe, "Already added to the sniper",
                "Every AH purchase of this plan is in the sniper already." .. (again and (" " .. again
                    .. " on the row to start its counts again.") or ""))
        end
        -- (the menu closes first: the input would lose its focus with it)
        -- while the row shows its progress ("8/15") both are about the second number
        local total = FM.AmountProgress(pick) ~= nil and "total amount" or "amount"
        local change = Add("Change " .. total, function()
            C_Timer.After(0, function()
                if T.AmountEditKey then T.AmountEditKey(key, ViewOf(button)) end
            end)
        end)
        local reset = Add("Reset " .. total, function() Failed("reset the amount of", pick, FM.SetPickAmount(key, nil)) end)
        if not pick.amountEdit then
            local why = pick.kind == "stock" and "It lists the units you hold." or "It has no amount of its own."
            Disable(change, "Its amount cannot be set", why)
            Disable(reset, "Its amount cannot be set", why)
        else
            Tip(change, "Change " .. total, pick.frozen and "Your own target for it; what is done already counts on."
                or "Your own amount for it: " .. (pick.extra and "the plan stays as it is" or FM.PickEditText()) .. ".")
            if not pick.amountSet then
                Disable(reset, "It has the plan's number already")
            elseif pick.frozen then
                Tip(reset, "Reset " .. total, pick.planAmount and ("The plan's own " .. FM.FormatCount(pick.planAmount)
                    .. " back; what is done already counts on.") or "The number the plan gives it now, on top of what is done already.")
            end
        end
        -- a pick you added with "Add item to Picks..." (FRV-381): its dialog with its number and max prices
        local entry = FM.SetPickEntry and FM.SetPickEntry(key) or nil
        if pick.amountSet and entry and entry.added and FM.AddPickOpen then
            local edit = Add("Edit pick...", function() FM.AddPickOpen(key, entry.from or pick.from, "pick") end)
            if pick.frozen then FrozenOff(edit) end
        end
        -- a pick whose amount you set (FRV-188): out of the plan shown; the next plan may choose it again by itself
        -- (Ignore keeps it out)
        if pick.amountSet and FM.RemoveSetPick then
            local remove = Add("Remove from Picks", function() Failed("remove from Picks", pick, FM.RemoveSetPick(key)) end)
            if pick.frozen then FrozenOff(remove) end
        end
        AddTrack(root, Add, key, row.offer)
        local watchSnipe = FM.WatchSnipePrice and FM.WatchSnipePrice(key)
        if watchSnipe then
            Add("Snipe at " .. FM.WatchMoney(watchSnipe), function() FM.WatchSnipe(key, watchSnipe) end)
        end
        if FM.WatchOpen then
            Add(FM.Watched(key) and "Edit price watch..." or "Watch item price...", function() FM.WatchOpen(key) end)
        end
        Group()
        AddFavoriteIgnore(Add, key, nil, tab)
        if FM.ShowPriceGraph then Add("Show price history", function() FM.ShowPriceGraph(key) end) end
        Add("Link item to chat", function() LinkToChat(ItemLink(key)) end)
    end)
end

-- Right-click menu of a row outside Picks (FRV-383; a pick's: ShowPickMenu), in groups with a divider between them:
--   * at the top the entries of the row's context: Buy this listing (an Upgrades row at the AH, FRV-204), Show on Buy
--     tab (every tab but Buy: the row's shopping list as the Buy tab's Selection, FRV-97; greyed with why away from the
--     AH or with the Buy tab hidden), Show this pick again (the Ignored list's pick you hid, FRV-218, FRV-627)
--   * "Add item to Picks..." in green (Craft, Learn, Flip, an Items row with a craft or flip use; greyed for an item you
--     ignore, FRV-381) and "Snipe materials..." ("Snipe this item..." on a Flip row, FRV-382): their dialogs
--     (ui/AddPick.lua). Then "Snipe at <price>" for an item with a Drops to watch (FRV-149) and the price watch (FRV-145)
--   * Add to Favorites or Remove from Favorites, Add to list (FRV-500; on a row of a named list on Buy also Remove from
--     list), Ignore or Stop ignoring, Forget: answered within minutes (only while the item is marked, FRV-1023)
--   * Open recipe (Learn, a recipe you know: Ctrl+click adds it to the craft queue there, FRV-1306), Track <NPC> (AddTrack),
--     Show price history (FRV-76's price graph, FRV-52's history) and Link item to chat (FRV-627)
-- A set bundle has its own menu (ShowBundleMenu)
local function ShowRowMenu(button, row)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    if row.bundle then return ShowBundleMenu(button, row) end
    local tab = CurrentTab(ViewOf(button))
    if tab.picks then return ShowPickMenu(button, row, tab) end
    local key = row.key
    local _, _, _, status = SnipeTargets(row, nil, tab)
    local gear = tab.upgrades and true or false -- an Upgrades row: one gear listing (FRV-203)
    -- what the row is added to Picks as (an Items row: its best use)
    local from = FM.AddPickFrom and FM.AddPickFrom(RowSource(row, tab)) or nil
    MenuUtil.CreateContextMenu(button, function(_, root)
        root:CreateTitle(gear and (row.name or Name(key)) or Name(key))
        local Add, Group = Grouped(root)
        -- the row's context
        -- at the AH: the buy window looks the listing up and buys it on your click (FRV-204); gear you own (FRV-206,
        -- never a row since FRV-605) has none
        if gear and not row.owned and not row.notListed and FM.ahOpen and FM.UpgradeBuyOpen then
            Add("Buy this listing", function() FM.UpgradeBuyOpen(row) end)
        end
        if not tab.buy and FM.BuyShowSelection then
            AddShowOnBuy(Add, gear and (row.name or Name(key)) or Name(key), ShoppingList(row, tab))
        end
        -- Selling's own list (FRV-1342, ui/sell/Clicks.lua)
        if tab.sell then
            if FM.SellRemoved(key) then
                Add("Back to Selling tab", function() FM.ItemListRemove("sell", key) end)
            else
                Add(FM.COLOR.ORANGE .. "Remove from Selling tab|r", function() FM.SellRemove(row) end)
            end
        end
        -- the Ignored list's row of a pick you hid (FRV-218, FRV-627): its hidden entry goes, the next plan counts with it
        if row.hiddenPick and FM.UnhidePick then
            Add("Show this pick again", function()
                local shown = FM.UnhidePick(key)
                FM.Print(Name(key) .. (shown and ": no longer hidden, the next plan on Picks counts with it."
                    or ": it was not hidden any more."))
                FM.RefreshTable()
            end)
        end
        Group()
        -- Picks and the sniper
        if from then
            local frozen = FM.FrozenPickEntry and FM.FrozenPickEntry(key)
            -- a Level up stretch (FRV-539): its crafts' items as the Amount
            local amount = tab.levelUp and FM.LevelUpAmount and FM.LevelUpAmount(row) or nil
            local crafter, as
            if tab.levelUp then crafter, as = FM.LevelUpCrafter(row) end -- (the route's character, FRV-1305)
            from = as or from
            local addPick = Add((FM.IsExcluded(key) or frozen) and "Add item to Picks..." or (GREEN .. "Add item to Picks...|r"),
                function() FM.AddPickOpen(key, from, "pick", amount, crafter) end)
            if FM.IsExcluded(key) then
                Disable(addPick, "ignored: Items > Ignored")
            elseif frozen then
                -- its plan is frozen on Picks (FRV-404): it stays as it is until you unfreeze it
                Disable(addPick, "Its plan is frozen on Picks", "Unfreeze it there first: right-click its row > Unfreeze this plan.")
            end
            local flip = from == "flip" or from == "vendor"
            local snipe = Add(flip and "Snipe this item..." or "Snipe materials...", function() FM.AddPickOpen(key, from, "snipe", amount, crafter) end)
            if from == "vendor" then
                -- a Vendor flip (FRV-327) is bought from its vendor, never on the AH
                Disable(snipe, "Bought from a vendor", "A Vendor flip buys the item from its vendor: nothing to snipe on the AH.")
            elseif flip and status == "auction" then
                Disable(snipe, "Sold per auction", "Only stackable items (commodities) can be sniped. This one is sold per auction.")
            end
        end
        -- "Snipe at <price>" of an item with a Drops to watch (FRV-149, trade/Watch.lua): that price as the sniper's buyout;
        -- only for an item the sniper takes
        local watchSnipe = FM.WatchSnipePrice and FM.WatchSnipePrice(key)
        if watchSnipe then
            Add("Snipe at " .. FM.WatchMoney(watchSnipe), function() FM.WatchSnipe(key, watchSnipe) end)
        end
        -- a price watch of the item on every tab (FRV-145, ui/Watch.lua): its dialog
        if FM.WatchOpen and type(key) == "string" then
            Add(FM.Watched(key) and "Edit price watch..." or "Watch item price...", function() FM.WatchOpen(key) end)
        end
        Group()
        AddFavoriteIgnore(Add, key, row, tab)
        Group()
        if (tab.learn or tab.levelUp) and FM.CraftTarget and FM.CraftTarget(RowSource(row, tab)) then
            Add("Open recipe", function() OpenRowRecipe(row, tab) end)
        end
        -- a Vendor flip goes to its own vendor; gear from the AH has no vendor or trainer to walk to
        if not gear then AddTrack(root, Add, key, row.offer) end
        if FM.ShowPriceGraph then
            Add("Show price history", function() FM.ShowPriceGraph(key) end)
        end
        if type(key) == "string" then
            Add("Link item to chat", function() LinkToChat((gear or row.variants) and row.link or ItemLink(key)) end)
        end
    end)
end

---------------------------------------------------------------- the clicks

-- A link into the chat, as the game's own click for it does: into the chat input you type in, else wherever Blizzard
-- puts it (the Auction House's search box while that is open)
local function InsertLink(link)
    if type(link) == "string" and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
end

-- A row's item in the chat: an Upgrades row its own link, with the suffix, a set bundle (FRV-289) every piece's
local function LinkRow(row, tab)
    if tab.upgrades then
        if not row.bundle then return InsertLink(row.link) end
        for _, piece in ipairs(row.pieces) do InsertLink(piece.link) end
        return
    end
    InsertLink(row.variants and row.link or ItemLink(row.key)) -- a Sell row of a variant: with its "of the ..." (FRV-744)
end

-- The row's tooltip as a window of its own (FRV-80); full (FRV-553): its full tooltip, the window's All on, whatever
-- Settings > Tooltips says (a window of the row already open switches to All)
local function Stick(row, full, tab)
    if not FM.StickyOpen then return end
    GameTooltip:Hide()
    FM.StickyOpen(RowId(tab, row), tab.id, tab.label, RowLines(tab, row, full), full)
end

-- What a row buys at the AH to the sniper at the table's prices: "add" (FRV-44: on top of what each item already
-- snipes) or "restart" (the counts from 0, FRV-128). A craft's row asks how many items to make and sends their materials (FRV-1233)
local function Snipe(row, mode, tab)
    local targets, of, trace, status, from = SnipeTargets(row, mode, tab)
    if status == "craft" then
        GameTooltip:Hide()
        -- (a Level up stretch: its number of items and its route's character, as "Add item to Picks...")
        local crafter, as
        if tab.levelUp then crafter, as = FM.LevelUpCrafter(row) end
        return FM.SnipeAskItems(of.key, as or from, mode, tab.id, tab.levelUp and FM.LevelUpAmount(row) or nil, crafter)
    end
    if status == "auction" then
        -- all it buys at the AH is sold per auction (FRV-192): both clicks add nothing and say why
        FM.Print("Nothing to snipe for " .. Name(of.key) .. ": what it buys at the AH is sold per auction, only stackable"
            .. " items (commodities) can be sniped. Nothing added.")
        return
    end
    GameTooltip:Hide()
    SnipeRow(targets, of, mode, trace, tab)
end

-- Buy listing (FRV-204): the buy window on a gear listing; a set bundle (FRV-289): on its first piece still listed (a
-- piece the buy window bought counts as yours until the next snapshot, so the next click buys the one after it)
local function BuyListing(row)
    local listing = row
    if row.bundle then
        listing = nil
        for _, piece in ipairs(FM.UpgradeBundleListings(row)) do
            if not listing and not FM.UpgradeGone(piece) then listing = piece end
        end
        if not listing then
            FM.Print("Nothing left to buy for " .. (row.name or "this set bundle") .. ": its listings are gone.")
            return
        end
    end
    GameTooltip:Hide()
    FM.UpgradeBuyOpen(listing)
end

-- What each action of core/Clicks.lua FM.CLICK_ACTIONS does on a row (of the tab) it applies to (FRV-709)
local RUN = {
    -- a pick's plan to the sniper, and the pick accepted, with the AH open or not (FRV-626); a completed one is hidden
    ["pick.snipe"] = function(row, tab) -- guide: pick.snipe, pick.done
        local pick = row.stepsOf or row
        GameTooltip:Hide()
        if FM.PickDone(PickNow(pick)) then
            Failed("hide", pick, FM.CompletePick(pick.key))
        else
            PickToSniper(pick, "add", tab)
        end
    end,
    ["row.snipe"] = function(row, tab) Snipe(row, "add", tab) end, -- guide: row.snipe
    ["row.snipeRestart"] = function(row, tab) -- guide: row.snipeRestart
        if not tab.picks then return Snipe(row, "restart", tab) end
        GameTooltip:Hide()
        PickToSniper(row.stepsOf or row, "restart", tab)
    end,
    -- Freeze this plan, Unfreeze this plan (FRV-404), as the row's menu
    ["pick.freeze"] = function(row) -- guide: pick.freeze
        local pick = PickNow(row.stepsOf or row)
        GameTooltip:Hide()
        if pick.frozen then
            Failed("unfreeze the plan of", pick, FM.UnfreezePick(pick.key))
        else
            Failed("freeze the plan of", pick, FM.FreezePick(pick.key))
        end
    end,
    ["row.sticky"] = function(row, tab) Stick(row, false, tab) end, -- guide: row.sticky
    ["row.stickyFull"] = function(row, tab) Stick(row, true, tab) end, -- guide: row.stickyFull
    ["row.watch"] = function(row) -- guide: row.watch
        GameTooltip:Hide()
        FM.WatchOpen(ItemOf(row))
    end,
    ["row.history"] = function(row) -- guide: row.history
        GameTooltip:Hide()
        FM.ShowPriceGraph(ItemOf(row))
    end,
    -- a Learn row's recipe into the craft queue (FRV-1306, ui/CraftQueue.lua)
    ["row.queue"] = function(row, tab) -- guide: row.queue
        GameTooltip:Hide()
        FM.QueueRow(row, tab)
    end,
    ["row.recipe"] = OpenRowRecipe, -- guide: row.recipe
    ["pick.recipe"] = OpenRowRecipe, -- guide: pick.recipe
    -- a pick's crafts into the craft queue (FRV-647, ui/CraftQueue.lua); a pick without a craft says why
    ["pick.queue"] = function(row) -- guide: pick.queue
        FM.QueuePick(PickNow(row.stepsOf or row))
    end,
    ["upgrade.buy"] = BuyListing, -- guide: upgrade.buy
    -- the item in the Dressing Room (FRV-205), no chat line
    ["upgrade.tryOn"] = function(row) -- guide: upgrade.tryOn
        FM.UpgradeTryOn(row)
    end,
}
FM.TableClickRuns = RUN -- for the tests: every action of the registry has its function

-- Whether an action has something to do on a row of a tab, saying why it cannot included (sold per auction, a
-- recipe not learned); an action without an entry always has
local function CanSnipe(row, mode, tab)
    if not FM.SnipeFromTable then return false end
    local targets, _, _, status = SnipeTargets(row, mode, tab)
    return targets ~= nil or status == "auction" or status == "craft"
end
local APPLIES = {
    ["row.snipe"] = function(row, tab) return CanSnipe(row, "add", tab) end,
    -- a completed pick has nothing to start again
    ["row.snipeRestart"] = function(row, tab)
        if not tab.picks then return CanSnipe(row, "restart", tab) end
        return not FM.PickDone(PickNow(row.stepsOf or row))
    end,
    ["row.watch"] = function(row) return ItemOf(row) ~= nil and FM.WatchOpen ~= nil end,
    ["row.history"] = function(row) return ItemOf(row) ~= nil and FM.ShowPriceGraph ~= nil end,
    -- without Forever Craft Queue its click opens the recipe, a click of its own says what is missing
    ["row.queue"] = function()
        return FM.QueueRow ~= nil and (FM.CraftQueueLoaded() or FM.ClickBinding("row.queue") ~= FM.ClickBinding("row.recipe"))
    end,
    ["row.recipe"] = function() return FM.CraftTarget ~= nil end,
    -- a craft pick away from the Auction House (FRV-647); one that has no recipe to open (a flip, another character's,
    -- not learned yet) as any row
    ["pick.recipe"] = function(row, tab)
        return not FM.ahOpen and FM.CraftTarget ~= nil and FM.CraftTarget(RowSource(row.stepsOf or row, tab)) ~= nil
    end,
    ["pick.queue"] = function() return FM.QueuePick ~= nil end,
    -- only at the AH, and not for an item of the Gear view that is not listed (FRV-207)
    ["upgrade.buy"] = function(row) return FM.ahOpen and FM.UpgradeBuyOpen ~= nil and not row.notListed end,
    ["upgrade.tryOn"] = function() return FM.UpgradeTryOn ~= nil end,
}

-- The action a click runs on a row of a tab (the marketplace's when nil), nil for none:
-- the tab's own before those of every row, one with
-- nothing to do on the row passed over. The click (OnRowClick) and the tooltips' hints (core/Guide.lua FM.GuideHint)
-- both ask here. A Level up stretch without a recipe (FRV-539) has its sticky tooltip, and the click of the craft queue
-- says that it has none
function FM.RowClickAction(click, row, tab)
    tab = tab or CurrentTab()
    local gap = tab.levelUp and not row.key
    for _, action in ipairs(FM.ClickActions(click, "market", FM.ClickTab(tab))) do
        if gap then
            local queue = action.id == "row.queue" and APPLIES["row.queue"]()
            if queue or action.id == "row.sticky" or action.id == "row.stickyFull" then return action end
        elseif not APPLIES[action.id] or APPLIES[action.id](row, tab) then
            return action
        end
    end
    return nil
end

-- A row's main action, its plain click: Sell (FRV-50) selects it for the post bar, Buy (FRV-97) for the bar and the
-- listings panel, Farm sets a waypoint, every other tab opens what it buys on the Buy tab (or in the AH's own search)
local function MainClick(row, tab)
    if tab.sell then
        if FM.SellSelect then FM.SellSelect(row.id) end -- guide: sell.select
    elseif tab.buy then
        if FM.BuySelect then FM.BuySelect(row) end -- guide: buy.select
    elseif tab.farm then
        FM.FarmWaypoint(row) -- guide: farm.waypoint
    else
        OpenOnBuy(row, tab) -- guide: row.search
    end
end

-- The row's menu; Farm has none
local function MenuClick(button, row, tab)
    if tab.farm then return end
    GameTooltip:Hide()
    ShowRowMenu(button, row)
end

-- The modifiers held now: Alt, Ctrl, Shift
local function KeysNow()
    return IsAltKeyDown and IsAltKeyDown(), IsControlKeyDown and IsControlKeyDown(), -- guide: none, the clicks of core/Clicks.lua
        IsShiftKeyDown and IsShiftKeyDown() -- guide: none, the same
end

-- A mouse button goes down on a row (button: its frame): the modifiers held then are the click's (FRV-949), the click
-- itself comes with the release and Shift let go a moment before it made a plain click of it
local function OnRowPressed(button, mouseButton)
    local alt, ctrl, shift = KeysNow()
    button.pressed = { button = mouseButton, alt = alt, ctrl = ctrl, shift = shift }
end
FM.TableRowPressed = OnRowPressed -- for the tests

-- The modifiers of the click being handled on a row: those of its press; with none held then, those held now
local function ClickKeys(button, mouseButton)
    local press = button.pressed
    if press and press.button == mouseButton and (press.alt or press.ctrl or press.shift) then
        return press.alt, press.ctrl, press.shift
    end
    return KeysNow()
end

-- A click on a row (FRV-709), the first rule that has something to do:
--   1. a plain right-click: the row's menu, always
--   2. you are typing in the chat and it is the game's click for a chat link: the item's link, nothing else
--   3. the action of the row's tab that has this click, 4. the action of every row that has it (core/Clicks.lua)
--   5. the game's click for a chat link: the link
--   6. a plain click: the row's main action; a right-click with modifiers that nothing took: the row's menu
-- A Level up stretch without a recipe (FRV-539) has its sticky tooltip and the craft queue's line that it has none
local function OnRowClick(button, mouseButton)
    local click = FM.ClickOf(mouseButton, ClickKeys(button, mouseButton))
    button.pressed = nil
    local row = button.row
    if not row then return end
    local tab = CurrentTab(ViewOf(button))
    if FM.RecordRow then FM.RecordRow(tab.id, click, row) end
    local gap = tab.levelUp and not row.key
    if click == "BUTTON2" then -- guide: row.menu
        if not gap then MenuClick(button, row, tab) end
        return
    end
    local link = not gap and FM.ChatLinkClick(click)
    if link and FM.ChatTyping() then return LinkRow(row, tab) end
    local action = FM.RowClickAction(click, row, tab)
    if action then return RUN[action.id](row, tab) end
    if gap then return end
    if link then
        LinkRow(row, tab)
    elseif click == "BUTTON1" then
        MainClick(row, tab)
    elseif mouseButton == "RightButton" then -- guide: row.menu
        MenuClick(button, row, tab)
    end
end
FM.TableRowClick = OnRowClick -- for the tests

-- Handed on to the files after this one
T.SearchFavorites, T.OnRowClick, T.OnRowPressed, T.ClickKeys = SearchFavorites, OnRowClick, OnRowPressed, ClickKeys

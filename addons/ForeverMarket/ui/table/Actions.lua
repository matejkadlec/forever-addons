local _, FM = ...

-- What a row's clicks do: search at the AH, link in chat, snipe, the sticky tooltip and the right-click menu
local T = FM.TableUI

local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring
local table_sort = table.sort

local INFO_COLOR, ItemLink, Name = T.INFO_COLOR, T.ItemLink, T.Name
local Settings, CurrentTab = T.Settings, T.CurrentTab
local RowSource, SnipeTargets, SnipeLabel, NothingLeft = T.RowSource, T.SnipeTargets, T.SnipeLabel, T.NothingLeft
local SnipeRow, RowLines, RowId, SnipedForPlan = T.SnipeRow, T.RowLines, T.RowId, T.SnipedForPlan

---------------------------------------------------------------- actions

-- What a click searches at the AH: only what you would buy there (FRV-79, trade/Picks.lua FM.ShoppingList): a
-- pick its plan's AH purchases, a craft or recipe its AH materials (never the item), a flip, a vendor resell or
-- an item without a craft the item itself; an Upgrades or gear row (one variant of its item) with the name it shows,
-- its random suffix too ("Engraved Pauldrons of Power"), so Auctionator's exact search finds it (FRV-271); a set bundle
-- of Upgrades (FRV-289) the pieces it buys
local function ShoppingList(row)
    if CurrentTab().upgrades and row.bundle then
        local keys = {}
        for _, piece in ipairs(FM.UpgradeBundleListings(row)) do keys[#keys + 1] = { key = piece.key, name = piece.name } end
        return keys
    end
    if CurrentTab().upgrades and type(row.key) == "string" then return { { key = row.key, name = row.name } } end
    -- a Database row (FRV-77): the item itself, whatever its best use
    if CurrentTab().database then return FM.ShoppingList("item", row) end
    local tab, src = RowSource(row.stepsOf or row)
    if tab and tab.picks then return FM.ShoppingList("pick", src) end
    if tab and (tab.crafts or tab.learn) and src.craft then return FM.ShoppingList("craft", src) end
    return FM.ShoppingList("item", src)
end

-- Searches the keys at the AH (FRV-47, FM.SearchAH in ui/AHButton.lua): Auctionator's shopping list when Auctionator is
-- loaded, else Blizzard's Buy list; away from the AH it says to open it. Returns how many items it searched
local function SearchKeys(keys)
    if not FM.ahOpen then
        FM.Print("Open the Auction House to search it.")
        return nil
    end
    local n, err = FM.SearchAH(keys)
    if not n then FM.PrintError("Failed to search the AH: " .. tostring(err)) end
    return n
end

local function SearchAtAH(row)
    local keys = ShoppingList(row)
    if FM.ahOpen and not keys[1] then
        FM.Print("Nothing to buy on the AH for " .. (row.bundle and row.name or Name(row.key)) .. ": what it needs comes from a vendor or your bags.")
        return
    end
    SearchKeys(keys)
end

-- Favorites' "Search all at the AH" (FRV-47): one search for every favorite, the items themselves (ignored ones are
-- not searched; the name filter does not narrow it)
local function SearchFavorites()
    local keys = {}
    for key, on in pairs(type(Settings().favorites) == "table" and Settings().favorites or {}) do
        if on and not FM.IsExcluded(key) then keys[#keys + 1] = key end
    end
    table_sort(keys)
    if FM.ahOpen and not keys[1] then
        FM.Print("No favorites yet: right-click a row in any tab > Add to Favorites.")
        return
    end
    local n = SearchKeys(keys)
    if n then FM.Print("Searching your favorites at the AH:", FM.FormatCount(n)) end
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
    Disable(entry, "Unfreeze the plan first", "Its plan is frozen: right-click > Unfreeze plan, then this works again.")
end

-- Right-click menu of a row (FRV-383), in groups with a divider between them (a group without an entry leaves none):
--   * at the top the entries of the row's context: Buy this listing (an Upgrades row at the AH, FRV-204), Show this pick
--     again (the Ignored list's flip pick you hid, FRV-218), Show on Buy tab (every tab but Buy: the row's shopping
--     list as the Buy tab's Selection, FRV-97; greyed with why away from the AH or with the Buy tab hidden)
--   * outside Picks: "Add item to Picks..." in green (Craft, Learn, Flip, an Items row with a craft or flip use; greyed
--     for an item you ignore, FRV-381) and "Snipe materials..." ("Snipe this item..." on a Flip row, FRV-382): their
--     dialogs (ui/AddPick.lua); on Picks first "Freeze plan" or, on a frozen pick, "Unfreeze plan" (FRV-404; greyed
--     on a pick out of scope), then "Add plan to sniper" (every AH purchase of its plan, as Shift+click; always
--     that label in white, FRV-405, greyed with a tooltip that says why when the click would add nothing: the sniper is
--     off, nothing is left to buy, it is sold per auction, the plan buys nothing at the AH, or it is in the sniper
--     already). Then "Snipe at <price>" for an item with a Drops to watch (FRV-149) and the price watch (FRV-145)
--   * Add to Favorites or Remove from Favorites, Ignore or Stop ignoring
--   * Track <NPC> (the NPC's name in light blue, its tooltip whether it teaches the recipe or sells the item; only where
--     there is one, disabled without TomTom; a recipe only on the AH says so instead), on Picks Edit pick... (a pick you
--     added), Remove from Picks (a pick whose amount you set, FRV-188), Hide this pick (a flip, FRV-193) and Reset amount
--     (FRV-194; these four greyed on a frozen pick until you unfreeze it, FRV-404), last Show price history (FRV-76's
--     price graph, FRV-52's history)
-- A set bundle has its own menu (ShowBundleMenu)
local function ShowRowMenu(button, row)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    if row.bundle then return ShowBundleMenu(button, row) end
    local key = row.key
    local tab = CurrentTab()
    local targets, of, trace, status = SnipeTargets(row)
    local gear = tab.upgrades and true or false -- an Upgrades row: one gear listing (FRV-203)
    -- a pick, also from its steps line; elsewhere what the row is added to Picks as (an Items row: its best use)
    local pick = tab.picks and (row.stepsOf or row) or nil
    local from = not pick and FM.AddPickFrom and FM.AddPickFrom(RowSource(row)) or nil
    MenuUtil.CreateContextMenu(button, function(_, root)
        root:CreateTitle(gear and (row.name or Name(key)) or Name(key))
        local any = false -- an entry since the title: only then a divider before the next group
        local function Add(text, onClick)
            any = true
            return root:CreateButton(text, onClick)
        end
        local function Group()
            if any and root.QueueDivider then root:QueueDivider(true) end
        end
        -- the row's context
        -- at the AH: the buy window looks the listing up and buys it on your click (FRV-204); gear you own (FRV-206,
        -- never a row since FRV-605) has none
        if gear and not row.owned and not row.notListed and FM.ahOpen and FM.UpgradeBuyOpen then
            Add("Buy this listing", function() FM.UpgradeBuyOpen(row) end)
        end
        -- the row's shopping list on the Buy tab (FRV-97, ui/Buy.lua): what a click searches at the AH, as its Selection
        -- list; a pick's with what is still to buy and its max prices
        if not tab.buy and FM.BuyShowSelection then
            local keys = ShoppingList(row)
            local srcTab, src = RowSource(row.stepsOf or row)
            local title = gear and (row.name or Name(key)) or Name(key)
            local show = Add("Show on Buy tab", function()
                local ok, why = FM.BuyShowSelection(title, keys, (srcTab and srcTab.picks) and src or nil)
                if not ok and why == "hidden" then FM.TableHiddenLine("buy") end
            end)
            if not keys[1] then
                Disable(show, "Nothing to buy on the AH", "What it needs comes from a vendor or your bags.")
            elseif FM.TableTabChecked and not FM.TableTabChecked("buy") then
                Disable(show, "The Buy tab is hidden", "Settings > Tabs shows it again.")
            elseif not FM.ahOpen then
                Disable(show, "Open the Auction House", "The Buy tab shows only while the Auction House is open.")
            else
                Tip(show, "Show on Buy tab", "Lists what this row buys at the AH on the Buy tab, with live prices.")
            end
        end
        -- the Ignored list's row of a flip pick you hid (FRV-218): its hidden entry goes and Picks plans again
        if row.hiddenFlip and FM.UnhideFlipPick then
            Add("Show this pick again", function()
                local shown = FM.UnhideFlipPick(key)
                FM.Print(Name(key) .. (shown and ": flip pick shown again, Picks plans with it." or ": it was not hidden any more."))
                FM.PlanPicks()
                FM.RefreshTable()
            end)
        end
        Group()
        -- Picks and the sniper
        -- "Freeze plan" (FRV-404): the pick stays exactly as shown while the others keep updating; on a frozen pick
        -- "Unfreeze plan" gives it back to the plan
        if pick and FM.FreezePick then
            if pick.frozen then
                Tip(Add("Unfreeze plan", function()
                    local ok, why = FM.UnfreezePick(pick.key)
                    if not ok then FM.PrintError("Failed to unfreeze the plan of " .. Name(pick.key) .. ": " .. tostring(why) .. ".") end
                end), "Unfreeze plan", "The pick updates with the plan again (Auto-refresh, Refresh).")
            else
                local freeze = Add("Freeze plan", function()
                    local ok, why = FM.FreezePick(pick.key)
                    if not ok then FM.PrintError("Failed to freeze the plan of " .. Name(pick.key) .. ": " .. tostring(why) .. ".") end
                end)
                if pick.extra then
                    Disable(freeze, "Only a pick in the plan can be frozen", "This pick is out of scope: it is not part of the plan.")
                else
                    Tip(freeze, "Freeze plan", "Keeps this pick exactly as shown: its amount, Invest, Expected and steps. "
                        .. "The other picks keep updating; it still counts in the budget.")
                end
            end
        end
        if pick and FM.SnipeFromTable then
            -- always this one label, white (FRV-405); greyed with a tooltip that says why whenever the click would add
            -- nothing
            local snipe = Add("Add plan to sniper", function()
                if not targets then return end
                -- as of the click (FRV-608): the sniper may have bought, and a new plan come, while the menu was open
                local shown = row
                for _, p in ipairs(FM.trade and FM.trade.picks or {}) do
                    if p.key == pick.key then shown = p end
                end
                local now, nowOf, nowTrace, nowStatus = SnipeTargets(shown)
                if now then
                    SnipeRow(now, nowOf, "add", nowTrace)
                elseif nowStatus == "bought" then
                    NothingLeft(nowOf)
                end
            end)
            local sniped, repriced
            if targets then sniped, repriced = SnipedForPlan(targets, trace) end
            if FM.SniperEnabled and not FM.SniperEnabled() then
                -- the sniper is off (FRV-253): it would refuse the plan
                Disable(snipe, "The sniper is disabled", "Turn it on in the settings: /fm options.")
            elseif status == "bought" then
                -- every AH purchase bought since the plan (FRV-185): nothing to send
                Disable(snipe, "Nothing left to buy", "Its plan's AH purchases were all bought since the plan.")
            elseif status == "auction" then
                -- all it buys at the AH is sold per auction (FRV-192): the sniper would refuse it
                Disable(snipe, "Sold per auction", "Only stackable items (commodities) can be sniped. This one is sold per auction.")
            elseif not targets then
                -- its plan buys nothing at the AH (vendor materials, your bags): nothing to send
                Disable(snipe, "Nothing to buy at the AH", "Its plan buys nothing at the AH: what it needs comes from a vendor or your bags.")
            elseif sniped and not repriced then
                -- the sniper has all this pick still has to buy (FRV-143, FRV-608): the click adds nothing; with other
                -- prices the click sets this plan's, so it stays
                Disable(snipe, "Already added to the sniper",
                    "Every AH purchase of this plan is in the sniper already. Shift+right-click the row to start its counts again.")
            end
        elseif from then
            local frozen = FM.FrozenPickEntry and FM.FrozenPickEntry(key)
            -- a Level up stretch (FRV-539): its crafts' items as the Amount
            local amount = tab.levelUp and FM.LevelUpAmount and FM.LevelUpAmount(row) or nil
            local addPick = Add((FM.IsExcluded(key) or frozen) and "Add item to Picks..." or (GREEN .. "Add item to Picks...|r"),
                function() FM.AddPickOpen(key, from, "pick", amount) end)
            if FM.IsExcluded(key) then
                Disable(addPick, "ignored: Items > Ignored")
            elseif frozen then
                -- its plan is frozen on Picks (FRV-404): it stays as it is until you unfreeze it
                Disable(addPick, "Its plan is frozen on Picks", "Unfreeze it there first: right-click its row > Unfreeze plan.")
            end
            local flip = from == "flip" or from == "vendor"
            local snipe = Add(flip and "Snipe this item..." or "Snipe materials...", function() FM.AddPickOpen(key, from, "snipe") end)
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
        local favorite = FM.IsFavorite(key)
        Add(favorite and "Remove from Favorites" or "Add to Favorites", function()
            FM.SetFavorite(key, not favorite)
            FM.Print(Name(key) .. (favorite and " removed from the favorites." or " added to the favorites."))
            FM.RefreshTable()
        end)
        local ignored = FM.IsExcluded(key)
        Add(ignored and "Stop ignoring this item" or "Ignore this item", function()
            FM.SetExcluded(key, not ignored)
            FM.Print(ignored and (Name(key) .. " is back in the marketplace.")
                or (Name(key) .. " ignored: hidden from the other tabs and the picks. Items > Ignored lists it."))
            FM.PlanPicks() -- picks plan the gold again without it
            FM.RefreshTable()
        end)
        Group()
        -- a Vendor flip or a vendor pick goes to its own vendor; in a place (FRV-99) only to a vendor there
        local own = row.offer
        local place, why
        if gear then
            -- gear from the AH: no vendor or trainer to walk to
        elseif row.placeOf then
            own = row.trackOffer
            if own then place, why = own, "buy" end
        else
            place, why = FM.TrackTarget(key, own)
        end
        if place then
            local who = place.npc or (why == "learn" and "the trainer" or "the vendor")
            local track = Add("Track " .. BLUE .. who .. "|r", function() FM.TrackVendor(key, own) end)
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
        elseif not gear and FM.RecipeOnAH and FM.RecipeOnAH(key) then
            -- a pattern on the AH has no NPC to walk to: say where the recipe comes from instead
            root:CreateTitle("Recipe on AH", INFO_COLOR)
            any = true
        end
        -- a pick you added with "Add item to Picks..." (FRV-381): its dialog with its number and max prices
        local entry = pick and FM.SetPickEntry and FM.SetPickEntry(pick.key) or nil
        if pick and pick.amountSet and entry and entry.added and FM.AddPickOpen then
            local edit = Add("Edit pick...", function() FM.AddPickOpen(pick.key, entry.from or pick.from, "pick") end)
            if pick.frozen then FrozenOff(edit) end
        end
        -- a pick whose amount you set (FRV-188): out of the plan shown and the rest planned again; a later plan may
        -- choose it again by itself (Ignore keeps it out)
        if pick and pick.amountSet and FM.RemoveSetPick then
            local remove = Add("Remove from Picks", function()
                local ok, removeWhy = FM.RemoveSetPick(pick.key)
                if not ok then FM.PrintError("Failed to remove " .. Name(pick.key) .. " from Picks: " .. tostring(removeWhy) .. ".") end
            end)
            if pick.frozen then FrozenOff(remove) end
        end
        -- an AH flip pick (FRV-193), for a flip someone else bought first; it hides this flip only (trade/Picks.lua
        -- FM.HideFlipPick), the item is not ignored
        if pick and pick.kind == "flip" and FM.HideFlipPick then
            local hide = Add("Hide this pick", function()
                local ok, hideWhy = FM.HideFlipPick(pick)
                if not ok then
                    FM.PrintError("Failed to hide the pick of " .. Name(pick.key) .. ": " .. tostring(hideWhy) .. ".")
                    return
                end
                FM.Print(Name(pick.key) .. ": flip pick hidden until its listings change.")
                pick.hiddenNow = true -- BuildRows leaves it out until the new plan is shown
                FM.PlanPicks() -- its gold goes to the next pick, as after Ignore
                FM.RefreshTable()
            end)
            if pick.frozen then FrozenOff(hide) end
        end
        -- a pick whose amount can be set (FRV-194): the plan's number back, as emptying the Amount input and pressing
        -- Enter does
        if pick and pick.amountEdit and FM.SetPickAmount then
            local reset = Add("Reset amount", function()
                local ok, resetWhy = FM.SetPickAmount(pick.key, nil)
                if not ok then FM.PrintError("Failed to reset the amount of " .. Name(pick.key) .. ": " .. tostring(resetWhy) .. ".") end
            end)
            if pick.frozen then
                FrozenOff(reset)
            elseif not pick.amountSet then
                Disable(reset, "It has the plan's number already")
            end
        end
        if FM.ShowPriceGraph then
            Add("Show price history", function() FM.ShowPriceGraph(key) end)
        end
    end)
end

local function OnRowClick(button, mouseButton)
    local row = button.row
    if not row then return end
    -- a Level up stretch without a recipe (FRV-539): Alt+click (its sticky tooltip) and nothing else
    local gap = CurrentTab().levelUp and not row.key
    -- Alt+click: the row's tooltip as a window of its own (FRV-80), on every tab; Shift+Alt+click (FRV-553): its full
    -- tooltip, the window's All on, whatever Settings > Tooltips says (a window of the row already open switches to All)
    if mouseButton ~= "RightButton" and IsAltKeyDown and IsAltKeyDown() then -- guide: row.sticky
        local tab = CurrentTab()
        local full = IsShiftKeyDown and IsShiftKeyDown() and true or false -- guide: row.stickyFull
        if FM.StickyOpen then
            GameTooltip:Hide()
            FM.StickyOpen(RowId(tab, row), tab.id, tab.label, RowLines(tab, row, full), full)
        end
        return
    end
    if gap then return end
    -- Sell (FRV-50): a click selects the row for the post bar (at the AH its price is checked), Shift+click links it,
    -- right-click the menu; no search, no snipe, no recipe. Auctions (FRV-136): the same, a click searches the item.
    -- Buy (FRV-97): the same, a click selects the row for the bar and the listings panel (at the AH it is checked first)
    if CurrentTab().sell or CurrentTab().auctions or CurrentTab().buy then
        if mouseButton == "RightButton" then -- guide: row.menu
            GameTooltip:Hide()
            ShowRowMenu(button, row)
        elseif IsShiftKeyDown and IsShiftKeyDown() then -- guide: row.link
            local link = ItemLink(row.key)
            if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
        elseif CurrentTab().auctions then
            SearchAtAH(row)
        elseif CurrentTab().buy then
            if FM.BuySelect then FM.BuySelect(row) end -- guide: buy.select
        elseif FM.SellSelect then
            FM.SellSelect(row.key)
        end
        return
    end
    -- Ctrl+click: the row's recipe in its profession window, a pick's crafts in the count box (FRV-132, ui/OpenRecipe.lua);
    -- a row without a craft you know says why
    if mouseButton ~= "RightButton" and IsControlKeyDown and IsControlKeyDown() then -- guide: row.recipe, upgrade.tryOn
        -- Upgrades: the item in the Dressing Room (FRV-205), no chat line
        if CurrentTab().upgrades then
            if FM.UpgradeTryOn then FM.UpgradeTryOn(row) end
            return
        end
        if FM.CraftTarget then
            local target, why = FM.CraftTarget(RowSource(row.stepsOf or row))
            if target then
                FM.OpenRecipe(target)
            else
                local key = (row.stepsOf or row).key
                local name = not CurrentTab().farm and type(key) == "string" and Name(key) or nil
                FM.PrintError("Failed to open a recipe" .. (name and (" for " .. name) or "") .. ": " .. tostring(why) .. ".")
            end
        end
        return
    end
    if CurrentTab().farm then
        if IsShiftKeyDown and IsShiftKeyDown() then -- guide: row.link
            local link = ItemLink(row.key)
            if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
        elseif mouseButton ~= "RightButton" then -- guide: farm.waypoint
            FM.FarmWaypoint(row)
        end
        return
    end
    if CurrentTab().upgrades then
        -- a gear listing (FRV-203): never the sniper; at the AH Shift+click finds it and offers it to buy (FRV-204),
        -- away from it links the item with its suffix in the chat
        if mouseButton == "RightButton" then -- guide: row.menu
            GameTooltip:Hide()
            ShowRowMenu(button, row)
        elseif IsShiftKeyDown and IsShiftKeyDown() and row.bundle then -- guide: upgrade.buy, row.link
            -- a set bundle (FRV-289): at the AH the buy window on its first piece still listed (a piece the buy window
            -- bought counts as yours until the next snapshot, so the next click buys the one after it), away from it
            -- every piece's link
            local listings = FM.UpgradeBundleListings(row)
            if FM.ahOpen and FM.UpgradeBuyOpen then
                local nextPiece
                for _, piece in ipairs(listings) do
                    if not nextPiece and not FM.UpgradeGone(piece) then nextPiece = piece end
                end
                if nextPiece then
                    GameTooltip:Hide()
                    FM.UpgradeBuyOpen(nextPiece)
                else
                    FM.Print("Nothing left to buy for " .. (row.name or "this set bundle") .. ": its listings are gone.")
                end
            elseif ChatEdit_InsertLink then
                for _, piece in ipairs(row.pieces) do
                    if type(piece.link) == "string" then ChatEdit_InsertLink(piece.link) end
                end
            end
        elseif IsShiftKeyDown and IsShiftKeyDown() then -- guide: upgrade.buy, row.link
            -- an item of the Gear view not listed (FRV-207): nothing to buy, the link goes to the chat
            if FM.ahOpen and FM.UpgradeBuyOpen and not row.notListed then
                GameTooltip:Hide()
                FM.UpgradeBuyOpen(row)
            elseif type(row.link) == "string" and ChatEdit_InsertLink then
                ChatEdit_InsertLink(row.link)
            end
        else
            SearchAtAH(row)
        end
        return
    end
    local shift = IsShiftKeyDown and IsShiftKeyDown() -- guide: row.snipe, row.link
    -- AH open: Shift+click snipes what the row buys at the AH at the table's prices (a pick: all its AH purchases),
    -- adding to what each item already snipes; Shift+right-click the same with the counts from 0 (FRV-128)
    local targets, of, trace, status
    if shift and FM.ahOpen and FM.SnipeFromTable then
        targets, of, trace, status = SnipeTargets(row, mouseButton == "RightButton" and "restart" or "add") -- guide: row.snipeRestart
    end
    -- a pick with everything bought since the plan (FRV-185): both clicks add nothing and say so
    if status == "bought" then
        NothingLeft(of)
        return
    end
    -- all it buys at the AH is sold per auction (FRV-192): both clicks add nothing and say why
    if status == "auction" then
        FM.Print("Nothing to snipe for " .. Name(of.key) .. ": what it buys at the AH is sold per auction, only stackable"
            .. " items (commodities) can be sniped. Nothing added.")
        return
    end
    if mouseButton == "RightButton" then -- guide: row.snipeRestart, row.menu
        GameTooltip:Hide()
        if targets then
            SnipeRow(targets, of, "restart", trace)
        else
            ShowRowMenu(button, row)
        end
        return
    end
    if shift then
        if targets then
            SnipeRow(targets, of, "add", trace)
            return
        end
        local link = ItemLink(row.key)
        if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
        return
    end
    SearchAtAH(row)
end
FM.TableRowClick = OnRowClick -- for the tests

-- Handed on to the files after this one
T.SearchFavorites, T.OnRowClick = SearchFavorites, OnRowClick

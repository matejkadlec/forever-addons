local _, FM = ...

-- What is on: the marketplace and the sniper, Auto-refresh with its triggers, the buttons and tabs at the Auction House

local type = type
local ipairs = ipairs

---------------------------------------------------------------- the marketplace and the sniper on or off (FRV-253)
-- Two parts that work without each other: "market" (the market table and what it plans: Picks, Upgrades, the Profit
-- tab) and "sniper" (the sniper window and its searches). A part that is off never opens and none of its work runs;
-- the scans, the feed, the logs, the item tooltips and Auctionator's prices go on, and its saved data stays. Both are
-- account-wide settings
FM.PART_KEYS = { market = "marketEnabled", sniper = "sniperEnabled" }
local PART_OFF = { market = "The marketplace is disabled:", sniper = "The sniper is disabled:" }

function FM.PartEnabled(part)
    local key = FM.PART_KEYS[part]
    return key ~= nil and FM.GetSettings()[key] ~= false
end

function FM.MarketEnabled() return FM.PartEnabled("market") end
function FM.SniperEnabled() return FM.PartEnabled("sniper") end

-- "Auto-refresh" (FRV-673, the marketplace's title bar): whether anything but Refresh may start a computation, on every tab
-- that computes (the rule: trade/calc/, "when the marketplace computes"). The saved key is still tablePicksLock ("Lock
-- plan after refresh" until 1.58: true or nil = off), so a saved choice keeps its meaning. On by default since 1.236
-- (FRV-1080); saved data of before in which it is not set stays off (FM.MigrateAutoTriggers)
function FM.AutoRefresh()
    return FM.GetSettings().tablePicksLock == false
end

-- "Auto-refresh triggers" (FRV-721, Settings > General; on Picks until 1.198, FRV-765): what computes by itself while
-- Auto-refresh is on, in the page's order.
-- key = its setting (FM.DEFAULTS says which are ticked by default, FRV-1080), why = the causes it stands for,
-- as FM.RequestPass and FM.DataMoved name them (FM.TIMING_WHY), holds = they change only what you hold, so the plan shown is
-- held and read again (FM.LightPass in trade/calc/Light.lua, FRV-768), next = it in "Waiting for ... or Refresh"; settles = it
-- computes FM.SETTLE_SECONDS after the last change, so often once you have left the Auction House (FRV-950); tabs = it
-- computes Farm and Upgrades; noPlan = it makes no Picks plan. Every cause that starts something by itself belongs to one,
-- but "open" and "tab" (what you open gets its first numbers; tests/foreverfreemarket/triggers_test.lua)
FM.SETTLE_SECONDS = 10 -- seconds without another change before what changed is computed (FM.DataMoved in trade/calc/Triggers.lua)
FM.AUTO_TRIGGERS = {
    { id = "scan", key = "tableAutoScan", label = "Deep scan", next = "a deep scan", why = { "scan" }, tabs = true,
        tip = "A deep scan of the Auction House has finished and is saved." },
    { id = "feed", key = "tableAutoFeed", label = "Data feed import", next = "a data import", why = { "feed" }, tabs = true,
        tip = "Newer AH data came in from the data feed." },
    { id = "mail", key = "tableAutoMail", label = "Mailbox opened or mail collected", next = "your mail", why = { "mail" }, holds = true, settles = true,
        tip = "The mailbox shows new AH mail, or you took items or gold out of it." },
    { id = "login", key = "tableAutoLogin", label = "Game reload or login", next = "the next login", why = { "login" },
        tip = "A few seconds after login or /reload, in the background. The plan saved at logout stays while nothing changed since." },
    { id = "inputs", key = "tableAutoInputs", label = "Filters changed", next = "a changed filter", why = { "inputs" }, tabs = true,
        tip = "You changed a filter or another input of a tab; about 2 seconds after the last change it is computed again:\n- Picks: Invest, Profit, the number of picks, the formula, its filters\n- Craft, Flip, Learn, Items: their filters (they hide and show rows at once either way)\n- Level up: target skill, vendor only, mode\n- Farm: mob level, elites, dungeons, nodes, session\n- Upgrades: level range, Set, Pawn's scales\n- Every tab: the profession and character dropdowns, Rarities, an ignored item, a setting the numbers are made with" },
    { id = "buy", key = "tableAutoBuy", label = "Purchases", next = "a purchase", why = { "buy" }, holds = true, settles = true,
        tip = "You bought something at the Auction House, by hand or with the sniper." },
    { id = "craft", key = "tableAutoCraft", label = "Crafts", next = "a craft", why = { "craft" }, holds = true, settles = true,
        tip = "You crafted something." },
    { id = "auctions", key = "tableAutoAuctions", label = "Your auctions", next = "a change of your auctions", why = { "post", "cancel", "sale" }, settles = true,
        tip = "You posted or cancelled an auction, or one sold or ended. The list of your auctions is also read when you open the Auction House." },
    { id = "stock", key = "tableAutoStock", label = "Bags and bank", next = "a change of your bags", why = { "stock" }, holds = true, settles = true,
        tip = "Units of an item the marketplace counts came into your bags or bank or left them, whatever the reason: looted, crafted, posted, bought from a vendor, traded. Or your gold changed on its own: a vendor sale, a repair, a quest reward, a trade. Gold the Auction House takes for a purchase, a post or a cancel is none of it, also when it leaves you after you closed the window. Mail has its own." },
    { id = "recipes", key = "tableAutoRecipes", label = "Recipes, skills and characters",
        next = "a change of your recipes", why = { "recipes", "skill", "spec", "reputation", "legacy", "forget" }, settles = true,
        tip = "You learned a recipe or a specialization, your skill, a reputation or a Legacy perk changed, or you removed a character from the data. A layer change can count as one when the game reads your recipes again." },
    { id = "character", key = "tableAutoCharacter", label = "Level, gear and farming", why = { "level", "gear", "farm" }, tabs = true, noPlan = true,
        tip = "Farm, Upgrades and Level up alone, while you look at them; the Picks plan stays.\n- Upgrades: your level went up, you put on other gear, or gear came into your bags or bank or left them\n- Farm: your level went up, you gathered a herb or a vein, finished a dungeon run, or killed something (at most every 10 minutes)\n- Level up: your level went up\nUnticked: Refresh on that tab." },
    { id = "late", key = "tableAutoLate", label = "Data loaded late", why = { "late", "questie" }, settles = true, tabs = true, noPlan = true,
        tip = "Data the numbers need was there only after they were made, mostly in the first minutes after a login: they are computed once more with it. The Picks plan stays.\n- Every tab: an item's data from the game (its vendor price, level or rarity)\n- Farm: Questie's mobs and drops" },
}

-- The triggers this player can have, in their order: the data feed's only while its AddOn is installed (FRV-901,
-- FM.FeedInstalled). What lists, names or counts them for the player reads this one; the saved choice stays either way
function FM.ShownAutoTriggers()
    local list = {}
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do
        if trigger.id ~= "feed" or FM.FeedInstalled() then list[#list + 1] = trigger end
    end
    return list
end

-- Whether a cause (FM.AUTO_TRIGGERS) makes a new plan now: Auto-refresh is on and its trigger ticked
function FM.AutoTrigger(why)
    if not FM.AutoRefresh() then return false end
    for _, trigger in ipairs(FM.AUTO_TRIGGERS) do
        for _, word in ipairs(trigger.why) do
            if word == why then return FM.GetSettings()[trigger.key] == true end
        end
    end
    return false
end

-- The cause of the newest AH data (FM.TIMING_WHY): "feed" or "scan". Farm and Upgrades follow it with that trigger ticked
function FM.DataCause()
    local r = FM.R()
    return type(r) == "table" and type(r.last) == "table" and r.last.source == "api" and "feed" or "scan"
end

-- Whether data loaded late (an item's, Questie's) may compute Farm or Upgrades once more. With Auto-refresh off it does: it ends
-- what you asked for by opening the tab or by Refresh
function FM.LateDataOn()
    return not FM.AutoRefresh() or FM.AutoTrigger("late")
end

-- The ticked ones that make a Picks plan, by name, for tooltips: "Deep scan, Purchases"; "nothing". tabs: those that
-- compute Farm and Upgrades
function FM.AutoTriggersText(tabs)
    local names = {}
    for _, trigger in ipairs(FM.ShownAutoTriggers()) do
        local meant = not trigger.noPlan
        if tabs then meant = trigger.tabs == true end
        if meant and FM.GetSettings()[trigger.key] == true then names[#names + 1] = trigger.label end
    end
    return names[1] and table.concat(names, ", ") or "nothing"
end

-- Whether one of the "FFM:" buttons shows on Blizzard's AH window (FRV-596): "table", "scan" or "snipe". Never that of a
-- part that is off; the scans belong to neither part
function FM.AHButtonShown(name)
    if FM.GetSettings().ahButtons == false then return false end
    if name == "table" then return FM.MarketEnabled() end
    if name == "snipe" then return FM.SniperEnabled() end
    return true
end

-- "Use Auctionator tabs on the auction house" (FRV-807, Settings > Tabs, off by default); without Auctionator it is off
function FM.UseAuctionatorTabs()
    return FM.GetSettings().useAuctionatorTabs == true and FM.AuctionatorInstalled ~= nil and FM.AuctionatorInstalled()
end

-- Whether a tab of the Auction House group can be used at the AH: the marketplace on, the tab checked in Settings > Tabs
-- and Auctionator's tabs not used in place of ours
function FM.AHTabOn(id)
    if FM.MarketEnabled and not FM.MarketEnabled() or FM.UseAuctionatorTabs() then return false end
    return not FM.TableTabChecked or FM.TableTabChecked(id)
end

-- The tab of ours the Auction House window opens on (FRV-809, Settings > General), nil for Blizzard's Buy: the choice, or
-- because the chosen tab does not show now
function FM.AHOpensOn()
    local id = FM.GetSettings().ahOpensOn
    if type(id) ~= "string" or id == "blizzard" or not FM.AHTabOn(id) then return nil end
    return id
end

-- Whether a bag item right-clicked at the AH goes into Selling (FRV-1239, Settings > General), else Blizzard's Sell page
-- keeps it: the choice, or because Selling does not show now
function FM.AHRightClickSells()
    return FM.GetSettings().ahRightClick ~= "blizzard" and FM.AHTabOn("sell")
end

-- Whether the Buying tab is there: a click on a row opens it at the AH (ui/table/Actions.lua), without it Auctionator or
-- Blizzard's own Auction House window searches the same (FM.SearchAtAH, ui/AHButton.lua; FRV-738, FRV-807)
function FM.BuyTabOn()
    return FM.AHTabOn("buy")
end

-- Whether the marketplace shows its data somewhere: its window or a page of the Auction House window (ui/ah/Host.lua)
function FM.TableAnyShown()
    return FM.TableShown ~= nil and FM.TableShown() or FM.AHPageShown ~= nil and FM.AHPageShown() ~= nil
end

-- A key binding's key as it is bound now ("U", "Shift-U"), nil when it has none: the help page, the tour and the
-- settings' tooltips name it
function FM.BoundKey(binding)
    local key = GetBindingKey and GetBindingKey(binding)
    if type(key) ~= "string" or key == "" then return nil end
    return (GetBindingText and GetBindingText(key)) or key
end

-- "Every sniped item needs max units" (FRV-506, Settings > Sniper, on by default): an item without a number buys nothing
function FM.SnipeUnitsRequired()
    return FM.GetSettings().snipeRequireUnits ~= false
end

-- "After adding an item without a plan to the sniper" (FRV-506), the choice in use: "dialog" (the Amount dialog, the
-- default), "focus" (added, the sniper window opens with its max units focused) or "none" (added without a number;
-- only with the requirement off, else the dialog)
FM.SNIPE_NO_PLAN = { "dialog", "focus", "none" }
function FM.SnipeNoPlanMode()
    local mode = FM.GetSettings().snipeNoPlan
    if mode == "focus" or (mode == "none" and not FM.SnipeUnitsRequired()) then return mode end
    return "dialog"
end

-- The one line every way into a part that is off says ("The marketplace is disabled: /ffm options")
function FM.PrintPartOff(part)
    FM.Print(PART_OFF[part] or "Disabled:", FM.SLASH_COMMAND .. " options")
end

-- A part on or off, at once (no reload): off closes its window (FM.CloseTable, FM.HideSnipe); on, the table computes
-- when it opens next. The settings page follows. Returns true when it changed
function FM.SetPartEnabled(part, on)
    local key = FM.PART_KEYS[part]
    if not key then return false end
    on = on and true or false
    if FM.PartEnabled(part) == on then return false end
    FM.GetSettings()[key] = on
    if not on then
        if part == "market" and FM.CloseTable then FM.CloseTable() end
        if part == "sniper" and FM.HideSnipe then FM.HideSnipe() end
    end
    FM.ViewChanged()
    if FM.UpdateAHButton then FM.UpdateAHButton() end -- its button on the AH window comes or goes (FRV-596)
    if FM.AHTabsFollow then FM.AHTabsFollow() end -- and its tabs there (FRV-806)
    if FM.RecipeLineUpdate then FM.RecipeLineUpdate() end -- and its lines in the profession window (FRV-499)
    if part == "market" and FM.ShareFollow then FM.ShareFollow() end -- the shared channel is left, or joined with a yes (FRV-819, FRV-1171)
    if FM.RefreshSettingsPanel then FM.RefreshSettingsPanel() end
    return true
end

local _, FM = ...

-- The ten tabs of the settings page: what each one holds (BUILD.<name>, in the order of TAB_NAMES)
-- (what the files of ui/settings/ share: its first one, Texts.lua)

local CreateFrame = CreateFrame
local string_format = string.format
local math_floor = math.floor
local ipairs = ipairs

local SP = FM.SettingsParts
local REPORT_URL, AUTHOR_LINE, CONTENT_W, GROUP_X = SP.REPORT_URL, SP.AUTHOR_LINE, SP.CONTENT_W, SP.GROUP_X
local CHECK_ROW, CHILD_INDENT, COL2_X, CONTROL_X = SP.CHECK_ROW, SP.CHILD_INDENT, SP.COL2_X, SP.CONTROL_X
local keyTexts, dependents, pageKeys, sectionChecks = SP.keyTexts, SP.dependents, SP.pageKeys, SP.sectionChecks
local PART_TIPS, AuctionatorTip, DropTablesTip = SP.PART_TIPS, SP.AuctionatorTip, SP.DropTablesTip
local AutoScanTip, AutoChatTip, PRIORITY_NOTE = SP.AutoScanTip, SP.AutoChatTip, SP.PRIORITY_NOTE
local RESET_PLACES_TIP, SELL_LENGTH_CHOICES = SP.RESET_PLACES_TIP, SP.SELL_LENGTH_CHOICES
local SELL_LENGTH_TIP, SELL_BID_TIP, SELL_CHECK_TIP, AH_OPEN_CHOICES = SP.SELL_LENGTH_TIP, SP.SELL_BID_TIP, SP.SELL_CHECK_TIP, SP.AH_OPEN_CHOICES
local AHOpenBlocked, AHOpenTip, DATE_CHOICES, DATE_TIP = SP.AHOpenBlocked, SP.AHOpenTip, SP.DATE_CHOICES, SP.DATE_TIP
local AH_RIGHT_CHOICES, AHRightTip = SP.AH_RIGHT_CHOICES, SP.AHRightTip
local DISENCHANT_CHOICES, DISENCHANT_TIP = SP.DISENCHANT_CHOICES, SP.DISENCHANT_TIP
local REQUIRE_UNITS_TIP, NO_PLAN_NOTE = SP.REQUIRE_UNITS_TIP, SP.NO_PLAN_NOTE
local WATCH_CHANNELS_NOTE, AuctionatorTabsTip = SP.WATCH_CHANNELS_NOTE, SP.AuctionatorTabsTip
local TAB_SIZE_TIP, TAB_FONT_TIP = SP.TAB_SIZE_TIP, SP.TAB_FONT_TIP
local Refresh, CheckTip, Group, EndGroup, Check = SP.Refresh, SP.CheckTip, SP.Group, SP.EndGroup, SP.Check
local TabCheck, BoxRow, ScaleBox, SliderRow = SP.TabCheck, SP.BoxRow, SP.ScaleBox, SP.SliderRow
local DropdownRow, TabSizeRow, NoPlanRow, Button = SP.DropdownRow, SP.TabSizeRow, SP.NoPlanRow, SP.Button
local Text, SoundPicker, SniperSoundRows = SP.Text, SP.SoundPicker, SP.SniperSoundRows
local MinProfitRows, ThresholdRows = SP.MinProfitRows, SP.ThresholdRows
local Keybinds, AHKeyRow, Index = SP.Keybinds, SP.AHKeyRow, SP.Index

---------------------------------------------------------------- the tabs

-- Every tab with its groups: first what the AddOn does, then how it looks (Tabs, Tooltips), About last (FRV-587; the
-- tabs are FRV-255's). Learn and Upgrades (FRV-1341) hold choices of those tabs of the marketplace, the same settings as in
-- the window; Watchlist is a tab of its own (nine controls that would make the Marketplace tab scroll); Tabs (FRV-330) shows
-- or hides the marketplace's tabs, Tooltips (FRV-546) chooses what their row tooltips show. The row of tabs scrolls where
-- they do not fit (Panel.lua). Inner numbers of a rule stand in the tab's last group, Advanced
local TAB_NAMES = { "General", "Marketplace", "Picks", "Learn", "Upgrades", "Sniper", "Watchlist", "Tabs", "Tooltips", "About" }

-- "key: U" right of a button of the page: the key bound to it now; Refresh fills it
local function KeyText(g, button, binding)
    local text = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    text:SetPoint("LEFT", button, "RIGHT", 8, 0)
    keyTexts[#keyTexts + 1] = { text = text, binding = binding }
end

local BUILD = {}

function BUILD.General(tab)
    local g = Group(tab, "Marketplace and sniper")
    Check(g, { part = "market", label = "Enable marketplace", tip = PART_TIPS.market })
    Check(g, { part = "sniper", label = "Enable sniper", tip = PART_TIPS.sniper }, 2)
    KeyText(g, Button(g, "Open marketplace", 160, function() FM.OpenTable() end, nil, "market"), "FOREVERMARKET_TABLE")
    KeyText(g, Button(g, "Open sniper", 130, function() FM.ShowSnipe() end, COL2_X + 4, "sniper"), "FOREVERMARKET_SNIPE")
    g.y = g.y - 32
    Text(g, "Change the keys in Options > Keybindings > Jim's Forever AddOns.", "GameFontDisableSmall")
    EndGroup(g)

    -- what happens by itself at the AH (FRV-596: all but the two scans)
    g = Group(tab, "At the Auction House")
    Check(g, { key = "autoDeepScan", label = "Deep scan when the AH opens", tip = AutoScanTip })
    -- scan/DeepScan.lua scans again only while both are on (FRV-251)
    Check(g, { key = "rescanWhileOpen", parent = "autoDeepScan", label = "Repeat every 15 min while it stays open",
        tip = "Deep scan again every 15 minutes while the Auction House stays open. Works only with Deep scan when the AH opens: greyed while it is off, its own choice kept." })
    Check(g, { key = "undercutOnOpen", label = "Undercut scan when the AH opens",
        tip = "On (the default): each time you open the Auction House, every item you have auctions of is searched once, so Cancelling knows who undercut you; its cancel buttons stay grey until that is through. Off: only the Undercut scan button of Cancelling does it." })
    Check(g, { key = "flipCheck", part = "market", label = "Check the plan's flips at the AH",
        tip = "On (the default): while the marketplace is open at the Auction House, the first 6 flips of your plan are searched every 2 minutes, so a flip that is gone leaves the plan. Off: they are judged by the last scan and the searches you make." })
    Check(g, { key = "ahButtons", label = "Show the FFM: buttons on the Auction House window",
        tip = "FFM: table, FFM: scan and FFM: snipe in the title bar of the Auction House window (default on). The marketplace or the sniper switched off has no button either way." })
    Check(g, { key = "openWithAH", part = "market", label = "Open the marketplace when the AH opens",
        tip = "Off (the default): the marketplace opens only when you open it. On: it opens by itself once each time you open the Auction House; close it and it stays closed until the next time." })
    Check(g, { key = "closeWithAH", part = "market", parent = "openWithAH", label = "Close it with the AH",
        tip = "On: the marketplace closes with the Auction House when it had opened by itself; one you opened stays. Off (the default): it stays open. Greyed while Open the marketplace when the AH opens is off, its own choice kept." })
    DropdownRow(g, { key = "ahOpensOn", choices = AH_OPEN_CHOICES, label = "Open the Auction House on", tip = AHOpenTip,
        part = "market", needs = function() return not FM.UseAuctionatorTabs() end, blocked = AHOpenBlocked })
    DropdownRow(g, { key = "ahRightClick", choices = AH_RIGHT_CHOICES, width = 220, label = "Right-click an item while the AH is open",
        tip = AHRightTip, part = "market", needs = function() return not FM.UseAuctionatorTabs() end, blocked = AHOpenBlocked })
    EndGroup(g)

    -- what computes by itself (FRV-721; on the Picks tab until 1.198, FRV-765): Auto-refresh, the title bar's checkbox once
    -- more, and its triggers for every tab, greyed while it is off (FM.ShownAutoTriggers)
    local HOLDS_TIP = "\nThe plan shown on Picks stays; its steps, its gold and what it brings are read again from what you have now. A new plan comes when a pick can't keep its number, the gold no longer fits or has room for another pick, or something new is worth selling or making."
    -- why it can look as if closing the Auction House computed (FRV-950)
    local SETTLE_TIP = string_format("\nComputing starts about %d seconds after the last change of any kind, at the latest 2 minutes after the first: after a visit to the Auction House or the mailbox it can start when you have just left.", FM.SETTLE_SECONDS)
    g = Group(tab, "Auto-refresh triggers")
    Check(g, { key = "tablePicksLock", inverted = true, part = "market", label = "Auto-refresh",
        tip = "The checkbox above Refresh in the marketplace, for all of its tabs. On (the default): what you tick below makes a new Picks plan and computes the tabs, as the Refresh button does; everything else waits for Refresh. Off: only the Refresh button does it, nothing else." })
    for i, trigger in ipairs(FM.ShownAutoTriggers()) do
        Check(g, { key = trigger.key, part = "market", needs = FM.AutoRefresh, indent = CHILD_INDENT, label = trigger.label,
            tip = trigger.tip .. (trigger.settles and SETTLE_TIP or "") .. (trigger.holds and HOLDS_TIP or "") .. (FM.DEFAULTS[trigger.key] and "\nTicked by default." or "") },
            i % 2 == 0 and 2 or nil)
    end
    EndGroup(g)

    Keybinds(tab)

    g = Group(tab, "Windows")
    ScaleBox(g, DropdownRow(g, { key = "windowMarket", kind = "priority", label = "Marketplace window priority", part = "market" }),
        { key = "scaleMarket", title = "Marketplace window scale", part = "market" })
    ScaleBox(g, DropdownRow(g, { key = "windowSniper", kind = "priority", label = "Sniper window priority", part = "sniper" }),
        { key = "scaleSniper", title = "Sniper window scale", part = "sniper" })
    Text(g, PRIORITY_NOTE, "GameFontDisableSmall", CONTROL_X)
    Button(g, "Reset window positions", 180, function() FM.WindowPlacesReset() end, nil, nil, RESET_PLACES_TIP)
    g.y = g.y - 30
    EndGroup(g)

    g = Group(tab, "Display")
    DropdownRow(g, { key = "dateFormat", choices = DATE_CHOICES, label = "Date format", tip = DATE_TIP })
    EndGroup(g)

    g = Group(tab, "Chat")
    Check(g, { key = "chatSummary", label = "Chat lines for automatic scans", tip = AutoChatTip })
    Check(g, { key = "chatLogin", label = "Chat line at login with the keys",
        tip = "The line at every login and /reload that names the keys of the marketplace and the sniper (default on). Off: no line, but a key this AddOn takes from another action is always named." })
    -- /ffm perf on and off set the same (FRV-637)
    Check(g, { key = "timingChat", label = "Chat line after each computing",
        tip = "One line with how long the marketplace's computing took after each pass, and one after each gear scoring of Upgrades: for reports of a slow window (default off; the same as " .. FM.SLASH_COMMAND .. " perf on). " .. FM.SLASH_COMMAND .. " perf prints the last ones step by step." })
    EndGroup(g)

    -- the answer to the question of the first login (FRV-1171, share/Consent.lua), with its text
    g = Group(tab, "Shared market data")
    Check(g, { name = "share", label = FM.GUIDE.shareAsk.setting, tip = FM.ShareAskText, answer = {
        Get = function() return FM.ShareAnswer ~= nil and FM.ShareAnswer() == "yes" end,
        Set = function(on) FM.SetShareAnswer(on) end,
    } })
    EndGroup(g)

    g = Group(tab, "Integrations")
    -- the label of FRV-251; the old one is the tooltip
    Check(g, { key = "feedAuctionator", label = "Feed Auctionator from Forever Free Market", tip = AuctionatorTip,
        needs = FM.AuctionatorInstalled })
    EndGroup(g)
end

function BUILD.Marketplace(tab)
    local g = Group(tab, "Marketplace and Auction House")
    Check(g, { key = "tableNoOutliers", part = "market", label = "Hide outlier rows (Craft, Flip)",
        tip = "Hides rows whose PPG (profit per 1g invested) is far off the rest of their tab, and vendor items listed at 10 times their price or more (default on)." })
    DropdownRow(g, { key = "tableSellLength", choices = SELL_LENGTH_CHOICES, label = "Selling tab length", tip = SELL_LENGTH_TIP,
        part = "market" })
    Check(g, { key = "tableSellBid", part = "market", label = "Starting bid on the Selling tab", tip = SELL_BID_TIP })
    Check(g, { key = "tableSellCheck", part = "market", label = "Check price before selling at a loss", tip = SELL_CHECK_TIP })
    Check(g, { key = "recipeLine", part = "market", label = "Show cost and profit in the profession window",
        tip = "On (the default): for the recipe selected in your profession window, To Craft and Profit under its reagents, the numbers of its row on the Craft tab (hover them for its tooltip), in place of Auctionator's two lines. Off: none, and Auctionator's lines are back." })
    AHKeyRow(g)
    EndGroup(g)

    -- FRV-559 (one amount for both, Min. profit per item, until 1.154): each tab's minimum profit per item
    g = Group(tab, "Rows")
    MinProfitRows(g, "tableMinCraft", "Min. Craft profit when \"Profitable\" is checked", "Min. Craft profit")
    MinProfitRows(g, "tableMinFlip", "Min. Flip profit", "Min. Flip profit")
    EndGroup(g)

    g = Group(tab, "Farm")
    Check(g, { key = "farmDropTables", part = "market", label = "Use Forever Drop Tables Data", tip = DropTablesTip,
        needs = FM.FarmPlayersInstalled })
    EndGroup(g)

    -- FRV-11: what your other characters hold, in the tooltips ("Also on") and in Picks; FRV-12: their professions on
    -- Craft, Learn and Picks; never greyed (the item tooltip shows it with the marketplace off too)
    g = Group(tab, "Characters")
    Check(g, { key = "stockOtherChars", replan = true, label = "Count my other characters",
        tip = "On (the default): what your other characters of this realm and faction hold shows as \"Also on\" in the tooltips, and their professions count on Craft, Learn and Picks. Off: only the character you are logged in with." })
    EndGroup(g)

    -- these two feed the item tooltips' cost too: never greyed
    g = Group(tab, "Advanced")
    SliderRow(g, { key = "tableMatRefHours", label = "Material price: average of the last", suffix = "hours", x = 250 })
    SliderRow(g, { key = "tableTimePct", label = "Buy a material you could craft: up to", suffix = "% dearer per second saved",
        x = 250 })
    EndGroup(g)
end

-- A tab's tooltip: what it is for and, where it shows nothing without something, what it needs (Farm: Questie, Upgrades: Pawn)
local function TabTip(t)
    if not FM.GUIDE.tabs[t.id] then return "The " .. t.label .. " tab." end
    local needs = FM.GUIDE.tabs[t.id].needs
    return FM.GUIDE.tabs[t.id].text .. (needs and ("\nNeeds " .. needs .. ".") or "")
end

-- One group per group of tabs (ui/table/Tabs.lua, FRV-329; Auction House: the tabs of its window), its header in the group's color: a checkbox
-- for the whole group, its tabs side by side under it; every tab on by default. The saved table is tableTabs (the
-- Settings scope covers it); Defaults turns every tab on again. Under them Tab buttons: the tabs' size and font
-- (FRV-332, the Settings scope covers them too; Defaults: Medium and Medium)
function BUILD.Tabs(tab)
    pageKeys.tableTabs = tab.name
    for _, group in ipairs(FM.TableTabGroups and FM.TableGroupTabs and FM.TableTabGroups(true) or {}) do
        local g = Group(tab, group.name)
        local c = group.color
        if c and g.header.SetTextColor then g.header:SetTextColor(c[1], c[2], c[3]) end
        local list = FM.TableGroupTabs(group.id)
        local names, ah = {}, false
        for _, t in ipairs(list) do
            names[#names + 1] = t.label
            ah = ah or t.ahPage == true
        end
        TabCheck(g, { group = group.id, label = "All " .. group.name .. " tabs", ah = ah,
            tip = "Shows or hides every tab of the " .. group.name .. " group: " .. table.concat(names, ", ") .. "." })
        for i, t in ipairs(list) do
            TabCheck(g, { tab = t.id, label = t.label, tip = TabTip(t), ah = t.ahPage }, i)
        end
        g.y = g.y - CHECK_ROW
        -- Auctionator's tabs in the Auction House window in place of this group's (FRV-807)
        if ah then
            Check(g, { key = "useAuctionatorTabs", label = "Use Auctionator tabs on the auction house", tip = AuctionatorTabsTip,
                needs = FM.AuctionatorInstalled })
        end
        EndGroup(g)
    end

    local g = Group(tab, "Tab buttons")
    TabSizeRow(g, { key = "tableTabSize", label = "Tab size", tip = TAB_SIZE_TIP })
    TabSizeRow(g, { key = "tableTabFont", label = "Font size", tip = TAB_FONT_TIP })
    EndGroup(g)
end

-- Tooltips (FRV-546): the row tooltips' sections, columns of the tab's own
local TIP_NAME_X = 10 + CHILD_INDENT -- a tab's name, indented under "Enable row tooltips"
local TIP_SECTION_X = 110            -- its sections' first column
local TIP_SECTION_W = 160            -- three columns of sections
local TIP_GROUP_NAMES = { market = "Market", ah = "Auction House", character = "Character", overview = "Overview" }

-- A section's checkbox (FRV-546): checked as the section shows on its tab (your choice, else its default); a click saves
-- it at once and the open row tooltips and sticky windows follow; greyed while "Enable row tooltips" is off, keeping
-- its choice
local function SectionCheck(g, t, s, x, y)
    local checkbox = CreateFrame("CheckButton", "ForeverMarketSettings_Tip_" .. t.id .. "_" .. s.id, g.box, "UICheckButtonTemplate")
    checkbox:SetSize(26, 26)
    checkbox:SetPoint("TOPLEFT", g.box, "TOPLEFT", x, y)
    checkbox.Text:SetFontObject("GameFontHighlight")
    checkbox.Text:SetText(s.label)
    checkbox.tipTab, checkbox.tipSection = t.id, s.id
    checkbox:SetScript("OnClick", function(self)
        FM.SetRowTipSection(self.tipTab, self.tipSection, self:GetChecked() and true or false)
        FM.ViewChanged()
        if FM.RefreshTable then FM.RefreshTable() end -- the sticky windows follow
        Refresh()
    end)
    CheckTip(checkbox, t.label .. ": " .. s.label, s.tip)
    Index(g, { label = s.label, title = t.label .. ": " .. s.label, tip = s.tip, controls = { checkbox }, x = x, y = y })
    dependents[#dependents + 1] = { controls = { checkbox }, part = "market", parent = "rowTips", checkbox = true }
    sectionChecks[#sectionChecks + 1] = checkbox
    return checkbox
end

-- Tooltips (FRV-546): "Enable row tooltips" with its three options under it and "Show full tooltip while holding
-- Shift" (FRV-553); one group per group of the marketplace's tab strip, its header in the group's color (as Tabs), a
-- row per tab: its name and its sections side by side in three columns, in the tooltip's order (ui/RowTips.lua FM.ROW_TIP_TABS); a tab without sections says why. Under them the two
-- tooltip options that were on General and Marketplace until 1.150, with their keys. The sections are rowTipSections
-- (only what you changed); Defaults clears it
function BUILD.Tooltips(tab)
    local g = Group(tab, "Row tooltips")
    Check(g, { key = "rowTips", part = "market", label = "Enable row tooltips",
        tip = "On (the default): a row of the marketplace shows its tooltip on hover, with the sections ticked below. Off: no row tooltip on any tab; the click Make tooltip sticky (General > Keybinds) still opens one as a window. The choices below are kept." })
    Check(g, { key = "rowTipMaterialNotes", part = "market", parent = "rowTips", label = "Extended Materials tooltip",
        tip = "On (the default): the grey notes under a material line (its 8h average price, how much dearer the other way is, a vendor's price and the three nearest vendors). Off: only the red notes, the ones that explain why the dearer way is taken and the nearest vendor." })
    Check(g, { key = "rowTipResultMore", part = "market", parent = "rowTips", label = "Extended Result tooltip",
        tip = "Off (the default): Result per craft shows the cost, what it brings after the AH's 5% cut, the profit and the PPD. On: also the PPG, the craft time, the Max mat buy, the Min. price and today's break-even." }, 2)
    Check(g, { key = "rowTipHints", part = "market", parent = "rowTips", label = "Click hints",
        tip = "On (the default): a row tooltip ends in the blue line \"Hold Shift to show details\"; while you hold Shift, blue lines name what each click does. Off: no such line, and Shift lists the clicks only with \"Show full tooltip while holding Shift\" on." })
    -- FRV-553: not under the master (with it off, Shift is the only way to a row tooltip); clickable only while a switch
    -- above shortens a row tooltip (FM.RowTipShortened), else greyed with its choice kept
    Check(g, { key = "rowTipShiftFull", part = "market", label = "Show full tooltip while holding Shift",
        needs = function() return FM.RowTipShortened == nil or FM.RowTipShortened() end,
        tip = "On (the default): while you hold Shift on a row, its tooltip shows every section, both Extended parts and what each click does. Off: Shift adds only what each click does, with Click hints on. Greyed while nothing here shortens a row tooltip. Make full tooltip sticky (General > Keybinds) opens it as a window either way." })
    local note = Text(g, "A tab with every section unticked shows no tooltip.", "GameFontHighlightSmall", TIP_NAME_X + 6)
    dependents[#dependents + 1] = { controls = {}, texts = { note }, part = "market", parent = "rowTips" }
    EndGroup(g)

    pageKeys.rowTipSections = tab.name
    local groups = {}
    for _, group in ipairs(FM.TableTabGroups and FM.TableTabGroups(true) or {}) do groups[group.id] = group end
    local last, box
    for _, t in ipairs(FM.ROW_TIP_TABS or {}) do
        if t.group ~= last then
            if box then EndGroup(box) end
            last = t.group
            local group = groups[t.group]
            box = Group(tab, group and group.name or TIP_GROUP_NAMES[t.group] or t.group)
            local c = group and group.color
            if c and box.header.SetTextColor then box.header:SetTextColor(c[1], c[2], c[3]) end
        end
        local name = box.box:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        name:SetPoint("TOPLEFT", box.box, "TOPLEFT", TIP_NAME_X, box.y - 6)
        name:SetText(t.label)
        local texts = { name }
        box.sub = t.label
        if t.sections then
            for i, s in ipairs(t.sections) do
                SectionCheck(box, t, s, TIP_SECTION_X + ((i - 1) % 3) * TIP_SECTION_W, box.y - math_floor((i - 1) / 3) * CHECK_ROW)
            end
            box.y = box.y - math_floor((#t.sections + 2) / 3) * CHECK_ROW
        else
            local note = box.box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
            note:SetPoint("TOPLEFT", box.box, "TOPLEFT", TIP_SECTION_X + 4, box.y - 7)
            note:SetWidth(CONTENT_W - 2 * GROUP_X - TIP_SECTION_X - 18)
            note:SetJustifyH("LEFT")
            note:SetText(t.note or "")
            texts[2] = note
            box.y = box.y - CHECK_ROW
        end
        dependents[#dependents + 1] = { controls = {}, texts = texts, part = "market", parent = "rowTips" }
        -- the lists of Items, under the last tab of the Overview group
        if t.id == "watch" and FM.ROW_TIP_LISTS_NOTE then
            local lists = Text(box, FM.ROW_TIP_LISTS_NOTE, "GameFontHighlightSmall", TIP_NAME_X + 6)
            dependents[#dependents + 1] = { controls = {}, texts = { lists }, part = "market", parent = "rowTips" }
        end
    end
    if box then EndGroup(box) end

    g = Group(tab, "Other tooltips")
    Check(g, { key = "tooltip", label = "Show Forever Free Market's lines on item tooltips",
        tip = "The AH price, what the item cost you, what to sell it for, \"Also on\", what disenchanting gives and a herb seed's best use on item tooltips (default on)." })
    Check(g, { key = "disenchantTooltip", parent = "tooltip", label = "Show disenchant value",
        tip = "Off (the default): green, blue and epic weapons and armor show what disenchanting gives only on a character with Enchanting. On: on every character." })
    -- FRV-1299: for the line on an enchanter too, so not under the checkbox above but under the same master
    DropdownRow(g, { key = "disenchantMode", choices = DISENCHANT_CHOICES, label = "Disenchanting", indent = CHILD_INDENT,
        tip = DISENCHANT_TIP, needs = function() return FM.GetSettings().tooltip == true end })
    Check(g, { key = "disenchantDrops", parent = "tooltip", label = "Show what it can give",
        tip = "On (the default): under Disenchant a line for each material with its chance, its count and what one brings when you sell it. Off: these lines show only while Shift is held." })
    -- FRV-155, FRV-186, FRV-937: on (the default) = the tooltips of the table's buttons, tabs, inputs, dropdowns and
    -- checkboxes only while Shift is held (rows, headers and the texts with numbers show theirs on hover either way);
    -- off = all of them on plain hover (a saved choice stays)
    Check(g, { key = "tableShiftTips", part = "market", label = "Tooltips only while Shift is held",
        tip = "On (the default): the buttons, tabs, inputs, dropdowns and checkboxes of the marketplace and of its tabs in the Auction House show their tooltips only while Shift is held; rows and column headers show theirs on hover either way. Off: all of them on hover." })
    EndGroup(g)
end

local LOGIC_W = 200 -- "At least one must apply" and "The smaller budget" in full
function BUILD.Picks(tab)
    local g = Group(tab, "Budget")
    -- Picks (FRV-95, FRV-250): the budget row's % up to 999 and any amount set by hand, the plan sized as if you had that
    -- gold; off, the % stays 1 to 100 and an amount over your gold is capped there
    Check(g, { key = "tablePicksOverGold", part = "market", replan = true, label = "Allow a budget over your gold (up to 999%)",
        tip = "Off (the default): Invest's % in the Picks row is 1 to 100 and an amount over your gold is capped there. On: up to 999% and any amount, the plan sized as if you had that gold." })
    local caption = Text(g, "When % and amount are both checked in the Picks row:", "GameFontHighlight")
    dependents[#dependents + 1] = { controls = {}, label = caption, part = "market" }
    DropdownRow(g, { key = "tableInvestLogic", kind = "logic", label = "Invest", indent = CHILD_INDENT, part = "market", width = LOGIC_W })
    DropdownRow(g, { key = "tableProfitLogic", kind = "logic", label = "Profit", indent = CHILD_INDENT, part = "market", width = LOGIC_W })
    -- FRV-1087: the thresholds themselves are in the Picks filters
    caption = Text(g, "When several thresholds are ticked in the Picks filters:", "GameFontHighlight")
    dependents[#dependents + 1] = { controls = {}, label = caption, part = "market" }
    DropdownRow(g, { key = "tableListedLogic", kind = "logic", label = "Exclude already listed items", indent = CHILD_INDENT,
        part = "market", width = LOGIC_W })
    EndGroup(g)

    g = Group(tab, "Plan size")
    -- Picks (FRV-268): each new plan chooses how many picks it has; off, the Picks row's [N] sets it as before
    Check(g, { key = "tablePicksDynamic", part = "market", replan = true, label = "Let the plan choose the number of picks",
        tip = "On (the default): each new plan chooses how many picks it has, from the budget, the Profit and what the AH offers; the Picks row shows the number, greyed. Gold left once it is reached can still buy one more: an item too dear for one pick's share, for at most half the budget. Off: you set it in the Picks row; your last number is kept." })
    EndGroup(g)

    -- what leaves the list: completed picks (FRV-626), and how long "Hide plan from Picks" keeps one away (FRV-627)
    g = Group(tab, "Completed and hidden picks")
    Check(g, { key = "tablePicksHideDone", part = "market", label = "Hide completed plans automatically",
        tip = "On (the default): a completed pick (green, \"10/10\") leaves at the next new plan (Refresh, or a trigger of Auto-refresh). Off: it stays until you hide it (the click Add plan to sniper) or choose Mark as completed in its menu; until then the plan has no other pick of its item (a recipe you learned: none of its crafts)." })
    DropdownRow(g, { key = "tablePicksHideMinutes", kind = "hide", label = "Hide plan for", part = "market",
        tip = "How long Hide plan from Picks (a pick's right-click menu) keeps it out of the picks (default 2 hours). Its gold goes to other picks with the next plan (Refresh, or a trigger of Auto-refresh), and after that time so does the item come back." })
    EndGroup(g)

    g = Group(tab, "Advanced")
    SliderRow(g, { key = "tableCircPct", label = "A pick sells at most",
        suffix = "% of the item's sales in 24 hours (C/24h)", x = 150, part = "market" })
    SliderRow(g, { key = "tableFirstPct", label = "First pick of an item you never sold:",
        suffix = "% of its C/24h", x = 250, part = "market" })
    EndGroup(g)
end

-- The same choices as on Learn's Level up list (FRV-1341), by the functions its dropdown and its filters use
function BUILD.Learn(tab)
    local g = Group(tab, "Level up")
    local choices, lines = {}, { FM.LEVEL_MODES_UI.tip }
    for i, mode in ipairs(FM.LEVEL_MODES) do
        choices[i] = { value = mode, text = FM.LEVEL_MODES_UI.name[mode] }
        lines[i + 1] = FM.LEVEL_MODES_UI.name[mode] .. ": " .. FM.LEVEL_MODES_UI.line[mode]
    end
    DropdownRow(g, { key = "levelUpMode", choices = choices, label = "Route", part = "market", Set = FM.SetLevelUpMode,
        tip = table.concat(lines, "\n") .. "\n" .. FM.FILTER_OWN })
    Check(g, { name = "levelUpVendorOnly", keep = "levelUpVendorOnly", part = "market", label = "Sell products to vendors only",
        tip = "Counts every product at what a vendor pays, none on the AH (default off). " .. FM.FILTER_OWN,
        answer = { Get = FM.LevelUpVendorOnly, Set = FM.SetLevelUpVendorOnly } })
    Text(g, "The same choices as on Learn's Level up list.", "GameFontDisableSmall")
    BoxRow(g, { key = "levelUpMin", label = "Min. crafts per item", part = "market" })
    BoxRow(g, { key = "levelUpUsual", label = "Usual crafts per item", part = "market" })
    BoxRow(g, { key = "levelUpUsualLow", label = "... under skill 75", title = "Usual crafts per item, under skill 75", indent = 1, part = "market" })
    BoxRow(g, { key = "levelUpOptions", label = "Options per skill span", part = "market" })
    EndGroup(g)
end

-- The same four checkboxes as in the Upgrades tab's row (FRV-1341)
function BUILD.Upgrades(tab)
    local g = Group(tab, "What it lists")
    for _, c in ipairs({ { "upgradeOnly", "Only upgrades" }, { "upgradeBIS", "BIS: the biggest upgrade of each slot" },
        { "upgradeBCS", "BCS: the best deal of each slot" }, { "upgradeSets", "Set bonuses" } }) do
        local key = c[1]
        Check(g, { name = key, keep = key, part = "market", label = c[2], tip = FM.UPGRADE_CHECK_TIPS[key] .. " " .. FM.FILTER_OWN,
            answer = { Get = function() return FM.UpgradesCheckOn(key) end, Set = function(on) FM.UpgradesSetCheck(key, on) end } })
    end
    Text(g, "The same choices as Upgrade, BIS, BCS and Set in the tab's row.", "GameFontDisableSmall")
    EndGroup(g)
end

function BUILD.Sniper(tab)
    -- where the budget is set (FRV-597): it is in the sniper window, not on this page
    local g = Group(tab, "Budget")
    local budget = Text(g, "The budget is set in the sniper window.", "GameFontHighlight")
    dependents[#dependents + 1] = { controls = {}, label = budget, part = "sniper" }
    Button(g, "Open sniper", 130, function() FM.ShowSnipe() end, nil, "sniper",
        "Opens the sniper window. The bottom of it sets how much all sniped items may spend together.")
    g.y = g.y - 30
    EndGroup(g)

    g = Group(tab, "Purchases")
    -- the sniper: its offer and purchase sounds (FRV-560; one switch for both until 1.154, FRV-45), and a second wheel
    -- step (or Confirm click) for every purchase, which the game may also switch on by itself when it blocks the
    -- automatic confirm
    SniperSoundRows(g, "Offer", "Enable offer sound",
        "A sound when the sniper finds a new offer of an item at your price (default off; a map ping).", "MAP_PING")
    SniperSoundRows(g, "Purchase", "Enable purchase sound",
        "A sound when the sniper bought (default off; a coin).", "LOOT_WINDOW_COIN_SOUND")
    -- FRV-599
    Check(g, { key = "snipeOfferFlash", part = "sniper", label = "Flash the taskbar icon on an offer",
        tip = "The game's icon in the taskbar flashes when the sniper finds a new offer while the game is in the background, with the offer sound or without it (default off)." })
    Check(g, { key = "snipeConfirmClick", part = "sniper", label = "Confirm every purchase with a second wheel step",
        tip = "Off (the default): a wheel step buys at once. On: the first step asks the server for the price, a second one (or Confirm) buys. The game may switch it on when it blocks the automatic confirm; a chat line then says so." })
    -- FRV-595
    Check(g, { key = "snipeChat", part = "sniper", label = "Chat lines for purchases and plan changes",
        tip = "One line per purchase, and one when a new plan changes how many units the sniper still buys (default on). Off: neither; the sniper's banner still names each purchase. Errors, stops and why a purchase failed always print." })
    EndGroup(g)

    g = Group(tab, "Sniper window")
    Check(g, { key = "snipeReopen", part = "sniper", label = "Reopen it with the Auction House",
        tip = "The sniper window closes with the Auction House. On (the default): it opens again at your next visit, unless you closed it yourself. Off: it stays closed until you open it." })
    EndGroup(g)

    -- FRV-506: no item snipes without its max units unless you allow it, and what an item without a plan does
    g = Group(tab, "Max units")
    Check(g, { key = "snipeRequireUnits", part = "sniper", label = "Every sniped item needs max units", tip = REQUIRE_UNITS_TIP })
    NoPlanRow(g, { key = "snipeNoPlan", part = "sniper", label = "After adding an item without a plan to the sniper" })
    local note = Text(g, NO_PLAN_NOTE)
    dependents[#dependents + 1] = { controls = {}, texts = { note }, part = "sniper" }
    EndGroup(g)

    -- FRV-558 (trade/SnipePrice.lua): what a snipe from the marketplace adds to the row's price, per tab
    g = Group(tab, "Price thresholds")
    local intro = Text(g, "Added to the row's price when you snipe from a tab of the marketplace (a click, the row menu). Prices you type yourself are sent as they are: a price watch's Snipe at, the menu's dialogs, the sniper window.")
    dependents[#dependents + 1] = { controls = {}, texts = { intro }, part = "sniper" }
    for _, section in ipairs(FM.SNIPE_THR_SECTIONS) do ThresholdRows(g, section) end
    EndGroup(g)

    g = Group(tab, "Vendor items")
    SP.VendorRows(g)
    EndGroup(g)
end

function BUILD.Watchlist(tab)
    local g = Group(tab, "Notifications")
    -- how a met watch says so (FRV-147): the chat line of FRV-145, the text on the screen, the sound with its list and
    -- play button, the taskbar flash; each applies at once
    Check(g, { key = "watchChat", part = "market", label = "Chat line when a watch is met",
        tip = "One chat line when a check (" .. FM.IfFeed("a deep scan, a feed import, a search of the item", "a deep scan or a search of the item") .. ") finds watches met, with their prices; a click opens the history. Off: Items > Watchlist still shows them (default on)." })
    Check(g, { key = "watchText", part = "market", label = "Text on the screen",
        tip = "The chat line's summary in a box in the middle of the screen for about 6 seconds, under Camp Features' alerts; it takes no clicks (default on)." }, 2)
    local soundY = g.y
    local sound = Check(g, { key = "watchSound", part = "market", label = "Sound",
        tip = "One sound per check, however many watches it finds met; pick it in the list, the play button plays it. The default is the game clock's alarm, so it never sounds like the sniper's ping or coin (default on)." })
    SoundPicker(g, { key = "watchSoundKit", default = FM.DEFAULTS.watchSoundKit, part = "market", parent = "watchSound", row = sound.found },
        soundY - CHECK_ROW / 2)
    Check(g, { key = "watchFlash", part = "market", label = "Flash the taskbar icon",
        tip = "The game's icon in the taskbar flashes when a watch is met while the game is in the background, for a deep scan you left running at the AH (default off)." })
    BoxRow(g, { key = "watchQuietMin", label = "Quiet time per watch", suffix = "minutes", part = "market" })
    -- Test (FRV-147): a sample notification with the settings as they are, at once
    local test = Button(g, "Test", 90, function() if FM.WatchTest then FM.WatchTest() end end, nil, "market",
        "Shows a sample notification of a met price watch with the settings above: the chat line, the text on the screen, the sound and the flash, each where it is on.")
    local note = g.box:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    note:SetPoint("LEFT", test, "RIGHT", 12, 0)
    note:SetText(WATCH_CHANNELS_NOTE)
    g.y = g.y - 30
    EndGroup(g)

    g = Group(tab, "New watches")
    BoxRow(g, { key = "watchMinUnits", label = "Min. units", part = "market" })
    BoxRow(g, { key = "watchChangePct", label = "Changes by", suffix = "%", part = "market" })
    EndGroup(g)

    -- FRV-151: watched items join the sniper's search round
    g = Group(tab, "Live checks")
    Check(g, { key = "watchLiveCheck", part = "market", part2 = "sniper", label = "Check watched items while the sniper window is open",
        tip = "Your watched items are searched too, after the sniped ones, so a met watch is reported within about a minute instead of at the next deep scan. Needs the marketplace and the sniper on (default on)." })
    EndGroup(g)
end

function BUILD.About(tab)
    local g = Group(tab, "Forever Free Market [Core]")
    -- four lines (the author first, FRV-331), Refresh fills them
    SP.infoText = Text(g, AUTHOR_LINE .. "\nVersion ?\nRealm: ?\nItems tracked: ?", "GameFontHighlight")
    EndGroup(g)

    -- the Market Data AddOn (FRV-817, scan/MarketData.lua): where its prices come from and whether they are used; Refresh
    -- fills it, two lines of room for why not
    g = Group(tab, "Market Data")
    SP.packText = Text(g, SP.PACK_SOURCE .. "\n?\n?")
    EndGroup(g)

    -- how near the saved file is to what the game can load (FRV-1174, core/SavedLimit.lua); ShowSavedSize fills it, ten
    -- lines of room for its size by part (FRV-879) and the warning's with two realms named by their characters
    g = Group(tab, "Saved data")
    SP.sizeText = Text(g, "?" .. ("\n?"):rep(9))
    EndGroup(g)
    SP.RealmRows(tab) -- each realm's part of it and its delete button (FRV-881, Realms.lua)

    -- the help page (FRV-449, ui/Help.lua): with either part off too, so the button belongs to neither
    g = Group(tab, "Help")
    Text(g, "The help page: the first steps, every tab, click, key and command, the sniper's rules and the words. Also the ? in the marketplace's title bar and " .. FM.SLASH_COMMAND .. " help.")
    Button(g, "Open help", 130, function() if FM.HelpFromSettings then FM.HelpFromSettings() end end, nil, nil,
        "Opens the help page above these settings, or closes it.")
    -- the tutorial's buttons (FRV-161, FRV-1283): ui/Tour.lua gives them their labels, clicks and tooltips, and the note
    -- right of them what Continue tutorial lacks
    local found
    SP.tourButton, found = Button(g, "Begin tutorial", 130, nil, 152, nil, FM.TOUR_BEGIN_TIP, "Start over Continue tutorial")
    SP.tourGo = CreateFrame("Button", nil, g.box, "UIPanelButtonTemplate")
    SP.tourGo:SetSize(140, 22)
    found.controls[2] = SP.tourGo -- one result of the search for both
    SP.tourGo:SetPoint("LEFT", SP.tourButton, "RIGHT", 8, 0)
    SP.tourNote = g.box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    SP.tourNote:SetPoint("LEFT", SP.tourGo, "RIGHT", 8, 0)
    SP.tourNote:SetPoint("RIGHT", g.box, "RIGHT", -8, 0)
    SP.tourNote:SetJustifyH("LEFT")
    SP.tourNote:SetWordWrap(true)
    if FM.TourBindButtons then
        FM.TourBindButtons({ start = SP.tourButton, go = SP.tourGo, note = SP.tourNote })
    end
    g.y = g.y - 30
    EndGroup(g)

    g = Group(tab, "Commands")
    local lines = {}
    for _, line in ipairs(FM.HELP_LINES or {}) do
        local command = line[1] ~= "" and (FM.SLASH_COMMAND .. " " .. line[1]) or FM.SLASH_COMMAND
        lines[#lines + 1] = FM.COLOR.ORANGE .. command .. "|r  " .. line[2]
    end
    for _, line in ipairs(lines) do Text(g, line) end
    EndGroup(g)

    g = Group(tab, "Bugs and ideas")
    Text(g, "Report a bug or an idea on GitHub: the issue forms ask for the AddOn and its version. Click the link, then Ctrl+C copies it.")
    -- the link in a box you can copy from (the game opens no links)
    local link = CreateFrame("EditBox", nil, g.box, "InputBoxTemplate")
    link:SetSize(360, 20)
    link:SetPoint("TOPLEFT", g.box, "TOPLEFT", 22, g.y - 4)
    link:SetAutoFocus(false)
    link:SetText(REPORT_URL)
    link:SetCursorPosition(0)
    link:SetScript("OnTextChanged", function(self, userInput)
        if userInput then
            self:SetText(REPORT_URL)
            self:HighlightText()
        end
    end)
    link:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    link:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    link:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    Index(g, { label = "Report a bug or an idea", controls = { link }, high = 30 })
    g.y = g.y - 30
    EndGroup(g)
end

-- Handed on to the files after this one
SP.TAB_NAMES, SP.BUILD = TAB_NAMES, BUILD

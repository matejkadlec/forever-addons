local _, FM = ...

-- The Buying tab's frames: the filter row's controls, the search's line, the listings panel and the bar, how they are drawn
-- (UpdateBar), and the events that draw them again
-- (what the files of ui/buy/ share: its first one, Rows.lua)

local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber

local BP = FM.BuyParts
local GREY, ORANGE, LABEL, UPTO_NAME, BID_NAME, U = BP.GREY, BP.ORANGE, BP.LABEL, BP.UPTO_NAME, BP.BID_NAME, BP.U
local IsNumber, Money, Count, QualityName, Settings = BP.IsNumber, BP.Money, BP.Count, BP.QualityName, BP.Settings
local ListId, SetSearchText, UpdateBar, Shown = BP.ListId, BP.SetSearchText, BP.UpdateBar, BP.Shown
local Refresh, PriceOf, Ladder, WholeShown = BP.Refresh, BP.PriceOf, BP.Ladder, BP.WholeShown
local PauseClicks, ClicksPaused, Select = BP.PauseClicks, BP.ClicksPaused, BP.Select
local Form, FollowAnswer, UpTo, Share, BidLines = BP.Form, BP.FollowAnswer, BP.UpTo, BP.Share, BP.BidLines
local SelectedRow = BP.SelectedRow
local Ask, Drive, SetList, KeepWithList, CannotShow = BP.Ask, BP.Drive, BP.SetList, BP.KeepWithList, BP.CannotShow
local ShowOn = BP.ShowOn
local Picked, Chosen, FollowPicked, PickedWait = BP.Picked, BP.Chosen, BP.FollowPicked, BP.PickedWait
local PickedTake, BarTake, Offer, BidForm, BidOffer, BID_TEXT = BP.PickedTake, BP.BarTake, BP.Offer, BP.BidForm, BP.BidOffer, BP.BID_TEXT
local AUCTION_TEXT, Seen, StatusText, OpensAH, Word = BP.AUCTION_TEXT, BP.Seen, BP.StatusText, BP.OpensAH, BP.Word
local Touch, KeepLoaded, OffersAH = BP.Touch, BP.KeepLoaded, BP.OffersAH

---------------------------------------------------------------- the frames

local function Text(parent, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function Tip(widget, title, text, kind)
    FM.TableTipHook(widget, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title)
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end, kind)
end

local LEVELS = FM.RowChoice({ tabs = { "buy" }, label = "Level", tip = "The level range Search asks for. Empty: no limit." })
local FILTER = FM.RowChoice({ tabs = { "buy" }, label = "Filter",
    tip = "What Search asks for: only what you can use, and the qualities." })
local LEFT_ONLY = FM.RowChoice({ tabs = { "buy" }, label = "Only what is left to buy", -- (FRV-1354)
    tip = "Hides the rows whose Need is 0: what the plan or a flip buys and you have bought already." })

-- The levels typed into the filter (a range the wrong way round is turned, an empty box is no limit)
local function ReadLevels(c)
    local filter = FM.BuyFilter()
    local min, max = tonumber(c.min:GetText()) or 0, tonumber(c.max:GetText()) or 0
    if min > 0 and max > 0 and min > max then min, max = max, min end
    filter.min, filter.max = min > 0 and min or nil, max > 0 and max or nil
end

-- "Filter", with how many of its checkboxes differ from the default
local function FilterText()
    local filter = FM.BuyFilter()
    local n = filter.usable and 1 or 0
    for _ in pairs(filter.off or {}) do n = n + 1 end
    return n > 0 and "Filter (" .. n .. ")" or "Filter"
end

-- The search line as the filter is; a level box you type in keeps its text
local function ShowFilter(f)
    local c = f.buyControls
    if not c then return end
    local filter = FM.BuyFilter()
    for _, id in ipairs({ "min", "max" }) do
        if not c[id]:HasFocus() then c[id]:SetText(filter[id] and tostring(filter[id]) or "") end
    end
    local open = FM.ahOpen and FM.BuyCategories()[1] ~= nil
    -- the menus are made again only when their text changes (Recent, the AH opened), never while one is open: its submenus
    -- would close
    local shows = table.concat(filter.path or {}, "\n") .. "|" .. FilterText() .. "|" .. tostring(open)
    for _, dropdown in ipairs(c.menusShow ~= shows and { c.category, c.filter } or {}) do
        if dropdown.GenerateMenu and not (dropdown.IsMenuOpen and dropdown:IsMenuOpen()) then dropdown:GenerateMenu() end
    end
    c.menusShow = shows
    c.category:SetEnabled(open)
    c.searchButton:SetEnabled(FM.ahOpen and true or false)
end

-- The search box's text searched with the category, levels and filter of the line under it: kept in the history and asked
-- of the AH (one browse query), its answer on All items. quiet: Enter in an empty box says nothing
local function Submit(f, quiet)
    if quiet then FM.RecordClick("buy", "Search", true, "enter") end
    ReadLevels(f.buyControls)
    local text, filter = strtrim(f.search:GetText() or ""), FM.BuyFilter()
    if text == "" and not filter.path and quiet then return end
    FM.BuyRemember(text, filter)
    if FM.ahOpen then
        local ok, why = FM.BuyBrowse(text)
        if not ok then FM.Print("The Auction House was not asked: " .. tostring(why) .. ".") end
    end
    Settings().buyList = "search"
    if FM.TableFromTop then FM.TableFromTop("buy") end
    Refresh()
end

-- A search of Recent picked: its text in the search box, its category and filters in the line (none: all off), and asked
-- of the AH
local function PickRecent(f, search)
    local text = type(search) == "table" and search.text or search
    text = type(text) == "string" and text or ""
    for _, id in ipairs({ "min", "max" }) do f.buyControls[id]:ClearFocus() end -- (it reads the box into the filter)
    FM.BuySetFilter(search)
    local filter = FM.BuyFilter()
    f.buyControls.min:SetText(filter.min and tostring(filter.min) or "")
    f.buyControls.max:SetText(filter.max and tostring(filter.max) or "")
    SetSearchText(text ~= "" and text or nil)
    f.search:SetText(text)
    Submit(f)
end

-- A term sent to Auctionator's search as its text and units: a string, whose filters stand after its first ";", or a table with
-- searchString and quantity; nil for one without text
local function SentTerm(term)
    local text, units = term, nil
    if type(term) == "table" then text, units = term.searchString, term.quantity end
    if type(text) ~= "string" then return nil end
    text = strtrim(text:match("^[^;]*")):gsub('^"(.*)"$', "%1")
    return text ~= "" and text or nil, IsNumber(units) and units >= 1 and math_floor(units) or nil
end

-- What another AddOn sent to Auctionator's search while Auctionator's tabs are hidden (FRV-812, hooked in
-- scan/Auctionator.lua): the terms that are an item's exact name as the Selection list, named after the caller; a term that is
-- none is searched by its text when it is the only one, else left out, and the bar says how many. False when nothing shows;
-- with Buying hidden the chat says so
function FM.BuyShowSent(caller, terms)
    if not (FM.AHTheirsHidden and FM.AHTheirsHidden()) or not FM.ahOpen then return false end
    local sent, texts = {}, {}
    for _, term in ipairs(type(terms) == "table" and terms or {}) do
        local text, units = SentTerm(term)
        sent[#sent + 1] = { text = text, need = units }
        texts[#texts + 1] = text
    end
    if not texts[1] then return false end
    if CannotShow() then
        FM.TableHiddenLine("buy")
        return false
    end
    local items = FM.BuyNamedItems(texts)
    local keys, out = {}, 0
    for _, s in ipairs(sent) do
        local key = s.text and items[string.lower(s.text)]
        if key then keys[#keys + 1] = { key = key, need = s.need } else out = out + 1 end
    end
    if not keys[1] and not sent[2] then
        ShowOn("search")
        PickRecent(U.frame, texts[1])
        return true
    end
    FM.BuyShowSelection(type(caller) == "string" and caller or "Another AddOn", keys)
    if out > 0 then
        U.said = { t = GetTime(), text = ORANGE .. Count(out) .. " of " .. Count(#sent) .. " searches left out: "
            .. (out == 1 and "it names" or "they name") .. " no single item|r" }
        UpdateBar()
    end
    return true
end

-- The category menu: "All categories", then Blizzard's with their subcategories as submenus; each can be chosen itself
local function CategoryMenu(root)
    local function IsSelected(path)
        local chosen = FM.BuyFilter().path or {}
        return table.concat(chosen, "\n") == table.concat(path, "\n")
    end
    local function Choose(path) FM.BuyFilter().path = path[1] and path or nil end
    local function Add(menu, categories, above)
        for _, category in ipairs(categories) do
            local path = {}
            for i, name in ipairs(above) do path[i] = name end
            path[#path + 1] = category.name
            local entry = menu:CreateRadio(category.name, IsSelected, Choose, path)
            if entry and entry.CreateRadio then Add(entry, FM.BuyCategories(category), path) end
        end
    end
    root:CreateRadio("All categories", IsSelected, Choose, {})
    Add(root, FM.BuyCategories(), {})
end

-- The Filter menu: Usable only and the qualities (Epic with the better ones)
local function FilterMenu(root)
    root:CreateCheckbox("Usable only", function() return FM.BuyFilter().usable == true end, function()
        local filter = FM.BuyFilter()
        filter.usable = not filter.usable or nil
    end)
    if root.CreateDivider then root:CreateDivider() end
    for quality = 0, #FM.BUY_QUALITIES do
        root:CreateCheckbox(FM.BUY_QUALITIES[quality] .. (quality == #FM.BUY_QUALITIES and " and better" or ""), function()
            local off = FM.BuyFilter().off
            return not (off and off[quality])
        end, function()
            local filter = FM.BuyFilter()
            local off = filter.off or {}
            off[quality] = not off[quality] or nil
            filter.off = next(off) ~= nil and off or nil
        end)
    end
end

-- The search's line under the filter row (FRV-732): the category, the level range, Filter and Search
local function CreateSearchLine(f, c, y)
    local category = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    category:SetWidth(250)
    category:SetPoint("LEFT", f, "TOPLEFT", 14, y)
    if category.SetupMenu then
        category:SetupMenu(function(_, root) CategoryMenu(root) end)
        if category.SetSelectionText then
            category:SetSelectionText(function() return table.concat(FM.BuyFilter().path or { "All categories" }, " > ") end)
        end
    end
    if category.SetMotionScriptsWhileDisabled then category:SetMotionScriptsWhileDisabled(true) end
    FM.TableTipHook(category, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Category")
        GameTooltip:AddLine(self:IsEnabled() and "What Search asks the Auction House for. A category needs no text."
            or "Open the Auction House to choose a category.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift")
    c.category = category

    c.levelLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    c.levelLabel:SetText("Level")
    c.levelLabel:SetPoint("LEFT", category, "RIGHT", 14, 0)
    c.dash = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    c.dash:SetText("-")
    for _, id in ipairs({ "min", "max" }) do
        local box = FM.NumberBox(f, 2)
        box:SetPoint("LEFT", id == "min" and c.levelLabel or c.dash, "RIGHT", id == "min" and 10 or 8, 0)
        box:HookScript("OnEditFocusLost", function()
            ReadLevels(c)
            ShowFilter(f)
        end)
        box:HookScript("OnEnterPressed", function() Submit(f, true) end) -- guide: buy.search
        FM.AHInput(box)
        Tip(box, LEVELS.label, LEVELS.tip, "shift")
        c[id] = box
    end
    c.dash:SetPoint("LEFT", c.min, "RIGHT", 4, 0)

    local filter = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    filter:SetWidth(110)
    filter:SetPoint("LEFT", c.max, "RIGHT", 14, 0)
    if filter.SetupMenu then
        filter:SetupMenu(function(_, root) FilterMenu(root) end)
        if filter.SetSelectionText then filter:SetSelectionText(FilterText) end
    end
    Tip(filter, FILTER.label, FILTER.tip, "shift")
    c.filter = filter

    local button = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    button:SetSize(90, 22)
    button:SetPoint("LEFT", filter, "RIGHT", 12, 0)
    button:SetText("Search")
    button:SetScript("OnClick", function() Submit(f) end) -- guide: buy.search
    Tip(button, "Search", "Asks the Auction House for the text with this category, level and filter.", "shift")
    c.searchButton = button
    c.line = { category, c.levelLabel, c.min, c.dash, c.max, filter, button }
end

-- The filter row's controls: Recent, List and "Only what is left to buy", and the search's line under it
local function CreateControls(f, lineY)
    local c = {}
    local recent = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    recent:SetWidth(84)
    if recent.SetupMenu then
        recent:SetupMenu(function(_, root)
            local list = FM.BuyHistory()
            if not list[1] then root:CreateTitle("No searches yet") end
            for _, search in ipairs(list) do
                root:CreateButton(FM.BuySearchText(search), function() PickRecent(f, search) end)
            end
            if list[1] then
                if root.CreateDivider then root:CreateDivider() end
                root:CreateButton(GREY .. "Clear the history|r", function()
                    for i = #list, 1, -1 do list[i] = nil end
                end)
            end
            if root.SetScrollMode then root:SetScrollMode(400) end
        end)
        if recent.SetSelectionText then recent:SetSelectionText(function() return "Recent" end) end
    end
    Tip(recent, "Recent", "Your last 30 searches on this tab, with their category and filters, for every character of the account. A click searches again.", "shift")
    recent:Hide()
    c.recent = recent

    local list = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    list:SetWidth(120)
    if list.SetupMenu then
        list:SetupMenu(function(_, root)
            local function IsSelected(id) return ListId() == id end
            local function SetSelected(id) if ListId() ~= id then SetList(id) end end
            for _, id in ipairs(FM.BUY_LISTS) do
                if FM.BuyListOffered(id) then root:CreateRadio(FM.BUY_LIST_NAMES[id], IsSelected, SetSelected, id) end
            end
            FM.BuyListMenu(root, IsSelected, SetSelected, ListId())
        end)
        if list.SetSelectionText then list:SetSelectionText(function() return FM.BuyListName(ListId()) end) end
    end
    Tip(list, "List", "What the tab lists. All items: every item of the latest scan, or what the search box finds. Plan: what the plan's picks buy at the AH, one group per pick, with what is still to buy and the plan's max price. Flips: the Flip tab's AH flips. Disenchant (with an enchanter among your characters): green and blue gear the latest scan saw for less than its materials sell for, the largest gain first. Favorites and Watchlist: your lists (a watch's Drops to as Up to). Selection: what a row's menu sent with Show on Buying tab. Under them your own lists: New list... makes one, a row's menu > Add to list fills it.", "shift")
    list:Hide()
    c.list = list
    FM.TourAnchor("table.buyList", list)

    local leftOnly = FM.TextCheck(f, LEFT_ONLY.label)
    leftOnly:SetScript("OnClick", function(self)
        Settings().buyLeftOnly = self:GetChecked() and true or false
        if FM.TableFromTop then FM.TableFromTop("buy") end
        Refresh()
    end)
    Tip(leftOnly, LEFT_ONLY.label, LEFT_ONLY.tip, "shift")
    leftOnly:Hide()
    leftOnly.label:Hide()
    c.leftOnly = leftOnly

    local checkAll = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    checkAll:SetSize(90, 22)
    checkAll:SetText("Check all")
    checkAll:SetScript("OnClick", function() FM.BuyCheckAll() end) -- guide: buy.checkAll
    Tip(checkAll, "Check all", "Checks the price of every row of this list at the Auction House once, one after another; the footer counts them. A second click stops it. Not for All items with an empty search box: search for something first.", "shift")
    checkAll:Hide()
    c.checkAll = checkAll

    CreateSearchLine(f, c, lineY)
    for _, w in ipairs(c.line) do w:Hide() end
    f.buyControls = c
    -- Enter in the search box on this tab: the search into the history and one browse query of the AH
    f.search:HookScript("OnEnterPressed", function() -- guide: buy.search
        if Shown() then Submit(f, true) end
    end)
end

-- The hints of an auction's four clicks (FRV-756)
local function Hints(click)
    return table.concat({ click, FM.GuideHint("buy.auctionAll"), FM.GuideHint("buy.unselect"), FM.GuideHint("buy.unselectAll") }, "\n")
end

-- The tooltip of a panel line by its state, FM.BuyListingLines: what a click does (the help source's hints), or what it is
local LINE_CLICKS = {
    buy = function() return Hints(FM.GuideHint("buy.auction")) end,
    level = function()
        return FM.GuideHint("buy.level") .. "\n" .. FM.GuideHint("buy.unselect", "while it is green, unselect it and the dearer ones")
    end,
    bid = function() return Hints(FM.GuideHint("buy.auction", "bid on this auction (it has no buyout)")) end,
}
local LINE_NOTES = {
    own = "Your own auction.",
    old = "A snapshot's price. Refresh checks it live.",
    others = "Other \"of the ...\" variants of this item: not what this row buys.",
    loading = "Its name is still loading: it can be bought here once it is known to be this row's \"of the ...\".",
}
local LOADS_NOTE = "Its name is still loading: Buy leaves it out until then, unless you click it."
-- What your last click on an auction did when it did not end with it (FM.AuctionTried)
local TRIED_NOTES = {
    noanswer = "Your click got no answer from the AH: a new list tells whether it is still there.",
    gone = "The AH did not find it at your click: a new list tells whether it is still there.",
    refused = "The AH answered your click with an error: a new list tells whether it is still there.",
    again = "Your last click did not buy it, and the AH still lists it.",
    ghost = "The AH lists it but did not find it at your clicks: Buy leaves it out until you click it.",
}
-- short: without what a click does (Shift is not held); nil with nothing to say
function FM.BuyLineTip(line, short)
    local note = line.myBid and "Your bid is the highest on it." or TRIED_NOTES[line.ghost and "ghost" or line.tried] or LINE_NOTES[line.state]
        or line.loading and LOADS_NOTE or nil
    local click = not short and LINE_CLICKS[line.state] and LINE_CLICKS[line.state]() or nil
    return note and click and (note .. "\n" .. click) or note or click
end

-- The bar's boxes lose the cursor: one being typed into would keep its old number when a click sets another
local function LeaveBoxes()
    local bar = U.frame and U.frame.buyBar
    if not bar then return end
    bar.units:ClearFocus()
    for _, money in ipairs({ bar.upTo, bar.bidBox }) do
        for _, box in ipairs(FM.MoneyInput and FM.MoneyInput.Boxes(money) or {}) do box:ClearFocus() end
    end
end

-- A price level takes no click while a purchase is on its way: the bar says so
local function LevelWaits()
    local pending = FM.PurchasePending()
    if not pending then return false end
    Word(pending.stage == "click" and "The new price waits for Confirm. Click it, or another row to give it up."
        or "A purchase is on its way: choose again when it is answered.")
    return true
end

-- A price level: the bar's units are all of others down to it, at most the row's Need unless Shift is held, its max price
-- this level's. Not while a purchase is on its way: the bar shows what that one asked for
local function ChooseLevel(line)
    local row = SelectedRow()
    if not row or LevelWaits() then return false end
    local units = line.upto
    if IsNumber(row.need) and not IsShiftKeyDown() then units = math_min(units, row.need) end -- guide: buy.level
    local form = Form(row)
    form.units, form.unitsSet, form.upTo, form.upToSet, form.cleared = units, true, line.unit, true, nil
    LeaveBoxes()
    UpdateBar()
    return true
end

-- A green price level unselected: the bar's units and max price down to the level above it. The dearer ones below go with
-- it: the AH sells the cheapest units first, whatever is shown (a commodity purchase names only the item and the units)
local function DropLevel(line)
    local row = SelectedRow()
    if not row or LevelWaits() then return false end
    local marked, units, upTo = false, 0, nil
    for _, l in ipairs(U.lines or {}) do
        if l.state == "level" and l.unit == line.unit and l.mark then marked = true end
        if l.state == "level" and l.unit < line.unit then units, upTo = units + (l.mark or 0), l.unit end
    end
    if not marked then return false end
    local form = Form(row)
    form.units, form.unitsSet, form.cleared = units, true, units < 1 or nil
    if upTo then form.upTo, form.upToSet = upTo, true end
    LeaveBoxes()
    UpdateBar()
    return true
end

-- The auctions of the panel that take a click, in its order, and the place of one among them
local function Auctions(auctionID)
    local out, pos = {}, nil
    for _, l in ipairs(U.lines or {}) do
        if l.state == "buy" or l.state == "bid" then
            out[#out + 1] = l
            if l.auctionID == auctionID then pos = #out end
        end
    end
    return out, pos
end

-- Selects auctions of the panel (its lines, cheapest first): one unit of each, and of a line that holds several as many more
-- as the row still needs. Another selection before is forgotten
local function PickAuctions(row, lines)
    local picked, list = {}, {}
    for _, l in ipairs(lines) do
        local pick = { n = 1, unit = l.unit, left = l.qty }
        picked[l.auctionID] = pick
        if l.state == "buy" then list[#list + 1] = pick end
    end
    Share(list, math_max(#list, IsNumber(row.need) and row.need or 1))
    U.picked, U.pickedTo, U.advance = picked, nil, nil
end

-- A green auction unselected, with below also every selected one under it; those that wait stay. What was green without a
-- click of yours (the cheapest ones Buy would take) is your selection from then on
local function DropAuctions(lines, pos, below)
    if not lines[pos].mark then return false end
    local picked, unit = U.picked, lines[pos].unit
    if picked then
        for i = pos, below and #lines or pos do picked[lines[i].auctionID] = nil end
        for id, pick in pairs(below and unit and picked or {}) do
            if pick.unit and pick.unit > unit then picked[id] = nil end -- (one the list does not show yet)
        end
        U.advance = nil
        return true
    end
    picked = {}
    for i, l in ipairs(lines) do
        if l.mark and i ~= pos and not (below and i > pos) then picked[l.auctionID] = { n = l.mark, unit = l.unit, left = l.qty } end
    end
    U.picked, U.pickedTo, U.advance = picked, nil, nil
    return true
end

-- A click on a line of the panel (FRV-756); false for a line that takes none, and for a right-click on one that is not green.
-- An auction: a click selects it alone, with Shift it and every one above it, a right-click unselects it, with Shift it and
-- every selected one below it. Buy then takes the selected ones, one per click, also above Up to (the bar shows the dearest
-- one's price there), and the single one selected that takes bids gets its bid box, also without a buyout (FRV-735).
-- A price level of a stackable item: down to it, or no longer (ChooseLevel, DropLevel)
function FM.BuyLineClick(line, button)
    if not line then return false end
    Touch()
    U.word = nil
    local right = button == "RightButton" -- guide: buy.unselect, buy.unselectAll
    if line.state == "level" then
        if right then return DropLevel(line) end
        return ChooseLevel(line)
    end
    local row = SelectedRow()
    if not row or line.state ~= "buy" and line.state ~= "bid" then return false end
    local lines, pos = Auctions(line.auctionID)
    if not pos then return false end -- an answer took it away under the pointer
    local shift = IsShiftKeyDown() -- guide: buy.auctionAll, buy.unselectAll
    if right then
        if not DropAuctions(lines, pos, shift) then return false end
    else
        local chosen = {}
        for i = shift and 1 or pos, pos do chosen[#chosen + 1] = lines[i] end
        PickAuctions(row, chosen)
    end
    LeaveBoxes()
    UpdateBar()
    return true
end

-- The listings panel right of the list (geo: x, top, bottom, w in the page; ui/Listings.lua)
local function CreatePanel(f, geo)
    local panel = FM.ListingsPanel(f, geo, { cols = { 4, 84, 122, 190 }, itemCols = { 4, 84, 150, 222 }, othersW = 262,
        takes = { buy = true, level = true, bid = true },
        Click = FM.BuyLineClick, rightClick = true, Tip = FM.BuyLineTip, Item = function() return FM.AHRowItem(SelectedRow()) end, refreshTip = "Checks the selected item's listings at the Auction House again now.",
        Refresh = function()
            if not U.selKey then return end
            Touch()
            FM.PurchaseHear(U.selKey)
            Ask(U.selKey, true, not FM.SearchRequestState(U.selKey, "buy", U.selBonus), U.selBonus) -- a new search, also when the price is fresh
            FollowAnswer()
            UpdateBar() -- what the check waits for shows at once
            Refresh()
        end })
    FM.TourAnchor("table.buyPanel", panel)
    return panel
end

-- Where the bar's total starts and ends (px from its left and its right end, before Buy), and its gap to the price per unit
local TOTAL_X, TOTAL_END, EACH_GAP = 346, 180, 4
local OPEN_W = 120 -- "Open in the AH", between the total and Buy

-- Writes the bar's total, or why there is none, in the size of the numbers in the Up to boxes (FRV-1131); one that does not
-- fit in it has the size of the bar's other texts. each: the price per unit, which stays small, on the same baseline;
-- without room for both it is left out and stands in the total's tooltip (FM.FitTip)
local function ShowTotal(bar, text, each)
    local total, room = bar.total, bar.totalRoom
    local file, small, flags = bar.each:GetFont()
    local box = FM.MoneyInput and FM.MoneyInput.Boxes(bar.upTo)[1]
    local size
    if box then _, size = box:GetFont() end
    size = size or small
    if file and size then total:SetFont(file, size, flags) end
    local wide = FM.FitText(total, text, room)
    if file and small and size > small and (total:GetUnboundedStringWidth() or 0) > room then
        size = small
        total:SetFont(file, size, flags)
        wide = FM.FitText(total, text, room)
    end
    local left = room - wide - EACH_GAP
    bar.each:SetText(each or "")
    local fits = each ~= nil and left > 0 and (bar.each:GetUnboundedStringWidth() or 0) + 2 <= left
    bar.each:SetShown(fits)
    if fits then
        FM.FitText(bar.each, each, left)
        -- (the part of a letter's height under its baseline is about a fifth)
        bar.each:SetPoint("BOTTOMLEFT", total, "BOTTOMRIGHT", EACH_GAP, math_floor(((size or 0) - (small or 0)) / 5 + 0.5))
    elseif each then
        FM.FitText(total, text .. "  " .. each, room, text)
    end
end

-- The item in the AH's own window: its Buy page is searched for it
local function OpenInAH()
    if not U.selKey then return end
    if FM.BuyOpenInAH(U.selKey) then
        FM.Print("Searched it at the Auction House: its own Buy tab lists it.")
    else
        FM.PrintError("Failed to search the Auction House.")
    end
end

-- The bar under the list and the panel (geo: x, y of its top left, w)
local function CreateBar(f, geo)
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", geo.x, geo.y)
    bar:SetSize(geo.w, 44)
    local line = bar:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.15)
    line:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
    line:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
    line:SetHeight(1)

    local unitsLabel = Text(bar, "GameFontNormalSmall")
    unitsLabel:SetText("Units")
    unitsLabel:SetPoint("LEFT", bar, "TOPLEFT", 4, -12)
    local units = FM.NumberBox(bar, 6)
    units:SetSize(60, 20)
    units:SetJustifyH("RIGHT")
    units:SetTextInsets(0, 4, 0, 0)
    units:SetPoint("LEFT", unitsLabel, "RIGHT", 8, 0)
    units:HookScript("OnTextChanged", function(self, userInput)
        if not (userInput and U.form) then return end
        local typed, row = tonumber(self:GetText()) or 0, SelectedRow()
        local buys, open = row and Picked((PriceOf(row.key, row.bonus)), row.bonus), {}
        for _, b in ipairs(buys or {}) do
            if not b.over then open[#open + 1] = b end
        end
        if PickedWait(buys) then
            self:ClearFocus() -- no number for auctions that wait: the box shows theirs again, and is locked
        elseif open[1] then
            -- auctions are selected: the units are all there are, shared out over those that can be bought now
            Share(open, typed)
            for _, pick in pairs(U.picked) do pick.n = pick.unit and 0 or pick.n end
            for _, b in ipairs(open) do b.pick.n = b.n end
        else
            U.picked, U.pickedTo = nil, nil
            U.form.units, U.form.unitsSet, U.form.cleared = typed, true, nil
            KeepWithList("need", typed)
        end
        UpdateBar()
    end)
    bar.units = units

    local upToLabel = Text(bar, "GameFontNormalSmall")
    upToLabel:SetText("Up to")
    upToLabel:SetPoint("LEFT", bar, "TOPLEFT", 114, -12)
    local upTo = CreateFrame("Frame", UPTO_NAME, bar, "MoneyInputFrameTemplate")
    upTo:SetPoint("LEFT", upToLabel, "RIGHT", 10, 0)
    if MoneyInputFrame_SetOnValueChangedFunc then
        MoneyInputFrame_SetOnValueChangedFunc(upTo, function()
            if U.writing or not U.form or not FM.MoneyInput then return end
            local value = FM.MoneyInput.Read(upTo)
            value = (value and value > 0) and value or nil
            -- the client calls this after UpdateBar wrote the boxes, not while it does: what the bar shows was not typed
            if value == UpTo(U.form) then return end
            U.form.upTo, U.form.upToSet = value, true
            U.pickedTo = U.picked and value -- (none of the dearer ones you selected)
            if not U.picked then KeepWithList("upTo", value) end
            UpdateBar()
        end)
    end
    bar.upTo = upTo

    -- what a click on Buy costs, as large as the numbers in the boxes, and the price per unit small behind it (ShowTotal)
    bar.total = Text(bar)
    bar.total:SetPoint("LEFT", bar, "TOPLEFT", TOTAL_X, -12)
    bar.each = Text(bar)
    bar.totalWide = geo.w - TOTAL_X - TOTAL_END
    bar.totalRoom = bar.totalWide -- (less "Open in the AH" while it shows)

    -- Buy starts the purchase in its own OnClick (a click, as HasRestrictions asks)
    local buy = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    buy:SetSize(170, 30)
    buy:SetText("Buy")
    buy:SetPoint("RIGHT", bar, "TOPRIGHT", -2, -22)
    buy:SetScript("OnClick", function() -- guide: buy.buy
        if not OpensAH(U.selKey) then
            FM.BuyClick()
        else
            OpenInAH()
        end
    end)
    buy:SetMotionScriptsWhileDisabled(true)
    buy:HookScript("OnEnter", KeepLoaded)
    bar.buy = buy

    -- beside Buy after the game ignored one click after another (OffersAH, FRV-1265)
    local open = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    open:SetSize(OPEN_W - 4, 20)
    open:SetText("Open in the AH")
    open:SetPoint("RIGHT", bar, "TOPRIGHT", -178, -11)
    open:SetScript("OnClick", OpenInAH) -- guide: buy.buy
    open:Hide()
    bar.openAH = open
    Tip(open, "Open in the AH", "Searches the item at the Auction House: its own Buy tab lists it, where you can buy it.", "shift")

    -- Bid and its money box, left of Buy, while the auction clicked in the panel takes bids (FRV-735)
    local bid = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    bid:SetSize(60, 20)
    bid:SetText("Bid")
    bid:SetPoint("RIGHT", bar, "TOPRIGHT", -178, -33)
    bid:SetScript("OnClick", function() FM.BuyBidClick() end) -- guide: buy.bid
    bid:SetMotionScriptsWhileDisabled(true)
    bid:HookScript("OnEnter", KeepLoaded)
    bar.bid = bid
    local bidBox = CreateFrame("Frame", BID_NAME, bar, "MoneyInputFrameTemplate")
    bidBox:SetPoint("RIGHT", bid, "LEFT", -6, 0)
    if MoneyInputFrame_SetOnValueChangedFunc then
        MoneyInputFrame_SetOnValueChangedFunc(bidBox, function()
            if not U.bid or not FM.MoneyInput then return end
            -- also called for what UpdateBar writes into the boxes, after the write: that is no typed bid
            local value = FM.MoneyInput.Read(bidBox)
            if value == U.bid.copper then return end
            U.bid.copper, U.bid.typed, U.said = value, true, nil
            UpdateBar()
        end)
    end
    bar.bidBox = bidBox
    bidBox:Hide()
    bid:Hide()

    bar.line = Text(bar)
    bar.line:SetPoint("LEFT", bar, "TOPLEFT", 4, -33)
    bar.line:SetPoint("RIGHT", bar, "TOPRIGHT", -184, -33)
    bar.lineRoom = geo.w - 4 -- (less what is right of it)
    for _, fs in ipairs({ bar.total, bar.line }) do FM.FitTip(fs) end

    FM.AHInput(units)
    Tip(units, "Units", "How many units to buy: the row's Need by default (1 without one). On a list of yours the number you type is kept with it. The listings they take up to Up to are marked on the right.", "shift")
    for _, box in ipairs(FM.MoneyInput and FM.MoneyInput.Boxes(upTo) or {}) do
        FM.AHInput(box)
        Tip(box, "Up to", "The most to pay per unit: the row's Up to by default, else the cheapest price as it was checked; empty, any price. On a list of yours the price you type is kept with it.", "shift")
    end
    for _, box in ipairs(FM.MoneyInput and FM.MoneyInput.Boxes(bidBox) or {}) do
        FM.AHInput(box)
        Tip(box, "Bid", "Your bid on the auction you selected on the right: at least its lowest bid, less than its buyout.", "shift")
    end
    FM.TableTipHook(bid, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Bid")
        GameTooltip:AddLine("Places this bid on the auction you selected on the right, one bid per click. The gold leaves at once: it comes back by mail when someone outbids you, else the item comes when the auction ends.", 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift")
    FM.TableTipHook(buy, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if OpensAH(U.selKey) then
            GameTooltip:AddLine("Open in the AH")
            GameTooltip:AddLine("Searches the item at the Auction House: its own Buy tab lists it, where you buy it.", 1, 1, 1, true)
        elseif U.lost then
            GameTooltip:AddLine("Check")
            GameTooltip:AddLine("Looks this item up at the Auction House again, then Buy is on. The Auction House sells an auction only from the list it was asked for last, and another item was searched since.", 1, 1, 1, true)
        else
            GameTooltip:AddLine("Buy")
            GameTooltip:AddLine("Stackable items: one click buys the units at the total shown. When the Auction House asks more, the button names the new total and a second click confirms it.", 1, 1, 1, true)
            GameTooltip:AddLine("Items sold per auction: one auction per click, the cheapest first, or those you selected on the right.", 1, 1, 1, true)
            GameTooltip:AddLine("Never above Up to, never your own auctions. What you buy arrives by mail.", 0.6, 0.6, 0.6, true)
        end
        FM.HintLine(GameTooltip, FM.AHKeyHint and FM.AHKeyHint(), 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end, "shift")
    bar:Hide()
    return bar
end

-- The panel and the bar of the selected row, from the prices now
BP.DrawBar = function()
    local f = U.frame
    local bar, panel = f and f.buyBar, f and f.buyPanel
    if not (bar and bar:IsShown()) then return end
    local row = SelectedRow()
    local key, bonus = row and row.key, row and row.bonus
    local form = row and Form(row) or nil
    local p, at, raw
    if key then p, at, raw = PriceOf(key, bonus) end
    -- an auction you selected is not listed any more: its price raises Up to for no other one, and a click on its way to
    -- it does not buy the next one
    local buys, bids = FollowPicked(p, bonus, at ~= nil)
    local chosen = Chosen(buys, bids)
    local upTo = form and UpTo(form)
    local ladder = Ladder(p, bonus)
    local take = form and (buys and PickedTake(buys) or BarTake(p, bonus, ladder, form.units, upTo)) or nil
    local units = form and form.units
    if buys then
        units = 0
        for _, b in ipairs(buys) do units = units + b.n end
        if not at then
            -- (they wait for a live check)
            for _, pick in pairs(U.picked) do
                if pick.unit and pick.unit <= (U.pickedTo or pick.unit) then units = units + pick.n end
            end
        end
    end
    local pending = FM.PurchasePending()
    if pending and pending.owner ~= "buy" then pending = nil end
    local offer, why, whyColor, bidColor
    local lost, bidLost -- (the auction a click is for while the client's list is another item's)
    if not pending then offer, why, lost, whyColor = Offer(row, form, p, at, raw) end
    if offer then offer.at = at end
    local bidForm, bidWhy = pending and pending.bid and U.bid or BidForm(chosen), nil
    U.bidOffer = nil
    if not pending then U.bidOffer, bidWhy, bidLost, bidColor = BidOffer(row, chosen, at) end
    U.offer = offer
    lost = lost or bidLost
    U.lost = lost and { key = key, bonus = FM.ListBonus(key, lost.bonus) } or nil
    -- the bar
    if form then
        if not bar.units:HasFocus() then bar.units:SetText(tostring(units or "")) end
        local money = FM.MoneyInput
        if money and not money.Focused(bar.upTo) and money.Read(bar.upTo) ~= (upTo or 0) then
            U.writing = true
            money.Write(bar.upTo, upTo or 0)
            U.writing = false
        end
    else
        bar.units:SetText("")
    end
    -- locked while a purchase is on its way: "Confirm" buys what was asked for, not what is typed meanwhile
    -- (a locked box has no cursor and is grey: it looks locked, FRV-963)
    local open = form ~= nil and not pending
    local waits = open and PickedWait(buys)
    if not open then LeaveBoxes() elseif waits then bar.units:ClearFocus() end
    bar.units:SetEnabled(open and not waits)
    bar.units:SetAlpha(open and not waits and 1 or 0.45)
    if FM.MoneyInput then FM.MoneyInput.Enabled(bar.upTo, open) end
    bar.bid:SetShown(bidForm ~= nil)
    bar.bidBox:SetShown(bidForm ~= nil)
    local lineEnd = bidForm and 436 or 184 -- px from the bar's right end: left of Buy, or of the bid box
    bar.line:SetPoint("RIGHT", bar, "TOPRIGHT", -lineEnd, -33)
    if bidForm and FM.MoneyInput then
        local money = FM.MoneyInput
        if not (bidForm.typed and money.Focused(bar.bidBox)) and money.Read(bar.bidBox) ~= bidForm.copper then
            money.Write(bar.bidBox, bidForm.copper)
        end
        money.Enabled(bar.bidBox, open)
    end
    bar.bid:SetEnabled(U.bidOffer ~= nil and not ClicksPaused())
    local offersAH = OffersAH(key)
    bar.openAH:SetShown(offersAH)
    bar.totalRoom = bar.totalWide - (offersAH and OPEN_W or 0)
    if take and take.units > 0 then
        ShowTotal(bar, LABEL .. "Total|r  " .. Money(take.total), GREY .. "(" .. FM.FormatMoney(math_floor(take.avg + 0.5)) .. " each)|r")
    elseif form and not buys and (units or 0) > 0 and ladder and not (take and take.loads) then
        ShowTotal(bar, LABEL .. "Total|r  " .. ORANGE .. (upTo and "none at or under Up to" or "none listed") .. "|r")
    else
        ShowTotal(bar, LABEL .. "Total|r  " .. Money(nil))
    end
    local confirm = pending and pending.stage == "click" and Seen(pending)
    if OpensAH(key) then
        bar.buy:SetText("Open in the AH")
        bar.buy:SetEnabled(key ~= nil and FM.ahOpen == true)
    elseif U.lost and FM.ListHeldBy() ~= "buy" then
        bar.buy:SetText("Check") -- (your last click here is a while ago: other searches go on until this one)
        bar.buy:SetEnabled(true)
    else
        bar.buy:SetText(confirm and ("Confirm " .. FM.FormatMoney(pending.quote)) or pending and (pending.bid and "Bidding..." or "Buying...")
            or offer and ("Buy " .. Count(offer.kind == "i" and 1 or offer.units)) or "Buy")
        bar.buy:SetEnabled(confirm and FM.PurchaseReady() or offer ~= nil and not ClicksPaused())
    end
    local status = StatusText(offer, why, at, bidWhy, waits, whyColor, bidColor)
    -- a recipe's pattern somebody sells for less (FRV-1333): said before anything but why Buy is off
    local cheaper = not pending and FM.BuyCheaperText(row)
    if cheaper then
        status = status == "" and cheaper or table.concat(offer and { cheaper, status } or { status, cheaper }, GREY .. "  ·  |r")
    end
    FM.LargerText(bar.line, status, bar.lineRoom - lineEnd)
    FM.RecordSaid("buy.button", bar.buy:GetText())
    FM.RecordSaid("buy", status)
    local checkAll = f.buyControls and f.buyControls.checkAll
    if checkAll then
        checkAll:SetText(U.all and "Stop" or "Check all")
        checkAll:SetEnabled(FM.ahOpen == true and (U.all ~= nil or U.rows[1] ~= nil and not WholeShown()))
    end
    -- the panel
    if not (panel and panel:IsShown()) then return end
    local seen = bonus and not at and FM.BuySnapshotPrices(row) or nil
    local lines = FM.BuyListingLines(p, not buys and take or nil, bonus, at ~= nil, seen, true)
    if at then BidLines(lines, p, key, bonus) end
    U.lines = lines -- what a click on a line goes by
    local item, yours, myBids, picks, green = false, 0, {}, {}, {}
    for _, b in ipairs(buys or {}) do green[b.e.auctionID] = b.n end
    for _, b in ipairs(bids or {}) do green[b.auctionID] = 1 end
    -- the auction the next click buys or bids on (or the one being bought) stands out
    local nextID = pending and pending.auctionID or offer and offer.kind == "i" and offer.auction.auctionID
        or chosen and chosen.auctionID
    for _, l in ipairs(lines) do
        if type(l.link) == "string" or l.bidOnly then item = true end
        l.name = QualityName(key, row.name) -- (in place of a link whose name is not loaded)
        if FM.BidState(l.auctionID) then l.myBid = true end
        if l.myBid then myBids[#myBids + 1] = tostring(l.auctionID) end
        local n = l.auctionID and (l.state == "buy" or l.state == "bid") and green[l.auctionID]
        if n and n > 0 then
            l.mark = n
            picks[#picks + 1] = l.auctionID .. "x" .. n
        end
        if l.state == "own" and not l.bidOnly then yours = yours + l.qty end
        l.next = nextID and l.auctionID == nextID and l.state ~= "own" or nil
    end
    local heads = item and { "Auction", "Bid", "Buyout", "Time left" } or { "Price", "Units", "Total units", "Total gold" }
    local info
    if not key then
        info = ""
    elseif at then
        -- a variant's row: its own listings, as the row counts them (FRV-727), and yours of it
        if not bonus then yours = p.own or 0 end
        info = FM.CheckedText(at, row.old) .. "  ·  "
            .. Count((bonus and row.listed or p.qty or 0) + yours) .. (row.more and "+" or "") .. " listed" .. (yours > 0 and (", " .. Count(yours) .. " yours") or "")
            .. (row.bidOnly and row.bidOnly > 0 and (", " .. Count(row.bidOnly) .. " without a buyout") or "")
    elseif p and p.browse then
        info = "A browse search's cheapest price  ·  not checked live"
    else
        local last = bonus and FM.HouseGear(key) or FM.HouseR().last -- (one variant's prices are the gear listings')
        local t = last and last.t
        info = (bonus and seen[1] or not bonus and p) and t and ("Snapshot of " .. FM.FormatAge(FM.Now() - t) .. " ago  ·  not checked live") or "Not seen on the AH yet"
    end
    local empty
    if not key then
        empty = "Select a row: its listings show here, cheapest first."
    elseif not lines[1] then
        empty = (p and p.browse) and "Its listings show once Refresh has checked it." or (at and "None listed." or "No listings seen yet.")
    end
    FM.ListingsShow(panel, { key = key, name = row and QualityName(key, row.name), info = info, heads = heads, item = item, lines = lines, empty = empty, old = row and row.old,
        sig = table.concat({ tostring(row and row.id), tostring(at), tostring(p), tostring(take and take.units), #lines, tostring(nextID),
            buys and "picked" or "", table.concat(picks, ","), tostring(upTo),
            table.concat(seen or {}, ","), table.concat(myBids, ","), tostring(FM.purchase.version) }, ":") })
end
FM.BuyUpdateBar = function() UpdateBar() end

-- The tab's parts on its page (ui/ah/BuyPage.lua): the filter row's controls, the search's line, the panel, the bar. v: the
-- page's view; geo: listW (the list's width), lineY (the search line's center), top (the header row's top), barY (the bar's
-- top), w (the inset's width)
function FM.BuyCreate(v, geo)
    local f = v.frame
    U.page, U.frame = v, f
    CreateControls(f, geo.lineY)
    local x = 14 + geo.listW + 18
    f.buyPanel = CreatePanel(f, { x = x, top = geo.top, bottom = geo.barY - 4, w = 14 + geo.w - x })
    f.buyBar = CreateBar(f, { x = 14, y = geo.barY, w = geo.w })
end

-- The filter row's controls right of the search box (ui/table/FilterRow.lua LayoutFilters)
function FM.BuyLayoutFilters(f)
    local c = f.buyControls
    if not c then return end
    c.recent:ClearAllPoints()
    c.recent:SetPoint("LEFT", f.search, "RIGHT", 8, 0)
    c.list:ClearAllPoints()
    c.list:SetPoint("LEFT", c.recent, "RIGHT", 8, 0)
    c.leftOnly.label:ClearAllPoints()
    c.leftOnly.label:SetPoint("LEFT", c.list, "RIGHT", 14, 0)
    c.checkAll:ClearAllPoints()
    c.checkAll:SetPoint("LEFT", c.leftOnly, "RIGHT", 12, 0)
end

-- The tab's parts shown on the Buy tab only (ui/table/Render.lua)
function FM.BuyShow(f, on)
    on = on and true or false
    local c = f and f.buyControls
    if c then
        for _, w in ipairs({ c.recent, c.list, c.leftOnly, c.leftOnly.label, c.checkAll }) do w:SetShown(on) end
        for _, w in ipairs(c.line) do w:SetShown(on) end
        if on then
            c.leftOnly:SetChecked(Settings().buyLeftOnly ~= false)
            if c.leftOnly.Fit then c.leftOnly.Fit() end
            FM.MenuFollow(c.list)
            ShowFilter(f)
        end
    end
    if f and f.buyPanel then f.buyPanel:SetShown(on) end
    if f and f.buyBar then f.buyBar:SetShown(on) end
    if on then UpdateBar() end
end

---------------------------------------------------------------- events

-- Draws the tab again soon (answers come one by one: at most four times a second), or for the selected row (now), which
-- somebody waits for, in the next frame, in place of a draw that is due later (FRV-1223)
local function Redraw(now)
    local was = U.redrawDue
    if was and (was.now or not now) or not Shown() then return end
    local due = { now = now }
    U.redrawDue = due
    C_Timer.After(now and 0 or 0.25, function()
        if U.redrawDue ~= due then return end
        U.redrawDue = nil
        if Shown() then Refresh() end
    end)
end

-- The answer of a search (scan/Search.lua): the rows of the item and the panel follow. variant: it told that variant alone;
-- sent: when the search went out (GetTime; nil: now), so an older one decides nothing about a click after it
function FM.BuySearched(key, variant, sent)
    if not variant then FM.PurchaseListed(key) end -- the auction IDs after a PlaceBid, for the log
    FM.PurchaseSearched(key, variant, sent) -- what a click without an answer did
    local again = U.said and U.said.again
    if again and again.key == key and not FM.AuctionTried(again.auctionID) then
        -- the bar said that Buy tries it again: it is another auction now
        U.said.text, U.said.again = U.said.of .. (again.bid and BID_TEXT or AUCTION_TEXT).over(), nil
        PauseClicks()
    end
    if U.keys[key] or key == U.selKey then Redraw(key == U.selKey) end
end

-- A check of the item ended (scan/SearchQueue.lua): the bar names one that failed
function FM.BuyCheckEnded(key)
    if U.keys[key] or key == U.selKey then Redraw(key == U.selKey) end
end

-- The browse query's answer (trade/Buy.lua): All items follows
function FM.BuyBrowsed()
    if ListId() == "search" then Redraw() end
end

-- Every item of a new snapshot is read (trade/BuyAll.lua)
function FM.BuyAllRead()
    if WholeShown() then Redraw() end
end

-- More of the scan's gear is read (trade/BuyDisenchant.lua)
function FM.BuyDisenchantRead()
    if ListId() == "disenchant" then Redraw() end
end

-- Another visit starts without a selected row: its price would be the last visit's, and nothing is searched by itself when
-- the AH opens (FRV-729). The clock below runs only while the AH is open (FRV-1223), also while the tab is hidden there:
-- Drive gives its requests up then
local clock = CreateFrame("Frame")
clock:Hide()
local function NewVisit()
    Select(nil)
    U.shown, U.sent, U.again, U.all, U.allSent, U.resume, U.said, U.recheckAt = false, nil, {}, nil, nil, nil, nil, nil
    U.lost, U.listAt, U.load, U.loadPast = nil, nil, {}, nil
end
FM.On("AUCTION_HOUSE_SHOW", function()
    NewVisit()
    clock:Show()
end)
FM.On("AUCTION_HOUSE_CLOSED", function()
    NewVisit()
    clock:Hide()
end)

for _, event in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_MONEY", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" }) do
    FM.On(event, function() UpdateBar() end)
end

-- Every half second: what you asked for goes into the queue (Drive); every second the bar's and the panel's ages
local elapsed, second = 0, 0
clock:SetScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed < 0.5 then return end
    second = second + elapsed
    elapsed = 0
    local ok, err = pcall(Drive)
    if not ok and geterrorhandler then geterrorhandler()(err) end
    if second >= 1 then
        second = 0
        UpdateBar()
    end
end)

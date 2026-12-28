local _, FM = ...

-- The rows of the window (FRV-27): Blizzard's scroll list (a WowScrollBoxList with a MinimalScrollBar, a linear view,
-- ScrollUtil.InitScrollBoxListWithScrollBar, CreateDataProvider) in place of 22 fixed row buttons (until 1.97). One
-- element per line of the view's rowsCache, each with its own height: a row (ROW_H), a pick of Picks with its steps line
-- under it (2 * ROW_H: one element, so the two never part), a section heading of Picks (ROW_H). A row frame gets its parts
-- once (BuildRow) and is filled for the element it shows (FillRow), again on every Render.
-- Scrolling: the wheel over the window moves 3 rows (4 lines on Picks: two picks), as before; the bar right of the rows
-- shows only when they do not all fit, and can be dragged. The footer's range is the rows more than half in view.
-- Each view has a list of its own (v.list, FRV-805).
-- Each tab keeps its place (v.scroll[tab id]: the first row in view by its id, how far into it, the height), so a
-- new pass, a feed import, another tab and back keep the rows where they were: the list scrolls back to that row while
-- it is still listed, else stays at the same height; a list at its top stays at its top (FRV-360). A search typed, a
-- sort and a filter change start the tab at its first row (ListForget; FM.TableFromTop in Render.lua, FRV-360);
-- "Open item in Forever Free Market" scrolls Items to the item found (ListShowKey).
local T = FM.TableUI

local type = type
local ipairs = ipairs
local tostring = tostring
local math_floor = math.floor
local math_max = math.max
local math_min = math.min

local ROW_H, MAX_COLUMNS, ViewOf = T.ROW_H, T.MAX_COLUMNS, T.ViewOf
local GREY, RED, ORANGE, Icon, Count = T.GREY, T.RED, T.ORANGE, T.Icon, T.Count
local CurrentTab, ListShift, ColumnX, ShownCount = T.CurrentTab, T.ListShift, T.ColumnX, T.ShownCount
local LayoutRow, FooterText, RowId, HEAD = T.LayoutRow, T.FooterText, T.RowId, T.HEAD
local ShowRowTooltip, OnRowClick, OnRowPressed, ClickKeys = T.ShowRowTooltip, T.OnRowClick, T.OnRowPressed, T.ClickKeys
local AmountShow, AmountApply, AmountOpen = T.AmountShow, T.AmountApply, T.AmountOpen
local StepsText, SECTION_TEXT = T.StepsText, T.SECTION_TEXT

-- A view's list (v.list): holder (shown with a table, hidden with the Profit graph), box and bar: CreateList; the rows and
-- elements shown, the tab they are of, the range in view (first, last element)

---------------------------------------------------------------- elements (no frames: the tests use these)

-- The elements of rows (a view's rowsCache): { row, steps, section, h, top, index }; a pick and its steps line are one
-- element two lines high
local function Elements(rows)
    local out, top, i = {}, 0, 1
    while i <= #rows do
        local row = rows[i]
        local e
        if row.section then
            e = { section = row.section, text = row.sectionText, h = ROW_H } -- Buy's groups name their own (FRV-97)
        elseif row.stepsOf then
            e = { row = row.stepsOf, steps = true, h = 2 * ROW_H } -- a steps line without its pick before it: the pick
        elseif rows[i + 1] and rows[i + 1].stepsOf == row then
            e = { row = row, steps = true, h = 2 * ROW_H }
            i = i + 1
        else
            e = { row = row, h = ROW_H }
        end
        e.index, e.top = #out + 1, top
        top = top + e.h
        out[#out + 1] = e
        i = i + 1
    end
    return out
end

-- The index of the element at offset px from the list's top (the last one past the end; nil without elements)
local function ElementAt(elements, offset)
    local lo, hi = 1, #elements
    if hi == 0 then return nil end
    while lo < hi do
        local mid = math_floor((lo + hi) / 2)
        local e = elements[mid]
        if e.top + e.h <= offset then lo = mid + 1 else hi = mid end
    end
    return lo
end

-- The elements more than half in view at offset in a list height px high: the first and the last index (nil without)
local function Range(elements, offset, height)
    local first, last
    local i = ElementAt(elements, offset)
    while i and i <= #elements do
        local e = elements[i]
        if e.top >= offset + height then break end
        local shown = math_min(e.top + e.h, offset + height) - math_max(e.top, offset)
        if shown * 2 > e.h then
            first = first or i
            last = i
        end
        i = i + 1
    end
    return first, last
end

-- An element's id from pass to pass: its row's (RowId), a section's by its name
local function ElementId(tab, e)
    if e.section then return "section:" .. tostring(e.section) end
    return tostring(RowId(tab, e.row))
end

-- Where a tab's list starts after new rows (px from its top): at the top without a place (mem nil) or with a place at
-- the top (FRV-360: a list at its first row stays there, also when a new pass or a plan made again after a filter change
-- puts another row first); else at the row it showed first, as far into it as before, while that row is still listed;
-- else at the same height (mem.offset)
local function OffsetFor(tab, elements, mem)
    if type(mem) ~= "table" or (mem.offset or 0) <= 0 then return 0 end
    if mem.id then
        for _, e in ipairs(elements) do
            if ElementId(tab, e) == mem.id then return e.top + math_max(0, math_min(mem.into or 0, e.h - 1)) end
        end
    end
    return mem.offset or 0
end
FM.TableListElements, FM.TableListRange, FM.TableListOffset = Elements, Range, OffsetFor -- for the tests

---------------------------------------------------------------- row frames

local Scroll, FillRow

-- The tint of a completed pick (FRV-626), and where the red line under the plan starts (FRV-627): under the numbers of
-- the # column
local DONE_TINT = { 0.05, 0.45, 0.05, 0.45 }
local SHORT_X = 22

-- A row frame's parts, once (the list makes frames as it needs them and reuses them for other rows): its stripe, a
-- row's tint (FRV-136), the icon, the text across the row (a section's heading, a pick's steps), the cells, the
-- tooltip and the clicks, Auctions' ban icon (FRV-51), Picks' Amount (FRV-154, FRV-626) and status icon (FRV-188). Where
-- the cells sit: LayoutRow (ui/table/Layout.lua)
local isRow = setmetatable({}, { __mode = "k" }) -- the row frames, for FM.TableRowOf
local function BuildRow(b, v)
    isRow[b] = true
    b.tableView = v -- the list it belongs to: its clicks, tooltip and menu are that list's (T.ViewOf, FRV-805)
    b:RegisterForClicks("AnyUp") -- the middle and extra buttons too (FRV-709)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    -- every second row lighter (FillRow); a pick, both its lines
    b.stripe = b:CreateTexture(nil, "BACKGROUND")
    b.stripe:SetAllPoints()
    b.stripe:SetColorTexture(1, 1, 1, 0.03)
    -- a row's own tint over the stripe (FRV-136), shown for a row that has one
    b.tint = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    b.tint:SetAllPoints()
    b.tint:Hide()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(18, 18)
    b.wide = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.wide:SetJustifyH("LEFT")
    b.wide:SetWordWrap(false)
    b.wide:SetPoint("LEFT", b, "LEFT", 4, 0) -- both sides held from the start (FRV-793); FillRow moves them
    b.wide:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    b.wide:Hide()
    b.cells = {}
    for c = 1, MAX_COLUMNS do
        local cell = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        cell:SetWordWrap(false)
        cell:SetWidth(1) -- its column's: LayoutRow
        b.cells[c] = cell
    end
    FM.TableTip(b, ShowRowTooltip, "hover") -- a row: on hover (FRV-186), its Amount input below only with Shift; guide: row.hover
    b:SetScript("OnMouseDown", OnRowPressed) -- the modifiers of the press are the click's (FRV-949)
    b:SetScript("OnClick", OnRowClick)
    -- a running auction's ban icon (FRV-51, ui/AuctionsCancel.lua), shown on the Auctions tab
    if FM.AuctionsCreateRowButton then FM.AuctionsCreateRowButton(b) end
    -- the Amount of a pick (FRV-154; its number is text since FRV-626): a click on the number opens the budget row's
    -- number box in its place, right-aligned; a modified click and any other button there are the row's. The wheel over
    -- both still scrolls the list
    local hit = CreateFrame("Button", nil, b)
    hit:SetSize(60, 18)
    hit:RegisterForClicks("AnyUp")
    hit:Hide()
    local amount = FM.NumberBox(b, 5)
    amount:SetSize(52, 18)
    amount:SetJustifyH("RIGHT")
    amount:SetTextInsets(0, 4, 0, 0)
    amount:Hide()
    hit:SetScript("OnMouseDown", function(_, mouseButton) OnRowPressed(b, mouseButton) end)
    hit:SetScript("OnClick", function(_, mouseButton)
        local alt, ctrl, shift = ClickKeys(b, mouseButton)
        if mouseButton == "LeftButton" and not (alt or ctrl or shift) and b.row then -- guide: pick.amount
            GameTooltip:Hide()
            if AmountOpen(amount, b.row) then FillRow(b, b.element) end
        else
            OnRowClick(b, mouseButton)
        end
    end)
    amount:HookScript("OnEditFocusGained", function(self) -- guide: pick.amount
        self.editing = true
        self:HighlightText()
    end)
    amount:HookScript("OnEditFocusLost", function(self)
        self.editing = nil
        self:HighlightText(0, 0)
        -- the number back in the cell (a number taken draws the table again)
        if not AmountApply(self) and b.element then FillRow(b, b.element) end
    end)
    amount:SetScript("OnEnterPressed", function(self) -- guide: pick.amount
        self.apply = true
        self:ClearFocus()
    end)
    amount:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    hit:EnableMouseWheel(true)
    hit:SetScript("OnMouseWheel", function(_, delta) Scroll(v, delta) end) -- guide: table.wheel
    amount:EnableMouseWheel(true)
    amount:SetScript("OnMouseWheel", function(_, delta) Scroll(v, delta) end) -- guide: table.wheel
    FM.TableTip(hit, function(self)
        local pick = b.row
        if not pick then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Amount")
        local shown, how = FM.AmountShown(pick)
        local done, goal = FM.AmountProgress(pick)
        if done then
            GameTooltip:AddLine(string.format("%s of %s %s.", Count(math_floor(done)), Count(goal), FM.PICK_GOAL_TEXT[pick.kind] or "done"), 1, 1, 1, true)
        end
        if pick.amountSet and pick.amountNote then
            -- fewer than your number (FRV-187): the full reason, in red like the number
            GameTooltip:AddLine(string.format("Set by you: %s. %s.", Count(pick.amountWant or shown), pick.amountWhy
                or ("Only " .. Count(pick.amount) .. " now: " .. tostring(pick.amountNote))), 1, 0.33, 0.33, true)
        end
        if how == "over" then
            -- over the budget (FRV-381, FRV-1146): your own picks up to it need more than the plan's budget
            GameTooltip:AddLine("Set by you: over the plan's budget. Your own picks (frozen, accepted or with your amount) "
                .. "need more than it, also without the plan's.", 1, 0.33, 0.33, true)
        end
        if pick.frozen then
            -- frozen or accepted (FRV-626): a new target, the progress stays
            local grows = pick.accepted and not (pick.menuFrozen or pick.amountSet) and (pick.flipKind == "under" or pick.flipKind == "buyout") -- (FRV-1124)
            GameTooltip:AddLine("Its plan is frozen: this target stays while the other picks update"
                .. (grows and "; only an AH search that shows more units under its list price raises it" or "")
                .. (pick.kind == "craft" and pick.mats and not pick.amountSet and "; it follows the crafts the AH has materials for, never over the number planned" or "")
                .. ". Click the number to change it; what is done already counts on."
                .. (pick.amountSet and " Right-click > " .. (done and "Reset total amount" or "Reset amount")
                    .. " gives the plan's own number back." or ""), 0.4, 0.75, 1, true)
        elseif how == "set" or how == "over" or (pick.amountSet and pick.amountNote) then
            -- a set pick (FRV-188): the plan was made around it, new plans keep it while Keep edits is on
            GameTooltip:AddLine("Set by you"
                .. (FM.PicksLockManual() and ": new plans keep it (Keep edits)." or ".")
                .. " Right-click > " .. (done and "Reset total amount" or "Reset amount") .. " gives the plan's own number back.", 0.4, 0.75, 1, true)
        else
            GameTooltip:AddLine("The plan's number. Click it to type yours: the pick takes it, "
                .. (pick.extra and "the plan stays as it is" or FM.PickEditText()) .. ".", 1, 1, 1, true)
        end
        GameTooltip:AddLine("Enter sets it, Escape or a click elsewhere keeps the old number.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end, "shift") -- as an input: hovering it shows nothing, so the row's tooltip does not open over it (FRV-186)
    b.amountHit = hit
    b.amount = amount
    -- the status of a pick (FRV-188): a warning sign or a red cross in the column after Expected, its words on hover (an
    -- icon, no input: FRV-186). The game's own textures: the dialogs' alert, the ready check's cross (its atlas; the
    -- loot roll's Pass where the client has none)
    local status = CreateFrame("Frame", nil, b)
    status:SetSize(16, 16)
    status:EnableMouse(true)
    status.warn = status:CreateTexture(nil, "OVERLAY")
    status.warn:SetAllPoints()
    status.warn:SetTexture("Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew")
    status.loss = status:CreateTexture(nil, "OVERLAY")
    status.loss:SetAllPoints()
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("UI-LFG-DeclineMark") then
        status.loss:SetAtlas("UI-LFG-DeclineMark")
    else
        status.loss:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
    end
    status:Hide()
    -- its clicks and the wheel are the row's: the icon only adds its words on hover (SetPropagateMouseClicks is
    -- protected on this client)
    status:SetScript("OnMouseDown", function(_, mouseButton) OnRowPressed(b, mouseButton) end)
    status:SetScript("OnMouseUp", function(_, mouseButton) OnRowClick(b, mouseButton) end)
    status:EnableMouseWheel(true)
    status:SetScript("OnMouseWheel", function(_, delta) Scroll(v, delta) end) -- guide: table.wheel
    FM.TableTip(status, function(self)
        if not self.kind then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.kind == "loss" then
            GameTooltip:AddLine("Is not profitable as of now.", 1, 0.33, 0.33, true)
        else
            -- (a recipe to learn you set whose week is short, FRV-750: "In profit on only 57% of the last week.")
            GameTooltip:AddLine(self.why and (self.why:gsub("^%l", string.upper) .. ".") or "Below your min. profit setting.",
                1, 0.82, 0, true)
        end
        GameTooltip:Show()
    end, "hover")
    b.status = status
end

-- Whether a frame is a row of one of the table's lists, and the row it shows now (nil: a section heading): what is under
-- the mouse (ui/ItemClicks.lua)
function FM.TableRowOf(frame)
    if not isRow[frame] then return false end
    return true, frame.row
end

-- A row frame filled for its element (the list's initializer, and every Render for the frames in view)
FillRow = function(button, e)
    e = e or (button.GetElementData and button:GetElementData())
    local v = ViewOf(button)
    local tab = CurrentTab(v)
    LayoutRow(button)
    local row = e and e.row
    button.element = e
    -- a section heading is no row: no click, no highlight, a tooltip only on "Also good, but out of scope" (FRV-547);
    -- a pick's two lines are its row
    button.row = row
    button.stripe:SetShown(e ~= nil and e.index % 2 == 0)
    local highlight = button:GetHighlightTexture()
    if highlight then highlight:SetAlpha(row and 1 or 0) end
    -- the Sell tab's selected row stays lit (FRV-50: the post bar's row), so does the Items row of the item a
    -- click outside found (FRV-77), whose numbers are worked out now when they are older than the data
    if tab.database and row and FM.DatabaseFresh then FM.DatabaseFresh(row) end
    -- the Buy tab's selected row too (FRV-97: the bar's and the listings panel's row)
    if (tab.sell and row and FM.SellIsSelected and FM.SellIsSelected(row)) or (tab.database and row and v.found == row.key)
        or (tab.buy and row and FM.BuyIsSelected and FM.BuyIsSelected(row)) then
        button:LockHighlight()
    else
        button:UnlockHighlight()
    end
    button.wide:Hide()
    -- a row's own tint (FRV-136: a sold auction green, as Auctionator's Auctions tab); a completed pick's dark green,
    -- over both its lines (FRV-626)
    local tint = row and (row.tint or (tab.picks and FM.PickDone(row) and DONE_TINT)) or nil
    if tint then button.tint:SetColorTexture(tint[1], tint[2], tint[3], tint[4]) end
    button.tint:SetShown(tint ~= nil)
    local amountRow, amountCell -- the pick whose amount can be set here, and its number's cell
    local statusKind, statusWhy -- the status icon of this row's pick (FRV-188): "warn", "loss" or nil; its own words
    if not row then
        button.icon:Hide()
        for _, cell in ipairs(button.cells) do cell:Hide() end
        -- (the line of a plan over your gold, red, FRV-627, or over the budget only, orange, FRV-1245, starts under the
        -- picks' numbers)
        local color = e and (e.section == "short" and RED or e.section == "scope" and ORANGE) or nil
        button.wide:ClearAllPoints()
        button.wide:SetPoint("LEFT", button, "TOPLEFT", color and SHORT_X or 4, -ROW_H / 2)
        button.wide:SetPoint("RIGHT", button, "TOPRIGHT", -4, -ROW_H / 2)
        button.wide:SetText((color or HEAD) .. ((e and e.text) or SECTION_TEXT[e and e.section] or "") .. "|r")
        button.wide:Show()
    else
        local shown = ShownCount(tab)
        -- a set bundle of the Upgrades tab (FRV-289) shows its first piece's icon
        button.icon:SetTexture(Icon(row.iconKey or row.key) or "Interface\\Icons\\INV_Misc_QuestionMark")
        button.icon:SetShown(not tab.inlineIcon)
        for c, cell in ipairs(button.cells) do
            local col = c <= shown and tab.columns[c] or nil
            cell:SetShown(col ~= nil)
            if col and col.status then
                local ok, kind, _, _, why = pcall(FM.TablePickStatus, row)
                statusKind, statusWhy = ok and kind or nil, ok and why or nil
            end
            if col then
                local ok, text = pcall(col.text, row)
                -- a flip pick found gone (FRV-214), a Flip row with old prices (FRV-135): its numbers grey
                if ok and (row.gone or (tab.id == "flips" and FM.FlipStale(row))) then text = GREY .. tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r" end
                cell:SetText(ok and text or (RED .. "err|r"))
                -- an amount that can be set: a click on its number opens the input in its place (FRV-154, FRV-626)
                if col.edit and row.amountEdit then amountRow, amountCell = row, cell end
            end
        end
        -- a pick's steps on its second line, from where its name starts (after its icon)
        if e.steps then
            local stepsX = tab.picks and (ColumnX(tab.columns, 2) - 14 + 22) or 24
            button.wide:ClearAllPoints()
            button.wide:SetPoint("LEFT", button, "TOPLEFT", stepsX, -ROW_H * 1.5)
            button.wide:SetPoint("RIGHT", button, "TOPRIGHT", -4, -ROW_H * 1.5)
            button.wide:SetText(StepsText(row))
            button.wide:Show()
        end
    end
    local typing = AmountShow(button.amount, amountRow)
    if amountCell and typing then amountCell:Hide() end
    button.amountCell = amountCell
    button.amountHit:SetShown(amountRow ~= nil and not typing)
    -- a running auction's ban icon (FRV-51, ui/AuctionsCancel.lua), on the Auctions tab only
    if FM.AuctionsShowRowButton then FM.AuctionsShowRowButton(button, tab.auctions and row or nil) end
    local status = button.status
    status.kind, status.why = statusKind, statusWhy
    status.warn:SetShown(statusKind == "warn")
    status.loss:SetShown(statusKind == "loss")
    status:SetShown(statusKind ~= nil)
end

-- A row frame the list lets go (scrolled out of view, or every frame when new rows arrive: a new data provider never
-- reuses them): an Amount input being typed in ends without its number (only Enter applies it); ListUpdate gives the
-- text back to the pick's new frame. The frame shows nothing more: its focus going must not fill it again
local function ReleaseRow(button)
    button.element = nil
    local amount = button.amount
    if amount and amount.editing then amount:ClearFocus() end
end
FM.TableListRelease = ReleaseRow -- for the tests

---------------------------------------------------------------- the list

-- The range in view (more than half of an element) at the list's offset now
local function UpdateRange(v)
    local list = v.list
    local box = list.box
    list.first, list.last = Range(list.elements, box:GetDerivedScrollOffset(), box:GetVisibleExtent())
end

-- The tab's place: the first row in view by its id, how far into it, the height (not while new rows are put in)
local function Remember(v)
    local list = v.list
    if list.restoring or not (list.box and list.tab) then return end
    local offset = list.box:GetDerivedScrollOffset()
    local i = ElementAt(list.elements, offset)
    local e = i and list.elements[i]
    v.scroll[list.tab.id] = { id = e and ElementId(list.tab, e) or nil, into = e and (offset - e.top) or 0, offset = offset }
end

-- Scrolled (the wheel, the bar, new rows): the range, the place and the footer's range follow
local function OnScroll(v)
    local list = v.list
    if list.restoring then return end
    UpdateRange(v)
    Remember(v)
    -- the footer of the tab the list holds (not the Profit graph's, whose footer is its own)
    local tab = v.frame and v.frame:IsShown() and CurrentTab(v)
    if tab and list.tab and tab.id == list.tab.id and list.holder:IsShown() then
        T.ShowFooter(v, FooterText(#(list.rows or {}), tab, v))
    end
end

-- The wheel: 3 rows (Picks 4 lines, two picks) a step, as before (FRV-27)
Scroll = function(v, delta)
    local list = v.list
    local box = list.box
    if not (box and list.holder:IsShown()) then return end
    local range = box:GetDerivedScrollRange()
    if range <= 0 then return end
    local offset = box:GetDerivedScrollOffset() - delta * (CurrentTab(v).picks and 4 or 3) * ROW_H
    box:ScrollToOffset(math_max(0, math_min(offset, range)), true)
end

-- A view's list under the other parts of its frame (CreateParts in ui/table/Frame.lua): the box, the bar right of it, Blizzard's list view
local function CreateList(v)
    local f, list = v.frame, v.list
    local holder = CreateFrame("Frame", nil, f) -- shown with a table, hidden with the Profit graph (ListShow)
    holder:SetAllPoints(f)
    local box = CreateFrame("Frame", nil, holder, "WowScrollBoxList")
    local bar = CreateFrame("EventFrame", nil, holder, "MinimalScrollBar")
    bar:SetHideIfUnscrollable(true)
    local listView = CreateScrollBoxListLinearView()
    listView:SetElementExtentCalculator(function(_, e) return e.h end)
    listView:SetElementInitializer("Button", function(button, e)
        if not button.cells then BuildRow(button, v) end
        FillRow(button, e)
    end)
    listView:SetElementResetter(ReleaseRow)
    listView:SetPanExtent(ROW_H) -- the bar's arrows: a row a click
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, listView)
    -- the wheel over the rows and the bar as over the rest of the window
    box:SetScript("OnMouseWheel", function(_, delta) Scroll(v, delta) end) -- guide: table.wheel
    bar:SetScript("OnMouseWheel", function(_, delta) Scroll(v, delta) end) -- guide: table.wheel
    box:RegisterCallback(BaseScrollBoxEvents.OnScroll, function() OnScroll(v) end, list)
    list.holder, list.box, list.bar = holder, box, bar
    if v ~= T.view then return end
    -- the guided tour's rows step points at the marketplace's first row in view (core/Tour.lua, FRV-163): the frames are
    -- pooled, so a function finds it each time; nil with the list hidden or without a row (a section heading is none)
    FM.TourAnchor("table.firstRow", function()
        if not holder:IsShown() then return nil end
        local found, at
        box:ForEachFrame(function(frame)
            local e = frame.element
            if frame.row and e and e.index >= (list.first or 1) and e.index <= (list.last or e.index)
                and (not at or e.index < at) then
                found, at = frame, e.index
            end
        end)
        return found
    end)
end

-- From Render: the list where the tab's rows go, its rows (new ones at the tab's place), the frames in view filled
-- again. The rows run from under the header (Picks: under its budget row and summary; Flip and Upgrades with their age
-- line, Auctions with its bar, Buy with its search line) to the view's last row line (Sell and Buy: above their bar);
-- the bar right of them, inside the window's inset (Buy and Sell: left of their listings panel)
local function ListUpdate(v, tab)
    local f, list = v.frame, v.list
    local box = list.box
    if not box then return end
    local top = v.top - ListShift(v, tab)
    local bottom = v.top - v.rows * ROW_H + ((tab.sell or tab.buy) and 2 * ROW_H or 0)
    local width = T.ListWidth(tab, v)
    local right = width and (14 + width) or (v.w - 14)
    if list.top ~= top or list.bottom ~= bottom or list.right ~= right then
        list.top, list.bottom, list.right = top, bottom, right
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", f, "TOPLEFT", 14, top)
        box:SetPoint("BOTTOMRIGHT", f, "TOPLEFT", right, bottom)
        list.bar:ClearAllPoints()
        list.bar:SetPoint("TOPLEFT", f, "TOPLEFT", right + 1, top)
        list.bar:SetPoint("BOTTOMLEFT", f, "TOPLEFT", right + 1, bottom)
    end
    local rows = v.rowsCache or {}
    if rows == list.rows and list.tab and tab.id == list.tab.id then
        box:ForEachFrame(function(frame) FillRow(frame) end)
        return
    end
    -- an Amount input being typed in (FRV-154) keeps its text and cursor through new rows (a bag change, a search
    -- answered, a deep scan): every frame is let go (ReleaseRow), the frame that shows its pick afterwards gets them back
    local edit
    box:ForEachFrame(function(frame)
        local amount = frame.amount
        if amount and amount.editing and amount.key then
            edit = { key = amount.key, text = amount:GetText(), cursor = amount:GetCursorPosition() }
        end
    end)
    list.restoring = true
    list.rows, list.tab = rows, tab
    list.elements = Elements(rows)
    box:SetDataProvider(CreateDataProvider(list.elements), ScrollBoxConstants.RetainScrollPosition)
    local offset = OffsetFor(tab, list.elements, v.scroll[tab.id])
    box:ScrollToOffset(math_max(0, math_min(offset, box:GetDerivedScrollRange())), true)
    list.restoring = false
    if edit then
        box:ForEachFrame(function(frame)
            local amount = frame.amount
            if amount and frame.amountCell and frame.row and frame.row.key == edit.key and AmountOpen(amount, frame.row) then
                FillRow(frame, frame.element)
                amount:SetText(edit.text) -- editing again, for this pick
                amount:HighlightText(0, 0)
                amount:SetCursorPosition(edit.cursor)
            end
        end)
    end
    UpdateRange(v)
    Remember(v)
end

-- The list shown (a table) or hidden (the Profit graph)
local function ListShow(v, on)
    if v.list.holder then v.list.holder:SetShown(on and true or false) end
end

-- The footer's range of the tab a view shows (the marketplace's when nil): the first, the last and how many (Picks: its
-- picks by their place, listPos; Buy: its items, FRV-97);
-- nil when the list does not hold this tab's rows (Layout.lua counts from the top then)
local function ListRange(tab, v)
    v = v or T.view
    local list = v.list
    if not (list.box and list.tab and list.tab.id == tab.id and list.rows == v.rowsCache) then return nil end
    local first, last = list.first, list.last
    if tab.picks or tab.buy then
        local count, a, b = 0, nil, nil
        for i, e in ipairs(list.elements) do
            if e.row and e.row.listPos then
                count = count + 1
                if first and i >= first and i <= last then
                    a = a or e.row.listPos
                    b = e.row.listPos
                end
            end
        end
        return a or 0, b or 0, count
    end
    if not first then
        if #list.elements > 0 then return nil end -- not laid out yet
        return 0, 0, 0
    end
    return first, last, #list.elements
end

-- A search typed: the tab starts at its top again
local function ListForget(v, tabId)
    v.scroll[tabId] = nil
end

-- The row of an item scrolled to the top of the list, as far as the list allows (the item a click outside found, FRV-77)
local function ListShowKey(v, key)
    local list = v.list
    local box = list.box
    if not box then return false end
    for _, e in ipairs(list.elements) do
        if e.row and e.row.key == key then
            box:ScrollToOffset(math_max(0, math_min(e.top, box:GetDerivedScrollRange())), true)
            Remember(v)
            return true
        end
    end
    return false
end

-- The row with an id scrolled to the top of the list when it is out of view (a bag item selected on Sell, FRV-733)
function FM.TableShowRow(id, v)
    v = v or T.view
    local list = v.list
    for i, e in ipairs(list.box and list.elements or {}) do
        if e.row and e.row.id == id then
            if i < (list.first or 1) or i > (list.last or 0) then
                list.box:ScrollToOffset(math_max(0, math_min(e.top, list.box:GetDerivedScrollRange())), true)
                Remember(v)
            end
            return
        end
    end
end

-- The row menu's "Change amount" (FRV-626): the pick's number opened in its row, scrolled into view when it is not.
-- Returns whether it opened
local function AmountEditKey(key, v)
    v = v or T.view
    local list = v.list
    local box = list.box
    if not box then return false end
    local function Open()
        local opened = false
        box:ForEachFrame(function(frame)
            local row = frame.row
            if not opened and row and row.key == key and frame.amountCell then
                opened = AmountOpen(frame.amount, row)
                if opened then FillRow(frame, frame.element) end
            end
        end)
        return opened
    end
    for i, e in ipairs(list.elements) do
        if e.row and e.row.key == key then
            if i < (list.first or 1) or i > (list.last or 0) then ListShowKey(v, key) end
            break
        end
    end
    return Open()
end
T.AmountEditKey = AmountEditKey

-- Whether the tab's list is scrolled to its end (Buy asks the AH for more then, FRV-732); also while all of it fits
function T.ListAtEnd(tab, v)
    local list = (v or T.view).list
    if not (list.box and list.tab and list.tab.id == tab.id and list.holder:IsShown()) then return false end
    return (list.last or 0) >= #list.elements
end

-- Handed on to the files after this one
T.CreateList, T.ListUpdate, T.ListShow, T.ListRange, T.ListForget = CreateList, ListUpdate, ListShow, ListRange, ListForget
T.ListShowKey, T.Scroll = ListShowKey, Scroll

local _, ns = ...

-- The window's Battlegrounds tab (FRV-686): what to queue for, the week's Rank Points, a table of the battlegrounds over
-- a period, and the last games. Its numbers and lines are Stats.lua's; Window.lua lists the tab and refreshes it.

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local math_max = math.max
local string_format = string.format
local table_remove = table.remove
local CreateFrame = CreateFrame

local LEFT, WIDTH = 16, 788
local ROW_H = 17
-- Where the advice begins, the least room it has with the Rank Points' line, and what stays free below them for the
-- arrow of the sorted column; the table begins below that, the last games below the table
local ADVICE_TOP, ADVICE_ROOM, ADVICE_GAP = -31, 57, 12
local GAMES_TOP = -130
-- What stays free between those lines, and how many there are about marks, with the height of one
local LINE_GAP, OFFER_LINES, OFFER_H = 6, 2, 12
-- The widths of the columns, in the order of ns.STAT_COLUMNS and ns.GAME_COLUMNS
local STAT_WIDTHS = { 200, 54, 54, 54, 70, 70, 74, 78, 76, 58 }
local GAME_WIDTHS = { 84, 114, 42, 48, 48, 46, 42, 46, 36, 36, 50, 58, 28, 56, 28 }
-- The color of the row of all battlegrounds, its font's own
local TOTAL_COLOR = { 1, 0.82, 0 }
-- The mark of the Call to Arms battleground in the table, right of the longest name
local CALL_ICON, CALL_X, CALL_SIZE = "Interface\\Icons\\Ability_Warrior_BattleShout", 130, 13

-- The period shown, kept until the next login; the queue's switch is a saved option (queueTime)
local period = "week"
-- Whether the reset waits for its confirmation
local confirming = false

--------------------------------------------------------------------------------
-- A table with headers that sort it
--------------------------------------------------------------------------------

-- A column's text in a header or a row: names and times on the left, numbers on the right
local function CreateCell(parent, column, width, x, font)
    local cell = ns.CreateText(parent, font, width - 6)
    cell:SetPoint("LEFT", parent, "LEFT", x + 3, 0)
    cell:SetJustifyH((column.text or column.key == "entered") and "LEFT" or "RIGHT")
    cell:SetWordWrap(false)
    return cell
end

local function CreateRow(parent, columns, widths, index, font)
    local row, x = CreateFrame("Frame", nil, parent), 0
    row.cells = {}
    for i, column in ipairs(columns) do
        row.cells[i] = CreateCell(row, column, widths[i], x, font)
        if column.tip then
            local hover = CreateFrame("Frame", nil, row)
            hover:SetPoint("LEFT", row, "LEFT", x, 0)
            hover:SetSize(widths[i], ROW_H)
            ns.SetTip(hover, function()
                return row.entry and column.tip(row.entry)
            end)
            row.cells[i].hover = hover
        end
        x = x + widths[i]
    end
    row:SetSize(x, ROW_H)
    if index % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.05)
    end
    return row
end

local function SetRow(row, columns, entry, unknown, queue)
    row.entry = entry
    for i, column in ipairs(columns) do
        row.cells[i]:SetText(ns.CellText(column, entry, unknown, queue))
        -- a row is used again for another game or battleground: its color is set each time
        local color = column.color and column.color(entry)
            or column.count and (ns.IsFew(column, entry) and ns.TEXT_COLORS.GREY or row.color)
        if color then
            row.cells[i]:SetTextColor(color[1], color[2], color[3])
        end
    end
end

-- The header row; sort = { index = the column's (nil: the usual order), descending }. A click sorts by its column, the
-- next one the other way round
local function CreateHeader(parent, columns, widths, names, tips, sort)
    local header, x = CreateFrame("Frame", nil, parent), 0
    header.sort, header.buttons = sort, {}
    for i, column in ipairs(columns) do
        local button = CreateFrame("Button", nil, header)
        button:SetSize(widths[i], ROW_H)
        button:SetPoint("LEFT", header, "LEFT", x, 0)
        button.label = CreateCell(button, column, widths[i], 0, "GameFontNormalSmall")
        button.label:SetText(names[column.key])
        button.arrow = button:CreateTexture(nil, "ARTWORK")
        button.arrow:SetAtlas("auctionhouse-ui-sortarrow")
        button.arrow:SetSize(9, 8)
        button.arrow:SetPoint("BOTTOM", button, "TOP", 0, -3)
        ns.SetTip(button, function()
            return tips[column.key]
        end)
        button:SetScript("OnClick", function()
            if sort.index == i then
                sort.descending = not sort.descending
            else
                -- numbers from the highest on, names from A, places from 1
                sort.index, sort.descending = i, not (column.text or column.ascending)
            end
            ns.RefreshWindow()
        end)
        header.buttons[i], x = button, x + widths[i]
    end
    header:SetSize(x, ROW_H)
    return header
end

-- The arrow of the column it is sorted by, turned as the Auction House turns it
local function RefreshHeader(header)
    for i, button in ipairs(header.buttons) do
        button.arrow:SetShown(i == header.sort.index)
        if header.sort.descending then
            button.arrow:SetTexCoord(0, 1, 0, 1)
        else
            button.arrow:SetTexCoord(0, 1, 1, 0)
        end
    end
end

--------------------------------------------------------------------------------
-- The parts of the tab
--------------------------------------------------------------------------------

-- The period, the queue's switch and the reset
local function CreateControls(tab)
    local controls = CreateFrame("Frame", nil, tab)
    controls:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT, 0)
    controls:SetSize(WIDTH, 24)
    controls.periods = {}
    for i, name in ipairs(ns.PERIODS) do
        local radio = CreateFrame("CheckButton", nil, controls, "UIRadioButtonTemplate")
        radio:SetPoint("LEFT", controls, "LEFT", 4 + (i - 1) * 110, 0)
        local label = ns.CreateText(radio, "GameFontHighlightSmall")
        label:SetPoint("LEFT", radio, "RIGHT", 4, 0)
        label:SetText(L.PERIODS[name])
        -- the text can be clicked too
        radio:SetHitRectInsets(0, -80, 0, 0)
        radio:SetScript("OnClick", function()
            period = name
            ns.RefreshWindow()
        end)
        controls.periods[name] = radio
    end
    controls.queue = CreateFrame("CheckButton", nil, controls, "UICheckButtonTemplate")
    controls.queue:SetSize(22, 22)
    controls.queue:SetPoint("LEFT", controls, "LEFT", 350, 0)
    controls.queue.Text:SetFontObject("GameFontHighlightSmall")
    controls.queue.Text:SetText(L.STATS_QUEUE)
    ns.SetTip(controls.queue, function()
        return tab.waitUnknown and L.STATS_QUEUE_TIP .. ". " .. L.STATS_QUEUE_NONE or L.STATS_QUEUE_TIP
    end)
    controls.queue:SetScript("OnClick", function(self)
        ns.SetOption("queueTime", self:GetChecked() and true or false)
    end)
    controls.reset = CreateFrame("Button", nil, controls, "UIPanelButtonTemplate")
    controls.reset:SetSize(130, 22)
    controls.reset:SetPoint("RIGHT")
    controls.reset:SetText(L.STATS_RESET)
    controls.reset:SetScript("OnClick", function()
        confirming = true
        ns.RefreshWindow()
    end)
    return controls
end

-- The mark of the Call to Arms battleground in a row of the table, with its tooltip
local function CreateCallMark(tab, row)
    local mark = CreateFrame("Frame", nil, row)
    mark:SetSize(CALL_SIZE, CALL_SIZE)
    mark:SetPoint("LEFT", row, "LEFT", CALL_X, 0)
    local icon = mark:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture(CALL_ICON)
    ns.SetTip(mark, function()
        return tab.call and ns.CallToArmsTip(tab.call)
    end)
    return mark
end

-- A line about marks to hand in, below the one above it: its tooltip says more, a click shows the way (RefreshOffers)
local function CreateOffer(tab, above)
    local row, blue = CreateFrame("Button", nil, tab), ns.TEXT_COLORS.BLUE
    row:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -LINE_GAP)
    row:SetSize(WIDTH - 4, OFFER_H)
    row.text = ns.CreateText(row, "GameFontHighlightSmall", WIDTH - 4)
    row.text:SetPoint("TOPLEFT")
    row.text:SetTextColor(blue[1], blue[2], blue[3])
    local over = row:CreateTexture(nil, "HIGHLIGHT")
    over:SetAllPoints()
    over:SetColorTexture(1, 1, 1, 0.08)
    row:SetScript("OnClick", function(self)
        ns.ShowWay(ns.TURN_IN_GIVERS[self.context.char.faction])
    end)
    row:SetScript("OnEnter", function(self)
        local offer, shown = self.offer, self.context
        if not offer then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        for i, text in ipairs(ns.OfferTip(offer, shown.char, shown.info.state.play, ns.ItemName,
            ns.QuestTitle(offer.quest), self.others)) do
            GameTooltip:AddLine(text, 1, i == 1 and 0.82 or 1, i == 1 and 0 or 1, true)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    return row
end

-- The question before the reset was answered
local function Answered(yes)
    confirming = false
    if yes then
        ns.ForgetGames()
    end
    ns.RefreshWindow()
end

function ns.CreateStatsTab(tab)
    tab.controls = CreateControls(tab)
    -- in place of the controls while the reset waits for a yes
    tab.confirm = ns.CreateConfirm(tab, WIDTH, L.STATS_KEEP, L.STATS_DELETE, Answered)
    tab.confirm:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT, 0)
    tab.advice = ns.CreateText(tab, "GameFontHighlight", WIDTH - 4)
    tab.advice:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT + 4, ADVICE_TOP)
    tab.offers = {}
    for i = 1, OFFER_LINES do
        tab.offers[i] = CreateOffer(tab, tab.offers[i - 1] or tab.advice)
    end
    tab.pace = ns.CreateText(tab, "GameFontHighlightSmall", WIDTH - 4)

    -- the table and the last games, moved down when the lines above need more room (PlaceBody)
    local body = CreateFrame("Frame", nil, tab)
    body:SetPoint("BOTTOMRIGHT")
    tab.body = body
    tab.header = CreateHeader(body, ns.STAT_COLUMNS, STAT_WIDTHS, L.STATS_COLUMNS, L.STATS_TIPS, {})
    tab.header:SetPoint("TOPLEFT", body, "TOPLEFT", LEFT, 0)
    tab.rows = {}
    for i = 1, #ns.MARKS + 1 do
        -- the last one is the row of all battlegrounds
        local row = CreateRow(body, ns.STAT_COLUMNS, STAT_WIDTHS, i,
            i > #ns.MARKS and "GameFontNormalSmall" or "GameFontHighlightSmall")
        row:SetPoint("TOPLEFT", body, "TOPLEFT", LEFT, -i * ROW_H)
        row.color = i > #ns.MARKS and TOTAL_COLOR or ns.TEXT_COLORS.WHITE
        row.call = CreateCallMark(tab, row)
        ns.SetTip(row, function()
            return row.entry and ns.StatRowTip(row.entry, ns.GetDB().queueTime)
        end)
        tab.rows[i] = row
    end

    local title = ns.CreateText(body, "GameFontNormal")
    title:SetPoint("TOPLEFT", body, "TOPLEFT", LEFT + 4, GAMES_TOP + 22)
    title:SetText(string_format(L.STATS_LAST, ns.LAST_GAMES))
    tab.gamesHeader = CreateHeader(body, ns.GAME_COLUMNS, GAME_WIDTHS, L.GAMES_COLUMNS, L.GAMES_TIPS,
        { index = 1, descending = true })
    tab.gamesHeader:SetPoint("TOPLEFT", body, "TOPLEFT", LEFT, GAMES_TOP)
    local scroll = CreateFrame("ScrollFrame", "ForeverPvPGearingFrameGames", body, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", body, "TOPLEFT", LEFT, GAMES_TOP - ROW_H)
    scroll:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -36, 6)
    tab.content = CreateFrame("Frame", nil, scroll)
    tab.content:SetSize(762, 1)
    scroll:SetScrollChild(tab.content)
    tab.games = {}
    tab.empty = ns.CreateText(body, "GameFontDisable")
    tab.empty:SetPoint("TOPLEFT", body, "TOPLEFT", LEFT + 4, GAMES_TOP - ROW_H - 6)
    tab.empty:SetText(L.GAMES_NONE)
    tab:SetScript("OnHide", function()
        confirming = false
    end)
end

local function RefreshTable(tab, games)
    local queue, sort = ns.GetDB().queueTime, tab.header.sort
    local rows = ns.StatRows(games, ns.PeriodStart(period, ns.Now(), ns.WeekEnd()),
        not ns.GetDB().leaveCapped)
    -- the row of all stays the last
    local total = table_remove(rows)
    tab.waitUnknown = total.games > 0 and not total.wait
    if sort.index then
        ns.SortBy(rows, ns.STAT_COLUMNS[sort.index], sort.descending, queue)
    end
    rows[#rows + 1] = total
    RefreshHeader(tab.header)
    for i, row in ipairs(tab.rows) do
        SetRow(row, ns.STAT_COLUMNS, rows[i], ns.StatUnknown(rows[i]), queue)
        row.call:SetShown(tab.call ~= nil and rows[i].battleground == tab.call.battleground)
    end
end

local function RefreshGames(tab, games)
    local sort = tab.gamesHeader.sort
    local last = ns.SortBy(ns.LastGames(games, ns.LAST_GAMES), ns.GAME_COLUMNS[sort.index], sort.descending)
    RefreshHeader(tab.gamesHeader)
    for i, game in ipairs(last) do
        local row = tab.games[i]
        if not row then
            row = CreateRow(tab.content, ns.GAME_COLUMNS, GAME_WIDTHS, i, "GameFontHighlightSmall")
            row:SetPoint("TOPLEFT", tab.content, "TOPLEFT", 0, -(i - 1) * ROW_H)
            tab.games[i] = row
        end
        SetRow(row, ns.GAME_COLUMNS, game, "")
        row:Show()
    end
    for i = #last + 1, #tab.games do
        tab.games[i]:Hide()
    end
    tab.content:SetHeight(#last * ROW_H + 1)
    tab.empty:SetShown(#last == 0)
end

-- The marks to hand in that the tab names: those of the plan while the aim still lacks Honor (FRV-1167), else none
local function OffersOf(shown)
    local aim = ns.StepToDo(shown.plan)
    -- while items load the plan does not know yet which marks it needs
    return aim and (aim.missing.honor or 0) > 0 and shown.info.loading == 0 and shown.offers or {}
end

-- They stand below the advice on at most two lines, the rest in the last one's tooltip; the Rank Points' line follows
local function RefreshOffers(tab, shown, offers)
    local above = tab.advice
    for i, row in ipairs(tab.offers) do
        local offer = offers[i]
        row.offer, row.others = offer, nil
        row:SetShown(offer ~= nil)
        if offer then
            if i == #tab.offers then
                row.others = { unpack(offers, i + 1) }
            end
            row.context = shown
            row.text:SetText(ns.OfferText(offer, shown.char.faction))
            row:SetHeight(math_max(OFFER_H, row.text:GetStringHeight() or 0))
            above = row
        end
    end
    tab.pace:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -LINE_GAP)
end

-- Put the table below the lines above it, however many they are
local function PlaceBody(tab)
    local lines = (tab.advice:GetStringHeight() or 0) + LINE_GAP + (tab.pace:GetStringHeight() or 0)
    for _, row in ipairs(tab.offers) do
        if row:IsShown() then
            lines = lines + LINE_GAP + math_max(OFFER_H, row.text:GetStringHeight() or 0)
        end
    end
    tab.body:SetPoint("TOPLEFT", tab, "TOPLEFT", 0, ADVICE_TOP - math_max(ADVICE_ROOM, lines) - ADVICE_GAP)
end

-- shown: what the window shows now (Window.lua)
function ns.RefreshStatsTab(tab, shown)
    local games = ns.Games()
    tab.controls:SetShown(not confirming)
    tab.confirm:SetShown(confirming)
    tab.confirm.text:SetText(string_format(L.STATS_CONFIRM, #games))
    for name, radio in pairs(tab.controls.periods) do
        radio:SetChecked(name == period)
    end
    tab.controls.queue:SetChecked(ns.GetDB().queueTime)
    tab.controls.reset:SetEnabled(#games > 0)
    tab.call = ns.CallToArms()
    local offers = OffersOf(shown)
    tab.advice:SetText(ns.QueueAdvice(ns.StepToDo(shown.plan), shown.info.rates, shown.char.rank, shown.info.week,
        tab.call, shown.info.state.play, offers))
    tab.pace:SetText(ns.PaceLine(shown.plan, shown.char.weeks, ns.WeekEnd(), ns.LineContext(shown.info, ns.ItemName)))
    RefreshOffers(tab, shown, offers)
    PlaceBody(tab)
    RefreshTable(tab, games)
    RefreshGames(tab, games)
end

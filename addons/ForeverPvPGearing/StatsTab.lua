local _, ns = ...

-- The window's Battlegrounds tab (FRV-686): what to queue for, the week's Rank Points, a table of the battlegrounds over
-- a period, and the last games. Its numbers and lines are Stats.lua's; Window.lua lists the tab and refreshes it.

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local string_format = string.format
local table_remove = table.remove
local CreateFrame = CreateFrame

local LEFT, WIDTH = 16, 748
local ROW_H = 17
-- Where the table and the last games begin
local TABLE_TOP, GAMES_TOP = -88, -218
-- The widths of the columns, in the order of ns.STAT_COLUMNS and ns.GAME_COLUMNS
local STAT_WIDTHS = { 160, 54, 54, 54, 70, 70, 74, 78, 76, 58 }
local GAME_WIDTHS = { 88, 122, 42, 48, 48, 50, 42, 46, 36, 36, 42, 62, 60 }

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
    for i, column in ipairs(columns) do
        row.cells[i]:SetText(ns.CellText(column, entry, unknown, queue))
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
                -- numbers from the highest on, names from A
                sort.index, sort.descending = i, not column.text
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
        return L.STATS_QUEUE_TIP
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

-- In place of the controls while the reset waits for a yes
local function CreateConfirm(tab)
    local confirm, orange = CreateFrame("Frame", nil, tab), ns.TEXT_COLORS.ORANGE
    confirm:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT, 0)
    confirm:SetSize(WIDTH, 24)
    confirm.text = ns.CreateText(confirm, "GameFontHighlightSmall", 530)
    confirm.text:SetPoint("LEFT", confirm, "LEFT", 4, 0)
    confirm.text:SetTextColor(orange[1], orange[2], orange[3])
    local function Button(text, x, action)
        local button = CreateFrame("Button", nil, confirm, "UIPanelButtonTemplate")
        button:SetSize(100, 22)
        button:SetPoint("RIGHT", confirm, "RIGHT", x, 0)
        button:SetText(text)
        button:SetScript("OnClick", function()
            confirming = false
            action()
            ns.RefreshWindow()
        end)
        return button
    end
    confirm.keep = Button(L.STATS_KEEP, 0, function() end)
    confirm.delete = Button(L.STATS_DELETE, -106, function()
        local char = ns.GetCharacter()
        if char then
            ns.Print(L.STATS_DELETED, ns.ResetGames(char))
            -- the plan's times and marks come from the games
            ns.PlanChanged()
        end
    end)
    return confirm
end

function ns.CreateStatsTab(tab)
    tab.controls, tab.confirm = CreateControls(tab), CreateConfirm(tab)
    tab.advice = ns.CreateText(tab, "GameFontHighlight", WIDTH - 4)
    tab.advice:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT + 4, -31)
    tab.pace = ns.CreateText(tab, "GameFontHighlightSmall", WIDTH - 4)
    tab.pace:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT + 4, -61)

    tab.header = CreateHeader(tab, ns.STAT_COLUMNS, STAT_WIDTHS, L.STATS_COLUMNS, L.STATS_TIPS, {})
    tab.header:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT, TABLE_TOP)
    tab.rows = {}
    for i = 1, #ns.MARKS + 1 do
        -- the last one is the row of all battlegrounds
        local row = CreateRow(tab, ns.STAT_COLUMNS, STAT_WIDTHS, i,
            i > #ns.MARKS and "GameFontNormalSmall" or "GameFontHighlightSmall")
        row:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT, TABLE_TOP - i * ROW_H)
        ns.SetTip(row, function()
            local entry = row.entry
            if not entry or entry.games == 0 then
                return nil
            end
            return string_format(L.STATS_ROW_TIP, entry.draws, entry.left, entry.honor and entry.honor.count or 0,
                entry.games)
        end)
        tab.rows[i] = row
    end

    local title = ns.CreateText(tab, "GameFontNormal")
    title:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT + 4, GAMES_TOP + 22)
    title:SetText(string_format(L.STATS_LAST, ns.LAST_GAMES))
    tab.gamesHeader = CreateHeader(tab, ns.GAME_COLUMNS, GAME_WIDTHS, L.GAMES_COLUMNS, L.GAMES_TIPS,
        { index = 1, descending = true })
    tab.gamesHeader:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT, GAMES_TOP)
    local scroll = CreateFrame("ScrollFrame", "ForeverPvPGearingFrameGames", tab, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT, GAMES_TOP - ROW_H)
    scroll:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", -36, 6)
    tab.content = CreateFrame("Frame", nil, scroll)
    tab.content:SetSize(722, 1)
    scroll:SetScrollChild(tab.content)
    tab.games = {}
    tab.empty = ns.CreateText(tab, "GameFontDisable")
    tab.empty:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT + 4, GAMES_TOP - ROW_H - 6)
    tab.empty:SetText(L.GAMES_NONE)
    tab:SetScript("OnHide", function()
        confirming = false
    end)
end

local function RefreshTable(tab, games)
    local queue, sort = ns.GetDB().queueTime, tab.header.sort
    local rows = ns.StatRows(games, ns.PeriodStart(period, ns.Now(), ns.WeekEnd()))
    -- the row of all stays the last
    local total = table_remove(rows)
    if sort.index then
        ns.SortBy(rows, ns.STAT_COLUMNS[sort.index], sort.descending, queue)
    end
    rows[#rows + 1] = total
    RefreshHeader(tab.header)
    for i, row in ipairs(tab.rows) do
        row.entry = rows[i]
        SetRow(row, ns.STAT_COLUMNS, rows[i], "?", queue)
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
    tab.advice:SetText(ns.QueueAdvice(shown.plan.aim, shown.info.rates, shown.char.rank))
    tab.pace:SetText(ns.PaceLine(shown.plan, shown.char.weeks, ns.WeekEnd(), ns.LineContext(shown.info, ns.ItemName)))
    RefreshTable(tab, games)
    RefreshGames(tab, games)
end

local _, ns = ...

-- The window's Characters tab (FRV-692): a row for each character of the account the AddOn has seen, with its Honor,
-- marks, rank and next reward as saved. A click shows its plan on the Plan tab (ns.ViewCharacter), the row's menu forgets
-- it after a question. The rows and their texts are Characters.lua's; Window.lua lists the tab and refreshes it.

local L = ns.L

local ipairs = ipairs
local type = type
local string_format = string.format
local string_lower = string.lower
local string_upper = string.upper
local table_concat = table.concat
local CreateFrame = CreateFrame

local LEFT, WIDTH, CONTENT_W = 16, 748, 722
local HEADER_TOP, HEADER_H, ROW_H, LINE_H = -30, 17, 48, 14
local MARK_W = 30
-- The columns: where each begins and how wide it is; the marks follow each other
local NAME_X, NAME_W, HONOR_X, HONOR_W, MARKS_X = 4, 150, 158, 58, 220
local RANK_X, RANK_W, AIM_X, AIM_W, SEEN_X, SEEN_W = 350, 84, 442, 206, 652, 70

local COLORS = ns.TEXT_COLORS

-- The character whose removal waits for a yes: { key, name, games }
local forgetting

-- "Hunter": the client's name of a class, and its color code; plain when the client has none
local function ClassName(class)
    return LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]
        or string_upper(class:sub(1, 1)) .. string_lower(class:sub(2))
end

local function InClassColor(text, class)
    local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class or ""]
    return color and color.colorStr and "|c" .. color.colorStr .. text .. "|r" or text
end

-- "Hunter, Alliance", the part that is known; level: "Level 60 Hunter, Alliance"
local function WhoText(char, level)
    local parts = {}
    if ns.CLASS_BITS[char.class or ""] then
        parts[1] = ClassName(char.class)
        if level and type(char.level) == "number" then
            parts[1] = string_format(L.CHARACTERS_LEVEL, char.level, parts[1])
        end
    end
    if type(char.faction) == "string" then
        parts[#parts + 1] = _G["FACTION_" .. string_upper(char.faction)] or char.faction
    end
    return table_concat(parts, ", ")
end

--------------------------------------------------------------------------------
-- A row
--------------------------------------------------------------------------------

local function OpenMenu(row)
    local entry = row.entry
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    MenuUtil.CreateContextMenu(row, function(_, root)
        root:CreateTitle(entry.name)
        if not entry.stale then
            root:CreateButton(L.MENU_CHARACTER_PLAN, function()
                ns.ViewCharacter(entry.key)
            end)
        end
        if not entry.own then
            root:CreateButton(L.MENU_CHARACTER_FORGET, function()
                forgetting = { key = entry.key, name = entry.name,
                    games = type(entry.char.games) == "table" and #entry.char.games or 0 }
                ns.RefreshWindow()
            end)
        end
    end)
end

local function OnRowClick(row, button)
    if not row.entry then
        return
    elseif button == "RightButton" then
        OpenMenu(row)
    elseif not row.entry.stale then
        ns.ViewCharacter(row.entry.key)
    end
end

local function OnRowEnter(row)
    local entry = row.entry
    if not entry then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(InClassColor(entry.name, entry.char.class))
    for _, line in ipairs(ns.CharacterTip(entry, row.cells, WhoText(entry.char, true))) do
        local color = line.warn and COLORS.ORANGE or COLORS.WHITE
        GameTooltip:AddLine(line.text, color[1], color[2], color[3], true)
    end
    GameTooltip:Show()
end

local function CreateRow(parent, index)
    local row = CreateFrame("Button", nil, parent)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetSize(CONTENT_W, ROW_H)
    if index % 2 == 0 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.05)
    end
    local over = row:CreateTexture(nil, "HIGHLIGHT")
    over:SetAllPoints()
    over:SetColorTexture(1, 1, 1, 0.08)
    -- a text of one line, the line-th of its column
    local function Cell(x, width, line, font, right)
        local text = ns.CreateText(row, font, width)
        text:SetPoint("TOPLEFT", row, "TOPLEFT", x, -3 - (line - 1) * LINE_H)
        text:SetJustifyH(right and "RIGHT" or "LEFT")
        text:SetWordWrap(false)
        return text
    end
    row.name = Cell(NAME_X, NAME_W, 1, "GameFontHighlight")
    row.who = Cell(NAME_X, NAME_W, 2, "GameFontDisableSmall")
    row.server = Cell(NAME_X, NAME_W, 3, "GameFontDisableSmall")
    row.honor = Cell(HONOR_X, HONOR_W, 1, "GameFontHighlightSmall", true)
    row.honorOf = Cell(HONOR_X, HONOR_W, 2, "GameFontDisableSmall", true)
    row.marks = {}
    for i in ipairs(ns.MARKS) do
        row.marks[i] = Cell(MARKS_X + (i - 1) * MARK_W, MARK_W - 2, 1, "GameFontHighlightSmall", true)
    end
    row.rank = Cell(RANK_X, RANK_W, 1, "GameFontHighlightSmall", true)
    row.points = Cell(RANK_X, RANK_W, 2, "GameFontDisableSmall", true)
    row.aim = Cell(AIM_X, AIM_W, 1, "GameFontHighlight")
    row.left = Cell(AIM_X, AIM_W, 2, "GameFontHighlightSmall")
    row.values = Cell(AIM_X, AIM_W, 3, "GameFontDisableSmall")
    row.seen = Cell(SEEN_X, SEEN_W, 1, "GameFontHighlightSmall")
    row:SetScript("OnClick", OnRowClick)
    row:SetScript("OnEnter", OnRowEnter)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    return row
end

-- A number, orange when it is a warning
local function SetNumber(text, number, warn)
    local color = warn and COLORS.ORANGE or COLORS.WHITE
    text:SetText(number or "")
    text:SetTextColor(color[1], color[2], color[3])
end

local function SetRow(row, entry)
    local cells = ns.CharacterCells(entry, ns.Now(), ns.ItemName)
    row.entry, row.cells = entry, cells
    row.name:SetText(InClassColor(entry.name, entry.char.class))
    row.who:SetText(WhoText(entry.char))
    row.server:SetText(string_format(L.CHARACTERS_SERVER, entry.server))
    SetNumber(row.honor, cells.honor, cells.honorFull)
    row.honorOf:SetText(cells.honorOf or "")
    for i, text in ipairs(row.marks) do
        local mark = cells.marks[i]
        SetNumber(text, mark and mark.text, mark and mark.full)
    end
    row.rank:SetText(cells.rank or "")
    row.points:SetText(cells.points or "")
    row.aim:SetText(cells.aim or "")
    row.left:SetText(cells.left or "")
    row.values:SetText(cells.values or "")
    row.seen:SetText(cells.seen)
end

--------------------------------------------------------------------------------
-- The tab
--------------------------------------------------------------------------------

local function CreateHeader(tab)
    local header = CreateFrame("Frame", nil, tab)
    header:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT, HEADER_TOP)
    header:SetSize(CONTENT_W, HEADER_H)
    local function Label(x, width, name, tip, right)
        local label = CreateFrame("Frame", nil, header)
        label:SetPoint("LEFT", header, "LEFT", x, 0)
        label:SetSize(width, HEADER_H)
        local text = ns.CreateText(label, "GameFontNormalSmall", width)
        text:SetPoint("LEFT")
        text:SetJustifyH(right and "RIGHT" or "LEFT")
        text:SetWordWrap(false)
        text:SetText(name)
        ns.SetTip(label, function()
            return tip
        end)
    end
    Label(NAME_X, NAME_W, L.CHARACTERS_COLUMNS.name, L.CHARACTERS_TIPS.name)
    Label(HONOR_X, HONOR_W, L.CHARACTERS_COLUMNS.honor, L.CHARACTERS_TIPS.honor, true)
    for i, mark in ipairs(ns.MARKS) do
        Label(MARKS_X + (i - 1) * MARK_W, MARK_W - 2, L.BATTLEGROUNDS_SHORT[mark.battleground],
            string_format(L.CHARACTERS_TIPS.marks, L.BATTLEGROUNDS[mark.battleground]), true)
    end
    Label(RANK_X, RANK_W, L.CHARACTERS_COLUMNS.rank, L.CHARACTERS_TIPS.rank, true)
    Label(AIM_X, AIM_W, L.CHARACTERS_COLUMNS.aim, L.CHARACTERS_TIPS.aim)
    Label(SEEN_X, SEEN_W, L.CHARACTERS_COLUMNS.seen, L.CHARACTERS_TIPS.seen)
end

-- The question before a character is forgotten was answered
local function Answered(yes)
    local asked = forgetting
    forgetting = nil
    if yes and asked and ns.ForgetCharacter(ns.GetStore().characters, asked.key, ns.GetCharacter()) then
        ns.Print(L.CHARACTERS_FORGOTTEN, asked.name)
    end
    ns.RefreshWindow()
end

function ns.CreateCharactersTab(tab)
    tab.hint = ns.CreateText(tab, "GameFontHighlightSmall", WIDTH - 8)
    tab.hint:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT + 4, -6)
    tab.hint:SetText(L.CHARACTERS_HINT)
    tab.confirm = ns.CreateConfirm(tab, WIDTH, L.CHARACTERS_KEEP, L.CHARACTERS_FORGET, Answered)
    tab.confirm:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT, 0)
    CreateHeader(tab)
    local scroll, content = ns.CreateScroll(tab, "ForeverPvPGearingFrameCharacters", CONTENT_W)
    scroll:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT, HEADER_TOP - HEADER_H - 2)
    scroll:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", LEFT, 6)
    tab.content, tab.rows = content, {}
    tab:SetScript("OnHide", function()
        forgetting = nil
    end)
end

function ns.RefreshCharactersTab(tab)
    local entries = ns.CharacterRows(ns.GetStore().characters, ns.GetCharacter(), ns.GetDBOf, ns.PlanOf)
    tab.hint:SetShown(forgetting == nil)
    tab.confirm:SetShown(forgetting ~= nil)
    if forgetting then
        tab.confirm.text:SetText(string_format(L.CHARACTERS_CONFIRM, forgetting.name, forgetting.games))
    end
    for i, entry in ipairs(entries) do
        local row = tab.rows[i]
        if not row then
            row = CreateRow(tab.content, i)
            row:SetPoint("TOPLEFT", tab.content, "TOPLEFT", 0, -(i - 1) * ROW_H)
            tab.rows[i] = row
        end
        SetRow(row, entry)
        row:Show()
    end
    for i = #entries + 1, #tab.rows do
        tab.rows[i].entry = nil
        tab.rows[i]:Hide()
    end
    tab.content:SetHeight(#entries * ROW_H + 1)
end

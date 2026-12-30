local _, ns = ...

-- The window's Quests tab (FRV-1166): every PvP quest of the character that is played, in groups, each readable without
-- a click. A click on one shows the way to who has it, Shift+click links it, a click on a closed line opens it. The rows
-- are Quests.lua's; Window.lua lists the tab and refreshes it.

local L = ns.L

local ipairs = ipairs
local math_max = math.max
local CreateFrame = CreateFrame

local LEFT, WIDTH, CONTENT_W = 16, 788, 762
local LIST_TOP = -26
-- A row: its name with the reward beside it, and below them what to do with the state on the right
local NAME_X, NAME_W, REWARD_X, REWARD_W = 14, 226, 246, 510
local LINE_W, STATE_X, STATE_W = 560, 580, 176
local HEADER_H, CLOSED_H, PAD, LINE_H = 24, 18, 4, 13

local COLORS = ns.TEXT_COLORS
-- A row's state by its kind
local KIND_COLORS = { ready = COLORS.GREEN, on = COLORS.YELLOW, take = COLORS.WHITE }

-- The closed lines the player opened: { [their key] = true }, until the window closes
local opened = {}

-- The window closes (Window.lua): the lines close with it
function ns.CloseQuestLines()
    opened = {}
end

local function OnRowClick(row)
    local entry = row.entry
    if entry and entry.closed then
        opened[entry.closed] = not opened[entry.closed]
        ns.RefreshWindow()
    elseif entry and entry.quest and IsModifiedClick("CHATLINK") then
        ns.LinkQuest(entry.quest)
    elseif entry and entry.npc then
        ns.ShowWay(entry.npc)
    end
end

local function OnRowEnter(row)
    local entry = row.entry
    if not (entry and entry.quest) then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(row.name:GetText())
    for _, text in ipairs({ entry.note or "", L.QUEST_TIP }) do
        if text ~= "" then
            GameTooltip:AddLine(text, 1, 1, 1, true)
        end
    end
    GameTooltip:Show()
end

local function CreateRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetWidth(CONTENT_W)
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    row.stripe:SetColorTexture(1, 1, 1, 0.05)
    row.over = row:CreateTexture(nil, "HIGHLIGHT")
    row.over:SetAllPoints()
    row.over:SetColorTexture(1, 1, 1, 0.08)
    row.header = ns.CreateText(row, "GameFontNormal")
    row.header:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 4, 4)
    row.name = ns.CreateText(row, "GameFontHighlight", NAME_W)
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", NAME_X, -PAD)
    row.reward = ns.CreateText(row, "GameFontNormalSmall", REWARD_W)
    row.reward:SetPoint("TOPLEFT", row, "TOPLEFT", REWARD_X, -PAD - 1)
    row.reward:SetJustifyH("RIGHT")
    row.todo = ns.CreateText(row, "GameFontHighlightSmall", LINE_W)
    row.state = ns.CreateText(row, "GameFontHighlightSmall", STATE_W)
    row.state:SetJustifyH("RIGHT")
    row:SetScript("OnClick", OnRowClick)
    row:SetScript("OnEnter", OnRowEnter)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    return row
end

-- Fill a row with a group's heading, a closed line or a quest; returns its height
local function SetRow(row, entry, faction, striped)
    row.entry = entry
    row.stripe:SetShown(entry.quest ~= nil and striped)
    row:EnableMouse(entry.quest ~= nil or entry.closed ~= nil)
    local sign = entry.closed and (opened[entry.closed] and "- " or "+ ") or ""
    row.header:SetText(entry.header and sign .. entry.header or "")
    for _, text in ipairs({ row.reward, row.todo, row.state }) do
        text:SetShown(entry.quest ~= nil)
    end
    row.name:SetShown(not entry.header)
    if entry.header then
        return HEADER_H
    elseif entry.text then
        row.name:SetText(sign .. entry.text)
        return CLOSED_H
    end
    row.name:SetText(ns.QuestTitle(entry.quest) or entry.name)
    row.reward:SetText(ns.RewardText(entry.reward, faction, ns.ItemName))
    row.todo:SetText(entry.line)
    row.state:SetText(entry.state)
    local color = KIND_COLORS[entry.kind] or COLORS.GREY
    row.state:SetTextColor(color[1], color[2], color[3])
    -- a long name or reward takes a second line, and so can the line below them
    local top = math_max(LINE_H, row.name:GetStringHeight() or 0, row.reward:GetStringHeight() or 0) + PAD + 2
    row.todo:SetPoint("TOPLEFT", row, "TOPLEFT", NAME_X, -top)
    row.state:SetPoint("TOPLEFT", row, "TOPLEFT", STATE_X, -top)
    return top + math_max(LINE_H, row.todo:GetStringHeight() or 0, row.state:GetStringHeight() or 0) + PAD
end

function ns.CreateQuestsTab(tab)
    tab.hint = ns.CreateText(tab, "GameFontHighlightSmall", WIDTH - 8)
    tab.hint:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT + 4, -6)
    tab.hint:SetText(L.QUESTS_HINT)
    local scroll, content = ns.CreateScroll(tab, "ForeverPvPGearingFrameQuests", CONTENT_W)
    scroll:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT, LIST_TOP)
    scroll:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", LEFT, 6)
    tab.content, tab.rows = content, {}
end

-- What the rows are made of, for the character that is played
local function Input(shown)
    local char, weekEnd = shown.char, ns.WeekEnd()
    local rewards = ns.GetStore().rewards
    return { char = char, weekEnd = weekEnd, season = ns.SeasonWeek(weekEnd), rewards = type(rewards) == "table"
        and rewards or {}, held = ns.GameReading(char).marks, needs = shown.offers.kept or {}, State = ns.QuestState,
        Done = ns.IsQuestDone, Progress = ns.QuestProgress, Standing = ns.StandingWith }
end

-- shown: what the window shows now (Window.lua)
function ns.RefreshQuestsTab(tab, shown)
    local entries = {}
    local function Add(rows)
        for _, row in ipairs(rows) do
            entries[#entries + 1] = row
            if row.closed and opened[row.closed] then
                Add(row.rows)
            end
        end
    end
    for _, group in ipairs(ns.QuestGroups(Input(shown))) do
        entries[#entries + 1] = group
        if not group.closed or opened[group.closed] then
            Add(group.rows)
        end
    end
    local y, striped = 0, false
    for i, entry in ipairs(entries) do
        local row = tab.rows[i]
        if not row then
            row = CreateRow(tab.content)
            tab.rows[i] = row
        end
        striped = entry.quest ~= nil and not striped
        local height = SetRow(row, entry, shown.char.faction, striped)
        row:SetHeight(height)
        row:SetPoint("TOPLEFT", tab.content, "TOPLEFT", 0, -y)
        row:Show()
        y = y + height
    end
    for i = #entries + 1, #tab.rows do
        tab.rows[i].entry = nil
        tab.rows[i]:Hide()
    end
    tab.content:SetHeight(math_max(1, y))
end

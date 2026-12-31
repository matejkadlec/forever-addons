local _, ns = ...

-- The plan window (FRV-681): a status bar (Honor against its cap, rank, marks), the list of the plan on the left (the
-- aim, the steps after it, the picks not bought with Honor, the rewards owned, those left out) and the selected reward
-- on the right. Opened by /fpg, the key binding and the Jim's Forever AddOns menu. It only draws what Planner.lua and
-- Advice.lua say and holds nothing protected, so it may open in a fight. Tabs: one entry of TABS each; the
-- Battlegrounds tab is StatsTab.lua, the Quests tab QuestsTab.lua, the Characters tab CharactersTab.lua, the Enchants tab
-- and the enchants of the selected reward's slot EnchantsTab.lua. The Plan tab also shows the plan of another character, read only (FRV-692).

local L = ns.L

local ipairs = ipairs
local math_max = math.max
local math_min = math.min
local pairs = pairs
local pcall = pcall
local type = type
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort
local CreateFrame = CreateFrame

local FRAME_NAME = "ForeverPvPGearingFrame"
local W, H = 820, 560
-- The content of a tab, below the status bar
local TOP, BOTTOM = -98, 12
local LIST_W = 400
local ROW_H, HEADER_H, ICON = 36, 24, 28
local BAR_H = 16
-- The width of a row's name and note
local NOTE_W = LIST_W - 92
-- What a pick adds, right of its name, and the height of a row that also names the vendor
local GAIN_W, PLACE_ROW_H = 56, 50

local ORANGE, RED, GREY = ns.TEXT_COLORS.ORANGE, ns.TEXT_COLORS.RED, ns.TEXT_COLORS.GREY
local GREEN = ns.TEXT_COLORS.GREEN
-- The parts of Widgets.lua
local Text, CreateBar, SetBar, SetTip, SetItemIcon = ns.CreateText, ns.CreateBar, ns.SetBar, ns.SetTip, ns.SetItemIcon

local frame
-- The reward the player clicked, nil: the aim
local selected
-- The key of the other character whose plan the Plan tab shows, nil: the one that is played
local viewed
-- Whether the picks that are not worth it are shown, until the window closes
local othersOpen = false
-- What the window shows now: { plan, info, char, status, offers = ns.MarkOffers, held, level, other = the name of a
-- character that is not played }, or { note } in place of a plan
local shown = {}

local Refresh

--------------------------------------------------------------------------------
-- Small parts
--------------------------------------------------------------------------------

local function Points(gain)
    return string_format("%.1f", gain)
end

local function WeightsText(weights)
    return string_format(weights.scale and L.WINDOW_WEIGHTS_PAWN or L.WINDOW_WEIGHTS_BUILT_IN, weights.text)
end

--------------------------------------------------------------------------------
-- The status bar
--------------------------------------------------------------------------------

local function CreateStatus(f)
    local status = CreateFrame("Frame", nil, f)
    status:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -32)
    status:SetSize(W - 32, 60)
    status.honor = CreateBar(status, 362, BAR_H, ns.BAR_COLORS.honor)
    status.honor:SetPoint("TOPLEFT")
    SetTip(status.honor, function()
        return shown.status and shown.status.honorFull and L.WINDOW_HONOR_FULL
    end)
    status.rank = CreateBar(status, 362, BAR_H, ns.BAR_COLORS.rank)
    status.rank:SetPoint("TOPRIGHT")
    status.marks = {}
    for i, mark in ipairs(ns.MARKS) do
        local cell = CreateFrame("Frame", nil, status)
        cell:SetSize(180, 22)
        cell:SetPoint("TOPLEFT", status, "TOPLEFT", (i - 1) * 187, -26)
        cell.icon = cell:CreateTexture(nil, "ARTWORK")
        cell.icon:SetSize(20, 20)
        cell.icon:SetPoint("LEFT")
        cell.text = Text(cell, "GameFontHighlightSmall", 155)
        cell.text:SetPoint("LEFT", cell.icon, "RIGHT", 5, 0)
        SetItemIcon(cell.icon, mark.item)
        SetTip(cell, function()
            local full = shown.status and shown.status.marks[i].full
            local text = full and string_format(L.WINDOW_MARKS_FULL, ns.MAX_MARKS)
            if full and shown.plan and shown.info.loading == 0 then
                return text .. ". " .. ns.FullMarkText(shown.status.marks[i], shown.offers, shown.char)
            end
            return text
        end)
        status.marks[i] = cell
    end
    return status
end

local function RefreshStatus(bar, status)
    local honor = L.WINDOW_HONOR_UNKNOWN
    if status.honor and (status.honorCap or 0) > 0 then
        honor = string_format(L.WINDOW_HONOR, ns.Thousands(status.honor), ns.Thousands(status.honorCap))
    elseif status.honor then
        honor = string_format(L.WINDOW_HONOR_ONLY, ns.Thousands(status.honor))
    end
    SetBar(bar.honor, status.honor, status.honorCap, honor, status.honorFull)
    local rank = status.rank
    if rank and (rank.needed or 0) > 0 then
        SetBar(bar.rank, rank.points, rank.needed, string_format(L.WINDOW_RANK, rank.level, ns.Thousands(rank.points),
            ns.Thousands(rank.needed)))
    elseif rank then
        SetBar(bar.rank, 1, 1, string_format(L.WINDOW_RANK_ONLY, rank.level, ns.Thousands(rank.total)))
    else
        SetBar(bar.rank, 0, 1, L.WINDOW_RANK_UNKNOWN)
    end
    for i, mark in ipairs(status.marks) do
        local text = bar.marks[i].text
        text:SetText(L.BATTLEGROUNDS[mark.battleground] .. ": " .. string_format(L.WINDOW_MARKS, mark.count,
            ns.MAX_MARKS))
        if mark.full then
            text:SetTextColor(ORANGE[1], ORANGE[2], ORANGE[3])
        else
            text:SetTextColor(1, 1, 1)
        end
    end
end

--------------------------------------------------------------------------------
-- The list
--------------------------------------------------------------------------------

-- The lines of the list, top to bottom: { header }, { text, color, way = the NPC a click shows the way to, quests = a
-- click opens the Quests tab, toPicks = a click scrolls to the line with picks = true, fold = a click shows or hides the
-- picks that are not worth it, tip = the lines of its tooltip } or an item's row { id, step (nil: not in the plan),
-- part = its own price and rank in the step,
-- first = the step's first row, number = its place in the plan, pinned, owned, skipped, pick = the entry of a pick not
-- bought with Honor, beaten = the entry of the pick that is better than this reward }

-- The picks to get, a heading for each source, and folded those that are not worth it for this character
local function AddPickLines(Add)
    for i, group in ipairs(ns.PickGroups(shown.plan)) do
        local real, text = group.source == "real" and shown.status.real, L.WINDOW_PICKS[group.source]
        if real then
            text = string_format(L.WINDOW_PICKS_REALS, (real.cap or 0) > 0 and string_format(L.WINDOW_NEEDS, real.amount,
                real.cap) or real.amount)
        end
        Add({ header = text, picks = i == 1 })
        if real and real.full then
            Add({ text = L.WINDOW_REALS_FULL, color = ORANGE })
        end
        for _, entry in ipairs(group.entries) do
            Add({ id = entry.id, pick = entry })
        end
    end
    local others = ns.OtherPicks(shown.plan)
    if #others > 0 then
        Add({ text = (othersOpen and "- " or "+ ") .. string_format(L.WINDOW_PICKS_OTHER, #others), color = GREY,
            fold = true, tip = { L.WINDOW_PICKS_OTHER_TIP } })
        for _, entry in ipairs(othersOpen and others or {}) do
            Add({ id = entry.id, pick = entry })
        end
    end
end

local function ListLines()
    local lines, plan, char = {}, shown.plan, shown.char
    local function Add(line)
        lines[#lines + 1] = line
    end
    local function AddStep(step, number)
        for i, id in ipairs(step.items) do
            Add({ id = id, step = step, part = step.each[i], first = i == 1, number = number })
        end
    end
    -- the ways and the Quests tab are for the character that is played; the last line of tip says what a click does
    local function AddTask(line, tip)
        if shown.other then
            line.way, line.quests = nil, nil
            tip[#tip] = nil
        end
        line.tip = tip
        Add(line)
    end
    -- while items load the plan does not know yet which marks it needs
    local play, offers = shown.info.state.play, shown.info.loading == 0 and shown.offers or {}
    local marks, others = shown.info.loading == 0 and ns.MarkTasks(shown.status, offers, char) or {}, {}
    -- the marks to hand in now are told below the aim, what is left without an offer or an aim further down
    local function AddMarks(list)
        for _, task in ipairs(list) do
            local line = { text = task.text, color = task.full and ORANGE or nil }
            if task.offer then
                line.way = ns.TURN_IN_GIVERS[char.faction]
                AddTask(line, ns.OfferTip(task.offer, char, play, ns.ItemName, ns.QuestTitle(task.offer.quest)))
            else
                Add(line)
            end
        end
    end
    local function AddTop()
        local text, tip = ns.PicksTop(plan, ns.ItemName)
        if text then
            Add({ text = text, color = GREEN, tip = tip, toPicks = true })
        end
    end
    if plan.aim then
        local now, step = {}, ns.StepToDo(plan)
        for _, task in ipairs(marks) do
            local list = task.offer and now or others
            list[#list + 1] = task
        end
        Add({ header = char.pin and plan.aim.why == "pinned" and L.WINDOW_AIM_PINNED or ns.AimHeader(plan.aim) })
        AddStep(plan.aim)
        Add({ text = ns.StepLine(step, ns.LineContext(shown.info, ns.ItemName)) })
        AddTop()
        local fastest, tip = ns.FastestLine(play, step, offers), ns.WaysTip(play)
        if fastest then
            Add({ text = fastest, tip = #tip > 0 and tip or nil })
        end
        AddMarks(now)
    else
        others = marks
        Add({ header = L.WINDOW_AIM })
        Add({ text = L.WINDOW_ALL_OWNED })
        AddTop()
    end
    if shown.info.loading > 0 then
        Add({ text = string_format(L.WINDOW_LOADING, shown.info.loading), color = GREY })
    end
    local week = shown.info.week
    if week or #others > 0 then
        Add({ header = L.WINDOW_TASKS })
        if week then
            AddTask({ text = ns.WeekTask(week), quests = true }, ns.WeekTip(week, ns.GetStore().rewards, char.faction,
                ns.ItemName, char.honorPerk))
        end
        AddMarks(others)
    end
    -- the first step is the aim unless something is bought before it
    local from = plan.steps[1] and plan.steps[1].aim and 2 or 1
    if plan.steps[from] then
        Add({ header = L.WINDOW_NEXT })
        for i = from, #plan.steps do
            AddStep(plan.steps[i], i)
        end
    end
    AddPickLines(Add)
    local picks = { get = {}, owned = {}, done = {}, skipped = {} }
    for _, entry in ipairs(plan.picks) do
        picks[entry.state][#picks[entry.state] + 1] = entry
    end
    local place, owned, skipped = {}, {}, {}
    for i, slot in ipairs(ns.SLOT_ORDER) do
        place[slot] = i
    end
    local function BySlot(a, b)
        local placeA, placeB = place[ns.SlotOf(a)] or 0, place[ns.SlotOf(b)] or 0
        return placeA < placeB or (placeA == placeB and a < b)
    end
    for id in pairs(shown.held) do
        if ns.ITEMS[id] then
            owned[#owned + 1] = id
        end
    end
    for id in pairs(type(char.skip) == "table" and char.skip or {}) do
        if ns.ITEMS[id] then
            skipped[#skipped + 1] = id
        end
    end
    local picked, beaten = {}, {}
    for state, list in pairs({ owned = owned, done = owned, skipped = skipped }) do
        for _, entry in ipairs(picks[state]) do
            picked[entry.id], list[#list + 1] = entry, entry.id
        end
    end
    for _, entry in ipairs(plan.beaten) do
        beaten[entry.id], skipped[#skipped + 1] = entry.pick, entry.id
    end
    for _, group in ipairs({ { owned, L.WINDOW_DONE, "owned" }, { skipped, L.WINDOW_SKIPPED, "skipped" } }) do
        if #group[1] > 0 then
            table_sort(group[1], BySlot)
            Add({ header = group[2] })
            for _, id in ipairs(group[1]) do
                Add({ id = id, first = true, [group[3]] = true, pick = picked[id], beaten = beaten[id] })
            end
        end
    end
    return lines
end

-- The second line of a row: the slot, then the item's own rank and price; short: the price in its short form
local function RowNote(line, short)
    local parts = { ns.SlotText(line.id) }
    if line.pick and line.pick.why and line.pick.why.kind ~= "effect" then
        parts[2] = ns.PickWhyText(line.pick, ns.ItemName)
    elseif line.pick and line.pick.state == "get" then
        parts[2] = ns.PickLeft(line.pick, ns.ItemName)
    elseif line.pick and line.pick.state == "done" then
        parts[2] = ns.PickLeft(line.pick, ns.ItemName)
    elseif line.beaten then
        parts[2] = ns.BetterText(line.beaten, ns.ItemName)
    end
    if line.part then
        if line.part.rank > 0 then
            parts[#parts + 1] = string_format(L.WINDOW_ROW_RANK, line.part.rank)
        end
        local price = (short and ns.ShortPriceText or ns.PriceText)(line.part.price)
        parts[#parts + 1] = price ~= "" and price or L.WINDOW_ROW_FREE
    end
    if line.step and ns.BLUE_OF[line.id] then
        parts[1] = parts[1] .. " " .. L.WINDOW_ROW_SEAL
    end
    return table_concat(parts, ", ")
end

local function OpenRowMenu(row)
    local line = row.line
    if line.owned or shown.other or not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    local id = line.id
    MenuUtil.CreateContextMenu(row, function(_, root)
        root:CreateTitle(ns.ItemName(id))
        local function Entry(text, action)
            root:CreateButton(text, function()
                action()
                Refresh()
            end)
        end
        if line.pick then
            Entry(line.skipped and L.MENU_PICK_UNSKIP or L.MENU_PICK_SKIP, function()
                ns.SetSkipped(id, not line.skipped)
            end)
            return
        elseif shown.char and shown.char.pin == id then
            Entry(L.MENU_UNPIN, function() ns.SetPin(nil) end)
        else
            Entry(L.MENU_PIN, function() ns.SetPin(id) end)
        end
        if line.skipped and not line.beaten then
            Entry(L.MENU_UNSKIP, function() ns.SetSkipped(id, false) end)
        else
            Entry(L.MENU_SKIP, function() ns.SetSkipped(id, true) end)
        end
    end)
end

local function OnRowClick(row, button)
    if row.line and row.line.way and button == "LeftButton" then
        ns.ShowWay(row.line.way)
        return
    elseif row.line and row.line.quests and button == "LeftButton" then
        ns.ShowQuestsTab()
        return
    elseif row.line and row.line.fold then
        othersOpen = not othersOpen
        Refresh()
        return
    elseif row.line and row.line.toPicks then
        local tab = frame.pages[1]
        tab.scroll:SetVerticalScroll(math_min(tab.picksAt or 0, tab.scroll:GetVerticalScrollRange() or 0))
        return
    elseif not row.line or not row.line.id then
        return
    elseif button == "RightButton" then
        OpenRowMenu(row)
        return
    end
    if IsModifiedClick() then
        local item = ns.KnownItem(row.line.id)
        if item and item.link then
            -- the game's own clicks: Shift puts the link in the chat, Ctrl opens the Dressing Room
            HandleModifiedItemClick(item.link)
        end
        return
    end
    selected = row.line.id
    Refresh()
end

-- The item's own tooltip, and below it why its step stands there; or a text's lines
local function OnRowEnter(row)
    local line = row.line
    if line and line.tip then
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        for i, text in ipairs(line.tip) do
            GameTooltip:AddLine(text, 1, i == 1 and 0.82 or 1, i == 1 and 0 or 1, true)
        end
        GameTooltip:Show()
        return
    elseif not (line and line.id) then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(line.id)
    local reason = line.step and ns.StepReason(line.step, shown.level)
    local pick = line.pick and line.pick.state == "get" and line.pick
    local text = reason and string_format(L.WINDOW_WHY, reason)
        or pick and ns.PickLine(pick, ns.ItemName)
        or line.beaten and ns.BetterText(line.beaten, ns.ItemName)
    if text then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(text, 1, 1, 0, true)
    end
    for _, way in ipairs(pick and ns.StandingWays(pick, shown.char.faction, ns.Games(shown.char)) or {}) do
        GameTooltip:AddLine(way, 1, 1, 1, true)
    end
    GameTooltip:Show()
end

local function CreateRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetWidth(LIST_W - 30)
    row.mark = row:CreateTexture(nil, "BACKGROUND")
    row.mark:SetAllPoints()
    row.mark:SetColorTexture(1, 0.82, 0, 0.15)
    local over = row:CreateTexture(nil, "HIGHLIGHT")
    over:SetAllPoints()
    over:SetColorTexture(1, 1, 1, 0.08)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ICON, ICON)
    row.icon:SetPoint("TOPLEFT", row, "TOPLEFT", 22, -4)
    row.number = Text(row, "GameFontDisableSmall", 20)
    row.number:SetPoint("LEFT", row, "LEFT", 2, 0)
    row.name = Text(row, "GameFontHighlight", NOTE_W)
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 0)
    row.name:SetWordWrap(false)
    row.note = Text(row, "GameFontDisableSmall", NOTE_W)
    row.note:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, 0)
    row.note:SetWordWrap(false)
    -- of a pick: what it adds, and who sells it below the note
    row.gain = Text(row, "GameFontHighlight", GAIN_W)
    row.gain:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -4)
    row.gain:SetJustifyH("RIGHT")
    row.gain:SetTextColor(GREEN[1], GREEN[2], GREEN[3])
    row.place = Text(row, "GameFontDisableSmall", NOTE_W)
    row.place:SetPoint("TOPLEFT", row.note, "BOTTOMLEFT", 0, -2)
    row.place:SetWordWrap(false)
    row.header = Text(row, "GameFontNormal")
    row.header:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 2, 4)
    row.text = Text(row, "GameFontHighlightSmall", LIST_W - 40)
    row.text:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -4)
    row:SetScript("OnClick", OnRowClick)
    row:SetScript("OnEnter", OnRowEnter)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    return row
end

-- Set the first of these texts that fits in a row's line, else the last
local function SetFitting(text, forms)
    for _, form in ipairs(forms) do
        text:SetText(form)
        if text:GetUnboundedStringWidth() <= NOTE_W then
            return
        end
    end
end

-- Fill a row with a line of the list; returns its height
local function SetRow(row, line)
    row.line = line
    local item = line.id ~= nil
    for _, part in ipairs({ row.icon, row.name, row.note }) do
        part:SetShown(item)
    end
    local pick = item and line.pick and line.pick.state == "get" and line.pick
    local gain = pick and not pick.why and string_format(L.WINDOW_ROW_GAIN, Points(pick.gain)) or ""
    local standing = pick and (not pick.why or pick.why.kind == "effect") and pick.progress.source == "reputation"
    row.gain:SetText(gain)
    row.name:SetWidth(gain ~= "" and NOTE_W - GAIN_W or NOTE_W)
    row.place:SetShown(standing == true)
    row:EnableMouse(item or line.way ~= nil or line.tip ~= nil)
    row.mark:SetShown(item and line.id == selected)
    row.number:SetText(line.first and line.number and line.number .. "." or "")
    row.header:SetText(line.header or "")
    row.text:SetText(line.text or "")
    if item then
        SetItemIcon(row.icon, line.id)
        row.icon:SetDesaturated(line.skipped == true or (pick and pick.why and not standing) == true)
        row.name:SetText(ns.ItemName(line.id))
        if standing then
            local notes, places = ns.StandingLines(pick, shown.char.faction)
            SetFitting(row.note, notes)
            SetFitting(row.place, places)
            return PLACE_ROW_H
        end
        row.note:SetText(RowNote(line))
        -- a weapon's rank and price can be too long
        if line.part and row.note:GetUnboundedStringWidth() > NOTE_W then
            row.note:SetText(RowNote(line, true))
        end
        return ROW_H
    elseif line.header then
        return HEADER_H
    end
    local color = line.color or { 1, 1, 1 }
    row.text:SetTextColor(color[1], color[2], color[3])
    return row.text:GetStringHeight() + 10
end

local function RefreshList(tab)
    local y = 0
    local lines = ListLines()
    for i, line in ipairs(lines) do
        local row = tab.rows[i]
        if not row then
            row = CreateRow(tab.content)
            tab.rows[i] = row
        end
        if line.picks then
            tab.picksAt = y
        end
        local height = SetRow(row, line)
        row:SetHeight(height)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", tab.content, "TOPLEFT", 0, -y)
        row:Show()
        y = y + height
    end
    for i = #lines + 1, #tab.rows do
        tab.rows[i].line = nil
        tab.rows[i]:Hide()
    end
    tab.content:SetHeight(math_max(1, y))
end

--------------------------------------------------------------------------------
-- The selected reward
--------------------------------------------------------------------------------

-- The step of the plan an item is in and the steps before it; the aim's before the list's
local function StepOf(id)
    local plan = shown.plan
    for _, item in ipairs(plan.aim and plan.aim.items or {}) do
        if item == id then
            return plan.aim, {}
        end
    end
    local before = {}
    for _, step in ipairs(plan.steps) do
        for _, item in ipairs(step.items) do
            if item == id then
                return step, before
            end
        end
        before[#before + 1] = step
    end
    return nil, {}
end

-- The entry of a pick not bought with Honor, and that of the pick a reward left the plan for
local function PickOf(id)
    local pick, better
    for _, entry in ipairs(shown.plan.picks) do
        pick = entry.id == id and entry or pick
    end
    for _, entry in ipairs(shown.plan.others) do
        pick = entry.id == id and entry or pick
    end
    for _, beaten in ipairs(shown.plan.beaten) do
        better = beaten.id == id and beaten.pick or better
    end
    return pick, better
end

-- The texts of a selected pick
local function PickLines(pick)
    local lines = {}
    local function Add(text, color)
        lines[#lines + 1] = { text = text, color = color }
    end
    if pick.state == "owned" then
        Add(L.WINDOW_OWNED)
        return lines
    elseif pick.state == "skipped" then
        Add(shown.other and L.WINDOW_OTHER_SKIPPED or L.WINDOW_IS_SKIPPED)
    elseif pick.why then
        Add(string_format(pick.why.kind == "effect" and L.WINDOW_PICK_EFFECT or L.WINDOW_PICK_WHY,
            ns.PickWhyText(pick, ns.ItemName)))
    elseif pick.state == "get" then
        Add(string_format(L.WINDOW_GAIN, Points(pick.gain), WeightsText(shown.info.weights)))
        for _, beaten in ipairs(shown.plan.beaten) do
            if beaten.pick == pick then
                Add(string_format(L.WINDOW_PICK_BEATS, ns.ItemName(beaten.id)))
            end
        end
    end
    local against = pick.state == "get" and not pick.why and ns.AgainstText(pick, ns.ItemName)
    if against then
        Add(against)
    end
    Add(ns.PickLine(pick, ns.ItemName))
    for _, way in ipairs(ns.StandingWays(pick, shown.char.faction, ns.Games(shown.char))) do
        Add(way)
    end
    local progress = pick.progress
    if progress.source == "reputation" and not progress.ready then
        Add(string_format(L.WINDOW_PICK_GOLD, ns.PriceText({ gold = progress.gold })))
    end
    return lines
end

-- A set's name as the game has it
local function SetName(id)
    local ok, name = pcall(C_Item and C_Item.GetItemSetInfo, ns.ITEMS[id].set)
    return ok and not ns.IsSecret(name) and type(name) == "string" and name or L.WINDOW_PIECE_SET
end

-- The texts of the selected reward, top to bottom, as { text, color }
local function DetailLines(id, step, before)
    local lines = {}
    local function Add(text, color)
        lines[#lines + 1] = { text = text, color = color }
    end
    local count, of = ns.SetPiece(id, shown.held, before)
    if count then
        Add(string_format(L.WINDOW_PIECE, count, of, SetName(id)))
    end
    if not step then
        local skip = type(shown.char.skip) == "table" and shown.char.skip[id]
        local _, better = PickOf(id)
        if better then
            Add(string_format(shown.other and L.WINDOW_OTHER_BEATEN or L.WINDOW_BEATEN,
                ns.BetterText(better, ns.ItemName)))
            return lines
        end
        Add(shown.held[id] and L.WINDOW_OWNED
            or skip and (shown.other and L.WINDOW_OTHER_SKIPPED or L.WINDOW_IS_SKIPPED) or "")
        return lines
    end
    for _, bonus in ipairs(step.bonuses) do
        local text
        for _, known in ipairs(ns.SETS[bonus.set].bonuses) do
            if known.pieces == bonus.pieces then
                text = ns.Ask(C_Spell and C_Spell.GetSpellDescription, known.spell)
            end
        end
        if type(text) == "string" and text ~= "" then
            Add(string_format(L.WINDOW_BONUS_TEXT, bonus.pieces, text), { 0.1, 1, 0.1 })
        else
            Add(string_format(L.WINDOW_BONUS, bonus.pieces), { 0.1, 1, 0.1 })
        end
    end
    local group = ns.GroupOf(step)
    Add(string_format(group and L.WINDOW_GAIN_GROUP[group] or L.WINDOW_GAIN, Points(step.gain),
        WeightsText(shown.info.weights)))
    if step ~= shown.plan.aim and #before > 0 then
        Add(string_format(L.WINDOW_LATER, step.at and string_format(L.PLAN_FROM_NOW, ns.HoursText(step.at))
            or L.PLAN_HOURS_UNKNOWN), GREY)
    else
        Add(ns.StepLine(step, ns.LineContext(shown.info, ns.ItemName)))
    end
    if step.price.gold > 0 then
        Add(string_format(L.WINDOW_GOLD, ns.PriceText({ gold = step.price.gold })))
    end
    return lines
end

-- What a pick not bought with Honor needs, as ns.StepNeeds has it for a step
local function PickNeeds(pick)
    local progress = pick.progress
    if pick.state == "owned" or progress.done or progress.need == 0 then
        return {}
    end
    local name, kind = L.WINDOW_NEEDS_REPUTATION, "honor"
    if progress.source == "real" then
        name, kind = L.WINDOW_NEEDS_REALS, "mark"
    elseif progress.quest then
        name, kind = progress.quest.itemName, "mark"
    end
    return { { kind = kind, name = name, have = progress.have, need = progress.need } }
end

local DETAIL_W = W - LIST_W - 64
-- Honor, the four marks and the rank
local MAX_NEEDS = 6

local function CreateDetail(tab)
    local scroll, detail = ns.CreateScroll(tab, FRAME_NAME .. "Detail", DETAIL_W)
    scroll:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", LIST_W + 18, 6)
    detail.scroll = scroll
    detail.icon = detail:CreateTexture(nil, "ARTWORK")
    detail.icon:SetSize(40, 40)
    detail.icon:SetPoint("TOPLEFT")
    detail.name = Text(detail, "GameFontNormalLarge", DETAIL_W - 50)
    detail.name:SetPoint("TOPLEFT", detail.icon, "TOPRIGHT", 8, 0)
    detail.slot = Text(detail, "GameFontHighlightSmall", DETAIL_W - 50)
    detail.slot:SetPoint("BOTTOMLEFT", detail.icon, "BOTTOMRIGHT", 8, 0)
    detail.needs, detail.lines = {}, {}
    -- above the bars of a step of several pieces
    detail.group = Text(detail, "GameFontNormalSmall", DETAIL_W)
    detail.oneByOne = Text(detail, "GameFontHighlightSmall", DETAIL_W)
    for i = 1, MAX_NEEDS do
        local need = CreateFrame("Frame", nil, detail)
        need:SetSize(DETAIL_W, BAR_H)
        need.name = Text(need, "GameFontHighlightSmall", 130)
        need.name:SetPoint("LEFT")
        need.bar = CreateBar(need, DETAIL_W - 135, BAR_H, ns.BAR_COLORS.honor)
        need.bar:SetPoint("LEFT", need, "LEFT", 135, 0)
        detail.needs[i] = need
    end
    detail.vendor = Text(detail, "GameFontHighlightSmall", DETAIL_W)
    detail.way = CreateFrame("Button", FRAME_NAME .. "Way", detail, "UIPanelButtonTemplate")
    detail.way:SetSize(130, 22)
    detail.way:SetText(L.WINDOW_WAY)
    detail.way:SetScript("OnClick", function(self)
        ns.ShowWay(self.npc)
    end)
    detail.enchants = ns.CreateEnchants(detail, DETAIL_W)
    return detail
end

local function RefreshDetail(tab)
    local detail, id = tab.detail, selected
    detail:SetShown(id ~= nil)
    if not id then
        return
    end
    local pick = PickOf(id)
    local step, before = StepOf(id)
    SetItemIcon(detail.icon, id)
    detail.name:SetText(ns.ItemName(id))
    detail.slot:SetText(ns.SlotText(id) .. ", " .. (pick and L.WINDOW_PICK_SOURCES[pick.progress.source]
        or L.QUALITIES[ns.ITEMS[id].quality]))
    -- the long name may take two lines
    local y = math_max(40, detail.name:GetStringHeight() + 18) + 12
    local lines = pick and PickLines(pick) or DetailLines(id, step, before)
    for i, line in ipairs(lines) do
        local text, color = detail.lines[i], line.color or { 1, 1, 1 }
        if not text then
            text = Text(detail, "GameFontHighlight", DETAIL_W)
            detail.lines[i] = text
        end
        text:SetText(line.text)
        text:SetTextColor(color[1], color[2], color[3])
        text:ClearAllPoints()
        text:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -y)
        text:Show()
        y = y + text:GetStringHeight() + 8
    end
    for i = #lines + 1, #detail.lines do
        detail.lines[i]:Hide()
    end
    local needs = pick and PickNeeds(pick) or step and ns.StepNeeds(step, shown.status) or {}
    y = y + 4
    local group, oneByOne
    if step and #needs > 0 then
        group, oneByOne = ns.GroupTexts(step)
    end
    for _, line in ipairs({ { detail.group, group }, { detail.oneByOne, oneByOne } }) do
        line[1]:SetShown(line[2] ~= nil)
        if line[2] then
            line[1]:SetText(line[2])
            line[1]:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -y)
            y = y + line[1]:GetStringHeight() + 5
        end
    end
    for i, row in ipairs(detail.needs) do
        local need = needs[i]
        row:SetShown(need ~= nil)
        if need then
            row.name:SetText(need.name)
            row.bar.color = ns.BAR_COLORS[need.kind]
            SetBar(row.bar, need.have, need.need, string_format(L.WINDOW_NEEDS, ns.Thousands(need.have),
                ns.Thousands(need.need)))
            row:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -y)
            y = y + BAR_H + 5
        end
    end
    local vendor, npc
    if step then
        vendor, npc = ns.StepVendor(step, shown.char.faction)
    elseif pick and pick.state ~= "owned" then
        vendor, npc = ns.PickVendor(pick, shown.char.faction)
    end
    detail.vendor:SetShown(vendor ~= nil)
    detail.way:SetShown(vendor ~= nil and not shown.other)
    if vendor then
        y = y + 8
        detail.vendor:SetText(L.WINDOW_VENDOR .. " " .. ns.VendorPlace(vendor))
        detail.vendor:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -y)
        y = y + detail.vendor:GetStringHeight() + 8
        if not shown.other then
            detail.way:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -y)
            detail.way.npc = npc
            y = y + 22
        end
    end
    local slot = ns.SlotOf(id)
    local takes, kind = ns.TakesEnchant(id, slot)
    -- the enchants are valued for the character that is played
    if ns.GetDB().enchantAdvice and takes and not shown.other then
        y = y + 14
        detail.enchants:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -y)
        y = y + ns.RefreshEnchants(detail.enchants, slot, kind, ns.SealInPlan(shown.plan, id))
    else
        detail.enchants:Hide()
    end
    detail:SetHeight(y)
    if detail.id ~= id then
        detail.id = id
        detail.scroll:SetVerticalScroll(0)
    end
end

--------------------------------------------------------------------------------
-- The tabs
--------------------------------------------------------------------------------

-- Above the list and the detail while they are another character's
local OTHER_H = 28
local function CreateOtherBar(tab)
    local bar = CreateFrame("Frame", nil, tab)
    bar:SetPoint("TOPLEFT", tab, "TOPLEFT", 14, 2)
    bar:SetSize(W - 28, OTHER_H - 4)
    local back = bar:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(ORANGE[1], ORANGE[2], ORANGE[3], 0.25)
    bar.text = Text(bar, "GameFontNormal", W - 200)
    bar.text:SetPoint("LEFT", bar, "LEFT", 8, 0)
    bar.text:SetWordWrap(false)
    bar.back = CreateFrame("Button", FRAME_NAME .. "Back", bar, "UIPanelButtonTemplate")
    bar.back:SetSize(140, 20)
    bar.back:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
    bar.back:SetText(L.WINDOW_OTHER_BACK)
    bar.back:SetScript("OnClick", function()
        ns.ViewCharacter(nil)
    end)
    return bar
end

local function CreatePlanTab(tab)
    local scroll = CreateFrame("ScrollFrame", FRAME_NAME .. "Scroll", tab, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 14, 20)
    scroll:SetWidth(LIST_W - 26)
    tab.scroll = scroll
    tab.content = CreateFrame("Frame", nil, scroll)
    tab.content:SetSize(LIST_W - 28, 1)
    scroll:SetScrollChild(tab.content)
    tab.rows = {}
    tab.detail = CreateDetail(tab)
    tab.hint = Text(tab, "GameFontDisableSmall", W - 40)
    tab.hint:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 16, 2)
    tab.other = CreateOtherBar(tab)
end

-- The bar of another character and the room it takes
local function RefreshOtherBar(tab)
    local top = shown.other and -OTHER_H or 0
    tab.other:SetShown(shown.other ~= nil)
    if shown.other then
        tab.other.text:SetText(string_format(L.WINDOW_OTHER, shown.other, ns.SeenText(shown.char.time, ns.Now())))
    end
    tab.scroll:SetPoint("TOPLEFT", tab, "TOPLEFT", 14, top)
    tab.detail.scroll:SetPoint("TOPLEFT", tab, "TOPLEFT", LIST_W + 18, top - 4)
    tab.hint:SetText(shown.other and L.WINDOW_OTHER_HINT or L.WINDOW_HINT)
    -- from the top on when it is another list
    if tab.viewed ~= viewed then
        tab.viewed = viewed
        tab.scroll:SetVerticalScroll(0)
    end
end

local function RefreshPlanTab(tab)
    RefreshOtherBar(tab)
    if selected then
        local pick, better = PickOf(selected)
        local skipped = type(shown.char.skip) == "table" and shown.char.skip[selected]
        -- a pick only while the plan has it: the option may be off
        if not (pick or better or StepOf(selected)
            or (ns.ITEMS[selected] and (shown.held[selected] or skipped))) then
            selected = nil
        end
    end
    -- nothing clicked: the aim, also when it becomes another one
    local clicked = selected
    selected = clicked or (shown.plan.aim and shown.plan.aim.items[1]) or nil
    RefreshList(tab)
    RefreshDetail(tab)
    selected = clicked
end

-- The tabs at the window's bottom edge, left to right: name, create(tab) once, refresh(tab) while it is shown and there
-- is a plan, option = the setting without which the tab is not there (only the last one can have it)
local TABS = {
    { name = L.TAB_PLAN, create = CreatePlanTab, refresh = RefreshPlanTab },
    { name = L.TAB_BATTLEGROUNDS, create = ns.CreateStatsTab, refresh = function(tab)
        ns.RefreshStatsTab(tab, shown)
    end },
    { name = L.TAB_QUESTS, create = ns.CreateQuestsTab, refresh = function(tab)
        ns.RefreshQuestsTab(tab, shown)
    end },
    { name = L.TAB_CHARACTERS, create = ns.CreateCharactersTab, refresh = ns.RefreshCharactersTab },
    { name = L.TAB_ENCHANTS, create = ns.CreateEnchantsTab, refresh = function(tab)
        ns.RefreshEnchantsTab(tab, shown)
    end, option = "enchantAdvice" }
}
local current = 1
-- The Quests tab's place among them
local QUESTS = 3

local function SelectTab(index)
    current = index
    for i, tab in ipairs(frame.pages) do
        tab:SetShown(i == index and not shown.note)
    end
    PanelTemplates_SetTab(frame, index)
end

local function CreateTabs(f)
    f.pages, f.Tabs = {}, type(f.Tabs) == "table" and f.Tabs or {}
    for i, entry in ipairs(TABS) do
        local page = CreateFrame("Frame", nil, f)
        page:SetPoint("TOPLEFT", f, "TOPLEFT", 0, TOP)
        page:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, BOTTOM)
        entry.create(page)
        f.pages[i] = page
        local button = CreateFrame("Button", FRAME_NAME .. "Tab" .. i, f, "PanelTabButtonTemplate")
        if f.Tabs[i] ~= button then
            f.Tabs[i] = button
        end
        button:SetID(i)
        button:SetText(entry.name)
        if i == 1 then
            button:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 12, 2)
        else
            button:SetPoint("LEFT", f.Tabs[i - 1], "RIGHT", 3, 0)
        end
        button:SetScript("OnClick", function()
            PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
            SelectTab(i)
            Refresh()
        end)
    end
    PanelTemplates_SetNumTabs(f, #TABS)
end

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------

-- Put the other character in place of the one that is played; back to that one when there is no plan of it (forgotten)
local function ShowOther()
    local plan, info = ns.PlanOf(viewed)
    if not plan then
        viewed, selected = nil, nil
        return
    end
    local _, name = ns.KeyParts(viewed)
    shown = { char = ns.GetStore().characters[viewed], plan = plan, info = info, other = name }
end

Refresh = function()
    if not (frame and frame:IsShown()) then
        return
    end
    local char = ns.GetCharacter()
    local plan, info = ns.GetPlan()
    shown = { char = char, plan = plan, info = info }
    if not ns.GetDB().enabled then
        shown.note = L.WINDOW_OFF
    elseif not plan then
        shown.note = L.WINDOW_NO_PLAN
    end
    for i, entry in ipairs(TABS) do
        local there = not entry.option or ns.GetDB()[entry.option]
        frame.Tabs[i]:SetShown(there)
        current = (there or current ~= i) and current or 1
    end
    -- only the Plan tab is another character's, with its numbers in the status bar
    if viewed and current == 1 and not shown.note then
        ShowOther()
        char = shown.char
    end
    frame.status:SetShown(char ~= nil)
    if char then
        shown.status = ns.StatusOf(char, ns.GetDBOf(shown.other, not shown.other))
        shown.held, shown.level = ns.HeldItems(char), char.rank and char.rank.level or 0
        -- which of its quests are done is known only for the character that is played
        shown.offers = shown.plan and ns.MarkOffers(shown.plan, shown.status, char, ns.GetStore().rewards,
            not shown.other and ns.IsQuestDone or nil) or {}
        RefreshStatus(frame.status, shown.status)
    end
    frame.note:SetText(shown.note or "")
    local color = shown.note == L.WINDOW_NO_PLAN and RED or ORANGE
    frame.note:SetTextColor(color[1], color[2], color[3])
    SelectTab(current)
    if not shown.note then
        TABS[current].refresh(frame.pages[current])
    end
end

-- Draw the window again, if it is open
function ns.RefreshWindow()
    Refresh()
end

-- Show the plan of a saved character on the Plan tab, read only until the player goes back or closes the window; key nil
-- or that of the one that is played: its own plan
function ns.ViewCharacter(key)
    local char = key and ns.GetStore().characters[key]
    viewed, selected, current = char ~= ns.GetCharacter() and key or nil, nil, 1
    Refresh()
end

function ns.ShowQuestsTab()
    current = QUESTS
    Refresh()
end

-- The gear beside the close button: the settings page
local function CreateGear(f)
    local gear = CreateFrame("Button", nil, f)
    gear:SetSize(20, 20)
    if type(f.CloseButton) == "table" then
        gear:SetPoint("RIGHT", f.CloseButton, "LEFT", -2, 0)
        gear:SetFrameLevel(f.CloseButton:GetFrameLevel())
    else
        gear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -28, -2)
    end
    local icon = gear:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("CENTER")
    icon:SetAtlas("questlog-icon-setting")
    gear:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    SetTip(gear, function()
        return L.WINDOW_SETTINGS
    end)
    gear:SetScript("OnClick", function()
        ns.OpenSettings()
    end)
end

local function CreateWindow()
    local ok, f = pcall(CreateFrame, "Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then
        f = CreateFrame("Frame", FRAME_NAME, UIParent)
        local background = f:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints()
        background:SetColorTexture(0, 0, 0, 0.88)
        CreateFrame("Button", nil, f, "UIPanelCloseButton"):SetPoint("TOPRIGHT", 2, 2)
    end
    frame = f
    f:SetSize(W, H)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetDontSavePosition(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        ns.GetStore().window = { point = point, relPoint = relPoint, x = x, y = y }
    end)
    f:SetScript("OnShow", function()
        -- what the player has now, not what it was at the last event
        ns.ReadCharacter()
        Refresh()
    end)
    f:SetScript("OnHide", function()
        selected, viewed, othersOpen = nil, nil, false
        ns.CloseQuestLines()
        GameTooltip:Hide()
    end)
    -- Escape closes it
    tinsert(UISpecialFrames, FRAME_NAME)

    local place = ns.GetStore().window
    if type(place) == "table" and type(place.point) == "string" and type(place.relPoint) == "string"
        and type(place.x) == "number" and type(place.y) == "number" then
        f:SetPoint(place.point, UIParent, place.relPoint, place.x, place.y)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", f, "TOP", 0, -6)
    title:SetText(L.WINDOW_TITLE)
    if type(f.TitleText) == "table" and f.TitleText.SetText then
        f.TitleText:SetText("")
    end
    CreateGear(f)
    f.status = CreateStatus(f)
    f.note = Text(f, "GameFontNormal", W - 80)
    f.note:SetPoint("TOP", f, "TOP", 0, TOP - 40)
    f.note:SetJustifyH("CENTER")
    CreateTabs(f)
    f:Hide()
end

function ns.ShowWindow()
    if not ns.GetStore() then
        return
    end
    if not frame then
        CreateWindow()
    end
    frame:Show()
    frame:Raise()
end

-- /fpg, the key binding
function ns.ToggleWindow()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        ns.ShowWindow()
    end
end

ns.OnPlanChanged(function()
    Refresh()
end)
ns.OnNames(ns.RefreshWindow)

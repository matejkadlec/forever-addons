local _, ns = ...

local L = ns.L

-- The queue panel: every queued row across your professions (icon, name, profession with what its materials allow or the
-- crafting station it needs, the count box, up / down / remove; dragged to another place, FRV-1246), Process queue (Stop
-- while a run goes, Continue while it waits for a key press) and Clear queue with its confirmation, the status of the
-- run or the next step, and above it a line when your bags lack room for the queue's products (ns.Space, FRV-653).
-- Docked to the right of the profession window (past its side tabs) while that option is on and the window is open, else
-- a free window you can drag. Built on first use with Blizzard's scroll list (as ForeverFreeMarket's sniper).

local ipairs = ipairs
local type = type
local tostring = tostring
local tonumber = tonumber
local pairs = pairs
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_concat = table.concat
local CreateFrame = CreateFrame

local FRAME_NAME = "ForeverCraftQueueFrame"
-- The width is measured when the panel is built (PanelWidth): at least MIN_W, FALLBACK_W when the client cannot measure
local MIN_W, FALLBACK_W = 340, 440
local W, H = MIN_W, 470
local ROW_H = 36
-- What a row takes beside its second line: the icon (4 + 28 + 6) left of it; the gap, the count box, the arrows and the
-- X (10 + 38 + 6 + 18 + 1 + 18 + 2 + 22 + 2) right of it
local ROW_BESIDE = 38 + 117
local LIST_LEFT, LIST_TOP = 10, -30
local LIST_RIGHT, LIST_RIGHT_BAR = 10, 26
local LIST_BOTTOM = 100
-- The bag space line between the list and the status: the room around its text, and its height when the client cannot
-- measure the text
local SPACE_PAD, SPACE_FALLBACK = 8, 38
local SCROLL_BAR_X = 20
-- Room between the profession window and the docked panel when the window has no side tabs to measure
local DOCK_GAP = 4
local DOCK_FALLBACK = 50
-- Seconds within which a profession window that hid and shows again only switched professions (as the run's
-- CLOSE_GRACE in Process.lua)
local SWITCH_TIME = 3
-- Seconds between two looks at the rows' stations while the panel shows
local STATION_CHECK = 1
-- While a row is dragged: the height of the line where it would land; how near the list's upper or lower edge the cursor
-- scrolls the list, and how many rows a second (the slowest where that begins, the fastest twice as deep, past the edge)
local DROP_LINE_H = 4
local SCROLL_EDGE = 20
local SCROLL_SLOW, SCROLL_FAST = 3, 15

local frame
-- The rows the list was built for (recipe IDs in order); the same list only refills its rows
local listSig
-- The list's elements by recipe ID ({ index, recipeID }). A recipe keeps its element when the list is built again, so a
-- row that is being dragged is still the dragged one then
local elements = {}
-- Blizzard's drag behavior of the list
local drag
-- What each row has when Process queue comes to it (ns.Materials), as of the last redraw
local materials
-- How each row stands with its crafting station (ns.Stations), as of the last redraw
local stations
-- GetTime() of the moment the profession window's hiding closed the docked panel, else nil
local hiddenAt

-- Colors of the second line of a row
local GREY = { 0.62, 0.62, 0.62 }
local RED = { 1, 0.3, 0.3 }
-- The bag space line when you can make the room yourself, and a row whose missing materials you can craft
local ORANGE = { 1, 0.6, 0.1 }
local YELLOW = { 1, 1, 0.2 }
local GREEN = { 0.3, 1, 0.3 }
-- A row's crafting station by its state (ns.StationState)
local STATION_COLOR = { near = GREEN, skill = RED, cooldown = RED, none = ORANGE, bags = YELLOW }

--------------------------------------------------------------------------------
-- Rows
--------------------------------------------------------------------------------

-- A row's materials as of the last redraw (ns.QueueMaterials)
local function MaterialOf(row)
    local material = materials and materials.rows[row.recipeID]
    if not material then
        materials = ns.Materials()
        material = materials.rows[row.recipeID]
    end
    return material
end

-- A row's crafting station as of the last redraw (ns.Stations), nil for a recipe that needs none
local function StationOf(row)
    if not (stations and stations.queued[row.recipeID]) then
        stations = ns.Stations()
    end
    return stations.rows[row.recipeID]
end

local function ItemName(itemID, name)
    return name or ns.NameOf(itemID) or string_format(L.UNKNOWN_ITEM, itemID)
end

-- One material in the row's tooltip: what there is for it when the queue comes to the row / what it needs, under it
-- where the units come from, what the rows above take of a short one and what you could craft of it
local function AddMaterial(line)
    local color = line.short and (line.crafted and ORANGE or RED) or { 1, 1, 1 }
    GameTooltip:AddDoubleLine(ItemName(line.itemID, line.name), string_format("%d / %d", line.have, line.need), 1, 1, 1,
        color[1], color[2], color[3])
    if #line.from > 0 then
        local parts = {}
        if line.bags > 0 then
            parts[1] = string_format(line.bags < line.held and L.ROW_TOOLTIP_LEFT or L.ROW_TOOLTIP_IN_BAGS, line.bags)
        end
        for _, source in ipairs(line.from) do
            local row = ns.Queue()[source.index]
            parts[#parts + 1] = string_format(L.ROW_TOOLTIP_FROM, source.units, row and row.name or "?", source.index)
        end
        GameTooltip:AddLine("  " .. table_concat(parts, " + "), GREY[1], GREY[2], GREY[3], true)
    end
    if line.short and line.bags < line.held then
        GameTooltip:AddLine("  " .. string_format(L.ROW_TOOLTIP_USED, line.held - line.bags, line.held),
            GREY[1], GREY[2], GREY[3], true)
    end
    if line.offer then
        local names = {}
        for index, reagent in ipairs(line.offer.maker.reagents) do
            names[index] = ItemName(reagent.itemID, reagent.name)
        end
        GameTooltip:AddLine("  " .. string_format(L.ROW_TOOLTIP_CRAFTABLE, line.offer.units, table_concat(names, ", ")),
            ORANGE[1], ORANGE[2], ORANGE[3], true)
    end
end

-- Show a row's materials (there / needed for every craft left) in the tooltip
local function ShowRowTooltip(rowFrame)
    local row = ns.Queue()[rowFrame.index]
    -- none while a row is dragged over the others
    if not row or drag:GetDragging() then
        return
    end
    GameTooltip:SetOwner(rowFrame, "ANCHOR_RIGHT")
    GameTooltip:SetText(string_format("%s x%d", row.name, row.count), 1, 1, 1)
    GameTooltip:AddLine(row.profession, GREY[1], GREY[2], GREY[3])
    if ns.NotLearned(row) then
        GameTooltip:AddLine(L.ROW_TOOLTIP_UNLEARNED, RED[1], RED[2], RED[3], true)
        local learn = ns.LearnText(row, ns.SkillOf(row.skillLine))
        if learn then
            GameTooltip:AddLine(learn, 1, 1, 1, true)
        end
    end
    local cooldown = ns.CooldownOf(row.recipeID, row.skillLine)
    if cooldown then
        GameTooltip:AddLine(string_format(L.ROW_TOOLTIP_COOLDOWN, ns.FormatDuration(cooldown)), RED[1], RED[2], RED[3],
            true)
    end
    local station = StationOf(row)
    if station then
        local color = STATION_COLOR[station.state]
        for _, line in ipairs(ns.StationLines(station)) do
            GameTooltip:AddLine(line, color[1], color[2], color[3], true)
        end
    end
    local material = MaterialOf(row)
    local lines = material.lines
    if #lines == 0 then
        GameTooltip:AddLine(L.ROW_TOOLTIP_NO_REAGENTS, GREY[1], GREY[2], GREY[3], true)
    else
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(string_format(L.ROW_TOOLTIP_MATERIALS, row.count))
        -- whether the rows above have a part in it: they make a material or take some of it
        local shared = false
        for _, line in ipairs(lines) do
            AddMaterial(line)
            shared = shared or #line.from > 0 or line.bags < line.held
        end
        GameTooltip:AddLine(" ")
        if material.craftable < row.count then
            local color = material.status == "craft" and ORANGE or RED
            GameTooltip:AddLine(string_format(shared and L.ROW_TOOLTIP_CAN_MAKE_QUEUE or L.ROW_TOOLTIP_CAN_MAKE,
                material.craftable, row.count), color[1], color[2], color[3], true)
        else
            GameTooltip:AddLine(shared and L.ROW_TOOLTIP_ALL_QUEUE or L.ROW_TOOLTIP_ALL, 0.3, 1, 0.3, true)
        end
        for _, offer in ipairs(material.offers) do
            GameTooltip:AddLine(string_format(L.ROW_TOOLTIP_OFFER, offer.crafts, offer.maker.name or "?"), 0.3, 1, 0.3, true)
        end
    end
    GameTooltip:AddLine(L.ROW_TOOLTIP_HINT, GREY[1], GREY[2], GREY[3], true)
    GameTooltip:Show()
end

local function HideTooltip()
    GameTooltip:Hide()
end

-- A small tooltip for the row's buttons
local function ButtonTooltip(button, text)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(text, 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", HideTooltip)
end

-- Apply the number typed into a row's count box to the recipe it was typed for (the list can be rebuilt while the
-- box has the focus); an invalid number shows the saved count again
local function ApplyCount(box)
    local value = tonumber(box:GetText())
    local index = box.recipeID and ns.FindRow(ns.Queue(), box.recipeID)
    box.recipeID = nil
    if value and index then
        ns.SetQueueCount(index, value)
    else
        ns.Refresh()
    end
end

-- The widgets of a list row (once per pooled row frame)
local function BuildRow(rowFrame)
    rowFrame.made = true
    rowFrame:SetHeight(ROW_H)

    local highlight = rowFrame:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.08)

    local icon = rowFrame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(28, 28)
    icon:SetPoint("LEFT", rowFrame, "LEFT", 4, 0)
    rowFrame.icon = icon

    local remove = CreateFrame("Button", nil, rowFrame, "UIPanelCloseButtonNoScripts")
    remove:SetSize(22, 22)
    remove:SetPoint("RIGHT", rowFrame, "RIGHT", -2, 0)
    remove:SetFrameLevel(rowFrame:GetFrameLevel() + 2)
    remove:SetScript("OnClick", function()
        ns.RemoveQueueRow(rowFrame.index)
    end)
    ButtonTooltip(remove, L.REMOVE)

    local down = CreateFrame("Button", nil, rowFrame, "UIPanelScrollDownButtonTemplate")
    down:SetPoint("RIGHT", remove, "LEFT", -2, 0)
    down:SetScript("OnClick", function()
        ns.MoveQueueRow(rowFrame.index, 1)
    end)
    ButtonTooltip(down, L.MOVE_DOWN)
    rowFrame.down = down

    local up = CreateFrame("Button", nil, rowFrame, "UIPanelScrollUpButtonTemplate")
    up:SetPoint("RIGHT", down, "LEFT", -1, 0)
    up:SetScript("OnClick", function()
        ns.MoveQueueRow(rowFrame.index, -1)
    end)
    ButtonTooltip(up, L.MOVE_UP)
    rowFrame.up = up

    local count = CreateFrame("EditBox", nil, rowFrame, "InputBoxTemplate")
    count:SetSize(38, 20)
    count:SetPoint("RIGHT", up, "LEFT", -6, 0)
    count:SetAutoFocus(false)
    count:SetNumeric(true)
    count:SetMaxLetters(4)
    count:SetJustifyH("CENTER")
    -- Enter or leaving the box applies the number, Escape shows the saved count again
    count:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    count:SetScript("OnEscapePressed", function(self)
        self.cancel = true
        self:ClearFocus()
    end)
    count:HookScript("OnEditFocusGained", function(self)
        local row = ns.Queue()[rowFrame.index]
        self.recipeID = row and row.recipeID
    end)
    count:HookScript("OnEditFocusLost", function(self)
        if self.cancel then
            self.cancel = nil
            self.recipeID = nil
            ns.Refresh()
            return
        end
        ApplyCount(self)
    end)
    rowFrame.count = count

    local name = rowFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 6, -1)
    name:SetPoint("RIGHT", count, "LEFT", -10, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    rowFrame.name = name

    local sub = rowFrame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    sub:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 6, 1)
    sub:SetPoint("RIGHT", count, "LEFT", -10, 0)
    sub:SetJustifyH("LEFT")
    sub:SetWordWrap(false)
    rowFrame.sub = sub

    -- a click queues what the row lacks and you can craft (the tooltip says what); the release of a drag is no click
    rowFrame:SetScript("OnMouseDown", function(self)
        self.dragged = nil
    end)
    rowFrame:SetScript("OnClick", function(self)
        if self.dragged then
            return
        end
        local row = ns.Queue()[self.index]
        if row then
            ns.QueueOffers(row.recipeID)
        end
    end)
    rowFrame:SetScript("OnEnter", ShowRowTooltip)
    rowFrame:SetScript("OnLeave", HideTooltip)
end

-- Show one queue row in a list row
local function FillRow(rowFrame)
    local queue = ns.Queue()
    local row = queue[rowFrame.index]
    if not row then
        return
    end
    rowFrame.icon:SetTexture(row.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    rowFrame.name:SetText(row.name)
    local material = MaterialOf(row)
    local craftable = material.craftable
    local cooldown = ns.CooldownOf(row.recipeID, row.skillLine)
    if ns.NotLearned(row) then
        rowFrame.sub:SetText(string_format(L.ROW_UNLEARNED, row.profession))
        rowFrame.sub:SetTextColor(RED[1], RED[2], RED[3])
    elseif cooldown then
        rowFrame.sub:SetText(string_format(L.ROW_COOLDOWN, row.profession, ns.FormatDuration(cooldown)))
        rowFrame.sub:SetTextColor(RED[1], RED[2], RED[3])
    elseif craftable >= row.count then
        -- the materials are there: the crafting station is what may be left to do
        local station = StationOf(row)
        local needed = station and station.state ~= "near"
        local color = needed and STATION_COLOR[station.state] or GREY
        rowFrame.sub:SetText(needed and string_format(L.ROW_STATION, row.profession, station.name) or row.profession)
        rowFrame.sub:SetTextColor(color[1], color[2], color[3])
    elseif material.status == "craft" then
        rowFrame.sub:SetText(string_format(L.ROW_CRAFT_FIRST, row.profession))
        rowFrame.sub:SetTextColor(ORANGE[1], ORANGE[2], ORANGE[3])
    elseif craftable >= 1 then
        rowFrame.sub:SetText(string_format(L.ROW_CAN_MAKE, row.profession, craftable, row.count))
        rowFrame.sub:SetTextColor(RED[1], RED[2], RED[3])
    else
        rowFrame.sub:SetText(string_format(L.ROW_NONE, row.profession))
        rowFrame.sub:SetTextColor(RED[1], RED[2], RED[3])
    end
    -- a box the player is typing into keeps its text
    if not rowFrame.count:HasFocus() then
        rowFrame.count:SetText(tostring(row.count))
        rowFrame.count:SetCursorPosition(0)
    end
    rowFrame.up:SetEnabled(rowFrame.index > 1)
    rowFrame.down:SetEnabled(rowFrame.index < #queue)
    -- an open tooltip follows
    if GameTooltip:IsOwned(rowFrame) then
        ShowRowTooltip(rowFrame)
    end
end

-- The list's element initializer: data = { index, recipeID }
local function InitRow(rowFrame, data)
    if not rowFrame.made then
        BuildRow(rowFrame)
    end
    rowFrame.index = data and data.index
    FillRow(rowFrame)
end

--------------------------------------------------------------------------------
-- Dragging a row (FRV-1246)
--------------------------------------------------------------------------------

-- What follows the cursor: the dragged row's icon and name (once per pooled frame of Blizzard's drag behavior)
local function InitCursor(cursor, rowFrame)
    if not cursor.name then
        cursor.Texture:SetColorTexture(0.1, 0.1, 0.1, 0.9)
        cursor.icon = cursor:CreateTexture(nil, "ARTWORK")
        cursor.icon:SetSize(28, 28)
        cursor.icon:SetPoint("LEFT", cursor, "LEFT", 4, 0)
        cursor.name = cursor:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        cursor.name:SetPoint("LEFT", cursor.icon, "RIGHT", 6, 0)
        cursor.name:SetPoint("RIGHT", cursor, "RIGHT", -6, 0)
        cursor.name:SetJustifyH("LEFT")
        cursor.name:SetWordWrap(false)
    end
    cursor:SetSize(rowFrame:GetSize())
    -- above the panel, also when that stands above the Options window
    cursor:SetFrameStrata("TOOLTIP")
    cursor.icon:SetTexture(rowFrame.icon:GetTexture())
    cursor.name:SetText(rowFrame.name:GetText())
end

-- The dragged row in the list: dimmed while it is dragged, without its tooltip
local function MarkDragged(rowFrame, dragging)
    rowFrame:SetAlpha(dragging and 0.4 or 1)
    if dragging then
        rowFrame.dragged = true
        HideTooltip()
    end
end

-- The line where the dragged row would land, on the edge between two rows
local function ShowDropLine(factory, candidate)
    local line = factory("ScrollBoxDragLineTemplate")
    local edge = candidate.area == DragIntersectionArea.Below and "BOTTOM" or "TOP"
    line.Texture:SetColorTexture(1, 0.82, 0, 1)
    line:SetHeight(DROP_LINE_H)
    line:SetPoint("LEFT", candidate.frame, edge .. "LEFT", 0, 0)
    line:SetPoint("RIGHT", candidate.frame, edge .. "RIGHT", 0, 0)
end

-- Scroll while the cursor is near the list's upper or lower edge or past it, faster the further out it is (in place of
-- Blizzard's, which begins past the edge)
local function ScrollAtEdge(self, elapsed, _, cy)
    local box = self.scrollBox
    local up, down = cy - (box:GetTop() - SCROLL_EDGE), box:GetBottom() + SCROLL_EDGE - cy
    local depth = math_max(up, down)
    if depth <= 0 then
        return
    end
    local speed = SCROLL_SLOW + (SCROLL_FAST - SCROLL_SLOW) * math_min(1, depth / (2 * SCROLL_EDGE))
    local step = elapsed * speed * ROW_H * (up > down and -1 or 1)
    box:ScrollToOffset(math_max(0, math_min(box:GetDerivedScrollRange(), box:GetDerivedScrollOffset() + step)))
end

-- The drop: Blizzard has moved the element in the list's data; the queue is what counts, so its row moves by recipe ID
-- and the list is built from it again, also when nothing moved (the recipe left the queue during the drag)
local function DropDragged(context)
    listSig = nil
    local below = drag.candidate.area == DragIntersectionArea.Below
    if not ns.MoveQueueRecipe(context.sourceData.elementData.recipeID, context.destinationData.elementData.recipeID,
        below) then
        ns.UpdatePanel()
    end
end

-- End a drag without a drop (the panel closes under it)
local function CancelDrag()
    if not drag:GetDragging() then
        return
    end
    drag:ClearCandidate()
    -- what follows the cursor goes by the behavior's own stop, whether or not the game calls it for an aborted drag
    drag.delegate:GetScript("OnDragStop")(drag.delegate)
    drag:AbortDrag()
end

-- Blizzard's drag behavior on the list's rows (their count box, arrows and X take the mouse themselves)
local function AddDragging(box)
    drag = ScrollUtil.AddLinearDragBehavior(box)
    drag:SetReorderable(true)
    drag:SetDragRelativeToCursor(true)
    -- a row's upper half is "above it", its lower half "below it"; in between Blizzard would swap the two rows
    drag:SetAreaIntersectMargin(ROW_H / 2 + 1)
    drag:SetCursorFactory(function()
        return "ScrollBoxDragBoxTemplate", InitCursor
    end)
    drag:SetNotifyDragStart(MarkDragged)
    drag:SetDropEnter(ShowDropLine)
    drag:SetPostDrop(DropDragged)
    drag.TryVerticalEdgeScroll = ScrollAtEdge
end

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------

-- The profession window to dock to, or nil (option off, window closed)
local function DockTarget()
    if ns.GetDB().dock and ProfessionsFrame and ProfessionsFrame:IsShown() then
        return ProfessionsFrame
    end
    return nil
end

-- Put the panel next to the profession window (past its side tabs) or at its free position
local function PlacePanel()
    frame:ClearAllPoints()
    local target = DockTarget()
    if target then
        local offset = DOCK_FALLBACK
        local tab = target.ProfessionsOverviewTab
        local width = tab and tab:IsShown() and tab:GetWidth()
        if type(width) == "number" and not ns.IsSecret(width) and width > 0 then
            offset = width + DOCK_GAP
        end
        frame:SetPoint("TOPLEFT", target, "TOPRIGHT", offset, 0)
        frame.docked = true
        return
    end
    frame.docked = false
    local position = ns.PanelPosition()
    if position then
        frame:SetPoint(position.point, UIParent, position.relPoint, position.x, position.y)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

-- The bag space line's tooltip: every item to stack or move, or how many slots are missing
local function ShowSpaceTooltip(space)
    local result = space.result
    if not result then
        return
    end
    local _, solvable, lines = ns.SpaceText(result, ns.SpaceItemName)
    GameTooltip:SetOwner(space, "ANCHOR_RIGHT")
    GameTooltip:SetText(L.SPACE_TIP_TITLE, 1, 1, 1)
    GameTooltip:AddLine(string_format(L.SPACE_TIP_MISSING, result.missing), nil, nil, nil, true)
    if solvable then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.SPACE_TIP_DO)
        for _, line in ipairs(lines) do
            GameTooltip:AddLine(line, 1, 1, 1, true)
        end
        if #result.stack > 0 then
            GameTooltip:AddLine(L.SPACE_TIP_LATER, GREY[1], GREY[2], GREY[3], true)
        end
    else
        GameTooltip:AddLine(L.SPACE_TIP_NONE, GREY[1], GREY[2], GREY[3], true)
    end
    GameTooltip:Show()
end

-- The bag space line (red: slots are missing; orange: what makes the room) and the list's lower edge above it
local function UpdateSpace()
    local space = frame.space
    local result = ns.Space()
    local height = 0
    space.result = result
    if result then
        local text, solvable = ns.SpaceText(result, ns.SpaceItemName)
        local color = solvable and ORANGE or RED
        space.text:SetText(text)
        space.text:SetTextColor(color[1], color[2], color[3])
        local textHeight = space.text:GetStringHeight()
        if type(textHeight) ~= "number" or ns.IsSecret(textHeight) or textHeight <= 0 then
            textHeight = SPACE_FALLBACK - SPACE_PAD
        end
        height = math_ceil(textHeight) + SPACE_PAD
    end
    space:SetShown(result ~= nil)
    if height ~= space.height then
        space.height = height
        if height > 0 then
            space:SetHeight(height)
        end
        frame.area:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, LIST_BOTTOM + height)
    end
    -- an open tooltip follows
    if GameTooltip:IsOwned(space) then
        if result then
            ShowSpaceTooltip(space)
        else
            GameTooltip:Hide()
        end
    end
end

-- Process queue's button, the status line, Clear queue and the empty text
local function UpdateControls()
    local label, status, enabled = ns.ProcessState()
    frame.process:SetText(label)
    frame.process:SetEnabled(enabled)
    frame.status:SetText(status)
    local queue = ns.Queue()
    frame.clear:SetEnabled(#queue > 0)
    frame.empty:SetShown(#queue == 0)
    if #queue == 0 then
        frame.confirm:Hide()
    end
end

-- Redraw the list and the controls (while the panel shows)
function ns.UpdatePanel()
    if not (frame and frame:IsShown()) then
        return
    end
    local queue = ns.Queue()
    materials = ns.Materials()
    stations = ns.Stations()
    local ids = {}
    for index, row in ipairs(queue) do
        ids[index] = row.recipeID
    end
    local sig = table_concat(ids, ",")
    if sig ~= listSig then
        listSig = sig
        local data, kept = {}, {}
        for index, row in ipairs(queue) do
            local element = elements[row.recipeID] or { recipeID = row.recipeID }
            element.index = index
            data[index], kept[row.recipeID] = element, element
        end
        elements = kept
        frame.scrollBox:SetDataProvider(CreateDataProvider(data), ScrollBoxConstants.RetainScrollPosition)
        -- the place a drag was over was one of the old list; its next look finds the new one
        drag:ClearCandidate()
    else
        frame.scrollBox:ForEachFrame(FillRow)
    end
    UpdateControls()
    UpdateSpace()
end

-- The line about bag space, over the line under the list (hidden while the queue fits)
local function CreateSpace(f)
    local space = CreateFrame("Frame", nil, f)
    space:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, LIST_BOTTOM)
    space:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, LIST_BOTTOM)
    space:SetHeight(SPACE_FALLBACK)
    space:EnableMouse(true)
    space:SetScript("OnEnter", ShowSpaceTooltip)
    space:SetScript("OnLeave", HideTooltip)
    local text = space:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    text:SetPoint("LEFT", space, "LEFT", 4, 0)
    text:SetWidth(W - 28)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(true)
    space.text = text
    space.height = 0
    space:Hide()
    f.space = space
end

-- The confirmation of Clear queue, over the buttons at the bottom
local function CreateConfirm(f)
    local confirm = CreateFrame("Frame", nil, f)
    confirm:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 6)
    confirm:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6)
    -- up to the line under the list, so the status of a run does not show through
    confirm:SetHeight(86)
    confirm:SetFrameLevel(f:GetFrameLevel() + 20)
    confirm:EnableMouse(true)
    confirm:Hide()
    local background = confirm:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0.08, 0.08, 0.08, 0.97)

    local text = confirm:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    text:SetPoint("TOP", confirm, "TOP", 0, -10)
    text:SetWidth(W - 40)
    confirm.text = text

    local yes = CreateFrame("Button", nil, confirm, "UIPanelButtonTemplate")
    yes:SetSize(110, 24)
    yes:SetPoint("BOTTOMRIGHT", confirm, "BOTTOM", -6, 10)
    yes:SetText(L.CLEAR_YES)
    yes:SetScript("OnClick", function()
        confirm:Hide()
        ns.ClearQueue(true)
    end)

    local no = CreateFrame("Button", nil, confirm, "UIPanelButtonTemplate")
    no:SetSize(110, 24)
    no:SetPoint("BOTTOMLEFT", confirm, "BOTTOM", 6, 10)
    no:SetText(L.CLEAR_NO)
    no:SetScript("OnClick", function()
        confirm:Hide()
    end)
    f.confirm = confirm
end

-- The panel's width: every text of a row's second line fits, also next to the scroll bar (FRV-1061). text: a font string
-- of that line's font
local function PanelWidth(text)
    local widest = 0
    local function Measure(...)
        text:SetText(string_format(...))
        local width = text:GetStringWidth()
        if type(width) == "number" and not ns.IsSecret(width) then
            widest = math_max(widest, width)
        end
    end
    for _, station in pairs(ns.STATIONS) do
        Measure(L.ROW_STATION, station.profession, station.name)
        Measure(L.ROW_NONE, station.profession)
        Measure(L.ROW_CRAFT_FIRST, station.profession)
        Measure(L.ROW_UNLEARNED, station.profession)
        Measure(L.ROW_CAN_MAKE, station.profession, ns.MAX_COUNT, ns.MAX_COUNT)
        Measure(L.ROW_COOLDOWN, station.profession, string_format(L.DURATION_HOURS, 23, 59))
    end
    text:SetText("")
    if widest <= 0 then
        return FALLBACK_W
    end
    -- and a little room, the client cuts a text that is a fraction too wide
    return math_max(MIN_W, math_ceil(widest) + 4 + ROW_BESIDE + LIST_LEFT + LIST_RIGHT_BAR)
end

-- About once a second while the panel shows, never in a fight: a station that stands near you now or no more, and the
-- end of the camp features' cooldown, come without an event
local function CheckStations(self, elapsed)
    self.sinceCheck = (self.sinceCheck or 0) + elapsed
    if self.sinceCheck < STATION_CHECK then
        return
    end
    self.sinceCheck = 0
    if not InCombatLockdown() and stations and ns.Stations().key ~= stations.key then
        ns.UpdatePanel()
    end
end

-- Build the panel (on first use)
local function CreatePanel()
    local ok, f = pcall(CreateFrame, "Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
    if not ok or not f then
        f = CreateFrame("Frame", FRAME_NAME, UIParent)
        local background = f:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints()
        background:SetColorTexture(0, 0, 0, 0.88)
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
    end
    frame = f
    local measure = f:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    measure:Hide()
    W = PanelWidth(measure)
    f:SetSize(W, H)
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetDontSavePosition(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    -- a docked panel follows the profession window; a free one is dragged and keeps its place
    f:SetScript("OnDragStart", function(self)
        if not self.docked then
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if not self.docked then
            local point, _, relPoint, x, y = self:GetPoint()
            ns.SetPanelPosition({ point = point, relPoint = relPoint, x = x, y = y })
        end
    end)
    f:SetScript("OnShow", ns.UpdatePanel)
    f:SetScript("OnUpdate", CheckStations)
    f:SetScript("OnHide", function(self)
        self.confirm:Hide()
        CancelDrag()
        -- the settings page had it above the Options window
        self:SetFrameStrata("MEDIUM")
    end)
    tinsert(UISpecialFrames, FRAME_NAME)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", f, "TOP", 0, -6)
    title:SetText(L.PANEL_TITLE)
    if type(f.TitleText) == "table" and f.TitleText.SetText then
        f.TitleText:SetText("")
    end

    -- the list's place: its lower edge rises while the bag space line shows
    local area = CreateFrame("Frame", nil, f)
    area:SetPoint("TOPLEFT", f, "TOPLEFT", 0, LIST_TOP)
    area:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, LIST_BOTTOM)
    f.area = area

    -- the list
    local box = CreateFrame("Frame", nil, f, "WowScrollBoxList")
    local bar = CreateFrame("EventFrame", nil, f, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", area, "TOPRIGHT", -SCROLL_BAR_X, 0)
    bar:SetPoint("BOTTOMLEFT", area, "BOTTOMRIGHT", -SCROLL_BAR_X, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_H)
    view:SetElementInitializer("Button", InitRow)
    ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    -- the bar shows only when the rows do not fit; without it the rows reach the right edge
    local topLeft = CreateAnchor("TOPLEFT", area, "TOPLEFT", LIST_LEFT, 0)
    ScrollUtil.AddManagedScrollBarVisibilityBehavior(box, bar,
        { topLeft, CreateAnchor("BOTTOMRIGHT", area, "BOTTOMRIGHT", -LIST_RIGHT_BAR, 0) },
        { topLeft, CreateAnchor("BOTTOMRIGHT", area, "BOTTOMRIGHT", -LIST_RIGHT, 0) })
    AddDragging(box)
    f.scrollBox = box
    f.scrollBar = bar

    local empty = f:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    empty:SetPoint("CENTER", box, "CENTER", 0, 0)
    empty:SetWidth(W - 60)
    empty:SetText(L.EMPTY_LIST)
    f.empty = empty

    -- the status of the next step and the buttons
    local line = f:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.45, 0.45, 0.45, 0.6)
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, LIST_BOTTOM - 4)
    line:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, LIST_BOTTOM - 4)

    local status = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    status:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 14, LIST_BOTTOM - 12)
    status:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -14, LIST_BOTTOM - 12)
    -- room for three lines: a run's status names the batch, the row after it or why it stopped
    status:SetHeight(42)
    status:SetJustifyH("LEFT")
    status:SetJustifyV("TOP")
    f.status = status

    local process = CreateFrame("Button", "ForeverCraftQueueProcessButton", f, "UIPanelButtonTemplate")
    process:SetSize(170, 26)
    process:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 12)
    process:SetScript("OnClick", function()
        ns.Process("button")
    end)
    f.process = process

    local clear = CreateFrame("Button", "ForeverCraftQueueClearButton", f, "UIPanelButtonTemplate")
    clear:SetSize(130, 26)
    clear:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 12)
    clear:SetText(L.CLEAR)
    clear:SetScript("OnClick", function()
        ns.ClearQueue(false)
    end)
    f.clear = clear

    CreateSpace(f)
    CreateConfirm(f)
    f:Hide()
end

-- Show the panel (docked next to the open profession window while that option is on)
function ns.ShowPanel()
    if not ns.IsEnabled() then
        return
    end
    if not frame then
        CreatePanel()
    end
    PlacePanel()
    if frame:IsShown() then
        ns.UpdatePanel()
    else
        frame:Show()
    end
end

function ns.HidePanel()
    if frame then
        frame:Hide()
    end
end

-- Show the panel above the Options window (strata HIGH) until it closes: the settings page's button
function ns.ShowPanelAbove()
    ns.ShowPanel()
    if frame then
        frame:SetFrameStrata("DIALOG")
        frame:Raise()
    end
end

function ns.TogglePanel()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        ns.ShowPanel()
    end
end

-- Ask before Clear queue empties the queue (the panel's confirmation)
function ns.AskClear()
    ns.ShowPanel()
    if not frame then
        return
    end
    frame.confirm.text:SetText(string_format(L.CLEAR_CONFIRM, #ns.Queue()))
    frame.confirm:Show()
end

-- After a settings change: the place of a shown panel, hidden while the AddOn is off
function ns.ApplyPanelSettings()
    if not (frame and frame:IsShown()) then
        return
    end
    if not ns.IsEnabled() then
        frame:Hide()
        return
    end
    PlacePanel()
    ns.UpdatePanel()
end

-- The profession window opens the panel with it only while the option autoOpen is on, docks a panel
-- that is open already, and hides a docked panel with it (HookScript leaves Blizzard's scripts alone). A window that
-- comes back within a few seconds only switched professions (Camelot hides it when a trade skill closes): the docked
-- panel it closed comes back with it, so a switch of professions during a run keeps the panel (FRV-220).
function ns.HookProfessionsFrame()
    if not ProfessionsFrame or ns.professionsFrameHooked then
        return
    end
    ns.professionsFrameHooked = true
    ProfessionsFrame:HookScript("OnShow", function()
        local switched = hiddenAt ~= nil and GetTime() - hiddenAt < SWITCH_TIME
        hiddenAt = nil
        if ns.IsEnabled() and (ns.GetDB().autoOpen or switched or (frame and frame:IsShown())) then
            ns.ShowPanel()
        end
    end)
    ProfessionsFrame:HookScript("OnHide", function()
        if frame and frame.docked then
            hiddenAt = frame:IsShown() and GetTime() or nil
            frame:Hide()
        end
    end)
end

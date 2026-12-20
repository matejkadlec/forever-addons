local _, ns = ...

local L = ns.L

-- "Add All to Queue", "Open Queue" and "Add to Queue" on the profession window's crafting page (Blizzard_Professions,
-- loaded on demand), in two rows above Create All, the counterparts of Blizzard's Create All and Create (FRV-384):
--   row 1:  [Add All to Queue]                [Open Queue]   (Open Queue above Track Recipe, FRV-393)
--   row 2:  [Add to Queue]                   [ ] Track Recipe   (level with Blizzard's checkbox)
--   Blizzard's row: [Create All [23]] < 13 > [Create]
-- Add All to Queue queues the selected recipe with the count Create All shows (the page's own GetCraftableCount: what
-- the bags hold the materials for), Add to Queue with the number in the count box (what Create would make); both set
-- a queued recipe to their count. Open Queue shows the queue panel. All three use Create All's own template (the
-- page's GetButtonTemplate: Camelot's red button with the golden border and font) and height; the two add buttons
-- start at Create All's left edge with one width (Create All's, wider only when a text needs it), Open Queue is as
-- wide as its text and ends where the Track Recipe label ends, and row 1 keeps the gap above row 2 that row 2 keeps
-- above Create All. The page is only read and hooked with hooksecurefunc / HookScript; nothing is written onto
-- Blizzard's frames.

local ipairs = ipairs
local pcall = pcall
local type = type
local math_floor = math.floor
local math_max = math.max
local string_format = string.format
local CreateFrame = CreateFrame

-- The tooltip's red line, Blizzard's red font color when it is there
local RED_R, RED_G, RED_B = 1, 0.125, 0.125
if RED_FONT_COLOR and RED_FONT_COLOR.GetRGB then
    RED_R, RED_G, RED_B = RED_FONT_COLOR:GetRGB()
end

-- Room between the rows when there is no Track Recipe checkbox to level row 2 with (or before the gap could be
-- measured), and between Add All to Queue and Open Queue when there is no Track Recipe label to end Open Queue at
local BUTTON_GAP = 4
-- The red button's height when Create All has none to read (SharedButtonSmallTemplate)
local BUTTON_HEIGHT = 28
-- What Blizzard's fit-to-text red buttons add to their text's width (fitTextWidthPadding)
local TEXT_PADDING = 30

local allButton -- Add All to Queue (row 1)
local openButton -- Open Queue (row 1)
local addButton -- Add to Queue (row 2)
local rowSpan -- our invisible frame from Create All's bottom to row 2's middle (nil without the checkbox)
local buttonHeight = BUTTON_HEIGHT
local rowGap -- the gap row 1 keeps above row 2 now (nil until placed)
local hooked = false

-- The profession window's crafting page, or nil before Blizzard_Professions loaded
local function Page()
    return ProfessionsFrame and ProfessionsFrame.CraftingPage
end

-- The normal materials of a recipe: { { itemID, need (per craft), name }, ... } from its schematic (reagent slots of
-- the Basic type; Blizzard_ProfessionsTemplates reads the same)
local function ReadReagents(recipeID)
    local reagents = {}
    local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
    if not ok or type(schematic) ~= "table" or type(schematic.reagentSlotSchematics) ~= "table" then
        return reagents
    end
    local basic = (Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic) or 1
    for _, slot in ipairs(schematic.reagentSlotSchematics) do
        local first = type(slot) == "table" and slot.reagentType == basic and type(slot.reagents) == "table"
            and slot.reagents[1]
        local itemID = type(first) == "table" and first.itemID
        local need = slot.quantityRequired
        if ns.IsPositiveInteger(itemID) and ns.IsPositiveInteger(need) then
            reagents[#reagents + 1] = { itemID = itemID, need = need, name = ns.NameOf(itemID) }
        end
    end
    return reagents
end
ns.ReadReagents = ReadReagents

-- The recipe the crafting page shows, as the queue's row data ({ recipeID, name, icon, skillLine, profession,
-- reagents }), or nil when there is none or it cannot be crafted from your own window
function ns.ReadSelectedRecipe()
    local page = Page()
    local form = page and page.SchematicForm
    if not (form and form.GetRecipeInfo and ns.OpenSkillLine()) then
        return nil
    end
    local recipeInfo = form:GetRecipeInfo()
    if type(recipeInfo) ~= "table" or recipeInfo.learned ~= true then
        return nil
    end
    local recipeID = recipeInfo.recipeID
    if ns.IsSecret(recipeID) or not ns.IsPositiveInteger(recipeID) then
        return nil
    end
    local profession = C_TradeSkillUI.GetBaseProfessionInfo()
    return {
        recipeID = recipeID,
        name = recipeInfo.name,
        icon = recipeInfo.icon,
        -- the profession Process queue opens for this row (OpenTradeSkill takes the base profession's ID)
        skillLine = ns.OpenSkillLine(),
        profession = type(profession) == "table" and profession.professionName or nil,
        reagents = ReadReagents(recipeID)
    }
end

-- What Create All shows for the selected recipe ("Create All [19]" -> 19): the page's own GetCraftableCount, which
-- ValidateControls formats into Create All's text (it only reads the transaction and the bags); the game's count of
-- the recipe list ("[19]" after its name) when the page cannot answer; 0 when neither can
local function CraftableCount()
    local page = Page()
    if page and page.GetCraftableCount then
        local ok, count = pcall(page.GetCraftableCount, page)
        if ok and not ns.IsSecret(count) and type(count) == "number" then
            return count >= 1 and math_floor(count) or 0
        end
    end
    local form = page and page.SchematicForm
    local recipeInfo = form and form.GetRecipeInfo and form:GetRecipeInfo()
    local recipeID
    if type(recipeInfo) == "table" then
        recipeID = recipeInfo.recipeID
    end
    if not ns.IsSecret(recipeID) and ns.IsPositiveInteger(recipeID) then
        local ok, count = pcall(C_TradeSkillUI.GetCraftableCount, recipeID)
        if ok and not ns.IsSecret(count) and type(count) == "number" and count >= 1 then
            return math_floor(count)
        end
    end
    return 0
end

-- The number in Blizzard's count box between Create All and Create ("< 13 >" -> 13): what Create crafts (its click
-- passes CreateMultipleInputBox:GetValue(), the spinner's value, which follows every keystroke); 1, the box's lowest
-- number, when the box cannot answer
local function BoxCount()
    local page = Page()
    local box = page and page.CreateMultipleInputBox
    if box and box.GetValue then
        local ok, count = pcall(box.GetValue, box)
        if ok and not ns.IsSecret(count) and type(count) == "number" and count >= 1 then
            return math_floor(count)
        end
    end
    return 1
end

-- How many crafts of the selected recipe the queue's products cover while Create All shows 0 (the rows in the queue make
-- what your bags lack, FRV-789); 0 when they do not. info: the recipe, read when not given
local function CoveredByQueue(info)
    if #ns.Queue() == 0 then
        return 0
    end
    info = info or ns.ReadSelectedRecipe()
    return info and ns.CoveredCrafts(ns.Materials(), info, ns.CountOf) or 0
end

-- A button's tooltip: its title and what it does, and for the add buttons, while the bags hold the materials for none,
-- that the queue makes them or in red why the buttons are off
local function ShowTooltip(owner, title, text, needsMaterials)
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:SetText(title, 1, 1, 1)
    GameTooltip:AddLine(text, nil, nil, nil, true)
    if needsMaterials and CraftableCount() < 1 then
        local covered = CoveredByQueue()
        if covered >= 1 then
            GameTooltip:AddLine(string_format(L.ADD_TOOLTIP_COVERED, covered), 0.3, 1, 0.3, true)
        else
            GameTooltip:AddLine(L.ADD_TOOLTIP_NONE, RED_R, RED_G, RED_B, true)
        end
    end
    GameTooltip:Show()
end

-- Add All to Queue's tooltip
local function ShowAllTooltip(self)
    ShowTooltip(self, L.ADD_ALL_TOOLTIP_TITLE, L.ADD_ALL_TOOLTIP, true)
end

-- Add to Queue's tooltip
local function ShowAddTooltip(self)
    ShowTooltip(self, L.ADD_TOOLTIP_TITLE, L.ADD_TOOLTIP, true)
end

-- Open Queue's tooltip
local function ShowOpenTooltip(self)
    ShowTooltip(self, L.OPEN_TOOLTIP_TITLE, L.OPEN_TOOLTIP, false)
end

-- Queue the selected recipe while the bags, or the queue's products, hold the materials for at least one craft: with the
-- count Create All shows (all; where it shows 0, what the queue's products cover) or the count box's number; a queued
-- recipe is set to it
local function QueueSelected(all)
    local info = ns.ReadSelectedRecipe()
    if not info then
        ns.PrintError(L.ERROR_ADD)
        return
    end
    local craftable = CraftableCount()
    if craftable < 1 then
        craftable = CoveredByQueue(info)
    end
    if craftable < 1 then
        ns.PrintError(L.ERROR_ADD_NONE)
        return
    end
    ns.AddRecipe(info, all and craftable or BoxCount())
end

-- Add All to Queue's click: the count Create All shows
local function OnAllClick()
    QueueSelected(true)
end

-- Add to Queue's click: the count box's number
local function OnAddClick()
    QueueSelected(false)
end

-- Open Queue's click: the panel, docked next to the profession window while that option is on
local function OnOpenClick()
    if ns.ShowPanel then
        ns.ShowPanel()
    end
end

-- The gap between row 2 and Create All: row 2's middle is the Track Recipe checkbox's, wherever Blizzard puts it, so
-- it is measured on our invisible frame from Create All's bottom to that middle (minus half a button and Create All);
-- BUTTON_GAP without the checkbox (row 2 sits that far above Create All); nil while the page has not been laid out
local function MeasureGap()
    if not rowSpan then
        return BUTTON_GAP
    end
    local span = rowSpan:GetHeight()
    if type(span) ~= "number" or ns.IsSecret(span) then
        return nil
    end
    local gap = math_floor(span - 1.5 * buttonHeight + 0.5)
    if gap < 0 then
        return nil
    end
    return gap
end

-- Row 1 sits as far above row 2 as row 2 above Create All; until the gap can be measured, BUTTON_GAP above it, and
-- a gap measured once stays while the page cannot be measured (a hidden window)
local function PlaceTopRow()
    if not allButton then
        return
    end
    local gap = MeasureGap()
    if gap == nil then
        if rowGap then
            return
        end
        gap = BUTTON_GAP
    end
    if gap ~= rowGap then
        rowGap = gap
        allButton:ClearAllPoints()
        allButton:SetPoint("BOTTOMLEFT", addButton, "TOPLEFT", 0, gap)
    end
end

-- What a red button needs for its text: the text's width plus the template's padding
local function TextWidth(button)
    return math_floor(button:GetTextWidth() + TEXT_PADDING + 0.5)
end

-- Show both add buttons while the page shows a recipe you can craft (Blizzard shows its Create button then), usable
-- while the bags or the queue's products hold the materials for at least one, and Open Queue whenever the AddOn is on
function ns.UpdateAddButton()
    if not addButton then
        return
    end
    local page = Page()
    local createButton = page and page.CreateButton
    local enabled = ns.IsEnabled()
    local shown = enabled and createButton ~= nil and createButton:IsShown()
    allButton:SetShown(shown)
    addButton:SetShown(shown)
    openButton:SetShown(enabled)
    if not enabled then
        return
    end
    PlaceTopRow()
    if not shown then
        return
    end
    -- one width for both: Create All's (which grows with its count's digits), wider only when a text needs it
    local width = page.CreateAllButton:GetWidth()
    if type(width) ~= "number" then
        width = 0
    end
    width = math_max(width, TextWidth(allButton), TextWidth(addButton))
    allButton:SetWidth(width)
    addButton:SetWidth(width)
    local usable = CraftableCount() >= 1 or CoveredByQueue() >= 1
    allButton:SetEnabled(usable)
    addButton:SetEnabled(usable)
    -- a tooltip open on a button follows the bags
    if GameTooltip:IsOwned(allButton) then
        ShowAllTooltip(allButton)
    elseif GameTooltip:IsOwned(addButton) then
        ShowAddTooltip(addButton)
    end
end

-- A red button of the page's own template on the page, with its tooltip (the classic red panel button when that
-- template cannot be created); its tooltip shows while it is disabled too
local function CreatePageButton(page, name, text, onClick, onEnter)
    local template = "SharedButtonSmallTemplate"
    if page.GetButtonTemplate then
        local ok, pageTemplate = pcall(page.GetButtonTemplate, page)
        if ok and type(pageTemplate) == "string" then
            template = pageTemplate
        end
    end
    local ok, created = pcall(CreateFrame, "Button", name, page, template)
    if not ok or not created then
        created = CreateFrame("Button", name, page, "UIPanelButtonTemplate")
    end
    created:SetText(text)
    created:SetMotionScriptsWhileDisabled(true)
    created:SetScript("OnClick", onClick)
    created:SetScript("OnEnter", onEnter)
    created:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    return created
end

-- Create the buttons and hook the page once Blizzard_Professions has loaded
function ns.HookProfessions()
    local page = Page()
    if hooked or not (page and page.CreateAllButton) then
        return
    end
    hooked = true

    local createAll = page.CreateAllButton
    local height = createAll:GetHeight()
    if type(height) == "number" and height >= 1 then
        buttonHeight = height
    end
    -- the schematic form's art shares the page's frame level and would cover textures at that level
    local form = page.SchematicForm
    local level = (form and form:GetFrameLevel() or page:GetFrameLevel()) + 2

    -- Row 2: Add to Queue starts at Create All's left edge (ns.UpdateAddButton gives it its width); its vertical middle
    -- is the Track Recipe checkbox's. Two invisible frames of our own carry that: one from Create All's bottom left
    -- corner to the middle of the checkbox's right edge, and one cut from it to Create All's width, whose top edge is
    -- the row's middle (and whose height MeasureGap reads). Without the checkbox the row sits BUTTON_GAP above Create
    -- All.
    addButton = CreatePageButton(page, "ForeverCraftQueueAddButton", L.ADD_TO_QUEUE, OnAddClick, ShowAddTooltip)
    local track = form and form.TrackRecipeCheckbox
    if type(track) == "table" then
        local reach = CreateFrame("Frame", nil, page)
        reach:SetPoint("BOTTOMLEFT", createAll, "BOTTOMLEFT")
        reach:SetPoint("TOPRIGHT", track, "RIGHT")
        rowSpan = CreateFrame("Frame", nil, page)
        rowSpan:SetPoint("TOPLEFT", reach, "TOPLEFT")
        rowSpan:SetPoint("BOTTOMRIGHT", createAll, "BOTTOMRIGHT")
        addButton:SetPoint("LEFT", rowSpan, "TOPLEFT")
    else
        addButton:SetPoint("BOTTOMLEFT", createAll, "TOPLEFT", 0, BUTTON_GAP)
    end
    addButton:SetHeight(buttonHeight)
    addButton:SetFrameLevel(level)

    -- Row 1: Add All to Queue above Add to Queue (PlaceTopRow anchors it), Open Queue at the row's right side
    allButton = CreatePageButton(page, "ForeverCraftQueueAddAllButton", L.ADD_ALL_TO_QUEUE, OnAllClick,
        ShowAllTooltip)
    allButton:SetHeight(buttonHeight)
    allButton:SetFrameLevel(level)
    PlaceTopRow()

    -- Open Queue at the right side of row 1, above Track Recipe (FRV-393): an invisible frame of our own from Add All
    -- to Queue's top left corner to the checkbox label's bottom right corner carries it, its top is row 1's top and its
    -- right edge the label's end. Without the label Open Queue sits right of Add All to Queue.
    openButton = CreatePageButton(page, "ForeverCraftQueueOpenButton", L.OPEN_QUEUE, OnOpenClick, ShowOpenTooltip)
    local label = type(track) == "table" and track.Text
    if type(label) == "table" then
        local corner = CreateFrame("Frame", nil, page)
        corner:SetPoint("TOPLEFT", allButton, "TOPLEFT")
        corner:SetPoint("BOTTOMRIGHT", label, "BOTTOMRIGHT")
        openButton:SetPoint("TOPRIGHT", corner, "TOPRIGHT")
    else
        openButton:SetPoint("LEFT", allButton, "RIGHT", BUTTON_GAP, 0)
    end
    openButton:SetSize(TextWidth(openButton), buttonHeight)
    openButton:SetFrameLevel(level)

    -- Blizzard decides there whether Create shows (a learned recipe, your own window)
    if page.ValidateControls then
        hooksecurefunc(page, "ValidateControls", ns.UpdateAddButton)
    end
    -- the page is laid out after it shows: the gap between the rows is measured again a moment later
    page:HookScript("OnShow", function()
        ns.UpdateAddButton()
        C_Timer.After(0, PlaceTopRow)
    end)
    ns.UpdateAddButton()

    if ns.HookProfessionsFrame then
        ns.HookProfessionsFrame()
    end
end

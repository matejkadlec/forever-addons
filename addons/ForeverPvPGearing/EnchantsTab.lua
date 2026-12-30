local _, ns = ...

-- The enchants in the window (FRV-685): the block of a slot's three best with materials, cost and who can make them, used
-- by the plan's detail side ("Enchants for this slot") and by the Enchants tab, and that tab: the worn pieces that take
-- an enchant, each with the one on it and the best one. The logic is EnchantAdvice.lua's; Window.lua lists the tab.

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local string_format = string.format
local CreateFrame = CreateFrame

local LEFT, LIST_W = 16, 424
local ROW_H, ICON = 34, 26
-- The columns of a row: what is worn, and the best enchant
local WORN_X, WORN_W, BEST_X, BEST_W = 36, 186, 228, 192
local SIDE_X, SIDE_W = LEFT + LIST_W + 14, 328

local COLORS = ns.TEXT_COLORS

local function SetColor(text, color)
    text:SetTextColor(color[1], color[2], color[3])
end

-- An item's name without colors, for the chat box: a text there is not drawn again, so one still to come is told by its ID
local function PlainName(item)
    local known = ns.KnownItem(item)
    return known and known.name or string_format(L.ITEM_UNNAMED, item)
end

--------------------------------------------------------------------------------
-- One enchant: its name and effect, its materials, its cost, who can make it
--------------------------------------------------------------------------------

-- Shift+click puts an enchant's materials into the chat box that is open; true when it was that click
local function LinkMaterials(spell)
    if not (spell and IsModifiedClick("CHATLINK")) then
        return false
    end
    local text = ns.MaterialsText(spell, PlainName)
    local box = ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow()
    if text == "" then
        ns.Print(L.ENCHANT_NO_MATERIALS)
    elseif box then
        box:Insert(ns.ENCHANTS[spell].name .. ": " .. text)
    else
        ns.Print(L.ENCHANT_NO_CHAT)
    end
    return true
end

-- A material: its count and name, with the item's tooltip
local function CreateMaterial(block)
    local material = CreateFrame("Button", nil, block)
    material.text = ns.CreateText(material, "GameFontHighlightSmall")
    material.text:SetPoint("LEFT")
    material.text:SetWordWrap(false)
    material:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.item)
        GameTooltip:Show()
    end)
    material:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    material:SetScript("OnClick", function()
        LinkMaterials(block.spell)
    end)
    return material
end

local function CreateBlock(parent, width)
    local block = CreateFrame("Button", nil, parent)
    block:SetWidth(width)
    local over = block:CreateTexture(nil, "HIGHLIGHT")
    over:SetAllPoints()
    over:SetColorTexture(1, 1, 1, 0.06)
    block.name = ns.CreateText(block, "GameFontHighlight", width)
    block.cost = ns.CreateText(block, "GameFontHighlightSmall", width)
    block.who = ns.CreateText(block, "GameFontDisableSmall", width)
    block.materials = {}
    block:SetScript("OnClick", function(self)
        LinkMaterials(self.spell)
    end)
    return block
end

-- Lay the materials out like words, as many in a line as fit; returns the height
local function SetMaterials(block, reagents, top, width)
    local x, y, line = 0, top, 14
    for i, reagent in ipairs(reagents) do
        local material = block.materials[i]
        if not material then
            material = CreateMaterial(block)
            block.materials[i] = material
        end
        material.item = reagent[1]
        material.text:SetText(string_format(L.ENCHANT_MATERIAL, reagent[2], ns.ItemName(reagent[1]))
            .. (i < #reagents and "," or ""))
        local wide = material.text:GetStringWidth()
        if x > 0 and x + wide > width then
            x, y = 0, y + line
        end
        material:SetSize(wide > 1 and wide or 1, line)
        material:SetPoint("TOPLEFT", block, "TOPLEFT", x, -y)
        material:Show()
        x = x + wide + 5
    end
    for i = #reagents + 1, #block.materials do
        block.materials[i]:Hide()
    end
    return #reagents > 0 and y - top + line + 2 or 0
end

local function SetBlock(block, index, spell, width)
    local enchant, y = ns.ENCHANTS[spell], 0
    block.spell = spell
    local function Put(text, value, color)
        text:SetShown(value ~= nil)
        if value then
            text:SetText(value)
            if color then
                SetColor(text, color)
            end
            text:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -y)
            y = y + text:GetStringHeight() + 2
        end
    end
    Put(block.name, string_format(L.ENCHANT_TITLE, index, enchant.name, enchant.text))
    y = y + SetMaterials(block, enchant.reagents or {}, y, width)
    local cost, makers = ns.EnchantCost(spell, ns.MaterialPrice), ns.MakersOf(spell)
    Put(block.cost, cost and string_format(L.ENCHANT_COST, ns.CostText(cost, ns.ItemName)) or nil)
    -- green when one of the player's characters can make it
    Put(block.who, ns.MakersText(spell, makers), #makers > 0 and COLORS.GREEN or COLORS.GREY)
    block:SetHeight(y)
    return y
end

--------------------------------------------------------------------------------
-- The section of a slot
--------------------------------------------------------------------------------

-- "Enchants for this slot" on a frame, hidden until ns.RefreshEnchants fills it
function ns.CreateEnchants(parent, width)
    local section = CreateFrame("Frame", nil, parent)
    section:SetWidth(width)
    section.title = ns.CreateText(section, "GameFontNormal", width)
    section.title:SetPoint("TOPLEFT")
    section.title:SetText(L.ENCHANTS_SECTION)
    section.seal = ns.CreateText(section, "GameFontHighlightSmall", width)
    section.seal:SetText(L.ENCHANT_AFTER_SEAL)
    SetColor(section.seal, COLORS.ORANGE)
    section.note = ns.CreateText(section, "GameFontDisableSmall", width)
    section.blocks, section.width = {}, width
    section:Hide()
    return section
end

-- Fill a section with a slot's best enchants; returns its height. kind: the weapon's subclass, seal: whether to say that
-- the enchant should wait for the seal
function ns.RefreshEnchants(section, slot, kind, seal)
    local by, y = ns.EnchantBasis(), 20
    local top = by and ns.TopEnchants(slot, by, kind, ns.EnchantFilter()) or {}
    section.seal:SetShown(seal == true)
    if seal then
        section.seal:SetPoint("TOPLEFT", section, "TOPLEFT", 0, -y)
        y = y + section.seal:GetStringHeight() + 6
    end
    for i, entry in ipairs(top) do
        local block = section.blocks[i]
        if not block then
            block = CreateBlock(section, section.width)
            section.blocks[i] = block
        end
        block:SetPoint("TOPLEFT", section, "TOPLEFT", 0, -y)
        block:Show()
        y = y + SetBlock(block, i, entry.spell, section.width) + 8
    end
    for i = #top + 1, #section.blocks do
        section.blocks[i].spell = nil
        section.blocks[i]:Hide()
    end
    local note = not ns.HasPrices() and L.ENCHANTS_NO_PRICES or nil
    if #top == 0 then
        note = ns.NoEnchantText(slot, by, kind, ns.GetDB().onlyMyEnchants)
    end
    section.note:SetShown(note ~= nil)
    if note then
        section.note:SetText(note)
        section.note:SetPoint("TOPLEFT", section, "TOPLEFT", 0, -y)
        y = y + section.note:GetStringHeight() + 4
    end
    section:SetHeight(y)
    section:Show()
    return y
end

--------------------------------------------------------------------------------
-- The Enchants tab
--------------------------------------------------------------------------------

-- The worn slot's number the player clicked; nil, or nothing worn there: the first piece that has something to do is open
local chosen

local function CreateRow(tab, index)
    local row = CreateFrame("Button", nil, tab)
    row:SetSize(LIST_W, ROW_H)
    row:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT, -18 - (index - 1) * ROW_H)
    row.mark = row:CreateTexture(nil, "BACKGROUND")
    row.mark:SetAllPoints()
    row.mark:SetColorTexture(1, 0.82, 0, 0.15)
    local over = row:CreateTexture(nil, "HIGHLIGHT")
    over:SetAllPoints()
    over:SetColorTexture(1, 1, 1, 0.08)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ICON, ICON)
    row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
    local function Cell(font, x, width, y)
        local cell = ns.CreateText(row, font, width)
        cell:SetPoint("TOPLEFT", row, "TOPLEFT", x, y)
        cell:SetWordWrap(false)
        return cell
    end
    row.name, row.now = Cell("GameFontHighlightSmall", WORN_X, WORN_W, -5), Cell("GameFontHighlightSmall", WORN_X, WORN_W, -19)
    row.best, row.cost = Cell("GameFontHighlightSmall", BEST_X, BEST_W, -5), Cell("GameFontDisableSmall", BEST_X, BEST_W, -19)
    row:SetScript("OnClick", function(self)
        -- with Shift the best enchant's materials
        if not LinkMaterials(self.piece.best and self.piece.best.spell) then
            chosen = self.piece.place
            ns.RefreshWindow()
        end
    end)
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(self.piece.link)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    return row
end

function ns.CreateEnchantsTab(tab)
    for x, text in pairs({ [WORN_X] = L.ENCHANTS_WORN, [BEST_X] = L.ENCHANTS_BEST }) do
        local header = ns.CreateText(tab, "GameFontNormalSmall")
        header:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT + x, -2)
        header:SetText(text)
    end
    tab.rows = {}
    tab.empty = ns.CreateText(tab, "GameFontDisable", LIST_W)
    tab.empty:SetPoint("TOPLEFT", tab, "TOPLEFT", LEFT + 4, -24)
    tab.empty:SetText(L.ENCHANTS_NO_GEAR)
    tab.hint = ns.CreateText(tab, "GameFontDisableSmall", SIDE_X + SIDE_W - LEFT)
    tab.hint:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", LEFT, 2)

    tab.scroll, tab.side = ns.CreateScroll(tab, "ForeverPvPGearingFrameEnchants", SIDE_W)
    tab.scroll:SetPoint("TOPLEFT", tab, "TOPLEFT", SIDE_X, -4)
    tab.scroll:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", SIDE_X, 30)
    tab.side.name = ns.CreateText(tab.side, "GameFontNormalLarge", SIDE_W)
    tab.side.name:SetPoint("TOPLEFT")
    tab.side.now = ns.CreateText(tab.side, "GameFontHighlightSmall", SIDE_W)
    tab.side.enchants = ns.CreateEnchants(tab.side, SIDE_W)
end

-- A worn piece's enchant now, as text and color
local function NowText(piece)
    if piece.status == "none" then
        return L.ENCHANT_NO, COLORS.ORANGE
    end
    local spell = ns.SpellOfEnchantment(ns.LinkEnchant(piece.link), piece.slot)
    if piece.status == "unknown" then
        return spell and ns.ENCHANTS[spell].text or L.ENCHANT_NOT_KNOWN, COLORS.GREY
    end
    return ns.ENCHANTS[spell].text, piece.status == "done" and COLORS.GREEN or COLORS.WHITE
end

-- Its best enchant, as text, color, and what it costs
local function BestText(piece)
    if piece.status == "done" then
        return L.ENCHANT_DONE, COLORS.GREEN, ""
    elseif not piece.best then
        return piece.notOpen and L.ENCHANT_NOT_OPEN or L.ENCHANT_NOTHING, COLORS.GREY, ""
    end
    local spell = piece.best.spell
    local cost = ns.EnchantCost(spell, ns.MaterialPrice)
    return string_format(L.ENCHANT_BEST, ns.EnchantShortName(spell), ns.ENCHANTS[spell].text), COLORS.WHITE,
        cost and ns.CostText(cost) or L.ENCHANT_FOUND
end

-- open: whether its best enchants are the ones listed beside the rows
local function SetRow(row, piece, open)
    row.piece = piece
    -- asked for now, so a Shift+click has the materials' names
    for _, reagent in ipairs(piece.best and ns.ENCHANTS[piece.best.spell].reagents or {}) do
        ns.KnownItem(reagent[1])
    end
    ns.SetItemIcon(row.icon, piece.item)
    row.name:SetText(ns.ItemName(piece.item))
    local now, color = NowText(piece)
    row.now:SetText(now)
    SetColor(row.now, color)
    local best, bestColor, cost = BestText(piece)
    row.best:SetText(best)
    SetColor(row.best, bestColor)
    row.cost:SetText(cost)
    row.mark:SetShown(open)
    row:Show()
end

-- shown: what the window shows now (Window.lua)
function ns.RefreshEnchantsTab(tab, shown)
    local by, allowed = ns.EnchantBasis(), ns.EnchantFilter()
    local gear = by and ns.EnchantableGear(shown.char) or {}
    local piece, first
    for _, worn in ipairs(gear) do
        worn.status, worn.best = ns.EnchantStatus(worn.link, worn.slot, by, worn.kind, allowed)
        worn.notOpen = not worn.best and ns.NothingOpen(worn.slot, by, worn.kind)
        piece = worn.place == chosen and worn or piece
        first = first or (worn.status ~= "done" and worn.best and worn) or nil
    end
    piece = piece or first or gear[1]
    for i, worn in ipairs(gear) do
        tab.rows[i] = tab.rows[i] or CreateRow(tab, i)
        SetRow(tab.rows[i], worn, worn == piece)
    end
    for i = #gear + 1, #tab.rows do
        tab.rows[i]:Hide()
    end
    tab.empty:SetShown(#gear == 0)
    tab.hint:SetText(ns.AnyRecipes() and L.ENCHANTS_HINT or L.ENCHANTS_HINT_LEARN)
    tab.side:SetShown(piece ~= nil)
    if not piece then
        return
    end
    local side = tab.side
    side.name:SetText(ns.ItemName(piece.item))
    local now, color = NowText(piece)
    local y = side.name:GetStringHeight() + 4
    side.now:SetText(string_format(L.ENCHANT_NOW, L.SLOTS[piece.slot], now))
    SetColor(side.now, color)
    side.now:SetPoint("TOPLEFT", side, "TOPLEFT", 0, -y)
    y = y + side.now:GetStringHeight() + 12
    side.enchants:SetPoint("TOPLEFT", side, "TOPLEFT", 0, -y)
    y = y + ns.RefreshEnchants(side.enchants, piece.slot, piece.kind, ns.SealInPlan(shown.plan, piece.item))
    side:SetHeight(y)
    if side.place ~= piece.place then
        side.place = piece.place
        tab.scroll:SetVerticalScroll(0)
    end
end

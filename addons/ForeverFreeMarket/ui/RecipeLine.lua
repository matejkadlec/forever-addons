local _, FM = ...

-- Cost and profit in Blizzard's profession window (FRV-499, FRV-939; the numbers: trade/RecipeLine.lua), for the recipe
-- selected in your own window (not a linked, a guild's or an NPC's one):
--   To Craft: 1g 12s
--   Profit: 40s
-- Until 1.232 they were two lines of our own above Create All, beside Auctionator's "To Craft" and "Profit" with its own
-- numbers. Now the two stand where Auctionator writes them, as it writes them, with the numbers of the recipe's row on the
-- Craft tab (its tooltip on hover). Before the session's first numbers a grey line says how to get them (only the
-- marketplace computes, FRV-721).
--
-- Auctionator (Source_Mainline/CraftingInfo) draws both lines, and others its options add, in one font string, Total, of
-- its frame AuctionatorCraftingInfoProfessionsFrame. While ours show that string is hidden and ours stands at its place;
-- its frame, its Search button and its settings are left alone, and with ours off the string is back. Without Auctionator
-- ours stand at the same place, under the reagents.
--
-- The rules of that window (addons/ForeverCraftQueue/AGENTS.md): the page is only read and hooked (hooksecurefunc on
-- ValidateControls, which runs after every selection and bag change; HookScript); no field is written onto Blizzard's
-- frames, nothing protected is called.

local type = type
local ipairs = ipairs
local pcall = pcall
local math_abs = math.abs
local math_floor = math.floor
local math_max = math.max

local UNDER_REAGENTS = 5 -- as Auctionator's frame
local LINE_SPACING = 1.5 -- as its Total
local GREY, WHITE, RED = "|cFF9D9D9D", FM.COLOR.WHITE, "|cFFFF2020" -- (red: the client's RED_FONT_COLOR)

local line           -- our two lines on the recipe's form
local shownRow       -- the row they show
local shownTab       -- the tab it is on
local hidden = false -- Auctionator's lines are hidden by us

local function Page()
    local frame = _G.ProfessionsFrame
    return type(frame) == "table" and type(frame.CraftingPage) == "table" and frame.CraftingPage or nil
end

local function Answer(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if ok and not FM.IsSecret(value) then return value end
    return nil
end

local function Shown(frame)
    return type(frame) == "table" and Answer(frame.IsShown, frame) and true or false
end

-- The recipe ID selected in your own profession window, nil for none
local function Selected()
    local api, page = C_TradeSkillUI, Page()
    local form = page and page.SchematicForm
    if type(api) ~= "table" or type(form) ~= "table" then return nil end
    if Answer(api.IsTradeSkillLinked) or Answer(api.IsTradeSkillGuild) or Answer(api.IsNPCCrafting) then return nil end
    local info = Answer(form.GetRecipeInfo, form)
    local id = type(info) == "table" and info.recipeID
    return not FM.IsSecret(id) and type(id) == "number" and id or nil
end

---------------------------------------------------------------- the lines

local function RowTip(self)
    local row = shownRow
    if not row then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOPRIGHT")
    GameTooltip:SetText(FM.GetName(row.key), 1, 1, 1)
    FM.TipCraft(FM.RowTipWriter(GameTooltip, FM.RowTipView(shownTab)), row, shownTab)
    GameTooltip:Show()
end

local function HideTip() GameTooltip:Hide() end

-- Auctionator's frame on the form, nil without it (it makes it when the window first opens)
local function Auctionator(form)
    local frame = _G.AuctionatorCraftingInfoProfessionsFrame
    if type(frame) == "table" and type(frame.Total) == "table" and Answer(frame.GetParent, frame) == form then return frame end
    return nil
end

-- At Auctionator's lines, else where it would put them: under the reagents, or the slots below them
local function PlaceLine(form, other)
    line:ClearAllPoints()
    if other and Shown(other) then
        line:SetPoint("TOPLEFT", other, "TOPLEFT", 0, 0)
        return
    end
    local lowest = form.Reagents
    local function Look(frame)
        if not Shown(frame) then return end
        local mine, low = Answer(frame.GetBottom, frame), Answer(lowest.GetBottom, lowest)
        if mine and low and mine < low then lowest = frame end
    end
    Look(form.OptionalReagents)
    for _, frame in ipairs(type(form.extraSlotFrames) == "table" and form.extraSlotFrames or {}) do Look(frame) end
    local x = (Answer(form.Reagents.GetLeft, form.Reagents) or 0) - (Answer(lowest.GetLeft, lowest) or 0)
    line:SetPoint("TOPLEFT", lowest, "BOTTOMLEFT", x, -UNDER_REAGENTS)
end

-- An amount as Auctionator writes it: the coin icons, white, a loss red with a minus
local function Money(copper)
    if type(copper) ~= "number" then return GREY .. "no price yet|r" end
    local whole = math_floor(math_abs(copper) + 0.5)
    local text = type(GetMoneyString) == "function" and GetMoneyString(whole, true) or FM.FormatMoney(whole)
    return (copper < 0 and whole > 0 and RED .. "-" or WHITE) .. text .. "|r"
end

-- The lines follow the recipe selected, the numbers and the setting
function FM.RecipeLineUpdate()
    if not line then return end
    local form = Page().SchematicForm
    -- (a recipe without reagents has no cost: Auctionator writes nothing there either)
    local on = FM.GetSettings().recipeLine ~= false and FM.MarketEnabled() and Shown(form.Reagents)
    local spell = on and Selected() or nil
    local trade = FM.trade
    local computed = type(trade) == "table" and not trade.empty and not trade.rowless
    shownRow, shownTab = nil, nil
    if spell then shownRow, shownTab = FM.RecipeRow(spell) end
    local other = Auctionator(form)
    if other and (spell or hidden) then
        hidden = spell ~= nil
        other.Total:SetShown(not hidden)
    end
    line:SetShown(spell ~= nil)
    if not spell then return end
    if shownRow or computed then
        -- a recipe without a row has no price of ours, and never shows Auctionator's in its place
        local cost, profit
        if shownRow then cost, profit = FM.RecipeNumbers(shownRow) end
        line.text:SetText((_G.AUCTIONATOR_L_TO_CRAFT_COLON or "To Craft:") .. " " .. Money(cost) .. "\n"
            .. (_G.AUCTIONATOR_L_PROFIT_COLON or "Profit:") .. " " .. Money(profit))
    else
        line.text:SetText(GREY .. "Open the marketplace once\nfor cost and profit.|r") -- (as narrow as the two lines: Auctionator's Search stands right of them)
    end
    line:EnableMouse(shownRow ~= nil)
    line:SetSize(math_max(1, line.text:GetStringWidth()), math_max(1, line.text:GetStringHeight()))
    PlaceLine(form, other)
end

local function Create(form)
    line = CreateFrame("Frame", "ForeverMarketRecipeLine", form)
    line:SetFrameLevel(form:GetFrameLevel() + 2) -- over the form's art
    line.text = line:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    line.text:SetPoint("TOPLEFT", line, "TOPLEFT", 0, 0)
    line.text:SetJustifyH("LEFT")
    line.text:SetSpacing(LINE_SPACING)
    line:SetScript("OnEnter", RowTip)
    line:SetScript("OnLeave", HideTip)
    if FM.LayerGuest then FM.LayerGuest(line) end
end

local function Hook()
    local page = not line and Page()
    local form = page and page.SchematicForm
    if not (form and form.Reagents and page.HookScript) then return end
    Create(form)
    if page.ValidateControls then hooksecurefunc(page, "ValidateControls", FM.RecipeLineUpdate) end
    page:HookScript("OnShow", FM.RecipeLineUpdate)
    FM.RecipeLineUpdate()
end

FM.On("ADDON_LOADED", Hook) -- (Blizzard_Professions loads on demand)

local _, FM = ...

-- Cost and profit in Blizzard's profession window (FRV-499, FRV-939; the numbers: trade/RecipeLine.lua), for the recipe
-- selected in your own window (not a linked, a guild's or an NPC's one):
--   To Craft: 1g 12s
--   Profit: 40s
-- Until 1.232 they were two lines of our own above Create All, beside Auctionator's "To Craft" and "Profit" with its own
-- numbers. Now the two stand where Auctionator writes them, as it writes them, with the numbers of the recipe's row on the
-- Craft tab (its tooltip on hover), or, for a recipe without one, the ones the row would have (FRV-1258), so they are there
-- when the window opens. Profit only for what the AH takes: an enchant and a soulbound item have To Craft alone.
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
local WIDEST = 215 -- a longer text wraps: Auctionator's Search stands right of the lines, in its frame of 300
local GREY, WHITE, RED = "|cFF9D9D9D", FM.COLOR.WHITE, "|cFFFF2020" -- (red: the client's RED_FONT_COLOR)

local line           -- our lines on the recipe's form
local shown          -- the numbers they show (FM.RecipeNumbers)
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

-- The materials without a price, else the row's tooltip
local function RowTip(self)
    local missing, row = shown and shown.missing, shown and shown.row
    if not (missing or row) then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOPRIGHT")
    if missing then
        GameTooltip:SetText("Materials without a price", 1, 1, 1)
        for _, key in ipairs(missing) do GameTooltip:AddLine(FM.NoPriceText(key), 1, 0.82, 0, true) end
        GameTooltip:Show()
        return
    end
    GameTooltip:SetText(FM.GetName(row.key), 1, 1, 1)
    FM.TipCraft(FM.RowTipWriter(GameTooltip, FM.RowTipView(shown.tab)), row, shown.tab)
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
    local whole = math_floor(math_abs(copper) + 0.5)
    local text = type(GetMoneyString) == "function" and GetMoneyString(whole, true) or FM.FormatMoney(whole)
    return (copper < 0 and whole > 0 and RED .. "-" or WHITE) .. text .. "|r"
end

-- The lines' text; nil for none
local function Text(n)
    if not n then return nil end
    if n.unscanned then return GREY .. "Scan the AH once for prices|r" end
    local text = (_G.AUCTIONATOR_L_TO_CRAFT_COLON or "To Craft:") .. " "
    if n.cost then
        text = text .. Money(n.cost)
    elseif #n.missing == 1 then
        text = text .. GREY .. "no price for " .. FM.GetName(n.missing[1]) .. "|r"
    else
        text = text .. GREY .. "no price for " .. #n.missing .. " materials|r"
    end
    local profit = n.sale == "never" and GREY .. "never seen on the AH|r" or n.sale == "profit" and n.profit and Money(n.profit)
    if profit then text = text .. "\n" .. (_G.AUCTIONATOR_L_PROFIT_COLON or "Profit:") .. " " .. profit end
    return text
end

-- The lines follow the recipe selected, the numbers and the setting
function FM.RecipeLineUpdate()
    if not line then return end
    local form = Page().SchematicForm
    -- (a recipe without reagents has no cost: Auctionator writes nothing there either)
    local on = FM.GetSettings().recipeLine ~= false and FM.MarketEnabled() and Shown(form.Reagents)
    local spell = on and Selected() or nil
    -- (a closed window asks for nothing: it updates when it opens)
    local open = spell and Answer(form.IsVisible, form)
    shown = open and FM.RecipeNumbers(spell) or nil
    local other = Auctionator(form)
    if other and (spell or hidden) then
        -- a recipe without numbers of ours never shows Auctionator's in their place
        hidden = spell ~= nil
        other.Total:SetShown(not hidden)
    end
    local text = Text(shown)
    line:SetShown(text ~= nil)
    if not text then return end
    line.text:SetWidth(0)
    line.text:SetText(text)
    if line.text:GetStringWidth() > WIDEST then line.text:SetWidth(WIDEST) end
    line:EnableMouse((shown.missing or shown.row) ~= nil)
    line:SetSize(math_max(1, line.text:GetStringWidth()), math_max(1, line.text:GetStringHeight()))
    PlaceLine(form, other)
end

-- The same in the next frame, once for all that asks for it until then
local due = false
function FM.RecipeLineSoon()
    if due or not (line and Answer(line:GetParent().IsVisible, line:GetParent())) then return end
    due = true
    C_Timer.After(0, function()
        due = false
        FM.RecipeLineUpdate()
    end)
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
FM.On("TRADE_SKILL_LIST_UPDATE", FM.RecipeLineSoon)
-- An item's data the client did not have: a name, whether it binds, the vendor price (a failed answer is asked no more)
FM.On("GET_ITEM_INFO_RECEIVED", function(_, success)
    if success ~= false then FM.RecipeLineSoon() end
end)

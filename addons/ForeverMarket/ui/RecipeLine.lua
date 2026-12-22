local _, FM = ...

-- Cost, profit and "Shop materials" in Blizzard's profession window (FRV-499; the numbers: trade/RecipeLine.lua), for the
-- recipe selected in your own window (not a linked, a guild's or an NPC's one):
--   Materials 1g 12s  ·  List at 1g 60s
--   Profit +40s per craft            [ 20 ] [Shop materials]
-- They are the numbers of the recipe's row on the Craft tab, its tooltip on hover. The button shows the AH materials still
-- to buy for the number in the box on the FM Buy tab, as a click on that row does. The box is our own: Blizzard's count box
-- never goes above what your bags hold the materials for (SetupMultipleInputBox), so nothing would be missing for it.
-- Before the session's first numbers one grey line says how to get them (only the marketplace computes, FRV-721).
--
-- The rules of that window (addons/ForeverCraftQueue/AGENTS.md): the page is only read and hooked (hooksecurefunc on
-- ValidateControls, which runs on every selection and bag change; HookScript); no field is written onto Blizzard's
-- frames, nothing protected is called. Our frame hangs above Forever Craft Queue's upper row while its Open Queue shows,
-- else above Blizzard's Track Recipe checkbox; neither AddOn needs the other.

local type = type
local ipairs = ipairs
local pcall = pcall
local tonumber = tonumber
local tostring = tostring
local string_format = string.format
local math_floor = math.floor

-- From the page's bottom right corner (Camelot's page: Create All starts at -362, the Track Recipe checkbox ends 75 above
-- the bottom: Blizzard_ProfessionsCrafting.lua, OverrideArt and SetControlAnchors)
local LEFT, BOTTOM, WIDTH, HEIGHT = -358, 80, 338, 40
local QUEUE_GAP = 5
local TEXT_W = 176 -- the lower line, left of the number box and the button
local GREY, WHITE, GREEN, RED = "|cFF9D9D9D", FM.COLOR.WHITE, "|cFF40FF40", "|cFFFF5555"
local NO_PRICE = GREY .. "no price yet|r"

local line           -- our frame on the page
local shownRow       -- the Craft row it shows
local queueHooked = false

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

-- The units of an item in your bags, bank and mail
local function Held(key)
    return (tonumber((FM.Owned(key))) or 0) + (tonumber((FM.InMail(key))) or 0)
end

local function Crafts()
    local n = tonumber(line.count:GetText())
    return n and n >= 1 and math_floor(n) or 1
end

local function CraftsText(n)
    return FM.FormatCount(n) .. (n == 1 and " craft" or " crafts")
end

---------------------------------------------------------------- the button

local function Shop()
    local row = shownRow
    if not row then return end
    line.count:ClearFocus()
    if not FM.ahOpen then
        FM.Print("Open the Auction House: Shop materials then lists what this recipe still needs.")
        return
    end
    local n, name = Crafts(), FM.GetName(row.key)
    local needs = FM.RecipeNeeds(row, n, Held)
    if not needs[1] then
        FM.Print(string_format("Nothing to buy on the AH for %s of %s: you hold it, or a vendor sells it.", CraftsText(n), name))
        return
    end
    if FM.BuyTabOn() then
        FM.BuyShowSelection(name, needs)
    else
        FM.SearchAtAH(needs) -- FM Buy hidden or Auctionator's tabs used: as a click on a row
    end
end

local function ShopTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Shop materials", 1, 1, 1)
    GameTooltip:AddLine("Lists what you still have to buy on the Auction House for the number of crafts in the box, less what is in your bags, bank and mail.",
        nil, nil, nil, true)
    if not FM.ahOpen then GameTooltip:AddLine("Open the Auction House first.", 1, 0.33, 0.33, true) end
    GameTooltip:Show()
end

---------------------------------------------------------------- the line

local function RowTip(self)
    local row = shownRow
    if not row then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOPRIGHT")
    GameTooltip:SetText(FM.GetName(row.key), 1, 1, 1)
    FM.TipCraft(FM.RowTipWriter(GameTooltip, FM.RowTipView("latest")), row, "latest")
    GameTooltip:Show()
end

local function HideTip() GameTooltip:Hide() end

-- Above Forever Craft Queue's rows while they show (its two global button names), else above Track Recipe
local function Place()
    local open, top = _G.ForeverCraftQueueOpenButton, _G.ForeverCraftQueueAddAllButton
    local queue = type(open) == "table" and type(top) == "table" and open.IsShown ~= nil
    if queue and not queueHooked then
        queueHooked = true
        open:HookScript("OnShow", Place)
        open:HookScript("OnHide", Place)
    end
    local above = queue and open:IsShown() and "queue" or "page"
    if line.above == above then return end
    line.above = above
    line:ClearAllPoints()
    if above == "queue" then
        line:SetPoint("BOTTOMLEFT", top, "TOPLEFT", 4, QUEUE_GAP)
    else
        line:SetPoint("BOTTOMLEFT", Page(), "BOTTOMRIGHT", LEFT, BOTTOM)
    end
end

local function Money(copper)
    return type(copper) == "number" and WHITE .. FM.FormatMoney(copper) .. "|r" or NO_PRICE
end

local function Profit(copper)
    if type(copper) ~= "number" then return NO_PRICE end
    local color = copper > 0 and GREEN .. "+" or copper < 0 and RED or WHITE
    return color .. FM.FormatMoney(copper) .. "|r per craft"
end

-- The line follows the recipe selected, the numbers and the setting
function FM.RecipeLineUpdate()
    if not line then return end
    local on = FM.GetSettings().recipeLine ~= false and FM.MarketEnabled()
    local spell = on and Selected() or nil
    local trade = FM.trade
    local computed = type(trade) == "table" and not trade.empty and not trade.rowless
    shownRow = spell and FM.RecipeRow(spell) or nil
    local row = shownRow
    line:SetShown(row ~= nil or spell ~= nil and not computed)
    if not line:IsShown() then return end
    Place()
    line.count:SetShown(row ~= nil)
    line.bottom:SetWidth(row and TEXT_W or WIDTH) -- the profit ends left of the box
    line.shop:SetShown(row ~= nil)
    line.hover:SetShown(row ~= nil)
    if not row then
        line.top:SetText("")
        line.bottom:SetText(GREY .. "Open the marketplace once for this recipe's cost and profit.|r")
        return
    end
    local cost, listAt, profit = FM.RecipeNumbers(row)
    line.top:SetText("Materials " .. Money(cost) .. "  ·  List at " .. Money(listAt))
    line.bottom:SetText("Profit " .. Profit(profit))
end

local function Create(page)
    line = CreateFrame("Frame", "ForeverMarketRecipeLine", page)
    line:SetSize(WIDTH, HEIGHT)
    -- over the schematic form's art, as Forever Craft Queue's buttons
    line:SetFrameLevel((page.SchematicForm and page.SchematicForm:GetFrameLevel() or page:GetFrameLevel()) + 2)
    line.top = line:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    line.top:SetPoint("TOPLEFT", line, "TOPLEFT", 0, 0)
    line.bottom = line:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    line.bottom:SetPoint("LEFT", line, "BOTTOMLEFT", 0, 11)
    line.top:SetPoint("RIGHT", line, "RIGHT", 0, 0)
    for _, text in ipairs({ line.top, line.bottom }) do
        text:SetJustifyH("LEFT")
        text:SetWordWrap(false)
    end

    line.shop = CreateFrame("Button", nil, line, "UIPanelButtonTemplate")
    line.shop:SetSize(112, 22)
    line.shop:SetPoint("BOTTOMRIGHT", line, "BOTTOMRIGHT", 0, 0)
    line.shop:SetText("Shop materials")
    line.shop:SetScript("OnClick", Shop) -- guide: recipe.shop
    line.shop:SetScript("OnEnter", ShopTip)
    line.shop:SetScript("OnLeave", HideTip)

    line.count = CreateFrame("EditBox", nil, line, "InputBoxTemplate")
    line.count:SetSize(34, 20)
    line.count:SetPoint("RIGHT", line.shop, "LEFT", -6, 0)
    line.count:SetAutoFocus(false)
    line.count:SetNumeric(true)
    line.count:SetMaxLetters(4)
    line.count:SetJustifyH("CENTER")
    line.count:SetText("1")
    line.count:SetScript("OnEnterPressed", Shop)
    line.count:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    line.count:SetScript("OnEditFocusLost", function(self) self:SetText(tostring(Crafts())) end)
    line.count:SetScript("OnEnter", ShopTip)
    line.count:SetScript("OnLeave", HideTip)

    -- the numbers' tooltip, over the texts only
    line.hover = CreateFrame("Frame", nil, line)
    line.hover:SetPoint("TOPLEFT", line, "TOPLEFT", 0, 0)
    line.hover:SetPoint("BOTTOMRIGHT", line.count, "BOTTOMLEFT", -8, 0)
    line.hover:EnableMouse(true)
    line.hover:SetScript("OnEnter", RowTip)
    line.hover:SetScript("OnLeave", HideTip)
end

local function Hook()
    local page = not line and Page()
    if not (page and page.SchematicForm and page.HookScript) then return end
    Create(page)
    if page.ValidateControls then hooksecurefunc(page, "ValidateControls", FM.RecipeLineUpdate) end
    page:HookScript("OnShow", FM.RecipeLineUpdate)
    FM.RecipeLineUpdate()
end

FM.On("ADDON_LOADED", Hook) -- (Blizzard_Professions loads on demand)

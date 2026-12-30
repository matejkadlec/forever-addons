local _, FM = ...

-- The example row (FRV-1169): what the guided tour's "Rows are buttons" points at while the marketplace's tab has no row (a
-- new install before its first scan, a plan without a pick). A picture only: a frame of its own at the first row's place,
-- with fixed texts in the columns of the tab shown. It is in no list, plan, count or saved data, takes no mouse and goes
-- with the step
local T = FM.TableUI

local ipairs = ipairs

local ROW_H, MAX_COLUMNS, CurrentTab, ListShift, ColumnX = T.ROW_H, T.MAX_COLUMNS, T.CurrentTab, T.ListShift, T.ColumnX
local GREEN, YELLOW, WHITE, GREY = T.GREEN, T.YELLOW, T.WHITE, T.GREY

local ITEM = "Runecloth Bag"
local ICON = "Interface\\Icons\\INV_Misc_Bag_10_Green"
local STEPS = "Buy 20 Runecloth, craft 4 " .. ITEM .. "s, list them on the Auction House"

-- One craft told in every tab's columns, by their titles; amounts in copper as { n }
local NAMES = { Item = true, Pick = true, Recipe = true, Area = true }
local TEXTS = {
    ["#"] = "1", Type = GREEN .. "Craft and sell|r", Character = "You", Amount = "4", Invest = { 64000 }, Expected = { 88000 },
    ["On AH"] = "12", ["C/8h"] = "5", ["C/24h"] = "14", ["Conf."] = "90%", PPD = { 220000 }, PPG = { 22000 },
    ["Max mat buy"] = { 16000 }, ["Min. price"] = { 25000 }, Buy = { 16000 }, ["List at"] = { 40000 }, Sells = "14 a day",
    Profit = { 22000 }, Worst = { 9000 }, Gold = { 88000 }, Strategy = "Dip", ["Type / Slot"] = "Bag", Slot = "Bag",
    Price = { 40000 }, ["7d Avg"] = { 41000 }, ["7d Diff"] = "-2%", Bags = "2", ["Last seen"] = "5 min", Lvl = "52",
    Upgrade = "+3.5%", ["Cost-Benefit"] = "8.8", Skill = "260", Crafts = "4", Materials = { 64000 }, ["Comes back"] = { 152000 },
    Result = { 88000 }, Time = "1 min", ["Best use"] = GREEN .. "Craft|r", ["In tabs"] = "Picks, Craft", Watch = "Drops to",
    ["Cheapest now"] = { 40000 }, Usual = { 41000 }, State = "Waiting", Cost = { 20000 }, ["Pays back"] = "1 day",
    ["Where to get"] = "Trainer", Profession = "Tailoring", Mobs = "Example mobs", ["Per kill"] = { 1200 }, ["Kills/h"] = "60",
    ["Gold/h"] = { 72000 }, Luck = { 5000 }, Spots = "3",
}

-- A column's text; a title without one of its own gets a plain number
local function CellText(col)
    if col.status then return "" end
    if NAMES[col.title] then return YELLOW .. "Example:|r " .. WHITE .. ITEM .. "|r" end
    local text = TEXTS[col.title] or "1"
    return type(text) == "table" and T.Money(text[1]) or text
end

local row -- the frame, made on first use

local function CreateRow(f)
    row = CreateFrame("Frame", nil, f)
    row:EnableMouse(false)
    local ground = row:CreateTexture(nil, "BACKGROUND")
    ground:SetAllPoints()
    ground:SetColorTexture(0.09, 0.09, 0.09, 1)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetTexture(ICON)
    row.cells = {}
    for i = 1, MAX_COLUMNS do
        local cell = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        cell:SetWordWrap(false)
        row.cells[i] = cell
    end
    row.steps = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.steps:SetJustifyH("LEFT")
    row.steps:SetWordWrap(false)
    row:Hide()
end

-- The texts at the columns of the tab shown, as LayoutRow has them (ui/table/Layout.lua); on Picks two lines high, the
-- second with the steps. Again only once the tab, its columns or the list's top changed
local function Fill(v, tab)
    local f = v.frame
    local top = v.top - ListShift(v, tab)
    if row.tab == tab and row.gen == v.layoutGen and row.top == top then return end
    row.tab, row.gen, row.top = tab, v.layoutGen, top
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", f, "TOPLEFT", 14, top)
    row:SetPoint("BOTTOMRIGHT", f, "TOPLEFT", v.w - 14, top - (tab.picks and 2 or 1) * ROW_H)
    local mid, iconRoom = -ROW_H / 2, v.iconRoom or 22
    local named = false
    for i, cell in ipairs(row.cells) do
        local c, col = v.cols[i], tab.columns[i]
        cell:SetShown(c and true or false)
        if c then
            local isName = NAMES[col.title] and not named
            local x = c.x + 2
            local width = c.width - 6
            if isName then -- the icon stands before the name on every tab
                named = true
                row.icon:ClearAllPoints()
                row.icon:SetPoint("LEFT", row, "TOPLEFT", i == 1 and iconRoom > 0 and 1 or x, mid)
                local room = i == 1 and iconRoom > 0 and iconRoom or 20
                x, width = x + room, width - room - 2
            end
            cell:ClearAllPoints()
            cell:SetWidth(width)
            cell:SetJustifyH(c.align)
            if c.align == "LEFT" then
                cell:SetPoint("LEFT", row, "TOPLEFT", x, mid)
            else
                cell:SetPoint("RIGHT", row, "TOPLEFT", c.x + c.width - 4, mid)
            end
            cell:SetText(CellText(col))
        end
    end
    row.steps:SetShown(tab.picks and true or false)
    if tab.picks then
        row.steps:ClearAllPoints()
        row.steps:SetPoint("LEFT", row, "TOPLEFT", ColumnX(tab.columns, 2) - 14 + 22, -ROW_H * 1.5)
        row.steps:SetPoint("RIGHT", row, "TOPRIGHT", -4, -ROW_H * 1.5)
        row.steps:SetText(GREY .. STEPS .. "|r")
    end
end

-- Shows the example row and returns its frame; nil where the marketplace shows no table (closed, Profit's graph).
-- on = false takes it away. The empty tab's text gives way meanwhile: it starts where the row stands
function FM.TableExample(on)
    local v = T.view
    local f = v.frame
    local tab = f and CurrentTab(v)
    local holder = v.list and v.list.holder
    if not (on and f and f:IsShown() and tab and not tab.graph and v.cols and holder and holder:IsShown()) then
        if row and row:IsShown() then
            row:Hide()
            f.empty:SetAlpha(1)
        end
        return nil
    end
    if not row then CreateRow(f) end
    Fill(v, tab)
    if not row:IsShown() then
        row:SetFrameLevel(holder:GetFrameLevel() + 5)
        f.empty:SetAlpha(0)
        row:Show()
    end
    return row
end

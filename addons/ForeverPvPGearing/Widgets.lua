local _, ns = ...

-- Small parts of the AddOn's own frames, shared by the window (Window.lua, StatsTab.lua, CharactersTab.lua) and the
-- tracker (Tracker.lua)

local math_max = math.max
local math_min = math.min
local type = type
local CreateFrame = CreateFrame

-- { r, g, b }: orange is a warning, green what can be done now
ns.TEXT_COLORS = { ORANGE = { 1, 0.5, 0 }, RED = { 1, 0.1, 0.1 }, GREY = { 0.6, 0.6, 0.6 }, GREEN = { 0.1, 1, 0.1 },
    WHITE = { 1, 1, 1 } }
-- A bar's color by what it counts (ns.StepNeeds)
ns.BAR_COLORS = { honor = { 0.65, 0.1, 0.1 }, rank = { 0.15, 0.35, 0.7 }, mark = { 0.2, 0.5, 0.25 } }

function ns.CreateText(parent, font, width)
    local text = parent:CreateFontString(nil, "ARTWORK", font)
    text:SetJustifyH("LEFT")
    if width then
        text:SetWidth(width)
    end
    return text
end

-- A bar with its text in the middle
function ns.CreateBar(parent, width, height, color)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetSize(width, height)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar.color = color
    local back = bar:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 0.5)
    bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bar.text:SetPoint("CENTER")
    return bar
end

-- Fill a bar; warn: orange instead of its own color
function ns.SetBar(bar, have, need, text, warn)
    local color = warn and ns.TEXT_COLORS.ORANGE or bar.color
    bar:SetMinMaxValues(0, math_max(1, need or 1))
    bar:SetValue(math_min(have or 0, math_max(1, need or 1)))
    bar:SetStatusBarColor(color[1], color[2], color[3])
    bar.text:SetText(text)
    bar:Show()
end

-- A line of plain text as the tooltip of a frame, none while text() gives nil
function ns.SetTip(owner, text)
    owner:EnableMouse(true)
    owner:SetScript("OnEnter", function(self)
        local tip = text()
        if tip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(tip, nil, nil, nil, nil, true)
            GameTooltip:Show()
        end
    end)
    owner:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

-- A question in orange with its two buttons, in place of a tab's controls until it is answered (FRV-686): Answered(yes)
-- runs at a click. The tab sets text and places it
function ns.CreateConfirm(parent, width, no, yes, Answered)
    local confirm, orange = CreateFrame("Frame", nil, parent), ns.TEXT_COLORS.ORANGE
    confirm:SetSize(width, 24)
    confirm.text = ns.CreateText(confirm, "GameFontHighlightSmall", width - 218)
    confirm.text:SetPoint("LEFT", confirm, "LEFT", 4, 0)
    confirm.text:SetTextColor(orange[1], orange[2], orange[3])
    local function Button(text, x, answer)
        local button = CreateFrame("Button", nil, confirm, "UIPanelButtonTemplate")
        button:SetSize(100, 22)
        button:SetPoint("RIGHT", confirm, "RIGHT", x, 0)
        button:SetText(text)
        button:SetScript("OnClick", function()
            Answered(answer)
        end)
        return button
    end
    confirm.keep = Button(no, 0, false)
    confirm.delete = Button(yes, -106, true)
    return confirm
end

-- A scroll frame of this width with the frame it scrolls; its bar, right of it, is there only when it is needed
function ns.CreateScroll(parent, name, width)
    local scroll = CreateFrame("ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
    scroll.scrollBarHideable = true
    -- the template hides it only once the range has changed
    local bar = _G[name .. "ScrollBar"]
    if type(bar) == "table" then
        bar:Hide()
    end
    scroll:SetWidth(width)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(width, 1)
    scroll:SetScrollChild(content)
    return scroll, content
end

function ns.SetItemIcon(texture, id)
    texture:SetTexture(ns.Ask(C_Item and C_Item.GetItemIconByID, id) or "Interface\\Icons\\INV_Misc_QuestionMark")
end

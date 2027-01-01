local _, FM = ...

-- The boxes of Learn's Level up list (FRV-1339): each span lists more than one recipe (settings.levelUpOptions), the ones
-- ticked are on the route. What a tick does to the numbers and what is saved: trade/LevelSpans.lua; the rows:
-- ui/LevelUp.lua; ui/table/List.lua makes the box of each row frame and shows it here.
--   * A click on a box ticks its recipe or unticks it, as any box; with Ctrl it is the only one ticked. The last one stays.
--     Only the box ticks: a click on the row opens the Buying tab and Ctrl+click the craft queue, as on every tab
--   * The rows not ticked are dimmed and show what they would be alone

local IsControlKeyDown = IsControlKeyDown

local BOX = 20
local ROOM = 22        -- the box and the gap to the row's icon
local DIM = 0.5

-- How many recipes a span lists (settings.levelUpOptions, 1: the best one alone, without boxes)
function FM.LevelUpOptions()
    return FM.SettingClamp("levelUpOptions", FM.GetSettings().levelUpOptions or FM.DEFAULTS.levelUpOptions)
end

-- The room left of a row's first text: the icon's, with the boxes before it
function FM.LevelUpIconRoom()
    return ROOM + (FM.LevelUpOptions() > 1 and ROOM or 0)
end

-- A tick on a row's recipe; only: this one alone. Returns whether anything changed
function FM.LevelUpTick(row, only)
    if not (row and row.span and row.stretch and row.stretch.cand) or FM.LevelUpRoute() ~= row.route then return false end
    return FM.LevelTick(row.of, row.route, row.span, row.stretch.cand, only)
end

local function OnClick(self)
    local only = IsControlKeyDown and IsControlKeyDown() and true or false -- guide: levelup.tickOnly
    local row = self.row
    -- (the box shows what is saved, also after a click that changes nothing)
    if FM.LevelUpTick(row, only) then -- guide: levelup.tick
        if FM.RefreshTable then FM.RefreshTable() end
        if FM.FiltersDialogShown and FM.FiltersDialogShown() then FM.FiltersDialogSync("levelup") end
    else
        self:SetChecked(row and row.ticked or false)
    end
end

-- The box of a row frame (once per frame); Wheel(delta): the list's
function FM.LevelUpCreateBox(b, Wheel)
    local box = CreateFrame("CheckButton", nil, b, "UICheckButtonTemplate")
    box:SetSize(BOX, BOX)
    box:SetPoint("LEFT", b, "LEFT", 0, 0)
    box:SetScript("OnClick", OnClick)
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(_, delta) Wheel(delta) end) -- guide: table.wheel
    FM.TableTip(box, function(self)
        local row = self.row
        if not row then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(row.ticked and "On the route" or "Not on the route")
        GameTooltip:AddLine("Ticked recipes are crafted from skill " .. row.span.from .. " to " .. row.span.to
            .. ". With several ticked each crafts an equal part. The line above the list and the later spans count with what is ticked.", 1, 1, 1, true)
        FM.HintLine(GameTooltip, FM.GuideHint("levelup.tick"), 0.6, 0.6, 0.6)
        FM.HintLine(GameTooltip, FM.GuideHint("levelup.tickOnly"), 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end, "shift")
    box:Hide()
    b.levelBox = box
end

-- A row frame's box and its dimmed texts (row nil: another tab's row, or none)
function FM.LevelUpShowBox(b, row)
    local box = b.levelBox
    if not box then return end
    local on = row ~= nil and row.ticked ~= nil and FM.LevelUpOptions() > 1
    box.row = on and row or nil
    if on then box:SetChecked(row.ticked) end
    box:SetShown(on)
    local alpha = on and not row.ticked and DIM or 1
    if b.levelAlpha ~= alpha then
        b.levelAlpha = alpha
        b.icon:SetAlpha(alpha)
        for _, cell in ipairs(b.cells) do cell:SetAlpha(alpha) end
    end
end

-- "Reset choices" of the Level up filters, for the profession the list shows (another one chosen can wait for Refresh):
-- whether there are any, and the best recipe ticked on every span again
function FM.LevelUpHasChoices()
    local _, p = FM.LevelUpRoute()
    return FM.LevelPicked(p or FM.LevelUpProf())
end

function FM.LevelUpResetChoices()
    local route, p = FM.LevelUpRoute()
    if FM.LevelResetPicks(p or FM.LevelUpProf(), route) and FM.RefreshTable then FM.RefreshTable() end
end

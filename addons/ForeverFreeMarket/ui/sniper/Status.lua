local _, FM = ...

-- What the sniper window shows around its list: the banner and the wheel light, the budget row, the Clear buttons, and
-- FM.RefreshSnipe, which brings the whole window up to date
local SW = FM.SniperWindow

local PutText, PutShown = FM.PutText, FM.PutShown -- (a refresh with nothing new tells the client next to nothing, FRV-1219)
local tostring = tostring
local tonumber = tonumber
local math_min = math.min
local string_format = string.format

local CLEAR_CONFIRM, CLEAR_WHAT, BAR_WARN, WHEEL_LIGHT = SW.CLEAR_CONFIRM, SW.CLEAR_WHAT, SW.BAR_WARN, SW.WHEEL_LIGHT
local WHITE, BANNER, Settings, IsNumber, Tooltip = SW.WHITE, SW.BANNER, SW.Settings, SW.IsNumber, SW.Tooltip
local ReadMoney, MoneyEmpty, WriteMoney, MoneyFocused = SW.ReadMoney, SW.MoneyEmpty, SW.WriteMoney, SW.MoneyFocused
local MoneyEnabled, Message = SW.MoneyEnabled, SW.Message
local Select, UpdateAddButton = SW.Select, SW.UpdateAddButton
local RefreshList = SW.RefreshList

local lastHitText     -- the banner's hit, to pulse once per new offer

---------------------------------------------------------------- banner

local function RefreshBanner()
    local text, kind = FM.SnipeStatus()
    local style = BANNER[kind] or BANNER.sniping
    local banner = SW.frame.banner
    if banner.style ~= style then
        banner.style = style
        banner.bg:SetColorTexture(style.bg[1], style.bg[2], style.bg[3], 1)
        banner.text:SetFontObject(style.large and "GameFontNormalLarge" or "GameFontHighlight")
        banner.text:SetTextColor(style.text[1], style.text[2], style.text[3])
    end
    PutText(banner.text, text or "")
    -- "Try again" only where it can start sniping again: at the AH, after sniping stopped itself
    local retry = kind == "stopped" and FM.SnipeHalted() and FM.ahOpen and true or false
    if banner.retrying ~= retry then
        banner.retrying = retry
        banner.retry:SetShown(retry)
        banner.text:SetPoint("RIGHT", banner.light, "LEFT", retry and -110 or -10, 0)
    end
    -- a short pulse when an offer shows up
    if kind == "hit" and text ~= lastHitText then banner.pulse:Play() end
    lastHitText = kind == "hit" and text or nil
end

-- The wheel light (FRV-128): "ON" in green for WHEEL_LIGHT seconds after a wheel step reached the sniper (its catcher
-- or its bindings, scan/sniper/Buying.lua), "OFF" in red otherwise; while it is on, its OnUpdate turns it off in time
local function WheelOn()
    local at = FM.SnipeLastWheel and FM.SnipeLastWheel()
    return FM.SnipeIsActive() and IsNumber(at) and GetTime() - at < WHEEL_LIGHT or false
end

local function UpdateLight()
    if not SW.frame then return end
    local light = SW.frame.banner.light
    local on = WheelOn()
    if on == light.on then return end
    light.on = on
    light.text:SetText(on and "ON" or "OFF")
    if on then light.text:SetTextColor(0.2, 1, 0.4) else light.text:SetTextColor(1, 0.3, 0.3) end
    light:SetScript("OnUpdate", on and UpdateLight or nil)
    if GameTooltip:IsOwned(light) then light:GetScript("OnEnter")(light) end
end

-- scan/sniper/Buying.lua calls it on every wheel step that reaches the sniper
function FM.SnipeWheelSeen()
    if SW.frame and SW.frame:IsShown() then UpdateLight() end
end

---------------------------------------------------------------- budget

-- A % outside 1 to 100 becomes the nearest of them, the box shows it and one chat line says so (FRV-586; until 1.163
-- it was dropped without a word); an empty box keeps the saved %
local function SaveBudgetPct()
    local value = tonumber(SW.frame.budgetPct:GetText())
    if value then
        local pct = FM.SnipeClampPct(value)
        Settings().snipeUniversalPct = pct
        if value < 1 or value > 100 then
            FM.Print(string_format("The sniper's budget is 1 to 100%% of your gold: %d%% became %d%%.", value, pct))
        end
    end
    SW.frame.budgetPct:SetText(tostring(FM.SnipeClampPct(Settings().snipeUniversalPct)))
    SW.frame.budgetPct:SetCursorPosition(0)
    FM.RefreshSnipe()
end

-- The manual budget's boxes show the saved amount (not while one of them is typed in)
local function ShowManual()
    if MoneyFocused(SW.frame.manual) then return end
    local amount = tonumber(Settings().snipeManualAmount) or 0
    if ReadMoney(SW.frame.manual) ~= amount then WriteMoney(SW.frame.manual, amount) end
end

-- Enter or a lost focus applies the typed amount (nothing typed keeps the saved one)
local function SaveManual()
    if MoneyEmpty(SW.frame.manual) then return end
    local value = FM.SettingClamp("snipeManualAmount", ReadMoney(SW.frame.manual))
    if value then Settings().snipeManualAmount = value end
    FM.RefreshSnipe()
end

-- "Set budget manually": the money boxes on and the % greyed out, or the other way round
local function UpdateBudgetControls()
    local settings = Settings()
    local manual = settings.snipeManual and true or false
    SW.frame.autoCheck:SetChecked(settings.snipeAutoRefresh and true or false)
    SW.frame.manualCheck:SetChecked(manual)
    if SW.frame.manualNow == manual then return end
    SW.frame.manualNow = manual
    SW.frame.budgetPct:SetEnabled(not manual)
    SW.frame.budgetPct:SetAlpha(manual and 0.45 or 1)
    SW.frame.pctSign:SetAlpha(manual and 0.45 or 1)
    MoneyEnabled(SW.frame.manual, manual)
end

-- "Budget [75] %  [bar: spent since the last refresh, of the budget]  [refresh]"; before the budget first started
-- today the bar gives way to a note
local function RefreshBudget()
    if not SW.frame.budgetPct:HasFocus() then
        SW.frame.budgetPct:SetText(tostring(FM.SnipeClampPct(Settings().snipeUniversalPct)))
        SW.frame.budgetPct:SetCursorPosition(0)
    end
    ShowManual()
    UpdateBudgetControls()
    local info = FM.SnipeBudgetInfo()
    local bar = SW.frame.budgetBar
    if not info then
        PutShown(bar, false)
        PutShown(SW.frame.budgetNote, true)
        return
    end
    PutShown(SW.frame.budgetNote, false)
    PutShown(bar, true)
    local share = info.cap > 0 and math_min(1, info.total / info.cap) or 1
    bar:SetValue(share)
    if info.total >= info.cap then
        bar:SetStatusBarColor(0.8, 0.15, 0.15)
    elseif share >= BAR_WARN then
        bar:SetStatusBarColor(0.85, 0.7, 0)
    else
        bar:SetStatusBarColor(0.15, 0.6, 0.25)
    end
    PutText(bar.text, FM.FormatMoney(info.total) .. " of " .. FM.FormatMoney(info.cap))
end

-- Three lines (FRV-94): what the budget is, what the sniper spent today, what is left of the budget
local function BudgetTooltip(self)
    local info = FM.SnipeBudgetInfo()
    local settings = Settings()
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    if settings.snipeManual then
        GameTooltip:AddLine("Set manually: " .. FM.FormatMoney(tonumber(settings.snipeManualAmount) or 0))
    elseif info then
        GameTooltip:AddLine(string_format("%d%% of your gold at %s", info.pct, date("%H:%M", info.since or FM.Now())))
    else
        GameTooltip:AddLine(string_format("%d%% of your gold when sniping starts", FM.SnipeClampPct(settings.snipeUniversalPct)))
    end
    GameTooltip:AddDoubleLine("Spent by the sniper today", FM.FormatMoney(info and info.day or 0), 1, 0.82, 0, 1, 1, 1)
    GameTooltip:AddDoubleLine("Left", info and FM.FormatMoney(info.remaining) or "-", 1, 0.82, 0, 1, 1, 1)
    if not settings.snipeManual then
        GameTooltip:AddLine("The % of your gold all items may spend together: 1 to 100 (default 50).", 0.6, 0.6, 0.6, true)
    end
    GameTooltip:Show()
end

-- The Clear buttons (FRV-171, FRV-223): Clear all is "Confirm" while its first click waits for the second
-- (CLEAR_CONFIRM seconds), "Clear all" otherwise; each button is disabled while it has nothing to remove
local function UpdateClearButton()
    if not SW.frame then return end
    local any = #FM.SnipeList() > 0
    if not (any and SW.clearUntil and GetTime() < SW.clearUntil) then SW.clearUntil = nil end
    PutText(SW.frame.clear, SW.clearUntil and "Confirm" or "Clear all")
    SW.frame.clear:SetEnabled(any)
    SW.frame.clearDone:SetEnabled(FM.SnipeClearCount("done") > 0)
    SW.frame.clearPaused:SetEnabled(FM.SnipeClearCount("paused") > 0)
end

-- Items removed: the add row empties when it was editing one of them; the message says how many
local function Cleared(which)
    local editing = SW.selected ~= nil and FM.IsSniped(SW.selected) and SW.selected or nil
    local n = FM.SnipeClear(which)
    if editing and not FM.IsSniped(editing) then Select(nil) end
    local what = which and CLEAR_WHAT[which].one or "item"
    Message(string_format("Stopped sniping %s %s%s.", FM.FormatCount(n), what, n == 1 and "" or "s"), WHITE)
end

-- Clear all: the first click arms it, the second one within CLEAR_CONFIRM seconds stops sniping every item (their
-- buyouts and numbers stay remembered, FM.SnipeClear)
local function ClearClicked()
    if SW.clearUntil and GetTime() < SW.clearUntil then
        SW.clearUntil = nil
        Cleared(nil)
    else
        SW.clearUntil = GetTime() + CLEAR_CONFIRM
        C_Timer.After(CLEAR_CONFIRM + 0.05, UpdateClearButton)
    end
    UpdateClearButton()
end

-- Clear done and Clear paused (FRV-223): one click, they remove only what they name
local function ClearSomeClicked(which)
    SW.clearUntil = nil -- a Clear all waiting for its second click is forgotten
    if FM.SnipeClearCount(which) > 0 then Cleared(which) end
    UpdateClearButton()
end

-- Their tooltips say how many items they remove ("Removes 3 done items"), also over a disabled button
local function ClearTooltip(self, which)
    local n = FM.SnipeClearCount(which)
    local what = which and CLEAR_WHAT[which] or nil
    local count
    if n == 0 then
        count = what and ("No " .. what.one .. "s to remove.") or "No items to remove."
    else
        count = string_format("Removes %s %s%s", FM.FormatCount(n), what and what.one or "item", n == 1 and "" or "s")
            .. (what and (": the items " .. what.tip .. ".") or ", paused ones too.")
    end
    Tooltip(self, "ANCHOR_TOP", what and what.label or "Clear all",
        count .. " Their buyouts and numbers are remembered for when you add them again."
        .. (what and "" or " Click again within 3 seconds to confirm."))
end

---------------------------------------------------------------- refresh

function FM.RefreshSnipe()
    if not (SW.frame and SW.frame:IsShown()) then return end
    RefreshBanner()
    UpdateLight()
    RefreshList()
    RefreshBudget()
    UpdateAddButton()
    UpdateClearButton()
end

-- Handed on to the files after this one
SW.SaveBudgetPct, SW.ShowManual, SW.SaveManual = SaveBudgetPct, ShowManual, SaveManual
SW.BudgetTooltip, SW.ClearClicked, SW.ClearSomeClicked = BudgetTooltip, ClearClicked, ClearSomeClicked
SW.ClearTooltip = ClearTooltip

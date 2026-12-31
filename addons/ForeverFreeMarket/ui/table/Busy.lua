local _, FM = ...

-- The loader over a table whose numbers are computed again (FRV-406; the Upgrades tab's scoring overlay of FRV-293, made
-- one component for every tab). While the numbers of the tab shown are computed, its list (the header and the rows; not
-- the filter row, the tab bar or the window's top controls) is dimmed and takes no clicks, wheel or hover, so no edit
-- reaches a table that is computing (the chat's "the table is computing" stays as the fallback for anything that still
-- slips through, an Amount input typed in before it came up), and a progress bar sits on it: centered, its middle a
-- third of the list's height from the top (two thirds from the bottom), 40% of the list's width, a blue fill in a dark,
-- rounded border (the tooltip's edge), its text just above it. It shows only once the computing has run BUSY_DELAY (no
-- flicker; a plan made alone, on the rows kept, 0.5 s: FM.TradeBusyDelay, FRV-565) and goes as soon as
-- the table is ready (the end of every computing draws the table). Under the bar it says what started the computing,
-- "Started by: a purchase" (FRV-950; the words of /ffm perf, FM.TIMING_WHY). Under that line a Cancel button (FRV-1208): the
-- computing stops and the table is as it was before (trade/calc/Cancel.lua). What computes the numbers of each tab (Busy):
--   * Picks, Craft, Flip, Learn and the Watchlist, Favorites and Ignored lists of Items: the pass of trade/calc/,
--     "Computing... 43%": its steps and the share of the one it is in, which never goes back within one pass (FRV-479:
--     the plan's planning passes each fill their own slice of its step); a pass that follows the one before in the same
--     frame (queued behind it) starts from 0 again and says so, "Computing again... 5%". What starts one: trade/calc/
--     (FM.RequestPass, FRV-721). Over Picks only for a new plan (FM.PlanPending): a pass for the other tabs' rows leaves
--     the plan shown as it is and covers nothing. A light pass (FM.LightPass, FRV-768: the plan shown read again after
--     your mail, bags, a purchase or a craft) covers nothing either
--   * Upgrades and the Gear views of Favorites and Ignored: Pawn's scoring (trade/Upgrades.lua), "Scoring gear with
--     Pawn... 611 / 28,111"
--   * Farm: its pass (trade/Farm.lua), "Computing farm spots... 43%"
--   * Learn's Level up list: the route's search once the pass is there (trade/Leveling.lua), "Working out the route...
--     43%" (FRV-629; Balanced's share can end early, it needs fewer runs than it may)
--   * Items' list of every item is never covered (FRV-485): its rows show at once, the rows on screen are worked out
--     when they are drawn (FM.DatabaseFresh), and its prices pass runs in the background, after
--     a login and a new snapshot with their triggers ticked (trade/Database.lua); the footer says how far it is while it runs ("prices
--     of 2,000 of 7,674 items worked out...")
--   * Sell, Auctions and Profit are drawn at once from data no pass computes: nothing ever covers them
-- A computing that cannot tell how far it is gets a block running across the bar instead of a fill.
local T = FM.TableUI

local type = type
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format

local ROW_H = T.ROW_H
local ListShift = T.ListShift

local BUSY_DELAY = 0.2     -- seconds of computing before the overlay shows
local BUSY_TICK = 0.05     -- the overlay looks this often whether it is due, while a table shows
local PROGRESS_TICK = 0.25 -- its bar and text follow the progress this often (Pawn's counts every row)
local BAR_SHARE = 0.4      -- the bar's width, of the list's
local BAR_HEIGHT = 14      -- the fill's height; the border adds 4 px around it
local CANCEL_W, CANCEL_H, CANCEL_GAP = 90, 22, 8 -- the Cancel button and its distance from the line above it
local SWEEP = 0.25         -- no progress known: a block this share of the bar wide runs across it
local SWEEP_SECONDS = 1.2  -- once in this time
local BAR_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileEdge = true, tileSize = 16, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local function Now()
    return GetTime and GetTime() or 0
end

-- A share as a whole percent, never 100 while it still runs
local function Percent(text, share)
    if type(share) ~= "number" then return text end
    return string_format("%s %d%%", text, math_min(99, math_floor(math_max(0, share) * 100)))
end

-- done of total as a share (nil without a total)
local function Share(done, total)
    if type(done) ~= "number" or type(total) ~= "number" or total <= 0 then return nil end
    return math_max(0, math_min(1, done / total))
end

-- What computes the numbers of a tab now, nil while nothing does: { since = GetTime() at its start, delay = how long it
-- may take before the overlay shows (BUSY_DELAY without), cause = what started it (words of FM.TIMING_WHY), Progress = a
-- function giving how far it is (0 to 1, nil: it cannot tell) and the line above the bar, Cancel = a function that stops it }.
-- Progress is read only while the overlay shows (Pawn's counts every row)
local function Busy(tab)
    if type(tab) ~= "table" or tab.graph or tab.sell or tab.buy or tab.auctions or tab.database then return nil end
    if tab.upgrades or tab.gearView then
        if not (FM.UpgradesBusy and FM.UpgradesBusy()) then return nil end
        return { since = FM.UpgradesBusySince and FM.UpgradesBusySince() or Now(), cause = FM.UpgradesCause and FM.UpgradesCause(), Progress = function()
            local done, total = FM.UpgradesProgress()
            return Share(done, total), FM.UpgradesProgressText(done, total)
        end, Cancel = FM.CancelUpgrades }
    end
    if tab.farm then
        if not (FM.FarmBusy and FM.FarmBusy()) then return nil end
        local _, since = FM.FarmProgress()
        return { since = since or Now(), cause = FM.FarmCause and FM.FarmCause(), Progress = function()
            local share = FM.FarmProgress()
            return share, Percent("Computing farm spots...", share)
        end, Cancel = FM.CancelFarm }
    end
    -- Picks, Craft, Flip, Learn, the lists of Items with the marketplace's numbers; Level up's route after them
    if not (FM.TradeBusy and FM.TradeBusy()) then
        if not (tab.levelUp and FM.LevelBusy) then return nil end
        local busy, since, _, cause = FM.LevelBusy()
        if not busy or (FM.LevelUpProf and not FM.LevelUpProf()) then return nil end -- no profession: its line shows
        return { since = since or Now(), cause = cause, Progress = function()
            local _, _, share = FM.LevelBusy()
            return share, Percent("Working out the route...", share)
        end, Cancel = FM.CancelLevelRoute }
    end
    if tab.picks and FM.PlanPending and not FM.PlanPending() then return nil end
    local delay = FM.TradeBusyDelay and FM.TradeBusyDelay()
    return { since = FM.TradeBusySince and FM.TradeBusySince() or Now(), delay = delay, cause = FM.TradeCause and FM.TradeCause(), Progress = function()
        local share, again
        if FM.TradeProgress then share, again = FM.TradeProgress() end
        return share, Percent(again and "Computing again..." or "Computing...", share)
    end, Cancel = function() return FM.CancelTrade(tab) end }
end

-- Whether the overlay is due on a tab (its id; the tab shown when nil) now: its numbers have been computed for
-- BUSY_DELAY at least (now: GetTime() by default)
local function Due(tab, now)
    local busy = Busy(tab)
    if not (busy and type(busy.since) == "number") then return false end
    return (now or Now()) - busy.since >= (busy.delay or BUSY_DELAY)
end

-- Whether a computing that started at since (GetTime()) has run long enough for the overlay (ui/Upgrades.lua's empty
-- line gives way to it then)
function FM.TableBusyLate(since, now)
    return type(since) == "number" and (now or Now()) - since >= BUSY_DELAY or false
end

-- Whether a view shows a tab that waits for its numbers (the loader is up or about to come): the sliced work of the
-- frame gets the larger budget then (core/Timing.lua, FRV-567)
function FM.TableLoading()
    for _, v in ipairs(T.views) do
        if v.frame and v.frame:IsShown() and Busy(T.CurrentTab(v)) then return true end
    end
    return false
end

-- For the tests: what computes a tab now (its id) and whether the overlay is due on it
function FM.TableBusyOf(tabId)
    return Busy(T.TAB_BY_ID[tabId])
end
function FM.TableBusyDue(tabId, now)
    return Due(T.TAB_BY_ID[tabId], now)
end

-- The bar and its text at the progress now, under it what started it; no progress known: the block runs across the bar
local function Fill(o, busy)
    local share, text = busy.Progress()
    FM.FitText(o.text, text or "Computing...", o.barWidth or 400)
    local cause = type(busy.cause) == "string" and busy.cause ~= "" and FM.CauseText and FM.CauseText(busy.cause)
    FM.FitText(o.cause, cause and "Started by: " .. cause or "", o.barWidth or 400)
    -- the button under that line, right under the bar without one
    o.cancel:ClearAllPoints()
    o.cancel:SetPoint("TOP", cause and o.cause or o.edge, "BOTTOM", 0, -CANCEL_GAP)
    o.indeterminate = type(share) ~= "number"
    o.bar:SetShown(not o.indeterminate)
    o.sweep:SetShown(o.indeterminate)
    if not o.indeterminate then
        o.bar:SetMinMaxValues(0, 1)
        o.bar:SetValue(share)
    end
end

-- The block of an indeterminate bar at its place now
local function Sweep(o)
    local width = o.barWidth or 0
    local block = math_floor(width * SWEEP)
    o.sweep:SetWidth(math_max(1, block))
    local phase = (Now() % SWEEP_SECONDS) / SWEEP_SECONDS
    o.sweep:ClearAllPoints()
    o.sweep:SetPoint("TOPLEFT", o.edge, "TOPLEFT", 4 + math_floor((width - block) * phase), -4)
    o.sweep:SetPoint("BOTTOMLEFT", o.edge, "BOTTOMLEFT", 4 + math_floor((width - block) * phase), 4)
end

-- The overlay shown while it is wanted (a table shows its tab) and due, else hidden; the progress read again every
-- PROGRESS_TICK (force: now). The list's empty line ("Computing...") gives way to it
local function Update(o, force)
    local busy = o.tab and Busy(o.tab)
    local due = busy and type(busy.since) == "number" and Now() - busy.since >= (busy.delay or BUSY_DELAY)
    if not due then
        o:Hide()
        return
    end
    local now = Now()
    if force or not o:IsShown() or now >= (o.nextFill or 0) then
        o.nextFill = now + PROGRESS_TICK
        Fill(o, busy)
    end
    if o.indeterminate then Sweep(o) end
    if not o:IsShown() then
        o:Show()
        local f = o.tableView.frame
        if f and f.empty then f.empty:Hide() end
    end
end

local function Create(f)
    local o = CreateFrame("Frame", nil, f)
    o:SetFrameLevel(f:GetFrameLevel() + 20) -- above the header and the rows
    o:EnableMouse(true) -- clicks and hover stop here
    if o.EnableMouseWheel then o:EnableMouseWheel(true) end -- and the wheel: the list does not scroll under it
    o:SetScript("OnMouseWheel", function() end) -- guide: none, the busy overlay takes the wheel so the list does not scroll under it
    local dim = o:CreateTexture(nil, "BACKGROUND")
    dim:SetAllPoints()
    dim:SetColorTexture(0, 0, 0, 0.6)
    local edge = CreateFrame("Frame", nil, o, "BackdropTemplate")
    edge:SetHeight(BAR_HEIGHT + 8)
    if edge.SetBackdrop then
        edge:SetBackdrop(BAR_BACKDROP)
        edge:SetBackdropColor(0, 0, 0, 1)
        edge:SetBackdropBorderColor(0.25, 0.25, 0.25)
    end
    local bar = CreateFrame("StatusBar", nil, edge)
    bar:SetPoint("TOPLEFT", edge, "TOPLEFT", 4, -4)
    bar:SetPoint("BOTTOMRIGHT", edge, "BOTTOMRIGHT", -4, 4)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(0.2, 0.45, 1)
    local sweep = edge:CreateTexture(nil, "ARTWORK")
    sweep:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    sweep:SetVertexColor(0.2, 0.45, 1)
    sweep:Hide()
    local text = o:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("BOTTOM", edge, "TOP", 0, 4)
    FM.FitText(text, "", 1)
    FM.FitTip(text)
    local cause = o:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cause:SetPoint("TOP", edge, "BOTTOM", 0, -4)
    FM.FitText(cause, "", 1)
    FM.FitTip(cause)
    -- a child of the overlay, which takes every other click
    local cancel = CreateFrame("Button", nil, o, "UIPanelButtonTemplate")
    cancel:SetSize(CANCEL_W, CANCEL_H)
    cancel:SetText("Cancel")
    cancel:SetScript("OnClick", function()
        local busy = o.tab and Busy(o.tab) -- (nil: it ended just now)
        if busy then busy.Cancel() end
        Update(o, true)
    end)
    o.edge, o.bar, o.sweep, o.text, o.cause, o.cancel = edge, bar, sweep, text, cause, cancel
    -- the driver: shown while a table shows (the overlay itself stays hidden until it is due), it looks every BUSY_TICK;
    -- a child of the window, so it rests while the window is closed
    local driver = CreateFrame("Frame", nil, f)
    local wait = 0
    driver:SetScript("OnUpdate", function(_, elapsed)
        wait = wait - (tonumber(elapsed) or 0)
        if wait > 0 then return end
        wait = BUSY_TICK
        local own = FM.TimingOwnIn() -- (/ffm perf: beside a pass's work, FRV-866)
        Update(o)
        FM.TimingOwnOut(own)
    end)
    o.driver = driver
    o:Hide()
    return o
end

-- From Render: the overlay wanted over the list of the tab shown (nil: none, the Profit graph), from the header's top
-- to the list's last row (Sell: above its post bar), inside the window's inset. f: the frame of the view v (the
-- marketplace's when nil)
local function ShowBusy(f, tab, v)
    v = v or T.view
    local o = f.busyOverlay
    if not o then
        if not tab then return end
        o = Create(f)
        f.busyOverlay = o
    end
    o.tableView = v
    o.tab = tab
    if tab then
        local left, right = 14, v.w - 14
        local top = v.top + 24 - ListShift(v, tab)
        local bottom = v.top - v.rows * ROW_H + (tab.sell and 2 * ROW_H or 0)
        o:ClearAllPoints()
        o:SetPoint("TOPLEFT", f, "TOPLEFT", left, top)
        o:SetPoint("BOTTOMRIGHT", f, "TOPLEFT", right, bottom)
        local width = math_floor((right - left) * BAR_SHARE)
        o.barWidth = width - 8
        o.edge:ClearAllPoints()
        o.edge:SetWidth(width)
        o.edge:SetPoint("CENTER", o, "TOP", 0, -math_floor((top - bottom) / 3))
    end
    o.driver:SetShown(tab ~= nil)
    Update(o, true)
end

-- Whether the marketplace's overlay shows now (the list's empty line gives way to it)
function FM.TableBusyShown()
    local o = T.view.frame and T.view.frame.busyOverlay
    return o ~= nil and o:IsShown() and true or false
end

-- Handed on to the files after this one
T.ShowBusy, T.BusyDue = ShowBusy, Due
FM.TableShowBusy = ShowBusy -- for the tests (the stubs cannot build the window)

local _, FM = ...

-- The guided tour on screen (FRV-160, FRV-161; the design: docs/foreverfreemarket-introduction.md, section 4). The steps,
-- the rules and the saved state are core/Tour.lua; this file draws them:
--   * the bubble: one frame of its own on Blizzard's GlowBox art (GlowBoxTemplate, GlowBoxArrowTemplate of
--     Blizzard_HelpPlate: textures only), never Blizzard's HelpTip pool (docs/forever-api-notes.md, Help tips), placed
--     next to its widget with an arrow and a gold outline around the widget, or at the top center without them
--   * FM.TourWorld: the world state core/Tour.lua decides from
--   * the driver: while the tour is active (or a new install's welcome is due) it builds the world 5 times a second,
--     asks FM.TourView and shows, moves or hides the bubble; it hides at once in combat and while a purchase or a
--     popup is up
--   * /ffm tutorial [restart | stop | reset | check | show <step>] ("tour" is its second word) and the buttons Begin
--     tutorial, or Start over and Continue tutorial, on the settings' About tab and the help page's First steps
--     (FM.TourBindButtons, FRV-1283)
-- The bubble never takes the mouse wheel or a key: the sniper's wheel catcher (TOOLTIP strata) stays above it, Esc
-- and the key bindings work as without it. It calls nothing protected: shown and hidden in combat too. The tour never
-- opens the sniper window, scans, searches, buys, posts or cancels. What it does by itself: it selects a tab of the
-- marketplace (Continue tutorial also opens the window when its step needs it), and while a step explains a window of ours (FRV-1169)
--   * that window is covered but for the part explained and stands in front (ui/TourCover.lua)
--   * the sniper is paused during the sniper's steps (FM.TourPausesSniper, scan/sniper/Control.lua)
--   * a marketplace without a row shows an example one (ui/table/Example.lua)
-- All three follow from the tour's state at every look, and go with the bubble; an error in the tour ends it.

local ipairs = ipairs
local type = type
local math_max = math.max
local math_floor = math.floor

local CMD = FM.SLASH_COMMAND
local C = FM.COLOR

local W = 300             -- the bubble's width
local PAD = 16            -- its left and right padding: the text wraps at 268 px
local TEXT_W = W - 2 * PAD
local STRATA = "FULLSCREEN_DIALOG" -- above the windows at every priority and the settings, under the wheel catcher
local TICK = 0.2          -- the driver and the placement, 5 times a second
local SHOW_DELAY = 0.3    -- a bubble shows once its conditions held this long
local WELCOME_DELAY = 6   -- a new install's welcome, after the first loading screen of the session
local LINE_DELAY = 8      -- the chat line of a resumed tour or of the news, after the loading screen
local COMBAT_BACK = 1     -- the bubble back this long after a fight

local NEWS_LINE = "New: a tutorial for " .. FM.DISPLAY_NAME .. ". " .. CMD .. " tutorial begins it."
local ON_SCREEN = "It is on your screen. Its X closes it."

-- What /ffm tutorial does with a tour that does not run: "continues" or "begins" it
local function Verb(tour)
    return FM.TourResumeStep(tour) and "continues" or "begins"
end

local function ClosedLine(tour)
    return "Tutorial closed. " .. CMD .. " tutorial " .. Verb(tour) .. " it."
end

---------------------------------------------------------------- regions on screen

local function Number(value)
    return type(value) == "number" and not FM.IsSecret(value)
end

-- A region's rectangle in UIParent's units { left, right, top, bottom }, nil when it is not visible or has no
-- rectangle yet (it counts as not on screen)
function FM.TourRegionRect(region)
    if type(region) ~= "table" or type(region.IsVisible) ~= "function" or not region:IsVisible() then return nil end
    local left, right, top, bottom = region:GetLeft(), region:GetRight(), region:GetTop(), region:GetBottom()
    local scale = region.GetEffectiveScale and region:GetEffectiveScale()
    local base = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
    if not (Number(left) and Number(right) and Number(top) and Number(bottom) and Number(scale) and Number(base)) then
        return nil
    end
    if base <= 0 then return nil end
    local k = scale / base
    return { left = left * k, right = right * k, top = top * k, bottom = bottom * k }
end

local function ScreenRect()
    local width, height = UIParent:GetWidth(), UIParent:GetHeight()
    if not (Number(width) and Number(height)) or width <= 0 or height <= 0 then return nil end
    return { left = 0, right = width, top = height, bottom = 0 }
end

---------------------------------------------------------------- the bubble

local Bubble = {}
FM.TourBubble = Bubble

local f, highlight
local current -- { view, handlers } of the bubble shown
local Guard -- below: runs a step of the tour, an error in it ends the tour

-- The arrow per side of the bubble (where it sits next to its widget): its rotation as HelpTip's (0 down, 90 left,
-- 180 up, 270 right), the bubble's corner it is set from and its glow's offset (HelpTip.ArrowGlowOffsets turned)
local ARROW = {
    bottom = { degrees = 180, glowX = 0, glowY = 4 },
    top = { degrees = 0, glowX = 0, glowY = -4 },
    right = { degrees = 90, glowX = -4, glowY = 0 },
    left = { degrees = 270, glowX = 4, glowY = 0 },
}

local GOLD = { 1, 0.82, 0 }

local function Height(fs)
    local height = fs and fs:GetStringHeight()
    if not Number(height) or height <= 0 then return 14 end
    return height
end

-- The button's width from its text, at least min
local function FitButton(button, min)
    local width = button.GetTextWidth and button:GetTextWidth()
    if not Number(width) then width = 0 end
    button:SetWidth(math_max(min, math_floor(width + 24)))
end

local function Click(which)
    local c = current
    if not c then return end
    local handler = c.handlers[which]
    if handler then Guard(handler, c.view) end
end

local function CreateArrow(parent)
    local ok, arrow = pcall(CreateFrame, "Frame", nil, parent, "GlowBoxArrowTemplate")
    if not ok or not arrow then return nil end
    arrow:EnableMouse(false) -- a click on it reaches what is under it
    if type(arrow.Arrow) == "table" and type(arrow.Glow) == "table" then
        -- centered on the frame, the glow on the arrow, as HelpTipTemplateMixin:OnLoad sets them
        arrow.Arrow:ClearAllPoints()
        arrow.Arrow:SetPoint("CENTER")
        arrow.Glow:ClearAllPoints()
        arrow.Glow:SetPoint("CENTER", arrow.Arrow, "CENTER", 0, -4)
    end
    arrow:Hide()
    return arrow
end

-- The gold outline around the widget: four 2 px edges 3 px outside it, pulsing slowly; no mouse
local function CreateHighlight()
    local h = CreateFrame("Frame", "ForeverMarketTourHighlight", UIParent)
    h:SetFrameStrata(STRATA)
    h:SetFrameLevel(10)
    h:EnableMouse(false)
    local edges = {
        { "TOPLEFT", "TOPRIGHT", nil, 2 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 2 },
        { "TOPLEFT", "BOTTOMLEFT", 2, nil }, { "TOPRIGHT", "BOTTOMRIGHT", 2, nil },
    }
    for _, e in ipairs(edges) do
        local t = h:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
        t:SetPoint(e[1])
        t:SetPoint(e[2])
        if e[3] then t:SetWidth(e[3]) end
        if e[4] then t:SetHeight(e[4]) end
    end
    local pulse = h:CreateAnimationGroup()
    if pulse then
        pulse:SetLooping("BOUNCE")
        local fade = pulse:CreateAnimation("Alpha")
        fade:SetFromAlpha(1)
        fade:SetToAlpha(0.35)
        fade:SetDuration(0.9)
        h.pulse = pulse
    end
    h:Hide()
    return h
end

local Place -- below

local function CreateBubble()
    local ok, frame = pcall(CreateFrame, "Frame", "ForeverMarketTour", UIParent, "GlowBoxTemplate")
    if not ok or not frame then
        frame = CreateFrame("Frame", "ForeverMarketTour", UIParent, "TooltipBackdropTemplate")
        if FM.OpaqueBack then FM.OpaqueBack(frame) end
    end
    frame:Hide()
    frame:SetSize(W, 120)
    frame:SetFrameStrata(STRATA)
    frame:SetFrameLevel(20)
    frame:SetClampedToScreen(true) -- the last guard; FM.TourPlace keeps it on screen
    -- clicks on it do not reach the world; never the wheel or a key (the sniper's wheel, the key bindings)
    frame:EnableMouse(true)

    frame.top = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.top:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -10)
    frame.top:SetJustifyH("LEFT")
    frame.pips = {}
    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.title:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -26)
    frame.title:SetWidth(TEXT_W - 16) -- clear of the close button
    frame.title:SetJustifyH("LEFT")
    frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.text:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -6)
    frame.text:SetWidth(TEXT_W)
    frame.text:SetJustifyH("LEFT")
    frame.text:SetJustifyV("TOP")
    frame.text:SetWordWrap(true)
    frame.status = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    frame.status:SetPoint("TOPLEFT", frame.text, "BOTTOMLEFT", 0, -6)
    frame.status:SetWidth(TEXT_W)
    frame.status:SetJustifyH("LEFT")

    frame.primary = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.primary:SetSize(90, 22)
    frame.primary:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 10)
    frame.primary:SetScript("OnClick", function()
        Click(current and current.view.ok and "ok" or "next")
    end)
    frame.extra = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.extra:SetSize(90, 22)
    frame.extra:SetScript("OnClick", function() Click("extra") end)
    -- Skip: a text button bottom left
    frame.skip = CreateFrame("Button", nil, frame)
    frame.skip:SetSize(44, 22)
    frame.skip:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD - 4, 10)
    frame.skip:SetNormalFontObject("GameFontNormalSmall")
    frame.skip:SetHighlightFontObject("GameFontHighlightSmall")
    frame.skip:SetText("Skip")
    frame.skip:SetScript("OnClick", function() Click("skip") end)
    frame.close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    frame.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 2, 2)
    frame.close:SetScript("OnClick", function() Click("close") end)
    frame.close:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Close the tutorial")
        GameTooltip:Show()
    end)
    frame.close:SetScript("OnLeave", function() GameTooltip:Hide() end)

    frame.arrow = CreateArrow(frame)
    -- fades in over 0.2 s
    local fade = frame:CreateAnimationGroup()
    if fade then
        local alpha = fade:CreateAnimation("Alpha")
        alpha:SetFromAlpha(0)
        alpha:SetToAlpha(1)
        alpha:SetDuration(0.2)
        frame.fade = fade
    end
    -- the widget's window can be dragged: the bubble follows it 5 times a second
    local wait = 0
    frame:SetScript("OnUpdate", function(_, elapsed)
        wait = wait + (elapsed or 0)
        if wait < TICK then return end
        wait = 0
        Guard(Place)
    end)
    frame:SetScript("OnHide", function()
        if highlight then highlight:Hide() end
    end)
    highlight = CreateHighlight()
    f = frame
end

-- One pip per chapter at the top line's right, left of the close button: the current one gold, the ones before it
-- dim gold, the ones after it grey
local function FillPips(view)
    for i = 1, math_max(view.chapters or 0, #f.pips) do
        local pip = f.pips[i]
        if i <= (view.chapters or 0) then
            if not pip then
                pip = f:CreateTexture(nil, "OVERLAY")
                pip:SetSize(6, 6)
                f.pips[i] = pip
            end
            pip:ClearAllPoints()
            pip:SetPoint("TOPRIGHT", f, "TOPRIGHT", -30 - (view.chapters - i) * 10, -13)
            if i == view.chapterIndex then
                pip:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
            elseif i < (view.chapterIndex or 0) then
                pip:SetColorTexture(0.6, 0.5, 0.1, 1)
            else
                pip:SetColorTexture(0.35, 0.35, 0.35, 1)
            end
            pip:Show()
        elseif pip then
            pip:Hide()
        end
    end
end

-- The view's texts and buttons, and the bubble's height from them
local function Fill(view)
    f.top:SetText("Tutorial \194\183 " .. (view.chapterTitle or ""))
    FillPips(view)
    f.title:SetText(view.title or "")
    f.text:SetText(view.text or "")
    local height = 26 + Height(f.title) + 6 + Height(f.text)
    if view.status then
        local c = view.statusColor or { 0.8, 0.8, 0.8 }
        f.status:SetText(view.status)
        f.status:SetTextColor(c[1], c[2], c[3])
        f.status:Show()
        height = height + 6 + Height(f.status)
    else
        f.status:Hide()
    end
    if view.button then
        f.primary:SetText(view.button)
        FitButton(f.primary, 90)
        f.primary:Show()
    else
        f.primary:Hide()
    end
    if view.extra then
        f.extra:SetText(view.extra.label or "")
        FitButton(f.extra, 90)
        f.extra:ClearAllPoints()
        if view.button then
            f.extra:SetPoint("RIGHT", f.primary, "LEFT", -6, 0)
        else
            f.extra:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 10)
        end
        f.extra:Show()
    else
        f.extra:Hide()
    end
    f.skip:SetShown(view.skippable and true or false)
    f.height = math_floor(height + 14 + 22 + 10)
    f:SetHeight(f.height)
end

-- The arrow on the edge that faces the widget, at at along it (FM.TourPlace), turned the way HelpTip turns its own
local function PointArrow(side, at)
    local arrow = f.arrow
    if not arrow then return end
    local spec = ARROW[side]
    if not spec then
        arrow:Hide()
        return
    end
    if arrow.rotation ~= spec.degrees and type(arrow.Arrow) == "table" and type(arrow.Glow) == "table"
        and type(SetClampedTextureRotation) == "function" then
        SetClampedTextureRotation(arrow.Arrow, spec.degrees)
        SetClampedTextureRotation(arrow.Glow, spec.degrees)
        arrow.Glow:ClearAllPoints()
        arrow.Glow:SetPoint("CENTER", arrow.Arrow, "CENTER", spec.glowX, spec.glowY)
        arrow.rotation = spec.degrees
    end
    arrow:ClearAllPoints()
    -- its center 5 px outside the edge, as HelpTip.ArrowOffsets
    if side == "bottom" then
        arrow:SetPoint("CENTER", f, "TOPLEFT", at, 5)
    elseif side == "top" then
        arrow:SetPoint("CENTER", f, "BOTTOMLEFT", at, -5)
    elseif side == "right" then
        arrow:SetPoint("CENTER", f, "TOPLEFT", -5, -at)
    else
        arrow:SetPoint("CENTER", f, "TOPRIGHT", 5, -at)
    end
    arrow:Show()
end

local function Float()
    f:ClearAllPoints()
    f:SetPoint("TOP", UIParent, "TOP", 0, -160)
    if f.arrow then f.arrow:Hide() end
    highlight:Hide()
end

-- The bubble next to its widget (one SetPoint on UIParent), beside the step's window when it has one (around), off
-- the window it avoids while that is shown (avoid, FRV-465), the arrow and the outline around the widget; without an
-- anchor at the top center. A widget that is gone for a moment leaves the bubble where it was. The step's cover goes with it
Place = function()
    local c = current
    if not (f and c) then return end
    local anchor = c.view.anchor
    local region = anchor and FM.TourRegion(anchor) or nil
    if c.view.example and FM.TableExample then region = FM.TableExample(true) end
    local target = FM.TourRegionRect(region)
    FM.TourCover.Follow(c.view, target)
    if not region and not anchor then
        Float()
        return
    end
    local screen = ScreenRect()
    if not (target and screen) then
        if not f.placed then Float() end
        return
    end
    local around = c.view.around and FM.TourRegionRect(FM.TourRegion(c.view.around)) or nil
    local avoid = c.view.avoid and FM.TourRegionRect(FM.TourRegion(c.view.avoid)) or nil
    local side, rect, at = FM.TourPlace(target, { w = W, h = f.height or 120 }, screen, c.view.sides, c.view.align, around,
        avoid)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", rect.left, rect.top)
    f.placed = true
    PointArrow(side, at)
    highlight:ClearAllPoints()
    highlight:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", target.left - 5, target.top + 5)
    highlight:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", target.right + 5, target.bottom - 5)
    highlight:Show()
    if highlight.pulse and not highlight.pulse:IsPlaying() then highlight.pulse:Play() end
end

-- A view shown (FM.TourStepView's fields); handlers: next, skip, close, ok, extra, each called with the view. The same
-- step at the same anchor again only updates the texts (no new fade)
function Bubble.Show(view, handlers)
    if not f then
        local ok, err = pcall(CreateBubble)
        if not ok then
            FM.PrintError("Failed to create the tutorial's bubble: " .. tostring(err))
            return
        end
    end
    local same = f:IsShown() and current ~= nil and current.view.step == view.step and current.view.anchor == view.anchor
    current = { view = view, handlers = handlers or {} }
    Fill(view)
    if not same then f.placed = false end
    Place()
    if not same then
        f:Show()
        if f.fade then f.fade:Play() end
        FM.RefreshTourButtons()
    end
end

-- keep: another step follows right away, its window stays covered until then (FM.TourCover.Wait)
function Bubble.Hide(keep)
    local was = f ~= nil and f:IsShown()
    current = nil
    if keep then FM.TourCover.Wait() else FM.TourCover.Hide() end
    if FM.TableExample then FM.TableExample(false) end
    if f then f:Hide() end
    if highlight then highlight:Hide() end
    if was then FM.RefreshTourButtons() end
end

function Bubble.Shown()
    return f ~= nil and f:IsShown() and true or false
end

-- The view shown, nil when none (the tests)
function Bubble.Current()
    return current and current.view or nil
end

---------------------------------------------------------------- the world state

local combatHold = false -- from PLAYER_REGEN_DISABLED until a second after the fight

local BoundKey = FM.BoundKey

-- The picks of the plan shown (FM.trade, trade/picks/), nil without a plan
local function PlanPicks()
    local trade = FM.trade
    if type(trade) ~= "table" or type(trade.picks) ~= "table" then return nil end
    local n = 0
    for _, pick in ipairs(trade.picks) do
        if type(pick) == "table" and not pick.extra then n = n + 1 end
    end
    return n
end

-- A purchase runs or waits, or something asks the player: the sniper's banner holds an offer or buys, a purchase
-- waits for its confirm, the Upgrades buy window, Blizzard's buy dialog of the Auction House or a popup is up (read
-- only)
local function Buying()
    if FM.SnipeShown and FM.SnipeShown() and FM.SnipeStatus then
        local ok, _, kind = pcall(FM.SnipeStatus)
        if ok and (kind == "hit" or kind == "buying") then return true end
    end
    if FM.SnipeConfirming and FM.SnipeConfirming() then return true end
    local buy = _G.ForeverMarketUpgradeBuy
    if type(buy) == "table" and buy.IsShown and buy:IsShown() then return true end
    local ah = _G.AuctionHouseFrame
    local dialog = type(ah) == "table" and ah.BuyDialog
    if type(dialog) == "table" and dialog.IsShown and dialog:IsShown() then return true end
    if type(StaticPopup_IsAnyDialogShown) == "function" and StaticPopup_IsAnyDialogShown() then return true end
    return false
end

-- The tab ids the strip shows now (Settings > Tabs, never those of the Auction House window), and the ids of the
-- Auction House window's tabs that show there (FM.AHTabOn; FRV-464: a step on one waits for the Auction House); nil with
-- the window's files absent
local function ShownTabs()
    local byId = FM.TableUI and FM.TableUI.TAB_BY_ID
    if type(byId) ~= "table" or not FM.TableTabVisible then return nil, nil end
    local shown, ahTabs = {}, {}
    for id, tab in pairs(byId) do
        if FM.TableTabVisible(id) then shown[id] = true end
        if type(tab) == "table" and tab.ahPage and FM.AHTabOn(id) then ahTabs[id] = true end
    end
    return shown, ahTabs
end

-- Why a deep scan cannot start now (scan/DeepScan.lua), read only at the Auction House: the first scan's status line
local function ScanText()
    if not FM.DeepScanRefusal then return nil end
    local ok, text = pcall(FM.DeepScanRefusal)
    return (ok and type(text) == "string") and text or nil
end

-- The world state of core/Tour.lua from what exists now
function FM.TourWorld()
    local w = { anchors = {}, keys = {} }
    w.ah = FM.ahOpen == true
    local r = FM.realm
    local last = FM.OwnLast(r)
    w.snapshot = last ~= nil and type(last.t) == "number"
    w.scans = type(r) == "table" and type(r.scans) == "table" and #r.scans or 0 -- the scan log's lines
    w.scanText = w.ah and ScanText() or nil
    local s = FM.GetSettings and FM.GetSettings() or {}
    w.autoScan = s.autoDeepScan and true or false
    w.ahButtons = s.ahButtons ~= false
    w.shiftTips = s.tableShiftTips and true or false
    w.rowTips = s.rowTips ~= false
    w.dynamicPicks = s.tablePicksDynamic and true or false
    w.requireUnits = s.snipeRequireUnits ~= false
    w.itemClicks = FM.GuideKeys("item.find") ~= nil and FM.GuideKeys("item.history") ~= nil
    w.table = FM.TableShown and FM.TableShown() or false
    w.tab = FM.TableTabShown and FM.TableTabShown() or nil
    w.tabs, w.ahTabs = ShownTabs()
    w.page = FM.AHPageShown and FM.AHPageShown() or nil
    local groups, all = FM.TourShownGroups()
    w.groupsHidden = type(groups) == "table" and #groups < all or false
    w.busy = FM.TableBusyShown and FM.TableBusyShown() or false
    w.snipe = FM.SnipeShown and FM.SnipeShown() or false
    w.picks = PlanPicks()
    w.combat = (InCombatLockdown and InCombatLockdown()) or combatHold
    w.buying = Buying()
    w.keys.FOREVERMARKET_TABLE = BoundKey("FOREVERMARKET_TABLE")
    w.keys.FOREVERMARKET_SNIPE = BoundKey("FOREVERMARKET_SNIPE")
    for _, id in ipairs(FM.TourAnchorIds()) do
        if FM.TourRegionRect(FM.TourRegion(id)) then w.anchors[id] = true end
    end
    return w
end

---------------------------------------------------------------- the driver

local driver = CreateFrame("Frame")
driver:Hide()
local welcomeDue = false   -- a new install's welcome may show (6 s after the first loading screen)
local debugShown = false   -- /ffm tutorial show holds the bubble
local shownKey             -- the step and anchor of the bubble the driver shows
local pendingKey, pendingSince -- the one whose conditions hold, not yet SHOW_DELAY long
local tabAsked             -- the step whose tab was selected once
local missing              -- what Continue tutorial said is missing, shown beside the buttons until it is there

local function HideBubble(keep)
    Bubble.Hide(keep)
    shownKey, pendingKey = nil, nil
end

-- Whether the sniper has to wait: a step of the sniper's chapter is explained, or waits for its window to open
function FM.TourPausesSniper()
    if debugShown then
        local view = Bubble.Current()
        return view ~= nil and view.chapter == "sniper"
    end
    local tour = FM.Tour()
    local step = tour and tour.state == "active" and FM.TourStep(tour.step) or nil
    return step ~= nil and step.chapter == "sniper"
end

local function FollowSniper()
    if FM.SnipeFollowTour then FM.SnipeFollowTour() end
end

local function RunDriver()
    local tour = FM.Tour()
    local run = tour ~= nil and (tour.state == "active" or (tour.state == "new" and welcomeDue))
    if run then
        driver:Show()
    else
        driver:Hide()
        if not debugShown then HideBubble() end
    end
    FollowSniper()
end

-- After a button or a command changed the state: the bubble goes (a /ffm tutorial show bubble too, so the driver shows
-- bubbles again), the driver follows the state, the buttons their labels. keep: a Next, see Bubble.Hide
local function Changed(keep)
    debugShown = false
    HideBubble(keep)
    FM.TourCover.Reset()
    tabAsked, missing = nil, nil
    RunDriver()
    FM.RefreshTourButtons()
end

-- An error in the tour ends it: nothing of it may stay on screen (a cover, a window held in front, a paused sniper)
Guard = function(run, ...)
    local ok, err = pcall(run, ...)
    if ok then return end
    debugShown, welcomeDue, missing = false, false, nil
    local tour = FM.Tour()
    if tour then FM.TourStop(tour, "error") end
    driver:Hide()
    pcall(HideBubble)
    pcall(FollowSniper)
    pcall(FM.RefreshTourButtons)
    FM.PrintError("The tutorial ended because of an error: " .. tostring(err))
end

local handlers = {}
function handlers.next()
    local tour = FM.Tour()
    if not tour then return end
    -- the welcome of a new install: Begin tutorial
    if tour.state == "new" then FM.TourStart(tour) end
    welcomeDue = false
    FM.TourNext(tour, FM.TourWorld())
    Changed(tour.state == "active")
end
handlers.skip = handlers.next -- FM.TourNext knows a Skip from a Next
function handlers.ok()
    FM.TourOk(FM.Tour())
    Changed()
end
function handlers.close()
    local tour = FM.Tour()
    if tour then FM.TourStop(tour, "x") end
    welcomeDue = false
    Changed()
    FM.Print(ClosedLine(tour))
end
-- the second button runs its action and leaves the step up, without its cover: what it opened has to be seen
function handlers.extra(view)
    if not (view and view.extra and type(view.extra.action) == "function") then return end
    FM.TourCover.Off(view.step)
    view.extra.action()
end

-- The bubble of a view once its conditions held SHOW_DELAY long; nothing to show hides it
local function Present(view)
    if not (view and view.show) then
        pendingKey = nil
        if shownKey then HideBubble() end
        -- the tour waits for the player: no cover left of the step before. A step that only waits for its window to
        -- finish computing keeps it for its second
        if not (view and view.idle) then FM.TourCover.Hide() end
        return
    end
    if not view.cover then FM.TourCover.Hide() end
    local key = view.step .. "|" .. (view.anchor or "")
    if shownKey == key and Bubble.Shown() then
        Bubble.Show(view, handlers) -- the same bubble, its texts again
        return
    end
    if shownKey then HideBubble(view.cover ~= nil) end
    local now = GetTime()
    if pendingKey ~= key then
        pendingKey, pendingSince = key, now
        return
    end
    if now - pendingSince < SHOW_DELAY then return end
    Bubble.Show(view, handlers)
    shownKey, pendingKey = key, nil
end

-- "Open the Auction House to go on.": the window a view waits for, nil when it waits for none
local function MissingText(view, w)
    local wait = view and view.waitsFor and FM.TourViewWait(view, w)
    return wait and (wait:sub(1, 1):upper() .. wait:sub(2) .. " to go on.") or nil
end

-- One look: the world, the view, the bubble
local function Tick()
    if debugShown then return end
    local tour = FM.Tour()
    if not tour or not (tour.state == "active" or (tour.state == "new" and welcomeDue)) then
        RunDriver()
        return
    end
    FollowSniper()
    local w = FM.TourWorld()
    local view
    if tour.state == "active" then
        view = FM.TourView(tour, w)
        if tour.state ~= "active" then -- passed its last step
            Changed()
            return
        end
        -- a closed AH undid the selection of its tab (the strip falls back to its first tab, FRV-478): select it
        -- again once the AH is open
        if view and view.waitsFor == "ah" and view.tab then tabAsked = nil end
        if view and view.selectTab and tabAsked ~= view.step and FM.OpenTable then
            tabAsked = view.step
            FM.OpenTable(view.selectTab)
        end
        -- what is missing beside the buttons: gone, or another window, once the tour waits for that
        if missing and view then
            local text = MissingText(view, w)
            if text ~= missing then
                missing = text
                FM.RefreshTourButtons()
            end
        end
    elseif not (w.combat or w.buying) then
        local step = FM.TourStep("welcome") or FM.TOUR_STEPS[1]
        view = step and FM.TourStepView(step, w, false)
    end
    Present(view)
end
FM.TourTick = function() Guard(Tick) end

local elapsedTotal = 0
driver:SetScript("OnUpdate", function(_, elapsed)
    elapsedTotal = elapsedTotal + (elapsed or 0)
    if elapsedTotal < TICK then return end
    elapsedTotal = 0
    FM.TourTick()
end)

---------------------------------------------------------------- what the tour waits for

-- "it goes on after the fight", nil outside of one and of a purchase
local function BusyLine(w)
    if w.combat then return "it goes on after the fight." end
    if w.buying then return "it goes on after the purchase." end
    return nil
end

-- "open the marketplace (U) to go on", ... for a chat line; nil when the tour waits for nothing the player can do (its
-- bubble is about to show; its tab is about to be selected)
local function WaitLine(view, w)
    local busy = BusyLine(w)
    if busy then return busy end
    local wait = view and view.waitsFor and FM.TourViewWait(view, w)
    if wait then return wait .. " to go on." end
    if view and view.idle then return "it goes on when the marketplace has finished computing." end
    return nil
end

---------------------------------------------------------------- login, combat

local entered = false
FM.On("PLAYER_ENTERING_WORLD", function()
    if entered then return end
    entered = true
    local tour = FM.Tour()
    if not tour then return end
    -- an account that already used the AddOn: one chat line, once
    if tour.news then
        C_Timer.After(LINE_DELAY, function()
            local t = FM.Tour()
            if not (t and t.news) then return end
            t.news = nil
            FM.Print(NEWS_LINE)
        end)
    end
    -- a new install: the welcome after the default keys were given, out of combat (the driver waits for that)
    if tour.state == "new" then
        C_Timer.After(WELCOME_DELAY, function()
            welcomeDue = true
            RunDriver()
        end)
    elseif tour.state == "active" then
        -- a tour in the middle (a /reload, another character): on at the same step, and what it waits for, once
        RunDriver()
        C_Timer.After(LINE_DELAY, function()
            local t = FM.Tour()
            if not (t and t.state == "active") or Bubble.Shown() then return end
            local w = FM.TourWorld()
            local wait = FM.TourViewWait(FM.TourView(t, w), w)
            if wait then FM.Print("Tutorial: " .. wait .. " to go on. " .. CMD .. " tutorial stop ends it.") end
        end)
    end
end)

-- In combat the bubble goes at once (InCombatLockdown is not true yet at this event) and nothing shows or advances;
-- back a second after the fight
local combatToken = 0
FM.On("PLAYER_REGEN_DISABLED", function()
    combatHold = true
    combatToken = combatToken + 1
    debugShown = false -- a /ffm tutorial show bubble goes for good
    HideBubble()
    FollowSniper()
end)
FM.On("PLAYER_REGEN_ENABLED", function()
    combatToken = combatToken + 1
    local token = combatToken
    C_Timer.After(COMBAT_BACK, function()
        if token == combatToken then combatHold = false end
    end)
end)

---------------------------------------------------------------- begin, continue, stop

-- The tour from its first step after the welcome (/ffm tutorial, Begin tutorial, Start over); after /ffm tutorial reset
-- a fresh record
local function Begin()
    local tour = FM.Tour()
    if not tour then
        if not FM.db then return end
        tour = FM.TourInit(FM.db, true)
    end
    welcomeDue = false
    FM.TourStart(tour, true)
    Changed()
end

-- An unfinished tour goes on at its step (FRV-1283: /ffm tutorial, Continue tutorial). The marketplace opens when the
-- step needs it, the click asked for it; the Auction House and the sniper are the player's to open. Returns the view
-- now and its world, a fight or a purchase aside (FM.TourLook)
local function Continue()
    local tour = FM.Tour()
    FM.TourResume(tour)
    welcomeDue = false
    Changed()
    local w = FM.TourWorld()
    local view = FM.TourLook(tour, w)
    if view and view.waitsFor == "table" and FM.OpenTable then
        FM.OpenTable()
        w = FM.TourWorld()
        view = FM.TourLook(tour, w)
    end
    return view, w
end

-- /ffm tutorial stop: the tour (or a new install's welcome) closed, with its line
local function Stop(how)
    local tour = FM.Tour()
    if not (tour and (tour.state == "active" or tour.state == "new")) then
        FM.Print("The tutorial is not running. " .. CMD .. " tutorial " .. Verb(tour) .. " it.")
        return
    end
    FM.TourStop(tour, how)
    welcomeDue = false
    Changed()
    FM.Print(ClosedLine(tour))
end

---------------------------------------------------------------- the commands

-- /ffm tutorial show <step>: that step's bubble now, at its anchor when that is on screen, else at the top center; its
-- buttons just close it (the second one still runs its action)
local function StepIds()
    local ids = {}
    for _, step in ipairs(FM.TOUR_STEPS) do ids[#ids + 1] = step.id end
    return table.concat(ids, ", ")
end

local debugHandlers = {}
local function DebugClose()
    debugShown = false
    HideBubble()
    RunDriver()
end
debugHandlers.next, debugHandlers.skip, debugHandlers.close, debugHandlers.ok = DebugClose, DebugClose, DebugClose, DebugClose
debugHandlers.extra = handlers.extra

local function ShowStep(id)
    local step = id ~= "" and FM.TourStep(id) or nil
    if not step then
        FM.PrintError(string.format("Failed to execute command. Invalid value '%s' for 'tutorial show' (expected one of: %s)",
            id, StepIds()))
        return
    end
    local w = FM.TourWorld()
    HideBubble()
    FM.TourCover.Reset()
    debugShown = true
    Guard(Bubble.Show, FM.TourStepView(step, w, FM.TourAnchorOn(step, w)), debugHandlers)
    FollowSniper()
end

-- /ffm tutorial check: one line per step with its anchor, its fallback, its window and the window it keeps off, each with
-- whether it is on screen now
local function Check()
    local w = FM.TourWorld()
    local function State(id)
        if not FM.TourRegistered(id) then return id .. ": not registered" end
        return id .. ": " .. (w.anchors[id] and "on screen" or "not on screen")
    end
    FM.Print("Tutorial steps (id, chapter, anchor):")
    for _, step in ipairs(FM.TOUR_STEPS) do
        local where = step.anchor and State(step.anchor) or "no anchor"
        if step.fallback then where = where .. ", else " .. State(step.fallback) end
        if step.around then where = where .. ", beside " .. State(step.around) end
        if step.avoid then where = where .. ", off " .. State(step.avoid) end
        if step.cover then where = where .. ", covers " .. State(step.cover[1]) end
        print(string.format("  %s%s %s%s, %s|r", C.ORANGE, step.id, C.YELLOW, step.chapter, where))
    end
end

-- /ffm tutorial [restart | stop | reset | check | show <step>], also /ffm tour
function FM.TourCommand(arg)
    local word, rest = (arg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    if word == "" then
        -- an unfinished one goes on, as Continue tutorial does, and says what it waits for; else from the beginning
        if not FM.TourResumeStep(FM.Tour()) then
            Begin()
        elseif Bubble.Shown() and not debugShown then
            FM.Print("Tutorial: it is on your screen. Its X closes it, " .. CMD .. " tutorial restart starts over.")
        else
            local line = WaitLine(Continue())
            if line then
                FM.Print("Tutorial: " .. line .. " " .. CMD .. " tutorial restart starts over, " .. CMD
                    .. " tutorial stop ends it.")
            end
        end
    elseif word == "restart" then
        Begin()
    elseif word == "stop" then
        Stop("command")
    elseif word == "reset" then
        -- for testing: a new install again at the next /reload (FM.TourInit reads the mark as no saved data)
        if FM.db then
            FM.db.tour = nil
            FM.db.tourReset = true
        end
        welcomeDue, debugShown = false, false
        Changed()
        FM.Print("Tutorial reset: after a /reload this account is a new install for the tutorial, and its welcome shows "
            .. WELCOME_DELAY .. " seconds after the loading screen.")
    elseif word == "check" then
        Check()
    elseif word == "show" then
        ShowStep((rest or ""):lower())
    else
        FM.PrintError(string.format("Failed to execute command. Invalid value '%s' for 'tutorial' (expected restart, stop, reset, check or show <step>)",
            word))
    end
end

---------------------------------------------------------------- the buttons (FRV-1283)

local BEGIN, OVER, CONTINUE = "Begin tutorial", "Start over", "Continue tutorial"
FM.TOUR_BEGIN_TIP = "Bubbles that point at the parts of the marketplace and the sniper, about three minutes, closed at any time. Also "
    .. CMD .. " tutorial."

-- What the buttons say now: start (the left one's label), and while a tour was begun and not finished go, the right one:
-- "on" or "off" (its bubble is on screen); missing: what Continue tutorial lacks, beside them
function FM.TourButtons()
    if not FM.TourResumeStep(FM.Tour()) then return { start = BEGIN } end
    local up = Bubble.Shown() and not debugShown
    return { start = OVER, go = up and "off" or "on", missing = missing }
end

-- "Goes on at "The budget row"."
local function GoTip()
    if FM.TourButtons().go == "off" then return ON_SCREEN end
    local tour = FM.Tour()
    local w = FM.TourWorld()
    local view = FM.TourLook(tour, w)
    local step = FM.TourStep(view and view.step or FM.TourResumeStep(tour))
    return step and ("Goes on at \"" .. FM.TourStepView(step, w, false).title .. "\".") or nil
end

local function ButtonTip(button, Title, Text)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(Title())
        local text = Text()
        if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local places = {} -- { start, go, note, done, follow } per place the buttons stand at

local function FillPlace(place)
    local now = FM.TourButtons()
    place.start:SetText(now.start)
    place.go:SetShown(now.go ~= nil)
    place.go:SetEnabled(now.go == "on")
    place.note:SetText(now.missing or "")
    if place.follow then place.follow(now) end
end

-- Every place's buttons follow the tour's state
function FM.RefreshTourButtons()
    for _, place in ipairs(places) do FillPlace(place) end
end

-- In a fight or a purchase nothing shows yet: one chat line says so
local function SayBusy(w)
    local busy = BusyLine(w)
    if busy then FM.Print("Tutorial: " .. busy) end
end

-- The buttons of one place (the settings' About tab, the help page's First steps): start and go (buttons) and note (a
-- font string) are its own, their labels, clicks and tooltips come from here. done: called after a click that had
-- nothing missing; follow(now): called with FM.TourButtons() after each change
function FM.TourBindButtons(place)
    places[#places + 1] = place
    place.go:SetText(CONTINUE)
    place.go:SetMotionScriptsWhileDisabled(true) -- greyed it says why
    place.note:SetTextColor(1, 0.5, 0.2)
    ButtonTip(place.start, function() return FM.TourButtons().start end, function()
        return FM.TourButtons().go and "The tutorial from its beginning." or FM.TOUR_BEGIN_TIP
    end)
    ButtonTip(place.go, function() return CONTINUE end, GoTip)
    place.start:SetScript("OnClick", function()
        Guard(function()
            Begin()
            if place.done then place.done() end
            SayBusy(FM.TourWorld())
        end)
    end)
    place.go:SetScript("OnClick", function()
        Guard(function()
            local view, w = Continue()
            missing = MissingText(view, w)
            FM.RefreshTourButtons()
            if missing then return end
            if place.done then place.done() end
            SayBusy(w)
        end)
    end)
    FillPlace(place)
end

-- Whether the driver runs (the tests)
function FM.TourDriverRuns()
    return driver:IsShown() and true or false
end

local _, ns = ...

-- The tracker (FRV-687): a small frame on the screen with the aim, a bar for its Honor and one for each mark it needs, and
-- the short form of what to do for it. It is this AddOn's own and holds nothing protected, so it may show, hide and
-- change in a fight. What it says is decided in Advice.lua (ns.TrackerView); it follows the plan as the window does.

local L = ns.L

local ipairs = ipairs
local type = type
local math_max = math.max
local string_format = string.format
local CreateFrame = CreateFrame

local WIDTH, PAD, ICON = 236, 7, 24
local BAR_H, BAR_GAP = 14, 3
-- Where it stands until it is dragged: left of the middle, off the game's own frames
local PLACE = { point = "LEFT", relPoint = "LEFT", x = 280, y = 60 }
-- The color of its edge and its line by ns.TrackerView's state
local STATE_COLORS = { now = ns.TEXT_COLORS.GREEN, full = ns.TEXT_COLORS.ORANGE }

local frame
-- What it shows (ns.TrackerView), nil for nothing to show
local view
-- Told by the events: InCombatLockdown() can still be false while the game says that a fight begins
local inCombat = false

-- Put it at its scale and place. The place is saved in the screen's units, so another scale does not move it away
local function SetPlace()
    frame.placed = ns.GetDB().trackerScale
    local place, scale = ns.GetStore().tracker, ns.GetDB().trackerScale / 100
    if not (type(place) == "table" and type(place.point) == "string" and type(place.relPoint) == "string"
        and type(place.x) == "number" and type(place.y) == "number") then
        place = PLACE
    end
    frame:SetScale(scale)
    frame:ClearAllPoints()
    frame:SetPoint(place.point, UIParent, place.relPoint, place.x / scale, place.y / scale)
end

-- The end of a drag: save the place
local function StopMoving(self)
    if not self.moving then
        return
    end
    self.moving = nil
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    local scale = self.placed / 100
    ns.GetStore().tracker = { point = point, relPoint = relPoint, x = x * scale, y = y * scale }
end

local function OpenMenu()
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    MenuUtil.CreateContextMenu(frame, function(_, root)
        root:CreateTitle(L.SETTINGS_NAME)
        root:CreateButton(L.TRACKER_WAY, function()
            ns.ShowAimWay()
        end)
        root:CreateButton(ns.GetDB().lockTracker and L.TRACKER_UNLOCK or L.TRACKER_LOCK, function()
            ns.SetOption("lockTracker", not ns.GetDB().lockTracker)
        end)
        root:CreateButton(L.TRACKER_HIDE, function()
            ns.SetOption("showTracker", false)
            ns.Print(L.TRACKER_HIDDEN, "/fpg tracker")
        end)
    end)
end

local function Create()
    local f = CreateFrame("Button", "ForeverPvPGearingTracker", UIParent)
    frame = f
    f:SetSize(WIDTH, 60)
    f:SetFrameStrata("LOW")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetDontSavePosition(true)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:RegisterForDrag("LeftButton")
    local back = f:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 0.6)
    f.edge = f:CreateTexture(nil, "BORDER")
    f.edge:SetPoint("TOPLEFT")
    f.edge:SetPoint("BOTTOMLEFT")
    f.edge:SetWidth(3)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(ICON, ICON)
    f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -PAD)
    f.name = ns.CreateText(f, "GameFontNormalSmall", WIDTH - ICON - 3 * PAD)
    f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", PAD, 0)
    f.todo = ns.CreateText(f, "GameFontHighlightSmall", WIDTH - 2 * PAD)
    f.bars = {}
    f:SetScript("OnDragStart", function(self)
        if not ns.GetDB().lockTracker then
            self.moving = true
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", StopMoving)
    -- hidden while it is dragged (a fight begins): the drag's end is not told then
    f:SetScript("OnHide", StopMoving)
    f:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            OpenMenu()
        else
            ns.ShowWindow()
        end
    end)
    ns.SetTip(f, function()
        return not ns.GetDB().lockTracker and L.TRACKER_TIP or nil
    end)
    SetPlace()
end

-- Fill it from the view, top to bottom
local function Fill()
    local color = STATE_COLORS[view.state]
    local edge, line = color or ns.TEXT_COLORS.GREY, color or ns.TEXT_COLORS.WHITE
    frame.edge:SetColorTexture(edge[1], edge[2], edge[3])
    ns.SetItemIcon(frame.icon, view.item)
    frame.name:SetText(view.name)
    local y = PAD + math_max(ICON, frame.name:GetStringHeight()) + 5
    for i, need in ipairs(view.needs) do
        local bar = frame.bars[i]
        if not bar then
            bar = ns.CreateBar(frame, WIDTH - 2 * PAD, BAR_H)
            frame.bars[i] = bar
        end
        bar.color = ns.BAR_COLORS[need.kind]
        ns.SetBar(bar, need.have, need.need, string_format(L.TRACKER_BAR, need.name, ns.Thousands(need.have),
            ns.Thousands(need.need)))
        bar:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -y)
        y = y + BAR_H + BAR_GAP
    end
    for i = #view.needs + 1, #frame.bars do
        frame.bars[i]:Hide()
    end
    frame.todo:SetText(view.line)
    frame.todo:SetTextColor(line[1], line[2], line[3])
    frame.todo:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -y - 1)
    frame:SetHeight(y + 1 + math_max(10, frame.todo:GetStringHeight()) + PAD)
end

-- Show it as the settings and the last plan have it, or hide it
function ns.RefreshTracker()
    local db = ns.GetDB()
    if not (view and ns.GetStore() and db.enabled and db.showTracker and not (db.hideTrackerInCombat and inCombat)) then
        if frame then
            frame:Hide()
        end
        return
    end
    if not frame then
        Create()
    elseif frame.placed ~= db.trackerScale then
        SetPlace()
    end
    frame:SetAlpha(db.trackerOpacity / 100)
    Fill()
    frame:Show()
end

-- The plan shown and its info
local shownPlan, shownInfo

local function Show()
    local char = ns.GetCharacter()
    view = shownPlan and char
        and ns.TrackerView(shownPlan, ns.StatusOf(char, ns.GetDB()), ns.LineContext(shownInfo, ns.ItemName)) or nil
    ns.RefreshTracker()
end
ns.OnNames(Show)

ns.OnPlanChanged(function(plan, info, loading)
    -- while the values of items are still missing the aim may be another: what is shown stays
    if plan and loading then
        return
    end
    shownPlan, shownInfo = plan, info
    Show()
end)

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        inCombat = InCombatLockdown() == true
    else
        inCombat = event == "PLAYER_REGEN_DISABLED"
    end
    ns.RefreshTracker()
end)

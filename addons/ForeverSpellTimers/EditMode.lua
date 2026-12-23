local _, ns = ...

-- Moving a frame in Edit Mode: Blizzard's highlight around it, dragged with the mouse, snapping to the screen's center
-- line. The bars and every text that can stand apart from them have a mover each; when they are shown, and where a
-- moved frame's place is saved, is up to their own files.

local CreateFrame = CreateFrame
local math_abs = math.abs
local type = type

-- Edit Mode look: the same nine-slice highlight Blizzard uses for its own frames
local EDIT_MODE_LAYOUT = {
    ["TopRightCorner"] = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = 8 },
    ["TopLeftCorner"] = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = 8 },
    ["BottomLeftCorner"] = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = -8 },
    ["BottomRightCorner"] = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = -8 },
    ["TopEdge"] = { atlas = "_%s-NineSlice-EdgeTop" },
    ["BottomEdge"] = { atlas = "_%s-NineSlice-EdgeBottom" },
    ["LeftEdge"] = { atlas = "!%s-NineSlice-EdgeLeft" },
    ["RightEdge"] = { atlas = "!%s-NineSlice-EdgeRight" },
    ["Center"] = { atlas = "%s-NineSlice-Center", x = -8, y = 8, x1 = 8, y1 = -8 }
}
local EDIT_MODE_HIGHLIGHT_KIT = "editmode-actionbar-highlight"
local EDIT_MODE_SELECTED_KIT = "editmode-actionbar-selected"
-- Light help with centering: this close to the screen's vertical center line a frame snaps onto it
-- (Blizzard's Edit Mode magnetism range, EditModeMagnetismManager.magnetismRange, compared in scaled units like Blizzard)
local CENTER_SNAP_RANGE = 8
-- Width of the guide line in pixels (Blizzard's magnetism preview line)
local CENTER_LINE_PIXEL_WIDTH = 1.5

local hasNineSlice = NineSliceUtil ~= nil and NineSliceUtil.ApplyLayout ~= nil

-- Follow Edit Mode's "Snap to Elements" checkbox (snapping stays on if it cannot be read)
local function IsSnapEnabled()
    local manager = EditModeManagerFrame
    if manager and manager.IsSnapEnabled then
        return manager:IsSnapEnabled() == true
    end
    return true
end

-- True for a number the client shows
local function IsReadable(value)
    return not ns.IsSecret(value) and type(value) == "number"
end

-- Effective scale of a region, 1 if the client hides it
local function GetSafeScale(region)
    local scale = region:GetEffectiveScale()
    if not IsReadable(scale) or scale <= 0 then
        return 1
    end
    return scale
end

-- Offset of a frame's center from the screen center, nil if unknown
local function GetCenterOffset(frame)
    local centerX, centerY = frame:GetCenter()
    local parentX, parentY = UIParent:GetCenter()
    -- the moved frames are never scaled, so both centers use the same units
    if not (IsReadable(centerX) and IsReadable(centerY) and IsReadable(parentX) and IsReadable(parentY)) then
        return nil
    end
    return centerX - parentX, centerY - parentY
end

-- True when a frame is close enough to the screen's vertical center line to snap onto it
local function ShouldSnapToCenter(offsetX)
    -- Blizzard multiplies the distance by the UI scale before comparing it with the range
    return offsetX ~= nil and IsSnapEnabled() and math_abs(offsetX) * GetSafeScale(UIParent) <= CENTER_SNAP_RANGE
end

-- Red guide line through the screen center while a drag would snap onto it (like Blizzard's magnetism preview)
local function CreateCenterLine(overlay)
    -- Holder above Blizzard's Edit Mode highlights, like Blizzard's HIGH strata container for its preview lines
    local holder = CreateFrame("Frame", nil, overlay)
    holder:SetFrameStrata("HIGH")
    holder:SetAllPoints(UIParent)
    holder:EnableMouse(false)
    local line = holder:CreateLine(nil, "OVERLAY")
    line:SetColorTexture(1, 0, 0, 1)
    line:SetStartPoint("TOP", UIParent, 0, 0)
    line:SetEndPoint("BOTTOM", UIParent, 0, 0)
    line:Hide()
    return line
end

-- Make a frame movable in Edit Mode; name: the overlay's, title: the label above it. OnMoved(x, y) is called after a
-- drag with the center's offset from the screen center to save (nil for one that is unknown), and has to anchor the
-- frame there. Returns the mover: :SetShown(isShown), :SetRoom(above, below)
function ns.CreateMover(frame, name, title, OnMoved)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:SetDontSavePosition(true)

    local overlay = CreateFrame("Frame", name, frame, "NineSliceCodeTemplate")
    overlay:EnableMouse(true)
    overlay:RegisterForDrag("LeftButton")
    overlay:Hide()

    local label = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("BOTTOM", overlay, "TOP", 0, 6)
    label:SetText(title)
    label:Hide()

    -- Brighter copy of the blue look shown on mouseover, like Blizzard's MouseOverHighlight
    local mouseOver = CreateFrame("Frame", nil, overlay, "NineSliceCodeTemplate")
    mouseOver:SetAllPoints(overlay)
    mouseOver:SetAlpha(0.4)
    mouseOver:Hide()
    if hasNineSlice then
        NineSliceUtil.ApplyLayout(mouseOver, EDIT_MODE_LAYOUT, EDIT_MODE_HIGHLIGHT_KIT)
        mouseOver:SetBlendMode("ADD")
    end

    -- Fallback when Blizzard's nine-slice helper is missing: a plain blue box
    local fallback = nil

    -- Switch between the blue (highlight) and yellow (selected, while dragged) Edit Mode look
    local function SetSelected(selected)
        if hasNineSlice then
            NineSliceUtil.ApplyLayout(overlay, EDIT_MODE_LAYOUT, selected and EDIT_MODE_SELECTED_KIT or EDIT_MODE_HIGHLIGHT_KIT)
            return
        end
        if not fallback then
            fallback = overlay:CreateTexture(nil, "BACKGROUND")
            fallback:SetAllPoints()
        end
        if selected then
            fallback:SetColorTexture(1, 0.82, 0, 0.35)
        else
            fallback:SetColorTexture(0.25, 0.6, 1, 0.35)
        end
    end
    SetSelected(false)

    local centerLine = CreateCenterLine(overlay)
    local isDragging = false

    -- Check the guide line every frame while dragging (the overlay is only shown in Edit Mode)
    overlay:SetScript("OnUpdate", function()
        if not isDragging and not centerLine:IsShown() then
            return
        end
        local show = isDragging and ShouldSnapToCenter((GetCenterOffset(frame)))
        if show and not centerLine:IsShown() then
            -- keep the line crisp at every UI scale
            local thickness = CENTER_LINE_PIXEL_WIDTH
            if PixelUtil and PixelUtil.GetNearestPixelSize then
                thickness = PixelUtil.GetNearestPixelSize(CENTER_LINE_PIXEL_WIDTH, GetSafeScale(centerLine), CENTER_LINE_PIXEL_WIDTH)
            end
            centerLine:SetThickness(thickness)
        end
        centerLine:SetShown(show)
    end)

    -- Yellow while the mouse button is held, like a selected Blizzard frame
    overlay:SetScript("OnMouseDown", function()
        SetSelected(true)
    end)

    overlay:SetScript("OnMouseUp", function()
        if not isDragging then
            SetSelected(false)
        end
    end)

    overlay:SetScript("OnDragStart", function()
        isDragging = true
        SetSelected(true)
        label:Show()
        frame:StartMoving()
    end)

    -- Finish a drag and keep the new position
    local function StopDragging()
        if not isDragging then
            return
        end
        isDragging = false
        frame:StopMovingOrSizing()
        centerLine:Hide()
        SetSelected(false)
        label:SetShown(overlay:IsShown() and overlay:IsMouseOver())
        local offsetX, offsetY = GetCenterOffset(frame)
        OnMoved(ShouldSnapToCenter(offsetX) and 0 or ns.NormalizePosition(offsetX), ns.NormalizePosition(offsetY))
    end

    overlay:SetScript("OnDragStop", StopDragging)

    overlay:SetScript("OnEnter", function()
        mouseOver:Show()
        label:Show()
    end)

    overlay:SetScript("OnLeave", function()
        mouseOver:Hide()
        if not isDragging then
            label:Hide()
        end
    end)

    local mover = {}
    local roomAbove, roomBelow = nil, nil

    -- Show the overlay or not
    function mover:SetShown(isShown)
        if isShown then
            overlay:SetFrameLevel(frame:GetFrameLevel() + 20)
            overlay:Show()
        else
            -- Edit Mode closed or the frame turned off in the middle of a drag (or with the mouse button held)
            StopDragging()
            SetSelected(false)
            mouseOver:Hide()
            label:Hide()
            overlay:Hide()
        end
    end

    -- Let the overlay reach this much higher and lower than the frame, over what moves with it
    function mover:SetRoom(above, below)
        if above ~= roomAbove or below ~= roomBelow then
            roomAbove, roomBelow = above, below
            overlay:ClearAllPoints()
            overlay:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, -below)
            overlay:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, above)
        end
    end
    mover:SetRoom(0, 0)
    return mover
end

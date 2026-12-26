local _, FM = ...

-- The cover of a guided tour step (FRV-1169): while the bubble of ui/Tour.lua explains a part of the marketplace, of the
-- Buying page or of the sniper window, that window is grey but for the part it points at, and stands above every other
-- window (FM.LayerHold, ui/Layers.lua).
--   * the cover takes the mouse and its wheel over the whole window, the bright part included: nothing there is clicked,
--     scrolled or hovered. No key is taken: Esc, the key bindings and the bubble's buttons work, the player is never
--     locked in
--   * no tooltip of any window of ours stays open meanwhile, also not of one beside or behind the bubble: it would lie
--     over the bubble (CloseTips, every frame)
--   * which parts a step covers is its field cover (core/Tour.lua): anchor ids, of the Auction House window only our page's
--     own parts. A step that waits for a click of the player has none
--   * it is placed with the bubble, 5 times a second (FM.TourCover.Follow), so it goes with a window that moves or scales
--   * it goes with the bubble (Hide), at once when the window closes, and by itself a second after a Next that brings no
--     bubble (Wait)

local ipairs = ipairs
local type = type
local math_max = math.max
local math_min = math.min

local Cover = {}
FM.TourCover = Cover

local STRATA = "FULLSCREEN_DIALOG" -- the bubble's; under its outline (level 10) and itself (20)
local LEVEL = 5
local GREY = 0.65         -- how dark the covered part is
local HOLE = 5            -- the bright part reaches this far around the widget, as the outline does
local WAIT = 1            -- between two steps the cover stays at most this long without a bubble

local blockers = {}       -- one frame per covered part, made on first use
local hooked = {}         -- window -> true: its OnHide takes the cover away
local front               -- the window held in front, nil while nothing is covered
local off                 -- the step whose cover is lifted (its second button opened another window)
local token = 0           -- a newer bubble or end cancels the wait

-- What a window of ours answers can be secret: then it is not taken for ours
local function Parent(frame)
    local forbidden = frame.IsForbidden and frame:IsForbidden()
    if FM.IsSecret(forbidden) or forbidden then return nil end
    local parent = frame.GetParent and frame:GetParent()
    if FM.IsSecret(parent) or type(parent) ~= "table" then return nil end
    return parent
end

-- A window of ours: a registered one (ui/Layers.lua) or a page of ours in the Auction House window
local function IsOurs(frame)
    if FM.LayerOurs and FM.LayerOurs(frame) then return true end
    for _, v in ipairs(FM.TableUI and FM.TableUI.views or {}) do
        if v.frame == frame then return true end
    end
    return false
end

-- Whether frame is window or lies in it; without window: in any window of ours
local function Inside(frame, window)
    if FM.IsSecret(frame) or type(frame) ~= "table" then return false end
    for _ = 1, 20 do
        if window and frame == window or not window and IsOurs(frame) then return true end
        frame = Parent(frame)
        if not frame then return false end
    end
    return false
end

local function CreateBlocker()
    local b = CreateFrame("Frame", nil, UIParent)
    b:Hide()
    b:SetFrameStrata(STRATA)
    b:SetFrameLevel(LEVEL)
    b:EnableMouse(true)
    b:EnableMouseWheel(true)
    b:SetScript("OnMouseWheel", function() end) -- guide: none, the wheel does nothing over a covered window
    b.sides = {}
    for i = 1, 4 do
        b.sides[i] = b:CreateTexture(nil, "BACKGROUND")
        b.sides[i]:SetColorTexture(0.04, 0.04, 0.04, GREY)
    end
    return b
end

-- A grey side of a blocker, from its left and bottom edges (nothing without a size)
local function Side(b, i, left, right, bottom, top)
    local t = b.sides[i]
    if right - left <= 0 or top - bottom <= 0 then
        t:Hide()
        return
    end
    t:ClearAllPoints()
    t:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", left, bottom)
    t:SetSize(right - left, top - bottom)
    t:Show()
end

-- A blocker over rect, grey around the bright part (hole; nil or outside it: all grey)
local function PlaceBlocker(b, rect, hole)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", rect.left, rect.top)
    b:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", rect.right, rect.bottom)
    local w, h = rect.right - rect.left, rect.top - rect.bottom
    local left, right, bottom, top = 0, 0, 0, 0
    if hole then
        left, right = math_max(0, hole.left - HOLE - rect.left), math_min(w, hole.right + HOLE - rect.left)
        bottom, top = math_max(0, hole.bottom - HOLE - rect.bottom), math_min(h, hole.top + HOLE - rect.bottom)
    end
    if right <= left or top <= bottom then left, right, bottom, top = 0, 0, 0, 0 end -- all of it is the third side then
    Side(b, 1, 0, left, 0, h)
    Side(b, 2, left, right, 0, bottom)
    Side(b, 3, right, w, 0, h)
    Side(b, 4, left, right, top, h)
    b:Show()
end

-- The tooltip of a window of ours, and the one of a chart, closed
local function CloseTips()
    if GameTooltip and GameTooltip.GetOwner and Inside(GameTooltip:GetOwner()) then GameTooltip:Hide() end
    if FM.ChartTipsHide then FM.ChartTipsHide() end
end

-- Every frame while a window is covered
local watch = CreateFrame("Frame")
watch:Hide()
watch:SetScript("OnUpdate", CloseTips)
Cover.watch = watch -- for the tests

-- What is open as a step starts: our tooltip, a dropdown or context menu
local function Settle()
    CloseTips()
    local manager = Menu and Menu.GetManager and Menu.GetManager()
    if manager and manager.CloseMenus then manager:CloseMenus() end
end

local function ReleaseFocus(window)
    local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    if focus and Inside(focus, window) and focus.ClearFocus then focus:ClearFocus() end
end

function Cover.Hide()
    token = token + 1
    for _, b in ipairs(blockers) do b:Hide() end
    local window = front
    front = nil
    watch:Hide()
    if window then FM.LayerRelease(window) end
end

-- The cover of a view (its fields step and cover) around hole, the rectangle of the part it points at (nil: all grey)
function Cover.Follow(view, hole)
    token = token + 1
    local spec = view.cover
    if off and off ~= view.step then off = nil end
    local window = spec and not off and FM.TourRegion(spec.front) or nil
    -- (nothing is covered in a fight, also not by a bubble that /ffm tour show opens in one)
    if not (window and FM.TourRegionRect(window)) or (InCombatLockdown and InCombatLockdown()) then
        Cover.Hide()
        return
    end
    if front ~= window then
        Cover.Hide()
        if not hooked[window] then
            hooked[window] = true
            window:HookScript("OnHide", function(self) if front == self then Cover.Hide() end end)
        end
        Settle()
        ReleaseFocus(window) -- before the window changes its layer: an input goes back to its own first (FM.AHInput)
        front = window
        FM.LayerHold(window)
        watch:Show()
    end
    ReleaseFocus(window)
    local first
    for i = 1, math_max(#spec, #blockers) do
        local rect = spec[i] and FM.TourRegionRect(FM.TourRegion(spec[i])) or nil
        -- a part that reaches into the first one (the tabs' upper edge under the window) starts at its edge
        if rect and first and rect.bottom < first.bottom then rect.top = math_min(rect.top, first.bottom) end
        first = first or rect
        if rect then
            blockers[i] = blockers[i] or CreateBlocker()
            PlaceBlocker(blockers[i], rect, hole)
        elseif blockers[i] then
            blockers[i]:Hide()
        end
    end
end

-- Between two steps: the cover stays, so the window does not flash and no click slips through, until the next bubble
-- places it, or for a second
function Cover.Wait()
    if not front then return end
    token = token + 1
    local mine = token
    C_Timer.After(WAIT, function()
        if mine == token then Cover.Hide() end
    end)
end

-- The rest of this step without a cover (its second button opened a window that has to be seen)
function Cover.Off(step)
    off = step
    Cover.Hide()
end

-- A step may be covered again: the tour's state changed
function Cover.Reset()
    off = nil
end

-- The window covered now, nil when none (the tests)
function Cover.Window()
    return front
end

-- The blockers on screen (the tests)
function Cover.Blockers()
    local shown = {}
    for _, b in ipairs(blockers) do
        if b:IsShown() then shown[#shown + 1] = b end
    end
    return shown
end

-- Whether frame lies in the window covered now: a key bound to it does nothing and Shift opens no tooltip of it
function FM.TourCovers(frame)
    return front ~= nil and Inside(frame, front)
end

local _, FM = ...

-- Window priority (FRV-219): which layer the Marketplace window and the Sniper window show in, one setting each
-- (settings panel, "Marketplace window priority" / "Sniper window priority"; windowMarket / windowSniper):
--   * Standard (the default for both): the window behaves like the game's own. It sits in their layer (the MEDIUM
--     strata: AuctionHouseFrame is a child of UIParent with toplevel="true" and no strata of its own,
--     Blizzard_AuctionHouseFrame.xml) and is toplevel, so the client brings whichever window you click to the front
--   * Above the game's windows (what the Marketplace window did until 1.59): the HIGH strata, above the game's windows whatever
--     you click
--   * Above all windows (what the Sniper window did until 1.59): the DIALOG strata, the highest one a window of ours
--     takes. Menus (FULLSCREEN_DIALOG, Blizzard_Menu/Menu.lua) and tooltips (TOOLTIP, SharedTooltipTemplate) still
--     show above it
-- Between the two windows the one you clicked last is on top, unless the other one is "Above all windows" and it is
-- not. A window clicked under the other one's layer borrows that layer for as long as it is the one clicked last;
-- a click on another window of the game (a toplevel frame) sends it back to its own layer, behind that window. A
-- click on the world, on a bar, a menu or a tooltip changes nothing.
-- The Marketplace's other windows (the item history, the sticky row tooltips, the filters dialogs, the upgrade buy
-- window) follow the Marketplace window's layer and are raised after it, so they stay above it.
-- One exception (FRV-459): the help page opened from the settings page's Open help is lifted above Blizzard's settings
-- panel (FM.LayerLift) until it closes; so is the Marketplace, with its other windows, when a result of the settings' search
-- opens it (FRV-1354), until the settings close (FM.LayerDrop).
-- Another (FRV-1169): the window a step of the guided tour covers is held above every other window, whatever its
-- priority (FM.LayerHold: the FULLSCREEN strata, right under the tour's bubble), until the step ends.
--
-- The scale and the places of the same windows are here too (FRV-597): "Scale" beside each priority (scaleMarket,
-- scaleSniper) and "Reset window positions"; see The windows' scale and places below.
--
-- Every click is seen through GLOBAL_MOUSE_DOWN and GetMouseFoci (both documented; Blizzard's color picker and
-- damage meter close on the same event). SetFrameStrata, SetToplevel, Raise and Lower are protected for protected
-- frames only; ours are not, and a frame that is protected is left alone in combat anyway.
-- What a frame tells of itself can be a secret value where the frame carries a secret aspect (GetParent: Hierarchy,
-- GetFrameStrata: FrameStrata, IsToplevel: Toplevel, IsShown: Shown, IsProtected: ObjectSecurity, all
-- SecretReturnsForAspect): frames of the game that show secret data. Every such answer is checked before it is
-- looked at, and a frame that answers with a secret is left out (a click on it changes nothing).

local type = type
local ipairs = ipairs
local pairs = pairs
local math_abs = math.abs
local math_max = math.max
local math_min = math.min

local STRATA = { standard = "MEDIUM", vanilla = "HIGH", anything = "DIALOG" }
local HELD = "FULLSCREEN" -- the layer of the window a tour step holds in front, under menus and the bubble
local HEIGHT = { MEDIUM = 1, HIGH = 2, DIALOG = 3, [HELD] = 4 } -- which of the layers is above which
local RANK = FM.WINDOW_PRIORITY -- standard 1, vanilla 2, anything 3 (core/SavedData.lua checks the saved values with it)
local KEY = { market = "windowMarket", sniper = "windowSniper" }
local SCALE_KEY = { market = "scaleMarket", sniper = "scaleSniper" }
local OTHER = { market = "sniper", sniper = "market" }

-- The choices of both settings, in the dropdowns' order
FM.WINDOW_PRIORITIES = {
    { value = "standard", text = "Standard" },
    { value = "vanilla", text = "Above the game's windows" },
    { value = "anything", text = "Above all windows" },
}

local main = {} -- group -> its main window
local group = {} -- frame -> "market" | "sniper"
local placing = {} -- frame -> the function that puts it where it opens (FM.LayerRegister)
local stack = {} -- the Marketplace's other windows, the one raised last at the end
local front -- the group clicked last, nil after a click on another window
local pending = false -- a change that waits for the end of combat (a protected frame)
local lifted = {} -- frame -> true: shown above Blizzard's settings panel until it is hidden (FM.LayerLift)
local held = {} -- frame -> true: held above every other window by the guided tour (FM.LayerHold)

-- An opaque ground for a window in the game's tooltip look (FRV-628): TooltipBackdropTemplate and GameTooltipTemplate
-- are see-through at any backdrop color, the texture of their center (Tooltip-NineSlice-Center, file 4185455) has an
-- alpha of 195 of 255. This solid texture lies under it where the center is (3 px in, under the border's line: the
-- layout's 7 px corners less its 4 px), in the color the center has at full alpha: its grey times
-- TOOLTIP_DEFAULT_BACKGROUND_COLOR. The border and the fading of a whole frame stay as they are
function FM.OpaqueBack(frame)
    if not frame or frame.opaqueBack then return end
    local back = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    back:SetPoint("TOPLEFT", frame, "TOPLEFT", 3, -3)
    back:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -3, 3)
    back:SetColorTexture(0.05, 0.05, 0.11, 1)
    frame.opaqueBack = back
end

-- The saved priority of a group's window
function FM.WindowPriority(which)
    local value = FM.GetSettings()[KEY[which]]
    return RANK[value] and value or "standard"
end

-- FM.IsSecret, looked up at each call
local function IsSecret(value)
    return FM.IsSecret(value)
end

local function Shown(frame)
    if frame == nil then return false end
    local shown = frame:IsShown()
    if IsSecret(shown) then return false end
    return shown and true or false
end

-- The layer a group shows in now: its own, or the other window's while it is the one clicked last and that window
-- is shown above it (never "Above all windows", which only a window of the same setting gets above)
local function Strata(which)
    local own = RANK[FM.WindowPriority(which)]
    local theirs = RANK[FM.WindowPriority(OTHER[which])]
    if front == which and theirs > own and theirs < RANK.anything and Shown(main[OTHER[which]]) then
        return STRATA[FM.WindowPriority(OTHER[which])]
    end
    return STRATA[FM.WindowPriority(which)]
end

-- A frame of ours may be moved between layers: always out of combat, in combat unless it is protected
local function Free(frame)
    if not (InCombatLockdown and InCombatLockdown()) then return true end
    if not frame.IsProtected then return true end
    local protected = frame:IsProtected()
    if IsSecret(protected) then return false end
    return not protected
end

---------------------------------------------------------------- the windows' scale and places (FRV-597)
-- Every place (a saved one, a default, the edges of a window another one opens beside) is in the screen's units, those of
-- UIParent, so a place saved at one scale is the same place at another and the ones saved before the scale are as they
-- were. A frame's own SetPoint offsets and edges are in its scaled units: these functions convert

-- The saved places, all that "Reset window positions" clears
FM.WINDOW_PLACES = { "tablePos", "snipePos", "tableFiltersPos", "tableStickyPos", "priceGraphPos", "helpPos", "watchDialogPos" }

-- A number a frame tells of itself, nil when it is none or a secret
local function Number(value)
    if IsSecret(value) or type(value) ~= "number" then return nil end
    return value
end

local function ScaleOf(frame)
    local scale = frame.GetScale and Number(frame:GetScale()) or 1
    return scale > 0 and scale or 1
end

-- The size of a group's main window, unscaled, and how far its tabs hang under it. The marketplace is made when it first
-- opens, and its other windows (the item history, the help page) can open before it: until then the size it will have
-- (FM.TableSize, ui/table/Tabs.lua; FRV-720). nil while nothing tells it
local function MainSize(which)
    local window = main[which]
    if not window then
        if which == "market" and FM.TableSize then return FM.TableSize() end
        return nil
    end
    local hang = 0
    if window.GetClampRectInsets then
        local _, _, _, bottom = window:GetClampRectInsets()
        hang = math_max(0, -(Number(bottom) or 0))
    end
    return Number(window:GetWidth()), Number(window:GetHeight()), hang
end

-- The scale of a group's windows: its setting, over 100% only as far as its main window (the largest one, with the tabs
-- that hang under the marketplace) still fits the screen, so a window never grows past it
function FM.WindowScale(which)
    local key = SCALE_KEY[which]
    local scale = (FM.SettingClamp(key, FM.GetSettings()[key]) or 100) / 100
    if scale <= 1 then return scale end
    local width, height, hang = MainSize(which)
    local screenW, screenH = Number(UIParent:GetWidth()), Number(UIParent:GetHeight())
    if not (width and height and screenW and screenH) or width <= 0 or height <= 0 then return scale end
    return math_max(1, math_min(scale, screenW / width, screenH / (height + hang)))
end

-- A window at a place of the screen
function FM.WindowPlace(frame, point, relPoint, x, y)
    local scale = ScaleOf(frame)
    frame:ClearAllPoints()
    frame:SetPoint(point, UIParent, relPoint, (x or 0) / scale, (y or 0) / scale)
end

-- Where a window is now, to save: { point, relPoint, x, y }, nil while it has no place
function FM.WindowPoint(frame)
    local point, _, relPoint, x, y = frame:GetPoint()
    if IsSecret(point) or not point or IsSecret(relPoint) then return nil end
    local scale = ScaleOf(frame)
    return { point, relPoint or point, (Number(x) or 0) * scale, (Number(y) or 0) * scale }
end

-- At its saved place, else this far from the middle of the screen
function FM.WindowRestore(frame, saved, x, y)
    if type(saved) == "table" and saved[1] then
        FM.WindowPlace(frame, saved[1], saved[2], saved[3], saved[4])
    else
        FM.WindowPlace(frame, "CENTER", "CENTER", x, y)
    end
end

-- A window's edges on the screen: left, right, top (nil while it has none)
function FM.WindowEdges(frame)
    local left, right, top = Number(frame:GetLeft()), Number(frame:GetRight()), Number(frame:GetTop())
    if not (left and right and top) then return nil end
    local scale = ScaleOf(frame)
    return left * scale, right * scale, top * scale
end

-- A window of this width (unscaled) beside the Marketplace's table, its place 8 px right of it at its top; nil while the
-- table is closed or the screen has no room there
function FM.WindowBeside(frame, width)
    local t = _G.ForeverMarketTable
    if not (t and Shown(t)) then return nil end
    local _, right, top = FM.WindowEdges(t)
    local screenW = Number(UIParent:GetWidth())
    if not (right and top and screenW) or right + 8 + width * ScaleOf(frame) > screenW then return nil end
    return right + 8, top
end

-- A frame to its group's scale, its anchor staying where it is on the screen
function FM.WindowScaleApply(frame, which)
    if not (frame.SetScale and frame.GetScale) then return end
    local scale = FM.WindowScale(which)
    if math_abs(ScaleOf(frame) - scale) < 0.0001 then return end
    if not Free(frame) then
        pending = true
        return
    end
    local at = FM.WindowPoint(frame)
    frame:SetScale(scale)
    if at then FM.WindowPlace(frame, at[1], at[2], at[3], at[4]) end
end

-- Every registered window to its group's scale
function FM.WindowScalesApply()
    for frame, which in pairs(group) do FM.WindowScaleApply(frame, which) end
end

-- "Reset window positions": the saved places go, and every window moves to where a new install opens it, the main ones
-- first (others open beside them)
function FM.WindowPlacesReset()
    local settings = FM.GetSettings()
    for _, key in ipairs(FM.WINDOW_PLACES) do settings[key] = nil end
    local function Back(frame)
        if placing[frame] and Free(frame) then placing[frame](frame) end
    end
    for _, frame in pairs(main) do Back(frame) end
    for _, frame in ipairs(stack) do Back(frame) end
    FM.Print("The windows of Forever Free Market are back at their first places.")
end

-- Every registered window into its group's layer. Returns the frames whose layer fell
local function Apply()
    local fell = {}
    for frame, which in pairs(group) do
        local strata = held[frame] and HELD or (lifted[frame] or lifted[main[which]]) and STRATA.anything or Strata(which)
        local now = frame:GetFrameStrata()
        local known = not IsSecret(now)
        if not known or now ~= strata then
            if Free(frame) then
                frame:SetFrameStrata(strata)
                if known and (HEIGHT[now] or 0) > HEIGHT[strata] then fell[frame] = true end
            else
                pending = true
            end
        end
    end
    return fell
end

-- The Marketplace's other windows above it, in the order they were last raised
local function RaiseStack()
    for _, frame in ipairs(stack) do
        if Shown(frame) and Free(frame) then frame:Raise() end
    end
end

-- A group to the front of its layer: its main window, then (the Marketplace) its other windows
local function Raise(which)
    local frame = main[which]
    if Shown(frame) and Free(frame) then frame:Raise() end
    if which == "market" then RaiseStack() end
end

-- A satellite to the end of the stack: it was raised last
local function ToTop(frame)
    for i, other in ipairs(stack) do
        if other == frame then
            table.remove(stack, i)
            break
        end
    end
    stack[#stack + 1] = frame
end

-- The settings changed, or a window was shown or hidden: every window into its layer and to its scale, the Marketplace's
-- other windows above it
function FM.LayersApply()
    FM.WindowScalesApply()
    Apply()
    RaiseStack()
end

-- A click landed on one of our windows (frame) or, with frame = nil, on another window of the game
function FM.LayerClicked(frame)
    local which = frame and group[frame] or nil
    front = which
    local fell = Apply()
    if which then
        if frame ~= main[which] then ToTop(frame) end
        -- the clicked one in front; a click on a satellite leaves the Marketplace window where it is
        if frame == main[which] then Raise(which) else RaiseStack() end
        return
    end
    -- another window came to the front: a window of ours that gave a borrowed layer back goes behind it, its other
    -- windows first, so that they end above it
    for i = #stack, 1, -1 do
        local satellite = stack[i]
        if fell[satellite] and Free(satellite) then satellite:Lower() end
    end
    for _, window in pairs(main) do
        if fell[window] and Free(window) then window:Lower() end
    end
end

-- A window of ours was shown, or asked for again while it is open (the sticky click on a row whose window is
-- there, Show price history): it is the one you asked for, so it counts as clicked
function FM.LayerShown(frame)
    if not group[frame] then return end
    if frame ~= main[group[frame]] then ToTop(frame) end
    FM.LayerClicked(frame)
end

-- A window of ours was hidden: a layer borrowed from it, or by it, is given back. The Marketplace's other windows
-- are raised only while the Marketplace was the one clicked last: after a click on the Sniper or on another window
-- of the game they keep their place behind it (closing the Marketplace leaves its sticky windows open)
function FM.LayerHidden(frame)
    local which = group[frame]
    if not which then return end
    lifted[frame], held[frame] = nil, nil -- a lift and a hold last until the window closes
    local raise = front == "market"
    if frame == main[which] and front == which then front = nil end
    Apply()
    if raise then RaiseStack() end
end

-- A shown window of ours opened from Blizzard's settings panel (its HIGH strata covers Standard and Above the game's windows,
-- Blizzard_SettingsPanel.xml): the help page from the settings page's About tab (FRV-459). It takes the DIALOG strata,
-- whatever its group's setting, and comes to the front, until it is hidden; then it follows its group's layer again. A main
-- window takes its group's other windows with it, also those opened later
function FM.LayerLift(frame)
    if not (group[frame] and Shown(frame)) then return end
    lifted[frame] = true
    FM.LayerShown(frame)
end

-- A lifted window back in its group's layer while it stays open
function FM.LayerDrop(frame)
    if not lifted[frame] then return end
    lifted[frame] = nil
    Apply()
    if group[frame] == "market" then RaiseStack() end
end

-- Whether a window is lifted now
function FM.LayerLifted(frame)
    return lifted[frame] == true
end

-- A frame of ours that is no registered window (our page in the Auction House window) in the held layer, or back in the
-- one of its parent
local function HoldPart(frame)
    local strata = HELD
    if not held[frame] then
        local parent = frame.GetParent and frame:GetParent()
        strata = type(parent) == "table" and parent.GetFrameStrata and parent:GetFrameStrata() or nil
        if strata == nil or IsSecret(strata) then strata = STRATA.standard end
    end
    if Free(frame) then
        frame:SetFrameStrata(strata)
        return true
    end
    return false
end
local parts = {} -- such a frame -> true while its layer waits for the end of combat

-- The window a step of the guided tour explains (FRV-1169), above every other window whatever its priority and theirs,
-- until FM.LayerRelease or until it closes; then it is in its own layer again. frame: a registered window, or our page in
-- the Auction House window
function FM.LayerHold(frame)
    if held[frame] or not Shown(frame) then return end
    held[frame] = true
    if group[frame] then Apply() elseif not HoldPart(frame) then parts[frame], pending = true, true end
end

function FM.LayerRelease(frame)
    if not held[frame] then return end
    held[frame] = nil
    if group[frame] then
        Apply()
        if group[frame] == "market" then RaiseStack() end -- its other windows above it again
    elseif not HoldPart(frame) then
        parts[frame], pending = true, true
    end
end

-- A frame of ours in one of Blizzard's windows (our pages, buttons and the item tooltips' owner in the Auction House window, the
-- settings page, the recipe line): no window here, but its tooltips are ours (FRV-1169)
local guests = {}
function FM.LayerGuest(frame)
    guests[frame] = true
end

-- Whether frame is one of the windows registered here or such a guest
function FM.LayerOurs(frame)
    return group[frame] ~= nil or guests[frame] == true
end

-- Whether the tour holds a window in front now
function FM.LayerHeld(frame)
    return held[frame] == true
end

-- Register a window: which = "market" or "sniper", isMain = the Marketplace or the Sniper window itself (else one
-- of the Marketplace's other windows), place(frame) = puts it where it opens (its saved place, else its first one). It
-- becomes toplevel, takes its group's layer and scale and follows them from now on
function FM.LayerRegister(frame, which, isMain, place)
    if not (frame and KEY[which]) or group[frame] then return end
    group[frame] = which
    placing[frame] = place
    if isMain then main[which] = frame else stack[#stack + 1] = frame end
    FM.LayoutWindow(frame) -- its texts are looked at by /ffm debug layout (core/FitText.lua)
    frame:SetToplevel(true)
    frame:SetFrameStrata(Strata(which))
    if isMain then FM.WindowScalesApply() else FM.WindowScaleApply(frame, which) end -- a main one's size is the group's limit
    frame:HookScript("OnShow", FM.LayerShown)
    frame:HookScript("OnHide", FM.LayerHidden)
    if Shown(frame) then FM.LayerShown(frame) end
end

-- The window of ours a region belongs to (the region itself or one of its parents), else nil and whether the
-- region belongs to another window of the game: a toplevel frame right under UIParent. A region or a parent that
-- is secret or forbidden tells nothing
local function Owner(region)
    local top
    for _ = 1, 60 do
        if IsSecret(region) or type(region) ~= "table" then
            if IsSecret(region) then return nil, false end
            break
        end
        if region.IsForbidden then
            local forbidden = region:IsForbidden()
            if IsSecret(forbidden) or forbidden then return nil, false end
        end
        if group[region] then return region, false end
        if region == UIParent or region == WorldFrame then break end
        top = region
        local parent
        if region.GetParent then parent = region:GetParent() end
        region = parent
    end
    if not (top and top.GetFrameStrata and top.IsToplevel) then return nil, false end
    -- a menu or a tooltip opened from a window is no window of the game's
    local strata = top:GetFrameStrata()
    if IsSecret(strata) or strata == "FULLSCREEN_DIALOG" or strata == "TOOLTIP" or strata == "FULLSCREEN" then return nil, false end
    local toplevel = top:IsToplevel()
    if IsSecret(toplevel) then return nil, false end
    return nil, toplevel and true or false
end
FM.LayerOwner = Owner -- for the tests

-- A mouse button went down somewhere: on one of our windows, on another window, or on neither. GetMouseFoci lists
-- what is under the cursor; a region that says nothing (the sniper's wheel catcher in the TOOLTIP layer, the world)
-- is passed over for the next one
local function OnMouseDown()
    if not GetMouseFoci then return end
    local foci = GetMouseFoci()
    if IsSecret(foci) or type(foci) ~= "table" then return end
    local frame, window
    for _, region in ipairs(foci) do
        local ours, theirs = Owner(region)
        if ours then
            frame = ours
            break
        end
        window = window or theirs
    end
    if frame then
        FM.LayerClicked(frame)
        -- the client raises a toplevel frame on the same click, before or after this: once more a frame later, so
        -- the Marketplace's other windows end above it either way. Only after a click on one of the Marketplace's
        -- windows: a click on the Sniper brings the Sniper to the front, above those windows too
        if group[frame] == "market" and C_Timer and C_Timer.After then C_Timer.After(0, RaiseStack) end
    elseif window then
        FM.LayerClicked(nil)
    end
end
FM.On("GLOBAL_MOUSE_DOWN", OnMouseDown)

-- The screen changed its size: a scale over 100% fits it again
FM.On("UI_SCALE_CHANGED", FM.LayersApply)
FM.On("DISPLAY_SIZE_CHANGED", FM.LayersApply)

-- A protected frame could not change its layer or scale in combat: after it
FM.On("PLAYER_REGEN_ENABLED", function()
    if not pending then return end
    pending = false
    for frame in pairs(parts) do
        parts[frame] = nil
        HoldPart(frame)
    end
    FM.LayersApply()
end)

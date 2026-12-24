local _, ns = ...

-- The alert for a found object: a text on a rounded background, by default a quarter of the screen above the
-- center (font, size, colors and place come from the settings), and a sound picked from the game's sounds (each
-- can be switched off), then a TomTom waypoint when TomTom is loaded, else the coordinates in the chat (a hover
-- find's waypoint is where you stood: the game only gives your own position then). Only the AddOn's own frames
-- are drawn on; TomTom is called through its public AddWaypoint / IsValidWaypoint / RemoveWaypoint /
-- SetCrazyArrow, and its own arrow switch is only read.
-- Many finds at once (FRV-265): at most three lines show, by priority (Data.lua) and then the newest, with a smaller
-- line under them for the rest; a burst of finds (each less than BURST_GAP after the one before) plays the sound
-- once and prints its chat lines together when it ends, three by priority and one for the rest. The arrow
-- (FRV-264) points to the highest-priority find of your zone whose waypoint TomTom holds, then the nearest, then
-- the newest: chosen again at every alert and when its find ends, never by a waypoint itself.
-- With "Hold alerts until the fight is over" (FRV-591) the text and the sound of an alert found in a fight wait for its
-- end; the waypoint and the chat line do not. The chat line comes without a waypoint, always or never.

local L = ns.L

local ipairs = ipairs
local pairs = pairs
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local pcall = pcall
local string_format = string.format
local string_lower = string.lower
local table_remove = table.remove
local table_sort = table.sort
local tostring = tostring
local type = type
local GetTime = GetTime
local time = time

-- At most this many alerts show at once, the highest priority on top, then the newest; a smaller line under them
-- counts the rest, its text this much of the alerts' size
local MAX_LINES = 3
local MORE_SCALE = 0.75
local MORE_MIN_SIZE = 8
-- Alerts that come less than this many seconds after the one before are one burst: one sound, one set of chat lines
local BURST_GAP = 1.5
local FADE_SECONDS = 1.5
-- Room between a text and the edge of its background, and between two alerts
local PADDING_X = 16
local PADDING_Y = 9
local LINE_GAP = 4
-- A text wraps when it is wider than this, or than the screen less the margin
local MAX_TEXT_WIDTH = 1000
local SCREEN_MARGIN = 80
-- The place of the newest alert when the screen's size is not known yet (a quarter of the default UI height)
local FALLBACK_OFFSET_Y = 192
-- Used when the game's own font cannot be read
local FALLBACK_FONT = "Fonts\\FRIZQT__.TTF"

-- The game's fonts to pick from (the files Blizzard's own font definitions name); ns.FONT_DEFAULT in the settings is the
-- font the client uses for its language
ns.GAME_FONTS = {
    { name = "Friz Quadrata", path = "Fonts\\FRIZQT__.TTF" },
    { name = "Arial Narrow", path = "Fonts\\ARIALN.TTF" },
    { name = "Skurri", path = "Fonts\\skurri.ttf" },
    { name = "Morpheus", path = "Fonts\\MORPHEUS.TTF" },
    { name = "2002", path = "Fonts\\2002.TTF" },
    { name = "2002 Bold", path = "Fonts\\2002B.TTF" }
}

--------------------------------------------------------------------------------
-- Fonts
--------------------------------------------------------------------------------

-- A font path in one spelling (Blizzard's files and LibSharedMedia differ in case and slashes)
local function FontKey(path)
    return string_lower((path:gsub("/", "\\")))
end

-- LibSharedMedia when another AddOn has loaded it (optional, no dependency)
local function SharedMedia()
    if not LibStub then
        return nil
    end
    local ok, media = pcall(LibStub, "LibSharedMedia-3.0", true)
    if ok and type(media) == "table" and type(media.HashTable) == "function" then
        return media
    end
    return nil
end

-- The fonts to pick from: the game's, then LibSharedMedia's that are not among them, A-Z (shared = true)
function ns.FontChoices()
    local choices, seen = {}, {}
    for _, font in ipairs(ns.GAME_FONTS) do
        choices[#choices + 1] = { name = font.name, path = font.path }
        seen[FontKey(font.path)] = true
    end
    local media = SharedMedia()
    local ok, fonts = false, nil
    if media then
        ok, fonts = pcall(media.HashTable, media, "font")
    end
    if not (ok and type(fonts) == "table") then
        return choices
    end
    local shared = {}
    for name, path in pairs(fonts) do
        if type(name) == "string" and type(path) == "string" and path ~= "" and not seen[FontKey(path)] then
            seen[FontKey(path)] = true
            shared[#shared + 1] = { name = name, path = path, shared = true }
        end
    end
    table_sort(shared, function(a, b)
        return string_lower(a.name) < string_lower(b.name)
    end)
    for _, font in ipairs(shared) do
        choices[#choices + 1] = font
    end
    return choices
end

-- The name of a font for the settings: its entry in the list, else its file's name
function ns.FontName(path)
    if path == ns.FONT_DEFAULT then
        return L.FONT_DEFAULT
    end
    for _, font in ipairs(ns.FontChoices()) do
        if FontKey(font.path) == FontKey(path) then
            return font.name
        end
    end
    return path:match("([^\\/]+)$") or path
end

-- The font file and flags the client uses for its large texts (its language's font)
local function DefaultFont()
    if GameFontNormalLarge and GameFontNormalLarge.GetFont then
        local path, _, flags = GameFontNormalLarge:GetFont()
        if type(path) == "string" and path ~= "" then
            return path, type(flags) == "string" and flags or ""
        end
    end
    return FALLBACK_FONT, ""
end

-- Set a font on a text; false when the client cannot load the file (a removed AddOn's LibSharedMedia font)
local function TrySetFont(fontString, path, size, flags)
    if path == ns.FONT_DEFAULT then
        return false
    end
    local ok, success = pcall(fontString.SetFont, fontString, path, size, flags)
    return ok and success == true
end

--------------------------------------------------------------------------------
-- The alert boxes
--------------------------------------------------------------------------------

-- The holder of the alerts: its center is the saved place, the newest alert's box sits on it, older ones below.
-- It is moved only in Move mode (the settings) and never saved by the client (the AddOn saves its place).
local frame = CreateFrame("Frame", "ForeverCampFeaturesAlertFrame", UIParent)
frame:SetSize(200, 40)
frame:SetFrameStrata("HIGH")
frame:SetMovable(true)
frame:SetClampedToScreen(true)
frame:SetDontSavePosition(true)
frame:Hide()

-- Active alerts: { text, at (GetTime), priority, seq }, in the order they show (ns.AlertBefore); the first
-- MAX_LINES show, the rest are counted on the line under them
local messages = {}
-- The number of the last alert (ties of the same moment: the later one is newer)
local seq = 0
-- Move mode: the boxes show a sample and a hint, stay, and can be dragged
local moving = false
local dragging = false

-- The MAX_LINES alert boxes, then the smaller box of the "... and X more" line
local boxes = {}
for index = 1, MAX_LINES + 1 do
    -- the game's tooltip background: rounded corners, tinted with the background color of the settings
    local box = CreateFrame("Frame", nil, frame, "TooltipBackdropTemplate")
    box:SetSize(200, 40)
    box:RegisterForDrag("LeftButton")
    local text = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    text:SetPoint("CENTER")
    text:SetJustifyH("CENTER")
    text:SetJustifyV("MIDDLE")
    text:SetWordWrap(true)
    box.text = text
    if index == 1 then
        box:SetPoint("CENTER", frame, "CENTER")
    else
        box:SetPoint("TOP", boxes[index - 1], "BOTTOM", 0, -LINE_GAP)
    end
    box:Hide()
    boxes[index] = box
end

-- A number of the screen's layout, or nil when the client gives none yet
local function ScreenNumber(value)
    if type(value) ~= "number" or ns.IsSecret(value) or value <= 0 then
        return nil
    end
    return value
end

-- The widest a text may be before it wraps
local function MaxTextWidth()
    local screenWidth = ScreenNumber(UIParent:GetWidth())
    if screenWidth and screenWidth > 2 * SCREEN_MARGIN then
        return math_min(MAX_TEXT_WIDTH, screenWidth - SCREEN_MARGIN)
    end
    return MAX_TEXT_WIDTH
end

-- Put a text into a box and size the box to it, with the padding around
local function FitBox(box, text)
    local fontString = box.text
    fontString:SetText(text)
    local width = math_min(ScreenNumber(fontString:GetUnboundedStringWidth()) or 0, MaxTextWidth())
    -- a little room so the measured line never wraps
    width = math_ceil(width) + 2
    fontString:SetWidth(width)
    local height = math_ceil(ScreenNumber(fontString:GetStringHeight()) or ns.GetDB().alertFontSize)
    box.width = width + 2 * PADDING_X
    box.height = height + 2 * PADDING_Y
    box:SetSize(box.width, box.height)
end

-- The newest alert's offset from the screen center: the saved place, else a quarter of the screen above it
local function AlertOffset()
    local position = ns.AlertPosition()
    if position then
        return position.x, position.y
    end
    local screenHeight = ScreenNumber(UIParent:GetHeight())
    return 0, screenHeight and screenHeight / 4 or FALLBACK_OFFSET_Y
end

-- Anchor the holder at its place (not while it is being dragged)
local function PlaceFrame()
    if dragging then
        return
    end
    local x, y = AlertOffset()
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", x, y)
end

-- A made-up alert for the test and the Move preview: an Iron Oven in the middle of your map
local function SampleEntry()
    local map = ns.PlayerPosition()
    return {
        key = "ironoven",
        map = map or 0,
        x = 0.5,
        y = 0.5,
        time = time(),
        kind = "p",
        source = ns.SOURCE_SHARED
    }
end

local AlertText

-- Draw the alerts above Blizzard's settings window (HIGH, centered, over the default place) while Move runs or
-- the AddOn's settings page is open, so the preview and the Test button's alert show over it; else among the
-- other HIGH alerts of the screen
function ns.UpdateAlertStrata()
    local onTop = moving or (ns.IsSettingsShown ~= nil and ns.IsSettingsShown())
    frame:SetFrameStrata(onTop and "FULLSCREEN_DIALOG" or "HIGH")
end

-- Fill the boxes: in Move mode a sample alert and the hint, else the first MAX_LINES alerts and the line for the
-- rest; the holder takes the top box's size (the area that is dragged and kept on the screen)
local function Layout()
    local texts = {}
    if moving then
        texts[1] = AlertText(SampleEntry())
        texts[2] = L.MOVE_HINT
    else
        for index = 1, math_min(MAX_LINES, #messages) do
            texts[index] = messages[index].text
        end
        texts[MAX_LINES + 1] = ns.MoreText(#messages - MAX_LINES)
    end
    for index, box in ipairs(boxes) do
        local text = texts[index]
        if text then
            FitBox(box, text)
            box:SetAlpha(1)
            box:EnableMouse(moving)
            box:Show()
        else
            box:Hide()
        end
    end
    if texts[1] then
        frame:SetSize(boxes[1].width, boxes[1].height)
        ns.UpdateAlertStrata()
        frame:Show()
    else
        frame:Hide()
    end
end

-- Fade the alerts out and drop the ones that are gone (every frame while they show; the Move preview stays)
local function FadeAlerts()
    if moving then
        return
    end
    local now = GetTime()
    local showSeconds = ns.GetDB().alertSeconds
    local removed = false
    for index = #messages, 1, -1 do
        if now - messages[index].at >= showSeconds + FADE_SECONDS then
            table_remove(messages, index)
            removed = true
        end
    end
    if removed then
        Layout()
    end
    -- the shown alerts fade by their own age, the line for the rest stays until it is gone
    for index = 1, math_min(MAX_LINES, #messages) do
        local age = now - messages[index].at
        local alpha = 1
        if age > showSeconds then
            alpha = 1 - (age - showSeconds) / FADE_SECONDS
        end
        boxes[index]:SetAlpha(alpha)
    end
end

frame:SetScript("OnUpdate", FadeAlerts)

-- Show one line of text on the screen: it takes its place among the active alerts by its priority
local function ShowText(text, priority)
    seq = seq + 1
    messages[#messages + 1] = { text = text, at = GetTime(), priority = priority or ns.LOWEST_PRIORITY, seq = seq }
    table_sort(messages, ns.AlertBefore)
    PlaceFrame()
    Layout()
end

-- Put the settings on the texts and backgrounds: the font (the client's own when the saved file does not load),
-- its size, the text color, the background color and opacity (the border takes the same, so opacity 0 shows no
-- background at all), and the place
function ns.ApplyAlertStyle()
    local db = ns.GetDB()
    local size, color, path = db.alertFontSize, db.alertTextColor, db.alertFont
    local background, opacity = db.alertBackground, db.alertBackgroundOpacity / 100
    local defaultPath, flags = DefaultFont()
    for index, box in ipairs(boxes) do
        local fontString = box.text
        -- the line for the rest is smaller
        local boxSize = index > MAX_LINES and math_max(MORE_MIN_SIZE, math_floor(size * MORE_SCALE + 0.5)) or size
        if not TrySetFont(fontString, path, boxSize, flags) then
            TrySetFont(fontString, defaultPath, boxSize, flags)
        end
        fontString:SetTextColor(color.r, color.g, color.b, 1)
        fontString:SetShadowColor(0, 0, 0, 1)
        fontString:SetShadowOffset(1, -1)
        box:SetBackdropColor(background.r, background.g, background.b, opacity)
        box:SetBackdropBorderColor(background.r, background.g, background.b, opacity)
    end
    PlaceFrame()
    Layout()
end

--------------------------------------------------------------------------------
-- Move mode (the settings' Move button)
--------------------------------------------------------------------------------

-- Keep the dragged place as an offset of the newest alert from the screen center
local function SaveDraggedPosition()
    local centerX, centerY = frame:GetCenter()
    local parentX, parentY = UIParent:GetCenter()
    -- the holder is never scaled, so both centers use the same units
    if ScreenNumber(centerX) and ScreenNumber(centerY) and ScreenNumber(parentX) and ScreenNumber(parentY) then
        ns.SetAlertPosition({ x = centerX - parentX, y = centerY - parentY })
    end
    -- anchor to the screen center again (StartMoving re-anchors to a corner)
    PlaceFrame()
end

-- Start dragging the alerts (any box of the preview)
local function StartDrag()
    if not moving then
        return
    end
    dragging = true
    frame:StartMoving()
end

-- Finish a drag and keep the new place
local function StopDrag()
    if not dragging then
        return
    end
    dragging = false
    frame:StopMovingOrSizing()
    SaveDraggedPosition()
end

for _, box in ipairs(boxes) do
    box:SetScript("OnDragStart", StartDrag)
    box:SetScript("OnDragStop", StopDrag)
    -- a right-click on the preview ends Move, like the Done button
    box:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" and moving then
            ns.SetMoving(false)
        end
    end)
end

-- Start or end Move: the alerts show as a draggable preview above everything until it ends
function ns.SetMoving(on)
    on = on and true or false
    if on == moving then
        return
    end
    if not on then
        StopDrag()
    end
    moving = on
    ns.UpdateAlertStrata()
    PlaceFrame()
    Layout()
    if ns.RefreshSettingsPanel then
        ns.RefreshSettingsPanel()
    end
end

-- The texts on the screen now, top to bottom (the alerts, then the line for the rest): what the tests read
function ns.ShownAlertTexts()
    local texts = {}
    if frame:IsShown() then
        for _, box in ipairs(boxes) do
            if box:IsShown() then
                texts[#texts + 1] = box.text:GetText()
            end
        end
    end
    return texts
end

-- True while Move shows the preview
function ns.IsMoving()
    return moving
end

-- Clear the screen and end Move (the AddOn or its text was switched off)
function ns.HideAlerts()
    for index = #messages, 1, -1 do
        messages[index] = nil
    end
    if moving then
        ns.SetMoving(false)
    else
        Layout()
    end
end

--------------------------------------------------------------------------------
-- Sound
--------------------------------------------------------------------------------

-- The handle of the last preview, stopped by the next one so previews never pile up
local previewHandle

-- Play a sound of SOUNDKIT by its key (the default when the client lacks it); returns its handle
local function PlayKit(key)
    local id = ns.SoundKitID(key) or ns.SoundKitID(ns.DEFAULT_SOUND)
    if not (id and PlaySound) then
        return nil
    end
    local _, handle = PlaySound(id)
    return handle
end

-- Play the alert sound chosen in the settings
local function PlayAlertSound()
    PlayKit(ns.GetDB().alertSoundKit)
end

-- Play a sound once to hear it (the settings); a preview still playing stops first
function ns.PreviewSound(key)
    if previewHandle and StopSound then
        pcall(StopSound, previewHandle)
    end
    previewHandle = PlayKit(key)
end

--------------------------------------------------------------------------------
-- Alerts
--------------------------------------------------------------------------------

-- The alert text of an entry: "Iron Oven at 38.5, 73.6, Ironforge" (in range / in sight near ...), with the
-- distance and the age for a shared one
AlertText = function(entry)
    local object = ns.OBJECT_BY_KEY[entry.key]
    local name = ns.ObjectName(object)
    local place = string_format("%s, %s", ns.FormatCoords(entry.x, entry.y), ns.MapName(entry.map))
    if entry.source == ns.SOURCE_RANGE then
        return string_format(L.ALERT_RANGE, name, place)
    elseif entry.source == ns.SOURCE_HOVER then
        return string_format(L.ALERT_HOVER, name, place)
    end
    local text = string_format(L.ALERT_AT, name, place)
    local distance = ns.DistanceTo(entry)
    if distance then
        text = text .. " · " .. ns.FormatDistance(distance)
    end
    return text .. " · " .. ns.AgeText(entry)
end

-- True when TomTom's waypoint API is there
local function HasTomTom()
    return TomTom ~= nil and type(TomTom.AddWaypoint) == "function"
end
ns.HasTomTom = HasTomTom

-- TomTom's own arrow switch ("Enable floating waypoint arrow"): true or false as the player set it there, nil
-- when TomTom is not loaded or keeps its settings elsewhere. With it off TomTom shows no arrow, whatever a
-- waypoint asks for
function ns.TomTomArrowEnabled()
    if not HasTomTom() then
        return nil
    end
    local profile = TomTom.profile
    if type(profile) ~= "table" and type(TomTom.db) == "table" then
        profile = TomTom.db.profile
    end
    local arrow = type(profile) == "table" and profile.arrow
    if type(arrow) == "table" and type(arrow.enable) == "boolean" then
        return arrow.enable
    end
    return nil
end

-- Waypoint per entry: { uid (TomTom's own handle), map, x, y, title (as it was set) }; gone after a /reload like the
-- waypoint itself (RestoreWaypoints sets them again)
local waypoints = {}
-- The last time a waypoint was asked for: { at, name, result } (/fcf debug)
local lastWaypoint
-- The find the AddOn last put on TomTom's arrow, and true when its waypoint went (removed, expired) so the next
-- check picks the next one
local arrowEntry
local arrowLost = false
-- The finds whose waypoint you came to, within TomTom's arrival distance: entry -> true. TomTom keeps a waypoint
-- that was set while you stood inside its clear distance, and every find in range, by the soft target, by hover or
-- by a nameplate is set right where you stand, so the AddOn tells "reached" itself: a reached find never takes the
-- arrow, and the arrow on one moves to the next
local reached = {}
-- The finds that alerted from just over a zone's border: entry -> that zone, where they count for the arrow too
local overBorder = {}
-- The finds whose waypoint the settings took away while TomTom held it (the AddOn or the feature switched off): entry ->
-- { waypoint, reached, overBorder } as it was, so it comes back when the find shows again. A find the settings hid at a
-- login or /reload has an empty record: nothing of its waypoint is known any more (RestoreWaypoints)
local putAway = {}

-- Keep what the last waypoint request came to
local function NoteWaypoint(entry, result)
    lastWaypoint = { at = GetTime(), name = ns.ObjectName(ns.OBJECT_BY_KEY[entry.key]), result = result }
end

-- True while TomTom still holds a waypoint (it removes one itself when you arrive at it, and the player can)
local function IsHeld(uid)
    if type(TomTom.IsValidWaypoint) ~= "function" then
        return true
    end
    local ok, valid = pcall(TomTom.IsValidWaypoint, TomTom, uid)
    return ok and valid == true
end

-- Remove an entry's waypoint (it expired, the settings hide it, or it is set again in another place)
function ns.RemoveWaypoint(entry)
    local waypoint = waypoints[entry]
    waypoints[entry] = nil
    putAway[entry] = nil
    reached[entry] = nil
    overBorder[entry] = nil
    if entry == arrowEntry then
        arrowEntry = nil
        arrowLost = true
    end
    if waypoint and TomTom and type(TomTom.RemoveWaypoint) == "function" then
        pcall(TomTom.RemoveWaypoint, TomTom, waypoint.uid)
    end
end

-- The title of an entry's waypoint: the object's name; a hover find's says that it marks where you stood, not
-- where the object is
local function WaypointTitle(entry)
    local name = ns.ObjectName(ns.OBJECT_BY_KEY[entry.key])
    if entry.source == ns.SOURCE_HOVER then
        return string_format(L.WAYPOINT_HOVER, name)
    end
    return name
end

-- True when a waypoint is still what its entry asks for (a hover find later found in range has its exact place
-- and its plain name)
local function IsCurrent(waypoint, entry)
    return waypoint.map == entry.map and waypoint.x == entry.x and waypoint.y == entry.y
        and waypoint.title == WaypointTitle(entry)
end

-- TomTom's profile table (TomTom.profile, else its database's), or nil
local function TomTomProfile()
    local profile = TomTom.profile
    if type(profile) ~= "table" and type(TomTom.db) == "table" then
        profile = TomTom.db.profile
    end
    return type(profile) == "table" and profile or nil
end

-- True when the AddOn may point TomTom's arrow: TomTom has the call, and both options are on
local function MayPointArrow()
    local db = ns.GetDB()
    return db.waypoint and db.waypointArrow and HasTomTom() and type(TomTom.SetCrazyArrow) == "function"
end

-- TomTom's arrival distance in yards (its arrow shows "arrived" inside it): its setting, else its default of 15
local function ArrivalDistance()
    local profile = TomTomProfile()
    local arrival = profile and type(profile.arrow) == "table" and profile.arrow.arrival
    return type(arrival) == "number" and arrival > 0 and arrival or 15
end

-- Mark the finds of your zone, and those just over its border that count for it, whose waypoint you are at now as
-- reached
local function MarkReached()
    local map, x, y = ns.PlayerPosition()
    if not x then
        return
    end
    local width, height = ns.MapSize(map)
    local limit = ArrivalDistance()
    for entry, waypoint in pairs(waypoints) do
        if not reached[entry] and (entry.map == map or overBorder[entry] == map) then
            local distance
            if waypoint.map == map then
                distance = ns.Distance(x, y, waypoint.x, waypoint.y, width, height)
            else
                distance = ns.WorldDistance(waypoint, { map = map, x = x, y = y }, ns.WorldPosition)
            end
            if distance and distance <= limit then
                reached[entry] = true
            end
        end
    end
end

-- Put an entry's waypoint on TomTom's arrow (with TomTom's own arrival distance, as its AddWaypoint does: TomTom
-- compares the distance with it every frame, so it is never nil)
local function PointArrow(entry)
    local waypoint = waypoints[entry]
    if not waypoint then
        return
    end
    local ok = pcall(TomTom.SetCrazyArrow, TomTom, waypoint.uid, ArrivalDistance(), waypoint.title)
    if ok then
        arrowEntry = entry
        arrowLost = false
    end
end

-- Point the arrow at the best find of your zone whose waypoint TomTom holds and you have not reached yet: the
-- highest priority, then the nearest, then the newest (ns.PickArrowTarget). A lower one never takes it from a higher
-- one; the arrow is set only when the best one changed, so a target the player picked in TomTom stays until a
-- better find comes. alerted, when given, is the find that alerts now: just over
-- your zone's border it counts as your zone's from then on
function ns.UpdateArrow(alerted)
    if not MayPointArrow() then
        return
    end
    local zone = ns.CurrentZone()
    if alerted and alerted.map ~= zone then
        overBorder[alerted] = zone
    end
    MarkReached()
    local candidates = {}
    for entry, waypoint in pairs(waypoints) do
        if (entry.map == zone or overBorder[entry] == zone) and not reached[entry] and ns.IsEntryShown(entry)
            and IsHeld(waypoint.uid) then
            candidates[#candidates + 1] = { entry = entry, priority = ns.PriorityOf(entry.key, ns.OBJECT_BY_KEY),
                distance = ns.DistanceTo(entry) }
        end
    end
    local best = ns.PickArrowTarget(candidates)
    if best and best.entry ~= arrowEntry then
        PointArrow(best.entry)
    end
end

-- At every check: when the arrow's find is reached (you came within TomTom's arrival distance of it), gone
-- (TomTom removed its waypoint on arrival, the player removed it) or expired, the arrow moves to the next one by
-- the same rule
function ns.CheckArrow()
    if arrowEntry and MayPointArrow() then
        MarkReached()
    end
    if arrowEntry and (reached[arrowEntry]
        or not (waypoints[arrowEntry] and HasTomTom() and IsHeld(waypoints[arrowEntry].uid))) then
        arrowEntry = nil
        arrowLost = true
    end
    if arrowLost then
        arrowLost = false
        ns.UpdateArrow()
    end
end

-- Make sure an entry has its TomTom waypoint, set as /way does; true when TomTom holds one for it afterwards.
-- The one set before counts while TomTom still has it; one TomTom removed, or one whose entry got its exact
-- place since, is set again. A waypoint never takes TomTom's arrow by itself (ns.UpdateArrow picks the arrow's
-- find); one that was on the arrow and is set again in its new place keeps it
local function EnsureWaypoint(entry)
    if not HasTomTom() then
        return false
    end
    putAway[entry] = nil
    local waypoint = waypoints[entry]
    local hadArrow = entry == arrowEntry
    if waypoint then
        if IsCurrent(waypoint, entry) and IsHeld(waypoint.uid) then
            NoteWaypoint(entry, L.DEBUG_WAYPOINT_KEPT)
            return true
        end
        ns.RemoveWaypoint(entry)
    end
    local title = WaypointTitle(entry)
    local ok, uid = pcall(TomTom.AddWaypoint, TomTom, entry.map, entry.x, entry.y, {
        title = title,
        persistent = false,
        minimap = true,
        world = true,
        crazy = false,
        from = ns.ADDON_NAME
    })
    if ok and type(uid) == "table" then
        waypoints[entry] = { uid = uid, map = entry.map, x = entry.x, y = entry.y, title = title }
        NoteWaypoint(entry, L.DEBUG_WAYPOINT_SET)
        if hadArrow and MayPointArrow() then
            PointArrow(entry)
        end
        return true
    end
    NoteWaypoint(entry, ok and L.DEBUG_WAYPOINT_REFUSED or string_format(L.DEBUG_WAYPOINT_ERROR, tostring(uid)))
    return false
end

-- An entry got its exact place (a hover find later found in range, which does not alert again): its waypoint
-- moves there. One that TomTom or the player removed meanwhile comes back only with an alert
function ns.MoveWaypoint(entry)
    local waypoint = waypoints[entry]
    if not waypoint or IsCurrent(waypoint, entry) then
        return
    end
    if not (HasTomTom() and IsHeld(waypoint.uid)) then
        waypoints[entry] = nil
    elseif ns.GetDB().waypoint then
        EnsureWaypoint(entry)
    end
end

-- After a login or /reload: TomTom has dropped the waypoints (they are never saved there), so the objects that
-- alerted before and are still known get theirs again, without an alert and without taking the arrow. Your own
-- placement that never alerted had none. One the settings hide (not isShown(entry)) gets its waypoint when it is
-- switched on again (UpdateWaypoints)
function ns.RestoreWaypoints(entries, isShown)
    if not (ns.GetDB().waypoint and HasTomTom()) then
        return
    end
    for _, entry in ipairs(entries) do
        if entry.alerted and not entry.placedByYou and not waypoints[entry] then
            if isShown(entry) then
                EnsureWaypoint(entry)
            else
                putAway[entry] = {}
            end
        end
    end
end

-- After the settings changed what shows: a find they hide now (not isShown(entry)) loses its waypoint, and one hidden
-- that way gets it back once mayReturn(entry) allows it, unless TomTom or the player had removed it before. The next
-- check picks the arrow's find again
function ns.UpdateWaypoints(isShown, mayReturn)
    for entry, waypoint in pairs(waypoints) do
        if not isShown(entry) then
            local away
            if HasTomTom() and IsHeld(waypoint.uid) then
                away = { waypoint = waypoint, reached = reached[entry], overBorder = overBorder[entry] }
            end
            ns.RemoveWaypoint(entry)
            putAway[entry] = away
        end
    end
    if not ns.GetDB().waypoint then
        return
    end
    for entry, away in pairs(putAway) do
        if mayReturn(entry) and EnsureWaypoint(entry) then
            -- a find you had been to stays reached, unless it has another place now
            reached[entry] = away.waypoint and IsCurrent(away.waypoint, entry) and away.reached or nil
            overBorder[entry] = away.overBorder
            arrowLost = true
        end
    end
end

-- Debug lines of the waypoints: is TomTom there, the two options, TomTom's own arrow switch, the waypoints the
-- AddOn set and how many of them TomTom still holds, and what the last request came to
function ns.DebugWaypointLines()
    local db = ns.GetDB()
    local function OnOff(value)
        return value and L.ON or L.OFF
    end
    local arrow = ns.TomTomArrowEnabled()
    local set, held = 0, 0
    for _, waypoint in pairs(waypoints) do
        set = set + 1
        if HasTomTom() and IsHeld(waypoint.uid) then
            held = held + 1
        end
    end
    local lines = {}
    lines[#lines + 1] = string_format(L.DEBUG_TOMTOM, HasTomTom() and L.DEBUG_LOADED or L.DEBUG_NOT_LOADED,
        OnOff(db.waypoint), OnOff(db.waypointArrow), arrow == nil and L.DEBUG_UNKNOWN or OnOff(arrow))
    lines[#lines + 1] = string_format(L.DEBUG_WAYPOINTS_HELD, set, held)
    local target = L.DEBUG_ARROW_NONE
    if arrowEntry then
        target = string_format(L.DEBUG_ARROW_TARGET, ns.ObjectName(ns.OBJECT_BY_KEY[arrowEntry.key]),
            ns.PriorityOf(arrowEntry.key, ns.OBJECT_BY_KEY))
    end
    lines[#lines + 1] = string_format(L.DEBUG_ARROW, target)
    if lastWaypoint then
        lines[#lines + 1] = string_format(L.DEBUG_WAYPOINT_LAST, ns.FormatAge(GetTime() - lastWaypoint.at),
            lastWaypoint.name, lastWaypoint.result)
    else
        lines[#lines + 1] = L.DEBUG_WAYPOINT_NONE
    end
    return lines
end

-- The burst of alerts going on: how many alerts it had, and its chat lines ({ text, priority, at, seq }) waiting for its
-- end
local burst = { count = 0, chat = {} }
-- The time of the last alert on the screen (GetTime): the ones less than BURST_GAP after it make no sound
local lastPop

-- The burst is over (BURST_GAP after its last alert): its chat lines, three by priority and one for the rest.
-- Each alert asks for this with its number; only the last one's call finds no newer alert and prints
local function EndBurst(count)
    if count ~= burst.count or #burst.chat == 0 then
        return
    end
    for _, line in ipairs(ns.BurstLines(burst.chat, MAX_LINES)) do
        ns.Print(line)
    end
    burst.chat = {}
end

-- The part of an alert that takes your attention: the text (in its place by priority) and the sound with the first one of
-- a burst
local function PopAlert(entry)
    local db = ns.GetDB()
    local now = GetTime()
    local isFirst = lastPop == nil or now - lastPop >= BURST_GAP
    lastPop = now
    if db.alertText then
        ShowText(AlertText(entry), ns.PriorityOf(entry.key, ns.OBJECT_BY_KEY))
    end
    if db.alertSound and isFirst then
        PlayAlertSound()
    end
end

-- True while "Hold alerts until the fight is over" keeps texts and sounds back
local function IsHolding()
    return ns.GetDB().holdAlerts and InCombatLockdown()
end

-- At every check: the fight is over (or the option was switched off), so the alerts it held show now, those still valid
-- (mayAlert(entry); an expired one has left entries or is finished)
function ns.ReleaseHeld(entries, mayAlert)
    if IsHolding() then
        return
    end
    for _, entry in ipairs(entries) do
        if entry.held then
            entry.held = nil
            if mayAlert(entry) then
                PopAlert(entry)
            end
        end
    end
end

-- True when an alert prints its chat line, by the settings' "Chat line"
local function WantsChatLine(hasWaypoint)
    local choice = ns.GetDB().chatLine
    return choice == ns.CHAT_ALWAYS or (choice ~= ns.CHAT_NEVER and not hasWaypoint)
end

-- Alert one entry: text and sound, held back during a fight when the settings say so (kept with the entry, so a /reload
-- in the fight does not lose it), then its waypoint and the arrow, and the coordinates in the chat (at the burst's end)
-- as WantsChatLine says: by default when the waypoint option is off, TomTom is not loaded or did not take it
function ns.ShowAlert(entry)
    local now = GetTime()
    burst.count = burst.count + 1
    ns.NoteAlert(entry)
    if IsHolding() then
        entry.held = true
    else
        PopAlert(entry)
    end
    local hasWaypoint = ns.GetDB().waypoint and EnsureWaypoint(entry)
    if hasWaypoint then
        ns.UpdateArrow(entry)
    end
    if WantsChatLine(hasWaypoint) then
        seq = seq + 1
        burst.chat[#burst.chat + 1] = { text = AlertText(entry), priority = ns.PriorityOf(entry.key, ns.OBJECT_BY_KEY),
            at = now, seq = seq }
    end
    if #burst.chat > 0 then
        local count = burst.count
        C_Timer.After(BURST_GAP, function()
            EndBurst(count)
        end)
    end
end

-- A sample alert (/fcf test, the settings' Test button), shown as a real one would be with the current settings: the text
-- (when it is off, the chat says so), the sound and the chat line; it sets no waypoint
function ns.ShowTestAlert()
    -- the preview of Move would hide it
    ns.SetMoving(false)
    local db = ns.GetDB()
    local text = AlertText(SampleEntry()) .. " " .. L.TEST_SUFFIX
    if db.alertText then
        ShowText(text, ns.PriorityOf("ironoven", ns.OBJECT_BY_KEY))
    else
        ns.Print(string_format(L.TEST_TEXT_OFF, L.OPTION_ALERT_TEXT))
    end
    if db.alertSound then
        PlayAlertSound()
    end
    if WantsChatLine(db.waypoint and HasTomTom()) then
        ns.Print(text)
    end
end

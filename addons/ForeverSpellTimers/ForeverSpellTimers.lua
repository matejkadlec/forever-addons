local addonName, ns = ...

-- The bars, Edit Mode, the events and the game's answers; what runs is decided in Core.lua, what is tracked is listed
-- in Spells.lua

-- Cache frequently used functions
local print = print
local select = select
local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tonumber = tonumber
local tostring = tostring
local math_abs = math.abs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local string_lower = string.lower
local strsplit = strsplit
local strtrim = strtrim
local table_concat = table.concat
local table_sort = table.sort
local CreateFrame = CreateFrame
local GetTime = GetTime
local UnitClass = UnitClass

-- Define color codes
local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000"
}

local ADDON_PREFIX = "FST"
local ADDON_FULL_NAME = "ForeverSpellTimers"
local SLASH_COMMAND = "/fst"

-- Bar look
local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"
local SOLID_TEXTURE = "Interface\\Buttons\\WHITE8X8"
local BAR_FONT = "Fonts\\ARIALN.TTF"
local FALLBACK_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local BAR_SPACING = 2
-- Bars lower than this are too small for text
local MIN_TEXT_HEIGHT = 10

-- The player's own buffs: a tracked buff is always cast by the player
local AURA_FILTER = "HELPFUL|PLAYER"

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
-- Light help with centering: this close to the screen's vertical center line the bars snap onto it
-- (Blizzard's Edit Mode magnetism range, EditModeMagnetismManager.magnetismRange, compared in scaled units like Blizzard)
local CENTER_SNAP_RANGE = 8
-- Width of the guide line in pixels (Blizzard's magnetism preview line)
local CENTER_LINE_PIXEL_WIDTH = 1.5

local DEFAULTS = ns.DEFAULTS
local LIMITS = ns.LIMITS
local NormalizeNumber = ns.NormalizeNumber
local NormalizePosition = ns.NormalizePosition

-- Shared with SettingsPanel.lua
ns.ADDON_PREFIX = ADDON_PREFIX

-- Format general messages with prefix and optional value
local function FormatMessage(prefix, msg, value)
    if type(prefix) ~= "string" or type(msg) ~= "string" then return "" end
    local formattedPrefix = string_format("%s[%s]", COLOR.ORANGE, prefix)
    if value then
        return string_format("%s %s%s %s%s|r",
            formattedPrefix, COLOR.YELLOW, msg, COLOR.ORANGE, value)
    end
    return string_format("%s %s%s|r", formattedPrefix, COLOR.YELLOW, msg)
end

-- Format error messages with colored prefix and red body
local function FormatErrorMessage(prefix, msg)
    if type(prefix) ~= "string" or type(msg) ~= "string" then return "" end
    return string_format("%s[%s] %sFailed to %s|r",
        COLOR.ORANGE, prefix, COLOR.RED, msg)
end

ns.FormatMessage = FormatMessage
ns.FormatErrorMessage = FormatErrorMessage

-- True if the client hides this value from addons (WoW: Forever secret values)
local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end
ns.IsSecret = IsSecret

-- Read the AddOn version from the .toc file
local function GetVersion()
    local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return (getMetadata and getMetadata(addonName, "Version")) or "?"
end
ns.GetVersion = GetVersion

--------------------------------------------------------------------------------
-- Saved settings
--------------------------------------------------------------------------------

local settingsReady = false

-- Return the checked saved settings
local function GetDB()
    if not settingsReady or type(ForeverSpellTimersSettings) ~= "table" then
        ForeverSpellTimersSettings = ns.CleanSettings(ForeverSpellTimersSettings, ns.SPELLS)
    end
    return ForeverSpellTimersSettings
end
ns.GetDB = GetDB

-- Clamp a color channel to 0..1, nil if it is not a number
local function ClampChannel(value)
    value = tonumber(value)
    if not value or value ~= value then
        return nil
    end
    return value < 0 and 0 or value > 1 and 1 or value
end

--------------------------------------------------------------------------------
-- Spell names and icons
--------------------------------------------------------------------------------

local spellNames = {}
local spellIcons = {}

-- Name of a spell in the client's language, nil if the client does not tell
local function GetSpellName(spellID)
    if not spellNames[spellID] then
        local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID)
        if not IsSecret(name) and type(name) == "string" and name ~= "" then
            spellNames[spellID] = name
        end
    end
    return spellNames[spellID]
end
ns.GetSpellName = GetSpellName

-- Icon of a spell, the icon of the entry's first spell if the client does not tell
local function GetSpellIcon(spellID, entry)
    for _, id in ipairs({ spellID, entry.spellIDs[1] }) do
        if not spellIcons[id] then
            local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
            if not IsSecret(icon) and icon then
                spellIcons[id] = icon
            end
        end
        if spellIcons[id] then
            return spellIcons[id]
        end
    end
    return FALLBACK_ICON
end
ns.GetSpellIcon = GetSpellIcon

-- Text on the bar of a spell
local function GetBarLabel(spellID, entry)
    return entry.label or GetSpellName(spellID) or entry.name
end

--------------------------------------------------------------------------------
-- Bars
--------------------------------------------------------------------------------

local FST = CreateFrame("Frame", "ForeverSpellTimersEventFrame")

-- Holder of the bars, moved in Edit Mode
local container = CreateFrame("Frame", "ForeverSpellTimersFrame", UIParent)
container:SetFrameStrata("MEDIUM")
container:SetMovable(true)
container:SetClampedToScreen(true)
container:SetDontSavePosition(true)
container:Hide()
ns.container = container

local bars = {}
local state = ns.NewState() -- the tracked spells and the running timers (Core.lua)
ns.state = state
local classSpells = {} -- the registry's entries of the player's class
ns.classSpells = classSpells
local active = false
local editModeActive = false -- between the EditMode.Enter and EditMode.Exit callbacks
local editModeShown = false -- Edit Mode open and not hidden for a moment (Quick Keybind mode, ...)

-- For /fst debug
local lastTrackedCast = nil
local hiddenCastCount = 0
local duplicateCastCount = 0
local seenSpells = {} -- spell ID -> number of counted casts (shows the IDs of every rank)
local seenDuplicateSpells = {} -- spell IDs of ignored duplicate events
local lastAuraRead = nil -- { time, problem } or { time, count, hidden, tracked }

-- Create one bar: dark bordered box with the spell icon, a status bar and two texts
local function CreateBar(index)
    local bar = CreateFrame("Frame", "ForeverSpellTimersBar" .. index, container, "BackdropTemplate")
    bar:SetBackdrop({ bgFile = SOLID_TEXTURE, edgeFile = SOLID_TEXTURE, edgeSize = 1 })
    bar:SetBackdropColor(0, 0, 0, 0.6)
    bar:SetBackdropBorderColor(0, 0, 0, 1)

    local icon = bar:CreateTexture(nil, "ARTWORK")
    -- cut off the icon border like Blizzard's cast bar icons
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    bar.icon = icon

    local status = CreateFrame("StatusBar", nil, bar)
    status:SetStatusBarTexture(BAR_TEXTURE)
    status:SetMinMaxValues(0, 1)
    status:SetValue(1)
    bar.status = status

    local timeText = status:CreateFontString(nil, "OVERLAY")
    timeText:SetFont(BAR_FONT, 10, "OUTLINE")
    timeText:SetPoint("RIGHT", status, "RIGHT", -3, 0)
    timeText:SetJustifyH("RIGHT")
    bar.timeText = timeText

    -- the label ends where the time starts, so the two texts never overlap
    local label = status:CreateFontString(nil, "OVERLAY")
    label:SetFont(BAR_FONT, 10, "OUTLINE")
    label:SetPoint("LEFT", status, "LEFT", 3, 0)
    label:SetPoint("RIGHT", timeText, "LEFT", -3, 0)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    bar.label = label

    bar:Hide()
    return bar
end

-- Apply size, position and icon settings to the bars, as many as the tracked spells can need
local function ApplyLayout()
    local db = GetDB()
    local width, height = db.width, db.height
    local inner = height - 2
    -- the font fits inside the bar, the texts only show where they have room
    local fontSize = math_max(8, math_min(18, math_floor(height * 0.8 + 0.5), inner))
    local statusWidth = width - (db.showIcon and (inner + 2) or 1) - 1
    local showTime = height >= MIN_TEXT_HEIGHT and statusWidth >= fontSize * 2 + 6
    local showLabel = showTime and statusWidth >= fontSize * 5 + 6

    local count = ns.CountBars(state)
    for index = #bars + 1, count do
        bars[index] = CreateBar(index)
    end
    local places = math_max(1, count)
    container:SetSize(width, height * places + BAR_SPACING * (places - 1))
    container:ClearAllPoints()
    container:SetPoint("CENTER", UIParent, "CENTER", db.x, db.y)

    for index, bar in ipairs(bars) do
        bar:SetSize(width, height)
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", container, "TOPLEFT", 0, -(index - 1) * (height + BAR_SPACING))

        -- the icon fills the left square inside the border, the bar the rest
        bar.icon:SetSize(inner, inner)
        bar.icon:ClearAllPoints()
        bar.icon:SetPoint("TOPLEFT", bar, "TOPLEFT", 1, -1)
        bar.icon:SetShown(db.showIcon)
        bar.status:ClearAllPoints()
        bar.status:SetPoint("TOPLEFT", bar, "TOPLEFT", db.showIcon and (inner + 2) or 1, -1)
        bar.status:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -1, 1)

        bar.label:SetFont(BAR_FONT, fontSize, "OUTLINE")
        bar.timeText:SetFont(BAR_FONT, fontSize, "OUTLINE")
        bar.label:SetShown(showLabel)
        bar.timeText:SetShown(showTime)
    end
    ns.LayoutSealHelper()
end

-- Show one bar: { entry, spellID, remaining, duration }
local function ShowBar(bar, info)
    if bar.spellID ~= info.spellID then
        bar.spellID = info.spellID
        bar.icon:SetTexture(GetSpellIcon(info.spellID, info.entry))
        bar.label:SetText(GetBarLabel(info.spellID, info.entry))
    end
    local color = GetDB().spells[info.entry.key].color
    if bar.color ~= color then
        -- every change of a color saves a new table
        bar.color = color
        bar.status:SetStatusBarColor(color.r, color.g, color.b)
    end
    -- the bar drains like a channeled spell
    bar.status:SetValue(info.remaining / info.duration)
    bar.timeText:SetFormattedText("%.1f", info.remaining)
    bar:Show()
end

-- Drop finished timers and refresh the bars (sample bars while in Edit Mode)
local function UpdateBars()
    if not active then
        container:Hide()
        ns.UpdateSealHelper()
        return
    end

    local now = GetTime()
    ns.DropFinished(state, now)
    local list = ns.ListBars(state, now, editModeShown)
    for index, bar in ipairs(bars) do
        if list[index] then
            ShowBar(bar, list[index])
        else
            bar:Hide()
        end
    end
    -- in Edit Mode also without a bar: the texts of the Unsealed Wrath helper stand above its place
    container:SetShown(#list > 0 or editModeShown)
    ns.UpdateSealHelper()
end

-- Smooth countdown while a bar is shown (OnUpdate only runs on shown frames)
container:SetScript("OnUpdate", function()
    UpdateBars()
end)

--------------------------------------------------------------------------------
-- Edit Mode: drag the bars with Blizzard's highlight around them
--------------------------------------------------------------------------------

local overlay = CreateFrame("Frame", "ForeverSpellTimersEditModeOverlay", container, "NineSliceCodeTemplate")
overlay:SetAllPoints(container)
overlay:EnableMouse(true)
overlay:RegisterForDrag("LeftButton")
overlay:Hide()

local overlayLabel = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
overlayLabel:SetPoint("BOTTOM", overlay, "TOP", 0, 6)
overlayLabel:SetText("Spell Timers")
overlayLabel:Hide()

local hasNineSlice = NineSliceUtil ~= nil and NineSliceUtil.ApplyLayout ~= nil

-- Brighter copy of the blue look shown on mouseover, like Blizzard's MouseOverHighlight
local mouseOverHighlight = CreateFrame("Frame", nil, overlay, "NineSliceCodeTemplate")
mouseOverHighlight:SetAllPoints(overlay)
mouseOverHighlight:SetAlpha(0.4)
mouseOverHighlight:Hide()
if hasNineSlice then
    NineSliceUtil.ApplyLayout(mouseOverHighlight, EDIT_MODE_LAYOUT, EDIT_MODE_HIGHLIGHT_KIT)
    mouseOverHighlight:SetBlendMode("ADD")
end

-- Fallback when Blizzard's nine-slice helper is missing: a plain blue box
local overlayFallback = nil

-- Switch the overlay between the blue (highlight) and yellow (selected, while dragged) Edit Mode look
local function SetOverlaySelected(selected)
    local kit = selected and EDIT_MODE_SELECTED_KIT or EDIT_MODE_HIGHLIGHT_KIT
    if hasNineSlice then
        NineSliceUtil.ApplyLayout(overlay, EDIT_MODE_LAYOUT, kit)
        return
    end
    if not overlayFallback then
        overlayFallback = overlay:CreateTexture(nil, "BACKGROUND")
        overlayFallback:SetAllPoints()
    end
    if selected then
        overlayFallback:SetColorTexture(1, 0.82, 0, 0.35)
    else
        overlayFallback:SetColorTexture(0.25, 0.6, 1, 0.35)
    end
end
SetOverlaySelected(false)

-- Offset of the bars' center from the screen center, nil if unknown
local function GetCenterOffset()
    local centerX, centerY = container:GetCenter()
    local parentX, parentY = UIParent:GetCenter()
    -- the container is never scaled, so both centers use the same units
    if type(centerX) ~= "number" or type(centerY) ~= "number" or type(parentX) ~= "number" or type(parentY) ~= "number"
        or IsSecret(centerX) or IsSecret(centerY) or IsSecret(parentX) or IsSecret(parentY) then
        return nil
    end
    return centerX - parentX, centerY - parentY
end

-- Follow Edit Mode's "Snap to Elements" checkbox (snapping stays on if it cannot be read)
local function IsSnapEnabled()
    local manager = EditModeManagerFrame
    if manager and manager.IsSnapEnabled then
        return manager:IsSnapEnabled() == true
    end
    return true
end

-- Effective scale of a region, 1 if the client hides it
local function GetSafeScale(region)
    local scale = region:GetEffectiveScale()
    if type(scale) ~= "number" or IsSecret(scale) or scale <= 0 then
        return 1
    end
    return scale
end

-- True when the bars are close enough to the screen's vertical center line to snap onto it
local function ShouldSnapToCenter(offsetX)
    -- Blizzard multiplies the distance by the UI scale before comparing it with the range
    return offsetX ~= nil and IsSnapEnabled() and math_abs(offsetX) * GetSafeScale(UIParent) <= CENTER_SNAP_RANGE
end

-- Save the dragged position as an offset from the screen center
local function SavePosition()
    local db = GetDB()
    local offsetX, offsetY = GetCenterOffset()
    if offsetX then
        db.x = ShouldSnapToCenter(offsetX) and 0 or NormalizePosition(offsetX) or db.x
        db.y = NormalizePosition(offsetY) or db.y
    end
    -- anchor to the screen center again (StartMoving re-anchors to a corner)
    ApplyLayout()
end

-- Holder above Blizzard's Edit Mode highlights, like Blizzard's HIGH strata container for its preview lines
local centerLineHolder = CreateFrame("Frame", nil, overlay)
centerLineHolder:SetFrameStrata("HIGH")
centerLineHolder:SetAllPoints(UIParent)
centerLineHolder:EnableMouse(false)

-- Red guide line through the screen center while a drag would snap onto it (like Blizzard's magnetism preview)
local centerLine = centerLineHolder:CreateLine(nil, "OVERLAY")
centerLine:SetColorTexture(1, 0, 0, 1)
centerLine:SetStartPoint("TOP", UIParent, 0, 0)
centerLine:SetEndPoint("BOTTOM", UIParent, 0, 0)
centerLine:Hide()

local isDragging = false

-- Show the guide line while the dragged bars are within the snap range
local function RefreshCenterLine()
    local show = isDragging and ShouldSnapToCenter((GetCenterOffset()))
    if show and not centerLine:IsShown() then
        -- keep the line crisp at every UI scale
        local thickness = CENTER_LINE_PIXEL_WIDTH
        if PixelUtil and PixelUtil.GetNearestPixelSize then
            thickness = PixelUtil.GetNearestPixelSize(CENTER_LINE_PIXEL_WIDTH, GetSafeScale(centerLine), CENTER_LINE_PIXEL_WIDTH)
        end
        centerLine:SetThickness(thickness)
    end
    centerLine:SetShown(show)
end

-- Check the guide line every frame while dragging (the overlay is only shown in Edit Mode)
overlay:SetScript("OnUpdate", function()
    if isDragging or centerLine:IsShown() then
        RefreshCenterLine()
    end
end)

-- Yellow while the mouse button is held, like a selected Blizzard frame
overlay:SetScript("OnMouseDown", function()
    SetOverlaySelected(true)
end)

overlay:SetScript("OnMouseUp", function()
    if not isDragging then
        SetOverlaySelected(false)
    end
end)

overlay:SetScript("OnDragStart", function()
    isDragging = true
    SetOverlaySelected(true)
    overlayLabel:Show()
    container:StartMoving()
end)

-- Finish a drag and keep the new position
local function StopDragging()
    if not isDragging then
        return
    end
    isDragging = false
    container:StopMovingOrSizing()
    centerLine:Hide()
    SetOverlaySelected(false)
    overlayLabel:SetShown(overlay:IsShown() and overlay:IsMouseOver())
    SavePosition()
end

overlay:SetScript("OnDragStop", StopDragging)

overlay:SetScript("OnEnter", function()
    mouseOverHighlight:Show()
    overlayLabel:Show()
end)

overlay:SetScript("OnLeave", function()
    mouseOverHighlight:Hide()
    if not isDragging then
        overlayLabel:Hide()
    end
end)

-- Show the overlay and the sample bars while Edit Mode is open and not hidden for a moment
-- (Blizzard hides Edit Mode without leaving it for Quick Keybind mode and some settings windows)
local function RefreshEditMode()
    local manager = EditModeManagerFrame
    editModeShown = editModeActive and (manager == nil or manager:IsShown() == true)
    if active and editModeShown then
        overlay:SetFrameLevel(container:GetFrameLevel() + 20)
        overlay:Show()
    else
        -- Edit Mode closed or the AddOn turned off in the middle of a drag (or with the mouse button held)
        StopDragging()
        SetOverlaySelected(false)
        mouseOverHighlight:Hide()
        overlayLabel:Hide()
        overlay:Hide()
    end
    UpdateBars()
    -- the name goes above the Unsealed Wrath helper when that is shown
    overlayLabel:SetPoint("BOTTOM", overlay, "TOP", 0, 6 + ns.GetSealHelperHeight())
end

-- Edit Mode callbacks (EventRegistry runs every callback in its own secure call)
if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("EditMode.Enter", function()
        editModeActive = true
        RefreshEditMode()
    end, ns)
    EventRegistry:RegisterCallback("EditMode.Exit", function()
        editModeActive = false
        RefreshEditMode()
    end, ns)
end

-- Follow Edit Mode being hidden and shown again without leaving it (post-hooks, no taint)
local editModeFrameHooked = false
local function HookEditModeFrame()
    local manager = EditModeManagerFrame
    if editModeFrameHooked or not (manager and manager.HookScript) then
        return
    end
    manager:HookScript("OnShow", RefreshEditMode)
    manager:HookScript("OnHide", RefreshEditMode)
    editModeFrameHooked = true
end

-- True if Edit Mode is open right now (for enabling the AddOn while it is open)
local function IsEditModeOpen()
    local manager = EditModeManagerFrame
    return manager ~= nil and manager.IsEditModeActive ~= nil and manager:IsEditModeActive() == true
end

--------------------------------------------------------------------------------
-- The player's buffs
--------------------------------------------------------------------------------

-- What a buff is: the spell ID, when it ends and its duration; nil when the client hides it (in combat mostly)
local function ReadAura(auraInstanceID)
    local ok, aura = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, "player", auraInstanceID)
    -- issecrettable is also true for a table whose fields would come back secret
    if not ok or IsSecret(aura) or type(aura) ~= "table" or (issecrettable and issecrettable(aura)) then
        return nil
    end
    local spellID, expires, duration = aura.spellId, aura.expirationTime, aura.duration
    if IsSecret(spellID) or IsSecret(expires) or IsSecret(duration)
        or type(spellID) ~= "number" or type(expires) ~= "number" or type(duration) ~= "number" then
        return nil
    end
    return spellID, expires, duration
end

-- The player's buffs in the form ns.OnAuras reads, or nil and why not
local function ReadAuras()
    if not (C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs and C_UnitAuras.GetAuraDataByAuraInstanceID) then
        return nil, "the client has no buff list"
    end
    local ok, ids = pcall(C_UnitAuras.GetUnitAuraInstanceIDs, "player", AURA_FILTER)
    if not ok then
        return nil, "the client refused the buff list"
    end
    if IsSecret(ids) or type(ids) ~= "table" or (issecrettable and issecrettable(ids)) then
        return nil, "the client hides the buff list"
    end
    local list = { ids = {}, auras = {}, other = {}, hidden = 0 }
    for _, id in ipairs(ids) do
        if IsSecret(id) then
            return nil, "the client hides the buff list"
        end
        list.ids[id] = true
        local spellID, expires, duration = ReadAura(id)
        if not spellID then
            list.hidden = list.hidden + 1
        elseif state.byID[spellID] then
            list.auras[#list.auras + 1] = { id = id, spellID = spellID, expires = expires, duration = duration }
        else
            list.other[id] = true
        end
    end
    return list, nil, #ids
end

-- True if a tracked spell is a buff
local function HasAuraSpells()
    for _, entry in ipairs(state.entries) do
        if entry.track == "aura" then
            return true
        end
    end
    return false
end

-- Read the buffs and bring the bars in step; a list the client refuses leaves the bars to their time
local function ScanAuras()
    if not active or not HasAuraSpells() then
        return
    end
    local now = GetTime()
    local list, problem, count = ReadAuras()
    if list then
        ns.OnAuras(state, list, now)
        lastAuraRead = { time = now, count = count, hidden = list.hidden, tracked = list.auras }
    else
        lastAuraRead = { time = now, problem = problem }
    end
    UpdateBars()
end

local scanQueued = false

-- Scan once on the next frame, however many events ask for it
local function QueueAuraScan()
    if scanQueued then
        return
    end
    scanQueued = true
    C_Timer.After(0, function()
        scanQueued = false
        ScanAuras()
    end)
end

--------------------------------------------------------------------------------
-- Tracking
--------------------------------------------------------------------------------

-- A spell cast by the player finished
local function OnSpellcastSucceeded(spellID)
    if IsSecret(spellID) then
        -- the client hides this cast from addons, it cannot be checked
        hiddenCastCount = hiddenCastCount + 1
        return
    end
    local entry = ns.FindCastEntry(state, spellID, GetSpellName)
    if not entry then
        return
    end
    local now = GetTime()
    if not ns.OnCast(state, entry, spellID, now) then
        -- a second event right after the first (for example a triggered spell with the same name) is the same cast
        duplicateCastCount = duplicateCastCount + 1
        seenDuplicateSpells[spellID] = true
        return
    end
    lastTrackedCast = { spellID = spellID, time = now }
    seenSpells[spellID] = (seenSpells[spellID] or 0) + 1
    if entry.track == "aura" then
        QueueAuraScan()
        -- by then the buff of the cast must be there
        C_Timer.After(ns.AURA_AFTER_CAST + 0.1, ScanAuras)
    end
    UpdateBars()
end

local AURA_EVENTS = { "PLAYER_ENTERING_WORLD", "ADDON_RESTRICTION_STATE_CHANGED" }

-- Register the events that the tracked spells need
local function RefreshEvents()
    FST:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
    FST:UnregisterEvent("PLAYER_DEAD")
    FST:UnregisterEvent("UNIT_AURA")
    for _, event in ipairs(AURA_EVENTS) do
        FST:UnregisterEvent(event)
    end
    if not active then
        return
    end
    FST:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    FST:RegisterEvent("PLAYER_DEAD")
    if HasAuraSpells() then
        FST:RegisterUnitEvent("UNIT_AURA", "player")
        for _, event in ipairs(AURA_EVENTS) do
            FST:RegisterEvent(event)
        end
    end
end

-- Follow the settings: track the class's spells that are on, or nothing while the AddOn is off
local function RefreshActivation()
    local db = GetDB()
    local entries, hidden = {}, {}
    for _, entry in ipairs(classSpells) do
        local hasBar = db.spells[entry.key].enabled
        -- the Unsealed Wrath helper follows the seals without their bar too
        if db.enabled and (hasBar or (db.unsealedWrath and entry.key == ns.SEALS_KEY)) then
            entries[#entries + 1] = entry
            hidden[entry] = not hasBar or nil
        end
    end
    ns.SetEntries(state, entries, hidden)
    active = #entries > 0
    if active then
        editModeActive = editModeActive or IsEditModeOpen()
    end
    RefreshEvents()
    ApplyLayout()
    ns.RefreshSealHelper()
    RefreshEditMode()
    QueueAuraScan()
end
ns.RefreshActivation = RefreshActivation

-- Re-apply the settings to the bars (called by the setters)
local function ApplySettings()
    ApplyLayout()
    UpdateBars()
    if ns.RefreshSettingsPanel then
        ns.RefreshSettingsPanel()
    end
end

FST:RegisterEvent("ADDON_LOADED")
FST:RegisterEvent("PLAYER_LOGIN")

-- Main event handler
FST:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... == addonName then
            GetDB()
            settingsReady = true
            self:UnregisterEvent("ADDON_LOADED")
        end
        return
    end

    if event == "PLAYER_LOGIN" then
        HookEditModeFrame()
        for _, entry in ipairs(ns.SpellsOfClass(ns.SPELLS, (select(2, UnitClass("player"))))) do
            classSpells[#classSpells + 1] = entry
        end
        RefreshActivation()
        if ns.BuildSettingsPanel then
            ns.BuildSettingsPanel()
        end
        return
    end

    if not active then
        return
    end

    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        OnSpellcastSucceeded(select(3, ...))
    elseif event == "PLAYER_DEAD" then
        -- hawks and buffs leave when the player dies
        ns.ClearTimers(state)
        UpdateBars()
    elseif event == "PLAYER_ENTERING_WORLD" then
        ns.ForgetAuraIDs(state)
        QueueAuraScan()
    else
        -- UNIT_AURA (its payload can be secret and is not read), or the client hides or shows buffs from now on
        QueueAuraScan()
    end
end)

--------------------------------------------------------------------------------
-- Settings setters (slash commands and settings panel)
--------------------------------------------------------------------------------

-- Enable or disable the bars without reloading the UI
local function SetAddonEnabled(enabled)
    local db = GetDB()
    if db.enabled == enabled then
        print(FormatMessage(ADDON_PREFIX, string_format("%s is already %s.", ADDON_FULL_NAME, enabled and "enabled" or "disabled")))
        return
    end

    db.enabled = enabled and true or false
    RefreshActivation()
    print(FormatMessage(ADDON_PREFIX, string_format("%s %s.", ADDON_FULL_NAME, enabled and "enabled" or "disabled")))
    if ns.RefreshSettingsPanel then
        ns.RefreshSettingsPanel()
    end
end
ns.SetAddonEnabled = SetAddonEnabled

-- Track one of the spells or not
function ns.SetSpellEnabled(key, enabled)
    GetDB().spells[key].enabled = enabled and true or false
    RefreshActivation()
    if ns.RefreshSettingsPanel then
        ns.RefreshSettingsPanel()
    end
end

-- Set the bar color of one spell
function ns.SetSpellColor(key, r, g, b)
    local color = { r = ClampChannel(r), g = ClampChannel(g), b = ClampChannel(b) }
    if not ns.IsValidColor(color) then
        return
    end
    GetDB().spells[key].color = color
    ApplySettings()
end

-- Set the bar width or height
function ns.SetNumber(key, value)
    value = NormalizeNumber(key, value)
    if not value then
        return
    end
    GetDB()[key] = value
    ApplySettings()
end

-- Show or hide the spell icon on the bars
function ns.SetShowIcon(showIcon)
    GetDB().showIcon = showIcon and true or false
    ApplySettings()
end

-- Move the bars back to their default place below the screen center
function ns.ResetPosition()
    local db = GetDB()
    db.x = DEFAULTS.x
    db.y = DEFAULTS.y
    ApplySettings()
    print(FormatMessage(ADDON_PREFIX, "Position reset."))
end

-- Why nothing is tracked right now, nil when something is
local function GetInactiveReason()
    if #classSpells == 0 then
        return "No spells of your class are tracked yet"
    end
    if not GetDB().enabled then
        return string_format("%s is disabled", ADDON_FULL_NAME)
    end
    if not active then
        return "Every spell of your class is switched off in the settings"
    end
    return nil
end

-- Show sample bars of the tracked spells, never over real ones
local function StartTest()
    local reason = GetInactiveReason()
        or (ns.CountBars(state) == 0 and "Every bar of your class is switched off in the settings")
    if reason then
        print(FormatErrorMessage(ADDON_PREFIX, "show test bars. " .. reason))
        return
    end
    local now = GetTime()
    ns.DropFinished(state, now)
    if ns.HasRealTimers(state) then
        print(FormatErrorMessage(ADDON_PREFIX, "show test bars. Real bars are running right now"))
        return
    end
    ns.AddTestTimers(state, now)
    UpdateBars()
    print(FormatMessage(ADDON_PREFIX, "Test bars shown:", tostring(#state.timers)))
end
ns.StartTest = StartTest

-- Restore every setting to its default value
function ns.ResetToDefaults()
    local db = GetDB()
    for key, value in pairs(DEFAULTS) do
        db[key] = value
    end
    for _, entry in ipairs(ns.SPELLS) do
        db.spells[entry.key] = ns.DefaultSpellSettings(entry)
    end
    db.wrathHelper = ns.DefaultSealHelper()
    RefreshActivation()
    ApplySettings()
    print(FormatMessage(ADDON_PREFIX, "Settings reset to defaults."))
end

--------------------------------------------------------------------------------
-- Slash commands
--------------------------------------------------------------------------------

-- Print help text listing available slash commands
local function PrintHelp()
    print(FormatMessage(ADDON_PREFIX, "Available commands:"))
    print("  |cFFFF8000/fst |cFFFFFF00- Show this help|r")
    print("  |cFFFF8000/fst on |cFFFFFF00- Enable the spell timer bars|r")
    print("  |cFFFF8000/fst off |cFFFFFF00- Disable the spell timer bars|r")
    print("  |cFFFF8000/fst test |cFFFFFF00- Show sample bars of your class's spells|r")
    print("  |cFFFF8000/fst debug |cFFFFFF00- Print the tracked spells, the running bars and what the client tells about your buffs|r")
    print("  |cFFFF8000/fst debug timing |cFFFFFF00- Record when the game tells what in a fight and when the Unsealed Wrath text follows; again to stop|r")
    print("  |cFFFF8000/fst debug health 400 |cFFFFFF00- Show a test text that switches at this health of your target; off ends it|r")
    print("  |cFFFF8000/fst help |cFFFFFF00- Show this help|r")
end

-- Sorted "ID (2x)" list of the spell IDs in a table, or "none"
local function JoinSpellIDs(seen)
    local ids = {}
    for spellID in pairs(seen) do
        ids[#ids + 1] = spellID
    end
    table_sort(ids)
    for index, spellID in ipairs(ids) do
        local name = GetSpellName(spellID)
        local count = type(seen[spellID]) == "number" and string_format(" (%dx)", seen[spellID]) or ""
        ids[index] = (name and (name .. " ") or "") .. spellID .. count
    end
    return #ids > 0 and table_concat(ids, ", ") or "none"
end

-- Whether the client hides buffs, as C_Secrets tells: right now, and for this spell
local function DescribeAuraSecrecy(spellID)
    if not (C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.GetSpellAuraSecrecy) then
        return "unknown"
    end
    local level = C_Secrets.GetSpellAuraSecrecy(spellID)
    for name, value in pairs(Enum and Enum.SecrecyLevel or {}) do
        if value == level then
            level = name
        end
    end
    return string_format("%s (spell %d: %s)", C_Secrets.ShouldAurasBeSecret() and "yes" or "no", spellID, tostring(level))
end

-- Print what the client told about the player's buffs
local function PrintAuraDebug(now)
    for _, entry in ipairs(state.entries) do
        if entry.track == "aura" then
            local spellID = lastTrackedCast and state.byID[lastTrackedCast.spellID] == entry and lastTrackedCast.spellID
                or entry.spellIDs[1]
            print(FormatMessage(ADDON_PREFIX, "Buffs hidden by the client now:", DescribeAuraSecrecy(spellID)))
        end
    end
    ScanAuras()
    if not lastAuraRead then
        return
    end
    if lastAuraRead.problem then
        print(FormatMessage(ADDON_PREFIX, "Your buffs:", lastAuraRead.problem))
        return
    end
    print(FormatMessage(ADDON_PREFIX, "Your buffs:", string_format("%d listed, %d hidden", lastAuraRead.count, lastAuraRead.hidden)))
    for _, aura in ipairs(lastAuraRead.tracked) do
        print(FormatMessage(ADDON_PREFIX, "Tracked buff:", string_format("%s %d, %.1f of %.0f s, instance %d",
            GetSpellName(aura.spellID) or "?", aura.spellID, aura.expires - now, aura.duration, aura.id)))
    end
end

-- Print what the bars are based on (for checking the tracking in game)
local function PrintDebug()
    print(FormatMessage(ADDON_PREFIX, "Enabled:", tostring(GetDB().enabled)))
    local reason = GetInactiveReason()
    if reason then
        print(FormatMessage(ADDON_PREFIX, reason .. "."))
        return
    end
    local now = GetTime()
    for _, entry in ipairs(state.entries) do
        print(FormatMessage(ADDON_PREFIX, "Tracked spell:", string_format("%s (%s, %d s, max %d, %d spell IDs)",
            entry.name, entry.track == "aura" and "buff" or "cast", entry.duration, entry.max, #entry.spellIDs)))
    end
    if HasAuraSpells() then
        PrintAuraDebug(now)
    end
    ns.PrintSealHelperDebug()
    ns.PrintFightReads()

    ns.DropFinished(state, now)
    print(FormatMessage(ADDON_PREFIX, "Running bars:", tostring(#state.timers)))
    for _, timer in ipairs(state.timers) do
        local source = ""
        if timer.isTest then
            source = ", test"
        elseif timer.entry.track == "aura" then
            local count = 0
            for _ in pairs(timer.ids or {}) do
                count = count + 1
            end
            source = string_format(", follows %d buffs", count)
        end
        print(FormatMessage(ADDON_PREFIX, "Bar:", string_format("%s %d, %.1f of %.0f s%s",
            GetBarLabel(timer.spellID, timer.entry), timer.spellID, timer.expires - now, timer.duration, source)))
    end

    if lastTrackedCast then
        print(FormatMessage(ADDON_PREFIX, "Last tracked cast:", string_format("%s, spell ID %d, %.1f s ago",
            GetSpellName(lastTrackedCast.spellID) or "?", lastTrackedCast.spellID, now - lastTrackedCast.time)))
    else
        print(FormatMessage(ADDON_PREFIX, "Last tracked cast:", "none since login"))
    end
    print(FormatMessage(ADDON_PREFIX, "Spell IDs seen:", JoinSpellIDs(seenSpells)))
    print(FormatMessage(ADDON_PREFIX, "Duplicate events ignored:", string_format("%d (%s)", duplicateCastCount, JoinSpellIDs(seenDuplicateSpells))))
    print(FormatMessage(ADDON_PREFIX, "Casts hidden by the client:", tostring(hiddenCastCount)))
end

-- /fst debug, /fst debug timing, or /fst debug health <number> (or off)
local function RunDebug(what)
    local topic, rest = strsplit(" ", string_lower(what), 2)
    if what == "" then
        PrintDebug()
    elseif string_lower(what) == "timing" then
        ns.ToggleTimingLog()
    elseif topic == "health" then
        ns.SetHealthTest(strtrim(rest or ""))
    else
        print(FormatErrorMessage(ADDON_PREFIX, string_format(
            "execute command. Invalid value '%s' for 'debug' (expected timing or health <number>)", what)))
    end
end

local function EnableAddon()
    SetAddonEnabled(true)
end

local function DisableAddon()
    SetAddonEnabled(false)
end

local SUBCOMMANDS = {
    ["on"] = { handler = EnableAddon, args = 0 },
    ["off"] = { handler = DisableAddon, args = 0 },
    ["test"] = { handler = StartTest, args = 0 },
    ["debug"] = { handler = RunDebug, args = 1 },
    ["help"] = { handler = PrintHelp, args = 0 }
}

-- Register slash command parser following Blizzard pattern
SLASH_FST1 = SLASH_COMMAND
SlashCmdList["FST"] = function(msg)
    local rawMsg = strtrim(msg or "")
    local normalizedMsg = string_lower(rawMsg)

    if normalizedMsg == "" then
        PrintHelp()
        return
    end

    local subcommand = strsplit(" ", normalizedMsg, 2)
    local command = SUBCOMMANDS[subcommand]
    local _, rawArgs = strsplit(" ", rawMsg, 2)
    rawArgs = strtrim(rawArgs or "")

    if not command then
        print(FormatErrorMessage(ADDON_PREFIX, string_format(
            "find subcommand '%s'. Use %s help to see available commands", subcommand, SLASH_COMMAND)))
        return
    end

    if command.args == 0 and rawArgs ~= "" then
        print(FormatErrorMessage(ADDON_PREFIX, string_format(
            "execute command. Wrong number of arguments for '%s' (expected %d)", subcommand, command.args)))
        return
    end

    command.handler(rawArgs)
end

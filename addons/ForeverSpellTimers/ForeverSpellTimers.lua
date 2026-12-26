local addonName, ns = ...

-- The bars, when Edit Mode shows them, the events and the game's answers; what runs is decided in Core.lua, what is
-- tracked is listed in Spells.lua, the dragging is in EditMode.lua

-- Cache frequently used functions
local print = print
local select = select
local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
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
local next = next
local UnitClass = UnitClass

-- Define color codes
local COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000"
}

local ADDON_PREFIX = "FST"
local ADDON_FULL_NAME = "Forever Spell Timers"
local SLASH_COMMAND = "/fst"

-- Bar look
local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"
local SOLID_TEXTURE = "Interface\\Buttons\\WHITE8X8"
local BAR_FONT = ns.DEFAULT_FONT
local FALLBACK_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local BAR_SPACING = 2
-- Bars lower than this are too small for text
local MIN_TEXT_HEIGHT = 10

-- The player's own buffs: a tracked buff is always cast by the player
local AURA_FILTER = "HELPFUL|PLAYER"

local DEFAULTS = ns.DEFAULTS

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

-- The settings in use: the playing character's own set, else All characters (SettingsList.lua)
local function GetDB()
    return ns.settings:Used()
end
ns.GetDB = GetDB

-- The saved table itself: "All characters", and what is one for the account, the places of the bars, of the Unsealed
-- Wrath text and of the reminders (x and y in it, in wrathHelper and in reminders) and the timing log
local function GetAccountDB()
    return ns.settings.saved
end
ns.GetAccountDB = GetAccountDB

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

-- Icon of a spell, the icon of the entry's first spell (nil: without an entry) if the client does not tell
local function GetSpellIcon(spellID, entry)
    for _, id in ipairs({ spellID, entry and entry.spellIDs[1] }) do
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

-- True if the client says that the character knows a spell
function ns.IsKnown(spellID)
    local known = C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(spellID)
    return not IsSecret(known) and known == true
end

-- Right after SPELLS_CHANGED the client can deny a spell the character knows for a moment (docs/forever-api-notes.md):
-- what went missing is looked for again this many seconds later
ns.SPELLS_AGAIN = 3

-- Text on the bar of a spell
local function GetBarLabel(spellID, entry)
    return entry.label or GetSpellName(spellID) or entry.name
end

--------------------------------------------------------------------------------
-- Bars
--------------------------------------------------------------------------------

local FST = CreateFrame("Frame", "ForeverSpellTimersEventFrame")

-- Holder of the bars, moved in Edit Mode (EditMode.lua)
local container = CreateFrame("Frame", "ForeverSpellTimersFrame", UIParent)
container:SetFrameStrata("MEDIUM")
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

-- True while Edit Mode shows what this AddOn can move: the bars and the Unsealed Wrath text, or the reminders alone
function ns.IsEditModeShown()
    return editModeShown and (active or ns.AreRemindersOn(GetDB()))
end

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
    ns.barsHeight = height * places + BAR_SPACING * (places - 1)
    container:SetSize(width, ns.barsHeight)
    container:ClearAllPoints()
    local place = GetAccountDB()
    container:SetPoint("CENTER", UIParent, "CENTER", place.x, place.y)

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
    ns.LayoutReminders()
end

-- Show one bar: { entry, spellID, remaining, duration }
local function ShowBar(bar, info)
    if bar.spellID ~= info.spellID then
        bar.spellID = info.spellID
        bar.icon:SetTexture(GetSpellIcon(info.spellID, info.entry))
        bar.label:SetText(GetBarLabel(info.spellID, info.entry))
    end
    local color, opacity = ns.BarColor(GetDB(), info.entry.key, info.remaining)
    if bar.color ~= color or bar.opacity ~= opacity then
        -- every change of a color saves a new table
        bar.color, bar.opacity = color, opacity
        bar.status:SetStatusBarColor(color.r, color.g, color.b, opacity / 100)
    end
    -- the bar drains like a channeled spell
    bar.status:SetValue(info.remaining / info.duration)
    bar.timeText:SetFormattedText("%.1f", info.remaining)
    bar:Show()
end

-- The bars dragged in Edit Mode: save the place
local mover = ns.CreateMover(container, "ForeverSpellTimersEditModeOverlay", "Spell Timers", function(x, y)
    local place = GetAccountDB()
    place.x = x or place.x
    place.y = y or place.y
    -- anchor to the screen center again (StartMoving re-anchors to a corner)
    ApplyLayout()
end)

local shownBars = {} -- what the bars show, filled again every frame

-- Drop finished timers and refresh the bars (sample bars while in Edit Mode)
local function UpdateBars()
    if not active and not ns.IsEditModeShown() then
        container:Hide()
        ns.UpdateSealHelper()
        return
    end

    local now = GetTime()
    ns.DropFinished(state, now)
    local list = ns.ListBars(state, now, editModeShown, shownBars)
    for index, bar in ipairs(bars) do
        if list[index] then
            ShowBar(bar, list[index])
        else
            bar:Hide()
        end
    end
    -- in Edit Mode also without a bar: the texts of the Unsealed Wrath helper stand above its place, the reminders under it
    container:SetShown(#list > 0 or editModeShown)
    ns.UpdateSealHelper()
    if editModeShown then
        -- the bars, the text above them and the lines under them are one object
        mover:SetRoom(ns.GetSealHelperHeight(), ns.GetRemindersHeight())
    end
end

ns.UpdateBars = UpdateBars

-- Smooth countdown while a bar is shown (OnUpdate only runs on shown frames)
container:SetScript("OnUpdate", function()
    UpdateBars()
end)

--------------------------------------------------------------------------------
-- Edit Mode: when it shows the bars (the dragging is EditMode.lua's)
--------------------------------------------------------------------------------

-- Show the overlay and the sample bars while Edit Mode is open and not hidden for a moment
-- (Blizzard hides Edit Mode without leaving it for Quick Keybind mode and some settings windows)
local function RefreshEditMode()
    local manager, db = EditModeManagerFrame, GetDB()
    editModeShown = editModeActive and (manager == nil or manager:IsShown() == true)
    -- the place without a bar can be dragged for the text of the Unsealed Wrath helper or the reminders that move with it
    mover:SetShown(ns.IsEditModeShown() and (ns.CountBars(state) > 0
        or (active and db.unsealedWrath and db.wrathHelper.withBar) or ns.AreRemindersWithBars()))
    ns.RefreshSealMover()
    ns.RefreshReminderMover()
    UpdateBars()
end
ns.RefreshEditMode = RefreshEditMode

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

-- What a buff's data says: the spell ID, when it ends, its duration, and whether the player cast it (nil when only that is
-- hidden); nil when the client hides it (in combat mostly)
local function ReadAuraData(aura)
    -- issecrettable is also true for a table whose fields would come back secret
    if IsSecret(aura) or type(aura) ~= "table" or (issecrettable and issecrettable(aura)) then
        return nil
    end
    local spellID, expires, duration = aura.spellId, aura.expirationTime, aura.duration
    if IsSecret(spellID) or IsSecret(expires) or IsSecret(duration)
        or type(spellID) ~= "number" or type(expires) ~= "number" or type(duration) ~= "number" then
        return nil
    end
    local isOwn = aura.isFromPlayerOrPlayerPet
    if IsSecret(isOwn) or type(isOwn) ~= "boolean" then
        isOwn = nil
    end
    local count = aura.applications
    if IsSecret(count) or type(count) ~= "number" then
        count = nil
    end
    return spellID, expires, duration, isOwn, count
end
ns.ReadAuraData = ReadAuraData

-- The same for one of the player's buffs
local function ReadAura(auraInstanceID)
    local ok, aura = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, "player", auraInstanceID)
    if not ok then
        return nil
    end
    return ReadAuraData(aura)
end
ns.ReadAura = ReadAura

-- The instance IDs of the player's buffs that a filter lets through, or nil and why not
local function ReadAuraIDs(filter)
    if not (C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs and C_UnitAuras.GetAuraDataByAuraInstanceID) then
        return nil, "the client has no buff list"
    end
    local ok, ids = pcall(C_UnitAuras.GetUnitAuraInstanceIDs, "player", filter)
    if not ok then
        return nil, "the client refused the buff list"
    end
    if IsSecret(ids) or type(ids) ~= "table" or (issecrettable and issecrettable(ids)) then
        return nil, "the client hides the buff list"
    end
    for _, id in ipairs(ids) do
        if IsSecret(id) then
            return nil, "the client hides the buff list"
        end
    end
    return ids
end
ns.ReadAuraIDs = ReadAuraIDs

-- The player's buffs in the form ns.OnAuras reads, or nil and why not
local function ReadAuras()
    local ids, problem = ReadAuraIDs(AURA_FILTER)
    if not ids then
        return nil, problem
    end
    local list = { ids = {}, auras = {}, other = {}, hidden = 0 }
    for _, id in ipairs(ids) do
        list.ids[id] = true
        local spellID, expires, duration = ReadAura(id)
        local entry = spellID and state.byID[spellID]
        if not spellID then
            list.hidden = list.hidden + 1
        elseif entry and entry.track == "aura" then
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
    ns.UpdateReminders()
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
    if entry.track == "totem" then
        -- its bar is TotemReads.lua's
        lastTrackedCast = { spellID = spellID, time = now }
        seenSpells[spellID] = (seenSpells[spellID] or 0) + 1
        return
    end
    local seconds = entry.points and ns.ReadCastSeconds(entry, spellID, now) or nil
    if not ns.OnCast(state, entry, spellID, now, seconds) then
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
    ns.UpdateReminders()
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
        -- the Unsealed Wrath helper and the reminder for a missing seal follow the seals without their bar too
        if db.enabled and (hasBar or (db.unsealedWrath and entry.key == ns.SEALS_KEY) or ns.IsTrackedByReminder(entry.key)) then
            entries[#entries + 1] = entry
            hidden[entry] = not hasBar or nil
        end
    end
    ns.SetEntries(state, entries, hidden)
    active = #entries > 0
    ns.WatchComboPoints()
    if active or ns.AreRemindersOn(db) then
        editModeActive = editModeActive or IsEditModeOpen()
    end
    RefreshEvents()
    ApplyLayout()
    ns.RefreshSealHelper()
    ns.RefreshReminders()
    RefreshEditMode()
    QueueAuraScan()
end
ns.RefreshActivation = RefreshActivation

-- Re-apply the look of the bars
function ns.RefreshBars()
    ApplyLayout()
    UpdateBars()
end

FST:RegisterEvent("ADDON_LOADED")
FST:RegisterEvent("PLAYER_LOGIN")
FST:RegisterEvent("PLAYER_LOGOUT")

-- Main event handler
FST:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... == addonName then
            ForeverSpellTimersSettings = ns.CleanSettings(ForeverSpellTimersSettings)
            state.durations = ns.CleanDurations(type(ForeverSpellTimersCharacter) == "table"
                and ForeverSpellTimersCharacter.durations)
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

    if event == "PLAYER_LOGOUT" then
        -- also before a /reload; without a learned time nothing is written
        local durations = next(state.durations) and state.durations or nil
        if type(ForeverSpellTimersCharacter) == "table" then
            ForeverSpellTimersCharacter.durations = durations
        elseif durations then
            ForeverSpellTimersCharacter = { durations = durations }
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
        ns.OnDeath(state)
        UpdateBars()
        ns.UpdateReminders()
    elseif event == "PLAYER_ENTERING_WORLD" then
        ns.ForgetAuraIDs(state)
        QueueAuraScan()
    else
        -- UNIT_AURA (its payload can be secret and is not read), or the client hides or shows buffs from now on
        QueueAuraScan()
    end
end)

-- This AddOn was ForeverHawkTimer until its version 1.3.4: a folder of it that stayed behind still loads and shows a
-- second set of hawk bars. Said once per login, not after a /reload
local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
loginFrame:SetScript("OnEvent", function(self, _, isInitialLogin)
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    if isInitialLogin == true and C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("ForeverHawkTimer") then
        print(FormatMessage(ADDON_PREFIX, "Hawk Timer is still installed and shows its own hawk bars. Delete the folder "
            .. "ForeverHawkTimer from Interface/AddOns."))
    end
end)

--------------------------------------------------------------------------------
-- Settings (slash commands and settings panel)
--------------------------------------------------------------------------------

-- Change one setting and apply it when its set is the one in use. path: as in SettingsList.lua; key: the set, nil for
-- the one the settings page shows
function ns.SetOption(path, value, key)
    local settings = ns.settings
    if settings:Change(key or settings:GetShownKey(), path, value) then
        settings:GetEntry(path).Apply()
    end
    settings:Refresh()
end

-- The switch of the whole AddOn changed in the set in use
function ns.OnEnabledChanged()
    RefreshActivation()
    print(FormatMessage(ADDON_PREFIX, string_format("%s %s.", ADDON_FULL_NAME, GetDB().enabled and "enabled" or "disabled")))
end

-- /fst reminders: on or off with "on" and "off", the other way round without a word
local function RunReminders(what)
    local word = string_lower(what)
    if word ~= "" and word ~= "on" and word ~= "off" then
        print(FormatErrorMessage(ADDON_PREFIX, string_format(
            "execute command. Invalid value '%s' for 'reminders' (expected on or off)", what)))
        return
    end
    local isOn = GetDB().reminders.enabled
    local wanted = word == "on" or (word == "" and not isOn)
    ns.SetOption("reminders.enabled", wanted, ns.settings:GetUsedKey())
    print(FormatMessage(ADDON_PREFIX, string_format("Reminders %s.", wanted and "enabled" or "disabled")))
end

-- /fst on and /fst off
local function SetAddonEnabled(enabled)
    if GetDB().enabled == enabled then
        print(FormatMessage(ADDON_PREFIX, string_format("%s is already %s.", ADDON_FULL_NAME, enabled and "enabled" or "disabled")))
        return
    end
    ns.SetOption("enabled", enabled, ns.settings:GetUsedKey())
end

-- Move the bars, and the texts that move with them, back to their default place below the screen center
function ns.ResetPosition()
    local place = GetAccountDB()
    place.x = DEFAULTS.x
    place.y = DEFAULTS.y
    ns.RefreshBars()
    print(FormatMessage(ADDON_PREFIX, "Position reset."))
end

-- What a class without an entry in Spells.lua and in reminders/ is told (settings page, /fst), nil for a class with one
function ns.GetUntrackedClassLine()
    local name, class = UnitClass("player")
    if #classSpells > 0 or #ns.RemindersOfClass(class) > 0 then
        return nil
    end
    return ns.DescribeUntrackedClass(ns.SPELLS, name, LOCALIZED_CLASS_NAMES_MALE)
end

-- What a spell's settings card says when the player's class has the spell and the character has not learned it yet
function ns.GetUnlearnedLine(entry)
    for _, own in ipairs(classSpells) do
        if own == entry then
            return ns.DescribeUnlearned(entry, ns.IsKnown)
        end
    end
    return nil
end

-- Why nothing is tracked right now, nil when something is
local function GetInactiveReason()
    if #classSpells == 0 then
        return "No spells of your class are tracked yet. "
            .. ns.DescribeTrackedClasses(ns.SPELLS, LOCALIZED_CLASS_NAMES_MALE)
    end
    if not GetDB().enabled then
        return string_format("%s is disabled", ADDON_FULL_NAME)
    end
    if not active then
        return "Every spell of your class is switched off in the settings"
    end
    return nil
end

-- Show sample lines of the reminders, and sample bars of the tracked spells, never over real ones
local function StartTest()
    local now = GetTime()
    local reason = GetInactiveReason()
        or (ns.CountBars(state) == 0 and "Every bar of your class is switched off in the settings")
    if not reason then
        ns.DropFinished(state, now)
        reason = ns.HasRealBars(state) and "Real bars are running right now"
    end
    local hasReminders = ns.StartReminderTest()
    if reason and hasReminders then
        print(FormatMessage(ADDON_PREFIX, "Sample reminders shown, but no test bars. " .. reason .. "."))
        return
    elseif reason then
        print(FormatErrorMessage(ADDON_PREFIX, "show test bars. " .. reason))
        return
    end
    ns.AddTestTimers(state, now)
    UpdateBars()
    print(FormatMessage(ADDON_PREFIX, "Test bars shown:", tostring(ns.CountBars(state))))
end
ns.StartTest = StartTest

--------------------------------------------------------------------------------
-- Slash commands
--------------------------------------------------------------------------------

-- Print help text listing available slash commands
local function PrintHelp()
    local line = ns.GetUntrackedClassLine()
    if line then
        print(FormatMessage(ADDON_PREFIX, line))
    end
    print(FormatMessage(ADDON_PREFIX, "Available commands:"))
    print("  |cFFFF8000/fst |cFFFFFF00- Show this help|r")
    print("  |cFFFF8000/fst on |cFFFFFF00- Enable the spell timer bars|r")
    print("  |cFFFF8000/fst off |cFFFFFF00- Disable the spell timer bars|r")
    print("  |cFFFF8000/fst options |cFFFFFF00- Open the settings panel|r")
    print("  |cFFFF8000/fst test |cFFFFFF00- Show sample bars and reminders of your class|r")
    print("  |cFFFF8000/fst reminders |cFFFFFF00- Switch the reminders under the bars on or off|r")
    print("  |cFFFF8000/fst seals |cFFFFFF00- Print what the seal meter measured with your weapon (Paladin, Unsealed Wrath)|r")
    print("  |cFFFF8000/fst seals reset |cFFFFFF00- Empty the seal meter's log|r")
    print("  |cFFFF8000/fst debug |cFFFFFF00- Print what the AddOn sees, for a bug report (/fst debug help lists more)|r")
    print("  |cFFFF8000/fst help |cFFFFFF00- Show this help|r")
end

-- Print the forms of /fst debug
local function PrintDebugHelp()
    print(FormatMessage(ADDON_PREFIX, "Debug commands:"))
    print("  |cFFFF8000/fst debug |cFFFFFF00- Print the tracked spells, the running bars and what the client tells about your buffs|r")
    print("  |cFFFF8000/fst debug timing |cFFFFFF00- Record when the game tells what in a fight and when the Unsealed Wrath text follows; again to stop|r")
    print("  |cFFFF8000/fst debug reminders |cFFFFFF00- Print how each reminder stands and what the client tells about it|r")
    print("  |cFFFF8000/fst debug health 400 |cFFFFFF00- Show a test text that switches at this health of your target|r")
    print("  |cFFFF8000/fst debug health off |cFFFFFF00- End the test text|r")
    print("  |cFFFF8000/fst debug help |cFFFFFF00- Show this list|r")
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
        print(FormatMessage(ADDON_PREFIX, "Tracked spell:", string_format("%s (%s, %s s, max %d, %d spell IDs)",
            entry.name, entry.track == "aura" and "buff" or entry.track, ns.DescribeDuration(entry), entry.max, #entry.spellIDs)))
    end
    if HasAuraSpells() then
        PrintAuraDebug(now)
    end
    for _, line in ipairs(ns.DescribeComboPoints()) do
        print(FormatMessage(ADDON_PREFIX, line[1], line[2]))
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

-- /fst debug, /fst debug timing, /fst debug reminders, /fst debug health <number> (or off), or /fst debug help
local function RunDebug(what)
    local topic, rest = strsplit(" ", string_lower(what), 2)
    if what == "" then
        PrintDebug()
    elseif string_lower(what) == "timing" then
        ns.ToggleTimingLog()
    elseif string_lower(what) == "reminders" then
        ns.PrintReminderDebug()
    elseif topic == "health" then
        ns.SetHealthTest(strtrim(rest or ""))
    elseif string_lower(what) == "help" then
        PrintDebugHelp()
    else
        print(FormatErrorMessage(ADDON_PREFIX, string_format(
            "execute command. Invalid value '%s' for 'debug' (expected timing, reminders, health <number>, health off or help)", what)))
    end
end

local function EnableAddon()
    SetAddonEnabled(true)
end

local function DisableAddon()
    SetAddonEnabled(false)
end

-- /fst options (SettingsPanel.lua, loaded after this file)
local function OpenOptions()
    if ns.OpenSettings then
        ns.OpenSettings()
    end
end

-- /fst seals and /fst seals reset (SealMeter.lua, loaded after this file)
local function RunSeals(what)
    ns.RunSealsCommand(what)
end

local SUBCOMMANDS = {
    ["on"] = { handler = EnableAddon, args = 0 },
    ["off"] = { handler = DisableAddon, args = 0 },
    ["options"] = { handler = OpenOptions, args = 0 },
    ["test"] = { handler = StartTest, args = 0 },
    ["reminders"] = { handler = RunReminders, args = 1 },
    ["seals"] = { handler = RunSeals, args = 1 },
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

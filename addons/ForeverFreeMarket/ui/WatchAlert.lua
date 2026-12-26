local _, FM = ...

-- The text on the screen, the sound and the taskbar flash of a met price watch (FRV-147). trade/Watch.lua decides when:
-- once per check, after a fight or a loading screen once for all that waited (FM.WatchFlush calls FM.WatchAlert).
--   * The text: a box in the game's tooltip look (TooltipBackdropTemplate, as ForeverCampFeatures' alerts, FRV-122,
--     ported small: no dependency between the AddOns), GameFontNormalLarge on a dark background, so it reads on bright
--     and dark scenes; about 6 s, then it fades in 1.5 s; a new notification replaces its text and starts the time
--     again. Its look and place are fixed: centered, its top a little under Camp Features' alerts at their default
--     place and size (the newest a quarter of the screen above the center, up to three lines and an "and X more" line
--     under it), so the two never overlap there. It takes no mouse input: clicks go to the world under it
--   * The sound: one SOUNDKIT sound, the setting watchSoundKit (every key A-Z with a readable name in the settings
--     page's dropdown, FM.SoundList); a key the client no longer has plays the default, the game clock's alarm
--     (Blizzard_TimeManager), which is neither the sniper's ping nor its coin
--   * The flash: FlashClientIcon() (docs/forever-api-notes.md), the taskbar icon flashes while the game is in the
--     background (a deep scan at the AH can trip a watch then)
-- Each is a setting of the settings page's Watchlist tab (watchText, watchSound, watchFlash), read when it shows.
-- The sound helpers are shared (FRV-560): the sniper's offer and purchase sounds (scan/sniper/Base.lua) and the settings
-- page's sound pickers use them with their own default and sound channel.

local type = type
local pairs = pairs
local pcall = pcall
local tostring = tostring
local math_ceil = math.ceil
local math_min = math.min
local string_lower = string.lower
local string_upper = string.upper
local string_sub = string.sub
local table_concat = table.concat
local table_sort = table.sort

local SHOW_SECONDS, FADE_SECONDS = 6, 1.5
local PADDING_X, PADDING_Y = 16, 9
local MAX_TEXT_WIDTH, SCREEN_MARGIN = 900, 80 -- a longer text wraps
-- Camp Features' alerts at their default size reach about 145 px under their place, a quarter of the screen above
-- its center (ForeverCampFeatures/Alert.lua: three 40 px lines 4 px apart and a smaller "and X more" line): this box's
-- top is this far under that place
local UNDER_CAMP = 150
local FALLBACK_QUARTER = 192 -- a quarter of the default UI height, while the screen's size is not known yet
local BACKGROUND = { 0.05, 0.05, 0.08, 1 } -- opaque since 1.167 (FRV-628)

---------------------------------------------------------------- the sounds

-- Words a sound's name keeps in capitals
local ACRONYMS = { UI = true, IG = true, GS = true, PVP = true, LFG = true, NPC = true, AH = true }

-- A SOUNDKIT key as a readable name: "ALARM_CLOCK_WARNING_2" -> "Alarm Clock Warning 2", "UI_BNET_TOAST" ->
-- "UI Bnet Toast"
function FM.SoundName(key)
    local words = {}
    for word in tostring(key):gmatch("[^_]+") do
        local upper = string_upper(word)
        words[#words + 1] = ACRONYMS[upper] and upper or (string_upper(string_sub(word, 1, 1)) .. string_lower(string_sub(word, 2)))
    end
    return table_concat(words, " ")
end

-- Every sound of SOUNDKIT as { key, name }, A-Z by its name (the key breaks a tie); made once, SOUNDKIT does not change
-- while the game runs
local soundList
function FM.SoundList()
    if soundList then return soundList end
    local list = {}
    for key, id in pairs(type(SOUNDKIT) == "table" and SOUNDKIT or {}) do
        if type(key) == "string" and type(id) == "number" then
            local name = FM.SoundName(key)
            list[#list + 1] = { key = key, name = name, sort = string_lower(name) }
        end
    end
    table_sort(list, function(a, b)
        if a.sort ~= b.sort then return a.sort < b.sort end
        return a.key < b.key
    end)
    soundList = list
    return list
end

-- The sound a key plays: the key while the client has it, else default (a key of SOUNDKIT; the Watchlist's when nil)
function FM.SoundKit(key, default)
    if type(key) == "string" and type(SOUNDKIT) == "table" and type(SOUNDKIT[key]) == "number" then return key end
    return default or FM.DEFAULTS.watchSoundKit
end

-- Play a sound by its key (FM.SoundKit with default) on a sound channel (FRV-560, FM.SOUND_CHANNELS: "SFX", "Music",
-- "Ambience", "Dialog", "Master"; nil: the client's default for AddOns, as the Watchlist's sound); returns its handle.
-- A channel the client refuses with an error plays on the default instead (docs/forever-api-notes.md, Sounds); a
-- channel it takes but that is muted stays silent, as the player set it
function FM.PlaySoundKey(key, default, channel)
    local id = type(SOUNDKIT) == "table" and SOUNDKIT[FM.SoundKit(key, default)]
    if type(id) ~= "number" or not PlaySound then return nil end
    if type(channel) == "string" then
        local ok, _, handle = pcall(PlaySound, id, channel)
        if ok then return handle end
    end
    local ok, _, handle = pcall(PlaySound, id)
    return ok and handle or nil
end

-- Play a sound once to hear it (the settings' sound pickers and their play buttons): a preview still playing stops
-- first
local previewHandle
function FM.PreviewSound(key, default, channel)
    if previewHandle and StopSound then pcall(StopSound, previewHandle) end
    previewHandle = FM.PlaySoundKey(key, default, channel)
end

---------------------------------------------------------------- the text on the screen

local box

-- A number of the screen's layout, or nil when the client gives none yet
local function ScreenNumber(value)
    if type(value) ~= "number" or FM.IsSecret(value) or value <= 0 then return nil end
    return value
end

-- Fade the box out by its age, then hide it
local function Fade(self)
    local age = GetTime() - (self.at or 0)
    if age >= SHOW_SECONDS + FADE_SECONDS then
        self:Hide()
    elseif age > SHOW_SECONDS then
        self:SetAlpha(1 - (age - SHOW_SECONDS) / FADE_SECONDS)
    end
end

local function Create()
    box = CreateFrame("Frame", "ForeverMarketWatchAlert", UIParent, "TooltipBackdropTemplate")
    if FM.OpaqueBack then FM.OpaqueBack(box) end
    box:SetFrameStrata("HIGH")
    box:EnableMouse(false) -- in the middle of the screen: clicks go to the world under it
    box:SetSize(200, 40)
    box:Hide()
    if box.SetBackdropColor then box:SetBackdropColor(BACKGROUND[1], BACKGROUND[2], BACKGROUND[3], BACKGROUND[4]) end
    box.text = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    box.text:SetPoint("CENTER")
    box.text:SetJustifyH("CENTER")
    box.text:SetWordWrap(true)
    box:SetScript("OnUpdate", Fade)
    return box
end

-- Show a text in the box for about 6 s, sized to it and placed under Camp Features' alerts
local function ShowText(text)
    local b = box or Create()
    local screenWidth = ScreenNumber(UIParent:GetWidth())
    local most = screenWidth and screenWidth > 2 * SCREEN_MARGIN and math_min(MAX_TEXT_WIDTH, screenWidth - SCREEN_MARGIN)
        or MAX_TEXT_WIDTH
    b.text:SetWidth(0)
    b.text:SetText(text)
    -- a little room so the measured line never wraps
    local width = math_ceil(math_min(ScreenNumber(b.text:GetUnboundedStringWidth()) or most, most)) + 2
    b.text:SetWidth(width)
    local height = math_ceil(ScreenNumber(b.text:GetStringHeight()) or 16)
    b:SetSize(width + 2 * PADDING_X, height + 2 * PADDING_Y)
    local screenHeight = ScreenNumber(UIParent:GetHeight())
    b:ClearAllPoints()
    b:SetPoint("TOP", UIParent, "CENTER", 0, (screenHeight and screenHeight / 4 or FALLBACK_QUARTER) - UNDER_CAMP)
    b.at = GetTime()
    b:SetAlpha(1)
    b:Show()
end

-- The text of the box while it shows, else nil (tests/foreverfreemarket/watchalert_test.lua)
function FM.WatchAlertText()
    return box and box:IsShown() and box.text:GetText() or nil
end

---------------------------------------------------------------- a notification

-- One notification: the text on the screen, the sound and the taskbar flash, each as its setting says now. text nil:
-- the sound and the flash only
function FM.WatchAlert(text)
    local s = FM.GetSettings()
    if s.watchText ~= false and type(text) == "string" and text ~= "" then ShowText(text) end
    if s.watchSound ~= false then FM.PlaySoundKey(s.watchSoundKit, FM.DEFAULTS.watchSoundKit) end
    if s.watchFlash == true and FlashClientIcon then pcall(FlashClientIcon) end
end

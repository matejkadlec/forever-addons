-- Jim's Forever AddOns: the settings code every first-party Forever AddOn shares (FRV-575, designed in FRV-561)
--
-- Every first-party AddOn carries an identical copy of this file right after JimsForeverAddOns.lua in its .toc. The
-- copies meet in the global table JimsForeverAddOns as that file's do: the newest copy present runs, also for the
-- settings an older copy declared before it. tests/jimsforeveraddons/copies_test.lua fails when the copies differ.
--
-- An AddOn declares its settings once and gets from here:
--   * the sets: "All characters" is the AddOn's saved table as it always was; a character's own set is a whole copy of
--     it in the same table (saved.characters["First Surname"]). A character uses its own set when it has one, else All
--     characters
--   * the check of every value, saved or typed, and what Defaults resets
--   * the header of its settings page: title, version, description, Defaults, "Settings for" and the scrolling body
--   * the tooltips of its controls
--
--   local settings = JimsForeverAddOns:NewSettings({
--       addon = addonName, name = "Spell Timers", title = "Forever Spell Timers", prefix = "FST",
--       description = "One line under the title", GetNote = function() return "an orange line under it, or nil" end,
--       list = {
--           { path = "enabled", kind = "boolean", default = true, label = "Enable ...", isSwitch = true },
--           { path = "bars.width", kind = "number", default = 200, min = 60, max = 400, step = 1, label = "Width" },
--           { path = "mode", kind = "choice", default = "a", choices = { { value = "a", name = "A" } }, label = "Mode" },
--           { path = "color", kind = "color", default = { r = 1, g = 1, b = 1 }, label = "Color" },
--           { path = "font", kind = "string", default = "...", label = "Font", Format = function(value) ... end }
--       },
--       OnChange = function() end,  -- the set in use changed as a whole: apply all of it
--       OnRefresh = function() end  -- the page shows something else: fill its controls again
--   })
--   settings:Load(MySavedTable)     -- at the AddOn's ADDON_LOADED, after its own migrations
--   settings:Used()                 -- the table the AddOn plays by
--   settings:Shown()                -- the table the page shows and edits
--   settings:Get(path)              -- one value of it
--   settings:Set(path, value)       -- change the shown set; true when that is the set in use, so the AddOn applies it
--   settings:SetUsed(path, value)   -- the same for the set in use (slash commands)
--
-- What an AddOn saves besides its declared settings (window places, logs) stays in its saved table, one for the
-- account: a character's set holds none of it, and neither does Defaults touch it.
--
-- A change of this file raises VERSION and goes into every copy. Every version keeps the fields of the objects that
-- NewSettings returns, the shape of saved.characters and that of JimsForeverAddOnsDB.characters.

local addonName = ...

-- Raise on every change of this file: the newest copy present runs
local VERSION = 1

local JFA = _G.JimsForeverAddOns
if type(JFA) ~= "table" then
    JFA = {}
    _G.JimsForeverAddOns = JFA
end

JFA.settingsCarriers = JFA.settingsCarriers or {}
JFA.settingsCarriers[addonName] = VERSION

-- An older copy, or another one of the same version, steps aside
if (tonumber(JFA.settingsVersion) or 0) >= VERSION then
    return
end
JFA.settingsVersion = VERSION

-- The methods of every AddOn's settings: one table for all copies, so an object an older copy made gets the newest ones
JFA.SettingsMixin = JFA.SettingsMixin or {}
JFA.settingsMeta = JFA.settingsMeta or { __index = JFA.SettingsMixin }
JFA.settingsObjects = JFA.settingsObjects or {}
-- Every character seen on the account: ["First Surname"] = { class, guid, seen (time), former = { [old name] = true } }
JFA.characters = JFA.characters or {}

local Settings = JFA.SettingsMixin

local ALL = "*" -- the key of "All characters"; no character has such a name
local ALL_NAME = "All characters"
local LINK = "addon:JimsForeverAddOns:undo:"
local WHITE, GREY, ORANGE, YELLOW, RED = "|cFFFFFFFF", "|cFF909090", "|cFFFF8000", "|cFFFFFF00", "|cFFFF0000"

-- The header's geometry; one more line under the description makes it HEADER_LINE higher
local HEADER_HEIGHT = 52
local HEADER_LINE = 18
local CONTENT_WIDTH = 649 -- the canvas less the scroll bar, until the scroll frame has its size
local MENU_HEIGHT = 300   -- a longer list of characters scrolls

--------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------

local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) == true
end

local function Copy(value)
    if type(value) ~= "table" then
        return value
    end
    local copy = {}
    for key, part in pairs(value) do
        copy[key] = Copy(part)
    end
    return copy
end

-- The value at a setting's place in a set, nil when a table on the way is missing
local function Read(set, entry)
    for _, key in ipairs(entry.keys) do
        if type(set) ~= "table" then
            return nil
        end
        set = set[key]
    end
    return set
end

local function Write(set, entry, value)
    local last = #entry.keys
    for index = 1, last - 1 do
        local key = entry.keys[index]
        if type(set[key]) ~= "table" then
            set[key] = {}
        end
        set = set[key]
    end
    set[entry.keys[last]] = value
end

-- Ask in Blizzard's own dialog
local function Ask(text, acceptText, callback)
    if StaticPopup_ShowCustomGenericConfirmation then
        StaticPopup_ShowCustomGenericConfirmation({
            text = (text:gsub("%%", "%%%%")), -- the dialog formats its text
            callback = callback,
            acceptText = acceptText,
            cancelText = "Cancel",
            referenceKey = "JimsForeverSettings"
        })
    end
end

--------------------------------------------------------------------------------
-- Values
--------------------------------------------------------------------------------

local function IsNumber(value)
    return type(value) == "number" and value == value -- not NaN
end

-- Per kind: the value brought into its range and copied, nil when it is none of that kind
local CHECKS = {
    boolean = function(_, value)
        if type(value) == "boolean" then
            return value
        end
    end,
    number = function(entry, value)
        value = tonumber(value)
        if not IsNumber(value) then
            return nil
        end
        local step = entry.step or 1
        value = math.max(entry.min, math.min(entry.max, value))
        return math.max(entry.min, math.min(entry.max, math.floor(value / step + 0.5) * step))
    end,
    choice = function(entry, value)
        for _, choice in ipairs(entry.choices) do
            if choice.value == value then
                return value
            end
        end
    end,
    color = function(_, value)
        if type(value) ~= "table" then
            return nil
        end
        local color = {}
        for _, channel in ipairs({ "r", "g", "b" }) do
            if not IsNumber(value[channel]) then
                return nil
            end
            color[channel] = math.max(0, math.min(1, value[channel]))
        end
        return color
    end,
    string = function(_, value)
        if type(value) == "string" and value ~= "" then
            return value
        end
    end
}

-- Whether two valid values of a setting are the same; a color as the color picker rounds it
local function IsSame(entry, a, b)
    if entry.kind ~= "color" or type(a) ~= "table" or type(b) ~= "table" then
        return a == b
    end
    for _, channel in ipairs({ "r", "g", "b" }) do
        if math.floor(a[channel] * 255 + 0.5) ~= math.floor(b[channel] * 255 + 0.5) then
            return false
        end
    end
    return true
end

-- The declaration of a setting; a path that is not declared is a mistake in the AddOn's code
function Settings:GetEntry(path)
    local entry = self.byPath[path]
    if not entry then
        error("no setting \"" .. tostring(path) .. "\" is declared for " .. tostring(self.def.addon), 2)
    end
    return entry
end

-- A value checked for a setting: brought into its range, nil when it is not valid
function Settings:Check(path, value)
    local entry = self:GetEntry(path)
    return CHECKS[entry.kind](entry, value)
end

-- A copy of a setting's default
function Settings:GetDefault(path)
    return Copy(self:GetEntry(path).default)
end

-- A value as words, for tooltips
function Settings:Describe(path, value)
    local entry = self:GetEntry(path)
    if entry.Format then
        return entry.Format(value)
    elseif entry.kind == "boolean" then
        return value and "on" or "off"
    elseif entry.kind == "choice" then
        for _, choice in ipairs(entry.choices) do
            if choice.value == value then
                return choice.name
            end
        end
    elseif entry.kind == "color" then
        -- a small square in the color
        return string.format("|TInterface\\Buttons\\WHITE8X8:12:12:0:0:8:8:0:8:0:8:%d:%d:%d|t",
            math.floor(value.r * 255 + 0.5), math.floor(value.g * 255 + 0.5), math.floor(value.b * 255 + 0.5))
    end
    return tostring(value) .. (entry.unit or "")
end

--------------------------------------------------------------------------------
-- The characters of the account
--------------------------------------------------------------------------------

-- The playing character's name: "First Surname" while the client keeps those unique in the region, else "Name - Realm";
-- nil while the client does not tell it. isFinal: take what there is (at login a missing surname will not come any more)
local function ReadPlayingName(isFinal)
    if not UnitNameUnmodified then
        return nil
    end
    local name, surname = UnitNameUnmodified("player")
    if IsSecret(name) or IsSecret(surname) or type(name) ~= "string" or name == "" or name == UNKNOWNOBJECT then
        return nil
    end
    if RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() then
        if type(surname) == "string" and surname ~= "" then
            return name .. " " .. surname
        end
        return isFinal and name or nil
    end
    local realm = GetRealmName and GetRealmName()
    if type(realm) == "string" and realm ~= "" then
        return name .. " - " .. realm
    end
    return isFinal and name or nil
end

function JFA:GetPlayingName()
    if not self.playingName then
        self.playingName = ReadPlayingName(false)
    end
    return self.playingName
end

local function SeenAt(info)
    return tonumber(info.seen) or 0
end

-- Take the characters of one saved copy of JimsForeverAddOnsDB over: per character the entry seen last wins, so an
-- AddOn that was disabled for a while neither drops a character nor brings an old entry back
function JFA:MergeCharacters(saved)
    if type(saved) ~= "table" then
        return
    end
    for name, info in pairs(saved) do
        if type(name) == "string" and type(info) == "table" then
            local known = self.characters[name]
            if not known or SeenAt(info) > SeenAt(known) then
                self.characters[name] = info
            end
        end
    end
end

-- A character that was renamed is in the list twice, with one GUID: the name seen last stays and remembers the others
function JFA:JoinRenamedCharacters()
    local newest = {} -- [GUID] = the name seen last
    for name, info in pairs(self.characters) do
        if type(info.guid) == "string" then
            local other = newest[info.guid]
            if not other or SeenAt(info) > SeenAt(self.characters[other]) then
                newest[info.guid] = name
            end
        end
    end
    for name, info in pairs(self.characters) do
        local current = type(info.guid) == "string" and newest[info.guid]
        if current and current ~= name then
            local target = self.characters[current]
            target.former = type(target.former) == "table" and target.former or {}
            target.former[name] = true
            for old in pairs(type(info.former) == "table" and info.former or {}) do
                target.former[old] = true
            end
            target.former[current] = nil
            self.characters[name] = nil
        end
    end
end

-- The playing character is known from now on, and the list is saved with every AddOn that carries this file
function JFA:RegisterPlayingCharacter()
    self.playingName = self.playingName or ReadPlayingName(true)
    if self.playingName then
        local info = self.characters[self.playingName] or {}
        local _, class = UnitClass("player")
        local guid = UnitGUID and UnitGUID("player")
        if not IsSecret(class) and type(class) == "string" then
            info.class = class
        end
        if not IsSecret(guid) and type(guid) == "string" then
            info.guid = guid
        end
        info.seen = time()
        self.characters[self.playingName] = info
        self:JoinRenamedCharacters()
    end
    if self.db then
        self.db.characters = self.characters
    end
end

--------------------------------------------------------------------------------
-- Declaring and loading
--------------------------------------------------------------------------------

-- An AddOn's settings, declared as the head of this file shows
function JFA:NewSettings(def)
    local settings = setmetatable({ def = def, byPath = {}, saved = {} }, self.settingsMeta)
    for _, entry in ipairs(def.list) do
        entry.keys = {}
        for key in entry.path:gmatch("[^.]+") do
            entry.keys[#entry.keys + 1] = key
        end
        settings.byPath[entry.path] = entry
    end
    self.settingsObjects[def.addon] = settings
    return settings
end

-- Check a set in place: a value that is not valid gets its default; one that is missing gets the default too, in a
-- character's set the value of All characters (a setting that a later version added)
function Settings:CleanSet(set)
    for _, entry in ipairs(self.def.list) do
        local value = Read(set, entry)
        if value == nil and set ~= self.saved then
            value = Read(self.saved, entry)
        end
        value = CHECKS[entry.kind](entry, value)
        if value == nil then
            value = Copy(entry.default)
        end
        Write(set, entry, value)
    end
end

-- Take the AddOn's saved table over, checked in place
function Settings:Load(saved)
    self.saved = saved
    self:CleanSet(saved)
    if type(saved.characters) ~= "table" then
        saved.characters = nil
        return
    end
    for name, set in pairs(saved.characters) do
        if type(name) == "string" and name ~= ALL and type(set) == "table" then
            self:CleanSet(set)
        else
            saved.characters[name] = nil
        end
    end
end

-- Move the sets of renamed characters to their new names; an old name that another character has now stays its own
function Settings:MoveRenamedSets()
    local sets = self.saved.characters
    for name, info in pairs(sets and JFA.characters or {}) do
        for old in pairs(type(info.former) == "table" and info.former or {}) do
            if sets[old] and not sets[name] and not JFA.characters[old] then
                sets[name], sets[old] = sets[old], nil
            end
        end
    end
end

--------------------------------------------------------------------------------
-- The sets
--------------------------------------------------------------------------------

-- A set by its key: ALL or a character's name; nil when the character has none of its own
function Settings:GetSet(key)
    if key == ALL then
        return self.saved
    end
    return self.saved.characters and self.saved.characters[key]
end

function Settings:GetUsedKey()
    local name = JFA:GetPlayingName()
    return name and self:GetSet(name) and name or ALL
end

-- The table the AddOn plays by: the playing character's own set, else All characters
function Settings:Used()
    return self:GetSet(self:GetUsedKey())
end

-- What the page shows: the set picked in "Settings for", the one in use until then and each time the page opens
function Settings:GetShownKey()
    return self.shownKey and self:GetSet(self.shownKey) and self.shownKey or self:GetUsedKey()
end

function Settings:Shown()
    return self:GetSet(self:GetShownKey())
end

function Settings:IsUsedShown()
    return self:GetShownKey() == self:GetUsedKey()
end

local function SetName(key)
    return key == ALL and ALL_NAME or key
end

-- A set changed as a whole: the AddOn applies it when it is the one in use, the page fills its controls again
function Settings:OnSetChanged(key)
    if key == self:GetUsedKey() and self.def.OnChange then
        self.def.OnChange()
    end
    self:Refresh()
end

-- The page shows another set or other values
function Settings:Refresh()
    self:RefreshHeader()
    if self.def.OnRefresh then
        self.def.OnRefresh()
    end
end

-- A setting's value in the shown set
function Settings:Get(path)
    return Read(self:Shown(), self:GetEntry(path))
end

-- Change one setting of a set; false when the value is not valid or the set is gone, else whether the set is the one
-- in use
function Settings:Change(key, path, value)
    local set = self:GetSet(key)
    value = self:Check(path, value)
    if value == nil or not set then
        return false
    end
    Write(set, self:GetEntry(path), value)
    return key == self:GetUsedKey()
end

function Settings:Set(path, value)
    return self:Change(self:GetShownKey(), path, value)
end

function Settings:SetUsed(path, value)
    return self:Change(self:GetUsedKey(), path, value)
end

-- Give a character its own set, a whole copy of All characters
function Settings:CreateSet(name)
    if self:GetSet(name) then
        return
    end
    local set = {}
    for _, entry in ipairs(self.def.list) do
        Write(set, entry, Copy(Read(self.saved, entry)))
    end
    self.saved.characters = self.saved.characters or {}
    self.saved.characters[name] = set
end

-- Delete a character's own set: it uses All characters again
function Settings:RemoveSet(name)
    if name == ALL or not self:GetSet(name) then
        return
    end
    local wasUsed = self:GetUsedKey() == name
    self.saved.characters[name] = nil
    if next(self.saved.characters) == nil then
        self.saved.characters = nil
    end
    if self.shownKey == name then
        self.shownKey = nil
    end
    self:OnSetChanged(wasUsed and ALL or name)
end

-- Every character that can have a set, the playing one first, then by name
function Settings:ListCharacters()
    local list, seen = {}, {}
    local playing = JFA:GetPlayingName()
    local function Add(name)
        if name ~= playing and not seen[name] then
            seen[name] = true
            list[#list + 1] = name
        end
    end
    for name in pairs(JFA.characters) do
        Add(name)
    end
    for name in pairs(self.saved.characters or {}) do
        Add(name)
    end
    table.sort(list)
    if playing then
        table.insert(list, 1, playing)
    end
    return list
end

--------------------------------------------------------------------------------
-- Defaults and the way back
--------------------------------------------------------------------------------

-- part: what a reset covers, { name = "Unsealed Wrath settings", Includes = function(entry) ... end }; nil: every
-- setting. The Enable switch is never part of it
local function IsPartOf(part, entry)
    return not entry.isSwitch and (not part or not part.Includes or part.Includes(entry))
end

function Settings:PartName(part)
    return part and part.name or self.def.name .. " settings"
end

-- How many settings of a set differ from their defaults, and how many there are
function Settings:CountChanged(key, part)
    local changed, count = 0, 0
    local set = self:GetSet(key)
    for _, entry in ipairs(self.def.list) do
        if IsPartOf(part, entry) then
            count = count + 1
            if not IsSame(entry, Read(set, entry), entry.default) then
                changed = changed + 1
            end
        end
    end
    return changed, count
end

-- A chat line in the AddOn's own style
function Settings:Print(text)
    print(string.format("%s[%s] %s%s|r", ORANGE, self.def.prefix, YELLOW, text))
end

-- Put a set back to the defaults; the values it had are kept until the next /reload, and the chat line offers them
function Settings:ResetSet(key, part)
    local set = self:GetSet(key)
    local values = {}
    for _, entry in ipairs(self.def.list) do
        if IsPartOf(part, entry) then
            values[entry.path] = Read(set, entry)
            Write(set, entry, Copy(entry.default))
        end
    end
    self.undoCount = (self.undoCount or 0) + 1
    self.undo = { key = key, values = values, id = self.undoCount }
    self:OnSetChanged(key)
    self:Print(string.format("%s: %s reset to the defaults. %s|H%s%s:%d|h[Undo]|h", SetName(key), self:PartName(part),
        ORANGE, LINK, self.def.addon, self.undoCount))
end

-- Bring back what the last reset took; id: that of the clicked line, an older one brings nothing back
function Settings:Undo(id)
    local undo = self.undo
    local set = undo and undo.id == id and self:GetSet(undo.key)
    if not set then
        print(string.format("%s[%s] %sFailed to undo. Only the last reset since the game loaded can be undone|r", ORANGE,
            self.def.prefix, RED))
        return
    end
    self.undo = nil
    for path, value in pairs(undo.values) do
        Write(set, self:GetEntry(path), value)
    end
    self:OnSetChanged(undo.key)
    self:Print(SetName(undo.key) .. ": the settings from before the reset are back.")
end

-- Ask before the shown set goes back to the defaults
function Settings:AskReset(part)
    local key = self:GetShownKey()
    local changed, count = self:CountChanged(key, part)
    if changed == 0 then
        self:Print(string.format("%s: %s are at their defaults already.", SetName(key), self:PartName(part)))
        return
    end
    Ask(string.format("Reset the %s of %s?\n\n%d of %d differ from the defaults.", self:PartName(part), SetName(key),
        changed, count), "Reset", function()
        if self:GetSet(key) then
            self:ResetSet(key, part)
        end
    end)
end

-- The page's Defaults button. An AddOn that offers a choice (this tab, every tab) names the parts in def.GetResetParts
function Settings:OnDefaultsClick(owner)
    local parts = self.def.GetResetParts and self.def.GetResetParts()
    if not (parts and #parts > 1 and MenuUtil and MenuUtil.CreateContextMenu) then
        self:AskReset(parts and parts[1])
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Defaults")
        for _, part in ipairs(parts) do
            root:CreateButton(part.label or part.name, function()
                self:AskReset(part)
            end)
        end
    end)
end

-- The game's own "Defaults" for all settings, which has asked already: the playing character's set
function Settings:OnGameDefaults()
    local key = self:GetUsedKey()
    if self:CountChanged(key) > 0 then
        self:ResetSet(key)
    end
end

-- A click on a chat line's [Undo]
function JFA:OnSettingsLinkClicked(link)
    if type(link) ~= "string" or link:sub(1, #LINK) ~= LINK then
        return
    end
    local addon, id = link:sub(#LINK + 1):match("^(.-):(%d+)$")
    local settings = addon and self.settingsObjects[addon]
    if settings then
        settings:Undo(tonumber(id))
    end
end

--------------------------------------------------------------------------------
-- The page's header
--------------------------------------------------------------------------------

-- Pick a set in "Settings for"; a character without its own is asked for first
function Settings:Pick(key)
    if self:GetSet(key) then
        self.shownKey = key
        self:Refresh()
        return
    end
    Ask(string.format("%s uses the %s settings of %s.\n\nGive it its own, starting as a copy of them?", key, self.def.name,
        ALL_NAME), "Create", function()
        self:CreateSet(key)
        self.shownKey = key
        self:Refresh()
    end)
end

function Settings:AskRemove(name)
    Ask(string.format("Remove the %s settings of %s?\n\nThe character uses %s again.", self.def.name, name, ALL_NAME),
        "Remove", function()
            self:RemoveSet(name)
        end)
end

-- The menu of "Settings for": white has its own set, grey uses All characters
function Settings:FillMenu(root)
    local function IsShown(key)
        return self:GetShownKey() == key
    end
    local function Pick(key)
        self:Pick(key)
    end
    root:CreateRadio(ALL_NAME, IsShown, Pick, ALL)
    local playing = JFA:GetPlayingName()
    for _, name in ipairs(self:ListCharacters()) do
        root:CreateRadio((self:GetSet(name) and WHITE or GREY) .. name .. (name == playing and " (playing)" or "") .. "|r",
            IsShown, Pick, name)
    end
    local shown = self:GetShownKey()
    if shown ~= ALL then
        root:CreateDivider()
        root:CreateButton("Remove " .. shown .. "'s settings", function()
            self:AskRemove(shown)
        end)
    end
    root:SetScrollMode(MENU_HEIGHT)
end

-- What the orange line says while the page shows another set than the one in use
function Settings:GetEditingLine()
    if self:IsUsedShown() then
        return nil
    end
    return string.format("Editing %s. %s (playing) uses %s.", SetName(self:GetShownKey()), JFA:GetPlayingName() or "Your character",
        self:GetUsedKey() == ALL and ALL_NAME or "its own settings")
end

function Settings:RefreshHeader()
    local header = self.header
    if not header then
        return
    end
    header.dropdown:OverrideText(SetName(self:GetShownKey()))
    local texts = { self.def.GetNote and self.def.GetNote() or nil }
    texts[#texts + 1] = self:GetEditingLine()
    for index, line in ipairs(header.lines) do
        line:SetText(texts[index] or "")
    end
    header.frame:SetHeight(HEADER_HEIGHT + #texts * HEADER_LINE)
end

-- Build the header at the top of a settings page: what the page puts below it is anchored to the returned frame's
-- bottom, which moves with the orange lines. name: the start of its controls' frame names
function Settings:BuildHeader(page, name)
    local frame = CreateFrame("Frame", nil, page)
    frame:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    frame:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)
    frame:SetHeight(HEADER_HEIGHT)

    local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -16)
    title:SetText(self.def.title)
    local version = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    version:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 1)
    version:SetText("v" .. (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(self.def.addon, "Version") or "?"))
    local description = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    description:SetPoint("TOPLEFT", frame, "TOPLEFT", 17, -38)
    description:SetText(self.def.description)
    local lines = {}
    for index = 1, 2 do
        local line = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        line:SetPoint("TOPLEFT", frame, "TOPLEFT", 17, -38 - index * HEADER_LINE)
        line:SetTextColor(1, 0.5, 0.25)
        lines[index] = line
    end

    local dropdown = CreateFrame("DropdownButton", name .. "Character", frame, "WowStyle1DropdownTemplate")
    dropdown:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -12)
    dropdown:SetWidth(170)
    dropdown:SetupMenu(function(_, root)
        self:FillMenu(root)
    end)
    local label = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("RIGHT", dropdown, "LEFT", -6, 0)
    label:SetText("Settings for")
    -- canvas pages get no Blizzard "Defaults" button
    local defaults = CreateFrame("Button", name .. "Defaults", frame, "UIPanelButtonTemplate")
    defaults:SetSize(90, 24)
    defaults:SetPoint("RIGHT", label, "LEFT", -12, 0)
    defaults:SetText("Defaults")
    defaults:SetScript("OnClick", function(button)
        self:OnDefaultsClick(button)
    end)
    self:AddTip(dropdown, {
        title = "Settings for",
        text = "Whose settings this page shows and changes. A character uses its own settings when it has some, else those "
            .. "of All characters. White: has its own. Grey: uses All characters; pick it to give it its own."
    })
    self:AddTip(defaults, {
        title = "Defaults",
        text = "Puts the settings shown back to their defaults, after you confirm it. The switch that enables the AddOn, "
            .. "saved data and the places of windows stay."
    })

    self.header = { frame = frame, lines = lines, dropdown = dropdown, defaults = defaults }
    -- the next time the page opens it shows the set in use again
    page:HookScript("OnHide", function()
        self.shownKey = nil
        self:RefreshHeader()
    end)
    self:RefreshHeader()
    return frame
end

-- A scrolling body under the header, offset lower than its bottom, which shows a scroll bar only when its content is
-- higher than the page; returns the scroll frame and its content, whose height the page sets
function Settings:CreateBody(page, name, offset)
    local scroll = CreateFrame("ScrollFrame", name, page, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", self.header.frame, "BOTTOMLEFT", 0, -(offset or 0))
    scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -16, 4)
    if type(scroll.ScrollBar) == "table" and scroll.ScrollBar.SetHideIfUnscrollable then
        scroll.ScrollBar:SetHideIfUnscrollable(true)
    end
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_WIDTH, 1)
    scroll:SetScrollChild(content)
    scroll:HookScript("OnSizeChanged", function(_, width)
        if type(width) == "number" and width > 0 then
            content:SetWidth(width)
        end
    end)
    return scroll, content
end

--------------------------------------------------------------------------------
-- Tooltips
--------------------------------------------------------------------------------

-- A control's tooltip, also while it is greyed: tip.title (the setting's label without one), tip.text (what it does),
-- the default of tip.path (nil: a control that is no setting) and, last, tip.GetReason() (why it is greyed, or nil).
-- Hooked: some templates have scripts of their own
function Settings:AddTip(frame, tip)
    frame:HookScript("OnEnter", function(owner)
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        GameTooltip:SetText(tip.title or self:GetEntry(tip.path).label)
        GameTooltip:AddLine(tip.text, 1, 1, 1, true)
        if tip.path then
            GameTooltip:AddLine("Default: " .. self:Describe(tip.path, self:GetEntry(tip.path).default), 1, 0.82, 0)
        end
        local reason = tip.GetReason and tip.GetReason()
        if reason then
            GameTooltip:AddLine(reason, 0.5, 0.5, 0.5, true)
        end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    if frame.SetMotionScriptsWhileDisabled then
        frame:SetMotionScriptsWhileDisabled(true)
    end
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

function JFA:OnSettingsEvent(event)
    if event == "ADDON_LOADED" then
        -- the client has just read one AddOn's saved copy into the global (another AddOn's leaves the last one there)
        local saved = _G.JimsForeverAddOnsDB
        self:MergeCharacters(type(saved) == "table" and saved.characters)
    elseif event == "PLAYER_LOGIN" then
        self.settingsFrame:UnregisterEvent("ADDON_LOADED")
        local before = {}
        for addon, settings in pairs(self.settingsObjects) do
            before[addon] = settings:Used()
        end
        self:RegisterPlayingCharacter()
        for addon, settings in pairs(self.settingsObjects) do
            settings:MoveRenamedSets()
            -- another set than at load: a renamed character's, or the client told the name only now
            if settings:Used() ~= before[addon] then
                settings:OnSetChanged(settings:GetUsedKey())
            end
        end
    end
end

-- One event frame for all copies, made after the one of JimsForeverAddOns.lua: at login that file has the shared saved
-- table ready (JFA.db) before this one puts the characters into it
JFA.settingsFrame = JFA.settingsFrame or CreateFrame("Frame")
JFA.settingsFrame:RegisterEvent("ADDON_LOADED")
JFA.settingsFrame:RegisterEvent("PLAYER_LOGIN")
JFA.settingsFrame:SetScript("OnEvent", function(_, event)
    JFA:OnSettingsEvent(event)
end)

-- Clicks of addon: links reach every "SetItemRef" callback, one per owner; JimsForeverAddOns.lua has its own
if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("SetItemRef", function(_, link)
        JFA:OnSettingsLinkClicked(link)
    end, JFA.SettingsMixin)
end

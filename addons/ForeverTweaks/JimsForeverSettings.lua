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
--   * the header of its settings page: title, version, description, Defaults, "Settings for", Import and Export and the
--     scrolling body
--   * import and export: from and to another character, or as a text for another account (FRV-576)
--   * the tooltips of its controls
--
--   local settings = JimsForeverAddOns:NewSettings({
--       addon = addonName, name = "Spell Timers", title = "Forever Spell Timers", prefix = "FST",
--       description = "One line under the title", GetNote = function() return "an orange line under it, or nil" end,
--       list = {
--           { path = "enabled", kind = "boolean", default = true, label = "Enable ...", isSwitch = true },
--           { path = "bars.width", kind = "number", default = 200, min = 60, max = 400, step = 1, label = "Width",
--               group = "Bars" }, -- group: said before the label where all settings are listed (an import)
--           { path = "mode", kind = "choice", default = "a", choices = { { value = "a", name = "A" } }, label = "Mode" },
--           { path = "color", kind = "color", default = { r = 1, g = 1, b = 1 }, label = "Color" },
--           { path = "font", kind = "string", default = "...", label = "Font", Format = function(value) ... end }
--       },
--       hasTransfer = true,        -- Import and Export in the header: for a page of about 10 settings or more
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
local VERSION = 2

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
local TRANSFER_ROOM = 14 -- higher with the buttons Import and Export under "Settings for"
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

-- A text from outside is no value with markup or a line break in it, nor a very long one
local MAX_STRING = 255
local function IsPlainText(value)
    return #value <= MAX_STRING and not value:find("[|\r\n]")
end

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
    -- what could be undone is gone with the set: it must not reach one made later for the same character
    if self.undo and self.undo.key == name then
        self.undo = nil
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

-- The chat link that brings back what the last change of a whole set took
function Settings:UndoLink()
    return string.format("%s|H%s%s:%d|h[Undo]|h", ORANGE, LINK, self.def.addon, self.undoCount)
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
    self:Print(string.format("%s: %s reset to the defaults. %s", SetName(key), self:PartName(part), self:UndoLink()))
end

-- Bring back what the last reset, import or copy took; id: that of the clicked line, an older one brings nothing back
function Settings:Undo(id)
    local undo = self.undo
    local set = undo and undo.id == id and self:GetSet(undo.key)
    if not set then
        print(string.format("%s[%s] %sFailed to undo. Only the last change since the game loaded can be undone|r", ORANGE,
            self.def.prefix, RED))
        return
    end
    self.undo = nil
    if undo.isNew then
        -- the import made the set: the character uses All characters again
        self:RemoveSet(undo.key)
        self:Print(undo.key .. " uses the settings of " .. ALL_NAME .. " again.")
        return
    end
    for path, value in pairs(undo.values) do
        Write(set, self:GetEntry(path), value)
    end
    self:OnSetChanged(undo.key)
    self:Print(SetName(undo.key) .. ": the settings from before are back.")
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
        -- asked twice and accepted twice: the second one must not replace the values that Undo brings back
        if self:GetSet(key) and self:CountChanged(key, part) > 0 then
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
        -- the page may be closed by now: then it opens on the set in use as always
        if not self.page or self.page:IsVisible() then
            self.shownKey = key
        end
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
    header.frame:SetHeight(HEADER_HEIGHT + math.max(#texts * HEADER_LINE, header.hasTransfer and TRANSFER_ROOM or 0))
end

-- The AddOn's version from its .toc
function Settings:GetVersion()
    return C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(self.def.addon, "Version") or "?"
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
    version:SetText("v" .. self:GetVersion())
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

    local hasTransfer = self.def.hasTransfer and MenuUtil ~= nil and MenuUtil.CreateContextMenu ~= nil
    if hasTransfer then
        -- a long description ends before them
        description:SetPoint("RIGHT", self:AddTransferButtons(frame, name), "LEFT", -8, 0)
        description:SetJustifyH("LEFT")
        description:SetWordWrap(false)
    end

    self.page = page
    self.header = { frame = frame, lines = lines, dropdown = dropdown, defaults = defaults, hasTransfer = hasTransfer }
    -- the next time the page opens it shows the set in use again
    page:HookScript("OnHide", function()
        self.shownKey = nil
        self:RefreshHeader()
    end)
    self:RefreshHeader()
    return frame
end

-- The menu buttons Import and Export of the header; returns the left one
function Settings:AddTransferButtons(frame, name)
    local function MenuButton(text, x, Fill, tip)
        local button = CreateFrame("Button", name .. text, frame, "UIPanelButtonTemplate")
        button:SetSize(82, 22)
        button:SetPoint("TOPRIGHT", frame, "TOPRIGHT", x, -40)
        button:SetText(text)
        button:SetScript("OnClick", function(owner)
            MenuUtil.CreateContextMenu(owner, function(_, root)
                Fill(self, root)
            end)
        end)
        self:AddTip(button, { title = text, text = tip })
        return button
    end
    local import = MenuButton("Import", -104, self.FillImportMenu, "Takes the settings of another character, or those of a text exported "
        .. "before, also on another account. You see what would change before anything does.")
    MenuButton("Export", -16, self.FillExportMenu, "Copies the settings shown to another character, or makes a text of them "
        .. "for another account or player.")
    return import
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
-- Import and export: the text (FRV-576)
--------------------------------------------------------------------------------

-- What an export holds: { format, from = "Elfiehu Ntress", date = "2026-12-23", addons = { [folder] = { version,
-- settings = { [path] = value } } } }. Compact: "!JFA<format>!<folder, or * for several>!" and the table as CBOR,
-- Deflate, Base64, the way Blizzard's Cooldown Viewer writes its layouts; readable: the same table as JSON

-- Raise when a change makes texts that older code would read wrongly
local FORMAT = 1
local SEVERAL = "*"
local MAX_TEXT = 200000 -- longer than every export of ours: nothing else is worth reading
local MAX_DEPTH = 20    -- of the tables in a JSON text

-- Texts that came from outside: no color codes, links or pictures in them, and none longer than a line
local function Plain(value)
    value = tostring(value):gsub("|", "||"):gsub("%c", " ")
    return #value > 80 and value:sub(1, 77) .. "..." or value
end

local function Quote(text)
    return '"' .. text:gsub('[%c"\\]', function(char)
        return string.format("\\u%04x", char:byte())
    end) .. '"'
end

-- A number that reads back as the same number
local function NumberText(value)
    local text = string.format("%.14g", value)
    return tonumber(text) == value and text or string.format("%.17g", value)
end

-- A table as JSON, one value per line and sorted, so a player can read and edit it; colors on one line
local function WriteJSON(value, indent)
    if type(value) == "string" then
        return Quote(value)
    elseif type(value) == "number" then
        return NumberText(value)
    elseif type(value) ~= "table" then
        return tostring(value)
    end
    local keys, isFlat = {}, value.r ~= nil
    for key in pairs(value) do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    local inner = isFlat and "" or indent .. "  "
    for index, key in ipairs(keys) do
        keys[index] = inner .. Quote(key) .. ": " .. WriteJSON(value[key], inner)
    end
    if isFlat then
        return "{ " .. table.concat(keys, ", ") .. " }"
    end
    return "{\n" .. table.concat(keys, ",\n") .. "\n" .. indent .. "}"
end

local ESCAPES = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

-- Read a JSON text; an error where it is none
local function ReadJSON(text)
    local at = 1
    local function Skip()
        at = text:find("[^ \t\r\n]", at) or #text + 1
    end
    local function Take(pattern)
        local first, last = text:find("^" .. pattern, at)
        if not first then
            return nil
        end
        at = last + 1
        return text:sub(first, last)
    end
    local function String()
        local parts = {}
        while true do
            local part = Take('[^"\\]+')
            if part then
                parts[#parts + 1] = part
            elseif Take('"') then
                return table.concat(parts)
            elseif Take("\\u") then
                local code = tonumber(Take("%x%x%x%x") or error("escape"), 16)
                -- as UTF-8
                if code < 0x80 then
                    parts[#parts + 1] = string.char(code)
                elseif code < 0x800 then
                    parts[#parts + 1] = string.char(0xC0 + math.floor(code / 0x40), 0x80 + code % 0x40)
                else
                    parts[#parts + 1] = string.char(0xE0 + math.floor(code / 0x1000),
                        0x80 + math.floor(code / 0x40) % 0x40, 0x80 + code % 0x40)
                end
            else
                local escape = (Take("\\.") or error("string")):sub(2)
                parts[#parts + 1] = ESCAPES[escape] or escape
            end
        end
    end
    local Value
    local function List(close, depth, ReadKey)
        local result, index = {}, 0
        Skip()
        if Take(close) then
            return result
        end
        repeat
            index = index + 1
            Skip()
            local key = ReadKey and ReadKey() or index
            result[key] = Value(depth + 1)
            Skip()
        until not Take(",")
        return Take(close) and result or error("list")
    end
    local function Key()
        local key = Take('"') and String() or error("key")
        Skip()
        return Take(":") and key or error("colon")
    end
    function Value(depth)
        if depth > MAX_DEPTH then
            error("depth")
        end
        Skip()
        if Take("{") then
            return List("}", depth, Key)
        elseif Take("%[") then
            return List("%]", depth)
        elseif Take('"') then
            return String()
        elseif Take("true") then
            return true
        elseif Take("false") then
            return false
        elseif Take("null") then
            return nil
        end
        return tonumber(Take("-?%d+%.?%d*[eE]?[+-]?%d*") or error("value")) or error("number")
    end
    local value = Value(1)
    Skip()
    return at > #text and value or error("rest")
end

-- The client's functions for the compact string; without them the readable text is the one format
local function HasEncoders()
    return type(C_EncodingUtil) == "table" and C_EncodingUtil.SerializeCBOR ~= nil and C_EncodingUtil.DeserializeCBOR ~= nil
        and C_EncodingUtil.CompressString ~= nil and C_EncodingUtil.DecompressString ~= nil
        and C_EncodingUtil.EncodeBase64 ~= nil and C_EncodingUtil.DecodeBase64 ~= nil
end

local function Encode(data)
    return C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(C_EncodingUtil.SerializeCBOR(data)))
end

local function Decode(payload)
    return C_EncodingUtil.DeserializeCBOR(C_EncodingUtil.DecompressString(C_EncodingUtil.DecodeBase64(payload)))
end

-- An AddOn's name for the player, its folder when it is not on the shared settings here
local function AddOnTitle(folder)
    local settings = JFA.settingsObjects[folder]
    return settings and settings.def.title or Plain(folder)
end

-- The AddOns on the shared settings, by name
function JFA:ListSettings()
    local list = {}
    for _, settings in pairs(self.settingsObjects) do
        list[#list + 1] = settings
    end
    table.sort(list, function(a, b) return a.def.name < b.def.name end)
    return list
end

-- A set's declared settings as an export holds them
function Settings:GetPart(key)
    local set = self:GetSet(key)
    local part = { version = self:GetVersion(), settings = {} }
    for _, entry in ipairs(self.def.list) do
        part.settings[entry.path] = Copy(Read(set, entry))
    end
    return part
end

-- The text of an export. list: the settings objects; key: the set, nil: of each AddOn the one in use; nil when the
-- client cannot build it
function JFA:Export(list, key, isReadable)
    local data = { format = FORMAT, date = date("%Y-%m-%d"), addons = {},
        from = key == ALL and ALL_NAME or key or self:GetPlayingName() or "?" }
    for _, settings in ipairs(list) do
        data.addons[settings.def.addon] = settings:GetPart(key or settings:GetUsedKey())
    end
    if isReadable then
        return WriteJSON(data, "")
    end
    local ok, payload = pcall(Encode, data)
    if not ok or type(payload) ~= "string" then
        return nil
    end
    return string.format("!JFA%d!%s!%s", FORMAT, #list == 1 and list[1].def.addon or SEVERAL, payload)
end

local NO_EXPORT = "This is not a settings export."

-- Read a pasted text; returns what an export holds, or nil and what is wrong with it (no text: neither)
function JFA:ReadExport(text)
    text = strtrim(text)
    if text == "" then
        return nil
    elseif #text > MAX_TEXT then
        return nil, NO_EXPORT
    end
    local ok, data
    local format, owner, payload = text:match("^!JFA(%d+)!([^!]*)!(.*)$")
    if format then
        if tonumber(format) > FORMAT then
            return nil, string.format("Made by a newer version: update %s first.",
                owner == SEVERAL and "your AddOns" or AddOnTitle(owner))
        elseif not HasEncoders() then
            return nil, "This client cannot read the compact string. Export it as readable text."
        end
        ok, data = pcall(Decode, (payload:gsub("%s", "")))
        if not ok or type(data) ~= "table" then
            return nil, "The string is damaged or not complete. Copy all of it."
        end
    elseif text:sub(1, 1) == "{" then
        ok, data = pcall(ReadJSON, text)
        if not ok then
            return nil, "The text is damaged or not complete. Copy all of it."
        end
    end
    if type(data) ~= "table" or type(data.format) ~= "number" or type(data.addons) ~= "table" then
        return nil, NO_EXPORT
    elseif data.format > FORMAT then
        return nil, "Made by a newer version: update your AddOns first."
    end
    local addons = {}
    for folder, part in pairs(data.addons) do
        if type(folder) == "string" and type(part) == "table" and type(part.settings) == "table" then
            addons[folder] = { version = Plain(part.version or "?"), settings = part.settings }
        end
    end
    if next(addons) == nil then
        return nil, NO_EXPORT
    end
    return { from = Plain(data.from or "?"), date = Plain(data.date or "?"), addons = addons }
end

--------------------------------------------------------------------------------
-- Import and export: what an import changes
--------------------------------------------------------------------------------

-- The Lua type of a valid value of each kind; what is typed on a page may be a number's text, an export's may not
local KIND_TYPES = { boolean = "boolean", number = "number", color = "table", choice = nil, string = "string" }

-- A setting's label in a list of all of them
local function FullLabel(entry)
    return entry.group and entry.group .. ": " .. entry.label or entry.label
end

-- What the values of an export would change in a set, or in All characters' values for a character without its own:
-- { changes = { { entry, old, new, isClamped } }, same = how many, skipped = { "text" } }. Changes nothing
function Settings:Compare(values, key)
    local set = self:GetSet(key) or self.saved
    local result = { changes = {}, same = 0, skipped = {} }
    for _, entry in ipairs(self.def.list) do
        local value = values[entry.path]
        if value ~= nil then
            local kind = KIND_TYPES[entry.kind]
            local new = nil
            if (not kind or type(value) == kind) and (type(value) ~= "string" or IsPlainText(value)) then
                new = CHECKS[entry.kind](entry, value)
            end
            local old = Read(set, entry)
            if new == nil then
                result.skipped[#result.skipped + 1] = FullLabel(entry) .. " (not valid here)"
            elseif IsSame(entry, old, new) then
                result.same = result.same + 1
            else
                result.changes[#result.changes + 1] = { entry = entry, old = old, new = new,
                    isClamped = not IsSame(entry, value, new) }
            end
        end
    end
    local unknown = {}
    for path in pairs(values) do
        if self.byPath[path] == nil then
            unknown[#unknown + 1] = Plain(path) .. " (not a setting of this version)"
        end
    end
    table.sort(unknown)
    for _, text in ipairs(unknown) do
        result.skipped[#result.skipped + 1] = text
    end
    return result
end

-- Write the changes of a comparison into a set, a new one for a character without its own; what it held is kept until
-- the next /reload. source: whose values these are, for the chat line
function Settings:Apply(key, changes, source)
    local isNew = not self:GetSet(key)
    if #changes == 0 and not isNew then
        return
    end
    if isNew then
        self:CreateSet(key)
    end
    local set, values = self:GetSet(key), {}
    for _, change in ipairs(changes) do
        values[change.entry.path] = Read(set, change.entry)
        Write(set, change.entry, Copy(change.new))
    end
    self.undoCount = (self.undoCount or 0) + 1
    self.undo = { key = key, values = values, id = self.undoCount, isNew = isNew, isImport = true }
    self:OnSetChanged(key)
    self:Print(string.format("%s: %d of the %s changed to those of %s. %s", SetName(key), #changes, self:PartName(),
        source, self:UndoLink()))
end

-- The sets another one can be copied from: those there are, but the shown one
function Settings:ListSources()
    local list, shown = {}, self:GetShownKey()
    if shown ~= ALL then
        list[1] = ALL
    end
    for _, name in ipairs(self:ListCharacters()) do
        if name ~= shown and self:GetSet(name) then
            list[#list + 1] = name
        end
    end
    return list
end

-- The sets the shown one can be copied to: every character's, and All characters
function Settings:ListTargets()
    local list, shown = {}, self:GetShownKey()
    if shown ~= ALL then
        list[1] = ALL
    end
    for _, name in ipairs(self:ListCharacters()) do
        if name ~= shown then
            list[#list + 1] = name
        end
    end
    return list
end

-- Ask before one set is copied over another
function Settings:AskCopy(from, to)
    local compared = self:Compare(self:GetPart(from).settings, to)
    local count, isNew = #compared.changes, not self:GetSet(to)
    if count == 0 and not isNew then
        self:Print(string.format("%s and %s have the same settings already.", SetName(from), SetName(to)))
        return
    end
    Ask(string.format("Copy the %s of %s to %s?\n\n%d of %d will change.%s", self:PartName(), SetName(from), SetName(to),
        count, #self.def.list, isNew and " " .. to .. " gets its own settings." or ""), "Copy", function()
        if self:GetSet(from) then
            -- compared again: a setting may have changed while the question was open
            self:Apply(to, self:Compare(self:GetPart(from).settings, to).changes, SetName(from))
        end
    end)
end

--------------------------------------------------------------------------------
-- Import and export: the windows
--------------------------------------------------------------------------------

local EXPORT_NAME, IMPORT_NAME = "JimsForeverSettingsExport", "JimsForeverSettingsImport"
local WINDOW_WIDTH, MARGIN = 560, 18
local MAX_PARTS = 16 -- the checkboxes of an import of several AddOns

-- A window over the settings, closed by its cross and Escape
local function CreateWindow(name, height)
    local window = CreateFrame("Frame", name, UIParent, "BasicFrameTemplateWithInset")
    window:SetSize(WINDOW_WIDTH, height)
    window:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    window:SetFrameStrata("DIALOG")
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:SetDontSavePosition(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    tinsert(UISpecialFrames, name)
    window.title = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    window.title:SetPoint("TOP", window, "TOP", 0, -6)
    window:Hide()
    return window
end

local function AddText(parent, y, font)
    local text = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlight")
    text:SetPoint("TOPLEFT", parent, "TOPLEFT", MARGIN, y)
    text:SetPoint("RIGHT", parent, "RIGHT", -MARGIN, 0)
    text:SetJustifyH("LEFT")
    return text
end

local function AddButton(parent, text, width, OnClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width, 24)
    button:SetText(text)
    button:SetScript("OnClick", OnClick)
    return button
end

-- A box for a long text; returns its edit box
local function AddTextBox(window, y, height)
    local scroll = CreateFrame("ScrollFrame", nil, window, "InputScrollFrameTemplate")
    scroll:SetSize(WINDOW_WIDTH - 2 * MARGIN - 12, height)
    scroll:SetPoint("TOPLEFT", window, "TOPLEFT", MARGIN + 6, y)
    if scroll.CharCount then
        scroll.CharCount:Hide()
    end
    local box = scroll.EditBox
    box:SetWidth(WINDOW_WIDTH - 2 * MARGIN - 34)
    box:SetFontObject("ChatFontNormal")
    box:SetAutoFocus(false)
    box:HookScript("OnEscapePressed", function()
        window:Hide()
    end)
    return box
end

local function BuildExportWindow()
    local window = CreateWindow(EXPORT_NAME, 330)
    window.radios = {}
    for index, choice in ipairs({ { "Compact string", false }, { "Readable text (JSON)", true } }) do
        local radio = CreateFrame("CheckButton", nil, window, "UIRadioButtonTemplate")
        radio:SetPoint("TOPLEFT", window, "TOPLEFT", MARGIN + 60 + (index - 1) * 150, -36)
        radio.text:SetText(choice[1])
        radio.isReadable = choice[2]
        radio:SetScript("OnClick", function()
            window.isReadable = choice[2]
            window.Fill()
        end)
        window.radios[index] = radio
    end
    AddText(window, -37):SetText("Format:")
    local box = AddTextBox(window, -66, 170)
    window.box = box
    window.status = AddText(window, -250)
    AddText(window, -268):SetText("Paste it into Import on the other character or account, or into a text file to keep it.")

    local function Select()
        box:SetFocus()
        box:HighlightText()
    end
    AddButton(window, "Close", 90, function() window:Hide() end):SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -14, 12)
    AddButton(window, "Select all", 90, Select):SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -110, 12)

    function window.Fill()
        local isReadable = window.isReadable or not HasEncoders()
        local text = JFA:Export(window.list, window.key, isReadable)
        if not text and not isReadable then
            -- the client refuses: the readable text is always there
            window.isReadable, isReadable = true, true
            text = JFA:Export(window.list, window.key, true)
        end
        for _, radio in ipairs(window.radios) do
            radio:SetChecked(radio.isReadable == isReadable)
            radio:SetEnabled(radio.isReadable or HasEncoders())
        end
        window.text = text
        box:SetText(text)
        local count = 0
        for _, settings in ipairs(window.list) do
            count = count + #settings.def.list
        end
        window.status:SetText(string.format("%d settings%s. The text is selected: Ctrl+C copies it.", count,
            #window.list > 1 and " of " .. #window.list .. " AddOns" or ""))
        Select()
    end
    -- what is typed into it is not part of the export
    box:HookScript("OnTextChanged", function(_, isUserInput)
        if isUserInput and box:GetText() ~= window.text then
            box:SetText(window.text)
            Select()
        end
    end)
    return window
end

-- Show the text of an export. list: the settings objects; key: the set, nil: of each AddOn the one in use
function JFA:ShowExport(list, key)
    self.exportWindow = self.exportWindow or BuildExportWindow()
    local window = self.exportWindow
    window.list, window.key = list, key
    window.title:SetText(string.format("Export: %s, %s", #list == 1 and list[1].def.name or "all AddOns",
        key and SetName(key) or self:GetPlayingName() or "the settings in use"))
    window:Show()
    window.Fill()
end

-- One line of the preview: the setting, its old and its new value; orange: brought into its range
local function ChangeLine(settings, change)
    local path = change.entry.path
    local function Say(value)
        local text = settings:Describe(path, value)
        return change.entry.kind == "color" and text or Plain(text)
    end
    return string.format("%s: %s  ->  %s%s", FullLabel(change.entry), Say(change.old), Say(change.new),
        change.isClamped and ORANGE .. "  (brought into its range)|r" or "")
end

-- What the import window makes of its text. only: a page's settings object, nil: any AddOn; key (the set
-- to change, nil: of each AddOn the one in use), off = { [folder] = true } (unticked). Returns { problem, from, parts }
function JFA:PreviewImport(text, only, key, off)
    local data, problem = self:ReadExport(text)
    if not data then
        return { problem = problem, parts = {}, lines = {}, changed = 0 }
    end
    local result = { data = data, parts = {}, lines = {}, changed = 0, same = 0, skipped = 0 }
    if only and not data.addons[only.def.addon] then
        local folder = next(data.addons)
        result.problem = string.format("This is an export of %s, not of %s.",
            next(data.addons, folder) and "other AddOns" or AddOnTitle(folder), only.def.title)
        return result
    end
    for folder, part in pairs(data.addons) do
        local settings = self.settingsObjects[folder]
        if not only or settings == only then
            result.parts[#result.parts + 1] = { folder = folder, settings = settings, name = AddOnTitle(folder),
                version = part.version, values = part.settings, isOn = settings ~= nil and not (off and off[folder]) }
        end
    end
    table.sort(result.parts, function(a, b) return a.name < b.name end)
    for _, part in ipairs(result.parts) do
        if part.isOn then
            local settings = part.settings
            part.key = key or settings:GetUsedKey()
            part.compared = settings:Compare(part.values, part.key)
            result.changed = result.changed + #part.compared.changes
            result.same = result.same + part.compared.same
            result.skipped = result.skipped + #part.compared.skipped
            if #result.parts > 1 then
                result.lines[#result.lines + 1] = YELLOW .. part.name .. "|r"
            end
            for _, change in ipairs(part.compared.changes) do
                result.lines[#result.lines + 1] = ChangeLine(settings, change)
            end
            for _, skipped in ipairs(part.compared.skipped) do
                result.lines[#result.lines + 1] = GREY .. "Skipped: " .. skipped .. "|r"
            end
        end
    end
    return result
end

-- Apply a preview; the only place that writes
function JFA:ApplyImport(preview)
    for _, part in ipairs(preview.parts) do
        if part.isOn and #part.compared.changes > 0 then
            part.settings:Apply(part.key, part.compared.changes, preview.data.from)
        end
    end
end

local function BuildImportWindow()
    local window = CreateWindow(IMPORT_NAME, 520)
    window.hint = AddText(window, -36)
    local box = AddTextBox(window, -60, 90)
    window.box = box
    window.status = AddText(window, -164)
    window.applyLabel = AddText(window, -188)
    window.applyLabel:SetText("Apply to:")
    local dropdown = CreateFrame("DropdownButton", IMPORT_NAME .. "Character", window, "WowStyle1DropdownTemplate")
    dropdown:SetPoint("TOPLEFT", window, "TOPLEFT", MARGIN + 70, -182)
    dropdown:SetWidth(200)
    dropdown:SetupMenu(function(_, root)
        local function IsShown(key) return window.key == key end
        local function Pick(key)
            window.key = key
            window.Fill()
        end
        if not window.only then
            root:CreateRadio("The settings in use", function() return window.key == nil end, function() Pick(nil) end)
        end
        root:CreateRadio(ALL_NAME, IsShown, Pick, ALL)
        local list = window.only and window.only:ListCharacters() or JFA:ListKnownCharacters()
        for _, name in ipairs(list) do
            root:CreateRadio(name .. (name == JFA:GetPlayingName() and " (playing)" or ""), IsShown, Pick, name)
        end
        root:SetScrollMode(MENU_HEIGHT)
    end)
    window.dropdown = dropdown
    window.count = AddText(window, -216)

    local scroll = CreateFrame("ScrollFrame", IMPORT_NAME .. "Preview", window, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", window, "TOPLEFT", MARGIN, -240)
    scroll:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -MARGIN - 16, 46)
    if type(scroll.ScrollBar) == "table" and scroll.ScrollBar.SetHideIfUnscrollable then
        scroll.ScrollBar:SetHideIfUnscrollable(true)
    end
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WINDOW_WIDTH - 2 * MARGIN - 16, 1)
    scroll:SetScrollChild(content)
    local lines = content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    lines:SetJustifyH("LEFT")
    lines:SetSpacing(3)
    window.lines = lines
    -- one checkbox per AddOn of an export of several
    window.checks = {}
    for index = 1, MAX_PARTS do
        local check = CreateFrame("CheckButton", nil, content, "UICheckButtonTemplate")
        check:SetSize(22, 22)
        check:SetPoint("TOPLEFT", content, "TOPLEFT", ((index - 1) % 2) * 250, -math.floor((index - 1) / 2) * 22)
        check:SetScript("OnClick", function(self)
            window.off[self.folder] = not self:GetChecked() or nil
            window.Fill()
        end)
        window.checks[index] = check
    end

    window.accept = AddButton(window, "Import", 100, function()
        local preview = window.preview
        if window.isInCombat or InCombatLockdown() or not preview or preview.problem or preview.changed == 0 then
            return
        end
        -- read again: a setting may have changed while the window was open. Closing it empties the box
        preview = JFA:PreviewImport(box:GetText(), window.only, window.key, window.off)
        window:Hide()
        JFA:ApplyImport(preview)
    end)
    window.accept:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -110, 12)
    AddButton(window, "Cancel", 90, function() window:Hide() end):SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -14, 12)

    function window.Fill()
        local preview = JFA:PreviewImport(box:GetText(), window.only, window.key, window.off)
        window.preview = preview
        local data, isInCombat = preview.data, window.isInCombat or InCombatLockdown()
        local isValid = data ~= nil and not preview.problem
        if isInCombat then
            window.status:SetText(ORANGE .. "You are in combat: the import waits for its end.|r")
        elseif preview.problem then
            window.status:SetText(RED .. preview.problem .. "|r")
        elseif isValid then
            local version = #preview.parts == 1 and preview.parts[1].name .. " " .. preview.parts[1].version
                or #preview.parts .. " AddOns"
            window.status:SetText(string.format("From %s, %s, exported %s.", data.from, version, data.date))
        else
            window.status:SetText("")
        end
        dropdown:OverrideText(window.key and SetName(window.key) or "The settings in use")
        window.count:SetText(isValid and string.format("%d settings: %d change, %d are the same already, %d skipped.",
            preview.changed + preview.same + preview.skipped, preview.changed, preview.same, preview.skipped) or "")
        local rows = isValid and #preview.parts > 1 and math.min(#preview.parts, MAX_PARTS) or 0
        for index, check in ipairs(window.checks) do
            local part = index <= rows and preview.parts[index]
            check:SetShown(part and true or false)
            if part then
                check.folder = part.folder
                check:SetChecked(part.isOn)
                check:SetEnabled(part.settings ~= nil)
                check.Text:SetText(part.settings and part.name or GREY .. part.name .. " (not here)|r")
            end
        end
        local top = math.ceil(rows / 2) * 22 + (rows > 0 and 6 or 0)
        lines:ClearAllPoints()
        lines:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -top)
        lines:SetWidth(WINDOW_WIDTH - 2 * MARGIN - 20)
        lines:SetText(isValid and table.concat(preview.lines, "\n") or "")
        content:SetHeight(math.max(1, top + (lines:GetStringHeight() or 0)))
        window.accept:SetEnabled(isValid and not isInCombat and preview.changed > 0)
    end
    box:HookScript("OnTextChanged", function()
        window.Fill()
    end)
    window:RegisterEvent("PLAYER_REGEN_DISABLED")
    window:RegisterEvent("PLAYER_REGEN_ENABLED")
    window:SetScript("OnEvent", function(_, event)
        -- the event comes just before the lockdown, InCombatLockdown() still says no
        window.isInCombat = event == "PLAYER_REGEN_DISABLED"
        if window:IsShown() then
            window.Fill()
        end
    end)
    window:HookScript("OnHide", function()
        box:SetText("")
        window.preview = nil
    end)
    return window
end

-- Every character the AddOns know, the playing one first
function JFA:ListKnownCharacters()
    local list, playing = {}, self:GetPlayingName()
    for name in pairs(self.characters) do
        if name ~= playing then
            list[#list + 1] = name
        end
    end
    table.sort(list)
    if playing then
        table.insert(list, 1, playing)
    end
    return list
end

-- Open the import window. only: the settings object of a page, nil: an export of any AddOns; key: the set to change
function JFA:ShowImport(only, key)
    self.importWindow = self.importWindow or BuildImportWindow()
    local window = self.importWindow
    window.only, window.key, window.off = only, key, {}
    window.title:SetText("Import: " .. (only and only.def.name or "all AddOns"))
    window.hint:SetText(string.format("Paste a text exported from %s (Ctrl+V):", only and only.def.title or "your AddOns"))
    window.box:SetText("")
    window:Show()
    window.Fill()
    window.box:SetFocus()
end

--------------------------------------------------------------------------------
-- Import and export: the buttons
--------------------------------------------------------------------------------

function Settings:FillImportMenu(root)
    root:CreateButton("From a string...", function()
        JFA:ShowImport(self, self:GetShownKey())
    end)
    local sources = self:ListSources()
    local from = root:CreateButton("From another character")
    from:SetEnabled(#sources > 0)
    for _, key in ipairs(sources) do
        from:CreateButton(SetName(key), function()
            self:AskCopy(key, self:GetShownKey())
        end)
    end
    local undo = self.undo
    root:CreateButton("Undo last import", function()
        self:Undo(undo.id)
    end):SetEnabled(undo ~= nil and undo.isImport == true)
end

function Settings:FillExportMenu(root)
    root:CreateButton("To a string...", function()
        JFA:ShowExport({ self }, self:GetShownKey())
    end)
    local targets = self:ListTargets()
    local to = root:CreateButton("To another character")
    to:SetEnabled(#targets > 0)
    for _, key in ipairs(targets) do
        to:CreateButton(SetName(key), function()
            self:AskCopy(self:GetShownKey(), key)
        end)
    end
end

-- "Export all" and "Import..." on the overview page, under "Show minimap button"
function JFA:AddOverviewTransfer()
    local panel, checkbox = _G.JimsForeverAddOnsSettingsPanel, self.checkbox
    if self.transferButtons or not panel or not checkbox or next(self.settingsObjects) == nil then
        return
    end
    local export = AddButton(panel, "Export all", 110, function()
        self:ShowExport(self:ListSettings())
    end)
    export:SetPoint("TOPLEFT", checkbox, "BOTTOMLEFT", 2, -12)
    local import = AddButton(panel, "Import...", 110, function()
        self:ShowImport()
    end)
    import:SetPoint("LEFT", export, "RIGHT", 8, 0)
    self.transferButtons = { export, import }
    local names = {}
    for index, settings in ipairs(self:ListSettings()) do
        names[index] = settings.def.name
    end
    local covered = "So far with: " .. table.concat(names, ", ") .. "."
    Settings.AddTip(nil, export, { title = "Export all",
        text = "The settings your character uses in every AddOn, as one text for another character, account or player. "
            .. covered })
    Settings.AddTip(nil, import, { title = "Import",
        text = "Takes settings from such a text. You see what would change and choose the AddOns before anything does. "
            .. covered })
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
        self:AddOverviewTransfer()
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

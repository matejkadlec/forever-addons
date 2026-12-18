local _, ns = ...

-- The pure logic, no game calls (tested in tests/foreverpvpgearing/addon_test.lua): the saved settings' defaults and
-- cleanup, the saved data with its table per character, and the parsing of /fpg.

local ipairs = ipairs
local pairs = pairs
local select = select
local type = type
local strsplit = strsplit
local strtrim = strtrim
local string_lower = string.lower

ns.COLOR = {
    ORANGE = "|cFFFF8000",
    YELLOW = "|cFFFFFF00",
    RED = "|cFFFF0000"
}

--------------------------------------------------------------------------------
-- Saved data
--------------------------------------------------------------------------------

-- Account-wide settings (ForeverPvPGearingSettings)
ns.DEFAULTS = {
    enabled = true
}

-- The format of ForeverPvPGearingDB: { version, characters = { ["<realm>-<name>"] = {} } }
ns.DB_VERSION = 1

-- The saved settings with the defaults filled in, a value of another type put back to its default and what is no
-- setting dropped (a saved file can hold anything after an edit)
function ns.CleanSettings(saved)
    if type(saved) ~= "table" then
        saved = {}
    end
    for key, value in pairs(ns.DEFAULTS) do
        if type(saved[key]) ~= type(value) then
            saved[key] = value
        end
    end
    local unknown = {}
    for key in pairs(saved) do
        if ns.DEFAULTS[key] == nil then
            unknown[#unknown + 1] = key
        end
    end
    for _, key in ipairs(unknown) do
        saved[key] = nil
    end
    return saved
end

-- The saved data with its version and its characters; a newer build's version number stays (a later migration
-- compares with >=, AGENTS.md), and so does whatever else that build saved
function ns.CleanDB(saved)
    if type(saved) ~= "table" then
        saved = {}
    end
    if type(saved.version) ~= "number" then
        saved.version = ns.DB_VERSION
    end
    if type(saved.characters) ~= "table" then
        saved.characters = {}
    end
    return saved
end

-- A character's key: the realm, as the server's number in the character's GUID (GetRealmName() is empty on
-- Forever), and the name with its surname; nil while either is not known
function ns.CharacterKey(guid, name)
    local realm = type(guid) == "string" and guid:match("^Player%-(%d+)%-")
    if not realm or type(name) ~= "string" or name == "" then
        return nil
    end
    return realm .. "-" .. name
end

-- A character's table in the saved data, created once
function ns.CharacterTable(store, key)
    if not key then
        return nil
    end
    if type(store.characters[key]) ~= "table" then
        store.characters[key] = {}
    end
    return store.characters[key]
end

--------------------------------------------------------------------------------
-- /fpg
--------------------------------------------------------------------------------

-- What a typed /fpg asks for: the subcommand's entry and its arguments, or nil with "unknown" or "arguments" and the
-- word typed. Nothing typed is the help
function ns.ParseCommand(text, subcommands)
    text = string_lower(strtrim(text or ""))
    if text == "" then
        return subcommands.help, ""
    end
    local word, args = strsplit(" ", text, 2)
    args = strtrim(args or "")
    local command = subcommands[word]
    if not command then
        return nil, "unknown", word
    end
    local count = args == "" and 0 or select("#", strsplit(" ", args))
    if count ~= command.args then
        return nil, "arguments", word
    end
    return command, args
end

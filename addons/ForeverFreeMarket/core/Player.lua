local _, FM = ...

-- The logged-in character: its names, level and GUID, its key in the saved data and its entries in ForeverArtisan

local type = type
local pairs = pairs

-- Character names (short and Name-Realm) of the player's own characters on this realm, and their full names:
-- Forever's full scan names the seller of your own auctions "First Surname" (FRV-70, FRV-35)
function FM.IsOwnChar(ownerName)
    if FM.IsSecret(ownerName) or type(ownerName) ~= "string" or ownerName == "" then return false end
    if ownerName == "player" then return true end
    local r = FM.realm
    if not r then return false end
    local short = ownerName:match("^([^%-]+)") or ownerName
    if r.chars[short] ~= nil then return true end
    for _, info in pairs(type(r.charInfo) == "table" and r.charInfo or {}) do
        if type(info) == "table" and (info.full == short or info.full == ownerName) then return true end
    end
    local full = FM.PlayerFullName()
    return full ~= nil and (short == full or ownerName == full)
end

-- The first name alone: the first return of UnitName on Forever (seen in game, docs/forever-api-notes.md)
function FM.PlayerFirstName()
    local name = UnitName and UnitName("player")
    if FM.IsSecret(name) or type(name) ~= "string" or name == "" then return "?" end
    return name
end

-- The logged-in character's level (UnitLevel: SecretArguments only, its result is never secret on forever; guarded
-- anyway), nil while it cannot be read: the recipes' level limit then holds nothing back (FRV-91)
function FM.PlayerLevel()
    local level = UnitLevel and UnitLevel("player")
    if FM.IsSecret(level) or type(level) ~= "number" or level < 1 then return nil end
    return level
end

-- The logged-in character's GUID, nil while it cannot be read
local function PlayerGUID()
    local guid = UnitGUID and UnitGUID("player")
    if FM.IsSecret(guid) or type(guid) ~= "string" or guid == "" then return nil end
    return guid
end
FM.PlayerGUID = PlayerGUID

-- This character's entries in a ForeverArtisan DB, keyed "Name-Realm-GUIDPART" by UnitName's first return (not by
-- ForeverFreeMarket's key, FRV-35). ForeverArtisan builds the realm part from GetRealmName(), which is "" since the client
-- 1.60.1.71037 (FRV-92): it then starts a second entry "Name--GUIDPART" next to the old one, both this character's
-- (the GUID's last part). When no key ends with it: the entries of this name on this realm or without a realm, else
-- the last one of this name.
-- who: another character of yours (FRV-12, FM.CraftCharacters: { first = its first name, guid = its GUID }): only the
-- entries of its name that end with its GUID's last part, none without a GUID (a namesake of another realm is not it)
function FM.ArtisanEntries(db, who)
    local chars = type(db) == "table" and db.chars
    if type(chars) ~= "table" then return {} end
    if who then
        local tail = type(who.guid) == "string" and who.guid:match("%-(%x+)$")
        if not (tail and type(who.first) == "string" and who.first ~= "") then return {} end
        local start, ending, out = who.first .. "-", "-" .. tail, {}
        for key, data in pairs(chars) do
            if type(key) == "string" and type(data) == "table" and key:sub(1, #start) == start and key:sub(-#ending) == ending then
                out[#out + 1] = data
            end
        end
        return out
    end
    local name = FM.PlayerFirstName()
    local guid = FM.PlayerGUID and FM.PlayerGUID()
    local suffix = guid and guid:match("%-(%x+)$")
    suffix = suffix and ("-" .. suffix)
    local prefix = name .. "-"
    local onRealm = name .. "-" .. (FM.RealmName and FM.RealmName() or "") .. "-"
    local noRealm = name .. "--"
    local byGuid, byRealm, fallback = {}, {}, nil
    for key, data in pairs(chars) do
        if type(key) == "string" and type(data) == "table" and key:sub(1, #prefix) == prefix then
            if suffix and key:sub(-#suffix) == suffix then byGuid[#byGuid + 1] = data end
            if key:sub(1, #onRealm) == onRealm or key:sub(1, #noRealm) == noRealm then byRealm[#byRealm + 1] = data end
            fallback = data
        end
    end
    if byGuid[1] then return byGuid end
    if byRealm[1] then return byRealm end
    return { fallback }
end

-- The key of the logged-in character in every per-character record and log line (FRV-35): its first name, as
-- before 1.23; a second character with the same first name on this realm and faction gets its full name. Every
-- key remembers its character's GUID (R.charInfo[key].guid), so no key moves and old records keep theirs: a key
-- without a GUID yet goes to the first of its characters that logs in. Until the GUID and the saved data can be
-- read, the first name
local charKey
function FM.PlayerName()
    if charKey then return charKey end
    local first = FM.PlayerFirstName()
    local guid = PlayerGUID()
    local r = FM.db and FM.R()
    if not (guid and r) then return first end
    if type(r.charInfo) ~= "table" then r.charInfo = {} end
    local info = r.charInfo
    for key, e in pairs(info) do
        if type(e) == "table" and e.guid == guid then
            charKey = key
            return key
        end
    end
    local key = first
    local taken = info[first]
    if type(taken) == "table" and taken.guid and taken.guid ~= guid then
        -- the first name belongs to another character: the full name (without a surname they stay together)
        local full = FM.PlayerFullName()
        if not full or full == first then
            charKey = first
            return first
        end
        key = full
    end
    -- a record of this key from before the GUID could be read keeps what it holds
    if type(info[key]) == "table" then info[key].guid = guid else info[key] = { guid = guid } end
    -- a full-name key notes when it began: what this character logged under its first name is older (Ledger mail)
    if key ~= first and not info[key].since then info[key].since = FM.Now() end
    charKey = key
    return key
end

-- The logged-in character's first name and surname as Blizzard joins them (Camelot's NameUtil), the way AceDB
-- keys a character; the first name alone without a surname, nil while it cannot be read
function FM.PlayerFullName()
    local read = UnitNameUnmodified or UnitName
    if not read then return nil end
    local name, surname = read("player")
    if FM.IsSecret(name) or FM.IsSecret(surname) or type(name) ~= "string" or name == "" then return nil end
    if type(surname) ~= "string" or surname == "" then return name end
    local consts = Constants and Constants.CharacterNameSeparatorConsts
    local separator = consts and consts.CHARACTERNAME_SURNAME_SEPARATOR or " "
    return name .. separator .. surname
end

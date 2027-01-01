local addonName, FM = ...

-- Startup: saved data, slash commands, settings panel. Every module hooks its own events.

FM.On("ADDON_LOADED", function(loaded)
    if loaded ~= addonName then return end
    FM.InitializeSavedData()
    FM.RegisterSlashCommands()
    local ok, err = pcall(FM.RegisterSettingsPanel)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)

-- The realm and faction (the AH key) are known from PLAYER_LOGIN on; FM.R() creates the bucket. No loading line of
-- its own: the shared file prints the one [JFA] line and the key line under it (FRV-176)
FM.On("PLAYER_LOGIN", function()
    FM.R()
end)

-- The last of the AddOn's handlers of it: the others end the visit's work in the bucket of the open house (core/House.lua)
FM.On("AUCTION_HOUSE_CLOSED", FM.LeaveHouse)
-- Your own snapshot back in place of the Market Data's (scan/MarketData.lua, FRV-817), once the others are done with it
FM.On("PLAYER_LOGOUT", FM.PackLogout)
-- And of the logout: the others write into the saved data, which must stay within what the game can load
-- (core/SavedLimit.lua, FRV-1174)
FM.On("PLAYER_LOGOUT", FM.SavedLogout)

-- If the game ever blocks something because of this AddOn, say which function it was (once per function), or what Selling was
-- posting: the game names a post's call only "UNKNOWN()" (FRV-1326)
local reportedBlocks = {}
local function ReportBlocked(addon, func)
    if addon ~= FM.ADDON_FULL_NAME then return end
    local posting = FM.sellState and FM.sellState.posting
    local text = posting and "Failed to post " .. posting .. ": the game blocked the click." or "Failed to call " .. tostring(func) .. ": the game blocked it."
    if reportedBlocks[text] then return end
    reportedBlocks[text] = true
    FM.PrintError(text)
    if FM.realm then
        FM.Log("events", table.concat({ FM.Stamp(), FM.PlayerName(), "blocked", tostring(func) }, ","), FM.LIMITS.eventsMax)
    end
end
FM.On("ADDON_ACTION_FORBIDDEN", ReportBlocked)
FM.On("ADDON_ACTION_BLOCKED", ReportBlocked)

---------------------------------------------------------------- key bindings (Bindings.xml)

BINDING_NAME_FOREVERMARKET_TABLE = "Forever Free Market: toggle marketplace window"
BINDING_NAME_FOREVERMARKET_SNIPE = "Forever Free Market: toggle sniper window"
BINDING_NAME_FOREVERMARKET_ITEM_FIND = "Item under the mouse: open in Forever Free Market"
BINDING_NAME_FOREVERMARKET_ITEM_SNIPE = "Item under the mouse: add to sniper"
BINDING_NAME_FOREVERMARKET_ITEM_HISTORY = "Item under the mouse: show price history"
BINDING_NAME_FOREVERMARKET_ITEM_WATCH = "Item under the mouse: open price watch"

-- Bindings run as global code, so they reach the AddOn through these functions
function ForeverMarket_ToggleTable()
    FM.ToggleTable()
end

function ForeverMarket_ToggleSnipe()
    FM.ToggleSnipe()
end

-- The Inventory actions as keys (FRV-713, ui/ItemClicks.lua): no default key, none is taken from anything
function ForeverMarket_ItemFind()
    FM.ItemKeyAction("item.find") -- guide: key.itemFind
end

function ForeverMarket_ItemSnipe()
    FM.ItemKeyAction("item.snipe") -- guide: key.itemSnipe
end

function ForeverMarket_ItemHistory()
    FM.ItemKeyAction("item.history") -- guide: key.itemHistory
end

function ForeverMarket_ItemWatch()
    FM.ItemKeyAction("item.watch") -- guide: key.itemWatch
end

-- The default keys, each given once per binding set and remembered in its own saved flag: U for the marketplace
-- (FRV-94) and Y for the sniper window (FRV-1: Z until 1.49, a QWERTZ choice; a binding set that got Z keeps it, its
-- flag is set). Both are taken also from another action (FRV-414, the maintainer's decision; until 1.118 Y only while
-- it was free), and the chat names that action and whether it is left without a key. Y on every keyboard layout: the
-- client has no function that tells the layout. The letters are the help source's (FM.GUIDE.keys, core/Guide.lua;
-- FRV-448)
local DEFAULT_KEYS = {
    { action = "FOREVERMARKET_TABLE", key = FM.GUIDE.keys.FOREVERMARKET_TABLE.key, flag = "keyGiven", name = "marketplace", -- guide: key.table
        what = "The marketplace opens" },
    { action = "FOREVERMARKET_SNIPE", key = FM.GUIDE.keys.FOREVERMARKET_SNIPE.key, flag = "snipeKeyGiven", -- guide: key.snipe
        name = "sniper window", what = "The sniper window opens and closes" },
}

local CHANGE_KEY = " Change it in Options -> Keybindings -> Jim's Forever AddOns."

-- The chat line of a key just given (d: its DEFAULT_KEYS entry, old: the action the key had before). A free key: "The
-- marketplace opens with the key U now."; a taken one names the action it overwrote and whether that action is now
-- unbound or keeps another key (FRV-414), read once every default key was given, so no line names a key the next one took
local function KeyGivenLine(d, old)
    local ORANGE, YELLOW = FM.COLOR.ORANGE, FM.COLOR.YELLOW
    if type(old) ~= "string" or old == "" then
        return d.what .. " with the key " .. ORANGE .. d.key .. YELLOW .. " now." .. CHANGE_KEY
    end
    local name = GetBindingName(old)
    if type(name) ~= "string" or name == "" then name = old end
    local k1, k2 = GetBindingKey(old)
    local still = (k1 ~= d.key and k1) or (k2 ~= d.key and k2) or nil
    local after = ", which is now unbound."
    if still then after = ", which keeps its key " .. ORANGE .. (GetBindingText(still) or still) .. YELLOW .. "." end
    return "The " .. d.name .. " key " .. ORANGE .. d.key .. YELLOW .. " has overwritten " .. ORANGE .. name .. YELLOW
        .. after .. CHANGE_KEY
end

-- The binding set in use, as the flags of the default keys name it
local function BindingSlot()
    return GetCurrentBindingSet() == Enum.BindingSet.Character and FM.PlayerName() or "account"
end

-- Each default key once per binding set (account, or a character with its own bindings), also over another action.
-- After that the player's choice stands: rebinding or clearing it in Options -> Keybindings is never undone, nor a key
-- it already had
local function GiveDefaultKey()
    if InCombatLockdown() then return false end -- bindings cannot change in combat
    local set = GetCurrentBindingSet()
    local settings = FM.GetSettings()
    local slot = BindingSlot()
    local given = {} -- { d, old } of each key given now, for the chat lines after
    for _, d in ipairs(DEFAULT_KEYS) do
        if type(settings[d.flag]) ~= "table" then settings[d.flag] = {} end
        local flags = settings[d.flag]
        if not flags[slot] then
            local old = GetBindingAction(d.key)
            if GetBindingKey(d.action) then
                flags[slot] = true -- already has a key
            elseif SetBinding(d.key, d.action) then
                -- an unknown binding leaves the flag unset: tried again next login
                flags[slot] = true
                given[#given + 1] = { d = d, old = old }
            end
        end
    end
    if given[1] then SaveBindings(set) end
    for _, g in ipairs(given) do FM.Print(KeyGivenLine(g.d, g.old)) end
    return true
end

local keyPending, keysDone = true, false -- a turn is still to come; the default keys had theirs in this session

-- The default keys' turn, then a key line still owed (no bindings event came, or it waited for these keys)
local function KeyTurn()
    local ok, done = pcall(GiveDefaultKey)
    if ok and not done then
        keyPending = true -- in combat: next loading screen or end of combat
    else
        keysDone = true
    end
    FM.PayKeyLine()
end

FM.On("PLAYER_ENTERING_WORLD", function()
    if not keyPending then return end
    keyPending = false
    C_Timer.After(2, KeyTurn) -- a moment later, so the saved bindings are surely loaded
end)

FM.On("PLAYER_REGEN_ENABLED", function()
    if not keyPending then return end
    keyPending = false
    KeyTurn()
end)

---------------------------------------------------------------- the key line under the [JFA] line (FRV-1, FRV-176)

local ORANGE, YELLOW = FM.COLOR.ORANGE, FM.COLOR.YELLOW

-- "press", "U" for a bound key, else "type", "/ffm"
local function Way(key, command)
    if key then return "press", ORANGE .. (GetBindingText(key) or key) .. YELLOW end
    return "type", ORANGE .. command .. YELLOW
end

-- "Forever Free Market: press U to open the marketplace, Y to open the sniper window", from the current bindings; a
-- binding without a key names its slash command ("type /ffm to open the marketplace"). A part that is off (FRV-253)
-- is named as off instead ("... (the sniper is disabled: /ffm options)")
function FM.KeyLine()
    local options = ORANGE .. FM.SLASH_COMMAND .. " options" .. YELLOW
    local market, sniper = FM.MarketEnabled(), FM.SniperEnabled()
    if not market and not sniper then
        return string.format("%s: the marketplace and the sniper are disabled: %s", FM.DISPLAY_NAME, options)
    end
    local verb1, what1 = Way(GetBindingKey("FOREVERMARKET_TABLE"), FM.SLASH_COMMAND)
    local verb2, what2 = Way(GetBindingKey("FOREVERMARKET_SNIPE"), FM.SLASH_COMMAND .. " snipe")
    if not sniper then
        return string.format("%s: %s %s to open the marketplace (the sniper is disabled: %s)", FM.DISPLAY_NAME, verb1, what1, options)
    end
    if not market then
        return string.format("%s: %s %s to open the sniper window (the marketplace is disabled: %s)", FM.DISPLAY_NAME, verb2, what2, options)
    end
    return string.format("%s: %s %s to open the marketplace, %s to open the sniper window", FM.DISPLAY_NAME, verb1,
        what1, verb2 == verb1 and what2 or (verb2 .. " " .. what2))
end

-- The client has loaded the key bindings once it says so (Blizzard waits for BINDINGS_LOADED too,
-- Blizzard_RPE_TurnStrafe.lua); before that GetBindingKey knows no key
local bindingsLoaded, lineOwed = false, false

-- Whether this login still gives a default key (a new player's first one): the line waits for it, so it never names a
-- slash command for a key that comes two seconds later (FRV-908)
local function KeysToCome()
    if keysDone then return false end
    local settings, slot = FM.GetSettings(), BindingSlot()
    for _, d in ipairs(DEFAULT_KEYS) do
        local flags = settings[d.flag]
        if not (type(flags) == "table" and flags[slot]) then return true end
    end
    return false
end

-- The shared file calls this at PLAYER_LOGIN right where the line belongs, under the [JFA] line: it prints the line
-- itself in ForeverFreeMarket's own chat style ("[FFM] ", FM.Print, FRV-1) and returns nil, so the shared file adds
-- nothing (a text it returned would get the "[JFA] " prefix). With the bindings not loaded yet (no event yet and
-- neither binding has a key) the line is owed until they load, on a first login until the default keys were given
local function LoginLine()
    if not FM.GetSettings().chatLogin then return nil end -- "Chat line at login with the keys" off (FRV-595)
    if not KeysToCome() and (bindingsLoaded or GetBindingKey("FOREVERMARKET_TABLE") or GetBindingKey("FOREVERMARKET_SNIPE")) then
        FM.Print(FM.KeyLine())
    else
        lineOwed = true
    end
    return nil
end

-- An owed line, still after the [JFA] line
function FM.PayKeyLine()
    if not lineOwed or KeysToCome() then return end
    lineOwed = false
    FM.Print(FM.KeyLine())
end

local function BindingsLoaded()
    bindingsLoaded = true
    FM.PayKeyLine()
end
FM.On("BINDINGS_LOADED", BindingsLoaded)
FM.On("UPDATE_BINDINGS", BindingsLoaded)

local JFA = _G.JimsForeverAddOns
if type(JFA) == "table" and JFA.RegisterLoginLine then
    JFA:RegisterLoginLine(addonName, LoginLine)
end

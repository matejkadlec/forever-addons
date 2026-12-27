-- ForeverFreeMarket.lua with the shared file JimsForeverAddOns.lua (FRV-176, FRV-1). Rules:
--   * no loading line of its own: the shared file's one [JFA] line names ForeverFreeMarket with its version, and right
--     under it, at every load, ForeverFreeMarket's key line: "Forever Free Market: press U to open the marketplace, Y to
--     open the sniper window", the keys the bindings hold now (GetBindingKey / GetBindingText), a binding without a key
--     named by its slash command ("type /ffm to open the marketplace"); in ForeverFreeMarket's own chat style ("[FFM] ",
--     FM.Print): the shared file calls the registered function at that place, which prints it and returns nil
--   * the bindings not loaded yet at the login (no BINDINGS_LOADED / UPDATE_BINDINGS before it and neither binding has
--     a key): the line is owed and printed once when they load
--   * a login that still gives a default key (a new player's first one, FRV-908): the line is owed until the keys were
--     given, so it names them; in combat, where none can be given, until the fight is over
--   * "Chat line at login with the keys" off (FRV-595): no key line, also no owed one; what a key was taken from, and the
--     other lines of a problem, always print
--   * the default keys, once per binding set: U for the marketplace, Y for the sniper window (Z until 1.49), both also
--     over another action (FRV-414: until 1.118 Y only while it was free); one chat line per key given: a free key "The
--     marketplace opens with the key U now.", a taken one names the action it overwrote and says that it is now unbound,
--     or which key it keeps; a set that has its flag keeps what it has and hears nothing

local H = require("harness")

local ORANGE, YELLOW = "|cFFFF8000", "|cFFFFFF00"

-- the names Options -> Keybindings shows (GetBindingName); any other action is named by itself
local NAMES = { TOGGLEACHIEVEMENT = "Achievements", TOGGLECHARACTER2 = "Reputation", MOVEFORWARD = "Move Forward" }

-- The flags of a binding set whose default keys were given in an earlier session
local function Given() return { keyGiven = { account = true }, snipeKeyGiven = { account = true } } end

-- ForeverFreeMarket alone loaded, with these key bindings ({ action = key }) and actions on keys ({ key = action }); flags:
-- settings of an earlier session
local function Client(keys, actions, flags)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "JimsForeverAddOns.lua", "core/Core.lua", "ForeverFreeMarket.lua" })
    env.C_AddOns = {
        GetNumAddOns = function() return 1 end,
        GetAddOnInfo = function() return "ForeverFreeMarket" end,
        GetAddOnMetadata = function(_, field)
            if field == "Category" then return "Jim's Forever AddOns" end
            if field == "Version" then return "1.50.0" end
        end,
        IsAddOnLoaded = function() return true end,
        IsAddOnLoadOnDemand = function() return false end
    }
    -- every key of an action, as the client gives them: its key in keys first, then the others actions names (A to Z)
    env.GetBindingKey = function(action)
        local found, more = {}, {}
        if keys[action] then found[1] = keys[action] end
        for key, a in pairs(actions) do
            if a == action and key ~= keys[action] then more[#more + 1] = key end
        end
        table.sort(more)
        for _, key in ipairs(more) do found[#found + 1] = key end
        return unpack(found)
    end
    env.GetBindingText = function(key) return key end
    env.GetBindingAction = function(key) return actions[key] or "" end
    env.GetBindingName = function(action) return NAMES[action] or action end
    env.set = {}
    -- a key has one action: the action it had loses it
    env.SetBinding = function(key, action)
        env.set[#env.set + 1] = key .. "=" .. action
        local old = actions[key]
        if old and keys[old] == key then keys[old] = nil end
        keys[action] = keys[action] or key
        actions[key] = action
        return true
    end
    env.SaveBindings = function() end
    env.Enum = { BindingSet = { Account = 1, Character = 2 } }
    env.GetCurrentBindingSet = function() return 1 end
    FM.RegisterSlashCommands = function() end
    FM.RegisterSettingsPanel = function() end
    FM.R = function() return {} end
    env.FireEvent("ADDON_LOADED", "ForeverFreeMarket")
    for flag, value in pairs(flags or {}) do FM.GetSettings()[flag] = value end
    return FM, env
end

local LOADED = ORANGE .. "[JFA] " .. YELLOW .. "Jim's Forever AddOns: " .. ORANGE .. "ForeverFreeMarket v1.50.0 " .. YELLOW
    .. "loaded|r"

local function Line(text)
    return ORANGE .. "[FFM] " .. YELLOW .. "Forever Free Market: " .. text .. "|r"
end

local function Key(k) return ORANGE .. k .. YELLOW end

H.test("key line: one [JFA] line, then the marketplace's current keys in an [FFM] line right under it, no loaded line", function()
    local _, env = Client({ FOREVERMARKET_TABLE = "U", FOREVERMARKET_SNIPE = "Y" }, {}, Given())
    env.FireEvent("PLAYER_LOGIN")
    H.same(env.printed, { LOADED, Line("press " .. Key("U") .. " to open the marketplace, " .. Key("Y")
        .. " to open the sniper window") }, "printed")
end)

H.test("key line: keys rebound to N and M read N and M, a binding without a key names its slash command", function()
    local _, env = Client({ FOREVERMARKET_TABLE = "N", FOREVERMARKET_SNIPE = "M" }, {}, Given())
    env.FireEvent("PLAYER_LOGIN")
    H.eq(env.printed[2], Line("press " .. Key("N") .. " to open the marketplace, " .. Key("M") .. " to open the sniper window"),
        "rebound")
    _, env = Client({ FOREVERMARKET_SNIPE = "Y" }, {}, Given())
    env.FireEvent("PLAYER_LOGIN")
    H.eq(env.printed[2], Line("type " .. Key("/ffm") .. " to open the marketplace, press " .. Key("Y")
        .. " to open the sniper window"), "the marketplace without a key")
    _, env = Client({}, {}, Given())
    env.FireEvent("BINDINGS_LOADED") -- loaded before the login: no key is no key
    env.FireEvent("PLAYER_LOGIN")
    H.eq(env.printed[2], Line("type " .. Key("/ffm") .. " to open the marketplace, " .. Key("/ffm snipe")
        .. " to open the sniper window"), "neither has a key")
end)

H.test("key line: bindings not loaded at the login, the line comes once when they load", function()
    local keys = {}
    local _, env = Client(keys, {}, Given())
    env.FireEvent("PLAYER_LOGIN")
    H.same(env.printed, { LOADED }, "nothing known at the login")
    keys.FOREVERMARKET_TABLE, keys.FOREVERMARKET_SNIPE = "U", "Y"
    env.FireEvent("UPDATE_BINDINGS")
    env.FireEvent("UPDATE_BINDINGS")
    H.same(env.printed, { LOADED, Line("press " .. Key("U") .. " to open the marketplace, " .. Key("Y")
        .. " to open the sniper window") }, "the owed line, once")
end)

H.test("key line: off in the settings, no line at the login nor when the bindings load; a key taken still says so (FRV-595)", function()
    local FM, env = Client({ FOREVERMARKET_TABLE = "U", FOREVERMARKET_SNIPE = "Y" }, {})
    FM.GetSettings().chatLogin = false
    env.FireEvent("PLAYER_LOGIN")
    H.same(env.printed, { LOADED }, "the shared line alone")
    local keys = {}
    FM, env = Client(keys, { U = "TOGGLECHARACTER2" })
    FM.GetSettings().chatLogin = false
    env.FireEvent("PLAYER_LOGIN")
    env.FireEvent("UPDATE_BINDINGS")
    H.same(env.printed, { LOADED }, "none owed")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FlushTimers()
    H.eq(env.printed[2]:find("Reputation", 1, true) ~= nil, true, "the key taken from another action: " .. tostring(env.printed[2]))
end)

-- one [FFM] line as FM.Print prints it
local function Said(text) return ORANGE .. "[FFM] " .. YELLOW .. text .. "|r" end

local CHANGE = " Change it in Options -> Keybindings -> Jim's Forever AddOns."

-- The login of a client with these bindings: the default keys 2 s after the loading screen
local function Enter(keys, actions, flags)
    local FM, env = Client(keys, actions, flags)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FlushTimers()
    return FM, env
end

H.test("default keys: free U and Y are given, one line each as before (FRV-414, criterion 3)", function()
    local FM, env = Enter({}, {})
    H.same(env.set, { "U=FOREVERMARKET_TABLE", "Y=FOREVERMARKET_SNIPE" }, "both given")
    H.eq(FM.GetSettings().keyGiven.account, true, "the marketplace's flag")
    H.eq(FM.GetSettings().snipeKeyGiven.account, true, "the sniper's flag")
    H.same(env.printed, {
        Said("The marketplace opens with the key " .. Key("U") .. " now." .. CHANGE),
        Said("The sniper window opens and closes with the key " .. Key("Y") .. " now." .. CHANGE) }, "no overwritten")
end)

H.test("default keys: U and Y taken from actions with no other key, the line says they are unbound, once (FRV-414, criterion 1)", function()
    local keys, actions = { TOGGLECHARACTER2 = "U" }, { U = "TOGGLECHARACTER2", Y = "TOGGLEACHIEVEMENT" }
    local FM, env = Enter(keys, actions)
    H.same(env.set, { "U=FOREVERMARKET_TABLE", "Y=FOREVERMARKET_SNIPE" }, "both taken")
    H.same(env.printed, {
        Said("The marketplace key " .. Key("U") .. " has overwritten " .. Key("Reputation") .. ", which is now unbound." .. CHANGE),
        Said("The sniper window key " .. Key("Y") .. " has overwritten " .. Key("Achievements") .. ", which is now unbound."
            .. CHANGE) }, "one line per key")
    H.eq(actions.U == "FOREVERMARKET_TABLE" and actions.Y == "FOREVERMARKET_SNIPE", true, "the AddOn's actions have the keys")
    -- the next login: the flags saved, the keys as they were left; nothing is bound and nothing said again
    local flags = { keyGiven = FM.GetSettings().keyGiven, snipeKeyGiven = FM.GetSettings().snipeKeyGiven }
    local _, again = Enter(keys, actions, flags)
    H.same(again.set, {}, "nothing bound at the next login")
    H.same(again.printed, {}, "nothing said at the next login")
end)

H.test("default keys: an action that keeps another key is named with it, not as unbound (FRV-414, criterion 2)", function()
    local _, env = Enter({}, { U = "TOGGLECHARACTER2", R = "TOGGLECHARACTER2", Y = "TOGGLEACHIEVEMENT", J = "TOGGLEACHIEVEMENT" })
    H.same(env.printed, {
        Said("The marketplace key " .. Key("U") .. " has overwritten " .. Key("Reputation") .. ", which keeps its key "
            .. Key("R") .. "." .. CHANGE),
        Said("The sniper window key " .. Key("Y") .. " has overwritten " .. Key("Achievements") .. ", which keeps its key "
            .. Key("J") .. "." .. CHANGE) }, "keeps its key")
    -- one action on both U and Y: after both are given it has none, and neither line says it keeps one
    _, env = Enter({}, { U = "MOVEFORWARD", Y = "MOVEFORWARD" })
    H.same(env.printed, {
        Said("The marketplace key " .. Key("U") .. " has overwritten " .. Key("Move Forward") .. ", which is now unbound." .. CHANGE),
        Said("The sniper window key " .. Key("Y") .. " has overwritten " .. Key("Move Forward") .. ", which is now unbound."
            .. CHANGE) }, "read after both keys were given")
    -- one taken, one free
    _, env = Enter({}, { Y = "TOGGLEACHIEVEMENT" })
    H.same(env.printed, {
        Said("The marketplace opens with the key " .. Key("U") .. " now." .. CHANGE),
        Said("The sniper window key " .. Key("Y") .. " has overwritten " .. Key("Achievements") .. ", which is now unbound."
            .. CHANGE) }, "a free U, a taken Y")
end)

H.test("default keys: a binding set with its flags keeps its keys and hears nothing (FRV-414, criterion 4)", function()
    local FLAGS = { keyGiven = { account = true }, snipeKeyGiven = { account = true } }
    -- the sniper on Z from 1.49 or earlier
    local _, env = Enter({ FOREVERMARKET_TABLE = "U", FOREVERMARKET_SNIPE = "Z" }, {}, FLAGS)
    H.same(env.set, {}, "Z: nothing bound")
    H.same(env.printed, {}, "Z: nothing said")
    -- the sniper without a key, Y on another action (1.50 to 1.118 left Y alone and set the flag)
    _, env = Enter({ FOREVERMARKET_TABLE = "U" }, { Y = "TOGGLEACHIEVEMENT" }, FLAGS)
    H.same(env.set, {}, "no key: nothing bound")
    H.same(env.printed, {}, "no key: nothing said")
    -- a binding that has a key already is not given another, also without its flag, and nothing is said
    local FM
    FM, env = Enter({ FOREVERMARKET_TABLE = "N", FOREVERMARKET_SNIPE = "M" }, { U = "TOGGLECHARACTER2" })
    H.same(env.set, {}, "keys of their own: nothing bound")
    H.same(env.printed, {}, "keys of their own: nothing said")
    H.eq(FM.GetSettings().snipeKeyGiven.account, true, "decided once")
end)

H.test("key line: a new player's first login names the default keys, after they were given (FRV-908)", function()
    local PRESS = Line("press " .. Key("U") .. " to open the marketplace, " .. Key("Y") .. " to open the sniper window")
    local U = Said("The marketplace opens with the key " .. Key("U") .. " now." .. CHANGE)
    local Y = Said("The sniper window opens and closes with the key " .. Key("Y") .. " now." .. CHANGE)
    local _, env = Client({}, {})
    env.FireEvent("BINDINGS_LOADED")
    env.FireEvent("PLAYER_LOGIN")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    H.same(env.printed, { LOADED }, "no line yet: it would say to type /ffm")
    env.FlushTimers()
    env.FireEvent("UPDATE_BINDINGS")
    H.same(env.printed, { LOADED, U, Y, PRESS }, "the keys given, then the line with them, once")
    -- a login in a fight: the keys, and the line, come when it is over
    _, env = Client({}, {})
    env.InCombatLockdown = function() return true end
    env.FireEvent("BINDINGS_LOADED")
    env.FireEvent("PLAYER_LOGIN")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FlushTimers()
    H.same(env.printed, { LOADED }, "in the fight")
    env.InCombatLockdown = function() return false end
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.same(env.printed, { LOADED, U, Y, PRESS }, "after it")
    -- a client that takes no binding: the line all the same, with what to type
    _, env = Client({}, {})
    env.SetBinding = function() return false end
    env.FireEvent("BINDINGS_LOADED")
    env.FireEvent("PLAYER_LOGIN")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FlushTimers()
    H.same(env.printed, { LOADED, Line("type " .. Key("/ffm") .. " to open the marketplace, " .. Key("/ffm snipe")
        .. " to open the sniper window") }, "no key could be given")
end)

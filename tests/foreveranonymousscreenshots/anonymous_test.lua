local H = require("harness")
local Stubs = require("wow_stubs")

-- ForeverAnonymousScreenshots' mode (FRV-224, AnonymousMode.lua) on a faked client: the name CVars saved before they are
-- set to 0 and restored to exactly those values (after a /reload, per character for the CVars the game keeps per
-- character, after combat), a CVar the game refuses, the saved data's cleanup, the names of unit frames and nameplates
-- (Blizzard's and Plater's), player tooltips, the chat windows, the login line and /fas; the names a session left hidden
-- that ended without saving (FRV-1129): the copy noted at a logout, the repair at login, /fas reset; companions, whose
-- CVar saved data from before FRV-1189 does not know. Whether the live
-- client draws and hides this the same way is the in-game test's job.

local FOLDER = "addons/ForeverAnonymousScreenshots"
local FILES = { "JimsForeverAddOns.lua", "JimsForeverSettings.lua", "Core.lua", "AnonymousMode.lua", "Api.lua",
    "SlashCommands.lua", "ForeverAnonymousScreenshots.lua" }

local PLAYER_GUID = "Player-6842-00CB83C3"
local ALT_GUID = "Player-6842-00AA1111"
local OTHER_PLAYER_GUID = "Player-6842-00BB2222"
local NPC_GUID = "Creature-0-6842-0-1-1234-0000000001"
local COMPANION_GUID = "Creature-0-6842-0-1-7385-0000000003"
local COMPANIONS = "UnitNameNonCombatCreatureName"

-- The client's name CVars before the mode: "My name" on (not its default), enemy player names off, an NPC CVar
-- the mode never touches; "My surname" is missing, as while surnames are off
local function ClientCVars()
    return {
        UnitNameOwn = "1",
        UnitNameFriendlyPlayerName = "1",
        UnitNameFriendlyMinionName = "1",
        UnitNameFriendlyPetName = "1",
        UnitNameEnemyPlayerName = "0",
        UnitNamePlayerGuild = "1",
        nameplateShowFriendlyPlayers = "1",
        UnitNameNPC = "1"
    }
end

local function Copy(t)
    local copy = {}
    for k, v in pairs(t) do
        copy[k] = type(v) == "table" and Copy(v) or v
    end
    return copy
end

-- A stub region that keeps its alpha
local function Alpha(frame)
    frame.alpha = 1
    function frame:SetAlpha(alpha) self.alpha = alpha end
    function frame:GetAlpha() return self.alpha end
    return frame
end

-- A stub frame that keeps the scripts hooked on it
local function Hooks(frame)
    frame.hooks = {}
    function frame:HookScript(name, fn) self.hooks[name] = fn end
    return frame
end

-- A Blizzard unit frame as UnitFrame_Initialize leaves it: the unit and the name font string
local function UnitFrame(env, unit)
    local frame = env.CreateFrame()
    frame.unit = unit
    frame.name = Alpha(env.CreateFrame())
    return frame
end

-- A nameplate with Blizzard's unit frame (UnitFrame) and Plater's (unitFrame)
local function Plate(env, unit)
    return {
        unitToken = unit,
        GetUnit = function(self) return self.unitToken end,
        UnitFrame = UnitFrame(env, unit),
        unitFrame = {
            unitName = Alpha(env.CreateFrame()),
            ActorNameSpecial = Alpha(env.CreateFrame()),
            ActorTitleSpecial = Alpha(env.CreateFrame())
        }
    }
end

-- The AddOn's files on a faked client. options: cvars, perCharacter (CVar names the game keeps per character),
-- refused (CVar names SetCVar refuses), defaults (the game's own values, "0" for one not in it), guid (this character), secret (a value
-- the client keeps secret), db (ForeverAnonymousScreenshotsSettings from an earlier session)
local function Load(options)
    options = options or {}
    local env = Stubs.NewEnvironment()

    env.cvars = options.cvars or ClientCVars()
    env.perCharacter = options.perCharacter or {}
    env.refused = options.refused or {}
    env.locked = options.locked or {}
    env.cvarsLoaded = options.cvarsLoaded ~= false
    env.guid = options.guid or PLAYER_GUID
    env.combat = false
    env.InCombatLockdown = function() return env.combat end
    env.UnitGUID = function(unit) return unit == "player" and env.guid or nil end
    env.C_CVar = {
        -- value, default, stored for the account, stored per character, locked, secure, read only
        GetCVarInfo = function(name)
            local value = env.cvars[name]
            if value == nil then return nil end
            local perCharacter = env.perCharacter[name] == true
            return value, options.defaults and options.defaults[name] or "0", not perCharacter, perCharacter, env.locked[name] == true, false, false
        end,
        AreCVarsLoaded = function() return env.cvarsLoaded end,
        SetCVar = function(name, value)
            if env.refused[name] or env.cvars[name] == nil then return false end
            env.cvars[name] = value
            return true
        end
    }
    env.ForeverAnonymousScreenshotsSettings = options.db
    env.issecretvalue = function(value) return options.secret ~= nil and value == options.secret end

    -- units: token -> { player, pet, companion, owner (GUID), guid }
    env.units = {
        player = { player = true, guid = env.guid },
        pet = { pet = true, guid = "Pet-0-6842-0-1-1-0000000002" },
        target = { guid = NPC_GUID },
        nameplate1 = { player = true, guid = OTHER_PLAYER_GUID },
        nameplate2 = { guid = NPC_GUID }
    }
    env.UnitExists = function(unit) return env.units[unit] ~= nil end
    env.UnitIsPlayer = function(unit) return env.units[unit] ~= nil and env.units[unit].player == true end
    env.UnitPlayerControlled = function(unit)
        local info = env.units[unit]
        return info ~= nil and (info.player or info.pet) == true
    end
    env.UnitIsBattlePetCompanion = function(unit) return env.units[unit] ~= nil and env.units[unit].companion == true end
    env.UnitOwnerGUID = function(unit)
        if env.ownerRefused then error("restricted") end
        return env.units[unit] and env.units[unit].owner
    end
    env.UnitTokenFromGUID = function(guid)
        for unit, info in pairs(env.units) do
            if info.guid == guid then return unit end
        end
        return nil
    end

    -- tooltips: the callbacks registered with TooltipDataProcessor are kept to be called by the test
    env.Enum = { TooltipDataType = { Unit = 2, Corpse = 3, Item = 0 }, TooltipDataLineType = { UnitName = 2, UnitOwner = 16 } }
    env.preCalls, env.postCalls = {}, {}
    env.TooltipDataProcessor = {
        AllTypes = "ALL",
        AddTooltipPreCall = function(tooltipType, fn) env.preCalls[tooltipType] = fn end,
        AddTooltipPostCall = function(tooltipType, fn) env.postCalls[tooltipType] = fn end
    }
    env.GameTooltip = Hooks(Alpha(env.CreateFrame(nil, "GameTooltip")))
    function env.GameTooltip:GetPrimaryTooltipData() return env.tooltipData end

    -- unit frames and nameplates
    env.UnitFrame_Update = function() end
    env.CompactUnitFrame_UpdateName = function() end
    env.PlayerFrame = UnitFrame(env, "player")
    env.PetFrame = UnitFrame(env, "pet")
    env.TargetFrame = UnitFrame(env, "target")
    env.plates = { Plate(env, "nameplate1"), Plate(env, "nameplate2") }
    env.C_NamePlate = {
        GetNamePlates = function() return env.plates end,
        GetNamePlateForUnit = function(unit)
            for _, plate in ipairs(env.plates) do
                if plate.unitToken == unit then return plate end
            end
            return nil
        end
    }

    -- chat: ChatFrame1 docked (its tab sits in the dock), ChatFrame2 undocked with its own shown tab
    env.CHAT_FRAMES = { "ChatFrame1", "ChatFrame2" }
    for i, docked in ipairs({ true, false }) do
        local chatFrame = Alpha(env.CreateFrame(nil, "ChatFrame" .. i))
        chatFrame.isDocked = docked and 1 or nil
        local tab = Hooks(env.CreateFrame(nil, "ChatFrame" .. i .. "Tab"))
        tab:Show()
    end
    Alpha(env.CreateFrame(nil, "GeneralDockManager"))

    local ns = {}
    for _, file in ipairs(FILES) do
        local chunk = assert(loadfile(FOLDER .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverAnonymousScreenshots", ns)
    end
    ns.InitializeSavedData()
    ns.RegisterSlashCommands()
    return ns, env
end

-- The chat lines (without color codes) that contain a text
local function Printed(env, text)
    local found = {}
    for _, line in ipairs(env.printed) do
        local plain = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        if plain:find(text, 1, true) then found[#found + 1] = plain end
    end
    return found
end

--------------------------------------------------------------------------------
-- Name CVars
--------------------------------------------------------------------------------

H.test("on saves every shown name CVar and sets it to 0, off restores exactly those values", function()
    local ns, env = Load()
    ns.Apply()
    ns.SetAnonymousMode(true)

    H.same(env.cvars, {
        UnitNameOwn = "0",
        UnitNameFriendlyPlayerName = "0",
        UnitNameFriendlyMinionName = "0",
        UnitNameFriendlyPetName = "0",
        UnitNameEnemyPlayerName = "0",
        UnitNamePlayerGuild = "0",
        nameplateShowFriendlyPlayers = "0",
        UnitNameNPC = "1"
    }, "CVars while on (NPC names stay)")
    H.same(env.ForeverAnonymousScreenshotsSettings.anonCVars, { account = {
        UnitNameOwn = "1",
        UnitNameFriendlyPlayerName = "1",
        UnitNameFriendlyMinionName = "1",
        UnitNameFriendlyPetName = "1",
        UnitNamePlayerGuild = "1",
        nameplateShowFriendlyPlayers = "1"
    } }, "saved values (a CVar that was 0 needs none)")

    ns.SetAnonymousMode(false)
    H.same(env.cvars, ClientCVars(), "CVars after off")
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonCVars, nil, "nothing saved after off")
end)

H.test("a /reload with the mode on keeps it on, and off afterwards still restores the values from before", function()
    local ns, env = Load()
    ns.SetAnonymousMode(true)

    -- the client saved the CVars at 0 and ForeverAnonymousScreenshotsSettings with the old values
    local ns2, env2 = Load({ cvars = Copy(env.cvars), db = Copy(env.ForeverAnonymousScreenshotsSettings) })
    ns2.Apply()
    H.eq(env2.cvars.UnitNameOwn, "0", "still hidden after the reload")
    H.eq(env2.ForeverAnonymousScreenshotsSettings.anonCVars.account.UnitNameOwn, "1", "the value from before is kept, not the 0")
    H.eq(ns2.IsAnonymousModeActive(), true, "on after the reload")

    ns2.SetAnonymousMode(false)
    H.same(env2.cvars, ClientCVars(), "restored after the reload")
end)

H.test("a CVar the game keeps per character is saved and restored for each character", function()
    local perCharacter = { nameplateShowFriendlyPlayers = true }
    local ns, env = Load({ perCharacter = perCharacter })
    ns.SetAnonymousMode(true)
    H.same(env.ForeverAnonymousScreenshotsSettings.anonCVars.chars, { [PLAYER_GUID] = { nameplateShowFriendlyPlayers = "1" } },
        "the first character's own value")

    -- an alt logs in with the mode on: the account CVars are 0 already, its own CVar has its own value
    local altCVars = Copy(env.cvars)
    altCVars.nameplateShowFriendlyPlayers = "2"
    local ns2, env2 = Load({ cvars = altCVars, perCharacter = perCharacter, guid = ALT_GUID,
        db = Copy(env.ForeverAnonymousScreenshotsSettings) })
    ns2.Apply()
    H.eq(env2.cvars.nameplateShowFriendlyPlayers, "0", "the alt's own CVar hidden")
    H.eq(env2.ForeverAnonymousScreenshotsSettings.anonCVars.chars[ALT_GUID].nameplateShowFriendlyPlayers, "2", "the alt's own value")

    ns2.SetAnonymousMode(false)
    H.eq(env2.cvars.nameplateShowFriendlyPlayers, "2", "the alt gets its own value back")
    H.eq(env2.cvars.UnitNameOwn, "1", "the account CVars come back on the alt")
    H.same(env2.ForeverAnonymousScreenshotsSettings.anonCVars, { chars = { [PLAYER_GUID] = { nameplateShowFriendlyPlayers = "1" } } },
        "the first character's value waits for that character")

    -- the first character logs in again with the mode off: its own CVar is still 0 in its settings
    local firstCVars = Copy(env2.cvars)
    firstCVars.nameplateShowFriendlyPlayers = "0"
    local ns3, env3 = Load({ cvars = firstCVars, perCharacter = perCharacter, db = Copy(env2.ForeverAnonymousScreenshotsSettings) })
    ns3.Apply()
    H.eq(env3.cvars.nameplateShowFriendlyPlayers, "1", "restored at that character's login")
    H.eq(env3.ForeverAnonymousScreenshotsSettings.anonCVars, nil, "nothing left saved")
end)

H.test("no CVar is read or set before the client has loaded them (VARIABLES_LOADED)", function()
    -- the first character's own CVar waits saved, it logs in with the mode off; before VARIABLES_LOADED the client
    -- still answers its default, which equals the saved value
    local perCharacter = { nameplateShowFriendlyPlayers = true }
    local db = { anonMode = false, anonCVars = { chars = { [PLAYER_GUID] = { nameplateShowFriendlyPlayers = "1" } } } }
    local ns, env = Load({ perCharacter = perCharacter, db = db, cvarsLoaded = false })
    ns.Apply()
    H.same(env.ForeverAnonymousScreenshotsSettings.anonCVars, { chars = { [PLAYER_GUID] = { nameplateShowFriendlyPlayers = "1" } } },
        "the saved value is not dropped at PLAYER_ENTERING_WORLD")

    -- the character's own value arrives: 0, as the mode left it
    env.cvars.nameplateShowFriendlyPlayers = "0"
    env.cvarsLoaded = true
    env.FireEvent("VARIABLES_LOADED")
    H.eq(env.cvars.nameplateShowFriendlyPlayers, "1", "restored once the CVars are loaded")
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonCVars, nil, "nothing left saved")

    -- an alt with the mode on: its early value is not taken as its own
    local ns2, env2 = Load({ db = { anonMode = true }, cvarsLoaded = false })
    ns2.Apply()
    H.eq(env2.cvars.UnitNameOwn, "1", "nothing hidden before the CVars are loaded")
    H.eq(env2.ForeverAnonymousScreenshotsSettings.anonCVars, nil, "nothing saved before the CVars are loaded")
    env2.cvars.UnitNameOwn = "2"
    env2.cvarsLoaded = true
    env2.FireEvent("VARIABLES_LOADED")
    H.eq(env2.cvars.UnitNameOwn, "0", "hidden once loaded")
    H.eq(env2.ForeverAnonymousScreenshotsSettings.anonCVars.account.UnitNameOwn, "2", "the loaded value is the one saved")
end)

H.test("a saved CVar that is locked when the mode turns off keeps its value for a later try", function()
    local ns, env = Load()
    ns.SetAnonymousMode(true)
    env.locked.UnitNameOwn = true
    ns.SetAnonymousMode(false)
    H.eq(env.cvars.UnitNameOwn, "0", "a locked CVar is not set")
    H.same(env.ForeverAnonymousScreenshotsSettings.anonCVars, { account = { UnitNameOwn = "1" } }, "its value stays saved")
    env.locked.UnitNameOwn = nil
    ns.Apply()
    H.eq(env.cvars.UnitNameOwn, "1", "restored at the next apply")
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonCVars, nil, "nothing left saved")
end)

H.test("in combat the CVars wait for the end of combat and the chat says so, the frames change at once", function()
    local ns, env = Load()
    env.combat = true
    ns.SetAnonymousMode(true)
    H.eq(env.cvars.UnitNameOwn, "1", "CVars untouched in combat")
    H.eq(#Printed(env, "The name settings change when combat ends."), 1, "chat line")
    H.eq(env.PlayerFrame.name.alpha, 0, "the player frame's name is hidden in combat")
    H.eq(select(3, ns.GetAnonymousModeStatus()), true, "status: waiting for the end of combat")

    env.combat = false
    ns.OnCombatEndedAnonymousMode()
    H.eq(env.cvars.UnitNameOwn, "0", "CVars hidden after combat")
    H.eq(#Printed(env, "Anonymous mode: name settings hidden now that combat has ended."), 1, "chat line after combat")

    env.combat = true
    ns.SetAnonymousMode(false)
    H.eq(env.cvars.UnitNameOwn, "0", "restore waits in combat")
    env.combat = false
    ns.OnCombatEndedAnonymousMode()
    H.same(env.cvars, ClientCVars(), "restored after combat")
    H.eq(#Printed(env, "Anonymous mode: name settings restored now that combat has ended."), 1, "chat line")
    ns.OnCombatEndedAnonymousMode()
    H.eq(#Printed(env, "now that combat has ended"), 2, "nothing more to do after the next fight")
end)

H.test("a CVar the game refuses is not saved and is reported", function()
    local ns, env = Load({ refused = { UnitNameOwn = true } })
    ns.SetAnonymousMode(true)
    H.eq(env.cvars.UnitNameOwn, "1", "refused CVar unchanged")
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonCVars.account.UnitNameOwn, nil, "not saved, so off never sets it")
    H.eq(#Printed(env, "Failed to change 1 name setting(s) of the anonymous mode"), 1, "error line")
    ns.SetAnonymousMode(false)
    H.same(env.cvars, ClientCVars(), "the others restored")
end)

H.test("saved CVar values of an unknown shape are cleaned at load", function()
    local _, env = Load({ db = { anonMode = "yes", anonCVars = {
        account = { UnitNameOwn = 1, [5] = "1", UnitNameFriendlyPlayerName = "1" },
        chars = { [PLAYER_GUID] = "bad", [ALT_GUID] = { nameplateShowFriendlyPlayers = "1" } }
    } } })
    local db = env.ForeverAnonymousScreenshotsSettings
    H.eq(db.anonMode, false, "mode back to its default")
    H.same(db.anonCVars, {
        account = { UnitNameFriendlyPlayerName = "1" },
        chars = { [ALT_GUID] = { nameplateShowFriendlyPlayers = "1" } }
    }, "only CVar name -> value strings stay")

    local _, env2 = Load({ db = { anonCVars = "bad" } })
    H.eq(env2.ForeverAnonymousScreenshotsSettings.anonCVars, nil, "a store that is no table goes")
end)

--------------------------------------------------------------------------------
-- A session that ended without saving (FRV-1129)
--------------------------------------------------------------------------------

local REPAIRED = "Anonymous mode was still hiding names from the last session. Your name settings are back."
local DEFAULTS = {
    UnitNameFriendlyPlayerName = "1",
    UnitNameFriendlyMinionName = "1",
    UnitNameFriendlyPetName = "1",
    UnitNameEnemyPlayerName = "1",
    UnitNamePlayerGuild = "1"
}

-- The name CVars all at 0, as the mode leaves them in the client
local function HiddenCVars()
    local cvars = ClientCVars()
    for name in pairs(cvars) do
        if name ~= "UnitNameNPC" then cvars[name] = "0" end
    end
    return cvars
end

-- The game's defaults of the test's CVars, those without one at 0
local function DefaultCVars()
    local cvars = HiddenCVars()
    for name, value in pairs(DEFAULTS) do cvars[name] = value end
    return cvars
end

-- A finished session with the mode off: the saved data it leaves
local function FinishedSession(options)
    local ns, env = Load(options)
    ns.Apply()
    env.FireEvent("PLAYER_LOGOUT")
    return Copy(env.ForeverAnonymousScreenshotsSettings)
end

H.test("names a lost session left hidden come back at login with the values of the copy", function()
    local db = FinishedSession()
    H.eq(db.anonNormal.account.UnitNameOwn, "1", "the logout noted the normal values")
    H.eq(db.anonNormal.account.UnitNameEnemyPlayerName, "0", "also one that is off")

    -- the mode was switched on and the game ended without saving: the CVars are 0, the saved data is the older one
    local ns, env = Load({ cvars = HiddenCVars(), db = Copy(db), defaults = DEFAULTS })
    ns.Apply()
    H.same(env.cvars, ClientCVars(), "the player's own values, not the defaults")
    H.eq(#Printed(env, REPAIRED), 1, "the chat says so")
    ns.Apply()
    H.eq(#Printed(env, REPAIRED), 1, "once")
    env.FireEvent("PLAYER_LOGOUT")
    H.same(env.ForeverAnonymousScreenshotsSettings.anonNormal.account, db.anonNormal.account, "the copy stays")
end)

H.test("without a copy the game's defaults come back, only while every name is 0", function()
    local ns, env = Load({ cvars = HiddenCVars(), defaults = DEFAULTS })
    ns.Apply()
    H.same(env.cvars, DefaultCVars(), "the defaults")
    H.eq(#Printed(env, REPAIRED), 1, "chat line")

    local cvars = HiddenCVars()
    cvars.UnitNameOwn = "1"
    local ns2, env2 = Load({ cvars = Copy(cvars), defaults = DEFAULTS })
    ns2.Apply()
    H.same(env2.cvars, cvars, "one name on: the player's own choice")
    H.eq(#Printed(env2, REPAIRED), 0, "no chat line")
end)

H.test("names the player switched off himself never set off the repair", function()
    -- three of them, in a session that ended without saving
    local db = FinishedSession()
    local cvars = ClientCVars()
    cvars.UnitNameOwn, cvars.UnitNamePlayerGuild, cvars.UnitNameFriendlyPetName = "0", "0", "0"
    local ns, env = Load({ cvars = Copy(cvars), db = Copy(db), defaults = DEFAULTS })
    ns.Apply()
    H.same(env.cvars, cvars, "three off: nothing changed")
    H.eq(#Printed(env, REPAIRED), 0, "no chat line")

    -- all of them, in a finished session; the mode on and off in between changes nothing about it
    db = FinishedSession({ cvars = HiddenCVars(), db = { anonNormal = { account = { UnitNameOwn = "0" } } },
        defaults = DEFAULTS })
    local ns2, env2 = Load({ cvars = HiddenCVars(), db = Copy(db), defaults = DEFAULTS })
    ns2.Apply()
    ns2.SetAnonymousMode(true)
    ns2.SetAnonymousMode(false)
    H.same(env2.cvars, HiddenCVars(), "all off: nothing changed")
    H.eq(#Printed(env2, REPAIRED), 0, "no chat line")
    H.eq(#Printed(env2, "Anonymous mode off. Your names are still hidden. /fas reset shows them."), 1,
        "off promises nothing it did not do")
    H.eq(#Printed(env2, "restored"), 0, "nothing was restored")
end)

H.test("a second character gets the account's names back, the first one its own later", function()
    local perCharacter = { nameplateShowFriendlyPlayers = true }
    local db = FinishedSession({ perCharacter = perCharacter })
    db = FinishedSession({ perCharacter = perCharacter, guid = ALT_GUID, db = db })
    H.eq(db.anonNormal.chars[PLAYER_GUID].nameplateShowFriendlyPlayers, "1", "noted per character")
    H.eq(db.anonNormal.chars[ALT_GUID].nameplateShowFriendlyPlayers, "1", "for both")

    -- the first character's session was lost; the alt's own CVar was never hidden
    local cvars = HiddenCVars()
    cvars.nameplateShowFriendlyPlayers = "1"
    local ns, env = Load({ cvars = cvars, perCharacter = perCharacter, guid = ALT_GUID, db = db, defaults = DEFAULTS })
    ns.Apply()
    H.same(env.cvars, ClientCVars(), "the account's names are back on the alt")
    env.FireEvent("PLAYER_LOGOUT")

    -- the first character: the account's names are fine already, its own CVar is still 0
    cvars = ClientCVars()
    cvars.nameplateShowFriendlyPlayers = "0"
    local ns2, env2 = Load({ cvars = Copy(cvars), perCharacter = perCharacter, db = Copy(env.ForeverAnonymousScreenshotsSettings) })
    ns2.Apply()
    H.eq(env2.cvars.nameplateShowFriendlyPlayers, "1", "its own CVar is back")
    H.eq(#Printed(env2, REPAIRED), 1, "chat line")

    -- from then on that one CVar at 0 is the player's own choice, also after another lost session
    local ns3, env3 = Load({ cvars = Copy(cvars), perCharacter = perCharacter, db = Copy(env2.ForeverAnonymousScreenshotsSettings) })
    ns3.Apply()
    H.eq(env3.cvars.nameplateShowFriendlyPlayers, "0", "left alone")
end)

H.test("without a copy a second character's own names come back as the game's defaults too", function()
    local perCharacter = { nameplateShowFriendlyPlayers = true }
    local defaults = Copy(DEFAULTS)
    defaults.nameplateShowFriendlyPlayers = "1"
    local cvars = HiddenCVars()
    cvars.nameplateShowFriendlyPlayers = "1"
    local ns, env = Load({ cvars = cvars, perCharacter = perCharacter, guid = ALT_GUID, defaults = defaults })
    ns.Apply()
    H.eq(env.cvars.UnitNameFriendlyPlayerName, "1", "the account's defaults on the alt")
    env.FireEvent("PLAYER_LOGOUT")
    cvars = Copy(env.cvars)
    cvars.nameplateShowFriendlyPlayers = "0"
    local ns2, env2 = Load({ cvars = cvars, perCharacter = perCharacter, defaults = defaults,
        db = Copy(env.ForeverAnonymousScreenshotsSettings) })
    ns2.Apply()
    H.eq(env2.cvars.nameplateShowFriendlyPlayers, "1", "the first character's default at its login")
end)

H.test("a logout with the mode on puts the names back, the next login hides them again, off is exact", function()
    -- whether the game keeps what is set at the logout is not known: both ways end the same
    for _, isKept in ipairs({ true, false }) do
        local ns, env = Load({ defaults = DEFAULTS })
        ns.Apply()
        ns.SetAnonymousMode(true)
        local hidden = Copy(env.cvars)
        env.FireEvent("PLAYER_LOGOUT")
        H.same(env.cvars, ClientCVars(), "back while the AddOn does not run")
        H.eq(env.ForeverAnonymousScreenshotsSettings.anonCVars.account.UnitNameOwn, "1", "still saved")

        local ns2, env2 = Load({ cvars = isKept and Copy(env.cvars) or hidden, db = Copy(env.ForeverAnonymousScreenshotsSettings),
            defaults = DEFAULTS })
        ns2.Apply()
        H.eq(ns2.IsAnonymousModeActive(), true, "still on")
        H.same(env2.cvars, HiddenCVars(), "hidden again")
        H.eq(#Printed(env2, REPAIRED), 0, "nothing to repair")
        ns2.SetAnonymousMode(false)
        H.same(env2.cvars, ClientCVars(), "exactly the values from before")
        H.eq(#Printed(env2, "your name settings are restored"), 1, "and the chat says so")
    end

    -- in a fight the CVars cannot change: they stay hidden and saved
    local ns, env = Load()
    ns.Apply()
    ns.SetAnonymousMode(true)
    env.combat = true
    env.FireEvent("PLAYER_LOGOUT")
    H.eq(env.cvars.UnitNameOwn, "0", "untouched in a fight")
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonCVars.account.UnitNameOwn, "1", "still saved")
end)

H.test("a setting changed while the AddOn did not run is the one that comes back", function()
    local ns, env = Load()
    ns.Apply()
    ns.SetAnonymousMode(true)
    env.FireEvent("PLAYER_LOGOUT")
    local cvars = Copy(env.cvars)
    cvars.nameplateShowFriendlyPlayers = "2"
    local ns2, env2 = Load({ cvars = cvars, db = Copy(env.ForeverAnonymousScreenshotsSettings) })
    ns2.Apply()
    ns2.SetAnonymousMode(false)
    H.eq(env2.cvars.nameplateShowFriendlyPlayers, "2", "the newer value")
end)

H.test("/fas reset shows the names with the mode on, off and in the broken state", function()
    -- on: the values from before the mode, without a copy too
    local ns, env = Load({ defaults = DEFAULTS })
    ns.SetAnonymousMode(true)
    env.SlashCmdList.FAS("reset")
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonMode, false, "the mode is off")
    H.same(env.cvars, ClientCVars(), "the values from before")
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonCVars, nil, "nothing left saved")
    H.eq(#Printed(env, "Anonymous mode off, your name settings are back."), 1, "chat line")
    env.SlashCmdList.FAS("reset")
    H.eq(#Printed(env, "Anonymous mode off, your name settings are back."), 2, "off without a copy: the defaults")
    H.same(env.cvars, DefaultCVars(), "the game's defaults")
    env.SlashCmdList.FAS("reset")
    H.eq(#Printed(env, "Anonymous mode off, your name settings needed no change."), 1, "nothing to change")

    -- hidden within the session with nothing saved: the copy
    local db = FinishedSession()
    local ns2, env2 = Load({ db = Copy(db), defaults = DEFAULTS })
    ns2.Apply()
    env2.cvars = HiddenCVars()
    env2.SlashCmdList.FAS("reset")
    H.same(env2.cvars, ClientCVars(), "the values of the copy")

    -- a copy with every name off would leave them hidden: the defaults
    for name in pairs(db.anonNormal.account) do db.anonNormal.account[name] = "0" end
    local ns3, env3 = Load({ cvars = HiddenCVars(), db = db, defaults = DEFAULTS })
    ns3.Apply()
    env3.SlashCmdList.FAS("reset")
    H.same(env3.cvars, DefaultCVars(), "the game's defaults")
end)

H.test("a second /fas reset turns on the names a partly hidden copy holds as off (FRV-1133)", function()
    local OFFER = "4 name setting(s) that the game has on by default are off. Type /fas reset again to turn them on."
    local NO_CHANGE = "Anonymous mode off, your name settings needed no change."
    -- a lost session left every name at 0, the player switched one on, and the next logout noted that state
    local partly = HiddenCVars()
    partly.UnitNameOwn, partly.UnitNameEnemyPlayerName = "1", "1"
    local shown = DefaultCVars()
    shown.UnitNameOwn = "1"
    local db = FinishedSession({ cvars = Copy(partly), defaults = DEFAULTS })
    H.eq(db.anonNormal.account.UnitNamePlayerGuild, "0", "noted as the normal state")

    -- with the mode on a reset puts back exactly the values from before it, also after an offer
    local ns, env = Load({ cvars = Copy(partly), db = Copy(db), defaults = DEFAULTS })
    local fas = env.SlashCmdList.FAS
    ns.Apply()
    fas("reset")
    H.same(env.cvars, partly, "the first reset changes nothing")
    H.eq(#Printed(env, NO_CHANGE), 1, "it says so")
    H.eq(#Printed(env, OFFER), 1, "and how to get the names back")
    ns.SetAnonymousMode(true)
    fas("reset")
    H.same(env.cvars, partly, "exactly the values from before the mode")
    H.eq(#Printed(env, OFFER), 1, "no offer after a reset that changed something")

    -- with the mode off the second one turns them on and leaves what is on alone ("My name", off by default)
    fas("reset")
    H.eq(#Printed(env, OFFER), 2, "offered again")
    fas("reset")
    H.same(env.cvars, shown, "the names are back")
    H.eq(#Printed(env, "Anonymous mode off, your name settings are back."), 2, "chat line")
    fas("reset")
    H.same(env.cvars, shown, "a third one does not hide them again")
    H.eq(#Printed(env, OFFER), 2, "nothing left to offer")
    env.FireEvent("PLAYER_LOGOUT")
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonNormal.account.UnitNamePlayerGuild, "1", "noted as normal from now on")

    -- in a fight both wait for its end, the offer is said then
    local ns2, env2 = Load({ cvars = Copy(partly), db = Copy(db), defaults = DEFAULTS })
    ns2.Apply()
    env2.combat = true
    env2.SlashCmdList.FAS("reset")
    H.eq(#Printed(env2, OFFER), 0, "nothing offered in the fight")
    env2.combat = false
    ns2.OnCombatEndedAnonymousMode()
    H.eq(#Printed(env2, OFFER), 1, "offered after it")
    env2.combat = true
    env2.SlashCmdList.FAS("reset")
    H.same(env2.cvars, partly, "untouched in a fight")
    env2.combat = false
    ns2.OnCombatEndedAnonymousMode()
    H.same(env2.cvars, shown, "the names are back after the fight")
end)

H.test("in a fight the reset and the repair wait for its end", function()
    local db = FinishedSession()
    local ns, env = Load({ cvars = HiddenCVars(), db = Copy(db) })
    env.combat = true
    ns.Apply()
    H.eq(env.cvars.UnitNameOwn, "0", "the repair waits")
    env.FireEvent("PLAYER_LOGOUT")
    H.same(env.ForeverAnonymousScreenshotsSettings.anonNormal, db.anonNormal, "hidden names are not noted as normal")
    env.combat = false
    ns.OnCombatEndedAnonymousMode()
    H.same(env.cvars, ClientCVars(), "repaired after the fight")
    H.eq(#Printed(env, REPAIRED), 1, "chat line")

    ns.SetAnonymousMode(true)
    env.combat = true
    env.SlashCmdList.FAS("reset")
    H.eq(env.cvars.UnitNameOwn, "0", "the reset waits")
    H.eq(#Printed(env, "Anonymous mode off. The name settings change when combat ends."), 1, "and says so")
    env.combat = false
    ns.OnCombatEndedAnonymousMode()
    H.same(env.cvars, ClientCVars(), "reset after the fight")
end)

H.test("names the game refuses to show are not noted as normal, a copy of an unknown shape is cleaned", function()
    local db = FinishedSession()
    local ns, env = Load({ cvars = HiddenCVars(), db = Copy(db), refused = { UnitNameOwn = true } })
    ns.Apply()
    H.eq(#Printed(env, "Failed to change 1 name setting(s) of the anonymous mode"), 1, "error line")
    env.FireEvent("PLAYER_LOGOUT")
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonNormal.account.UnitNameOwn, "1", "the copy keeps the player's value")

    local _, env2 = Load({ db = { anonNormal = { account = { UnitNameOwn = 1, UnitNamePlayerGuild = "1" }, chars = 5,
        checked = "x" } } })
    H.same(env2.ForeverAnonymousScreenshotsSettings.anonNormal, { account = { UnitNamePlayerGuild = "1" } }, "only name -> value stays")
end)

--------------------------------------------------------------------------------
-- Companions (FRV-1189): their CVar joined later, saved data from before it knows nothing about it
--------------------------------------------------------------------------------

-- The CVars with companion names on, which the game has off by default
local function WithCompanions(cvars, value)
    cvars[COMPANIONS] = value or "1"
    return cvars
end

H.test("companion names hide with the mode and come back exactly, on or off before it", function()
    for _, value in ipairs({ "1", "0" }) do
        local before = WithCompanions(ClientCVars(), value)
        local ns, env = Load({ cvars = Copy(before), defaults = DEFAULTS })
        ns.Apply()
        ns.SetAnonymousMode(true)
        H.eq(env.cvars[COMPANIONS], "0", "hidden")
        env.FireEvent("PLAYER_LOGOUT")
        H.same(env.cvars, before, "back while the AddOn does not run")
        local ns2, env2 = Load({ cvars = Copy(env.cvars), db = Copy(env.ForeverAnonymousScreenshotsSettings), defaults = DEFAULTS })
        ns2.Apply()
        H.eq(env2.cvars[COMPANIONS], "0", "hidden again after the /reload")
        ns2.SetAnonymousMode(false)
        H.same(env2.cvars, before, "exactly as before")
    end

    -- a lost session: the copy knows them
    local db = FinishedSession({ cvars = WithCompanions(ClientCVars()), defaults = DEFAULTS })
    local ns, env = Load({ cvars = WithCompanions(HiddenCVars(), "0"), db = db, defaults = DEFAULTS })
    ns.Apply()
    H.same(env.cvars, WithCompanions(ClientCVars()), "repaired with the others")
end)

H.test("saved values from before companions were hidden: the mode on at the update", function()
    -- the earlier version hid the others and left the companions shown
    local ns, env = Load({ defaults = DEFAULTS })
    ns.Apply()
    ns.SetAnonymousMode(true)
    local db = Copy(env.ForeverAnonymousScreenshotsSettings)
    local ns2, env2 = Load({ cvars = WithCompanions(HiddenCVars()), db = Copy(db), defaults = DEFAULTS })
    ns2.Apply()
    H.eq(env2.cvars[COMPANIONS], "0", "hidden from now on")
    ns2.SetAnonymousMode(false)
    H.same(env2.cvars, WithCompanions(ClientCVars()), "all as before")

    -- the same when a reset ends it, also when the game refused to hide them
    for _, refused in ipairs({ false, true }) do
        local ns3, env3 = Load({ cvars = WithCompanions(HiddenCVars()), db = Copy(db), defaults = DEFAULTS,
            refused = { [COMPANIONS] = refused or nil } })
        ns3.Apply()
        env3.SlashCmdList.FAS("reset")
        H.same(env3.cvars, WithCompanions(ClientCVars()), "reset, refused: " .. tostring(refused))
    end
end)

H.test("a copy from before companions were hidden never counts them as off", function()
    local old = FinishedSession({ defaults = DEFAULTS })
    H.eq(old.anonNormal.account[COMPANIONS], nil, "the older copy does not know them")

    -- nothing lost: a login and a reset leave them on
    local shown = WithCompanions(ClientCVars())
    local ns, env = Load({ cvars = Copy(shown), db = Copy(old), defaults = DEFAULTS })
    ns.Apply()
    env.SlashCmdList.FAS("reset")
    H.same(env.cvars, shown, "nothing changed")
    env.FireEvent("PLAYER_LOGOUT")
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonNormal.account[COMPANIONS], "1", "noted from now on")

    -- the earlier version's session was lost: companions still shown do not stop the repair, and stay
    for _, db in ipairs({ old, {} }) do
        local ns2, env2 = Load({ cvars = WithCompanions(HiddenCVars()), db = Copy(db), defaults = DEFAULTS })
        ns2.Apply()
        H.eq(#Printed(env2, REPAIRED), 1, "repaired")
        H.eq(env2.cvars.UnitNameFriendlyPlayerName, "1", "player names back")
        H.eq(env2.cvars[COMPANIONS], "1", "companions left alone")
    end

    -- this version's session was lost before its first logout: the game's default for them, the only value known
    local defaults = WithCompanions(Copy(DEFAULTS))
    local ns3, env3 = Load({ cvars = WithCompanions(HiddenCVars(), "0"), db = Copy(old), defaults = defaults })
    ns3.Apply()
    H.same(env3.cvars, shown, "not left hidden")

    -- companions alone at 0 are the player's own choice, also where the game has them on by default
    local ns4, env4 = Load({ cvars = WithCompanions(ClientCVars(), "0"), db = Copy(old), defaults = defaults })
    ns4.Apply()
    H.same(env4.cvars, WithCompanions(ClientCVars(), "0"), "left off")
    H.eq(#Printed(env4, REPAIRED), 0, "no chat line")

    -- a copy with every other name off: a reset turns the defaults on and keeps the companions
    for name in pairs(old.anonNormal.account) do old.anonNormal.account[name] = "0" end
    local ns5, env5 = Load({ cvars = WithCompanions(HiddenCVars()), db = old, defaults = DEFAULTS })
    ns5.Apply()
    env5.SlashCmdList.FAS("reset")
    H.same(env5.cvars, WithCompanions(DefaultCVars()), "the defaults, companions still shown")
end)

H.test("a companion's name on frames and its tooltip hide, by the game's answer, its owner or the owner's line", function()
    local ns, env = Load()
    ns.SetAnonymousMode(true)
    local preUnit, tooltip = env.preCalls[2], env.GameTooltip
    local function Target(info)
        info.guid = COMPANION_GUID
        env.units.target = info
        env.UnitFrame_Update(env.TargetFrame)
        return env.TargetFrame.name.alpha, preUnit(tooltip, { type = 2, guid = COMPANION_GUID })
    end
    H.same({ Target({ companion = true }) }, { 0, true }, "the game calls it a companion")
    H.same({ Target({ owner = OTHER_PLAYER_GUID }) }, { 0, true }, "a player owns it")
    H.same({ Target({ owner = NPC_GUID }) }, { 1 }, "an NPC owns it")
    H.same({ Target({}) }, { 1 }, "a critter")
    env.ownerRefused = true
    H.same({ Target({}) }, { 1 }, "the owner cannot be asked: no error")

    -- no unit token, or one that says nothing: the line with the owner's name decides
    env.units.target = nil
    local function Line(line)
        return preUnit(tooltip, { type = 2, guid = COMPANION_GUID, lines = { { type = 2, leftText = "Mechanical Squirrel" }, line } })
    end
    H.eq(Line({ type = 16, guid = OTHER_PLAYER_GUID }), true, "companion, minion or pet of a player")
    H.eq(Line({ type = 16 }), true, "an owner that is not told")
    H.eq(Line({ type = 16, guid = NPC_GUID }), nil, "an NPC's minion")
    H.eq(Line({ type = 0 }), nil, "no owner")

    -- values the client keeps secret: no error, an owner that cannot be read counts as a player, the rest stays
    local SECRET = "secret"
    local ns2, env2 = Load({ secret = SECRET })
    ns2.SetAnonymousMode(true)
    env2.units.target = { guid = COMPANION_GUID, owner = SECRET }
    env2.UnitIsBattlePetCompanion = function() return SECRET end
    env2.UnitFrame_Update(env2.TargetFrame)
    H.eq(env2.TargetFrame.name.alpha, 1, "secret answers about the unit")
    local function Stopped(lines)
        return env2.preCalls[2](env2.GameTooltip, { type = 2, guid = COMPANION_GUID, lines = lines })
    end
    H.eq(Stopped(SECRET), nil, "secret lines")
    H.eq(Stopped({ SECRET, { type = SECRET } }), nil, "a secret line, a secret type")
    H.eq(Stopped({ { type = 16, guid = SECRET } }), true, "a secret owner")
end)

--------------------------------------------------------------------------------
-- Frames, tooltips, chat, login line, slash command
--------------------------------------------------------------------------------

H.test("names on unit frames and nameplates hide for players and pets only, and come back", function()
    local ns, env = Load()
    ns.SetAnonymousMode(true)
    H.eq(env.PlayerFrame.name.alpha, 0, "player frame")
    H.eq(env.PetFrame.name.alpha, 0, "pet frame")
    H.eq(env.TargetFrame.name.alpha, 1, "an NPC target keeps its name")
    local playerPlate, npcPlate = env.plates[1], env.plates[2]
    H.eq(playerPlate.UnitFrame.name.alpha, 0, "Blizzard nameplate of a player")
    H.eq(playerPlate.unitFrame.unitName.alpha, 0, "Plater name of a player")
    H.eq(playerPlate.unitFrame.ActorNameSpecial.alpha, 0, "Plater name-only name of a player")
    H.eq(playerPlate.unitFrame.ActorTitleSpecial.alpha, 0, "Plater title of a player")
    H.eq(npcPlate.UnitFrame.name.alpha, 1, "NPC nameplate")
    H.eq(npcPlate.unitFrame.unitName.alpha, 1, "Plater NPC name")

    -- Blizzard's update after a new target: the hook runs after UnitFrame_Update
    env.units.target = { player = true, guid = OTHER_PLAYER_GUID }
    env.UnitFrame_Update(env.TargetFrame)
    H.eq(env.TargetFrame.name.alpha, 0, "a player target hides on the next update")

    -- a plate reused for an NPC gets its names back when it appears
    env.units.nameplate1 = { guid = NPC_GUID }
    env.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate1")
    H.eq(playerPlate.unitFrame.unitName.alpha, 1, "reused plate shows the NPC's name")

    env.units.nameplate1 = { player = true, guid = OTHER_PLAYER_GUID }
    env.FireEvent("NAME_PLATE_UNIT_ADDED", "nameplate1")
    ns.SetAnonymousMode(false)
    H.eq(env.PlayerFrame.name.alpha, 1, "player frame back")
    H.eq(env.TargetFrame.name.alpha, 1, "target frame back")
    H.eq(playerPlate.unitFrame.unitName.alpha, 1, "Plater name back")
    H.eq(playerPlate.UnitFrame.name.alpha, 1, "Blizzard nameplate name back")
end)

H.test("player, pet and corpse tooltips are stopped before they show, NPC and other tooltips stay", function()
    local ns, env = Load()
    ns.SetAnonymousMode(true)
    local preUnit, preCorpse, post = env.preCalls[2], env.preCalls[3], env.postCalls.ALL
    local tooltip = env.GameTooltip

    H.eq(preUnit(tooltip, { type = 2, guid = OTHER_PLAYER_GUID }), true, "a player's tooltip is stopped")
    H.eq(tooltip.alpha, 0, "and invisible if it was shown")
    H.eq(preUnit(tooltip, { type = 2, guid = "Pet-0-6842-0-1-1-0000000002" }), true, "a pet's tooltip")
    H.eq(preUnit(tooltip, { type = 2, guid = "Player-6842-00FFFFFF" }), true, "a player without a unit token")
    H.eq(preCorpse(tooltip, { type = 3, guid = "Corpse-0-1" }), true, "a corpse's tooltip")
    H.eq(preUnit(tooltip, { type = 2, guid = NPC_GUID }), nil, "an NPC's tooltip goes on")
    post(tooltip, { type = 2, guid = NPC_GUID })
    H.eq(tooltip.alpha, 1, "visible again for the NPC")

    -- another AddOn shows the tooltip again after the stopped SetUnit: OnShow keeps it invisible
    env.tooltipData = { type = 2, guid = OTHER_PLAYER_GUID }
    tooltip.hooks.OnShow(tooltip)
    H.eq(tooltip.alpha, 0, "shown again for a player: invisible")
    env.tooltipData = nil
    tooltip.hooks.OnTooltipCleared(tooltip)
    tooltip.hooks.OnShow(tooltip)
    H.eq(tooltip.alpha, 1, "a text tooltip afterwards is visible")

    ns.SetAnonymousMode(false)
    H.eq(preUnit(tooltip, { type = 2, guid = OTHER_PLAYER_GUID }), nil, "off: player tooltips show")
end)

H.test("the chat windows hide and come back, undocked tabs too", function()
    local ns, env = Load()
    ns.SetAnonymousMode(true)
    H.eq(env.ChatFrame1.alpha, 0, "docked chat frame")
    H.eq(env.ChatFrame2.alpha, 0, "undocked chat frame")
    H.eq(env.GeneralDockManager.alpha, 0, "the dock with the docked tabs")
    H.eq(env.ChatFrame1Tab:IsShown(), true, "a docked tab is left to the dock")
    H.eq(env.ChatFrame2Tab:IsShown(), false, "an undocked tab is hidden")

    -- Blizzard shows the undocked tab again while laying out the chat
    env.ChatFrame2Tab:Show()
    env.ChatFrame2Tab.hooks.OnShow(env.ChatFrame2Tab)
    H.eq(env.ChatFrame2Tab:IsShown(), false, "hidden again")

    ns.SetAnonymousMode(false)
    H.eq(env.ChatFrame1.alpha, 1, "chat frame back")
    H.eq(env.ChatFrame2.alpha, 1, "undocked chat frame back")
    H.eq(env.GeneralDockManager.alpha, 1, "dock back")
    H.eq(env.ChatFrame2Tab:IsShown(), true, "undocked tab back")
end)

H.test("with \"Also hide the chat windows\" off the names hide and the chat stays (FRV-590)", function()
    local ns, env = Load()
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonHideChat, true, "on by default")
    ns.SetAnonymousHideChat(false)
    ns.SetAnonymousMode(true)
    H.eq(env.cvars.UnitNameOwn, "0", "name CVars hidden")
    H.eq(env.PlayerFrame.name.alpha, 0, "the player frame's name hidden")
    H.eq(env.preCalls[2](env.GameTooltip, { type = 2, guid = OTHER_PLAYER_GUID }), true, "player tooltips hidden")
    H.same({ env.ChatFrame1.alpha, env.ChatFrame2.alpha, env.GeneralDockManager.alpha, env.ChatFrame2Tab:IsShown() },
        { 1, 1, 1, true }, "the chat stays")
    H.eq(#Printed(env, "Anonymous mode on: player and pet names and player tooltips are hidden, the chat windows stay."), 1,
        "on line")
    H.eq(env.JimsForeverAddOns:GetLoginLine("ForeverAnonymousScreenshots"),
        "|cFFFF8000Forever Anonymous Screenshots: anonymous mode is on (names and player tooltips hidden), /fas off turns it off|r",
        "login line")

    -- switched while the mode is on
    ns.SetAnonymousHideChat(true)
    H.same({ env.ChatFrame1.alpha, env.ChatFrame2Tab:IsShown() }, { 0, false }, "ticked: the chat hides at once")
    ns.SetAnonymousHideChat(false)
    H.same({ env.ChatFrame1.alpha, env.ChatFrame2Tab:IsShown() }, { 1, true }, "unticked: it is back at once")
    env.ChatFrame2Tab.hooks.OnShow(env.ChatFrame2Tab)
    H.eq(env.ChatFrame2Tab:IsShown(), true, "a tab Blizzard shows again stays shown")

    ns.SetAnonymousMode(false)
    H.same(env.cvars, ClientCVars(), "the name CVars come back exactly")
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonHideChat, false, "the box keeps its value while the mode is off")
    H.eq(#Printed(env, "Anonymous mode off: names and tooltips are back, your name settings are restored."), 1, "off line")
    local _, env2 = Load({ db = { anonHideChat = "bad" } })
    H.eq(env2.ForeverAnonymousScreenshotsSettings.anonHideChat, true, "a value of another kind gets the default")
end)

H.test("the key binding does what /fas does, also in a fight", function()
    local ns, env = Load()
    env.ForeverAnonymousScreenshots_Toggle()
    H.eq(env.cvars.UnitNameOwn, "0", "on")
    H.eq(#Printed(env, "Anonymous mode on:"), 1, "the same answer")
    env.combat = true
    env.ForeverAnonymousScreenshots_Toggle()
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonMode, false, "off")
    H.eq(env.cvars.UnitNameOwn, "0", "the CVars wait for the end of the fight")
    H.eq(#Printed(env, "The name settings change when combat ends."), 1, "and the chat says so")
    env.combat = false
    ns.OnCombatEndedAnonymousMode()
    H.same(env.cvars, ClientCVars(), "restored after it")
    local file = assert(io.open(FOLDER .. "/Bindings.xml")):read("*a")
    H.eq(file:find("ForeverAnonymousScreenshots_Toggle();", 1, true) ~= nil, true, "Bindings.xml calls it")
    H.eq(env["BINDING_NAME_" .. file:match('Binding name="([%u_]+)"')], "Toggle anonymous mode", "its name in the keybindings")
end)

H.test("the login line warns in orange while the mode is on", function()
    local ns, env = Load()
    local JFA = env.JimsForeverAddOns
    H.eq(JFA:GetLoginLine("ForeverAnonymousScreenshots"), nil, "no line while off")
    ns.SetAnonymousMode(true)
    H.eq(JFA:GetLoginLine("ForeverAnonymousScreenshots"),
        "|cFFFF8000Forever Anonymous Screenshots: anonymous mode is on (names, chat and player tooltips hidden), /fas off turns it off|r",
        "orange reminder with the command")
end)

H.test("/fas toggles, takes on, off and debug, and rejects anything else", function()
    local _, env = Load()
    local fas = env.SlashCmdList.FAS
    fas("")
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonMode, true, "the bare command turns it on")
    H.eq(#Printed(env, "Anonymous mode on: player and pet names, the chat and player tooltips are hidden."), 1, "on line")
    fas(" ON ")
    H.eq(#Printed(env, "Anonymous mode is already on."), 1, "already on")
    fas("debug")
    H.eq(#Printed(env, "Anonymous mode: on, chat windows hidden: true, saved name settings: 6, waiting for the end of combat: false"),
        1, "debug line")
    fas("maybe")
    H.eq(#Printed(env, "Failed to find subcommand 'maybe'. Use /fas help to see available commands"), 1, "no such command")
    fas("off now")
    H.eq(#Printed(env, "Wrong number of arguments for 'off' (expected 0)"), 1, "too many arguments")
    H.eq(env.ForeverAnonymousScreenshotsSettings.anonMode, true, "both changed nothing")
    fas("off")
    H.eq(#Printed(env, "Anonymous mode off: names, chat and tooltips are back, your name settings are restored."), 1, "off line")
    fas("off")
    H.eq(#Printed(env, "Anonymous mode is already off."), 1, "already off")
    fas("help")
    for _, command in ipairs({ "/fas -", "/fas on -", "/fas off -", "/fas reset -", "/fas options -", "/fas debug -", "/fas help -" }) do
        H.eq(#Printed(env, command), 1, "the help lists " .. command)
    end
end)

H.test("other AddOns learn whether the chat is hidden and when that changes", function()
    local ns, env = Load()
    local api, seen = env.ForeverAnonymousScreenshotsAPI, {}
    H.eq(api.version, 1)
    api.OnChatChanged("no function")
    api.OnChatChanged(function() error("another AddOn's error") end)
    api.OnChatChanged(function() seen[#seen + 1] = api.IsChatHidden() end)
    ns.SetAnonymousMode(true)
    ns.SetAnonymousHideChat(false)
    ns.SetAnonymousHideChat(true)
    ns.SetAnonymousMode(false)
    H.same(seen, { true, false, true, false }, "told each time, past the other one's error")
    H.same(env.cvars, ClientCVars(), "and the mode does its work")

    -- asked before the saved data is loaded
    ns.saved = nil
    H.eq(api.IsChatHidden(), false, "nothing hidden yet")
end)

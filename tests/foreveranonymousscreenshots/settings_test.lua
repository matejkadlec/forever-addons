local H = require("harness")
local P = require("settings_page")

-- ForeverAnonymousScreenshots' settings page on a faked client, with every file of its .toc: the two boxes both ways,
-- their tooltips, the one that does not count greyed with the reason, the page without sets, and the command that opens it.

local Copy, Click, Tip, Printed = P.Copy, P.Click, P.Tip, P.Printed
local ADDON, SAVED = "ForeverAnonymousScreenshots", "ForeverAnonymousScreenshotsSettings"

-- A client whose name CVars the mode can change
local function Setup(env)
    local cvars = { UnitNameOwn = "1", UnitNameFriendlyPlayerName = "1" }
    env.cvars = cvars
    env.C_CVar = {
        GetCVarInfo = function(name)
            if cvars[name] then return cvars[name], "1", true, false, false, false, false end
        end,
        AreCVarsLoaded = function() return true end,
        SetCVar = function(name, value)
            cvars[name] = value
            return true
        end
    }
    env.EventRegistry = { RegisterCallback = function() end }
    env.C_Timer.NewTicker = function() return { Cancel = function() end } end
end

local function Login(db)
    local _, env, Control = P.Login({ addon = ADDON, saved = SAVED, db = db, Setup = Setup })
    env.FireEvent("PLAYER_ENTERING_WORLD")
    return env, Control
end

H.test("a new install: the mode is off, the chat would hide with it, nothing is said and nothing changes", function()
    local env, Control = Login(nil)
    H.same(env[SAVED], { anonMode = false, anonHideChat = true }, "saved data")
    H.same({ Control("anonMode").checked, Control("anonHideChat").checked }, { false, true }, "the boxes")
    H.eq(env.cvars.UnitNameOwn, "1", "names stay")
    H.eq(Printed(env):find("[FAS]", 1, true), nil, "no line of its own")
end)

H.test("both boxes work both ways and follow the command", function()
    local env, Control = Login(nil)
    Click(Control("anonMode"))
    H.same({ env[SAVED].anonMode, env.cvars.UnitNameOwn }, { true, "0" }, "on")
    Click(Control("anonHideChat"))
    H.eq(env[SAVED].anonHideChat, false, "the chat stays")
    env.SlashCmdList.FAS("off")
    H.eq(Control("anonMode").checked, false, "the page follows /fas")
    H.same({ env[SAVED].anonMode, env.cvars.UnitNameOwn }, { false, "1" }, "off")
    env.SlashCmdList.FAS("on")
    H.eq(Control("anonMode").checked, true)

    -- the next session starts as this one ended
    local env2, Control2 = Login(Copy(env[SAVED]))
    H.same({ Control2("anonMode").checked, Control2("anonHideChat").checked }, { true, false }, "after a /reload")
    H.eq(env2.ForeverAnonymousScreenshotsAPI.IsChatHidden(), false, "the chat stays there too")
end)

H.test("the tooltips say what a box does, its default and why it does not count", function()
    local env, Control = Login(nil)
    local function Has(name, part)
        local tip = Tip(env, Control(name))
        H.eq(tip:find(part, 1, true) ~= nil, true, part .. " in: " .. tip)
    end
    Has("anonMode", "Default: Off")
    Has("anonMode", "/fas reset")
    Has("anonHideChat", "Default: On")
    Has("anonHideChat", 'Needs "Anonymous mode".')
    H.eq(Control("anonHideChat").enabled, false, "greyed while the mode is off")
    Click(Control("anonMode"))
    H.eq(Control("anonHideChat").enabled, true, "counts with the mode on")
    H.eq(Tip(env, Control("anonHideChat")):find("Needs", 1, true), nil)
end)

H.test("/fas options opens the page, not in a fight; the game's Defaults leave the mode alone", function()
    local env, Control = Login(nil)
    env.SlashCmdList.FAS("options")
    H.eq(env.opened, "Anonymous Screenshots")
    env.opened = nil
    env.InCombatLockdown = function() return true end
    env.SlashCmdList.FAS("options")
    H.eq(env.opened, nil)
    H.eq(Printed(env):find("Failed to open settings. Not available in combat", 1, true) ~= nil, true)
    env.InCombatLockdown = function() return false end
    Click(Control("anonMode"))
    env.ForeverAnonymousScreenshotsSettingsPanel.OnDefault()
    H.eq(env[SAVED].anonMode, true)
end)

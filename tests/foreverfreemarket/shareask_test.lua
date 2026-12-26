-- ForeverFreeMarket: the dialog that offers the deal for shared market data (FRV-1171, ui/ShareAsk.lua). Rules:
--   * once per account: some seconds after the first loading screen, until it is answered; an account of an always-on
--     version is asked too, an answered one never
--   * two buttons of the same size, both answer, are saved and close it; Esc or a logout without an answer saves nothing and
--     it comes again at the next login, not in this one
--   * never in a fight, over the tour (a new install's welcome and a tour that waits included) or while the marketplace is
--     off: it waits, and goes away and comes back when one of them starts while it is up
--   * "Share market data" in the settings answers it as well, has the same text as its tooltip and is not reset by Defaults
--   * the text names what is sent now, what later and what never, and never says that a changed copy is noticed
-- What it looks like is the in-game test's job. What the answer does to the channel: share_test.lua

local H = require("harness")

local ADDON = "addons/ForeverFreeMarket"

-- An account logged in: saved = its ForeverMarketDB (nil: a new install). Pass(seconds) runs the timers
local function Login(saved)
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "ui/TourCover.lua", "ui/Tour.lua", "ui/ShareAsk.lua", "share/", "core/SlashCommands.lua" },
        function(env)
            env.timers = {}
            env.C_Timer = { After = function(delay, callback) env.timers[#env.timers + 1] = { at = env.clock + delay, callback = callback } end }
            env.InCombatLockdown = function() return env.locked == true end
        end)
    env.ForeverMarketDB = saved
    FM.ViewChanged = function() end
    FM.InitializeSavedData()
    FM.RegisterSlashCommands()
    local function Pass(seconds)
        for _ = 1, seconds * 2 do
            env.clock = env.clock + 0.5
            local waiting = env.timers
            env.timers = {}
            for _, timer in ipairs(waiting) do
                if timer.at <= env.clock then timer.callback() else env.timers[#env.timers + 1] = timer end
            end
        end
    end
    local function Up()
        local w = FM.ShareAskFrame()
        return w ~= nil and w:IsShown() and true or false
    end
    env.FireEvent("PLAYER_LOGIN")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    return FM, env, Pass, Up
end

-- The saved data of an account that has used the AddOn: its tour is closed
local function Used()
    return { version = 1, settings = {}, realms = {} }
end

H.test("share dialog: an account of an always-on version is asked some seconds after the login, once", function()
    local FM, env, Pass, Up = Login(Used())
    Pass(5)
    H.eq(Up(), false, "not at once")
    Pass(5)
    H.eq(Up(), true, "asked")
    H.eq(env.ForeverMarketDB.shareAnswer, nil, "no answer yet")
    local w = FM.ShareAskFrame()
    H.same({ w.yes.text, w.no.text, w.title.text }, { "Share and receive", "No, thanks", "Share market data?" }, "its texts")
    H.same({ w.yes:GetWidth(), w.yes:GetHeight() }, { w.no:GetWidth(), w.no:GetHeight() }, "two buttons of the same size")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    Pass(60)
    H.eq(Up(), true, "it stays until it is answered")
end)

for button, answer in pairs({ yes = "yes", no = "no" }) do
    H.test("share dialog: the button " .. button .. " saves the answer, and it is never asked again", function()
        local FM, env, Pass, Up = Login(Used())
        Pass(10)
        local w = FM.ShareAskFrame()
        w[button].scripts.OnClick(w[button])
        H.same({ Up(), FM.ShareAnswer(), FM.ShareOn() }, { false, answer, answer == "yes" }, "answered and closed")
        Pass(60)
        H.eq(Up(), false, "gone")
        local _, _, Later, UpLater = Login(env.ForeverMarketDB)
        Later(60)
        H.eq(UpLater(), false, "not at the next login")
    end)
end

H.test("share dialog: Esc saves nothing, it comes again at the next login only", function()
    local FM, env, Pass, Up = Login(Used())
    Pass(10)
    local special = false
    for _, name in ipairs(env.UISpecialFrames) do special = special or name == "ForeverMarketShareAsk" end
    H.eq(special, true, "Esc closes it")
    FM.ShareAskFrame():Hide() -- what Esc does with a frame of that list
    Pass(300)
    H.same({ Up(), FM.ShareAnswer(), FM.ShareOn() }, { false, nil, false }, "closed, not answered, nothing shared")
    local _, _, Later, UpLater = Login(env.ForeverMarketDB)
    Later(10)
    H.eq(UpLater(), true, "asked again at the next login")
end)

H.test("share dialog: it waits for the end of a fight, and leaves when one starts", function()
    local _, env, Pass, Up = Login(Used())
    env.locked = true
    Pass(60)
    H.eq(Up(), false, "not in the fight")
    env.locked = false
    Pass(3)
    H.eq(Up(), true, "after it")
    env.FireEvent("PLAYER_REGEN_DISABLED") -- InCombatLockdown is not true yet
    H.eq(Up(), false, "gone with the first blow")
    Pass(3)
    H.eq(Up(), false, "and not back")
    env.locked = true
    Pass(10)
    env.locked = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    Pass(3)
    H.eq(Up(), true, "back after the fight, it was not answered")
end)

H.test("share dialog: a new install sees the tour's welcome first, the question after the tour", function()
    local FM, _, Pass, Up = Login(nil)
    H.eq(FM.Tour().state, "new", "a new install")
    Pass(60)
    H.eq(Up(), false, "not over the welcome")
    FM.TourStart(FM.Tour())
    Pass(60)
    H.eq(Up(), false, "not while the tour runs, also while it waits for a window")
    FM.TourCommand("stop")
    Pass(3)
    H.eq(Up(), true, "after its end")
    FM.TourCommand("")
    Pass(3)
    H.eq(Up(), false, "/ffm tour started while it is up: gone")
    FM.TourCommand("stop")
    Pass(3)
    H.eq(Up(), true, "and back")
end)

H.test("share dialog: nothing is asked while the marketplace is off", function()
    local FM, _, Pass, Up = Login({ version = 1, settings = { marketEnabled = false }, realms = {} })
    Pass(60)
    H.eq(Up(), false, "there is nothing to share")
    FM.SetPartEnabled("market", true)
    Pass(3)
    H.eq(Up(), true, "switched on")
end)

H.test("share dialog: an answer in the settings closes it", function()
    local FM, _, Pass, Up = Login(Used())
    Pass(10)
    FM.SetShareAnswer(true)
    H.eq(Up(), false, "closed")
    Pass(60)
    H.eq(Up(), false, "and stays away")
end)

H.test("share dialog: the text says what is sent now, later and never, and makes no claim about changed copies", function()
    local FM = Login(Used())
    local text = FM.ShareAskText()
    for _, part in ipairs({ "only the version number of your copy", "prices from your full scans", "vendor prices you saw",
        "how your own listings ended", "your purchases, costs, profit or gold", "your character's name",
        "if you do not share, you get nothing from the others", "in the settings at any time" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part)
    end
    for _, word in ipairs({ "modif", "detect", "bypass", "tamper", "always on" }) do
        H.eq(text:lower():find(word, 1, true), nil, "no " .. word)
    end
end)

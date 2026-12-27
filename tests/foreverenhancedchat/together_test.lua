local H = require("harness")
local P = require("settings_page")

-- The three AddOns that were Forever Tweaks (FRV-1181), each logged in alone and all of them in one client, in any order:
-- none needs another, and the chat that Forever Anonymous Screenshots hides is not copied by Forever Enhanced Chat.

local FAS, FEC, FMT = "ForeverAnonymousScreenshots", "ForeverEnhancedChat", "ForeverMapTweaks"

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
    -- a chat window without lines, and the copy window's text box
    env.SELECTED_CHAT_FRAME = env.CreateFrame()
    env.SELECTED_CHAT_FRAME.GetNumMessages = function() return 0 end
    env.SELECTED_CHAT_FRAME.visibleLines = {}
    env.DEFAULT_CHAT_FRAME = env.SELECTED_CHAT_FRAME
    local create = env.CreateFrame
    env.CreateFrame = function(kind, name, parent, template)
        local frame = create(kind, name, parent, template)
        if template == "InputScrollFrameTemplate" then frame.EditBox, frame.CharCount = env.CreateFrame(), create() end
        return frame
    end
end

local function Login(first, others)
    local ns, env = P.Login({ addon = first, saved = first .. "Settings", others = others, Setup = Setup })
    env.others[first] = ns
    env.FireEvent("PLAYER_ENTERING_WORLD")
    return env
end

H.test("each one works alone", function()
    for addon, prefix in pairs({ [FAS] = "FAS", [FEC] = "FEC", [FMT] = "FMT" }) do
        local env = Login(addon)
        env.SlashCmdList[prefix]("help")
        local printed = P.Printed(env)
        H.eq(printed:find("[" .. prefix .. "] Available commands:", 1, true) ~= nil, true, addon .. " answers")
        H.eq(printed:find("Failed", 1, true), nil, addon .. " reports no error")
        for _, other in ipairs({ "FAS", "FEC", "FMT", "FTW" }) do
            H.eq(env.SlashCmdList[other] ~= nil, other == prefix, addon .. " has only its own command, " .. other)
        end
    end
end)

H.test("together, in any order: nothing is copied from a chat the anonymous mode hides", function()
    for _, order in ipairs({ { FAS, FEC, FMT }, { FEC, FAS, FMT }, { FMT, FEC, FAS } }) do
        local env = Login(order[1], { order[2], order[3] })
        local label = table.concat(order, ", ")
        H.eq(P.Printed(env):find("Failed", 1, true), nil, label .. ": no error")
        local applied, chat = 0, env.others[FEC]
        local Apply = chat.ApplyTweak
        chat.ApplyTweak = function(name)
            if name == "ChatCopy" then applied = applied + 1 end
            Apply(name)
        end
        env.SlashCmdList.FAS("on")
        H.eq(applied, 1, label .. ": chat copy is told")
        env.SlashCmdList.FEC("copy")
        H.eq(P.Printed(env):find("The anonymous mode hides the chat, nothing can be copied from it.", 1, true) ~= nil, true, label)
        env.others[FAS].SetAnonymousHideChat(false)
        env.SlashCmdList.FEC("copy")
        H.eq(P.Printed(env):find("nothing can be copied", 1, true), nil, label .. ": the chat stays, so does copying")
    end
end)

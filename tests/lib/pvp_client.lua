-- ForeverPvPGearing loaded whole on a faked client for its tests: Load(settings, data, before) returns the namespace
-- and its environment after the login (before(env) changes the client's answers first), SECRET is a hidden value,
-- Plain(env) the chat without color codes, Has(text, part) fails without the part. Timers run when the clock reaches
-- them: env.Advance(seconds)
local H = require("harness")

local P = { SECRET = { "secret" } }

local FOLDER = "addons/ForeverPvPGearing"
P.FILES = {}
for line in io.lines(FOLDER .. "/ForeverPvPGearing.toc") do
    local file = line:match("^([%w_\\]+%.lua)%s*$")
    -- the shared file has its own tests (tests/jimsforeveraddons)
    if file and file ~= "JimsForeverAddOns.lua" then P.FILES[#P.FILES + 1] = (file:gsub("\\", "/")) end
end

function P.Load(settings, data, before)
    local ns, env = H.LoadAddon(FOLDER, P.FILES, function(env)
        env.ForeverPvPGearingSettings, env.ForeverPvPGearingDB = settings, data
        env.issecretvalue = function(value) return value == P.SECRET end
        env.UnitGUID = function(unit)
            if unit == "player" then return "Player-6842-0B57A1" end
            return env.npcGUID
        end
        env.UnitNameUnmodified = function() return "Elfiehu", "Ntress" end
        env.UnitClass = function() return "Hunter", "HUNTER", 3 end
        env.clock = 1797500000
        env.GetServerTime = function() return env.clock end
        local timers = {}
        env.C_Timer = { After = function(delay, callback)
            timers[#timers + 1] = { at = env.clock + delay, callback = callback }
        end }
        function env.Advance(seconds)
            local stop = env.clock + seconds
            while true do
                local next
                for i, timer in ipairs(timers) do
                    if timer.at <= stop and (not next or timer.at < timers[next].at) then next = i end
                end
                if not next then break end
                local timer = table.remove(timers, next)
                env.clock = math.max(env.clock, timer.at)
                timer.callback()
            end
            env.clock = stop
        end
        local create = env.CreateFrame
        env.CreateFrame = function(...)
            local frame = create(...)
            frame.Text = create()
            function frame:SetChecked(on) self.checked = on end
            function frame:GetChecked() return self.checked end
            return frame
        end
        local category = { GetID = function() return 1 end }
        env.Settings = {
            RegisterCanvasLayoutCategory = function() return category end,
            RegisterCanvasLayoutSubcategory = function(_, _, name)
                env.pageName = name
                return category
            end,
            RegisterAddOnCategory = function() end
        }
        if before then before(env) end
    end)
    env.FireEvent("ADDON_LOADED", "ForeverPvPGearing")
    env.FireEvent("PLAYER_LOGIN")
    return ns, env
end

function P.Plain(env)
    return (table.concat(env.printed, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

function P.Has(text, part)
    if not text:find(part, 1, true) then
        error(string.format("%q is not in:\n%s", part, text), 2)
    end
end

return P

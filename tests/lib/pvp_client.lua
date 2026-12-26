-- ForeverPvPGearing loaded whole on a faked client for its tests: Load(settings, data, before) returns the namespace
-- and its environment after the login (before(env) changes the client's answers first), SECRET is a hidden value,
-- Plain(env) the chat without color codes, Marked(text) a text with its colors by name, Has(text, part) fails without the
-- part. Timers run when the clock reaches them: env.Advance(seconds). Every line any test prints is checked for its
-- colors (CheckLine)
local H = require("harness")

local P = { SECRET = { "secret" } }

local FOLDER = "addons/ForeverPvPGearing"
P.FILES = {}
for line in io.lines(FOLDER .. "/ForeverPvPGearing.toc") do
    local file = line:match("^([%w_\\]+%.lua)%s*$")
    -- the shared file has its own tests (tests/jimsforeveraddons)
    if file and file ~= "JimsForeverAddOns.lua" then P.FILES[#P.FILES + 1] = (file:gsub("\\", "/")) end
end

-- The rule of every chat line (FRV-1116): orange is the prefix only (and the shared settings code's [Undo] link), and a
-- color follows every link
local function CheckLine(line)
    local rest = line:gsub("^|cFFFF8000%[FPG%] ", ""):gsub("|cFFFF8000|Haddon:.-|h%[Undo%]|h", "")
    if rest:upper():find("|CFFFF8000", 1, true) then
        error("orange behind the prefix: " .. line, 3)
    elseif rest:find("|r[^|]") then
        error("no color behind a link: " .. line, 3)
    end
end

function P.Load(settings, data, before)
    local ns, env = H.LoadAddon(FOLDER, P.FILES, function(env)
        env.ForeverPvPGearingSettings, env.ForeverPvPGearingDB = settings, data
        local show = env.print
        env.print = function(line)
            CheckLine(line)
            show(line)
        end
        env.issecretvalue = function(value) return value == P.SECRET end
        env.UnitGUID = function(unit)
            if unit == "player" then return "Player-6842-0B57A1" end
            return env.npcGUID
        end
        env.UnitNameUnmodified = function() return "Elfiehu", "Ntress" end
        env.RegionalUniqueNamesEnabled = function() return true end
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
            frame.Text, frame.Slider = create(), create()
            -- as in the client: showing a hidden frame runs its OnShow
            function frame:Show()
                local was = self.shown
                self.shown = true
                if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
            end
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
        env.UIParent.GetHeight = function() return 768 end
        env.SOUNDKIT = { IG_QUEST_LIST_COMPLETE = 878, IG_CHARACTER_INFO_TAB = 841 }
        env.sounds = {}
        env.PlaySound = function(id) env.sounds[#env.sounds + 1] = id end
        -- the window: its tooltips as a list of lines, its menu as { [text] = its click }
        env.GameTooltip = env.CreateFrame()
        env.tip = {}
        function env.GameTooltip:SetOwner() env.tip = {} end
        function env.GameTooltip:SetText(text) env.tip = { text } end
        function env.GameTooltip:AddLine(text) env.tip[#env.tip + 1] = text end
        function env.GameTooltip:SetItemByID(id) env.tip = { "item " .. id } end
        -- the settings page: its question (env.popup), the slider's event, no key bound to the window
        env.StaticPopup_ShowCustomGenericConfirmation = function(info) env.popup = info end
        env.MinimalSliderWithSteppersMixin = { Event = { OnValueChanged = "OnValueChanged" } }
        env.GetBindingKey = function() end
        env.PanelTemplates_SetNumTabs = function() end
        env.PanelTemplates_SetTab = function(frame, index) frame.selectedTab = index end
        env.MenuUtil = { CreateContextMenu = function(owner, build)
            env.menu = {}
            build(owner, { CreateTitle = function() end, CreateButton = function(_, text, click)
                env.menu[text] = click
            end })
        end }
        if before then before(env) end
    end)
    env.FireEvent("ADDON_LOADED", "ForeverPvPGearing")
    env.FireEvent("PLAYER_LOGIN")
    return ns, env
end

-- Accept what is asked, after a click on this button of the settings page
function P.Confirm(env, button)
    env.popup = nil
    env["ForeverPvPGearingSettings" .. button].scripts.OnClick()
    env.popup.callback()
end

-- The settings with these set, the others at their defaults
function P.Settings(ns, over)
    local settings = {}
    for key, value in pairs(ns.DEFAULTS) do settings[key] = value end
    for key, value in pairs(over or {}) do settings[key] = value end
    return settings
end

function P.Plain(env)
    return (table.concat(env.printed, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- A text with its color codes as names: "<orange>[FPG] <yellow>Field of Honor: <white>week 1 ..."
local COLORS = { FF8000 = "orange", FFFF00 = "yellow", FFFFFF = "white", ["80D9FF"] = "blue", ["1AFF1A"] = "green",
    FF1A1A = "red", FF0000 = "error", ["0070DD"] = "rare" }
function P.Marked(text)
    return (text:gsub("|c[fF][fF](%x%x%x%x%x%x)", function(code)
        return "<" .. (COLORS[code:upper()] or code) .. ">"
    end):gsub("|r", ""))
end

function P.Has(text, part)
    if not text:find(part, 1, true) then
        error(string.format("%q is not in:\n%s", part, text), 2)
    end
end

return P

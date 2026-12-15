local H = require("harness")

-- ForeverSpellTimers loaded whole on stubs (FRV-644): what the bars show for a Hunter's casts and a Paladin's seal,
-- out of combat and with buffs the client hides, buff lists it refuses, on / off, the settings rows per class and
-- the slash command. The client's answers are faked here; whether the live client gives them like this is the
-- in-game test's job.

local FILES = { "Spells.lua", "Core.lua", "ForeverSpellTimers.lua", "SettingsPanel.lua" }
local HAWK, COMMAND, MIGHT = 1293241, 20375, 19740
local NAMES = { [HAWK] = "Summon Hawk", [COMMAND] = "Seal of Command", [MIGHT] = "Blessing of Might",
    [21084] = "Seal of Righteousness" }
local SECRET = { "secret" }

-- Frames whose bar contents and controls the tests read
local function AddWidgets(env)
    local create = env.CreateFrame
    env.CreateFrame = function(kind, name, parent)
        local frame = create(kind, name, parent)
        -- not in .text as in the plain stubs: the settings page keeps a label of its own there
        function frame:SetText(text) self.shownText = text end
        function frame:GetText() return self.shownText end
        function frame:SetFormattedText(format, ...) self.shownText = string.format(format, ...) end
        function frame:SetValue(value) self.value = value end
        function frame:SetTexture(texture) self.texture = texture end
        function frame:SetStatusBarColor(r, g, b) self.color = { r, g, b } end
        function frame:SetChecked(on) self.checked = on end
        function frame:GetChecked() return self.checked end
        function frame:HasFocus() return false end
        function frame:GetObjectType() return kind end
        if kind == "CheckButton" or kind == "Slider" then
            frame.Text = env.CreateFrame()
            frame.Low, frame.High = env.CreateFrame(), env.CreateFrame()
        end
        return frame
    end
end

-- Load the AddOn for one class; env.buffs: { id, spellID, expires, duration } each, hidden while env.fighting
local function Load(class, saved)
    local texts = {}
    local ns, env = H.LoadAddon("addons/ForeverSpellTimers", FILES, function(env)
        AddWidgets(env)
        env.ForeverSpellTimersSettings = saved
        env.clock = 100
        env.buffs = {}
        env.UnitClass = function() return class, class end
        env.issecretvalue = function(value) return value == SECRET end
        env.issecrettable = function(value) return value.hidden == true end
        env.C_Spell = {
            GetSpellName = function(id) return NAMES[id] end,
            GetSpellTexture = function(id) return NAMES[id] and "icon" .. id end
        }
        env.C_UnitAuras = {
            GetUnitAuraInstanceIDs = function()
                if env.refuse then error("no access") end
                local ids = {}
                for i, buff in ipairs(env.buffs) do ids[i] = buff[1] end
                return ids
            end,
            GetAuraDataByAuraInstanceID = function(_, id)
                for _, buff in ipairs(env.buffs) do
                    if buff[1] == id then
                        if env.fighting then
                            return { spellId = SECRET, expirationTime = SECRET, duration = SECRET, hidden = env.hiddenTable }
                        end
                        return { spellId = buff[2], expirationTime = buff[3], duration = buff[4] }
                    end
                end
            end
        }
        local category = { GetID = function() return 1 end }
        env.Settings = {
            RegisterCanvasLayoutCategory = function() return category end,
            RegisterCanvasLayoutSubcategory = function() return category end,
            RegisterAddOnCategory = function() end
        }
        local create = env.CreateFrame
        env.CreateFrame = function(...)
            local frame = create(...)
            local setText = frame.SetText
            function frame:SetText(text)
                setText(self, text)
                texts[text] = true
            end
            return frame
        end
    end)
    env.FireEvent("ADDON_LOADED", "ForeverSpellTimers")
    env.FireEvent("PLAYER_LOGIN")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FlushTimers()
    return ns, env, texts
end

-- The shown bars as "label time" texts, after the next frame
local function Bars(env)
    env.FlushTimers()
    env.ForeverSpellTimersFrame.scripts.OnUpdate()
    local list, index = {}, 1
    while env["ForeverSpellTimersBar" .. index] do
        local bar = env["ForeverSpellTimersBar" .. index]
        if env.ForeverSpellTimersFrame:IsShown() and bar:IsShown() then
            list[#list + 1] = bar.label.shownText .. " " .. bar.timeText.shownText
        end
        index = index + 1
    end
    return list
end

local function Cast(env, spellID)
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", spellID)
end

H.test("a Hunter: a bar per hawk, gone with death; buffs are not read", function()
    local _, env = Load("HUNTER")
    env.refuse = true
    Cast(env, HAWK)
    env.clock = 106
    Cast(env, HAWK)
    H.same(Bars(env), { "Hawk 12.0", "Hawk 18.0" }, "two hawks")
    H.same(env.ForeverSpellTimersBar1.status.color, { 0, 1, 1 }, "cyan")
    H.eq(env.ForeverSpellTimersBar1.icon.texture, "icon" .. HAWK, "icon")
    Cast(env, SECRET)
    H.eq(#Bars(env), 2, "a hidden cast starts nothing")
    env.FireEvent("PLAYER_DEAD")
    H.same(Bars(env), {}, "dead")
end)

H.test("a Paladin: the seal's bar out of combat, cast in combat and ended there", function()
    local _, env = Load("PALADIN")
    env.buffs = { { 1, MIGHT, 400, 300 }, { 2, COMMAND, 125, 30 } }
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.same(Bars(env), { "Seal of Command 25.0" }, "read from the buff")

    for _, hiddenTable in ipairs({ false, true }) do
        env.hiddenTable = hiddenTable
        env.fighting = true
        env.clock = env.clock + 20
        local id = env.clock
        env.buffs = { { 1, MIGHT, 400, 300 }, { id, COMMAND, env.clock + 30, 30 } }
        Cast(env, COMMAND)
        H.same(Bars(env), { "Seal of Command 30.0" }, "cast in combat")
        env.clock = env.clock + 1.1
        env.FireEvent("UNIT_AURA", "player", SECRET)
        H.same(Bars(env), { "Seal of Command 28.9" }, "goes on in combat")
        env.clock = env.clock + 1
        env.buffs = { { 1, MIGHT, 400, 300 } }
        env.FireEvent("UNIT_AURA", "player", SECRET)
        H.same(Bars(env), {}, "ended in combat")
    end

    env.refuse = true
    Cast(env, COMMAND)
    env.clock = env.clock + 10
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.same(Bars(env), { "Seal of Command 20.0" }, "a refused buff list leaves the bar to its time")
end)

H.test("on and off: the AddOn and one spell; what is saved stays", function()
    local ns, env = Load("PALADIN", { width = 300 })
    local slash = env.SlashCmdList.FST
    env.buffs = { { 2, COMMAND, 130, 30 } }
    slash("off")
    env.FireEvent("UNIT_AURA", "player")
    H.same(Bars(env), {}, "off")
    slash("on")
    H.same(Bars(env), { "Seal of Command 30.0" }, "on: the seal that runs is found")
    ns.SetSpellEnabled("paladinSeals", false)
    H.same(Bars(env), {}, "the seals off")
    env.printed = {}
    slash("test")
    H.eq(env.printed[1]:find("switched off", 1, true) ~= nil, true, "no test bars then")
    ns.SetSpellEnabled("paladinSeals", true)
    ns.SetSpellColor("paladinSeals", 0, 0, 1)
    H.same(Bars(env), { "Seal of Command 30.0" }, "on again")
    H.same(env.ForeverSpellTimersBar1.status.color, { 0, 0, 1 }, "the new color")
    H.eq(env.ForeverSpellTimersSettings.width, 300, "saved width")
end)

H.test("settings rows: only the class's spells; a class without any sees a line that says so", function()
    local none = "No spells of your class are tracked yet."
    local _, _, paladin = Load("PALADIN")
    H.eq(paladin["Seals"] and not paladin["Summon Hawk"] and not paladin[none], true, "a Paladin")
    local _, _, hunter = Load("HUNTER")
    H.eq(hunter["Summon Hawk"] and not hunter["Seals"], true, "a Hunter")
    local _, env, mage = Load("MAGE")
    H.eq(mage[none] and not mage["Seals"] and not mage["Summon Hawk"], true, "a Mage")
    Cast(env, HAWK)
    H.same(Bars(env), {}, "a Mage has no bars")
    env.printed = {}
    env.SlashCmdList.FST("test")
    H.eq(env.printed[1]:find("No spells of your class", 1, true) ~= nil, true, "nor test bars")
end)

H.test("/fst: test, debug in and out of combat, help and errors", function()
    local _, env = Load("PALADIN")
    local slash = env.SlashCmdList.FST
    H.eq(env.SLASH_FST1, "/fst", "command")
    slash("test")
    H.same(Bars(env), { "Seal of Righteousness 30.0" }, "test bar")
    env.buffs = { { 2, COMMAND, 130, 30 } }
    env.C_Secrets = { ShouldAurasBeSecret = function() return env.fighting == true end,
        GetSpellAuraSecrecy = function() return 2 end }
    env.Enum = { SecrecyLevel = { NeverSecret = 0, ContextuallySecret = 2 } }
    Cast(env, COMMAND)
    env.FlushTimers()
    for _, case in ipairs({ { false, "1 listed, 0 hidden", "no (spell 20375: ContextuallySecret)" },
        { true, "1 listed, 1 hidden", "yes (spell 20375: ContextuallySecret)" } }) do
        env.fighting = case[1]
        env.printed = {}
        slash("debug")
        local text = table.concat(env.printed, "\n")
        H.eq(text:find(case[2], 1, true) ~= nil, true, case[2])
        H.eq(text:find(case[3], 1, true) ~= nil, true, case[3])
        H.eq(text:find("follows 1 buffs", 1, true) ~= nil, true, "the bar's buff")
    end
    env.printed = {}
    slash("test")
    H.eq(env.printed[1]:find("Real bars are running", 1, true) ~= nil, true, "no test over a real seal")
    env.printed = {}
    slash("")
    H.eq(#env.printed, 7, "help")
    env.printed = {}
    slash("dance")
    H.eq(env.printed[1]:find("find subcommand 'dance'", 1, true) ~= nil, true, "an unknown subcommand")
end)

local H = require("harness")

-- ForeverSpellTimers loaded whole on stubs (FRV-644): what the bars show for a Hunter's casts and a Paladin's seal,
-- out of combat and with buffs the client hides, buff lists it refuses, on / off, the settings page with a tab per
-- class (FRV-834) and the slash command, and the Unsealed Wrath helper (FRV-833). The client's answers are faked here; whether the live
-- client gives them like this is the in-game test's job.

local FILES = { "Spells.lua", "Core.lua", "SealCycle.lua", "ForeverSpellTimers.lua", "SealHelper.lua",
    "SettingsPanel.lua" }
local HAWK, COMMAND, MIGHT = 1293241, 20375, 19740
local NAMES = { [HAWK] = "Summon Hawk", [COMMAND] = "Seal of Command", [MIGHT] = "Blessing of Might",
    [21084] = "Seal of Righteousness", [1311649] = "Seal of Fury" }
local SECRET = { "secret" }
local RIGHTEOUSNESS, FURY, TALENT, ECHO = 21084, 1311649, 1310735, 1311704

-- Frames whose bar contents and controls the tests read
local function AddWidgets(env)
    env.MinimalSliderWithSteppersMixin = { Event = { OnValueChanged = "OnValueChanged" } }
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
        function frame:SetTextColor(r, g, b) self.color = { r, g, b } end
        function frame:SetEnabled(on) self.isOn = on end
        if kind == "CheckButton" then
            frame.Text = env.CreateFrame()
        end
        if name and name:find("Slider$") then
            frame.Slider = env.CreateFrame()
        end
        return frame
    end
end

-- Load the AddOn for one class; env.buffs: { id, spellID, expires, duration } each, hidden while env.fighting
-- env.known[spell ID]: the talent; env.weapon: the tooltip text of the main hand's speed ("" while it loads), nil
-- without a weapon; env.echo: { stacks, expires } of Echo of Righteousness
local function Load(class, saved, prepare)
    local texts = {}
    local ns, env = H.LoadAddon("addons/ForeverSpellTimers", FILES, function(env)
        AddWidgets(env)
        env.ForeverSpellTimersSettings = saved
        env.clock = 100
        env.buffs, env.known = {}, {}
        if prepare then prepare(env) end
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
        env.C_UnitAuras.GetPlayerAuraBySpellID = function(id)
            if env.fighting and not env.isSilent then error("a hidden buff must not be asked for") end
            if env.fighting then return nil end
            return id == ECHO and env.echo and { applications = env.echo[1], expirationTime = env.echo[2] } or nil
        end
        env.InCombatLockdown = function() return env.fighting == true end
        -- env.isSilent: a client that does not call the buff hidden and yet shows none
        env.C_Secrets = { ShouldSpellAuraBeSecret = function() return env.fighting == true and not env.isSilent end }
        env.C_SpellBook = { IsSpellKnown = function(id) return env.known[id] == true end }
        env.GetInventoryItemID = function(_, slot) return slot == 16 and env.weapon and 1 or nil end
        env.C_TooltipInfo = { GetInventoryItem = function()
            return { lines = { { leftText = "Hammer" }, { leftText = "Two-Hand", rightText = "Mace" },
                { leftText = "100 - 150 Damage", rightText = env.weapon } } }
        end }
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

-- A control of the settings page by the end of its name
local function Control(env, name)
    return env["ForeverSpellTimersSettings" .. name]
end

H.test("the settings page: a tab per class on every character, each class's spells editable", function()
    local ns, env, texts = Load("MAGE")
    for index, name in ipairs({ "General", "Hunter", "Paladin" }) do
        H.eq(Control(env, "Tab" .. index).shownText, name, "tab " .. index)
    end
    H.eq(Control(env, "Tab4"), nil, "no more tabs")
    H.eq(texts["Summon Hawk"] and texts["Seals"], true, "a card per spell")
    for _, key in ipairs({ "summonHawk", "paladinSeals" }) do
        H.eq(Control(env, key).isOn, true, key .. " can be set by a Mage")
        Control(env, key).checked = false
        Control(env, key).scripts.OnClick(Control(env, key))
        H.eq(ns.GetDB().spells[key].enabled, false, key .. " is saved")
    end
    Control(env, "Tab3").scripts.OnClick()
    H.eq(Control(env, "Scroll3"):IsShown() and not Control(env, "Scroll1"):IsShown(), true, "a click shows its tab")

    Cast(env, HAWK)
    H.same(Bars(env), {}, "a Mage has no bars")
    H.eq(Control(env, "Test").isOn, false, "nor test bars")
    env.printed = {}
    env.SlashCmdList.FST("test")
    H.eq(env.printed[1]:find("No spells of your class", 1, true) ~= nil, true, "/fst test says why")
    ns.SetAddonEnabled(false)
    H.eq(Control(env, "WidthInput").isOn or Control(env, "summonHawk").isOn, false, "greyed while it is off")
    H.eq(Control(env, "Enabled").isOn, true, "but for the switch itself")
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

-- The helper's line, nil while it is hidden
local function Helper(env)
    env.FlushTimers()
    local helper = env.ForeverSpellTimersSealHelper
    return helper:IsShown() and helper.line.shownText or nil
end

-- A Paladin with the talent and a weapon of this speed
local function LoadRet(speed)
    return Load("PALADIN", nil, function(env)
        env.known[TALENT] = true
        env.weapon = speed
    end)
end

-- Start or end a fight, with the client hiding the buffs meanwhile
local function Fight(env, on)
    env.fighting = on
    env.FireEvent(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
end

-- Cast a seal; its buff is there from then on
local function CastSeal(env, spellID)
    env.buffs = { { env.clock, spellID, env.clock + 30, 30 } }
    Cast(env, spellID)
end

-- A swing of the main hand and what came of it, told with the hit on the screen (nil: nothing told)
local function Swing(env, outcome)
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    env.clock = env.clock + 0.3
    if outcome then env.FireEvent("UNIT_COMBAT", "target", outcome, "", SECRET, 1) end
    env.clock = env.clock + 0.32
end

H.test("Unsealed Wrath: the next step through a fight with hidden buffs, the buff's word after it", function()
    local _, env = LoadRet("Speed 2.80")
    H.eq(Helper(env), nil, "nothing to do out of a fight")
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Righteousness", "a fight without a seal")
    H.eq(env.ForeverSpellTimersSealHelper.icon.texture, "icon" .. RIGHTEOUSNESS, "its icon")
    H.same(env.ForeverSpellTimersSealHelper.line.color, { 1, 1, 1 }, "a cast is white too")
    CastSeal(env, RIGHTEOUSNESS)
    H.eq(Helper(env), "Keep hitting 0/3", "the seal is up")
    Swing(env, "WOUND")
    H.eq(Helper(env), "Keep hitting 1/3", "a hit")
    Swing(env, "PARRY")
    H.eq(Helper(env), "Keep hitting 1/3", "a parry")
    env.FireEvent("PLAYER_SWING", 3, 1)
    env.FireEvent("PLAYER_SWING", 3, SECRET)
    H.eq(Helper(env), "Keep hitting 1/3", "the off hand and a hidden swing do not count")
    Swing(env, "WOUND")
    Swing(env, "WOUND")
    H.eq(Helper(env), "Cast Seal of Command", "enough stacks")
    CastSeal(env, COMMAND)
    H.eq(Helper(env), "Hit to release 3", "the other seal")
    Swing(env, "WOUND")
    H.eq(Helper(env), "Cast Seal of Righteousness", "released")
    CastSeal(env, RIGHTEOUSNESS)
    Swing(env, "WOUND")
    H.eq(Helper(env), "Keep hitting 1/3", "the next round")

    env.buffs = { { 9, RIGHTEOUSNESS, env.clock + 20, 30 } }
    env.echo = { 3, env.clock + 10 }
    Fight(env, false)
    H.eq(Helper(env), "Cast Seal of Command", "after the fight the buff's own stacks")
    env.echo, env.buffs = nil, {}
    env.clock = env.clock + 2
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Helper(env), nil, "no seal and no fight")
end)

H.test("Unsealed Wrath: the count when the client shows no buff in a fight or tells nothing (FRV-839)", function()
    for _, case in ipairs({ { "WOUND", true }, { "WOUND", false }, { nil, true }, { nil, false } }) do
        local name = (case[1] or "nothing told") .. (case[2] and ", an empty buff answer" or ", a hidden buff")
        local _, env = LoadRet("Speed 2.80")
        env.isSilent = case[2]
        Fight(env, true)
        CastSeal(env, RIGHTEOUSNESS)
        env.FireEvent("UNIT_COMBAT", "target", "WOUND", "", SECRET, 1)
        Swing(env, case[1])
        env.FireEvent("UNIT_AURA", "player", SECRET)
        H.eq(Helper(env), "Keep hitting 1/3", name)
        Swing(env, case[1])
        Swing(env, case[1])
        env.FireEvent("UNIT_AURA", "player", SECRET)
        H.eq(Helper(env), "Cast Seal of Command", name .. ", the third hit")
        env.printed = {}
        env.C_Secrets.ShouldAurasBeSecret = nil
        env.SlashCmdList.FST("debug")
        local text = table.concat(env.printed, "\n")
        for _, part in ipairs({ case[2] and "3, counted, the client shows no buff" or "3, counted, the client hides the buff",
            case[1] and "WOUND +0.30 s, WOUND +0.30 s, WOUND +0.30 s; last hit on the target: WOUND, school 1"
                or "nothing told, nothing told, nothing told; last hit on the target: WOUND, school 1" }) do
            H.eq(text:find(part, 1, true) ~= nil, true, name .. ": " .. part .. " in " .. text)
        end
    end
end)

H.test("Unsealed Wrath: only with the talent, on a Paladin, with a weapon; each can change in play", function()
    local ns, env = LoadRet("Speed 3.50")
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Command", "a slow weapon")
    env.known[TALENT] = nil
    env.FireEvent("PLAYER_TALENT_UPDATE")
    H.eq(Helper(env), nil, "the talent is gone")
    env.known[TALENT] = true
    env.FireEvent("SPELLS_CHANGED")
    H.eq(Helper(env), "Cast Seal of Command", "the talent is back, in the same fight")

    env.weapon = "Tempo 2,10"
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 13)
    H.eq(Helper(env), "Cast Seal of Command", "a trinket")
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16)
    H.eq(Helper(env), "Cast Seal of Righteousness", "a fast weapon")
    CastSeal(env, RIGHTEOUSNESS)
    for _ = 1, 3 do Swing(env, "WOUND") end
    H.eq(Helper(env), "Cast Seal of Fury", "3 stacks, then Fury")
    env.weapon = nil
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16)
    H.eq(Helper(env), nil, "no weapon")

    ns.SetUnsealedWrath(false)
    env.weapon = "Speed 3.50"
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16)
    H.eq(Helper(env), nil, "switched off")
    ns.SetUnsealedWrath(true)
    H.eq(Helper(env), "Cast Seal of Command", "on again: the slow weapon's pair")
    ns.SetSpellEnabled("paladinSeals", false)
    H.eq(Helper(env), nil, "it needs the seal bar")

    local _, hunter = Load("HUNTER", nil, function(other) other.known[TALENT], other.weapon = true, "Speed 3.50" end)
    Fight(hunter, true)
    H.eq(Helper(hunter), nil, "a Hunter")
end)

H.test("Unsealed Wrath: a weapon whose tooltip comes late, test bars and /fst debug", function()
    local _, env = LoadRet("")
    Fight(env, true)
    H.eq(Helper(env), nil, "the speed is not known yet")
    env.weapon = "Speed 2.40"
    Fight(env, false)
    env.SlashCmdList.FST("test")
    H.eq(Helper(env), "Cast Seal of Fury", "read after the fight; a sample over the test bar")
    env.printed = {}
    env.C_Secrets.ShouldAurasBeSecret = nil
    env.SlashCmdList.FST("debug")
    local text = table.concat(env.printed, "\n")
    for _, part in ipairs({ "talent known, weapon speed 2.4", "3x Seal of Righteousness, then Seal of Fury",
        "read from the buff" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part)
    end
end)

H.test("the Unsealed Wrath card: greyed with its reason, alive once the talent is learned", function()
    local mage = select(2, Load("MAGE"))
    H.eq(Control(mage, "UnsealedWrath").isOn, false, "a Mage")
    local ns, env, texts = Load("PALADIN", nil, function(env) env.weapon = "Speed 3.50" end)
    H.eq(ns.GetSealHelperProblem():find("talent Unsealed Wrath", 1, true) ~= nil, true, "the reason")
    H.eq(texts[ns.GetSealHelperProblem()], true, "stands on the page")
    H.eq(Control(env, "UnsealedWrath").isOn, false, "no talent")
    env.known[TALENT] = true
    env.FireEvent("SPELLS_CHANGED")
    H.eq(Control(env, "UnsealedWrath").isOn, true, "learned, without a /reload")
    ns.SetUnsealedWrath(false)
    H.eq(Control(env, "UnsealedWrath").isOn, true, "switched off: its switch still works")
    env.known[TALENT] = nil
    env.FireEvent("PLAYER_TALENT_UPDATE")
    H.eq(Control(env, "UnsealedWrath").isOn, false, "the talent is gone while the helper is off")
    env.known[TALENT] = true
    env.FireEvent("PLAYER_TALENT_UPDATE")
    ns.SetSpellEnabled("paladinSeals", false)
    H.eq(Control(env, "UnsealedWrath").isOn, false, "without the seal bar")
    H.eq(ns.GetSealHelperProblem():find("needs the bar", 1, true) ~= nil, true, "which the card says")
end)

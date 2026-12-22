local H = require("harness")

-- ForeverSpellTimers loaded whole on stubs (FRV-644): what the bars show for a Hunter's casts and a Paladin's seal,
-- out of combat and with buffs the client hides, buff lists it refuses, on / off, the settings page with a tab per
-- class and the slash command, and the Unsealed Wrath helper (FRV-833, FRV-834, FRV-846, FRV-847). The client's answers
-- are faked here; whether the live client gives them like this is the in-game test's job.

local FILES = { "Spells.lua", "Core.lua", "SealCycle.lua", "SealTexts.lua", "TextEffects.lua", "EditMode.lua",
    "ForeverSpellTimers.lua", "SealHelper.lua", "FightReads.lua", "SettingsPanel.lua" }
local HAWK, COMMAND, MIGHT = 1293241, 20375, 19740
local NAMES = { [HAWK] = "Summon Hawk", [COMMAND] = "Seal of Command", [MIGHT] = "Blessing of Might",
    [21084] = "Seal of Righteousness", [1311649] = "Seal of Fury" }
local SECRET = { "secret" }
local RIGHTEOUSNESS, FURY, TALENT, ECHO = 21084, 1311649, 1310735, 1311704

-- An animation group that remembers its animations and how often it was played
local function AnimationGroup()
    local group = { count = 0, scripts = {}, animations = {} }
    local function Nothing() end
    function group:SetScript(name, script) self.scripts[name] = script end
    function group:SetLooping(looping) self.looping = looping end
    function group:Play() self.isPlaying, self.count = true, self.count + 1 end
    function group:Stop() self.isPlaying = false end
    function group:CreateAnimation(kind)
        local animation = setmetatable({ kind = kind }, { __index = function() return Nothing end })
        function animation:SetDuration(duration) self.duration = duration end
        self.animations[#self.animations + 1] = animation
        return animation
    end
    return group
end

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
        function frame:SetFont(font, size) self.font, self.size = font, size return true end
        function frame:SetEnabled(on) self.isOn = on end
        function frame:OverrideText(text) self.choice = text end
        function frame:CreateAnimationGroup()
            self.group = AnimationGroup()
            return self.group
        end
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
        env.GetTimePreciseSec = function() return env.clock end
        env.GetNetStats = function() return 0, 0, 20, 30 end
        env.GetFramerate = function() return 60 end
        env.buffs, env.known = {}, {}
        if prepare then prepare(env) end
        env.UnitClass = function() return class, class end
        env.issecretvalue = function(value) return value == SECRET end
        env.StaticPopup_ShowCustomGenericConfirmation = function(data) env.popup = data end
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
    H.eq(env.printed[1]:find("switched off", 1, true) ~= nil, true, "no test bars then: " .. env.printed[1])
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
    H.eq(#env.printed, 9, "help")
    env.printed = {}
    slash("dance")
    H.eq(env.printed[1]:find("find subcommand 'dance'", 1, true) ~= nil, true, "an unknown subcommand")
    env.printed = {}
    slash("debug dance")
    H.eq(#env.printed == 1 and env.printed[1]:find("Invalid value 'dance' for 'debug' (expected timing or health <number>)",
        1, true) ~= nil,
        true, "nor an unknown debug")
end)

-- The helper's line, nil while it is hidden
local function FullHelper(env)
    env.FlushTimers()
    local helper = env.ForeverSpellTimersSealHelper
    return helper:IsShown() and helper.line.shownText or nil
end

-- A text without the time left at its end
local function WithoutTime(text)
    return text and (text:gsub(" %(%d+ seconds? left%)$", ""))
end

-- The helper's line without the time left
local function Helper(env)
    return WithoutTime(FullHelper(env))
end

-- The same right now, before any timer of the next frame has run
local function Now(env)
    local helper = env.ForeverSpellTimersSealHelper
    return WithoutTime(helper:IsShown() and helper.line.shownText or nil)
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

-- A seal the player sends: the client tells UNIT_SPELLCAST_SENT and UNIT_SPELLCAST_SUCCEEDED on one frame
local function SendSeal(env, spellID)
    env.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", spellID)
    CastSeal(env, spellID)
end

-- A swing of the main hand. One that lands (WOUND) changes an Echo buff, and the client tells that change of the
-- player's buffs on the swing's own frame, or auraDelay seconds later; what came of the swing is told with the hit on
-- the screen half a second later (nil: nothing told), as in the maintainer's fight log (FRV-846)
local function Swing(env, outcome, auraDelay)
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    if outcome == "WOUND" then
        env.clock = env.clock + (auraDelay or 0)
        env.FireEvent("UNIT_AURA", "player", SECRET)
    end
    env.clock = env.clock + 0.5
    if outcome then env.FireEvent("UNIT_COMBAT", "target", outcome, "", SECRET, 1) end
    env.clock = env.clock + 0.12
end

H.test("Unsealed Wrath: the next step through a fight with hidden buffs, the buff's word after it", function()
    local ns, env = LoadRet("Speed 2.80")
    H.eq(Helper(env), nil, "nothing to do out of a fight")
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Righteousness", "a fight without a seal")
    H.eq(env.ForeverSpellTimersSealHelper.icon.texture, "icon" .. RIGHTEOUSNESS, "its icon")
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
    H.eq(Helper(env), "Keep hitting 2/3", "two hits")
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
    H.eq(Helper(env), "Pre-cast Seal of Command", "the stacks left after the fight keep their step (FRV-847)")
    ns.SetKeepStacks(false)
    H.eq(Helper(env), nil, "without that nothing out of a fight, also while a seal runs")
    env.fighting = false
    env.FireEvent("PLAYER_REGEN_DISABLED")
    H.eq(Helper(env), "Cast Seal of Command", "a new fight starts with the buff's own stacks")
end)

H.test("Unsealed Wrath: the time left counts down on its own, without starting the text's effect again (FRV-846)", function()
    local ns, env = LoadRet("Speed 2.80")
    ns.SetTextOption("swing", "effect", "pulse")
    ns.SetTextOption("swing", "repeatMode", "once")
    -- what the next frame shows, with the seal's bar and without it
    local function At(clock)
        env.clock = clock
        env.ForeverSpellTimersFrame.scripts.OnUpdate()
        env.ForeverSpellTimersSealHelper.scripts.OnUpdate()
        return FullHelper(env)
    end
    Fight(env, true)
    CastSeal(env, RIGHTEOUSNESS)
    H.eq(FullHelper(env), "Keep hitting 0/3", "no stacks, no time")
    Swing(env, "WOUND")
    local hit = env.clock - 0.62
    H.eq(FullHelper(env), "Keep hitting 1/3 (15 seconds left)", "the first stack")
    local group = env.ForeverSpellTimersSealHelper.line.group
    local played = group.count
    H.eq(At(hit + 3.5), "Keep hitting 1/3 (12 seconds left)", "3 seconds later")
    H.eq(At(hit + 6.5), "Keep hitting 1/3 (9 seconds left)", "6 seconds later")
    H.eq(group.count, played, "the effect did not start again")
    env.clock = hit + 5
    for _ = 1, 2 do Swing(env, "WOUND") end
    H.eq(FullHelper(env), "Cast Seal of Command", "a cast has no time")
    hit = env.clock - 0.62
    CastSeal(env, COMMAND)
    H.eq(At(hit + 13.5), "Hit to release 3 (2 seconds left)", "the releasing swing")
    H.eq(At(hit + 14.5), "Hit to release 3 (1 second left)", "the last second")
    H.eq(At(hit + 15.1), "Cast Seal of Righteousness", "too late")
end)

H.test("Unsealed Wrath: each text changes on the client's own event, with no timer and nothing counted ahead (FRV-846)", function()
    local _, env = LoadRet("Speed 2.80")
    Fight(env, true)
    env.FlushTimers()
    CastSeal(env, RIGHTEOUSNESS)
    H.eq(Now(env), "Keep hitting 0/3", "a seal cast: on UNIT_SPELLCAST_SUCCEEDED")
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    H.eq(Now(env), "Keep hitting 0/3", "the swing alone counts nothing ahead")
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Now(env), "Keep hitting 1/3", "its change of the buffs on the same frame counts it there")
    -- the maintainer's log: Holy Strike parried 0.22 s after a swing that landed, the swing's own hit told later
    env.clock = env.clock + 0.22
    env.FireEvent("UNIT_COMBAT", "target", "PARRY", "", SECRET, 1)
    env.clock = env.clock + 0.4
    env.FireEvent("UNIT_COMBAT", "target", "WOUND", "", SECRET, 1)
    H.eq(Now(env), "Keep hitting 1/3", "another attack's parry takes nothing back")
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    env.clock = env.clock + 0.11
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Now(env), "Keep hitting 2/3", "a change one server tick later")
    env.clock = env.clock + 3
    env.FireEvent("UNIT_AURA", "player", SECRET)
    env.FireEvent("PLAYER_SWING", 3, 0)
    H.eq(Now(env), "Cast Seal of Command", "a change just before the swing, on its frame")
    CastSeal(env, COMMAND)
    H.eq(Now(env), "Hit to release 3", "the other seal: on its cast")
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Now(env), "Cast Seal of Righteousness", "released on the swing's frame")
end)

H.test("Unsealed Wrath: a releasing swing that misses, is dodged or parried keeps the stacks and the release step (FRV-846)", function()
    for _, outcome in ipairs({ "MISS", "DODGE", "PARRY" }) do
        local _, env = LoadRet("Speed 2.80")
        Fight(env, true)
        CastSeal(env, RIGHTEOUSNESS)
        for _ = 1, 3 do Swing(env, "WOUND") end
        CastSeal(env, COMMAND)
        Swing(env, outcome)
        -- the client's next change of the buffs, long after the swing: another buff
        env.clock = env.clock + 0.4
        env.FireEvent("UNIT_AURA", "player", SECRET)
        H.eq(Helper(env), "Hit to release 3", outcome .. ": the stacks stay")
        Swing(env, "WOUND")
        H.eq(Helper(env), "Cast Seal of Righteousness", outcome .. ": the next hit releases them")
    end
end)

H.test("Unsealed Wrath: a seal cast right after an avoided release is not that swing's change of the buffs (FRV-846)", function()
    for _, outcome in ipairs({ "MISS", "DODGE", "PARRY" }) do
        local _, env = LoadRet("Speed 2.80")
        Fight(env, true)
        CastSeal(env, RIGHTEOUSNESS)
        for _ = 1, 3 do Swing(env, "WOUND") end
        CastSeal(env, COMMAND)
        env.FireEvent("UNIT_AURA", "player", SECRET)
        H.eq(Now(env), "Hit to release 3", outcome .. ": ready")
        -- the release is avoided, and a seal is cast 0.2 s later: the client tells the cast, then its change of the
        -- buffs on the same frame, as in the maintainer's log
        env.clock = env.clock + 3
        env.FireEvent("PLAYER_SWING", 3, 0)
        env.clock = env.clock + 0.2
        SendSeal(env, RIGHTEOUSNESS)
        env.FireEvent("UNIT_AURA", "player", SECRET)
        H.eq(Now(env), "Cast Seal of Command", outcome .. ": the 3 stacks stay")
        env.clock = env.clock + 0.3
        env.FireEvent("UNIT_COMBAT", "target", outcome, "", SECRET, 1)
        H.eq(Helper(env), "Cast Seal of Command", outcome .. ": also after the hit's report")
    end
    -- a cast on the swing's own frame, after it: the change there is the swing's too (the log: 3 of 38 casts)
    local _, env = LoadRet("Speed 2.80")
    Fight(env, true)
    CastSeal(env, RIGHTEOUSNESS)
    for _ = 1, 3 do Swing(env, "WOUND") end
    CastSeal(env, COMMAND)
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    SendSeal(env, RIGHTEOUSNESS)
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Now(env), "Keep hitting 0/3", "released on that frame")
end)

H.test("Unsealed Wrath: Seal of Command's hit, told as a cast without SENT, is no cast of the player's (FRV-846)", function()
    local _, env = LoadRet("Speed 2.80")
    Fight(env, true)
    CastSeal(env, RIGHTEOUSNESS)
    for _ = 1, 3 do Swing(env, "WOUND") end
    CastSeal(env, COMMAND)
    -- a release that landed, its result one server tick later: the seal's hit (20424) is told there as a cast without
    -- UNIT_SPELLCAST_SENT, just before the swing's change of the buffs (the maintainer's log)
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    env.clock = env.clock + 0.09
    Cast(env, 20424)
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Now(env), "Cast Seal of Righteousness", "the release counts")
    -- a spell with a cast time (Holy Light): SENT on an earlier frame, SUCCEEDED on the swing's late tick
    local HOLY_LIGHT = 3472
    SendSeal(env, RIGHTEOUSNESS)
    env.clock = env.clock + 1.5
    env.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "Cast-2", HOLY_LIGHT)
    env.clock = env.clock + 1.5
    env.FireEvent("PLAYER_SWING", 3, 0)
    env.clock = env.clock + 0.09
    Cast(env, HOLY_LIGHT)
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Now(env), "Keep hitting 1/3", "a stack, its change one tick late with the cast's end")
end)

H.test("Keep showing stacks out of combat: on by default, the step for the stacks left until they run out (FRV-847)", function()
    local ns, env = LoadRet("Speed 2.80")
    local function At(clock)
        env.clock = clock
        env.ForeverSpellTimersFrame.scripts.OnUpdate()
        env.ForeverSpellTimersSealHelper.scripts.OnUpdate()
        return FullHelper(env)
    end
    H.eq(Control(env, "KeepStacks").checked, true, "on by default")
    Fight(env, true)
    CastSeal(env, RIGHTEOUSNESS)
    for _ = 1, 2 do Swing(env, "WOUND") end
    local last = env.clock - 0.62
    -- after the fight the client shows the buff again
    env.echo = { 2, last + 15 }
    env.clock = last + 3
    Fight(env, false)
    H.eq(FullHelper(env), "Keep hitting 2/3 (12 seconds left)", "the fight is over, the stacks are left")
    H.eq(At(last + 10.5), "Keep hitting 2/3 (5 seconds left)", "it counts down")
    Control(env, "KeepStacks").checked = false
    Control(env, "KeepStacks").scripts.OnClick(Control(env, "KeepStacks"))
    H.eq(ns.GetDB().wrathHelper.keepStacks, false, "saved")
    H.eq(Helper(env), nil, "off: gone at once")
    ns.ResetSealHelper()
    H.eq(Control(env, "KeepStacks").checked and Helper(env), "Keep hitting 2/3", "Reset to default brings it back")
    H.eq(At(last + 15.1), nil, "gone when they run out")
    env.echo = { 3, env.clock + 9 }
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(FullHelper(env), "Pre-cast Seal of Command", "3 stacks: the seal that releases them, without a time")
end)

H.test("/fst debug timing: what the client tells and when the text follows, without a secret in it (FRV-846)", function()
    local ns, env = LoadRet("Speed 2.80")
    local slash = env.SlashCmdList.FST
    slash("debug timing")
    env.printed = {}
    Fight(env, true)
    env.FireEvent("UNIT_SPELLCAST_SENT", "player", "Target", "Cast-1", RIGHTEOUSNESS)
    CastSeal(env, RIGHTEOUSNESS)
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Helper(env), "Keep hitting 0/3", "the next frame")
    Swing(env, "WOUND")
    H.eq(Helper(env), "Keep hitting 1/3", "the helper goes on")
    env.FireEvent("UNIT_AURA", "player", { updatedAuraInstanceIDs = { 7, SECRET }, addedAuras = { { hidden = true } } })
    env.FireEvent("UNIT_COMBAT", "target", SECRET, SECRET, SECRET, SECRET)
    env.FireEvent("PLAYER_SWING", SECRET, SECRET)
    Cast(env, SECRET)
    local log = env.ForeverSpellTimersSettings.timingLog
    local text = table.concat(log, "\n")
    for _, part in ipairs({ "0.0 0.0 START version 0.0.0-test, latency 20 / 30 ms, 60 frames per second, weapon speed 2.8, "
        .. "righteousness then command", "PLAYER_REGEN_DISABLED", "UNIT_SPELLCAST_SENT 21084 Seal of Righteousness, seal righteousness",
        "UNIT_SPELLCAST_SUCCEEDED 21084 Seal of Righteousness, seal righteousness",
        "UNIT_AURA payload hidden; buffs +100; Echo hidden",
        "3000.0 3000.0 PLAYER_SWING type 0, next in 3 s, seal righteousness",
        "3000.0 3000.0 UNIT_AURA payload hidden; same buffs; Echo hidden",
        "3000.0 3000.0 COUNT a landed swing with righteousness, its buff change 0 ms after it",
        "3000.0 3000.0 TEXT Keep hitting 1/3 (15 seconds left); stacks counted",
        "3500.0 3500.0 UNIT_COMBAT WOUND, flag '', school 1",
        "addedAuras hidden, updatedAuraInstanceIDs 7, updatedAuraInstanceIDs secret; same buffs",
        "UNIT_COMBAT secret, flag 'secret', school secret", "PLAYER_SWING type secret, next in secret s",
        "UNIT_SPELLCAST_SUCCEEDED secret ?" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
    end
    for i, line in ipairs(log) do H.eq(type(line), "string", "line " .. i) end

    slash("debug timing")
    local count = #log
    H.eq(env.printed[#env.printed]:find(count .. " lines", 1, true) ~= nil, true, "off: " .. env.printed[#env.printed])
    env.FireEvent("PLAYER_SWING", 3, 0)
    H.eq(#log, count, "nothing more is written")
    H.eq(ns.CleanSettings(env.ForeverSpellTimersSettings, ns.SPELLS).timingLog, log, "a /reload keeps it")
    slash("debug timing")
    H.eq(#env.ForeverSpellTimersSettings.timingLog, 1, "a new one starts empty")
    for _ = 1, 5000 do env.FireEvent("PLAYER_SWING", 3, 1) end
    H.eq(#env.ForeverSpellTimersSettings.timingLog, 4000, "it has an end")

    local _, hunter = Load("HUNTER")
    hunter.printed = {}
    hunter.SlashCmdList.FST("debug timing")
    H.eq(hunter.printed[1]:find("follows the Unsealed Wrath helper", 1, true) ~= nil, true, "nothing to follow")
    H.eq(hunter.ForeverSpellTimersSettings.timingLog, nil, "no log")
end)

H.test("Unsealed Wrath: \"Pre-cast\" out of a fight when it is on and no seal is active", function()
    local ns, env = LoadRet("Speed 3.50")
    ns.SetPreCast(true)
    H.eq(Helper(env), "Pre-cast Seal of Command", "the seal to start with")
    env.echo = { 3, env.clock + 10 }
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Helper(env), "Pre-cast Seal of Command", "also with stacks left from the last fight")
    CastSeal(env, COMMAND)
    H.eq(Helper(env), nil, "the seal is up")
    Fight(env, true)
    H.eq(Helper(env), "Keep hitting 0/3", "the fight")
    env.buffs = {}
    Fight(env, false)
    env.clock = env.clock + 31
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Helper(env), "Pre-cast Seal of Command", "the seal has ended")
    ns.SetPreCast(false)
    H.eq(Helper(env), nil, "switched off")
end)

H.test("Unsealed Wrath: the count when the client shows no buff in a fight or hides it (FRV-839, FRV-846)", function()
    for _, isSilent in ipairs({ true, false }) do
        local name = isSilent and "an empty buff answer" or "a hidden buff"
        local _, env = LoadRet("Speed 2.80")
        env.isSilent = isSilent
        Fight(env, true)
        CastSeal(env, RIGHTEOUSNESS)
        Swing(env, "WOUND")
        H.eq(Helper(env), "Keep hitting 1/3", name)
        Swing(env)
        H.eq(Helper(env), "Keep hitting 1/3", name .. ": a swing without a change of the buffs did not land")
        Swing(env, "WOUND", 0.11)
        Swing(env, "WOUND")
        H.eq(Helper(env), "Cast Seal of Command", name .. ", the third hit")
        env.printed = {}
        env.C_Secrets.ShouldAurasBeSecret = nil
        env.SlashCmdList.FST("debug")
        local text = table.concat(env.printed, "\n")
        for _, part in ipairs({ isSilent and "3, counted, the client shows no buff" or "3, counted, the client hides the buff",
            "landed +0.00 s, no buff change, landed +0.11 s, landed +0.00 s" }) do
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
    CastSeal(env, COMMAND)
    H.eq(Helper(env), "Keep hitting 0/3", "it knows the seal without its bar")
    H.same(Bars(env), {}, "which stays hidden")

    local _, hunter = Load("HUNTER", nil, function(other) other.known[TALENT], other.weapon = true, "Speed 3.50" end)
    Fight(hunter, true)
    H.eq(Helper(hunter), nil, "a Hunter")
end)

H.test("Unsealed Wrath: a weapon whose tooltip comes late, and /fst debug", function()
    local _, env = LoadRet("")
    Fight(env, true)
    H.eq(Helper(env), nil, "the speed is not known yet")
    env.weapon = "Speed 2.40"
    Fight(env, false)
    env.SlashCmdList.FST("test")
    H.eq(Helper(env), nil, "no text over test bars: it is there in a fight only")
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Righteousness", "read after the first fight")
    Fight(env, false)
    env.printed = {}
    env.C_Secrets.ShouldAurasBeSecret = nil
    env.SlashCmdList.FST("debug")
    local text = table.concat(env.printed, "\n")
    for _, part in ipairs({ "talent known, weapon speed 2.4", "3x Seal of Righteousness, then Seal of Fury",
        "next: Cast Seal of Righteousness", "read from the buff" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part)
    end
end)

H.test("Unsealed Wrath: the looks of the three texts, and an effect once, more often or on and on", function()
    local ns, env = LoadRet("Speed 3.50")
    local line = env.ForeverSpellTimersSealHelper.line
    ns.SetTextOption("cast", "effect", "pulse")
    ns.SetTextOption("swing", "size", 20)
    ns.SetTextOption("last", "color", { r = 1, g = 0, b = 0 })
    ns.SetTextOption("last", "font", "Fonts\\MORPHEUS.TTF")
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Command", "a cast")
    H.eq(line.size, 15, "its size")
    H.same(line.color, { 1, 1, 1 }, "white")
    local pulse = line.group
    H.eq(pulse.isPlaying and pulse.looping, "REPEAT", "it pulses on and on")
    local slowest = pulse.animations[1].duration
    ns.SetTextOption("cast", "speed", "veryFast")
    H.eq(pulse.animations[1].duration < slowest, true, "faster")

    CastSeal(env, COMMAND)
    H.eq(Helper(env), "Keep hitting 0/3", "a swing text")
    H.eq(line.size, 20, "its own size")
    H.same(line.color, { 1, 1, 1 }, "white")
    H.eq(pulse.isPlaying, false, "without an effect it stands still")
    Swing(env, "WOUND")
    Swing(env, "WOUND")
    H.eq(Helper(env), "Keep hitting 2/3", "the last swing")
    H.same(line.color, { 1, 0, 0 }, "its own color")
    H.eq(line.font, "Fonts\\MORPHEUS.TTF", "its own font")

    for _, case in ipairs({ { "once", 1 }, { "custom", 4 } }) do
        ns.SetTextOption("last", "effect", "none")
        ns.SetTextOption("last", "repeatMode", case[1])
        ns.SetTextOption("last", "repeatCount", 4)
        ns.SetTextOption("last", "effect", "bounce")
        local group = line.group
        local before = group.count - 1
        H.eq(group.looping, "NONE", case[1] .. ": no loop")
        for _ = 1, 10 do
            if group.isPlaying then
                group.isPlaying = false
                group.scripts.OnFinished(group)
            end
        end
        H.eq(group.count - before, case[2], case[1] .. ": how often it played")
    end
    Fight(env, false)
    H.eq(Helper(env), nil, "the fight is over")
end)

H.test("Enable seal icon: next to the text by default, gone when it is off", function()
    local ns, env = LoadRet("Speed 3.50")
    local icon = env.ForeverSpellTimersSealHelper.icon
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Command", "a cast")
    H.eq(icon:IsShown() and icon.texture, "icon" .. COMMAND, "the seal to cast")
    H.eq(Control(env, "SealIcon").checked, true, "on by default")
    Control(env, "SealIcon").checked = false
    Control(env, "SealIcon").scripts.OnClick(Control(env, "SealIcon"))
    H.eq(ns.GetDB().wrathHelper.showIcon, false, "saved")
    H.eq(icon:IsShown(), false, "gone at once, in the same fight")
    H.eq(Helper(env), "Cast Seal of Command", "the text stays")
    ns.ResetSealHelper()
    H.eq(icon:IsShown() and Control(env, "SealIcon").checked, true, "Reset to default brings it back")
end)

H.test("the Unsealed Wrath card: greyed with its reason, alive once the talent is learned", function()
    local mage = select(2, Load("MAGE"))
    for _, name in ipairs({ "UnsealedWrath", "PreCast", "KeepStacks", "SealIcon", "castfont", "swingsizeInput",
        "ResetUnsealedWrath" }) do
        H.eq(Control(mage, name).isOn, false, "a Mage: " .. name)
    end
    local ns, env, texts = Load("PALADIN", nil, function(env) env.weapon = "Speed 3.50" end)
    H.eq(ns.GetSealHelperProblem():find("talent Unsealed Wrath", 1, true) ~= nil, true, "the reason")
    H.eq(texts[ns.GetSealHelperProblem()], true, "stands on the page")
    H.eq(Control(env, "UnsealedWrath").isOn, false, "no talent")
    env.known[TALENT] = true
    env.FireEvent("SPELLS_CHANGED")
    H.eq(Control(env, "UnsealedWrath").isOn and Control(env, "castfont").isOn, true, "learned, without a /reload")

    ns.SetUnsealedWrath(false)
    H.eq(Control(env, "UnsealedWrath").isOn and not Control(env, "castfont").isOn, true, "switched off: only its switch")
    env.known[TALENT] = nil
    env.FireEvent("PLAYER_TALENT_UPDATE")
    H.eq(Control(env, "UnsealedWrath").isOn, false, "the talent is gone while the helper is off")
end)

H.test("the Unsealed Wrath card: Repeat and Speed need an effect, the number box needs Custom", function()
    local ns, env = LoadRet("Speed 3.50")
    ns.SetTextOption("cast", "effect", "pulse")
    H.eq(Control(env, "castrepeatMode").isOn and Control(env, "castspeed").isOn, true, "Pulse is on for the cast text")
    H.eq(Control(env, "swingrepeatMode").isOn or Control(env, "swingspeed").isOn, false, "None for the swing text")
    H.eq(Control(env, "castrepeatMode").choice, "Loop", "the saved choice")
    H.eq(Control(env, "castrepeatCountInput"):IsShown(), false, "no number box")
    ns.SetTextOption("cast", "repeatMode", "custom")
    H.eq(Control(env, "castrepeatCountInput"):IsShown(), true, "Custom has one")
    ns.SetTextOption("cast", "effect", "none")
    H.eq(Control(env, "castrepeatMode").isOn or Control(env, "castspeed").isOn or Control(env, "castrepeatCountInput").isOn,
        false, "greyed without an effect")
end)

H.test("Reset to default asks first and resets only the Unsealed Wrath card; Defaults resets it too", function()
    local ns, env = LoadRet("Speed 3.50")
    local function Change()
        ns.SetNumber("width", 300)
        ns.SetSpellEnabled("paladinSeals", false)
        ns.SetPreCast(true)
        ns.SetKeepStacks(false)
        ns.SetTextOption("swing", "effect", "shake")
        ns.SetUnsealedWrath(false)
    end
    Change()
    Control(env, "ResetUnsealedWrath").scripts.OnClick()
    H.eq(ns.GetDB().wrathHelper.preCast, true, "nothing happens before the answer")
    H.same({ env.popup.acceptText, env.popup.cancelText }, { "Confirm", "Cancel" }, "the buttons")
    env.popup.callback()
    local db = ns.GetDB()
    H.same(db.wrathHelper, ns.DefaultSealHelper(), "the card's settings")
    H.eq(db.unsealedWrath, true, "and its switch")
    H.eq(db.width, 300, "the bars' width stays")
    H.eq(db.spells.paladinSeals.enabled, false, "the seal bar too")
    Change()
    ns.ResetToDefaults()
    H.same(db.wrathHelper, ns.DefaultSealHelper(), "Defaults: the card")
    H.eq(db.unsealedWrath and db.spells.paladinSeals.enabled and db.width, 200, "and everything else")
end)

-- Open or close Edit Mode
local function EditMode(env, on)
    env.editMode[on and "EditMode.Enter" or "EditMode.Exit"]()
end

-- Drag a frame by its overlay in Edit Mode until its center is this far from the screen's
local function Drag(env, frameName, overlayName, x, y)
    env.UIParent.GetCenter = function() return 960, 540 end
    env.UIParent.GetEffectiveScale = function() return 1 end
    local scripts = env[overlayName].scripts
    scripts.OnDragStart()
    env[frameName].GetCenter = function() return 960 + x, 540 + y end
    scripts.OnDragStop()
end

-- A Paladin with the talent whose client has Edit Mode; saved: the saved settings
local function LoadMovable(saved)
    return Load("PALADIN", saved, function(env)
        env.known[TALENT], env.weapon = true, "Speed 3.50"
        env.editMode = {}
        env.EventRegistry = { RegisterCallback = function(_, name, callback) env.editMode[name] = callback end }
    end)
end

local BARS, BARS_OVERLAY = "ForeverSpellTimersFrame", "ForeverSpellTimersEditModeOverlay"
local TEXT, TEXT_OVERLAY = "ForeverSpellTimersSealHelper", "ForeverSpellTimersSealHelperOverlay"

H.test("Edit Mode: the Unsealed Wrath text moves with the seal bar by default, saved positions stay (FRV-845)", function()
    local ns, env = LoadMovable({ x = 40, y = -200, wrathHelper = { preCast = true } })
    local db = ns.GetDB()
    H.same({ db.x, db.y, db.wrathHelper.withBar }, { 40, -200, true }, "settings from before it")
    env.buffs = { { 2, COMMAND, 130, 30 } }
    env.FireEvent("UNIT_AURA", "player")
    H.eq(Helper(env), nil, "nothing to say out of a fight")
    EditMode(env, true)
    H.eq(Helper(env), "Pre-cast Seal of Command", "a sample to see")
    H.eq(env[BARS_OVERLAY]:IsShown() and not env[TEXT_OVERLAY]:IsShown(), true, "one overlay for both")
    H.eq(ns.GetSealHelperHeight() > 0, true, "which reaches over the text")
    Drag(env, BARS, BARS_OVERLAY, 100.4, 50)
    H.same({ db.x, db.y, db.wrathHelper.x }, { 100, 50 }, "one position")
    Drag(env, BARS, BARS_OVERLAY, 5, 50)
    H.eq(db.x, 0, "near the center line it snaps")
    EditMode(env, false)
    H.eq(Helper(env), nil, "the sample is gone")
    H.eq(env[BARS_OVERLAY]:IsShown(), false, "the overlay too")
end)

H.test("Edit Mode: apart from the bar the text has its own overlay and place, and joins the bar again (FRV-845)", function()
    local ns, env = LoadMovable({ x = 40, y = -200 })
    local db = ns.GetDB()
    EditMode(env, true)
    Helper(env)
    Control(env, "WithBar").checked = false
    Control(env, "WithBar").scripts.OnClick(Control(env, "WithBar"))
    local helper = db.wrathHelper
    -- half the bar (8), the gap (4) and half the text (16) above the bar's center
    H.same({ helper.withBar, helper.x, helper.y }, { false, 40, -172 }, "it stays where it was")
    H.eq(env[BARS_OVERLAY]:IsShown() and env[TEXT_OVERLAY]:IsShown(), true, "an overlay each")
    H.eq(ns.GetSealHelperHeight(), 0, "the bar's is its own")
    Drag(env, TEXT, TEXT_OVERLAY, -300, 120)
    H.same({ helper.x, helper.y, db.x, db.y }, { -300, 120, 40, -200 }, "only the text moved")
    ns.SetSpellEnabled("paladinSeals", false)
    H.eq(env[TEXT_OVERLAY]:IsShown() and not env[BARS_OVERLAY]:IsShown(), true, "no overlay without a bar")
    ns.SetSpellEnabled("paladinSeals", true)

    local again = LoadMovable({ x = 40, y = -200, wrathHelper = { withBar = false, x = -300, y = 120 } }).GetDB()
    H.same({ again.wrathHelper.withBar, again.wrathHelper.x, again.wrathHelper.y }, { false, -300, 120 }, "after a /reload")

    ns.SetWithBar(true)
    H.eq(env[TEXT_OVERLAY]:IsShown(), false, "joined again")
    H.eq(Control(env, "ResetTextPosition").isOn, false, "nothing of its own to reset")
    ns.SetWithBar(false)
    H.same({ helper.x, helper.y }, { -300, 120 }, "its place is kept for the next time")
    Control(env, "ResetTextPosition").scripts.OnClick()
    H.eq(helper.x, -300, "Reset Position asks first")
    env.popup.callback()
    H.same({ helper.x, helper.y, helper.withBar }, { 40, -172, false }, "above the bar, still apart")
    Control(env, "ResetPosition").scripts.OnClick()
    H.eq(db.x, 40, "the bars' button asks too")
    env.popup.callback()
    H.same({ db.x, db.y, helper.x }, { 0, -120, 40 }, "only the bars")
end)

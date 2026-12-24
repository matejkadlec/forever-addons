local H = require("harness")
local P = require("settings_page")

-- ForeverTrackingAid: the declared defaults and the settings page (FRV-579), the decision which target causes which
-- switch with each setting, and on a faked client with minimap trackings and targets the switches, their chat lines and
-- the retry after a quick target change (FRV-588).

local ME, ALT = "Elfiehu Ntress", "Shapri Estess"
local Copy, Click, Tip, Printed = P.Copy, P.Click, P.Tip, P.Printed
local BEASTS, HUMANOIDS, UNDEAD, HERBS = 1494, 19883, 19884, 2383

-- A client whose minimap knows Find Herbs and the tracking spells of `known`; one tracking is active at a time.
-- env.Target(type, id, reaction) picks a target, env.Wait(seconds) lets time pass, env.Active() is what is tracked
local function Login(db, name, known, class)
    local trackings = {
        { name = "Repair", type = "other", active = true },
        { name = "Find Herbs", type = "spell", spellID = HERBS, active = false }
    }
    for _, spell in ipairs(known or { { "Track Beasts", BEASTS }, { "Track Humanoids", HUMANOIDS }, { "Track Undead", UNDEAD } }) do
        trackings[#trackings + 1] = { name = spell[1], type = "spell", spellID = spell[2], active = false }
    end
    return P.Login({ addon = "ForeverTrackingAid", saved = "ForeverTrackingAidSettings", db = db, name = name, class = class,
        Setup = function(env)
            env.clock = 100
            local target, timers = nil, {}
            env.UnitExists = function() return target ~= nil end
            env.UnitReaction = function() return target.reaction end
            env.UnitCreatureType = function() return target.creature, target.id end
            env.C_Timer = { After = function(seconds, fn) timers[#timers + 1] = { at = env.clock + seconds, fn = fn } end }
            env.C_Minimap = {
                GetNumTrackingTypes = function() return #trackings end,
                GetTrackingInfo = function(index) return trackings[index] end,
                SetTracking = function(index, on)
                    for at, info in ipairs(trackings) do
                        if info.type == "spell" then info.active = on and at == index end
                    end
                    env.FireEvent("MINIMAP_UPDATE_TRACKING")
                end
            }
            function env.Target(creature, id, reaction)
                target = creature and { creature = creature, id = id, reaction = reaction or 2 } or nil
                env.FireEvent("PLAYER_TARGET_CHANGED")
            end
            function env.Wait(seconds)
                env.clock = env.clock + seconds
                local due = timers
                timers = {}
                for _, timer in ipairs(due) do
                    if timer.at <= env.clock + 1e-6 then timer.fn() else timers[#timers + 1] = timer end
                end
            end
            function env.Timers() return #timers end
            function env.Active()
                for _, info in ipairs(trackings) do
                    if info.type == "spell" and info.active then return info.spellID end
                end
            end
            -- the player picks Find Herbs, long enough ago
            function env.PickHerbs()
                env.C_Minimap.SetTracking(2, true)
                env.Wait(10)
            end
        end })
end

local DEFAULTS = {
    enabled = true, keepOther = false, chatLines = true,
    switchFor = { beasts = true, demons = true, dragonkin = true, elementals = true, giants = true, humanoids = true, undead = true }
}

local function Has(text, part)
    H.eq(text:find(part, 1, true) ~= nil, true, part .. " in: " .. text)
end

H.test("a new install has the defaults of before, a saved switch loads unchanged", function()
    local ns, env = Login(nil)
    H.same(env.ForeverTrackingAidSettings, DEFAULTS, "defaults")
    ns = Login({ enabled = false })
    local expected = Copy(DEFAULTS)
    expected.enabled = false
    H.same(ns.settings:Used(), expected, "switched off before")
end)

H.test("the creature types: by ID, by English name without one, none for the others", function()
    local ns = Login(nil)
    local spells = { Beast = 1494, Dragonkin = 19879, Demon = 19878, Elemental = 19880, Giant = 19882, Undead = 19884, Humanoid = 19883 }
    for id, creature in ipairs({ "Beast", "Dragonkin", "Demon", "Elemental", "Giant", "Undead", "Humanoid" }) do
        H.eq(ns.GetKind("localized", id).spellID, spells[creature], creature .. " by ID")
        H.eq(ns.GetKind(creature, nil).spellID, spells[creature], creature .. " by name")
    end
    H.eq(ns.GetKind("Mechanical", 9), nil, "Mechanical")
    H.eq(ns.GetKind(nil, nil), nil, "no type")
    for reaction, expected in pairs({ [1] = true, [4] = true, [5] = false, [8] = false }) do
        H.eq(ns.IsSwitchReaction(reaction), expected, "reaction " .. reaction)
    end
    H.eq(ns.IsSwitchReaction(nil), false, "no reaction")
end)

H.test("which target causes which switch, with each setting", function()
    local ns = Login(nil)
    local beast = ns.GetKind("Beast", 1)
    local function Decide(settings, tracking, kind)
        local used, now = Copy(DEFAULTS), { active = 0, hasOther = false, isKnown = true, age = 60 }
        for key, value in pairs(settings) do used[key] = value end
        for key, value in pairs(tracking) do now[key] = value end
        return ns.Decide(used, kind or beast, now)
    end
    local noBeasts = Copy(DEFAULTS.switchFor)
    noBeasts.beasts = false
    H.eq(Decide({}, {}), "switch", "nothing tracked")
    H.eq(Decide({}, { active = HUMANOIDS }), "switch", "another creature type tracked")
    H.eq(Decide({}, { active = BEASTS }), nil, "tracked already")
    H.eq(Decide({}, { isKnown = false }), nil, "spell not learned")
    H.eq(Decide({}, { isKnown = false, age = 0.5 }), nil, "not learned: no wait either")
    H.eq(ns.Decide(DEFAULTS, nil, { active = 0, isKnown = false, age = 60 }), nil, "a type without a spell")
    H.eq(Decide({}, { active = -1, hasOther = true }), "switch", "Find Herbs is taken away by default")
    H.eq(Decide({ keepOther = true }, { active = -1, hasOther = true }), nil, "Find Herbs kept")
    H.eq(Decide({ keepOther = true }, { active = HUMANOIDS, hasOther = true }), nil, "kept beside a creature tracking")
    H.eq(Decide({ keepOther = true }, { active = -1, hasOther = true, age = 0.5 }), nil, "kept: nothing to wait for")
    H.eq(Decide({ keepOther = true }, { active = HUMANOIDS }), "switch", "a creature tracking is not kept")
    H.eq(Decide({ switchFor = noBeasts }, {}), nil, "Beasts off")
    H.eq(Decide({ switchFor = noBeasts }, {}, ns.GetKind("Undead", 6)), "switch", "Undead still on")
    local action, seconds = Decide({}, { age = 0.5 })
    H.same({ action, seconds }, { "wait", 1 }, "too early")
    H.eq(Decide({}, { age = 1.5 }), "switch", "the wait is over")
end)

H.test("a target switches the tracking as before", function()
    local _, env = Login(nil)
    env.Target("Beast", 1)
    H.eq(env.Active(), BEASTS, "hostile Beast")
    H.eq(Printed(env):match("[^\n]*$"), "[FTA] Switched to track Beasts", "chat line")
    env.Wait(5)
    env.Target("Humanoid", 7, 5)
    env.Target("Mechanical", 9)
    env.Target("Demon", 3)
    env.Target(nil)
    H.same({ env.Active(), Printed(env) }, { BEASTS, "" }, "friendly, no tracking spell, not learned, no target")
    env.Target("Humanoid", 7, 4)
    H.eq(env.Active(), HUMANOIDS, "neutral Humanoid")

    local _, mage = Login(nil, nil, nil, "MAGE")
    mage.Target("Beast", 1)
    H.eq(mage.Active(), nil, "Hunters only")
end)

H.test("a target picked during the wait gets its tracking when the wait is over, the last one only", function()
    local _, env = Login(nil)
    env.Target("Beast", 1)
    Printed(env)
    env.Wait(0.5)
    env.Target("Humanoid", 7)
    H.eq(Printed(env), "[FTA] You need to wait 1.0 seconds", "named once")
    env.Wait(0.2)
    env.Target("Undead", 6)
    H.eq(env.Active(), BEASTS, "still waiting")
    Printed(env)
    env.Wait(0.8)
    H.same({ env.Active(), Printed(env) }, { UNDEAD, "[FTA] Switched to track Undead" }, "the last target's")
    env.Wait(10)
    H.eq(env.Active(), UNDEAD, "the Humanoid's try is void")
end)

H.test("no late switch for a target that is gone, nor after the AddOn went off", function()
    local _, env = Login(nil)
    env.Target("Beast", 1)
    env.Wait(0.5)
    env.Target("Humanoid", 7)
    env.Target(nil)
    env.Wait(2)
    H.eq(env.Active(), BEASTS, "target cleared")
    env.Target("Humanoid", 7)
    env.Wait(0.5)
    env.Target("Undead", 6)
    env.SlashCmdList.FTA("off")
    env.Wait(2)
    H.eq(env.Active(), HUMANOIDS, "switched off")
end)

H.test("a tracking picked by hand during the wait makes the retry wait again, without another line", function()
    local _, env = Login(nil)
    env.Target("Beast", 1)
    env.Wait(0.5)
    env.Target("Humanoid", 7)
    env.Wait(0.5)
    env.C_Minimap.SetTracking(2, true)
    Printed(env)
    env.Wait(0.5)
    H.same({ env.Active(), Printed(env), env.Timers() }, { HERBS, "", 1 }, "1.5 seconds from the last change on")
    env.Wait(1)
    H.eq(env.Active(), HUMANOIDS, "then it switches")
end)

H.test("the settings at work: Find Herbs kept, a type off, no chat lines", function()
    local ns, env = Login(nil)
    ns.SetOption("keepOther", true)
    env.PickHerbs()
    Printed(env)
    env.Target("Beast", 1)
    H.same({ env.Active(), Printed(env) }, { HERBS, "" }, "kept")
    ns.SetOption("keepOther", false)
    env.Target("Beast", 1)
    H.eq(env.Active(), BEASTS, "taken away with the setting off")
    env.Wait(5)
    ns.SetOption("switchFor.humanoids", false)
    env.Target("Humanoid", 7)
    H.eq(env.Active(), BEASTS, "Humanoids off")
    ns.SetOption("chatLines", false)
    Printed(env)
    env.Target("Undead", 6)
    env.Wait(0.5)
    env.Target("Beast", 1)
    env.Wait(1)
    H.same({ env.Active(), Printed(env) }, { BEASTS, "" }, "switched, waited and tried again without a word")
end)

H.test("a creature type the client hides switches nothing and is named once", function()
    local _, env = Login(nil)
    env.issecretvalue = function(value) return value == "hidden" end
    Printed(env)
    env.Target("hidden", "hidden")
    Has(Printed(env), "hides this target's creature type")
    env.Target("hidden", "hidden")
    H.same({ env.Active(), Printed(env) }, { nil, "" }, "once")
    env.Target("Beast", 1, "hidden")
    H.eq(env.Active(), nil, "a hidden reaction")
end)

H.test("a character's own set changes only that character", function()
    local ns, env = Login(nil)
    ns.settings:CreateSet(ME)
    ns.SetOption("switchFor.beasts", false)
    env.Target("Beast", 1)
    H.eq(env.Active(), nil, "off here")
    local ns2, env2, Control = Login(Copy(env.ForeverTrackingAidSettings), ALT)
    env2.Target("Beast", 1)
    H.eq(env2.Active(), BEASTS, "on for the other one")
    ns2.settings:Pick(ME)
    H.eq(Control("switchFor.beasts").checked, false, "the page shows the picked set")
    Printed(env2)
    Click(Control("enabled"))
    env2.Wait(5)
    env2.Target("Undead", 6)
    H.same({ env2.Active(), Printed(env2) }, { UNDEAD, "[FTA] Switched to track Undead" }, "not switched off here")
    H.eq(select(2, Login(Copy(env2.ForeverTrackingAidSettings))).ForeverTrackingAidSettings.characters[ME].enabled, false, "but there")
end)

H.test("every setting is on the page with its tooltip, both ways; Defaults asks first", function()
    local ns, env, Control = Login(nil)
    for _, entry in ipairs(ns.settings.def.list) do
        local box = Control(entry.path)
        H.eq(box.checked, entry.default, entry.path .. " shows its default")
        Has(Tip(env, box), "Default: " .. (entry.default and "on" or "off"))
        H.eq(#env.tip, 3, entry.path .. " says what it does")
        Click(box)
        H.eq(ns.settings:Get(entry.path), not entry.default, entry.path .. " saved")
        ns.SetOption(entry.path, entry.default)
    end
    H.same(ns.settings:Used(), DEFAULTS, "everything back")

    ns.SetOption("keepOther", true)
    ns.SetOption("enabled", false)
    H.eq(Control("switchFor.giants").enabled, false, "greyed")
    Has(Tip(env, Control("switchFor.giants")), 'Needs "Enable Forever Tracking Aid".')
    Click(Control("Defaults"))
    Has(env.question, "1 of 9 differ from the defaults.")
    env.Accept()
    H.same({ ns.settings:Get("keepOther"), ns.settings:Get("enabled") }, { false, false }, "reset, the switch left alone")
end)

H.test("the commands: options and the names in the chat", function()
    local _, env = Login(nil)
    local fta = env.SlashCmdList.FTA
    fta("options")
    H.eq(env.opened, "Tracking Aid", "opens the page")
    Printed(env)
    fta("off")
    fta("off")
    fta("on")
    H.eq(Printed(env), "[FTA] Forever Tracking Aid disabled.\n[FTA] Forever Tracking Aid is already disabled.\n"
        .. "[FTA] Forever Tracking Aid enabled.", "on and off")
    fta("help")
    local words = {}
    for word in Printed(env):gmatch("/fta (%l+) ") do words[#words + 1] = word end
    H.eq(table.concat(words, " "), "on off options help", "help")
end)

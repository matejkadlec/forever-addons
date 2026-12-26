local H = require("harness")

-- ForeverSpellTimers without the client (FRV-644): the spell registry's entries, the checks of the saved settings
-- with the move of ForeverHawkTimer's color, and the tracking: Summon Hawk from its casts, a seal from lists of the
-- player's buffs, readable (out of combat) and hidden (in combat).

local HAWK, HAWK_4 = 1293241, 1293527
local COMMAND, FURY, COMMAND_HIT = 20375, 1311649, 20424

local function Load()
    return (H.LoadAddon("addons/ForeverSpellTimers", { "JimsForeverSettings.lua", "Spells.lua", "reminders/", "Core.lua", "Totems.lua", "SealTexts.lua",
        "Conditions.lua", "ReminderCore.lua", "SettingsList.lua" }))
end

-- A state that tracks the spells of one class
local function NewState(ns, class)
    local state = ns.NewState()
    ns.SetEntries(state, ns.SpellsOfClass(ns.SPELLS, class))
    return state, state.entries[1]
end

-- A list of the player's buffs: each { id }, { id, "other" } or { id, spellID, expires, duration }
local function Buffs(...)
    local list = { ids = {}, auras = {}, other = {}, hidden = 0 }
    for _, buff in ipairs({ ... }) do
        local id, spellID, expires, duration = unpack(buff)
        list.ids[id] = true
        if spellID == "other" then
            list.other[id] = true
        elseif spellID then
            list.auras[#list.auras + 1] = { id = id, spellID = spellID, expires = expires, duration = duration or 30 }
        else
            list.hidden = list.hidden + 1
        end
    end
    return list
end

-- The running timers as "spellID@end" texts
local function Timers(state)
    local list = {}
    for i, timer in ipairs(state.timers) do list[i] = timer.spellID .. "@" .. timer.expires end
    return table.concat(list, " ")
end

H.test("the registry: every entry complete, keys and spell IDs unique", function()
    local ns = Load()
    ns.CleanSettings(nil)
    local keys, ids = {}, {}
    for _, entry in ipairs(ns.SPELLS) do
        local name = tostring(entry.key)
        H.eq(type(entry.key) == "string" and not keys[entry.key], true, name .. ": key")
        keys[entry.key] = true
        H.eq(type(entry.class) == "string" and entry.class == entry.class:upper(), true, name .. ": class")
        H.eq(type(entry.name) == "string" and type(entry.note) == "string", true, name .. ": texts")
        H.eq(entry.track == "aura" or entry.track == "cast" or entry.track == "totem", true, name .. ": track")
        H.eq((entry.track == "totem") == (entry.slot ~= nil), true, name .. ": a totem's slot")
        H.eq(not (entry.matchName and entry.track ~= "cast"), true, name .. ": a buff is never matched by name")
        H.eq((entry.duration == nil) == (entry.points ~= nil), true, name .. ": a duration or combo points")
        H.eq(ns.DurationOf(entry, entry.spellIDs[1]) > 0 and entry.max >= 1, true, name .. ": duration and max")
        H.same(ns.settings:Check("spells." .. name .. ".color", entry.color), entry.color, name .. ": color")
        H.eq(type(entry.enabled), "boolean", name .. ": enabled")
        H.eq(#entry.spellIDs > 0, true, name .. ": spell IDs")
        for id, seconds in pairs(entry.durations or {}) do
            local isListed = false
            for _, spellID in ipairs(entry.spellIDs) do isListed = isListed or spellID == id end
            H.eq(isListed and seconds > 0, true, name .. ": the duration of " .. id)
        end
        for _, id in ipairs(entry.spellIDs) do
            H.eq(ids[id], nil, name .. ": spell " .. id .. " listed twice")
            ids[id] = true
        end
    end
    H.eq(#ns.SpellsOfClass(ns.SPELLS, "MONK"), 0, "a class without tracked spells")
    local spells = { { class = "PALADIN" }, { class = "HUNTER" }, { class = "PALADIN" } }
    local names = { PALADIN = "Paladin", HUNTER = "Jäger" }
    H.eq(ns.DescribeUntrackedClass(spells, "Magier", names),
        "Nothing is tracked for a Magier yet. Spell Timers has timers for: Paladin, Jäger.", "two classes, in order")
    spells[4] = { class = "DRUID" }
    H.eq(ns.DescribeUntrackedClass(spells, "Mage", names),
        "Nothing is tracked for a Mage yet. Spell Timers has timers for: Paladin, Jäger, Druid.",
        "a third one, without a name from the client")
    H.eq(ns.CountBars((NewState(ns, "HUNTER"))), 2, "a Hunter's bars")
    H.eq(ns.CountBars((NewState(ns, "PALADIN"))), 1, "a Paladin's bars")
end)

H.test("learned times: only another one than the usual is kept, and only what can be one is loaded (FRV-1107)", function()
    local ns = Load()
    local durations = {}
    ns.LearnDuration(durations, 2983, 18, 15)
    ns.LearnDuration(durations, 5, 10, 10)
    ns.LearnDuration(durations, 6, math.huge, 10)
    H.same(durations, { [2983] = 18 }, "the longer one")
    H.same(ns.CleanDurations(durations), { [2983] = 18 }, "saved and loaded")
    ns.LearnDuration(durations, 2983, 15, 15)
    H.same(durations, {}, "the usual time again")
    H.same(ns.CleanDurations({ [1] = 0, [2] = -3, [3] = "9", [4] = math.huge, [5] = 0 / 0, ["8190:2"] = 41 }), { ["8190:2"] = 41 },
        "no time")
    H.same({ ns.CleanDurations(nil), ns.CleanDurations("x") }, { {}, {} }, "nothing saved")
end)

-- The bars of the last four classes (FRV-986, FRV-989, FRV-992) have their registry's settings; the rest is left in the table
local function TakeLaterSpells(ns, spells)
    for _, entry in ipairs(ns.SPELLS) do
        if ({ WARRIOR = true, ROGUE = true, DRUID = true, SHAMAN = true })[entry.class] then
            H.same(spells[entry.key], { enabled = entry.enabled, color = entry.color, opacity = 100 }, entry.key)
            spells[entry.key] = nil
        end
    end
end

H.test("saved settings: defaults, broken values, ForeverHawkTimer's color moved to Summon Hawk once", function()
    local ns = Load()
    -- the Unsealed Wrath helper's own settings have their tests in seal_texts_test.lua
    local fresh = ns.CleanSettings(nil)
    H.same(fresh.wrathHelper, ns.DefaultSealHelper(), "the helper's settings")
    -- the reminders' in reminders_test.lua
    H.same(fresh.reminders, ns.DefaultReminders(), "the reminders' settings")
    fresh.wrathHelper, fresh.reminders = nil, nil
    TakeLaterSpells(ns, fresh.spells)
    H.same(fresh, { enabled = true, width = 200, height = 16, showIcon = true, shortTotems = true, unsealedWrath = true, x = 0, y = -120,
        warnUnder = 0, warnColor = { r = 1, g = 0.15, b = 0.1 }, warnOpacity = 100, spells = {
        summonHawk = { enabled = true, color = { r = 0, g = 1, b = 1 }, opacity = 100 },
        paladinSeals = { enabled = true, color = { r = 1, g = 0.8, b = 0.2 }, opacity = 100 },
        priestWeakenedSoul = { enabled = true, color = { r = 0.5, g = 0.75, b = 1 }, opacity = 100 },
        priestVampiricEmbrace = { enabled = true, color = { r = 0.65, g = 0.35, b = 0.95 }, opacity = 100 },
        priestPowerInfusion = { enabled = false, color = { r = 1, g = 0.9, b = 0.45 }, opacity = 100 },
        priestFade = { enabled = false, color = { r = 0.75, g = 0.75, b = 0.75 }, opacity = 100 },
        mageIceBarrier = { enabled = true, color = { r = 0.4, g = 0.8, b = 1 }, opacity = 100 },
        mageArcanePower = { enabled = false, color = { r = 0.85, g = 0.45, b = 1 }, opacity = 100 },
        mageIceBlock = { enabled = false, color = { r = 0.7, g = 0.95, b = 1 }, opacity = 100 },
        warlockBanish = { enabled = true, color = { r = 0.45, g = 0.85, b = 0.35 }, opacity = 100 },
        warlockSubjugateDemon = { enabled = true, color = { r = 0.75, g = 0.4, b = 0.9 }, opacity = 100 } } }, "a new install")
    fresh.spells.summonHawk.color.r = 1
    H.eq(ns.SPELLS[1].color.r, 0, "the registry's color is copied, not shared")

    local old = { enabled = false, width = 260, height = 20, showIcon = false, x = 5, y = -200,
        color = { r = 1, g = 0.5, b = 0 } }
    local db = ns.CleanSettings(old)
    db.wrathHelper, db.reminders = nil, nil
    TakeLaterSpells(ns, db.spells)
    H.same(db, { enabled = false, width = 260, height = 20, showIcon = false, shortTotems = true, unsealedWrath = true, x = 5, y = -200,
        warnUnder = 0, warnColor = { r = 1, g = 0.15, b = 0.1 }, warnOpacity = 100, spells = {
        summonHawk = { enabled = true, color = { r = 1, g = 0.5, b = 0 }, opacity = 100 },
        paladinSeals = { enabled = true, color = { r = 1, g = 0.8, b = 0.2 }, opacity = 100 },
        priestWeakenedSoul = { enabled = true, color = { r = 0.5, g = 0.75, b = 1 }, opacity = 100 },
        priestVampiricEmbrace = { enabled = true, color = { r = 0.65, g = 0.35, b = 0.95 }, opacity = 100 },
        priestPowerInfusion = { enabled = false, color = { r = 1, g = 0.9, b = 0.45 }, opacity = 100 },
        priestFade = { enabled = false, color = { r = 0.75, g = 0.75, b = 0.75 }, opacity = 100 },
        mageIceBarrier = { enabled = true, color = { r = 0.4, g = 0.8, b = 1 }, opacity = 100 },
        mageArcanePower = { enabled = false, color = { r = 0.85, g = 0.45, b = 1 }, opacity = 100 },
        mageIceBlock = { enabled = false, color = { r = 0.7, g = 0.95, b = 1 }, opacity = 100 },
        warlockBanish = { enabled = true, color = { r = 0.45, g = 0.85, b = 0.35 }, opacity = 100 },
        warlockSubjugateDemon = { enabled = true, color = { r = 0.75, g = 0.4, b = 0.9 }, opacity = 100 } } }, "ForeverHawkTimer's settings")
    db.spells.summonHawk.color = { r = 0, g = 0, b = 1 }
    ns.CleanSettings(db)
    H.same(db.spells.summonHawk.color, { r = 0, g = 0, b = 1 }, "a color chosen since stays")

    db = ns.CleanSettings({ enabled = "yes", width = 9999, height = 0 / 0, x = math.huge, spells = {
        summonHawk = { enabled = false, color = { r = "2", g = 0, b = 0 } }, paladinSeals = 7 } })
    H.eq(db.enabled, true, "enabled")
    H.eq(db.width, 400, "width")
    H.eq(db.height, 16, "height")
    H.eq(db.x, 0, "x")
    H.same(db.spells.summonHawk, { enabled = false, color = { r = 0, g = 1, b = 1 }, opacity = 100 }, "a broken color")
    H.eq(db.spells.paladinSeals.enabled, true, "a broken spell")
end)

H.test("the warning color: under the set seconds, never at 0, each color with its own opacity (FRV-589)", function()
    local ns = Load()
    local db = ns.CleanSettings({ warnOpacity = 40, spells = { summonHawk = { opacity = 70 } } })
    local hawk = db.spells.summonHawk
    local function Look(remaining)
        local color, opacity = ns.BarColor(db, "summonHawk", remaining)
        return (color == db.warnColor and "warning" or color == hawk.color and "own" or "?") .. " " .. opacity
    end
    H.same({ Look(18), Look(0.1), Look(0) }, { "own 70", "own 70", "own 70" }, "off by default")
    db.warnUnder = 5
    H.same({ Look(18), Look(5), Look(4.99), Look(0) }, { "own 70", "own 70", "warning 40", "warning 40" }, "under 5 s")
    local color, opacity = ns.BarColor(db, "paladinSeals", 5)
    H.same({ color, opacity }, { db.spells.paladinSeals.color, 100 }, "another spell's own")
    H.same({ ns.settings:Check("warnUnder", 99), ns.settings:Check("warnUnder", -1), ns.settings:Check("warnOpacity", 101) },
        { 30, 0, 100 }, "the limits")
end)

H.test("which casts count: listed IDs, Summon Hawk also by name, a seal's hit of the same name not", function()
    local ns = Load()
    local names = { [HAWK] = "Summon Hawk", [999] = "Summon Hawk", [COMMAND] = "Seal of Command",
        [COMMAND_HIT] = "Seal of Command", [5] = "Arcane Shot" }
    local function NameOf(id) return names[id] end
    local state, hawk = NewState(ns, "HUNTER")
    H.eq(ns.FindCastEntry(state, HAWK_4, NameOf), hawk, "a listed rank")
    H.eq(ns.FindCastEntry(state, 999, NameOf), hawk, "an unlisted rank by its name")
    H.eq(ns.FindCastEntry(state, 5, NameOf), nil, "another spell")
    H.eq(ns.FindCastEntry(state, 6, NameOf), nil, "a spell without a name")
    H.eq(ns.FindCastEntry(state, nil, NameOf), nil, "no spell ID")
    H.eq(ns.FindCastEntry(state, COMMAND, NameOf), nil, "another class's spell")

    local paladin, seals = NewState(ns, "PALADIN")
    H.eq(ns.FindCastEntry(paladin, COMMAND, NameOf), seals, "a seal")
    H.eq(ns.FindCastEntry(paladin, COMMAND_HIT, NameOf), nil, "the extra damage of Seal of Command")
end)

H.test("Summon Hawk: 18 seconds, 2 hawks, a third replaces the oldest, one cast counted once", function()
    local ns = Load()
    local state, hawk = NewState(ns, "HUNTER")
    H.eq(ns.OnCast(state, hawk, HAWK, 100), true, "first cast")
    H.eq(ns.OnCast(state, hawk, 1312639, 100.2), false, "the same cast's second event")
    ns.OnCast(state, hawk, HAWK, 106)
    H.eq(Timers(state), "1293241@118 1293241@124", "two hawks, the first to leave on top")
    ns.OnCast(state, hawk, HAWK_4, 112)
    H.eq(Timers(state), "1293241@124 1293527@130", "a third replaces the oldest")
    ns.DropFinished(state, 124)
    H.eq(Timers(state), "1293527@130", "a finished one leaves")
    -- a Hunter's buffs say nothing about hawks
    ns.OnAuras(state, Buffs({ 1, "other" }), 125)
    H.eq(Timers(state), "1293527@130", "a buff list changes no hawk")
    ns.ClearTimers(state)
    H.eq(#state.timers, 0, "death")
end)

H.test("a seal out of combat: the time from the buff, gone when the buff is gone, a new one replaces it", function()
    local ns = Load()
    local state, seals = NewState(ns, "PALADIN")
    ns.OnAuras(state, Buffs({ 1, "other" }, { 2, COMMAND, 110 }), 90)
    H.eq(Timers(state), "20375@110", "a seal that was up at login")

    -- a set bonus makes the seal longer: the buff's own time counts, also for the next cast in combat
    ns.OnCast(state, seals, COMMAND, 100)
    ns.OnAuras(state, Buffs({ 1, "other" }, { 2, COMMAND, 134, 34 }), 100)
    H.eq(Timers(state), "20375@134", "cast again")
    ns.OnCast(state, seals, FURY, 110)
    H.eq(Timers(state), "1311649@140", "another seal replaces it at once")
    ns.OnAuras(state, Buffs({ 1, "other" }, { 2, COMMAND, 134, 34 }), 110)
    H.eq(Timers(state), "1311649@140", "a list that still holds the old seal does not bring it back")
    ns.OnAuras(state, Buffs({ 1, "other" }, { 3, FURY, 140.5 }), 110.5)
    H.eq(Timers(state), "1311649@140.5", "the new seal's buff")
    ns.OnAuras(state, Buffs({ 1, "other" }), 120)
    H.eq(Timers(state), "", "the seal was removed")

    ns.OnCast(state, seals, COMMAND, 130)
    H.eq(Timers(state), "20375@164", "the duration read before is used")
    ns.OnAuras(state, Buffs({ 1, "other" }), 130.5)
    H.eq(Timers(state), "20375@164", "the buff may come in a moment later")
    ns.OnAuras(state, Buffs({ 1, "other" }), 131.1)
    H.eq(Timers(state), "", "no buff came")
end)

H.test("a seal in combat: the time from the cast, the hidden buff that came with it tells when it is gone", function()
    local ns = Load()
    local state, seals = NewState(ns, "PALADIN")
    ns.OnAuras(state, Buffs({ 1, "other" }, { 2, "other" }), 90)
    -- the buff's event comes just before the cast's
    ns.OnAuras(state, Buffs({ 1 }, { 2 }, { 7 }), 100)
    ns.OnCast(state, seals, COMMAND, 100.1)
    ns.OnAuras(state, Buffs({ 1 }, { 2 }, { 7 }), 101.2)
    H.eq(Timers(state), "20375@130.1", "in combat")
    H.same(state.timers[1].ids, { [7] = true }, "the buff that stands for it")
    ns.OnAuras(state, Buffs({ 1 }, { 2 }, { 7 }, { 8 }), 105)
    H.same(state.timers[1].ids, { [7] = true }, "a later buff does not")

    -- cast again: the same instance stays, the time starts over, a buff of the same moment is not taken for it
    ns.OnCast(state, seals, COMMAND, 110)
    ns.OnAuras(state, Buffs({ 1 }, { 2 }, { 7 }, { 9 }), 110.1)
    ns.OnAuras(state, Buffs({ 1 }, { 2 }, { 7 }, { 9 }), 111.2)
    H.eq(Timers(state), "20375@140", "cast again")
    H.same(state.timers[1].ids, { [7] = true }, "the same buff")

    -- another seal: its own buff
    ns.OnCast(state, seals, FURY, 115)
    ns.OnAuras(state, Buffs({ 1 }, { 2 }, { 9 }, { 10 }), 115)
    ns.OnAuras(state, Buffs({ 1 }, { 2 }, { 9 }, { 10 }), 116.2)
    H.eq(Timers(state), "1311649@145", "another seal")
    ns.OnAuras(state, Buffs({ 1 }, { 2 }, { 9 }), 120)
    H.eq(Timers(state), "", "gone early, seen in combat")
end)

H.test("a seal from before the fight keeps its buff, and the end of the fight corrects the time", function()
    local ns = Load()
    local state, seals = NewState(ns, "PALADIN")
    ns.OnAuras(state, Buffs({ 1, "other" }), 90)
    ns.OnCast(state, seals, COMMAND, 100)
    ns.OnAuras(state, Buffs({ 1, "other" }, { 2, COMMAND, 130 }, { 3, "other" }), 100)
    ns.OnAuras(state, Buffs({ 1 }, { 2 }, { 3 }), 105)
    H.eq(Timers(state), "20375@130", "hidden now")
    -- buff 3 came with the cast, but it was read as something else then
    ns.OnAuras(state, Buffs({ 1 }, { 3 }), 106)
    H.eq(Timers(state), "", "gone in combat")

    ns.OnCast(state, seals, COMMAND, 110)
    ns.OnAuras(state, Buffs({ 1 }, { 4 }, { 5 }), 110)
    ns.OnAuras(state, Buffs({ 1 }, { 4 }, { 5 }), 111.2)
    H.same(state.timers[1].ids, { [4] = true, [5] = true }, "two buffs of the same moment: either can be the seal")
    ns.OnAuras(state, Buffs({ 1 }, { 5 }), 112)
    H.eq(Timers(state), "20375@140", "one of them left: the bar goes on by its time")
    ns.OnAuras(state, Buffs({ 1, "other" }, { 5, COMMAND, 141, 31 }), 115)
    H.eq(Timers(state), "20375@141", "read again after the fight")
    ns.OnAuras(state, Buffs({ 1, "other" }, { 5, "other" }), 116)
    H.eq(Timers(state), "", "gone after the fight")
end)

H.test("a loading screen renumbers the buffs: the bar goes on by its time until the buffs can be read", function()
    local ns = Load()
    local state, seals = NewState(ns, "PALADIN")
    ns.OnAuras(state, Buffs({ 2, COMMAND, 130 }), 100)
    ns.ForgetAuraIDs(state)
    ns.OnAuras(state, Buffs({ 52 }), 105)
    H.eq(Timers(state), "20375@130", "hidden under a new number")
    ns.OnAuras(state, Buffs({ 52, "other" }), 110)
    H.eq(Timers(state), "", "readable and not there")

    ns.OnAuras(state, Buffs({ 3, COMMAND, 150 }), 120)
    ns.ForgetAuraIDs(state)
    ns.OnAuras(state, Buffs({ 60 }), 121)
    ns.OnCast(state, seals, COMMAND, 125)
    ns.OnAuras(state, Buffs({ 61 }), 125)
    ns.OnAuras(state, Buffs({ 61 }), 126.2)
    H.same(state.timers[1].ids, { [61] = true }, "a new cast is followed by its buff again")
end)

H.test("a cast that renews a buff the AddOn could not name keeps its bar", function()
    local ns = Load()
    -- a /reload in the fight: the first list is hidden, and the cast renews the seal under the same number
    local state, seals = NewState(ns, "PALADIN")
    ns.OnAuras(state, Buffs({ 1 }, { 7 }), 100)
    ns.OnCast(state, seals, COMMAND, 105)
    ns.OnAuras(state, Buffs({ 1 }, { 7 }), 105)
    ns.OnAuras(state, Buffs({ 1 }, { 7 }, { 8 }), 106.1)
    H.eq(Timers(state), "20375@135", "the bar stays")
    ns.OnAuras(state, Buffs({ 1 }, { 7 }), 110)
    H.eq(Timers(state), "20375@135", "a buff that came with the cast and left is not the seal for sure")
    ns.OnAuras(state, Buffs(), 111)
    H.eq(Timers(state), "", "every buff gone")

    -- a loading screen with a seal up, then the same
    state, seals = NewState(ns, "PALADIN")
    ns.OnAuras(state, Buffs({ 1, "other" }, { 2, COMMAND, 130 }), 100)
    ns.ForgetAuraIDs(state)
    ns.OnAuras(state, Buffs({ 51 }, { 52 }), 105)
    ns.OnCast(state, seals, COMMAND, 110)
    ns.OnAuras(state, Buffs({ 51 }, { 52 }), 111.2)
    H.eq(Timers(state), "20375@140", "after a loading screen")

    -- the bar ran out before the seal (it lasts longer than known), and the seal is cast again
    state, seals = NewState(ns, "PALADIN")
    ns.OnAuras(state, Buffs({ 1, "other" }), 90)
    ns.OnCast(state, seals, COMMAND, 100)
    ns.OnAuras(state, Buffs({ 1 }, { 7 }), 100)
    ns.OnAuras(state, Buffs({ 1 }, { 7 }), 101.2)
    ns.DropFinished(state, 130)
    ns.OnCast(state, seals, COMMAND, 133)
    ns.OnAuras(state, Buffs({ 1 }, { 7 }), 134.2)
    H.eq(Timers(state), "20375@163", "cast again after its bar")
    ns.OnAuras(state, Buffs({ 1 }), 140)
    H.eq(Timers(state), "", "only a buff known to be something else is left")

    -- seals switched on in the fight: the running seal was read as not tracked until then
    state, seals = NewState(ns, "PALADIN")
    ns.SetEntries(state, {})
    ns.OnAuras(state, Buffs({ 7, "other" }), 100)
    ns.SetEntries(state, { seals })
    ns.OnAuras(state, Buffs({ 7 }), 105)
    ns.OnCast(state, seals, COMMAND, 106)
    ns.OnAuras(state, Buffs({ 7 }), 107.2)
    H.eq(Timers(state), "20375@136", "switched on in the fight")
end)

H.test("buffs that do not end, spells switched off, test and sample bars", function()
    local ns = Load()
    local state, seals = NewState(ns, "PALADIN")
    ns.OnAuras(state, Buffs({ 1, COMMAND, 0, 0 }), 100)
    H.eq(Timers(state), "", "a buff without a duration gets no bar")

    ns.AddTestTimers(state, 100)
    H.eq(Timers(state), "21084@130", "a seal's test bar")
    H.eq(ns.HasRealBars(state), false, "test bars are no real ones")
    ns.OnAuras(state, Buffs({ 1, "other" }), 101)
    H.eq(Timers(state), "21084@130", "a buff list leaves the test bar")
    ns.OnCast(state, seals, COMMAND, 102)
    H.eq(Timers(state), "20375@132", "a real seal ends it")
    H.eq(ns.HasRealBars(state), true, "a real one")
    ns.SetEntries(state, {})
    H.eq(Timers(state), "", "switched off")

    local hunter, hawk = NewState(ns, "HUNTER")
    ns.AddTestTimers(hunter, 100)
    H.eq(Timers(hunter), "1293241@112 1293241@118", "two test hawks")
    ns.OnCast(hunter, hawk, HAWK, 101)
    H.eq(Timers(hunter), "1293241@119", "a real hawk ends both")
    local shown = {}
    for i, bar in ipairs(ns.ListBars(hunter, 103, true)) do shown[i] = bar.remaining end
    H.same(shown, { 16, 16 }, "Edit Mode: a sample fills the free place below the real bar")
    H.eq(#ns.ListBars(hunter, 103, false), 1, "without Edit Mode only the real bar")
    ns.ClearTimers(hunter)
    shown = {}
    for i, bar in ipairs(ns.ListBars(hunter, 103, true)) do shown[i] = bar.remaining end
    H.same(shown, { 6, 12 }, "samples alone")
end)

H.test("an entry tracked without bars: its timer runs, but no bar, sample or test bar shows it", function()
    local ns = Load()
    local state, seals = NewState(ns, "PALADIN")
    ns.SetEntries(state, state.entries, { [seals] = true })
    H.eq(ns.CountBars(state), 0, "no bar")
    ns.OnAuras(state, Buffs({ 2, COMMAND, 110 }), 90)
    H.eq(Timers(state), "20375@110", "the seal is followed")
    H.eq(#ns.ListBars(state, 90, true), 0, "not shown, nor a sample in Edit Mode")
    H.eq(ns.HasRealBars(state), false, "it is no real bar")
    ns.AddTestTimers(state, 90)
    H.eq(Timers(state), "20375@110", "no test bar, and the seal is still followed")
    ns.SetEntries(state, state.entries)
    H.eq(#ns.ListBars(state, 90, true), 1, "with its bar again")
    H.eq(ns.HasRealBars(state), true, "a real bar now")
end)

H.test("test bars beside a spell followed without its bar (FRV-1108)", function()
    local ns = Load()
    local state = NewState(ns, "MAGE")
    local entries = {}
    for _, entry in ipairs(state.entries) do entries[entry.key] = entry end
    local barrier, power = entries.mageIceBarrier, entries.mageArcanePower
    local BARRIER = barrier.spellIDs[1]
    -- What the bars show, as "key remaining" texts
    local function Shown(now)
        local list = {}
        for i, bar in ipairs(ns.ListBars(state, now, false)) do list[i] = bar.entry.key .. " " .. bar.remaining end
        return list
    end
    ns.SetEntries(state, { barrier, power }, { [barrier] = true })
    ns.OnCast(state, barrier, BARRIER, 100)
    H.eq(ns.HasRealBars(state), false, "Ice Barrier runs without a bar")
    ns.AddTestTimers(state, 101)
    H.same(Shown(101), { "mageArcanePower 15" }, "the test bar")
    H.same({ ns.GetStatus(state, "mageIceBarrier", 101) }, { "present", 160 }, "Ice Barrier still counts")
    ns.AddTestTimers(state, 102)
    H.same(Shown(102), { "mageArcanePower 15" }, "asked again: one test bar, from the start")
    ns.OnCast(state, barrier, BARRIER, 103)
    H.same(Shown(103), { "mageArcanePower 14" }, "Ice Barrier cast again leaves it")
    ns.OnAuras(state, Buffs(), 105)
    H.same({ Shown(105), ns.GetStatus(state, "mageIceBarrier", 105) }, { { "mageArcanePower 12" }, "absent" }, "nor does its end")
    ns.OnAuras(state, Buffs({ 3, BARRIER, 166, 60 }), 106)
    H.same({ Shown(106), ns.GetStatus(state, "mageIceBarrier", 106) }, { { "mageArcanePower 11" }, "present", 166 }, "nor its buff")
    ns.SetEntries(state, { barrier, power })
    H.same(Shown(107), { "mageIceBarrier 59" }, "its bar switched on: a real bar ends the test bars")

    ns.SetEntries(state, { barrier, power }, { [barrier] = true })
    ns.AddTestTimers(state, 108)
    ns.OnCast(state, power, power.spellIDs[1], 109)
    H.same(Shown(109), { "mageArcanePower 15" }, "a real bar ends the test bar")
    H.eq(ns.HasRealBars(state), true, "and refuses the next ones")
    H.same({ ns.GetStatus(state, "mageIceBarrier", 109) }, { "present", 166 }, "Ice Barrier counts all the time")

    ns.ClearTimers(state)
    ns.SetEntries(state, { barrier, power })
    ns.AddTestTimers(state, 200)
    H.eq(#state.timers, 2, "both have a bar")
    ns.SetEntries(state, { barrier, power }, { [barrier] = true })
    H.eq(Timers(state), power.spellIDs[1] .. "@215", "a bar switched off takes its test bar along")
end)

H.test("a list of bars is filled again when it is given, with no bar of the time before (FRV-945)", function()
    local ns = Load()
    local hunter, entry = NewState(ns, "HUNTER")
    ns.OnCast(hunter, entry, entry.spellIDs[1], 100)
    ns.OnCast(hunter, entry, entry.spellIDs[1], 106)
    local list = ns.ListBars(hunter, 107, false)
    local first = list[1]
    ns.DropFinished(hunter, 119)
    H.eq(ns.ListBars(hunter, 119, false, list), list, "the same list")
    H.eq(#list == 1 and list[1] == first and first.remaining, 5, "one hawk left, in the first bar's table")
    H.same(ns.ListBars(hunter, 119, true, list), ns.ListBars(hunter, 119, true), "with samples as in a new list")
    H.same(ns.ListBars(hunter, 119, false, list), ns.ListBars(hunter, 119, false), "and without them again")
end)

H.test("a rank that lasts another time than the others: Banish for 20 or 30 seconds (FRV-981)", function()
    local ns = Load()
    local BANISH, BANISH_2 = 710, 18647
    local state, banish = NewState(ns, "WARLOCK")
    ns.OnCast(state, banish, BANISH, 100)
    H.eq(Timers(state), BANISH .. "@120", "rank 1")
    ns.OnCast(state, banish, BANISH_2, 110)
    H.eq(Timers(state), BANISH_2 .. "@140", "rank 2, one at once")
    H.eq(state.timers[1].duration, 30, "the whole length of its bar")
    H.same({ ns.DescribeDuration(banish), ns.DescribeDuration(state.entries[2]) }, { "20 or 30", "300" }, "for /fst debug")

    -- the same for a buff, until the client has shown how long it lasts
    local buff = { key = "test", track = "aura", spellIDs = { 1, 2 }, duration = 10, durations = { [1] = 40 }, max = 1 }
    ns.SetEntries(state, { buff })
    ns.OnCast(state, buff, 2, 200)
    H.eq(Timers(state), "2@210", "without a duration of its own")
    ns.AddTestTimers(state, 300)
    H.eq(state.timers[1].duration, 40, "a test bar has that of the first rank")
    ns.ClearTimers(state)
    H.eq(ns.ListBars(state, 300, true)[1].duration, 40, "a sample too")
end)

-- The entry with this key
local function Entry(ns, key)
    for _, entry in ipairs(ns.SPELLS) do
        if entry.key == key then return entry end
    end
end

H.test("the Warrior's, Rogue's, Druid's and Shaman's plain bars: IDs, seconds, tracking, on or off (FRV-986)", function()
    local ns = Load()
    for key, row in pairs({
        warriorDeathWish = { "WARRIOR", "12328", 30, "aura", true }, warriorRecklessness = { "WARRIOR", "1719", 15, "aura", true },
        warriorShieldWall = { "WARRIOR", "871", 12, "aura", true }, warriorLastStand = { "WARRIOR", "12975", 20, "cast", true },
        warriorRetaliation = { "WARRIOR", "20230", 15, "aura", false },
        warriorSweepingStrikes = { "WARRIOR", "12292", 20, "aura", false },
        warriorShieldBlock = { "WARRIOR", "2565", 7, "aura", false },
        warriorBattleShout = { "WARRIOR", "6673 5242 6192 11549 11550 11551 25289", 180, "aura", false },
        rogueBladeFlurry = { "ROGUE", "13877", 15, "aura", true }, rogueAdrenalineRush = { "ROGUE", "13750", 15, "aura", true },
        rogueEvasion = { "ROGUE", "5277", 15, "aura", true }, rogueSprint = { "ROGUE", "2983 8696 11305", 15, "aura", false },
        druidBarkskin = { "DRUID", "22812", 15, "aura", true }, druidInnervate = { "DRUID", "29166", 20, "cast", true },
        druidTigersFury = { "DRUID", "5217", 6, "aura", true }, druidFrenziedRegeneration = { "DRUID", "22842", 10, "aura", true },
        druidNaturesGrasp = { "DRUID", "16689 16810 16811 16812 16813 17329", 45, "aura", false },
        druidDash = { "DRUID", "1850 9821", 15, "aura", false },
        shamanRageOfTheFarseer = { "SHAMAN", "425336", 25, "aura", true },
        shamanLightningMastery = { "SHAMAN", "16166", 15, "aura", true }
    }) do
        local entry = Entry(ns, key)
        H.same({ entry.class, table.concat(entry.spellIDs, " "), entry.duration, entry.track, entry.enabled }, row, key)
        H.eq(entry.max, 1, key .. ": one at once")
        local state = NewState(ns, entry.class)
        ns.OnCast(state, entry, entry.spellIDs[#entry.spellIDs], 100)
        H.eq(Timers(state), entry.spellIDs[#entry.spellIDs] .. "@" .. 100 + entry.duration, key .. ": its last rank")
    end
    for _, class in ipairs({ "WARRIOR", "ROGUE", "DRUID", "SHAMAN" }) do
        local colors = {}
        for _, entry in ipairs(ns.SpellsOfClass(ns.SPELLS, class)) do
            local color = entry.color.r .. " " .. entry.color.g .. " " .. entry.color.b
            H.eq(colors[color], nil, entry.key .. ": a color of its own")
            colors[color] = true
        end
    end
end)

H.test("Slice and Dice: a cast of unknown length has no bar, a buff that can be read corrects it (FRV-989)", function()
    local ns = Load()
    local state = NewState(ns, "ROGUE")
    local entry = Entry(ns, "rogueSliceAndDice")
    H.eq(ns.DescribeDuration(entry), "9 to 21", "its seconds as text")
    H.eq(ns.DescribeDuration(Entry(ns, "shamanFireTotem")), "20 to 300", "more than two of them")
    ns.OnCast(state, entry, 5171, 0, 21)
    H.eq(Timers(state), "5171@21", "5 points")
    ns.OnCast(state, entry, 5171, 2, 9)
    H.eq(Timers(state), "5171@11", "a second cast replaces it")
    ns.OnAuras(state, Buffs({ 1, 5171, 11.5, 9.5 }), 3)
    H.eq(Timers(state), "5171@11.5", "the buff's own time")
    H.eq(ns.OnCast(state, entry, 6774, 5, nil), true, "a cast nobody knows the length of")
    H.eq(Timers(state), "", "is no bar, and the one before is over")
    ns.OnAuras(state, Buffs({ 2 }), 6)
    H.eq(Timers(state), "", "a hidden buff says nothing")
    ns.OnAuras(state, Buffs({ 2, 6774, 26, 21 }), 7)
    H.eq(Timers(state), "6774@26", "one that can be read does")
    ns.OnCast(state, entry, 6774, 8, 12)
    H.eq(Timers(state), "6774@20", "not the length of the last buff")
end)

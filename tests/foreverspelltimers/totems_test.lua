local H = require("harness")

-- ForeverSpellTimers without the client: how the Shaman's totems are followed (Totems.lua, FRV-992), and the length of a
-- finishing move by its combo points and the talent's rank (ComboPoints.lua, Spec.lua, FRV-989).

local FIRE, EARTH, WATER, AIR = 1, 2, 3, 4
local SEARING, SEARING_6, MAGMA, STONESKIN, STONECLAW, MANA_TIDE, GROUNDING = 3599, 10438, 8190, 8071, 5730, 16190, 8177
local RECALL, CALL = 36936, 66843

local function Load()
    local ns = H.LoadAddon("addons/ForeverSpellTimers", { "JimsForeverSettings.lua", "Spells.lua", "reminders/", "Core.lua",
        "Totems.lua", "SealTexts.lua", "Conditions.lua", "ReminderCore.lua", "ReminderChecks.lua", "SettingsList.lua", "Spec.lua",
        "ComboPoints.lua" })
    -- no point in any talent, until a test says otherwise
    ns.GetTalentRank = function() return 0 end
    return ns, ns.NewTotems()
end

-- The slots as text: "3599@30 empty ? ?", the spell and its end, empty or unknown
local function Say(ns, totems, now)
    ns.SettleTotems(totems, now)
    local list = {}
    for index, slot in ipairs(totems.slots) do
        list[index] = slot.status == "totem" and (slot.spellID or "someone") .. "@" .. slot.expires
            or slot.status == "empty" and "empty" or "?"
    end
    return table.concat(list, " ")
end

-- What the client says about a slot
local function Up(spellID, expires, duration) return { isUp = true, spellID = spellID, expires = expires, duration = duration } end
local EMPTY = { isUp = false }

-- Every slot read as empty at a time
local function Clear(ns, totems, now)
    for slot = FIRE, AIR do ns.OnTotemRead(totems, slot, EMPTY, now) end
end

H.test("totems: a plain read is the truth, and its duration counts for later casts over the table's", function()
    local ns, totems = Load()
    H.eq(Say(ns, totems, 0), "? ? ? ?", "nothing known")
    ns.OnTotemRead(totems, FIRE, Up(SEARING, 40, 36), 4)
    ns.OnTotemRead(totems, EARTH, EMPTY, 4)
    H.eq(Say(ns, totems, 4), "3599@40 empty ? ?", "read")
    ns.OnTotemCast(totems, SEARING, 10)
    H.eq(Say(ns, totems, 10), "3599@46 empty ? ?", "36 s as read, not the table's 30")
    ns.OnTotemRead(totems, WATER, Up(nil, 90, 60), 10)
    H.eq(Say(ns, totems, 10), "3599@46 empty someone@90 ?", "a totem the client does not name stands too")
end)

H.test("totems: a cast for each slot, a second one of the element replaces it, gone at its end", function()
    local ns, totems = Load()
    for _, spellID in ipairs({ SEARING_6, STONESKIN, MANA_TIDE, GROUNDING }) do
        H.eq(ns.OnTotemCast(totems, spellID, 100), true, "a totem")
    end
    H.eq(ns.OnTotemCast(totems, 403, 100), false, "Lightning Bolt is none")
    H.eq(Say(ns, totems, 100), "10438@155 8071@400 16190@113 8177@145", "each in its slot for its seconds")
    ns.OnTotemCast(totems, MAGMA, 102)
    H.eq(Say(ns, totems, 102), "8190@122 8071@400 16190@113 8177@145", "Magma in place of Searing")
    H.eq(Say(ns, totems, 113), "8190@122 8071@400 empty 8177@145", "Mana Tide's end")
    H.eq(totems.slots[WATER].since, 113, "empty since its end")
    H.same({ ns.GetNoTotemSince(totems, 114) }, { nil, 400 }, "the last one ends")
    H.same({ ns.GetNoTotemSince(totems, 500) }, { 400 }, "since then none stands")
end)

H.test("totems: Totemic Recall empties all, a Call leaves them unknown but for totems cast beside it", function()
    local ns, totems = Load()
    ns.OnTotemCast(totems, SEARING, 0)
    ns.OnTotemCast(totems, RECALL, 5)
    H.eq(Say(ns, totems, 5), "empty empty empty empty", "also those nobody knew")
    ns.OnTotemEvent(totems, FIRE, nil, 5.1)
    H.eq(totems.events[1].how, "cast", "its events are its own")
    H.eq(ns.GetNoTotemSince(totems, 7), 5, "none since the Recall")

    ns.OnTotemCast(totems, CALL, 10)
    H.eq(Say(ns, totems, 10), "? ? ? ?", "in a fight nobody tells which")
    H.same({ ns.GetNoTotemSince(totems, 10) }, {}, "unknown is not none")
    for slot = FIRE, AIR do ns.OnTotemEvent(totems, slot, nil, 10.2) end
    H.eq(Say(ns, totems, 12), "? ? ? ?", "its events empty no slot")
    ns.OnTotemCast(totems, STONECLAW, 19.8)
    ns.OnTotemCast(totems, CALL, 20)
    ns.OnTotemCast(totems, SEARING, 20.1)
    H.eq(Say(ns, totems, 20.1), "3599@50.1 5730@34.8 ? ?", "single casts just before and after it")
    ns.OnTotemRead(totems, WATER, Up(MANA_TIDE, 33, 13), 20.3)
    ns.OnTotemRead(totems, AIR, EMPTY, 20.3)
    H.eq(Say(ns, totems, 20.3), "3599@50.1 5730@34.8 16190@33 ?", "out of a fight the read tells, an empty one not yet")
    ns.OnTotemRead(totems, AIR, EMPTY, 20.7)
    H.eq(Say(ns, totems, 20.7), "3599@50.1 5730@34.8 16190@33 empty", "until the window is over")
end)

H.test("totems: the event while the read is hidden: of a cast just before or after it, else the totem is gone", function()
    local ns, totems = Load()
    Clear(ns, totems, 0)
    ns.OnTotemCast(totems, SEARING, 10)
    ns.OnTotemEvent(totems, FIRE, nil, 10.5)
    H.eq(Say(ns, totems, 12), "3599@40 empty empty empty", "half a second after the cast")
    ns.OnTotemEvent(totems, EARTH, nil, 20)
    ns.OnTotemCast(totems, STONECLAW, 20.4)
    H.eq(Say(ns, totems, 22), "3599@40 5730@35.4 empty empty", "just before the cast")
    ns.OnTotemEvent(totems, FIRE, nil, 25)
    H.eq(Say(ns, totems, 25.4), "3599@40 5730@35.4 empty empty", "a cast can still come")
    H.eq(Say(ns, totems, 25.6), "empty 5730@35.4 empty empty", "none came")
    H.eq(totems.slots[FIRE].since, 25, "gone since the event")
    ns.OnTotemEvent(totems, AIR, nil, 30)
    H.eq(Say(ns, totems, 31), "empty 5730@35.4 empty empty", "an empty slot stays empty")
    H.eq(totems.slots[AIR].since, 0, "since as long as before")
    local how = {}
    for index, event in ipairs(totems.events) do how[index] = event.how end
    H.same(how, { "cast", "cast", "gone", "gone" }, "how each was explained")
    for at = 40, 60 do ns.OnTotemEvent(totems, AIR, EMPTY, at) end
    H.eq(#totems.events, 12, "the last events only")
    H.eq(totems.events[12].how, "read", "a read explains it by itself")
end)

H.test("totems: right after a cast an empty read says nothing yet; death makes all unknown until the next read", function()
    local ns, totems = Load()
    ns.OnTotemCast(totems, SEARING, 10)
    ns.OnTotemRead(totems, FIRE, EMPTY, 10.1)
    H.eq(Say(ns, totems, 10.1), "3599@40 ? ? ?", "the totem comes a moment later")
    ns.OnTotemRead(totems, FIRE, EMPTY, 10.6)
    H.eq(Say(ns, totems, 10.6), "empty ? ? ?", "it did not")
    ns.OnTotemCast(totems, SEARING, 20)
    ns.OnTotemEvent(totems, EARTH, nil, 20)
    ns.ForgetTotems(totems, "death", 20.1)
    H.eq(Say(ns, totems, 25), "? ? ? ?", "dead, also for an event from before")
    Clear(ns, totems, 26)
    H.eq(ns.GetNoTotemSince(totems, 30), 26, "read again")
end)

H.test("totem bars: one per element, the short ones only by the option, none for an unknown or a nameless one", function()
    local ns, totems = Load()
    local state = ns.NewState()
    ns.SetEntries(state, ns.SpellsOfClass(ns.SPELLS, "SHAMAN"))
    local function Timers(isShortOnly, now)
        ns.SyncTotemBars(state, totems, isShortOnly, now)
        local list = {}
        for index, timer in ipairs(state.timers) do list[index] = timer.entry.key .. " " .. timer.spellID .. "@" .. timer.expires end
        return table.concat(list, ", ")
    end
    ns.OnTotemCast(totems, SEARING, 0)
    ns.OnTotemCast(totems, STONESKIN, 0)
    ns.OnTotemRead(totems, WATER, Up(nil, 40, 40), 0)
    H.eq(Timers(true, 0), "shamanFireTotem 3599@30", "under a minute")
    H.eq(Timers(false, 0), "shamanFireTotem 3599@30, shamanEarthTotem 8071@300", "every one")
    ns.OnTotemCast(totems, MAGMA, 5)
    H.eq(Timers(true, 5), "shamanFireTotem 8190@25", "the new one in the bar of the old, the long one out again")
    ns.AddTestTimers(state, 6)
    ns.OnTotemCast(totems, RECALL, 6)
    ns.SyncTotemBars(state, totems, true, 6)
    local tests = 0
    for _, timer in ipairs(state.timers) do tests = tests + (timer.isTest and 1 or 100) end
    H.eq(tests, 6, "the test bars stay")
    -- the seconds the ticket's table and the client's data give
    H.same({ ns.DurationOf(state.entries[3], 10438), ns.DurationOf(state.entries[4], 2484), ns.DurationOf(state.entries[5], 1325256),
        ns.DurationOf(state.entries[6], 25359) }, { 55, 45, 13, 300 }, "the table")
end)

H.test("totems: Trial by Fire lets Magma stand 10 s longer per rank, what was read counts for its rank only (FRV-1107)", function()
    local ns, totems = Load()
    local rank
    ns.GetTalentRank = function(spellID)
        H.eq(spellID, 16086, "the talent asked for")
        return rank
    end
    ns.OnTotemCast(totems, MAGMA, 0)
    H.eq(Say(ns, totems, 0), "? ? ? ?", "no rank, no time: never the 20 s")
    H.eq(ns.GetNoTotemSince(totems, 30), nil, "and nothing to remind of")
    ns.OnTotemEvent(totems, FIRE, nil, 40)
    H.eq(Say(ns, totems, 41), "empty ? ? ?", "its end is told all the same")
    for points, ends in pairs({ [0] = 120, 130, 140 }) do
        rank = points
        ns.OnTotemCast(totems, 10587, 100)
        H.eq(Say(ns, totems, 100), "10587@" .. ends .. " ? ? ?", points .. " points")
    end
    ns.OnTotemCast(totems, SEARING, 100)
    H.eq(Say(ns, totems, 100), "3599@130 ? ? ?", "another totem has nothing of it")

    rank = 2
    ns.OnTotemRead(totems, FIRE, Up(MAGMA, 245, 45), 200)
    -- a respec while it stands: the client still tells the old totem's time
    rank = 0
    ns.OnTotemRead(totems, FIRE, Up(MAGMA, 245, 45), 210)
    ns.OnTotemCast(totems, MAGMA, 300)
    H.eq(Say(ns, totems, 300), "8190@320 ? ? ?", "the other rank goes by the registry")
    rank = 2
    ns.OnTotemCast(totems, MAGMA, 300)
    H.eq(Say(ns, totems, 300), "8190@345 ? ? ?", "a read wins over the registry and the talent")
    ns.OnTotemRead(totems, FIRE, Up(MAGMA, 440, 40), 400)
    H.same(totems.durations, {}, "the usual time again: nothing to keep")
    rank = nil
    ns.OnTotemRead(totems, FIRE, Up(MAGMA, 550, 50), 500)
    H.same(totems.durations, {}, "a read says nothing for a rank nobody knows")
end)

H.test("combo points: the seconds for 1 to 5 points and each rank of the talent, nothing without either (FRV-989)", function()
    local ns = Load()
    local rule
    for _, entry in ipairs(ns.SPELLS) do rule = rule or entry.points end
    for rank, seconds in pairs({ [0] = { 9, 12, 15, 18, 21 }, { 10.35, 13.8, 17.25, 20.7, 24.15 }, { 11.7, 15.6, 19.5, 23.4, 27.3 },
        { 13.05, 17.4, 21.75, 26.1, 30.45 } }) do
        for points, wanted in ipairs(seconds) do
            H.eq(math.abs(ns.SecondsForPoints(rule, points, rank) - wanted) < 1e-9, true, points .. " points, rank " .. rank)
        end
    end
    H.same({ ns.SecondsForPoints(rule, nil, 1) or false, ns.SecondsForPoints(rule, 0, 1) or false, ns.SecondsForPoints(rule, 3, nil) or false },
        { false, false, false }, "unknown points or rank")
end)

H.test("combo points of a cast: read when it is sent, else what was told before, else what was just spent (FRV-989)", function()
    local ns = Load()
    local combo = ns.NewComboPoints()
    ns.NoteComboPoints(combo, 4, 0)
    ns.NoteFinisherSent(combo, 5171, 5)
    H.eq(ns.TakeFinisherPoints(combo, 5171, 1), 5, "read as it was sent")
    H.eq(ns.TakeFinisherPoints(combo, 5171, 1), nil, "once")
    ns.NoteFinisherSent(combo, 5171, nil)
    H.eq(ns.TakeFinisherPoints(combo, 5171, 2), 4, "hidden then: what was told before")
    ns.NoteComboPoints(combo, 0, 3)
    ns.NoteFinisherSent(combo, 5171, 0)
    H.eq(ns.TakeFinisherPoints(combo, 5171, 3.5), 4, "spent before it was sent")
    ns.NoteComboPoints(combo, 2, 4)
    ns.NoteComboPoints(combo, 0, 5)
    H.eq(ns.TakeFinisherPoints(combo, 5171, 5.6), nil, "spent too long ago")
    ns.NoteComboPoints(combo, 3, 6)
    ns.NoteComboPoints(combo, nil, 7)
    ns.NoteFinisherSent(combo, 5171, nil)
    H.eq(ns.TakeFinisherPoints(combo, 5171, 7), nil, "hidden since")
    ns.NoteFinisherSent(combo, 6774, 3)
    H.eq(ns.TakeFinisherPoints(combo, 5171, 8), nil, "of another spell")
end)

H.test("a talent's rank: the active one of two that share a place, 0 without a point, nil when no tree has it (FRV-989)", function()
    local ns = Load()
    H.same(ns.PickTalentRanks({ { spellID = 1, rank = 2, isActive = true }, { spellID = 2, rank = 3, isActive = false },
        { spellID = 3, rank = 0, isActive = true }, { spellID = 1, rank = 0, isActive = true } }), { 2, 0, 0 }, "the ranks")
    H.same(ns.PickTalentRanks({}), {}, "none")
end)

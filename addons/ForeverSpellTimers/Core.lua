local _, ns = ...

-- The defaults, the moves of old settings and the tracking logic without game calls (tests/foreverspelltimers/ runs
-- it outside the client): which bars run, from the player's casts and from lists of the player's buffs that the main
-- file reads. Out of combat a buff is followed by its aura instance ID. In combat the client hides the whole buff
-- list (seen in game, docs/forever-api-notes.md): a seal's bar runs on its time from the cast until the list can be
-- read again. A list that is shown while its buffs are hidden is used too: the buffs that appeared with the cast
-- stand for it then.

local ipairs = ipairs
local math_floor = math.floor
local math_huge = math.huge
local next = next
local pairs = pairs
local table_concat = table.concat
local table_remove = table.remove
local table_sort = table.sort
local tonumber = tonumber
local type = type

-- A second event of a "cast" spell within this many seconds belongs to the same cast (the GCD prevents real ones)
local DUPLICATE_CAST_WINDOW = 0.5
-- A buff belongs to a cast when it appeared at most this many seconds before its event ...
local AURA_BEFORE_CAST = 0.5
-- ... or after it; a cast whose buff has not shown up by then gets no bar
local AURA_AFTER_CAST = 1
ns.AURA_AFTER_CAST = AURA_AFTER_CAST

-- Positions are offsets from the screen center, bigger values are invalid
local POSITION_LIMIT = 4000

ns.DEFAULTS = {
    enabled = true,
    width = 200,
    height = 16,
    showIcon = true,
    warnUnder = 0, -- seconds left under which a bar has the warning color, 0: never
    warnColor = { r = 1, g = 0.15, b = 0.1 },
    warnOpacity = 100, -- percent, as every bar color's opacity
    shortTotems = true, -- only totems that last under a minute have a bar (Totems.lua)
    unsealedWrath = true, -- the Unsealed Wrath helper; its other settings are wrathHelper (SealTexts.lua)
    x = 0,
    y = -120
}

-- Value limits of the numeric settings (SettingsList.lua)
ns.LIMITS = {
    width = { min = 60, max = 400, step = 1 },
    height = { min = 6, max = 40, step = 1 },
    warnUnder = { min = 0, max = 30, step = 1 },
    opacity = { min = 0, max = 100, step = 1 }
}

--------------------------------------------------------------------------------
-- Saved settings
--------------------------------------------------------------------------------

-- Round a position offset, nil if it is not a sensible number
function ns.NormalizePosition(value)
    value = tonumber(value)
    -- value ~= value catches NaN, the limit also catches infinity
    if not value or value ~= value or value < -POSITION_LIMIT or value > POSITION_LIMIT then
        return nil
    end
    return math_floor(value + 0.5)
end

-- True for a color table with r, g, b numbers between 0 and 1
local function IsValidColor(color)
    if type(color) ~= "table" then
        return false
    end
    for _, channel in ipairs({ "r", "g", "b" }) do
        local value = color[channel]
        if type(value) ~= "number" or value ~= value or value < 0 or value > 1 then
            return false
        end
    end
    return true
end

-- "Only in a group" of Righteous Fury, a checkbox until 2.29.0, is the choice "Tell me to turn it off" (FRV-1240): on is "In
-- any group", off was the default and is the new one. set: All characters or a character's own
local function MoveFuryOption(set)
    local reminders = type(set) == "table" and set.reminders
    local options = type(reminders) == "table" and reminders.options
    if type(options) ~= "table" then
        return
    end
    local wasInGroup = options.paladinRighteousFuryInGroup
    if options.paladinRighteousFuryOffWhen == nil and type(wasInGroup) == "boolean" then
        options.paladinRighteousFuryOffWhen = wasInGroup and "group" or "tank"
    end
    options.paladinRighteousFuryInGroup = nil
end

-- Bring a saved table up to this version before SettingsList.lua checks its settings: what older versions saved
-- elsewhere is moved, and what is one for the account (the places, the timing log) is checked here
function ns.MoveOldSettings(db)
    db.x = ns.NormalizePosition(db.x) or ns.DEFAULTS.x
    db.y = ns.NormalizePosition(db.y) or ns.DEFAULTS.y
    db.wrathHelper = ns.MoveOldSealHelper(db.wrathHelper)
    if type(db.reminders) == "table" then
        -- the reminders' own place, both or none (ReminderBlock.lua)
        local x, y = ns.NormalizePosition(db.reminders.x), ns.NormalizePosition(db.reminders.y)
        db.reminders.x, db.reminders.y = x and y and x or nil, x and y or nil
    else
        db.reminders = nil
    end
    MoveFuryOption(db)
    for _, set in pairs(type(db.characters) == "table" and db.characters or {}) do
        MoveFuryOption(set)
    end
    if type(db.timingLog) ~= "table" then
        db.timingLog = nil -- the last timing log (/fst debug timing), nil without one
    end
    db.sealHelper = nil -- 2.2.0 saved its big, animated default looks here (never released, FRV-834)

    if type(db.spells) ~= "table" then
        db.spells = {}
    end
    -- settings of ForeverHawkTimer (1.x) had one color, the hawk bars'; moved once, its field is gone afterwards
    if IsValidColor(db.color) and type(db.spells.summonHawk) ~= "table" then
        db.spells.summonHawk = { color = db.color }
    end
    db.color = nil
end

--------------------------------------------------------------------------------
-- The tracked spells
--------------------------------------------------------------------------------

-- The registry's entries of one class, in its order
function ns.SpellsOfClass(spells, class)
    local list = {}
    for _, entry in ipairs(spells) do
        if entry.class == class then
            list[#list + 1] = entry
        end
    end
    return list
end

-- The classes of one registry or of several, each once, in their order (the order of the settings page's tabs)
function ns.TrackedClasses(...)
    local list, seen = {}, {}
    for _, entries in ipairs({ ... }) do
        for _, entry in ipairs(entries) do
            if not seen[entry.class] then
                seen[entry.class] = true
                list[#list + 1] = entry.class
            end
        end
    end
    return list
end

-- A class token as a word: "Hunter"
function ns.ClassLabel(class)
    return class:sub(1, 1) .. class:sub(2):lower()
end

-- The names of the registry's classes, "Paladin, Hunter"; names: class token -> the client's name for it
function ns.ListTrackedClasses(spells, names)
    local list = ns.TrackedClasses(spells)
    for index, class in ipairs(list) do
        list[index] = names and names[class] or ns.ClassLabel(class)
    end
    return table.concat(list, ", ")
end

-- Which classes have timers
function ns.DescribeTrackedClasses(spells, names)
    return "Spell Timers has timers for: " .. ns.ListTrackedClasses(spells, names)
end

-- What a player of a class without an entry is told
function ns.DescribeUntrackedClass(spells, className, names)
    return ("Nothing is tracked for a %s yet. %s."):format(className, ns.DescribeTrackedClasses(spells, names))
end

-- What the settings card of a spell says to a character of its class that has not learned it, nil for one that has;
-- IsKnown(spell ID): whether the character knows a spell
function ns.DescribeUnlearned(entry, IsKnown)
    for _, spellID in ipairs(entry.spellIDs) do
        if IsKnown(spellID) then
            return nil
        end
    end
    return ("Your character has not learned %s yet."):format(entry.noun or entry.name)
end

-- How long a spell of an entry lasts by the registry; for one that goes by combo points the longest without its talent
function ns.DurationOf(entry, spellID)
    return entry.points and entry.points.max or entry.durations and entry.durations[spellID] or entry.duration
end

-- Remember how long a spell lasted when the client told it, only while that is another time than the usual one: then
-- something this AddOn does not know of changes it (an item, for example). key: its spell ID, for a totem whose time goes by
-- a talent also the rank (Totems.lua)
function ns.LearnDuration(durations, key, seconds, usual)
    durations[key] = seconds ~= usual and seconds < math_huge and seconds or nil
end

-- The learned times as they were saved, without what cannot be one
function ns.CleanDurations(saved)
    local durations = {}
    for key, seconds in pairs(type(saved) == "table" and saved or {}) do
        if type(seconds) == "number" and seconds > 0 and seconds < math_huge then
            durations[key] = seconds
        end
    end
    return durations
end

-- The seconds an entry's spells last as text: "20 or 30", "9 to 21" for one that goes by combo points or has more than
-- two times
function ns.DescribeDuration(entry)
    if entry.points then
        return entry.points.base + entry.points.perPoint .. " to " .. entry.points.max
    end
    local list, seen = {}, {}
    for _, spellID in ipairs(entry.spellIDs) do
        local seconds = ns.DurationOf(entry, spellID)
        if not seen[seconds] then
            seen[seconds] = true
            list[#list + 1] = seconds
        end
    end
    table_sort(list)
    return #list > 2 and list[1] .. " to " .. list[#list] or table_concat(list, " or ")
end

-- How many bars the tracked entries can show at once
function ns.CountBars(state)
    local count = 0
    for _, entry in ipairs(state.entries) do
        if not state.hidden[entry] then
            count = count + entry.max
        end
    end
    return count
end

-- The state of the tracking: the running bars and what the casts and the buff lists told
--   timers: { entry, spellID, expires, duration, isTest }, the one that ends first comes first; for a buff also
--     castAt (its last cast, until the buffs that came with it are known), ids (the aura instance IDs that stand for
--     it) and unlisted (its IDs are lost)
function ns.NewState()
    return {
        entries = {},
        hidden = {}, -- entry -> true: tracked without bars (the seals of the Unsealed Wrath helper)
        byID = {}, -- spell ID -> entry
        timers = {},
        lastCast = {}, -- entry key -> time of the last counted cast
        durations = {}, -- what ns.LearnDuration keeps of the times that were read, saved per character
        firstSeen = {}, -- aura instance ID -> when a list had it first, -huge when it was there before the first list
        other = {}, -- aura instance ID -> true: once read as a buff that is not tracked
        known = {}, -- entry -> true: no timer means that it does not run (ns.GetStatus)
        hasList = false -- a buff list came in since the last loading screen
    }
end

-- Remove every timer that the test function names
local function RemoveTimers(state, shouldRemove)
    for index = #state.timers, 1, -1 do
        if shouldRemove(state.timers[index]) then
            table_remove(state.timers, index)
        end
    end
end

-- Forget what is known about the listed buffs: the next list is like the first one
local function ForgetBuffs(state)
    state.firstSeen = {}
    state.other = {}
    state.hasList = false
end

-- Set which entries are tracked, and which of them without bars ([entry] = true); bars of the others leave, and test bars
-- of an entry without its bar now or beside a real bar that shows from now on
function ns.SetEntries(state, entries, hidden)
    state.entries = entries
    state.hidden = hidden or {}
    -- a buff that was not tracked before can be tracked now
    ForgetBuffs(state)
    state.byID = {}
    local tracked, known = {}, {}
    for _, entry in ipairs(entries) do
        tracked[entry] = true
        known[entry] = state.known[entry]
        for _, spellID in ipairs(entry.spellIDs) do
            state.byID[spellID] = entry
        end
    end
    state.known = known
    RemoveTimers(state, function(timer)
        return not tracked[timer.entry]
    end)
    local hasRealBars = ns.HasRealBars(state)
    RemoveTimers(state, function(timer)
        return timer.isTest and (hasRealBars or state.hidden[timer.entry])
    end)
end

-- The entry a cast spell belongs to, nil if it is not tracked; nameOf(spellID): its name, nil when unknown
function ns.FindCastEntry(state, spellID, nameOf)
    if type(spellID) ~= "number" then
        return nil
    end
    if state.byID[spellID] then
        return state.byID[spellID]
    end
    local name
    for _, entry in ipairs(state.entries) do
        if entry.matchName then
            name = name or nameOf(spellID)
            if name and name == (nameOf(entry.spellIDs[1]) or entry.name) then
                return entry
            end
        end
    end
    return nil
end

--------------------------------------------------------------------------------
-- Timers
--------------------------------------------------------------------------------

-- Order timers by the time they end
local function SortTimers(state)
    table_sort(state.timers, function(a, b)
        return a.expires < b.expires
    end)
end

-- Drop finished timers; asked every frame, so without a test function made for each call (FRV-945)
function ns.DropFinished(state, now)
    local timers = state.timers
    for index = #timers, 1, -1 do
        if timers[index].expires <= now then
            table_remove(timers, index)
        end
    end
end

-- Remove every timer
function ns.ClearTimers(state)
    RemoveTimers(state, function()
        return true
    end)
end

-- The player died: nothing runs any more
function ns.OnDeath(state)
    ns.ClearTimers(state)
    for _, entry in ipairs(state.entries) do
        state.known[entry] = true
    end
end

-- The real timer of an entry that runs, nil without one; asked every frame
function ns.FindTimer(state, key, now)
    for _, timer in ipairs(state.timers) do
        if timer.entry.key == key and not timer.isTest and timer.expires > now then
            return timer
        end
    end
    return nil
end

-- How a tracked entry stands: "present" and when it ends, "absent", or "unknown" until a cast, death or a list without
-- hidden buffs has told (after a login in a fight, for example)
function ns.GetStatus(state, key, now)
    local timer = ns.FindTimer(state, key, now)
    if timer then
        return "present", timer.expires
    end
    for _, entry in ipairs(state.entries) do
        if entry.key == key and state.known[entry] then
            return "absent"
        end
    end
    return "unknown"
end

-- Add a timer; one more than the entry's max replaces the entry's timer that ends first
function ns.AddTimer(state, timer, now)
    -- a real bar also ends every test bar; a spell followed without its bar leaves them (FRV-1108)
    local endsTests = not timer.isTest and not state.hidden[timer.entry]
    RemoveTimers(state, function(other)
        return other.expires <= now or (endsTests and other.isTest)
    end)
    local count, first = 0, nil
    for index, other in ipairs(state.timers) do
        if other.entry == timer.entry then
            count = count + 1
            first = first or index
        end
    end
    if count >= timer.entry.max then
        table_remove(state.timers, first)
    end
    state.timers[#state.timers + 1] = timer
    SortTimers(state)
end

-- Bring the one timer of an entry in step with what is known of its spell; run: { spellID, expires, duration }, nil while
-- nothing of it runs (Totems.lua)
function ns.SetTimer(state, entry, run, now)
    local isRunning = run ~= nil and run.expires > now
    for _, timer in ipairs(state.timers) do
        if isRunning and timer.entry == entry and not timer.isTest then
            timer.spellID, timer.expires, timer.duration = run.spellID, run.expires, run.duration
            SortTimers(state)
            return
        end
    end
    if isRunning then
        ns.AddTimer(state, { entry = entry, spellID = run.spellID, expires = run.expires, duration = run.duration }, now)
        return
    end
    RemoveTimers(state, function(timer)
        return timer.entry == entry and not timer.isTest
    end)
end

-- True if a real timer with a bar runs; one of an entry tracked without bars shows none
function ns.HasRealBars(state)
    for _, timer in ipairs(state.timers) do
        if not timer.isTest and not state.hidden[timer.entry] then
            return true
        end
    end
    return false
end

-- Replace the bars by test bars of every entry (the newest full, the others older); only call it without real ones. The
-- timers of the entries tracked without bars stay: the reminders and the helper go by them
function ns.AddTestTimers(state, now)
    RemoveTimers(state, function(timer)
        return timer.isTest or not state.hidden[timer.entry]
    end)
    for _, entry in ipairs(state.entries) do
        local duration = ns.DurationOf(entry, entry.spellIDs[1])
        for index = 1, state.hidden[entry] and 0 or entry.max do
            local remaining = duration * (index + 1) / (entry.max + 1)
            ns.AddTimer(state, { entry = entry, spellID = entry.spellIDs[1], expires = now + remaining,
                duration = duration, isTest = true }, now)
        end
    end
end

-- What the bars show, from the top: { entry, spellID, remaining, duration } each
-- withSamples: sample bars fill the free places (Edit Mode), without breaking the order
-- list: the list of an earlier call to fill again with its tables, so asking every frame makes no new ones (FRV-945); a
-- new one without it
function ns.ListBars(state, now, withSamples, list)
    list = list or {}
    local count = 0
    for _, timer in ipairs(state.timers) do
        if not state.hidden[timer.entry] then
            count = count + 1
            local bar = list[count] or {}
            list[count] = bar
            bar.entry, bar.spellID, bar.duration = timer.entry, timer.spellID, timer.duration
            bar.remaining = timer.expires - now
        end
    end
    for index = #list, count + 1, -1 do
        list[index] = nil
    end
    if withSamples then
        local samples, running = {}, {}
        for _, bar in ipairs(list) do
            running[bar.entry] = (running[bar.entry] or 0) + 1
        end
        for _, entry in ipairs(state.entries) do
            local duration = ns.DurationOf(entry, entry.spellIDs[1])
            for index = (running[entry] or 0) + 1, state.hidden[entry] and 0 or entry.max do
                samples[#samples + 1] = { entry = entry, spellID = entry.spellIDs[1],
                    remaining = duration * index / (entry.max + 1), duration = duration }
            end
        end
        table_sort(samples, function(a, b)
            return a.remaining < b.remaining
        end)
        for _, sample in ipairs(samples) do
            local previous = list[#list]
            if previous and previous.remaining > sample.remaining then
                sample.remaining = previous.remaining
            end
            list[#list + 1] = sample
        end
    end
    return list
end

-- The color of a spell's bar with this many seconds left and its opacity in percent: the warning color under the set
-- time, else the spell's own
function ns.BarColor(db, key, remaining)
    if remaining < db.warnUnder then
        return db.warnColor, db.warnOpacity
    end
    local spell = db.spells[key]
    return spell.color, spell.opacity
end

--------------------------------------------------------------------------------
-- Casts and buffs
--------------------------------------------------------------------------------

-- A tracked spell was cast; returns false for a second event of the same cast
-- seconds: how long this cast lasts, for an entry with points; nil when nobody knows
function ns.OnCast(state, entry, spellID, now, seconds)
    if entry.track == "cast" then
        local last = state.lastCast[entry.key]
        if last and now - last < DUPLICATE_CAST_WINDOW then
            return false
        end
        state.lastCast[entry.key] = now
        seconds = ns.DurationOf(entry, spellID)
        ns.AddTimer(state, { entry = entry, spellID = spellID, expires = now + seconds, duration = seconds }, now)
        return true
    end

    state.lastCast[entry.key] = now
    if entry.points and not seconds then
        -- it started over for a time nobody knows: no bar until the buff can be read
        state.known[entry] = nil
        RemoveTimers(state, function(timer)
            return timer.entry == entry and not timer.isTest
        end)
        return true
    end
    state.known[entry] = true
    -- what the last buff lasted says nothing about one that goes by combo points
    local duration = seconds or state.durations[spellID] or ns.DurationOf(entry, spellID)
    for _, timer in ipairs(state.timers) do
        if timer.entry == entry and timer.spellID == spellID and not timer.isTest then
            -- cast again: the buff starts over, usually under the same instance ID
            timer.expires = now + duration
            timer.duration = duration
            timer.castAt = now
            timer.unlisted = nil
            SortTimers(state)
            return true
        end
    end
    ns.AddTimer(state, { entry = entry, spellID = spellID, expires = now + duration, duration = duration,
        castAt = now }, now)
    return true
end

-- Remember when each listed buff appeared first
local function UpdateFirstSeen(state, ids, now)
    -- the first list says nothing about when its buffs appeared
    local seenAt = state.hasList and now or -math_huge
    local firstSeen, other = {}, {}
    for id in pairs(ids) do
        firstSeen[id] = state.firstSeen[id] or seenAt
        other[id] = state.other[id]
    end
    state.firstSeen = firstSeen
    state.other = other
    state.hasList = true
end

-- The timer a readable buff belongs to
local function FindAuraTimer(state, entry, aura)
    for _, timer in ipairs(state.timers) do
        if timer.entry == entry and not timer.isTest
            and (timer.spellID == aura.spellID or (timer.ids and timer.ids[aura.id])) then
            return timer
        end
    end
    return nil
end

-- True if the entry has no free place and one of its timers still waits for the buff of its cast
local function IsWaitingForAura(state, entry, now)
    local count, waiting = 0, false
    for _, timer in ipairs(state.timers) do
        if timer.entry == entry and not timer.isTest then
            count = count + 1
            waiting = waiting or (timer.castAt ~= nil and not timer.ids and now < timer.castAt + AURA_AFTER_CAST)
        end
    end
    return waiting and count >= entry.max
end

-- The hidden buffs that can be the one of a cast, as a set of instance IDs, nil if there is none
-- readable: [aura instance ID] = true for the buffs that this list shows
local function FindCastAuras(state, castAt, readable)
    local likely, possible = {}, {}
    for id, seenAt in pairs(state.firstSeen) do
        if not readable[id] and not state.other[id] then
            possible[id] = true
            -- it appeared with the cast, or it was there before the first list and the cast may have renewed it
            if seenAt == -math_huge or (seenAt >= castAt - AURA_BEFORE_CAST and seenAt <= castAt + AURA_AFTER_CAST) then
                likely[id] = true
            end
        end
    end
    if next(likely) then
        return likely
    end
    -- nothing new came with the cast: it renewed a buff that appeared earlier
    return next(possible) and possible or nil
end

-- True if the buff of a timer that could not be read is still there; keeps the instance IDs that stand for it
-- readable: [aura instance ID] = true for the buffs that this list shows, all of them something else
local function IsAuraThere(state, timer, list, readable, now)
    -- after a loading screen the IDs can be new ones: only a list without hidden buffs proves that it is gone
    if timer.unlisted then
        return list.hidden > 0
    end
    local castAt = timer.castAt
    local isWindowOpen = castAt ~= nil and now < castAt + AURA_AFTER_CAST
    if not isWindowOpen then
        timer.castAt = nil
    end

    local ids = {}
    for id in pairs(timer.ids or {}) do
        if list.ids[id] and not readable[id] then
            ids[id] = true
        end
    end
    timer.ids = next(ids) and ids or nil
    if not timer.ids and castAt and not isWindowOpen then
        timer.ids = FindCastAuras(state, castAt, readable)
    end
    -- the buff can come in just after its cast
    return timer.ids ~= nil or isWindowOpen
end

-- A new list of the player's buffs:
--   ids: [aura instance ID] = true for every buff
--   auras: { id, spellID, expires, duration } of each readable buff of a tracked spell
--   other: [aura instance ID] = true for every readable buff that is not tracked
--   hidden: the number of buffs the client hides
function ns.OnAuras(state, list, now)
    UpdateFirstSeen(state, list.ids, now)

    local matched, readable = {}, {}
    for id in pairs(list.other) do
        readable[id] = true
        -- known to be something else: it never stands for a cast, also not when the client hides it later
        state.other[id] = true
    end
    -- the one that ends last comes last, so it is the one that stays when there are more than the entry's max
    table_sort(list.auras, function(a, b)
        return a.expires < b.expires
    end)
    for _, aura in ipairs(list.auras) do
        readable[aura.id] = true
        state.other[aura.id] = nil
        local entry = state.byID[aura.spellID]
        if entry and aura.duration > 0 and aura.expires > now then
            if not entry.points then
                ns.LearnDuration(state.durations, aura.spellID, aura.duration, ns.DurationOf(entry, aura.spellID))
            end
            state.known[entry] = true
            local timer = FindAuraTimer(state, entry, aura)
            -- the list can still hold the old seal right after a new one was cast
            if not timer and not IsWaitingForAura(state, entry, now) then
                timer = { entry = entry, expires = aura.expires }
                ns.AddTimer(state, timer, now)
            end
            if timer then
                timer.spellID = aura.spellID
                timer.expires = aura.expires
                timer.duration = aura.duration
                timer.ids = { [aura.id] = true }
                timer.unlisted = nil
                if timer.castAt and now >= timer.castAt + AURA_AFTER_CAST then
                    timer.castAt = nil
                end
                matched[timer] = true
            end
        end
    end

    if list.hidden == 0 then
        for _, entry in ipairs(state.entries) do
            state.known[entry] = entry.track == "aura" or state.known[entry]
        end
    end

    RemoveTimers(state, function(timer)
        return timer.entry.track == "aura" and not timer.isTest and not matched[timer]
            and not IsAuraThere(state, timer, list, readable, now)
    end)
    SortTimers(state)
end

-- A loading screen: the buffs can get new instance IDs, so the running bars go on by their time alone until their
-- buff can be read again
function ns.ForgetAuraIDs(state)
    ForgetBuffs(state)
    for _, timer in ipairs(state.timers) do
        if timer.entry.track == "aura" then
            timer.ids = nil
            timer.castAt = nil
            timer.unlisted = true
        end
    end
end

local _, ns = ...

-- The Shaman's totems without game calls (tests/foreverspelltimers/ runs it outside the client, FRV-992): what stands in
-- each of the four slots, 1 fire, 2 earth, 3 water, 4 air. In a fight the client can hide them, so there a slot follows
-- the player's own casts, the time and the event that something about it changed. What nobody could tell is unknown, and
-- unknown shows nothing. TotemReads.lua asks the client.

local ipairs = ipairs
local math_huge = math.huge
local math_max = math.max
local table_remove = table.remove

local SLOTS = 4
-- An event about a slot belongs to a cast of a totem for it that came at most this many seconds before or after it
local CAST_WINDOW = 0.5
ns.TOTEM_CAST_WINDOW = CAST_WINDOW
-- With "Only totems that last under a minute" those that stand this long or longer have no bar
local SHORT_SECONDS = 60
-- How many of the last events are kept for /fst debug reminders
local MAX_EVENTS = 12

local TOTEMIC_RECALL = 36936
-- Call of the Elements, of the Ancestors and of the Spirits: each places up to four totems
local CALLS = { [66842] = true, [66843] = true, [66844] = true }

-- [spell ID] = { slot, seconds, talent } of every totem of Spells.lua; talent: { talent, perRank }, nil for most
local TOTEMS = {}
-- The talents that make a totem stand longer, for TotemReads.lua to follow their ranks: [spell ID of the talent] = true
ns.TOTEM_TALENTS = {}
for _, entry in ipairs(ns.SPELLS) do
    if entry.track == "totem" then
        for _, spellID in ipairs(entry.spellIDs) do
            local talent = entry.talents and entry.talents[spellID]
            TOTEMS[spellID] = { slot = entry.slot, seconds = entry.durations[spellID] or entry.duration, talent = talent }
            if talent then
                ns.TOTEM_TALENTS[talent.talent] = true
            end
        end
    end
end

-- What is known of the totems:
--   slots       [slot] = { status, source, at, ... }: source and at say what told it and when
--     status      "totem", "empty" or "unknown"
--     spellID, expires, duration   of a totem; spellID nil: the client did not tell, expires huge: it has no end
--     since       of an empty one: when that began
--     castAt      when the player last cast something that changes it: a totem for it, a Call or Totemic Recall
--     changedAt   when an event about it came that no cast has explained yet, nil without one
--   durations   what ns.LearnDuration keeps of the times the client gave, the table to go on with or a new one
--   events      the last events about the slots, for /fst debug reminders: { slot, at, how } each; how: "read" (the client
--               told what stands), "cast" (a cast explains it), "gone" (none does) or "open" (one still can)
function ns.NewTotems(durations)
    local totems = { slots = {}, durations = durations or {}, events = {} }
    for slot = 1, SLOTS do
        totems.slots[slot] = { status = "unknown" }
    end
    return totems
end

-- How long a totem stands by the registry and the player's rank in its talent, and the key of its learned time: of its own
-- for each rank, so that another spec does not go by it. nil while the rank is not known
local function UsualSeconds(spellID)
    local totem = TOTEMS[spellID]
    if not totem.talent then
        return totem.seconds, spellID
    end
    local rank = ns.GetTalentRank(totem.talent.talent)
    if not rank then
        return nil, nil
    end
    return totem.seconds + totem.talent.perRank * rank, spellID .. ":" .. rank
end

local function SetUnknown(slot, source, now)
    slot.status, slot.source, slot.at = "unknown", source, now
    slot.spellID, slot.expires, slot.duration, slot.since = nil, nil, nil, nil
end

local function SetEmpty(slot, source, now)
    if slot.status == "empty" then
        return
    end
    slot.status, slot.source, slot.at, slot.since = "empty", source, now, now
    slot.spellID, slot.expires, slot.duration = nil, nil, nil
end

local function SetTotem(slot, source, now, spellID, expires, duration)
    slot.status, slot.source, slot.at, slot.since = "totem", source, now, nil
    slot.spellID, slot.expires, slot.duration = spellID, expires, duration
end

-- Say how the open events about a slot ended
local function CloseEvents(totems, index, how)
    for _, event in ipairs(totems.events) do
        if event.slot == index and event.how == "open" then
            event.how = how
        end
    end
    totems.slots[index].changedAt = nil
end

-- True if such a cast came inside the window up to a time
local function IsJustCast(slot, now)
    return slot.castAt ~= nil and now - slot.castAt <= CAST_WINDOW
end

-- What time alone changes: a totem whose end has passed is gone, and so is one whose event no cast has explained
function ns.SettleTotems(totems, now)
    for index, slot in ipairs(totems.slots) do
        if slot.status == "totem" and slot.expires <= now then
            SetEmpty(slot, "end", slot.expires)
        end
        if slot.changedAt and now - slot.changedAt > CAST_WINDOW then
            SetEmpty(slot, "event", slot.changedAt)
            CloseEvents(totems, index, "gone")
        end
    end
end

-- The client says what stands in a slot: { isUp, spellID, expires, duration }, spellID nil when it does not tell which
function ns.OnTotemRead(totems, index, read, now)
    ns.SettleTotems(totems, now)
    local slot = totems.slots[index]
    CloseEvents(totems, index, "read")
    if read.isUp then
        -- one that was read before can stand since before a change of the talents: its time says nothing about the new rank
        local isNews = slot.source ~= "read" or slot.spellID ~= read.spellID or slot.expires ~= read.expires
        SetTotem(slot, "read", now, read.spellID, read.expires, read.duration)
        if isNews and TOTEMS[read.spellID or 0] then
            local usual, key = UsualSeconds(read.spellID)
            if usual then
                ns.LearnDuration(totems.durations, key, read.duration, usual)
            end
        end
    elseif not IsJustCast(slot, now) then
        -- right after a cast the slot can still be empty; it is read again once the window is over
        SetEmpty(slot, "read", now)
    end
end

-- The player cast a totem, a Call or Totemic Recall; returns false for every other spell
function ns.OnTotemCast(totems, spellID, now)
    local totem = TOTEMS[spellID]
    if not (totem or CALLS[spellID] or spellID == TOTEMIC_RECALL) then
        return false
    end
    ns.SettleTotems(totems, now)
    if totem then
        local slot = totems.slots[totem.slot]
        local usual, key = UsualSeconds(spellID)
        local seconds = usual and (totems.durations[key] or usual)
        if seconds then
            SetTotem(slot, "cast", now, spellID, now + seconds, seconds)
        else
            SetUnknown(slot, "rank", now)
        end
        slot.castAt = now
        CloseEvents(totems, totem.slot, "cast")
        return true
    end
    for index, slot in ipairs(totems.slots) do
        if spellID == TOTEMIC_RECALL then
            SetEmpty(slot, "recall", now)
            slot.castAt = now
        elseif not IsJustCast(slot, now) then
            -- which totems a Call places nobody tells, unless each comes as a cast of its own just before or after it
            SetUnknown(slot, "call", now)
            slot.castAt = now
        end
        CloseEvents(totems, index, "cast")
    end
    return true
end

-- The event that something about a slot changed; read: what the client says about it, as ns.OnTotemRead takes it, nil
-- while it hides that. Then the event tells of a cast for the slot, or else that its totem is gone
function ns.OnTotemEvent(totems, index, read, now)
    local slot = totems.slots[index]
    ns.SettleTotems(totems, now)
    local isExplained = IsJustCast(slot, now)
    totems.events[#totems.events + 1] = { slot = index, at = now, how = read and "read" or isExplained and "cast" or "open" }
    if #totems.events > MAX_EVENTS then
        table_remove(totems.events, 1)
    end
    if read then
        ns.OnTotemRead(totems, index, read, now)
    elseif not isExplained then
        slot.changedAt = slot.changedAt or now
    end
end

-- Nobody knows any more what stands: the player died ("death"), or a loading screen ("loading")
function ns.ForgetTotems(totems, source, now)
    for index, slot in ipairs(totems.slots) do
        SetUnknown(slot, source, now)
        slot.castAt = nil
        CloseEvents(totems, index, "gone")
    end
end

-- Since when no totem stands; nil while one does or a slot is unknown, then with the time when the last one ends, if only
-- time can empty the slots
function ns.GetNoTotemSince(totems, now)
    ns.SettleTotems(totems, now)
    local since, ends = 0, nil
    for _, slot in ipairs(totems.slots) do
        if slot.status == "unknown" then
            return nil, nil
        elseif slot.status == "totem" then
            ends = math_max(ends or 0, slot.expires)
        else
            since = math_max(since, slot.since)
        end
    end
    if ends then
        return nil, ends < math_huge and ends or nil
    end
    return since, nil
end

-- Bring the bars of the totem entries in step with the slots; isShortOnly: "Only totems that last under a minute"
function ns.SyncTotemBars(state, totems, isShortOnly, now)
    ns.SettleTotems(totems, now)
    for _, entry in ipairs(state.entries) do
        if entry.track == "totem" then
            local slot = totems.slots[entry.slot]
            -- one without a name or without an end has no bar
            local hasBar = slot.status == "totem" and slot.spellID and slot.expires < math_huge
                and (not isShortOnly or slot.duration < SHORT_SECONDS)
            ns.SetTimer(state, entry, hasBar and slot or nil, now)
        end
    end
end

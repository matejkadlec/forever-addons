local _, ns = ...

-- The seal meter's log without game calls (FRV-848; tests/foreverspelltimers/ runs it outside the client): one record
-- per fight, what its swings add up to, and the averages that /fst seals prints. SealMeter.lua fills it.
--
-- WoW: Forever lets no AddOn read a hit's damage, but a fight's swings can be counted, and after the fight the client's
-- damage meter tells the total of each spell. So a seal's damage per chance is its total divided by its chances: one
-- for each landed swing with the seal up, one for each copy of it that was released. A swing whose white hit killed the
-- target left its seals nothing to hit: LostChances takes those chances out again (FRV-870).
--
-- The saved variable ForeverSpellTimersSealLog, one per character:
--   version = 1
--   since   = time() of the last login or reset of the client's damage meter: the IDs of its sessions may start over
--             there, so only a fight that ended later can hold the session of a new one; nil until one was seen
--   fights  = the records, the newest last, at most 200
--   choices = [weapon] = "righteousness" or "command": the seal that the helper's dynamic mode stacks with it
--             (FRV-843); nil until it chose one
-- A record:
--   at, dur         time() when the fight began; its length in seconds, from an opening swing or cast just before it
--   level, weapon   the player's level, the item ID of the main hand
--   speed           the weapon's base speed
--   group           true if the player was in a group at any time of the fight
--   swings          every main-hand swing in order, one text each: "5.8 command landed r3:righteousness h4 cast"
--                     seconds since the fight began; the seal that was up (a key of CYCLE_SEALS or NEED_SEALS, other
--                     or none; until 2.30.0 Seal of Wisdom and Seal of Light were other too);
--                     landed, avoided, or untold when nothing the client told says which;
--                     r<copies>:<seal> the copies it released; h<number> the Holy hits on the target in the swing's
--                     window (SWING_WINDOW); cast: a cast of the player's own fell into that window; kill: the
--                     target died in that window (not told in the logs of 2.7.0)
--   landed          [seal] = landed swings, none = those without a seal
--   released, left  [seal] = copies released, copies still up when the fight ended
--   casts           [spell ID] = how often the client told it as cast, procs such as Seal of Command's hit included
--   session, sessionDur, damage   the damage meter's session, its length and [spell ID] = total; nil without totals
--   noDamage        why there are no totals, nil with them

local ipairs = ipairs
local math_abs = math.abs
local math_floor = math.floor
local next = next
local pairs = pairs
local string_format = string.format
local string_gmatch = string.gmatch
local string_match = string.match
local table_concat = table.concat
local table_remove = table.remove
local table_sort = table.sort
local tonumber = tonumber
local type = type

local LOG_VERSION = 1
local MAX_FIGHTS = 200
-- What /fst seals looks at: the newest fights with one weapon
local AVERAGED_FIGHTS = 100
-- A session of the damage meter is this fight if their lengths differ by no more than this, in seconds
local SESSION_TOLERANCE = 5
-- Fewer chances than this say too little about a seal
ns.MIN_SEAL_CHANCES = 30
-- The dynamic mode leaves the seal it stacks only for one with more than this many times its damage per chance
local CHOICE_LEAD = 1.1
-- The spell ID of the white hits
local ATTACK = 6603
local NO_SEAL = "none"
-- What a Paladin casts between the swings (client tables, build 1.60.1.71619): Judgement has one spell for the cast and
-- others for the damage, one per seal and rank; Holy Strike does its damage under the spell of the cast, one per rank,
-- the highest first
ns.JUDGEMENT = 20271
ns.HOLY_STRIKES = { 10333, 10332, 5569, 2495, 680, 1866, 678, 679 }
local JUDGEMENT_DAMAGE = {
    20187, 20280, 20281, 20282, 20283, 20284, 20285, 20286, -- of Righteousness
    20467, 20963, 20964, 20965, 20966, -- of Command
    1311650, 1311655, 20183, 20411, 20412, 20413, 20414 -- of Fury
}

--------------------------------------------------------------------------------
-- A fight's record
--------------------------------------------------------------------------------

-- One decimal is enough for a time and keeps the file small
local function Round(seconds)
    return math_floor(seconds * 10 + 0.5) / 10
end

-- What came of a swing. A miss, dodge or parry is only told by nothing coming: that says something once the swing's
-- window has passed, and only if a landed swing would have changed an Echo buff
local function SwingOutcome(swing, endAt)
    if swing.landedAt then
        return "landed"
    elseif swing.isExtra or endAt - swing.at <= ns.SWING_WINDOW or not (swing.seal or next(swing.stacks)) then
        return "untold"
    end
    return "avoided"
end

-- The copies a landed swing released: [seal] = the stacks of every other seal than its own
local function ReleasedCopies(swing)
    local released = {}
    for seal, stacks in pairs(swing.stacks) do
        if seal ~= swing.seal then
            released[seal] = stacks
        end
    end
    return released
end

-- A swing as the text of the log
local function DescribeSwing(swing, startAt, outcome, released)
    local parts = { string_format("%.1f", swing.at - startAt), swing.seal or NO_SEAL, outcome }
    local seals = {}
    for seal in pairs(released) do
        seals[#seals + 1] = seal
    end
    table_sort(seals)
    for _, seal in ipairs(seals) do
        parts[#parts + 1] = string_format("r%d:%s", released[seal], seal)
    end
    if (swing.holy or 0) > 0 then
        parts[#parts + 1] = "h" .. swing.holy
    end
    if swing.hasCast then
        parts[#parts + 1] = "cast"
    end
    if swing.isKill then
        parts[#parts + 1] = "kill"
    end
    return table_concat(parts, " ")
end

-- The text of a swing read back: { at, seal, outcome, released = { [seal] = copies }, holy, hasCast, isKill }, nil
-- for no such
function ns.ParseSwing(text)
    local at, seal, outcome, rest = string_match(text, "^([%d.]+) (%a+) (%a+)(.*)$")
    if not at then
        return nil
    end
    local swing = { at = tonumber(at), seal = seal, outcome = outcome, released = {}, holy = 0, hasCast = false,
        isKill = false }
    for part in string_gmatch(rest, "%S+") do
        local copies, from = string_match(part, "^r(%d+):(%a+)$")
        local holy = string_match(part, "^h(%d+)$")
        if copies then
            swing.released[from] = tonumber(copies)
        elseif holy then
            swing.holy = tonumber(holy)
        elseif part == "cast" then
            swing.hasCast = true
        elseif part == "kill" then
            swing.isKill = true
        end
    end
    return swing
end

-- Write what a fight's swings and casts add up to into its record; again when something of it came late.
-- fight: startAt and endAt on the client's clock; at, level, weapon, speed and group as in the record;
--   swings: each as the seal cycle keeps it ({ at, seal, landedAt }, SealCycle.lua) with stacks ([seal] = the copies
--   before the swing), holy, hasCast, and isExtra for an extra attack, which the cycle does not follow;
--   casts: { at, spellID } each; left: [seal] = the copies when it ended
function ns.TallyFight(fight, record)
    record.at, record.dur = fight.at, Round(fight.endAt - fight.startAt)
    record.level, record.weapon, record.speed, record.group = fight.level, fight.weapon, fight.speed, fight.group == true
    record.swings, record.landed, record.released, record.left, record.casts = {}, {}, {}, {}, {}
    for i, swing in ipairs(fight.swings) do
        local outcome = SwingOutcome(swing, fight.endAt)
        local released = {}
        if outcome == "landed" then
            local seal = swing.seal or NO_SEAL
            record.landed[seal] = (record.landed[seal] or 0) + 1
            released = ReleasedCopies(swing)
            for from, copies in pairs(released) do
                record.released[from] = (record.released[from] or 0) + copies
            end
        end
        record.swings[i] = DescribeSwing(swing, fight.startAt, outcome, released)
    end
    for seal, copies in pairs(fight.left) do
        record.left[seal] = copies
    end
    for _, cast in ipairs(fight.casts) do
        record.casts[cast.spellID] = (record.casts[cast.spellID] or 0) + 1
    end
    return record
end

-- True if the damage meter's session of a record is about as long as the fight
function ns.IsSameLength(record)
    return record.sessionDur ~= nil and math_abs(record.sessionDur - record.dur) <= SESSION_TOLERANCE
end

--------------------------------------------------------------------------------
-- The log
--------------------------------------------------------------------------------

function ns.NewSealLog()
    return { version = LOG_VERSION, fights = {} }
end

-- True for a table whose keys are all of one type, and its values too
local function IsTableOf(value, keyType, valueType)
    if type(value) ~= "table" then
        return false
    end
    for key, entry in pairs(value) do
        if type(key) ~= keyType or type(entry) ~= valueType then
            return false
        end
    end
    return true
end

local function IsNumberOrNil(value)
    return value == nil or type(value) == "number"
end

-- True for a record that the averages can read
local function IsRecord(record)
    return type(record) == "table" and type(record.at) == "number" and type(record.dur) == "number"
        and IsNumberOrNil(record.weapon) and IsNumberOrNil(record.session) and IsNumberOrNil(record.sessionDur)
        and IsTableOf(record.swings, "number", "string") and IsTableOf(record.landed, "string", "number")
        and IsTableOf(record.released, "string", "number") and IsTableOf(record.casts, "number", "number")
        and (record.damage == nil or IsTableOf(record.damage, "number", "number"))
end

-- Drop the oldest fights over the limit
local function Trim(fights)
    while #fights > MAX_FIGHTS do
        table_remove(fights, 1)
    end
end

-- The saved choices checked: only a seal that the dynamic mode can choose, by a weapon's item ID. One stays when its
-- fights have left the log
local function CleanChoices(saved)
    local choices = nil
    for weapon, seal in pairs(type(saved) == "table" and saved or {}) do
        if type(weapon) == "number" and (seal == "righteousness" or seal == "command") then
            choices = choices or {}
            choices[weapon] = seal
        end
    end
    return choices
end

-- True for a log that a newer version of the AddOn saved. What it holds is unknown here, so it is neither checked nor
-- written: a player who goes back to this version keeps it for the newer one (FRV-944)
function ns.IsNewerSealLog(saved)
    return type(saved) == "table" and type(saved.version) == "number" and saved.version > LOG_VERSION
end

-- The saved log checked: another shape or version becomes an empty log, a broken record is left out. A newer one is not
-- given to it (IsNewerSealLog)
function ns.CleanSealLog(saved)
    if type(saved) ~= "table" or saved.version ~= LOG_VERSION or type(saved.fights) ~= "table" then
        return ns.NewSealLog()
    end
    local fights = {}
    for _, record in ipairs(saved.fights) do
        if IsRecord(record) then
            fights[#fights + 1] = record
        end
    end
    Trim(fights)
    saved.fights = fights
    saved.since = type(saved.since) == "number" and saved.since or nil
    saved.choices = CleanChoices(saved.choices)
    return saved
end

-- Add a fight's record as the newest
function ns.AddFight(log, record)
    log.fights[#log.fights + 1] = record
    Trim(log.fights)
end

-- True if another fight already took this session of the damage meter
function ns.IsSessionTaken(log, record, sessionID)
    for _, other in ipairs(log.fights) do
        if other ~= record and other.session == sessionID and other.at + other.dur >= (log.since or 0) then
            return true
        end
    end
    return false
end

--------------------------------------------------------------------------------
-- The averages
--------------------------------------------------------------------------------

-- Why a fight is left out of the averages: "group", "noTotals" or "length"; nil for one that counts
local function LeftOutReason(record)
    if record.group then
        return "group"
    elseif not record.damage then
        return "noTotals"
    elseif not ns.IsSameLength(record) then
        return "length"
    end
    return nil
end

-- The chances of a landed swing that never came because its white hit killed the target: [seal] = chances.
-- Seal of Righteousness and each of its copies always bring a Holy hit (47 of 47 swings before a fight's last second in
-- the first log): when fewer were told, the rest hit nothing, and neither did any other seal of the swing. The other
-- seals hit by chance, so with them alone only the target's death tells, and only without any Holy hit: one that came
-- shows that the white hit was not the killing one, and the seals had their chance.
-- A log of 2.7.0 does not tell the death: a last swing with only Seal of Command up keeps its chance there
local function LostChances(swing)
    local chances = { [swing.seal] = 1 }
    for seal, copies in pairs(swing.released) do
        chances[seal] = (chances[seal] or 0) + copies
    end
    local sure = chances.righteousness or 0
    if swing.holy >= sure and not (swing.isKill and swing.holy == 0) then
        return {}
    end
    chances.righteousness = sure - swing.holy
    return chances
end

-- Add a fight's chances to the seals' and its swings to the total
local function AddChances(result, record)
    for key, count in pairs(record.landed) do
        result.landed = result.landed + count
        if result.seals[key] then
            result.seals[key].chances = result.seals[key].chances + count
        end
    end
    for key, copies in pairs(record.released) do
        if result.seals[key] then
            result.seals[key].chances = result.seals[key].chances + copies
        end
    end
    for _, text in ipairs(record.swings) do
        local swing = ns.ParseSwing(text)
        for key, count in pairs(swing and swing.outcome == "landed" and LostChances(swing) or {}) do
            if result.seals[key] then
                result.seals[key].chances = result.seals[key].chances - count
            end
        end
    end
end

-- Add a fight's swings that released copies and had no cast of the player's own in their window: the Holy hits of each
local function AddReleases(byKind, record)
    for _, text in ipairs(record.swings) do
        local swing = ns.ParseSwing(text)
        local seal, copies = nil, nil
        if swing and swing.outcome == "landed" and not swing.hasCast then
            seal, copies = next(swing.released)
        end
        -- copies of two seals at once would not tell which of them hit
        if seal and next(swing.released, seal) == nil then
            local kind = copies .. seal
            local release = byKind[kind] or { seal = seal, copies = copies, count = 0, hits = 0 }
            release.count, release.hits = release.count + 1, release.hits + swing.holy
            byKind[kind] = release
        end
    end
end

-- [spell ID] = true for each of a list
local function SetOf(spellIDs)
    local set = {}
    for _, spellID in ipairs(spellIDs) do
        set[spellID] = true
    end
    return set
end

-- The spells whose damage per cast the averages tell: what they are cast as and what does their damage
local CAST_SPELLS = {
    judgement = { casts = SetOf({ ns.JUDGEMENT }), damage = SetOf(JUDGEMENT_DAMAGE) },
    holyStrike = { casts = SetOf(ns.HOLY_STRIKES), damage = SetOf(ns.HOLY_STRIKES) }
}

-- The sum of a record's values ([spell ID] = number) for the spells of a set
local function SumOf(values, spells)
    local sum = 0
    for spellID, value in pairs(values) do
        sum = sum + (spells[spellID] and value or 0)
    end
    return sum
end

-- Add a fight's casts and damage of Judgement and Holy Strike
local function AddCasts(sums, record)
    for key, spells in pairs(CAST_SPELLS) do
        local sum = sums[key] or { total = 0, casts = 0 }
        sum.total, sum.casts = sum.total + SumOf(record.damage, spells.damage), sum.casts + SumOf(record.casts, spells.casts)
        sums[key] = sum
    end
end

-- The values of a table as a list in the order of isBefore
local function SortedValues(map, isBefore)
    local list = {}
    for _, value in pairs(map) do
        list[#list + 1] = value
    end
    table_sort(list, isBefore)
    return list
end

-- What the newest fights with a weapon say; GetName(spell ID): a spell's name in the client's language, nil if unknown.
-- Returns
--   fights, landed     the fights that count and their landed swings
--   leftOut            { group, noTotals, length }: the fights that do not count
--   white              the damage of the white hits per landed swing, nil without a landed swing
--   seals              [key of CYCLE_SEALS] = { total, chances, perChance } of each seal with a chance
--   releases           { seal, copies, count, hits } each, by seal and copies
--   judgement, holyStrike   { total, casts, perCast }: the damage per cast of the player's, a cast that missed
--                      included; nil without a cast
--   others             { spellID, total } each, the biggest first: every spell that is neither Attack nor a seal
function ns.SealAverages(fights, weapon, GetName)
    local result = { fights = 0, landed = 0, leftOut = { group = 0, noTotals = 0, length = 0 }, seals = {} }
    local sealOfName = {}
    for key, seal in pairs(ns.CYCLE_SEALS) do
        result.seals[key] = { total = 0, chances = 0 }
        sealOfName[GetName(seal.spellIDs[1]) or seal.name] = key
    end
    local white, others, releases, casts, seen = 0, {}, {}, {}, 0
    -- the damage of a seal's hits and copies comes under spells of the seal's own name, another ID per rank
    local function AddDamage(spellID, total)
        local key = sealOfName[GetName(spellID) or false]
        if spellID == ATTACK then
            white = white + total
        elseif key then
            result.seals[key].total = result.seals[key].total + total
        else
            others[spellID] = others[spellID] or { spellID = spellID, total = 0 }
            others[spellID].total = others[spellID].total + total
        end
    end
    for i = #fights, 1, -1 do
        local record = fights[i]
        if record.weapon == weapon and seen < AVERAGED_FIGHTS then
            seen = seen + 1
            local reason = LeftOutReason(record)
            if reason then
                result.leftOut[reason] = result.leftOut[reason] + 1
            else
                result.fights = result.fights + 1
                AddChances(result, record)
                AddReleases(releases, record)
                AddCasts(casts, record)
                for spellID, total in pairs(record.damage) do
                    AddDamage(spellID, total)
                end
            end
        end
    end
    result.white = result.landed > 0 and white / result.landed or nil
    for key, seal in pairs(result.seals) do
        if seal.chances > 0 then
            seal.perChance = seal.total / seal.chances
        else
            result.seals[key] = nil
        end
    end
    for key, sum in pairs(casts) do
        if sum.casts > 0 then
            sum.perCast = sum.total / sum.casts
            result[key] = sum
        end
    end
    result.releases = SortedValues(releases, function(a, b)
        if a.seal ~= b.seal then
            return a.seal < b.seal
        end
        return a.copies < b.copies
    end)
    result.others = SortedValues(others, function(a, b)
        if a.total ~= b.total then
            return a.total > b.total
        end
        return a.spellID < b.spellID
    end)
    return result
end

-- True if a seal has chances enough to tell what it does; without any damage its spells were not found
local function IsMeasured(seal)
    return seal ~= nil and seal.chances >= ns.MIN_SEAL_CHANCES and seal.perChance > 0
end

-- The seal the dynamic mode stacks (FRV-843): the one of Seal of Righteousness and Seal of Command with more damage per
-- chance, nil until both are measured. current: the one it stacks now, nil for none yet; it is left only when the other
-- one leads by more than CHOICE_LEAD, so it also stays when fights that do not count (in a group) have pushed the
-- measured ones out of the averages
function ns.PickMeasuredSeal(averages, current)
    local righteousness, command = averages.seals.righteousness, averages.seals.command
    if not (IsMeasured(righteousness) and IsMeasured(command)) then
        return current
    elseif current == "righteousness" then
        return command.perChance > righteousness.perChance * CHOICE_LEAD and "command" or current
    elseif current == "command" then
        return righteousness.perChance > command.perChance * CHOICE_LEAD and "righteousness" or current
    end
    return command.perChance > righteousness.perChance and "command" or "righteousness"
end

-- The seal damage per swing of "stack this many times, then release" (count: "Switch seals at"): count + 1 swings, in
-- which the stacked seal hits count times and so do its copies, the releasing seal hits once and so does its one copy.
-- With 1 both orders are worth the same. nil while one of the two seals has fewer than MIN_SEAL_CHANCES chances
function ns.CycleValue(averages, stackKey, releaseKey, count)
    local stack, release = averages.seals[stackKey], averages.seals[releaseKey]
    if not stack or not release or stack.chances < ns.MIN_SEAL_CHANCES or release.chances < ns.MIN_SEAL_CHANCES then
        return nil
    end
    return (2 * count * stack.perChance + 2 * release.perChance) / (count + 1)
end

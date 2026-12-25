local _, ns = ...

-- How long a finishing move lasts whose time goes by the combo points it takes: a Rogue's Slice and Dice (FRV-989), an
-- entry of Spells.lua with points. The rule and what is known of the points of a cast are decided without game calls
-- (tests/foreverspelltimers/ runs it outside the client). The client can hide the points; then nobody knows how long the
-- cast lasts, and its bar waits for the buff.

local CreateFrame = CreateFrame
local GetTime = GetTime
local ipairs = ipairs
local math_min = math.min
local pcall = pcall
local string_format = string.format
local table_remove = table.remove
local tostring = tostring
local type = type

local IsSecret = ns.IsSecret

-- Points that went away at most this many seconds before a cast were its points
local SPENT_WINDOW = 0.5
-- How many casts are kept for /fst debug
local MAX_CASTS = 5

-- The seconds a cast lasts by an entry's rule: rank is that of its talent; nil when the points or the rank are not known
function ns.SecondsForPoints(rule, points, rank)
    if not (points and points > 0 and rank) then
        return nil
    end
    return math_min(rule.base + rule.perPoint * points, rule.max) * (1 + rule.perRank * rank)
end

-- What is known of the player's points: count (nil: hidden), spent and spentAt, how many went away last and when, and
-- sentSpell and sentPoints, the last finishing move that was sent and the points it had
function ns.NewComboPoints()
    return {}
end

-- The client told of the points, nil while it hides them
function ns.NoteComboPoints(combo, count, now)
    if count == 0 and combo.count and combo.count > 0 then
        combo.spent, combo.spentAt = combo.count, now
    end
    combo.count = count
end

-- A finishing move was sent, before its points are spent; count: what the client says then. It takes at least one point, so
-- 0 says no more than a hidden count, and what was told before counts
function ns.NoteFinisherSent(combo, spellID, count)
    count = count and count > 0 and count or combo.count
    combo.sentSpell, combo.sentPoints = spellID, count and count > 0 and count or nil
end

-- The points a finishing move took that was cast now, nil when nobody knows
function ns.TakeFinisherPoints(combo, spellID, now)
    local points = combo.sentSpell == spellID and combo.sentPoints or nil
    if not points and combo.spentAt and now - combo.spentAt <= SPENT_WINDOW then
        points = combo.spent
    end
    combo.sentSpell, combo.sentPoints, combo.spent, combo.spentAt = nil, nil, nil, nil
    return points
end

--------------------------------------------------------------------------------
-- What the client tells
--------------------------------------------------------------------------------

local EVENTS = { "PLAYER_TARGET_CHANGED", "COMBO_TARGET_CHANGED" }
local UNIT_EVENTS = { "UNIT_SPELLCAST_SENT", "UNIT_POWER_UPDATE" }

local frame = CreateFrame("Frame")
local combo = ns.NewComboPoints()
local watched = nil -- the tracked entry with points, nil without one
local casts = {}    -- the last casts: { spellID, points, rank, seconds, at } each, for /fst debug

-- The points on the target, as Blizzard's TargetBoundComboPointBar.lua reads them; nil when the client hides them
local function ReadPoints()
    local ok, count = pcall(GetComboPoints, "player", "target")
    return ok and not IsSecret(count) and type(count) == "number" and count or nil
end

frame:SetScript("OnEvent", function(_, event, _, second, _, spellID)
    if event == "UNIT_SPELLCAST_SENT" then
        if not IsSecret(spellID) and ns.state.byID[spellID] == watched then
            ns.NoteFinisherSent(combo, spellID, ReadPoints())
        end
    elseif event ~= "UNIT_POWER_UPDATE" then
        -- another target has points of its own: the ones of the last target are not spent
        combo.count = nil
        ns.NoteComboPoints(combo, ReadPoints(), GetTime())
    elseif IsSecret(second) or second == "COMBO_POINTS" then
        ns.NoteComboPoints(combo, ReadPoints(), GetTime())
    end
end)

-- How long a cast of an entry with points lasts, nil when nobody knows
function ns.ReadCastSeconds(entry, spellID, now)
    local points = ns.TakeFinisherPoints(combo, spellID, now)
    local rank = ns.GetTalentRank(entry.points.talent)
    local seconds = ns.SecondsForPoints(entry.points, points, rank)
    casts[#casts + 1] = { spellID = spellID, points = points, rank = rank, seconds = seconds, at = now }
    if #casts > MAX_CASTS then
        table_remove(casts, 1)
    end
    return seconds
end

-- Follow the points and the talent while an entry that goes by them is tracked
function ns.WatchComboPoints()
    local before = watched
    watched = nil
    for _, entry in ipairs(ns.state.entries) do
        watched = watched or entry.points and entry
    end
    frame:UnregisterAllEvents()
    combo = ns.NewComboPoints()
    if before and before ~= watched then
        ns.WatchTalentRank(before.points.talent, false)
    end
    if watched then
        ns.WatchTalentRank(watched.points.talent, true)
        for _, event in ipairs(EVENTS) do
            frame:RegisterEvent(event)
        end
        for _, event in ipairs(UNIT_EVENTS) do
            frame:RegisterUnitEvent(event, "player")
        end
        ns.NoteComboPoints(combo, ReadPoints(), GetTime())
    end
end

-- What /fst debug says about them: { label, value } each, none while no entry goes by points
function ns.DescribeComboPoints()
    local list = {}
    if not watched then
        return list
    end
    local secrecy = "unknown"
    if C_Secrets and C_Secrets.GetPowerTypeSecrecy and Enum and Enum.PowerType then
        secrecy = ns.NameOfValue(Enum.SecrecyLevel, C_Secrets.GetPowerTypeSecrecy(Enum.PowerType.ComboPoints))
    end
    list[1] = { "Combo points:", string_format("%s now, secrecy %s, rank of the talent %s", tostring(ReadPoints() or "hidden"),
        secrecy, tostring(ns.GetTalentRank(watched.points.talent) or "unknown")) }
    local now = GetTime()
    for _, cast in ipairs(casts) do
        list[#list + 1] = { watched.name .. " cast:", string_format("%d, %.0f s ago, points %s, rank of the talent %s, %s",
            cast.spellID, now - cast.at, tostring(cast.points or "unknown"), tostring(cast.rank or "unknown"),
            cast.seconds and string_format("%.1f s", cast.seconds) or "no length, so only the buff tells") }
    end
    return list
end

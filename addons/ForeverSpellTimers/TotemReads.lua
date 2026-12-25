local _, ns = ...

-- The Shaman's totems, the game side (FRV-992): the client's answers and events, each checked for a secret value before
-- it is used, only while a totem bar or the reminder for a missing totem is on. What stands is decided in Totems.lua.

local CreateFrame = CreateFrame
local GetTime = GetTime
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local select = select
local string_format = string.format
local type = type

local IsSecret = ns.IsSecret

local EVENTS = { "PLAYER_TOTEM_UPDATE", "PLAYER_DEAD", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED",
    "ADDON_RESTRICTION_STATE_CHANGED" }
local ELEMENTS = { "Fire", "Earth", "Water", "Air" }

local frame = CreateFrame("Frame")
local totems = nil -- what is known of them (ns.NewTotems), nil while nobody asks

-- True for a plain number
local function IsNumber(value)
    return not IsSecret(value) and type(value) == "number"
end

-- What the client says stands in a slot, in the form ns.OnTotemRead takes; nil when it hides any of it or does not answer
local function ReadSlot(index)
    local ok, haveTotem, _, start, duration, _, _, spellID = pcall(GetTotemInfo, index)
    if not ok or IsSecret(haveTotem) or type(haveTotem) ~= "boolean" then
        return nil
    elseif not haveTotem then
        return { isUp = false }
    elseif not (IsNumber(start) and IsNumber(duration)) or IsSecret(spellID) then
        return nil
    end
    -- without a duration nothing stands, as in Blizzard's TotemButtonMixin:Update
    return { isUp = duration > 0, expires = start + duration, duration = duration,
        spellID = IsNumber(spellID) and spellID > 0 and spellID or nil }
end

-- Take over every slot the client shows
local function ReadAll()
    local now = GetTime()
    for index in ipairs(totems.slots) do
        local read = ReadSlot(index)
        if read then
            ns.OnTotemRead(totems, index, read, now)
        end
    end
end

-- Bring the bars and the reminder in step
local function Show()
    ns.SyncTotemBars(ns.state, totems, ns.GetDB().shortTotems, GetTime())
    ns.UpdateBars()
    ns.UpdateReminders()
end

-- Look once more when the window of a cast or an event is over: only then an empty slot is sure
local function LookAgain()
    C_Timer.After(ns.TOTEM_CAST_WINDOW + 0.1, function()
        if totems then
            ReadAll()
            Show()
        end
    end)
end

frame:SetScript("OnEvent", function(_, event, ...)
    local now = GetTime()
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        local spellID = select(3, ...)
        if IsSecret(spellID) or not ns.OnTotemCast(totems, spellID, now) then
            return
        end
        LookAgain()
    elseif event == "PLAYER_TOTEM_UPDATE" then
        local index = ...
        if IsSecret(index) or not totems.slots[index] then
            return
        end
        ns.OnTotemEvent(totems, index, ReadSlot(index), now)
        LookAgain()
    elseif event == "PLAYER_DEAD" then
        ns.ForgetTotems(totems, "death", now)
        LookAgain()
    else
        -- a loading screen, the end of a fight, or the client hides or shows totems from now on
        if event == "PLAYER_ENTERING_WORLD" then
            ns.ForgetTotems(totems, "loading", now)
        end
        ReadAll()
    end
    Show()
end)

-- Follow the totems while a bar of theirs is tracked or one of these reminders asks for them; called whenever either
-- changes, before the bars are drawn
function ns.WatchTotems(reminders)
    local isWanted = false
    for _, entry in ipairs(ns.state.entries) do
        isWanted = isWanted or entry.track == "totem"
    end
    for _, entry in ipairs(reminders) do
        isWanted = isWanted or entry.totems ~= nil
    end
    for spellID in pairs(ns.TOTEM_TALENTS) do
        ns.WatchTalentRank(spellID, isWanted)
    end
    if not isWanted then
        frame:UnregisterAllEvents()
        totems = nil
        return
    end
    if not totems then
        totems = ns.NewTotems(ns.state.durations)
        for _, event in ipairs(EVENTS) do
            frame:RegisterEvent(event)
        end
        frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        ReadAll()
    end
    ns.SyncTotemBars(ns.state, totems, ns.GetDB().shortTotems, GetTime())
end

-- What is known of the totems, for the reminder; nil while nobody follows them
function ns.GetTotems()
    return totems
end

--------------------------------------------------------------------------------
-- /fst debug reminders
--------------------------------------------------------------------------------

local SOURCES = { read = "read from the client", cast = "from your cast", ["end"] = "its time ran out",
    event = "the game told of a change and no cast explains it", recall = "Totemic Recall", call = "a Call placed some",
    rank = "from your cast, the rank of its talent is not known,",
    death = "you died", loading = "a loading screen" }
local EVENT_TEXTS = { read = "read", cast = "a cast explains it", gone = "no cast explains it", open = "waits for a cast" }

local function DescribeSlot(index, slot, now)
    local text = slot.status
    if slot.status == "totem" then
        text = string_format("%s %s, %.0f of %.0f s left", slot.spellID and ns.GetSpellName(slot.spellID) or "a totem",
            slot.spellID or "without a spell ID", slot.expires - now, slot.duration)
    end
    if slot.source then
        text = string_format("%s, %s %.0f s ago", text, SOURCES[slot.source], now - slot.at)
    end
    local isHidden = "unknown"
    if C_Secrets and C_Secrets.ShouldTotemSlotBeSecret then
        isHidden = ns.SayValue(C_Secrets.ShouldTotemSlotBeSecret(index))
    end
    return string_format("%s; hidden by the client: %s", text, isHidden)
end

-- What is followed in each slot and where that comes from, and the last events; { label, value } each, none while nobody
-- follows the totems
function ns.DescribeTotems()
    local list = {}
    if not totems then
        return list
    end
    local now = GetTime()
    ReadAll()
    ns.SettleTotems(totems, now)
    for index, slot in ipairs(totems.slots) do
        list[#list + 1] = { ELEMENTS[index] .. " totem:", DescribeSlot(index, slot, now) }
    end
    for spellID in pairs(ns.TOTEM_TALENTS) do
        list[#list + 1] = { (ns.GetSpellName(spellID) or "Talent " .. spellID) .. ":",
            "rank " .. (ns.GetTalentRank(spellID) or "unknown") }
    end
    for _, event in ipairs(totems.events) do
        list[#list + 1] = { "PLAYER_TOTEM_UPDATE:", string_format("%s, %.1f s ago, %s", ELEMENTS[event.slot], now - event.at,
            EVENT_TEXTS[event.how]) }
    end
    return list
end

local _, ns = ...

-- The reminders' game side: what the client tells about the player's buffs, casts and stance bar, and the lines under
-- the bars. What a reminder is stands in Reminders.lua, how it stands is decided in ReminderCore.lua, when the lines
-- show in Conditions.lua. Nothing runs every frame: an event or the time of the next change brings the lines in step.

local CreateFrame = CreateFrame
local GetTime = GetTime
local ipairs = ipairs
local math_max = math.max
local math_min = math.min
local pairs = pairs
local pcall = pcall
local print = print
local select = select
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort
local tostring = tostring
local type = type

local IsSecret = ns.IsSecret

local GAP = 4           -- between the bars and the first line
local LINE_GAP = 2      -- between two lines
-- The block's own height, whatever its lines take: its place is its center, which must not move with their number
local BLOCK_HEIGHT = 22
-- How long /fst test shows its sample lines
local TEST_SECONDS = 15

local block = CreateFrame("Frame", "ForeverSpellTimersReminders", UIParent)
block:SetFrameStrata("MEDIUM")
block:SetHeight(BLOCK_HEIGHT)
block:Hide()

-- Runs only while the time alone will change the lines
local clock = CreateFrame("Frame")
clock:Hide()
local changesAt = nil -- GetTime() of that change

local listener = CreateFrame("Frame")
local state = ns.NewReminderState()
local isReady = false      -- the player's class and settings are known
local classReminders = nil -- the registry's reminders of the player's class
local testEnds = 0
local lines = {}           -- [line id] = its frame: a line that stays keeps its effect, whatever comes or goes around it
local linesHeight = 0
local scanQueued = false
-- The last spell the player sent and whom it names: "self", "other" or nil when the client does not tell
local sentSpell, sentTarget = nil, nil
-- Filled again for each look at the reminders
local conditionState, facts = {}, {}

--------------------------------------------------------------------------------
-- What is on
--------------------------------------------------------------------------------

local function GetClass()
    return (select(2, UnitClass("player")))
end

-- The registry's reminders of the player's class
local function GetClassReminders()
    classReminders = classReminders or ns.RemindersOfClass(GetClass())
    return classReminders
end

-- True if a set of settings has a reminder on (nil: any, else this one)
local function IsOn(db, entry)
    return db.enabled and db.reminders.enabled and db.reminders.show[entry.key]
end

-- True if these settings give the player's class a reminder
function ns.AreRemindersOn(db)
    for _, entry in ipairs(GetClassReminders()) do
        if IsOn(db, entry) then
            return true
        end
    end
    return false
end

-- True while the reminders are on and move with the bars
function ns.AreRemindersWithBars()
    local db = ns.GetDB()
    return db.reminders.withBars and ns.AreRemindersOn(db)
end

-- True if a reminder that is on reads the tracking of an entry of Spells.lua, which then runs without its bar too
function ns.IsTrackedByReminder(key)
    local db = ns.GetDB()
    for _, entry in ipairs(GetClassReminders()) do
        if entry.tracks == key and IsOn(db, entry) then
            return true
        end
    end
    return false
end

-- What the reminders' card says to a class without one, nil for the others
function ns.GetReminderProblem()
    if #GetClassReminders() > 0 then
        return nil
    end
    return string_format("There are no reminders for a %s yet, only for: %s.", (UnitClass("player")),
        ns.ListTrackedClasses(ns.REMINDERS, LOCALIZED_CLASS_NAMES_MALE))
end

--------------------------------------------------------------------------------
-- The lines
--------------------------------------------------------------------------------

local function GetLine(id)
    local line = lines[id]
    if not line then
        line = CreateFrame("Frame", nil, block)
        line.styled = ns.CreateStyledText(line)
        line:Hide()
        lines[id] = line
    end
    return line
end

-- Show one line at y under the block's top; its effect starts only with a new line or another look. Returns its height
local function ShowLine(info, y)
    local reminders = ns.GetDB().reminders
    local style = reminders[info.kind]
    local line = GetLine(info.id)
    local iconSize = reminders.showIcon and ns.ReminderIconSize(style.size) or nil
    local height = (iconSize or style.size) + 4
    local text = ns.DescribeReminder(info, ns.GetSpellName)
    if line.kind ~= info.kind then
        line.styled:Show(text, style, iconSize and { texture = ns.GetSpellIcon(info.spellID), size = iconSize } or nil)
    else
        if line.words ~= text then
            line.styled:SetText(text)
        end
        if line.spellID ~= info.spellID then
            line.styled.icon:SetTexture(ns.GetSpellIcon(info.spellID))
        end
    end
    if line.kind ~= info.kind or line.words ~= text then
        -- as wide as the icon and the text, so the two stand in the middle under the bars
        line:SetSize((iconSize and iconSize + 8 or 0) + 4 + line.styled.line:GetStringWidth(), height)
    end
    line.kind, line.words, line.spellID, line.isListed = info.kind, text, info.spellID, true
    if line.y ~= y then
        line.y = y
        line:ClearAllPoints()
        line:SetPoint("TOP", block, "TOP", 0, -y)
    end
    line:Show()
    return height
end

-- Show these lines and no others
local function ShowLines(list)
    for _, line in pairs(lines) do
        line.isListed = false
    end
    local y = 0
    for _, info in ipairs(list) do
        y = y + ShowLine(info, y) + LINE_GAP
    end
    linesHeight = math_max(0, y - LINE_GAP)
    for _, line in pairs(lines) do
        if line.kind and not line.isListed then
            line.kind = nil
            line.styled:Stop()
            line:Hide()
        end
    end
    block:SetShown(#list > 0)
end

-- The room the lines take under the bars, 0 while there are none or they stand elsewhere
function ns.GetRemindersHeight()
    return block:IsShown() and ns.GetDB().reminders.withBars and linesHeight + GAP or 0
end

-- The block apart from the bars, dragged in Edit Mode
local mover = ns.CreateMover(block, "ForeverSpellTimersRemindersOverlay", "Reminders", function(x, y)
    local place = ns.GetAccountDB().reminders
    place.x = x or place.x
    place.y = y or place.y
    ns.LayoutReminders()
end)

-- What the checks go by now
local function ReadFacts(now)
    local db = ns.GetDB()
    ns.GetConditionState(conditionState)
    facts.now = now
    facts.warnBefore = db.reminders.warnBefore
    facts.options = db.reminders.options
    facts.spec = ns.GetSpec()
    facts.inCombat = conditionState.inCombat
    facts.combatStartedAt = conditionState.combatStartedAt
    facts.isGrouped = conditionState.groupSeconds ~= nil
    facts.hasEnemy = conditionState.hasEnemy
    facts.seal, facts.sealEnds = ns.GetStatus(ns.state, ns.SEALS_KEY, now)
    facts.hasSealHelper = ns.IsSealHelperAvailable()
end

-- Bring the lines in step with what is known now
function ns.UpdateReminders()
    if not isReady then
        return
    end
    local db, now = ns.GetDB(), GetTime()
    local list = {}
    changesAt = nil
    if #state.entries > 0 then
        ReadFacts(now)
        local asked
        asked, changesAt = ns.ListReminderLines(state, facts)
        if ns.FindCondition(db.reminders.conditions, conditionState) then
            list = asked
        end
        if now < testEnds then
            changesAt = math_min(changesAt or testEnds, testEnds)
        end
        if now < testEnds or ns.IsEditModeShown() then
            list = ns.AddSampleLines(list, GetClass())
        end
    end
    ShowLines(list)
    mover:SetRoom(0, math_max(0, linesHeight - BLOCK_HEIGHT))
    clock:SetShown(changesAt ~= nil)
end

clock:SetScript("OnUpdate", function()
    if GetTime() >= changesAt then
        ns.UpdateReminders()
    end
end)

-- Show the lines again in their look, their effects from the start
local function Restyle()
    for _, line in pairs(lines) do
        line.kind = nil
        line.styled:Stop()
        line:Hide()
    end
    ns.UpdateReminders()
end
ns.RestyleReminders = Restyle

-- Follow the bars' width and stand under them, or at a place of its own; the bars' frame keeps its place while it is
-- hidden, so the block stays under it
function ns.LayoutReminders()
    local db = ns.GetDB()
    block:SetWidth(db.width)
    block:ClearAllPoints()
    if db.reminders.withBars then
        block:SetPoint("TOP", ns.container, "BOTTOM", 0, -GAP)
    else
        local place = ns.GetAccountDB().reminders
        if not place.x then
            -- never moved: it stays where it was with the bars
            local bars = ns.GetAccountDB()
            place.x = bars.x
            place.y = ns.NormalizePosition(bars.y - (ns.barsHeight + BLOCK_HEIGHT) / 2 - GAP) or bars.y
        end
        block:SetPoint("CENTER", UIParent, "CENTER", place.x, place.y)
    end
    Restyle()
end

-- In Edit Mode the block has an overlay of its own while it does not move with the bars
function ns.RefreshReminderMover()
    local db = ns.GetDB()
    ns.UpdateReminders()
    mover:SetShown(ns.IsEditModeShown() and not db.reminders.withBars and ns.AreRemindersOn(db))
end

-- Put the block that stands apart back under the bars; it still moves on its own
function ns.ResetRemindersPosition()
    local place = ns.GetAccountDB().reminders
    place.x, place.y = nil, nil
    ns.LayoutReminders()
    print(ns.FormatMessage(ns.ADDON_PREFIX, "Reminders position reset."))
end

-- Show a sample line of every kind for a while (/fst test); returns false without a reminder that is on
function ns.StartReminderTest()
    if #state.entries == 0 then
        return false
    end
    testEnds = GetTime() + TEST_SECONDS
    ns.UpdateReminders()
    return true
end

--------------------------------------------------------------------------------
-- What the client tells
--------------------------------------------------------------------------------

-- When a buff ends, nil for one that never does
local function GetEnd(expires, duration)
    return duration > 0 and expires > 0 and expires or nil
end

-- True if the client says that it does not hide a spell's buff now
local function IsBuffReadable(spellID)
    if not (C_Secrets and C_Secrets.ShouldSpellAuraBeSecret and C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then
        return false
    end
    local isHidden = C_Secrets.ShouldSpellAuraBeSecret(spellID)
    return not IsSecret(isHidden) and isHidden == false
end

-- True if the client says that it hides buffs now: then not even an empty list says that none is there
local function AreBuffsHidden()
    if not (C_Secrets and C_Secrets.ShouldAurasBeSecret) then
        return false
    end
    local isHidden = C_Secrets.ShouldAurasBeSecret()
    return IsSecret(isHidden) or isHidden == true
end

-- Add the buffs of the followed spells that the client shows although it hides others
local function ReadBuffsBySpell(list)
    for spellID in pairs(state.byID) do
        if IsBuffReadable(spellID) then
            local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
            local isThere = IsSecret(aura) or type(aura) ~= "nil"
            local _, expires, duration, isOwn = ns.ReadAuraData(ok and isThere and aura or nil)
            if expires then
                list.auras[#list.auras + 1] = { spellID = spellID, expires = GetEnd(expires, duration), isOwn = isOwn }
            end
            -- somebody else's buff can stand before the player's own of the same spell
            list.readable[spellID] = ok and (not isThere or expires ~= nil and isOwn == true) or nil
        end
    end
end

-- The player's buffs in the form ns.OnReminderBuffs reads
local function ReadBuffs()
    local ids = ns.ReadAuraIDs("HELPFUL")
    local list = { auras = {}, isComplete = ids ~= nil and not AreBuffsHidden(), readable = {} }
    for _, id in ipairs(ids or {}) do
        local spellID, expires, duration, isOwn = ns.ReadAura(id)
        if not spellID then
            list.isComplete = false
        elseif state.byID[spellID] then
            list.auras[#list.auras + 1] = { spellID = spellID, expires = GetEnd(expires, duration), isOwn = isOwn }
        end
    end
    if not list.isComplete then
        ReadBuffsBySpell(list)
    end
    return list, ids
end

-- The stance bar's forms in the form ns.OnStanceBar reads
local function ReadForms()
    local forms = {}
    local count = GetNumShapeshiftForms()
    if IsSecret(count) or type(count) ~= "number" then
        return forms
    end
    for index = 1, count do
        local _, isActive, _, spellID = GetShapeshiftFormInfo(index)
        local form = {}
        if not IsSecret(isActive) then
            form.isActive = isActive and true or false
        end
        if not IsSecret(spellID) and type(spellID) == "number" then
            form.spellID = spellID
        end
        forms[index] = form
    end
    return forms
end

-- Read everything the client shows now and bring the lines in step
local function Scan()
    if #state.entries == 0 then
        return
    end
    local now = GetTime()
    ns.OnReminderBuffs(state, ReadBuffs(), now)
    ns.OnStanceBar(state, ReadForms(), now)
    ns.UpdateReminders()
end

-- Scan once on the next frame, however many events ask for it
local function QueueScan()
    if scanQueued then
        return
    end
    scanQueued = true
    C_Timer.After(0, function()
        scanQueued = false
        Scan()
    end)
end

-- Whom a sent spell names: the player by first name or full name (Camelot's UnitName gives the surname second), somebody
-- else, or nil when the client hides it or names nobody
local function ReadSpellTarget(target)
    local name, surname = UnitName("player")
    if IsSecret(target) or IsSecret(name) or IsSecret(surname) or type(target) ~= "string" or target == ""
        or type(name) ~= "string" then
        return nil
    end
    local isSelf = target == name or type(surname) == "string" and target == name .. " " .. surname
    return isSelf and "self" or "other"
end

-- Which reminders count: the character has to know a spell of one. Returns whether one that counted does not any more
local function ReadLearned()
    local wasLearned, isLess = state.learned, false
    state.learned = {}
    for _, entry in ipairs(state.entries) do
        for _, spell in ipairs(entry.spells) do
            for _, spellID in ipairs(spell.ids) do
                if not state.learned[entry] and ns.IsKnown(spellID) then
                    state.learned[entry] = spellID
                end
            end
        end
        isLess = isLess or wasLearned[entry] ~= nil and state.learned[entry] == nil
    end
    return isLess
end

local function CheckLearned()
    local isLess = ReadLearned()
    ns.UpdateReminders()
    if isLess then
        -- the client can deny a known spell for a moment (docs/forever-api-notes.md)
        C_Timer.After(ns.SPELLS_AGAIN, function()
            ReadLearned()
            ns.UpdateReminders()
        end)
    end
end

local EVENTS = { "PLAYER_ENTERING_WORLD", "ADDON_RESTRICTION_STATE_CHANGED", "UPDATE_SHAPESHIFT_FORM",
    "UPDATE_SHAPESHIFT_FORMS", "PLAYER_DEAD", "SPELLS_CHANGED" }
local UNIT_EVENTS = { "UNIT_AURA", "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED" }

listener:SetScript("OnEvent", function(_, event, ...)
    if event == "UNIT_SPELLCAST_SENT" then
        local _, target, _, spellID = ...
        sentSpell, sentTarget = nil, nil
        if not IsSecret(spellID) and state.byID[spellID] then
            sentSpell, sentTarget = spellID, ReadSpellTarget(target)
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local spellID = select(3, ...)
        if IsSecret(spellID) then
            return
        end
        if ns.OnReminderCast(state, spellID, sentSpell == spellID and sentTarget or nil, GetTime()) then
            ns.UpdateReminders()
            -- by then the buff of the cast must be there, for a client that shows it
            C_Timer.After(ns.AURA_AFTER_CAST + 0.1, Scan)
        end
    elseif event == "PLAYER_DEAD" then
        ns.OnReminderDeath(state, GetTime())
        ns.UpdateReminders()
    elseif event == "SPELLS_CHANGED" then
        CheckLearned()
    else
        -- the buffs (a payload can be secret and is not read) or the stance bar changed, or the client hides or shows
        -- buffs from now on
        QueueScan()
    end
end)

-- When the lines show is for their own conditions to say
local conditionConsumer = {
    GetSettings = function() return ns.GetDB().reminders.conditions end,
    OnChange = function() ns.UpdateReminders() end
}

-- Follow the settings: the reminders of the player's class that are on, or nothing
function ns.RefreshReminders()
    local db = ns.GetDB()
    local entries = {}
    for _, entry in ipairs(GetClassReminders()) do
        if IsOn(db, entry) then
            entries[#entries + 1] = entry
        end
    end
    ns.SetReminders(state, entries, db.reminders.options)
    ReadLearned()
    listener:UnregisterAllEvents()
    if #entries > 0 then
        for _, event in ipairs(EVENTS) do
            listener:RegisterEvent(event)
        end
        for _, event in ipairs(UNIT_EVENTS) do
            listener:RegisterUnitEvent(event, "player")
        end
        QueueScan()
    end
    ns.WatchConditions(conditionConsumer, #entries > 0)
    ns.WatchSpec(#entries > 0 and GetClass() or nil)
    isReady = true
    Restyle()
end

--------------------------------------------------------------------------------
-- /fst debug reminders
--------------------------------------------------------------------------------

local SOURCES = { read = "read from the buffs", bar = "the stance bar", cast = "remembered from a cast",
    death = "gone with your death", ["end"] = "its time ran out" }

local function Print(label, value)
    print(ns.FormatMessage(ns.ADDON_PREFIX, label, value))
end

-- A value as text; a secret one is only called so
local function Say(value)
    return IsSecret(value) and "secret" or tostring(value)
end

-- The name of an enum's value: "ContextuallySecret"
local function NameOf(enum, value)
    if not IsSecret(value) then
        for name, number in pairs(enum or {}) do
            if number == value then
                return name
            end
        end
    end
    return Say(value)
end

-- How a reminder stands and where that comes from
local function DescribeState(entry, now)
    if not state.learned[entry] then
        return "off, you know none of its spells"
    end
    local status, ends, source, spellID
    if entry.tracks then
        status, ends = ns.GetStatus(ns.state, entry.tracks, now)
        source = "the seal tracking"
    else
        local group = ns.GetReminderBuff(state, entry, now)
        status, ends, spellID = group.status, group.expires, group.status == "present" and group.spellID
        source = group.source and string_format("%s %.0f s ago", SOURCES[group.source], now - group.at)
    end
    if status == "unknown" then
        return "unknown, the client has not shown it yet"
    end
    return string_format("%s%s, %s%s", status, spellID and string_format(" (%s %d)", ns.GetSpellName(spellID) or "?", spellID) or "",
        source, ends and string_format(", ends in %.0f s", ends - now) or "")
end

-- What C_Secrets says about the buffs of the spells in a group
local function PrintSecrecy(entry, group)
    if not (C_Secrets and C_Secrets.GetSpellAuraSecrecy) then
        return
    end
    local parts = {}
    for spellID in pairs(group.spells) do
        parts[#parts + 1] = string_format("%d %s", spellID, NameOf(Enum and Enum.SecrecyLevel, C_Secrets.GetSpellAuraSecrecy(spellID)))
    end
    table_sort(parts)
    Print(entry.name .. ", secrecy of its buffs:", table_concat(parts, ", "))
end

-- The restrictions that are active now
local function DescribeRestrictions()
    if not (C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive and Enum and Enum.AddOnRestrictionType) then
        return "unknown"
    end
    local names = {}
    for name, value in pairs(Enum.AddOnRestrictionType) do
        local isActive = C_RestrictedActions.IsAddOnRestrictionActive(value)
        if IsSecret(isActive) or isActive then
            names[#names + 1] = name .. (IsSecret(isActive) and " (secret)" or "")
        end
    end
    table_sort(names)
    return #names > 0 and table_concat(names, ", ") or "none"
end

-- The stance bar's forms: "1: Devotion Aura 465 active"
local function DescribeForms()
    local count = GetNumShapeshiftForms()
    if IsSecret(count) or type(count) ~= "number" then
        return "hidden"
    end
    local parts = {}
    for index = 1, count do
        local _, isActive, _, spellID = GetShapeshiftFormInfo(index)
        local isPlain = not IsSecret(spellID) and type(spellID) == "number"
        parts[index] = string_format("%d: %s%s, active %s", index, isPlain and (ns.GetSpellName(spellID) or "?") .. " " or "",
            Say(spellID), Say(isActive))
    end
    return count > 0 and table_concat(parts, "; ") or "no forms"
end

-- Print how every reminder stands and what the client lets the AddOn read right now
function ns.PrintReminderDebug()
    local db = ns.GetDB()
    if #state.entries == 0 then
        Print(ns.GetReminderProblem() or "No reminder is on.")
        return
    end
    Scan()
    local now = GetTime()
    ns.GetConditionState(conditionState)
    Print("Reminders:", ns.DescribeCondition(db.reminders.conditions, conditionState))
    Print("Talent trees:", ns.DescribeSpec())
    local printed = {} -- reminders can share their spells
    for _, entry in ipairs(state.entries) do
        Print(entry.name .. ":", DescribeState(entry, now))
        local group = state.groups[entry]
        if group and group.status == "present" and not printed[entry.spells] then
            printed[entry.spells] = true
            PrintSecrecy(entry, group)
        end
    end
    local list, ids = ReadBuffs()
    Print("Your buffs:", not ids and "the client hides the list"
        or string_format("%d listed, %s", #ids, list.isComplete and "all readable" or "not all readable"))
    Print("Active restrictions:", DescribeRestrictions())
    Print("Stance bar:", DescribeForms())
end

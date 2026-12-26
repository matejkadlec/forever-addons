local _, ns = ...

-- The seal meter (FRV-848): follows a fight's swings with the Unsealed Wrath helper's own count, takes the damage per
-- spell from the client's damage meter once the fight is over, and prints what the log says (/fst seals). The log and
-- its sums are in SealLog.lua. For the helper's dynamic mode it says which seal the log measured as the stronger one
-- (FRV-843). Nothing here changes a setting of the client or resets its damage meter.

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local print = print
local select = select
local string_format = string.format
local string_lower = string.lower
local table_concat = table.concat
local table_remove = table.remove
local time = time
local type = type
local CreateFrame = CreateFrame
local GetTime = GetTime

local IsSecret = ns.IsSecret

local MAIN_HAND_SLOT = INVSLOT_MAINHAND or 16
local HOLY_SCHOOL = 2 -- schoolMask of UNIT_COMBAT
local DAMAGE_DONE = Enum and Enum.DamageMeterType and Enum.DamageMeterType.DamageDone or 0
-- A swing or cast this long before the client says that a fight began opened it, in seconds
local OPENING_WINDOW = 1
-- What belongs to the last swing can be told after the fight's end, and the damage meter can close its session late
local SETTLE_DELAY = 1
-- The damage meter's updates come in bursts: one read for all of them
local UPDATE_DELAY = 0.2

local STILL_SECRET = "the damage was still secret"

local meter = CreateFrame("Frame")
local isOn = false

-- The fight that runs, or what may turn out to be the opening of the next one (its fields: ns.TallyFight)
local current = nil
local inFight = false
-- The fight that ended last and its record: both still take what is told late, until the next fight begins
local lastFight, lastRecord = nil, nil
-- The newest swing, and what was told on a frame before its swing was: { at, count }, and when
local lastSwing, earlyHoly, earlyCast, earlyKill = nil, nil, nil, nil
-- [spell ID] = true for a cast the player sent: the client tells procs as casts too, but never as sent
local sentSpells = {}

--------------------------------------------------------------------------------
-- The log
--------------------------------------------------------------------------------

-- The log in use, nil until it is asked for
local meterLog = nil

-- The checked log; it is only created on a character that uses the meter. One that a newer version saved stays as it
-- is, and the meter keeps the fights of this session in a log of its own that is not saved
local function GetLog()
    if not meterLog then
        if ns.IsNewerSealLog(ForeverSpellTimersSealLog) then
            meterLog = ns.NewSealLog()
        else
            meterLog = ns.CleanSealLog(ForeverSpellTimersSealLog)
            ForeverSpellTimersSealLog = meterLog
        end
    end
    return meterLog
end

local function HasLog()
    return type(ForeverSpellTimersSealLog) == "table"
end

-- What the log said last about a weapon in the dynamic mode: weapon, and seal, nil while it is not measured. Asked
-- with every change of the spells, so the averages are only made again for another weapon or a log that changed
local measured = {}

-- The log changed: the helper picks its seals again
local function OnLogChanged()
    measured.weapon, measured.seal = nil, nil
    ns.RefreshSealPair()
end

-- The damage meter's session IDs may start over from here
local function ForgetSessions()
    if HasLog() then
        GetLog().since = time()
    end
end

--------------------------------------------------------------------------------
-- The damage meter, after a fight
--------------------------------------------------------------------------------

-- True for a table whose fields the client shows
local function IsReadableTable(value)
    return not IsSecret(value) and type(value) == "table" and not (issecrettable and issecrettable(value))
end

-- A number that may be read, else nil
local function Plain(value)
    return not IsSecret(value) and type(value) == "number" and value or nil
end

-- The table a call of the damage meter gives, nil when it is refused or secret
local function AskTable(read, ...)
    local ok, value = pcall(read, ...)
    return ok and IsReadableTable(value) and value or nil
end

local function IsMeterAvailable()
    if not C_DamageMeter then
        return false
    end
    local ok, isAvailable = pcall(C_DamageMeter.IsDamageMeterAvailable)
    return ok and not IsSecret(isAvailable) and isAvailable == true
end

-- The damage meter's newest session, or the one with this ID: its ID and its length in seconds; nil and why not
local function FindSession(sessionID)
    local sessions = AskTable(C_DamageMeter.GetAvailableCombatSessions)
    if not sessions then
        return nil, "the damage meter hides its sessions"
    end
    local found, duration = nil, nil
    for _, session in ipairs(sessions) do
        local id = IsReadableTable(session) and Plain(session.sessionID)
        if id and (not found or id > found) and (not sessionID or id == sessionID) then
            found, duration = id, Plain(session.durationSeconds)
        end
    end
    if not found then
        return nil, "the damage meter has no session of the fight"
    end
    if not duration then
        -- the list may leave it out (its field can be nil), the session itself tells it too
        local session = AskTable(C_DamageMeter.GetCombatSessionFromID, found, DAMAGE_DONE)
        duration = session and Plain(session.durationSeconds)
    end
    return found, duration
end

-- The player's damage per spell in a session: [spell ID] = total, nil while a value of it is secret
local function ReadDamage(sessionID)
    local guid = UnitGUID("player")
    if IsSecret(guid) then
        return nil
    end
    local source = AskTable(C_DamageMeter.GetCombatSessionSourceFromID, sessionID, DAMAGE_DONE, guid)
    if not source or not IsReadableTable(source.combatSpells) then
        return nil
    end
    local damage = {}
    for _, spell in ipairs(source.combatSpells) do
        if not IsReadableTable(spell) then
            return nil
        end
        local spellID, total = Plain(spell.spellID), Plain(spell.totalAmount)
        if not spellID or not total then
            return nil
        end
        damage[spellID] = (damage[spellID] or 0) + total
    end
    return damage
end

-- Take the totals of the last fight into its record; returns why there are none
local function TakeTotals(record)
    if lastFight.isWeaponChanged then
        return "the weapon changed in the fight"
    elseif not IsMeterAvailable() then
        return "the damage meter is not available"
    end
    -- once a session as long as the fight is found, a newer one is something else's
    local isFound = record.damage ~= nil and ns.IsSameLength(record)
    local sessionID, duration = FindSession(isFound and record.session or nil)
    if not sessionID then
        return duration
    elseif ns.IsSessionTaken(GetLog(), record, sessionID) then
        return "the damage meter's newest session belongs to an earlier fight"
    end
    local damage = ReadDamage(sessionID)
    if not damage then
        return STILL_SECRET
    end
    record.session, record.sessionDur, record.damage = sessionID, duration, damage
    return nil
end

-- True if two tables of totals hold the same ones
local function IsSameDamage(a, b)
    for spellID, total in pairs(a) do
        if b[spellID] ~= total then
            return false
        end
    end
    for spellID in pairs(b) do
        if a[spellID] == nil then
            return false
        end
    end
    return true
end

-- Read the last fight's totals; a read that fails leaves an earlier good one. Returns whether that changed what the
-- averages take from the fight: the totals, or whether their session is as long as it
local function ReadTotals()
    local before, wasSameLength = lastRecord.damage, ns.IsSameLength(lastRecord)
    local problem = TakeTotals(lastRecord)
    local damage = lastRecord.damage
    lastRecord.noDamage = not damage and problem or nil
    return wasSameLength ~= ns.IsSameLength(lastRecord)
        or damage ~= before and not (before and IsSameDamage(before, damage))
end

--------------------------------------------------------------------------------
-- The fight
--------------------------------------------------------------------------------

local function GetWeapon()
    return Plain(GetInventoryItemID("player", MAIN_HAND_SLOT))
end

-- A seal's name in the client's language
local function SealName(key)
    local seal = ns.CYCLE_SEALS[key]
    return seal and (ns.GetSpellName(seal.spellIDs[1]) or seal.name) or "another seal"
end

-- The seal the log chooses for a weapon, nil while it never could tell. A new choice is saved, so the lead it takes to leave
-- it also counts after a /reload, and told in the chat with its numbers
local function ChooseSeal(weapon)
    local log = GetLog()
    local averages = ns.SealAverages(log.fights, weapon, ns.GetSpellName)
    local choices = log.choices or {}
    local seal = ns.PickMeasuredSeal(averages, choices[weapon])
    if seal and seal ~= choices[weapon] then
        choices[weapon], log.choices = seal, choices
        local function Describe(key)
            local numbers = averages.seals[key]
            return string_format("%s (%.1f damage per chance, %d chances)", SealName(key), numbers.perChance, numbers.chances)
        end
        print(ns.FormatMessage(ns.ADDON_PREFIX, "Dynamic seal switching with this weapon:", string_format(
            "stack %s, release with %s", Describe(seal), Describe(seal == "command" and "righteousness" or "command"))))
    end
    return seal
end

-- The seal that the helper's dynamic mode stacks with the weapon in hand: a key of CYCLE_SEALS, nil until both were
-- measured or while "Seal meter" is off
function ns.GetMeasuredSeal()
    local weapon = GetWeapon()
    if not weapon or not HasLog() or not ns.GetDB().wrathHelper.meter then
        return nil
    end
    if measured.weapon ~= weapon then
        measured.weapon, measured.seal = weapon, ChooseSeal(weapon)
    end
    return measured.seal
end

local function NewFight()
    return { swings = {}, casts = {} }
end

-- Forget what happened too long ago to be the opening of a fight that begins now
local function DropOld(list, now)
    while list[1] and now - list[1].at > OPENING_WINDOW do
        table_remove(list, 1)
    end
end

-- Add a swing or cast to the fight that runs, or to the possible opening of the next one
local function Add(list, entry)
    if not inFight then
        DropOld(list, entry.at)
    end
    list[#list + 1] = entry
end

-- The main hand swung (told by SealHelper.lua): swing as the cycle keeps it, with isExtra for an extra attack right after
-- another swing, which the cycle does not follow; stacks: the copies before it
function ns.MeterSwing(swing, stacks)
    if not isOn then
        return
    end
    local now = GetTime()
    swing.stacks = stacks
    swing.holy = earlyHoly and earlyHoly.at == now and earlyHoly.count or 0
    swing.hasCast = earlyCast == now
    swing.isKill = earlyKill == now
    earlyHoly = nil
    lastSwing = swing
    Add(current.swings, swing)
    if inFight and GetWeapon() ~= current.weapon then
        current.isWeaponChanged = true
    end
end

-- True while something told now can belong to the newest swing
local function IsInSwingWindow(now)
    return lastSwing ~= nil and now - lastSwing.at <= ns.SWING_WINDOW
end

-- The target took a hit of Holy damage
local function OnHolyHit()
    local now = GetTime()
    if IsInSwingWindow(now) then
        lastSwing.holy = lastSwing.holy + 1
    elseif earlyHoly and earlyHoly.at == now then
        earlyHoly.count = earlyHoly.count + 1
    else
        earlyHoly = { at = now, count = 1 }
    end
end

-- The target died: by the newest swing if that was just now
local function OnTargetDied()
    local now = GetTime()
    if IsInSwingWindow(now) then
        lastSwing.isKill = true
    else
        earlyKill = now
    end
end

-- The client told a spell of the player's as cast
local function OnCast(spellID)
    local now = GetTime()
    local isKnown = Plain(spellID) ~= nil
    if isKnown then
        Add(current.casts, { at = now, spellID = spellID })
    end
    -- a hidden one cannot be told apart from a proc: better not to trust the Holy hits around it
    if not isKnown or sentSpells[spellID] then
        earlyCast = now
        if IsInSwingWindow(now) then
            lastSwing.hasCast = true
        end
    end
    if isKnown then
        sentSpells[spellID] = nil
    end
end

local function StartFight()
    if inFight then
        return
    end
    if lastRecord and lastRecord.noDamage == STILL_SECRET then
        lastRecord.noDamage = "the next fight began before the damage could be read"
    end
    lastFight, lastRecord = nil, nil
    inFight = true
    local now = GetTime()
    current.startAt = now
    for _, list in ipairs({ current.swings, current.casts }) do
        DropOld(list, now)
        if list[1] and list[1].at < current.startAt then
            current.startAt = list[1].at
        end
    end
    current.at = time()
    current.level = Plain(UnitLevel("player"))
    current.weapon, current.speed = GetWeapon(), ns.GetSealWeaponSpeed()
    current.group = IsInGroup() == true
end

-- Write the last fight down as it is known now
local function Settle()
    lastFight.left = ns.GetSealStacks()
    ns.TallyFight(lastFight, lastRecord)
    ReadTotals()
end

local function EndFight()
    if not inFight then
        return
    end
    local fight = current
    current, inFight = NewFight(), false
    fight.endAt = GetTime()
    fight.group = fight.group or IsInGroup() == true
    lastFight, lastRecord = fight, {}
    Settle()
    ns.AddFight(GetLog(), lastRecord)
    C_Timer.After(SETTLE_DELAY, function()
        -- a next fight that runs already ends with a look of its own
        if lastFight == fight then
            Settle()
            OnLogChanged()
        end
    end)
end

local isUpdateQueued = false

-- The damage meter changed: read the last fight's totals again, unless the next one runs by then
local function QueueTotals()
    if isUpdateQueued or not lastFight then
        return
    end
    isUpdateQueued = true
    C_Timer.After(UPDATE_DELAY, function()
        isUpdateQueued = false
        if lastFight and ReadTotals() then
            OnLogChanged()
        end
    end)
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local EVENTS = { "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_DIED", "GROUP_ROSTER_UPDATE",
    "DAMAGE_METER_COMBAT_SESSION_UPDATED", "DAMAGE_METER_CURRENT_SESSION_UPDATED" }
local UNIT_EVENTS = { UNIT_COMBAT = "target", UNIT_SPELLCAST_SENT = "player", UNIT_SPELLCAST_SUCCEEDED = "player" }

-- Follow the helper and the setting; a fight that runs when the meter goes on or off is not recorded
function ns.RefreshSealMeter()
    local isWanted = ns.IsSealHelperAvailable() and ns.GetDB().wrathHelper.meter or false
    if isWanted == isOn then
        return
    end
    isOn = isWanted
    current, inFight, lastFight, lastRecord = NewFight(), false, nil, nil
    lastSwing, earlyHoly, earlyCast, earlyKill, sentSpells = nil, nil, nil, nil, {}
    for _, event in ipairs(EVENTS) do
        if isOn then
            meter:RegisterEvent(event)
        else
            meter:UnregisterEvent(event)
        end
    end
    for event, unit in pairs(UNIT_EVENTS) do
        if isOn then
            meter:RegisterUnitEvent(event, unit)
        else
            meter:UnregisterEvent(event)
        end
    end
end

-- Also while the meter is off: a log that is there has to know
meter:RegisterEvent("PLAYER_ENTERING_WORLD")
meter:RegisterEvent("DAMAGE_METER_RESET")

meter:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_ENTERING_WORLD" then
        local isInitialLogin = ...
        if isInitialLogin == true then
            ForgetSessions()
        end
    elseif event == "DAMAGE_METER_RESET" then
        ForgetSessions()
    elseif not isOn then
        return
    elseif event == "UNIT_COMBAT" then
        -- the amount is always secret and is not read
        local _, outcome, _, _, school = ...
        if not IsSecret(outcome) and not IsSecret(school) and outcome == "WOUND" and school == HOLY_SCHOOL then
            OnHolyHit()
        end
    elseif event == "UNIT_SPELLCAST_SENT" then
        local spellID = Plain((select(4, ...)))
        if spellID then
            sentSpells[spellID] = true
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        OnCast((select(3, ...)))
    elseif event == "PLAYER_TARGET_DIED" then
        OnTargetDied()
    elseif event == "PLAYER_REGEN_DISABLED" then
        StartFight()
    elseif event == "PLAYER_REGEN_ENABLED" then
        EndFight()
    elseif event == "GROUP_ROSTER_UPDATE" then
        if inFight and IsInGroup() then
            current.group = true
        end
    else
        QueueTotals()
    end
end)

--------------------------------------------------------------------------------
-- /fst seals
--------------------------------------------------------------------------------

local function Print(label, value)
    print(ns.FormatMessage(ns.ADDON_PREFIX, label, value))
end

-- "1 fight", "2 fights"
local function Count(number, one, many)
    return string_format("%d %s", number, number == 1 and one or many)
end

-- "12 fights, 148 landed swings; left out: 2 in a group, 1 without damage totals"
local function DescribeFights(averages)
    local text = string_format("%s, %s", Count(averages.fights, "fight", "fights"),
        Count(averages.landed, "landed swing", "landed swings"))
    local parts = {}
    for _, reason in ipairs({ { "group", "in a group" }, { "noTotals", "without damage totals" },
        { "length", "with a damage meter session of another length" } }) do
        local count = averages.leftOut[reason[1]]
        if count > 0 then
            parts[#parts + 1] = count .. " " .. reason[2]
        end
    end
    return #parts > 0 and text .. "; left out: " .. table_concat(parts, ", ") or text
end

-- Both orders of the two seals with the stacks that the helper counts to, and by how much the better one leads (with 1
-- stack none does)
local function PrintCycles(averages)
    local values, count = {}, ns.SwitchAt(ns.GetDB().wrathHelper)
    for _, order in ipairs({ { "righteousness", "command" }, { "command", "righteousness" } }) do
        local value = ns.CycleValue(averages, order[1], order[2], count)
        values[order[1]] = value
        Print(string_format("%dx %s, then %s:", count, SealName(order[1]), SealName(order[2])), value
            and string_format("%.1f seal damage per swing", value)
            or string_format("not enough data (%d chances of each seal needed)", ns.MIN_SEAL_CHANCES))
    end
    local better, worse = "righteousness", "command"
    if (values.command or 0) > (values.righteousness or 0) then
        better, worse = worse, better
    end
    if values[worse] and values[worse] > 0 and values[better] > values[worse] then
        Print("Better to stack:", string_format("%s, by %.1f%%", SealName(better),
            (values[better] / values[worse] - 1) * 100))
    end
end

-- Print what the log says about the weapon in hand
local function PrintSeals()
    local fights = HasLog() and GetLog().fights or {}
    if #fights == 0 then
        Print(isOn and "The seal meter has no fights yet. Fight alone with your seals, then try again."
            or "The seal meter has no fights. It records those of a Paladin with Unsealed Wrath while the helper and "
                .. "\"Seal meter\" are on.")
        return
    end
    local weapon = GetWeapon()
    if not weapon then
        Print("The seal meter tells about the weapon in your main hand: there is none.")
        return
    end
    local averages = ns.SealAverages(fights, weapon, ns.GetSpellName)
    Print("Seal meter, this weapon:", DescribeFights(averages))
    if averages.fights == 0 then
        return
    end
    if averages.white then
        Print("White hit per landed swing:", string_format("%.1f", averages.white))
    end
    for _, key in ipairs({ "righteousness", "command", "fury" }) do
        local seal = averages.seals[key]
        if seal then
            Print(SealName(key) .. ":", string_format("%.1f damage per chance, %s", seal.perChance,
                Count(seal.chances, "chance", "chances")))
        end
    end
    for _, release in ipairs(averages.releases) do
        Print(string_format("%s of %s:", Count(release.copies, "copy", "copies"), SealName(release.seal)),
            string_format("%.1f Holy hits over %s", release.hits / release.count,
                Count(release.count, "release", "releases")))
    end
    PrintCycles(averages)
    for _, spell in ipairs(averages.others) do
        Print("Other spell:", string_format("%d %s, %.0f damage", spell.spellID,
            ns.GetSpellName(spell.spellID) or "?", spell.total))
    end
end

-- Empty the log, also one that a newer version saved; a fight that runs is still recorded
local function ResetLog()
    if HasLog() then
        local since = GetLog().since
        meterLog = ns.NewSealLog()
        meterLog.since = since
        ForeverSpellTimersSealLog = meterLog
    end
    lastFight, lastRecord = nil, nil
    OnLogChanged()
    Print("The seal meter's log is empty now.")
end

-- /fst seals, /fst seals reset
function ns.RunSealsCommand(what)
    if what == "" then
        PrintSeals()
    elseif string_lower(what) == "reset" then
        ResetLog()
    else
        print(ns.FormatErrorMessage(ns.ADDON_PREFIX, string_format(
            "execute command. Invalid value '%s' for 'seals' (expected reset)", what)))
    end
end

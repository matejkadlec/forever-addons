local _, ns = ...

-- The Unsealed Wrath helper: what to do next in the seal cycle, as one text with the seal's icon above the seal bar.
-- This file holds its frame and its game calls (talent, weapon, swings, Echo buffs); what the next step is gets
-- decided in SealCycle.lua, its text and settings are in SealTexts.lua, the icon, fonts and effects in TextEffects.lua,
-- which of its two texts shows at low health in SealHealth.lua

-- Cache frequently used functions
local print = print
local select = select
local type = type
local ipairs = ipairs
local next = next
local pairs = pairs
local pcall = pcall
local tostring = tostring
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort
local CreateFrame = CreateFrame
local GetTime = GetTime
local GetTimePreciseSec = GetTimePreciseSec
local UnitClass = UnitClass

local IsSecret = ns.IsSecret
local IsKnown = ns.IsKnown

local SEALS_KEY = "paladinSeals" -- the Seals entry of Spells.lua
ns.SEALS_KEY = SEALS_KEY
local MAIN_HAND_SLOT = INVSLOT_MAINHAND or 16
local MANA = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
local NEVER_SECRET = Enum and Enum.SecrecyLevel and Enum.SecrecyLevel.NeverSecret or 0
local MAIN_HAND_SWING = Enum and Enum.PlayerSwingType and Enum.PlayerSwingType.MainHand or 0
-- A weapon's tooltip can come in later than the weapon: tries, one second apart
local WEAPON_TRIES = 10
-- Between the bars and the text
local GAP = 4

local helper = CreateFrame("Frame", "ForeverSpellTimersSealHelper", UIParent)
helper:SetFrameStrata("MEDIUM")
helper:Hide()

-- A text of the helper in a frame of its own, whose alpha is the client's to set (SealHealth.lua), so the text's effect
-- can play on: holder, styled, height. What stands there now: line (false when it has to be set again), timeLeft, seal (of
-- the icon). worded: the last step that was put into words, with the seal's name and the fight it was for, and the words
local function CreateText(logName)
    local holder = CreateFrame("Frame", nil, helper)
    return { holder = holder, styled = ns.CreateStyledText(holder), height = 0, worded = {}, logName = logName }
end
-- The next step, and the one at low health while that is another one (FRV-1206)
local normalText, lowText = CreateText("TEXT"), CreateText("TEXT_LOW_HEALTH")
lowText.holder:Hide()
helper.line, helper.icon = normalText.styled.line, normalText.styled.icon
helper.lowHealth = { holder = lowText.holder, line = lowText.styled.line, icon = lowText.styled.icon }
helper.holder = normalText.holder
local helperHeight = 0

local cycle = ns.NewSealCycle()
local isPaladin = false
local hasTalent = false
local weaponSpeed = nil
local weaponUnread = false -- a weapon is there but its speed could not be read yet
local weaponCheck = 0 -- number of the newest check, older retries stop
local knownSeals = {} -- [seal key] = the highest rank that the character knows, for the seals of the cycle (FRV-940)
local pair = nil
local needSeals = {} -- [key of ns.NEED_SEALS] = the highest rank that the character knows
-- The mana for "Prefer Seal of Wisdom when out of mana" (FRV-1066): maximum (the last one that was plain), low and high
-- (the two limits in mana), costs (of the learned spells of ns.MANA_PROBES), wisdomCost, lowProbe and highProbe (the
-- spells whose costs stand for the limits while the mana is hidden), way ("read", "costs", nil when nothing tells),
-- isLow, canCast (enough for Seal of Wisdom)
local mana = { costs = {}, isLow = false, canCast = false }
local echoSource = "not read yet" -- for /fst debug: where the stacks come from
local sentFrame = nil -- GetTime() of the frame on which the player last sent a spell
-- The spells the player sent that succeeded on their frame: at (its GetTime()), changesBuffs (one of them changes the
-- player's buffs by itself), seal (the key of the seal that was cast)
local cast = {}
-- Asked every frame: these tables are filled again, never made anew (FRV-945)
local conditionState = {}
local nextStep = {}
local lowStep = {} -- the next step at low health
local sampleStep = { action = "start" } -- the sample in Edit Mode
local STEP_FIELDS = { "action", "seal", "stacks", "target", "swings", "secondsLeft", "maximum" }
local consumed = {} -- [key of ns.NEED_SEALS] = true while its own stacks are to be released (FRV-1252)

--------------------------------------------------------------------------------
-- What the client tells
--------------------------------------------------------------------------------

-- True for a table whose fields the client shows
local function IsReadableTable(value)
    return not IsSecret(value) and type(value) == "table" and not (issecrettable and issecrettable(value))
end

-- The highest rank of a seal that the character knows; the ranks are listed from the lowest up
local function HighestKnown(spellIDs)
    local highest = nil
    for _, spellID in ipairs(spellIDs) do
        if IsKnown(spellID) then
            highest = spellID
        end
    end
    return highest
end

-- The seals of the cycle that the character knows: [seal key] = the highest rank
local function ReadSeals()
    local seals = {}
    for key, seal in pairs(ns.CYCLE_SEALS) do
        seals[key] = HighestKnown(seal.spellIDs)
    end
    return seals
end

-- True if the settings ask for the helper
local function IsWanted()
    local db = ns.GetDB()
    return isPaladin and db.enabled and db.unsealedWrath
end

-- The pair of seals to use now: in the dynamic mode the one the seal meter measured as the better one with this weapon
-- (FRV-843), else, and until it has, the one of the weapon's speed
local function PickPair()
    local speedPair = ns.PickKnownPair(weaponSpeed, knownSeals)
    if speedPair and hasTalent and IsWanted() and ns.GetDB().wrathHelper.dynamic and ns.IsMeasurable(knownSeals) then
        return ns.PickMeasuredPair(ns.GetMeasuredSeal()) or speedPair
    end
    return speedPair
end

-- Read the talent (it comes and goes with a respec or the other spec) and the seals, and pick the pair again
-- Returns whether something changed, and whether something that was known is not any more
local function ReadSpells()
    local talent, seals = IsKnown(ns.UNSEALED_WRATH), ReadSeals()
    local isNew, isLess = talent ~= hasTalent, hasTalent and not talent
    for key in pairs(ns.CYCLE_SEALS) do
        if seals[key] ~= knownSeals[key] then
            isNew = true
            isLess = isLess or not seals[key]
        end
    end
    for key, seal in pairs(ns.NEED_SEALS) do
        local spellID, before = HighestKnown(seal.spellIDs), needSeals[key]
        if spellID ~= before then
            isNew = true
            isLess = isLess or before ~= nil and (spellID or 0) < before
        end
        needSeals[key] = spellID
    end
    hasTalent, knownSeals = talent, seals
    pair = PickPair()
    return isNew, isLess
end

-- The base speed of the main hand from its tooltip (UnitAttackSpeed includes haste), nil when it cannot be read
local function ReadWeaponSpeed()
    if not (C_TooltipInfo and C_TooltipInfo.GetInventoryItem) then
        return nil
    end
    local ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", MAIN_HAND_SLOT)
    if not ok or not IsReadableTable(data) or not IsReadableTable(data.lines) then
        return nil
    end
    for _, line in ipairs(data.lines) do
        if IsReadableTable(line) and not IsSecret(line.rightText) then
            local speed = ns.ParseWeaponSpeed(line.rightText)
            if speed then
                return speed
            end
        end
    end
    return nil
end

-- The Echo buffs that are up as { [seal key] = { stacks, expires } }, nil while the client hides them
local function ReadEchoes()
    if not (C_Secrets and C_Secrets.ShouldSpellAuraBeSecret and C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID) then
        return nil
    end
    local echoes = {}
    for key, spellID in pairs(ns.ECHOES) do
        -- a hidden buff reads like one that is not there, so ask first
        local isHidden = C_Secrets.ShouldSpellAuraBeSecret(spellID)
        if IsSecret(isHidden) or isHidden then
            return nil
        end
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
        if not ok then
            return nil
        end
        if type(aura) ~= "nil" then
            if not IsReadableTable(aura) then
                return nil
            end
            local stacks, expires = aura.applications, aura.expirationTime
            if IsSecret(stacks) or IsSecret(expires) or type(stacks) ~= "number" or type(expires) ~= "number" then
                return nil
            end
            -- a buff with a single stack can count 0
            echoes[key] = { stacks = math_max(1, stacks), expires = expires }
        end
    end
    return echoes
end

-- The running seal and its spell ID, nil without one
local function GetActiveSeal(now)
    local timer = ns.FindTimer(ns.state, SEALS_KEY, now)
    if timer then
        return ns.SealKey(timer.spellID), timer.spellID
    end
    return nil
end

--------------------------------------------------------------------------------
-- The timing log (/fst debug timing, FRV-846): when the client tells what, and when the helper's text follows
--------------------------------------------------------------------------------

-- Lines a log holds at most, some minutes of fighting
local TIMING_LIMIT = 4000
local TIMING_EVENTS = { "PLAYER_SWING", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED" }
local TIMING_UNIT_EVENTS = { UNIT_COMBAT = "target", UNIT_AURA = "player", UNIT_SPELLCAST_SENT = "player",
    UNIT_SPELLCAST_SUCCEEDED = "player" }

-- It only listens while a log is recorded
local timingFrame = CreateFrame("Frame")
-- The log that is recorded now, nil without one: lines "<ms> <ms of the frame> <what> <details>" from its start. Two
-- lines with the same frame time belong to the same picture on the screen
local timingLog = nil
local timingStart, timingFrameStart = 0, 0
local timingBuffs = {} -- [aura instance ID] = true of the last look at the player's buffs

-- A value as text; a secret one is never written down
local function Say(value)
    return IsSecret(value) and "secret" or tostring(value)
end

-- Add a line to the log that is recorded
local function LogTiming(what, details)
    if timingLog and #timingLog < TIMING_LIMIT then
        timingLog[#timingLog + 1] = string_format("%.1f %.1f %s %s", (GetTimePreciseSec() - timingStart) * 1000,
            (GetTime() - timingFrameStart) * 1000, what, details or "")
    end
end

-- The player's buffs that came and went since the last look, by their instance IDs: "+12 -7"
local function DescribeBuffChanges()
    local ok, ids = pcall(C_UnitAuras.GetUnitAuraInstanceIDs, "player", "HELPFUL")
    if not ok or not IsReadableTable(ids) then
        return "buff list hidden"
    end
    local now, changes = {}, {}
    for _, id in ipairs(ids) do
        if IsSecret(id) then
            return "buff list hidden"
        end
        now[id] = true
        if not timingBuffs[id] then
            changes[#changes + 1] = "+" .. id
        end
    end
    for id in pairs(timingBuffs) do
        if not now[id] then
            changes[#changes + 1] = "-" .. id
        end
    end
    timingBuffs = now
    table_sort(changes)
    return #changes > 0 and "buffs " .. table_concat(changes, " ") or "same buffs"
end

-- What a UNIT_AURA event says itself, as far as the client shows it: "updatedAuraInstanceIDs 12"
local function DescribeAuraPayload(info)
    if not IsReadableTable(info) then
        return "payload hidden"
    end
    local parts = {}
    for _, key in ipairs({ "addedAuras", "updatedAuraInstanceIDs", "removedAuraInstanceIDs" }) do
        local list = info[key]
        if IsReadableTable(list) then
            for _, entry in ipairs(list) do
                if not IsSecret(entry) and type(entry) == "table" then
                    entry = IsReadableTable(entry) and entry.auraInstanceID or "hidden"
                end
                parts[#parts + 1] = key .. " " .. Say(entry)
            end
        elseif type(list) ~= "nil" then
            parts[#parts + 1] = key .. " hidden"
        end
    end
    return #parts > 0 and table_concat(parts, ", ") or "payload empty"
end

-- True if a UNIT_AURA event has this one of its lists: a hidden one, or one with something in it
local function HasEntries(list)
    if IsSecret(list) then
        return true
    end
    return type(list) == "table" and (not IsReadableTable(list) or next(list) ~= nil)
end

-- The kinds of change a UNIT_AURA event carries: { added, updated, removed }. In a fight what its lists hold is secret,
-- but not which of them there are (FRV-1112); nil when the client tells none
local function ReadChangeKinds(info)
    if not IsReadableTable(info) then
        return nil
    end
    local added, updated = HasEntries(info.addedAuras), HasEntries(info.updatedAuraInstanceIDs)
    local removed = HasEntries(info.removedAuraInstanceIDs)
    return (added or updated or removed) and { added = added, updated = updated, removed = removed } or nil
end

-- True for Holy Strike and Judgement: of 15 in the maintainer's log none changed the player's buffs by itself, only two
-- critical hits came with a new buff (FRV-1112). Any other spell, and a hidden one, may change them
local function IsQuietCast(spellID)
    if spellID == ns.JUDGEMENT then
        return true
    end
    for _, rank in ipairs(ns.HOLY_STRIKES) do
        if rank == spellID then
            return true
        end
    end
    return false
end

-- Note a spell that the player sent and that succeeded on the same frame
local function NoteCast(now, spellID)
    if cast.at ~= now then
        cast.at, cast.changesBuffs, cast.seal = now, false, nil
    end
    if IsSecret(spellID) or not IsQuietCast(spellID) then
        cast.changesBuffs = true
        local entry = not IsSecret(spellID) and ns.state.byID[spellID]
        if entry and entry.key == SEALS_KEY then
            cast.seal = ns.SealKey(spellID)
        end
    end
end

-- Count the swing whose change of the buffs this UNIT_AURA tells; returns true if there was one
local function CountAuraChange(now, info)
    local isCastFrame = cast.at == now
    local kinds = isCastFrame and ReadChangeKinds(info) or nil
    if isCastFrame and not kinds and not cast.changesBuffs then
        -- nothing tells the kinds, and the cast is no reason for a change
        isCastFrame = false
    end
    return ns.OnAuraChange(cycle, now, isCastFrame, ns.ChangeBeyondCast(cycle, cast, kinds))
end

-- The Echo stacks as the client shows them right now: "righteousness 2", "none" or "hidden"
local function DescribeEchoes()
    local echoes = ReadEchoes()
    local parts = {}
    for key, echo in pairs(echoes or {}) do
        parts[#parts + 1] = key .. " " .. echo.stacks
    end
    table_sort(parts)
    return not echoes and "hidden" or #parts > 0 and table_concat(parts, ", ") or "none"
end

timingFrame:SetScript("OnEvent", function(_, event, ...)
    local details
    if event == "PLAYER_SWING" then
        local duration, swingType = ...
        details = string_format("type %s, next in %s s, seal %s", Say(swingType), Say(duration),
            tostring(GetActiveSeal(GetTime())))
    elseif event == "UNIT_COMBAT" then
        -- the amount is always secret and is not read
        local _, outcome, flag, _, school = ...
        details = string_format("%s, flag '%s', school %s", Say(outcome), Say(flag), Say(school))
    elseif event == "UNIT_AURA" then
        local _, info = ...
        details = string_format("%s; %s; Echo %s", DescribeAuraPayload(info), DescribeBuffChanges(), DescribeEchoes())
    elseif event == "UNIT_SPELLCAST_SENT" or event == "UNIT_SPELLCAST_SUCCEEDED" then
        local spellID = select(event == "UNIT_SPELLCAST_SENT" and 4 or 3, ...)
        local entry = not IsSecret(spellID) and ns.state.byID[spellID]
        details = string_format("%s %s%s", Say(spellID), not IsSecret(spellID) and ns.GetSpellName(spellID) or "?",
            entry and entry.key == SEALS_KEY and ", seal " .. ns.SealKey(spellID) or "")
    end
    LogTiming(event, details)
end)

--------------------------------------------------------------------------------
-- The display
--------------------------------------------------------------------------------

-- True if there is a cycle to help with
local function IsAvailable()
    return IsWanted() and hasTalent and pair ~= nil
end
ns.IsSealHelperAvailable = IsAvailable

-- The highest rank of a seal for low mana or low health that the character knows, nil without one
function ns.GetNeedSealID(key)
    return needSeals[key]
end

--------------------------------------------------------------------------------
-- The mana (FRV-1066)
--------------------------------------------------------------------------------

-- True while the text goes by the mana
local function IsManaUsed()
    return IsAvailable() and ns.GetDB().wrathHelper.wisdom and needSeals.wisdom ~= nil
end

-- What a call about the player's mana gives, nil while the client hides or refuses it
local function ReadMana(read)
    local ok, value = pcall(read, "player", MANA)
    return ok and not IsSecret(value) and type(value) == "number" and value or nil
end

-- The mana a spell costs now, talents included; nil for none or an unreadable one
local function ReadCost(spellID)
    local ok, costs = pcall(C_Spell.GetSpellPowerCost, spellID)
    if not ok or not IsReadableTable(costs) then
        return nil
    end
    for _, info in ipairs(costs) do
        if IsReadableTable(info) and not IsSecret(info.type) and info.type == MANA then
            local cost = info.cost
            return not IsSecret(cost) and type(cost) == "number" and cost > 0 and cost or nil
        end
    end
    return nil
end

-- True if the mana is not enough for a spell, false if the spell can be cast, nil when the client tells neither
local function IsTooDear(spellID)
    local ok, isUsable, isShort = pcall(C_Spell.IsSpellUsable, spellID)
    if not ok or IsSecret(isUsable) or IsSecret(isShort) then
        return nil
    elseif isShort then
        return true
    elseif isUsable then
        return false
    end
    return nil
end
ns.IsTooDear = IsTooDear

-- What the dearer one of the pair's seals costs
local function ReadSealCost()
    local cost = 0
    for _, key in ipairs({ pair.stack, pair.release }) do
        cost = math_max(cost, ReadCost(knownSeals[key]) or 0)
    end
    return cost
end

-- Work out the two limits, and the spells that stand for them
local function SetManaLimits()
    local maximum = ReadMana(UnitPowerMax)
    if maximum and maximum > 0 then
        mana.maximum = maximum
    end
    if mana.maximum then
        mana.low, mana.high = ns.ManaLimits(ns.GetDB().wrathHelper, mana.maximum, mana.wisdomCost, ReadSealCost())
        mana.lowProbe, mana.highProbe = ns.PickManaProbes(mana.costs, mana.low, mana.high, mana.wisdomCost)
    end
end

-- Look whether the mana is low: at the mana itself while it is plain, else at which of two spells it is enough for
local function CheckMana()
    if not IsManaUsed() then
        mana.isLow, mana.way = false, nil
        return
    end
    local current = mana.low and ReadMana(UnitPower)
    local isUnderLow, isUnderHigh = nil, nil
    if current then
        mana.way = "read"
        isUnderLow, isUnderHigh = current < mana.low, current < mana.high
        mana.canCast = current >= (mana.wisdomCost or 0)
    elseif mana.lowProbe then
        mana.way = "costs"
        isUnderLow, isUnderHigh = IsTooDear(mana.lowProbe.spellID), IsTooDear(mana.highProbe.spellID)
        mana.canCast = IsTooDear(needSeals.wisdom) ~= true
    else
        mana.isLow, mana.way = false, nil
        return
    end
    mana.isLow = ns.IsManaLow(mana.isLow, isUnderLow, isUnderHigh)
end

-- Read the spells' costs again and look at the mana (login, other spells or talents, a changed setting).
-- Returns whether fewer spells are known than before
local function RefreshMana()
    if not IsManaUsed() then
        CheckMana()
        return false
    end
    local costs = {}
    for _, spellID in ipairs(ns.MANA_PROBES) do
        local cost = IsKnown(spellID) and ReadCost(spellID)
        if cost then
            costs[#costs + 1] = { spellID = spellID, cost = cost }
        end
    end
    local isLess = #costs < #mana.costs
    mana.costs, mana.wisdomCost = costs, ReadCost(needSeals.wisdom)
    SetManaLimits()
    CheckMana()
    return isLess
end

-- Whether the client can hide the mana in a fight
local function CanManaBeHidden()
    if not (C_Secrets and C_Secrets.GetPowerTypeSecrecy) then
        return false
    end
    local ok, secrecy = pcall(C_Secrets.GetPowerTypeSecrecy, MANA)
    return not (ok and not IsSecret(secrecy) and secrecy == NEVER_SECRET)
end

-- A number of mana with its part of the maximum: "235 mana (9%)"
local function DescribeAmount(amount)
    return string_format("%d mana (%d%%)", math_ceil(amount), math_floor(amount / mana.maximum * 100 + 0.5))
end

-- What a limit is on this character, for its tooltip; isBack: the second one. nil while it is not known
function ns.DescribeManaLimit(isBack)
    if not (IsManaUsed() and mana.low) then
        return nil
    end
    local word, probe = isBack and "from" or "under", isBack and mana.highProbe or mana.lowProbe
    local text = string_format("On this character it counts %s %s.", word, DescribeAmount(isBack and mana.high or mana.low))
    if CanManaBeHidden() and probe then
        text = text .. string_format(" While the game hides your mana it counts %s %s, what a spell you know costs: %s.", word,
            DescribeAmount(probe.cost), ns.GetSpellName(probe.spellID) or tostring(probe.spellID))
    end
    return text
end

-- For the seal meter (SealMeter.lua): the weapon's base speed, and the copies that are up now as [seal key] = stacks
function ns.GetSealWeaponSpeed()
    return weaponSpeed
end

function ns.GetSealStacks()
    return ns.GetAllStacks(cycle, GetTime())
end

-- What the conditions go by now (Conditions.lua), with the stacks that only the helper knows
local function GetState(now)
    local state = ns.GetConditionState(conditionState)
    state.hasStacks = pair ~= nil and ns.GetEchoStacks(cycle, pair.stack, now) > 0
    return state
end

-- True if the mana is enough for a seal the character knows, also when nothing tells
local function CanCastSeal(key)
    return IsTooDear(needSeals[key] or knownSeals[key]) ~= true
end

-- The next step of the cycle, in a fight and out of it. In a fight that looks after the health also the one at low health,
-- and whether Seal of Light is up
local function GetSteps(settings, now)
    local seal, spellID = GetActiveSeal(now)
    local step = ns.NextSealStep(cycle, pair, ns.SwitchAt(settings), seal, now, weaponSpeed, ns.ReleaseFrom(settings),
        nextStep)
    if not ns.IsInCombat() then
        -- out of a fight the player drinks and eats
        return step
    end
    local needSeal = ns.NeedSealKey(spellID)
    consumed.wisdom = settings.wisdom and settings.consumeWisdom
    consumed.light = settings.light and settings.consumeLight
    if mana.isLow then
        ns.PreferSeal(cycle, step, "wisdom", needSeal == "wisdom", mana.canCast, now, consumed, CanCastSeal)
    end
    if not ns.IsSealHealthUsed() then
        return step
    end
    local isLightUp = needSeal == "light"
    for _, field in ipairs(STEP_FIELDS) do
        lowStep[field] = step[field]
    end
    return step, ns.PreferSeal(cycle, lowStep, "light", isLightUp, ns.CanCastSealOfLight(), now, consumed, CanCastSeal),
        isLightUp
end

-- The words of a step as ns.DescribeSealStep gives them, made again only when one of the things they tell changed: the
-- text, its kind, its end with the time left ("" without one) and its seal; nil without a step
local function GetWords(text, step)
    if not step then
        return nil
    end
    local worded, inFight = text.worded, ns.IsInCombat()
    local seal = ns.GetStepSeal(step.seal)
    local sealName = ns.GetSpellName(seal.spellIDs[1]) or seal.name
    local isSame = worded.sealName == sealName and worded.inFight == inFight
    for _, field in ipairs(STEP_FIELDS) do
        isSame = isSame and worded[field] == step[field]
    end
    if not isSame then
        worded.sealName, worded.inFight = sealName, inFight
        for _, field in ipairs(STEP_FIELDS) do
            worded[field] = step[field]
        end
        worded.line, worded.kind, worded.timeLeft = ns.DescribeSealStep(step, sealName, inFight)
    end
    return worded.line, worded.kind, worded.timeLeft, seal
end

-- What to show: the results of GetSteps, nil for nothing
local function GetShownSteps()
    if not IsAvailable() then
        return nil
    end
    local now = GetTime()
    local settings = ns.GetDB().wrathHelper
    if ns.FindCondition(settings.conditions, GetState(now)) then
        return GetSteps(settings, now)
    elseif ns.IsEditModeShown() then
        -- in Edit Mode as a sample to see and to drag
        sampleStep.seal = pair.stack
        return sampleStep
    end
    return nil
end

-- Bring one of the two texts in step with its words, nil for none
local function ShowText(text, line, kind, timeLeft, seal)
    if line == text.line and seal == text.seal then
        if timeLeft ~= text.timeLeft then
            -- another second: the text's effect must not start again
            text.timeLeft = timeLeft
            text.styled:SetText(line .. timeLeft)
            LogTiming(text.logName == "TEXT" and "TIME" or text.logName, line .. timeLeft)
        end
        return
    end
    text.line, text.seal, text.timeLeft = line, seal, timeLeft
    LogTiming(text.logName, line and string_format("%s%s; stacks %s", line, timeLeft, echoSource) or "hidden")
    if not line then
        text.styled:Stop()
        text.holder:Hide()
        text.height = 0
        return
    end
    local db = ns.GetDB()
    local style = db.wrathHelper[kind]
    local size = ns.SealIconSize(db.height, style.size)
    text.height = size + 4
    text.holder:SetHeight(text.height)
    text.holder:Show()
    text.styled:Show(line .. timeLeft, style, db.wrathHelper.showIcon
        and { texture = ns.GetSpellIcon(seal.spellIDs[1], seal), size = size, isCast = kind == "cast" } or nil)
end

-- Show the next step or hide the helper. While the step at low health is another one both texts are drawn, and the client
-- shows one of them (SealHealth.lua)
function ns.UpdateSealHelper()
    local step, stepAtLowHealth, isLightUp = GetShownSteps()
    local line, kind, timeLeft, seal = GetWords(normalText, step)
    local lowLine, lowKind, lowTimeLeft, lowSeal = GetWords(lowText, stepAtLowHealth)
    if line and lowLine == line and lowKind == kind then
        -- the health changes nothing: one text, with the icon of the seal that is up
        lowLine, lowTimeLeft, seal, lowSeal = nil, nil, lowSeal, nil
    end
    if line and not helper:IsShown() then
        -- first, an effect does not start on a hidden text
        helper:Show()
    end
    ShowText(normalText, line, kind, timeLeft, seal)
    ShowText(lowText, lowLine, lowKind, lowTimeLeft, lowSeal)
    ns.SplitByHealth(normalText.holder, lowLine and lowText.holder, isLightUp)
    if not line then
        if helper:IsShown() then
            helper:Hide()
        end
        return
    end
    local height = math_max(normalText.height, lowText.height)
    if height ~= helperHeight then
        helperHeight = height
        helper:SetHeight(height)
    end
end

-- Set the texts again after their look changed
local function Restyle()
    normalText.line, lowText.line = false, false
    ns.UpdateSealHelper()
end
ns.RestyleSealHelper = Restyle

-- The center of the place above the bars, as an offset from the screen center like the bars' own position
local function GetPlaceAboveBars(db)
    local bars = ns.GetAccountDB()
    local height = ns.SealIconSize(db.height, db.wrathHelper.cast.size) + 4
    return bars.x, ns.NormalizePosition(bars.y + (ns.barsHeight + height) / 2 + GAP) or bars.y
end

-- Follow the bars' size and stand above them, or at a place of its own (FRV-845); the bars' frame keeps its place while
-- it is hidden, so the helper stays above it
function ns.LayoutSealHelper()
    local db = ns.GetDB()
    helper:SetWidth(db.width)
    for _, text in ipairs({ normalText, lowText }) do
        -- a smaller text stands where it would stand alone
        local point = db.wrathHelper.withBar and "BOTTOM" or "CENTER"
        text.holder:SetWidth(db.width)
        text.holder:ClearAllPoints()
        text.holder:SetPoint(point, helper, point, 0, 0)
    end
    helper:ClearAllPoints()
    if db.wrathHelper.withBar then
        helper:SetPoint("BOTTOM", ns.container, "TOP", 0, GAP)
    else
        local place = ns.GetAccountDB().wrathHelper
        if not place.x then
            -- never moved: it stays where it was with the bars
            place.x, place.y = GetPlaceAboveBars(db)
        end
        -- by its center: the height follows the kind of text
        helper:SetPoint("CENTER", UIParent, "CENTER", place.x, place.y)
    end
    Restyle()
end

local mover = ns.CreateMover(helper, "ForeverSpellTimersSealHelperOverlay", "Unsealed Wrath", function(x, y)
    local place = ns.GetAccountDB().wrathHelper
    place.x = x or place.x
    place.y = y or place.y
    ns.LayoutSealHelper()
end)

-- In Edit Mode the helper has an overlay of its own while it does not move with the bars
function ns.RefreshSealMover()
    mover:SetShown(ns.IsEditModeShown() and not ns.GetDB().wrathHelper.withBar)
end

-- The room the helper takes above the bars, 0 while it is hidden or stands elsewhere
function ns.GetSealHelperHeight()
    return helper:IsShown() and ns.GetDB().wrathHelper.withBar and helperHeight + GAP or 0
end

-- The stacks run out by time; while bars are shown they refresh the helper
helper:SetScript("OnUpdate", function()
    if not ns.container:IsShown() then
        ns.UpdateSealHelper()
    end
end)

--------------------------------------------------------------------------------
-- Tracking
--------------------------------------------------------------------------------

-- Told also while the helper is off: the settings page says whether the character has the talent
local TALENT_EVENTS = { "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED",
    "ACTIVE_PLAYER_SPECIALIZATION_CHANGED" }
-- Needed also without a pair: a weapon that could not be read in a fight is read at its end
local WEAPON_EVENTS = { "PLAYER_EQUIPMENT_CHANGED", "PLAYER_REGEN_ENABLED" }
-- Mana that is hidden is told by what it is enough for, and that changes with SPELL_UPDATE_USABLE
local MANA_UNIT_EVENTS = { "UNIT_POWER_UPDATE", "UNIT_MAXPOWER" }
local MANA_EVENTS = { "SPELL_UPDATE_USABLE" }
local COMBAT_EVENTS = { "PLAYER_SWING", "PLAYER_DEAD", "ADDON_RESTRICTION_STATE_CHANGED" }
-- Right after SPELLS_CHANGED the client can deny a spell the character knows for a moment (docs/forever-api-notes.md):
-- what went missing is looked for again this many seconds later
local SPELLS_AGAIN = ns.SPELLS_AGAIN

-- Take the stacks from the buffs if the client shows them; returns whether it did
local function TakeEchoes(now)
    local echoes = ReadEchoes()
    local isRead = echoes ~= nil and ns.SetEchoes(cycle, echoes, now, ns.IsInCombat())
    echoSource = isRead and "read from the buff"
        or echoes and "counted, the client shows no buff" or "counted, the client hides the buff"
    return isRead
end

local readQueued = false

-- Read the Echo buffs once on the next frame, however many events ask for it
local function QueueEchoRead()
    if readQueued then
        return
    end
    readQueued = true
    C_Timer.After(0, function()
        readQueued = false
        if IsAvailable() then
            TakeEchoes(GetTime())
        end
        ns.UpdateSealHelper()
    end)
end

-- Register the events of a list, or not
local function SetEvents(events, isOn)
    for _, event in ipairs(events) do
        if isOn then
            helper:RegisterEvent(event)
        else
            helper:UnregisterEvent(event)
        end
    end
end

-- Register the events that the helper needs right now
local function RefreshEvents()
    SetEvents(TALENT_EVENTS, isPaladin)
    SetEvents(WEAPON_EVENTS, IsWanted())
    SetEvents(COMBAT_EVENTS, IsAvailable())
    if IsAvailable() then
        helper:RegisterUnitEvent("UNIT_AURA", "player")
        helper:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
        helper:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    else
        helper:UnregisterEvent("UNIT_AURA")
        helper:UnregisterEvent("UNIT_SPELLCAST_SENT")
        helper:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
    end
    SetEvents(MANA_EVENTS, IsManaUsed())
    for _, event in ipairs(MANA_UNIT_EVENTS) do
        if IsManaUsed() then
            helper:RegisterUnitEvent(event, "player")
        else
            helper:UnregisterEvent(event)
        end
    end
end

-- Follow the settings of "Prefer Seal of Wisdom when out of mana"
function ns.RefreshSealMana()
    RefreshEvents()
    RefreshMana()
    ns.UpdateSealHelper()
end

-- When the text shows is for its conditions to say (FRV-875); a fight's start and end come from there too
local conditionConsumer = {
    GetSettings = function() return ns.GetDB().wrathHelper.conditions end,
    OnChange = function() ns.UpdateSealHelper() end
}

-- Bring the events and the display in step after the talent, the weapon or a setting changed
-- Returns whether fewer spells are known that tell the mana
local function Apply()
    RefreshEvents()
    local isLess = RefreshMana()
    ns.RefreshSealHealth()
    -- also without a weapon: it can be read or put on later in the same fight
    ns.WatchConditions(conditionConsumer, IsWanted() and hasTalent)
    ns.RefreshSealMeter()
    if IsAvailable() then
        QueueEchoRead()
    end
    Restyle()
    -- the reminder for a missing seal is silent while this text looks after the seals
    ns.UpdateReminders()
    return isLess
end

-- Read the main hand and pick its seals; a weapon that cannot be read yet leaves the last pair and is tried again
local function CheckWeapon(triesLeft)
    weaponCheck = weaponCheck + 1
    local check = weaponCheck
    local itemID = GetInventoryItemID("player", MAIN_HAND_SLOT)
    local speed = nil
    weaponUnread = false
    if IsSecret(itemID) or itemID then
        speed = ReadWeaponSpeed()
        if not speed then
            weaponUnread = true
            if triesLeft > 0 then
                C_Timer.After(1, function()
                    if check == weaponCheck and CheckWeapon(triesLeft - 1) then
                        Apply()
                    end
                end)
            end
            return false
        end
    end
    local hadPair = pair
    if speed ~= weaponSpeed then
        -- the swings of the last weapon say nothing about this one's
        cycle.speed = nil
    end
    weaponSpeed = speed
    pair = PickPair()
    return pair ~= hadPair
end

-- Pick the pair again after the seal meter's numbers or the mode changed. That only swaps two seals for two others, so
-- the events stay as they are
function ns.RefreshSealPair()
    pair = PickPair()
    if IsManaUsed() then
        -- the other pair's seals can cost something else
        SetManaLimits()
        CheckMana()
    end
    ns.UpdateSealHelper()
end

-- Follow the settings, the talent, the seals and the weapon (login, a changed setting)
function ns.RefreshSealHelper()
    isPaladin = select(2, UnitClass("player")) == "PALADIN"
    if isPaladin then
        ReadSpells()
    end
    if IsWanted() then
        CheckWeapon(WEAPON_TRIES)
    end
    Apply()
end

-- Note in the timing log that the last swing was counted, and how long after it its change of the buffs came
local function LogCount()
    local swing = cycle.swings[#cycle.swings]
    LogTiming("COUNT", string_format("a landed swing with %s, its buff change %.0f ms after it", tostring(swing.seal),
        (swing.landedAt - swing.at) * 1000))
end

-- Bring the settings page in step
local function RefreshPage()
    if ns.RefreshSettingsPanel then
        ns.RefreshSettingsPanel()
    end
end

-- Follow the talent and the seals after a loading screen (isWorldEntered) or a change of the spells, talents or spec
local function CheckSpells(isWorldEntered)
    local isNew, isLess = ReadSpells()
    local hasFewer
    if isWorldEntered and IsWanted() then
        CheckWeapon(WEAPON_TRIES)
        hasFewer = Apply()
    elseif isNew then
        hasFewer = Apply()
    else
        -- another rank of any spell can tell the mana better, and a talent changes what the seals cost
        hasFewer = RefreshMana()
        ns.RefreshSealHealth()
        ns.UpdateSealHelper()
    end
    if isNew then
        RefreshPage()
    end
    if isLess or hasFewer then
        C_Timer.After(SPELLS_AGAIN, CheckSpells)
    end
end

helper:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_SWING" then
        local duration, swingType = ...
        if not IsSecret(swingType) and swingType == MAIN_HAND_SWING then
            local now = GetTime()
            local isKnown = not IsSecret(duration) and type(duration) == "number" and duration > 0
            local stacks, previous = ns.GetAllStacks(cycle, now), cycle.swings[#cycle.swings]
            local seal = GetActiveSeal(now)
            local isCounted = ns.OnSwing(cycle, seal, now, isKnown and duration or nil)
            local swing = cycle.swings[#cycle.swings]
            -- an extra attack is no swing of the cycle, the meter gets one of its own
            ns.MeterSwing(swing ~= previous and swing or { at = now, seal = seal, isExtra = true }, stacks)
            if isCounted then
                LogCount()
                ns.UpdateSealHelper()
            end
        end
    elseif event == "UNIT_SPELLCAST_SENT" then
        sentFrame = GetTime()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- an instant the player sent tells SENT and SUCCEEDED on one frame, and its change of the buffs comes after them
        -- there. A proc (Seal of Command's hit, 20424) or a spell with a cast time tells no SENT on its frame: the change
        -- there can be its swing's, told one server tick late
        local now = GetTime()
        if sentFrame == now then
            NoteCast(now, (select(3, ...)))
        end
    elseif event == "UNIT_AURA" then
        -- on the event itself (FRV-846): the buffs where the client shows them, else the swing that waited for this
        -- change. What the client tells of the hit (UNIT_COMBAT) comes half a second later and can be another attack's
        local now = GetTime()
        if not TakeEchoes(now) and CountAuraChange(now, (select(2, ...))) then
            LogCount()
        end
        ns.UpdateSealHelper()
    elseif event == "UNIT_POWER_UPDATE" or event == "SPELL_UPDATE_USABLE" then
        CheckMana()
        ns.UpdateSealHelper()
    elseif event == "UNIT_MAXPOWER" then
        SetManaLimits()
        CheckMana()
        ns.UpdateSealHelper()
    elseif event == "ADDON_RESTRICTION_STATE_CHANGED" then
        CheckMana()
        QueueEchoRead()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if weaponUnread and CheckWeapon(WEAPON_TRIES) then
            Apply()
        end
        QueueEchoRead()
        ns.UpdateSealHelper()
    elseif event == "PLAYER_DEAD" then
        ns.ClearEchoes(cycle)
        ns.UpdateSealHelper()
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        if ... == MAIN_HAND_SLOT and CheckWeapon(WEAPON_TRIES) then
            Apply()
        end
    else
        CheckSpells(event == "PLAYER_ENTERING_WORLD")
    end
end)

--------------------------------------------------------------------------------
-- Settings and debug
--------------------------------------------------------------------------------

-- Why the helper has nothing to do on this character, nil when it has
function ns.GetSealHelperProblem()
    if not isPaladin then
        return "Only a Paladin with the talent Unsealed Wrath can use this."
    elseif not hasTalent then
        return "Your character does not have the talent Unsealed Wrath."
    elseif not ns.HasKnownPair(knownSeals) then
        return "Your character knows only one seal of the cycle. Learn Seal of Command or Seal of Fury."
    end
    return nil
end

-- Why "Prefer Seal of Wisdom when out of mana" does nothing on this character, nil when it does
function ns.GetSealOfWisdomProblem()
    return not needSeals.wisdom and "Your character has not learned Seal of Wisdom yet. A Paladin can from level 38 on." or nil
end

-- The seals of the cycle that the character knows, for /fst debug
local function DescribeKnownSeals()
    local names = {}
    for key in pairs(knownSeals) do
        names[#names + 1] = ns.CYCLE_SEALS[key].name
    end
    table_sort(names)
    return #names > 0 and table_concat(names, ", ") or "none"
end

-- The mode, the seal it stacks and where that comes from, for /fst debug
local function DescribeChoice(settings)
    local source = "by the weapon's speed"
    if settings.dynamic then
        if not ns.IsMeasurable(knownSeals) then
            source = source .. ", you do not know both Seal of Righteousness and Seal of Command"
        elseif not settings.meter then
            source = source .. ", \"Seal meter\" is off"
        elseif ns.GetMeasuredSeal() then
            source = "measured by the seal meter"
        else
            source = source .. string_format(", the seal meter has not measured %d chances of both seals with this weapon",
                ns.MIN_SEAL_CHANCES)
        end
    end
    return string_format("%s, stacks %s, %s", settings.dynamic and "dynamic" or "fixed", ns.CYCLE_SEALS[pair.stack].name,
        source)
end

-- What a read of the mana gives, for /fst debug: "plain (231)", "secret" or "refused"
local function DescribeRead(read)
    local ok, value = pcall(read, "player", MANA)
    return not ok and "refused" or IsSecret(value) and "secret" or string_format("plain (%s)", tostring(value))
end

-- A spell that stands for a limit: "under Consecration 20116, 235 mana (9%)"
local function DescribeProbe(word, probe)
    return string_format("%s %s %d, %s", word, ns.GetSpellName(probe.spellID) or "?", probe.spellID, DescribeAmount(probe.cost))
end

-- What "Prefer Seal of Wisdom when out of mana" goes by, for /fst debug
local function PrintManaDebug(Print)
    local secrecy = "unknown"
    if C_Secrets and C_Secrets.GetPowerTypeSecrecy then
        local ok, value = pcall(C_Secrets.GetPowerTypeSecrecy, MANA)
        secrecy = ok and ns.NameOfValue(Enum and Enum.SecrecyLevel, value) or "refused"
    end
    Print("Mana:", string_format("%s, maximum %s, secrecy %s", DescribeRead(UnitPower), DescribeRead(UnitPowerMax), secrecy))
    if not IsManaUsed() then
        Print("Seal of Wisdom at low mana:", "not used. " .. (ns.GetSealOfWisdomProblem()
            or "The Unsealed Wrath text or \"Prefer Seal of Wisdom when out of mana\" is off."))
        return
    end
    CheckMana()
    Print("Seal of Wisdom at low mana:", mana.way == "read" and "by the mana itself"
        or mana.way == "costs" and "by spell costs, the mana is hidden" or "nothing tells the mana, so the text ignores it")
    if mana.low then
        Print("Low mana:", string_format("under %s, back from %s; Seal of Wisdom costs %s", DescribeAmount(mana.low),
            DescribeAmount(mana.high), tostring(mana.wisdomCost or "unknown")))
        Print("Low mana by spell costs:", mana.lowProbe and DescribeProbe("under", mana.lowProbe) .. "; "
            .. DescribeProbe("back from", mana.highProbe) or "no two learned spells to tell it by")
    end
    Print("Mana now:", string_format("%s, %s", mana.isLow and "low" or "not low",
        mana.canCast and "enough for Seal of Wisdom" or "not known to be enough for Seal of Wisdom"))
end

-- Put the helper that stands apart back above the bars; it still moves on its own
function ns.ResetSealHelperPosition()
    local place = ns.GetAccountDB().wrathHelper
    place.x, place.y = nil, nil
    ns.LayoutSealHelper()
    print(ns.FormatMessage(ns.ADDON_PREFIX, "Unsealed Wrath position reset."))
end

-- Start a new timing log or end the one that is recorded (/fst debug timing); a /reload saves it and ends it too
function ns.ToggleTimingLog()
    local function Print(text)
        print(ns.FormatMessage(ns.ADDON_PREFIX, text))
    end
    local isStart = timingLog == nil
    if isStart and not IsAvailable() then
        Print("The timing log follows the Unsealed Wrath helper: switch it on, on a Paladin with the talent and a weapon.")
        return
    end
    for _, event in ipairs(TIMING_EVENTS) do
        if isStart then
            timingFrame:RegisterEvent(event)
        else
            timingFrame:UnregisterEvent(event)
        end
    end
    for event, unit in pairs(TIMING_UNIT_EVENTS) do
        if isStart then
            timingFrame:RegisterUnitEvent(event, unit)
        else
            timingFrame:UnregisterEvent(event)
        end
    end
    if not isStart then
        Print(string_format("Timing log off, %d lines. The next /reload saves them.", #timingLog))
        timingLog = nil
        return
    end
    timingLog = {}
    ns.GetAccountDB().timingLog = timingLog
    timingStart, timingFrameStart, timingBuffs = GetTimePreciseSec(), GetTime(), {}
    local _, _, home, world = GetNetStats()
    LogTiming("START", string_format("version %s, latency %s / %s ms, %s frames per second, weapon speed %s, %s then %s",
        ns.GetVersion(), Say(home), Say(world), Say(GetFramerate()), tostring(weaponSpeed), pair.stack, pair.release))
    DescribeBuffChanges()
    Print("Timing log on. Fight as usual, then type /reload: that saves the log.")
end

-- Print what the helper is based on (/fst debug)
function ns.PrintSealHelperDebug()
    if not isPaladin then
        return
    end
    local function Print(label, value)
        print(ns.FormatMessage(ns.ADDON_PREFIX, label, value))
    end
    Print("Unsealed Wrath helper:", string_format("%s, talent %s, weapon speed %s",
        IsWanted() and "on" or "off", hasTalent and "known" or "not known", tostring(weaponSpeed or "unknown")))
    Print("Seals of the cycle you know:", DescribeKnownSeals())
    PrintManaDebug(Print)
    local now = GetTime()
    ns.PrintHealthDebug(Print, ns.NeedSealKey((select(2, GetActiveSeal(now)))) == "light")
    if hasTalent and ns.GetSealHelperProblem() then
        Print("Unsealed Wrath text:", "hidden. " .. ns.GetSealHelperProblem())
    end
    if not IsAvailable() then
        return
    end
    TakeEchoes(now)
    local settings = ns.GetDB().wrathHelper
    local step, stepAtLowHealth = GetSteps(settings, now)
    local function NameStep(nextOne)
        return (ns.DescribeSealStep(nextOne, ns.GetStepSeal(nextOne.seal).name, true))
    end
    Print("Unsealed Wrath text:", ns.DescribeCondition(settings.conditions, GetState(now)))
    Print("Seal switching:", DescribeChoice(settings))
    Print("Seal cycle:", string_format("%dx %s, then %s; next: %s%s", step.target, ns.CYCLE_SEALS[pair.stack].name,
        ns.CYCLE_SEALS[pair.release].name, NameStep(step),
        stepAtLowHealth and "; at low health: " .. NameStep(stepAtLowHealth) or ""))
    Print("Echo stacks:", string_format("%d, %s", step.stacks, echoSource))
    Print("Last swings:", ns.DescribeSwings(cycle))
end

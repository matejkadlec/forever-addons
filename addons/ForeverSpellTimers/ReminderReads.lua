local _, ns = ...

-- What the reminders read from the client besides the player's buffs, each only while a reminder that is on asks for it
-- (its reads in Reminders.lua): the shots and the signs of melee (FRV-864), the tracking, the pet and the ammo (FRV-865).
-- What it means is decided in ReminderChecks.lua. Every answer is checked for a secret value before it is used; a hidden or
-- missing one is nil there.

local CreateFrame = CreateFrame
local GetTime = GetTime
local ipairs = ipairs
local next = next
local pairs = pairs
local pcall = pcall
local string_format = string.format
local table_concat = table.concat
local tostring = tostring
local type = type

local IsSecret = ns.IsSecret

local SWING_TYPES = Enum and Enum.PlayerSwingType or {}
local MAIN_HAND_SWING, RANGED_SWING = SWING_TYPES.MainHand or 0, SWING_TYPES.Ranged or 2
-- How often the range of Wing Clip is asked for: the client tells no event for it
local RANGE_SECONDS = 0.25
local AMMO_SLOT = INVSLOT_AMMO or 0
local PET_ACTIONS = NUM_PET_ACTION_SLOTS or 10

-- The events each read listens to, those of a unit with the unit
local EVENTS = {
    signs = { "PLAYER_SWING", UNIT_SPELLCAST_SUCCEEDED = "player" },
    tracking = { "MINIMAP_UPDATE_TRACKING" },
    -- the pet's health is never read: a change of it only says when to ask again whether the pet is dead
    pet = { "PET_BAR_UPDATE", "PET_UI_UPDATE", "UNIT_HAPPINESS", UNIT_PET = "player", UNIT_FLAGS = "pet", UNIT_HEALTH = "pet" },
    ammo = { "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", UNIT_INVENTORY_CHANGED = "player" }
}
-- [event] = the read that listens to it
local READ_OF = {}
for what, events in pairs(EVENTS) do
    for key, value in pairs(events) do
        READ_OF[type(key) == "string" and key or value] = what
    end
end

local frame = CreateFrame("Frame")
-- Runs only in a fight with a living enemy as the target, while a reminder goes by the signs of melee
local rangeClock = CreateFrame("Frame")
rangeClock:Hide()
local nextRangeRead = 0

local wanted = {}             -- [read] = true while a reminder that is on asks for it
local queued = {}             -- [read] = true until the next frame
local isQueued = false
local signs = ns.NewFightSigns()
local delayOption = nil       -- the option with the window of the signs
local lastShot, lastMelee = nil, nil -- what told of the newest one, for /fst debug reminders
local rangeSpell = nil        -- the melee spell the character knows, nil without one
local tracking, ammo = nil, nil
local pet = nil               -- ns.NewPetState, created with what this character remembers

-- A yes or no of the client, nil for a hidden one
local function Plain(value)
    if IsSecret(value) then
        return nil
    end
    return value and true or false
end

-- A number of the client, nil for a hidden one or none
local function PlainNumber(value)
    return not IsSecret(value) and type(value) == "number" and value or nil
end

-- A value as text; a secret one is only called so
function ns.SayValue(value)
    return IsSecret(value) and "secret" or tostring(value)
end
local Say = ns.SayValue

--------------------------------------------------------------------------------
-- Shots and signs of melee
--------------------------------------------------------------------------------

local function GetDelay()
    return ns.GetDB().reminders.options[delayOption]
end

local function FindRangeSpell()
    rangeSpell = nil
    for _, spellID in ipairs(ns.MELEE_RANGE_SPELLS) do
        rangeSpell = ns.IsKnown(spellID) and spellID or rangeSpell
    end
end

-- What the client says about the target and the range of the melee spell: true, false, nil or a secret value
local function AskRange()
    return rangeSpell and C_Spell.IsSpellInRange(rangeSpell, "target")
end

local function OnShot(what, duration)
    lastShot = what
    ns.AddFightSign(signs.shots, GetTime(), GetDelay(), duration)
    ns.UpdateReminders()
end

local function OnSwing(duration, swingType)
    duration = PlainNumber(duration)
    duration = duration and duration > 0 and duration or nil
    if IsSecret(swingType) then
        return
    elseif swingType == RANGED_SWING then
        OnShot("Auto Shot", duration)
    elseif swingType == MAIN_HAND_SWING then
        lastMelee = "a swing"
        ns.AddFightSign(signs.melee, GetTime(), GetDelay(), duration)
        ns.UpdateReminders()
    end
end

rangeClock:SetScript("OnUpdate", function()
    local now = GetTime()
    if now < nextRangeRead then
        return
    end
    nextRangeRead = now + RANGE_SECONDS
    local isInRange = AskRange()
    if not IsSecret(isInRange) and isInRange == true then
        lastMelee = "in range"
        -- while it goes on nothing changes: the lines look again when the window of the last one they knew is over
        if ns.AddFightSign(signs.melee, now, GetDelay()) then
            ns.UpdateReminders()
        end
    end
end)

--------------------------------------------------------------------------------
-- Tracking
--------------------------------------------------------------------------------

-- The tracking spell with this name, for an entry the client lists without its spell
local function FindTrackingSpell(name)
    for _, spellID in ipairs(ns.TRACKING_SPELLS) do
        if not IsSecret(name) and name ~= nil and name == ns.GetSpellName(spellID) then
            return spellID
        end
    end
    return nil
end

-- The minimap's list in the form ns.GetTrackingState takes, nil when the client does not tell
local function ReadTracking()
    local count = C_Minimap and C_Minimap.GetNumTrackingTypes and PlainNumber(C_Minimap.GetNumTrackingTypes())
    if not count then
        return nil
    end
    local list = {}
    for index = 1, count do
        local info = C_Minimap.GetTrackingInfo(index)
        local item = {}
        if not IsSecret(info) and type(info) == "table" then
            if not IsSecret(info.type) then
                item.isSpell = info.type == "spell"
            end
            item.isActive = Plain(info.active)
            item.spellID = PlainNumber(info.spellID) or FindTrackingSpell(info.name)
        end
        list[index] = item
    end
    return list
end

local function AskBattleground()
    return C_PvP and C_PvP.IsBattleground and C_PvP.IsBattleground()
end

--------------------------------------------------------------------------------
-- The pet
--------------------------------------------------------------------------------

-- What this character remembers of its pet between two sessions (saved per character), only written once it has one
local function LoadPet()
    if not pet then
        local saved = type(ForeverSpellTimersCharacter) == "table" and ForeverSpellTimersCharacter or {}
        pet = ns.NewPetState(saved.hasPet, saved.isPetDead)
    end
end

local function SavePet()
    if type(ForeverSpellTimersCharacter) ~= "table" then
        ForeverSpellTimersCharacter = {}
    end
    ForeverSpellTimersCharacter.hasPet, ForeverSpellTimersCharacter.isPetDead = pet.hasPet, pet.wasDead
end

-- How many pets the client lists that can be called, nil when it does not answer; away from the stable master an empty
-- list may only mean that it does not tell there
local function CountActivePets()
    local ok, count = pcall(function()
        return #C_StableInfo.GetActivePetList()
    end)
    return ok and PlainNumber(count) or nil
end

-- The pet's happiness, asked for as Blizzard's PetHappiness.lua does
local function AskHappiness()
    if not (C_PetInfo and C_PetInfo.GetPetHappiness) then
        return nil
    end
    local happiness = C_PetInfo.GetPetHappiness()
    return happiness
end

local function ReadHappiness()
    local _, isHunterPet = HasPetUI()
    return Plain(isHunterPet) and PlainNumber(AskHappiness()) or nil
end

-- Whether the Passive stance is the pet's active one as the client says it (it can be secret), and true if the pet bar has
-- that action at all
local function AskPassive()
    for index = 1, PET_ACTIONS do
        local name, _, _, isActive = GetPetActionInfo(index)
        if not IsSecret(name) and name == "PET_MODE_PASSIVE" then
            return isActive, true
        end
    end
    return nil, false
end

local function ReadPassive()
    local isActive, isThere = AskPassive()
    if not isThere then
        return nil
    end
    return Plain(isActive)
end

-- Ask how the pet stands; returns whether that is news
local function ReadPet()
    local status, hasPet, wasDead, happiness, isPassive = pet.status, pet.hasPet, pet.wasDead, pet.happiness, pet.isPassive
    local exists = Plain(UnitExists("pet"))
    local isDead = nil
    if exists then
        isDead = Plain(UnitIsDead("pet"))
    end
    ns.OnPetRead(pet, exists, isDead)
    if not pet.hasPet then
        pet.hasPet = (CountActivePets() or 0) > 0
    end
    pet.happiness, pet.isPassive = nil, nil
    if pet.status == "alive" then
        pet.happiness, pet.isPassive = ReadHappiness(), ReadPassive()
    end
    if pet.hasPet ~= hasPet or pet.wasDead ~= wasDead then
        SavePet()
    end
    return pet.status ~= status or pet.hasPet ~= hasPet or pet.wasDead ~= wasDead or pet.happiness ~= happiness
        or pet.isPassive ~= isPassive
end

--------------------------------------------------------------------------------
-- Ammo
--------------------------------------------------------------------------------

-- How much ammo is left, nil for a weapon that needs none and for a hidden answer. An empty slot is told by its missing
-- picture, as Blizzard's PaperDollFrame.lua does: its count alone was 1 in older clients
local function ReadAmmo()
    if not Plain(UnitUsesAmmo("player")) then
        return nil
    end
    local texture = GetInventoryItemTexture("player", AMMO_SLOT)
    if IsSecret(texture) then
        return nil
    elseif texture == nil then
        return 0
    end
    return PlainNumber(GetInventoryItemCount("player", AMMO_SLOT))
end

--------------------------------------------------------------------------------
-- When to read
--------------------------------------------------------------------------------

-- Read again; each returns whether the lines can be others now
local READS = {
    signs = function()
        local before = rangeSpell
        FindRangeSpell()
        if before and not rangeSpell then
            -- the client can deny a known spell for a moment (docs/forever-api-notes.md)
            C_Timer.After(ns.SPELLS_AGAIN, function()
                FindRangeSpell()
                ns.UpdateReminders()
            end)
        end
        return true
    end,
    tracking = function()
        tracking = ReadTracking()
        return true
    end,
    pet = ReadPet,
    ammo = function()
        local before = ammo
        ammo = ReadAmmo()
        return ammo ~= before
    end
}

local function RunQueue()
    isQueued = false
    local isNews = false
    for what in pairs(queued) do
        queued[what] = nil
        if wanted[what] and READS[what]() then
            isNews = true
        end
    end
    if isNews then
        ns.UpdateReminders()
    end
end

-- Read on the next frame, however many events ask for it
local function Queue(what)
    queued[what] = true
    if not isQueued then
        isQueued = true
        C_Timer.After(0, RunQueue)
    end
end

local function QueueAll()
    for what in pairs(wanted) do
        Queue(what)
    end
end

frame:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_SWING" then
        OnSwing(...)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local _, _, spellID = ...
        if not IsSecret(spellID) and ns.SHOT_SPELLS[spellID] then
            OnShot(ns.GetSpellName(spellID) or tostring(spellID))
        end
    elseif event == "UNIT_HEALTH" or event == "UNIT_FLAGS" then
        -- often in a fight: only a pet that died or was revived is news
        if Plain(UnitIsDead("pet")) ~= (pet.status == "dead") then
            Queue("pet")
        end
    elseif READ_OF[event] then
        Queue(READ_OF[event])
    else
        -- a loading screen, or other spells
        QueueAll()
    end
end)

-- Read from now on what these reminders go by, and nothing else
function ns.WatchReads(entries)
    local before = wanted
    wanted = {}
    for _, entry in ipairs(entries) do
        for _, what in ipairs(entry.reads or {}) do
            wanted[what] = true
        end
        delayOption = entry.sign and entry.combatDelay or delayOption
    end
    LoadPet()
    -- what nobody followed for a while is not known until it is read again
    if not before.pet then
        pet.status = "unknown"
    end
    tracking, ammo = before.tracking and tracking or nil, before.ammo and ammo or nil
    frame:UnregisterAllEvents()
    rangeClock:Hide()
    if next(wanted) == nil then
        return
    end
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("SPELLS_CHANGED")
    for what in pairs(wanted) do
        for key, value in pairs(EVENTS[what]) do
            if type(key) == "string" then
                frame:RegisterUnitEvent(key, value)
            else
                frame:RegisterEvent(value)
            end
        end
    end
    QueueAll()
end

-- Add what was read to the facts the checks go by (ReminderCore.lua), whose inCombat and hasEnemy are there already
function ns.AddReads(facts)
    facts.signs, facts.tracking, facts.pet, facts.ammo = signs, tracking, pet, ammo
    facts.isBattleground = wanted.tracking and Plain(AskBattleground()) or false
    facts.HasTalent = ns.HasTalent
    rangeClock:SetShown(wanted.signs and rangeSpell ~= nil and facts.inCombat and facts.hasEnemy or false)
end

--------------------------------------------------------------------------------
-- /fst debug reminders
--------------------------------------------------------------------------------

local function DescribeSign(series, what)
    return series.last and string_format("%.1f s ago (%s)", GetTime() - series.last, what) or "none yet"
end

local function DescribeTracking()
    if not (C_Minimap and C_Minimap.GetNumTrackingTypes) then
        return "the client has no list"
    end
    local count = C_Minimap.GetNumTrackingTypes()
    local parts, others = {}, 0
    for index = 1, PlainNumber(count) or 0 do
        local info = C_Minimap.GetTrackingInfo(index)
        if IsSecret(info) or type(info) ~= "table" then
            parts[#parts + 1] = string_format("%d: %s", index, Say(info))
        elseif IsSecret(info.type) or info.type == "spell" then
            parts[#parts + 1] = string_format("%s %s, active %s", Say(info.name), Say(info.spellID), Say(info.active))
        else
            others = others + 1
        end
    end
    return string_format("%s listed; %s%d that are no spell", Say(count), #parts > 0 and table_concat(parts, "; ") .. "; " or "",
        others)
end

local function DescribePet()
    return string_format("there %s, dead %s; so it is %s%s, %s", Say(UnitExists("pet")), Say(UnitIsDead("pet")), pet.status,
        pet.status == "none" and pet.wasDead and " and was dead" or "",
        pet.hasPet and "you have one" or "you had none so far")
end

local function DescribePassive()
    local isActive, isThere = AskPassive()
    return isThere and "active " .. Say(isActive) or "not on the pet bar"
end

-- What the client answers now to each read a reminder asks for: { label, value } each
function ns.DescribeReads()
    local list = {}
    local function Add(label, value)
        list[#list + 1] = { label, value }
    end
    if wanted.signs then
        Add("Last shot:", DescribeSign(signs.shots, lastShot))
        Add("Last sign of melee:", DescribeSign(signs.melee, lastMelee))
        Add("Target in range of Wing Clip:", rangeSpell and Say(AskRange()) or "you do not know Wing Clip")
    end
    if wanted.tracking then
        Add("Tracking:", DescribeTracking())
        Add("In a battleground:", Say(AskBattleground()))
    end
    if wanted.pet then
        local count = CountActivePets()
        Add("Your pet:", DescribePet())
        Add("Its happiness:", Say(AskHappiness()) .. " (1 unhappy, 2 content, 3 happy)")
        Add("Its Passive stance:", DescribePassive())
        Add("Pets the client lists:", count and tostring(count) or "no answer")
        for _, talent in ipairs(ns.DescribeTalents()) do
            Add(talent[1], talent[2])
        end
    end
    if wanted.ammo then
        Add("Ammo:", string_format("your weapon uses it %s, picture of the slot %s, count %s", Say(UnitUsesAmmo("player")),
            Say(GetInventoryItemTexture("player", AMMO_SLOT)), Say(GetInventoryItemCount("player", AMMO_SLOT))))
    end
    return list
end

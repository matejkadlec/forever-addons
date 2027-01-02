local _, ns = ...

-- What the reminders read from the client besides the player's buffs, each only while a reminder that is on asks for it
-- (its reads in reminders/): the shots and the signs of melee (FRV-864), the tracking, the pet and the ammo (FRV-865),
-- what is on the weapons (FRV-983) and in the bags (FRV-976), which demon is out (FRV-981), the cooldown of the
-- Soulstones (FRV-982), whether a shield is in the off hand (FRV-987), the roles in the group (FRV-1240) and the spells
-- that hit the player with the cooldown of his answer (FRV-1353). What it means is decided in ReminderChecks.lua. Every
-- answer is checked for a secret value before it is used; a hidden or missing one is nil there.

local CreateFrame = CreateFrame
local GetTime = GetTime
local ipairs = ipairs
local math_abs = math.abs
local next = next
local pairs = pairs
local pcall = pcall
local select = select
local string_format = string.format
local table_concat = table.concat
local table_sort = table.sort
local time = time
local tostring = tostring
local type = type

local IsSecret = ns.IsSecret

local SWING_TYPES = Enum and Enum.PlayerSwingType or {}
local MAIN_HAND_SWING, RANGED_SWING = SWING_TYPES.MainHand or 0, SWING_TYPES.Ranged or 2
-- How often the range of Wing Clip is asked for: the client tells no event for it
local RANGE_SECONDS = 0.25
local AMMO_SLOT = INVSLOT_AMMO or 0
-- How often the weapons are read in a fight while a coating on them has charges: whether each used one brings an event is
-- not known
local CHARGES_SECONDS = 1
local WEAPON_SLOTS = Enum and Enum.WeaponSlot or {}
local HANDS = {
    { key = "main", name = "Main hand", slot = WEAPON_SLOTS.MainHand or 0 },
    { key = "off", name = "Off hand", slot = WEAPON_SLOTS.OffHand or 1 }
}
local ENCHANT_TYPES = Enum and Enum.ItemEnchantType or {}
local IMBUE = ENCHANT_TYPES.Imbue or 3
local WEAPON_CLASS = Enum and Enum.ItemClass and Enum.ItemClass.Weapon or 2
local FISHING_POLE = Enum and Enum.ItemWeaponSubclass and Enum.ItemWeaponSubclass.Fishingpole or 20
local PET_ACTIONS = NUM_PET_ACTION_SLOTS or 10
local MANA = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
-- The nameplates the client can show (UnitTokenType)
local NAMEPLATES = 40

-- The events each read listens to, those of a unit with the unit
local EVENTS = {
    signs = { "PLAYER_SWING", UNIT_SPELLCAST_SUCCEEDED = "player" },
    tracking = { "MINIMAP_UPDATE_TRACKING" },
    -- the pet's health is never read: a change of it only says when to ask again whether the pet is dead
    pet = { "PET_BAR_UPDATE", "PET_UI_UPDATE", "UNIT_HAPPINESS", UNIT_PET = "player", UNIT_FLAGS = "pet", UNIT_HEALTH = "pet" },
    ammo = { "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", UNIT_INVENTORY_CHANGED = "player" },
    -- the last one: the client hides or shows from now on
    weapon = { "WEAPON_ENCHANT_CHANGED", "WEAPON_SLOT_CHANGED", "PLAYER_EQUIPMENT_CHANGED", UNIT_INVENTORY_CHANGED = "player",
        "ADDON_RESTRICTION_STATE_CHANGED" },
    -- the last one: an item's name is loaded
    items = { "BAG_UPDATE_DELAYED", "ITEM_DATA_LOAD_RESULT" },
    soulstone = { "BAG_UPDATE_COOLDOWN", "ITEM_DATA_LOAD_RESULT" },
    shield = { "PLAYER_EQUIPMENT_CHANGED" },
    -- a member comes, goes, gets another role, goes offline; the last one as above
    group = { "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "ROLE_CHANGED_INFORM", "UNIT_CONNECTION",
        "ADDON_RESTRICTION_STATE_CHANGED" },
    spellHits = { "SPELL_UPDATE_COOLDOWN", "PLAYER_DEAD", UNIT_COMBAT = "player" }
}
-- [event] = the reads that listen to it
local READS_OF = {}
for what, events in pairs(EVENTS) do
    for key, value in pairs(events) do
        local event = type(key) == "string" and key or value
        READS_OF[event] = READS_OF[event] or {}
        READS_OF[event][#READS_OF[event] + 1] = what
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
local weapons, weaponsAt = nil, 0 -- what is on the weapons, for the check "weapon", and when that was read last
local itemIDs = {}            -- [item ID] = true for those the reminders that are on count
local items, itemsAtStart = nil, nil -- [item ID] = its count in the bags (nil: hidden), and the same before this fight
local itemNames = {}          -- [item ID] = its name in the client's language
local isLoadAsked = {}        -- [item ID] = true once the client was asked to load it
local soulstone = nil         -- the soulstone field of the reminder that goes by it
local stone = {}              -- what is known of the one in use, as ns.GetSoulstoneEnd takes it
local shield = nil            -- whether one is worn and since when that is known, as the check "shield" takes it
local group = nil             -- the player and the others of the group, as ns.HasOtherTank takes it, nil until it was read
local membersBefore = {}      -- [GUID or unit] = that member as it was read last
local weaponEvent, weaponEventAt = nil, nil -- the last event about them, for /fst debug reminders
local spellHitAt = nil        -- when a spell hit the player last, by an enemy that can have mana
local lastHit = nil           -- the last UNIT_COMBAT of the player and what it was taken for, for /fst debug reminders
local answers = {}            -- [spell ID] = true for the spells of the reminders that answer a hit
local isOnCooldown = {}       -- [spell ID] = whether the cooldown that runs is its own, as the last event about it told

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

-- What this character remembers between two sessions (saved per character), for writing into it
local function GetSaved()
    if type(ForeverSpellTimersCharacter) ~= "table" then
        ForeverSpellTimersCharacter = {}
    end
    return ForeverSpellTimersCharacter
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
    local saved = GetSaved()
    saved.hasPet, saved.isPetDead = pet.hasPet, pet.wasDead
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

-- The pet's GUID, nil while the client hides it
local function ReadPetGUID()
    local guid = UnitGUID("pet")
    return not IsSecret(guid) and type(guid) == "string" and guid or nil
end

-- Ask how the pet stands; returns whether that is news
local function ReadPet()
    local status, hasPet, wasDead, happiness, isPassive = pet.status, pet.hasPet, pet.wasDead, pet.happiness, pet.isPassive
    local demon = pet.demon
    local exists = Plain(UnitExists("pet"))
    local isDead = nil
    if exists then
        isDead = Plain(UnitIsDead("pet"))
    end
    ns.OnPetRead(pet, exists, isDead)
    local isOther = ns.OnDemonRead(pet, status, exists and ReadPetGUID() or nil, GetTime())
    if isOther then
        ns.OnPetChange()
    end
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
        or pet.isPassive ~= isPassive or pet.demon ~= demon or isOther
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
-- The weapons
--------------------------------------------------------------------------------

-- A table whose fields can be read
local function IsPlainTable(value)
    return not IsSecret(value) and type(value) == "table" and not (issecrettable and issecrettable(value))
end

-- What the client lists on a weapon: WeaponEnchantInfo tables, whose values can still be secret; nil when it does not tell
local function AskEnchants(slot)
    local ok, list = pcall(C_Item.GetWeaponEnchantInfo, slot)
    if not ok or not IsPlainTable(list) then
        return nil
    end
    for _, info in pairs(list) do
        if not IsPlainTable(info) then
            return nil
        end
    end
    return list
end

-- The same in the form the check "weapon" takes; nil when anything of it is hidden, for a hidden enchant may be the coating
local function ReadEnchants(slot, now)
    local list = AskEnchants(slot)
    if not list then
        return nil
    end
    local enchants = {}
    for _, info in pairs(list) do
        local hasEnchant = Plain(info.hasEnchant)
        if hasEnchant then
            local id, timeLeft, charges = PlainNumber(info.enchantID), PlainNumber(info.timeLeft), PlainNumber(info.charges)
            local icon = PlainNumber(info.enchantIconID)
            if not (id and timeLeft and charges and icon) or IsSecret(info.enchantType) then
                return nil
            end
            enchants[#enchants + 1] = { id = id, isImbue = info.enchantType == IMBUE,
                expires = timeLeft > 0 and now + timeLeft / 1000 or nil, charges = charges > 0 and charges or nil,
                icon = icon > 0 and icon or nil }
        elseif hasEnchant == nil then
            return nil
        end
    end
    return enchants
end

-- Whether a hand holds a weapon to coat, nil when the client does not tell: a fishing pole, a shield or a book is none
local COUNTS = {
    main = function()
        local itemID = GetInventoryItemID("player", INVSLOT_MAINHAND or 16)
        if IsSecret(itemID) then
            return nil
        elseif itemID == nil then
            return false
        end
        local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
        classID, subClassID = PlainNumber(classID), PlainNumber(subClassID)
        if not (classID and subClassID) then
            return nil
        end
        return classID == WEAPON_CLASS and subClassID ~= FISHING_POLE
    end,
    off = function()
        if not (C_PaperDollInfo and C_PaperDollInfo.OffhandHasWeapon) then
            return nil
        end
        return Plain(C_PaperDollInfo.OffhandHasWeapon())
    end
}

local function ReadWeapons()
    weaponsAt = GetTime()
    weapons = {}
    for _, hand in ipairs(HANDS) do
        weapons[hand.key] = { counts = COUNTS[hand.key](), enchants = ReadEnchants(hand.slot, weaponsAt) }
    end
end

-- True if something on the weapons has charges
local function HasCharges()
    for _, hand in pairs(weapons or {}) do
        for _, enchant in ipairs(hand.enchants or {}) do
            if enchant.charges then
                return true
            end
        end
    end
    return false
end

--------------------------------------------------------------------------------
-- The shield
--------------------------------------------------------------------------------

-- What the client says about a shield in the off hand: true, false, nil or a secret value
local function AskShield()
    if not (C_PaperDollInfo and C_PaperDollInfo.OffhandHasShield) then
        return nil
    end
    local ok, hasShield = pcall(C_PaperDollInfo.OffhandHasShield)
    if not ok then
        return nil
    end
    return hasShield
end

-- Ask for it; returns whether that is news. No answer is not known, never "none"
local function ReadShield()
    local isWorn = AskShield()
    if IsSecret(isWorn) or type(isWorn) ~= "boolean" then
        isWorn = nil
    end
    if shield and shield.isWorn == isWorn then
        return false
    end
    shield = { isWorn = isWorn, since = GetTime() }
    return true
end

--------------------------------------------------------------------------------
-- The roles in the group
--------------------------------------------------------------------------------

-- A text of the client, nil for a hidden one or none
local function PlainText(value)
    return not IsSecret(value) and type(value) == "string" and value or nil
end

-- The units of the others in the group; in a raid the player is one of them
local function ListGroupUnits()
    local isRaid, units = Plain(IsInRaid()), {}
    for index = 1, (PlainNumber(GetNumGroupMembers()) or 0) - (isRaid and 0 or 1) do
        units[index] = (isRaid and "raid" or "party") .. index
    end
    return units
end

-- One member as ns.HasOtherTank takes it; what the client hides now stays as it was read last. A unit is another member once
-- somebody left, so the GUID says whose answers those were
local function ReadMember(unit)
    local before = membersBefore[unit]
    local guid = PlainText(UnitGUID(unit)) or before and before.guid
    if guid then
        before = membersBefore[guid]
    end
    local _, class = UnitClass(unit)
    return {
        unit = unit, guid = guid,
        role = PlainText(UnitGroupRolesAssigned(unit)) or before and before.role,
        class = PlainText(class) or before and before.class,
        isOnline = Plain(UnitIsConnected(unit)) ~= false
    }
end

local function ReadGroup()
    group = { player = ReadMember("player"), others = {} }
    local members = { player = group.player }
    for _, unit in ipairs(ListGroupUnits()) do
        local member = ReadMember(unit)
        members[unit] = member
        if member.guid then
            members[member.guid] = member
        end
        if not member.guid or member.guid ~= group.player.guid then
            group.others[#group.others + 1] = member
        end
    end
    if group.player.guid then
        members[group.player.guid] = group.player
    end
    membersBefore = members
end

--------------------------------------------------------------------------------
-- The spells that hit the player, and his answer
--------------------------------------------------------------------------------

-- Whether a unit can have mana, nil when the client does not tell. A mob without any can still name mana as its power, so
-- its maximum comes first
local function ReadHasMana(unit)
    local ok, maximum = pcall(UnitPowerMax, unit, MANA)
    maximum = ok and PlainNumber(maximum) or nil
    if maximum then
        return maximum > 0
    end
    local isTold, kind = pcall(UnitPowerType, unit)
    kind = isTold and PlainNumber(kind) or nil
    if kind then
        return kind == MANA
    end
    return nil
end

-- True for a living unit the player can attack; one whose answers are hidden can be one
local function IsEnemy(unit)
    return Plain(UnitExists(unit)) == true and Plain(UnitCanAttack("player", unit)) ~= false and Plain(UnitIsDead(unit)) ~= true
end

-- Who can have cast the spell, as ns.MayHaveMana takes it: the target, its target and the nameplates of enemies in a fight
local function ReadEnemies()
    local enemies = {}
    local function Add(unit)
        enemies[#enemies + 1] = { unit = unit, hasMana = ReadHasMana(unit) }
    end
    for _, unit in ipairs({ "target", "targettarget" }) do
        if IsEnemy(unit) then
            Add(unit)
        end
    end
    for index = 1, NAMEPLATES do
        local unit = "nameplate" .. index
        if IsEnemy(unit) and Plain(UnitAffectingCombat(unit)) ~= false then
            Add(unit)
        end
    end
    return enemies
end

-- UNIT_COMBAT of the player. Its amount can be secret and is never touched
local function OnPlayerHit(action, flagText, schoolMask)
    local verdict = "no hit by a spell"
    if IsSecret(action) or IsSecret(flagText) or not PlainNumber(schoolMask) then
        verdict = "hidden"
    elseif ns.IsSpellHit(action, flagText, schoolMask) then
        verdict = "a spell, but no enemy has mana"
        if ns.MayHaveMana(ReadEnemies()) then
            verdict, spellHitAt = "a spell", GetTime()
            ns.UpdateReminders()
        end
    end
    lastHit = { action = action, flagText = flagText, schoolMask = schoolMask, verdict = verdict, at = GetTime() }
end

-- What the client says about a spell's cooldown: whether one runs, and whether that is only the global one; nil each while it
-- does not tell. Both are never secret, other fields of the answer can be
local function AskCooldown(spellID)
    local ok, isActive, isGlobal = pcall(function()
        local info = C_Spell.GetSpellCooldown(spellID)
        return info.isActive, info.isOnGCD
    end)
    if not ok then
        return nil, nil
    end
    return Plain(isActive), Plain(isGlobal)
end

-- SPELL_UPDATE_COOLDOWN: only now the client can be trusted about the global cooldown (SpellSharedDocumentation.lua)
local function OnCooldownEvent()
    local isNews = false
    for spellID in pairs(answers) do
        local isActive, isGlobal = AskCooldown(spellID)
        local isOwn = nil
        if isActive ~= nil then
            isOwn = isActive and not isGlobal
        end
        isNews = isNews or isOnCooldown[spellID] ~= isOwn
        isOnCooldown[spellID] = isOwn
    end
    if isNews and spellHitAt then
        ns.UpdateReminders()
    end
end

-- Whether a spell is off cooldown, the global one aside, and there is mana for it; nil when the client does not tell
local function IsSpellReady(spellID)
    local isActive = AskCooldown(spellID)
    if isActive == nil or isActive and isOnCooldown[spellID] == nil then
        return nil
    elseif isActive and isOnCooldown[spellID] then
        return false
    end
    local ok, _, isShort = pcall(C_Spell.IsSpellUsable, spellID)
    if not ok or IsSecret(isShort) then
        return nil
    end
    return not isShort
end

--------------------------------------------------------------------------------
-- The items in the bags
--------------------------------------------------------------------------------

-- How many of an item are in the bags, as the client says it: without the bank, charges, the reagent and account bank
local function AskItemCount(itemID)
    return C_Item.GetItemCount(itemID, false, false, false, false)
end

local function ReadItems()
    items = {}
    for itemID in pairs(itemIDs) do
        items[itemID] = PlainNumber(AskItemCount(itemID))
    end
end

-- Ask the client once to load an item's data; ITEM_DATA_LOAD_RESULT tells when it is there
local function AskToLoad(itemID)
    if not isLoadAsked[itemID] then
        isLoadAsked[itemID] = true
        C_Item.RequestLoadItemDataByID(itemID)
    end
end

-- Name of an item in the client's language, nil until the client has loaded it: it is asked for once, and the lines are
-- looked at again when it is there
function ns.GetItemName(itemID)
    if not itemNames[itemID] then
        local name = C_Item.GetItemNameByID(itemID)
        if not IsSecret(name) and type(name) == "string" and name ~= "" then
            itemNames[itemID] = name
        else
            AskToLoad(itemID)
        end
    end
    return itemNames[itemID]
end

--------------------------------------------------------------------------------
-- The Soulstone
--------------------------------------------------------------------------------

-- The cooldowns of the Soulstones in the form ns.ReadSoulstoneEnd takes. The one that was used is not in the bags any more,
-- and an item the client has not loaded may have no cooldown only for that reason
local function ReadCooldowns()
    local list = {}
    for index, itemID in ipairs(soulstone.items) do
        local start, duration = C_Item.GetItemCooldown(itemID)
        local isLoaded = Plain(C_Item.IsItemDataCachedByID(itemID))
        if isLoaded == false then
            AskToLoad(itemID)
        end
        list[index] = { start = PlainNumber(start), duration = PlainNumber(duration), isLoaded = isLoaded }
    end
    return list
end

-- Ask for the cooldown; what was read before stays while the client does not tell. Returns whether that is news
local function ReadSoulstone()
    local before, ends = stone.readUntil, ns.ReadSoulstoneEnd(ReadCooldowns(), soulstone.seconds, GetTime())
    if not ends then
        return false
    end
    stone.readUntil = ends
    return not before or math_abs(ends - before) > 1
end

--------------------------------------------------------------------------------
-- The player's casts
--------------------------------------------------------------------------------

-- The player cast a spell: he used a Soulstone, or summoned or subjugated a demon. Returns whether the lines can be others now
function ns.NoteCast(spellID)
    local isNews = false
    if wanted.soulstone and soulstone.uses[spellID] then
        stone.usedUntil, isNews = GetTime() + soulstone.seconds, true
        -- the client's clock is another one after the computer's next start
        GetSaved().soulstoneUntil = time() + soulstone.seconds
    end
    local demon = ns.FindSummonedDemon(spellID)
    if wanted.pet and (demon or ns.SUBJUGATE_SPELLS[spellID]) then
        ns.OnDemonCast(pet, demon, GetTime())
        isNews = true
    end
    return isNews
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
    end,
    weapon = function()
        ReadWeapons()
        return true
    end,
    items = function()
        ReadItems()
        return true
    end,
    soulstone = ReadSoulstone,
    shield = ReadShield,
    group = function()
        ReadGroup()
        return true
    end,
    -- only its events tell
    spellHits = function()
        return false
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
    elseif event == "UNIT_COMBAT" then
        local _, action, flagText, _, schoolMask = ...
        OnPlayerHit(action, flagText, schoolMask)
    elseif event == "SPELL_UPDATE_COOLDOWN" then
        OnCooldownEvent()
    elseif event == "PLAYER_DEAD" then
        spellHitAt = nil
        ns.UpdateReminders()
    elseif event == "UNIT_HEALTH" or event == "UNIT_FLAGS" then
        -- often in a fight: only a pet that died or was revived is news
        if Plain(UnitIsDead("pet")) ~= (pet.status == "dead") then
            Queue("pet")
        end
    elseif event == "ITEM_DATA_LOAD_RESULT" then
        -- it comes for every item anything loads
        local itemID = ...
        if IsSecret(itemID) then
            return
        elseif itemIDs[itemID] then
            Queue("items")
        elseif wanted.soulstone and isLoadAsked[itemID] then
            Queue("soulstone")
        end
    elseif READS_OF[event] then
        for _, what in ipairs(READS_OF[event]) do
            if wanted[what] then
                Queue(what)
                if what == "weapon" then
                    weaponEvent, weaponEventAt = event, GetTime()
                end
            end
        end
    else
        -- a loading screen, or other spells
        QueueAll()
    end
end)

-- Read from now on what these reminders go by, and nothing else
function ns.WatchReads(entries)
    local before = wanted
    wanted, itemIDs, answers = {}, {}, {}
    for _, entry in ipairs(entries) do
        for _, what in ipairs(entry.reads or {}) do
            wanted[what] = true
        end
        for _, itemID in ipairs(entry.items or {}) do
            itemIDs[itemID] = true
        end
        for _, spell in ipairs(entry.reaction and entry.spells or {}) do
            for _, spellID in ipairs(spell.ids) do
                answers[spellID] = true
            end
        end
        delayOption = entry.sign and entry.combatDelay or delayOption
        soulstone = entry.soulstone or soulstone
    end
    LoadPet()
    -- what nobody followed for a while is not known until it is read again
    if not before.pet then
        pet.status = "unknown"
    end
    tracking, ammo = before.tracking and tracking or nil, before.ammo and ammo or nil
    weapons = before.weapon and weapons or nil
    items, itemsAtStart = before.items and items or nil, before.items and itemsAtStart or nil
    stone = before.soulstone and stone or {}
    shield = before.shield and shield or nil
    group, membersBefore = before.group and group or nil, before.group and membersBefore or {}
    if not before.spellHits then
        spellHitAt, lastHit, isOnCooldown = nil, nil, {}
    end
    if wanted.soulstone and not stone.usedUntil and type(ForeverSpellTimersCharacter) == "table" then
        stone.usedUntil = ns.RestoreSoulstoneEnd(ForeverSpellTimersCharacter.soulstoneUntil, soulstone.seconds, time(),
            GetTime())
    end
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

-- Add what was read to the facts the checks go by (ReminderCore.lua), whose inCombat and hasEnemy are there already.
-- Returns when to ask again by time alone, nil for never
function ns.AddReads(facts)
    local readsAgainAt = nil
    if wanted.weapon and facts.inCombat and HasCharges() then
        if facts.now >= weaponsAt + CHARGES_SECONDS then
            ReadWeapons()
        end
        readsAgainAt = weaponsAt + CHARGES_SECONDS
    end
    if not facts.inCombat then
        -- every read out of a fight comes by here, so in one this stays what was read last before it
        itemsAtStart = items
    end
    facts.signs, facts.tracking, facts.pet, facts.ammo, facts.weapons = signs, tracking, pet, ammo, weapons
    facts.items, facts.itemsAtStart, facts.soulstone, facts.shield = items, itemsAtStart, stone, shield
    facts.group = group
    facts.spellHitAt, facts.IsSpellReady = spellHitAt, IsSpellReady
    facts.isBattleground = wanted.tracking and Plain(AskBattleground()) or false
    facts.HasTalent = ns.HasTalent
    rangeClock:SetShown(wanted.signs and rangeSpell ~= nil and facts.inCombat and facts.hasEnemy or false)
    return readsAgainAt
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

-- The name of an enum's value: "ContextuallySecret"
function ns.NameOfValue(enum, value)
    if not IsSecret(value) then
        for name, number in pairs(enum or {}) do
            if number == value then
                return name
            end
        end
    end
    return Say(value)
end

-- One enchant: "Temporary 625 (Instant Poison), 1200 of 1800 s, 180 of 250 charges"
local function DescribeEnchant(info)
    local id, timeLeft = PlainNumber(info.enchantID), PlainNumber(info.timeLeft)
    local family, rank = ns.FindCoatingFamily(id)
    local full = family and family.charges and family.charges[rank]
    return string_format("%s %s%s, %s%s s, %s%s charges, picture %s", ns.NameOfValue(ENCHANT_TYPES, info.enchantType),
        Say(info.enchantID), family and " (" .. (ns.GetSpellName(family.spellID) or family.name) .. ")" or "",
        timeLeft and string_format("%.0f", timeLeft / 1000) or Say(info.timeLeft), family and " of " .. family.duration or "",
        Say(info.charges), full and " of " .. full or "", Say(info.enchantIconID))
end

local function DescribeEnchants(slot)
    local list = AskEnchants(slot)
    if not list then
        return "what is on it is hidden"
    end
    local parts = {}
    for _, info in pairs(list) do
        if Plain(info.hasEnchant) == false then
            parts[#parts + 1] = "an empty entry"
        else
            parts[#parts + 1] = DescribeEnchant(info)
        end
    end
    return #parts > 0 and table_concat(parts, "; ") or "nothing on it"
end

-- What the client says about the weapons now, for every class: { label, value } each
function ns.DescribeWeapons()
    local list = {}
    for _, hand in ipairs(HANDS) do
        local counts = COUNTS[hand.key]()
        list[#list + 1] = { hand.name .. ":", string_format("%s, %s", counts and "a weapon to coat"
            or counts == nil and "hidden whether it is a weapon" or "no weapon to coat", DescribeEnchants(hand.slot)) }
    end
    if wanted.weapon then
        list[#list + 1] = { "Last event about your weapons:", weaponEvent
            and string_format("%s, %.1f s ago", weaponEvent, GetTime() - weaponEventAt) or "none yet" }
    end
    return list
end

-- What the client says now about the items of these reminders, on or not: { label, value } each; knows: as state.lastKnows
function ns.DescribeItems(entries, knows)
    local list = {}
    for _, entry in ipairs(entries) do
        if entry.items then
            local parts = {}
            for index, itemID in ipairs(entry.items) do
                parts[index] = string_format("%d: %s", itemID, Say(AskItemCount(itemID)))
            end
            local best = entry.bestOnly and ns.FindBestItem(entry, knows)
            local counted = best and "; only " .. entry.items[best] .. " counts" or ""
            local before = entry.quietWhenUsed and ns.IsInCombat()
                and "; before this fight " .. (ns.CountItems(entry, itemsAtStart, knows) or "unknown") or ""
            list[#list + 1] = { entry.name .. ", in your bags:", table_concat(parts, ", ") .. counted .. before }
        end
    end
    return list
end

-- What the client says about each Soulstone's cooldown ("5232: 0, 0, loaded true"), and what follows from it
local function DescribeSoulstone()
    local parts, now = {}, GetTime()
    for index, itemID in ipairs(soulstone.items) do
        local start, duration = C_Item.GetItemCooldown(itemID)
        parts[index] = string_format("%d: %s, %s, loaded %s", itemID, Say(start), Say(duration),
            Say(C_Item.IsItemDataCachedByID(itemID)))
    end
    local ends = ns.GetSoulstoneEnd(stone, now)
    return string_format("%s; your last use %s; so %s", table_concat(parts, "; "),
        stone.usedUntil and string_format("%.0f s ago", now - stone.usedUntil + soulstone.seconds) or "not seen",
        ends == nil and "nobody knows whether one is in use" or ends == 0 and "none is in use"
            or string_format("one is in use for %.0f s", ends - now))
end

-- What the client says about each member's role ("raid2: TANK, WARRIOR, online true"), and what follows from the last read
local function DescribeGroup()
    local parts = {}
    local function Add(unit)
        parts[#parts + 1] = string_format("%s: %s, %s, online %s", unit, Say(UnitGroupRolesAssigned(unit)),
            Say((select(2, UnitClass(unit)))), Say(UnitIsConnected(unit)))
    end
    Add("player")
    for _, unit in ipairs(ListGroupUnits()) do
        Add(unit)
    end
    local hasTank = group and ns.HasOtherTank(group, ns.GetConditionState().instanceType)
    return table_concat(parts, "; ") .. (hasTank and "; so somebody else tanks" or "; so nobody else tanks")
end

-- The last UNIT_COMBAT: "WOUND, flag '', school 16, 2.0 s ago: a spell"
local function DescribeHit()
    return lastHit and string_format("%s, flag '%s', school %s, %.1f s ago: %s", Say(lastHit.action), Say(lastHit.flagText),
        Say(lastHit.schoolMask), GetTime() - lastHit.at, lastHit.verdict) or "none yet"
end

-- The enemies that count now: "target: mana true; nameplate3: mana unknown"
local function DescribeEnemies()
    local parts = {}
    for index, enemy in ipairs(ReadEnemies()) do
        parts[index] = string_format("%s: mana %s", enemy.unit, enemy.hasMana == nil and "unknown" or tostring(enemy.hasMana))
    end
    return #parts > 0 and table_concat(parts, "; ") or "none seen"
end

-- The cooldown of each answer the character knows: "13896: active true, global false, ready false"
local function DescribeAnswers()
    local parts = {}
    for spellID in pairs(answers) do
        if ns.IsKnown(spellID) then
            local isActive, isGlobal = AskCooldown(spellID)
            parts[#parts + 1] = string_format("%s %d: active %s, global %s, ready %s", ns.GetSpellName(spellID) or "?", spellID,
                tostring(isActive), tostring(isGlobal), tostring(IsSpellReady(spellID)))
        end
    end
    table_sort(parts)
    return #parts > 0 and table_concat(parts, "; ") or "you know none"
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
        Add("Its GUID:", string_format("%s; so it is %s", Say(UnitGUID("pet")), pet.demon or "no demon known here"))
        Add("Its happiness:", Say(AskHappiness()) .. " (1 unhappy, 2 content, 3 happy)")
        Add("Its Passive stance:", DescribePassive())
        Add("Pets the client lists:", count and tostring(count) or "no answer")
    end
    for _, talent in ipairs(ns.DescribeTalents()) do
        Add(talent[1], talent[2])
    end
    if wanted.soulstone then
        Add("Cooldown of your Soulstones:", DescribeSoulstone())
    end
    if wanted.shield then
        Add("Shield in your off hand:", Say(AskShield()))
    end
    if wanted.group then
        Add("Roles in your group:", DescribeGroup())
    end
    if wanted.spellHits then
        Add("Last hit on you:", DescribeHit())
        Add("Enemies who can have cast it:", DescribeEnemies())
        Add("Your answer to a spell:", DescribeAnswers())
    end
    if wanted.ammo then
        Add("Ammo:", string_format("your weapon uses it %s, picture of the slot %s, count %s", Say(UnitUsesAmmo("player")),
            Say(GetInventoryItemTexture("player", AMMO_SLOT)), Say(GetInventoryItemCount("player", AMMO_SLOT))))
    end
    return list
end

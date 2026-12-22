local _, ns = ...

-- The Unsealed Wrath helper: what to do next in the seal cycle, as one text with the seal's icon above the seal bar.
-- This file holds its frame and its game calls (talent, weapon, swings, Echo buffs); what the next step is gets
-- decided in SealCycle.lua, its text and settings are in SealTexts.lua, the icon, fonts and effects in TextEffects.lua

-- Cache frequently used functions
local print = print
local select = select
local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
local math_max = math.max
local string_format = string.format
local CreateFrame = CreateFrame
local GetTime = GetTime
local UnitClass = UnitClass

local IsSecret = ns.IsSecret

local SEALS_KEY = "paladinSeals" -- the Seals entry of Spells.lua
ns.SEALS_KEY = SEALS_KEY
local MAIN_HAND_SLOT = INVSLOT_MAINHAND or 16
local MAIN_HAND_SWING = Enum and Enum.PlayerSwingType and Enum.PlayerSwingType.MainHand or 0
local PHYSICAL = Enum and Enum.Damageclass and Enum.Damageclass.MaskPhysical or 1
-- A weapon's tooltip can come in later than the weapon: tries, one second apart
local WEAPON_TRIES = 10
-- Between the bars and the text
local GAP = 4

local helper = CreateFrame("Frame", "ForeverSpellTimersSealHelper", UIParent)
helper:SetFrameStrata("MEDIUM")
helper:Hide()

local styledText = ns.CreateStyledText(helper)
helper.line, helper.icon = styledText.line, styledText.icon
-- What stands there now: the text (false when it has to be set again) and the seal of the icon
local shownLine, shownSeal = nil, nil
local helperHeight = 0

local cycle = ns.NewSealCycle()
local isPaladin = false
local hasTalent = false
local inCombat = false
local weaponSpeed = nil
local weaponUnread = false -- a weapon is there but its speed could not be read yet
local weaponCheck = 0 -- number of the newest check, older retries stop
local pair = nil
local isEchoRead = false -- the last look at the Echo buffs gave their stacks
local echoSource = "not read yet" -- for /fst debug: where the stacks come from
local lastHit, lastSchool = "none", "-" -- for /fst debug: the last hit on the target that the client told

--------------------------------------------------------------------------------
-- What the client tells
--------------------------------------------------------------------------------

-- True for a table whose fields the client shows
local function IsReadableTable(value)
    return not IsSecret(value) and type(value) == "table" and not (issecrettable and issecrettable(value))
end

-- True while the character has the talent (it comes and goes with a respec or the other spec)
local function ReadTalent()
    local known = C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(ns.UNSEALED_WRATH)
    return not IsSecret(known) and known == true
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
    for key, seal in pairs(ns.CYCLE_SEALS) do
        -- a hidden buff reads like one that is not there, so ask first
        local isHidden = C_Secrets.ShouldSpellAuraBeSecret(seal.echo)
        if IsSecret(isHidden) or isHidden then
            return nil
        end
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, seal.echo)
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

-- The running seal, nil without one
local function GetActiveSeal(now)
    for _, timer in ipairs(ns.state.timers) do
        if timer.entry.key == SEALS_KEY and not timer.isTest and timer.expires > now then
            return ns.SealKey(timer.spellID)
        end
    end
    return nil
end

--------------------------------------------------------------------------------
-- The display
--------------------------------------------------------------------------------

-- True if the settings ask for the helper
local function IsWanted()
    local db = ns.GetDB()
    return isPaladin and db.enabled and db.unsealedWrath
end

-- True if there is a cycle to help with
local function IsAvailable()
    return IsWanted() and hasTalent and pair ~= nil
end

-- The text to show, its kind and its seal, nil for nothing
local function GetText()
    if not IsAvailable() then
        return nil
    end
    local now = GetTime()
    local activeSeal = GetActiveSeal(now)
    local step
    if inCombat then
        step = ns.NextSealStep(cycle, pair, activeSeal, now, weaponSpeed)
    elseif (ns.GetDB().wrathHelper.preCast and not activeSeal) or ns.IsEditModeShown() then
        -- in Edit Mode as a sample to see and to drag
        step = { action = "start", seal = pair.stack }
    else
        return nil
    end
    local seal = ns.CYCLE_SEALS[step.seal]
    local line, kind = ns.DescribeSealStep(step, ns.GetSpellName(seal.spellIDs[1]) or seal.name, inCombat)
    return line, kind, seal
end

-- Show the next step or hide the helper
function ns.UpdateSealHelper()
    local line, kind, seal = GetText()
    if line == shownLine and seal == shownSeal then
        return
    end
    shownLine, shownSeal = line, seal
    if not line then
        styledText:Stop()
        helper:Hide()
        return
    end
    local db = ns.GetDB()
    local style = db.wrathHelper[kind]
    local size = ns.SealIconSize(db.height, style.size)
    helperHeight = size + 4
    helper:SetHeight(helperHeight)
    helper:Show()
    styledText:Show(line, style, db.wrathHelper.showIcon
        and { texture = ns.GetSpellIcon(seal.spellIDs[1], seal), size = size, isCast = kind == "cast" } or nil)
end

-- Set the text again after its look changed
local function Restyle()
    shownLine = false
    ns.UpdateSealHelper()
end

-- The center of the place above the bars, as an offset from the screen center like the bars' own position
local function GetPlaceAboveBars(db)
    local height = ns.SealIconSize(db.height, db.wrathHelper.cast.size) + 4
    return db.x, ns.NormalizePosition(db.y + (ns.barsHeight + height) / 2 + GAP) or db.y
end

-- Follow the bars' size and stand above them, or at a place of its own (FRV-845); the bars' frame keeps its place while
-- it is hidden, so the helper stays above it
function ns.LayoutSealHelper()
    local db = ns.GetDB()
    local settings = db.wrathHelper
    helper:SetWidth(db.width)
    helper:ClearAllPoints()
    if settings.withBar then
        helper:SetPoint("BOTTOM", ns.container, "TOP", 0, GAP)
    else
        if not settings.x then
            -- never moved: it stays where it was with the bars
            settings.x, settings.y = GetPlaceAboveBars(db)
        end
        -- by its center: the height follows the kind of text
        helper:SetPoint("CENTER", UIParent, "CENTER", settings.x, settings.y)
    end
    Restyle()
end

local mover = ns.CreateMover(helper, "ForeverSpellTimersSealHelperOverlay", "Unsealed Wrath", function(x, y)
    local settings = ns.GetDB().wrathHelper
    settings.x = x or settings.x
    settings.y = y or settings.y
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
local COMBAT_EVENTS = { "PLAYER_SWING", "PLAYER_REGEN_DISABLED", "PLAYER_DEAD", "ADDON_RESTRICTION_STATE_CHANGED" }

-- Take the stacks from the buffs if the client shows them; returns whether it did
local function TakeEchoes(now)
    local echoes = ReadEchoes()
    isEchoRead = echoes ~= nil and ns.SetEchoes(cycle, echoes, now, inCombat)
    echoSource = isEchoRead and "read from the buff"
        or echoes and "counted, the client shows no buff" or "counted, the client hides the buff"
    return isEchoRead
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
        helper:RegisterUnitEvent("UNIT_COMBAT", "target")
        helper:RegisterUnitEvent("UNIT_AURA", "player")
    else
        helper:UnregisterEvent("UNIT_COMBAT")
        helper:UnregisterEvent("UNIT_AURA")
    end
end

-- Bring the events and the display in step after the talent, the weapon or a setting changed
local function Apply()
    RefreshEvents()
    if IsAvailable() then
        -- the fight's start and end are not followed while there is nothing to help with
        inCombat = InCombatLockdown() == true
        QueueEchoRead()
    end
    Restyle()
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
    pair = ns.PickSealPair(speed)
    return pair ~= hadPair
end

-- Follow the settings, the talent and the weapon (login, a changed setting)
function ns.RefreshSealHelper()
    isPaladin = select(2, UnitClass("player")) == "PALADIN"
    hasTalent = isPaladin and ReadTalent()
    if IsWanted() then
        CheckWeapon(WEAPON_TRIES)
    end
    Apply()
end

-- Count the last swing once its time for an outcome is over
local function SettleSwing()
    local now = GetTime()
    if TakeEchoes(now) then
        -- the buffs already say what the swing did
        cycle.pending = nil
    else
        ns.SettleSwing(cycle, now)
    end
    ns.UpdateSealHelper()
end

-- Count a swing that is known to have landed at once; a buff that can be read tells it itself
local function CountLanded(hasLanded, now)
    if hasLanded and not isEchoRead then
        ns.SettleSwing(cycle, now)
        ns.UpdateSealHelper()
    end
end

-- Bring the settings page in step
local function RefreshPage()
    if ns.RefreshSettingsPanel then
        ns.RefreshSettingsPanel()
    end
end

helper:SetScript("OnEvent", function(_, event, ...)
    if event == "PLAYER_SWING" then
        local duration, swingType = ...
        if not IsSecret(swingType) and swingType == MAIN_HAND_SWING then
            local now = GetTime()
            local isKnown = not IsSecret(duration) and type(duration) == "number" and duration > 0
            CountLanded(ns.OnSwing(cycle, GetActiveSeal(now), now, isKnown and duration or nil), now)
            C_Timer.After(ns.OUTCOME_WINDOW + 0.02, SettleSwing)
        end
    elseif event == "UNIT_COMBAT" then
        -- the amount is always secret and is not read
        local _, outcome, _, _, school = ...
        if not IsSecret(outcome) and not IsSecret(school) then
            local now = GetTime()
            lastHit, lastSchool = outcome, school
            CountLanded(ns.OnHitOutcome(cycle, outcome, school == PHYSICAL, now), now)
        end
    elseif event == "UNIT_AURA" or event == "ADDON_RESTRICTION_STATE_CHANGED" then
        QueueEchoRead()
    elseif event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
        ns.UpdateSealHelper()
    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat = false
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
        -- a loading screen, or a spell, talent or spec change
        local known = ReadTalent()
        local isNew = known ~= hasTalent
        hasTalent = known
        if event == "PLAYER_ENTERING_WORLD" and IsWanted() then
            CheckWeapon(WEAPON_TRIES)
            Apply()
        elseif isNew then
            Apply()
        end
        if isNew then
            RefreshPage()
        end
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
    end
    return nil
end

-- Switch the helper on or off
function ns.SetUnsealedWrath(enabled)
    ns.GetDB().unsealedWrath = enabled and true or false
    -- the seals are tracked for it also without their bar
    ns.RefreshActivation()
    RefreshPage()
end

-- Show "Pre-cast ..." out of combat or not
function ns.SetPreCast(enabled)
    ns.GetDB().wrathHelper.preCast = enabled and true or false
    Restyle()
    RefreshPage()
end

-- Show the seal's icon next to the text or not
function ns.SetSealIcon(enabled)
    ns.GetDB().wrathHelper.showIcon = enabled and true or false
    Restyle()
    RefreshPage()
end

-- Move the helper with the bars or apart from them; it keeps its own place for the next time
function ns.SetWithBar(enabled)
    ns.GetDB().wrathHelper.withBar = enabled and true or false
    ns.LayoutSealHelper()
    ns.RefreshEditMode()
    RefreshPage()
end

-- Put the helper that stands apart back above the bars; it still moves on its own
function ns.ResetSealHelperPosition()
    local settings = ns.GetDB().wrathHelper
    settings.x, settings.y = nil, nil
    ns.LayoutSealHelper()
    print(ns.FormatMessage(ns.ADDON_PREFIX, "Unsealed Wrath position reset."))
end

-- Set one setting of one kind of text (SealTexts.lua)
function ns.SetTextOption(kind, key, value)
    value = ns.CleanTextOption(key, value)
    if value ~= nil then
        ns.GetDB().wrathHelper[kind][key] = value
        Restyle()
    end
    RefreshPage()
end

-- Restore the helper's settings to their defaults, and no others
function ns.ResetSealHelper()
    local db = ns.GetDB()
    db.unsealedWrath = ns.DEFAULTS.unsealedWrath
    db.wrathHelper = ns.DefaultSealHelper()
    ns.RefreshActivation()
    RefreshPage()
    print(ns.FormatMessage(ns.ADDON_PREFIX, "Unsealed Wrath settings reset to defaults."))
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
    if not IsAvailable() then
        return
    end
    local now = GetTime()
    TakeEchoes(now)
    local step = ns.NextSealStep(cycle, pair, GetActiveSeal(now), now, weaponSpeed)
    Print("Seal cycle:", string_format("%dx %s, then %s; next: %s", pair.target, ns.CYCLE_SEALS[pair.stack].name,
        ns.CYCLE_SEALS[pair.release].name, (ns.DescribeSealStep(step, ns.CYCLE_SEALS[step.seal].name, true))))
    Print("Echo stacks:", string_format("%d, %s", step.stacks, echoSource))
    Print("Last swings:", string_format("%s; last hit on the target: %s, school %s", ns.DescribeSwings(cycle),
        tostring(lastHit), tostring(lastSchool)))
end

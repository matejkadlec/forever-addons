local addonName, FAS = ...

-- Anonymous mode for screenshots (/fas, FRV-224): hides the names of players and their pets everywhere and, unless
-- "Also hide the chat windows" is off, the chat windows. One switch for all characters (FRV-580). Turning it off puts
-- back exactly what was there before. NPC names stay, they identify no one. Companions (small pets) show their owner's
-- name below their own, so they hide too, and with them the names of critters: the game has one CVar for both (FRV-1189).
--   * Floating names and friendly player nameplates are CVars the client saves. Each one is read before it is set
--     to 0 and its value is kept in the saved data's anonCVars (per character for the CVars the game keeps per
--     character, else for the account), so a /reload, relog or crash with the mode on still restores the values
--     from before. CVars are read and changed only once the client has loaded them (VARIABLES_LOADED) and only out
--     of combat; a change in combat waits for PLAYER_REGEN_ENABLED.
--   * The client keeps the CVars by itself, but writes the AddOn's saved data only at a logout or /reload it finishes.
--     A game that ends without one right after the mode was switched on leaves the names at 0 and nothing that says why
--     (FRV-1129). So the normal values are noted in the saved data's anonNormal at every logout with the mode off, and a
--     login with the mode off that finds every name of that copy hidden puts them back (RepairCVars). At a logout with
--     the mode on the CVars go back too and are hidden again at the next login, so names do not stay hidden when the
--     AddOn is switched off meanwhile. /fas reset is the way out in any state.
--   * Names on unit frames and nameplates, the chat windows and player tooltips only get alpha 0 (and undocked chat
--     tabs Hide, they have no scripts): no Blizzard script runs and nothing is written onto Blizzard frames, so
--     nothing is tainted, also in combat. It is not saved by the client and is applied again at every load.
-- Verified against wow-ui-source branch forever, see docs/forever-api-notes.md (Anonymous mode).

local ipairs = ipairs
local pairs = pairs
local next = next
local type = type
local pcall = pcall
local string_format = string.format
local string_match = string.match
local issecretvalue = issecretvalue or function()
    return false
end

-- Name CVars: the Names section of Blizzard_SettingsDefinitions_Frame/Nameplates.lua ("My surname" only while
-- surnames are on; "Critters and Companions" is UnitNameNonCombatCreatureName), the pet, guardian, totem and guild names
-- Blizzard_Commentator switches too, and the friendly player nameplates with their minions, pets, guardians and totems
-- (enemy nameplates stay: NPCs use them too)
local COMPANION_CVAR = "UnitNameNonCombatCreatureName"
local NAME_CVARS = {
    "UnitNameOwn",
    "UnitSurnameOwn",
    "UnitNameFriendlyPlayerName",
    "UnitNameFriendlyMinionName",
    "UnitNameFriendlyPetName",
    "UnitNameFriendlyGuardianName",
    "UnitNameFriendlyTotemName",
    "UnitNameEnemyPlayerName",
    "UnitNameEnemyMinionName",
    "UnitNameEnemyPetName",
    "UnitNameEnemyGuardianName",
    "UnitNameEnemyTotemName",
    "UnitNamePlayerGuild",
    COMPANION_CVAR,
    "nameplateShowFriendlyPlayers",
    "nameplateShowFriendlyPlayerMinions",
    "nameplateShowFriendlyPlayerPets",
    "nameplateShowFriendlyPlayerGuardians",
    "nameplateShowFriendlyPlayerTotems"
}

-- Blizzard unit frames: UnitFrame_Initialize keeps the name font string as frame.name and the unit as frame.unit
local UNIT_FRAMES = { "PlayerFrame", "PetFrame", "TargetFrame", "TargetFrameToT", "FocusFrame", "FocusFrameToT" }
local MAX_PARTY_FRAMES = 4 -- PartyFrame.MemberFrame1 to 4, each with its PetFrame
-- Plater's name font strings on its own unit frame (plate.unitFrame): the name, the name-only name and its title
local PLATER_NAME_KEYS = { "unitName", "ActorNameSpecial", "ActorTitleSpecial" }
-- Chat parts outside the chat frames: the dock holds the docked tabs, then the voice buttons and the chat alerts
-- (ChatFrame1's menu and channel buttons and every edit box are children of their chat frame)
local CHAT_EXTRA_FRAMES = {
    "GeneralDockManager",
    "ChatAlertFrame",
    "ChatFrameToggleVoiceDeafenButton",
    "ChatFrameToggleVoiceMuteButton",
    "QuickJoinToastButton"
}

local hiddenRegions = {} -- region -> the alpha it had before this mode set it to 0
local hiddenTabs = {} -- undocked chat tabs this mode hid
local hookedTabs = {} -- chat tabs with our OnShow hook
local hiddenTooltips = {} -- tooltips this mode made invisible (alpha 0)
local hooksInstalled = false
local cvarsPending = false -- a CVar change waits for the end of combat
local repairChecked = false -- this session has looked for names a lost session left hidden
local repairFailed = false -- the game refused to show some of them: what it holds now is not the player's choice
local resetPending = false -- /fas reset was asked for and has not run yet
local offeredCount = 0 -- how many names the last reset left off that are on by default: the next one turns them on
local restoredCount = 0 -- how many CVars the last UpdateCVars put back (0 when one of them failed)
local worldEntered = false -- the first apply ran (PLAYER_ENTERING_WORLD)
local cvarsLoaded = false -- the client has loaded the saved CVars (VARIABLES_LOADED)
local eventFrame = CreateFrame("Frame")
-- Blizzard's settings read these CVars only after both VARIABLES_LOADED and PLAYER_ENTERING_WORLD
-- (Blizzard_SettingsRegistrar.lua): a value read earlier may not be the character's own yet
eventFrame:RegisterEvent("VARIABLES_LOADED")

-- Whether the mode is on right now; off until the saved data is loaded
function FAS.IsAnonymousModeActive()
    local db = FAS.GetSaved()
    return db ~= nil and db.anonMode
end
local IsActive = FAS.IsAnonymousModeActive

-- Whether it hides the chat windows right now ("Also hide the chat windows", FRV-590)
local function IsChatHidden()
    return IsActive() and FAS.GetSaved().anonHideChat
end
FAS.IsChatHidden = IsChatHidden

--------------------------------------------------------------------------------
-- CVars: saved before they are changed, restored to exactly that value
--------------------------------------------------------------------------------

-- The key of this character's saved CVars, nil while the game cannot tell yet
local function GetCharacterKey()
    local guid = UnitGUID("player")
    if issecretvalue(guid) or type(guid) ~= "string" or guid == "" then
        return nil
    end
    return guid
end

-- A CVar's value, whether the game keeps it per character and its default; nil for one that is missing or cannot be set
local function GetCVarState(name)
    local ok, value, default, _, perCharacter, locked, secure, readOnly = pcall(C_CVar.GetCVarInfo, name)
    if not ok or type(value) ~= "string" or locked or secure or readOnly then
        return nil
    end
    return value, perCharacter and true or false, type(default) == "string" and default or "0"
end

-- The values of the account or of this character in one of the two stores of the saved data (field: anonCVars, what the
-- mode hid, or anonNormal, the copy of the normal values), created when asked for
local function GetValues(field, perCharacter, create)
    local db = FAS.GetSaved()
    if not db[field] then
        if not create then
            return nil
        end
        db[field] = {}
    end
    local store = db[field]
    if not perCharacter then
        if create and not store.account then
            store.account = {}
        end
        return store.account
    end
    local key = GetCharacterKey()
    if not key then
        return nil
    end
    if create then
        store.chars = store.chars or {}
        store.chars[key] = store.chars[key] or {}
    end
    return store.chars and store.chars[key]
end

-- The table of saved values a CVar the mode hid belongs to
local function GetBucket(perCharacter, create)
    return GetValues("anonCVars", perCharacter, create)
end

-- Drop empty tables, and the whole store once nothing is saved
local function PruneStore()
    local db = FAS.GetSaved()
    local store = db.anonCVars
    if not store then
        return
    end
    if store.account and next(store.account) == nil then
        store.account = nil
    end
    if store.chars then
        for key, saved in pairs(store.chars) do
            if next(saved) == nil then
                store.chars[key] = nil
            end
        end
        if next(store.chars) == nil then
            store.chars = nil
        end
    end
    if next(store) == nil then
        db.anonCVars = nil
    end
end

-- Set a CVar, true when the game took it
local function SetCVarValue(name, value)
    local ok, success = pcall(C_CVar.SetCVar, name, value)
    return ok and success and true or false
end

-- Save every shown name CVar and set it to 0; dryRun only counts what would change
local function HideCVars(dryRun)
    local changes, failed = 0, 0
    for _, name in ipairs(NAME_CVARS) do
        local value, perCharacter = GetCVarState(name)
        -- a per-character CVar is left alone while the character is not known yet: its value could not be kept
        if value and value ~= "0" and (not perCharacter or GetCharacterKey()) then
            changes = changes + 1
            if not dryRun then
                local bucket = GetBucket(perCharacter, true)
                if SetCVarValue(name, "0") then
                    -- a CVar that is on is the player's own value, also over an older saved one: the logout put it back
                    -- and it may have been changed since; one still at 0 never gets here and keeps the saved value
                    bucket[name] = value
                else
                    failed = failed + 1
                end
            end
        end
    end
    if not dryRun then
        PruneStore()
    end
    return changes, failed
end

-- Restore the saved CVars of the account and of this character (other characters restore theirs when they log in)
local function RestoreCVars(dryRun)
    local changes, failed = 0, 0
    for _, perCharacter in ipairs({ false, true }) do
        local bucket = GetBucket(perCharacter, false)
        if bucket then
            for name, saved in pairs(bucket) do
                local value = GetCVarState(name)
                if value == nil then
                    -- missing or locked right now: the saved value waits for a later try
                elseif value == saved then
                    -- already back: nothing to set
                    if not dryRun then
                        bucket[name] = nil
                    end
                else
                    changes = changes + 1
                    if not dryRun then
                        if SetCVarValue(name, saved) then
                            bucket[name] = nil
                        else
                            failed = failed + 1
                        end
                    end
                end
            end
        end
    end
    if not dryRun then
        PruneStore()
    end
    return changes, failed
end

-- Note the normal values of every name CVar for a later login (anonNormal), only while the mode is off and nothing is
-- still hidden by it; a CVar that cannot be read now keeps what was noted before
local function NoteNormalCVars()
    if IsActive() or not repairChecked or repairFailed or resetPending then
        return
    end
    for _, name in ipairs(NAME_CVARS) do
        local value, perCharacter = GetCVarState(name)
        local normal = value and GetValues("anonNormal", perCharacter, true)
        if normal then
            -- one that still waits to be restored has its real value there
            local bucket = GetBucket(perCharacter, false)
            normal[name] = bucket and bucket[name] or value
        end
    end
end
FAS.NoteNormalNames = NoteNormalCVars

-- How the account's or this character's CVars stand against the copy: { noted, on = how many are normally on,
-- hidden = all of those are 0 now, values = [cvar] = normal value of those }. Without a copy the game's defaults are the
-- normal values, and hidden asks for every CVar to be 0. A name the copy does not know (it is older than the CVar's place
-- in NAME_CVARS) says nothing about a lost session, nor do the companions without a copy (earlier versions never hid
-- them): when the others show one, it gets the game's default if it is hidden, and stays as it is if not.
local function CompareWithNormal(perCharacter)
    local normal = GetValues("anonNormal", perCharacter, false)
    local group = { noted = normal ~= nil, on = 0, hidden = true, values = {} }
    if perCharacter and not GetCharacterKey() then
        group.hidden = false
        return group
    end
    for _, name in ipairs(NAME_CVARS) do
        local value, isPerCharacter, default = GetCVarState(name)
        if value and isPerCharacter == perCharacter then
            local noted = normal and normal[name]
            local wanted = noted or default
            if not noted and (normal or name == COMPANION_CVAR) then
                if value == "0" and wanted ~= "0" then
                    group.values[name] = wanted
                end
            else
                if wanted ~= "0" then
                    group.on = group.on + 1
                    group.values[name] = wanted
                end
                if value ~= "0" and (wanted ~= "0" or not normal) then
                    group.hidden = false
                end
            end
        end
    end
    return group
end

-- With the mode off: put back the names a session left hidden that ended without saving (FRV-1129). It takes every name
-- that is normally on to be 0, so names the player switched off himself never set it off. The account's CVars decide;
-- this character's own go with them, also when another character's login has repaired the account's already
-- (anonNormal.checked: the characters looked at since then).
local function RepairCVars(dryRun)
    local db = FAS.GetSaved()
    local account, character = CompareWithNormal(false), CompareWithNormal(true)
    local accountLost = account.on > 0 and account.hidden
    local characterHidden = character.on > 0 and character.hidden
    local key = GetCharacterKey()
    local checked = db.anonNormal and db.anonNormal.checked
    local due = checked ~= nil and key ~= nil and not checked[key]
    -- no name of the account is normally on: this character's own decide alone
    local characterLost = characterHidden and account.on == 0 and account.hidden and character.noted == account.noted

    local changes, failed = 0, 0
    local function PutBack(values)
        for name, value in pairs(values) do
            changes = changes + 1
            if not dryRun and not SetCVarValue(name, value) then
                failed = failed + 1
            end
        end
    end
    if accountLost then
        PutBack(account.values)
    end
    if characterHidden and (accountLost or characterLost or due) then
        PutBack(character.values)
    end
    if not dryRun then
        if accountLost then
            db.anonNormal = db.anonNormal or {}
            checked = {}
            db.anonNormal.checked = checked
        end
        if checked and key then
            checked[key] = true
        end
    end
    return changes, failed
end

-- /fas reset: every name CVar gets the value from before the mode, else the noted one, else the game's default; all
-- defaults when that would leave every name hidden. The noted values can be a partly hidden state (FRV-1133): a reset
-- that finds nothing to change offers the names that are off but on by default, and the next one turns those on.
local function ResetCVars()
    local wanted, defaults, anyOn = {}, {}, false
    local isUnchanged, offNames, offCount = true, {}, 0
    for _, name in ipairs(NAME_CVARS) do
        local value, perCharacter, default = GetCVarState(name)
        if value then
            local bucket = GetBucket(perCharacter, false)
            local normal = GetValues("anonNormal", perCharacter, false)
            local known = bucket and bucket[name] or normal and normal[name]
            if not known and (bucket or normal) and value ~= "0" then
                -- shown, and nothing saved about it (saved data from before the CVar was in NAME_CVARS): it stays, and
                -- says nothing about the others
                wanted[name], defaults[name] = value, value
            else
                -- the mode saved what it hid here, so a CVar without a saved value was 0 before it
                wanted[name] = known or bucket and "0" or default
                defaults[name] = default
                anyOn = anyOn or wanted[name] ~= "0"
            end
            isUnchanged = isUnchanged and value == wanted[name]
            if value == "0" and default ~= "0" then
                offNames[name] = default
                offCount = offCount + 1
            end
        end
    end
    local canOffer = anyOn and isUnchanged and offCount > 0
    local takesOffer = canOffer and offeredCount > 0
    offeredCount = canOffer and not takesOffer and offCount or 0
    local targets = takesOffer and offNames or anyOn and wanted or defaults
    local changes, failed = 0, 0
    for name, target in pairs(targets) do
        local value, perCharacter = GetCVarState(name)
        local isSet = value == target
        if not isSet then
            changes = changes + 1
            isSet = SetCVarValue(name, target)
            if not isSet then
                failed = failed + 1
            end
        end
        local bucket = GetBucket(perCharacter, false)
        if isSet and bucket then
            bucket[name] = nil
        end
        local normal = GetValues("anonNormal", perCharacter, false)
        if isSet and takesOffer and normal then
            -- the noted 0 was not the player's choice: a later reset must not hide the name again
            normal[name] = target
        end
    end
    PruneStore()
    return changes, failed
end

-- Whether every name CVar is 0 now
local function AreNamesHidden()
    local found = false
    for _, name in ipairs(NAME_CVARS) do
        local value = GetCVarState(name)
        if value and value ~= "0" then
            return false
        end
        found = found or value ~= nil
    end
    return found
end

-- Whether the CVars can be read and set: in the world and loaded (VARIABLES_LOADED runs UpdateCVars when it comes)
local function CVarsReady()
    if not cvarsLoaded and C_CVar.AreCVarsLoaded and C_CVar.AreCVarsLoaded() then
        cvarsLoaded = true
    end
    return worldEntered and cvarsLoaded
end

-- Bring the CVars in step with the mode; in combat only notes that a change waits. True when it ran now.
local function UpdateCVars()
    restoredCount = 0
    if not CVarsReady() then
        return false
    end
    local active = IsActive()
    if active then
        resetPending = false
        offeredCount = 0
    end
    if InCombatLockdown() then
        if active then
            cvarsPending = HideCVars(true) > 0
        else
            cvarsPending = resetPending or RestoreCVars(true) > 0 or (not repairChecked and RepairCVars(true) > 0)
        end
        return false
    end
    cvarsPending = false
    local changes, failed = 0, 0
    if active then
        changes, failed = HideCVars(false)
    elseif resetPending then
        resetPending = false
        changes, failed = ResetCVars()
        repairChecked, repairFailed = true, failed > 0
        restoredCount = failed == 0 and changes or 0
    else
        changes, failed = RestoreCVars(false)
        local repaired = 0
        if not repairChecked then
            local repairFailures
            repaired, repairFailures = RepairCVars(false)
            repairChecked, repairFailed = true, repairFailures > 0
            failed = failed + repairFailures
            if repaired > repairFailures then
                FAS.Print("Anonymous mode was still hiding names from the last session. Your name settings are back.")
            end
        end
        restoredCount = failed == 0 and changes + repaired or 0
    end
    if failed > 0 then
        FAS.PrintError(string_format("change %d name setting(s) of the anonymous mode, they stay as they are", failed))
    end
    return true
end

-- The next apply resets the name CVars (/fas reset, the mode is switched off with it)
function FAS.RequestNameReset()
    resetPending = true
end

-- What the last change of the name CVars put back, whether every name is hidden now, and whether the game refused some
function FAS.GetNameRestore()
    return restoredCount, AreNamesHidden(), repairFailed
end

-- Say that names are off which the game shows by default and how to turn them on, after a reset that changed nothing
function FAS.PrintNameOffer()
    if offeredCount > 0 then
        FAS.Print(string_format("%d name setting(s) that the game has on by default are off. Type %s reset again to turn them on.",
            offeredCount, FAS.SLASH_COMMAND))
    end
end

-- At a logout or /reload: with the mode off its normal values are noted. With it on they are put back for the time the
-- AddOn does not run and stay saved, so the next login hides them again whether or not the game kept them.
function FAS.OnLogoutAnonymousMode()
    if not CVarsReady() then
        return
    end
    if not IsActive() then
        NoteNormalCVars()
        return
    end
    if InCombatLockdown() then
        return
    end
    for _, perCharacter in ipairs({ false, true }) do
        for name, saved in pairs(GetBucket(perCharacter, false) or {}) do
            if GetCVarState(name) == "0" then
                SetCVarValue(name, saved)
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Names on unit frames and nameplates: alpha 0, Blizzard keeps setting the text
--------------------------------------------------------------------------------

-- Hide a region with alpha 0 (its alpha is kept), or give it back the alpha it had
local function SetRegionHidden(region, hide)
    if hide then
        if hiddenRegions[region] == nil then
            local alpha = region:GetAlpha()
            hiddenRegions[region] = (not issecretvalue(alpha) and type(alpha) == "number") and alpha or 1
        end
        region:SetAlpha(0)
    else
        local alpha = hiddenRegions[region]
        if alpha ~= nil then
            hiddenRegions[region] = nil
            region:SetAlpha(alpha)
        end
    end
end

-- A player's companion (small pet): the game's own answer, else the owner's GUID, which is secret while restricted
local function IsCompanion(unit)
    local isCompanion = UnitIsBattlePetCompanion(unit)
    if not issecretvalue(isCompanion) and isCompanion then
        return true
    end
    local ok, owner = pcall(UnitOwnerGUID, unit)
    return ok and not issecretvalue(owner) and type(owner) == "string" and string_match(owner, "^Player%-") ~= nil
end

-- A player or a player's pet, minion or companion; NPC identity can be secret while restricted, those keep their names
local function IsPlayerOrPet(unit)
    if issecretvalue(unit) or type(unit) ~= "string" then
        return false
    end
    local exists = UnitExists(unit)
    if issecretvalue(exists) or not exists then
        return false
    end
    local isPlayer, controlled = UnitIsPlayer(unit), UnitPlayerControlled(unit)
    if issecretvalue(isPlayer) or issecretvalue(controlled) then
        return false
    end
    return (isPlayer or controlled or IsCompanion(unit)) and true or false
end

-- A unit frame's or compact frame's name: only read from the frame, the font string gets its alpha
local function UpdateFrameName(frame)
    if type(frame) ~= "table" or not frame.IsForbidden then
        return
    end
    local forbidden = frame:IsForbidden()
    if issecretvalue(forbidden) or forbidden then
        return
    end
    local name = frame.name
    if type(name) ~= "table" or not name.SetAlpha then
        return
    end
    SetRegionHidden(name, IsActive() and IsPlayerOrPet(frame.unit))
end

-- Every Blizzard unit frame with a name: player, pet, target, target of target, focus and party (with their pets)
local function UpdateUnitFrames()
    for _, frameName in ipairs(UNIT_FRAMES) do
        UpdateFrameName(_G[frameName])
    end
    local party = _G.PartyFrame
    if type(party) == "table" then
        for i = 1, MAX_PARTY_FRAMES do
            local member = party["MemberFrame" .. i]
            if type(member) == "table" then
                UpdateFrameName(member)
                UpdateFrameName(member.PetFrame)
            end
        end
    end
    -- raid-style party and raid frames (the CompactUnitFrame_UpdateName hook catches their later updates)
    local compactParty = _G.CompactPartyFrame
    if type(compactParty) == "table" and type(compactParty.memberUnitFrames) == "table" then
        for _, frame in ipairs(compactParty.memberUnitFrames) do
            UpdateFrameName(frame)
        end
    end
    local index = 1
    while _G["CompactRaidFrame" .. index] do
        UpdateFrameName(_G["CompactRaidFrame" .. index])
        index = index + 1
    end
end

-- One nameplate: Blizzard's plate (plate.UnitFrame) and Plater's own unit frame (plate.unitFrame)
local function UpdatePlate(plate, unit)
    local hide = IsActive() and IsPlayerOrPet(unit)
    local plater = plate.unitFrame
    if type(plater) == "table" then
        for _, key in ipairs(PLATER_NAME_KEYS) do
            local region = plater[key]
            if type(region) == "table" and region.SetAlpha then
                SetRegionHidden(region, hide)
            end
        end
    end
    UpdateFrameName(plate.UnitFrame)
end

-- Every visible nameplate
local function UpdateAllPlates()
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then
        return
    end
    for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
        UpdatePlate(plate, plate.GetUnit and plate:GetUnit())
    end
end

--------------------------------------------------------------------------------
-- Chat windows: alpha 0 on every chat frame and the dock, undocked tabs hidden
--------------------------------------------------------------------------------

-- An undocked window's tab fades by itself (UIFrameFade), so it is hidden; docked tabs sit in the dock
local function UpdateTab(tab, chatFrame, hide)
    if hide then
        local shown = tab:IsShown()
        if not chatFrame.isDocked and not issecretvalue(shown) and shown then
            hiddenTabs[tab] = true
            tab:Hide()
        end
    elseif hiddenTabs[tab] then
        hiddenTabs[tab] = nil
        tab:Show()
    end
end

-- Blizzard shows tabs again when it lays out the chat: an undocked one is hidden again while the chat is hidden
local function HookTab(tab, chatFrame)
    if hookedTabs[tab] then
        return
    end
    hookedTabs[tab] = true
    tab:HookScript("OnShow", function(self)
        if IsChatHidden() and not chatFrame.isDocked then
            hiddenTabs[self] = true
            self:Hide()
        end
    end)
end

local function UpdateChat(hide)
    if type(CHAT_FRAMES) == "table" then
        for _, frameName in ipairs(CHAT_FRAMES) do
            local chatFrame = _G[frameName]
            if type(chatFrame) == "table" and chatFrame.SetAlpha then
                SetRegionHidden(chatFrame, hide)
                local tab = _G[frameName .. "Tab"]
                if type(tab) == "table" and tab.Hide then
                    if hide then
                        HookTab(tab, chatFrame)
                    end
                    UpdateTab(tab, chatFrame, hide)
                end
            end
        end
    end
    for _, frameName in ipairs(CHAT_EXTRA_FRAMES) do
        local frame = _G[frameName]
        if type(frame) == "table" and frame.SetAlpha then
            SetRegionHidden(frame, hide)
        end
    end
end

--------------------------------------------------------------------------------
-- Tooltips: player and pet tooltips are stopped before Blizzard shows them
--------------------------------------------------------------------------------

-- Whether a unit's tooltip has a line that names its owner ("<name>'s Companion", Pet, Minion). An owner that is known to
-- be no player does not count, one that cannot be read does.
local function HasPlayerOwnerLine(data)
    local ownerType = Enum.TooltipDataLineType and Enum.TooltipDataLineType.UnitOwner
    local lines = data.lines
    if not ownerType or issecretvalue(lines) or type(lines) ~= "table" then
        return false
    end
    for _, line in ipairs(lines) do
        local lineType = not issecretvalue(line) and type(line) == "table" and line.type
        if not issecretvalue(lineType) and lineType == ownerType then
            local owner = line.guid
            if issecretvalue(owner) or type(owner) ~= "string" or string_match(owner, "^Player%-") then
                return true
            end
        end
    end
    return false
end

-- Whether tooltip data shows a player, a player's pet, minion or companion, or a player's corpse
local function IsHiddenTooltipData(data)
    if not IsActive() or issecretvalue(data) or type(data) ~= "table" then
        return false
    end
    local dataType = data.type
    if issecretvalue(dataType) then
        return false
    end
    local types = Enum and Enum.TooltipDataType
    if not types then
        return false
    end
    if dataType == types.Corpse then
        return true
    end
    if dataType ~= types.Unit then
        return false
    end
    if HasPlayerOwnerLine(data) then
        return true
    end
    local guid = data.guid
    if issecretvalue(guid) or type(guid) ~= "string" then
        return false
    end
    local unit = UnitTokenFromGUID(guid)
    if issecretvalue(unit) then
        return false
    end
    if unit then
        return IsPlayerOrPet(unit)
    end
    -- no unit token for this GUID: the GUIDs of players and hunter pets say what they are
    return string_match(guid, "^Player%-") ~= nil or string_match(guid, "^Pet%-") ~= nil
end

local function SetTooltipHidden(tooltip, hide)
    if hide then
        hiddenTooltips[tooltip] = true
        tooltip:SetAlpha(0)
    elseif hiddenTooltips[tooltip] then
        hiddenTooltips[tooltip] = nil
        tooltip:SetAlpha(1)
    end
end

-- Pre-call: true stops Blizzard's ProcessInfo before it adds the lines and calls Show (TooltipDataHandler.lua);
-- the alpha covers a tooltip that is already shown
local function OnTooltipPreCall(tooltip, data)
    if IsHiddenTooltipData(data) then
        SetTooltipHidden(tooltip, true)
        return true
    end
end

-- Any other tooltip content makes the tooltip visible again
local function OnTooltipPostCall(tooltip, data)
    if hiddenTooltips[tooltip] and not IsHiddenTooltipData(data) then
        SetTooltipHidden(tooltip, false)
    end
end

-- Another AddOn may still add lines and call Show after a stopped SetUnit (Blizzard's unit frame tooltip does not:
-- SetUnit returns false then); the tooltip's data is still the player's, so it stays invisible
local function OnTooltipShow(tooltip)
    local data = tooltip.GetPrimaryTooltipData and tooltip:GetPrimaryTooltipData()
    SetTooltipHidden(tooltip, IsHiddenTooltipData(data))
end

local function OnTooltipReset(tooltip)
    SetTooltipHidden(tooltip, false)
end

--------------------------------------------------------------------------------
-- Hooks, events and the apply function
--------------------------------------------------------------------------------

-- Installed the first time the mode is on, so the AddOn costs nothing for a player who never uses it
local function InstallHooks()
    if hooksInstalled then
        return
    end
    hooksInstalled = true
    -- Blizzard sets the name text on every update; the hook runs after it and only sets the alpha
    if type(UnitFrame_Update) == "function" then
        hooksecurefunc("UnitFrame_Update", UpdateFrameName)
    end
    -- nameplates and raid-style frames
    if type(CompactUnitFrame_UpdateName) == "function" then
        hooksecurefunc("CompactUnitFrame_UpdateName", UpdateFrameName)
    end
    -- whisper windows that open while the mode is on
    if type(FCF_OpenTemporaryWindow) == "function" then
        hooksecurefunc("FCF_OpenTemporaryWindow", function()
            if IsChatHidden() then
                UpdateChat(true)
            end
        end)
    end
    -- Blizzard runs these callbacks through securecallfunction, so they taint nothing
    if TooltipDataProcessor and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPreCall(Enum.TooltipDataType.Unit, OnTooltipPreCall)
        TooltipDataProcessor.AddTooltipPreCall(Enum.TooltipDataType.Corpse, OnTooltipPreCall)
        TooltipDataProcessor.AddTooltipPostCall(TooltipDataProcessor.AllTypes, OnTooltipPostCall)
    end
    if GameTooltip then
        GameTooltip:HookScript("OnShow", OnTooltipShow)
        GameTooltip:HookScript("OnHide", OnTooltipReset)
        GameTooltip:HookScript("OnTooltipCleared", OnTooltipReset)
    end
    eventFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
end

-- The saved CVars are loaded: bring them in step now if the world is entered already.
-- A nameplate that appears: hide or restore its names (plates are reused for other units)
eventFrame:SetScript("OnEvent", function(_, event, unit)
    if event == "VARIABLES_LOADED" then
        cvarsLoaded = true
        if worldEntered then
            UpdateCVars()
        end
    elseif event == "NAME_PLATE_UNIT_ADDED" and C_NamePlate and C_NamePlate.GetNamePlateForUnit then
        local plate = C_NamePlate.GetNamePlateForUnit(unit)
        if plate then
            UpdatePlate(plate, unit)
        end
    end
end)

function FAS.ApplyAnonymousMode()
    -- only called from PLAYER_ENTERING_WORLD on and from the player's own changes
    worldEntered = true
    local active = IsActive()
    if active then
        InstallHooks()
    end
    UpdateCVars()
    if not hooksInstalled then
        -- never on in this session: nothing was hidden
        return
    end
    UpdateUnitFrames()
    UpdateAllPlates()
    UpdateChat(IsChatHidden())
    if not active then
        for tooltip in pairs(hiddenTooltips) do
            SetTooltipHidden(tooltip, false)
        end
        -- names of plates and frames that are not shown right now
        for region, alpha in pairs(hiddenRegions) do
            hiddenRegions[region] = nil
            region:SetAlpha(alpha)
        end
    end
end

-- Called when combat ends: run a CVar change that had to wait
function FAS.OnCombatEndedAnonymousMode()
    if cvarsPending and UpdateCVars() then
        if IsActive() then
            FAS.Print("Anonymous mode: name settings hidden now that combat has ended.")
        elseif restoredCount > 0 then
            FAS.Print("Anonymous mode: name settings restored now that combat has ended.")
        else
            FAS.PrintNameOffer()
        end
    end
end

-- Whether a CVar change waits for the end of combat
function FAS.IsAnonymousModePending()
    return cvarsPending
end

-- For /fas debug: whether it is on right now, the saved CVars of the account and this character, pending
function FAS.GetAnonymousModeStatus()
    local saved = 0
    for _, perCharacter in ipairs({ false, true }) do
        local bucket = GetBucket(perCharacter, false)
        if bucket then
            for _ in pairs(bucket) do
                saved = saved + 1
            end
        end
    end
    return IsActive(), saved, cvarsPending
end

-- The reminder under the [JFA] login line, in orange while the mode is on
local JFA = _G.JimsForeverAddOns
if type(JFA) == "table" and JFA.RegisterLoginLine then
    JFA:RegisterLoginLine(addonName, function()
        if IsActive() then
            return string_format("%sForever Anonymous Screenshots: anonymous mode is on (%s hidden), %s off turns it off|r",
                FAS.COLOR.ORANGE, IsChatHidden() and "names, chat and player tooltips" or "names and player tooltips",
                FAS.SLASH_COMMAND)
        end
        return nil
    end)
end

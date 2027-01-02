local H = require("harness")

-- ForeverSpellTimers loaded whole on stubs (FRV-644): what the bars show for a Hunter's casts and a Paladin's seal,
-- out of combat and with buffs the client hides, buff lists it refuses, on / off, the settings page with a tab per
-- class and the slash command, the Unsealed Wrath helper (FRV-833, FRV-834, FRV-846, FRV-847) with its conditions
-- (FRV-875 to FRV-877) and Seal of Wisdom at low mana (FRV-1066), its seal meter (FRV-848) and the dynamic seal switching from it (FRV-843), and the reminders under the bars (FRV-857) with the spec from the
-- talent trees (FRV-862) and the Hunter's (FRV-863), with the hints from his shots and the signs of melee (FRV-864), his
-- tracking, pet and ammo (FRV-865), a form that should be on (FRV-985), items in the bags (FRV-976), and the Warlock's
-- (FRV-981, FRV-982). The client's answers are faked here; whether the live client gives them like this is the
-- in-game test's job.

local FILES = { "JimsForeverSettings.lua", "Spells.lua", "reminders/", "Core.lua", "Totems.lua", "SealCycle.lua", "SealLog.lua",
    "SealTexts.lua", "Conditions.lua", "ReminderCore.lua", "ReminderChecks.lua", "TextEffects.lua", "SettingsList.lua",
    "EditMode.lua", "ForeverSpellTimers.lua", "ConditionState.lua", "Spec.lua", "ComboPoints.lua",
    "TotemReads.lua", "SealHelper.lua", "SealHealth.lua", "ReminderReads.lua",
    "ReminderBlock.lua", "SealMeter.lua", "FightReads.lua", "SettingsCards.lua", "SettingsPanel.lua" }
local HAWK, COMMAND, MIGHT, WISDOM = 1293241, 20375, 19740, 20166
local NAMES = { [HAWK] = "Summon Hawk", [COMMAND] = "Seal of Command", [MIGHT] = "Blessing of Might",
    [WISDOM] = "Seal of Wisdom", [20165] = "Seal of Light",
    [21084] = "Seal of Righteousness", [1311649] = "Seal of Fury" }
local SECRET = { "secret" }
local RIGHTEOUSNESS, FURY, TALENT, ECHO = 21084, 1311649, 1310735, 1311704

-- An animation group that remembers its animations and how often it was played
local function AnimationGroup()
    local group = { count = 0, scripts = {}, animations = {} }
    local function Nothing() end
    function group:SetScript(name, script) self.scripts[name] = script end
    function group:SetLooping(looping) self.looping = looping end
    function group:Play() self.isPlaying, self.count = true, self.count + 1 end
    function group:Stop() self.isPlaying = false end
    function group:CreateAnimation(kind)
        local animation = setmetatable({ kind = kind }, { __index = function() return Nothing end })
        function animation:SetDuration(duration) self.duration = duration end
        self.animations[#self.animations + 1] = animation
        return animation
    end
    return group
end

-- Frames whose bar contents and controls the tests read
local function AddWidgets(env)
    env.MinimalSliderWithSteppersMixin = { Event = { OnValueChanged = "OnValueChanged" } }
    local create = env.CreateFrame
    env.CreateFrame = function(kind, name, parent)
        local frame = create(kind, name, parent)
        -- not in .text as in the plain stubs: the settings page keeps a label of its own there
        function frame:SetText(text) self.shownText = text end
        function frame:GetText() return self.shownText end
        function frame:SetFormattedText(format, ...) self.shownText = string.format(format, ...) end
        function frame:SetValue(value) self.value = value end
        function frame:SetSize(width) self.width = width end
        function frame:SetTexture(texture) self.texture = texture end
        function frame:SetStatusBarColor(r, g, b, a) self.color, self.opacity = { r, g, b }, a end
        function frame:SetChecked(on) self.checked = on end
        function frame:GetChecked() return self.checked end
        function frame:HasFocus() return false end
        -- a control's tooltip
        function frame:HookScript(name, script) if name == "OnEnter" then self.scripts[name] = script end end
        function frame:GetObjectType() return kind end
        function frame:SetTextColor(r, g, b) self.color = { r, g, b } end
        function frame:SetFont(font, size) self.font, self.size = font, size return true end
        function frame:SetEnabled(on) self.isOn = on end
        function frame:OverrideText(text) self.choice = text end
        function frame:CreateAnimationGroup()
            self.group = AnimationGroup()
            return self.group
        end
        if kind == "CheckButton" then
            frame.Text = env.CreateFrame()
        end
        if name and name:find("Slider$") then
            frame.Slider = env.CreateFrame()
        end
        return frame
    end
end

-- Load the AddOn for one class; env.buffs: { id, spellID, expires, duration, false: somebody else's } each, hidden while
-- env.fighting
-- env.known[spell ID]: the talent and the seals, all three seals of the cycle by default; env.weapon: the tooltip text of the main hand's speed ("" while it loads), nil
-- without a weapon; env.echo: { stacks, expires } of Echo of Righteousness
-- env.isLogin: a login, not a /reload; env.hidesList: a fight hides the whole buff list, as seen in the game
local function Load(class, saved, prepare)
    local texts = {}
    local ns, env = H.LoadAddon("addons/ForeverSpellTimers", FILES, function(env)
        AddWidgets(env)
        env.ForeverSpellTimersSettings = saved
        env.clock = 100
        env.GetTimePreciseSec = function() return env.clock end
        env.GetNetStats = function() return 0, 0, 20, 30 end
        env.GetFramerate = function() return 60 end
        env.buffs, env.known = {}, { [RIGHTEOUSNESS] = true, [COMMAND] = true, [FURY] = true }
        env.CancelSpellByName = function() end
        if prepare then prepare(env) end
        -- env.group: the others in the party or raid, { role, class, isOffline, guid } each, a role or a class can be SECRET;
        -- env.role: the player's own. In a raid (env.isRaid) the player is raid1
        local function Member(unit)
            local kind, index = tostring(unit):match("^(%a+)(%d+)$")
            local member = kind == (env.isRaid and "raid" or "party") and (env.group or {})[index - (env.isRaid and 1 or 0)]
            return member or nil
        end
        env.IsInRaid = function() return env.isRaid == true end
        env.GetNumGroupMembers = function() return env.group and #env.group + 1 or 0 end
        env.UnitGroupRolesAssigned = function(unit)
            env.roleReads = (env.roleReads or 0) + 1
            local member = Member(unit)
            return member and member[1] or not member and env.role or "NONE"
        end
        env.UnitIsConnected = function(unit)
            local member = Member(unit)
            return not (member and member[3])
        end
        env.UnitClass = function(unit)
            local member = Member(unit)
            if member then return member[2], member[2] end
            return class:sub(1, 1) .. class:sub(2):lower(), class
        end
        env.LOCALIZED_CLASS_NAMES_MALE = { HUNTER = "Hunter", PALADIN = "Paladin", PRIEST = "Priest",
            MAGE = "Mage", WARLOCK = "Warlock", WARRIOR = "Warrior", ROGUE = "Rogue", SHAMAN = "Shaman",
            DRUID = "Druid", MONK = "Monk" }
        env.issecretvalue = function(value) return value == SECRET end
        env.StaticPopup_ShowCustomGenericConfirmation = function(data) env.popup = data end
        env.issecrettable = function(value) return value.hidden == true end
        env.C_Spell = {
            CancelSpellByID = not env.hasNoCancel and function() end or nil,
            -- env.cooldown: nil while none runs, else { isOnGCD }, or "refused"; its other fields are hidden
            GetSpellCooldown = function()
                if env.cooldown == "refused" then error("no access") end
                return { startTime = SECRET, duration = SECRET, isActive = env.cooldown ~= nil,
                    isOnGCD = env.cooldown and env.cooldown[1] }
            end,
            GetSpellName = function(id) return NAMES[id] end,
            GetSpellTexture = function(id) return NAMES[id] and "icon" .. id end,
            -- env.range: what the client answers about the target and the range of Wing Clip; env.rangeReads counts it
            IsSpellInRange = function()
                env.rangeReads = (env.rangeReads or 0) + 1
                return env.range
            end,
            -- env.costs: [spell ID] = its mana; env.usable: "refused", "secret" or "silent" (neither answer) in place of what
            -- env.mana is enough for
            GetSpellPowerCost = function(id)
                local cost = env.costs and env.costs[id]
                return cost and { { type = 1, cost = 5 }, { type = 0, cost = cost } } or nil
            end,
            IsSpellUsable = function(id)
                if env.usable == "refused" then error("no access") end
                if env.usable == "secret" then return SECRET, SECRET end
                if env.usable == "silent" then return false, false end
                local isShort = (env.mana or 0) < (env.costs and env.costs[id] or 0)
                return not isShort, isShort
            end
        }
        -- env.mana, env.maxMana: the player's; env.hidesMana: hidden in a fight, env.hidesMaximum: always
        env.UnitPower = function(unit, kind)
            H.same({ unit, kind }, { "player", 0 }, "the player's mana")
            if env.hidesMana and env.fighting then return SECRET end
            return env.mana or 0
        end
        env.UnitPowerMax = function() return env.hidesMaximum and SECRET or env.maxMana or 0 end
        env.C_UnitAuras = {
            GetUnitAuraInstanceIDs = function()
                if env.refuse then error("no access") end
                if env.hidesList and env.fighting then return SECRET end
                local ids = {}
                for i, buff in ipairs(env.buffs) do ids[i] = buff[1] end
                return ids
            end,
            GetAuraDataByAuraInstanceID = function(_, id)
                for _, buff in ipairs(env.buffs) do
                    if buff[1] == id then
                        if env.fighting then
                            return { spellId = SECRET, expirationTime = SECRET, duration = SECRET, hidden = env.hiddenTable }
                        end
                        return { spellId = buff[2], expirationTime = buff[3], duration = buff[4],
                            isFromPlayerOrPlayerPet = buff[5] ~= false, applications = buff[6] or 0 }
                    end
                end
            end
        }
        env.C_UnitAuras.GetPlayerAuraBySpellID = function(id)
            if env.fighting and not env.isSilent then error("a hidden buff must not be asked for") end
            if env.fighting then return nil end
            return id == ECHO and env.echo and { applications = env.echo[1], expirationTime = env.echo[2] } or nil
        end
        -- env.isGrouped: a party or raid of the player's own; env.isInTeam: a battleground's
        env.LE_PARTY_CATEGORY_HOME, env.LE_PARTY_CATEGORY_INSTANCE = 1, 2
        env.IsInGroup = function(kind)
            if kind == 1 then return env.isGrouped == true end
            return env.isGrouped == true or env.isInTeam == true
        end
        -- env.target: nil without one, else { isFriend, isDead }; env.isMounted, env.isResting: true or SECRET
        env.UnitExists = function(unit)
            if unit == "pet" then return env.pet ~= nil and (env.pet.exists or true) end
            return unit == "target" and env.target ~= nil
        end
        env.UnitCanAttack = function(_, unit) return unit == "target" and env.target ~= nil and not env.target.isFriend end
        env.UnitIsDead = function(unit)
            if unit == "pet" then return env.pet ~= nil and (env.pet.isDead or false) end
            return unit == "target" and env.target ~= nil and (env.target.isDead or false)
        end
        -- env.pet: nil without one, else { isDead, happiness, isPassive, exists = SECRET }; env.stable: the pets the client
        -- lists; env.ammo: nil for a weapon that needs none (an empty slot counts 1, as in older clients)
        env.HasPetUI = function() return env.pet ~= nil, env.pet ~= nil end
        env.C_PetInfo = { GetPetHappiness = function() if env.pet then return env.pet.happiness, 100, 0 end end }
        env.GetPetActionInfo = function(index)
            if index == 1 then return "PET_ACTION_ATTACK", "texture", true, false end
            if index == 10 and env.pet then return "PET_MODE_PASSIVE", "texture", true, env.pet.isPassive or false end
        end
        env.C_StableInfo = { GetActivePetList = function() return env.stable or {} end }
        env.UnitUsesAmmo = function() return env.ammo ~= nil end
        env.GetInventoryItemTexture = function(_, slot) return slot == 0 and env.ammo ~= 0 and env.ammo and "arrow" or nil end
        env.GetInventoryItemCount = function(_, slot) return slot == 0 and env.ammo ~= 0 and env.ammo or 1 end
        -- env.tracking: { name, type, spellID, active } each; env.isBattleground: true or SECRET
        env.C_Minimap = {
            GetNumTrackingTypes = function() return #(env.tracking or {}) end,
            GetTrackingInfo = function(index)
                local info = env.tracking[index]
                return { name = info[1], type = info[2], spellID = info[3], active = info[4] }
            end
        }
        env.C_PvP = { IsBattleground = function() return env.isBattleground or false end }
        env.IsMounted = function() return env.isMounted or false end
        env.IsResting = function() return env.isResting or false end
        -- env.forms: the stance bar, { isActive, spellID } each
        env.GetNumShapeshiftForms = function() return #(env.forms or {}) end
        env.GetShapeshiftFormInfo = function(index)
            return "texture", env.forms[index][1], true, env.forms[index][2]
        end
        -- env.level: the player's level or SECRET
        env.UnitLevel = function() return env.level or 38 end
        -- env.pet.guid: its GUID or SECRET
        env.UnitGUID = function(unit)
            if unit == "pet" then return env.pet and env.pet.guid end
            local member = Member(unit)
            if member then return member[4] or "Player-" .. member[2] end
            return "Player-1"
        end
        -- env.instance: the type of the instance the player is in; env.dead, env.taxi: true, or SECRET for a hidden answer
        env.IsInInstance = function() return env.instance ~= nil, env.instance or "none" end
        env.UnitIsDeadOrGhost = function(unit) return unit == "player" and (env.dead or false) end
        env.UnitOnTaxi = function(unit) return unit == "player" and (env.taxi or false) end
        env.InCombatLockdown = function() return env.fighting == true end
        -- env.isSilent: a client that does not call the buff hidden and yet shows none
        env.C_Secrets = { ShouldSpellAuraBeSecret = function() return env.fighting == true and not env.isSilent end,
            ShouldTotemSlotBeSecret = function() return env.fighting == true end,
            GetPowerTypeSecrecy = function(kind)
                if kind == 0 then return env.hidesMana and 2 or 0 end
                return env.hidesPoints and 2 or 0
            end }
        -- env.totems: [slot] = { spellID, start, duration }, hidden in a fight
        env.GetTotemInfo = function(slot)
            if env.fighting then return SECRET, SECRET, SECRET, SECRET, SECRET, SECRET, SECRET end
            local totem = env.totems and env.totems[slot]
            if not totem then return false, "", 0, 0, 0, 1, 0 end
            return true, NAMES[totem[1]], totem[2], totem[3], 1, 1, totem[1]
        end
        -- env.points: the combo points on the target; env.hidesPoints: the client hides them
        env.GetComboPoints = function(unit, target)
            H.same({ unit, target }, { "player", "target" }, "the points on the target")
            return env.hidesPoints and SECRET or env.points or 0
        end
        env.C_SpellBook = { IsSpellKnown = function(id) return env.known[id] == true end }
        -- env.talents: the points per skill line of each talent group, env.talentGroup the one in use (1); each group has a
        -- config of its own with one tree. env.talentReads counts the looks at them
        env.talentReads = 0
        env.C_SpecializationInfo = {
            GetActiveSpecGroup = function() return env.talentGroup or 1 end,
            GetCombatConfigIDForSpecGroup = function(group) return env.talents and env.talents[group] and 1000 + group or nil end
        }
        env.C_Traits = {
            GetConfigInfo = function(configID)
                env.talentReads = env.talentReads + 1
                return configID and { treeIDs = { 7 } } or nil
            end,
            GetGroupDisplayInfoByTreeID = function()
                local list = {}
                for index, skillLine in ipairs(({ HUNTER = { 50, 163, 51 }, WARRIOR = { 26, 256, 257 },
                    DRUID = { 574, 134, 573 } })[class] or { 594, 267, 184 }) do
                    list[index] = { groupID = 20 + index, skillLineID = skillLine, displayName = "Baum " .. index }
                end
                return list
            end,
            -- env.traits: { spellID, rank } of each talent of the tree
            GetTreeNodes = function()
                local list = {}
                for index in ipairs(env.traits or {}) do list[index] = 300 + index end
                return list
            end,
            GetNodeInfo = function(_, nodeID)
                return { entryIDs = { nodeID + 100 }, activeRank = env.traits[nodeID - 300][2],
                    activeEntry = { entryID = nodeID + 100, rank = 1 } }
            end,
            GetEntryInfo = function(_, entryID) return { definitionID = entryID + 100 } end,
            GetDefinitionInfo = function(definitionID) return { spellID = env.traits[definitionID - 500][1] } end,
            GetGroupCurrencyInfo = function(configID, groupIDs)
                local list = {}
                for index, groupID in ipairs(groupIDs) do
                    list[index] = { traitNodeGroupID = groupID, currencyInfos = { { spent = env.talents[configID - 1000][index] } } }
                end
                return list
            end
        }
        env.GetInventoryItemID = function(_, slot) return slot == 16 and env.weapon and 1 or nil end
        -- env.itemClass: the main hand's class and subclass (a mace); env.offHand: true, false or SECRET; env.enchants:
        -- [0] main hand, [1] off hand, { enchantType, enchantID, seconds left, charges } each; env.enchantReads counts
        env.C_Item = {
            -- env.bags: [item ID] = its count or SECRET
            GetItemCount = function(itemID, ...)
                for index = 1, 4 do H.eq(select(index, ...), false, "the bags only") end
                env.countReads = (env.countReads or 0) + 1
                return env.bags and env.bags[itemID] or 0
            end,
            -- env.cooldowns: [item ID] = { start, duration }, each a number or SECRET; env.unloaded: [item ID] = true while
            -- the client has not loaded it
            GetItemCooldown = function(itemID)
                local cooldown = env.cooldowns and env.cooldowns[itemID] or { 0, 0 }
                return cooldown[1], cooldown[2], true
            end,
            IsItemDataCachedByID = function(itemID) return not (env.unloaded and env.unloaded[itemID]) end,
            -- env.itemNames: [item ID] = its name or SECRET, once the client has loaded it; env.loads: what it was asked to load
            GetItemNameByID = function(itemID) return env.itemNames and env.itemNames[itemID] end,
            RequestLoadItemDataByID = function(itemID)
                env.loads = env.loads or {}
                env.loads[#env.loads + 1] = itemID
            end,
            GetItemInfoInstant = function() return 1, nil, nil, nil, nil, unpack(env.itemClass or { 2, 5 }) end,
            GetWeaponEnchantInfo = function(slot)
                env.enchantReads = (env.enchantReads or 0) + 1
                local list = {}
                for index, info in ipairs(env.enchants and env.enchants[slot] or {}) do
                    list[index] = { hasEnchant = info[1] ~= nil, enchantType = info[1] or 0, enchantID = info[2] or 0,
                        timeLeft = info[3] == SECRET and SECRET or (info[3] or 0) * 1000, charges = info[4] or 0,
                        enchantIconID = info[2] == SECRET and SECRET or (info[2] or 0) + 1000 }
                end
                return list
            end
        }
        -- env.shield: whether one is in the off hand, SECRET, or "refused"; env.shieldReads counts the looks
        env.C_PaperDollInfo = {
            OffhandHasWeapon = function() return env.offHand or false end,
            OffhandHasShield = function()
                env.shieldReads = (env.shieldReads or 0) + 1
                if env.shield == "refused" then error("no access") end
                return env.shield or false
            end
        }
        env.C_TooltipInfo = { GetInventoryItem = function()
            return { lines = { { leftText = "Hammer" }, { leftText = "Two-Hand", rightText = "Mace" },
                { leftText = "100 - 150 Damage", rightText = env.weapon } } }
        end }
        local category = { GetID = function() return 1 end }
        env.Settings = {
            RegisterCanvasLayoutCategory = function() return category end,
            RegisterCanvasLayoutSubcategory = function() return category end,
            RegisterAddOnCategory = function() end,
            OpenToCategory = function(id) env.openedCategory = id end
        }
        local create = env.CreateFrame
        env.CreateFrame = function(...)
            local frame = create(...)
            local setText = frame.SetText
            function frame:SetText(text)
                setText(self, text)
                texts[text] = true
            end
            return frame
        end
    end)
    -- env.extraSpell: one more entry of Spells.lua, env.extraReminder: of the reminders' registry
    ns.SPELLS[#ns.SPELLS + 1] = env.extraSpell
    ns.REMINDERS[#ns.REMINDERS + 1] = env.extraReminder
    env.FireEvent("ADDON_LOADED", "ForeverSpellTimers")
    env.FireEvent("PLAYER_LOGIN")
    env.FireEvent("PLAYER_ENTERING_WORLD", env.isLogin == true)
    env.FlushTimers()
    return ns, env, texts
end

-- The shown bars as "label time" texts, after the next frame
local function Bars(env)
    env.FlushTimers()
    env.ForeverSpellTimersFrame.scripts.OnUpdate()
    local list, index = {}, 1
    while env["ForeverSpellTimersBar" .. index] do
        local bar = env["ForeverSpellTimersBar" .. index]
        if env.ForeverSpellTimersFrame:IsShown() and bar:IsShown() then
            list[#list + 1] = bar.label.shownText .. " " .. bar.timeText.shownText
        end
        index = index + 1
    end
    return list
end

local function Cast(env, spellID)
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", spellID)
end

H.test("a Hunter: a bar per hawk, gone with death; the client can refuse his buffs", function()
    local _, env = Load("HUNTER")
    env.refuse = true
    Cast(env, HAWK)
    env.clock = 106
    Cast(env, HAWK)
    H.same(Bars(env), { "Hawk 12.0", "Hawk 18.0" }, "two hawks")
    H.same(env.ForeverSpellTimersBar1.status.color, { 0, 1, 1 }, "cyan")
    H.eq(env.ForeverSpellTimersBar1.icon.texture, "icon" .. HAWK, "icon")
    Cast(env, SECRET)
    H.eq(#Bars(env), 2, "a hidden cast starts nothing")
    env.FireEvent("PLAYER_DEAD")
    H.same(Bars(env), {}, "dead")
end)

H.test("a Paladin: the seal's bar out of combat, cast in combat and ended there", function()
    local _, env = Load("PALADIN")
    env.buffs = { { 1, MIGHT, 400, 300 }, { 2, COMMAND, 125, 30 } }
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.same(Bars(env), { "Seal of Command 25.0" }, "read from the buff")

    for _, hiddenTable in ipairs({ false, true }) do
        env.hiddenTable = hiddenTable
        env.fighting = true
        env.clock = env.clock + 20
        local id = env.clock
        env.buffs = { { 1, MIGHT, 400, 300 }, { id, COMMAND, env.clock + 30, 30 } }
        Cast(env, COMMAND)
        H.same(Bars(env), { "Seal of Command 30.0" }, "cast in combat")
        env.clock = env.clock + 1.1
        env.FireEvent("UNIT_AURA", "player", SECRET)
        H.same(Bars(env), { "Seal of Command 28.9" }, "goes on in combat")
        env.clock = env.clock + 1
        env.buffs = { { 1, MIGHT, 400, 300 } }
        env.FireEvent("UNIT_AURA", "player", SECRET)
        H.same(Bars(env), {}, "ended in combat")
    end

    env.refuse = true
    Cast(env, COMMAND)
    env.clock = env.clock + 10
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.same(Bars(env), { "Seal of Command 20.0" }, "a refused buff list leaves the bar to its time")
end)

H.test("on and off: the AddOn and one spell; what is saved stays", function()
    local ns, env = Load("PALADIN", { width = 300 })
    local slash = env.SlashCmdList.FST
    env.buffs = { { 2, COMMAND, 130, 30 } }
    slash("off")
    env.FireEvent("UNIT_AURA", "player")
    H.same(Bars(env), {}, "off")
    slash("on")
    H.same(Bars(env), { "Seal of Command 30.0" }, "on: the seal that runs is found")
    ns.SetOption("spells.paladinSeals.enabled", false)
    H.same(Bars(env), {}, "the seals off")
    env.printed = {}
    slash("test")
    H.eq(env.printed[1]:find("switched off", 1, true) ~= nil, true, "no test bars then: " .. env.printed[1])
    ns.SetOption("spells.paladinSeals.enabled", true)
    ns.SetOption("spells.paladinSeals.color", { r = 0, g = 0, b = 1 })
    H.same(Bars(env), { "Seal of Command 30.0" }, "on again")
    H.same(env.ForeverSpellTimersBar1.status.color, { 0, 0, 1 }, "the new color")
    H.eq(env.ForeverSpellTimersSettings.width, 300, "saved width")
end)

-- A control of the settings page by the end of its name
local function Control(env, name)
    return env["ForeverSpellTimersSettings" .. name]
end

H.test("the warning color on a running bar, and the color picker with opacity (FRV-589)", function()
    local ns, env = Load("HUNTER")
    local function Look()
        env.ForeverSpellTimersFrame.scripts.OnUpdate()
        local status = env.ForeverSpellTimersBar1.status
        return { status.color[1], status.color[2], status.color[3], status.opacity }
    end
    env.SlashCmdList.FST("test")
    env.clock = 109
    H.same(Look(), { 0, 1, 1, 1 }, "off by default: the hawk's color, solid")
    H.eq(Control(env, "WarnColor").isOn, false, "its color is greyed")
    ns.SetOption("warnUnder", 5)
    H.eq(Control(env, "WarnColor").isOn, true, "it counts now")
    env.clock = 106
    H.same(Look(), { 0, 1, 1, 1 }, "6 s left")
    env.clock = 107.5
    H.same(Look(), { 1, 0.15, 0.1, 1 }, "4.5 s left")
    ns.SetOption("warnOpacity", 50)
    H.same(Look(), { 1, 0.15, 0.1, 0.5 }, "the opacity alone changed")

    -- as the client's: it can tell of a change while it opens, with the opacity of the color it showed before
    local picker = { rgb = { 0, 0, 1 }, alpha = 0.1 }
    env.ColorPickerFrame = picker
    function picker:GetColorRGB() return unpack(self.rgb) end
    function picker:GetColorAlpha() return self.alpha end
    function picker:SetupColorPickerAndShow(info)
        self.info = info
        info.swatchFunc()
        self.alpha = info.opacity
    end
    local hawk = ns.GetDB().spells.summonHawk
    Control(env, "summonHawkColor").scripts.OnClick()
    H.same({ hawk.color, hawk.opacity, picker.info.hasOpacity, picker.info.opacity },
        { { r = 0, g = 1, b = 1 }, 100, true, 1 }, "opening changes nothing")
    picker.alpha = 0.6
    picker.info.opacityFunc()
    H.same({ hawk.color, hawk.opacity }, { { r = 0, g = 0, b = 1 }, 60 }, "both follow the picker")
    picker.info.cancelFunc()
    H.same({ hawk.color, hawk.opacity }, { { r = 0, g = 1, b = 1 }, 100 }, "both back on Cancel")
end)

-- "Reset to default" of the Unsealed Wrath card, confirmed
local function ResetCard(env)
    Control(env, "ResetUnsealedWrath").scripts.OnClick()
    env.popup.callback()
end

H.test("the settings page: a tab per class on every character, each class's spells editable", function()
    local ns, env, texts = Load("MONK")
    for index, name in ipairs({ "General", "Hunter", "Paladin", "Priest", "Mage", "Warlock", "Warrior", "Rogue", "Druid",
        "Shaman" }) do
        H.eq(Control(env, "Tab" .. index).shownText, name, "tab " .. index)
    end
    H.eq(Control(env, "Tab11"), nil, "no more tabs")
    H.eq(env.ForeverSpellTimersSettingsPanel.minTabWidth, 58, "narrow enough for the ten")
    H.eq(texts["Summon Hawk"] and texts["Seals"], true, "a card per spell")
    for _, key in ipairs({ "summonHawk", "paladinSeals" }) do
        H.eq(Control(env, key).isOn, true, key .. " can be set by another class")
        Control(env, key).checked = false
        Control(env, key).scripts.OnClick(Control(env, key))
        H.eq(ns.GetDB().spells[key].enabled, false, key .. " is saved")
    end
    Control(env, "Tab3").scripts.OnClick()
    H.eq(Control(env, "Scroll3"):IsShown() and not Control(env, "Scroll1"):IsShown(), true, "a click shows its tab")

    Cast(env, HAWK)
    H.same(Bars(env), {}, "a class without spells has no bars")
    H.eq(Control(env, "Test").isOn, false, "nor test bars")
    env.printed = {}
    env.SlashCmdList.FST("test")
    H.eq(env.printed[1]:find("No spells of your class are tracked yet. Spell Timers has timers for: Hunter, Paladin, Priest, Mage, "
        .. "Warlock, Warrior, Rogue, Druid, Shaman", 1, true) ~= nil, true, "/fst test says why: " .. env.printed[1])
    ns.SetOption("enabled", false)
    H.eq(Control(env, "WidthInput").isOn or Control(env, "summonHawk").isOn, false, "greyed while it is off")
    H.eq(Control(env, "Enabled").isOn, true, "but for the switch itself")
end)

H.test("a class without tracked spells is told so on the page, by /fst and by Test Bars (FRV-942)", function()
    -- the lines of a control's tooltip
    local function Tip(env, name)
        local lines = {}
        env.GameTooltip = { SetOwner = function() end, Show = function() end, Hide = function() end,
            SetText = function(_, text) lines[1] = text end, AddLine = function(_, text) lines[#lines + 1] = text end }
        Control(env, name).scripts.OnEnter(Control(env, name))
        return lines
    end
    local LINE = "Nothing is tracked for a Monk yet. Spell Timers has timers for: Hunter, Paladin, Priest, Mage, Warlock, "
        .. "Warrior, Rogue, Druid, Shaman."
    local _, env, texts = Load("MONK")
    H.eq(texts[LINE], true, "the page's line")
    H.eq(Tip(env, "Test")[3], LINE, "Test Bars' tooltip")
    env.printed = {}
    env.SlashCmdList.FST("")
    H.eq(env.printed[1]:find(LINE, 1, true) ~= nil and env.printed[2]:find("Available commands", 1, true) ~= nil, true,
        "/fst: above the commands")

    _, env, texts = Load("MONK", nil, function(other)
        other.extraSpell = { key = "shout", class = "EVOKER", name = "Shout", note = "", track = "cast",
            spellIDs = { 1 }, duration = 10, max = 1, color = { r = 1, g = 0, b = 0 }, enabled = true }
    end)
    H.eq(texts[LINE:sub(1, -2) .. ", Evoker."], true, "another class")
    H.eq(Control(env, "Tab11").shownText, "Evoker", "and its tab")

    for _, class in ipairs({ "HUNTER", "PALADIN", "PRIEST", "MAGE", "WARLOCK", "WARRIOR", "ROGUE", "DRUID", "SHAMAN" }) do
        _, env, texts = Load(class)
        for text in pairs(texts) do
            H.eq(text:find("Nothing is tracked", 1, true), nil, class .. "'s page")
        end
        H.eq(#Tip(env, "Test"), 2, class .. ": no reason at Test Bars")
        env.printed = {}
        env.SlashCmdList.FST("")
        H.eq(env.printed[1]:find("Available commands", 1, true) ~= nil, true, class .. "'s /fst")
    end
end)

H.test("/fst options opens the settings page on every class, not in combat (FRV-941)", function()
    for _, class in ipairs({ "WARLOCK", "HUNTER", "PALADIN" }) do
        local ns, env = Load(class)
        local slash = env.SlashCmdList.FST
        slash("options")
        H.eq(env.openedCategory, 1, class .. ": the page opens")
        env.openedCategory, env.printed = nil, {}
        slash("options extra")
        H.eq(env.printed[1]:find("Wrong number of arguments for 'options' (expected 0)", 1, true) ~= nil, true, "an argument")
        env.fighting, env.printed = true, {}
        slash("options")
        H.eq(env.openedCategory, nil, "not in combat")
        H.eq(env.printed[1]:find("Not available in combat", 1, true) ~= nil, true, "and says so")
        local opened = 0
        ns.OpenSettings = function() opened = opened + 1 end
        slash("OPTIONS")
        H.eq(opened, 1, "through ns.OpenSettings")
        for _, command in ipairs({ "", "help" }) do
            env.printed = {}
            slash(command)
            H.eq(table.concat(env.printed, "\n"):find("/fst options ", 1, true) ~= nil, true, "in the list")
        end
    end
end)

H.test("/fst: test, debug in and out of combat, help and errors", function()
    local _, env = Load("PALADIN")
    local slash = env.SlashCmdList.FST
    H.eq(env.SLASH_FST1, "/fst", "command")
    slash("test")
    H.same(Bars(env), { "Seal of Righteousness 30.0" }, "test bar")
    env.buffs = { { 2, COMMAND, 130, 30 } }
    env.C_Secrets = { ShouldAurasBeSecret = function() return env.fighting == true end,
        GetSpellAuraSecrecy = function() return 2 end }
    env.Enum = { SecrecyLevel = { NeverSecret = 0, ContextuallySecret = 2 } }
    Cast(env, COMMAND)
    env.FlushTimers()
    for _, case in ipairs({ { false, "1 listed, 0 hidden", "no (spell 20375: ContextuallySecret)" },
        { true, "1 listed, 1 hidden", "yes (spell 20375: ContextuallySecret)" } }) do
        env.fighting = case[1]
        env.printed = {}
        slash("debug")
        local text = table.concat(env.printed, "\n")
        H.eq(text:find(case[2], 1, true) ~= nil, true, case[2])
        H.eq(text:find(case[3], 1, true) ~= nil, true, case[3])
        H.eq(text:find("follows 1 buffs", 1, true) ~= nil, true, "the bar's buff")
    end
    env.printed = {}
    slash("test")
    H.eq(env.printed[1]:find("Real bars are running", 1, true) ~= nil, true, "no test over a real seal")
    env.printed = {}
    slash("")
    H.eq(#env.printed, 11, "help")
    H.eq(table.concat(env.printed, "\n"):find("/fst debug timing", 1, true), nil, "the forms of debug are not in it")
    env.printed = {}
    slash("debug help")
    H.eq(#env.printed, 7, "but in /fst debug help")
    env.printed = {}
    slash("dance")
    H.eq(env.printed[1]:find("find subcommand 'dance'", 1, true) ~= nil, true, "an unknown subcommand")
    env.printed = {}
    slash("debug dance")
    H.eq(#env.printed == 1 and env.printed[1]:find("Invalid value 'dance' for 'debug' (expected timing, reminders, health <number>, health off or help)",
        1, true) ~= nil,
        true, "nor an unknown debug")
end)

H.test("a Hawk Timer that is still loaded is named once at a login (FRV-946)", function()
    for _, isOldLoaded in ipairs({ true, false }) do
        local _, env = Load("HUNTER", nil, function(env)
            env.C_AddOns = env.C_AddOns or {}
            env.C_AddOns.IsAddOnLoaded = function(name)
                local isLoaded = isOldLoaded and name == "ForeverHawkTimer"
                return isLoaded, isLoaded
            end
            env.isLogin = true
        end)
        local function Hints()
            local _, count = table.concat(env.printed, "\n"):gsub("Delete the folder ForeverHawkTimer from Interface/AddOns", "")
            return count
        end
        H.eq(Hints(), isOldLoaded and 1 or 0, "at the login")
        env.FireEvent("PLAYER_ENTERING_WORLD", false, false)
        H.eq(Hints(), isOldLoaded and 1 or 0, "not again at a loading screen")
    end
    local _, env = Load("HUNTER", nil, function(env)
        env.C_AddOns = env.C_AddOns or {}
        env.C_AddOns.IsAddOnLoaded = function() return true, true end
    end)
    H.eq(table.concat(env.printed, "\n"):find("Hawk Timer", 1, true), nil, "nor after a /reload")
end)

H.test("a spell's card says when the character has not learned it yet (FRV-946)", function()
    local HAWK_LINE, SEAL_LINE = "Your character has not learned Summon Hawk yet.", "Your character has not learned a seal yet."
    local _, _, texts = Load("MAGE")
    H.eq(texts[HAWK_LINE] or texts[SEAL_LINE], nil, "nothing on another class")
    _, _, texts = Load("PALADIN")
    H.eq(texts[HAWK_LINE] or texts[SEAL_LINE], nil, "nor for a Paladin with a seal")
    _, _, texts = Load("PALADIN", nil, function(env) env.known = {} end)
    H.eq(texts[SEAL_LINE], true, "a Paladin without one")
    H.eq(texts[HAWK_LINE], nil, "but not the Hunter's line")

    local ns, env, hunterTexts = Load("HUNTER")
    H.eq(hunterTexts[HAWK_LINE], true, "a Hunter without the talent")
    H.eq(ns.GetUnlearnedLine(ns.classSpells[1]), HAWK_LINE, "the line")
    env.known[1293526] = true
    H.eq(ns.GetUnlearnedLine(ns.classSpells[1]), nil, "any rank will do")
    -- the open page follows a change of the talents
    env.known[1293526] = nil
    hunterTexts[HAWK_LINE] = nil
    env.ForeverSpellTimersSettingsPanel.IsVisible = function() return true end
    env.FireEvent("SPELLS_CHANGED")
    H.eq(hunterTexts[HAWK_LINE], true, "read again on SPELLS_CHANGED")
end)

H.test("the default font: Arial Narrow, or the client's own where the language needs it (FRV-946)", function()
    for _, case in ipairs({ { nil, "Fonts\\ARIALN.TTF", "Arial Narrow" }, { "fonts/arialn.ttf", "Fonts\\ARIALN.TTF", "Arial Narrow" },
        { "Fonts\\2002.ttf", "Fonts\\2002.TTF", "2002" }, { "Fonts\\ARKai_C.ttf", "Fonts\\ARKai_C.ttf", "The game's font" } }) do
        local ns, env = Load("HUNTER", nil, function(env)
            env.NumberFontNormal = case[1] and { GetFont = function() return case[1], 14, "OUTLINE" end } or nil
        end)
        H.eq(ns.GetDB().wrathHelper.cast.font, case[2], "the helper's")
        H.eq(ns.FontName(case[2]), case[3], "its name in the list")
        H.eq(ns.FontChoices()[1].path, "Fonts\\ARIALN.TTF", "Arial Narrow stays a choice")
        Cast(env, HAWK)
        H.eq(#Bars(env), 1, "a bar")
        H.eq(env.ForeverSpellTimersBar1.label.font, case[2], "the bars'")
    end
end)

-- The helper's line, nil while it is hidden
local function FullHelper(env)
    env.FlushTimers()
    local helper = env.ForeverSpellTimersSealHelper
    return helper:IsShown() and helper.line.shownText or nil
end

-- A text without the time left at its end
local function WithoutTime(text)
    return text and (text:gsub(" %(%d+ seconds? left%)$", ""))
end

-- The helper's line without the time left
local function Helper(env)
    return WithoutTime(FullHelper(env))
end

-- The same right now, before any timer of the next frame has run
local function Now(env)
    local helper = env.ForeverSpellTimersSealHelper
    return WithoutTime(helper:IsShown() and helper.line.shownText or nil)
end

-- A Paladin with the talent and a weapon of this speed
local function LoadRet(speed)
    return Load("PALADIN", nil, function(env)
        env.known[TALENT] = true
        env.weapon = speed
    end)
end

-- Start or end a fight, with the client hiding the buffs meanwhile
local function Fight(env, on)
    env.fighting = on
    env.FireEvent(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
end

-- Cast a seal; its buff is there from then on
local function CastSeal(env, spellID)
    env.buffs = { { env.clock, spellID, env.clock + 30, 30 } }
    Cast(env, spellID)
end

-- A seal the player sends: the client tells UNIT_SPELLCAST_SENT and UNIT_SPELLCAST_SUCCEEDED on one frame
local function SendSeal(env, spellID)
    env.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", spellID)
    CastSeal(env, spellID)
end

-- A swing of the main hand. One that lands (WOUND) changes an Echo buff, and the client tells that change of the
-- player's buffs on the swing's own frame, or auraDelay seconds later; what came of the swing is told with the hit on
-- the screen half a second later (nil: nothing told), as in the maintainer's fight log (FRV-846)
local function Swing(env, outcome, auraDelay)
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    if outcome == "WOUND" then
        env.clock = env.clock + (auraDelay or 0)
        env.FireEvent("UNIT_AURA", "player", SECRET)
    end
    env.clock = env.clock + 0.5
    if outcome then env.FireEvent("UNIT_COMBAT", "target", outcome, "", SECRET, 1) end
    env.clock = env.clock + 0.12
end

H.test("Unsealed Wrath: the next step through a fight with hidden buffs, the buff's word after it", function()
    local ns, env = LoadRet("Speed 2.80")
    H.eq(Helper(env), nil, "nothing to do out of a fight")
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Righteousness", "a fight without a seal")
    H.eq(env.ForeverSpellTimersSealHelper.icon.texture, "icon" .. RIGHTEOUSNESS, "its icon")
    CastSeal(env, RIGHTEOUSNESS)
    H.eq(Helper(env), "Keep hitting 0/3", "the seal is up")
    Swing(env, "WOUND")
    H.eq(Helper(env), "Keep hitting 1/3", "a hit")
    Swing(env, "PARRY")
    H.eq(Helper(env), "Keep hitting 1/3", "a parry")
    env.FireEvent("PLAYER_SWING", 3, 1)
    env.FireEvent("PLAYER_SWING", 3, SECRET)
    H.eq(Helper(env), "Keep hitting 1/3", "the off hand and a hidden swing do not count")
    Swing(env, "WOUND")
    H.eq(Helper(env), "Keep hitting 2/3", "two hits")
    Swing(env, "WOUND")
    H.eq(Helper(env), "Cast Seal of Command", "enough stacks")
    CastSeal(env, COMMAND)
    H.eq(Helper(env), "Hit to release 3", "the other seal")
    Swing(env, "WOUND")
    H.eq(Helper(env), "Cast Seal of Righteousness", "released")
    CastSeal(env, RIGHTEOUSNESS)
    Swing(env, "WOUND")
    H.eq(Helper(env), "Keep hitting 1/3", "the next round")

    env.buffs = { { 9, RIGHTEOUSNESS, env.clock + 20, 30 } }
    env.echo = { 3, env.clock + 10 }
    Fight(env, false)
    H.eq(Helper(env), "Pre-cast Seal of Command", "the stacks left after the fight keep their step (FRV-847)")
    ns.SetOption("wrathHelper.conditions.stacksLeft", false)
    H.eq(Helper(env), nil, "without that nothing out of a fight, also while a seal runs")
    env.fighting = false
    env.FireEvent("PLAYER_REGEN_DISABLED")
    H.eq(Helper(env), "Cast Seal of Command", "a new fight starts with the buff's own stacks")
end)

H.test("Unsealed Wrath: the time left counts down on its own, without starting the text's effect again (FRV-846)", function()
    local ns, env = LoadRet("Speed 2.80")
    ns.SetOption("wrathHelper.swing.effect", "pulse")
    ns.SetOption("wrathHelper.swing.repeatMode", "once")
    -- what the next frame shows, with the seal's bar and without it
    local function At(clock)
        env.clock = clock
        env.ForeverSpellTimersFrame.scripts.OnUpdate()
        env.ForeverSpellTimersSealHelper.scripts.OnUpdate()
        return FullHelper(env)
    end
    Fight(env, true)
    CastSeal(env, RIGHTEOUSNESS)
    H.eq(FullHelper(env), "Keep hitting 0/3", "no stacks, no time")
    Swing(env, "WOUND")
    local hit = env.clock - 0.62
    H.eq(FullHelper(env), "Keep hitting 1/3 (15 seconds left)", "the first stack")
    local group = env.ForeverSpellTimersSealHelper.line.group
    local played = group.count
    H.eq(At(hit + 3.5), "Keep hitting 1/3 (12 seconds left)", "3 seconds later")
    H.eq(At(hit + 6.5), "Keep hitting 1/3 (9 seconds left)", "6 seconds later")
    H.eq(group.count, played, "the effect did not start again")
    env.clock = hit + 5
    for _ = 1, 2 do Swing(env, "WOUND") end
    H.eq(FullHelper(env), "Cast Seal of Command", "a cast has no time")
    hit = env.clock - 0.62
    CastSeal(env, COMMAND)
    H.eq(At(hit + 13.5), "Hit to release 3 (2 seconds left)", "the releasing swing")
    H.eq(At(hit + 14.5), "Hit to release 3 (1 second left)", "the last second")
    H.eq(At(hit + 15.1), "Cast Seal of Righteousness", "too late")
end)

H.test("Unsealed Wrath: each text changes on the client's own event, with no timer and nothing counted ahead (FRV-846)", function()
    local _, env = LoadRet("Speed 2.80")
    Fight(env, true)
    env.FlushTimers()
    CastSeal(env, RIGHTEOUSNESS)
    H.eq(Now(env), "Keep hitting 0/3", "a seal cast: on UNIT_SPELLCAST_SUCCEEDED")
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    H.eq(Now(env), "Keep hitting 0/3", "the swing alone counts nothing ahead")
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Now(env), "Keep hitting 1/3", "its change of the buffs on the same frame counts it there")
    -- the maintainer's log: Holy Strike parried 0.22 s after a swing that landed, the swing's own hit told later
    env.clock = env.clock + 0.22
    env.FireEvent("UNIT_COMBAT", "target", "PARRY", "", SECRET, 1)
    env.clock = env.clock + 0.4
    env.FireEvent("UNIT_COMBAT", "target", "WOUND", "", SECRET, 1)
    H.eq(Now(env), "Keep hitting 1/3", "another attack's parry takes nothing back")
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    env.clock = env.clock + 0.11
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Now(env), "Keep hitting 2/3", "a change one server tick later")
    env.clock = env.clock + 3
    env.FireEvent("UNIT_AURA", "player", SECRET)
    env.FireEvent("PLAYER_SWING", 3, 0)
    H.eq(Now(env), "Cast Seal of Command", "a change just before the swing, on its frame")
    CastSeal(env, COMMAND)
    H.eq(Now(env), "Hit to release 3", "the other seal: on its cast")
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Now(env), "Cast Seal of Righteousness", "released on the swing's frame")
end)

H.test("Unsealed Wrath: a releasing swing that misses, is dodged or parried keeps the stacks and the release step (FRV-846)", function()
    for _, outcome in ipairs({ "MISS", "DODGE", "PARRY" }) do
        local _, env = LoadRet("Speed 2.80")
        Fight(env, true)
        CastSeal(env, RIGHTEOUSNESS)
        for _ = 1, 3 do Swing(env, "WOUND") end
        CastSeal(env, COMMAND)
        Swing(env, outcome)
        -- the client's next change of the buffs, long after the swing: another buff
        env.clock = env.clock + 0.4
        env.FireEvent("UNIT_AURA", "player", SECRET)
        H.eq(Helper(env), "Hit to release 3", outcome .. ": the stacks stay")
        Swing(env, "WOUND")
        H.eq(Helper(env), "Cast Seal of Righteousness", outcome .. ": the next hit releases them")
    end
end)

H.test("Unsealed Wrath: a seal cast right after an avoided release is not that swing's change of the buffs (FRV-846)", function()
    for _, outcome in ipairs({ "MISS", "DODGE", "PARRY" }) do
        local _, env = LoadRet("Speed 2.80")
        Fight(env, true)
        CastSeal(env, RIGHTEOUSNESS)
        for _ = 1, 3 do Swing(env, "WOUND") end
        CastSeal(env, COMMAND)
        env.FireEvent("UNIT_AURA", "player", SECRET)
        H.eq(Now(env), "Hit to release 3", outcome .. ": ready")
        -- the release is avoided, and a seal is cast 0.2 s later: the client tells the cast, then its change of the
        -- buffs on the same frame, as in the maintainer's log
        env.clock = env.clock + 3
        env.FireEvent("PLAYER_SWING", 3, 0)
        env.clock = env.clock + 0.2
        SendSeal(env, RIGHTEOUSNESS)
        env.FireEvent("UNIT_AURA", "player", SECRET)
        H.eq(Now(env), "Cast Seal of Command", outcome .. ": the 3 stacks stay")
        env.clock = env.clock + 0.3
        env.FireEvent("UNIT_COMBAT", "target", outcome, "", SECRET, 1)
        H.eq(Helper(env), "Cast Seal of Command", outcome .. ": also after the hit's report")
    end
    -- a cast on the swing's own frame, after it: the change there is the swing's too (the log: 3 of 38 casts)
    local _, env = LoadRet("Speed 2.80")
    Fight(env, true)
    CastSeal(env, RIGHTEOUSNESS)
    for _ = 1, 3 do Swing(env, "WOUND") end
    CastSeal(env, COMMAND)
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    SendSeal(env, RIGHTEOUSNESS)
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Now(env), "Keep hitting 0/3", "released on that frame")
end)

H.test("Unsealed Wrath: Seal of Command's hit, told as a cast without SENT, is no cast of the player's (FRV-846)", function()
    local _, env = LoadRet("Speed 2.80")
    Fight(env, true)
    CastSeal(env, RIGHTEOUSNESS)
    for _ = 1, 3 do Swing(env, "WOUND") end
    CastSeal(env, COMMAND)
    -- a release that landed, its result one server tick later: the seal's hit (20424) is told there as a cast without
    -- UNIT_SPELLCAST_SENT, just before the swing's change of the buffs (the maintainer's log)
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    env.clock = env.clock + 0.09
    Cast(env, 20424)
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Now(env), "Cast Seal of Righteousness", "the release counts")
    -- a spell with a cast time (Holy Light): SENT on an earlier frame, SUCCEEDED on the swing's late tick
    local HOLY_LIGHT = 3472
    SendSeal(env, RIGHTEOUSNESS)
    env.clock = env.clock + 1.5
    env.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "Cast-2", HOLY_LIGHT)
    env.clock = env.clock + 1.5
    env.FireEvent("PLAYER_SWING", 3, 0)
    env.clock = env.clock + 0.09
    Cast(env, HOLY_LIGHT)
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Now(env), "Keep hitting 1/3", "a stack, its change one tick late with the cast's end")
end)

H.test("While stacks are left: on by default, the step for the stacks left until they run out (FRV-847)", function()
    local ns, env = LoadRet("Speed 2.80")
    local function At(clock)
        env.clock = clock
        env.ForeverSpellTimersFrame.scripts.OnUpdate()
        env.ForeverSpellTimersSealHelper.scripts.OnUpdate()
        return FullHelper(env)
    end
    H.eq(Control(env, "StacksLeft").checked, true, "on by default")
    Fight(env, true)
    CastSeal(env, RIGHTEOUSNESS)
    for _ = 1, 2 do Swing(env, "WOUND") end
    local last = env.clock - 0.62
    -- after the fight the client shows the buff again
    env.echo = { 2, last + 15 }
    env.clock = last + 3
    Fight(env, false)
    H.eq(FullHelper(env), "Keep hitting 2/3 (12 seconds left)", "the fight is over, the stacks are left")
    H.eq(At(last + 10.5), "Keep hitting 2/3 (5 seconds left)", "it counts down")
    Control(env, "StacksLeft").checked = false
    Control(env, "StacksLeft").scripts.OnClick(Control(env, "StacksLeft"))
    H.eq(ns.GetDB().wrathHelper.conditions.stacksLeft, false, "saved")
    H.eq(Helper(env), nil, "off: gone at once")
    ResetCard(env)
    H.eq(Control(env, "StacksLeft").checked and Helper(env), "Keep hitting 2/3", "Reset to default brings it back")
    H.eq(At(last + 15.1), nil, "gone when they run out")
    env.echo = { 3, env.clock + 9 }
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(FullHelper(env), "Pre-cast Seal of Command", "3 stacks: the seal that releases them, without a time")
end)

H.test("/fst debug timing: what the client tells and when the text follows, without a secret in it (FRV-846)", function()
    local ns, env = LoadRet("Speed 2.80")
    local slash = env.SlashCmdList.FST
    slash("debug timing")
    env.printed = {}
    Fight(env, true)
    env.FireEvent("UNIT_SPELLCAST_SENT", "player", "Target", "Cast-1", RIGHTEOUSNESS)
    CastSeal(env, RIGHTEOUSNESS)
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.eq(Helper(env), "Keep hitting 0/3", "the next frame")
    Swing(env, "WOUND")
    H.eq(Helper(env), "Keep hitting 1/3", "the helper goes on")
    env.FireEvent("UNIT_AURA", "player", { updatedAuraInstanceIDs = { 7, SECRET }, addedAuras = { { hidden = true } } })
    env.FireEvent("UNIT_COMBAT", "target", SECRET, SECRET, SECRET, SECRET)
    env.FireEvent("PLAYER_SWING", SECRET, SECRET)
    Cast(env, SECRET)
    local log = env.ForeverSpellTimersSettings.timingLog
    local text = table.concat(log, "\n")
    for _, part in ipairs({ "0.0 0.0 START version 0.0.0-test, latency 20 / 30 ms, 60 frames per second, weapon speed 2.8, "
        .. "righteousness then command", "PLAYER_REGEN_DISABLED", "UNIT_SPELLCAST_SENT 21084 Seal of Righteousness, seal righteousness",
        "UNIT_SPELLCAST_SUCCEEDED 21084 Seal of Righteousness, seal righteousness",
        "UNIT_AURA payload hidden; buffs +100; Echo hidden",
        "3000.0 3000.0 PLAYER_SWING type 0, next in 3 s, seal righteousness",
        "3000.0 3000.0 UNIT_AURA payload hidden; same buffs; Echo hidden",
        "3000.0 3000.0 COUNT a landed swing with righteousness, its buff change 0 ms after it",
        "3000.0 3000.0 TEXT Keep hitting 1/3 (15 seconds left); stacks counted",
        "3500.0 3500.0 UNIT_COMBAT WOUND, flag '', school 1",
        "addedAuras hidden, updatedAuraInstanceIDs 7, updatedAuraInstanceIDs secret; same buffs",
        "UNIT_COMBAT secret, flag 'secret', school secret", "PLAYER_SWING type secret, next in secret s",
        "UNIT_SPELLCAST_SUCCEEDED secret ?" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
    end
    for i, line in ipairs(log) do H.eq(type(line), "string", "line " .. i) end

    slash("debug timing")
    local count = #log
    H.eq(env.printed[#env.printed]:find(count .. " lines", 1, true) ~= nil, true, "off: " .. env.printed[#env.printed])
    env.FireEvent("PLAYER_SWING", 3, 0)
    H.eq(#log, count, "nothing more is written")
    H.eq(ns.CleanSettings(env.ForeverSpellTimersSettings).timingLog, log, "a /reload keeps it")
    slash("debug timing")
    H.eq(#env.ForeverSpellTimersSettings.timingLog, 1, "a new one starts empty")
    for _ = 1, 5000 do env.FireEvent("PLAYER_SWING", 3, 1) end
    H.eq(#env.ForeverSpellTimersSettings.timingLog, 4000, "it has an end")

    local _, hunter = Load("HUNTER")
    hunter.printed = {}
    hunter.SlashCmdList.FST("debug timing")
    H.eq(hunter.printed[1]:find("follows the Unsealed Wrath helper", 1, true) ~= nil, true, "nothing to follow")
    H.eq(hunter.ForeverSpellTimersSettings.timingLog, nil, "no log")
end)

H.test("Always: the cycle's next step out of a fight in every state, and the other conditions greyed (FRV-875)", function()
    local ns, env = LoadRet("Speed 2.80")
    -- the client's word for the stacks and the seal that is up; seal: nil for none
    local function State(seal, stacks)
        env.clock = env.clock + 40
        env.buffs = seal and { { env.clock, seal, env.clock + 30, 30 } } or {}
        env.echo = stacks > 0 and { stacks, env.clock + 14 } or nil
        env.FireEvent("UNIT_AURA", "player", SECRET)
        return FullHelper(env)
    end
    H.eq(State(nil, 0), nil, "off by default")
    ns.SetOption("wrathHelper.conditions.always", true)
    for _, case in ipairs({
        { nil, 0, "Pre-cast Seal of Righteousness" }, { WISDOM, 0, "Pre-cast Seal of Righteousness" },
        { RIGHTEOUSNESS, 0, "Keep hitting 0/3" }, { RIGHTEOUSNESS, 2, "Keep hitting 2/3 (14 seconds left)" },
        { RIGHTEOUSNESS, 3, "Pre-cast Seal of Command" }, { COMMAND, 2, "Hit to release 2 (14 seconds left)" },
        { COMMAND, 0, "Pre-cast Seal of Righteousness" }
    }) do
        H.eq(State(case[1], case[2]), case[3], tostring(case[1]) .. " with " .. case[2])
    end
    for _, name in ipairs({ "InCombat", "AfterCombat", "AfterCombatSecondsInput", "StacksLeft", "InDungeon",
        "InBattleground" }) do
        H.eq(Control(env, name).isOn, false, name .. " is greyed")
    end
    H.eq(Control(env, "Always").isOn and Control(env, "InCombat").checked and Control(env, "InDungeon").checked, true,
        "their values stay")
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Righteousness", "a fight")
    Fight(env, false)
    ns.SetOption("wrathHelper.conditions.always", false)
    H.eq(Helper(env), nil, "switched off")
end)

H.test("In a dungeon, raid or battleground: also out of a fight by default, gone outside (FRV-875)", function()
    local ns, env = LoadRet("Speed 2.80")
    for _, case in ipairs({ { "party", "inDungeon" }, { "raid", "inDungeon" }, { "pvp", "inBattleground" },
        { "arena", "inBattleground" } }) do
        env.instance = case[1]
        env.FireEvent("PLAYER_ENTERING_WORLD")
        H.eq(Helper(env), "Pre-cast Seal of Righteousness", case[1])
        ns.SetOption("wrathHelper.conditions." .. case[2], false)
        H.eq(Helper(env), nil, case[1] .. ": its condition is off")
        ns.SetOption("wrathHelper.conditions." .. case[2], true)
        env.instance = nil
        env.FireEvent("ZONE_CHANGED_NEW_AREA")
        H.eq(Helper(env), nil, "outside")
    end
    env.instance = SECRET
    env.FireEvent("PLAYER_ENTERING_WORLD")
    H.eq(Helper(env), nil, "a hidden answer")
end)

H.test("dead, as a ghost and on a flight path nothing shows, also with Always (FRV-875)", function()
    local ns, env = LoadRet("Speed 2.80")
    ns.SetOption("wrathHelper.conditions.always", true)
    H.eq(Helper(env), "Pre-cast Seal of Righteousness", "alive")
    for _, case in ipairs({ { "dead", "PLAYER_DEAD", "PLAYER_UNGHOST" }, { "dead", "PLAYER_DEAD", "PLAYER_ALIVE" },
        { "taxi", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED" } }) do
        env[case[1]] = true
        env.FireEvent(case[2])
        H.eq(Helper(env), nil, case[2])
        env[case[1]] = nil
        env.FireEvent(case[3])
        H.eq(Helper(env), "Pre-cast Seal of Righteousness", case[3])
        -- the client's answer changes a moment after its event
        env.FireEvent(case[2])
        env[case[1]] = true
        H.eq(Helper(env), nil, case[2] .. ", the answer late")
        env.FireEvent(case[3])
        env[case[1]] = nil
        H.eq(Helper(env), "Pre-cast Seal of Righteousness", case[3] .. ", the answer late")
        env[case[1]] = SECRET
        env.FireEvent(case[2])
        H.eq(Helper(env), "Pre-cast Seal of Righteousness", case[2] .. ", a hidden answer")
        env[case[1]] = nil
    end
    -- nobody listens any more
    ns.SetOption("unsealedWrath", false)
    ns.SetOption("reminders.enabled", false)
    env.dead = true
    ns.SetOption("unsealedWrath", true)
    H.eq(Helper(env), nil, "read when the helper comes on")
end)

H.test("Keep showing after combat: the text leaves by a timer alone, a new fight, death and a loading screen (FRV-875)", function()
    local ns, env = LoadRet("Speed 2.80")
    -- timers that run when their time has come
    local timers = {}
    env.C_Timer.After = function(delay, callback) timers[#timers + 1] = { at = env.clock + delay, run = callback } end
    local function Wait(seconds)
        env.clock = env.clock + seconds
        local due, later = {}, {}
        for _, timer in ipairs(timers) do
            local list = timer.at <= env.clock and due or later
            list[#list + 1] = timer
        end
        timers = later
        for _, timer in ipairs(due) do timer.run() end
        return Now(env)
    end
    local TEXT = "Pre-cast Seal of Righteousness"
    local function EndFight()
        Fight(env, true)
        Wait(5)
        Fight(env, false)
        return Wait(0)
    end
    H.eq(EndFight(), nil, "off by default")
    ns.SetOption("wrathHelper.conditions.afterCombat", true)
    H.eq(Now(env), TEXT, "switched on right after the fight")
    H.eq(EndFight(), TEXT, "the fight is over")
    H.eq(Wait(29.9), TEXT, "29.9 s later")
    H.eq(Wait(0.2), nil, "gone after 30 s, without any event")

    EndFight()
    Wait(20)
    Fight(env, true)
    Wait(15)
    H.eq(Now(env), "Cast Seal of Righteousness", "a new fight inside that time")
    Fight(env, false)
    H.eq(Wait(29), TEXT, "its own 30 s")
    H.eq(Wait(1.1), nil, "and their end")

    ns.SetOption("wrathHelper.conditions.afterCombatSeconds", 1)
    H.eq(ns.GetDB().wrathHelper.conditions.afterCombatSeconds, 5, "5 at least")
    H.eq(EndFight(), TEXT, "5 s")
    H.eq(Wait(5.1), nil, "are over")
    ns.SetOption("wrathHelper.conditions.afterCombatSeconds", 60)
    H.eq(Now(env), TEXT, "a longer time counts at once")

    env.FireEvent("PLAYER_ENTERING_WORLD")
    H.eq(Now(env), nil, "a loading screen ends it")
    -- the client ends the fight after the death
    for _, isLate in ipairs({ false, true }) do
        Fight(env, true)
        env.dead = not isLate
        env.FireEvent("PLAYER_DEAD")
        env.dead = true
        Fight(env, false)
        env.dead = nil
        env.FireEvent("PLAYER_ALIVE")
        H.eq(Wait(1), nil, "nor is it there after a death")
    end
end)

H.test("the conditions on the page: what greys a row and its reason, the note, /fst debug, Reset to default (FRV-875)", function()
    local ns, env = LoadRet("Speed 2.80")
    -- the lines of a control's tooltip
    local function Tip(name)
        local lines = {}
        env.GameTooltip = { SetOwner = function() end, Show = function() end, Hide = function() end,
            SetText = function(_, text) lines[1] = text end, AddLine = function(_, text) lines[#lines + 1] = text end }
        Control(env, name).scripts.OnEnter(Control(env, name))
        return lines
    end
    local function Click(name, on)
        Control(env, name).checked = on
        Control(env, name).scripts.OnClick(Control(env, name))
    end
    H.same({ Control(env, "Always").checked, Control(env, "InCombat").checked, Control(env, "AfterCombat").checked,
        Control(env, "StacksLeft").checked, Control(env, "InDungeon").checked, Control(env, "InBattleground").checked },
        { false, true, false, true, true, true }, "the defaults")
    H.same(Tip("InCombat"), { "In combat", "The text shows while you are in combat.", "Default: on" }, "no reason")
    H.eq(Tip("AfterCombatSecondsInput")[4], "Needs \"Keep showing after combat\".", "the number")
    Click("AfterCombat", true)
    H.eq(Control(env, "AfterCombatSecondsInput").isOn and Tip("AfterCombatSecondsInput")[3], "Default: 30 s", "it counts now")
    H.eq(Tip("AfterCombatSecondsInput")[4], nil, "without a reason")
    Click("InCombat", false)
    H.eq(Control(env, "AfterCombat").isOn, false, "nothing to extend")
    H.eq(Tip("AfterCombat")[4], "Needs \"In combat\".", "why")
    H.eq(Tip("AfterCombatSecondsInput")[4], "Needs \"Keep showing after combat\".", "the number with it")
    Click("Always", true)
    for _, name in ipairs({ "InCombat", "AfterCombat", "AfterCombatSecondsInput", "StacksLeft", "InDungeon",
        "InBattleground" }) do
        H.eq(Tip(name)[4], "Not used while \"Always\" is checked.", name)
    end
    ns.SetOption("unsealedWrath", false)
    H.eq(Tip("Always")[4], "Needs \"Enable Unsealed Wrath swing timer\".", "the helper is off")
    ns.SetOption("unsealedWrath", true)
    Click("Always", false)
    for _, name in ipairs({ "StacksLeft", "InDungeon", "InBattleground" }) do Click(name, false) end
    H.eq(ns.HasCondition(ns.GetDB().wrathHelper.conditions), false, "nothing is on")
    Fight(env, true)
    H.eq(Helper(env), nil, "not even in a fight")

    local function Debug()
        env.printed = {}
        env.C_Secrets.ShouldAurasBeSecret = nil
        env.SlashCmdList.FST("debug")
        return table.concat(env.printed, "\n")
    end
    H.eq(Debug():find("hidden, no condition holds", 1, true) ~= nil, true, "/fst debug: none")
    ResetCard(env)
    H.same(ns.GetDB().wrathHelper.conditions, ns.DefaultConditions(), "Reset to default")
    H.eq(Debug():find("shown by \"In combat\"", 1, true) ~= nil, true, "/fst debug: the one that holds")
    H.eq(Tip("InCombat")[4], nil, "no reason again")
    ns.SetOption("enabled", false)
    H.eq(Tip("InCombat")[4], "Needs \"Enable Forever Spell Timers\".", "the AddOn is off")
end)

H.test("2.8's switches: Show cast text out of combat on is Always, the stacks' switch keeps its value (FRV-875)", function()
    local function LoadOld(saved)
        return Load("PALADIN", { wrathHelper = saved }, function(env) env.known[TALENT], env.weapon = true, "Speed 3.50" end)
    end
    local _, env = LoadOld({ preCast = true, keepStacks = true, switchAt = 2, dynamic = false })
    H.eq(Helper(env), "Pre-cast Seal of Command", "as before")
    CastSeal(env, COMMAND)
    H.eq(Helper(env), "Keep hitting 0/2", "now also while a seal is up")
    _, env = LoadOld({ preCast = false, keepStacks = false })
    H.eq(Helper(env), nil, "nothing out of a fight")
    H.eq(Control(env, "StacksLeft").checked or Control(env, "Always").checked, false, "both are off")
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Command", "a fight")
end)

H.test("With the wrong seal up: the text for each choice, the page's choices and what greys it (FRV-878)", function()
    local ns, env = LoadRet("Speed 2.80")
    ns.SetOption("wrathHelper.dynamic", false)
    Fight(env, true)
    H.eq(Control(env, "WrongSeal").choice, "Release from 1 stack", "the default")
    CastSeal(env, RIGHTEOUSNESS)
    Swing(env, "WOUND")
    Swing(env, "WOUND")
    for _, seal in ipairs({ COMMAND, WISDOM }) do
        ns.SetOption("wrathHelper.wrongSeal", 1)
        CastSeal(env, seal)
        H.eq(Helper(env), "Hit to release 2", "from 1 stack")
        ns.SetOption("wrathHelper.wrongSeal", 2)
        H.eq(Now(env), "Hit to release 2", "from 2 stacks")
        ns.SetOption("wrathHelper.wrongSeal", 3)
        H.eq(Now(env), "Cast Seal of Righteousness", "the stacking seal again")
        H.eq(Control(env, "WrongSeal").choice, "Cast the stacking seal again", "on the page")
    end
    ns.SetOption("wrathHelper.wrongSeal", 2)
    ns.SetOption("wrathHelper.switchAt", 2)
    H.eq(Control(env, "WrongSeal").choice, "Cast the stacking seal again", "2 of 2 is no mistake any more")
    H.eq(Helper(env), "Cast Seal of Command", "the plan's own release with a third seal up")
    ns.SetOption("wrathHelper.switchAt", 3)
    H.eq(Control(env, "WrongSeal").choice, "Release from 2 stacks", "the saved number is kept")
    ns.SetOption("wrathHelper.wrongSeal", 7)
    H.eq(ns.GetDB().wrathHelper.wrongSeal, 2, "no such choice")
    H.eq(Control(env, "WrongSeal").isOn, true, "it counts")
    ns.SetOption("wrathHelper.switchAt", 1)
    H.eq(Control(env, "WrongSeal").isOn, false, "greyed with 1 stack")
    H.eq(Helper(env), "Hit to release 2", "every landed hit is a release there")
    ResetCard(env)
    H.eq(ns.GetDB().wrathHelper.wrongSeal, 1, "Reset to default")
end)

H.test("Unsealed Wrath: the count when the client shows no buff in a fight or hides it (FRV-839, FRV-846)", function()
    for _, isSilent in ipairs({ true, false }) do
        local name = isSilent and "an empty buff answer" or "a hidden buff"
        local _, env = LoadRet("Speed 2.80")
        env.isSilent = isSilent
        Fight(env, true)
        CastSeal(env, RIGHTEOUSNESS)
        Swing(env, "WOUND")
        H.eq(Helper(env), "Keep hitting 1/3", name)
        Swing(env)
        H.eq(Helper(env), "Keep hitting 1/3", name .. ": a swing without a change of the buffs did not land")
        Swing(env, "WOUND", 0.11)
        Swing(env, "WOUND")
        H.eq(Helper(env), "Cast Seal of Command", name .. ", the third hit")
        env.printed = {}
        env.C_Secrets.ShouldAurasBeSecret = nil
        env.SlashCmdList.FST("debug")
        local text = table.concat(env.printed, "\n")
        for _, part in ipairs({ isSilent and "3, counted, the client shows no buff" or "3, counted, the client hides the buff",
            "landed +0.00 s, no buff change, landed +0.11 s, landed +0.00 s" }) do
            H.eq(text:find(part, 1, true) ~= nil, true, name .. ": " .. part .. " in " .. text)
        end
    end
end)

H.test("Unsealed Wrath: only with the talent, on a Paladin, with a weapon; each can change in play", function()
    local ns, env = LoadRet("Speed 3.50")
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Command", "a slow weapon")
    env.known[TALENT] = nil
    env.FireEvent("PLAYER_TALENT_UPDATE")
    H.eq(Helper(env), nil, "the talent is gone")
    env.known[TALENT] = true
    env.FireEvent("SPELLS_CHANGED")
    H.eq(Helper(env), "Cast Seal of Command", "the talent is back, in the same fight")

    env.weapon = "Tempo 2,10"
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 13)
    H.eq(Helper(env), "Cast Seal of Command", "a trinket")
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16)
    H.eq(Helper(env), "Cast Seal of Righteousness", "a fast weapon")
    CastSeal(env, RIGHTEOUSNESS)
    for _ = 1, 3 do Swing(env, "WOUND") end
    H.eq(Helper(env), "Cast Seal of Fury", "3 stacks, then Fury")
    env.weapon = nil
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16)
    H.eq(Helper(env), nil, "no weapon")

    ns.SetOption("unsealedWrath", false)
    env.weapon = "Speed 3.50"
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16)
    H.eq(Helper(env), nil, "switched off")
    ns.SetOption("unsealedWrath", true)
    H.eq(Helper(env), "Cast Seal of Command", "on again: the slow weapon's pair")
    ns.SetOption("spells.paladinSeals.enabled", false)
    CastSeal(env, COMMAND)
    H.eq(Helper(env), "Keep hitting 0/3", "it knows the seal without its bar")
    H.same(Bars(env), {}, "which stays hidden")

    local _, hunter = Load("HUNTER", nil, function(other) other.known[TALENT], other.weapon = true, "Speed 3.50" end)
    Fight(hunter, true)
    H.eq(Helper(hunter), nil, "a Hunter")
end)

H.test("Unsealed Wrath: a weapon whose tooltip comes late, and /fst debug", function()
    local _, env = LoadRet("")
    Fight(env, true)
    H.eq(Helper(env), nil, "the speed is not known yet")
    env.weapon = "Speed 2.40"
    Fight(env, false)
    env.SlashCmdList.FST("test")
    H.eq(Helper(env), nil, "no text over test bars: it is there in a fight only")
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Righteousness", "read after the first fight")
    Fight(env, false)
    env.printed = {}
    env.C_Secrets.ShouldAurasBeSecret = nil
    env.SlashCmdList.FST("debug")
    local text = table.concat(env.printed, "\n")
    for _, part in ipairs({ "talent known, weapon speed 2.4", "3x Seal of Righteousness, then Seal of Fury",
        "next: Cast Seal of Righteousness", "read from the buff" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part)
    end
end)

H.test("Unsealed Wrath: the looks of the three texts, and an effect once, more often or on and on", function()
    local ns, env = LoadRet("Speed 3.50")
    local line = env.ForeverSpellTimersSealHelper.line
    ns.SetOption("wrathHelper.cast.effect", "pulse")
    ns.SetOption("wrathHelper.swing.size", 20)
    ns.SetOption("wrathHelper.last.color", { r = 1, g = 0, b = 0 })
    ns.SetOption("wrathHelper.last.font", "Fonts\\MORPHEUS.TTF")
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Command", "a cast")
    H.eq(line.size, 15, "its size")
    H.same(line.color, { 1, 1, 1 }, "white")
    local pulse = line.group
    H.eq(pulse.isPlaying and pulse.looping, "REPEAT", "it pulses on and on")
    local slowest = pulse.animations[1].duration
    ns.SetOption("wrathHelper.cast.speed", "veryFast")
    H.eq(pulse.animations[1].duration < slowest, true, "faster")

    CastSeal(env, COMMAND)
    H.eq(Helper(env), "Keep hitting 0/3", "a swing text")
    H.eq(line.size, 20, "its own size")
    H.same(line.color, { 1, 1, 1 }, "white")
    H.eq(pulse.isPlaying, false, "without an effect it stands still")
    Swing(env, "WOUND")
    Swing(env, "WOUND")
    H.eq(Helper(env), "Keep hitting 2/3", "the last swing")
    H.same(line.color, { 1, 0, 0 }, "its own color")
    H.eq(line.font, "Fonts\\MORPHEUS.TTF", "its own font")

    for _, case in ipairs({ { "once", 1 }, { "custom", 4 } }) do
        ns.SetOption("wrathHelper.last.effect", "none")
        ns.SetOption("wrathHelper.last.repeatMode", case[1])
        ns.SetOption("wrathHelper.last.repeatCount", 4)
        ns.SetOption("wrathHelper.last.effect", "bounce")
        local group = line.group
        local before = group.count - 1
        H.eq(group.looping, "NONE", case[1] .. ": no loop")
        for _ = 1, 10 do
            if group.isPlaying then
                group.isPlaying = false
                group.scripts.OnFinished(group)
            end
        end
        H.eq(group.count - before, case[2], case[1] .. ": how often it played")
    end
    Fight(env, false)
    H.eq(Helper(env), nil, "the fight is over")
end)

H.test("Switch seals at: 3 by default, a change counts at once in a fight (FRV-856)", function()
    local ns, env = LoadRet("Speed 2.80")
    ns.SetOption("wrathHelper.dynamic", false)
    H.eq(Control(env, "SwitchAt").choice, "3 stacks", "the default")
    Fight(env, true)
    CastSeal(env, RIGHTEOUSNESS)
    for _ = 1, 2 do Swing(env, "WOUND") end
    H.eq(Helper(env), "Keep hitting 2/3", "two of three")
    ns.SetOption("wrathHelper.switchAt", 2)
    H.eq(Now(env), "Cast Seal of Command", "2 is enough now")
    H.eq(Control(env, "SwitchAt").choice, "2 stacks", "on the page")
    CastSeal(env, COMMAND)
    H.eq(Helper(env), "Hit to release 2", "the other seal")
    Swing(env, "WOUND")
    CastSeal(env, RIGHTEOUSNESS)
    H.eq(Helper(env), "Keep hitting 0/2", "the next round")
    Swing(env, "WOUND")
    H.eq(Helper(env), "Keep hitting 1/2", "the last swing before it")
    ns.SetOption("wrathHelper.switchAt", 7)
    H.eq(ns.GetDB().wrathHelper.switchAt, 2, "no such choice")
    env.printed = {}
    env.C_Secrets.ShouldAurasBeSecret = nil
    env.SlashCmdList.FST("debug")
    H.eq(table.concat(env.printed, "\n"):find("2x Seal of Righteousness, then Seal of Command", 1, true) ~= nil, true,
        "/fst debug")
    ResetCard(env)
    H.eq(ns.GetDB().wrathHelper.switchAt, 3, "Reset to default")
    ns.SetOption("unsealedWrath", false)
    H.eq(Control(env, "SwitchAt").isOn, false, "greyed while the helper is off")
end)

H.test("Enable seal icon: next to the text by default, gone when it is off", function()
    local ns, env = LoadRet("Speed 3.50")
    local icon = env.ForeverSpellTimersSealHelper.icon
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Command", "a cast")
    H.eq(icon:IsShown() and icon.texture, "icon" .. COMMAND, "the seal to cast")
    H.eq(Control(env, "SealIcon").checked, true, "on by default")
    Control(env, "SealIcon").checked = false
    Control(env, "SealIcon").scripts.OnClick(Control(env, "SealIcon"))
    H.eq(ns.GetDB().wrathHelper.showIcon, false, "saved")
    H.eq(icon:IsShown(), false, "gone at once, in the same fight")
    H.eq(Helper(env), "Cast Seal of Command", "the text stays")
    ResetCard(env)
    H.eq(icon:IsShown() and Control(env, "SealIcon").checked, true, "Reset to default brings it back")
end)

H.test("the Unsealed Wrath card: greyed with its reason, alive once the talent is learned", function()
    local mage = select(2, Load("MAGE"))
    for _, name in ipairs({ "UnsealedWrath", "WrongSeal", "Always", "InCombat", "SealIcon", "castfont", "swingsizeInput",
        "ResetUnsealedWrath" }) do
        H.eq(Control(mage, name).isOn, false, "a Mage: " .. name)
    end
    local ns, env, texts = Load("PALADIN", nil, function(env) env.weapon = "Speed 3.50" end)
    H.eq(ns.GetSealHelperProblem():find("talent Unsealed Wrath", 1, true) ~= nil, true, "the reason")
    H.eq(texts[ns.GetSealHelperProblem()], true, "stands on the page")
    H.eq(Control(env, "UnsealedWrath").isOn, false, "no talent")
    env.known[TALENT] = true
    env.FireEvent("SPELLS_CHANGED")
    H.eq(Control(env, "UnsealedWrath").isOn and Control(env, "castfont").isOn, true, "learned, without a /reload")

    ns.SetOption("unsealedWrath", false)
    H.eq(Control(env, "UnsealedWrath").isOn and not Control(env, "castfont").isOn, true, "switched off: only its switch")
    env.known[TALENT] = nil
    env.FireEvent("PLAYER_TALENT_UPDATE")
    H.eq(Control(env, "UnsealedWrath").isOn, false, "the talent is gone while the helper is off")
end)

H.test("the Unsealed Wrath card: Repeat and Speed need an effect, the number box needs Custom", function()
    local ns, env = LoadRet("Speed 3.50")
    ns.SetOption("wrathHelper.cast.effect", "pulse")
    H.eq(Control(env, "castrepeatMode").isOn and Control(env, "castspeed").isOn, true, "Pulse is on for the cast text")
    H.eq(Control(env, "swingrepeatMode").isOn or Control(env, "swingspeed").isOn, false, "None for the swing text")
    H.eq(Control(env, "castrepeatMode").choice, "Loop", "the saved choice")
    H.eq(Control(env, "castrepeatCountInput"):IsShown(), false, "no number box")
    ns.SetOption("wrathHelper.cast.repeatMode", "custom")
    H.eq(Control(env, "castrepeatCountInput"):IsShown(), true, "Custom has one")
    ns.SetOption("wrathHelper.cast.effect", "none")
    H.eq(Control(env, "castrepeatMode").isOn or Control(env, "castspeed").isOn or Control(env, "castrepeatCountInput").isOn,
        false, "greyed without an effect")
end)

H.test("Reset to default asks first and resets only the Unsealed Wrath card; Defaults resets it too", function()
    local ns, env = LoadRet("Speed 3.50")
    local function Change()
        ns.SetOption("width", 300)
        ns.SetOption("spells.paladinSeals.enabled", false)
        ns.SetOption("wrathHelper.conditions.always", true)
        ns.SetOption("wrathHelper.conditions.stacksLeft", false)
        ns.SetOption("wrathHelper.swing.effect", "shake")
        ns.SetOption("unsealedWrath", false)
    end
    Change()
    Control(env, "ResetUnsealedWrath").scripts.OnClick()
    H.eq(ns.GetDB().wrathHelper.conditions.always, true, "nothing happens before the answer")
    H.eq(env.popup.text, "Reset the Unsealed Wrath settings of All characters?\n\n4 of 48 differ from the defaults.",
        "the question")
    env.popup.callback()
    local db = ns.GetDB()
    H.same(db.wrathHelper, ns.DefaultSealHelper(), "the card's settings")
    H.eq(db.unsealedWrath, true, "and its switch")
    H.eq(db.width, 300, "the bars' width stays")
    H.eq(db.spells.paladinSeals.enabled, false, "the seal bar too")
    Change()
    env.ForeverSpellTimersSettingsPanel.OnDefault()
    H.same(db.wrathHelper, ns.DefaultSealHelper(), "Defaults: the card")
    H.eq(db.unsealedWrath and db.spells.paladinSeals.enabled and db.width, 200, "and everything else")
    ns.SetOption("enabled", false)
    ns.GetAccountDB().x = 77
    env.ForeverSpellTimersSettingsPanel.OnDefault()
    H.same({ db.enabled, ns.GetAccountDB().x }, { false, 77 }, "but not the AddOn's switch, nor the bars' place")
end)

H.test("settings per character: the page's set, the one in use, one place for all (FRV-575)", function()
    local saved = { x = 30, y = -90, width = 250, characters = { ["Elfiehu Ntress"] = { width = 120 } } }
    local ns, env = Load("PALADIN", saved, function(env)
        env.known[TALENT], env.weapon = true, "Speed 3.50"
        env.UnitNameUnmodified = function() return "Elfiehu", "Ntress" end
        env.RegionalUniqueNamesEnabled = function() return true end
        env.JimsForeverAddOnsDB = { characters = { ["Shapri Estess"] = { class = "HUNTER", seen = 1 } } }
    end)
    H.same({ env.ForeverSpellTimersFrame.width, ns.GetDB().width }, { 120, 120 }, "the Paladin's own width")
    local own = saved.characters["Elfiehu Ntress"]
    H.eq(own.wrathHelper.cast.size, 15, "the rest of it from All characters")
    H.eq(own.x == nil and own.wrathHelper.x, nil, "without a place")

    env.SlashCmdList.FST("off")
    H.same({ own.enabled, saved.enabled }, { false, true }, "/fst off: the set in use")
    env.SlashCmdList.FST("on")

    ns.settings:Pick("*")
    H.eq(Control(env, "WidthInput").shownText, "250", "the page shows All characters")
    H.eq(Control(env, "Test").isOn, false, "whose bars cannot be tested here")
    env.known[TALENT] = nil
    env.FireEvent("SPELLS_CHANGED")
    H.eq(Control(env, "UnsealedWrath").isOn, true, "a missing talent of this character greys nothing there")
    ns.SetOption("width", 300)
    ns.SetOption("enabled", false)
    H.same({ saved.width, own.width, env.ForeverSpellTimersFrame.width }, { 300, 120, 120 }, "changed, not in use")
    H.eq(ns.IsEditModeShown() or own.enabled, true, "the Paladin's bars stay on")

    ns.settings:Pick("Elfiehu Ntress")
    H.eq(Control(env, "UnsealedWrath").isOn, false, "greyed in the own set")
    ns.SetOption("width", 140)
    H.eq(env.ForeverSpellTimersFrame.width, 140, "in use: at once")
    ns.settings:RemoveSet("Elfiehu Ntress")
    H.eq(env.ForeverSpellTimersFrame.width, 300, "All characters again, applied")
    H.eq(Control(env, "WidthInput").shownText, "300", "on the page too")
    H.eq(saved.x, 30, "the bars did not move")
end)

-- Open or close Edit Mode
local function EditMode(env, on)
    env.editMode[on and "EditMode.Enter" or "EditMode.Exit"]()
end

-- Drag a frame by its overlay in Edit Mode until its center is this far from the screen's
local function Drag(env, frameName, overlayName, x, y)
    env.UIParent.GetCenter = function() return 960, 540 end
    env.UIParent.GetEffectiveScale = function() return 1 end
    local scripts = env[overlayName].scripts
    scripts.OnDragStart()
    env[frameName].GetCenter = function() return 960 + x, 540 + y end
    scripts.OnDragStop()
end

-- A Paladin with the talent whose client has Edit Mode; saved: the saved settings
local function LoadMovable(saved)
    return Load("PALADIN", saved, function(env)
        env.known[TALENT], env.weapon = true, "Speed 3.50"
        env.editMode = {}
        env.EventRegistry = { RegisterCallback = function(_, name, callback) env.editMode[name] = callback end }
    end)
end

local BARS, BARS_OVERLAY = "ForeverSpellTimersFrame", "ForeverSpellTimersEditModeOverlay"
local TEXT, TEXT_OVERLAY = "ForeverSpellTimersSealHelper", "ForeverSpellTimersSealHelperOverlay"

H.test("Unsealed Wrath: never a seal the character does not know, and a learned one counts at once (FRV-940)", function()
    -- a fight's first text, and the one at 3 stacks
    local function Texts(env)
        Fight(env, true)
        local first = Helper(env)
        CastSeal(env, first == "Cast Seal of Command" and COMMAND or RIGHTEOUSNESS)
        for _ = 1, 3 do Swing(env, "WOUND") end
        return { first, Helper(env) }
    end
    local R, C, F = "Cast Seal of Righteousness", "Cast Seal of Command", "Cast Seal of Fury"
    for _, case in ipairs({ { COMMAND, "1.80", R, F }, { COMMAND, "2.90", R, F }, { COMMAND, "3.60", R, F },
        { FURY, "2.50", R, C }, { FURY, "3.60", C, R } }) do
        local _, env = LoadRet("Speed " .. case[2])
        env.known[case[1]] = nil
        env.FireEvent("SPELLS_CHANGED")
        H.same(Texts(env), { case[3], case[4] }, "without " .. NAMES[case[1]] .. " at " .. case[2])
    end

    local ns, env, texts = LoadMovable()
    env.known[COMMAND], env.known[FURY] = nil, nil
    env.FireEvent("SPELLS_CHANGED")
    Fight(env, true)
    H.eq(Helper(env), nil, "neither: no text in a fight")
    EditMode(env, true)
    H.eq(Helper(env), nil, "nor in Edit Mode")
    EditMode(env, false)
    local problem = "Your character knows only one seal of the cycle. Learn Seal of Command or Seal of Fury."
    H.eq(ns.GetSealHelperProblem(), problem, "the reason")
    H.eq(texts[problem], true, "stands on the page")
    H.eq(Control(env, "UnsealedWrath").isOn, false, "whose settings are greyed")
    local function Debug()
        env.printed = {}
        env.C_Secrets.ShouldAurasBeSecret = nil
        env.SlashCmdList.FST("debug")
        return table.concat(env.printed, "\n")
    end
    local text = Debug()
    H.eq(text:find(problem, 1, true) ~= nil and text:find("Seal of Righteousness", 1, true) ~= nil, true, "/fst debug: " .. text)
    -- the second rank alone
    env.known[20915] = true
    env.FireEvent("SPELLS_CHANGED")
    H.eq(Helper(env), C, "learned in any rank: the slow weapon's own pair, in the same fight")
    H.eq(ns.GetSealHelperProblem(), nil, "no reason any more")
    H.eq(Control(env, "UnsealedWrath").isOn, true, "the page is alive")
    H.eq(Debug():find("Seal of Command, Seal of Righteousness", 1, true) ~= nil, true, "/fst debug names both")
end)

H.test("Unsealed Wrath: spells the client denies for a moment are looked for again (FRV-940)", function()
    local _, env = LoadRet("Speed 3.60")
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Command", "the slow weapon's pair")
    local known = env.known
    env.known = {}
    env.FireEvent("SPELLS_CHANGED")
    H.eq(Now(env), nil, "none is known")
    env.known = known
    H.eq(Helper(env), "Cast Seal of Command", "back by the second look, without another event")
end)

H.test("a frame in which nothing changed makes no garbage, a fight's frames next to none (FRV-945)", function()
    local _, env = LoadRet("Speed 3.00")
    Fight(env, true)
    CastSeal(env, RIGHTEOUSNESS)
    Swing(env, "WOUND")
    H.same(Bars(env), { "Seal of Righteousness 26.4" }, "the bar runs")
    -- the client writes the time itself, the stub would make a string of it
    env.ForeverSpellTimersBar1.timeText.SetFormattedText = function() end
    local OnUpdate = env.ForeverSpellTimersFrame.scripts.OnUpdate
    -- bytes per frame of this many frames, each this much later
    local function Garbage(frames, step)
        OnUpdate()
        collectgarbage("collect")
        collectgarbage("stop")
        local before = collectgarbage("count")
        for _ = 1, frames do
            env.clock = env.clock + step
            OnUpdate()
        end
        local bytes = (collectgarbage("count") - before) * 1024 / frames
        collectgarbage("restart")
        return bytes
    end
    local idle = Garbage(1000, 0)
    H.eq(idle < 1, true, "nothing changed: " .. idle .. " bytes a frame")
    local sum, rounds = 0, 12
    for round = 1, rounds do
        CastSeal(env, round % 4 == 0 and COMMAND or RIGHTEOUSNESS)
        Swing(env, "WOUND")
        sum = sum + Garbage(288, 1 / 144)
    end
    H.eq(sum / rounds < 50, true, "in a fight: " .. sum / rounds .. " bytes a frame")
end)

H.test("Edit Mode: the Unsealed Wrath text moves with the seal bar by default, saved positions stay (FRV-845)", function()
    local ns, env = LoadMovable({ x = 40, y = -200, wrathHelper = { showIcon = true } })
    local db = ns.GetDB()
    H.same({ db.x, db.y, db.wrathHelper.withBar }, { 40, -200, true }, "settings from before it")
    env.buffs = { { 2, COMMAND, 130, 30 } }
    env.FireEvent("UNIT_AURA", "player")
    H.eq(Helper(env), nil, "nothing to say out of a fight")
    EditMode(env, true)
    H.eq(Helper(env), "Pre-cast Seal of Command", "a sample to see")
    H.eq(env[BARS_OVERLAY]:IsShown() and not env[TEXT_OVERLAY]:IsShown(), true, "one overlay for both")
    H.eq(ns.GetSealHelperHeight() > 0, true, "which reaches over the text")
    Drag(env, BARS, BARS_OVERLAY, 100.4, 50)
    H.same({ db.x, db.y, db.wrathHelper.x }, { 100, 50 }, "one position")
    Drag(env, BARS, BARS_OVERLAY, 5, 50)
    H.eq(db.x, 0, "near the center line it snaps")
    EditMode(env, false)
    H.eq(Helper(env), nil, "the sample is gone")
    H.eq(env[BARS_OVERLAY]:IsShown(), false, "the overlay too")
end)

H.test("Edit Mode: apart from the bar the text has its own overlay and place, and joins the bar again (FRV-845)", function()
    local ns, env = LoadMovable({ x = 40, y = -200 })
    local db = ns.GetDB()
    EditMode(env, true)
    Helper(env)
    Control(env, "WithBar").checked = false
    Control(env, "WithBar").scripts.OnClick(Control(env, "WithBar"))
    local helper = db.wrathHelper
    -- half the bar (8), the gap (4) and half the text (16) above the bar's center
    H.same({ helper.withBar, helper.x, helper.y }, { false, 40, -172 }, "it stays where it was")
    H.eq(env[BARS_OVERLAY]:IsShown() and env[TEXT_OVERLAY]:IsShown(), true, "an overlay each")
    H.eq(ns.GetSealHelperHeight(), 0, "the bar's is its own")
    Drag(env, TEXT, TEXT_OVERLAY, -300, 120)
    H.same({ helper.x, helper.y, db.x, db.y }, { -300, 120, 40, -200 }, "only the text moved")
    ns.SetOption("spells.paladinSeals.enabled", false)
    H.eq(env[TEXT_OVERLAY]:IsShown() and env[BARS_OVERLAY]:IsShown(), true, "the reminders still stand at the bars' place")
    ns.SetOption("reminders.withBars", false)
    H.eq(env[TEXT_OVERLAY]:IsShown() and not env[BARS_OVERLAY]:IsShown(), true, "no overlay without a bar")
    ns.SetOption("reminders.withBars", true)
    ns.SetOption("spells.paladinSeals.enabled", true)

    local again = LoadMovable({ x = 40, y = -200, wrathHelper = { withBar = false, x = -300, y = 120 } }).GetDB()
    H.same({ again.wrathHelper.withBar, again.wrathHelper.x, again.wrathHelper.y }, { false, -300, 120 }, "after a /reload")

    ns.SetOption("wrathHelper.withBar", true)
    H.eq(env[TEXT_OVERLAY]:IsShown(), false, "joined again")
    H.eq(Control(env, "ResetTextPosition").isOn, false, "nothing of its own to reset")
    ns.SetOption("wrathHelper.withBar", false)
    H.same({ helper.x, helper.y }, { -300, 120 }, "its place is kept for the next time")
    Control(env, "ResetTextPosition").scripts.OnClick()
    H.eq(helper.x, -300, "Reset Position asks first")
    env.popup.callback()
    H.same({ helper.x, helper.y, helper.withBar }, { 40, -172, false }, "above the bar, still apart")
    Control(env, "ResetPosition").scripts.OnClick()
    H.eq(db.x, 40, "the bars' button asks too")
    env.popup.callback()
    H.same({ db.x, db.y, helper.x }, { 0, -120, 40 }, "only the bars")
end)

-- A client's damage meter; env.sessions: { id, duration, { [spell ID] = total } } each, env.isMeterOff: not available
local function AddDamageMeter(env)
    local function Find(id)
        for _, session in ipairs(env.sessions) do
            if session[1] == id then return session end
        end
        error("no such session")
    end
    local function Never() error("the seal meter must not call this") end
    env.sessions = {}
    env.C_DamageMeter = {
        IsDamageMeterAvailable = function() return not env.isMeterOff, "" end,
        GetAvailableCombatSessions = function()
            local list = {}
            for i, session in ipairs(env.sessions) do
                list[i] = { sessionID = session[1], name = "", durationSeconds = session[2] }
            end
            return list
        end,
        GetCombatSessionFromID = function(id) return { durationSeconds = Find(id).inner } end,
        GetCombatSessionSourceFromID = function(id, kind, guid)
            H.eq(kind == 0 and guid, "Player-1", "the player's damage done")
            local spells = {}
            for spellID, total in pairs(Find(id)[3]) do
                spells[#spells + 1] = { spellID = spellID, totalAmount = (env.fighting or env.isLate) and SECRET or total }
            end
            return { combatSpells = spells }
        end,
        ResetAllCombatSessions = Never
    }
    env.SetCVar, env.C_CVar = Never, { SetCVar = Never }
end

-- A Paladin with the talent, a weapon and a damage meter; the saved log, if any
local function LoadMeter(log)
    return Load("PALADIN", nil, function(env)
        env.known[TALENT] = true
        env.weapon = "Speed 2.90"
        env.ForeverSpellTimersSealLog = log
        AddDamageMeter(env)
    end)
end

-- A main-hand swing that lands, with this many Holy hits on its frame
local function Hit(env, holy)
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    for _ = 1, holy do env.FireEvent("UNIT_COMBAT", "target", "WOUND", "", SECRET, 2) end
    env.FireEvent("UNIT_AURA", "player", SECRET)
end

-- One round of the cycle: three hits with Righteousness, released with Command
local function Round(env)
    SendSeal(env, RIGHTEOUSNESS)
    for _ = 1, 3 do Hit(env, 1) end
    env.clock = env.clock + 1
    SendSeal(env, COMMAND)
    Hit(env, 4)
end

do
    -- A main-hand swing whose change of the buffs comes one server tick late, in one event with the result of an instant
    -- the player sent; carried: which lists that event has, what they hold is hidden (FRV-1112)
    local function LateSwing(env, castID, carried)
        env.clock = env.clock + 3
        env.FireEvent("PLAYER_SWING", 3, 0)
        env.clock = env.clock + 0.104
        env.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "Cast-9", castID)
        Cast(env, castID)
        local info = SECRET
        if carried then
            info = {}
            for _, list in ipairs(carried) do info[list] = SECRET end
        end
        env.FireEvent("UNIT_AURA", "player", info)
        env.clock = env.clock + 0.5
    end
    local HOLY_STRIKE, JUDGEMENT = 2495, 20271
    local ADDED, UPDATED, REMOVED = "addedAuras", "updatedAuraInstanceIDs", "removedAuraInstanceIDs"

    H.test("Unsealed Wrath: a swing's late change of the buffs on the frame of a cast is counted (FRV-1112)", function()
        for _, case in ipairs({ { HOLY_STRIKE, { UPDATED }, { ADDED, REMOVED } }, { JUDGEMENT, { UPDATED }, { ADDED, REMOVED } },
            { HOLY_STRIKE } }) do
            local castID, stackLists, releaseLists = unpack(case, 1, 3)
            local _, env = LoadRet("Speed 2.80")
            Fight(env, true)
            CastSeal(env, RIGHTEOUSNESS)
            for _ = 1, 2 do Swing(env, "WOUND") end
            H.eq(Helper(env), "Keep hitting 2/3", "two stacks")
            LateSwing(env, castID, stackLists)
            H.eq(Helper(env), "Cast Seal of Command", castID .. ": the third stack")
            SendSeal(env, COMMAND)
            H.eq(Helper(env), "Hit to release 3", "ready")
            LateSwing(env, castID, releaseLists)
            H.eq(Helper(env), "Cast Seal of Righteousness", castID .. ": released")
        end
        -- the seal that releases, cast right after the third hit: only the stack is an update
        local _, env = LoadRet("Speed 2.80")
        Fight(env, true)
        CastSeal(env, RIGHTEOUSNESS)
        for _ = 1, 2 do Swing(env, "WOUND") end
        LateSwing(env, COMMAND, { ADDED, UPDATED, REMOVED })
        H.eq(Helper(env), "Hit to release 3", "the third stack, and the seal")
        -- that release is dodged, with a seal cast after it, then with a critical Holy Strike that brings a buff
        LateSwing(env, RIGHTEOUSNESS, { ADDED, REMOVED })
        H.eq(Helper(env), "Cast Seal of Command", "the seal's own change is not the swing's")
        SendSeal(env, COMMAND)
        LateSwing(env, HOLY_STRIKE, { ADDED })
        H.eq(Helper(env), "Hit to release 3", "nor is a new buff alone a release")
        -- a hidden spell can be any
        LateSwing(env, SECRET, { ADDED, REMOVED })
        H.eq(Helper(env), "Hit to release 3", "nor a hidden cast's")
    end)

    H.test("the seal meter: a release told late on the frame of a cast is written down as landed (FRV-1112)", function()
        local _, env = LoadMeter()
        Fight(env, true)
        SendSeal(env, RIGHTEOUSNESS)
        for _ = 1, 3 do Hit(env, 1) end
        env.clock = env.clock + 1
        SendSeal(env, COMMAND)
        LateSwing(env, HOLY_STRIKE, { ADDED, REMOVED })
        env.clock = env.clock + 2
        Fight(env, false)
        env.FlushTimers()
        local fight = env.ForeverSpellTimersSealLog.fights[1]
        H.eq(fight.swings[4], "13.0 command landed r3:righteousness cast", "the release")
        H.same(fight.released, { righteousness = 3 }, "its copies")
    end)
end

H.test("the seal meter: a fight's swings, sums and totals are saved (FRV-848)", function()
    local _, env = LoadMeter()
    H.eq(env.ForeverSpellTimersSealLog, nil, "nothing before a fight")
    local start = env.clock
    Fight(env, true)
    Round(env)
    env.clock = env.clock + 1
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", 20424)
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3", SECRET)
    env.FireEvent("UNIT_COMBAT", "target", "WOUND", "", SECRET, 1)
    env.FireEvent("UNIT_COMBAT", "target", SECRET, "", SECRET, SECRET)
    env.sessions = { { 11, 300, { [6603] = 9 } }, { 12, 14, { [6603] = 400, [25737] = 90 } } }
    env.clock = env.clock + 1
    Fight(env, false)
    -- all of it is there at once, a /reload right after the fight saves it
    H.same(env.ForeverSpellTimersSealLog, { version = 1, fights = { {
        at = start, dur = 15, level = 38, weapon = 1, speed = 2.9, group = false,
        swings = { "3.0 righteousness landed h1", "6.0 righteousness landed h1", "9.0 righteousness landed h1",
            "13.0 command landed r3:righteousness h4" },
        landed = { righteousness = 3, command = 1 }, released = { righteousness = 3 }, left = { command = 1 },
        casts = { [RIGHTEOUSNESS] = 1, [COMMAND] = 1, [20424] = 1 },
        session = 12, sessionDur = 14, damage = { [6603] = 400, [25737] = 90 }
    } } }, "log")
end)

H.test("the seal meter: the opening swing counts, a cast in a swing's window marks it, a proc does not (FRV-848)", function()
    local _, env = LoadMeter()
    SendSeal(env, RIGHTEOUSNESS)
    env.echo = { 1, env.clock + 18 }
    -- the Holy hit told before its swing on one frame, the fight a moment later
    env.clock = env.clock + 3
    env.FireEvent("UNIT_COMBAT", "target", "WOUND", "", SECRET, 2)
    env.FireEvent("PLAYER_SWING", 3, 0)
    env.FireEvent("UNIT_AURA", "player")
    env.clock = env.clock + 0.2
    Fight(env, true)
    Hit(env, 1)
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", 20424)
    Hit(env, 1)
    env.clock = env.clock + 0.1
    env.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "Cast-3", 20271)
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3", 20271)
    env.FireEvent("UNIT_COMBAT", "target", "WOUND", "", SECRET, 2)
    env.clock = env.clock + 1
    Fight(env, false)
    local fight = env.ForeverSpellTimersSealLog.fights[1]
    H.same(fight.swings, { "0.0 righteousness landed h1", "3.2 righteousness landed h1",
        "6.2 righteousness landed h2 cast" }, "swings")
    H.same(fight.casts, { [20424] = 1, [20271] = 1 }, "the seal cast long before the fight is not its own")
end)

H.test("the seal meter: a swing in whose window the target dies is marked (FRV-870)", function()
    local _, env = LoadMeter()
    Fight(env, true)
    SendSeal(env, RIGHTEOUSNESS)
    env.clock = env.clock + 1
    env.FireEvent("PLAYER_TARGET_DIED") -- by something else, long before the swing
    Hit(env, 1)
    env.clock = env.clock + 1
    env.FireEvent("PLAYER_TARGET_DIED")
    Hit(env, 0)
    env.clock = env.clock + 0.2
    env.FireEvent("PLAYER_TARGET_DIED")
    -- the death told before the swing on one frame
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_TARGET_DIED")
    env.FireEvent("PLAYER_SWING", 3, 0)
    env.FireEvent("UNIT_AURA", "player", SECRET)
    env.clock = env.clock + 1
    Fight(env, false)
    H.same(env.ForeverSpellTimersSealLog.fights[1].swings, { "4.0 righteousness landed h1",
        "8.0 righteousness landed kill", "11.2 righteousness landed kill" }, "swings")
end)

H.test("the seal meter: what is told late still counts, also totals; the next fight ends that (FRV-848)", function()
    local _, env = LoadMeter()
    Fight(env, true)
    SendSeal(env, RIGHTEOUSNESS)
    env.clock = env.clock + 3
    env.FireEvent("PLAYER_SWING", 3, 0)
    env.sessions = { { 5, 3, { [6603] = 50 } } }
    env.isLate = true
    Fight(env, false)
    local fight = env.ForeverSpellTimersSealLog.fights[1]
    H.eq(fight.swings[1] .. ", " .. fight.noDamage, "3.0 righteousness untold, the damage was still secret", "at the end")
    env.clock = env.clock + 0.1
    env.echo = { 1, env.clock + 15 }
    env.FireEvent("UNIT_AURA", "player")
    env.FlushTimers()
    H.eq(fight.swings[1], "3.0 righteousness landed", "the buff told a tick later")
    env.isLate = false
    env.FireEvent("DAMAGE_METER_COMBAT_SESSION_UPDATED", 0, 5)
    env.FlushTimers()
    H.same({ fight.damage, fight.noDamage }, { { [6603] = 50 } }, "the totals came late")
    env.sessions[2] = { 6, 3, { [6603] = 1 } }
    env.FireEvent("DAMAGE_METER_CURRENT_SESSION_UPDATED")
    env.FlushTimers()
    H.eq(fight.session, 5, "a session of the fight's length stays its own")

    env.isLate = true
    Fight(env, true)
    env.clock = env.clock + 3
    Fight(env, false)
    local second = env.ForeverSpellTimersSealLog.fights[2]
    env.FireEvent("DAMAGE_METER_CURRENT_SESSION_UPDATED")
    Fight(env, true)
    env.isLate = false
    env.FlushTimers()
    H.eq(second.noDamage, "the next fight began before the damage could be read", "too late")
end)

H.test("the seal meter: no totals and the reason; a group is marked (FRV-848)", function()
    local _, env = LoadMeter()
    -- one fight of 10 seconds; returns its record
    local function OneFight(change)
        env.FireEvent("DAMAGE_METER_RESET")
        Fight(env, true)
        env.clock = env.clock + 10
        if change then change() end
        Fight(env, false)
        env.FlushTimers()
        local fights = env.ForeverSpellTimersSealLog.fights
        return fights[#fights]
    end
    H.eq(OneFight().noDamage, "the damage meter has no session of the fight", "no session")
    env.isMeterOff = true
    H.eq(OneFight().noDamage, "the damage meter is not available", "switched off")
    env.isMeterOff = false
    env.sessions = { { 1, 10, { [6603] = 5 } } }
    H.eq(OneFight().session, 1, "a session")
    env.clock = env.clock + 1
    Fight(env, true)
    env.clock = env.clock + 10
    Fight(env, false)
    local fights = env.ForeverSpellTimersSealLog.fights
    H.eq(fights[#fights].noDamage, "the damage meter's newest session belongs to an earlier fight", "the same session")
    env.clock = env.clock + 1
    H.eq(OneFight().session, 1, "its ID given again after a reset")
    env.clock = env.clock + 1
    env.sessions = { { 2, nil, { [6603] = 5 }, inner = 9 } }
    H.eq(OneFight().sessionDur, 9, "the length from the session itself")
    H.eq(OneFight(function()
        Hit(env, 1)
        env.GetInventoryItemID = function() return 2 end
        Hit(env, 1)
    end).noDamage, "the weapon changed in the fight", "a swing with another weapon")
    env.isGrouped = true
    H.eq(OneFight(function() env.isGrouped = false end).group, true, "in a group at its start")
    H.eq(OneFight(function()
        env.isGrouped = true
        env.FireEvent("GROUP_ROSTER_UPDATE")
        env.isGrouped = false
    end).group, true, "in a group in between")
    H.eq(OneFight().group, false, "alone again")
end)

H.test("the seal meter: nothing is recorded for another class, without the talent, or with it off (FRV-848)", function()
    for _, case in ipairs({ { "HUNTER", true }, { "PALADIN", false } }) do
        local _, env = Load(case[1], nil, function(env)
            env.known[TALENT] = case[2]
            env.weapon = "Speed 2.90"
            AddDamageMeter(env)
        end)
        Fight(env, true)
        Hit(env, 1)
        Fight(env, false)
        H.eq(env.ForeverSpellTimersSealLog, nil, case[1])
    end
    local ns, env = LoadMeter()
    H.eq(Control(env, "SealMeter").checked, true, "on by default")
    local function OneFight(inBetween)
        Fight(env, true)
        Hit(env, 1)
        if inBetween then inBetween() end
        Fight(env, false)
        return env.ForeverSpellTimersSealLog and #env.ForeverSpellTimersSealLog.fights or 0
    end
    H.eq(OneFight(function()
        Control(env, "SealMeter").checked = false
        Control(env, "SealMeter").scripts.OnClick(Control(env, "SealMeter"))
    end), 0, "switched off in the fight")
    H.eq(ns.GetDB().wrathHelper.meter, false, "saved")
    H.eq(OneFight(), 0, "off")
    H.eq(OneFight(function() ns.SetOption("wrathHelper.meter", true) end), 0, "switched on in the fight: not half of it")
    H.eq(OneFight(), 1, "on")
    ns.SetOption("unsealedWrath", false)
    H.eq(OneFight(), 1, "the helper off")
end)

H.test("the seal meter: a saved log is taken over, its session IDs start over with a login (FRV-848)", function()
    local old = { at = 10, dur = 5, weapon = 1, group = false, swings = {}, landed = {}, released = {}, left = {},
        casts = {}, session = 3, sessionDur = 5, damage = { [6603] = 1 } }
    for _, isLogin in ipairs({ true, false }) do
        local _, env = LoadMeter({ version = 1, fights = { old } })
        env.FireEvent("PLAYER_ENTERING_WORLD", isLogin, not isLogin)
        env.sessions = { { 3, 10, { [6603] = 7 } } }
        Fight(env, true)
        env.clock = env.clock + 10
        Fight(env, false)
        local fights = env.ForeverSpellTimersSealLog.fights
        H.eq(#fights, 2, "added to the saved one")
        H.eq(fights[2].damage ~= nil, isLogin, isLogin and "a login: a new session 3" or "a /reload: the same session 3")
    end
end)

H.test("the seal meter: a log that a newer version saved stays as it is until /fst seals reset (FRV-944)", function()
    local saved = { version = 2, fights = { { "another shape" } }, choices = { [1] = "fury" }, since = 7 }
    local _, env = LoadMeter(saved)
    local function Seals(argument)
        env.printed = {}
        env.SlashCmdList.FST("seals" .. argument)
        return table.concat(env.printed, "\n")
    end
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    H.eq(Seals(""):find("has no fights yet", 1, true) ~= nil, true, "its fights are not read")
    Fight(env, true)
    Round(env)
    Fight(env, false)
    env.FlushTimers()
    env.FireEvent("DAMAGE_METER_RESET")
    H.eq(Seals(""):find("Seal meter, this weapon:", 1, true) ~= nil, true, "the session's own fight is told")
    H.eq(env.ForeverSpellTimersSealLog, saved, "the same table")
    H.same(saved, { version = 2, fights = { { "another shape" } }, choices = { [1] = "fury" }, since = 7 }, "untouched")
    Seals(" reset")
    H.eq(env.ForeverSpellTimersSealLog.version .. " " .. #env.ForeverSpellTimersSealLog.fights, "1 0", "emptied by the player")
    Fight(env, true)
    Hit(env, 1)
    Fight(env, false)
    H.eq(#env.ForeverSpellTimersSealLog.fights, 1, "and saved again from there")
end)

H.test("/fst seals: what the log says about the weapon, and reset (FRV-848)", function()
    local ns, env = LoadMeter()
    local function Seals(argument)
        env.printed = {}
        env.SlashCmdList.FST("seals" .. (argument or ""))
        return (table.concat(env.printed, "\n"):gsub("|cFF%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%[FST%] ", ""))
    end
    H.eq(Seals():find("no fights yet", 1, true) ~= nil, true, "empty")
    for i = 1, 10 do
        Fight(env, true)
        local start = env.clock
        Round(env)
        -- one chance of Command and six of Righteousness in the first fight, a copy of Command released in the others
        env.sessions[#env.sessions + 1] = { i, env.clock - start, { [6603] = 400, [RIGHTEOUSNESS] = 60, [COMMAND] = 50,
            [20283] = 25 } }
        Fight(env, false)
        env.clock = env.clock + 5
    end
    env.isGrouped = true
    Fight(env, true)
    Fight(env, false)
    env.isGrouped = false
    local text = Seals()
    for _, line in ipairs({
        "Seal meter, this weapon: 10 fights, 40 landed swings; left out: 1 in a group",
        "White hit per landed swing: 100.0",
        "Seal of Righteousness: 10.0 damage per chance, 60 chances",
        "Seal of Command: 26.3 damage per chance, 19 chances",
        "1 copy of Seal of Command: 1.0 Holy hits over 9 releases",
        "3 copies of Seal of Righteousness: 4.0 Holy hits over 10 releases",
        "3x Seal of Righteousness, then Seal of Command: not enough data (30 chances of each seal needed)",
        "Other spell: 20283 ?, 250 damage"
    }) do
        H.eq(text:find(line, 1, true) ~= nil, true, line .. " in\n" .. text)
    end
    -- the same again with enough chances of both
    for _, fight in ipairs(env.ForeverSpellTimersSealLog.fights) do
        if fight.damage then
            fight.landed.command = fight.landed.command + 2
            fight.damage[COMMAND] = 78
        end
    end
    text = Seals()
    for _, line in ipairs({ "3x Seal of Righteousness, then Seal of Command: 25.0 seal damage per swing",
        "3x Seal of Command, then Seal of Righteousness: 35.0 seal damage per swing",
        "Better to stack: Seal of Command, by 40.0%" }) do
        H.eq(text:find(line, 1, true) ~= nil, true, line .. " in\n" .. text)
    end
    -- the number of "Switch seals at" (FRV-947), which the dynamic mode does not use (FRV-843)
    ns.SetOption("wrathHelper.switchAt", 2)
    H.eq(Seals(), text, "dynamic: 3 stacks")
    ns.SetOption("wrathHelper.dynamic", false)
    text = Seals()
    for _, line in ipairs({ "2x Seal of Righteousness, then Seal of Command: 26.7 seal damage per swing",
        "2x Seal of Command, then Seal of Righteousness: 33.3 seal damage per swing",
        "Better to stack: Seal of Command, by 25.0%" }) do
        H.eq(text:find(line, 1, true) ~= nil, true, line .. " in\n" .. text)
    end
    ns.SetOption("wrathHelper.switchAt", 1)
    text = Seals()
    for _, line in ipairs({ "1x Seal of Righteousness, then Seal of Command: 30.0 seal damage per swing",
        "1x Seal of Command, then Seal of Righteousness: 30.0 seal damage per swing" }) do
        H.eq(text:find(line, 1, true) ~= nil, true, line .. " in\n" .. text)
    end
    H.eq(text:find("Better to stack", 1, true), nil, "with 1 stack no order is better")
    env.weapon = nil
    H.eq(Seals():find("there is none", 1, true) ~= nil, true, "no weapon")
    H.eq(Seals(" dance"):find("Invalid value 'dance' for 'seals' (expected reset)", 1, true) ~= nil, true, "an unknown word")
    H.eq(Seals(" reset"), "The seal meter's log is empty now.", "reset")
    H.eq(#env.ForeverSpellTimersSealLog.fights, 0, "emptied")
    env.FlushTimers()
    H.eq(#env.ForeverSpellTimersSealLog.fights, 0, "a late read brings nothing back")
end)

--------------------------------------------------------------------------------
-- In a group, with an enemy targeted, mounted and in a city (FRV-876, FRV-877)
--------------------------------------------------------------------------------

local OUT_OF_FIGHT = "Pre-cast Seal of Righteousness"

-- Timers that run when their time has come. Returns Wait(seconds), which gives the helper's line afterwards
local function RealTimers(env)
    local timers = {}
    env.C_Timer.After = function(delay, callback) timers[#timers + 1] = { at = env.clock + delay, run = callback } end
    return function(seconds)
        env.clock = env.clock + seconds
        local due, later = {}, {}
        for _, timer in ipairs(timers) do
            local list = timer.at <= env.clock and due or later
            list[#list + 1] = timer
        end
        timers = later
        for _, timer in ipairs(due) do timer.run() end
        return Now(env)
    end
end

-- Join or leave a group: 1 the player's own, 2 a battleground's team
local function Group(env, kind, on)
    env[kind == 1 and "isGrouped" or "isInTeam"] = on
    env.FireEvent(on and "GROUP_JOINED" or "GROUP_LEFT", kind, "Party-1")
end

H.test("In a group: off by default, from 15 s after joining until the group is left (FRV-876)", function()
    local ns, env = LoadRet("Speed 2.80")
    local Wait = RealTimers(env)
    Group(env, 1, true)
    H.eq(Wait(20), nil, "off by default")
    ns.SetOption("wrathHelper.conditions.inGroup", true)
    H.eq(Now(env), OUT_OF_FIGHT, "switched on: the group is older than that")
    Group(env, 1, nil)
    H.eq(Wait(0), nil, "left")

    Group(env, 1, true)
    H.eq(Wait(14.9), nil, "14.9 s in the next one")
    H.eq(Wait(0.2), OUT_OF_FIGHT, "15 s, by the time alone")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    H.eq(Wait(0), OUT_OF_FIGHT, "a loading screen does not start it over")
    env.FireEvent("GROUP_ROSTER_UPDATE")
    H.eq(Wait(0), OUT_OF_FIGHT, "nor somebody who joins")
    Group(env, 1, nil)

    Group(env, 1, true)
    Wait(10)
    Group(env, 1, nil)
    H.eq(Wait(10), nil, "a group of 10 s never shows it")
    Group(env, 1, true)
    H.eq(Wait(10), nil, "nor do two short ones add up")
    H.eq(Wait(5.1), OUT_OF_FIGHT, "the second one alone")
    Group(env, 1, nil)

    ns.SetOption("wrathHelper.conditions.inGroupSeconds", 0)
    Group(env, 1, true)
    H.eq(Now(env), OUT_OF_FIGHT, "0: at once")
    ns.SetOption("wrathHelper.conditions.inGroupSeconds", 40)
    H.eq(Now(env), nil, "a longer wait counts at once")
    H.eq(Wait(40.1), OUT_OF_FIGHT, "and ends on its own")
    -- the end of the group was not told
    env.isGrouped = nil
    env.FireEvent("GROUP_ROSTER_UPDATE")
    H.eq(Now(env), nil, "seen when the client tells of the group again")
end)

H.test("In a group: a battleground's team does not count, a group from before the login does (FRV-876)", function()
    local ns, env = LoadRet("Speed 2.80")
    local Wait = RealTimers(env)
    ns.SetOption("wrathHelper.conditions.inGroup", true)
    ns.SetOption("wrathHelper.conditions.inBattleground", false)
    env.instance = "pvp"
    env.FireEvent("PLAYER_ENTERING_WORLD")
    Group(env, 2, true)
    env.FireEvent("GROUP_ROSTER_UPDATE")
    H.eq(Wait(30), nil, "alone in a battleground")
    Group(env, 1, true)
    H.eq(Wait(15.1), OUT_OF_FIGHT, "with a party of the player's own")
    Group(env, 2, nil)
    H.eq(Now(env), OUT_OF_FIGHT, "the team's end is not the party's")
    -- a category the client hides: ask whether there is a group
    env.isGrouped = nil
    env.FireEvent("GROUP_LEFT", SECRET, "Party-1")
    H.eq(Now(env), nil, "a hidden category")

    for _, isLate in ipairs({ false, true }) do
        ns, env = Load("PALADIN", { wrathHelper = { conditions = { inGroup = true } } }, function(env)
            env.known[TALENT], env.weapon, env.isGrouped = true, "Speed 2.80", not isLate
        end)
        Wait = RealTimers(env)
        if isLate then
            env.isGrouped = true
            env.FireEvent("GROUP_ROSTER_UPDATE")
        end
        ns.RefreshConditions()
        H.eq(Wait(14), nil, "from the login or /reload on")
        H.eq(Wait(1.1), OUT_OF_FIGHT, "15 s later")
    end
end)

H.test("With an enemy targeted: a living one that can be attacked, until it is dropped or dies (FRV-877)", function()
    local ns, env = LoadRet("Speed 2.80")
    local function Target(target)
        env.target = target
        env.FireEvent("PLAYER_TARGET_CHANGED")
        return Now(env)
    end
    H.eq(Target({}), nil, "off by default")
    ns.SetOption("wrathHelper.conditions.enemyTargeted", true)
    H.eq(Now(env), OUT_OF_FIGHT, "on")
    H.eq(Target(nil), nil, "no target")
    H.eq(Target({ isFriend = true }), nil, "a friend")
    H.eq(Target({ isDead = true }), nil, "a corpse")
    local enemy = {}
    H.eq(Target(enemy), OUT_OF_FIGHT, "an enemy")
    env.FireEvent("UNIT_HEALTH", "target")
    H.eq(Now(env), OUT_OF_FIGHT, "it lost health")
    enemy.isDead = true
    env.FireEvent("UNIT_HEALTH", "target")
    H.eq(Now(env), nil, "it died")
    enemy.isDead = nil
    env.FireEvent("UNIT_HEALTH", "target")
    H.eq(Now(env), OUT_OF_FIGHT, "it was revived")
    local rival = { isFriend = true }
    H.eq(Target(rival), nil, "somebody friendly")
    for _, unit in ipairs({ "player", "target" }) do
        rival.isFriend = nil
        env.FireEvent("UNIT_FACTION", unit)
        H.eq(Now(env), OUT_OF_FIGHT, "turned hostile while targeted, told of the " .. unit)
        rival.isFriend = true
        env.FireEvent("UNIT_FACTION", unit)
        H.eq(Now(env), nil, "and friendly again")
    end
    H.eq(Target({ isDead = SECRET }), nil, "a hidden answer is no enemy")
    env.UnitCanAttack = function() return SECRET end
    H.eq(Target({}), nil, "nor is this one")
end)

H.test("Hide while mounted, Hide in cities and inns: out of a fight only, on by default, not with Always (FRV-877)", function()
    local ns, env = LoadRet("Speed 2.80")
    env.instance = "party"
    env.FireEvent("PLAYER_ENTERING_WORLD")
    H.eq(Helper(env), OUT_OF_FIGHT, "in a dungeon")
    for _, case in ipairs({ { "isMounted", "PLAYER_MOUNT_DISPLAY_CHANGED", "hideMounted" },
        { "isResting", "PLAYER_UPDATE_RESTING", "hideResting" } }) do
        env[case[1]] = true
        env.FireEvent(case[2])
        H.eq(Now(env), nil, case[1])
        Fight(env, true)
        H.eq(Now(env), "Cast Seal of Righteousness", case[1] .. " in a fight")
        Fight(env, false)
        H.eq(Now(env), nil, case[1] .. " after it")
        ns.SetOption("wrathHelper.conditions.always", true)
        H.eq(Now(env), OUT_OF_FIGHT, case[1] .. " with Always")
        ns.SetOption("wrathHelper.conditions.always", false)
        ns.SetOption("wrathHelper.conditions." .. case[3], false)
        H.eq(Now(env), OUT_OF_FIGHT, case[3] .. " off")
        ns.SetOption("wrathHelper.conditions." .. case[3], true)
        env[case[1]] = nil
        env.FireEvent(case[2])
        H.eq(Now(env), OUT_OF_FIGHT, "back")
        -- the client's answer changes a moment after its event
        env.FireEvent(case[2])
        env[case[1]] = true
        H.eq(Helper(env), nil, case[1] .. ", the answer late")
        env[case[1]] = SECRET
        env.FireEvent(case[2])
        H.eq(Helper(env), OUT_OF_FIGHT, case[1] .. ", a hidden answer")
        env[case[1]] = nil
        env.FlushTimers()
    end
end)

-- The lines of a control's tooltip
local function Tip(env, name)
    local lines = {}
    env.GameTooltip = { SetOwner = function() end, Show = function() end, Hide = function() end,
        SetText = function(_, text) lines[1] = text end, AddLine = function(_, text) lines[#lines + 1] = text end }
    Control(env, name).scripts.OnEnter(Control(env, name))
    return lines
end

-- Click a checkbox of the page
local function Click(env, name, on)
    Control(env, name).checked = on
    Control(env, name).scripts.OnClick(Control(env, name))
end

H.test("the new conditions on the page: defaults, tooltips, what greys them, Reset to default (FRV-876, FRV-877)", function()
    local ns, env = LoadRet("Speed 2.80")
    H.same({ Control(env, "InGroup").checked, Control(env, "EnemyTargeted").checked, Control(env, "HideMounted").checked,
        Control(env, "HideResting").checked }, { false, false, true, true }, "the defaults")
    H.same(Tip(env, "InGroup"), { "In a group", "The text shows while you are in a party or raid, also out of combat. A "
        .. "battleground's team does not count.", "Default: off" }, "In a group")
    H.same(Tip(env, "InGroupSecondsInput"), { "Seconds in the group first", "A group counts only after you have been in it "
        .. "this long, so a layer swap or another group of a few seconds does not switch the text on. 0: at once.",
        "Default: 15 s", "Needs \"In a group\"." }, "its number")
    H.eq(Tip(env, "EnemyTargeted")[2], "The text shows while your target is a living enemy you can attack, also out of combat.", "enemy")
    H.eq(Tip(env, "HideMounted")[2], "Out of combat the text is hidden while you are mounted.", "mounted")
    H.eq(Tip(env, "HideResting")[2], "Out of combat the text is hidden while you rest in a city or an inn.", "resting")
    Click(env, "InGroup", true)
    H.eq(Control(env, "InGroupSecondsInput").isOn and Tip(env, "InGroupSecondsInput")[4], nil, "it counts now")
    Click(env, "Always", true)
    for _, name in ipairs({ "InGroup", "InGroupSecondsInput", "EnemyTargeted", "HideMounted", "HideResting" }) do
        H.eq(Tip(env, name)[4], "Not used while \"Always\" is checked.", name)
        H.eq(Control(env, name).isOn, false, name .. " is grey")
    end
    for _, name in ipairs({ "Always", "HideMounted", "HideResting" }) do Click(env, name, false) end
    ns.SetOption("wrathHelper.conditions.inGroupSeconds", 45)
    ResetCard(env)
    H.same(ns.GetDB().wrathHelper.conditions, ns.DefaultConditions(), "Reset to default")
end)

--------------------------------------------------------------------------------
-- The reminders (FRV-857)
--------------------------------------------------------------------------------

local GREATER_MIGHT, DEVOTION, RETRIBUTION = 25782, 465, 7294
NAMES[GREATER_MIGHT], NAMES[DEVOTION], NAMES[RETRIBUTION] = "Greater Blessing of Might", "Devotion Aura", "Retribution Aura"
NAMES[19742], NAMES[20217] = "Blessing of Wisdom", "Blessing of Kings"
local NO_BLESSING, NO_AURA, NO_SEAL = "You don't have an active Blessing", "You don't have an active Aura",
    "You don't have an active Seal"
local SAMPLES = { NO_BLESSING, "Turn off Righteous Fury", "Refresh your Blessing of Wisdom before it expires" }

-- A Paladin without the talent who knows a Blessing, an Aura and a seal, or another class; env.children: the frames of the
-- reminders' block, env.clocks: every frame without a parent
local function LoadReminders(saved, prepare, class)
    return Load(class or "PALADIN", saved, function(env)
        env.known = { [MIGHT] = true, [DEVOTION] = true, [COMMAND] = true }
        env.children, env.clocks, env.hidesList = {}, {}, true
        local create = env.CreateFrame
        env.CreateFrame = function(kind, name, parent)
            local frame = create(kind, name, parent)
            if parent and parent == env.ForeverSpellTimersReminders then env.children[#env.children + 1] = frame end
            if not parent and not name then env.clocks[#env.clocks + 1] = frame end
            return frame
        end
        if prepare then prepare(env) end
    end)
end

-- The next frame of everything that waits for a time
local function Tick(env)
    for _, frame in ipairs(env.clocks) do
        if frame:IsShown() and frame.scripts.OnUpdate then frame.scripts.OnUpdate(frame, 0.01) end
    end
end

-- The reminders' lines from the top, right now; second return: their frames
local function LinesNow(env)
    local shown, texts = {}, {}
    for _, frame in ipairs(env.children) do
        if frame.styled and frame:IsShown() then shown[#shown + 1] = frame end
    end
    table.sort(shown, function(a, b) return a.y < b.y end)
    for index, frame in ipairs(shown) do texts[index] = frame.styled.line.shownText end
    H.eq(env.ForeverSpellTimersReminders:IsShown(), #texts > 0, "the block shows with its lines only")
    return texts, shown
end

-- The same after the timers and the next frame
local function Lines(env)
    env.FlushTimers()
    Tick(env)
    return LinesNow(env)
end

-- A cast of the player's with the name it is aimed at
local function CastAt(env, spellID, target)
    env.FireEvent("UNIT_SPELLCAST_SENT", "player", target, "Cast-1", spellID)
    Cast(env, spellID)
end

H.test("the reminders: a line per missing buff in a fight, gone when it is cast there; nothing in the open world (FRV-857)", function()
    local _, env = LoadReminders()
    H.same(Lines(env), {}, "out of a fight")
    Fight(env, true)
    H.same(Lines(env), { NO_BLESSING, NO_AURA }, "in a fight, without a target no seal is missed")
    local frames = select(2, LinesNow(env))
    H.eq(frames[1].styled.icon.texture, "icon" .. MIGHT, "the icon of a spell the character knows")
    H.same(frames[1].styled.line.color, { 1, 0.2, 0.2 }, "red")
    CastAt(env, MIGHT, "Somebody")
    H.same(Lines(env), { NO_BLESSING, NO_AURA }, "a Blessing for somebody else")
    CastAt(env, MIGHT, "Tester")
    H.same(LinesNow(env), { NO_AURA }, "for the player: at once")
    CastAt(env, DEVOTION, "")
    H.same(Lines(env), {}, "an Aura")
    Fight(env, false)
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.same(Lines(env), {}, "out of it")
    Fight(env, true)
    H.same(Lines(env), { NO_BLESSING, NO_AURA }, "what the client showed in between counts")
    CastAt(env, MIGHT, SECRET)
    H.same(Lines(env), { NO_AURA }, "a hidden target: nobody knows, so nothing is said")
    CastAt(env, MIGHT, "Tester")
    env.FireEvent("UNIT_SPELLCAST_SENT", "player", "Somebody", "Cast-1", SECRET)
    Cast(env, GREATER_MIGHT)
    H.same(Lines(env), { NO_AURA }, "nor with a hidden spell")
    -- a client that gives an empty list and says that it hides buffs
    env.hidesList = nil
    env.C_Secrets.ShouldAurasBeSecret = function() return env.fighting == true end
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.same(Lines(env), { NO_AURA }, "an empty list is no proof then")
    env.C_Secrets.ShouldAurasBeSecret = nil
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.same(Lines(env), { NO_BLESSING, NO_AURA }, "only when it hides nothing")
end)

H.test("the reminders: buffs from before the fight, a full name as the target, death, /reload in a fight (FRV-857)", function()
    local _, env = LoadReminders(nil, function(env) env.UnitName = function() return "Tester", "Oakheart" end end)
    env.buffs = { { 1, MIGHT, env.clock + 3600, 3600, false }, { 2, DEVOTION, 0, 0 } }
    env.FireEvent("UNIT_AURA", "player", SECRET)
    env.FlushTimers()
    Fight(env, true)
    H.same(Lines(env), {}, "both up")
    env.dead = true
    env.FireEvent("PLAYER_DEAD")
    H.same(Lines(env), {}, "dead: no line")
    env.dead = nil
    env.FireEvent("PLAYER_ALIVE")
    H.same(Lines(env), { NO_BLESSING, NO_AURA }, "alive again in the fight: both are gone")
    CastAt(env, GREATER_MIGHT, "Tester Oakheart")
    H.same(Lines(env), { NO_AURA }, "the full name is the player's too")

    _, env = LoadReminders(nil, function(env) env.fighting, env.target = true, {} end)
    env.FireEvent("UNIT_AURA", "player", SECRET)
    env.clock = env.clock + 5
    H.same(Lines(env), {}, "after a /reload in a fight nothing is known")
    env.FireEvent("PLAYER_REGEN_DISABLED")
    env.isSilent = true
    env.FireEvent("ADDON_RESTRICTION_STATE_CHANGED")
    env.FlushTimers()
    H.same(Lines(env), { NO_BLESSING, NO_AURA }, "until the client says that these buffs are not hidden")

    _, env = LoadReminders(nil, function(env) env.buffs = { { 2, DEVOTION, 0, 0, false } } end)
    Fight(env, true)
    H.same(Lines(env), { NO_BLESSING, NO_AURA }, "another Paladin's Aura does not count")
end)

H.test("the reminders: the stance bar tells the Aura in a fight (FRV-857)", function()
    local _, env = LoadReminders(nil, function(env)
        env.fighting, env.forms = true, { { false, DEVOTION }, { false, RETRIBUTION } }
    end)
    env.FireEvent("PLAYER_REGEN_DISABLED")
    H.same(Lines(env), { NO_AURA }, "none is active, also after a /reload in the fight")
    env.forms[2][1] = true
    env.FireEvent("UPDATE_SHAPESHIFT_FORM")
    H.same(Lines(env), {}, "one is")
    env.forms = { { SECRET, DEVOTION }, { false, SECRET } }
    env.FireEvent("UPDATE_SHAPESHIFT_FORMS")
    H.same(Lines(env), {}, "hidden: as before")
    env.GetNumShapeshiftForms = function() return SECRET end
    env.FireEvent("UPDATE_SHAPESHIFT_FORMS")
    H.same(Lines(env), {}, "also their number")
end)

H.test("the reminders: a buff that runs out gets its line by the time alone, and Warn before counts (FRV-857)", function()
    local ns, env = LoadReminders()
    env.instance = "party"
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.buffs = { { 1, MIGHT, env.clock + 100, 3600 }, { 2, DEVOTION, 0, 0 } }
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.same(Lines(env), {}, "100 s left")
    env.clock = env.clock + 39
    H.same(Lines(env), {}, "61 s")
    env.clock = env.clock + 1
    Tick(env)
    local texts, frames = LinesNow(env)
    H.same(texts, { "Refresh your Blessing of Might before it expires" }, "60 s, without any event")
    H.same(frames[1].styled.line.color, { 1, 0.9, 0.1 }, "yellow")
    ns.SetOption("reminders.warnBefore", 30)
    H.same(LinesNow(env), {}, "a shorter time counts at once")
    env.clock = env.clock + 30
    Tick(env)
    H.eq(#LinesNow(env), 1, "30 s")
    env.clock, env.buffs = env.clock + 30, { { 2, DEVOTION, 0, 0 } }
    Tick(env)
    H.same(LinesNow(env), { NO_BLESSING }, "and its end")
end)

H.test("the Seal's line: in a fight with a living enemy after 1.5 s, not beside the Unsealed Wrath text (FRV-857)", function()
    local ns, env = LoadReminders()
    ns.SetOption("spells.paladinSeals.enabled", false)
    ns.SetOption("reminders.show.paladinBlessing", false)
    ns.SetOption("reminders.show.paladinAura", false)
    env.FlushTimers()
    ns.SetOption("reminders.conditions.always", true)
    env.target = {}
    env.FireEvent("PLAYER_TARGET_CHANGED")
    env.clock = env.clock + 10
    H.same(Lines(env), {}, "out of a fight never, also with Always")
    Fight(env, true)
    H.same(Lines(env), {}, "the fight begins")
    env.clock = env.clock + 1.5
    H.same(Lines(env), { NO_SEAL }, "1.5 s without a seal, also with the seal bar off")
    H.same(Bars(env), {}, "no bar")
    env.target.isDead = true
    env.FireEvent("UNIT_HEALTH", "target")
    H.same(LinesNow(env), {}, "the enemy died")
    env.target = {}
    env.FireEvent("PLAYER_TARGET_CHANGED")
    env.clock = env.clock + 2
    H.same(Lines(env), { NO_SEAL }, "the next one")
    Fight(env, false)
    env.target = { isFriend = true }
    env.FireEvent("PLAYER_TARGET_CHANGED")
    env.target.isFriend = nil
    Fight(env, true)
    env.clock = env.clock + 1.6
    H.same(Lines(env), { NO_SEAL }, "somebody friendly who attacks: the fight's start asks about the target again")
    CastSeal(env, COMMAND)
    H.same(LinesNow(env), {}, "cast")
    env.clock = env.clock + 30
    H.same(Lines(env), {}, "it ran out just now")
    env.clock = env.clock + 1.6
    H.same(Lines(env), { NO_SEAL }, "1.6 s ago")

    env.known[TALENT], env.known[RIGHTEOUSNESS], env.weapon = true, true, "Speed 2.80"
    env.FireEvent("PLAYER_TALENT_UPDATE")
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16)
    H.eq(Helper(env) ~= nil, true, "the Unsealed Wrath text is there")
    H.same(Lines(env), {}, "it tells which seal to cast")
    ns.SetOption("unsealedWrath", false)
    env.clock = env.clock + 1.6
    H.same(Lines(env), { NO_SEAL }, "without it the line is back")
end)

H.test("when the reminders show: their own conditions, apart from the helper's (FRV-857)", function()
    local ns, env = LoadReminders()
    for _, kind in ipairs({ "party", "raid", "pvp" }) do
        env.instance = kind
        env.FireEvent("PLAYER_ENTERING_WORLD")
        H.same(Lines(env), { NO_BLESSING, NO_AURA }, kind)
    end
    env.isMounted, env.isResting = true, true
    env.FireEvent("PLAYER_MOUNT_DISPLAY_CHANGED")
    H.eq(#Lines(env), 2, "the helper's Hide rows are not theirs")
    env.instance, env.isMounted, env.isResting = nil, nil, nil
    env.FireEvent("PLAYER_ENTERING_WORLD")
    H.same(Lines(env), {}, "the open world")
    ns.SetOption("reminders.conditions.always", true)
    H.eq(#Lines(env), 2, "Always")
    H.eq(ns.GetDB().wrathHelper.conditions.always, false, "the helper's stays")
    env.taxi = true
    env.FireEvent("PLAYER_CONTROL_LOST")
    H.same(Lines(env), {}, "on a flight path")
    env.taxi = nil
    env.FireEvent("PLAYER_CONTROL_GAINED")
    ns.SetOption("reminders.conditions.always", false)
    ns.SetOption("wrathHelper.conditions.always", true)
    H.same(Lines(env), {}, "and the other way round")
end)

H.test("the lines: an effect goes on while others come and go, icons, a kind's look (FRV-857)", function()
    local ns, env = LoadReminders()
    ns.SetOption("reminders.missing.effect", "pulse")
    Fight(env, true)
    local _, frames = Lines(env)
    local aura = frames[2]
    local group = aura.styled.line.group
    local count, y = group.count, aura.y
    H.eq(group.isPlaying, true, "it plays")
    CastAt(env, MIGHT, "Tester")
    H.same(Lines(env), { NO_AURA }, "the line above is gone")
    H.eq(aura.y < y, true, "it moved up")
    H.eq(group.isPlaying and group.count, count, "its effect did not start again")
    ns.SetOption("reminders.missing.size", 30)
    H.eq(aura.styled.line.size, 30, "a new size")
    H.eq(aura.styled.icon:IsShown(), true, "an icon")
    ns.SetOption("reminders.showIcon", false)
    H.eq(aura.styled.icon:IsShown(), false, "without")
    CastAt(env, DEVOTION, "")
    H.same(Lines(env), {}, "all is well")
    H.eq(group.isPlaying, false, "nothing plays unseen")
end)

H.test("the reminders on and off: each one, all, by command, the AddOn, a character without the spells (FRV-857)", function()
    local ns, env = LoadReminders()
    local slash = env.SlashCmdList.FST
    Fight(env, true)
    ns.SetOption("reminders.show.paladinAura", false)
    H.same(Lines(env), { NO_BLESSING }, "one off")
    ns.SetOption("reminders.show.paladinAura", true)
    H.same(Lines(env), { NO_BLESSING }, "on again in a fight: not known")
    for _, case in ipairs({ { "", false }, { "", true }, { "off", false }, { "OFF", false }, { "on", true } }) do
        env.printed = {}
        slash("reminders " .. case[1])
        H.eq(ns.GetDB().reminders.enabled, case[2], "/fst reminders " .. case[1])
        H.eq(env.printed[1]:find(case[2] and "Reminders enabled." or "Reminders disabled.", 1, true) ~= nil, true, "said so")
    end
    env.printed = {}
    slash("reminders maybe")
    H.eq(env.printed[1]:find("Invalid value 'maybe' for 'reminders' (expected on or off)", 1, true) ~= nil, true, "anything else")
    Fight(env, false)
    env.FlushTimers()
    Fight(env, true)
    H.eq(#Lines(env), 2, "on")
    slash("off")
    H.same(Lines(env), {}, "the AddOn is off")
    slash("on")

    Fight(env, false)
    env.FlushTimers()
    Fight(env, true)
    env.known[MIGHT] = nil
    env.FireEvent("SPELLS_CHANGED")
    H.same(LinesNow(env), { NO_AURA }, "a Blessing the character does not know")
    env.known[19742] = true
    H.same(Lines(env), { NO_BLESSING, NO_AURA }, "asked again a moment later")
end)

H.test("Edit Mode: a sample of each kind, one object with the bars or apart, Reset position (FRV-857)", function()
    local ns, env = LoadReminders({ x = 40, y = -200 }, function(env)
        env.editMode = {}
        env.EventRegistry = { RegisterCallback = function(_, name, callback) env.editMode[name] = callback end }
    end)
    local OVERLAY = "ForeverSpellTimersRemindersOverlay"
    EditMode(env, true)
    H.same(Lines(env), SAMPLES, "a sample of each kind")
    H.eq(env[BARS_OVERLAY]:IsShown() and not env[OVERLAY]:IsShown(), true, "one object with the bars")
    H.eq(ns.GetRemindersHeight() > 0, true, "whose overlay reaches over the lines")
    Click(env, "RemindersWithBars", false)
    local place = ns.GetDB().reminders
    -- half the bar (8), the gap (4) and half the block (11) under the bar's center
    H.same({ place.withBars, place.x, place.y }, { false, 40, -223 }, "apart: it stays where it was")
    H.eq(env[OVERLAY]:IsShown() and ns.GetRemindersHeight(), 0, "an overlay of its own")
    Drag(env, "ForeverSpellTimersReminders", OVERLAY, 300, 120)
    H.same({ place.x, place.y, ns.GetDB().x, ns.GetDB().y }, { 300, 120, 40, -200 }, "only the reminders moved")
    env.popup = nil
    Control(env, "ResetRemindersPosition").scripts.OnClick()
    H.eq(place.x, 300, "Reset position asks first")
    env.popup.callback()
    H.same({ place.x, place.y, place.withBars }, { 40, -223, false }, "under the bars, still apart")

    -- every bar off: the bars' place can still be dragged for the reminders that stand under it
    ns.SetOption("spells.paladinSeals.enabled", false)
    ns.SetOption("unsealedWrath", false)
    H.eq(env[BARS_OVERLAY]:IsShown(), false, "nothing stands at the bars' place")
    ns.SetOption("reminders.show.paladinSeal", false)
    H.eq(env[OVERLAY]:IsShown(), true, "the reminders alone")
    ns.SetOption("reminders.withBars", true)
    H.eq(env[BARS_OVERLAY]:IsShown() and not env[OVERLAY]:IsShown(), true, "back under the bars' place")
    H.same(Lines(env), SAMPLES, "with their samples")
    ns.SetOption("reminders.enabled", false)
    H.same(Lines(env), {}, "off")
    H.eq(env[BARS_OVERLAY]:IsShown(), false, "nothing to move")
    ns.SetOption("reminders.enabled", true)
    EditMode(env, false)
    H.same(Lines(env), {}, "the samples are gone")
end)

H.test("/fst test shows a sample line of each kind for a while; /fst debug reminders (FRV-857)", function()
    local ns, env = LoadReminders()
    local slash = env.SlashCmdList.FST
    slash("test")
    H.same(LinesNow(env), SAMPLES, "samples")
    H.eq(#Bars(env), 1, "and the test bar")
    env.clock = env.clock + 15
    Tick(env)
    H.same(LinesNow(env), {}, "gone after 15 s")
    ns.SetOption("spells.paladinSeals.enabled", false)
    env.printed = {}
    slash("test")
    H.eq(env.printed[1]:find("Sample reminders shown, but no test bars. Every bar of your class is switched off", 1, true) ~= nil,
        true, "without a bar")
    H.eq(#LinesNow(env), 3, "the samples alone")

    env.Enum = { SecrecyLevel = { NeverSecret = 0, AlwaysSecret = 1, ContextuallySecret = 2 },
        AddOnRestrictionType = { Combat = 0, Encounter = 1, Map = 4 } }
    env.C_RestrictedActions = { IsAddOnRestrictionActive = function(kind)
        return kind == 0 and env.fighting == true or kind == 4 and SECRET
    end }
    env.C_Secrets.GetSpellAuraSecrecy = function(id) return id == DEVOTION and 0 or 2 end
    local function Debug()
        env.printed = {}
        slash("debug reminders")
        return table.concat(env.printed, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    end
    env.forms = { { true, DEVOTION }, { SECRET, SECRET } }
    env.buffs = { { 1, MIGHT, env.clock + 900, 3600 } }
    env.clock = env.clock + 20
    local text = Debug()
    for _, part in ipairs({ "hidden, no condition holds", "Blessing: present (Blessing of Might 19740), read from the buffs 0 s ago, ends in 880 s",
        "Aura: present (Devotion Aura 465), the stance bar 0 s ago", "Seal: absent, the seal tracking", "465 NeverSecret",
        "7294 ContextuallySecret", "Your buffs: 1 listed, all readable", "Active restrictions: Map (secret)",
        "1: Devotion Aura 465, active true; 2: secret, active secret" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
    end
    Fight(env, true)
    env.forms = nil
    CastAt(env, MIGHT, SECRET)
    text = Debug()
    for _, part in ipairs({ "shown by \"In combat\"", "Blessing: unknown", "Your buffs: the client hides the list",
        "Active restrictions: Combat, Map (secret)", "Stance bar: no forms" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
    end
    ns.SetOption("reminders.enabled", false)
    H.eq(Debug():find("No reminder is on.", 1, true) ~= nil, true, "off")

    _, env = Load("MONK")
    env.printed = {}
    env.SlashCmdList.FST("debug reminders")
    H.eq(env.printed[1]:find("There are no reminders for a Monk yet, only for: Paladin, Hunter, Priest, Mage, Warlock, Rogue, Shaman, Warrior, Druid.",
        1, true) ~= nil, true, "a class without any")
    H.eq(env.printed[2]:find("Main hand:", 1, true) ~= nil, true, "whose weapons are printed too")
end)

H.test("the Reminders cards: what greys a row and why, the class's list, Reset to default (FRV-857)", function()
    local ns, env = LoadReminders()
    H.same({ Control(env, "RemindersEnabled").checked, Control(env, "RemindersAlways").checked,
        Control(env, "RemindersInCombat").checked, Control(env, "RemindersAfterCombat").checked,
        Control(env, "RemindersInDungeon").checked, Control(env, "RemindersInBattleground").checked,
        Control(env, "RemindersShowIcon").checked, Control(env, "RemindersWithBars").checked },
        { true, false, true, false, true, true, true, true }, "the defaults")
    for _, name in ipairs({ "StacksLeft", "InGroup", "EnemyTargeted", "HideMounted", "HideResting" }) do
        H.eq(Control(env, "Reminders" .. name), nil, name .. " is only the helper's")
    end
    H.eq(Tip(env, "RemindersInCombat")[2], "The reminders show while you are in combat.", "they are called reminders")
    H.eq(Tip(env, "RemindersAfterCombatSecondsInput")[4], "Needs \"Keep showing after combat\".", "a number without its row")
    H.eq(Tip(env, "ResetRemindersPosition")[3], "Not used while \"Move with the timer bars\" is checked.", "no place of its own")
    Click(env, "RemindersAlways", true)
    H.eq(Tip(env, "RemindersInDungeon")[4], "Not used while \"Always\" is checked.", "Always")
    Click(env, "ReminderpaladinAura", false)
    H.eq(ns.GetDB().reminders.show.paladinAura, false, "one reminder off on the class's tab")
    H.eq(Tip(env, "ReminderpaladinAura")[2], ns.REMINDERS[2].note, "its note")
    Click(env, "RemindersEnabled", false)
    H.eq(Tip(env, "RemindersAlways")[4], "Needs \"Enable reminders\".", "all off")
    H.eq(Tip(env, "ReminderpaladinAura")[4], "Needs \"Enable reminders\" on the General tab.", "also on the class's tab")
    Click(env, "InCombat", false)
    ns.SetOption("reminders.warnBefore", 300)
    Control(env, "ResetReminders").scripts.OnClick()
    H.eq(ns.GetDB().reminders.enabled, false, "it asks first")
    env.popup.callback()
    local wanted = ns.DefaultReminders()
    wanted.show.paladinAura = false
    H.same(ns.GetDB().reminders, wanted, "Reset to default: the card's settings, not the class's list")
    H.eq(ns.GetDB().wrathHelper.conditions.inCombat, false, "nor the helper's")

    ns, env = Load("MONK")
    H.eq(Tip(env, "RemindersEnabled")[4],
        "There are no reminders for a Monk yet, only for: Paladin, Hunter, Priest, Mage, Warlock, Rogue, Shaman, Warrior, Druid.", "a class without any")
    H.eq(Control(env, "ReminderpaladinSeal").isOn, true, "a Paladin's list can be set up on every character")
    H.eq(ns.GetDB().reminders.enabled, true, "nothing changed for the others")
end)

--------------------------------------------------------------------------------
-- Righteous Fury by the talents, the Blessing the player wants (FRV-862)
--------------------------------------------------------------------------------

local FURY_BUFF, KINGS = 25780, 20217
NAMES[FURY_BUFF] = "Righteous Fury"
local NO_FURY, FURY_ENDS, FURY_OFF = "You don't have an active Righteous Fury",
    "Refresh your Righteous Fury before it expires", "Turn off Righteous Fury"

-- A Paladin with these points in Holy, Protection and Retribution and only the reminder for Righteous Fury on
local function LoadFury(talents)
    local ns, env = LoadReminders(nil, function(env) env.known[FURY_BUFF], env.talents = true, { talents } end)
    for _, key in ipairs({ "paladinBlessing", "paladinAura", "paladinSeal" }) do ns.SetOption("reminders.show." .. key, false) end
    env.FlushTimers()
    return ns, env
end

-- The buffs the player has now, told by the client
local function SetBuffs(env, ...)
    env.buffs = { ... }
    env.FireEvent("UNIT_AURA", "player", SECRET)
    env.FlushTimers()
end

-- What /fst debug reminders prints, without its colors
local function DebugReminders(env)
    env.printed = {}
    env.SlashCmdList.FST("debug reminders")
    return (table.concat(env.printed, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

H.test("Righteous Fury: by the talents; a respec and the other talent group count without a /reload (FRV-862)", function()
    local ns, env = LoadFury({ 5, 31, 15 })
    H.same(Lines(env), {}, "out of a fight")
    Fight(env, true)
    H.same(Lines(env), { NO_FURY }, "Protection without it")
    H.eq(select(2, LinesNow(env))[1].styled.icon.texture, "icon" .. FURY_BUFF, "its icon")
    Cast(env, FURY_BUFF)
    H.same(LinesNow(env), {}, "cast in the fight")
    env.clock = env.clock + 1740
    Tick(env)
    H.same(LinesNow(env), { FURY_ENDS }, "60 s left")
    Fight(env, false)
    SetBuffs(env, { 1, FURY_BUFF, env.clock + 900, 1800 })

    ns.SetOption("reminders.options.paladinRighteousFuryOffWhen", "always")
    env.talents[1] = { 5, 15, 31 }
    env.FireEvent("TRAIT_CONFIG_UPDATED", 1001)
    env.FlushTimers()
    Fight(env, true)
    local texts, frames = Lines(env)
    H.same(texts, { FURY_OFF }, "a respec to Retribution")
    H.same(frames[1].styled.line.color, { 1, 0.5, 0 }, "orange")
    Fight(env, false)
    env.talents[2], env.talentGroup = { 0, 31, 20 }, 2
    env.FireEvent("ACTIVE_TALENT_GROUP_CHANGED", 2, 1)
    env.FlushTimers()
    Fight(env, true)
    H.same(Lines(env), {}, "the other talent group is Protection")

    local reads = env.talentReads
    env.talents[2] = { 31, 0, 20 }
    env.FireEvent("PLAYER_TALENT_UPDATE")
    H.same(Lines(env), {}, "in a fight the last read stays")
    H.eq(env.talentReads, reads, "nothing is read there")
    Fight(env, false)
    env.FlushTimers()
    Fight(env, true)
    H.same(Lines(env), { FURY_OFF }, "read when the fight was over: Holy")
    Fight(env, false)

    local Wait = RealTimers(env)
    env.FireEvent("PLAYER_TALENT_UPDATE")
    Wait(0)
    env.talents[2] = { 0, 31, 20 }
    Fight(env, true)
    H.same(LinesNow(env), { FURY_OFF }, "the event came before the client answers with the new talents")
    Fight(env, false)
    Wait(3)
    Fight(env, true)
    H.same(LinesNow(env), {}, "it is asked again a moment later")
end)

H.test("Righteous Fury: a tie, no points and a failed read are no spec, Always and Never need none (FRV-862)", function()
    local function Fails() error("no such config") end
    for what, case in pairs({
        ["a tie"] = { talents = { 25, 25, 1 }, says = "Holy 25, Protection 25, Retribution 1, spec: none" },
        ["no points"] = { talents = { 0, 0, 0 }, says = "Holy 0, Protection 0, Retribution 0, spec: none" },
        ["hidden points"] = { talents = { 5, SECRET, 15 }, says = "Holy 5, Protection ?, Retribution 15, spec: none" },
        ["no config"] = { says = "not read, so no spec" },
        ["a call that fails"] = { talents = { 5, 31, 15 }, Currency = Fails, says = "not read, so no spec" }
    }) do
        local ns, env = LoadFury({ 5, 31, 15 })
        H.eq(DebugReminders(env):find("Talent trees: Holy 5, Protection 31, Retribution 15, spec: Protection", 1, true) ~= nil,
            true, "a read that works")
        env.talents[1] = case.talents
        env.C_Traits.GetGroupCurrencyInfo = case.Currency or env.C_Traits.GetGroupCurrencyInfo
        env.FireEvent("PLAYER_TALENT_UPDATE")
        env.FlushTimers()
        H.eq(DebugReminders(env):find("Talent trees: " .. case.says, 1, true) ~= nil, true, what .. ": /fst debug reminders")
        Fight(env, true)
        H.same(Lines(env), {}, what .. ": nothing without it")
        ns.SetOption("reminders.options.paladinRighteousFury", "always")
        H.same(Lines(env), { NO_FURY }, what .. ": Always")
        ns.SetOption("reminders.options.paladinRighteousFury", "talents")
        Cast(env, FURY_BUFF)
        H.same(Lines(env), {}, what .. ": nor with it")
        ns.SetOption("reminders.options.paladinRighteousFury", "never")
        ns.SetOption("reminders.options.paladinRighteousFuryOffWhen", "always")
        H.same(Lines(env), { FURY_OFF }, what .. ": Never")
    end
end)

H.test("Righteous Fury: In any group, Always, a Paladin who has not learned it (FRV-862)", function()
    local ns, env = LoadFury({ 31, 5, 15 })
    SetBuffs(env, { 1, FURY_BUFF, env.clock + 1800, 1800 })
    ns.SetOption("reminders.options.paladinRighteousFuryOffWhen", "group")
    Fight(env, true)
    H.same(Lines(env), {}, "alone")
    Group(env, 1, true)
    H.same(Lines(env), { FURY_OFF }, "in a group, at once")
    Group(env, 1, false)
    Group(env, 2, true)
    H.same(Lines(env), {}, "a battleground's team is none")
    ns.SetOption("reminders.options.paladinRighteousFuryOffWhen", "always")
    H.same(Lines(env), { FURY_OFF }, "Always: also alone")
    env.known[FURY_BUFF] = nil
    env.FireEvent("SPELLS_CHANGED")
    H.same(Lines(env), {}, "under level 10")
end)

do -- a block: the file is at Lua's limit of locals
-- The others in the player's party or raid now, { role, class, isOffline, guid } each; without any the player is alone
local function SetParty(env, ...)
    env.group = select("#", ...) > 0 and { ... } or nil
    env.isGrouped = env.group ~= nil
    env.FireEvent("GROUP_ROSTER_UPDATE")
end

H.test("Righteous Fury: only while somebody else tanks: joins, changes the role, goes offline, leaves (FRV-1240)", function()
    for what, talents in pairs({ Retribution = { 5, 15, 31 }, Holy = { 31, 5, 15 } }) do
        local ns, env = LoadFury(talents)
        SetBuffs(env, { 1, FURY_BUFF, env.clock + 1800, 1800 })
        Fight(env, true)
        local function Is(expected, text) H.same(Lines(env), expected, what .. ": " .. text) end
        Is({}, "alone")
        SetParty(env, { "DAMAGER", "MAGE" })
        Is({}, "with a Mage")
        SetParty(env, { "DAMAGER", "MAGE" }, { "TANK", "WARRIOR" })
        Is({ FURY_OFF }, "a tank joins")
        env.group[2][3] = true
        env.FireEvent("UNIT_CONNECTION", "party2", false)
        Is({}, "goes offline")
        env.group[2][3] = nil
        env.FireEvent("UNIT_CONNECTION", "party2", true)
        Is({ FURY_OFF }, "is back")
        env.group[2][1] = "DAMAGER"
        env.FireEvent("PLAYER_ROLES_ASSIGNED")
        Is({}, "deals damage now")
        env.group[2][1] = "TANK"
        env.FireEvent("ROLE_CHANGED_INFORM", "Somebody", "Leader", "DAMAGER", "TANK")
        Is({ FURY_OFF }, "tanks again")
        env.role = "TANK"
        env.FireEvent("PLAYER_ROLES_ASSIGNED")
        Is({}, "the player tanks too")
        env.role = nil
        env.isRaid = true
        env.FireEvent("GROUP_ROSTER_UPDATE")
        Is({ FURY_OFF }, "the party is a raid")
        env.isRaid = nil
        SetParty(env, { "DAMAGER", "MAGE" })
        Is({}, "the tank leaves")
        ns.SetOption("reminders.options.paladinRighteousFury", "never")
        Is({}, "Never")
        SetParty(env, { "TANK", "DRUID" })
        Is({ FURY_OFF }, "Never, with a tank")
        SetParty(env)
        Is({}, "the group is over")
    end
end)

H.test("Righteous Fury: a dungeon group without roles goes by the classes (FRV-1240)", function()
    local _, env = LoadFury({ 5, 15, 31 })
    SetBuffs(env, { 1, FURY_BUFF, env.clock + 1800, 1800 })
    Fight(env, true)
    SetParty(env, { nil, "WARRIOR" }, { nil, "PRIEST" })
    H.same(Lines(env), {}, "outside")
    env.instance = "party"
    env.FireEvent("PLAYER_ENTERING_WORLD")
    H.same(Lines(env), { FURY_OFF }, "in the dungeon")
    SetParty(env, { nil, "MAGE" }, { nil, "PRIEST" })
    H.same(Lines(env), {}, "only a Mage and a Priest")
end)

H.test("Righteous Fury: a hidden role stays as it was read last, for that member only; read only when needed (FRV-1240)", function()
    local ns, env = LoadFury({ 5, 15, 31 })
    SetBuffs(env, { 1, FURY_BUFF, env.clock + 1800, 1800 })
    Fight(env, true)
    SetParty(env, { "TANK", "WARRIOR" }, { "DAMAGER", "MAGE" })
    H.same(Lines(env), { FURY_OFF }, "a tank")
    env.group[1][1], env.group[2][1] = SECRET, SECRET
    env.FireEvent("GROUP_ROSTER_UPDATE")
    H.same(Lines(env), { FURY_OFF }, "both roles hidden: the last answers go on")
    H.eq(DebugReminders(env):find("so somebody else tanks", 1, true) ~= nil, true, "/fst debug reminders")
    env.group[1][2], env.group[1][4] = SECRET, "Player-WARRIOR"
    env.FireEvent("GROUP_ROSTER_UPDATE")
    H.same(Lines(env), { FURY_OFF }, "the class too")
    SetParty(env, { SECRET, "MAGE" })
    H.same(Lines(env), {}, "the tank leaves, and the Mage takes over the unit, not the role")
    SetParty(env, { SECRET, "WARRIOR", nil, "Player-New" })
    H.same(Lines(env), {}, "a new member with a hidden role is no tank")
    env.group[1][1] = "TANK"
    env.FireEvent("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    H.same(Lines(env), { FURY_OFF }, "the client tells again")
    env.group[1][1], env.group[1][4] = SECRET, SECRET
    env.FireEvent("GROUP_ROSTER_UPDATE")
    H.same(Lines(env), { FURY_OFF }, "with a hidden GUID it is still the same unit")

    local reads = env.roleReads
    env.clock = env.clock + 1
    ns.UpdateReminders()
    env.FireEvent("UNIT_AURA", "player", SECRET)
    env.FlushTimers()
    H.eq(env.roleReads, reads, "no update of the lines reads the roles")
    ns.SetOption("reminders.show.paladinRighteousFury", false)
    env.FlushTimers()
    reads = env.roleReads
    env.FireEvent("GROUP_ROSTER_UPDATE")
    env.FlushTimers()
    H.eq(env.roleReads, reads, "nor does anything with the reminder off")
end)

-- A Retribution Paladin with Righteous Fury and a Blessing up in a fight, who is always told to turn Righteous Fury off;
-- env.callbacks: what listens to Blizzard's callbacks
local function LoadCancel(prepare)
    local ns, env = LoadReminders(nil, function(env)
        env.known[FURY_BUFF], env.talents, env.callbacks = true, { { 5, 15, 31 } }, {}
        env.EventRegistry = { RegisterCallback = function(_, name, callback) env.callbacks[name] = callback end }
        if prepare then prepare(env) end
    end)
    ns.SetOption("reminders.show.paladinAura", false)
    ns.SetOption("reminders.options.paladinRighteousFuryOffWhen", "always")
    SetBuffs(env, { 1, FURY_BUFF, env.clock + 1800, 1800 }, { 2, MIGHT, env.clock + 1800, 1800 })
    Fight(env, true)
    H.same(Lines(env), { FURY_OFF }, "it is on in the fight")
    return ns, env
end

-- A click on one of Blizzard's buff buttons, right before the client turns the buff off
local function ClickBuff(env, id, mouseButton, auraType)
    env.callbacks["BuffButton.OnClick"](nil, { auraType = auraType or "Buff", buttonInfo = { auraInstanceID = id, index = 1 } },
        mouseButton or "RightButton")
end

H.test("Righteous Fury turned off in a fight: a right-click, /cancelaura by name or ID; a cast brings the line back (FRV-1240)",
    function()
        for what, Cancel in pairs({
            ["a right-click"] = function(env) ClickBuff(env, 1) end,
            ["/cancelaura with the name"] = function(env) env.CancelSpellByName("righteous FURY") end,
            ["/cancelaura with the ID"] = function(env) env.C_Spell.CancelSpellByID(FURY_BUFF) end
        }) do
            local _, env = LoadCancel()
            Cancel(env)
            H.same(LinesNow(env), {}, what .. ": at once")
            table.remove(env.buffs, 1)
            env.FireEvent("UNIT_AURA", "player", SECRET)
            H.same(Lines(env), {}, what .. ": after the client's event")
            env.clock = env.clock + 60
            env.FireEvent("UNIT_AURA", "player", SECRET)
            H.same(Lines(env), {}, what .. ": for the rest of the fight")
            Cast(env, FURY_BUFF)
            H.same(Lines(env), { FURY_OFF }, what .. ": cast again")
        end
    end)

H.test("another buff clicked off in a fight: nothing is missed, the line is right again after it (FRV-1240)", function()
    local _, env = LoadCancel()
    ClickBuff(env, 2, "LeftButton")
    ClickBuff(env, 2, "RightButton", "Debuff")
    env.CancelSpellByName("Arcane Intellect")
    env.CancelSpellByName(SECRET)
    env.C_Spell.CancelSpellByID(SECRET)
    H.same(Lines(env), { FURY_OFF }, "a left click, a debuff, a buff nobody follows, hidden ones")
    ClickBuff(env, 2)
    H.same(Lines(env), {}, "a hidden buff: it may have been Righteous Fury, and no line says that the Blessing is missing")
    H.eq(DebugReminders(env):find("unknown since you right-clicked a buff", 1, true) ~= nil, true, "/fst debug reminders")
    table.remove(env.buffs, 2)
    Fight(env, false)
    env.FireEvent("UNIT_AURA", "player", SECRET)
    env.FlushTimers()
    Fight(env, true)
    H.same(Lines(env), { NO_BLESSING, FURY_OFF }, "what the client showed after the fight")
end)

H.test("Righteous Fury turned off out of a fight, a client without one of the calls (FRV-1240)", function()
    local ns, env = LoadCancel()
    Fight(env, false)
    ns.SetOption("reminders.conditions.always", true)
    H.same(Lines(env), { FURY_OFF }, "the reminders show always")
    ClickBuff(env, 2)
    H.same(LinesNow(env), { NO_BLESSING, FURY_OFF }, "a buff the client shows is known")
    ClickBuff(env, 1)
    H.same(LinesNow(env), { NO_BLESSING }, "and so is this one")
    env.buffs = {}
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.same(Lines(env), { NO_BLESSING }, "off")
    SetBuffs(env, { 1, FURY_BUFF, env.clock + 1800, 1800 })
    H.same(Lines(env), { NO_BLESSING, FURY_OFF }, "on again")
    env.buffs = {}
    env.FireEvent("UNIT_AURA", "player", SECRET)
    H.same(Lines(env), { NO_BLESSING }, "turned off some other way: with the next frame")

    ns, env = LoadCancel(function(env) env.CancelSpellByName, env.EventRegistry, env.hasNoCancel = nil, nil, true end)
    H.eq(env.C_Spell.CancelSpellByID, nil, "a client without them")
    Fight(env, false)
    SetBuffs(env)
    Fight(env, true)
    H.same(Lines(env), { NO_BLESSING }, "goes by its buff list")
end)
end

H.test("Blessing I want: the line names the one that is missing, also beside another one (FRV-862)", function()
    local ns, env = LoadReminders()
    ns.SetOption("reminders.show.paladinAura", false)
    SetBuffs(env, { 1, MIGHT, env.clock + 3000, 3600, false })
    Fight(env, true)
    H.same(Lines(env), {}, "Any")
    ns.SetOption("reminders.options.paladinBlessing", "might")
    H.same(Lines(env), {}, "the one that is up")
    Fight(env, false)
    ns.SetOption("reminders.options.paladinBlessing", "kings")
    env.FlushTimers()
    Fight(env, true)
    local texts, frames = Lines(env)
    H.same(texts, { "You don't have an active Blessing of Kings" }, "Kings")
    H.eq(frames[1].styled.icon.texture, "icon" .. KINGS, "with its icon")
    CastAt(env, KINGS, "Tester")
    H.same(LinesNow(env), {}, "cast")
    env.clock = env.clock + 3550
    Tick(env)
    H.same(LinesNow(env), { "Refresh your Blessing of Kings before it expires" }, "its end")
end)

H.test("the options on the class's tab: what greys them and why, Reset to default leaves them (FRV-862, FRV-863)", function()
    local ns, env = LoadReminders()
    local BLESSING, FURY_ROW, GROUP_ROW, DELAY = "ReminderOptionpaladinBlessing", "ReminderOptionpaladinRighteousFury",
        "ReminderOptionpaladinRighteousFuryOffWhen", "ReminderOptionhunterCombatDelayInput"
    H.same({ Control(env, BLESSING).choice, Control(env, FURY_ROW).choice, Control(env, GROUP_ROW).choice,
        Control(env, DELAY).shownText }, { "Any", "By talents", "When somebody else tanks", "3" }, "the defaults")
    H.same({ Tip(env, GROUP_ROW)[1], Tip(env, GROUP_ROW)[3] }, { "Tell me to turn it off",
        "Default: When somebody else tanks" }, "the choice of when")
    H.eq(Tip(env, BLESSING)[1], "Blessing I want", "its name")
    H.eq(Tip(env, FURY_ROW)[3], "Default: By talents", "its default")
    H.same({ Tip(env, DELAY)[1], Tip(env, DELAY)[3] }, { "Warn after seconds in combat", "Default: 3 s" }, "the Hunter's delay")
    ns.SetOption("reminders.options.paladinRighteousFury", "always")
    H.eq(Tip(env, GROUP_ROW)[4], "Not used with \"Expect Righteous Fury\" on Always.", "nothing to turn off")
    H.eq(Control(env, GROUP_ROW).isOn, false, "grey")
    Click(env, "ReminderpaladinBlessing", false)
    H.eq(Tip(env, BLESSING)[4], "Needs \"Blessing\".", "its reminder is off")
    for _, key in ipairs({ "hunterTravelAspect", "hunterStuckInMelee", "hunterMeleeAspect", "hunterHawkInMelee" }) do
        ns.SetOption("reminders.show." .. key, false)
    end
    H.eq(Control(env, DELAY).isOn, true, "one of several reminders still goes by the Hunter's delay")
    Click(env, "ReminderhunterPetPassive", false)
    H.eq(Tip(env, DELAY)[4], "Needs one of these: \"Cheetah or Pack in a fight\", \"Stuck in melee\", \"Shooting with a melee "
        .. "Aspect\", \"Melee with Aspect of the Hawk\", \"Pet on Passive\".", "none does")
    Click(env, "RemindersEnabled", false)
    H.eq(Tip(env, FURY_ROW)[4], "Needs \"Enable reminders\" on the General tab.", "all off")
    Control(env, "ResetReminders").scripts.OnClick()
    env.popup.callback()
    H.eq(ns.GetDB().reminders.options.paladinRighteousFury, "always", "the General tab's reset is for its own card")
end)

--------------------------------------------------------------------------------
-- The Hunter's reminders (FRV-863)
--------------------------------------------------------------------------------

local ASPECT_HAWK, CHEETAH, PACK, TRUESHOT = 13165, 5118, 13159, 19506
NAMES[ASPECT_HAWK], NAMES[CHEETAH], NAMES[PACK], NAMES[TRUESHOT] = "Aspect of the Hawk", "Aspect of the Cheetah",
    "Aspect of the Pack", "Trueshot Aura"
local NO_ASPECT, TO_HAWK, NO_TRUESHOT = "You don't have an active Aspect", "Switch to Aspect of the Hawk",
    "You don't have an active Trueshot Aura"

local function LoadHunter(prepare)
    return LoadReminders(nil, function(env)
        env.known = { [ASPECT_HAWK] = true, [CHEETAH] = true, [PACK] = true, [TRUESHOT] = true }
        if prepare then prepare(env) end
    end, "HUNTER")
end

H.test("a Hunter's reminders: no Aspect, no Trueshot Aura, cast in a fight, death (FRV-863)", function()
    local ns, env = LoadHunter()
    H.same(Lines(env), {}, "out of a fight")
    Fight(env, true)
    H.same(Lines(env), { NO_ASPECT, NO_TRUESHOT }, "neither")
    Cast(env, ASPECT_HAWK)
    H.same(LinesNow(env), { NO_TRUESHOT }, "an Aspect: at once")
    Cast(env, TRUESHOT)
    H.same(Lines(env), {}, "both")
    env.clock = env.clock + 1740
    Tick(env)
    H.same(LinesNow(env), { "Refresh your Trueshot Aura before it expires" }, "60 s left")
    env.FireEvent("PLAYER_DEAD")
    H.same(Lines(env), { NO_ASPECT, NO_TRUESHOT }, "death takes both")
    Fight(env, false)
    SetBuffs(env, { 1, PACK, 0, 0, false }, { 2, TRUESHOT, env.clock + 900, 1800, false })
    Fight(env, true)
    env.clock = env.clock + 10
    H.same(Lines(env), { NO_ASPECT }, "another Hunter's Pack is not his Aspect, another one's Trueshot Aura counts")
    Fight(env, false)

    _, env = LoadHunter(function(env) env.known[TRUESHOT] = nil end)
    Fight(env, true)
    H.same(Lines(env), { NO_ASPECT }, "a Hunter without Trueshot Aura")
    _, env = LoadHunter(function(env) env.fighting = true end)
    env.clock = env.clock + 10
    H.same(Lines(env), {}, "after a /reload in a fight nothing is known")
    Cast(env, CHEETAH)
    H.same(LinesNow(env), { TO_HAWK }, "but what he casts there is, and the fight goes on for more than 3 s")

    ns, env = LoadHunter()
    env.SlashCmdList.FST("test")
    H.same(LinesNow(env), { NO_ASPECT, TO_HAWK, "Refresh your Trueshot Aura before it expires" }, "his own samples")
    H.eq(ns.GetReminderProblem(), nil, "he has reminders")
end)

H.test("Cheetah or Pack: 3 s into a fight by the time alone, until he switches or the fight ends (FRV-863)", function()
    local ns, env = LoadHunter()
    ns.SetOption("reminders.show.hunterTrueshotAura", false)
    -- a dungeon shows reminders also out of a fight
    env.instance = "party"
    env.FireEvent("PLAYER_ENTERING_WORLD")
    SetBuffs(env, { 1, CHEETAH, 0, 0 })
    env.clock = env.clock + 100
    H.same(Lines(env), {}, "out of a fight")
    Fight(env, true)
    H.same(Lines(env), {}, "the fight begins")
    env.clock = env.clock + 2.9
    Tick(env)
    H.same(LinesNow(env), {}, "2.9 s")
    env.clock = env.clock + 0.1
    Tick(env)
    local texts, frames = LinesNow(env)
    H.same(texts, { TO_HAWK }, "3 s, without any event")
    H.same(frames[1].styled.line.color, { 1, 0.5, 0 }, "orange")
    H.eq(frames[1].styled.icon.texture, "icon" .. ASPECT_HAWK, "the icon of the one to switch to")
    ns.SetOption("reminders.options.hunterCombatDelay", 5)
    H.same(LinesNow(env), {}, "a longer delay counts at once")
    env.clock = env.clock + 2
    Tick(env)
    H.same(LinesNow(env), { TO_HAWK }, "5 s")
    Cast(env, ASPECT_HAWK)
    H.same(Lines(env), {}, "he switched")
    Cast(env, PACK)
    H.same(Lines(env), { TO_HAWK }, "his own Pack")
    Fight(env, false)
    H.same(LinesNow(env), {}, "the fight is over")
    Click(env, "ReminderhunterTravelAspect", false)
    Fight(env, true)
    env.clock = env.clock + 6
    H.same(Lines(env), {}, "switched off")
end)

--------------------------------------------------------------------------------
-- The Hunter's hints from his shots and the signs of melee (FRV-864)
--------------------------------------------------------------------------------

local ASPECT_MONKEY, ASPECT_BEAST, WING_CLIP, ARCANE_SHOT = 13163, 13161, 2974, 3044
NAMES[ASPECT_MONKEY], NAMES[ASPECT_BEAST], NAMES[ARCANE_SHOT] = "Aspect of the Monkey", "Aspect of the Beast", "Arcane Shot"
local TO_MONKEY, TO_BEAST = "Switch to Aspect of the Monkey", "Switch to Aspect of the Beast"
local MAIN_HAND, RANGED = 0, 2

-- A Hunter with an Aspect in a fight with a living enemy
local function HunterFight(aspect, prepare)
    local ns, env = LoadHunter(function(env)
        for _, spellID in ipairs({ ASPECT_MONKEY, ASPECT_BEAST, WING_CLIP }) do env.known[spellID] = true end
        env.known[TRUESHOT] = nil
        env.target = {}
        if prepare then prepare(env) end
    end)
    SetBuffs(env, { 1, aspect, 0, 0 })
    Fight(env, true)
    env.FlushTimers()
    return ns, env
end

-- Let time pass in steps of 0.25 s, every frame's clock running; each: called at every step
local function Pass(env, seconds, each)
    for _ = 1, seconds / 0.25 do
        env.clock = env.clock + 0.25
        if each then each() end
        Tick(env)
    end
end

H.test("stuck in melee: swings or the range without a shot for 3 s; a shot, the Monkey or the fight's end takes it (FRV-864)", function()
    local _, env = HunterFight(ASPECT_HAWK)
    env.FireEvent("PLAYER_SWING", 2.8, RANGED)
    Pass(env, 2.75)
    H.same(LinesNow(env), {}, "out of melee")
    env.FireEvent("PLAYER_SWING", 2, MAIN_HAND)
    H.same(LinesNow(env), {}, "he swings 2.75 s after his shot")
    Pass(env, 0.25)
    H.same(LinesNow(env), { TO_MONKEY }, "3 s after it, by the time alone")
    env.FireEvent("PLAYER_SWING", 2.8, RANGED)
    H.same(LinesNow(env), {}, "an Auto Shot")
    Pass(env, 3, function() if env.clock % 2 == 0 then env.FireEvent("PLAYER_SWING", 2, MAIN_HAND) end end)
    H.same(LinesNow(env), { TO_MONKEY }, "stuck again")
    Cast(env, ARCANE_SHOT)
    H.same(LinesNow(env), {}, "a shot that is a cast")
    Pass(env, 6)
    H.same(LinesNow(env), {}, "no shot, no melee: he runs, or the target is out of range")

    -- the range alone, asked for by the time
    env.range = true
    Pass(env, 0.25)
    H.same(LinesNow(env), { TO_MONKEY }, "the target stands next to him")
    Pass(env, 10)
    H.same(LinesNow(env), { TO_MONKEY }, "and stays there")
    env.range = false
    Pass(env, 2.75)
    H.same(LinesNow(env), { TO_MONKEY }, "a sign inside the window")
    Pass(env, 0.25)
    H.same(LinesNow(env), {}, "none any more")
    env.range = true
    Pass(env, 0.25)
    Cast(env, ASPECT_MONKEY)
    H.same(LinesNow(env), {}, "with the Monkey on")
    Cast(env, ASPECT_BEAST)
    H.same(LinesNow(env), { TO_MONKEY }, "the Beast is not the Monkey")
    env.target = { isDead = true }
    env.FireEvent("UNIT_HEALTH", "target")
    H.same(LinesNow(env), {}, "the target died")
    env.target = {}
    env.FireEvent("PLAYER_TARGET_CHANGED")
    H.same(LinesNow(env), { TO_MONKEY }, "the next one")
    Fight(env, false)
    H.same(Lines(env), {}, "the fight is over")
    local reads = env.rangeReads
    Pass(env, 5)
    H.eq(env.rangeReads, reads, "the range is asked for only in a fight")
end)

H.test("the signs: hidden answers, no Wing Clip, another player's Aspect unknown say nothing (FRV-864)", function()
    local _, env = HunterFight(ASPECT_HAWK)
    env.range = SECRET
    Pass(env, 4)
    env.FireEvent("PLAYER_SWING", 2, SECRET)
    env.FireEvent("PLAYER_SWING", SECRET, SECRET)
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", SECRET)
    H.same(LinesNow(env), {}, "secret ones")
    env.range = nil
    Pass(env, 1)
    H.same(LinesNow(env), {}, "no answer")
    env.FireEvent("PLAYER_SWING", SECRET, MAIN_HAND)
    H.same(LinesNow(env), { TO_MONKEY }, "a swing whose duration is hidden is one")

    _, env = HunterFight(ASPECT_HAWK, function(env) env.known[WING_CLIP] = nil end)
    env.range = true
    Pass(env, 4)
    H.same({ LinesNow(env), env.rangeReads }, { {} }, "without Wing Clip the range is not asked for")
    env.known[WING_CLIP] = true
    env.FireEvent("SPELLS_CHANGED")
    env.FlushTimers()
    Pass(env, 0.25)
    H.same(LinesNow(env), { TO_MONKEY }, "learned")
    -- the client can deny a known spell right after the event
    env.known[WING_CLIP] = nil
    env.FireEvent("SPELLS_CHANGED")
    env.C_Timer.After = function(delay, callback) env.again = { delay, callback } end
    env.FlushTimers()
    H.eq(env.again and env.again[1], 3, "asked again 3 s later")
    env.known[WING_CLIP] = true
    Pass(env, 5)
    H.same(LinesNow(env), {}, "until then the range is not known")
    env.again[2]()
    Pass(env, 0.25)
    H.same(LinesNow(env), { TO_MONKEY }, "Wing Clip is there again")

    _, env = LoadHunter(function(env)
        env.known[ASPECT_MONKEY], env.known[WING_CLIP], env.known[TRUESHOT], env.target = true, true, nil, {}
        env.fighting, env.range = true, true
    end)
    env.FlushTimers()
    Pass(env, 5)
    H.same(LinesNow(env), {}, "after a /reload in the fight the Aspect is not known")
end)

H.test("shooting for 3 s with a melee Aspect on; the way back is one shot in melee (FRV-864)", function()
    for _, aspect in ipairs({ ASPECT_MONKEY, ASPECT_BEAST }) do
        local ns, env = HunterFight(aspect)
        Pass(env, 5)
        H.same(LinesNow(env), {}, "no shot")
        env.FireEvent("PLAYER_SWING", 2, RANGED)
        Pass(env, 2)
        env.FireEvent("PLAYER_SWING", 2, RANGED)
        Pass(env, 0.75)
        H.same(LinesNow(env), {}, "2.75 s of shooting")
        Pass(env, 0.25)
        H.same(LinesNow(env), { TO_HAWK }, "3 s")
        env.range = true
        Pass(env, 0.25)
        H.same(LinesNow(env), {}, "a sign of melee")
        env.range = false
        Pass(env, 3, function() if env.clock % 1 == 0 then Cast(env, ARCANE_SHOT) end end)
        H.same(LinesNow(env), { TO_HAWK }, "3 s after the last one, still shooting")
        Pass(env, 4)
        H.same(LinesNow(env), {}, "he stopped shooting")
        ns.SetOption("reminders.show.hunterMeleeAspect", false)
        env.FlushTimers()
        Pass(env, 6, function() if env.clock % 1 == 0 then Cast(env, ARCANE_SHOT) end end)
        H.same(LinesNow(env), {}, "switched off")
    end
end)

H.test("Fighting style Melee: neither hint, the lines name the Beast, or the Monkey until it is known (FRV-864)", function()
    local ns, env = HunterFight(CHEETAH)
    env.range = true
    Pass(env, 3.25)
    H.same(LinesNow(env), { TO_MONKEY }, "Ranged: one line for the Cheetah in melee")
    ns.SetOption("reminders.options.hunterFightingStyle", "melee")
    env.FlushTimers()
    Pass(env, 0.25)
    H.same(LinesNow(env), { TO_BEAST }, "Melee")
    env.known[ASPECT_BEAST] = nil
    env.FireEvent("SPELLS_CHANGED")
    H.same(LinesNow(env), { TO_MONKEY }, "the Beast is not known")
    env.known[ASPECT_BEAST] = true
    env.FireEvent("SPELLS_CHANGED")
    Cast(env, ASPECT_HAWK)
    H.same(LinesNow(env), { TO_BEAST }, "the Hawk in melee for more than 3 s")
    env.range = false
    Pass(env, 5)
    H.same(LinesNow(env), {}, "out of melee")
    env.range = true
    Pass(env, 3)
    H.same(LinesNow(env), {}, "back in melee")
    Pass(env, 0.25)
    H.same(LinesNow(env), { TO_BEAST }, "for 3 s")
    Cast(env, ASPECT_BEAST)
    H.same(LinesNow(env), {}, "the Beast")
    env.range = false
    Pass(env, 8, function() if env.clock % 1 == 0 then Cast(env, ARCANE_SHOT) end end)
    H.same(LinesNow(env), {}, "shooting with it is his own choice")
end)

H.test("the signs of melee make no garbage while they go on (FRV-864, FRV-945)", function()
    local _, env = HunterFight(ASPECT_HAWK)
    env.range = true
    Pass(env, 3.25)
    H.same(LinesNow(env), { TO_MONKEY }, "a line")
    -- 0.0025 s a frame: the range is asked for 10 times, the lines look at nothing new
    collectgarbage("collect")
    collectgarbage("stop")
    local before, reads = collectgarbage("count"), env.rangeReads
    for _ = 1, 1000 do
        env.clock = env.clock + 0.0025
        Tick(env)
    end
    local bytes = (collectgarbage("count") - before) * 1024 / 1000
    collectgarbage("restart")
    H.eq(math.abs(env.rangeReads - reads - 10) <= 1, true, "4 times a second, not every frame")
    H.eq(bytes < 10, true, bytes .. " bytes a frame")
end)

--------------------------------------------------------------------------------
-- The Hunter's tracking, pet and ammo (FRV-865)
--------------------------------------------------------------------------------

local TRACK_BEASTS, TRACK_HUMANOIDS, CALL_PET, LONE_WOLF = 1494, 19883, 883, 415370
NAMES[TRACK_BEASTS], NAMES[TRACK_HUMANOIDS], NAMES[LONE_WOLF] = "Track Beasts", "Track Humanoids", "Lone Wolf"
local NO_TRACKING, TO_HUMANOIDS = "You don't have an active Tracking", "Switch to Track Humanoids"
local NO_PET, PET_DEAD, DISMISS = "You don't have an active Pet", "Your pet is dead", "Dismiss your pet (Lone Wolf)"

-- A Hunter in a fight whose Aspect is fine; the talent trees say that he does not have Lone Wolf
local function HunterOut(prepare)
    local ns, env = HunterFight(ASPECT_HAWK, function(env)
        env.known[CALL_PET] = true
        env.talents, env.traits = { { 31, 0, 0 } }, { { 1, 1 }, { LONE_WOLF, 0 } }
        if prepare then prepare(env) end
    end)
    Pass(env, 3)
    return ns, env
end

-- The client tells an event; the lines after what waits for the next frame, and 2 s later for the pet's
local function Tell(env, event, ...)
    env.FireEvent(event, ...)
    env.FlushTimers()
    Pass(env, 2)
    return LinesNow(env)
end

H.test("tracking: none at all, and another one than Track Humanoids in a battleground (FRV-865)", function()
    local function Set(env, beasts, humanoids)
        env.tracking = { { "Repair", "other", nil, true }, { "Track Beasts", "spell", TRACK_BEASTS, beasts },
            -- the client may list one without its spell
            { "Track Humanoids", "spell", nil, humanoids } }
        return Tell(env, "MINIMAP_UPDATE_TRACKING")
    end
    local _, env = HunterOut(function(env) env.known[TRACK_BEASTS], env.known[TRACK_HUMANOIDS] = true, true end)
    H.same(LinesNow(env), {}, "an empty list tells nothing")
    H.same(Set(env, false, false), { NO_TRACKING }, "none, only the town's filter")
    H.same(Set(env, true, false), {}, "Track Beasts")
    H.same(Set(env, SECRET, false), {}, "hidden")
    env.isBattleground = true
    H.same(Set(env, true, false), { TO_HUMANOIDS }, "in a battleground")
    H.same(Set(env, false, false), { TO_HUMANOIDS }, "one line, not two")
    H.same(Set(env, false, true), {}, "Track Humanoids")
    env.isBattleground = SECRET
    H.same(Set(env, true, false), {}, "a hidden battleground is none")

    _, env = HunterOut()
    H.same(Set(env, false, false), {}, "a Hunter who knows no tracking spell")
end)

H.test("the pet in a fight: it dies, its body goes, he revives, dismisses and calls it; mounted (FRV-865)", function()
    local _, env = HunterOut()
    H.same(Tell(env, "UNIT_PET", "player"), {}, "a Hunter who never had a pet")
    H.eq(env.ForeverSpellTimersCharacter, nil, "nothing to remember")
    env.pet = { happiness = 3 }
    H.same(Tell(env, "UNIT_PET", "player"), {}, "it is out")
    H.same(env.ForeverSpellTimersCharacter, { hasPet = true, isPetDead = false }, "remembered for this character")
    env.pet.isDead = true
    H.same(Tell(env, "UNIT_HEALTH", "pet"), { PET_DEAD }, "it died")
    env.pet = nil
    H.same(Tell(env, "UNIT_PET", "player"), { PET_DEAD }, "its body is gone")
    H.eq(env.ForeverSpellTimersCharacter.isPetDead, true, "also after a /reload")
    env.pet = { happiness = 3 }
    H.same(Tell(env, "UNIT_PET", "player"), {}, "revived")
    env.pet = nil
    env.FireEvent("UNIT_PET", "player")
    H.same(Lines(env), {}, "a moment without it is none")
    Pass(env, 2)
    H.same(LinesNow(env), { NO_PET }, "dismissed")
    env.isMounted = true
    H.same(Tell(env, "PLAYER_MOUNT_DISPLAY_CHANGED"), {}, "mounted")
    env.isMounted = false
    H.same(Tell(env, "PLAYER_MOUNT_DISPLAY_CHANGED"), { NO_PET }, "off the mount")
    env.pet = { happiness = 3, exists = SECRET }
    H.same(Tell(env, "PET_UI_UPDATE"), {}, "a hidden answer")
    env.pet = { happiness = 3, isDead = SECRET }
    H.same(Tell(env, "PET_BAR_UPDATE"), {}, "a hidden death")

    -- the next session
    for _, case in ipairs({ { { hasPet = true, isPetDead = true }, PET_DEAD }, { { hasPet = true }, NO_PET },
        { "broken" }, { nil } }) do
        _, env = HunterOut(function(env) env.ForeverSpellTimersCharacter = case[1] end)
        H.same(LinesNow(env), { case[2] }, "remembered: " .. tostring(case[2]))
    end
    _, env = HunterOut(function(env) env.stable = { {} } end)
    H.same(LinesNow(env), { NO_PET }, "the client lists a pet that this AddOn has never seen")
    _, env = HunterOut(function(env) env.known[CALL_PET], env.stable = nil, { {} } end)
    H.same(LinesNow(env), {}, "without Call Pet")
end)

H.test("Expect a pet: Lone Wolf as a known spell or from the talent trees, Always, Never (FRV-865)", function()
    local function LoadWolf(prepare)
        return HunterOut(function(env)
            env.stable = { {} }
            if prepare then prepare(env) end
        end)
    end
    local ns, env = LoadWolf()
    H.same(LinesNow(env), { NO_PET }, "without the talent")
    ns.SetOption("reminders.options.hunterExpectPet", "never")
    H.same(Tell(env, "UNIT_PET", "player"), {}, "Never")
    env.pet = { happiness = 1, isPassive = true }
    H.same(Tell(env, "UNIT_PET", "player"), {}, "nor about one that is out")

    for name, Learn in pairs({ spell = function(env) env.known[LONE_WOLF] = true end,
        trees = function(env) env.traits[2][2] = 1 end }) do
        ns, env = LoadWolf(Learn)
        H.same(LinesNow(env), {}, name .. ": no pet, no line")
        env.pet = { happiness = 1, isPassive = true }
        H.same(Tell(env, "UNIT_PET", "player"), { DISMISS }, name .. ": one is out")
        env.pet.isDead = true
        H.same(Tell(env, "UNIT_FLAGS", "pet"), {}, name .. ": dead")
        ns.SetOption("reminders.options.hunterExpectPet", "always")
        H.same(Tell(env, "UNIT_PET", "player"), { PET_DEAD }, name .. ": Always")
    end
    -- a respec
    ns, env = LoadWolf()
    Fight(env, false)
    env.traits[2][2] = 1
    env.FireEvent("TRAIT_CONFIG_UPDATED")
    env.FlushTimers()
    Fight(env, true)
    Pass(env, 3)
    H.same(LinesNow(env), {}, "learned")

    -- no talent trees at all: what decides it is not known
    for _, key in ipairs({ "traits", "talents" }) do
        ns, env = LoadWolf(function(env) env[key] = nil end)
        H.same(LinesNow(env), {}, "By talents without the " .. key)
        ns.SetOption("reminders.options.hunterExpectPet", "always")
        H.same(Tell(env, "UNIT_PET", "player"), { NO_PET }, "Always asks for no talent")
    end
end)

H.test("an unhappy pet, one that is only content, one on Passive (FRV-865)", function()
    local ns, env = HunterOut(function(env) env.pet = { happiness = 3 } end)
    ns.SetOption("reminders.options.hunterExpectPet", "always")
    local function Is(happiness, isPassive)
        env.pet.happiness, env.pet.isPassive = happiness, isPassive
        return Tell(env, "UNIT_HAPPINESS", "pet")
    end
    H.same(Is(3), {}, "happy")
    H.same(Is(1), { "Your pet is unhappy" }, "unhappy")
    H.same(Is(2), {}, "content")
    ns.SetOption("reminders.options.hunterPetContent", true)
    H.same(Is(2), { "Your pet is not happy" }, "the option")
    H.same(Is(SECRET), {}, "hidden")
    H.same(Is(3, true), { "Your pet is on Passive" }, "on Passive")
    H.same(Is(3, SECRET), {}, "a hidden stance")
    H.same(Is(1, true), { "Your pet is unhappy", "Your pet is on Passive" }, "both")
    env.HasPetUI = function() return true, false end
    H.same(Is(1), {}, "not a Hunter's pet: no happiness, as on Blizzard's pet frame")
    Fight(env, false)
    env.pet.isPassive = true
    env.instance = "party"
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FlushTimers()
    H.same(LinesNow(env), {}, "on Passive out of a fight")
    Fight(env, true)
    H.same(LinesNow(env), {}, "the fight begins")
    Pass(env, 3)
    H.same(LinesNow(env), { "Your pet is on Passive" }, "3 s into it")
end)

H.test("ammo: the empty slot, the count as it goes down, a weapon without ammo (FRV-865)", function()
    local ns, env = HunterOut(function(env) env.known[CALL_PET] = nil end)
    local function Left(count, event)
        env.ammo = count
        return Tell(env, event or "BAG_UPDATE_DELAYED")
    end
    H.same(LinesNow(env), {}, "a weapon that needs none")
    H.same(Left(200), {}, "enough")
    H.same(Left(199), { "You are low on ammo (199 left)" }, "low")
    H.same(Left(198, "UNIT_INVENTORY_CHANGED"), { "You are low on ammo (198 left)" }, "the number follows")
    H.same(Left(0), { "You have no ammo" }, "the slot is empty, whatever its count says")
    H.same(Left(SECRET), {}, "hidden")
    ns.SetOption("reminders.options.hunterAmmoLimit", 1000)
    H.same(Left(999), { "You are low on ammo (999 left)" }, "the setting")
    H.same(Left(nil), {}, "another weapon")
end)

H.test("the reads run only for the reminders that are on, and for no other class (FRV-865)", function()
    local ns, env = HunterOut(function(env) env.pet, env.ammo = { happiness = 1 }, 10 end)
    ns.SetOption("reminders.options.hunterExpectPet", "always")
    env.FlushTimers()
    H.same(LinesNow(env), { "Your pet is unhappy", "You are low on ammo (10 left)" }, "both")
    for _, key in ipairs({ "hunterPet", "hunterPetHappiness", "hunterPetPassive", "hunterAmmo", "hunterStuckInMelee",
        "hunterMeleeAspect", "hunterHawkInMelee" }) do
        ns.SetOption("reminders.show." .. key, false)
    end
    env.FlushTimers()
    H.same(LinesNow(env), {}, "off")
    local reads = env.rangeReads
    env.UnitUsesAmmo, env.HasPetUI = nil, nil
    H.same(Tell(env, "BAG_UPDATE_DELAYED"), {}, "nothing is asked for")
    H.same(Tell(env, "UNIT_PET", "player"), {}, "nor for the pet")
    H.eq(env.rangeReads, reads, "nor for the range")

    _, env = LoadReminders(nil, function(env) env.pet, env.ammo, env.target = { happiness = 1 }, 0, {} end)
    Fight(env, true)
    Pass(env, 4)
    H.same(LinesNow(env), { NO_BLESSING, NO_AURA, NO_SEAL }, "a Paladin")
    H.same({ env.rangeReads, env.ForeverSpellTimersCharacter }, {}, "nothing asked, nothing saved")
end)

H.test("/fst debug reminders prints the Hunter's reads as the client gives them (FRV-864, FRV-865)", function()
    local ns, env = HunterOut(function(env)
        env.known[TRACK_BEASTS], env.known[TRACK_HUMANOIDS] = true, true
        env.pet, env.ammo, env.stable = { happiness = 2, isPassive = SECRET }, 640, { {}, {} }
        env.tracking = { { "Repair", "other", nil, true }, { "Track Beasts", "spell", TRACK_BEASTS, false },
            { "Track Humanoids", "spell", TRACK_HUMANOIDS, SECRET } }
    end)
    env.FireEvent("PLAYER_SWING", 2, MAIN_HAND)
    Cast(env, ARCANE_SHOT)
    env.clock = env.clock + 2
    env.range = SECRET
    local text = DebugReminders(env)
    for _, part in ipairs({ "Last shot: 2.0 s ago (Arcane Shot)", "Last sign of melee: 2.0 s ago (a swing)",
        "Target in range of Wing Clip: secret",
        "Tracking: 3 listed; Track Beasts 1494, active false; Track Humanoids 19883, active secret; 1 that are no spell",
        "In a battleground: false", "Your pet: there true, dead false; so it is alive, you have one",
        "Its happiness: 2 (1 unhappy, 2 content, 3 happy)", "Its Passive stance: active secret", "Pets the client lists: 2",
        "Lone Wolf: as a known spell no, in the talent trees no",
        "Ammo: your weapon uses it true, picture of the slot arrow, count 640",
        "Melee with Aspect of the Hawk: off. Needs \"Fighting style\" on Melee.", "Pet: asks for no line",
        "Trueshot Aura: off, you know none of its spells" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
    end
    env.known[WING_CLIP], env.ammo, env.pet = nil, 0, nil
    env.C_StableInfo.GetActivePetList = function() error("no access") end
    env.FireEvent("SPELLS_CHANGED")
    Tell(env, "UNIT_PET", "player")
    text = DebugReminders(env)
    for _, part in ipairs({ "you do not know Wing Clip", "there false, dead false; so it is none, you have one",
        "Its Passive stance: not on the pet bar", "Pets the client lists: no answer", "Pet: asks for its line (missing)" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
    end
    ns.SetOption("reminders.show.hunterAmmo", false)
    H.eq(DebugReminders(env):find("Ammo:", 1, true), nil, "only what a reminder that is on asks for")
end)

H.test("the Hunter's tab: the shared options above the reminders, what greys them and the style's own rows (FRV-864, FRV-865)", function()
    local ns, env = LoadHunter()
    local STYLE, EXPECT, DELAY, LIMIT = "ReminderOptionhunterFightingStyle", "ReminderOptionhunterExpectPet",
        "ReminderOptionhunterCombatDelayInput", "ReminderOptionhunterAmmoLimitInput"
    H.same({ Control(env, STYLE).choice, Control(env, EXPECT).choice, Control(env, DELAY).shownText, Control(env, LIMIT).shownText,
        Control(env, "ReminderOptionhunterPetContent").checked }, { "Ranged", "By talents", "3", "200", false }, "the defaults")
    H.eq(Tip(env, "ReminderhunterHawkInMelee")[4], "Needs \"Fighting style\" on Melee.", "a melee Hunter's row")
    H.eq(Control(env, "ReminderhunterStuckInMelee").isOn, true, "a ranged one's")
    ns.SetOption("reminders.options.hunterFightingStyle", "melee")
    H.eq(Tip(env, "ReminderhunterStuckInMelee")[4], "Needs \"Fighting style\" on Ranged.", "the other way round")
    H.eq(Tip(env, "ReminderhunterMeleeAspect")[4], "Needs \"Fighting style\" on Ranged.", "both hints")
    H.eq(Control(env, "ReminderhunterHawkInMelee").isOn, true, "and his own row counts")
    Click(env, "ReminderhunterPet", false)
    Click(env, "ReminderhunterPetHappiness", false)
    H.eq(Control(env, EXPECT).isOn, true, "the pet on Passive still goes by it")
    Click(env, "ReminderhunterPetPassive", false)
    H.eq(Tip(env, EXPECT)[4], "Needs one of these: \"Pet\", \"Unhappy pet\", \"Pet on Passive\".", "none does")
    H.eq(Tip(env, "ReminderOptionhunterPetContent")[4], "Needs \"Unhappy pet\".", "one reminder's own option")
    Click(env, "ReminderhunterAmmo", false)
    H.eq(Tip(env, LIMIT)[4], "Needs \"Ammo\".", "the ammo's")
end)

H.test("the reminders make no garbage while nothing changes (FRV-857, FRV-945)", function()
    local _, env = LoadReminders()
    env.buffs = { { 1, MIGHT, env.clock + 3000, 3600 } }
    env.FireEvent("UNIT_AURA", "player", SECRET)
    env.FlushTimers()
    Fight(env, true)
    H.same(Lines(env), { NO_AURA }, "a line, and a time to wait for")
    collectgarbage("collect")
    collectgarbage("stop")
    local before = collectgarbage("count")
    for _ = 1, 1000 do Tick(env) end
    local bytes = (collectgarbage("count") - before) * 1024 / 1000
    collectgarbage("restart")
    H.eq(bytes < 1, true, bytes .. " bytes a frame")
end)

--------------------------------------------------------------------------------
-- What is on the weapons (FRV-983), charges (FRV-984): with reminders of these tests alone
--------------------------------------------------------------------------------

local TEMPORARY, INSTANT_POISON, DEADLY_POISON = 2, 625, 7
NAMES[8679], NAMES[2823] = "Instant Poison", "Deadly Poison"
local LOW = { key = "testLow", kind = "number", name = "Warn under this many charges", note = "", default = 20, min = 1, max = 100 }

-- A Monk, a class without reminders of its own, with two weapons, for whom the poisons count; the lines show also out of a fight
local function LoadPoison(prepare, hands)
    local ns, env = LoadReminders({ reminders = { conditions = { always = true } } }, function(env)
        env.weapon, env.offHand = "Speed 2.60", true
        env.extraReminder = { key = "testPoison", class = "MONK", name = "Weapon poison", note = "", check = "weapon",
            reads = { "weapon" }, weapon = { families = { "instantPoison", "deadlyPoison" }, hands = hands }, icon = 8679,
            charges = { option = "testLow" }, options = { LOW },
            texts = { missing = "No poison on your {hand}", expiring = "Refresh {buff} on your {hand}" },
            moreTexts = { charges = { text = "{buff}: {count} charges left on your {hand}" } }, enabled = true }
        if prepare then prepare(env) end
    end, "MONK")
    return ns, env
end

-- What is on the two weapons changes, and the client says so with an event
local function Coat(env, main, off, event)
    env.enchants = { [0] = main, [1] = off }
    env.FireEvent(event or "WEAPON_ENCHANT_CHANGED", "player")
    return Lines(env)
end

H.test("the weapons: read at login and by each of the client's events, their time runs without one (FRV-983)", function()
    local _, env = LoadPoison()
    H.same(Lines(env), { "No poison on your weapons" }, "nothing on them, at login")
    local GOOD = { { TEMPORARY, INSTANT_POISON, 1800, 250 } }
    H.same(Coat(env, GOOD), { "No poison on your off hand" }, "WEAPON_ENCHANT_CHANGED")
    H.same(Coat(env, GOOD, GOOD, "WEAPON_SLOT_CHANGED"), {}, "WEAPON_SLOT_CHANGED")
    H.same(Coat(env, nil, GOOD, "PLAYER_EQUIPMENT_CHANGED"), { "No poison on your main hand" }, "PLAYER_EQUIPMENT_CHANGED")
    H.same(Coat(env, GOOD, GOOD, "UNIT_INVENTORY_CHANGED"), {}, "UNIT_INVENTORY_CHANGED")
    H.same(Coat(env, nil, nil, "PLAYER_ENTERING_WORLD"), { "No poison on your weapons" }, "a loading screen")
    H.eq(select(2, LinesNow(env))[1].styled.icon.texture, "icon8679", "the poison's icon")

    H.same(Coat(env, GOOD, { { 1, 1900 }, { TEMPORARY, DEADLY_POISON, 100, 90 } }), {}, "beside a permanent enchant")
    env.clock = env.clock + 39.9
    Tick(env)
    H.same(LinesNow(env), {}, "60.1 s left")
    env.clock = env.clock + 0.1
    Tick(env)
    local texts, frames = LinesNow(env)
    H.same(texts, { "Refresh Deadly Poison on your off hand" }, "60 s, by the time alone")
    H.eq(frames[1].styled.icon.texture, 1000 + DEADLY_POISON, "with the picture of what is on it")
    env.clock = env.clock + 60
    Tick(env)
    H.same(LinesNow(env), { "No poison on your off hand" }, "its end")
    H.eq(frames[1].styled.icon.texture, "icon8679", "and the icon of the first family again")
end)

H.test("the weapons: a fishing pole, a shield, empty hands and hidden answers give no line (FRV-983)", function()
    local ns, env = LoadPoison()
    local function Hold(itemClass, offHand)
        env.itemClass, env.offHand = itemClass, offHand
        return Coat(env, nil, nil, "PLAYER_EQUIPMENT_CHANGED")
    end
    H.same(Hold({ 2, 20 }, false), {}, "a fishing pole")
    H.same(Hold({ 2, 7 }, false), { "No poison on your main hand" }, "a sword and a shield")
    H.same(Hold({ 4, 6 }, true), { "No poison on your off hand" }, "no weapon in the main hand")
    H.same(Hold({ SECRET, SECRET }, SECRET), {}, "hidden what they are")
    local askItem = env.GetInventoryItemID
    env.GetInventoryItemID = function() return SECRET end
    H.same(Hold({ 2, 7 }, false), {}, "a hidden item")
    env.GetInventoryItemID = askItem
    env.weapon = nil
    H.same(Hold(nil, false), {}, "empty hands")
    env.weapon = "Speed 2.60"
    H.same(Hold({ 2, 7 }, false), { "No poison on your main hand" }, "armed again")
    for index, hidden in ipairs({ { SECRET, 625, 900 }, { TEMPORARY, SECRET, 900 }, { TEMPORARY, 40, SECRET },
        { TEMPORARY, 40, 900, SECRET } }) do
        H.same(Coat(env, { hidden }), {}, "hidden field " .. index)
    end
    env.C_Item.GetWeaponEnchantInfo = function() return SECRET end
    H.same(Coat(env), {}, "a hidden list")
    env.C_Item.GetWeaponEnchantInfo = function() error("no access") end
    H.same(Coat(env), {}, "a refused one")
    ns.SetOption("reminders.show.testPoison", false)
    H.same(Lines(env), {}, "off")
end)

H.test("the weapons: in a fight their charges are read again once a second, only while there are any (FRV-983)", function()
    local ns, env = LoadPoison(nil, { "main" })
    local poison = { TEMPORARY, INSTANT_POISON, 1800, 21 }
    H.same(Coat(env, { poison }), {}, "21 charges")
    Fight(env, true)
    env.FlushTimers()
    poison[4] = 19
    Pass(env, 0.75)
    H.same(LinesNow(env), {}, "no event tells of a used one")
    Pass(env, 0.5)
    H.same(LinesNow(env), { "Instant Poison: 19 charges left on your main hand" }, "within a second")
    local reads = env.enchantReads
    for _ = 1, 20 do ns.UpdateReminders() end
    H.eq(env.enchantReads, reads, "however often the lines are looked at")
    Pass(env, 10)
    H.eq(env.enchantReads - reads, 20, "10 s: ten looks at two hands")
    poison[4] = 0
    Pass(env, 1)
    reads = env.enchantReads
    Pass(env, 5)
    H.eq(env.enchantReads, reads, "a coating without charges is not asked for again")
    poison[4] = 100
    H.same(Coat(env, { poison }), {}, "coated again")
    Fight(env, false)
    env.FlushTimers()
    reads = env.enchantReads
    Pass(env, 5)
    H.eq(env.enchantReads, reads, "nor out of a fight")
end)

H.test("the weapons are read for a reminder that asks for them only; /fst debug reminders prints them for every class (FRV-983)", function()
    local _, env = HunterOut(function(env) env.weapon, env.ammo = "Speed 2.60", 640 end)
    Coat(env, { { TEMPORARY, INSTANT_POISON, 1800, 250 } })
    Coat(env, nil, nil, "PLAYER_EQUIPMENT_CHANGED")
    H.eq(env.enchantReads, nil, "a Hunter with every reminder on")

    env.enchants = { [0] = { { TEMPORARY, INSTANT_POISON, 1200, 180 }, { 1, 1900 } }, [1] = { { TEMPORARY, 40, SECRET } } }
    local text = DebugReminders(env)
    for _, part in ipairs({ "Main hand: a weapon to coat, 2 625 (Instant Poison), 1200 of 1800 s, 180 of 250 charges, picture 1625; "
        .. "1 1900, 0 s, 0 charges, picture 2900", "Off hand: no weapon to coat, 2 40, secret s, 0 charges, picture 1040" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
    end
    H.eq(text:find("Last event about your weapons", 1, true), nil, "nobody listens")
    env.C_Item.GetWeaponEnchantInfo, env.offHand = function() return SECRET end, SECRET
    text = DebugReminders(env)
    H.eq(text:find("Off hand: hidden whether it is a weapon, what is on it is hidden", 1, true) ~= nil, true, "hidden in " .. text)

    local ns
    ns, env = LoadPoison(function(env)
        env.Enum = { ItemEnchantType = { None = 0, Permanent = 1, Temporary = 2, Imbue = 3 } }
    end)
    H.eq(DebugReminders(env):find("Last event about your weapons: none yet", 1, true) ~= nil, true, "no event so far")
    Coat(env, { { TEMPORARY, INSTANT_POISON, 1200, 180 } })
    env.clock = env.clock + 2
    text = DebugReminders(env)
    for _, part in ipairs({ "Main hand: a weapon to coat, Temporary 625 (Instant Poison)", "Off hand: a weapon to coat, nothing on it",
        "Last event about your weapons: WEAPON_ENCHANT_CHANGED, 2.0 s ago", "Weapon poison: asks for its line (missing)" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
    end
    ns.SetOption("reminders.show.testPoison", false)
    text = DebugReminders(env)
    H.eq(text:find("No reminder is on.\n.*Main hand: a weapon to coat") ~= nil, true, "also with none on: " .. text)
end)

local SHIELD = 324
NAMES[SHIELD] = "Lightning Shield"

-- A Monk, a class without reminders of its own, with a buff that has charges, 3 when fresh; hits: how those he takes count
local function LoadShield(hits)
    return LoadReminders({ reminders = { conditions = { always = true } } }, function(env)
        env.known[SHIELD] = true
        env.extraReminder = { key = "testShield", class = "MONK", name = "Shield", note = "", check = "buff", own = true,
            spells = { { ids = { SHIELD }, duration = 600 } }, charges = { option = "testLow", full = 3, hits = hits },
            options = { { key = "testLow", kind = "number", name = "Low", note = "", default = 3, min = 1, max = 9 },
                { key = "testHits", kind = "boolean", name = "Count hits", note = "", default = true } },
            texts = { missing = "No shield", expiring = "Refresh your {buff}" },
            moreTexts = { charges = { text = "{buff}: {count} charges left" } }, enabled = true }
    end, "MONK")
end

H.test("a buff's charges: read from the buff, in a fight counted down by the hits he takes, a cast fills them (FRV-984)", function()
    local ns, env = LoadShield({ isPhysical = true, option = "testHits" })
    H.same(Lines(env), { "No shield" }, "none")
    SetBuffs(env, { 1, SHIELD, env.clock + 600, 600, true, 3 })
    H.same(LinesNow(env), {}, "3 charges")
    SetBuffs(env, { 1, SHIELD, env.clock + 600, 600, true, 2 })
    H.same(LinesNow(env), { "Lightning Shield: 2 charges left" }, "2")
    local function Hit(action, flagText, school)
        env.FireEvent("UNIT_COMBAT", "player", action, flagText, SECRET, school)
        return LinesNow(env)[1] or ""
    end
    H.eq(Hit("WOUND", "", 1), "Lightning Shield: 2 charges left", "a buff that can be read is not counted")
    Fight(env, true)
    env.FlushTimers()
    H.same({ Hit("WOUND", "ABSORB", 1), Hit("DODGE", "", 1), Hit("WOUND", "", 4), Hit("WOUND", "", SECRET), Hit(SECRET, "", 1),
        Hit("WOUND", SECRET, 1) }, { "Lightning Shield: 2 charges left", "Lightning Shield: 2 charges left",
        "Lightning Shield: 2 charges left", "Lightning Shield: 2 charges left", "Lightning Shield: 2 charges left",
        "Lightning Shield: 2 charges left" }, "absorbed, dodged, magic, hidden")
    H.eq(Hit("WOUND", "CRITICAL", 1), "Lightning Shield: 1 charge left", "a hit")
    local text = DebugReminders(env)
    H.eq(text:find("charges 1 (counted down by hits)", 1, true) ~= nil, true, text)
    H.eq(Hit("WOUND", "", 1), "No shield", "the last one")
    text = DebugReminders(env)
    H.eq(text:find("Shield: absent, used up by hits 0 s ago", 1, true) ~= nil, true, text)
    Cast(env, SHIELD)
    H.same(Lines(env), {}, "cast again")
    text = DebugReminders(env)
    H.eq(text:find("charges 3 (a full set from your cast)", 1, true) ~= nil, true, text)
    ns.SetOption("reminders.options.testHits", false)
    H.same({ Hit("WOUND", "", 1), Hit("WOUND", "", 1) }, { "", "" }, "his option off")
    ns.SetOption("reminders.options.testHits", true)
    H.eq(Hit("WOUND", "", 1), "Lightning Shield: 2 charges left", "and on again, in the fight")
    Fight(env, false)
    SetBuffs(env, { 1, SHIELD, env.clock + 590, 600, true, 1 })
    H.same(LinesNow(env), { "Lightning Shield: 1 charge left" }, "after the fight it is read")
    text = DebugReminders(env)
    H.eq(text:find("charges 1 (read from the buff)", 1, true) ~= nil, true, text)
    SetBuffs(env, { 2, SHIELD, env.clock + 600, 600, true })
    text = DebugReminders(env)
    H.eq(text:find("ends in 600 s, charges unknown", 1, true) ~= nil, true, text)
end)

H.test("a buff that lost a charge in a fight before the first look at it is no full set; one out of a fight is (FRV-1029)", function()
    local _, env = LoadShield()
    local function CastOn(count)
        env.clock = env.clock + 10
        Cast(env, SHIELD)
        env.clock = env.clock + 1
        SetBuffs(env, { env.clock, SHIELD, env.clock + 599, 600, true, count })
    end
    local function NextCast()
        env.clock = env.clock + 10
        Cast(env, SHIELD)
        return LinesNow(env)[1] or ""
    end
    Fight(env, true)
    env.clock = env.clock + 10
    Cast(env, SHIELD)
    env.clock = env.clock + 1
    Fight(env, false)
    SetBuffs(env, { 1, SHIELD, env.clock + 599, 600, true, 2 })
    H.same(LinesNow(env), { "Lightning Shield: 2 charges left" }, "read right after the fight")
    H.eq(NextCast(), "", "the next cast brings 3 all the same")
    CastOn(2)
    H.eq(NextCast(), "Lightning Shield: 2 charges left", "2 on a fresh one long after it: that is a full set")
end)

H.test("a short buff's line comes when a tenth of it is left, by the time alone (FRV-984)", function()
    local _, env = LoadShield()
    SetBuffs(env, { 1, SHIELD, env.clock + 180, 180, true, 3 })
    env.clock = env.clock + 161.9
    Tick(env)
    H.same(LinesNow(env), {}, "18.1 s left of 3 minutes")
    env.clock = env.clock + 0.1
    Tick(env)
    H.same(LinesNow(env), { "Refresh your Lightning Shield" }, "18 s")
end)

--------------------------------------------------------------------------------
-- A stance that should be on (FRV-985), items in the bags (FRV-976): with reminders of these tests alone
--------------------------------------------------------------------------------

local BATTLE, DEFENSIVE, BERSERKER = 2457, 71, 2458
NAMES[BATTLE], NAMES[DEFENSIVE], NAMES[BERSERKER] = "Battle Stance", "Defensive Stance", "Berserker Stance"

-- A Monk (a class without reminders of its own) who should fight in Defensive Stance; active: the stance that is on
local function LoadStances(active)
    local ns, env = LoadReminders(nil, function(env)
        env.known = { [BATTLE] = true, [DEFENSIVE] = true, [BERSERKER] = true }
        env.forms = { { active == BATTLE, BATTLE }, { active == DEFENSIVE, DEFENSIVE }, { active == BERSERKER, BERSERKER } }
        env.extraReminder = { key = "testStance", class = "MONK", name = "Tank stance", note = "", check = "form",
            spells = { { ids = { BATTLE } }, { ids = { DEFENSIVE } }, { ids = { BERSERKER } } },
            form = { right = { { ids = { DEFENSIVE } } }, delay = "testSeconds" },
            options = { { key = "testSeconds", kind = "number", name = "Seconds", note = "", default = 5, min = 1, max = 20 } },
            texts = { wrong = "Switch to {buff}" }, enabled = true }
    end, "MONK")
    return ns, env
end

-- The stance changes and the client says so; spellID nil: it hides which one is on
local function Stance(env, spellID)
    for _, form in ipairs(env.forms) do
        form[1] = spellID == nil and SECRET or form[2] == spellID
    end
    env.FireEvent("UPDATE_SHAPESHIFT_FORM")
    return Lines(env)
end

local TO_DEFENSIVE = "Switch to Defensive Stance"

H.test("a stance: a line some seconds after the right one went off, by the time alone; a dance stays quiet (FRV-985)", function()
    local _, env = LoadStances(DEFENSIVE)
    Fight(env, true)
    Pass(env, 20)
    H.same(LinesNow(env), {}, "in Defensive Stance")
    H.same(Stance(env, BATTLE), {}, "a dance")
    Pass(env, 4)
    H.same(Stance(env, DEFENSIVE), {}, "and back")
    Pass(env, 10)
    Stance(env, BERSERKER)
    Pass(env, 4.75)
    H.same(LinesNow(env), {}, "4.75 s")
    Pass(env, 0.25)
    local texts, frames = LinesNow(env)
    H.same(texts, { TO_DEFENSIVE }, "5 s")
    H.same({ frames[1].kind, frames[1].styled.icon.texture }, { "wrong", "icon" .. DEFENSIVE }, "orange, with its icon")
    H.same(Stance(env, DEFENSIVE), {}, "back in it")

    _, env = LoadStances(BATTLE)
    env.clock = env.clock + 30
    H.same(Lines(env), {}, "forgotten, out of a fight")
    Fight(env, true)
    H.same(LinesNow(env), { TO_DEFENSIVE }, "at the start of the fight")
end)

H.test("a stance the client hides: his casts tell it, a change without one makes it unknown (FRV-985)", function()
    local _, env = LoadStances(DEFENSIVE)
    Fight(env, true)
    Cast(env, BATTLE)
    H.same(Stance(env, nil), {}, "cast, hidden")
    Pass(env, 5)
    H.same(LinesNow(env), { TO_DEFENSIVE }, "5 s after the cast")
    local text = DebugReminders(env)
    H.eq(text:find("Tank stance: Battle Stance 2457 is on for 5 s, remembered from a cast 5 s ago; no right one for 5 s", 1, true)
        ~= nil, true, text)
    H.same(Stance(env, nil), {}, "a change without a cast")
    env.clock = env.clock + 3
    text = DebugReminders(env)
    H.eq(text:find("Tank stance: unknown which form is on for 3 s", 1, true) ~= nil, true, text)
    Stance(env, 0)
    text = DebugReminders(env)
    H.eq(text:find("Tank stance: no form is on for 0 s, the stance bar 0 s ago; no right one for 0 s", 1, true) ~= nil, true, text)
end)

local STONE, STONE_2, CREATE_STONE = 5512, 19004, 6201

-- A Monk (a class without reminders of its own) who prepares stones, with these fields of the reminder besides; the lines show also out of a fight
local function LoadStones(bags, more)
    return LoadReminders({ reminders = { conditions = { always = true } } }, function(env)
        env.bags, env.known[CREATE_STONE] = bags, true
        env.extraReminder = { key = "testStones", class = "MONK", name = "Stones", note = "", check = "items",
            reads = { "items" }, items = { STONE, STONE_2 }, spells = { { ids = { CREATE_STONE } } },
            texts = { missing = "You have no stone", expiring = "{count} stones left" }, enabled = true }
        for key, value in pairs(more or {}) do env.extraReminder[key] = value end
    end, "MONK")
end

-- The bags hold something else now, and the client says so
local function Bags(env, bags)
    env.bags = bags
    env.FireEvent("BAG_UPDATE_DELAYED")
    return Lines(env)
end

H.test("items: counted at login and when the bags change, one used up in a fight is missed after it (FRV-976)", function()
    local _, env = LoadStones(nil, { quietWhenUsed = true })
    H.same(Lines(env), { "You have no stone" }, "none, at login")
    H.same(Bags(env, { [STONE_2] = 1 }), {}, "one made")
    H.same(Bags(env, { [STONE] = SECRET }), {}, "a hidden count")
    Bags(env, { [STONE] = 1 })
    Fight(env, true)
    H.same(Bags(env, {}), {}, "used in the fight")
    local text = DebugReminders(env)
    H.eq(text:find("Stones, in your bags: 5512: 0, 19004: 0; before this fight 1", 1, true) ~= nil, true, text)
    Fight(env, false)
    H.same(Lines(env), { "You have no stone" }, "the fight is over")
    Fight(env, true)
    H.same(LinesNow(env), { "You have no stone" }, "the next one starts without any")
    H.same(Bags(env, { [STONE] = 1 }), {}, "made in the fight")

    _, env = LoadStones(nil, { quietWhenUsed = true })
    env.fighting = true
    env.FireEvent("PLAYER_ENTERING_WORLD")
    H.same(Lines(env), { "You have no stone" }, "a loading screen in a fight keeps what was read before it")
end)

H.test("items: few of them, by the option; read for a reminder that is on only, printed for all of the class (FRV-976)", function()
    local ns, env = LoadStones({ [STONE] = 2 }, { low = "testLow", options = { LOW } })
    H.same(Lines(env), { "2 stones left" }, "under 20")
    ns.SetOption("reminders.options.testLow", 2)
    H.same(Lines(env), {}, "not under 2")
    ns.SetOption("reminders.show.testStones", false)
    env.FlushTimers()
    local reads = env.countReads
    H.same(Bags(env, {}), {}, "off")
    H.eq(env.countReads, reads, "and not read")
    env.bags = { [STONE] = SECRET, [STONE_2] = 3 }
    local text = DebugReminders(env)
    H.eq(text:find("Stones, in your bags: 5512: secret, 19004: 3\n", 1, true) ~= nil, true, text)
    ns.SetOption("reminders.show.testStones", true)
    env.bags = {}
    H.same(Lines(env), { "You have no stone" }, "on again")
    text = DebugReminders(env)
    H.eq(text:find("Stones: asks for its line (missing)", 1, true) ~= nil, true, text)

    _, env = HunterOut(function(env) env.ammo = 640 end)
    Bags(env, {})
    H.eq(DebugReminders(env):find("in your bags", 1, true), nil, "a Hunter has no such reminder")
    H.eq(env.countReads, nil, "and nothing is counted for him")
end)

--------------------------------------------------------------------------------
-- Dynamic seal switching (FRV-843)
--------------------------------------------------------------------------------

-- A saved fight with a weapon: the chances of each seal and the damage of each chance
local function SealFight(weapon, righteousness, perRighteousness, command, perCommand)
    return { at = 10, dur = 5, weapon = weapon, group = false, swings = {}, released = {}, left = {}, casts = {},
        landed = { righteousness = righteousness, command = command }, sessionDur = 5,
        damage = { [6603] = 100, [RIGHTEOUSNESS] = righteousness * perRighteousness, [COMMAND] = command * perCommand } }
end

-- The chat's lines about a new choice since the last look, without the colors
local function Choices(env)
    local lines = {}
    for _, line in ipairs(env.printed) do
        line = line:gsub("|cFF%x%x%x%x%x%x", ""):gsub("|r", "")
        if line:find("Dynamic seal switching with this weapon", 1, true) then lines[#lines + 1] = line end
    end
    env.printed = {}
    return lines
end

-- The helper's debug line about the mode
local function ChoiceDebug(env)
    env.printed = {}
    env.C_Secrets.ShouldAurasBeSecret = nil
    env.SlashCmdList.FST("debug")
    local text = table.concat(env.printed, "\n"):gsub("|cFF%x%x%x%x%x%x", ""):gsub("|r", "")
    env.printed = {}
    return text:match("Seal switching: ([^\n]*)")
end

-- The seal the helper stacks, by the first text of a fight without a seal
local function Stacked(env)
    env.buffs, env.echo = {}, nil
    env.FireEvent("UNIT_AURA", "player")
    Fight(env, true)
    local text = Helper(env)
    Fight(env, false)
    return text and text:match("^Cast (.*)$")
end

local R_SEAL, C_SEAL = "Seal of Righteousness", "Seal of Command"

H.test("dynamic: both seals measured, the stronger is stacked to 3 and the chat says so once (FRV-843)", function()
    local log = { version = 1, fights = { SealFight(1, 30, 10, 30, 20) } }
    local ns, env = LoadMeter(log)
    H.same(Choices(env), { "[FST] Dynamic seal switching with this weapon: stack Seal of Command (20.0 damage per chance, "
        .. "30 chances), release with Seal of Righteousness (10.0 damage per chance, 30 chances)" }, "the chat")
    H.eq(ChoiceDebug(env), "dynamic, stacks Seal of Command, measured by the seal meter", "/fst debug")
    H.same({ Control(env, "Dynamic").checked, Control(env, "Dynamic").isOn }, { true, true }, "checked")
    for switchAt = 1, 3 do
        ns.SetOption("wrathHelper.switchAt", switchAt)
        H.eq(Control(env, "SwitchAt").isOn, false, "greyed")
        env.buffs, env.echo = {}, nil
        env.FireEvent("UNIT_AURA", "player")
        Fight(env, true)
        H.eq(Helper(env), "Cast Seal of Command", "the 2.9 weapon's table says Righteousness")
        CastSeal(env, COMMAND)
        for hit = 1, 2 do
            Swing(env, "WOUND")
            H.eq(Helper(env), "Keep hitting " .. hit .. "/3", "Switch seals at " .. switchAt)
        end
        Swing(env, "WOUND")
        H.eq(Helper(env), "Cast Seal of Righteousness", "enough")
        CastSeal(env, RIGHTEOUSNESS)
        H.eq(Helper(env), "Hit to release 3", "released with the other")
        Fight(env, false)
        env.FlushTimers()
    end
    H.same(Choices(env), {}, "said once")
    -- a /reload
    local _, again = LoadMeter(env.ForeverSpellTimersSealLog)
    H.eq(Stacked(again), C_SEAL, "still")
    H.same(Choices(again), {}, "and not said again")
end)

H.test("dynamic: stacks left with another seal up are released from 1, whatever With the wrong seal up says (FRV-843)", function()
    for wrongSeal = 1, 3 do
        for hits = 1, 2 do
            for _, seal in ipairs({ COMMAND, WISDOM }) do
                local ns, env = LoadRet("Speed 2.80")
                ns.SetOption("wrathHelper.wrongSeal", wrongSeal)
                H.eq(Control(env, "WrongSeal").isOn, false, "greyed")
                H.eq(ns.GetDB().wrathHelper.wrongSeal, wrongSeal, "kept")
                Fight(env, true)
                CastSeal(env, RIGHTEOUSNESS)
                for _ = 1, hits do Swing(env, "WOUND") end
                CastSeal(env, seal)
                H.eq(Helper(env), "Hit to release " .. hits, NAMES[seal] .. " with choice " .. wrongSeal)
            end
        end
    end
end)

H.test("unchecked: the weapon's speed and the two settings, whatever was measured; checked again at once (FRV-843)", function()
    local ns, env = LoadMeter({ version = 1, fights = { SealFight(1, 40, 10, 40, 20) } })
    ns.SetOption("wrathHelper.switchAt", 2)
    ns.SetOption("wrathHelper.wrongSeal", 3)
    Fight(env, true)
    H.eq(Helper(env), "Cast Seal of Command", "measured")
    Click(env, "Dynamic", false)
    H.eq(Now(env), "Cast Seal of Righteousness", "by the speed, in the same fight")
    H.same({ Control(env, "SwitchAt").isOn, Control(env, "WrongSeal").isOn }, { true, true }, "both count")
    CastSeal(env, RIGHTEOUSNESS)
    Swing(env, "WOUND")
    H.eq(Helper(env), "Keep hitting 1/2", "Switch seals at")
    CastSeal(env, WISDOM)
    H.eq(Helper(env), "Cast Seal of Righteousness", "With the wrong seal up")
    H.eq(ChoiceDebug(env), "fixed, stacks Seal of Righteousness, by the weapon's speed", "/fst debug")
    Click(env, "Dynamic", true)
    H.eq(Now(env), "Cast Seal of Command", "dynamic again, without a /reload")
    H.same(Choices(env), {}, "the same choice as before")
    Fight(env, false)
    ns.SetOption("unsealedWrath", false)
    H.eq(Control(env, "Dynamic").isOn, false, "greyed with the helper off")
end)

H.test("dynamic without the numbers: the table with 3 stacks, and /fst debug says why (FRV-843)", function()
    local BY_SPEED = "dynamic, stacks Seal of Righteousness, by the weapon's speed, "
    local FEW = BY_SPEED .. "the seal meter has not measured 30 chances of both seals with this weapon"
    for name, log in pairs({
        ["too few chances of Command"] = { version = 1, fights = { SealFight(1, 90, 10, 29, 90) } },
        ["too few of Righteousness"] = { version = 1, fights = { SealFight(1, 29, 10, 90, 90) } },
        ["an empty log"] = { version = 1, fights = {} },
        ["another weapon's fights"] = { version = 1, fights = { SealFight(2, 90, 10, 90, 90) } },
        ["no log"] = false
    }) do
        local ns, env = LoadMeter(log or nil)
        ns.SetOption("wrathHelper.switchAt", 1)
        H.eq(Stacked(env), R_SEAL, name)
        H.eq(ChoiceDebug(env), FEW, name)
        Fight(env, true)
        CastSeal(env, RIGHTEOUSNESS)
        Swing(env, "WOUND")
        H.eq(Helper(env), "Keep hitting 1/3", name .. ": 3 stacks")
        H.same(Choices(env), {}, name .. ": nothing to say")
    end
    local ns, env = LoadMeter({ version = 1, fights = { SealFight(1, 90, 10, 90, 90) } })
    ns.SetOption("wrathHelper.meter", false)
    H.eq(Stacked(env), R_SEAL, "Seal meter off")
    H.eq(ChoiceDebug(env), BY_SPEED .. "\"Seal meter\" is off", "Seal meter off")
    ns.SetOption("wrathHelper.meter", true)
    H.eq(Stacked(env), C_SEAL, "on again")
    env.known[COMMAND] = nil
    env.FireEvent("SPELLS_CHANGED")
    H.eq(Stacked(env), R_SEAL, "Seal of Command unlearned")
    H.eq(ChoiceDebug(env), BY_SPEED .. "you do not know both Seal of Righteousness and Seal of Command", "unlearned")
end)

H.test("dynamic: another main-hand weapon has its own numbers and its own choice (FRV-843)", function()
    local _, env = LoadMeter({ version = 1, fights = { SealFight(1, 30, 10, 30, 20), SealFight(2, 30, 20, 30, 10) } })
    local item = 1
    env.GetInventoryItemID = function(_, slot) return slot == 16 and item or nil end
    local function Equip(id, speed)
        item, env.weapon = id, "Speed " .. speed
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16)
    end
    H.eq(#Choices(env), 1, "the first weapon's choice")
    H.eq(Stacked(env), C_SEAL, "the first weapon")
    Equip(2, "3.60")
    H.eq(Stacked(env), R_SEAL, "a slow one, better with Righteousness")
    H.eq(#Choices(env), 1, "said")
    Equip(3, "3.60")
    H.eq(Stacked(env), C_SEAL, "one without numbers: its speed")
    Equip(1, "2.90")
    H.eq(Stacked(env), C_SEAL, "the first again")
    Equip(2, "2.90")
    H.eq(Stacked(env), R_SEAL, "and the second")
    H.same(Choices(env), {}, "both were said")
    H.same(env.ForeverSpellTimersSealLog.choices, { [1] = "command", [2] = "righteousness" }, "saved")
end)

H.test("dynamic: a fight's totals change the choice after it, only over a lead of 10% (FRV-843)", function()
    local _, env = LoadMeter({ version = 1, fights = { SealFight(1, 99, 10, 29, 10) } })
    -- one fight with a landed swing of Command that did this much; its totals are told late, as the client does
    local session = 0
    local function OneFight(damage)
        session = session + 1
        Fight(env, true)
        SendSeal(env, COMMAND)
        env.clock = env.clock + 6
        env.FireEvent("UNIT_AURA", "player", SECRET)
        Hit(env, 1)
        env.clock = env.clock + 1
        env.sessions[session] = { session, 10, { [6603] = 10, [COMMAND] = damage } }
        env.isLate = true
        Fight(env, false)
        env.FlushTimers()
        env.isLate = false
        env.FireEvent("DAMAGE_METER_CURRENT_SESSION_UPDATED")
        env.FlushTimers()
        return Stacked(env)
    end
    H.eq(OneFight(5), R_SEAL, "30 chances of both now, Righteousness leads")
    H.eq(#Choices(env), 1, "said")
    -- 31 chances of Command: 10.6 a chance against 10
    H.eq(OneFight(35), R_SEAL, "Command leads by less than 10%")
    H.same(Choices(env), {}, "nothing changed")
    H.eq(OneFight(35), C_SEAL, "by more")
    local said = Choices(env)
    H.eq(#said == 1 and said[1]:find("stack Seal of Command (11.4 damage per chance, 32 chances)", 1, true) ~= nil, true,
        "said: " .. tostring(said[1]))
    env.SlashCmdList.FST("seals reset")
    H.eq(Stacked(env), R_SEAL, "/fst seals reset: the weapon's speed")
    H.eq(env.ForeverSpellTimersSealLog.choices, nil, "no choice left")
end)

H.test("dynamic: group fights that push the measured ones out leave the choice as it is, also after a /reload (FRV-843)", function()
    local _, env = LoadMeter({ version = 1, fights = { SealFight(1, 30, 10, 30, 20) } })
    H.eq(#Choices(env), 1, "said")
    env.isGrouped = true
    for _ = 1, 205 do
        Fight(env, true)
        env.clock = env.clock + 5
        Fight(env, false)
    end
    env.FlushTimers()
    local log = env.ForeverSpellTimersSealLog
    H.same({ #log.fights, log.fights[1].group }, { 200, true }, "the measured fight has left the log")
    for name, client in pairs({ ["the same session"] = env, ["a /reload"] = select(2, LoadMeter(log)) }) do
        H.eq(Stacked(client), C_SEAL, name)
        H.eq(ChoiceDebug(client), "dynamic, stacks Seal of Command, measured by the seal meter", name)
        H.same(Choices(client), {}, name .. ": nothing to say")
    end
end)

H.test("dynamic: the log is read once for a weapon, again only when it changed (FRV-843)", function()
    local ns, env = LoadMeter({ version = 1, fights = { SealFight(1, 30, 10, 30, 20) } })
    local reads, SealAverages = 0, ns.SealAverages
    ns.SealAverages = function(...)
        reads = reads + 1
        return SealAverages(...)
    end
    -- how often something reads it
    local function Reads(change)
        reads = 0
        change()
        env.FlushTimers()
        return reads
    end
    local function Totals() env.FireEvent("DAMAGE_METER_CURRENT_SESSION_UPDATED") end
    H.eq(Reads(function()
        env.FireEvent("SPELLS_CHANGED")
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 16)
    end), 0, "the same weapon")
    Fight(env, true)
    H.eq(Reads(function()
        for _ = 1, 3 do Swing(env, "WOUND") end
    end), 0, "in a fight")
    env.sessions = { { 1, 10, { [6603] = 10 } } }
    H.eq(Reads(function() Fight(env, false) end), 1, "after it")
    H.eq(Reads(Totals), 0, "the same totals told again")
    env.sessions[1][3][6603] = 12
    H.eq(Reads(Totals), 1, "another total")
    env.sessions[1][3][COMMAND] = 5
    H.eq(Reads(Totals), 1, "another spell")
    env.sessions[1][2] = 40
    H.eq(Reads(Totals), 1, "the same totals of a session that is too long now")
end)

H.test("Enable dynamic seal switching on the page: its tooltip, what it greys and why, Reset to default (FRV-843)", function()
    local ns, env = LoadRet("Speed 2.80")
    local tip = Tip(env, "Dynamic")
    H.eq(tip[1], "Enable dynamic seal switching", "its name")
    H.eq(tip[2]:find("so \"Seal meter\" has to be checked", 1, true) ~= nil, true, "it needs the meter: " .. tip[2])
    H.eq(tip[3], "Default: on", "the default")
    H.eq(Tip(env, "SwitchAt")[4], "Not used while \"Enable dynamic seal switching\" is checked: it always collects 3 stacks.",
        "Switch seals at")
    H.eq(Tip(env, "WrongSeal")[4], "Not used while \"Enable dynamic seal switching\" is checked: with another seal up, your "
        .. "next hit releases from 1 stack on.", "With the wrong seal up")
    ns.SetOption("wrathHelper.switchAt", 1)
    Click(env, "Dynamic", false)
    H.eq(ns.GetDB().wrathHelper.dynamic, false, "saved")
    H.eq(Tip(env, "SwitchAt")[4], nil, "it counts")
    H.eq(Tip(env, "WrongSeal")[4], "Not used with \"Switch seals at\" on 1 stack: every landed hit is a release there.", "1 stack")
    ResetCard(env)
    H.eq(ns.GetDB().wrathHelper.dynamic and Control(env, "Dynamic").checked, true, "Reset to default")
end)

--------------------------------------------------------------------------------
-- The Priest (FRV-977, FRV-978)
--------------------------------------------------------------------------------

local WORD_SHIELD, EMBRACE, INFUSION, FADE = 17, 15286, 10060, 586
local FORTITUDE, PRAYER, INNER_FIRE, SPIRIT, SHADOWFORM = 1243, 21562, 588, 14752, 15473
for spellID, name in pairs({ [WORD_SHIELD] = "Power Word: Shield", [EMBRACE] = "Vampiric Embrace", [INFUSION] = "Power Infusion",
    [FADE] = "Fade", [FORTITUDE] = "Power Word: Fortitude", [PRAYER] = "Prayer of Fortitude", [INNER_FIRE] = "Inner Fire",
    [SPIRIT] = "Divine Spirit", [SHADOWFORM] = "Shadowform" }) do
    NAMES[spellID] = name
end

-- A Priest who knows these spells
local function LoadPriest(...)
    local known = { ... }
    return LoadReminders(nil, function(env)
        env.known = {}
        for _, spellID in ipairs(known) do env.known[spellID] = true end
    end, "PRIEST")
end

H.test("a Priest's bars: from his casts, the two that are off by default only once they are on (FRV-977)", function()
    local ns, env = LoadPriest(WORD_SHIELD, EMBRACE, INFUSION, FADE)
    CastAt(env, WORD_SHIELD, "Somebody")
    H.same(Bars(env), { "Weakened Soul 15.0" }, "a shield for somebody else")
    env.clock = env.clock + 5
    Cast(env, EMBRACE)
    Cast(env, INFUSION)
    Cast(env, FADE)
    H.same(Bars(env), { "Weakened Soul 10.0" }, "no bar for Vampiric Embrace, a debuff on the target (FRV-1352)")
    CastAt(env, WORD_SHIELD, "Tester")
    H.same(Bars(env), { "Weakened Soul 15.0" }, "the last shield counts")
    ns.SetOption("spells.priestPowerInfusion.enabled", true)
    ns.SetOption("spells.priestFade.enabled", true)
    Fight(env, true)
    env.clock = env.clock + 1
    Cast(env, FADE)
    Cast(env, INFUSION)
    H.same(Bars(env), { "Fade 10.0", "Weakened Soul 14.0", "Power Infusion 15.0" }, "all three, the one that ends first on top")
end)

H.test("settings saved with the Vampiric Embrace bar load, copy and import without it (FRV-1352)", function()
    local function Old()
        return { spells = { priestVampiricEmbrace = { enabled = true, color = { r = 1, g = 0, b = 0 }, opacity = 50 },
            priestFade = { enabled = true } } }
    end
    local saved = Old()
    saved.characters = { ["Other-Realm"] = Old() }
    local ns, env = Load("PRIEST", saved)
    H.eq(ns.GetDB().spells.priestFade.enabled, true, "the other bars keep their settings")
    Cast(env, EMBRACE)
    Cast(env, FADE)
    H.same(Bars(env), { "Fade 10.0" }, "no bar for it")
    env.printed = {}
    env.SlashCmdList.FST("debug")
    H.eq(table.concat(env.printed, "\n"):find("Vampiric", 1, true), nil, "/fst debug")
    env.SlashCmdList.FST("test")
    H.eq(table.concat(Bars(env), "\n"):find("Vampiric", 1, true), nil, "/fst test")
    local result = ns.settings:Compare({ ["spells.priestVampiricEmbrace.enabled"] = false, ["spells.priestFade.enabled"] = false }, "*")
    H.eq(#result.changes, 1, "an import changes only what is still there")
    H.same(result.skipped, { "spells.priestVampiricEmbrace.enabled (not a setting of this version)" }, "and names what it leaves out")
end)

H.test("a Priest's reminders in a fight: missing, cast there, a spell not learned (FRV-977)", function()
    local ns, env = LoadPriest(FORTITUDE, INNER_FIRE)
    Fight(env, true)
    local NO_FORTITUDE, NO_FIRE = "You don't have an active Power Word: Fortitude", "You don't have an active Inner Fire"
    H.same(Lines(env), { NO_FORTITUDE, NO_FIRE }, "Divine Spirit and Shadowform are not learned")
    CastAt(env, FORTITUDE, "Somebody")
    H.same(Lines(env), { NO_FORTITUDE, NO_FIRE }, "for somebody else")
    CastAt(env, FORTITUDE, "Tester")
    CastAt(env, INNER_FIRE, "")
    H.same(Lines(env), {}, "cast in the fight")
    for _ = 1, 16 do env.FireEvent("UNIT_COMBAT", "player", "WOUND", "", SECRET, 1) end
    H.same(LinesNow(env), { "Refresh your Inner Fire (4 charges left)" }, "16 hits")
    ns.SetOption("reminders.options.priestInnerFireCharges", 3)
    H.same(Lines(env), {}, "his own number")
    for _ = 1, 4 do env.FireEvent("UNIT_COMBAT", "player", "WOUND", "", SECRET, 1) end
    H.same(LinesNow(env), { NO_FIRE }, "used up")
    env.printed = {}
    H.eq(DebugReminders(env):find("Inner Fire: absent, used up by hits", 1, true) ~= nil, true, "/fst debug reminders")
end)

-- In a function of their own: a file's top level holds 200 locals at most
local function TestFeedback()
    local FEEDBACK, FEEDBACK_2 = 13896, 19271
    NAMES[FEEDBACK], NAMES[FEEDBACK_2] = "Feedback", "Feedback"

    -- A Human Priest in a fight with Feedback; env.units: [unit] = { maxMana, power, isFriend, isDead, isIdle } of those around him
    local function LoadFeedback(...)
        local ns, env = LoadPriest(FEEDBACK, ...)
        env.units, env.mana, env.costs = {}, 100, { [FEEDBACK] = 55, [FEEDBACK_2] = 95 }
        local function Of(unit, field) return env.units[unit] and env.units[unit][field] end
        env.UnitExists = function(unit) return env.units[unit] ~= nil end
        env.UnitCanAttack = function(_, unit) return not Of(unit, "isFriend") end
        env.UnitIsDead = function(unit) return Of(unit, "isDead") or false end
        env.UnitAffectingCombat = function(unit) return not Of(unit, "isIdle") end
        env.UnitPowerMax = function(unit, kind)
            H.eq(kind, 0, "mana")
            return Of(unit, "maxMana")
        end
        env.UnitPowerType = function(unit) return Of(unit, "power") end
        Fight(env, true)
        env.FlushTimers()
        return ns, env
    end

    local function SpellHit(env, action, flagText, school)
        env.FireEvent("UNIT_COMBAT", "player", action or "WOUND", flagText or "", SECRET, school or 16)
        return LinesNow(env)[1] or ""
    end

    -- The client tells of a cooldown: nil none, true the global one, false the spell's own
    local function Cooldown(env, isGlobal)
        env.cooldown = isGlobal ~= nil and { isGlobal } or nil
        env.FireEvent("SPELL_UPDATE_COOLDOWN")
    end

    H.test("Cast Feedback: a spell that hits brings it for 5 s, each one anew; the cast and death end it (FRV-1353)", function()
        local ns, env = LoadFeedback()
        H.same(Lines(env), {}, "no hit yet, the missing buff is no reason")
        H.eq(SpellHit(env), "Cast Feedback", "a Frostbolt")
        Pass(env, 4)
        H.eq(SpellHit(env, "WOUND", "ABSORB"), "Cast Feedback", "a second one, absorbed by his shield")
        Pass(env, 4)
        H.same(LinesNow(env), { "Cast Feedback" }, "8 s after the first")
        Pass(env, 1)
        H.same(LinesNow(env), {}, "5 s after the last")
        for _, hit in ipairs({ { "WOUND", "", 1 }, { "WOUND", "RESIST", 16 }, { "RESIST", "", 16 }, { "WOUND", "", SECRET },
            { SECRET, "", 16 }, { "WOUND", SECRET, 16 } }) do
            H.eq(SpellHit(env, hit[1], hit[2], hit[3]), "", "melee, resisted, hidden")
        end
        H.eq(SpellHit(env, "ABSORB"), "Cast Feedback", "absorbed, the other way the client can tell it")
        Cast(env, FEEDBACK)
        H.same(LinesNow(env), {}, "cast: gone at once")
        H.eq(SpellHit(env), "", "hit again before the client tells the cooldown")
        Cooldown(env, false)
        Pass(env, 20)
        H.eq(SpellHit(env), "", "the buff is over, the cooldown runs")
        Cooldown(env)
        H.same(Lines(env), { "Cast Feedback" }, "the cooldown ends inside the 5 s")
        env.FireEvent("PLAYER_DEAD")
        H.same(Lines(env), {}, "dead")
        ns.SetOption("reminders.options.priestFeedbackSeconds", 10)
        SpellHit(env)
        Pass(env, 9)
        H.same(LinesNow(env), { "Cast Feedback" }, "his own 10 s")
        Fight(env, false)
        H.same(Lines(env), {}, "the reminders' conditions")
    end)

    H.test("Cast Feedback: the global cooldown by its event alone, too little mana, no answer of the client (FRV-1353)", function()
        local _, env = LoadFeedback(FEEDBACK_2)
        Cooldown(env, true)
        H.eq(SpellHit(env), "Cast Feedback", "only the global cooldown")
        env.cooldown = { false }
        H.same(Lines(env), { "Cast Feedback" }, "what it says of it outside its event does not count")
        Cooldown(env)
        env.mana = 94
        Pass(env, 1)
        H.same(LinesNow(env), {}, "enough for rank 1, not for rank 2")
        env.mana = 95
        Pass(env, 1)
        H.same(LinesNow(env), { "Cast Feedback" }, "enough again")
        env.cooldown = "refused"
        H.eq(SpellHit(env), "", "no answer about the cooldown")
        env.cooldown, env.usable = nil, "secret"
        H.eq(SpellHit(env), "", "none about the mana")
    end)

    H.test("Cast Feedback: no line while every enemy around has no mana (FRV-1353)", function()
        local _, env = LoadFeedback()
        local WARRIOR, ELEMENTAL, MAGE = { maxMana = 0, power = 1 }, { maxMana = 0, power = 0 }, { maxMana = 500, power = 0 }
        for index, case in ipairs({
            { { target = ELEMENTAL }, false }, { { target = MAGE }, true },
            { { target = WARRIOR, nameplate7 = MAGE }, true },
            { { target = WARRIOR, nameplate7 = { maxMana = 500, isIdle = true } }, false },
            { { target = WARRIOR, nameplate7 = { maxMana = 500, isFriend = true } }, false },
            { { target = WARRIOR, nameplate7 = { maxMana = 500, isDead = true } }, false },
            { { target = { maxMana = 500, isFriend = true }, targettarget = WARRIOR }, false },
            { { target = { maxMana = 500, isFriend = true }, targettarget = MAGE }, true },
            { { target = { maxMana = SECRET, power = 1 } }, false }, { { target = { maxMana = SECRET, power = 0 } }, true },
            { { target = { maxMana = SECRET, power = SECRET } }, true }, { { target = WARRIOR, nameplate1 = {} }, true }
        }) do
            env.units = case[1]
            H.eq(SpellHit(env), case[2] and "Cast Feedback" or "", "case " .. index)
            Pass(env, 6)
        end
        env.units = { target = WARRIOR }
        SpellHit(env)
        local text = DebugReminders(env)
        for _, part in ipairs({ "Last hit on you: WOUND, flag '', school 16, 0.0 s ago: a spell, but no enemy has mana",
            "Enemies who can have cast it: target: mana false", "Your answer to a spell: Feedback 13896: active false, global false, ready true" }) do
            H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
        end
    end)

    H.test("Feedback: nothing is listened to without it, and Inner Fire still counts its own hits beside it (FRV-1353)", function()
        local ns, env = LoadFeedback(INNER_FIRE)
        CastAt(env, INNER_FIRE, "")
        for _ = 1, 15 do SpellHit(env, "WOUND", "", 1) end
        SpellHit(env)
        SpellHit(env, "WOUND", "ABSORB", 1)
        H.same(LinesNow(env), { "Cast Feedback" }, "15 melee hits: 5 charges left, a spell and an absorbed hit take none")
        ns.SetOption("reminders.show.priestFeedback", false)
        H.same(Lines(env), {}, "off")
        env.UnitPowerMax = function() error("nobody asks for an enemy's mana") end
        env.units = { target = {} }
        H.eq(SpellHit(env), "", "and not followed any more")
        H.eq(SpellHit(env, "WOUND", "", 1), "Refresh your Inner Fire (4 charges left)", "the 16th melee hit")
        local _, other = LoadPriest(INNER_FIRE)
        Fight(other, true)
        CastAt(other, INNER_FIRE, "")
        H.eq(SpellHit(other), "", "a Priest who has not learned it")
    end)
end
TestFeedback()

H.test("a Priest's Shadowform by the stance bar: a heal and back is quiet, staying out is not (FRV-977)", function()
    local _, env = LoadReminders(nil, function(env)
        env.known, env.forms = { [SHADOWFORM] = true }, { { true, SHADOWFORM } }
    end, "PRIEST")
    env.target = {}
    Fight(env, true)
    env.FireEvent("PLAYER_TARGET_CHANGED")
    Pass(env, 5)
    H.same(LinesNow(env), {}, "in it")
    Stance(env, 0)
    Pass(env, 7)
    H.same(LinesNow(env), {}, "out for 7 s")
    H.same(Stance(env, SHADOWFORM), {}, "back in it")
    Stance(env, 0)
    Pass(env, 8)
    H.same(LinesNow(env), { "You don't have an active Shadowform" }, "8 s")
    env.target = nil
    env.FireEvent("PLAYER_TARGET_CHANGED")
    H.same(Lines(env), {}, "no enemy targeted")
end)

H.test("the Priest's tab: his bars, reminders and options, what is off by default, his samples (FRV-977, FRV-978)", function()
    local ns, env, texts = LoadPriest(FORTITUDE)
    H.eq(Control(env, "priestWeakenedSoul").checked, true, "Weakened Soul is on")
    H.eq(Control(env, "priestVampiricEmbrace"), nil, "no card for Vampiric Embrace (FRV-1352)")
    for _, key in ipairs({ "priestPowerInfusion", "priestFade", "ReminderpriestShadowProtection", "ReminderpriestShadowguard",
        "ReminderpriestTouchOfWeakness" }) do
        H.eq(Control(env, key).checked, false, key .. " is off")
    end
    H.eq(texts["Your character has not learned Power Word: Shield yet."], true, "what Weakened Soul needs")
    H.same({ ns.GetDB().reminders.options.priestInnerFireCharges, ns.GetDB().reminders.options.priestShadowformDelay }, { 5, 8 },
        "the options")
    H.eq(Control(env, "ReminderpriestFeedback").checked, true, "Feedback is on (FRV-1353)")
    H.eq(texts["Your character has not learned Feedback yet."], true, "and says that it is not learned")
    Click(env, "ReminderpriestInnerFire", false)
    H.eq(Tip(env, "ReminderOptionpriestInnerFireChargesInput")[4], "Needs \"Inner Fire\".", "greyed with its reminder")
    env.SlashCmdList.FST("test")
    H.same(LinesNow(env), { "You don't have an active Power Word: Fortitude", "Refresh your Inner Fire before it expires" },
        "/fst test: nothing about another class")
end)

--------------------------------------------------------------------------------
-- The Mage (FRV-979, FRV-980)
--------------------------------------------------------------------------------

local INTELLECT, FROST_ARMOR, MAGE_ARMOR, ICE_BARRIER, ARCANE_POWER, ICE_BLOCK = 1459, 168, 6117, 11426, 12042, 11958
local CONJURE_CITRINE, CONJURE_RUBY, CITRINE, RUBY = 10053, 10054, 8007, 8008
NAMES[INTELLECT], NAMES[FROST_ARMOR], NAMES[MAGE_ARMOR], NAMES[ICE_BARRIER] = "Arcane Intellect", "Frost Armor", "Mage Armor",
    "Ice Barrier"
NAMES[ARCANE_POWER], NAMES[ICE_BLOCK] = "Arcane Power", "Ice Block"
local NO_INTELLECT, NO_BARRIER = "You don't have an active Arcane Intellect", "You don't have an active Ice Barrier"
local UNLEARNED_GEM = "Your character has not learned a Conjure Mana spell yet."

-- A Mage who knows these spells
local function LoadMage(prepare, ...)
    local known = { ... }
    return LoadReminders(nil, function(env)
        env.known = {}
        for _, spellID in ipairs(known) do env.known[spellID] = true end
        if prepare then prepare(env) end
    end, "MAGE")
end

H.test("a Mage's bars: Ice Barrier from the buff and the cast, the two that are off by default once they are on (FRV-979)", function()
    local ns, env = LoadMage(nil, ICE_BARRIER, ARCANE_POWER, ICE_BLOCK)
    env.buffs = { { 1, ICE_BARRIER, env.clock + 45, 60 } }
    env.FireEvent("UNIT_AURA", "player")
    H.same(Bars(env), { "Ice Barrier 45.0" }, "read from the buff")
    env.buffs = {}
    env.FireEvent("UNIT_AURA", "player")
    H.same(Bars(env), {}, "out of a fight the end is seen")
    Fight(env, true)
    for _, spellID in ipairs({ ICE_BARRIER, ARCANE_POWER, ICE_BLOCK }) do Cast(env, spellID) end
    H.same(Bars(env), { "Ice Barrier 60.0" }, "cast in a fight")
    ns.SetOption("spells.mageArcanePower.enabled", true)
    ns.SetOption("spells.mageIceBlock.enabled", true)
    for _, spellID in ipairs({ ARCANE_POWER, ICE_BLOCK }) do Cast(env, spellID) end
    H.same(Bars(env), { "Ice Block 10.0", "Arcane Power 15.0", "Ice Barrier 60.0" }, "all three")
end)

H.test("/fst test for a Mage whose Ice Barrier runs without its bar; a real bar still refuses it (FRV-1108)", function()
    local ns, env = LoadMage(nil, ICE_BARRIER, ARCANE_POWER)
    ns.SetOption("spells.mageIceBarrier.enabled", false)
    ns.SetOption("spells.mageArcanePower.enabled", true)
    -- What /fst test prints
    local function Test()
        env.printed = {}
        env.SlashCmdList.FST("test")
        return table.concat(env.printed, "\n")
    end
    env.buffs = { { 1, ICE_BARRIER, env.clock + 50, 60 } }
    env.FireEvent("UNIT_AURA", "player")
    H.same(Bars(env), {}, "Ice Barrier runs and shows no bar")
    local text = Test()
    H.eq(text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):find("Test bars shown: 1", 1, true) ~= nil, true, "one test bar: " .. text)
    H.same(Bars(env), { "Arcane Power 15.0" }, "the test bar")
    Cast(env, ICE_BARRIER)
    H.same(Bars(env), { "Arcane Power 15.0" }, "a cast without a bar leaves it")
    Cast(env, ARCANE_POWER)
    text = Test()
    H.eq(text:find("Real bars are running right now", 1, true) ~= nil, true, "a real bar: " .. text)
end)

H.test("a Mage's reminders in a fight: Ice Barrier with an enemy, also without its bar; the armor wanted (FRV-979)", function()
    local ns, env = LoadMage(nil, INTELLECT, FROST_ARMOR, MAGE_ARMOR, ICE_BARRIER)
    ns.SetOption("spells.mageIceBarrier.enabled", false)
    Lines(env)
    Fight(env, true)
    H.same(Lines(env), { NO_INTELLECT, "You don't have an active Armor" }, "without an enemy no Ice Barrier is missed")
    env.target = {}
    env.FireEvent("PLAYER_TARGET_CHANGED")
    Pass(env, 2)
    H.same(LinesNow(env), { NO_INTELLECT, "You don't have an active Armor", NO_BARRIER }, "with one")
    CastAt(env, INTELLECT, "Tester")
    Cast(env, FROST_ARMOR)
    Cast(env, ICE_BARRIER)
    H.same(Lines(env), {}, "cast in the fight")
    H.eq(#Bars(env), 0, "its bar is off")
    local text = DebugReminders(env)
    H.eq(text:find("Ice Barrier: present, the tracking of its bar, ends in ", 1, true) ~= nil, true, text)
    ns.SetOption("reminders.options.mageArmor", "mage")
    Fight(env, false)
    env.buffs = { { 1, FROST_ARMOR, env.clock + 1800, 1800 }, { 2, INTELLECT, env.clock + 3600, 3600 } }
    env.FireEvent("UNIT_AURA", "player")
    env.instance = "party"
    env.FireEvent("PLAYER_ENTERING_WORLD")
    H.same(Lines(env), { "You don't have an active Mage Armor" }, "Mage Armor is wanted, Frost Armor is on")
    env.known[MAGE_ARMOR] = nil
    env.FireEvent("SPELLS_CHANGED")
    H.same(Lines(env), {}, "not learned")
    text = DebugReminders(env)
    H.eq(text:find("Armor: off, you have not learned the one you want", 1, true) ~= nil, true, text)
end)

H.test("a Mage's gem: the best one by its name once the client has it, used in a fight, a spell denied for a moment (FRV-980)", function()
    local ns, env = LoadMage(function(env) env.bags, env.instance = { [CITRINE] = 1 }, "party" end, CONJURE_CITRINE, CONJURE_RUBY)
    H.same(Lines(env), { "You have no mana gem" }, "a Citrine and no Ruby, whose name is not loaded")
    H.same(env.loads, { RUBY }, "asked for once")
    H.eq(select(2, LinesNow(env))[1].styled.icon.texture, ns.GetSpellIcon(CONJURE_RUBY), "the icon of its spell")
    env.itemNames = { [RUBY] = SECRET }
    env.FireEvent("ITEM_DATA_LOAD_RESULT", RUBY, true)
    H.same(Lines(env), { "You have no mana gem" }, "a hidden name")
    env.itemNames = { [RUBY] = "Manarubin" }
    env.FireEvent("ITEM_DATA_LOAD_RESULT", 1234, true)
    env.FireEvent("ITEM_DATA_LOAD_RESULT", SECRET, true)
    H.same(Lines(env), { "You have no mana gem" }, "another item")
    env.FireEvent("ITEM_DATA_LOAD_RESULT", RUBY, true)
    H.same(Lines(env), { "You have no Manarubin" }, "loaded: in the client's language")
    H.same(env.loads, { RUBY }, "still asked for once")
    H.same(Bags(env, { [RUBY] = 1 }), {}, "conjured")
    Fight(env, true)
    H.same(Bags(env, {}), {}, "used in a fight")
    local text = DebugReminders(env)
    H.eq(text:find("5514: 0; only 8008 counts; before this fight 1", 1, true) ~= nil, true, text)
    Fight(env, false)
    H.same(Lines(env), { "You have no Manarubin" }, "after it")

    Bags(env, { [RUBY] = 1 })
    env.known[CONJURE_RUBY] = nil
    env.FireEvent("SPELLS_CHANGED")
    env.known[CONJURE_RUBY] = true
    H.same(Lines(env), {}, "the Ruby's spell denied for a moment: asked for again")
end)

H.test("a Mage's gem: a denied spell counts until the second look, a loss that look confirms does not (FRV-1046)", function()
    local NO_CITRINE = { "You have no Manacitrin" }
    local ns, env = LoadMage(function(env)
        env.bags, env.instance = { [RUBY] = 1 }, "party"
        env.itemNames = { [RUBY] = "Manarubin", [CITRINE] = "Manacitrin" }
    end, CONJURE_CITRINE, CONJURE_RUBY)
    H.same(Lines(env), {}, "a Ruby and no Citrine")
    -- the second looks wait here until the test runs them
    local looks = {}
    env.C_Timer.After = function(seconds, callback)
        if seconds == ns.SPELLS_AGAIN then looks[#looks + 1] = callback end
    end
    local function Know(isKnown)
        env.known[CONJURE_RUBY] = isKnown or nil
        env.FireEvent("SPELLS_CHANGED")
        return LinesNow(env)
    end
    local function Look()
        table.remove(looks, 1)()
        return LinesNow(env)
    end

    H.same(Know(false), {}, "denied: the Ruby still counts")
    local text = DebugReminders(env)
    H.eq(text:find("only 8008 counts", 1, true) ~= nil, true, text)
    H.same(Know(false), {}, "denied by a second event too")
    ns.RefreshReminders()
    H.same(LinesNow(env), {}, "nor does a changed setting confirm it")
    H.eq(#looks, 1, "one second look")
    env.known[CONJURE_RUBY] = true
    H.same(Look(), {}, "known again at the second look")

    Know(false)
    Know(true)
    H.same(Know(false), {}, "denied again before the second look")
    H.same(Look(), {}, "which was for the loss before")
    H.same(Look(), NO_CITRINE, "really lost: the Citrine counts")
    H.eq(#looks, 0, "and nothing is asked again")
    H.same(Know(true), {}, "learned again")

    env.known[CONJURE_CITRINE] = nil
    env.FireEvent("SPELLS_CHANGED")
    env.known[CONJURE_CITRINE], env.known[CONJURE_RUBY] = true, nil
    H.same(Look(), {}, "lost only in the second look of another spell")
    H.same(Look(), NO_CITRINE, "it has one of its own")
end)

H.test("the Mage's tab: bars, reminders, Armor I want, the gem without a spell for it, the samples (FRV-979, FRV-980)", function()
    local ns, env = LoadMage(nil, INTELLECT)
    H.eq(Control(env, "mageIceBarrier").checked, true, "Ice Barrier's bar")
    for _, key in ipairs({ "mageArcanePower", "mageIceBlock" }) do H.eq(Control(env, key).checked, false, key .. " is off") end
    for _, key in ipairs({ "mageArcaneIntellect", "mageArmor", "mageIceBarrier", "mageManaGem" }) do
        H.eq(Control(env, "Reminder" .. key).checked, true, key .. " is on")
    end
    H.eq(ns.GetDB().reminders.options.mageArmor, "any", "Armor I want")
    H.eq(Control(env, "ReminderOptionmageArmor") ~= nil, true, "its row")
    H.eq(Control(env, "RemindermageManaGem").isOn, true, "not greyed")
    H.eq(Tip(env, "RemindermageManaGem")[4], UNLEARNED_GEM, "what it needs")
    env.known[759] = true
    H.eq(Tip(env, "RemindermageManaGem")[4], nil, "with Conjure Mana Agate")
    env.SlashCmdList.FST("test")
    H.same(LinesNow(env), { NO_INTELLECT, "Refresh your Ice Armor before it expires" }, "/fst test: nothing about another class")

    env = select(2, Load("PALADIN"))
    H.eq(Tip(env, "RemindermageManaGem")[4], nil, "on another class nobody knows")
end)

H.test("a reminder says when the character has not learned its spell yet, and its checkbox stays active (FRV-1044)", function()
    -- the reminders' lines on the page of a character of this class who knows no spell at all
    local function LoadUnlearned(class)
        return LoadReminders(nil, function(env) env.known = {} end, class)
    end
    local function None() return false end
    for _, class in ipairs({ "PALADIN", "HUNTER", "PRIEST", "MAGE", "WARLOCK", "ROGUE", "SHAMAN", "WARRIOR", "DRUID" }) do
        local ns, env, texts = LoadUnlearned(class)
        for _, entry in ipairs(ns.RemindersOfClass(class)) do
            local name = "Reminder" .. entry.key
            local line, whyUnused = ns.DescribeUnlearnedReminder(entry, None), ns.WhyReminderUnused(entry, ns.GetDB().reminders.options)
            H.eq(line == nil or texts[line], true, entry.key .. ": beside its checkbox")
            H.eq(Control(env, name).isOn, whyUnused == nil, entry.key .. ": greyed by its options only")
            H.eq(Tip(env, name)[4], whyUnused or line, entry.key .. ": in its tooltip")
        end
    end

    local ns, env, texts = LoadUnlearned("PALADIN")
    local BLESSING, INTELLECT_LINE = "Your character has not learned a Blessing yet.", "Your character has not learned Arcane Intellect yet."
    H.same({ texts[BLESSING], texts[INTELLECT_LINE] }, { true }, "nothing about another class")
    Click(env, "ReminderpaladinBlessing", false)
    H.eq(ns.GetDB().reminders.show.paladinBlessing, false, "it can be set before the spell is learned")
    env.known[MIGHT] = true
    H.eq(Tip(env, "ReminderpaladinBlessing")[4], nil, "one of its spells is enough")
end)

--------------------------------------------------------------------------------
-- The Warlock (FRV-981, FRV-982)
--------------------------------------------------------------------------------

local BANISH_2, SUBJUGATE, DEMON_ARMOR, SUMMON_IMP, SUMMON_VOIDWALKER, SOUL_LINK, SOUL_LINK_BUFF = 18647, 1098, 706, 688, 697, 19028,
    25228
local SACRIFICE, SACRIFICE_BUFF, PACT = 18788, 18789, 425464
local CREATE_HEALTHSTONE, DRAIN_SOUL, CREATE_SOULSTONE, USE_SOULSTONE, CREATE_SPELLSTONE = 6201, 1120, 693, 20707, 2362
local HEALTHSTONE, SHARD, SOULSTONE, SPELLSTONE_ENCHANT = 5512, 6265, 5232, 8059
NAMES[710], NAMES[BANISH_2], NAMES[SUBJUGATE], NAMES[DEMON_ARMOR] = "Banish", "Banish", "Subjugate Demon", "Demon Armor"
NAMES[SUMMON_IMP], NAMES[SUMMON_VOIDWALKER], NAMES[SOUL_LINK], NAMES[SOUL_LINK_BUFF] = "Summon Imp", "Summon Voidwalker", "Soul Link",
    "Soul Link"
NAMES[SACRIFICE], NAMES[SACRIFICE_BUFF], NAMES[PACT], NAMES[1237152] = "Demonic Sacrifice", "Burning Shadow", "Demonic Pact",
    "Spellstone"
local NO_DEMON, NO_LINK, NO_SACRIFICE = "You don't have an active Demon", "You don't have an active Soul Link",
    "You don't have an active Demonic Sacrifice"
local IMP_GUID, VOIDWALKER_GUID = "Pet-0-4469-0-71-416-0100000001", "Pet-0-4469-0-71-1860-0200000001"

-- A Warlock who knows these spells, in a dungeon, so that his lines show outside a fight too
local function LoadWarlock(prepare, ...)
    local known = { ... }
    local ns, env = LoadReminders(nil, function(env)
        env.known, env.instance = {}, "party"
        for _, spellID in ipairs(known) do env.known[spellID] = true end
        if prepare then prepare(env) end
    end, "WARLOCK")
    Lines(env)
    return ns, env
end

-- The pet is another one now, nil for none, and the client says so
local function SetPet(env, pet)
    env.pet = pet
    return Tell(env, "UNIT_PET", "player")
end

H.test("a Warlock's bars: Banish by its rank, Subjugate Demon (FRV-981)", function()
    local _, env = LoadWarlock()
    Cast(env, BANISH_2)
    Cast(env, SUBJUGATE)
    H.same(Bars(env), { "Banish 30.0", "Subjugate Demon 300.0" }, "from the casts")
    env.printed = {}
    env.SlashCmdList.FST("debug")
    H.eq(table.concat(env.printed, "\n"):find("Banish (cast, 20 or 30 s, max 1, 2 spell IDs)", 1, true) ~= nil, true, "/fst debug")
end)

H.test("a Warlock's demon: it dies in a fight, another one comes, mounted, given up (FRV-981)", function()
    local _, env = LoadWarlock(function(env) env.pet = { guid = IMP_GUID } end, SUMMON_IMP, SUMMON_VOIDWALKER, SACRIFICE)
    H.same(LinesNow(env), {}, "out")
    Fight(env, true)
    env.pet.isDead = true
    H.same(Tell(env, "UNIT_HEALTH", "pet"), { NO_DEMON }, "it died")
    H.same(SetPet(env, nil), { NO_DEMON }, "its body is gone")
    Cast(env, SUMMON_VOIDWALKER)
    H.same(SetPet(env, { guid = SECRET }), {}, "summoned")
    Cast(env, SACRIFICE)
    H.same(SetPet(env, nil), {}, "given up for its buff")
    H.same(Tell(env, "PLAYER_DEAD"), { NO_DEMON }, "his death ended it")
    Fight(env, false)
    env.isMounted = true
    H.same(Tell(env, "PLAYER_MOUNT_DISPLAY_CHANGED"), {}, "mounted")
    env.isMounted = false
    H.same(Tell(env, "PLAYER_MOUNT_DISPLAY_CHANGED"), { NO_DEMON }, "off the mount")
end)

H.test("a Warlock's Demon I want, Soul Link and Passive, with what the client hides in a fight (FRV-981)", function()
    local ns, env = LoadWarlock(function(env)
        env.pet = { guid = IMP_GUID }
        env.buffs = { { 1, SOUL_LINK_BUFF, 0, 0 } }
    end, SUMMON_IMP, SUMMON_VOIDWALKER, SOUL_LINK)
    env.FireEvent("UNIT_AURA", "player")
    H.same(Tell(env, "UNIT_PET", "player"), {}, "an Imp with Soul Link")
    ns.SetOption("reminders.options.warlockDemon", "voidwalker")
    H.same(Tell(env, "UNIT_PET", "player"), { "Summon your Voidwalker" }, "the Imp is not the one he wants")
    Fight(env, true)
    env.pet = { guid = SECRET, isPassive = true }
    H.same(Tell(env, "PET_BAR_UPDATE"), { "Summon your Voidwalker" }, "still the Imp")
    Pass(env, 1)
    H.same(LinesNow(env), { "Summon your Voidwalker", "Your demon is on Passive" }, "3 s into the fight")
    Cast(env, SUMMON_VOIDWALKER)
    H.same(SetPet(env, { guid = SECRET }), { NO_LINK }, "the Voidwalker: Soul Link went with the Imp")
    Cast(env, SOUL_LINK)
    H.same(Lines(env), {}, "cast")
    Fight(env, false)
    env.pet = { guid = VOIDWALKER_GUID }
    env.buffs = { { 2, SOUL_LINK_BUFF, 0, 0 } }
    env.FireEvent("UNIT_AURA", "player")
    H.same(Tell(env, "UNIT_PET", "player"), {}, "after it the client shows the same")
    -- the pet and its buff can come back at once, before the pet's event
    env.pet.guid = IMP_GUID
    ns.SetOption("reminders.options.warlockDemon", "any")
    H.same(Tell(env, "UNIT_PET", "player"), {}, "another one, with the buff the client still shows")
    env.buffs = {}
    env.FireEvent("UNIT_AURA", "player")
    env.FlushTimers()
    Pass(env, 2)
    H.same(LinesNow(env), { NO_LINK }, "off")
    env.pet = { guid = SECRET, exists = SECRET }
    H.same(Tell(env, "UNIT_PET", "player"), {}, "a hidden pet")
end)

H.test("a Warlock's Demonic Sacrifice: Demonic Pact as a known spell or from the talent trees (FRV-981)", function()
    for name, Learn in pairs({ spell = function(env) env.known[PACT] = true end,
        trees = function(env) env.talents, env.traits = { { 0, 31, 0 } }, { { PACT, 1 } } end }) do
        local _, env = LoadWarlock(function(env)
            env.pet = { guid = IMP_GUID }
            Learn(env)
        end, SACRIFICE)
        H.same(LinesNow(env), { NO_SACRIFICE }, name .. ": none")
        env.buffs = { { 1, SACRIFICE_BUFF, env.clock + 7200, 7200 } }
        env.FireEvent("UNIT_AURA", "player")
        H.same(Lines(env), {}, name .. ": on")
    end
    for rank, why in pairs({ [0] = "you do not have the talent Demonic Pact",
        none = "nobody knows whether you have the talent Demonic Pact" }) do
        local _, env = LoadWarlock(function(env)
            env.pet = { guid = IMP_GUID }
            if rank == 0 then env.talents, env.traits = { { 0, 31, 0 } }, { { PACT, 0 } } end
        end, SACRIFICE)
        H.same(LinesNow(env), {}, why)
        H.eq(DebugReminders(env):find("Demonic Sacrifice: off, " .. why, 1, true) ~= nil, true, why)
    end
end)

H.test("a Warlock's Healthstone, Soul Shards and the stone on his weapon (FRV-982)", function()
    local ns, env = LoadWarlock(function(env) env.bags, env.weapon = { [SHARD] = 2 }, "Speed 2.60" end, CREATE_HEALTHSTONE, DRAIN_SOUL,
        CREATE_SPELLSTONE)
    H.same(LinesNow(env), { "You have no Healthstone", "Your weapon has no Spellstone or Firestone",
        "You are low on Soul Shards (2 left)" }, "in a dungeon")
    H.same(Bags(env, { [SHARD] = 3, [HEALTHSTONE] = 1 }), { "Your weapon has no Spellstone or Firestone" }, "a stone, three shards")
    ns.SetOption("reminders.options.warlockStone", "spellstone")
    H.same(Lines(env), { "Your weapon has no Spellstone" }, "Stone I want")
    H.same(Coat(env, { { 2, SPELLSTONE_ENCHANT, 7200 } }), {}, "on the weapon")
    Pass(env, 0.25)
    env.clock = env.clock + 7141
    Tick(env)
    H.same(LinesNow(env), { "Refresh your Spellstone before it expires" }, "its last minute, by the time alone")
    Coat(env, { { 2, SPELLSTONE_ENCHANT, 7200 } })
    Fight(env, true)
    H.same(Bags(env, {}), { "You have no Soul Shards" }, "both used up in a fight: the shards at once")
    Fight(env, false)
    H.same(Lines(env), { "You have no Healthstone", "You have no Soul Shards" }, "the Healthstone after it")
end)

H.test("a Warlock's Soulstone: his own use, the cooldown after a /reload, items that are not loaded (FRV-982)", function()
    local NO_STONE = { "You don't have an active Soulstone" }
    local _, env = LoadWarlock(nil, CREATE_SOULSTONE)
    H.same(LinesNow(env), NO_STONE, "no cooldown, in a dungeon")
    Cast(env, USE_SOULSTONE)
    H.same(LinesNow(env), {}, "used, on whomever")
    H.same(Tell(env, "BAG_UPDATE_COOLDOWN"), {}, "whatever the client says of the cooldown")
    env.FireEvent("PLAYER_DEAD")
    H.same(Lines(env), {}, "his death does not end it")
    env.clock = env.clock + 1800
    Tick(env)
    H.same(LinesNow(env), NO_STONE, "30 minutes later, by the time alone")

    -- a /reload 5 minutes after a use, the client answers no cooldown for a stone that is not in the bags any more
    Cast(env, USE_SOULSTONE)
    local saved = env.ForeverSpellTimersCharacter
    H.eq(saved.soulstoneUntil, env.time() + 1800, "saved with the time of day")
    _, env = LoadWarlock(function(env)
        env.ForeverSpellTimersCharacter = { soulstoneUntil = env.time() + 1500 }
    end, CREATE_SOULSTONE)
    H.same(LinesNow(env), {}, "still in use after a /reload")
    env.clock = env.clock + 1500
    Tick(env)
    H.same(LinesNow(env), NO_STONE, "for the rest of its time")

    _, env = LoadWarlock(function(env) env.cooldowns = { [SOULSTONE] = { 50, 1800 } } end, CREATE_SOULSTONE)
    H.same(LinesNow(env), {}, "a /reload: the cooldown runs")
    env.clock = 1850
    Tick(env)
    H.same(LinesNow(env), NO_STONE, "it is over")

    _, env = LoadWarlock(function(env) env.instance = nil end, CREATE_SOULSTONE)
    Fight(env, true)
    H.same(Lines(env), {}, "in the open world")

    _, env = LoadWarlock(function(env) env.cooldowns = { [SOULSTONE] = { SECRET, SECRET } } end, CREATE_SOULSTONE)
    H.same(LinesNow(env), {}, "hidden")
    local text = DebugReminders(env)
    H.eq(text:find("5232: secret, secret, loaded true; 16892: 0, 0, loaded true", 1, true) ~= nil
        and text:find("your last use not seen; so nobody knows whether one is in use", 1, true) ~= nil, true, text)

    _, env = LoadWarlock(function(env) env.unloaded = { [SOULSTONE] = true } end, CREATE_SOULSTONE)
    H.same(LinesNow(env), {}, "an item that is not loaded says nothing")
    H.same(env.loads, { SOULSTONE }, "asked for once")
    env.unloaded = nil
    env.FireEvent("ITEM_DATA_LOAD_RESULT", SOULSTONE, true)
    H.same(Lines(env), NO_STONE, "loaded")
end)

H.test("/fst debug reminders prints the Warlock's reads as the client gives them (FRV-981, FRV-982)", function()
    local _, env = LoadWarlock(function(env)
        env.pet, env.bags = { guid = IMP_GUID, isPassive = SECRET }, { [SHARD] = SECRET }
    end, SUMMON_IMP, SACRIFICE, DRAIN_SOUL, CREATE_SOULSTONE)
    local text = DebugReminders(env)
    for _, part in ipairs({ "Demon: asks for no line; the buff of Demonic Sacrifice: absent",
        "Your pet: there true, dead false; so it is alive", "Its GUID: " .. IMP_GUID .. "; so it is imp",
        "Its Passive stance: active secret", "Demonic Pact: as a known spell no, in the talent trees not found",
        "Soul Shards, in your bags: 6265: secret", "so none is in use", "Soul Link: off, you know none of its spells" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
    end
    Fight(env, true)
    env.pet.guid = SECRET
    H.eq(DebugReminders(env):find("Its GUID: secret; so it is imp", 1, true) ~= nil, true, "in a fight")
end)

H.test("the Warlock's tab: bars, reminders, options, what is not learned, the samples (FRV-981, FRV-982)", function()
    local ns, env = LoadWarlock(function(env) env.bags = { [SHARD] = 5 } end, SUMMON_IMP, DRAIN_SOUL)
    for _, key in ipairs({ "warlockBanish", "warlockSubjugateDemon" }) do H.eq(Control(env, key).checked, true, key) end
    for _, entry in ipairs(ns.RemindersOfClass("WARLOCK")) do
        H.eq(Control(env, "Reminder" .. entry.key).checked, true, entry.key .. " is on")
    end
    H.same({ Control(env, "ReminderOptionwarlockDemon").choice, Control(env, "ReminderOptionwarlockStone").choice,
        Control(env, "ReminderOptionwarlockCombatDelayInput").shownText,
        Control(env, "ReminderOptionwarlockSoulShardLimitInput").shownText }, { "Any", "Any", "3", "3" }, "the defaults")
    for key, noun in pairs({ warlockHealthstone = "Create Healthstone", warlockSoulstone = "Create Soulstone",
        warlockWeaponStone = "Create Spellstone or Create Firestone", warlockSoulShards = false, warlockDemon = false }) do
        H.eq(Control(env, "Reminder" .. key).isOn, true, key .. ": not greyed")
        H.eq(Tip(env, "Reminder" .. key)[4], noun and "Your character has not learned " .. noun .. " yet." or nil, key)
    end
    Click(env, "ReminderwarlockDemonPassive", false)
    H.eq(Tip(env, "ReminderOptionwarlockCombatDelayInput")[4], "Needs \"Demon on Passive\".", "the only one that goes by it")
    env.SlashCmdList.FST("test")
    H.same(LinesNow(env), { NO_DEMON, "Your demon is on Passive", "Refresh your Demon Armor before it expires" }, "/fst test")
end)

--------------------------------------------------------------------------------
-- The Rogue's (FRV-988) and the Shaman's reminders (FRV-991)
--------------------------------------------------------------------------------

local LIGHTNING_SHIELD, WATER_SHIELD, ROCKBITER, WINDFURY_ENCHANT, CRIPPLING_POISON = 324, 408510, 8017, 283, 22
NAMES[LIGHTNING_SHIELD], NAMES[WATER_SHIELD], NAMES[ROCKBITER] = "Lightning Shield", "Water Shield", "Rockbiter Weapon"
NAMES[8232], NAMES[3408] = "Windfury Weapon", "Crippling Poison"

-- A Rogue with two weapons, or a Shaman with one, who knows these spells, in a dungeon
local function LoadArmed(class, prepare, ...)
    local known = { ... }
    local ns, env = LoadReminders(nil, function(env)
        env.known, env.instance, env.weapon, env.offHand = {}, "party", "Speed 2.60", class == "ROGUE"
        for _, spellID in ipairs(known) do env.known[spellID] = true end
        if prepare then prepare(env) end
    end, class)
    Lines(env)
    return ns, env
end

H.test("a Rogue's poisons: applied in a fight, another one wanted, few charges, level 20 (FRV-988)", function()
    local ns, env = LoadArmed("ROGUE")
    H.same(LinesNow(env), { "You don't have a poison on your weapons" }, "none")
    Fight(env, true)
    H.same(Coat(env, { { TEMPORARY, INSTANT_POISON, 1800, 250 } }), { "You don't have a poison on your off hand" }, "one in the fight")
    local crippling = { { TEMPORARY, CRIPPLING_POISON, 1800 } }
    H.same(Coat(env, { { TEMPORARY, INSTANT_POISON, 1800, 9 } }, crippling), { "Refresh the poison on your main hand (9 charges left)" },
        "few charges")
    H.same(Coat(env, { { TEMPORARY, INSTANT_POISON, 1800, 250 } }, crippling), {}, "both")
    ns.SetOption("reminders.options.roguePoisonMain", "deadlyPoison")
    H.same(Lines(env), { "Apply Deadly Poison to your main hand" }, "another one wanted")
    ns.SetOption("reminders.options.roguePoisonMain", "any")

    ns, env = LoadArmed("ROGUE", function(env) env.level = 19 end)
    H.same(LinesNow(env), {}, "level 19")
    H.eq(DebugReminders(env):find("Poison: off, it counts from level 20", 1, true) ~= nil, true, "/fst debug reminders says why")
    env.level = 20
    env.FireEvent("UNIT_LEVEL", "player")
    H.same(Lines(env), { "You don't have a poison on your weapons" }, "level 20, at once")
    env.level = SECRET
    env.FireEvent("UNIT_LEVEL", "player")
    H.same(Lines(env), {}, "a hidden level")
end)

H.test("a Shaman's imbue and shield: before Water Shield is learned and after, its charges, a cast in a fight (FRV-991)", function()
    local ns, env = LoadArmed("SHAMAN", nil, ROCKBITER, LIGHTNING_SHIELD)
    local NO_WATER = "You don't have an active Water Shield"
    H.same(LinesNow(env), { "You don't have a weapon imbue on your main hand" }, "nothing about the shield")
    H.eq(DebugReminders(env):find("Water Shield or Lightning Shield: off, you have not learned Water Shield", 1, true) ~= nil, true,
        "/fst debug reminders says why")
    H.same(Coat(env, { { TEMPORARY, WINDFURY_ENCHANT, 3600 } }), {}, "an imbue")
    ns.SetOption("reminders.options.shamanShieldWithoutWater", true)
    H.same(Lines(env), { "You don't have an active Lightning Shield" }, "the option")
    ns.SetOption("reminders.options.shamanShieldWithoutWater", false)
    env.known[WATER_SHIELD] = true
    env.FireEvent("SPELLS_CHANGED")
    H.same(Lines(env), { NO_WATER }, "learned")
    env.buffs = { { 1, WATER_SHIELD, env.clock + 600, 600, true, 1 } }
    env.FireEvent("UNIT_AURA", "player")
    H.same(Lines(env), { "Refresh your Water Shield (1 charge left)" }, "its last charge")
    Fight(env, true)
    CastAt(env, LIGHTNING_SHIELD, "")
    H.same(Lines(env), {}, "a cast in the fight")
    for _ = 1, 3 do
        env.FireEvent("UNIT_COMBAT", "player", "WOUND", "", SECRET, 1)
        env.clock = env.clock + 4
    end
    H.same(Lines(env), {}, "hits count nothing by default")
    ns.SetOption("reminders.options.shamanShieldInFight", true)
    CastAt(env, WATER_SHIELD, "")
    for _ = 1, 3 do
        env.FireEvent("UNIT_COMBAT", "player", "WOUND", "", SECRET, 1)
        env.clock = env.clock + 4
    end
    H.same(LinesNow(env), { NO_WATER }, "used up, with the option")
end)

H.test("the Rogue's and the Shaman's tab: reminders, options, what is not learned, the samples (FRV-988, FRV-991)", function()
    local ns, env = LoadArmed("SHAMAN", nil, LIGHTNING_SHIELD)
    for _, key in ipairs({ "roguePoison", "shamanImbue", "shamanShield" }) do
        H.eq(Control(env, "Reminder" .. key).checked, true, key .. " is on")
    end
    H.same({ Control(env, "ReminderOptionroguePoisonMain").choice, Control(env, "ReminderOptionroguePoisonOff").choice,
        Control(env, "ReminderOptionroguePoisonChargesInput").shownText, Control(env, "ReminderOptionshamanImbue").choice,
        Control(env, "ReminderOptionshamanShieldChargesInput").shownText,
        Control(env, "ReminderOptionshamanShieldWithoutWater").checked, Control(env, "ReminderOptionshamanShieldInFight").checked },
        { "Any", "Any", "10", "Any", "2", false, false }, "the defaults")
    H.eq(Tip(env, "RemindershamanImbue")[4], "Your character has not learned a weapon imbue yet.", "without a spell")
    H.same({ Control(env, "RemindershamanImbue").isOn, Tip(env, "RemindershamanShield")[4], Tip(env, "ReminderroguePoison")[4] },
        { true }, "not greyed, and nothing about the others")
    H.eq(Control(env, "Test").isOn, true, "Test")
    env.printed = {}
    env.SlashCmdList.FST("test")
    H.same(LinesNow(env), { "You don't have a weapon imbue on your main hand", "Switch to Windfury Weapon on your main hand",
        "Refresh your Lightning Shield before it expires" }, "/fst test: a Shaman")
    H.eq(env.printed[1]:find("Test bars shown", 1, true) ~= nil, true, "beside the test bars: " .. env.printed[1])

    ns, env = LoadArmed("ROGUE")
    env.SlashCmdList.FST("test")
    H.same(LinesNow(env), { "You don't have a poison on your weapons", "Apply Deadly Poison to your main hand",
        "Refresh the poison on your main hand before it expires" }, "a Rogue")
    Click(env, "ReminderroguePoison", false)
    H.eq(ns.GetDB().reminders.show.roguePoison, false, "switched off")
end)

H.test("a class with reminders and no bars: /fst test shows the samples and says why there are no bars", function()
    local _, env = LoadReminders(nil, function(env)
        env.extraReminder = { key = "testStance", class = "MONK", name = "Stance", note = "", check = "own", tracks = "own",
            spells = { { ids = { 1 } } }, texts = { missing = "No stance" }, enabled = true }
    end, "MONK")
    env.printed = {}
    env.SlashCmdList.FST("test")
    H.eq(env.printed[1]:find("Sample reminders shown, but no test bars.", 1, true) ~= nil, true, env.printed[1])
end)

--------------------------------------------------------------------------------
-- The bars of the Warrior, Rogue, Druid and Shaman (FRV-986)
--------------------------------------------------------------------------------

NAMES[12328], NAMES[12975], NAMES[2565], NAMES[29166], NAMES[5217] = "Death Wish", "Last Stand", "Shield Block", "Innervate",
    "Tiger's Fury"
NAMES[16166], NAMES[13877], NAMES[2983] = "Lightning Mastery", "Blade Flurry", "Sprint"

H.test("a Warrior's, a Druid's, a Rogue's and a Shaman's bars: from the buff or the cast, some off by default (FRV-986)", function()
    local ns, env = Load("WARRIOR")
    env.fighting = true
    Cast(env, 12328)
    Cast(env, 12975)
    Cast(env, 2565)
    H.same(Bars(env), { "Last Stand 20.0", "Death Wish 30.0" }, "Shield Block is off by default")
    ns.SetOption("spells.warriorShieldBlock.enabled", true)
    Cast(env, 2565)
    H.same(Bars(env)[1], "Shield Block 7.0", "until it is switched on")

    _, env = Load("DRUID")
    env.fighting = true
    Cast(env, 29166)
    Cast(env, 5217)
    H.same(Bars(env), { "Tiger's Fury 6.0", "Innervate 20.0" }, "a Druid's")

    _, env = Load("ROGUE")
    env.buffs = { { 3, 13877, 112, 15 } }
    env.FireEvent("UNIT_AURA", "player")
    H.same(Bars(env), { "Blade Flurry 12.0" }, "a Rogue's, read from the buff")
    env.fighting = true
    Cast(env, 2983)
    H.eq(#Bars(env), 1, "Sprint is off by default")

    _, env = Load("SHAMAN")
    env.fighting = true
    Cast(env, 16166)
    H.same(Bars(env), { "Lightning Mastery 15.0" }, "a Shaman's")
end)

--------------------------------------------------------------------------------
-- Slice and Dice by its combo points (FRV-989)
--------------------------------------------------------------------------------

local SLICE_2, IMPROVED_SLICE = 6774, 14165
NAMES[SLICE_2] = "Slice and Dice"

-- A Rogue with this many points in Improved Slice and Dice
local function LoadRogue(rank, prepare)
    local ns, env = Load("ROGUE", nil, function(env)
        env.traits, env.talents = { { 14000, 5 }, { IMPROVED_SLICE, rank } }, { { 5, 0, 0 } }
        if prepare then prepare(env) end
    end)
    Bars(env)
    return ns, env
end

-- The client says how many combo points there are now
local function SetPoints(env, points)
    env.points = points
    env.FireEvent("UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
end

-- A cast of Slice and Dice, which spends the points before it is told
local function SliceAndDice(env)
    env.FireEvent("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", SLICE_2)
    SetPoints(env, 0)
    Cast(env, SLICE_2)
end

-- What a command prints, without its colors
local function Printed(env, command)
    env.printed = {}
    env.SlashCmdList.FST(command)
    return (table.concat(env.printed, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

H.test("Slice and Dice in a fight: by the points of the cast and the talent, a second one replaces it (FRV-989)", function()
    local _, env = LoadRogue(2)
    env.fighting = true
    SetPoints(env, 3)
    SliceAndDice(env)
    H.same(Bars(env), { "Slice and Dice 19.5" }, "3 points: 15 s and 30% more")
    env.clock = env.clock + 10
    SetPoints(env, 1)
    SliceAndDice(env)
    H.same(Bars(env), { "Slice and Dice 11.7" }, "1 point")
    env.clock = env.clock + 2
    local text = Printed(env, "debug")
    for _, part in ipairs({ "Combo points: 0 now, secrecy", "rank of the talent 2",
        "Slice and Dice cast: 6774, 2 s ago, points 1, rank of the talent 2, 11.7 s",
        "Slice and Dice (buff, 9 to 21 s, max 1, 2 spell IDs)" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
    end
end)

H.test("Slice and Dice with hidden points: no bar in a fight, the buff's own time once it can be read (FRV-989)", function()
    local _, env = LoadRogue(0)
    SetPoints(env, 5)
    SliceAndDice(env)
    H.same(Bars(env), { "Slice and Dice 21.0" }, "out of a fight")
    env.fighting, env.hidesPoints = true, true
    env.clock = env.clock + 10
    env.FireEvent("UNIT_POWER_UPDATE", "player", SECRET)
    SliceAndDice(env)
    H.same(Bars(env), {}, "started over for a time nobody knows")
    H.eq(Printed(env, "debug"):find("points unknown, rank of the talent 0, no length, so only the buff tells", 1, true) ~= nil, true,
        "/fst debug says so")
    env.clock = env.clock + 3
    env.fighting = false
    env.buffs = { { 9, SLICE_2, env.clock + 9, 12 } }
    env.FireEvent("UNIT_AURA", "player")
    H.same(Bars(env), { "Slice and Dice 9.0" }, "the buff tells after the fight")
end)

H.test("Slice and Dice: points on another target, a talent bought later, nobody listens with the bar off (FRV-989)", function()
    local ns, env = LoadRogue(0)
    SetPoints(env, 4)
    env.points = 2
    env.FireEvent("PLAYER_TARGET_CHANGED")
    env.fighting = true
    SliceAndDice(env)
    H.same(Bars(env), { "Slice and Dice 12.0" }, "the points of the target he has now")
    env.fighting = false
    env.traits[2][2] = 3
    env.FireEvent("TRAIT_CONFIG_UPDATED", 1001)
    Bars(env)
    env.fighting = true
    SetPoints(env, 5)
    SliceAndDice(env)
    H.same(Bars(env), { "Slice and Dice 30.4" }, "the new rank")
    env.fighting = false
    ns.SetOption("reminders.enabled", false)
    env.traits[2][2] = 1
    env.FireEvent("TRAIT_CONFIG_UPDATED", 1001)
    Bars(env)
    env.fighting = true
    SetPoints(env, 5)
    SliceAndDice(env)
    H.same(Bars(env), { "Slice and Dice 24.2" }, "the talent is read without the reminders too")
    ns.SetOption("spells.rogueSliceAndDice.enabled", false)
    env.GetComboPoints = function() error("nobody asks for the points") end
    env.FireEvent("UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
    H.eq(Printed(env, "debug"):find("Combo points", 1, true), nil, "nothing about them")
end)

--------------------------------------------------------------------------------
-- The Shaman's totems (FRV-992)
--------------------------------------------------------------------------------

local SEARING, STONESKIN, MANA_TIDE, GROUNDING, TREMOR, RECALL, CALL = 3599, 8071, 16190, 8177, 8143, 36936, 66842
NAMES[SEARING], NAMES[STONESKIN], NAMES[MANA_TIDE] = "Searing Totem", "Stoneskin Totem", "Mana Tide Totem"
NAMES[GROUNDING], NAMES[TREMOR] = "Grounding Totem", "Tremor Totem"
local NO_TOTEM = "You don't have an active Totem"

-- The client says that a totem slot changed
local function TellTotem(env, slot)
    env.FireEvent("PLAYER_TOTEM_UPDATE", slot)
end

-- The time goes on and what waited for it runs
local function Later(env, seconds)
    env.clock = env.clock + seconds
    env.FlushTimers()
end

H.test("totem bars: read out of a fight, by the casts and the events in one, one bar per element (FRV-992)", function()
    local ns, env = Load("SHAMAN")
    env.totems = { [1] = { SEARING, 95, 30 }, [2] = { STONESKIN, 95, 300 } }
    TellTotem(env, 1)
    TellTotem(env, 2)
    H.same(Bars(env), { "Searing Totem 25.0" }, "only what lasts under a minute")
    H.eq(env.ForeverSpellTimersBar1.icon.texture, "icon" .. SEARING, "with its icon")
    ns.SetOption("shortTotems", false)
    H.same(Bars(env), { "Searing Totem 25.0", "Stoneskin Totem 295.0" }, "every totem")
    ns.SetOption("shortTotems", true)

    env.fighting = true
    Cast(env, GROUNDING)
    TellTotem(env, 4)
    Later(env, 1)
    H.same(Bars(env), { "Searing Totem 24.0", "Grounding Totem 44.0" }, "a cast in a fight, whose event it explains")
    TellTotem(env, 4)
    Later(env, 1)
    H.same(Bars(env), { "Searing Totem 23.0" }, "an event without a cast: it is gone")
    TellTotem(env, SECRET)
    Cast(env, SECRET)
    H.same(Bars(env), { "Searing Totem 23.0" }, "hidden values say nothing")
    Cast(env, RECALL)
    H.same(Bars(env), {}, "Totemic Recall")
    Cast(env, MANA_TIDE)
    H.same(Bars(env), { "Mana Tide Totem 13.0" }, "another element")
    Cast(env, CALL)
    H.same(Bars(env), { "Mana Tide Totem 13.0" }, "a Call right after its own cast")
    Later(env, 1)
    Cast(env, CALL)
    H.same(Bars(env), {}, "after another Call nobody knows")

    env.totems = { [3] = { MANA_TIDE, env.clock, 13 } }
    env.fighting = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.same(Bars(env), { "Mana Tide Totem 13.0" }, "read again after the fight")
    env.totems = nil
    env.FireEvent("PLAYER_DEAD")
    H.same(Bars(env), {}, "dead")
    ns.SetOption("spells.shamanWaterTotem.enabled", false)
    env.fighting = true
    Cast(env, MANA_TIDE)
    H.same(Bars(env), {}, "its bar is off")
end)

H.test("a client that fails to answer about totems leaves the bars to the casts (FRV-992)", function()
    local _, env = Load("SHAMAN", nil, function(env) env.isLogin = true end)
    for _, answer in ipairs({ function() error("no access") end, function() end }) do
        env.GetTotemInfo = answer
        env.FireEvent("PLAYER_ENTERING_WORLD", false)
        H.same(Bars(env), {}, "nothing known")
        Cast(env, SEARING)
        Later(env, 1)
        H.same(Bars(env), { "Searing Totem 29.0" }, "his cast")
    end
end)

H.test("You don't have an active Totem: in a group, some seconds without one, with an enemy; the debug lines (FRV-992)", function()
    local ns, env = LoadArmed("SHAMAN", function(env) env.isGrouped = true end, TREMOR)
    env.target = {}
    env.FireEvent("PLAYER_TARGET_CHANGED")
    H.same(Lines(env), {}, "out of a fight")
    env.clock = env.clock + 3
    Fight(env, true)
    H.same(Lines(env), {}, "3 s without a totem")
    env.clock = env.clock + 2
    H.same(Lines(env), { NO_TOTEM }, "5 s, by the time alone")
    Cast(env, TREMOR)
    H.same(Lines(env), {}, "a totem, also one without a bar")
    Later(env, 1)
    TellTotem(env, 2)
    Later(env, 1)
    H.same(Lines(env), {}, "it died just now")
    local text = DebugReminders(env)
    for _, part in ipairs({ "Fire totem: empty, read from the client", "hidden by the client: true",
        "Earth totem: empty, the game told of a change and no cast explains it 1 s ago",
        "PLAYER_TOTEM_UPDATE: Earth, 1.0 s ago, no cast explains it" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
    end
    env.clock = env.clock + 4
    H.same(Lines(env), { NO_TOTEM }, "5 s after it died")
    ns.SetOption("reminders.options.shamanTotemsDelay", 20)
    H.same(Lines(env), {}, "a longer wait")
    ns.SetOption("reminders.options.shamanTotemsDelay", 5)
    Cast(env, CALL)
    env.clock = env.clock + 30
    H.same(Lines(env), {}, "a Call: nobody knows")
    env.isGrouped = false
    Cast(env, RECALL)
    env.FireEvent("GROUP_ROSTER_UPDATE")
    env.clock = env.clock + 10
    H.same(Lines(env), {}, "alone")
    ns.SetOption("reminders.options.shamanTotemsInGroup", false)
    H.same(Lines(env), { NO_TOTEM }, "Only in a group off")
end)

local MAGMA, TRIAL_BY_FIRE = 8190, 16086
NAMES[MAGMA], NAMES[TRIAL_BY_FIRE] = "Magma Totem", "Trial by Fire"

-- A Shaman in a group with an enemy as his target and this many points in Trial by Fire
local function LoadFireShaman(rank, prepare)
    local ns, env = LoadArmed("SHAMAN", function(env)
        env.isGrouped, env.target = true, {}
        env.traits, env.talents = { { 14000, 5 }, { TRIAL_BY_FIRE, rank } }, { { 5, 0, 0 } }
        if prepare then prepare(env) end
    end, MAGMA)
    env.FireEvent("PLAYER_TARGET_CHANGED")
    env.FlushTimers()
    return ns, env
end

H.test("Magma Totem cast in a fight stands 10 s longer with each point in Trial by Fire, and no line shows meanwhile (FRV-1107)", function()
    for rank, bar in pairs({ [0] = "Magma Totem 20.0", "Magma Totem 30.0", "Magma Totem 40.0" }) do
        local _, env = LoadFireShaman(rank)
        Fight(env, true)
        Cast(env, MAGMA)
        TellTotem(env, 1)
        H.same(Bars(env), { bar }, rank .. " points")
        Later(env, 25)
        H.same(Bars(env), rank == 0 and {} or { rank == 1 and "Magma Totem 5.0" or "Magma Totem 15.0" }, rank .. " points, 25 s later")
        H.same(Lines(env), rank == 0 and { NO_TOTEM } or {}, rank .. " points: the reminder")
    end
end)

H.test("Magma Totem: a respec counts, a /reload in a fight leaves its time unknown, with the reminders off too (FRV-1107)", function()
    local ns, env = LoadFireShaman(2)
    ns.SetOption("reminders.enabled", false)
    env.traits[2][2] = 1
    env.FireEvent("TRAIT_CONFIG_UPDATED", 1001)
    env.FlushTimers()
    Fight(env, true)
    Cast(env, MAGMA)
    H.same(Bars(env), { "Magma Totem 30.0" }, "the new rank")

    ns, env = LoadFireShaman(2, function(env) env.fighting = true end)
    Fight(env, true)
    Cast(env, MAGMA)
    Later(env, 30)
    H.same(Bars(env), {}, "no bar with a time that can be wrong")
    H.same(Lines(env), {}, "and no line")
    local text = DebugReminders(env)
    for _, part in ipairs({ "Fire totem: unknown, from your cast, the rank of its talent is not known, 30 s ago",
        "Trial by Fire: rank unknown" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
    end
    Fight(env, false)
    env.FlushTimers()
    Fight(env, true)
    Cast(env, MAGMA)
    H.same(Bars(env), { "Magma Totem 40.0" }, "read after the fight")
end)

H.test("a time that no talent tells is remembered per character: Sprint with PvP boots (FRV-1107)", function()
    local SPRINT = 2983
    NAMES[SPRINT] = "Sprint"
    local function LoadRunner(saved)
        local ns, env = Load("ROGUE", nil, function(env) env.ForeverSpellTimersCharacter = saved end)
        ns.SetOption("spells.rogueSprint.enabled", true)
        Bars(env)
        return env
    end
    local function Read(env, seconds)
        env.buffs = { { 7, SPRINT, env.clock + seconds, seconds } }
        env.FireEvent("UNIT_AURA", "player")
        Bars(env)
        env.FireEvent("PLAYER_LOGOUT")
        return env.ForeverSpellTimersCharacter
    end
    H.eq(Read(LoadRunner(nil), 15), nil, "the usual time: nothing saved")
    local saved = Read(LoadRunner(nil), 18)
    H.same(saved, { durations = { [SPRINT] = 18 } }, "3 s more")
    local env = LoadRunner(saved)
    env.fighting = true
    Cast(env, SPRINT)
    H.same(Bars(env), { "Sprint 18.0" }, "the first one in a fight after a login")
    H.same(Read(LoadRunner({ hasPet = true, durations = { [SPRINT] = 18 } }), 15), { hasPet = true }, "without the boots, the rest stays")
end)

H.test("the totems are read for a bar or the reminder only; the Shaman's tab (FRV-992)", function()
    local ns, env = LoadArmed("SHAMAN")
    H.eq(Control(env, "ShortTotems").checked and Control(env, "ShortTotems").isOn, true, "Only totems that last under a minute")
    H.eq(Tip(env, "RemindershamanTotems")[4], "Your character has not learned a totem yet.", "without a totem")
    H.same({ Control(env, "ReminderOptionshamanTotemsDelayInput").shownText, Control(env, "ReminderOptionshamanTotemsInGroup").checked },
        { "5", true }, "the options")
    for _, key in ipairs({ "Fire", "Earth", "Water", "Air" }) do
        ns.SetOption("spells.shaman" .. key .. "Totem.enabled", false)
    end
    H.eq(Tip(env, "ShortTotems")[4] or Tip(env, "ShortTotems")[3], "Needs the bar of a totem.", "greyed without their bars")
    H.eq(ns.GetTotems() ~= nil, true, "the reminder still asks")
    ns.SetOption("reminders.show.shamanTotems", false)
    H.eq(ns.GetTotems(), nil, "nobody asks")
    env.GetTotemInfo = function() error("nobody asks for a totem") end
    TellTotem(env, 1)
    Cast(env, SEARING)
    H.same(Bars(env), {}, "no bar")
    H.eq(Load("PALADIN").GetTotems(), nil, "and nobody of another class")
end)

-- The maintainer's Paladin of the ticket (FRV-1066): level 44 with 2495 mana and these costs, a talent included. Holy Light
-- 1026 and 1042 and Consecration 20116 stand for the limits where the mana is hidden: 235 and 275. The two settings of
-- FRV-1252 are off, so every text is the one of 2.30.0, unless consumes is true
local WISDOM_COSTS = { [WISDOM] = 122, [RIGHTEOUSNESS] = 108, [COMMAND] = 126, [FURY] = 108, [26573] = 135, [20116] = 235,
    [1026] = 190, [1042] = 275 }
local function LoadLowMana(prepare, consumes)
    local ns, env = Load("PALADIN", nil, function(env)
        env.weapon, env.mana, env.maxMana, env.costs = "Speed 2.80", 2000, 2495, WISDOM_COSTS
        for spellID in pairs(WISDOM_COSTS) do env.known[spellID] = true end
        env.known[TALENT] = true
        if prepare then prepare(env) end
    end)
    if not consumes then
        ns.SetOption("wrathHelper.consumeWisdom", false)
        ns.SetOption("wrathHelper.consumeLight", false)
    end
    -- the mana changes, and the client says so
    local function Mana(amount)
        env.mana = amount
        env.FireEvent("UNIT_POWER_UPDATE", "player", "MANA")
    end
    return ns, env, Mana
end

-- /fst debug as one text
local function DebugText(env)
    env.printed = {}
    env.C_Secrets.ShouldAurasBeSecret = nil
    env.SlashCmdList.FST("debug")
    return table.concat(env.printed, "\n")
end

H.test("low mana: Seal of Wisdom from the first limit on, the damage seals again from the second, plain or by spell costs (FRV-1066)", function()
    for _, isHidden in ipairs({ false, true }) do
        local way = isHidden and "by costs" or "plain"
        local _, env, Mana = LoadLowMana(function(env) env.hidesMana = isHidden end)
        local R, W = "Cast Seal of Righteousness", "Cast Seal of Wisdom"
        Fight(env, true)
        H.eq(Now(env), R, way .. ": plenty of mana")
        -- plain: 250 and 499; by costs: 235 and 275
        local low, high = isHidden and 235 or 250, isHidden and 275 or 499
        Mana(low)
        H.eq(Now(env), R, way .. ": at the limit")
        for _ = 1, 3 do
            Mana(low - 1)
            H.eq(Now(env), W, way .. ": under it")
            Mana(low + 10)
            H.eq(Now(env), W, way .. ": around it nothing changes")
        end
        H.eq(env.ForeverSpellTimersSealHelper.icon.texture, "icon" .. WISDOM, way .. ": its icon")
        Mana(high - 1)
        H.eq(Now(env), W, way .. ": not yet")
        Mana(high)
        H.eq(Now(env), R, way .. ": the damage seals again")
        Mana(low)
        H.eq(Now(env), R, way .. ": until it is under the first limit again")
        Mana(121)
        H.eq(Now(env), R, way .. ": not enough for Seal of Wisdom")
        Mana(122)
        H.eq(Now(env), W, way .. ": just enough")
        Fight(env, false)
        H.eq(Helper(env), nil, way .. ": out of the fight")
    end
end)

H.test("low mana: the seal that is up is finished, its stacks are released with Seal of Wisdom, then hits for mana (FRV-1066)", function()
    for _, isHidden in ipairs({ false, true }) do
        for _, wrongSeal in ipairs({ 1, 3 }) do
            local ns, env, Mana = LoadLowMana(function(env) env.hidesMana = isHidden end)
            ns.SetOption("wrathHelper.dynamic", false)
            ns.SetOption("wrathHelper.wrongSeal", wrongSeal)
            Fight(env, true)
            CastSeal(env, RIGHTEOUSNESS)
            Swing(env, "WOUND")
            Swing(env, "WOUND")
            Mana(200)
            H.eq(Now(env), "Keep hitting 2/3", "hits cost nothing")
            Swing(env, "WOUND")
            H.eq(Now(env), "Cast Seal of Wisdom", "in place of Seal of Command")
            CastSeal(env, WISDOM)
            Mana(78)
            H.eq(Now(env), "Hit to release 3", "the stacks are not lost")
            Swing(env, "DODGE")
            H.eq(Now(env), "Hit to release 3", "a dodge keeps them")
            Swing(env, "WOUND")
            H.eq(Now(env), "Keep hitting for mana", "released")
            H.eq(FullHelper(env), "Keep hitting for mana", "without a time")
            Swing(env, "WOUND")
            Mana(230)
            H.eq(Now(env), "Keep hitting for mana", "still low")
            env.buffs = {}
            env.clock = env.clock + 40
            env.FireEvent("UNIT_AURA", "player", SECRET)
            H.eq(Now(env), "Cast Seal of Wisdom", "it ran out")
            CastSeal(env, WISDOM)
            Mana(600)
            H.eq(Now(env), "Cast Seal of Righteousness", "enough mana, the cycle goes on by itself")
        end
    end
end)

H.test("low mana: with the setting off, without the seal and out of a fight every text is as before (FRV-1066)", function()
    -- the texts of a whole cycle at 9% mana
    local function Texts(isOn, prepare)
        local ns, env, Mana = LoadLowMana(prepare)
        ns.SetOption("wrathHelper.wisdom", isOn)
        local list = {}
        local function Add() list[#list + 1] = tostring(Now(env)) end
        Fight(env, true)
        Mana(231)
        Add()
        CastSeal(env, RIGHTEOUSNESS)
        for _ = 1, 3 do Swing(env, "WOUND") Add() end
        CastSeal(env, WISDOM)
        Add()
        Swing(env, "WOUND")
        Add()
        return list
    end
    local before = { "Cast Seal of Righteousness", "Keep hitting 1/3", "Keep hitting 2/3", "Cast Seal of Command",
        "Hit to release 3", "Cast Seal of Righteousness" }
    H.same(Texts(false), before, "off")
    H.same(Texts(true, function(env) env.known[WISDOM] = nil end), before, "not learned")
    H.same(Texts(true), { "Cast Seal of Wisdom", "Keep hitting 1/3", "Keep hitting 2/3", "Cast Seal of Wisdom",
        "Hit to release 3", "Keep hitting for mana" }, "on")

    local ns, env, Mana = LoadLowMana()
    ns.SetOption("wrathHelper.conditions.always", true)
    Mana(231)
    H.eq(Now(env), "Pre-cast Seal of Righteousness", "out of a fight")
    Fight(env, true)
    H.eq(Now(env), "Cast Seal of Wisdom", "a fight begins")
    ns.SetOption("wrathHelper.wisdom", false)
    H.eq(Now(env), "Cast Seal of Righteousness", "switched off in it")
    ns.SetOption("wrathHelper.wisdom", true)
    H.eq(Now(env), "Cast Seal of Wisdom", "and on")
    Fight(env, false)
    H.eq(Now(env), "Pre-cast Seal of Righteousness", "it ends")
end)

H.test("low mana: nothing that tells the mana, or refuses to, is no Lua error and no advice (FRV-1066)", function()
    for _, usable in ipairs({ "refused", "secret", "silent" }) do
        local _, env, Mana = LoadLowMana(function(env) env.hidesMana, env.usable = true, usable end)
        Fight(env, true)
        Mana(100)
        H.eq(Now(env), "Cast Seal of Righteousness", usable)
        H.eq(DebugText(env):find("by spell costs, the mana is hidden", 1, true) ~= nil, true, usable .. ": /fst debug")
    end
    for name, prepare in pairs({
        ["no two spells"] = function(env) env.costs = { [WISDOM] = 122, [COMMAND] = 126, [RIGHTEOUSNESS] = 108 } end,
        ["no costs"] = function(env) env.costs = nil end,
        ["a hidden maximum"] = function(env) env.hidesMaximum = true end
    }) do
        local _, env, Mana = LoadLowMana(function(env) env.hidesMana = true prepare(env) end)
        Fight(env, true)
        Mana(130)
        H.eq(Now(env), "Cast Seal of Righteousness", name)
        H.eq(DebugText(env):find("nothing tells the mana", 1, true) ~= nil, true, name .. ": /fst debug")
    end
    local _, env, Mana = LoadLowMana()
    env.UnitPower, env.UnitPowerMax, env.C_Spell.IsSpellUsable, env.C_Spell.GetSpellPowerCost = nil, nil, nil, nil
    env.FireEvent("SPELLS_CHANGED")
    Fight(env, true)
    Mana(100)
    H.eq(Now(env), "Cast Seal of Righteousness", "a client without the calls")
    H.eq(DebugText(env):find("Mana: refused", 1, true) ~= nil or DebugText(env):find("refused, maximum refused", 1, true) ~= nil,
        true, "/fst debug there")
end)

H.test("low mana: another limit, maximum or learned spell counts at once, also after the client denied one (FRV-1066)", function()
    local R, W = "Cast Seal of Righteousness", "Cast Seal of Wisdom"
    local ns, env, Mana = LoadLowMana()
    Fight(env, true)
    Mana(260)
    H.eq(Now(env), R, "10.4%")
    ns.SetOption("wrathHelper.wisdomUnder", 11)
    H.eq(Now(env), W, "under 11%")
    ns.SetOption("wrathHelper.wisdomUnder", 5)
    H.eq(Now(env), W, "between the limits")
    ns.SetOption("wrathHelper.wisdomBack", 6)
    Mana(380)
    H.eq(Now(env), R, "back from 6%, moved up with the first limit")
    env.maxMana = 4000
    env.FireEvent("UNIT_MAXPOWER", "player", "MANA")
    ns.SetOption("wrathHelper.wisdomUnder", 10)
    H.eq(Now(env), W, "under 10% of a bigger maximum")

    ns, env, Mana = LoadLowMana(function(env)
        env.hidesMana = true
        env.costs = {}
        for spellID, cost in pairs(WISDOM_COSTS) do env.costs[spellID] = cost end
        env.costs[25780] = 245
    end)
    Fight(env, true)
    Mana(240)
    H.eq(Now(env), R, "over Consecration's 235")
    env.known[25780] = true
    env.FireEvent("SPELLS_CHANGED")
    H.eq(Now(env), W, "Righteous Fury's 245 is closer to 10%")
    Mana(300)
    H.eq(Now(env), R, "enough again")
    -- denied for a moment, and back without another event
    env.known[25780] = nil
    env.FireEvent("SPELLS_CHANGED")
    Mana(240)
    H.eq(Now(env), R, "denied")
    env.known[25780] = true
    H.eq(Helper(env), W, "found by the second look")
end)

H.test("low mana on the settings page: greyed with the reason, the second limit above the first, what counts here (FRV-1066)", function()
    -- the last line of a control's tooltip
    local function Reason(env, name)
        local last = nil
        env.GameTooltip = { SetOwner = function() end, Show = function() end, Hide = function() end,
            SetText = function() end, AddLine = function(_, text) last = text end }
        Control(env, name).scripts.OnEnter(Control(env, name))
        return last
    end
    local function On(env)
        return { Control(env, "Wisdom").isOn, Control(env, "WisdomUnderInput").isOn, Control(env, "WisdomBackInput").isOn }
    end
    local ns, env = LoadLowMana()
    H.same(On(env), { true, true, true }, "learned")
    H.eq(Control(env, "Wisdom").checked, true, "on by default")
    H.eq(Reason(env, "WisdomUnderInput"), "On this character it counts under 250 mana (10%).", "plain mana")
    H.eq(Reason(env, "WisdomBackInput"), "On this character it counts from 499 mana (20%).", "the second limit")
    ns.SetOption("wrathHelper.wisdomUnder", 5)
    H.eq(Reason(env, "WisdomUnderInput"), "On this character it counts under 248 mana (10%).", "raised to what the seals cost")
    ns.SetOption("wrathHelper.wisdomUnder", 30)
    H.eq(Control(env, "WisdomBackInput").shownText, "31", "always above the first one")
    H.eq(ns.GetDB().wrathHelper.wisdomBack, 20, "the saved number is kept")
    ns.SetOption("wrathHelper.wisdom", false)
    H.same(On(env), { true, false, false }, "switched off")
    H.eq(Reason(env, "WisdomBackInput"), "Needs \"Prefer Seal of Wisdom when out of mana\".", "why")
    ResetCard(env)
    H.same({ ns.GetDB().wrathHelper.wisdom, ns.GetDB().wrathHelper.wisdomUnder }, { true, 10 }, "Reset to default")

    ns, env = LoadLowMana(function(other) other.hidesMana = true end)
    H.eq(Reason(env, "WisdomUnderInput"), "On this character it counts under 250 mana (10%). While the game hides your mana it "
        .. "counts under 235 mana (9%), what a spell you know costs: 20116.", "hidden mana")

    ns, env = LoadLowMana(function(other) other.known[WISDOM] = nil end)
    H.same(On(env), { false, false, false }, "not learned")
    for _, name in ipairs({ "Wisdom", "WisdomUnderInput", "WisdomBackInput" }) do
        H.eq(Reason(env, name), "Your character has not learned Seal of Wisdom yet. A Paladin can from level 38 on.", name)
    end
    env.known[WISDOM] = true
    env.FireEvent("SPELLS_CHANGED")
    H.same(On(env), { true, true, true }, "learned, without a /reload")
end)

H.test("low mana in /fst debug: the way, both limits with their spells and what counts now (FRV-1066)", function()
    local _, env, Mana = LoadLowMana(function(other) other.hidesMana = true end)
    Mana(231)
    local text = DebugText(env)
    for _, part in ipairs({ "plain (231), maximum plain (2495)", "by the mana itself",
        "under 250 mana (10%), back from 499 mana (20%); Seal of Wisdom costs 122",
        "20116, 235 mana (9%); back from", "1042, 275 mana (11%)", "low, enough for Seal of Wisdom" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, part .. " in " .. text)
    end
    Fight(env, true)
    text = DebugText(env)
    for _, part in ipairs({ "secret, maximum plain (2495)", "by spell costs, the mana is hidden", "next: Cast Seal of Wisdom" }) do
        H.eq(text:find(part, 1, true) ~= nil, true, "in a fight: " .. part .. " in " .. text)
    end
    _, env = LoadLowMana(function(other) other.known[WISDOM] = nil end)
    H.eq(DebugText(env):find("not used. Your character has not learned Seal of Wisdom", 1, true) ~= nil, true, "not learned")
end)

--------------------------------------------------------------------------------
-- Seal of Light at low health (FRV-1206)
--------------------------------------------------------------------------------

-- In a function of their own, as the next ones
local function TestLowHealth()

local LIGHT = 20165
local R, L = "Cast Seal of Righteousness", "Cast Seal of Light"

-- A color of the client's; a curve's alpha is hidden: a table, so any math or order with it is an error here as there
local function Color(r, g, b, a)
    return { GetRGBA = function() return r, g, b, a end }
end

-- The Paladin of the low mana tests with Seal of Light and his health in percent, which only a curve tells
-- env.curves: how many were made; env.asked: how often the health was looked up; env.health "refused": the call fails
local function LoadLight(prepare, consumes)
    local ns, env, Mana = LoadLowMana(function(env)
        env.known[LIGHT], env.costs = true, setmetatable({ [LIGHT] = 110 }, { __index = WISDOM_COSTS })
        env.health, env.curves, env.asked = 100, 0, 0
        env.CreateColor = Color
        env.Enum = setmetatable({ LuaCurveType = { Step = 1 } }, { __index = env.Enum })
        env.C_CurveUtil = { CreateColorCurve = function()
            env.curves = env.curves + 1
            local curve = { points = {} }
            function curve:SetType(kind) self.kind = kind end
            function curve:AddPoint(x, color) self.points[#self.points + 1] = { x, color } end
            return curve
        end }
        env.UnitHealth = function() error("nobody asks for the health itself") end
        env.UnitHealthPercent = function(unit, isPredicted, curve)
            env.asked = env.asked + 1
            if env.health == "refused" then error("no access") end
            H.same({ unit, isPredicted, curve.kind }, { "player", true, 1 }, "a step curve over the player's health")
            local alpha = nil
            for _, point in ipairs(curve.points) do
                if env.health / 100 >= point[1] then alpha = select(4, point[2].GetRGBA()) end
            end
            return Color(1, 1, 1, { hiddenAlpha = alpha })
        end
        if prepare then prepare(env) end
    end, consumes)
    local helper = env.ForeverSpellTimersSealHelper
    for _, holder in ipairs({ helper.holder, helper.lowHealth.holder }) do
        local alpha = holder.alpha
        function holder:SetAlpha(value) alpha = value end
        function holder:ReadAlpha()
            if type(alpha) == "table" then return alpha.hiddenAlpha end
            return alpha or 1
        end
    end
    local function Health(percent)
        env.health = percent
        env.FireEvent("UNIT_HEALTH", "player")
    end
    return ns, env, Health, Mana
end

-- The one text the player sees; two at once, or none while the helper shows, fail the test
local function Seen(env)
    local helper = env.ForeverSpellTimersSealHelper
    if not helper:IsShown() then return nil end
    local seen = {}
    for _, text in ipairs({ { helper.holder, helper.line, helper.icon },
        { helper.lowHealth.holder, helper.lowHealth.line, helper.lowHealth.icon } }) do
        if text[1]:IsShown() and text[1]:ReadAlpha() ~= 0 then seen[#seen + 1] = text end
    end
    H.eq(#seen, 1, "exactly one text is seen")
    return WithoutTime(seen[1][2].shownText), seen[1][3].texture, seen[1][2]
end

H.test("low health: Seal of Light under 35%, once it is up until 55%, without a flicker in between (FRV-1206)", function()
    local _, env, Health = LoadLight()
    Fight(env, true)
    H.eq(Seen(env), R, "full health")
    Health(35)
    H.eq(Seen(env), R, "35% is not under it")
    Health(34)
    local text, icon = Seen(env)
    H.eq(text, L, "under 35%")
    H.eq(icon, "icon" .. LIGHT, "its icon")
    Health(40)
    H.eq(Seen(env), R, "over the first limit, and not up")
    Health(30)
    CastSeal(env, LIGHT)
    for _, percent in ipairs({ 30, 34, 36, 35, 40, 54, 34, 54 }) do
        Health(percent)
        text, icon = Seen(env)
        H.eq(text, "Keep hitting for health", percent .. "% with it up")
        H.eq(icon, "icon" .. LIGHT, "its icon")
    end
    Health(55)
    H.eq(Seen(env), R, "from 55% on")
    Health(54)
    H.eq(Seen(env), "Keep hitting for health", "still up")
    Health(60)
    CastSeal(env, RIGHTEOUSNESS)
    H.eq(Seen(env), "Keep hitting 0/3", "the damage seal is up")
    Health(20)
    H.eq(Seen(env), "Keep hitting 0/3", "and is finished first")
    Fight(env, false)
    H.eq(Seen(env), nil, "out of the fight")
end)

H.test("low health: the stacks are finished and released with Seal of Light, dynamic or not, whatever the wrong seal's setting (FRV-1206)", function()
    for _, isDynamic in ipairs({ true, false }) do
        for _, wrongSeal in ipairs({ 1, 3 }) do
            local ns, env, Health = LoadLight()
            ns.SetOption("wrathHelper.dynamic", isDynamic)
            ns.SetOption("wrathHelper.wrongSeal", wrongSeal)
            Fight(env, true)
            CastSeal(env, RIGHTEOUSNESS)
            Swing(env, "WOUND")
            Swing(env, "WOUND")
            Health(20)
            H.eq(Seen(env), "Keep hitting 2/3", "paid for")
            Swing(env, "WOUND")
            H.eq(Seen(env), L, "in place of Seal of Command")
            Health(80)
            H.eq(Seen(env), "Cast Seal of Command", "healed meanwhile")
            Health(20)
            CastSeal(env, LIGHT)
            H.eq(Seen(env), "Hit to release 3", "the stacks are not lost")
            Swing(env, "WOUND")
            H.eq(Seen(env), "Keep hitting for health", "released")
        end
    end
end)

H.test("low health: the mana for Seal of Light decides, also against Seal of Wisdom (FRV-1206)", function()
    local _, env, Health, Mana = LoadLight()
    Fight(env, true)
    Health(20)
    Mana(109)
    H.eq(Seen(env), R, "not enough for either")
    Mana(110)
    H.eq(Seen(env), L, "just enough")
    Mana(200)
    H.eq(Seen(env), L, "low mana too: Seal of Light first")
    Health(90)
    H.eq(Seen(env), "Cast Seal of Wisdom", "only the mana is low")
    CastSeal(env, WISDOM)
    H.eq(Seen(env), "Keep hitting for mana", "it is up")
    Health(20)
    H.eq(Seen(env), L, "low health while it is up")
    Mana(100)
    H.eq(Seen(env), "Keep hitting for mana", "no mana for Seal of Light: the rule of Seal of Wisdom")
end)

H.test("low health: off, not learned or out of a fight the texts are as before, and nobody asks for the health (FRV-1206)", function()
    local function Texts(isOn, prepare)
        local ns, env, Health = LoadLight(prepare)
        ns.SetOption("wrathHelper.light", isOn)
        local list = {}
        local function Add() list[#list + 1] = tostring(Seen(env)) end
        Fight(env, true)
        Health(10)
        Add()
        CastSeal(env, RIGHTEOUSNESS)
        for _ = 1, 3 do Swing(env, "WOUND") Add() end
        CastSeal(env, LIGHT)
        Add()
        Swing(env, "WOUND")
        Add()
        return list, env.asked
    end
    local before = { R, "Keep hitting 1/3", "Keep hitting 2/3", "Cast Seal of Command", "Hit to release 3", R }
    H.same({ Texts(false) }, { before, 0 }, "off")
    H.same({ Texts(true, function(env) env.known[LIGHT] = nil end) }, { before, 0 }, "not learned")
    H.same((Texts(true)), { L, "Keep hitting 1/3", "Keep hitting 2/3", L, "Hit to release 3", "Keep hitting for health" }, "on")

    local ns, env, Health = LoadLight()
    ns.SetOption("wrathHelper.conditions.always", true)
    Health(10)
    H.eq(Seen(env), "Pre-cast Seal of Righteousness", "out of a fight")
    H.eq(env.asked, 0, "nobody asked")
    Fight(env, true)
    H.eq(Seen(env), L, "a fight begins")
    ns.SetOption("wrathHelper.light", false)
    H.eq(Seen(env), R, "switched off in it")
    ns.SetOption("wrathHelper.light", true)
    H.eq(Seen(env), L, "and on")
    Fight(env, false)
    H.eq(Seen(env), "Pre-cast Seal of Righteousness", "it ends")
end)

H.test("low health: a pulse goes on, no new curves by the health, new ones only for another limit (FRV-1206)", function()
    local ns, env, Health = LoadLight()
    ns.SetOption("wrathHelper.cast.effect", "pulse")
    Fight(env, true)
    Health(20)
    local text, _, line = Seen(env)
    H.eq(text, L, "low")
    local lowGroup, normalGroup = line.group, env.ForeverSpellTimersSealHelper.line.group
    local plays, normalPlays, curves = lowGroup.count, normalGroup.count, env.curves
    H.eq(plays > 0 and lowGroup.isPlaying, true, "it pulses")
    for percent = 90, 10, -5 do
        Health(percent)
        env.clock = env.clock + 0.1
        env.ForeverSpellTimersSealHelper.scripts.OnUpdate()
        H.eq(Seen(env), percent < 35 and L or R, percent .. "%")
    end
    H.eq(lowGroup.count, plays, "it did not start again")
    H.eq(normalGroup.count, normalPlays, "nor did the other one")
    H.eq(env.curves, curves, "no new curves")
    env.health = 45
    ns.SetOption("wrathHelper.lightUnder", 50)
    H.eq(Seen(env), L, "under 50% at once")
    H.eq(env.curves, curves + 2, "one pair for the new limit")
    CastSeal(env, LIGHT)
    ns.SetOption("wrathHelper.lightBack", 40)
    Health(50)
    H.eq(Seen(env), "Keep hitting for health", "back from 51%, always above the first one")
    Health(51)
    H.eq(Seen(env), R, "from there on")
    env.health = 20
    env.FireEvent("UNIT_MAXHEALTH", "player")
    H.eq(Seen(env), "Keep hitting for health", "another maximum")
end)

H.test("low health: a client that refuses shows the normal text and no Lua error, and the client's word counts again (FRV-1206)", function()
    local _, env, Health = LoadLight()
    Fight(env, true)
    Health("refused")
    H.eq(Seen(env), R, "refused")
    H.eq(DebugText(env):find("refused, the normal text shows: ", 1, true) ~= nil, true, "/fst debug")
    Health(20)
    H.eq(Seen(env), L, "it answers again")
    local helper = env.ForeverSpellTimersSealHelper
    local set, isRefused = helper.lowHealth.holder.SetAlpha, true
    helper.lowHealth.holder.SetAlpha = function(self, value)
        if isRefused and type(value) == "table" then error("no hidden values") end
        set(self, value)
    end
    Health(20)
    H.eq(Seen(env), R, "an alpha that is refused leaves one text too")
    for _, name in ipairs({ "UnitHealthPercent", "C_CurveUtil", "CreateColor" }) do
        _, env, Health = LoadLight(function(env) env[name] = nil end)
        Fight(env, true)
        Health(20)
        H.eq(Seen(env), R, "a client without " .. name)
    end
end)

H.test("low health in Edit Mode: one sample out of a fight, the text of the fight in one (FRV-1206)", function()
    local _, env, Health = LoadLight(function(env)
        env.editMode = {}
        env.EventRegistry = { RegisterCallback = function(_, name, callback) env.editMode[name] = callback end }
    end)
    EditMode(env, true)
    Health(20)
    H.eq(Seen(env), "Pre-cast Seal of Righteousness", "the sample")
    H.eq(env.asked, 0, "nobody asks for the health")
    Fight(env, true)
    H.eq(Seen(env), L, "a fight begins")
    Fight(env, false)
    H.eq(Seen(env), "Pre-cast Seal of Righteousness", "the sample again")
    EditMode(env, false)
    H.eq(Seen(env), nil, "closed")
end)

H.test("low health on the settings page: greyed with the reason, the second limit above the first (FRV-1206)", function()
    local function Reason(env, name)
        local last = nil
        env.GameTooltip = { SetOwner = function() end, Show = function() end, Hide = function() end,
            SetText = function() end, AddLine = function(_, text) last = text end }
        Control(env, name).scripts.OnEnter(Control(env, name))
        return last
    end
    local NAMES_ON_PAGE = { "Light", "LightUnderInput", "LightBackInput" }
    local function On(env)
        local on = {}
        for i, name in ipairs(NAMES_ON_PAGE) do on[i] = Control(env, name).isOn end
        return on
    end
    local ns, env = LoadLight()
    H.same(On(env), { true, true, true }, "learned")
    H.eq(Control(env, "Light").checked, true, "on by default")
    H.same({ Control(env, "LightUnderInput").shownText, Control(env, "LightBackInput").shownText }, { "35", "55" }, "the limits")
    ns.SetOption("wrathHelper.lightUnder", 70)
    H.eq(Control(env, "LightBackInput").shownText, "71", "always above the first one")
    H.eq(ns.GetDB().wrathHelper.lightBack, 55, "the saved number is kept")
    ns.SetOption("wrathHelper.light", false)
    H.same(On(env), { true, false, false }, "switched off")
    H.eq(Reason(env, "LightBackInput"), "Needs \"Prefer Seal of Light at low health\".", "why")
    ResetCard(env)
    H.same({ ns.GetDB().wrathHelper.light, ns.GetDB().wrathHelper.lightUnder }, { true, 35 }, "Reset to default")

    ns, env = LoadLight(function(other) other.known[LIGHT] = nil end)
    H.same(On(env), { false, false, false }, "not learned")
    for _, name in ipairs(NAMES_ON_PAGE) do
        H.eq(Reason(env, name), "Your character has not learned Seal of Light yet. A Paladin can from level 30 on.", name)
    end
    env.known[LIGHT] = true
    env.FireEvent("SPELLS_CHANGED")
    H.same(On(env), { true, true, true }, "learned, without a /reload")
end)

H.test("low health in /fst debug: in use or why not, the limit that counts now, whether the client answers (FRV-1206)", function()
    local function Has(env, parts, what)
        local text = DebugText(env)
        H.eq(text:find("hiddenAlpha", 1, true) or text:find("table:", 1, true), nil, what .. ": nothing hidden is printed")
        for _, part in ipairs(parts) do
            H.eq(text:find(part, 1, true) ~= nil, true, what .. ": " .. part .. " in " .. text)
        end
    end
    local ns, env, Health, Mana = LoadLight()
    Fight(env, true)
    Has(env, { "in use, now under 35% of your health (Seal of Light is not up), enough mana for it",
        "the client answers", "next: Cast Seal of Righteousness; at low health: Cast Seal of Light" }, "not up")
    Health(20)
    CastSeal(env, LIGHT)
    Mana(50)
    Has(env, { "in use, now until 55% of your health (Seal of Light is up), not enough mana for it",
        "at low health: Keep hitting for health" }, "up")
    ns.SetOption("wrathHelper.light", false)
    Has(env, { "not used. The Unsealed Wrath text or" }, "off")
    _, env = LoadLight(function(other) other.known[LIGHT] = nil end)
    Has(env, { "not used. Your character has not learned Seal of Light" }, "not learned")
end)

H.test("3 stacks of Wisdom at low mana: counted in the text, released with the damage seal while there is mana for it (FRV-1252)", function()
    for _, isHidden in ipairs({ false, true }) do
        local _, env, Health, Mana = LoadLight(function(env) env.hidesMana = isHidden end, true)
        Fight(env, true)
        Mana(231)
        CastSeal(env, WISDOM)
        H.eq(FullHelper(env), "Keep hitting for mana 0/3", "it is up")
        Swing(env, "WOUND")
        H.eq(FullHelper(env), "Keep hitting for mana 1/3 (15 seconds left)", "the first hit")
        Swing(env, "WOUND")
        Swing(env, "DODGE")
        H.eq(Seen(env), "Keep hitting for mana 2/3", "a dodge adds none")
        Swing(env, "WOUND")
        H.eq(Seen(env), R, "3 stacks, the mana is still low")
        Mana(107)
        H.eq(Seen(env), "Keep hitting for mana 3/3", "not enough for the damage seal")
        Mana(231)
        H.eq(Seen(env), R, "enough")
        Health(20)
        H.eq(Seen(env), L, "low health too")
        Health(90)
        CastSeal(env, RIGHTEOUSNESS)
        H.eq(Seen(env), "Keep hitting 0/3", "paid for")
        for stacks = 1, 2 do
            Swing(env, "WOUND")
            H.eq(Seen(env), "Keep hitting " .. stacks .. "/3", "the damage seal's own")
        end
        Swing(env, "WOUND")
        H.eq(Seen(env), "Cast Seal of Wisdom", "still low")
    end
end)

H.test("3 stacks of Light at low health: one text, the same seal at any health, Seal of Wisdom at low mana (FRV-1252)", function()
    local ns, env, Health, Mana = LoadLight(nil, true)
    Fight(env, true)
    Health(20)
    CastSeal(env, LIGHT)
    Swing(env, "WOUND")
    Swing(env, "WOUND")
    H.eq(Seen(env), "Keep hitting for health 2/3", "counted")
    Swing(env, "WOUND")
    for _, percent in ipairs({ 20, 54, 55, 90, 20 }) do
        Health(percent)
        local text, icon = Seen(env)
        H.eq(text .. " " .. icon, R .. " icon" .. RIGHTEOUSNESS, percent .. "%")
    end
    H.eq(env.ForeverSpellTimersSealHelper.lowHealth.holder:IsShown(), false, "one text")
    Mana(200)
    H.eq(Seen(env), "Cast Seal of Wisdom", "low mana too")
    CastSeal(env, WISDOM)
    H.eq(Seen(env), "Hit to release 3", "Light's stacks")
    Mana(2000)
    CastSeal(env, LIGHT)
    ns.SetOption("wrathHelper.consumeLight", false)
    H.eq(Seen(env), "Keep hitting for health", "switched off in the fight")
end)

H.test("the stacks of Wisdom and Light are read from their Echo buffs where the client shows them (FRV-1252)", function()
    for seal, echo in pairs({ [WISDOM] = 1328206, [LIGHT] = 1328198 }) do
        local ns, env = LoadLight(nil, true)
        local asked = {}
        env.C_UnitAuras.GetPlayerAuraBySpellID = function(spellID)
            asked[spellID] = true
            return spellID == echo and { applications = 2, expirationTime = env.clock + 12 } or nil
        end
        env.C_Secrets.ShouldSpellAuraBeSecret = function() return false end
        env.FireEvent("UNIT_AURA", "player")
        H.same(ns.GetSealStacks(), { [ns.SealKey(seal)] = 2 }, "seal " .. seal)
        H.eq(asked[1311704], true, "beside the damage seals'")
    end
end)

H.test("Prefer to consume stacks on the settings page: on by default, greyed without the setting above it, reset (FRV-1252)", function()
    local ns, env = LoadLight(nil, true)
    local last = nil
    env.GameTooltip = { SetOwner = function() end, Show = function() end, Hide = function() end, SetText = function() end,
        AddLine = function(_, text) last = text end }
    for name, case in pairs({
        ConsumeWisdom = { "consumeWisdom", "wisdom", "Prefer to consume stacks of Wisdom", "Needs \"Prefer Seal of Wisdom when out of mana\"." },
        ConsumeLight = { "consumeLight", "light", "Prefer to consume stacks of Light", "Needs \"Prefer Seal of Light at low health\"." }
    }) do
        local control = Control(env, name)
        H.same({ control.checked, control.isOn }, { true, true }, name .. ": on by default")
        ns.SetOption("wrathHelper." .. case[2], false)
        H.eq(Control(env, name).isOn, false, name .. ": greyed")
        control.scripts.OnEnter(control)
        H.eq(last, case[4], name .. ": why")
        ns.SetOption("wrathHelper." .. case[2], true)
        ns.SetOption("wrathHelper." .. case[1], false)
        H.eq(Control(env, name).checked, false, name .. ": off")
        ResetCard(env)
        H.eq(ns.GetDB().wrathHelper[case[1]], true, name .. ": Reset to default")
    end
end)

end
TestLowHealth()

--------------------------------------------------------------------------------
-- The Warrior's (FRV-987) and the Druid's reminders (FRV-990)
--------------------------------------------------------------------------------

-- In a function of their own: Lua 5.1 allows 200 local variables in one, and this file has nearly as many
local function TestWarriorAndDruid()

local BATTLE_SHOUT, MARK, THORNS, CAT, BEAR, MOONKIN = 6673, 1126, 467, 768, 5487, 24858
NAMES[BATTLE_SHOUT], NAMES[MARK], NAMES[THORNS], NAMES[CAT] = "Battle Shout", "Mark of the Wild", "Thorns", "Cat Form"
NAMES[BEAR], NAMES[MOONKIN] = "Bear Form", "Moonkin Form"
local NO_SHIELD, TO_BERSERKER = "You don't have a shield equipped", "Switch to Berserker Stance"

-- A Warrior with these points in Arms, Fury and Protection and all stances, with Battle Shout off; active: his stance
local function LoadWarrior(talents, active, prepare)
    local ns, env = LoadReminders({ reminders = { show = { warriorBattleShout = false } } }, function(env)
        env.known = { [BATTLE] = true, [DEFENSIVE] = true, [BERSERKER] = true, [BATTLE_SHOUT] = true }
        env.forms = { { active == BATTLE, BATTLE }, { active == DEFENSIVE, DEFENSIVE }, { active == BERSERKER, BERSERKER } }
        env.talents = { talents }
        if prepare then prepare(env) end
    end, "WARRIOR")
    return ns, env
end

-- The shield goes on or off, and the client says so
local function Shield(env, isWorn)
    env.shield = isWorn
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 17, not isWorn)
    return Lines(env)
end

H.test("a tank: his shield put on in the fight, a two-hander while questing with Never, a hidden answer (FRV-987)", function()
    local ns, env = LoadWarrior({ 5, 5, 31 }, DEFENSIVE)
    H.same(Lines(env), {}, "out of a fight")
    Fight(env, true)
    H.same(Lines(env), { NO_SHIELD }, "none at the start")
    H.eq(select(2, LinesNow(env))[1].styled.icon.texture, "icon2565", "with an icon")
    H.same(Shield(env, true), {}, "put on")
    Stance(env, BATTLE)
    Pass(env, 5)
    H.same(LinesNow(env), { "Switch to Defensive Stance" }, "5 s in Battle Stance")
    H.same(Shield(env, false), { NO_SHIELD, "Switch to Defensive Stance" }, "both")
    ns.SetOption("reminders.options.warriorTank", "never")
    H.same(Lines(env), {}, "no tank now")
    ns.SetOption("reminders.options.warriorTank", "talents")
    Stance(env, DEFENSIVE)
    for _, answer in ipairs({ SECRET, "refused" }) do
        H.same(Shield(env, answer), {}, "not told: " .. tostring(answer))
        H.eq(DebugReminders(env):find("Shield in your off hand: ", 1, true) ~= nil, true, "/fst debug reminders prints it")
    end
    env.C_PaperDollInfo.OffhandHasShield = nil
    H.same(Shield(env, false), {}, "a client without the function")
end)

H.test("a damage dealer: Defensive Stance without a shield for 5 s, quiet with one, a dance and back (FRV-987)", function()
    local _, env = LoadWarrior({ 5, 31, 15 }, BERSERKER)
    Fight(env, true)
    Pass(env, 10)
    H.same(LinesNow(env), {}, "Berserker Stance, no shield")
    Stance(env, DEFENSIVE)
    Pass(env, 4)
    H.same(Stance(env, BERSERKER), {}, "a dance")
    Stance(env, DEFENSIVE)
    Pass(env, 4.75)
    H.same(LinesNow(env), {}, "4.75 s")
    Pass(env, 0.25)
    local texts, frames = LinesNow(env)
    H.same({ texts, frames[1].kind }, { { TO_BERSERKER }, "wrong" }, "5 s")
    H.same(Shield(env, true), {}, "a shield: he means it")
    Pass(env, 20)
    H.same(LinesNow(env), {}, "for as long as he wears it")
    H.same(Shield(env, false), {}, "taken off")
    Pass(env, 5)
    H.same(LinesNow(env), { TO_BERSERKER }, "5 s later")

    _, env = LoadWarrior({ 0, 0, 0 }, DEFENSIVE)
    Fight(env, true)
    Pass(env, 10)
    H.same(LinesNow(env), {}, "no spec: neither a tank's lines nor these")
end)

H.test("the Warrior's tab: what is not learned, the shared options, his samples, who reads the shield (FRV-987)", function()
    local ns, env = LoadReminders(nil, function(env) env.known = { [BATTLE] = true, [BATTLE_SHOUT] = true } end, "WARRIOR")
    Fight(env, true)
    Pass(env, 10)
    H.same(LinesNow(env), { "You don't have an active Battle Shout" }, "below level 10")
    local UNLEARNED = "Your character has not learned Defensive Stance yet."
    for _, key in ipairs({ "ReminderwarriorTankStance", "ReminderwarriorDamageStance" }) do
        H.eq(Tip(env, key)[4], UNLEARNED, key)
    end
    H.same({ ns.GetDB().reminders.options.warriorTank, ns.GetDB().reminders.options.warriorStanceDelay }, { "talents", 5 }, "options")
    Fight(env, false)
    env.SlashCmdList.FST("test")
    H.same(LinesNow(env), { "You don't have an active Battle Shout", "Switch to Defensive Stance",
        "Refresh your Battle Shout before it expires" }, "/fst test")

    _, env = LoadReminders()
    H.eq(env.shieldReads, nil, "a Paladin's reminders ask for no shield")
end)

-- A Druid with these points in Balance, Feral Combat and Restoration who knows these spells; no form is on
local function LoadDruid(talents, ...)
    local known = { ... }
    return LoadReminders(nil, function(env)
        env.known, env.talents, env.target = {}, { talents }, {}
        for _, spellID in ipairs(known) do env.known[spellID] = true end
        env.forms = { { false, BEAR }, { false, CAT }, { false, MOONKIN } }
    end, "DRUID")
end

H.test("a Druid: Mark of the Wild and Thorns cast in a fight, the form after 8 s, for a Feral and a Balance Druid (FRV-990)", function()
    local NO_MARK, NO_THORNS = "You don't have an active Mark of the Wild", "You don't have an active Thorns"
    local _, env = LoadDruid({ 5, 31, 0 }, MARK, THORNS, CAT, BEAR)
    Fight(env, true)
    env.FireEvent("PLAYER_TARGET_CHANGED")
    H.same(Lines(env), { NO_MARK, NO_THORNS }, "Feral")
    CastAt(env, MARK, "Tester")
    CastAt(env, THORNS, "Somebody")
    H.same(Lines(env), { NO_THORNS }, "Thorns on somebody else")
    CastAt(env, THORNS, "Tester")
    H.same(Stance(env, BEAR), {}, "in Bear Form")
    Stance(env, 0)
    Pass(env, 7.75)
    H.same(LinesNow(env), {}, "7.75 s to heal")
    Pass(env, 0.25)
    H.same(LinesNow(env), { "You are not in Bear Form" }, "8 s")
    H.same(Stance(env, CAT), {}, "Cat Form is as good")

    _, env = LoadDruid({ 31, 5, 0 }, MARK, THORNS, CAT, BEAR, MOONKIN)
    Fight(env, true)
    env.FireEvent("PLAYER_TARGET_CHANGED")
    Pass(env, 8)
    H.same(LinesNow(env), { NO_MARK, "You are not in Moonkin Form" }, "Balance")
    H.same(Stance(env, BEAR), { NO_MARK, "Switch to Moonkin Form" }, "in Bear Form")
    H.same(Stance(env, MOONKIN), { NO_MARK }, "in it")
end)

H.test("the Druid's tab: what is not learned, the options, his samples (FRV-990)", function()
    local ns, env = LoadDruid({ 0, 0, 0 }, MARK)
    H.eq(Tip(env, "ReminderdruidFeralForm")[4], "Your character has not learned Cat Form or Bear Form yet.", "no form")
    H.eq(Tip(env, "ReminderdruidMoonkinForm")[4], "Your character has not learned Moonkin Form yet.", "no talent")
    local options = ns.GetDB().reminders.options
    H.same({ options.druidThorns, options.druidFeralForm, options.druidFormDelay }, { "talents", "talents", 8 }, "the options")
    env.SlashCmdList.FST("test")
    H.same(LinesNow(env), { "You don't have an active Mark of the Wild", "Switch to Cat Form", "Refresh your Thorns before it expires" },
        "/fst test")
end)

end
TestWarriorAndDruid()

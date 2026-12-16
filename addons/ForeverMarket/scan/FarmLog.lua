local _, FM = ...

-- Farm log: what the mobs you kill really give you, for the Farm tab. Forever's client keeps the combat
-- log from AddOns, so kills come from two places:
--   * loot: every corpse you loot is a source of the loot window (GetLootSourceInfo gives its GUID, the
--     NPC ID is in it, and the coins and items per corpse)
--   * experience: "<mob> dies, you gain N experience" counts kills of mobs that left no loot
-- A skin is the loot window that follows your own Skinning cast (FRV-295): UNIT_SPELLCAST_SUCCEEDED of the player
-- with a Skinning spell, at most SKIN_WINDOW seconds before LOOT_READY (ForeverArtisan_Skinning waits 6). A corpse
-- opened again without that cast (loot left in it, a second LOOT_READY of one window) books nothing.
--
-- An elite's kill (QuestieDB's rank 1, FRV-298) counts apart: eliteKills and eliteActive; each kill's time since the
-- last kill of either kind goes to the clock of its own kind, so no time counts twice. The Farm tab's elite rows take
-- their pace from them, the other rows from kills and active, which no elite kill changes. A kill inside a dungeon or
-- raid (IsInInstance) is group play, where most mobs are elites: its loot is booked, no pace clock counts it.
--
-- R.farm = { mobs = { [npcID] = { n = name, z = zone, lv = level, l = corpses looted, k = kills by
--   experience, c = coins, s = skins, d = { [itemKey] = units }, sk = { [itemKey] = units } } },
--   names = { [mob name] = npcID }, active = seconds of farming, kills = kills (looted corpses) of mobs that are not
--   elites, last = time of the last of them, eliteActive, eliteKills, eliteLast = the same for elites (FRV-298; since
--   1.86 none of them counts a kill inside an instance),
--   skinRepair = the version of the one-time repair of the skins (FM.RepairFarmSkins) }

local type = type
local pairs = pairs
local tonumber = tonumber
local tostring = tostring
local string_match = string.match

local ACTIVE_GAP = 300 -- farming time: gaps between kills up to 5 minutes count
local SEEN_MAX = 400   -- remembered corpse GUIDs (a corpse opened again books nothing)
local SKIN_WINDOW = 2  -- seconds from the Skinning cast to its loot window: one server reply brings both, and a short
                       -- wait keeps a cast whose window never showed (auto loot) from taking a later corpse
local SKIN_REPAIR = 1  -- R.farm.skinRepair once the skins booked until 1.85.7 are cleared
FM.SKIN_REPAIR = SKIN_REPAIR -- the test of FRV-437 marks a bucket one above it

-- Skinning's spell IDs (ForeverArtisan_Skinning's list); a spell of the same name counts too
local SKIN_SPELLS = { [8613] = true, [8617] = true, [8618] = true, [10768] = true }

local seen = {} -- corpse GUID -> true (this session)
local seenOrder = {}

local function Farm()
    local r = FM.R()
    local farm = r.farm
    farm.mobs = farm.mobs or {}
    farm.names = farm.names or {}
    farm.active = farm.active or 0
    farm.kills = farm.kills or 0
    return farm
end

local function Zone()
    local zone = GetRealZoneText and GetRealZoneText() or nil
    return type(zone) == "string" and zone or "?"
end

local function NpcOfGUID(guid)
    if type(guid) ~= "string" or FM.IsSecret(guid) then return nil end
    local f = FM.Split(guid, "-")
    local kind, npc = f[1], f[6]
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    return npc and tonumber(npc) and npc or nil
end

local function Mob(npc)
    local farm = Farm()
    local mob = farm.mobs[npc]
    if not mob then
        mob = { l = 0, k = 0, c = 0, s = 0, d = {}, sk = {} }
        farm.mobs[npc] = mob
    end
    mob.z = Zone()
    if not mob.n and FM.QuestieNPC then
        local info = FM.QuestieNPC(tonumber(npc))
        if info and info.name then
            mob.n = info.name
            farm.names[info.name] = npc
            if info.minLevel then mob.lv = math.floor((info.minLevel + (info.maxLevel or info.minLevel)) / 2) end
            -- kills counted by experience before the first loot told the NPC ID
            if farm.pending and farm.pending[info.name] then
                mob.k = mob.k + farm.pending[info.name]
                farm.pending[info.name] = nil
            end
        end
    end
    return mob
end

-- Farming time: every kill extends it by the time since the last kill of either kind when that was less than 5
-- minutes ago; the gap goes to the clock of the kind killed now, so an elite's fight is the elites' time only and an
-- ordinary kill's the ordinary time only (FRV-298)
local function Activity(elite)
    local farm = Farm()
    local now = FM.Now()
    local prev = math.max(tonumber(farm.last) or 0, tonumber(farm.eliteLast) or 0)
    local activeKey = elite and "eliteActive" or "active"
    if prev > 0 and now - prev <= ACTIVE_GAP then
        farm[activeKey] = (farm[activeKey] or 0) + (now - prev)
    end
    farm[elite and "eliteLast" or "last"] = now
end

-- Whether an NPC is an elite: QuestieDB's rank 1 (FRV-298); remembered for the session once Questie answered (its
-- database may not be ready right after login), false without Questie
local eliteOf = {}
local function IsElite(npc)
    local known = eliteOf[npc]
    if known ~= nil then return known end
    local info = FM.QuestieNPC and FM.QuestieNPC(tonumber(npc))
    if not info then return false end
    eliteOf[npc] = info.rank == 1
    return eliteOf[npc]
end

local function Remember(guid)
    if seen[guid] then return true end
    seen[guid] = true
    seenOrder[#seenOrder + 1] = guid
    if #seenOrder > SEEN_MAX then
        seen[table.remove(seenOrder, 1)] = nil
    end
    return false
end

-- The skinning skill from ForeverArtisan: the highest of the character's entries (FM.ArtisanEntries in
-- core/Core.lua; since FRV-92 it can have two), the skill only grows
local function SkinningSkill()
    local skill = 0
    for _, data in ipairs(FM.ArtisanEntries and FM.ArtisanEntries(_G.ForeverArtisanSkinningDB) or {}) do
        local value = tonumber(data.skill) or 0
        if value > skill then skill = value end
    end
    return skill
end
FM.SkinningSkill = SkinningSkill

-- The player's last Skinning cast that no loot window took yet (GetTime()), nil when none
local skinCastAt

-- Whether a spell is Skinning: its ID in the list, or the name of Skinning (Forever may give it a new ID). A secret
-- spell ID cannot be compared: not a skin (docs/forever-api-notes.md, Spell casts)
local skinningName
local function IsSkinSpell(spellID)
    if FM.IsSecret(spellID) or type(spellID) ~= "number" then return false end
    if SKIN_SPELLS[spellID] then return true end
    local getName = C_Spell and C_Spell.GetSpellName
    if not getName then return false end
    if skinningName == nil then
        local name = getName(8613)
        skinningName = (type(name) == "string" and not FM.IsSecret(name)) and name or "Skinning"
    end
    local name = getName(spellID)
    return type(name) == "string" and not FM.IsSecret(name) and name == skinningName
end

local function OnSpellCast(unit, _, spellID)
    if FM.IsSecret(unit) or unit ~= "player" then return end
    if IsSkinSpell(spellID) then skinCastAt = GetTime() end
end

-- A Skinning cast in the last SKIN_WINDOW seconds that no loot window took yet
local function SkinCastPending()
    return skinCastAt ~= nil and GetTime() - skinCastAt <= SKIN_WINDOW
end

-- What one loot window gives: per corpse GUID { npc, coins, items }
local function ReadLoot(n)
    local corpses = {}
    for slot = 1, n do
        local slotType = GetLootSlotType and GetLootSlotType(slot)
        local link = GetLootSlotLink and GetLootSlotLink(slot)
        local key = FM.KeyFromLink(link)
        local sources = { GetLootSourceInfo(slot) }
        for i = 1, #sources, 2 do
            local guid, qty = sources[i], sources[i + 1]
            local npc = NpcOfGUID(guid)
            if npc and type(qty) == "number" then
                local c = corpses[guid]
                if not c then
                    c = { npc = npc, coins = 0, items = {} }
                    corpses[guid] = c
                end
                if slotType == 2 or (Enum and Enum.LootSlotType and slotType == Enum.LootSlotType.Money) then
                    c.coins = c.coins + qty
                elseif key then
                    c.items[key] = (c.items[key] or 0) + qty
                end
            end
        end
    end
    return corpses
end

-- One loot window. The first one after your Skinning cast is the skin's, whatever it holds, so the cast ends here (an
-- empty one, auto loot, takes it too): it is a skin when it holds one corpse without coins (skin loot has none), else
-- it is booked as any other. A corpse seen for the first time is a kill with its coins and items, one seen before
-- books nothing (opened again, or LOOT_READY once more)
local function OnLootReady()
    if not (GetNumLootItems and GetLootSourceInfo) then return end
    local pending = SkinCastPending()
    skinCastAt = nil -- one cast, one window
    local n = GetNumLootItems()
    if type(n) ~= "number" or n <= 0 then return end
    local corpses = ReadLoot(n)
    if next(corpses) == nil then return end
    local skinGuid
    if pending then
        local count = 0
        for guid in pairs(corpses) do skinGuid, count = guid, count + 1 end
        if count ~= 1 or corpses[skinGuid].coins > 0 then skinGuid = nil end
    end
    local farm = Farm()
    -- a dungeon's or raid's corpses: group play, no pace of the open world's Farm rows (FRV-298)
    local inInstance = IsInInstance and IsInInstance()
    if FM.IsSecret(inInstance) then inInstance = false end
    for guid, c in pairs(corpses) do
        local again = Remember(guid)
        -- what is booked this session, for the Farm tab (trade/Farm.lua FarmDataMoved)
        if guid == skinGuid or not again then FM.farmLooted = (FM.farmLooted or 0) + 1 end
        if guid == skinGuid then
            local mob = Mob(c.npc)
            mob.s = mob.s + 1
            for key, qty in pairs(c.items) do mob.sk[key] = (mob.sk[key] or 0) + qty end
        elseif not again then
            local mob = Mob(c.npc)
            mob.l = mob.l + 1
            mob.c = mob.c + c.coins
            for key, qty in pairs(c.items) do mob.d[key] = (mob.d[key] or 0) + qty end
            -- an elite's kill counts apart, so it changes no ordinary pace; an instance's kill neither (FRV-298)
            if inInstance == true then
                -- the loot above is booked, the kill counts in no pace
            elseif IsElite(c.npc) then
                farm.eliteKills = (farm.eliteKills or 0) + 1
                Activity(true)
            else
                farm.kills = farm.kills + 1
                Activity(false)
            end
        end
    end
end

-- "%s dies, you gain %d experience." -> a pattern for the mob name
local xpPattern
local function XPPattern()
    if xpPattern ~= nil then return xpPattern end
    local format = _G.COMBATLOG_XPGAIN_FIRSTPERSON
    if type(format) ~= "string" then
        xpPattern = false
        return false
    end
    local escaped = format:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    xpPattern = "^" .. escaped:gsub("%%%%s", "(.+)"):gsub("%%%%d", "%%d+")
    return xpPattern
end

local function OnXP(message)
    local pattern = XPPattern()
    if not pattern or type(message) ~= "string" or FM.IsSecret(message) then return end
    local name = string_match(message, pattern)
    if not name then return end
    local farm = Farm()
    local npc = farm.names[name]
    if npc then
        local mob = farm.mobs[npc]
        if mob then mob.k = mob.k + 1 end
    else
        -- not looted yet: keep the count by name until the first loot tells the NPC ID
        farm.pending = farm.pending or {}
        farm.pending[name] = (farm.pending[name] or 0) + 1
    end
end

FM.On("LOOT_READY", function()
    local ok, err = pcall(OnLootReady)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)

-- The player's own casts only: a frame of its own with the unit filter (FM.On registers for every unit)
local castFrame = CreateFrame("Frame")
pcall(castFrame.RegisterUnitEvent, castFrame, "UNIT_SPELLCAST_SUCCEEDED", "player")
castFrame:SetScript("OnEvent", function(_, _, ...)
    local ok, err = pcall(OnSpellCast, ...)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)

FM.On("CHAT_MSG_COMBAT_XP_GAIN", function(message)
    local ok, err = pcall(OnXP, message)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)

-- Kills of a mob: corpses looted, or more when experience or your skins of it said so (a corpse without loot opens no
-- loot window, FRV-664)
function FM.FarmKills(mob)
    return math.max(mob.l or 0, mob.k or 0, mob.s or 0)
end

-- Once per realm bucket (R.farm.skinRepair, FRV-295; FM.R in core/Core.lua): until 1.85.7 every later loot window
-- of a known corpse was booked as a skin, so a corpse opened again (loot left in it) or a second LOOT_READY counted
-- one more skin with its items (54% of the maintainer's skins on 2026-12-02). Those cannot be told from real
-- skins, so every mob's skins go (s = 0, sk = {}); ForeverArtisan's skinning log, which the Farm pass reads
-- first, holds the real ones. Kills, coins and drops (l, k, c, d) stay. Returns how many skins went
function FM.RepairFarmSkins(r)
    local farm = type(r) == "table" and r.farm
    if type(farm) ~= "table" or (type(farm.skinRepair) == "number" and farm.skinRepair >= SKIN_REPAIR) then return nil end
    farm.skinRepair = SKIN_REPAIR
    local skins, mobs = 0, 0
    for _, mob in pairs(type(farm.mobs) == "table" and farm.mobs or {}) do
        if type(mob) == "table" then
            local s = tonumber(mob.s) or 0
            if s > 0 or (type(mob.sk) == "table" and next(mob.sk) ~= nil) then
                skins, mobs = skins + s, mobs + 1
            end
            mob.s = 0
            mob.sk = {}
        end
    end
    if skins > 0 and C_Timer and FM.Print then
        C_Timer.After(5, function()
            FM.Print(string.format("Farm log repaired: %d skins of %d mobs cleared, most of them a corpse opened again. The Farm tab takes skins from ForeverArtisan's skinning log.",
                skins, mobs))
        end)
    end
    return skins
end

-- For the tests
FM.FarmLootReady = OnLootReady
FM.FarmSpellCast = OnSpellCast

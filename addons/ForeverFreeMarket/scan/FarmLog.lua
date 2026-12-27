local _, FM = ...

-- Farm log: what the mobs you kill really give you, for the Farm tab. Forever's client keeps the combat
-- log from AddOns, so kills come from three places:
--   * the kill event (FRV-696): PARTY_KILL with your or your pet's GUID as the attacker and a creature as the target, in
--     the open world only. It counts every kill, also one that left no loot at level 60, where no experience tells it
--   * loot: every corpse you loot is a source of the loot window (GetLootSourceInfo gives its GUID, the
--     NPC ID is in it, and the coins and items per corpse)
--   * experience: "<mob> dies, you gain N experience" counts kills of mobs that left no loot, where the event did not
-- One kill counts once: the event sets k one above the mob's kills so far (FM.FarmKills), so the corpse's loot or skin
-- only catches up with it; its experience message, which names the mob and no GUID, is matched to it by the name within
-- 2 seconds (TakeKill) and counts only when no event took it
--
-- The event also books where and how fast you kill (FRV-696): the kill and the seconds since the kill before it (at most
-- 5 minutes apart, as the pace below) go to the cell of a 50 x 50 grid over the map you stand on. An elite's keep their
-- times there too (FRV-703): how soon it stands at that place again.
-- A skin is the loot window that follows your own Skinning cast (FRV-295): UNIT_SPELLCAST_SUCCEEDED of the player
-- with a Skinning spell, at most SKIN_WINDOW seconds before LOOT_READY (ForeverArtisan_Skinning waits 6). A corpse
-- opened again without that cast (loot left in it, a second LOOT_READY of one window) books nothing.
--
-- An elite's kill (QuestieDB's rank 1, FRV-298) counts apart: eliteKills and eliteActive; each kill's time since the
-- last kill of either kind goes to the clock of its own kind, so no time counts twice. The Farm tab's elite rows take
-- their pace from them, the other rows from kills and active, which no elite kill changes. A kill inside a dungeon or
-- raid (IsInInstance) is group play, where most mobs are elites: its loot is booked, no pace clock counts it. What you loot
-- in a dungeon alone goes to the run log too (FRV-704, scan/RunLog.lua), its chests, veins and herbs with it.
--
-- R.farm = { mobs = { [npcID] = { n = name, z = zone, lv = level, el = true for an elite the kill event saw, l =
--   corpses looted, k = kills by the kill event or by experience, c = coins, s = skins, d = { [itemKey] = units },
--   sk = { [itemKey] = units } } },
--   names = { [mob name] = npcID }, active = seconds of farming, kills = kills (looted corpses) of mobs that are not
--   elites, last = time of the last of them, eliteActive, eliteKills, eliteLast = the same for elites (FRV-298; since
--   1.86 none of them counts a kill inside an instance),
--   cells = { [uiMapID] = { [cell] = { [npcID] = { k = kills, t = seconds, at = { the times of an elite's last 10 kills
--   there } } } } } (FRV-696, at since FRV-703; cell = row * 50 + column from the map's top left, 0 to 2499),
--   cellNames = { [uiMapID] = { [cell] = subzone } }, killLast = time of the last kill of the event,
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
local KILL_WINDOW = 2  -- seconds between the kill event and the experience message of one kill: one server reply
local TIMES_MAX = 10   -- an elite's kills a cell keeps the times of (FRV-703): Farm's routes need 5 gaps between them
local GRID = 50        -- the cells of a map per side (FRV-696): about 100 yards a cell on a large zone
FM.FARM_GRID = GRID    -- trade/FarmAreas.lua finds an area's cells with it (FRV-702)
local SKIN_REPAIR = 1  -- R.farm.skinRepair once the skins booked until 1.85.7 are cleared
FM.SKIN_REPAIR = SKIN_REPAIR -- the test of FRV-437 marks a bucket one above it

-- Skinning's spell IDs (ForeverArtisan_Skinning's list); a spell of the same name counts too
local SKIN_SPELLS = { [8613] = true, [8617] = true, [8618] = true, [10768] = true }

local seen = { order = {} }    -- corpses looted or skinned this session: GUID -> true, order = the GUIDs, oldest first
local counted = { order = {} } -- kills of the kill event, the same way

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

-- Whether a list (seen, counted) holds a GUID already; a new one joins it, the oldest beyond SEEN_MAX goes
local function Remember(list, guid)
    if list[guid] then return true end
    list[guid] = true
    list.order[#list.order + 1] = guid
    if #list.order > SEEN_MAX then
        list[table.remove(list.order, 1)] = nil
    end
    return false
end

local SKINNING_LINE = 393 -- Skinning's skill line

-- The skinning skill from ForeverArtisan: the highest of the character's entries (FM.ArtisanEntries in
-- core/Player.lua; since FRV-92 it can have two), the skill only grows. Without its Skinning module, or before it saved the
-- character, the client's own profession list (FM.GatherSkill, FRV-908)
local function SkinningSkill()
    local skill = 0
    for _, data in ipairs(FM.ArtisanEntries and FM.ArtisanEntries(_G.ForeverArtisanSkinningDB) or {}) do
        local value = tonumber(data.skill) or 0
        if value > skill then skill = value end
    end
    if skill == 0 and FM.GatherSkill then return FM.GatherSkill(SKINNING_LINE) end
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

-- The object ID of a GameObject's GUID (a chest, a vein, an herb); nil for any other or a secret one
local function ObjectOfGUID(guid)
    if type(guid) ~= "string" or FM.IsSecret(guid) then return nil end
    local f = FM.Split(guid, "-")
    return f[1] == "GameObject" and f[6] or nil
end

-- What one loot window gives: per corpse GUID { npc, coins, items }, and the same per object { object = its ID, ... }
local function ReadLoot(n)
    local corpses, objects = {}, {}
    for slot = 1, n do
        local slotType = GetLootSlotType and GetLootSlotType(slot)
        if FM.IsSecret(slotType) then slotType = nil end
        local link = GetLootSlotLink and GetLootSlotLink(slot)
        local key = not FM.IsSecret(link) and FM.KeyFromLink(link) or nil
        local sources = { GetLootSourceInfo(slot) }
        for i = 1, #sources, 2 do
            local guid, qty = sources[i], sources[i + 1]
            local npc = NpcOfGUID(guid)
            local object = not npc and ObjectOfGUID(guid) or nil
            if (npc or object) and not FM.IsSecret(qty) and type(qty) == "number" then
                local list = npc and corpses or objects
                local c = list[guid]
                if not c then
                    c = { npc = npc, object = object, coins = 0, items = {} }
                    list[guid] = c
                end
                if slotType == 2 or (Enum and Enum.LootSlotType and slotType == Enum.LootSlotType.Money) then
                    c.coins = c.coins + qty
                elseif key then
                    c.items[key] = (c.items[key] or 0) + qty
                end
            end
        end
    end
    return corpses, objects
end

-- One loot window. The first one after your Skinning cast is the skin's, whatever it holds, so the cast ends here (an
-- empty one, auto loot, takes it too): it is a skin when it holds one corpse without coins (skin loot has none), else
-- it is booked as any other. A corpse seen for the first time is a kill with its coins and items, one seen before
-- books nothing (opened again, or LOOT_READY once more). What it books goes to the run of a dungeon too, and what an
-- object held, which is none of the farm log's (FRV-704)
local function OnLootReady()
    if not (GetNumLootItems and GetLootSourceInfo) then return end
    local pending = SkinCastPending()
    skinCastAt = nil -- one cast, one window
    local n = GetNumLootItems()
    if FM.IsSecret(n) or type(n) ~= "number" or n <= 0 then return end
    local corpses, objects = ReadLoot(n)
    for guid, c in pairs(FM.RunObject and objects or {}) do FM.RunObject(guid, c.object, c.coins, c.items) end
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
        local again = Remember(seen, guid)
        -- what is booked this session, for the Farm tab (trade/Farm.lua FarmDataMoved)
        if guid == skinGuid or not again then
            FM.farmLooted = (FM.farmLooted or 0) + 1
            if FM.RunLoot then FM.RunLoot(c.coins, c.items) end
        end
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

-- "%s dies, you gain %d experience." -> a pattern for the mob name, up to the number: what follows it can be longer (a rested
-- bonus) or bend with it (Russian). The German client's text has positions (FRV-909)
local xpPattern
local function XPPattern()
    if xpPattern ~= nil then return xpPattern end
    local format = _G.COMBATLOG_XPGAIN_FIRSTPERSON
    local pattern = type(format) == "string" and FM.FormatPattern(format:match("^.-%%%d*%$?d") or format)
    xpPattern = pattern and pattern:sub(1, -2) or false -- without its "$"
    return xpPattern
end

-- Kills that only one of the kill event and the experience message has told so far, either can come first: { name (nil: a
-- mob of the event without a name, no Questie), known (a message's name that the farm log has an NPC ID for) }. Each
-- waits KILL_WINDOW seconds for the other to take it (TakeKill)
local byEvent, byXP = {}, {}

local function WaitForOther(list, kill, unclaimed)
    list[#list + 1] = kill
    C_Timer.After(KILL_WINDOW, function()
        for i, other in ipairs(list) do
            if other == kill then
                table.remove(list, i)
                if unclaimed then unclaimed() end
                return
            end
        end
    end)
end

-- Takes the kill of a name out of one of the two lists. Without one of that name, the first that may be it: an event's
-- mob without a name (no Questie) and a message whose name has no NPC ID yet. Returns whether there was one
local function TakeKill(list, name)
    local at
    for i, kill in ipairs(list) do
        if name ~= nil and kill.name == name then
            at = i
            break
        elseif not at and (kill.name == nil or (name == nil and not kill.known)) then
            at = i
        end
    end
    return at ~= nil and table.remove(list, at) ~= nil
end

-- A kill that only experience told (a group's kill, one inside an instance)
local function CountXP(name)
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

local function OnXP(message)
    local pattern = XPPattern()
    if not pattern or type(message) ~= "string" or FM.IsSecret(message) then return end
    local name = string_match(message, pattern)
    if not name or TakeKill(byEvent, name) then return end -- the kill event counted it (FRV-696)
    WaitForOther(byXP, { name = name, known = Farm().names[name] ~= nil }, function() CountXP(name) end)
end

-- Whether a GUID that is not secret is yours or your pet's
local function IsMine(guid)
    for _, unit in ipairs({ "player", "pet" }) do
        local own = UnitGUID and UnitGUID(unit)
        if not FM.IsSecret(own) and own ~= nil and own == guid then return true end
    end
    return false
end

-- The cell of a place on a map, x and y in tenths of a percent as FM.GatherWhere gives them
function FM.FarmCell(x, y)
    local size = 1000 / GRID
    return math.min(GRID - 1, math.floor(y / size)) * GRID + math.min(GRID - 1, math.floor(x / size))
end

-- Books one kill of the event where you stand: the kill, the seconds since the one before it (more than 5 minutes: none,
-- as Activity), for an elite when it was (FRV-703: its last 10 kills there), and the subzone's name. A place the client
-- does not tell books nothing; the clock moves all the same
local function BookPlace(npc, elite)
    local farm = Farm()
    local now = FM.Now()
    local gap = now - (tonumber(farm.killLast) or 0)
    farm.killLast = now
    if gap < 0 or gap > ACTIVE_GAP then gap = 0 end
    local map, x, y
    if FM.GatherWhere then map, x, y = FM.GatherWhere() end -- none of them secret (scan/GatherLog.lua)
    if not (map and x and y) then return end
    local cell = FM.FarmCell(x, y)
    farm.cells = farm.cells or {}
    local cells = farm.cells[map] or {}
    farm.cells[map] = cells
    cells[cell] = cells[cell] or {}
    local entry = cells[cell][npc] or { k = 0, t = 0 }
    cells[cell][npc] = entry
    entry.k, entry.t = entry.k + 1, entry.t + gap
    if elite then
        entry.at = type(entry.at) == "table" and entry.at or {}
        entry.at[#entry.at + 1] = now
        while #entry.at > TIMES_MAX do table.remove(entry.at, 1) end
    end
    local subzone = GetSubZoneText and GetSubZoneText()
    if not FM.IsSecret(subzone) and type(subzone) == "string" and subzone ~= "" then
        farm.cellNames = farm.cellNames or {}
        farm.cellNames[map] = farm.cellNames[map] or {}
        farm.cellNames[map][cell] = subzone
    end
end

-- PARTY_KILL (FRV-696): a kill of yours or your pet's. Both GUIDs can be secret (SecretWhenUnitIdentityRestricted) and
-- nothing is booked inside an instance, so loot and experience alone count there, as before
local function OnPartyKill(attacker, target)
    if FM.IsSecret(attacker) or FM.IsSecret(target) or type(attacker) ~= "string" then return end
    local inInstance = IsInInstance and IsInInstance()
    if FM.IsSecret(inInstance) or inInstance then return end
    local npc = NpcOfGUID(target)
    if not npc or not IsMine(attacker) or Remember(counted, target) then return end
    local mob = Mob(npc)
    mob.k = FM.FarmKills(mob) + 1
    if not TakeKill(byXP, mob.n) then WaitForOther(byEvent, { name = mob.n }) end
    local elite = IsElite(npc)
    if elite then mob.el = true end
    FM.farmLooted = (FM.farmLooted or 0) + 1 -- new data for the Farm tab, as a corpse looted
    BookPlace(npc, elite)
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

FM.On("PARTY_KILL", function(attacker, target)
    local ok, err = pcall(OnPartyKill, attacker, target)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)

FM.On("CHAT_MSG_COMBAT_XP_GAIN", function(message)
    local ok, err = pcall(OnXP, message)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end)

-- Kills of a mob: corpses looted, or more when the kill event, experience or your skins of it said so (a corpse without
-- loot opens no loot window, FRV-664, FRV-696)
function FM.FarmKills(mob)
    return math.max(mob.l or 0, mob.k or 0, mob.s or 0)
end

-- Once per realm bucket (R.farm.skinRepair, FRV-295; FM.R in core/Realm.lua): until 1.85.7 every later loot window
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
FM.FarmPartyKill = OnPartyKill
FM.FarmXP = OnXP

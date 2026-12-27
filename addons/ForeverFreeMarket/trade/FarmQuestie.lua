local _, FM = ...

-- Farm's reads of the Questie AddOn (out of trade/Farm.lua, which takes them from FM.FarmQuestie): its modules, the NPCs it
-- knows and one field of them, what drops an item, and whether it has read its data yet

local type = type
local pairs = pairs

local Q = {}
FM.FarmQuestie = Q

local function Questie(module)
    local loader = _G.QuestieLoader
    if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then return nil end
    local ok, m = pcall(loader.ImportModule, loader, module)
    return ok and type(m) == "table" and m or nil
end

function FM.QuestieNPC(id)
    local db = Questie("QuestieDB")
    if not (db and db.GetNPC and id) then return nil end
    local ok, npc = pcall(db.GetNPC, db, id)
    return ok and type(npc) == "table" and npc or nil
end

-- The IDs of every NPC Questie knows, and true; an empty list and false in a Questie without that list
local function NpcIds()
    local db, ids = Questie("QuestieDB"), {}
    if not (db and type(db.NPCPointers) == "table") then return ids, false end
    for id in pairs(db.NPCPointers) do
        if type(id) == "number" then ids[#ids + 1] = id end
    end
    return ids, #ids > 0
end

-- Whether Questie has read what the pass needs: in the seconds after a login it reads its NPCs first and the drop table
-- some steps later. Once it calls itself ready (Questie.API.isReady) a table still missing stays missing
local function QuestieReady()
    local db, drops = Questie("QuestieDB"), Questie("DropDB")
    if not (db and type(db.NPCPointers) == "table" and next(db.NPCPointers) ~= nil) then return false end
    if drops and type(drops.tableWowhead) == "table" then return true end
    local questie = _G.Questie
    local api = type(questie) == "table" and questie.API
    return type(api) == "table" and api.isReady == true
end

-- One field of an NPC, without Questie making a whole object of it: thousands are asked for their level alone
local function NpcField(id, field)
    local db = Questie("QuestieDB")
    if db and db.QueryNPCSingle then
        local ok, value = pcall(db.QueryNPCSingle, id, field)
        if ok then return value end
        return nil
    end
    local npc = FM.QuestieNPC(id)
    return npc and npc[field]
end

-- The NPCs QuestieDB names as dropping an item (its npcDrops; FRV-300 reads Fel Leather's), an empty list without it
local function ItemDropNPCs(itemId)
    local db = Questie("QuestieDB")
    if not (db and db.QueryItemSingle) then return {} end
    local ok, list = pcall(db.QueryItemSingle, itemId, "npcDrops")
    return ok and type(list) == "table" and list or {}
end

Q.Questie, Q.NpcIds, Q.QuestieReady, Q.NpcField, Q.ItemDropNPCs = Questie, NpcIds, QuestieReady, NpcField, ItemDropNPCs

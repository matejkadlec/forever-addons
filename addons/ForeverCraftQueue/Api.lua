local _, ns = ...

-- What other AddOns may use (FRV-647; Forever Free Market adds its picks with it): the global ForeverCraftQueueAPI. It
-- prints nothing, the caller says what it did. version goes up when a function is added or changes; one that is here
-- keeps its meaning. 2 (FRV-1306): SetRecipe takes a recipe that is not learned yet.
--   IsEnabled(): whether the AddOn is on
--   SetRecipe(info, count, beforeID): count crafts of a recipe in this character's queue: a new row at the end, or the
--     recipe's row set to count, never added on top. info = { recipeID, name, icon, skillLine (the profession's base
--     skill line), profession (its name), reagents = { { itemID, need (per craft), name }, ... } }; no profession window
--     is needed. Of one you have not learned also learned = false and, when known, needSkill (the skill it needs) and
--     where (where to get it, a short text): its row says so, is passed over and becomes a normal one once you learn it.
--     beforeID: a queued recipe this one is a material of, its row goes right before it. Returns true, the
--     row's count and its count before (nil: a new row), or false and why: "off" or "invalid"
--   GetCount(recipeID): the crafts left of a queued recipe, nil when it is not queued
--   GetQueue(): the queue in its order, { { recipeID, name, count, skillLine, profession }, ... }, a copy
--   OpenProfession(skillLine): opens that profession's window from a click or a key; true when it is open for your own
--     crafting already or the game took the call

local ipairs = ipairs
local pcall = pcall

local API = { version = 2 }

function API.IsEnabled()
    return ns.IsEnabled() and true or false
end

function API.SetRecipe(info, count, beforeID)
    if not ns.IsEnabled() then
        return false, "off"
    end
    local row, before = ns.PutRecipe(info, count, beforeID)
    if not row then
        return false, "invalid"
    end
    return true, row.count, before
end

function API.GetCount(recipeID)
    local queue = ns.Queue()
    local index = ns.FindRow(queue, recipeID)
    return index and queue[index].count or nil
end

function API.GetQueue()
    local list = {}
    for index, row in ipairs(ns.Queue()) do
        list[index] = { recipeID = row.recipeID, name = row.name, count = row.count, skillLine = row.skillLine,
            profession = row.profession }
    end
    return list
end

function API.OpenProfession(skillLine)
    if not ns.IsPositiveInteger(skillLine) then
        return false
    end
    if ns.OpenSkillLine() == skillLine then
        return true
    end
    local api = C_TradeSkillUI
    if not (api and api.OpenTradeSkill) then
        return false
    end
    local ok, opened = pcall(api.OpenTradeSkill, skillLine)
    return ok and opened ~= false
end

ForeverCraftQueueAPI = API

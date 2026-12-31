local _, FM = ...

-- What the client says of an item it has not loaded (FRV-1216). The game's client answers such a question with nothing,
-- loads the item, says so with an event, and drops it again within seconds (docs/forever-api-notes.md, Item data). So a
-- question's answer is read in the event itself and kept; asked again by the next plan, it would be nothing again.
--   * FM.AwaitAnswer: a question put to the client; its answer is read when it comes. "Nothing there" is an answer too:
--     FM.Answered says it is not to be asked again this session
--   * FM.itemsVersion rises when an answer told something the marketplace's rows did not have: a new plan computes them
--     again (FM.RowsSignature, FRV-565)
--   * FM.LoadItemData: every request for an item's data goes out here (C_Item.RequestLoadItemDataByID), so the Auction House
--     logs can say how many there were (FM.ItemsAsked, FRV-1266)
--   * FM.ItemFacts: an item's vendor price and stack size, kept in the saved data (R.facts), so an item is asked for once
--     per build of the client
--
-- R.facts      [key] = "sell:stack"  what a vendor pays for one unit (0 = nothing) and how many of it stack, as the client
--              last told (either part empty while unknown; FRV-216)
-- R.factsBuild the client's build the facts are known from
-- R.factsOld   { [key] = true } the facts told by an earlier build: each stands until the client is asked once more

local type = type
local ipairs = ipairs
local pairs = pairs
local next = next
local pcall = pcall
local tonumber = tonumber
local tostring = tostring
local table_remove = table.remove

local TRIES = 3 -- events that said an item is there while the client still did not have it: then it has no answer

FM.itemsVersion = 0

---------------------------------------------------------------- asking for an item

-- How often something happened in the last seconds: Add() each time, Count() tells
function FM.RecentCounter(seconds)
    local list = {} -- { at = GetTime(), n = how often in that frame }, oldest first
    local function Drop(now)
        while list[1] and now - list[1].at >= seconds do table_remove(list, 1) end
    end
    return {
        Add = function()
            local now = GetTime()
            Drop(now)
            local last = list[#list]
            if last and last.at == now then last.n = last.n + 1 else list[#list + 1] = { at = now, n = 1 } end
        end,
        Count = function()
            Drop(GetTime())
            local n = 0
            for _, e in ipairs(list) do n = n + e.n end
            return n
        end,
    }
end

local asked = FM.RecentCounter(10)

-- Asks the client to load an item's data; false when it cannot be asked
function FM.LoadItemData(itemID)
    local load = C_Item and C_Item.RequestLoadItemDataByID
    if not (load and itemID) then return false end
    asked.Add()
    return (pcall(load, itemID))
end

-- How many items were asked for in the last 10 s
function FM.ItemsAsked()
    return asked.Count()
end

---------------------------------------------------------------- the answers

local waiting = {}  -- [itemID] = { [read] = { [arg] = { tries, had } } }
local answered = {} -- [itemID] = { [read] = { [arg] = true } }, this session

-- The entry of a question in one of the two tables
local function Entry(list, id, read, arg)
    local ofItem = list[id]
    local ofRead = ofItem and ofItem[read]
    return ofRead and ofRead[arg]
end

local function SetEntry(list, id, read, arg, value)
    local ofItem = list[id]
    if not ofItem then
        ofItem = {}
        list[id] = ofItem
    end
    local ofRead = ofItem[read]
    if not ofRead then
        ofRead = {}
        ofItem[read] = ofRead
    end
    ofRead[arg] = value
end

-- The client was asked for an item (by the call that found nothing, or RequestLoadItemDataByID): read(id, arg, had) is
-- called when its data came. It returns true when it told something the rows lacked, false when there is nothing (new),
-- nil when the client still does not have the item. had: what was known when it was asked first
function FM.AwaitAnswer(id, read, arg, had)
    id = tonumber(id)
    arg = arg or ""
    if not id or Entry(waiting, id, read, arg) then return end
    SetEntry(waiting, id, read, arg, { 0, had })
end

-- Whether the client answered this question this session: it is not asked again
function FM.Answered(id, read, arg)
    return Entry(answered, tonumber(id) or 0, read, arg or "") == true
end

-- An item's data came, or the client says there is none (success false). Up to 690 come in one frame, so only what was
-- asked of the item is read here
local function OnAnswer(itemID, success)
    if type(itemID) ~= "number" or FM.IsSecret(itemID) or not waiting[itemID] then return end
    local asked, told = waiting[itemID], false
    waiting[itemID] = nil
    for read, args in pairs(asked) do
        for arg, question in pairs(args) do
            local answer = false
            if success ~= false then answer = read(itemID, arg, question[2]) end
            question[1] = question[1] + 1
            if answer == nil and question[1] < TRIES then
                SetEntry(waiting, itemID, read, arg, question)
            else
                SetEntry(answered, itemID, read, arg, true)
                told = told or answer == true
            end
        end
    end
    if told then FM.itemsVersion = FM.itemsVersion + 1 end
end
FM.On("GET_ITEM_INFO_RECEIVED", OnAnswer)
FM.On("ITEM_DATA_LOAD_RESULT", OnAnswer)

---------------------------------------------------------------- vendor price and stack size

local function IsNumber(v)
    return not FM.IsSecret(v) and type(v) == "number"
end

-- The client's version and build, "" without them
function FM.ClientBuild()
    if type(GetBuildInfo) ~= "function" then return "" end
    local version, build = GetBuildInfo()
    return tostring(version) .. "." .. tostring(build)
end

local checked = setmetatable({}, { __mode = "k" }) -- the buckets whose build was compared this session

-- The realm's facts. Those another build of the client told are marked once: each is asked for again when it is needed
local function Facts(r)
    if type(r.facts) ~= "table" then r.facts = {} end
    if checked[r] then return r.facts end
    checked[r] = true
    local build = FM.ClientBuild()
    if build ~= "" and r.factsBuild ~= build then
        r.factsBuild = build
        local old = {}
        for key in pairs(r.facts) do old[key] = true end
        r.factsOld = next(old) and old or nil
    end
    return r.facts
end

-- An item's vendor price and stack size as saved (nil each while unknown), and true while an earlier build told them
function FM.SavedFacts(key)
    local r = FM.R()
    local saved = Facts(r)[key]
    if type(saved) ~= "string" then return nil, nil, false end
    local sell, stack = saved:match("^(%d*):(%d*)$")
    return tonumber(sell), tonumber(stack), type(r.factsOld) == "table" and r.factsOld[key] == true
end

-- How many of an item stack, by the client; nil while it does not have the item (this question loads nothing)
local function StackSize(id)
    local getStack = C_Item and C_Item.GetItemMaxStackSizeByID
    if not getStack then return nil end
    local ok, n = pcall(getStack, id)
    return ok and IsNumber(n) and n > 0 and n or nil
end

-- Asks the client and saves what it says; returns whether it has the item loaded
local function TakeFacts(key, id)
    local r = FM.R()
    local facts = Facts(r)
    local sell, stack = FM.SavedFacts(key)
    local loaded, size = false, StackSize(id)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if getInfo then
        local ok, name, _, _, _, _, _, _, n, _, _, price = pcall(getInfo, id)
        loaded = ok and name ~= nil
        if ok and IsNumber(price) then sell = price end
        if ok and not size and IsNumber(n) and n > 0 then size = n end
    end
    stack = size or stack
    local text = (sell and tostring(sell) or "") .. ":" .. (stack and tostring(stack) or "")
    if text ~= ":" and text ~= facts[key] then facts[key] = text end
    if loaded and type(r.factsOld) == "table" and r.factsOld[key] then
        r.factsOld[key] = nil
        if not next(r.factsOld) then r.factsOld = nil end
    end
    return loaded
end

-- The answer of an item's facts: news when they are no longer what the rows had
local function FactsCame(id, key, had)
    if not TakeFacts(key, id) then return nil end
    return (FM.R().facts[key] or "") ~= had
end

-- An item's vendor price and stack size (nil each while unknown). The client is asked only for what is not known, or
-- known from an earlier build; one that had no answer is looked at again only while the client has the item. Third:
-- whether its answer is still to come
function FM.ItemFacts(key, id)
    local sell, stack, old = FM.SavedFacts(key)
    if not id or (sell and stack and not old) then return sell, stack, false end
    if FM.Answered(id, FactsCame, key) and not StackSize(id) then return sell, stack, false end
    local had = FM.R().facts[key] or ""
    local loaded = TakeFacts(key, id)
    if not loaded then FM.AwaitAnswer(id, FactsCame, key, had) end
    sell, stack = FM.SavedFacts(key)
    return sell, stack, not loaded
end

local _, ns = ...

-- The items' names (FRV-1253), the one place every text gets them from. The client does not have an item's name until it
-- has loaded the item, and it drops loaded items again (docs/forever-api-notes.md, The client forgets an item). So a name
-- is read when the client answers and then kept, with its quality and link, for the session and in the saved data
-- (ns.SavedNames). What is not known is asked for, a few times, and who shows names is told when they came.

local L = ns.L
local COLOR = ns.COLOR
local IsSecret = ns.IsSecret

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local string_format = string.format
local CreateFrame = CreateFrame
local C_Timer = C_Timer

-- Seconds between two asks for an item, and how many there are before it counts as one the game does not have
local ASK_AGAIN, ASKS = 5, 3
-- Seconds the names of one burst are waited for before they are shown
local TELL_AFTER = 0.2

local LOADING = COLOR.GREY .. L.ITEM_LOADING .. "|r"

-- [item] = true: the client told its name in this session; [item] = how often it was asked for in this session;
-- [item] = true: given up
local fresh, asks, gone = {}, {}, {}
local names

-- { [item] = { name, quality, link } }, the saved ones
local function Names()
    if not names then
        local store = ns.GetStore()
        if not store then
            return {}
        end
        names = ns.SavedNames(store, ns.Ask(GetLocale))
    end
    return names
end

--------------------------------------------------------------------------------
-- Who shows names
--------------------------------------------------------------------------------

local listeners = {}
local telling = false

-- Call listener() after names came (or were given up) that somebody asked for before, once for a burst of them
function ns.OnNames(listener)
    listeners[#listeners + 1] = listener
end

local function TellSoon()
    if not telling then
        telling = true
        C_Timer.After(TELL_AFTER, function()
            telling = false
            for _, listener in ipairs(listeners) do
                listener()
            end
        end)
    end
end

--------------------------------------------------------------------------------
-- Reading and asking
--------------------------------------------------------------------------------

-- Read an item from the client and keep it; nil while the client does not have it. The question itself makes the client
-- load it, and the answer comes with an event: so reading is also asking
local function Read(id)
    local ok, name, link, quality = pcall(C_Item and C_Item.GetItemInfo, id)
    if not ok or IsSecret(name) or type(name) ~= "string" or name == "" then
        return nil
    end
    link = not IsSecret(link) and type(link) == "string" and link or nil
    local all = Names()
    local last = all[id]
    local item = { name = name, quality = ns.Number(quality), link = link or last and last.link }
    fresh[id], all[id] = true, item
    if asks[id] and not (last and last.name == item.name and last.quality == item.quality) then
        TellSoon()
    end
    return item
end
ns.ReadItem = Read

local waiting = false
local AskAgain

local function AskAgainLater()
    if not waiting then
        waiting = true
        C_Timer.After(ASK_AGAIN, AskAgain)
    end
end

-- What was asked for and has not come: asked once more, or given up
AskAgain = function()
    waiting = false
    for id, count in pairs(asks) do
        if not (Names()[id] or gone[id] or Read(id)) then
            if count >= ASKS then
                gone[id] = true
                TellSoon()
            else
                asks[id] = count + 1
                AskAgainLater()
            end
        end
    end
end

-- An item's { name, quality, link }, nil while it is not known: then it is asked for. A saved one is read anew once a
-- session, since a patch can change it
function ns.KnownItem(id)
    local item = Names()[id]
    if fresh[id] or asks[id] then
        return item
    end
    local now = Read(id)
    if now then
        return now
    end
    asks[id] = 1
    if not item then
        AskAgainLater()
    end
    return item
end

-- Whether an item's name is still to come
function ns.IsNameLoading(id)
    return not ns.KnownItem(id) and not gone[id]
end

local loadedFor

-- Ask for what a character's plan can name, once a session: its rewards, the seals and its picks
function ns.LoadNames(class, faction)
    if not (class and faction) or loadedFor == class .. faction then
        return
    end
    loadedFor = class .. faction
    for id in pairs(ns.ITEMS) do
        if ns.IsForClass(id, class, faction) then
            ns.KnownItem(id)
        end
    end
    for _, seal in pairs(ns.SEALS) do
        ns.KnownItem(seal.item)
    end
    for _, id in ipairs(ns.PicksOf(class, faction)) do
        ns.KnownItem(id)
    end
end

-- [item] = how often it came and could not be read
local unread = {}

-- Read an item at once when it has come: the client may have dropped it a moment later. Hundreds can come in one frame.
-- Not one the game says it does not have, nor again and again one that cannot be read: reading asks for it, and that
-- brings the next event
local events = CreateFrame("Frame")
events:RegisterEvent("ITEM_DATA_LOAD_RESULT")
events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
events:SetScript("OnEvent", function(_, _, id, success)
    if success ~= false and not IsSecret(id) and not fresh[id] and (asks[id] or ns.IsTracked(id))
        and (unread[id] or 0) < ASKS and not Read(id) then
        unread[id] = (unread[id] or 0) + 1
    end
end)

--------------------------------------------------------------------------------
-- The texts
--------------------------------------------------------------------------------

-- An item's name in its quality's color, without the link's brackets, for the frames: they are drawn again when a name
-- comes (ns.OnNames). Its ID only for an item the game does not have
function ns.ItemName(id)
    local item = ns.KnownItem(id)
    if not item then
        return gone[id] and string_format(L.ITEM_UNNAMED, id) or LOADING
    end
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality or -1]
    return color and color.hex and color.hex .. item.name .. "|r" or item.name
end

-- An item for a chat line: its link, else its name. A line in the chat stays as it was printed, so one that is still to
-- come is told by its ID there
function ns.ItemText(id)
    local item = ns.KnownItem(id)
    return item and (item.link or item.name) or string_format(L.ITEM_UNNAMED, id)
end

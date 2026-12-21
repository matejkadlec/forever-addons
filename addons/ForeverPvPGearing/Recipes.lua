local _, ns = ...

-- What the enchant advice asks the game and Auctionator (FRV-685): the materials' prices, the recipes this character
-- knows (read from its open profession window and saved, so that the others see who can make an enchant), the worn
-- pieces that take one, and the materials' names. Everything only reads.

local IsSecret = ns.IsSecret

local ipairs = ipairs
local next = next
local pairs = pairs
local pcall = pcall
local type = type
local CreateFrame = CreateFrame
local C_Timer = C_Timer

--------------------------------------------------------------------------------
-- Prices (Auctionator's API, looked up when asked: the AddOn works without it)
--------------------------------------------------------------------------------

local CALLER = "ForeverPvPGearing"

local function PriceApi()
    local api = _G.Auctionator
    api = type(api) == "table" and type(api.API) == "table" and api.API.v1
    return type(api) == "table" and type(api.GetAuctionPriceByItemID) == "function" and api or nil
end

-- Whether anything tells prices at all
function ns.HasPrices()
    return PriceApi() ~= nil
end

-- A material's price in copper: a vendor's where one sells it without limit, else the Auction House's; nil without one
function ns.MaterialPrice(item)
    local api = PriceApi()
    for _, name in ipairs(api and { "GetVendorPriceByItemID", "GetAuctionPriceByItemID" } or {}) do
        local price = ns.Number(ns.Ask(api[name], CALLER, item))
        if price and price > 0 then
            return price
        end
    end
    return nil
end

--------------------------------------------------------------------------------
-- The recipes this character knows
--------------------------------------------------------------------------------

-- The window's list is ready a moment after its events; Forever's does not send them every time, so it is read once more
local SETTLE, AGAIN = 0.5, 3

-- Whether the open window shows somebody else's recipes: a link, the guild, an NPC
local function IsForeign(api)
    for _, name in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember", "IsNPCCrafting" }) do
        if api[name] then
            local ok, foreign = pcall(api[name])
            if not ok or IsSecret(foreign) or foreign then
                return true
            end
        end
    end
    return false
end

-- Save that this character knows a recipe of the enchants; true when that is new
local function Learn(char, recipe)
    if IsSecret(recipe) or not ns.ENCHANT_RECIPES[recipe or 0] then
        return false
    end
    char.recipes = type(char.recipes) == "table" and char.recipes or {}
    if char.recipes[recipe] then
        return false
    end
    char.recipes[recipe] = true
    return true
end

-- Read the open profession window. Its list leaves out what its search and filters hide, so recipes are only added
local function ReadRecipes()
    local api, char = C_TradeSkillUI, ns.GetDB().enabled and ns.GetCharacter()
    if not (char and api and api.GetFilteredRecipeIDs and api.GetRecipeInfo) or IsForeign(api) then
        return
    end
    local ids, new = ns.Ask(api.GetFilteredRecipeIDs), false
    for _, id in ipairs(type(ids) == "table" and ids or {}) do
        if not IsSecret(id) and ns.ENCHANT_RECIPES[id] and not (type(char.recipes) == "table" and char.recipes[id]) then
            local info = ns.Ask(api.GetRecipeInfo, id)
            if type(info) == "table" and not IsSecret(info.learned) and info.learned == true then
                new = Learn(char, id) or new
            end
        end
    end
    if new then
        ns.RefreshWindow()
    end
end

local queued = {}
local function ReadSoon(delay)
    if not queued[delay] then
        queued[delay] = true
        C_Timer.After(delay, function()
            queued[delay] = nil
            ReadRecipes()
        end)
    end
end

local function WindowShown()
    ReadSoon(SETTLE)
    ReadSoon(AGAIN)
end

-- The window's own OnShow too, once Blizzard_Professions has made it
local hooked = false
local function HookWindow()
    local window = not hooked and _G.ProfessionsFrame
    if type(window) == "table" and window.HookScript then
        hooked = true
        window:HookScript("OnShow", WindowShown)
        if window:IsShown() then
            WindowShown()
        end
    end
end

-- Whether a recipe of any character is saved yet
function ns.AnyRecipes()
    for _, char in pairs(ns.GetStore().characters) do
        if type(char) == "table" and type(char.recipes) == "table" and next(char.recipes) ~= nil then
            return true
        end
    end
    return false
end

-- Who can make an enchant for the character that is played
function ns.MakersOf(spell)
    return ns.EnchantMakers(spell, ns.GetStore().characters, ns.GetCharacter())
end

-- What ns.RankEnchants leaves in: only what the player's characters can make, while that option is on (else nil)
function ns.EnchantFilter()
    if not ns.GetDB().onlyMyEnchants then
        return nil
    end
    return function(spell)
        return #ns.MakersOf(spell) > 0
    end
end

--------------------------------------------------------------------------------
-- The worn pieces that take an enchant
--------------------------------------------------------------------------------

local WEAPON = 2
-- The weapon subclasses that take none: miscellaneous, thrown, wands, fishing poles
local NO_ENCHANT = { [14] = true, [16] = true, [19] = true, [20] = true }
-- The worn slots in the order of the character window's list
local ORDER = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 16, 17, 18 }

-- Whether an item of this slot takes an enchant, and its weapon subclass (nil for no weapon)
function ns.TakesEnchant(item, slot)
    if not ns.IsEnchantSlot(slot) then
        return false
    end
    local ok, _, _, _, _, _, class, subclass = pcall(C_Item and C_Item.GetItemInfoInstant, item)
    if not ok or IsSecret(class) or IsSecret(subclass) or class == nil then
        return true
    elseif class == WEAPON then
        return not NO_ENCHANT[subclass], subclass
    end
    -- a relic is worn where a bow goes
    return slot ~= "ranged"
end

-- The worn pieces that take an enchant, top to bottom: { { place = the worn slot's number, slot, item, link, kind }, ... }
function ns.EnchantableGear(char)
    local gear = {}
    for _, place in ipairs(ORDER) do
        local link = (char.worn or {})[place]
        local item = link and ns.LinkItem(link)
        local slot = item and ns.WornSlot(place, item)
        if slot then
            local takes, kind = ns.TakesEnchant(item, slot)
            if takes then
                gear[#gear + 1] = { place = place, slot = slot, item = item, link = link, kind = kind }
            end
        end
    end
    return gear
end

--------------------------------------------------------------------------------
-- The materials' names
--------------------------------------------------------------------------------

-- [item] = true: asked of the game for the window
local awaited = {}

-- An item's name in its color; one that is not loaded is asked for and the window drawn again when it is there
function ns.MaterialName(item)
    local ok, name = pcall(C_Item and C_Item.GetItemInfo, item)
    if ok and not IsSecret(name) and name == nil and awaited[item] == nil then
        awaited[item] = true
        ns.Ask(C_Item.RequestLoadItemDataByID, item)
    end
    return ns.ItemName(item)
end

local drawing = false
local function DrawSoon()
    if not drawing then
        drawing = true
        C_Timer.After(0.2, function()
            drawing = false
            ns.RefreshWindow()
        end)
    end
end

local HANDLERS = {
    TRADE_SKILL_SHOW = WindowShown,
    TRADE_SKILL_LIST_UPDATE = function() ReadSoon(SETTLE) end,
    TRADE_SKILL_DATA_SOURCE_CHANGED = function() ReadSoon(SETTLE) end,
    -- learned from a trainer or a formula while no window is open
    NEW_RECIPE_LEARNED = function(recipe)
        local char = ns.GetDB().enabled and ns.GetCharacter()
        if char and Learn(char, recipe) then
            ns.RefreshWindow()
        end
    end,
    ITEM_DATA_LOAD_RESULT = function(item)
        if not IsSecret(item) and awaited[item] then
            -- not asked for again: the next names come from the game's cache
            awaited[item] = false
            DrawSoon()
        end
    end,
    PLAYER_LOGIN = HookWindow,
    ADDON_LOADED = HookWindow
}

local events = CreateFrame("Frame")
for event in pairs(HANDLERS) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, ...)
    HANDLERS[event](...)
end)

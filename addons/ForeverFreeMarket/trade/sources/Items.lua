local _, FM = ...

-- What the other files ask of one item: its vendor price, a craft's seconds, excluded and favorite items, the place to
-- track, gear, stacks and the lowest price of a listing
local TS = FM.TradeSources

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber

local SeenOffer = TS.SeenOffer

-- Cheapest vendor price per unit of an item: (unit, offer) or nil. Material costs leave out offers
-- with limited stock (allowLimited false): those cannot supply a batch of crafts. ForeverArtisan's Trade Contacts
-- first (they know the place); where they have no such offer, what a merchant was seen selling it for without limit
-- (FRV-48, R.vendorSeen). One that was sold out at your visit is no price (FRV-714)
function FM.VendorUnit(key, allowLimited)
    local v = FM.Sources().vendors[key]
    local offer = v and (allowLimited ~= false and not FM.SoldOut(v.best) and v.best or v.unlimited)
    if offer then return offer.unit, offer end
    local seen = SeenOffer(key)
    if seen then return seen.unit, seen end
    return nil
end

-- Whether vendors sell an item, for the flip rule (FRV-233: what a vendor supplies is a vendor flip, never an AH flip):
--   "unlimited", unit   a vendor sells it without a stock limit: ForeverArtisan's Trade Contacts, a merchant you saw
--                       selling it (R.vendorSeen), or a vendor QuestieDB names that nobody opened yet (no unit then:
--                       "not visited yet" has no price, and QuestieDB does not say whether its stock is limited)
--   "limited", unit     every offer known has limited stock: unit is the cheapest of them, sold out at your visit or not
--   nil                 no vendor is known to sell it
function FM.VendorSold(key)
    local v = FM.Sources().vendors[key]
    if v and v.unlimited then return "unlimited", v.unlimited.unit end
    local seen = SeenOffer(key)
    if seen then return "unlimited", seen.unit end
    if v and v.best then
        local unit = v.best.unit
        for _, offer in ipairs(v.offers or {}) do unit = math.min(unit, offer.unit) end
        return "limited", unit
    end
    if FM.QuestieSells and FM.QuestieSells(key) then return "unlimited" end
    return nil
end

-- Seconds one craft takes: the recipe spell's cast time plus a short gap before the next cast of "Create All";
-- nil while the spell isn't known
local CRAFT_GAP = 0.5
local castSeconds = {}
function FM.CraftSeconds(craft)
    local spell = craft and craft.spell
    if not spell then return nil end
    local seconds = castSeconds[spell]
    if seconds then return seconds end
    local api = C_Spell and C_Spell.GetSpellInfo
    if not api then return nil end
    local ok, info = pcall(api, spell)
    local ms = ok and type(info) == "table" and info.castTime
    if type(ms) ~= "number" or FM.IsSecret(ms) or ms < 0 then return nil end
    seconds = ms / 1000 + CRAFT_GAP
    castSeconds[spell] = seconds
    return seconds
end

-- Items you excluded from the market table and the picks (right-click a row, /ffm exclude): food you
-- eat yourself, things you keep. Account wide
function FM.IsExcluded(key)
    local excluded = FM.GetSettings().excluded
    return type(excluded) == "table" and excluded[key] and true or false
end

function FM.SetExcluded(key, on)
    local s = FM.GetSettings()
    if type(s.excluded) ~= "table" then s.excluded = {} end
    s.excluded[key] = on and true or nil
end

-- Favorite items (right-click a row): their own tab in the market table. Account wide.
function FM.IsFavorite(key)
    local favorites = FM.GetSettings().favorites
    return type(favorites) == "table" and favorites[key] and true or false
end

function FM.SetFavorite(key, on)
    local s = FM.GetSettings()
    if type(s.favorites) ~= "table" then s.favorites = {} end
    s.favorites[key] = on and true or nil
end

-- The vendor offer of an item that has a place on the map (the cheapest one; one sold out at your visit only when every
-- other is too, FRV-714), or nil
function FM.VendorWithPlace(key)
    local v = FM.Sources().vendors[key]
    if not v then return nil end
    local best
    for _, offer in ipairs(v.offers or {}) do
        if offer.mapID and offer.x and offer.y then
            local out, bestOut = FM.SoldOut(offer), FM.SoldOut(best)
            if not best or (bestOut and not out) or (bestOut == out and offer.unit < best.unit) then best = offer end
        end
    end
    return best
end

-- fn(row) for the rows of an item's recipe that a character can still learn (the Learn rows; a recipe one character
-- knows and another can learn is in none of them, FRV-622: the Craft rows' other characters too)
function FM.EachLearnRow(key, fn)
    for _, list in ipairs({ FM.trade and FM.trade.learn or {}, FM.trade and FM.trade.crafts or {} }) do
        FM.EachCrafterRow(list, function(row)
            if row.key == key and row.learned == false and row.craft then fn(row) end
        end)
    end
end

-- Where Track leads for an item: the vendor a step or tooltip names, the nearest one to you (FRV-650, FM.VendorFor), when
-- vendors you opened sell it (own: the row's own offer, a Vendor flip's or a vendor pick's: none dearer than it, and
-- itself with a limited stock); else the row's own or the cheapest one with a known place; else, for a recipe you can
-- still learn, the cheapest trainer or recipe vendor with a known place that teaches it, or the first mob or object that
-- drops its pattern (FRV-535; with other players' counts the likeliest, FRV-799).
-- Returns the place ({ npc, mapID, x, y, where }) and "buy", "learn" or "drop", or nil.
function FM.TrackTarget(key, own)
    if type(own) ~= "table" then own = nil end
    local v = FM.Sources().vendors[key]
    if own or v and v.unlimited then
        local near = FM.VendorFor(key, own, nil, own and own.unit)
        local place = near and near.place
        if place and place.mapID and place.x and place.y then return place, "buy" end
    end
    if own and own.mapID and own.x and own.y then return own, "buy" end
    local offer = FM.VendorWithPlace(key)
    if offer then return offer, "buy" end
    local best, bestPrice
    FM.EachLearnRow(key, function(row)
        for _, way in ipairs(row.craft.learnAll or row.craft.learn or {}) do
            local route = way.kind == "drop" and FM.DropSpot and FM.DropSpot(way) or way
            if route.mapID and route.x and route.y then
                -- a way without a price (one paid in Merchant's Favor, FRV-533) comes after the priced ones
                local price = FM.LearnRoutePrice and FM.LearnRoutePrice(row, route) or route.price or math.huge
                if not best or price < bestPrice then best, bestPrice = route, price end
            end
        end
    end)
    if best then return best, best.kind == "drop" and "drop" or "learn" end
    return nil
end

-- True when a recipe you can still learn is sold as a pattern on the AH. The row menu says so where
-- Track would be, because a pattern on the AH has no NPC to send a TomTom arrow to.
function FM.RecipeOnAH(key)
    local found = false
    FM.EachLearnRow(key, function(row)
        for _, route in ipairs(row.craft.learnAll or row.craft.learn or {}) do
            if route.kind == "ah" then found = true end
        end
    end)
    return found
end

-- Track: a TomTom arrow to that place (its place in chat without TomTom); own = the row's vendor offer
function FM.TrackVendor(key, own)
    local place, why = FM.TrackTarget(key, own)
    if not place then
        FM.PrintError("Failed to track " .. FM.GetName(key) .. ": no vendor or trainer with a known place sells or teaches it.")
        return
    end
    local who = place.npc or (why == "learn" and "the trainer" or "the vendor")
    local what = why == "learn" and ("learn " .. FM.GetName(key)) or why == "drop" and ("drops the recipe of " .. FM.GetName(key))
        or FM.GetName(key)
    -- a drop's own text names every source: the place of this one (FRV-535)
    local where = why == "drop" and string.format("%s (%.1f, %.1f)", place.zone or "?", place.x, place.y) or place.where
    local tomtom = _G.TomTom
    if tomtom and tomtom.AddWaypoint then
        local ok = pcall(tomtom.AddWaypoint, tomtom, place.mapID, place.x / 100, place.y / 100,
            { title = who .. ": " .. what, persistent = false })
        if ok then
            FM.Print("TomTom arrow to " .. who .. " (" .. what .. "):", where)
            return
        end
    end
    FM.Print(who .. " (" .. what .. "):", where)
end

function FM.ExcludedCount()
    local n = 0
    local excluded = FM.GetSettings().excluded
    if type(excluded) == "table" then
        for _ in pairs(excluded) do n = n + 1 end
    end
    return n
end

-- Weapons and armor (item classes 2 and 4): the items that can come with a random suffix
function FM.IsGear(key)
    local id = tonumber(key)
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not (id and instant) then return false end
    local ok, _, _, _, _, _, classID = pcall(instant, id)
    return ok and (classID == 2 or classID == 4) or false
end

-- Gear not checked for random suffixes yet (items[key].v: 1 = variants, 0 = checked, none)
function FM.SuffixUnknown(key)
    local item = FM.R().items[key]
    if item and item.v ~= nil then return false end
    return FM.IsGear(key)
end

-- Lowest price an auction can have. Stacking goods trade as commodities and copper prices are fine;
-- single items (gear, tools like the Blacksmith Hammer) need at least 1s: the server drops cheaper posts
-- without a word and the AH waits for an answer that never comes ("Creating 0/15"). Seen in the data:
-- no auction of a non-stacking item is ever under 1s. p (parsed listings) helps while item info loads.
local MIN_ITEM_PRICE = 100
local stackCache = {}

-- Whether an item stacks, i.e. trades as a commodity (true), or sells per auction (false); nil while its item info
-- is not loaded and no listing (p = parsed listings) holds more than one unit
function FM.ItemStacks(key, p)
    local stack = stackCache[key]
    if stack == nil then
        local id = tonumber(key)
        if id and C_Item and C_Item.GetItemMaxStackSizeByID then
            local ok, n = pcall(C_Item.GetItemMaxStackSizeByID, id)
            if ok and type(n) == "number" and not FM.IsSecret(n) then stack = n end
        end
        local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        if stack == nil and id and getInfo then
            local ok, _, _, _, _, _, _, _, n = pcall(getInfo, id)
            if ok and type(n) == "number" then stack = n end
        end
        if stack ~= nil then stackCache[key] = stack end
    end
    if stack == nil then return (p and p.stacked) and true or nil end
    return stack > 1
end

function FM.MinListPrice(key, p)
    local stacks = FM.ItemStacks(key, p)
    -- not loaded yet and no stack listed: the safe floor, which counts for an item listed about as low
    if stacks == nil and not (p and p.ladder and p.ladder[1] and p.ladder[1][1] > 2 * MIN_ITEM_PRICE) then
        FM.AwaitItem(FM.ItemIDFromKey and FM.ItemIDFromKey(key) or key)
    end
    return stacks and 1 or MIN_ITEM_PRICE
end

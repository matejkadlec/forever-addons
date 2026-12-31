local _, FM = ...

-- Vendor prices read at an open merchant window
local TS = FM.TradeSources

local type = type
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber

local CleanName, Reaction, VisitFactor = TS.CleanName, TS.Reaction, TS.VisitFactor

---------------------------------------------------------------- vendor prices seen at merchants (FRV-48)
-- While a merchant window is open, what it sells for gold without limit is kept per realm and faction:
-- R.vendorSeen[key] = "<unit price>,<time>,<npc name>,<reader>,<reaction>": copper per unit (a plain number, decimals
-- for a stack of several), FM.Stamp(), the NPC's name (empty when it was secret), since 1.116 (FRV-409) the character
-- that read it (FM.PlayerName()) and the vendor's reaction to it (UnitReaction("npc", "player"), empty when not known):
-- the price is read for the logged-in character (VisitFactor); a line of three fields (saved before) at its saved price,
-- never rewritten but by the next visit. The character's reaction to each vendor it opens is kept too:
-- R.vendorRep[char][npc name] = reaction (FRV-409). A visit replaces what it saw. Limited stock (a
-- numAvailable of 0 or more: Blizzard shows a stock above 0 and greys an item at 0) and an extended cost (a price in
-- items or a currency) are not recorded: they cannot supply a batch of crafts; nor is a currency the merchant sells
-- (currencyID). Auctionator's own vendor cache was read until 1.32

-- "12.5", "45": a unit price without trailing zeros
local function UnitText(unit)
    local text = string.format("%.4f", unit):gsub("0+$", ""):gsub("%.$", "")
    return text
end

-- The merchant's name, without the separators of the line; "" when it is secret (UnitName of an NPC can be)
local function MerchantName()
    local name = UnitName and UnitName("npc")
    if FM.IsSecret(name) or type(name) ~= "string" then return "" end
    return (name:gsub("[,;]", ""))
end

-- The open merchant's reaction to you (UnitReaction: no secret returns in its documentation, nil when not known; guarded
-- anyway), nil when it cannot be read
local function MerchantReaction()
    if not UnitReaction then return nil end
    local ok, reaction = pcall(UnitReaction, "npc", "player")
    return ok and Reaction(reaction) or nil
end

-- Keeps your reaction to the open merchant (R.vendorRep[char][npc]); a changed one builds the sources again, so every
-- price of that vendor follows (FRV-409)
local function RecordReaction(r, npc, reaction)
    local me = FM.PlayerName()
    if npc == "" or not reaction or me == "?" then return end
    if type(r.vendorRep) ~= "table" then r.vendorRep = {} end
    local mine = r.vendorRep[me]
    if type(mine) ~= "table" then
        mine = {}
        r.vendorRep[me] = mine
    end
    if mine[npc] ~= reaction then
        mine[npc] = reaction
        FM.ForgetSources()
    end
end

-- Every read of a merchant and every trainer window: the rows' vendor prices and ways to learn may be others since
-- (this AddOn's own list and ForeverArtisan's Trade Contacts, saved while the window is open; FRV-565)
FM.visitsVersion = 0
for _, event in ipairs({ "MERCHANT_CLOSED", "TRAINER_SHOW", "TRAINER_UPDATE", "TRAINER_CLOSED" }) do
    FM.On(event, function() FM.visitsVersion = FM.visitsVersion + 1 end)
end

-- Reads the open merchant's offers into R.vendorSeen and your reaction to it into R.vendorRep (whatever it lists);
-- returns how many offers it recorded
function FM.ReadMerchant()
    local r = FM.R()
    if not r then return 0 end
    FM.visitsVersion = FM.visitsVersion + 1
    local npc, reaction = MerchantName(), MerchantReaction()
    RecordReaction(r, npc, reaction)
    local getInfo = C_MerchantFrame and C_MerchantFrame.GetItemInfo
    local count = GetMerchantNumItems and GetMerchantNumItems()
    if not getInfo or FM.IsSecret(count) or type(count) ~= "number" or count <= 0 then return 0 end
    if type(r.vendorSeen) ~= "table" then r.vendorSeen = {} end
    local seen, stamp, recorded = r.vendorSeen, FM.Stamp(), 0
    -- who read it and the vendor's reaction to them (FRV-409): the line's last two fields
    local reader = FM.PlayerName()
    reader = reader ~= "?" and CleanName(reader) or ""
    local tail = "," .. npc .. "," .. reader .. "," .. (reaction and tostring(reaction) or "")
    for index = 1, count do
        local ok, info = pcall(getInfo, index)
        if ok and type(info) == "table" then
            local price, stack, available = info.price, info.stackCount, info.numAvailable
            local plain = not (FM.IsSecret(price) or FM.IsSecret(stack) or FM.IsSecret(available)
                or FM.IsSecret(info.hasExtendedCost) or FM.IsSecret(info.currencyID))
            -- for gold alone and without limit: an offer to keep (a purchase enters your pool at what it cost, recorded
            -- by scan/Vendor.lua, FRV-492)
            if plain and type(price) == "number" and price > 0 and not info.hasExtendedCost and info.currencyID == nil then
                local link = GetMerchantItemLink and GetMerchantItemLink(index)
                local key = not FM.IsSecret(link) and FM.KeyFromLink(link)
                if key then
                    if type(stack) ~= "number" or stack < 1 then stack = 1 end
                    if type(available) == "number" and available < 0 then
                        seen[key] = UnitText(price / stack) .. "," .. stamp .. tail
                        recorded = recorded + 1
                    end
                end
            end
        end
    end
    return recorded
end

-- What a merchant was seen selling an item for, as the logged-in character pays it (VisitFactor):
-- { unit, where, npc, seen = epoch seconds, repFrom, barter } or nil. A line of three fields (saved before 1.116) has
-- no reader: its saved price
local function SeenOffer(key)
    local r = FM.R()
    local line = r and type(r.vendorSeen) == "table" and r.vendorSeen[key]
    if type(line) ~= "string" then return nil end
    local unit, stamp, rest = line:match("^([^,]*),([^,]*),(.*)$")
    unit = tonumber(unit)
    if not unit or unit <= 0 then return nil end
    local npc, reader, reaction = rest:match("^([^,]*),([^,]*),([^,]*)$")
    if not npc then npc = rest end
    npc = npc ~= "" and npc or nil
    reader = reader ~= "" and reader or nil
    local seenAt = FM.Unstamp(stamp)
    -- the stamp is the visit's minute, floored; the visitor's rank is read at that minute's end, so a Bartering rank
    -- learned in the same minute (its history entry a few seconds after the event) counts: you learn it, then you
    -- open the vendor (and a vendor opened again writes the line again)
    local rankAt = seenAt and seenAt + 59
    local mul, div, adj = VisitFactor(npc, reader, reader ~= nil and reader == FM.PlayerName(), Reaction(tonumber(reaction)), rankAt)
    unit = unit * mul / div
    return { unit = unit, price = unit, stack = 1, npc = npc, seen = seenAt, repFrom = adj and adj.rep, barter = adj and adj.barter,
        where = npc and ("a vendor (seen at " .. npc .. ")") or "a vendor" }
end
FM.SeenVendorOffer = SeenOffer

-- At the merchant: what it shows now, again a moment later (items whose data the client loads after the window
-- opened) and after every change of its list (a purchase, the filter)
local merchantOpen = false
FM.On("MERCHANT_SHOW", function()
    merchantOpen = true
    FM.ReadMerchant()
    C_Timer.After(2, function()
        if merchantOpen then FM.ReadMerchant() end
    end)
end)
FM.On("MERCHANT_UPDATE", function()
    if merchantOpen then FM.ReadMerchant() end
end)
FM.On("MERCHANT_CLOSED", function() merchantOpen = false end)

-- Handed on to the files after this one
TS.SeenOffer = SeenOffer

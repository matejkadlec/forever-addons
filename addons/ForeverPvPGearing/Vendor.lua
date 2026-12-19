local _, ns = ...

-- The prices at the PvP vendors (FRV-677): while a merchant is open, every reward and seal it offers is read with its
-- price and saved for all characters (ForeverPvPGearingDB.prices), and /fpg prices lists what is known. It only reads:
-- nothing here buys. The merchant calls are in docs/forever-api-notes.md, Merchants.

local L = ns.L
local COLOR = ns.COLOR
local IsSecret = ns.IsSecret

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local print = print
local tonumber = tonumber
local type = type
local string_format = string.format
local CreateFrame = CreateFrame
local C_Timer = C_Timer

-- An offer the client has not loaded yet is read again this often, this many times (seconds between)
local READ_AGAIN = 5
local READ_AGAIN_AFTER = 1

--------------------------------------------------------------------------------
-- Reading the open merchant
--------------------------------------------------------------------------------

-- The item an offer sells, nil while the client does not tell
local function OfferItem(index)
    return ns.Number(ns.Ask(GetMerchantItemID, index)) or ns.LinkItem(ns.Ask(GetMerchantItemLink, index))
end

-- Whether a currency's name is Honor's (a cost entry without a link)
local function IsHonorName(name)
    local info = ns.Ask(C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo, ns.CURRENCIES.honor)
    return type(info) == "table" and not IsSecret(info.name) and info.name == name
end

-- An offer's cost entries for ns.PriceFromCost, nil while one is missing, hidden or not loaded
local function ReadCost(index)
    local count = ns.Number(ns.Ask(GetMerchantItemCostInfo, index))
    if not count or count < 1 then
        return nil
    end
    local entries = {}
    for i = 1, count do
        local ok, _, value, link, currencyName = pcall(GetMerchantItemCostItem, index, i)
        value = ok and ns.Number(value)
        if not value or IsSecret(link) or IsSecret(currencyName) then
            return nil
        end
        local entry = { value = value }
        if type(link) ~= "string" then
            if type(currencyName) ~= "string" or not IsHonorName(currencyName) then
                return nil
            end
            entry.currency = ns.CURRENCIES.honor
        elseif link:find("currency:", 1, true) then
            entry.currency = ns.Number(ns.Ask(C_CurrencyInfo and C_CurrencyInfo.GetCurrencyIDFromLink, link))
                or tonumber(link:match("currency:(%d+)"))
        else
            entry.item = ns.LinkItem(link)
        end
        entries[i] = entry
    end
    return entries
end

-- The rank an offer's tooltip asks for ("Requires Knight-Captain / Legionnaire (Rank 8)"): its number, 0 without such a
-- line, nil while the tooltip cannot be read or the item is not loaded (its tooltip then lacks lines). Whether the line
-- goes once the rank is reached is not known yet
local function RankLine(index, id)
    if ns.Ask(C_Item and C_Item.IsItemDataCachedByID, id) ~= true then
        ns.Ask(C_Item and C_Item.RequestLoadItemDataByID, id)
        return nil
    end
    local data = ns.Ask(C_TooltipInfo and C_TooltipInfo.GetMerchantItem, index)
    if type(data) ~= "table" or IsSecret(data.lines) or type(data.lines) ~= "table" then
        return nil
    end
    for _, line in ipairs(data.lines) do
        local text = not IsSecret(line) and type(line) == "table" and line.leftText
        if not IsSecret(text) and type(text) == "string" then
            local rank = tonumber(text:match("%(%D+(%d+)%)%s*$"))
            if rank and rank >= 1 and rank <= 14 then
                return rank
            end
        end
    end
    return 0
end

-- The NPC ID of the open merchant, nil when it cannot be read
local function MerchantNPC()
    local guid = ns.Ask(UnitGUID, "npc")
    return type(guid) == "string" and tonumber(guid:match("^%a+%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")) or nil
end

-- An offer's price, nil when it is not told whole
local function ReadPrice(index)
    local info = ns.Ask(C_MerchantFrame and C_MerchantFrame.GetItemInfo, index)
    if type(info) ~= "table" then
        return nil
    end
    local gold, extended, purchasable = ns.Number(info.price), info.hasExtendedCost, info.isPurchasable
    if not gold or IsSecret(extended) then
        return nil
    end
    local entries = {}
    if extended then
        entries = ReadCost(index)
        if not entries then
            return nil
        end
    end
    local price = ns.PriceFromCost(gold, entries)
    if price and not IsSecret(purchasable) then
        price.purchasable = purchasable
    end
    return price
end

-- Read every offer that is a reward or a seal and save its price. Returns how many prices were read and how many
-- offers could not be read yet, or not their rank line
function ns.ReadMerchant()
    local store, char = ns.GetStore(), ns.GetCharacter()
    local count = ns.Number(ns.Ask(GetMerchantNumItems)) or 0
    if not store then
        return 0, 0
    end
    local npc, now = MerchantNPC(), ns.Now()
    local read, unread, told = 0, 0, {}
    for index = 1, count do
        local id = OfferItem(index)
        local kind, slot = ns.KindOf(id or 0)
        if not id then
            unread = unread + 1
        elseif kind then
            local price = ReadPrice(index)
            if price then
                price.vendor, price.time = npc, now
                price.rankLine, price.myRank = RankLine(index, id), char and char.rank and char.rank.level
                local old = ns.RecordPrice(store.prices, id, price)
                read = read + 1
                ns.PlanChanged()
                if not price.rankLine then
                    unread = unread + 1
                end
                if old then
                    local text = string_format(L.PRICE_CHANGED_TO, L.KINDS[kind], L.SLOTS[slot],
                        ns.PriceText(price), ns.PriceText(old))
                    -- a slot's pieces change together: one line for them
                    if not told[text] then
                        told[text] = true
                        ns.Print(L.PRICE_CHANGED, text)
                    end
                end
            else
                unread = unread + 1
            end
        end
    end
    return read, unread
end

--------------------------------------------------------------------------------
-- When it reads
--------------------------------------------------------------------------------

local open = false
local pending = false
local visit = 0

local function Scan(again)
    if not (open and ns.GetDB().enabled) then
        return
    end
    local _, unread = ns.ReadMerchant()
    if unread > 0 and again > 0 then
        local thisVisit = visit
        C_Timer.After(READ_AGAIN_AFTER, function()
            if visit == thisVisit then
                Scan(again - 1)
            end
        end)
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("MERCHANT_UPDATE")
events:RegisterEvent("MERCHANT_CLOSED")
events:SetScript("OnEvent", function(_, event)
    if event == "MERCHANT_SHOW" then
        open, visit = true, visit + 1
        Scan(READ_AGAIN)
    elseif event == "MERCHANT_CLOSED" then
        open = false
    elseif open and not pending then
        -- a burst of updates is one reading
        pending = true
        C_Timer.After(0.3, function()
            pending = false
            Scan(0)
        end)
    end
end)

--------------------------------------------------------------------------------
-- /fpg prices
--------------------------------------------------------------------------------

-- "Captain Dirgehammer, Stormwind City 75.9, 66.9"
local function VendorText(vendor)
    local info = ns.Ask(C_Map and C_Map.GetMapInfo, vendor.map)
    local map = type(info) == "table" and not IsSecret(info.name) and info.name or "?"
    return string_format(vendor.unverified and L.VENDOR_UNVERIFIED or L.VENDOR, vendor.name, map, vendor.x, vendor.y)
end

-- Print what every reward of the player's class costs, by kind and slot, and whether a vendor has shown it
function ns.PrintPrices()
    local store = ns.GetStore()
    local class, faction = ns.ClassAndFaction()
    if not (store and class and faction) then
        ns.PrintError(L.ERROR_PRICES)
        return
    end
    local lines = ns.PriceList(store.prices, class, faction)
    local confirmed, total = 0, 0
    for _, line in ipairs(lines) do
        confirmed, total = confirmed + line.confirmed, total + line.total
    end
    ns.Print(L.PRICES_HEADER, string_format(L.PRICES_CONFIRMED, confirmed, total))
    local kind
    for _, line in ipairs(lines) do
        if line.kind ~= kind then
            kind = line.kind
            local vendor = ns.VendorOf(kind, faction)
            print(string_format("  %s%s%s%s|r", COLOR.ORANGE, L.KINDS[kind], COLOR.YELLOW,
                vendor and " - " .. VendorText(vendor) or ""))
        end
        local state = L.NOT_CONFIRMED
        if line.confirmed == line.total then
            state = L.CONFIRMED
        elseif line.confirmed > 0 then
            state = string_format(L.PARTLY_CONFIRMED, line.confirmed, line.total)
        end
        print(string_format("    %s%s: %s%s%s (%s)|r", COLOR.YELLOW, L.SLOTS[line.slot], COLOR.ORANGE,
            ns.PriceText(line.price), COLOR.YELLOW, state))
    end
end

-- What the vendors have shown so far, for /fpg debug: it tells how an offer above the rank looks to an AddOn
function ns.PricesDebugText()
    local all, withLine, withLineNo, without, withoutNo = 0, 0, 0, 0, 0
    for _, price in pairs(ns.GetStore().prices) do
        if type(price) == "table" then
            all = all + 1
            local no = price.purchasable == false and 1 or 0
            if price.rankLine and price.rankLine > 0 then
                withLine, withLineNo = withLine + 1, withLineNo + no
            elseif price.rankLine then
                without, withoutNo = without + 1, withoutNo + no
            end
        end
    end
    return string_format("prices read at vendors: %d; with a rank line %d (%d of them not purchasable), without %d "
        .. "(%d not purchasable)", all, withLine, withLineNo, without, withoutNo)
end

local _, FM = ...

-- What you sell to a vendor and buy from one (FRV-469), for the Profit tab (trade/Performance.lua, trade/Basis.lua):
-- a unit you bought on the AH and sold to a vendor counts as sold at the vendor's money against what it cost, and a
-- unit you bought from a vendor and sold on the AH counts against the vendor's price (a vendor flip).
--
-- R.vendor = { "t,kind,key,qty,money,char", ... } oldest first: t = epoch seconds (as R.buys), kind s = sold to a
-- vendor, b = bought from one for gold alone, money = copper for the qty units. Kept a year, at most 10000 lines (as
-- R.buys). Written while a merchant's window is open:
--   * a sale: the merchant's buyback list (GetBuybackItemInfo: the last 12 items you sold this session, the newest
--     last, its price what the vendor paid for the stack) gains an entry. Read at MERCHANT_SHOW and again after every
--     MERCHANT_UPDATE and bag change, so every way of selling counts (right-click, drag, a junk seller's button); the
--     first read of the session is the base, its entries were sold before
--   * a buyback (BuybackItem, hooked): its entry leaves the list, and the sale's line of this session gives its units
--     and money back
--   * a purchase (BuyMerchantItem and PickupMerchantItem, hooked; PickupMerchantItem(0) sells the item on the cursor):
--     the units of the offer that reach your bags within PURCHASE_WAIT, at the offer's price per unit
--     (C_MerchantFrame.GetItemInfo: gold alone, no item or currency cost)
-- Verified against wow-ui-source forever, not yet in game (docs/forever-api-notes.md, Merchants).

local type = type
local ipairs = ipairs
local tonumber = tonumber
local tostring = tostring
local math_floor = math.floor
local math_min = math.min
local math_max = math.max
local table_concat = table.concat
local table_remove = table.remove

local KEEP_DAYS = 365
local MAX_LINES = 10000
local BUYBACK_MAX = 12 -- the buyback list's size: a full list drops its oldest entry for a new one
local READ_DELAY = 0.3 -- a read follows a change after this long (the list and the bags update a moment later)
local PURCHASE_WAIT = 5 -- seconds a purchase's units may take to reach your bags
local BUYBACK_WAIT = 5 -- seconds a buyback may take to leave the list

FM.VENDOR_KEEP_DAYS, FM.VENDOR_MAX = KEEP_DAYS, MAX_LINES

local function Plain(v)
    return type(v) == "number" and not FM.IsSecret(v) and v == v
end

local function Log()
    local r = FM.R()
    if type(r.vendor) ~= "table" then r.vendor = {} end
    return r.vendor
end

-- Lines older than a year go, and the oldest beyond MAX_LINES
local function Prune(list)
    local since = FM.Now() - KEEP_DAYS * 86400
    local drop = 0
    for i, line in ipairs(list) do
        local t = tonumber(line:match("^(%d+),"))
        if t and t >= since and #list - drop <= MAX_LINES then break end
        drop = i
    end
    for _ = 1, drop do table_remove(list, 1) end
end

local function Write(kind, key, qty, money)
    local list = Log()
    list[#list + 1] = table_concat({ tostring(FM.Now()), kind, key, tostring(qty), tostring(math_floor(money + 0.5)),
        FM.PlayerName() }, ",")
    Prune(list)
end

-- "t,kind,key,qty,money,char" -> { t, kind, key, qty, money, who }, nil for a broken line
function FM.ParseVendorLine(line)
    if type(line) ~= "string" then return nil end
    local t, kind, key, qty, money, who = line:match("^(%d+),([sb]),([^,]+),(%d+),(%d+),?([^,]*)$")
    if not t then return nil end
    return { t = tonumber(t), kind = kind, key = key, qty = tonumber(qty), money = tonumber(money), who = who }
end

---------------------------------------------------------------- sales: the buyback list

local last -- the buyback list as last read this session: { { key, qty, price }, ... }; nil before the first read
local buybacks = {} -- entries a BuybackItem call took: { entry, at }

-- The buyback list right now, nil when it can't be read (a value secret, an entry without its item)
local function ReadBuyback()
    if not (GetNumBuybackItems and GetBuybackItemInfo) then return nil end
    local ok, n = pcall(GetNumBuybackItems)
    if not ok or not Plain(n) then return nil end
    local list = {}
    for i = 1, n do
        local okInfo, _, _, price, qty = pcall(GetBuybackItemInfo, i)
        local okLink, link = false, nil
        if GetBuybackItemLink then okLink, link = pcall(GetBuybackItemLink, i) end
        local key = okLink and not FM.IsSecret(link) and FM.KeyFromLink(link) or nil
        if not key and C_MerchantFrame and C_MerchantFrame.GetBuybackItemID then
            local okId, id = pcall(C_MerchantFrame.GetBuybackItemID, i)
            if okId and Plain(id) then key = tostring(id) end
        end
        if not (okInfo and key and Plain(price) and Plain(qty)) then return nil end
        list[i] = { key = key, qty = qty, price = price }
    end
    return list
end

local function Same(a, b)
    return a.key == b.key and a.qty == b.qty and a.price == b.price
end

-- The entries of new that old did not have: new is old with drop entries gone from its start (a full list makes
-- room) and the new sales after it. drop above 0 only when new is full. nil when new is not such a list
local function Added(old, new)
    local most = #new >= BUYBACK_MAX and #old or 0
    for drop = 0, most do
        local kept = #old - drop
        if kept <= #new then
            local fits = true
            for i = 1, kept do
                if not Same(old[drop + i], new[i]) then
                    fits = false
                    break
                end
            end
            if fits then
                local added = {}
                for i = kept + 1, #new do added[#added + 1] = new[i] end
                return added
            end
        end
    end
    return nil
end

-- A buyback gives the units and the money of its sale back: the newest sale line of this session of the item
local function TakeBack(entry)
    local list = Log()
    local me = FM.PlayerName()
    local since = FM.loginAt or 0
    for i = #list, 1, -1 do
        local e = FM.ParseVendorLine(list[i])
        if e and e.t < since then break end
        if e and e.kind == "s" and e.key == entry.key and e.who == me and e.qty >= entry.qty then
            local qty, money = e.qty - entry.qty, math.max(0, e.money - entry.price)
            if qty <= 0 then
                table_remove(list, i)
            else
                list[i] = table_concat({ tostring(e.t), "s", e.key, tostring(qty), tostring(money), e.who }, ",")
            end
            return
        end
    end
end

-- Compare the buyback list with the last read: new entries are sales; entries a buyback took leave it
function FM.VendorReadSales()
    local now = FM.Now()
    local list = ReadBuyback()
    if not list then return end
    if not last then
        last = list -- the first read of the session: what it holds was sold before
        return
    end
    local added = Added(last, list)
    if not added then
        -- buybacks took entries out of the list: the last read without them
        local old = {}
        local taken = {}
        for i, e in ipairs(last) do old[i] = e end
        for k = #buybacks, 1, -1 do
            local b = buybacks[k]
            for i = #old, 1, -1 do
                if Same(old[i], b.entry) then
                    table_remove(old, i)
                    taken[#taken + 1] = b.entry
                    table_remove(buybacks, k)
                    break
                end
            end
        end
        added = Added(old, list)
        if added then
            for _, e in ipairs(taken) do TakeBack(e) end
        end
    end
    -- a list nothing explains (a change nobody saw): it is the new base
    for _, e in ipairs(added or {}) do
        if e.qty > 0 and e.price >= 0 then Write("s", e.key, e.qty, e.price) end
    end
    last = list
    for k = #buybacks, 1, -1 do
        if now - buybacks[k].at > BUYBACK_WAIT then table_remove(buybacks, k) end
    end
end

---------------------------------------------------------------- purchases

local purchases = {} -- { key, units, unit, before, at } waiting for their units to reach your bags

local function BagUnits(key, fresh)
    local id = FM.ItemIDFromKey(key)
    local index = FM.BagIndex and FM.BagIndex(fresh)
    local e = id and index and index[id]
    return e and e.all or 0
end

-- An offer of the open merchant for gold alone: its key and price per unit, nil otherwise
local function Offer(index)
    if not (C_MerchantFrame and C_MerchantFrame.GetItemInfo and GetMerchantItemLink) then return nil end
    local ok, info = pcall(C_MerchantFrame.GetItemInfo, index)
    if not ok or type(info) ~= "table" then return nil end
    local price, stack = info.price, info.stackCount
    if not Plain(price) or price <= 0 or FM.IsSecret(info.hasExtendedCost) or info.hasExtendedCost
        or FM.IsSecret(info.currencyID) or info.currencyID ~= nil then
        return nil
    end
    if not Plain(stack) or stack < 1 then stack = 1 end
    local okLink, link = pcall(GetMerchantItemLink, index)
    local key = okLink and not FM.IsSecret(link) and FM.KeyFromLink(link) or nil
    if not key then return nil end
    return key, price / stack, stack
end

-- A purchase asked for: quantity units (BuyMerchantItem), or a stack (nil: one click, PickupMerchantItem)
local function Buying(index, quantity)
    if not Plain(index) or index < 1 then return end
    local key, unit, stack = Offer(index)
    if not key then return end
    local units = Plain(quantity) and quantity > 0 and quantity or stack
    purchases[#purchases + 1] = { key = key, units = units, unit = unit, before = BagUnits(key, true), at = FM.Now() }
end

-- The units that reached your bags since a purchase was asked for: they are its units, the oldest purchase first. Each
-- counts from the higher of its own count before and the level the purchase before it of the item reached in this look:
-- units that arrived before the next purchase was asked for are in that one's count already (review round 1 of PR 190)
function FM.VendorReadPurchases()
    local now = FM.Now()
    local reached = {} -- key -> the bags' units the purchases of this look took up to
    local i = 1
    while purchases[i] do
        local p = purchases[i]
        local floor = math_max(p.before, reached[p.key] or p.before)
        local units = math_min(p.units, BagUnits(p.key, true) - floor)
        if units > 0 then
            Write("b", p.key, units, units * p.unit)
            reached[p.key] = floor + units
            table_remove(purchases, i)
        elseif now - p.at > PURCHASE_WAIT then
            table_remove(purchases, i)
        else
            -- it waits: the next look counts from here, so units a purchase before it took are never its own (review
            -- round 2 of PR 190)
            p.before = floor
            i = i + 1
        end
    end
end

---------------------------------------------------------------- the merchant window

local open = false
local soon = false

local function Read()
    local ok, err = pcall(FM.VendorReadSales)
    if not ok and geterrorhandler then geterrorhandler()(err) end
    ok, err = pcall(FM.VendorReadPurchases)
    if not ok and geterrorhandler then geterrorhandler()(err) end
end

local function ReadSoon()
    if soon or not (C_Timer and C_Timer.After) then return end
    soon = true
    C_Timer.After(READ_DELAY, function()
        soon = false
        Read()
    end)
end

FM.On("MERCHANT_SHOW", function()
    open = true
    Read()
end)
FM.On("MERCHANT_UPDATE", function() if open then ReadSoon() end end)
FM.On("BAG_UPDATE_DELAYED", function() if open or purchases[1] then ReadSoon() end end)
FM.On("MERCHANT_CLOSED", function()
    if open then Read() end
    open = false
end)

-- The merchant window's calls (Mainline MerchantFrame.lua): a purchase and a buyback, after they ran
if hooksecurefunc then
    if BuyMerchantItem then hooksecurefunc("BuyMerchantItem", function(index, quantity) pcall(Buying, index, quantity) end) end
    if PickupMerchantItem then hooksecurefunc("PickupMerchantItem", function(index) pcall(Buying, index, nil) end) end
    if BuybackItem then
        hooksecurefunc("BuybackItem", function(index)
            local entry = last and Plain(index) and last[index]
            if entry then buybacks[#buybacks + 1] = { entry = entry, at = FM.Now() } end
        end)
    end
end

-- Tests: the session starts again (no buyback list read yet, nothing waiting)
function FM.VendorReset()
    last, buybacks, purchases, open, soon = nil, {}, {}, false, false
end

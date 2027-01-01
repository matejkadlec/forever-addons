local _, FM = ...

-- Materials a vendor sells, bought by the sniper (FRV-1319, FRV-1320): which of them a click sends and at which price, what a
-- pick still needs of them, and how the units the sniper buys count. Rules:
--   * the sniper pays a vendor's price and the addition of Settings > Sniper > Vendor items at most; the price thresholds of the
--     tabs are not added. Never sent: an item whose vendor price is not known, one sold per auction, the item of a Vendor flip,
--     and with "Only snipe selected vendor items" what is not on the list
--   * a pick's vendor share is an entry of its own in the sniper's trace (FM.ShopTrace), with its own price: a material the plan
--     buys partly at the AH keeps its AH price for those units, and neither price raises the other
--   * the plan does not change: it counts a vendor's price and names the vendor. What the sniper buys for such a share counts as
--     bought at the vendor (R.snipedVendor beside the purchase log), so the vendor step, the picks that share the item and a new
--     plan take it as they take a purchase at the vendor, and no unit counts twice
--   * what you buy at the vendor meanwhile comes off the sniper's shares (FM.SnipeFollowPlan, FM.SnipeVendorBought)

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_concat = table.concat
local table_remove = table.remove

local EMPTY = {}
local PREFIX = "shop:"

---------------------------------------------------------------- what is sent, and at which price

-- Whether an item is on the list of "Only snipe selected vendor items" (FRV-1320), or that option is off
local function Selected(s, key)
    if s.snipeVendorOnly ~= true then return true end
    return type(s.snipeVendorList) == "table" and s.snipeVendorList[key] == true
end

-- The most the sniper pays for a unit of an item a vendor sells, and the vendor's price; nil where it is not sent
function FM.VendorSnipePrice(key)
    local s = FM.GetSettings()
    if s.snipeVendor ~= true or type(key) ~= "string" or not Selected(s, key) then return nil end
    local unit = FM.VendorUnit and FM.VendorUnit(key, false)
    if type(unit) ~= "number" or unit <= 0 then return nil end
    if FM.SnipeKind and FM.SnipeKind(key) == "item" then return nil end
    return math_max(1, math_ceil(unit + FM.PicksMinUnit(FM.SettingRule(s, "snipeVendor"), unit) - 1e-6)), unit
end

---------------------------------------------------------------- the sniper's entries

-- The entry of a pick's vendor share in the sniper's trace, in a pick's place: "shop:<pick>"; without a pick "shop:", what was
-- sent for a craft that is none ("Snipe materials...", a click on Craft)
function FM.ShopTrace(pick) return PREFIX .. (pick or "") end

-- The pick of such an entry, "" for one without; nil for any other entry
function FM.ShopTraceOf(id) return type(id) == "string" and id:match("^shop:(.*)$") or nil end

-- The name of an entry that is no pick's own, for the sniper's tooltip (FM.StationTraceName's too); nil for a pick's key
function FM.SnipeTraceName(id)
    local pick = FM.ShopTraceOf(id)
    if not pick then return FM.StationTraceName and FM.StationTraceName(id) or nil end
    return pick == "" and "Materials for a craft" or FM.GetName(pick) or pick
end

-- "A vendor sells it for 45s, sniped up to 46s": the line of a sniped item's tooltip; nil where no vendor share is sniped
function FM.VendorSnipeText(key)
    local unit, most = FM.VendorUnit and FM.VendorUnit(key, false), nil
    for _, e in ipairs(unit and FM.SnipeTrace and FM.SnipeTrace(key) or EMPTY) do
        if FM.ShopTraceOf(e.pick) and e.left > 0 then most = math_max(most or 0, e.price) end
    end
    return most and string_format("A vendor sells it for %s, sniped up to %s", FM.FormatMoney(unit), FM.FormatMoney(most)) or nil
end

-- What the sniper does for a pick with an item it needs from a vendor: "buys" it or has it "paused"; nil: nothing
function FM.VendorSniped(pick, key)
    for _, e in ipairs(FM.SnipeTrace and FM.IsSniped and FM.IsSniped(key) and FM.SnipeTrace(key) or EMPTY) do
        if e.mine and e.pick == PREFIX .. pick.key and e.left > 0 then return FM.SnipePaused(key) and "paused" or "buys" end
    end
    return nil
end

---------------------------------------------------------------- what a pick still needs from a vendor

-- { units = { [item] = units still to buy at a vendor }, keys = these items in the plan's order, camps = { [station] = { [item]
-- = units } } } of a pick: the vendor purchases of its plan less what was bought (FM.PickPurchases), and what the crafting
-- station it crafts needs from a vendor (FM.StationMats; camps has these alone). Empty for a Vendor flip and a completed pick
function FM.VendorNeeds(pick)
    local needs = { units = {}, keys = {}, camps = {} }
    if type(pick) ~= "table" or pick.kind == "vendor" or pick.kind == "flip" or FM.PickDone and FM.PickDone(pick) then return needs end
    local function Add(key, n)
        if (tonumber(n) or 0) <= 0 then return end
        if not needs.units[key] then needs.keys[#needs.keys + 1] = key end
        needs.units[key] = (needs.units[key] or 0) + n
    end
    for _, e in ipairs(FM.PickPurchases and FM.PickPurchases(pick) or EMPTY) do Add(e.key, e.vendor) end
    for _, s in ipairs(FM.StationMats and type(pick.stations) == "table" and pick.stations or EMPTY) do
        for _, m in ipairs(FM.StationMats(pick, s) or EMPTY) do
            if m.vendor and not m.craft then
                needs.camps[s.key] = needs.camps[s.key] or {}
                needs.camps[s.key][m.key] = (needs.camps[s.key][m.key] or 0) + m.left
                Add(m.key, m.left)
            end
        end
    end
    return needs
end

-- What a click on a pick sends of it, added to its AH purchases (list, ui/table/Tooltips.lua SnipeTargets): { key, price, units
-- = what the sniper shall still buy for the share, add = those of them the click adds, traced = it has the share for this plan,
-- shop = its entry }. Not the materials of a station the sniper gets already: shared gets it, once (named), as SnipeTargets
-- lists them there; returns whether it did
function FM.VendorTargets(pick, mode, list, shared, named)
    local needs, at, left = FM.VendorNeeds(pick), FM.trade and FM.trade.pickAt, false
    for station, mats in pairs(needs.camps) do
        local elsewhere, paused, sent = FM.StationElsewhere(pick, station, true)
        for key, n in pairs(elsewhere and mats or EMPTY) do
            needs.units[key] = (needs.units[key] or 0) - n
            if not named[station] and FM.VendorSnipePrice(key) then
                shared[#shared + 1], named[station], left = { key = station, paused = paused, mats = sent }, true, true
            end
        end
    end
    for _, key in ipairs(needs.keys) do
        local need, price = needs.units[key], FM.VendorSnipePrice(key)
        if price and need >= 1 then
            local has, traced = 0, false
            for _, e in ipairs(mode ~= "restart" and FM.SnipeTrace and FM.IsSniped(key) and FM.SnipeTrace(key) or EMPTY) do
                if e.mine and e.pick == PREFIX .. pick.key and e.at == at then has, traced = e.left, true end
            end
            list[#list + 1] = { key = key, price = price, units = math_max(need, has), add = math_max(0, need - has), traced = traced,
                shop = PREFIX .. pick.key }
        end
    end
    return left
end

-- What a pick still needs from a vendor that the sniper does not get, for the end of a line: "; from a vendor: 3 Fine Thread",
-- "" for nothing. With "Add vendor items to sniper" off: its crafting station's alone, as before
function FM.VendorLeftText(pick)
    if FM.GetSettings().snipeVendor ~= true then return FM.StationVendorText(pick) end
    local needs, parts = FM.VendorNeeds(pick), {}
    for _, key in ipairs(needs.keys) do
        if not FM.VendorSnipePrice(key) then parts[#parts + 1] = FM.FormatCount(needs.units[key]) .. " " .. (FM.GetName(key) or key) end
    end
    return parts[1] and "; from a vendor: " .. table_concat(parts, ", ") or ""
end

-- The lines of a pick's tooltip for its vendor shares in the sniper, as PickSnipeLines there builds its own: { key, left, for an
-- older plan, the character that sent it (nil: you), short of the plan }
function FM.VendorSnipeLines(pick, at)
    local lines, needs = {}, FM.VendorNeeds(pick)
    local keys, seen = {}, {}
    for _, key in ipairs(needs.keys) do keys[#keys + 1], seen[key] = key, true end
    for _, e in ipairs(type(pick.purchases) == "table" and pick.purchases or EMPTY) do
        if (tonumber(e.vendor) or 0) > 0 and not seen[e.key] then keys[#keys + 1], seen[e.key] = e.key, true end
    end
    for _, key in ipairs(keys) do
        for _, e in ipairs(FM.IsSniped(key) and FM.SnipeTrace(key) or EMPTY) do
            if e.pick == PREFIX .. pick.key then
                local short = e.mine and e.at == at and math_max(0, (needs.units[key] or 0) - e.left) or 0
                lines[#lines + 1] = { key, e.left, e.mine and e.at ~= at, not e.mine and e.char or nil, short }
            end
        end
    end
    return lines
end

---------------------------------------------------------------- the shares follow the plan

local less = {} -- units bought at a vendor just now that no pick of the plan took, by item: off the entry without a pick

-- The units the vendor shares of an item shall still buy (FM.SnipeFollowPlan): wants = { [entry's id] = what its pick still needs
-- from a vendor }, list = the item's entries with .left. Together never more than they had: a follow buys nothing no click asked
-- for. The plan hands what was bought to its picks in its own order, so one share may take over what another needs no more
function FM.ShopShares(list, wants)
    local out, pool = {}, 0
    for _, t in ipairs(list) do
        if wants[t.id] then
            out[t.id] = math_min(wants[t.id], t.left)
            pool = pool + t.left - out[t.id]
        end
    end
    for _, t in ipairs(list) do
        if wants[t.id] then
            local more = math_min(pool, wants[t.id] - out[t.id])
            out[t.id], pool = out[t.id] + more, pool - more
        end
    end
    return out
end

-- The units the entry without a pick shall still buy of an item it has `left` of
function FM.ShopLooseLeft(key, left) return math_max(0, left - (less[key] or 0)) end

-- The units the picks of the plan shown still need of an item from a vendor, together
function FM.VendorMark(key)
    local n = 0
    for _, p in ipairs(type(FM.trade) == "table" and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do
        if p.frozen or not p.extra then n = n + (FM.VendorNeeds(p).units[key] or 0) end
    end
    return n
end

-- Units of an item were bought at a vendor (units; mark = FM.VendorMark from before it), or by the sniper for a vendor share (no
-- units): the sniper's shares of it follow. What no pick of the plan took comes off the entry without a pick
function FM.SnipeVendorBought(key, units, mark)
    if not (FM.IsSniped and FM.IsSniped(key) and FM.SnipeFollowPlan) then return end
    local rest = units and units - math_max(0, (mark or 0) - FM.VendorMark(key)) or 0
    less = rest > 0 and { [key] = rest } or {}
    local trade = FM.trade
    if trade and trade.picks and trade.pickAt and FM.SnipeFollowShown then
        FM.SnipeFollowShown(key)
    elseif rest > 0 then
        FM.SnipeFollowPlan({}, FM.Now(), true)
    end
    less = {}
end

---------------------------------------------------------------- what the sniper bought for a vendor share

-- R.snipedVendor = { "t,key,qty,char", ... }, oldest first: of the purchase log's lines (R.buys), the units bought for vendor
-- shares of picks. As old as that log at most
function FM.LogVendorSnipe(key, qty)
    local r = FM.R()
    if type(r.snipedVendor) ~= "table" then r.snipedVendor = {} end
    local list = r.snipedVendor
    list[#list + 1] = string_format("%d,%s,%d,%s", FM.Now(), key, qty, FM.PlayerName())
    local oldest = type(r.buys) == "table" and r.buys[1] and tonumber(r.buys[1]:match("^(%d+),")) or 0
    while list[1] and (tonumber(tostring(list[1]):match("^(%d+),")) or 0) < oldest do table_remove(list, 1) end
end

-- The units of an item the sniper bought for vendor shares of this character since `since`
function FM.SnipedVendorSince(key, since)
    local r, me, n = FM.R(), FM.PlayerName(), 0
    local list = r and type(r.snipedVendor) == "table" and r.snipedVendor or EMPTY
    for i = #list, 1, -1 do
        local t, k, qty, who = tostring(list[i]):match("^(%d+),([^,]+),(%d+),(.*)$")
        if t and tonumber(t) < since then break end
        if t and k == key and who == me then n = n + tonumber(qty) end
    end
    return n
end

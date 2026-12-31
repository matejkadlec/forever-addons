-- A small market for a whole pass of ForeverFreeMarket's marketplace (trade/calc/Triggers.lua FM.RequestPass): every step of it has
-- something to work out. Used by the tests of what a pass costs (perf_test.lua), of a new plan on the rows kept
-- (planrows_test.lua) and of how often it splits a record (splits_test.lua).
--   * Tester (logged in, Leatherworking 150 of 175) knows the belt (2 leather), the vest (3 cured leather, 1 thread), the
--     cured leather itself (1 leather) and may learn the boots; Bankalt knows the belt too and alone the hat
--   * the vendor sells thread (a material) and a spice it makes a profit with at the AH
--   * the cloth has 5 units listed far under its usual price: a flip; 12 more items have no flip
--   * every item has five days of records, four hours apart, with sales
local H = require("harness")
local F = require("fixtures")

local M = {}
local B = F.Base36

local NOW_MINUTES = 400000
local ME, ALT = "Player-1-0000000A", "Player-1-0000000B"
M.LEATHER, M.CURED, M.THREAD, M.SPICE, M.CLOTH = "7392", "2010", "2320", "2678", "700"
M.BELT, M.VEST, M.BOOTS, M.HAT = "2001", "2002", "2003", "2004"

M.FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Characters.lua", "scan/Diff.lua", "scan/Snapshot.lua",
    "scan/Ledger.lua", "scan/Search.lua", "trade/sources/", "trade/Places.lua", "trade/Cost.lua", "trade/Week.lua",
    "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/" }

-- An item's records: 30 deep scans four hours apart up to now, the last at `unit`, those before at `older`, `sold` bought in
-- each
local function Records(unit, qty, sold, older)
    local list = {}
    for i = 29, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        local price = i > 0 and older or unit
        f[1] = "r" .. B(NOW_MINUTES - i * 240)
        f[2], f[3], f[4], f[5], f[6], f[7], f[9] = B(price), B(qty), B(3), B(30), B(40), B(price), B(240)
        f[10], f[11], f[12], f[22] = B(sold), B(3), B(sold * price), B(sold)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- The snapshot's listings of an item: one auction of others per level ({ unit, units })
local function Listed(levels)
    local parts = {}
    for i, level in ipairs(levels) do
        parts[i] = F.Fingerprint({ owner = "x" .. i, count = level[2], buyout = level[1] * level[2], band = 3 })
    end
    return table.concat(parts, ",")
end

local function Recipe(id, itemId, learned, ...)
    return { id = id, itemId = itemId, learned = learned, reagents = { ... } }
end

-- What the market holds: { listings, usual price, units sold per record }
local MARKET = {
    [M.LEATHER] = { { { 90, 400 }, { 110, 2000 } }, 120, 400 },
    [M.CURED] = { { { 160, 300 }, { 170, 900 } }, 165, 200 },
    [M.THREAD] = { { { 900, 40 } }, 900, 10 },
    [M.SPICE] = { { { 2500, 60 } }, 2600, 80 },
    [M.CLOTH] = { { { 4000, 2 }, { 6000, 3 }, { 10000, 55 } }, 10000, 27 },
    [M.BELT] = { { { 2000, 30 } }, 2100, 40 },
    [M.VEST] = { { { 9000, 20 } }, 9200, 30 },
    [M.BOOTS] = { { { 5000, 20 } }, 5200, 30 },
    [M.HAT] = { { { 7000, 20 } }, 7100, 30 },
}
for i = 1, 12 do MARKET[tostring(900 + i)] = { { { 1000 + i, 50 } }, 1010 + i, 5 } end
M.FEW = "907" -- cheap units with too few buyers for a flip: a row only for an amount you set
table.insert(MARKET[M.FEW][1], 1, { 800, 5 })

-- The AddOn with the market's snapshot, files more than M.FILES when given; env.castTime and the settings are the test's
-- to change
function M.Load(files, before)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files or M.FILES, before)
    H.SoldBefore(FM) -- batches larger than a first one (FRV-956)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.UnitName = function() return "Tester" end
    env.UnitNameUnmodified = function() return "Tester" end
    env.UnitGUID = function() return ME end
    env.UnitLevel = function() return 60 end
    env.GetMoney = function() return 5000000 end
    local equip = { [M.BELT] = true, [M.VEST] = true, [M.BOOTS] = true, [M.HAT] = true }
    env.C_Item = {
        GetItemMaxStackSizeByID = function(id) return equip[tostring(id)] and 1 or 20 end,
        GetItemInfo = function(id) return "Item " .. tostring(id), nil, 1, 1, 0, "", "", 20, "", nil, 40 end,
        RequestLoadItemDataByID = function() end,
    }
    env.C_TooltipInfo = { GetItemByID = function() return nil end }
    env.C_Spell = { GetSpellInfo = function() return { castTime = 3000 } end }
    FM.InitializeSavedData()
    H.AutoRefresh(FM, true) -- Auto-refresh on: a plan asked for is made (off: heldplan_test.lua)
    FM.SuffixUnknown = function() return false end
    local r = FM.R()
    r.charInfo.Tester = { guid = ME }
    r.charInfo.Bankalt = { guid = ALT, full = "Bankalt", class = "MAGE", level = 40, lwSpec = "", seen = env.clock - 100 }
    local leather, cured, thread = { id = 7392, n = 2 }, { id = 2010, n = 3 }, { id = 2320, n = 1 }
    env.ForeverArtisanLeatherworkingDB = { chars = {
        ["Tester--0000000A"] = { skill = 150, skillMax = 175, scanned = env.clock - 60, recipes = {
            ["Belt"] = Recipe(1, 2001, true, leather), ["Cured Leather"] = Recipe(2, 2010, true, { id = 7392, n = 1 }),
            ["Vest"] = Recipe(3, 2002, true, cured, thread), ["Boots"] = Recipe(4, 2003, false, leather) } },
        ["Bankalt--0000000B"] = { skill = 210, skillMax = 225, scanned = env.clock - 60, recipes = {
            ["Belt"] = Recipe(1, 2001, true, leather), ["Hat"] = Recipe(5, 2004, true, leather, thread) } },
    } }
    env.ForeverArtisanContactsDB = { entries = {
        t1 = { kind = "trainer", name = "Trainer Tom", zone = "Town", skills = {
            { name = "Boots", skillReq = "Leatherworking 100", priceCopper = 500, status = "available" } } },
        v1 = { kind = "vendor", name = "Vendor Vic", zone = "Town", items = {
            { itemId = 2320, name = "Thread", priceCopper = 100, stack = 1 },
            { itemId = 2678, name = "Spice", priceCopper = 800, stack = 1 } } },
    } }
    local fp = {}
    for key, m in pairs(MARKET) do
        fp[key] = Listed(m[1])
        r.items[key] = { d = Records(m[1][1][1], 60, m[3], m[2]) }
        r.names[key] = "Item " .. key
    end
    r.last = { t = env.clock, fp = fp }
    return FM, env
end

-- A deep scan of the market as it stands (scan/Snapshot.lua), not saved yet
function M.Snapshot(FM)
    local snap = FM.NewSnapshot("fm")
    for key, m in pairs(MARKET) do
        for i, level in ipairs(m[1]) do FM.SnapshotAdd(snap, key, "", level[2], level[1] * level[2], "x" .. i, 3) end
    end
    return snap
end

-- Everything asked for runs to its end
function M.Settle(FM, env)
    for _ = 1, 50 do
        env.FlushTimers()
        if not FM.TradeBusy() then break end
    end
    H.eq(FM.TradeBusy(), false, "nothing runs any more")
    H.eq(FM.trade.err, nil, "the pass ran through")
end

-- The rows and the plan of a pass's result as text: keys sorted, functions, when it was made and the pass's own notes
-- left out, so two passes that make the same numbers read the same
local ROWS = { "crafts", "past", "learn", "vendor", "flips", "setRows", "flipVendorWhy", "flipGoneWhy", "pastScans" }
local function Text(value, out, seen)
    if type(value) == "table" then
        if seen[value] then out[#out + 1] = "<seen>" return end
        seen[value] = true
        local keys = {}
        for k, v in pairs(value) do
            if type(v) ~= "function" and (type(k) == "string" or type(k) == "number") then keys[#keys + 1] = k end
        end
        table.sort(keys, function(a, b)
            if type(a) == type(b) then return a < b end
            return type(a) == "number"
        end)
        out[#out + 1] = "{"
        for _, k in ipairs(keys) do
            out[#out + 1] = tostring(k) .. "="
            Text(value[k], out, seen)
            out[#out + 1] = " "
        end
        out[#out + 1] = "}"
        seen[value] = nil
    else
        out[#out + 1] = type(value) == "number" and string.format("%.10g", value) or tostring(value)
    end
end

-- One value of it the same way
function M.ValueText(value)
    local out = {}
    Text(value, out, {})
    return table.concat(out)
end

function M.Text(FM, trade)
    local out = {}
    for _, field in ipairs(ROWS) do
        out[#out + 1] = "\n" .. field .. " "
        Text(trade[field], out, {})
    end
    for _, field in ipairs(FM.PICK_FIELDS) do
        if field ~= "pickAt" then
            out[#out + 1] = "\n" .. field .. " "
            Text(trade[field], out, {})
        end
    end
    return table.concat(out)
end

return M

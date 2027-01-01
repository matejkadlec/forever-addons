-- ForeverFreeMarket trade/sources/, trade/calc/, trade/Places.lua: a vendor's limited item that was sold out at your
-- visit (FRV-714).
-- Rules:
--   * ForeverArtisan saves the units left at your visit (limited): 0 is sold out, a limited offer with nothing in stock;
--     only none saved or a negative number is no limit
--   * sold out, it is no vendor price (a material's, a tool's), no Vendor flip and no vendor pick, also not one whose
--     number you set; another vendor's offer in stock counts instead, also a dearer one
--   * for the flip rule vendors sell it with limited stock: an AH flip only under the cheapest of their prices
--   * its vendor is never named as the nearest one; Track leads to one with stock first
--   * a pattern sold out there stays a way to learn the recipe, and its line says so
-- The prices are copper.

local H = require("harness")
local M = require("passmarket")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/sources/",
    "trade/Places.lua" }
local ITEM = "301"

local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- vendors: { { name, copper, limited }, ... } in Stormwind City, each with the item alone
local function Load(vendors)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.UnitFactionGroup = function() return "Alliance", "Alliance" end
    env.maps = { [1453] = { name = "Stormwind City", mapType = 3 } }
    env.playerMap = 1453
    env.C_Item = { GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end }
    local entries = {}
    for i, v in ipairs(vendors) do
        entries["vendor:" .. i] = { kind = "vendor", npcId = 100 + i, name = v[1], zone = "Stormwind City", mapID = 1453,
            x = 50, y = 50, faction = "Alliance",
            items = { { itemId = tonumber(ITEM), name = "Item", priceCopper = v[2], stack = 1, limited = v[3] } } }
    end
    env.ForeverArtisanContactsDB = { entries = entries }
    FM.VendorsNewPass()
    return FM, env
end

H.test("sold-out vendor offer: a limited offer with nothing in stock, no price", function()
    local FM = Load({ { "Bob", 1000, 0 } })
    local v = FM.Sources().vendors[ITEM]
    H.same({ v.unlimited == nil, v.best.limited, #v.offers }, { true, 0, 1 }, "limited, sold out")
    H.eq(FM.VendorUnit(ITEM, false), nil, "no price for a material")
    H.eq(FM.VendorUnit(ITEM), nil, "and none where limited stock counts")
    H.same({ FM.VendorSold(ITEM) }, { "limited", 1000 }, "the flip rule: vendors sell it with limited stock")
    for _, limited in ipairs({ "none", -1 }) do
        FM = Load({ { "Bob", 1000, tonumber(limited) } })
        H.eq(FM.VendorUnit(ITEM, false), 1000, "no limit: " .. tostring(limited))
        H.same({ FM.VendorSold(ITEM) }, { "unlimited", 1000 }, "for the flip rule too: " .. tostring(limited))
    end
end)

H.test("sold-out vendor offer: a vendor with stock counts instead, also a dearer one", function()
    local FM = Load({ { "Bob", 1000, 0 }, { "Ann", 1200, 3 } })
    local unit, offer = FM.VendorUnit(ITEM)
    H.same({ unit, offer.npc }, { 1200, "Ann" }, "Ann has 3")
    H.eq(FM.VendorUnit(ITEM, false), nil, "neither supplies a batch")
    H.same({ FM.VendorSold(ITEM) }, { "limited", 1000 }, "the flip rule: the cheapest of their prices")
    FM = Load({ { "Bob", 1000, 0 }, { "Ann", 1200, -1 } })
    H.eq((FM.VendorUnit(ITEM)), 1200, "Ann without a limit")
    H.eq((FM.VendorUnit(ITEM, false)), 1200, "for a material too")
    H.eq(FM.Sources().vendors[ITEM].best.npc, "Ann", "the offer a Vendor flip takes")
end)

H.test("sold-out vendor offer: its vendor is never the nearest one, Track leads to one with stock", function()
    local FM = Load({ { "Bob", 1000, 0 } })
    local near = FM.VendorsNear(ITEM)
    H.same({ near.count, #near.list, near.only == nil }, { 1, 0, true }, "known to sell it, never named")
    H.eq(Plain(FM.AtVendor(ITEM, 1100, { npc = "Cid", unit = 1100 })), "at vendor (11s 0c each)", "a step that buys it elsewhere")
    H.eq(FM.TrackTarget(ITEM).npc, "Bob", "Track: nobody else is known to sell it")
    FM = Load({ { "Bob", 1000, 0 }, { "Ann", 1200, 3 } })
    H.eq(FM.TrackTarget(ITEM).npc, "Ann", "Track: the one with stock")
end)

-- The market of the whole-pass tests: its spice is a vendor resell, its thread a vendor material
H.test("sold-out vendor offer: no Vendor flip, no vendor pick, the material from the AH", function()
    local function Pass(limited, set)
        local FM, env = M.Load()
        for _, it in ipairs(env.ForeverArtisanContactsDB.entries.v1.items) do it.limited = limited end
        if set then FM.SaveSetPick(M.SPICE, { n = 4, from = "vendor", added = true, pos = 1, at = env.clock, since = env.clock }) end
        FM.RequestPass("refresh")
        M.Settle(FM, env)
        local found = { vendor = false, flip = false, pick = false }
        for _, row in ipairs(FM.trade.vendor) do found.vendor = found.vendor or row.key == M.SPICE end
        for _, row in ipairs(FM.FlipTabRows(FM.trade)) do found.flip = found.flip or row.key == M.SPICE and row.kind == "vendor" end
        for _, p in ipairs(FM.trade.picks) do found.pick = found.pick or p.key == M.SPICE and p.kind == "vendor" end
        local vest
        for _, row in ipairs(FM.trade.crafts) do if row.key == M.VEST then vest = row end end
        for _, part in ipairs(vest.parts) do if part.key == M.THREAD then found.thread = part.src end end
        return found
    end
    H.same(Pass(5, true), { vendor = true, flip = true, pick = true, thread = "ah" }, "5 in stock, a number of yours")
    H.same(Pass(nil, true), { vendor = true, flip = true, pick = true, thread = "vendor" }, "no limit")
    H.same(Pass(0, true), { vendor = false, flip = false, pick = false, thread = "ah" }, "sold out, a number of yours")
    H.same(Pass(0), { vendor = false, flip = false, pick = false, thread = "ah" }, "sold out")
end)

H.test("sold-out vendor offer: a pattern's line says it was sold out at your visit", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "trade/sources/", "trade/Places.lua", "trade/calc/",
        H.MARKET_TABLE })
    local function Text(limited)
        local lines = {}
        FM.TipLearn({ AddLine = function(_, l) lines[#lines + 1] = l end }, { craft = { skillNow = 300, learnAll = {
            { kind = "vendor", price = 1000, req = 150, where = "Bob, Stormwind City", limited = limited } } } })
        return table.concat(lines, "\n")
    end
    H.eq(Text(0):find(", sold out at your visit", 1, true) ~= nil, true, Text(0))
    H.eq(Text(2):find(", limited stock", 1, true) ~= nil, true, Text(2))
    H.eq(Text(nil):find("stock", 1, true) or Text(nil):find("sold out", 1, true), nil, Text(nil))
end)

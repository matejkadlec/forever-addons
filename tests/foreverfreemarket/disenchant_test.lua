-- ForeverFreeMarket trade/Disenchant.lua: what disenchanting a piece of gear gives (FRV-550).
-- Rules:
--   * only green, blue and epic weapons and armor whose item level lies in a band of trade/DisenchantData.lua; the value is
--     the average of its materials at what they sell for: the lower of listing and usual price after the 5% cut, a
--     vendor's price when that is more, the usual price alone while none is listed; no value while one has no price
--   * a piece the client flags as not to be disenchanted (the enchanters' own wands) has no line, no value and no floor
--   * an enchanter: the logged-in character by its own skill, others of the realm by the skill ForeverArtisan last saw
--     (its record of the character first; recipes alone prove nothing), those only with "Count my other characters"
--   * the tooltip's line: with an enchanter or "Show disenchant value"; green above what a vendor pays and, unless the
--     piece is bound, what the AH leaves; a missing price is named; Shift adds the materials, the likeliest first; a
--     bound piece in the bags of a character who is no enchanter says so and is never green
--   * "Sell at least" and an unsold craft of Level up count the higher of vendor and disenchanting with an enchanter,
--     and name it; without one every number is as before, also with the setting on. Vendor only: a vendor alone
--   * an item the client has not loaded yet: no line, asked for once, and news for the rows when it comes

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "core/ItemAnswers.lua", "scan/Characters.lua", "scan/GatherLog.lua",
    "trade/sources/Patterns.lua", "trade/sources/Items.lua", "trade/DisenchantData.lua", "trade/SkillUp.lua", "trade/Leveling.lua", "trade/LevelSpans.lua",
    "trade/Listings.lua", "trade/Crafts.lua", "trade/Cost.lua", "trade/Disenchant.lua", "trade/Pool.lua", "ui/Tooltip.lua" }
local NOW = 1800000000
local DUST, ESSENCE, SHARD = "10940", "10938", "10978"

-- item ID -> { name, quality, item level, class, vendor price, bind type }
local ITEMS = {
    [2001] = { "Harvester's Pants", 2, 15, 4, 532, 1 },    -- green armor, binds on pickup (a quest reward)
    [2002] = { "Tribal Vest", 2, 10, 4, 100, 2 },          -- green armor that binds when equipped
    [2003] = { "Tribal Bow", 2, 15, 2, 100, 2 },           -- green weapon
    [2004] = { "Blue Band", 3, 22, 4, 100, 2 },
    [2005] = { "Epic Blade", 4, 42, 2, 100, 2 },
    [2006] = { "White Shirt", 1, 15, 4, 100, 0 },
    [2007] = { "Low Epic", 4, 39, 2, 100, 2 },             -- under the first epic band
    [2008] = { "Green Potion", 2, 15, 0, 100, 0 },
    [11287] = { "Lesser Magic Wand", 2, 15, 2, 110, 2 },   -- green, in a band, but flagged by the client
}

-- A session of "Ada"; o: skill (her Enchanting), unloaded (items the client has not loaded), settings
local function Session(o)
    o = o or {}
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local state = { ah = { [DUST] = 101, [ESSENCE] = 201, [SHARD] = 1001 }, usual = {}, vendor = {}, unloaded = o.unloaded or {}, asked = 0 }
    env.clock = NOW
    env.UnitName = function() return "Ada" end
    env.UnitNameUnmodified = function() return "Ada" end
    env.UnitGUID = function() return "Player-1-0000000A" end
    env.GetProfessions = function() return 1 end
    env.GetProfessionInfo = function() return "Enchanting", 0, o.skill or 0, 75, 0, 0, o.skill and 333 or 165 end
    env.ITEM_SOULBOUND = "Soulbound"
    env.C_Item = env.C_Item or {}
    env.C_Item.GetItemInfoInstant = function(id)
        local i = ITEMS[tonumber(id)]
        if i then return tonumber(id), "", "", "", 0, i[4], 0 end
    end
    env.C_Item.GetItemInfo = function(id)
        local i = ITEMS[tonumber(id)]
        state.asked = state.asked + 1
        if i and not state.unloaded[tonumber(id)] then
            return i[1], "", i[2], i[3], 1, "", "", 1, "", 0, i[5], i[4], 0, i[6]
        end
    end
    env.C_Item.GetItemNameByID = function(id) return ({ [DUST] = "Strange Dust", [ESSENCE] = "Lesser Magic Essence" })[tostring(id)] end
    FM.InitializeSavedData()
    for k, v in pairs(o.settings or {}) do FM.GetSettings()[k] = v end
    FM.FreshUnitPrice = function(key) return state.ah[key] end
    FM.UsualPrice = function(key) return state.usual[key] end
    FM.MinListPrice = function() return 1 end
    FM.FarmSellPrice = function(listing, usual) return usual and usual < listing and usual or listing end
    FM.VendorPays = function(key) return state.vendor[key] or ITEMS[tonumber(key)] and ITEMS[tonumber(key)][5] end
    function state.Moved() FM.dataVersion = (FM.dataVersion or 0) + 1 end
    return FM, env, state
end

local function Plain(text) return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- The line with its text without colors
local function Line(FM, ...)
    local line = FM.DisenchantLine(...)
    if line then line.text = Plain(line.text) end
    return line
end

local function Near(a, b, what) H.eq(type(a) == "number" and math.abs(a - b) < 1e-6, true, what .. ": " .. tostring(a) .. " for " .. b) end

H.test("disenchant: the value of a green, a blue and an epic by their band", function()
    local FM, _, state = Session()
    -- dust sells at 100, essence at 200, a shard at 1000, 5% less each
    Near(FM.DisenchantValue("2002"), (0.8 * 1.5 * 100 + 0.2 * 1.5 * 200) * 0.95, "green armor of level 10")
    Near(FM.DisenchantValue("2003"), (0.2 * 1.5 * 100 + 0.8 * 1.5 * 200) * 0.95, "a green weapon gives essences")
    Near(FM.DisenchantValue("2004"), 1000 * 0.95, "a blue one shard")
    state.ah["11177"] = 2001
    state.Moved()
    Near(FM.DisenchantValue("2005"), 3 * 2000 * 0.95, "an epic 2 to 4 shards")
    for _, key in ipairs({ "2006", "2007", "2008" }) do
        H.same({ FM.DisenchantValue(key) }, { nil, false }, "nothing for " .. ITEMS[tonumber(key)][1])
    end
end)

H.test("disenchant: a material at the lower of listing and usual price, at the usual one while none is listed", function()
    local FM, _, state = Session()
    state.usual[DUST] = 50
    Near(FM.DisenchantValue("2002"), (0.8 * 1.5 * 50 + 0.2 * 1.5 * 200) * 0.95, "a listing above its week")
    state.ah[DUST] = nil
    state.Moved()
    Near(FM.DisenchantValue("2002"), (0.8 * 1.5 * 50 + 0.2 * 1.5 * 200) * 0.95, "none listed")
    state.usual[DUST] = nil
    state.Moved()
    local value, band, missing = FM.DisenchantValue("2002")
    H.same({ value, band ~= nil and band ~= false, missing }, { nil, true, DUST }, "no price: no value, the material named")
    state.vendor[DUST] = 7
    state.Moved()
    Near(FM.DisenchantValue("2002"), 0.8 * 1.5 * 7 + 0.2 * 1.5 * 200 * 0.95, "what a vendor pays, without a cut")
end)

H.test("disenchant: a piece the game refuses to disenchant has no line and no value", function()
    local FM = Session({ skill = 5, settings = { disenchantTooltip = true } })
    H.eq(FM.DisenchantValue("2003") ~= nil, true, "a bow of its class, quality and item level has one")
    H.same({ FM.DisenchantValue("11287") }, { nil, false }, "the wand has none")
    H.eq(FM.DisenchantLine("11287", true), false, "no line")
    H.eq(FM.DisenchantFor("11287"), nil, "no floor")
end)

H.test("disenchant: who is an enchanter", function()
    H.eq(Session().HasEnchanter(), false, "no Enchanting")
    local FM = Session({ skill = 5 })
    H.same({ FM.HasEnchanter(), FM.HasEnchanter("Ada"), FM.HasEnchanter("Bea") }, { true, true, false }, "the logged-in character, any skill")
    local function Other(account, data, others)
        local M, env = Session({ settings = { otherChars = others } })
        M.OtherCharsOn = function() return others ~= false end
        M.R().charInfo.Bea = { guid = "Player-1-0000000B", full = "Bea", seen = NOW }
        env.ForeverArtisanSettings = { account = { chars = { ["Bea--0000000B"] = account } } }
        env.ForeverArtisanEnchantingDB = { chars = { ["Bea--0000000B"] = data } }
        return M.HasEnchanter(), M.HasEnchanter("Bea"), M.HasEnchanter("Ada")
    end
    H.same({ Other({ trades = { enchanting = 5 } }) }, { true, true, false }, "another one by ForeverArtisan's record")
    H.same({ Other(nil, { skill = 40 }) }, { true, true, false }, "or by its Enchanting data")
    H.same({ Other({ trades = { cooking = 5 } }, { skillMax = 225, recipes = { a = {} } }) }, { false, false, false },
        "saved recipes without a skill are no enchanter")
    H.same({ Other({ trades = { enchanting = 5 } }, nil, false) }, { false, false, false }, "not counted: other characters are off")
end)

H.test("disenchant line: when it shows, its color and its words", function()
    local FM, _, state = Session()
    H.eq(Line(FM, "2002"), false, "no enchanter, the setting off")
    FM = Session({ settings = { disenchantTooltip = true } })
    H.eq(Line(FM, "2002").text, "about 1s 71c (estimate)", "the setting on")
    H.eq(Line(FM, "2006"), false, "a white shirt: none")
    FM, _, state = Session({ skill = 5 })
    local line = Line(FM, "2002")
    H.same({ line.text, line.color[1], line.note }, { "about 1s 71c (estimate)", 0.25, nil }, "above the vendor's 1s, none on the AH: green")
    state.ah["2002"] = 200
    H.eq(Line(FM, "2002").color[1], 1, "the AH leaves 1s 90c: white")
    H.eq(Line(FM, "2002", false, true).color[1], 0.25, "soulbound: only the vendor counts")
    H.eq(Line(FM, "2001").color[1], 1, "a quest reward a vendor pays 5s 32c for")
    H.eq(Line(FM, "2003", true).note, "Lesser Magic Essence 1-2 (80%), Strange Dust 1-2 (20%)", "Shift: the materials")
    state.ah[ESSENCE] = nil
    state.Moved()
    H.eq(Line(FM, "2002").text, "no price for Lesser Magic Essence", "a material without a price")
end)

H.test("disenchant line: a bound piece in the bags of a character who is no enchanter", function()
    local FM = Session({ settings = { disenchantTooltip = true } })
    local line = Line(FM, "2002", false, true)
    H.same({ line.text, line.color[1] }, { "about 1s 71c (estimate, this character cannot)", 1 }, "never green")
    H.eq(Line(FM, "2001").text, "about 1s 71c (estimate, this character cannot)", "one that binds on pickup")
end)

H.test("disenchant: an item the client has not loaded is asked for once and is news when it comes", function()
    local FM, env, state = Session({ skill = 5, unloaded = { [2002] = true } })
    H.eq(Line(FM, "2002"), nil, "not known yet")
    state.unloaded = {}
    local before = FM.itemsVersion
    env.FireEvent("GET_ITEM_INFO_RECEIVED", 2002, true)
    H.eq(FM.itemsVersion, before + 1, "the rows are computed again")
    state.unloaded = { [2002] = true }
    H.eq(Line(FM, "2002").text, "about 1s 71c (estimate)", "kept when the client forgets the item")
end)

H.test("disenchant on item tooltips: the line, also on a soulbound piece", function()
    local function Shown(data, id)
        local FM, env = Session({ skill = 5 })
        local out, post = {}, nil
        env.Enum = { TooltipDataType = { Item = 0 } }
        env.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end }
        local tip = { AddLine = function(_, text) out[#out + 1] = Plain(text) end, AddDoubleLine = function(_, a, b) out[#out + 1] = a .. "|" .. b end }
        env.GameTooltip = tip
        FM.CostInfo, FM.OtherCharsStock = nil, nil
        FM.R()
        env.geterrorhandler = function() return error end
        FM.HookTooltips()
        data.id = id
        post(tip, data)
        return out
    end
    H.same(Shown({ lines = { { leftText = "Harvester's Pants" }, { leftText = "Soulbound" } } }, 2001),
        { " ", "Disenchant: about 1s 71c (estimate)" }, "a soulbound green")
    H.same(Shown({}, 2006), {}, "nothing on a white one")
end)

H.test("sell at least: the higher of vendor and disenchanting, only with an enchanter", function()
    local function Floor(o, vendor)
        local FM, env, state = Session(o)
        FM.StockUnits = function() return { ["2002"] = 1 } end
        FM.Owned = function() return 1, 1, 1, 1 end
        FM.NeverSellable = function() return false end
        FM.RecipeOf = function() return nil end
        FM.VendorUnit = function() return nil end
        FM.PoolUpdate()
        FM.R().pool.Ada.items["2002"] = "1|0|l:" .. NOW .. ":1:0"
        state.vendor["2002"] = vendor
        local info = FM.CostInfo("2002")
        local label
        for _, l in ipairs(FM.CostLines("2002", false) or {}) do
            if l.text:find("^Sell at least") then label = Plain(l.text) end
        end
        return info.floorKind, math.floor(info.floor + 0.5), label
    end
    H.same({ Floor({ skill = 5 }) }, { "disenchant", 180, "Sell at least (disenchanting gives about 1s 71c)" }, "with an enchanter")
    H.same({ Floor({ skill = 5 }, 300) }, { "vendor", 316, "Sell at least (a vendor pays 3s 0c)" }, "a vendor pays more")
    H.same({ Floor() }, { "vendor", 105, "Sell at least (a vendor pays 1s 0c)" }, "no enchanter: as before")
    H.same({ Floor({ settings = { disenchantTooltip = true } }) }, { "vendor", 105, "Sell at least (a vendor pays 1s 0c)" },
        "nor with the setting on")
end)

H.test("level up: an unsold piece at the higher of vendor and disenchanting; the same plan without an enchanter", function()
    local function Route(o, vendorOnly)
        local FM = Session(o)
        FM.CraftYield = function() return 1 end
        FM.CraftStations = function() return {} end
        FM.SkillUpBands = function() return 100, 100, 100 end
        FM.ItemStacks = function() return false end
        local craft = { key = "2002", learned = true, char = "Ada", spell = 1 }
        local c = FM.LevelCandidate(craft, { cost = 50 }, 0)
        local route = FM.LevelPlan({ c }, 1, 11, { vendorOnly = vendorOnly })
        local st = route.stretches[1]
        return st.back, st.vendorUnits, st.disenchant ~= nil
    end
    local back, units, gives = Route({ skill = 5 })
    Near(back, 10 * 171, "10 pieces disenchanted")
    H.same({ units, gives }, { 10, true }, "the stretch says so")
    H.same({ Route({ skill = 5 }, true) }, { 1000, 10, false }, "Vendor only: the vendor")
    H.same({ Route() }, { 1000, 10, false }, "no enchanter")
    H.same({ Route({ settings = { disenchantTooltip = true } }) }, { 1000, 10, false }, "nor with the setting on")
end)

H.test("disenchant: what a plan keeps goes by the materials' prices, with an enchanter only", function()
    H.eq(Session().DisenchantPrices(), "", "none")
    local FM, _, state = Session({ skill = 5 })
    local before = FM.DisenchantPrices()
    H.eq(before, FM.DisenchantPrices(), "the same while nothing moved")
    state.ah[DUST] = 300
    state.Moved()
    H.eq(before ~= FM.DisenchantPrices(), true, "another price, another text")
end)

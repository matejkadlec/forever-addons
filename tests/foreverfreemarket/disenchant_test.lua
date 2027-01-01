-- ForeverFreeMarket trade/Disenchant.lua: what disenchanting a piece of gear gives (FRV-550).
-- Rules:
--   * only green, blue and epic weapons and armor whose item level lies in a band of trade/DisenchantData.lua; the value is
--     the average of its materials at what they sell for: the lower of listing and usual price after the 5% cut, a
--     vendor's price when that is more, the usual price alone while none is listed; no value while one has no price
--   * a piece the client flags as not to be disenchanted (the enchanters' own wands) has no line, no value and no floor
--   * an enchanter: the logged-in character by its own skill, others of the realm by the skill ForeverArtisan last saw
--     (its record of the character first; recipes alone prove nothing), those only with "Count my other characters"
--   * the tooltip's line (FRV-1299, FRV-1325): on a character with Enchanting, or with "Show disenchant value" on every one.
--     Green when it brings as much as selling the piece (the AH after the cut, or a vendor when that is more; a bound one only
--     a vendor), white when it brings less by no more than the setting allows, else red. A line per material, the likeliest
--     first; with a price missing the rest is "at least", green or grey; a bound piece on a character who cannot says so in red
--   * the allowed loss: the higher of an amount and a share in two parts, which never shrinks as the price grows; Optimized
--     counts as Maximize profit from Enchanting 60 on
--   * "Sell at least" and an unsold craft of Level up count the higher of vendor and disenchanting with an enchanter,
--     and name it; without one every number is as before, also with the setting on. Vendor only: a vendor alone
--   * an item the client has not loaded yet: no line, asked for once, and news for the rows when it comes

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "core/ItemAnswers.lua", "scan/Characters.lua", "scan/GatherLog.lua",
    "trade/sources/Patterns.lua", "trade/sources/Items.lua", "trade/DisenchantData.lua", "trade/SkillUp.lua", "trade/Leveling.lua", "trade/LevelSpans.lua",
    "trade/Listings.lua", "trade/Crafts.lua", "trade/Cost.lua", "trade/Disenchant.lua", "trade/Pool.lua", "ui/Tooltip.lua" }
local NOW = 1800000000
local DUST, ESSENCE, SHARD, GREATER = "10940", "10938", "10978", "10939"
local WHITE, GREEN, RED, GREY = { 1, 1, 1 }, { 0.25, 1, 0.25 }, { 1, 0.2, 0.2 }, { 0.5, 0.5, 0.5 }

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
    [2009] = { "Quest Bracers", 2, 18, 4, 213, 1 },        -- his three rewards: green armor of item level 16 to 20
    [2010] = { "Quest Gloves", 2, 16, 4, 275, 1 },
    [2011] = { "Quest Belt", 2, 20, 4, 337, 1 },
    [2012] = { "Level 18 Axe", 2, 18, 2, 100, 2 },         -- a green weapon of that level
    [2013] = { "Level 58 Ring", 3, 58, 4, 100, 2 },
    [11287] = { "Lesser Magic Wand", 2, 15, 2, 110, 2 },   -- green, in a band, but flagged by the client
}

-- A session of "Ada"; o: skill (her Enchanting), unloaded (items the client has not loaded), settings
local function Session(o)
    o = o or {}
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    local state = { ah = { [DUST] = 101, [ESSENCE] = 201, [SHARD] = 1001 }, usual = {}, vendor = {}, unloaded = o.unloaded or {}, asked = 0,
        names = { [DUST] = "Strange Dust", [ESSENCE] = "Lesser Magic Essence", [GREATER] = "Greater Magic Essence",
            [SHARD] = "Small Glimmering Shard", ["14344"] = "Large Brilliant Shard", ["20725"] = "Nexus Crystal", ["11177"] = "Small Radiant Shard" } }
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
    env.C_Item.GetItemNameByID = function(id) return state.names[tostring(id)] end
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

-- A session with another character of yours, "Bea", whose Enchanting ForeverArtisan last saw
local function WithBea(o, skill)
    local FM, env, state = Session(o)
    FM.OtherCharsOn = function() return true end
    FM.R().charInfo.Bea = { guid = "Player-1-0000000B", full = "Bea", seen = NOW }
    env.ForeverArtisanSettings = { account = { chars = { ["Bea--0000000B"] = { trades = { enchanting = skill } } } } }
    return FM, env, state
end

H.test("disenchant line: only on a character with Enchanting, or with the setting on every one (FRV-1325)", function()
    H.eq(Line(Session(), "2002"), false, "no enchanter, the setting off")
    local hunter = WithBea(nil, 5)
    H.same({ hunter.HasEnchanter(), Line(hunter, "2002") }, { true, false }, "another character's Enchanting shows nothing here")
    Near(hunter.DisenchantFor("2002"), 171, "but counts for the rules as before")
    H.eq(Line(Session({ skill = 5 }), "2002").text, "~1s 71c", "the enchanter itself")
    H.eq(Line(WithBea({ settings = { disenchantTooltip = true } }, 5), "2002").text, "~1s 71c", "the setting on")
    H.eq(Line(Session({ settings = { disenchantTooltip = true } }), "2002").text, "~1s 71c", "also without any enchanter")
    H.eq(Line(Session({ settings = { disenchantTooltip = true } }), "2006"), false, "a white shirt: none")
    -- learned and dropped while you play
    local o, now = {}, 1000
    local FM, env = Session(o)
    env.GetTime = function() return now end
    H.eq(Line(FM, "2002"), false, "before")
    o.skill, now = 1, now + 31
    H.eq(Line(FM, "2002").text, "~1s 71c", "learned")
    o.skill, now = nil, now + 31
    H.eq(Line(FM, "2002"), false, "dropped")
end)

H.test("disenchant line: the mock-ups of FRV-1299, and the lines add up to the first", function()
    local function Mock(mode)
        local FM, _, state = Session({ skill = 40, settings = { disenchantMode = mode } })
        state.ah = {}
        state.vendor[DUST], state.vendor[GREATER], state.vendor[SHARD] = 134.8, 536, 456 -- (a vendor's price: no cut)
        return FM
    end
    for _, mode in ipairs({ "optimized", "profit", "leveling" }) do
        for _, key in ipairs({ "2009", "2010", "2011" }) do
            local line = Line(Mock(mode), key)
            H.same({ line.text, line.color }, { "~4s 36c", GREEN }, mode .. ", a reward a vendor pays 2s 13c to 3s 37c for")
        end
    end
    local function Texts(line)
        local out = {}
        for i, text in ipairs(line.drops or {}) do out[i] = Plain(text) end
        return out
    end
    H.same(Texts(Line(Mock(), "2009", true)), { "75% Strange Dust 2-3 (1s 35c each)", "20% Greater Magic Essence 1-2 (5s 36c each)",
        "5% Small Glimmering Shard 1 (4s 56c each)" }, "its materials")
    local axe = Line(Mock(), "2012", true)
    H.same({ axe.text, Texts(axe) }, { "~6s 93c", { "75% Greater Magic Essence 1-2 (5s 36c each)", "20% Strange Dust 2-3 (1s 35c each)",
        "5% Small Glimmering Shard 1 (4s 56c each)" } }, "a weapon")
    H.eq(Line(Mock(), "2009").drops, nil, "none without details")
    -- blue and epic
    local FM, _, state = Session({ skill = 5 })
    H.same(Texts(Line(FM, "2004", true)), { "100% Small Glimmering Shard 1 (9s 50c each)" }, "a blue one")
    state.ah["11177"], state.ah["14344"], state.ah["20725"] = 2001, 3001, 100001
    state.Moved()
    H.same(Texts(Line(FM, "2005", true)), { "100% Small Radiant Shard 2-4 (19s 0c each)" }, "an epic")
    H.same(Texts(Line(FM, "2013", true)), { "99.5% Large Brilliant Shard 1 (28s 50c each)", "0.5% Nexus Crystal 1 (9g 50s 0c each)" },
        "a chance under 1%")
    -- at random prices: chance x average count x the price shown
    math.randomseed(7)
    for _ = 1, 200 do
        for _, id in ipairs({ DUST, ESSENCE, GREATER, SHARD }) do state.ah[id] = math.random(2, 90000) end
        state.Moved()
        for _, key in ipairs({ "2002", "2003", "2004", "2009", "2012" }) do
            local line = Line(FM, key, true)
            local function Copper(text)
                return (tonumber(text:match("(%d+)g")) or 0) * 10000 + (tonumber(text:match("(%d+)s")) or 0) * 100 + tonumber(text:match("(%d+)c"))
            end
            local sum = 0
            for _, text in ipairs(Texts(line)) do
                local chance, least, most, price = text:match("^([%d%.]+)%% %D+ (%d+)%-?(%d*) %((.-) each%)$")
                sum = sum + chance / 100 * (least + (most ~= "" and most or least)) / 2 * Copper(price)
            end
            H.eq(math.abs(sum - Copper(line.text)) <= #line.drops + 1e-6, true, key .. ": " .. sum .. " for " .. line.text)
        end
    end
end)

H.test("disenchant: how much less than selling still counts as even (FRV-1299)", function()
    local FM = Session()
    local S, G = 100, 10000
    -- selling brings -> white down to: Optimized under 60, Maximize profit (and Optimized from 60), Maximize leveling
    for _, row in ipairs({
        { 4 * S, 1 * S, 3 * S, 0 },
        { 20 * S, 17 * S, 19 * S, 10 * S },
        { 1 * G, 90 * S, 95 * S, 80 * S },
        { 5 * G, 4 * G + 70 * S, 4 * G + 75 * S, 4 * G + 40 * S },
        { 10 * G, 9 * G + 45 * S, 9 * G + 50 * S, 8 * G + 90 * S },
        { 12 * G + 50 * S, 11 * G + 82 * S + 50, 11 * G + 87 * S + 50, 11 * G + 15 * S },
    }) do
        local sell = row[1]
        for _, c in ipairs({ { row[2], "optimized", 59 }, { row[2], "optimized", nil }, { row[2], "nonsense", 1 }, { row[3], "profit", 1 },
            { row[3], "optimized", 60 }, { row[4], "leveling", 1 }, { row[4], "leveling", 300 } }) do
            local least, mode, skill = c[1], c[2], c[3]
            local what = sell .. " " .. mode .. " " .. tostring(skill)
            H.eq(FM.DisenchantVerdict(least, sell, mode, skill), "even", what .. ": white at " .. least)
            if least > 0 then H.eq(FM.DisenchantVerdict(least - 1, sell, mode, skill), "loss", what .. ": red 1c under it") end
            H.eq(FM.DisenchantVerdict(sell - 1, sell, mode, skill), "even", what .. ": white 1c under selling")
            H.eq(FM.DisenchantVerdict(sell, sell, mode, skill), "worth", what .. ": green at selling")
        end
    end
    for _, skill in ipairs({ 59, 60 }) do
        H.eq(FM.DisenchantVerdict(9 * G, 10 * G, "optimized", skill), "loss", "9g for 10g")
        H.eq(FM.DisenchantVerdict(12 * G, 12 * G + 50 * S, "optimized", skill), "even", "12g for 12g 50s")
    end
    for _, mode in ipairs({ "optimized", "profit", "leveling" }) do
        local last = 0
        for sell = 0, 30000 do
            local loss = FM.DisenchantLoss(sell, mode, 1)
            if loss < last then H.eq(loss, last, mode .. ": the allowed loss shrinks at " .. sell) end
            last = loss
        end
    end
end)

H.test("disenchant line: its color, against the AH, a vendor and by whose skill", function()
    local FM, _, state = Session({ skill = 5 })
    H.same(Line(FM, "2002").color, GREEN, "above the vendor's 1s, none on the AH")
    state.ah["2002"] = 200
    H.same(Line(FM, "2002").color, WHITE, "the AH leaves 1s 90c")
    H.same(Line(FM, "2002", false, true).color, GREEN, "soulbound: only the vendor counts")
    state.ah["2002"] = 10000
    H.same(Line(FM, "2002").color, RED, "the AH leaves 95s")
    state.ah["2001"] = 10000
    state.vendor["2001"] = 171
    H.same(Line(FM, "2001").color, GREEN, "one that binds on pickup: its AH price counts nothing")
    state.ah["2002"], state.vendor["2002"] = 150, 400
    H.same(Line(FM, "2002").color, WHITE, "a vendor pays more than the AH leaves: 2s 29c less")
    FM.GetSettings().disenchantMode = "profit"
    H.same(Line(FM, "2002").color, RED, "over 1s for Maximize profit")
    FM.GetSettings().disenchantMode = "broken"
    H.same(Line(FM, "2002").color, WHITE, "a wrong saved value: Optimized")
    -- the skill: the logged-in enchanter's, else the lowest of yours
    local function Color(ada, bea)
        local M, _, st = WithBea({ skill = ada, settings = { disenchantTooltip = true } }, bea)
        st.vendor["2002"] = 400
        return Line(M, "2002").color
    end
    H.same({ Color(59), Color(60) }, { WHITE, RED }, "59 and 60")
    H.same({ Color(60, 5), Color(5, 60) }, { RED, WHITE }, "the character you play goes first")
    H.same({ Color(nil, 5), Color(nil, 60) }, { WHITE, RED }, "else the other one")
    FM = Session({ settings = { disenchantMode = "broken" } })
    FM.InitializeSavedData()
    H.eq(FM.GetSettings().disenchantMode, "optimized", "and it is mended at the next login")
end)

H.test("disenchant line: a material without a price, and one whose name is not loaded", function()
    local FM, _, state = Session({ skill = 5 })
    state.ah[ESSENCE] = nil
    state.vendor["2002"] = 110
    local line = Line(FM, "2002", true)
    H.same({ line.text, line.color, Plain(line.drops[2]) }, { "at least ~1s 14c", GREEN, "20% Lesser Magic Essence 1-2 (no price)" }, "worth it already")
    state.vendor["2002"] = 120
    H.same(Line(FM, "2002").color, GREY, "the rest is not known")
    H.eq(FM.DisenchantFor("2002"), nil, "the rules know no value")
    state.ah[DUST] = nil
    state.vendor["2002"] = 0
    state.Moved()
    line = Line(FM, "2002", true)
    H.same({ line.text, line.color, line.drops }, { "no price", GREY, { "80% Strange Dust 1-2 (no price)", "20% Lesser Magic Essence 1-2 (no price)" } }, "none at all")
    state.names[DUST] = nil
    H.eq(Line(FM, "2002", true).unnamed, true, "asked again")
    state.names[DUST] = "Strange Dust"
    line = Line(FM, "2002", true)
    H.same({ line.unnamed, line.drops[1] }, { nil, "80% Strange Dust 1-2 (no price)" }, "there at the next look")
end)

H.test("disenchant line: a bound piece in the bags of a character who is no enchanter", function()
    local FM = WithBea({ settings = { disenchantTooltip = true } }, 5)
    local line = Line(FM, "2002", true, true)
    H.same({ line.text, line.color, #line.drops }, { "~1s 71c (this character cannot)", RED, 2 }, "red, with its materials")
    H.eq(Line(FM, "2001").text, "~1s 71c (this character cannot)", "one that binds on pickup")
    H.same({ Line(FM, "2002").text, Line(FM, "2002").color }, { "~1s 71c", GREEN }, "one that can be mailed")
end)

H.test("disenchant: an item the client has not loaded is asked for once and is news when it comes", function()
    local FM, env, state = Session({ skill = 5, unloaded = { [2002] = true } })
    H.eq(Line(FM, "2002"), nil, "not known yet")
    state.unloaded = {}
    local before = FM.itemsVersion
    env.FireEvent("GET_ITEM_INFO_RECEIVED", 2002, true)
    H.eq(FM.itemsVersion, before + 1, "the rows are computed again")
    state.unloaded = { [2002] = true }
    H.eq(Line(FM, "2002").text, "~1s 71c", "kept when the client forgets the item")
end)

H.test("disenchant on item tooltips: the line and its materials, also on a soulbound piece", function()
    -- post(data, id) shows a tooltip and returns its lines; o.shift: Shift is held
    local function Tooltips(o)
        local FM, env, state = Session(o)
        local out, post = {}, nil
        env.Enum = { TooltipDataType = { Item = 0 } }
        env.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end }
        env.IsShiftKeyDown = function() return o.shift end
        FM.CostInfo, FM.OtherCharsStock = nil, nil
        FM.R()
        env.geterrorhandler = function() return error end
        env.GameTooltip = {}
        FM.HookTooltips()
        return function(data, id)
            out = {}
            data.id = id
            env.GameTooltip = { AddLine = function(_, text) out[#out + 1] = Plain(text) end, AddDoubleLine = function(_, a, b) out[#out + 1] = a .. "|" .. b end }
            post(env.GameTooltip, data)
            return out
        end, FM, state
    end
    local DUST_LINE, ESSENCE_LINE = "  80% Strange Dust 1-2 (95c each)", "  20% Lesser Magic Essence 1-2 (1s 90c each)"
    local Show, FM, state = Tooltips({ skill = 5 })
    local bound = { lines = { { leftText = "Harvester's Pants" }, { leftText = "Soulbound" } } }
    H.same(Show(bound, 2001), { " ", "Disenchant: ~1s 71c", DUST_LINE, ESSENCE_LINE }, "a soulbound green, without Shift")
    H.same(Show({}, 2006), {}, "nothing on a white one")
    state.names[DUST] = nil
    FM.ViewChanged()
    H.eq(Show({}, 2002)[3], "  80% item:10940 1-2 (95c each)", "a name not loaded yet")
    state.names[DUST] = "Strange Dust"
    H.eq(Show({}, 2002)[3], DUST_LINE, "there at the next look, not kept for 10 seconds")
    local o = { skill = 5, settings = { disenchantDrops = false } }
    Show = Tooltips(o)
    H.same(Show({}, 2002), { " ", "Disenchant: ~1s 71c" }, "Show what it can give off")
    o.shift = true
    H.same(Show({}, 2002), { " ", "Disenchant: ~1s 71c", DUST_LINE, ESSENCE_LINE }, "and Shift held")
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
    H.same({ Floor({ skill = 5 }) }, { "disenchant", 180, "Sell at least (disenchanting gives ~1s 71c)" }, "with an enchanter")
    H.same({ Floor({ skill = 5 }, 300) }, { "vendor", 316, "Sell at least (a vendor pays 3s 0c)" }, "a vendor pays more")
    H.same({ Floor() }, { "vendor", 105, "Sell at least (a vendor pays 1s 0c)" }, "no enchanter: as before")
    H.same({ Floor({ settings = { disenchantTooltip = true } }) }, { "vendor", 105, "Sell at least (a vendor pays 1s 0c)" },
        "nor with the setting on")
    for _, mode in ipairs({ "profit", "leveling" }) do
        H.same({ Floor({ skill = 5, settings = { disenchantMode = mode } }) }, { "disenchant", 180, "Sell at least (disenchanting gives ~1s 71c)" },
            "the color's choice changes no number: " .. mode)
    end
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
    H.same({ Route({ skill = 5, settings = { disenchantMode = "leveling" } }) }, { back, units, gives }, "whatever the color's choice")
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

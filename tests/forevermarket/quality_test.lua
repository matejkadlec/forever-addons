-- ForeverMarket core/Store.lua, ui/Table.lua: an item name's quality color (FRV-275). Rules:
--   * a name is drawn in the item's quality color: the client's quality (C_Item.GetItemQualityByID), else the one saved
--     when it was last known (R.quality[itemID]: an item's quality never changes), else white
--   * a quality the client answers is saved when it is new; so is the quality of an item whose name is learned
--   * an item drawn with neither is asked for (C_Item.RequestLoadItemDataByID, through the name queue); when its data
--     arrives (ITEM_DATA_LOAD_RESULT / GET_ITEM_INFO_RECEIVED) its quality is saved and FM.QualityArrived is told,
--     which draws the market table's shown rows again; a failed load saves nothing
-- What the client's cache holds after a /reload is the in-game test's job.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Calc.lua",
    "trade/Listings.lua", "trade/Picks.lua", "ui/Table.lua" }
local WHITE = "|cFFFFFFFF"
local HEX = { [1] = "ffffffff", [2] = "ff1eff00", [3] = "ff0070dd" }
local ROD, QUIVER, TWIG = 264021, 264043, 7371

-- The client: env.client[itemID] = quality while it has loaded the item; its loads asked for in env.requested
local function Load()
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    env.client, env.names, env.requested = {}, {}, {}
    env.C_Item = {
        GetItemQualityByID = function(id) return env.client[id] end,
        GetItemQualityColor = function(q) return 1, 1, 1, HEX[q] end,
        GetItemNameByID = function(id) return env.names[id] end,
        RequestLoadItemDataByID = function(id) env.requested[#env.requested + 1] = id end,
    }
    return FM, env, FM.R()
end

H.test("quality: the client's, else the saved one, else white", function()
    local FM, env, r = Load()
    env.client[ROD] = 2
    H.eq(FM.ItemQuality(tostring(ROD)), 2, "the client's")
    H.eq(r.quality[tostring(ROD)], 2, "saved")
    H.eq(FM.ItemTitle(tostring(ROD)):find("|c" .. HEX[2], 1, true) ~= nil, true, "the name green")
    -- a later session: the client has not loaded it yet
    env.client[ROD] = nil
    H.eq(FM.ItemTitle(tostring(ROD)):find("|c" .. HEX[2], 1, true) ~= nil, true, "still green from the saved quality")
    env.FlushTimers()
    H.same(env.requested, {}, "a saved quality asks the client for nothing")
    H.eq(FM.ItemTitle(tostring(TWIG)):find(WHITE, 1, true) ~= nil, true, "neither: white")
    H.eq(FM.ItemQuality("x"), nil, "no item: no quality")
end)

H.test("quality: an item drawn white is asked for, its arrival is saved and redraws once", function()
    local FM, env, r = Load()
    local arrived = {}
    FM.QualityArrived = function(itemID) arrived[#arrived + 1] = itemID end
    H.eq(FM.ItemQuality(tostring(TWIG)), nil, "not known")
    env.FlushTimers()
    H.same(env.requested, { TWIG }, "asked for through the name queue")
    env.client[TWIG] = 3
    env.FireEvent("ITEM_DATA_LOAD_RESULT", TWIG, true)
    H.eq(r.quality[tostring(TWIG)], 3, "saved when it arrives")
    H.same(arrived, { TWIG }, "the table is told")
    env.FireEvent("GET_ITEM_INFO_RECEIVED", TWIG, true)
    H.same(arrived, { TWIG }, "once")
    -- an item nobody drew: its data arriving changes nothing
    env.client[QUIVER] = 2
    env.FireEvent("ITEM_DATA_LOAD_RESULT", QUIVER, true)
    H.eq(r.quality[tostring(QUIVER)], nil, "not saved")
    -- a failed load
    H.eq(FM.ItemQuality(tostring(ROD)), nil, "not known")
    env.FireEvent("ITEM_DATA_LOAD_RESULT", ROD, false)
    H.eq(r.quality[tostring(ROD)], nil, "nothing saved")
    H.same(arrived, { TWIG }, "and nothing redrawn")
end)

H.test("quality: a learned name keeps its item's quality", function()
    local FM, env, r = Load()
    env.names[QUIVER], env.client[QUIVER] = "Craftsman's Writ: Heavy Quiver", 2
    FM.LearnName(tostring(QUIVER), "Craftsman's Writ: Heavy Quiver")
    H.eq(r.names[tostring(QUIVER)], "Craftsman's Writ: Heavy Quiver", "the name")
    H.eq(r.quality[tostring(QUIVER)], 2, "and its quality")
    -- a name the client does not know yet: both come with the item's data
    FM.LearnName(tostring(ROD), "Craftsman's Writ: Golden Rod")
    env.FlushTimers()
    env.names[ROD], env.client[ROD] = "Craftsman's Writ: Golden Rod", 2
    env.FireEvent("ITEM_DATA_LOAD_RESULT", ROD, true)
    H.eq(r.quality[tostring(ROD)], 2, "the quality with the name")
end)

H.test("quality: the table's redraw on an arrival waits for its window and keeps its rows", function()
    local src = assert(io.open("addons/ForeverMarket/ui/Table.lua", "r")):read("*a")
    local body = src:match("function FM%.QualityArrived%(%)(.-)\nend\n")
    H.eq(body ~= nil, true, "FM.QualityArrived is there")
    H.eq(body:find("rowsCache = nil", 1, true), nil, "never drops the rows")
    H.eq(body:find("PlanPicks", 1, true), nil, "never plans")
    H.eq(body:find("C_Timer.After(0.25", 1, true) ~= nil, true, "at most four times a second")
    local FM, env = Load()
    FM.QualityArrived(TWIG)
    env.FlushTimers()
    H.eq(env.ForeverMarketTable, nil, "no window: nothing made")
end)

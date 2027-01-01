-- ForeverFreeMarket trade/Api.lua, the global ForeverFreeMarketAPI (FRV-1247), on the maintainer's case of tests/lib/pickworld.lua.
-- Rules:
--   * the picks in the order of the Picks tab, without completed and hidden ones, other characters' and those out of scope
--   * needs: what a pick still takes that is not in your bags, also of what it crafts itself; its station and that one's materials;
--     of a flip the units to list. What lies in the bags goes to the picks before it first
--   * it reads the plan shown, after a login the one saved at logout: no pass, nothing written, copies

local H = require("harness")
local W = require("pickworld")

local HIDE, SALT, CURED, LEATHER, BRACERS = W.HIDE, W.SALT, W.CURED, W.LEATHER, W.BRACERS
local FILES = {}
for i, file in ipairs(W.FILES) do FILES[i] = file end
FILES[#FILES + 1] = "trade/Variants.lua"
FILES[#FILES + 1] = "trade/Api.lua"

local function World(opt)
    opt.files = FILES
    local w = W.World(opt)
    w.API = w.env.ForeverFreeMarketAPI
    return w
end

-- The needs of a pick of the list as { [name] = count }
local function Needs(w, key)
    for _, pick in ipairs(w.API.GetPickNeeds()) do
        if pick.itemID == tonumber(key or BRACERS) then
            local out = {}
            for _, need in ipairs(pick.needs) do out[need.name] = need.count end
            return out, pick
        end
    end
end

H.test("api: a craft pick's needs, with those of the material it crafts itself, less what is in the bags", function()
    local w = World({ bags = { [HIDE] = 1, [CURED] = 17, [LEATHER] = 30 }, amount = 10 })
    local needs, pick = Needs(w)
    H.same({ pick.rank, pick.itemID, pick.name, pick.amount }, { 1, 18948, "Barbaric Bracers", 10 }, "the pick")
    H.same(needs, { ["Heavy Leather"] = 50, ["Heavy Hide"] = 2, Salt = 9, ["Small Lustrous Pearl"] = 40, ["Raptor Hide"] = 10, ["Large Fang"] = 40 },
        "3 of 20 Cured Heavy Hide are crafted: their hides and salt")
    H.same(pick.needs[1], { itemID = 4234, key = LEATHER, name = "Heavy Leather", count = 50 }, "its first material comes first")
    -- bought: they wait in the mail, so they are still needed until they are taken
    w.Buy(LEATHER, 50)
    w.Collect(true)
    H.eq(Needs(w)["Heavy Leather"], 50, "in the mail")
    w.Collect()
    H.eq(Needs(w)["Heavy Leather"], nil, "taken")
end)

H.test("api: the amount is what it still makes; a completed pick leaves", function()
    local bags = W.Bags()
    bags[SALT], bags[CURED], bags[HIDE] = 9, 17, 3
    local w = World({ bags = bags, amount = 10 })
    w.FM.AcceptPick(BRACERS)
    w.Make(CURED, 3)
    w.Make(BRACERS, 4)
    local needs, pick = Needs(w)
    H.eq(pick.amount, 6, "6 left of 10")
    H.eq(next(needs), nil, "all of it is in the bags")
    w.Make(BRACERS, 6)
    H.eq(Needs(w), nil, "completed")
end)

H.test("api: what lies in the bags goes to the picks before it; the counts add up", function()
    local w = World({ bags = {}, amount = 10 })
    local first, second = w.Pick(), {}
    for k, v in pairs(first) do second[k] = v end
    local bags = 0
    w.FM.Owned = function(key) local n = key == LEATHER and bags or 0 return n, n, n, n end
    w.FM.PlanLinks = function() return { order = {}, missing = {} } end
    w.FM.PickMaterials = function(pick)
        return { left = 5, lines = { { key = LEATHER, need = pick == first and 80 or 40, craft = 0, linked = 0 } } }
    end
    second.key = W.OTHER
    w.FM.trade.picks = { first, second }
    local function Both() return { Needs(w)["Heavy Leather"] or 0, Needs(w, W.OTHER)["Heavy Leather"] or 0 } end
    H.same(Both(), { 80, 40 }, "nothing in the bags")
    bags = 60
    H.same(Both(), { 20, 40 }, "60: the first pick's")
    bags = 100
    H.same(Both(), { 0, 20 }, "100: 20 are over for the second")
    bags = 200
    H.same(Both(), { 0, 0 }, "200: both have theirs")
end)

H.test("api: its station from the mail, a station's materials, a tool in the mail", function()
    local w = World({ bags = {}, amount = 10 })
    local FM, RACK = w.FM, "279941"
    FM.R().names[RACK] = "Tanning Rack"
    w.Pick().stations = { { key = RACK, name = "Tanning Rack", how = "held" } }
    w.Buy(RACK, 1, 100)
    w.Collect(true)
    local needs, pick = Needs(w)
    H.eq(needs["Tanning Rack"], 1, "in the mail")
    for _, need in ipairs(pick.needs) do H.eq(need.shared, need.key == RACK and true or nil, "one rack serves every pick: " .. need.name) end
    w.Collect()
    H.eq(Needs(w)["Tanning Rack"], nil, "in the bags")
    w.Bags({ [RACK] = -1 })
    w.Pick().stations = { { key = RACK, name = "Tanning Rack", how = "craft" } }
    FM.StationMats = function() return { { key = LEATHER, need = 5, left = 5 }, { key = CURED, need = 1, left = 1, craft = true } } end
    H.eq(Needs(w)["Heavy Leather"], 85, "5 more for the rack it crafts")
    FM.R().names["5956"] = "Blacksmith Hammer"
    w.Pick().buyTools, w.Pick().toolItems = { "Blacksmith Hammer" }, { ["Blacksmith Hammer"] = { 5956 } }
    H.eq(Needs(w)["Blacksmith Hammer"], nil, "a tool still to buy is not in the mail")
    w.Buy("5956", 1, 100)
    w.Collect(true)
    H.eq(Needs(w)["Blacksmith Hammer"], 1, "bought: it waits there")
end)

H.test("api: a flip's units until they are listed", function()
    local w = World({ bags = { [W.RAPTOR] = 2 }, amount = 10 })
    local FM, now = w.FM, w.env.clock
    local flip = { key = W.RAPTOR, kind = "flip", from = "flip", frozen = true, frozenAt = now, frozenNo = 1, goalBase = 12, amount = 12, listUnits = 12,
        planAt = now, unitCost = 205, buys = {}, purchases = {}, reasons = {}, steps = { "buy 12 up to 2s 10c", "list at 5s for 8h" } }
    FM.trade.picks = { flip }
    FM.LinksStale()
    H.eq(FM.PickDone(flip), true, "it bought all of them")
    local needs, pick = Needs(w, W.RAPTOR)
    H.same({ pick.amount, needs["Raptor Hide"] }, { 12, 10 }, "12 to list, 2 are in the bags")
    FM.PostedSince = function() return 12 end
    H.eq(Needs(w, W.RAPTOR), nil, "listed")
end)

H.test("api: which picks are left out; no plan; nothing is computed or written", function()
    local w = World({ bags = {}, amount = 10 })
    local FM, pick = w.FM, w.Pick()
    for _, name in ipairs({ "RequestPass", "ReplanPicks", "LightPass" }) do FM[name] = function() error(name .. " was called") end end
    local function Listed(field, value)
        local before = pick[field]
        pick[field] = value
        local listed = #w.API.GetPickNeeds()
        pick[field] = before
        return listed
    end
    H.eq(#w.API.GetPickNeeds(), 1, "the pick of the plan")
    H.eq(Listed("hiddenNow", true), 0, "a hidden one")
    H.eq(Listed("char", "Somebody"), 0, "another character's")
    H.eq(Listed("char", FM.PlayerName()), 1, "your own, named")
    H.eq(Listed("extra", true), 0, "out of scope")
    pick.extra = true
    H.eq(Listed("waits", { char = "x" }), 1, "accepted, it waits out of scope")
    pick.extra = nil
    w.API.GetPickNeeds()[1].needs[1].count = 0
    H.eq(w.API.GetPickNeeds()[1].needs[1].count, 80, "a copy")
    H.eq(w.API.HasPicks(), true, "a plan")
    H.eq(w.API.IsEnabled(), true, "on")
    FM.MarketEnabled = function() return false end
    H.eq(w.API.IsEnabled(), false, "off")
    for _, trade in ipairs({ { picks = {} }, { empty = true }, false }) do
        FM.trade = trade or nil
        H.same({ w.API.HasPicks(), #w.API.GetPickNeeds() }, { false, 0 }, "no picks")
    end
end)

-- The saved data as a /reload reads it: a copy
local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end

-- What the API reads beside the files of the small market
local API_FILES = { "trade/PickMaterials.lua", "trade/PickSteps.lua", "trade/Variants.lua", "trade/Api.lua" }

H.test("api: after a login the plan saved at logout answers as it did before, and no pass starts", function()
    local M = require("passmarket")
    local files = {}
    for i, file in ipairs(M.FILES) do files[i] = file end
    for _, file in ipairs(API_FILES) do files[#files + 1] = file end
    local FM, env = M.Load(files)
    env.FireEvent("PLAYER_LOGIN")
    FM.RequestPass("login")
    M.Settle(FM, env)
    local before = env.ForeverFreeMarketAPI.GetPickNeeds()
    H.eq(#before > 1, true, "a plan of several picks")
    local crafts = 0
    for _, pick in ipairs(before) do crafts = crafts + (#pick.needs > 0 and 1 or 0) end
    H.eq(crafts > 0, true, "with needs")
    env.FireEvent("PLAYER_LOGOUT")
    local db, r = Copy(env.ForeverMarketDB), Copy(FM.R())
    local function Session(change)
        local next, env2 = M.Load(files, function(e) e.ForeverMarketDB = Copy(db) end)
        for key, value in pairs(Copy(r)) do next.R()[key] = value end
        if change then change(next) end
        env2.FireEvent("PLAYER_LOGIN")
        next.RequestPass = function() error("a pass was asked for") end
        return next, env2.ForeverFreeMarketAPI, env2
    end
    local later, API = Session()
    H.same({ later.trade == nil, API.HasPicks() }, { true, true, true }, "there are picks, and none is shown yet")
    H.same(API.GetPickNeeds(), before, "the same needs")
    H.eq(later.trade, nil, "the session goes on as if nobody had asked")
    H.same(API.GetPickNeeds(), before, "asked again")
    -- a pass runs that no plan was shown before (a feed import at login): the same answer, and its own table stays
    local busy = { busy = true }
    later.trade, later.TradeBusy = busy, function() return true end
    H.same({ API.HasPicks(), #API.GetPickNeeds() }, { true, #before }, "during a pass")
    H.same(API.GetPickNeeds(), before, "the same needs during it")
    H.eq(later.trade == busy and busy.picks == nil, true, "the pass has its table")
    -- an error puts it back too
    later.PickMaterials = function() error("broken") end
    H.eq(pcall(API.GetPickNeeds), false, "an error")
    H.eq(later.trade, busy, "put back")
    -- asked before the pass after login begins: it still comes, with the trigger "Game reload or login" ticked
    local asked
    local env3
    later, API, env3 = Session()
    later.RequestPass = function(why) asked = why end
    H.same(API.GetPickNeeds(), before, "asked first")
    for _ = 1, 20 do env3.FlushTimers() end
    H.eq(asked, "login", "the login's pass")
    -- the plan of another version does not count: scanned, but no picks
    later, API = Session(function(next) next.R().savedPlans.Tester.v = "0.1" end)
    H.same({ API.HasPicks() }, { false, true }, "another version's")
    H.same({ API.GetPickNeeds(), later.trade }, { {} }, "nothing to tell")
    later, API = Session(function(next) next.R().savedPlans, next.R().last = nil, nil end)
    H.same({ API.HasPicks() }, { false, false }, "never scanned")
end)

H.test("api: an item's key: the ID, with the bonus IDs of one that has variants", function()
    local w = World({ bags = {}, amount = 10 })
    local FM, API = w.FM, w.API
    local function Link(id, bonus, name) return "|cff1eff00|Hitem:" .. id .. "::::::::60::::" .. bonus .. "::::|h[" .. name .. "]|h|r" end
    local cloak = Link(9999, "1:1700", "Bandit Cloak of the Eagle")
    H.eq(API.ItemKey(4234, Link(4234, "", "Heavy Leather")), "4234", "a plain item")
    H.eq(API.ItemKey(9999, cloak), "9999", "gear without variants")
    FM.R().items["9999"] = { v = 1 }
    w.env.C_Item.GetItemMaxStackSizeByID = function() return 1 end
    H.eq(API.ItemKey(9999, cloak), "9999:1700", "one variant of several")
    H.eq(API.ItemKey(9999, Link(9999, "1:1700", "")), nil, "its item is not loaded")
end)

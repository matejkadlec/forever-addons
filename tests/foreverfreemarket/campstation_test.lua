-- ForeverFreeMarket trade/picks/ (FM.PlanPass), trade/sources/CraftStations.lua (FM.CampToPlace, FM.CampCooldownLeft): a plan uses at most
-- one crafting station that its crafter has to place (FRV-952).
-- Rules:
--   * camp features share a cooldown of 1 hour, a character's own: of the crafting stations a character would have to place
--     the plan's own picks need at most one; one it placed that still stands needs no placing
--   * the station is the one whose picks together bring the most after its own cost, never the one of the best single pick;
--     the places and the gold of what is left out go to other picks
--   * what is left out is listed as "Also good, but out of scope" with the reason; nothing is bought for it; units of it you
--     hold stay a Stock pick
--   * while the cooldown runs no pick that needs a station not placed is in the plan, the reason names the minutes
--   * a pick you accepted, froze, added or set is never left out: its station decides for the others; two of yours that need
--     different ones both stay, with the note of FRV-523
--   * the cooldown is the client's answer for a camp feature you hold, else an hour from the last station the character placed
--   * a material the plan crafts itself at a station counts the same (FRV-1003): the pick has that station in its steps,
--     tooltip and costs; one that does not fit the plan's station or the cooldown, or that costs more than the crafting saves,
--     is not used, the material is bought; the pick is left out only when nobody sells it; your own pick crafts it anyway
--   * the crafts at one station fit into its 15 minutes less one for the way (FRV-1004), your picks' first; a pick gets fewer
--     units or is left out, and says so; yours are never made smaller, a note says when they alone take longer
-- That the cooldown is each character's own is what the saved data shows, not yet seen in game (docs/forever-api-notes.md).

local H = require("harness")
local M = require("passmarket")
local W = require("holdings")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/sources/",
    "trade/RequirementData.lua", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua",
    "trade/picks/", "trade/CooldownData.lua", "trade/Cooldowns.lua" }
local SEWING, TANNING, OVEN = "279945", "279941", "279982"
local NAMES = { [SEWING] = "Sewing Machine", [TANNING] = "Tanning Rack", [OVEN] = "Iron Oven" }
local SHARED = "needs %s, the plan uses %s (1 hour shared cooldown)"
local CURED = "901"
local CAST = 13 -- the seconds of a craft whose cast time the client does not tell
local NOW_MINUTES = 400000

-- Four records, 6 hours apart, each with so many units bought in its interval
local function Records(sold)
    local B = require("fixtures").Base36
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1], f[2], f[3], f[9] = "r" .. B(NOW_MINUTES - i * 360), B(10000), B(50), B(360)
        f[10], f[11], f[22] = B(sold), B(3), B(sold)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- The planner; held[key]: the units you hold
local function Setup(dynamic)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    H.SoldBefore(FM) -- batches larger than a first one (FRV-956)
    FM.InitializeSavedData()
    H.AutoRefresh(FM, true)
    FM.GetSettings().tablePicksDynamic = dynamic or false
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 1000000 end
    env.C_TooltipInfo = { GetItemByID = function() return { lines = {} } end }
    env.C_Item = { RequestLoadItemDataByID = function() end }
    local held = {}
    FM.Owned = function(key) local n = held[key] or 0 return n, n, n, n end
    FM.InMail = function() return 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.Deposit = function(_, n) return n or 1 end
    FM.StockKnown = function() return true end
    for key, name in pairs(NAMES) do FM.R().names[key] = name end
    return FM, env, held
end

-- A learned recipe sold at `sell`, its material 1000, that needs the station (nil: none); alt: another character's
local function Craft(FM, key, station, sell, alt)
    FM.R().items[key] = FM.R().items[key] or { d = Records(27) }
    FM.R().names[key] = "Recipe " .. key
    local craft = { makes = 1, prof = "lw", recipe = "Recipe " .. key, profName = "Leatherworking", learned = true, tools = {} }
    if station then
        craft.tools = { NAMES[station] }
        craft.stations = { { name = NAMES[station], key = station, prof = "Leatherworking", learned = false, skill = 300 } }
    end
    if alt then craft.other, craft.char, craft.charName = true, alt, alt end
    return { key = key, craft = craft, learned = true, sell = sell, usual = sell, cost = 1000, profit = sell * 0.95 - 1000,
        qty = 50, own = 0, sold12 = 30, parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
end

-- A plan of the rows, each station at `price` copper on the AH (a number, or by its key; 2000 by default), with your set and
-- frozen picks as they are saved. Shown as the marketplace's plan. Returns its picks by item, and the pass's output
local function Plan(FM, env, rows, price, formula)
    local sells = {}
    for _, row in ipairs(rows) do sells[row.key] = row.sell end
    local view = { Get = function(key)
        if key == "900" then return { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } end
        if key == CURED then
            return FM.curedAt and { ladder = { { FM.curedAt, 100000 } }, qty = 100000, own = 0 } or { ladder = {}, qty = 0, own = 0 }
        end
        if NAMES[key] then
            local at = type(price) == "table" and price[key] or type(price) == "number" and price or 2000
            return { ladder = { { at, 3 } }, qty = 3, own = 0 }
        end
        return { ladder = { { sells[key] or 10000, 50 } }, qty = 50, own = 0 }
    end }
    local out, done = { crafts = rows }, false
    FM.ComputePicks(out, { view = view, sources = { profs = { { short = "lw", skill = 300 } } }, now = env.clock,
        nowMinutes = NOW_MINUTES, formula = formula or "ppg", set = FM.SetPickList(), frozen = (FM.KeptFrozenPicks()) },
        function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "(the plan is made)")
    local by = {}
    for _, p in ipairs(out.picks) do by[p.key] = p end
    FM.trade, FM.sources = out, { profs = { { short = "lw", skill = 300 } } }
    out.t, out.pickAt, out.pickT = env.clock, env.clock, env.clock
    FM.R().last = { t = env.clock, fp = {} }
    out.view = view
    return by, out
end

-- The row's material: n of a cured hide per craft, cured at the station from one hide (1000) each, on the AH at price (nil:
-- none for sale; the same for every row of a plan)
local function Cured(FM, row, station, n, price)
    FM.curedAt = price
    FM.R().names[CURED] = "Cured Hide"
    local craft = row.craft
    local made = { unit = 1000, src = "craft", parts = { { key = "900", n = 1, unit = 1000, src = "ah" } }, recipe = "Cured Hide",
        makes = 1, sure = 1, secs = CAST, other = craft.other, char = craft.char,
        stations = { { name = NAMES[station], key = station, prof = "Leatherworking", learned = false, skill = 300 } } }
    if price then
        row.parts[1] = { key = CURED, n = n, unit = price, src = "ah", craftAlt = made }
    else
        made.key, made.n, row.parts[1] = CURED, n, made
    end
    return row
end

-- A pick's stations as text: "Tanning Rack buy for 901", and what its material says of being bought
local function Stations(pick)
    local list = {}
    for _, s in ipairs(pick.stations or {}) do list[#list + 1] = s.name .. " " .. s.how .. (s.mat and " for " .. s.mat or "") end
    return table.concat(list, ", ")
end
local function WhyBought(pick)
    local m = pick.mats[CURED]
    return (m.craft or 0) == 0 and m.buyWhy and m.buyWhy.station or nil
end
local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- The plan's own picks (not those out of scope), their items in order
local function In(out)
    local keys = {}
    for _, p in ipairs(out.picks) do if not p.extra then keys[#keys + 1] = p.key end end
    table.sort(keys)
    return table.concat(keys, " ")
end

-- A pick's lines that name what part, without colors
local function Lines(pick, part)
    local list = {}
    for _, r in ipairs(pick.reasons) do
        local text = tostring(r[2]):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        if r[1] == "n" and text:find(part, 1, true) then list[#list + 1] = text end
    end
    return list
end

-- The stations the plan's picks buy
local function Bought(out)
    local list = {}
    for _, p in ipairs(out.picks) do
        if not p.extra then for _, name in ipairs(p.toolsToBuy or {}) do list[#list + 1] = name end end
    end
    return table.concat(list, ", ")
end

local function Placed(FM, char, key, ago)
    local r = FM.R()
    r.stationPlaced = r.stationPlaced or {}
    r.stationPlaced[char] = { [key] = FM.Now() - ago }
end

---------------------------------------------------------------- one station

H.test("camp station: two stations: one in the plan, the other out of scope with its reason, nothing bought for it", function()
    for _, dynamic in ipairs({ false, true }) do
        for _, formula in ipairs({ "ppg", "optimized", "pph" }) do
            local FM, env = Setup(dynamic)
            local what = formula .. (dynamic and ", dynamic" or "")
            local rows = { Craft(FM, "811", TANNING, 16000), Craft(FM, "813", nil, 9000), Craft(FM, "812", SEWING, 10000) }
            local _, alone = Plan(FM, env, { rows[1], rows[2] }, nil, formula)
            H.eq(In(alone):find("811", 1, true), 1, what .. ": (without the other it is the plan)")
            local by, out = Plan(FM, env, rows, nil, formula)
            H.eq(In(out), In(alone), what .. ": the better one, the rest as without the other")
            H.eq(Bought(out), "Tanning Rack", what .. ": one station bought")
            H.eq(by["812"] and by["812"].extra, true, what .. ": the other is out of scope")
            local reason = SHARED:format("a Sewing Machine", "a Tanning Rack")
            H.same(Lines(by["812"], "Not in the plan"), { "Not in the plan: " .. reason .. "." }, what .. ": its reason")
            for _, p in ipairs(out.picks) do H.same(Lines(p, "Camp features share"), {}, what .. ": no note of two stations") end
        end
    end
end)

H.test("camp station: three crafts of one station beat the best single one of another, whichever comes first", function()
    for _, dynamic in ipairs({ false, true }) do
        for _, turn in ipairs({ false, true }) do
            local FM, env = Setup(dynamic)
            local rows = { Craft(FM, "811", SEWING, 16000), Craft(FM, "812", TANNING, 11000), Craft(FM, "813", TANNING, 11000),
                Craft(FM, "814", TANNING, 11000) }
            if turn then rows[1], rows[4] = rows[4], rows[1] end
            local by, out = Plan(FM, env, rows)
            H.eq(In(out), "812 813 814", "together they bring more")
            H.eq(Bought(out), "Tanning Rack", "bought once")
            H.eq(by["811"] and by["811"].extra, true, "the best single one is out of scope")
            -- alone it is the better one
            by, out = Plan(FM, env, { rows[turn and 4 or 1], rows[2] })
            H.eq(In(out), "811", "against one of them it wins")
        end
    end
end)

H.test("camp station: what a station costs counts once against its picks, one you hold costs nothing", function()
    local FM, env, held = Setup()
    local rows = { Craft(FM, "811", SEWING, 12000), Craft(FM, "812", TANNING, 11000) }
    local by, out = Plan(FM, env, rows, 2000)
    H.eq(In(out), "811", "the same price: the better craft")
    local gap = by["811"].score - by["812"].score
    H.eq(gap > 0, true, "(it brings more)")
    by, out = Plan(FM, env, rows, { [SEWING] = 2000 + math.ceil(gap) + 500, [TANNING] = 2000 })
    H.eq(In(out), "812", "its station dearer than that: the other")
    H.same(Lines(by["811"], "Not in the plan"), { "Not in the plan: " .. SHARED:format("a Tanning Rack", "a Sewing Machine"):gsub(
        "a Tanning Rack(.*)a Sewing Machine", "a Sewing Machine%1a Tanning Rack") .. "." }, "the reason the other way round")
    held[SEWING] = 1
    by, out = Plan(FM, env, rows, { [SEWING] = 2000 + math.ceil(gap) + 500, [TANNING] = 2000 })
    H.eq(In(out), "811", "one in your bags: nothing to pay")
    H.eq(Bought(out), "", "nothing bought")
end)

H.test("camp station: the free place goes to a craft without a station or of the same one", function()
    local FM, env = Setup()
    FM.GetSettings().tablePicks, FM.GetSettings().tableInvestPicks = 3, 3
    local rows = { Craft(FM, "811", TANNING, 16000), Craft(FM, "812", SEWING, 15000), Craft(FM, "813", nil, 8000), Craft(FM, "814", TANNING, 8000) }
    local _, out = Plan(FM, env, rows)
    H.eq(out.pickSlots, 3, "(three places)")
    H.eq(In(out), "811 813 814", "all three filled, none by the Sewing Machine's")
end)

H.test("camp station: units you hold of one that is left out stay a Stock pick", function()
    local FM, env, held = Setup()
    held["812"] = 3
    local by, out = Plan(FM, env, { Craft(FM, "811", TANNING, 16000), Craft(FM, "812", SEWING, 10000) })
    H.eq(In(out), "811 812", "both in the plan")
    H.same({ by["811"].kind, by["812"].kind, by["812"].listUnits }, { "craft", "stock", 3 }, "the held ones only listed")
    H.eq(Bought(out), "Tanning Rack", "no Sewing Machine")
end)

H.test("camp station: each character places its own", function()
    local FM, env = Setup()
    FM.GetSettings().tableChar = "all"
    local rows = { Craft(FM, "811", TANNING, 16000), Craft(FM, "812", SEWING, 12000, "Bankalt"), Craft(FM, "813", OVEN, 10000, "Bankalt") }
    local by, out = Plan(FM, env, rows)
    H.eq(In(out), "811 812", "yours and Bankalt's better one")
    H.same(Lines(by["813"], "Not in the plan"), { "Not in the plan: " .. SHARED:format("an Iron Oven", "a Sewing Machine") .. "." }, "Bankalt's other")
    -- Bankalt placed one 20 minutes ago
    Placed(FM, "Bankalt", TANNING, 20 * 60)
    by, out = Plan(FM, env, rows)
    H.eq(In(out), "811", "Bankalt's cooldown runs: yours alone")
    H.same(Lines(by["812"], "Not in the plan"),
        { "Not in the plan: needs a Sewing Machine: Bankalt's camp features are on cooldown for 40 min." }, "whose cooldown it is")
end)

---------------------------------------------------------------- the cooldown

H.test("camp station: while the cooldown runs only crafts of the station that still stands are in the plan", function()
    for _, dynamic in ipairs({ false, true }) do
        local FM, env = Setup(dynamic)
        local me = FM.PlayerName()
        local rows = { Craft(FM, "811", TANNING, 16000), Craft(FM, "812", SEWING, 10000), Craft(FM, "813", nil, 9000) }
        Placed(FM, me, SEWING, 5 * 60)
        local by, out = Plan(FM, env, rows)
        H.eq(In(out), "812 813", "the Sewing Machine stands: its craft stays, the better one of the Tanning Rack does not")
        H.eq(Bought(out), "", "none to buy")
        H.same(Lines(by["811"], "Not in the plan"),
            { "Not in the plan: needs a Tanning Rack: your camp features are on cooldown for 55 min." }, "the minutes left")
        -- its 15 minutes are over
        Placed(FM, me, SEWING, 23 * 60)
        by, out = Plan(FM, env, rows)
        H.eq(In(out), "813", "gone: neither station's")
        H.same(Lines(by["812"], "Not in the plan"),
            { "Not in the plan: needs a Sewing Machine: your camp features are on cooldown for 37 min." }, "also its own")
        -- only crafts of stations: no plan, and the summary's reason
        by, out = Plan(FM, env, { rows[1], rows[2] })
        H.same({ In(out), out.pickShort }, { "", "station" }, "nothing left: the reason names the station")
        -- the hour is over
        Placed(FM, me, SEWING, 3600)
        by, out = Plan(FM, env, rows)
        H.eq(In(out), "811 813", "over: the better one again")
    end
end)

H.test("camp station: the cooldown is the client's while it runs, else an hour from the last station placed", function()
    local FM, env, held = Setup()
    local me = FM.PlayerName()
    local answer = { 0, 0, 1 }
    env.C_Container = { GetItemCooldown = function() return unpack(answer) end }
    H.eq(FM.CampCooldownLeft(), nil, "nothing placed, none held: not known")
    Placed(FM, me, TANNING, 600)
    H.eq(FM.CampCooldownLeft(), 3000, "placed 10 minutes ago")
    H.eq(FM.CampCooldownLeft("Bankalt"), nil, "Bankalt placed none")
    -- one you hold: the client knows better
    held[SEWING] = 1
    answer = { env.clock - 600, 2700, 1 }
    H.eq(FM.CampCooldownLeft(), 2100, "45 minutes by a perk")
    -- "none" right after a login is no answer yet (FRV-640); past the shortest cooldown it is
    answer = { 0, 0, 1 }
    H.eq(FM.CampCooldownLeft(), 3000, "none told after 10 minutes: still an hour from the placing")
    Placed(FM, me, TANNING, 2700)
    H.eq(FM.CampCooldownLeft(), nil, "none told after 45 minutes: over")
    held[SEWING] = nil
    H.eq(FM.CampCooldownLeft(), 900, "nothing to ask: the whole hour")
    Placed(FM, me, TANNING, -60)
    H.eq(FM.CampCooldownLeft(), nil, "a time ahead of the clock: none")
end)

---------------------------------------------------------------- your own picks

H.test("camp station: an accepted pick stays and its station decides, also against several better ones", function()
    for _, dynamic in ipairs({ false, true }) do
        local FM, env = Setup(dynamic)
        local sew = Craft(FM, "811", SEWING, 10000)
        local _, out = Plan(FM, env, { sew })
        H.eq(In(out), "811", "(the first plan)")
        H.same({ FM.FreezePick("811") }, { true }, "accepted")
        local rows = { sew, Craft(FM, "812", TANNING, 16000), Craft(FM, "813", TANNING, 16000), Craft(FM, "814", SEWING, 9000) }
        local by
        by, out = Plan(FM, env, rows)
        H.eq(In(out), "811 814", "the accepted one and one of its station")
        H.eq(by["811"].frozen, true, "(still accepted)")
        H.same(Lines(by["812"], "Not in the plan"), { "Not in the plan: " .. SHARED:format("a Tanning Rack", "a Sewing Machine") .. "." }, "the others")
        H.same(Lines(by["811"], "amp features"), {}, "no note: one station")
    end
end)

H.test("camp station: a number of yours decides too; two of yours that need different ones both stay with the note", function()
    local FM, env = Setup()
    local rows = { Craft(FM, "811", SEWING, 10000), Craft(FM, "812", TANNING, 16000), Craft(FM, "813", TANNING, 16000) }
    FM.SaveSetPick("811", { n = 2, from = "craft", pos = 1, since = env.clock, at = env.clock })
    local by, out = Plan(FM, env, rows)
    H.eq(In(out), "811", "your number's station, the better ones out")
    FM.SaveSetPick("812", { n = 2, from = "craft", pos = 2, since = env.clock, at = env.clock })
    by, out = Plan(FM, env, rows)
    H.eq(In(out), "811 812", "both of yours stay")
    H.eq(by["813"].extra, true, "the first one's station decides for the rest")
    H.same(Lines(by["812"], "Camp features share"),
        { "Camp features share a 1 hour cooldown: place a Tanning Rack an hour after a Sewing Machine, or use one someone placed." }, "FRV-523's note")
    -- while the cooldown runs they stay too, with the minutes
    Placed(FM, FM.PlayerName(), OVEN, 23 * 60)
    by, out = Plan(FM, env, rows)
    H.eq(In(out), "811 812", "yours stay on cooldown")
    H.eq(#Lines(by["811"], "Your camp features are on cooldown for 37 min"), 1, "with the minutes left")
end)

H.test("camp station: a number of yours on another station: the plan waits for the next one; taken back, it leaves with the reason", function()
    local FM, env = Setup()
    local rows = { Craft(FM, "811", TANNING, 16000), Craft(FM, "812", SEWING, 10000) }
    local by, out = Plan(FM, env, rows)
    H.eq(In(out), "811", "(the plan)")
    local waits = {}
    FM.PlanWait = function(why) waits[#waits + 1] = why end
    FM.SaveSetPick("812", { n = 2, from = "craft", added = true, pos = 2, since = env.clock, at = env.clock, held = 0 })
    H.same({ FM.ReplanPicks("812", out.view) }, { true }, "added")
    H.eq(In(out), "811 812", "in the plan shown")
    H.same(waits, { "its picks need different crafting stations" }, "Refresh waits: the next plan goes by yours")
    FM.SaveSetPick("812", nil)
    H.same({ FM.ReplanPicks("812", out.view) }, { true }, "your number taken back")
    H.eq(In(out), "811", "it leaves")
    H.eq(out.pickLeft[1].why, SHARED:format("a Sewing Machine", "a Tanning Rack"), "and says why")
    -- your number on the station of the plan: nothing waits for it
    waits = {}
    FM.SaveSetPick("811", { n = 2, from = "craft", pos = 1, since = env.clock, at = env.clock, held = 0 })
    FM.ReplanPicks("811", out.view)
    for _, why in ipairs(waits) do H.eq(why:find("station", 1, true), nil, why) end
end)

---------------------------------------------------------------- a material crafted at a station (FRV-1003)

H.test("material's station: it is in the pick's steps, tooltip and costs", function()
    for _, dynamic in ipairs({ false, true }) do
        local FM, env, held = Setup(dynamic)
        local row = Cured(FM, Craft(FM, "811", nil, 16000), TANNING, 2, 4000)
        local by, out = Plan(FM, env, { row })
        local p = by["811"]
        H.eq(Stations(p), "Tanning Rack buy for 901", "its material's station")
        H.eq(p.mats[CURED].craft, 2 * p.runs, "it cures its hides")
        H.eq(Bought(out), "Tanning Rack", "bought by the plan")
        H.eq(Plain(FM.PickStationStep(p)), "buy a Tanning Rack up to 20s 0c and use it for Cured Hide", "its step")
        H.eq(Plain(FM.PickStationText(p, p.stations[1])), "Tanning Rack, buy one on the AH up to 20s 0c (for Cured Hide)", "its tooltip line")
        local invest, score = p.invest, p.score
        held[TANNING] = 1
        p = Plan(FM, env, { row })["811"]
        H.eq(Stations(p), "Tanning Rack held for 901", "one you hold")
        H.same({ invest - p.invest, math.floor(p.score - score + 0.5) }, { 2000, 2000 }, "costs nothing: the price was in Invest and in what it earns")
    end
end)

H.test("material's station: the pick's own station serves both, once", function()
    local FM, env = Setup()
    local by, out = Plan(FM, env, { Cured(FM, Craft(FM, "811", TANNING, 16000), TANNING, 2, 4000) })
    local p = by["811"]
    H.eq(Stations(p), "Tanning Rack buy", "one entry")
    H.eq(p.mats[CURED].craft, 2 * p.runs, "it cures its hides there")
    H.eq(Bought(out), "Tanning Rack", "one bought")
    H.eq(p.campSecs[FM.PlayerName() .. "@Tanning Rack"], 3 * CAST * p.runs, "both crafts take their time there")
end)

H.test("material's station: another one than the pick's own: the material is bought, and nobody selling it leaves the pick out", function()
    local FM, env = Setup()
    local by, out = Plan(FM, env, { Cured(FM, Craft(FM, "811", SEWING, 16000), TANNING, 2, 4000) })
    H.eq(Stations(by["811"]), "Sewing Machine buy", "its own station only")
    H.eq(WhyBought(by["811"]), "needs a Tanning Rack, this pick uses a Sewing Machine (1 hour shared cooldown)", "why it buys the hides")
    H.eq(Bought(out), "Sewing Machine", "no Tanning Rack")
    by, out = Plan(FM, env, { Cured(FM, Craft(FM, "811", SEWING, 16000), TANNING, 2) })
    H.eq(In(out), "", "none for sale: no pick")
    H.eq(out.pickWhy["811"], "Cured Hide needs a Tanning Rack, this pick uses a Sewing Machine (1 hour shared cooldown)", "and why")
end)

H.test("material's station: another one than the plan's: bought, and no longer worth it the pick goes", function()
    for _, dynamic in ipairs({ false, true }) do
        local FM, env = Setup(dynamic)
        local by, out = Plan(FM, env, { Cured(FM, Craft(FM, "811", nil, 11000), TANNING, 2, 4000), Craft(FM, "812", SEWING, 30000) })
        H.eq(In(out), "811 812", "both")
        H.eq(Bought(out), "Sewing Machine", "one station, the better one's")
        H.eq(WhyBought(by["811"]), "needs a Tanning Rack, the plan uses a Sewing Machine (1 hour shared cooldown)", "the hides are bought")
        _, out = Plan(FM, env, { Cured(FM, Craft(FM, "811", nil, 11000), TANNING, 2, 6000), Craft(FM, "812", SEWING, 30000) })
        H.eq(In(out), "812", "with hides at 6000 it earns nothing")
        -- without the other the rack is the plan's
        by, out = Plan(FM, env, { Cured(FM, Craft(FM, "811", nil, 11000), TANNING, 2, 6000) })
        H.same({ In(out), Stations(by["811"]) }, { "811", "Tanning Rack buy for 901" }, "alone it cures them")
    end
end)

H.test("material's station: what the materials of several picks save decides the station too", function()
    for _, dynamic in ipairs({ false, true }) do
        local FM, env = Setup(dynamic)
        FM.GetSettings().tablePicks, FM.GetSettings().tableInvestPicks = 4, 4
        local rows = { Craft(FM, "811", SEWING, 14000) }
        for i = 2, 4 do rows[i] = Cured(FM, Craft(FM, "81" .. i, nil, 16000), TANNING, 1, 6000) end
        local by, out = Plan(FM, env, rows)
        H.eq(Bought(out), "Tanning Rack", "three picks save more there than the Sewing Machine's earns")
        H.eq(by["811"] and by["811"].extra or not by["811"], true, "whose pick is left out")
        local crafted = 0
        for i = 2, 4 do crafted = crafted + by["81" .. i].mats[CURED].craft end
        H.eq(crafted > 0, true, "they cure their hides")
        -- nearly as cheap on the AH: the other way round
        for i = 2, 4 do rows[i] = Cured(FM, Craft(FM, "81" .. i, nil, 16000), TANNING, 1, 1100) end
        by, out = Plan(FM, env, rows)
        H.eq(Bought(out), "Sewing Machine", "with little to save its own pick decides")
        H.eq(WhyBought(by["812"]), "needs a Tanning Rack, the plan uses a Sewing Machine (1 hour shared cooldown)", "and the hides are bought")
        if dynamic then break end
        -- that pick too weak for a place: no reason names a station the plan does not use
        FM.GetSettings().tablePicks, FM.GetSettings().tableInvestPicks = 3, 3
        rows[1] = Craft(FM, "811", SEWING, 9000)
        by, out = Plan(FM, env, rows)
        H.eq(Bought(out), "", "no station")
        for i = 2, 4 do
            local why = by["81" .. i] and WhyBought(by["81" .. i])
            H.eq(tostring(why):find("the plan uses", 1, true), nil, "81" .. i .. ": " .. tostring(why))
        end
    end
end)

H.test("material's station: one that costs more than the crafting saves is not bought", function()
    local FM, env = Setup()
    local by, out = Plan(FM, env, { Cured(FM, Craft(FM, "811", nil, 16000), TANNING, 2, 4000) }, 900000)
    H.same({ In(out), Stations(by["811"]), Bought(out) }, { "811", "", "" }, "the pick without a station")
    H.eq(Plain(WhyBought(by["811"])), "a Tanning Rack (90g 0s 0c) would cost more than it saves", "why it buys the hides")
end)

H.test("material's station: while the cooldown runs only at one that still stands", function()
    for _, dynamic in ipairs({ false, true }) do
        local FM, env = Setup(dynamic)
        local me = FM.PlayerName()
        local row = Cured(FM, Craft(FM, "811", nil, 16000), TANNING, 2, 4000)
        Placed(FM, me, SEWING, 20 * 60)
        local by, out = Plan(FM, env, { row })
        H.same({ Stations(by["811"]), Bought(out) }, { "", "" }, "none to place: no station")
        H.eq(WhyBought(by["811"]), "needs a Tanning Rack: your camp features are on cooldown for 40 min", "the hides are bought")
        Placed(FM, me, TANNING, 5 * 60)
        by = Plan(FM, env, { row })
        H.eq(Stations(by["811"]), "Tanning Rack placed for 901", "the rack stands: it cures them there")
        -- nobody sells them
        Placed(FM, me, SEWING, 20 * 60)
        _, out = Plan(FM, env, { Cured(FM, Craft(FM, "811", nil, 16000), TANNING, 2) })
        H.eq(In(out), "", "none for sale: no pick")
        H.eq(out.pickWhy["811"], "Cured Hide needs a Tanning Rack: your camp features are on cooldown for 40 min", "and why")
    end
end)

H.test("material's station: your own pick crafts what nobody sells at a second station, named with the shared cooldown", function()
    local FM, env = Setup()
    FM.SaveSetPick("811", { n = 2, from = "craft", pos = 1, since = env.clock, at = env.clock })
    local by, out = Plan(FM, env, { Cured(FM, Craft(FM, "811", SEWING, 16000), TANNING, 2) })
    H.same({ In(out), by["811"].made }, { "811", 2 }, "it stays with its number")
    H.eq(Stations(by["811"]), "Sewing Machine buy, Tanning Rack buy for 901", "both stations in its steps")
    H.same(Lines(by["811"], "Camp features share"),
        { "Camp features share a 1 hour cooldown: place a Tanning Rack an hour after a Sewing Machine, or use one someone placed." }, "FRV-523's note")
    by = Plan(FM, env, { Cured(FM, Craft(FM, "811", SEWING, 16000), TANNING, 2, 4000) })
    H.eq(Stations(by["811"]), "Sewing Machine buy", "for sale: one station")
end)

---------------------------------------------------------------- the 15 minutes (FRV-1004)

local SLOW = 99.5 -- a craft of 99 seconds and the gap after it
local function Slow(env, row)
    env.C_Spell = { GetSpellInfo = function() return { castTime = 99000 } end }
    row.craft.spell = 1
    return row
end
local function Secs(out, name)
    local sum = 0
    for _, p in ipairs(out.picks) do
        for id, n in pairs(not p.extra and p.campSecs or {}) do if id:find("@" .. name, 1, true) then sum = sum + n end end
    end
    return sum
end

H.test("station time: one large pick makes what fits into 14 of the 15 minutes and says so", function()
    for _, dynamic in ipairs({ false, true }) do
        local FM, env = Setup(dynamic)
        local free = Plan(FM, env, { Slow(env, Craft(FM, "811", nil, 16000)) })["811"]
        H.eq(free.runs > 8, true, "(without a station it makes more: " .. free.runs .. ")")
        local by, out = Plan(FM, env, { Slow(env, Craft(FM, "811", TANNING, 16000)) })
        H.same({ by["811"].runs, Secs(out, "Tanning Rack") }, { 8, 8 * SLOW }, "8 crafts of 99.5 s")
        H.eq(#Lines(by["811"], "Stops there: the Tanning Rack stands 15 minutes: no more crafts fit."), 1, "the reason")
    end
end)

H.test("station time: several picks of one station share it, the last gets fewer units or is left out", function()
    for _, dynamic in ipairs({ false, true }) do
        local FM, env = Setup(dynamic)
        local rows = { Slow(env, Craft(FM, "811", TANNING, 16000)), Craft(FM, "812", TANNING, 15000), Craft(FM, "813", TANNING, 14000) }
        local by, out = Plan(FM, env, rows)
        H.eq(In(out), "811 812 813", "all three")
        H.eq(Secs(out, "Tanning Rack") <= 14 * 60, true, "within 14 minutes: " .. Secs(out, "Tanning Rack"))
        H.eq(by["811"].runs, math.floor((14 * 60 - (by["812"].runs + by["813"].runs) * CAST) / SLOW), "the slow one gets the rest")
        H.eq(#Lines(by["811"], "Stops there: the Tanning Rack stands 15 minutes: no more crafts fit."), 1, "and says so")
    end
end)

H.test("station time: picks that only together pay for a station: as many as its time holds, not none of them", function()
    -- { sells at, how many recipes, the crafts of the plan }: 15 crafts of 25 s each, the rack (3g) is more than one of them brings
    for _, case in ipairs({ { 4000, 1, 0 }, { 4000, 2, 30 }, { 4000, 3, 30 }, { 4000, 4, 30 }, { 4000, 5, 30 },
        { 5000, 3, 33 }, { 5000, 4, 33 }, { 5000, 5, 33 } }) do -- (at 5000 a third one's 3 crafts pay their part of it)
        local sell, n, crafts = case[1], case[2], case[3]
        local FM, env = Setup(true)
        env.C_Spell = { GetSpellInfo = function() return { castTime = 24500 } end }
        local rows = {}
        for i = 1, n do
            rows[i] = Craft(FM, tostring(810 + i), TANNING, sell + i)
            rows[i].craft.spell = 1
        end
        local _, out = Plan(FM, env, rows, 30000)
        local what, runs = n .. " recipes at " .. sell .. ", ", 0
        for _, p in ipairs(out.picks) do if not p.extra then runs = runs + p.runs end end
        H.eq(runs, crafts, what .. "the crafts of " .. In(out))
        H.eq(Bought(out), n > 1 and "Tanning Rack" or "", what .. "the racks it buys")
        H.eq(Secs(out, "Tanning Rack") <= 14 * 60, true, what .. "within the time: " .. Secs(out, "Tanning Rack"))
    end
end)

-- A plan of recipes at the Tanning Rack ({ sells at, seconds of its cast } each), the rack at price: the crafts, the profit and the
-- lowest profit of its picks
local function Shared(list, price)
    local FM, env = Setup()
    env.C_Spell = { GetSpellInfo = function(id) return { castTime = id * 100 } end }
    local rows = {}
    for i, e in ipairs(list) do
        rows[i] = Craft(FM, tostring(810 + i), TANNING, e[1])
        rows[i].craft.spell = e[2] * 10
    end
    local _, out = Plan(FM, env, rows, price)
    local runs, sum, low = 0, 0, 0
    for _, p in ipairs(out.picks) do
        if not p.extra then runs, sum, low = runs + p.runs, sum + p.score, math.min(low, p.score) end
    end
    H.eq(Secs(out, "Tanning Rack") <= 14 * 60, true, "(within the time)")
    return runs, sum, low, In(out), out
end

H.test("station time: a slow recipe that alone takes most of the station's time keeps no quick ones out that pay for it together", function()
    for _, sell in ipairs({ 5000, 7000, 8000 }) do -- (8 crafts of 99.5 s: the best rate of the three from 7000 on, not enough for the rack)
        local runs, _, _, keys = Shared({ { 4001, 24.5 }, { 4002, 24.5 }, { sell, 99 } }, 30000)
        H.same({ runs, keys }, { 30, "811 812" }, "the slow one sells at " .. sell)
    end
end)

H.test("station time: a slow recipe that pays for the station alone takes no time from the quick ones it shares it with", function()
    local quick, slow = { { 4001, 21.5 }, { 4002, 21.5 } }, { 9500, 99 } -- (15 crafts of 22 s each; 8 of 99.5 s, 1 fits after them)
    local _, both = Shared(quick, 30000)
    local _, alone, _, only = Shared({ slow }, 30000)
    H.eq(only, "811", "alone it pays for the rack")
    local runs, sum, low, keys, out = Shared({ quick[1], quick[2], slow }, 30000)
    H.same({ runs, keys }, { 31, "811 812 813" }, "every craft of the quick ones, and the one of the slow one that still fits")
    H.eq(sum > both and sum > alone, true, "more than either of them alone: " .. sum .. ", " .. both .. ", " .. alone)
    H.eq(low >= 0, true, "none at a loss")
    for _, p in ipairs(out.picks) do
        H.eq(#(p.stationWith or {}), 2, p.key .. " needs the other two: none pays for the rack with the crafts it has there")
    end
end)

H.test("station time: with a pick that pays for the station with the crafts it got the others need only that one (FRV-1049)", function()
    -- two of 15 crafts of 10.5 s, neither enough for the station, and 15 of 40 s of which 13 fit after them, enough alone
    local _, _, _, keys, out = Shared({ { 4800, 10 }, { 6000, 39.5 }, { 4800, 10 } }, 30000)
    H.eq(keys, "811 812 813", "the three")
    local with, at = {}, {}
    for _, p in ipairs(out.picks) do
        at[p.key], with[p.key] = p, p.stationWith or {}
        H.eq(p.score + p.stationCost >= 30000, p.key == "812", p.key .. " and the station's price: " .. p.score + p.stationCost)
    end
    H.eq(at["812"].runs < 15, true, "with fewer crafts than it would make")
    H.same(with, { ["811"] = { "812" }, ["812"] = {}, ["813"] = { "812" } }, "the others name that one alone")
    H.eq(at["811"].onlyWith, "Only do with Pick #" .. at["812"].rank .. ".", "in the steps line")
end)

H.test("station time: of a few recipes the group that earns the most, not the first that fits (FRV-1049)", function()
    local _, sum, _, keys = Shared({ { 5102, 82 }, { 5434, 69 }, { 4507, 22 }, { 2767, 25 } }, 33460)
    H.same({ keys, sum > 10000 }, { "812 813", true }, "the second and third, not the third and fourth: " .. sum)
end)

H.test("station time: over random recipes, two that pay for a station together are enough for picks there, none at a loss", function()
    local seed, paid, cut = 1004, 0, 0
    local function Rnd(n)
        seed = (seed * 16807) % 2147483647
        return seed % n + 1
    end
    for i = 1, 40 do
        local list, price = {}, 15000 + Rnd(30000)
        for k = 1, 3 + Rnd(2) do list[k] = { 2500 + Rnd(5000), 5 + Rnd(95) } end
        local two = false
        for a = 1, #list do
            for b = a + 1, #list do two = two or Shared({ list[a], list[b] }, price) > 0 end
        end
        local runs, sum, low = Shared(list, price)
        if two then paid = paid + 1 end
        H.eq(runs > 0 or not two, true, "plan " .. i .. ": two of them pay for the rack, so the plan has picks there")
        H.eq(low >= 0 and sum >= 0, true, "plan " .. i .. ": no pick at a loss: " .. low)
        if two and runs < #list * 8 then cut = cut + 1 end
    end
    H.eq(paid >= 15 and cut >= 5, true, "(enough of them: " .. paid .. ", the time short in " .. cut .. ")")
end)

H.test("station time: a material crafted there counts too", function()
    local FM, env = Setup()
    -- 8 hides and the craft itself: 9 casts a unit
    local by, out = Plan(FM, env, { Cured(FM, Craft(FM, "811", TANNING, 16000), TANNING, 8) })
    H.same({ by["811"].runs, Secs(out, "Tanning Rack") }, { 7, 7 * 9 * CAST }, "7 units of 9 casts")
    H.eq(#Lines(by["811"], "Stops there: the Tanning Rack stands 15 minutes: no more Cured Hide can be crafted there, and none is for sale."), 1, "the reason")
    -- for sale a little dearer: bought, so the station's time is the craft's own
    by, out = Plan(FM, env, { Cured(FM, Craft(FM, "811", TANNING, 26000), TANNING, 8, 1900) })
    H.eq(by["811"].runs > 7, true, "more units: " .. by["811"].runs)
    H.eq(Secs(out, "Tanning Rack") <= 14 * 60, true, "within the time")
    H.eq(WhyBought(by["811"]), "the Tanning Rack stands 15 minutes: no more crafts fit", "why it buys the hides")
end)

H.test("station time: one that stands already has only the rest of it", function()
    local FM, env = Setup()
    local me = FM.PlayerName()
    local rows = { Slow(env, Craft(FM, "811", TANNING, 16000)), Craft(FM, "812", TANNING, 15000) }
    Placed(FM, me, TANNING, 10 * 60 + 5) -- 4 minutes and 55 seconds left: 4 less one for the way
    local by, out = Plan(FM, env, rows)
    H.same({ In(out), by["812"].runs }, { "812", math.floor(180 / CAST) }, "13 crafts in 3 minutes")
    H.eq(#Lines(by["812"], "Stops there: the Tanning Rack stands only 4 more minutes: no more crafts fit."), 1, "the reason")
    H.eq(#Lines(by["811"], "the Tanning Rack stands only 4 more minutes: the plan's other crafts there leave no time for it"), 1, "the other left out")
    Placed(FM, me, TANNING, 14 * 60 + 5)
    by, out = Plan(FM, env, rows)
    H.eq(In(out), "", "its last minute: nothing")
    H.eq(out.pickWhy["812"], "the Tanning Rack stands only 1 more minute: not one craft fits", "and why")
end)

H.test("station time: your own picks come first and are never made smaller; alone too long, a note says it", function()
    for _, how in ipairs({ "number", "accepted" }) do
        local FM, env = Setup()
        local slow = Slow(env, Craft(FM, "811", TANNING, 16000))
        local rows = { slow, Craft(FM, "812", TANNING, 15000), Craft(FM, "813", nil, 9000) }
        FM.SaveSetPick("811", { n = 6, from = "craft", pos = 2, since = env.clock, at = env.clock })
        local by, out = Plan(FM, env, how == "accepted" and { slow } or rows)
        if how == "accepted" then
            H.same({ FM.FreezePick("811") }, { true }, "accepted")
            by, out = Plan(FM, env, rows)
            H.eq(by["811"].frozen, true, "(frozen)")
        end
        H.same({ by["811"].runs, Lines(by["811"], "Your own picks") }, { 6, {} }, how .. ": your 6, no note")
        H.eq(by["812"].runs, math.min(15, math.floor((14 * 60 - 6 * SLOW) / CAST)), how .. ": the plan's own gets the rest")
        H.eq(Secs(out, "Tanning Rack") <= 14 * 60, true, how .. ": within the time")
    end
    local FM, env = Setup()
    local rows = { Slow(env, Craft(FM, "811", TANNING, 16000)), Craft(FM, "812", TANNING, 15000), Craft(FM, "813", nil, 9000) }
    FM.SaveSetPick("811", { n = 12, from = "craft", pos = 2, since = env.clock, at = env.clock })
    local by, out = Plan(FM, env, rows)
    H.same({ In(out), by["811"].runs }, { "811 813", 12 }, "12 of yours stay 12, nothing else at the rack")
    H.same(Lines(by["811"], "Your own picks"), { "Your own picks craft 20 min at the Tanning Rack: the Tanning Rack stands 15 minutes. "
        .. "Craft the rest at another one an hour later." }, "the note")
    H.eq(#Lines(by["812"], "the Tanning Rack stands 15 minutes: the plan's other crafts there leave no time for it"), 1, "why the other is out")
end)

---------------------------------------------------------------- random plans

H.test("camp station: over random rows no plan's own picks need two stations of one character, and what is left out says so", function()
    local seed = 952
    local function Rnd(n)
        seed = (seed * 16807) % 2147483647
        return seed % n + 1
    end
    local two, left, plans = 0, 0, 0
    for round = 1, 60 do
        local FM, env, held = Setup(round % 2 == 0)
        FM.GetSettings().tableChar = "all"
        FM.FilterSet("picks").craftDiversity = round % 5 == 0 and 2 or 0
        env.GetMoney = function() return ({ 30000, 120000, 1000000 })[round % 3 + 1] end
        local rows, stations = {}, { SEWING, TANNING, OVEN }
        local kinds = {}
        for i = 1, 3 + Rnd(8) do
            local station = stations[Rnd(4)]
            local alt = Rnd(3) == 1 and "Bankalt" or nil
            rows[i] = Craft(FM, tostring(810 + i), station, 2500 + Rnd(16000), alt)
            if station then kinds[(alt or "me") .. station] = true end
            if Rnd(6) == 1 and not alt then held[rows[i].key] = Rnd(4) end
        end
        if Rnd(4) == 1 then held[stations[Rnd(3)]] = 1 end
        local price = { [SEWING] = Rnd(30000), [TANNING] = Rnd(30000), [OVEN] = Rnd(30000) }
        local _, out = Plan(FM, env, rows, price, ({ "ppg", "optimized", "pph" })[Rnd(3)])
        plans = plans + 1
        local at = {}
        for _, p in ipairs(out.picks) do
            local name = p.kind == "craft" and p.row.craft.stations and p.row.craft.stations[1].name
            local who = p.char or "me"
            if name and not p.extra then
                H.eq(at[who] == nil or at[who] == name, true, "round " .. round .. ": " .. tostring(at[who]) .. " and " .. name)
                at[who] = name
            end
        end
        for _, p in ipairs(out.picks) do
            local name = p.kind == "craft" and p.row.craft.stations and p.row.craft.stations[1].name
            local note = Lines(p, "shared cooldown")[1]
            if p.extra and name and at[p.char or "me"] and at[p.char or "me"] ~= name then
                left = left + 1
                H.eq(note, "Not in the plan: " .. SHARED:format(FM.StationName(name), FM.StationName(at[p.char or "me"])) .. ".",
                    "round " .. round .. ", " .. p.key)
            elseif note then
                error("round " .. round .. ", " .. p.key .. ": names a station the plan does not use: " .. note)
            end
        end
        if next(at) then two = two + 1 end
    end
    H.eq(plans == 60 and two > 30 and left > 20, true, string.format("(it had cases: %d plans, %d with a station, %d left out)", plans, two, left))
end)

-- FRV-1003, FRV-1004: rows with materials crafted at a station, slow crafts, stations that stand, cooldowns and picks of yours
H.test("material's station and time: over random rows one station of a character, within its time, each crafted material with its station", function()
    local seed = 1003
    local function Rnd(n)
        seed = (seed * 16807) % 2147483647
        return seed % n + 1
    end
    local mats, full, yours = 0, 0, 0
    for round = 1, 80 do
        local FM, env, held = Setup(round % 2 == 0)
        local me = FM.PlayerName()
        FM.GetSettings().tableChar = "all"
        env.GetMoney = function() return ({ 60000, 300000, 3000000 })[round % 3 + 1] end
        env.C_Spell = { GetSpellInfo = function(id) return { castTime = id * 1000 } end }
        local rows, stations, price = {}, { SEWING, TANNING, OVEN }, Rnd(4) > 1 and 1200 + Rnd(6000) or nil
        for i = 1, 3 + Rnd(6) do
            local alt = Rnd(4) == 1 and "Bankalt" or nil
            local row = Craft(FM, tostring(810 + i), stations[Rnd(5)], 4000 + Rnd(20000), alt)
            row.craft.spell = Rnd(3) == 1 and 40 + Rnd(80) or nil
            rows[i] = Rnd(2) == 1 and Cured(FM, row, TANNING, Rnd(3), price) or row
        end
        FM.curedAt = price
        local cooldown = Rnd(4) == 1
        if cooldown then Placed(FM, me, stations[Rnd(3)], Rnd(50) * 60) end
        if Rnd(4) == 1 then held[stations[Rnd(3)]] = 1 end
        if Rnd(3) == 1 then
            FM.SaveSetPick("811", { n = 1 + Rnd(12), from = "craft", pos = 1, since = env.clock, at = env.clock })
            yours = yours + 1
        end
        local _, out = Plan(FM, env, rows, { [SEWING] = Rnd(30000), [TANNING] = Rnd(30000), [OVEN] = Rnd(30000) }, ({ "ppg", "optimized", "pph" })[Rnd(3)])
        local at, own, secs, got = {}, {}, {}, {}
        for _, p in ipairs(out.picks) do
            local who, what = p.char or me, "round " .. round .. ", " .. p.key
            for _, s in ipairs(p.kind == "craft" and not p.extra and p.stations or {}) do
                local stands = who == me and FM.StationPlaced(s.key)
                if not stands then
                    if not p.amountSet then
                        H.eq(at[who] == nil or at[who] == s.name, true, what .. ": " .. tostring(at[who]) .. " and " .. s.name)
                        H.eq(who == me and cooldown, false, what .. ": a station to place while the cooldown runs")
                    end
                    at[who] = at[who] or s.name
                end
                local id = who .. "@" .. s.name
                local sum = s.secs or 0
                for key, n in pairs(s.crafts or {}) do
                    H.eq(n, p.mats[key].craft * CAST, what .. ": the time of its material")
                    sum = sum + n
                end
                H.eq(p.campSecs[id], sum, what .. ": its time")
                secs[id] = (secs[id] or 0) + sum
                if not p.amountSet and sum > 0 then own[id] = FM.StationSeconds(s, p.char ~= nil) end
                if s.how == "buy" or s.how == "craft" then
                    H.eq(got[id], nil, what .. ": bought twice")
                    got[id] = true
                end
                if s.mat then
                    H.eq(p.mats[s.mat].craft > 0, true, what .. ": a station for a material it buys")
                    mats = mats + 1
                end
            end
            local m = p.kind == "craft" and not p.extra and p.mats and p.mats[CURED]
            if m and (m.craft or 0) > 0 then
                local found = false
                for _, s in ipairs(p.stations or {}) do found = found or (s.crafts or {})[CURED] ~= nil end
                H.eq(found, true, what .. ": cured without a station")
            end
            if p.kind == "craft" and not p.extra and tostring(p.stopWhy):find("stands", 1, true) then full = full + 1 end
        end
        for id, room in pairs(own) do
            H.eq(secs[id] <= room + 0.001, true, string.format("round %d, %s: %d s of %d", round, id, secs[id], room))
        end
    end
    H.eq(mats > 20 and full > 8 and yours > 10, true, string.format("(it had cases: %d materials, %d ended by the time, %d of yours)", mats, full, yours))
end)

-- What a plan judged before is used again only while nothing it read changed (FRV-770): the stations and their time too
H.test("material's station and time: plans with the looks kept from the plan before are those made without them", function()
    local moved = 0
    local function World(seed, forget)
        local function Rnd(n)
            seed = (seed * 16807) % 2147483647
            return seed % n + 1
        end
        local FM, env, held = Setup(Rnd(2) == 1)
        if forget then
            FM.kept = setmetatable({}, { __newindex = function() end })
            local judge = FM.PicksJudge
            FM.PicksJudge = function(c)
                if c.kept then c.kept.looks = {} end
                return judge(c)
            end
        end
        env.C_Spell = { GetSpellInfo = function(id) return { castTime = id * 1000 } end }
        local rows, stations, price = {}, { SEWING, TANNING, OVEN }, 1200 + Rnd(6000)
        for i = 1, 5 + Rnd(3) do
            local row = Craft(FM, tostring(810 + i), stations[Rnd(5)], 4000 + Rnd(20000))
            row.craft.spell = Rnd(3) == 1 and 40 + Rnd(80) or nil
            rows[i] = Rnd(2) == 1 and Cured(FM, row, TANNING, Rnd(3), price) or row
        end
        FM.curedAt = price
        local prices, plans = { [SEWING] = 2000, [TANNING] = 2000, [OVEN] = 2000 }, {}
        for step = 1, 4 do
            local _, out = Plan(FM, env, rows, prices)
            local list = {}
            for _, p in ipairs(out.picks) do
                list[#list + 1] = table.concat({ p.key, p.kind, tostring(p.extra), tostring(p.runs), string.format("%.3f", p.score or 0),
                    Stations(p), tostring(p.stopWhy), p.mats and p.mats[CURED] and tostring(p.mats[CURED].craft) .. Plain(WhyBought(p)) or "" }, "|")
            end
            for key, why in pairs(out.pickWhy or {}) do list[#list + 1] = key .. "=" .. Plain(why) end
            table.sort(list)
            plans[step] = table.concat(list, "\n")
            local what = Rnd(4)
            if what == 1 then Placed(FM, FM.PlayerName(), stations[Rnd(3)], Rnd(20) * 60)
            elseif what == 2 then env.clock = env.clock + Rnd(10) * 60
            elseif what == 3 then held[stations[Rnd(3)]] = Rnd(2) - 1
            else prices[stations[Rnd(3)]] = Rnd(30000) end
        end
        return plans
    end
    for seed = 1, 25 do
        local kept, made = World(seed * 1004, false), World(seed * 1004, true)
        for step = 1, 4 do
            H.eq(kept[step], made[step], "seed " .. seed .. ", plan " .. step)
            if step > 1 and made[step] ~= made[step - 1] then moved = moved + 1 end
        end
    end
    H.eq(moved > 20, true, "(the changes moved the plan: " .. moved .. " times)")
end)

---------------------------------------------------------------- a plan that is held

H.test("camp station: a held plan goes on while its station stands and ends in a new one without it once the station is gone", function()
    local w = W.Load()
    local FM, env = w.FM, w.env
    local function PickOf(key)
        for _, p in ipairs(FM.trade.picks) do if p.key == key and not p.extra then return p end end
    end
    -- the vest needs a Tanning Rack
    for _, row in ipairs(FM.trade.crafts) do
        if row.key == M.VEST then
            row.craft.tools = { "Tanning Rack" }
            row.craft.stations = { { name = "Tanning Rack", key = TANNING, prof = "Leatherworking", learned = false, skill = 300 } }
        end
    end
    H.eq(PickOf(M.VEST) ~= nil, true, "(the vest is a pick)")
    Placed(FM, FM.PlayerName(), TANNING, 60)
    local at = FM.trade.pickAt
    env.clock = env.clock + 60
    W.Loot(w, M.LEATHER, 5)
    H.eq(FM.trade.pickAt, at, "it stands: the plan is held")
    H.eq(PickOf(M.VEST) ~= nil, true, "with the vest")
    env.clock = env.clock + 900
    W.Loot(w, M.LEATHER, 5)
    H.eq(FM.trade.pickAt ~= at, true, "gone, its cooldown runs: a new plan")
end)

-- The vest's cured leather is cured at a Tanning Rack (FRV-1003's report): from the recipe's data to the plan's steps
local function LoadRack()
    local files = {}
    for _, file in ipairs(W.FILES) do
        files[#files + 1] = file
        if file == "trade/sources/" then files[#files + 1] = "trade/RequirementData.lua" end
    end
    local w = W.Load(files)
    local FM, env = w.FM, w.env
    local recipes = env.ForeverArtisanLeatherworkingDB.chars["Tester--0000000A"].recipes
    recipes["Cured Leather"].tools = { { name = "Tanning Rack" } }
    recipes["Tanning Rack"] = { id = 1263072, itemId = tonumber(TANNING), learned = false, group = "Camping", name = "Tanning Rack",
        reagents = { { id = tonumber(M.LEATHER), n = 5 } } }
    FM.R().names[TANNING], FM.R().names[M.CURED] = "Tanning Rack", "Cured Leather"
    FM.R().last.fp[TANNING] = require("fixtures").Fingerprint({ owner = "x1", count = 1, buyout = 500, band = 3 })
    env.clock = env.clock + 60
    FM.RequestPass("refresh")
    W.Settle(w)
    local function Vest()
        for _, p in ipairs(FM.trade.picks) do if p.key == M.VEST and not p.extra then return p end end
    end
    return w, Vest
end

H.test("material's station, a held plan: the vest gets the rack for its leather, until all of it is cured", function()
    local w, Vest = LoadRack()
    local FM, env = w.FM, w.env
    local function Step() return Plain(FM.PickStationStep(Vest())) end
    local planned = Vest().mats[M.CURED].craft
    H.eq(planned, 90, "it cures its leather itself")
    H.same(Vest().toolsToBuy, { "Tanning Rack" }, "and buys the rack")
    H.eq(Step(), "buy a Tanning Rack up to 5s 0c and use it for Cured Leather", "its step")
    local at = FM.trade.pickAt
    W.Buy(w, M.LEATHER, 80, 100)
    W.Mailbox(w)
    W.TakeMail(w)
    Placed(FM, FM.PlayerName(), TANNING, 0)
    env.clock = env.clock + 60
    H.eq(W.Craft(w, M.CURED, 40), 40, "(40 cured)")
    H.eq(Step(), "use the Tanning Rack you placed for Cured Leather", "placed, 50 to go")
    H.eq(W.Craft(w, M.CURED, 50), 50, "(the rest)")
    H.eq(FM.PickStationStep(Vest()), nil, "all cured: it needs no station")
    H.eq(Plain(FM.PickStationText(Vest(), Vest().stations[1])), "Tanning Rack, needed no more (for Cured Leather)", "says its tooltip")
    env.clock = env.clock + 1200
    W.Loot(w, M.LEATHER, 5)
    H.same({ FM.trade.pickAt, Vest() ~= nil }, { at, true }, "the rack gone, the plan stays: the vests need none")
end)

H.test("material's station, a held plan: the rack gone before the leather is cured: your vest stays and says so", function()
    local w, Vest = LoadRack()
    local FM, env = w.FM, w.env
    W.Buy(w, M.LEATHER, 80, 100)
    H.eq(Vest().frozen, true, "(bought for: accepted)")
    W.Mailbox(w)
    W.TakeMail(w)
    Placed(FM, FM.PlayerName(), TANNING, 0)
    env.clock = env.clock + 60
    W.Craft(w, M.CURED, 40)
    H.same(Lines(Vest(), "Your camp features are on cooldown"), {}, "it stands: no note")
    env.clock = env.clock + 900
    W.Loot(w, M.LEATHER, 5)
    H.eq(Vest().mats[M.CURED].craft, 90, "still yours")
    H.eq(#Lines(Vest(), "Your camp features are on cooldown for 44 min"), 1, "with the minutes left")
    H.eq(Plain(FM.PickStationStep(Vest())), "buy a Tanning Rack up to 5s 0c and use it for Cured Leather", "and another rack for the rest")
end)

H.test("material's station, your accepted pick: all of it cured, a new plan keeps no gold for another rack and offers it to no pick", function()
    for _, how in ipairs({ "your rack", "another player's" }) do
        local w, Vest = LoadRack()
        local FM, env = w.FM, w.env
        local function New()
            env.clock = env.clock + 1200
            FM.RequestPass("refresh")
            W.Settle(w)
        end
        W.Buy(w, M.LEATHER, 80, 100)
        if how == "your rack" then W.Buy(w, TANNING, 1, 500) end
        W.Mailbox(w)
        W.TakeMail(w)
        H.eq(Vest().frozen, true, "(bought for: accepted)")
        if how == "your rack" then
            Placed(FM, FM.PlayerName(), TANNING, 0)
            W.Loot(w, TANNING, -1)
        end
        H.eq(W.Craft(w, M.CURED, 40), 40, "(40 cured)")
        New()
        local need = Vest().frozenNeed
        H.same(FM.PickBrings(Vest(), { "Tanning Rack" }), { "Tanning Rack" }, how .. ": 50 to cure, no rack: it gets one, others can use it")
        H.eq(W.Craft(w, M.CURED, 50), 50, "(the rest)")
        New()
        H.eq(Vest().frozen and Vest().mats[M.CURED].craft, 90, "(still your vest)")
        H.eq(need - Vest().frozenNeed, 500, how .. ": all cured: no gold for a rack")
        H.same(FM.PickBrings(Vest(), { "Tanning Rack" }), {}, how .. ": and no rack for others")
    end
end)

H.test("material's station, a held plan: the cooldown starts by another station: a new plan buys the leather", function()
    local w, Vest = LoadRack()
    local FM, env = w.FM, w.env
    local at = FM.trade.pickAt
    env.clock = env.clock + 60
    W.Loot(w, M.LEATHER, 5)
    H.eq(FM.trade.pickAt, at, "(the plan is held)")
    Placed(FM, FM.PlayerName(), SEWING, 0)
    env.clock = env.clock + 60
    W.Loot(w, M.LEATHER, 5)
    H.eq(FM.trade.pickAt ~= at, true, "no rack for an hour: a new plan")
    H.eq(#((Vest() or {}).stations or {}), 0, "without the rack")
    H.eq(((Vest() or { mats = {} }).mats[M.CURED] or {}).craft or 0, 0, "that cures nothing")
end)

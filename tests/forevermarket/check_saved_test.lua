-- tools/check_saved.lua (FRV-930), the check of a saved data copy, on made-up data: sound data has no problem, each break is
-- found by its own check, and only a break with the trace of an open bug counts as known.

local H = require("harness")
local F = require("fixtures")

local Check = assert(loadfile("addons/ForeverMarket/tools/check_saved.lua"))("module")
local B = F.Base36
local EPOCH = 1767225600
local N = 400000 -- the newest minute of the data
local REALM = "Test Realm-Alliance"

local function At(minutes) return EPOCH + minutes * 60 end -- a clock minute as epoch seconds
local function Line(...) return table.concat({ ... }, ",") end

-- Six hour records of three days at one price, and the week before them in days
local function Item(price)
    local records, days = {}, {}
    for i = 11, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(N - i * 360)
        f[2], f[3], f[9], f[10], f[11], f[22] = B(price), B(50), B(360), B(5), B(3), B(5)
        records[#records + 1] = table.concat(f, ",")
    end
    local today = math.floor(N / 1440)
    for i = 10, 4, -1 do
        days[#days + 1] = Line("D" .. B(today - i), "4", "4", B(price), B(price * 4), B(200), "5", B(price * 5), "0", "0")
    end
    return { d = table.concat(records, ";"), r = table.concat(days, ";") }
end

-- Sound data of one character: 20 hides bought, 10 of them sold and 5 on the AH; a belt sniped
local function Sound()
    local bought, sniped = At(N - 300), At(N - 280)
    local r = {
        names = { ["1000"] = "Wolf Hide", ["1001"] = "Fine Belt" },
        facts = { ["1000"] = "20:20", ["1001"] = "100:1" },
        items = { ["1000"] = Item(150), ["1001"] = Item(9000) },
        goldLast = { Ann = { t = At(N), copper = 50000 } },
        buys = { Line(bought, "1000", "20", "2000", "Ann"), Line(sniped, "1001", "1", "5000", "Ann") },
        posts = {
            Line(B(N - 3000), "Ann", "1001", "1", B(9000), "2", "i", "a1", B(20), B(20)),
            Line(B(N - 250), "Ann", "1000", B(10), B(150), "2", "c", "a2"),
            Line(B(N - 230), "Ann", "1001", "1", B(9000), "1", "i", "a4"),
            Line(B(N - 100), "Ann", "1000", B(5), B(150), "2", "c", "a3"),
        },
        invoices = { Line(B(N - 200), "Ann", "seller", "Wolf Hide", "Bob", B(10), B(1500), "0", B(40), B(75), B(N - 150)),
            -- (the mail of a gear variant names the variant)
            Line(B(N - 140), "Ann", "seller", "Fine Belt of the Owl", "Bob", "1", B(9000), "0", "0", B(450), B(N - 140)) },
        events = { Line(B(N - 260), "Ann", "nexpired", "Fine Belt", "a1", "0"), Line(B(N - 230), "Ann", "nsold", "Wolf Hide", "a2", "0") },
        owned = { Ann = { t = At(N - 90), q = At(N - 90), full = true, list = "a3:1000:5:" .. B(150) .. ":a:" .. B(20000) } },
        pool = { Ann = { t = At(N - 400), at = At(N), items = { ["1000"] = "5|500|b:" .. bought .. ":5:500", ["1001"] = "1|5000|b:" .. sniped .. ":1:5000" },
            out = { ["1000"] = "5|500|" .. At(N - 100) .. "|b:" .. bought .. ":5:500" } } },
        snipe = { times = { Line(At(N - 3000), "p", "1"), Line(sniped, "a", "1001", "1", "5500", "9000", "5500", "5000", "5000", "bought", "s") },
            budget = { Ann = { base = 60000, total = 5000, day = 5000, since = At(N - 290), reset = At(N + 600), spent = { ["1001"] = 5000 }, units = { ["1001"] = 1 } } } },
        savedPlans = { Ann = { t = At(N), plan = { pickBudget = 10000, pickPlan = 2, pickNeed = 7000, pickDeposits = 60, pickExpected = 900, picks = {
            { key = "1000", kind = "flip", invest = 4000, deposit = 40, expected = 500 },
            { key = "1001", kind = "flip", invest = 3000, deposit = 20, expected = 400 },
            { key = "1002", kind = "flip", extra = true, invest = 8000, deposit = 20, expected = 400 },
        } } } },
        expected = { Ann = { Line(B(N - 1440), "10", "10", "10", "10"), Line(B(N), "10", "10", "10", "10") } },
        gold = { Line(B(N - 320), "Ann", B(57000)), Line(B(N - 290), "Ann", B(55000)) },
        vendor = { Line(At(N - 330), "s", "1002", "1", "10", "Ann") },
        farm = { mobs = { [7] = { n = "Wolf", l = 1, c = 5 } }, names = { Wolf = 7 } },
    }
    return { version = 1, settings = {}, gearInfo = { build = "1.60.1.71542", items = {} }, realms = { [REALM] = r },
        timings = { Line("pass", At(N), "1", "refresh", "", "1", "1", "1", "1", "1", "") } }, r
end

-- The data as the AddOn itself saves it: loaded once, so its next load has nothing to add
local function Saved()
    local db, r = Sound()
    local FM, env = H.LoadAddon("addons/ForeverMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua" })
    env.GetRealmName = function() return "Test Realm" end
    env.UnitFactionGroup = function() return "Alliance" end
    env.UnitName = function() return "Ann" end
    env.clock = At(N) + 60
    env.ForeverMarketDB = db
    FM.InitializeSavedData()
    FM.R()
    return db, r
end

-- { [check's name] = { new = n, ticket = n, ... } } of the checks that found something
local function Found(db)
    local found, results = {}, Check.Run(db)
    for _, out in ipairs(results) do
        local counts = {}
        if #out.problems > 0 then counts.new = #out.problems end
        for ticket, list in pairs(out.known) do counts[ticket] = #list end
        if next(counts) then found[out.name] = counts end
    end
    return found, results
end

-- The sorted lines "name: new 1" of what was found
local function Text(found)
    local lines = {}
    for name, counts in pairs(found) do
        for what, n in pairs(counts) do lines[#lines + 1] = name .. ": " .. what .. " " .. n end
    end
    table.sort(lines)
    return table.concat(lines, "\n")
end

H.test("sound data: no problem, every check looked at something, the data left as it was", function()
    local db = Saved()
    local before = {}
    local function Walk(t, path, out)
        for k, v in pairs(t) do
            if type(v) == "table" then Walk(v, path .. "." .. tostring(k), out) else out[path .. "." .. tostring(k)] = v end
        end
        return out
    end
    Walk(db, "", before)
    local found, results = Found(db)
    local texts = {}
    for _, out in ipairs(results) do
        for _, text in ipairs(out.problems) do texts[#texts + 1] = out.name .. ": " .. text end
        if out.n == 0 then texts[#texts + 1] = out.name .. ": nothing checked" end
    end
    H.eq(table.concat(texts, "\n"), "", "problems")
    H.eq(next(found), nil, "known bugs")
    H.same(Walk(db, "", {}), before, "the data")
    local _, failed = Check.Report(results, 3)
    H.eq(failed, false, "a problem that is not known")
end)

H.test("each break is a problem of its own check", function()
    local db, r = Saved()
    r.buys[3] = r.buys[1]                                                    -- out of order and twice; two purchases for its lots
    r.farm.names.Bear = 7                                                    -- a name of no mob
    r.invoices[3] = Line(B(N - 140), "Ann", "seller", "Wolf Hide", "Bob", "1", B(700), "0", "0", B(70), B(N - 140)) -- no post at 7s, 10% cut
    r.events[3] = Line(B(N - 90), "Ann", "nsold", "Wolf Hide", "", "")       -- no auction ID
    r.posts[1] = Line(B(N - 3000), "Ann", "1001", "1", B(9000), "2", "i", "a1", B(25), B(20)) -- 25c paid for a deposit of 20c
    r.pool.Ann.out["1001"] = "2|100|" .. At(N - 50) .. "|"                   -- nothing of it listed
    r.pool.Ann.items["1001"] = "2|5000|b:" .. At(N - 280) .. ":2:5000"       -- 2 of a purchase of 1
    r.owned.Ann.list = r.owned.Ann.list .. ",a9:1001:1:" .. B(100) .. ":a:5" -- an auction nobody posted
    r.snipe.times[3] = Line(At(N - 20), "a", "1000", "2", "100", "150", "300", "150", "300", "bought", "s") -- above its limit, not logged
    r.savedPlans.Ann.plan.pickNeed = 7500                                    -- not what its rows need
    r.expected.Ann[3] = r.expected.Ann[2]
    r.items["1001"].r = Line("D" .. B(math.floor(N / 1440) - 5), "4", "4", B(9000), B(20000), B(200), "0", "0", "0", "0") -- four at 90s, 2g in all
    r.invoices[4] = Line(B(N - 130), "Ann", "buyer", "Strange Thing", "Bob", "1", B(5), "0", "0", "0", B(N - 130))
    db.timings[2] = Line("pass", At(N), "1", "nonsense", "", "1", "1", "1", "1", "1", "")
    local found, results = Found(db)
    H.eq(Text(found), table.concat({
        "Every paid deposit is what FM.Deposit says: new 1",
        "Every recorded pass had a cause the settings allow: new 1",
        "Every running auction has its post: new 1",
        "Every sale mail has a post of its own character: new 1",
        "Expected result: one line per character and day: new 1",
        "Farm log: names and drops belong to a mob of the log: new 1",
        "Logs in time order, no line twice: new 2",
        "Prices: a day's lowest price is not above its mean: new 1",
        "Sniper: a day's budget equals the purchases of the day: new 1",
        "Sniper: every purchase logged once, inside its limit and cap: new 2",
        "Sold and expired notifications have their auction ID, posts once their log is full: new 1",
        "Stock lots add up and none is larger than its purchase: new 1",
        "The AH's cut is 5% on every sale mail (15% at a neutral one): new 1",
        "The AddOn knows the item of every AH mail: new 1",
        "The saved plan's totals are its rows' and inside its budget: new 1",
        "Units \"on the AH\" have an auction or a mail on its way: new 1",
    }, "\n"), "what is found")
    local _, failed = Check.Report(results, 3)
    H.eq(failed, true, "the exit code's word")
end)

H.test("a break with the trace of an open bug is known, the same break without it is new", function()
    local db, r = Saved()
    -- FRV-924: a price the game cannot read
    r.items["1001"].r = Line("D" .. B(math.floor(N / 1440) - 5), "4", "4", B(4294967295), B(4294967295), B(200), "0", "0", "0", "0")
    -- FRV-889: over the budget with a number of your own
    local plan = r.savedPlans.Ann.plan
    plan.pickBudget, plan.picks[2].amountSet = 6000, true
    local found, results = Found(db)
    H.eq(Text(found), table.concat({
        "Prices: a day's lowest price is not above its mean: FRV-924 1",
        "The saved plan's totals are its rows' and inside its budget: FRV-889 1",
    }, "\n"), "what is found")
    local _, failed = Check.Report(results, 3)
    H.eq(failed, false, "known bugs alone")
    -- the ticket's fix takes it out of the list: the same data is a problem then
    local known = Check.KNOWN["FRV-924"]
    Check.KNOWN["FRV-924"] = nil
    H.eq(Found(db)["Prices: a day's lowest price is not above its mean"].new, 1, "without its entry")
    Check.KNOWN["FRV-924"] = known
end)

H.test("a file that is no saved data ends with a message and no result", function()
    H.eq(Check.Read("tests/forevermarket/no_such_file.lua"), nil, "a missing file")
    H.eq(Check.Read("tests/lib/fixtures.lua"), nil, "another Lua file")
end)

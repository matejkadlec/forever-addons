-- tools/check_saved.lua (FRV-930), the check of a saved data copy, on made-up data: sound data has no problem, each break is
-- found by its own check, and only a break with the trace of an open bug counts as known.

local H = require("harness")
local F = require("fixtures")

local Check = assert(loadfile("addons/ForeverFreeMarket/tools/check_saved.lua"))("module")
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
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua" })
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
        "Auction IDs: on sold and expired notifications, on posts but for single ones: new 1",
        "Every paid deposit at your faction's house is what FM.Deposit says: new 1",
        "Every recorded pass had a cause the AddOn knows, a trigger's only with Auto-refresh on: new 1",
        "Every running auction has its post: new 1",
        "Every sale mail has a post of its own character: new 1",
        "Expected result: one line per character and day: new 1",
        "Farm log: names and drops belong to a mob of the log: new 1",
        "Logs in time order, no line twice: new 2",
        "Prices: a day's lowest price is not above its mean: new 1",
        "Sniper: a day's budget equals the purchases of the day: new 1",
        "Sniper: every purchase logged once, inside its limit and cap: new 2",
        "Stock lots add up and none is larger than its purchase: new 1",
        "The AH's cut is 5% on every sale mail of your faction's house: new 1",
        "The AddOn knows the item of every AH mail: new 1",
        "The saved plan's totals are its rows' and inside its budget: new 1",
        "Units \"on the AH\" have an auction or a mail on its way: new 1",
    }, "\n"), "what is found")
    local _, failed = Check.Report(results, 3)
    H.eq(failed, true, "the exit code's word")
end)

H.test("a break with the trace of an open bug is known, the same break without it is new", function()
    local db, r = Saved()
    -- FRV-924: a price the game could not read, on a day before its fix
    local function Day(day) return Line("D" .. B(day), "4", "4", B(4294967295), B(4294967295), B(200), "0", "0", "0", "0") end
    r.items["1001"].r = Day(math.floor(N / 1440) - 5)
    local found, results = Found(db)
    H.eq(Text(found), "Prices: a day's lowest price is not above its mean: FRV-924 1", "what is found")
    local _, failed = Check.Report(results, 3)
    H.eq(failed, false, "known bugs alone")
    -- a day from the fix on (2026-12-27) has no such number: the same line is a problem there
    r.items["1001"].r = Day(359)
    H.eq(Text((Found(db))), "Prices: a day's lowest price is not above its mean: FRV-924 1", "the day before the fix")
    r.items["1001"].r = Day(360)
    H.eq(Found(db)["Prices: a day's lowest price is not above its mean"].new, 1, "the day of the fix")
    r.items["1001"].r = Day(math.floor(N / 1440) - 5)
    -- a bug's line taken out of the list: the same data is a problem then
    local known = Check.KNOWN["FRV-924"]
    Check.KNOWN["FRV-924"] = nil
    H.eq(Found(db)["Prices: a day's lowest price is not above its mean"].new, 1, "without its entry")
    Check.KNOWN["FRV-924"] = known
end)

local PLAN = "The saved plan's totals are its rows' and inside its budget"
local BUDGET = "Sniper: a day's budget equals the purchases of the day"
local IDS = "Auction IDs: on sold and expired notifications, on posts but for single ones"
local CUT = "The AH's cut is 5% on every sale mail of your faction's house"
local DEPOSIT = "Every paid deposit at your faction's house is what FM.Deposit says"
local PASSES = "Every recorded pass had a cause the AddOn knows, a trigger's only with Auto-refresh on"
local NAMES = "The AddOn knows the item of every AH mail"
local USUAL = "Prices: the usual price stays the same while no scan is added"
local LOADING = "Loading the data adds new settings only"

-- What Found says of the sound data once change(r, db) has changed it, as text, and the notes of each check
local function After(change)
    local db, r = Saved()
    change(r, db)
    local found, results = Found(db)
    local notes = {}
    for _, out in ipairs(results) do notes[out.name] = table.concat(out.notes, "\n") end
    return Text(found), notes, results
end

H.test("the plan: an overrun is a problem, also by what is bought again, one of a plan changed since is none", function()
    local function Over(change)
        return (After(function(r)
            local plan = r.savedPlans.Ann.plan
            plan.pickBudget = 6000
            change(plan, plan.picks)
        end))
    end
    H.eq(Over(function() end), PLAN .. ": new 1", "the plan's own picks")
    H.eq(Over(function(_, picks) picks[2].amountSet = true end), PLAN .. ": new 1", "beside your number")
    H.eq(Over(function(_, picks) picks[2].frozen, picks[2].frozenNeed, picks[2].amountEdit = true, 3000, true end), PLAN .. ": new 1", "beside a frozen pick")
    -- you bought for the first pick since: it is accepted (frozen without a need of its own yet), the plan is still that one
    H.eq(Over(function(plan, picks)
        picks[1].frozen, picks[2].amountSet = true, true
        picks[4] = { key = "1003", kind = "flip", invest = 1000, deposit = 10, expected = 100 }
        plan.pickPlan, plan.pickNeed, plan.pickDeposits, plan.pickExpected = 3, 8000, 70, 1000
    end), PLAN .. ": new 1", "a pick accepted since")
    -- a frozen pick buys a unit again that its crafts took from another: over the budget by just that (FRV-958)
    local function Again(plan, picks)
        picks[1].frozen, picks[1].frozenNeed, picks[1].frozenSpent = true, 3000, { ["1002"] = 1 }
        picks[1].buys = { { key = "1002", ah = 4, top = 1000 } }
        plan.pickFrozenNeed = 4000
    end
    H.eq(Over(Again), PLAN .. ": new 1", "by a unit bought again")
    H.eq(Over(function(plan, picks)
        Again(plan, picks)
        plan.pickBudget = 7000
    end), "", "inside it with that unit")
    H.eq(Over(function(_, picks) picks[1].frozen, picks[2].frozen = true, true end), PLAN .. ": new 1", "every pick accepted since")
    H.eq(Over(function(plan) plan.pickWait = "a hidden pick is back" end), PLAN .. ": new 1", "what waits is no reason for it")
    H.eq(Over(function(plan) plan.pickEdit = 1 end), "", "changed since it was made: the next plan is inside it again")
    -- a frozen pick that buys lost units again: its need is in no row, the deposits are judged as ever
    H.eq((After(function(r)
        local plan = r.savedPlans.Ann.plan
        plan.picks[1].frozen, plan.picks[1].frozenNeed = true, 4000
        plan.pickLinked, plan.pickNeed, plan.pickFrozenNeed, plan.pickDeposits = "1000:1002-3", 10000, 7000, 90
    end)), PLAN .. ": new 1", "wrong deposits beside units bought again")
    -- a flip a search shows to be none any more buys nothing, only the units it has count (FRV-1124)
    local function None(need) return (After(function(r)
        local plan = r.savedPlans.Ann.plan
        plan.picks[2].noFlip = { t = At(N), all = 3, pays = 1, invest = 0, expected = 0 }
        plan.pickNeed, plan.pickExpected = need, 500
    end)) end
    H.eq(None(4000), "", "the other pick's gold alone")
    H.eq(None(7000), PLAN .. ": new 1", "its gold still in the total")
    -- accepted, it waits for its crafting station: its gold and deposit count, not its place nor its Expected (FRV-1215)
    local function Waits(change) return (After(function(r)
        local plan = r.savedPlans.Ann.plan
        table.insert(plan.picks, 3, { key = "1003", kind = "craft", waits = { char = "Ann", need = "Tanning Rack", first = "Sewing Machine" },
            frozen = true, invest = 1200, frozenNeed = 1200, deposit = 5, expected = 300 })
        plan.pickNeed, plan.pickFrozenNeed, plan.pickDeposits = 8200, 1200, 65
        change(plan)
    end)) end
    H.eq(Waits(function() end), "", "one that waits for its station")
    H.eq(Waits(function(plan) plan.pickNeed = 7000 end), PLAN .. ": new 1", "its gold is not held back")
    H.eq(Waits(function(plan) plan.pickPlan = 3 end), PLAN .. ": new 1", "it takes a place")
    H.eq(Waits(function(plan) plan.pickExpected = 1200 end), PLAN .. ": new 1", "its Expected counts")
    -- unfrozen after some of it was bought: the totals still have what it needed then
    local text, notes = After(function(r)
        local plan = r.savedPlans.Ann.plan
        plan.picks[1].boughtAt, plan.pickNeed = At(N), 5000
    end)
    H.eq(text, "", "totals from before a pick was unfrozen")
    H.eq(notes[PLAN]:find("unfrozen", 1, true) ~= nil, true, "said in a note")
    H.eq((After(function(r)
        local plan = r.savedPlans.Ann.plan
        plan.picks[1].frozen, plan.pickNeed, plan.pickFrozenNeed = true, 5000, 2000
    end)), "", "and from before it was frozen again")
end)

H.test("the sniper's budget: a purchase the server never answered counts", function()
    local lost = Line(At(N - 200), "a", "1000", "2", "200", "150", "400", "150", "300", "noAnswer", "s")
    local function Add(gold, more)
        return (After(function(r)
            r.snipe.times[3] = lost
            local b = r.snipe.budget.Ann
            b.day, b.total, b.spent["1000"] = 5000 + gold, 5000 + gold, gold > 0 and gold or nil
            if more then r.snipe.budget.Bea = more end
        end))
    end
    H.eq(Add(300), "", "its gold stays counted")
    H.eq(Add(0), BUDGET .. ": new 1", "its gold is missing")
    -- with a second character nobody knows whose it was: right with and without it, never with another sum
    local bea = { day = 0, reset = At(N + 600), spent = {} }
    H.eq(Add(300, bea) .. Add(0, bea), "", "Ann's or Bea's")
    H.eq(Add(200, bea), BUDGET .. ": new 2", "neither: the day and the item")
end)

H.test("posts without an auction ID: single ones are a note, a row of them or those a full log's trim leaves new", function()
    -- the log full: 10,000 older posts before the four
    local function Log(missing, count)
        return function(r)
            local posts = {}
            for i = 1, count do
                posts[i] = Line(B(N - 20000 + i), "Ann", "1001", "1", B(9000), "1", "i", missing[i] and "" or "x" .. i, "", B(10))
            end
            for _, line in ipairs(r.posts) do posts[#posts + 1] = line end
            r.posts = posts
        end
    end
    H.eq((After(Log({ [10000] = true, [9899] = true, [9798] = true }, 10000))), IDS .. ": new 3", "every 101st from the 10,000th back (FRV-916)")
    local text, notes = After(Log({ [9899] = true, [9000] = true }, 10000))
    H.eq(text, "", "one there and one elsewhere: chance")
    H.eq(notes[IDS]:find("2 single", 1, true) ~= nil, true, "is a note")
    H.eq((After(Log({ [500] = true, [501] = true, [502] = true, [503] = true, [504] = true }, 10000))), IDS .. ": new 5", "five in a row")
    local many = {}
    for i = 1, 200, 20 do many[i] = true end
    H.eq((After(Log(many, 200))), IDS .. ": new 10", "one in twenty, the log not full")
end)

H.test("a neutral Auction House: its cut and deposits are a note, not a problem", function()
    local text, notes = After(function(r, db)
        db.realms["Test Realm-Neutral"] = { posts = { Line(B(N - 240), "Ann", "1001", "1", B(8000), "2", "i", "n1", B(500), B(20)) } }
        r.invoices[3] = Line(B(N - 130), "Ann", "seller", "Fine Belt", "Bob", "1", B(8000), "0", "0", B(1200), B(N - 130))
    end)
    H.eq(text, "", "problems")
    H.eq(notes[CUT]:find("1 sales that can be of the neutral house, not judged: cut 15.0% to 15.0%", 1, true) ~= nil, true, notes[CUT])
    H.eq(notes[DEPOSIT]:find("1 posts at the neutral house, not judged: 1 paid", 1, true) ~= nil, true, notes[DEPOSIT])
end)

H.test("passes: a trigger not ticked today is a note, one with Auto-refresh off a problem", function()
    local function Pass(flags) return function(_, db)
        db.settings.tableAutoScan = false
        db.timings[2] = Line("pass", At(N), "1", "scan", flags, "1", "1", "1", "1", "1", "")
    end end
    local text, notes = After(Pass("a"))
    H.eq(text, "", "ticked then, not today")
    H.eq(notes[PASSES], "1 passes for \"scan\", whose trigger is not ticked today", "the note")
    H.eq((After(Pass("w"))), PASSES .. ": new 1", "Auto-refresh off")
    -- the passes are all realms': a character of another one may tick it for itself
    _, notes = After(function(r, db)
        Pass("a")(r, db)
        db.realms["Test Realm-Horde"] = { settings = { Orc = { tableAutoScan = true } } }
    end)
    H.eq(notes[PASSES], "", "ticked by a character of the other faction")
end)

H.test("names: only gear has variants, as in the game", function()
    H.eq((After(function(r)
        r.invoices[3] = Line(B(N - 130), "Ann", "buyer", "Wolf Hide Bag", "Bob", "1", B(5), "0", "0", "0", B(N - 130))
    end)), NAMES .. ": new 1", "a bag is no variant of the hide, which stacks")
end)

-- Prices on three days before today only, the first of them in three scans that leave the 72 hours of records later today:
-- their median is 100, their mean 200, which it counts at from the start (FRV-886)
local function ThreeDays(r, rolled)
    local records = {}
    local function Record(minutes, price)
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1], f[2], f[3], f[9], f[10], f[11], f[22] = "r" .. B(minutes), B(price), B(50), B(360), B(5), B(3), B(5)
        records[#records + 1] = table.concat(f, ",")
    end
    local first = N - 3 * 1440
    Record(first + 20, 100)
    Record(first + 40, 100)
    Record(first + 60, 400)
    Record(N - 2 * 1440, 50)
    Record(N - 1440, 200)
    r.items["1000"] = { d = table.concat(records, ";"), r = rolled }
end

H.test("prices: a 0, and a usual price that moves without a scan", function()
    H.eq((After(function(r) r.items["1000"].d = r.items["1000"].d:gsub("(r%w+),%w+,", "%1,0,", 1) end)):find("Prices: none is 0 or not a number: new", 1, true) ~= nil, true, "a price of 0")
    H.eq((After(function(r) ThreeDays(r) end)), "", "a day that leaves the records keeps its price")
    -- a rollup of that day without its sum: the day's mean changes as its scans join it
    H.eq((After(function(r) ThreeDays(r, "D" .. B(math.floor(N / 1440) - 3) .. ",4,4") end)), USUAL .. ": new 1", "a day that moves")
end)

H.test("loading: a value it changes, data that does not load, a clean-up that stops", function()
    -- saved by the whole AddOn, its one-time repairs done: else only the second load is judged
    local db, r = Saved()
    Check.Session(Check.Realm(db, REALM), db, At(N) + 60)
    local _, results = Found(db)
    for _, out in ipairs(results) do if out.name == LOADING then H.eq(table.concat(out.notes), "", "nothing to add or mend") end end
    local depth, scan = r.depth, db.settings.tableAutoScan
    r.depth = nil
    H.eq(Text((Found(db))), LOADING .. ": new 1", "a table that was not there")
    r.depth, db.settings.tableAutoScan = depth, nil
    local text
    text, results = Found(db)
    H.eq(Text(text), "", "a new setting is no problem")
    for _, out in ipairs(results) do if out.name == LOADING then H.eq(out.notes[1], "new settings: tableAutoScan", "it is a note") end end
    db.settings.tableAutoScan = scan
    local load = H.LoadAddon
    H.LoadAddon = function(...)
        local FM, env = load(...)
        FM.InitializeSavedData = function() error("a broken migration") end
        return FM, env
    end
    local ok, err = pcall(function()
        local found
        found, results = Found(db)
        text = Text(found)
    end)
    H.LoadAddon = load
    H.eq(ok, true, tostring(err))
    H.eq(text, LOADING .. ": new 1", "the loading alone has the problem")
    H.eq(results[1].n > 0, true, "the checks of the saved lines still ran")
    local waits = 0
    for _, out in ipairs(results) do if out.notes[1] == "not checked: the data does not load" then waits = waits + 1 end end
    H.eq(waits, 7, "the checks that read the loaded data say that they could not")
    -- the sweep meets what only it reads
    H.LoadAddon = function(...)
        local FM, env = load(...)
        FM.SweepItems = function() error("a broken clean-up") end
        return FM, env
    end
    ok, err = pcall(function() text = Text((Found(db))) end)
    H.LoadAddon = load
    H.eq(ok, true, tostring(err))
    H.eq(text, "The login's clean-up 62 days ahead runs without an error: new 1", "the clean-up")
end)

H.test("a file that is no saved data ends with a message and no result", function()
    H.eq(Check.Read("tests/foreverfreemarket/no_such_file.lua"), nil, "a missing file")
    H.eq(Check.Read("tests/lib/fixtures.lua"), nil, "another Lua file")
end)

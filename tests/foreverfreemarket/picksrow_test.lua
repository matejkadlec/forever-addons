-- ForeverFreeMarket's Picks tab, the row above its table (FRV-221): ui/table/PicksRow.lua, core/Enable.lua.
-- Rules (the maintainer's, 2026-11-27):
--   * the two options are named "Auto-refresh" and "Keep edits"; no text the player reads uses the old names "Lock plan
--     after refresh" and "Lock manual plan changes"
--   * Auto-refresh is the old lock turned around: checked = the plan refreshes by itself. A saved choice keeps its
--     behaviour and the default stays "held" (Auto-refresh unchecked); Keep edits keeps its meaning and default
--   * the summary line has the window's width to itself and no longer says when the plan was made (its tooltip does);
--     a line that is still too long shows the budget as "6g 95s (90%)"
--   * the manual amounts' gold boxes take 4 digits: an amount up to 9999g 99s 99c
-- What the row looks like (both checkboxes at its right end, the boxes' widths) is the in-game test's job.

local H = require("harness")

local ADDON = "addons/ForeverFreeMarket"
local G = 10000 -- copper in 1g

-- The AddOn's Lua files, from its .toc
local function LuaFiles()
    local files = {}
    for line in io.lines(ADDON .. "/ForeverFreeMarket.toc") do
        local file = line:gsub("\r", ""):match("^([%w_\\/]+%.lua)$")
        if file then files[#files + 1] = (file:gsub("\\", "/")) end
    end
    return files
end

-- A file's code without its comments (a line comment starts at "--" outside a string)
local function Code(path)
    local out = {}
    for line in io.lines(path) do
        local quote, cut = nil, nil
        local i = 1
        while i <= #line do
            local ch = line:sub(i, i)
            if quote then
                if ch == "\\" then i = i + 1 elseif ch == quote then quote = nil end
            elseif ch == '"' or ch == "'" then
                quote = ch
            elseif ch == "-" and line:sub(i, i + 1) == "--" then
                cut = i
                break
            end
            i = i + 1
        end
        out[#out + 1] = cut and line:sub(1, cut - 1) or line
    end
    return table.concat(out, "\n")
end

H.test("picks row: no text of the AddOn names the options by their old names", function()
    local files = LuaFiles()
    H.eq(#files > 30, true, "the .toc lists the AddOn's files")
    local found = {}
    for _, file in ipairs(files) do
        local code = Code(ADDON .. "/" .. file):lower()
        for _, old in ipairs({ "lock plan after refresh", "lock manual plan changes", "a locked plan", "locked plan keeps" }) do
            if code:find(old, 1, true) then found[#found + 1] = file .. ": " .. old end
        end
    end
    H.same(found, {}, "the old names outside comments")
    local source = Code(ADDON .. "/ui/table/Frame.lua")
    H.eq(source:find('"Auto-refresh"', 1, true) ~= nil, true, "the checkbox Auto-refresh")
    H.eq(source:find("keepEdits", 1, true), nil, "Keep edits is no longer in the budget row (FRV-621)")
    H.eq(Code(ADDON .. "/ui/Filters.lua"):find('label = "Keep edits"', 1, true) ~= nil, true, "but in the Filters dialog")
end)

H.test("picks row: Auto-refresh is on by default, and a saved choice keeps its behaviour", function()
    local function Session(saved)
        local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/calc/", "trade/Crafters.lua" })
        env.ForeverMarketDB = saved
        FM.InitializeSavedData()
        return FM
    end
    local fresh = Session(nil)
    H.eq(fresh.AutoRefresh(), true, "a new install: Auto-refresh checked (FRV-1080)")
    H.eq(fresh.PicksLockManual(), true, "and Keep edits is on")
    -- "Lock plan after refresh" switched off before the update: the plan still refreshes by itself (Auto-refresh checked)
    H.eq(Session({ settings = { tablePicksLock = false } }).AutoRefresh(), true, "a saved lock off stays: Auto-refresh on")
    H.eq(Session({ settings = { tablePicksLock = true } }).AutoRefresh(), false, "a saved lock on stays: Auto-refresh off")
    H.eq(Session({ settings = { tablePicksLockManual = false } }).PicksLockManual(), false, "Keep edits off stays off")
end)

H.test("picks row: the summary line names no time, and has a short budget for a line that is too long", function()
    local FM = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
        "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE })
    FM.InitializeSavedData()
    local function Plain(text)
        return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    H.AutoRefresh(FM, false)
    -- a held plan of 14:12: 90% of 7g 73s
    FM.trade = { picks = {}, pickGold = 77300, pickPlan = 3, pickNeed = 14200, pickExpected = 2100, pickAt = 1795100000,
        pickBudget = 69570, pickFunds = { mode = "pct", pct = 90, budget = 69570, gold = 77300 } }
    H.eq(FM.AutoRefresh(), false, "the plan is held")
    local line = Plain(FM.TablePickSummary())
    H.eq(line:find("locked", 1, true), nil, "no note of when it was locked: " .. line)
    H.eq(line:find("Budget: 90% of your gold = 6g 95s", 1, true) ~= nil, true, "the budget in full: " .. line)
    H.eq(line:find("3 picks", 1, true) ~= nil, true, "the picks")
    H.eq(line:find("expected", 1, true) ~= nil, true, "and what they are expected to earn")
    local short = Plain(FM.TablePickSummary(true))
    H.eq(short:find("Budget: 6g 95s (90%)", 1, true) ~= nil, true, "the short budget: " .. short)
    H.eq(#short < #line, true, "which is shorter")
end)

-- Rules (FRV-1245): a plan over its budget ends with one line. Over all the gold it counts: the red one; over the budget only:
-- the orange one with the gold it uses, rounded up, and the budget that counts. Its gold is the summary's, never the purse
H.test("picks: the line at the end of a plan over its budget: over the budget only, or over all the gold (FRV-1245)", function()
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
        "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE })
    FM.InitializeSavedData()
    local G = 10000
    -- need, the gold and the budget's settings as Picks has them
    local function Line(need, gold, settings)
        local funds = FM.PicksBudget(gold, settings)
        FM.trade = { picks = {}, pickPlan = 2, pickNeed = need, pickGold = gold, pickBudget = funds.budget, pickFunds = funds }
        local id, text = FM.PlanEndLine(FM.trade)
        H.eq(id ~= nil, FM.TablePickSummary():find("over budget", 1, true) ~= nil, "a line whenever the summary says over budget")
        return id, text
    end
    local function Pct(pct, over) return { tableInvestPct = pct, tablePicksOverGold = over } end
    local function Scope(used, planned)
        return { "scope", string.format("Over the budget's scope: Using %d%% of your gold (%s planned)", used, planned) }
    end
    -- the reported case: 170g 50s of 193g 95s, 80% planned; the purse holds 25g 63s after the purchases
    env.GetMoney = function() return 256300 end
    H.same({ Line(1705000, 1939500, Pct(80)) }, Scope(88, "80%"), "the reported case")
    H.same({ Line(1705000, 1939500, Pct(100)) }, {}, "the whole gold planned: no line")
    -- the edges
    H.same({ Line(80 * G, 100 * G, Pct(80)) }, {}, "exactly the budget")
    H.same({ Line(100 * G, 100 * G, Pct(80)) }, Scope(100, "80%"), "exactly the gold")
    H.same({ Line(100 * G + 1, 100 * G, Pct(80)) }, { "short" }, "more than the gold: the red line alone")
    H.same({ Line(100 * G + 1, 100 * G, Pct(100)) }, { "short" }, "also with all of it planned")
    H.same({ Line(802000, 100 * G, Pct(80)) }, Scope(81, "80%"), "80.2% is 81%")
    H.same({ Line(88 * G, 100 * G, Pct(80)) }, Scope(88, "80%"), "88% stays 88%")
    H.same({ Line(16000000001, 20000000000, Pct(80)) }, Scope(81, "80%"), "1c over it is never the planned %")
    H.same({ Line(5 * G, 0, Pct(80)) }, { "short" }, "no gold at all")
    -- by hand, and both boxes: the one the budget comes from
    local function Hand(amount, pct, logic)
        return { tableInvestManual = true, tableInvestAmount = amount, tableInvestPctOn = pct ~= nil, tableInvestPct = pct, tableInvestLogic = logic }
    end
    H.same({ Line(150 * G, 200 * G, Hand(100 * G)) }, Scope(75, "100g"), "100g by hand")
    H.same({ Line(150 * G, 200 * G, Hand(1005000)) }, Scope(75, "100g 50s"), "100g 50s by hand")
    H.same({ Line(150 * G, 200 * G, Hand(100 * G, 60, "both")) }, Scope(75, "100g"), "both, the smaller: the amount")
    H.same({ Line(150 * G, 200 * G, Hand(100 * G, 40, "both")) }, Scope(75, "40%"), "both, the smaller: the %")
    H.same({ Line(150 * G, 200 * G, Hand(100 * G, 40, "either")) }, Scope(75, "100g"), "one of them, the larger: the amount")
    H.same({ Line(150 * G, 200 * G, Hand(100 * G, 60, "either")) }, Scope(75, "60%"), "one of them, the larger: the %")
    -- a budget over your gold (FRV-250)
    H.same({ Line(140 * G, 100 * G, Pct(150, true)) }, {}, "150% planned, within it")
    H.same({ Line(160 * G, 100 * G, Pct(150, true)) }, { "short" }, "over it")
    -- a plan of an older version
    H.same({ FM.PlanEndLine({ picks = {}, pickNeed = 90 * G, pickBudget = 80 * G }) }, {}, "its gold is not known: no line")
    H.same({ FM.PlanEndLine({ picks = {}, pickNeed = 90 * G, pickBudget = 80 * G, pickGold = 100 * G }) },
        { "scope", "Over the budget's scope: Using 90% of your gold" }, "nor how its budget was set")
    H.same({ FM.PlanEndLine({ picks = {} }) }, {}, "neither")
    H.same({ FM.PlanEndLine(nil) }, {}, "no plan")
end)

H.test("picks: the line at the end of a plan over its budget counts the gold of all characters while that filter is on (FRV-1245)", function()
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/Characters.lua",
        "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE })
    FM.InitializeSavedData()
    env.GetMoney = function() return 10000 end
    local r = FM.R()
    r.chars.Alt = "HUNTER"
    r.goldLast = { Alt = { t = env.clock - 7200, copper = 90000 } }
    FM.GetSettings().tableInvestPct = 80
    local function Line(all)
        FM.FilterSet("picks").allGold = all
        local funds, gold = FM.PlanFunds(env.clock)
        return gold, FM.PlanEndLine({ picks = {}, pickNeed = 85000, pickGold = gold, pickBudget = funds.budget, pickFunds = funds })
    end
    H.same({ Line(true) }, { 100000, "scope", "Over the budget's scope: Using 85% of your gold (80% planned)" }, "8g 50s of 1g + 9g")
    H.same({ Line(false) }, { 10000, "short" }, "of this character's 1g")
end)

H.test("picks row: a dynamic count reads \"N picks (why)\" for each reason, never \"n of Y\" (FRV-268)", function()
    local FM = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
        "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE })
    FM.InitializeSavedData()
    FM.ScanCover = function() return 12, 720, 120 end -- scans over 12 hours: enough for sales rates (FRV-417)
    local function Plain(text)
        return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    local function Line(n, why, slots, short)
        FM.trade = { picks = {}, pickGold = 77300, pickPlan = n, pickNeed = 14200, pickExpected = 2100, pickBudget = 69570,
            pickFunds = { mode = "pct", pct = 90, budget = 69570, gold = 77300 }, pickDynamic = true, pickCountWhy = why,
            pickSlots = slots or n, pickShort = short }
        local line = Plain(FM.TablePickSummary())
        return line:match(":   (.-)  ·  needs") or line:match(":   (.*)$")
    end
    H.eq(Line(4, "all"), "4 picks (every good candidate is in)", "all")
    H.eq(Line(2, "gold"), "2 picks (they use the budget)", "gold")
    H.eq(Line(1, "gold"), "1 pick (it uses the budget)", "gold, one pick")
    H.eq(Line(9, "small"), "9 picks (one more would add under 5%)", "small")
    H.eq(Line(3, "spread"), "3 picks (spread, not all into one pick)", "spread")
    H.eq(Line(12, "most"), "12 picks (the most a plan has)", "most")
    -- the plan itself found fewer than the count chose: FRV-133's reasons, still "N picks"
    H.eq(Line(2, "earn", 3, "earn"), "2 picks (nothing else earns enough after these)", "earn")
    H.eq(Line(2, "budget", 3, "budget"), "2 picks (the budget ends here)", "budget")
    H.eq(Line(2, "none", 3, "none"), "2 picks (no other candidate)", "none")
    -- Crafting diversity (FRV-364) kept good crafts out: the count's reason, or the plan's own
    H.eq(Line(2, "diversity"), "2 picks (Crafting diversity is full)", "diversity")
    -- each good craft left needs another crafting station than the plan's, or any while the cooldown runs (FRV-952)
    H.eq(Line(2, "station"), "2 picks (the crafts left need a station you cannot place now)", "station")
    H.eq(Line(0, "station", 1, "station"), "no pick fits these parameters now (the crafts left need a station you cannot place now)",
        "no pick, station")
    H.eq(Line(0, "empty"), "no pick fits these parameters now", "no pick")
    -- no pick because Crafting diversity kept every good craft out (FRV-402): the line names the limit
    H.eq(Line(0, "diversity", 3, "diversity"), "no pick fits these parameters now (Crafting diversity is full)", "no pick, diversity")
    -- the count set by hand: as before
    FM.trade = { picks = {}, pickGold = 77300, pickPlan = 2, pickNeed = 14200, pickExpected = 2100, pickBudget = 69570,
        pickFunds = { mode = "pct", pct = 90, budget = 69570, gold = 77300 }, pickSlots = 5, pickShort = "earn" }
    H.eq(Plain(FM.TablePickSummary()):find("2 of 5 picks (nothing else earns enough after these)", 1, true) ~= nil, true,
        "set by hand: n of Y picks")
    FM.trade.pickShort = "diversity"
    H.eq(Plain(FM.TablePickSummary()):find("2 of 5 picks (Crafting diversity is full)", 1, true) ~= nil, true,
        "set by hand, Crafting diversity kept crafts out (FRV-364)")
    FM.trade.pickShort = "earn"
    -- FRV-243: a pick that took the gold of the empty places is counted in the reason
    FM.trade.pickPlan, FM.trade.pickShort, FM.trade.pickWide = 1, "none", { got = { ["500"] = 54612 }, no = {} }
    H.eq(Plain(FM.TablePickSummary()):find("1 of 5 picks (no other candidate; 1 with the empty places' gold)", 1, true) ~= nil,
        true, "the empty places' gold: " .. Plain(FM.TablePickSummary()))
    -- FRV-751: one that took the gold left once every place was filled is counted apart, and named with the gold it got
    local wide = { got = { ["500"] = 54612, ["501"] = 33300 }, no = {}, more = { ["501"] = 1500000 } }
    FM.trade.pickWide, FM.trade.pickDynamic, FM.trade.pickCountWhy, FM.trade.pickPlan = wide, true, "small", 4
    H.eq(Plain(FM.TablePickSummary()):find("4 picks (one more would add under 5%; 1 with the empty places' gold; 1 more with the gold left)",
        1, true) ~= nil, true, "both: " .. Plain(FM.TablePickSummary()))
    FM.GetName = function(key) return key == "501" and "Glimmering Mithril" or "Champion" end
    H.eq(Plain(FM.PICKS_COUNT_UI.WideText(wide, "501", 33300)),
        "Glimmering Mithril got 150g 00s of the gold the other picks leave: one pick's share (3g 33s) did not pay for it.", "the tooltip's line")
    H.eq(Plain(FM.PICKS_COUNT_UI.WideText(wide, "500", 54612)),
        "Champion took the gold of the empty places: one pick's share (5g 46s) did not pay for it.", "FRV-243's as before")
end)

-- FRV-282: a plan made again that dropped picks of the plan before says so on the line, and why in one line of its
-- tooltip (FM.PICKS_COUNT_UI.Left)
H.test("picks row: picks the plan before had and this one dropped are named, never a silent wipe (FRV-282)", function()
    local FM = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
        "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE })
    FM.InitializeSavedData()
    FM.ScanCover = function() return 12, 720, 120 end -- scans over 12 hours: enough for sales rates (FRV-417)
    FM.GetName = function(key) return ({ ["211855"] = "Scroll: Sthenic Lunate", ["5002"] = "Glowing Green Talisman" })[key] end
    local function Plain(text)
        return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    local GONE = "its cheap listings are gone: the AH search at 10:19 shows none that earn the margin"
    FM.trade = { picks = {}, pickGold = 412092, pickPlan = 2, pickNeed = 13907, pickExpected = 2407, pickBudget = 412092,
        pickFunds = { mode = "pct", pct = 100, budget = 412092, gold = 412092 }, pickDynamic = true, pickCountWhy = "all",
        pickSlots = 2, pickLeft = { { key = "211855", why = GONE } } }
    H.eq(Plain(FM.TablePickSummary()):find("expected +24s 07c  ·  1 left the plan", 1, true) ~= nil, true,
        "the line: " .. Plain(FM.TablePickSummary()))
    H.same({ FM.PICKS_COUNT_UI.Left(FM.trade) }, { 1, "1 pick left the plan: Scroll: Sthenic Lunate, " .. GONE }, "why, in one line")
    -- two with the same reason, then two with their own
    FM.trade.pickLeft[2] = { key = "5002", why = GONE }
    H.same({ FM.PICKS_COUNT_UI.Left(FM.trade) }, { 2, "2 picks left the plan: " .. GONE }, "one reason for both")
    FM.trade.pickLeft[2].why = "you list it yourself"
    H.same({ FM.PICKS_COUNT_UI.Left(FM.trade) }, { 2, "2 picks left the plan: each for its own reason" }, "their own")
    -- an empty plan says it too
    FM.trade.pickPlan = 0
    H.eq(Plain(FM.TablePickSummary()):find("no pick fits these parameters now  ·  2 left the plan", 1, true) ~= nil, true,
        "the empty plan's line: " .. Plain(FM.TablePickSummary()))
    FM.trade.pickLeft = nil
    H.eq(Plain(FM.TablePickSummary()):find("left the plan", 1, true), nil, "none left: nothing said")
end)

-- FRV-417, FRV-402: a plan without any pick names on its line and in the line's tooltip the first reason that applies:
-- no recipes read, too few scans for sales rates, the budget, Crafting diversity; else only the general line
H.test("picks row: a plan without picks names its reason on the line and in its tooltip (FRV-417, FRV-402)", function()
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua",
        "trade/sources/", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE })
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 100000 * 60
    local function Plain(text)
        return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    local function Line()
        return Plain(FM.TablePickSummary()):match(":   (.*)$")
    end
    -- the deep scans saved, minutes before now
    local function Scans(...)
        local r, now = FM.R(), 100000
        r.scans = {}
        for _, ago in ipairs({ ... }) do r.scans[#r.scans + 1] = "r" .. FM.Enc(now - ago) .. ",fm,1,1" end
    end
    FM.trade = { picks = {}, pickPlan = 0, pickGold = 50, pickBudget = 45, pickShort = "budget", pickDynamic = true,
        pickCountWhy = "budget", pickSlots = 1, pickFunds = { mode = "pct", pct = 90, budget = 45, gold = 50 } }
    Scans(0)
    -- no recipe read on this character: what Craft says
    H.eq(FM.RecipesMissing(), "artisan", "no ForeverArtisan data")
    H.eq(Line(), "no pick fits these parameters now (no recipes read)", "the line")
    local empty = FM.PICKS_COUNT_UI.Empty(FM.trade)
    H.same({ empty.code, empty.head, empty.tip }, { "recipes", "No pick: no recipes read", FM.RECIPES_MISSING_TEXT.artisan },
        "the tooltip: Craft's words")
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 100, recipes = { ["Recipe 700"] = {} } } } }
    -- one scan: too few for sales rates, how many over what time
    H.eq(Line(), "no pick fits these parameters now (too few scans yet)", "the line, one scan")
    empty = FM.PICKS_COUNT_UI.Empty(FM.trade)
    H.eq(empty.head, "No pick: too few scans yet", "the tooltip's head")
    H.eq(empty.tip, "Picks are planned from sales rates. An item's sales rate needs scans over about 2 hours of the last 3 days, each at most 8 hours after the one before. Yours: 1 scan so far.",
        "the tooltip, one scan")
    Scans(40, 0)
    H.eq(FM.PICKS_COUNT_UI.Empty(FM.trade).tip:match("Yours: (.*)$"), "2 scans over 40 minutes.", "two scans 40 minutes apart")
    -- scans over 2 hours, 50 copper: the budget
    Scans(120, 60, 0)
    H.eq(Line(), "no pick fits these parameters now (the budget is too small)", "the line, the budget")
    empty = FM.PICKS_COUNT_UI.Empty(FM.trade)
    H.same({ empty.code, empty.head }, { "budget", "No pick: the budget is too small" }, "the tooltip names the budget")
    -- Crafting diversity kept every good craft out (FRV-402): its line and its tooltip
    FM.trade.pickShort, FM.trade.pickCountWhy = "diversity", "diversity"
    H.eq(Line(), "no pick fits these parameters now (Crafting diversity is full)", "the line, Crafting diversity")
    empty = FM.PICKS_COUNT_UI.Empty(FM.trade)
    H.eq(empty.head, "No pick: Crafting diversity is full", "the tooltip's head")
    H.eq(empty.tip:find("^Crafting diversity %(Picks filters%) allows only so many") ~= nil, true, "the limit explained: " .. empty.tip)
    -- every craft needs a station while the cooldown runs (FRV-952)
    FM.trade.pickShort, FM.trade.pickCountWhy = "station", "station"
    empty = FM.PICKS_COUNT_UI.Empty(FM.trade)
    H.same({ empty.code, empty.head }, { "station", "No pick: the crafts left need a station you cannot place now" }, "the station")
    H.eq(empty.tip:find("share a cooldown of 1 hour", 1, true) ~= nil, true, "the cooldown explained: " .. empty.tip)
    -- no reason to name: the general line, nothing in the tooltip
    FM.trade.pickShort, FM.trade.pickCountWhy = "none", "none"
    H.eq(Line(), "no pick fits these parameters now", "the line, no reason")
    H.eq(FM.PICKS_COUNT_UI.Empty(FM.trade).tip, nil, "the tooltip: no reason block")
    -- a plan with picks: as before
    FM.trade.pickPlan, FM.trade.pickNeed, FM.trade.pickExpected, FM.trade.pickCountWhy = 2, 14200, 2100, "all"
    H.eq(Line():find("^2 picks %(every good candidate is in%)") ~= nil, true, "a plan with picks: " .. Line())
end)

-- FRV-447: Picks plans the crafts of every character and flips, which need no recipes. "No recipes read" is its reason
-- only while no character's recipes are read (the pass has no craft) and Exclude crafting is off
H.test("picks row: an empty plan names missing recipes only when no character has any and crafting is on (FRV-447)", function()
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua",
        "trade/sources/", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE })
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 100000 * 60
    -- one scan: too few for sales rates
    FM.R().scans = { "r" .. FM.Enc(100000) .. ",fm,1,1" }
    -- this character has a profession of the seven and no recipe read (ForeverArtisan's entry from the login)
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 0, recipes = {} } } }
    H.eq(FM.RecipesMissing() ~= nil, true, "no recipe read on this character")
    -- a bank alt whose other characters' recipes are read: the pass holds their learned crafts, the reason is the scans
    FM.trade = { picks = {}, pickPlan = 0, crafts = { { key = "700", learned = true } } }
    local empty = FM.PICKS_COUNT_UI.Empty(FM.trade)
    H.eq(empty.code, "scans", "another character's recipes: too few scans, not missing recipes")
    -- scans over 2 hours and a budget too small: the budget
    FM.R().scans = { "r" .. FM.Enc(100000 - 120) .. ",fm,1,1", "r" .. FM.Enc(100000 - 60) .. ",fm,1,1",
        "r" .. FM.Enc(100000) .. ",fm,1,1" }
    FM.trade.pickShort = "budget"
    H.eq(FM.PICKS_COUNT_UI.Empty(FM.trade).code, "budget", "another character's recipes: the budget")
    -- no character's recipes read and Exclude crafting off: what Craft says
    FM.trade.crafts = {}
    empty = FM.PICKS_COUNT_UI.Empty(FM.trade)
    H.same({ empty.code, empty.tip }, { "recipes", FM.RECIPES_MISSING_TEXT[FM.RecipesMissing()] }, "no recipes anywhere: Craft's words")
    FM.trade.crafts = nil
    H.eq(FM.PICKS_COUNT_UI.Empty(FM.trade).code, "recipes", "a pass without crafts at all: the same")
    -- Exclude crafting checked: recipes are no input of the plan, never named
    FM.TableFilters("picks").noCraft = true
    H.eq(FM.PICKS_COUNT_UI.Empty(FM.trade).code, "budget", "Exclude crafting: the budget, not missing recipes")
    FM.R().scans = { "r" .. FM.Enc(100000) .. ",fm,1,1" }
    H.eq(FM.PICKS_COUNT_UI.Empty(FM.trade).code, "scans", "Exclude crafting: too few scans, not missing recipes")
end)

-- FRV-461: trade.crafts also holds the recipes that can be learned now (a trainer's, a vendor's or the AH's pattern), so a
-- character that never opened its profession window has rows too. Only a learned one keeps "no recipes read" away
H.test("picks row: a pass with only recipes to learn still names missing recipes, as Craft does (FRV-461)", function()
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua",
        "trade/sources/", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE })
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 100000 * 60
    -- scans over 2 hours and a budget too small: no other reason comes first
    FM.R().scans = { "r" .. FM.Enc(100000 - 120) .. ",fm,1,1", "r" .. FM.Enc(100000 - 60) .. ",fm,1,1",
        "r" .. FM.Enc(100000) .. ",fm,1,1" }
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 0, recipes = {} } } }
    H.eq(FM.RecipesMissing() ~= nil, true, "no recipe read on this character")
    -- two patterns to learn, none learned
    FM.trade = { picks = {}, pickPlan = 0, pickShort = "budget",
        crafts = { { key = "700", learned = false }, { key = "701", learned = false } } }
    local empty = FM.PICKS_COUNT_UI.Empty(FM.trade)
    H.same({ empty.code, empty.short, empty.tip }, { "recipes", "no recipes read", FM.RECIPES_MISSING_TEXT[FM.RecipesMissing()] },
        "only recipes to learn: Craft's words")
    -- one learned recipe among them: recipes are read, the budget is the reason
    FM.trade.crafts[2].learned = true
    H.eq(FM.PICKS_COUNT_UI.Empty(FM.trade).code, "budget", "a learned recipe: the budget")
end)

H.test("picks row: Let the plan choose the number of picks is on by default, per character, and a key of the plan's (FRV-268)", function()
    local FM = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/calc/", "trade/Crafters.lua" })
    FM.InitializeSavedData()
    H.eq(FM.DEFAULTS.tablePicksDynamic, true, "on by default")
    H.eq(FM.PicksDynamic(), true, "a character that never saw it: dynamic")
    H.eq(FM.CHAR_SETTINGS.tablePicksDynamic, true, "saved per character")
    FM.GetSettings().tablePicksDynamic = false
    H.eq(FM.PicksDynamic(), false, "off")
    local fields = {}
    for _, field in ipairs(FM.PICK_FIELDS) do fields[field] = true end
    H.same({ fields.pickDynamic, fields.pickCountWhy, fields.pickSlots }, { true, true, true }, "a held plan keeps its count and why")
end)

H.test("picks row: a budget set by hand takes up to 9999g 99s 99c", function()
    local FM = H.LoadAddon(ADDON, { "core/Core.lua" })
    local range = FM.SETTING_RANGE.tableInvestAmount
    H.same(range, { 0, 9999 * G + 9999 }, "0 to 9999g 99s 99c: what a gold box of 4 digits holds")
    H.eq(FM.SettingClamp("tableInvestAmount", 123456 * G), 9999 * G + 9999, "a larger amount is clamped to it")
    H.eq(FM.SettingClamp("tableInvestAmount", 250 * G), 250 * G, "an amount within it stays")
end)

-- FRV-250: without "Allow picks budget over current gold" the Invest % goes up to 100 (999 with it) and an amount set by
-- hand up to your gold; a value typed above the most snaps to it and shows in orange until the next change of its box
-- (an amount also while it is above your gold now), and its tooltip then names the setting
H.test("picks row: a % or an amount snapped to the most shows in orange until the next change", function()
    local FM = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
        "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE })
    FM.InitializeSavedData()
    FM.PicksGold = function() return 10 * G, {} end -- your gold: 10g
    local s = FM.GetSettings()
    H.same({ FM.PicksPctMax(), FM.PicksPctMax({ tablePicksOverGold = true }) }, { 100, 999 }, "the most: 100%, 999% with the setting")
    local invest = { snaps = true, pctKey = "tableInvestPct", amountKey = "tableInvestAmount" }
    local profit = { pctKey = "tableProfitPct", amountKey = "tableProfitAmount" }
    local ORANGE = { 1, 0.6, 0.2 }
    -- 150 typed: saved as 100, snapped
    s.tableInvestPct, invest.pctSnapped = 100, 100
    H.eq(FM.TableBudgetSnapped(invest, "pct"), true, "150 typed: 100 in orange")
    H.same({ FM.TableBudgetColor(invest, "pct") }, ORANGE, "the orange of the AddOns' warnings")
    H.eq(FM.TABLE_SNAP_LINE, "At most 100% of your gold: tick 'Allow a budget over your gold' on the settings' Picks tab (/ffm options) for more.",
        "the tooltip's line")
    -- the next change: 95 typed, nothing snapped
    s.tableInvestPct, invest.pctSnapped = 95, nil
    H.eq(FM.TableBudgetSnapped(invest, "pct"), false, "95 stays 95, white")
    H.same({ FM.TableBudgetColor(invest, "pct") }, { 1, 1, 1 }, "white")
    -- the setting turned on: 100 is no longer the most
    s.tableInvestPct, invest.pctSnapped, s.tablePicksOverGold = 100, 100, true
    H.eq(FM.TableBudgetSnapped(invest, "pct"), false, "with the setting 100 is no snapped value")
    s.tablePicksOverGold = false
    -- an amount typed above your gold: your 10g, orange
    s.tableInvestManual, s.tableInvestAmount, invest.amountSnapped = true, 10 * G, 10 * G
    H.eq(FM.TableBudgetGold(), 10 * G, "the most an amount may be: your gold")
    H.eq(FM.TableBudgetSnapped(invest, "amount"), true, "snapped to your 10g: orange")
    invest.amountSnapped = nil
    H.eq(FM.TableBudgetSnapped(invest, "amount"), false, "the next change: white")
    -- an amount above your gold now (your gold fell since): the plan caps it, orange while it counts
    s.tableInvestAmount = 15 * G
    H.eq(FM.TableBudgetSnapped(invest, "amount"), true, "15g with 10g of gold: capped, orange")
    s.tableInvestManual = false
    H.eq(FM.TableBudgetSnapped(invest, "amount"), false, "its box unchecked: it does not count, white")
    s.tablePicksOverGold, s.tableInvestManual = true, true
    H.eq(FM.TableBudgetGold(), nil, "with the setting any amount")
    H.eq(FM.TableBudgetSnapped(invest, "amount"), false, "and nothing capped")
    -- Profit's pair never snaps
    profit.pctSnapped = 999
    H.eq(FM.TableBudgetSnapped(profit, "pct"), false, "Profit: no snap")
end)

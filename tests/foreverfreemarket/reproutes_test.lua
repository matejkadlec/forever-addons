-- ForeverFreeMarket: reputation routes (FRV-509, FRV-510): a recipe behind a standing you lack, bought with turn-ins from
-- the AH (trade/RepRouteData.lua).
-- Rules:
--   * the standing as numbers: C_Reputation.GetFactionDataByID's value between the standing's thresholds, which must
--     be the classic scale (FM.REP_START), else no numbers; a secret field gives none; the logged-in character's is
--     saved per character, read again after UPDATE_FACTION, and another character's route counts from its save
--   * missing reputation = the start of the standing asked - the value now ("Friendly 1,900 / 6,000": 4,100 to Honored)
--   * a turn-in gives its reputation raised by the Legacy perk Diplomat (2% per rank), rounded down
--   * the route walks from the value now: at each point the row known to count there that is cheapest per point at
--     its cheapest listing, up to its end or the standing; where none is known to count, the cheapest anyway (not
--     confirmed) up to where one starts; a one-time first turn-in not done yet is the first one
--   * the units less what the character holds are bought up the others' listings; the rest beyond what is listed at the
--     dearest listing seen (short)
--   * Learn: Cost is the route plus the recipe at the standing reached (a vendor's 10% from Honored), Pays back the
--     crafts until both are back with the days that takes ("(6 d)"), Where to get the requirement in orange with what is
--     still to buy; row.learnCost (Picks, Craft) stays the recipe's own price; no route = today's row
--   * the tooltip's Reputation route: the steps, the standing, the turn-ins, the costs, Also unlocks with the days of
--     all of them together, an orange short line, a red level line, a grey line while not confirmed on Forever
-- Whether the client answers like the stubs is the in-game test's job (docs/forever-api-notes.md, Professions).

local H = require("harness")

local SOURCE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "trade/sources/", "trade/RepRouteData.lua" }
local TABLE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/sources/",
    "trade/RepRouteData.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/",
    H.MARKET_TABLE, "ui/RowTips.lua" }

local START = { -42000, -6000, -3000, 0, 3000, 9000, 21000, 42000 }
local FRIENDLY, HONORED, REVERED = 5, 6, 7
local TIMBERMAW = { faction = "Timbermaw Hold", standing = HONORED }
local POUCH = "273050"
local PATTERN = "15754" -- Pattern: Might of the Timbermaw, Meilosh's
local SECRET = {}       -- a secret value of the stubs
local NOW_MINUTES = 400000

local function Plain(text) return text and (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

local function StandingOf(value)
    local standing = 1
    for s = 1, 8 do
        if value >= START[s] then standing = s end
    end
    return standing
end

-- The client's factions: values[factionID] = the value (nil: not met), with opts.low / opts.secret per faction
local NAMES = { [576] = "Timbermaw Hold", [609] = "Cenarion Circle", [59] = "Thorium Brotherhood" }
local ORDER = { 576, 609, 59 }
local function Stub(env, values, opts)
    opts = opts or {}
    env.values = values
    env.issecretvalue = function(v) return v == SECRET end
    local function Data(id)
        local value = env.values[id]
        if not value then return nil end
        local s = StandingOf(value)
        return { factionID = id, name = (opts.names and opts.names[id]) or NAMES[id], reaction = s,
            currentStanding = (opts.secret and opts.secret[id]) and SECRET or value,
            currentReactionThreshold = (opts.low and opts.low[id]) or START[s], nextReactionThreshold = START[s + 1] or 42999,
            isHeader = false, isCollapsed = false, isHeaderWithRep = false }
    end
    local function List()
        local list = {}
        for _, id in ipairs(ORDER) do
            if env.values[id] then list[#list + 1] = id end
        end
        return list
    end
    env.C_Reputation = {
        GetNumFactions = function() return #List() end,
        GetFactionDataByIndex = function(i) local id = List()[i]; return id and Data(id) end,
        GetFactionDataByID = function(id) return Data(id) end,
    }
end

-- Prices of a pass: ladders[key] = { { unit, qty }, ... } of others' auctions, cheapest first
local function View(ladders)
    return { Get = function(key)
        local ladder = ladders[key]
        if not ladder then return nil end
        local qty = 0
        for _, level in ipairs(ladder) do qty = qty + level[2] end
        return { ladder = ladder, qty = qty, own = 0 }
    end }
end

local POUCHES = { [POUCH] = { { 4430, 100 }, { 6499, 1000 } } }

local function LoadSources(values, opts)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    FM.InitializeSavedData()
    Stub(env, values, opts)
    FM.Owned = function() return 0 end
    FM.InMail = function() return 0 end
    FM.LegacyRankNow = function() return 0 end
    FM.LegacyRankAt = function() return nil end
    return FM, env
end

---------------------------------------------------------------- the standing as numbers (FRV-509)

H.test("rep routes: Friendly 1,900 / 6,000 is 4,100 short of Honored, saved for the character", function()
    local FM = LoadSources({ [576] = 4900, [59] = -3500 })
    local now = FM.RepProgress(576)
    H.same({ now.standing, now.value, now.saved }, { FRIENDLY, 4900, nil }, "Friendly, 4,900")
    H.eq(FM.RepMissing(now, HONORED), 4100, "4,100 to Honored")
    H.eq(FM.RepMissing(now, FRIENDLY), 0, "Friendly reached")
    H.eq(FM.R().standings.Tester[576], 4900, "saved for the character")
    local hostile = FM.RepProgress(59)
    H.same({ hostile.standing, FM.RepMissing(hostile, FRIENDLY) }, { 2, 6500 }, "Hostile -3,500: 6,500 to Friendly")
    H.eq(FM.RepProgress(609), nil, "a faction never met: no numbers")
end)

H.test("rep routes: thresholds of another scale or a secret value give no numbers, never an error", function()
    local FM = LoadSources({ [576] = 4900 }, { low = { [576] = 2900 } })
    H.eq(FM.RepProgress(576), nil, "Friendly starting at 2,900: not the classic scale")
    H.eq(FM.RepRoute(TIMBERMAW, nil, View(POUCHES)), nil, "and no route")
    local secret = LoadSources({ [576] = 4900 }, { secret = { [576] = true } })
    H.eq(secret.RepProgress(576), nil, "a secret value: no numbers")
    H.eq(secret.R().standings, nil, "nothing saved")
end)

H.test("rep routes: UPDATE_FACTION reads the numbers again and saves them", function()
    local FM, env = LoadSources({ [576] = 4900 })
    H.eq(FM.RepProgress(576).value, 4900, "the first read")
    env.values[576] = 5100
    H.eq(FM.RepProgress(576).value, 4900, "kept for the session")
    env.FireEvent("UPDATE_FACTION")
    env.FlushTimers()
    H.eq(FM.R().standings.Tester[576], 5100, "saved again after the event")
    H.eq(FM.RepProgress(576).value, 5100, "and read again")
end)

H.test("rep routes: Diplomat raises each turn-in by 2% per rank, rounded down", function()
    local FM = LoadSources({ [576] = 4900 })
    H.eq(FM.RepGain(100), 100, "no rank")
    FM.LegacyRankNow = function(perk) return perk == "diplomat" and 3 or 0 end
    H.eq(FM.RepGain(100), 106, "3/5")
    H.eq(FM.RepGain(25), 26, "25 x 1.06 = 26.5: 26")
    FM.LegacyRankAt = function(char, perk) return char == "Alt" and perk == "diplomat" and 5 or nil end
    H.eq(FM.RepGain(100, "Alt"), 110, "another character: its saved rank")
    H.eq(FM.RepGain(100, "Nobody"), 100, "one never read: none")
end)

H.test("rep routes: the faction by the client's name or its English one", function()
    local FM = LoadSources({ [576] = 4900 }, { names = { [576] = "Holzschlundfeste" } })
    H.eq(FM.RepFactionID("Holzschlundfeste"), 576, "the client's name")
    H.eq(FM.RepFactionID("Timbermaw Hold"), 576, "the English one")
    H.eq(FM.RepFactionID("Argent Dawn"), nil, "a faction without turn-ins")
end)

---------------------------------------------------------------- the route (FRV-509)

H.test("rep routes: Timbermaw from Friendly 1,900: 41 turn-ins, 205 pouches bought up the listings", function()
    local FM = LoadSources({ [576] = 4900 })
    local route = FM.RepRoute(TIMBERMAW, nil, View(POUCHES))
    H.same({ route.faction, route.factionName, route.standing, route.missing, route.reached },
        { 576, "Timbermaw Hold", HONORED, 4100, 9000 }, "the standing")
    H.same({ #route.steps, route.turnIns, route.buy, route.confirmed, route.level }, { 1, 41, 205, true, 55 }, "one step")
    local s = route.steps[1]
    H.same({ s.item, s.per, s.gain, s.units, s.held, s.buy }, { POUCH, 5, 100, 205, 0, 205 }, "its units")
    H.same({ s.cost, s.top, s.short, s.listed, s.cheapest }, { 100 * 4430 + 105 * 6499, 6499, 0, 1100, 205 * 4430 },
        "100 at 44s 30c, 105 at 64s 99c")
    H.eq(route.cost, s.cost, "the route's cost")
    H.eq(FM.RepRoute({ faction = "Timbermaw Hold", standing = FRIENDLY }, nil, View(POUCHES)), nil, "met: no route")
    H.eq(FM.RepRoute(TIMBERMAW, nil, View({})), nil, "no pouch on the AH: no route")
    H.eq(FM.RepRoute({ faction = "Argent Dawn", standing = HONORED }, nil, View(POUCHES)), nil, "no turn-ins: no route")
end)

H.test("rep routes: Diplomat, the first turn-in, what you hold and a short ladder change the count and the cost", function()
    local FM, env = LoadSources({ [576] = 4900 })
    FM.LegacyRankNow = function(perk) return perk == "diplomat" and 5 or 0 end
    local route = FM.RepRoute(TIMBERMAW, nil, View(POUCHES))
    H.same({ route.steps[1].gain, route.turnIns, route.buy }, { 110, 38, 190 }, "Diplomat 5/5: 110 each, 38 turn-ins")
    FM.LegacyRankNow = function() return 0 end
    -- the first quest's +150, not done yet, from Friendly 1,950: 1 + 39 turn-ins instead of 41
    env.values[576] = 4950
    env.FireEvent("UPDATE_FACTION")
    env.C_QuestLog = { IsQuestFlaggedCompleted = function(quest) return quest ~= 97327 end }
    route = FM.RepRoute(TIMBERMAW, nil, View(POUCHES))
    H.same({ route.turnIns, route.steps[1].first, route.buy }, { 40, true, 200 }, "the first turn-in counts")
    env.C_QuestLog = { IsQuestFlaggedCompleted = function() return true end }
    route = FM.RepRoute(TIMBERMAW, nil, View(POUCHES))
    H.same({ route.turnIns, route.steps[1].first }, { 41, false }, "done before: 41")
    env.C_QuestLog = nil
    env.values[576] = 4900
    env.FireEvent("UPDATE_FACTION")
    -- 80 in your bags and bank, 20 in the mail
    FM.Owned = function(key) return key == POUCH and 80 or 0 end
    FM.InMail = function(key) return key == POUCH and 20 or 0 end
    route = FM.RepRoute(TIMBERMAW, nil, View(POUCHES))
    local s = route.steps[1]
    H.same({ s.held, s.buy, s.cost, s.top }, { 100, 105, 100 * 4430 + 5 * 6499, 6499 }, "you hold 100: 105 to buy")
    FM.Owned = function() return 0 end
    FM.InMail = function() return 0 end
    -- only 100 listed: the 105 beyond them counted at 44s 30c
    s = FM.RepRoute(TIMBERMAW, nil, View({ [POUCH] = { { 4430, 100 } } })).steps[1]
    H.same({ s.buy, s.short, s.listed, s.top, s.cost }, { 205, 105, 100, 4430, 205 * 4430 }, "short 105")
end)

H.test("rep routes: Thorium from Friendly to Revered: Dark Iron Residue to Honored, then Blood of the Mountain", function()
    local FM = LoadSources({ [59] = 3000 })
    local view = View({ ["18945"] = { { 100, 5000 } }, ["11370"] = { { 500, 5000 } }, ["11382"] = { { 10000, 100 } } })
    local route = FM.RepRoute({ faction = "Thorium Brotherhood", standing = REVERED }, nil, view)
    H.eq(#route.steps, 2, "two steps")
    local a, b = route.steps[1], route.steps[2]
    H.same({ a.item, a.from, a.to, a.turnIns, a.units, a.cost }, { "18945", 3000, 9000, 240, 960, 96000 },
        "Residue: 6,000 at 25 a turn-in, 1c per point less than Blood's")
    H.same({ b.item, b.from, b.to, b.turnIns, b.units, b.cost }, { "11382", 9000, 21000, 60, 60, 600000 },
        "Blood of the Mountain, cheaper per point than Dark Iron Ore")
    H.same({ route.cost, route.turnIns, route.confirmed, route.level }, { 696000, 300, false, 60 },
        "vanilla's numbers: not confirmed; the highest level")
end)

H.test("rep routes: below where a turn-in is known to count it is taken anyway, the route not confirmed", function()
    local FM = LoadSources({ [576] = -3500 })
    local route = FM.RepRoute({ faction = "Timbermaw Hold", standing = FRIENDLY }, nil, View(POUCHES))
    H.same({ route.missing, route.turnIns, route.steps[1].inRange, route.confirmed }, { 6500, 65, false, false },
        "Hostile to Friendly: 65 turn-ins, not confirmed")
    route = FM.RepRoute(TIMBERMAW, nil, View(POUCHES))
    H.same({ #route.steps, route.turnIns, route.confirmed }, { 1, 125, false }, "to Honored: 84 to 4,900, then 41, one step")
end)

H.test("rep routes: another character's route from its saved standing, rank and holdings", function()
    local FM = LoadSources({ [576] = 9500 })
    FM.R().standings = { Alt = { [576] = 4900 } }
    FM.LegacyRankAt = function(char, perk) return char == "Alt" and perk == "diplomat" and 5 or nil end
    FM.OtherCharsStock = function(key) return key == POUCH and { { char = "Alt", all = 50 } } or {} end
    local now = FM.RepProgress(576, "Alt")
    H.same({ now.standing, now.value, now.saved }, { FRIENDLY, 4900, true }, "its saved reading")
    local route = FM.RepRoute(TIMBERMAW, "Alt", View(POUCHES))
    H.same({ route.char, route.turnIns, route.steps[1].held, route.buy }, { "Alt", 38, 50, 140 }, "its own numbers")
    H.eq(FM.RepRoute(TIMBERMAW, nil, View(POUCHES)), nil, "the logged-in character is Honored: none")
    H.eq(FM.RepRoute(TIMBERMAW, "Nobody", View(POUCHES)), nil, "nothing saved: none")
end)

H.test("rep routes: a vendor's price at another standing, 10% off from Honored", function()
    local FM = LoadSources({})
    local seenFriendly = { kind = "vendor", price = 22000, repPct = 100 }
    H.eq(FM.RoutePriceAt(seenFriendly, HONORED), 19800, "seen at Friendly, Honored: 10% off")
    H.eq(FM.RoutePriceAt(seenFriendly, FRIENDLY), 22000, "still Friendly: the same")
    H.eq(FM.RoutePriceAt({ kind = "vendor", price = 19800, repPct = 90 }, HONORED), 19800, "seen at Honored: the same")
    H.eq(FM.RoutePriceAt({ kind = "trainer", price = 500 }, HONORED), 500, "a trainer: never")
    H.eq(FM.RoutePriceAt({ kind = "vendor", unvisited = true }, HONORED), nil, "no price: none")
end)

---------------------------------------------------------------- Learn (FRV-510)

local function Meilosh(price, repPct)
    return { kind = "vendor", req = 0, price = price or 22000, repPct = repPct or 100, where = "Meilosh, Felwood",
        pattern = PATTERN, repReq = TIMBERMAW }
end

local function LoadTable(values)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", TABLE_FILES)
    FM.InitializeSavedData()
    Stub(env, values)
    FM.Owned = function() return 0 end
    FM.InMail = function() return 0 end
    FM.LegacyRankNow = function() return 0 end
    FM.LegacyRankAt = function() return nil end
    -- 2 buyers a day of every made item (FM.Buyers has its own tests)
    env.buyers = 2
    FM.Buyers = function() return { perDay = env.buyers } end
    local r = FM.R()
    r.names[POUCH], r.names[PATTERN] = "Blackmaw Pouch", "Pattern: Might of the Timbermaw"
    return FM, env
end

local function Row(key, routes, profit)
    local craft = { learned = false, prof = "lw", makes = 1, recipe = "Recipe " .. key, learn = routes, learnAll = routes }
    return { key = key, craft = craft, learned = false, route = routes[1], learnCost = routes[1].price,
        profit = profit or 300000, payback = routes[1].price / (profit or 300000) }
end

local function Recorder()
    local t = { lines = {} }
    function t:AddLine(text) self.lines[#self.lines + 1] = Plain(text) end
    return t
end

H.test("rep routes: Learn counts the route in Cost and Pays back, names it in orange; learnCost stays", function()
    local FM = LoadTable({ [576] = 4900 })
    local row = Row("811", { Meilosh() })
    FM.LearnRoute(row, View(POUCHES), NOW_MINUTES)
    local route = 100 * 4430 + 105 * 6499
    H.same({ row.routeCost, row.routeRecipe, row.learnCost }, { route, 19800, 22000 },
        "the route, the recipe at Honored (10% off), the recipe's own price for Picks and Craft")
    H.eq(math.ceil(row.payback), 4, "(route + recipe) / 30g: 4 crafts")
    H.eq(row.paybackDays, 4 / (0.375 * 2), "4 crafts at 3 of every 8 of 2 buyers a day")
    local cost = FM.TableUI.LEARN_COLUMNS[4]
    H.eq(cost.title, "Cost", "the Cost column")
    H.eq(Plain(cost.text(row)), Plain(FM.MoneyShort(route + 19800)), "the route and the recipe")
    H.eq(Plain(FM.TablePaybackCell(row)), "4 crafts (6 d)", "the crafts and the days")
    H.eq(Plain(FM.TableWhereCell(row)), "Meilosh, Felwood, needs Honored with Timbermaw Hold: 205 x Blackmaw Pouch",
        "what is still to buy")
    H.eq(FM.TableWhereCell(row):find("|cFFFF9933needs Honored", 1, true) ~= nil, true, "in orange")
end)

H.test("rep routes: no route keeps today's row; days on every payback, none without buyers", function()
    local FM, env = LoadTable({ [576] = 4900 })
    local row = Row("811", { Meilosh() })
    FM.LearnRoute(row, View({}), NOW_MINUTES)
    H.same({ row.repRoute, row.learnCost }, { nil, 22000 }, "no pouch on the AH: no route")
    H.eq(Plain(FM.TableWhereCell(row)), "Meilosh, Felwood, needs Honored with Timbermaw Hold (you are Friendly)", "red as before")
    H.eq(Plain(FM.TablePaybackCell(row)), "1 craft (2 d)", "the recipe alone, with its days")
    env.buyers = nil
    FM.LearnRoute(row, View({}), NOW_MINUTES)
    H.eq(Plain(FM.TablePaybackCell(row)), "1 craft", "no buyers known: no days")
    local met = LoadTable({ [576] = 9500 })
    local honored = Row("811", { Meilosh() })
    met.LearnRoute(honored, View(POUCHES), NOW_MINUTES)
    H.same({ honored.repRoute, Plain(met.TableWhereCell(honored)) }, { nil, "Meilosh, Felwood" }, "Honored: nothing to buy")
end)

H.test("rep routes: the tooltip's Reputation route", function()
    local FM, env = LoadTable({ [576] = 4900 })
    local row = Row("811", { Meilosh() })
    FM.LearnRoute(row, View(POUCHES), NOW_MINUTES)
    local route = row.repRoute
    local M = function(c) return Plain(FM.MoneyShort(c)) end
    H.eq(Plain(FM.RepRouteStepsText(row, route)), "Buy 205 x Blackmaw Pouch up to " .. M(6499) .. " (" .. M(route.cost)
        .. ") > turn in 5 at a time at Ekkal, Ruins of Eldarath, Azshara (41 turn-ins) > Timbermaw Hold Honored > buy"
        .. " Pattern: Might of the Timbermaw at Meilosh, Felwood (" .. M(19800) .. ") > paid back after 4 crafts (about 6 days)",
        "the steps")
    local tt = Recorder()
    FM.TipRepRoute(tt, row)
    H.eq(tt.lines[2], "Reputation route", "its header")
    H.eq(tt.lines[4], "Timbermaw Hold:  Friendly 1,900 / 6,000, 4,100 to Honored", "the standing")
    H.eq(tt.lines[5], "Turn-ins:  41 x 100 reputation", "the turn-ins")
    H.eq(tt.lines[6], "Route:  " .. M(route.cost) .. " (at the cheapest " .. M(205 * 4430) .. "; 1,100 listed)", "the costs")
    H.eq(tt.lines[7], "Recipe:  " .. M(19800), "the recipe at Honored")
    H.eq(#tt.lines, 7, "confirmed, nothing short, your level unknown: no more lines")
    -- level 50, only 100 listed
    env.UnitLevel = function() return 50 end
    FM.LearnRoute(row, View({ [POUCH] = { { 4430, 100 } } }), NOW_MINUTES)
    tt = Recorder()
    FM.TipRepRoute(tt, row)
    H.eq(tt.lines[#tt.lines - 1], "Only 100 listed now, the rest counted at " .. M(4430), "short")
    H.eq(tt.lines[#tt.lines], "The turn-in needs level 55", "under its level")
end)

H.test("rep routes: Also unlocks lists the other recipes of the faction up to that standing, with their days together", function()
    local FM = LoadTable({ [576] = 4900 })
    local row = Row("811", { Meilosh() })
    local other = Row("812", { Meilosh(10000) }, 100000)
    local revered = Row("813", { { kind = "vendor", req = 0, price = 5000, repPct = 100, where = "Meilosh, Felwood",
        pattern = "15756", repReq = { faction = "Timbermaw Hold", standing = REVERED } } }, 100000)
    local losing = Row("814", { Meilosh(10000) }, -100)
    local view = View(POUCHES)
    for _, r in ipairs({ row, other, revered, losing }) do FM.LearnRoute(r, view, NOW_MINUTES) end
    other.buyersDay = 4
    local also = FM.RouteAlsoUnlocks(row, { row, other, revered, losing })
    H.eq(#also.rows, 1, "one: Revered is beyond the route, the losing one earns nothing")
    H.eq(also.rows[1], other, "the other Honored recipe")
    local gold = row.routeCost + 19800 + 9000
    local perDay = 300000 * 0.375 * 2 + 100000 * 0.375 * 4
    H.eq(also.days, gold / perDay, "the route and both recipes back from both profits a day")
    FM.trade = { learn = { row, other, revered, losing } }
    local tt = Recorder()
    FM.TipRepRoute(tt, row)
    local found
    for _, line in ipairs(tt.lines) do
        if line:find("Also unlocks", 1, true) then found = line end
    end
    H.eq(found, "Also unlocks:  Recipe 812; with it back in about 4 days", "the tooltip line")
    H.eq(FM.RouteAlsoUnlocks(other, { other }), nil, "nothing else: none")
end)

H.test("rep routes: Thorium's numbers are not confirmed: the tooltip says so", function()
    local FM = LoadTable({ [59] = 3000 })
    local route = { kind = "vendor", req = 0, price = 50000, repPct = 100, where = "Lokhtos Darkbargainer, Blackrock Depths",
        pattern = "17051", repReq = { faction = "Thorium Brotherhood", standing = HONORED } }
    local row = Row("815", { route })
    FM.LearnRoute(row, View({ ["18945"] = { { 100, 5000 } } }), NOW_MINUTES)
    local tt = Recorder()
    FM.TipRepRoute(tt, row)
    H.eq(tt.lines[#tt.lines], "Turn-in numbers from before Forever, not confirmed here yet", "the grey last line")
end)

---------------------------------------------------------------- Picks (FRV-510: unchanged)

local PICK_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/sources/",
    "trade/RepRouteData.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/" }

-- Four 6h deep records of an item, each with perInterval units bought
local function Records(perInterval)
    local B = require("fixtures").Base36
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3] = B(10000), B(50)
        f[9] = B(360)
        f[10], f[11] = B(perInterval), B(3)
        f[22] = B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- The plan of one locked recipe (Over reputation level checked), with or without its Learn row's route
local function PlanOf(withRoute)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", PICK_FILES)
    FM.InitializeSavedData()
    Stub(env, { [576] = 4900 })
    FM.GetSettings().tablePicksDynamic = false
    FM.GetSettings().tablePicksFormula = "ppg"
    FM.FilterSet("picks").overRep = true
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 1000000 end
    FM.Owned = function() return 0, 0, 0 end
    FM.InMail = function() return 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.Deposit = function(_, n) return n or 1 end
    FM.LegacyRankNow = function() return 0 end
    FM.R().items["811"] = { d = Records(27) }
    local view = { Get = function(key)
        if key == "900" then return { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } end
        if key == POUCH then return { ladder = POUCHES[POUCH], qty = 1100, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
    local routes = { Meilosh() }
    local row = { key = "811", craft = { makes = 1, prof = "lw", recipe = "Might of the Timbermaw", profName = "Leatherworking",
        learned = false, learn = routes, learnAll = routes }, learned = false, sell = 10000, usual = 10000, cost = 1000,
        profit = 10000 * 0.95 - 1000, qty = 50, own = 0, sold12 = 30, route = routes[1], learnCost = 22000,
        parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
    if withRoute then
        FM.LearnRoute(row, view, NOW_MINUTES)
        H.eq(row.repRoute ~= nil, true, "the row has its route")
    end
    local out = { crafts = { row } }
    FM.ComputePicks(out, { view = view, sources = { profs = { { short = "lw", skill = 300 } } }, now = env.clock,
        nowMinutes = NOW_MINUTES }, function() end)
    env.FlushTimers()
    for _, pick in ipairs(out.picks) do
        if pick.key == "811" then
            local lines = {}
            for _, r in ipairs(pick.reasons) do
                if r[1] == "l" then lines[#lines + 1] = r[2] .. "=" .. Plain(r[3]) end
            end
            return { pick.kind, pick.invest, pick.expected, table.concat(lines, "|") }
        end
    end
    return { "no pick", out.pickWhy and out.pickWhy["811"] }
end

H.test("rep routes: Picks plans a locked recipe the same with or without its Learn row's route", function()
    local before = PlanOf(false)
    H.eq(before[1], "learn", "a pick that learns it")
    H.same(PlanOf(true), before, "the same pick, invest, Expected and lines")
end)

---------------------------------------------------------------- what counts as a change for the rows (FRV-1216)

H.test("rep routes: an UPDATE_FACTION that changes nothing keeps the rows' version, a change raises it", function()
    local FM, env = LoadSources({ [576] = 4900, [59] = -3500 })
    H.eq(FM.FactionStanding("Timbermaw Hold"), FRIENDLY, "(read, as the rows do)")
    H.eq(FM.RepProgress(576).value, 4900, "(and its value)")
    local version = FM.ReputationVersion()
    -- the event with nothing changed: in the second until its numbers are read no two versions are the same
    env.FireEvent("UPDATE_FACTION")
    local first, second = FM.ReputationVersion(), FM.ReputationVersion()
    H.same({ first ~= version, second ~= version, first ~= second }, { true, true, true }, "not known yet: like no other")
    env.clock = env.clock + 1
    H.eq(FM.ReputationVersion(), version, "read: nothing changed, the rows stand")
    env.FlushTimers()
    H.eq(FM.ReputationVersion(), version, "also after the timer")
    -- a gain inside the standing: the route's value is another
    env.values[576] = 5100
    env.FireEvent("UPDATE_FACTION")
    env.clock = env.clock + 1
    local gained = FM.ReputationVersion()
    H.eq(gained ~= version, true, "a route faction's value")
    H.eq(FM.ReputationVersion(), gained, "once")
    env.clock = env.clock + 20
    env.FlushTimers()
    H.eq(FM.ReputationVersion(), gained, "the timer does not count it again")
    -- a new standing
    env.values[576] = 9000
    env.FireEvent("UPDATE_FACTION")
    env.clock = env.clock + 20
    env.FlushTimers()
    local honored = FM.ReputationVersion()
    H.eq(honored ~= gained, true, "a new standing")
    H.eq(FM.FactionStanding("Timbermaw Hold"), HONORED, "read")
end)

H.test("rep routes: the value a route had before the event is the one that counts, whoever reads first", function()
    local FM, env = LoadSources({ [576] = 4900 })
    H.eq(FM.RepProgress(576).value, 4900, "(the rows read it)")
    local version = FM.ReputationVersion()
    env.values[576] = 4950
    env.FireEvent("UPDATE_FACTION")
    H.eq(FM.RepProgress(576).value, 4950, "a tooltip reads it first")
    env.clock = env.clock + 1
    H.eq(FM.ReputationVersion() ~= version, true, "still a change for the rows")
end)

---------------------------------------------------------------- saved data

H.test("rep routes: /ffm wipe confirm keeps the characters' standings", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua",
        "scan/Snapshot.lua", "scan/Characters.lua", "trade/Places.lua", "core/SlashCommands.lua" })
    FM.InitializeSavedData()
    FM.RegisterSlashCommands()
    FM.R().standings = { Tester = { [576] = 4900 } }
    env.SlashCmdList.FOREVERFREEMARKET("wipe confirm")
    H.same(FM.R().standings, { Tester = { [576] = 4900 } }, "kept")
end)

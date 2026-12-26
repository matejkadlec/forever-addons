local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's readings of a character (FRV-678): the owned rewards, a purchase and a seal from two readings,
-- the Rank Points per week; and Character.lua on a faked client: what it saves, what a hidden or missing answer leaves
-- in place, and the history and chat lines of a purchase and a seal.

local Load, Has, SECRET = P.Load, P.Has, P.SECRET
-- the Alliance hunter's gauntlets (blue, epic), boots (blue) and wrist seal, the Warsong Gulch mark
local HANDS, HANDS_EPIC, FEET, SEAL, MARK = 272715, 272772, 272713, 275239, 20558
local WEEK = 7 * 24 * 3600

local function Link(id, enchant)
    return "|cff0070dd|Hitem:" .. id .. ":" .. (enchant or "") .. ":::::|h[Item " .. id .. "]|h|r"
end

H.test("the owned rewards from what is worn, in the bags and in the bank", function()
    local ns = Load()
    H.same(ns.OwnedRewards({ worn = { [10] = Link(HANDS, 904), [1] = Link(6948) }, bags = { [274445] = 1, [MARK] = 12,
        [SEAL] = 1 }, bank = { [FEET] = 1 } }), { [HANDS] = true, [274445] = true, [FEET] = true }, "owned")
    H.same(ns.OwnedRewards({ worn = { [10] = Link(HANDS_EPIC) } }), { [HANDS] = true, [HANDS_EPIC] = true },
        "an epic piece counts as its blue one")
    H.same(ns.OwnedRewards({}), {}, "nothing read yet")
    H.same(ns.HeldItems({ worn = { [10] = Link(HANDS) }, bags = { [HANDS] = 1, [MARK] = 12 }, bank = { [MARK] = 20 } }),
        { [HANDS] = 2, [MARK] = 32 }, "counted together")
end)

H.test("a purchase: a reward more and less Honor while the watch runs", function()
    local ns = Load()
    local watch = ns.StartWatch({ honor = 9000, held = { [MARK] = 20 } })
    H.same(ns.StepWatch(watch, { honor = 9000, held = { [MARK] = 20 } }, 0), {}, "nothing happened")
    H.same(ns.StepWatch(watch, { honor = 1500, held = { [MARK] = 10, [HANDS] = 1 } }, 1), { { item = HANDS, count = 1 } },
        "bought")
    H.same(ns.StepWatch(watch, { honor = 1500, held = { [MARK] = 10, [HANDS] = 1 } }, 2), {}, "once")
    -- two at once
    watch = ns.StartWatch({ honor = 9000, held = {} })
    H.same(ns.StepWatch(watch, { honor = 0, held = { [SEAL] = 2, [FEET] = 1 } }, 0),
        { { item = FEET, count = 1 }, { item = SEAL, count = 2 } }, "several")
end)

H.test("a purchase whose two halves are told one after the other", function()
    local ns = Load()
    for _, half in ipairs({ { honor = 1500, held = {} }, { honor = 9000, held = { [HANDS] = 1 } } }) do
        local watch = ns.StartWatch({ honor = 9000, held = {} })
        H.same(ns.StepWatch(watch, half, 10), {}, "one half")
        H.eq(watch.since, 10, "it waits")
        H.same(ns.StepWatch(watch, { honor = 1500, held = { [HANDS] = 1 } }, 11), { { item = HANDS, count = 1 } }, "both")
        H.eq(watch.since, nil, "done")
    end
end)

H.test("two rewards bought quickly: the second's Honor is gone before its item is there", function()
    local ns = Load()
    -- the gauntlets cost 7,500 Honor, the wrist seal 1,200
    local watch = ns.StartWatch({ honor = 9000, held = {} })
    H.same(ns.StepWatch(watch, { honor = 1500, held = {} }, 10), {}, "the first one's Honor")
    H.same(ns.StepWatch(watch, { honor = 300, held = { [HANDS] = 1 } }, 10.5), { { item = HANDS, count = 1 } }, "the first")
    local both = { honor = 300, held = { [HANDS] = 1, [SEAL] = 1 } }
    H.same(ns.StepWatch(watch, both, 11), { { item = SEAL, count = 1 } }, "the second")
    H.same(ns.StepWatch(watch, both, 12), {}, "each once")
    -- the second half that never comes is forgotten: what is bought back for gold later is no purchase
    watch = ns.StartWatch({ honor = 9000, held = {} })
    ns.StepWatch(watch, { honor = 300, held = { [HANDS] = 1 } }, 10)
    H.eq(watch.since, 10, "it waits from then on")
    H.same(ns.StepWatch(watch, { honor = 300, held = { [HANDS] = 1 } }, 15), {}, "nothing came")
    H.same(ns.StepWatch(watch, both, 16), {}, "forgotten")
    -- a price seen at a vendor counts, not the shipped one
    watch = ns.StartWatch({ honor = 9000, held = {} })
    ns.StepWatch(watch, { honor = 1000, held = { [HANDS] = 1 } }, 10, { [HANDS] = { honor = 8000 } })
    H.eq(watch.since, nil, "all of it explained")
end)

H.test("no purchase without the Honor gone or the item, and an old half is forgotten", function()
    local ns = Load()
    local watch = ns.StartWatch({ honor = 9000, held = {} })
    -- bought back for gold, then boots bought a minute later: only the boots
    ns.StepWatch(watch, { honor = 9000, held = { [HANDS] = 1 } }, 10)
    H.same(ns.StepWatch(watch, { honor = 9000, held = { [HANDS] = 1 } }, 16), {}, "no Honor gone")
    H.same(ns.StepWatch(watch, { honor = 1500, held = { [HANDS] = 1, [FEET] = 1 } }, 60), { { item = FEET, count = 1 } },
        "only the boots")
    -- a mark or an epic piece more is no purchase
    watch = ns.StartWatch({ honor = 9000, held = {} })
    H.same(ns.StepWatch(watch, { honor = 8000, held = { [MARK] = 3, [HANDS_EPIC] = 1 } }, 1), {}, "not sold")
    -- refunded, then bought again at once: the Honor is back where it started
    watch = ns.StartWatch({ honor = 1000, held = { [HANDS] = 1 } })
    H.same(ns.StepWatch(watch, { honor = 8500, held = {} }, 1), {}, "refunded")
    H.same(ns.StepWatch(watch, { honor = 1000, held = { [FEET] = 1 } }, 2), { { item = FEET, count = 1 } }, "bought again")
    -- Honor never read
    watch = ns.StartWatch({ held = {} })
    H.same(ns.StepWatch(watch, { held = { [HANDS] = 1 } }, 1), {}, "unknown Honor")
end)

H.test("a seal: the blue piece gone and its epic one there", function()
    local ns = Load()
    H.same(ns.SealsUsed({ [HANDS] = 1, [SEAL] = 1 }, { [HANDS_EPIC] = 1 }), { { item = HANDS_EPIC, from = HANDS } }, "used")
    H.same(ns.SealsUsed({ [HANDS] = 1 }, { [HANDS] = 1, [HANDS_EPIC] = 1 }), {}, "the blue one still there")
    H.same(ns.SealsUsed({ [HANDS] = 1, [HANDS_EPIC] = 1 }, { [HANDS_EPIC] = 1 }), {}, "the epic one was there before")
    H.same(ns.SealsUsed({ [HANDS] = 1 }, {}), {}, "sold")
end)

H.test("the Rank Points a week", function()
    local ns = Load()
    local weeks, reset = {}, 1797600000
    H.eq(ns.RankPace(nil, reset), nil, "never read")
    ns.NoteWeek(weeks, reset, 1000)
    H.eq(ns.RankPace(weeks, reset), nil, "one reading tells nothing")
    ns.NoteWeek(weeks, reset + 1, 1400)
    H.same({ ns.RankPace(weeks, reset) }, { 400, 0 }, "the first week, not whole")
    -- the week after starts where that one ended
    ns.NoteWeek(weeks, reset + WEEK, 1600)
    ns.NoteWeek(weeks, reset + WEEK, 2900)
    H.same({ ns.RankPace(weeks, reset + WEEK) }, { 1500, 0 }, "still none whole: the most so far")
    H.same({ ns.RankPace(weeks, reset + 2 * WEEK) }, { 1500, 1 }, "one whole week")
    -- a week without play, then one with 900
    ns.NoteWeek(weeks, reset + 3 * WEEK, 2900)
    ns.NoteWeek(weeks, reset + 3 * WEEK, 3800)
    H.same({ ns.RankPace(weeks, reset + 4 * WEEK) }, { 800, 3 }, "1500, 0 and 900")
    H.same({ ns.RankPace(weeks, reset + 6 * WEEK) }, { 225, 4 }, "the last four weeks only")
    -- a new season starts from nothing, here after two weeks without a reading
    ns.NoteWeek(weeks, reset + 6 * WEEK, 200)
    ns.NoteWeek(weeks, reset + 6 * WEEK, 700)
    H.same(weeks[reset + 6 * WEEK], { start = 200, last = 700, partial = true }, "never below zero")
    -- one low reading between good ones is none
    ns.NoteWeek(weeks, reset + 6 * WEEK, 0)
    ns.NoteWeek(weeks, reset + 6 * WEEK, 800)
    H.same(weeks[reset + 6 * WEEK], { start = 200, last = 800, partial = true }, "a reading not loaded")
    -- a week whose only reading is a low one has gained nothing, in it and after it
    weeks = { [reset] = { start = 4000, last = 4300 } }
    ns.NoteWeek(weeks, reset + WEEK, 0)
    H.same({ ns.RankPace(weeks, reset + WEEK) }, { 300, 1 }, "the low week running")
    H.same({ ns.RankPace(weeks, reset + 2 * WEEK) }, { 150, 2 }, "and over")
    weeks[reset + WEEK] = { start = 4300, drop = 0 }
    H.same({ ns.RankPace(weeks, reset + 2 * WEEK) }, { 150, 2 }, "as 0.2.1 saved it")
end)

H.test("a week after weeks without a reading does not claim what came in between", function()
    local ns = Load()
    local reset = 1797600000
    local function Weeks(...)
        local weeks = {}
        ns.NoteWeek(weeks, reset, 1000)
        ns.NoteWeek(weeks, reset + WEEK, 1500)
        for _, total in ipairs({ ... }) do ns.NoteWeek(weeks, reset + 4 * WEEK, total) end
        return weeks, weeks[reset + 4 * WEEK]
    end
    local weeks, week = Weeks(4000, 4100)
    H.same(week, { start = 4000, last = 4100, partial = true, missed = 2500 }, "it starts at its first reading")
    H.same({ ns.RankPace(weeks, reset + 5 * WEEK) }, { 775, 4 }, "the average keeps the 2,500: 500, 0, 0 and 2,600")
    -- a first reading the client had not loaded
    weeks, week = Weeks(0, 4000, 4100)
    H.same(week, { start = 4000, last = 4100, partial = true, missed = 2500 }, "the low one is none")
    -- only such a reading: the week after it does not know its beginning either
    weeks, week = Weeks(0)
    H.eq(week.last, nil, "never read")
    ns.NoteWeek(weeks, reset + 5 * WEEK, 4000)
    H.same(weeks[reset + 5 * WEEK], { start = 4000, last = 4000, partial = true, missed = 2500 }, "and the next")
    -- right after the week before, the clocks changed in between
    ns.NoteWeek(weeks, reset + 6 * WEEK + 3600, 4300)
    H.same(weeks[reset + 6 * WEEK + 3600], { start = 4000, last = 4300 }, "as ever")
end)

-- A client with this gear: env.worn, env.bags and env.bank = { [slot] = item or { item, count } }, env.honor and
-- env.rank = what the currency and the rank call answer
local function Client(env)
    env.worn, env.honor = { [1] = 6948, [10] = HANDS }, 9000
    env.bags, env.bank = { { MARK, 12 }, { 6948, 1 }, {} }, { { MARK, 20 }, { FEET, 1 }, {} }
    env.rank = { renownLevel = 4, renownReputationEarned = 300, renownLevelThreshold = 1200,
        currentWeekProgressiveMaxLevel = 5 }
    local function Slot(bag, slot)
        local entry = bag == 0 and env.bags[slot] or bag == 6 and env.bankOpen and env.bank[slot]
        return entry or {}
    end
    env.C_Container = {
        GetContainerNumSlots = function(bag) return (bag == 0 or (bag == 6 and env.bankOpen)) and 3 or 0 end,
        GetContainerItemID = function(bag, slot) return Slot(bag, slot)[1] end,
        GetContainerItemInfo = function(bag, slot) return { stackCount = Slot(bag, slot)[2] } end
    }
    env.GetInventoryItemID = function(_, slot) return env.worn[slot] end
    env.GetInventoryItemLink = function(_, slot) return env.worn[slot] and Link(env.worn[slot], 904) end
    env.C_CurrencyInfo = { GetCurrencyInfo = function(id)
        if id == 1792 then return { quantity = env.honor, maxQuantity = 25000 } end
        return { quantity = 34, maxQuantity = 165 }
    end }
    env.C_MajorFactions = {
        GetMajorFactionProgressionInfo = function() return env.rank end,
        GetTotalReputationForRenownLevel = function(_, level) return level * 1000 end
    }
    env.C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return 1797600000 - env.clock end }
    env.money = 25000
    env.GetMoney = function() return env.money end
    env.C_Item = { GetItemInfo = function(id) return "Item " .. id, Link(id) end }
end

local function Saved(env)
    return env.ForeverPvPGearingDB.characters["6842-Elfiehu Ntress"]
end

H.test("what a login saves of the character", function()
    local _, env = Load({ alertAim = false }, nil, Client)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    -- told only once the quests of the picks are known (FRV-1118)
    env.Advance(8)
    local char = Saved(env)
    H.same(char, {
        guid = "Player-6842-0B57A1", class = "HUNTER", faction = "Alliance", time = 1797500005,
        honor = { amount = 9000, cap = 25000 }, real = { amount = 34, cap = 165 },
        quests = {}, standings = {}, money = 25000,
        rank = { level = 4, points = 300, needed = 1200, total = 4300, weekLevel = 5, weekCap = 5000 },
        weeks = { [1797600000] = { start = 4300, last = 4300, partial = true } },
        worn = { [1] = Link(6948, 904), [10] = Link(HANDS, 904) }, bags = { [MARK] = 12 },
        told = { aims = {} }
    }, "saved")
    H.eq(#env.printed, 0, "what is owned already is no purchase")
end)

H.test("the bank counts as it was last open", function()
    local ns, env = Load(nil, nil, Client)
    env.Advance(5)
    env.bankOpen = true
    env.FireEvent("BANKFRAME_OPENED")
    H.same(Saved(env).bank, { [MARK] = 20, [FEET] = 1 }, "read at once")
    env.bank[1] = {}
    env.FireEvent("PLAYERBANKSLOTS_CHANGED", 1)
    H.same(Saved(env).bank, { [FEET] = 1 }, "a move at once")
    env.bankOpen = false
    env.FireEvent("BANKFRAME_CLOSED")
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(5)
    H.same(Saved(env).bank, { [FEET] = 1 }, "kept")
    H.same(ns.OwnedRewards(Saved(env)), { [FEET] = true, [HANDS] = true }, "owned")
    -- an empty answer right as it opens is a bank not loaded yet; later it is an empty bank
    env.bankOpen, env.bank = true, {}
    env.FireEvent("BANKFRAME_OPENED")
    H.same(Saved(env).bank, { [FEET] = 1 }, "not yet")
    env.Advance(1)
    H.same(Saved(env).bank, {}, "empty")
end)

H.test("a hidden, missing or failing answer leaves the last reading in place", function()
    local ns, env = Load(nil, nil, Client)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.Advance(5)
    local char = Saved(env)
    local function Same(what)
        env.FireEvent("UPDATE_FACTION")
        env.Advance(5)
        H.eq(char.honor.amount .. "," .. char.rank.total .. "," .. char.bags[MARK], "9000,4300,12", what)
        H.eq(char.worn[10], Link(HANDS, 904), what .. ": gear")
        H.eq(char.class .. " " .. char.money, "HUNTER 25000", what .. ": class and money")
    end
    env.honor, env.rank, env.money = SECRET, { renownLevel = SECRET, renownReputationEarned = 5 }, SECRET
    env.bags[1], env.worn[10] = { SECRET, 1 }, SECRET
    env.UnitClass = function() return SECRET, SECRET end
    Same("hidden")
    env.honor, env.rank, env.bags[1], env.money = nil, nil, { MARK, SECRET }, nil
    Same("no answer, a hidden count")
    env.C_MajorFactions.GetTotalReputationForRenownLevel = function() return 0 end
    env.rank = { renownLevel = 4, renownReputationEarned = 0 }
    Same("a rank not loaded")
    env.rank, env.bags = SECRET, {}
    Same("a hidden rank, bags gone")
    for _, name in ipairs({ "C_Container", "C_CurrencyInfo", "C_MajorFactions", "C_DateAndTime", "GetInventoryItemID",
        "GetInventoryItemLink", "UnitClass", "GetMoney" }) do
        env[name] = nil
    end
    Same("missing functions")
    env.GetInventoryItemID = function() error("no") end
    env.C_CurrencyInfo = { GetCurrencyInfo = function() error("no") end }
    Same("errors")
    H.eq(ns.CharacterPace(char), nil, "no reset time")
end)

H.test("a week's cap the client has not loaded is none, on a character without a rank", function()
    local _, env = Load({ alertAim = false }, nil, Client)
    env.rank = { renownLevel = 0, renownReputationEarned = 0, currentWeekProgressiveMaxLevel = 5 }
    env.C_MajorFactions.GetTotalReputationForRenownLevel = function() return 0 end
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.Advance(5)
    H.eq(Saved(env).rank.total, 0, "no rank")
    H.eq(Saved(env).rank.weekCap, nil, "no cap")
end)

H.test("gear not loaded at the first reading is no gear taken off", function()
    local _, env = Load({ alertAim = false }, { version = 1, characters = { ["6842-Elfiehu Ntress"] = { worn = { [10] = Link(HANDS) },
        bags = { [MARK] = 5 } } } }, Client)
    env.worn, env.bags = {}, {}
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.Advance(5)
    H.same(Saved(env).worn, { [10] = Link(HANDS) }, "kept")
    H.same(Saved(env).bags, { [MARK] = 5 }, "bags kept")
    env.worn = { [10] = HANDS_EPIC }
    env.bags = { { 6948, 1 } }
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(5)
    H.eq(#env.printed, 0, "a seal used while the AddOn was off: owned, not noticed")
    H.eq(Saved(env).history, nil, "no history line")
    env.worn = {}
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 10, false)
    env.Advance(5)
    H.same(Saved(env).worn, {}, "taken off")
end)

H.test("a purchase at a merchant: a history line and one in the chat", function()
    local _, env = Load({ alertAim = false }, nil, Client)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.Advance(5)
    env.FireEvent("MERCHANT_SHOW")
    -- the Honor first, the item a second later, the merchant closed between them
    env.honor = 1500
    env.FireEvent("CURRENCY_DISPLAY_UPDATE", 1792, 1500, -7500)
    env.Advance(1)
    env.FireEvent("MERCHANT_CLOSED")
    env.bags[3] = { FEET, 1 }
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(5)
    H.same(Saved(env).history, { { item = FEET, count = 1, honor = 7500, marks = { [274895] = 10 }, time = 1797500006.5 } },
        "history")
    H.eq(P.Plain(env), "[FPG] Bought |Hitem:272713::::::|h[Item 272713]|h for 7,500 Honor + 10 Darkspear Islands marks",
        "chat")
    -- a reward that comes without a merchant is owned, not bought
    env.honor, env.bags[2] = 500, { 274445, 1 }
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.Advance(10)
    H.eq(#Saved(env).history, 1, "no merchant")
end)

H.test("gear put on or taken off at a merchant is no purchase", function()
    local _, env = Load(nil, nil, Client)
    env.Advance(5)
    env.FireEvent("MERCHANT_SHOW")
    env.worn[10], env.bags[3], env.honor = nil, { HANDS, 1 }, 8000
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 10, false)
    env.Advance(20)
    H.eq(Saved(env).history, nil, "only moved")
end)

H.test("a seal used: a history line and one in the chat", function()
    local _, env = Load(nil, nil, Client)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.Advance(5)
    env.worn[10] = HANDS_EPIC
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 10, true)
    env.Advance(5)
    H.same(Saved(env).history, { { item = HANDS_EPIC, from = HANDS, time = 1797500005.5 } }, "history")
    Has(P.Plain(env), "[FPG] Seal used: |Hitem:272715::::::|h[Item 272715]|h is now |Hitem:272772")
end)

H.test("off: nothing is read or noticed, and switching on starts anew", function()
    local _, env = Load({ enabled = false }, nil, Client)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.FireEvent("MERCHANT_SHOW")
    env.Advance(5)
    H.same(Saved(env), { guid = "Player-6842-0B57A1" }, "nothing saved but whose table it is")
    env.SlashCmdList.FPG("on")
    env.Advance(5)
    H.eq(Saved(env).honor.amount, 9000, "read after /fpg on")
    env.SlashCmdList.FPG("off")
    env.worn[10] = HANDS_EPIC
    env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 10, true)
    env.SlashCmdList.FPG("on")
    env.Advance(5)
    H.eq(Saved(env).history, nil, "a seal used while off")
end)

H.test("/fpg debug shows what is saved", function()
    local _, env = Load(nil, nil, Client)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.Advance(5)
    env.rank.renownReputationEarned = 800
    env.printed = {}
    env.SlashCmdList.FPG("debug")
    local text = P.Plain(env)
    Has(text, "Tarnished Undermine Reals: 34 of 165")
    Has(text, "money: 2g 50s")
    Has(text, "Rank Points in total: 4,800, this week's cap 5,000")
    Has(text, "Rank Points a week: 500 (so far, no whole week yet)")
    Has(text, "marks saved (bags + bank, which was not open yet): Warsong Gulch 12 + 0, ")
    Has(text, "rewards and seals owned: |Hitem:272715")
    Has(text, "purchases and seals noticed: 0")
    Has(text, "prices read at vendors: 0; with a rank line 0 (0 of them not purchasable), without 0 (0 not purchasable)")
end)

H.test("the status bar: Honor near its cap, a mark near the most one can carry, what the game does not tell", function()
    local ns = Load()
    local function Status(honor, cap, marks)
        return ns.StatusOf({ honor = { amount = honor, cap = cap }, bags = marks, rank = { level = 3 } })
    end
    local status = Status(22500, 25000, { [274895] = 27, [20558] = 28 })
    H.eq(status.honorFull, true, "90% of the cap")
    H.eq(status.rank.level, 3, "the rank")
    H.same(status.marks, { { item = 20558, battleground = 2, count = 28, held = 28, full = true },
        { item = 20559, battleground = 3, count = 0, held = 0, full = false },
        { item = 20560, battleground = 1, count = 0, held = 0, full = false },
        { item = 274895, battleground = 1157, count = 27, held = 27, full = false } }, "the marks")
    H.eq(Status(22499, 25000).honorFull, false, "below it")
    H.eq(Status(22500, 0).honorFull, false, "no cap told")
    H.eq(ns.StatusOf({}).honorFull, false, "nothing read")
    H.eq(ns.StatusOf({}).honor, nil, "no Honor")
end)

H.test("which piece of its set an item is, the steps before it counted", function()
    local ns = Load()
    H.same({ ns.SetPiece(FEET, {}, {}) }, { 1, 6 }, "the first")
    H.same({ ns.SetPiece(FEET, { [HANDS] = 1, [272734] = 1 }, { { items = { 272735 } } }) }, { 4, 6 }, "two held, one before")
    -- an epic piece made of a blue one leaves the blue set
    H.same({ ns.SetPiece(FEET, { [HANDS] = 1 }, { { items = { HANDS_EPIC } } }) }, { 1, 6 }, "the gauntlets gone")
    H.eq(ns.SetPiece(274445, {}, {}), nil, "the trinket has no set")
end)

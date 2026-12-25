-- ForeverFreeMarket trade/Cooldowns.lua, trade/Picks.lua: recipe cooldowns (FRV-520) and which recipe of a shared cooldown
-- a plan picks (FRV-521).
-- Rules:
--   * the data (trade/CooldownData.lua, tools/build_cooldowns.py): Transmute: Arcanite 47 h and Transmute: Elemental
--     Fire 10 min in the transmutes' group (310), Transmute: Iron to Gold 1 h and Mooncloth 95 h of their own
--   * the end of each cooldown is saved per character as a time of day: the character's own cast of a recipe sets now +
--     its cooldown for its whole group, a read of the open profession window (C_TradeSkillUI.GetRecipeCooldown) replaces
--     it; an end in the past, or none, is ready; a secret value changes nothing
--   * a plan crafts a recipe with a cooldown once while it is ready (also of your amount and of a kept plan's rest), not
--     while it runs ("On cooldown: ready in 46 h"), and one pick has a cooldown's cast: the plan's other picks and the
--     other runs of the same pick buy what they would have crafted with it
--   * of the ready recipes of one group that would be picks, only the one with the most profit per hour of its effective
--     cooldown is: the longer of its own cooldown and the character's usual gap between uses of the group (the median
--     gap of its last 10 uses in the craft log, 24 h while fewer than 3 are logged); the others' reason names it
--   * the tooltip of a recipe with a cooldown: "Cooldown: 47 h, shared with the other transmutes", Ready or "Ready in
--     13 h", and the recipe that earns more with the cooldown it shares
-- Whether the client's GetRecipeCooldown answers like this in the profession window is the in-game test's.

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua",
    "trade/CooldownData.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", "trade/Cooldowns.lua",
    H.MARKET_TABLE }
local B = F.Base36
local NOW_MINUTES = 400000

local ARCANITE, FIRE, UNDEATH, IRON_GOLD, MOONCLOTH, POTION = 17187, 25146, 17563, 11479, 18560, 3172
local H47, H24 = 169200, 86400

local function Plain(text) return text and (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

local function Has(text, part)
    return type(text) == "string" and Plain(text):find(part, 1, true) ~= nil
end

-- Four records, 6 hours apart, each with so many units bought in its interval (as pickamount_test.lua)
local function Records(perInterval)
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

-- gold: what you hold (100g by default; the plan's minimum expected profit grows with it)
local function Setup(gold)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    H.SoldBefore(FM) -- batches larger than a first one (FRV-956)
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false
    FM.GetSettings().tablePicksFormula = "ppg"
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return gold or 1000000 end
    FM.Owned = function() return 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    if not FM.Deposit then FM.Deposit = function(_, n) return n or 1 end end
    return FM, env, FM.R()
end

-- A learned recipe of the logged-in character that makes key from one material (matKey on the AH at cost), sold at
-- sell; 43 circulate a day (the room takes 11 of a recipe without a cooldown, as pickamount_test.lua)
local function Craft(FM, key, spell, recipe, sell, cost, matKey)
    FM.R().items[key] = { d = Records(27) }
    return { key = key, craft = { makes = 1, prof = "alc", recipe = recipe, profName = "Alchemy", learned = true,
        spell = spell, char = FM.PlayerName() }, learned = true, sell = sell, usual = sell, cost = cost,
        profit = sell * 0.95 - cost, qty = 50, own = 0, sold12 = 43 / 2,
        parts = { { key = matKey, n = 1, unit = cost, src = "ah" } } }
end

-- The AH: each row's product at its sell price, each material at its cost, plenty of both
local function View(rows, extra)
    local ladders = {}
    for _, row in ipairs(rows) do
        ladders[row.key] = { ladder = { { row.sell, 50 } }, qty = 50, own = 0 }
        for _, part in ipairs(row.parts) do
            ladders[part.key] = ladders[part.key] or { ladder = { { part.unit, 100000 } }, qty = 100000, own = 0 }
        end
    end
    for key, l in pairs(extra or {}) do ladders[key] = l end
    return { Get = function(key) return ladders[key] end }
end

local function Plan(FM, env, rows, ctxExtra, extraLadders)
    local out = { crafts = rows }
    local ctx = { view = View(rows, extraLadders), sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES }
    for k, v in pairs(ctxExtra or {}) do ctx[k] = v end
    local done = false
    FM.ComputePicks(out, ctx, function() done = true end)
    env.FlushTimers()
    H.eq(done, true, "the pass finished")
    return out, ctx
end

local function PickOf(out, key)
    for _, p in ipairs(out.picks or {}) do
        if p.key == key and not p.extra then return p end
    end
    return nil
end

-- Arcanite Bar (16g 83s a cast), Essence of Water from Undeath to Water (2g 24s, more per gold), Essence of Fire from
-- Elemental Fire (78s)
local function Arcanite(FM) return Craft(FM, "12360", ARCANITE, "Transmute: Arcanite", 300000, 116700, "901") end
local function Undeath(FM) return Craft(FM, "7080", UNDEATH, "Transmute: Undeath to Water", 30000, 6100, "902") end
local function Fire(FM) return Craft(FM, "7068", FIRE, "Transmute: Elemental Fire", 10000, 1700, "903") end

---------------------------------------------------------------- the data and the state

H.test("cooldowns: the client's data names each recipe's cooldown and its group", function()
    local FM = Setup()
    H.same({ FM.RecipeCooldownData(ARCANITE) }, { 169200, 310, "c310" }, "Transmute: Arcanite: 47 h, the transmutes")
    H.same({ FM.RecipeCooldownData(FIRE) }, { 600, 310, "c310" }, "Transmute: Elemental Fire: 10 min, the transmutes")
    H.same({ FM.RecipeCooldownData(IRON_GOLD) }, { 3600, nil, "s11479" }, "Transmute: Iron to Gold: 1 h of its own")
    H.same({ FM.RecipeCooldownData(MOONCLOTH) }, { 342000, nil, "s18560" }, "Mooncloth: 95 h of its own")
    H.eq(FM.RecipeCooldownData(POTION), nil, "a recipe without one")
    H.eq(FM.CooldownLine({ spell = ARCANITE }), "Cooldown: 47 h, shared with the other transmutes", "its line")
    H.eq(FM.CooldownLine({ spell = FIRE }), "Cooldown: 10 min, shared with the other transmutes", "in minutes")
    H.eq(FM.CooldownLine({ spell = MOONCLOTH }), "Cooldown: 95 h", "one of its own")
    H.eq(FM.CooldownLine({ spell = POTION }), nil, "none")
end)

H.test("cooldowns: your own cast puts its whole group on cooldown, an end in the past is ready", function()
    local FM, env = Setup()
    local me = FM.PlayerName()
    local now = env.clock
    H.same({ FM.CraftCooldown({ spell = UNDEATH, char = me }, now) }, { 82800, 310, 0, "c310" }, "nothing saved: ready")
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", ARCANITE)
    local _, _, left = FM.CraftCooldown({ spell = UNDEATH, char = me }, now)
    H.eq(left, H47, "Transmute: Arcanite cast: every transmute for 47 h")
    H.eq(FM.CooldownLeft("c310", "Someone", now), 0, "another character's stays ready")
    H.eq(select(3, FM.CraftCooldown({ spell = MOONCLOTH, char = me }, now)), 0, "Mooncloth is another cooldown")
    H.eq(FM.CooldownReadyText(left - 3600), "On cooldown: ready in 46 h", "the reason, rounded up")
    H.eq(FM.CooldownLeftText(1500), "25 min", "under an hour in minutes")
    -- a cast of Elemental Fire: 10 minutes for the group
    env.clock = now + H47 + 1
    H.eq(select(3, FM.CraftCooldown({ spell = ARCANITE, char = me })), 0, "47 h later: ready")
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", FIRE)
    H.eq(select(3, FM.CraftCooldown({ spell = ARCANITE, char = me })), 600, "Elemental Fire: the transmutes for 10 min")
    -- another unit's cast or a spell without a cooldown changes nothing
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "target", "Cast-3", MOONCLOTH)
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-4", POTION)
    H.eq(select(3, FM.CraftCooldown({ spell = MOONCLOTH, char = me })), 0, "no Mooncloth cooldown")
    H.same(FM.R().cooldowns[me], { c310 = env.clock + 600 }, "the past ends dropped, one end saved")
end)

H.test("cooldowns: a read of the profession window replaces the saved end, a secret value is skipped", function()
    local FM, env = Setup()
    local me = FM.PlayerName()
    local now = env.clock
    FM.CooldownCast(ARCANITE, me, now)
    local answers = { [ARCANITE] = { 7200, true, 0, 1 }, [MOONCLOTH] = { 3600, false, 0, 1 }, [POTION] = { 99, false, 0, 1 } }
    local asked = {}
    env.C_TradeSkillUI = { GetRecipeCooldown = function(id)
        asked[#asked + 1] = id
        return unpack(answers[id] or {})
    end }
    FM.CooldownWindowRead({ ARCANITE, MOONCLOTH, POTION })
    H.same(asked, { ARCANITE, MOONCLOTH }, "only the recipes with a cooldown are asked")
    H.eq(FM.CooldownLeft("c310", me, now), 7200, "the read replaces the cast's 47 h")
    H.eq(FM.CooldownLeft("s18560", me, now), 3600, "Mooncloth's own")
    -- ready: no cooldown, or a charge left
    answers[ARCANITE] = { nil, false, 0, 1 }
    answers[MOONCLOTH] = { 3600, false, 1, 1 }
    FM.CooldownWindowRead({ ARCANITE, MOONCLOTH })
    H.eq(FM.CooldownLeft("c310", me, now), 0, "no cooldown: ready")
    H.eq(FM.CooldownLeft("s18560", me, now), 0, "a charge left: ready")
    -- a secret answer or a failing call keeps what was saved
    FM.CooldownCast(ARCANITE, me, now)
    local SECRET = {}
    FM.IsSecret = function(v) return v == SECRET end
    answers[ARCANITE] = { SECRET, false, 0, 1 }
    FM.CooldownWindowRead({ ARCANITE })
    H.eq(FM.CooldownLeft("c310", me, now), H47, "a secret value changes nothing")
    env.C_TradeSkillUI.GetRecipeCooldown = function() error("no window") end
    FM.CooldownWindowRead({ ARCANITE })
    H.eq(FM.CooldownLeft("c310", me, now), H47, "a failed call changes nothing")
    -- a secret spell in a cast event is no cast
    env.clock = now + H47 + 1
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", SECRET)
    H.eq(FM.CooldownLeft("c310", me), 0, "ready")
end)

---------------------------------------------------------------- the plan's cap (FRV-520)

H.test("cooldowns: a ready recipe is one craft where the market would take 11, none while its cooldown runs", function()
    local FM, env = Setup(10000000)
    local free = Arcanite(FM)
    free.craft.spell = nil -- the same recipe without a cooldown
    local out = Plan(FM, env, { free })
    H.eq(PickOf(out, "12360").runs, 11, "without a cooldown: 11 crafts")
    out = Plan(FM, env, { Arcanite(FM) })
    local pick = PickOf(out, "12360")
    H.same({ pick.runs, pick.amount }, { 1, 1 }, "with one: 1 craft")
    -- cast an hour ago: no pick, the reason says when it is ready
    FM.CooldownCast(ARCANITE, FM.PlayerName(), env.clock - 3600)
    out = Plan(FM, env, { Arcanite(FM) })
    H.eq(PickOf(out, "12360"), nil, "on cooldown: no pick")
    H.eq(out.pickWhy["12360"], "On cooldown: ready in 46 h", "the reason")
end)

H.test("cooldowns: two recipes of one group give one pick, also without FRV-521's choice", function()
    local FM, env = Setup()
    local function Two()
        local out = Plan(FM, env, { Arcanite(FM), Craft(FM, "12808", 17560, "Transmute: Fire to Earth", 300000, 116700, "904") })
        return (PickOf(out, "12360") and 1 or 0) + (PickOf(out, "12808") and 1 or 0)
    end
    H.eq(Two(), 1, "one of the two")
    -- the first pick of the plan takes the cast, the other gives no pick after it
    FM.CooldownChoice = nil
    H.eq(Two(), 1, "one of the two, by the plan's order")
end)

H.test("cooldowns: your amount and a kept plan's rest are capped at one craft", function()
    local FM, env = Setup()
    local out = Plan(FM, env, { Arcanite(FM) })
    FM.trade = out
    out.t, out.pickAt, out.pickT = env.clock, env.clock, env.clock
    FM.R().last = { t = env.clock, fp = {} }
    FM.sources = { profs = {} }
    local ctx = { view = View({ Arcanite(FM) }) }
    local replan = FM.ReplanPicks
    FM.ReplanPicks = function(edited, view, extra) return replan(edited, view or ctx.view, extra) end
    FM.SetPickAmount("12360", 3)
    env.FlushTimers()
    local pick = PickOf(FM.trade, "12360")
    H.eq(pick.runs, 1, "your 3: one craft")
    H.eq(pick.amountNote, "one craft per cooldown", "the steps line's note")
    H.eq(Has(pick.amountWhy, "Only 1 can be made now: its recipe is crafted once per cooldown (cooldown: 47 h"), true,
        "the input's tooltip: " .. tostring(pick.amountWhy))
    -- an automatic plan's pick of 5 carried over: one craft, its target that one
    FM.ClearSetPicks()
    out = Plan(FM, env, { Arcanite(FM) }, { carry = { ["12360"] = { target = 5, since = env.clock - 60, held = 0 } } })
    pick = PickOf(out, "12360")
    H.same({ pick.runs, pick.target }, { 1, 1 }, "the carried 5: one craft, target 1")
end)

H.test("cooldowns: a material a pick crafts with a cooldown is crafted once, the rest bought", function()
    local FM, env = Setup()
    local me = FM.PlayerName()
    FM.R().items["12784"] = { d = Records(27) }
    -- Arcanite Reaper from 2 Arcanite Bars, each crafted from a Thorium Bar (2g) or bought at 20g
    local bar = { key = "12360", n = 2, unit = 20000, src = "craft", recipe = "Transmute: Arcanite", makes = 1, sure = 1,
        spell = ARCANITE, char = me, parts = { { key = "901", n = 1, unit = 20000, src = "ah" } } }
    local reaper = { key = "12784", craft = { makes = 1, prof = "bs", recipe = "Arcanite Reaper", profName = "Blacksmithing",
        learned = true, char = me }, learned = true, sell = 2000000, usual = 2000000, cost = 40000,
        profit = 2000000 * 0.95 - 40000, qty = 50, own = 0, sold12 = 43 / 2, parts = { bar } }
    local view = View({ reaper }, { ["12360"] = { ladder = { { 200000, 100 } }, qty = 100, own = 0 },
        ["901"] = { ladder = { { 20000, 1000 } }, qty = 1000, own = 0 } })
    local out = { crafts = { reaper } }
    FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES }, function() end)
    env.FlushTimers()
    local pick = PickOf(out, "12784")
    local e = pick and pick.mats["12360"]
    H.eq(e and e.craft, 1, "one bar crafted")
    H.eq(e and e.ah, 2 * pick.runs - 1, "the others bought")
    H.eq(Has(e and e.buyWhy and e.buyWhy.cooldown, "its cooldown is used by Transmute: Arcanite in this pick"), true,
        "why they are bought")
end)

---------------------------------------------------------------- which recipe gets the cooldown (FRV-521)

H.test("cooldown choice: with no use logged the plan offers Arcanite, not Undeath to Water", function()
    local FM, env = Setup()
    -- Undeath to Water earns more per gold (its pick alone is a pick), Arcanite more per hour of the cooldown
    local out = Plan(FM, env, { Undeath(FM) })
    H.eq(PickOf(out, "7080") ~= nil, true, "Undeath to Water alone: a pick: " .. tostring(out.pickWhy["7080"]))
    out = Plan(FM, env, { Undeath(FM), Arcanite(FM) })
    H.eq(PickOf(out, "12360") ~= nil, true, "Arcanite offered")
    H.eq(PickOf(out, "7080"), nil, "Undeath to Water not")
    H.eq(Has(out.pickWhy["7080"], "Transmute: Arcanite earns more with the shared cooldown ("), true,
        "its reason names Arcanite: " .. tostring(Plain(out.pickWhy["7080"])))
end)

-- Review round 1 of PR 208: a recipe Crafting diversity keeps out (FRV-364) takes no part, so it leaves the cooldown to
-- the best of the others
H.test("cooldown choice: a winner Crafting diversity keeps out leaves the cooldown to the next recipe", function()
    local FM, env, r = Setup()
    -- a limit of 1, filled by your listing of Essence of Water: Undeath to Water is a refill, Arcanite Bar a new craft item
    FM.FilterSet("picks").craftDiversity = 1
    FM.CraftedKeys = function() return {} end
    FM.PostedCrafted = function(key) return key == "7080" end
    r.posts[#r.posts + 1] = table.concat({ B(NOW_MINUTES - 60), "Tester", "7080", B(1), B(30000), "3", "c" }, ",")
    local out = Plan(FM, env, { Undeath(FM), Arcanite(FM) })
    H.eq(PickOf(out, "12360"), nil, "Arcanite kept out by the limit")
    local extra
    for _, p in ipairs(out.picks or {}) do
        if p.key == "12360" and p.extra then extra = p end
    end
    local note = extra and type(extra.reasons) == "table" and extra.reasons[1] and extra.reasons[1][2]
    H.eq(Has(note, "(Crafting diversity 1)"), true, "out of scope, the limit named: " .. tostring(Plain(note)))
    local undeath = PickOf(out, "7080")
    H.eq(undeath ~= nil, true, "Undeath to Water gets the cooldown: " .. tostring(Plain(out.pickWhy["7080"])))
    H.eq(undeath and undeath.runs, 1, "one cast")
end)

H.test("cooldown choice: with uses ten minutes apart the plan offers Elemental Fire", function()
    local FM, env, r = Setup()
    local me = FM.PlayerName()
    r.crafts = {}
    for i = 6, 1, -1 do
        r.crafts[#r.crafts + 1] = string.format("%d,7068,1,1,%s,%d,903:1::0", env.clock - i * 600 - 30, me, FIRE)
    end
    local out = Plan(FM, env, { Undeath(FM), Arcanite(FM), Fire(FM) })
    H.eq(PickOf(out, "7068") ~= nil, true, "Elemental Fire offered: " .. tostring(out.pickWhy["7068"]))
    H.eq(PickOf(out, "12360"), nil, "Arcanite not")
    H.eq(PickOf(out, "7080"), nil, "Undeath to Water not")
    H.eq(Has(out.pickWhy["12360"], "Transmute: Elemental Fire earns more with the shared cooldown"), true, "Arcanite's reason")
end)

H.test("cooldown choice: the usual gap is the median of the last 10 uses in the craft log, 24 h under 3", function()
    local FM, env, r = Setup()
    local me = FM.PlayerName()
    local t = env.clock
    local function Line(at, spell, who) return string.format("%d,1,1,1,%s,%d,", at, who or me, spell) end
    r.crafts = { Line(t - 7200, ARCANITE), Line(t, FIRE) }
    H.same({ FM.CooldownUsualGap("c310", me) }, { H24, 2 }, "two uses: 24 h")
    -- 12 uses of the group (any of its recipes); another character's, another cooldown's and a broken line count not
    r.crafts = {}
    local at = t - 100000
    local gaps = { 50000, 1, 2, 3, 600, 600, 700, 800, 900, 1000, 1100 }
    r.crafts[#r.crafts + 1] = Line(at, ARCANITE)
    for i, gap in ipairs(gaps) do
        at = at + gap
        r.crafts[#r.crafts + 1] = Line(at, i % 2 == 0 and FIRE or UNDEATH)
    end
    r.crafts[#r.crafts + 1] = Line(at + 5, FIRE, "Someone")
    r.crafts[#r.crafts + 1] = Line(at + 6, MOONCLOTH)
    r.crafts[#r.crafts + 1] = "broken"
    -- the last 10 uses: 9 gaps 2, 3, 600, 600, 700, 800, 900, 1000, 1100: the median 700
    H.same({ FM.CooldownUsualGap("c310", me) }, { 700, 12 }, "the median of the last 9 gaps")
    H.eq(FM.CooldownEffective({ spell = ARCANITE, char = me }), H47, "Arcanite: its own 47 h is longer")
    H.eq(FM.CooldownEffective({ spell = FIRE, char = me }), 700, "Elemental Fire: the usual gap")
    H.eq(FM.CooldownEffective({ spell = POTION, char = me }), nil, "no cooldown")
end)

H.test("cooldown choice: a recipe not ready or alone in its group is not chosen against; not known is no rival", function()
    local FM, env = Setup()
    local me = FM.PlayerName()
    local function E(spell, profit, char)
        return { craft = { spell = spell, char = char or me, recipe = tostring(spell) }, profit = profit }
    end
    local lost = FM.CooldownChoice({ E(UNDEATH, 22400), E(ARCANITE, 168300), E(MOONCLOTH, 900000), E(IRON_GOLD, 1) })
    H.eq(lost[1] and lost[1].by, 2, "Undeath to Water loses to Arcanite")
    H.eq(lost[2], nil, "Arcanite wins")
    H.eq(lost[3], nil, "Mooncloth, alone in its cooldown: untouched")
    H.eq(lost[4], nil, "Iron to Gold, alone in its own: untouched")
    lost = FM.CooldownChoice({ E(UNDEATH, 22400), E(ARCANITE, 168300, "Alt") })
    H.eq(next(lost), nil, "another character's transmute is another cooldown")
    -- on cooldown: no recipe of the group is chosen
    FM.CooldownCast(FIRE, me, env.clock)
    lost = FM.CooldownChoice({ E(UNDEATH, 22400), E(ARCANITE, 168300) })
    H.eq(next(lost), nil, "the group not ready: none")
    -- the tooltip's line: among the learned Craft rows of the character
    env.clock = env.clock + 601
    FM.trade = { crafts = { Arcanite(FM), Undeath(FM) } }
    H.eq(FM.CooldownLostLine(FM.trade.crafts[1].craft), nil, "Arcanite: no line")
    H.eq(Has(FM.CooldownLostLine(FM.trade.crafts[2].craft), "Transmute: Arcanite earns more with the shared cooldown"),
        true, "Undeath to Water: Arcanite earns more")
    FM.trade.crafts[1].craft.learned = false
    H.eq(FM.CooldownLostLine(FM.trade.crafts[2].craft), nil, "Arcanite not known: no rival")
end)

H.test("cooldowns: a recipe's tooltip names its cooldown, whether it is ready and the recipe that earns more", function()
    local FM, env = Setup()
    local lines = {}
    local tt = { AddLine = function(_, text) lines[#lines + 1] = Plain(text) end }
    FM.trade = { crafts = { Arcanite(FM), Undeath(FM) } }
    -- ui/RowTips.lua into this namespace
    local chunk = assert(loadfile("addons/ForeverFreeMarket/ui/RowTips.lua"))
    setfenv(chunk, env)
    chunk("ForeverFreeMarket", FM)
    FM.TipRecipe(tt, FM.trade.crafts[2].craft)
    local text = table.concat(lines, "\n")
    H.eq(Has(text, "Cooldown: 23 h, shared with the other transmutes"), true, "the cooldown: " .. text)
    H.eq(Has(text, "\nReady\n"), true, "ready")
    H.eq(Has(text, "Transmute: Arcanite earns more with the shared cooldown"), true, "the recipe that earns more")
    lines = {}
    FM.CooldownCast(ARCANITE, FM.PlayerName(), env.clock - 3600)
    FM.TipRecipe(tt, FM.trade.crafts[1].craft)
    text = table.concat(lines, "\n")
    H.eq(Has(text, "1 d 22 h left (ready on "), true, "on cooldown: when it is ready")
end)

---------------------------------------------------------------- saved data

H.test("cooldowns: /ffm wipe confirm keeps when the characters' cooldowns end", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua",
        "scan/Snapshot.lua", "scan/Characters.lua", "trade/Places.lua", "core/SlashCommands.lua" })
    FM.InitializeSavedData()
    FM.RegisterSlashCommands()
    FM.R().cooldowns = { Tester = { c310 = env.clock + 3600 } }
    env.SlashCmdList.FOREVERFREEMARKET("wipe confirm")
    H.same(FM.R().cooldowns, { Tester = { c310 = env.clock + 3600 } }, "kept")
end)

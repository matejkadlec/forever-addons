-- ForeverFreeMarket: a craft made by using an item, the Salt Shaker (FRV-544; trade/CooldownData.lua FM.USE_CRAFTS,
-- trade/sources/, trade/Cooldowns.lua, trade/calc/, trade/picks/, trade/Crafts.lua).
-- Rules:
--   * the client's data: the Salt Shaker (item 15846, Leatherworking 250) turns a Deeprock Salt into a Refined one by its
--     use (spell 19566), once in 71 hours
--   * a leatherworker whose skill lets it use the item has the craft "Refined Deeprock Salt (Salt Shaker)", a Craft row
--     with its profit and a candidate of Picks; under 250 there is none. It is no recipe: gray (no skill-up line), and
--     Ctrl+click says it is in no profession window
--   * its tool is the item by its ID: one held, no line; none, the plan buys one at the AH's price once
--   * one use per cooldown, through the recipes' rules (FRV-520): the pick makes one; while it runs the pick and the
--     tooltip name the time left. The end is set by the character's own use and read from the item it holds
--     (C_Container.GetItemCooldown): after login, after the use, when the client tells of cooldowns and when a plan asks.
--     Only a running answer counts: "none" never wipes a saved end (a client just started answers it, FRV-640)
--   * as a material a Refined Deeprock Salt costs what the AH asks: one use in days supplies no batch
--   * the craft log has the use as a batch of one, opened by the start of its cast
-- Whether the game's item cooldown answers like this is the in-game test's.

local H = require("harness")
local B = require("fixtures").Base36

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/Diff.lua",
    "trade/sources/", "trade/RequirementData.lua", "trade/CooldownData.lua", "trade/SkillUpData.lua", "trade/SkillUp.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/Crafts.lua", "trade/Cooldowns.lua",
    "ui/OpenRecipe.lua", H.MARKET_TABLE }
local SHAKER, SALT, REFINED, HIDE = "15846", "8150", "15409", "15407"
local USE = 19566
local H71 = 255600
local NOW_MINUTES = 400000
local ORANGE = "|cFFFF9933"

local function Plain(text) return text and (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- A leatherworker at this skill who knows Cured Rugged Hide (1 Rugged Hide, 1 Refined Deeprock Salt); held[key]: units you
-- hold, the Salt Shaker's cooldown answers cooldown ({ start, duration, enable })
local function Load(skill)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.held, env.cooldown = {}, { 0, 0, 1 }
    env.asked = {}
    env.C_Item = { GetItemInfo = function() return nil end, RequestLoadItemDataByID = function() end,
        GetItemCount = function(id) return env.held[tostring(id)] or 0 end }
    env.C_TooltipInfo = { GetItemByID = function() return nil end }
    env.C_Container = { GetItemCooldown = function(id)
        env.asked[#env.asked + 1] = id
        return unpack(env.cooldown)
    end }
    env.GetMoney = function() return 1000000 end
    FM.InitializeSavedData()
    FM.Owned = function(key)
        local n = env.held[key] or 0
        return n, n, n, n
    end
    FM.InMail = function() return 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    if not FM.Deposit then FM.Deposit = function(_, n) return n or 1 end end
    FM.GetSettings().tablePicksDynamic = false
    FM.GetSettings().tablePicksFormula = "ppg"
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = { skill = skill, skillMax = 300, recipes = {
        ["Cured Rugged Hide"] = { id = 19047, itemId = tonumber(HIDE), learned = true,
            reagents = { { id = 8171, n = 1 }, { id = tonumber(REFINED), n = 1 } } } } } } }
    return FM, env, FM.R()
end

H.test("use crafts: the client's data has the Salt Shaker, its skill, its materials and its 71 h", function()
    local FM = Load(300)
    local n = 0
    for _ in pairs(FM.USE_CRAFTS) do n = n + 1 end
    H.eq(n, 1, "one use craft")
    H.same(FM.USE_CRAFTS[tonumber(SHAKER)], { name = "Salt Shaker", spell = USE, line = 165, skill = 250, cast = 25000,
        product = tonumber(REFINED), productName = "Refined Deeprock Salt", makes = 1,
        reagents = { { id = tonumber(SALT), n = 1, name = "Deeprock Salt" } } }, "the Salt Shaker")
    H.same({ FM.RecipeCooldownData(USE) }, { H71, nil, "s19566" }, "71 h of its own")
    H.eq(FM.CooldownLine({ spell = USE }), "Cooldown: 71 h", "its line")
end)

H.test("use crafts: a leatherworker of 250 has the Salt Shaker's craft, under 250 none", function()
    local FM = Load(250)
    local craft = FM.BuildSources().byKey[REFINED]
    H.eq(craft ~= nil and craft.learned, true, "a learned craft")
    H.same({ craft.recipe, craft.prof, craft.profName, craft.spell, craft.makes }, { "Refined Deeprock Salt (Salt Shaker)",
        "LW", "Leatherworking", USE, 1 }, "named after its product and its item")
    H.same(craft.reagents, { { key = SALT, n = 1, name = "Deeprock Salt" } }, "a Deeprock Salt")
    H.same(craft.tools, { "Salt Shaker" }, "its tool")
    H.same(craft.toolItems, { ["Salt Shaker"] = { tonumber(SHAKER) } }, "by its ID")
    H.eq(craft.stations, nil, "no station")
    H.eq(craft.useItem, SHAKER, "marked")
    -- no recipe: gray, no line; no profession window to open
    H.eq((FM.SkillUpLevel(craft)), FM.SKILL_UP_GRAY, "no skill-up")
    H.eq(FM.SkillUpText(craft), nil, "no skill-up line")
    local target, why = FM.CraftTarget({ crafts = true }, { key = REFINED, craft = craft })
    H.eq(target, nil, "nothing to open")
    H.eq(why, "made by using your Salt Shaker, not in the profession window", "and why")
    -- the names the client knows win
    FM.R().names[SHAKER], FM.R().names[REFINED] = "Salzstreuer", "Raffiniertes Tiefensteinsalz"
    craft = FM.BuildSources().byKey[REFINED]
    H.same({ craft.recipe, craft.tools[1] }, { "Raffiniertes Tiefensteinsalz (Salzstreuer)", "Salzstreuer" }, "in the client's language")
    H.same(craft.toolItems, { Salzstreuer = { tonumber(SHAKER) } }, "still by its ID")
    FM = Load(249)
    local sources = FM.BuildSources()
    H.eq(sources.byKey[REFINED], nil, "at 249: no row")
    H.eq(sources.byKey[HIDE] ~= nil, true, "the other recipes stay")
end)

H.test("use crafts: its Craft row has the profit; as a material the salt costs the AH's price", function()
    local FM, env = Load(300)
    FM.RunSliced = function(list, _, fn, done)
        for i, v in ipairs(list) do fn(v, i) end
        if done then done() end
    end
    local function Fp(unit) return ":" .. B(1000) .. ":" .. B(1000 * unit) .. ":3" end
    -- a Deeprock Salt 5s, a Refined one 90s, a Rugged Hide 10s, a Cured one 3g
    FM.R().last = { t = env.clock, fp = { [SALT] = Fp(500), [REFINED] = Fp(9000), ["8171"] = Fp(1000), [HIDE] = Fp(30000) } }
    FM.RequestPass("refresh")
    env.FlushTimers()
    H.eq(FM.trade.err, nil, "the pass ran through")
    local rows = {}
    for _, row in ipairs(FM.trade.crafts or {}) do rows[row.key] = row end
    local salt = rows[REFINED]
    H.eq(salt ~= nil, true, "a Craft row")
    H.eq(salt.cost, 500, "its material: a Deeprock Salt")
    H.eq(salt.profit > 8000 and salt.profit < 8500, true, "90s less the AH's cut and 5s")
    local part
    for _, m in ipairs(rows[HIDE].parts) do if m.key == REFINED then part = m end end
    H.same({ part.src, part.unit, part.craftAlt, part.noCraft }, { "ah", 9000 }, "the hide's salt: bought, no craft of it")
    -- its name on the row names the Salt Shaker, the hide's nothing
    FM.R().names[REFINED], FM.R().names[HIDE] = "Refined Deeprock Salt", "Cured Rugged Hide"
    H.eq(Plain(FM.TableNameCell(salt)):find("Refined Deeprock Salt (Salt Shaker)", 1, true), 1, "the row's name")
    H.eq(Plain(FM.TableNameCell(rows[HIDE])):find("(", 1, true), nil, "a recipe's name stays")
    H.eq(Plain(FM.TableNameCell({ key = REFINED, kind = "stock", row = salt })):find("(Salt", 1, true), nil,
        "a Stock pick crafts nothing: no item named")
end)

---------------------------------------------------------------- the plan

-- Four records, 6 hours apart, 27 units bought in each interval (as cooldowns_test.lua)
local function Records()
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3] = B(10000), B(50)
        f[9] = B(360)
        f[10], f[11] = B(27), B(3)
        f[22] = B(27)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- The plan of the salt's Craft row (a Refined one at 5g, a Deeprock Salt at 5s, the Salt Shaker at 1g or none on the AH)
local function Plan(FM, env, shakerOnAH)
    FM.R().items[REFINED] = { d = Records() }
    local craft = FM.BuildSources().byKey[REFINED]
    local sell = 50000
    local row = { key = REFINED, craft = craft, learned = true, sell = sell, usual = sell, cost = 500,
        profit = sell * 0.95 - 500, qty = 50, own = 0, sold12 = 43 / 2, parts = { { key = SALT, n = 1, unit = 500, src = "ah" } } }
    local ladders = { [REFINED] = { ladder = { { sell, 50 } }, qty = 50, own = 0 },
        [SALT] = { ladder = { { 500, 100000 } }, qty = 100000, own = 0 },
        [SHAKER] = shakerOnAH and { ladder = { { 10000, 3 } }, qty = 3, own = 0 } or nil }
    local out = { crafts = { row } }
    FM.ComputePicks(out, { view = { Get = function(key) return ladders[key] end }, sources = { profs = {} }, now = env.clock,
        nowMinutes = NOW_MINUTES }, function() end)
    env.FlushTimers()
    for _, p in ipairs(out.picks or {}) do
        if p.key == REFINED and not p.extra then return p, out end
    end
    return nil, out
end

local function Lines(pick, text)
    local found = {}
    for _, r in ipairs(pick and pick.reasons or {}) do
        if r[1] == "n" and Plain(r[2]):find(text, 1, true) then found[#found + 1] = { Plain(r[2]), r[3] } end
    end
    return found
end

H.test("use crafts: a plan makes one, with the Salt Shaker held; without one it buys one; on cooldown none", function()
    local FM, env = Load(300)
    env.held[SHAKER] = 1
    local with = Plan(FM, env, true)
    H.eq(with and with.kind, "craft", "a pick")
    H.eq(with.runs, 1, "one use, though the market would take more")
    H.same(Lines(with, "Salt Shaker"), {}, "held: no line")
    H.same(with.toolsToBuy or {}, {}, "held: nothing to buy")
    -- none held: one from the AH, once, in the pick's cost
    env.held[SHAKER] = nil
    local pick = Plan(FM, env, true)
    H.eq(pick and pick.runs, 1, "still one use")
    H.same(pick.toolsToBuy, { "Salt Shaker" }, "the plan buys one")
    H.same(Lines(pick, "Salt Shaker"), { { "Needs a Salt Shaker: you have none, one is in the plan (1g 00s).", ORANGE } }, "its line")
    H.eq(pick.invest - with.invest, 10000, "its price is in the pick")
    -- none on the AH either: said so
    H.eq(#Lines(Plan(FM, env, false), "Needs a Salt Shaker: you have none, and none is on the AH"), 1, "none anywhere")
    -- used an hour ago: no pick, the reason names the time left
    env.held[SHAKER] = 1
    FM.CooldownCast(USE, FM.PlayerName(), env.clock - 3600)
    local none, out = Plan(FM, env, true)
    H.eq(none, nil, "on cooldown: no pick")
    H.eq(out.pickWhy and out.pickWhy[REFINED] or "", "On cooldown: ready in 70 h", "why")
end)

---------------------------------------------------------------- the cooldown

local function Left(FM, env) return FM.CooldownLeft("s19566", FM.PlayerName(), env.clock) end

H.test("use crafts: the item's cooldown: running, none, on hold, the global cooldown, secret, before the computer's start", function()
    local FM, env = Load(300)
    local id = tonumber(SHAKER)
    local now = env.GetTime()
    env.cooldown = { now - 3600, H71, 1 }
    H.eq(FM.ItemCooldownLeft(id), H71 - 3600, "running")
    env.cooldown = { 0, 0, 1 }
    H.eq(FM.ItemCooldownLeft(id), false, "none")
    env.cooldown = { now - H71 - 5, H71, 1 }
    H.eq(FM.ItemCooldownLeft(id), false, "over")
    env.cooldown = { now - 3600, H71, 0 }
    H.eq(FM.ItemCooldownLeft(id), nil, "on hold: says nothing")
    env.cooldown = { now - 0.5, 1.5, 1 }
    H.eq(FM.ItemCooldownLeft(id), nil, "the global cooldown: says nothing")
    -- it began 10 h before the computer's last start: a time before 0, or 2^32 ms ahead of the clock
    env.cooldown = { now - 36000, H71, 1 }
    local before = FM.ItemCooldownLeft(id)
    env.cooldown = { now - 36000 + 4294967.296, H71, 1 }
    H.eq(math.abs(FM.ItemCooldownLeft(id) - before) < 0.01, true, "ahead of the clock: the same time left")
    env.cooldown = { now + 999999, H71, 1 }
    H.eq(FM.ItemCooldownLeft(id), nil, "a start that fits nothing: says nothing")
    env.cooldown = {}
    H.eq(FM.ItemCooldownLeft(id), nil, "no answer")
    local IsSecret = FM.IsSecret
    env.cooldown = { now - 3600, H71, 1 }
    FM.IsSecret = function(v) return v == H71 end
    H.eq(FM.ItemCooldownLeft(id), nil, "a secret duration")
    FM.IsSecret = IsSecret
    env.C_Container = { GetItemCooldown = function() error("no") end }
    H.eq(FM.ItemCooldownLeft(id), nil, "an error")
    env.C_Container = nil
    H.eq(FM.ItemCooldownLeft(id), nil, "no API")
end)

H.test("use crafts: the cooldown is set by the use and read from the item held, after login and after the use", function()
    local FM, env = Load(300)
    -- no Salt Shaker held: nothing asked, nothing saved
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    H.same(env.asked, {}, "none held: not asked")
    H.eq(Left(FM, env), 0, "ready")
    -- held, 20 h left of it
    env.held[SHAKER] = 1
    env.cooldown = { env.GetTime() - (H71 - 72000), H71, 1 }
    FM.UseCooldownRead()
    H.same(env.asked, { tonumber(SHAKER) }, "asked by its ID")
    H.eq(Left(FM, env), 72000, "saved like a recipe's")
    H.eq(select(3, FM.CraftCooldown(FM.BuildSources().byKey[REFINED], env.clock)), 72000, "the craft's")
    -- an answer that says nothing keeps it, "none" at a login too (FRV-640)
    env.cooldown = { env.GetTime(), 1.5, 1 }
    FM.UseCooldownRead()
    H.eq(Left(FM, env), 72000, "the global cooldown changes nothing")
    env.cooldown = { 0, 0, 1 }
    env.FireEvent("PLAYER_LOGIN")
    env.FlushTimers()
    H.eq(Left(FM, env), 72000, "none: the client does not know it yet")
    env.clock = env.clock + 72000
    H.eq(Left(FM, env), 0, "its time over: ready")
    -- the use: 71 h at once, also while the client still says none; another unit's use is not yours
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "party1", "Cast-1", USE)
    H.eq(Left(FM, env), 0, "another's use")
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", USE)
    H.eq(Left(FM, env), H71, "71 h")
    env.FlushTimers()
    H.eq(Left(FM, env), H71, "the read after it: none changes nothing")
    -- a patch made it shorter: the running answer after the use wins
    env.cooldown = { env.GetTime(), 3600, 1 }
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3", USE)
    env.FlushTimers()
    H.eq(Left(FM, env), 3600, "the item's own answer")
end)

H.test("use crafts: a running cooldown is found wherever it was missed, and ends by its time (FRV-640)", function()
    local FM, env = Load(300)
    env.held[SHAKER], env.held[SALT] = 1, 1
    local craft = FM.BuildSources().byKey[REFINED]
    local function Of() return select(3, FM.CraftCooldown(craft, env.clock)) end
    H.eq(Of(), 0, "nothing saved, none running: ready")
    -- the use was not seen: a plan that asks finds it
    env.cooldown = { env.GetTime() - 3600, H71, 1 }
    local GetTime = env.GetTime
    env.GetTime = function() return GetTime() + 10 end
    H.eq(Of(), H71 - 3610, "read when asked for")
    -- a profession window's read leaves it alone, also when the window should name the use
    env.C_TradeSkillUI = { GetRecipeCooldown = function() return 0 end }
    FM.CooldownWindowRead({ 19047, USE })
    H.eq(Of(), H71 - 3610, "the window says nothing of an item's use")
    -- the client tells of cooldowns: one read a burst
    FM.R().cooldowns = nil
    env.asked = {}
    env.FireEvent("BAG_UPDATE_COOLDOWN")
    env.FireEvent("BAG_UPDATE_COOLDOWN")
    env.FlushTimers()
    H.eq(#env.asked, 1, "one read")
    H.eq(Left(FM, env), H71 - 3610, "read at the event")
    -- another character's Salt Shaker is not asked of this one's bags
    env.GetTime = function() return GetTime() + 100 end
    env.asked = {}
    H.eq(select(3, FM.CraftCooldown({ spell = USE, char = "Otheralt" }, env.clock)), 0, "nothing saved of it")
    H.eq(#env.asked, 0, "not asked")
    H.eq(FM.CooldownEndText(46 * 3600, 0), "1 d 22 h left (ready on " .. os.date("%m/%d %H:%M", 46 * 3600) .. ")", "the tooltip's time left")
    H.eq(FM.CooldownEndText(1500, 0):match("^25 min left") ~= nil, true, "under an hour")
    H.eq(FM.CooldownEndText(48 * 3600, 0):match("^2 d left") ~= nil, true, "whole days")
end)

-- FRV-1227: the client tells of cooldowns with every global cooldown
H.test("use crafts: no cooldown is read during a fight, once at its end when something came meanwhile", function()
    local FM, env = Load(300)
    local fight = false
    env.InCombatLockdown = function() return fight end
    env.held[SHAKER] = 1
    -- a fight that nothing of it came in reads nothing
    env.FireEvent("PLAYER_REGEN_ENABLED")
    env.FlushTimers()
    H.eq(#env.asked, 0, "nothing came")
    -- an event right before a fight: its timer ends in it
    env.FireEvent("BAG_UPDATE_COOLDOWN")
    fight = true
    env.FlushTimers()
    for _ = 1, 20 do
        env.FireEvent("BAG_UPDATE_COOLDOWN")
        env.FlushTimers()
    end
    H.eq(#env.asked, 0, "none in the fight")
    -- the use in a fight sets its 71 h at once; the item's own answer waits too
    env.cooldown = { env.GetTime(), 3600, 1 }
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", USE)
    env.FlushTimers()
    H.eq(Left(FM, env), H71, "the use")
    H.eq(#env.asked, 0, "still none")
    fight = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    env.FlushTimers()
    H.eq(#env.asked, 1, "one read at its end")
    H.eq(Left(FM, env), 3600, "the same end as read outside of a fight")
    env.FireEvent("PLAYER_REGEN_ENABLED")
    env.FlushTimers()
    H.eq(#env.asked, 1, "the next fight had none")
    env.FireEvent("BAG_UPDATE_COOLDOWN")
    env.FlushTimers()
    H.eq(#env.asked, 2, "outside of one as before")
end)

---------------------------------------------------------------- the craft log

H.test("use crafts: the use is a batch of one in the craft log, an interrupted one is none", function()
    local FM, env, r = Load(300)
    r.buys = { string.format("%d,%s,2,1000,Tester", env.clock - 3600, SALT) }
    env.held = { [SHAKER] = 1, [SALT] = 2 }
    env.FireEvent("UNIT_SPELLCAST_START", "player", "Cast-1", USE)
    env.FireEvent("BAG_UPDATE_DELAYED")
    H.eq(#(r.crafts or {}), 0, "cast started and interrupted: nothing")
    env.FireEvent("UNIT_SPELLCAST_START", "player", "Cast-2", USE)
    env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", USE)
    env.held[SALT], env.held[REFINED] = 1, 1
    env.FireEvent("BAG_UPDATE_DELAYED")
    H.same(r.crafts, { string.format("%d,%s,1,1,Tester,%d,%s:1:500:2", env.clock, REFINED, USE, SALT) }, "one craft, its salt at 5s")
    -- another cast of yours, another's use: no batch
    env.FireEvent("UNIT_SPELLCAST_START", "player", "Cast-3", 2259)
    env.FireEvent("UNIT_SPELLCAST_START", "party1", "Cast-4", USE)
    H.eq(#r.crafts, 1, "nothing more")
end)

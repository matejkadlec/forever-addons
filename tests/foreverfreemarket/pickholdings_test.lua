-- ForeverFreeMarket trade/PickLinks.lua, trade/Picks.lua, trade/Sources.lua, trade/Crafts.lua, scan/Sniper.lua together, with real
-- bags, mailbox, purchase log, craft log and sniper (FRV-739): what a pick counts as yours is there.
-- Rules:
--   * a unit you hold counts once: bought for the pick or of your stock, for one pick, never for a second one
--   * units a pick set aside that are gone from your bags, bank and mail (sold, used by a craft that was not its own) are
--     bought again: its steps, its "still to buy", its Invest and the sniper say so, and no more once they are back
--   * the sniper raises its number by exactly what is gone, never by more than that, and lowers it when it is back
--   * crafts made for one pick (a hide the leggings cure for themselves) are no progress of the item's own pick
--   * nothing counts as gone while something of yours may not be read: the bags right after a login, a mailbox with more mail
--     than it showed, purchases from before the login nobody looked for
--   * a purchase counts once, on its way until an inbox list held its mail: also when the mailbox still shows the list of the
--     visit before, or the mail comes later than the look
--   * a plan whose frozen picks need more gold than you have says so, and is never called fitting
local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "scan/Worth.lua", "trade/Cost.lua", "trade/Sources.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Crafts.lua", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE, "scan/SearchQueue.lua", "scan/Sniper.lua" }
local B = F.Base36
local NOW_MINUTES = 400000
local G = 10000
-- Rugged Hide and Refined Deeprock Salt make 2 Cured Rugged Hide, which Devilsaur Leggings and a belt need
local RAW, SALT, CURED, LEGS, BELT = "8171", "15409", "15407", "15062", "15063"
local PRICE = { [RAW] = 5000, [SALT] = 3000, [CURED] = 20000, [LEGS] = 150000, [BELT] = 60000 }
local NAME = { [RAW] = "Rugged Hide", [SALT] = "Refined Deeprock Salt", [CURED] = "Cured Rugged Hide", [LEGS] = "Devilsaur Leggings",
    [BELT] = "Hide Belt" }
local CURE = { { RAW, 1 }, { SALT, 1 } }

local function Records()
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3] = B(10000), B(50)
        f[9] = B(360)
        f[10], f[11] = B(400), B(3)
        f[22] = B(400)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

local function Craft(key, makes, parts)
    local cost, list = 0, {}
    for i, part in ipairs(parts) do
        local unit = PRICE[part[1]]
        list[i] = { key = part[1], n = part[2], unit = unit, src = "ah" }
        if part.own then -- cured for it, two at a time
            unit = (PRICE[RAW] + PRICE[SALT]) / 2
            list[i] = { key = part[1], n = part[2], unit = unit, src = "craft", makes = 2, recipe = NAME[part[1]],
                parts = { { key = RAW, n = 1, unit = PRICE[RAW], src = "ah" }, { key = SALT, n = 1, unit = PRICE[SALT], src = "ah" } } }
        end
        cost = cost + part[2] * unit
    end
    cost = cost / makes
    return { key = key, craft = { makes = makes, prof = "lw", recipe = NAME[key], profName = "Leatherworking", skillNow = 300, spell = tonumber(key) },
        learned = true, sell = PRICE[key], usual = PRICE[key], cost = cost, profit = PRICE[key] * 0.95 - cost, qty = 50, own = 0,
        sold12 = 800, parts = list }
end

-- bags = { [key] = units }, crafts = the rows of the Craft tab, money = your gold, budget = what the plan may spend, picks = how
-- many it has at most
local function World(opt)
    local w = { bags = opt.bags or {}, inbox = {}, post = {} }
    w.bags["6948"] = 1 -- (the hearthstone: bags that are loaded)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    w.FM, w.env = FM, env
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetTime = function() return env.clock end
    env.GetMoney = function() return opt.money or 1000 * G end
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    env.InCombatLockdown = function() return false end
    env.SetOverrideBindingClick, env.ClearOverrideBindings = function() end, function() end
    env.C_Timer.NewTicker = function() return { Cancel = function() end } end
    local queue = {}
    env.C_Timer.After = function(delay, fn) queue[#queue + 1] = { at = env.clock + (tonumber(delay) or 0), fn = fn } end
    -- the clock goes on, and what waited for it runs in its order
    function w.Wait(seconds)
        local till = env.clock + (seconds or 0)
        for _ = 1, 100000 do
            local due
            for i, t in ipairs(queue) do
                if t.at <= till and (not due or t.at < queue[due].at) then due = i end
            end
            if not due then
                env.clock = till
                return
            end
            local t = table.remove(queue, due)
            env.clock = math.max(env.clock, t.at)
            t.fn()
        end
        error("timers without an end")
    end
    -- bags and mailbox as the client has them
    local slots = {}
    env.Enum = { BagIndex = { CharacterBankTab_1 = 6 } }
    env.C_Container = {
        GetContainerNumSlots = function(bag)
            if bag ~= 0 then return 0 end
            slots = {}
            for key, n in pairs(w.bags) do
                if n > 0 then slots[#slots + 1] = { itemID = tonumber(key), stackCount = n, isBound = false } end
            end
            table.sort(slots, function(a, b) return a.itemID < b.itemID end)
            return math.max(1, #slots)
        end,
        GetContainerItemInfo = function(bag, slot) return bag == 0 and slots[slot] or nil end,
    }
    env.C_Item = { GetItemCount = function(id) return w.bags[tostring(id)] or 0 end, GetItemMaxStackSizeByID = function() return 20 end }
    env.GetInboxNumItems = function() return #w.inbox, w.total or #w.inbox end
    -- (the days left stand still while the client keeps a list: they are of when the server sent it)
    env.GetInboxHeaderInfo = function(i) return nil, nil, "Auction House", "Auction won", 0, 0, w.inbox[i][3] or 29, 1 end
    env.GetInboxItem = function(i, a) if a == 1 then return "Item", tonumber(w.inbox[i][1]), nil, w.inbox[i][2] end end
    env.GetInboxInvoiceInfo, env.GetInboxText = function() end, function() end
    env.C_TradeSkillUI = { CraftRecipe = function() end, GetRecipeSchematic = function(spell)
        local recipe = ({ [CURED] = CURE, [LEGS] = { { CURED, 4 } }, [BELT] = { { CURED, 2 } } })[tostring(spell)]
        local list = {}
        for i, part in ipairs(recipe) do list[i] = { reagentType = 1, quantityRequired = part[2], reagents = { { itemID = tonumber(part[1]) } } } end
        return { outputItemID = spell, quantityMin = tostring(spell) == CURED and 2 or 1, reagentSlotSchematics = list }
    end }
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    env.IsShiftKeyDown = function() return false end
    -- the AH: one offer at a time
    local ah = { results = {}, started = {} }
    ah.GetNumCommoditySearchResults = function(id) return #(ah.results[id] or {}) end
    ah.GetCommoditySearchResultInfo = function(id, i) return ah.results[id][i] end
    ah.StartCommoditiesPurchase = function(_, qty) ah.started[#ah.started + 1] = qty end
    ah.ConfirmCommoditiesPurchase, ah.CancelCommoditiesPurchase = function() end, function() end
    env.C_AuctionHouse = ah
    FM.VendorUnit = function() return nil end
    FM.IsExcluded, FM.IsFavorite = function() return false end, function() return false end
    FM.ShowPriceGraph, FM.TrackTarget, FM.SuffixUnknown = function() end, function() end, function() return false end
    FM.LastPrice = function(key) return PRICE[key] end
    for key in pairs(PRICE) do FM.R().items[key], FM.R().names[key] = { d = Records() }, NAME[key] end
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tablePicksFormula = false, "ppg"
    s.tableInvestManual, s.tableInvestPctOn, s.tableInvestAmount, s.tableInvestPicks = true, false, opt.budget or 100 * G, opt.picks or 5
    s.tablePicksDiversity = false
    local rows = opt.crafts
    FM.sources = { profs = {}, byKey = {}, crafts = {}, vendors = {} }
    for _, row in ipairs(rows) do FM.sources.byKey[row.key] = row.craft end
    FM.Sources = function() return FM.sources end
    for _, b in ipairs(opt.before or {}) do FM.LogPurchase(b[1], b[2], b[2] * PRICE[b[1]]) end -- before this login
    env.clock = env.clock + 60
    env.FireEvent("PLAYER_LOGIN")
    FM.loginAt = env.clock
    w.Wait(60)
    env.FireEvent("BAG_UPDATE_DELAYED")
    w.Wait(5)
    FM.ahOpen, FM.snipeWindowShown = true, true
    FM.SnipeStart()

    local VIEW = { Get = function(key) return { ladder = { { PRICE[key], 100 } }, qty = 100, own = 0 } end }
    local busy, moment = FM.TradeBusy, FM.PlanMoment
    function w.Plan()
        local out, start = { crafts = rows }, env.clock
        FM.TradeBusy, FM.PlanMoment = function() return true end, function() return start end
        local frozen, _
        frozen, _, out.pickSpent = FM.KeptFrozenPicks()
        FM.ComputePicks(out, { view = VIEW, sources = FM.sources, now = start, nowMinutes = math.floor((start - FM.EPOCH) / 60),
            frozen = frozen, set = FM.KeptSetPicks() }, function() out.done = true end)
        w.Wait(0)
        FM.TradeBusy, FM.PlanMoment = busy, moment
        H.eq(out.done, true, "the pass finished")
        out.t, out.pickAt, out.pickT = env.clock, env.clock, env.clock
        FM.trade = out
        FM.R().last = { t = env.clock, fp = {} }
        FM.SnipeFollowPlan(out.picks, out.pickAt)
        w.Wait(60)
        return out
    end
    local replan, picksNow = FM.ReplanPicks, FM.PicksNow
    FM.ReplanPicks = function(edited, v, extra, place) return replan(edited, v or VIEW, extra, place) end
    FM.PicksNow = function(trade, v) return picksNow(trade, v or VIEW) end
    function w.Pick(key)
        for _, p in ipairs(FM.trade.picks) do if p.key == key then return p end end
    end
    function w.Steps(key) return (FM.PickStepsText(w.Pick(key)):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    function w.Left(key, item)
        for _, b in ipairs(FM.PickBuysLeft(w.Pick(key))) do if b.key == item then return b.ah end end
        return 0
    end
    -- the plan cell of a material in a pick's tooltip
    function w.Material(key, item)
        local lines, pick = {}, w.Pick(key)
        FM.TipTextWidth = function() return 0 end
        FM.TipMaterials({ AddLine = function(_, text) lines[#lines + 1] = text end }, pick.row, pick)
        for _, text in ipairs(lines) do
            if text:find(NAME[item], 1, true) then
                return (text:gsub("|T.-|t", "\t"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")):match("([^\t]+)$")
            end
        end
    end
    -- the bags change, and the AddOn's settled look follows
    function w.Bags(changes)
        for key, d in pairs(changes) do
            w.bags[key] = (w.bags[key] or 0) + d
            assert(w.bags[key] >= 0, "more taken out than there is of " .. key)
        end
        env.FireEvent("BAG_UPDATE_DELAYED")
        w.Wait(5)
    end
    -- the server sends the list of what waits in the mailbox
    function w.NewList()
        for _, m in ipairs(w.post) do w.inbox[#w.inbox + 1] = m end
        for _, m in ipairs(w.inbox) do
            m.sent = m.sent or env.clock
            m[3] = 30 - (env.clock - m.sent) / 86400
        end
        w.post = {}
        env.FireEvent("MAIL_INBOX_UPDATE")
    end
    -- the newest `n` mails of the list the client holds are taken out
    function w.Take(n)
        for _ = 1, n do
            local m = table.remove(w.inbox)
            w.bags[m[1]] = (w.bags[m[1]] or 0) + m[2]
        end
        env.FireEvent("BAG_UPDATE_DELAYED")
        env.FireEvent("MAIL_INBOX_UPDATE")
    end
    -- what waits at the mailbox is taken out
    function w.Collect()
        env.FireEvent("MAIL_SHOW")
        w.NewList()
        w.Take(#w.inbox)
        w.Wait(5)
        env.FireEvent("MAIL_CLOSED")
    end
    function w.Hand(key, n)
        FM.LogPurchase(key, n, n * PRICE[key])
        FM.SnipeFollowShown(key)
        w.post[#w.post + 1] = { key, n, sent = env.clock }
        w.Wait(5)
    end
    -- `times` crafts of a recipe, as the client tells of them
    function w.Make(key, times, parts)
        env.C_TradeSkillUI.CraftRecipe(tonumber(key), times)
        for _ = 1, times do
            w.Wait(3)
            for _, part in ipairs(parts) do w.bags[part[1]] = w.bags[part[1]] - part[2] end
            w.bags[key] = (w.bags[key] or 0) + (key == CURED and 2 or 1)
            env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-1", tonumber(key))
            env.FireEvent("BAG_UPDATE_DELAYED")
        end
        w.Wait(40)
    end
    -- Shift+click on a pick
    function w.Click(key)
        env.IsShiftKeyDown = function() return true end
        FM.TableRowClick({ row = w.Pick(key) }, "LeftButton")
        env.IsShiftKeyDown = function() return false end
    end
    -- the sniper meets an offer; returns the units it bought
    function w.Offer(key, n)
        local id, before = tonumber(key), #ah.started
        w.Wait(11)
        ah.results[id] = { { unitPrice = PRICE[key] - 100, quantity = n, numOwnerItems = 0 } }
        env.FireEvent("COMMODITY_SEARCH_RESULTS_UPDATED", id)
        FM.SnipeBuyClick()
        ah.results[id] = {}
        if #ah.started == before then return 0 end
        local qty = ah.started[#ah.started]
        env.FireEvent("COMMODITY_PRICE_UPDATED", PRICE[key] - 100, (PRICE[key] - 100) * qty)
        env.FireEvent("COMMODITY_PURCHASE_SUCCEEDED")
        w.post[#w.post + 1] = { key, qty, sent = env.clock }
        w.Wait(5)
        return qty
    end
    -- { bought, its number, left to buy } of a sniped item, nil when it is not in the list
    function w.Sniped(key)
        if not FM.IsSniped(key) then return nil end
        local state = FM.SnipeItemState(key)
        return { state.got, state.n, state.left }
    end
    w.Plan()
    return w
end

local function Cured() return Craft(CURED, 2, CURE) end

H.test("holdings: the maintainer's scene: 2 hides set aside are gone, the 1 the sniper bought is there: 1 of 3, 2 more to buy", function()
    local w = World({ bags = { [RAW] = 2 }, crafts = { Cured() } })
    local FM = w.FM
    H.same({ FM.SetPickAmount(CURED, 6) }, { true }, "3 crafts")
    H.eq(w.Steps(CURED):match("^Use[^>]*"), "Use 2 Rugged Hide from your bags  ", "2 of the 3 hides are in the bags")
    w.Click(CURED) -- the pick is accepted, its 1 hide and 3 salt sniped
    H.same(w.Sniped(RAW), { 0, 1, 1 }, "the sniper buys 1")
    H.same({ w.Offer(RAW, 5), w.Offer(SALT, 5) }, { 1, 3 }, "it buys them")
    w.Collect()
    H.same({ w.bags[RAW], w.Left(CURED, RAW), w.Sniped(RAW) }, { 3, 0, { 1, 1, 0 } }, "all 3 there, done")
    H.eq(w.Material(CURED, RAW), "your 2, bought 1", "the bought one is none of yours")
    -- the two set aside go (sold, used): 1 is left, and that one was bought
    w.Bags({ [RAW] = -2 })
    H.eq(w.Left(CURED, RAW), 2, "2 more to buy")
    H.same(w.Sniped(RAW), { 1, 3, 2 }, "the sniper buys 2 more, not \"1 / 1, done\"")
    H.eq(w.Steps(CURED), "Frozen: buy 2 more Rugged Hide up to 50s 00c  >  make 6  >  list at 2g 00s for 8h",
        "none of yours to use: the 1 there is the one bought")
    H.eq(w.Material(CURED, RAW), "bought 1, buy 2 more up to 50s 00c", "the tooltip's line")
    local done, target, left = FM.PickProgress(w.Pick(CURED))
    H.same({ done, target, left, FM.PickRunsLeft(w.Pick(CURED)) }, { 0, 6, 6, 3 }, "3 crafts left, none made")
    -- one craft with the hide that is there: still 2 short
    w.Make(CURED, 1, CURE)
    H.same({ FM.PickMakeText(w.Pick(CURED)), w.Left(CURED, RAW), w.Sniped(RAW) }, { "2 / 6 (2 crafts left)", 2, { 1, 3, 2 } }, "a craft later")
    H.eq(w.Offer(RAW, 5), 2, "the sniper buys the 2")
    w.Collect()
    H.same({ w.Left(CURED, RAW), w.Sniped(RAW) }, { 0, { 3, 3, 0 } }, "done")
    w.Make(CURED, 2, CURE)
    H.same({ FM.PickMakeText(w.Pick(CURED)), w.bags[RAW], w.bags[CURED] }, { "6 / 6, done", 0, 6 }, "all made, nothing over")
end)

H.test("holdings: the sniper follows the bags both ways, by exactly what went or came", function()
    local w = World({ bags = { [RAW] = 3, [SALT] = 10 }, crafts = { Cured() } })
    local FM = w.FM
    H.same({ FM.SetPickAmount(CURED, 8) }, { true }, "4 crafts")
    w.Click(CURED)
    H.same(w.Sniped(RAW), { 0, 1, 1 }, "1 to buy beside the 3 you hold")
    w.Bags({ [RAW] = -1 })
    H.same({ w.Sniped(RAW), w.Left(CURED, RAW) }, { { 0, 2, 2 }, 2 }, "one sold")
    w.Bags({ [RAW] = -2 })
    H.same({ w.Sniped(RAW), w.Left(CURED, RAW) }, { { 0, 4, 4 }, 4 }, "all sold")
    w.Bags({ [RAW] = 2 })
    H.same({ w.Sniped(RAW), w.Left(CURED, RAW) }, { { 0, 2, 2 }, 2 }, "two are back")
    w.Bags({ [RAW] = -2 })
    H.same(w.Sniped(RAW), { 0, 4, 4 }, "and gone again: no more than before")
    w.Bags({ [RAW] = 9 })
    H.same(w.Sniped(RAW), { 0, 1, 1 }, "more than its plan set aside: its own purchase stays")
    w.Bags({ [RAW] = -9 })
    H.eq(w.Offer(RAW, 3), 3, "the sniper buys 3 of the 4")
    w.Collect()
    H.same({ w.Sniped(RAW), w.Left(CURED, RAW) }, { { 3, 4, 1 }, 1 }, "1 left")
    w.Bags({ [RAW] = -1 })
    H.same({ w.Sniped(RAW), w.Left(CURED, RAW) }, { { 3, 5, 2 }, 2 }, "one of those sold")
    w.Hand(RAW, 2)
    H.same({ w.Sniped(RAW), w.Left(CURED, RAW) }, { { 3, 3, 0 }, 0 }, "bought by hand: the sniper stops")
end)

H.test("holdings: a purchase counts once, on its way, in the mailbox and in the bags", function()
    local w = World({ bags = { [SALT] = 10 }, crafts = { Cured() } })
    local FM = w.FM
    H.same({ FM.SetPickAmount(CURED, 6) }, { true }, "3 crafts")
    w.Click(CURED)
    local seen = {}
    local function See() seen[#seen + 1] = w.Left(CURED, RAW) .. "/" .. w.Sniped(RAW)[3] end
    w.Offer(RAW, 2)
    See() -- on its way
    for _, m in ipairs(w.post) do w.inbox[#w.inbox + 1] = m end
    w.env.FireEvent("MAIL_SHOW")
    w.env.FireEvent("MAIL_INBOX_UPDATE")
    w.Wait(5)
    See() -- in the mailbox
    w.Collect()
    See()
    H.same(seen, { "1/1", "1/1", "1/1" }, "1 of 3 left throughout")
    H.eq(#FM.PickLost(w.Pick(CURED)), 0, "nothing is gone")
end)

H.test("holdings: two picks that need the same item from your bags share what is there", function()
    local w = World({ bags = { [CURED] = 5 }, crafts = { Craft(LEGS, 1, { { CURED, 4 } }), Craft(BELT, 1, { { CURED, 2 } }) } })
    local FM = w.FM
    FM.SetPickAmount(LEGS, 1)
    FM.SetPickAmount(BELT, 1)
    local first, second = FM.trade.picks[1].key, FM.trade.picks[2].key
    local needs = { [LEGS] = 4, [BELT] = 2 }
    local function Held(key)
        local t = w.Pick(key).took
        return t and t.stock and t.stock[CURED] or 0
    end
    H.eq(Held(LEGS) + Held(BELT), 5, "5 set aside, none twice")
    H.eq(w.Left(LEGS, CURED) + w.Left(BELT, CURED), 1, "1 to buy")
    FM.FreezePick(first)
    w.Bags({ [CURED] = -1 }) -- one is gone
    H.same({ w.Left(first, CURED), w.Left(second, CURED) }, { needs[first] - Held(first), needs[second] - Held(second) + 1 },
        "the frozen one keeps what it set aside, the other one misses it")
    w.Bags({ [CURED] = -1 })
    H.eq(w.Left(LEGS, CURED) + w.Left(BELT, CURED), 3, "3 there, 6 needed")
    w.Plan()
    H.eq(w.Left(LEGS, CURED) + w.Left(BELT, CURED), 3, "a new plan says the same")
end)

H.test("holdings: hides cured for the leggings are no progress of the hides' own pick, and it buys what they took", function()
    local legs = Craft(LEGS, 1, { { CURED, 4, own = true } })
    local w = World({ bags = { [RAW] = 2, [SALT] = 20 }, crafts = { legs, Cured() } })
    local FM = w.FM
    FM.SetPickAmount(LEGS, 1)
    FM.SetPickAmount(CURED, 6)
    local hides, pants = w.Pick(CURED), w.Pick(LEGS)
    H.eq((hides.extra or pants.extra) or false, false, "(both are picks of the plan)")
    -- the leggings are accepted, then 2 crafts for them
    FM.FreezePick(LEGS)
    local before = w.Left(LEGS, RAW) + w.Left(CURED, RAW)
    H.eq(before, 3, "5 crafts of hides, 2 raw ones there")
    w.Make(CURED, 2, CURE)
    H.eq(FM.PickProgress(w.Pick(CURED)), 0, "none of the hides' pick is made")
    H.eq(w.Pick(CURED).frozen or false, false, "nor accepted")
    H.eq(w.Left(LEGS, RAW) + w.Left(CURED, RAW), 3, "3 more raw hides for its 3 crafts")
    w.Make(LEGS, 1, { { CURED, 4 } })
    H.eq(FM.PickDone(w.Pick(LEGS)), true, "the leggings are done")
    H.same({ FM.PickMakeText(w.Pick(CURED)), w.Left(CURED, RAW) }, { "0 / 6 (3 crafts)", 3 }, "the hides' pick as before")
end)

H.test("holdings: hides cured for the leggings do not accept the hides' pick that is out of scope", function()
    local legs = Craft(LEGS, 1, { { CURED, 4, own = true } })
    local w = World({ bags = { [RAW] = 2, [SALT] = 20 }, crafts = { legs, Cured() }, picks = 1 })
    local FM = w.FM
    if w.Pick(LEGS).extra then FM.SetPickAmount(LEGS, 1) end
    H.same({ w.Pick(LEGS).extra or false, w.Pick(CURED).extra or false }, { false, true }, "(the leggings are the plan's one pick)")
    w.Make(CURED, 1, CURE)
    H.same({ w.Pick(CURED).frozen or false, FM.PickProgress(w.Pick(CURED)) }, { false, 0, w.Pick(CURED).target, w.Pick(CURED).target },
        "not accepted, nothing made of it")
    H.eq(w.Pick(CURED).extra, true, "still out of scope")
end)

H.test("holdings: an amount edit and a new plan take no unit a frozen pick set aside or crafted for itself", function()
    local legs = Craft(LEGS, 1, { { CURED, 4, own = true } })
    local w = World({ bags = { [RAW] = 10, [SALT] = 20 }, crafts = { legs, Craft(BELT, 1, { { CURED, 2 } }) } })
    local FM = w.FM
    FM.SetPickAmount(LEGS, 1)
    FM.SetPickAmount(BELT, 1)
    FM.FreezePick(LEGS)
    w.Make(CURED, 2, CURE) -- 4 hides for the leggings
    H.same({ w.bags[CURED], w.Left(BELT, CURED) }, { 4, 2 }, "the belt buys its own 2")
    FM.SetPickAmount(BELT, 2)
    H.eq(w.Left(BELT, CURED), 4, "also after an edit")
    w.Plan()
    H.eq(w.Left(BELT, CURED), 2 * w.Pick(BELT).made, "and after a new plan: " .. w.Steps(BELT))
    H.eq(w.Steps(BELT):find("from your bags", 1, true), nil, w.Steps(BELT))
    w.Make(LEGS, 1, { { CURED, 4 } })
    H.eq(FM.PickDone(w.Pick(LEGS)), true, "the leggings got them")
end)

H.test("holdings: nothing counts as gone while something of yours may not be read", function()
    local w = World({ bags = { [RAW] = 3, [SALT] = 10 }, crafts = { Cured() } })
    local FM, bags = w.FM, w.bags
    FM.SetPickAmount(CURED, 6)
    w.Click(CURED)
    FM.FreezePick(CURED)
    H.eq(w.Left(CURED, RAW), 0, "all there")
    -- right after a login the bags read empty
    for key in pairs(bags) do bags[key] = 0 end
    w.env.FireEvent("BAG_UPDATE_DELAYED")
    w.Wait(5)
    H.eq(w.Left(CURED, RAW), 0, "bags that are not loaded")
    bags["6948"], bags[SALT] = 1, 10
    w.env.FireEvent("BAG_UPDATE_DELAYED")
    w.Wait(5)
    H.eq(w.Left(CURED, RAW), 3, "loaded, without them")
    -- a mailbox that holds more mail than it shows
    w.inbox, w.total = { { SALT, 1 } }, 90
    w.env.FireEvent("MAIL_SHOW")
    w.env.FireEvent("MAIL_INBOX_UPDATE")
    w.Wait(5)
    H.eq(w.Left(CURED, RAW), 0, "they may wait behind the mails it shows")
    w.total = nil
    w.env.FireEvent("MAIL_INBOX_UPDATE")
    w.Wait(5)
    H.eq(w.Left(CURED, RAW), 3, "it shows all: they are not there")
end)

H.test("holdings: a mailbox opened again soon shows the list of before: what you bought meanwhile is not gone", function()
    for _, takes in ipairs({ 1, 2 }) do
        local w = World({ bags = { [SALT] = 10 }, crafts = { Cured() } })
        local FM = w.FM
        H.same({ FM.SetPickAmount(CURED, 6) }, { true }, "3 crafts")
        w.Click(CURED)
        -- a visit that leaves 2 mails in the mailbox
        w.post = { { "2589", 5 }, { "2589", 5 } }
        w.env.FireEvent("MAIL_SHOW")
        w.NewList()
        w.Wait(5)
        w.env.FireEvent("MAIL_CLOSED")
        H.eq(w.Offer(RAW, 5), 3, "the sniper buys the 3 hides")
        w.env.FireEvent("MAIL_SHOW") -- (no new list yet: the client may ask for one only every so often)
        w.Take(takes)
        w.Wait(5)
        H.same({ w.Left(CURED, RAW), w.Sniped(RAW), (FM.InMail(RAW)) }, { 0, { 3, 3, 0 }, 3 }, takes .. " taken: the 3 are on their way")
        w.env.FireEvent("MAIL_CLOSED")
        w.Wait(600)
        w.Bags({ [SALT] = -8 })
        H.same({ w.Left(CURED, RAW), w.Left(CURED, SALT) }, { 0, 1 }, "also later; salt that is gone is bought again")
        w.Collect()
        H.same({ w.bags[RAW], w.Left(CURED, RAW), (FM.InMail(RAW)) }, { 3, 0, 0 }, "the new list had them")
        w.Bags({ [RAW] = -1 })
        H.same({ w.Left(CURED, RAW), w.Sniped(RAW) }, { 1, { 3, 4, 1 } }, "and what goes now is gone")
    end
end)

H.test("holdings: the mail of a purchase that is not there yet when the mailbox is read", function()
    local w = World({ bags = { [SALT] = 10 }, crafts = { Cured() } })
    local FM = w.FM
    FM.SetPickAmount(CURED, 6)
    w.Click(CURED)
    H.eq(w.Offer(RAW, 5), 3, "bought")
    local post = w.post
    w.post = {}
    w.Collect() -- a new list, without it
    H.same({ w.Left(CURED, RAW), (FM.InMail(RAW)) }, { 0, 3 }, "on its way")
    local readAt = FM.mailboxReadAt
    FM.mailboxReadAt = nil -- (a new session has only what is saved)
    H.eq((FM.InMail(RAW)), 3, "also after a /reload")
    FM.mailboxReadAt = readAt
    w.Plan()
    H.eq(w.Left(CURED, RAW), 0, "a new plan buys none of them again")
    w.post = post
    w.Collect()
    H.same({ w.Left(CURED, RAW), (FM.InMail(RAW)), w.bags[RAW] }, { 0, 0, 3 }, "there")
    FM.mailboxReadAt = nil
    H.eq((FM.InMail(RAW)), 0, "counted once after a /reload too")
    FM.mailboxReadAt = readAt
    -- a list of more than a minute later without it says that it is gone
    H.eq(w.Offer(RAW, 5), 0, "nothing more to buy")
    w.Hand(RAW, 2)
    w.post = { { "2589", 1 } }
    w.Wait(120)
    w.Bags({ [RAW] = -3 })
    H.eq(w.Left(CURED, RAW), 1, "2 of the 3 wait in the mail")
    w.Collect()
    H.same({ w.Left(CURED, RAW), (FM.InMail(RAW)) }, { 3, 0 }, "they do not")
end)

H.test("holdings: which mail is a purchase's: not older units of the item, not an expired auction, one mail or several", function()
    for name, case in pairs({
        ["3 bought minutes ago wait, the mail of the 2 is not there yet"] = { old = 3, coming = 2 },
        ["2 bought minutes ago wait, the mail of the 2 is not there yet"] = { old = 2, coming = 2 },
        ["an auction of 3 hides just expired, the mail of the 2 is not there yet"] = { other = 3, coming = 2 },
        ["the mail of the 2 is there"] = { old = 3, mails = { 2 }, coming = 0 },
        ["the 2 came in two mails"] = { old = 3, mails = { 1, 1 }, coming = 0 },
        ["the first of two purchases is there"] = { mails = { 2 }, more = 2, coming = 2 },
        ["both are there"] = { mails = { 2, 2 }, more = 2, coming = 0 },
    }) do
        local w = World({ bags = { [SALT] = 10 }, crafts = { Cured() } })
        local FM = w.FM
        if case.old then w.Hand(RAW, case.old) end
        w.Wait(300)
        FM.LogPurchase(RAW, 2, 2 * PRICE[RAW])
        for _, n in ipairs(case.mails or {}) do w.post[#w.post + 1] = { RAW, n, sent = w.env.clock } end
        w.Wait(3)
        if case.more then FM.LogPurchase(RAW, case.more, case.more * PRICE[RAW]) end
        w.Wait(2)
        if case.other then w.post[#w.post + 1] = { RAW, case.other } end
        local held = 0
        for _, m in ipairs(w.post) do held = held + m[2] end
        w.env.FireEvent("MAIL_SHOW")
        w.NewList()
        w.Wait(5)
        H.same({ FM.InMail(RAW) }, { held + case.coming, held + case.coming, held }, name)
        -- taking them out one after the other changes nothing of it
        for left = #w.inbox - 1, 0, -1 do
            w.Take(1)
            w.Wait(5)
            H.eq((FM.Owned(RAW)) + (FM.InMail(RAW)), held + case.coming, name .. ", " .. left .. " mails left")
        end
        w.env.FireEvent("MAIL_CLOSED")
    end
end)

H.test("holdings: a mail whose items the client tells a moment after the list counts once", function()
    local w = World({ bags = { [SALT] = 10 }, crafts = { Cured() } })
    local FM, env = w.FM, w.env
    w.Hand(RAW, 2)
    env.FireEvent("MAIL_SHOW")
    local item = env.GetInboxItem
    env.GetInboxItem = function() end
    w.NewList()
    env.GetInboxItem = item
    w.Wait(5)
    H.same({ FM.InMail(RAW) }, { 2, 2, 2 }, "in the mailbox, no more on its way")
end)

H.test("holdings: an item on its way is not crafted again by the pick that makes it itself, nor its materials bought again", function()
    local w = World({ bags = {}, crafts = { Craft(LEGS, 1, { { CURED, 4, own = true } }), Craft(BELT, 1, { { CURED, 2 } }) } })
    local FM = w.FM
    FM.SetPickAmount(LEGS, 1)
    FM.SetPickAmount(BELT, 1)
    w.Click(LEGS)
    w.Click(BELT)
    H.same({ w.Offer(RAW, 5), w.Offer(SALT, 5) }, { 2, 2 }, "what the leggings need")
    -- a visit that leaves mail in the mailbox
    w.post[#w.post + 1] = { "2589", 5 }
    w.env.FireEvent("MAIL_SHOW")
    w.NewList()
    for i = #w.inbox, 1, -1 do
        if w.inbox[i][1] == "2589" then table.insert(w.inbox, 1, table.remove(w.inbox, i)) break end
    end
    w.Take(2)
    w.Wait(5)
    w.env.FireEvent("MAIL_CLOSED")
    w.Make(CURED, 2, CURE)
    H.same({ w.bags[RAW], w.bags[CURED], w.Left(LEGS, RAW), w.Left(LEGS, SALT) }, { 0, 4, 0, 0 }, "the leggings' hides are cured")
    H.eq(w.Offer(CURED, 5), 2, "the belt's are bought")
    w.env.FireEvent("MAIL_SHOW") -- the list of before
    w.env.FireEvent("MAIL_INBOX_UPDATE")
    w.Wait(5)
    H.same({ w.Left(LEGS, RAW), w.Left(LEGS, SALT), w.Left(BELT, CURED) }, { 0, 0, 0 }, "nothing to buy again")
    H.same({ w.Sniped(RAW), w.Sniped(SALT), w.Sniped(CURED) }, { { 2, 2, 0 }, { 2, 2, 0 }, { 2, 2, 0 } }, "the sniper is done")
    w.env.FireEvent("MAIL_CLOSED")
end)

H.test("holdings: a material the plan took wholly from your bags is bought again at a price the tooltip names", function()
    local w = World({ bags = { [RAW] = 3, [SALT] = 10 }, crafts = { Cured() } })
    local FM = w.FM
    FM.SetPickAmount(CURED, 6)
    FM.FreezePick(CURED)
    H.eq(w.Material(CURED, RAW), "your 3", "none bought")
    w.Bags({ [RAW] = -3 })
    H.eq(w.Steps(CURED):match("buy [^>]*Rugged Hide[^>]*"), "buy 3 Rugged Hide up to 1g 00s  ", "the steps: what it costs on average")
    H.eq(w.Material(CURED, RAW), "buy 3 up to 1g 00s", "at the AH")
    FM.VendorUnit = function(key) if key == RAW then return 400 end end
    FM.LinksStale()
    H.eq(w.Material(CURED, RAW), "buy 3 at 4s 00c", "from a vendor")
end)

H.test("holdings: after a login with purchases nobody looked for in the mailbox nothing counts as gone", function()
    local w = World({ bags = { [RAW] = 3, [SALT] = 10 }, crafts = { Cured() }, before = { { RAW, 2 } } })
    w.FM.SetPickAmount(CURED, 6)
    w.FM.FreezePick(CURED)
    H.eq(w.FM.StockKnown(), false, "2 hides may wait in the mailbox")
    w.Bags({ [RAW] = -3 })
    H.eq(w.Left(CURED, RAW), 0, "nothing gone yet")
    w.Collect() -- the mailbox is empty
    H.same({ w.FM.StockKnown(), w.Left(CURED, RAW) }, { true, 3 }, "looked at: they are")
end)

H.test("holdings: buying what is gone is for the pick that misses it, and accepts it", function()
    local w = World({ bags = { [RAW] = 6, [SALT] = 20 }, crafts = { Cured(), Craft(BELT, 1, { { CURED, 2 } }) } })
    local FM = w.FM
    FM.SetPickAmount(CURED, 6)
    FM.SetPickAmount(BELT, 1)
    H.eq(w.Left(CURED, RAW), 0, "the plan buys no raw hide")
    H.same({ w.Pick(CURED).frozen or false, w.Pick(BELT).frozen or false }, { false, false }, "none accepted")
    w.Bags({ [RAW] = -4 })
    H.eq(w.Left(CURED, RAW), 1, "1 of its 3 is gone")
    w.Hand(RAW, 1)
    H.same({ w.Left(CURED, RAW), w.Pick(CURED).frozen or false, w.Pick(BELT).frozen or false }, { 0, true, false }, "bought for the hides' pick")
    w.Collect()
    H.eq(w.Left(CURED, RAW), 0, "and there")
    H.eq(w.Material(CURED, RAW), "your 3", "all 3 are there, none counted twice")
end)

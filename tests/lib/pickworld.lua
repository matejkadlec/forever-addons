-- A plan of craft picks with real bags, mailbox, purchase log, vendor log, craft log and Auction House, for the tests of what
-- a pick has of its materials, how far its amount goes and what to do next (FRV-1211, FRV-1213): the maintainer's case, 10
-- Barbaric Bracers whose plan cures 3 of the 20 Cured Heavy Hide itself, with 9 Salt from Edna Mullby.
-- The AH is the shared test AH (test_ah.lua, ah_sniper.lua); a search of an item answers with w.list, the plan's snapshot has
-- the listings of the moment w.Plan ran.
--
--   local w = W.World({ bags = { [W.LEATHER] = 80 }, amount = 10 })    options: bags, amount (your number), list = { [key] =
--                              { { price, units }, ... } }, rows = the rows of the Craft tab, budget, picks, money, profit = copper a pick has to earn
--   w.Plan()                   a new plan of the listings now; w.Pick(key) a pick of it
--   w.Buy(key, n, price)       n bought at the AH by hand: on their way, w.Collect() takes them out of the mailbox
--   w.Vendor(key, n)           n bought at the vendor, in the bags at once
--   w.Make(key, times)         crafts, as the client tells of them
--   w.Bags({ [key] = d })      units come or go
--   w.Search(key, { { price, units }, ... })     the AH lists these now, and a search of the item is answered
local H = require("harness")
local AH = require("test_ah")
local Sn = require("ah_sniper")
local F = require("fixtures")

local W = {}
W.FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Search.lua", "scan/Ledger.lua",
    "scan/Vendor.lua", "scan/Worth.lua", "trade/Cost.lua", "trade/sources/", "trade/Places.lua", "trade/Week.lua", "trade/calc/", "trade/Crafts.lua",
    "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/Buy.lua", H.MARKET_TABLE, "ui/CraftQueue.lua", "scan/SearchQueue.lua",
    "scan/sniper/" }
W.LEATHER, W.CURED, W.HIDE, W.SALT, W.PEARL, W.RAPTOR, W.FANG, W.BRACERS = "4234", "4236", "4235", "4289", "5498", "4461", "5637", "18948"
W.OTHER, W.NOW = "4304", 400000
local G = 10000
W.PRICE = { [W.LEATHER] = 359, [W.CURED] = 1900, [W.HIDE] = 1000, [W.SALT] = 45, [W.PEARL] = 202, [W.RAPTOR] = 205, [W.FANG] = 125,
    [W.BRACERS] = 15000, [W.OTHER] = 9000 }
W.NAME = { [W.LEATHER] = "Heavy Leather", [W.CURED] = "Cured Heavy Hide", [W.HIDE] = "Heavy Hide", [W.SALT] = "Salt",
    [W.PEARL] = "Small Lustrous Pearl", [W.RAPTOR] = "Raptor Hide", [W.FANG] = "Large Fang", [W.BRACERS] = "Barbaric Bracers",
    [W.OTHER] = "Hide Belt" }
-- what a craft takes
W.RECIPE = { [W.CURED] = { { W.HIDE, 1 }, { W.SALT, 3 } },
    [W.BRACERS] = { { W.LEATHER, 8 }, { W.CURED, 2 }, { W.PEARL, 4 }, { W.RAPTOR, 1 }, { W.FANG, 4 } }, [W.OTHER] = { { W.LEATHER, 6 } } }
W.EDNA = { id = 1, npc = "Edna Mullby", where = "Edna Mullby, Trade District, Stormwind City (64.0, 71.0)", sub = "Trade District",
    mapID = 1453, x = 64, y = 71, unit = 45, by = "Tester" }
local MAPS = { [1415] = { name = "Eastern Kingdoms", mapType = 2, parentMapID = 947 },
    [1453] = { name = "Stormwind City", mapType = 3, parentMapID = 1415 } }
local B = F.Base36

local function Records(price)
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(W.NOW - i * 360)
        f[2], f[3] = B(price), B(50)
        f[9] = B(360)
        f[10], f[11] = B(400), B(3)
        f[22] = B(400)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- A row of the Craft tab: its materials at their prices, one that has a recipe crafted when own names it
function W.Row(key, own, makes)
    local cost, parts = 0, {}
    makes = makes or 1
    for i, part in ipairs(W.RECIPE[key]) do
        local unit = W.PRICE[part[1]]
        parts[i] = { key = part[1], n = part[2], unit = unit, src = part[1] == W.SALT and "vendor" or "ah" }
        if own and W.RECIPE[part[1]] then
            local sub, crafted = {}, 0
            for j, s in ipairs(W.RECIPE[part[1]]) do
                sub[j] = { key = s[1], n = s[2], unit = W.PRICE[s[1]], src = s[1] == W.SALT and "vendor" or "ah" }
                crafted = crafted + s[2] * W.PRICE[s[1]]
            end
            parts[i] = { key = part[1], n = part[2], unit = crafted, src = "craft", makes = 1, recipe = W.NAME[part[1]], parts = sub,
                buy = { unit = unit, src = "ah" } }
            unit = crafted
        end
        cost = cost + part[2] * unit
    end
    cost = cost / makes
    return { key = key, craft = { makes = makes, prof = "lw", recipe = W.NAME[key], profName = "Leatherworking", skillNow = 300,
        spell = tonumber(key), learned = true }, learned = true, sell = W.PRICE[key], usual = W.PRICE[key], cost = cost,
        profit = W.PRICE[key] * 0.95 - cost, qty = 50, own = 0, sold12 = 800, parts = parts }
end

local function Recipes(sources)
    for key, recipe in pairs(W.RECIPE) do
        local reagents = {}
        for i, part in ipairs(recipe) do reagents[i] = { key = part[1], n = part[2] } end
        sources.byKey[key] = sources.byKey[key] or { makes = 1, prof = "lw", profName = "Leatherworking", recipe = W.NAME[key],
            learned = true, spell = tonumber(key), skillNow = 300 }
        sources.byKey[key].reagents, sources.byKey[key].itemKey = reagents, key
    end
end

function W.World(opt)
    opt = opt or {}
    local w = { bags = opt.bags or {}, inbox = {}, post = {}, list = {} }
    w.bags["6948"] = 1 -- (the hearthstone: bags that are loaded)
    for key, price in pairs(W.PRICE) do w.list[key] = opt.list and opt.list[key] or { { price, 1000 } } end
    local goods = {}
    for key, name in pairs(W.NAME) do goods[tonumber(key)] = name end
    local ah = Sn.World(opt.files or W.FILES, { units = true, start = false, money = opt.money or 1000 * G, wholeSeconds = true, frame = 0.25,
        items = AH.Goods(goods), before = function(ah) ah.env.clock = ah.FM.EPOCH + W.NOW * 60 end })
    local FM, env = ah.FM, ah.env
    w.FM, w.env, w.ah, w.Wait = FM, env, ah, ah.Run
    FM.ahOpen, FM.snipeWindowShown = nil, nil -- (the AH opens below, after the login)
    local slots = {}
    env.Enum.BagIndex = { CharacterBankTab_1 = 6 }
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
    env.GetInboxNumItems = function() return #w.inbox, #w.inbox end
    env.GetInboxHeaderInfo = function(i) return nil, nil, "Auction House", "Auction won", 0, 0, 30 - (env.clock - w.inbox[i].sent) / 86400, 1 end
    env.GetInboxItem = function(i, a) if a == 1 then return "Item", tonumber(w.inbox[i][1]), nil, w.inbox[i][2] end end
    env.GetInboxInvoiceInfo, env.GetInboxText = function() end, function() end
    env.C_TradeSkillUI = { CraftRecipe = function() end, GetRecipeSchematic = function(spell)
        local list = {}
        for i, part in ipairs(W.RECIPE[tostring(spell)] or {}) do
            list[i] = { reagentType = 1, quantityRequired = part[2], reagents = { { itemID = tonumber(part[1]) } } }
        end
        return { outputItemID = spell, quantityMin = 1, reagentSlotSchematics = list }
    end }
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    env.maps, env.playerMap = MAPS, 1453
    FM.VendorUnit = function(key) if key == W.SALT and not w.noVendor then return 45, W.EDNA end return nil end
    FM.IsExcluded, FM.IsFavorite = function() return false end, function() return false end
    FM.ShowPriceGraph, FM.TrackTarget, FM.SuffixUnknown = function() end, function() end, function() return false end
    FM.FeedAuctionatorItem = function() end
    FM.LastPrice = function(key) return W.PRICE[key] end
    FM.TipTextWidth = function() return 0 end
    for key, price in pairs(W.PRICE) do FM.R().items[key], FM.R().names[key] = { d = Records(price) }, W.NAME[key] end
    local s = FM.GetSettings()
    s.tablePicksDynamic, s.tablePicksFormula = false, "ppg"
    s.tableInvestManual, s.tableInvestPctOn, s.tableInvestAmount, s.tableInvestPicks = true, false, opt.budget or 100 * G, opt.picks or 5
    s.tablePicksDiversity = false
    if opt.profit then -- (gold a pick; default: 10% a unit)
        s.tableProfitPctOn, s.tableProfitManual, s.tableProfitAmount = false, true, opt.profit
    end
    if opt.settings then opt.settings(s, FM) end
    local rows = opt.rows or { W.Row(W.BRACERS, true) }
    FM.sources = { profs = {}, byKey = {}, crafts = {}, vendors = { [W.SALT] = { offers = { W.EDNA }, best = W.EDNA, unlimited = W.EDNA } } }
    for _, row in ipairs(rows) do FM.sources.byKey[row.key] = row.craft end
    Recipes(FM.sources)
    FM.Sources = function() return FM.sources end
    FM.PlacesReset()
    w.Wait(60)
    env.FireEvent("PLAYER_LOGIN")
    FM.loginAt = env.time()
    w.Wait(60)
    env.FireEvent("BAG_UPDATE_DELAYED")
    w.Wait(5)
    if not opt.unread then -- (your mailbox read this session)
        env.FireEvent("MAIL_SHOW")
        env.FireEvent("MAIL_INBOX_UPDATE")
        env.FireEvent("MAIL_CLOSED")
        w.Wait(5)
    end
    FM.ahOpen, FM.snipeWindowShown = true, true
    FM.SnipeStart()

    -- the listings of the plan's snapshot (view.t: its moment)
    local view = { source = "fm" }
    function view.Get(key)
        local ladder, qty = w.shot and w.shot[key] or w.list[key], 0
        for _, level in ipairs(ladder or {}) do qty = qty + level[2] end
        return ladder and { ladder = ladder, qty = qty, own = 0 } or nil
    end
    w.view = view
    local busy, moment = FM.TradeBusy, FM.PlanMoment
    function w.Plan()
        local out, start = { crafts = rows }, env.time()
        w.shot = {}
        for key, ladder in pairs(w.list) do w.shot[key] = ladder end
        view.t = start
        FM.R().last = { t = start, fp = {} }
        FM.TradeBusy, FM.PlanMoment = function() return true end, function() return start end
        local frozen, _
        frozen, _, out.pickSpent = FM.KeptFrozenPicks()
        FM.ComputePicks(out, { view = view, sources = FM.sources, now = start, nowMinutes = math.floor((start - FM.EPOCH) / 60),
            frozen = frozen, set = FM.KeptSetPicks(), carry = opt.carry and FM.trade and FM.PickCarry(FM.trade.picks) or nil }, function() out.done = true end)
        w.Wait(0)
        FM.TradeBusy, FM.PlanMoment = busy, moment
        H.eq(out.done, true, "the pass finished")
        out.t, out.pickAt, out.pickT = start, start, start
        FM.trade = out
        FM.SnipeFollowPlan(out.picks, out.pickAt)
        FM.PicksSettle(true)
        FM.FlipsJudged()
        w.Wait(5)
        return out
    end
    local replan, picksNow = FM.ReplanPicks, FM.PicksNow
    FM.ReplanPicks = function(edited, v, ...) return replan(edited, v or view, ...) end
    FM.PicksNow = function(trade, v) return picksNow(trade, v or view) end
    function w.Pick(key)
        for _, p in ipairs(FM.trade.picks) do if p.key == (key or W.BRACERS) then return p end end
    end
    -- the units a pick still buys of an item at the AH
    function w.Left(item, key)
        for _, b in ipairs(FM.PickBuysLeft(w.Pick(key))) do if b.key == item then return b.ah end end
        return 0
    end
    function w.Bags(changes)
        for key, d in pairs(changes) do
            w.bags[key] = (w.bags[key] or 0) + d
            assert(w.bags[key] >= 0, "more taken out than there is of " .. key)
        end
        env.FireEvent("BAG_UPDATE_DELAYED")
        w.Wait(5)
    end
    -- what waits at the mailbox is taken out; look: only looked at
    function w.Collect(look)
        env.FireEvent("MAIL_SHOW")
        for _, m in ipairs(w.post) do w.inbox[#w.inbox + 1] = m end
        w.post = {}
        env.FireEvent("MAIL_INBOX_UPDATE")
        while not look and w.inbox[1] do
            local m = table.remove(w.inbox)
            w.bags[m[1]] = (w.bags[m[1]] or 0) + m[2]
        end
        env.FireEvent("BAG_UPDATE_DELAYED")
        env.FireEvent("MAIL_INBOX_UPDATE")
        w.Wait(5)
        env.FireEvent("MAIL_CLOSED")
    end
    function w.Buy(key, n, price)
        FM.LogPurchase(key, n, n * (price or W.PRICE[key]))
        FM.SnipeFollowShown(key)
        w.post[#w.post + 1] = { key, n, sent = env.clock }
        w.Wait(5)
    end
    function w.Vendor(key, n)
        if FM.PicksBeforeVendor then FM.PicksBeforeVendor() end
        FM.R().vendor = FM.R().vendor or {}
        table.insert(FM.R().vendor, string.format("%d,b,%s,%d,%d,%s", env.clock, key, n, n * W.PRICE[key], FM.PlayerName()))
        w.bags[key] = (w.bags[key] or 0) + n
        FM.PickVendorBought(key)
        env.FireEvent("BAG_UPDATE_DELAYED")
        w.Wait(5)
    end
    function w.Make(key, times)
        env.C_TradeSkillUI.CraftRecipe(tonumber(key), times)
        for _ = 1, times do
            w.Wait(3)
            for _, part in ipairs(W.RECIPE[key]) do
                w.bags[part[1]] = (w.bags[part[1]] or 0) - part[2]
                assert(w.bags[part[1]] >= 0, "not enough " .. W.NAME[part[1]] .. " in the bags")
            end
            w.bags[key] = (w.bags[key] or 0) + 1
            env.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-1", tonumber(key))
            env.FireEvent("BAG_UPDATE_DELAYED")
        end
        w.Wait(40)
    end
    function w.Search(key, ladder)
        w.Wait(2)
        w.list[key] = ladder
        ah.Offers(tonumber(key), ladder)
        w.Wait(3)
    end
    -- a line of the table without its colors, icons and pads
    function w.Plain(text)
        return (tostring(text):gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+$", ""))
    end
    w.Plan()
    if opt.amount then
        H.same({ FM.SetPickAmount(W.BRACERS, opt.amount) }, { true }, "your number")
        if not opt.yours then -- (the number, but as the plan's own)
            local p = w.Pick()
            FM.SaveSetPick(W.BRACERS, nil)
            p.amountSet, p.amountWant, p.amountNote, p.amountWhy, p.planAmount = nil, nil, nil, nil, nil
        end
    end
    return w
end

-- The maintainer's bags before the 9 Salt: all but 3 of the 20 Cured Heavy Hide, the hides for these
function W.Bags()
    return { [W.LEATHER] = 80, [W.CURED] = 17, [W.HIDE] = 3, [W.PEARL] = 40, [W.RAPTOR] = 10, [W.FANG] = 40 }
end

return W

-- ForeverFreeMarket ui/Sell.lua with trade/calc/SellShare.lua's FM.SellListAt / FM.SellDuration: the Sell tab (FRV-50).
-- Rules:
--   * one row per item of your bags that can go to the AH: soulbound, bind on pickup and quest items never show; the
--     units of all its stacks summed, the bank's in the row tooltip
--   * List at is the table's rule: 1c under the cheapest auction of others (the latest snapshot, or a search newer than
--     it), at least 1s for an item that does not stack, over its last days half way back (FM.RisenListPrice, FRV-783;
--     week_test.lua), never under your own cheapest auction; You get = all units after 5%
--   * Length is 2h or 8h by the rule for the row's units, List at, cost and buyers (FRV-828, listinglength_test.lua), 8h
--     while nothing is measured, or the setting's; the row tooltip and the bar's Length say why. The bar's follows the
--     row's until you choose one; an answer that moves it stops Post for half a second, as one that moves the price
--   * at the AH a selected row is searched once through the shared queue and priced from the answer (FRV-933): Post is off
--     until it comes, then the bar keeps its price and Post stays on, however old it gets and whatever else is searched;
--     without an answer in 8 s, or after a failed check, Post goes on with the last price known and the bar says how old
--   * no row is selected when the AH opens or after it closed
--   * Post calls PostCommodity(location, duration, units, unit price) or PostItem(location, duration, units, nil,
--     buyout per item) from the button's click and nothing else; AUCTION_HOUSE_AUCTION_CREATED (several items:
--     AUCTION_MULTISELL_UPDATE until all) ends it and selects the next row
--   * FRV-810: with "Starting bid on the Selling tab" on, the bar's Bid is PostItem's 4th argument and the confirm's: from 1c to
--     under the price, else Post says why; never with a commodity, off or with an empty box
--   * needsConfirmation: the button reads "Confirm", Blizzard's warning popup is hidden, the next click confirms with
--     the same arguments
--   * guards: a single item under 1s, a price that nets less than a vendor pays, a price under half the cheapest
--     listing (a second click on "Post at <price>?"), the deposit over your gold, the throttle, combat, a closed AH
--   * an error event or no answer in 15 s keeps the row selected and says why; a post of several items that makes
--     progress is not cut off (review round 1 of PR 100)
--   * review round 1 of PR 100: while Confirm waits the bar's inputs are locked; the first batch of a longer answer
--     to the tab's own search is a fresh price (another search's batch is not); after a post the row after it in the
--     list as it was when the post went out is selected, also when the posted item has left the bags already
--   * review round 2 of PR 100: while a post waits for Confirm the bar shows that post, also after a new price; a
--     post of several items ends at the multisell count once it came, never one auction early
--   * FRV-504, FRV-744: an item with "of the ..." variants has a row per variant held (id = key/bonus IDs), named by the
--     bag's link and priced from that variant's listings alone (trade/Variants.lua); with none listed its usual price
--     (r.gearDays), else an estimate from the others, orange and never under the vendor's floor: List at is never empty
--   * review round 6 of PR 100: Confirm is dropped and Post stops when the slot holds another variant of the same item
--   * FRV-731: the bar's Deposit, You get and Profit are those of the units, price and length in it; Max sets all units
--   * review round 4 of PR 100: Confirm posts only while its slot still holds that item with its units: a stack moved
--     (another item in the slot) or fewer units drop the Confirm with a note and post nothing; Post checks the slot's
--     item too
-- Whether the client takes the posts from this button is the in-game test's job.

local H = require("harness")
local F = require("fixtures")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Ledger.lua", "scan/Search.lua",
    "scan/SearchQueue.lua", "trade/sources/", "trade/Week.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/Crafts.lua", "trade/Cost.lua",
    "trade/Variants.lua", "ui/Filters.lua", "ui/Sell.lua" }
local LEATHER, SWORD, HEARTH, BOP, LINEN = 2318, 2488, 6948, 9999, 2589
local NOW_MINUTES = 400000
-- name, stack size, vendor sell price, bind type (1 = bind on pickup)
local INFO = {
    [LEATHER] = { "Light Leather", 20, 15, 0 },
    [SWORD] = { "Short Sword", 1, 300, 2 },
    [HEARTH] = { "Hearthstone", 1, 0, 1 },
    [BOP] = { "Bound Trinket", 1, 50, 1 },
    [LINEN] = { "Linen Cloth", 20, 1, 0 },
}

local function Load(bags)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.money = 1000000
    env.GetMoney = function() return env.money end
    env.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 0
    env.bags = bags
    env.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and #env.bags or 0 end,
        GetContainerItemInfo = function(bag, slot)
            local s = bag == 0 and env.bags[slot]
            if not s then return nil end
            return { itemID = s.id, stackCount = s.n, isBound = s.bound or false, hyperlink = s.link or ("|Hitem:" .. s.id .. "|h[x]|h") }
        end
    }
    local function InBags(id)
        local n = 0
        for _, s in ipairs(env.bags) do if s.id == id then n = n + s.n end end
        return n
    end
    env.C_Item = {
        GetItemCount = function(id) return InBags(id) end,
        GetItemMaxStackSizeByID = function(id) return INFO[id] and INFO[id][2] end,
        GetItemInfo = function(id)
            local i = INFO[id]
            if not i then return nil end
            return i[1], nil, 1, 1, 1, "", "", i[2], "", 0, i[3], 0, 0, i[4]
        end,
        GetItemNameByID = function(id) return INFO[id] and INFO[id][1] end,
        DoesItemExist = function(loc) return env.bags[loc.slot] ~= nil end,
        GetItemID = function(loc) return env.bags[loc.slot] and env.bags[loc.slot].id end
    }
    local names = FM.R().names
    for id, i in pairs(INFO) do names[tostring(id)] = i[1] end
    FM.R().last = { t = env.clock - 600, fp = {} }
    -- the Auction House: its calls recorded
    env.calls = {}
    local function Record(name, result)
        return function(...)
            env.calls[#env.calls + 1] = { name, ... }
            return result and result(...)
        end
    end
    env.C_AuctionHouse = {
        MakeItemKey = function(id) return { itemID = id } end,
        SendSearchQuery = Record("SendSearchQuery"),
        SendSellSearchQuery = Record("SendSellSearchQuery"),
        IsThrottledMessageSystemReady = function() return env.throttle ~= false end,
        GetItemCommodityStatus = function(loc) return INFO[env.bags[loc.slot].id][2] > 1 and 2 or 1 end,
        GetAvailablePostCount = function(loc) return InBags(env.bags[loc.slot].id) end,
        IsSellItemValid = function() return true end,
        CalculateCommodityDeposit = function(_, duration, n) return (duration == 3 and 9 or 3) * n end,
        CalculateItemDeposit = function(_, duration, n) return (duration == 3 and 180 or 60) * n end,
        PostCommodity = Record("PostCommodity", function() return env.needsConfirm == true end),
        PostItem = Record("PostItem", function() return env.needsConfirm == true end),
        ConfirmPostCommodity = Record("ConfirmPostCommodity"),
        ConfirmPostItem = Record("ConfirmPostItem")
    }
    env.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
    env.hidden = {}
    env.StaticPopup_Hide = function(which) env.hidden[#env.hidden + 1] = which end
    env.InCombatLockdown = function() return env.combat == true end
    -- the search queue's ticker: env.tick runs it
    env.C_Timer.NewTicker = function(_, fn)
        env.tick = fn
        return { Cancel = function() env.tick = nil end }
    end
    -- the table: the rows as it shows them (You get, largest first)
    FM.AHPageShown = function() return "sell" end
    FM.RefreshTable = function() end
    FM.TableRowsOf = function()
        local rows = FM.SellTabRows()
        table.sort(rows, function(a, b) return (a.youGet or 0) > (b.youGet or 0) end)
        return rows
    end
    return FM, env
end

-- Others' auctions in the latest snapshot: { unit, qty } levels; own: { unit, qty } of yours
local function Snapshot(FM, key, levels, own)
    local fps = {}
    for _, l in ipairs(levels) do fps[#fps + 1] = F.Fingerprint({ owner = "?", count = l[2], buyout = l[1] * l[2], band = 3 }) end
    for _, l in ipairs(own or {}) do fps[#fps + 1] = F.Fingerprint({ owner = "@", count = l[2], buyout = l[1] * l[2], band = 3 }) end
    FM.R().last.fp[tostring(key)] = table.concat(fps, ",")
end

-- The answer of a search: levels of others, own of yours
local function Answer(FM, key, levels, own, kind)
    local rows = {}
    for _, l in ipairs(levels) do rows[#rows + 1] = { qty = l[2], buyout = l[1] * l[2], owner = "?" } end
    for _, l in ipairs(own or {}) do rows[#rows + 1] = { qty = l[2], buyout = l[1] * l[2], owner = "@" } end
    FM.SearchLive(tostring(key), rows, true, kind)
    -- the client's result event ends the queue's wait, the capture its request
    FM.SearchAnswered(key)
    FM.SearchRead(key, #rows, true, true)
end

-- A text without its color codes
local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function RowsByKey(FM)
    local out = {}
    for _, row in ipairs(FM.SellTabRows()) do out[row.key] = row end
    return out
end

local function Calls(env, name)
    local out = {}
    for _, c in ipairs(env.calls) do if c[1] == name then out[#out + 1] = c end end
    return out
end

local BAGS = function()
    return { { id = LEATHER, n = 10 }, { id = LEATHER, n = 15 }, { id = HEARTH, n = 1, bound = true }, { id = BOP, n = 1 },
        { id = SWORD, n = 1 } }
end

H.test("sell tab: the sellable items of your bags with List at, Length, Deposit and You get", function()
    local FM = Load(BAGS())
    Snapshot(FM, LEATHER, { { 205, 100 }, { 230, 40 } })
    Snapshot(FM, SWORD, { { 5000, 1 } })
    local rows = RowsByKey(FM)
    H.eq(rows[tostring(HEARTH)], nil, "a soulbound item never shows")
    H.eq(rows[tostring(BOP)], nil, "nor one bind on pickup")
    local leather = rows[tostring(LEATHER)]
    H.same({ leather.units, leather.listAt, leather.src }, { 25, 204, "ah" }, "both stacks; 1c under the cheapest of others")
    H.eq(leather.duration, 2, "nothing measured: 8h")
    H.eq(leather.youGet, math.floor(204 * 25 * 0.95), "You get after the 5% cut")
    H.eq(leather.deposit, FM.Deposit(tostring(LEATHER), 25, 2), "the estimate away from the AH")
    H.eq(leather.profit, nil, "never bought: no Profit")
    H.eq(FM.SELL_COLUMNS[6].text(leather):find("-", 1, true) ~= nil, true, "Profit shows -")
    H.same({ rows[tostring(SWORD)].units, rows[tostring(SWORD)].listAt }, { 1, 4999 }, "an item sold per auction")
    local titles = {}
    for i, col in ipairs(FM.SELL_COLUMNS) do titles[i] = col.title end
    H.eq(table.concat(titles, " | "), "Item | Units | List at | Length | You get | Profit", "the columns")
end)

-- Rule (FRV-395): Profit is You get less the gold the units cost (FM.PaidBasis: your pool of the item); looted units cost
-- nothing, so a looted-only item's Profit is all of You get; when the cost of only some units is known, You get of those
H.test("sell tab: Profit is You get less the gold the units cost, looted units at no cost", function()
    local FM = Load({ { id = LEATHER, n = 25 }, { id = LINEN, n = 16 } })
    Snapshot(FM, LEATHER, { { 205, 100 }, { 230, 40 } })
    Snapshot(FM, LINEN, { { 289, 100 } })
    local function Tip(row)
        local lines = {}
        FM.SellTooltipLines({ AddDoubleLine = function(_, l, r) lines[#lines + 1] = Plain(l) .. ": " .. Plain(r) end,
            AddLine = function(_, l) lines[#lines + 1] = Plain(l) end }, row)
        return table.concat(lines, "\n")
    end
    -- all 25 looted
    FM.PaidBasis = function(_, n) return 0, 0, n end
    local leather = RowsByKey(FM)[tostring(LEATHER)]
    H.eq(leather.profit, leather.youGet, "a looted-only item: Profit = You get")
    H.eq(Tip(leather):find("they cost you nothing", 1, true) ~= nil, true, Tip(leather))
    -- 20 bought for 30s and 5 looted: all 25 known
    FM.PaidBasis = function() return 20, 3000, 5 end
    leather = RowsByKey(FM)[tostring(LEATHER)]
    H.eq(leather.profit, leather.youGet - 3000, "You get less the 30s the bought ones cost")
    -- the cost of 10 of the 25 known: You get of those 10
    FM.PaidBasis = function() return 10, 2000, 0 end
    leather = RowsByKey(FM)[tostring(LEATHER)]
    H.eq(leather.profit, math.floor(leather.youGet * 10 / 25 - 2000), "the share whose cost is known")
    H.eq(Tip(leather):find("for the 10 of 25 units with a known cost", 1, true) ~= nil, true, Tip(leather))
    -- 16 from a vendor at 7s 20c each while the AH pays 2s 88c: a loss
    FM.PaidBasis = function(key, n) if key == tostring(LINEN) then return n, n * 720, 0 end return 0, 0, 0 end
    local linen = RowsByKey(FM)[tostring(LINEN)]
    H.eq(linen.profit, linen.youGet - 16 * 720, "You get less the vendor's 7s 20c each")
    H.eq(linen.profit < 0, true, "a loss")
end)

-- FRV-1010: the row's tooltip says how many of your units sold, the item tooltip's line (FM.SoldLine)
H.test("sell tab: the row tooltip says how many of your units sold in the last 30 days", function()
    local FM = Load({ { id = LEATHER, n = 25 } })
    Snapshot(FM, LEATHER, { { 205, 100 } })
    local function Tip(row)
        local lines = {}
        FM.SellTooltipLines({ AddDoubleLine = function(_, l, r) lines[#lines + 1] = Plain(l) .. ": " .. Plain(r) end,
            AddLine = function(_, l) lines[#lines + 1] = Plain(l) end }, row)
        return table.concat(lines, "\n")
    end
    local leather = RowsByKey(FM)[tostring(LEATHER)]
    FM.SoldLine = function() end
    H.eq(Tip(leather):find("Sold in the last", 1, true), nil, "neither sold nor posted: no line")
    FM.SoldLine = function(key) if key == tostring(LEATHER) then return "Sold in the last 30 days", "9 of 12 (75%)" end end
    H.eq(Tip(leather):find("Sold in the last 30 days:%s+9 of 12 %(75%%%)") ~= nil, true, Tip(leather))
end)

H.test("sell tab: never under your own cheapest auction, at least 1s for an item, a newer search wins", function()
    local FM = Load(BAGS())
    Snapshot(FM, LEATHER, { { 205, 100 } }, { { 150, 20 } })
    Snapshot(FM, SWORD, { { 40, 1 } })
    H.same({ RowsByKey(FM)[tostring(LEATHER)].listAt, RowsByKey(FM)[tostring(LEATHER)].src }, { 150, "own" },
        "your own cheapest auction is the price")
    H.eq(RowsByKey(FM)[tostring(SWORD)].listAt, 100, "an item that does not stack: at least 1s")
    -- a search newer than the snapshot prices the row
    Answer(FM, LEATHER, { { 190, 50 } })
    H.same({ RowsByKey(FM)[tostring(LEATHER)].listAt, RowsByKey(FM)[tostring(LEATHER)].src }, { 189, "ah" },
        "the newer search's cheapest of others, none of yours in it")
end)

H.test("sell tab: at the AH a row is searched, Post waits for the answer and posts what the bar shows", function()
    local FM, env = Load(BAGS())
    Snapshot(FM, LEATHER, { { 205, 100 } })
    Snapshot(FM, SWORD, { { 5000, 1 } })
    FM.ahOpen = true
    FM.SellSelect(tostring(LEATHER))
    H.eq(#Calls(env, "SendSearchQuery"), 1, "selecting it at the AH searches the commodity")
    H.same({ FM.SellPostState() }, { "off", "Post", "Checking the price at the AH..." }, "Post waits for the answer")
    FM.SellPostClicked()
    H.eq(#Calls(env, "PostCommodity"), 0, "a click meanwhile does nothing")
    Answer(FM, LEATHER, { { 205, 100 } })
    H.eq(FM.SellPostState(), "post", "checked: Post")
    FM.SellPostClicked()
    local post = Calls(env, "PostCommodity")
    H.eq(#post, 1, "one post")
    H.same({ post[1][2].bag, post[1][2].slot, post[1][3], post[1][4], post[1][5] }, { 0, 1, 2, 25, 204 },
        "its first stack, 8h, all 25 units, List at per unit")
    H.same({ FM.SellPostState() }, { "off", "Posting...", "Posting Light Leather..." }, "the button waits for the answer")
    -- the AH's answer: the next row is selected and searched (an item: SendSellSearchQuery)
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 77)
    H.eq(FM.sellState.selected, tostring(SWORD), "the next row is selected")
    H.eq(Plain(FM.sellState.note.text), "Posted 25 Light Leather at 2s 4c for 8h.", "the bar says what was posted")
    env.clock = env.clock + 1
    if env.tick then env.tick() end
    H.eq(#Calls(env, "SendSellSearchQuery"), 1, "the next row is searched")
    -- nothing else ever posts: events, the clock, more answers
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 78)
    Answer(FM, SWORD, { { 5000, 1 } }, nil, "i")
    FM.SellTick()
    env.FlushTimers()
    H.eq(#Calls(env, "PostCommodity") + #Calls(env, "PostItem"), 1, "no post without a click")
    -- the item: PostItem with the buyout per item
    FM.SellPostClicked()
    local item = Calls(env, "PostItem")
    H.same({ item[1][3], item[1][4], item[1][5], item[1][6] }, { 2, 1, nil, 4999 }, "PostItem: 8h, 1, no bid, the buyout")
end)

H.test("sell tab: the AH opening and the time send no search, a click one, a post one of the next row (FRV-729)", function()
    local FM, env = Load({ { id = LEATHER, n = 20 }, { id = SWORD, n = 1 }, { id = LINEN, n = 20 } })
    Snapshot(FM, LEATHER, { { 205, 100 } })
    Snapshot(FM, SWORD, { { 3000, 1 } })
    Snapshot(FM, LINEN, { { 50, 100 } })
    local function Searches() return #Calls(env, "SendSearchQuery") + #Calls(env, "SendSellSearchQuery") end
    local function Pass(seconds)
        for _ = 1, seconds do
            env.clock = env.clock + 1
            if env.tick then env.tick() end
            FM.SellTick()
        end
    end
    FM.SellSelect(tostring(LEATHER)) -- selected before the visit
    FM.ahOpen = true
    env.FireEvent("AUCTION_HOUSE_SHOW")
    Pass(120)
    H.eq(Searches(), 0, "the AH opens: nothing")
    H.eq(FM.sellState.selected, nil, "and no row is selected, as on Blizzard's page")
    FM.SellSelect(tostring(LEATHER))
    H.eq(Searches(), 1, "the click searches it")
    Answer(FM, LEATHER, { { 205, 100 } })
    FM.SellSelect(tostring(LEATHER))
    H.eq(Searches(), 1, "clicked again within a minute: not again")
    FM.SellPostClicked()
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 77)
    Pass(1)
    H.eq(Searches(), 2, "posted: the next row once")
    Answer(FM, FM.sellState.selected == tostring(SWORD) and SWORD or LINEN, { { 3000, 1 } }, nil, FM.sellState.selected == tostring(SWORD) and "i" or "c")
    Pass(300)
    H.eq(Searches(), 2, "and nothing in the five minutes after")
    H.eq(FM.SellPostState(), "post", "Post is still on")
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    H.same({ FM.sellState.selected, FM.sellState.form }, { nil, nil }, "the AH closed: no row stays selected")
end)

H.test("sell tab: checked once, Post stays on: no age, no other search and no later answer greys it or moves its price (FRV-933)", function()
    local FM, env = Load(BAGS())
    Snapshot(FM, LEATHER, { { 205, 100 } })
    FM.ahOpen = true
    FM.SellCreateBar(env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    FM.MoneyInput = { Enabled = function() end, Focused = function() return false end, Read = function() return 0 end,
        Write = function() end, Boxes = function() return {} end }
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    FM.SellSelect(tostring(LEATHER))
    Answer(FM, LEATHER, { { 205, 100 } })
    FM.SellUpdateBar()
    H.same({ FM.SellPostState() }, { "post", "Post" }, "checked")
    H.eq(Plain(FM.sellState.bar.line:GetText()), "Price checked 0s ago.", "the bar says when")
    env.clock = env.clock + 45
    FM.SellTick()
    H.eq(Plain(FM.sellState.bar.line:GetText()), "Price checked 45s ago.", "it ages")
    for i = 1, 20 do
        env.clock = env.clock + 30
        if i == 5 then Answer(FM, LEATHER, { { 150, 40 } }) end -- somebody else's search of the item
        if i == 9 then FM.SearchRequest(tostring(LEATHER), "c", "undercut") end
        if env.tick then env.tick() end
        FM.SellTick()
        FM.SellUpdateBar()
        H.same({ (FM.SellPostState()), FM.sellState.form.price }, { "post", 204 }, "after " .. 45 + i * 30 .. " s")
    end
    H.eq(Plain(FM.sellState.bar.line:GetText()), "Price checked 10m ago.", "the age of the price it shows, not of the later answer")
    FM.SellPostClicked()
    H.eq(Calls(env, "PostCommodity")[1][5], 204, "posted at the price shown")
end)

H.test("sell tab: a check without an answer: after 8 s Post goes on with the last price known, a late answer still counts (FRV-933)", function()
    local FM, env = Load(BAGS())
    Snapshot(FM, LEATHER, { { 205, 100 } })
    FM.ahOpen = true
    FM.SellSelect(tostring(LEATHER))
    env.clock = env.clock + 7
    H.eq(FM.SellPostState(), "off", "it still waits")
    env.clock = env.clock + 1
    local kind, label, why, color = FM.SellPostState()
    H.same({ kind, label, why }, { "post", "Post", "The AH did not answer: this price is 10m old." }, "the snapshot's price, said so")
    H.eq(color ~= nil, true, "in orange")
    H.eq(FM.sellState.form.price, 204, "at that price")
    FM.SellPostClicked()
    H.eq(#Calls(env, "PostCommodity"), 1, "it can be posted")
    -- an item no scan saw
    local other, oenv = Load({ { id = LINEN, n = 20 } })
    other.ahOpen = true
    other.SellSelect(tostring(LINEN))
    oenv.clock = oenv.clock + 8
    H.same({ other.SellPostState() }, { "off", "Post", "The AH did not answer: type a price." }, "without any price")
    Answer(other, LINEN, { { 50, 100 } })
    H.same({ (other.SellPostState()), other.sellState.form.price }, { "post", 49 }, "the late answer prices it")
end)

H.test("sell tab: what the AH told of an item's kind once counts while the client has its data not loaded (FRV-933)", function()
    local FM, env = Load(BAGS())
    FM.ahOpen = true
    local status = env.C_AuctionHouse.GetItemCommodityStatus
    local loc = { bag = 0, slot = 1 }
    env.C_AuctionHouse.GetItemCommodityStatus = function() return 0 end
    H.eq(select(2, FM.SearchKind(tostring(LEATHER), loc)) ~= "ah", true, "never told: not the AH's word")
    env.C_AuctionHouse.GetItemCommodityStatus = status
    H.same({ FM.SearchKind(tostring(LEATHER), loc) }, { "c", "ah" }, "told")
    env.C_AuctionHouse.GetItemCommodityStatus = function() return 0 end
    H.same({ FM.SearchKind(tostring(LEATHER), loc) }, { "c", "ah" }, "a stack just split: still known")
end)

-- FRV-599: Settings > Marketplace > "Selling tab length"
-- The leather cost cost copper a unit and sells to 90 buyers a day: 25 units are over the small lot, 40% of them sell, and
-- 2h wins while the margin is under 4.25 of its 8h deposits of 3c a unit (a vendor pays 15c), 12.75c
local function Costs(FM, cost)
    FM.PaidBasis = function(key, n)
        if key == tostring(LEATHER) then return n, n * cost, 0 end
        return 0, 0, 0
    end
    FM.ItemDemand = function() return { buyers = { perDay = 90 } } end
end

-- The row tooltip's Length line
local function LengthLine(FM, row)
    local line
    FM.SellTooltipLines({ AddDoubleLine = function() end, AddLine = function(_, text)
        if Plain(text):find("^Length:") then line = Plain(text) end
    end }, row)
    return line
end

H.test("sell tab: Selling tab length Automatic, 2, 8 or 24 hours for an item with a small and one with a large margin", function()
    local FM, env = Load(BAGS())
    Snapshot(FM, LEATHER, { { 205, 100 } })
    Snapshot(FM, SWORD, { { 5000, 1 } })
    Costs(FM, 185) -- 1s 94c after the cut at 2s 4c: a margin of 9c
    local s = FM.GetSettings()
    local want = { auto = { 1, 2 }, ["2"] = { 1, 1 }, ["8"] = { 2, 2 }, ["24"] = { 3, 3 } }
    for choice, durations in pairs(want) do
        s.tableSellLength = choice
        local rows = RowsByKey(FM)
        local leather, sword = rows[tostring(LEATHER)], rows[tostring(SWORD)]
        H.same({ leather.duration, sword.duration }, durations, choice)
        H.eq(leather.deposit, FM.Deposit(tostring(LEATHER), 25, durations[1]), "its deposit: " .. choice)
        if choice == "auto" then
            H.eq(LengthLine(FM, leather):find("^Length:  2h  the margin of 9c is under 4%.%d x the 8h deposit of 3c$") ~= nil, true,
                LengthLine(FM, leather))
            H.eq(LengthLine(FM, sword):find("^Length:  8h  the margin of 44s 49c over the vendor's price is at least ") ~= nil, true,
                LengthLine(FM, sword))
        else
            H.eq(LengthLine(FM, leather), "Length:  " .. choice .. "h  Settings > Marketplace > Selling tab length", "why: " .. choice)
        end
    end
    s.tableSellLength = "a broken value"
    H.eq(RowsByKey(FM)[tostring(LEATHER)].duration, 1, "Automatic")
    -- what the bar posts: the setting's length, a new choice too
    FM.ahOpen = true
    s.tableSellLength = "24"
    FM.SellSelect(tostring(LEATHER))
    Answer(FM, LEATHER, { { 205, 100 } })
    s.tableSellLength = "2"
    FM.SellUpdateBar()
    FM.SellPostClicked()
    H.eq(Calls(env, "PostCommodity")[1][3], 1, "posted for 2 hours")
end)

-- FRV-828: the bar's length follows the row's, which follows the price
H.test("sell tab: a check that moves the length moves the bar's until you choose one; Post waits for a look at it", function()
    local FM, env = Load(BAGS())
    FM.ahOpen = true
    Costs(FM, 185)
    Snapshot(FM, LEATHER, { { 250, 100 } }) -- a margin of 51c: 8h
    FM.MoneyInput = { Enabled = function() end, Focused = function() return false end, Read = function() return 0 end,
        Write = function() end, Boxes = function() return {} end }
    local make, menu = env.CreateFrame, nil
    env.CreateFrame = function(kind, ...)
        local f = make(kind, ...)
        if kind == "DropdownButton" then f.SetupMenu = function(_, fn) menu = fn end end
        return f
    end
    FM.SellCreateBar(env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    local choose = {}
    menu(nil, { CreateRadio = function(_, text, _, set, value) choose[text] = function() set(value) end end })
    FM.SellSelect(tostring(LEATHER))
    FM.SellUpdateBar()
    H.eq(FM.sellState.form.duration, 2, "the snapshot's price: 8h")
    Answer(FM, LEATHER, { { 250, 100 } })
    FM.SellUpdateBar()
    H.same({ (FM.SellPostState()), FM.sellState.form.duration }, { "post", 2 }, "checked: the same")
    -- a later answer moves neither
    Answer(FM, LEATHER, { { 205, 100 } })
    FM.SellUpdateBar()
    H.same({ FM.sellState.form.price, FM.sellState.form.duration }, { 249, 2 }, "the bar keeps what was checked")
    -- a check nobody answered in time: Post is on, then its late answer moves the price and the length
    local function Late(price)
        FM.sellState.movedAt = nil
        FM.sellState.panel = nil
        local keep = FM.sellState.form
        FM.SellCheckAgain()
        env.clock = env.clock + 9
        FM.SellUpdateBar()
        H.eq((FM.SellPostState()), "post", "on without an answer")
        H.eq(FM.sellState.form, keep, "the same form")
        env.clock = env.clock + 1
        Answer(FM, LEATHER, { { price, 100 } })
    end
    Late(250)
    FM.SellUpdateBar()
    Late(205)
    FM.SellUpdateBar()
    H.eq(FM.sellState.form.duration, 1, "2h now")
    FM.SellPostClicked()
    H.eq(#Calls(env, "PostCommodity"), 0, "a click meant for the old one posts nothing")
    -- a typed price stays, the length still follows the row's
    FM.sellState.form.price, FM.sellState.form.priceSet, FM.sellState.movedAt = 230, true, nil
    FM.SellUpdateBar()
    H.eq((FM.SellPostState()), "post", "offered for 2h at 2s 30c")
    Late(250)
    H.same({ FM.SellPostState() }, { "off", "Post", "The length just changed: look at it." }, "8h again")
    FM.sellState.movedAt = nil
    -- chosen by hand: it stays, whatever the price does, and Post does not wait
    choose["24 hours"]()
    H.same({ (FM.SellPostState()), FM.sellState.form.duration }, { "post", 3 }, "24h by hand")
    Late(205)
    FM.SellUpdateBar()
    H.same({ (FM.SellPostState()), FM.sellState.form.duration, RowsByKey(FM)[tostring(LEATHER)].duration }, { "post", 3, 1 },
        "the row reads 2h, the bar keeps 24h")
    FM.SellPostClicked()
    H.eq(Calls(env, "PostCommodity")[1][3], 3, "posted for 24 hours")
end)

H.test("sell tab: a post the AH wants confirmed: Confirm, Blizzard's popup hidden, the same arguments", function()
    local FM, env = Load(BAGS())
    FM.ahOpen = true
    env.needsConfirm = true
    FM.SellSelect(tostring(LEATHER))
    Answer(FM, LEATHER, { { 205, 100 } })
    FM.SellPostClicked()
    H.same({ FM.SellPostState() }, { "confirm", "Confirm", "The AH asks to confirm this post: click Confirm." }, "Confirm")
    env.hidden = {}
    env.FireEvent("AUCTION_HOUSE_POST_WARNING")
    H.eq(env.hidden[1], "AUCTION_HOUSE_POST_WARNING", "Blizzard's popup is hidden, never left to the player")
    FM.SellPostClicked()
    local confirm = Calls(env, "ConfirmPostCommodity")
    local post = Calls(env, "PostCommodity")
    H.eq(#confirm, 1, "the next click confirms")
    H.same({ confirm[1][2], confirm[1][3], confirm[1][4], confirm[1][5] }, { post[1][2], post[1][3], post[1][4], post[1][5] },
        "with the same arguments")
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 5)
    H.eq(FM.sellState.note.text:find("Posted 25", 1, true) ~= nil, true, "then it is posted")
end)

H.test("sell tab: the guards stop the post and say why", function()
    local FM, env = Load(BAGS())
    FM.ahOpen = true
    FM.SellSelect(tostring(SWORD))
    Answer(FM, SWORD, { { 5000, 1 } }, nil, "i")
    local form = FM.sellState.form
    FM.SellPostState()
    form = FM.sellState.form
    form.price, form.priceSet = 90, true
    local kind, _, why = FM.SellPostState()
    H.same({ kind, why }, { "off", "An item that does not stack needs at least 1s: the AH drops a cheaper post." }, "1s floor")
    form.price = 310
    kind, _, why = FM.SellPostState()
    H.eq(kind, "off", "a vendor pays 3s: 310c nets less after the cut")
    H.eq(why:find("A vendor pays more", 1, true) ~= nil, true, "says so")
    form.price = 2400 -- under half of 5000
    kind = FM.SellPostState()
    H.eq(kind, "armed", "far under the market: Post asks once more")
    FM.SellPostClicked()
    local label
    kind, label = FM.SellPostState()
    H.same({ kind, Plain(label) }, { "post", "Post at 24s 0c?" }, "the second click posts")
    H.eq(#Calls(env, "PostItem"), 0, "nothing posted by the first click")
    form.price = 4999
    env.money = 50
    kind, _, why = FM.SellPostState()
    H.eq(why:find("Not enough gold for the deposit", 1, true) ~= nil, true, "the deposit over your gold")
    env.money = 1000000
    env.throttle = false
    H.eq(select(3, FM.SellPostState()), "The AH is busy (its throttle): a moment.", "the throttle")
    env.throttle = true
    env.combat = true
    H.eq(FM.SellPostState(), "off", "in combat")
    env.combat = false
    FM.ahOpen = false
    H.eq(select(3, FM.SellPostState()), "Open the Auction House to post.", "the AH closed")
    FM.ahOpen = true
    -- the row clicked again: a price older than a minute is checked again first
    env.clock = env.clock + 61
    H.eq(FM.SellPostState(), "post", "an old price alone does not stop it")
    local before = #Calls(env, "SendSellSearchQuery")
    FM.SellSelect(tostring(SWORD))
    H.same({ #Calls(env, "SendSellSearchQuery"), (FM.SellPostState()) }, { before + 1, "off" }, "clicked again: checked again, Post waits")
    H.eq(#Calls(env, "PostItem"), 0, "and nothing was posted")
end)

H.test("sell tab: several single items, an error and no answer keep the row and say why", function()
    local FM, env = Load({ { id = SWORD, n = 1 }, { id = SWORD, n = 1 }, { id = SWORD, n = 1 } })
    FM.ahOpen = true
    FM.SellSelect(tostring(SWORD))
    Answer(FM, SWORD, { { 5000, 1 } }, nil, "i")
    FM.SellPostClicked()
    H.eq(Calls(env, "PostItem")[1][4], 3, "three items in one post")
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
    H.eq(FM.sellState.post ~= nil, true, "one of three: still posting")
    env.FireEvent("AUCTION_MULTISELL_UPDATE", 3, 3)
    H.eq(FM.sellState.post, nil, "all three created")
    -- an error: the row stays, the bar says why
    FM.SellSelect(tostring(SWORD))
    Answer(FM, SWORD, { { 5000, 1 } }, nil, "i")
    FM.SellPostClicked()
    env.FireEvent("AUCTION_HOUSE_POST_ERROR")
    H.same({ FM.sellState.selected, FM.sellState.note.text }, { tostring(SWORD), "Failed to post Short Sword: the AH refused it." },
        "an error keeps the row")
    -- no answer in 15 seconds
    FM.SellPostClicked()
    env.clock = env.clock + 16
    FM.SellTick()
    H.eq(FM.sellState.note.text, "Failed to post Short Sword: no answer from the AH in 15 seconds.", "no answer")
    H.eq(FM.sellState.selected, tostring(SWORD), "the row stays")
    -- the game blocked the call (a press of the action key, FRV-505): no 15 seconds, Post works again at once
    Answer(FM, SWORD, { { 5000, 1 } }, nil, "i")
    FM.SellPostClicked()
    local posts = #Calls(env, "PostItem")
    FM.SellPostBlocked()
    H.same({ FM.sellState.post or "none", FM.sellState.note.text }, { "none", "Failed to post Short Sword: the game blocked the call." }, "blocked")
    FM.SellPostClicked()
    H.eq(#Calls(env, "PostItem"), posts + 1, "the next click posts")
end)

H.test("sell tab: while Confirm waits the bar's inputs are locked (review round 1)", function()
    local FM, env = Load(BAGS())
    FM.ahOpen = true
    env.needsConfirm = true
    FM.SellCreateBar(env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    local bar = FM.sellState.bar
    for _, w in ipairs({ bar.units, bar.length }) do
        function w:SetEnabled(on) self.enabled = on end
    end
    FM.MoneyInput = { Enabled = function(_, on) bar.priceEnabled = on end, Focused = function() return false end,
        Read = function() return 0 end, Write = function() end, Boxes = function() return {} end }
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    FM.SellSelect(tostring(LEATHER))
    Answer(FM, LEATHER, { { 205, 100 } })
    FM.SellUpdateBar()
    H.same({ bar.units.enabled, bar.length.enabled, bar.priceEnabled }, { true, true, true }, "a row selected: the inputs are open")
    FM.SellPostClicked()
    FM.SellUpdateBar()
    H.same({ bar.units.enabled, bar.length.enabled, bar.priceEnabled }, { false, false, false },
        "Confirm waits: units, length and price locked, so Confirm posts what the bar shows")
    FM.SellPostClicked()
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 9)
    FM.SellUpdateBar()
    H.eq(bar.units.enabled, true, "open again after the post")
end)

H.test("sell tab: the bar names its own check and what it waits for, never another's (FRV-728, FRV-933)", function()
    local FM, env = Load(BAGS())
    FM.ahOpen = true
    local key = tostring(LEATHER)
    Answer(FM, LEATHER, { { 205, 100 } })
    FM.SellSelect(key)
    FM.SearchRequest(key, "c", "undercut")
    FM.SearchRequest(key, "c", "buy", true)
    H.same({ FM.SellPostState() }, { "post", "Post" }, "the checks of Undercut scan and Buying are not Selling's: Post stays on")
    FM.SearchRequestDrop("undercut")
    FM.SearchRequestDrop("buy")
    env.combat = true
    env.InCombatLockdown = function() return env.combat end
    env.clock = env.clock + 61
    FM.SellSelect(key)
    H.same({ FM.SellPostState() }, { "off", "Post", "In combat: the check waits." }, "a click asks, the bar says what it waits for")
    env.clock = env.clock + 60
    H.eq(FM.SellPostState(), "off", "a long fight: the check still waits, it did not fail")
    Answer(FM, LEATHER, { { 205, 100 } })
    H.same({ FM.SellPostState() }, { "off", "Post", "Not in combat: posting waits for its end." }, "checked: combat holds the post")
    env.combat = false
    H.same({ FM.SellPostState() }, { "post", "Post" }, "after the fight")
end)

H.test("sell tab: the first batch of a longer answer to its own search is a fresh price (review round 1)", function()
    local FM, env = Load(BAGS())
    FM.ahOpen = true
    -- another search's first batch before the tab asked: not its price
    FM.SearchLive(tostring(LEATHER), { { qty = 50, buyout = 300 * 50, owner = "?" } }, false)
    env.clock = env.clock + 1
    FM.SellSelect(tostring(LEATHER))
    H.eq(FM.SellPostState(), "off", "an earlier batch of another search does not count")
    env.clock = env.clock + 1
    FM.SearchLive(tostring(LEATHER), { { qty = 50, buyout = 205 * 50, owner = "?" } }, false)
    H.eq(FM.SellPostState(), "post", "the first batch of its own search: Post")
    H.eq(RowsByKey(FM)[tostring(LEATHER)].listAt, 204, "priced from it")
    H.eq(FM.live[tostring(LEATHER)], nil, "the full answers of the flip check are untouched")
end)

H.test("sell tab: a post of several items that makes progress is not cut off after 15 s (review round 1)", function()
    local FM, env = Load({ { id = SWORD, n = 1 }, { id = SWORD, n = 1 }, { id = SWORD, n = 1 } })
    FM.ahOpen = true
    FM.SellSelect(tostring(SWORD))
    Answer(FM, SWORD, { { 5000, 1 } }, nil, "i")
    FM.SellPostClicked()
    env.clock = env.clock + 10
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
    env.clock = env.clock + 10
    env.FireEvent("AUCTION_MULTISELL_UPDATE", 2, 3)
    env.clock = env.clock + 10
    FM.SellTick()
    H.eq(FM.sellState.post ~= nil, true, "30 s in, but progress 10 s ago: still posting")
    env.clock = env.clock + 16
    FM.SellTick()
    H.eq(FM.sellState.post, nil, "15 s without progress ends it")
end)

H.test("sell tab: after a post the row after it is selected, also when the item left the bags already (review round 1)", function()
    local FM, env = Load({ { id = SWORD, n = 1 }, { id = LEATHER, n = 20 }, { id = LINEN, n = 20 } })
    FM.ahOpen = true
    Snapshot(FM, SWORD, { { 5000, 1 } })
    Snapshot(FM, LEATHER, { { 205, 100 } })
    Snapshot(FM, LINEN, { { 50, 100 } })
    local order = {}
    for i, row in ipairs(FM.TableRowsOf("sell")) do order[i] = row.key end
    H.same(order, { tostring(SWORD), tostring(LEATHER), tostring(LINEN) }, "the list as shown: You get, largest first")
    FM.SellSelect(tostring(LEATHER)) -- the middle row: the top one was skipped on purpose
    Answer(FM, LEATHER, { { 205, 100 } })
    FM.SellPostClicked()
    table.remove(env.bags, 2) -- all the leather leaves the bags before the AH answers
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 3)
    H.eq(FM.sellState.selected, tostring(LINEN), "the row after it, not the top row")
end)

H.test("sell tab: while Confirm waits the bar shows that post, a new price does not move it (review round 2)", function()
    local FM, env = Load(BAGS())
    FM.ahOpen = true
    env.needsConfirm = true
    -- the bar, whose refresh (FM.SellUpdateBar) fills the form from the row (review round 3: the test must reach it)
    FM.SellCreateBar(env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    local written = {}
    FM.MoneyInput = { Enabled = function() end, Focused = function() return false end, Read = function() return -1 end,
        Write = function(_, copper) written[#written + 1] = copper end, Boxes = function() return {} end }
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    FM.SellSelect(tostring(LEATHER))
    Answer(FM, LEATHER, { { 205, 100 } })
    FM.SellPostClicked()
    H.eq(FM.SellPostState(), "confirm", "Confirm waits")
    env.clock = env.clock + 5
    Answer(FM, LEATHER, { { 199, 100 } }) -- a new answer: List at 1s 98c now
    written = {}
    FM.SellUpdateBar()
    H.same({ FM.sellState.form.price, FM.sellState.form.units }, { 204, 25 }, "the bar keeps the post Confirm sends")
    H.same(written, { 204 }, "the price box shows it too")
    FM.SellPostClicked()
    H.eq(Calls(env, "ConfirmPostCommodity")[1][5], 204, "and Confirm sends it")
end)

H.test("sell tab: a post of several items ends at the multisell count, never one auction early (review round 2)", function()
    local FM, env = Load({ { id = SWORD, n = 1 }, { id = SWORD, n = 1 }, { id = SWORD, n = 1 } })
    FM.ahOpen = true
    FM.SellSelect(tostring(SWORD))
    Answer(FM, SWORD, { { 5000, 1 } }, nil, "i")
    FM.SellPostClicked()
    -- the count before each created auction
    env.FireEvent("AUCTION_MULTISELL_UPDATE", 1, 3)
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
    env.FireEvent("AUCTION_MULTISELL_UPDATE", 2, 3)
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 2)
    H.eq(FM.sellState.post ~= nil, true, "two of three: still posting")
    env.FireEvent("AUCTION_MULTISELL_UPDATE", 3, 3)
    H.eq(FM.sellState.post, nil, "the third ends it")
end)

H.test("sell tab: Confirm posts only while its slot still holds that item with its units (review round 4)", function()
    local FM, env = Load(BAGS())
    FM.ahOpen = true
    env.needsConfirm = true
    FM.SellSelect(tostring(LEATHER))
    Answer(FM, LEATHER, { { 205, 100 } })
    FM.SellPostClicked()
    H.eq(FM.SellPostState(), "confirm", "Confirm waits for the stack of bag 0, slot 1")
    -- the bags are sorted: slot 1 holds the sword now
    env.bags[1], env.bags[5] = env.bags[5], env.bags[1]
    env.FireEvent("BAG_UPDATE_DELAYED")
    H.eq(FM.sellState.confirm, nil, "the Confirm is dropped")
    H.eq(FM.sellState.note.text, "Your bags changed while Confirm waited: nothing was posted, post it again.", "and says why")
    H.eq(#Calls(env, "ConfirmPostCommodity"), 0, "nothing confirmed")
    -- fewer units in the slot before the bags' event came: the click itself checks
    env.bags = BAGS()
    env.FireEvent("BAG_UPDATE_DELAYED")
    FM.SellPostClicked()
    H.eq(FM.SellPostState(), "confirm", "a new post waits for its Confirm")
    table.remove(env.bags, 1) -- 10 of the 25 units leave, no event yet
    FM.SellPostClicked()
    H.eq(#Calls(env, "ConfirmPostCommodity"), 0, "fewer units than the post: not confirmed")
    H.eq(FM.sellState.confirm, nil, "dropped")
end)

H.test("sell tab: Post checks that the slot still holds the item (review round 4)", function()
    local bags = BAGS()
    bags[6] = { id = LINEN, n = 30 }
    local FM, env = Load(bags)
    FM.ahOpen = true
    FM.SellSelect(tostring(LEATHER))
    Answer(FM, LEATHER, { { 205, 100 } })
    FM.SellPostState()
    env.bags[1], env.bags[6] = env.bags[6], env.bags[1] -- linen where leather was, the bags' event not yet here
    FM.SellPostClicked()
    H.eq(#Calls(env, "PostCommodity"), 0, "the linen in the slot is not posted as leather")
    H.eq(FM.sellState.note.text, "Your bags changed: click Post again.", "the bar says so")
    FM.SellPostClicked()
    local post = Calls(env, "PostCommodity")
    H.same({ #post, post[1] and post[1][2].slot }, { 1, 2 }, "the next click posts from where the leather is now")
end)

-- A Short Sword link with one bonus ID (its "of the ..." on Forever) and its name
local function SwordLink(bonus, name)
    return "|cff1eff00|Hitem:2488::::::::44:1485:::1:" .. bonus .. "::::::|h[Short Sword " .. name .. "]|h|r"
end
local EAGLE, MONKEY, WHALE = SwordLink(1001, "of the Eagle"), SwordLink(1002, "of the Monkey"), SwordLink(1003, "of the Whale")

-- Two Eagles and a Monkey in the bags of an item known for its variants
local function Variants(bags)
    local FM, env = Load(bags or { { id = SWORD, n = 1, link = EAGLE }, { id = SWORD, n = 1, link = MONKEY }, { id = SWORD, n = 1, link = EAGLE } })
    FM.R().items[tostring(SWORD)] = { v = 1 }
    -- one post takes the units of its own variant
    env.C_AuctionHouse.GetAvailablePostCount = function(loc)
        local n, link = 0, env.bags[loc.slot].link
        for _, b in ipairs(env.bags) do if b.link == link then n = n + b.n end end
        return n
    end
    return FM, env
end

-- The latest snapshot's gear of the sword: { { bonus, cheapest, auctions }, ... }; bonus nil: the link did not tell
local function Gear(FM, list)
    local out = {}
    for _, l in ipairs(list) do
        out[#out + 1] = (l[1] and (":1:" .. l[1]) or "") .. "=" .. FM.Enc(l[2]) .. ":" .. FM.Enc(l[3] or 1) .. ":3"
    end
    local last = FM.R().last
    last.gear = last.gear or {}
    last.gear[tostring(SWORD)] = table.concat(out, ";")
end

-- A full answer of the item: { { link (nil: not told), price, own }, ... }
local function Listed(FM, list, full)
    local rows = {}
    for i, l in ipairs(list) do
        rows[i] = { aid = i, auctionID = i, qty = 1, buyout = l[2], left = 3600, owner = l[3] and "@" or "?", link = l[1],
            bonus = l[1] and FM.LinkBonus(l[1]) or nil }
    end
    FM.SearchLive(tostring(SWORD), rows, full ~= false, "i")
end

local function Tip(FM, row)
    local lines = {}
    FM.SellTooltipLines({ AddLine = function(_, l) lines[#lines + 1] = Plain(l) end }, row)
    return table.concat(lines, "\n")
end

local function RowsById(FM)
    local out = {}
    for _, row in ipairs(FM.SellTabRows()) do out[row.id] = row end
    return out
end
local E_ID, M_ID = SWORD .. "/1001", SWORD .. "/1002"

H.test("sell tab: one row per variant held, named with its \"of the ...\"; an item without variants as before (FRV-504, FRV-744)", function()
    local FM = Variants()
    local rows = RowsById(FM)
    H.eq(#FM.SellTabRows(), 2, "the Eagles and the Monkey")
    H.same({ rows[E_ID].units, rows[E_ID].name, rows[E_ID].key }, { 2, "Short Sword of the Eagle", tostring(SWORD) }, "two Eagles, one row")
    H.same({ rows[M_ID].units, Plain(FM.SELL_COLUMNS[1].text(rows[M_ID])), FM.SELL_COLUMNS[1].sort(rows[M_ID]) },
        { 1, "Short Sword of the Monkey", "Short Sword of the Monkey" }, "the cell and the sort have the suffix")
    local plain = Load(BAGS())
    H.same({ RowsById(plain)[tostring(SWORD)].name, Plain(plain.SELL_COLUMNS[1].text(RowsById(plain)[tostring(SWORD)])) }, { nil, "Short Sword" }, "a plain item")
end)

H.test("sell tab: a variant follows its own listings, not a cheaper other one's; own auctions and unread links (FRV-504)", function()
    local FM = Variants()
    Gear(FM, { { nil, 900, 9 }, { 1001, 7000, 2 }, { 1002, 1400, 3 }, { 1003, 1200 } })
    local rows = RowsById(FM)
    H.same({ rows[E_ID].listAt, rows[E_ID].src, rows[E_ID].cheapest }, { 6999, "ah", 7000 }, "the Eagle from the snapshot's Eagles")
    H.same({ rows[M_ID].listAt, rows[M_ID].src }, { 1399, "ah" }, "the Monkey from its own")
    local tip = Tip(FM, rows[E_ID])
    H.eq(tip:find("2 other variants list from 12s 0c to 14s 0c.", 1, true) ~= nil, true, tip)
    H.eq(tip:find("9 listings left out: the AH did not tell their variant.", 1, true) ~= nil, true, tip)
    -- the live answer decides once it is newer; yours is never undercut
    Listed(FM, { { WHALE, 800 }, { nil, 850 }, { MONKEY, 1300, true }, { MONKEY, 1500 }, { EAGLE, 6000 }, { EAGLE, 6400, true } })
    rows = RowsById(FM)
    H.same({ rows[E_ID].listAt, rows[E_ID].src }, { 5999, "ah" }, "1c under the Eagle of another seller")
    H.same({ rows[M_ID].listAt, rows[M_ID].src }, { 1300, "own" }, "your own Monkey is cheaper")
    H.eq(Tip(FM, rows[E_ID]):find("1 listing left out", 1, true) ~= nil, true, "one listing not told")
    H.eq(rows[E_ID].youGet, math.floor(5999 * 2 * 0.95), "You get")
end)

H.test("sell tab: a variant nobody lists: its usual price, else an estimate from the others, never under the vendor (FRV-744)", function()
    local FM = Variants()
    local day = FM.UsualDay(FM.Now())
    local key = tostring(SWORD)
    FM.R().gearDays = { [tostring(day - 3)] = { [key] = "1001:" .. FM.Enc(6000) .. ";1002:" .. FM.Enc(900) },
        [tostring(day - 2)] = { [key] = "1001:" .. FM.Enc(8000) }, [tostring(day - 1)] = { [key] = "1001:" .. FM.Enc(6500) } }
    Gear(FM, { { 1002, 1400 }, { 1003, 1200 } })
    local row = RowsById(FM)[E_ID]
    H.same({ row.listAt, row.src, row.usual, row.estimate }, { 6500, "history", 6500, nil }, "the median of its days")
    -- a dear listing: 150% of the average of its days (68s 33c) at most (FRV-783), and the tooltip says so
    Gear(FM, { { 1001, 20000 } })
    row = RowsById(FM)[E_ID]
    H.same({ row.listAt, row.src, row.usual, row.usualDays }, { 10250, "blend", 6500, 3 }, "60s, 80s and 65s, not the 2g asked now")
    local dear = Tip(FM, row)
    H.eq(dear:find("(cheapest now 1g 99s 99c, its week 68s 33c from 3 days, 0 buyers in 8 hours)", 1, true) ~= nil, true, dear)
    H.eq(dear:find("Usual price:  65s 0c (from 3 days)", 1, true) ~= nil, true, dear)
    H.eq(row.youGet, math.floor(10250 * row.units * 0.95), "You get at List at")
    -- the buyers of the item's last 8 hours do not move it
    local demand = FM.ItemDemand
    FM.ItemDemand = function() return { buyers = { last8 = 30 } } end
    H.same({ FM.VariantPrice(key, "1001").listAt, FM.VariantPrice(key, "1001").src }, { 10250, "blend" }, "at most 150%")
    Gear(FM, { { 1001, 8001 } })
    H.eq(FM.VariantPrice(key, "1001").listAt, 7417, "half way from 68s 33c to 80s")
    Gear(FM, { { 1001, 6801 } })
    H.same({ FM.VariantPrice(key, "1001").listAt, FM.VariantPrice(key, "1001").src }, { 6800, "ah" }, "under the average: the price now")
    FM.ItemDemand = demand
    Gear(FM, { { 1001, 20000 } })
    -- no day of its own: the median of the others' cheapest
    FM.R().gearDays = nil
    H.same({ FM.VariantPrice(key, "").listAt, FM.VariantPrice(key, "").src }, { 20000, "est" }, "one without a suffix: an estimate")
    FM.R().last.gear[key] = FM.R().last.gear[key] .. ";1::1:28:5240=" .. FM.Enc(800) .. ":1:3"
    H.same({ FM.VariantPrice(key, "").listAt, FM.VariantPrice(key, "").src }, { 799, "ah" }, "or the listings told to have none")
    Gear(FM, { { 1002, 1400 }, { 1003, 1200 }, { 1004, 5000 } })
    row = RowsById(FM)[E_ID]
    H.same({ row.listAt, row.src, row.estimate, row.cheapest }, { 1400, "est", true, nil }, "the median of the others")
    H.eq(FM.SELL_COLUMNS[3].text(row):find("FF9933", 1, true) ~= nil, true, "in orange")
    H.eq(Tip(FM, row):find("the price is an estimate", 1, true) ~= nil, true, Tip(FM, row))
    H.eq(row.youGet ~= nil, true, "with a You get")
    -- a vendor pays 3s: at least 3s 16c, which nets that after the cut
    Gear(FM, { { 1002, 110 }, { 1003, 120 } })
    H.eq(RowsById(FM)[E_ID].listAt, 316, "never under the vendor's floor")
    -- nothing known at all: the floor, never empty
    FM.R().last.gear = {}
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 316, "est" }, "never empty")
    -- your own running auction of it, as the last read of your auctions has it: never undercut
    FM.R().owned = { me = { t = FM.Now() - 60, v = 2, list = "a:" .. key .. ":1:" .. FM.Enc(250) .. ":a:" .. FM.Enc(7200) .. ",b:" .. key
        .. ":1:" .. FM.Enc(100) .. ":a:" .. FM.Enc(7200), bonus = "a=1001,b=1002" } }
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 250, "own" }, "your Eagle's price, not the Monkey's")
    -- the feed's snapshot lists your own auctions among the others'
    Gear(FM, { { 1001, 250 } })
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 249, "ah" }, "a deep scan's 2s 50c is another seller's")
    FM.R().last.source = "api"
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 250, "own" }, "the feed's is your own: not undercut")
end)

H.test("sell tab: the first part of a long answer without the variant leaves the snapshot's price; a full one ends it (FRV-744)", function()
    local FM = Variants()
    FM.ahOpen = true
    Gear(FM, { { 1001, 7000 }, { 1002, 1400 } })
    FM.SellSelect(E_ID)
    Listed(FM, { { WHALE, 800 }, { MONKEY, 1500 } }, false)
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 6999, "ah" }, "further on there may be Eagles")
    Listed(FM, { { WHALE, 800 }, { MONKEY, 1500 } })
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 1150, "est" }, "none listed: an estimate from the two others")
end)

H.test("sell tab: a short answer without a variant nobody's scan saw: no price under what it shows, no word that none is listed (FRV-744)", function()
    local FM, env = Variants()
    local key = tostring(SWORD)
    FM.ahOpen = true
    Gear(FM, { { 1002, 1400 }, { 1003, 1200 }, { 1004, 9000 }, { 1005, 8000 } })
    FM.SellCreateBar(env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    FM.MoneyInput = { Enabled = function() end, Focused = function() return false end, Read = function() return 0 end,
        Write = function() end, Boxes = function() return {} end }
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    FM.SellSelect(E_ID)
    Listed(FM, { { WHALE, 800 }, { MONKEY, 1500 } }, false)
    local row = RowsById(FM)[E_ID]
    H.same({ row.listAt, row.src, row.p.short }, { 4700, "est", true }, "the scan's four others, not the two cheapest")
    local tip = Tip(FM, row)
    H.eq(tip:find("only the cheapest part of a long list", 1, true) ~= nil and not tip:find("none listed", 1, true) and not tip:find("Nobody lists", 1, true), true, tip)
    -- an estimate takes two clicks
    local state, _, why = FM.SellPostState()
    H.same({ state, why:find("Nobody", 1, true) }, { "armed", nil }, why)
    FM.SellPostClicked()
    H.eq(#Calls(env, "PostItem"), 0, "the first click only asks")
    H.eq(FM.SellPostState(), "post", "the second posts")
    FM.sellState.armed = nil
    FM.sellState.form.price, FM.sellState.form.priceSet = 4000, true
    H.eq(FM.SellPostState(), "post", "a typed price is yours: one click")
    FM.sellState.form.priceSet = nil
    -- no scan of it either: at least the price the part reached
    FM.R().last.gear = {}
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 1500, "est" }, "it is not listed under 15s")
    -- your own Eagle further down the list is not undercut
    FM.R().owned = { me = { t = FM.Now() - 60, v = 2, list = "a:" .. key .. ":1:" .. FM.Enc(20000) .. ":a:" .. FM.Enc(7200), bonus = "a=1001" } }
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 20000, "own" }, "yours")
    -- an auction of another character read days ago at 12s would be in the part that reaches 15s: it is gone, and so is
    -- an Eagle the scan saw at 14s
    FM.R().owned.alt = { t = FM.Now() - 600, v = 2, list = "b:" .. key .. ":1:" .. FM.Enc(1200) .. ":a:" .. FM.Enc(7200), bonus = "b=1001" }
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 20000, "own" }, "the gone one hides no dearer one")
    FM.R().owned.me = nil
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 1500, "est" }, "a gone own auction gives no price")
    Gear(FM, { { 1001, 1400 }, { 1004, 9000 } })
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 9000, "est" }, "nor does a gone listing of the scan")
    Gear(FM, { { 1001, 7000 }, { 1004, 9000 } })
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 6999, "ah" }, "one further on does")
    Listed(FM, { { WHALE, 800 }, { EAGLE, 1300, true }, { MONKEY, 1500 } }, false)
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 1300, "own" }, "your own in the part is cheaper than the scan's")
    Listed(FM, { { WHALE, 800 }, { MONKEY, 1500 } }, false)
    FM.R().owned, FM.R().last.gear = {}, {}
    FM.R().gearDays = { [tostring(FM.UsualDay(FM.Now()) - 1)] = { [key] = "1001:" .. FM.Enc(6500) } }
    row = RowsById(FM)[E_ID]
    H.same({ row.listAt, row.src }, { 6500, "history" }, "its usual price")
    H.eq(Tip(FM, row):find("none listed", 1, true), nil, "without saying that none is listed")
end)

-- Your running auctions as a read of them t seconds after now has them: { { key, price, bonus, bid only }, ... }; asked =
-- when that list was asked for
local function Owned(FM, t, list, asked)
    local rows, bonus, bids = {}, {}, {}
    for i, a in ipairs(list) do
        rows[i] = table.concat({ "p" .. i, a[1], "1", FM.Enc(a[2]), "a", FM.Enc(86400) }, ":")
        if a[3] then bonus[#bonus + 1] = "p" .. i .. "=" .. a[3] end
        if a[4] then bids[#bids + 1] = "p" .. i end
    end
    FM.R().owned = { [FM.PlayerName()] = { t = FM.Now() + t, v = 2, list = table.concat(rows, ","), bonus = table.concat(bonus, ","),
        bids = bids[1] and table.concat(bids, ",") or nil, q = asked or FM.Now() + t } }
end

-- FRV-828, review rounds 1 and 2 of PR 332: the item's buyers buy any variant, so your auctions of all of them count, also
-- those no snapshot or answer of the whole item tells of: at the AH a variant is searched alone
H.test("sell tab: a variant's Length counts what you have listed of the item, whichever the variant", function()
    local FM = Variants()
    local key = tostring(SWORD)
    -- 10 buyers a day; a Monkey at 13s 99c brings 13s 29c, 1s over what it cost: 1.67 of its 8h deposits of 60c
    FM.ItemDemand = function() return { buyers = { perDay = 10, last8 = 3 } } end
    FM.PaidBasis = function(_, n) return n, n * 1229, 0 end
    local function Monkey(why)
        local row = RowsById(FM)[M_ID]
        H.eq(row.listAt, 1399, why .. ": its price")
        return { row.duration, string.format("%.2f", row.lengthWhy.share) }
    end
    local function Scan(own)
        FM.R().last = { t = FM.R().last.t, fp = {} } -- a new snapshot
        Gear(FM, { { 1001, 7000, 2 }, { 1002, 1400, 3 } })
        Snapshot(FM, SWORD, { { 1400, 1 }, { 7000, 1 } }, own)
    end
    local four, five = {}, {}
    for i = 1, 4 do four[i], five[i] = { key, 7200, 1001 }, { key, 7200, 1001 } end
    five[5] = { key, 7200, 1003 }
    Scan()
    H.same(Monkey("none of yours"), { 2, "0.80" }, "none of yours: 80% sells, 8h")
    Owned(FM, -5, five)
    H.same(Monkey("your auctions"), { 1, "0.52" }, "four Eagles and a Whale of yours: 52% sells, 2h")
    -- the Monkey alone is searched, the snapshot is older
    FM.liveVariant[key] = { t = FM.Now(), only = true, kind = "i", list = {}, ladder = {}, qty = 1, unread = {},
        bonusAt = { ["1002"] = FM.Now() }, bonus = { ["1002"] = { { 1400, 1 } } } }
    H.eq(RowsById(FM)[M_ID].at, FM.Now(), "priced by that search")
    -- cancelled since the snapshot, which still has them
    Scan({ { 7200, 1 }, { 7201, 1 }, { 7202, 1 }, { 7203, 1 }, { 7204, 1 } })
    Owned(FM, -5, {})
    H.same(Monkey("cancelled"), { 2, "0.80" }, "none of yours is left: 8h")
    -- posted since the snapshot and the last read of your auctions
    Scan()
    Owned(FM, -120, {})
    FM.R().posts[#FM.R().posts + 1] = table.concat({ FM.Stamp(), FM.PlayerName(), key, FM.Enc(5), FM.Enc(1400), "2", "i" }, ",")
    H.same(Monkey("posted"), { 1, "0.52" }, "five Monkeys just posted: 2h")
    -- the post bar's row counts them the same way
    FM.ahOpen = true
    FM.SellSelect(M_ID)
    FM.SellPostState()
    H.eq(FM.sellState.form.duration, 1, "the bar starts at 2h")
end)

-- Eagles usually at 8s, one posted at a typed 14s after the answer
H.test("sell tab: List at knows your auctions read after the answer, one rule for a part, a full answer and a plain item (FRV-755)", function()
    local FM, env = Variants()
    local key, day = tostring(SWORD), FM.UsualDay(FM.Now())
    FM.ahOpen = true
    FM.R().gearDays = {}
    for i = 1, 3 do FM.R().gearDays[tostring(day - i)] = { [key] = "1001:" .. FM.Enc(800) } end
    local function Eagle()
        local row = RowsById(FM)[E_ID]
        return { row.listAt, row.src }
    end
    -- the AH sent the cheapest part of a long list, up to 15s, without an Eagle
    FM.SellSelect(E_ID)
    Listed(FM, { { WHALE, 700 }, { MONKEY, 1500 } }, false)
    H.same(Eagle(), { 800, "history" }, "a part: none of yours known")
    Owned(FM, -5, { { key, 1400, 1001 } })
    H.same(Eagle(), { 800, "history" }, "a part: read before it, an auction under 15s is gone")
    Owned(FM, 5, { { key, 1400, 1001 }, { key, 300, 1002 } })
    H.same(Eagle(), { 1400, "own" }, "a part: read after it, yours at 14s, not the Monkey's 3s")
    -- all of the list, with no Eagle
    Listed(FM, { { WHALE, 700 }, { MONKEY, 1500 } })
    H.same(Eagle(), { 1400, "own" }, "a full answer: read after it")
    Owned(FM, -5, { { key, 1400, 1001 } })
    H.same(Eagle(), { 800, "history" }, "a full answer: read before it")
    -- another seller's Eagle at 15s, half way back to the usual 8s: under yours, though nobody is cheaper than you
    Listed(FM, { { WHALE, 700 }, { EAGLE, 1501 } })
    local blend = Eagle()
    H.same({ blend[1] < 1400, blend[2] }, { true, "blend" }, "a full answer: over its last days")
    Owned(FM, 5, { { key, 1400, 1001 } })
    H.same(Eagle(), { 1400, "own" }, "never under yours while yours is the cheapest")
    H.eq(Tip(FM, RowsById(FM)[E_ID]):find("Your cheapest:  14s 0c", 1, true) ~= nil, true, "the tooltip names it")
    Listed(FM, { { WHALE, 700 }, { EAGLE, 701 } })
    H.same(Eagle(), { 700, "ah" }, "another seller is cheaper: 1c under that one")
    -- an item without variants
    local plain = Load(BAGS())
    local leather = tostring(LEATHER)
    local function Leather()
        local row = RowsByKey(plain)[leather]
        return { row.listAt, row.src, row.ownMin }
    end
    Answer(plain, LEATHER, { { 190, 50 } })
    Owned(plain, -5, { { leather, 150 } })
    H.same(Leather(), { 189, "ah", nil }, "a plain item: read before the answer, which shows none of yours")
    Owned(plain, 5, { { leather, 150 } })
    H.same(Leather(), { 150, "own", 150 }, "a plain item: read after it")
    Owned(plain, 5, { { leather, 250 } })
    H.same(Leather(), { 189, "ah", 250 }, "a dearer one of yours changes nothing")
    Answer(plain, LEATHER, {})
    H.same(Leather(), { 250, "own", 250 }, "nobody else lists it: at your price, not at the last one seen")
    -- the bid of an auction without a buyout is no price to list at
    Answer(plain, LEATHER, { { 190, 50 } })
    Owned(plain, 5, { { leather, 20, nil, true } })
    H.same(Leather(), { 189, "ah", nil }, "a bid alone")
    Owned(plain, 5, { { leather, 20, nil, true }, { leather, 150 } })
    H.same(Leather(), { 150, "own", 150 }, "beside one with a buyout")
end)

H.test("sell tab: List at knows what you just posted before any read of your auctions tells of it (FRV-755)", function()
    local FM, env = Variants({ { id = SWORD, n = 1, link = EAGLE }, { id = SWORD, n = 1, link = EAGLE } })
    local key, day = tostring(SWORD), FM.UsualDay(FM.Now())
    FM.ahOpen = true
    FM.R().gearDays = {}
    for i = 1, 3 do FM.R().gearDays[tostring(day - i)] = { [key] = "1001:" .. FM.Enc(800) } end
    local function Eagle()
        local row = RowsById(FM)[E_ID]
        return { row.listAt, row.src }
    end
    FM.SellSelect(E_ID)
    Listed(FM, { { WHALE, 700 }, { MONKEY, 1500 } }, false)
    H.same(Eagle(), { 800, "history" }, "before the post")
    FM.SellPostState()
    FM.sellState.form.price, FM.sellState.form.priceSet, FM.sellState.form.units = 1400, true, 1
    FM.SellPostClicked()
    H.eq(Calls(env, "PostItem")[1][6], 1400, "posted at the typed price")
    H.same(Eagle(), { 800, "history" }, "not yet created")
    table.remove(env.bags, 1)
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
    H.eq(FM.sellState.selected, E_ID, "the other one is next, its price still fresh")
    H.same(Eagle(), { 1400, "own" }, "at once: never under the one just posted")
    FM.SellPostState()
    H.eq(FM.sellState.form.price, 1400, "nor is the price the bar offers")
    -- a read asked for before the post lacks it, one asked for after it tells
    env.clock = env.clock + 4
    Owned(FM, 0, {}, env.clock - 5)
    H.same(Eagle(), { 1400, "own" }, "a list asked for before the post")
    Owned(FM, 0, {})
    H.same(Eagle(), { 800, "history" }, "one asked for since, without it: sold or cancelled")
    -- a plain item, and no read at all: the next search a minute later tells
    local plain, penv = Load(BAGS())
    local leather = tostring(LEATHER)
    plain.ahOpen = true
    plain.SellSelect(leather)
    Answer(plain, LEATHER, { { 205, 100 } })
    plain.SellPostState()
    plain.sellState.form.price, plain.sellState.form.priceSet, plain.sellState.form.units = 150, true, 10
    plain.SellPostClicked()
    penv.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 2)
    H.same({ RowsByKey(plain)[leather].listAt, RowsByKey(plain)[leather].ownMin }, { 150, 150 }, "a plain item")
    penv.clock = penv.clock + 61
    H.eq(RowsByKey(plain)[leather].listAt, 204, "forgotten after a minute")
    -- one the AH refused was never posted, of several items the first ones were
    local swords, senv = Load({ { id = SWORD, n = 1 }, { id = SWORD, n = 1 }, { id = SWORD, n = 1 } })
    swords.ahOpen = true
    swords.SellSelect(key)
    Answer(swords, SWORD, { { 5000, 1 } }, nil, "i")
    local function Post(price)
        swords.SellPostState()
        swords.sellState.form.price, swords.sellState.form.priceSet = price, true
        swords.SellPostClicked()
    end
    Post(4000)
    senv.FireEvent("AUCTION_HOUSE_POST_ERROR")
    H.eq(RowsByKey(swords)[key].listAt, 4999, "refused")
    Post(4000)
    senv.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
    senv.FireEvent("AUCTION_MULTISELL_FAILURE")
    H.eq(RowsByKey(swords)[key].listAt, 4000, "one of three made it")
end)

H.test("sell tab: a new read of your auctions draws the list again, not while a post is under way (FRV-755)", function()
    local FM = Load(BAGS())
    local drawn, shown = 0, "sell"
    FM.RefreshTable = function() drawn = drawn + 1 end
    FM.AHPageShown = function() return shown end
    FM.SellOwnedRead()
    H.eq(drawn, 1, "Selling shows")
    FM.sellState.post = {}
    FM.SellOwnedRead()
    FM.sellState.post, shown = nil, "buy"
    FM.SellOwnedRead()
    H.eq(drawn, 1, "no other time")
end)

H.test("sell tab: a variant is checked, priced and posted on its own (FRV-504)", function()
    local FM, env = Variants()
    FM.ahOpen = true
    Gear(FM, { { 1001, 7000 }, { 1002, 1400 } })
    FM.SellCreateBar(env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    FM.MoneyInput = { Enabled = function() end, Focused = function() return false end, Read = function() return 0 end,
        Write = function() end, Boxes = function() return {} end }
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    FM.SellSelect(M_ID)
    H.same({ #Calls(env, "SendSellSearchQuery"), FM.SellIsSelected(RowsById(FM)[M_ID]), FM.SellIsSelected(RowsById(FM)[E_ID]) },
        { 1, true, false }, "the Monkey's row alone is selected and checked")
    H.eq(FM.SellPostState(), "off", "Post waits for the answer")
    Listed(FM, { { WHALE, 800 }, { MONKEY, 1500 }, { EAGLE, 6000 } })
    FM.SellUpdateBar()
    H.eq(Plain(FM.sellState.bar.title:GetText()), "Short Sword of the Monkey", "the bar names it")
    H.same({ FM.sellState.form.units, FM.sellState.form.price }, { 1, 1499 }, "one Monkey at its own price")
    H.eq(FM.SellPostState(), "post", "Post")
    FM.SellPostClicked()
    local post = Calls(env, "PostItem")[1]
    H.same({ post[2].slot, post[4], post[6] }, { 2, 1, 1499 }, "the Monkey's slot")
    table.remove(env.bags, 2)
    env.FireEvent("BAG_UPDATE_DELAYED")
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 9)
    H.eq(Plain(FM.sellState.note.text), "Posted 1 Short Sword of the Monkey at 14s 99c for 8h.", "the note names it")
    H.eq(FM.sellState.selected, E_ID, "then the Eagles")
    H.eq(FM.SellPostState(), "post", "whose price the same answer told")
    -- a typed price under half the cheapest Eagle asks once more; the Whale at 8s does not count
    FM.sellState.form.price, FM.sellState.form.priceSet = 2500, true
    H.eq(FM.SellPostState(), "armed", "under half of 60s")
    FM.sellState.form.price = 5999
    FM.SellPostClicked()
    H.same({ Calls(env, "PostItem")[2][4], Calls(env, "PostItem")[2][6] }, { 2, 5999 }, "both Eagles in one post")
end)

H.test("sell tab: an estimate can be posted, the bar says what it is; an answer of the variant alone counts too (FRV-744)", function()
    local FM = Variants()
    FM.ahOpen = true
    FM.SellSelect(E_ID)
    Listed(FM, { { WHALE, 800 }, { MONKEY, 1500 } })
    local kind, _, why = FM.SellPostState()
    H.same({ kind, why, FM.sellState.form.price }, { "armed", "Nobody lists this variant: an estimate, Post asks once more.", 1150 }, "marked")
end)

H.test("sell tab: a price stays what it was when the bar took it, an estimate or none, whatever is listed later (FRV-933)", function()
    local FM, env = Variants()
    FM.ahOpen = true
    FM.SellSelect(E_ID)
    Listed(FM, { { WHALE, 800 }, { MONKEY, 1500 } })
    FM.SellPostState()
    env.clock = env.clock + 30
    Listed(FM, { { WHALE, 800 }, { EAGLE, 1200 }, { MONKEY, 1500 } })
    local kind, _, why = FM.SellPostState()
    H.eq(RowsById(FM)[E_ID].estimate, nil, "the row's price is a listing's now")
    H.same({ kind, why, FM.sellState.form.price }, { "armed", "Nobody lists this variant: an estimate, Post asks once more.", 1150 }, "the bar's is still the estimate: two clicks")
    -- and the other way round
    FM.SellSelect(E_ID)
    FM.SellCheckAgain()
    env.clock = env.clock + 1
    Listed(FM, { { WHALE, 800 }, { EAGLE, 1200 }, { MONKEY, 1500 } })
    H.same({ FM.SellPostState(), FM.sellState.form.price }, { "post", 1199 }, "Refresh: the listing's")
    env.clock = env.clock + 30
    Listed(FM, { { WHALE, 800 }, { MONKEY, 1500 } })
    H.eq(RowsById(FM)[E_ID].estimate, true, "the row's price is an estimate now")
    H.same({ FM.SellPostState(), FM.sellState.form.price }, { "post", 1199 }, "the bar's is none: one click")
end)

H.test("sell tab: an item found to have variants by its check keeps its selection; a link not loaded is read again (FRV-744)", function()
    local FM, env = Load({ { id = SWORD, n = 1, link = EAGLE } })
    FM.ahOpen = true
    FM.SellSelect(tostring(SWORD))
    FM.R().items[tostring(SWORD)] = { v = 1 } -- the answer showed two names
    Listed(FM, { { WHALE, 800 }, { EAGLE, 6000 } })
    H.eq(FM.SellPostState(), "post", "the row of its variant is selected")
    H.same({ FM.sellState.selected, FM.sellState.form.price }, { E_ID, 5999 }, "at the variant's price")
    env.bags[1].link = "|cff1eff00|Hitem:2488::::::::44:1485:::1:1001::::::|h[]|h|r"
    env.FireEvent("BAG_UPDATE_DELAYED")
    H.eq(RowsById(FM)[SWORD .. "/?"] ~= nil, true, "a name not loaded: its variant is not told")
    H.eq(RowsById(FM)[SWORD .. "/?"].listAt ~= nil, true, "still with a price")
    env.bags[1].link = EAGLE
    env.FlushTimers()
    H.eq(RowsById(FM)[E_ID] ~= nil, true, "a second later it is named")
end)

H.test("sell tab: another variant in the slot drops Confirm and stops Post; a typed price stays with its variant (review round 6)", function()
    local FM, env = Variants({ { id = SWORD, n = 1, link = EAGLE }, { id = SWORD, n = 1, link = MONKEY } })
    FM.ahOpen = true
    env.needsConfirm = true
    FM.SellSelect(E_ID)
    Listed(FM, { { EAGLE, 5000 }, { MONKEY, 3000 } })
    FM.SellPostState()
    FM.sellState.form.price, FM.sellState.form.priceSet = 50000, true -- 5g typed for the Eagle
    FM.SellPostClicked()
    H.eq(FM.SellPostState(), "confirm", "Confirm waits for the Eagle in slot 1")
    env.bags[1], env.bags[2] = env.bags[2], env.bags[1] -- sorted: the Monkey in slot 1
    env.FireEvent("BAG_UPDATE_DELAYED")
    H.eq(FM.sellState.confirm, nil, "another variant in the slot: the Confirm is dropped")
    H.eq(#Calls(env, "ConfirmPostItem"), 0, "nothing confirmed")
    env.needsConfirm = false
    FM.SellPostState()
    H.same({ FM.sellState.form.price, FM.sellState.selected }, { 50000, E_ID }, "the Eagle keeps its typed price")
    -- the slot changes again before the bags' event: Post checks the variant too
    env.bags[1], env.bags[2] = env.bags[2], env.bags[1]
    FM.SellPostClicked()
    H.eq(#Calls(env, "PostItem"), 1, "only the first post went out")
    H.eq(FM.sellState.note.text, "Your bags changed: click Post again.", "the Monkey is not posted at the Eagle's price")
end)

H.test("variants: one price per variant and day from the day's first snapshot with gear data, kept 7 days (FRV-744)", function()
    local FM, env = Variants()
    local r, key = FM.R(), tostring(SWORD)
    local day = FM.UsualDay(FM.Now())
    r.gearDays = { [tostring(day - 8)] = { [key] = "1001:5" }, [tostring(day - 7)] = { [key] = "1001:5" } }
    Gear(FM, { { nil, 900 }, { 1001, 7000 }, { 1002, 1400 } })
    r.last.gear[key] = r.last.gear[key] .. ";1:1:1001:1:28:5240=" .. FM.Enc(6500) .. ":1:3" -- the same Eagle of another level
    r.last.gear["77"] = "=5:1:3;1::1:28:5240=6:1:3"
    FM.RecordVariantDay(r.last)
    env.FlushTimers()
    H.same(r.gearDays, { [tostring(day - 7)] = { [key] = "1001:5" },
        [tostring(FM.UsualDay(r.last.t))] = { [key] = "1001:" .. FM.Enc(6500) .. ";1002:" .. FM.Enc(1400) } },
        "the cheapest of each, none of gear without variants, the eighth day gone")
    Gear(FM, { { 1001, 100 } })
    FM.RecordVariantDay(r.last)
    env.FlushTimers()
    H.eq(r.gearDays[tostring(FM.UsualDay(r.last.t))][key]:find(FM.Enc(6500), 1, true) ~= nil, true, "once a day")
    FM.RecordVariantDay({ t = FM.Now() })
    H.eq(FM.VariantUsual(key, "1001"), FM.Dec("5"), "the days before today count")
    H.eq(FM.VariantUsual(key, "1002"), 1400, "without any, today's")
end)

H.test("sell tab: the bar's Deposit, You get and Profit follow what it holds, Max sets all units (FRV-731)", function()
    local FM, env = Load(BAGS())
    FM.ahOpen = true
    FM.PaidBasis = function(key, n)
        if key == tostring(LEATHER) then return n, n * 100, 0 end
        return 0, 0, 0
    end
    Snapshot(FM, LEATHER, { { 205, 100 } })
    Snapshot(FM, SWORD, { { 5000, 1 } })
    local written
    FM.MoneyInput = { Enabled = function() end, Focused = function() return false end, Read = function() return written or -1 end,
        Write = function(_, copper) written = copper end, Boxes = function() return {} end }
    local make = env.CreateFrame
    env.CreateFrame = function(...) -- the scripts kept, for the click on Max
        local f = make(...)
        f.scripts = {}
        f.SetScript = function(self, name, fn) self.scripts[name] = fn end
        return f
    end
    FM.SellCreateBar(env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    local bar = FM.sellState.bar
    FM.SellSelect(tostring(LEATHER))
    Answer(FM, LEATHER, { { 205, 100 } })
    FM.SellUpdateBar()
    local function Shown() return { Plain(bar.deposit:GetText()), Plain(bar.get:GetText()), Plain(bar.profit:GetText()) } end
    local row = RowsByKey(FM)[tostring(LEATHER)]
    local function Money(v) return Plain(FM.FormatMoney(v)) end
    H.same(Shown(), { Money(row.deposit), Money(row.youGet), Money(row.profit) }, "the defaults: the row's numbers")
    H.eq(bar.units:GetText(), "25", "the box holds the number alone")
    local form = FM.sellState.form
    form.units, form.price, form.priceSet = 12, 50, true
    FM.SellUpdateBar()
    H.same(Shown(), { Money(3 * 12), Money(570), Money(570 - 1200) }, "half the units at another price")
    H.eq(bar.profit:GetText():find("FF5555", 1, true) ~= nil, true, "a loss in red")
    bar.max.scripts.OnClick(bar.max)
    H.eq(FM.sellState.form.units, 25, "Max: all in your bags")
    FM.SellSelect(tostring(SWORD))
    FM.SellUpdateBar()
    H.eq(Shown()[3], "-", "what it cost is not known: no Profit")
end)

H.test("sell tab: the starting bid goes with an item's post and its confirm, from 1c to under the price; off and empty as before (FRV-810)", function()
    -- one post of the sword (listed at 5000: List at 4999): the arguments after the location, or why it is off
    local function Post(on, bid, confirm)
        local FM, env = Load(BAGS())
        FM.GetSettings().tableSellBid = on
        FM.ahOpen, env.needsConfirm = true, confirm
        FM.SellSelect(tostring(SWORD))
        Answer(FM, SWORD, { { 5000, 1 } }, nil, "i")
        FM.SellPostState() -- (the bar's form of the row)
        FM.sellState.form.bid = bid
        FM.SellPostClicked()
        local call = Calls(env, "PostItem")[1]
        if not call then return select(3, FM.SellPostState()) end
        local args = { call[3], call[4], call[5] or false, call[6] }
        if confirm then
            FM.SellPostClicked()
            local again = Calls(env, "ConfirmPostItem")[1]
            H.same({ again[2], again[3], again[4], again[5] or false, again[6] }, { call[2], unpack(args) }, "the confirm: the same arguments")
        end
        env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
        return args, FM.sellState.note.text
    end
    H.eq(H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua" }).DEFAULTS.tableSellBid, false, "off by default")
    H.same((Post(false, 100)), { 2, 1, false, 4999 }, "off: no bid, whatever the form held")
    H.same((Post(true, nil)), { 2, 1, false, 4999 }, "on, empty: a buyout only")
    local args, note = Post(true, 100)
    H.same({ args, note:find("bids from", 1, true) ~= nil }, { { 2, 1, 100, 4999 }, true }, "a bid under the price")
    H.same((Post(true, 4998, true)), { 2, 1, 4998, 4999 }, "1c under it, with the AH's confirm")
    H.same((Post(true, nil, true)), { 2, 1, false, 4999 }, "no bid, with the confirm")
    H.eq(Post(true, 4999), "Bid: less than the price.", "at the price")
    H.eq(Post(true, 9000), "Bid: less than the price.", "above it")
    H.eq(Post(true, 0), "Bid: at least 1c, or empty.", "a typed 0")
    -- a commodity takes none; the next row starts without one
    local FM, env = Load(BAGS())
    FM.GetSettings().tableSellBid = true
    FM.ahOpen = true
    FM.SellSelect(tostring(LEATHER))
    Answer(FM, LEATHER, { { 205, 100 } })
    FM.SellPostState()
    FM.sellState.form.bid = 100000
    FM.SellPostClicked()
    H.same({ #Calls(env, "PostCommodity"), Calls(env, "PostCommodity")[1][5] }, { 1, 204 }, "a commodity: posted, four arguments")
    env.FireEvent("AUCTION_HOUSE_AUCTION_CREATED", 1)
    FM.SellSelect(tostring(SWORD))
    FM.SellPostState()
    H.eq(FM.sellState.form.bid, nil, "another row: empty")
end)

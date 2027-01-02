-- ForeverFreeMarket ui/sell/ over trade/calc/SellShare.lua's FM.SellListing (selllisting_test.lua): the Sell tab (FRV-50).
-- Rules:
--   * one row per item of your bags that can go to the AH: soulbound, bind on pickup and quest items never show; the
--     units of all its stacks summed, the bank's in the row tooltip
--   * List at and Length are the price rule's (FRV-1024): List at is the price of the row tooltip's line of that Length,
--     never under "Sell at least" (1s for an item that does not stack) and never under your own cheapest auction, also with
--     another seller at exactly your price (FRV-912); You get = all units after 5%
--   * a row the rule names no price for has the stand-in's numbers (FRV-1313) and the reason in its tooltip and under the bar; after
--     a post the selection passes it by, a click selects it: Post posts it, Check price stands where it loses money
--   * the bar's Length follows the row's until you choose one, and its price is the one of that length; an answer that moves
--     either stops Post for half a second
--   * at the AH a selected row is searched once through the shared queue and priced from the answer (FRV-933): Post is off
--     until it comes, then the bar keeps its price and Post stays on, however old it gets and whatever else is searched;
--     without an answer in 8 s, or after a failed check, Post goes on with the last price known and the bar says how old
--   * no row is selected when the AH opens or after it closed
--   * Post calls PostCommodity(location, duration, units, unit price) or PostItem(location, duration, units, nil,
--     buyout per item) from the button's click and nothing else; the next row is selected at once and Post takes no click
--     for half a second (FRV-1039). What became of a post its units tell: they leave the bags (BAG_UPDATE_DELAYED), then the
--     bar says "Posted ..."; no event of the AH and no timer does. Its other rules: sellsent_test.lua
--   * FRV-810: with "Starting bid on the Selling tab" on, the bar's Bid is PostItem's 4th argument and the confirm's: from 1c to
--     under the price, else Post says why; never with a commodity, off or with an empty box
--   * needsConfirmation: the button reads "Confirm", Blizzard's warning popup is hidden, the next click confirms with
--     the same arguments
--   * guards: a single item under 1s, a price that nets less than a vendor pays, a price under half the cheapest
--     listing (a second click on "Post at <price>?"), the deposit over your gold, the throttle, combat, a closed AH
--   * review round 1 of PR 100: while Confirm waits the bar's inputs are locked; the first batch of a longer answer
--     to the tab's own search is a fresh price (another search's batch is not); after a post the row after it in the
--     list is selected
--   * review round 2 of PR 100: while a post waits for Confirm the bar shows that post, also after a new price
--   * FRV-504, FRV-744: an item with "of the ..." variants has a row per variant held (id = key/bonus IDs), named by the
--     bag's link and priced from that variant's listings and usual price alone (trade/Variants.lua, r.gearDays); without
--     either an estimate from the others, orange and never under the vendor's floor
--   * review round 6 of PR 100: Confirm is dropped and Post stops when the slot holds another variant of the same item
--   * FRV-731: the bar's Deposit, You get and Profit are those of the units, price and length in it; Max sets all units
--   * review round 4 of PR 100: Confirm posts only while its slot still holds that item with its units: a stack moved
--     (another item in the slot) or fewer units drop the Confirm with a note and post nothing; Post checks the slot's
--     item too
-- The searches and posts run at the test Auction House (tests/lib/test_ah.lua); the tests of a price rule hand it its listings.
-- Whether the client takes the posts from this button is the in-game test's job.

local H = require("harness")
local AH = require("test_ah")
local Sc = require("ah_scene")
local F = require("fixtures")
local Dropdown = require("dropdown")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/AHTraffic.lua",
    "scan/AHClicks.lua", "scan/Ledger.lua", "scan/Search.lua", "scan/SearchQueue.lua", "scan/Auctionator.lua", "trade/sources/", "trade/Week.lua",
    "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/Confidence.lua", "trade/Crafts.lua", "trade/Cost.lua", "trade/Variants.lua",
    "ui/Tooltip.lua", "ui/Filters.lua", "ui/sell/" }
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

-- The same for the test Auction House, the sword with its "of the ..." variants (their bonus IDs: 1001 to 1003)
local EAGLE, MONKEY, WHALE = 1, 2, 3
local ITEMS = {}
for id, i in pairs(INFO) do ITEMS[id] = { name = i[1], stack = i[2], vendor = i[3], class = 15 } end
ITEMS[SWORD].class, ITEMS[SWORD].gear, ITEMS[SWORD].level = 2, true, 22
ITEMS[SWORD].variants = { [EAGLE] = { name = "Short Sword of the Eagle", bonus = 1001 },
    [MONKEY] = { name = "Short Sword of the Monkey", bonus = 1002 },
    [WHALE] = { name = "Short Sword of the Whale", bonus = 1003 } }

-- Selling's files at the test AH (tests/lib/test_ah.lua), with these bags: { id =, n =, bound =, variant = } a slot. The AH
-- counts as closed until a test sets FM.ahOpen (scan/DeepScan.lua does it, which is left out)
local function Load(bags, options)
    local o = { clock = 1767225600 + NOW_MINUTES * 60, frame = 0.1, money = 1000000, items = ITEMS,
        deposit = function(id, length, n) return (ITEMS[id].stack > 1 and 3 or 60) * (length == 3 and 3 or 1) * n end }
    for k, v in pairs(options or {}) do o[k] = v end
    local w = AH.With(FILES, o)
    local FM, env = w.FM, w.env
    FM.InitializeSavedData()
    for _, b in ipairs(bags) do w.Give(b.id, b.n, b) end
    env.C_Item.GetItemInfo = function(id)
        local i = INFO[id]
        if not i then return nil end
        return i[1], nil, 1, 1, 1, "", "", i[2], "", 0, i[3], 0, 0, i[4]
    end
    local names = FM.R().names
    for id, i in pairs(INFO) do names[tostring(id)] = i[1] end
    FM.R().last = { t = env.clock - 600, fp = {} }
    env.C_Timer.NewTicker(1, function() FM.SellTick() end) -- (Selling's own clock is a frame, which the base stubs never show)
    FM.SearchHook() -- (the AddOn sees every search that goes out)
    env.hidden = {}
    env.StaticPopup_Hide = function(which) env.hidden[#env.hidden + 1] = which end
    -- the table: the rows as it shows them (You get, largest first)
    FM.AHPageShown = function() return "sell" end
    FM.RefreshTable = function() end
    FM.TableRowsOf = function()
        local rows = FM.SellTabRows()
        table.sort(rows, function(a, b) return (a.youGet or 0) > (b.youGet or 0) end)
        return rows
    end
    return FM, w
end

-- Others' auctions in the latest snapshot: { unit, qty } levels; own: { unit, qty } of yours
local function Snapshot(FM, key, levels, own)
    local fps = {}
    for _, l in ipairs(levels) do fps[#fps + 1] = F.Fingerprint({ owner = "?", count = l[2], buyout = l[1] * l[2], band = 3 }) end
    for _, l in ipairs(own or {}) do fps[#fps + 1] = F.Fingerprint({ owner = "@", count = l[2], buyout = l[1] * l[2], band = 3 }) end
    FM.R().last.fp[tostring(key)] = table.concat(fps, ",")
end

-- The AH has just these listings of an item now, others' levels and own ones of yours, each { unit, qty, variant = }
local function Lists(w, item, levels, own)
    for _, a in ipairs(w.server.Truth(item)) do
        if a.owner == "me" then w.MyExpires(a.id) end
    end
    w.List(item, levels)
    for _, l in ipairs(own or {}) do w.MyAuction(item, l[1], l[2], 8, l) end
end

-- Anyone's search of the item (Blizzard's page, another AddOn), until the AddOn has read its answer
local function Searched(w, item, variant)
    H.eq(w.Search(item, 10, variant), true, "somebody's search is answered")
    w.Run(0.7)
end

-- Our search on its way (of that "of the ..." variant) is answered and read, and the next message may go
local function Answered(w, item, variant)
    local bonus = variant and tostring(ITEMS[item].variants[variant].bonus)
    H.eq(w.FM.SearchRequestState(tostring(item), "sell", bonus) ~= nil, true, "our search is on its way")
    local function Done() return not w.FM.SearchRequestState(tostring(item), "sell", bonus) and w.Ready() end
    H.eq(w.Until(Done, 10), true, "it is answered")
end

-- The AH has these listings when our search that goes out now reaches it
local function Answer(w, item, levels, own, variant)
    Lists(w, item, levels, own)
    Answered(w, item, variant)
end

-- The click on Post
local function Click(w)
    w.inClick = true
    w.FM.SellPostClicked()
    w.inClick = nil
end

-- The server has taken the posts: their units left the bags
local function Taken(w)
    local n = #w.server.posted
    H.eq(w.Until(function() return #w.server.posted > n and w.Ready() end, 5), true, "the server took the post")
end

-- How many searches of an item went out, by its key or by the Sell page's call
local function Searches(w, item)
    local n = 0
    for _, name in ipairs({ "SendSearchQuery", "SendSellSearchQuery" }) do
        for _, call in ipairs(w.Calls(name)) do
            if not item or call.args[1].itemID == item then n = n + 1 end
        end
    end
    return n
end

-- A button that changed its meaning takes no click for half a second (FRV-1041): the player looks at it
local function Look(w) w.Run(0.5) end

-- A text without its color codes
local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function RowsByKey(FM)
    local out = {}
    for _, row in ipairs(FM.SellTabRows()) do out[row.key] = row end
    return out
end

local BAGS = function()
    return { { id = LEATHER, n = 10 }, { id = LEATHER, n = 15 }, { id = HEARTH, n = 1, bound = true }, { id = BOP, n = 1 },
        { id = SWORD, n = 1 } }
end

-- what the line under Selling's bar means (FRV-1257)
local YELLOW, WHITE, ORANGE = "|cFFFFD100", "|cFFFFFFFF", "|cFFFF9933"

H.test("sell tab: the sellable items of your bags with List at, Length, Deposit and You get", function()
    local FM = Load(BAGS())
    Snapshot(FM, LEATHER, { { 205, 100 }, { 230, 40 } })
    Snapshot(FM, SWORD, { { 5000, 1 } })
    local rows = RowsByKey(FM)
    H.eq(rows[tostring(HEARTH)], nil, "a soulbound item never shows")
    H.eq(rows[tostring(BOP)], nil, "nor one bind on pickup")
    local leather = rows[tostring(LEATHER)]
    H.same({ leather.units, leather.listAt, leather.src }, { 25, 204, "ah" }, "both stacks; 1c under the cheapest of others")
    H.eq(leather.duration, 3, "a small deposit: the longest one earns it")
    H.eq(leather.youGet, math.floor(204 * 25 * 0.95), "You get after the 5% cut")
    H.eq(leather.deposit, FM.Deposit(tostring(LEATHER), 25, 3), "the estimate away from the AH")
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

H.test("sell tab: never under your own cheapest auction, a price the vendor beats says so, a newer search wins", function()
    local FM, w = Load(BAGS())
    Snapshot(FM, LEATHER, { { 205, 100 } }, { { 150, 20 } })
    Snapshot(FM, SWORD, { { 40, 1 } })
    local leather = RowsByKey(FM)[tostring(LEATHER)]
    H.same({ leather.listAt, leather.src, leather.ownMin }, { 204, "ah", 150 }, "over yours, 1c under the others")
    local sword = RowsByKey(FM)[tostring(SWORD)]
    H.same({ sword.listAt, sword.youGet, sword.why }, { 100, 95, "vendor" }, "a vendor pays 3s: the 1s an auction must ask, and why")
    -- a search newer than the snapshot prices the row
    Lists(w, LEATHER, { { 190, 50 } })
    Searched(w, LEATHER)
    H.same({ RowsByKey(FM)[tostring(LEATHER)].listAt, RowsByKey(FM)[tostring(LEATHER)].src }, { 189, "ah" },
        "the newer search's cheapest of others, none of yours in it")
end)

H.test("sell tab: another seller at exactly your price is not cheaper: List at is that price, not 1c under yours (FRV-912)", function()
    local FM, w = Load(BAGS())
    FM.VendorPays = function() end -- (the 1s an auction must ask is the least here)
    local function At(id)
        local row = RowsByKey(FM)[tostring(id)]
        return { row.listAt, row.src }
    end
    -- the latest snapshot: a commodity and an item sold per auction
    Snapshot(FM, LEATHER, { { 150, 100 }, { 205, 10 } }, { { 150, 20 } })
    Snapshot(FM, SWORD, { { 5000, 1 } }, { { 5000, 1 } })
    H.same(At(LEATHER), { 150, "own" }, "a commodity: not 1s 49c")
    H.same(At(SWORD), { 5000, "own" }, "an item sold per auction: not 49s 99c")
    -- one copper cheaper than you is cheaper
    local function Other(id, unit, own)
        FM.R().last = { t = FM.R().last.t, fp = {} } -- a new snapshot
        Snapshot(FM, id, { { unit, 1 } }, { { own, 1 } })
        return At(id)
    end
    H.same(Other(LEATHER, 149, 150), { 148, "ah" }, "a commodity: 1c under the one who is cheaper")
    H.same(Other(SWORD, 4999, 5000), { 4998, "ah" }, "an item sold per auction: the same")
    -- at the 1s floor List at cannot go under the other seller, whose price is still the cheaper one
    H.same(Other(SWORD, 100, 101), { 100, "ah" }, "1s against your 1s 1c")
    H.same(Other(SWORD, 100, 100), { 100, "own" }, "both at 1s")
    -- a search newer than the snapshot
    Lists(w, LEATHER, { { 190, 50 } }, { { 190, 20 } })
    Searched(w, LEATHER)
    H.same(At(LEATHER), { 190, "own" }, "from a search")
end)

H.test("sell tab: at the AH a row is searched, Post waits for the answer and posts what the bar shows", function()
    local FM, w = Load(BAGS())
    Snapshot(FM, LEATHER, { { 205, 100 } })
    Snapshot(FM, SWORD, { { 5000, 1 } })
    Lists(w, SWORD, { { 5000, 1 } })
    FM.ahOpen = true
    FM.SellSelect(tostring(LEATHER))
    H.eq(#w.Calls("SendSearchQuery"), 1, "selecting it at the AH searches the commodity")
    H.same({ FM.SellPostState() }, { "off", "Post", "Checking the price at the AH...", WHITE }, "Post waits for the answer")
    Click(w)
    H.eq(#w.Calls("PostCommodity"), 0, "a click meanwhile does nothing")
    Answer(w, LEATHER, { { 205, 100 } })
    H.eq(FM.SellPostState(), "post", "checked: Post")
    Click(w)
    local post = w.Calls("PostCommodity")
    H.eq(#post, 1, "one post")
    H.same({ post[1].post.slot, post[1].args }, { 1, { LEATHER, 3, 25, 204 } },
        "its first stack, 24h, all 25 units, List at per unit")
    H.same({ FM.SellPostState() }, { "off", "Post", "Sent. The next post in a moment.", WHITE }, "no second click in the same moment")
    H.eq(Plain(FM.sellState.note.text), "Sent: 25 Light Leather at 2s 4c for 24h.", "the bar says what was sent")
    -- the next row is selected, and searched as soon as the AH takes the next message
    H.eq(FM.sellState.selected, tostring(SWORD), "the next row is selected")
    H.eq(w.Until(function() return #w.server.posted == 1 end, 3), true, "the server takes the post")
    H.eq(Plain(FM.sellState.note.text), "Posted 25 Light Leather at 2s 4c for 24h.", "the units left the bags: posted")
    w.Run(1)
    H.eq(Searches(w, SWORD), 1, "the next row is searched")
    -- nothing else ever posts: events, the clock, more answers
    Answered(w, SWORD)
    Searched(w, SWORD)
    w.Run(5)
    H.eq(#w.Calls("PostCommodity") + #w.Calls("PostItem"), 1, "no post without a click")
    -- the item: PostItem with the buyout per item
    Click(w)
    local item = w.Calls("PostItem")
    H.same({ item[1].args, item[1].post.bid or "none" }, { { SWORD, 3, 1, 4999 }, "none" }, "PostItem: 24h, 1, no bid, the buyout")
end)

H.test("sell tab: the AH opening and the time send no search, a click one, a post one of the next row (FRV-729)", function()
    local FM, w = Load({ { id = LEATHER, n = 20 }, { id = SWORD, n = 1 }, { id = LINEN, n = 20 } })
    Snapshot(FM, LEATHER, { { 205, 100 } })
    Snapshot(FM, SWORD, { { 3000, 1 } })
    Snapshot(FM, LINEN, { { 50, 100 } })
    Lists(w, LEATHER, { { 205, 100 } })
    Lists(w, SWORD, { { 3000, 1 } })
    Lists(w, LINEN, { { 50, 100 } })
    FM.SellSelect(tostring(LEATHER)) -- selected before the visit
    FM.ahOpen = true
    w.Fire("AUCTION_HOUSE_SHOW")
    w.Run(120)
    H.eq(Searches(w), 0, "the AH opens: nothing")
    H.eq(FM.sellState.selected, nil, "and no row is selected, as on Blizzard's page")
    FM.SellSelect(tostring(LEATHER))
    H.eq(Searches(w), 1, "the click searches it")
    Answer(w, LEATHER, { { 205, 100 } })
    FM.SellSelect(tostring(LEATHER))
    H.eq(Searches(w), 1, "clicked again within a minute: not again")
    Click(w)
    Taken(w)
    w.Run(1)
    H.eq(Searches(w), 2, "posted: the next row once")
    w.Run(300)
    H.eq(Searches(w), 2, "and nothing in the five minutes after")
    H.eq(FM.SellPostState(), "post", "Post is still on")
    w.Fire("AUCTION_HOUSE_CLOSED")
    H.same({ FM.sellState.selected, FM.sellState.form }, { nil, nil }, "the AH closed: no row stays selected")
end)

H.test("sell tab: checked once, Post stays on: no age, no other search and no later answer greys it or moves its price (FRV-933)", function()
    local FM, w = Load(BAGS())
    Snapshot(FM, LEATHER, { { 205, 100 } })
    FM.ahOpen = true
    FM.SellCreateBar(w.env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    FM.MoneyInput = { Enabled = function() end, Focused = function() return false end, Read = function() return 0 end,
        Write = function() end, Boxes = function() return {} end }
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    FM.SellSelect(tostring(LEATHER))
    Lists(w, LEATHER, { { 205, 100 } })
    H.eq(w.Until(function() return FM.SellPostState() == "post" end, 5), true, "checked")
    FM.SellUpdateBar()
    H.same({ FM.SellPostState() }, { "post", "Post" }, "Post is on")
    H.eq(Plain(FM.sellState.bar.line:GetText()), "Price checked 0s ago.", "the bar says when")
    w.Run(45)
    FM.SellUpdateBar()
    H.eq(Plain(FM.sellState.bar.line:GetText()), "Price checked 45s ago.", "it ages")
    for i = 1, 20 do
        w.Run(30)
        if i == 5 then -- somebody else's search of the item
            Lists(w, LEATHER, { { 150, 40 } })
            Searched(w, LEATHER)
        end
        if i == 9 then -- (Undercut scan's; Post waits only while its message holds the throttle)
            FM.SearchRequest(tostring(LEATHER), "c", "undercut")
            w.Run(2)
        end
        FM.SellUpdateBar()
        H.same({ (FM.SellPostState()), FM.sellState.form.price }, { "post", 204 }, "after " .. 45 + i * 30 .. " s")
    end
    H.eq(Plain(FM.sellState.bar.line:GetText()), "Price checked 10m ago.", "the age of the price it shows, not of the later answer")
    Click(w)
    H.eq(w.Calls("PostCommodity")[1].args[4], 204, "posted at the price shown")
end)

-- What `ask` searches is not answered in time: its first message gets no answer at all, nor does the second try
-- (the throttle is free then), or only `late` seconds after that try, about 5 s after the first
local function Unanswered(w, ask, late)
    H.eq(w.Ready(), true, "the throttle is free")
    w.nextLost.search = true
    ask()
    w.nextSilent.search = late or true
end

H.test("sell tab: a check without an answer: after 8 s Post goes on with the last price known, a late answer still counts (FRV-933)", function()
    local FM, w = Load(BAGS())
    Snapshot(FM, LEATHER, { { 205, 100 } })
    FM.ahOpen = true
    Unanswered(w, function() FM.SellSelect(tostring(LEATHER)) end)
    w.Run(7)
    H.eq(FM.SellPostState(), "off", "it still waits")
    w.Run(1)
    local kind, label, why, color = FM.SellPostState()
    H.same({ kind, label, why }, { "post", "Post", "The AH did not answer: this price is 10m old." }, "the snapshot's price, said so")
    H.eq(color ~= nil, true, "in orange")
    H.eq(FM.sellState.form.price, 204, "at that price")
    Click(w)
    H.eq(#w.Calls("PostCommodity"), 1, "it can be posted")
    -- an item no scan saw
    local other, ow = Load({ { id = LINEN, n = 20 } })
    other.ahOpen = true
    Lists(ow, LINEN, { { 50, 100 } })
    Unanswered(ow, function() other.SellSelect(tostring(LINEN)) end, 5)
    ow.Run(8)
    H.same({ other.SellPostState() }, { "off", "Post", "The AH did not answer: type a price.", YELLOW }, "without any price")
    ow.Run(4)
    H.same({ (other.SellPostState()), other.sellState.form.price }, { "post", 49 }, "the late answer prices it")
end)

H.test("sell tab: what the AH told of an item's kind once counts while the client has its data not loaded (FRV-933)", function()
    local FM, w = Load(BAGS())
    FM.ahOpen = true
    local loc = w.env.ItemLocation:CreateFromBagAndSlot(0, 1)
    w.notLoaded[LEATHER] = true
    H.eq(select(2, FM.SearchKind(tostring(LEATHER), loc)) ~= "ah", true, "never told: not the AH's word")
    w.notLoaded[LEATHER] = nil
    H.same({ FM.SearchKind(tostring(LEATHER), loc) }, { "c", "ah" }, "told")
    w.notLoaded[LEATHER] = true
    H.same({ FM.SearchKind(tostring(LEATHER), loc) }, { "c", "ah" }, "a stack just split: still known")
end)

-- FRV-599: Settings > Marketplace > "Selling tab length"
-- The leather cost cost copper a unit and sells to 90 buyers a day. At 1s 85c each, 25 units at 2s 4c bring 41c in 2 hours, 29c
-- in 8 and nothing in 24, whose deposit eats the gain; at 2s 49c they bring 3s 7c, 4s 5c and 4s 25c
local function Costs(FM, cost)
    local held = FM.HeldCost
    FM.HeldCost = function(key)
        if key == tostring(LEATHER) then return { held = 25, costUnit = cost, floor = cost / 0.95, floorKind = "cost" } end
        return held(key)
    end
    FM.PaidBasis = function(key, n)
        if key == tostring(LEATHER) then return n, n * cost, 0 end
        return 0, 0, 0
    end
    FM.Buyers = function() return { perDay = 90 } end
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
    local FM, w = Load(BAGS())
    Snapshot(FM, LEATHER, { { 205, 100 } })
    Snapshot(FM, SWORD, { { 5000, 1 } })
    Costs(FM, 185)
    local s = FM.GetSettings()
    local want = { auto = { 1, 3 }, ["2"] = { 1, 1 }, ["8"] = { 2, 2 }, ["24"] = { 3, 3 } }
    for choice, durations in pairs(want) do
        s.tableSellLength = choice
        local rows = RowsByKey(FM)
        local leather, sword = rows[tostring(LEATHER)], rows[tostring(SWORD)]
        H.same({ leather.duration, sword.duration }, durations, choice)
        H.eq(leather.deposit, FM.Deposit(tostring(LEATHER), 25, durations[1]), "its deposit: " .. choice)
        if choice == "auto" then
            H.eq(LengthLine(FM, leather), "Length:  2h  a longer one is not worth its deposit", "a small margin")
            H.eq(LengthLine(FM, sword), "Length:  24h  the longer listing earns its deposit", "a large one")
            H.same({ leather.listAt, sword.listAt }, { 204, 4999 }, "List at of each")
        else
            H.eq(LengthLine(FM, leather), "Length:  " .. choice .. "h  Settings > Marketplace > Selling tab length", "why: " .. choice)
            -- the price is that length's: the 24h deposit of 9c a unit is more than the margin
            H.same({ leather.listAt, leather.why or "the rule's" }, { 204, choice == "24" and "pays" or "the rule's" }, "List at of " .. choice .. "h")
        end
    end
    s.tableSellLength = "a broken value"
    H.eq(RowsByKey(FM)[tostring(LEATHER)].duration, 1, "Automatic")
    -- what the bar posts: the setting's length, a new choice too
    FM.ahOpen = true
    s.tableSellLength = "24"
    FM.SellSelect(tostring(LEATHER))
    Answer(w, LEATHER, { { 205, 100 } })
    s.tableSellLength = "2"
    FM.SellUpdateBar()
    Click(w)
    H.eq(w.Calls("PostCommodity")[1].args[2], 1, "posted for 2 hours")
end)

-- FRV-1024: the price a row posts at is the one its tooltip's line of that Length shows, in whichever length it goes out
H.test("sell tab: List at is the price of the tooltip's line of its Length, the bar's of the length chosen there (FRV-1024)", function()
    local FM, w = Load(BAGS())
    FM.ahOpen = true
    Costs(FM, 185)
    Snapshot(FM, LEATHER, { { 250, 100 } })
    local tip = {}
    local function Lines(row)
        tip = {}
        FM.SellTooltipLines({ AddDoubleLine = function() end, AddLine = function(_, l) tip[#tip + 1] = Plain(l) end }, row)
        return table.concat(tip, "\n")
    end
    local row = RowsByKey(FM)[tostring(LEATHER)]
    local text = Lines(row)
    for d, hours in ipairs({ 2, 8, 24 }) do
        local line = row.lines[hours]
        H.eq(text:find(string.format("%dh: %s (%d%% Conf.)", hours, Plain(FM.FormatMoney(line.price)), math.floor(line.chance * 100 + 0.5)), 1, true) ~= nil,
            true, text)
        H.eq(FM.SellPriceFor(row.listing, d), line.price, "the bar's price for " .. hours .. "h")
    end
    H.same({ text:find("Sells in", 1, true) or "none", text:find("% sells", 1, true) or "none" }, { "none", "none" }, "no other measure of its sale")
    H.eq(row.listAt, row.lines[24].price, "List at: the 24h line's")
    FM.Buyers = function() return { perDay = 10 } end
    text = Lines(RowsByKey(FM)[tostring(LEATHER)])
    H.eq(text:find("few buyers: about 10 a day for your 25 units", 1, true) ~= nil, true, text)
    FM.Buyers = function() return { perDay = 90 } end
    FM.SellSelect(tostring(LEATHER))
    Answer(w, LEATHER, { { 250, 100 } })
    H.eq(FM.SellPostState(), "post", "checked")
    Click(w)
    H.same(w.Calls("PostCommodity")[1].args, { LEATHER, 3, 25, row.lines[24].price }, "posted at it")
end)

H.test("sell tab: a commodity under its cost is filled in, red and checked; no post goes on to it, a typed price posts it (FRV-1024, FRV-1313)", function()
    local FM, w = Load({ { id = LEATHER, n = 25 }, { id = SWORD, n = 1 }, { id = LINEN, n = 20 } })
    FM.ahOpen = true
    Costs(FM, 300) -- more than the market pays
    Snapshot(FM, LEATHER, { { 205, 100 } })
    Snapshot(FM, SWORD, { { 5000, 1 } })
    Snapshot(FM, LINEN, { { 50, 100 } })
    local function Cell(i, id) return FM.SELL_COLUMNS[i].text(RowsByKey(FM)[tostring(id)]) end
    H.same({ Plain(Cell(3, LEATHER)), Cell(3, LEATHER):sub(1, 10), Cell(3, SWORD):find(ORANGE, 1, true) or "plain" }, { "2s 4c", ORANGE, "plain" },
        "its numbers, List at in orange")
    H.same({ Plain(Cell(5, LEATHER)), Cell(6, LEATHER):sub(1, 10) }, { Plain(FM.FormatMoney(4845)), "|cFFFF5555" }, "You get, and Profit in red")
    FM.TableRowsOf = function() -- (the leather between the two others)
        local rows = RowsByKey(FM)
        return { rows[tostring(SWORD)], rows[tostring(LEATHER)], rows[tostring(LINEN)] }
    end
    FM.SellSelect(tostring(SWORD))
    Answer(w, SWORD, { { 5000, 1 } })
    Click(w)
    H.eq(FM.sellState.selected, tostring(LINEN), "the rule has no price for the row after the sword's: the one after it")
    Taken(w)
    Answer(w, LINEN, { { 50, 100 } })
    w.Run(1)
    H.eq(FM.SellPostState(), "post", "the linen")
    Click(w)
    Taken(w)
    H.eq(FM.sellState.selected ~= tostring(LEATHER), true, "nor is it the last one left")
    -- selected by hand: filled in, and one click posts nothing
    FM.SellSelect(tostring(LEATHER))
    Answer(w, LEATHER, { { 205, 100 } })
    w.Run(1)
    local kind, label, why = FM.SellPostState()
    H.same({ kind, label, Plain(why), FM.sellState.form.price }, { "check", "Check price", "Under what it cost you (3s 0c each).", 204 }, "1c under the cheapest")
    for duration = 1, 3 do
        FM.sellState.form.duration, FM.sellState.form.lengthSet = duration, true
        FM.SellPostState()
        H.eq(FM.sellState.form.price, 204, "the same price for every length")
    end
    Click(w)
    H.eq(#w.Calls("PostCommodity"), 1, "the click posts nothing")
    FM.GetSettings().tableSellCheck = false
    kind, label, why = FM.SellPostState()
    H.same({ kind, label, Plain(why) }, { "post", "Post", "Under what it cost you (3s 0c each)." }, "Check price switched off: Post, the reason stays")
    FM.GetSettings().tableSellCheck = true
    FM.sellState.form.price, FM.sellState.form.priceSet, FM.sellState.form.typed = 320, true, true
    H.eq((FM.SellPostState()), "post", "a typed price")
    Click(w)
    local calls = w.Calls("PostCommodity")
    H.same({ #calls, calls[2].args[1], calls[2].args[4] }, { 2, LEATHER, 320 }, "posted at it")
end)

H.test("sell tab: units you paid for beside looted ones: the profit of all of them posts nothing at a loss (FRV-1313, review round 1)", function()
    for _, c in ipairs({ { "40 bought, 60 looted", 0.4 }, { "the bought ones are at the AH already", 0 } }) do
        local FM, w = Load({ { id = LEATHER, n = 100 } })
        FM.ahOpen = true
        Costs(FM, 300)
        FM.PaidBasis = function(_, n) return n * c[2], n * c[2] * 300, n * (1 - c[2]) end
        Snapshot(FM, LEATHER, { { 205, 100 } })
        FM.SellSelect(tostring(LEATHER))
        Answer(w, LEATHER, { { 205, 100 } })
        w.Run(1)
        local row = RowsByKey(FM)[tostring(LEATHER)]
        H.same({ row.why, row.profit > 0 }, { "cost", true }, c[1] .. ": all of them bring a profit")
        local kind, label, why, _, doubt = FM.SellPostState()
        H.same({ kind, label, Plain(why), Plain(doubt.ask) }, { "check", "Check price", "Under what it cost you (3s 0c each).",
            "The units you paid for cost you 3s 0c each, this price brings 1s 94c." }, c[1])
        Click(w)
        H.eq(#w.Calls("PostCommodity"), 0, c[1] .. ": the click posts nothing")
    end
end)

-- FRV-1313: the scenes of the ticket, an item sold per auction with its numbers of 31.12.2026
local function Leggings(o)
    local FM, w = Load({ { id = SWORD, n = o.units or 1 } })
    FM.ahOpen = true
    FM.HeldCost = function() return { held = o.units or 1, costUnit = o.cost, disenchant = o.gives, floor = (o.gives or o.cost) / 0.95 } end
    FM.PaidBasis = function(_, n) return n, n * o.cost, 0 end
    FM.Buyers = function() return { perDay = o.buyers } end
    FM.AnsweredMark = function() return o.mark end
    local market = FM.ConfidenceMarket
    FM.ConfidenceMarket = function(...)
        local m = market(...)
        m.usual = o.usual or m.usual
        return m
    end
    FM.AnsweredSeen = function(mark) return "others answer your price within minutes, seen " .. mark.hours .. "h ago" end
    FM.AnsweredText = FM.AnsweredSeen
    Snapshot(FM, SWORD, o.others)
    FM.SellSelect(tostring(SWORD))
    Answer(w, SWORD, o.others)
    w.Run(1)
    FM.SellPostState()
    w.Run(1) -- (an answer that moved the price holds Post back for a moment)
    return FM, w
end
local function State(FM)
    local kind, label, why, color = FM.SellPostState()
    return { kind, label, Plain(why), color }
end

H.test("sell tab: what disenchanting beats is filled in, says so and is posted at that price (FRV-1313)", function()
    local FM, w = Leggings({ cost = 437800, gives = 570000, buyers = 6, others = { { 546200, 25 } } })
    local row = RowsByKey(FM)[tostring(SWORD)]
    H.same({ row.listAt, row.youGet, row.profit, row.why }, { 546199, 518889, 81089, "disenchant" }, "54g 61s 99c, 51g 88s 89c, 8g 10s 89c")
    H.eq(FM.SELL_COLUMNS[6].text(row):find("|cFF33FF66", 1, true), 1, "Profit in green")
    H.same(State(FM), { "post", "Post", "Disenchanting gives ~57g 0s 0c, this price 51g 88s 89c after the cut.", ORANGE }, "the bar")
    H.eq(FM.sellState.form.price, 546199, "the boxes")
    local tip = {}
    FM.SellTooltipLines({ AddDoubleLine = function() end, AddLine = function(_, l) tip[#tip + 1] = Plain(l) end }, row)
    tip = table.concat(tip, "\n")
    for _, text in ipairs({ "List at:  54g 61s 99c  1c under the cheapest auction of others", "Disenchanting gives ~57g", "8h: disenchanting gives more" }) do
        H.eq(tip:find(text, 1, true) ~= nil, true, text .. " in: " .. tip)
    end
    Click(w)
    H.eq(w.Calls("PostItem")[1].args[4], 546199, "posted at it")
end)

H.test("sell tab: a marked item and one with a low chance are filled in, the line names why (FRV-1313)", function()
    local FM = Leggings({ cost = 100, buyers = 9, mark = { hours = 2, weight = 1 }, others = { { 20000, 18 } } })
    H.eq(FM.sellState.form.price, 19999, "marked: filled in")
    H.same(State(FM), { "post", "Post", "Others answer your price within minutes, seen 2h ago.", ORANGE }, "the mark")
    FM = Leggings({ cost = 18500, units = 20, buyers = 0.01, usual = 2000, others = { { 20000, 1 } } })
    H.eq(FM.sellState.form.price, 19999, "hardly a buyer: filled in")
    H.same(State(FM), { "post", "Post", "Under 15% to sell within 8h at this price.", ORANGE }, "the chance")
    -- a price typed, or a click on a listing, stays whatever a later answer brings
    local form = FM.sellState.form
    form.price, form.priceSet = 250000, true
    FM.SellPostState()
    H.same({ form.price, form.none or "none" }, { 250000, "none" }, "yours, without a reason")
end)

-- FRV-828: the bar's length follows the row's, which follows the price
H.test("sell tab: a check that moves the length moves the bar's until you choose one; Post waits for a look at it", function()
    local FM, w = Load(BAGS())
    FM.ahOpen = true
    Costs(FM, 185)
    Snapshot(FM, LEATHER, { { 250, 100 } }) -- a margin of 52c: 24h
    FM.MoneyInput = { Enabled = function() end, Focused = function() return false end, Read = function() return 0 end,
        Write = function() end, Boxes = function() return {} end }
    local make, menu = w.env.CreateFrame, nil
    w.env.CreateFrame = function(kind, ...)
        local f = make(kind, ...)
        if kind == "DropdownButton" then f.SetupMenu = function(_, fn) menu = fn end end
        return f
    end
    FM.SellCreateBar(w.env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    local choose = {}
    menu(nil, { CreateRadio = function(_, text, _, set, value) choose[text] = function() set(value) end end })
    FM.SellSelect(tostring(LEATHER))
    FM.SellUpdateBar()
    H.eq(FM.sellState.form.duration, 3, "the snapshot's price: 24h")
    Answer(w, LEATHER, { { 250, 100 } })
    FM.SellUpdateBar()
    H.same({ (FM.SellPostState()), FM.sellState.form.duration }, { "post", 3 }, "checked: the same")
    -- a later answer moves neither
    Lists(w, LEATHER, { { 205, 100 } })
    Searched(w, LEATHER)
    FM.SellUpdateBar()
    H.same({ FM.sellState.form.price, FM.sellState.form.duration }, { 249, 3 }, "the bar keeps what was checked")
    -- a check nobody answered in time: Post is on, then its late answer moves the price and the length
    local function Late(price)
        FM.sellState.movedAt = nil
        FM.sellState.panel = nil
        local keep = FM.sellState.form
        w.Settle()
        Unanswered(w, FM.SellCheckAgain, 5)
        w.Run(9)
        FM.SellUpdateBar()
        H.eq((FM.SellPostState()), "post", "on without an answer")
        H.eq(FM.sellState.form, keep, "the same form")
        Lists(w, LEATHER, { { price, 100 } })
        local at = select(2, FM.LiveAnswer(tostring(LEATHER)))
        H.eq(w.Until(function() return select(2, FM.LiveAnswer(tostring(LEATHER))) ~= at end, 5), true, "the late answer")
    end
    Late(250)
    FM.SellUpdateBar()
    Late(205)
    FM.SellUpdateBar()
    H.eq(FM.sellState.form.duration, 1, "2h now")
    Click(w)
    H.eq(#w.Calls("PostCommodity"), 0, "a click meant for the old one posts nothing")
    -- a typed price stays, the length still follows the row's
    FM.sellState.form.price, FM.sellState.form.priceSet, FM.sellState.movedAt = 230, true, nil
    FM.SellUpdateBar()
    H.eq((FM.SellPostState()), "post", "offered for 2h at 2s 30c")
    Late(250)
    H.same({ FM.SellPostState() }, { "off", "Post", "The length just changed: look at it.", WHITE }, "24h again")
    FM.sellState.movedAt = nil
    -- chosen by hand: it stays, whatever the price does, and Post does not wait
    choose["8 hours"]()
    H.same({ (FM.SellPostState()), FM.sellState.form.duration }, { "post", 2 }, "8h by hand")
    Late(205)
    FM.SellUpdateBar()
    H.same({ (FM.SellPostState()), FM.sellState.form.duration, RowsByKey(FM)[tostring(LEATHER)].duration }, { "post", 2, 1 },
        "the row reads 2h, the bar keeps 8h")
    Click(w)
    H.eq(w.Calls("PostCommodity")[1].args[2], 2, "posted for 8 hours")
end)

H.test("sell tab: the bar's dropdown says the selected row's length, also after Blizzard wrote \"Length\" itself (FRV-1351)", function()
    local FM, w = Load(BAGS())
    FM.ahOpen = true
    Costs(FM, 185)
    Snapshot(FM, LEATHER, { { 250, 100 } }) -- 24h
    FM.MoneyInput = { Enabled = function() end, Focused = function() return false end, Read = function() return 0 end,
        Write = function() end, Boxes = function() return {} end }
    local make = w.env.CreateFrame
    w.env.CreateFrame = function(kind, ...)
        local f = make(kind, ...)
        return kind == "DropdownButton" and Dropdown.Client(f) or f
    end
    FM.SellCreateBar(w.env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    local bar, visible = FM.sellState.bar, true
    bar.IsVisible = function() return visible end
    local length = bar.length
    length:Shown()
    FM.SellShowBar()
    H.eq(length:GetText(), "Length", "no row selected")
    local function Select()
        FM.SellSelect(tostring(LEATHER))
        FM.SellUpdateBar()
        return length:GetText()
    end
    H.eq(Select(), "24 hours", "the row's length")
    local made = length.made
    for _ = 1, 3 do FM.SellUpdateBar() end
    H.eq(length.made, made, "no menu is made while nothing changes")
    -- the AH closes: nothing is selected, the hidden bar is not drawn; it shows again, and a row is selected at once
    visible = false
    w.env.FireEvent("AUCTION_HOUSE_CLOSED")
    H.eq(FM.sellState.form, nil, "no row")
    visible = true
    length:Shown()
    H.eq(length:GetText(), "Length", "Blizzard's own text")
    H.eq(Select(), "24 hours", "the same length as before the close")
    -- a length you chose stays
    FM.sellState.form.duration, FM.sellState.form.lengthSet = 1, true
    FM.SellUpdateBar()
    H.eq(length:GetText(), "2 hours", "chosen")
    length:Shown()
    FM.SellUpdateBar()
    H.eq(length:GetText(), "2 hours", "also after another tab")
    made = length.made
    FM.SellUpdateBar()
    H.eq(length.made, made, "and no menu is made again")
end)

H.test("sell tab: a post the AH wants confirmed: Confirm, Blizzard's popup hidden, the same arguments", function()
    local FM, w = Load(BAGS())
    FM.ahOpen = true
    w.postNeedsConfirm = true
    FM.SellSelect(tostring(LEATHER))
    Answer(w, LEATHER, { { 205, 100 } })
    Click(w)
    H.same({ FM.SellPostState() }, { "off", "Confirm", "The AH asks to confirm this post: click Confirm.", "|cFFFF9933" }, "Confirm, not for the same double click")
    Click(w)
    H.eq(#w.Calls("ConfirmPostCommodity"), 0, "a double click does not confirm")
    w.env.hidden = {}
    Look(w) -- (the AH's warning comes)
    w.env.CONFIRM_AUCTION_POSTING_TEXT = "This is\nfar under the usual price."
    H.same({ FM.SellPostState() }, { "confirm", "Confirm", "The AH warns: This is far under the usual price. Confirm posts it.", "|cFFFF9933" }, "the AH's own warning")
    w.Hold(true)
    H.eq(FM.SellPostState(), "off", "never into a busy throttle")
    w.Hold(false)
    H.eq(w.env.hidden[1], "AUCTION_HOUSE_POST_WARNING", "Blizzard's popup is hidden, never left to the player")
    Click(w)
    local confirm = w.Calls("ConfirmPostCommodity")
    local post = w.Calls("PostCommodity")
    H.eq(#confirm, 1, "the next click confirms")
    H.same({ confirm[1].post, confirm[1].args }, { post[1].post, post[1].args },
        "with the same arguments")
    Taken(w)
    H.eq(FM.sellState.note.text:find("Posted 25", 1, true) ~= nil, true, "then it is posted")
end)

H.test("sell tab: the guards stop the post and say why", function()
    local FM, w = Load(BAGS())
    FM.ahOpen = true
    FM.SellSelect(tostring(SWORD))
    Answer(w, SWORD, { { 5000, 1 } })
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
    Click(w)
    local label
    H.eq(FM.SellPostState(), "off", "not for the same double click")
    Look(w)
    kind, label = FM.SellPostState()
    H.same({ kind, Plain(label) }, { "post", "Post at 24s 0c?" }, "the second click posts")
    H.eq(#w.Calls("PostItem"), 0, "nothing posted by the first click")
    form.price = 4999
    w.money = 50
    kind, _, why = FM.SellPostState()
    H.eq(why:find("Not enough gold for the deposit", 1, true) ~= nil, true, "the deposit over your gold")
    w.money = 1000000
    w.Hold(true)
    H.eq(select(3, FM.SellPostState()), "The AH is busy (its throttle): a moment.", "the throttle")
    w.Hold(false)
    w.combat = true
    H.eq(FM.SellPostState(), "off", "in combat")
    w.combat = false
    FM.ahOpen = false
    H.eq(select(3, FM.SellPostState()), "Open the Auction House to post.", "the AH closed")
    FM.ahOpen = true
    -- the row clicked again: a price older than a minute is checked again first
    w.Run(61)
    H.eq(FM.SellPostState(), "post", "an old price alone does not stop it")
    local before = Searches(w, SWORD)
    FM.SellSelect(tostring(SWORD))
    H.same({ Searches(w, SWORD), (FM.SellPostState()) }, { before + 1, "off" }, "clicked again: checked again, Post waits")
    H.eq(#w.Calls("PostItem"), 0, "and nothing was posted")
end)

H.test("sell tab: the bar's line is yellow for what you can do something about, white for a moment, orange for a warning (FRV-1257)", function()
    local FM, w = Load(BAGS())
    FM.ahOpen = true
    FM.SellSelect(tostring(SWORD))
    Answer(w, SWORD, { { 5000, 1 } })
    FM.SellPostState()
    local form = FM.sellState.form
    form.priceSet = true
    -- the color of the line that starts with text
    local function Color(text, price, units)
        form.price, form.units = price or 4999, units or 1
        local _, _, why, color = FM.SellPostState()
        H.eq(Plain(why or ""):sub(1, #text), text, "(the line)")
        return color
    end
    H.eq(Color("A vendor pays more: 3s 0c per unit", 310), YELLOW, "a vendor")
    H.eq(Color("Type a price.", 0), YELLOW, "no price")
    H.eq(Color("An item that does not stack needs at least 1s", 90), YELLOW, "the floor")
    H.eq(Color("Units: 1 to 1.", nil, 0), YELLOW, "no units")
    w.money = 50
    H.eq(Color("Not enough gold for the deposit"), YELLOW, "gold")
    w.money = 1000000
    FM.GetSettings().tableSellBid = true
    form.bid = 4999
    H.eq(Color("Bid: less than the price."), YELLOW, "the bid")
    form.bid = 0
    H.eq(Color("Bid: at least 1c, or empty."), YELLOW, "a bid of nothing")
    form.bid = nil
    H.eq(Color("Under half the cheapest listing", 2400), ORANGE, "a warning")
    w.Hold(true)
    H.eq(Color("The AH is busy"), WHITE, "the throttle")
    -- the click on the grey button (its key) says it again in the same color
    FM.SellPostClicked()
    H.eq(FM.sellState.word.color, WHITE, "a click meanwhile")
    w.Hold(false)
    form.price = 310
    FM.SellPostClicked()
    H.eq(FM.sellState.word.color, YELLOW, "a click under a vendor's price")
    H.eq(Color(""), nil, "Post is on: how old the price is, in grey")
    -- on the bar
    FM.SellCreateBar(w.env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    FM.sellState.word = nil
    form = FM.sellState.form
    form.price, form.priceSet = 310, true
    FM.SellUpdateBar()
    H.eq(FM.sellState.bar.line:GetText(), YELLOW .. "A vendor pays more: 3|cFFC7C7CFs|r" .. YELLOW .. " 0|cFFEDA55Fc|r" .. YELLOW
        .. " per unit after the 5% cut.|r", "yellow to its end, also after the price in it")
end)

H.test("sell tab: while Confirm waits the bar's inputs are locked (review round 1)", function()
    local FM, w = Load(BAGS())
    FM.ahOpen = true
    w.postNeedsConfirm = true
    FM.SellCreateBar(w.env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    local bar = FM.sellState.bar
    for _, w in ipairs({ bar.units, bar.length }) do
        function w:SetEnabled(on) self.enabled = on end
    end
    FM.MoneyInput = { Enabled = function(_, on) bar.priceEnabled = on end, Focused = function() return false end,
        Read = function() return 0 end, Write = function() end, Boxes = function() return {} end }
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    FM.SellSelect(tostring(LEATHER))
    Answer(w, LEATHER, { { 205, 100 } })
    FM.SellUpdateBar()
    H.same({ bar.units.enabled, bar.length.enabled, bar.priceEnabled }, { true, true, true }, "a row selected: the inputs are open")
    Click(w)
    FM.SellUpdateBar()
    H.same({ bar.units.enabled, bar.length.enabled, bar.priceEnabled }, { false, false, false },
        "Confirm waits: units, length and price locked, so Confirm posts what the bar shows")
    Look(w)
    Click(w)
    FM.SellUpdateBar()
    H.eq(bar.units.enabled, true, "open again at the click that confirms")
end)

H.test("sell tab: the bar names its own check and what it waits for, never another's (FRV-728, FRV-933)", function()
    local FM, w = Load(BAGS())
    FM.ahOpen = true
    local key = tostring(LEATHER)
    Lists(w, LEATHER, { { 205, 100 } })
    Searched(w, LEATHER)
    FM.SellSelect(key)
    w.nextSilent.search = true -- (no answer yet, and the throttle is free)
    FM.SearchRequest(key, "c", "undercut")
    FM.SearchRequest(key, "c", "buy", true)
    w.Run(0.1) -- (the throttle is free)
    H.same({ FM.SellPostState() }, { "post", "Post" }, "the checks of Undercut scan and Buying are not Selling's: Post stays on")
    FM.SearchRequestDrop("undercut")
    FM.SearchRequestDrop("buy")
    w.combat = true
    w.Run(61)
    FM.SellSelect(key)
    H.same({ FM.SellPostState() }, { "off", "Post", "In combat: the check waits.", WHITE }, "a click asks, the bar says what it waits for")
    w.Run(60)
    H.eq(FM.SellPostState(), "off", "a long fight: the check still waits, it did not fail")
    Searched(w, LEATHER) -- (another AddOn's search)
    H.same({ FM.SellPostState() }, { "off", "Post", "Not in combat: posting waits for its end.", WHITE }, "checked: combat holds the post")
    w.combat = false
    H.same({ FM.SellPostState() }, { "post", "Post" }, "after the fight")
end)

H.test("sell tab: the first batch of a longer answer to its own search is a fresh price (review round 1)", function()
    local FM, w = Load(BAGS(), { batch = { commodity = 1 } })
    FM.ahOpen = true
    -- another search's first batch before the tab asked: not its price
    Lists(w, LEATHER, { { 300, 50 }, { 400, 50 } })
    Searched(w, LEATHER)
    w.Run(1)
    FM.SellSelect(tostring(LEATHER))
    H.eq(FM.SellPostState(), "off", "an earlier batch of another search does not count")
    Answer(w, LEATHER, { { 205, 50 }, { 400, 50 } })
    H.eq(FM.SellPostState(), "post", "the first batch of its own search: Post")
    H.eq(RowsByKey(FM)[tostring(LEATHER)].listAt, 204, "priced from it")
    H.eq(FM.live[tostring(LEATHER)], nil, "the full answers of the flip check are untouched")
end)

H.test("sell tab: after a post the row after it is selected (review round 1)", function()
    local FM, w = Load({ { id = SWORD, n = 1 }, { id = LEATHER, n = 20 }, { id = LINEN, n = 20 } })
    FM.ahOpen = true
    Snapshot(FM, SWORD, { { 5000, 1 } })
    Snapshot(FM, LEATHER, { { 205, 100 } })
    Snapshot(FM, LINEN, { { 50, 100 } })
    local order = {}
    for i, row in ipairs(FM.TableRowsOf("sell")) do order[i] = row.key end
    H.same(order, { tostring(SWORD), tostring(LEATHER), tostring(LINEN) }, "the list as shown: You get, largest first")
    FM.SellSelect(tostring(LEATHER)) -- the middle row: the top one was skipped on purpose
    Answer(w, LEATHER, { { 205, 100 } })
    Click(w)
    H.eq(FM.sellState.selected, tostring(LINEN), "the row after it, not the top row")
    Taken(w)
    H.eq(FM.sellState.selected, tostring(LINEN), "and it stays")
end)

H.test("sell tab: while Confirm waits the bar shows that post, a new price does not move it (review round 2)", function()
    local FM, w = Load(BAGS())
    FM.ahOpen = true
    w.postNeedsConfirm = true
    -- the bar, whose refresh (FM.SellUpdateBar) fills the form from the row (review round 3: the test must reach it)
    FM.SellCreateBar(w.env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    local written = {}
    FM.MoneyInput = { Enabled = function() end, Focused = function() return false end, Read = function() return -1 end,
        Write = function(_, copper) written[#written + 1] = copper end, Boxes = function() return {} end }
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    FM.SellSelect(tostring(LEATHER))
    Answer(w, LEATHER, { { 205, 100 } })
    Click(w)
    Look(w)
    H.eq(FM.SellPostState(), "confirm", "Confirm waits")
    w.Run(5)
    Lists(w, LEATHER, { { 199, 100 } })
    Searched(w, LEATHER) -- a new answer: List at 1s 98c now
    written = {}
    FM.SellUpdateBar()
    H.same({ FM.sellState.form.price, FM.sellState.form.units }, { 204, 25 }, "the bar keeps the post Confirm sends")
    H.same(written, { 204 }, "the price box shows it too")
    Click(w)
    H.eq(w.Calls("ConfirmPostCommodity")[1].args[4], 204, "and Confirm sends it")
end)

H.test("sell tab: Confirm posts only while its slot still holds that item with its units (review round 4)", function()
    local FM, w = Load(BAGS())
    FM.ahOpen = true
    w.postNeedsConfirm = true
    FM.SellSelect(tostring(LEATHER))
    Answer(w, LEATHER, { { 205, 100 } })
    Click(w)
    Look(w)
    H.eq(FM.SellPostState(), "confirm", "Confirm waits for the stack of bag 0, slot 1")
    -- the bags are sorted: slot 1 holds the sword now
    w.bags[1], w.bags[5] = w.bags[5], w.bags[1]
    w.Fire("BAG_UPDATE_DELAYED")
    H.eq(FM.sellState.confirm, nil, "the Confirm is dropped")
    H.eq(FM.sellState.note.text, "Your bags changed while Confirm waited: nothing was posted, post it again.", "and says why")
    H.eq(#w.Calls("ConfirmPostCommodity"), 0, "nothing confirmed")
    -- fewer units in the slot before the bags' event came: the click itself checks
    w.bags = {}
    for _, b in ipairs(BAGS()) do w.Give(b.id, b.n, b) end
    w.Fire("BAG_UPDATE_DELAYED")
    Click(w)
    Look(w)
    H.eq(FM.SellPostState(), "confirm", "a new post waits for its Confirm")
    table.remove(w.bags, 1) -- 10 of the 25 units leave, no event yet
    Click(w)
    H.eq(#w.Calls("ConfirmPostCommodity"), 0, "fewer units than the post: not confirmed")
    H.eq(FM.sellState.confirm, nil, "dropped")
end)

H.test("sell tab: Post checks that the slot still holds the item (review round 4)", function()
    local bags = BAGS()
    bags[6] = { id = LINEN, n = 30 }
    local FM, w = Load(bags)
    FM.ahOpen = true
    FM.SellSelect(tostring(LEATHER))
    Answer(w, LEATHER, { { 205, 100 } })
    FM.SellPostState()
    w.bags[1], w.bags[6] = w.bags[6], w.bags[1] -- linen where leather was, the bags' event not yet here
    Click(w)
    H.eq(#w.Calls("PostCommodity"), 0, "the linen in the slot is not posted as leather")
    H.eq(FM.sellState.note.text, "Your bags changed: click Post again.", "the bar says so")
    Click(w)
    local post = w.Calls("PostCommodity")
    H.same({ #post, post[1] and post[1].post.slot }, { 1, 2 }, "the next click posts from where the leather is now")
end)

-- Two Eagles and a Monkey in the bags of an item known for its variants
local function Variants(bags, options)
    local FM, w = Load(bags or { { id = SWORD, n = 1, variant = EAGLE }, { id = SWORD, n = 1, variant = MONKEY },
        { id = SWORD, n = 1, variant = EAGLE } }, options)
    FM.R().items[tostring(SWORD)] = { v = 1 }
    return FM, w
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

-- A full answer of the item, handed to the price's rule: { { variant (false: not told), price, own }, ... }
local function Listed(FM, list, full)
    local rows = {}
    for i, l in ipairs(list) do
        local bonus = l[1] and tostring(ITEMS[SWORD].variants[l[1]].bonus) or nil
        rows[i] = { aid = i, auctionID = i, qty = 1, buyout = l[2], left = 3600, owner = l[3] and "@" or "?", bonus = bonus,
            link = bonus and ("|Hitem:" .. SWORD .. "::::::::22::::1:" .. bonus .. "|h["
                .. ITEMS[SWORD].variants[l[1]].name .. "]|h") or nil }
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
    Listed(FM, { { WHALE, 800 }, { false, 850 }, { MONKEY, 1300, true }, { MONKEY, 1500 }, { EAGLE, 6000 }, { EAGLE, 6400, true } })
    rows = RowsById(FM)
    H.same({ rows[E_ID].listAt, rows[E_ID].src }, { 5999, "ah" }, "1c under the Eagle of another seller")
    H.same({ rows[M_ID].listAt, rows[M_ID].src, rows[M_ID].ownMin }, { 1499, "ah", 1300 }, "your own Monkey is cheaper: over it")
    H.eq(Tip(FM, rows[E_ID]):find("1 listing left out", 1, true) ~= nil, true, "one listing not told")
    H.eq(rows[E_ID].youGet, math.floor(5999 * 2 * 0.95), "You get")
    -- another seller at exactly your price is not cheaper (FRV-912), one 1c under it is
    Listed(FM, { { MONKEY, 1300, true }, { MONKEY, 1300 }, { EAGLE, 700 }, { EAGLE, 701, true } })
    rows = RowsById(FM)
    H.same({ rows[M_ID].listAt, rows[M_ID].src }, { 1300, "own" }, "a Monkey at your price")
    H.same({ rows[E_ID].listAt, rows[E_ID].src }, { 699, "ah" }, "an Eagle at 7s against your 7s 1c")
end)

H.test("sell tab: a variant nobody lists: its usual price, else an estimate from the others, never under the vendor (FRV-744)", function()
    local FM = Variants()
    local day = FM.UsualDay(FM.Now())
    local key = tostring(SWORD)
    FM.R().gearDays = { [tostring(day - 3)] = { [key] = "1001:" .. FM.Enc(6000) .. ";1002:" .. FM.Enc(900) },
        [tostring(day - 2)] = { [key] = "1001:" .. FM.Enc(8000) }, [tostring(day - 1)] = { [key] = "1001:" .. FM.Enc(6500) } }
    Gear(FM, { { 1002, 1400 }, { 1003, 1200 } })
    local row = RowsById(FM)[E_ID]
    H.same({ row.listAt, row.src, row.usual, row.estimate }, { 6500, "usual", 6500, nil }, "the median of its days")
    -- a dear listing: the rule weighs the usual price against the 2g asked now, and the tooltip shows both
    Gear(FM, { { 1001, 20000 } })
    row = RowsById(FM)[E_ID]
    H.same({ row.listAt >= 6500 and row.listAt < 20000, row.usual, row.usualDays, row.cheapest }, { true, 6500, 3, 20000 }, "60s, 80s and 65s")
    local dear = Tip(FM, row)
    H.eq(dear:find("Usual price:  65s 0c (from 3 days)", 1, true) ~= nil, true, dear)
    H.eq(row.youGet, math.floor(row.listAt * row.units * 0.95), "You get at List at")
    Gear(FM, { { 1001, 6401 } })
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 6400, "ah" }, "under the usual price: 1c under the cheapest")
    Gear(FM, { { 1001, 20000 } })
    -- no day of its own: the median of the others' cheapest
    FM.R().gearDays = nil
    H.same({ FM.VariantPrice(key, "").guess, #FM.VariantPrice(key, "").ladder }, { 20000, 0 }, "one without a suffix: an estimate")
    FM.R().last.gear[key] = FM.R().last.gear[key] .. ";1::1:28:5240=" .. FM.Enc(800) .. ":1:3"
    H.same({ FM.VariantPrice(key, "").guess or "none", FM.VariantPrice(key, "").ladder }, { "none", { { 800, 1 } } }, "or the listings told to have none")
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
    FM.R().owned = { me = { t = FM.Now() - 60, v = 2, list = "a:" .. key .. ":1:" .. FM.Enc(400) .. ":a:" .. FM.Enc(7200) .. ",b:" .. key
        .. ":1:" .. FM.Enc(100) .. ":a:" .. FM.Enc(7200), bonus = "a=1001,b=1002" } }
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 400, "own" }, "your Eagle's price, not the Monkey's")
    -- the feed's snapshot lists your own auctions among the others'
    Gear(FM, { { 1001, 400 } })
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 400, "own" }, "a deep scan's 4s is another seller's: not cheaper than yours (FRV-912)")
    FM.R().last.source = "api"
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 400, "own" }, "the feed's is your own: not undercut")
    Gear(FM, { { 1001, 399 } })
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].src }, { 398, "ah" }, "1c cheaper than yours: another seller's")
    -- under what a vendor pays the row says so
    Gear(FM, { { 1001, 300 } })
    H.same({ RowsById(FM)[E_ID].listAt, RowsById(FM)[E_ID].why }, { 299, "vendor" }, "others at 3s: the vendor pays as much")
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
    local FM, w = Variants()
    local key = tostring(SWORD)
    FM.ahOpen = true
    Gear(FM, { { 1002, 1400 }, { 1003, 1200 }, { 1004, 9000 }, { 1005, 8000 } })
    FM.SellCreateBar(w.env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    FM.MoneyInput = { Enabled = function() end, Focused = function() return false end, Read = function() return 0 end,
        Write = function() end, Boxes = function() return {} end }
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    w.nextSilent.search = true -- (its own search: the answers are handed in here)
    FM.SellSelect(E_ID)
    w.Run(0.1) -- (the throttle is free)
    Listed(FM, { { WHALE, 800 }, { MONKEY, 1500 } }, false)
    local row = RowsById(FM)[E_ID]
    H.same({ row.listAt, row.src, row.p.short }, { 4700, "est", true }, "the scan's four others, not the two cheapest")
    local tip = Tip(FM, row)
    H.eq(tip:find("only the cheapest part of a long list", 1, true) ~= nil and not tip:find("none listed", 1, true) and not tip:find("Nobody lists", 1, true), true, tip)
    -- an estimate takes two clicks
    local state, _, why = FM.SellPostState()
    H.same({ state, why:find("Nobody", 1, true) }, { "armed", nil }, why)
    Click(w)
    H.eq(#w.Calls("PostItem"), 0, "the first click only asks")
    Look(w)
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
    H.same({ RowsById(FM)[E_ID].ownMin, RowsById(FM)[E_ID].listAt }, { 1300, 6999 }, "your own in the part is known; over it, 1c under the scan's")
    Listed(FM, { { WHALE, 800 }, { MONKEY, 1500 } }, false)
    FM.R().owned, FM.R().last.gear = {}, {}
    FM.R().gearDays = { [tostring(FM.UsualDay(FM.Now()) - 1)] = { [key] = "1001:" .. FM.Enc(6500) } }
    row = RowsById(FM)[E_ID]
    H.same({ row.listAt, row.src }, { 6500, "usual" }, "its usual price")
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

-- FRV-828, review rounds 1 and 2 of PR 332: the item's buyers buy any variant, so your auctions of all of them count in its
-- Confidence, also those no snapshot or answer of the whole item tells of: at the AH a variant is searched alone
H.test("sell tab: a variant's Confidence counts what you have listed of the item, whichever the variant", function()
    local FM = Variants()
    local key = tostring(SWORD)
    FM.Buyers = function() return { perDay = 10 } end
    local free -- the Confidence of 8 hours with none of yours listed
    local function Monkey(why)
        local line = RowsById(FM)[M_ID].lines[8]
        H.eq(line.price ~= nil, true, why .. ": it has a price")
        local chance = FM.Confidence(key, 1399, 1, 8, { listed = line.i.listed })
        free = free or chance
        return { line.i.listed, chance < free }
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
    H.same(Monkey("none of yours"), { 0, false }, "none of yours")
    Owned(FM, -5, five)
    H.same(Monkey("your auctions"), { 5, true }, "four Eagles and a Whale of yours: a smaller chance")
    -- the Monkey alone is searched, the snapshot is older
    FM.liveVariant[key] = { t = FM.Now(), only = true, kind = "i", list = {}, ladder = {}, qty = 1, unread = {},
        bonusAt = { ["1002"] = FM.Now() }, bonus = { ["1002"] = { { 1400, 1 } } } }
    H.eq(RowsById(FM)[M_ID].at, FM.Now(), "priced by that search")
    -- cancelled since the snapshot, which still has them
    Scan({ { 7200, 1 }, { 7201, 1 }, { 7202, 1 }, { 7203, 1 }, { 7204, 1 } })
    Owned(FM, -5, {})
    H.same(Monkey("cancelled"), { 0, false }, "none of yours is left")
    -- posted since the snapshot and the last read of your auctions
    Scan()
    Owned(FM, -120, {})
    FM.R().posts[#FM.R().posts + 1] = table.concat({ FM.Stamp(), FM.PlayerName(), key, FM.Enc(5), FM.Enc(1400), "2", "i" }, ",")
    H.same(Monkey("posted"), { 5, true }, "five Monkeys just posted")
    -- the post bar's row counts them the same way
    FM.ahOpen = true
    FM.SellSelect(M_ID)
    FM.SellPostState()
    local row = RowsById(FM)[M_ID]
    H.same({ FM.sellState.form.duration, FM.sellState.form.price }, { row.duration, row.listAt }, "the bar starts at the row's length and price")
end)

-- Eagles usually at 8s, one posted at a typed 14s after the answer
H.test("sell tab: List at knows your auctions read after the answer, one rule for a part, a full answer and a plain item (FRV-755)", function()
    local FM = Variants()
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
    H.same(Eagle(), { 800, "usual" }, "a part: none of yours known")
    Owned(FM, -5, { { key, 1400, 1001 } })
    H.same(Eagle(), { 800, "usual" }, "a part: read before it, an auction under 15s is gone")
    Owned(FM, 5, { { key, 1400, 1001 }, { key, 300, 1002 } })
    H.same(Eagle(), { 1400, "own" }, "a part: read after it, yours at 14s, not the Monkey's 3s")
    -- all of the list, with no Eagle
    Listed(FM, { { WHALE, 700 }, { MONKEY, 1500 } })
    H.same(Eagle(), { 1400, "own" }, "a full answer: read after it")
    Owned(FM, -5, { { key, 1400, 1001 } })
    H.same(Eagle(), { 800, "usual" }, "a full answer: read before it")
    -- another seller's Eagle at 15s, over the usual 8s
    Listed(FM, { { WHALE, 700 }, { EAGLE, 1501 } })
    Owned(FM, 5, { { key, 1400, 1001 } })
    H.eq(Eagle()[1] >= 1400, true, "never under yours while yours is the cheapest")
    H.eq(Tip(FM, RowsById(FM)[E_ID]):find("Your cheapest:  14s 0c", 1, true) ~= nil, true, "the tooltip names it")
    Listed(FM, { { WHALE, 700 }, { EAGLE, 1400 } })
    Owned(FM, 5, { { key, 1400, 1001 } })
    H.same(Eagle(), { 1400, "own" }, "nor with another seller at exactly your price (FRV-912)")
    Listed(FM, { { WHALE, 700 }, { EAGLE, 701 } })
    H.same(Eagle(), { 700, "ah" }, "another seller is cheaper: 1c under that one")
    -- an item without variants
    local plain, pw = Load(BAGS())
    local leather = tostring(LEATHER)
    local function Leather()
        local row = RowsByKey(plain)[leather]
        return { row.listAt, row.src, row.ownMin }
    end
    Lists(pw, LEATHER, { { 190, 50 } })
    Searched(pw, LEATHER)
    Owned(plain, -5, { { leather, 150 } })
    H.same(Leather(), { 189, "ah", nil }, "a plain item: read before the answer, which shows none of yours")
    Owned(plain, 5, { { leather, 150 } })
    H.same(Leather(), { 189, "ah", 150 }, "a plain item: read after it")
    Owned(plain, 5, { { leather, 250 } })
    H.same(Leather(), { 189, "ah", 250 }, "a dearer one of yours changes nothing")
    Lists(pw, LEATHER, {})
    Searched(pw, LEATHER)
    Owned(plain, 5, { { leather, 250 } })
    H.same(Leather(), { 250, "own", 250 }, "nobody else lists it: at your price, not at the last one seen")
    -- the bid of an auction without a buyout is no price to list at
    Lists(pw, LEATHER, { { 190, 50 } })
    Searched(pw, LEATHER)
    Owned(plain, 5, { { leather, 20, nil, true } })
    H.same(Leather(), { 189, "ah", nil }, "a bid alone")
    Owned(plain, 5, { { leather, 20, nil, true }, { leather, 150 } })
    H.same(Leather(), { 189, "ah", 150 }, "beside one with a buyout")
end)

H.test("sell tab: List at knows what you just posted before any read of your auctions tells of it (FRV-755)", function()
    local FM, w = Variants({ { id = SWORD, n = 1, variant = EAGLE }, { id = SWORD, n = 1, variant = EAGLE } })
    local key, day = tostring(SWORD), FM.UsualDay(FM.Now())
    FM.ahOpen = true
    FM.R().gearDays = {}
    for i = 1, 3 do FM.R().gearDays[tostring(day - i)] = { [key] = "1001:" .. FM.Enc(800) } end
    local function Eagle()
        local row = RowsById(FM)[E_ID]
        return { row.listAt, row.src }
    end
    FM.SellSelect(E_ID)
    Answer(w, SWORD, { { 700, 1, variant = WHALE }, { 1500, 1, variant = MONKEY } }, nil, EAGLE)
    H.same(Eagle(), { 800, "usual" }, "before the post")
    FM.SellPostState()
    FM.sellState.form.price, FM.sellState.form.priceSet, FM.sellState.form.units = 1400, true, 1
    Click(w)
    H.eq(w.Calls("PostItem")[1].args[4], 1400, "posted at the typed price")
    H.same(Eagle(), { 800, "usual" }, "sent, still in the bags")
    H.eq(w.Until(function() return #w.server.posted == 1 end, 3), true, "the server took it")
    H.eq(FM.sellState.selected, E_ID, "the other one is next, its price still fresh")
    H.same(Eagle(), { 1400, "own" }, "at once: never under the one just posted")
    w.Run(0.5)
    FM.SellPostState()
    H.eq(FM.sellState.form.price, 1400, "nor is the price the bar offers")
    -- a read asked for before the post lacks it, one asked for after it tells
    w.Run(4)
    Owned(FM, 0, {}, w.env.clock - 5)
    H.same(Eagle(), { 1400, "own" }, "a list asked for before the post")
    Owned(FM, 0, {})
    H.same(Eagle(), { 800, "usual" }, "one asked for since, without it: sold or cancelled")
    -- a plain item, and no read at all: the next search a minute later tells
    local plain, pw = Load(BAGS())
    local leather = tostring(LEATHER)
    plain.ahOpen = true
    plain.SellSelect(leather)
    Answer(pw, LEATHER, { { 205, 100 } })
    plain.SellPostState()
    plain.sellState.form.price, plain.sellState.form.priceSet, plain.sellState.form.units = 150, true, 10
    Click(pw)
    H.eq(pw.Until(function() return #pw.server.posted == 1 end, 3), true, "the server took them")
    H.eq(RowsByKey(plain)[leather].ownMin, 150, "a plain item")
    pw.OtherBuys(pw.server.posted[1].id) -- (sold at once: no search shows them)
    pw.o.mute.owned = 1 -- (and no read of your auctions is answered)
    pw.Run(55)
    H.eq(RowsByKey(plain)[leather].ownMin, 150, "nothing told of it yet")
    pw.Run(6)
    H.eq(RowsByKey(plain)[leather].ownMin, nil, "forgotten after a minute")
    -- one whose units stay was never posted, of several items the first ones were
    local swords, sw = Load({ { id = SWORD, n = 1 }, { id = SWORD, n = 1 }, { id = SWORD, n = 1 } })
    swords.ahOpen = true
    swords.SellSelect(key)
    Answer(sw, SWORD, { { 5000, 1 } })
    local function Post(price)
        sw.Run(6) -- (what an earlier one left in the bags can go again)
        swords.SellSelect(key)
        swords.SellPostState()
        swords.sellState.form.price, swords.sellState.form.priceSet = price, true
        Click(sw)
    end
    sw.nextRefuse.post = AH.ERR.Database
    Post(4000)
    sw.Run(1.5)
    H.eq(RowsByKey(swords)[key].ownMin, nil, "refused")
    Post(4000)
    H.eq(sw.Until(function() return #sw.server.posted == 1 end, 3), true, "the first of them")
    sw.nextRefuse.post = AH.ERR.Database -- (and no more of them)
    sw.Run(3)
    H.eq(#sw.server.posted, 1, "the others not")
    H.eq(RowsByKey(swords)[key].ownMin, 4000, "one of three made it")
end)

H.test("sell tab: a new read of your auctions draws the list again while Selling shows (FRV-755)", function()
    local FM = Load(BAGS())
    local drawn, shown = 0, "sell"
    FM.RefreshTable = function() drawn = drawn + 1 end
    FM.AHPageShown = function() return shown end
    FM.SellOwnedRead()
    H.eq(drawn, 1, "Selling shows")
    shown = "buy"
    FM.SellOwnedRead()
    H.eq(drawn, 1, "no other time")
end)

H.test("sell tab: a variant is checked, priced and posted on its own (FRV-504)", function()
    local FM, w = Variants()
    FM.ahOpen = true
    Gear(FM, { { 1001, 7000 }, { 1002, 1400 } })
    FM.SellCreateBar(w.env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    FM.MoneyInput = { Enabled = function() end, Focused = function() return false end, Read = function() return 0 end,
        Write = function() end, Boxes = function() return {} end }
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    FM.SellSelect(M_ID)
    H.same({ Searches(w, SWORD), FM.SellIsSelected(RowsById(FM)[M_ID]), FM.SellIsSelected(RowsById(FM)[E_ID]) },
        { 1, true, false }, "the Monkey's row alone is selected and checked")
    H.eq(FM.SellPostState(), "off", "Post waits for the answer")
    local listed = { { 800, 1, variant = WHALE }, { 1500, 1, variant = MONKEY }, { 6000, 1, variant = EAGLE } }
    Answer(w, SWORD, listed, nil, MONKEY)
    FM.SellUpdateBar()
    H.eq(Plain(FM.sellState.bar.title:GetText()), "Short Sword of the Monkey", "the bar names it")
    H.same({ FM.sellState.form.units, FM.sellState.form.price }, { 1, 1499 }, "one Monkey at its own price")
    H.eq(FM.SellPostState(), "post", "Post")
    Click(w)
    local post = w.Calls("PostItem")[1]
    H.same({ post.post.slot, post.args[3], post.args[4] }, { 2, 1, 1499 }, "the Monkey's slot")
    H.eq(w.Until(function() return #w.server.posted == 1 end, 3), true, "the server took it")
    H.eq(Plain(FM.sellState.note.text), "Posted 1 Short Sword of the Monkey at 14s 99c for 24h.", "the note names it")
    H.eq(FM.sellState.selected, E_ID, "then the Eagles")
    w.Run(3)
    H.same({ Searches(w, SWORD), (FM.SellPostState()), FM.sellState.form.price }, { 2, "post", 5999 }, "checked and priced on their own too")
    -- a typed price under half the cheapest Eagle asks once more; the Whale at 8s does not count
    FM.sellState.form.price, FM.sellState.form.priceSet = 2500, true
    H.eq(FM.SellPostState(), "armed", "under half of 60s")
    FM.sellState.form.price = 5999
    Click(w)
    H.same({ w.Calls("PostItem")[2].args[3], w.Calls("PostItem")[2].args[4] }, { 2, 5999 }, "both Eagles in one post")
end)

-- What the AH lists of the sword: a Whale and a Monkey, no Eagle; the same with one
local OTHERS = { { 800, 1, variant = WHALE }, { 1500, 1, variant = MONKEY } }
local WITH_EAGLE = { { 800, 1, variant = WHALE }, { 1200, 1, variant = EAGLE }, { 1500, 1, variant = MONKEY } }

H.test("sell tab: an estimate can be posted, the bar says what it is; an answer of the variant alone counts too (FRV-744)", function()
    local FM, w = Variants()
    FM.ahOpen = true
    Gear(FM, { { 1003, 800 }, { 1002, 1500 } })
    FM.SellSelect(E_ID)
    Answer(w, SWORD, OTHERS, nil, EAGLE)
    local kind, _, why = FM.SellPostState()
    H.same({ kind, why, FM.sellState.form.price }, { "armed", "Nobody lists this variant: an estimate, Post asks once more.", 1150 }, "marked")
end)

H.test("sell tab: a price stays what it was when the bar took it, an estimate or none, whatever is listed later (FRV-933)", function()
    local FM, w = Variants()
    FM.ahOpen = true
    Gear(FM, { { 1003, 800 }, { 1002, 1500 } })
    FM.SellSelect(E_ID)
    Answer(w, SWORD, OTHERS, nil, EAGLE)
    FM.SellPostState()
    w.Run(30)
    Lists(w, SWORD, WITH_EAGLE)
    Searched(w, SWORD, EAGLE)
    local kind, _, why = FM.SellPostState()
    H.eq(RowsById(FM)[E_ID].estimate, nil, "the row's price is a listing's now")
    H.same({ kind, why, FM.sellState.form.price }, { "armed", "Nobody lists this variant: an estimate, Post asks once more.", 1150 }, "the bar's is still the estimate: two clicks")
    -- and the other way round
    FM.SellSelect(E_ID)
    FM.SellCheckAgain()
    Answer(w, SWORD, WITH_EAGLE, nil, EAGLE)
    H.same({ FM.SellPostState(), FM.sellState.form.price }, { "post", 1199 }, "Refresh: the listing's")
    w.Run(30)
    Lists(w, SWORD, OTHERS)
    Searched(w, SWORD, EAGLE)
    H.eq(RowsById(FM)[E_ID].estimate, true, "the row's price is an estimate now")
    H.same({ FM.SellPostState(), FM.sellState.form.price }, { "post", 1199 }, "the bar's is none: one click")
end)

H.test("sell tab: an item found to have variants by its check keeps its selection; a link not loaded is read again (FRV-744)", function()
    local FM, w = Load({ { id = SWORD, n = 1, variant = EAGLE } }, { sellSearchOfGear = true })
    FM.R().items[tostring(SWORD)] = { v = 0 } -- (checked once: none seen then)
    FM.ahOpen = true
    FM.SellSelect(tostring(SWORD))
    H.eq(FM.sellState.selected, tostring(SWORD), "the item's own row")
    Lists(w, SWORD, { { 800, 1, variant = WHALE }, { 6000, 1, variant = EAGLE } })
    -- the search of Blizzard's Sell page has them all in one answer, which shows two names
    w.env.C_AuctionHouse.SendSellSearchQuery(w.env.C_AuctionHouse.MakeItemKey(SWORD))
    w.Run(5)
    H.eq(FM.SellPostState(), "post", "the row of its variant is selected")
    H.same({ FM.sellState.selected, FM.sellState.form.price }, { E_ID, 5999 }, "at the variant's price")
    local info, unnamed = w.env.C_Container.GetContainerItemInfo, true
    w.env.C_Container.GetContainerItemInfo = function(...)
        local slot = info(...)
        if slot and unnamed then slot.hyperlink = slot.hyperlink:gsub("%[.-%]", "[]") end
        return slot
    end
    w.Fire("BAG_UPDATE_DELAYED")
    H.eq(RowsById(FM)[SWORD .. "/?"] ~= nil, true, "a name not loaded: its variant is not told")
    H.eq(RowsById(FM)[SWORD .. "/?"].listAt ~= nil, true, "still with a price")
    unnamed = false
    w.Run(1.5)
    H.eq(RowsById(FM)[E_ID] ~= nil, true, "a second later it is named")
end)

H.test("sell tab: another variant in the slot drops Confirm and stops Post; a typed price stays with its variant (review round 6)", function()
    local FM, w = Variants({ { id = SWORD, n = 1, variant = EAGLE }, { id = SWORD, n = 1, variant = MONKEY } })
    FM.ahOpen = true
    w.postNeedsConfirm = true
    FM.SellSelect(E_ID)
    Answer(w, SWORD, { { 5000, 1, variant = EAGLE }, { 3000, 1, variant = MONKEY } }, nil, EAGLE)
    FM.SellPostState()
    FM.sellState.form.price, FM.sellState.form.priceSet = 50000, true -- 5g typed for the Eagle
    Click(w)
    Look(w)
    H.eq(FM.SellPostState(), "confirm", "Confirm waits for the Eagle in slot 1")
    w.bags[1], w.bags[2] = w.bags[2], w.bags[1] -- sorted: the Monkey in slot 1
    w.Fire("BAG_UPDATE_DELAYED")
    H.eq(FM.sellState.confirm, nil, "another variant in the slot: the Confirm is dropped")
    H.eq(#w.Calls("ConfirmPostItem"), 0, "nothing confirmed")
    w.postNeedsConfirm = nil
    FM.SellPostState()
    H.same({ FM.sellState.form.price, FM.sellState.selected }, { 50000, E_ID }, "the Eagle keeps its typed price")
    -- the slot changes again before the bags' event: Post checks the variant too
    w.bags[1], w.bags[2] = w.bags[2], w.bags[1]
    Click(w)
    H.eq(#w.Calls("PostItem"), 1, "only the first post went out")
    H.eq(FM.sellState.note.text, "Your bags changed: click Post again.", "the Monkey is not posted at the Eagle's price")
end)

H.test("variants: one price per variant and day from the day's first snapshot with gear data, kept 7 days (FRV-744)", function()
    local FM, w = Variants()
    local r, key = FM.R(), tostring(SWORD)
    local day = FM.UsualDay(FM.Now())
    r.gearDays = { [tostring(day - 8)] = { [key] = "1001:5" }, [tostring(day - 7)] = { [key] = "1001:5" } }
    Gear(FM, { { nil, 900 }, { 1001, 7000 }, { 1002, 1400 } })
    r.last.gear[key] = r.last.gear[key] .. ";1:1:1001:1:28:5240=" .. FM.Enc(6500) .. ":1:3" -- the same Eagle of another level
    r.last.gear["77"] = "=5:1:3;1::1:28:5240=6:1:3"
    FM.RecordVariantDay(r.last)
    w.Run(1)
    H.same(r.gearDays, { [tostring(day - 7)] = { [key] = "1001:5" },
        [tostring(FM.UsualDay(r.last.t))] = { [key] = "1001:" .. FM.Enc(6500) .. ";1002:" .. FM.Enc(1400) } },
        "the cheapest of each, none of gear without variants, the eighth day gone")
    Gear(FM, { { 1001, 100 } })
    FM.RecordVariantDay(r.last)
    w.Run(1)
    H.eq(r.gearDays[tostring(FM.UsualDay(r.last.t))][key]:find(FM.Enc(6500), 1, true) ~= nil, true, "once a day")
    FM.RecordVariantDay({ t = FM.Now() })
    H.eq(FM.VariantUsual(key, "1001"), FM.Dec("5"), "the days before today count")
    H.eq(FM.VariantUsual(key, "1002"), 1400, "without any, today's")
end)

H.test("sell tab: the bar's Deposit, You get and Profit follow what it holds, Max sets all units (FRV-731)", function()
    local FM, w = Load(BAGS())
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
    local make = w.env.CreateFrame
    w.env.CreateFrame = function(...) -- the scripts kept, for the click on Max
        local f = make(...)
        f.scripts = {}
        f.SetScript = function(self, name, fn) self.scripts[name] = fn end
        return f
    end
    FM.SellCreateBar(w.env.CreateFrame("Frame"), { x = 14, y = -532, w = 932 })
    FM.sellState.bar.IsVisible = function() return true end
    FM.SellShowBar()
    local bar = FM.sellState.bar
    FM.SellSelect(tostring(LEATHER))
    Answer(w, LEATHER, { { 205, 100 } })
    FM.SellUpdateBar()
    local function Shown() return { Plain(bar.deposit:GetText()), Plain(bar.get:GetText()), Plain(bar.profit:GetText()) } end
    local row = RowsByKey(FM)[tostring(LEATHER)]
    local function Money(v) return Plain(FM.FormatMoney(v)) end
    H.same(Shown(), { Money(row.deposit), Money(row.youGet), Money(row.profit) }, "the defaults: the row's numbers")
    H.eq(bar.units:GetText(), "25", "the box holds the number alone")
    local form = FM.sellState.form
    form.units, form.price, form.priceSet = 12, 50, true
    FM.SellUpdateBar()
    H.same(Shown(), { Money(9 * 12), Money(570), Money(570 - 1200) }, "half the units at another price")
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
        local FM, w = Load(BAGS())
        FM.GetSettings().tableSellBid = on
        FM.ahOpen, w.postNeedsConfirm = true, confirm or nil
        FM.SellSelect(tostring(SWORD))
        Answer(w, SWORD, { { 5000, 1 } })
        FM.SellPostState() -- (the bar's form of the row)
        FM.sellState.form.bid = bid
        Click(w)
        local call = w.Calls("PostItem")[1]
        if not call then return select(3, FM.SellPostState()) end
        local args = { call.args[2], call.args[3], call.post.bid or false, call.args[4] }
        if confirm then
            Look(w)
            Click(w)
            local again = w.Calls("ConfirmPostItem")[1]
            H.same({ again.args, again.post }, { call.args, call.post }, "the confirm: the same arguments")
        end
        return args, FM.sellState.note.text
    end
    H.eq(H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua" }).DEFAULTS.tableSellBid, false, "off by default")
    H.same((Post(false, 100)), { 3, 1, false, 4999 }, "off: no bid, whatever the form held")
    H.same((Post(true, nil)), { 3, 1, false, 4999 }, "on, empty: a buyout only")
    local args, note = Post(true, 100)
    H.same({ args, note:find("bids from", 1, true) ~= nil }, { { 3, 1, 100, 4999 }, true }, "a bid under the price")
    H.same((Post(true, 4998, true)), { 3, 1, 4998, 4999 }, "1c under it, with the AH's confirm")
    H.same((Post(true, nil, true)), { 3, 1, false, 4999 }, "no bid, with the confirm")
    H.eq(Post(true, 4999), "Bid: less than the price.", "at the price")
    H.eq(Post(true, 9000), "Bid: less than the price.", "above it")
    H.eq(Post(true, 0), "Bid: at least 1c, or empty.", "a typed 0")
    -- a commodity takes none; the next row starts without one
    local FM, w = Load(BAGS())
    FM.GetSettings().tableSellBid = true
    FM.ahOpen = true
    FM.SellSelect(tostring(LEATHER))
    Answer(w, LEATHER, { { 205, 100 } })
    FM.SellPostState()
    FM.sellState.form.bid = 100000
    Click(w)
    H.same({ #w.Calls("PostCommodity"), w.Calls("PostCommodity")[1].args[4] }, { 1, 204 }, "a commodity: posted, four arguments")
    w.Run(0.5)
    FM.SellSelect(tostring(SWORD))
    FM.SellPostState()
    H.eq(FM.sellState.form.bid, nil, "another row: empty")
end)

---------------------------------------------------------------- from an answer to the screen (FRV-1223), the whole AddOn

H.test("Selling: the selected row's price is on screen two frames after its answer's event at most, once (FRV-1223)", function()
    local FRAME = 0.05
    local w = AH.New({ seed = 8, frame = FRAME, settings = { undercutOnOpen = false }, again = { 0.3, 0.9 } })
    local FM = w.FM
    w.Give(9001, 40)
    w.OtherPosts(9001, 300, 50, "Seller1")
    w.Open("sell")
    w.Run(3)
    local came, events, drawn = nil, 0, {}
    FM.On("COMMODITY_SEARCH_RESULTS_UPDATED", function() came, events = came or w.Now(), events + 1 end)
    local Draw, page = FM.RefreshTable, FM.AHPageView("sell")
    FM.RefreshTable = function(v)
        if v == page and came then drawn[#drawn + 1] = w.Now() end
        return Draw(v)
    end
    FM.SellSelect("9001")
    H.eq(w.Until(function() return #drawn > 0 end, 5), true, "(answered and drawn)")
    local frames = math.floor((drawn[1] - came) / FRAME + 0.5)
    H.eq(frames <= 2, true, frames .. " frames")
    local row
    for _, r in ipairs(page.rowsCache) do row = r.key == "9001" and r or row end
    H.eq(row.listAt, 299, "priced 1c under the cheapest")
    H.eq(Sc.Sell(w).text, "Post", "the button")
    local entry = FM.live["9001"]
    w.Run(2)
    H.same({ events, FM.live["9001"] == entry }, { 3, true }, "the same answer's two later events change nothing")
end)

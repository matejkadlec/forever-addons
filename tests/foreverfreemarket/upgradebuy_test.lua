-- ForeverFreeMarket ui/UpgradeBuy.lua: the Upgrades tab's buy window (FRV-204), at the test Auction House
-- (tests/lib/test_ah.lua), with a search queue of the test's own. Rules:
--   * opening it at the AH asks the search queue once for the row's variant, as somebody waiting for it (FRV-759; the
--     searches themselves: buycheck_test.lua); not away from the AH, not in combat; while it waits it says for what
--   * of the answer the cheapest auction with the row's bonus IDs, with a buyout, not yours
--   * none: "gone", the row marked gone (grey in the tab until the next snapshot), Buy off; not when an auction's variant,
--     the row's, or the rest of a longer answer is not known
--   * found dearer than at the scan: both prices, Buy on; above your gold: red, your gold, Buy off
--   * Buy calls PlaceBid exactly once with that auction's ID and its buyout; a second click before the answer does
--     nothing; AUCTION_HOUSE_PURCHASE_COMPLETED for it: "Bought", the row gone
--   * ItemNotFound, another error or no answer in 10 s (FRV-1034): Buy off and the row looked up again by itself; still
--     listed, Buy tries it again and the window says that the last click did not buy it; not listed, the next one. One the
--     AH does not find twice is left out. A click the client dropped: Buy on at once
--   * the client sells only from its last item search (FRV-1123): another item searched, the row is looked up again before
--     Buy is on, by itself until a minute after the last click here, then by the button ("Check"); a click the client did not
--     take is looked up again too where the client does not say whether it knows the auction, after two in a row the window opens
--     the item in the AH's own window; one ignored on an auction it knows needs one more click and nothing else, and an auction
--     it does not know is not clicked but looked up again (FRV-1265)
--   * while a purchase of another listing is on its way Buy is off and the window says why; it follows within a second when
--     that one begins or ends, without a click or a new search (FRV-1045)
--   * the game blocking PlaceBid turns Buy off for the session and offers the item on the Buy tab (FRV-503)
--   * no answer to the search says so; the window closed, its request is dropped; closing the AH closes the window
--   * the item's own tooltip on hover keeps Pawn's lines when the item's data arrives while it shows (FRV-961)
--   * the listing's item is kept loaded (FRV-1269): Buy waits for it, 3 s at most, asked for twice a second at most; the window says
--     so, and while the deep scan's list still loads; an ignored click there leaves Buy on
-- Whether the client takes Buy's click for PlaceBid is the in-game test's job.

local H = require("harness")
local AH = require("test_ah")
local UI = require("ui_stubs")
local ItemTip = require("item_tooltip")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/AHTraffic.lua", "scan/ItemList.lua", "trade/Upgrades.lua",
    "trade/Purchase.lua", "ui/Layers.lua", "ui/Tooltip.lua", "ui/UpgradeChecks.lua", "ui/Upgrades.lua", "ui/UpgradeBuy.lua" }

local GREAVES, OTHER_ITEM, LEVEL = 7542, 2488, 44
local SUFFIX = { ["12733"] = 33, ["12724"] = 24 } -- the suffixes of the greaves' variants by their bonus IDs
local ITEMS = { [GREAVES] = { name = "Champion's Greaves", stack = 1, vendor = 900, class = 4, gear = true, level = LEVEL, variants = {
    [33] = { name = "Champion's Greaves of Power", bonus = 12733 }, [24] = { name = "Champion's Greaves of the Bear", bonus = 12724 } } } }

-- The files at an open AH; w: its world; ah: what the test's search queue was asked (sent) and what the server lists
local function Load(itemData, ui)
    local w = AH.With(FILES, { seed = 204, frame = 0.1, money = 40262, items = ITEMS, itemData = itemData, ui = ui }) -- 4g 02s 62c
    local FM, env = w.FM, w.env
    FM.InitializeSavedData()
    FM.R().last = { t = env.clock - 300, fp = {}, gear = {}, source = "fm" }
    FM.ahOpen = true
    env.refreshed = 0
    FM.RefreshTable = function() env.refreshed = env.refreshed + 1 end
    local ah = { sent = {}, unreadable = {}, w = w }
    -- the search queue (scan/SearchQueue.lua); what its answer leaves for FM.LiveAnswer (core/Store.lua): Answer below
    FM.live, FM.livePartial, FM.liveVariant = {}, {}, {}
    FM.ListingBonus = function(e) return e.bonus end -- (scan/Search.lua)
    FM.SearchKind = function() return "i", true end
    FM.SearchLoadItem = function(key) env.C_Item.RequestLoadItemDataByID(FM.ItemIDFromKey(key)) end -- (scan/SearchForms.lua)
    FM.BuyOpenInAH = function(key)
        ah.opened = key
        return true
    end
    FM.SearchRequest = function(key, kind, who, asked, told, anew, bonus)
        ah.sent[#ah.sent + 1] = { key = key, kind = kind, who = who, asked = asked, told = told, anew = anew, bonus = bonus }
        ah.at = env.clock
        ah.waits, ah.ended = true, nil
        return true
    end
    FM.SearchRequestText = function() return ah.waits and "Checking the price..." or nil end
    FM.SearchRequestEnded = function() return ah.ended end
    FM.SearchRequestDrop = function(who) if who == "upgrade" then ah.waits = nil end end
    -- The server lists these greaves from now on (Auction below); one it had and that is not named is gone
    function ah.List(...)
        local keep = {}
        for _, a in ipairs({ ... }) do
            local on = w.server.auctions[a.id]
            if not on and a.own then
                on = w.MyAuction(GREAVES, a.unit)
                on.variant = SUFFIX[a.bonus]
            elseif not on then
                on = w.OtherPosts(GREAVES, a.unit, 1, nil, { id = a.id, bid = false, variant = SUFFIX[a.bonus or "12733"] })
            end
            if on.died then error("auction " .. a.id .. " is gone: a new one has a new ID") end
            keep[on.id], ah.unreadable[on.id] = true, a.bonus == nil or nil
        end
        for _, a in ipairs(w.server.Truth(GREAVES)) do
            if not keep[a.id] then w.OtherCancels(a.id) end
        end
    end
    -- Your click on Buy
    function ah.Buy()
        w.inClick = true
        local out = FM.UpgradeBuyClick()
        w.inClick = nil
        return out
    end
    -- The PlaceBids that went out: { auction ID, amount }
    function ah.Bids()
        local bids = {}
        for i, call in ipairs(w.Calls("PlaceBid")) do bids[i] = { call.args[1], call.args[2] } end
        return bids
    end
    -- The world runs until the event comes
    function ah.Till(event, seconds)
        local before = w.fired[event] or 0
        H.eq(w.Until(function() return (w.fired[event] or 0) > before end, seconds or 3), true, "(" .. event .. " comes)")
    end
    w.Fire("PLAYER_LOGIN") -- (scan/ItemList.lua listens to the searches from here)
    w.Fire("AUCTION_HOUSE_SHOW")
    return FM, env, ah, w
end

-- One of the greaves for ah.List: its variant (bonus IDs, "" without a suffix, nil: one whose link the client cannot read),
-- buyout, yours or not (the AH names the ID of yours)
local function Auction(id, bonus, buyout, own)
    return { id = id, bonus = bonus, unit = buyout, own = own or nil }
end

-- The Upgrades row of the greaves "of Power" (bonus 12733), 90s when scanned
local function Row(FM)
    return { id = "7542:12733", key = "7542", itemID = 7542, bonus = "12733", name = "Champion's Greaves of Power", quality = 2,
        price = 9000, link = "|cff1eff00|H" .. FM.GearLink("7542", ":1:12733", 44) .. "|h[Champion's Greaves of Power]|h|r" }
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- What a check of the greaves reads: every variant listed is searched, the one of this bonus last, so the client's list is that
local function Read(FM, env, ah, bonus)
    local w, api = ah.w, env.C_AuctionHouse
    local own, listed, order, bonusOf = SUFFIX[bonus] or 0, {}, {}, { [0] = "" }
    for b, suffix in pairs(SUFFIX) do bonusOf[suffix] = b end
    for _, a in ipairs(w.server.Truth(GREAVES)) do listed[a.variant or 0] = true end
    for _, suffix in ipairs({ 0, 24, 33 }) do
        if listed[suffix] and suffix ~= own then order[#order + 1] = suffix end
    end
    order[#order + 1] = own
    local list = {}
    for _, suffix in ipairs(order) do
        H.eq(w.Search(GREAVES, 10, suffix), true, "(the search is answered)")
        local itemKey = api.MakeItemKey(GREAVES, LEVEL, suffix)
        for i = 1, api.GetNumItemSearchResults(itemKey) do
            local r = api.GetItemSearchResultInfo(itemKey, i)
            -- (a link without a name yet: the variant searched, as the queue has it)
            local told = FM.LinkNameless(r.itemLink) and bonusOf[suffix] or FM.GearBonusKey(FM.GearVariant(r.itemLink))
            list[#list + 1] = { auctionID = r.auctionID, unit = r.buyoutAmount, qty = r.quantity, own = r.containsOwnerItem or nil,
                bonus = not ah.unreadable[r.auctionID] and told or nil }
        end
    end
    table.sort(list, function(x, y) return x.unit < y.unit end)
    return list
end

-- The request ends: how (nil: "answered"), with what the AH lists; part: as the cheapest ones of a longer answer; variant: it
-- told of the variant asked for alone, the other rows are from before
local function Answer(FM, env, ah, how, part, variant)
    local last, at = ah.sent[#ah.sent], ah.at
    local told = how ~= "silent" and how ~= "refused"
    local list = told and Read(FM, env, ah, last.bonus)
    ah.waits, ah.ended = nil, { how = how or "answered", t = env.clock }
    if told then
        local entry = { t = env.clock, kind = "i", list = list, partial = part, bonus = {} }
        for _, e in ipairs(list) do
            if e.bonus then
                entry.bonus[e.bonus] = entry.bonus[e.bonus] or {}
                table.insert(entry.bonus[e.bonus], { e.unit, 1 })
            end
        end
        FM.live[last.key], FM.livePartial[last.key] = not part and entry or nil, part and entry or nil
        FM.PurchaseSearched(last.key, variant and last.bonus or nil, at) -- (as ui/buy/Frames.lua does)
    end
    FM.UpgradeCheckEnded(last.key, last.bonus)
end

H.test("upgrade buy: one request of the queue, the cheapest auction of the row's variant with a buyout, not yours", function()
    local FM, env, ah = Load()
    local row = Row(FM)
    ah.List(
        Auction(5, "12733", 100, true), -- yours
        Auction(2, "12724", 5000),      -- another variant, cheaper
        Auction(3, "12733", 8800),
        Auction(1, "12733", 9500))
    FM.UpgradeBuyOpen(row)
    H.same(ah.sent, { { key = "7542", kind = "i", who = "upgrade", asked = true, told = true, anew = true, bonus = "12733" } },
        "one request for the row's variant, a new answer asked for")
    H.eq(FM.UpgradeBuyState().state, "searching", "waiting for the answer")
    H.eq(Plain(FM.UpgradeBuyState().line2), "Checking the price...", "what for")
    H.eq(FM.UpgradeBuyState().buy, false, "Buy off meanwhile")
    FM.UpgradeCheckEnded("7542", "12724")
    H.eq(FM.UpgradeBuyState().state, "searching", "another variant's check: not this one")
    Answer(FM, env, ah)
    local state = FM.UpgradeBuyState()
    H.eq(state.state, "found", "found")
    H.same(state.found, { auctionID = 3, buyout = 8800, listed = 1 }, "the cheapest auction of the row's suffix")
    H.eq(Plain(state.line1), "Buyout: 88s 00c", "its buyout")
    H.eq(state.buy, true, "Buy on: within your gold, under the scanned price")
    H.eq(state.shown, true, "the window shows")
    H.eq(Plain(env.ForeverMarketUpgradeBuy.name:GetText()), "Champion's Greaves of Power", "the item with its suffix")
end)

H.test("upgrade buy: none of the row's variant: gone, the row grey, Buy off; not after a part of a longer answer", function()
    local FM, env, ah, w = Load()
    local row = Row(FM)
    ah.List(Auction(2, "12724", 5000))
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah, nil, true)
    H.eq(FM.UpgradeBuyState().state, "unknown", "the rest of the list may have it")
    H.eq(FM.UpgradeGone(row), false, "not marked gone")
    H.eq(env.ForeverMarketUpgradeBuy.search:IsShown(), true, "the Buy tab offered (FRV-777)")
    -- a part whose only listing has an unreadable link, and one that lists the variant
    ah.List(Auction(4, nil, 100))
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah, nil, true)
    H.same({ FM.UpgradeBuyState().state, FM.UpgradeGone(row) }, { "unknown", false }, "an unreadable link in a part: unclear")
    ah.List(Auction(12, "12724", 5000), Auction(3, "12733", 8800))
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah, nil, true)
    H.same(FM.UpgradeBuyState().found, { auctionID = 3, buyout = 8800, listed = 1 }, "a part that lists the variant: found")
    -- the variant's own answer counts before a part of the item's that came with it
    ah.List(Auction(12, "12724", 5000))
    FM.liveVariant["7542"] = { t = env.clock, only = true, bonusAt = { ["12733"] = env.clock }, bonus = { ["12733"] = { { 8700, 1 } } },
        list = { { auctionID = 6, bonus = "12733", unit = 8700, qty = 1 } } }
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah, nil, true)
    H.same(FM.UpgradeBuyState().found, { auctionID = 6, buyout = 8700, listed = 1 }, "the variant's own answer: found")
    FM.liveVariant = {}
    -- a part from before the lookup says nothing
    w.Run(60)
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah, "silent")
    H.eq(FM.UpgradeBuyState().state, "noanswer", "no answer, an older part: no answer")
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah, "empty")
    local state = FM.UpgradeBuyState()
    H.eq(state.state, "gone", "gone")
    H.eq(Plain(state.line1), "This listing is gone (sold, cancelled or expired).", "says so")
    H.eq(state.buy, false, "Buy off")
    H.eq(FM.UpgradeGone(row), true, "the row marked gone")
    H.eq(env.refreshed, 1, "the tab draws it grey")
end)

H.test("upgrade buy: a listing that cannot be told apart is not called gone: the Buy tab instead (review round 2)", function()
    local FM, env, ah = Load()
    -- a row the deep scan could not read the suffix of (variant ""), while the AH lists the item's suffixes
    local row = Row(FM)
    row.id, row.bonus, row.name = "7542:", "", "Champion's Greaves"
    ah.List(Auction(1, "12733", 9500), Auction(2, "12724", 5000))
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    local state = FM.UpgradeBuyState()
    H.eq(state.state, "unknown", "not known which of them it is")
    H.eq(Plain(state.line1), "This listing cannot be told apart from the item's other suffixes: look for it on the Buying tab.", "says so")
    H.eq(state.buy, false, "Buy off")
    H.eq(env.ForeverMarketUpgradeBuy.search:IsShown(), true, "the plain search offered")
    H.eq(FM.UpgradeGone(row), false, "the row is not marked gone")
    -- an item without suffixes: its row's "" matches the listings, found as usual
    ah.List(Auction(3, "", 4000))
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    H.same(FM.UpgradeBuyState().found, { auctionID = 3, buyout = 4000, listed = 1 }, "no bonus IDs on either side: found")
    -- a result whose link the client cannot read yet is never bought, and leaves the row's listing unclear
    local unreadable = Auction(4, nil, 100)
    ah.List(unreadable)
    local power = Row(FM)
    FM.UpgradeBuyOpen(power)
    Answer(FM, env, ah)
    H.eq(FM.UpgradeBuyState().state, "unknown", "an unreadable link: unclear, not found and not gone")
    H.eq(FM.UpgradeGone(power), false, "not marked gone")
    ah.List(unreadable, Auction(5, "12733", 9000))
    FM.UpgradeBuyOpen(power)
    Answer(FM, env, ah)
    H.same(FM.UpgradeBuyState().found, { auctionID = 5, buyout = 9000, listed = 1 }, "the readable listing of the row's suffix, not the cheaper unreadable one")
end)

H.test("upgrade buy: dearer than at the scan shows both prices; above your gold red, your gold, Buy off", function()
    local FM, env, ah, w = Load()
    local row = Row(FM)
    ah.List(Auction(1, "12733", 9500))
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    local state = FM.UpgradeBuyState()
    H.eq(state.line1:find("|cFFFF9933", 1, true) ~= nil, true, "the price now in orange")
    H.eq(Plain(state.line2), "was 90s 00c when scanned", "the scanned price")
    H.eq(state.buy, true, "Buy on")
    w.money = 5000
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    state = FM.UpgradeBuyState()
    H.eq(state.line1:find("|cFFFF5555", 1, true) ~= nil, true, "red above your gold")
    H.eq(Plain(state.line2), "was 90s 00c when scanned. You have 50s 00c", "your gold")
    H.eq(state.buy, false, "Buy off")
    H.eq(ah.Buy(), false, "a click buys nothing")
    H.eq(#ah.Bids(), 0, "no PlaceBid")
end)

H.test("upgrade buy: Buy calls PlaceBid once with the auction's ID and buyout, then the purchase's answer", function()
    local FM, env, ah, w = Load()
    local row = Row(FM)
    ah.List(Auction(3, "12733", 8800), Auction(9, "12724", 5000))
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    -- (a purchase on Blizzard's page is on its way, so the AH answers that one first)
    env.C_AuctionHouse.PlaceBid(9, 5000)
    H.eq(ah.Buy(), true, "the call went out")
    H.same(ah.Bids(), { { 9, 5000 }, { 3, 8800 } }, "PlaceBid(auctionID, buyout)")
    H.eq(FM.UpgradeBuyState().state, "buying", "waiting for the answer")
    H.eq(FM.UpgradeBuyState().buy, false, "Buy off")
    H.eq(ah.Buy(), false, "a second click before the answer")
    H.eq(#ah.Bids(), 2, "does nothing")
    ah.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.eq(w.server.bought[1].id, 9, "(the other one)")
    H.eq(FM.UpgradeBuyState().state, "buying", "another auction's purchase: not this one")
    ah.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.eq(Plain(FM.UpgradeBuyState().line1), "Bought. It arrives by mail.", "bought")
    H.eq(FM.UpgradeGone(row), true, "the row marked gone")
    H.eq(FM.UpgradeBuyState().buy, false, "Buy stays off")
end)

H.test("upgrade buy: an error or no answer looks the row up again by itself; what the list then shows decides (FRV-1034)", function()
    local FM, env, ah, w = Load()
    local row = Row(FM)
    local function State()
        local state = FM.UpgradeBuyState()
        return { state.state, state.buy, state.found and state.found.auctionID }
    end
    FM.UpgradeBuyOpen(row)
    ah.List(Auction(5, "12733", 8700), Auction(3, "12733", 8800))
    Answer(FM, env, ah)
    ah.Buy()
    H.eq(ah.Bids()[1][1], 5, "the cheapest")
    -- somebody was faster, and the AH goes on listing it for a while
    w.o.ghost, w.o.ghostFor = 1, { 20, 20 }
    w.OtherBuys(5)
    ah.Till("AUCTION_HOUSE_SHOW_ERROR")
    local state = FM.UpgradeBuyState()
    H.same({ state.state, state.buy, Plain(state.line1), Plain(state.line2) }, { "unsure", false,
        "The last click has no clear answer yet: the listing is looked up again first.", "The Auction House did not find this listing." }, "not found")
    H.same({ ah.Buy(), #ah.Bids(), #ah.sent }, { false, 1, 1 }, "nothing is bought meanwhile")
    w.Run(1.2)
    H.same({ #ah.sent, FM.UpgradeBuyState().state }, { 2, "searching" }, "looked up again by itself")
    Answer(FM, env, ah)
    state = FM.UpgradeBuyState()
    H.same(State(), { "found", true, 5 }, "still listed: Buy is on for it again")
    H.eq(Plain(state.line2):find("The last click did not buy it, and it is still listed: Buy tries it again", 1, true) ~= nil, true, Plain(state.line2))
    -- the second time: the AH lists what it does not find
    ah.Buy()
    ah.Till("AUCTION_HOUSE_SHOW_ERROR")
    w.Run(1.2)
    Answer(FM, env, ah)
    H.same(State(), { "found", true, 3 }, "not found twice: the next one")
    H.eq(Plain(FM.UpgradeBuyState().line2):find("lists the last one but does not find it", 1, true) ~= nil, true, "it says why")
    -- no answer in 10 s, still listed
    w.nextLost.bid = true
    ah.Buy()
    H.eq(ah.Bids()[3][1], 3, "the next one")
    w.Run(10.1)
    H.same({ FM.UpgradeBuyState().buy, #ah.sent }, { false, 4 }, "no answer: looked up again")
    Answer(FM, env, ah)
    H.same(State(), { "found", true, 3 }, "still listed: again")
    -- no answer, and it is not listed any more: bought by someone else, or by you
    w.nextLost.bid = true
    ah.Buy()
    w.Run(10.1)
    ah.List(Auction(7, "12733", 8900))
    Answer(FM, env, ah)
    state = FM.UpgradeBuyState()
    H.same(State(), { "found", true, 7 }, "gone from the list: the next one")
    H.eq(Plain(state.line2):find("that listing is gone", 1, true) ~= nil, true, Plain(state.line2))
    -- no answer, then its own late one
    w.nextLate.bid = 12
    ah.Buy()
    w.Run(10.1)
    H.same({ FM.UpgradeBuyState().state, ah.waits }, { "searching", true }, "(looked up again)")
    ah.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.same({ FM.UpgradeBuyState().state, FM.UpgradeGone(row), ah.waits }, { "bought", true, nil }, "its late answer: bought, the lookup dropped")
    Answer(FM, env, ah)
    H.eq(FM.UpgradeBuyState().state, "bought", "the lookup that was on its way changes nothing")
end)

H.test("upgrade buy: no clear answer and a cheaper one listed meanwhile: the same listing first, for a minute from its click (FRV-1178)", function()
    local FM, env, ah, w = Load()
    FM.UpgradeBuyOpen(Row(FM))
    ah.List(Auction(5, "12733", 8700))
    Answer(FM, env, ah)
    w.nextLost.bid = true
    ah.Buy()
    w.Run(10.1)
    ah.List(Auction(6, "12733", 8600), Auction(5, "12733", 8700))
    Answer(FM, env, ah)
    local state = FM.UpgradeBuyState()
    H.same({ state.state, state.found.auctionID }, { "found", 5 }, "the one its late answer can still buy")
    w.Run(60)
    FM.UpgradeBuyOpen(Row(FM))
    Answer(FM, env, ah)
    H.eq(FM.UpgradeBuyState().found.auctionID, 6, "later the cheapest")
end)

H.test("upgrade buy: an unclear click on another variant of the item: that variant is asked for first, then the row's (FRV-1034)", function()
    local POWER, OTHER = "12733", "12724"
    for _, case in ipairs({ "opened after it", "open meanwhile", "from the Buying tab" }) do
        local FM, env, ah, w = Load()
        local row, other = Row(FM), Row(FM)
        other.id, other.bonus, other.name = "7542:" .. OTHER, OTHER, "Champion's Greaves of the Bear"
        local function Asked() return ah.sent[#ah.sent].bonus end
        ah.List(Auction(3, POWER, 8800), Auction(6, OTHER, 8900))
        w.nextRefuse.bid = 1
        if case == "from the Buying tab" then
            -- (the window shows the other one already)
            FM.UpgradeBuyOpen(other)
            Answer(FM, env, ah, nil, nil, true)
            w.nextLate.bid = 0.3
            w.inClick = true
            FM.PurchaseAuction({ key = "7542", auctionID = 3, buyout = 8800, listed = 1, variant = POWER, owner = "buy", on = function() end })
            w.inClick = nil
            H.same({ FM.UpgradeBuyState().state, ah.Buy() }, { "found", false }, case .. ": another purchase is on its way")
        else
            FM.UpgradeBuyOpen(row)
            Answer(FM, env, ah, nil, nil, true)
            -- (the client keeps the other one's search back until the bid is answered, at most 5 s)
            w.nextLate.bid = case == "open meanwhile" and 8 or nil
            ah.Buy()
        end
        if case == "open meanwhile" then
            FM.UpgradeBuyOpen(other)
            Answer(FM, env, ah, nil, nil, true)
            H.same({ FM.UpgradeBuyState().state, FM.UpgradeBuyState().buy }, { "found", false }, case .. ": another purchase is on its way")
        end
        ah.Till("AUCTION_HOUSE_SHOW_ERROR")
        if case == "opened after it" then
            w.Run(1)
            FM.UpgradeBuyOpen(other)
        elseif case == "open meanwhile" then
            w.Run(0.6)
            H.same({ FM.UpgradeBuyState().state, FM.UpgradeBuyState().buy }, { "searching", false }, case .. ": a list can tell by now: looked up at once")
        else
            H.eq(w.Until(function() return FM.UpgradeBuyState().state == "unsure" end, 0.6), true, case .. ": the window says why Buy is off")
            w.Run(1)
        end
        H.eq(Asked(), POWER, case .. ": the variant of the click goes first")
        -- no answer to that: once more
        Answer(FM, env, ah, "silent")
        H.eq(FM.UpgradeBuyState().state, "unsure", case .. ": still not clear")
        local sent = #ah.sent
        w.Run(10.2)
        H.same({ #ah.sent, Asked() }, { sent + 1, POWER }, case .. ": asked again")
        Answer(FM, env, ah, nil, nil, true)
        H.eq(FM.PurchaseUndecided("7542"), nil, case .. ": its own answer tells")
        w.Run(0.1)
        H.same({ #ah.sent, Asked(), FM.UpgradeBuyState().buy }, { sent + 2, OTHER, false }, case .. ": then the row's own listing")
        Answer(FM, env, ah, nil, nil, true)
        local state = FM.UpgradeBuyState()
        H.same({ state.state, state.buy, state.found.auctionID }, { "found", true, 6 }, case .. ": Buy is on")
        ah.Buy()
        H.same(ah.Bids()[#ah.Bids()], { 6, 8900 }, case .. ": the row's own variant is bought")
    end
end)

H.test("upgrade buy: a click the client did not take, which does not say what it knows, is looked up again, after two the AH's own window; one it dropped: Buy on at once (FRV-1034, FRV-1123)", function()
    local FM, env, ah, w = Load()
    w.Lacks("GetAuctionInfoByID")
    local row = Row(FM)
    ah.List(Auction(3, "12733", 8800))
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    local state
    local function NotTaken()
        w.nextMute.bid = true
        ah.Buy()
        w.Run(0.1)
        state = FM.UpgradeBuyState()
    end
    NotTaken()
    H.same({ state.state, state.buy, #ah.sent, Plain(state.line2) }, { "searching", false, 2, "The AH did not take the click. Checking the listing..." }, "looked up again at once")
    Answer(FM, env, ah)
    state = FM.UpgradeBuyState()
    H.same({ state.state, state.buy, (Plain(state.line2):match("^Checked again: click Buy")) }, { "found", true, "Checked again: click Buy" }, "then Buy")
    NotTaken()
    local window = env.ForeverMarketUpgradeBuy
    H.same({ state.state, state.buy, #ah.sent, window.search:IsShown(), window.search:GetText() }, { "deaf", false, 2, true, "Open in the AH" }, "two in a row")
    window.search.scripts.OnClick(window.search)
    H.same({ ah.opened, window:IsShown() }, { "7542", false }, "the AH's own window")
    FM.UpgradeBuyOpen(row)
    H.eq(#ah.sent, 3, "opened again: looked up")
    Answer(FM, env, ah)
    -- the client keeps the click behind another request, and a newer one takes its place
    env.C_AuctionHouse.QueryOwnedAuctions()
    ah.Buy()
    H.eq(FM.UpgradeBuyState().state, "buying", "(it waits)")
    env.C_AuctionHouse.QueryOwnedAuctions()
    state = FM.UpgradeBuyState()
    H.same({ state.state, state.buy, (Plain(state.line2):match("^[^,]+, click again")) }, { "found", true, "The AH dropped it, click again" }, "dropped")
    H.eq(#ah.Bids(), 3, "one call per click")
end)

H.test("upgrade buy: another item searched since: looked up again before Buy is on, a minute after the last click by \"Check\" (FRV-1123)", function()
    local FM, env, ah, w = Load()
    local row = Row(FM)
    ah.List(Auction(3, "12733", 8800))
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    local window = env.ForeverMarketUpgradeBuy
    local function Other() env.C_AuctionHouse.SendSearchQuery(env.C_AuctionHouse.MakeItemKey(OTHER_ITEM, 22)) end
    H.same({ FM.UpgradeBuyState().buy, FM.ListHeldBy() }, { true, "upgrade" }, "(found, the list is kept)")
    Other()
    H.eq(ah.Buy(), false, "a click right after it buys nothing")
    H.eq(#ah.Bids(), 0, "no call the client would not take")
    w.Run(3)
    H.same({ #ah.sent, FM.UpgradeBuyState().state }, { 2, "searching" }, "looked up again, once")
    Answer(FM, env, ah)
    H.eq(FM.UpgradeBuyState().buy, true, "Buy is on")
    w.Run(60)
    H.eq(FM.ListHeldBy(), nil, "a minute later the other searches go on")
    Other()
    w.Run(5)
    H.same({ #ah.sent, window.buy:GetText(), FM.UpgradeBuyState().buy }, { 2, "Check", false }, "nothing by itself")
    ah.Buy()
    H.same({ #ah.sent, #ah.Bids() }, { 3, 0 }, "the click looks it up")
    Answer(FM, env, ah)
    H.same({ window.buy:GetText(), ah.Buy(), #ah.Bids() }, { "Buy", true, 1 }, "then Buy buys")
end)

H.test("upgrade buy: another purchase on its way: Buy off and why, on again within a second after it ended (FRV-1045)", function()
    local WAITS = "Buy waits: another purchase waits for its answer"
    local FM, env, ah, w, sent
    local function State()
        local state = FM.UpgradeBuyState()
        return { state.state, state.buy, Plain(state.line2):find(WAITS, 1, true) ~= nil }
    end
    for _, money in ipairs({ 5000, 40262 }) do -- (with 50s the listing is too dear: only the reason goes)
        FM, env, ah, w = Load()
        w.money = money
        -- Buy on another item, whose answer never comes
        local blade = w.OtherPosts(OTHER_ITEM, 500, 1, nil, { bid = false })
        FM.UpgradeBuyOpen({ id = "2488:", key = "2488", itemID = OTHER_ITEM, bonus = "", name = "Gladius", quality = 1, price = 500 })
        H.eq(w.Search(OTHER_ITEM, 10), true, "(the other item is searched)")
        FM.live["2488"] = { t = env.clock, kind = "i", list = { { auctionID = blade.id, unit = 500, qty = 1, bonus = "" } }, bonus = { [""] = { { 500, 1 } } } }
        ah.waits, ah.ended = nil, { how = "answered", t = env.clock }
        FM.UpgradeCheckEnded("2488", nil)
        w.nextLost.bid = true
        H.same({ State(), ah.Buy() }, { { "found", true, false }, true }, "the other item is clicked")
        -- the window on the greaves meanwhile
        ah.List(Auction(3, "12733", 8800))
        FM.UpgradeBuyOpen(Row(FM))
        Answer(FM, env, ah, nil, nil, true)
        H.same(State(), { "found", false, true }, "Buy off, the window says why")
        sent = #ah.sent
        H.eq(w.Until(function() return FM.PurchasePending() == nil end, 11), true, "(the other one ends without an answer)")
        w.Run(1)
        H.same({ State(), #ah.sent }, { { "found", money > 8800, false }, sent }, "the reason gone and Buy on, no click and no search")
    end
    -- the other way round: Buy is on, then a purchase of the Buying tab begins
    ah.List(Auction(3, "12733", 8800), Auction(6, "12724", 8900))
    local other = Row(FM)
    other.id, other.bonus = "7542:12724", "12724"
    FM.UpgradeBuyOpen(other)
    Answer(FM, env, ah, nil, nil, true)
    H.same(State(), { "found", true, false }, "Buy on")
    w.nextLost.bid, w.inClick = true, true
    FM.PurchaseAuction({ key = "7542", auctionID = 3, buyout = 8800, listed = 1, variant = "12733", owner = "buy", on = function() end })
    w.inClick = nil
    w.Run(1)
    H.same(State(), { "found", false, true }, "Buy off while the Buying tab's purchase is on its way, and why")
end)

H.test("upgrade buy: a blocked PlaceBid turns Buy off for the session and offers the Buy tab", function()
    local FM, env, ah, w = Load()
    local row = Row(FM)
    ah.List(Auction(3, "12733", 8800))
    w.nextBlocked.PlaceBid = "BLOCKED"
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    H.eq(ah.Buy(), false, "blocked during the call")
    local state = FM.UpgradeBuyState()
    H.eq(state.state, "blocked", "blocked")
    H.eq(Plain(state.line1), "The game did not let the AddOn buy: the Buying tab opens it at the Auction House.", "says so")
    H.eq(state.buy, false, "Buy off")
    H.eq(env.ForeverMarketUpgradeBuy.search:IsShown(), true, "the Buy tab's button")
    local shown
    FM.BuyShowSelection = function(title, keys) shown = { title, keys } return true end
    env.ForeverMarketUpgradeBuy.search.scripts.OnClick()
    H.same(shown, { "Champion's Greaves of Power", { { key = "7542" } } }, "the item on the Buy tab, every suffix of it")
    H.eq(FM.UpgradeBuyState().shown, false, "the window makes room")
    FM.UpgradeBuyOpen(row)
    H.eq(FM.UpgradeBuyState().state, "blocked", "until /reload")
    H.eq(#ah.sent, 1, "no more searches")
    H.eq(ah.Buy(), false, "and no purchase")
    H.same({ #ah.Bids(), w.nextBlocked.PlaceBid }, { 0, nil }, "the one blocked call only")
    -- the Buy tab hidden (FRV-738): the same button searches in the AH's own window
    FM.TableTabChecked = function() return false end
    FM.SearchAtAH = function(entries) shown = entries return 1 end
    FM.UpgradeBuyOpen(row)
    state = FM.UpgradeBuyState()
    H.eq(Plain(state.line1), "The game did not let the AddOn buy: search it and buy it in the Auction House's own window.", "no word of the Buy tab")
    H.eq(env.ForeverMarketUpgradeBuy.search:GetText(), "Search at the AH", "the button")
    env.ForeverMarketUpgradeBuy.search.scripts.OnClick()
    H.same({ shown, FM.UpgradeBuyState().shown }, { { { key = "7542" } }, false }, "the item searched, the window makes room")
end)

H.test("upgrade buy: combat, no answer, the window closed, away from the AH, the AH closing", function()
    local FM, env, ah, w = Load()
    local row = Row(FM)
    w.combat = true
    FM.UpgradeBuyOpen(row)
    H.eq(#ah.sent, 0, "in combat: no search")
    H.eq(FM.UpgradeBuyState().state, "combat", "says so")
    w.combat = false
    FM.UpgradeBuyOpen(row)
    H.eq(#ah.sent, 1, "free: the search")
    Answer(FM, env, ah, "silent")
    H.eq(Plain(FM.UpgradeBuyState().line1), "No answer from the Auction House: try again in a moment.", "no answer")
    H.eq(FM.UpgradeGone(row), false, "not called gone")
    FM.UpgradeBuyOpen(row)
    env.ForeverMarketUpgradeBuy:Hide()
    H.eq(ah.waits, nil, "closed: the request is dropped")
    ah.List(Auction(3, "12733", 8800))
    Answer(FM, env, ah)
    H.eq(FM.UpgradeBuyState().found, nil, "a late answer is not read")
    -- found, then a fight: Buy off until it ends
    ah.List(Auction(3, "12733", 8800))
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    w.combat = true
    env.FireEvent("PLAYER_REGEN_DISABLED")
    H.eq(FM.UpgradeBuyState().buy, false, "in combat: Buy off")
    H.eq(ah.Buy(), false, "and no purchase")
    w.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(FM.UpgradeBuyState().buy, true, "after the fight: Buy on")
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    H.eq(FM.UpgradeBuyState().shown, false, "closing the AH closes the window")
    FM.ahOpen = false
    H.eq(ah.Buy(), false, "no purchase away from the AH")
    local sent = #ah.sent
    FM.UpgradeBuyOpen(row)
    H.eq(#ah.sent, sent, "away from the AH: no search")
    H.eq(env.printed[#env.printed]:find("Open the Auction House to buy this listing.", 1, true) ~= nil, true, "says to open it")
end)

H.test("upgrade buy: the item's tooltip keeps Pawn's lines when the item's data arrives while it shows (FRV-961)", function()
    local FM, env = Load()
    local w = { pawn = true }
    ItemTip.Install(env, w)
    env.FireEvent("PLAYER_LOGIN")
    local row = Row(FM)
    FM.UpgradeBuyOpen(row)
    local item = env.ForeverMarketUpgradeBuy.item
    item.scripts.OnEnter(item)
    H.same({ w.tip.owner == item, w.tip.lines }, { true, { "(item)", "Pawn: SetHyperlink " .. Plain(row.link) } }, "the item's own tooltip")
    env.GameTooltip:RefreshData()
    env.GameTooltip:RefreshData()
    H.same(w.tip.lines, { "(the item's data)", "Pawn: SetHyperlink " .. Plain(row.link) }, "once again under the new lines")
end)

H.test("upgrade buy: a click the game ignored on an auction it knows needs one more, no search and no lock (FRV-1265)", function()
    local FM, env, ah, w = Load()
    ah.List(Auction(3, "12733", 8800))
    FM.UpgradeBuyOpen(Row(FM))
    Answer(FM, env, ah)
    for i = 1, 4 do
        w.nextMute.bid = true
        ah.Buy()
        w.Run(0.1)
        local state = FM.UpgradeBuyState()
        H.same({ state.state, state.buy, #ah.sent, #ah.Bids(), Plain(state.line2):find("The game ignored the click: click Buy again", 1, true) ~= nil },
            { "found", true, 1, i, true }, "click " .. i .. ": " .. Plain(state.line2))
    end
    ah.Buy()
    ah.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.eq(w.server.bought[1].id, 3, "the next one buys")
end)

H.test("upgrade buy: an auction the game does not know is not clicked but looked up again (FRV-1265)", function()
    local FM, env, ah, w = Load()
    ah.List(Auction(3, "12733", 8800))
    FM.UpgradeBuyOpen(Row(FM))
    Answer(FM, env, ah)
    w.unknown[3] = true
    ah.Buy()
    w.Run(0.1)
    local state = FM.UpgradeBuyState()
    H.same({ #ah.Bids(), #ah.sent, state.buy }, { 0, 2, false }, "searched, not clicked")
    H.same({ Plain(state.line1), Plain(state.line2) }, { "Looking for this listing at the Auction House...", "Buy waits: the list is checked." }, "and why")
    w.unknown[3] = nil
    Answer(FM, env, ah)
    H.eq(FM.UpgradeBuyState().buy, true, "then Buy is on")
    ah.Buy()
    ah.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.eq(w.server.bought[1].id, 3, "and buys")
end)

H.test("upgrade buy: Buy waits for an item the client dropped, asks for it, and is on once it is there (FRV-1269)", function()
    local FM, env, ah, w = Load(1.2, true)
    ah.List(Auction(3, "12733", 8800))
    FM.UpgradeBuyOpen(Row(FM))
    Answer(FM, env, ah)
    local function State()
        local state = FM.UpgradeBuyState()
        return { state.state, state.buy, Plain(state.line2) }
    end
    H.same(State(), { "found", true, "" }, "(loaded)")
    w.notLoaded[GREAVES] = true
    w.Run(0.6)
    H.same(State(), { "found", false, "Loading the item..." }, "off, and why")
    H.same({ ah.Buy(), #ah.Bids() }, { false, 0 }, "no click")
    w.Run(1.8)
    H.same(State(), { "found", true, "" }, "back")
    H.eq(#w.Calls("RequestLoadItemDataByID") <= 4, true, "asked for at most twice a second")
    -- as the mouse comes to Buy
    w.notLoaded[GREAVES] = true
    local n, buy = #w.Calls("RequestLoadItemDataByID"), env.ForeverMarketUpgradeBuy.buy
    UI.Fire(buy, "OnEnter")
    H.same({ #w.Calls("RequestLoadItemDataByID") - n, FM.UpgradeBuyState().buy }, { 1, false }, "looked at at once")
    w.Run(2)
    H.eq(ah.Buy(), true, "then it goes out")
    ah.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.eq(w.server.bought[1].id, 3, "and buys")
end)

H.test("upgrade buy: an item that does not load: Buy is on after 3 s all the same; an ignored click then leaves it on (FRV-1269)", function()
    local FM, env, ah, w = Load(1)
    ah.List(Auction(3, "12733", 8800))
    w.notLoaded[GREAVES] = "never"
    FM.UpgradeBuyOpen(Row(FM))
    Answer(FM, env, ah)
    H.eq(FM.UpgradeBuyState().buy, false, "off")
    local from = env.clock
    H.eq(w.Until(function() return FM.UpgradeBuyState().buy end, 5), true, "on")
    H.eq(env.clock - from <= 3.7, true, "after 3 s: " .. env.clock - from)
    w.nextMute.bid = true
    ah.Buy()
    w.Run(0.1)
    local state = FM.UpgradeBuyState()
    H.same({ state.buy, Plain(state.line2) }, { true, "The game ignored the click: click Buy again" }, "offered at once")
    ah.Buy()
    ah.Till("AUCTION_HOUSE_PURCHASE_COMPLETED")
    H.eq(w.server.bought[1].id, 3, "the next click buys")
end)

H.test("upgrade buy: while the deep scan's list still loads the window says so, and Buy is not held (FRV-1269)", function()
    local FM, env, ah, w = Load()
    ah.List(Auction(3, "12733", 8800))
    FM.UpgradeBuyOpen(Row(FM))
    Answer(FM, env, ah)
    w.Fire("REPLICATE_ITEM_LIST_UPDATE")
    w.Run(0.6)
    local state = FM.UpgradeBuyState()
    H.same({ state.buy, Plain(state.line2) }, { true, FM.SCAN_LIST_LOADS }, "said")
    w.Run(6)
    H.eq(Plain(FM.UpgradeBuyState().line2), "", "then gone")
end)

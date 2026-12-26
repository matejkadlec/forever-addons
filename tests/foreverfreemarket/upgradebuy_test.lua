-- ForeverFreeMarket ui/UpgradeBuy.lua: the Upgrades tab's buy window (FRV-204), with a stubbed C_AuctionHouse. Rules:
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
--     take is looked up again too, after two in a row the window opens the item in the AH's own window
--   * the game blocking PlaceBid turns Buy off for the session and offers the item on the Buy tab (FRV-503)
--   * no answer to the search says so; the window closed, its request is dropped; closing the AH closes the window
--   * the item's own tooltip on hover keeps Pawn's lines when the item's data arrives while it shows (FRV-961)
-- Whether the client takes Buy's click for PlaceBid is the in-game test's job.

local H = require("harness")
local ItemTip = require("item_tooltip")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/ItemList.lua", "trade/Upgrades.lua",
    "trade/Purchase.lua", "ui/Layers.lua", "ui/Tooltip.lua", "ui/Upgrades.lua", "ui/UpgradeBuy.lua" }

local function Timers(env)
    local queue = {}
    env.C_Timer.After = function(delay, fn) queue[#queue + 1] = { at = env.clock + (delay or 0), fn = fn } end
    function env.Run()
        for _ = 1, 1000 do
            local due
            for i, t in ipairs(queue) do
                if t.at <= env.clock then
                    due = table.remove(queue, i)
                    break
                end
            end
            if not due then return end
            due.fn()
        end
        error("timers keep queueing new timers")
    end
end

local function Load()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.clock = FM.EPOCH + 100000 * 60
    Timers(env)
    FM.R().last = { t = env.clock - 300, fp = {}, gear = {}, source = "fm" }
    env.money = 40262 -- 4g 02s 62c
    env.GetMoney = function() return env.money end
    env.combat = false
    env.InCombatLockdown = function() return env.combat end
    FM.ahOpen = true
    env.refreshed = 0
    FM.RefreshTable = function() env.refreshed = env.refreshed + 1 end
    local ah = { sent = {}, results = {}, bids = {} }
    -- the search queue (scan/SearchQueue.lua); what its answer leaves for FM.LiveAnswer (core/Store.lua): Answer below
    FM.live, FM.livePartial, FM.liveVariant = {}, {}, {}
    FM.ListingBonus = function(e) return e.bonus end -- (scan/Search.lua)
    FM.SearchKind = function() return "i", true end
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
    env.C_AuctionHouse = {
        SendSearchQuery = function() end,
        PlaceBid = function(id, amount)
            ah.bids[#ah.bids + 1] = { id, amount }
            if ah.block then env.FireEvent("ADDON_ACTION_BLOCKED", "ForeverFreeMarket", "C_AuctionHouse.PlaceBid()") end
        end,
    }
    env.FireEvent("PLAYER_LOGIN") -- (scan/ItemList.lua listens to the searches from here)
    return FM, env, ah
end

-- A listing of the greaves as an answer's price info has it: its variant (bonus IDs, nil: not told), buyout, yours or not
local function Auction(id, bonus, buyout, own)
    return { auctionID = id, bonus = bonus, unit = buyout, qty = 1, own = own or nil }
end

-- The Upgrades row of the greaves "of Power" (bonus 12733), 90s when scanned
local function Row(FM)
    return { id = "7542:12733", key = "7542", itemID = 7542, bonus = "12733", name = "Champion's Greaves of Power", quality = 2,
        price = 9000, link = "|cff1eff00|H" .. FM.GearLink("7542", ":1:12733", 44) .. "|h[Champion's Greaves of Power]|h|r" }
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The request ends: how (nil: "answered"), its listings ah.results, part: the cheapest ones of a longer answer; variant: it
-- told of the variant asked for alone, the other rows are from before
local function Answer(FM, env, ah, how, part, variant)
    local last = ah.sent[#ah.sent]
    ah.waits, ah.ended = nil, { how = how or "answered", t = env.clock }
    if how ~= "silent" and how ~= "refused" then
        local entry = { t = env.clock, kind = "i", list = ah.results, partial = part, bonus = {} }
        for _, e in ipairs(ah.results) do
            if e.bonus then
                entry.bonus[e.bonus] = entry.bonus[e.bonus] or {}
                table.insert(entry.bonus[e.bonus], { e.unit, 1 })
            end
        end
        FM.live[last.key], FM.livePartial[last.key] = not part and entry or nil, part and entry or nil
    end
    if how ~= "silent" and how ~= "refused" then
        -- (the client's list is the row's again)
        env.C_AuctionHouse.SendSearchQuery({ itemID = 7542 })
        env.FireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 7542 })
        FM.PurchaseSearched(last.key, variant and last.bonus or nil, last.at) -- (as ui/buy/Frames.lua does)
    end
    FM.UpgradeCheckEnded(last.key, last.bonus)
end

H.test("upgrade buy: one request of the queue, the cheapest auction of the row's variant with a buyout, not yours", function()
    local FM, env, ah = Load()
    local row = Row(FM)
    ah.results = {
        Auction(5, "12733", 100, true), -- yours
        Auction(2, "12724", 5000),      -- another variant, cheaper
        Auction(3, "12733", 8800),
        Auction(1, "12733", 9500),
    }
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
    local FM, env, ah = Load()
    local row = Row(FM)
    ah.results = { Auction(2, "12724", 5000) }
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah, nil, true)
    H.eq(FM.UpgradeBuyState().state, "unknown", "the rest of the list may have it")
    H.eq(FM.UpgradeGone(row), false, "not marked gone")
    H.eq(env.ForeverMarketUpgradeBuy.search:IsShown(), true, "the Buy tab offered (FRV-777)")
    -- a part whose only listing has an unreadable link, and one that lists the variant
    ah.results = { Auction(4, nil, 100) }
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah, nil, true)
    H.same({ FM.UpgradeBuyState().state, FM.UpgradeGone(row) }, { "unknown", false }, "an unreadable link in a part: unclear")
    ah.results = { Auction(2, "12724", 5000), Auction(3, "12733", 8800) }
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah, nil, true)
    H.same(FM.UpgradeBuyState().found, { auctionID = 3, buyout = 8800, listed = 1 }, "a part that lists the variant: found")
    -- the variant's own answer counts before a part of the item's that came with it
    ah.results = { Auction(2, "12724", 5000) }
    FM.liveVariant["7542"] = { t = env.clock, only = true, bonusAt = { ["12733"] = env.clock }, bonus = { ["12733"] = { { 8700, 1 } } },
        list = { Auction(6, "12733", 8700) } }
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah, nil, true)
    H.same(FM.UpgradeBuyState().found, { auctionID = 6, buyout = 8700, listed = 1 }, "the variant's own answer: found")
    FM.liveVariant = {}
    -- a part from before the lookup says nothing
    env.clock = env.clock + 60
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
    ah.results = { Auction(1, "12733", 9500), Auction(2, "12724", 5000) }
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    local state = FM.UpgradeBuyState()
    H.eq(state.state, "unknown", "not known which of them it is")
    H.eq(Plain(state.line1), "This listing cannot be told apart from the item's other suffixes: look for it on the Buying tab.", "says so")
    H.eq(state.buy, false, "Buy off")
    H.eq(env.ForeverMarketUpgradeBuy.search:IsShown(), true, "the plain search offered")
    H.eq(FM.UpgradeGone(row), false, "the row is not marked gone")
    -- an item without suffixes: its row's "" matches the listings, found as usual
    ah.results = { Auction(3, "", 4000) }
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    H.same(FM.UpgradeBuyState().found, { auctionID = 3, buyout = 4000, listed = 1 }, "no bonus IDs on either side: found")
    -- a result whose link the client cannot read yet is never bought, and leaves the row's listing unclear
    local unreadable = Auction(4, nil, 100)
    ah.results = { unreadable }
    local power = Row(FM)
    FM.UpgradeBuyOpen(power)
    Answer(FM, env, ah)
    H.eq(FM.UpgradeBuyState().state, "unknown", "an unreadable link: unclear, not found and not gone")
    H.eq(FM.UpgradeGone(power), false, "not marked gone")
    ah.results = { unreadable, Auction(5, "12733", 9000) }
    FM.UpgradeBuyOpen(power)
    Answer(FM, env, ah)
    H.same(FM.UpgradeBuyState().found, { auctionID = 5, buyout = 9000, listed = 1 }, "the readable listing of the row's suffix, not the cheaper unreadable one")
end)

H.test("upgrade buy: dearer than at the scan shows both prices; above your gold red, your gold, Buy off", function()
    local FM, env, ah = Load()
    local row = Row(FM)
    ah.results = { Auction(1, "12733", 9500) }
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    local state = FM.UpgradeBuyState()
    H.eq(state.line1:find("|cFFFF9933", 1, true) ~= nil, true, "the price now in orange")
    H.eq(Plain(state.line2), "was 90s 00c when scanned", "the scanned price")
    H.eq(state.buy, true, "Buy on")
    env.money = 5000
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    state = FM.UpgradeBuyState()
    H.eq(state.line1:find("|cFFFF5555", 1, true) ~= nil, true, "red above your gold")
    H.eq(Plain(state.line2), "was 90s 00c when scanned. You have 50s 00c", "your gold")
    H.eq(state.buy, false, "Buy off")
    H.eq(FM.UpgradeBuyClick(), false, "a click buys nothing")
    H.eq(#ah.bids, 0, "no PlaceBid")
end)

H.test("upgrade buy: Buy calls PlaceBid once with the auction's ID and buyout, then the purchase's answer", function()
    local FM, env, ah = Load()
    local row = Row(FM)
    ah.results = { Auction(3, "12733", 8800) }
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    H.eq(FM.UpgradeBuyClick(), true, "the call went out")
    H.same(ah.bids, { { 3, 8800 } }, "PlaceBid(auctionID, buyout)")
    H.eq(FM.UpgradeBuyState().state, "buying", "waiting for the answer")
    H.eq(FM.UpgradeBuyState().buy, false, "Buy off")
    H.eq(FM.UpgradeBuyClick(), false, "a second click before the answer")
    H.eq(#ah.bids, 1, "does nothing")
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 99)
    H.eq(FM.UpgradeBuyState().state, "buying", "another auction's purchase: not this one")
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 3)
    H.eq(Plain(FM.UpgradeBuyState().line1), "Bought. It arrives by mail.", "bought")
    H.eq(FM.UpgradeGone(row), true, "the row marked gone")
    H.eq(FM.UpgradeBuyState().buy, false, "Buy stays off")
end)

H.test("upgrade buy: an error or no answer looks the row up again by itself; what the list then shows decides (FRV-1034)", function()
    local FM, env, ah = Load()
    local row = Row(FM)
    local function Pass(seconds)
        for _ = 1, seconds * 10 do
            env.clock = env.clock + 0.1
            env.Run()
        end
    end
    local function State()
        local state = FM.UpgradeBuyState()
        return { state.state, state.buy, state.found and state.found.auctionID }
    end
    FM.UpgradeBuyOpen(row)
    ah.results = { Auction(5, "12733", 8700), Auction(3, "12733", 8800) }
    Answer(FM, env, ah)
    FM.UpgradeBuyClick()
    H.eq(ah.bids[1][1], 5, "the cheapest")
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 4)
    local state = FM.UpgradeBuyState()
    H.same({ state.state, state.buy, Plain(state.line1), Plain(state.line2) }, { "unsure", false,
        "The last click has no clear answer yet: the listing is looked up again first.", "The Auction House did not find this listing." }, "not found")
    H.same({ FM.UpgradeBuyClick(), #ah.bids, #ah.sent }, { false, 1, 1 }, "nothing is bought meanwhile")
    Pass(1.2)
    H.same({ #ah.sent, FM.UpgradeBuyState().state }, { 2, "searching" }, "looked up again by itself")
    Answer(FM, env, ah)
    state = FM.UpgradeBuyState()
    H.same(State(), { "found", true, 5 }, "still listed: Buy is on for it again")
    H.eq(Plain(state.line2):find("The last click did not buy it, and it is still listed: Buy tries it again", 1, true) ~= nil, true, Plain(state.line2))
    -- the second time: the AH lists what it does not find
    FM.UpgradeBuyClick()
    env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 4)
    Pass(1.2)
    Answer(FM, env, ah)
    H.same(State(), { "found", true, 3 }, "not found twice: the next one")
    H.eq(Plain(FM.UpgradeBuyState().line2):find("lists the last one but does not find it", 1, true) ~= nil, true, "it says why")
    -- no answer in 10 s, still listed
    FM.UpgradeBuyClick()
    H.eq(ah.bids[3][1], 3, "the next one")
    Pass(10.1)
    H.same({ FM.UpgradeBuyState().buy, #ah.sent }, { false, 4 }, "no answer: looked up again")
    Answer(FM, env, ah)
    H.same(State(), { "found", true, 3 }, "still listed: again")
    -- no answer, and it is not listed any more: bought by someone else, or by you
    FM.UpgradeBuyClick()
    Pass(10.1)
    ah.results = { Auction(7, "12733", 8900) }
    Answer(FM, env, ah)
    state = FM.UpgradeBuyState()
    H.same(State(), { "found", true, 7 }, "gone from the list: the next one")
    H.eq(Plain(state.line2):find("that listing is gone", 1, true) ~= nil, true, Plain(state.line2))
    -- no answer, then its own late one
    FM.UpgradeBuyClick()
    Pass(10.1)
    env.FireEvent("AUCTION_HOUSE_PURCHASE_COMPLETED", 7)
    H.same({ FM.UpgradeBuyState().state, FM.UpgradeGone(row), ah.waits }, { "bought", true, nil }, "its late answer: bought, the lookup dropped")
    Answer(FM, env, ah)
    H.eq(FM.UpgradeBuyState().state, "bought", "the lookup that was on its way changes nothing")
end)

H.test("upgrade buy: no clear answer and a cheaper one listed meanwhile: the same listing first, for a minute from its click (FRV-1178)", function()
    local FM, env, ah = Load()
    FM.UpgradeBuyOpen(Row(FM))
    ah.results = { Auction(5, "12733", 8700) }
    Answer(FM, env, ah)
    FM.UpgradeBuyClick()
    for _ = 1, 101 do
        env.clock = env.clock + 0.1
        env.Run()
    end
    ah.results = { Auction(6, "12733", 8600), Auction(5, "12733", 8700) }
    Answer(FM, env, ah)
    local state = FM.UpgradeBuyState()
    H.same({ state.state, state.found.auctionID }, { "found", 5 }, "the one its late answer can still buy")
    env.clock = env.clock + 60
    FM.UpgradeBuyOpen(Row(FM))
    Answer(FM, env, ah)
    H.eq(FM.UpgradeBuyState().found.auctionID, 6, "later the cheapest")
end)

H.test("upgrade buy: an unclear click on another variant of the item: that variant is asked for first, then the row's (FRV-1034)", function()
    local POWER, OTHER = "12733", "12724"
    for _, case in ipairs({ "opened after it", "open meanwhile", "from the Buying tab" }) do
        local FM, env, ah = Load()
        local row, other = Row(FM), Row(FM)
        other.id, other.bonus, other.name = "7542:" .. OTHER, OTHER, "Champion's Greaves of the Bear"
        local function Pass(seconds)
            for _ = 1, seconds * 10 do
                env.clock = env.clock + 0.1
                env.Run()
                local window = env.ForeverMarketUpgradeBuy
                if window and window:IsShown() then window.scripts.OnUpdate(window, 0.1) end
            end
        end
        local function Asked() return ah.sent[#ah.sent].bonus end
        ah.results = { Auction(3, POWER, 8800), Auction(6, OTHER, 8900) }
        if case == "from the Buying tab" then
            FM.PurchaseAuction({ key = "7542", auctionID = 3, buyout = 8800, listed = 1, variant = POWER, owner = "buy", on = function() end })
        else
            FM.UpgradeBuyOpen(row)
            Answer(FM, env, ah, nil, nil, true)
            FM.UpgradeBuyClick()
        end
        if case ~= "opened after it" then
            FM.UpgradeBuyOpen(other)
            Answer(FM, env, ah, nil, nil, true)
            H.same({ FM.UpgradeBuyState().state, FM.UpgradeBuyState().buy }, { "found", false }, case .. ": another purchase is on its way")
        end
        env.FireEvent("AUCTION_HOUSE_SHOW_ERROR", 1)
        if case == "opened after it" then
            Pass(1)
            FM.UpgradeBuyOpen(other)
        else
            Pass(0.6)
            H.eq(FM.UpgradeBuyState().state, "unsure", case .. ": the window says why Buy is off")
            Pass(1)
        end
        H.eq(Asked(), POWER, case .. ": the variant of the click goes first")
        -- no answer to that: once more
        Answer(FM, env, ah, "silent")
        H.eq(FM.UpgradeBuyState().state, "unsure", case .. ": still not clear")
        local sent = #ah.sent
        Pass(10.2)
        H.same({ #ah.sent, Asked() }, { sent + 1, POWER }, case .. ": asked again")
        Answer(FM, env, ah, nil, nil, true)
        H.eq(FM.PurchaseUndecided("7542"), nil, case .. ": its own answer tells")
        Pass(0.1)
        H.same({ #ah.sent, Asked(), FM.UpgradeBuyState().buy }, { sent + 2, OTHER, false }, case .. ": then the row's own listing")
        Answer(FM, env, ah, nil, nil, true)
        local state = FM.UpgradeBuyState()
        H.same({ state.state, state.buy, state.found.auctionID }, { "found", true, 6 }, case .. ": Buy is on")
        FM.UpgradeBuyClick()
        H.same(ah.bids[#ah.bids], { 6, 8900 }, case .. ": the row's own variant is bought")
    end
end)

H.test("upgrade buy: a click the client did not take is looked up again, after two the AH's own window; one it dropped: Buy on at once (FRV-1034, FRV-1123)", function()
    local FM, env, ah = Load()
    local row = Row(FM)
    FM.AHTrafficMark = function() return { events = 1 } end
    FM.AHTrafficRequests = function() return "buy:1" end
    ah.results = { Auction(3, "12733", 8800) }
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    local state
    local function NotTaken()
        FM.UpgradeBuyClick()
        env.clock = env.clock + 0.1
        env.Run()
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
    FM.UpgradeBuyClick()
    env.FireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
    state = FM.UpgradeBuyState()
    H.same({ state.state, state.buy, (Plain(state.line2):match("^[^,]+, click again")) }, { "found", true, "The AH dropped it, click again" }, "dropped")
    H.eq(#ah.bids, 3, "one call per click")
end)

H.test("upgrade buy: another item searched since: looked up again before Buy is on, a minute after the last click by \"Check\" (FRV-1123)", function()
    local FM, env, ah = Load()
    local row = Row(FM)
    ah.results = { Auction(3, "12733", 8800) }
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    local window = env.ForeverMarketUpgradeBuy
    local function Pass(seconds)
        for _ = 1, seconds * 10 do
            env.clock = env.clock + 0.1
            env.Run()
            window.scripts.OnUpdate(window, 0.1)
        end
    end
    H.same({ FM.UpgradeBuyState().buy, FM.ListHeldBy() }, { true, "upgrade" }, "(found, the list is kept)")
    env.C_AuctionHouse.SendSearchQuery({ itemID = 99 })
    H.eq(FM.UpgradeBuyClick(), false, "a click right after it buys nothing")
    H.eq(#ah.bids, 0, "no call the client would not take")
    Pass(3)
    H.same({ #ah.sent, FM.UpgradeBuyState().state }, { 2, "searching" }, "looked up again, once")
    Answer(FM, env, ah)
    H.eq(FM.UpgradeBuyState().buy, true, "Buy is on")
    Pass(60)
    H.eq(FM.ListHeldBy(), nil, "a minute later the other searches go on")
    env.C_AuctionHouse.SendSearchQuery({ itemID = 99 })
    Pass(5)
    H.same({ #ah.sent, window.buy:GetText(), FM.UpgradeBuyState().buy }, { 2, "Check", false }, "nothing by itself")
    FM.UpgradeBuyClick()
    H.same({ #ah.sent, #ah.bids }, { 3, 0 }, "the click looks it up")
    Answer(FM, env, ah)
    H.same({ window.buy:GetText(), FM.UpgradeBuyClick(), #ah.bids }, { "Buy", true, 1 }, "then Buy buys")
end)

H.test("upgrade buy: a blocked PlaceBid turns Buy off for the session and offers the Buy tab", function()
    local FM, env, ah = Load()
    local row = Row(FM)
    ah.results = { Auction(3, "12733", 8800) }
    ah.block = true
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    H.eq(FM.UpgradeBuyClick(), false, "blocked during the call")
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
    ah.block = false
    FM.UpgradeBuyOpen(row)
    H.eq(FM.UpgradeBuyState().state, "blocked", "until /reload")
    H.eq(#ah.sent, 1, "no more searches")
    H.eq(FM.UpgradeBuyClick(), false, "and no purchase")
    H.eq(#ah.bids, 1, "the one blocked call only")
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
    local FM, env, ah = Load()
    local row = Row(FM)
    env.combat = true
    FM.UpgradeBuyOpen(row)
    H.eq(#ah.sent, 0, "in combat: no search")
    H.eq(FM.UpgradeBuyState().state, "combat", "says so")
    env.combat = false
    FM.UpgradeBuyOpen(row)
    H.eq(#ah.sent, 1, "free: the search")
    Answer(FM, env, ah, "silent")
    H.eq(Plain(FM.UpgradeBuyState().line1), "No answer from the Auction House: try again in a moment.", "no answer")
    H.eq(FM.UpgradeGone(row), false, "not called gone")
    FM.UpgradeBuyOpen(row)
    env.ForeverMarketUpgradeBuy:Hide()
    H.eq(ah.waits, nil, "closed: the request is dropped")
    ah.results = { Auction(3, "12733", 8800) }
    Answer(FM, env, ah)
    H.eq(FM.UpgradeBuyState().found, nil, "a late answer is not read")
    -- found, then a fight: Buy off until it ends
    ah.results = { Auction(3, "12733", 8800) }
    FM.UpgradeBuyOpen(row)
    Answer(FM, env, ah)
    env.combat = true
    env.FireEvent("PLAYER_REGEN_DISABLED")
    H.eq(FM.UpgradeBuyState().buy, false, "in combat: Buy off")
    H.eq(FM.UpgradeBuyClick(), false, "and no purchase")
    env.combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(FM.UpgradeBuyState().buy, true, "after the fight: Buy on")
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    H.eq(FM.UpgradeBuyState().shown, false, "closing the AH closes the window")
    FM.ahOpen = false
    H.eq(FM.UpgradeBuyClick(), false, "no purchase away from the AH")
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

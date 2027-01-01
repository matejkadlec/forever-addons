-- ForeverFreeMarket's Selling beside the AH's own Sell page: the listings panel (FRV-734, ui/sell/ on ui/Listings.lua) and a
-- bag item given to Blizzard's page (FRV-733). The whole AddOn at the test Auction House (tests/lib/test_ah.lua), with money
-- boxes that tell of a change after the write, as Blizzard's do (MoneyInputFrame_OnTextChanged).
-- Rules:
--   * the panel lists the selected row's listings, cheapest first, your own marked; a stackable good's levels, an item's
--     auctions, of a variant's row that variant alone; before a check the snapshot's, dimmed
--   * a click on another's sets the price 1c under it (an item sold per auction: at least 1s), on yours its own price, as
--     if typed; nothing while a post waits for its Confirm or its answer
--   * the line under the list counts the units of others strictly cheaper than the bar's price and follows every price
--   * a price nobody typed comes from the row's check and stays (FRV-933); what the bar writes into its own boxes is no typed
--     price
--   * Refresh checks it again, also a fresh one: Post is off until the answer
--   * SetPostItem selects the item's row, without a search of its own while Blizzard's page is answered; without an answer
--     in 3 s the tab checks it, only while it shows; an item without a row, the marketplace off: nothing
--   * Selling comes to the front in place of Blizzard's page, whatever page showed until that click (FRV-808, FRV-1231), also
--     when its search hid the item. Blizzard's page stays for an item without a row, with Selling off, and for an item
--     dropped on its slot, told by the mouse button, else by the item on the cursor
--   * FRV-1232: a price the AddOn filled in, or a click on a listing set, that is under what the units cost you is not posted
--     by a click or the action key: the button reads "Check price". A typed price brings Post back. A right-click asks in a
--     window of its own; its Confirm posts exactly what it shows, and it closes, nothing posted, when any of that changes.
--   * FRV-1326: Confirm calls before anything is hidden, shown or switched. A call the game blocks posts nothing and hands the
--     yes to the bar: "Post at <price>" posts exactly that by one click; any change of it asks again, and it is for one post
--     Without a known cost: a price under half of the usual one. The setting off: as before
-- How it looks and whether the client's hook taints nothing is the in-game test's job.

local H = require("harness")
local UI = require("ui_stubs")
local AHW = require("ah_window")
local AH = require("test_ah")
local F = require("fixtures")

local SWORD, CLOTH, BAG, LEATHER = 2488, 2589, 4499, 2318

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- The sword with its two "of the ..." variants, for options.items, and the links the client gives them
local GORILLA, BOAR = 60, 61
local ITEMS = { [SWORD] = { name = "Gladius", stack = 1, vendor = 300, class = 2, gear = true, level = 22, variants = {
    [GORILLA] = { name = "Gladius of the Gorilla", bonus = 6660 }, [BOAR] = { name = "Gladius of the Boar", bonus = 6661 } } } }

-- The whole AddOn at the test AH, with 20 cloth, a bag, a sword of each variant and 5 soulbound leather (slots 1 to 5).
-- w.ah = the test AH's world; w.List puts listings there; w.Silent(true): no search is answered, the throttle stays free
local function World(options)
    -- (no Undercut scan of your own auctions when the AH opens: that is Cancelling's)
    local o = { seed = 734, frame = 0.1, money = 10000000, strict = true, items = ITEMS, settings = { undercutOnOpen = false } }
    for k, v in pairs(options or {}) do o[k] = v end
    local ah = AH.New(o)
    local FM, env = ah.FM, ah.env
    local w = { FM = FM, env = env, ah = ah, pages = {} }
    ah.Give(CLOTH, 20)
    ah.Give(BAG, 1)
    ah.Give(SWORD, 1, { variant = GORILLA })
    ah.Give(SWORD, 1, { variant = BOAR })
    ah.Give(LEATHER, 5, { bound = true })
    -- the money boxes tell of a change after the write, never during it
    local SetCopper = env.MoneyInputFrame_SetCopper
    env.MoneyInputFrame_SetOnValueChangedFunc = function(m, fn) m.changed = fn end
    env.MoneyInputFrame_SetCopper = function(m, copper)
        SetCopper(m, copper)
        if m.changed then env.C_Timer.After(0, m.changed) end
    end
    local r = FM.R()
    r.last = { t = env.clock - 120, fp = {}, source = "fm" }

    -- All there is of an item: { unit, qty, own, variant = } rows
    function w.List(id, rows)
        for _, a in ipairs(ah.server.Truth(id)) do
            if a.owner == "me" then ah.MyExpires(a.id) end
        end
        local others = {}
        for _, l in ipairs(rows) do
            if l[3] then
                ah.MyAuction(id, l[1], l[2], 8, { variant = l.variant })
            else
                others[#others + 1] = l
            end
        end
        ah.List(id, others)
    end
    function w.Silent(on) ah.o.silent.search = on and 1 or nil end
    -- the searches that were asked for: "page 2589" by Blizzard's own page, "tab 2589" by the AddOn
    function w.Sent()
        local out = {}
        for _, call in ipairs(ah.calls) do
            if call.name == "SendSearchQuery" or call.name == "SendSellSearchQuery" then
                out[#out + 1] = (w.pages[call] and "page " or "tab ") .. call.args[1].itemID
            end
        end
        return out
    end
    -- the posts that were asked for
    function w.Posted()
        local out = {}
        for _, call in ipairs(ah.calls) do
            if call.name == "PostCommodity" or call.name == "PostItem" then
                out[#out + 1] = { id = call.args[1], units = call.args[3], price = call.args[4], bid = call.post.bid }
            end
        end
        return out
    end
    -- Blizzard's window: its page takes the item and searches it, a commodity by its key, anything else by the bare one
    function w.OpenAH()
        local window = AHW.Frame(env)
        w.given = 0
        window.Give = function(loc)
            w.given = w.given + 1
            if not loc:IsValid() or w.pageSleeps then return end
            local id, api = env.C_Item.GetItemID(loc), env.C_AuctionHouse
            local calls = #ah.calls
            api[api.GetItemCommodityStatus(loc) == 2 and "SendSearchQuery" or "SendSellSearchQuery"](api.MakeItemKey(id))
            w.pages[ah.calls[calls + 1]] = true
        end
        ah.Fire("ADDON_LOADED", "Blizzard_AuctionHouseUI")
        ah.Open()
        ah.Settle()
    end
    function w.Wait(seconds)
        ah.Run(seconds)
        FM.RefreshTable()
        FM.SellUpdateBar()
        ah.Run(0)
        if ah.outside[1] then error("a restricted call outside a click: " .. ah.outside[1].name, 0) end
    end
    -- a right-click on the bag's slot
    env.GetMouseButtonClicked = function() return w.mouse end
    env.C_Cursor = env.C_Cursor or {}
    env.C_Cursor.GetCursorItem = function() return w.cursor end
    function w.Give(slot, mouse)
        local loc = env.ItemLocation:CreateFromBagAndSlot(0, slot)
        w.mouse = mouse or "RightButton"
        env.AuctionHouseFrame:SetPostItem(loc)
        w.mouse = ""
        ah.Run(0)
    end
    -- the item dragged onto the slot of Blizzard's Sell page: the cursor holds it until the page has taken it. told: the
    -- client names the mouse button
    function w.Drop(slot, told)
        w.cursor = env.ItemLocation:CreateFromBagAndSlot(0, slot)
        w.Give(slot, told and "LeftButton" or "")
        w.cursor = nil
    end
    function w.SlotOf(id)
        for slot, s in ipairs(ah.bags) do
            if s.id == id then return slot end
        end
        return nil
    end
    function w.Panel() return FM.AHPageView("sell").frame.sellPanel end
    function w.Lines()
        local out = {}
        for i, frame in ipairs(w.Panel().box.rows or {}) do
            local l = frame.line
            out[i] = l.state .. (l.unit or l.n) .. (l.qty and l.qty ~= 1 and ("x" .. l.qty) or "") .. (l.best and "*" or "")
        end
        return table.concat(out, " ")
    end
    function w.Click(i)
        local row = w.Panel().box.rows[i]
        UI.Fire(row, "OnClick", "LeftButton")
        ah.Run(0)
    end
    function w.Refresh()
        ah.Click(w.Panel().refresh, "Refresh")
        ah.Run(0)
    end
    function w.Foot() return Plain(w.Panel().foot:GetText()) end
    function w.Info() return Plain(w.Panel().info:GetText()) end
    function w.Box() return FM.MoneyInput.Read(FM.sellState.bar.price) end
    function w.Typed(copper) -- the player types a price
        local m = FM.sellState.bar.price
        m.copper:SetFocus()
        SetCopper(m, copper)
        m.changed()
    end
    function w.Units() return tonumber(FM.sellState.bar.units:GetText()) or 0 end
    function w.TypedUnits(n) -- the player types how many, the cursor stays
        local box = FM.sellState.bar.units
        box:SetFocus()
        box:SetText(tostring(n))
        UI.Fire(box, "OnTextChanged", true)
        ah.Run(0)
    end
    function w.Leave()
        env.MoneyInputFrame_ClearFocus(FM.sellState.bar.price)
        FM.SellUpdateBar()
        ah.Run(0)
    end
    function w.Button()
        local post = FM.sellState.bar.post
        return Plain(post:GetText()) .. (post.enabled and "" or " (off)")
    end
    -- After a click on Confirm: until the button takes a click. It is grey for half a second, and again while the once a second
    -- new search of an item you posted (FM.SellAskTouched) keeps the AH busy, whenever that falls
    function w.Ready()
        ah.Run(0.1)
        ah.Until(function() return FM.sellState.bar.post.enabled end, 3)
    end
    function w.Post()
        ah.Click(FM.sellState.bar.post, "Post")
        ah.Run(0)
    end
    function w.Selected() return FM.sellState.selected end
    function w.Open()
        FM.OpenTable("sell") -- (its tab in the Auction House window)
        w.Wait(0)
    end
    -- a click on Blizzard's own Buy tab
    function w.LeaveOurs()
        AHW.Leave(env)
        w.Wait(0.1)
    end
    function w.Page() return FM.AHPageShown() or env.AuctionHouseFrame.displayMode[1] end
    -- a click on a row, until its answer is read and the next message may go
    function w.Select(id)
        FM.SellSelect(id)
        w.Wait(2.5)
    end
    function w.Snapshot(key, levels)
        local fps = {}
        for _, l in ipairs(levels) do
            fps[#fps + 1] = F.Fingerprint({ owner = l[3] and "@" or "?", count = l[2], buyout = l[1] * l[2], band = 3 })
        end
        r.last = { t = r.last.t, fp = r.last.fp, source = "fm" }
        r.last.fp[tostring(key)] = table.concat(fps, ",")
        FM.sellState.viewOf = nil
    end
    return w
end

local C, B = tostring(CLOTH), tostring(BAG)

---------------------------------------------------------------- the panel (FRV-734)

H.test("sell listings: a stackable good's levels, yours marked; a click sets 1c under another's, yours its own price", function()
    local w = World()
    w.OpenAH()
    w.Open()
    H.eq(Plain(w.Panel().empty:GetText()):sub(1, 12), "Select a row", "nothing selected")
    w.List(CLOTH, { { 100, 30 }, { 110, 4 }, { 120, 10, true }, { 150, 200 }, { 160, 5, true } })
    w.Select(C)
    H.eq(w.Lines(), "level100x30 level110x4 own120x10* level150x200 own160x5", "cheapest first, your cheapest stands out")
    H.eq(w.Info(), "Checked 0m ago  ·  249 listed, 15 yours", "where they are from")
    H.same({ w.FM.sellState.form.price, w.Box(), w.Foot() }, { 99, 99, "Yours would be the cheapest" }, "List at as it comes")
    w.Click(4)
    H.same({ w.FM.sellState.form.price, w.Box(), w.Foot() }, { 149, 149, "34 units of others are cheaper than your price" }, "1c under the 150s")
    w.Click(3)
    H.same({ w.FM.sellState.form.price, w.Foot() }, { 120, "34 units of others are cheaper than your price" }, "yours: the same price")
    w.Typed(105)
    H.eq(w.Foot(), "30 units of others are cheaper than your price", "a typed price")
    w.Typed(110)
    H.eq(w.Foot(), "30 units of others are cheaper than your price", "at another's price: that one is not cheaper")
    w.Click(2)
    H.same({ w.FM.sellState.form.price, w.Box(), w.FM.sellState.bar.price.copper:HasFocus() }, { 109, 109, false },
        "a click while a box has the cursor: the box shows the new price")
    w.Click(1)
    H.same({ w.FM.sellState.form.price, w.Foot() }, { 99, "Yours would be the cheapest" }, "under the cheapest")
    w.Post()
    H.same(w.Posted(), { { id = CLOTH, units = 20, price = 99 } }, "posted as shown")
end)

H.test("sell listings: an item's auctions, at least 1s; the tooltips say what the click does", function()
    local w = World()
    w.OpenAH()
    w.Open()
    w.List(BAG, { { 100, 1 }, { 5000, 1 }, { 6000, 1, true } })
    w.Select(B)
    H.eq(w.Lines(), "buy100 buy5000 own6000*", "each auction")
    H.same({ w.Panel().heads[1]:GetText(), w.Panel().heads[2]:GetText(), w.Panel().heads[3]:GetText() }, { "Auction", "Buyout", "Time left" },
        "its columns")
    local tips = {}
    for i, row in ipairs(w.Panel().box.rows) do tips[i] = w.FM.SellLineTip(row.line) end
    H.same(tips, { "LMB: list at this price", "LMB: list 1c under this price", "LMB: list at your own price" }, "the tooltips")
    w.Click(1)
    H.same({ w.FM.sellState.form.price, w.Foot() }, { 100, "None cheaper, 1 auction of others at your price" }, "never under 1s")
    w.Click(2)
    H.same({ w.FM.sellState.form.price, w.Foot() }, { 4999, "1 auction of others is cheaper than your price" }, "1c under")
    w.Click(3)
    H.eq(w.FM.sellState.form.price, 6000, "yours")
end)

H.test("sell listings: a variant's row lists that variant, before a check its snapshot price dimmed", function()
    local w = World()
    local gorilla, boar = w.ah.Link(SWORD, GORILLA), w.ah.Link(SWORD, BOAR)
    w.FM.R().items[tostring(SWORD)] = { v = 1 }
    w.FM.GearListings = function()
        return { { bonus = w.FM.LinkBonus(boar), variant = "x", buyout = 4000, n = 2 },
            { bonus = w.FM.LinkBonus(gorilla), variant = "x", buyout = 4800, n = 3 } }
    end
    w.OpenAH()
    w.Open()
    local id, other
    for _, row in ipairs(w.FM.TableRowsOf("sell", nil, w.FM.AHPageView("sell"))) do
        if row.link == gorilla then id = row.id elseif row.link == boar then other = row.id end
    end
    w.Silent(true)
    w.Select(id)
    H.same({ w.Lines(), w.Info() }, { "old4800x0", "Snapshot of 2m ago  ·  not checked live" }, "the snapshot's cheapest of it")
    w.Typed(4900)
    H.eq(w.Foot(), "Others list cheaper than your price", "(it has no count)")
    w.Wait(10)
    w.Silent(false)
    w.FM.sellState.form.priceSet = nil
    w.List(SWORD, { { 5100, 1, variant = BOAR }, { 5200, 1, variant = GORILLA }, { 5300, 1, variant = GORILLA },
        { 5400, 1, true, variant = GORILLA } })
    w.Select(other) -- (the Boar's row first: a check asks for one variant alone)
    w.Select(id)
    H.eq(w.Lines(), "buy5200 buy5300 own5400* others1", "the Boar's auction only counted")
    H.eq(w.Info():match("·  (.*)$"), "3 listed, 1 yours", "its own listings")
    w.Click(2)
    H.same({ w.FM.sellState.form.price, w.Foot() }, { 5299, "1 auction of others is cheaper than your price" }, "among the variant's")
    w.Click(4)
    H.eq(w.FM.sellState.form.price, 5299, "the line of the other variants takes no click")
end)

H.test("sell listings: until a check the snapshot's levels, dimmed; a click sets the price", function()
    local w = World()
    w.Snapshot(CLOTH, { { 100, 30 }, { 130, 10, true }, { 150, 8 } })
    w.OpenAH()
    w.Open()
    w.Silent(true)
    w.Select(C)
    H.same({ w.Lines(), w.Info() }, { "old100x30 own130x10* old150x8", "Snapshot of 2m ago  ·  not checked live" }, "the snapshot's")
    H.same({ w.Panel().box.rows[1].alpha, w.Panel().refresh.enabled }, { 0.5, true }, "dimmed, Refresh checks them")
    w.Click(3)
    H.same({ w.FM.sellState.form.price, w.Foot() }, { 149, "30 units of others are cheaper than your price" }, "1c under")
    H.eq(w.Button(), "Post (off)", "nothing is posted before the check's answer")
    w.Wait(8)
    H.same({ w.Button(), w.FM.sellState.form.price }, { "Post", 149 }, "none comes: the price you clicked can be posted")
end)

H.test("sell listings: the first part of a long list never says more than it knows", function()
    local w = World()
    w.OpenAH()
    w.Open()
    w.ah.o.batch.commodity = 2
    w.List(CLOTH, { { 100, 30 }, { 110, 4 }, { 600, 50 } })
    w.Select(C)
    H.eq(w.Info():match("·  (.*)$"), "34+ listed", "more are listed")
    H.eq(w.Foot(), "Yours would be the cheapest", "that much is known")
    w.Typed(110)
    H.eq(w.Foot(), "30 units of others are cheaper than your price", "up to its last price it is the whole list")
    w.Typed(500)
    H.eq(w.Foot(), "At least 34 units of others are cheaper than your price", "past it")
    local row = { kind = "c", p = {} }
    H.eq(w.FM.SellStanding(row, {}, { at = 1, p = { partial = true } }, 500), "The AH sent only the cheapest part of its list", "nothing read")
    H.eq(w.FM.SellStanding(row, {}, {}, 500), "", "never seen")
    H.eq(w.FM.SellStanding(row, { { state = "own", unit = 90, qty = 5 } }, { at = 1, p = {} }, 100), "Only your own auctions are cheaper", "yours")
    H.eq(w.FM.SellStanding(row, { { state = "old", unit = 90, qty = 0 } }, { seen = { 90 } }, 100), "Others list cheaper than your price",
        "a variant's snapshot prices have no count")
    H.eq(w.FM.SellStanding(row, {}, { seen = {} }, 500), "", "a variant never seen")
end)

H.test("sell listings: no click while a post waits for Confirm", function()
    local w = World()
    w.OpenAH()
    w.Open()
    w.List(CLOTH, { { 100, 30 }, { 150, 200 } })
    w.Select(C)
    w.ah.postNeedsConfirm = true
    w.Post()
    H.eq(w.Button(), "Confirm (off)", "not for the same double click (FRV-1041)")
    w.Wait(0.6)
    H.eq(w.Button(), "Confirm", "it waits")
    w.Click(2)
    H.eq(Plain(w.FM.sellState.bar.line:GetText()), "The price stays while the post waits for Confirm. Another row drops that post.", "and the bar says why")
    H.eq(w.FM.sellState.form.price, 99, "the price it was posted at")
    w.Post()
    H.same({ w.Button() ~= "Confirm", w.Selected() ~= C }, { true, true }, "sent: the next row's turn")
end)

H.test("sell listings: Refresh checks a fresh price again, Post waits for its answer; a typed price stays", function()
    local w = World()
    w.OpenAH()
    w.Open()
    w.List(CLOTH, { { 100, 30 } })
    w.Select(C)
    H.same({ #w.Sent(), w.Button(), w.FM.sellState.form.priceSet }, { 1, "Post", nil }, "checked; the bar's own write is no typed price")
    w.List(CLOTH, { { 80, 30 } })
    w.Refresh()
    H.eq(w.Button(), "Post (off)", "asked again: Post waits")
    w.Post()
    w.Wait(1.5)
    H.same({ #w.Sent(), #w.Posted(), w.Box(), w.Button() }, { 2, 0, 79, "Post" }, "a new search, then Post at the new price")
    w.Typed(90)
    w.Leave()
    w.List(CLOTH, { { 70, 30 } })
    w.Refresh()
    w.Wait(2)
    H.same({ w.FM.sellState.form.price, w.Box(), w.Button() }, { 90, 90, "Post" }, "a typed price stays")
end)

H.test("sell listings: Refresh of a long list keeps its price until the new answer comes", function()
    local w = World()
    w.Snapshot(CLOTH, { { 300, 5 } })
    w.OpenAH()
    w.Open()
    w.ah.o.batch.commodity = 1
    w.List(CLOTH, { { 100, 30 }, { 200, 50 } })
    w.Select(C)
    w.Wait(10)
    H.same({ w.Button(), w.Box() }, { "Post", 99 }, "priced from its first batch")
    w.Silent(true)
    w.Refresh()
    w.Wait(0.2)
    H.same({ #w.Sent(), w.Button(), w.Box(), w.Lines() }, { 2, "Post (off)", 99, "level100x30" }, "not back to the snapshot")
    w.Wait(20)
    w.Silent(false)
    w.List(CLOTH, { { 90, 30 }, { 200, 50 } })
    w.Refresh()
    w.Wait(3)
    H.same({ w.Button(), w.Box() }, { "Post", 89 }, "the new first batch")
end)

H.test("sell listings: the Units box shows what Post takes, also with the cursor in it", function()
    local w = World()
    w.OpenAH()
    w.Open()
    w.List(CLOTH, { { 100, 30 } })
    w.List(BAG, { { 4000, 1 } })
    w.Select(C)
    w.TypedUnits(5)
    H.same({ w.Units(), w.FM.sellState.form.units }, { 5, 5 }, "typed")
    w.Give(2)
    w.Wait(5)
    H.same({ w.Selected(), w.Units(), w.FM.sellState.form.units }, { B, 1, 1 }, "a bag click on another item")
    w.FM.SellSelect(C)
    w.Wait(1)
    H.same({ w.Units(), w.FM.sellState.form.units }, { 20, 20 }, "a click on another row")
    w.TypedUnits(45)
    H.same({ w.Units(), w.FM.sellState.form.units }, { 20, 20 }, "more than you hold")
    w.TypedUnits("")
    H.same({ w.FM.sellState.bar.units:GetText(), w.FM.sellState.form.units }, { "", 0 }, "an emptied box stays empty while you type")
end)

H.test("sell listings: whatever is clicked, typed and answered, a post goes out at the price the bar shows (random)", function()
    local seed = tonumber(os.getenv("SEED") or "") or 733
    local runs = tonumber(os.getenv("RUNS") or "") or 12
    local seen = 0
    for run = 1, runs do
        math.randomseed(seed + run)
        local R = math.random
        local w = World()
        w.OpenAH()
        w.Open()
        local function Market()
            local levels, unit = {}, R(60, 120)
            for i = 1, R(0, 4) do
                levels[i] = { unit, R(1, 50), R(5) == 1 or nil }
                unit = unit + R(1, 40)
            end
            w.List(CLOTH, levels)
            local bags = {}
            for i = 1, R(0, 4) do bags[i] = { 3000 + i * R(1, 900), 1, R(5) == 1 } end
            w.List(BAG, bags)
            local part = R(4) == 1 and R(1, 3) or nil -- (the first batch of a longer list)
            w.ah.o.batch.commodity, w.ah.o.batch.item = part, part
            -- (what was posted is made up for)
            if w.env.C_Item.GetItemCount(CLOTH) < 20 then w.ah.Give(CLOTH, 20) end
            if w.env.C_Item.GetItemCount(BAG) < 1 then w.ah.Give(BAG, 1) end
            w.ah.Fire("BAG_UPDATE_DELAYED")
        end
        Market()
        local done = {}
        for step = 1, 80 do
            local what = R(10)
            done[#done + 1] = what
            local where = "seed " .. seed + run .. ", step " .. step .. " of " .. table.concat(done, " ")
            local S = w.FM.sellState
            if what == 1 then
                w.FM.SellSelect(R(2) == 1 and C or B)
                w.Wait(0)
            elseif what == 2 then
                local slot = w.SlotOf(R(2) == 1 and CLOTH or BAG)
                if slot then w.Give(slot) end -- (none left: nothing to click on)
                w.Wait(0)
            elseif what == 3 then
                Market()
            elseif what == 4 and S.form and not S.post and not S.confirm then -- (the boxes are locked then)
                w.Typed(R(60, 9000))
                if R(2) == 1 then w.Leave() end
            elseif what == 5 and #(w.Panel().box.rows or {}) > 0 then
                w.Click(R(#w.Panel().box.rows))
            elseif what == 6 and S.selected then
                w.Refresh()
            elseif what == 7 then
                w.Wait(R(1, 30) / 10)
            elseif what == 8 then -- a fault of the AH: its next answer is late or never comes, or it refuses the next post
                local fault = R(4)
                if fault == 1 then w.ah.nextLate.search = R(1, 90) / 10 end
                if fault == 2 then w.ah.nextMute.search = true end
                if fault == 3 then w.ah.nextLost.post = true end
                if fault == 4 then w.ah.nextRefuse.post = AH.ERR.Database end
            elseif what == 9 and S.form then
                local shown, units, id, button, before = w.Box(), w.Units(), S.selected, w.Button(), #w.Posted()
                w.Post()
                if #w.Posted() > before then
                    seen = seen + 1
                    local p = w.Posted()[#w.Posted()]
                    H.same({ p.price, p.units, tostring(p.id) }, { shown, units, id:match("^%d+") }, "posted as shown: " .. where)
                    H.eq(button:find("^Post") ~= nil and not button:find("off"), true, "from the Post button: " .. where)
                end
            elseif what == 10 and S.form and not S.post and not S.confirm then
                w.TypedUnits(R(0, 30))
            end
            w.Wait(R(0, 5) / 10) -- (a player's pace)
            -- the boxes always show the price a post would ask (a row whose units all left your bags is no row any more)
            if S.form and S.selected and w.FM.SellHeld(S.selected) then
                H.same({ w.Box(), w.Units() }, { S.form.price or 0, S.form.units }, "the boxes show the post: " .. where)
            end
        end
    end
    H.eq(seen >= runs, true, "(the runs post: " .. seen .. ")")
end)

---------------------------------------------------------------- a bag item at Blizzard's Sell page (FRV-733)

H.test("bag click: its Sell row is selected and priced from Blizzard's own search", function()
    local w = World()
    w.OpenAH()
    w.Open()
    w.List(CLOTH, { { 100, 30 }, { 150, 200 } })
    w.Give(1)
    H.same({ w.Selected(), w.Button(), Plain(w.FM.sellState.bar.line:GetText()) },
        { C, "Post (off)", "Checking the price at the AH..." }, "selected, Blizzard's search on its way")
    H.eq(w.Page(), "sell", "Selling in place of Blizzard's page (FRV-808)")
    w.Wait(5)
    H.same({ w.Sent(), w.Button(), w.Box(), w.FM.sellState.form.units }, { { "page " .. CLOTH }, "Post", 99, 20 },
        "its answer prices the row: no second search, the form as a row click sets it")
    w.List(BAG, { { 4000, 1 } })
    w.Give(2)
    w.Wait(5)
    H.same({ w.Selected(), #w.Sent(), w.Box() }, { B, 2, 3999 }, "an item sold per auction too")
    w.Typed(5000)
    w.Leave()
    w.Give(2)
    w.Wait(1)
    H.same({ w.Selected(), w.Box() }, { B, 5000 }, "the selected item again: your price stays")
    H.eq(w.given, 3, "Blizzard's page got every one")
end)

H.test("bag click: a variant selects the variant's row", function()
    -- the search of Blizzard's page for gear is hardly ever answered (measured); then the tab checks that variant itself
    for answered, sent in pairs({ [true] = { "page " .. SWORD }, [false] = { "page " .. SWORD, "tab " .. SWORD } }) do
        local w = World({ sellSearchOfGear = answered })
        w.FM.R().items[tostring(SWORD)] = { v = 1 }
        w.OpenAH()
        w.Open()
        w.List(SWORD, { { 5100, 1, variant = GORILLA }, { 5200, 1, variant = BOAR } })
        w.Give(4)
        w.Wait(answered and 2.5 or 8)
        local row
        for _, r in ipairs(w.FM.TableRowsOf("sell", nil, w.FM.AHPageView("sell"))) do if r.id == w.Selected() then row = r end end
        H.same({ row and row.link, w.Box(), w.Sent(), w.Button() }, { w.ah.Link(SWORD, BOAR), 5199, sent, "Post" }, "the Boar at its own price")
    end
end)

H.test("bag click: without an answer the tab checks the price itself, only while it shows", function()
    local w = World()
    w.OpenAH()
    w.Open()
    w.pageSleeps = true -- (the page has the item already: it searches nothing)
    w.List(CLOTH, { { 100, 30 } })
    w.Give(1)
    w.Wait(2.5)
    H.eq(#w.Sent(), 0, "Blizzard's page gets its time")
    w.Wait(2)
    H.same({ w.Sent(), w.Button(), w.Box() }, { { "tab " .. CLOTH }, "Post", 99 }, "then the row's own check")
    w.LeaveOurs()
    w.Drop(2, true)
    w.Wait(10)
    H.same({ w.Selected(), #w.Sent(), w.Page() }, { B, 1, "ItemSellFrame" },
        "dropped on Blizzard's Sell page: selected, nothing searched, that page stays")
    w.List(BAG, { { 4000, 1 } })
    w.FM.OpenTable("sell")
    w.Wait(0)
    H.eq(w.Button(), "Post (off)", "Selling shown again: it checks the row now")
    w.Wait(1.5)
    H.same({ w.Sent()[2], #w.Sent(), w.Button(), w.Box() }, { "tab " .. BAG, 2, "Post", 3999 }, "once")
    -- another row clicked meanwhile: the wait of the old one ends
    w.Wait(60)
    w.Give(1)
    H.eq(w.Selected(), C, "an old price: it waits for Blizzard's page")
    w.FM.SellSelect(B)
    w.Wait(5)
    H.same({ w.Selected(), w.Sent()[3], #w.Sent() }, { B, "tab " .. BAG, 3 }, "only the row clicked is checked")
end)

H.test("Selling shows: the sniper and the background searches rest, so that Post stays ready; another tab goes on (FRV-933)", function()
    local w = World()
    local FM = w.FM
    w.OpenAH()
    w.Open()
    H.eq(FM.SnipePageInTheWay(), "selling", "as while Blizzard's Sell page shows")
    w.List(CLOTH, { { 100, 30 } })
    w.List(LEATHER, { { 50, 10 } })
    w.Select(C)
    H.same({ #w.Sent(), w.Button() }, { 1, "Post" }, "the selected row's own check goes out")
    FM.SearchRequest(tostring(LEATHER), "c", "undercut")
    w.Wait(5)
    H.same({ #w.Sent(), w.Button() }, { 1, "Post" }, "a background search waits")
    w.LeaveOurs()
    w.Wait(3)
    H.same({ FM.SnipePageInTheWay(), w.Sent()[2] }, { nil, "tab " .. LEATHER }, "Blizzard's Buy: it goes on")
end)

H.test("bag click: an item without a row, filtered out, or the marketplace off selects nothing", function()
    local w = World()
    w.OpenAH()
    w.FM.SetEnabled = nil
    w.Give(5)
    H.eq(w.Selected(), nil, "a soulbound item")
    w.env.AuctionHouseFrame:SetPostItem({ IsValid = function() return false end })
    H.eq(w.Selected(), nil, "no item")
    local page = w.FM.AHPageView("sell")
    w.FM.TableRowsOf("sell", "leather", page)
    w.Drop(1, true)
    H.eq(w.Selected(), nil, "dropped on Blizzard's page, filtered out by the tab's search")
    w.FM.TableRowsOf("sell", "", page)
    local on = w.FM.MarketEnabled
    w.FM.MarketEnabled = function() return false end
    w.Give(1)
    H.eq(w.Selected(), nil, "the marketplace off")
    w.FM.MarketEnabled = on
    w.Drop(1, true)
    H.same({ w.Selected(), w.Page(), w.FM.TableTabShown() }, { C, "ItemSellFrame", nil }, "dropped there: selected, nothing opens")
    -- a second visit loads nothing again, the hook runs once
    w.env.FireEvent("ADDON_LOADED", "Blizzard_AuctionHouseUI")
    local calls, select = 0, w.FM.SellSelectLink
    w.FM.SellSelectLink = function(...) calls = calls + 1 return select(...) end
    w.Give(2)
    H.same({ calls, w.Selected() }, { 1, B }, "hooked once")
end)

H.test("bag click: from any of our tabs Selling comes back with the item's row, else Blizzard's page stays (FRV-808)", function()
    local w = World()
    local FM = w.FM
    w.OpenAH()
    for _, id in ipairs({ "buy", "auctions", "sell" }) do
        H.eq(FM.AHTabSelect(id), true, "(" .. id .. ")")
        w.Wait(0.1)
        w.Give(1)
        H.same({ w.Page(), w.Selected() }, { "sell", C }, id .. " in front: Selling, the row selected")
        w.Wait(1)
        H.eq(w.Page(), "sell", "and it stays")
    end
    H.eq(FM.sellState.form.units, 20, "ready to post from it")
    -- its own search hides the item: the item asked for wins over what was typed
    local page = FM.AHPageView("sell")
    FM.TableRowsOf("sell", "leather", page)
    w.Give(2)
    H.same({ w.Page(), w.Selected(), page.search.sell }, { "sell", B, nil }, "the search is cleared")
    -- an item without a row: Blizzard's page, the search as it was
    FM.TableRowsOf("sell", "linen", page)
    w.Wait(0.1)
    w.Give(5)
    H.same({ w.Page(), w.Selected(), page.search.sell }, { "ItemSellFrame", B, "linen" }, "a soulbound item: Blizzard's page stays")
    -- Selling off in Settings > Tabs, Buying in front: Blizzard's page
    FM.TableRowsOf("sell", "", page)
    FM.SetTableTabChecked("sell", false)
    FM.RefreshTable()
    H.eq(FM.AHTabSelect("buy"), true, "(Buying)")
    w.Wait(0.1)
    w.Give(1)
    H.eq(w.Page(), "ItemSellFrame", "Selling off: Blizzard's page stays")
    w.Wait(1)
    w.Give(2)
    H.eq(w.Page(), "ItemSellFrame", "from Blizzard's own page too")
end)

H.test("bag click: from every page of Blizzard's the right-click opens Selling, searched once (FRV-1231)", function()
    for _, from in ipairs({ "Buy", "ItemSell", "Auctions" }) do
        for slot, id in pairs({ [1] = C, [2] = B }) do
            local w = World()
            w.List(CLOTH, { { 100, 30 } })
            w.List(BAG, { { 4000, 1 } })
            w.OpenAH() -- (Selling was never shown in this visit)
            local modes = w.env.AuctionHouseFrameDisplayMode
            w.env.AuctionHouseFrame:SetDisplayMode(modes[from] or modes.Buy)
            w.Wait(1)
            w.Give(slot)
            H.same({ w.Page(), w.Selected(), w.Button() }, { "sell", id, "Post (off)" }, from .. ": Selling with its row, the price checked")
            w.Wait(6)
            H.same({ w.Page(), #w.Sent(), w.Button(), w.Box() }, { "sell", 1, "Post", id == C and 99 or 3999 }, from .. ": one search prices it")
        end
    end
end)

H.test("bag click: with Blizzard's Sell chosen its page shows with the item from every page, its row selected on Selling (FRV-1239)", function()
    local w = World()
    local FM = w.FM
    w.OpenAH()
    local modes = w.env.AuctionHouseFrameDisplayMode
    -- a page in front: one of Blizzard's (its display mode) or of ours (its id)
    local function Front(page)
        if modes[page] then
            w.LeaveOurs()
            w.env.AuctionHouseFrame:SetDisplayMode(modes[page])
        else
            H.eq(FM.AHTabSelect(page), true, "(" .. page .. ")")
        end
        w.Wait(0.1)
    end
    local PAGES = { "Buy", "ItemSell", "Auctions", "buy", "sell", "auctions" }
    for i, page in ipairs(PAGES) do
        FM.GetSettings().ahRightClick = "blizzard" -- (counts from the next click, no reload)
        local slot, id = i % 2 + 1, i % 2 == 0 and C or B
        Front(page)
        w.Give(slot)
        w.Wait(1)
        H.same({ w.Page(), FM.AHPageShown(), w.Selected() }, { "ItemSellFrame", nil, id }, page .. " in front: Blizzard's page, the row selected")
        Front(page)
        w.Drop(slot, true)
        H.same({ w.Page(), w.Selected() }, { "ItemSellFrame", id }, page .. ": an item dragged there stays too")
        FM.GetSettings().ahRightClick = "sell"
        Front(page)
        w.Give(slot)
        H.same({ w.Page(), w.Selected() }, { "sell", id }, page .. ": Selling chosen again")
    end
end)

H.test("bag click: another item right-clicked while the first is checked: its row, its price (FRV-1231)", function()
    local w = World()
    w.List(CLOTH, { { 100, 30 } })
    w.List(BAG, { { 4000, 1 } })
    w.OpenAH()
    w.Give(1)
    w.Give(2)
    H.same({ w.Page(), w.Selected(), w.Button() }, { "sell", B, "Post (off)" }, "the second one")
    w.Wait(8)
    H.same({ w.Selected(), w.Button(), w.Box() }, { B, "Post", 3999 }, "priced as itself")
end)

H.test("bag click: an item dropped on Blizzard's Sell page stays there, told by the button or the cursor (FRV-1231)", function()
    local w = World()
    w.OpenAH()
    w.Drop(1, true)
    H.same({ w.Page(), w.Selected() }, { "ItemSellFrame", C }, "the left button")
    w.Drop(2, false)
    H.same({ w.Page(), w.Selected() }, { "ItemSellFrame", B }, "no button named, the item on the cursor")
    w.Give(1, "")
    H.same({ w.Page(), w.Selected() }, { "sell", C }, "neither told: Selling")
    w.LeaveOurs()
    w.env.GetMouseButtonClicked, w.env.C_Cursor = nil, nil
    w.Give(2)
    H.same({ w.Page(), w.Selected() }, { "sell", B }, "a client without both calls: Selling")
end)

H.test("bag click: from Blizzard's page an item Selling can't list leaves that page and your search as they are (FRV-1231)", function()
    local w = World()
    w.OpenAH()
    local page = w.FM.AHPageView("sell")
    w.FM.TableRowsOf("sell", "leather", page)
    w.Give(5)
    H.same({ w.Page(), w.Selected(), page.search.sell }, { "ItemSellFrame", nil, "leather" }, "a soulbound item")
    w.Give(1)
    H.same({ w.Page(), w.Selected(), page.search.sell }, { "sell", C, nil }, "one it hid: found")
    w.LeaveOurs()
    w.FM.TableRowsOf("sell", "leather", page)
    local on = w.FM.MarketEnabled
    w.FM.MarketEnabled = function() return false end
    w.Give(2)
    H.same({ w.Page(), page.search.sell }, { "ItemSellFrame", "leather" }, "the marketplace off")
    w.FM.MarketEnabled = on
    w.FM.UseAuctionatorTabs = function() return true end
    w.Give(2)
    H.same({ w.Page(), page.search.sell }, { "ItemSellFrame", "leather" }, "Auctionator's tabs in place of ours")
end)

---------------------------------------------------------------- Check price (FRV-1232)

-- Selling at the AH with the bag (1 of it, 10g 20s, its usual price 11g 94s) listed by somebody else at 3g 34s 1c, selected,
-- its price that seller's less 1c: a click on the listing filled it in (the price rule lists nothing at a loss, FRV-1024).
-- cost: per unit, false = not known; usual: false = none
local WOOLIES = 33401
local function Loss(o)
    o = o or {}
    local w = World(o.world)
    local FM, basis, row = w.FM, w.FM.PaidBasis, nil
    w.cost = o.cost == nil and 102000 or o.cost
    FM.PaidBasis = function(key, units)
        if key ~= tostring(BAG) or w.free then return basis(key, units) end
        if not w.cost then return 0, 0, 0 end
        local known = math.min(units, w.known or units)
        return known, known * w.cost, 0
    end
    local held, market, usualNow = FM.HeldCost, FM.ConfidenceMarket, FM.UsualNow
    FM.HeldCost = function(key)
        local h = held(key)
        if key == tostring(BAG) and h and w.cost and not w.free then h.costUnit, h.floor, h.floorKind = w.cost, w.cost / 0.95, "cost" end
        return h
    end
    if o.usual ~= false then
        FM.UsualNow = function(key, ...)
            if key == tostring(BAG) then return o.usual or 119400, 7 end
            return usualNow(key, ...)
        end
        FM.ConfidenceMarket = function(key, ...)
            local m = market(key, ...)
            if key == tostring(BAG) then m.usual = o.usual or 119400 end
            return m
        end
    end
    w.List(BAG, { { o.at or WOOLIES, 1 } })
    w.List(CLOTH, { { 100, 30 } })
    w.OpenAH()
    w.Open()
    function w.Take() -- the row, and the click on its listing
        w.Select(B)
        w.Click(1)
    end
    w.Take()
    function w.Line() return Plain(FM.sellState.bar.line:GetText()) end
    function w.Right()
        UI.Fire(FM.sellState.bar.post, "OnClick", "RightButton")
        w.ah.Run(0)
    end
    function w.Asks() local f = FM.SellAskFrame() return f ~= nil and f:IsShown() end
    function w.Text() return Plain(FM.SellAskFrame().text:GetText()) end
    function w.Confirm()
        local how = w.ah.Click(FM.SellAskFrame().confirm, "Confirm")
        w.ah.Run(0)
        return how
    end
    function w.Tip(shift)
        local tip, lines = w.env.GameTooltip, {}
        local add, set = tip.AddLine, tip.SetOwner
        tip.SetOwner = function(self, ...) lines = {} return set(self, ...) end
        tip.AddLine = function(self, text, ...) lines[#lines + 1] = Plain(text) return add(self, text, ...) end
        w.env.IsShiftKeyDown = function() return shift end
        UI.Fire(FM.sellState.bar.post, "OnEnter")
        UI.Fire(FM.sellState.bar.post, "OnLeave")
        tip.SetOwner, tip.AddLine = set, add
        return lines
    end
    return w, FM, row
end

H.test("Check price: a filled-in price under what the item cost is not posted by a click or the action key (FRV-1232)", function()
    local w, FM = Loss()
    H.same({ w.Box(), w.Button(), w.Line() }, { WOOLIES - 1, "Check price", "Under what it cost you (10g 20s 0c each)." }, "the button and the line say it")
    w.Post()
    w.Post()
    H.eq(w.Line(), "Not posted: change the price, or right-click Check price.", "the click is answered")
    FM.sellState.bar.post.scripts.OnClick(FM.sellState.bar.post, "LeftButton") -- (as the action key presses it)
    w.Wait(1)
    H.same({ #w.Posted(), w.Asks() }, { 0, false }, "nothing posted, nothing opened")
    local tip = w.Tip(false)
    H.same({ tip[1], tip[2], tip[3] }, { "Check price",
        "This price is less than the item cost you: at " .. Plain(FM.FormatMoney(WOOLIES - 1)) .. " you lose " .. Plain(FM.FormatMoney(102000 - math.floor((WOOLIES - 1) * 0.95))) .. ".",
        "Change the price, or right-click to sell at this price anyway." }, "its tooltip, without Shift")
    w.Typed(119400)
    w.ah.Run(0)
    H.eq(w.Button(), "Post", "a price typed: Post at once")
    H.eq(#w.Tip(false), 0, "whose tooltip needs Shift again")
    H.eq(w.Tip(true)[1], "Post", "(with Shift)")
    w.Typed(60000)
    w.ah.Run(0)
    H.eq(w.Button(), "Post", "also one under the cost: it is yours")
    w.Leave()
    w.Post()
    H.same(w.Posted(), { { id = BAG, units = 1, price = 60000 } }, "posted at it")
end)

H.test("Check price: another row and back starts over; a click on a listing is no price of yours (FRV-1232)", function()
    local w = Loss()
    w.Typed(60000)
    w.Leave()
    H.eq(w.Button(), "Post", "(typed)")
    w.Select(C)
    H.eq(w.Button(), "Post", "a row at no loss")
    w.Select(B)
    H.same({ w.Box(), w.Button() }, { WOOLIES - 1, "Check price" }, "back: the filled-in price again (FRV-1313)")
    w.Click(1)
    H.eq(w.Button(), "Check price", "nor is a click on the listing a typed one")
    w.Typed(119400)
    w.Leave()
    w.Click(1)
    H.same({ w.Box(), w.Button() }, { WOOLIES - 1, "Check price" }, "1c under a listing: checked")
end)

H.test("Check price: the right-click asks, its Confirm posts once what it shows (FRV-1232)", function()
    local w, FM = Loss()
    local lose = Plain(FM.FormatMoney(102000 - math.floor((WOOLIES - 1) * 0.95)))
    w.Right()
    H.eq(w.Asks(), true, "it opens")
    H.eq(w.Text():find("at " .. Plain(FM.FormatMoney(WOOLIES - 1)) .. " each", 1, true) ~= nil, true, "the price: " .. w.Text())
    H.eq(w.Text():find("1 x ", 1, true), 1, "the units")
    H.eq(w.Text():find("It cost you 10g 20s 0c each, you lose " .. lose .. ".", 1, true) ~= nil, true, "the loss: " .. w.Text())
    H.eq(w.Text():find(" for " .. ({ "2h", "8h", "24h" })[FM.sellState.form.duration] .. ".", 1, true) ~= nil, true, "the length: " .. w.Text())
    w.Right() -- a double click of the right button
    UI.Fire(FM.sellState.bar.post, "OnClick", "LeftButton")
    H.same({ #w.Posted(), w.Asks() }, { 0, true }, "neither it nor a click on the bar confirms")
    H.eq(w.Confirm(), "clicked")
    H.same({ w.Posted(), w.Asks() }, { { { id = BAG, units = 1, price = WOOLIES - 1 } }, false }, "one post, the window closed")
    H.eq(w.ah.outside[1], nil, "from the click itself")
    -- the next row is selected as after any post, and takes no click for a moment
    H.same({ w.Selected() ~= B, #w.Posted() }, { true, 1 }, "the next row")
end)

H.test("Check price: a starting bid is shown and posted while the bar has its box, dropped with the setting (FRV-1232)", function()
    local w, FM = Loss({ world = { settings = { undercutOnOpen = false, tableSellBid = true } } })
    FM.sellState.form.bid = 20000
    FM.SellUpdateBar()
    w.Right()
    H.eq(w.Text():find(", bids from 2g 0s 0c for ", 1, true) ~= nil, true, w.Text())
    FM.GetSettings().tableSellBid = false
    FM.SellUpdateBar()
    H.eq(w.Asks(), false, "the setting off: the window closes")
    w.Right()
    H.eq(w.Text():find("bids", 1, true), nil, w.Text())
    FM.GetSettings().tableSellBid = true
    FM.SellUpdateBar()
    w.Right()
    w.Confirm()
    H.same(w.Posted(), { { id = BAG, units = 1, price = WOOLIES - 1, bid = 20000 } }, "posted with it")
end)

H.test("Check price: Back and Esc post nothing; no other key reaches the window (FRV-1232)", function()
    local w, FM = Loss()
    w.Right()
    local f = FM.SellAskFrame()
    w.ah.Click(f.back, "Back")
    H.same({ w.Asks(), #w.Posted() }, { false, 0 }, "Back")
    w.Right()
    local passed
    f.SetPropagateKeyboardInput = function(_, on) passed = on end
    for _, key in ipairs({ "ENTER", "SPACE" }) do
        UI.Fire(f, "OnKeyDown", key)
        H.same({ w.Asks(), passed, #w.Posted() }, { true, true, 0 }, key .. " goes on to the game")
    end
    UI.Fire(f, "OnKeyDown", "ESCAPE")
    H.same({ w.Asks(), passed, #w.Posted() }, { false, false, 0 }, "Esc closes it alone")
    H.eq(w.Button(), "Check price", "and the bar is as it was")
end)

H.test("Check price: the window closes and posts nothing as soon as what it shows changes (FRV-1232)", function()
    local changes = {
        { "Refresh", function(w) w.Refresh() end },
        { "a price typed", function(w) w.Typed(50000) w.ah.Run(0) end },
        { "another row", function(w) w.FM.SellSelect(C) w.ah.Run(0) end },
        { "another length", function(w) w.FM.sellState.form.duration, w.FM.sellState.form.lengthSet = 3, true w.FM.SellUpdateBar() end },
        { "the cost", function(w) w.cost = 90000 w.FM.SellUpdateBar() end },
        { "no loss any more", function(w) w.cost = 100 w.FM.SellUpdateBar() end },
        { "a fight", function(w) w.ah.Fire("PLAYER_REGEN_DISABLED") end },
        { "another page", function(w) w.LeaveOurs() end },
        { "the AH closed", function(w) w.ah.Close() w.ah.Run(0) end },
        { "the item gone", function(w) w.ah.bags[2].id = nil w.ah.bags[2] = false w.ah.Fire("BAG_UPDATE_DELAYED") w.ah.Run(0) end },
    }
    for _, change in ipairs(changes) do
        local w = Loss()
        w.Right()
        H.eq(w.Asks(), true, "(" .. change[1] .. ")")
        change[2](w)
        H.same({ w.Asks(), w.Confirm(), #w.Posted() }, { false, "hidden", 0 }, change[1])
    end
end)

H.test("Check price: while the AH is busy Confirm is grey and the window stays (FRV-1232)", function()
    local w, FM = Loss()
    w.Right()
    w.ah.Hold(true)
    FM.SellUpdateBar()
    H.same({ w.Asks(), w.Confirm(), #w.Posted() }, { true, "disabled", 0 }, "busy")
    w.ah.Hold(false)
    w.ah.Settle()
    FM.SellUpdateBar()
    H.same({ w.Confirm(), #w.Posted() }, { "clicked", 1 }, "free again")
end)

H.test("Check price: a right-click on Post does nothing; profit, a usual price near and none at all stay Post (FRV-1232)", function()
    local w = Loss({ cost = 1000 })
    H.eq(w.Button(), "Post", "a row at profit")
    w.Right()
    w.Wait(1)
    H.same({ #w.Posted(), w.Asks() }, { 0, false }, "right-click on Post")
    H.eq(Loss({ cost = false, usual = 40000 }).Button(), "Post", "no cost, near its usual price")
    H.eq(Loss({ cost = false, usual = false }).Button(), "Post", "no cost and no usual price")
    local off = Loss({ world = { settings = { undercutOnOpen = false, tableSellCheck = false } } })
    H.eq(off.Button(), "Post", "the setting off")
    off.Post()
    H.eq(#off.Posted(), 1, "posts as before")
end)

H.test("Check price: without a known cost a price under half of the usual one is checked (FRV-1232)", function()
    local w = Loss({ cost = false })
    H.same({ w.Button(), w.Line() }, { "Check price", "This is under half of its usual price (11g 94s 0c)." }, "the button and the line")
    w.Post()
    H.eq(#w.Posted(), 0, "no post")
    w.Right()
    H.eq(w.Text():find("This is under half of its usual price (11g 94s 0c).", 1, true) ~= nil, true, w.Text())
    w.Confirm()
    H.eq(#w.Posted(), 1, "confirmed")
end)

H.test("Check price: only some units' cost known: judged and told by those, as Profit (FRV-1232)", function()
    local w, FM = Loss()
    w.ah.Give(BAG, 1)
    w.ah.Give(BAG, 1)
    w.ah.Give(BAG, 1)
    w.known = 2
    w.ah.Fire("BAG_UPDATE_DELAYED")
    w.Wait(1)
    FM.SellSelect(C)
    w.Wait(2.5)
    w.Take()
    H.eq(FM.sellState.form.units, 4, "(four bags)")
    H.eq(w.Button(), "Check price")
    w.Right()
    local lose = Plain(FM.FormatMoney(2 * 102000 - math.floor((WOOLIES - 1) * 4 * 0.95) / 2))
    H.eq(w.Text():find("For the 2 of 4 units whose cost is known you paid 10g 20s 0c each, you lose " .. lose .. " on them.", 1, true) ~= nil, true, w.Text())
end)

H.test("Check price: the 5% cut alone makes the loss: told as that (FRV-1232)", function()
    local w = Loss({ cost = 33000 })
    H.same({ w.Button(), w.Line() }, { "Check price", "After the 5% cut under what it cost you (3g 30s 0c each)." })
end)

---------------------------------------------------------------- Confirm's click and a call the game blocks (FRV-1326)

local AT = "Post at 1g 49s 99c" -- (set from WOOLIES below)

-- Loss with the window open; w.Block(): the game blocks the next post and names it as it does in game
local function Asked(o)
    local w, FM, row = Loss(o)
    AT = "Post at " .. Plain(FM.FormatMoney(WOOLIES - 1))
    w.post = { { id = BAG, units = 1, price = WOOLIES - 1 } }
    w.ah.blockedAs = "UNKNOWN()"
    function w.Block() w.ah.nextBlocked.PostItem = "BLOCKED" end
    function w.Said(text)
        local n = 0
        for _, line in ipairs(w.env.printed) do if Plain(line):find(text, 1, true) then n = n + 1 end end
        return n
    end
    w.Right()
    H.eq(w.Asks(), true, "(the window is open)")
    return w, FM, row
end

-- ... whose Confirm the game blocked; the bar's button is ready
local function Refused(o)
    local w, FM = Asked(o)
    w.Block()
    w.Confirm()
    w.Ready()
    H.same({ #w.Posted(), w.Asks(), w.Button() }, { 0, false, AT }, "(blocked: the bar has it)")
    return w, FM
end

H.test("Confirm: nothing is hidden, shown or switched between the click and the call (FRV-1326)", function()
    local w, FM = Asked()
    local bar, f = FM.sellState.bar, FM.SellAskFrame()
    local touched, before = {}, nil
    for name, frame in pairs({ window = f, confirm = f.confirm, back = f.back, bar = bar, post = bar.post, units = bar.units, length = bar.length }) do
        for _, method in ipairs({ "Hide", "Show", "SetShown", "SetEnabled", "Enable", "Disable", "SetText" }) do
            local call = frame[method]
            if type(call) == "function" then
                frame[method] = function(...)
                    touched[#touched + 1] = name .. ":" .. method
                    return call(...)
                end
            end
        end
    end
    w.ah.before.PostItem = function() before = before or table.concat(touched, " ") end
    H.eq(w.Confirm(), "clicked")
    H.eq(before, "", "before the call")
    H.eq(table.concat(touched, " "):find("window:Hide", 1, true) ~= nil, true, "after it the window closes")
    H.same({ w.Posted(), w.Asks(), w.ah.outside[1] }, { w.post, false, nil }, "one post, from the click")
end)

H.test("Confirm blocked: nothing counts as posted, one click on \"Post at\" posts what the window showed (FRV-1326)", function()
    local w, FM = Asked()
    w.Block()
    w.Confirm()
    H.same({ #w.Posted(), FM.SellSending(), w.Asks(), w.Selected() }, { 0, false, false, B }, "nothing sent, the row stays")
    H.same({ #(FM.R().posts or {}), FM.PostedSince(tostring(BAG), FM.Now() - 60), #FM.ledger.goldWaits }, { 0, 0, 0 }, "nothing in the log of your posts")
    H.same({ w.Button(), w.Line() }, { AT .. " (off)", "The game blocked that click: click " .. AT .. "." }, "said, no click for a moment")
    w.Post()
    H.eq(#w.Posted(), 0, "a double click posts nothing")
    H.same({ w.Said("the game blocked the click."), w.Said("UNKNOWN") }, { 1, 0 }, "the chat names the item, not the call")
    w.ah.Run(4)
    H.same({ w.Button(), w.Line() }, { AT, "The game blocked that click: click " .. AT .. "." }, "the line stays")
    w.Post()
    H.same(w.Posted(), w.post, "posted as shown")
    w.ah.Run(3)
    H.same({ #w.ah.server.posted, FM.sellState.yes }, { 1, nil }, "once")
    H.same({ #FM.R().posts, FM.PostedSince(tostring(BAG), FM.Now() - 60), #FM.ledger.pendingPosts }, { 1, 1, 0 }, "one post in the log, with its auction ID")
end)

H.test("Confirm blocked once: until /reload it hands over without the call; the yes is for one post (FRV-1326)", function()
    local w, FM = Refused()
    FM.SellSelect(C)
    w.Wait(2.5)
    w.Take()
    H.eq(w.Button(), "Check price", "(another row dropped it)")
    w.Right()
    w.Block() -- (stays unused: no call is tried)
    w.Confirm()
    H.same({ w.ah.nextBlocked.PostItem, w.Line() }, { "BLOCKED", "Now click " .. AT .. "." }, "no call")
    w.ah.nextBlocked.PostItem = nil
    w.ah.Give(BAG, 1) -- a second bag: the form keeps its one unit
    w.ah.Fire("BAG_UPDATE_DELAYED")
    w.ah.Run(0.6)
    w.Post()
    H.same(w.Posted(), w.post, "the click posts it")
    w.ah.Run(3)
    FM.SellSelect(B)
    w.Wait(2.5)
    w.Click(1)
    H.eq(w.Button(), "Check price", "the next one is asked about again")
end)

H.test("Confirm blocked: any change of the post brings Check price back, and no old yes returns (FRV-1326)", function()
    local function Price(w, price) w.FM.sellState.form.price = price w.FM.SellUpdateBar() end
    local changes = {
        { "the price", function(w) Price(w, WOOLIES - 2) end, function(w) Price(w, WOOLIES - 1) end },
        { "the length", function(w) w.was = w.FM.sellState.form.duration w.FM.sellState.form.duration, w.FM.sellState.form.lengthSet = w.was == 3 and 2 or 3, true w.FM.SellUpdateBar() end,
            function(w) w.FM.sellState.form.duration = w.was w.FM.SellUpdateBar() end },
        { "the cost", function(w) w.cost = 90000 w.FM.SellUpdateBar() end, function(w) w.cost = 102000 w.FM.SellUpdateBar() end },
        { "a fight", function(w) w.ah.Fire("PLAYER_REGEN_DISABLED") w.FM.SellUpdateBar() end },
        { "another page", function(w) w.LeaveOurs() w.Open() w.Ready() end },
    }
    for _, change in ipairs(changes) do
        local w = Refused()
        change[2](w)
        H.eq(w.Button(), "Check price", change[1])
        if change[3] then
            change[3](w)
            H.eq(w.Button(), "Check price", change[1] .. ", and back")
        end
        w.Post()
        H.eq(#w.Posted(), 0, change[1] .. ": a click posts nothing")
    end
    -- the number of units
    local w, FM = Loss()
    w.ah.blockedAs = "UNKNOWN()"
    w.ah.Give(BAG, 1)
    w.ah.Fire("BAG_UPDATE_DELAYED")
    w.Wait(1)
    w.TypedUnits(2)
    w.Right()
    w.ah.nextBlocked.PostItem = "FORBIDDEN"
    w.Confirm()
    w.Ready()
    H.eq(w.Button(), AT, "two units, forbidden: as blocked")
    w.TypedUnits(1)
    H.eq(w.Button(), "Check price", "one unit")
    w.TypedUnits(2)
    H.eq(w.Button(), "Check price", "two again")
    H.eq(FM.sellState.yes, nil)
    -- a price typed is yours: Post as before
    w = Refused()
    w.Typed(60000)
    w.Leave()
    H.eq(w.Button(), "Post", "a typed price")
end)

H.test("Confirm: a call the client did not take leaves the yes with the bar, so \"click again\" is true (FRV-1326)", function()
    local w = Asked()
    w.ah.nextMute.post = true
    w.Confirm()
    w.Ready()
    H.same({ w.Line(), w.Button() }, { "The AH did not take the click: click again.", AT }, "said, and the button posts it")
    w.Post()
    w.ah.Run(3)
    H.eq(#w.ah.server.posted, 1, "the next click did")
end)

H.test("a post the client sent counts as sent, whatever the game blocks during its call (FRV-1326)", function()
    local w, FM = Asked()
    w.ah.after.PostItem = function() w.ah.Fire("ADDON_ACTION_BLOCKED", "ForeverFreeMarket", "UNKNOWN()") end
    w.Confirm()
    H.same({ #w.Posted(), FM.SellSending(), FM.sellState.yes }, { 1, true, nil }, "on its way, nothing to post again")
end)

H.test("the AH's own Confirm blocked: the yes is back at the bar, nothing counts as posted (FRV-1326)", function()
    local w, FM = Asked()
    w.ah.postNeedsConfirm = true
    w.Confirm()
    w.Ready()
    H.eq(w.Button(), "Confirm", "(the AH asks)")
    w.ah.nextBlocked.ConfirmPostItem = "BLOCKED"
    w.Post()
    H.same({ FM.SellSending(), w.Button(), w.Line():find("the game blocked the click.", 1, true) ~= nil }, { false, AT, true }, "said")
    H.eq(#FM.R().posts, 0, "its line left the log of your posts")
    w.ah.postNeedsConfirm = nil
    w.Post()
    w.ah.Run(3)
    H.same({ #w.ah.server.posted, #FM.R().posts }, { 1, 1 }, "the next click posts")
end)

---------------------------------------------------------------- the starting bid (FRV-810)

H.test("Selling: the Bid box shows for an item sold per auction once the setting is on, empty for each row, locked with the bar", function()
    local w = World()
    local FM, env = w.FM, w.env
    w.List(BAG, { { 4000, 1 } })
    w.List(CLOTH, { { 100, 30 } })
    w.OpenAH()
    w.Open()
    local bar = FM.sellState.bar
    local function Select(id) FM.SellSelect(id) w.Wait(2) end
    local function Typed(copper) -- the player types a bid; "" empties the boxes
        env.MoneyInputFrame_ResetMoney(bar.bid)
        if copper == 0 then bar.bid.copper:SetText("0") elseif copper ~= "" then env.MoneyInputFrame_SetCopper(bar.bid, copper) end
        bar.bid.changed()
        w.Wait(0.1)
    end
    Select(B)
    H.same({ bar.bid:IsShown(), bar.bidLabel:IsShown() }, { false, false }, "off: no box")
    FM.GetSettings().tableSellBid = true
    w.Wait(0)
    H.same({ bar.bid:IsShown(), bar.bidLabel:IsShown(), FM.MoneyInput.Empty(bar.bid), w.Button() }, { true, true, true, "Post" }, "on: empty, Post as before")
    Typed(3999)
    H.same({ w.Button(), Plain(bar.line:GetText()) }, { "Post (off)", "Bid: less than the price." }, "at the price")
    Typed(0)
    H.same({ w.Button(), Plain(bar.line:GetText()) }, { "Post (off)", "Bid: at least 1c, or empty." }, "0")
    Typed("")
    H.same({ w.Button(), FM.sellState.form.bid }, { "Post", nil }, "empty again")
    Typed(2500)
    H.same({ w.Button(), FM.sellState.form.bid, w.Box() }, { "Post", 2500, 3999 }, "under it; the price stays")
    Select(C)
    H.eq(bar.bid:IsShown(), false, "a stackable item: no box")
    Select(B)
    H.same({ bar.bid:IsShown(), FM.MoneyInput.Empty(bar.bid) }, { true, true }, "back: empty")
    Typed(2500)
    w.ah.postNeedsConfirm = true
    w.Post()
    w.Wait(0.6)
    H.same({ w.Posted()[1].bid, w.Posted()[1].price, w.Button(), bar.bid.copper.enabled }, { 2500, 3999, "Confirm", false },
        "posted with both; locked while Confirm waits")
end)

H.test("Selling: Units and Price take what you type under the split window; a post locks them visibly, its own words in the line (FRV-963)", function()
    local w = World()
    w.OpenAH()
    w.Open()
    w.List(CLOTH, { { 100, 30 } })
    w.Select(C)
    local FM, bar = w.FM, w.FM.sellState.bar
    local split = UI.StackSplit(w.env)
    split:OpenStackSplitFrame(20)
    H.eq(w.Units(), 20, "(all you hold)")
    bar.units:SetFocus()
    UI.Key(w.env, "BACKSPACE")
    H.eq(bar.units:GetText(), "", "cleared")
    UI.Key(w.env, "7")
    FM.SellUpdateBar()
    H.same({ bar.units:GetText(), FM.sellState.form.units, split.keys }, { "7", 7, {} }, "overwritten")
    for name, box in pairs({ gold = bar.price.gold, silver = bar.price.silver, copper = bar.price.copper, bid = bar.bid.copper }) do
        box:SetFocus()
        H.same({ name, box:GetFrameStrata() }, { name, "DIALOG" }, "typed into")
        box:ClearFocus()
        H.same({ name, box:GetFrameStrata() }, { name, "MEDIUM" }, "left")
    end
    -- Confirm waits right after another message
    bar.units:SetFocus()
    FM.sellState.note = { text = "Posted 3 of it.", color = "", at = w.env.GetTime() }
    w.ah.postNeedsConfirm = true
    w.Post()
    w.Wait(0.6)
    H.same({ w.Button(), bar.units.enabled, bar.units:HasFocus(), bar.units.alpha }, { "Confirm", false, false, 0.45 }, "locked")
    H.eq(Plain(bar.line:GetText()), "The AH asks to confirm this post: click Confirm.", "the line says why")
end)

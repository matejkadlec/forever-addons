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
--   * with one of our tabs in front until that click Selling comes back in place of Blizzard's page (FRV-808), also when its
--     search hid the item; from a Blizzard page nothing changes for the player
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
-- w.ah = the test AH's world; w.List puts listings there; w.Mute(true): the client takes searches and sends none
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
    function w.Mute(on) ah.o.mute.search = on and 1 or nil end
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
    function w.Give(slot)
        local loc = env.ItemLocation:CreateFromBagAndSlot(0, slot)
        env.AuctionHouseFrame:SetPostItem(loc)
        ah.Run(0)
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
    w.Mute(true)
    w.Select(id)
    H.same({ w.Lines(), w.Info() }, { "old4800x0", "Snapshot of 2m ago  ·  not checked live" }, "the snapshot's cheapest of it")
    w.Typed(4900)
    H.eq(w.Foot(), "Others list cheaper than your price", "(it has no count)")
    w.Wait(10)
    w.Mute(false)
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
    w.Mute(true)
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
    w.Mute(true)
    w.Refresh()
    w.Wait(0.2)
    H.same({ #w.Sent(), w.Button(), w.Box(), w.Lines() }, { 2, "Post (off)", 99, "level100x30" }, "not back to the snapshot")
    w.Wait(20)
    w.Mute(false)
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
    w.Give(2)
    w.Wait(10)
    H.same({ w.Selected(), #w.Sent(), w.Page() }, { B, 1, "ItemSellFrame" },
        "from a Blizzard page: selected, nothing searched, its Sell page stays")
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
    w.Give(1)
    H.eq(w.Selected(), nil, "filtered out by the tab's search")
    w.FM.TableRowsOf("sell", "", page)
    local on = w.FM.MarketEnabled
    w.FM.MarketEnabled = function() return false end
    w.Give(1)
    H.eq(w.Selected(), nil, "the marketplace off")
    w.FM.MarketEnabled = on
    w.Give(1)
    H.same({ w.Selected(), w.Page(), w.FM.TableTabShown() }, { C, "ItemSellFrame", nil }, "a Blizzard page in front: selected, nothing opens")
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
    -- a Blizzard page left long ago, the AH closed and opened: never taken for ours
    w.Wait(1)
    w.Give(2)
    H.eq(w.Page(), "ItemSellFrame", "from Blizzard's own page")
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

-- ForeverFreeMarket's record of the last minutes at the Auction House (FRV-1042; core/Record.lua, ui/ah/Record.lua), the whole
-- AddOn at the test Auction House (tests/lib/test_ah.lua). Reading it outside the game: tests/tools/test_record.py.
-- Rules:
--   * One purchase, post or cancel is there in its order: the click with the button's label, the call with what it is about,
--     the throttle's events, the answer, every text of the tab
--   * A wait that ends without an answer of its own saves a record by itself, which the chat names; 3 a session
--   * 5 records of yours and 3 of its own are kept, all 8 under 500 KB; the newest lines stay
--   * Nothing is noted while the AH is closed, and nothing is saved before a record is

local H = require("harness")
local AH = require("test_ah")
local Sc = require("ah_scene")
local UI = require("ui_stubs")

local SWORD, LEATHER = 2488, 2318

local function World(options)
    local o = { seed = 1042, frame = 0.1, itemData = 1, settings = { undercutOnOpen = false } }
    for k, v in pairs(options or {}) do o[k] = v end
    local w = AH.New(o)
    w.env.IsShiftKeyDown = function() return false end
    w.List(SWORD, { { 500, 1, id = 11, bid = 400 }, { 520, 1, id = 12 } })
    w.OtherPosts(LEATHER, 205, 100)
    w.Give(LEATHER, 40)
    w.MyAuction(9101, 50000, 1)
    -- the newest record saved as /ffm record does: its lines without the time
    function w.Lines(note)
        w.FM.RecordCommand(note)
        local mine = w.FM.R().records.mine
        local lines = {}
        for line in (mine[#mine].lines .. "\n"):gmatch("([^\n]*)\n") do
            local at, text = line:match("^(%d+%.%d%d),(.*)$")
            H.eq(at ~= nil, true, "seconds to 10 ms, then the kind: " .. line)
            lines[#lines + 1] = text
        end
        return lines, mine[#mine]
    end
    function w.Show(item)
        H.eq(w.FM.BuyShowSelection("List", { { key = tostring(item), need = 1, upTo = 600 } }), true, "(shown)")
        w.Run(3)
        w.FM.BuyUpdateBar()
    end
    return w
end

-- The lines from the last one that starts with `from`
local function From(lines, from)
    for i = #lines, 1, -1 do
        if lines[i]:sub(1, #from) == from then return { unpack(lines, i) } end
    end
    error("no line " .. from .. " in\n" .. table.concat(lines, "\n"))
end

-- Whether each of `want` is there, each after the one before it
local function InOrder(lines, want)
    local i = 1
    for _, text in ipairs(want) do
        while lines[i] and lines[i] ~= text do i = i + 1 end
        if not lines[i] then error("not there, or not in its order: " .. text .. "\n" .. table.concat(lines, "\n"), 2) end
        i = i + 1
    end
end

local function Count(lines, text)
    local n = 0
    for _, line in ipairs(lines) do
        if line == text then n = n + 1 end
    end
    return n
end

H.test("record: a purchase: the click, its call, the throttle, the answer and what the bar said, in their order", function()
    local w = World()
    w.Open("buy")
    w.Run(6)
    w.Show(SWORD)
    Sc.PressBuy(w)
    w.Run(1)
    H.eq(w.FM.R().records, nil, "nothing is saved before a record is")
    local lines, record = w.Lines("  the sword ")
    InOrder(From(lines, "k,buy"), {
        "k,buy,LeftButton,1,2488,11,1,1,Buy 1", -- (throttle ready, the client knows the auction)
        "w,buy,begin,2488,11",
        "c,PlaceBid,11,500",
        "e,s",
        "s,buy.button,Buying...",
        "s,buy,Buying [Gladius]...",
        "o,gold,49999500",
        "e,AUCTION_HOUSE_PURCHASE_COMPLETED,11",
        "w,buy,bought,2488,11",
        "s,buy,Bought [Gladius] for 5s 0c.",
        "e,r",
        "e,y",
    })
    InOrder(lines, { "o,open", "o,show,buy", "c,SendSearchQuery,2488/22,1", "e,s", "e,ITEM_SEARCH_RESULTS_UPDATED,2488/22" })
    H.same({ record.n, record.note, record.v, record.t }, { 1, "the sword", w.FM.GetVersion(), w.FM.Now() }, "its head")
    H.eq(w.env.printed[#w.env.printed]:find("Record 1 saved. /reload, then name the number.", 1, true) ~= nil, true, "the chat names it")
end)

H.test("record: a post and a cancel", function()
    local w = World()
    w.Open("sell")
    w.Run(4)
    w.FM.SellSelect(tostring(LEATHER))
    H.eq(w.Until(function() return Sc.Sell(w).enabled end, 15), true, "(Post is on)")
    w.Click(Sc.Sell(w).post, "Post")
    w.Run(3)
    local lines = From(w.Lines(), "k,sell")
    InOrder(lines, { "k,sell,LeftButton,1,2318,,1,,Post", "c,PostCommodity,2318,3,40,204", "e,s", "w,post,begin,2318",
        "s,sell,Sent: 40 Light Leather at 2s 4c for 24h.", "w,post,posted,2318", "s,sell,Posted 40 Light Leather at 2s 4c for 24h." })
    local id = table.concat(lines, "\n"):match("e,AUCTION_HOUSE_AUCTION_CREATED,(%d+)")
    InOrder(lines, { "e,s", "e,AUCTION_HOUSE_AUCTION_CREATED," .. tostring(id), "e,r", "e,y" })
    w.Page("auctions")
    w.Run(3)
    for _, icon in ipairs(Sc.Icons(w)) do
        if icon.row.aid == w.FM.Enc(tonumber(id)) then w.Click(icon, "ban icon") end
    end
    w.Run(3)
    lines = w.Lines()
    InOrder(lines, { "o,hide,sell", "o,show,auctions" })
    InOrder(From(lines, "k,auctions"), { "k,auctions,LeftButton,1,2318," .. id .. ",1,,Cancel (icon)", "w,cancel,begin,2318," .. id,
        "c,CancelAuction," .. id, "e,s", "e,AUCTION_CANCELED," .. id, "w,cancel,cancelled,2318," .. id, "e,r", "e,y" })
    -- the chat's lines are there too
    w.FM.Print("|cFF33FF66Hello|r, " .. "|Hitem:1|h[Sword]|h")
    w.FM.PrintError("No")
    InOrder(w.Lines(), { "s,chat,[FFM] Record 2 saved. /reload, then name the number.", "s,chat,[FFM] Hello, [Sword]", "s,chat,[FFM] No" })
end)

H.test("record: the action key, a disabled button, a row, a listing line and Enter in the search are clicks too", function()
    local w = World()
    w.Open("buy")
    w.Run(6)
    local f = w.FM.AHPageView("buy").frame
    w.Click(f.buyBar.buy, "Buy") -- (no row yet: off)
    w.FM.RecordKey(f.buyBar.buy)
    w.FM.RecordKey({}) -- (a button that is not heard)
    w.Show(SWORD)
    w.FM.RecordRow("buy", "BUTTON1", { key = "2488" })
    w.FM.RecordRow("auctions", "BUTTON2", { key = "2318", aid = w.FM.Enc(5015) })
    w.FM.RecordRow("picks", "BUTTON1", { key = "1" }) -- (the marketplace's rows are none)
    w.FM.RecordLine(w.FM.buyState.lines[1], "LeftButton")
    w.Click(f.buyControls.searchButton, "Search")
    f.search:SetText("gladius")
    w.Safe("Enter", UI.Fire, f.search, "OnEnterPressed")
    local clicks = {}
    for _, line in ipairs(w.Lines()) do
        if line:sub(1, 2) == "k," then clicks[#clicks + 1] = line:gsub("^(k,[^,]*,[^,]*,[^,]*,[^,]*,[^,]*),[^,]*", "%1,-") end
    end
    H.same(clicks, { "k,buy,LeftButton,0,,,-,,Buy", "k,buy,key,1,,,-,,Buy", "k,buy,BUTTON1,1,2488,,-,,a row", "k,auctions,BUTTON2,1,2318,5015,-,,a row",
        "k,buy,LeftButton,1,2488,11,-,,a listing at 5s 0c", "k,buy,LeftButton,1,,,-,,Search", "k,buy,enter,1,,,-,,Search" }, "the clicks")
end)

H.test("record: a purchase without an answer saves one by itself, named in the chat; 3 a session, apart from yours", function()
    local w = World()
    w.Open("buy")
    w.Run(6)
    w.Show(SWORD)
    w.nextLost.bid = true
    Sc.PressBuy(w)
    H.eq(w.Until(function() return w.FM.R().records ~= nil end, 40), true, "saved by itself")
    local auto = w.FM.R().records.auto
    H.same({ #auto, auto[1].n, auto[1].note, w.FM.R().records.mine }, { 1, 1, "buy: noanswer" }, "its slot and its note")
    H.eq(w.env.printed[#w.env.printed]:find("The AH gave no answer to a click: record 1 saved", 1, true) ~= nil, true, "the chat")
    H.eq(auto[1].lines:find("k,buy,LeftButton,1,2488,11,1,1,Buy 1", 1, true) ~= nil and auto[1].lines:find("w,buy,noanswer,2488,11", 1, true) ~= nil, true, "from the click to the wait's end")
    H.eq(auto[1].lines:match("w,buy,noanswer[^\n]*\n(.*)$"):find("s,buy,", 1, true) ~= nil, true, "and what the bar said to it")
    -- two in one second are one record, the 4th of a session none
    w.FM.RecordWait("post", "still", "1")
    w.FM.RecordWait("cancel", "noanswer", "1", 5)
    w.Run(2)
    H.eq(#auto, 2, "one for both")
    w.FM.RecordWait("cancel", "cancelled", "1", 5)
    w.FM.RecordWait("buy", "refused", "1", 5, 3)
    w.Run(2)
    H.eq(#auto, 2, "an answer saves none")
    for _ = 1, 3 do
        w.FM.RecordWait("buy", "nottaken", "1", 5)
        w.Run(2)
    end
    H.eq(#auto, 3, "3 a session")
    for _ = 1, 7 do w.FM.RecordCommand("") end
    local r = w.FM.R().records
    H.same({ #r.mine, r.mine[1].n, r.mine[5].n, r.mine[5].note, #r.auto, r.auto[1].n }, { 5, 6, 10, nil, 3, 1 }, "your last 5, its own untouched")
end)

H.test("record: nothing while the AH is closed; the last visit can still be saved", function()
    local w = World()
    w.Run(3)
    w.FM.Print("Hello")
    w.FM.RecordCommand("x")
    H.eq(w.FM.R().records, nil, "nothing to save")
    H.eq(w.env.printed[#w.env.printed]:find("Nothing to save yet", 1, true) ~= nil, true, "and the chat says so")
    w.Open("buy")
    w.Run(2)
    w.Close()
    local before = #w.Lines()
    w.FM.Print("Hello")
    w.Fire("PLAYER_MONEY")
    w.Fire("BAG_UPDATE_DELAYED")
    w.Fire("PLAYER_REGEN_DISABLED")
    w.Fire("AUCTION_HOUSE_SHOW_ERROR", 3)
    w.Fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
    w.FM.RecordSaid("buy", "Text")
    w.FM.RecordCall(nil, "PlaceBid", 1, 2)
    w.FM.RecordClick("buy", "Buy", true, "LeftButton")
    w.FM.RecordWait("buy", "noanswer", "1", 1)
    w.Run(3)
    local lines = w.Lines()
    H.same({ #lines, lines[#lines], w.FM.R().records.auto }, { before, "o,closed" }, "nothing was added")
end)

H.test("record: the newest lines stay, and 8 full records are under 500 KB", function()
    local w = World()
    w.Open("buy")
    for i = 1, 2000 do w.FM.RecordCall(nil, "PlaceBid", i, 2) end
    local lines = w.Lines()
    H.same({ #lines, lines[1], lines[800] }, { 800, "c,PlaceBid,1201,2", "c,PlaceBid,2000,2" }, "the last 800")
    for i = 1, 2000 do w.FM.RecordSaid("buy", string.rep("long text ", 30) .. i % 7) end
    for i = 1, 2000 do w.FM.RecordChat(i .. string.rep(" long text", 30)) end
    for _ = 1, 5 do w.Lines(string.rep("note", 100)) end
    for _ = 1, 3 do w.FM.RecordSave("auto", "auto") end
    local bytes, r = 0, w.FM.R().records
    for _, list in ipairs({ r.mine, r.auto }) do
        for _, record in ipairs(list) do
            bytes = bytes + #record.lines + select(2, record.lines:gsub("\n", "")) + #record.note + 200
            H.eq(record.lines:find("^%d+%.%d%d,"), 1, "it starts with a whole line")
        end
    end
    H.eq(#r.mine + #r.auto, 8, "(8 records)")
    H.eq(bytes < 500000 and bytes > 300000, true, "bytes: " .. bytes)
end)

H.test("record: what a field holds: a secret value, item keys, a browse search, a list, an item in the bags", function()
    local w = World()
    w.Open("buy")
    local secret = {}
    local IsSecret = w.FM.IsSecret
    w.FM.IsSecret = function(v) return v == secret or IsSecret(v) end
    w.Fire("AUCTION_HOUSE_SHOW_ERROR", secret)
    w.FM.RecordSaid("buy", secret)
    w.FM.RecordCall(nil, "A", { itemID = 7, itemLevel = 0, itemSuffix = 0 }, { { sortOrder = 1 } }, true)
    w.FM.RecordCall(nil, "B", { itemID = 7, itemLevel = 20, itemSuffix = 1182 }, false, 1.5)
    w.FM.RecordCall(nil, "C", { itemID = secret }, nil, "a,b\nc", nil)
    w.FM.RecordCall(nil, "D", { searchString = "cloth", filters = {} })
    w.FM.RecordCall(nil, "E", { { itemID = 1 }, { itemID = 2 } })
    w.FM.RecordCall(nil, "F", w.env.ItemLocation:CreateFromBagAndSlot(0, 99), 5)
    local lines = w.Lines()
    InOrder(lines, { "e,AUCTION_HOUSE_SHOW_ERROR,secret", "c,A,7,1", "c,B,7/20:1182,0,1.5", "c,C,secret,,a;b c", "c,D,cloth", "c,E,#2", "c,F,?,5" })
    -- whether a value is secret is asked before it is compared, also with nil: here nil itself counts as hidden
    local Ask = w.FM.IsSecret
    w.FM.IsSecret = function(v) return v == nil or IsSecret(v) end
    w.FM.RecordCall(nil, "G", nil, 5)
    w.FM.RecordCall(nil, "H", {})
    w.FM.RecordCall(nil, "I", { {}, {} })
    w.FM.IsSecret = Ask
    InOrder(w.Lines(), { "c,G,secret,5", "c,H,secret/secret:secret", "c,I,secret/secret:secret" })
    -- a time that only counts is no new text, another text is
    for _, text in ipairs({ "Price checked 1 s ago.", "Price checked 2 s ago.", "At most 7 s.", "At most 6 s.", "Scan 3/12", "Scan 4/12", "Buy 1", "Buy 2" }) do
        w.FM.RecordSaid("sell", text)
    end
    local heard = {}
    for _, line in ipairs(w.Lines()) do heard[#heard + 1] = line:match("^s,sell,(.*)") end
    H.same(heard, { "Price checked 1 s ago.", "At most 7 s.", "Scan 3/12", "Buy 1", "Buy 2" }, "the texts")
end)

H.test("record: a call stands before the throttle events of its moment; a message that waited keeps its place", function()
    local w = World()
    w.Open("buy")
    w.Run(4)
    local FM, Fire = w.FM, w.Fire
    local SENT, QUEUED, READY = "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY"
    local function Now(fn)
        FM.RecordChat("mark")
        fn()
        local lines = From(w.Lines(), "s,chat,mark")
        return table.concat(lines, " ", 2)
    end
    H.eq(Now(function() Fire(SENT) FM.RecordSaid("x", "a text") FM.RecordCall(nil, "A") Fire(QUEUED) FM.RecordCall(nil, "B") end),
        "c,A e,s s,x,a text c,B e,q", "each call before its own")
    H.eq(Now(function() Fire(SENT) FM.RecordClick("buy", "Buy", true, "LeftButton") Fire(QUEUED) FM.RecordCall(nil, "C") end):gsub("k,[^ ]*", "k"),
        "e,s k c,C e,q", "not before the click")
    H.eq(Now(function() Fire(SENT) Fire(READY) FM.RecordCall(nil, "D") end), "e,s e,y c,D", "not before a message that waited")
    H.eq(Now(function() Fire(SENT) w.Run(0.1) FM.RecordCall(nil, "E") end):gsub(" [oes],[^ c]+%f[ ]", ""):find("^e,s.* c,E$") ~= nil, true, "not before one of an earlier moment")
    -- a deep scan's list loading: one line a second with how many came
    local lines = Now(function() for _ = 1, 300 do Fire("REPLICATE_ITEM_LIST_UPDATE") end end)
    H.eq(lines, "e,REPLICATE_ITEM_LIST_UPDATE,x300", "300 on one line")
end)

H.test("record: the red dot of each page saves one; the page's last line ends left of it", function()
    local w = World({ geometry = true })
    w.Open("buy")
    w.Run(2)
    for i, id in ipairs({ "buy", "sell", "auctions" }) do
        w.Page(id)
        w.Run(1)
        local view = w.FM.AHPageView(id)
        w.Click(view.frame.record, "the red dot")
        H.eq(w.FM.R().records.n, i, id .. ": saved")
        local f, dot = view.frame, view.frame.record
        w.FM.TableUI.ShowFooter(view, string.rep("a long last line ", 30))
        H.eq(f.footer:GetRight() <= dot:GetLeft(), true, id .. ": the last line ends left of it")
        H.eq(dot:GetRight() < f:GetRight() and dot:GetBottom() > f:GetBottom(), true, id .. ": inside the page")
        for _, name in ipairs({ "buyBar", "sellPanel", "buyPanel" }) do
            H.eq(not f[name] or f[name]:GetBottom() >= dot:GetTop(), true, id .. ": under " .. name)
        end
    end
    -- /ffm record with a note, as typed
    w.FM.SLASH_SUBCOMMANDS.record.handler("record", "the note", "The Note")
    local mine = w.FM.R().records.mine
    H.eq(mine[#mine].note, "The Note", "the command")
    H.eq(Count(w.Lines(), "o,show,sell"), 1, "a page's line once")
end)

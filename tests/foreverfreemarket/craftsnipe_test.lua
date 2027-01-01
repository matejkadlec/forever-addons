-- ForeverFreeMarket trade/AddPick.lua, ui/sniper/Amount.lua, ui/table/Actions.lua: Shift+click on a craft's row (FRV-1233),
-- the whole AddOn loaded as the client loads it on the shared test Auction House (tests/lib/test_ah.lua).
-- Rules:
--   * on Craft, Learn, Level up and an item of Items, Favorites, the Watchlist and Ignored whose best use is a craft the click
--     asks "Items to make"; Enter sends the materials for that many: the sniper's list is the one "Snipe materials..." makes
--     with the same number, each price raised by the price threshold of the tab clicked
--   * what you hold counts once, a vendor's material is sent only with "Add vendor items to sniper" (FRV-1319), one sold per auction never; the units add to what the
--     sniper has, Shift+right-click starts the counts again
--   * the box starts empty, on Level up with the stretch's number of items
--   * what you hold is one send's: a second one that shares a material buys its own, until the first is crafted, its snipe
--     removed or a day is over (the materials of a material crafted on the way: until that is crafted); what comes from a
--     vendor is named in the chat, and what a recipe still to learn takes (FRV-1305)
--   * nothing to send: the window stays and says why, the next number typed takes the line away
--   * empty, 0, Esc and the X add nothing; the number typed for one row never goes to the next one
--   * a recipe of Learn for the craft queue asks in the same window, also with the sniper off (FRV-1306)
--   * the choice "After adding an item without a plan to the sniper" does not count; with the sniper off nothing opens
-- What the window looks like is the in-game test's job.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("test_ah")
local F = require("fixtures")
require("ah_window") -- the window's templates and AH.New's files

local NOW_MINUTES = 400000
local LEATHER, SILK, THREAD, SWORD = "900", "901", "905", "2488"
local CLOAK, RECIPE = "801", "802" -- a craft you know, one to learn
local BOLT = "910" -- a material crafted on the way
local ITEMS = AH.Goods({ [900] = "Heavy Leather", [901] = "Silk Cloth", [905] = "Fine Thread", [910] = "Bolt of Silk" })
ITEMS[801] = { name = "Hillman's Cloak", stack = 1, vendor = 100, class = 4 }
ITEMS[802] = { name = "Hillman's Belt", stack = 1, vendor = 100, class = 4 }
ITEMS[803] = { name = "Elixir of Giant Growth", stack = 20, vendor = 100, class = 0 }
ITEMS[2488] = { name = "Gladius", stack = 1, vendor = 300, class = 2, gear = true, level = 22 }

local function Records()
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. F.Base36(NOW_MINUTES - i * 360)
        f[2], f[3] = F.Base36(10000), F.Base36(50)
        f[9] = F.Base36(360)
        f[10], f[11] = F.Base36(200), F.Base36(3)
        f[22] = F.Base36(200)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

-- Two leather at 10s, one silk at 5s and one thread from a vendor for an item that sells at 1g; more: another material
local function Craft(key, more)
    local parts = { { key = LEATHER, n = 2, unit = 1000, src = "ah" }, { key = SILK, n = 1, unit = 500, src = "ah" },
        { key = THREAD, n = 1, unit = 50, src = "vendor" }, more }
    return { key = key, craft = { makes = 1, prof = "lw", recipe = ITEMS[tonumber(key)].name, profName = "Leatherworking" },
        learned = true, sell = 10000, usual = 10000, cost = 2550, profit = 10000 * 0.95 - 2550, qty = 50, own = 0, sold12 = 102,
        parts = parts, mainKey = LEATHER, maxMat = 1500 }
end

-- At the AH with a plan; held: the units in your bags by item; more: a material of the cloak beside its three
local function World(held, more)
    local w = AH.New({ strict = true, frame = 0.1, money = 10000000, items = ITEMS, wholeSeconds = true }) -- 1000g
    local FM, env = w.FM, w.env
    held = held or {}
    FM.Owned = function(key) local n = held[key] or 0 return n, n, n, n end
    FM.VendorUnit = function(key) if key == THREAD then return 50, { where = "Drac Roughcut, Duskwood" } end return nil end
    FM.R().items[CLOAK], FM.R().items[RECIPE] = { d = Records() }, { d = Records() }
    FM.OnDeepScanSaved()
    w.Run()
    w.Open()
    FM.OpenTable("picks")
    w.Run()
    FM.EnsureTrade()
    w.Run()
    local out = FM.trade
    local learn = Craft(RECIPE)
    learn.learned = false
    learn.craft.skillNow, learn.craft.learn = 150, { { kind = "trainer", price = 50000, req = 100, where = "Trainer X, Orgrimmar" } }
    out.crafts, out.learn = { Craft(CLOAK, more), learn }, { learn }
    local ladders = { [LEATHER] = { { 1000, 20 }, { 1200, 100000 } }, [SILK] = { { 500, 100000 } }, [SWORD] = { { 3000, 50 } } }
    local view = { Get = function(key)
        if key == THREAD then return nil end
        return { ladder = ladders[key] or { { 10000, 50 } }, qty = 100000, own = 0 }
    end }
    FM.ComputePicks(out, { view = view, sources = { profs = {} }, now = env.clock, nowMinutes = NOW_MINUTES }, function() end)
    w.Run()
    out.pickAt, out.pickT = FM.Now(), out.t
    local PicksNow = FM.PicksNow
    FM.PicksNow = function(trade, v) return PicksNow(trade, v or view) end
    env.IsShiftKeyDown, env.IsControlKeyDown, env.IsAltKeyDown = function() return true end, function() return false end, function() return false end
    env.IsModifiedClick = function() return false end
    FM.GetSettings().snipeManual, FM.GetSettings().snipeManualAmount = true, 10000000
    FM.GetSettings().snipeVendor = false -- (on: the vendor items' own test, FRV-1319)

    w.rows = { latest = out.crafts[1], learn = learn,
        levelup = { key = CLOAK, src = out.crafts[1], crafts = 4, makes = 1 } }
    for _, tab in ipairs({ "favs", "watch", "ignored" }) do w.rows[tab] = { key = CLOAK, src = out.crafts[1], use = "latest" } end
    w.rows.database = { key = CLOAK }

    -- Shift+click (Shift+right-click) on a tab's row; the dialog, or nil when it did not open
    function w.Click(tab, button, row)
        FM.CloseTable()
        FM.OpenTable(tab)
        w.Run()
        FM.TableRowClick({ row = row or w.rows[tab] }, button or "LeftButton")
        return FM.SnipeAmountAsked() and env.ForeverMarketSnipeAmount or nil
    end
    function w.Enter(text)
        local d = env.ForeverMarketSnipeAmount
        if text then UI.Type(d.box, text) end
        UI.Fire(d.box, "OnEnterPressed")
        w.Run()
        return d
    end
    -- "Snipe materials..." of the row menu with that number, confirmed
    function w.Menu(key, from, n)
        FM.AddPickOpen(key, from, "snipe")
        w.Run()
        local d = env.ForeverMarketAddPick
        d.amount:SetText(tostring(n))
        UI.Fire(d.confirm, "OnClick")
        w.Run()
        return d
    end
    -- the sniper's list: "item:price:max units:bought"
    function w.List()
        local list = {}
        for _, key in ipairs({ LEATHER, SILK, THREAD, SWORD, CLOAK, RECIPE }) do
            local s = FM.IsSniped(key) and FM.SnipeSaved(key)
            if s then list[#list + 1] = table.concat({ key, s.p, tostring(s.n), s.got or 0 }, ":") end
        end
        return table.concat(list, " ")
    end
    -- the last chat line, plain; part: the last one with it
    function w.Said(part)
        for i = #env.printed, 1, -1 do
            local text = env.printed[i]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            if not part or text:find(part, 1, true) then return text end
        end
        return ""
    end
    return w
end

-- Every price threshold off or as installed (1%)
local function Threshold(w, on)
    w.FM.GetSettings().snipeThrGlobalPctOn = on
end

local function Has(text, part, what)
    H.eq(tostring(text):find(part, 1, true) ~= nil, true, what .. ": " .. tostring(text))
end

local TABS = { "latest", "learn", "levelup", "database", "favs", "watch", "ignored" }

H.test("craft snipe: Shift+click asks the items to make and sends what Snipe materials... sends, on every tab (FRV-1233)", function()
    for _, tab in ipairs(TABS) do
        local key, from = tab == "learn" and RECIPE or CLOAK, tab == "learn" and "learn" or "craft"
        for _, n in ipairs({ 1, 5 }) do
            local what = tab .. ", " .. n
            local menu = World({ [LEATHER] = 1 })
            menu.Menu(key, from, n)
            local expected = menu.List()
            H.eq(expected, LEATHER .. ":" .. 1000 .. ":" .. (2 * n - 1) .. ":0 " .. SILK .. ":500:" .. n .. ":0", what .. ": (the menu's)")
            local w = World({ [LEATHER] = 1 })
            Threshold(w, false)
            local d = w.Click(tab)
            H.same({ d ~= nil, d and d.label:GetText(), d and d.box:GetText() }, { true, "Items to make", tab == "levelup" and "4" or "" }, what .. ": it asks")
            Has(d.title:GetText(), ITEMS[tonumber(key)].name, what .. ": the item's name")
            H.eq(w.List(), "", what .. ": nothing sent yet")
            w.Enter(tostring(n))
            H.same({ d.shown, w.List() }, { false, expected }, what .. ": the menu's list")
        end
    end
end)

H.test("craft snipe: each price goes in with the threshold of the tab clicked, as on a flip (FRV-1233)", function()
    local w = World()
    w.Click("latest")
    w.Enter("2")
    H.eq(w.List(), LEATHER .. ":1010:4:0 " .. SILK .. ":505:2:0", "Craft: 1% more")
    w = World()
    local s = w.FM.GetSettings()
    s.snipeThrItemsGlobal, s.snipeThrItemsPctOn, s.snipeThrItemsAmountOn, s.snipeThrItemsAmount = false, false, true, 30
    w.Click("database")
    w.Enter("2")
    H.eq(w.List(), LEATHER .. ":1030:4:0 " .. SILK .. ":530:2:0", "Items' own: 30c more")
end)

H.test("craft snipe: the budget is judged with the prices sent (FRV-1233)", function()
    local w = World()
    w.FM.GetSettings().snipeManualAmount = 2 * 1000 + 500 -- one item without the threshold
    local d = w.Click("latest")
    w.Enter("1")
    H.same({ d.shown, w.List() }, { true, "" }, "1% more: over it, the window stays")
    Has(d.note:GetText(), "over the sniper's budget left today", "it says why")
    Threshold(w, false)
    w.Enter()
    H.same({ d.shown, w.List() }, { false, LEATHER .. ":1000:2:0 " .. SILK .. ":500:1:0" }, "without the threshold: Enter again sends them")
end)

H.test("craft snipe: a second click adds, Shift+right-click starts the counts again; the chat names the item (FRV-1233)", function()
    local w = World()
    Threshold(w, false)
    w.Click("latest")
    w.Enter("5")
    Has(w.Said("Sniping"), "Sniping 2 materials for 5 Hillman's Cloak: ", "the chat line")
    w.Click("latest")
    w.Enter("2")
    H.eq(w.List(), LEATHER .. ":1000:14:0 " .. SILK .. ":500:7:0", "2 more on top of 5")
    w.FM.SnipeSaved(LEATHER).got = 3
    w.Click("latest", "RightButton")
    w.Enter("3")
    H.eq(w.List(), LEATHER .. ":1000:6:0 " .. SILK .. ":500:3:0", "from 0 for 3")
    -- one material left to buy: still for so many items
    w = World({ [SILK] = 50 })
    Threshold(w, false)
    w.Click("latest")
    w.Enter("1")
    Has(w.Said("Sniping"), "Sniping 1 material for 1 Hillman's Cloak: 2 Heavy Leather", "one material")
    H.eq(w.List(), LEATHER .. ":1000:2:0", "the silk is yours")
end)

H.test("craft snipe: nothing to send: the window stays and says why, another number takes the line away (FRV-1233)", function()
    local w = World({ [LEATHER] = 10, [SILK] = 5, [THREAD] = 5 })
    Threshold(w, false)
    local d = w.Click("latest")
    local height = d.height
    w.Enter("5")
    H.same({ d.shown, w.List() }, { true, "" }, "every unit held: nothing sent")
    Has(d.note:GetText(), "Can't snipe: nothing left to buy: you hold every unit it needs.", "the menu dialog's words")
    H.eq(d.height > height, true, "room for the line")
    UI.Type(d.box, "6")
    H.same({ d.note:GetText(), d.height }, { "", height }, "typing: the line goes")
    w.Enter()
    H.same({ d.shown, w.List() }, { false, LEATHER .. ":1000:2:0 " .. SILK .. ":500:1:0" }, "6: one more item's")
end)

H.test("craft snipe: a craft of vendor materials alone says so, not that you hold them (FRV-1233)", function()
    local w = World()
    local row = w.rows.latest
    row.parts, row.mainKey, row.maxMat = { { key = THREAD, n = 3, unit = 50, src = "vendor" } }, nil, nil
    for _, tab in ipairs({ "latest", "favs" }) do
        w.Click(tab)
        local d = w.Enter("2")
        H.same({ d.shown, w.List() }, { true, "" }, tab .. ": nothing sent")
        Has(d.note:GetText(), "Can't snipe: nothing to buy at the AH: what it needs comes from a vendor or your bags.", tab)
    end
    w = World({ [LEATHER] = 10, [SILK] = 5 })
    w.Click("latest")
    Has(w.Enter("5").note:GetText(), "what it needs comes from a vendor or your bags.", "the AH's materials held, the thread not")
end)

H.test("craft snipe: a material sold per auction is never sent, one with nothing else says so (FRV-1233)", function()
    local w = World(nil, { key = SWORD, n = 1, unit = 3000, src = "ah" })
    Threshold(w, false)
    w.Click("latest")
    w.Enter("1")
    H.eq(w.List(), LEATHER .. ":1000:2:0 " .. SILK .. ":500:1:0", "the two stackable ones")
    w = World({ [LEATHER] = 2, [SILK] = 1 }, { key = SWORD, n = 1, unit = 3000, src = "ah" })
    local d = w.Click("latest")
    w.Enter("1")
    H.same({ d.shown, w.List() }, { true, "" }, "only it is missing: nothing sent")
    Has(d.note:GetText(), "sold per auction", "it says why")
end)

H.test("craft snipe: empty, 0, Esc and the X add nothing; a number typed never goes to the next row (FRV-1233)", function()
    local w = World()
    for _, how in ipairs({ "empty", "0", "Esc", "X" }) do
        local d = w.Click("latest")
        if how == "empty" then
            w.Enter()
        elseif how == "0" then
            w.Enter("0")
        else
            UI.Type(d.box, "5")
            if how == "Esc" then UI.Fire(d.box, "OnEscapePressed") else UI.Fire(d.CloseButton, "OnClick") end
        end
        H.same({ d.shown, w.List(), w.FM.SnipeAmountAsked() }, { false, "", nil }, how .. ": closed, nothing added")
    end
    -- 5 typed for the cloak, then the belt clicked
    local d = w.Click("latest")
    UI.Type(d.box, "5")
    w.Click("learn")
    H.same({ w.FM.SnipeAmountAsked().key, d.box:GetText() }, { RECIPE, "" }, "the belt's, an empty box")
    w.Enter()
    H.eq(w.List(), "", "Enter on it: nothing")
    -- the same window for a flip after a craft: its units
    w.Click("levelup")
    w.FM.GetSettings().snipeRequireUnits = true
    w.FM.SnipeAskAmount(SILK, 500, "add")
    H.same({ d.label:GetText(), d.box:GetText() }, { "Amount", "" }, "an item without a plan: its max units")
    w.Enter("7")
    H.eq(w.List(), SILK .. ":500:7:0", "seven of it, no materials")
end)

H.test("craft snipe: it asks whatever the choice for items without a plan is; the sniper off opens nothing (FRV-1233)", function()
    local w = World()
    w.FM.GetSettings().snipeNoPlan = "focus"
    H.eq(w.Click("latest") ~= nil, true, "it asks")
    UI.Fire(w.env.ForeverMarketSnipeAmount.box, "OnEscapePressed")
    w.FM.SetPartEnabled("sniper", false)
    H.eq(w.Click("latest"), nil, "the sniper off: no window")
    Has(w.Said(), "/ffm options", "the chat says where")
end)

H.test("craft snipe: a flip's click still sends its own units at once (FRV-1233)", function()
    local w = World()
    H.eq(w.Click("flips", nil, { key = SILK, kind = "under", units = 12, top = 500 }), nil, "no window")
    H.eq(w.List(), SILK .. ":505:12:0", "its twelve")
end)

H.test("craft snipe: the row tooltip says what the click does, on every list", function()
    local w = World()
    local FM, env = w.FM, w.env
    for tab, row in pairs(w.rows) do
        FM.CloseTable()
        FM.OpenTable(tab)
        w.Run()
        local lines = {}
        env.GameTooltip = setmetatable({ AddLine = function(_, text) lines[#lines + 1] = tostring(text) end },
            { __index = function() return function() end end })
        FM.TableRowHints(row)
        H.eq(table.concat(lines, "\n"):find("Shift+LMB: snipe its materials", 1, true) ~= nil, true, tab .. ": " .. table.concat(lines, " | "))
    end
end)

---------------------------------------------------------------- one send after another (FRV-1305)

H.test("craft snipe: two sends that share a material: what you hold is taken off once (FRV-1305)", function()
    local w = World({ [LEATHER] = 13, [SILK] = 3 })
    Threshold(w, false)
    w.Click("latest")
    w.Enter("5") -- 10 of 13 leather held, 2 silk missing
    H.eq(w.List(), SILK .. ":500:2:0", "5: the leather is yours")
    H.eq(w.Said("from a vendor"), "[FFM] Hillman's Cloak also needs from a vendor: 5 Fine Thread.", "the vendor's named")
    w.Click("learn")
    w.Enter("5") -- 10 more leather, 3 of yours left; 5 more silk, none left
    H.eq(w.List(), LEATHER .. ":1000:7:0 " .. SILK .. ":500:7:0", "5 of another craft: only the 3 left count")
    Has(w.Said("kept"), "Of what you hold, kept for what you sent before: 10 Heavy Leather, 3 Silk Cloth.", "the chat says so")
    H.eq(w.Said("Recipe:"), "[FFM] You have not learned it yet. Recipe: Trainer X, Orgrimmar, 5g 00s.", "and what the recipe takes")
    -- the menu's dialog counts the same
    w.FM.AddPickOpen(CLOAK, "craft", "snipe", 1)
    local d = w.env.ForeverMarketAddPick
    Has(d.lines[LEATHER].note:GetText(), "missing 2", "nothing of yours left")
    Has(d.lines[LEATHER].note:GetText(), "you have 13, 13 of them kept for what you sent before", "its line says why")
end)

H.test("craft snipe: a send ends once it is crafted, its snipe is removed, a day is over or the counts start again (FRV-1305)", function()
    local function Sent(n)
        local w = World({ [LEATHER] = 10 })
        Threshold(w, false)
        w.Click("latest")
        w.Enter(tostring(n or 5))
        return w, function() return (w.FM.SentKept() or {})[LEATHER] end
    end
    local w, Kept = Sent()
    H.eq(Kept(), 10, "5 cloaks take 10")
    local crafted = 2
    w.FM.CraftedSince = function() return crafted end
    H.eq(Kept(), 6, "2 crafted: 6 for the 3 left")
    crafted = 5
    H.eq(Kept(), nil, "all crafted")
    w.FM.CraftedSince = function() return 0 end
    w.env.clock = w.env.clock + 24 * 3600 + 1
    H.eq(Kept(), nil, "a day later")
    w, Kept = Sent(8)
    H.eq(Kept(), 16, "8 cloaks: 10 yours, 6 to buy")
    w.FM.SnipeRemove(LEATHER)
    H.eq(Kept(), nil, "the leather removed with 6 to buy: given up")
    w, Kept = Sent()
    w.Click("latest", "RightButton")
    w.Enter("3")
    H.eq(Kept(), 6, "Shift+right-click: only the 3 of now")
end)

H.test("craft snipe: a material crafted on the way frees its own materials once it is crafted (FRV-1305)", function()
    -- a cloak takes one silk and a bolt of two more; one craft makes that many bolts
    local function Sent(n, makes, bolts)
        local held = { [LEATHER] = 100, [SILK] = 40, [THREAD] = 100, [BOLT] = bolts }
        local w = World(held, { key = BOLT, n = 1, unit = 1000 / makes, src = "craft", makes = makes, parts = { { key = SILK, n = 2, unit = 500, src = "ah" } } })
        Threshold(w, false)
        local crafted = {}
        w.FM.CraftedSince = function(key) return crafted[key] or 0 end
        w.Click("latest")
        w.Enter(tostring(n))
        return w, held, crafted, function() local k = w.FM.SentKept() or {} return { k[BOLT], k[SILK] } end
    end
    local w, held, crafted, Kept = Sent(10, 1)
    H.same(Kept(), { 10, 30 }, "10 cloaks: 10 bolts, 10 silk and the bolts' 20")
    crafted[BOLT] = 4
    H.same(Kept(), { 10, 22 }, "4 bolts made: their 8 silk are in them, the bolts stay")
    crafted[CLOAK] = 4
    H.same(Kept(), { 6, 18 }, "and used in 4 cloaks: 6 bolts to make, 18 silk")
    crafted[CLOAK], crafted[BOLT] = 0, 10
    held[SILK], held[BOLT] = 20, 10
    H.same(Kept(), { 10, 10 }, "all bolts made: only the cloaks' own silk")
    w.Click("learn")
    w.Enter("12")
    H.eq(w.List(), SILK .. ":500:2:0", "12 of another craft: 10 of the 20 silk left are free")
    -- the oldest send takes the crafts first
    w, held, crafted, Kept = Sent(5, 1)
    w.Click("latest")
    w.Enter("5")
    crafted[BOLT] = 7
    H.same(Kept(), { 10, 16 }, "two sends of 5, 7 bolts made: 3 to make")
    -- two bolts a craft: 5 cloaks take 3 crafts, the sixth bolt is free
    w, held, crafted, Kept = Sent(5, 2)
    H.same(Kept(), { 5, 11 }, "3 crafts of bolts")
    crafted[BOLT] = 6
    H.same(Kept(), { 5, 5 }, "all made")
    crafted[BOLT], crafted[CLOAK] = 0, 2
    H.same(Kept(), { 3, 7 }, "2 cloaks of other bolts: 3 to make, 2 crafts of 2 silk each and the cloaks' 3")
    -- 4 bolts held, 6 to make: cloaks made of those you held free only their own silk
    w, held, crafted, Kept = Sent(10, 1, 4)
    H.same(Kept(), { 10, 22 }, "10 cloaks: the 6 bolts' 12 silk and the cloaks' 10")
    crafted[CLOAK] = 4
    H.same(Kept(), { 6, 18 }, "4 cloaks of the 4 bolts: all 6 bolts are still to make")
    crafted[BOLT] = 3
    H.same(Kept(), { 6, 12 }, "3 of them made")
    crafted[CLOAK], crafted[BOLT] = 8, 0
    H.same(Kept(), { 2, 6 }, "8 cloaks, no bolt made: the 2 left take 2")
    crafted[CLOAK] = 10
    H.same(Kept(), {}, "all cloaks made")
end)

H.test("craft snipe: a stretch you hold all of keeps it from the next one; another number in the window counts alone (FRV-1305)", function()
    local w = World({ [LEATHER] = 10, [SILK] = 5, [THREAD] = 5 })
    Threshold(w, false)
    w.Click("latest")
    w.Enter("5")
    local d = w.Enter("4")
    Has(d.note:GetText(), "you hold every unit it needs. What you hold of it is kept for these 4.", "the line says it")
    H.eq(w.FM.SentKept()[LEATHER], 8, "the 4 alone, not 9")
    w.Click("learn")
    w.Enter("2")
    H.eq(w.List(), LEATHER .. ":1000:2:0 " .. SILK .. ":500:1:0", "2 of another craft: 2 leather and 1 silk of yours were left")
end)

H.test("craft snipe: a Level up stretch out of reach sends its 160 for its route's character (FRV-1305)", function()
    local w = World({ [LEATHER] = 20 })
    Threshold(w, false)
    local later = Craft("803")
    later.learned = false
    later.craft.learned, later.craft.later, later.craft.skillNow, later.craft.profName = false, true, 58, "Alchemy"
    later.craft.learnAll = { { kind = "ah", key = "2555", req = 130 } }
    later.sell, later.usual, later.profit = 100, 100, 95 - 2550
    w.FM.trade.learn[2] = later
    local row = { key = "803", src = later, crafts = 160, makes = 1, levelUp = true, stretch = { from = 130, to = 200, craft = later.craft } }
    H.same({ w.FM.LevelUpCrafter(row) }, { w.FM.PlayerName(), "learn" }, "the route's character")
    local d = w.Click("levelup", nil, row)
    H.eq(d.box:GetText(), "160", "the stretch's items")
    w.Enter()
    H.same({ d.shown, w.List() }, { false, LEATHER .. ":1200:300:0 " .. SILK .. ":500:160:0" }, "all of them")
    H.eq(w.Said("Recipe:"), "[FFM] You can make it from Alchemy 130 (you have 58). Recipe: Pattern on the AH, 1g 00s.", "in orange: what it takes")
    Has(w.Said("loses"), "each one loses ", "the loss is said")
end)

H.test("craft snipe: the craft queue asks in the same window; nothing goes to the sniper (FRV-1306)", function()
    local w = World()
    local queued, why = {}, nil
    w.FM.GetSettings().sniperEnabled = false
    local function Ask()
        w.FM.QueueAskItems(CLOAK, function(n)
            if why then return false, why end
            queued[#queued + 1] = n
            return true
        end)
        return w.env.ForeverMarketSnipeAmount
    end
    local d = Ask()
    H.same({ d.shown, d.label:GetText(), d.box:GetText() }, { true, "Items to make", "" }, "an empty box")
    why = "Forever Craft Queue is off (/fcq on)"
    w.Enter("12")
    H.eq(d.shown, true, "refused: it stays")
    Has(d.note:GetText(), "Forever Craft Queue is off (/fcq on).", "and says why")
    why = nil
    w.Enter("12")
    H.same({ d.shown, queued, w.List() }, { false, { 12 }, "" }, "queued, the sniper as it was")
    Ask()
    w.Enter("0")
    H.eq(w.Said(), "[FFM] Nothing added to the craft queue: no amount for Hillman's Cloak.", "no number")
    H.eq(#queued, 1, "nothing more")
end)

H.test("craft snipe: with Add vendor items to sniper a vendor's material goes too, at its price and the addition (FRV-1319)", function()
    for _, how in ipairs({ "click", "menu" }) do
        local w = World({ [THREAD] = 2 })
        w.FM.GetSettings().snipeVendor = true
        w.FM.GetSettings().snipeThrGlobalPctOn = false
        if how == "click" then
            w.Click("latest")
            w.Enter("5")
        else
            w.Menu(CLOAK, "craft", 5)
        end
        H.eq(w.List(), LEATHER .. ":1000:10:0 " .. SILK .. ":500:5:0 " .. THREAD .. ":150:3:0", how .. ": 3 thread at 50c and 1s, 2 held")
        H.eq(w.Said("from a vendor"), "", how .. ": nothing left to name")
    end
    -- the AH's materials held: the thread alone is still something to send
    local w = World({ [LEATHER] = 50, [SILK] = 50 })
    w.FM.GetSettings().snipeVendor = true
    w.Click("latest")
    w.Enter("5")
    H.eq(w.List(), THREAD .. ":150:5:0", "the thread alone")
    -- not on the list of the selected ones: named, as before
    w = World()
    w.FM.GetSettings().snipeVendor, w.FM.GetSettings().snipeVendorOnly = true, true
    w.Click("latest")
    w.Enter("5")
    H.eq(w.Said("from a vendor"), "[FFM] Hillman's Cloak also needs from a vendor: 5 Fine Thread.", "named")
end)

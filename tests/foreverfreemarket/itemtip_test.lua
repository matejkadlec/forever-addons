-- ForeverFreeMarket ui/ah/ItemTip.lua: the item tooltips of Buying, Selling and Cancelling (FRV-938), with the AddOn's own files on the
-- stub of the Auction House window (tests/lib/ah_window.lua).
-- Rules:
--   * a row's and a listing's tooltip belongs to a frame on the window's right edge at the row's height ("ANCHOR_RIGHT", as
--     Blizzard's rows), never to the row, whatever its place in the list
--   * a row shows the item's own tooltip: its link, a variant by its bonus IDs or by the AH's key, else the item's ID; our lines
--     come under it without the name; an item the client cannot show leaves our lines with the name
--   * what a click does is listed only while Shift is held; Shift pressed or released draws the tooltip again
--   * when the item's data arrives the client draws its own lines anew: Pawn's and ours come again under them, once, for our
--     tooltips only (FM.ItemTooltip, ui/Tooltip.lua; the Upgrades rows and the buy window: upgradestab_, gearview_, upgradebuy_test)
--   * the worn item stands beside it when the client compares, asked again once the tooltip has all its lines
--   * a row frame the list keeps for another row: the tooltip under the pointer is the new row's, also at the edge (FRV-1219)
--   * the item from your bags the client pairs with a one-hander is hidden in this window, and the worn item takes its place;
--     never away from the Auction House, for another window's tooltip, for two worn items or on a secret answer
-- Whether the client draws it there and stays free of taint is in-game QA.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("ah_window")
local TestAH = require("test_ah")
local ItemTip = require("item_tooltip")

local ADDON = "addons/ForeverFreeMarket"

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

-- The AddOn at the open Auction House; w.tip: what GameTooltip shows (owner, anchor, item, lines, shown)
local function World(pawn)
    local ah = TestAH.With({}, { ui = true })
    local FM, env = ah.FM, ah.env
    local w = { FM = FM, env = env, shift = false, pawn = pawn }
    env.GetMoney = function() return 1000000 end
    env.InCombatLockdown = function() return false end
    env.IsControlKeyDown, env.IsAltKeyDown = function() return false end, function() return false end
    env.IsShiftKeyDown = function() return w.shift end
    ItemTip.Install(env, w)
    for _, file in ipairs(AH.FILES) do
        local chunk = assert(loadfile(ADDON .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverFreeMarket", FM)
    end
    env.clock = FM.EPOCH + 400000 * 60
    env.FireEvent("ADDON_LOADED", "ForeverFreeMarket")
    env.FireEvent("PLAYER_LOGIN")
    FM.R().names = { ["2318"] = "Light Leather", ["4999"] = "Bandit Cloak" }
    w.ah = AH.Frame(env)
    env.FireEvent("AUCTION_HOUSE_SHOW")
    -- a row of a page's list under the pointer
    function w.Hover(id, row, top)
        FM.AHPageView(id).frame:Show()
        local button = env.CreateFrame("Button", nil, FM.AHPageView(id).frame)
        button.tableView, button.row = FM.AHPageView(id), row
        button.GetTop = function() return top or 300 end
        button.IsMouseMotionFocus = function() return true end
        w.button = button
        FM.TableUI.ShowRowTooltip(button)
        return button
    end
    function w.Shift(down)
        w.shift = down
        env.FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", down and 1 or 0)
    end
    function w.Has(text)
        for _, line in ipairs(w.tip.lines) do if line:find(text, 1, true) then return true end end
        return false
    end
    return w
end

local function Leather()
    return { id = "2318", key = "2318", name = "Light Leather", group = "watch", units = 5, held = 5, bank = 0, p = { ladder = {} }, listing = {}, duration = 2 }
end

H.test("item tooltip: a row of Buying shows the item at the window's right edge, not at the row", function()
    local w = World()
    w.ah.GetTop = function() return 420 end
    local button = w.Hover("buy", Leather(), 300)
    H.eq(w.tip.item, "item:2318", "the item's own tooltip")
    H.same({ w.tip.anchor, w.tip.owner == button, w.tip.shown }, { "ANCHOR_RIGHT", false, true }, "it belongs to the edge, not to the row")
    local point, to, toPoint, x, y = w.tip.owner:GetPoint(1)
    H.same({ point, to == w.ah, toPoint, x, y }, { "TOPRIGHT", true, "TOPRIGHT", 0, -120 }, "on the window's right edge at the row's height")
    local owner = w.tip.owner
    w.Hover("buy", Leather(), 200)
    H.same({ w.tip.owner == owner, (select(5, owner:GetPoint(1))) }, { true, -220 }, "a row further down: the same frame, lower")
    H.eq(w.Has("Light Leather"), false, "the name is the item tooltip's: not again in our lines")
end)

H.test("item tooltip: the three pages show it alike", function()
    local w = World()
    for _, id in ipairs({ "buy", "sell" }) do
        w.Hover(id, Leather())
        H.same({ w.tip.item, w.tip.anchor, w.tip.owner ~= w.button }, { "item:2318", "ANCHOR_RIGHT", true }, id)
    end
    w.Hover("auctions", { id = "a", key = "2318", state = "exp", expiredAt = w.env.clock, total = 1 })
    H.same({ w.tip.item, w.tip.anchor, w.tip.owner ~= w.button }, { "item:2318", "ANCHOR_RIGHT", true }, "auctions")
    H.eq(w.Has("Light Leather"), false, "auctions: the name once")
end)

H.test("item tooltip: a row frame of a page gets another row under the pointer: its tooltip follows (FRV-1219)", function()
    local w = World()
    local T = w.FM.TableUI
    for _, id in ipairs({ "buy", "sell" }) do
        local button = w.Hover(id, Leather())
        local other = w.env.CreateFrame("Button", nil, w.FM.AHPageView(id).frame) -- another row of the list
        other.tableView, other.row = button.tableView, Leather()
        other.GetTop = function() return 200 end
        local box = { ForEachFrame = function(_, fn) fn(other) fn(button) end }
        w.FM.TableTip(button, T.ShowRowTooltip, "hover")
        button.scripts.OnEnter(button)
        local cloak = Leather()
        cloak.id, cloak.key, cloak.name = "4999", "4999", "Bandit Cloak"
        button.row = cloak
        T.ListTipFollow(box)
        H.same({ w.tip.item, w.tip.owner ~= button, w.tip.shown }, { "item:4999", true, true }, id .. ": the new row's, still at the edge")
        w.env.GameTooltip:Hide()
        button.row = Leather()
        T.ListTipFollow(box)
        H.eq(w.tip.shown, nil, id .. ": none shown, none comes")
        -- a listing's tooltip stands at the edge: it is not the row's
        w.env.GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
        w.FM.AHItemTooltip(other, "item:1", function() end)
        H.eq(w.tip.owner ~= other, true, id .. ": the other frame's stands at the edge too")
        T.ListTipFollow(box)
        H.eq(w.tip.item, "item:1", id .. ": another frame's tooltip stays")
    end
    local a = { id = "a", key = "2318", state = "exp", expiredAt = w.env.clock, total = 1 }
    local button = w.Hover("auctions", a)
    w.FM.TableTip(button, T.ShowRowTooltip, "hover")
    button.scripts.OnEnter(button)
    button.row = { id = "b", key = "4999", state = "exp", expiredAt = w.env.clock, total = 1 }
    T.ListTipFollow({ ForEachFrame = function(_, fn) fn(button) end })
    H.eq(w.tip.item, "item:4999", "Cancelling: the new row's")
end)

H.test("item tooltip: a heading under the pointer becomes a row: the row's tooltip comes, and Shift finds it (FRV-1289)", function()
    local w = World()
    local T = w.FM.TableUI
    local button = w.Hover("buy", nil) -- (a group's title: no row, no tooltip)
    button.element = { text = "Watchlist" }
    w.FM.TableTip(button, T.ShowRowTooltip, "hover")
    local box = { ForEachFrame = function(_, fn) fn(button) end }
    button.scripts.OnEnter(button)
    T.ListTipFollow(box)
    H.eq(w.tip.shown, nil, "still a heading: none")
    button.row = Leather()
    T.ListTipFollow(box)
    H.same({ w.tip.item, w.tip.shown }, { "item:2318", true }, "the row's")
    w.env.GameTooltip:Hide()
    T.ListTipFollow(box)
    H.eq(w.tip.shown, nil, "a row whose tooltip is hidden: none comes")
    w.Shift(true)
    H.eq(w.tip.shown, true, "Shift finds the row")
    w.Shift(false)
    -- a row, a heading, and a row again
    button.row = nil
    T.ListTipFollow(box)
    H.eq(w.tip.shown, nil, "a heading again: the row's tooltip goes")
    button.row = Leather()
    T.ListTipFollow(box)
    H.eq(w.tip.shown, true, "and comes with the next row")
    -- the pointer left
    button.row = nil
    T.ListTipFollow(box)
    button.scripts.OnLeave(button)
    button.row = Leather()
    T.ListTipFollow(box)
    H.eq(w.tip.shown, nil, "the pointer is elsewhere: none")
end)

H.test("item tooltip: the item of a row: its link, its variant, the AH's key of a variant, else its ID", function()
    local w = World()
    local FM = w.FM
    H.eq(FM.AHRowItem({ key = "4999", link = "|Hitem:4999|h[Bandit Cloak]|h", bonus = "6654" }), "|Hitem:4999|h[Bandit Cloak]|h", "a held item's link")
    H.eq(FM.AHRowItem({ key = "4999", bonus = "1721.6654" }), FM.GearLink("4999", ":2:1721:6654"), "a variant: its bonus IDs")
    H.eq(FM.AHRowItem({ key = "4999", bonus = "" }), "item:4999", "without a suffix")
    H.eq(FM.AHRowItem({ key = "4999", bonus = "s61" }), "item:4999", "a stand-in of a key not seen: the item")
    local key = { itemID = 4999, itemLevel = 20, itemSuffix = 61, battlePetSpeciesID = 0 }
    FM.LearnVariantKey(key)
    H.same(FM.AHRowItem({ key = "4999", bonus = "s61" }), key, "a stand-in: the AH's own key")
    H.same({ FM.AHRowItem(nil), FM.AHRowItem({ key = "x" }) }, {}, "none")
    FM.AHItemTooltip(w.env.CreateFrame("Button"), key, function() end)
    H.eq(w.tip.item, "4999/20/61/0", "shown by its key, as Blizzard's list does")
end)

H.test("item tooltip: an item the client cannot show leaves our lines, with the name", function()
    local w = World()
    w.unknown = true
    w.Hover("buy", Leather())
    H.same({ w.tip.item, w.tip.lines[1], w.tip.shown }, { nil, "Light Leather", true }, "our lines alone")
    w.unknown = "hides"
    w.Hover("buy", Leather())
    H.same({ w.tip.item, w.tip.lines[1], w.tip.shown, w.tip.anchor }, { nil, "Light Leather", true, "ANCHOR_RIGHT" }, "one it has no data of and hides")
end)

H.test("item tooltip: the item's data arrives while it shows: Pawn's lines and ours come again under it, once", function()
    local w = World(true)
    local tip = w.env.GameTooltip
    w.Hover("buy", Leather())
    local before = #w.tip.lines
    H.same({ before > 2, w.tip.lines[1], w.tip.lines[2] }, { true, "(item)", "Pawn: SetHyperlink item:2318" }, "the item, Pawn's line, ours")
    local ours = w.tip.lines[3]
    tip:RefreshData()
    H.same({ #w.tip.lines, w.tip.lines[1], w.tip.lines[2], w.tip.lines[3] },
        { before, "(the item's data)", "Pawn: SetHyperlink item:2318", ours }, "under the item's new ones")
    tip:RefreshData()
    H.same({ #w.tip.lines, w.asked }, { before, 1 }, "a second time: not twice, and the client is not asked for the item again")
    -- a variant shown by the AH's key
    local key = { itemID = 4999, itemLevel = 20, itemSuffix = 61 }
    local row = w.env.CreateFrame("Button")
    w.FM.AHItemTooltip(row, key, function() tip:AddLine("ours") end)
    H.same(w.tip.lines, { "(item)", "Pawn: SetItemKey 4999", "ours" }, "by its key")
    tip:RefreshData()
    H.same(w.tip.lines, { "(the item's data)", "Pawn: SetItemKey 4999", "ours" }, "by its key, after the data")
end)

H.test("item tooltip: no line of ours in a tooltip that is not ours any more, nor without an item", function()
    local w = World(true)
    local tip, frame = w.env.GameTooltip, w.env.CreateFrame("Button")
    w.Hover("buy", Leather())
    local edge = w.tip.owner
    tip:SetOwner(frame, "ANCHOR_RIGHT")
    tip:SetHyperlink("item:1")
    tip:RefreshData()
    H.same(w.tip.lines, { "(the item's data)" }, "another frame's item")
    -- the same frame, another content, and ours is over for good
    w.Hover("buy", Leather())
    local info = w.tip.info
    tip:SetOwner(edge, "ANCHOR_RIGHT")
    tip:SetHyperlink("item:1")
    tip:RefreshData()
    H.same(w.tip.lines, { "(the item's data)" }, "another item on the same frame")
    w.tip.info = info
    tip:RefreshData()
    H.same(w.tip.lines, { "(the item's data)" }, "ours ended there")
    -- lines without an item: the client has nothing to build again and keeps them
    w.Hover("buy", Leather())
    tip:SetOwner(edge, "ANCHOR_RIGHT")
    tip:AddLine("theirs")
    tip:Show()
    tip:RefreshData()
    H.same(w.tip.lines, { "theirs" }, "a text on the same frame")
    -- hidden meanwhile
    w.Hover("buy", Leather())
    w.tip.shown = false
    tip:RefreshData()
    H.same(w.tip.lines, { "(the item's data)" }, "a hidden one")
    w.unknown = true
    w.Hover("buy", Leather())
    local before = #w.tip.lines
    tip:RefreshData()
    H.eq(#w.tip.lines, before, "no item over our lines: they stay, once")
end)

H.test("item tooltip: the clicks of a row are listed only while Shift is held; Shift draws it again", function()
    local w = World()
    for id, row in pairs({ buy = Leather(), sell = Leather(), auctions = { id = "a", key = "2318", state = "exp", expiredAt = w.env.clock, total = 1 } }) do
        for _, setting in ipairs({ true, false }) do
            w.FM.GetSettings().tableShiftTips = setting -- the buttons' tooltips on hover change nothing here (FRV-948)
            w.Hover(id, row)
            H.same({ w.Has("Hold Shift to show details"), w.Has("RMB") }, { true, false }, id .. ": the line about Shift alone")
            w.Shift(true)
            H.same({ w.Has("Hold Shift"), w.Has("RMB") }, { false, true }, id .. ": the clicks in its place")
            w.Shift(false)
        end
    end
    w.FM.GetSettings().tableShiftTips, w.compared = true, 0
    w.Hover("sell", Leather())
    H.eq(w.Has("RMB"), false, "no click hints on hover")
    H.eq(w.compared, 0, "nor the worn item")
    w.Shift(true)
    H.eq(w.Has("RMB"), true, "Shift pressed: the hints")
    H.eq(w.compared, 1, "and the worn item, asked for once the tooltip has all its lines")
    w.Shift(false)
    H.same({ w.Has("RMB"), w.compared, w.tip.shown }, { false, 1, true }, "Shift released: without them again")
    w.FM.GetSettings().rowTipShiftFull = false
    w.Shift(true)
    H.eq(w.Has("RMB"), true, "also with \"Show full tooltip while holding Shift\" off")
end)

H.test("item tooltip: a listing shows its auction's item, else the row's; what a click does with Shift, what it is always", function()
    local w = World()
    local FM, env = w.FM, w.env
    local panel = FM.ListingsPanel(env.CreateFrame("Frame", nil, env.UIParent), { x = 0, top = 0, bottom = -100, w = 300 }, { cols = { 4, 84, 122, 190 },
        takes = { level = true }, Click = function() end, Tip = FM.BuyLineTip, Item = function() return "item:2318" end, refreshTip = "", Refresh = function() end })
    panel:Show()
    local function Line(line)
        FM.ListingsShow(panel, { key = "2318", name = "Light Leather", heads = {}, lines = { line }, sig = line })
        panel.box.rows[1].IsMouseOver = function() return true end
        UI.Fire(panel.box.rows[1], "OnEnter")
        return w.tip
    end
    H.same({ Line({ state = "level", unit = 100, qty = 5, upto = 5 }).item, #w.tip.lines, w.tip.anchor }, { "item:2318", 1, "ANCHOR_RIGHT" },
        "a price level: the item alone, at the same place")
    w.Shift(true)
    H.eq(#w.tip.lines > 1, true, "Shift: what a click does")
    w.Shift(false)
    H.eq(#w.tip.lines, 1, "released: the item alone again")
    H.same({ Line({ state = "own", unit = 100, qty = 5 }).item, w.tip.lines[2] }, { "item:2318", "Your own auction." }, "your own: said without Shift")
    H.eq(Line({ state = "gone", unit = 100, qty = 1, link = "|Hitem:4999|h[Bandit Cloak]|h" }).item, "|Hitem:4999|h[Bandit Cloak]|h", "an auction's own link")
    H.same({ Line({ state = "others", n = 3 }).item, #w.tip.lines }, { nil, 1 }, "other variants: no item, only what they are")
end)

-- A tooltip with its two compared items as TooltipComparisonManager keeps them: left and width in px on a screen of screen px
local function Compared(w, method, left, width, screen)
    w.env.Enum = w.env.Enum or {}
    w.env.Enum.TooltipComparisonMethod = { Single = 0, WithBothHands = 1, WithBagMainHandItem = 2, WithBagOffHandItem = 3 }
    w.env.GetScreenWidth = function() return screen end
    local function Shopping(shown)
        local t = { shown = shown }
        function t:Hide() self.shown = false end
        function t.GetWidth() return 200 end
        function t:ClearAllPoints() self.at = nil end
        function t:SetPoint(...) self.at = { ... } end
        return t
    end
    local tooltip = { shoppingTooltips = { Shopping(true), Shopping(true) }, offset = -70 }
    function tooltip.GetOwner() return w.owner end
    function tooltip.GetAnchorType() return "ANCHOR_RIGHT" end
    function tooltip:SetAnchorType(_, x) self.offset = x end
    function tooltip:GetLeft() return left + self.offset end
    function tooltip:GetRight() return left + width + self.offset end
    local manager = { tooltip = tooltip, anchorFrame = tooltip, compareInfo = { method = method } }
    w.FM.AHHidePaired(manager, true, true)
    return tooltip, tooltip.shoppingTooltips[1], tooltip.shoppingTooltips[2]
end

H.test("item tooltip: the item from your bags that the client pairs with a one-hander is hidden, the worn one takes its place", function()
    local w = World()
    w.owner = w.env.CreateFrame("Button", nil, w.env.CreateFrame("Frame", nil, w.ah))
    for method = 2, 3 do
        local tooltip, worn, paired = Compared(w, method, 800, 300, 1920)
        H.same({ paired.shown, worn.shown, tooltip.offset }, { false, true, 0 }, "hidden; not moved for a second item")
        H.same({ worn.at[1], worn.at[2] == tooltip, worn.at[3] }, { "TOPLEFT", true, "TOPRIGHT" }, "the worn item right of it")
    end
    local tooltip, worn = Compared(w, 2, 800, 300, 1200)
    H.same({ worn.at[1], worn.at[3], tooltip.offset }, { "TOPRIGHT", "TOPLEFT", 0 }, "no room on the right: left of it, by the client's own rule")
    tooltip, worn = Compared(w, 2, 100, 300, 580)
    H.same({ worn.at[1], worn.at[3], tooltip.offset }, { "TOPLEFT", "TOPRIGHT", -20 }, "more room on the right, not enough: moved by what is missing")
end)

H.test("item tooltip: two worn items, another window's tooltip and the rest of the game stay as they are", function()
    local w = World()
    w.owner = w.env.CreateFrame("Button", nil, w.ah)
    local function Paired(method) return (select(3, Compared(w, method, 800, 300, 1920))).shown end
    H.same({ Paired(0), Paired(1) }, { true, true }, "two rings, a two-hander against both hands: all worn")
    w.owner = w.env.CreateFrame("Button", nil, w.env.UIParent)
    H.eq(Paired(2), true, "a bag's tooltip")
    w.owner = nil
    H.eq(Paired(2), true, "one without an owner")
    w.owner = w.env.CreateFrame("Button", nil, w.ah)
    w.FM.IsSecret = function(v) return v == 2 end
    H.eq(Paired(2), true, "a secret answer")
    w.FM.IsSecret = function() return false end
    H.eq(Paired(2), false, "(in the window)")
    w.env.FireEvent("AUCTION_HOUSE_CLOSED")
    H.eq(Paired(2), true, "away from the Auction House")
end)

-- ForeverFreeMarket's Selling and its own list of removed items (FRV-1342; ui/sell/Clicks.lua, ui/table/Rows.lua), the whole
-- AddOn at the test Auction House (tests/lib/test_ah.lua). Rules:
--   * an item on your Ignored list stays on Selling; one removed from Selling stays on every other tab
--   * "Remove from Selling tab" in a row's menu: the row goes, the next one is the bar's, the chat says how it comes back; a
--     variant goes with its item; new units of it do not bring it back, nor does a /reload
--   * the footer counts the rows the list hides, the button the items on it
--   * a right-click on a removed item in your bags opens Selling with its row; it stays until another row is selected, and its
--     menu brings the item back
--   * Selling never selects a removed item by itself, also not after a post
-- The list itself and its dialog: itemlists_test.lua.

local H = require("harness")
local AHW = require("ah_window")
local AH = require("test_ah")

local SWORD, CLOTH, BAG, LEATHER = 2488, 2589, 4499, 2318
local GORILLA, BOAR = 60, 61
local ITEMS = { [SWORD] = { name = "Gladius", stack = 1, vendor = 300, class = 2, gear = true, level = 22, variants = {
    [GORILLA] = { name = "Gladius of the Gorilla", bonus = 6660 }, [BOAR] = { name = "Gladius of the Boar", bonus = 6661 } } },
    [4306] = { name = "Silk Cloth", stack = 20, vendor = 100, class = 7 } }

local function Plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- 20 cloth, a bag, 5 leather and a sword of each variant in the bags (slots 1 to 5), Selling in front
local function World()
    local ah = AH.New({ seed = 1342, frame = 0.1, money = 10000000, strict = true, items = ITEMS, settings = { undercutOnOpen = false } })
    local FM, env = ah.FM, ah.env
    local w = { FM = FM, env = env, ah = ah, s = FM.GetSettings() }
    ah.Give(CLOTH, 20)
    ah.Give(BAG, 1)
    ah.Give(LEATHER, 5)
    ah.Give(SWORD, 1, { variant = GORILLA })
    ah.Give(SWORD, 1, { variant = BOAR })
    FM.R().last = { t = env.clock - 120, fp = {}, source = "fm" }
    ah.List(CLOTH, { { 100, 30 } })
    ah.List(BAG, { { 4000, 1 } })
    ah.List(LEATHER, { { 50, 10 } })
    env.GetMouseButtonClicked = function() return w.mouse end
    AHW.Frame(env).Give = function() end
    ah.Fire("ADDON_LOADED", "Blizzard_AuctionHouseUI")
    ah.Open()
    ah.Settle()
    FM.AHTabSelect("sell")
    ah.Run(1)
    function w.Wait(seconds)
        ah.Run(seconds or 1)
        FM.RefreshTable()
        ah.Run(0)
    end
    -- the items of Selling's rows, sorted: "2318 2488 2488 ..."
    function w.Rows(tab)
        local out = {}
        for _, row in ipairs(FM.TableRowsOf(tab or "sell", nil, FM.AHPageView("sell")) or {}) do out[#out + 1] = row.key end
        table.sort(out)
        return table.concat(out, " ")
    end
    function w.Row(key)
        for _, row in ipairs(FM.TableRowsOf("sell", nil, FM.AHPageView("sell"))) do if row.key == tostring(key) then return row end end
        return nil
    end
    -- the labels of a row's menu, and an entry clicked
    function w.Menu(key, click)
        local labels, entries = {}, {}
        env.MenuUtil = { CreateContextMenu = function(owner, generate)
            local root = setmetatable({ CreateButton = function(_, label, fn)
                labels[#labels + 1], entries[Plain(label)] = Plain(label), fn
                return setmetatable({}, { __index = function() return function() end end })
            end }, { __index = function() return function() end end })
            generate(owner, root)
        end }
        FM.TableRowClick({ row = w.Row(key), tableView = FM.AHPageView("sell") }, "RightButton")
        if click then
            entries[click]()
            w.Wait(0)
        end
        return labels
    end
    function w.RightClick(slot)
        w.mouse = "RightButton"
        env.AuctionHouseFrame:SetPostItem(env.ItemLocation:CreateFromBagAndSlot(0, slot))
        w.mouse = ""
        ah.Run(0)
    end
    function w.Selected() return FM.sellState.selected end
    function w.Footer() return Plain(FM.AHPageView("sell").frame.footer:GetText()) end
    return w, FM
end

local ALL = "2318 2488 2488 2589 4499"

H.test("Selling's list: every combination with Ignored, which hides nothing here; Items and the picks go by Ignored alone", function()
    for _, case in ipairs({ { false, false, true }, { true, false, true }, { false, true, false }, { true, true, false } }) do
        local w, FM = World()
        local what = "ignored " .. tostring(case[1]) .. ", removed " .. tostring(case[2])
        if case[1] then FM.SetExcluded(tostring(CLOTH), true) end
        if case[2] then FM.ItemListAdd("sell", tostring(CLOTH)) end
        H.eq(w.Row(CLOTH) ~= nil, case[3], what .. ": on Selling")
        H.eq(FM.IsExcluded(tostring(CLOTH)), case[1], what .. ": for every other tab")
    end
end)

H.test("Selling's list: Remove from Selling tab, the next row, the chat line, the footer, the button", function()
    local w, FM = World()
    H.eq(w.Rows(), ALL, "all five")
    w.Wait(0)
    H.eq(w.Footer():find("ignored", 1, true), nil, w.Footer())
    FM.SellSelect(tostring(CLOTH))
    w.Wait(2)
    local labels = w.Menu(CLOTH)
    local at
    for i, label in ipairs(labels) do if label == "Show on Buying tab" then at = i end end
    H.eq(at and labels[at + 1], "Remove from Selling tab", "right after Show on Buying tab: " .. table.concat(labels, ", "))
    w.env.printed = {}
    w.Menu(CLOTH, "Remove from Selling tab")
    H.eq(Plain(w.env.printed[1]), "[FFM] Linen Cloth removed from Selling. Show ignored brings it back.", "the chat")
    H.eq(w.Rows(), "2318 2488 2488 4499", "gone")
    H.eq(w.Selected() ~= nil and w.Selected() ~= tostring(CLOTH), true, "the next row is the bar's: " .. tostring(w.Selected()))
    H.eq(w.Footer():find("4 items  ·  1 ignored", 1, true) ~= nil, true, w.Footer())
    H.eq(FM.sellState.ignored:GetText(), "Show ignored (1)", "the button")
    -- a row that is not the bar's: the selection stays
    local was = w.Selected()
    local other = was == tostring(BAG) and LEATHER or BAG
    w.Menu(other, "Remove from Selling tab")
    H.eq(w.Selected(), was, "another row removed: the bar keeps its own")
    -- a variant goes with its item
    w.Menu(SWORD, "Remove from Selling tab")
    H.eq(w.Row(SWORD), nil, "both swords")
    H.eq(FM.sellState.ignored:GetText(), "Show ignored (3)", "3 items")
    -- more of it arrives; the saved list after a /reload
    w.ah.Give(CLOTH, 20)
    w.Wait(1)
    H.eq(w.Row(CLOTH), nil, "new units stay away")
    H.eq(w.env.ForeverMarketDB.settings.sellRemoved[tostring(CLOTH)], true, "saved")
    FM.ItemListRemove("sell", tostring(CLOTH))
    w.Wait(0)
    H.eq(w.Row(CLOTH) ~= nil, true, "off the list: back at once")
end)

H.test("Selling's list: an item added before you have it is not listed when it comes; a list that hides all says so", function()
    local w, FM = World()
    FM.ItemListImport("sell", { "4306", tostring(CLOTH), tostring(BAG), tostring(LEATHER), tostring(SWORD) })
    w.ah.Give(4306, 3)
    w.Wait(1)
    H.eq(w.Rows(), "", "nothing left")
    H.eq(w.Selected(), nil, "and nothing selected")
    H.eq(FM.sellState.ignored:GetText(), "Show ignored (5)", "the items on the list, held or not")
end)

H.test("Selling's list: a right-click in the bags opens a removed item's row until another is selected; Back to Selling tab", function()
    local w, FM = World()
    FM.ItemListAdd("sell", tostring(BAG))
    w.Wait(0)
    H.eq(w.Row(BAG), nil, "not listed")
    w.RightClick(2)
    w.Wait(4)
    H.same({ w.Selected(), w.Row(BAG) ~= nil }, { tostring(BAG), true }, "its row, selected")
    local foot = Plain(FM.sellState.panel.foot:GetText())
    H.eq(foot:find("On your ignored list of Selling", 1, true), 1, foot)
    FM.SellSelect(tostring(CLOTH))
    w.Wait(1)
    H.eq(w.Row(BAG), nil, "another row selected: it is gone again")
    w.RightClick(2)
    w.Wait(4)
    w.Menu(BAG, "Back to Selling tab")
    FM.SellSelect(tostring(CLOTH))
    w.Wait(0)
    H.eq(w.Row(BAG) ~= nil, true, "back for good")
end)

H.test("Selling's list: a post never goes on to a removed item, nor back to the one you opened", function()
    local w, FM = World()
    FM.ItemListImport("sell", { tostring(LEATHER), tostring(SWORD) })
    w.RightClick(3)
    w.Wait(6)
    H.eq(w.Selected(), tostring(LEATHER), "opened by hand")
    FM.sellState.form.units = 2 -- (3 of the 5 stay)
    w.ah.Click(FM.sellState.bar.post, "Post")
    w.Wait(3)
    H.eq(#w.ah.Calls("PostCommodity"), 1, "posted")
    H.eq(w.Selected() == tostring(CLOTH) or w.Selected() == tostring(BAG), true, "a row that is on Selling: " .. tostring(w.Selected()))
    H.eq(w.Row(LEATHER), nil, "the rest of it is off the tab again")
end)

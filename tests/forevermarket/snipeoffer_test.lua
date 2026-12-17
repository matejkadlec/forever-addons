-- ForeverMarket ui/table/*.lua: what the marketplace offers to snipe (FRV-192).
-- Rules:
--   * the sniper buys stackable items (commodities) only: an item sold per auction (FM.SnipeKind "item") is never
--     offered, in the row menu, the row tooltip's hints, Shift+click or Shift+right-click
--   * an item whose kind is not known yet ("unknown", the client is still loading it) stays offered: the sniper refuses
--     it safely
--   * a row with nothing left to snipe because of that: the menu shows "Add plan to sniper" disabled (a pick's entry
--     since FRV-383, always that label since FRV-405) with the tooltip "Sold per auction", the hint says it cannot add
--     the plan to the sniper, the clicks print one line and send nothing
--   * a pick with both kinds sends its stackable ones only, and its label counts only those
--   * FRV-506, with the real sniper: a row that sends no units (a pick without AH purchases) opens the Amount dialog and
--     adds nothing; a pick's purchases and a flip go with their units, no dialog
local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE }

-- The marketplace on Picks, kinds[key] = what FM.SnipeKind says of an item (default "commodity"); the sniper calls
-- are recorded in sent
local function Load(kinds)
    local FM, env = H.LoadAddon("addons/ForeverMarket", FILES)
    FM.InitializeSavedData()
    FM.trade = { picks = {} }
    FM.SnipeKind = function(key) return kinds[key] or "commodity" end
    -- what is still to buy of a pick: its left list when the test gives one, else its plan's purchases
    FM.PickBuysLeft = function(pick) return pick.left or pick.buys end
    local sent = {}
    FM.SnipeFromPlan = function(name, targets) sent[#sent + 1] = { plan = name, n = #targets } end
    FM.SnipeFromTable = function(key, price, units, mode) sent[#sent + 1] = { key = key, units = units, mode = mode } end
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    return FM, env, sent
end

local function Keys(list)
    local out = {}
    for i, t in ipairs(list or {}) do out[i] = { t.key, t.units } end
    return out
end

-- A flip pick of one item: buy 1 up to 60s
local function Flip(key)
    return { key = key, kind = "flip", buys = { { key = key, top = 6000, ah = 1 } }, mainKey = key, mainTop = 6000 }
end

-- The row menu's entries, by label (as pickamount_test.lua opens it)
local function MenuOf(FM, env, row)
    local entries = {}
    env.MenuUtil = { CreateContextMenu = function(owner, generate)
        local root = { CreateTitle = function() end }
        function root:CreateButton(label, fn)
            local e = { label = label, fn = fn, enabled = true }
            function e:SetEnabled(on) self.enabled = on end
            function e:SetTooltip(fn2) self.tooltip = fn2 end
            entries[#entries + 1] = e
            return e
        end
        generate(owner, root)
    end }
    env.IsShiftKeyDown = function() return false end
    FM.ShowPriceGraph = FM.ShowPriceGraph or function() end
    FM.IsFavorite = FM.IsFavorite or function() return false end
    FM.IsExcluded = FM.IsExcluded or function() return false end
    FM.TrackTarget = FM.TrackTarget or function() return nil end
    FM.TableRowClick({ row = row }, "RightButton")
    -- the labels without their color codes (FRV-383: "Add plan to sniper" is green)
    local labels, byLabel = {}, {}
    for i, e in ipairs(entries) do
        local plain = e.label:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        labels[i], byLabel[plain] = plain, e
    end
    return labels, byLabel
end

-- The row tooltip's hint lines at the AH
local function Hints(FM, env, row)
    local lines = {}
    env.GameTooltip = setmetatable({ AddLine = function(_, text) lines[#lines + 1] = text end },
        { __index = function() return function() end end })
    FM.ahOpen = true
    FM.TableRowHints(row)
    return lines
end

local function HasLine(lines, start)
    for _, text in ipairs(lines) do
        if type(text) == "string" and text:sub(1, #start) == start then return true end
    end
    return false
end

H.test("snipe offer: a flip of gear has no snipe target, it is sold per auction", function()
    local FM = Load({ ["105"] = "item" })
    local row = Flip("105")
    local list, of, trace, status = FM.TableSnipeTargets(row)
    H.same({ list, of == row, trace, status }, { nil, true, nil, "auction" }, "nothing to snipe, the row and why")
end)

H.test("snipe offer: a commodity flip and an item still loading are offered as before", function()
    local FM = Load({ ["106"] = "unknown" })
    H.same(Keys(FM.TableSnipeTargets(Flip("105"))), { { "105", 1 } }, "a commodity: its units")
    H.same(Keys(FM.TableSnipeTargets(Flip("106"))), { { "106", 1 } }, "kind not known yet: it stays, the sniper refuses it safely")
end)

H.test("snipe offer: a pick with a material sold per auction snipes the others only, its label counts those", function()
    local FM = Load({ ["950"] = "item" })
    local pick = { key = "100", kind = "craft", buys = { { key = "900", top = 1000, ah = 11 }, { key = "950", top = 5000, ah = 2 },
        { key = "901", top = 300, ah = 4 } } }
    local list, _, _, status = FM.TableSnipeTargets(pick)
    H.same(Keys(list), { { "900", 11 }, { "901", 4 } }, "the stackable ones")
    H.eq(status, nil, "all of them as planned: no \"left\"")
    H.eq(FM.TableSnipeLabel(list), "its 2 AH purchases", "the menu's label counts 2")
end)

H.test("snipe offer: a pick whose stackable purchases are bought and whose gear is left has nothing to snipe", function()
    local FM = Load({ ["950"] = "item" })
    local pick = { key = "100", kind = "craft", buys = { { key = "900", top = 1000, ah = 11 }, { key = "950", top = 5000, ah = 2 } },
        left = { { key = "900", top = 1000, ah = 0 }, { key = "950", top = 5000, ah = 2 } } }
    H.eq(select(4, FM.TableSnipeTargets(pick)), "auction", "what is left is sold per auction")
    pick.left = { { key = "900", top = 1000, ah = 0 }, { key = "950", top = 5000, ah = 0 } }
    H.eq(select(4, FM.TableSnipeTargets(pick)), "bought", "everything bought: \"bought\" as before")
end)

H.test("snipe offer: the row menu shows \"Add plan to sniper\" disabled with the tooltip \"Sold per auction\"", function()
    local FM, env = Load({ ["105"] = "item" })
    local labels, entry = MenuOf(FM, env, Flip("105"))
    local name = "Add plan to sniper"
    H.eq(entry[name] ~= nil, true, "the entry: " .. table.concat(labels, " | "))
    H.eq(entry[name].enabled, false, "disabled")
    local title
    env.GameTooltip_SetTitle = function(_, text) title = title or text end
    env.GameTooltip_AddNormalLine = function() end
    entry[name].tooltip({})
    H.eq(title, "Sold per auction", "its tooltip says why")
    for _, label in ipairs(labels) do
        H.eq(label:find("Add plan to sniper:", 1, true), nil, "no suffix on the label: " .. label)
    end
    -- a commodity flip keeps its entry, enabled
    labels, entry = MenuOf(FM, env, Flip("106"))
    H.eq(entry["Add plan to sniper"] ~= nil, true, "a commodity flip: Add plan to sniper: " .. table.concat(labels, " | "))
    H.eq(entry["Add plan to sniper"].enabled, true, "enabled")
end)

H.test("snipe offer: the hint says it cannot snipe; Shift+click and Shift+right-click print one line and send nothing", function()
    local FM, env, sent = Load({ ["105"] = "item" })
    local row = Flip("105")
    local lines = Hints(FM, env, row)
    H.eq(HasLine(lines, "Shift+Click: cannot add plan to sniper, sold per auction"), true, "the grey hint")
    H.eq(HasLine(lines, "Shift+Click: add plan to sniper,"), false, "no hint that would send it")
    H.eq(HasLine(lines, "Shift+Right-click"), false, "no Shift+right-click hint")
    env.IsShiftKeyDown = function() return true end
    local printed = #env.printed
    FM.TableRowClick({ row = row }, "LeftButton")
    FM.TableRowClick({ row = row }, "RightButton")
    H.eq(#sent, 0, "nothing sent to the sniper")
    H.eq(#env.printed, printed + 2, "one chat line per click")
    H.eq(env.printed[#env.printed]:find("sold per auction", 1, true) ~= nil, true, env.printed[#env.printed])
    -- a commodity flip still snipes on Shift+click, and its hint says so
    lines = Hints(FM, env, Flip("106"))
    H.eq(HasLine(lines, "Shift+Click: add plan to sniper (1 AH purchase)"), true, "the commodity's hint (FRV-547)")
    FM.TableRowClick({ row = Flip("106") }, "LeftButton")
    H.eq(#sent, 1, "the commodity is sent")
end)

-- FRV-506: the marketplace with the real sniper (scan/Sniper.lua), max units required by default
local function LoadWithSniper()
    local files = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "scan/SearchQueue.lua",
        "scan/Sniper.lua", "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua" }
    for _, file in ipairs(H.MARKET_TABLE) do files[#files + 1] = file end
    local FM, env = H.LoadAddon("addons/ForeverMarket", files)
    FM.InitializeSavedData()
    FM.trade = { picks = {} }
    FM.SnipeKind = function() return "commodity" end
    FM.PickBuysLeft = function(pick) return pick.left or pick.buys end
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    env.C_Item = { GetItemMaxStackSizeByID = function() return 20 end }
    local asked = {}
    FM.SnipeAskAmount = function(key, price, mode) asked[#asked + 1] = { key = key, price = price, mode = mode } end
    FM.ShowSnipe = function() end
    FM.ahOpen = true
    return FM, env, asked
end

H.test("snipe offer: Shift+click on a row that sends no units asks for max units; a pick's units go as before (FRV-506)", function()
    local FM, env, asked = LoadWithSniper()
    env.IsShiftKeyDown = function() return true end
    -- a pick without AH purchases (Stock): its item, no units
    local stock = { key = "100", kind = "stock", mainKey = "900", mainTop = 1000 }
    FM.TableRowClick({ row = stock }, "LeftButton")
    H.same(asked, { { key = "900", price = 1000, mode = "add" } }, "the Amount dialog asks at its price")
    H.eq(FM.IsSniped("900"), false, "nothing added")
    -- a pick with its AH purchases: their units, no dialog
    local craft = { key = "101", kind = "craft", buys = { { key = "901", top = 300, ah = 11 }, { key = "902", top = 500, ah = 4 } } }
    FM.TableRowClick({ row = craft }, "LeftButton")
    H.same({ #asked, FM.SnipeSaved("901").n, FM.SnipeSaved("902").n }, { 1, 11, 4 }, "each with its units")
    -- a commodity flip: its units
    FM.TableRowClick({ row = Flip("903") }, "LeftButton")
    H.same({ #asked, FM.SnipeSaved("903").n }, { 1, 1 }, "the flip's 1")
end)

-- ForeverFreeMarket ui/Filters.lua, ui/table/*.lua, the Auction House pages: the market table's tooltips show on hover (rows,
-- headers, the texts with numbers) or only while Shift is held (buttons, tabs, inputs, dropdowns, checkboxes) (FRV-155,
-- FRV-186, FRV-937).
-- Rules:
--   * every FM.TableTip / FM.TableTipHook call names its kind, "hover", "both" or "shift"; none is an error
--   * a "shift" tooltip shows only while Shift is held with the mouse over its element: hovering without Shift shows
--     nothing, Shift pressed over the element shows it at once, Shift released hides it, Shift held before the mouse
--     arrives shows it too; the mouse leaving hides it, and Shift after that shows nothing
--   * a "hover" tooltip shows on hover without Shift; Shift pressed or released over it neither hides nor rebuilds it;
--     a "both" tooltip shows on hover too and is built again when Shift is pressed or released (FRV-938)
--   * while an input of the table or of its filters dialog has the keyboard focus nothing shows, hover or Shift (Shift
--     types capitals there); an input of another window (the chat, the sniper's item box) does not hold them back
--   * another modifier key changes nothing; an element that went away under the mouse shows nothing
--   * with the setting off (tableShiftTips) every tooltip shows on plain hover, a focused input or not
--   * the elements of the window have their kind (read from the sources: the stubs cannot build the window)
--   * the setting is on for a new install (FRV-937); a saved choice stays
--   * every footer ends with the Shift hint, none with the setting off; it says only the state
--     (FRV-27): what a tab is and how its numbers are worked out is its tab button's tooltip
-- Whether the client sends MODIFIER_STATE_CHANGED like this is the in-game test's job.

local H = require("harness")

-- trade/picks/ before the table: the Picks tab exists only with it (FM.PICKS_READY)
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua",
    "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE, "ui/Filters.lua" }

-- saved: the saved settings (nil: the setting on)
local function Load(saved)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    env.ForeverMarketDB = { settings = saved or { tableShiftTips = true } }
    FM.InitializeSavedData()
    env.shift, env.focus = false, nil
    env.IsShiftKeyDown = function() return env.shift end
    env.GetCurrentKeyBoardFocus = function() return env.focus end
    -- the tooltip: who owns it, and that it was hidden
    local tip = { owner = nil }
    env.GameTooltip = setmetatable({
        SetOwner = function(_, owner) tip.owner = owner end,
        Hide = function() tip.owner = nil end,
        IsOwned = function(_, frame) return tip.owner == frame end,
    }, { __index = function() return function() end end })
    return FM, env, tip
end

-- An element of the window under the mouse, with the tooltip it shows; shown counts how often it was built. kind:
-- "shift" (a button, an input, a dropdown, a checkbox) unless "hover" (a row, a header) or "both" is given
local function Element(FM, env, hook, kind)
    local f = env.CreateFrame("Button")
    f.hooks, f.visible, f.over, f.shown = {}, true, true, 0
    function f:IsVisible() return self.visible end
    function f:IsMouseOver() return self.over end
    function f:HookScript(script, fn) self.hooks[script] = fn end
    local function Show(self)
        self.shown = self.shown + 1
        env.GameTooltip:SetOwner(self)
    end
    kind = kind or "shift"
    if hook then FM.TableTipHook(f, Show, kind) else FM.TableTip(f, Show, kind) end
    f.Enter = function() (hook and f.hooks or f.scripts).OnEnter(f) end
    f.Leave = function() (hook and f.hooks or f.scripts).OnLeave(f) end
    return f
end

-- An input inside the window of that name, some frames deep (the budget row's money boxes are)
local function InputIn(env, windowName)
    local function Frame(name, parent)
        local f = env.CreateFrame("Frame")
        function f:GetName() return name end
        function f:GetParent() return parent end
        return f
    end
    return Frame(nil, Frame(nil, Frame(windowName, Frame("UIParent"))))
end

-- Shift pressed or released: the key state and the client's event
local function Shift(env, down, key)
    env.shift = down
    env.FireEvent("MODIFIER_STATE_CHANGED", key or "LSHIFT", down and 1 or 0)
end

H.test("shift tooltips: a new install has the setting on (FRV-937), a saved choice stays either way", function()
    local FM = Load({})
    H.same({ FM.GetSettings().tableShiftTips, FM.TableTipsOnHover() }, { true, false }, "on by default")
    FM = Load({ tableShiftTips = true })
    H.same({ FM.GetSettings().tableShiftTips, FM.TableTipsOnHover() }, { true, false }, "a saved on stays on")
    FM = Load({ tableShiftTips = false })
    H.same({ FM.GetSettings().tableShiftTips, FM.TableTipsOnHover() }, { false, true }, "a saved off stays off: every tooltip on plain hover")
end)

H.test("shift tooltips: hovering an input shows nothing, Shift over it shows it at once, releasing hides it", function()
    local FM, env, tip = Load()
    local row = Element(FM, env)
    row.Enter()
    H.same({ row.shown, tip.owner }, { 0, nil }, "the mouse over it: no tooltip")
    Shift(env, true)
    H.same({ row.shown, tip.owner }, { 1, row }, "Shift pressed: the tooltip shows")
    Shift(env, false)
    H.eq(tip.owner, nil, "Shift released: it hides")
    Shift(env, true, "RSHIFT")
    H.same({ row.shown, tip.owner }, { 2, row }, "the right Shift key works the same")
end)

H.test("shift tooltips: Shift held before the mouse arrives shows it, the mouse leaving hides it for good", function()
    local FM, env, tip = Load()
    local a, b = Element(FM, env), Element(FM, env)
    Shift(env, true)
    H.eq(a.shown, 0, "Shift alone, the mouse over nothing: no tooltip")
    a.Enter()
    H.same({ a.shown, tip.owner }, { 1, a }, "moving onto an element with Shift held shows its tooltip")
    a.Leave()
    H.eq(tip.owner, nil, "the mouse leaving hides it")
    b.Enter()
    H.same({ b.shown, tip.owner }, { 1, b }, "the next element shows its own")
    b.Leave()
    Shift(env, false)
    Shift(env, true)
    H.same({ a.shown, b.shown, tip.owner }, { 1, 1, nil }, "Shift with the mouse over no element shows nothing")
end)

H.test("shift tooltips: while an input of the table has the keyboard focus nothing shows, Shift or not", function()
    local FM, env, tip = Load()
    local row = Element(FM, env)
    env.focus = InputIn(env, "ForeverMarketTable") -- typing in "Profit [10] %"
    row.Enter()
    Shift(env, true) -- a capital letter
    H.same({ row.shown, tip.owner }, { 0, nil }, "Shift in a focused box: no tooltip")
    Shift(env, false)
    env.shift = true
    row.Leave()
    row.Enter()
    H.eq(row.shown, 0, "moving onto another element with Shift held while typing: none either")
    env.focus = nil
    Shift(env, true)
    H.same({ row.shown, tip.owner }, { 1, row }, "the focus gone: Shift shows it again")
    Shift(env, false)
    env.focus = InputIn(env, "ForeverMarketFilters") -- a number box of the filters dialog
    Shift(env, true)
    H.same({ row.shown, tip.owner }, { 1, nil }, "an input of the filters dialog holds them back too")
    Shift(env, false)
    env.focus = InputIn(env, "ForeverMarketSnipe") -- the sniper's item box keeps the focus after adding an item
    Shift(env, true)
    H.same({ row.shown, tip.owner }, { 2, row }, "an input of another window does not")
end)

-- Review round 2: the focused frame can be another window's, whose answers may be secret values
H.test("shift tooltips: a focused frame of another window that answers with secret values is not one of ours", function()
    local FM, env, tip = Load()
    local SECRET = {}
    FM.IsSecret = function(value) return value == SECRET end -- the client's issecretvalue, which the stubs lack
    local row = Element(FM, env)
    row.Enter()
    local named = env.CreateFrame("Frame")
    function named:GetName() return SECRET end
    function named:GetParent() error("the parent of a frame with a secret name is not asked for") end
    env.focus = named
    Shift(env, true)
    H.same({ row.shown, tip.owner }, { 1, row }, "a secret name: not an input of the table, the tooltip shows")
    Shift(env, false)
    local guarded = env.CreateFrame("Frame")
    function guarded:IsForbidden() return SECRET end
    function guarded:GetName() error("a frame with a secret answer to IsForbidden is left alone") end
    env.focus = guarded
    Shift(env, true)
    H.same({ row.shown, tip.owner }, { 2, row }, "a secret answer to IsForbidden: the same")
    Shift(env, false)
    local child = env.CreateFrame("Frame")
    function child:GetName() return nil end
    function child:GetParent() return SECRET end
    env.focus = child
    Shift(env, true)
    H.same({ row.shown, tip.owner }, { 3, row }, "a secret parent: the same")
    Shift(env, false)
    env.focus = SECRET
    Shift(env, true)
    H.eq(row.shown, 4, "a secret focus itself: the same")
end)

H.test("shift tooltips: another modifier changes nothing, an element gone under the mouse shows nothing", function()
    local FM, env, tip = Load()
    local row = Element(FM, env)
    row.Enter()
    env.FireEvent("MODIFIER_STATE_CHANGED", "LCTRL", 1)
    env.FireEvent("MODIFIER_STATE_CHANGED", "LALT", 1)
    H.eq(row.shown, 0, "Ctrl and Alt: no tooltip")
    -- Alt pressed while Shift shows a tooltip does not hide it
    Shift(env, true)
    env.FireEvent("MODIFIER_STATE_CHANGED", "LALT", 1)
    H.eq(tip.owner, row, "Shift still held: it stays")
    Shift(env, false)
    row.visible = false -- its window closed with the mouse over it
    Shift(env, true)
    H.same({ row.shown, tip.owner }, { 1, nil }, "a hidden element: nothing")
    local other = Element(FM, env)
    Shift(env, false)
    other.Enter()
    other.over = false -- the mouse is elsewhere by now
    Shift(env, true)
    H.eq(other.shown, 0, "an element the mouse is no longer over: nothing")
end)

H.test("shift tooltips: a frame whose template has its own scripts is hooked, its scripts stay", function()
    local FM, env, tip = Load()
    local own = 0
    local search = Element(FM, env, true)
    search:SetScript("OnEnter", function() own = own + 1 end) -- the template's
    H.eq(type(search.hooks.OnEnter), "function", "hooked, not replaced")
    search.scripts.OnEnter(search)
    search.Enter()
    H.same({ own, search.shown }, { 1, 0 }, "the template's script runs, no tooltip without Shift")
    Shift(env, true)
    H.same({ search.shown, tip.owner }, { 1, search }, "Shift shows it")
    search.Leave()
    H.eq(tip.owner, nil, "leaving hides it")
end)

H.test("shift tooltips: with the setting off every tooltip shows on plain hover", function()
    local FM, env, tip = Load()
    FM.GetSettings().tableShiftTips = false
    H.eq(FM.TableTipsOnHover(), true, "on hover")
    local row = Element(FM, env)
    row.Enter()
    H.same({ row.shown, tip.owner }, { 1, row }, "hover shows it")
    Shift(env, true)
    Shift(env, false)
    H.same({ row.shown, tip.owner }, { 1, row }, "Shift neither builds it again nor hides it")
    row.Leave()
    env.focus = InputIn(env, "ForeverMarketTable")
    row.Enter()
    H.eq(row.shown, 2, "also while an input of the table has the focus, as before")
end)

local function Plain(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

H.test("shift tooltips: a row or a header shows on hover, Shift neither hides nor rebuilds it", function()
    local FM, env, tip = Load()
    local row = Element(FM, env, false, "hover")
    row.Enter()
    H.same({ row.shown, tip.owner }, { 1, row }, "the mouse over it: its tooltip, no Shift needed")
    Shift(env, true) -- Shift+click on a row snipes, on a header adds a sort level
    Shift(env, false)
    H.same({ row.shown, tip.owner }, { 1, row }, "Shift pressed and released: it stays as it was")
    row.Leave()
    H.eq(tip.owner, nil, "the mouse leaving hides it")
    local refresh = Element(FM, env, true, "hover") -- a template with its own scripts (Refresh)
    refresh.Enter()
    H.same({ refresh.shown, tip.owner }, { 1, refresh }, "hooked: the same")
end)

H.test("shift tooltips: a row's Amount input waits for Shift while the row around it shows on hover", function()
    local FM, env, tip = Load()
    local row = Element(FM, env, false, "hover")
    local amount = Element(FM, env, false, "shift")
    row.Enter()
    H.eq(tip.owner, row, "the row: its tooltip")
    -- onto the input: the row's OnLeave, then the input's OnEnter (the input takes the mouse)
    row.Leave()
    amount.Enter()
    H.same({ amount.shown, tip.owner }, { 0, nil }, "over the input: no row tooltip and none of its own")
    Shift(env, true)
    H.same({ amount.shown, tip.owner }, { 1, amount }, "Shift: the input's own tooltip")
end)

H.test("shift tooltips: while an input of the table has the focus a row shows nothing either", function()
    local FM, env, tip = Load()
    local row = Element(FM, env, false, "hover")
    env.focus = InputIn(env, "ForeverMarketTable") -- typing in another row's Amount input
    row.Enter()
    H.same({ row.shown, tip.owner }, { 0, nil }, "the mouse over a row while typing: no tooltip")
    Shift(env, true)
    H.same({ row.shown, tip.owner }, { 0, nil }, "Shift neither")
    Shift(env, false)
    row.Leave()
    env.focus = InputIn(env, "ForeverMarketSnipe")
    row.Enter()
    H.same({ row.shown, tip.owner }, { 1, row }, "the focus in another window: it shows")
end)

H.test("shift tooltips: a call without a kind is an error", function()
    local FM, env = Load()
    local f = env.CreateFrame("Button")
    local ok, err = pcall(FM.TableTip, f, function() end)
    H.eq(ok, false, "FM.TableTip without a kind")
    H.eq(tostring(err):find("hover", 1, true) ~= nil, true, "the error names the kinds")
    H.eq((pcall(FM.TableTipHook, f, function() end, "always")), false, "FM.TableTipHook with an unknown kind")
    -- a kind chosen as the mouse enters (FRV-268) names one of the two kinds: a function is a kind too
    H.eq((pcall(FM.TableTip, f, function() end, function() return "hover" end)), true, "FM.TableTip with a kind function")
end)

H.test("shift tooltips: a kind function decides as the mouse enters: hover shows without Shift, shift waits for it (FRV-268)", function()
    local FM, env = Load()
    local kind = "hover"
    local f = Element(FM, env, false, function() return kind end)
    f.Enter()
    H.eq(f.shown, 1, "hover: shown without Shift")
    f.Leave()
    kind = "shift"
    f.Enter()
    H.eq(f.shown, 1, "shift: nothing without Shift")
    f.Leave()
    env.shift = true
    f.Enter()
    H.eq(f.shown, 2, "shift: shown with Shift")
    f.Leave()
    env.shift = false
    -- the typing rule holds for the hover kind too
    kind = "hover"
    env.focus = InputIn(env, "ForeverMarketTable")
    f.Enter()
    H.eq(f.shown, 2, "hover: nothing while you type in the window")
    f.Leave()
    env.focus = nil
    -- the Picks input's kind: hover while the count is dynamic (the default), shift with the count set by hand
    H.eq(FM.TablePicksTipKind(), "hover", "dynamic (the default): hover")
    FM.GetSettings().tablePicksDynamic = false
    H.eq(FM.TablePicksTipKind(), "shift", "set by hand: shift")
end)

-- The calls of the helpers in a source file: { first argument, last argument } each, in order (a small scanner that
-- skips strings and comments and counts brackets; the helpers' own definitions are left out)
local function TipCalls(path)
    local src = assert(io.open(path, "r")):read("*a")
    local calls = {}
    local pos = 1
    while true do
        local s, e, suffix = src:find("FM%.TableTip(%a*)%(", pos)
        if not s then break end
        pos = e + 1
        local lineStart = s
        while lineStart > 1 and src:sub(lineStart - 1, lineStart - 1) ~= "\n" do lineStart = lineStart - 1 end
        local inComment = src:sub(lineStart, s - 1):find("--", 1, true) ~= nil
        local isHelper = suffix == "" or suffix == "Hook" -- not FM.TableTipsOnHover
        if isHelper and not inComment and src:sub(math.max(1, s - 9), s - 1) ~= "function " then
            local depth, args, start, i = 1, {}, e + 1, e + 1
            while depth > 0 do
                local c = src:sub(i, i)
                if c == "\"" or c == "'" then
                    i = i + 1
                    while src:sub(i, i) ~= c do
                        if src:sub(i, i) == "\\" then i = i + 1 end
                        i = i + 1
                    end
                elseif c == "-" and src:sub(i + 1, i + 1) == "-" then
                    i = src:find("\n", i, true)
                elseif c == "(" or c == "{" then
                    depth = depth + 1
                elseif c == ")" or c == "}" then
                    depth = depth - 1
                elseif c == "," and depth == 1 then
                    args[#args + 1] = src:sub(start, i - 1)
                    start = i + 1
                end
                i = i + 1
            end
            args[#args + 1] = src:sub(start, i - 2)
            local function Trim(text) return (text:gsub("^%s+", ""):gsub("%s+$", "")) end
            calls[#calls + 1] = { Trim(args[1]), Trim(args[#args]) }
        end
    end
    return calls
end

H.test("shift tooltips: the window's elements have the kinds of FRV-186 and FRV-937", function()
    local base = "addons/ForeverFreeMarket/ui/"
    local seen = {}
    local files = {}
    for _, file in ipairs(H.MARKET_TABLE) do files[#files + 1] = file:sub(#"ui/" + 1) end -- "table/Base.lua", ...
    for _, file in ipairs({ "Filters.lua", "RowFilters.lua", "Performance.lua", "Upgrades.lua", "Watch.lua", "Database.lua", "Listings.lua",
        "buy/Rows.lua", "buy/Bar.lua", "buy/Queue.lua", "buy/Buying.lua", "buy/Frames.lua", "sell/Frames.lua", "AuctionsCancel.lua",
        "AddPick.lua", "ah/Host.lua" }) do
        files[#files + 1] = file
    end
    for _, file in ipairs(files) do
        for _, call in ipairs(TipCalls(base .. file)) do
            seen[#seen + 1] = file .. " " .. call[1] .. " " .. call[2]
        end
    end
    H.same(seen, {
        "table/FilterRow.lua dd \"shift\"",            -- the place dropdowns
        "table/FilterRow.lua dd \"shift\"",            -- the Picks formula (FRV-369)
        "table/List.lua b \"hover\"",                  -- a row (the scroll list's, FRV-27)
        "table/List.lua hit \"shift\"",                -- a pick's Amount, the number a click opens as an input (FRV-626)
        "table/List.lua status \"hover\"",             -- a pick's status icon after Expected (FRV-188): an icon, no input
        "table/Frame.lua header \"hover\"",            -- every view's headers (CreateParts, FRV-805)
        "table/Frame.lua search \"shift\"",            -- a view's search box (T.CreateSearch, FRV-806)
        "table/Frame.lua gear \"shift\"",              -- the title bar's gear: the settings (FRV-249)
        "table/Frame.lua help \"shift\"",              -- the title bar's ?: the help page (FRV-449)
        "table/Frame.lua f.autoRefresh \"shift\"",     -- Auto-refresh in the title bar (FRV-673)
        "table/Frame.lua statusZone \"hover\"",        -- the status line: what its colored age means (FRV-27)
        "table/Frame.lua b \"shift\"",                 -- every tab button: what the tab is (FRV-27; the Items tab's names the
                                                       -- list its dropdown shows, FRV-328)
        "table/Frame.lua button kind",                 -- FilterTip: Filters "shift"
        "table/Frame.lua f.searchAll \"shift\"",       -- Favorites' Search all at the AH
        "table/Frame.lua widget kind or \"shift\"",    -- the budget row's boxes and checkboxes (RowTip): the Picks input's
                                                       -- kind is a function (FRV-268), the rest "shift"
        "table/Frame.lua f.slotsCover FM.PICKS_COUNT_UI.Kind", -- the cover over the greyed Picks input (FRV-268)
        "table/Frame.lua refresh \"shift\"",
        "table/Frame.lua summaryZone \"hover\"",       -- the plan's summary line
        "table/Frame.lua hiddenPicks \"hover\"",       -- Picks' footer: the flip picks you hid (FRV-193)
        "Filters.lua frame \"shift\"",                 -- the dialog's dropdown, Skill up (Tip, hooked; FRV-291)
        "Filters.lua frame \"shift\"",                 -- the dialog's boxes and checkboxes (Tip), Keep edits too (FRV-621)
        "Filters.lua restore \"shift\"",               -- the dialog's Restore defaults: a button (FRV-385)
        "RowFilters.lua dd \"shift\"",                 -- a filter in the row: Skill up (FRV-326)
        "RowFilters.lua c \"shift\"",                  -- a filter in the row: Profitable, Exclude ... flips (FRV-326, FRV-327)
        "Performance.lua own \"shift\"",               -- the "Ignore non-profit purchases" checkbox (FRV-467)
        "Performance.lua who \"shift\"",               -- the character dropdown (FRV-231)
        "Performance.lua b \"shift\"",                 -- Realized / Expected (FRV-474), buttons (FRV-586)
        "Performance.lua p.source \"hover\"",          -- the header's Held from the AH / Gold: where they come from
        "Upgrades.lua widget \"shift\"",               -- Upgrades: the Level boxes, Rarities (also the one of Picks, Craft,
                                                       -- Flip and Learn, FRV-278), Slots, Spec, Upgrade, BIS, BCS, Set (Tip)
        "Upgrades.lua dd \"shift\"",                   -- Favorites and Ignored: the Marketplace / Gear dropdown (FRV-207)
        "Watch.lua frame kind or \"shift\"",           -- the price watch dialog (FRV-145, Tip): its boxes, checkboxes and
                                                       -- buttons
        "Watch.lua change.dd \"shift\"",               -- its direction dropdown
        "Database.lua dd \"shift\"",                   -- Items' list dropdown (FRV-328)
        "Database.lua box \"shift\"",                  -- the Items tab's Level boxes (FRV-77)
        "Listings.lua frame \"both\"",                 -- a listing right of Buying's and Selling's list: what a click does and
                                                       -- the worn item with Shift (FRV-938)
        "Listings.lua refresh \"shift\"",              -- its Refresh
        "buy/Frames.lua widget kind",                  -- Buying's search row and bar (Tip): all "shift", its buttons too
        "buy/Frames.lua category \"shift\"",
        "buy/Frames.lua bid \"shift\"",
        "buy/Frames.lua buy \"shift\"",
        "sell/Frames.lua widget kind",                 -- the post bar (Tip): all "shift", Max too
        "sell/Frames.lua post function() return S.doubt and \"hover\" or \"shift\" end", -- Post: Check price says why on hover (FRV-1232)
        "sell/Frames.lua b \"shift\"",                 -- Show ignored (FRV-1342)
        "AuctionsCancel.lua widget \"shift\"",         -- the ban icon, Undercut scan, Cancel undercut
        "AuctionsCancel.lua zone \"hover\"",           -- what your auctions bring, a text (FRV-1127)
        "AddPick.lua frame kind or \"shift\"",
        "ah/Host.lua page.button \"shift\"",           -- the tabs in the Auction House window
    }, "every helper call and its kind")
    -- no button of these files says "hover" (FRV-937): the kinds given through the helpers above
    for _, file in ipairs({ "buy/Rows.lua", "buy/Bar.lua", "buy/Queue.lua", "buy/Buying.lua", "buy/Frames.lua", "sell/Frames.lua",
        "AuctionsCancel.lua", "AddPick.lua", "Watch.lua", "Listings.lua", "ah/Host.lua" }) do
        local text = assert(io.open(base .. file, "r")):read("*a")
        -- but two: "Check price" says without Shift why it does not post (FRV-1232), and the sum over Cancel undercut is a
        -- text, no button (FRV-1127)
        local _, hovers = text:gsub('"hover"', "")
        H.eq(hovers, (file == "sell/Frames.lua" or file == "AuctionsCancel.lua") and 1 or 0, file .. ": nothing on plain hover")
    end
    local src = assert(io.open(base .. "table/Frame.lua", "r")):read("*a")
    for _, case in ipairs({ { "f.filtersButton", "shift" } }) do
        local pattern = "FilterTip%(" .. case[1]:gsub("%.", "%%.") .. ",[^\n]*\"" .. case[2] .. "\"%)"
        H.eq(src:find(pattern) ~= nil, true, case[1] .. " is " .. case[2])
    end
end)

H.test("shift tooltips: Picks' footer ends with the Shift hint, nothing with the setting off", function()
    local FM = Load()
    -- state only (FRV-27): what # and Expected are is the Picks tab's tooltip, why a plan holds what it does its summary's
    H.eq(Plain(FM.TableFooterText(0)), "0-0 of 0  ·  hold Shift over a button, box or dropdown for its tip", "the Picks footer")
    FM.GetSettings().tableShiftTips = false
    H.eq(Plain(FM.TableFooterText(0)), "0-0 of 0", "the setting off: the range alone")
end)

H.test("shift tooltips: every other tab's footer ends with the same hint (each has buttons and boxes, FRV-937)", function()
    local FM = Load()
    local HINT = "  ·  hold Shift over a button, box or dropdown for its tip"
    -- (the Watchlist's footer: watchlist_test.lua)
    for _, id in ipairs({ "latest", "learn", "levelup", "flips", "favs", "ignored", "favsGear", "ignoredGear", "farm" }) do
        H.eq(Plain(FM.TableFooterText(0, id)):sub(-#HINT), HINT, id .. ": the footer ends with the hint")
    end
    FM.GetSettings().tableShiftTips = false
    H.eq(Plain(FM.TableFooterText(0, "latest")):find("Shift", 1, true), nil, "the setting off: no Shift hint")
end)

H.test("shift tooltips: a tooltip with a part for Shift shows on hover and is built again as Shift changes (FRV-938)", function()
    local FM, env, tip = Load()
    local line = Element(FM, env, true, "both")
    line.Enter()
    H.same({ line.shown, tip.owner == line }, { 1, true }, "on hover without Shift")
    Shift(env, true)
    H.same({ line.shown, tip.owner == line }, { 2, true }, "Shift pressed: built again")
    Shift(env, false)
    H.same({ line.shown, tip.owner == line }, { 3, true }, "Shift released: built again, not hidden")
    line.Leave()
    Shift(env, true)
    H.same({ line.shown, tip.owner == nil }, { 3, true }, "the mouse left: nothing")
    FM.GetSettings().tableShiftTips = false
    line.Enter()
    Shift(env, true)
    H.eq(line.shown, 5, "the setting off: the same, the worn item beside it still waits for Shift")
end)

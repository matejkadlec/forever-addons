-- ForeverFreeMarket: "Enable marketplace" and "Enable sniper" (FRV-253): core/Core.lua, ui/table/*.lua, trade/Calc.lua,
-- scan/Sniper.lua, ui/SniperPanel.lua, core/SlashCommands.lua, ForeverFreeMarket.lua.
-- Rules:
--   * both on by default, account-wide settings; each switches its part off and on at once, no reload
--   * the marketplace off: every way into the market table (U, /ffm, /ffm upgrades, the settings page's
--     button) prints "The marketplace is disabled: /ffm options"; its window closes; nothing of it runs (no plan in
--     the background). The scans, the logs, the tooltips and Auctionator's prices are no part of it
--   * the sniper off: the sniper window does not open (Y, /ffm snipe) and closes, sniping does not
--     start (nothing on the mouse wheel), the market table's Shift+click and row menu say the sniper is off (a pick of
--     one material or of several); its items are kept
--   * /ffm on and /ffm off switch both, /ffm market <on|off> and /ffm sniper <on|off> one; the help lists them after the
--     bare /ffm and ends with help
--   * the login's key line names a part that is off as off
-- What the page and the windows look like with a part off is the in-game test's job.

local H = require("harness")

local ADDON = "addons/ForeverFreeMarket"
local ORANGE, YELLOW = "|cFFFF8000", "|cFFFFFF00"
local MARKET_OFF = ORANGE .. "[FFM] " .. YELLOW .. "The marketplace is disabled: " .. ORANGE .. "/ffm options|r"
local SNIPER_OFF = ORANGE .. "[FFM] " .. YELLOW .. "The sniper is disabled: " .. ORANGE .. "/ffm options|r"

H.test("parts: both on by default, each off and on again at once", function()
    local FM = H.LoadAddon(ADDON, { "core/Core.lua" })
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    H.same({ FM.MarketEnabled(), FM.SniperEnabled() }, { true, true }, "both on")
    local closed, hidden, refreshed = 0, 0, 0
    FM.CloseTable = function() closed = closed + 1 end
    FM.HideSnipe = function() hidden = hidden + 1 end
    FM.RefreshSettingsPanel = function() refreshed = refreshed + 1 end
    H.eq(FM.SetPartEnabled("market", false), true, "the marketplace off")
    H.same({ FM.MarketEnabled(), FM.SniperEnabled(), closed, hidden }, { false, true, 1, 0 }, "its window closed, the sniper untouched")
    H.eq(FM.SetPartEnabled("market", false), false, "off again changes nothing")
    H.eq(FM.SetPartEnabled("sniper", false), true, "the sniper off")
    H.same({ FM.SniperEnabled(), hidden }, { false, 1 }, "its window hidden")
    H.eq(FM.SetPartEnabled("market", true), true, "the marketplace on")
    H.same({ FM.MarketEnabled(), closed }, { true, 1 }, "on: nothing closes")
    H.eq(refreshed, 3, "the settings page followed every change")
    H.eq(FM.SetPartEnabled("tooltip", false), false, "no other part")
end)

H.test("parts: the marketplace off: the table does not open and says so, nothing of it is computed", function()
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua",
        "trade/Places.lua", "trade/Calc.lua", "trade/Crafters.lua", "trade/Listings.lua", "trade/Picks.lua", H.MARKET_TABLE })
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    FM.GetSettings().marketEnabled = false
    FM.OpenTable()
    FM.ToggleTable()
    FM.OpenTable("upgrades")
    H.same(env.printed, { MARKET_OFF, MARKET_OFF, MARKET_OFF }, "U, /ffm and /ffm upgrades: one line each")
    H.eq(env.ForeverMarketTable, nil, "no window was made")
    FM.trade = nil
    for _, why in ipairs({ "scan", "refresh", "open" }) do H.eq(FM.RequestPass(why), false, why .. ": no pass") end
    H.AutoRefresh(FM, true)
    H.same({ FM.RequestPass("scan"), FM.EnsureTrade() }, { false, false }, "Auto-refresh on: none either")
    H.eq(FM.trade, nil, "no plan and no numbers in the background")
end)

H.test("parts: the sniper off: its window does not open, the table's Shift+click does not snipe", function()
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/SearchQueue.lua",
        "scan/Sniper.lua", "ui/Filters.lua", "ui/SniperPanel.lua" })
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    FM.GetSettings().sniperEnabled = false
    FM.ShowSnipe()
    FM.ToggleSnipe()
    H.same(env.printed, { SNIPER_OFF, SNIPER_OFF }, "Y and /ffm snipe: one line each")
    H.eq(FM.snipeWindowShown, nil, "no window shown")
    env.printed = {}
    H.eq(FM.SnipeFromTable("2589", 1000, 5, nil, {}), false, "Shift+click: nothing sniped")
    H.same(env.printed, { SNIPER_OFF }, "and the line")
    -- a pick of several AH materials (Shift+click, Shift+right-click, the row menu): refused the same way, nothing
    -- added (review round 1 of PR 108)
    env.printed = {}
    local buys = { { key = "2589", price = 1000, units = 5 }, { key = "2592", price = 3000, units = 2 } }
    H.eq(FM.SnipeFromPlan("Bolt of Linen Cloth", buys, "2996", "add", { pick = "2996", at = 1 }), false, "a pick of two materials: nothing sniped")
    H.eq(FM.SnipeFromPlan("Bolt of Linen Cloth", buys, "2996", "restart"), false, "nor started again")
    H.same({ FM.IsSniped("2589"), FM.IsSniped("2592") }, { false, false }, "neither material is on the sniper's list")
    H.same(env.printed, { SNIPER_OFF, SNIPER_OFF }, "one line each")
    FM.ahOpen, FM.snipeWindowShown = true, true
    FM.SnipeStart()
    H.eq(FM.SnipeIsActive(), false, "sniping does not start, nothing on the mouse wheel")
end)

H.test("parts: /ffm on, /ffm off, /ffm market and /ffm sniper, listed after the bare /ffm, help last", function()
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua",
        "scan/Snapshot.lua", "core/SlashCommands.lua" })
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    FM.RegisterSlashCommands()
    local slash = env.SlashCmdList.FOREVERFREEMARKET
    slash("off")
    H.same({ FM.MarketEnabled(), FM.SniperEnabled() }, { false, false }, "/ffm off: both off")
    slash("ON")
    H.same({ FM.MarketEnabled(), FM.SniperEnabled() }, { true, true }, "/ffm on: both on")
    slash("market off")
    H.same({ FM.MarketEnabled(), FM.SniperEnabled() }, { false, true }, "/ffm market off")
    slash("sniper off")
    slash("market on")
    H.same({ FM.MarketEnabled(), FM.SniperEnabled() }, { true, false }, "/ffm sniper off, /ffm market on")
    env.printed = {}
    slash("sniper maybe")
    H.eq(env.printed[1]:find("Failed to execute command. Invalid value 'maybe' for 'sniper' (expected on or off)", 1, true) ~= nil,
        true, "a wrong value: " .. tostring(env.printed[1]))
    slash("market")
    H.eq(env.printed[2]:find("Wrong number of arguments for 'market' (expected 1)", 1, true) ~= nil, true, "no value")
    H.eq(FM.SniperEnabled(), false, "nothing changed")
    env.printed = {}
    slash("help")
    local lines = env.printed
    H.eq(lines[2]:find("/ffm |cFFFFFF00- Open or close the marketplace", 1, true) ~= nil, true, "the bare /ffm first")
    H.eq(lines[3]:find("/ffm on |", 1, true) ~= nil, true, "then on")
    H.eq(lines[4]:find("/ffm off |", 1, true) ~= nil, true, "then off")
    H.eq(lines[5]:find("/ffm market <on|off>", 1, true) ~= nil, true, "the marketplace's switch")
    H.eq(lines[6]:find("/ffm sniper <on|off>", 1, true) ~= nil, true, "the sniper's")
    H.eq(lines[#lines]:find("/ffm help |", 1, true) ~= nil, true, "help last")
end)

H.test("parts: the login's key line names a part that is off", function()
    local FM, env = H.LoadAddon(ADDON, { "core/Core.lua" })
    FM.InitializeSavedData()
    FM.GetSettings().tablePicksDynamic = false -- these plans are about the count set by hand (FRV-268)
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    env.GetBindingKey = function(action) return ({ FOREVERMARKET_TABLE = "U", FOREVERMARKET_SNIPE = "Y" })[action] end
    env.GetBindingText = function(key) return key end
    local chunk = assert(loadfile(ADDON .. "/ForeverFreeMarket.lua"))
    setfenv(chunk, env)
    chunk("ForeverFreeMarket", FM)
    local function Key(k) return ORANGE .. k .. YELLOW end
    local options = Key("/ffm options")
    H.eq(FM.KeyLine(), "Forever Free Market: press " .. Key("U") .. " to open the marketplace, " .. Key("Y") .. " to open the sniper window",
        "both on")
    FM.GetSettings().sniperEnabled = false
    H.eq(FM.KeyLine(), "Forever Free Market: press " .. Key("U") .. " to open the marketplace (the sniper is disabled: " .. options .. ")",
        "the sniper off")
    FM.GetSettings().sniperEnabled, FM.GetSettings().marketEnabled = true, false
    H.eq(FM.KeyLine(), "Forever Free Market: press " .. Key("Y") .. " to open the sniper window (the marketplace is disabled: " .. options .. ")",
        "the marketplace off")
    FM.GetSettings().sniperEnabled = false
    H.eq(FM.KeyLine(), "Forever Free Market: the marketplace and the sniper are disabled: " .. options, "both off")
end)

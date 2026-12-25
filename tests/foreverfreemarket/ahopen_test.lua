-- ForeverFreeMarket: what happens by itself when the Auction House opens and closes, and which "FFM:" buttons its window
-- shows (FRV-596, Settings > General > At the Auction House). Built with every file of the AddOn on frames with a real
-- layout (lib/ui_stubs.lua) and a stub of Blizzard's AuctionHouseFrame.
-- Rules:
--   * "Show the FFM: buttons on the Auction House window" on: "FFM: scan" always, "FFM: table" only with the marketplace
--     on, "FFM: snipe" only with the sniper on; off: none. They stand side by side right to left from the AH's X, no gap
--     for a hidden one, and follow a switch at once, the AH open or not
--   * "Open the marketplace when the AH opens" (off by default) opens it once per visit on the tab used last, never with
--     the marketplace off: closed during the visit it stays closed until the next one; one already open stays as it is
--   * "Close it with the AH" closes only a window that setting opened; one you opened, or closed and opened again, stays
--   * with every default the windows do what they did before: nothing opens, the two parts' buttons show
--   * nothing is written onto Blizzard's frame
-- The Undercut scan's switch is tested in auctionscancel_test.lua, the sniper window's in sniperpanel_test.lua.

local H = require("harness")
local UI = require("ui_stubs")

local ADDON = "addons/ForeverFreeMarket"
local FILES = {}
for line in io.lines(ADDON .. "/ForeverFreeMarket.toc") do
    local file = line:match("^([%w_\\]+%.lua)%s*$")
    if file then FILES[#FILES + 1] = (file:gsub("\\", "/")) end
end

-- The whole AddOn logged in with these settings; timers run by env.Settle (by the test clock)
local function Load(settings)
    local FM, env = H.LoadAddon(ADDON, {})
    UI.Install(env)
    local queue = {}
    env.C_Timer.After = function(delay, fn) queue[#queue + 1] = { at = env.clock + (tonumber(delay) or 0), fn = fn } end
    function env.Settle()
        for _ = 1, 100000 do
            local due
            for i, timer in ipairs(queue) do
                if timer.at <= env.clock then due = i break end
            end
            if not due then return end
            table.remove(queue, due).fn()
        end
        error("timers keep queueing new timers")
    end
    env.GetMoney = function() return 1000000 end
    env.ForeverMarketDB = { settings = settings }
    for _, file in ipairs(FILES) do
        local chunk = assert(loadfile(ADDON .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverFreeMarket", FM)
    end
    env.clock = FM.EPOCH + 400000 * 60
    env.FireEvent("ADDON_LOADED", "ForeverFreeMarket")
    env.FireEvent("PLAYER_LOGIN")
    env.Settle()
    return FM, env
end

local function OpenAH(env)
    local ah = env.AuctionHouseFrame
    if not ah then
        ah = env.CreateFrame("Frame", "AuctionHouseFrame", env.UIParent, "PortraitFrameTemplate")
        ah:SetPoint("TOPLEFT", env.UIParent, "TOPLEFT", 16, -116)
        ah:Hide()
        env.fields = {}
        for key in pairs(ah) do env.fields[key] = true end
    end
    ah:Show()
    env.FireEvent("AUCTION_HOUSE_SHOW")
    env.Settle()
end

local function CloseAH(env)
    env.AuctionHouseFrame:Hide()
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    env.Settle()
end

local BUTTONS = { { "table", "ForeverMarketAHTableButton" }, { "scan", "ForeverMarketAHScanButton" },
    { "snipe", "ForeverMarketAHButton" } }

-- The buttons shown, left to right
local function Buttons(env)
    local list = {}
    for _, b in ipairs(BUTTONS) do
        if env[b[2]]:IsShown() then list[#list + 1] = b[1] end
    end
    return table.concat(list, " ")
end

local function TableShown(env)
    local f = env.ForeverMarketTable
    return f ~= nil and f:IsShown()
end

H.test("AH opens: the FFM: buttons for each combination of their switch and the two parts", function()
    for _, buttons in ipairs({ true, false }) do
        for _, market in ipairs({ true, false }) do
            for _, sniper in ipairs({ true, false }) do
                local _, env = Load({ ahButtons = buttons, marketEnabled = market, sniperEnabled = sniper })
                OpenAH(env)
                local want = {}
                if buttons and market then want[#want + 1] = "table" end
                if buttons then want[#want + 1] = "scan" end
                if buttons and sniper then want[#want + 1] = "snipe" end
                H.eq(Buttons(env), table.concat(want, " "), ("switch %s, marketplace %s, sniper %s"):format(tostring(buttons),
                    tostring(market), tostring(sniper)))
                H.eq(TableShown(env), false, "nothing opens by itself")
            end
        end
    end
end)

H.test("AH opens: the buttons follow a switch at once and close the gap of a hidden one; Blizzard's frame gets no field", function()
    local FM, env = Load({})
    OpenAH(env)
    local x = env.AuctionHouseFrame.CloseButton
    local tableButton, scan, snipe = env.ForeverMarketAHTableButton, env.ForeverMarketAHScanButton, env.ForeverMarketAHButton
    -- whether a button is anchored by its right edge to another one's left
    local function Left(b, of) return b.anchor[1] == "RIGHT" and b.anchor[2] == of and b.anchor[3] == "LEFT" end
    H.eq(Buttons(env), "table scan snipe", "all three by default")
    H.same({ Left(snipe, x), Left(scan, snipe), Left(tableButton, scan) }, { true, true, true }, "right to left from the X")
    FM.SetPartEnabled("sniper", false)
    H.eq(Buttons(env), "table scan", "the sniper off: its button goes at once")
    H.same({ Left(scan, x), Left(tableButton, scan) }, { true, true }, "the others move up to the X")
    FM.SetPartEnabled("market", false)
    H.eq(Buttons(env), "scan", "the marketplace off too")
    CloseAH(env)
    FM.SetPartEnabled("sniper", true)
    FM.SetPartEnabled("market", true)
    OpenAH(env)
    H.eq(Buttons(env), "table scan snipe", "both on again, switched away from the AH")
    H.same({ Left(snipe, x), Left(scan, snipe) }, { true, true }, "in their places")
    for key in pairs(env.AuctionHouseFrame) do H.eq(env.fields[key], true, "a field of the AddOn on Blizzard's frame: " .. tostring(key)) end
end)

H.test("AH opens: the marketplace opens with it once per visit, never while it is off", function()
    local FM, env = Load({ openWithAH = true })
    OpenAH(env)
    H.eq(TableShown(env), true, "opened with the AH")
    env.ForeverMarketTable:Hide()
    env.FireEvent("AUCTION_HOUSE_SHOW") -- the client's event again within the visit
    env.Settle()
    H.eq(TableShown(env), false, "closed during the visit: it stays closed")
    CloseAH(env)
    OpenAH(env)
    H.eq(TableShown(env), true, "the next visit opens it again")
    CloseAH(env)
    H.eq(TableShown(env), true, "without Close it with the AH it stays")
    FM.SetPartEnabled("market", false)
    OpenAH(env)
    H.eq(TableShown(env), false, "the marketplace off: nothing opens")
    local _, env2 = Load({ openWithAH = true, marketEnabled = false })
    OpenAH(env2)
    H.eq(TableShown(env2), false, "nor at the first visit of a session")
end)

H.test("AH opens: the AH closed again before the marketplace came opens nothing", function()
    local _, env = Load({ openWithAH = true })
    OpenAH(env)
    CloseAH(env)
    env.ForeverMarketTable:Hide()
    env.AuctionHouseFrame:Show()
    env.FireEvent("AUCTION_HOUSE_SHOW")
    env.AuctionHouseFrame:Hide()
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    env.Settle()
    H.eq(TableShown(env), false, "away from the AH nothing opens")
end)

H.test("AH closes: Close it with the AH closes only a window the setting opened", function()
    local FM, env = Load({ openWithAH = true, closeWithAH = true })
    OpenAH(env)
    H.eq(TableShown(env), true, "opened with the AH")
    CloseAH(env)
    H.eq(TableShown(env), false, "and closed with it")
    -- opened by you before the visit
    FM.ToggleTable()
    OpenAH(env)
    CloseAH(env)
    H.eq(TableShown(env), true, "yours stays")
    -- opened by the setting, closed and opened again by you
    env.ForeverMarketTable:Hide()
    OpenAH(env)
    H.eq(TableShown(env), true, "opened with the AH")
    FM.ToggleTable()
    FM.ToggleTable()
    CloseAH(env)
    H.eq(TableShown(env), true, "opened again by you: yours")
    -- the parent off: the child does nothing, whatever its value
    FM.GetSettings().openWithAH = false
    env.ForeverMarketTable:Hide()
    OpenAH(env)
    H.eq(TableShown(env), false, "Open the marketplace off: nothing opens")
    FM.ToggleTable()
    CloseAH(env)
    H.eq(TableShown(env), true, "nor closes")
end)

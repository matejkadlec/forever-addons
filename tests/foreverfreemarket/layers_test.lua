-- ForeverFreeMarket ui/Layers.lua: the window priority of the Marketplace and the Sniper window (FRV-219).
-- Rules (the maintainer's, 2026-11-27), each window with its own setting:
--   * Standard (the default for both): like the game's own windows, in their layer (MEDIUM, the Auction House
--     frame's) and toplevel: the window you click comes to the front, so a click on the Auction House puts ours
--     behind it and a click on ours brings it back
--   * Above the game's windows (HIGH): a click on the Auction House does not put it behind
--   * Above all windows: the highest layer a window takes (DIALOG); menus (FULLSCREEN_DIALOG) and tooltips (TOOLTIP)
--     still show above it. Only a window with the same setting can be above it
--   * between the Marketplace and the Sniper window the one clicked last is on top, unless the other one is "Above
--     anything" and it is not
--   * the Marketplace's other windows (item history, sticky tooltips, filters) follow its setting and stay above it
--   * a change of a setting applies at once
--   * FRV-459: a window opened from Blizzard's settings panel (the help page's Open help) is lifted above the panel
--     (HIGH) whatever the setting, and stays there through clicks until it is hidden; then it follows the setting again
-- "Above" between two frames here: the higher layer, and within one layer the frame raised last (the stub frames
-- keep their strata and the order of Raise and Lower calls). What the client draws is the in-game test's job.

local H = require("harness")

local HEIGHT = { BACKGROUND = 0, LOW = 1, MEDIUM = 2, HIGH = 3, DIALOG = 4, FULLSCREEN = 5, FULLSCREEN_DIALOG = 6, TOOLTIP = 7 }

-- The windows of a session: the Marketplace, the Sniper, a sticky window and the item history of the Marketplace,
-- and the Auction House, a toplevel window of the game in the MEDIUM layer
local function Setup(market, sniper)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "ui/Layers.lua" })
    env.ForeverMarketDB = { settings = { windowMarket = market, windowSniper = sniper } }
    FM.InitializeSavedData()
    env.WorldFrame = env.CreateFrame("Frame", "WorldFrame")
    local w = { env = env }
    local function Window(name)
        local f = env.CreateFrame("Frame", name, env.UIParent)
        f:Show()
        return f
    end
    w.ah = Window("AuctionHouseFrame")
    w.ah:SetToplevel(true)
    w.market, w.sniper = Window("Market"), Window("Sniper")
    w.sticky, w.history = Window("Sticky"), Window("History")
    FM.LayerRegister(w.market, "market", true)
    FM.LayerRegister(w.sniper, "sniper", true)
    FM.LayerRegister(w.sticky, "market")
    FM.LayerRegister(w.history, "market")
    -- a click on a window: the client raises a toplevel frame, and the AddOn sees the click
    function w.Click(frame, child)
        if frame:IsToplevel() then frame:Raise() end
        env.GetMouseFoci = function() return { child or frame } end
        env.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
        env.FlushTimers()
    end
    return FM, w
end

-- a is drawn above b
local function Above(a, b)
    local ha, hb = HEIGHT[a:GetFrameStrata()], HEIGHT[b:GetFrameStrata()]
    if ha ~= hb then return ha > hb end
    return (a.z or 0) > (b.z or 0)
end

H.test("layers: both Standard by default, like the game's windows: the one clicked is in front", function()
    local FM, w = Setup(nil, nil)
    H.eq(FM.WindowPriority("market"), "standard", "the Marketplace's default")
    H.eq(FM.WindowPriority("sniper"), "standard", "the Sniper's default")
    H.eq(w.market:GetFrameStrata(), "MEDIUM", "the Marketplace in the game windows' layer")
    H.eq(w.sniper:GetFrameStrata(), "MEDIUM", "the Sniper too")
    H.eq(w.market:IsToplevel() and w.sniper:IsToplevel(), true, "both toplevel: a click raises them")
    w.Click(w.ah)
    H.eq(Above(w.ah, w.market) and Above(w.ah, w.sniper), true, "a click on the AH puts both behind it")
    w.Click(w.market)
    H.eq(Above(w.market, w.ah), true, "a click on the Marketplace brings it back to the front")
    w.Click(w.sniper)
    H.eq(Above(w.sniper, w.market), true, "the Sniper clicked last: on top of the Marketplace")
    w.Click(w.market)
    H.eq(Above(w.market, w.sniper), true, "the Marketplace clicked last: on top of the Sniper")
end)

H.test("layers: Marketplace Above the game's windows, Sniper Standard", function()
    local _, w = Setup("vanilla", "standard")
    w.Click(w.ah)
    H.eq(Above(w.market, w.ah), true, "the AH never covers the Marketplace")
    H.eq(Above(w.ah, w.sniper), true, "but it covers the Sniper")
    w.Click(w.sniper)
    H.eq(Above(w.sniper, w.market), true, "a click on the Sniper brings it above the Marketplace")
    H.eq(Above(w.market, w.ah), true, "the Marketplace stays above the AH")
    w.Click(w.market)
    H.eq(Above(w.market, w.sniper), true, "a click on the Marketplace: on top again")
    w.Click(w.sniper)
    w.Click(w.ah)
    H.eq(Above(w.ah, w.sniper), true, "a click on the AH puts the Sniper behind it again")
    H.eq(w.sniper:GetFrameStrata(), "MEDIUM", "back in its own layer")
    H.eq(Above(w.market, w.ah), true, "and still not the Marketplace")
end)

H.test("layers: Sniper Above all windows: nothing covers it, only the same setting gets above", function()
    local FM, w = Setup("standard", "anything")
    w.Click(w.ah)
    H.eq(Above(w.sniper, w.ah), true, "above the AH")
    w.Click(w.market)
    H.eq(Above(w.sniper, w.market), true, "a click on a Standard Marketplace does not bring it above")
    FM.GetSettings().windowMarket = "vanilla"
    FM.LayersApply()
    w.Click(w.market)
    H.eq(Above(w.sniper, w.market), true, "nor on one Above the game's windows")
    -- both Above all windows: the one clicked last
    FM.GetSettings().windowMarket = "anything"
    FM.LayersApply()
    w.Click(w.market)
    H.eq(Above(w.market, w.sniper), true, "both Above all windows: the Marketplace clicked last is on top")
    w.Click(w.sniper)
    H.eq(Above(w.sniper, w.market), true, "then the Sniper")
    w.Click(w.ah)
    H.eq(Above(w.market, w.ah) and Above(w.sniper, w.ah), true, "and the AH covers neither")
end)

H.test("layers: every combination: the layers, and who is on top after a click", function()
    local order = { "standard", "vanilla", "anything" }
    local rank = { standard = 1, vanilla = 2, anything = 3 }
    for _, m in ipairs(order) do
        for _, s in ipairs(order) do
            local _, w = Setup(m, s)
            local what = "Marketplace " .. m .. ", Sniper " .. s .. ": "
            w.Click(w.ah)
            H.eq(Above(w.ah, w.market), m == "standard", what .. "the AH covers the Marketplace only when it is Standard")
            H.eq(Above(w.ah, w.sniper), s == "standard", what .. "the AH covers the Sniper only when it is Standard")
            w.Click(w.sniper)
            H.eq(Above(w.sniper, w.market), not (rank[m] == 3 and rank[s] < 3), what .. "the Sniper clicked last")
            w.Click(w.market)
            H.eq(Above(w.market, w.sniper), not (rank[s] == 3 and rank[m] < 3), what .. "the Marketplace clicked last")
            H.eq(HEIGHT[w.market:GetFrameStrata()] <= HEIGHT.DIALOG and HEIGHT[w.sniper:GetFrameStrata()] <= HEIGHT.DIALOG, true,
                what .. "never above menus and tooltips")
        end
    end
end)

H.test("layers: the Marketplace's other windows follow its setting and stay above it", function()
    local FM, w = Setup("standard", "standard")
    H.eq(w.sticky:GetFrameStrata(), "MEDIUM", "a sticky window in the Marketplace's layer")
    w.Click(w.market)
    H.eq(Above(w.sticky, w.market) and Above(w.history, w.market), true, "a click on the Marketplace leaves them above it")
    w.Click(w.sticky)
    H.eq(Above(w.sticky, w.history), true, "the one clicked last is the top one")
    H.eq(Above(w.history, w.market), true, "the other one still above the Marketplace")
    w.Click(w.market, w.env.CreateFrame("Button", nil, w.market))
    H.eq(Above(w.sticky, w.market) and Above(w.history, w.market), true, "also after a click on a button of the Marketplace")
    -- a window asked for again while it is open (Show history, Alt+click on its row) comes to the front and stays there
    FM.LayerShown(w.history)
    H.eq(Above(w.history, w.sticky), true, "the item history asked for again: above the sticky window")
    w.Click(w.market)
    H.eq(Above(w.history, w.sticky), true, "and still above it after a click on the Marketplace")
    H.eq(Above(w.sticky, w.market), true, "both above the Marketplace")
    -- the Sniper clicked: in front of all of them, also a frame later (the Marketplace's windows are raised again
    -- only after a click on one of them)
    w.Click(w.sniper)
    H.eq(Above(w.sniper, w.market) and Above(w.sniper, w.sticky) and Above(w.sniper, w.history), true,
        "a click on the Sniper: above the Marketplace and its other windows")
    H.eq(Above(w.sticky, w.market) and Above(w.history, w.market), true, "which stay above the Marketplace")
    w.Click(w.sniper, w.env.CreateFrame("Button", nil, w.sniper))
    H.eq(Above(w.sniper, w.sticky) and Above(w.sniper, w.history), true, "also after a click on a button of the Sniper")
    w.Click(w.sticky)
    H.eq(Above(w.sticky, w.sniper) and Above(w.sticky, w.history), true, "a sticky window clicked: in front again")
    FM.GetSettings().windowMarket = "anything"
    FM.LayersApply()
    H.same({ w.market:GetFrameStrata(), w.sticky:GetFrameStrata(), w.history:GetFrameStrata() }, { "DIALOG", "DIALOG", "DIALOG" },
        "a change of the setting moves all of them at once")
    w.Click(w.ah)
    H.eq(Above(w.sticky, w.ah) and Above(w.market, w.ah), true, "none of them behind the AH now")
    -- Standard again, the Sniper Above the game's windows: clicked, they borrow its layer together and give it back together
    FM.GetSettings().windowMarket, FM.GetSettings().windowSniper = "standard", "vanilla"
    FM.LayersApply()
    w.Click(w.market)
    H.eq(Above(w.market, w.sniper) and Above(w.sticky, w.market), true, "clicked: above the Sniper, its windows above it")
    w.Click(w.ah)
    H.eq(Above(w.ah, w.market) and Above(w.ah, w.sticky) and Above(w.ah, w.history), true, "the AH clicked: all behind it")
    H.eq(Above(w.sticky, w.market) and Above(w.history, w.market), true, "and still above the Marketplace")
    H.eq(Above(w.sniper, w.ah), true, "the Sniper stays above the AH")
end)

H.test("layers: a click on the world, a bar, a menu or a tooltip changes nothing", function()
    local _, w = Setup("vanilla", "standard")
    w.Click(w.sniper)
    H.eq(Above(w.sniper, w.market), true, "the Sniper clicked: above the Marketplace")
    local env = w.env
    local function Elsewhere(frame)
        env.GetMouseFoci = function() return { frame } end
        env.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
        env.FlushTimers()
    end
    Elsewhere(env.WorldFrame)
    H.eq(Above(w.sniper, w.market), true, "a click on the world: still above")
    Elsewhere(env.CreateFrame("Frame", nil, env.UIParent)) -- an action bar: no toplevel window
    H.eq(Above(w.sniper, w.market), true, "a click on a bar: still above")
    local menu = env.CreateFrame("Frame", nil, env.UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetToplevel(true)
    Elsewhere(env.CreateFrame("Button", nil, menu))
    H.eq(Above(w.sniper, w.market), true, "a click on an entry of a menu opened from it: still above")
    env.GetMouseFoci = function() return {} end
    env.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
    H.eq(Above(w.sniper, w.market), true, "a click on nothing at all: still above")
end)

H.test("layers: closing a window never brings the Marketplace's other windows in front of what was clicked later", function()
    local FM, w = Setup("standard", "standard")
    local function Close(frame)
        frame:Hide()
        FM.LayerHidden(frame)
    end
    w.Click(w.market)
    w.Click(w.sniper)
    H.eq(Above(w.sniper, w.sticky) and Above(w.sniper, w.history), true, "the Sniper clicked last: above the side windows")
    -- the Marketplace closed with its key: its sticky windows stay open, and stay where they are
    Close(w.market)
    H.eq(Above(w.sniper, w.sticky) and Above(w.sniper, w.history), true, "the Marketplace closed: they stay under the Sniper")
    w.market:Show()
    FM.LayerShown(w.market)
    H.eq(Above(w.market, w.sniper) and Above(w.sticky, w.market), true, "opened again: in front, its windows above it")
    -- the Auction House clicked to the front, then the Sniper closed
    w.Click(w.ah)
    Close(w.sniper)
    H.eq(Above(w.ah, w.market) and Above(w.ah, w.sticky) and Above(w.ah, w.history), true,
        "the Sniper closed: nothing of the Marketplace comes in front of the AH")
    H.eq(Above(w.sticky, w.market) and Above(w.history, w.market), true, "and its windows are still above it")
    -- one of the side windows closed while the Sniper is in front
    w.sniper:Show()
    FM.LayerShown(w.sniper)
    Close(w.history)
    H.eq(Above(w.sniper, w.sticky), true, "the item history closed: the sticky window stays under the Sniper")
    -- the Marketplace clicked last and closed while it borrows the Sniper's layer: its windows that stay open go
    -- back to their own layer and are in front there
    FM.GetSettings().windowSniper = "vanilla"
    FM.LayersApply()
    w.Click(w.ah)
    w.Click(w.market)
    H.eq(w.sticky:GetFrameStrata(), "HIGH", "clicked last: the Marketplace's windows borrow the Sniper's layer")
    Close(w.market)
    H.eq(w.sticky:GetFrameStrata(), "MEDIUM", "the Marketplace closed: its sticky window is back in its own layer")
    H.eq(Above(w.sticky, w.ah), true, "and in front of the AH there, as it was")
end)

H.test("layers: a window that is hidden gives a borrowed layer back, a saved value that is no choice is Standard", function()
    local FM, w = Setup("vanilla", "standard")
    w.Click(w.sniper)
    H.eq(w.sniper:GetFrameStrata(), "HIGH", "the Sniper borrows the Marketplace's layer while clicked last")
    w.market:Hide()
    FM.LayerHidden(w.market)
    H.eq(w.sniper:GetFrameStrata(), "MEDIUM", "the Marketplace closed: the Sniper is Standard again")
    local FM2 = Setup("top", 7)
    H.eq(FM2.GetSettings().windowMarket, "standard", "a broken saved value: Standard")
    H.eq(FM2.GetSettings().windowSniper, "standard", "for the Sniper too")
end)

H.test("layers: a window opened from the settings is lifted above them until it is hidden (FRV-459)", function()
    for _, priority in ipairs({ "standard", "vanilla", "anything" }) do
        local FM, w = Setup(priority, "standard")
        -- Blizzard's settings panel: a toplevel window of the game in the HIGH layer (Blizzard_SettingsPanel.xml)
        local settings = w.env.CreateFrame("Frame", "SettingsPanel", w.env.UIParent)
        settings:SetToplevel(true)
        settings:SetFrameStrata("HIGH")
        settings:Show()
        w.Click(settings)
        H.eq(FM.LayerLifted(w.history), false, priority .. ": not lifted at first")
        FM.LayerLift(w.history)
        H.eq(FM.LayerLifted(w.history), true, priority .. ": lifted")
        H.eq(Above(w.history, settings), true, priority .. ": above the settings")
        w.Click(settings)
        H.eq(Above(w.history, settings), true, priority .. ": still above them after a click on them")
        w.Click(w.market)
        H.eq(Above(w.history, settings) and Above(w.history, w.market), true,
            priority .. ": and after a click on the Marketplace, above it too")
        w.history:Hide()
        FM.LayerHidden(w.history)
        H.eq(FM.LayerLifted(w.history), false, priority .. ": hidden: the lift ends")
        H.eq(w.history:GetFrameStrata(), w.market:GetFrameStrata(), priority .. ": the Marketplace's layer again")
        FM.LayerLift(w.history)
        H.eq(FM.LayerLifted(w.history), false, priority .. ": a hidden window is not lifted")
    end
end)

H.test("layers: the Marketplace lifted above the settings takes its other windows with it, until it is dropped (FRV-1354)", function()
    local FM, w = Setup("standard", "standard")
    FM.LayerLift(w.market)
    H.eq(w.market:GetFrameStrata(), "DIALOG", "lifted")
    H.eq(w.history:GetFrameStrata(), "DIALOG", "the item history with it")
    w.Click(w.history)
    H.eq(Above(w.history, w.market), true, "still above it")
    H.eq(w.sniper:GetFrameStrata(), "MEDIUM", "the Sniper where it was")
    FM.LayerDrop(w.market)
    H.eq(w.market:GetFrameStrata(), "MEDIUM", "dropped")
    H.eq(w.history:GetFrameStrata(), "MEDIUM", "and the item history")
    H.eq(Above(w.history, w.market), true, "above it again")
end)

-- Rule (AGENTS.md, Coding Rules): what a frame of the game tells of itself can be a secret value; it is checked
-- before it is looked at, and such a frame is left out
H.test("layers: a frame that answers with secret values is left out, without an error", function()
    local FM, w = Setup("vanilla", "standard")
    local env = w.env
    local SECRET = {}
    FM.IsSecret = function(value) return value == SECRET end
    w.Click(w.sniper)
    H.eq(Above(w.sniper, w.market), true, "the Sniper clicked: above the Marketplace")
    local function Elsewhere(frame)
        env.GetMouseFoci = function() return { frame } end
        env.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
        env.FlushTimers()
    end
    -- a unit frame's child: its parent is a secret
    local child = env.CreateFrame("Frame", nil, env.UIParent)
    function child:GetParent() return SECRET end
    Elsewhere(child)
    H.eq(Above(w.sniper, w.market), true, "a parent that is secret: nothing changes")
    -- a window whose layer and toplevel flag are secrets
    local window = env.CreateFrame("Frame", nil, env.UIParent)
    function window:GetFrameStrata() return SECRET end
    function window:IsToplevel() return SECRET end
    Elsewhere(window)
    H.eq(Above(w.sniper, w.market), true, "a secret layer: nothing changes")
    function window:GetFrameStrata() return "MEDIUM" end
    Elsewhere(window)
    H.eq(Above(w.sniper, w.market), true, "a secret toplevel flag: nothing changes")
    -- the list of mouse foci itself, and a region in it
    env.GetMouseFoci = function() return SECRET end
    env.FireEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
    Elsewhere(SECRET)
    H.eq(Above(w.sniper, w.market), true, "a secret focus: nothing changes")
    H.eq(#env.printed, 0, "and nothing was printed")
end)

-- FRV-597: the scale of the windows and "Reset window positions". A frame here as the client sees it: its size unscaled,
-- its anchor's offsets in its own scaled units, the screen 1920 x 1080
local function Sized(f, width, height, hang)
    function f:GetWidth() return width end
    function f:GetHeight() return height end
    function f:GetScale() return self.scale or 1 end
    function f:SetScale(scale) self.scale = scale end
    function f:ClearAllPoints() self.at = nil end
    function f:SetPoint(point, _, relPoint, x, y) self.at = { point, relPoint, x, y } end
    function f:GetPoint()
        if self.at then return self.at[1], nil, self.at[2], self.at[3], self.at[4] end
    end
    function f:GetClampRectInsets() return 0, 0, 0, -(hang or 0) end
    return f
end

local function Scaled(settings)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "ui/Layers.lua" })
    env.ForeverMarketDB = { settings = settings }
    FM.InitializeSavedData()
    env.WorldFrame = env.CreateFrame("Frame", "WorldFrame")
    Sized(env.UIParent, 1920, 1080)
    local w = {}
    w.market = Sized(env.CreateFrame("Frame", "Market", env.UIParent), 1000, 700, 60)
    w.sniper = Sized(env.CreateFrame("Frame", "Sniper", env.UIParent), 500, 400)
    w.history = Sized(env.CreateFrame("Frame", "History", env.UIParent), 400, 300)
    local s = FM.GetSettings()
    FM.LayerRegister(w.market, "market", true, function(f) FM.WindowRestore(f, s.tablePos, 0, 40) end)
    FM.LayerRegister(w.sniper, "sniper", true, function(f) FM.WindowRestore(f, s.snipePos, 300, 0) end)
    FM.LayerRegister(w.history, "market", nil, function(f) FM.WindowRestore(f, s.priceGraphPos, 0, 0) end)
    return FM, w, env
end

H.test("window scale: 100% by default, 70 to 130, the marketplace's for its other windows, the sniper's its own", function()
    local FM, w, env = Scaled({})
    H.same({ w.market:GetScale(), w.sniper:GetScale(), w.history:GetScale() }, { 1, 1, 1 }, "100%")
    H.same({ FM.SettingClamp("scaleMarket", "69"), FM.SettingClamp("scaleSniper", 131), FM.SettingClamp("scaleMarket", "85") },
        { 70, 130, 85 }, "the boxes' range")
    local s = FM.GetSettings()
    s.scaleMarket, s.scaleSniper = 130, 80
    FM.LayersApply()
    H.same({ w.market:GetScale(), w.history:GetScale(), w.sniper:GetScale() }, { 1.3, 1.3, 0.8 }, "each group its own")
    s.scaleMarket, s.scaleSniper = 20, 900
    FM.LayersApply()
    H.same({ w.market:GetScale(), w.sniper:GetScale() }, { 0.7, 1.3 }, "a broken saved value is clamped")
    -- a window never grows past the screen: 1080 / (700 + the 60 of the tabs under it) on a low screen of 900
    s.scaleMarket = 130
    Sized(env.UIParent, 1920, 900)
    env.FireEvent("DISPLAY_SIZE_CHANGED")
    H.eq(math.floor(w.market:GetScale() * 1000 + 0.5), 1184, "as far as it fits: 900 / 760")
    Sized(env.UIParent, 900, 700)
    env.FireEvent("UI_SCALE_CHANGED")
    H.eq(w.market:GetScale(), 1, "never under 100% for that")
end)

-- FRV-720: the marketplace is made when it first opens; its item history can open before it
H.test("window scale: before the marketplace was opened its other windows fit the screen too", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua",
        "scan/Snapshot.lua", "scan/Ledger.lua", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua",
        "trade/picks/", "trade/Upgrades.lua", "ui/Layers.lua", "ui/UpgradeChecks.lua", "ui/Upgrades.lua", "ui/Chart.lua", "ui/Database.lua",
        H.MARKET_TABLE })
    env.ForeverMarketDB = { settings = { scaleMarket = 130 } }
    FM.InitializeSavedData()
    Sized(env.UIParent, 1366, 768)
    H.same({ FM.TableSize() }, { 960, 618, 32 }, "the marketplace's size and its tabs")
    local history = Sized(env.CreateFrame("Frame", "History", env.UIParent), 760, 640)
    FM.LayerRegister(history, "market")
    local scale = history:GetScale()
    H.eq(math.floor(scale * 1000 + 0.5), 1182, "as far as the marketplace fits: 768 / 650")
    H.eq(640 * scale <= 768, true, "the item history within the screen")
    local market = Sized(env.CreateFrame("Frame", "Market", env.UIParent), 960, 618, 32)
    FM.LayerRegister(market, "market", true)
    H.same({ history:GetScale(), market:GetScale() }, { scale, scale }, "the same once the marketplace is there")
    FM.GetSettings().tableTabSize = "tiny"
    H.same({ FM.TableSize() }, { 960, 618, 24 }, "smaller tabs hang less")
    FM.GetSettings().scaleMarket = 100
    FM.LayersApply()
    H.same({ history:GetScale(), market:GetScale() }, { 1, 1 }, "100% stays 100%")
end)

H.test("window scale: a window stays where it is, its saved place is the same at every scale", function()
    local FM, w = Scaled({ tablePos = { "TOPLEFT", "TOPLEFT", 130, -260 } })
    FM.WindowRestore(w.market, FM.GetSettings().tablePos, 0, 40)
    H.same(w.market.at, { "TOPLEFT", "TOPLEFT", 130, -260 }, "at 100%: as saved")
    FM.GetSettings().scaleMarket = 130
    FM.LayersApply()
    H.same(w.market.at, { "TOPLEFT", "TOPLEFT", 100, -200 }, "at 130%: the same place in its own units")
    H.same(FM.WindowPoint(w.market), { "TOPLEFT", "TOPLEFT", 130, -260 }, "saved as before")
    function w.market:GetLeft() return 100 end
    function w.market:GetRight() return 1100 end
    function w.market:GetTop() return 500 end
    H.same({ FM.WindowEdges(w.market) }, { 130, 1430, 650 }, "its edges on the screen")
end)

H.test("window scale: changed in combat on a protected window, applied after it", function()
    local FM, w, env = Scaled({})
    local combat = true
    env.InCombatLockdown = function() return combat end
    function w.sniper:IsProtected() return true end
    FM.GetSettings().scaleSniper, FM.GetSettings().scaleMarket = 80, 90
    FM.LayersApply()
    H.same({ w.sniper:GetScale(), w.market:GetScale() }, { 1, 0.9 }, "the protected one waits, the other does not")
    combat = false
    env.FireEvent("PLAYER_REGEN_ENABLED")
    H.eq(w.sniper:GetScale(), 0.8, "after the fight")
end)

H.test("reset window positions: the seven saved places go, nothing else, and the windows move back", function()
    local PLACES = { "tablePos", "snipePos", "tableFiltersPos", "tableStickyPos", "priceGraphPos", "helpPos", "watchDialogPos" }
    local saved = { scaleMarket = 80, windowSniper = "vanilla" }
    for _, key in ipairs(PLACES) do saved[key] = { "TOPLEFT", "TOPLEFT", 10, -10 } end
    local FM, w = Scaled(saved)
    H.same(FM.WINDOW_PLACES, PLACES, "the list")
    local s = FM.GetSettings()
    FM.WindowRestore(w.market, s.tablePos, 0, 40)
    FM.WindowRestore(w.sniper, s.snipePos, 300, 0)
    FM.WindowPlacesReset()
    for _, key in ipairs(PLACES) do H.eq(s[key], nil, key) end
    H.same({ s.scaleMarket, s.windowSniper }, { 80, "vanilla" }, "the scale and the priority stay")
    H.same({ w.market.at, w.sniper.at }, { { "CENTER", "CENTER", 0, 50 }, { "CENTER", "CENTER", 300, 0 } },
        "the windows where a new install opens them, at once")
end)

-- Every window that saves a place saves it under a key the reset knows
H.test("reset window positions: no window of the AddOn saves a place the list does not know", function()
    local FM = Scaled({})
    local known = {}
    for _, key in ipairs(FM.WINDOW_PLACES) do known[key] = true end
    local p = assert(io.popen("grep -rhoE 'ettings(\\(\\))?\\.[a-zA-Z]+Pos\\>' addons/ForeverFreeMarket --include='*.lua'"))
    local seen, found = {}, 0
    for line in p:lines() do
        local key = line:match("(%a+)$")
        if not seen[key] then seen[key], found = true, found + 1 end
        H.eq(known[key], true, "in the list: " .. tostring(key))
    end
    p:close()
    H.eq(found, #FM.WINDOW_PLACES, "each of the list is in use")
end)

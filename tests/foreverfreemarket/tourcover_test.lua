-- ForeverFreeMarket's guided tour over the windows it explains (FRV-1169): ui/TourCover.lua, the driver of ui/Tour.lua, the
-- held layer of ui/Layers.lua, the sniper's pause (scan/sniper/Control.lua) and the example row (ui/table/Example.lua) on
-- the whole AddOn, its windows built with real places (tests/lib/geometry.lua).
-- Rules:
--   * while a step explains the marketplace, the Buying page or the sniper window, that window is covered whole, its tabs
--     too: every point of it lies under one mouse-taking frame, grey but for the part explained; Blizzard's own parts of
--     the Auction House window (title bar, X, gold, tabs) stay free; a step that waits for a click covers nothing
--   * the window stands above every other one at each pair of priorities, whichever was clicked last, and is back in its
--     own layer afterwards
--   * our open tooltip closes, an input loses the cursor and an open menu goes as the step starts; the page's key and
--     Shift tooltips do nothing under the cover
--   * every end leaves nothing: X, Stop, Done, Skip and Next to a step without a cover, a fight, the window closed, the AH
--     closed, /reload, an error: no cover, no held window, no paused sniper, no example row. Open help lifts the cover
--   * between two steps the cover stays, at most a second without a bubble
--   * the sniper first opened at the AH during its steps: paused, the wheel step shows, it goes on by itself afterwards; a
--     stop of its own stays one
--   * a list without a row shows the example row, which is in no list or plan; with a row the first one is explained
--   * the cover follows the window to its first place and to another scale
-- What the grey looks like and that the client's mouse stays out is the in-game test's job.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("ah_window")

local ADDON = "addons/ForeverFreeMarket"
local HEIGHT = { MEDIUM = 1, HIGH = 2, DIALOG = 3, FULLSCREEN = 4, FULLSCREEN_DIALOG = 5 }

-- C_Timer.After by the test clock
local function Timers(env)
    local queue = {}
    env.C_Timer.After = function(delay, fn) queue[#queue + 1] = { at = env.clock + (tonumber(delay) or 0), fn = fn } end
    function env.Settle()
        for _ = 1, 100000 do
            local due
            for i, timer in ipairs(queue) do
                if timer.at <= env.clock then
                    due = i
                    break
                end
            end
            if not due then return end
            table.remove(queue, due).fn()
        end
        error("timers keep queueing new timers")
    end
end

-- The AddOn logged in; saved: the account's data of an earlier session (a /reload)
local function Load(saved)
    local FM, env = H.LoadAddon(ADDON, {})
    UI.Install(env, { geometry = true })
    Timers(env)
    env.made = {} -- every frame the AddOn makes
    local create = env.CreateFrame
    env.CreateFrame = function(...)
        local frame = create(...)
        env.made[#env.made + 1] = frame
        return frame
    end
    env.ForeverMarketDB = saved
    env.GetMoney = function() return 1000000 end
    env.GetCurrentKeyBoardFocus = function()
        for _, box in ipairs(env.focusable) do
            if box:HasFocus() then return box end
        end
    end
    for _, file in ipairs(AH.FILES) do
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
    if not env.AuctionHouseFrame then AH.Frame(env) end
    env.AuctionHouseFrame:Show()
    env.FireEvent("AUCTION_HOUSE_SHOW")
    env.Settle()
end

local function CloseAH(env)
    env.AuctionHouseFrame:Hide()
    env.FireEvent("AUCTION_HOUSE_CLOSED")
    env.Settle()
end

-- Looks of the driver for seconds of the test clock
local function Look(FM, env, seconds)
    for _ = 1, math.ceil((seconds or 1) / 0.2) do
        env.clock = env.clock + 0.2
        env.Settle()
        FM.TourTick()
    end
end

-- The tour at a step, its windows open: table (a tab's id), ah, page (Buying), snipe; snapshot saved unless scan = false
local function At(id, spec)
    local FM, env = Load()
    if spec.scan ~= false then FM.R().last = { t = env.clock, fp = {}, source = "fm" } end
    if spec.ah then OpenAH(env) end
    if spec.table then FM.OpenTable(spec.table) end
    if spec.page then H.eq(FM.AHTabSelect(spec.page), true, "(the page)") end
    env.Settle()
    FM.TourCommand("restart")
    local tour = FM.Tour()
    tour.step = id
    if spec.snipe then FM.ShowSnipe() end
    Look(FM, env)
    if id == "rows" and spec.scan == false then
        env.exampleRow = FM.TableExample(true) -- the frame on screen, for Clean
        H.eq(env.exampleRow:IsShown(), true, "(the example row)")
    end
    if not spec.waits then
        H.eq(FM.TourBubble.Current() and FM.TourBubble.Current().step, id, "(the step shows)")
    end
    return FM, env, tour
end

-- Nothing of a step left: no blocker, no window in front, no example row, the sniper not paused
local function Clean(FM, env, what)
    local row = env.exampleRow and env.exampleRow:IsShown() or false
    if env.exampleRow then H.eq(env.ForeverMarketTable.empty.alpha, 1, what .. ": the empty tab's text is back") end
    H.same({ #FM.TourCover.Blockers(), FM.TourCover.Window(), row, FM.TourPausesSniper() }, { 0, nil, false, false }, what)
    for _, name in ipairs({ "ForeverMarketTable", "ForeverMarketSnipe" }) do
        local frame = env[name]
        if frame then
            H.eq(FM.LayerHeld(frame), false, what .. ": " .. name .. " not held")
            H.eq(frame:GetFrameStrata() ~= "FULLSCREEN", true, what .. ": " .. name .. " in its own layer")
        end
    end
    if FM.ahOpen and FM.SnipeShown() and not FM.SnipeHalted() then
        H.eq(FM.SnipeIsActive(), true, what .. ": the sniper goes on")
    end
end

-- The blockers over a point of the screen, and whether it is grey there
local function Over(FM, x, y)
    local n, grey = 0, 0
    for _, b in ipairs(FM.TourCover.Blockers()) do
        if x > b:GetLeft() and x < b:GetRight() and y > b:GetBottom() and y < b:GetTop() then
            n = n + 1
            for _, side in ipairs(b.sides) do
                if side:IsShown() and x > side:GetLeft() and x < side:GetRight() and y > side:GetBottom() and y < side:GetTop() then
                    grey = grey + 1
                end
            end
        end
    end
    return n, grey
end

-- Every point of a rectangle (on a grid) lies under one blocker; grey outside the hole, bright in it
local function Covered(FM, rect, hole, what)
    local wrong
    for i = 1, 40 do
        for k = 1, 40 do
            local x = rect.left + (rect.right - rect.left) * (i - 0.5) / 40
            local y = rect.bottom + (rect.top - rect.bottom) * (k - 0.5) / 40
            local bright = hole and x > hole.left - 5 and x < hole.right + 5 and y > hole.bottom - 5 and y < hole.top + 5
            local n, grey = Over(FM, x, y)
            if n ~= 1 or grey ~= (bright and 0 or 1) then
                wrong = wrong or string.format("%d, %d: %d blockers, %d grey", x, y, n, grey)
            end
        end
    end
    H.eq(wrong, nil, what)
end

local function RectOf(FM, id) return FM.TourRegionRect(FM.TourRegion(id)) end

---------------------------------------------------------------- the cover

H.test("tour cover: the marketplace and its tabs are covered whole, only the part explained is bright", function()
    for _, id in ipairs({ "table-intro", "tabs", "picks-plan", "picks-budget", "picks-refresh", "done" }) do
        local FM, env = At(id, { table = "picks" })
        local hole = RectOf(FM, FM.TourStep(id).anchor)
        Covered(FM, RectOf(FM, "table.window"), hole, id .. ": the window")
        Covered(FM, RectOf(FM, "table.tabs"), hole, id .. ": the tabs")
        for _, b in ipairs(FM.TourCover.Blockers()) do
            H.same({ b:GetFrameStrata(), b.mouseWheel, b:GetFrameLevel() < env.ForeverMarketTourHighlight:GetFrameLevel() },
                { "FULLSCREEN_DIALOG", true, true }, id .. ": above the window, takes the wheel, under the outline")
        end
        H.eq(env.ForeverMarketTable:GetFrameStrata(), "FULLSCREEN", id .. ": the window in front")
    end
end)

H.test("tour cover: on Buying our page is covered, Blizzard's title bar, X, gold and tabs stay free", function()
    for _, id in ipairs({ "buy-list", "buy-listings" }) do
        local FM, env = At(id, { ah = true, page = "buy" })
        local ah = env.AuctionHouseFrame
        local hole = RectOf(FM, FM.TourStep(id).anchor)
        Covered(FM, RectOf(FM, "table.buyGround"), hole, id .. ": the page")
        Covered(FM, RectOf(FM, "table.buySearch"), hole, id .. ": the search line")
        local left, top, bottom, right = ah:GetLeft(), ah:GetTop(), ah:GetBottom(), ah:GetRight()
        H.eq((Over(FM, right - 12, top - 12)), 0, id .. ": the X")
        H.eq((Over(FM, left + 30, top - 30)), 0, id .. ": the portrait")
        H.eq((Over(FM, left + 60, bottom + 14)), 0, id .. ": the gold")
        H.eq((Over(FM, left + 60, bottom - 14)), 0, id .. ": the tabs")
        local page = FM.TourRegion("table.buyPage")
        H.same({ page:GetFrameStrata(), ah:GetFrameStrata() }, { "FULLSCREEN", "MEDIUM" }, id .. ": our page in front, not the AH's window")
        H.same({ FM.TourCovers(page), FM.TourCovers(ah) }, { true, false }, id .. ": what counts as covered")
        -- the action key (Space) runs the page's Buy button: not while the page is covered
        local buy, clicks = FM.AHPageView("buy").frame.buyBar.buy, 0
        buy:SetScript("OnClick", function() clicks = clicks + 1 end)
        buy:SetEnabled(true)
        local key = env.ForeverMarketActionKeyButton
        UI.Fire(key, "OnClick", "LeftButton", true)
        UI.Fire(key, "OnClick", "LeftButton", false)
        H.eq(clicks, 0, id .. ": the action key buys nothing")
        FM.TourCommand("stop")
        H.same({ page:GetFrameStrata(), #FM.TourCover.Blockers() }, { "MEDIUM", 0 }, id .. ": back in the AH's layer")
        buy:SetEnabled(true)
        UI.Fire(key, "OnClick", "LeftButton", true)
        H.eq(clicks, 1, id .. ": the key works again")
    end
end)

H.test("tour cover: a step that waits for a click of the player covers nothing", function()
    for id, spec in pairs({ ["open-table"] = { ah = true }, ["first-scan"] = { ah = true, scan = false },
        ["sniper-open"] = { ah = true, table = "picks" } }) do
        local FM = At(id, spec)
        H.same({ #FM.TourCover.Blockers(), FM.TourCover.Window() }, { 0, nil }, id)
    end
end)

H.test("tour cover: an open tooltip of the window, a menu and the cursor in an input go as the step starts", function()
    local FM, env = At("welcome", { table = "picks", waits = true })
    local search = env.ForeverMarketTable.search
    local hidden, closed, owner = 0, 0, search
    env.GameTooltip = setmetatable({ GetOwner = function() return owner end, Hide = function() hidden = hidden + 1 end },
        { __index = function() return function() end end })
    env.Menu = { GetManager = function() return { CloseMenus = function() closed = closed + 1 end } end }
    search:SetFocus()
    FM.Tour().step = "table-intro"
    Look(FM, env)
    H.same({ hidden, closed, search:HasFocus() }, { 1, 1, false }, "closed once, the input without the cursor")
    search:SetFocus()
    Look(FM, env, 0.4)
    UI.Fire(env.ForeverMarketTour, "OnUpdate", 0.3)
    H.same({ hidden, search:HasFocus() }, { 1, false }, "an input that takes the cursor again loses it")
    -- another window's tooltip is left alone
    FM.TourCommand("stop")
    owner = env.UIParent
    FM.TourCommand("restart")
    FM.Tour().step = "table-intro"
    Look(FM, env)
    H.eq(hidden, 1, "a tooltip of another window stays")
end)

-- The marketplace and the sniper window over each other: the one the step is not about is not covered, and its tooltip
-- would lie over the bubble as the first one's did
H.test("tour cover: no tooltip of the other window either while a step shows, and they are back afterwards", function()
    for _, spec in ipairs({ { "sniper-add", "ForeverMarketTable" }, { "picks-plan", "ForeverMarketSnipe" },
        { "buy-list", "ForeverMarketSnipe", "buy" } }) do
        local FM, env = At(spec[1], { ah = true, table = not spec[3] and "picks" or nil, page = spec[3], snipe = true })
        local owner = env.CreateFrame("Button", nil, env.CreateFrame("Frame", nil, env[spec[2]]))
        env.GameTooltip = setmetatable({ GetOwner = function() return owner end, Hide = function() owner = nil end },
            { __index = function() return function() end end })
        local chart = FM.ChartTooltip("ForeverMarketTestTip")
        chart:Show()
        -- (OnUpdate runs only while the frame is shown)
        local function Frame() if FM.TourCover.watch:IsVisible() then UI.Fire(FM.TourCover.watch, "OnUpdate", 0.01) end end
        Frame()
        H.same({ owner, chart:IsShown() }, { nil, false }, spec[1] .. ": closed in the next frame")
        owner = env.CreateFrame("Button", nil, env.UIParent)
        local other = owner
        Frame()
        H.eq(owner == other, true, spec[1] .. ": a tooltip of no window of ours stays")
        FM.TourCommand("stop")
        owner = env.CreateFrame("Button", nil, env[spec[2]])
        Frame()
        H.eq(owner ~= nil, true, spec[1] .. ": they show again after the tour")
    end
end)

-- Our parts in Blizzard's windows: an item's tooltip on a page of the Auction House window belongs to a frame at that window's
-- edge, not to the row, and our buttons stand in its title bar
H.test("tour cover: no tooltip of our parts in Blizzard's windows either; Blizzard's own stay", function()
    local FM, env = At("sniper-add", { ah = true, page = "buy", snipe = true })
    local owner
    env.GetBindingKey = env.GetBindingKey or function() end
    env.GameTooltip = setmetatable({ GetOwner = function() return owner end, Hide = function() owner = nil end,
        SetOwner = function(_, frame) owner = frame end, IsOwned = function(_, frame) return owner == frame end },
        { __index = function() return function() end end })
    local function Left()
        UI.Fire(FM.TourCover.watch, "OnUpdate", 0.01)
        return owner
    end
    H.eq(FM.TourCover.watch:IsVisible(), true, "(covered)")
    local page = FM.TourRegion("table.buyPage")
    local row = env.CreateFrame("Button", nil, page)
    row:SetPoint("TOPLEFT", page, "TOPLEFT", 10, -100)
    row:SetSize(200, 20)
    FM.AHItemTooltip(row, "item:14047", function() end)
    H.same({ owner ~= nil and owner ~= row, owner and owner:GetParent() == env.AuctionHouseFrame }, { true, true },
        "(it belongs to the frame at the window's edge)")
    H.eq(Left(), nil, "an item on the Buying page")
    for _, id in ipairs({ "ah.table", "ah.scan", "ah.snipe" }) do
        UI.Fire(FM.TourRegion(id), "OnEnter")
        H.eq(owner, FM.TourRegion(id), "(" .. id .. " shows one)")
        H.eq(Left(), nil, id)
    end
    local blizzards = env.CreateFrame("Button", nil, env.AuctionHouseFrame)
    owner = blizzards
    H.eq(Left() == blizzards, true, "a tooltip of Blizzard's own part stays")
end)

-- Every frame of the AddOn that answers the mouse with a tooltip has to be known as ours, wherever it lies: a new window or
-- a new part in one of Blizzard's that is not would lay its tooltips over the bubble
H.test("tour cover: every frame with a hover script lies in a window or a part known as ours", function()
    local FM, env = Load()
    FM.R().last = { t = env.clock, fp = {}, source = "fm" }
    OpenAH(env)
    FM.OpenTable("picks")
    for id, tab in pairs(FM.TableUI.TAB_BY_ID) do
        if tab.ahPage then FM.AHTabSelect(id) elseif FM.TableTabVisible(id) then FM.OpenTable(id) end
        env.Settle()
    end
    FM.ShowSnipe()
    env.Settle()
    local checked, strange = 0, {}
    for _, frame in ipairs(env.made) do
        if frame.scripts and (frame.scripts.OnEnter or #(frame.hooks and frame.hooks.OnEnter or {}) > 0) then
            local at, ours = frame, false
            while type(at) == "table" and at.GetParent and not ours do
                ours = FM.LayerOurs(at) or at == env.ForeverMarketTour
                at = at:GetParent()
            end
            checked = checked + 1
            if not ours then
                strange[#strange + 1] = (frame:GetName() or "?") .. " in "
                    .. (frame:GetParent() and frame:GetParent():GetName() or "?")
            end
        end
    end
    H.eq(checked > 50, true, "(the frames, " .. checked .. ")")
    H.same(strange, {}, "each is ours (FM.LayerRegister or FM.LayerGuest, ui/Layers.lua)")
end)

---------------------------------------------------------------- in front

H.test("tour cover: the step's window is in front at each priority, whichever was clicked last, then in its own layer again", function()
    for _, market in ipairs({ "standard", "vanilla", "anything" }) do
        for _, sniper in ipairs({ "standard", "vanilla", "anything" }) do
            for _, spec in ipairs({ { "sniper-add", "ForeverMarketSnipe", "ForeverMarketTable" },
                { "table-intro", "ForeverMarketTable", "ForeverMarketSnipe" } }) do
                local what = spec[1] .. ", " .. market .. " / " .. sniper
                local FM, env = At("welcome", { ah = true, table = "picks", snipe = true, waits = true })
                local s = FM.GetSettings()
                s.windowMarket, s.windowSniper = market, sniper
                FM.LayersApply()
                local mine, other = env[spec[2]], env[spec[3]]
                FM.LayerClicked(other)
                local before = mine:GetFrameStrata()
                FM.Tour().step = spec[1]
                Look(FM, env)
                H.eq(HEIGHT[mine:GetFrameStrata()] > HEIGHT[other:GetFrameStrata()], true, what .. ": in front")
                FM.LayerClicked(other)
                H.eq(HEIGHT[mine:GetFrameStrata()] > HEIGHT[other:GetFrameStrata()], true, what .. ": also after a click on the other")
                FM.TourCommand("stop")
                H.eq(mine:GetFrameStrata(), before, what .. ": in its own layer again")
            end
        end
    end
end)

---------------------------------------------------------------- every end

-- Each way a step ends or is interrupted, on a step of the marketplace and one of the sniper
H.test("tour cover: X, Stop, Skip, Done, a fight, the window or the AH closed and an error leave nothing behind", function()
    local ends = {
        X = function(FM, env) UI.Fire(env.ForeverMarketTour.close, "OnClick") end,
        ["/ffm tutorial stop"] = function(FM) FM.TourCommand("stop") end,
        ["Start over"] = function(FM)
            FM.TourCommand("restart")
            H.eq(#FM.TourCover.Blockers(), 0, "at once")
            FM.TourCommand("stop")
        end,
        ["/ffm tutorial reset"] = function(FM) FM.TourCommand("reset") end,
        ["a fight"] = function(FM, env)
            env.FireEvent("PLAYER_REGEN_DISABLED")
            H.eq(#FM.TourCover.Blockers(), 0, "at once")
            env.InCombatLockdown = function() return true end
            Look(FM, env)
            H.eq(#FM.TourCover.Blockers(), 0, "and during it")
            env.InCombatLockdown = function() return false end
            env.FireEvent("PLAYER_REGEN_ENABLED")
            FM.TourCommand("stop")
        end,
        ["an error"] = function(FM, env)
            FM.TourWorld = function() error("broken") end
            Look(FM, env, 0.2)
            H.eq(FM.Tour().state, "closed", "the tour is over")
            H.eq(env.printed[#env.printed]:find("broken", 1, true) ~= nil, true, "and says why")
        end,
    }
    for name, End in pairs(ends) do
        for _, spec in ipairs({ { "picks-plan", "ForeverMarketTable" }, { "sniper-wheel", "ForeverMarketSnipe" },
            { "rows", "ForeverMarketTable", true } }) do
            -- (rows: away from the AH and without a scan, so with the example row)
            local FM, env = At(spec[1], spec[3] and { table = "picks", scan = false }
                or { ah = true, table = "picks", snipe = true })
            H.same({ #FM.TourCover.Blockers() > 0, FM.TourCover.Window() == env[spec[2]] }, { true, true }, "(covered)")
            End(FM, env)
            Clean(FM, env, name .. " at " .. spec[1])
        end
    end
    -- Done, the last step's button
    local FM, env, tour = At("done", { ah = true, table = "picks", snipe = true })
    UI.Fire(env.ForeverMarketTour.primary, "OnClick")
    H.eq(tour.state, "done", "(done)")
    Clean(FM, env, "Done")
    -- Skip on "The sniper": the chapter is passed, and with it the pause
    FM, env, tour = At("sniper-open", { ah = true })
    H.eq(FM.TourPausesSniper(), true, "(waits for the sniper window, which would open paused)")
    UI.Fire(env.ForeverMarketTour.skip, "OnClick")
    H.eq(tour.step, "done", "(the chapter passed)")
    FM.ShowSnipe()
    Look(FM, env, 0.2)
    H.same({ FM.TourPausesSniper(), FM.SnipeIsActive() }, { false, true }, "Skip: the sniper runs")
end)

H.test("tour cover: closing the window takes the cover at once, opening it again brings the step back", function()
    for _, spec in ipairs({ { "picks-plan", "ForeverMarketTable" }, { "sniper-wheel", "ForeverMarketSnipe" } }) do
        local FM, env = At(spec[1], { ah = true, table = "picks", snipe = true })
        env[spec[2]]:Hide() -- Esc
        H.same({ #FM.TourCover.Blockers(), FM.TourCover.Window(), FM.LayerHeld(env[spec[2]]) }, { 0, nil, false }, spec[1] .. ": at once")
        Look(FM, env)
        H.same({ FM.TourBubble.Shown(), #FM.TourCover.Blockers() }, { false, 0 }, spec[1] .. ": the tour waits")
        env[spec[2]]:Show()
        Look(FM, env)
        H.same({ FM.TourBubble.Shown(), FM.TourCover.Window() == env[spec[2]] }, { true, true }, spec[1] .. ": back")
    end
end)

H.test("tour cover: the Auction House closed during the Buy steps, and its page in its own layer the next time", function()
    local FM, env = At("buy-list", { ah = true, page = "buy" })
    local page = FM.TourRegion("table.buyPage")
    CloseAH(env)
    Look(FM, env, 0.2)
    H.same({ #FM.TourCover.Blockers(), FM.TourCover.Window(), page:GetFrameStrata() }, { 0, nil, "MEDIUM" }, "nothing left")
end)

H.test("tour cover: a /reload in the middle of a step starts clean and goes on at the step", function()
    local FM, env = At("sniper-add", { ah = true, snipe = true })
    local saved = env.ForeverMarketDB
    FM, env = Load(saved)
    H.same({ FM.Tour().state, FM.Tour().step }, { "active", "sniper-add" }, "(the saved step)")
    H.same({ #FM.TourCover.Blockers(), FM.TourCover.Window() }, { 0, nil }, "nothing covered")
    env.FireEvent("PLAYER_ENTERING_WORLD")
    FM.TourCommand("stop")
    OpenAH(env)
    FM.ShowSnipe()
    Clean(FM, env, "after the stop")
end)

H.test("tour cover: Next keeps the window covered until the next bubble, at most a second", function()
    local FM, env, tour = At("table-intro", { table = "picks" })
    UI.Fire(env.ForeverMarketTour.primary, "OnClick")
    H.same({ tour.step, FM.TourBubble.Shown(), #FM.TourCover.Blockers() > 0, FM.LayerHeld(env.ForeverMarketTable) },
        { "tabs", false, true, true }, "between the two: covered and in front")
    Look(FM, env)
    H.same({ FM.TourBubble.Current().step, #FM.TourCover.Blockers() > 0 }, { "tabs", true }, "the next step")
    -- no look comes (nothing brings a bubble): gone by itself
    UI.Fire(env.ForeverMarketTour.primary, "OnClick")
    env.clock = env.clock + 1.1
    env.Settle()
    H.same({ #FM.TourCover.Blockers(), FM.LayerHeld(env.ForeverMarketTable) }, { 0, false }, "a second without a bubble")
    -- the step after the last covered one waits for the Auction House: nothing stays covered
    FM, env, tour = At("picks-refresh", { table = "picks" })
    UI.Fire(env.ForeverMarketTour.primary, "OnClick")
    Look(FM, env, 0.2)
    H.same({ tour.step, #FM.TourCover.Blockers(), FM.LayerHeld(env.ForeverMarketTable) }, { "buy-go", 0, false }, "buy-go")
end)

H.test("tour cover: Open help on the last step lifts the cover, so the help page is in front", function()
    local FM, env = At("done", { table = "picks" })
    H.eq(#FM.TourCover.Blockers() > 0, true, "(covered)")
    UI.Fire(env.ForeverMarketTour.extra, "OnClick")
    Look(FM, env)
    UI.Fire(env.ForeverMarketTour, "OnUpdate", 0.3)
    H.same({ FM.TourBubble.Shown(), #FM.TourCover.Blockers(), FM.LayerHeld(env.ForeverMarketTable) }, { true, 0, false },
        "the step stays up without its cover")
    H.eq(env.ForeverMarketHelp and env.ForeverMarketHelp:IsShown(), true, "the help page")
end)

---------------------------------------------------------------- the sniper

H.test("tour cover: the sniper first opened at its step is paused, buys nothing, and goes on after the chapter", function()
    local FM, env, tour = At("sniper-open", { ah = true })
    H.eq(#FM.TourCover.Blockers(), 0, "(it waits for the window)")
    FM.ShowSnipe()
    H.same({ FM.SnipeIsActive(), (FM.SnipeStatus()) }, { false, "Paused during the tutorial." }, "from its first moment")
    Look(FM, env)
    H.eq(FM.TourBubble.Current().step, "sniper-wheel", "the wheel step shows")
    for _, id in ipairs({ "sniper-add", "sniper-budget" }) do
        UI.Fire(env.ForeverMarketTour.primary, "OnClick")
        Look(FM, env)
        H.same({ FM.TourBubble.Current().step, FM.SnipeIsActive() }, { id, false }, id .. ": still paused")
    end
    UI.Fire(env.ForeverMarketTour.primary, "OnClick")
    H.same({ tour.step, FM.SnipeIsActive() }, { "done", true }, "it goes on by itself")
end)

H.test("tour cover: a sniper that runs stops at the sniper's steps; one that stopped by itself stays stopped after them", function()
    local FM, env = At("welcome", { ah = true, snipe = true, waits = true })
    H.eq(FM.SnipeIsActive(), true, "(it runs)")
    FM.Tour().step = "sniper-add"
    Look(FM, env, 0.2)
    H.eq(FM.SnipeIsActive(), false, "paused")
    FM.SnipeStart()
    H.eq(FM.SnipeIsActive(), false, "nothing starts it meanwhile")
    FM.TourCommand("stop")
    H.eq(FM.SnipeIsActive(), true, "on again")
    -- /ffm tour show of a sniper step pauses it too, its button ends that
    FM.TourCommand("show sniper-wheel")
    H.same({ FM.SnipeIsActive(), #FM.TourCover.Blockers() > 0 }, { false, true }, "/ffm tour show")
    UI.Fire(env.ForeverMarketTour.primary, "OnClick")
    Clean(FM, env, "its button")
    -- a fight ends it as well, and in one it covers nothing
    FM.TourCommand("show sniper-wheel")
    env.FireEvent("PLAYER_REGEN_DISABLED")
    Clean(FM, env, "a fight during /ffm tour show")
    env.InCombatLockdown = function() return true end
    FM.TourCommand("show sniper-wheel")
    H.eq(#FM.TourCover.Blockers(), 0, "/ffm tour show in a fight")
end)

---------------------------------------------------------------- the example row

H.test("tour cover: without a row the marketplace shows an example one for its step only", function()
    local FM, env = At("rows", { table = "picks", scan = false })
    local row = FM.TableExample(true)
    H.eq(row:IsVisible(), true, "on screen")
    local v, tab = FM.TableUI.view, FM.TableUI.TAB_BY_ID.picks
    local empty = {}
    for i, col in ipairs(tab.columns) do
        if not col.status and (row.cells[i]:GetText() or "") == "" then empty[#empty + 1] = col.title end
    end
    H.same(empty, {}, "a text in every column")
    H.eq(row.cells[2]:GetText():find("Example", 1, true) ~= nil, true, "marked as an example")
    H.eq(row.steps:IsShown() and row.steps:GetText() ~= "", true, "its steps line")
    H.same({ #(v.rowsCache or {}), FM.trade and #(FM.trade.picks or {}) or 0 }, { 0, 0 }, "in no list and no plan")
    local rect = FM.TourRegionRect(row)
    Covered(FM, RectOf(FM, "table.window"), rect, "the bright part is the example row")
    H.eq(env.ForeverMarketTourHighlight:IsShown(), true, "outlined")
    H.eq(env.ForeverMarketTable.empty.alpha, 0, "the empty tab's text gives way")
    UI.Fire(env.ForeverMarketTour.primary, "OnClick")
    H.same({ row:IsShown(), env.ForeverMarketTable.empty.alpha }, { false, 1 }, "gone with the step")
end)

H.test("tour cover: the example row has a text in every column of every tab of the marketplace", function()
    local FM, env = Load()
    FM.OpenTable("picks")
    env.Settle()
    local checked = 0
    for id, tab in pairs(FM.TableUI.TAB_BY_ID) do
        if not tab.ahPage and not tab.graph and not tab.gearOf and FM.TableTabVisible(id) then
            FM.OpenTable(id)
            env.Settle()
            local row = FM.TableExample(true)
            H.eq(row ~= nil, true, id .. ": shown")
            local named = 0
            for i, cell in ipairs(row.cells) do
                local col = FM.TableUI.CurrentTab(FM.TableUI.view).columns[i]
                if cell:IsShown() and not col.status then
                    H.eq((cell:GetText() or "") ~= "", true, id .. ": " .. col.title)
                    if cell:GetText():find("Example", 1, true) then named = named + 1 end
                end
            end
            H.eq(named >= 1, true, id .. ": marked as an example")
            checked = checked + 1
        end
    end
    H.eq(checked >= 5, true, "(the tabs)")
    FM.OpenTable("perf")
    env.Settle()
    H.eq(FM.TableExample(true), nil, "none on Profit's graph")
end)

---------------------------------------------------------------- the window moves

H.test("tour cover: it follows the window to its first place and to another scale", function()
    local FM, env = At("table-intro", { table = "picks" })
    local f = env.ForeverMarketTable
    f:ClearAllPoints()
    f:SetPoint("CENTER", env.UIParent, "CENTER", 200, -100)
    UI.Fire(env.ForeverMarketTour, "OnUpdate", 0.3)
    Covered(FM, RectOf(FM, "table.window"), RectOf(FM, "table.status"), "moved")
    FM.WindowPlacesReset()
    UI.Fire(env.ForeverMarketTour, "OnUpdate", 0.3)
    Covered(FM, RectOf(FM, "table.window"), RectOf(FM, "table.status"), "Reset window positions")
    -- another scale: the frame's own units shrink, FM.TourRegionRect turns them into the screen's
    for _, id in ipairs({ "table.window", "table.tabs", "table.status" }) do
        FM.TourRegion(id).GetEffectiveScale = function() return 0.8 end
    end
    UI.Fire(env.ForeverMarketTour, "OnUpdate", 0.3)
    Covered(FM, RectOf(FM, "table.window"), RectOf(FM, "table.status"), "scaled")
end)

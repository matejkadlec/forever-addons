-- ForeverMarket ui/table/Render.lua: what each tab of the marketplace shows above and under its table (FRV-639), on the
-- window built as the game builds it: every Lua file of the .toc on the richer frames of tests/lib/ui_stubs.lua, one
-- scan saved, the Auction House open (Buy, Sell and Auctions show only then).
-- Rules:
--   * a tab shows the same controls whatever tab was shown before it: every pair of tabs, Items' lists (Watchlist,
--     Favorites, Ignored and the Gear view of the last two) and Learn's Level up counted as tabs of their own
--   * every control that belongs to one tab or a few (OWNERS) is shown on those and on no other
--   * the Profit tab shows none of them: Picks' formula and Items' list stayed over its graph until 1.169
--   * a control made with the window that no rule here names fails the test: a new one gets its owners
-- Where they sit and what they look like stays in-game QA.

local H = require("harness")
local UI = require("ui_stubs")

local ADDON = "addons/ForeverMarket"
local FILES = {}
for line in io.lines(ADDON .. "/ForeverMarket.toc") do
    local file = line:match("^([%w_\\]+%.lua)%s*$")
    if file then FILES[#FILES + 1] = (file:gsub("\\", "/")) end
end

-- The tabs as "tab" or "tab:list" (Items' and Learn's dropdown) or "tab:list:gear" (the list's Gear view)
local TABS = { "picks", "latest", "flips", "buy", "sell", "auctions", "learn", "learn:levelup", "farm", "upgrades", "perf",
    "database", "database:watch", "database:favs", "database:favs:gear", "database:ignored", "database:ignored:gear" }

local function Set(text)
    local out = {}
    for id in text:gmatch("%S+") do out[id] = true end
    return out
end
local ITEMS = "database database:watch database:favs database:favs:gear database:ignored database:ignored:gear"
local RECIPES = "picks latest learn learn:levelup"
local TABLES = {} -- every tab but the Profit graph
for _, id in ipairs(TABS) do
    if id ~= "perf" then TABLES[#TABLES + 1] = id end
end
TABLES = table.concat(TABLES, " ")

-- the tabs whose numbers a pass computes (FRV-673: Auto-refresh is theirs)
local COMPUTED = RECIPES .. " flips farm upgrades " .. ITEMS

-- Every control of the window (its path on the frame) with the tabs that show it. false: shown on every tab (or by
-- something else than the tab: the loader, the text of an empty list, the line of a stale Flip list)
local OWNERS = {
    search = TABLES, refresh = TABLES, headerLine = TABLES,
    budget = "picks", summaryZone = "picks", summaryTip = "learn:levelup", autoRefresh = COMPUTED, ["autoRefresh.label"] = COMPUTED,
    formula = "picks", hiddenPicks = "",
    prof = RECIPES, char = RECIPES,
    filtersButton = "picks latest learn farm",
    rarities = "picks latest flips learn database",
    searchAll = "database:favs database:favs:gear",
    itemsList = ITEMS, learnList = "learn learn:levelup", levelMode = "learn:levelup",
    viewDropdown = "database:favs database:favs:gear database:ignored database:ignored:gear",
    ["levelUp.label"] = "learn:levelup", ["levelUp.target"] = "learn:levelup", ["levelUp.vendor"] = "learn:levelup",
    ["levelUp.vendor.label"] = "learn:levelup",
    ["databaseFilters.label"] = "database", ["databaseFilters.dash"] = "database", ["databaseFilters.min"] = "database",
    ["databaseFilters.max"] = "database",
    buyPanel = "buy", buyBar = "buy", sellPanel = "sell", ["buyControls.recent"] = "buy", ["buyControls.list"] = "buy",
    ["buyControls.leftOnly"] = "buy", ["buyControls.leftOnly.label"] = "buy",
    ["buyControls.checkAll"] = "buy", ["buyControls.category"] = "buy", ["buyControls.levelLabel"] = "buy",
    ["buyControls.min"] = "buy", ["buyControls.dash"] = "buy", ["buyControls.max"] = "buy", ["buyControls.filter"] = "buy",
    ["buyControls.searchButton"] = "buy",
    summary = false, empty = false, status = false, footer = false, gear = false, help = false, tabZone = false,
    CloseButton = false, TitleText = false, busyOverlay = false, tabs = false,
    -- inside the budget row
    slots = "picks", investPair = "picks", profitPair = "picks", slotsCover = false,
}
for _, name in ipairs({ "levelLabel", "dash", "min", "max", "rarity", "slots", "only", "bis", "bcs", "set" }) do
    OWNERS["upgradeFilters." .. name] = "upgrades"
end
for _, name in ipairs({ "only", "bis", "bcs", "set" }) do OWNERS["upgradeFilters." .. name .. ".label"] = "upgrades" end
OWNERS["upgradeFilters.spec"] = false -- only with a spec to choose

-- C_Timer.After by the test clock, as in touranchors_test.lua: Settle runs every timer whose time has come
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

-- The AddOn with one scan saved, the Auction House open; made: every frame in the order it was made
local function Load()
    local FM, env = H.LoadAddon(ADDON, {})
    UI.Install(env)
    Timers(env)
    env.GetMoney = function() return 1000000 end
    -- every frame made, the window's own children found by their parent
    local made, create = {}, env.CreateFrame
    env.CreateFrame = function(...)
        local f = create(...)
        made[#made + 1] = f
        return f
    end
    for _, file in ipairs(FILES) do
        local chunk = assert(loadfile(ADDON .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverMarket", FM)
    end
    env.clock = FM.EPOCH + 400000 * 60
    env.FireEvent("ADDON_LOADED", "ForeverMarket")
    env.FireEvent("PLAYER_LOGIN")
    env.Settle()
    FM.R().last = { t = env.clock, fp = {}, source = "fm" }
    FM.OnDeepScanSaved()
    env.Settle()
    local ah = env.CreateFrame("Frame", "AuctionHouseFrame", env.UIParent, "PortraitFrameTemplate")
    env.AuctionHouseFrame = ah
    ah:SetPoint("TOPLEFT", env.UIParent, "TOPLEFT", 16, -116)
    env.FireEvent("AUCTION_HOUSE_SHOW")
    env.Settle()
    return FM, env, made
end

-- Shows a tab the way a click on it and on its dropdown does
local function Select(FM, env, id)
    local tab, list, gear = id:match("^([^:]+):?([^:]*):?([^:]*)$")
    local settings = FM.GetSettings()
    if tab == "database" then
        FM.SetTableItemsList(list ~= "" and list or "all")
        settings.favoritesView = gear ~= "" and "gear" or nil
        settings.ignoredView = gear ~= "" and "gear" or nil
    elseif tab == "learn" then
        FM.SetTableLearnList(list ~= "" and list or "learn")
    end
    FM.TableSelectTab(tab)
    env.Settle()
end

-- The regions of the window by their path on the frame: its fields, and one table deeper (f.upgradeFilters.min)
local function Regions(f)
    local out = {}
    local function Add(path, value, deep)
        if type(value) ~= "table" then return end
        if type(value.IsVisible) == "function" and value.scripts then
            out[path] = value
            if type(value.label) == "table" then Add(path .. ".label", value.label) end
        elseif deep then
            for name, child in pairs(value) do
                if type(name) == "string" then Add(path .. "." .. name, child) end
            end
        end
    end
    for name, value in pairs(f) do
        if type(name) == "string" and name ~= "parent" then Add(name, value, true) end
    end
    return out
end

H.test("tab controls: every tab shows its own controls and no other tab's, the Profit graph none of them (FRV-639)", function()
    local FM, env = Load()
    FM.OpenTable("picks")
    env.Settle()
    local f = FM.TableUI.view.frame
    local problems, checked = {}, {}
    local order = {} -- each tab, and the Profit graph right after it
    for _, id in ipairs(TABS) do
        order[#order + 1] = id
        order[#order + 1] = id ~= "perf" and "perf" or nil
    end
    for i, id in ipairs(order) do
        Select(FM, env, id)
        for path, region in pairs(Regions(f)) do
            local owners = OWNERS[path]
            local group = path:match("^[^.]+")
            if owners == nil then owners = OWNERS[group] end -- a part of a group named whole
            if owners then
                checked[group] = true
                checked[path] = true
                local on = Set(owners)[id] or false
                if region:IsVisible() ~= on then
                    problems[#problems + 1] = id .. " after " .. tostring(order[i - 1]) .. (on and " lacks " or " shows ") .. path
                end
            elseif owners == nil and not checked["?" .. path] then
                checked["?" .. path] = true
                problems[#problems + 1] = path .. " has no owner in this test"
            end
        end
    end
    for path, owners in pairs(OWNERS) do
        if owners and not checked[path] then problems[#problems + 1] = path .. " is not on the window" end
    end
    table.sort(problems)
    H.eq(table.concat(problems, "; "), "", "the controls of each tab")
end)

H.test("tab controls: a tab shows the same whatever tab was shown before it, every pair (FRV-639)", function()
    local FM, env, made = Load()
    FM.OpenTable("picks")
    env.Settle()
    local f = FM.TableUI.view.frame
    -- every frame of the window, the filters dialog's and the bars' too, by its number; the rows of the list are the
    -- same data on every draw
    local function Shown()
        local out = {}
        for i, region in ipairs(made) do
            local top = region
            while top:GetParent() and top ~= f do top = top:GetParent() end
            if top == f and region:IsVisible() and not region.elementData then out[#out + 1] = i end
        end
        return table.concat(out, " ")
    end
    for _, id in ipairs(TABS) do Select(FM, env, id) end -- every panel made once
    local want, pairsSeen = {}, 0
    for _, before in ipairs(TABS) do
        for _, id in ipairs(TABS) do
            if id ~= before then
                Select(FM, env, before)
                Select(FM, env, id)
                local shown = Shown()
                want[id] = want[id] or shown
                H.eq(shown, want[id], id .. " after " .. before)
                pairsSeen = pairsSeen + 1
            end
        end
    end
    H.eq(pairsSeen, #TABS * (#TABS - 1), "every pair")
end)

H.test("tab controls: what starts to wait while the tab is open shows on it, Auto-refresh off (FRV-673)", function()
    local FM, env = Load()
    FM.OpenTable("latest")
    env.Settle()
    local window = FM.TableUI.view.frame
    local glow, at = window.refresh.waitGlow, FM.trade.rowsAt
    local function After(seconds)
        env.clock = env.clock + seconds
        env.Settle()
    end
    After(60)
    H.eq(glow:IsShown(), false, "nothing waits")
    -- a recipe learned at a trainer: no change in the bags draws the table
    env.FireEvent("NEW_RECIPE_LEARNED", 10509)
    After(1)
    H.same({ FM.TabWaits(FM.TableUI.TAB_BY_ID.latest), glow:IsShown(), FM.trade.rowsAt }, { "your recipes changed", true, at },
        "a second later Refresh glows, no pass ran")
    FM.TableRefresh()
    env.Settle()
    H.eq(glow:IsShown(), false, "computed")
    -- Farm: kills count once its rows are old enough, which no event tells: the window's own tick draws it
    Select(FM, env, "farm")
    H.same({ type(FM.farm.rows), glow:IsShown() }, { "table", false }, "Farm, nothing waits")
    FM.farmLooted = (FM.farmLooted or 0) + 1
    After(600)
    H.eq(glow:IsShown(), false, "before the tick")
    window.scripts.OnUpdate(window, 15)
    H.same({ FM.FarmWaits(), glow:IsShown() }, { "new kills logged", true }, "the tick shows it")
    local draws, names = 0, FM.TabWaits
    FM.TabWaits = function(tab) draws = draws + 1 return names(tab) end
    window.scripts.OnUpdate(window, 15)
    H.eq(draws, 1, "the same still waits: looked at, not drawn again")
end)

H.test("tab controls: with Auto-refresh off Refresh glows on Picks while a changed setting waits (FRV-646)", function()
    local FM, env = Load()
    FM.OpenTable("picks")
    env.Settle()
    local glow = FM.TableUI.view.frame.refresh.waitGlow
    -- FRV-721: Picks opened without a plan makes none, it says what does
    H.same({ FM.trade.picks, FM.PlanWaits(), glow:IsShown() }, { nil, "no plan yet", true }, "no plan yet: Refresh glows")
    H.eq(FM.TableUI.view.frame.empty:GetText():find("No plan yet. Press Refresh to make one.", 1, true) ~= nil, true, "and the list says so")
    FM.TableRefresh()
    env.Settle()
    H.same({ FM.PlanWaits(), glow:IsShown() }, { nil, false }, "nothing waits")
    FM.GetSettings().tableProfitPct = 12
    FM.TableFiltersChanged("picks")
    env.Settle()
    H.same({ FM.PlanWaits(), glow:IsShown() }, { "settings changed", true }, "it waits")
    Select(FM, env, "latest")
    H.eq(glow:IsShown(), false, "not on another tab")
    Select(FM, env, "picks")
    H.eq(glow:IsShown(), true, "back on Picks")
    FM.TableRefresh()
    env.Settle()
    H.same({ FM.PlanWaits(), glow:IsShown() }, { nil, false }, "planned")
end)

-- FRV-765: "Filters changed" is the gate of what you set on every tab, not only on Picks
H.test("tab controls: Filters changed ticked, a changed input of the tab shown is computed by itself (FRV-765)", function()
    local FM, env = Load()
    local s = FM.GetSettings()
    local function Tick(...)
        s.tablePicksLock = false
        for _, trigger in ipairs(FM.AUTO_TRIGGERS) do s[trigger.key] = false end
        for _, id in ipairs({ ... }) do
            for _, trigger in ipairs(FM.AUTO_TRIGGERS) do if trigger.id == id then s[trigger.key] = true end end
        end
    end
    local function After(seconds)
        env.clock = env.clock + seconds
        env.Settle()
    end
    local passes, farms, request, farm = {}, 0, FM.RequestPass, FM.ComputeFarm
    FM.RequestPass = function(why, ...)
        passes[#passes + 1] = why
        return request(why, ...)
    end
    FM.ComputeFarm = function(...)
        farms = farms + 1
        return farm(...)
    end
    local function Ran()
        local out = table.concat(passes, " ") .. (farms > 0 and (" farm" .. farms) or "")
        passes, farms = {}, 0
        return out
    end
    Tick("inputs")
    FM.OpenTable("picks")
    After(30)
    local glow = FM.TableUI.view.frame.refresh.waitGlow
    H.same({ Ran(), FM.trade.picks }, { "open" }, "opened without a plan: the rows alone")
    H.eq(FM.PlanWaits(), "no plan yet", "nothing was changed: no plan")
    -- Picks without a plan: a changed input makes the first one
    s.tableProfitPct = 12
    FM.TableFiltersChanged("picks")
    After(1)
    H.eq(Ran(), "", "a second after the change: not yet")
    After(1)
    After(30)
    H.same({ Ran(), type(FM.trade.picks), FM.PlanWaits() }, { "inputs", "table" }, "then one plan")
    -- Farm: its own filters
    Select(FM, env, "farm")
    After(30)
    Ran()
    local set = FM.FilterSet("farm")
    set.farmElites = true
    FM.TableFiltersChanged("farm")
    H.same({ Ran(), glow:IsShown() }, { "", true }, "Farm's Elites: waits for the typing to end, Refresh glows")
    After(2)
    After(30)
    H.same({ Ran(), FM.FarmWaits(), glow:IsShown() }, { " farm1", nil, false }, "one pass of Farm, none of the rest")
    set.farmElites = false
    FM.TableFiltersChanged("farm")
    After(1)
    set.farmElites = true
    FM.TableFiltersChanged("farm")
    After(30)
    H.eq(Ran(), "", "put back: nothing")
    set.farmZone = "Durotar"
    FM.TableFiltersChanged("farm")
    After(30)
    H.eq(Ran(), "", "Zone hides and shows rows that are there: nothing")
    -- left before it ran: computed when you are back
    set.farmNodes = false
    FM.TableFiltersChanged("farm")
    Select(FM, env, "latest")
    After(30)
    H.eq(Ran(), "", "another tab shown: not now")
    Select(FM, env, "farm")
    After(2)
    After(30)
    H.eq(Ran(), " farm1", "back on Farm: then")
    -- Craft: Profitable filters the rows at once; what its numbers lack of the data comes with it
    Select(FM, env, "latest")
    After(30)
    Ran()
    local craft = FM.FilterSet("latest")
    craft.profitable = not craft.profitable
    FM.TableFiltersChanged("latest")
    After(30)
    H.eq(Ran(), "", "Craft's Profitable on numbers that have all the data: nothing to compute")
    env.FireEvent("NEW_RECIPE_LEARNED", 10509)
    After(30)
    H.same({ Ran(), FM.TabWaits(FM.TableUI.TAB_BY_ID.latest) }, { "", "your recipes changed" }, "a recipe, its trigger not ticked: it waits")
    craft.profitable = not craft.profitable
    FM.TableFiltersChanged("latest")
    After(2)
    After(30)
    H.same({ Ran(), FM.TabWaits(FM.TableUI.TAB_BY_ID.latest) }, { "inputs" }, "Profitable changed: computed, the recipe too")
    -- not ticked as it changed: it waits, whatever is ticked afterwards; the next change is followed
    Select(FM, env, "farm")
    After(30)
    Tick("scan")
    Ran()
    set.farmElites = false
    FM.TableFiltersChanged("farm")
    After(30)
    Tick("inputs")
    FM.RefreshTable()
    After(30)
    H.same({ Ran(), FM.FarmWaits() }, { "", "filters changed" }, "changed while it was not ticked: it waits for Refresh")
    set.farmDungeons = true
    FM.TableFiltersChanged("farm")
    After(2)
    After(30)
    H.same({ Ran(), FM.FarmWaits() }, { " farm1" }, "the next change: computed with both")
    -- off: nothing of it
    s.tablePicksLock = true
    set.farmDungeons, s.tableProfitPct = false, 14
    FM.TableFiltersChanged("farm")
    After(60)
    H.same({ Ran(), glow:IsShown() }, { "", true }, "Auto-refresh off: Refresh alone")
end)

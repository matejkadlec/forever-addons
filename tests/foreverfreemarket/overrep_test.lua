-- ForeverFreeMarket: the "Over reputation level" filter of Picks, Craft and Learn (FRV-325).
-- Rules:
--   * a way to learn a recipe asks for the reputation of its own lines (a vendor pattern's route.repReq, FRV-246), else
--     of its pattern item's tooltip; a pattern on the AH that is the same item as such a vendor's asks the same; a
--     trainer asks for none; a requirement not known yet (the pattern item not loaded) is no requirement
--   * a recipe still to learn is over the reputation level when every known way asks for a standing you do not have;
--     one way without it (another vendor, a pattern on the AH whose own tooltip asks for none) keeps it learnable that way
--   * Picks and Craft: "Over reputation level" under Include not learned recipes, unchecked by default: such a recipe is
--     no pick ("needs Honored with Timbermaw Hold (you are Friendly)") and not in Craft; checked, it counts as before.
--     Learn: its own option, checked by default: listed; unchecked, gone
--   * wherever it shows, the requirement is red: Learn's Where to get, the row tooltip's way to learn it, a pick's
--     "Reputation" line; one rule with FRV-246's tooltip line (FM.RepMet)
--   * your standing is read again after UPDATE_FACTION: a new standing starts an automatic pass, a gain inside the same
--     standing does not
-- Whether the client's faction list and tooltips answer like this is the in-game test's.

local H = require("harness")

local SOURCE_FILES = { "core/Core.lua", "trade/sources/" }
local TABLE_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/sources/",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE }
local PICK_FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/sources/",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/" }

local HONORED, FRIENDLY = 6, 5
local TIMBERMAW = { faction = "Timbermaw Hold", standing = HONORED }
local PATTERN = "15754"    -- Pattern: Might of the Timbermaw, Meilosh's
local OTHER = "15755"      -- another pattern item of the same recipe whose own tooltip asks for no reputation

local function Plain(text) return text and (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- The client's faction list ({ name, reaction }) and the pattern tooltips (OTHER loaded, asking for none)
local function Stub(env, standing)
    env.factions = { { "Timbermaw Hold", standing or FRIENDLY } }
    env.C_Reputation = {
        GetNumFactions = function() return #env.factions end,
        GetFactionDataByIndex = function(i)
            local f = env.factions[i]
            if not f then return nil end
            return { name = f[1], reaction = f[2], factionID = 576, isHeader = false, isCollapsed = false, isHeaderWithRep = false }
        end,
    }
    env.C_TooltipInfo = { GetItemByID = function(id)
        if id ~= tonumber(OTHER) then return { lines = {} } end
        return { lines = { { leftText = "Pattern: Might of the Timbermaw" }, { leftText = "Use: Teaches you how to craft Might of the Timbermaw." },
            { leftText = "Requires Leatherworking (205)" } } }
    end }
    env.C_Item = { RequestLoadItemDataByID = function() end }
end

-- Meilosh's way: 2g 20s (or price), Honored with Timbermaw Hold
local function Meilosh(price)
    return { kind = "vendor", req = 0, price = price or 22000, where = "Meilosh, Felwood", pattern = PATTERN, repReq = TIMBERMAW }
end

local function Recipe(routes)
    return { learned = false, prof = "lw", learn = routes, learnAll = routes }
end

H.test("over reputation level: every way needs a standing you lack, or one way does not", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    Stub(env)
    local locked = Recipe({ Meilosh() })
    H.same(FM.RepLocked(locked), TIMBERMAW, "Friendly, the only way needs Honored: over it")
    H.eq(FM.RepNeedText(TIMBERMAW), "Honored with Timbermaw Hold (you are Friendly)", "the words")
    -- the same pattern item on the AH asks the same, also while its tooltip is not loaded
    H.same(FM.RepLocked(Recipe({ Meilosh(), { kind = "ah", key = PATTERN, req = 0 } })), TIMBERMAW, "the same item on the AH: over it")
    -- another way without it: not over it, and that way is the one to use
    local mixed = Recipe({ Meilosh(), { kind = "ah", key = OTHER, req = 0 } })
    H.eq(FM.RepLocked(mixed), nil, "a pattern on the AH that asks for none: not over it")
    H.same(FM.RouteRepLocked(mixed, mixed.learn[1]), TIMBERMAW, "Meilosh's way is locked")
    H.eq(FM.RouteRepLocked(mixed, mixed.learn[2]), nil, "the AH's is not")
    H.eq(FM.RepLocked(Recipe({ Meilosh(), { kind = "trainer", req = 0, price = 100 } })), nil, "a trainer: not over it")
    H.eq(FM.RepLocked(Recipe({})), nil, "no known way: not over it")
    H.eq(FM.RepLocked({ learned = true, learn = { Meilosh() } }), nil, "a learned recipe: never")
    -- an unnamed pattern item not loaded yet: nothing guessed
    H.eq(FM.RepLocked(Recipe({ { kind = "vendor", req = 0, price = 100, pattern = "999", rep = true } })), nil, "not known yet: not over it")
end)

H.test("over reputation level: Honored counts as any other recipe, a faction you never met does not", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    Stub(env, HONORED)
    H.eq(FM.RepLocked(Recipe({ Meilosh() })), nil, "Honored: not over it")
    H.same({ FM.RepMet(TIMBERMAW) }, { true, HONORED, false }, "met, your standing")
    env.factions = {}
    env.FireEvent("UPDATE_FACTION")
    H.same(FM.RepLocked(Recipe({ Meilosh() })), TIMBERMAW, "not in your list: over it")
    H.eq(FM.RepNeedText(TIMBERMAW), "Honored with Timbermaw Hold (you have no standing yet)", "the words")
end)

H.test("over reputation level: a new standing is changed data, once, a gain inside the same standing none", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", SOURCE_FILES)
    Stub(env)
    local passes = 0
    FM.trade = { crafts = {} }
    FM.DataMoved = function(why) H.eq(why, "reputation", "why") passes = passes + 1 end -- (FRV-673)
    local recipe = Recipe({ Meilosh() })
    H.same(FM.RepLocked(recipe), TIMBERMAW, "Friendly: over it")
    env.FireEvent("UPDATE_FACTION")
    env.FlushTimers()
    H.eq(passes, 0, "reputation gained inside Friendly: no pass")
    env.factions[1][2] = HONORED
    env.FireEvent("UPDATE_FACTION")
    env.FireEvent("UPDATE_FACTION")
    env.FlushTimers()
    H.eq(passes, 1, "Honored: one pass for both events")
    H.eq(FM.RepLocked(recipe), nil, "no longer over it, without a /reload")
end)

H.test("over reputation level: unchecked on Picks and Craft, checked on Learn; an older saved set gets them", function()
    local FM = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua" })
    FM.InitializeSavedData()
    H.eq(FM.FilterSet("picks").overRep, false, "Picks: unchecked")
    H.eq(FM.FilterSet("latest").overRep, false, "Craft: unchecked")
    H.eq(FM.FilterSet("learn").learnOverRep, true, "Learn: checked")
    H.same(FM.FILTER_TABS.overRep, { picks = true, latest = true }, "Picks' and Craft's option")
    H.same(FM.FILTER_TABS.learnOverRep, { learn = true }, "Learn's own")
    -- a character's sets saved before: the missing keys read as their defaults, nothing else changes
    local s = { tableFilters = { picks = { overSkillCap = 25 }, learn = { overSkill = false } } }
    FM.MigrateFilters(s)
    H.same({ s.tableFilters.picks.overRep, s.tableFilters.picks.overSkillCap }, { false, 25 }, "Picks keeps its cap")
    H.same({ s.tableFilters.learn.learnOverRep, s.tableFilters.learn.overSkill }, { true, false }, "Learn keeps its own")
end)

---------------------------------------------------------------- Craft and Learn

local function LoadTable(standing)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", TABLE_FILES)
    FM.InitializeSavedData()
    Stub(env, standing)
    FM.IsExcluded = function() return false end
    FM.IsFavorite = function() return false end
    FM.ItemQuality = function() return 2 end
    FM.GetSettings().tableNoOutliers = false
    local function Row(key, routes)
        local craft = Recipe(routes)
        craft.makes, craft.recipe, craft.skillNow, craft.prof = 1, "Recipe " .. key, 300, "lw"
        return { key = key, craft = craft, learned = false, sell = 2000, usual = 2000, cost = 1000, profit = 900, p1g = 9000,
            qty = 50, own = 0, sold12 = 10, parts = { { key = "900", n = 1, unit = 1000, src = "ah" } }, route = routes[1] }
    end
    return FM, env, Row
end

local function Keys(FM, tab)
    local keys = {}
    for _, r in ipairs(FM.TableRowsOf(tab, "")) do keys[#keys + 1] = r.key end
    table.sort(keys)
    return table.concat(keys, ",")
end

H.test("over reputation level: Craft leaves the locked recipe out by default, Learn lists it in red", function()
    local FM, _, Row = LoadTable()
    local locked = Row("801", { Meilosh() })
    local mixed = Row("802", { Meilosh(), { kind = "ah", key = OTHER, req = 0 } })
    local free = Row("803", { { kind = "trainer", req = 0, price = 100, where = "Bob, Town" } })
    FM.trade = { crafts = { locked, mixed, free }, learn = { locked, mixed, free } }
    H.eq(Keys(FM, "latest"), "802,803", "Craft: the locked recipe left out, the one the AH teaches stays")
    FM.FilterSet("latest").overRep = true
    H.eq(Keys(FM, "latest"), "801,802,803", "checked: as before")
    H.eq(Keys(FM, "learn"), "801,802,803", "Learn: listed by default")
    H.eq(Plain(FM.TableWhereCell(locked)), "Meilosh, Felwood, needs Honored with Timbermaw Hold (you are Friendly)", "its Where to get")
    H.eq(FM.TableWhereCell(locked):find("|cFFFF5555needs Honored", 1, true) ~= nil, true, "in red")
    H.eq(Plain(FM.TableWhereCell(free)), "Bob, Town", "no requirement: nothing added")
    FM.FilterSet("learn").learnOverRep = false
    H.eq(Keys(FM, "learn"), "802,803", "Learn unchecked: gone")
    -- the row tooltip: FRV-246's line red, Meilosh's way names it
    local line, met = FM.RepLine(locked.craft)
    H.same({ line, met }, { "Requires Timbermaw Hold - Honored (you have Friendly)", false }, "FRV-246's line, unmet")
end)

H.test("over reputation level: Honored lists it everywhere, nothing red", function()
    local FM, _, Row = LoadTable(HONORED)
    local locked = Row("801", { Meilosh() })
    FM.trade = { crafts = { locked }, learn = { locked } }
    H.eq(Keys(FM, "latest"), "801", "Craft lists it")
    H.eq(Plain(FM.TableWhereCell(locked)), "Meilosh, Felwood", "no red requirement")
    H.eq(select(2, FM.RepLine(locked.craft)), true, "FRV-246's line met")
end)

---------------------------------------------------------------- Picks

local NOW_MINUTES = 400000

local function Records(perInterval)
    local B = require("fixtures").Base36
    local list = {}
    for i = 3, 0, -1 do
        local f = {}
        for k = 1, 22 do f[k] = "" end
        f[1] = "r" .. B(NOW_MINUTES - i * 360)
        f[2], f[3] = B(10000), B(50)
        f[9] = B(360)
        f[10], f[11] = B(perInterval), B(3)
        f[22] = B(perInterval)
        list[#list + 1] = table.concat(f, ",")
    end
    return table.concat(list, ";")
end

local function SetupPicks(standing)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", PICK_FILES)
    FM.InitializeSavedData()
    Stub(env, standing)
    FM.GetSettings().tablePicksDynamic = false
    FM.GetSettings().tablePicksFormula = "ppg" -- and ordered by score per gold, the plan of 1.102 (FRV-368)
    env.clock = FM.EPOCH + NOW_MINUTES * 60
    env.GetMoney = function() return 1000000 end
    FM.Owned = function() return 0, 0, 0 end
    FM.VendorUnit = function() return nil end
    FM.IsExcluded = function() return false end
    FM.SuffixUnknown = function() return false end
    FM.Deposit = function(_, n) return n or 1 end
    FM.R().items["811"] = { d = Records(27) }
    return FM, env
end

local function PickRow(routes)
    return { key = "811", craft = { makes = 1, prof = "lw", recipe = "Might of the Timbermaw", profName = "Leatherworking",
        learned = false, learn = routes, learnAll = routes }, learned = false, sell = 10000, usual = 10000, cost = 1000,
        profit = 10000 * 0.95 - 1000, qty = 50, own = 0, sold12 = 30, parts = { { key = "900", n = 1, unit = 1000, src = "ah" } } }
end

local function View()
    return { Get = function(key)
        if key == "900" then return { ladder = { { 1000, 100000 } }, qty = 100000, own = 0 } end
        return { ladder = { { 10000, 50 } }, qty = 50, own = 0 }
    end }
end

local function Plan(FM, env, routes)
    local out = { crafts = { PickRow(routes) } }
    FM.ComputePicks(out, { view = View(), sources = { profs = { { short = "lw", skill = 300 } } }, now = env.clock,
        nowMinutes = NOW_MINUTES }, function() end)
    env.FlushTimers()
    for _, pick in ipairs(out.picks) do
        if pick.key == "811" then return pick, out end
    end
    return nil, out
end

local function LineOf(pick, label)
    for _, r in ipairs(pick.reasons) do
        if r[1] == "l" and r[2] == label then return r[3] end
    end
    return nil
end

H.test("over reputation level: Picks plans no locked recipe and says why; checked, it plans it with the requirement red", function()
    local FM, env = SetupPicks()
    local pick, out = Plan(FM, env, { Meilosh() })
    H.eq(pick, nil, "no pick")
    H.eq(out.pickWhy["811"], "needs Honored with Timbermaw Hold (you are Friendly)", "the reason names the reputation")
    FM.FilterSet("picks").overRep = true
    pick = Plan(FM, env, { Meilosh() })
    H.eq(pick and pick.kind, "learn", "checked: a pick that learns it again")
    H.eq(Plain(LineOf(pick, "Where")), "Meilosh, Felwood", "at Meilosh")
    H.eq(LineOf(pick, "Reputation"), "|cFFFF5555Honored with Timbermaw Hold (you are Friendly)|r", "the requirement in red")
end)

H.test("over reputation level: another pattern item that needs no reputation, on the AH, is planned through the AH, not through the locked vendor", function()
    local FM, env = SetupPicks()
    -- Meilosh is cheaper (50s) than the pattern on the AH (1g), but you cannot buy from him
    local pick = Plan(FM, env, { Meilosh(5000), { kind = "ah", key = OTHER, req = 0 } })
    H.eq(pick and pick.kind, "learn", "a pick")
    H.eq(Plain(LineOf(pick, "Where")), "pattern on the AH", "through the AH")
    H.eq(LineOf(pick, "Reputation"), nil, "no requirement on that way")
end)

H.test("over reputation level: Honored, Picks plans it through Meilosh as any other recipe", function()
    local FM, env = SetupPicks(HONORED)
    local pick = Plan(FM, env, { Meilosh(5000), { kind = "ah", key = OTHER, req = 0 } })
    H.eq(Plain(LineOf(pick, "Where")), "Meilosh, Felwood", "the cheapest way again")
    H.eq(LineOf(pick, "Reputation"), nil, "nothing red")
end)

---------------------------------------------------------------- the filters dialog

H.test("over reputation level: the dialog's option under Over skill level, greyed out without Include not learned recipes", function()
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "ui/Layers.lua", "ui/Filters.lua" })
    FM.InitializeSavedData()
    local create = env.CreateFrame
    env.CreateFrame = function(kind, name, ...)
        local f = create(kind, name, ...)
        f.shown = true
        if name then env[name] = f end
        f.SetEnabled = function(self, on) self.enabled = on and true or false end
        f.IsEnabled = function(self) return self.enabled ~= false end
        f.SetPoint = function(self, ...) self.pt = { ... } end
        f.SetChecked = function(self, on) self.checked = on and true or false end
        f.GetChecked = function(self) return self.checked end
        return f
    end
    FM.TextCheck = function(parent, text)
        local c = env.CreateFrame("CheckButton", nil, parent)
        c.label = parent:CreateFontString()
        c.label:SetText(text)
        c.Fit = function() end
        return c
    end
    FM.FiltersWanted = function() return true end
    FM.FiltersDialogClosed = function() end
    FM.TableFiltersChanged = function() end
    local function Shown()
        local keys = {}
        for _, row in ipairs(env.ForeverMarketFilters.rows) do
            if row.label:IsShown() then keys[#keys + 1] = row.opt.key end
        end
        return keys
    end
    local function Row(key)
        for _, row in ipairs(env.ForeverMarketFilters.rows) do
            if row.opt.key == key then return row end
        end
    end
    local function After(keys, key)
        for i, k in ipairs(keys) do
            if k == key then return keys[i + 1] end
        end
    end
    for _, tab in ipairs({ "picks", "latest" }) do
        FM.FiltersDialogSync(tab)
        H.eq(After(Shown(), "overSkillCap"), "overRep", tab .. ": right under Over skill level and its cap")
        H.eq(Row("overRep").label:GetText(), "Over reputation level", tab .. ": its label")
        H.eq(Row("overRep").label.pt[4], Row("overSkill").label.pt[4], tab .. ": indented like Over skill level")
        H.eq(Row("learnOverRep").label:IsShown(), false, tab .. ": not Learn's")
        H.eq(Row("overRep").check:IsEnabled(), true, tab .. ": on while Include not learned recipes is checked")
        FM.FilterSet(tab).learn = false
        FM.FiltersDialogSync(tab)
        H.eq(Row("overRep").check:IsEnabled(), false, tab .. ": greyed out without it")
    end
    FM.FiltersDialogSync("learn")
    local keys = Shown()
    H.eq(After(keys, "overSkillCap"), "learnOverRep", "Learn: right under Over skill level and its cap")
    H.eq(Row("learnOverRep").label:GetText(), "Over reputation level", "Learn: the same words")
    H.eq(Row("overRep").label:IsShown(), false, "Learn: not Picks' and Craft's")
    H.eq(Row("learnOverRep").check:GetChecked(), true, "Learn: checked")
    -- FRV-1282
    H.eq(After(keys, "learnOverRep"), "learnNoBop", "Learn: Exclude BoP under it")
    H.same({ Row("learnNoBop").label:GetText(), Row("learnNoBop").check:GetChecked() }, { "Exclude BoP", true }, "checked too")
end)

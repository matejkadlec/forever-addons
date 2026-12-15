-- ForeverMarket ui/CraftQueue.lua, ui/table/Actions.lua and ForeverCraftQueue Api.lua: a craft pick's recipe into the craft
-- queue and its profession window (FRV-647), with the real Forever Craft Queue behind its API.
-- Rules:
--   * Ctrl+click on a craft pick, the AH open or not: its recipe is queued with exactly the crafts the plan has left
--     (3 of 10 made: 7); queued already, its count becomes that, more or fewer; a second click changes nothing
--   * the materials its steps craft are queued before it, with what the plan crafts of them less what you crafted since; one
--     that cannot be queued is named with why. Two queued picks that need one material: the sum; a pick of the material
--     itself: its own crafts and the others' needs
--   * a done pick adds nothing and says so; a flip, a Stock pick, another character's pick, a recipe not learned or made
--     with an item add nothing and say why in one line
--   * no Forever Craft Queue, or one switched off: one line, nothing else; the tooltip's hint is grey without it
--   * no profession window is opened for it
--   * a click: with the AH closed the recipe in the profession window, with the AH open the search, as before

local H = require("harness")
local M = require("passmarket")

local QUEUE_FILES = { "Locale.lua", "Core.lua", "ForeverCraftQueue.lua", "Api.lua" }

-- Forever Craft Queue as it loads next to the Marketplace: its API, its queue as text
local function CraftQueue()
    local ns, env = H.LoadAddon("addons/ForeverCraftQueue", QUEUE_FILES)
    env.C_Item = { GetItemCount = function() return 0 end, GetItemNameByID = function() return nil end }
    env.FireEvent("ADDON_LOADED", "ForeverCraftQueue")
    env.FireEvent("PLAYER_LOGIN")
    local q = { ns = ns, env = env, api = env.ForeverCraftQueueAPI }
    function q.Rows()
        local out = {}
        for i, row in ipairs(ns.Queue()) do out[i] = row.recipeID .. " x" .. row.count end
        return table.concat(out, ", ")
    end
    return q
end

-- The market's plan on Picks: 30 vests (recipe 3) of 90 cured leather it crafts (recipe 2), 40 belts (recipe 1), the boots
-- to learn first; w.Click(key) clicks its row
local BELT, CURED, VEST, BOOTS = 1, 2, 3, M.BOOTS
local function Load(without)
    local files = {}
    for i, file in ipairs(M.FILES) do files[i] = file end
    files[#files + 1] = "trade/Crafts.lua"
    files[#files + 1] = "ui/OpenRecipe.lua"
    files[#files + 1] = "ui/CraftQueue.lua"
    files[#files + 1] = H.MARKET_TABLE
    local FM, env = M.Load(files)
    FM.GetSettings().tablePicksLock = true
    local w = { FM = FM, env = env, opened = {}, searched = 0 }
    if not without then
        w.q = CraftQueue()
        env.ForeverCraftQueueAPI = w.q.api
    end
    env.GameTooltip = setmetatable({ lines = {}, AddLine = function(self, text, r) self.lines[#self.lines + 1] = { text, r } end },
        { __index = function() return function() end end })
    env.IsAltKeyDown, env.IsShiftKeyDown = function() return false end, function() return false end
    env.IsControlKeyDown = function() return w.ctrl == true end
    local open = FM.OpenRecipe
    FM.OpenRecipe = function(target) w.opened[#w.opened + 1] = target.craft.spell .. " x" .. tostring(target.runs) end
    w.RealOpen = open
    FM.SearchAH = function() w.searched = w.searched + 1 return true end
    FM.PlanPicks(nil, "first")
    M.Settle(FM, env)
    FM.TableSelectTab("picks")
    function w.Pick(key)
        for _, p in ipairs(FM.trade.picks) do
            if p.key == key then return p end
        end
    end
    -- what the click printed, without its colors
    function w.Click(key, ctrl)
        env.printed = {}
        w.ctrl = ctrl
        FM.TableRowClick({ row = type(key) == "table" and key or w.Pick(key) }, "LeftButton")
        w.ctrl = false
        local out = {}
        for i, line in ipairs(env.printed) do out[i] = tostring(line):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
        return table.concat(out, " / ")
    end
    -- you craft units of an item, a batch a minute after the plan
    function w.Crafted(key, n)
        local r = FM.R()
        r.crafts = r.crafts or {}
        r.crafts[#r.crafts + 1] = string.format("%d,%s,%d,%d,%s,%s,", FM.trade.pickAt + 60, key, n, n, FM.PlayerName(), key)
    end
    return w
end

H.test("craft queue: Ctrl+click queues the plan's crafts, again the same, with more or fewer queued the plan's", function()
    local w = Load()
    H.eq(w.Click(M.BELT, true), "[FM] Added to the craft queue: Item 2001 x40 (plan 40)", "the line")
    H.eq(w.q.Rows(), BELT .. " x40", "the plan's 40")
    local row = w.q.ns.Queue()[1]
    H.same({ row.name, row.skillLine, row.profession, row.reagents[1].itemID, row.reagents[1].need },
        { "Belt", 165, "Leatherworking", 7392, 2 }, "the row has what Process queue needs")
    H.eq(w.Click(M.BELT, true), "[FM] Already in the craft queue: Item 2001 x40 (plan 40)", "a second click")
    H.eq(w.q.Rows(), BELT .. " x40", "never on top")
    for _, n in ipairs({ 5, 90 }) do
        w.q.ns.SetCount(w.q.ns.Queue(), 1, n)
        H.eq(w.Click(M.BELT, true), "[FM] Craft queue updated: Item 2001 x40 (was x" .. n .. ", plan 40)", n .. " queued")
        H.eq(w.q.Rows(), BELT .. " x40", "it becomes the plan's")
    end
    w.Crafted(M.BELT, 12)
    w.Click(M.BELT, true)
    H.eq(w.q.Rows(), BELT .. " x28", "12 of 40 made: 28")
    H.same({ #w.opened, w.searched }, { 0, 0 }, "no window opened, nothing searched")
    -- with the AH open the same
    w.FM.ahOpen = true
    w.Crafted(M.BELT, 1)
    w.Click(M.BELT, true)
    H.eq(w.q.Rows(), BELT .. " x27", "at the AH too")
    H.eq(w.searched, 0, "and nothing searched")
end)

H.test("craft queue: the materials the steps craft come first, less what was crafted of them", function()
    local w = Load()
    H.eq(w.Click(M.VEST, true), "[FM] Added to the craft queue: Item 2010 x90 (for Item 2002) / "
        .. "[FM] Added to the craft queue: Item 2002 x30 (plan 30)", "a line each")
    H.eq(w.q.Rows(), CURED .. " x90, " .. VEST .. " x30", "the leather first")
    w.Crafted(M.CURED, 40)
    w.FM.Owned = function(key) return key == M.CURED and 40 or 0 end
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x50, " .. VEST .. " x30", "40 of them made: 50")
    -- 10 vests made of 30 of them: 80 in all were made, 50 left in the bags, 20 vests take 60
    w.Crafted(M.CURED, 40)
    w.Crafted(M.VEST, 10)
    w.FM.Owned = function(key) return key == M.CURED and 50 or 0 end
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x10, " .. VEST .. " x20", "what the 20 vests left still need")
    -- the vest queued by hand before its leather: the leather goes before it
    w = Load()
    w.q.ns.AddRecipe({ recipeID = VEST, name = "Vest", skillLine = 165 }, 1)
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x90, " .. VEST .. " x30", "placed before it")
end)

H.test("craft queue: a pick remade for the crafts left still gets its materials", function()
    local w = Load()
    -- 10 of 30 vests made of 30 cured leather, then the number typed again: the plan of the pick is for the 20 left
    w.Crafted(M.CURED, 30)
    w.Crafted(M.VEST, 10)
    H.same({ w.FM.SetPickAmount(M.VEST, 25) }, { true }, "Change amount")
    H.eq(w.FM.PickRunsLeft(w.Pick(M.VEST)), 15, "15 crafts left")
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x45, " .. VEST .. " x15", "3 for each craft left")
end)

H.test("craft queue: a material two queued picks need is the sum, also when it is a pick itself", function()
    local w = Load()
    w.Pick(M.BELT).mats[M.CURED] = { craft = 20 }
    w.Click(M.BELT, true)
    H.eq(w.q.Rows(), CURED .. " x20, " .. BELT .. " x40", "the belt's 20")
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x110, " .. BELT .. " x40, " .. VEST .. " x30", "and the vest's 90")
    w.Click(M.BELT, true)
    H.eq(w.q.Rows(), CURED .. " x110, " .. BELT .. " x40, " .. VEST .. " x30", "the belt again: nothing lost")
    -- the leather's own pick
    table.insert(w.FM.trade.picks, { key = M.CURED, kind = "craft", runs = 7, target = 7, since = w.FM.trade.pickAt, planAt = w.FM.trade.pickAt })
    H.eq(w.Click(M.CURED, true), "[FM] Craft queue updated: Item 2010 x117 (was x110, plan 7, 110 for other picks)", "its 7 and theirs")
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x117, " .. BELT .. " x40, " .. VEST .. " x30", "the vest keeps the pick's 7")
    -- a pick that is not queued: its needs stay out, the leather crafted for it is not the other's
    w = Load()
    w.Pick(M.BELT).mats[M.CURED] = { craft = 20 }
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x90, " .. VEST .. " x30", "the belt is not queued")
end)

H.test("craft queue: what cannot be queued says why in one line and changes nothing", function()
    local w = Load()
    local FM = w.FM
    local function No(row, why, what)
        local said = w.Click(row, true)
        H.eq(said:find(why, 1, true) ~= nil, true, what .. ": " .. said)
        H.eq(said:find(" / ", 1, true), nil, what .. ": one line")
        H.eq(w.q.Rows(), "", what .. ": nothing queued")
        H.same({ #w.opened, w.searched }, { 0, 0 }, what .. ": nothing else")
    end
    No({ key = M.CLOTH, kind = "flip" }, "not a craft pick", "a flip")
    No({ key = M.CURED, kind = "stock" }, "not a craft pick", "a Stock pick")
    No(M.BOOTS, "you don't know this recipe yet", "a recipe to learn")
    No({ key = M.HAT, kind = "craft", char = "Bankalt", runs = 3 }, "a pick of Bankalt: log in on Bankalt", "another character's")
    FM.sources.byKey[M.CURED].useItem, FM.sources.byKey[M.CURED].useName = "15846", "Salt Shaker"
    No({ key = M.CURED, kind = "craft", runs = 3 }, "made by using your Salt Shaker", "made with an item")
    -- the vest's leather is made with an item: the vest is queued, the leather named
    H.eq(w.Click(M.VEST, true):find("Item 2010, which Item 2002 needs, is not queued: made by using your Salt Shaker", 1, true) ~= nil, true,
        "a material that cannot be queued")
    H.eq(w.q.Rows(), VEST .. " x30", "the vest alone")
    w.q.ns.ClearQueue()
    -- done: nothing left
    w.Crafted(M.BELT, 40)
    No(M.BELT, "Item 2001 is done: nothing left to craft", "a completed pick")
end)

H.test("craft queue: the boots' pick once their recipe is learned", function()
    local w = Load()
    w.FM.sources.byKey[M.BOOTS].learned = true
    w.Click(M.BOOTS, true)
    H.eq(w.q.Rows(), "4 x30", "the plan's 30")
end)

H.test("craft queue: without Forever Craft Queue, or with it off, one line says so; the hints", function()
    local w = Load(true)
    local FM, env = w.FM, w.env
    H.eq(w.Click(M.BELT, true):find("Failed to add Item 2001 to the craft queue: Forever Craft Queue is not installed", 1, true) ~= nil, true,
        "not installed")
    H.same({ #w.opened, w.searched }, { 0, 0 }, "nothing else")
    local function Hints(key)
        env.GameTooltip.lines = {}
        FM.TableRowHints(type(key) == "table" and key or w.Pick(key))
        local out = {}
        for _, line in ipairs(env.GameTooltip.lines) do out[#out + 1] = line[1] end
        return table.concat(out, " | ")
    end
    H.eq(Hints(M.BELT):find("Ctrl+click: add to the craft queue, needs the AddOn Forever Craft Queue", 1, true) ~= nil, true, "its hint")
    w = Load()
    FM, env = w.FM, w.env
    w.Crafted(M.BELT, 3)
    local hints = Hints(M.BELT)
    H.eq(hints:find("Click: open in the profession window |", 1, true) ~= nil, true, "the AH closed: " .. hints)
    H.eq(hints:find("Ctrl+click: add the plan's 37 to the craft queue", 1, true) ~= nil, true, "what it adds: " .. hints)
    FM.ahOpen = true
    hints = Hints(M.BELT)
    H.eq(hints:find("Click: search at the AH", 1, true) ~= nil, true, "the AH open: " .. hints)
    H.eq(hints:find("profession window", 1, true), nil, "no recipe on a click")
    H.eq(Hints(M.BOOTS):find("Ctrl+click", 1, true), nil, "nothing to queue: no hint")
    w.q.env.ForeverCraftQueueSettings.enabled = false
    H.eq(w.Click(M.BELT, true):find("Forever Craft Queue is off (/fcq on)", 1, true) ~= nil, true, "switched off")
    H.eq(w.q.Rows(), "", "nothing queued")
end)

H.test("craft queue: a click opens the recipe away from the AH and searches at it", function()
    local w = Load()
    w.Crafted(M.BELT, 3)
    H.eq(w.Click(M.BELT), "", "no line")
    H.same(w.opened, { BELT .. " x37" }, "its recipe with the crafts left")
    H.eq(w.searched, 0, "no search")
    w.Click(M.BOOTS)
    H.eq(#w.opened, 1, "a recipe to learn: as any row")
    w.FM.ahOpen = true
    local before = w.searched
    w.Click(M.BELT)
    H.same({ #w.opened, w.searched }, { 1, before + 1 }, "at the AH it searches")
    H.eq(w.q.Rows(), "", "a click queues nothing")
end)

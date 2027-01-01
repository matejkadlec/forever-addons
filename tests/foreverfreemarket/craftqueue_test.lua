-- ForeverFreeMarket ui/CraftQueue.lua, ui/table/Actions.lua and ForeverCraftQueue Api.lua: a craft pick's recipe into the craft
-- queue and its profession window (FRV-647), with the real Forever Craft Queue behind its API.
-- Rules:
--   * Ctrl+click on a craft pick, the AH open or not: its recipe is queued with exactly the crafts the plan has left
--     (3 of 10 made: 7); queued already, its count becomes that, more or fewer; a second click changes nothing
--   * the materials its steps craft are queued before it, with what the plan crafts of them less what you crafted since; one
--     that cannot be queued is named with why. Two queued picks that need one material: the sum; a pick of the material
--     itself: its own crafts and the others' needs
--   * a pick of the plan that still makes a material of it (FRV-722) is queued before it too, with its own plan's crafts; one
--     that cannot be queued is named with why
--   * a done pick adds nothing and says so; a flip, a Stock pick, another character's pick and a recipe made with an item
--     add nothing and say why in one line
--   * a recipe not learned yet is queued as such, with the skill it needs and where to get it; a Forever Craft Queue too old
--     for that says so and still takes the recipes you know (FRV-1306)
--   * Learn (FRV-1306): Ctrl+click on a Level up stretch queues its crafts, rounded up, the materials you craft for them
--     first; a recipe of Recipes asks how many items to make. A second click sets that stretch's number, a recipe in two
--     stretches gets the sum, also after a /reload. Without Forever Craft Queue the click opens the recipe
--   * a material crafted for a stretch is the stretch's, not that of a pick queued after it (FRV-1308)
--   * the row menu's Add plan to queue right under Freeze this plan does the same (FRV-651), greyed with the reason when
--     the click would queue nothing
--   * Forever Craft Queue not installed, not enabled in the AddOns list, or too old for its API: the click says which in
--     one line and does nothing else, no error; the menu has no entry and the tooltip no hint. Switched off (/fcq off):
--     one line too, the entry greyed
--   * no profession window is opened for it
--   * a click: with the AH closed the recipe in the profession window, with the AH open the search, as before

local H = require("harness")
local M = require("passmarket")

local QUEUE_FILES = { "JimsForeverSettings.lua", "Locale.lua", "SettingsList.lua", "Core.lua",
    "ForeverCraftQueue.lua", "Queue.lua", "Process.lua", "Events.lua", "Commands.lua", "StationData.lua", "Stations.lua", "Api.lua" }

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
    files[#files + 1] = "trade/Ranks.lua"
    files[#files + 1] = "trade/Leveling.lua"
    files[#files + 1] = "trade/LevelSpans.lua"
    files[#files + 1] = "ui/LevelUp.lua"
    files[#files + 1] = "ui/LevelTicks.lua"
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
    FM.BuyShowPlan = function() w.searched = w.searched + 1 return true end
    FM.RequestPass("refresh")
    M.Settle(FM, env)
    FM.TableSelectTab("picks")
    function w.Pick(key)
        for _, p in ipairs(FM.trade.picks) do
            if p.key == key then return p end
        end
    end
    -- the row menu: its labels and its entries by label; a greyed entry's tooltip as text
    function w.Menu(row)
        local labels, entries = {}, {}
        env.MenuUtil = { CreateContextMenu = function(owner, generate)
            local root = { CreateTitle = function() end, QueueDivider = function() end }
            function root:CreateButton(label, fn)
                local e = { fn = fn, enabled = true }
                function e:SetEnabled(on) self.enabled = on end
                function e:SetTooltip(show) self.tooltip = show end
                function e.Tip()
                    local out = {}
                    local tip = setmetatable({ AddLine = function(_, text) out[#out + 1] = text end,
                        SetText = function(_, text) out[#out + 1] = text end }, { __index = function() return function() end end })
                    env.GameTooltip_SetTitle = function(_, text) out[#out + 1] = text end
                    env.GameTooltip_AddNormalLine = env.GameTooltip_SetTitle
                    e.tooltip(tip, e)
                    return table.concat(out, " | ")
                end
                label = label:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                labels[#labels + 1], entries[label] = label, e
                return e
            end
            generate(owner, root)
        end }
        FM.TableRowClick({ row = type(row) == "table" and row or w.Pick(row) }, "RightButton")
        return entries, table.concat(labels, " | ")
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
    H.eq(w.Click(M.BELT, true), "[FFM] Added to the craft queue: Item 2001 x40 (plan 40)", "the line")
    H.eq(w.q.Rows(), BELT .. " x40", "the plan's 40")
    local row = w.q.ns.Queue()[1]
    H.same({ row.name, row.skillLine, row.profession, row.reagents[1].itemID, row.reagents[1].need },
        { "Belt", 165, "Leatherworking", 7392, 2 }, "the row has what Process queue needs")
    H.eq(w.Click(M.BELT, true), "[FFM] Already in the craft queue: Item 2001 x40 (plan 40)", "a second click")
    H.eq(w.q.Rows(), BELT .. " x40", "never on top")
    for _, n in ipairs({ 5, 90 }) do
        w.q.ns.SetCount(w.q.ns.Queue(), 1, n)
        H.eq(w.Click(M.BELT, true), "[FFM] Craft queue updated: Item 2001 x40 (was x" .. n .. ", plan 40)", n .. " queued")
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
    H.eq(w.Click(M.VEST, true), "[FFM] Added to the craft queue: Item 2010 x90 (for Item 2002) / "
        .. "[FFM] Added to the craft queue: Item 2002 x30 (plan 30)", "a line each")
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
    H.eq(w.Click(M.CURED, true), "[FFM] Craft queue updated: Item 2010 x117 (was x110, plan 7, 110 for other picks)", "its 7 and theirs")
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x117, " .. BELT .. " x40, " .. VEST .. " x30", "the vest keeps the pick's 7")
    -- a pick that is not queued: its needs stay out, the leather crafted for it is not the other's
    w = Load()
    w.Pick(M.BELT).mats[M.CURED] = { craft = 20 }
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x90, " .. VEST .. " x30", "the belt is not queued")
end)

H.test("craft queue: the pick that makes its material goes before it (FRV-722)", function()
    local w = Load()
    local FM, at = w.FM, w.FM.trade.pickAt
    -- the vest buys its 90 cured leather, 20 of them another pick makes
    local vest = w.Pick(M.VEST)
    vest.mats[M.CURED], vest.mats[M.LEATHER] = { ah = 90, top = 160 }, nil
    vest.purchases = { { key = M.CURED, ah = 90, top = 160, cost = 90 * 160 } }
    vest.buys = { { key = M.CURED, ah = 90, top = 160 } }
    local cured = { key = M.CURED, kind = "craft", rank = 9, runs = 20, made = 20, target = 20, makes = 1, since = at, planAt = at,
        listUnits = 20, listAt = 160, unitProfit = 40, unitCost = 112, invest = 2240, expected = 600, deposit = 10, conf = 1, sellShare = 1,
        buys = {}, purchases = {}, mats = {}, steps = { "make 20", "list at 1s 60c for 8h" }, makeStep = 1 }
    table.insert(FM.trade.picks, cured)
    FM.LinksStale()
    H.eq(FM.LinkedUnits(vest, M.CURED), 20, "linked")
    H.eq(w.Click(M.VEST, true), "[FFM] Added to the craft queue: Item 2010 x20 (plan 20) / "
        .. "[FFM] Added to the craft queue: Item 2002 x30 (plan 30)", "a line each")
    H.eq(w.q.Rows(), CURED .. " x20, " .. VEST .. " x30", "its maker first")
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x20, " .. VEST .. " x30", "a second click changes nothing")
    w.Crafted(M.CURED, 20)
    FM.Owned = function(key) return key == M.CURED and 20 or 0 end
    w.q.ns.RemoveRow(w.q.ns.Queue(), 1)
    FM.LinksStale()
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), VEST .. " x30", "made already: only the vest")
    -- one made with an item (the Salt Shaker): no recipe to queue, it is named
    w = Load()
    FM, vest = w.FM, w.Pick(M.VEST)
    vest.mats[M.CURED], vest.mats[M.LEATHER] = { ah = 90, top = 160 }, nil
    vest.purchases = { { key = M.CURED, ah = 90, top = 160, cost = 90 * 160 } }
    table.insert(FM.trade.picks, cured)
    FM.sources.byKey[M.CURED].useItem, FM.sources.byKey[M.CURED].useName = "15846", "Salt Shaker"
    FM.LinksStale()
    H.eq(w.Click(M.VEST, true), "[FFM] Item 2010 of pick #9, which Item 2002 needs, is not queued: made by using your Salt Shaker, "
        .. "no recipe to queue. / [FFM] Added to the craft queue: Item 2002 x30 (plan 30)", "said so")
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

H.test("craft queue: a pick whose recipe is not learned yet is queued as such (FRV-1306)", function()
    local w = Load()
    H.eq(w.Click(M.BOOTS, true), "[FFM] Added to the craft queue: Item 2003 x30 (plan 30, recipe not learned yet)", "the line")
    H.eq(w.q.Rows(), "4 x30", "the plan's 30")
    H.same(w.q.ns.Queue()[1].unlearned, { skill = 100, where = "Trainer Tom, Town" }, "what it takes")
    H.eq(w.Menu(M.BOOTS)["Add plan to queue"].enabled, true, "the menu too")
    -- learned meanwhile: a normal row
    w.FM.sources.byKey[M.BOOTS].learned = true
    H.eq(w.Click(M.BOOTS, true), "[FFM] Already in the craft queue: Item 2003 x30 (plan 30)", "no note")
    H.eq(w.q.ns.Queue()[1].unlearned, nil, "no mark")
    -- a Forever Craft Queue that knows no such rows
    w = Load()
    w.q.api.version = 1
    H.eq(w.Click(M.BOOTS, true), "[FFM] Failed to add Item 2003 to the craft queue: Forever Craft Queue is too old, update it.", "too old")
    H.eq(w.Menu(M.BOOTS)["Add plan to queue"].enabled, false, "greyed")
    w.Click(M.BELT, true)
    H.eq(w.q.Rows(), BELT .. " x40", "a recipe you know as before")
end)

H.test("craft queue: the boots' pick once their recipe is learned", function()
    local w = Load()
    w.FM.sources.byKey[M.BOOTS].learned = true
    w.Click(M.BOOTS, true)
    H.eq(w.q.Rows(), "4 x30", "the plan's 30")
end)

-- The tooltip's hints of a row
local function Hints(w, key)
    w.env.GameTooltip.lines = {}
    w.FM.TableRowHints(type(key) == "table" and key or w.Pick(key))
    local out = {}
    for _, line in ipairs(w.env.GameTooltip.lines) do out[#out + 1] = line[1] end
    return table.concat(out, " | ")
end

H.test("craft queue: without Forever Craft Queue one line says so, no error, no hint and no menu entry (FRV-651)", function()
    local w = Load(true)
    local FM, env = w.FM, w.env
    local function Without(why, what)
        H.eq(w.Click(M.BELT, true):gsub("|.-$", ""), "[FFM] Failed to add Item 2001 to the craft queue: Forever Craft Queue is " .. why .. ".", what)
        H.same({ #w.opened, w.searched }, { 0, 0 }, what .. ": nothing else")
        H.eq(Hints(w, M.BELT):find("Ctrl+LMB", 1, true), nil, what .. ": no hint")
        local entries, labels = w.Menu(M.BELT)
        H.eq(entries["Add plan to queue"], nil, what .. ": no entry")
        H.eq(labels:find("Freeze this plan | Add plan to sniper", 1, true) ~= nil, true, what .. ": " .. labels)
    end
    Without("not installed, get it on CurseForge", "no AddOn")
    local there, on = false, false
    env.C_AddOns = { DoesAddOnExist = function(name) return there and name == "ForeverCraftQueue" end,
        IsAddOnLoaded = function(name) return on and name == "ForeverCraftQueue", on end }
    Without("not installed, get it on CurseForge", "none in the folder")
    there = true
    Without("not enabled in the AddOns list", "installed, not enabled")
    on = true
    Without("too old, update it", "an older one without an API")
    env.ForeverCraftQueueAPI = { version = 0 }
    Without("too old, update it", "an older API")
    env.ForeverCraftQueueAPI = { version = 1 }
    Without("too old, update it", "an API without its functions")
end)

H.test("craft queue: the row menu's Add plan to queue does what Ctrl+click does (FRV-651)", function()
    local w = Load()
    local FM = w.FM
    local entries, labels = w.Menu(M.BELT)
    H.eq(labels:find("Freeze this plan | Add plan to queue | Add plan to sniper", 1, true) ~= nil, true, labels)
    H.eq(entries["Add plan to queue"].enabled, true, "it can be queued")
    H.eq(entries["Add plan to queue"].Tip():find("the plan's 40 into Forever Craft Queue", 1, true) ~= nil, true, "how many")
    entries["Add plan to queue"].fn()
    H.eq(w.q.Rows(), BELT .. " x40", "the plan's 40")
    w.Crafted(M.BELT, 12)
    w.Menu({ stepsOf = w.Pick(M.BELT), key = M.BELT })["Add plan to queue"].fn()
    H.eq(w.q.Rows(), BELT .. " x28", "from the steps line: set to the 28 left, not added")
    w.Menu(M.VEST)["Add plan to queue"].fn()
    H.eq(w.q.Rows(), BELT .. " x28, " .. CURED .. " x90, " .. VEST .. " x30", "the leather before the vests")
    w.q.ns.ClearQueue()
    -- greyed with the reason
    local function Greyed(row, why, what)
        local e = w.Menu(row)["Add plan to queue"]
        H.same({ e ~= nil, e and e.enabled }, { true, false }, what .. ": greyed")
        H.eq(e.Tip():find(why, 1, true) ~= nil, true, what .. ": " .. e.Tip())
    end
    Greyed({ key = M.CLOTH, kind = "flip" }, "Not a craft pick.", "a flip")
    Greyed({ key = M.HAT, kind = "craft", char = "Bankalt", runs = 3 }, "A pick of Bankalt: log in on Bankalt.", "another character's")
    FM.sources.byKey[M.CURED].useItem, FM.sources.byKey[M.CURED].useName = "15846", "Salt Shaker"
    Greyed({ key = M.CURED, kind = "craft", runs = 3 }, "Made by using your Salt Shaker", "made with an item")
    w.Crafted(M.BELT, 28)
    Greyed(M.BELT, "It is done: nothing left to craft.", "a completed pick")
    w.q.env.ForeverCraftQueueSettings.enabled = false
    Greyed(M.VEST, "Forever Craft Queue is off (/fcq on).", "switched off")
    H.eq(w.q.Rows(), "", "nothing queued")
end)

H.test("craft queue: the tooltip's hints, and with Forever Craft Queue off one line says so", function()
    local w = Load()
    local FM = w.FM
    w.Crafted(M.BELT, 3)
    local hints = Hints(w, M.BELT)
    H.eq(hints:find("LMB: open in the profession window |", 1, true) ~= nil, true, "the AH closed: " .. hints)
    H.eq(hints:find("Ctrl+LMB: add 37 Item 2001 to the craft queue", 1, true) ~= nil, true, "what it adds: " .. hints)
    FM.ahOpen = true
    hints = Hints(w, M.BELT)
    H.eq(hints:find("LMB: buy it on the Buying tab", 1, true) ~= nil, true, "the AH open: " .. hints)
    H.eq(hints:find("profession window", 1, true), nil, "no recipe on a click")
    H.eq(Hints(w, M.BOOTS):find("Ctrl+LMB: add 30 Item 2003 to the craft queue", 1, true) ~= nil, true, "a recipe to learn too (FRV-1306)")
    H.eq(Hints(w, { key = M.CLOTH, kind = "flip" }):find("Ctrl+LMB", 1, true), nil, "nothing to queue: no hint")
    w.q.env.ForeverCraftQueueSettings.enabled = false
    H.eq(w.Click(M.BELT, true):find("Forever Craft Queue is off (/fcq on)", 1, true) ~= nil, true, "switched off")
    H.eq(w.q.Rows(), "", "nothing queued")
end)

H.test("craft queue: a click opens the recipe away from the AH and the Buy tab at it", function()
    local w = Load()
    w.Crafted(M.BELT, 3)
    H.eq(w.Click(M.BELT), "", "no line")
    H.same(w.opened, { BELT .. " x37" }, "its recipe with the crafts left")
    H.eq(w.searched, 0, "no Buy tab")
    w.Click(M.BOOTS)
    H.eq(#w.opened, 1, "a recipe to learn: as any row")
    w.FM.ahOpen = true
    local before = w.searched
    w.Click(M.BELT)
    H.same({ #w.opened, w.searched }, { 1, before + 1 }, "at the AH the Buy tab")
    H.eq(w.q.Rows(), "", "a click queues nothing")
end)

---------------------------------------------------------------- Learn's rows (FRV-1306)

-- Learn's list ("learn" Recipes, "levelup" Level up) shown, and a stretch of the route from a skill to another
local function Learn(w, list)
    w.FM.GetSettings().tableLearnList = list
    w.FM.TableSelectTab("learn")
    H.eq(w.FM.TableUI.CurrentTab().id, list, "the list")
end

local function Stretch(w, key, from, to, crafts, way)
    local craft = w.FM.sources.byKey[key]
    local src
    for _, rows in ipairs({ w.FM.trade.crafts, w.FM.trade.learn }) do
        for _, row in ipairs(rows) do src = src or row.key == key and row or nil end
    end
    return { key = key, levelUp = true, src = src, crafts = crafts, makes = craft.makes,
        stretch = { from = from, to = to, key = key, craft = craft, crafts = crafts, cand = { way = way } } }
end

local PATTERN = { req = 120, ah = true, route = { kind = "ah", key = "1", req = 120 } }

H.test("learn queue: a Level up stretch goes in with its crafts rounded up, learned or not, in the order of the clicks", function()
    local w = Load()
    Learn(w, "levelup")
    local boots, belt = Stretch(w, M.BOOTS, 120, 135, 116.2, PATTERN), Stretch(w, M.BELT, 135, 150, 12)
    H.eq(w.Click(boots, true), "[FFM] Added to the craft queue: Item 2003 x117 (recipe not learned yet)", "above your skill, not learned")
    H.same(w.q.ns.Queue()[1].unlearned, { skill = 120, where = "Pattern on the AH" }, "what its stretch says")
    H.eq(w.Click(belt, true), "[FFM] Added to the craft queue: Item 2001 x12", "one you know")
    H.eq(w.q.Rows(), "4 x117, " .. BELT .. " x12", "as clicked")
    H.eq(w.q.ns.Queue()[2].unlearned, nil, "a normal row")
    H.eq(w.Click(boots, true), "[FFM] Already in the craft queue: Item 2003 x117 (recipe not learned yet)", "again: not added")
    boots.crafts = 90
    H.eq(w.Click(boots, true), "[FFM] Craft queue updated: Item 2003 x90 (was x117, recipe not learned yet)", "the row's number now")
    H.same({ #w.opened, w.searched }, { 0, 0 }, "no window opened, nothing searched")
    -- the colors: the note in orange
    H.eq(tostring(w.env.printed[1]):find(w.FM.COLOR.ORANGE .. "recipe not learned yet|r", 1, true) ~= nil, true, "orange")
end)

H.test("learn queue: one recipe in two stretches is one row with the sum, also after a reload", function()
    local w = Load()
    Learn(w, "levelup")
    local first, second = Stretch(w, M.BELT, 58, 70, 30), Stretch(w, M.BELT, 100, 130, 144)
    w.Click(first, true)
    H.eq(w.Click(second, true), "[FFM] Craft queue updated: Item 2001 x174 (was x30, two stretches of the route)", "the sum")
    H.eq(w.Click(second, true), "[FFM] Already in the craft queue: Item 2001 x174 (two stretches of the route)", "again")
    second.crafts = 100
    w.Click(second, true)
    H.eq(w.q.Rows(), BELT .. " x130", "its own part changes")
    -- what a reload leaves: the saved data and the queue
    local saved = w.FM.R().queueAsked
    local later = Load()
    later.FM.R().queueAsked = saved
    later.q.ns.AddRecipe({ recipeID = BELT, name = "Belt", skillLine = 165 }, 130)
    Learn(later, "levelup")
    later.Click(first, true)
    H.eq(later.q.Rows(), BELT .. " x130", "still both")
    -- 20 crafted: the route starts higher now, its first stretch is the same one with less to do
    w.env.clock = w.FM.trade.pickAt + 30
    w.Click(first, true)
    w.Click(second, true)
    w.Crafted(M.BELT, 20)
    w.q.ns.SetCount(w.q.ns.Queue(), 1, 110)
    w.env.clock = w.FM.trade.pickAt + 120
    w.Click(Stretch(w, M.BELT, 65, 70, 10), true)
    H.eq(w.q.Rows(), BELT .. " x110", "10 and 100, the old 58 to 70 is not counted beside it")
    -- removed from the queue: nothing of it counts any more
    w.q.ns.ClearQueue()
    w.Click(first, true)
    H.eq(w.q.Rows(), BELT .. " x30", "the other stretch is not back")
end)

H.test("learn queue: the materials this character crafts go before the row; two rows that need one share it", function()
    local w = Load()
    Learn(w, "levelup")
    H.eq(w.Click(Stretch(w, M.VEST, 100, 110, 10), true), "[FFM] Added to the craft queue: Item 2010 x30 (for Item 2002) / "
        .. "[FFM] Added to the craft queue: Item 2002 x10", "a line each")
    H.eq(w.q.Rows(), CURED .. " x30, " .. VEST .. " x10", "the leather first")
    w.Click(Stretch(w, M.VEST, 120, 125, 5), true)
    H.eq(w.q.Rows(), CURED .. " x45, " .. VEST .. " x15", "both stretches' leather")
    -- the leather is a stretch of the route too
    H.eq(w.Click(Stretch(w, M.CURED, 50, 60, 12), true), "[FFM] Craft queue updated: Item 2010 x57 (was x45, 45 for other rows)", "its own and theirs")
    w.Click(Stretch(w, M.VEST, 120, 125, 5), true)
    H.eq(w.q.Rows(), CURED .. " x57, " .. VEST .. " x15", "a second click changes nothing")
    -- no numbers for a preview: the row alone, and why
    w = Load()
    Learn(w, "levelup")
    w.FM.PickPreview = function() return nil, "the marketplace has no numbers yet" end
    H.eq(w.Click(Stretch(w, M.VEST, 100, 110, 10), true), "[FFM] The materials you could craft for Item 2002 are not queued: "
        .. "the marketplace has no numbers yet. / [FFM] Added to the craft queue: Item 2002 x10", "said so")
    H.eq(w.Click(Stretch(w, M.BELT, 100, 110, 10), true), "[FFM] Added to the craft queue: Item 2001 x10", "nothing of it is crafted: no line")
end)

H.test("learn queue: a pick and a stretch of one recipe are added up, whichever is clicked first", function()
    local w = Load()
    w.Click(M.BELT, true)
    Learn(w, "levelup")
    H.eq(w.Click(Stretch(w, M.BELT, 100, 110, 10), true), "[FFM] Craft queue updated: Item 2001 x50 (was x40, 40 for other rows)", "the pick's 40 stay")
    w.FM.TableSelectTab("picks")
    H.eq(w.Click(M.BELT, true), "[FFM] Already in the craft queue: Item 2001 x50 (plan 40, 10 from Learn)", "and the stretch's 10")
    -- a stretch queued alone does not make the pick queued
    w = Load()
    Learn(w, "levelup")
    w.Click(Stretch(w, M.BELT, 100, 110, 10), true)
    w.Click(Stretch(w, M.BELT, 100, 110, 10), true)
    H.eq(w.q.Rows(), BELT .. " x10", "the pick was never clicked")
end)

H.test("learn queue: what was crafted meanwhile is taken off once, for the picks first", function()
    local w = Load()
    local at = w.FM.trade.pickAt
    w.Click(M.BELT, true)
    Learn(w, "levelup")
    w.env.clock = at + 30
    w.Click(Stretch(w, M.BELT, 100, 110, 10), true)
    w.Click(Stretch(w, M.VEST, 100, 110, 10), true)
    w.Click(Stretch(w, M.VEST, 120, 125, 5), true)
    H.eq(w.q.Rows(), BELT .. " x50, " .. CURED .. " x45, " .. VEST .. " x15", "the queue")
    -- 20 belts are the pick's; 30 leather and 10 vests the first stretch's
    w.Crafted(M.BELT, 20)
    w.Crafted(M.CURED, 30)
    w.Crafted(M.VEST, 10)
    w.env.clock = at + 120
    w.Click(Stretch(w, M.BELT, 100, 110, 10), true)
    w.Click(Stretch(w, M.VEST, 120, 125, 5), true)
    H.eq(w.q.Rows(), BELT .. " x30, " .. CURED .. " x15, " .. VEST .. " x5", "20 belts of the pick and 10, the second stretch whole")
    w.Click(Stretch(w, M.VEST, 120, 125, 5), true)
    H.eq(w.q.Rows(), BELT .. " x30, " .. CURED .. " x15, " .. VEST .. " x5", "clicked again: the same")
    -- broken saved data is left out
    local me = w.FM.PlayerName()
    w.FM.R().queueAsked[me] = { list = { 5, { k = "1" }, { k = M.VEST, s = VEST, n = 5, y = 1, m = { [M.CURED] = 3 }, h = {} } }, from = { x = 1 } }
    w.Click(Stretch(w, M.VEST, 120, 125, 5), true)
    H.eq(#w.FM.R().queueAsked[me].list, 1, "the new one alone")
end)

H.test("learn queue: a queued pick still counts after a reload", function()
    local w = Load()
    w.Click(M.BELT, true)
    Learn(w, "levelup")
    w.Click(Stretch(w, M.BELT, 100, 110, 10), true)
    local later = Load()
    later.FM.R().queueAsked = w.FM.R().queueAsked
    later.q.ns.AddRecipe({ recipeID = BELT, name = "Belt", skillLine = 165 }, 50)
    Learn(later, "levelup")
    later.Click(Stretch(later, M.BELT, 100, 110, 10), true)
    H.eq(later.q.Rows(), BELT .. " x50", "the pick's 40 are not lost")
end)

H.test("learn queue: a pick queued before a reload counts with the first click on Learn after it", function()
    local w = Load()
    w.q.ns.AddRecipe({ recipeID = BELT, name = "Belt", skillLine = 165 }, 40)
    Learn(w, "levelup")
    local stretch = Stretch(w, M.BELT, 100, 110, 10)
    H.eq(w.Click(stretch, true), "[FFM] Craft queue updated: Item 2001 x50 (was x40, 40 for other rows)", "nothing of Learn was asked for before")
    w.Click(stretch, true)
    H.eq(w.q.Rows(), BELT .. " x50", "and with the next one")
    -- a pick of the material the stretch crafts on the way
    w = Load()
    table.insert(w.FM.trade.picks, { key = M.CURED, kind = "craft", runs = 7, target = 7, since = w.FM.trade.pickAt, planAt = w.FM.trade.pickAt })
    w.Click(M.CURED, true)
    Learn(w, "levelup")
    w.Click(Stretch(w, M.VEST, 100, 110, 10), true)
    H.eq(w.q.Rows(), CURED .. " x37, " .. VEST .. " x10", "its 7 and the vests' 30")
end)

H.test("learn queue: a pick whose row you removed does not come back with a stretch of its recipe", function()
    local w = Load()
    w.Click(M.BELT, true)
    w.q.ns.ClearQueue()
    Learn(w, "levelup")
    local stretch = Stretch(w, M.BELT, 100, 110, 10)
    w.Click(stretch, true)
    H.eq(w.q.Rows(), BELT .. " x10", "the stretch alone")
    H.eq(w.Click(stretch, true), "[FFM] Already in the craft queue: Item 2001 x10", "a second click")
    w.Click(Stretch(w, M.BELT, 120, 125, 5), true)
    H.eq(w.q.Rows(), BELT .. " x15", "a second stretch")
end)

H.test("learn queue: the materials crafted for one stretch are not free for the next one", function()
    local w = Load()
    Learn(w, "levelup")
    w.Click(Stretch(w, M.VEST, 100, 110, 10), true)
    -- Process queue makes the 30 leather first
    w.Crafted(M.CURED, 30)
    w.FM.Owned = function(key) return key == M.CURED and 30 or 0 end
    w.q.ns.RemoveRow(w.q.ns.Queue(), 1)
    w.Click(Stretch(w, M.VEST, 120, 125, 5), true)
    H.eq(w.q.Rows(), CURED .. " x15, " .. VEST .. " x15", "15 more leather for the 5 vests")
    -- 4 vests made: the first stretch keeps 18 of the 18 left
    w.Crafted(M.VEST, 4)
    w.FM.Owned = function(key) return key == M.CURED and 18 or 0 end
    w.Click(Stretch(w, M.VEST, 120, 125, 5), true)
    H.eq(w.q.Rows(), CURED .. " x15, " .. VEST .. " x11", "still 15")
    -- its own stretch again: what was made for it is there
    w.Click(Stretch(w, M.VEST, 104, 110, 6), true)
    H.eq(w.q.Rows(), CURED .. " x15, " .. VEST .. " x11", "nothing more for the first one")
end)

H.test("learn queue: what was crafted for a stretch is not the pick's queued after it (FRV-1308)", function()
    -- a stretch of 10 vests, its 30 leather crafted, no vest yet
    local function Crafted(belt)
        local w = Load()
        w.at = w.FM.trade.pickAt
        if belt then w.Pick(M.BELT).mats[M.CURED] = belt end
        -- (the plan's vests, not clicked, would take the leather first)
        for i = #w.FM.trade.picks, 1, -1 do
            if belt and w.FM.trade.picks[i].key == M.VEST then table.remove(w.FM.trade.picks, i) end
        end
        for _, r in ipairs(belt and w.FM.sources.byKey[M.BELT].reagents or {}) do r.key = M.CURED end
        w.env.clock = w.at + 30
        Learn(w, "levelup")
        w.Click(Stretch(w, M.VEST, 100, 110, 10), true)
        w.Crafted(M.CURED, 30)
        w.held = 30
        w.FM.Owned = function(key) return key == M.CURED and w.held or 0 end
        w.q.ns.RemoveRow(w.q.ns.Queue(), 1)
        w.env.clock = w.at + 120
        w.FM.TableSelectTab("picks")
        return w
    end
    local w = Crafted()
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x90, " .. VEST .. " x40", "the pick of the same recipe: its 90, the stretch keeps its 30")
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x90, " .. VEST .. " x40", "a second click changes nothing")
    -- what is crafted from then on is the pick's, also over a /reload
    w.env.clock = w.at + 180
    table.insert(w.FM.R().crafts, string.format("%d,%s,20,20,%s,%s,", w.at + 150, M.CURED, w.FM.PlayerName(), M.CURED))
    w.held = 50
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x70, " .. VEST .. " x40", "20 of its 90 made")
    -- the stretch's row clicked again takes its leather over
    Learn(w, "levelup")
    w.Click(Stretch(w, M.VEST, 100, 110, 10), true)
    w.Click(Stretch(w, M.VEST, 100, 110, 10), true)
    H.eq(w.q.Rows(), CURED .. " x70, " .. VEST .. " x40", "the stretch again: the same")
    -- broken saved data of what was crafted is left out, the rest stays
    w.FM.R().queueAsked[w.FM.PlayerName()].list[1].c = { [M.CURED] = { 5 }, x = 1 }
    w.Click(Stretch(w, M.VEST, 100, 110, 10), true)
    H.eq(#w.FM.R().queueAsked[w.FM.PlayerName()].list, 1, "no error")
    -- a pick of another recipe that takes the leather: 40 belts of 2, all crafted
    w = Crafted({ craft = 80 })
    w.Click(M.BELT, true)
    H.eq(w.q.Rows(), VEST .. " x10, " .. CURED .. " x80, " .. BELT .. " x40", "another recipe's pick: its 80")
    -- 30 of them bought: the stretch's leather is not the pick's made, nor the bought ones twice
    w = Crafted({ craft = 50, ah = 30 })
    w.held = 60
    w.Click(M.BELT, true)
    H.eq(w.q.Rows(), VEST .. " x10, " .. CURED .. " x50, " .. BELT .. " x40", "the 50 its plan crafts")
    Learn(w, "levelup")
    w.Click(Stretch(w, M.VEST, 100, 110, 10), true)
    w.FM.TableSelectTab("picks")
    w.Click(M.BELT, true)
    H.eq(w.q.Rows(), VEST .. " x10, " .. CURED .. " x50, " .. BELT .. " x40", "also after its stretch is clicked again")
    -- a plan made since counts the stretch's leather as yours
    w = Crafted()
    w.FM.RequestPass("refresh")
    M.Settle(w.FM, w.env)
    H.eq(w.Pick(M.VEST).mats[M.CURED].stock, 30, "its plan uses the 30")
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x90, " .. VEST .. " x40", "they are crafted again for it")
    w = Crafted()
    w.Pick(M.VEST).runs, w.Pick(M.VEST).target, w.Pick(M.VEST).planAt = 10, 10, w.at + 90
    w.Pick(M.VEST).mats[M.CURED] = { stock = 30 }
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x30, " .. VEST .. " x20", "also when the plan crafts none")
    w = Crafted()
    w.Pick(M.VEST).runs, w.Pick(M.VEST).target, w.Pick(M.VEST).planAt = 10, 10, w.at + 90
    w.Pick(M.VEST).mats[M.CURED] = { stock = 30 }
    table.insert(w.FM.trade.picks, { key = M.CURED, kind = "craft", runs = 7, target = 7, since = w.at + 90, planAt = w.at + 90 })
    w.Click(M.VEST, true)
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x30, " .. VEST .. " x20", "a pick of the leather that was never clicked stays out")
    -- 4 of the stretch's vests made, then its row clicked again: the 12 leather in them are still no pick's
    w = Crafted({ craft = 50, ah = 30 })
    w.Crafted(M.VEST, 4)
    w.held = 48
    Learn(w, "levelup")
    w.Click(Stretch(w, M.VEST, 104, 110, 6), true)
    w.FM.TableSelectTab("picks")
    w.Click(M.BELT, true)
    H.eq(w.q.Rows(), VEST .. " x6, " .. CURED .. " x50, " .. BELT .. " x40", "the 50 the belts' plan crafts")
    -- replaced by a shorter stretch: the leather it does not use is free
    w = Crafted()
    Learn(w, "levelup")
    w.Click(Stretch(w, M.VEST, 100, 110, 5), true)
    w.FM.TableSelectTab("picks")
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x75, " .. VEST .. " x35", "15 of the 30 are the pick's")
    -- the stretch's row removed: its leather is free
    w = Crafted()
    w.q.ns.ClearQueue()
    w.Click(M.VEST, true)
    H.eq(w.q.Rows(), CURED .. " x60, " .. VEST .. " x30", "the pick uses it then")
end)

H.test("learn queue: a recipe of Recipes asks how many items to make", function()
    local w = Load()
    Learn(w, "learn")
    local asked
    w.FM.QueueAskItems = function(key, queue) asked = { key = key, queue = queue } end
    local craft = w.FM.sources.byKey[M.BOOTS]
    local row = { key = M.BOOTS, craft = craft, learned = false }
    H.eq(w.Click(row, true), "", "nothing yet")
    H.eq(asked.key, M.BOOTS, "the window asks")
    H.eq(w.q.Rows(), "", "nothing queued yet")
    H.eq(asked.queue(20), true, "typed")
    H.eq(w.q.Rows(), "4 x20", "queued")
    asked.queue(5)
    H.eq(w.q.Rows(), "4 x5", "another number is set")
    craft.makes = 2
    asked.queue(5)
    H.eq(w.q.Rows(), "4 x3", "items, not crafts: 3 crafts of 2")
    w.q.env.ForeverCraftQueueSettings.enabled = false
    H.same({ asked.queue(7) }, { false, "Forever Craft Queue is off (/fcq on)" }, "switched off meanwhile: the window says so")
    H.eq(w.q.Rows(), "4 x3", "unchanged")
end)

H.test("learn queue: what is refused says why in one line", function()
    local w = Load()
    Learn(w, "levelup")
    local function No(row, why, what)
        H.eq(w.Click(row, true), "[FFM] Failed to add " .. why, what)
        H.eq(w.q.Rows(), "", what .. ": nothing queued")
        H.same({ #w.opened, w.searched }, { 0, 0 }, what .. ": nothing else")
    end
    No({ levelUp = true, stretch = { from = 45, to = 60, gap = true } },
        "this stretch to the craft queue: no recipe from skill 45 to 60.", "a stretch without a recipe")
    local other = Stretch(w, M.BELT, 100, 110, 10)
    other.stretch.craft = { key = M.BELT, spell = 1, profName = "Leatherworking", learned = true, other = true, charName = "Bankalt" }
    No(other, "Item 2001 to the craft queue: Bankalt knows it: log in on Bankalt.", "another character's")
    local tool = Stretch(w, M.BELT, 100, 110, 10)
    tool.stretch.craft = { key = M.BELT, spell = 1, profName = "Leatherworking", learned = true, useItem = "15846", useName = "Salt Shaker" }
    No(tool, "Item 2001 to the craft queue: made by using your Salt Shaker, no recipe to queue.", "made with an item")
    w.q.api.version = 1
    No(Stretch(w, M.BOOTS, 120, 135, 117, PATTERN), "Item 2003 to the craft queue: Forever Craft Queue is too old, update it.", "an older one")
    w.q.env.ForeverCraftQueueSettings.enabled = false
    No(Stretch(w, M.BELT, 100, 110, 10), "Item 2001 to the craft queue: Forever Craft Queue is off (/fcq on).", "switched off")
    w.q.env.ForeverCraftQueueSettings.enabled = true
    w.Click(Stretch(w, M.BELT, 100, 110, 10), true)
    H.eq(w.q.Rows(), BELT .. " x10", "the older one takes a recipe you know")
end)

H.test("learn queue: without Forever Craft Queue the click opens the recipe; the hints and the menu", function()
    local w = Load(true)
    Learn(w, "levelup")
    local belt, boots = Stretch(w, M.BELT, 100, 110, 10), Stretch(w, M.BOOTS, 120, 135, 117, PATTERN)
    w.Click(belt, true)
    H.eq(#w.opened, 1, "opened")
    H.eq(Hints(w, belt):find("Ctrl+LMB: open in Leatherworking", 1, true) ~= nil, true, "its hint")
    H.eq(w.Click(boots, true):find("you don't know this recipe yet", 1, true) ~= nil, true, "as before")
    H.eq(w.Click({ levelUp = true, stretch = { from = 45, to = 60, gap = true } }, true), "", "a stretch without a recipe: nothing")
    -- a click of its own says what is missing
    w.FM.SetClickBinding("row.queue", "ALT-BUTTON1")
    w.env.IsAltKeyDown = function() return true end
    H.eq(w.Click(belt):find("Forever Craft Queue is not installed", 1, true) ~= nil, true, "what is missing")
    w = Load()
    Learn(w, "levelup")
    local hints = Hints(w, belt)
    H.eq(hints:find("Ctrl+LMB: add 10 Item 2001 to the craft queue", 1, true) ~= nil, true, hints)
    H.eq(hints:find("open in Leatherworking", 1, true), nil, "one hint for the click")
    H.eq(Hints(w, boots):find("Ctrl+LMB: add 117 Item 2003 to the craft queue", 1, true) ~= nil, true, "not learned too")
    w.Menu(belt)["Open recipe"].fn()
    H.eq(#w.opened, 1, "the menu opens it")
    H.eq(w.Menu(boots)["Open recipe"], nil, "not one to learn")
    -- Open recipe with a click of its own
    w.FM.SetClickBinding("row.recipe", "ALT-BUTTON1")
    hints = Hints(w, belt)
    H.eq(hints:find("Alt+LMB: open in Leatherworking", 1, true) ~= nil, true, "both hints then")
    -- Craft as it was
    w.FM.SetClickBinding("row.recipe", "CTRL-BUTTON1")
    w.FM.TableSelectTab("latest")
    w.Click(belt.src, true)
    H.eq(#w.opened, 2, "Craft opens the recipe")
    H.eq(w.Menu(belt.src)["Open recipe"], nil, "its menu as before")
    H.eq(w.q.Rows(), "", "and queues nothing")
end)

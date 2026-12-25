-- ForeverFreeMarket trade/RecipeLine.lua and ui/RecipeLine.lua: cost, profit and "Shop materials" in Blizzard's profession
-- window (FRV-499), the whole AddOn loaded on the richer frames of tests/lib/ui_stubs.lua with a faked window.
-- Rules:
--   * the numbers are those of the recipe's row on the Craft tab, found by the recipe's spell, a variant's too; another
--     character's row is none; a part without a price reads "no price yet"
--   * the materials to buy: for the crafts asked for, less what you hold (used once), each once, no vendor material; one
--     the row crafts itself by its own materials, for the crafts still missing; an unpriced reagent too; of a vendor
--     material the AH has a few units of under the vendor's price only those (FRV-887)
--   * a recipe without a row, a linked, guild or NPC window, the setting off, the marketplace off: no line; before the
--     session's first numbers one line that says how to get them
--   * "Shop materials" at the AH fills the Buying tab's Selection list; away from it, or with nothing to buy, a chat line
--   * the line stands on Forever Craft Queue's upper row while that shows, else on the page itself
-- How it looks in the real window and in a fight is the in-game test's job.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("ah_window")

local ADDON = "addons/ForeverFreeMarket"
local BELT, HIDE, SALT, THREAD, SCALE = "6468", "4236", "4289", "2320", "6470"
local SPELL = 7954

-- A belt from 2 cured hides (each crafted from 1 raw hide "783" and 3 salt), 4 scales and a vendor's thread
local function Row()
    return { key = BELT, cost = 11200, sell = 16000, profit = 4000, craft = { spell = SPELL, reagents = {} }, parts = {
        { key = HIDE, n = 2, src = "craft", makes = 1, sure = 1, parts = {
            { key = "783", n = 1, src = "ah" }, { key = SALT, n = 3, src = "vendor" } } },
        { key = SCALE, n = 4, src = "ah" },
        { key = THREAD, n = 1, src = "vendor" },
    } }
end

local function Load()
    local FM, env = H.LoadAddon(ADDON, {})
    UI.Install(env)
    for _, file in ipairs(AH.FILES) do
        local chunk = assert(loadfile(ADDON .. "/" .. file))
        setfenv(chunk, env)
        chunk("ForeverFreeMarket", FM)
    end
    env.clock = FM.EPOCH + 400000 * 60
    env.InCombatLockdown = function() return false end
    env.FireEvent("ADDON_LOADED", "ForeverFreeMarket")
    env.FireEvent("PLAYER_LOGIN")
    return FM, env
end

-- The profession window with its page, showing recipe w.id
local function Window(FM, env)
    local w = { id = SPELL }
    env.C_TradeSkillUI = env.C_TradeSkillUI or {}
    env.C_TradeSkillUI.IsTradeSkillLinked = function() return w.linked == true end
    env.C_TradeSkillUI.IsTradeSkillGuild = function() return w.guild == true end
    env.C_TradeSkillUI.IsNPCCrafting = function() return w.npc == true end
    local page = env.CreateFrame("Frame", nil, env.UIParent)
    page.SchematicForm = env.CreateFrame("Frame", nil, page)
    page.SchematicForm.GetRecipeInfo = function() return w.id and { recipeID = w.id } or nil end
    page.ValidateControls = function() end
    env.hooksecurefunc = function(object, name, fn)
        local before = object[name]
        object[name] = function(...) before(...) fn(...) end
    end
    env.ProfessionsFrame = { CraftingPage = page }
    env.FireEvent("ADDON_LOADED", "Blizzard_Professions")
    w.page, w.line = page, env.ForeverMarketRecipeLine
    function w.Select(id) w.id = id page:ValidateControls() end
    function w.Text()
        if not w.line:IsShown() then return nil end
        local text = (w.line.top:GetText() or "") .. " / " .. (w.line.bottom:GetText() or "")
        return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    function w.Shop(count)
        w.line.count:SetText(count)
        local from = #env.printed
        UI.Fire(w.line.shop, "OnClick")
        return #env.printed > from and env.printed[#env.printed] or nil
    end
    return w
end

local function Needs(FM, row, crafts, held)
    local out = {}
    for _, e in ipairs(FM.RecipeNeeds(row, crafts, function(key) return held and held[key] or 0 end)) do
        out[#out + 1] = e.key .. "x" .. e.need
    end
    return table.concat(out, " ")
end

H.test("recipe line: the AH materials for a number of crafts, less what you hold", function()
    local FM = Load()
    H.eq(Needs(FM, Row(), 1), "783x2 6470x4", "one craft: the hides' raw hide, no vendor material")
    H.eq(Needs(FM, Row(), 5), "783x10 6470x20", "five")
    H.eq(Needs(FM, Row(), 5, { [HIDE] = 4, ["783"] = 1, [SCALE] = 20 }), "783x5", "4 cured hides held: 6 to craft, 1 raw hide held")
    H.eq(Needs(FM, Row(), 1, { [HIDE] = 2, [SCALE] = 9 }), "", "all held")
    H.eq(Needs(FM, Row(), 0), "783x2 6470x4", "at least one craft")
    local pairs3 = Row()
    pairs3.parts[1].sure, pairs3.parts[1].n = 3, 4
    H.eq(Needs(FM, pairs3, 1), "783x2 6470x4", "a craft that makes 3: 4 hides take 2 crafts")
    local twice = { key = BELT, craft = {}, parts = { { key = SCALE, n = 2, src = "ah" },
        { key = HIDE, n = 1, src = "craft", makes = 1, parts = { { key = SCALE, n = 3, src = "last" } } } } }
    H.eq(Needs(FM, twice, 2, { [SCALE] = 5 }), "6470x5", "a material needed twice: once in the list, what you hold used once")
    FM.VendorUnit = function(key) return key == THREAD and 10 or nil end
    local unpriced = { key = BELT, missing = SCALE, parts = { { key = HIDE, n = 1, src = "ah" } },
        craft = { reagents = { { key = HIDE, n = 1 }, { key = SCALE, n = 4 }, { key = THREAD, n = 1 } } } }
    H.eq(Needs(FM, unpriced, 2), "4236x2 6470x8", "a material without a price is listed too, the vendor's is not")
    -- 25 threads for 5 crafts, 3 of them on the AH under the vendor's price; the hides need some too
    local threads = { key = BELT, craft = {}, parts = { { key = THREAD, n = 5, src = "ah", atVendor = 22, of = 25, vendorUnit = 100 },
        { key = HIDE, n = 1, src = "craft", makes = 1, parts = { { key = THREAD, n = 1, src = "ah", atVendor = 2, of = 5 } } } } }
    H.eq(Needs(FM, threads, 5), "2320x3", "the 3 cheap ones, the rest is the vendor's")
    H.eq(Needs(FM, threads, 5, { [THREAD] = 28, [HIDE] = 0 }), "2320x2", "28 held: 2 of the 30 missing")
    H.eq(Needs(FM, threads, 1, { [THREAD] = 9 }), "", "all held")
end)

H.test("recipe line: the numbers of the recipe's row on the Craft tab", function()
    local FM = Load()
    local mine, other = Row(), Row()
    other.craft = { spell = SPELL, other = true, char = "Alt" }
    FM.trade = { crafts = { other, { key = BELT, variants = { { key = BELT, craft = { spell = 1 } }, mine } } } }
    H.eq(FM.RecipeRow(SPELL), mine, "your character's variant, not the other character's row")
    H.eq(FM.RecipeRow(99), nil, "a recipe without a row")
    H.eq(FM.RecipeRow(nil), nil, "no recipe selected")
    H.same({ FM.RecipeNumbers(mine) }, { 11200, 16000, 4000 }, "materials, list at, profit")
    mine.listAt = 17000
    H.eq((select(2, FM.RecipeNumbers(mine))), 17000, "a risen price: what to list it at")
end)

H.test("recipe line: it follows the selection, the window's owner, the settings and the numbers", function()
    local FM, env = Load()
    FM.trade = nil
    local w = Window(FM, env)
    H.eq(w.Text(), " / Open the marketplace once for this recipe's cost and profit.", "no numbers yet")
    H.eq(w.line.shop:IsShown(), false, "nothing to shop yet")
    FM.trade = { crafts = { Row() } }
    FM.RecipeLineUpdate()
    local text = w.Text():gsub("|cFF%x+", "")
    H.eq(text, "Materials 1g 12s 0c  ·  List at 1g 60s 0c / Profit +40s 0c per craft", "the row's numbers")
    w.Select(99)
    H.eq(w.Text(), nil, "a recipe Forever Free Market does not know")
    w.Select(SPELL)
    H.eq(w.Text() ~= nil, true, "and back")
    for _, kind in ipairs({ "linked", "guild", "npc" }) do
        w[kind] = true
        w.Select(SPELL)
        H.eq(w.Text(), nil, "a window that is not yours: " .. kind)
        w[kind] = false
    end
    FM.GetSettings().recipeLine = false
    FM.RecipeLineUpdate()
    H.eq(w.Text(), nil, "the setting off")
    FM.GetSettings().recipeLine = true
    FM.RecipeLineUpdate()
    FM.SetPartEnabled("market", false)
    H.eq(w.Text(), nil, "the marketplace off: gone at once")
    FM.SetPartEnabled("market", true)
    H.eq(w.Text() ~= nil, true, "on again: back at once")
    local bare = Row()
    bare.cost, bare.sell, bare.profit = nil, nil, nil
    FM.trade = { crafts = { bare } }
    FM.RecipeLineUpdate()
    H.eq(w.Text(), "Materials no price yet  ·  List at no price yet / Profit no price yet", "a part without a price")
end)

H.test("recipe line: Shop materials lists what is missing on Buying", function()
    local FM, env = Load()
    FM.trade = { crafts = { Row() } }
    local w = Window(FM, env)
    local held = { [SCALE] = 6 }
    FM.Owned = function(key) return held[key] or 0, 0, 0, 0 end
    FM.InMail = function(key) return key == SCALE and 1 or 0, 0, 0 end
    local shown, searched
    FM.BuyShowSelection = function(title, entries) shown = { title, entries } return true end
    FM.SearchAtAH = function(entries) searched = entries return #entries end
    FM.R().names[BELT] = "Deviate Scale Belt"
    H.eq(w.Shop("3"):find("Open the Auction House", 1, true) ~= nil, true, "away from the AH")
    H.eq(shown, nil, "nothing opened")
    FM.ahOpen = true
    H.eq(w.Shop("3"), nil, "no chat line")
    H.same(shown, { "Deviate Scale Belt", { { key = "783", need = 6 }, { key = SCALE, need = 5 } } },
        "3 crafts: 12 scales less 6 in the bags and 1 in the mail")
    shown = nil
    w.Shop("")
    H.same(shown[2], { { key = "783", need = 2 } }, "an empty box is one craft")
    shown, held["783"] = nil, 50
    H.eq(w.Shop("1"):find("Nothing to buy on the AH for 1 craft of Deviate Scale Belt", 1, true) ~= nil, true, "nothing missing")
    H.eq(shown, nil, "nothing opened then")
    held["783"] = 0
    FM.BuyTabOn = function() return false end
    w.Shop("1")
    H.same({ shown, searched }, { nil, { { key = "783", need = 2 } } }, "without Buying: as a click on a row")
end)

H.test("recipe line: above Forever Craft Queue's rows while they show, else on the page", function()
    local FM, env = Load()
    FM.trade = { crafts = { Row() } }
    local w = Window(FM, env)
    local function On() return (select(2, w.line:GetPoint(1))) end
    H.eq(On(), w.page, "without it: on the page")
    env.ForeverCraftQueueAddAllButton = env.CreateFrame("Button", nil, w.page)
    env.ForeverCraftQueueOpenButton = env.CreateFrame("Button", nil, w.page)
    w.Select(SPELL)
    H.eq(On(), env.ForeverCraftQueueAddAllButton, "with it: on its upper row")
    env.ForeverCraftQueueOpenButton:Hide()
    H.eq(On(), w.page, "switched off: on the page at once")
    env.ForeverCraftQueueOpenButton:Show()
    H.eq(On(), env.ForeverCraftQueueAddAllButton, "and back")
end)

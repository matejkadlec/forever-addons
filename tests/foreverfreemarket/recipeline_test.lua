-- ForeverFreeMarket trade/RecipeLine.lua and ui/RecipeLine.lua: "To Craft", "Profit" and the cart in Blizzard's profession
-- window (FRV-499, FRV-939), the whole AddOn loaded on the richer frames of tests/lib/ui_stubs.lua with a faked window.
-- Rules:
--   * the numbers are those of the recipe's row on the Craft tab, found by the recipe's spell, a variant's too, or on the
--     Learn tab for one not learned yet; another character's row is none; a part without a price reads "no price yet", as
--     does a recipe without a row; a loss is red with a minus
--   * the materials to buy: for the crafts asked for, less what you hold (used once), each once, no vendor material; one
--     the row crafts itself by its own materials, for the crafts still missing; an unpriced reagent too; of a vendor
--     material the AH has a few units of under the vendor's price only those (FRV-887)
--   * a recipe without reagents, a linked, guild or NPC window, the setting off, the marketplace off: neither lines nor cart;
--     before the session's first numbers one line that says how to get them
--   * the lines stand where Auctionator writes its two, which are hidden while ours show and back when ours are off; without
--     it (or with its lines off) at the same place, under the reagents or the slots below them
--   * the cart is under the favorite star, past the end of a Requires line that reaches there. At the AH it fills the Buying
--     tab's Selection list with what one craft needs; away from it, or with nothing to buy, a chat line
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

-- A frame or text with edges: its bottom at low, its top, its left, a text's width
local function Box(env, parent, low, height, left, wide)
    local f = env.CreateFrame("Frame", nil, parent)
    f.low, f.top, f.from, f.wide = low, low + height, left or 0, wide
    f.GetBottom = function() return f.low end
    f.GetTop = function() return f.top end
    f.GetLeft = function() return f.from end
    f.GetWrappedWidth = function() return f.wide end
    return f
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
    local form = page.SchematicForm
    form.OutputText, form.FavoriteButton = Box(env, form, 293, 14, 0, 80), Box(env, form, 292, 18, 229)
    form.RequiredTools = Box(env, form, 277, 12, 0, 120)
    form.Reagents = Box(env, form, 100, 90)
    env.GetMoneyString = function(copper) return "<" .. copper .. ">" end
    page.ValidateControls = function() end
    env.hooksecurefunc = function(object, name, fn)
        local before = object[name]
        object[name] = function(...) before(...) fn(...) end
    end
    env.ProfessionsFrame = { CraftingPage = page }
    env.FireEvent("ADDON_LOADED", "Blizzard_Professions")
    w.page, w.line, w.cart = page, env.ForeverMarketRecipeLine, env.ForeverMarketRecipeCart
    function w.Select(id) w.id = id page:ValidateControls() end
    function w.Text()
        if not w.line:IsShown() then return nil end
        return (w.line.text:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\n", " / "))
    end
    function w.Shop()
        local from = #env.printed
        UI.Fire(w.cart, "OnClick")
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

H.test("recipe line: the numbers of the recipe's row on the Craft tab, else on the Learn tab", function()
    local FM = Load()
    local mine, other = Row(), Row()
    other.craft = { spell = SPELL, other = true, char = "Alt" }
    FM.trade = { crafts = { other, { key = BELT, variants = { { key = BELT, craft = { spell = 1 } }, mine } } } }
    H.same({ FM.RecipeRow(SPELL) }, { mine, "latest" }, "your character's variant, not the other character's row")
    H.eq(FM.RecipeRow(99), nil, "a recipe without a row")
    H.eq(FM.RecipeRow(nil), nil, "no recipe selected")
    H.same({ FM.RecipeNumbers(mine) }, { 11200, 4000 }, "to craft, profit")
    local learn = Row()
    learn.craft.spell, learn.learned = 8000, false
    FM.trade.learn = { learn }
    H.same({ FM.RecipeRow(8000) }, { learn, "learn" }, "one not learned yet")
    FM.trade = nil
    H.eq(FM.RecipeRow(SPELL), nil, "no numbers yet")
end)

H.test("recipe line: it follows the selection, the window's owner, the settings and the numbers", function()
    local FM, env = Load()
    FM.trade = nil
    local w = Window(FM, env)
    H.eq(w.Text(), "Open the marketplace once / for cost and profit.", "no numbers yet")
    H.eq(w.cart:IsShown(), false, "nothing to shop yet")
    FM.trade = { crafts = { Row() } }
    FM.RecipeLineUpdate()
    H.eq(w.line.text:GetText(), "To Craft: |cFFFFFFFF<11200>|r\nProfit: |cFFFFFFFF<4000>|r", "the row's numbers, as Auctionator writes them")
    H.eq(w.cart:IsShown(), true, "and the cart")
    w.Select(99)
    H.eq(w.Text(), "To Craft: no price yet / Profit: no price yet", "a recipe Forever Free Market does not know")
    H.eq(w.cart:IsShown(), false, "nothing to shop for it")
    w.Select(SPELL)
    H.eq(w.Text(), "To Craft: <11200> / Profit: <4000>", "and back")
    w.page.SchematicForm.Reagents:Hide()
    w.Select(SPELL)
    H.eq(w.Text(), nil, "a recipe without reagents")
    w.page.SchematicForm.Reagents:Show()
    for _, kind in ipairs({ "linked", "guild", "npc" }) do
        w[kind] = true
        w.Select(SPELL)
        H.same({ w.Text(), w.cart:IsShown() }, { nil, false }, "a window that is not yours: " .. kind)
        w[kind] = false
    end
    FM.GetSettings().recipeLine = false
    FM.RecipeLineUpdate()
    H.same({ w.Text(), w.cart:IsShown() }, { nil, false }, "the setting off")
    FM.GetSettings().recipeLine = true
    FM.RecipeLineUpdate()
    FM.SetPartEnabled("market", false)
    H.same({ w.Text(), w.cart:IsShown() }, { nil, false }, "the marketplace off: gone at once")
    FM.SetPartEnabled("market", true)
    H.eq(w.Text() ~= nil and w.cart:IsShown(), true, "on again: back at once")
    local bare = Row()
    bare.profit = -1234.4 -- (a cost is an average: whole copper)
    FM.trade = { crafts = { bare } }
    FM.RecipeLineUpdate()
    H.eq(w.line.text:GetText():match("\n(.*)"), "Profit: |cFFFF2020-<1234>|r", "a loss: red, with a minus")
    bare.cost, bare.profit = nil, nil
    FM.RecipeLineUpdate()
    H.eq(w.Text(), "To Craft: no price yet / Profit: no price yet", "a part without a price")
    w.page.SchematicForm.FavoriteButton:Hide()
    w.Select(SPELL)
    H.eq(w.cart:IsShown(), false, "no star (not learned): no cart")
end)

H.test("recipe line: Auctionator's two lines are never shown with ours, its frame and Search stay", function()
    local FM, env = Load()
    FM.trade = { crafts = { Row() } }
    local w = Window(FM, env)
    local form = w.page.SchematicForm
    local function On() local _, on = w.line:GetPoint(1) return on end
    H.eq(On(), form.Reagents, "without it: under the reagents")
    form.extraSlotFrames = { Box(env, form, 90, 20) } -- (lower than the reagents, which end at 100)
    w.Select(SPELL)
    H.eq(On(), form.extraSlotFrames[1], "under the lowest slot")
    -- its frame, made when the window opens: shown on each recipe by its own hook, the text set anew
    local other = env.CreateFrame("Frame", nil, form)
    other.Total = other:CreateFontString()
    other.SearchButton = env.CreateFrame("Button", nil, other)
    env.AuctionatorCraftingInfoProfessionsFrame = other
    local function Both(what)
        H.same({ other.Total:IsShown(), w.Text() ~= nil, other:IsShown(), other.SearchButton:IsShown() }, { false, true, true, true }, what)
    end
    for _, id in ipairs({ SPELL, 99, SPELL }) do
        other.Total:SetText("To Craft: 1g")
        w.Select(id)
        Both("recipe " .. id)
        H.eq(On(), other, "at its place")
    end
    FM.trade = nil
    w.Select(SPELL)
    Both("no numbers yet: the hint alone")
    UI.Fire(w.page, "OnShow")
    Both("the window opened again")
    other:Hide() -- its lines switched off in its settings
    w.Select(SPELL)
    H.eq(On(), form.extraSlotFrames[1], "its frame hidden: at our own place")
    other:Show()
    FM.GetSettings().recipeLine = false
    FM.RecipeLineUpdate()
    H.same({ other.Total:IsShown(), w.Text() }, { true, nil }, "ours off: its lines are back")
    other.Total:Hide()
    w.Select(SPELL)
    H.eq(other.Total:IsShown(), false, "what we did not hide we do not show")
end)

H.test("recipe line: the cart lists what one craft is missing on Buying", function()
    local FM, env = Load()
    FM.trade = { crafts = { Row() } }
    local w = Window(FM, env)
    local held = { [SCALE] = 1 }
    FM.Owned = function(key) return held[key] or 0, 0, 0, 0 end
    FM.InMail = function(key) return key == SCALE and 1 or 0, 0, 0 end
    local shown, searched
    FM.BuyShowSelection = function(title, entries) shown = { title, entries } return true end
    FM.SearchAtAH = function(entries) searched = entries return #entries end
    FM.R().names[BELT] = "Deviate Scale Belt"
    H.eq(w.Shop():find("Open the Auction House", 1, true) ~= nil, true, "away from the AH")
    H.eq(shown, nil, "nothing opened")
    FM.ahOpen = true
    H.eq(w.Shop(), nil, "no chat line")
    H.same(shown, { "Deviate Scale Belt", { { key = "783", need = 2 }, { key = SCALE, need = 2 } } },
        "1 craft: 4 scales less 1 in the bags and 1 in the mail")
    shown, held["783"], held[SCALE] = nil, 50, 3
    H.eq(w.Shop():find("Nothing to buy on the AH for 1 craft of Deviate Scale Belt", 1, true) ~= nil, true, "nothing missing")
    H.eq(shown, nil, "nothing opened then")
    held["783"] = 0
    FM.BuyTabOn = function() return false end
    w.Shop()
    H.same({ shown, searched }, { nil, { { key = "783", need = 2 } } }, "without Buying: as a click on a row")
end)

H.test("recipe line: the cart stands under the star, past a Requires line that reaches there", function()
    local FM, env = Load()
    FM.trade = { crafts = { Row() } }
    local w = Window(FM, env)
    local form = w.page.SchematicForm
    local function X()
        w.Select(SPELL)
        local point, on, to, x = w.cart:GetPoint(1)
        H.same({ point, on == form.FavoriteButton, to }, { "TOPLEFT", true, "BOTTOMLEFT" }, "under the star")
        return x
    end
    -- the star at 229 to 249, its bottom at 292; the name to its left, the Requires line below the name
    H.eq(X(), 0, "a short Requires line")
    form.RequiredTools.wide = 246
    H.eq(X(), 246 + 3 - 229, "a long one: past its end")
    form.RequiredTools:Hide()
    H.eq(X(), 0, "a recipe that needs no tool")
    form.RequiredTools:Show()
    form.RequiredTools.top, form.RequiredTools.low = 270, 258
    H.eq(X(), 0, "one that starts under the cart")
end)

H.test("recipe line: Forever Craft Queue's rows are not touched", function()
    local FM, env = Load()
    FM.trade = { crafts = { Row() } }
    env.ForeverCraftQueueAddAllButton = env.CreateFrame("Button", nil, env.UIParent)
    env.ForeverCraftQueueOpenButton = env.CreateFrame("Button", nil, env.UIParent)
    local w = Window(FM, env)
    H.same({ w.line:GetParent() == w.page.SchematicForm, w.cart:GetParent() == w.page.SchematicForm }, { true, true }, "ours are on the recipe's form")
    local _, on = w.line:GetPoint(1)
    H.eq(on, w.page.SchematicForm.Reagents, "under the reagents with it too")
end)

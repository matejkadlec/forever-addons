-- ForeverFreeMarket trade/RecipeLine.lua and ui/RecipeLine.lua: "To Craft" and "Profit" in Blizzard's profession window
-- (FRV-499, FRV-939; no cart beside them any more, FRV-1205), the whole AddOn loaded on the richer frames of tests/lib/ui_stubs.lua with a faked window.
-- Rules:
--   * the numbers are those of the recipe's row on the Craft tab, found by the recipe's spell, a variant's too, or on the
--     Learn tab for one not learned yet; another character's row is none; a part without a price reads "no price yet", as
--     does a recipe without a row; a loss is red with a minus
--   * a recipe without reagents, a linked, guild or NPC window, the setting off, the marketplace off: no lines;
--     before the session's first numbers one line that says how to get them
--   * the lines stand where Auctionator writes its two, which are hidden while ours show and back when ours are off; without
--     it (or with its lines off) at the same place, under the reagents or the slots below them
-- How it looks in the real window and in a fight is the in-game test's job.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("ah_window")

local ADDON = "addons/ForeverFreeMarket"
local BELT = "6468"
local SPELL = 7954

-- A belt's row on the Craft tab
local function Row()
    return { key = BELT, cost = 11200, sell = 16000, profit = 4000, craft = { spell = SPELL, reagents = {} }, parts = {} }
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

-- A frame with its bottom edge at low
local function Box(env, parent, low)
    local f = env.CreateFrame("Frame", nil, parent)
    f.GetBottom = function() return low end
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
    form.Reagents = Box(env, form, 100)
    env.GetMoneyString = function(copper) return "<" .. copper .. ">" end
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
        return (w.line.text:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\n", " / "))
    end
    return w
end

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
    FM.trade = { crafts = { Row() } }
    FM.RecipeLineUpdate()
    H.eq(w.line.text:GetText(), "To Craft: |cFFFFFFFF<11200>|r\nProfit: |cFFFFFFFF<4000>|r", "the row's numbers, as Auctionator writes them")
    H.eq(env.ForeverMarketRecipeCart, nil, "and no cart")
    w.Select(99)
    H.eq(w.Text(), "To Craft: no price yet / Profit: no price yet", "a recipe Forever Free Market does not know")
    w.Select(SPELL)
    H.eq(w.Text(), "To Craft: <11200> / Profit: <4000>", "and back")
    w.page.SchematicForm.Reagents:Hide()
    w.Select(SPELL)
    H.eq(w.Text(), nil, "a recipe without reagents")
    w.page.SchematicForm.Reagents:Show()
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
    bare.profit = -1234.4 -- (a cost is an average: whole copper)
    FM.trade = { crafts = { bare } }
    FM.RecipeLineUpdate()
    H.eq(w.line.text:GetText():match("\n(.*)"), "Profit: |cFFFF2020-<1234>|r", "a loss: red, with a minus")
    bare.cost, bare.profit = nil, nil
    FM.RecipeLineUpdate()
    H.eq(w.Text(), "To Craft: no price yet / Profit: no price yet", "a part without a price")
end)

H.test("recipe line: Auctionator's two lines are never shown with ours, its frame and Search stay", function()
    local FM, env = Load()
    FM.trade = { crafts = { Row() } }
    local w = Window(FM, env)
    local form = w.page.SchematicForm
    local function On() local _, on = w.line:GetPoint(1) return on end
    H.eq(On(), form.Reagents, "without it: under the reagents")
    form.extraSlotFrames = { Box(env, form, 90) } -- (lower than the reagents, which end at 100)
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

H.test("recipe line: Forever Craft Queue's rows are not touched", function()
    local FM, env = Load()
    FM.trade = { crafts = { Row() } }
    env.ForeverCraftQueueAddAllButton = env.CreateFrame("Button", nil, env.UIParent)
    env.ForeverCraftQueueOpenButton = env.CreateFrame("Button", nil, env.UIParent)
    local w = Window(FM, env)
    H.eq(w.line:GetParent(), w.page.SchematicForm, "ours is on the recipe's form")
    local _, on = w.line:GetPoint(1)
    H.eq(on, w.page.SchematicForm.Reagents, "under the reagents with it too")
end)

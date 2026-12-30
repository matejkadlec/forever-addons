-- ForeverFreeMarket trade/RecipeLine.lua and ui/RecipeLine.lua: "To Craft" and "Profit" in Blizzard's profession window
-- (FRV-499, FRV-939; no cart beside them any more, FRV-1205), the whole AddOn loaded on the richer frames of tests/lib/ui_stubs.lua with a faked window.
-- Rules:
--   * the numbers are those of the recipe's row on the Craft tab, found by the recipe's spell, a variant's too, or on the
--     Learn tab for one not learned yet; another character's row is none; a loss is red with a minus
--   * a recipe without a row (FRV-1258: just learned, an enchant, the marketplace never opened) has the numbers its row would
--     have, worked out without a pass and kept until the prices change; materials without a price are named
--   * Profit only for what the AH takes: none for an enchant or a soulbound item, "never seen on the AH" without a price
--   * a recipe without reagents, a linked, guild or NPC window, the setting off, the marketplace off: no lines;
--     without any prices one line that says how to get them
--   * the lines stand where Auctionator writes its two, which are hidden while ours show and back when ours are off; without
--     it (or with its lines off) at the same place, under the reagents or the slots below them
-- How it looks in the real window and in a fight is the in-game test's job.

local H = require("harness")
local UI = require("ui_stubs")
local AH = require("ah_window")

local ADDON = "addons/ForeverFreeMarket"
local BELT = "6468"
local SPELL = 7954

local DUST, ESSENCE, MOTE, ROD, OIL, SALT = "10940", "10938", "279001", "6218", "20744", "4289"
local MOTE_SPELL, BRACER_SPELL, ROD_SPELL, OIL_SPELL = 1290001, 7418, 7421, 25124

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

-- Prices and recipes without a pass: the latest scan's listings, the window's data of the recipes, one of them (the belt) in
-- the sources too. w.fp { [key] = { { unit, qty } } }; Scan(): a new scan with them
local function Prices(FM, env)
    local w = { fp = { [DUST] = { { 100, 50 } }, [ESSENCE] = { { 700, 40 } }, [MOTE] = { { 60, 30 } } }, bind = { [ROD] = 1 }, asked = 0, known = {} }
    local NAMES = { [DUST] = "Strange Dust", [ESSENCE] = "Lesser Magic Essence", [MOTE] = "Mote of Magic", [ROD] = "Runed Copper Rod" }
    for key, name in pairs(NAMES) do FM.R().names[key] = name end
    local function Slot(key, n) return { reagentType = 1, quantityRequired = n, reagents = { { itemID = tonumber(key) } } } end
    w.recipes = {
        [MOTE_SPELL] = { outputItemID = tonumber(MOTE), quantityMin = 3, reagentSlotSchematics = { Slot(DUST, 1) } },
        [BRACER_SPELL] = { quantityMin = 1, reagentSlotSchematics = { Slot(ESSENCE, 1) } },
        [ROD_SPELL] = { outputItemID = tonumber(ROD), quantityMin = 1, reagentSlotSchematics = { Slot(DUST, 1), Slot(ESSENCE, 1) } },
        [OIL_SPELL] = { outputItemID = tonumber(OIL), quantityMin = 1, reagentSlotSchematics = { Slot(DUST, 2) } },
    }
    env.C_TradeSkillUI = env.C_TradeSkillUI or {}
    env.C_TradeSkillUI.GetRecipeSchematic = function(spell) w.asked = w.asked + 1 return w.recipes[spell] end
    env.C_Item = env.C_Item or {}
    env.C_Item.IsItemDataCachedByID = function(id) return w.known[tostring(id)] ~= false end
    env.C_Item.GetItemInfo = function(id)
        if w.known[tostring(id)] == false then return nil end
        return "Item " .. id, nil, 1, 1, 1, "", "", 20, "", 1, 0, 0, 0, w.bind[tostring(id)] or 0
    end
    env.GetItemInfo = env.C_Item.GetItemInfo
    FM.VendorUnit = function(key) if key == SALT then return 45, { where = "Edna" } end return nil end
    FM.sources = { me = "me", crafts = {}, later = {}, byKey = {}, byChar = { me = {} }, vendors = {}, profs = {} }
    FM.PlanFunds = function() return { budget = w.budget or 1000000 } end
    function w.Scan()
        local fp = {}
        for key, ladder in pairs(w.fp) do
            local parts = {}
            for i, level in ipairs(ladder) do parts[i] = "x:" .. FM.Enc(level[2]) .. ":" .. FM.Enc(level[1] * level[2]) .. ":0" end
            fp[key] = table.concat(parts, ",")
        end
        env.clock = env.clock + 60
        FM.R().last = { t = env.clock, fp = fp }
    end
    w.Scan()
    FM.trade = nil
    return w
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
    H.same(FM.RecipeNumbers(SPELL), { row = mine, tab = "latest", key = BELT, cost = 11200, profit = 4000, sale = "profit" }, "to craft, profit")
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
    H.eq(w.Text(), "Scan the AH once for prices", "no prices at all")
    Prices(FM, env)
    FM.trade = { crafts = { Row() } }
    FM.RecipeLineUpdate()
    H.eq(w.line.text:GetText(), "To Craft: |cFFFFFFFF<11200>|r\nProfit: |cFFFFFFFF<4000>|r", "the row's numbers, as Auctionator writes them")
    H.eq(env.ForeverMarketRecipeCart, nil, "and no cart")
    w.Select(99)
    H.eq(w.Text(), nil, "a recipe whose reagents the client has not told yet")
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
    bare.profit, bare.sell = nil, nil
    FM.RecipeLineUpdate()
    H.eq(w.Text(), "To Craft: <11200> / Profit: never seen on the AH", "nobody lists it and no sale is known")
end)

H.test("recipe line: a recipe without a row has its numbers at once, no pass started", function()
    local FM, env = Load()
    local p = Prices(FM, env)
    local passes = 0
    FM.RequestPass, FM.EnsureTrade = function() passes = passes + 1 end, function() passes = passes + 1 end
    local w = Window(FM, env)
    w.Select(MOTE_SPELL)
    -- 3 for one craft, sold a copper under the cheapest: 3 x 59 less 5%, less the dust
    H.eq(w.Text(), "To Craft: <100> / Profit: <68>", "one craft's cost and profit")
    w.Select(BRACER_SPELL)
    H.eq(w.Text(), "To Craft: <700>", "an enchant: no Profit line")
    w.Select(ROD_SPELL)
    H.eq(w.Text(), "To Craft: <800>", "a soulbound item: no Profit line")
    w.Select(OIL_SPELL)
    H.eq(w.Text(), "To Craft: <200> / Profit: never seen on the AH", "it can be sold, but no price is known")
    H.eq(passes, 0, "no pass")
    H.eq(FM.trade, nil, "and no rows")
    -- a soulbound product's row has no Profit line either
    local rod = Row()
    rod.key, rod.craft.spell, rod.sell, rod.profit = ROD, ROD_SPELL, nil, nil
    FM.trade = { crafts = { rod } }
    w.Select(ROD_SPELL)
    H.eq(w.Text(), "To Craft: <11200>", "with a row")
end)

H.test("recipe line: materials without a price are named", function()
    local FM, env = Load()
    local p = Prices(FM, env)
    p.fp[DUST] = nil
    p.Scan()
    local w = Window(FM, env)
    local mouse, tip = nil, {}
    w.line.EnableMouse = function(_, on) mouse = on end
    env.GameTooltip = setmetatable({ AddLine = function(_, text) tip[#tip + 1] = text end }, { __index = function() return function() end end })
    w.Select(BRACER_SPELL)
    H.eq(mouse, false, "nothing to say on hover")
    w.Select(MOTE_SPELL)
    H.eq(w.Text():match("^[^/]*"), "To Craft: no price for Strange Dust", "one: by its name")
    p.fp[ESSENCE] = nil
    p.Scan()
    w.Select(ROD_SPELL)
    H.eq(w.Text(), "To Craft: no price for 2 materials", "several: their number")
    H.eq(mouse, true, "their names on hover")
    UI.Fire(w.line, "OnEnter")
    H.same({ #tip, tip[1]:match("Strange Dust"), tip[2]:match("Lesser Magic Essence") }, { 2, "Strange Dust", "Lesser Magic Essence" }, "a line each")
    H.same(FM.RecipeNumbers(ROD_SPELL).missing, { DUST, ESSENCE }, "all of them, not only the first")
end)

H.test("recipe line: the numbers are those of the row a pass would make", function()
    local FM, env = Load()
    local p = Prices(FM, env)
    local TC = FM.TradeCalc
    -- a belt of leather this character makes from scraps cheaper than the AH sells it, a vendor's salt, and dust whose five
    -- crafts reach a dearer listing the budget does not pay for
    local LEATHER, SCRAPS = "2318", "2934"
    p.fp[LEATHER], p.fp[SCRAPS], p.fp[BELT], p.fp[DUST] = { { 500, 90 } }, { { 20, 900 } }, { { 9000, 5 } }, { { 100, 4 }, { 4000, 50 } }
    p.budget = 3000
    p.Scan()
    local leather = { key = LEATHER, spell = 2881, learned = true, makes = 1, reagents = { { key = SCRAPS, n = 3 } } }
    local belt = { key = BELT, spell = SPELL, learned = true, makes = 1,
        reagents = { { key = LEATHER, n = 6 }, { key = SALT, n = 1 }, { key = DUST, n = 2 } } }
    FM.sources = { me = "me", crafts = { belt, leather }, later = {}, byKey = {}, byChar = { me = { [LEATHER] = leather, [BELT] = belt } }, vendors = {}, profs = {} }
    local now = FM.Now()
    TC.passCrafts = FM.sources.byChar.me
    local row = TC.CraftRow(belt, FM.FpView(FM.R().last), p.budget)
    TC.judgeNow = now
    TC.JudgeSell(row)
    TC.passCrafts, TC.judgeNow = {}, 0 -- (as before the session's first pass)
    H.eq(row.parts[1].src .. " " .. row.parts[2].src, "craft vendor", "the leather crafted, the salt from the vendor")
    local n = FM.RecipeNumbers(SPELL)
    H.same({ n.cost, n.profit }, { row.cost, row.profit }, "cost and profit")
    -- a recipe of another character's variant list is yours when it is this character's
    FM.sources = { me = "me", crafts = {}, later = {}, byKey = {}, byChar = { me = FM.sources.byChar.me }, vendors = {}, profs = {}, variants = { [BELT] = {
        { key = BELT, spell = SPELL, other = true, char = "alt", learned = true, makes = 1, reagents = { { key = SALT, n = 1 } } }, belt } } }
    n = FM.RecipeNumbers(SPELL)
    H.same({ n.cost, n.profit }, { row.cost, row.profit }, "found among the variants")
end)

H.test("recipe line: worked out once, until the prices change, and again when the client tells an item", function()
    local FM, env = Load()
    local p = Prices(FM, env)
    local w = Window(FM, env)
    w.Select(MOTE_SPELL)
    local asked = p.asked
    for _ = 1, 5 do w.Select(MOTE_SPELL) end
    H.eq(p.asked, asked, "kept")
    p.fp[DUST] = { { 40, 50 } }
    p.Scan()
    w.Select(MOTE_SPELL)
    H.eq(w.Text(), "To Craft: <40> / Profit: <128>", "a new scan: new numbers")
    -- the client does not know yet whether the oil can be sold: no word on Profit until it does
    p.known[OIL] = false
    w.Select(OIL_SPELL)
    H.eq(w.Text(), "To Craft: <80>", "not known yet")
    p.known[OIL] = nil
    env.FireEvent("GET_ITEM_INFO_RECEIVED", tonumber(OIL), true)
    H.eq(w.Text(), "To Craft: <80>", "(in the next frame, once for all items)")
    env.FlushTimers()
    H.eq(w.Text(), "To Craft: <80> / Profit: never seen on the AH", "without a click")
    -- the window opened right after login: the reagents come later
    local mote = p.recipes[MOTE_SPELL]
    p.recipes[MOTE_SPELL] = nil
    p.Scan()
    w.Select(MOTE_SPELL)
    H.eq(w.Text(), nil, "no reagents yet")
    p.recipes[MOTE_SPELL] = mote
    env.FireEvent("TRADE_SKILL_LIST_UPDATE")
    env.FlushTimers()
    H.eq(w.Text(), "To Craft: <40> / Profit: <128>", "without a click")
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
    Prices(FM, env)
    FM.trade = { crafts = { Row() } }
    for _, id in ipairs({ SPELL, BRACER_SPELL, SPELL }) do -- (an enchant has one line)
        other.Total:SetText("To Craft: 1g")
        w.Select(id)
        H.same({ other.Total:IsShown(), w.Text() ~= nil, other.SearchButton:IsShown() }, { false, true, true }, "recipe " .. id)
        H.eq(On(), other, "at its place")
    end
    FM.trade, FM.R().last = nil, nil
    w.Select(SPELL)
    Both("no prices yet: the hint alone")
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

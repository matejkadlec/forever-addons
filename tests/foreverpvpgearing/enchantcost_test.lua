local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's enchant advice (FRV-685): what an enchant's materials cost with and without prices, which of the
-- player's characters can make it, a worn piece's status, the option "Only enchants my characters can make", the recipes
-- read from a profession window, and on a faked client the Enchants tab, the plan's section and Shift+click.

local Load, Has = P.Load, P.Has
local SPEED, GREATER_AGILITY = 1328948, 20023
local THICK_KIT, THICK_KIT_USE = 10487, 10344
-- Speed's materials, named by this test
local SHARD, DUST, DREAM, GEM = 11178, 11176, 11175, 12361
local NAMES = { [SHARD] = "Large Radiant Shard", [DUST] = "Dream Dust", [DREAM] = "Greater Nether Essence",
    [GEM] = "Blue Sapphire" }
local FEET, FEET_EPIC, HEAD, BOW = 272713, 272770, 500, 501
local HUNTER = { class = "HUNTER", profile = "ranged" }
local ME, OTHER = "6842-Elfiehu Ntress", "6842-Dusty Glim"

local function Name(item) return NAMES[item] or "item " .. item end
local function PriceOf(prices) return function(item) return prices[item] end end
local function Link(item, enchant) return "|cff0070dd|Hitem:" .. item .. ":" .. enchant .. ":0:0|h[Item]|h|r" end

H.test("the cost: every material's price times its count", function()
    local ns = Load()
    local cost = ns.EnchantCost(SPEED, PriceOf({ [SHARD] = 30000, [DUST] = 1250, [DREAM] = 20050, [GEM] = 5000 }))
    H.eq(cost.copper, 2 * 30000 + 8 * 1250 + 2 * 20050 + 5000)
    H.eq(#cost.missing, 0)
    H.eq(ns.CostText(cost, Name), "11g 51s", "no copper from a gold on")
    H.eq(ns.CostText({ copper = 9950, missing = {} }), "99s 50c")
    H.eq(ns.MaterialsText(SPEED, Name),
        "2x Large Radiant Shard, 8x Dream Dust, 2x Greater Nether Essence, 1x Blue Sapphire")
end)

H.test("a material without a price: at least, and which one; none at all: price unknown", function()
    local ns = Load()
    local cost = ns.EnchantCost(SPEED, PriceOf({ [SHARD] = 30000, [DUST] = 1250 }))
    H.eq(ns.CostText(cost, Name), "at least 7g (no price for Greater Nether Essence, Blue Sapphire)")
    H.eq(ns.CostText(cost), "at least 7g", "the row's short form")
    H.eq(ns.CostText(ns.EnchantCost(SPEED, PriceOf({})), Name), "price unknown")
end)

H.test("an enchant from a quest or a drop has no materials to pay", function()
    local ns = Load()
    for spell, enchant in pairs(ns.ENCHANTS) do
        H.eq(ns.EnchantCost(spell, PriceOf({})) == nil, enchant.profession == nil, enchant.name)
        H.eq(ns.EnchantRecipe(spell) == nil, enchant.profession == nil, enchant.name)
        H.eq(ns.MakersText(spell, {}):find("nil", 1, true), nil, enchant.name)
    end
end)

H.test("Auctionator's prices: the vendor's first, else the auction's; none without it", function()
    local ns, env = Load()
    H.eq(ns.HasPrices(), false)
    H.eq(ns.MaterialPrice(DUST), nil)
    local vendor, auction = { [GEM] = 400 }, { [GEM] = 90000, [DUST] = 1250, [SHARD] = P.SECRET }
    env.Auctionator = { API = { v1 = {
        GetVendorPriceByItemID = function(_, item) return vendor[item] end,
        GetAuctionPriceByItemID = function(caller, item)
            if item == DREAM then error("not ready") end
            return caller == "ForeverPvPGearing" and auction[item] or nil
        end
    } } }
    H.eq(ns.HasPrices(), true)
    H.eq(ns.MaterialPrice(GEM), 400, "sold by a vendor")
    H.eq(ns.MaterialPrice(DUST), 1250)
    H.eq(ns.MaterialPrice(SHARD), nil, "hidden")
    H.eq(ns.MaterialPrice(DREAM), nil, "an error is no price")
end)

H.test("who can make it, from the saved recipes of the characters", function()
    local ns = Load()
    local me = { faction = "Alliance", recipes = { [THICK_KIT] = true } }
    local characters = {
        [ME] = me,
        [OTHER] = { faction = "Alliance", recipes = { [SPEED] = true, [THICK_KIT] = true } },
        ["6842-Grom Axe"] = { faction = "Horde", recipes = { [SPEED] = true } },
        ["77-Faraway Kin"] = { faction = "Alliance", recipes = { [SPEED] = true } },
        ["6842-New One"] = {}
    }
    H.same(ns.EnchantMakers(SPEED, characters, me), { "Dusty" }, "not the other faction, not another realm")
    H.same(ns.EnchantMakers(THICK_KIT_USE, characters, me), { "You", "Dusty" }, "a kit by the recipe that makes it")
    H.same(ns.EnchantMakers(GREATER_AGILITY, characters, me), {})
    H.eq(ns.MakersText(SPEED, { "Dusty" }), "Dusty can make it (Enchanting 280, from a formula)")
    H.eq(ns.MakersText(SPEED, {}), "needs Enchanting 280, from a formula")
    H.eq(ns.MakersText(THICK_KIT_USE, {}), "needs Leatherworking about 195, from a trainer")
end)

H.test("a worn piece's status", function()
    local ns = Load()
    local function Status(enchant, slot, allowed)
        local status, best = ns.EnchantStatus(Link(1, enchant), slot or "feet", HUNTER, nil, allowed)
        return status, best and best.spell
    end
    H.same({ Status(0) }, { "none", SPEED })
    H.same({ Status(904) }, { "better", SPEED })
    H.same({ Status(8737) }, { "done", SPEED })
    H.same({ Status(999999) }, { "unknown", SPEED })
    -- only what the characters can make
    local function Only(spell) return function(other) return other == spell end end
    H.same({ Status(0, nil, Only(GREATER_AGILITY)) }, { "none", GREATER_AGILITY })
    H.same({ Status(1887, nil, Only(GREATER_AGILITY)) }, { "done", GREATER_AGILITY })
    H.same({ Status(0, nil, function() return false end) }, { "none" })
    H.same({ Status(904, nil, function() return false end) }, { "unknown" }, "none to compare with is not done")
end)

H.test("the seal's advice: a blue piece whose epic one is the aim or a step", function()
    local ns = Load()
    local epic = ns.ITEMS[FEET].epic
    H.eq(ns.SealInPlan({ aim = { items = { epic } }, steps = {} }, FEET), true)
    H.eq(ns.SealInPlan({ steps = { { items = { 1 } }, { items = { FEET, epic } } } }, FEET), true)
    H.eq(ns.SealInPlan({ aim = { items = { FEET } }, steps = {} }, FEET), false)
    H.eq(ns.SealInPlan({ steps = {} }, HEAD), false, "no PvP reward")
end)

--------------------------------------------------------------------------------
-- On the faked client
--------------------------------------------------------------------------------

-- 904: Agility +5 on the boots, nothing on the head, a wand in the ranged slot
local function Client(env)
    env.UnitFactionGroup = function() return "Alliance" end
    env.worn = { [1] = Link(HEAD, 0), [8] = Link(FEET, 904), [18] = Link(BOW, 0) }
    env.GetInventoryItemID = function(_, slot)
        return env.worn[slot] and tonumber(env.worn[slot]:match("item:(%d+)"))
    end
    env.GetInventoryItemLink = function(_, slot) return env.worn[slot] end
    env.subclass = 19
    env.C_Item = {
        GetItemInfo = function(id)
            id = type(id) == "number" and id or tonumber(id:match("item:(%d+)"))
            return NAMES[id] or "Item " .. id, "|Hitem:" .. id .. "::::|h[" .. id .. "]|h", 3
        end,
        GetItemInfoInstant = function(id)
            if id == BOW then return id, "", "", "INVTYPE_RANGEDRIGHT", 1, 2, env.subclass end
            return id, "", "", "", 1, 4, 3
        end,
        GetItemStats = function() return { ITEM_MOD_AGILITY_SHORT = 5 } end
    }
    env.IsModifiedClick = function() return env.held == true end
    env.ChatFrameUtil = { GetActiveWindow = function() return env.box end }
    env.prices = { [SHARD] = 30000, [DUST] = 1250, [DREAM] = 20000, [GEM] = 5000 }
    env.Auctionator = { API = { v1 = {
        GetVendorPriceByItemID = function() return nil end,
        GetAuctionPriceByItemID = function(_, item) return env.prices[item] end
    } } }
    local create = env.CreateFrame
    env.made = {}
    env.CreateFrame = function(...)
        local frame = create(...)
        env.made[#env.made + 1] = frame
        return frame
    end
end

local function Started(settings, data, before)
    local ns, env = Load(settings, data, function(new)
        Client(new)
        if before then before(new) end
    end)
    env.FireEvent("PLAYER_ENTERING_WORLD", true, false)
    env.Advance(10)
    env.printed = {}
    env.SlashCmdList.FPG("")
    return ns, env
end

-- The rows of the Enchants tab: "item | now | best | cost"
local function Rows(env)
    local rows = {}
    for _, frame in ipairs(env.made) do
        if frame.piece and frame.best and frame:IsShown() then
            rows[#rows + 1] = table.concat({ frame.name:GetText(), frame.now:GetText(), frame.best:GetText(),
                frame.cost:GetText() }, " | ")
        end
    end
    return rows
end

-- The blocks of the section on a tab (1 the plan's, 2 the Enchants tab's), each as its lines
local function Section(env, index)
    local found = {}
    for _, frame in ipairs(env.made) do
        if frame.blocks and frame.seal then found[#found + 1] = frame end
    end
    local section, texts = found[index], {}
    for _, block in ipairs(section.blocks) do
        if block:IsShown() then
            local parts = { block.name:GetText() }
            for _, material in ipairs(block.materials) do
                if material:IsShown() then parts[#parts + 1] = material.text:GetText() end
            end
            if block.cost:IsShown() then parts[#parts + 1] = block.cost:GetText() end
            parts[#parts + 1] = block.who:GetText()
            texts[#texts + 1] = table.concat(parts, " / ")
        end
    end
    return section, texts
end

local function OpenTab(env, index)
    env["ForeverPvPGearingFrameTab" .. index].scripts.OnClick()
end

H.test("the Enchants tab: what is worn with its enchant and the best one, the wand left out", function()
    local ns, env = Started(nil, { version = 1, prices = {}, characters = {
        [OTHER] = { faction = "Alliance", recipes = { [SPEED] = true } } } })
    OpenTab(env, 5)
    H.eq(env.ForeverPvPGearingFrame.selectedTab, 5)
    local rows = Rows(env)
    H.eq(#rows, 2, "the head and the boots")
    Has(rows[1], "Item 500 | no enchant | ")
    H.eq(rows[2], "Item 272713 | Agility +5 | Speed (Speed Increase) | 11g 50s")
    -- the first piece with something to do is open, a click opens another
    local _, texts = Section(env, 2)
    H.eq(texts[1]:find("Speed", 1, true), nil, "the head's")
    for _, frame in ipairs(env.made) do
        if frame.piece and frame.piece.place == 8 and frame.scripts.OnClick then frame.scripts.OnClick(frame) break end
    end
    _, texts = Section(env, 2)
    H.eq(#texts, 3)
    H.eq(texts[1], "1. Enchant Boots - Speed: Speed Increase / 2x Large Radiant Shard, / 8x Dream Dust, / "
        .. "2x Greater Nether Essence, / 1x Blue Sapphire / Materials: 11g 50s / "
        .. "Dusty can make it (Enchanting 280, from a formula)")
    -- the best one put on
    env.worn[8] = Link(FEET, 8737)
    env.FireEvent("UNIT_INVENTORY_CHANGED", "player")
    env.Advance(2)
    H.eq(Rows(env)[2], "Item 272713 | Speed Increase | done | ")
    -- a bow takes one, and without Auctionator nothing has a price
    env.subclass, env.Auctionator = 2, nil
    ns.RefreshWindow()
    H.eq(#Rows(env), 3)
    Has(Rows(env)[3], "| price unknown")
    local section = Section(env, 2)
    Has(section.note:GetText(), "Auctionator")
end)

H.test("a slot whose enchants are all of raids that are not open says so (FRV-1148)", function()
    local SIGNET_MIGHT = 24422
    local ns, env = Started(nil, nil, function(new) new.worn = { [3] = Link(HEAD, 0) } end)
    OpenTab(env, 5)
    H.same(Rows(env), { "Item " .. HEAD .. " | no enchant | nothing better can be had yet | " })
    local section, texts = Section(env, 2)
    H.eq(#texts, 0)
    Has(section.note:GetText(), "Nothing better can be had yet")
    -- its raid opens: a line less in the list
    ns.ENCHANTS_NOT_OPEN[SIGNET_MIGHT] = nil
    ns.RefreshWindow()
    Has(Rows(env)[1], "Zandalar Signet of Might (+30 Attack Power)")
    _, texts = Section(env, 2)
    Has(texts[1], "1. Zandalar Signet of Might")
end)

H.test("the selected reward's section on the plan's tab, and the switches", function()
    local ns, env = Started(nil, { version = 1, prices = {}, characters = {
        [OTHER] = { faction = "Alliance", recipes = { [GREATER_AGILITY] = true } } } })
    for _, frame in ipairs(env.made) do
        if frame.line and frame.line.id == FEET and frame:IsShown() then
            frame.scripts.OnClick(frame, "LeftButton")
            break
        end
    end
    local section, texts = Section(env, 1)
    H.eq(section:IsShown(), true)
    Has(texts[1], "1. Enchant Boots - Speed")
    H.eq(section.seal:IsShown(), ns.SealInPlan(ns.GetPlan(), FEET), "the seal's advice goes by the plan")
    env.SlashCmdList.FPG("enchants mine")
    Has(P.Plain(env), "Only enchants my characters can make: on")
    _, texts = Section(env, 1)
    H.eq(#texts, 1)
    Has(texts[1], "Enchant Boots - Greater Agility")
    -- nobody can enchant the boots: their weak enchant is not the best one
    ns.GetStore().characters[OTHER].recipes = nil
    OpenTab(env, 5)
    H.eq(Rows(env)[2], "Item 272713 | Agility +5 | none to recommend | ")
    env.printed = {}
    env.SlashCmdList.FPG("enchants feet")
    H.eq(P.Plain(env):find("Boots - Speed", 1, true), nil, "/fpg enchants too")
    -- without the advice neither the section nor the tab is there
    OpenTab(env, 5)
    env.SlashCmdList.FPG("enchants advice")
    H.eq(section:IsShown(), false)
    H.eq(env.ForeverPvPGearingFrameTab5:IsShown(), false)
    H.eq(env.ForeverPvPGearingFrame.selectedTab, 1)
end)

H.test("Shift+click puts the materials into the open chat box, a material has its tooltip", function()
    local _, env = Started()
    OpenTab(env, 5)
    for _, frame in ipairs(env.made) do
        if frame.piece and frame.piece.place == 8 then frame.scripts.OnClick(frame) break end
    end
    local block = Section(env, 2).blocks[1]
    env.box = { Insert = function(_, text) env.typed = text end }
    block.scripts.OnClick(block)
    H.eq(env.typed, nil, "a plain click")
    env.held = true
    block.scripts.OnClick(block)
    H.eq(env.typed, "Enchant Boots - Speed: 2x Large Radiant Shard, 8x Dream Dust, 2x Greater Nether Essence, "
        .. "1x Blue Sapphire")
    env.typed = nil
    for _, frame in ipairs(env.made) do
        if frame.piece and frame.piece.place == 8 then frame.scripts.OnClick(frame) break end
    end
    Has(env.typed, "Enchant Boots - Speed: 2x")
    env.box = nil
    block.scripts.OnClick(block)
    Has(P.Plain(env), "Open a chat box first")
    block.materials[2].scripts.OnEnter(block.materials[2])
    H.eq(env.tip[1], "item " .. DUST)
end)

H.test("FRV-1253: Shift+click on a row before the client told the materials' names, and after it", function()
    local _, env = Started(nil, nil, function(env)
        local real = env.C_Item.GetItemInfo
        env.C_Item.GetItemInfo = function(id)
            if NAMES[id] and id ~= HEAD and id ~= FEET and not env.there then return nil end
            return real(id)
        end
    end)
    env.box, env.held = { Insert = function(_, text) env.typed = text end }, true
    OpenTab(env, 5)
    local boots
    for _, frame in ipairs(env.made) do
        if frame.piece and frame.piece.place == 8 then boots = frame end
    end
    boots.scripts.OnClick(boots)
    Has(env.typed, "Enchant Boots - Speed: 2x item " .. SHARD .. ", 8x item " .. DUST)
    -- they were asked for as the rows were drawn
    env.there = true
    for _, id in ipairs({ SHARD, DUST }) do env.FireEvent("GET_ITEM_INFO_RECEIVED", id, true) end
    env.there = false
    boots.scripts.OnClick(boots)
    Has(env.typed, "Enchant Boots - Speed: 2x Large Radiant Shard, 8x Dream Dust")
end)

H.test("a profession window saves the recipes this character knows, never those of others", function()
    local ns, env = Started()
    local known = { [SPEED] = true, [THICK_KIT] = true, [GREATER_AGILITY] = false, [42] = true }
    env.C_TradeSkillUI = {
        GetFilteredRecipeIDs = function() return { SPEED, GREATER_AGILITY, THICK_KIT, 42, P.SECRET } end,
        GetRecipeInfo = function(id) return { learned = known[id] } end,
        IsTradeSkillLinked = function() return env.linked end
    }
    env.linked = true
    env.FireEvent("TRADE_SKILL_SHOW")
    env.Advance(5)
    H.eq(ns.GetCharacter().recipes, nil, "a linked window is somebody else's")
    env.linked = false
    env.FireEvent("TRADE_SKILL_SHOW")
    env.Advance(5)
    H.same(ns.GetCharacter().recipes, { [SPEED] = true, [THICK_KIT] = true }, "learned, and of an enchant")
    H.same(ns.MakersOf(SPEED), { "You" })
    -- a search in the window hides recipes: nothing is forgotten
    env.C_TradeSkillUI.GetFilteredRecipeIDs = function() return {} end
    env.FireEvent("TRADE_SKILL_LIST_UPDATE")
    env.Advance(5)
    H.eq(ns.GetCharacter().recipes[SPEED], true)
    env.FireEvent("NEW_RECIPE_LEARNED", GREATER_AGILITY)
    env.FireEvent("NEW_RECIPE_LEARNED", P.SECRET)
    H.eq(ns.GetCharacter().recipes[GREATER_AGILITY], true, "learned with no window open")
end)

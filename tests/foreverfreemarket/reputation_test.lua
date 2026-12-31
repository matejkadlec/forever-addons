-- ForeverFreeMarket trade/sources/ and ui/table/Tooltips.lua: the reputation a recipe's pattern asks for (FRV-246).
-- Rules:
--   * the requirement is the pattern's own tooltip line "Requires <faction> - <standing>" (the client's
--     ITEM_REQ_REPUTATION), after its "Use: Teaches you how to ..." line (the lines before it are the made item's):
--     a vendor pattern's lines ForeverArtisan_Contacts saved, else the client's tooltip of the pattern item; nothing
--     while the client has not loaded the item, the line once it has
--   * the merchant's own "Requires Friendly with this faction." or "You must be Friendly with this faction." (FRV-1234)
--     names no faction: the pattern's tooltip names it
--   * only a recipe still to learn has the line; a recipe without a requirement has none
--   * your standing comes from your faction list and is read again after UPDATE_FACTION: "(you have Honored)", "(you
--     have no standing yet)" for a faction not in it; the line is red while you are below the standing asked
-- Whether the client's tooltips and faction list answer like this is the in-game test's.

local H = require("harness")

-- trade/SkillUp.lua estimates the Azure pattern's skill while its item is not loaded (FM.EstimateLearnSkill, FRV-359)
local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Ledger.lua", "trade/sources/", "trade/Places.lua",
    "trade/SkillUpData.lua", "trade/SkillUp.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", H.MARKET_TABLE }

local WARBEAR = "15091"   -- Warbear Harness: its vendor pattern's lines name Timbermaw Hold - Exalted
local AZURE = "15092"     -- an Azure pattern on the AH: its tooltip names Kirin Tor - Friendly
local SMOOTHIE = "15093"  -- a vendor pattern whose lines say "Requires Friendly with this faction."
local RUGGED = "15564"    -- Rugged Armor Kit: no reputation
local LEARNED = "15094"   -- a learned recipe whose pattern needs a reputation

-- The pattern tooltips the client gives (false: not loaded yet)
local TOOLTIPS = {
    [9202] = { "Pattern: Azure Cover", "\nAzure Cover", "Use: Teaches you how to craft Azure Cover.",
        "Requires Leatherworking (250)", "Requires Kirin Tor - Friendly" },
    [9203] = { "Pattern: Spicy Smoothie", "\nSpicy Smoothie", "Use: Teaches you how to craft Spicy Smoothie.",
        "Requires Leatherworking (250)", "Requires Gadgetzan - Friendly" },
    [9205] = { "Pattern: Learned Thing", "Use: Teaches you how to craft Learned Thing.", "Requires Kirin Tor - Revered" },
}

local function Load(factions)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    local function Recipe(itemId, learned) return { itemId = tonumber(itemId), id = 900000 + tonumber(itemId),
        learned = learned or false, reagents = { { id = 4304, n = 2 } } } end
    env.ForeverArtisanLeatherworkingDB = { chars = { ["Tester-TestRealm-1"] = { skill = 260, skillMax = 275, recipes = {
        ["Warbear Harness"] = Recipe(WARBEAR), ["Azure Cover"] = Recipe(AZURE), ["Spicy Smoothie"] = Recipe(SMOOTHIE),
        ["Rugged Armor Kit"] = Recipe(RUGGED), ["Learned Thing"] = Recipe(LEARNED, true),
    } } } }
    -- where the Azure recipe turns gray: its skill is estimated from it while its pattern is not loaded
    env.ForeverArtisanLeatherworkingDB.chars["Tester-TestRealm-1"].recipes["Azure Cover"].grayAt = 275
    local warbear = { itemId = 9201, type = "Recipe", name = "Pattern: Warbear Harness", priceCopper = 9000,
        requires = { "Requires Level 50", "Requires Leatherworking (250)", "Requires Timbermaw Hold - Exalted" },
        -- a made item's own reputation line before the Use line is not the pattern's
        tooltip = { "Pattern: Warbear Harness", "\nWarbear Harness", "Requires Thorium Brotherhood - Honored",
            "Use: Teaches you how to craft Warbear Harness.", "Requires Leatherworking (250)", "Requires Timbermaw Hold - Exalted" } }
    local smoothie = { itemId = 9203, type = "Recipe", name = "Pattern: Spicy Smoothie", priceCopper = 4000,
        requires = { "Requires Leatherworking (250)", "Requires Friendly with this faction." },
        tooltip = { "Pattern: Spicy Smoothie", "Use: Teaches you how to craft Spicy Smoothie.", "Requires Leatherworking (250)",
            "Requires Friendly with this faction." } }
    local rugged = { itemId = 9204, type = "Recipe", name = "Pattern: Rugged Armor Kit", priceCopper = 500,
        requires = { "Requires Leatherworking (250)" },
        tooltip = { "Pattern: Rugged Armor Kit", "Use: Teaches you how to craft Rugged Armor Kit.", "Requires Leatherworking (250)" } }
    env.ForeverArtisanContactsDB = { entries = {
        v1 = { kind = "vendor", name = "Vendor Bob", zone = "Town", items = { warbear, smoothie, rugged } },
    } }
    FM.R().names["9202"] = "Pattern: Azure Cover"
    FM.R().names["9205"] = "Pattern: Learned Thing"
    env.loaded = { [9202] = true, [9203] = true, [9205] = true }
    env.C_Item = { GetItemInfo = function(id) return "item " .. id end, RequestLoadItemDataByID = function(id) env.asked = id end }
    env.C_TooltipInfo = { GetItemByID = function(id)
        local lines = {}
        if env.loaded[id] then
            for i, text in ipairs(TOOLTIPS[id] or {}) do lines[i] = { leftText = text } end
        end
        return { lines = lines }
    end }
    -- the faction list: { name, reaction } in order; a header { name, header = true, collapsed = bool }
    env.factions = factions or {}
    env.C_Reputation = {
        GetNumFactions = function() return #env.factions end,
        GetFactionDataByIndex = function(i)
            local f = env.factions[i]
            if not f then return nil end
            return { name = f[1], reaction = f[2] or 0, factionID = f.id or i, isHeader = f.header or false,
                isCollapsed = f.collapsed or false, isHeaderWithRep = false }
        end,
        GetFactionDataByID = function(id)
            for _, f in ipairs(env.allFactions or {}) do
                if f.id == id then return { name = f[1], reaction = f[2], factionID = id } end
            end
            return nil
        end,
    }
    return FM, env
end

local function Plain(text) return text and (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

H.test("reputation: a pattern's own line names the faction and the standing, the made item's line does not count", function()
    local FM = Load()
    local rep, unnamed = FM.RepOfLines({ "Pattern: X", "Requires Thorium Brotherhood - Honored",
        "Use: Teaches you how to craft X.", "Requires Leatherworking (250)", "Requires Timbermaw Hold - Exalted" })
    H.same(rep, { faction = "Timbermaw Hold", standing = 8 }, "Timbermaw Hold, Exalted (8)")
    H.eq(unnamed, nil, "named")
    rep, unnamed = FM.RepOfLines({ "Requires Leatherworking (200)", "Requires Friendly with this faction." })
    H.same({ rep, unnamed }, { nil, 5 }, "the merchant's own faction: Friendly (5), no name")
    for i, name in ipairs({ "Friendly", "Honored", "Revered" }) do
        H.same({ FM.RepOfLines({ "Requires Leatherworking (200)", "You must be " .. name .. " with this faction." }) }, { nil, 4 + i },
            "the same as a sentence: " .. name .. ", no name")
    end
    -- a vendor's own condition, a sentence (Gorhak's recipes, FRV-533)
    rep = FM.RepOfLines({ "Recipe: X", "Use: Teaches you how to craft X.", "Requires Alchemy (185)",
        "You must be Exalted with the Magram Clan Centaur." })
    H.same(rep, { faction = "Magram Clan Centaur", standing = 8, vendor = true }, "the faction without \"the\", Exalted (8)")
    H.eq(FM.RepOfLines({ "You must be level 40 with a mount." }), nil, "no standing: another line")
    H.same({ FM.RepOfLines({ "Use: Teaches you how to craft X.", "Requires Leatherworking (200)" }) }, {}, "none")
end)

H.test("reputation: the requirement of a vendor pattern, an AH pattern and a merchant's unnamed one", function()
    local FM = Load()
    local s = FM.BuildSources()
    H.same(FM.CraftRep(s.byKey[WARBEAR]), { faction = "Timbermaw Hold", standing = 8 }, "the vendor pattern's saved lines")
    H.same(FM.CraftRep(s.byKey[AZURE]), { faction = "Kirin Tor", standing = 5 }, "the AH pattern's tooltip")
    H.same(FM.CraftRep(s.byKey[SMOOTHIE]), { faction = "Gadgetzan", standing = 5 },
        "\"with this faction\": the pattern's own tooltip names it")
    H.eq(FM.CraftRep(s.byKey[RUGGED]), nil, "no reputation: none")
    H.eq(s.byKey[LEARNED] and FM.CraftRep(s.byKey[LEARNED]), nil, "a learned recipe: none")
end)

H.test("reputation: nothing while the pattern item is not loaded, the requirement once it is", function()
    local FM, env = Load()
    env.loaded[9202] = false
    local s = FM.BuildSources()
    local azure = s.byKey[AZURE]
    H.eq(FM.CraftRep(azure), nil, "not loaded: no line, nothing guessed")
    H.eq(env.asked, 9202, "the client is asked for it")
    env.loaded[9202] = true
    H.same(FM.CraftRep(azure), { faction = "Kirin Tor", standing = 5 }, "loaded: its line")
end)

H.test("reputation: the line says where you stand, red while you are below, and follows UPDATE_FACTION", function()
    local FM, env = Load({ { "Timbermaw Hold", 6 }, { "Kirin Tor", 5 } })
    local s = FM.BuildSources()
    local line, met = FM.RepLine(s.byKey[WARBEAR])
    H.same({ line, met }, { "Requires Timbermaw Hold - Exalted (you have Honored)", false }, "Honored of Exalted: unmet")
    line, met = FM.RepLine(s.byKey[AZURE])
    H.same({ line, met }, { "Requires Kirin Tor - Friendly (you have Friendly)", true }, "Friendly of Friendly: met")
    line, met = FM.RepLine(s.byKey[SMOOTHIE])
    H.same({ line, met }, { "Requires Gadgetzan - Friendly (you have no standing yet)", false }, "a faction you never met")
    H.eq(FM.RepLine(s.byKey[RUGGED]), nil, "no requirement: no line")
    -- a reputation gain: read again after the event, without a /reload
    env.factions[1][2] = 8
    H.eq((FM.RepLine(s.byKey[WARBEAR])), "Requires Timbermaw Hold - Exalted (you have Honored)", "before the event: as read")
    env.FireEvent("UPDATE_FACTION")
    line, met = FM.RepLine(s.byKey[WARBEAR])
    H.same({ line, met }, { "Requires Timbermaw Hold - Exalted (you have Exalted)", true }, "after it: Exalted, met")
end)

H.test("reputation: a faction under a collapsed header is asked by the ID seen before, else the line says so", function()
    local FM, env = Load({ { "Timbermaw Hold", 6, id = 576 } })
    local s = FM.BuildSources()
    H.eq((FM.RepLine(s.byKey[WARBEAR])), "Requires Timbermaw Hold - Exalted (you have Honored)", "seen in the list")
    -- its header collapsed: the list no longer has it, its ID still answers
    env.factions = { { "Classic", 0, header = true, collapsed = true } }
    env.allFactions = { { "Timbermaw Hold", 7, id = 576 } }
    env.FireEvent("UPDATE_FACTION")
    H.eq((FM.RepLine(s.byKey[WARBEAR])), "Requires Timbermaw Hold - Exalted (you have Revered)", "asked by its ID")
    -- never seen and hidden by a collapsed header: not "no standing"
    H.eq(Plain(FM.RepLine(s.byKey[AZURE])),
        "Requires Kirin Tor - Friendly (your standing is not known: expand every header of your Reputation window)",
        "a collapsed header may hide it")
end)

H.test("reputation: the vendor route keeps \", needs reputation\" only where no line names the faction", function()
    local FM = Load()
    local s = FM.BuildSources()
    local route = s.byKey[SMOOTHIE].learnAll[1]
    H.eq(route.rep, true, "the merchant's line marks the route")
    H.eq(route.repReq, nil, "without a faction")
    H.same(s.byKey[WARBEAR].learnAll[1].repReq, { faction = "Timbermaw Hold", standing = 8 }, "the named one is kept on its route")
end)

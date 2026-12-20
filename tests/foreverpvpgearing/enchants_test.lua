local H = require("harness")
local P = require("pvp_client")

-- ForeverPvPGearing's enchants (FRV-684): the shipped data, what each is worth by a profile's weights, the best of a
-- slot, the one an item's link carries, and /fpg enchants.

local Load, Has = P.Load, P.Has
local SPEED, SPEED_SPELL = 8737, 1328948
local HUNTER = { class = "HUNTER", profile = "ranged" }

local function Names(ns, slot, count, by, only)
    local names = {}
    for _, entry in ipairs(ns.RankEnchants(slot, by or HUNTER)) do
        local enchant = ns.ENCHANTS[entry.spell]
        if entry.value and #names < count and (not only or enchant.name:find(only, 1, true)) then
            names[#names + 1] = enchant.name
        end
    end
    return table.concat(names, ", ")
end

local function Link(enchant)
    return "|cff0070dd|Hitem:1:" .. enchant .. ":0:0|h[Item]|h|r"
end

H.test("the shipped enchants load, each with what the ranking reads", function()
    local ns = Load()
    local count = 0
    local places = {}
    for _, slot in ipairs(ns.ENCHANT_SLOTS) do places[slot] = true end
    for spell, enchant in pairs(ns.ENCHANTS) do
        count = count + 1
        H.eq(type(enchant.name) == "string" and type(enchant.enchant) == "number" and type(enchant.stats) == "table",
            true, "enchant " .. spell)
        H.eq(enchant.text:find("$", 1, true) == nil or enchant.unknown, true, "its text's amounts, " .. spell)
        H.eq(#enchant.slots > 0, true, "its slots, " .. spell)
        for _, slot in ipairs(enchant.slots) do H.eq(places[slot], true, slot) end
    end
    H.eq(count > 200, true, "the enchants")
    local speed = ns.ENCHANTS[SPEED_SPELL]
    H.eq(speed.name, "Enchant Boots - Speed")
    H.eq(speed.enchant, SPEED)
    H.same(speed.reagents, { { 11178, 2 }, { 11176, 8 }, { 11175, 2 }, { 12361, 1 } })
end)

H.test("every worth written by hand names an enchantment of the data and real profiles", function()
    local ns = Load()
    for enchant, worth in pairs(ns.ENCHANT_VALUES) do
        H.eq(ns.ENCHANT_SPELL[enchant] ~= nil, true, "enchantment " .. enchant)
        for profile in pairs(type(worth) == "table" and worth or {}) do
            H.eq(ns.WEIGHTS[profile] ~= nil, true, "profile " .. profile)
        end
    end
    for class in pairs(ns.CLASS_SCHOOLS) do H.eq(ns.CLASS_BITS[class] ~= nil, true, class) end
end)

H.test("a hunter's best enchants", function()
    local ns = Load()
    H.eq(Names(ns, "feet", 4), "Enchant Boots - Speed, Enchant Boots - Greater Agility, Wild Leather Armor Kit, "
        .. "Enchant Boots - Agility")
    H.eq(Names(ns, "feet", 3, nil, "Enchant"),
        "Enchant Boots - Speed, Enchant Boots - Greater Agility, Enchant Boots - Agility")
    H.eq(Names(ns, "hands", 3), "Enchant Gloves - Superior Agility, Enchant Gloves - Greater Agility, "
        .. "Enchant Gloves - Agility")
    H.eq(Names(ns, "wrist", 1), "Enchant Bracer - Superior Agility")
    H.eq(Names(ns, "chest", 2, nil, "Stats"), "Enchant Chest - Greater Stats, Enchant Chest - Stats")
end)

H.test("a slot without enchants gives an empty list, a weapon's hand the weapon's", function()
    local ns = Load()
    H.eq(#ns.RankEnchants("trinket", HUNTER), 0)
    H.eq(ns.BetterEnchant(Link(0), "trinket", HUNTER), nil)
    H.same(ns.RankEnchants("mainhand", HUNTER), ns.RankEnchants("onehand", HUNTER))
end)

H.test("those whose amount is not known are listed last, without a worth", function()
    local ns = Load()
    local seen = false
    for _, slot in ipairs(ns.ENCHANT_SLOTS) do
        local last
        for _, entry in ipairs(ns.RankEnchants(slot, HUNTER)) do
            H.eq(entry.value ~= nil and last == false, false, slot .. ": a worth after none")
            last = entry.value ~= nil
            seen = seen or not entry.value
        end
    end
    H.eq(seen, true)
end)

H.test("what an enchant is worth follows the class and the weights", function()
    local ns = Load()
    local function Stats(stats, slot, profile, class)
        ns.ENCHANTS[1] = { name = "Test", enchant = 1, slots = { slot }, text = "", stats = stats }
        return ns.EnchantStats(1, slot, profile, class)
    end
    H.same(Stats({ FROST_DAMAGE = 20 }, "hands", ns.CLASS_WEIGHTS.MAGE, "MAGE"), { SPELL_DAMAGE_DONE = 20 })
    H.same(Stats({ FROST_DAMAGE = 20 }, "hands", ns.CLASS_WEIGHTS.PRIEST, "PRIEST"), {})
    H.same(Stats({ HEALTH = 100 }, "chest", "ranged", "HUNTER"), { STAMINA = 10 })
    H.same(Stats({ WEAPON_DAMAGE = 5 }, "onehand", "ranged", "HUNTER"), { MELEE_DPS = 2 })
    H.same(Stats({ MELEE_HASTE_PERCENT = 1 }, "hands", "ranged", "HUNTER"), {})
    -- Pawn's points instead of the profile's, the worth written by hand on the same scale
    local by = { class = "HUNTER", profile = "ranged", factor = 10, worth = function() return 1 end }
    H.eq(ns.EnchantValue(SPEED_SPELL, "feet", by), 1 + 10 * ns.ENCHANT_VALUES[SPEED])
end)

H.test("the enchant an item's link carries, and whether there is a better one", function()
    local ns = Load()
    H.eq(ns.LinkEnchant(Link(904)), 904)
    H.eq(ns.LinkEnchant("|Hitem:1::::|h[Item]|h"), nil)
    H.eq(ns.LinkEnchant(Link(0)), nil)
    H.eq(ns.LinkEnchant(nil), nil)
    H.eq(ns.BetterEnchant(Link(904), "feet", HUNTER).spell, SPEED_SPELL, "over Agility +5")
    H.eq(ns.BetterEnchant(Link(0), "feet", HUNTER).spell, SPEED_SPELL, "over none")
    H.eq(ns.BetterEnchant(Link(SPEED), "feet", HUNTER), nil, "the best is on it")
    H.eq(ns.BetterEnchant(Link(999999), "feet", HUNTER), nil, "nobody knows that one")
end)

H.test("/fpg enchants lists the best three of a slot", function()
    local ns, env = Load(nil, nil, function(env) env.UnitFactionGroup = function() return "Alliance" end end)
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.Advance(4)
    local function Say(text)
        env.printed = {}
        env.SlashCmdList.FPG(text)
        return P.Plain(env)
    end
    local text = Say("enchants feet")
    Has(text, "Enchant Boots - Speed")
    Has(text, "Enchant Boots - Greater Agility")
    H.eq(text:find("Enchant Boots - Agility", 1, true), nil, "only three")
    Has(Say("enchants Boots"), "shoulder")
    Has(Say("enchants"), ns.ENCHANT_SLOTS[1])
end)

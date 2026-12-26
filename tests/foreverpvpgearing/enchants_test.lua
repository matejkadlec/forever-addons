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
    H.eq(Names(ns, "hands", 2), "Enchant Gloves - Greater Agility, Enchant Gloves - Agility")
    H.eq(Names(ns, "neck", 1), "Enchant Necklace - Agility")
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

--------------------------------------------------------------------------------
-- Content that is not open (FRV-1148)
--------------------------------------------------------------------------------

local FALCON, SCOURGE_MIGHT, SIGNET_MIGHT, ARCANUM_HEALTH = 24162, 29483, 24422, 15389

H.test("every enchant that waits for content is one of the data, with the content's name", function()
    local ns = Load()
    for spell, content in pairs(ns.ENCHANTS_NOT_OPEN) do
        H.eq(ns.ENCHANTS[spell] ~= nil, true, "enchant " .. spell)
        H.eq(type(content) == "string" and content ~= "", true, "its content, " .. spell)
    end
end)

H.test("what is not open is offered to no class in no slot", function()
    local ns = Load()
    for class, profile in pairs(ns.CLASS_WEIGHTS) do
        local by = { class = class, profile = profile }
        for _, slot in ipairs(ns.ENCHANT_SLOTS) do
            for _, entry in ipairs(ns.RankEnchants(slot, by)) do
                H.eq(ns.ENCHANTS_NOT_OPEN[entry.spell], nil, class .. ", " .. slot .. ": " .. entry.spell)
            end
        end
        for _, slot in ipairs({ "head", "legs", "neck" }) do
            H.eq(#ns.TopEnchants(slot, by) > 0, true, class .. " has one that can be had, " .. slot)
        end
    end
end)

H.test("a hunter's head, legs and shoulders; a line less in the list brings an enchant back", function()
    local ns = Load()
    H.eq(ns.RankEnchants("head", HUNTER)[1].spell, ARCANUM_HEALTH)
    H.eq(ns.RankEnchants("legs", HUNTER)[1].spell, ARCANUM_HEALTH)
    H.eq(#ns.TopEnchants("shoulder", HUNTER), 0)
    H.eq(ns.NothingOpen("shoulder", HUNTER), true)
    H.eq(ns.NothingOpen("head", HUNTER), false, "the Arcanum can be had")
    H.eq(ns.NothingOpen("trinket", HUNTER), false, "no enchant at all")
    H.eq(ns.NoEnchantText("shoulder", HUNTER, nil, true), ns.L.ENCHANTS_NOT_OPEN, "no other character could make one")
    H.eq(ns.NoEnchantText("trinket", HUNTER), ns.L.ENCHANTS_NONE)
    H.eq(ns.NoEnchantText("shoulder", nil, nil, true), ns.L.ENCHANTS_NONE_MINE, "the class is not told")
    ns.ENCHANTS_NOT_OPEN[FALCON], ns.ENCHANTS_NOT_OPEN[SIGNET_MIGHT] = nil, nil
    H.eq(ns.RankEnchants("head", HUNTER)[1].spell, FALCON)
    H.eq(ns.RankEnchants("shoulder", HUNTER)[1].spell, SIGNET_MIGHT)
    H.eq(ns.NothingOpen("shoulder", HUNTER), false)
end)

H.test("a worn piece: what is not open makes it neither improvable nor worth less", function()
    local ns = Load()
    local function Status(spell, slot)
        local status, best = ns.EnchantStatus(Link(spell and ns.ENCHANTS[spell].enchant or 0), slot, HUNTER)
        return status, best and best.spell
    end
    H.same({ Status(ARCANUM_HEALTH, "head") }, { "done", ARCANUM_HEALTH })
    H.same({ Status(FALCON, "head") }, { "done", ARCANUM_HEALTH }, "worth more than what can be had")
    H.same({ Status(SCOURGE_MIGHT, "shoulder") }, { "done" }, "nothing else to compare it with")
    H.same({ Status(24420, "shoulder") }, { "unknown" }, "a healer's, worth nothing to a hunter")
    H.same({ Status(nil, "shoulder") }, { "none" })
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
    text = Say("enchants head")
    H.eq(text:find("Falcon's Call", 1, true), nil, "its raid is not open")
    Has(text, "Lesser Arcanum of Constitution: HP +150")
    Has(text, "Lesser Arcanum of Voracity: Agility +8")
    Has(Say("enchants shoulder"), "Nothing better can be had yet")
    ns.ENCHANTS_NOT_OPEN[FALCON] = nil
    Has(Say("enchants head"), "1. Falcon's Call")
end)

--------------------------------------------------------------------------------
-- With a Pawn scale (FRV-1092)
--------------------------------------------------------------------------------

local SCOURGE_POWER, MOJO, SIGHT = 29467, 24421, 24164  -- 15 Spell Power and 1% spell crit, 18, 18 and 1% spell hit
local COUNTERWEIGHT, CRUSADER, SHIELD_CRIT, SPIKE = 7218, 20034, 1220623, 7216
local FIRE, FROST, SHADOW = 25078, 25074, 25073         -- the gloves' 20 damage of one school

-- Weights as Pawn 2.14.12's own scales have them (ClassicHawsJon.lua): a rating's is per 1%
local ARCANE = { SpellDamage = 1, ArcaneSpellDamage = 0.95, FireSpellDamage = 0.1, FrostSpellDamage = 0.1, Intellect = 0.6,
    Agility = 0.05, SpellHitRating = 6.96, SpellCritRating = 4.8, SpellHasteRating = 4.74 }
local FERAL = { Strength = 1.3, Agility = 1, MeleeDps = 6, Ap = 0.4, FeralAp = 0.4, Healing = 0.025, CritRating = 5.1,
    HitRating = 5.72, HasteRating = 3.45 }
local TANK = { Strength = 0.33, Agility = 0.59, MeleeDps = 3.13, Ap = 0.06, Stamina = 1, CritRating = 2.4 }
local HOLY = { Healing = 0.54, Intellect = 1, Agility = 0.05, SpellCritRating = 3.68, SpellHasteRating = 3.13 }
local SURVIVAL = { Strength = 0.3, Agility = 1, MeleeDps = 6, RangedDps = 6, Ap = 0.55, Rap = 0.55, CritRating = 5.5,
    HitRating = 9.4, HasteRating = 3.2 }

-- What Pawn makes of a scale on Forever at login (PawnCombineStats): the higher weight under the plain name
local function Merged(weights)
    local merged = {}
    for stat, weight in pairs(weights) do merged[stat] = weight end
    for _, rating in ipairs({ "HitRating", "CritRating", "HasteRating" }) do
        merged[rating] = math.max(merged[rating] or 0, merged["Spell" .. rating] or 0)
        merged["Spell" .. rating] = nil
    end
    return merged
end

-- What the enchants of a slot are worth to a class with Pawn and this one scale: Worth(spell, slot), "not listed" for one
-- that is worth nothing
local function WithPawn(class, weights)
    local ns, env = Load(nil, nil, function(new)
        new.UnitFactionGroup = function() return "Alliance" end
        new.UnitClass = function() return class, class, 1 end
        new.PawnIsReady = function() return true end
        new.PawnGetAllScalesEx = function() return { { Name = "Mine", IsVisible = true } } end
        new.PawnGetItemValue = function(stats, _, _, scale)
            local total = 0
            for stat, amount in pairs(stats) do total = total + (weights[stat] or 0) * amount end
            return scale == "Mine" and total or nil
        end
    end)
    ns.ENCHANTS_NOT_OPEN = {}  -- the raids' enchants are the ones with spell chances
    env.FireEvent("PLAYER_ENTERING_WORLD")
    env.Advance(4)
    local by, used = ns.EnchantBasis()
    H.eq(used.scale, "Mine", "valued by the scale")
    return function(spell, slot)
        for _, entry in ipairs(ns.RankEnchants(slot, by)) do
            if entry.spell == spell then return entry.value end
        end
        return "not listed"
    end, ns, by
end

local function Near(value, expected, what)
    H.eq(type(value), "number", what)
    H.eq(math.abs(value - expected) < 0.0001, true, what .. ": " .. value .. ", expected " .. expected)
end

H.test("Pawn, a mage: a spell chance counts by the scale's weight, merged by Pawn or not", function()
    for name, weights in pairs({ apart = ARCANE, merged = Merged(ARCANE) }) do
        local Worth, ns, by = WithPawn("MAGE", weights)
        Near(Worth(MOJO, "shoulder"), 18, name .. ", 18 Spell Power")
        Near(Worth(SCOURGE_POWER, "shoulder"), 19.8, name .. ", 15 Spell Power and 1% spell crit")
        Near(Worth(SIGHT, "head"), 24.96, name .. ", 18 Spell Power and 1% spell hit")
        H.eq(ns.EnchantStatus(Link(ns.ENCHANTS[SCOURGE_POWER].enchant), "shoulder", by), "done", name .. ", the best is worn")
        H.eq(Worth(COUNTERWEIGHT, "twohand"), "not listed", name .. ", melee haste is nothing to a mage")
        H.eq(Worth(CRUSADER, "twohand"), "not listed", name .. ", nor is Crusader")
    end
end)

H.test("Pawn: a school's damage counts by the scale's weight for that school", function()
    local Worth = WithPawn("MAGE", Merged(ARCANE))
    Near(Worth(1213626, "hands"), 19, "Arcane")
    Near(Worth(FIRE, "hands"), 2, "Fire")
    Near(Worth(FROST, "hands"), 2, "Frost")
    H.eq(Worth(SHADOW, "hands"), "not listed", "Shadow")
end)

H.test("Pawn, a class whose built-in profile casts: a melee scale's enchants are a fighter's", function()
    local Worth = WithPawn("DRUID", Merged(FERAL))
    Near(Worth(COUNTERWEIGHT, "twohand"), 3 * 3.45, "3% melee haste")
    H.eq(type(Worth(CRUSADER, "twohand")), "number", "Crusader")
    Near(select(1, WithPawn("SHAMAN", Merged(FERAL)))(SHIELD_CRIT, "shield"), 5.1, "crit for every attack counts once")
end)

H.test("Pawn, the profile behind a scale: the class's own while it fights that way, else the scale's", function()
    local function Profile(class, weights)
        local _, _, by = WithPawn(class, Merged(weights))
        return by.profile
    end
    H.eq(Profile("DRUID", FERAL), "strength", "a feral druid")
    H.eq(Profile("DRUID", HOLY), "healer", "a restoration druid")
    H.eq(Profile("PALADIN", HOLY), "healer", "a holy paladin")
    H.eq(Profile("PALADIN", ARCANE), "caster", "one who hurts with spells")
    H.eq(Profile("WARRIOR", TANK), "strength", "a tank keeps the class's")
    H.eq(Profile("SHAMAN", TANK), "agility", "a shaman whose Agility is worth more")
    H.eq(Profile("HUNTER", SURVIVAL), "ranged", "a hunter with as much for melee")
    H.eq(Profile("MAGE", {}), "caster", "a scale that says nothing")
    H.eq(type(select(1, WithPawn("WARRIOR", Merged(TANK)))(SPIKE, "shield")), "number", "a tank's Shield Spike")
    H.eq(select(1, WithPawn("PALADIN", Merged(HOLY)))(CRUSADER, "twohand"), "not listed", "no Crusader for a healer")
    H.eq(select(1, WithPawn("HUNTER", Merged(SURVIVAL)))(COUNTERWEIGHT, "twohand"), "not listed", "melee haste for a hunter")
end)

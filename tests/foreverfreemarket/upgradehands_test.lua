-- ForeverFreeMarket trade/UpgradePairs.lua, trade/Upgrades.lua and the Upgrades tab: weapons by what both hands hold
-- (FRV-609). Rules:
--   * Pawn compares no one-hander or off-hand item with a two-hander you wield and no two-hander with two hands, so the
--     tab does: a two-hander against the main hand and the off hand together, an upgrade from Pawn's 0.5% on; its
--     tooltip names both
--   * while you wield a two-hander a one-hander or an off-hand item counts with the best other hand you own (bags, bank,
--     account bank, or a listing bought through the buy window) in a row of its own, whatever Set, Level and Rarities
--     say of the owned one; two listings that beat the two-hander together are one row ("Sword + Shield"): both slots,
--     the price of both, the pair's Upgrade; every piece with its best other hand among the slots shown, by gain with
--     BIS, else by Cost-Benefit
--   * a worn weapon the scale gives no points leaves no row out; what has points has no %, its Upgrade is "999%+"
--     (FRV-960), as where nothing is worn; the row tooltip says which, with the points
--   * never an upgrade: an item the scale gives no points, what Pawn's options of the scale hide, an off-hand weapon
--     (or a one-hander in the off hand) for a character who cannot wield two
--   * one listing is never both hands; two suffixes of a weapon, or a listing and the same one you own, can be, unless
--     the item is unique
--   * BIS and BCS: a pair takes the place of every one-hander and off-hand row when it beats the best of them
--   * the other slots' Upgrade stays as it was; Slots, BIS and BCS change no number
-- Pawn's real answers and what the window looks like are the in-game test's job.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/Upgrades.lua", "trade/ItemSetData.lua",
    "trade/UpgradeSets.lua", "trade/UpgradePairs.lua", "ui/UpgradeChecks.lua", "ui/Upgrades.lua", H.MARKET_TABLE }

local PROT, RET = "Paladin: Protection", "Paladin: Retribution" -- two scales of one character

-- The client's items: id -> { name, quality, minLevel, equipLoc }; 1 to 19 worn or owned, 101 and up on the AH
local ITEMS = {
    [1] = { name = "Worn Claymore", equipLoc = "INVTYPE_2HWEAPON" },
    [2] = { name = "Worn Sword", equipLoc = "INVTYPE_WEAPON" },
    [3] = { name = "Worn Shield", equipLoc = "INVTYPE_SHIELD" },
    [4] = { name = "Worn Tunic", equipLoc = "INVTYPE_CHEST" },
    [11] = { name = "Owned Shield", quality = 1, minLevel = 5, equipLoc = "INVTYPE_SHIELD" },
    [12] = { name = "Owned Mace", equipLoc = "INVTYPE_WEAPON" },
    [101] = { name = "Iron Sword", equipLoc = "INVTYPE_WEAPON" },
    [102] = { name = "Iron Shield", equipLoc = "INVTYPE_SHIELD" },
    [103] = { name = "Carved Idol", equipLoc = "INVTYPE_HOLDABLE" },
    [104] = { name = "Long Maul", equipLoc = "INVTYPE_2HWEAPON" },
    [105] = { name = "Short Maul", equipLoc = "INVTYPE_2HWEAPON" },
    [106] = { name = "Duelist's Axe", equipLoc = "INVTYPE_WEAPONMAINHAND" },
    [107] = { name = "Parrying Blade", equipLoc = "INVTYPE_WEAPONOFFHAND" },
    [108] = { name = "Steel Sword", equipLoc = "INVTYPE_WEAPON" },
    [109] = { name = "Steel Shield", equipLoc = "INVTYPE_SHIELD" },
    [110] = { name = "Scaled Tunic", equipLoc = "INVTYPE_CHEST" },
}
for _, item in pairs(ITEMS) do item.quality, item.minLevel = item.quality or 2, item.minLevel or 40 end
local TWO_HANDS = "INVTYPE_2HWEAPON"
local ONE_HAND = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true,
    INVTYPE_HOLDABLE = true }
local SLOT_OF = { INVTYPE_CHEST = 5, INVTYPE_WEAPON = 16, INVTYPE_WEAPONMAINHAND = 16, INVTYPE_2HWEAPON = 16,
    INVTYPE_WEAPONOFFHAND = 17, INVTYPE_SHIELD = 17, INVTYPE_HOLDABLE = 17 }

local function Link(id)
    return "|cff1eff00|Hitem:" .. id .. "::::::::44|h[" .. ITEMS[id].name .. "]|h|r"
end

local function Timers(env)
    local queue = {}
    env.C_Timer.After = function(delay, fn) queue[#queue + 1] = { at = env.clock + (delay or 0), fn = fn } end
    function env.Run()
        for _ = 1, 10000 do
            local due
            for i, t in ipairs(queue) do
                if t.at <= env.clock then
                    due = table.remove(queue, i)
                    break
                end
            end
            if not due then return end
            due.fn()
        end
        error("timers keep queueing new timers")
    end
end

-- A stub Pawn with the rules of Pawn 2.14.12 these tests need: no answer across one and two hands (the main weapon is the
-- main hand's, else the off hand's), the scale's DoNotShow1HUpgrades and DoNotShow2HUpgrades, more than 0.5%, an empty
-- slot or a worn item worth nothing = PawnBigUpgradeThreshold or above. c.values[id] = points (one scale), or
-- { [scale] = points }
local function StubPawn(env, c)
    local function Value(id, scale)
        local v = c.values[id]
        if type(v) == "table" then v = v[scale] end
        return v or 0
    end
    env.PawnBigUpgradeThreshold, env.PawnIgnoreStatValue = 100, -1000000
    env.PawnIsReady = function() return true end
    env.PawnCommon = { Scales = {} }
    for _, scale in ipairs(c.scales) do env.PawnCommon.Scales[scale] = { Values = {} } end
    env.PawnGetAllScalesEx = function()
        local list = {}
        for i, scale in ipairs(c.scales) do list[i] = { Name = scale, LocalizedName = scale, IsVisible = true } end
        return list
    end
    env.PawnGetItemData = function(link)
        local id = tonumber(link:match("item:(%d+)"))
        return id and ITEMS[id] and { id = id, CanEquip = true } or nil
    end
    env.PawnGetSingleValueFromItem = function(item, scale)
        local v = Value(item.id, scale)
        return v + 1, v
    end
    env.PawnIsItemAnUpgrade = function(item)
        local loc = ITEMS[item.id].equipLoc
        local main = env.worn[16] or env.worn[17]
        local wields = main and ITEMS[main].equipLoc == TWO_HANDS
        if main and ((wields and ONE_HAND[loc]) or (not wields and loc == TWO_HANDS)) then return nil end
        local out = {}
        for _, scale in ipairs(c.scales) do
            local s = env.PawnCommon.Scales[scale]
            local value, worn = Value(item.id, scale), env.worn[SLOT_OF[loc]]
            local old = worn and Value(worn, scale) or 0
            if not (s.DoNotShow1HUpgrades and ONE_HAND[loc]) and not (s.DoNotShow2HUpgrades and loc == TWO_HANDS)
                and value > old * 1.005 then
                out[#out + 1] = { ScaleName = scale, LocalizedScaleName = scale, PercentUpgrade = old > 0 and (value - old) / old or 100,
                    ExistingItemLink = worn and ("item:" .. worn .. "::::::::44") or nil }
            end
        end
        return out[1] and out or nil
    end
    env.PawnResetTooltips = function() end
end

-- The tab on stubs: c = { worn = { [slot] = id }, values, prices = { [id] = copper } on the AH, owned = { [id] = true } in
-- the bags, scales (RET alone by default), dual = the character can wield two }. Every row shows (BIS off)
local function Load(c)
    c.scales = c.scales or { RET }
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.InitializeSavedData()
    env.UnitGUID = function() return "Player-1-00000001" end
    FM.R()
    FM.PlayerName()
    FM.ItemStacks = function() return false end
    FM.IsGear = function(key) return ITEMS[tonumber(key)] ~= nil end
    FM.IsExcluded = function(key) return env.ignored and env.ignored[key] or false end
    FM.IsFavorite = function() return false end
    env.bagGear = {}
    for id in pairs(c.owned or {}) do env.bagGear[id .. "/"] = true end
    FM.BagGear = function() return env.bagGear end
    env.clock = FM.EPOCH + 100000 * 60
    Timers(env)
    env.UnitLevel = function() return 44 end
    env.GetMoney = function() return 10000000 end
    env.CanDualWield = function() return c.dual == true end
    env.worn = c.worn
    env.GetInventoryItemID = function(_, slot) return env.worn[slot] end
    env.GetInventoryItemLink = function(_, slot) return env.worn[slot] and Link(env.worn[slot]) or nil end
    env.C_Item = {
        GetItemInfoInstant = function(id)
            local item = ITEMS[tonumber(type(id) == "string" and id:match("item:(%d+)") or id)]
            if not item then return nil end
            return id, "Weapon", "Misc", item.equipLoc, 0, 2, 0
        end,
        GetItemInfo = function(itemString)
            local id = tonumber(tostring(itemString):match("item:(%d+)") or itemString)
            local item = ITEMS[id]
            if not item then return nil end
            return item.name, Link(id), item.quality, 40, item.minLevel
        end,
        GetItemUniquenessByID = function(id) return env.unique == id end,
    }
    env.C_PlayerInfo = { CanUseItem = function() return true end }
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    StubPawn(env, c)
    local fp = {}
    for id, price in pairs(c.prices) do fp[tostring(id)] = "?:1:" .. FM.Enc(price) .. ":2" end
    FM.R().last = { t = env.clock - 5 * 60, fp = fp, source = "fm", gear = {} }
    FM.TableSelectTab("upgrades")
    FM.GetSettings().upgradeBIS = false
    return FM, env
end

local function Rows(FM, env, search)
    FM.TableRowsOf("upgrades")
    env.Run()
    return FM.TableRowsOf("upgrades", search)
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", ""))
end

local function Names(rows)
    local names = {}
    for i, row in ipairs(rows) do names[i] = row.name end
    table.sort(names)
    return table.concat(names, ", ")
end

local function Find(rows, name)
    for _, row in ipairs(rows) do
        if row.name == name then return row end
    end
    return nil
end

local function Cell(FM, i, row) return Plain(FM.UPGRADE_COLUMNS[i].text(row)) end

-- The tab's tooltip lines of a row, joined, links as their names
local function Tip(FM, row)
    local lines = {}
    FM.UpgradeTooltipLines({ AddLine = function(_, text) lines[#lines + 1] = Plain(text) end }, row, true)
    return (table.concat(lines, "\n"):gsub("|H.-|h(.-)|h", "%1"))
end

local function Has(text, part, what)
    H.eq(text:find(part, 1, true) ~= nil, true, what .. ": \"" .. part .. "\" in\n" .. text)
end

local function Near(actual, expected, what)
    H.eq(type(actual) == "number" and math.abs(actual - expected) < 1e-9, true,
        string.format("%s: expected %s, got %s", what, expected, tostring(actual)))
end

H.test("upgrades hands: two listings that beat your two-hander together are one row (FRV-609)", function()
    local FM, env = Load({ worn = { [16] = 1 }, values = { [1] = 60, [101] = 35, [102] = 40, [103] = 20 },
        prices = { [101] = 10000, [102] = 20000, [103] = 500 } })
    local rows = Rows(FM, env)
    H.eq(Names(rows), "Iron Sword + Shield", "one row: the sword and the shield; with the idol the sword is worth 55, less than 60")
    local pair = rows[1]
    H.same({ pair.bundle, pair.pair, pair.price, pair.gain }, { true, true, 30000, 15 }, "a bundle row: both prices, 75 - 60 points")
    Near(pair.pct, 0.25, "25% over the two-hander")
    H.same({ Cell(FM, 2, pair), Cell(FM, 4, pair), Cell(FM, 5, pair), Cell(FM, 6, pair) },
        { "One-Hand, Off Hand", "3g 00s 00c", "25%", "100%" }, "its cells: both slots, the price of both, the Upgrade")
    local tip = Tip(FM, pair)
    Has(tip, "A pair for both hands: together they take the place of your two-hander.", "the tooltip says what it is")
    Has(tip, "Upgrade:  25% over [Worn Claymore]", "what it replaces")
    Has(tip, "Iron Shield  Off Hand  2g 00s 00c", "each piece with its price")
    local listings = FM.UpgradeBundleListings(pair)
    H.eq(#listings, 2, "both are bought through the buy window, as a set bundle's pieces")
    -- Upgrade unchecked: the single ones too, each alone against the two-hander
    FM.GetSettings().upgradeOnly = false
    rows = Rows(FM, env)
    H.eq(Names(rows), "Carved Idol, Iron Shield, Iron Sword, Iron Sword + Shield", "the single ones are listed too")
    local sword = Find(rows, "Iron Sword")
    Near(sword.pct, (35 - 60) / 60, "the sword alone")
    H.same({ sword.noUp, sword.alone, sword.cb }, { true, true, nil }, "no upgrade, no Cost-Benefit")
    Has(Tip(FM, sword), "none: -42% against [Worn Claymore]", "its tooltip")
    Has(Tip(FM, sword), "Counted alone: you own nothing you can use in your other hand.", "and why")
end)

H.test("upgrades hands: a two-hander against both hands together, an upgrade with Upgrade checked (FRV-609)", function()
    local c = { worn = { [16] = 2, [17] = 3 }, values = { [2] = 30, [3] = 20, [104] = 60, [105] = 45 },
        prices = { [104] = 10000, [105] = 9000 } }
    local FM, env = Load(c)
    local rows = Rows(FM, env)
    H.eq(Names(rows), "Long Maul", "60 beats 30 + 20; 45 beats the sword and the shield each, not both")
    Near(rows[1].pct, 0.2, "20% over both")
    H.eq(rows[1].gain, 10, "10 points more")
    Has(Tip(FM, rows[1]), "Upgrade:  20% over [Worn Sword] and [Worn Shield]", "the tooltip names both")
    FM.GetSettings().upgradeOnly = false
    local short = Find(Rows(FM, env), "Short Maul")
    Near(short.pct, -0.1, "-10% against both")
    Has(Tip(FM, short), "none: -10% against [Worn Sword] and [Worn Shield]", "its tooltip names both too")
    -- an empty off hand, an empty main hand
    c.worn = { [16] = 2 }
    FM, env = Load(c)
    rows = Rows(FM, env)
    H.eq(Names(rows), "Long Maul, Short Maul", "an empty off hand: against the sword alone")
    Near(Find(rows, "Long Maul").pct, 1, "60 against 30")
    Has(Tip(FM, Find(rows, "Long Maul")), "Upgrade:  100% over [Worn Sword]", "the tooltip names the sword only")
    c.worn = { [17] = 3 }
    FM, env = Load(c)
    Near(Find(Rows(FM, env), "Long Maul").pct, 2, "an empty main hand: against the shield alone")
    -- two empty hands stay Pawn's: an empty slot
    c.worn = {}
    FM, env = Load(c)
    local maul = Find(Rows(FM, env), "Long Maul")
    H.same({ maul.empty, maul.old, Cell(FM, 5, maul) }, { true, nil, "999%+" }, "two empty hands: an empty slot")
    -- a two-hander on the AH against a worn one, and against a sword, both worth nothing (FRV-884)
    for _, id in ipairs({ 1, 2 }) do
        FM, env = Load({ worn = { [16] = id }, values = { [1] = 0, [2] = 0, [104] = 60 }, prices = { [104] = 10000 } })
        maul = Find(Rows(FM, env), "Long Maul")
        H.same({ Cell(FM, 5, maul), maul.gain }, { "999%+", 60 }, "a main hand worth nothing")
        Has(Tip(FM, maul), "Upgrade:  better than [" .. ITEMS[id].name .. "], worth nothing for your spec", "its tooltip")
    end
end)

H.test("upgrades hands: a worn two-hander worth nothing on the scale leaves no row out (FRV-609)", function()
    -- the maintainer's case: a paladin with a two-hander, Protection marks two-handers as unusable (worth 0)
    local FM, env = Load({ worn = { [16] = 1 }, values = { [1] = 0, [101] = 20, [102] = 30, [103] = 5, [104] = 0, [106] = 22 },
        prices = { [101] = 10000, [102] = 10000, [103] = 10000, [104] = 10000, [106] = 10000 }, scales = { PROT } })
    local s = FM.GetSettings()
    s.upgradeOnly = false
    s.upgradeSlots = {}
    for _, loc in ipairs({ "INVTYPE_CHEST", "INVTYPE_2HWEAPON", "INVTYPE_HOLDABLE" }) do s.upgradeSlots[loc] = false end
    local rows = Rows(FM, env)
    H.eq(Find(rows, "Iron Sword") ~= nil and Find(rows, "Iron Shield") ~= nil and Find(rows, "Duelist's Axe") ~= nil, true,
        "Upgrade unchecked, Slots One-Hand, Main Hand, Off Hand: they are listed (the list was empty): " .. Names(rows))
    s.upgradeSlots = nil
    rows = Rows(FM, env)
    local shield, maul = Find(rows, "Iron Shield"), Find(rows, "Long Maul")
    H.same({ shield.empty, shield.pct, shield.gain, shield.noUp }, { true, nil, 30, nil }, "30 points where nothing counts: no %")
    H.eq(Cell(FM, 5, shield), "999%+", "its Upgrade (FRV-960)")
    H.eq(Cell(FM, 5, Find(rows, "Iron Sword")), "999%+", "a one-hander's")
    Has(Tip(FM, shield), "Upgrade:  better than [Worn Claymore], worth nothing for your spec", "its tooltip")
    H.same({ maul.noUp, maul.pct, maul.empty }, { true, 0, nil }, "a two-hander is no upgrade there, but listed")
    H.eq(Cell(FM, 5, maul), "0%", "0% in grey")
    s.upgradeOnly = true
    rows = Rows(FM, env)
    H.eq(Find(rows, "Long Maul"), nil, "Upgrade checked: not the two-hander")
    local pair = Find(rows, "Duelist's Axe + Iron Shield")
    H.same({ pair.empty, pair.pct, pair.gain }, { true, nil, 52 }, "the best pair: no %, all its points")
    H.eq(Cell(FM, 5, pair), "999%+", "its Upgrade")
    Has(Tip(FM, pair), "52.0 Pawn points", "the points in its tooltip")
    Has(Tip(FM, pair), "Upgrade:  better than [Worn Claymore], worth nothing for your spec", "its tooltip")
    FM.UpgradesSetBestMode("bis", true)
    H.eq(Names(Rows(FM, env)), "Duelist's Axe + Iron Shield", "BIS: the pair, no single row of either hand")
end)

H.test("upgrades hands: with an other hand you own the item keeps its own row (FRV-609)", function()
    local c = { worn = { [16] = 1 }, values = { [1] = 60, [11] = 40, [101] = 35, [102] = 30, [103] = 20 }, owned = { [11] = true },
        prices = { [101] = 10000, [102] = 20000, [103] = 500 } }
    local FM, env = Load(c)
    local rows = Rows(FM, env)
    H.eq(Names(rows), "Iron Sword", "the sword with your shield; the shields on the AH are no better than yours")
    local sword = rows[1]
    Near(sword.pct, 0.25, "35 + 40 against 60")
    H.same({ sword.price, sword.gain, sword.partner.name, sword.hand }, { 10000, 15, "Owned Shield", "main" },
        "the price of the sword alone, the pair's gain, your shield next to it")
    Has(Tip(FM, sword), "Upgrade:  25% over [Worn Claymore]", "the tooltip")
    Has(Tip(FM, sword), "Counted with Owned Shield in your other hand (bags).", "names the shield and where it is")
    H.eq(FM.UpgradesFilter().quality[1], nil, "a white shield of level 5: outside Level and Rarities, it counts all the same")
    FM.GetSettings().upgradeSets = false
    FM.ResetUpgrades()
    Near(Rows(FM, env)[1].pct, 0.25, "Set unchecked: the same")
    -- a better shield on the AH: the sword with it is a pair to buy too
    c.values[109], c.prices[109] = 45, 30000
    FM, env = Load(c)
    rows = Rows(FM, env)
    H.eq(Names(rows), "Iron Sword, Iron Sword + Steel Shield", "the sword with your shield, or with the better one to buy")
    Near(Find(rows, "Iron Sword + Steel Shield").pct, 20 / 60, "35 + 45 against 60")
    -- too weak together: no upgrade, listed with Upgrade unchecked
    c.values[11] = 20
    c.prices[109] = nil
    FM, env = Load(c)
    FM.GetSettings().upgradeOnly = false
    sword = Find(Rows(FM, env), "Iron Sword")
    Near(sword.pct, (55 - 60) / 60, "35 + 20 against 60")
    H.same({ sword.noUp, sword.cb }, { true, nil }, "no upgrade")
    -- a weapon the scale gives no points: no upgrade with any other hand, and no word about one
    c.values[101], c.values[11] = 0, 90
    FM, env = Load(c)
    FM.GetSettings().upgradeOnly = false
    sword = Find(Rows(FM, env), "Iron Sword")
    H.same({ sword.noUp, sword.partner, sword.alone, sword.pct }, { true, nil, nil, -1 }, "worth nothing: none, with your shield too")
end)

H.test("upgrades hands: a piece bought through the buy window is the other hand you own (FRV-609)", function()
    local FM, env = Load({ worn = { [16] = 1 }, values = { [1] = 60, [101] = 35, [102] = 40, [108] = 30 },
        prices = { [101] = 10000, [102] = 20000, [108] = 9000 } })
    local pair = Find(Rows(FM, env), "Iron Sword + Shield")
    local sword = pair.pieces[1]
    H.eq(sword.name, "Iron Sword", "the sword first (the Slot column's order)")
    FM.UpgradeMarkGone(sword, true)
    local rows = Rows(FM, env)
    H.eq(Names(rows), "Iron Shield", "the shield goes on alone; no pair with the sword that is gone or a weaker one")
    Near(rows[1].pct, 0.25, "with the sword in your mail")
    Has(Tip(FM, rows[1]), "Counted with Iron Sword in your other hand (bought).", "its tooltip")
    -- found gone, not bought: no other hand
    FM, env = Load({ worn = { [16] = 1 }, values = { [1] = 60, [101] = 35, [102] = 40 }, prices = { [101] = 10000, [102] = 20000 } })
    pair = Rows(FM, env)[1]
    FM.UpgradeMarkGone(pair.pieces[1])
    H.eq(#Rows(FM, env), 0, "a piece found gone makes no pair")
    FM, env = Load({ worn = { [16] = 1 }, values = { [1] = 60, [101] = 35, [102] = 40 }, prices = { [101] = 10000, [102] = 20000 } })
    env.ignored = { ["102"] = true }
    H.eq(#Rows(FM, env), 0, "neither does an ignored one")
end)

H.test("upgrades hands: two one-handers only for who can wield two, never one item twice (FRV-609)", function()
    local c = { worn = { [16] = 1 }, values = { [1] = 60, [101] = 45, [107] = 30, [108] = 40 },
        prices = { [101] = 10000, [107] = 10000, [108] = 10000 } }
    local FM, env = Load(c)
    H.eq(#Rows(FM, env), 0, "cannot wield two: none of them has an other hand")
    FM.GetSettings().upgradeOnly = false
    H.eq(Find(Rows(FM, env), "Parrying Blade").noUp, true, "the off-hand weapon is listed as none")
    c.dual = true
    FM, env = Load(c)
    local rows = Rows(FM, env)
    H.eq(Names(rows), "Iron Sword + Parrying Blade, Iron Sword + Steel Sword", "each with its best other hand")
    H.eq(FM.TableRowsOf("upgrades", "steel")[1].gain, 25, "45 + 40 against 60")
    env.PawnCommon.Scales[RET].Values.IsOffHand = -1000000
    FM.ResetUpgrades()
    H.eq(#Rows(FM, env), 0, "a scale that marks off-hand weapons as unusable: none")
    -- one sword in two listings is no pair (two suffixes of it would be)
    c.prices = { [101] = 10000 }
    FM, env = Load(c)
    H.eq(#Rows(FM, env), 0, "the same sword twice is no pair")
    -- the same sword in your bags is a second one, unless the item is unique
    c.owned = { [101] = true }
    FM, env = Load(c)
    local sword = Rows(FM, env)[1]
    H.same({ sword.name, sword.gain, sword.partner.id }, { "Iron Sword", 30, "101::own" }, "45 + 45 against 60")
    FM, env = Load(c)
    env.unique = 101
    H.eq(#Rows(FM, env), 0, "a unique one: you cannot wield two")
end)

H.test("upgrades hands: two suffixes of one weapon are two weapons, a unique one is not (FRV-609)", function()
    local FM = Load({ worn = { [16] = 1 }, values = { [1] = 60 }, prices = {}, dual = true })
    local function Sword(id, itemID, value, unique)
        return { id = id, itemID = itemID, equipLoc = "INVTYPE_WEAPON", price = 10000, unique = unique,
            scores = { [RET] = { value = value } } }
    end
    local function Pairs(unique)
        local ids = {}
        for i, row in ipairs((FM.UpgradePairs({ scale = RET, old = 60, dual = true, main = {}, off = {} },
            { Sword("9:bear", 9, 45, unique), Sword("9:monkey", 9, 44, unique), Sword("8:", 8, 30) }, 10000, "bis"))) do
            ids[i] = row.id .. " " .. row.gain
        end
        return ids
    end
    H.same(Pairs(), { "pair:8:+9:bear 15", "pair:9:bear+9:monkey 29" }, "bear and monkey: 89 against 60; the third one with the bear")
    H.same(Pairs(true), { "pair:8:+9:bear 15", "pair:8:+9:monkey 14" }, "unique: never the two of them")
    -- the bear's in your bags: the other hand of the monkey's
    local bear = { row = Sword("9:bear:own", 9, 45), value = 45 }
    local hands = { scale = RET, old = 60, dual = true, main = { bear }, off = { bear } }
    H.eq(FM.UpgradePartnerEntry(Sword("9:monkey", 9, 44), RET, hands).gain, 29, "44 + 45 against 60")
    bear.row.unique = true
    H.eq(FM.UpgradePartnerEntry(Sword("9:monkey", 9, 44, true), RET, hands), nil, "unique: not")
end)

H.test("upgrades hands: Pawn's options to hide one- or two-handers hold (FRV-609)", function()
    local FM, env = Load({ worn = { [16] = 1 }, values = { [1] = 60, [101] = 70, [102] = 40 }, prices = { [101] = 10000, [102] = 20000 } })
    H.eq(Names(Rows(FM, env)), "Iron Sword, Iron Sword + Shield", "a sword that beats the two-hander alone, and the pair")
    env.PawnCommon.Scales[RET].DoNotShow1HUpgrades = true
    FM.ResetUpgrades()
    H.eq(#Rows(FM, env), 0, "no one-handers wanted: none")
    FM, env = Load({ worn = { [16] = 2, [17] = 3 }, values = { [2] = 30, [3] = 20, [104] = 60 }, prices = { [104] = 10000 } })
    env.PawnCommon.Scales[RET].DoNotShow2HUpgrades = true
    H.eq(#Rows(FM, env), 0, "no two-handers wanted: none")
    FM.GetSettings().upgradeOnly = false
    local maul = Rows(FM, env)[1]
    H.same({ maul.name, maul.noUp }, { "Long Maul", true }, "listed as none with Upgrade unchecked")
    -- a one-hander next to a worn one-hander and a shield: against the main hand where the scale allows no weapon in the
    -- off hand, not against the shield (Pawn's own rule)
    env.PawnCommon.Scales[RET].Values.IsOffHand = -1000000
    H.same({ FM.UpgradeReplaced("INVTYPE_WEAPON", RET) }, { 30, Link(2) }, "a one-hander replaces the sword")
    env.PawnCommon.Scales[RET].Values.IsOffHand = nil
    H.same({ FM.UpgradeReplaced("INVTYPE_WEAPON", RET) }, { 20, Link(3) }, "or the weaker of both hands")
    local both = { FM.UpgradeReplaced("INVTYPE_2HWEAPON", RET) }
    H.same({ both[1], both[2], both[4] }, { 50, Link(2), Link(3) }, "a two-hander replaces both")
end)

H.test("upgrades hands: the other slots keep their numbers, Slots and the mode change none (FRV-609)", function()
    local c = { worn = { [5] = 4, [16] = 1 }, values = { [1] = 60, [4] = 50, [101] = 35, [102] = 40, [103] = 45, [108] = 50, [110] = 60 },
        prices = { [110] = 10000 } }
    local FM, env = Load(c)
    local before = Rows(FM, env)[1]
    H.same({ before.name, before.pct, before.gain, before.cb }, { "Scaled Tunic", 0.2, 10, 100 }, "the tunic without weapons on the AH")
    c.prices = { [101] = 1000, [102] = 20000, [103] = 5000, [108] = 60000, [110] = 10000 }
    FM, env = Load(c)
    local rows = Rows(FM, env)
    local tunic = Find(rows, "Scaled Tunic")
    H.same({ tunic.pct, tunic.gain, tunic.price }, { 0.2, 10, 10000 }, "with them: the same Upgrade and gain")
    H.eq(Names(rows), "Iron Sword + Carved Idol, Iron Sword + Shield, Scaled Tunic, Steel Sword + Carved Idol",
        "each weapon with its best deal: the idol for both swords, the cheap sword for the shield")
    local cb = {}
    for _, row in ipairs(rows) do cb[row.id] = row.cb end
    H.eq(Find(rows, "Iron Sword + Carved Idol").cb, 100, "the best deal of the list")
    -- Held In Off-hand unchecked: the sword pairs with the shield, the numbers stay (the hidden pair is still the 100%)
    FM.GetSettings().upgradeSlots = { INVTYPE_HOLDABLE = false }
    rows = Rows(FM, env)
    H.eq(Names(rows), "Iron Sword + Shield, Scaled Tunic, Steel Sword + Iron Shield", "each with its best other hand among the slots shown")
    local pair = Find(rows, "Iron Sword + Shield")
    H.same({ pair.cb, pair.cb < 100 }, { cb[pair.id], true }, "its number stays, the list's best deal is hidden")
    H.eq(Find(rows, "Scaled Tunic").cb, cb[tunic.id], "the tunic's Cost-Benefit stays")
    FM.GetSettings().upgradeSlots = nil
    -- the two modes: the biggest pair, the best deal; each in place of every row of the hands
    FM.UpgradesSetBestMode("bis", true)
    rows = Rows(FM, env)
    H.eq(Names(rows), "Scaled Tunic, Steel Sword + Carved Idol", "BIS: the biggest pair, 50 + 45")
    H.eq(Find(rows, "Scaled Tunic").cb, cb[tunic.id], "its numbers stay")
    FM.UpgradesSetBestMode("bcs", true)
    rows = Rows(FM, env)
    H.eq(Names(rows), "Iron Sword + Carved Idol, Scaled Tunic", "BCS: the best deal of them")
    H.eq(Find(rows, "Scaled Tunic").cb, cb[tunic.id], "its numbers stay")
end)

H.test("upgrades hands: without an upgrade of another slot the pairs have their own typical price (FRV-609)", function()
    local FM, env = Load({ worn = { [16] = 1 }, values = { [1] = 60, [101] = 35, [102] = 40, [103] = 30 },
        prices = { [101] = 10000, [102] = 20000, [103] = 1000 } })
    local rows = Rows(FM, env)
    local idol, shield = Find(rows, "Iron Sword + Carved Idol"), Find(rows, "Iron Sword + Shield")
    -- typical: the median of the three pieces, 1g
    Near(idol.cbRaw, 5 / (11000 + 10000), "the idol's pair")
    Near(shield.cbRaw, 15 / (30000 + 10000), "the shield's pair")
    H.same({ shield.cb, idol.cb }, { 100, 63 }, "their Cost-Benefit")
    FM.GetSettings().upgradeSlots = { INVTYPE_SHIELD = false, INVTYPE_WEAPONOFFHAND = false }
    rows = Rows(FM, env)
    H.same({ Names(rows), rows[1].cb }, { "Iron Sword + Carved Idol", 63 }, "the shield's slot unchecked: the same number")
end)

H.test("upgrades hands: BIS and BCS judge a pair against the best single weapon (FRV-609)", function()
    local FM = Load({ worn = { [16] = 1 }, values = { [1] = 60 }, prices = {} })
    local function Row(id, equipLoc, gain, cbRaw)
        return { id = id, equipLoc = equipLoc, pct = gain / 60, gain = gain, cbRaw = cbRaw }
    end
    local function Pair(id, gain, cbRaw)
        return { id = id, bundle = true, pair = true, bothHands = true, pct = gain / 60, gain = gain, cbRaw = cbRaw,
            pieces = { { equipLoc = "INVTYPE_WEAPON" }, { equipLoc = "INVTYPE_SHIELD" } } }
    end
    local rows = { Row("sword", "INVTYPE_WEAPON", 10, 5), Row("shield", "INVTYPE_SHIELD", 12, 4), Row("idol", "INVTYPE_HOLDABLE", 8, 3),
        Row("axe", "INVTYPE_WEAPONMAINHAND", 9, 2), Row("maul", "INVTYPE_2HWEAPON", 20, 6), Row("chest", "INVTYPE_CHEST", 3, 1) }
    local function Best(bundles, mode)
        local ids = {}
        for i, row in ipairs(FM.UpgradeBestPerSlot(rows, bundles, mode)) do ids[i] = row.id end
        table.sort(ids)
        return table.concat(ids, " ")
    end
    H.eq(Best({ Pair("pair", 15, 4.5), Pair("other", 14, 1) }, "bis"), "chest maul pair",
        "BIS: 15 beats the best single one (12, each alone against the two-hander, not their sum); one pair, every hand's row goes")
    H.eq(Best({ Pair("pair", 12, 9) }, "bis"), "axe chest idol maul shield sword", "BIS: a pair that gives no more than the shield stays out")
    H.eq(Best({ Pair("pair", 12, 5.5), Pair("other", 30, 5.2) }, "bcs"), "chest maul pair", "BCS: the better deal than every single one")
    H.eq(Best({ Pair("pair", 30, 5) }, "bcs"), "axe chest idol maul shield sword", "BCS: no better deal than the sword")
    -- a set bundle with a shield next to the two-hander and a chest: the chest's gain and the best single weapon's
    local set = { id = "set", bundle = true, bothHands = true, gain = 15.5, pieces = { { equipLoc = "INVTYPE_SHIELD" }, { equipLoc = "INVTYPE_CHEST" } } }
    H.eq(Best({ set }, "bis"), "maul set", "BIS: 15.5 against 3 + 12")
    set.gain = 14.5
    H.eq(Best({ set, Pair("pair", 14, 1) }, "bis"), "chest maul pair", "14.5 is not enough; the pair's 14 beats the shield's 12")
end)

-- FM.UpgradePairs leaves out other hands a cheaper one matches: its answers against every combination tried
H.test("upgrades hands: the pairs are each piece's best ones, as trying every combination finds them (FRV-609)", function()
    local FM = Load({ worn = { [16] = 1 }, values = { [1] = 60 }, prices = {}, dual = true })
    math.randomseed(609)
    local LOCS = { "INVTYPE_WEAPON", "INVTYPE_WEAPON", "INVTYPE_WEAPONMAINHAND", "INVTYPE_SHIELD", "INVTYPE_HOLDABLE", "INVTYPE_WEAPONOFFHAND" }
    local MAIN = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }
    for round = 1, 60 do
        local dual, old, typical = round % 2 == 0, round % 5 == 0 and 0 or 60, math.random(0, 3) * 1000
        local rows = {}
        for i = 1, math.random(2, 18) do
            local itemID = math.random(1, 12) -- a few items in more than one suffix, a third of them unique
            local loc = LOCS[itemID % #LOCS + 1]
            rows[i] = { id = itemID .. ":" .. i, itemID = itemID, unique = itemID % 3 == 0 or nil, equipLoc = loc, price = math.random(1, 8) * 1000,
                scores = { [RET] = { value = math.random(1, 12) * 5 } } }
        end
        local hands = { scale = RET, old = old, dual = dual, main = {}, off = {} }
        for _, mode in ipairs({ "bis", "bcs" }) do
            local function Beats(a, b)
                local by = mode == "bis" and "gain" or "cbRaw"
                return a[by] > b[by] or (a[by] == b[by] and a.price < b.price)
            end
            -- every combination: the best of each piece and the best Cost-Benefit of all
            local best, top = {}, nil
            for _, m in ipairs(rows) do
                for _, o in ipairs(rows) do
                    local offHand = not MAIN[o.equipLoc] or (dual and o.equipLoc == "INVTYPE_WEAPON")
                    local two = m.id ~= o.id and not (m.unique and m.itemID == o.itemID)
                    if MAIN[m.equipLoc] and offHand and two then
                        local gain = m.scores[RET].value + o.scores[RET].value - old
                        if gain > 0 and (old == 0 or gain / old >= 0.005) then
                            local price = m.price + o.price
                            local p = { gain = gain, price = price, cbRaw = gain / (price + typical) }
                            if not best[m.id] or Beats(p, best[m.id]) then best[m.id] = p end
                            if not best[o.id] or Beats(p, best[o.id]) then best[o.id] = p end
                            if not top or p.cbRaw > top.cbRaw then top = p end
                        end
                    end
                end
            end
            local got, gotTop = FM.UpgradePairs(hands, rows, typical, mode)
            local found = {}
            for _, p in ipairs(got) do
                for _, piece in ipairs(p.pieces) do
                    if not found[piece.id] or Beats(p, found[piece.id]) then found[piece.id] = p end
                end
            end
            local what = "round " .. round .. " " .. mode
            for id, p in pairs(best) do
                H.same({ found[id] and found[id].gain, found[id] and found[id].price }, { p.gain, p.price }, what .. ": " .. id)
            end
            for id in pairs(found) do H.eq(best[id] ~= nil, true, what .. ": " .. id .. " is in a real pair") end
            H.eq(gotTop and gotTop.cbRaw, top and top.cbRaw, what .. ": the best Cost-Benefit of all")
            H.eq(#got <= #rows, true, what .. ": at most one row per piece")
        end
    end
end)

H.test("upgrades hands: the Gear view counts a favorite with the other hand you own (FRV-609)", function()
    local FM, env = Load({ worn = { [16] = 1 }, values = { [1] = 60, [11] = 40, [101] = 35, [104] = 30 }, owned = { [11] = true },
        prices = { [101] = 10000, [104] = 10000 } })
    FM.GetSettings().favorites = { ["101"] = true, ["104"] = true }
    Rows(FM, env)
    local rows = FM.GearViewRows(FM.GetSettings().favorites)
    local sword, maul = Find(rows, "Iron Sword"), Find(rows, "Long Maul")
    Near(sword.pct, 0.25, "the sword with your shield")
    H.eq(sword.cb, 100, "the Cost-Benefit the Upgrades tab shows")
    Has(Tip(FM, sword), "Counted with Owned Shield in your other hand (bags).", "its tooltip")
    H.eq(maul.noUpgrade, true, "the two-hander is none")
end)

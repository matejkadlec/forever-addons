-- ForeverFreeMarket trade/UpgradeSets.lua, trade/ItemSetData.lua and the Upgrades tab's "Set" (FRV-289). Rules:
--   * an item's set comes from C_Item.GetItemInfo (its 16th return), a set's bonuses from an item's tooltip
--     (C_TooltipInfo.GetHyperlink): "(4) Set: ..." for a bonus not active, its count on the line; a line without a
--     count ("Set: ...") takes it from the client's table (FM.ITEM_SET_THRESHOLDS) when the table has one count per line
--   * a bonus's value: Pawn reads its text as a stat line and values it with the scale's weights; an effect Pawn cannot
--     read is not counted and named in the tooltip
--   * with Set (checked by default, saved): a row's swap (the item in, what it replaces out) counts the bonuses it
--     reaches and the ones it breaks in its Upgrade, gain and Cost-Benefit; a row Pawn calls none can become an upgrade
--     and the other way round
--   * set bundles: pieces of one set (on the AH, and the ones in your bags and bank) that reach a bonus only together:
--     one row per set and bonus count, the best by Cost-Benefit, names joined with " + ", the slots, the price of the
--     listings (your own pieces cost nothing); BCS shows it in place of the rows of its slots when its Cost-Benefit
--     beats each, BIS when its gain beats theirs summed (FRV-605; upgradesbest_test.lua has the rules on rows of its own)
--   * Set unchecked: the rows and numbers of before
--   * next to a two-hander you wield (FRV-609): both hands' pieces count for their sets, a bonus once for the two of them,
--     the two-hander leaves once (upgradehands_test.lua has the rules without sets)
-- The real tooltip lines, Pawn's real parsing and the Dressing Room are the in-game test's job.

local H = require("harness")

local BASE = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/Upgrades.lua" }
local SETS = { "trade/ItemSetData.lua", "trade/UpgradeSets.lua", "trade/UpgradePairs.lua" }
local UI = { "ui/UpgradeChecks.lua", "ui/Upgrades.lua", H.MARKET_TABLE }

local MM = '"Classic":HUNTER2'
local BEAST = 1668 -- Beaststalker Armor on WoW: Forever: bonuses at 2, 4, 6 and 8 pieces

-- The client's items: id -> { name, quality, minLevel, equipLoc, setID }
local ITEMS = {
    [16677] = { name = "Beaststalker's Cap", equipLoc = "INVTYPE_HEAD", setID = BEAST },
    [16674] = { name = "Beaststalker's Tunic", equipLoc = "INVTYPE_CHEST", setID = BEAST },
    [16678] = { name = "Beaststalker's Pants", equipLoc = "INVTYPE_LEGS", setID = BEAST },
    [16675] = { name = "Beaststalker's Boots", equipLoc = "INVTYPE_FEET", setID = BEAST },
    [16681] = { name = "Beaststalker's Bindings", equipLoc = "INVTYPE_WRIST", setID = BEAST },
    [16676] = { name = "Beaststalker's Gloves", equipLoc = "INVTYPE_HAND", setID = BEAST },
    [16680] = { name = "Beaststalker's Belt", equipLoc = "INVTYPE_WAIST", setID = BEAST },
    [9001] = { name = "Thick Scale Legguards", equipLoc = "INVTYPE_LEGS" },
    [15638] = { name = "Formidable Shoulder Pads", equipLoc = "INVTYPE_SHOULDER" },
    [7001] = { name = "Worn Bracers", equipLoc = "INVTYPE_WRIST" },
    [7002] = { name = "Worn Gloves", equipLoc = "INVTYPE_HAND" },
    [7003] = { name = "Worn Belt", equipLoc = "INVTYPE_WAIST" },
    [7004] = { name = "Worn Boots", equipLoc = "INVTYPE_FEET" },
    [7005] = { name = "Worn Mantle", equipLoc = "INVTYPE_SHOULDER" },
    [7006] = { name = "Worn Pants", equipLoc = "INVTYPE_LEGS" },
    -- weapons (FRV-609), two of them of the set as no real one is
    [16690] = { name = "Beaststalker's Axe", equipLoc = "INVTYPE_WEAPONMAINHAND", setID = BEAST },
    [16691] = { name = "Beaststalker's Ward", equipLoc = "INVTYPE_SHIELD", setID = BEAST },
    [7010] = { name = "Worn Claymore", equipLoc = "INVTYPE_2HWEAPON" },
    [7011] = { name = "Plain Sword", equipLoc = "INVTYPE_WEAPON" },
    [7012] = { name = "Plain Shield", equipLoc = "INVTYPE_SHIELD" },
}
for _, item in pairs(ITEMS) do item.quality, item.minLevel = item.setID and 3 or 2, 52 end
local SLOT_OF = { INVTYPE_HEAD = 1, INVTYPE_SHOULDER = 3, INVTYPE_CHEST = 5, INVTYPE_WAIST = 6, INVTYPE_LEGS = 7,
    INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10 }
local ONE_HAND = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_SHIELD = true }

-- Pawn's unenchanted value of each item on the Marksmanship scale
local VALUES = { [16677] = 30, [16674] = 40, [16678] = 35, [16675] = 25, [16681] = 11, [16676] = 12.5, [16680] = 11,
    [16690] = 30, [16691] = 20, [7010] = 60, [7011] = 35, [7012] = 25, [9001] = 38, [15638] = 52, [7001] = 10, [7002] = 12, [7003] = 12, [7004] = 20, [7005] = 40, [7006] = 35 }
-- the scale's weights of the stats a bonus gives
local WEIGHTS = { Armor = 0.02, Ap = 0.5, AllResist = 0 }

-- The listings of the latest snapshot, in copper
local PRICES = { ["16681"] = 5000, ["16676"] = 6000, ["16680"] = 4500, ["9001"] = 7000, ["15638"] = 6000 }

-- What the character wears (slot -> item ID): the head, chest and legs of the set (3 of 8), the rest of no set
local WORN3 = { [1] = 16677, [3] = 7005, [5] = 16674, [6] = 7003, [7] = 16678, [8] = 7004, [9] = 7001, [10] = 7002 }
-- 4 of 8: the boots too
local WORN4 = { [1] = 16677, [3] = 7005, [5] = 16674, [6] = 7003, [7] = 16678, [8] = 16675, [9] = 7001, [10] = 7002 }
-- 2 of 8: the head and chest only
local WORN2 = { [1] = 16677, [3] = 7005, [5] = 16674, [6] = 7003, [7] = 7006, [8] = 7004, [9] = 7001, [10] = 7002 }

local BONUSES = {
    { 2, "+200 Armor." },
    { 4, "+40 Attack Power." },
    { 6, "Your normal ranged attacks have a 4% chance of restoring 200 mana." },
    { 8, "+8 All Resistances." },
}

local function Link(id)
    return "|cff0070dd|Hitem:" .. id .. "::::::::55:::::::|h[" .. ITEMS[id].name .. "]|h|r"
end

local function WornCount(env)
    local n = 0
    for _, id in pairs(env.worn) do
        if ITEMS[id].setID == BEAST then n = n + 1 end
    end
    return n
end

-- A set piece's tooltip as the client writes it: the set line with your count, the pieces, then a line per bonus;
-- env.activePlain: an active bonus as "Set: ..." without its count; env.bonusText: a bonus's text by count (nil: the
-- default, "": not loaded yet)
local function TooltipLines(env, id)
    local lines = { ITEMS[id].name, "Binds when picked up", "Mail", "Beaststalker Armor (" .. WornCount(env) .. "/8)" }
    for _, piece in ipairs({ 16677, 16674, 16678, 16675, 16681, 16676, 16680 }) do lines[#lines + 1] = "  " .. ITEMS[piece].name end
    for _, b in ipairs(BONUSES) do
        local text = env.bonusText and env.bonusText[b[1]] or b[2]
        if env.activePlain and b[1] <= WornCount(env) then
            lines[#lines + 1] = "|cff00ff00Set: " .. text .. "|r"
        else
            lines[#lines + 1] = "|cff808080(" .. b[1] .. ") Set: " .. text .. "|r"
        end
    end
    lines[#lines + 1] = "Sell Price: 1 50 0"
    return lines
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

-- A stub Pawn on VALUES: an upgrade is 0.5% or more above what the slot holds (an empty slot: 100 = "empty"); a bonus
-- text is read as Pawn reads a stat line ("+40 Attack Power" -> Ap = 40) and valued with WEIGHTS
local function StubPawn(env)
    env.PawnBigUpgradeThreshold = 100
    env.PawnIsReady = function() return true end
    env.PawnGetAllScalesEx = function()
        return { { Name = MM, LocalizedName = "Hunter: Marksmanship", IsVisible = true } }
    end
    env.PawnGetItemData = function(link)
        local id = tonumber(link:match("item:(%d+)"))
        if not (id and VALUES[id]) then return nil end
        return { id = id, value = VALUES[id], CanEquip = true }
    end
    env.PawnIsItemAnUpgrade = function(item)
        if ONE_HAND[ITEMS[item.id].equipLoc] then return nil end -- Pawn's rule next to a two-hander, the only weapon worn here
        local slot = SLOT_OF[ITEMS[item.id].equipLoc]
        local worn = env.worn[slot]
        if worn == item.id then return nil end
        if not worn then return { { ScaleName = MM, LocalizedScaleName = "Hunter: Marksmanship", PercentUpgrade = 100 } } end
        local pct = (item.value - VALUES[worn]) / VALUES[worn]
        if pct < 0.005 then return nil end
        return { { ScaleName = MM, LocalizedScaleName = "Hunter: Marksmanship", PercentUpgrade = pct,
            ExistingItemLink = "item:" .. worn .. "::::::::55:::::::" } }
    end
    env.PawnGetSingleValueFromItem = function(item) return item.value + 1, item.value end
    env.PawnResetTooltips = function() end
    env.PawnRegexes = {}
    env.PawnLocal = { TooltipParsing = { Equip = "Equip:" } }
    env.PawnLookForSingleStat = function(_, stats, line)
        for pattern, stat in pairs({ ["^%+(%d+) Armor%.?$"] = "Armor", ["^%+(%d+) Attack Power%.?$"] = "Ap",
            ["^%+(%d+) All Resistances%.?$"] = "AllResist" }) do
            local n = line:match(pattern)
            if n then
                stats[stat] = (stats[stat] or 0) + tonumber(n)
                return true
            end
        end
        return false
    end
    env.PawnGetItemValue = function(stats, _, _, scale)
        if scale ~= MM then return 0 end
        local total = 0
        for stat, n in pairs(stats) do total = total + n * (WEIGHTS[stat] or 0) end
        return total
    end
end

-- ForeverFreeMarket with the Upgrades tab on stubs; withSets = false loads it without trade/UpgradeSets.lua (as before
-- FRV-289); worn: what the character wears
local function Load(worn, withSets)
    local files = {}
    for _, f in ipairs(BASE) do files[#files + 1] = f end
    if withSets ~= false then
        for _, f in ipairs(SETS) do files[#files + 1] = f end
    end
    for _, f in ipairs(UI) do files[#files + 1] = f end
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", files)
    FM.InitializeSavedData()
    env.UnitGUID = function() return "Player-1-00000001" end
    FM.R()
    FM.PlayerName()
    FM.ItemStacks = function() return false end
    FM.IsGear = function(key) return ITEMS[tonumber(key)] ~= nil end
    FM.IsExcluded = function(key) return env.ignored and env.ignored[key] or false end
    FM.IsFavorite = function() return false end
    env.bagGear = {}
    FM.BagGear = function() return env.bagGear end
    env.clock = FM.EPOCH + 100000 * 60
    Timers(env)
    env.level = 55
    env.UnitLevel = function() return env.level end
    env.money = 10000000
    env.GetMoney = function() return env.money end
    env.worn = worn
    env.GetInventoryItemID = function(_, slot) return env.worn[slot] end
    env.GetInventoryItemLink = function(_, slot) return env.worn[slot] and Link(env.worn[slot]) or nil end
    env.C_Item = {
        GetItemInfoInstant = function(id)
            local item = ITEMS[tonumber(type(id) == "string" and id:match("item:(%d+)") or id)]
            if not item then return nil end
            return id, "Armor", "Mail", item.equipLoc, 0, 4, 3
        end,
        GetItemInfo = function(itemString)
            local id = tonumber(tostring(itemString):match("item:(%d+)") or itemString)
            local item = ITEMS[id]
            if not item then return nil end
            -- name, link, quality, item level, required level, type, subtype, stack, equip location, icon, sell price,
            -- class, subclass, bind type, expansion, set ID, crafting reagent
            return item.name, Link(id), item.quality, 60, item.minLevel, "Armor", "Mail", 1, item.equipLoc, 0, 15000, 4, 3,
                1, 0, item.setID, false
        end,
        GetItemSetInfo = function(setID) return setID == BEAST and "Beaststalker Armor" or nil end,
        GetItemUniquenessByID = function() return false end,
    }
    env.C_TooltipInfo = {
        GetHyperlink = function(link)
            env.tooltipReads = (env.tooltipReads or 0) + 1
            local id = tonumber(link:match("item:(%d+)"))
            if not (id and ITEMS[id] and ITEMS[id].setID) then return { lines = { { leftText = ITEMS[id].name } } } end
            local lines = {}
            for i, text in ipairs(TooltipLines(env, id)) do lines[i] = { leftText = text } end
            return { lines = lines }
        end,
    }
    env.C_PlayerInfo = { CanUseItem = function() return true end }
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    StubPawn(env)
    local fp = {}
    for key, price in pairs(PRICES) do fp[key] = "?:1:" .. FM.Enc(price) .. ":2" end
    FM.R().last = { t = env.clock - 5 * 60, fp = fp, source = "fm", gear = {} } -- gear data, no item with a suffix
    FM.TableSelectTab("upgrades")
    FM.GetSettings().upgradeBIS = false -- every row (BIS, FRV-605, is on by default)
    return FM, env
end

local function Rows(FM, env)
    FM.TableRowsOf("upgrades")
    env.Run()
    return FM.TableRowsOf("upgrades")
end

local function Find(rows, id)
    for _, row in ipairs(rows) do
        if row.id == id then return row end
    end
    return nil
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", ""))
end

-- The tab's tooltip lines of a row, as plain texts
local function TipLines(FM, row)
    local lines = {}
    local tip = { AddLine = function(_, text) lines[#lines + 1] = Plain(text) end }
    FM.UpgradeTooltipLines(tip, row, true)
    return lines
end

local function Has(lines, text)
    for _, line in ipairs(lines) do
        if line:find(text, 1, true) then return true end
    end
    return false
end

-- The ids of rows, joined
local function Ids(rows)
    local ids = {}
    for i, row in ipairs(rows) do ids[i] = row.id end
    return table.concat(ids, " ")
end

-- The ids of rows, sorted and joined
local function SortedIds(rows)
    local ids = {}
    for i, row in ipairs(rows) do ids[i] = row.id end
    table.sort(ids)
    return table.concat(ids, " ")
end

local function Near(a, b)
    return type(a) == "number" and math.abs(a - b) < 1e-6
end

H.test("upgrade sets: the parser reads the set line and both kinds of bonus lines, in color too", function()
    local FM = Load(WORN3)
    local set = FM.UpgradeSetParse({ "Beaststalker's Bindings", "Mail", "|cffffd100Beaststalker Armor (3/8)|r",
        "  Beaststalker's Cap", "  Beaststalker's Belt", "|cff00ff00Set: +200 Armor.|r",
        "|cff808080(4) Set: +40 Attack Power.|r", "(6) Set: ", "Sell Price: 1 50 0" })
    H.eq(set.name, "Beaststalker Armor", "the set's name")
    H.eq(set.worn, 3, "the pieces worn, as the client counts them")
    H.eq(#set.bonuses, 3, "three bonus lines; the pieces' lines and the line after them are none")
    H.same({ set.bonuses[1].count, set.bonuses[1].text }, { nil, "+200 Armor." }, "an active bonus without its count")
    H.same({ set.bonuses[2].count, set.bonuses[2].text }, { 4, "+40 Attack Power." }, "a gray bonus with its count")
    H.same({ set.bonuses[3].count, set.bonuses[3].text }, { 6, "" }, "a bonus whose text is not loaded yet")
    H.eq(FM.UpgradeSetParse({ "Formidable Shoulder Pads", "Mail", "+10 Agility" }), nil, "no set line: no set")
end)

H.test("upgrade sets: the client's table of bonus counts (trade/ItemSetData.lua)", function()
    local FM = Load(WORN3)
    H.eq(FM.ITEM_SET_THRESHOLDS[BEAST], "2,4,6,8", "Beaststalker Armor: 2, 4, 6 and 8 pieces")
    local n = 0
    for setID, text in pairs(FM.ITEM_SET_THRESHOLDS) do
        n = n + 1
        H.eq(type(setID) == "number" and text:match("^%d+[,%d]*$") ~= nil, true, "set " .. tostring(setID) .. ": counts")
        local last = 0
        for count in text:gmatch("%d+") do
            H.eq(tonumber(count) >= last and tonumber(count) >= 1, true, "set " .. setID .. ": ascending")
            last = tonumber(count)
        end
    end
    H.eq(n > 400, true, "every set of the client")
    local toc = assert(io.open("addons/ForeverFreeMarket/ForeverFreeMarket.toc", "r")):read("*a")
    local u, d, s = toc:find("trade\\Upgrades.lua", 1, true), toc:find("trade\\ItemSetData.lua", 1, true),
        toc:find("trade\\UpgradeSets.lua", 1, true)
    H.eq(u ~= nil and d ~= nil and s ~= nil and u < d and d < s, true, "in the .toc after trade/Upgrades.lua")
end)

-- With 3 of 8 worn the Bindings make 4: the (4) bonus counts for them, and their tooltip says so
H.test("upgrade sets: a piece that completes a bonus scores with it, its tooltip names it", function()
    local FM, env = Load(WORN3)
    local rows = Rows(FM, env)
    local bindings = Find(rows, "16681:")
    H.eq(bindings ~= nil, true, "the Bindings are listed")
    H.eq(Near(bindings.gain, 21), true, "gain: 1 point of its own stats + 20 of +40 Attack Power")
    H.eq(Near(bindings.pct, 2.1), true, "Upgrade: (11 + 20 - 10) / 10")
    H.eq(Near(bindings.setInfo.pct, 0.1), true, "Pawn's own 10% kept for the tooltip")
    local change = bindings.setInfo.changes[1]
    H.same({ change.name, change.from, change.to, #change.gained, change.gained[1].count }, { "Beaststalker Armor", 3, 4, 1, 4 },
        "3 -> 4 pieces, the (4) bonus reached")
    local lines = TipLines(FM, bindings)
    H.eq(Has(lines, "Beaststalker Armor: 3 pieces worn, 4 with it"), true, "the tooltip: the pieces before and after")
    H.eq(Has(lines, "+ (4) Set: +40 Attack Power.  +20.0 points"), true, "the tooltip: the bonus and its points")
    H.eq(Has(lines, "Pawn alone, on its own stats: 10%"), true, "the tooltip: Pawn's own %")
    -- the Belt is none for Pawn (11 against 12) but reaches the bonus too: an upgrade with Set
    local belt = Find(rows, "16680:")
    H.eq(belt ~= nil and not belt.noUp, true, "the Belt is an upgrade with its bonus")
    H.eq(Near(belt.pct, (11 + 20 - 12) / 12), true, "its Upgrade with the bonus")
    H.eq(type(belt.cb) == "number" and belt.cb > 0, true, "and a Cost-Benefit")
    -- an item of no set beside the set is the same as without Set
    local shoulders = Find(rows, "15638:")
    H.same({ shoulders.setInfo, Near(shoulders.pct, 0.3) }, { nil, true }, "no set: no set info, Pawn's 30%")
    -- the Legguards take a piece off: 3 -> 2 keeps the (2) bonus, nothing lost
    local legs = Find(rows, "9001:")
    H.same({ legs.setInfo.delta, legs.setInfo.changes[1].from, legs.setInfo.changes[1].to }, { 0, 3, 2 },
        "3 -> 2 pieces: no bonus lost")
    H.eq(Near(legs.pct, 3 / 35), true, "its Upgrade stays Pawn's")
    -- 3 of 8 worn: no two pieces reach a bonus one of them does not: no bundle
    for _, row in ipairs(rows) do H.eq(row.bundle, nil, "no bundle: " .. row.id) end
end)

-- With 4 of 8 worn the Legguards replace a piece: the (4) bonus goes, and with it the upgrade
H.test("upgrade sets: a replacement that breaks a bonus loses it in its score", function()
    local FM, env = Load(WORN4)
    local rows = Rows(FM, env)
    H.eq(Find(rows, "9001:"), nil, "the Legguards are no upgrade: 38 - 20 against 35")
    FM.GetSettings().upgradeOnly = false -- Upgrade unchecked: the gear that is none too
    rows = FM.TableRowsOf("upgrades")
    local legs = Find(rows, "9001:")
    H.eq(legs ~= nil and legs.noUp, true, "listed as none")
    H.eq(Near(legs.pct, (38 - 20 - 35) / 35), true, "its % with the bonus lost")
    H.eq(Plain(FM.UPGRADE_COLUMNS[5].text(legs)), "-49%", "Upgrade: grey -49%")
    local change = legs.setInfo.changes[1]
    H.same({ change.from, change.to, #change.lost, change.lost[1].count }, { 4, 3, 1, 4 }, "4 -> 3 pieces: (4) lost")
    local lines = TipLines(FM, legs)
    H.eq(Has(lines, "- (4) Set: +40 Attack Power.  -20.0 points"), true, "the tooltip: the bonus lost")
    H.eq(Has(lines, "Lower with the set bonuses; Pawn alone, on its own stats: 9%"), true, "and Pawn's own 9%")
    -- Set unchecked: Pawn's upgrade again
    FM.GetSettings().upgradeSets, FM.GetSettings().upgradeOnly = false, true
    legs = Find(FM.TableRowsOf("upgrades"), "9001:")
    H.eq(legs ~= nil and not legs.noUp and Near(legs.pct, 3 / 35), true, "Set unchecked: Pawn's 9% upgrade")
    H.eq(legs.setInfo, nil, "no set info")
end)

-- An active bonus written without its count takes it from the client's table; a table that does not fit leaves it
-- unknown, not counted
H.test("upgrade sets: an active bonus without its count, from the client's table", function()
    local FM, env = Load(WORN4)
    env.activePlain = true -- "Set: +200 Armor.", "Set: +40 Attack Power."
    FM.GetSettings().upgradeOnly = false
    local legs = Find(Rows(FM, env), "9001:")
    H.eq(#legs.setInfo.changes[1].lost, 1, "the (4) bonus is lost, its count from the table")
    H.eq(Near(legs.pct, (38 - 20 - 35) / 35), true, "and counted")
    FM.ITEM_SET_THRESHOLDS[BEAST] = "2,4" -- two counts for four lines: not one count per line
    FM.ResetUpgrades()
    legs = Find(Rows(FM, env), "9001:")
    H.same({ legs.setInfo.delta, #legs.setInfo.changes[1].unknown }, { 0, 2 }, "both active bonuses unknown, nothing counted")
    H.eq(Has(TipLines(FM, legs), "2 bonuses of this set without a known piece count, not counted"), true, "the tooltip says so")
end)

-- An effect Pawn cannot read is named, not counted; a text not loaded yet is read again
H.test("upgrade sets: an effect Pawn cannot value, a bonus text not loaded yet", function()
    local FM, env = Load({ [1] = 16677, [3] = 7005, [5] = 16674, [6] = 7003, [7] = 16678, [8] = 16675, [9] = 16681,
        [10] = 7002 })
    -- 5 of 8 worn: the Gloves make 6, a proc
    local gloves = Find(Rows(FM, env), "16676:")
    local change = gloves.setInfo.changes[1]
    H.same({ change.from, change.to, #change.gained, #change.unvalued }, { 5, 6, 0, 1 }, "the (6) bonus: not valued")
    H.eq(Near(gloves.pct, 0.5 / 12), true, "its Upgrade is Pawn's alone")
    H.eq(Has(TipLines(FM, gloves), "+ (6) Set: Your normal ranged attacks have a 4% chance of restoring 200 mana.  not counted: Pawn cannot value this effect"),
        true, "the tooltip names it")
    -- such an effect is read once: the next lists ask Pawn's reader no more (review round 1)
    local reads, look = 0, env.PawnLookForSingleStat
    env.PawnLookForSingleStat = function(...)
        reads = reads + 1
        return look(...)
    end
    FM.UpgradesTabRows(nil)
    FM.UpgradesTabRows(nil)
    H.eq(reads, 0, "kept: not read again")
    -- the (4) text not loaded yet when the set is read: "reading", read again a second later
    local FM2, env2 = Load(WORN3)
    env2.bonusText = { [4] = "" }
    local bindings = Find(Rows(FM2, env2), "16681:")
    H.same({ bindings.setInfo.changes[1].reading, bindings.setInfo.delta }, { true, 0 }, "not counted while it is read")
    H.eq(Has(TipLines(FM2, bindings), "its bonuses are not read yet"), true, "the tooltip says so")
    env2.bonusText = nil
    env2.clock = env2.clock + 2
    bindings = Find(FM2.TableRowsOf("upgrades"), "16681:")
    H.eq(Near(bindings.setInfo.delta, 20), true, "read again: counted")
end)

-- With 2 of 8 worn no single piece reaches a bonus, two of them reach (4): one bundle row, the best per bonus count
H.test("upgrade sets: a bundle of pieces that reach a bonus only together beats its pieces", function()
    local FM, env = Load(WORN2)
    local rows = Rows(FM, env)
    local bindings, gloves = Find(rows, "16681:"), Find(rows, "16676:")
    H.same({ Near(bindings.pct, 0.1), Near(gloves.pct, 0.5 / 12) }, { true, true }, "alone: Pawn's own %")
    H.eq(bindings.setInfo.delta, 0, "alone: 2 -> 3, no bonus")
    local bundles = {}
    for _, row in ipairs(rows) do
        if row.bundle then bundles[#bundles + 1] = row end
    end
    H.eq(#bundles, 1, "one bundle: the best one for Beaststalker Armor's (4)")
    local b = bundles[1]
    -- the typical price is the AH upgrade rows' own: 5000, 6000, 6000, 7000 -> 6000; Bindings + Belt is the best deal:
    -- 20 points for 95s (Bindings + Gloves: 21.5 for 1g 10s; all three: 20.5 for 1g 55s)
    H.same({ b.id, b.key, b.name }, { "set:1668:4", "set:1668", "Beaststalker's Bindings + Belt" }, "its id and name")
    H.same({ b.price, b.from, b.to, b.reached }, { 9500, 2, 4, 4 }, "the price together, 2 -> 4 pieces")
    H.eq(Near(b.gain, 20), true, "gain: 1 - 1 of their own stats + 20 of +40 Attack Power")
    H.eq(Near(b.pct, 20 / 22), true, "Upgrade: against the bracers and belt worn")
    H.eq(b.cb, 100, "the best deal of the list")
    H.eq(b.cb > bindings.cb and b.cb > gloves.cb, true, "it beats its pieces")
    H.eq(Plain(FM.UPGRADE_COLUMNS[1].text(b)), "Beaststalker's Bindings + Belt", "Item: the names")
    H.eq(FM.UPGRADE_COLUMNS[2].text(b), "Wrist, Waist", "Slot: the slots")
    H.eq(Plain(FM.UPGRADE_COLUMNS[4].text(b)), "95s 00c", "Price: the summed price")
    H.eq(FM.UPGRADE_COLUMNS[5].text(b), "91%", "Upgrade")
    H.eq(b.iconKey, "16681", "its first piece's icon")
    local lines = TipLines(FM, b)
    H.eq(Has(lines, "Beaststalker's Bindings  Wrist  50s 00c"), true, "the tooltip: a piece, its slot and price")
    H.eq(Has(lines, "Beaststalker's Belt  Waist  45s 00c"), true, "the other piece")
    H.eq(Has(lines, "Price:  95s 00c together"), true, "the price together")
    H.eq(Has(lines, "Beaststalker Armor: 2 pieces worn, 4 with them"), true, "the pieces before and after")
    H.eq(Has(lines, "+ (4) Set: +40 Attack Power.  +20.0 points"), true, "the bonus reached")
    -- the click searches its pieces at the AH, the menu buys each
    H.eq(Ids(FM.UpgradeBundleListings(b)), "16681: 16680:", "the pieces to buy, in the Slot column's order")
    -- BCS and BIS: the bundle in place of the Wrist row (the Waist has none: the Belt alone is no upgrade); BCS: its
    -- Cost-Benefit beats the Bindings'; BIS: its gain of 20 beats the Bindings' 1 (FRV-605)
    for _, mode in ipairs({ "bcs", "bis" }) do
        FM.UpgradesSetBestMode(mode, true)
        H.eq(SortedIds(FM.TableRowsOf("upgrades")), "15638: 16676: 9001: set:1668:4",
            mode .. ": the bundle, no Bindings row; Hands, Legs, Shoulder")
    end
    -- Slots: a bundle shows while each of its slots is checked
    FM.UpgradesSetBestMode("bis", false)
    FM.GetSettings().upgradeSlots = { INVTYPE_WAIST = false }
    H.eq(Find(FM.TableRowsOf("upgrades"), "set:1668:4"), nil, "Waist unchecked: no bundle with the belt")
end)

-- FRV-884: a bundle over worn gear worth nothing on the scale has no %, but its slots are not empty
H.test("upgrade sets: a bundle over worn gear worth nothing or empty slots: 999%+, its tooltip says which (FRV-884, FRV-960)", function()
    local values = { [7001] = VALUES[7001], [7002] = VALUES[7002], [7003] = VALUES[7003] }
    local function Bundle(worn)
        local FM, env = Load(worn)
        for _, row in ipairs(Rows(FM, env)) do
            if row.bundle then return row, Plain(FM.UPGRADE_COLUMNS[5].text(row)), TipLines(FM, row) end
        end
    end
    for id in pairs(values) do VALUES[id] = 0 end
    local ok, err = pcall(function()
        local b, cell, lines = Bundle(WORN2)
        H.same({ b.empty, b.pct, b.old }, { true, nil, 0 }, "no %")
        H.eq(cell, "999%+", "Upgrade")
        H.eq(Has(lines, "Upgrade:  better than what they replace, worth nothing for your spec"), true, "its tooltip")
        H.eq(Has(lines, string.format("%.1f Pawn points", b.gain)), true, "with the points it adds")
        local bare = {}
        for slot, id in pairs(WORN2) do bare[slot] = values[id] == nil and id or nil end
        b, cell, lines = Bundle(bare)
        H.same({ b.empty, b.old, cell }, { true, nil, "999%+" }, "nothing worn in its slots")
        H.eq(Has(lines, "Upgrade:  fills empty slots"), true, "its tooltip")
    end)
    for id, value in pairs(values) do VALUES[id] = value end
    if not ok then error(err, 0) end
end)

-- A piece you own counts in a bundle at no price
H.test("upgrade sets: a bundle with a piece you own costs only its listings", function()
    local FM, env = Load(WORN2)
    env.bagGear = { ["16676/"] = true } -- the Gloves in your bags
    local rows = Rows(FM, env)
    local b
    for _, row in ipairs(rows) do
        if row.bundle then b = row end
    end
    H.eq(b and b.name, "Beaststalker's Bindings + Gloves", "the Bindings with your Gloves")
    H.eq(b.pieces[2].owned, true, "your own Gloves")
    H.eq(b.price, 5000, "only the Bindings' price")
    H.eq(Has(TipLines(FM, b), "Beaststalker's Gloves  Hands  owned (bags)"), true, "the tooltip: owned")
    H.eq(Ids(FM.UpgradeBundleListings(b)), "16681:", "only the Bindings to buy")
    for _, row in ipairs(rows) do H.eq(row.owned, nil, "no row of gear you own (FRV-605): " .. row.id) end
    -- BCS and BIS keep it (FRV-605): BIS's gain of 21.5 against the Bindings' 1 and the listed Gloves' 0.5
    for _, mode in ipairs({ "bcs", "bis" }) do
        FM.UpgradesSetBestMode(mode, true)
        H.eq(SortedIds(FM.TableRowsOf("upgrades")), "15638: 9001: set:1668:4",
            mode .. ": the bundle with your Gloves, no Bindings or Gloves row")
        local shown = Find(FM.TableRowsOf("upgrades"), "set:1668:4")
        H.eq(shown.price, 5000, mode .. ": still only the Bindings' price")
    end
end)

-- A piece the buy window bought counts as yours until the next snapshot: the bundle goes on with the piece still to
-- buy (review round 1), and none claims a bonus the pieces you bought or own reach already (round 2); a piece found
-- gone without a purchase leaves the bundles
H.test("upgrade sets: a bundle keeps a piece the buy window bought, drops one found gone", function()
    local FM, env = Load(WORN2)
    FM.UpgradeMarkGone(Find(Rows(FM, env), "16681:"), true) -- the Bindings bought
    local b = Find(FM.UpgradesTabRows(nil), "set:1668:4")
    H.eq(b and b.name, "Beaststalker's Bindings + Belt", "the same bundle")
    H.eq(b.price, 4500, "only the Belt left to buy")
    H.eq(Ids(FM.UpgradeBundleListings(b)), "16680:", "the Belt next")
    H.eq(Has(TipLines(FM, b), "Beaststalker's Bindings  Wrist  bought"), true, "the tooltip: bought")
    -- the Belt bought too: the two reach (4) without a listing, so no bundle claims it (review round 2: not Bindings +
    -- Gloves at the Gloves' price)
    FM.UpgradeMarkGone(Find(b.pieces, "16680:"), true) -- the Belt alone is no upgrade: its row is the bundle's piece
    for _, row in ipairs(FM.UpgradesTabRows(nil)) do H.eq(row.bundle, nil, "no bundle: " .. tostring(row.name)) end
    -- the same with the two in your bags
    local FM3, env3 = Load(WORN2)
    env3.bagGear = { ["16681/"] = true, ["16680/"] = true }
    for _, row in ipairs(Rows(FM3, env3)) do H.eq(row.bundle, nil, "owned: no bundle: " .. tostring(row.name)) end
    local FM2, env2 = Load(WORN2)
    FM2.UpgradeMarkGone(Find(Rows(FM2, env2), "16681:")) -- found gone, not bought
    local bundles = 0
    for _, row in ipairs(FM2.UpgradesTabRows(nil)) do
        if row.bundle then
            bundles = bundles + 1
            for _, piece in ipairs(row.pieces) do H.eq(piece.itemID ~= 16681, true, "no Bindings in " .. row.name) end
        end
    end
    H.eq(bundles > 0, true, "the other pieces still make one")
end)

-- Set unchecked: the rows and numbers of a ForeverFreeMarket without the set bonuses
H.test("upgrade sets: Set unchecked gives the rows and numbers of before", function()
    for _, worn in ipairs({ WORN2, WORN3, WORN4 }) do
        local before, envBefore = Load(worn, false)
        local old = Rows(before, envBefore)
        local FM, env = Load(worn)
        FM.GetSettings().upgradeSets = false
        local now = Rows(FM, env)
        H.eq(#old >= 4, true, "rows to compare")
        H.eq(#now, #old, "the same number of rows")
        for i, row in ipairs(now) do
            H.same({ row.id, row.pct, row.gain, row.cb, row.noUp, row.setInfo, row.bundle },
                { old[i].id, old[i].pct, old[i].gain, old[i].cb, old[i].noUp, nil, nil }, "the same row " .. row.id)
        end
    end
end)

H.test("upgrade sets: the checkboxes read BIS, BCS and Set, Set checked by default and saved", function()
    local FM, env = Load(WORN3)
    FM.NumberBox = FM.NumberBox or function() return env.CreateFrame() end
    FM.TableTipHook = FM.TableTipHook or function() end
    local f = env.CreateFrame()
    f.search = env.CreateFrame()
    FM.UpgradesCreateFilters(f)
    local w = f.upgradeFilters
    H.same({ Plain(w.only.label:GetText()), Plain(w.bis.label:GetText()), Plain(w.bcs.label:GetText()),
        Plain(w.set.label:GetText()) }, { "Upgrade", "BIS", "BCS", "Set" }, "the checkboxes' labels, in order")
    H.eq(w.owned, nil, "no Owned (FRV-605)")
    H.eq(FM.UpgradesSetOn(), true, "Set checked by default")
    H.eq(FM.UpgradesFilter().set, true, "in the filter")
    w.set.GetChecked = function() return false end
    w.set.scripts.OnClick(w.set)
    H.eq(FM.GetSettings().upgradeSets, false, "unchecked: saved")
    H.eq(FM.UpgradesFilter().set, false, "and off in the filter")
    H.eq(FM.CHAR_FILTERS.upgradeSets, true, "the character's own, like the other filters (FRV-674)")
end)

-- FRV-609: the weapons of the AH alone, next to the worn two-hander (60 points); worn: the other slots
local function LoadWeapons(worn, keys)
    local slots = { [16] = 7010 }
    for slot, id in pairs(worn) do slots[slot] = id end
    local FM, env = Load(slots)
    local fp = {}
    for _, key in ipairs(keys) do fp[key] = "?:1:" .. FM.Enc(5000) .. ":2" end
    FM.R().last = { t = env.clock - 5 * 60, fp = fp, source = "fm", gear = {} }
    return FM, env
end

H.test("upgrade sets: a pair for both hands counts a bonus of its pieces' set once (FRV-609)", function()
    -- 3 of 8 worn: one more piece reaches (4), +40 Attack Power, 20 points
    local FM, env = LoadWeapons(WORN3, { "16690", "16691", "7011", "7012" })
    local rows = Rows(FM, env)
    local sword, axe = Find(rows, FM.UpgradePairId({ id = "7011:" }, { id = "16691:" })), Find(rows, FM.UpgradePairId({ id = "16690:" }, { id = "7012:" }))
    H.eq(#rows, 2, "each set piece with the plain other hand: the two of them reach the bonus no better: " .. Ids(rows))
    H.same({ sword.gain, axe.gain }, { 15, 15 }, "35 + 20 and 30 + 25, the bonus's 20, less the two-hander's 60")
    H.same({ sword.changes[1].from, sword.changes[1].to }, { 3, 4 }, "the set's pieces before and after")
    H.eq(Has(TipLines(FM, sword), "(4) Set: +40 Attack Power"), true, "the tooltip names the bonus")
    -- the two set pieces alone: the bonus once, not for each
    FM, env = LoadWeapons(WORN3, { "16690", "16691" })
    rows = Rows(FM, env)
    H.same({ #rows, rows[1].gain, rows[1].changes[1].to }, { 1, 10, 5 }, "30 + 20 + 20 - 60, 5 pieces")
    -- Set unchecked: their own points only
    FM.GetSettings().upgradeSets = false
    H.eq(#Rows(FM, env), 0, "30 + 20 do not beat 60")
end)

H.test("upgrade sets: a bundle of both hands takes the two-hander out once, one row (FRV-609)", function()
    -- 2 of 8 worn: (4) needs both
    local FM, env = LoadWeapons(WORN2, { "16690", "16691" })
    local rows = Rows(FM, env)
    H.eq(Ids(rows), "set:1668:4", "the set bundle, not the same two as a pair again")
    H.same({ rows[1].gain, rows[1].price, rows[1].bothHands }, { 10, 10000, true }, "30 + 20 + 20 - 60")
    H.eq(Near(rows[1].pct, 10 / 60), true, "against the two-hander")
    H.eq(Has(TipLines(FM, rows[1]), "A set bundle: these 2 pieces of Beaststalker Armor"), true, "its tooltip")
end)

H.test("upgrade sets: the other hand you own counts for its set (FRV-609)", function()
    local FM, env = LoadWeapons(WORN3, { "7011" })
    env.bagGear = { ["16691/"] = true }
    local sword = Rows(FM, env)[1]
    H.same({ sword.name, sword.gain, sword.partner.name }, { "Plain Sword", 15, "Beaststalker's Ward" }, "35 + 20 + 20 - 60")
    H.eq(Near(sword.pct, 0.25), true, "25%")
    H.eq(Near(sword.setInfo.pct, -5 / 60), true, "without the bonus it would be none")
    H.eq(sword.noUp, nil, "an upgrade")
end)

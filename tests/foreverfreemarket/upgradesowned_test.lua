-- ForeverFreeMarket: gear you own and the Upgrades tab (FRV-206; FRV-605: never a row). Rules:
--   * the gear in your bags (read live), your bank (read while it is open, saved as it closes from its last reading:
--     R.gearBank[char]) and the account bank (R.accountGear, saved at each read while the bank is open) is kept as
--     item key and variant ("key/variant"), one candidate per item and bonus key at the nearest place (bags, bank,
--     account bank); equipped items are in no reading
--   * since 1.154 (FRV-605, "Owned" gone) gear you own is never a row of the tab, in no filter combination (Upgrade,
--     BIS, BCS, Set): nothing to buy; it only counts as a set bundle's free piece (upgradesets_test.lua), so it is
--     scored only while Set is checked
--   * owning gear changes no number of the AH rows
--   * Shift+click at the AH on gear you own (a bundle's piece) buys nothing: one chat line says where it is

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "scan/Characters.lua", "trade/sources/", "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/",
    "trade/Upgrades.lua", "ui/UpgradeChecks.lua", "ui/Upgrades.lua", "ui/UpgradeBuy.lua", H.MARKET_TABLE, "ui/Filters.lua" }

local MM = '"Classic":HUNTER2'
local BAG, BANK_TAB, ACCOUNT_TAB = 0, 6, 15
local DAY = 86400

-- The client's items: id -> { name, quality, minLevel, equipLoc }; a suffix by the variant's bonus key
local ITEMS = {
    [15638] = { name = "Formidable Shoulder Pads", quality = 2, minLevel = 40, equipLoc = "INVTYPE_SHOULDER" },
    [11118] = { name = "Archaedic Stone", quality = 2, minLevel = 40, equipLoc = "INVTYPE_FINGER" },
    [2826] = { name = "Hawkeye Bow", quality = 2, minLevel = 42, equipLoc = "INVTYPE_RANGED" },
    [13129] = { name = "Slayer's Skullcap", quality = 2, minLevel = 42, equipLoc = "INVTYPE_HEAD" },
    [7542] = { name = "Champion's Greaves", quality = 2, minLevel = 40, equipLoc = "INVTYPE_FEET" },
    [9414] = { name = "Laminated Scale Belt", quality = 2, minLevel = 50, equipLoc = "INVTYPE_WAIST" },
    [6600] = { name = "Dusty Cloak", quality = 2, minLevel = 41, equipLoc = "INVTYPE_CLOAK" },
    [4000] = { name = "Ragged Cloak", quality = 0, minLevel = 41, equipLoc = "INVTYPE_CLOAK" },
}
local SUFFIX = { ["12733"] = " of Power", ["12724"] = " of the Falcon" }

-- Pawn's upgrades for the Marksmanship scale per item (or "id:bonus"): { pct, value }; anything else is no upgrade
local SCORES = {
    ["15638"] = { 0.30, 40 }, ["11118"] = { 0.40, 16.8 }, ["2826"] = { 0.18, 130 },
    ["13129"] = { 0.25, 30 }, ["7542:12733"] = { 0.20, 20 }, ["9414"] = { 0.15, 22 }, ["4000"] = { 0.50, 5 },
}
local PRICES = { ["15638"] = 5000, ["11118"] = 2800, ["2826"] = 110000 }

local function Link(id, bonus)
    local item = ITEMS[id]
    local variant = bonus and (":1:" .. bonus) or ""
    return "|cff1eff00|Hitem:" .. id .. "::::::::44:1485::" .. variant .. ":::::|h[" .. item.name
        .. (bonus and SUFFIX[tostring(bonus)] or "") .. "]|h|r"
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

-- A stub Pawn with one visible scale, its scores from SCORES (by the link's item ID and bonus key)
local function StubPawn(FM, env)
    env.PawnBigUpgradeThreshold = 100
    env.PawnIsReady = function() return true end
    env.PawnGetAllScalesEx = function() return { { Name = MM, LocalizedName = "Hunter: Marksmanship", IsVisible = true } } end
    env.PawnGetItemData = function(link)
        local id = link:match("item:(%d+)")
        local s = SCORES[id .. ":" .. FM.GearBonusKey(FM.GearVariant(link))] or SCORES[id]
        local upgrades = s and { { ScaleName = MM, PercentUpgrade = s[1], ExistingItemLink = "[Worn " .. id .. "]" } } or {}
        return { upgrades = upgrades, value = s and s[2], CanEquip = true }
    end
    env.PawnIsItemAnUpgrade = function(item) return item.upgrades end
    env.PawnGetSingleValueFromItem = function(item) return item.value and item.value + 1, item.value end
    env.PawnResetTooltips = function() end
end

-- ForeverFreeMarket on stubs: containers[bag][slot] = { id, bonus } (bags 0, bank tab 6, account bank tab 15), the latest
-- snapshot of PRICES 5 minutes old; db: the saved variables of an earlier session
local function Load(containers, db)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    if db then env.ForeverMarketDB = db end
    FM.InitializeSavedData()
    env.UnitGUID = function() return "Player-1-00000001" end
    FM.R()
    FM.PlayerName()
    FM.ItemStacks = function() return false end
    env.clock = FM.EPOCH + 100000 * 60
    Timers(env)
    env.UnitLevel = function() return 44 end
    env.GetMoney = function() return 40262 end
    env.GetInventoryItemID = function() return nil end
    env.Enum = { BagIndex = { CharacterBankTab_1 = 6, CharacterBankTab_2 = 7, CharacterBankTab_3 = 8, CharacterBankTab_4 = 9,
        CharacterBankTab_5 = 10, CharacterBankTab_6 = 11, CharacterBankTab_7 = 12, CharacterBankTab_8 = 13,
        CharacterBankTab_9 = 14 }, BankType = { Character = 0, Guild = 1, Account = 2 } }
    env.C_Bank = { CanViewBank = function() return true end, FetchPurchasedBankTabIDs = function() return { ACCOUNT_TAB } end }
    env.containers = containers
    env.C_Container = {
        GetContainerNumSlots = function(bag) return env.containers[bag] and 4 or 0 end,
        GetContainerItemInfo = function(bag, slot)
            local e = env.containers[bag] and env.containers[bag][slot]
            if not e then return nil end
            local link = ITEMS[e[1]] and Link(e[1], e[2]) or ("|cffffffff|Hitem:" .. e[1] .. "::::::::44|h[Linen Cloth]|h|r")
            return { itemID = e[1], stackCount = 1, isBound = false, hyperlink = link }
        end,
    }
    env.C_Item = {
        GetItemInfoInstant = function(id)
            local item = ITEMS[tonumber(id)]
            if not item then return id, "Trade Goods", "Cloth", "", 0, 7, 0 end
            return id, "Armor", "Misc", item.equipLoc, 0, 4, 0
        end,
        GetItemInfo = function(itemString)
            local id = tonumber(itemString:match("item:(%d+)"))
            local item = ITEMS[id]
            if not item then return nil end
            local name = item.name .. (SUFFIX[FM.GearBonusKey(FM.GearVariant(itemString))] or "")
            return name, "|cff1eff00|H" .. itemString .. "|h[" .. name .. "]|h|r", item.quality, 40, item.minLevel
        end,
        GetItemUniquenessByID = function() return false end,
        GetItemCount = function() return 0 end,
    }
    env.C_PlayerInfo = { CanUseItem = function() return true end }
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    StubPawn(FM, env)
    local fp = {}
    for key, price in pairs(PRICES) do fp[key] = "?:1:" .. FM.Enc(price) .. ":2" end
    FM.R().last = { t = env.clock - 5 * 60, fp = fp, source = "fm", gear = {} }
    FM.TableSelectTab("upgrades")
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

local function Sorted(rows)
    local ids = {}
    for i, row in ipairs(rows) do ids[i] = row.id end
    table.sort(ids)
    return table.concat(ids, " ")
end

local function Find(rows, id)
    for _, row in ipairs(rows or {}) do if row.id == id then return row end end
    return nil
end

-- A candidate of the tab (FM.UpgradeCandidates: the AH listings and the gear you own) by id
local function Candidate(FM, id)
    return Find(FM.UpgradeCandidates(), id)
end

H.test("owned gear: never a row of the tab, in any filter combination; the AH rows' numbers stay", function()
    local FM0, env0 = Load({ [BAG] = {} })
    local before = {}
    for _, row in ipairs(Rows(FM0, env0)) do before[row.id] = row.cb end
    H.eq(Sorted(Rows(FM0, env0)), "11118: 15638: 2826:", "the AH rows")
    -- the skullcap is an upgrade, the shoulder pads are on the AH too, the dusty cloak is none, linen cloth is no gear
    local FM, env = Load({ [BAG] = { { 13129 }, { 15638, 12733 }, { 6600 }, { 2589 } } })
    H.eq(Candidate(FM, "13129::own") ~= nil, true, "the skullcap is read: a candidate")
    local s = FM.GetSettings()
    for _, only in ipairs({ true, false }) do
        for _, mode in ipairs({ "bis", "bcs", "none" }) do
            for _, set in ipairs({ true, false }) do
                s.upgradeOnly, s.upgradeSets = only, set
                -- one call per mode: a click on either box writes both (FRV-606)
                FM.UpgradesSetBestMode(mode == "none" and "bis" or mode, mode ~= "none")
                local what = "Upgrade " .. tostring(only) .. ", " .. mode .. ", Set " .. tostring(set)
                H.eq(FM.UpgradesBestMode(), mode ~= "none" and mode or nil, what .. ": the mode")
                local rows = Rows(FM, env)
                for _, row in ipairs(rows) do
                    H.eq(row.owned, nil, what .. ": not owned: " .. row.id)
                    H.eq(row.id:find(":own", 1, true), nil, what .. ": no owned id: " .. row.id)
                end
                H.eq(Sorted(rows), "11118: 15638: 2826:", what .. ": the AH rows alone")
                for id, cb in pairs(before) do H.eq(Find(rows, id).cb, cb, what .. ": " .. id .. ": the same Cost-Benefit") end
            end
        end
    end
    -- the settings of before 1.154 are gone
    H.same({ FM.DEFAULTS.upgradeOwned, FM.CHAR_SETTINGS.upgradeOwned, FM.UpgradesFilter().owned, FM.UpgradesOwnedOn }, {},
        "no Owned setting, filter or function")
end)

H.test("owned gear: scored only while Set is checked (a set bundle's free piece)", function()
    local FM, env = Load({ [BAG] = { { 13129 } } })
    Rows(FM, env)
    H.eq(Candidate(FM, "13129::own").scored, true, "Set checked (the default): scored for the bundles")
    local FM2, env2 = Load({ [BAG] = { { 13129 } } })
    FM2.GetSettings().upgradeSets = false
    Rows(FM2, env2)
    H.eq(Candidate(FM2, "13129::own").scored, nil, "Set unchecked: not even loaded")
    H.eq(FM2.UpgradesBusy() and true or false, false, "and the work is done")
    -- Set checked again: a filter, which waits for Refresh (FRV-673); then the work starts again and scores it
    FM2.GetSettings().upgradeSets = true
    Rows(FM2, env2)
    H.eq(Candidate(FM2, "13129::own").scored, nil, "checked again: not yet")
    FM2.RefreshUpgrades()
    Rows(FM2, env2)
    H.eq(Candidate(FM2, "13129::own").scored, true, "Refresh: scored")
end)

H.test("owned gear: the bank is read while open, saved as it closes and known after a relog without opening it", function()
    local containers = { [BAG] = {}, [BANK_TAB] = { { 13129 }, { 2589 } } }
    local FM, env = Load(containers)
    H.AutoRefresh(FM, true) -- Auto-refresh on: the rows follow the gear you own (FRV-673)
    H.eq(Candidate(FM, "13129::own"), nil, "the bank never opened: nothing known of it")
    env.FireEvent("BANKFRAME_OPENED")
    H.eq(Candidate(FM, "13129::own").place, "bank", "while open: in the bank")
    -- moved into the bags while the bank is open
    containers[BANK_TAB] = { [2] = { 2589 } }
    containers[BAG] = { { 13129 } }
    env.FireEvent("BAG_UPDATE_DELAYED")
    H.eq(Candidate(FM, "13129::own").place, "bags", "moved: in the bags now")
    containers[BAG] = {}
    containers[BANK_TAB] = { { 13129 } }
    env.FireEvent("BAG_UPDATE_DELAYED")
    H.eq(Candidate(FM, "13129::own").place, "bank", "and back")
    -- the bank closes: its containers are gone by then, the last reading while open is saved
    containers[BANK_TAB] = nil
    env.FireEvent("BANKFRAME_CLOSED")
    local saved = FM.R().gearBank.Tester
    H.eq(saved, FM.Stamp(env.clock) .. "|13129/", "R.gearBank: the reading while open, not an empty one")
    -- a relog two days later without opening the bank
    local db = env.ForeverMarketDB
    local FM2, env2 = Load({ [BAG] = {} }, db)
    env2.clock = env2.clock + 2 * DAY
    FM2.R().last.t = env2.clock - 5 * 60
    local cap = Candidate(FM2, "13129::own")
    H.eq(cap ~= nil and cap.place, "bank", "after the relog: still in the bank")
    H.eq(cap.live, false, "known from the saved reading: the bank is closed")
    H.eq(Find(Rows(FM2, env2), "13129::own"), nil, "and no row")
end)

H.test("owned gear: the account bank, and the nearest place for an item in two", function()
    local containers = { [BAG] = {}, [BANK_TAB] = { { 15638, 12733 } }, [ACCOUNT_TAB] = { { 13129 }, { 15638, 12733 } } }
    local FM, env = Load(containers)
    env.FireEvent("BANKFRAME_OPENED")
    env.clock = env.clock + 1
    env.Run() -- the account bank is read a second after the bank opens (scan/Characters.lua)
    H.eq(FM.R().accountGear, FM.Stamp(env.clock) .. "|13129/,15638/:1:12733", "R.accountGear: key and variant")
    H.eq(Candidate(FM, "13129::own").place, "account", "only in the account bank")
    H.eq(Candidate(FM, "15638:12733:own").place, "bank", "in the bank and the account bank: the bank")
    env.FireEvent("BANKFRAME_CLOSED")
    env.clock = env.clock + 3 * 3600
    H.eq(Candidate(FM, "13129::own").place, "account", "closed: still known in the account bank")
    -- /ffm forget drops another character's bank reading
    FM.R().gearBank.Other = FM.Stamp(env.clock) .. "|13129/"
    FM.ForgetCharacter("Other")
    H.eq(FM.R().gearBank.Other, nil, "forgotten with the character")
end)

H.test("owned gear: the buy window buys nothing of gear you own and says where it is", function()
    local FM, env = Load({ [BAG] = { { 13129 } } })
    Rows(FM, env)
    local cap = Candidate(FM, "13129::own")
    FM.ahOpen = true
    env.printed = {}
    FM.UpgradeBuyOpen(cap)
    H.eq(Plain(env.printed[#env.printed] or ""):find("Slayer's Skullcap is yours already: it is in your bags.", 1, true) ~= nil,
        true, "one chat line: " .. tostring(env.printed[#env.printed]))
    H.eq(env.ForeverMarketUpgradeBuy == nil or not env.ForeverMarketUpgradeBuy:IsShown(), true, "no buy window")
end)

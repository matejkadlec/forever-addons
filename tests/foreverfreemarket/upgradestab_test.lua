-- ForeverFreeMarket ui/Upgrades.lua, ui/table/*.lua: the marketplace's Upgrades tab (FRV-203, FRV-205). Rules:
--   * the tab sits after Farm, ten tab buttons of 84 px, 88 apart
--   * columns Item 380, Slot 100, Lvl 50, Price 150, Upgrade 110, Cost-Benefit 142 (932 px); Price always in full
--     coins, red above your gold; Lvl red above your level; Upgrade "30%" as Pawn rounds it, "<1%", "999%+" from 1000% on
--     and where nothing is worn or what is worn is worth nothing (FRV-960: never points nor "empty slot"; those two sort above
--     every %, among themselves by the points they add); Slot in the character sheet's order; the default sort is Cost-Benefit, largest first
--   * the row tooltip says why it is "999%+", the exact % and the points; when the item's data arrives while it shows it has the
--     item, Pawn's lines, ours and the hints again, each once, and it follows the row's Upgrade (FRV-961)
--   * the filter: Level your level - 5 to + 1 (1 to 60; a typed range holds until a level-up), Rarities Uncommon to
--     Legendary (saved), Slots all (saved), Spec the scale chosen (saved per character, a scale Pawn no longer shows
--     gives the first visible one)
--   * Cost-Benefit is worked out over the rows after Level and Rarities, for the chosen scale: the search (on the name
--     with its suffix), Slots, BIS and BCS change which rows show, never their numbers; another scale changes them
--     without a new Pawn pass
--   * BCS (FRV-605; "BiS" until 1.153, Best per slot until 1.78): the best deal of each slot, of the rings the two best;
--     BIS (on by default, so Load turns it off: these tests read every row) has its own tests, upgradesbest_test.lua
--   * an empty list says why (no Pawn, no scale, Pawn starting, no gear data, scoring, nothing in the range); a line
--     above the list once the snapshot is an hour old; the footer names the scale
--   * clicks: plain = AH search, Shift = the buy window at the AH (FRV-204) else the suffixed link in the chat, never
--     the sniper; Ctrl = the Dressing Room (DressUpLink), no chat line; Alt = a sticky window; right-click = Add to Favorites,
--     Ignore, Show history (and Buy this listing at the AH)
-- What the window looks like and Pawn's real numbers are the in-game test's job.

local H = require("harness")
local ItemTip = require("item_tooltip")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/Upgrades.lua", "trade/ItemSetData.lua",
    "trade/UpgradeSets.lua", "ui/Tooltip.lua", "ui/UpgradeChecks.lua", "ui/Upgrades.lua", H.MARKET_TABLE } -- Set (FRV-289) checked: none of these items is of a set

local FILES_FILTERS = {}
for i, file in ipairs(FILES) do FILES_FILTERS[i] = file end
FILES_FILTERS[#FILES_FILTERS + 1] = "ui/Filters.lua"

local MM, BM, SV = '"Classic":HUNTER2', '"Classic":HUNTER1', '"Classic":HUNTER3'
local NAMES = { [MM] = "Hunter: Marksmanship", [BM] = "Hunter: Beast Mastery", [SV] = "Hunter: Survival" }

-- The client's items: id -> { name, quality, minLevel, equipLoc }; a suffix by the variant's bonus key
local ITEMS = {
    [15638] = { name = "Formidable Shoulder Pads", quality = 2, minLevel = 40, equipLoc = "INVTYPE_SHOULDER" },
    [7542] = { name = "Champion's Greaves", quality = 2, minLevel = 40, equipLoc = "INVTYPE_FEET" },
    [11118] = { name = "Archaedic Stone", quality = 2, minLevel = 40, equipLoc = "INVTYPE_FINGER" },
    [11119] = { name = "Jungle Ring", quality = 2, minLevel = 41, equipLoc = "INVTYPE_FINGER" },
    [11120] = { name = "Band of Thorns", quality = 3, minLevel = 42, equipLoc = "INVTYPE_FINGER" },
    [2826] = { name = "Hawkeye Bow", quality = 2, minLevel = 42, equipLoc = "INVTYPE_RANGED" },
    [4000] = { name = "Ragged Cloak", quality = 0, minLevel = 41, equipLoc = "INVTYPE_CLOAK" },
    [7543] = { name = "Scorpid Robe", quality = 2, minLevel = 43, equipLoc = "INVTYPE_ROBE" },
    [13128] = { name = "High Bergg Helm", quality = 3, minLevel = 52, equipLoc = "INVTYPE_HEAD" },
}
local SUFFIX = { ["12733"] = " of Power", ["12724"] = " of the Falcon" }

-- Pawn's upgrades per item (or "id:bonus" for a variant): scale -> { pct, value }
local SCORES = {
    ["15638"] = { [MM] = { 0.30, 40 }, [BM] = { 0.12, 33 } },
    ["7542:12733"] = { [MM] = { 0.20, 20 }, [BM] = { 0.30, 26 } },
    ["7542:12724"] = { [MM] = { 0.10, 18 } },
    ["11118"] = { [MM] = { 0.40, 16.8 } },
    ["11119"] = { [MM] = { 0.25, 12 } },
    ["11120"] = { [MM] = { 0.50, 15 } },
    ["2826"] = { [MM] = { 0.18, 130 }, [BM] = { 0.05, 120 } },
    ["4000"] = { [MM] = { 0.50, 5 } },
    ["7543"] = { [MM] = { 100, 52 } }, -- an empty chest slot
    ["13128"] = { [MM] = { 0.60, 40 } },
}

-- The cheapest listing of each, in copper (the greaves per variant)
local PRICES = { ["15638"] = 5000, ["11118"] = 2800, ["11119"] = 3000, ["11120"] = 6000, ["2826"] = 110000, ["4000"] = 500,
    ["7543"] = 28900, ["13128"] = 20000 }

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

local function Scales(visible)
    local list = {}
    for _, name in ipairs({ MM, BM, SV }) do
        if visible[name] then list[#list + 1] = { Name = name, LocalizedName = NAMES[name], IsVisible = true } end
    end
    for _, name in ipairs({ MM, BM, SV }) do
        if not visible[name] then list[#list + 1] = { Name = name, LocalizedName = NAMES[name], IsVisible = false } end
    end
    return list
end

-- A stub Pawn whose item data come from SCORES, by the link's item ID and bonus key
local function StubPawn(FM, env, visible)
    local pawn = { calls = 0, scales = Scales(visible) }
    env.PawnBigUpgradeThreshold = 100
    env.PawnIsReady = function() return pawn.ready ~= false end
    env.PawnGetAllScalesEx = function() return pawn.scales end
    env.PawnGetItemData = function(link)
        pawn.calls = pawn.calls + 1
        local id = link:match("item:(%d+)")
        local bonus = FM.GearBonusKey(FM.GearVariant(link))
        local scores = SCORES[id .. ":" .. bonus] or SCORES[id]
        if not scores then return nil end
        local upgrades, values = {}, {}
        for scale, s in pairs(scores) do
            upgrades[#upgrades + 1] = { ScaleName = scale, LocalizedScaleName = NAMES[scale], PercentUpgrade = s[1],
                ExistingItemLink = s[1] < 100 and "[Worn " .. id .. "]" or nil }
            values[scale] = s[2]
        end
        return { upgrades = upgrades, values = values, CanEquip = true }
    end
    env.PawnIsItemAnUpgrade = function(item) return item.upgrades end
    env.PawnGetSingleValueFromItem = function(item, scale)
        local v = item.values[scale]
        return v and v + 1, v
    end
    env.PawnResetTooltips = function() end
    return pawn
end

local function Load(visible, filters) -- filters: with ui/Filters.lua (who has the tooltip under the pointer)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", filters and FILES_FILTERS or FILES)
    if not filters then FM.TableTip = function() end end
    FM.InitializeSavedData()
    env.UnitGUID = function() return "Player-1-00000001" end
    FM.R()
    FM.PlayerName() -- the character's record (R.charInfo) with its GUID
    FM.ItemStacks = function() return false end
    FM.IsGear = function(key) return ITEMS[tonumber(key)] ~= nil end
    FM.IsExcluded = function(key) return env.ignored and env.ignored[key] or false end
    FM.IsFavorite = function(key) return env.favorite == key end
    env.clock = FM.EPOCH + 100000 * 60
    Timers(env)
    env.level = 44
    env.UnitLevel = function() return env.level end
    env.money = 40262 -- 4g 02s 62c
    env.GetMoney = function() return env.money end
    env.GetInventoryItemID = function() return nil end
    env.C_Item = {
        GetItemInfoInstant = function(id)
            local item = ITEMS[tonumber(id)]
            if not item then return nil end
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
    }
    env.C_PlayerInfo = { CanUseItem = function() return true end }
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    local pawn = visible and StubPawn(FM, env, visible) or nil
    -- the latest snapshot, 5 minutes old: every item listed once, the greaves in two suffixes
    local fp = {}
    for key, price in pairs(PRICES) do fp[key] = "?:1:" .. FM.Enc(price) .. ":2" end
    fp["7542"] = "?:1:" .. FM.Enc(9000) .. ":2"
    FM.R().last = { t = env.clock - 5 * 60, fp = fp, source = "fm",
        gear = { ["7542"] = ":1:12733=" .. FM.Enc(9000) .. ":1:2;:1:12724=" .. FM.Enc(9500) .. ":3:2" } }
    FM.TableSelectTab("upgrades")
    FM.GetSettings().upgradeBIS = false -- every row (BIS, FRV-605, is on by default)
    return FM, env, pawn
end

-- The tab's rows once Pawn has scored them (search: as if typed into the search box)
local function Rows(FM, env, search)
    FM.TableRowsOf("upgrades")
    env.Run()
    return FM.TableRowsOf("upgrades", search)
end

local function Plain(text)
    return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", ""))
end

local function Ids(rows)
    local ids = {}
    for i, row in ipairs(rows) do ids[i] = row.id end
    return table.concat(ids, " ")
end

local function Sorted(rows)
    local ids = {}
    for i, row in ipairs(rows) do ids[i] = row.id end
    table.sort(ids)
    return table.concat(ids, " ")
end

local function CbOf(rows)
    local cb = {}
    for _, row in ipairs(rows) do cb[row.id] = row.cb end
    return cb
end

local function Cell(FM, i, row)
    return FM.UPGRADE_COLUMNS[i].text(row)
end

H.test("upgrades tab: after Farm in the group Character (FRV-25, FRV-329: the tabs at the bottom edge, tabs_test.lua)", function()
    local FM = Load({ [MM] = true })
    local ids, groups = {}, {}
    for i, t in ipairs(FM.TableTabs) do ids[t.id], groups[t.id] = i, t.group end
    H.eq(ids.upgrades, ids.farm + 1, "Upgrades comes right after Farm")
    H.same({ groups.learn, groups.farm, groups.upgrades }, { "character", "character", "character" }, "Learn, Farm, Upgrades: one group")
    local toc = assert(io.open("addons/ForeverFreeMarket/ForeverFreeMarket.toc", "r")):read("*a")
    local u, b, t = toc:find("ui\\Upgrades.lua", 1, true), toc:find("ui\\UpgradeBuy.lua", 1, true),
        toc:find("ui\\table\\Base.lua", 1, true)
    H.eq(u ~= nil and b ~= nil and t ~= nil and u < b and b < t, true,
        "ui/Upgrades.lua, then ui/UpgradeBuy.lua, before the window's files (ui/table/)")
end)

H.test("upgrades tab: the columns' widths, texts and sort values; red is out of reach", function()
    local FM, env = Load({ [MM] = true })
    local widths, titles, sum = {}, {}, 0
    for i, col in ipairs(FM.UPGRADE_COLUMNS) do
        titles[i], widths[i] = col.title, col.width
        sum = sum + col.width
    end
    H.eq(table.concat(titles, " | "), "Item | Slot | Lvl | Price | Upgrade | Cost-Benefit", "the columns")
    H.eq(table.concat(widths, " "), "380 100 50 150 110 142", "their widths")
    H.eq(sum, 932, "the table's width")
    H.same(FM.TableSortOf("upgrades").list, { { col = 6, desc = true } }, "the default sort: Cost-Benefit, largest first")
    local row = { id = "7542:12733", key = "7542", itemID = 7542, name = "Champion's Greaves of Power", quality = 2,
        minLevel = 40, equipLoc = "INVTYPE_FEET", price = 13315, n = 3, band = 2, pct = 0.30, gain = 12, cb = 71 }
    H.eq(Plain(Cell(FM, 1, row)), "Champion's Greaves of Power", "Item: the name with its suffix")
    H.eq(Cell(FM, 1, row):find("|cff1eff00", 1, true) == nil and Cell(FM, 1, row):find("|c", 1, true) ~= nil, true, "in a quality color")
    H.eq(Cell(FM, 2, row), "Feet", "Slot: the slot's name (the English one without the client's global string)")
    H.eq(Cell(FM, 3, row), "40", "Lvl")
    H.eq(Plain(Cell(FM, 4, row)), "1g 33s 15c", "Price in full coins")
    H.eq(Plain(FM.MoneyFull(6000)), "60s 00c", "under a gold: silver and copper")
    H.eq(Plain(FM.MoneyFull(45)), "45c", "copper")
    H.eq(Cell(FM, 4, row):find("FF5555", 1, true), nil, "Price: not red within your gold")
    H.eq(Cell(FM, 5, row), "30%", "Upgrade")
    H.eq(Cell(FM, 6, row), "71%", "Cost-Benefit")
    local dear = { id = "2826:", key = "2826", name = "Hawkeye Bow", quality = 2, minLevel = 46, tooHigh = true,
        equipLoc = "INVTYPE_RANGED", price = 110000, pct = 0.004, cb = 44 }
    H.eq(Cell(FM, 4, dear):find("|cFFFF5555", 1, true) == 1, true, "Price red: more than your 4g 02s 62c")
    H.eq(Cell(FM, 3, dear), "|cFFFF5555" .. "46|r", "Lvl red: above your level")
    H.eq(Cell(FM, 5, dear), "<1%", "under 1%")
    local empty = { id = "7543:", key = "7543", name = "Scorpid Robe", equipLoc = "INVTYPE_ROBE", empty = true, price = 100, cb = 5 }
    H.eq(Cell(FM, 5, empty), "999%+", "an empty slot: a percentage as every row, in the plain color (FRV-960)")
    H.eq(Cell(FM, 2, empty), "Chest", "a robe is worn on the chest")
    local sort = function(i, r) return FM.UPGRADE_COLUMNS[i].sort(r) end
    H.eq(sort(5, empty) > sort(5, row), true, "an empty slot sorts above every %")
    -- what is worn is worth nothing on the scale (FRV-884)
    local over = { id = "11118:", key = "11118", equipLoc = "INVTYPE_FINGER", empty = true, old = 0, gain = 79.94, replaces = "[Jet Loop]" }
    H.eq(Cell(FM, 5, over), "999%+", "no points, no empty slot")
    -- 1000% and more, as rounded: never "1000%"; the row tooltip has the number itself
    local function Pct(value, noUp) return { FM.UpgradePctText({ pct = value, noUp = noUp }), FM.UpgradePctText({ pct = value, noUp = noUp }, true) } end
    H.same(Pct(9.99), { "999%", "999%" }, "999%")
    H.same(Pct(9.9949), { "999%", "999%" }, "rounds to 999%")
    H.same(Pct(9.996), { "999%+", "1000%" }, "rounds to 1000%")
    H.same(Pct(123.4), { "999%+", "12340%" }, "a worn item worth almost nothing")
    H.same(Pct(12, true), { "|cFF9D9D9D999%+|r", "|cFF9D9D9D1200%|r" }, "gear that is none: grey")
    -- the real values sort, not the texts
    local huge = { id = "1:", key = "1", equipLoc = "INVTYPE_FEET", pct = 123.4, gain = 500 }
    local bigger = { id = "2:", key = "2", equipLoc = "INVTYPE_FEET", pct = 200, gain = 1 }
    empty.gain = 12.5
    H.eq(sort(5, row) < sort(5, huge) and sort(5, huge) < sort(5, bigger), true, "by the %, also above 999%+")
    H.eq(sort(5, bigger) < sort(5, empty) and sort(5, empty) < sort(5, over), true, "then those without a %, by the points they add")
    H.eq(sort(2, { equipLoc = "INVTYPE_HEAD" }) < sort(2, row) and sort(2, row) < sort(2, dear), true,
        "Slot sorts in the character sheet's order: head, feet, ranged")
    H.eq(sort(3, row), 40, "Lvl sorts by the required level")
    H.eq(sort(4, row), 13315, "Price by the price")
    H.eq(sort(6, row), 71, "Cost-Benefit by its value")
    H.eq(Plain(FM.UpgradePctText({ pct = 0.125 })), "12%", "rounded as Pawn's tooltip rounds it")
    -- a listing found gone at the AH (FRV-204): grey until the next snapshot
    FM.UpgradeMarkGone(row)
    H.eq(Cell(FM, 1, row), "|cFF9D9D9DChampion's Greaves of Power (gone)|r", "gone: the name grey")
    H.eq(Cell(FM, 4, row), "|cFF9D9D9D1g 33s 15c|r", "every cell grey")
    FM.R().last.t = FM.R().last.t + 60
    H.eq(FM.UpgradeGone(row), false, "a new snapshot: no longer marked")
end)

H.test("upgrades tab: the default filter, a typed level range until a level-up", function()
    local FM, env = Load({ [MM] = true })
    local f = FM.UpgradesFilter()
    H.same({ f.minLevel, f.maxLevel }, { 39, 45 }, "level 44: 39 to 45")
    H.same(f.quality, { [2] = true, [3] = true, [4] = true, [5] = true }, "Uncommon to Legendary")
    H.eq(f.scale, nil, "no scale chosen: Pawn's first visible one")
    H.eq(FM.GetSettings().upgradeRarities == FM.DEFAULTS.upgradeRarities, false, "the saved rarities are a copy of the default")
    H.same({ FM.UpgradesSetLevelRange("50", "30") }, { 30, 50 }, "the two the other way round are swapped")
    H.same({ FM.UpgradesLevelRange() }, { 30, 50 }, "a typed range holds")
    H.same({ FM.UpgradesSetLevelRange("", "99") }, { 30, 60 }, "an empty box keeps its value, 60 at most")
    env.level = 45
    H.same({ FM.UpgradesLevelRange() }, { 40, 46 }, "a level-up: the default again")
    env.level = 2
    H.same({ FM.UpgradesLevelRange() }, { 1, 3 }, "1 at least")
    env.level = 60
    H.same({ FM.UpgradesLevelRange() }, { 55, 60 }, "60 at most")
    -- a saved rarity that is not a table: the default again
    env.ForeverMarketDB.settings.upgradeRarities = "all"
    FM.InitializeSavedData()
    H.same(FM.UpgradesFilter().quality, { [2] = true, [3] = true, [4] = true, [5] = true }, "a broken value gets the default")
end)

H.test("upgrades tab: upgrades only, Cost-Benefit over level and rarities, the search on the suffixed name changes no number", function()
    local FM, env = Load({ [MM] = true })
    local rows = Rows(FM, env)
    H.eq(Sorted(rows), "11118: 11119: 11120: 15638: 2826: 7542:12724 7542:12733 7543:",
        "level 39 to 45, Uncommon and up: no poor cloak, no level 52 helm; one row per item and suffix")
    H.eq(rows[1].cb, 100, "sorted by Cost-Benefit, the best row first at 100%")
    for i = 2, #rows do H.eq(rows[i].cb <= rows[i - 1].cb, true, "largest first") end
    local cb = CbOf(rows)
    local found = FM.TableRowsOf("upgrades", "falcon")
    H.eq(Ids(found), "7542:12724", "the search finds the suffix")
    H.eq(found[1].name, "Champion's Greaves of the Falcon", "the name with its suffix")
    H.eq(found[1].cb, cb["7542:12724"], "the same Cost-Benefit as without the search")
    H.eq(#FM.TableRowsOf("upgrades", "greaves"), 2, "both suffixes of one item")
    FM.TableRowsOf("upgrades", "")
    -- the filter changes the numbers: another level range (gear not scored yet waits for Refresh, FRV-673), another rarity
    FM.UpgradesSetLevelRange(39, 60)
    H.eq(Sorted(Rows(FM, env)):find("13128:", 1, true), nil, "a wider range: the helm is not scored yet")
    H.eq(FM.UpgradesWaits(FM.TableUI.TAB_BY_ID.upgrades), "filters changed", "it waits for Refresh")
    FM.TableRefresh("upgrades")
    rows = Rows(FM, env)
    H.eq(Sorted(rows):find("13128:", 1, true) ~= nil, true, "a wider range lists the helm")
    local tooHigh
    for _, row in ipairs(rows) do if row.id == "13128:" then tooHigh = row.tooHigh end end
    H.eq(tooHigh, true, "above your level: kept, marked")
    FM.UpgradesSetLevelRange(39, 45)
    FM.GetSettings().upgradeRarities[2] = false
    rows = Rows(FM, env)
    H.eq(Sorted(rows), "11120:", "untick Uncommon: the green items go")
    H.eq(rows[1].cb, 100, "the one row left is the best of its list")
    -- ignored items stay out
    FM.GetSettings().upgradeRarities[2] = true
    env.ignored = { ["2826"] = true }
    H.eq(Sorted(Rows(FM, env)):find("2826:", 1, true), nil, "an ignored item is not listed")
end)

-- FRV-765: the level range goes through "Filters changed", the trigger of what you set on every tab
H.test("upgrades tab: with Filters changed ticked a wider level range is scored by itself, else it waits (FRV-765)", function()
    local HELM = "13128:"
    for _, on in ipairs({ true, false }) do
        local FM, env, pawn = Load({ [MM] = true })
        local tab, s = FM.TableUI.TAB_BY_ID.upgrades, FM.GetSettings()
        s.tablePicksLock, s.tableAutoInputs = false, on
        local shown = true
        FM.TableShown = function() return shown end
        FM.TableShows = FM.TableShown
        local what = on and "ticked: " or "not ticked: "
        -- what a draw of the table does
        local function Draw()
            FM.FollowTabInputs(tab)
            return FM.TableRowsOf("upgrades")
        end
        local function After(seconds)
            env.clock = env.clock + seconds
            env.Run()
        end
        Draw()
        env.Run()
        local calls = pawn.calls
        FM.UpgradesSetLevelRange(39, 60)
        Draw()
        After(1)
        H.same({ pawn.calls, FM.UpgradesWaits(tab) }, { calls, "filters changed" }, what .. "a second later nothing is scored")
        After(1)
        Draw()
        After(1)
        H.same({ Sorted(Draw()):find(HELM, 1, true) ~= nil, FM.UpgradesWaits(tab) }, { on, not on and "filters changed" or nil },
            what .. "two seconds later")
        -- a range whose gear is scored shows at once and asks for nothing
        calls = pawn.calls
        FM.UpgradesSetLevelRange(39, 45)
        H.eq(Sorted(Draw()):find(HELM, 1, true), nil, what .. "narrower: at once")
        After(5)
        Draw()
        After(5)
        H.eq(pawn.calls, calls, what .. "and nothing is scored")
        -- Pawn's scales are set by you too
        env.FireEvent("ADDON_LOADED", "Pawn")
        env.PawnResetTooltips()
        Draw()
        After(5)
        Draw()
        After(5)
        H.same({ pawn.calls > calls, FM.UpgradesWaits(tab) }, { on, not on and "Pawn's scales changed" or nil }, what .. "Pawn's scales")
    end
end)

H.test("upgrades tab: Slots removes rows, BCS keeps the best deal of each and two rings, the numbers stay", function()
    local FM, env = Load({ [MM] = true })
    local all = Rows(FM, env)
    local cb = CbOf(all)
    FM.GetSettings().upgradeSlots.INVTYPE_FEET = false
    FM.GetSettings().upgradeSlots.INVTYPE_RANGED = false
    FM.GetSettings().upgradeSlots.INVTYPE_RANGEDRIGHT = false
    local rows = FM.TableRowsOf("upgrades")
    H.eq(Sorted(rows), "11118: 11119: 11120: 15638: 7543:", "no feet, no ranged")
    for _, row in ipairs(rows) do H.eq(row.cb, cb[row.id], row.id .. ": Cost-Benefit unchanged") end
    H.eq(FM.UpgradeSlotsText(), "Slots: 17", "the dropdown counts the checked slots: 19 less Feet and Ranged")
    FM.GetSettings().upgradeSlots = {}
    H.eq(FM.UpgradeSlotsText(), "Slots", "all checked")
    local names = {}
    for i, group in ipairs(FM.UpgradeSlotGroups()) do names[i] = group.name end
    H.eq(table.concat(names, ", "), "Head, Neck, Shoulder, Back, Chest, Wrist, Hands, Waist, Legs, Feet, Finger, One-Hand, "
        .. "Two-Hand, Main Hand, Off Hand, Held In Off-hand, Ranged, Thrown, Relic",
        "one entry per slot name in the character sheet's order (Chest and Robe, Off Hand and Shield, Ranged's two kinds)")
    -- BCS (FRV-605): "BiS" of 1.100 to 1.153 as it was
    FM.UpgradesSetBestMode("bcs", true)
    rows = FM.TableRowsOf("upgrades")
    local rings, feet = 0, {}
    for _, row in ipairs(rows) do
        if row.equipLoc == "INVTYPE_FINGER" then rings = rings + 1 end
        if row.equipLoc == "INVTYPE_FEET" then feet[#feet + 1] = row.id end
        H.eq(row.cb, cb[row.id], row.id .. ": unchanged by BCS")
    end
    H.eq(rings, 2, "the two best rings")
    H.eq(#rows, 6, "shoulder, feet, two rings, ranged, chest")
    local best = cb["7542:12733"] >= cb["7542:12724"] and "7542:12733" or "7542:12724"
    H.eq(table.concat(feet, " "), best, "the greaves of the better deal")
    local worst
    for _, id in ipairs({ "11118:", "11119:", "11120:" }) do
        if not worst or cb[id] < cb[worst] then worst = id end
    end
    H.eq(Sorted(rows):find(worst, 1, true), nil, "the third ring goes")
    -- the best greaves found gone at the AH (FRV-204): the other suffix, still there, shows instead (review round 1)
    local other = best == "7542:12733" and "7542:12724" or "7542:12733"
    for _, row in ipairs(all) do
        if row.id == best then FM.UpgradeMarkGone(row) end
    end
    feet = {}
    for _, row in ipairs(FM.TableRowsOf("upgrades")) do
        if row.equipLoc == "INVTYPE_FEET" then feet[#feet + 1] = row.id end
    end
    H.eq(table.concat(feet, " "), other, "a gone listing never hides one you can buy")
    -- BIS (FRV-605) on the same rows: the biggest Upgrade of each slot, whatever its price; the numbers stay
    FM.UpgradesSetBestMode("bis", true)
    rows = FM.TableRowsOf("upgrades")
    for _, row in ipairs(rows) do H.eq(row.cb, cb[row.id], row.id .. ": unchanged by BIS") end
    H.eq(best, "7542:12733", "the greaves of 20% were the better deal, found gone above")
    H.eq(Sorted(rows), "11118: 11120: 15638: 2826: 7542:12724 7543:",
        "the rings of 50% and 40%, the greaves of 10% (the 20% ones are gone), the empty chest slot")
end)

-- The Slots dropdown of a filter row made now: its menu's checkboxes by name, { IsSelected, Toggle, tooltip lines }
local function SlotsMenu(FM, env)
    local create = env.CreateFrame
    env.CreateFrame = function(...)
        local frame = create(...)
        frame.SetupMenu = function(self, gen) self.gen = gen end
        return frame
    end
    -- (ui/Filters.lua is not loaded here: its number box and tooltip hook stand in, the hook keeps what shows a tip)
    FM.NumberBox = FM.NumberBox or function(parent) return env.CreateFrame("EditBox", nil, parent) end
    FM.TableTipHook = function(frame, show) frame.tipShow = show end
    local f = env.CreateFrame("Frame")
    FM.UpgradesCreateFilters(f)
    env.CreateFrame = create
    local boxes = {}
    -- the dropdown's own (Shift) tooltip, as lines
    boxes.dropdownTip = function()
        local lines = {}
        env.GameTooltip.AddLine = function(_, line) lines[#lines + 1] = line end
        f.upgradeFilters.slots.tipShow(f.upgradeFilters.slots)
        env.GameTooltip.AddLine = nil
        return lines
    end
    f.upgradeFilters.slots.gen(nil, { CreateCheckbox = function(_, text, IsSelected, Toggle)
        local box = { IsSelected = IsSelected, Toggle = Toggle }
        function box:SetTooltip(fn)
            local lines = {}
            fn({ AddLine = function(_, line) lines[#lines + 1] = line end })
            self.tip = lines
        end
        boxes[text] = box
        return box
    end })
    return boxes
end

-- FRV-358: with a thrown weapon in the ranged slot a Hunter has only Throw, while Pawn scores the weapon as an upgrade;
-- so Thrown starts unchecked for a Hunter (a menu tooltip says why), a check or uncheck is kept as the choice and wins
-- over any class's default, and every other class keeps Thrown checked by default
H.test("upgrades tab: Thrown starts unchecked for a Hunter, a choice is kept, other classes keep it (FRV-358)", function()
    ITEMS[3107] = { name = "Keen Throwing Knife", quality = 2, minLevel = 40, equipLoc = "INVTYPE_THROWN" }
    SCORES["3107"] = { [MM] = { 0.22, 30 } }
    PRICES["3107"] = 4000
    local ok, err = pcall(function()
        local FM, env = Load({ [MM] = true })
        local class = "HUNTER"
        env.UnitClass = function() return "Hunter", class, 3 end
        local rows = Rows(FM, env)
        H.eq(Sorted(rows):find("3107:", 1, true), nil, "a Hunter who never touched Slots: no thrown weapon")
        H.eq(Sorted(rows):find("2826:", 1, true) ~= nil, true, "the bow stays")
        H.eq(FM.UpgradeSlotsText(), "Slots: 18", "Slots shows that not all are checked")
        local boxes = SlotsMenu(FM, env)
        H.eq(boxes.Thrown.IsSelected(), false, "Thrown unchecked in the menu")
        H.same(boxes.Thrown.tip, { "Thrown",
            "Hunter shots need a bow, gun or crossbow; with a thrown weapon you only have Throw." }, "its tooltip says why")
        H.eq(boxes.Ranged.tip, nil, "no tooltip on the other slots")
        H.same(boxes.dropdownTip(), { "Slots", "Which slots are listed (default all but Thrown for a Hunter: Hunter shots "
            .. "need a bow, gun or crossbow; with a thrown weapon you only have Throw.) The Cost-Benefit of the rows "
            .. "that stay does not change. " .. FM.FILTER_OWN }, "the dropdown's Shift tip says it too")
        -- he checks it: kept as true, so it stays after a /reload whatever the default
        boxes.Thrown.Toggle()
        H.eq(FM.GetSettings().upgradeSlots.INVTYPE_THROWN, true, "the check is saved as a choice")
        H.eq(Sorted(FM.TableRowsOf("upgrades")):find("3107:", 1, true) ~= nil, true, "the thrown weapon is listed again")
        H.eq(FM.UpgradeSlotsText(), "Slots", "all checked")
        H.eq(SlotsMenu(FM, env).Thrown.IsSelected(), true, "still checked when the menu is built again")
        -- the same values read as a Warrior: the default is checked; an uncheck is kept as well
        FM.GetSettings().upgradeSlots = {}
        class = "WARRIOR"
        boxes = SlotsMenu(FM, env)
        H.eq(boxes.Thrown.IsSelected(), true, "a Warrior: Thrown checked by default")
        H.eq(boxes.Thrown.tip, nil, "no Hunter tooltip")
        H.same(boxes.dropdownTip(), { "Slots", "Which slots are listed (default all). The Cost-Benefit of the rows "
            .. "that stay does not change. " .. FM.FILTER_OWN }, "the dropdown's tip as before")
        H.eq(Sorted(FM.TableRowsOf("upgrades")):find("3107:", 1, true) ~= nil, true, "a Warrior sees the thrown weapon")
        boxes.Thrown.Toggle()
        H.eq(FM.GetSettings().upgradeSlots.INVTYPE_THROWN, false, "his uncheck is kept")
        H.eq(Sorted(FM.TableRowsOf("upgrades")):find("3107:", 1, true), nil, "his list has no thrown weapon")
        class = "HUNTER"
        H.eq(SlotsMenu(FM, env).Thrown.IsSelected(), false, "a Hunter reads it unchecked too")
        -- FRV-403: the Warrior checks it again, his own default: no choice is kept, so a Hunter who never touched
        -- Slots still lists no thrown weapon
        class = "WARRIOR"
        SlotsMenu(FM, env).Thrown.Toggle()
        H.eq(FM.GetSettings().upgradeSlots.INVTYPE_THROWN, nil, "his re-check is his default: nothing is saved")
        H.eq(SlotsMenu(FM, env).Thrown.IsSelected(), true, "checked for him")
        class = "HUNTER"
        H.eq(SlotsMenu(FM, env).Thrown.IsSelected(), false, "a Hunter who never touched Slots: unchecked")
        H.eq(Sorted(FM.TableRowsOf("upgrades")):find("3107:", 1, true), nil, "and no thrown weapon")
        -- the same for a Hunter: his check is kept, his uncheck of it is his default again
        SlotsMenu(FM, env).Thrown.Toggle()
        H.eq(FM.GetSettings().upgradeSlots.INVTYPE_THROWN, true, "a Hunter's check is kept")
        class = "WARRIOR"
        H.eq(SlotsMenu(FM, env).Thrown.IsSelected(), true, "a Warrior reads it checked")
        class = "HUNTER"
        SlotsMenu(FM, env).Thrown.Toggle()
        H.eq(FM.GetSettings().upgradeSlots.INVTYPE_THROWN, nil, "unchecked again: his default, nothing is saved")
        -- any other slot: an uncheck is kept, a check again is the default of every class
        boxes = SlotsMenu(FM, env)
        boxes.Head.Toggle()
        H.eq(FM.GetSettings().upgradeSlots.INVTYPE_HEAD, false, "Head unchecked: kept")
        SlotsMenu(FM, env).Head.Toggle()
        H.eq(FM.GetSettings().upgradeSlots.INVTYPE_HEAD, nil, "checked again: nothing is saved")
        -- a class that cannot be read: every slot checked, as before
        FM.GetSettings().upgradeSlots = {}
        env.UnitClass = nil
        H.eq(FM.UpgradeSlotsText(), "Slots", "no class: all checked")
    end)
    ITEMS[3107], SCORES["3107"], PRICES["3107"] = nil, nil, nil
    if not ok then error(err, 0) end
end)

H.test("upgrades tab: the Spec dropdown switches Pawn's scale without a new pass, saved per character", function()
    local FM, env, pawn = Load({ [MM] = true, [BM] = true, [SV] = true })
    local scales = {}
    for i, s in ipairs(FM.UpgradeScales()) do scales[i] = s.localized end
    H.eq(table.concat(scales, ", "), "Hunter: Marksmanship, Hunter: Beast Mastery, Hunter: Survival", "Pawn's scales in its order")
    H.eq(FM.UpgradesSpecShown(), true, "shown with three scales")
    local rows = Rows(FM, env)
    H.eq(#rows, 8, "Marksmanship: eight upgrades")
    local calls = pawn.calls
    FM.UpgradeSetScale(BM)
    rows = FM.TableRowsOf("upgrades")
    H.eq(Sorted(rows), "15638: 2826: 7542:12733", "Beast Mastery: its own upgrades")
    local pct = {}
    for _, row in ipairs(rows) do pct[row.id] = row.pct end
    H.same(pct, { ["15638:"] = 0.12, ["2826:"] = 0.05, ["7542:12733"] = 0.30 }, "with Beast Mastery's %")
    H.eq(rows[1].cb, 100, "Cost-Benefit worked out again for that scale")
    H.eq(pawn.calls, calls, "no new Pawn pass")
    H.eq(FM.UpgradesBusy(), false, "nothing to score")
    H.eq(FM.R().charInfo[FM.PlayerName()].upgradeScale, BM, "saved in the character's own record")
    H.eq(FM.GetSettings().upgradeScale, nil, "not in the account-wide settings")
    H.eq(FM.UpgradesFooterNote(), "  ·  scored with Pawn's scale Hunter: Beast Mastery", "the footer names it")
    local lines = {}
    FM.UpgradeTooltipLines({ AddLine = function(_, text) lines[#lines + 1] = Plain(text) end }, rows[1], false)
    local scored
    for _, l in ipairs(lines) do if l:find("^Scored with") then scored = l end end
    H.eq(scored, nil, "the row tooltip leaves it to the Pawn dropdown and the footer (FRV-551)")
    -- Pawn no longer shows the saved scale: the first visible one
    pawn.scales = Scales({ [MM] = true, [SV] = true })
    H.eq(FM.UpgradeScaleChoice(), BM, "the choice stays saved")
    H.eq((FM.UpgradeScale(FM.UpgradeScaleChoice())), MM, "but the first visible scale scores")
    pawn.scales = Scales({ [MM] = true })
    H.eq(FM.UpgradesSpecShown(), false, "one scale: no dropdown")
end)

H.test("upgrades tab: an empty list says why, the age line, the footer", function()
    local FM, env = Load(nil)
    H.eq(FM.UpgradesEmptyText():find("^Upgrades needs the Pawn AddOn") ~= nil, true, "no Pawn")
    H.eq(#FM.TableRowsOf("upgrades"), 0, "no rows without Pawn")
    -- without a scale the footer names none (FRV-422: it read "scored with Pawn's scale nopawn")
    H.eq(FM.UpgradesFooterNote(), "", "no Pawn: no scale in the footer")
    H.eq(Plain(FM.TableFooterText(0, "upgrades")):find("scale", 1, true), nil, "the footer line names none")
    local pawn = StubPawn(FM, env, {})
    H.eq(FM.UpgradesEmptyText(), "Pawn shows no scale for this character: open Pawn (/pawn) and tick the scale of your spec.", "no scale")
    H.eq(FM.UpgradesFooterNote(), "", "no scale: none in the footer")
    pawn.ready = false
    H.eq(FM.UpgradesEmptyText(), "Waiting for Pawn to start...", "Pawn not ready yet")
    H.eq(FM.UpgradesFooterNote(), "", "Pawn not ready: none in the footer")
    pawn.ready, pawn.scales = true, Scales({ [MM] = true })
    H.eq(FM.UpgradesFooterNote(), "  ·  scored with Pawn's scale Hunter: Marksmanship", "a scale: the footer names it")
    local last = FM.R().last
    FM.R().last = { t = last.t, fp = last.fp }
    H.eq(FM.UpgradesEmptyText(), "No gear data yet: run a deep scan at the Auction House (the \"FFM: scan\" button).", "no gear data")
    FM.R().last = last
    FM.TableRowsOf("upgrades")
    H.eq(FM.UpgradesBusy(), true, "scoring")
    H.eq(FM.UpgradesEmptyText():find("^Scoring gear with Pawn%.%.%. %d+ / 10$") ~= nil, true, "scoring, with the progress")
    env.Run()
    FM.UpgradesSetLevelRange(1, 2)
    FM.RefreshUpgrades()
    FM.TableRowsOf("upgrades")
    env.Run()
    H.eq(FM.UpgradesEmptyText(), "No upgrades in this level range and these rarities right now.", "nothing in the range")
    -- the age line from an hour on
    H.eq(FM.UpgradesStaleText(), nil, "5 minutes old: none")
    env.clock = FM.R().last.t + 3 * 3600 + 12 * 60
    H.eq(Plain(FM.UpgradesStaleText()), "Listings from a snapshot 3h 12m old: some are sold by now. A deep scan at the Auction House brings fresh ones.",
        "3h 12m old")
    -- the footer: the count of upgrades, the scale, the Shift hint
    H.eq(Plain(FM.TableFooterText(214, "upgrades")), "1-22 of 214 upgrades  ·  scored with Pawn's scale Hunter: Marksmanship"
        .. "  ·  hold Shift over a button, box or dropdown for its tip", "the footer, never cut short (FRV-27)")
end)

H.test("upgrades tab: a scoring that runs 0.2 s dims the list under the shared loader (FRV-293, FRV-406)", function()
    local FM, env = Load({ [MM] = true })
    H.eq(FM.UpgradesProgressText(1234, 56789), "Scoring gear with Pawn... 1,234 / 56,789", "the text, thousands separated")
    local loading = FM.UpgradesLoading
    FM.UpgradesLoading = function() return true end
    H.eq(FM.UpgradesProgressText(1234, 56789), "Waiting for the game's item data... 1,234 / 56,789", "only item data is missing (FRV-572)")
    FM.UpgradesLoading = loading
    H.eq(FM.UpgradesOverlayDue(), false, "no scoring: no overlay")
    FM.TableRowsOf("upgrades")
    H.eq(FM.UpgradesBusy(), true, "scoring")
    local f = env.CreateFrame()
    local tab = FM.TableUI.TAB_BY_ID.upgrades
    FM.TableShowBusy(f, tab)
    local o = f.busyOverlay
    H.eq(o:IsShown(), false, "just started: nothing over the list")
    H.eq(FM.UpgradesEmptyText():find("^Scoring gear with Pawn%.%.%. %d+ / 10$") ~= nil, true, "the empty list's line until then")
    env.clock = env.clock + 0.1
    o.driver.scripts.OnUpdate(o.driver, 1)
    H.same({ FM.UpgradesOverlayDue(), o:IsShown() }, { false, false }, "0.1 s: not yet")
    env.clock = env.clock + 0.15
    H.same({ FM.UpgradesOverlayDue(), FM.TableBusyDue("upgrades") }, { true, true }, "0.25 s: due")
    o.driver.scripts.OnUpdate(o.driver, 1)
    H.eq(o:IsShown(), true, "the overlay shows")
    H.eq(o.text:GetText():find("^Scoring gear with Pawn%.%.%. %d+ / 10$") ~= nil, true, "the bar's text with the progress")
    H.eq(FM.UpgradesEmptyText(), "", "the empty list's line gives way to it")
    -- the bar: 40% of the list's width, its center a third of the list's height down (the header's top -66 to the last
    -- row's bottom -574: 508 high)
    local edge = {}
    function o.edge:SetWidth(w) edge.width = w end
    function o.edge:SetPoint(...) edge.point = { ... } end
    FM.TableShowBusy(f, tab)
    H.same({ edge.width, edge.point[1], edge.point[2] == o, edge.point[3], edge.point[4], edge.point[5] },
        { 372, "CENTER", true, "TOP", 0, -169 }, "the bar's width and place")
    H.eq(o.driver:IsShown(), true, "the driver follows the scoring while the tab shows")
    FM.TableShowBusy(f, nil)
    H.same({ o:IsShown(), o.driver:IsShown() }, { false, false }, "the Profit graph: hidden, the driver resting")
    FM.TableShowBusy(f, FM.TableUI.TAB_BY_ID.sell)
    H.eq(o:IsShown(), false, "Sell: nothing of Pawn's covers it")
    FM.TableShowBusy(f, tab)
    H.eq(o:IsShown(), true, "back on Upgrades while it scores: shown")
    env.Run()
    H.eq(FM.UpgradesBusy(), false, "done")
    o.driver.scripts.OnUpdate(o.driver, 1)
    H.eq(o:IsShown(), false, "the scoring done: gone")
    -- a scoring that ends within 0.2 s never shows it
    FM.UpgradesSetLevelRange(1, 60)
    FM.TableRowsOf("upgrades")
    H.eq(FM.UpgradesBusy(), false, "another range alone starts nothing (FRV-673)")
    FM.TableRefresh("upgrades")
    FM.TableRowsOf("upgrades")
    H.eq(FM.UpgradesBusy(), true, "Refresh: scoring again")
    env.clock = env.clock + 0.1
    env.Run()
    o.driver.scripts.OnUpdate(o.driver, 1)
    H.same({ FM.UpgradesBusy(), o:IsShown() }, { false, false }, "a short scoring: nothing")
end)

-- FRV-1208
H.test("upgrades tab: Cancel stops the scoring, the rows scored stay, Refresh scores the rest", function()
    local FM, env = Load({ [MM] = true })
    local tab = FM.TableUI.TAB_BY_ID.upgrades
    H.eq(FM.CancelUpgrades(), false, "nothing to stop")
    local FM2, env2 = Load({ [MM] = true })
    local all = Sorted(Rows(FM2, env2))
    FM.TableRowsOf("upgrades")
    H.eq(FM.UpgradesBusy(), true, "scoring")
    H.eq(FM.TableBusyOf("upgrades").Cancel(), true, "stopped")
    local done, total = FM.UpgradesProgress()
    H.eq(done < total, true, "in the middle: " .. done .. " of " .. total)
    H.same({ FM.UpgradesBusy(), FM.TableBusyOf("upgrades") }, { false, nil }, "nothing runs, no loader")
    for _ = 1, 3 do
        FM.TableRowsOf("upgrades")
        env.clock = env.clock + 30
        env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 1)
        env.Run()
    end
    H.eq(FM.UpgradesBusy(), false, "neither its tick nor changed gear starts it again")
    H.eq(FM.UpgradesFooterNote():find("scoring stopped at " .. done .. " of " .. total, 1, true) ~= nil, true, "the footer: " .. FM.UpgradesFooterNote())
    H.eq(FM.TableEmptyText("upgrades", 0), "The scoring was stopped at " .. done .. " of " .. total .. ": click Refresh.", "an empty list")
    local waits = FM.TabWaits(tab)
    H.eq(waits ~= nil, true, "Refresh glows")
    H.eq(FM.CancelText(tab, waits):find("^You cancelled the scoring") ~= nil, true, "and says why: " .. FM.CancelText(tab, waits))
    H.eq(FM.TimingLast("upgrades") == nil or FM.TimingLast("upgrades").flags:find("z", 1, true) ~= nil, true, "its record")
    FM.TableRefresh("upgrades")
    H.eq(Sorted(Rows(FM, env)), all, "Refresh: every row")
    H.same({ FM.UpgradesStopped(), FM.TabWaits(tab), FM.UpgradesFooterNote():find("stopped") }, { false, nil, nil }, "nothing waits")
end)

-- FRV-1208: every draw reads what you set (FM.FollowTabInputs), with "Filters changed" ticked
H.test("upgrades tab: after a Cancel gear, a level and a filter set before it wait, one set after it scores again", function()
    for _, case in ipairs({ "gear", "level", "typed level", "before", "after", "typed after", "scales" }) do
        local FM, env, pawn = Load({ [MM] = true })
        local tab, s = FM.TableUI.TAB_BY_ID.upgrades, FM.GetSettings()
        s.tablePicksLock, s.tableAutoInputs = false, true
        FM.TableShown = function() return true end
        FM.TableShows = FM.TableShown
        env.FireEvent("ADDON_LOADED", "Pawn")
        local function Draw()
            FM.FollowTabInputs(tab)
            FM.TableRowsOf("upgrades")
        end
        if case == "typed level" then FM.UpgradesSetLevelRange(39, 60) end
        Draw()
        H.eq(FM.UpgradesBusy(), true, case .. ": scoring")
        if case == "before" then
            FM.UpgradesSetLevelRange(39, 60)
            Draw()
        end
        H.eq(FM.TableBusyOf("upgrades").Cancel(), true, case .. ": stopped")
        local calls = pawn.calls
        if case == "gear" then env.FireEvent("PLAYER_EQUIPMENT_CHANGED", 1) end
        if case == "level" or case == "typed level" then
            env.FireEvent("PLAYER_LEVEL_UP", 45)
            Draw()
            env.level = 45
        end
        if case == "after" then s.upgradeSets = false end
        if case == "typed after" then FM.UpgradesSetLevelRange(39, 60) end
        if case == "scales" then env.PawnResetTooltips() end
        for _ = 1, 5 do
            Draw()
            env.clock = env.clock + 5
            env.Run()
        end
        local again = case == "after" or case == "typed after" or case == "scales"
        H.same({ pawn.calls > calls, FM.UpgradesStopped() }, { again, not again }, case)
        FM.TableRefresh("upgrades")
        Draw()
        env.Run()
        Draw()
        H.same({ FM.UpgradesStopped(), FM.TabWaits(tab) }, { false, nil }, case .. ": Refresh scores everything")
    end
end)

-- FRV-1208: the change of a scale is not lost when a newer snapshot ends the hold before a draw saw it
H.test("upgrades tab: after a Cancel Pawn's scales changed on another tab score every row again, also with a newer snapshot", function()
    for _, scales in ipairs({ true, false }) do
        local FM, env, pawn = Load({ [MM] = true })
        local tab, s = FM.TableUI.TAB_BY_ID.upgrades, FM.GetSettings()
        s.tablePicksLock, s.tableAutoInputs, s.tableAutoScan = false, true, true
        FM.TableShown = function() return true end
        FM.TableShows = FM.TableShown
        env.FireEvent("ADDON_LOADED", "Pawn")
        local function Draws()
            for _ = 1, 5 do
                FM.FollowTabInputs(tab)
                FM.TableRowsOf("upgrades")
                env.clock = env.clock + 5
                env.Run()
            end
        end
        Draws()
        local all = pawn.calls
        FM.UpgradesSetLevelRange(1, 60)
        FM.TableRefresh("upgrades")
        FM.FollowTabInputs(tab)
        FM.TableRowsOf("upgrades")
        H.eq(FM.TableBusyOf("upgrades").Cancel(), true, "stopped with rows scored before")
        FM.FollowTabInputs(tab)
        if scales then env.PawnResetTooltips() end
        local last = FM.R().last
        FM.R().last = { t = last.t + 60, fp = last.fp, source = "fm", gear = last.gear }
        local calls = pawn.calls
        Draws()
        H.same({ pawn.calls - calls > all, FM.UpgradesStopped(), FM.TabWaits(tab) }, { scales, false, nil },
            scales and "a changed scale: every row again" or "none changed: only what was not scored")
    end
end)

H.test("upgrades tab: the row tooltip's lines and hints, the worn item with Shift", function()
    local FM, env = Load({ [MM] = true })
    local rows = Rows(FM, env)
    local greaves
    for _, row in ipairs(rows) do if row.id == "7542:12724" then greaves = row end end
    local lines = {}
    local rec = { AddLine = function(_, text) lines[#lines + 1] = Plain(text) end }
    FM.UpgradeTooltipLines(rec, greaves, true)
    H.eq(lines[1], "Champion's Greaves of the Falcon", "a sticky window: the name first")
    -- FRV-551: no Price, Scored with or Cost-Benefit number, the columns and the Pawn dropdown show them
    H.eq(lines[3], "Upgrade:  10% over [Worn 7542]", "the % and what it replaces")
    H.eq(lines[4], "1.6 Pawn points for 95s 00c", "what the Cost-Benefit is made of")
    H.eq(lines[5], "Time left when scanned:  Long (2 to 12 hours), 5m ago", "the time band and the snapshot's age")
    H.eq(#lines, 5, "nothing else for a row of your level")
    local helm = { id = "13128:", key = "13128", itemID = 13128, name = "High Bergg Helm", quality = 3, minLevel = 52,
        tooHigh = true, price = 20000, n = 1, band = 3, empty = true, gain = 40, cb = 20 }
    lines = {}
    FM.UpgradeTooltipLines(rec, helm, false)
    H.eq(lines[2], "Upgrade:  fills an empty slot", "an empty slot, no Price line")
    H.eq(lines[3], "40.0 Pawn points for 2g 00s 00c", "how many points it adds")
    H.eq(lines[#lines], "Requires level 52", "red: above your level")
    helm.old, helm.replaces = 0, "[Worn Cap]"
    lines = {}
    FM.UpgradeTooltipLines(rec, helm, false)
    H.eq(lines[2], "Upgrade:  better than [Worn Cap], worth nothing for your spec", "worn gear worth nothing (FRV-884)")
    helm.cb = nil
    lines = {}
    FM.UpgradeTooltipLines(rec, helm, false)
    H.eq(lines[3], "40.0 Pawn points", "the points also without a Cost-Benefit (FRV-960)")
    helm.empty, helm.old, helm.pct = nil, 0.5, 80
    lines = {}
    FM.UpgradeTooltipLines(rec, helm, false)
    H.same({ lines[2], lines[3] }, { "Upgrade:  8000% over [Worn Cap]", "40.0 Pawn points" }, "999%+ in the column: the exact % here")
    -- the hover tooltip: the item's own tooltip, the lines, the hints; the worn item beside it while Shift is held
    local hyperlink, compared, hints = nil, 0, {}
    env.GameTooltip = setmetatable({
        SetHyperlink = function(_, link) hyperlink = link end,
        AddLine = function(_, text) hints[#hints + 1] = Plain(text) end,
    }, { __index = function() return function() end end })
    env.GameTooltip_ShowCompareItem = function() compared = compared + 1 end
    env.IsShiftKeyDown = function() return false end
    FM.TableRowHints(greaves)
    H.eq(table.concat(hints, " | ", #hints - 5), "LMB: buy it on the Buying tab | Shift+LMB: link to chat | Ctrl+LMB: try it on | "
        .. "Ctrl+Alt+LMB: make this tooltip sticky | MMB: price history | RMB for more options", "the hints away from the AH")
    hints = {}
    FM.ahOpen = true
    FM.UpgradeBuyOpen = function() end
    FM.TableRowHints(greaves)
    H.eq(hints[3], "Shift+LMB: find this listing and buy it", "at the AH: the buy window (FRV-204)")
    FM.UpgradeRowTooltip({}, greaves, nil)
    H.eq(hyperlink, greaves.link, "the item's own tooltip, with its suffix")
    H.eq(compared, 0, "without Shift: no comparison")
    env.IsShiftKeyDown = function() return true end
    FM.UpgradeRowTooltip({}, greaves, nil)
    H.eq(compared, 1, "with Shift: the worn item beside it")
end)

-- The pointer rests on a row while the client builds its tooltip again (FRV-961); w.button, w.Lines()
local function Hovering(shift, filters)
    local FM, env = Load({ [MM] = true }, filters)
    local w = { FM = FM, env = env, pawn = true, shift = shift }
    ItemTip.Install(env, w)
    env.IsShiftKeyDown = function() return w.shift end
    env.FireEvent("PLAYER_LOGIN")
    for _, row in ipairs(Rows(FM, env)) do if row.id == "7542:12724" then w.row = row end end
    w.button = env.CreateFrame("Button")
    w.button.row = w.row
    FM.TableUI.ShowRowTooltip(w.button)
    return w
end

H.test("upgrades tab: the item's data arrives while a row's tooltip shows: the item, Pawn's lines, ours and the hints, each once (FRV-961)", function()
    for _, shift in ipairs({ false, true }) do
        local w = Hovering(shift)
        local before, compared = table.concat(w.tip.lines, "\n", 2), w.compared
        H.eq(w.tip.lines[1], "(item)", "the item first")
        H.eq(compared, shift and 1 or 0, "the worn item beside it only with Shift")
        for times = 1, 2 do
            w.env.GameTooltip:RefreshData()
            H.same({ w.tip.lines[1], table.concat(w.tip.lines, "\n", 2) }, { "(the item's data)", before }, "all of it again, " .. times)
            H.eq(w.compared, compared + (shift and times or 0), "the worn item again")
        end
        for _, text in ipairs({ "Pawn: SetHyperlink", "Upgrade:  10% over [Worn 7542]", "1.6 Pawn points", "Time left when scanned",
            shift and "RMB for more options" or "Hold Shift to show details" }) do
            H.eq(ItemTip.Count(w, text), 1, text)
        end
        H.eq(ItemTip.Count(w, shift and "Hold Shift" or "RMB"), 0, "the line about Shift or the clicks, never both (FRV-948)")
        H.eq(w.asked, 1, "the client is not asked for the item again: nothing that could go on for ever")
        -- the pointer went on to another frame
        w.env.GameTooltip:SetOwner(w.env.CreateFrame("Button"), "ANCHOR_RIGHT")
        w.env.GameTooltip:SetHyperlink("item:1")
        w.env.GameTooltip:RefreshData()
        H.eq(#w.tip.lines, 1, "another tooltip gets none of it")
    end
end)

H.test("upgrades tab: an item the client hides the tooltip of: our lines with its name", function()
    local w = Hovering(false)
    w.unknown = "hides"
    w.FM.TableUI.ShowRowTooltip(w.button)
    H.same({ w.tip.shown, w.tip.lines[1], w.tip.owner == w.button }, { true, "Champion's Greaves of the Falcon", true }, "shown again")
end)

H.test("upgrades tab: the tooltip's Upgrade follows the row's while the pointer rests on it (FRV-961)", function()
    local w = Hovering(false)
    local Follow = w.FM.TableUI.RowTipFollow
    Follow()
    H.eq(w.asked, 1, "the same number: not drawn again")
    w.row.pct = 0.42 -- another scale, other gear worn: the same row with new numbers
    Follow()
    H.same({ ItemTip.Count(w, "Upgrade:  42% over"), ItemTip.Count(w, "10%"), w.asked }, { 1, 0, 2 }, "the column's number")
    Follow()
    H.eq(w.asked, 2, "once")
    -- another row under the pointer by now: the tooltip is still the first item's
    local other = {}
    for k, v in pairs(w.row) do other[k] = v end
    other.id, other.pct = "x", 0.5
    w.button.row = other
    Follow()
    H.eq(w.asked, 2, "another item's row")
    w.env.GameTooltip:RefreshData()
    H.eq(ItemTip.Count(w, "Upgrade:  42% over"), 1, "and its data arriving brings its own lines")
    w.button.row = w.row
    w.row.pct = 0.6
    w.env.GameTooltip:Hide()
    Follow()
    H.eq(w.tip.shown, nil, "the pointer left: nothing shows")
    -- Shift pressed with the pointer elsewhere forgets the row; the next drawing of the list has none to follow
    w.button.IsMouseMotionFocus = function() return false end
    w.env.FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
    Follow()
    H.eq(w.tip.shown, nil, "no row under the pointer: nothing to follow")
end)

H.test("upgrades tab: a row frame the list keeps gets a new row: its tooltip follows, and Shift finds the row (FRV-1219)", function()
    local w = Hovering(false, true)
    local T, tip = w.FM.TableUI, w.env.GameTooltip
    local box = { ForEachFrame = function(_, fn) fn(w.button) end } -- the list, with the row under the pointer
    w.FM.TableTip(w.button, T.ShowRowTooltip, "hover")
    w.button.IsMouseMotionFocus, w.button.IsVisible = function() return true end, function() return true end
    w.button.scripts.OnEnter(w.button)
    local asked = w.asked
    local function NewRow(price) -- as a redraw gives it: another table of the same item
        local row = {}
        for k, v in pairs(w.button.row) do row[k] = v end
        row.price, row.minLevel, row.tooHigh = price, 60, true
        w.button.row = row
        T.ListTipFollow(box)
    end
    NewRow(12345)
    H.same({ w.asked, ItemTip.Count(w, "Requires level 60") }, { asked + 1, 1 }, "the same Upgrade: the tooltip has the new row's lines")
    w.shift = true
    w.env.FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
    H.eq(ItemTip.Count(w, "RMB for more options"), 1, "Shift draws it in full")
    -- no tooltip shows (row tooltips off): none comes, but the row is remembered for Shift
    tip:Hide()
    asked = w.asked
    NewRow(23456)
    H.same({ w.asked, tip:IsShown() or false }, { asked, false }, "nothing shown: nothing drawn")
    w.env.FireEvent("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
    H.eq(w.asked, asked + 1, "Shift finds the new row")
    -- the row's own parts with a tooltip: the Amount, the status icon, the ban icon
    for _, name in ipairs({ "amountHit", "status", "cancel" }) do
        local part, text = w.env.CreateFrame("Frame"), "A"
        w.button[name] = part
        w.FM.TableTip(part, function(self)
            tip:SetOwner(self, "ANCHOR_RIGHT")
            tip:AddLine(name .. " " .. text)
            tip:Show()
        end, "hover")
        part.scripts.OnEnter(part)
        text = "B"
        T.ListTipFollow(box)
        H.same({ ItemTip.Count(w, name .. " B"), ItemTip.Count(w, name .. " A") }, { 1, 0 }, name)
    end
end)

H.test("upgrades tab: the frame last hovered becomes a heading of another tab, then a row again: the next drawing has none to follow (FRV-1289)", function()
    local w = Hovering(false, true)
    local T, row = w.FM.TableUI, w.button.row
    local box = { ForEachFrame = function(_, fn) fn(w.button) end }
    w.FM.TableTip(w.button, T.ShowRowTooltip, "hover")
    w.button.scripts.OnEnter(w.button)
    H.eq(T.rowHover.upgrade ~= nil, true, "the row's Upgrade is remembered")
    w.button.scripts.OnLeave(w.button)
    w.button.row = nil
    T.ListTipFollow(box)
    w.button.row = row
    T.RowTipFollow()
    H.eq(w.tip.shown, nil, "nothing shows, and no error")
end)

H.test("upgrades tab: clicks: the Buy tab, link, buy window, Dressing Room, sticky window, menu; never the sniper", function()
    local FM, env = Load({ [MM] = true })
    local rows = Rows(FM, env)
    local row
    for _, r in ipairs(rows) do if r.id == "7542:12733" then row = r end end
    local log = {}
    env.ChatEdit_InsertLink = function(link) log[#log + 1] = "chat " .. link end
    env.DressUpLink = function(link) log[#log + 1] = "dress " .. link return true end
    FM.BuyShowSelection = function(title, keys)
        local parts = {}
        for i, k in ipairs(keys) do parts[i] = k.key .. ":" .. tostring(k.bonus) .. " x" .. tostring(k.need) end
        log[#log + 1] = "buy tab " .. title .. ": " .. table.concat(parts, ",")
        return true
    end
    FM.UpgradeBuyOpen = function(r) log[#log + 1] = "buy " .. r.id end
    FM.SnipeFromTable = function() log[#log + 1] = "snipe" end
    FM.SnipeFromPlan = function() log[#log + 1] = "snipe plan" end
    FM.StickyOpen = function(id, tabId, label, lines) log[#log + 1] = "sticky " .. id .. " " .. tabId .. " " .. label .. " " .. Plain(lines[1].text) end
    local shift, ctrl, alt = false, false, false
    env.IsShiftKeyDown = function() return shift end
    env.IsControlKeyDown = function() return ctrl end
    env.IsAltKeyDown = function() return alt end
    local function Click(button)
        log = {}
        FM.TableRowClick({ row = row }, button or "LeftButton")
        return table.concat(log, "; ")
    end
    FM.ahOpen = false
    shift = true
    H.eq(Click(), "chat " .. row.link, "Shift+click away from the AH: the suffixed item's link in the chat")
    FM.ahOpen = true
    H.eq(Click(), "buy 7542:12733", "Shift+click at the AH: the buy window, not the sniper")
    H.eq(Click("RightButton"):find("snipe", 1, true), nil, "Shift+right-click: no sniper either")
    H.eq(FM.TableSnipeTargets(row), nil, "nothing to snipe")
    shift, ctrl = false, true
    H.eq(Click(), "dress " .. row.link, "Ctrl+click: the Dressing Room, no chat line")
    env.DressUpLink = nil
    H.eq(Click(), "", "without DressUpLink: nothing")
    alt = true
    H.eq(Click(), "sticky 7542:12733 upgrades Upgrades Champion's Greaves of Power", "Ctrl+Alt+click: a sticky window of the row")
    H.eq(FM.StickyContent("upgrades", "7542:12733") ~= nil, true, "the sticky window finds its row again")
    ctrl = false
    H.eq(Click(), "", "Alt+click: nothing on Upgrades (FRV-709)")
    alt = false
    H.eq(Click(), "buy tab Champion's Greaves of Power: 7542:12733 x1", "a click: one of the row's variant on the Buy tab (FRV-503)")
    FM.BuyShowSelection = nil -- (the menu below: without the Buy tab's file)
    -- the menu
    local entries = {}
    env.MenuUtil = { CreateContextMenu = function(owner, generate)
        local root = { CreateTitle = function(_, text) entries[#entries + 1] = "title " .. text end }
        function root:CreateButton(label)
            entries[#entries + 1] = label
            return { SetEnabled = function() end, SetTooltip = function() end }
        end
        generate(owner, root)
    end }
    FM.TrackTarget = function() return { npc = "Some Vendor" } end
    FM.ShowPriceGraph = function() end
    FM.SetFavorite, FM.SetExcluded = function() end, function() end
    Click("RightButton")
    H.eq(table.concat(entries, " | "), "title Champion's Greaves of Power | Buy this listing | Add to Favorites | Ignore this item | Show price history | Link item to chat",
        "at the AH: Buy this listing first; no Snipe, no Track")
    entries = {}
    FM.ahOpen = false
    Click("RightButton")
    H.eq(table.concat(entries, " | "), "title Champion's Greaves of Power | Add to Favorites | Ignore this item | Show price history | Link item to chat",
        "away from the AH")
end)

H.test("upgrades tab: /ffm upgrades opens the marketplace on the tab", function()
    local FM = Load({ [MM] = true })
    H.eq(FM.TableSortOf("upgrades") ~= nil, true, "the tab exists")
    -- the command (core/SlashCommands.lua, a handler per word since FRV-448) and its help line (FM.HELP_LINES, FRV-255)
    local S, env = H.LoadAddon("addons/ForeverFreeMarket", { "core/Core.lua", "core/SlashCommands.lua" })
    local opened
    S.OpenTable = function(id) opened = id end
    S.RegisterSlashCommands()
    env.SlashCmdList.FOREVERFREEMARKET("upgrades")
    H.eq(opened, "upgrades", "the command")
    local line
    for _, l in ipairs(S.HELP_LINES) do
        if l[1] == "upgrades" then line = l end
    end
    H.eq(line ~= nil, true, "its help line")
end)

-- FRV-244: the Upgrade checkbox. Rules: checked (the default) the tab lists only Pawn's upgrades for the chosen spec, as
-- until 1.78; unchecked also the wearable gear inside Level, Rarities and Slots that is no upgrade, its Upgrade its % in
-- grey against what it would replace (the worn item's Pawn value; a ring or a one-hander against the weaker of the two,
-- the two-hander a one-hander or an off-hand item would replace), no Cost-Benefit and not in the typical price, so
-- checking or unchecking changes no number of the upgrade rows; BIS and BCS pick among the upgrades, the others stay
-- listed
H.test("upgrades tab: Upgrade checked lists only upgrades, unchecked also the gear that is none, in grey (FRV-244)", function()
    ITEMS[7544] = { name = "Worn Leggings", quality = 2, minLevel = 41, equipLoc = "INVTYPE_LEGS" }
    local FM, env = Load({ [MM] = true })
    FM.R().last.fp["7544"] = "?:1:" .. FM.Enc(4000) .. ":2"
    local base = env.PawnGetItemData
    -- Pawn calls the leggings no upgrade (no entry); their value is 30 on Marksmanship, the worn ones' 40
    env.PawnGetItemData = function(link)
        if link:match("item:7544") then return { values = { [MM] = 30 }, CanEquip = true } end
        if link == "[Worn legs]" then return { values = { [MM] = 40 } } end
        return base(link)
    end
    env.GetInventoryItemLink = function(_, slot) return slot == 7 and "[Worn legs]" or nil end
    H.eq(FM.UpgradesOnlyOn(), true, "checked by default")
    H.eq(FM.UpgradesFilter().all, false, "only upgrades")
    local rows = Rows(FM, env)
    local cb = CbOf(rows)
    local function Find(list, id)
        for _, row in ipairs(list) do
            if row.id == id then return row end
        end
    end
    H.eq(Find(rows, "7544:"), nil, "the leggings are no upgrade: not listed")
    for _, row in ipairs(rows) do
        H.eq(row.noUp, nil, row.id .. ": an upgrade")
        H.eq(row.empty or (type(row.pct) == "number" and row.pct > 0), true, row.id .. ": above 0% or an empty slot")
    end
    FM.GetSettings().upgradeOnly = false
    local all = Rows(FM, env)
    local legs = Find(all, "7544:")
    H.eq(legs ~= nil, true, "unchecked: the leggings are listed")
    H.same({ legs.noUp, legs.pct, legs.replaces, legs.cb }, { true, -0.25, "[Worn legs]", nil }, "-25% against what you wear, no Cost-Benefit")
    H.eq(Cell(FM, 5, legs), "|cFF9D9D9D-25%|r", "its Upgrade in grey")
    H.eq(Plain(Cell(FM, 6, legs)), "-", "no Cost-Benefit")
    H.eq(#all, #rows + 1, "every upgrade row is still there")
    H.eq(Plain(FM.TableFooterText(#all)):find(" of " .. #all .. " items", 1, true) ~= nil, true,
        "the footer counts items, not upgrades: " .. Plain(FM.TableFooterText(#all)))
    for id, value in pairs(cb) do H.eq(Find(all, id).cb, value, id .. ": its Cost-Benefit unchanged") end
    local tip = {}
    FM.UpgradeTooltipLines({ AddLine = function(_, text) tip[#tip + 1] = Plain(text) end }, legs)
    H.eq(table.concat(tip, "\n"):find("Upgrade:  none: -25% against [Worn legs]", 1, true) ~= nil, true,
        "the tooltip names it: " .. table.concat(tip, " / "))
    -- BIS and BCS pick among the upgrades; the gear that is none stays listed
    for _, mode in ipairs({ "bis", "bcs" }) do
        FM.UpgradesSetBestMode(mode, true)
        H.eq(Find(Rows(FM, env), "7544:") ~= nil, true, mode .. " keeps the gear that is no upgrade")
    end
    FM.UpgradesSetBestMode("bcs", false)
    -- checked again: as before, the saved key
    FM.GetSettings().upgradeOnly = true
    H.eq(Ids(Rows(FM, env)), Ids(rows), "checked again: the upgrades only")
    H.eq(Plain(FM.TableFooterText(#rows)):find(" of " .. #rows .. " upgrades", 1, true) ~= nil, true, "the footer counts upgrades again")
    ITEMS[7544] = nil
end)

H.test("upgrades tab: what gear would replace: one slot, the weaker of two, a two-hander (FRV-244)", function()
    local FM, env = Load({ [MM] = true })
    local worn = { [11] = { "[Ring A]", 20 }, [12] = { "[Ring B]", 12 }, [16] = { "[Two-hander]", 60, "INVTYPE_2HWEAPON" },
        [5] = { "[Chest]", 33 } }
    env.GetInventoryItemLink = function(_, slot) return worn[slot] and worn[slot][1] or nil end
    local base = env.C_Item.GetItemInfoInstant
    env.C_Item.GetItemInfoInstant = function(id)
        for _, w in pairs(worn) do
            if w[1] == id then return 1, "Weapon", "Misc", w[3] or "INVTYPE_CHEST" end
        end
        return base(id)
    end
    env.PawnGetItemData = function(link)
        for _, w in pairs(worn) do
            if w[1] == link then return { values = { [MM] = w[2] } } end
        end
        return nil
    end
    H.same({ FM.UpgradeReplaced("INVTYPE_ROBE", MM) }, { 33, "[Chest]" }, "a robe replaces the chest")
    H.same({ FM.UpgradeReplaced("INVTYPE_FINGER", MM) }, { 12, "[Ring B]" }, "a ring replaces the weaker ring")
    H.same({ FM.UpgradeReplaced("INVTYPE_WEAPON", MM) }, { 60, "[Two-hander]" }, "a one-hander replaces the two-hander")
    H.same({ FM.UpgradeReplaced("INVTYPE_HOLDABLE", MM) }, { 60, "[Two-hander]" }, "so does an off-hand item")
    H.same({ FM.UpgradeReplaced("INVTYPE_2HWEAPON", MM) }, { 60, "[Two-hander]" }, "a two-hander the two-hander")
    H.eq(FM.UpgradeReplaced("INVTYPE_HEAD", MM), nil, "an empty slot: nothing replaced")
    -- the tooltip's "over ...": Pawn's unenchanted item string shown as the item's link (it showed as the raw string)
    local raw = "item:15638::::::::53:1485::11::::::"
    H.eq(FM.UpgradeReplacedText(raw), "|cff1eff00|H" .. raw .. "|h[Formidable Shoulder Pads]|h|r", "Pawn's item string: the item's link")
    H.eq(FM.UpgradeReplacedText("item:99999::::::::53"), "what you wear", "an item the client does not know: no raw string")
    H.eq(FM.UpgradeReplacedText("|cff1eff00|Hitem:1|h[A]|h|r"), "|cff1eff00|Hitem:1|h[A]|h|r", "a link as it is")
    H.eq(FM.UpgradeReplacedText(nil), "what you wear", "nothing known")
    worn[12] = nil
    FM.ResetUpgrades() -- as an equipment change does
    H.eq(FM.UpgradeReplaced("INVTYPE_FINGER", MM), nil, "a ring slot empty: nothing replaced (an upgrade for Pawn)")
end)

-- FRV-244: the Spec dropdown shows the spec without the class: Pawn's "<class>: " prefix goes (the class's names: what
-- UnitClass says and the class's own, C_CreatureInfo); a custom scale without it keeps its full name; the checkboxes
-- right of it (Upgrade; BIS and BCS since FRV-605, upgradesbest_test.lua; no Owned)
H.test("upgrades tab: the Spec dropdown names the spec only, a custom scale in full; the checkboxes (FRV-244)", function()
    local FM, env = Load({ [MM] = true })
    H.eq(FM.UpgradeSpecName("Hunter: Marksmanship", { "Hunter" }), "Marksmanship", "the class's prefix goes")
    H.eq(FM.UpgradeSpecName("Hunter: Beast Mastery", { "Hunter" }), "Beast Mastery", "Beast Mastery")
    H.eq(FM.UpgradeSpecName("Hunter: Survival", { "Hunter" }), "Survival", "Survival")
    H.eq(FM.UpgradeSpecName("My raid scale", { "Hunter" }), "My raid scale", "a custom scale keeps its full name")
    H.eq(FM.UpgradeSpecName("Warrior: Fury", { "Hunter" }), "Warrior: Fury", "another class's prefix stays")
    env.UnitClass = function() return "Jägerin", "HUNTER", 3 end
    env.C_CreatureInfo = { GetClassInfo = function(id) return id == 3 and { className = "Jäger", classFile = "HUNTER", classID = 3 } or nil end }
    H.eq(FM.UpgradeSpecName("Jäger: Treffsicherheit"), "Treffsicherheit", "the class's own name, as Pawn writes it")
    H.eq(FM.UpgradeSpecName("Jägerin: Überleben"), "Überleben", "the name UnitClass gives")
    -- the widgets: Upgrade, BIS, BCS, no Owned (ui/Filters.lua's number box is not loaded here)
    FM.NumberBox = FM.NumberBox or function() return env.CreateFrame() end
    FM.TableTipHook = FM.TableTipHook or function() end
    FM.MenuFollow = FM.MenuFollow or function() end
    local f = env.CreateFrame()
    f.search = env.CreateFrame()
    FM.UpgradesCreateFilters(f)
    local w = f.upgradeFilters
    H.same({ Plain(w.only.label:GetText()), Plain(w.bis.label:GetText()), Plain(w.bcs.label:GetText()) }, { "Upgrade", "BIS", "BCS" },
        "the checkboxes' labels")
    H.same({ w.best, w.owned, FM.UpgradesOwnedOn }, {}, "no BiS, no Owned (FRV-605)")
    FM.UpgradesShowFilters(f, true)
    H.eq(FM.UpgradesOnlyOn(), true, "Upgrade checked by default")
    w.only.GetChecked = function() return false end
    w.only.scripts.OnClick(w.only)
    H.eq(FM.GetSettings().upgradeOnly, false, "unchecked: saved")
    H.eq(FM.UpgradesFilter().all, true, "the gear that is none too")
end)

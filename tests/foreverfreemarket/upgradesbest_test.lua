-- ForeverFreeMarket ui/Upgrades.lua: the Upgrades tab's BIS and BCS (FRV-605). Rules:
--   * BIS, best in slot (checked by default): of each slot the biggest upgrade (the Upgrade column, row.pct; an empty
--     slot above every %, among those the larger gain), of the rings the two best, whatever the price; a tie goes to
--     the higher Cost-Benefit, then the lower price, then the id
--   * BCS, best cost-benefit (the "BiS" of 1.100 to 1.153, unchanged): of each slot the highest Cost-Benefit, of the
--     rings the two best; a tie goes to the lower price, then the id
--   * under both a listing found gone at the AH ranks below every one still there
--   * a set bundle (FRV-289): under BIS it shows in place of the rows of its slots when its gain beats the gains of
--     those rows summed (per slot as many of its best rows as the bundle puts pieces there, a gone one counting
--     nothing); under BCS when its Cost-Benefit beats the best row of each slot it fills; a slot one bundle took is not
--     another's
--   * a switch: checking one unchecks the other, both may be unchecked (then every row), never both; saved per
--     character; the settings of before 1.154 (upgradeBestPerSlot, upgradeOwned) are removed
-- Pawn's real numbers and what the window looks like are the in-game test's job.

local H = require("harness")

local FILES = { "core/Core.lua", "core/Codec.lua", "core/Store.lua", "scan/Diff.lua", "scan/Snapshot.lua", "scan/Ledger.lua",
    "trade/Places.lua", "trade/calc/", "trade/Crafters.lua", "trade/Listings.lua", "trade/picks/", "trade/Upgrades.lua", "trade/ItemSetData.lua",
    "trade/UpgradeSets.lua", "ui/UpgradeChecks.lua", "ui/Upgrades.lua", H.MARKET_TABLE }

local MM = '"Classic":HUNTER2'

-- The maintainer's example (FRV-605): two two-handers against the one you wear (value 100)
local ITEMS = {
    [3001] = { name = "Prospector Axe", quality = 2, minLevel = 40, equipLoc = "INVTYPE_2HWEAPON" },
    [3002] = { name = "Oak Mallet of the Gorilla", quality = 2, minLevel = 40, equipLoc = "INVTYPE_2HWEAPON" },
}
-- Pawn's upgrade and unenchanted value: the axe 50% (gain 50), the mallet 18% (gain 18)
local SCORES = { ["3001"] = { 0.50, 150 }, ["3002"] = { 0.18, 118 } }
-- typical price (the median) 19g 60s: the axe's 50 / (38g 20s + 19g 60s) is 99% of the mallet's 18 / (1g + 19g 60s)
local PRICES = { ["3001"] = 382000, ["3002"] = 10000 }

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

local function StubPawn(env)
    env.PawnBigUpgradeThreshold = 100
    env.PawnIsReady = function() return true end
    env.PawnGetAllScalesEx = function() return { { Name = MM, LocalizedName = "Hunter: Marksmanship", IsVisible = true } } end
    env.PawnGetItemData = function(link)
        local s = SCORES[link:match("item:(%d+)")]
        if not s then return nil end
        return { upgrades = { { ScaleName = MM, LocalizedScaleName = "Hunter: Marksmanship", PercentUpgrade = s[1],
            ExistingItemLink = "[Worn Two-Hander]" } }, value = s[2], CanEquip = true }
    end
    env.PawnIsItemAnUpgrade = function(item) return item.upgrades end
    env.PawnGetSingleValueFromItem = function(item) return item.value + 1, item.value end
    env.PawnResetTooltips = function() end
end

-- ForeverFreeMarket at level 44 with the two listings of a snapshot 5 minutes old; db: saved variables of before
local function Load(db)
    local FM, env = H.LoadAddon("addons/ForeverFreeMarket", FILES)
    FM.MenuFollow = FM.MenuFollow or function() end -- (ui/Filters.lua is not loaded here)
    if db then env.ForeverMarketDB = db end
    FM.InitializeSavedData()
    env.UnitGUID = function() return "Player-1-00000001" end
    FM.R()
    FM.PlayerName()
    FM.ItemStacks = function() return false end
    FM.IsGear = function(key) return ITEMS[tonumber(key)] ~= nil end
    FM.IsExcluded = function() return false end
    FM.IsFavorite = function() return false end
    env.clock = FM.EPOCH + 100000 * 60
    Timers(env)
    env.UnitLevel = function() return 44 end
    env.GetMoney = function() return 10000000 end
    env.GetInventoryItemID = function() return nil end
    env.C_Item = {
        GetItemInfoInstant = function(id)
            local item = ITEMS[tonumber(id)]
            if not item then return nil end
            return id, "Weapon", "Two-Handed Axes", item.equipLoc, 0, 2, 1
        end,
        GetItemInfo = function(itemString)
            local id = tonumber(itemString:match("item:(%d+)"))
            local item = ITEMS[id]
            if not item then return nil end
            return item.name, "|cff1eff00|H" .. itemString .. "|h[" .. item.name .. "]|h|r", item.quality, 40, item.minLevel
        end,
        GetItemUniquenessByID = function() return false end,
    }
    env.C_PlayerInfo = { CanUseItem = function() return true end }
    env.GameTooltip = setmetatable({}, { __index = function() return function() end end })
    StubPawn(env)
    local fp = {}
    for key, price in pairs(PRICES) do fp[key] = "?:1:" .. FM.Enc(price) .. ":2" end
    FM.R().last = { t = env.clock - 5 * 60, fp = fp, source = "fm", gear = {} }
    FM.TableSelectTab("upgrades")
    return FM, env
end

local function Rows(FM, env)
    FM.TableRowsOf("upgrades")
    env.Run()
    return FM.TableRowsOf("upgrades")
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

-- The filter row's widgets, each with the function that shows its (Shift) tooltip
local function Filters(FM, env)
    FM.NumberBox = FM.NumberBox or function(parent) return env.CreateFrame("EditBox", nil, parent) end
    FM.TableTipHook = function(frame, show) frame.tipShow = show end
    local f = env.CreateFrame("Frame")
    f.search = env.CreateFrame("Frame")
    FM.UpgradesCreateFilters(f)
    -- the checkboxes keep their state (the harness's frames do not)
    for _, box in pairs({ f.upgradeFilters.bis, f.upgradeFilters.bcs }) do
        function box:SetChecked(on) self.checked = on and true or false end
        function box:GetChecked() return self.checked == true end
    end
    FM.UpgradesShowFilters(f, true)
    return f.upgradeFilters
end

-- A widget's tooltip, its lines joined
local function TipText(env, widget)
    local lines = {}
    env.GameTooltip.AddLine = function(_, line) lines[#lines + 1] = line end
    widget.tipShow(widget)
    env.GameTooltip.AddLine = nil
    return table.concat(lines, " | ")
end

-- A click on a checkbox: its new state, then its OnClick
local function Click(box, on)
    box:SetChecked(on)
    box.scripts.OnClick(box)
end

-- A row of the tab as FM.UpgradeBestPerSlot reads it
local function Row(id, equipLoc, t)
    local row = { id = id, equipLoc = equipLoc }
    for k, v in pairs(t or {}) do row[k] = v end
    return row
end

-- A set bundle of pieces in these slots
local function Bundle(id, locs, t)
    local pieces = {}
    for i, loc in ipairs(locs) do pieces[i] = { equipLoc = loc } end
    local b = Row(id, nil, t)
    b.bundle, b.pieces = true, pieces
    return b
end

H.test("upgrades best: BIS shows Prospector Axe, BCS Oak Mallet of the Gorilla (FRV-605's example)", function()
    local FM, env = Load()
    H.eq(FM.UpgradesBestMode(), "bis", "BIS checked by default")
    local rows = Rows(FM, env)
    H.eq(Ids(rows), "3001:", "BIS: the axe alone")
    H.same({ FM.UPGRADE_COLUMNS[5].text(rows[1]), rows[1].cb }, { "50%", 99 }, "the axe: Upgrade 50%, Cost-Benefit 99")
    FM.UpgradesSetBestMode("bcs", true)
    rows = FM.TableRowsOf("upgrades")
    H.eq(Ids(rows), "3002:", "BCS: the mallet alone")
    H.same({ FM.UPGRADE_COLUMNS[5].text(rows[1]), rows[1].cb }, { "18%", 100 }, "the mallet: Upgrade 18%, Cost-Benefit 100")
    FM.UpgradesSetBestMode("bcs", false)
    rows = FM.TableRowsOf("upgrades")
    H.eq(Sorted(rows), "3001: 3002:", "neither: both rows")
    local cb = {}
    for _, row in ipairs(rows) do cb[row.id] = row.cb end
    H.same(cb, { ["3001:"] = 99, ["3002:"] = 100 }, "the same numbers under each")
end)

H.test("upgrades best: the checkboxes are a switch, saved, BIS on and BCS off by default; the old keys go", function()
    local FM, env = Load({ settings = { upgradeBestPerSlot = true, upgradeOwned = false } })
    env.FireEvent("PLAYER_LOGIN") -- the character's own filters are known from here
    local s = FM.GetSettings()
    H.same({ FM.DEFAULTS.upgradeBIS, FM.DEFAULTS.upgradeBCS, s.upgradeBIS, s.upgradeBCS }, { true, false, true, false },
        "fresh: BIS on, BCS off")
    H.same({ FM.CHAR_FILTERS.upgradeBIS, FM.CHAR_FILTERS.upgradeBCS }, { true, true }, "the character's own (FRV-674)")
    H.same({ env.ForeverMarketDB.settings.upgradeBestPerSlot, env.ForeverMarketDB.settings.upgradeOwned,
        FM.DEFAULTS.upgradeBestPerSlot, FM.DEFAULTS.upgradeOwned }, {}, "the settings of before 1.154 are gone")
    Rows(FM, env)
    local w = Filters(FM, env)
    H.same({ w.bis:GetChecked(), w.bcs:GetChecked() }, { true, false }, "shown: BIS checked")
    Click(w.bcs, true)
    H.same({ w.bis:GetChecked(), w.bcs:GetChecked(), s.upgradeBIS, s.upgradeBCS }, { false, true, false, true },
        "BCS checked: BIS unchecked, both saved")
    H.eq(Ids(FM.TableRowsOf("upgrades")), "3002:", "the mallet")
    Click(w.bis, true)
    H.same({ w.bis:GetChecked(), w.bcs:GetChecked(), s.upgradeBIS, s.upgradeBCS }, { true, false, true, false },
        "BIS checked: BCS unchecked")
    H.eq(Ids(FM.TableRowsOf("upgrades")), "3001:", "the axe")
    Click(w.bis, false)
    H.same({ w.bis:GetChecked(), w.bcs:GetChecked(), s.upgradeBIS, s.upgradeBCS }, { false, false, false, false },
        "BIS unchecked: neither")
    H.eq(FM.UpgradesBestMode(), nil, "no best per slot")
    H.eq(Sorted(FM.TableRowsOf("upgrades")), "3001: 3002:", "every row")
    Click(w.bcs, true)
    Click(w.bcs, false)
    H.same({ s.upgradeBIS, s.upgradeBCS }, { false, false }, "BCS unchecked again: neither")
    -- never both: a saved pair of trues (edited by hand) reads as BIS, and the next click puts it right
    s.upgradeBIS, s.upgradeBCS = true, true
    H.eq(FM.UpgradesBestMode(), "bis", "both saved: BIS")
    FM.UpgradesSetBestMode("bcs", true)
    H.same({ s.upgradeBIS, s.upgradeBCS }, { false, true }, "BCS checked: BIS off")
    -- the choice stays after a reload
    local saved = FM.R().charFilters[FM.PlayerName()].v
    H.same({ saved.upgradeBIS, saved.upgradeBCS, env.ForeverMarketDB.settings.upgradeBIS }, { false, true, true },
        "in the saved variables, the account's as it was")
    local FM2, env2 = Load(env.ForeverMarketDB)
    env2.FireEvent("PLAYER_LOGIN")
    H.eq(FM2.UpgradesBestMode(), "bcs", "after a reload: BCS")
end)

-- Review round 1: a character whose own filters lack upgradeBIS and upgradeBCS (its table was of before 1.154) gets a key
-- from the account only when it is read; unchecking BIS must not bring the account's BCS in
H.test("upgrades best: a character's filters without the two keys: unchecking BIS shows every row", function()
    local FM, env = Load()
    env.FireEvent("PLAYER_LOGIN")
    FM.GetSettings()
    H.eq(FM.UpgradesBestMode(), "bis", "(its filters are made)")
    local own = FM.R().charFilters[FM.PlayerName()].v
    own.upgradeBIS, own.upgradeBCS = nil, nil
    local account = env.ForeverMarketDB.settings
    H.eq(FM.UpgradesBestMode(), "bis", "BIS: the account's value, copied as it is read")
    H.same({ own.upgradeBIS, own.upgradeBCS }, { true }, "only BIS copied")
    -- the account's values of before 1.175 may say BCS
    account.upgradeBIS, account.upgradeBCS = false, true
    FM.UpgradesSetBestMode("bis", false)
    H.eq(FM.UpgradesBestMode(), nil, "BIS unchecked: neither, not the account's BCS")
    H.same({ own.upgradeBIS, own.upgradeBCS }, { false, false }, "both saved in its own table")
    H.same({ account.upgradeBIS, account.upgradeBCS }, { false, true }, "the account's untouched")
    Rows(FM, env)
    H.eq(Sorted(FM.TableRowsOf("upgrades")), "3001: 3002:", "every row")
    -- a pair of trues edited by hand: unchecking BIS leaves neither
    own.upgradeBIS, own.upgradeBCS = true, true
    FM.UpgradesSetBestMode("bis", false)
    H.eq(FM.UpgradesBestMode(), nil, "a saved pair: BIS unchecked, neither")
    FM.UpgradesSetBestMode("bcs", true)
    FM.UpgradesSetBestMode("bcs", false)
    H.same({ FM.UpgradesBestMode(), own.upgradeBIS, own.upgradeBCS }, { nil, false, false }, "BCS checked and unchecked: neither")
end)

H.test("upgrades best: the tooltips of BIS and BCS", function()
    local FM, env = Load()
    local w = Filters(FM, env)
    H.same({ Plain(w.only.label:GetText()), Plain(w.bis.label:GetText()), Plain(w.bcs.label:GetText()),
        Plain(w.set.label:GetText()) }, { "Upgrade", "BIS", "BCS", "Set" }, "the labels, in order")
    H.eq(TipText(env, w.bis), "BIS | Best in slot: only the biggest upgrade of each slot (the two best rings), whatever its "
        .. "price. Excludes BCS. A set bundle or a pair for both hands shows in place of the rows of its slots when it beats them.", "BIS's tooltip")
    H.eq(TipText(env, w.bcs), "BCS | Best cost-benefit: only the best deal of each slot (the two best rings). Excludes BIS. "
        .. "A set bundle or a pair for both hands shows in place of the rows of its slots when it beats them.", "BCS's tooltip")
    H.same({ w.best, w.owned }, {}, "no BiS, no Owned")
end)

H.test("upgrades best: BIS by Upgrade, BCS by Cost-Benefit on the same rows; the two best rings", function()
    local FM = Load()
    local rows = {
        Row("r1", "INVTYPE_FINGER", { pct = 0.50, gain = 10, cbRaw = 1, price = 900 }),
        Row("r2", "INVTYPE_FINGER", { pct = 0.40, gain = 8, cbRaw = 3, price = 500 }),
        Row("r3", "INVTYPE_FINGER", { pct = 0.30, gain = 6, cbRaw = 2, price = 400 }),
        Row("r4", "INVTYPE_FINGER", { pct = 0.10, gain = 2, cbRaw = 5, price = 100 }),
        Row("h1", "INVTYPE_HEAD", { pct = 0.60, gain = 30, cbRaw = 1, price = 9000 }),
        Row("h2", "INVTYPE_HEAD", { pct = 0.20, gain = 10, cbRaw = 4, price = 1000 }),
        Row("c1", "INVTYPE_CHEST", { pct = 0.30, gain = 12, cbRaw = 2, price = 2000 }),
        Row("c2", "INVTYPE_ROBE", { pct = 0.35, gain = 14, cbRaw = 1, price = 3000 }), -- Chest and Robe: one slot
    }
    H.eq(Ids(FM.UpgradeBestPerSlot(rows, nil, "bis")), "r1 r2 h1 c2", "BIS: the biggest upgrades, two rings")
    H.eq(Ids(FM.UpgradeBestPerSlot(rows, nil, "bcs")), "r4 r2 h2 c1", "BCS: the best deals, two rings")
    H.eq(Ids(FM.UpgradeBestPerSlot(rows, nil, nil)), "r1 r2 r3 r4 h1 h2 c1 c2", "neither: every row")
end)

H.test("upgrades best: a listing found gone ranks below every one still there", function()
    local FM = Load()
    local rows = {
        Row("r1", "INVTYPE_FINGER", { pct = 0.50, gain = 10, cbRaw = 1 }),
        Row("r2", "INVTYPE_FINGER", { pct = 0.40, gain = 8, cbRaw = 3 }),
        Row("r3", "INVTYPE_FINGER", { pct = 0.30, gain = 6, cbRaw = 2 }),
        Row("h1", "INVTYPE_HEAD", { pct = 0.60, gain = 30, cbRaw = 1 }),
    }
    FM.UpgradeMarkGone(rows[1])
    FM.UpgradeMarkGone(rows[2])
    H.eq(Ids(FM.UpgradeBestPerSlot(rows, nil, "bis")), "r3 r1 h1", "BIS: the ring still there first, a gone one after")
    H.eq(Ids(FM.UpgradeBestPerSlot(rows, nil, "bcs")), "r3 r2 h1", "BCS: the same")
    FM.UpgradeMarkGone(rows[4])
    H.eq(Ids(FM.UpgradeBestPerSlot(rows, nil, "bis")), "r3 r1 h1", "the only head, gone: still its slot's row")
end)

H.test("upgrades best: the tie-breakers", function()
    local FM = Load()
    local function Best(mode, rows) return Ids(FM.UpgradeBestPerSlot(rows, nil, mode)) end
    local HEAD = "INVTYPE_HEAD"
    -- BIS: the same Upgrade, then the higher Cost-Benefit, the lower price, the id
    H.eq(Best("bis", { Row("a", HEAD, { pct = 0.2, cbRaw = 2, price = 100 }), Row("b", HEAD, { pct = 0.2, cbRaw = 3, price = 500 }) }),
        "b", "BIS: the same %, the higher Cost-Benefit")
    H.eq(Best("bis", { Row("a", HEAD, { pct = 0.2, cbRaw = 3, price = 500 }), Row("b", HEAD, { pct = 0.2, cbRaw = 3, price = 100 }) }),
        "b", "BIS: and the same Cost-Benefit, the lower price")
    H.eq(Best("bis", { Row("b", HEAD, { pct = 0.2, cbRaw = 3, price = 100 }), Row("a", HEAD, { pct = 0.2, cbRaw = 3, price = 100 }) }),
        "a", "BIS: and the same price, the id")
    H.eq(Best("bis", { Row("a", HEAD, { pct = 0.21, cbRaw = 1, price = 900 }), Row("b", HEAD, { pct = 0.2, cbRaw = 9, price = 1 }) }),
        "a", "BIS: a higher % wins whatever its price")
    -- an empty slot (no %) above every %, among those the larger gain
    H.eq(Best("bis", { Row("p", HEAD, { pct = 5, gain = 100, cbRaw = 9 }), Row("e1", HEAD, { empty = true, gain = 30, cbRaw = 1 }),
        Row("e2", HEAD, { empty = true, gain = 40, cbRaw = 1 }) }), "e2", "BIS: an empty slot first, the larger gain")
    -- BCS: the higher Cost-Benefit, then the lower price, the id
    H.eq(Best("bcs", { Row("a", HEAD, { pct = 0.9, cbRaw = 2, price = 100 }), Row("b", HEAD, { pct = 0.1, cbRaw = 3, price = 500 }) }),
        "b", "BCS: the higher Cost-Benefit whatever its %")
    H.eq(Best("bcs", { Row("a", HEAD, { cbRaw = 3, price = 500 }), Row("b", HEAD, { cbRaw = 3, price = 100 }) }),
        "b", "BCS: the same Cost-Benefit, the lower price")
    H.eq(Best("bcs", { Row("b", HEAD, { cbRaw = 3, price = 100 }), Row("a", HEAD, { cbRaw = 3, price = 100 }) }),
        "a", "BCS: and the same price, the id")
end)

H.test("upgrades best: BIS shows a set bundle when its gain beats the gains of the rows it takes the place of", function()
    local FM = Load()
    local W, G, B, F, N = "INVTYPE_WRIST", "INVTYPE_HAND", "INVTYPE_WAIST", "INVTYPE_FINGER", "INVTYPE_NECK"
    local rows = {
        Row("w1", W, { pct = 0.5, gain = 5, cbRaw = 1 }),
        Row("w2", W, { pct = 0.2, gain = 2, cbRaw = 4 }),
        Row("g1", G, { pct = 0.4, gain = 4, cbRaw = 1 }),
        Row("r1", F, { pct = 0.5, gain = 10, cbRaw = 1 }),
        Row("r2", F, { pct = 0.4, gain = 8, cbRaw = 1 }),
    }
    local function Bis(bundles) return Ids(FM.UpgradeBestPerSlot(rows, bundles, "bis")) end
    -- Wrist and Waist (no Waist row): against the best Wrist row's 5
    H.eq(Bis({ Bundle("set:a", { W, B }, { gain = 6, cbRaw = 1 }) }), "set:a g1 r1 r2", "6 beats 5: the bundle, no Wrist row")
    H.eq(Bis({ Bundle("set:a", { W, B }, { gain = 5, cbRaw = 9 }) }), "w1 g1 r1 r2", "5 does not beat 5, whatever its Cost-Benefit")
    -- Wrist and Hands: against 5 + 4
    H.eq(Bis({ Bundle("set:b", { W, G }, { gain = 8, cbRaw = 9 }) }), "w1 g1 r1 r2", "8 loses to 5 + 4")
    H.eq(Bis({ Bundle("set:b", { W, G }, { gain = 10, cbRaw = 0.1 }) }), "set:b r1 r2", "10 wins over 5 + 4, whatever its Cost-Benefit")
    -- one ring and a neck: against the best ring alone; the second ring stays
    H.eq(Bis({ Bundle("set:c", { F, N }, { gain = 11 }) }), "set:c w1 g1 r2", "11 beats the best ring's 10: the second ring stays")
    H.eq(Bis({ Bundle("set:c", { F, N }, { gain = 9 }) }), "w1 g1 r1 r2", "9 does not")
    -- two rings: against both
    H.eq(Bis({ Bundle("set:d", { F, F }, { gain = 17 }) }), "w1 g1 r1 r2", "17 loses to 10 + 8")
    H.eq(Bis({ Bundle("set:d", { F, F }, { gain = 19 }) }), "set:d w1 g1", "19 wins: no ring row")
    -- the larger gain is judged first, a slot one bundle took is not another's
    H.eq(Bis({ Bundle("set:b", { W, G }, { gain = 15 }), Bundle("set:a", { W, B }, { gain = 20 }) }), "set:a g1 r1 r2",
        "the bundle of 20 takes the Wrist, the one of 15 cannot")
    -- a gone row counts nothing
    FM.UpgradeMarkGone(rows[1])
    H.eq(Bis({ Bundle("set:a", { W, B }, { gain = 3 }) }), "set:a g1 r1 r2", "the best Wrist row there now is w2: 3 beats 2")
end)

H.test("upgrades best: BCS shows a set bundle when its Cost-Benefit beats the best row of each slot (as in 1.153)", function()
    local FM = Load()
    local W, G, B = "INVTYPE_WRIST", "INVTYPE_HAND", "INVTYPE_WAIST"
    local rows = {
        Row("w1", W, { pct = 0.5, gain = 5, cbRaw = 3 }),
        Row("g1", G, { pct = 0.4, gain = 4, cbRaw = 2 }),
    }
    local function Bcs(bundles) return Ids(FM.UpgradeBestPerSlot(rows, bundles, "bcs")) end
    H.eq(Bcs({ Bundle("set:a", { W, B }, { gain = 1, cbRaw = 4 }) }), "set:a g1", "a better deal than the Wrist row, whatever its gain")
    H.eq(Bcs({ Bundle("set:a", { W, B }, { gain = 99, cbRaw = 3 }) }), "w1 g1", "the same Cost-Benefit does not beat it")
    H.eq(Bcs({ Bundle("set:b", { W, G }, { gain = 9, cbRaw = 2.5 }) }), "w1 g1", "beats the Hands row, not the Wrist row")
    H.eq(Bcs({ Bundle("set:b", { W, G }, { gain = 9, cbRaw = 3.5 }) }), "set:b", "beats both")
    H.eq(Bcs({ Bundle("set:b", { W, G }, { cbRaw = 5 }), Bundle("set:a", { W, B }, { cbRaw = 4 }) }), "set:b",
        "the better deal takes the Wrist, the other cannot")
    FM.UpgradeMarkGone(rows[1])
    H.eq(Bcs({ Bundle("set:a", { W, B }, { cbRaw = 1 }) }), "set:a g1", "the best Wrist row is gone: the bundle")
    -- neither: every row, then the bundles
    H.eq(Ids(FM.UpgradeBestPerSlot(rows, { Bundle("set:a", { W, B }, { cbRaw = 1 }) }, nil)), "w1 g1 set:a", "neither")
end)

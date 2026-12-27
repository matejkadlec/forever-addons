local _, FM = ...

-- Upgrades (FRV-202, Epic FRV-190): the gear of the latest snapshot that beats what the logged-in character wears,
-- scored live by the Pawn AddOn (an optional dependency; every Pawn call of ForeverFreeMarket is in this file).
-- Nothing is saved: the scores depend on the character, its gear, its level and Pawn's scales, so they are made when
-- the Upgrades tab asks for them and kept for the session. With Auto-refresh on (FRV-673) a new snapshot, the gear you
-- own, an equipment change and a level-up score again, with it off only Refresh does; a Level, Rarities or Set that takes
-- in gear not scored yet and a change of Pawn's scales wait for one of them (FM.UpgradeWaits) unless the trigger "Filters
-- changed" takes them (FRV-765, FM.FollowTabInputs). Every visible scale's
-- result is kept per row, so switching the scale in use scores nothing again.
--
-- A row (one per item and bonus key, FM.GearBonusKey): key, bonus, variant, id ("<key>:<bonus>"), itemID, equipLoc,
-- price (the cheapest buyout still running), n (its auctions), band, and once its item is loaded link, name, quality,
-- minLevel, tooHigh (above the character's level); once scored scores[scaleName] = { pct, empty (an upgrade with no %:
-- nothing is worn there, or, with old, only what is worth nothing on the scale, FRV-884), replaces, old, value,
-- gain } for the scales it is an upgrade for, worse[scaleName] = { pct, replaces, value } for the visible scales it is
-- none for (FRV-244: its % against what it would replace, for the tab's Upgrade unchecked) and, for the scale read
-- last, the same fields on the row itself (noUp = true when they are a worse entry's).
-- Weapons and off-hand items (FRV-609) are compared by what both hands hold: Pawn compares no one-hander with a
-- two-hander and no two-hander with two hands, so those entries are made here (HandEntry: also old = the value of what
-- leaves your hands, replaces2 = the off hand's link, barred = a rule says never), and a one-hander or an off-hand item
-- next to the two-hander you wield counts with the best other hand you own (trade/UpgradePairs.lua: row.partner, hand).
-- An owned row (FRV-206: gear in your bags, bank or account bank, one per item and bonus key at the nearest place) has
-- id "<key>:<bonus>:own", owned = true, place ("bags", "bank", "account"), seenAt (when that place was read; nil for
-- the bags) and live (the bank is open now), no price: it is scored by the same code and kept the same way. Since 1.154
-- (FRV-605) it is never a row of the tab, only a free piece of a set bundle (trade/UpgradeSets.lua) or the other hand of
-- a weapon (trade/UpgradePairs.lua), so it is worked only while the tab's Set is checked (filter.set) or, a one-hander
-- or an off-hand item, while you wield a two-hander.

local pairs = pairs
local ipairs = ipairs
local type = type
local tonumber = tonumber
local tostring = tostring
local pcall = pcall
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local table_sort = table.sort

-- slots the tab never lists: Pawn scores no trinket, a shirt, tabard, bag, quiver or ammo is no upgrade
local SKIP_SLOTS = { [""] = true, INVTYPE_TRINKET = true, INVTYPE_BODY = true, INVTYPE_TABARD = true, INVTYPE_BAG = true,
    INVTYPE_QUIVER = true, INVTYPE_AMMO = true }
-- the longest a listing of each time-left band can still run: short 30 min, medium 2 h, long 12 h, very long 48 h
local BAND_MAX_AGE = { [0] = 30 * 60, [1] = 2 * 3600, [2] = 12 * 3600, [3] = 48 * 3600 }
local REFRESH_SECONDS = 0.5  -- the table follows the work this often
local PAWN_TRIES = 5         -- PawnGetItemData without data: asked again this often, a second apart
local PAWN_RETRY = 1
-- Item data the client does not have (FRV-572): asked for at most LOADS_PER_SLICE times a frame and LOADS_OPEN items at
-- once, read when its event comes. Without an answer an item is looked at and asked for again after LOAD_WAITS[1], [2],
-- ... seconds; it is given up after LOAD_ASKS of them when nothing at all was answered for LOAD_QUIET seconds (or it was
-- answered and cannot be read), after all of them while other items' answers still come in: the server is only slow. A
-- later answer is taken all the same
local LOADS_PER_SLICE, LOADS_OPEN = 25, 100
local LOAD_WAITS, LOAD_ASKS, LOAD_QUIET = { 10, 20, 40, 40, 40 }, 2, 10
local RESET_DELAY = 1        -- an equipment change, a level-up or Pawn's reset: read again a second later
-- The slots gear of an equip location would replace (INVSLOT_HEAD 1 ... INVSLOT_RANGED 18, FRV-244); rings and
-- one-handers two (the weaker of the two is replaced), a two-hander both hands
local REPLACE_SLOTS = { INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 },
    INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_2HWEAPON = { 16, 17 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 },
    INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 },
    INVTYPE_RELIC = { 18 } }
local MAIN_HAND, OFF_HAND = 16, 17
local MIN_PCT = 0.005        -- Pawn calls an item less than 0.5% better no upgrade
local IGNORED_STAT = -1000000 -- Pawn's PawnIgnoreStatValue: a stat a scale marks as unusable
-- the gear that takes a two-hander's place: every one-hander and every off-hand item
local NEXT_TO_TWO_HAND = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true,
    INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }
-- the set bonuses (trade/UpgradeSets.lua, FRV-289) place an item in the same slots
FM.UPGRADE_REPLACE_SLOTS, FM.UPGRADE_NEXT_TO_TWO_HAND = REPLACE_SLOTS, NEXT_TO_TWO_HAND

FM.upgradesVersion = 0

local U = {
    t = nil,      -- the snapshot (r.last.t) the rows are of
    ah = nil,     -- its rows (the AH listings)
    own = nil,    -- the rows of the gear you own (FRV-206) and the readings they are of (bags, bank, account)
    list = nil,   -- both, sorted by id
    byId = {},    -- id -> row: the session's results, kept for a new snapshot that still lists the id
    scale = nil,  -- the scale the rows were read for last
    worn = nil,   -- item IDs the character wears (the unique check)
    wornValue = {}, -- "<slot>|<scale>" -> { value, link }: what the character wears there, on that scale (FRV-244)
    twoHander = nil, -- whether the main hand holds a two-hander (FRV-609); nil: not read, or an empty main hand
    applied = nil, -- { filter = the filter the worker scores for }: the tab's at the last change of the data or Refresh
    moved = nil,  -- true: the rows changed since, the tab's filter now is applied
    stale = nil,  -- what changed and waits for Refresh: your gear or level without its trigger ticked, Pawn's scales
    why = nil,    -- what the next run is started by (a word of FM.TIMING_WHY; nil: the tab opened), for the loader (FRV-950)
}

-- The scoring run at work, nil while none is. Its filter; queue = the rows left to do, the next one at index (nil: made
-- again, the rows or the filter changed); ready = rows whose item data came, pawn = rows Pawn had no data for (each read
-- from its own next index, readyAt and pawnAt); waits[itemID] = { rows, asks, at (when to look again), queued (in ask),
-- open (one of the LOADS_OPEN), answered } = the items the client was or will be asked for, ask = those not asked for
-- yet, loading = the rows they
-- hold, dueAt = the earliest at; asleep = only a timer or an event goes on with it, seq = the timer that counts;
-- waiting = nothing but item data is missing (the loader's text). A run given up is simply no longer this one
local run
local cause = nil    -- what started it, or the last one (FM.UpgradesCause)
local progress = { done = 0, total = 0 } -- of the last run: the rows that could matter to its filter, done and all
local nodata = {}    -- items given up without an answer (see LOAD_ASKS), until Refresh or their answer; "came" = the answer
                     -- came while its trigger was not ticked and waits for Refresh (FRV-950)
local answeredAt = 0 -- when the client last answered for any item

local function Bump()
    FM.upgradesVersion = (FM.upgradesVersion or 0) + 1
end

local function RefreshShownTable()
    if FM.TableShown and FM.TableShown() and FM.RefreshTable then FM.RefreshTable() end
end

---------------------------------------------------------------- Pawn

-- pcall of a Pawn function, its call and its time counted in the scoring run's record (/ffm perf, FRV-564)
local function PawnCall(fn, ...)
    return FM.TimingCall(run and run.timing, "pawn", "pawnms", fn, ...)
end

-- A Pawn global function, read when it is called (never at file load); nil while Pawn is not loaded
local function PawnFunction(name)
    local fn = _G[name]
    return type(fn) == "function" and fn or nil
end

-- Pawn's lines of the item GameTooltip shows, once more after the client built the tooltip again (FRV-961, ui/Tooltip.lua):
-- by Pawn's own function, as its hooks on SetHyperlink and SetItemKey call it. item: a link, an item string or an item key
function FM.PawnTooltipLines(item)
    local update = PawnFunction("PawnUpdateTooltip")
    if not update then return end
    if type(item) == "table" then
        pcall(update, "GameTooltip", "SetItemKey", item.itemID, item.itemLevel, item.itemSuffix)
    else
        pcall(update, "GameTooltip", "SetHyperlink", item)
    end
end

-- Pawn's visible scales in its order: { { name, localized }, ... }; nil and why when there are none to use
local function VisibleScales()
    local isReady = PawnFunction("PawnIsReady")
    if not isReady then return nil, "nopawn" end
    local ok, ready = PawnCall(isReady)
    if not ok or not ready then return nil, "notready" end
    local getScales = PawnFunction("PawnGetAllScalesEx")
    local scales
    if getScales then
        local okScales, list = PawnCall(getScales)
        scales = okScales and type(list) == "table" and list or nil
    end
    local visible = {}
    for _, s in ipairs(scales or {}) do
        if type(s) == "table" and s.IsVisible and type(s.Name) == "string" then
            visible[#visible + 1] = { name = s.Name, localized = type(s.LocalizedName) == "string" and s.LocalizedName or s.Name }
        end
    end
    if #visible == 0 then return nil, "noscale" end
    return visible
end

-- Pawn's visible scales in its order, { { name, localized }, ... } (the Upgrades tab's Spec dropdown, FRV-205); nil and
-- why as FM.UpgradeScale gives it when there is none
function FM.UpgradeScales()
    return VisibleScales()
end

-- The scale in use: name when Pawn shows it, else the first visible one. Returns its name and localized name, or nil
-- and why: "nopawn" (Pawn not loaded), "notready" (Pawn not initialized yet), "noscale" (no visible scale)
function FM.UpgradeScale(name)
    local visible, why = VisibleScales()
    if not visible then return nil, why end
    if name then
        for _, s in ipairs(visible) do
            if s.name == name then return s.name, s.localized end
        end
    end
    return visible[1].name, visible[1].localized
end

-- The fields of one scale's result on the row (nil when the row is no upgrade for it); true when it is one. all: a
-- row that is no upgrade takes its worse entry (FRV-244, row.noUp; the tab's Upgrade unchecked), true then too
local function ApplyScale(row, scale, all)
    local s = row.scores and scale and row.scores[scale]
    local w = not s and all and row.worse and scale and row.worse[scale] or nil
    local use = s or w
    -- the other hand you own (FRV-609) and the set bonuses (FRV-289) come after
    row.scale, row.noUp, row.setInfo, row.partner, row.hand, row.alone = scale, w and true or nil, nil, nil, nil, nil
    use = use or {}
    row.pct, row.empty, row.replaces, row.value, row.gain = use.pct, use.empty, use.replaces, use.value, use.gain
    row.replaces2, row.old = use.replaces2, use.old
    return (s or w) ~= nil
end

-- What the character wears in a slot, on a scale: Pawn's unenchanted value and the item's link (kept for the session);
-- nil for an empty slot, and wait = true while Pawn has no data of the item yet
local function WornValue(slot, scale)
    local cacheKey = slot .. "|" .. scale
    local kept = U.wornValue[cacheKey]
    if kept then return kept.value, kept.link end
    if not GetInventoryItemLink then return nil end
    local ok, link = pcall(GetInventoryItemLink, "player", slot)
    if not ok or type(link) ~= "string" or FM.IsSecret(link) then return nil end
    local getData, getValue = PawnFunction("PawnGetItemData"), PawnFunction("PawnGetSingleValueFromItem")
    if not (getData and getValue) then return nil, nil, true end
    local okData, item = PawnCall(getData, link)
    if not okData or type(item) ~= "table" then return nil, nil, true end
    local okValue, _, value = PawnCall(getValue, item, scale)
    value = okValue and tonumber(value) or nil
    if not value then return nil, nil, true end
    U.wornValue[cacheKey] = { value = value, link = link }
    return value, link
end
FM.UpgradeWornValue = WornValue -- a set bundle's pieces against what leaves their slots (FRV-289)

-- A set bonus's text as Pawn reads an item's stat line (FRV-289; Pawn stops at a tooltip's set line, so it reads no
-- bonus itself): "+40 Attack Power." without its period, as written, and with Pawn's "Equip:" before it (an "Equip:"
-- line such as "Improves your chance to hit by 1%."). Returns the stats ({ Ap = 40 }) or nil when Pawn cannot read it
-- (a proc, an effect); second: whether Pawn's reader was there to ask
function FM.UpgradeBonusStats(text)
    local look, regexes = PawnFunction("PawnLookForSingleStat"), _G.PawnRegexes
    if not (look and type(regexes) == "table") then return nil, false end
    if type(text) ~= "string" or text == "" then return nil, true end
    local tries = { (text:gsub("%.$", "")), text }
    local parsing = type(_G.PawnLocal) == "table" and type(_G.PawnLocal.TooltipParsing) == "table" and _G.PawnLocal.TooltipParsing
    local equip = parsing and parsing.Equip
    if type(equip) == "string" then tries[#tries + 1] = equip .. " " .. text end
    for _, line in ipairs(tries) do
        local stats = {}
        local ok, understood = PawnCall(look, regexes, stats, line, false)
        if ok and understood and next(stats) ~= nil then return stats, true end
    end
    return nil, true
end

-- Stats' value on a scale, as Pawn values an item's stats (its weights and normalization, the same basis as an item's
-- value here); nil without Pawn's function or a number
function FM.UpgradeStatsValue(stats, scale)
    local value = PawnFunction("PawnGetItemValue")
    if not (value and type(stats) == "table" and type(scale) == "string") then return nil end
    local ok, total = PawnCall(value, stats, nil, nil, scale, false, false, true)
    return ok and tonumber(total) or nil
end

-- The worn item's equip location in a slot, nil for an empty slot
local function WornEquipLoc(slot)
    if not (GetInventoryItemLink and C_Item and C_Item.GetItemInfoInstant) then return nil end
    local ok, link = pcall(GetInventoryItemLink, "player", slot)
    if not ok or type(link) ~= "string" or FM.IsSecret(link) then return nil end
    local okInfo, _, _, _, equipLoc = pcall(C_Item.GetItemInfoInstant, link)
    if okInfo and type(equipLoc) == "string" and not FM.IsSecret(equipLoc) then return equipLoc end
    return nil
end

-- Whether the character wields a two-hander (FRV-609); read once per session, again after an equipment change
local function WieldsTwoHander()
    if U.twoHander == nil then
        local equipLoc = WornEquipLoc(MAIN_HAND)
        if equipLoc then U.twoHander = equipLoc == "INVTYPE_2HWEAPON" end
    end
    return U.twoHander == true
end
FM.UpgradeWieldsTwoHander = WieldsTwoHander

-- Pawn's own table of a scale (its weights and its two "show upgrades for" options), nil without it
local function PawnScale(scale)
    local common = _G.PawnCommon
    local scales = type(common) == "table" and common.Scales
    local s = type(scales) == "table" and scales[scale]
    return type(s) == "table" and s or nil
end

-- Pawn's rule for a one-hander in the off hand: not on a scale that marks off-hand weapons as unusable
local function OffHandWeapons(scale)
    local s = PawnScale(scale)
    local weight = s and type(s.Values) == "table" and tonumber(s.Values.IsOffHand)
    return not (weight and weight <= (tonumber(_G.PawnIgnoreStatValue) or IGNORED_STAT))
end

-- Whether the character can hold a weapon in each hand (FRV-609): the game's word and the scale's
function FM.UpgradeDualWield(scale)
    if type(CanDualWield) ~= "function" then return false end
    local ok, can = pcall(CanDualWield)
    return ok and not FM.IsSecret(can) and can == true and OffHandWeapons(scale)
end

-- What gear of an equip location would replace on a scale (FRV-244): the value of what you wear there and its link.
-- Of two rings the weaker one; weapons by what your hands hold (FRV-609): a two-hander takes both hands (their values
-- together, the off hand's link as the fourth return), while you wield a two-hander a one-hander or an off-hand item
-- takes it out, else a one-hander goes against the weaker of two hands, or against the main hand where the scale allows
-- no weapon in the off hand. nil when nothing would be replaced (an empty slot: Pawn calls such gear an upgrade when it
-- values it) or no value is known; third return: true while Pawn reads an item still
function FM.UpgradeReplaced(equipLoc, scale)
    local slots = REPLACE_SLOTS[equipLoc]
    if not slots or type(scale) ~= "string" then return nil end
    -- a one-hander or an off-hand item next to a two-hander: the two-hander goes
    if NEXT_TO_TWO_HAND[equipLoc] and WieldsTwoHander() then return WornValue(MAIN_HAND, scale) end
    local value1, link1, wait1 = WornValue(slots[1], scale)
    if wait1 then return nil, nil, true end
    if not slots[2] or (equipLoc == "INVTYPE_WEAPON" and not OffHandWeapons(scale)) then return value1, link1 end
    local value2, link2, wait2 = WornValue(slots[2], scale)
    if wait2 then return nil, nil, true end
    if equipLoc == "INVTYPE_2HWEAPON" then
        if not (value1 or value2) then return nil end
        return (value1 or 0) + (value2 or 0), link1 or link2, nil, link1 and link2 or nil
    end
    if not (value1 and value2) then return nil end -- one of the two is empty: an upgrade for Pawn
    if value2 < value1 then return value2, link2 end
    return value1, link1
end

-- Whether gear of an equip location changes how many hands hold a weapon, the swaps Pawn compares with nothing
-- (FRV-609): a one-hander or an off-hand item while you wield a two-hander, a two-hander while your hands hold
-- something else
local function ChangesHands(equipLoc)
    if NEXT_TO_TWO_HAND[equipLoc] then return WieldsTwoHander() end
    if equipLoc ~= "INVTYPE_2HWEAPON" or WieldsTwoHander() then return false end
    return (WornEquipLoc(MAIN_HAND) or WornEquipLoc(OFF_HAND)) ~= nil
end

-- A weapon or off-hand item that is no upgrade on a scale whatever the numbers say (FRV-609): the scale gives it no
-- points (a type it marks as unusable is worth 0), Pawn's options of the scale hide its one- or two-handers, or an
-- off-hand weapon you cannot wield next to another
local function Barred(equipLoc, scale, value)
    if value <= 0 then return true end
    local s = PawnScale(scale)
    if s and equipLoc == "INVTYPE_2HWEAPON" and s.DoNotShow2HUpgrades then return true end
    if s and NEXT_TO_TWO_HAND[equipLoc] and s.DoNotShow1HUpgrades then return true end
    return equipLoc == "INVTYPE_WEAPONOFFHAND" and not FM.UpgradeDualWield(scale)
end

-- The entry of a weapon or off-hand item on a scale Pawn gives it no upgrade for (FRV-609; old, link, link2:
-- FM.UpgradeReplaced) and whether it is one after all: Pawn compares nothing across one and two hands, so there its
-- value against what leaves your hands decides by Pawn's own 0.5%. What you wield worth nothing on the scale (a
-- two-hander on a scale for a shield) counts like an empty slot: no %, the gain the whole value (old = 0 tells the two
-- apart). Every one of them has an entry, so none is left out of the list
local function HandEntry(equipLoc, scale, value, old, link, link2)
    local e = { value = value, old = old or 0, replaces = link, replaces2 = link2,
        barred = Barred(equipLoc, scale, value) or nil }
    if e.old > 0 then
        e.pct = (value - e.old) / e.old
    elseif value <= 0 then
        e.pct = 0
    end
    if e.barred or not ChangesHands(equipLoc) or (e.pct and e.pct < MIN_PCT) then return e, false end
    if e.pct then
        e.gain = value - e.old
    else
        e.empty, e.gain = true, value
    end
    return e, true
end

-- Pawn's score of a loaded row, one PawnIsItemAnUpgrade call for every visible scale: row.scores[scaleName] =
-- { pct (a fraction; nil without one), empty (no %: an empty slot, or with old = 0 a worn item worth nothing on the
-- scale), replaces (the item it replaces), value (the unenchanted value on that scale), gain (the value above the
-- replaced item's: value without a %, else value * pct / (1 + pct), as Pawn's % is (value - old) / old) }; for each visible scale it is no upgrade for row.worse[scaleName] = { pct (its
-- value against what it would replace, FM.UpgradeReplaced; 0 or below, or above where Pawn's own rules say no: not
-- your best armor type, under 0.5%), replaces, value } (FRV-244), a weapon or an off-hand item HandEntry's (FRV-609: an
-- upgrade across one and two hands goes to row.scores); and the scale in use's fields on the row. Returns true when the
-- item is an upgrade for a visible scale, false when it is none (or the class can never equip it), nil to try again
-- later (Pawn not ready, or no item data yet); second: whether a worse entry was made. inUse: the scale in use when the
-- caller knows it (the worker reads Pawn's scales once per frame), else FM.UpgradeScale(); visible: Pawn's visible
-- scales when the caller has read them
function FM.UpgradeScore(row, inUse, visible)
    if type(row) ~= "table" or type(row.link) ~= "string" then return false end
    inUse = inUse or FM.UpgradeScale()
    if not inUse then return nil end
    local getData, isUpgrade = PawnFunction("PawnGetItemData"), PawnFunction("PawnIsItemAnUpgrade")
    if not (getData and isUpgrade) then return nil end
    local ok, item = PawnCall(getData, row.link)
    if not ok then return false end
    if type(item) ~= "table" then return nil end
    if item.CanEquip == false then
        row.scores = {}
        return false -- Pawn: this class can never use this type of item (for a hunter wands, maces, plate, shields)
    end
    local okUpgrade, upgrades = PawnCall(isUpgrade, item)
    if not okUpgrade then return false end
    local big = tonumber(_G.PawnBigUpgradeThreshold) or 100
    local getValue = PawnFunction("PawnGetSingleValueFromItem")
    local scores, any = {}, false
    for _, e in ipairs(type(upgrades) == "table" and upgrades or {}) do
        local pct = type(e) == "table" and tonumber(e.PercentUpgrade)
        if pct and type(e.ScaleName) == "string" and getValue then
            -- the second return: the unenchanted value, the one Pawn's % is made of
            local okValue, _, value = PawnCall(getValue, item, e.ScaleName)
            value = okValue and tonumber(value) or nil
            if value then
                local s = { value = value, replaces = e.ExistingItemLink }
                if pct >= big then
                    -- no number from Pawn: an empty slot (or one of two ring slots), or worn gear worth nothing on the
                    -- scale (FRV-884). While Pawn tracks upgrades per scale (its option) it says the same, without the
                    -- item, for gear worth nothing and for a one-hander against two worn weapons with points: what you
                    -- wear tells, and against points there is a % (under Pawn's 0.5% no upgrade: the worse entry below)
                    local old, link, wait = FM.UpgradeReplaced(row.equipLoc, e.ScaleName)
                    if wait then return nil end -- not read by Pawn yet: asked again later
                    s.replaces = link or s.replaces
                    if old and old > 0 then
                        s.pct, s.gain = (value - old) / old, value - old
                        if s.pct < MIN_PCT then s = nil end
                    else
                        s.empty, s.gain, s.old = true, value, s.replaces and 0 or nil
                    end
                else
                    s.pct, s.gain = pct, value * pct / (1 + pct)
                end
                if s then
                    scores[e.ScaleName] = s
                    any = true
                end
            end
        end
    end
    -- the visible scales it is no upgrade for (FRV-244): its % against what it would replace
    local worse, other, waiting = {}, false, false
    for _, s in ipairs(getValue and (visible or VisibleScales()) or {}) do
        if not scores[s.name] then
            local okValue, _, value = PawnCall(getValue, item, s.name)
            value = okValue and tonumber(value) or nil
            local old, link, wait, link2 = FM.UpgradeReplaced(row.equipLoc, s.name)
            if wait then waiting = true end
            if value and not wait and (NEXT_TO_TWO_HAND[row.equipLoc] or row.equipLoc == "INVTYPE_2HWEAPON") then
                local entry, up = HandEntry(row.equipLoc, s.name, value, old, link, link2)
                if up then
                    scores[s.name], any = entry, true
                else
                    worse[s.name], other = entry, true
                end
            elseif value and old and old > 0 then
                worse[s.name] = { pct = (value - old) / old, value = value, replaces = link }
                other = true
            end
        end
    end
    -- what you wear is not read by Pawn yet: no answer now (Pawn itself answers nothing then), asked again later
    if waiting and not any and not other then return nil end
    row.scores, row.worse = scores, worse
    ApplyScale(row, inUse)
    return any, other
end

---------------------------------------------------------------- candidates

local function EquipLoc(itemID)
    local instant = C_Item and C_Item.GetItemInfoInstant
    if not instant then return nil end
    local ok, _, _, _, equipLoc = pcall(instant, itemID)
    if not ok or type(equipLoc) ~= "string" then return nil end
    return equipLoc
end

-- The listings of a bonus key that can still run (offer.t: when they were seen, else age): the cheapest of them on the row
-- (a row of the gear you own is always there)
local function Current(row, age)
    if row.owned then return true end
    local best, n = nil, 0
    for _, offer in ipairs(row.offers) do
        if (offer.t and FM.Now() - offer.t or age) <= (BAND_MAX_AGE[offer.band] or BAND_MAX_AGE[0]) then
            n = n + (offer.n or 0)
            if not best or offer.buyout < best.buyout or (offer.buyout == best.buyout and offer.band > best.band) then
                best = offer
            end
        end
    end
    if not best then return false end
    row.variant, row.price, row.band, row.n, row.listT = best.variant, best.buyout, best.band, n, best.t
    return true
end

-- Weapons and armor of a slot the tab lists: its equip location, else nil
local function ListedSlot(key, itemID)
    local equipLoc = itemID and FM.IsGear and FM.IsGear(key) and EquipLoc(itemID)
    if equipLoc and not SKIP_SLOTS[equipLoc] then return equipLoc end
    return nil
end

-- The rows of the latest snapshot: one per gear key and bonus key; a row whose id the session scored already keeps
-- its item data and scores (they do not depend on the price)
local function AHRows(t)
    local r = FM.R()
    local list = {}
    local age = FM.Now() - t
    for key in pairs(r.last.fp) do
        local itemID = FM.ItemIDFromKey(key)
        local equipLoc = ListedSlot(key, itemID)
        if equipLoc then
            local offersOf, order = {}, {}
            for _, listing in ipairs(FM.GearListings(key) or {}) do
                local offers = offersOf[listing.bonus]
                if not offers then
                    offers = {}
                    offersOf[listing.bonus] = offers
                    order[#order + 1] = listing.bonus
                end
                offers[#offers + 1] = listing
            end
            for _, bonus in ipairs(order) do
                local id = key .. ":" .. bonus
                local row = U.byId[id] or { key = key, bonus = bonus, id = id, itemID = itemID, equipLoc = equipLoc }
                row.offers = offersOf[bonus]
                if Current(row, age) then list[#list + 1] = row end
            end
        end
    end
    return list
end

-- The readings of the gear you own (trade/sources/Owned.lua), nearest first: an item in two places is listed at the first
local function OwnedReadings()
    local bank, bankAt, bankOpen
    if FM.BankGear then bank, bankAt, bankOpen = FM.BankGear() end
    local account, accountAt
    if FM.AccountGear then account, accountAt = FM.AccountGear() end
    return {
        { place = "bags", gear = FM.BagGear and FM.BagGear() or nil, live = true },
        { place = "bank", gear = bank, at = bankAt, live = bankOpen and true or false },
        { place = "account", gear = account, at = accountAt, live = false },
    }
end

-- Whether a reading changed since the rows were made (each reading is the same table until it changes)
local function OwnedChanged(readings)
    local before = U.ownReadings
    if not before then return true end
    for i, reading in ipairs(readings) do
        if reading.gear ~= before[i].gear or reading.live ~= before[i].live or reading.at ~= before[i].at then return true end
    end
    return false
end

-- The rows of the gear you own (FRV-206): one per item and bonus key, at the nearest place (bags, bank, account bank);
-- equipped items are in no reading. A row the session scored already keeps its item data and scores
local function OwnedRows(readings)
    local list, seen = {}, {}
    for _, reading in ipairs(readings) do
        local entries = {}
        for entry in pairs(reading.gear or {}) do entries[#entries + 1] = entry end
        table_sort(entries) -- the same variant of an item each time
        for _, entry in ipairs(entries) do
            local key, variant = entry:match("^(%d+)/([%d:]*)$")
            local itemID = key and tonumber(key)
            local equipLoc = itemID and ListedSlot(key, itemID)
            if equipLoc then
                local bonus = FM.GearBonusKey(variant)
                local id = key .. ":" .. bonus .. ":own"
                if not seen[id] then
                    seen[id] = true
                    local row = U.byId[id] or { key = key, bonus = bonus, id = id, itemID = itemID, equipLoc = equipLoc,
                        owned = true, variant = variant }
                    row.place, row.seenAt, row.live = reading.place, reading.at, reading.live
                    list[#list + 1] = row
                end
            end
        end
    end
    return list
end

-- The run works for other rows or another filter from its next frame on (Plan)
local Schedule
local function Replan()
    if not run then return end
    run.queue = nil
    if run.asleep then Schedule(0) end
end

-- The rows follow the latest snapshot and the gear you own; true while there is anything to list (a snapshot with
-- gear data, or gear you own). The rows there are stay until Refresh (now) where the trigger of what changed is not
-- ticked: the scan's or the feed's for the listings, "Level, gear and farming" for the gear you own (FRV-950)
local function Sync(now)
    local t = FM.GearSnapshot and FM.GearSnapshot()
    local all = now or not U.list or (t ~= nil) ~= (U.t ~= nil)
    local ahChanged = (all or FM.AutoTrigger(FM.DataCause())) and (U.t ~= t or not U.ah)
    local readings = (all or FM.AutoTrigger("gear")) and OwnedReadings()
    local ownChanged = readings and (not U.own or OwnedChanged(readings))
    if ahChanged or ownChanged then
        if U.list then U.why = U.why or ahChanged and FM.DataCause() or "gear" end
        if ahChanged then U.t, U.ah = t, t and AHRows(t) or {} end
        if ownChanged then U.own, U.ownReadings = OwnedRows(readings), readings end
        local list, byId = {}, {}
        for _, part in ipairs({ U.ah, U.own }) do
            for _, row in ipairs(part) do
                byId[row.id] = row
                list[#list + 1] = row
            end
        end
        table_sort(list, function(a, b) return a.id < b.id end)
        U.list, U.byId, U.moved = list, byId, true
        Replan()
        Bump()
    end
    return t ~= nil or #U.list > 0
end

-- The age of the rows' snapshot (0 without one: then every row is of the gear you own)
local function SnapshotAge()
    return U.t and (FM.Now() - U.t) or 0
end

-- The snapshot the rows are of: without its trigger ticked an older one than the latest until Refresh; the latest before
-- there are rows
function FM.UpgradesSnapshot()
    if U.list then return U.t end
    return FM.GearSnapshot and FM.GearSnapshot()
end

-- One row per item and bonus key of the latest snapshot that the tab can list, with its cheapest listing still
-- running, and one per item and bonus key of the gear you own (FRV-206); nil while there is neither
function FM.UpgradeCandidates()
    if not Sync() then return nil end
    local age = SnapshotAge()
    local out = {}
    for _, row in ipairs(U.list) do
        if Current(row, age) then out[#out + 1] = row end
    end
    return out
end

---------------------------------------------------------------- loading, wearing, scoring

local function PlayerLevel()
    local level = UnitLevel and UnitLevel("player")
    if FM.IsSecret(level) or type(level) ~= "number" then return nil end
    return level
end

local function Worn()
    if U.worn then return U.worn end
    local worn = {}
    if GetInventoryItemID then
        for slot = 1, 19 do
            local ok, id = pcall(GetInventoryItemID, "player", slot)
            if ok and type(id) == "number" and not FM.IsSecret(id) then worn[id] = true end
        end
    end
    U.worn = worn
    return worn
end

-- Whether the character can wear it, by the game: a class-only item or an untrained weapon skill (only for an item
-- of its level or under, what CanUseItem says above it is not known), a unique item it already wears. row.unique = the
-- item is unique: no two of it in both hands (FRV-609)
local function Wearable(row, level)
    if level and row.minLevel <= level and C_PlayerInfo and C_PlayerInfo.CanUseItem then
        local ok, usable = pcall(C_PlayerInfo.CanUseItem, row.itemID)
        if ok and usable == false then return false end
    end
    if C_Item and C_Item.GetItemUniquenessByID then
        local ok, unique = pcall(C_Item.GetItemUniquenessByID, row.itemID)
        row.unique = ok and unique == true or nil
        if row.unique and Worn()[row.itemID] then return false end
    end
    return true
end

-- What the client says of the row's variant (C_Item.GetItemInfo of its link): name, link, rarity, required level; nil
-- while it has not loaded the item
local function ReadRow(row, level)
    local info = C_Item and C_Item.GetItemInfo
    if not info then return nil end
    local ok, name, link, quality, _, minLevel = FM.TimingCall(run and run.timing, "info", "infoms", info,
        FM.GearLink(row.key, row.variant, level))
    if not ok or type(name) ~= "string" or name == "" or type(link) ~= "string" or FM.IsSecret(name) or FM.IsSecret(link)
        or FM.IsSecret(quality) or FM.IsSecret(minLevel) then
        return nil
    end
    return name, link, tonumber(quality) or 0, tonumber(minLevel) or 0
end

-- The row's item data from the client; true once loaded. Its required level and rarity are kept for the item (FRV-571)
local function LoadRow(row, level)
    local name, link, quality, minLevel = ReadRow(row, level)
    if not name then return false end
    row.name, row.link, row.quality, row.minLevel, row.unseen = name, link, quality, minLevel, nil
    row.tooHigh = level ~= nil and row.minLevel > level or nil
    if FM.GearInfoLearn(row.itemID, minLevel, quality) then FM.TimingCount(run and run.timing, "varies") end
    return true
end

-- Gear you own is a set bundle's piece (FRV-605) only with the tab's Set checked
local function OwnedOff(row, filter)
    return row.owned and filter and not filter.set or false
end

-- A one-hander or an off-hand item you own while you wield a two-hander: the other hand of the ones on the AH (FRV-609),
-- worked whatever Set, Level and Rarities say
local function OwnedHand(row)
    return row.owned and NEXT_TO_TWO_HAND[row.equipLoc] and WieldsTwoHander() or false
end

-- Gear you own that nothing needs now: not even loaded
local function Unneeded(row, filter)
    return OwnedOff(row, filter) and not OwnedHand(row)
end

-- minLevel, quality: the item's kept ones for a row that is not loaded (FRV-571)
local function InFilter(row, filter, minLevel, quality)
    if not filter then return true end
    if row.owned and OwnedOff(row, filter) then return false end
    minLevel, quality = minLevel or row.minLevel, quality or row.quality
    if filter.minLevel and minLevel < filter.minLevel then return false end
    if filter.maxLevel and minLevel > filter.maxLevel then return false end
    if type(filter.quality) == "table" and not filter.quality[quality] then return false end
    return true
end

-- A row the worker scores: inside the filter, or a listing of an item the filter names (filter.keys: the favorites
-- and ignored items, which the Gear view of Favorites and Ignored shows whatever Level and Rarities say, FRV-207).
-- Only InFilter picks the Upgrades tab's rows
local function Wanted(row, filter, minLevel, quality)
    if filter and type(filter.keys) == "table" and not row.owned and filter.keys[row.key] then return true end
    if row.owned and OwnedHand(row) then return true end
    return InFilter(row, filter, minLevel, quality)
end

-- What a row is to this filter: "done" = the worker did what it can for it, "out" = the filter does not show it, "in" = to
-- score, "unknown" = nothing tells its required level and rarity before it is loaded. A row that is not loaded goes by
-- its item's kept ones (FM.GearInfo) and is not loaded when they are outside; one a run took as unknown (row.unseen) is
-- loaded whatever was learned since, so each variant of an item is read once before the item alone decides
local function StateOf(row, filter)
    if row.dropped then return "done" end
    if row.owned and Unneeded(row, filter) then return "out" end
    if row.link then
        if not Wanted(row, filter) then return "out" end
        return row.scored and "done" or "in"
    end
    if nodata[row.itemID] then return "done" end
    local minLevel, quality
    if not row.unseen then minLevel, quality = FM.GearInfo(row.itemID) end
    if not minLevel then return "unknown" end
    return Wanted(row, filter, minLevel, quality) and "in" or "out"
end

-- Nothing more to do for this row under this filter
local function Resolved(row, filter)
    local state = StateOf(row, filter)
    return state == "done" or state == "out"
end

-- An item's data came after the row was given up, and this filter could show it: it waits for Refresh
local function CameLate(row, filter)
    if nodata[row.itemID] ~= "came" or row.link or row.dropped or row.owned and Unneeded(row, filter) then return false end
    local minLevel, quality = FM.GearInfo(row.itemID)
    return not minLevel or Wanted(row, filter, minLevel, quality)
end

---------------------------------------------------------------- the scoring run

-- The run goes on after delay seconds; only the last timer counts
local Slice
function Schedule(delay)
    local mine = run
    mine.seq = mine.seq + 1
    mine.asleep = delay > 0
    local seq = mine.seq
    C_Timer.After(delay, function()
        if run == mine and mine.seq == seq then Slice() end
    end)
end

-- The rows left to do for the run's filter: the ones inside it, then the ones nothing is known of yet. The waits stay
-- (their items are asked for already), their rows come back with the queue. The counter counts only rows that can matter,
-- and what is done stays done
local function Plan()
    local inside, unknown, done = {}, {}, 0
    for _, row in ipairs(U.list or {}) do
        local state = StateOf(row, run.filter)
        if state == "in" then
            inside[#inside + 1] = row
        elseif state == "unknown" then
            unknown[#unknown + 1] = row
            row.unseen = true
        elseif state == "done" and (not row.dropped or row.link and Wanted(row, run.filter)) then
            done = done + 1
        end
    end
    for _, row in ipairs(unknown) do inside[#inside + 1] = row end
    for _, wait in pairs(run.waits) do wait.rows = {} end
    run.queue, run.index, run.ready, run.readyAt, run.pawn, run.pawnAt, run.loading = inside, 1, {}, 1, {}, 1, 0
    if not run.planned then progress.done, run.planned = done, true end
    progress.total = progress.done + #inside
end

local function Done(n)
    progress.done = progress.done + (n or 1)
end

-- The row waits for its item's data, which is asked for once for all its rows
local function Wait(row, now)
    local wait = run.waits[row.itemID]
    if not wait then
        wait = { itemID = row.itemID, rows = {}, asks = 0 }
        run.waits[row.itemID] = wait
    end
    wait.rows[#wait.rows + 1] = row
    run.loading = run.loading + 1
    if wait.at or wait.queued then return end
    if wait.asks == 0 then
        wait.queued = true
        run.ask[#run.ask + 1] = wait
    else
        -- answered, and still not readable: asked again a little later
        wait.at = now + LOAD_WAITS[math_min(wait.asks, #LOAD_WAITS)]
        run.dueAt = math_min(run.dueAt, wait.at)
    end
end

-- One of the LOADS_OPEN requests is free again
local function Close(wait)
    if wait.open then run.open, wait.open = run.open - 1, nil end
    wait.at = nil
end

-- Asks the client for the item. Its event can come before the request returns, so everything is noted first
local function Ask(wait, now)
    wait.asks = wait.asks + 1
    wait.at = now + LOAD_WAITS[math_min(wait.asks, #LOAD_WAITS)]
    run.dueAt = math_min(run.dueAt, wait.at)
    if wait.asks == 1 then
        FM.TimingCount(run.timing, "asked", #wait.rows)
        -- (an item asked for again no longer holds up the others)
        wait.open = true
        run.open = run.open + 1
    end
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, wait.itemID) end
end

-- The rows of a wait leave it: to be read (there = their item's data is here), else done without it
local function Release(wait, there)
    Close(wait)
    if there then
        for _, row in ipairs(wait.rows) do run.ready[#run.ready + 1] = row end
        wait.answered, wait.queued = true, nil
    end
    run.loading = run.loading - #wait.rows
    if not there then
        Done(#wait.rows)
        FM.TimingCount(run.timing, "nodata", #wait.rows)
        run.waits[wait.itemID] = nil
    end
    wait.rows = {}
end

-- The requests that are due: first the items without an answer in their time (the event may have been missed: looked at
-- once), then new ones
local function Requests(now, level)
    local asked = 0
    if now >= run.dueAt then
        local dueAt = math.huge
        for itemID, wait in pairs(run.waits) do
            if wait.at and wait.at <= now and asked < LOADS_PER_SLICE then
                Close(wait)
                if not wait.rows[1] then
                    run.waits[itemID] = nil -- no row asks for it any more
                elseif ReadRow(wait.rows[1], level) then
                    Release(wait, true)
                elseif wait.asks >= #LOAD_WAITS or (wait.asks >= LOAD_ASKS
                    and (wait.answered or now - answeredAt >= LOAD_QUIET)) then
                    nodata[itemID] = true
                    Release(wait, false)
                else
                    asked = asked + 1
                    Ask(wait, now)
                end
            end
            if wait.at then dueAt = math_min(dueAt, wait.at) end
        end
        run.dueAt = dueAt
    end
    while run.askAt <= #run.ask and asked < LOADS_PER_SLICE and run.open < LOADS_OPEN do
        local wait = run.ask[run.askAt]
        run.askAt = run.askAt + 1
        wait.queued = nil
        if wait.rows[1] and not wait.at then -- (no row: the filter or the rows changed, or it is answered already)
            asked = asked + 1
            Ask(wait, now)
        end
    end
end

-- The client has (or does not have: success false) an item's data
local function Answered(itemID, success)
    if FM.IsSecret(itemID) or FM.IsSecret(success) then return end
    answeredAt = GetTime()
    if nodata[itemID] and success ~= false then
        -- an answer after the item was given up: its rows are left to do again, once the run is over with the trigger of
        -- late item data ticked; else they wait for Refresh
        if run then
            nodata[itemID] = nil
            Replan()
        else
            local on = FM.LateDataOn()
            nodata[itemID] = not on and "came" or nil
            if U.list then
                if on then U.why = U.why or "late" end
                FM.UpgradesLateData()
            end
        end
        return
    end
    local wait = run and run.waits[itemID]
    if not wait then return end
    if success == false then
        for _, row in ipairs(wait.rows) do row.dropped = true end -- no such item
    end
    Release(wait, success ~= false)
    if run.asleep then Schedule(0) end
end
FM.On("ITEM_DATA_LOAD_RESULT", Answered)
FM.On("GET_ITEM_INFO_RECEIVED", Answered)

-- One step of a row: loads it, then scores it, as far as the client and Pawn have their data
local function Process(row, now, level, inUse, visible)
    if Resolved(row, run.filter) then return Done() end
    if (row.retryAt or 0) > now then -- Pawn is asked again for it, also by a queue made again
        run.pawn[#run.pawn + 1] = row
        return
    end
    if not row.link then
        local wait = run.waits[row.itemID]
        local asked = wait and (wait.at or wait.queued)
        local cached = C_Item and C_Item.IsItemDataCachedByID
        if not asked and cached and not (wait and wait.answered) then -- (an answered item is read whatever this says)
            local ok, there = pcall(cached, row.itemID)
            asked = ok and there == false
        end
        if asked or not LoadRow(row, level) then return Wait(row, now) end
        FM.TimingCount(run.timing, "loaded")
        if not Wearable(row, level) then
            row.dropped = true
            return Done()
        end
        if not Wanted(row, run.filter) then return Done() end
    end
    local result, other = FM.UpgradeScore(row, inUse, visible)
    if result == nil then
        row.tries = (row.tries or 0) + 1
        if row.tries < PAWN_TRIES then
            row.retryAt = now + PAWN_RETRY
            run.pawn[#run.pawn + 1] = row
            return
        end
        result = false
    end
    row.scored, row.upgrade, row.retryAt = true, result, nil
    FM.TimingCount(run.timing, "scored")
    -- no upgrade for any visible scale and nothing it would replace (or never wearable): no row; no upgrade but
    -- wearable: a row of the tab's Upgrade unchecked (FRV-244)
    if not result and not other then row.dropped = true end
    Done()
end

-- The next row with something to do now: one whose data came, one Pawn is asked for again, then the queue; nil: none
local function NextRow(now)
    if not run.queue then return nil end
    local row = run.ready[run.readyAt]
    if row then
        run.readyAt = run.readyAt + 1
        return row
    end
    row = run.pawn[run.pawnAt]
    if row and row.retryAt <= now then
        run.pawnAt = run.pawnAt + 1
        return row
    end
    row = run.queue[run.index]
    if row then run.index = run.index + 1 end
    return row
end

-- The same set of keys (nil counts as none)
local function SameKeys(a, b)
    a, b = type(a) == "table" and a or {}, type(b) == "table" and b or {}
    for k in pairs(a) do
        if not b[k] then return false end
    end
    for k in pairs(b) do
        if not a[k] then return false end
    end
    return true
end

local function SameFilter(a, b)
    if a == b then return true end
    if not a or not b then return false end
    if a.minLevel ~= b.minLevel or a.maxLevel ~= b.maxLevel then return false end
    if (a.set and true or false) ~= (b.set and true or false) then return false end -- the owned rows' work (FRV-605)
    if not SameKeys(a.keys, b.keys) then return false end
    local qa, qb = type(a.quality) == "table" and a.quality or nil, type(b.quality) == "table" and b.quality or nil
    if (qa == nil) ~= (qb == nil) then return false end
    for q, on in pairs(qa or {}) do
        if (on and true or false) ~= (qb[q] and true or false) then return false end
    end
    for q, on in pairs(qb or {}) do
        if (on and true or false) ~= (qa[q] and true or false) then return false end
    end
    return true
end

local function HasWork(filter)
    for _, row in ipairs(U.list or {}) do
        if not Resolved(row, filter) then return true end
    end
    return false
end

-- Ends the run's record (/ffm perf, FRV-564) with its rows and those whose level and rarity are inside its filters
local function Timed(timing, list, filter)
    if not timing then return end
    local inside = 0
    for _, row in ipairs(list) do
        if row.link and Wanted(row, filter) then inside = inside + 1 end
    end
    FM.TimingCount(timing, "rows", #list)
    FM.TimingCount(timing, "inside", inside)
    FM.TimingDone(timing)
end

-- One frame of the run, within the frame's time the marketplace's sliced work shares (FM.FrameTimeLeft, FRV-567)
function Slice()
    local mine, timing = run, run.timing
    mine.asleep = false
    FM.TimingIn(timing)
    -- Pawn's scale in use and its visible scales, once per frame; without one (Pawn gone) nothing is scored
    local inUse = FM.UpgradeScale(mine.filter and mine.filter.scale)
    local visible = VisibleScales()
    if not inUse then
        run = nil
        return
    end
    local now, level = GetTime(), PlayerLevel()
    if not mine.queue then Plan() end
    Requests(now, level)
    repeat
        local row = NextRow(now)
        if row then Process(row, now, level, inUse, visible) end
    until not row or FM.FrameTimeLeft() == false
    local more = not mine.queue or mine.ready[mine.readyAt] or mine.queue[mine.index]
    local pawn = mine.pawn[mine.pawnAt]
    mine.waiting = not more and not pawn and mine.loading > 0
    if not more and not pawn and mine.loading == 0 then
        local list = U.list or {} -- (drawing the table may start the next run)
        run = nil
        Bump()
        RefreshShownTable()
        Timed(timing, list, mine.filter)
        return
    end
    if now >= mine.refreshAt then
        mine.refreshAt = now + REFRESH_SECONDS
        Bump()
        RefreshShownTable()
        if run ~= mine then return end -- given up meanwhile
        more = more or not mine.queue -- drawing the table found new rows or gear: they are planned in the next frame
    end
    FM.TimingOut(timing)
    if more or (mine.ask[mine.askAt] and mine.open < LOADS_OPEN) then return Schedule(0) end
    local at = pawn and math_min(mine.dueAt, pawn.retryAt) or mine.dueAt
    Schedule(math_max(0, at - now))
end

-- Loads and scores the rows inside filter = { minLevel, maxLevel, quality = { [n] = true }, keys = { [key] = true } }
-- (the item's required level and rarity; keys: items scored whatever their level and rarity, FRV-207), in the frame's
-- shared time. A row whose item's kept level and rarity are outside is not even loaded (FRV-571); Slots is no part of it:
-- the Cost-Benefit of every row is worked out over all slots. Returns true while it works, else false and why
-- (FM.UpgradeScale's reason, "nosnapshot", or nil when everything inside the filter is done). It works for the filter at
-- the last change of the data or Refresh: another one shows what is scored already and waits for the rest (FRV-673,
-- FM.UpgradeWaits)
function FM.EnsureUpgrades(filter)
    local scale, why = FM.UpgradeScale(filter and filter.scale)
    if not scale then return false, why end
    if not Sync() then return false, "nosnapshot" end
    if not U.applied or U.moved then U.applied, U.moved = { filter = filter }, nil end
    filter = U.applied.filter
    if run then
        if not SameFilter(run.filter, filter) then
            run.filter = filter
            Replan()
        end
        U.why = nil -- (it takes what changed meanwhile along)
        return true
    end
    cause, U.why = U.why or "tab", nil
    if not HasWork(filter) then return false end
    local now = GetTime() -- since: the Upgrades tab dims its list only for a run that lasts (FRV-293)
    run = { filter = filter, waits = {}, ask = {}, askAt = 1, open = 0, dueAt = math.huge, seq = 0, since = now,
        refreshAt = now + REFRESH_SECONDS, timing = FM.TimingStart("upgrades", cause) }
    Plan()
    Schedule(0)
    return true
end

-- What the rows do not have yet for this filter (FM.TabWaits): a change that waits for Refresh, gear inside the filter
-- that no run scores; nil: nothing
function FM.UpgradeWaits(filter)
    if not U.list then return nil end
    if U.stale then return U.stale end
    if U.t ~= (FM.GearSnapshot and FM.GearSnapshot()) and not FM.AutoTrigger(FM.DataCause()) then return "newer AH data" end
    local applied = U.applied and U.applied.filter
    for _, row in ipairs(U.list) do
        if not Resolved(row, filter) and not (run and not Resolved(row, applied)) then return "filters changed" end
    end
    for _, row in ipairs(U.list) do
        if CameLate(row, filter) then return "item data that came late" end
    end
    return nil
end

-- What the scores are made of changed and waits for Refresh ("Pawn's scales changed"); nil: nothing
function FM.UpgradesStaleWhy()
    return U.stale
end

function FM.UpgradesBusy()
    return run ~= nil
end

-- What started the scoring that runs, or the last one (a word of FM.TIMING_WHY), for the loader (FRV-950)
function FM.UpgradesCause()
    return cause
end

-- When the scoring that runs started (GetTime()); nil while none runs. A change of the filter keeps its run
function FM.UpgradesBusySince()
    return run and run.since or nil
end

-- How far the work of the last filter is: rows done and all rows that can matter to it (inside it, or not known yet)
function FM.UpgradesProgress()
    return progress.done, progress.total
end

-- Whether the scoring waits for nothing but the client's item data (the loader's text, FRV-572)
function FM.UpgradesLoading()
    return run ~= nil and run.waiting == true
end

-- The scored rows inside filter that are upgrades for the scale filter.scale (FM.UpgradeScale's choice), with that
-- scale's pct, empty, replaces, value and gain on each row; with filter.all (the tab's Upgrade unchecked, FRV-244)
-- also the rows that are none, with their worse entry (row.noUp); also while more rows are still being scored.
-- Another scale than the last one scores nothing again: the rows are read from the session's results
-- (FM.upgradesVersion goes up). With filter.set (the tab's Set, FRV-289) each row's numbers count what its swap does to
-- the set bonuses (FM.UpgradeSetApply: an upgrade can become none and the other way round); second return then: the
-- rows of set pieces inside the filter, upgrades or not, for the bundles (FM.UpgradeSetBundles), the gear you own among
-- them. Gear you own is never in the first return (FRV-605: nothing to buy). While you wield a two-hander (FRV-609) a
-- one-hander or an off-hand item counts with the best other hand you own (FM.UpgradePartnerEntry: row.partner; when you
-- own none row.alone); third return then: what your hands hold and own (FM.UpgradeHands) with rows = those rows inside the
-- filter, upgrades or not, for the pairs to buy (FM.UpgradePairs)
function FM.UpgradeRows(filter)
    local rows = {}
    local scale = FM.UpgradeScale(filter and filter.scale)
    if not scale or not Sync() then return rows end
    if scale ~= U.scale then
        U.scale = scale
        Bump()
    end
    local all = filter and filter.all or false
    local sets = (filter and filter.set and FM.UpgradeSetApply and FM.UpgradeSetOfItem) and true or false
    local pieces = sets and {} or nil
    local hands = FM.UpgradeHands and FM.UpgradeHands(scale) or nil
    if hands then hands.sets, hands.rows = sets, {} end
    local age = SnapshotAge()
    for _, row in ipairs(U.list) do
        local hand = hands and not row.owned and NEXT_TO_TWO_HAND[row.equipLoc] or false
        if row.scored and not row.dropped and InFilter(row, filter) and Current(row, age)
            and ApplyScale(row, scale, all or sets or hand) then
            if hand then
                hands.rows[#hands.rows + 1] = row
                local pair = FM.UpgradePartnerEntry(row, scale, hands)
                if pair then
                    row.pct, row.empty, row.value, row.gain, row.noUp = pair.pct, pair.empty, pair.value, pair.gain, pair.noUp
                    row.old, row.partner, row.hand = pair.old, pair.partner, pair.hand
                else
                    local entry = row.scores[scale] or (row.worse and row.worse[scale])
                    row.alone = not (entry and entry.barred) or nil -- a barred one counts with no other hand at all
                end
            end
            if sets then
                FM.UpgradeSetApply(row, scale)
                if FM.UpgradeSetOfItem(row.itemID) then pieces[#pieces + 1] = row end
            end
            if not row.owned and (all or not row.noUp) then rows[#rows + 1] = row end
        end
    end
    return rows, pieces, hands
end

-- The scored rows that cost nothing: the gear you own and the listings the buy window bought this snapshot (FRV-609: the
-- other hand of a weapon, trade/UpgradePairs.lua)
function FM.UpgradeYours()
    local rows = {}
    for _, row in ipairs(U.list or {}) do
        if row.scored and not row.dropped and (row.owned or (FM.UpgradeBought and FM.UpgradeBought(row))) then
            rows[#rows + 1] = row
        end
    end
    return rows
end

-- The AH rows of these items (keys = { [key] = true }; FRV-207, the Gear view of Favorites and Ignored): every
-- listing of the latest snapshot that can still run, whatever the filter, scored or not (row.scored, row.dropped: no
-- upgrade, not wearable or not loaded, row.scores per scale). nil while there is nothing to list
function FM.UpgradeRowsOf(keys)
    if type(keys) ~= "table" or not Sync() then return nil end
    local age = SnapshotAge()
    local rows = {}
    for _, row in ipairs(U.list) do
        if not row.owned and keys[row.key] and Current(row, age) then rows[#rows + 1] = row end
    end
    return rows
end

---------------------------------------------------------------- Cost-Benefit

-- The median of a list of prices, rounded to whole copper; nil for none
function FM.MedianPrice(prices)
    local count = #prices
    if count == 0 then return nil end
    table_sort(prices)
    local median
    if count % 2 == 1 then
        median = prices[(count + 1) / 2]
    else
        median = (prices[count / 2] + prices[count / 2 + 1]) / 2
    end
    return math_floor(median + 0.5)
end

-- Cost-Benefit of rows (each with price in copper and gain, Pawn's value gained): typical = the median price
-- (rounded to whole copper); row.cbRaw = gain / (price + typical); row.cb = cbRaw as a whole % of the largest one
-- (the best row is 100, a row above 0 is at least 1). The typical price added keeps a cheap small upgrade from
-- pushing every other row down: a row far cheaper than usual is ranked by what it gives, a far dearer one by what
-- it gives per gold. The caller passes the rows after the level and rarity filters and before the name search, so
-- the search changes no number. extra (FRV-289: the set bundles, their summed prices): rows worked out with the same
-- typical price, which stays the rows' own (the extra rows' own only when there are no rows), and in the same scale of
-- 100. typical (FRV-609): the typical price to use when there are no rows (the pairs' own, FM.UpgradePairs). Returns
-- typical (nil without rows)
function FM.CostBenefit(rows, extra, typical)
    local prices = {}
    for i, row in ipairs(rows or {}) do prices[i] = row.price or 0 end
    if #prices > 0 or not typical then
        if #prices == 0 then
            for i, row in ipairs(extra or {}) do prices[i] = row.price or 0 end
        end
        typical = FM.MedianPrice(prices)
        if not typical then return nil end
    end
    local best = 0
    for _, list in ipairs({ rows, extra or {} }) do
        for _, row in ipairs(list) do
            local cost = (row.price or 0) + typical
            row.cbRaw = cost > 0 and (row.gain or 0) / cost or 0
            if row.cbRaw > best then best = row.cbRaw end
        end
    end
    for _, list in ipairs({ rows, extra or {} }) do
        for _, row in ipairs(list) do
            if best > 0 and row.cbRaw > 0 then
                row.cb = math_max(1, math_floor(row.cbRaw / best * 100 + 0.5))
            else
                row.cb = 0
            end
        end
    end
    return typical
end

---------------------------------------------------------------- staleness

-- The session's results go: the rows are loaded and scored again when the tab asks
local function Clear()
    U.t, U.ah, U.own, U.ownReadings, U.list, U.byId, U.worn, U.wornValue = nil, nil, nil, nil, nil, {}, nil, {}
    U.twoHander, U.applied, U.moved, U.stale, U.staleData = nil, nil, nil, nil, nil
    if FM.UpgradeSetsReset then FM.UpgradeSetsReset() end -- what you wear and the sets' bonuses read again (FRV-289)
    run = nil -- given up with its open waits
    progress.done, progress.total = 0, 0
    Bump()
end
local function Reset(why)
    Clear()
    U.why = why
    RefreshShownTable()
end
FM.ResetUpgrades = function() Reset() end

-- Refresh on the Upgrades tab and the Gear views (FRV-673): the latest snapshot, the gear you own and the tab's filter
-- from now on; everything is scored again only when what you wear, your level or Pawn's scales changed
-- (why: a word of FM.TIMING_WHY, Refresh without one)
function FM.RefreshUpgrades(why)
    if U.stale then Clear() end
    U.why = why or "refresh"
    Sync(true)
    U.applied = nil
    nodata = {} -- items given up without their data are asked for again
    Bump()
end

local resetPending = false
local function ResetSoon(why)
    if resetPending then return end
    resetPending = true
    -- one reset after a swap of several slots; the level and the gear are read again a second later
    C_Timer.After(RESET_DELAY, function()
        resetPending = false
        Reset(why)
    end)
end

-- What the scores are made of changed (why): it waits for Refresh while there are rows. Your gear and level are data
-- (data: its cause, "gear" or "level"): with the trigger "Level, gear and farming" ticked they score again by themselves
-- (FRV-950); Pawn's scales are a setting, which never does (FRV-673)
local function Moved(why, data)
    if not U.list or data and FM.AutoTrigger(data) then return ResetSoon(U.list and data) end
    U.staleData = U.staleData or data
    if U.stale == why then return end
    U.stale = why
    RefreshShownTable()
end

-- The tab is shown: gear or a level that changed while its trigger was not ticked, once it is (FM.TableEnsure)
function FM.UpgradesCatchUp()
    if U.staleData and FM.AutoTrigger(U.staleData) then ResetSoon(U.staleData) end
end

FM.On("PLAYER_EQUIPMENT_CHANGED", function() Moved("your gear changed", "gear") end)
FM.On("PLAYER_LEVEL_UP", function() Moved("your level changed", "level") end)

-- The gear you own moved (FRV-206), or item data came after its item was given up (FRV-572): the tab, while it shows,
-- follows a little later (once for a burst of bag changes; the account bank is saved a second after the bank opens,
-- scan/Characters.lua)
local followPending = false
local function FollowSoon()
    if followPending or not (C_Timer and C_Timer.After) then return end
    followPending = true
    C_Timer.After(1.2, function()
        followPending = false
        if FM.TableTabShown and FM.TableTabShown() == "upgrades" and FM.RefreshTable then FM.RefreshTable() end
    end)
end
for _, event in ipairs({ "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED" }) do
    FM.On(event, FollowSoon)
end
FM.UpgradesLateData = FollowSoon

-- Pawn calls its global PawnResetTooltips whenever a scale or an option changes (a scale ticked or unticked, its
-- weights changed): hooked once Pawn is loaded
local pawnHooked = false
local function HookPawn()
    if pawnHooked or not PawnFunction("PawnResetTooltips") or not hooksecurefunc then return end
    pawnHooked = true
    hooksecurefunc("PawnResetTooltips", function() Moved("Pawn's scales changed") end)
end

FM.On("PLAYER_LOGIN", HookPawn)
FM.On("ADDON_LOADED", function(name)
    if name == "Pawn" then HookPawn() end
end)

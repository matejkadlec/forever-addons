local _, FM = ...

-- The Upgrades tab of the marketplace (FRV-203, FRV-205; Epic FRV-190): the gear on the Auction House the logged-in
-- character can wear and that beats what it wears now, as the Pawn AddOn scores it. trade/Upgrades.lua holds the data
-- and every Pawn call; this file holds the tab's columns, filters, texts and row tooltip as FM fields (the marketplace's
-- files in ui/table/ have only the branches that call them). Loaded before them.
--   * Columns: Item (the name with its suffix), Slot, Lvl, Price (always in full coins), Upgrade (Pawn's %),
--     Cost-Benefit (FM.CostBenefit, the best row of the list = 100%)
--   * Filters: the search box (the name with its suffix), Level [min] - [max] (not saved: your level - 5 to your level
--     + 1 again after a /reload or a level-up), Rarities and Slots (dropdowns of checkboxes, saved), Spec (the scales
--     Pawn shows for this character, only with more than one, saved per character; the spec's name without Pawn's
--     "<class>: ", FRV-244), Upgrade (FRV-244, checked by default: only Pawn's upgrades; unchecked also the wearable gear
--     that is none, its Upgrade in grey, no Cost-Benefit), BIS and BCS (FRV-605, never both checked: BIS the biggest
--     upgrade of each slot, checked by default; BCS the best deal of each slot, the "BiS" of 1.100 to 1.153) and Set
--     (FRV-289, checked by default), all saved
--   * Cost-Benefit is worked out over the upgrade rows after Level and Rarities, for the chosen scale; Slots, the
--     search, Upgrade, BIS and BCS only pick which of them show, so they change no number
--   * Set (FRV-289, trade/UpgradeSets.lua): a row's Upgrade and Cost-Benefit count the item set bonuses its swap reaches
--     or breaks, and set bundles are listed: pieces of one set that reach a bonus only together, one row with their
--     names ("Beaststalker's Bindings + Gloves + Belt"), slots and summed price (the best per set and bonus count; BIS
--     and BCS show one in place of the rows of its slots when it beats them); unchecked, Pawn's own numbers
--   * Weapons (FRV-609, trade/UpgradePairs.lua) count by what both hands hold: a two-hander against both of yours; while
--     you wield a two-hander a one-hander or an off-hand item with the best other hand you own, and two listings that
--     beat it together are one row ("Sword + Shield"), listed and bought as a set bundle, whatever Set says
--   * Red = out of reach now: a price above your gold, a required level above yours
--   * A row whose listing the buy window found gone (ui/UpgradeBuy.lua, FRV-204) is grey until the next snapshot
--   * Gear you own (bags, bank, account bank) is never a row (FRV-605; the "Owned" checkbox of FRV-206 is gone): with
--     Set it is a piece of a set bundle that costs nothing, so a bundle costs only its listings; next to a two-hander
--     it is a weapon's other hand (FRV-609)
--   * The Gear view of Favorites and Ignored (FRV-207): a dropdown left of Refresh switches those tabs between
--     "Marketplace" (their market table) and "Gear" (their gear with this tab's columns, FM.GearViewRows), saved per tab

local type = type
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_abs = math.abs
local math_max = math.max
local math_min = math.min
local string_format = string.format
local string_find = string.find
local string_lower = string.lower
local table_sort = table.sort
local table_concat = table.concat

local GREY = "|cFF9D9D9D"
local GREEN = "|cFF33FF66"
local RED = "|cFFFF5555"
local ORANGE = "|cFFFF9933"
local WHITE = "|cFFFFFFFF"
local LABEL = "|cFFB0B0B0"
local COIN_G, COIN_S, COIN_C = "|cFFFFD700g|r", "|cFFC7C7CFs|r", "|cFFEDA55Fc|r" -- the table's coin colors
local HINT_R, HINT_G, HINT_B = 0.4, 0.75, 1 -- the light blue of the click hints
local FAVORITE = " |A:auctionhouse-icon-favorite:13:13|a"
local STALE_AGE = 3600 -- from this age of the latest snapshot on, a line above the list says its listings are old
local LEVEL_MIN, LEVEL_MAX = 1, 60
local EMPTY_SORT = 1e9 -- an upgrade with no % (row.empty) sorts above every %, among those by the points it adds
local TOP_PCT, TOP_FROM = "999%+", 999.5 -- the Upgrade column from 1000% (as rounded) on, and with no % (FRV-960)
local PLACE_TEXT = { bags = "bags", bank = "bank", account = "account bank" }
local BAND_TEXT = { [0] = "Short (under 30 minutes)", [1] = "Medium (30 minutes to 2 hours)", [2] = "Long (2 to 12 hours)",
    [3] = "Very long (12 to 48 hours)" }

-- The slots the tab can list in the character sheet's order (trinkets, shirts and tabards never: trade/Upgrades.lua).
-- The name is the game's own (_G[equipLoc], as Blizzard names a slot); the English one stands in without it. Slots of
-- the same name (Chest and Robe, Ranged and its right-hand kind) are one entry of the Slots dropdown
local SLOTS = {
    { "INVTYPE_HEAD", "Head" }, { "INVTYPE_NECK", "Neck" }, { "INVTYPE_SHOULDER", "Shoulder" }, { "INVTYPE_CLOAK", "Back" },
    { "INVTYPE_CHEST", "Chest" }, { "INVTYPE_ROBE", "Chest" }, { "INVTYPE_WRIST", "Wrist" }, { "INVTYPE_HAND", "Hands" },
    { "INVTYPE_WAIST", "Waist" }, { "INVTYPE_LEGS", "Legs" }, { "INVTYPE_FEET", "Feet" }, { "INVTYPE_FINGER", "Finger" },
    { "INVTYPE_WEAPON", "One-Hand" }, { "INVTYPE_2HWEAPON", "Two-Hand" }, { "INVTYPE_WEAPONMAINHAND", "Main Hand" },
    { "INVTYPE_WEAPONOFFHAND", "Off Hand" }, { "INVTYPE_SHIELD", "Off Hand" }, { "INVTYPE_HOLDABLE", "Held In Off-hand" },
    { "INVTYPE_RANGED", "Ranged" }, { "INVTYPE_RANGEDRIGHT", "Ranged" }, { "INVTYPE_THROWN", "Thrown" },
    { "INVTYPE_RELIC", "Relic" },
}
local SLOT_ORDER, SLOT_ENGLISH = {}, {}
for i, s in ipairs(SLOTS) do SLOT_ORDER[s[1]], SLOT_ENGLISH[s[1]] = i, s[2] end
-- the slots it never lists have a name too, for the Gear view of Favorites and Ignored (FRV-207), but no place in Slots
SLOT_ENGLISH.INVTYPE_TRINKET, SLOT_ENGLISH.INVTYPE_BODY, SLOT_ENGLISH.INVTYPE_TABARD = "Trinket", "Shirt", "Tabard"

local function Settings()
    return FM.GetSettings()
end

local function Clamp(level)
    return math_max(LEVEL_MIN, math_min(LEVEL_MAX, math_floor(level)))
end

-- "5m", "1h", "3h 12m"
local function Age(seconds)
    local minutes = math_floor(math_max(0, seconds) / 60)
    if minutes < 60 then return minutes .. "m" end
    local hours, rest = math_floor(minutes / 60), minutes % 60
    if rest == 0 then return hours .. "h" end
    return string_format("%dh %dm", hours, rest)
end

-- The text without its color codes (a row found gone shows all grey)
local function Plain(text)
    return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local function PlayerMoney()
    local money = GetMoney and GetMoney()
    if FM.IsSecret(money) or type(money) ~= "number" then return nil end
    return money
end

-- 13315 -> "1g 33s 15c" (never without the copper, unlike the table's short form), "33s 15c", "15c"; the coin letters
-- in the table's coin colors, the digits in color when one is given
function FM.MoneyFull(copper, color)
    if type(copper) ~= "number" then return GREY .. "-|r" end
    copper = math_floor(copper + 0.5)
    local negative = copper < 0
    copper = math_abs(copper)
    local g, s, c = math_floor(copper / 10000), math_floor((copper % 10000) / 100), copper % 100
    local text
    if g > 0 then
        text = string_format("%d%s %02d%s %02d%s", g, COIN_G, s, COIN_S, c, COIN_C)
    elseif s > 0 then
        text = string_format("%d%s %02d%s", s, COIN_S, c, COIN_C)
    else
        text = string_format("%d%s", c, COIN_C)
    end
    if negative then text = RED .. "-|r" .. text end
    return (color or "") .. text .. (color and "|r" or "")
end

-- An item quality's color code ("|cff1eff00"), white without one
local function QualityHex(quality)
    local q = tonumber(quality)
    if q and C_Item and C_Item.GetItemQualityColor then
        local ok, _, _, _, hex = pcall(C_Item.GetItemQualityColor, q)
        if ok and type(hex) == "string" and not FM.IsSecret(hex) then return "|c" .. hex end
    end
    local colors = _G.ITEM_QUALITY_COLORS
    local c = q and type(colors) == "table" and colors[q]
    if type(c) == "table" and type(c.hex) == "string" then return c.hex end
    return WHITE
end

local function RowName(row)
    return row.name or (FM.GetName and FM.GetName(row.key)) or tostring(row.key)
end

-- A row's quality: its variant's from the client once loaded, else the item's (the same for every suffix: the client's
-- or the saved one, FRV-275, core/Store.lua)
local function RowQuality(row)
    return row.quality or (FM.ItemQuality and FM.ItemQuality(row.key)) or nil
end

---------------------------------------------------------------- slots

-- A slot's name as the game writes it: "Head", "One-Hand"
function FM.UpgradeSlotName(equipLoc)
    local name = type(equipLoc) == "string" and _G[equipLoc]
    if type(name) == "string" and name ~= "" and not FM.IsSecret(name) then return name end
    return SLOT_ENGLISH[equipLoc] or tostring(equipLoc or "?")
end

-- The Slots dropdown's entries: { { name, locs = { equipLoc, ... } }, ... } in the character sheet's order, slots of
-- the same name in one entry
local slotGroups
local function SlotGroups()
    if slotGroups then return slotGroups end
    local list, byName = {}, {}
    for _, s in ipairs(SLOTS) do
        local name = FM.UpgradeSlotName(s[1])
        local group = byName[name]
        if not group then
            group = { name = name, locs = {} }
            byName[name] = group
            list[#list + 1] = group
        end
        group.locs[#group.locs + 1] = s[1]
    end
    slotGroups = list
    return list
end
FM.UpgradeSlotGroups = SlotGroups

-- The player is a Hunter (UnitClass's class file name; false while it cannot be read)
local function PlayerIsHunter()
    if not UnitClass then return false end
    local ok, _, classFile = pcall(UnitClass, "player")
    return ok and not FM.IsSecret(classFile) and classFile == "HUNTER"
end

-- A slot's default (FRV-358): every slot is checked, but Thrown not for a Hunter, whose shots need a bow, gun or
-- crossbow (with a thrown weapon only Throw is left, while Pawn scores it as an upgrade). Read for the character
-- logged in, so on All characters each class keeps its own default
local function SlotDefault(equipLoc)
    return not (equipLoc == "INVTYPE_THROWN" and PlayerIsHunter())
end

-- Whether a slot is listed (Slots: true or false is the player's choice, nil the default; one the dropdown does not
-- know always is)
local function SlotOn(equipLoc)
    local t = Settings().upgradeSlots
    local choice
    if type(t) == "table" then choice = t[equipLoc] end
    if choice == nil then return SlotDefault(equipLoc) end
    return choice ~= false
end

local function GroupOn(group)
    return SlotOn(group.locs[1])
end

-- A check or uncheck that differs from the default of the character logged in is kept as the choice (true or false),
-- so it wins over the default of any class (FRV-358); one that equals it is no choice and keeps nothing (FRV-403: on
-- All characters a Warrior's uncheck and re-check of Thrown saved true, and Hunters listed thrown weapons again)
local function SetGroup(group, on)
    local s = Settings()
    if type(s.upgradeSlots) ~= "table" then s.upgradeSlots = {} end
    on = on and true or false
    for _, loc in ipairs(group.locs) do
        if on == SlotDefault(loc) then
            s.upgradeSlots[loc] = nil
        else
            s.upgradeSlots[loc] = on
        end
    end
end

local THROWN_HUNTER_TIP = "Hunter shots need a bow, gun or crossbow; with a thrown weapon you only have Throw."

-- A Slots entry's tooltip, nil without one: Thrown says why it starts unchecked for a Hunter
local function SlotGroupTip(group)
    if group.locs[1] == "INVTYPE_THROWN" and PlayerIsHunter() then return THROWN_HUNTER_TIP end
    return nil
end

-- "Slots", or "Slots: 3" while not all are checked
function FM.UpgradeSlotsText()
    local on, all = 0, 0
    for _, group in ipairs(SlotGroups()) do
        all = all + 1
        if GroupOn(group) then on = on + 1 end
    end
    if on == all then return "Slots" end
    return "Slots: " .. on
end

---------------------------------------------------------------- the filter

local function RarityOn(quality)
    local t = Settings().upgradeRarities
    local on = type(t) == "table" and t[quality]
    if on == nil then return quality >= 2 end -- the default: Uncommon to Legendary
    return on == true
end

local function SetRarity(quality, on)
    local s = Settings()
    if type(s.upgradeRarities) ~= "table" then
        s.upgradeRarities = {}
        for q = 0, 5 do s.upgradeRarities[q] = RarityOn(q) end
    end
    s.upgradeRarities[quality] = on and true or false
end

-- The level range typed in, until a /reload or a level-up: { min, max, at = the character level it was typed at }
local levelRange

-- Level [min] - [max]: the range typed in, else the character's level - 5 to its level + 1 (within 1 to 60; 1 to 60
-- while the level cannot be read)
function FM.UpgradesLevelRange()
    local level = FM.PlayerLevel and FM.PlayerLevel()
    if levelRange and levelRange.at == level then return levelRange.min, levelRange.max end
    levelRange = nil
    if not level then return LEVEL_MIN, LEVEL_MAX end
    return Clamp(level - 5), Clamp(level + 1)
end

-- A range typed in (a box left empty keeps its value; the two the other way round are swapped). Returns the range
function FM.UpgradesSetLevelRange(min, max)
    local oldMin, oldMax = FM.UpgradesLevelRange()
    min, max = Clamp(tonumber(min) or oldMin), Clamp(tonumber(max) or oldMax)
    if min > max then min, max = max, min end
    levelRange = { min = min, max = max, at = FM.PlayerLevel and FM.PlayerLevel() }
    return min, max
end

-- The range typed in as it is kept, nil while there is none: what the settings' Defaults drops and its Undo brings back
-- (ui/SettingsDefaults.lua)
function FM.UpgradesTypedRange()
    FM.UpgradesLevelRange() -- (one typed before a level-up is none any more)
    return levelRange
end
function FM.UpgradesSetTypedRange(range)
    levelRange = range
end

-- The logged-in character's own record (R.charInfo[key], scan/Characters.lua), nil until its GUID is known
local function CharRecord()
    local r = FM.R and FM.R()
    if not (r and type(r.charInfo) == "table" and FM.PlayerGUID and FM.PlayerName) then return nil end
    local guid = FM.PlayerGUID()
    local info = r.charInfo[FM.PlayerName()]
    if guid and type(info) == "table" and info.guid == guid then return info end
    return nil
end

local sessionScale -- the chosen scale while the character's record cannot be written yet

-- The scale chosen in the Spec dropdown (Pawn's name of it), saved per character: a scale of one class means nothing
-- to another. nil: none chosen (FM.UpgradeScale then takes the first visible one, as for a saved one Pawn no longer
-- shows)
function FM.UpgradeScaleChoice()
    local info = CharRecord()
    local saved = info and info.upgradeScale or sessionScale
    return type(saved) == "string" and saved or nil
end

function FM.UpgradeSetScale(name)
    sessionScale = name
    local info = CharRecord()
    if info then info.upgradeScale = name end
end

-- "BIS" and "BCS" (FRV-605): which row of each slot the tab shows, "bis" (the biggest upgrade, BIS checked: the
-- default), "bcs" (the best deal, BCS checked) or nil (both unchecked: every row). Never both: BIS wins a saved pair
function FM.UpgradesBestMode()
    local s = Settings()
    if s.upgradeBIS ~= false then return "bis" end
    if s.upgradeBCS == true then return "bcs" end
    return nil
end

-- A click on BIS ("bis") or BCS ("bcs"), on = checked now: they work as a switch, checking one unchecks the other;
-- unchecking one leaves both unchecked (saved). The other key is always written: a character's own settings table of
-- before 1.154 gets a missing key from the account's value only when it is read, which may be BCS on (review round 1)
function FM.UpgradesSetBestMode(mode, on)
    local s = Settings()
    on = on and true or false
    if mode == "bis" then
        s.upgradeBIS, s.upgradeBCS = on, false
    elseif mode == "bcs" then
        s.upgradeBIS, s.upgradeBCS = false, on
    end
end

-- "Upgrade" (FRV-244): only Pawn's upgrades for the chosen spec; on unless unchecked (saved)
function FM.UpgradesOnlyOn()
    return Settings().upgradeOnly ~= false
end

-- "Set" (FRV-289): the item set bonuses count in the numbers, set bundles are listed; on unless unchecked (saved)
function FM.UpgradesSetOn()
    return Settings().upgradeSets ~= false
end

-- The filter of the tab now: { minLevel, maxLevel, quality = { [n] = true }, scale, all, set, keys }
-- (FM.EnsureUpgrades, FM.UpgradeRows); all = Upgrade unchecked: the gear that is no upgrade too (FRV-244); set = Set
-- checked (FRV-289; the gear you own is scored only then, as set pieces, FRV-605, but the other hands you own always
-- while you wield a two-hander, FRV-609); keys = your favorites and ignored
-- items, scored whatever Level and Rarities say for the Gear view of Favorites and Ignored (FRV-207; they pick no row
-- of this tab)
function FM.UpgradesFilter()
    local min, max = FM.UpgradesLevelRange()
    local quality = {}
    for q = 0, 5 do
        if RarityOn(q) then quality[q] = true end
    end
    local keys = {}
    for _, set in ipairs({ Settings().favorites, Settings().excluded }) do
        for key, on in pairs(type(set) == "table" and set or {}) do
            if on then keys[key] = true end
        end
    end
    return { minLevel = min, maxLevel = max, quality = quality, scale = FM.UpgradeScaleChoice(),
        all = not FM.UpgradesOnlyOn(), set = FM.UpgradesSetOn(), keys = keys }
end

---------------------------------------------------------------- the rows

-- Listings found gone at the AH (FRV-204): row id -> the snapshot it was found gone in; grey until the next snapshot.
-- bought: the ones the buy window bought (didBuy; FRV-289): until the next snapshot a set bundle counts them as yours,
-- so it goes on with the pieces still to buy
local gone, bought = {}, {}

function FM.UpgradeMarkGone(row, didBuy)
    if type(row) == "table" and row.id then
        local snapshot = FM.UpgradesSnapshot() or 0
        gone[row.id] = snapshot
        if didBuy then bought[row.id] = snapshot end
    end
end

-- Whether a row's id is marked in marks for the snapshot the rows are of
local function MarkedNow(marks, row)
    local t = type(row) == "table" and row.id and marks[row.id]
    return t ~= nil and t ~= false and t == (FM.UpgradesSnapshot() or 0)
end

function FM.UpgradeGone(row) return MarkedNow(gone, row) end
function FM.UpgradeBought(row) return MarkedNow(bought, row) end

-- The rows by slot name (Chest and Robe are one slot), each slot's list sorted by better, and the names in the order
-- their first row came
local function BySlot(rows, better)
    local bySlot, order = {}, {}
    for _, row in ipairs(rows) do
        local name = FM.UpgradeSlotName(row.equipLoc)
        if not bySlot[name] then
            bySlot[name] = {}
            order[#order + 1] = name
        end
        local list = bySlot[name]
        list[#list + 1] = row
    end
    for _, name in ipairs(order) do table_sort(bySlot[name], better) end
    return bySlot, order
end

-- How many rows of a slot the best of each slot keeps: two for the rings (two ring slots), else one
local function Places(equipLoc)
    return equipLoc == "INVTYPE_FINGER" and 2 or 1
end

-- The slot names a one-hander or an off-hand item has (FRV-609): next to the two-hander you wield they are one place, a
-- row of any of them and a pair for both hands (bothHands) exclude each other, each is measured against the whole
-- two-hander
local function HandNames()
    local names = {}
    for equipLoc in pairs(FM.UPGRADE_NEXT_TO_TWO_HAND) do names[FM.UpgradeSlotName(equipLoc)] = true end
    return names
end

-- BCS's order (FRV-605; the order of "BiS" until 1.153): the higher Cost-Benefit, then the lower price, then the id. A
-- listing found gone at the AH ranks below every one still there, so it never hides one you can buy (review round 1)
local function BetterDeal(a, b)
    local goneA, goneB = FM.UpgradeGone(a), FM.UpgradeGone(b)
    if goneA ~= goneB then return goneB end
    if (a.cbRaw or 0) ~= (b.cbRaw or 0) then return (a.cbRaw or 0) > (b.cbRaw or 0) end
    if (a.price or 0) ~= (b.price or 0) then return (a.price or 0) < (b.price or 0) end
    return tostring(a.id) < tostring(b.id)
end

-- BCS, best cost-benefit (FRV-605: exactly "BiS" of 1.100 to 1.153, "Best per slot" until 1.78): of each slot the row
-- with the highest Cost-Benefit, of the rings the two best. A set bundle (FRV-289) is judged as a whole: it shows when
-- its Cost-Benefit beats the best row of every slot it fills, in place of their rows (a slot one bundle took is not
-- another's); else those slots keep their rows. One that takes your two-hander out (FRV-609: a pair for both hands, a
-- set bundle with a weapon) has to beat the best row of every kind of one-hander and off-hand item
local function BestDealPerSlot(rows, bundles)
    local bySlot, order = BySlot(rows, BetterDeal)
    local taken, out = {}, {}
    local sorted = {}
    for i, b in ipairs(bundles or {}) do sorted[i] = b end
    table_sort(sorted, BetterDeal)
    for _, b in ipairs(sorted) do
        local names, wins = b.bothHands and HandNames() or {}, true
        for _, piece in ipairs(b.pieces) do names[FM.UpgradeSlotName(piece.equipLoc)] = true end
        for name in pairs(names) do
            local best = bySlot[name] and bySlot[name][1]
            if taken[name] or (best and not FM.UpgradeGone(best) and (best.cbRaw or 0) >= (b.cbRaw or 0)) then wins = false end
        end
        if wins then
            for name in pairs(names) do taken[name] = true end
            out[#out + 1] = b
        end
    end
    for _, name in ipairs(order) do
        if not taken[name] then
            local list = bySlot[name]
            local keep = Places(list[1].equipLoc)
            for i = 1, math_min(keep, #list) do out[#out + 1] = list[i] end
        end
    end
    return out
end

-- BIS's order (FRV-605): the biggest upgrade first, the Upgrade column's order: one with no % (you wear nothing there, or
-- what you wear is worth nothing) above every %,
-- among those the larger gain (the Pawn points it adds; within one slot a higher % is a larger gain too, against the
-- same item you wear); then the higher Cost-Benefit, the lower price, the id. A listing found gone at the AH ranks
-- below every one still there
local function BetterUpgrade(a, b)
    local goneA, goneB = FM.UpgradeGone(a), FM.UpgradeGone(b)
    if goneA ~= goneB then return goneB end
    local emptyA, emptyB = a.empty and true or false, b.empty and true or false
    if emptyA ~= emptyB then return emptyA end
    if emptyA then
        if (a.gain or 0) ~= (b.gain or 0) then return (a.gain or 0) > (b.gain or 0) end
    elseif (a.pct or 0) ~= (b.pct or 0) then
        return (a.pct or 0) > (b.pct or 0)
    end
    return BetterDeal(a, b)
end

-- The order BIS judges set bundles in: the larger gain first, then BCS's order
local function BiggerBundle(a, b)
    if (a.gain or 0) ~= (b.gain or 0) then return (a.gain or 0) > (b.gain or 0) end
    return BetterDeal(a, b)
end

-- BIS, best in slot (FRV-605): of each slot the biggest upgrade (BetterUpgrade), of the rings the two best, whatever its
-- price. A set bundle (FRV-289) is judged as a whole against the rows it would take the place of: per slot it fills,
-- as many of that slot's best rows as it puts pieces there (one ring: the best ring, the second stays), a listing found
-- gone counting nothing. It shows when its gain beats their gains summed, in place of all of them at once; else those
-- slots keep their rows. A bundle's gain and a row's are the same measure (Pawn points over what you wear in those
-- slots, on the chosen scale, the set bonuses counted), so the sum is what buying those rows would give. The bundles
-- with the larger gain are judged first; a place one bundle took is not another's. Next to the two-hander you wield
-- (FRV-609) the one-handers and off-hand items are no sum: each is measured against the whole two-hander, so a pair for
-- both hands has to beat the best single one of them, and takes the place of them all
local function BestUpgradePerSlot(rows, bundles)
    local bySlot, order = BySlot(rows, BetterUpgrade)
    local taken, out = {}, {} -- slot name -> the places bundles took (from its best row down)
    local sorted = {}
    for i, b in ipairs(bundles or {}) do sorted[i] = b end
    table_sort(sorted, BiggerBundle)
    for _, b in ipairs(sorted) do
        local hands = b.bothHands and HandNames() or nil
        local want, places, names = {}, {}, {} -- per slot name: its pieces, its places
        for _, piece in ipairs(b.pieces) do
            local name = FM.UpgradeSlotName(piece.equipLoc)
            if not want[name] then
                names[#names + 1] = name
                want[name], places[name] = 0, Places(piece.equipLoc)
            end
            want[name] = want[name] + 1
        end
        local fits, rivals = true, 0
        for _, name in ipairs(names) do
            local from, n = taken[name] or 0, math_min(want[name], places[name])
            if from + n > places[name] and not (hands and hands[name]) then fits = false end
            local list = not (hands and hands[name]) and bySlot[name] or {}
            for i = from + 1, from + n do
                local row = list[i]
                if row and not FM.UpgradeGone(row) then rivals = rivals + (row.gain or 0) end
            end
        end
        local single = 0 -- the best single one-hander or off-hand item
        for name in pairs(hands or {}) do
            if (taken[name] or 0) > 0 then fits = false end
            local row = bySlot[name] and bySlot[name][1]
            if row and not FM.UpgradeGone(row) and (row.gain or 0) > single then single = row.gain end
        end
        if fits and (b.gain or 0) > rivals + single then
            for _, name in ipairs(names) do taken[name] = (taken[name] or 0) + math_min(want[name], places[name]) end
            for name in pairs(hands or {}) do taken[name] = 1 end
            out[#out + 1] = b
        end
    end
    for _, name in ipairs(order) do
        local list = bySlot[name]
        for i = (taken[name] or 0) + 1, math_min(Places(list[1].equipLoc), #list) do out[#out + 1] = list[i] end
    end
    return out
end

-- The best of each slot among rows (the AH upgrade rows) and bundles (the set bundles, FRV-289, and the pairs for both
-- hands, FRV-609): mode "bis" (BIS), "bcs" (BCS), else every row and bundle (FRV-605; the tests call it with rows of
-- their own)
function FM.UpgradeBestPerSlot(rows, bundles, mode)
    if mode == "bis" then return BestUpgradePerSlot(rows, bundles) end
    if mode == "bcs" then return BestDealPerSlot(rows, bundles) end
    local out = {}
    for _, row in ipairs(rows or {}) do out[#out + 1] = row end
    for _, row in ipairs(bundles or {}) do out[#out + 1] = row end
    return out
end

-- A bundle's name (FRV-289): its pieces' names, the words they all start with once ("Beaststalker's Bindings + Gloves +
-- Belt"); every name keeps a word of its own, names with no first word in common are joined in full
local function BundleName(pieces)
    local names, words = {}, {}
    for i, piece in ipairs(pieces) do
        names[i] = RowName(piece)
        words[i] = {}
        for word in names[i]:gmatch("%S+") do words[i][#words[i] + 1] = word end
    end
    local common = #words[1]
    for i = 1, #words do
        local n = 0
        while n < common and n < #words[i] and words[i][n + 1] == words[1][n + 1] do n = n + 1 end
        common = math_min(n, #words[i] - 1)
    end
    if common <= 0 then return table_concat(names, " + ") end
    local parts = { names[1] }
    for i = 2, #words do parts[i] = table_concat(words[i], " ", common + 1) end
    return table_concat(parts, " + ")
end

-- A bundle row ready for the table (FRV-289; a pair for both hands, FRV-609): its pieces in the Slot column's order, its
-- name, its first piece's icon
local function PrepareBundle(row)
    table_sort(row.pieces, function(a, b)
        local sa, sb = SLOT_ORDER[a.equipLoc] or #SLOTS + 1, SLOT_ORDER[b.equipLoc] or #SLOTS + 1
        if sa ~= sb then return sa < sb end
        return tostring(a.id) < tostring(b.id)
    end)
    row.name = BundleName(row.pieces)
    row.iconKey = row.pieces[1] and row.pieces[1].key or nil
end

local shown = { typical = nil } -- the list shown: its typical price (the row tooltip's workings)

-- The marketplace shows Pawn's numbers now: the Upgrades tab, or Favorites or Ignored in their Gear view (FRV-207)
local function GearShown()
    local tab = FM.TableTabShown and FM.TableTabShown()
    return tab == "upgrades" or ((tab == "favs" or tab == "ignored") and FM.TableViewOf(tab) == "gear")
end

local retryPending = false
-- Pawn is still starting up: the tab looks again a second later
local function RetrySoon()
    if retryPending or not (C_Timer and C_Timer.After) then return end
    retryPending = true
    C_Timer.After(1, function()
        retryPending = false
        if GearShown() and FM.RefreshTable then FM.RefreshTable() end
    end)
end

-- The scored rows inside the filter and the AH upgrade rows among them with their Cost-Benefit (the typical price kept
-- for the row tooltip); gear that is no upgrade (FRV-244) has none. With Set (FRV-289) also the set bundles, made of the
-- set pieces inside the filter that are not ignored and not found gone (a piece the buy window bought stays, as yours;
-- the gear you own is a piece too, never a row: FRV-605), their Cost-Benefit on the same typical price and scale of
-- 100 as the rows'. While you wield a two-hander also the pairs for both hands (FRV-609, FM.UpgradePairs), made of the
-- listings not ignored, not found gone and not bought (a bought one is the other hand you own); a pair that is a set
-- bundle already shows once
local function ScoredRows(filter)
    local rows, pieces, hands = FM.UpgradeRows(filter)
    local listed = {}
    for _, row in ipairs(rows) do
        if row.noUp then
            row.cb, row.cbRaw = nil, nil
        else
            listed[#listed + 1] = row
        end
    end
    shown.typical = FM.CostBenefit(listed)
    local bundles = {}
    if pieces and pieces[1] and FM.UpgradeSetBundles then
        local usable = {}
        for _, row in ipairs(pieces) do
            if not (FM.IsExcluded and FM.IsExcluded(row.key)) and (not FM.UpgradeGone(row) or FM.UpgradeBought(row)) then
                usable[#usable + 1] = row
            end
        end
        bundles = FM.UpgradeSetBundles(usable, FM.UpgradeScale(filter.scale), shown.typical)
    end
    local extra, typical = {}, nil
    for i, row in ipairs(bundles) do extra[i] = row end
    if hands and FM.UpgradePairs then
        local usable, known = {}, {}
        for _, row in ipairs(hands.rows) do
            if not (FM.IsExcluded and FM.IsExcluded(row.key)) and not FM.UpgradeGone(row) then usable[#usable + 1] = row end
        end
        for _, row in ipairs(bundles) do
            if #row.pieces == 2 then known[FM.UpgradePairId(row.pieces[1], row.pieces[2])] = true end
        end
        local weapons, best
        weapons, best, typical = FM.UpgradePairs(hands, usable, shown.typical, FM.UpgradesBestMode(), SlotOn)
        for _, row in ipairs(weapons) do
            if not known[row.id] then
                bundles[#bundles + 1] = row
                extra[#extra + 1] = row
            end
        end
        extra[#extra + 1] = best -- the pair with the best Cost-Benefit, shown or not: the list's 100% counts it
    end
    if extra[1] then
        for _, row in ipairs(bundles) do PrepareBundle(row) end
        shown.typical = FM.CostBenefit(listed, extra, typical)
    end
    return rows, bundles
end

-- The tab's rows (ui/table/Rows.lua BuildRows): the scored upgrades on the AH inside Level and Rarities for the chosen
-- scale (with Upgrade unchecked also the wearable gear that is none, FRV-244), their Cost-Benefit worked out over the
-- upgrade rows of them, then only those of the checked slots, not ignored, whose name with its suffix has needle (lower
-- case; nil = every name), and with BIS the biggest upgrade of each slot, with BCS the best deal (FRV-605). The gear
-- that is no upgrade has no Cost-Benefit and stays out of the typical price, so it changes no number of the upgrades;
-- BIS and BCS leave it listed. The gear you own is never a row (FRV-605). With Set the set bundles (FRV-289), and the
-- pairs for both hands (FRV-609), whose every slot is checked and whose name has needle, judged as a whole by BIS or BCS.
-- Starts the scoring the data asks for (FM.EnsureUpgrades); gear a changed filter takes in waits (FM.UpgradesWaits)
function FM.UpgradesTabRows(needle)
    local filter = FM.UpgradesFilter()
    local _, why = FM.EnsureUpgrades(filter)
    if why == "notready" then RetrySoon() end
    local rows, bundles = ScoredRows(filter)
    local ah, rest = {}, {}
    for _, row in ipairs(rows) do
        if SlotOn(row.equipLoc) and not (FM.IsExcluded and FM.IsExcluded(row.key))
            and (not needle or string_find(string_lower(row.name or ""), needle, 1, true)) then
            local list = row.noUp and rest or ah
            list[#list + 1] = row
        end
    end
    local sets = {}
    for _, row in ipairs(bundles) do
        local on = not needle or string_find(string_lower(row.name or ""), needle, 1, true)
        for _, piece in ipairs(row.pieces) do
            if not SlotOn(piece.equipLoc) then on = false end
        end
        if on then sets[#sets + 1] = row end
    end
    ah = FM.UpgradeBestPerSlot(ah, sets, FM.UpgradesBestMode())
    for _, row in ipairs(rest) do ah[#ah + 1] = row end
    return ah
end

---------------------------------------------------------------- columns

-- A cell of a row found gone: all grey
local function Shown(row, text)
    if FM.UpgradeGone(row) then return GREY .. Plain(text) .. "|r" end
    return text
end

-- Where a piece you own is: "bags", "bank", "account bank" (FRV-206; a set bundle's piece, FRV-289)
function FM.UpgradePlaceText(row)
    return PLACE_TEXT[row.place] or tostring(row.place or "?")
end

local function ItemCell(row)
    if row.bundle then return QualityHex(row.quality) .. RowName(row) .. "|r" end -- a set bundle (FRV-289)
    if FM.UpgradeGone(row) then return GREY .. RowName(row) .. " (gone)|r" end
    return QualityHex(RowQuality(row)) .. RowName(row) .. "|r"
        .. ((FM.IsFavorite and FM.IsFavorite(row.key)) and FAVORITE or "")
        .. (FM.WatchMark and FM.WatchMark(row.key) or "") -- a price watch of the item (FRV-145)
end

-- Slot: where you wear it; a set bundle (FRV-289) or a pair for both hands (FRV-609) its pieces' slots
local function SlotText(row)
    if not row.bundle then return FM.UpgradeSlotName(row.equipLoc) end
    local names = {}
    for i, piece in ipairs(row.pieces) do names[i] = FM.UpgradeSlotName(piece.equipLoc) end
    return table_concat(names, ", ")
end

-- Lvl: red above your level
local function LevelCell(row)
    local text = tostring(row.minLevel or "?")
    if row.tooHigh then text = RED .. text .. "|r" end
    return Shown(row, text)
end

-- Price: red when it is more than your gold; an item of the Gear view not listed in the latest snapshot: grey "not
-- listed" (FRV-207)
local function PriceCell(row)
    if row.notListed then return GREY .. "not listed|r" end
    local money = PlayerMoney()
    local dear = money and type(row.price) == "number" and row.price > money
    return Shown(row, FM.MoneyFull(row.price, dear and RED or nil))
end

-- Whether the Upgrade column says "999%+": 1000% and more, or no % at all because you wear nothing there or what you wear is
-- worth nothing on the scale (row.old). Above that a number says only that the worn item is worth almost nothing (FRV-960)
local function TopPct(row)
    return row.empty or type(row.pct) == "number" and row.pct * 100 >= TOP_FROM
end

-- "30%" (rounded as Pawn's tooltip rounds it), "<1%" under 1, "999%+" (TopPct); gear that is no upgrade (FRV-244,
-- row.noUp): its % against what it would replace in grey ("0%", "-12%"). exact: the number also above "999%+", for the row
-- tooltip (a row without a % has its own words there, EmptyText)
function FM.UpgradePctText(row, exact)
    if TopPct(row) and not (exact and row.pct) then return row.noUp and GREY .. TOP_PCT .. "|r" or TOP_PCT end
    if type(row.pct) ~= "number" then return GREY .. "-|r" end
    local value = row.pct * 100
    if row.noUp then
        return GREY .. string_format("%d%%", math_floor(value + 0.5)) .. "|r"
    end
    if value < 1 then return "<1%" end
    return string_format("%.0f%%", value)
end

local UPGRADE_TIP = "Upgrade: how much better the item is than the one you wear in that slot, as Pawn scores it for your spec; a weapon by what both your hands hold. \"999%+\": 1000% or more, or no number at all, because you wear nothing there or what you wear is worth nothing for your spec; the row tooltip says which. Grey (Upgrade unchecked): no upgrade, its % against what it would replace."
local CB_TIP = "Cost-Benefit: how much stronger the item makes you for its price, against the best deal in this list (100%). The row tooltip shows the numbers behind it."

-- 932 px (the window's width less its margins); the default sort is Cost-Benefit, largest first
FM.UPGRADE_COLUMNS = {
    { title = "Item", width = 380, align = "LEFT", text = ItemCell, sort = function(r) return RowName(r) end },
    { title = "Slot", tip = "Slot: where you wear it (sorts in your character sheet's order).", width = 100, align = "LEFT",
        text = function(r) return Shown(r, SlotText(r)) end,
        sort = function(r) return SLOT_ORDER[r.bundle and r.pieces[1].equipLoc or r.equipLoc] or #SLOTS + 1 end },
    { title = "Lvl", tip = "Lvl: the level the item requires (red: above yours).", width = 50, text = LevelCell,
        sort = function(r) return r.minLevel end },
    { title = "Price", tip = "Price: the cheapest buyout of this item with this suffix in the latest snapshot (red: more than your gold). A set bundle or a pair for both hands: its pieces' prices together, the pieces you own at no price.",
        width = 150, text = PriceCell, sort = function(r) return r.price end },
    { title = "Upgrade", tip = UPGRADE_TIP, width = 110, text = function(r) return Shown(r, FM.UpgradePctText(r)) end,
        sort = function(r)
            if r.empty then return EMPTY_SORT + (r.gain or 0) end
            return r.pct
        end },
    { title = "Cost-Benefit", tip = CB_TIP, width = 142, default = true,
        text = function(r) return Shown(r, type(r.cb) == "number" and (r.cb .. "%") or (GREY .. "-|r")) end,
        sort = function(r) return r.cb end },
}

---------------------------------------------------------------- tooltip

local function Line(tip, label, value)
    tip:AddLine(LABEL .. label .. ":|r  " .. (value or ""), 1, 1, 1, true)
end

local function Note(tip, text, color)
    tip:AddLine((color or GREY) .. text .. "|r", 1, 1, 1, true)
end

-- The scale the rows are scored with: its localized name, nil without one. Without a scale FM.UpgradeScale's second
-- value is why ("nopawn", "notready", "noscale"), never a name (FRV-422: the footer read "scale nopawn")
local function ScaleText()
    local scale, localized = FM.UpgradeScale(FM.UpgradeScaleChoice())
    if not scale then return nil end
    return localized
end

-- The localized names of the player's class: what UnitClass says and the class's own name (C_CreatureInfo, the one
-- Pawn's "<class>: <spec>" scale names use)
local function ClassNames()
    local names = {}
    if UnitClass then
        local ok, name, _, classID = pcall(UnitClass, "player")
        if ok and not FM.IsSecret(name) and type(name) == "string" and name ~= "" then names[#names + 1] = name end
        if ok and type(classID) == "number" and not FM.IsSecret(classID) and C_CreatureInfo and C_CreatureInfo.GetClassInfo then
            local okInfo, info = pcall(C_CreatureInfo.GetClassInfo, classID)
            local className = okInfo and type(info) == "table" and info.className
            if not FM.IsSecret(className) and type(className) == "string" and className ~= "" then names[#names + 1] = className end
        end
    end
    return names
end

-- A scale's name for the Spec dropdown (FRV-244): Pawn's "Hunter: Marksmanship" as "Marksmanship" (the prefix is the
-- player's class name and ": "); a scale without that prefix (a custom one) keeps its full name. classNames: the
-- class's names (the tests), else ClassNames()
function FM.UpgradeSpecName(localized, classNames)
    if type(localized) ~= "string" then return localized end
    for _, class in ipairs(classNames or ClassNames()) do
        local prefix = class .. ": "
        if #localized > #prefix and localized:sub(1, #prefix) == prefix then return localized:sub(#prefix + 1) end
    end
    return localized
end

-- What an upgrade replaces, for the tooltip: a link as it is; Pawn's unenchanted item string ("item:11913::::::::53:
-- 1485::11::::::", PawnIsItemAnUpgrade's ExistingItemLink) as the item's link from the client (FRV-244: it showed as that
-- string); "what you wear" while neither is known
local function ReplacedText(replaces)
    if type(replaces) ~= "string" or replaces == "" then return "what you wear" end
    if replaces:find("|H", 1, true) then return replaces end
    if replaces:find("^item:%d") and C_Item and C_Item.GetItemInfo then
        local ok, name, link = pcall(C_Item.GetItemInfo, replaces)
        if ok and type(link) == "string" and link ~= "" and not FM.IsSecret(link) then return link end
        if ok and type(name) == "string" and name ~= "" and not FM.IsSecret(name) then return name end
        return "what you wear"
    end
    return replaces
end
FM.UpgradeReplacedText = ReplacedText -- for the tests

-- A share as Pawn's tooltip rounds it: 0.123 -> "12%"
local function PctPlain(pct)
    return string_format("%d%%", math_floor(pct * 100 + 0.5))
end

-- The set lines of a row or a bundle (FRV-289): per set your pieces now and with the swap, each bonus reached (green) or
-- lost (red) with its Pawn points on the scale, the ones Pawn cannot value (not counted) and those whose piece count
-- is not known; with: "it" or "them"
local function SetLines(tip, changes, with)
    for _, c in ipairs(changes or {}) do
        Line(tip, "Set", string_format("%s: %d %s worn, %d with %s", c.name or "an item set", c.from,
            c.from == 1 and "piece" or "pieces", c.to, with))
        if c.reading then Note(tip, "  its bonuses are not read yet: counted once the game has loaded them") end
        for _, b in ipairs(c.gained) do
            Note(tip, string_format("  + (%d) Set: %s  %+.1f points", b.count, b.text, b.value), GREEN)
        end
        for _, b in ipairs(c.lost) do
            Note(tip, string_format("  - (%d) Set: %s  %+.1f points", b.count, b.text, b.value), RED)
        end
        for _, b in ipairs(c.unvalued) do
            Note(tip, string_format("  %s (%d) Set: %s  not counted: Pawn cannot value this effect", b.lost and "-" or "+",
                b.count, b.text))
        end
        if c.unknown[1] then
            Note(tip, string_format("  %d bonus%s of this set without a known piece count, not counted", #c.unknown,
                #c.unknown == 1 and "" or "es"))
        end
    end
end

-- What both hands hold now (FRV-609): the item a row or a pair replaces, a two-hander's second one after "and"
local function ReplacedBy(row)
    return ReplacedText(row.replaces) .. (row.replaces2 and (" and " .. ReplacedText(row.replaces2)) or "")
end

-- The Upgrade line's text of a row or a bundle with no %: what you wear when it is worth nothing on the scale (row.old:
-- FRV-609, every slot since FRV-884), else empty
local function EmptyText(row, empty)
    if not row.old then return empty end
    local worn = row.bundle and not row.pair and "what they replace" or ReplacedBy(row)
    return "better than " .. worn .. ", worth nothing for your spec"
end

-- Under a row's lines, what its Cost-Benefit is made of: "3.2 Pawn points for 5g" (FRV-551: the number is the column's);
-- without one the points alone where the Upgrade column says "999%+" (FRV-960). Returns whether it has a Cost-Benefit
local function PointsLine(tip, row)
    local points = string_format("%.1f Pawn points", row.gain or 0)
    if type(row.cb) == "number" then
        Note(tip, points .. " for " .. FM.MoneyFull(row.price))
        return true
    end
    if TopPct(row) and not row.noUp then Note(tip, points) end
    return false
end

-- The lines of a set bundle (FRV-289) or a pair for both hands (FRV-609): the pieces with their slots and prices, the
-- price together, the Upgrade, the set lines, what its Cost-Benefit is made of and the level; always with its name first
-- (it has no item tooltip of its own)
local function BundleLines(tip, row)
    local icon
    if C_Item and C_Item.GetItemIconByID and row.pieces[1] then
        local ok, value = pcall(C_Item.GetItemIconByID, row.pieces[1].itemID)
        if ok and (type(value) == "number" or type(value) == "string") and not FM.IsSecret(value) then icon = value end
    end
    tip:AddLine((icon and ("|T" .. icon .. ":16:16|t ") or "") .. QualityHex(row.quality) .. RowName(row) .. "|r")
    tip:AddLine(" ")
    if row.pair then
        Note(tip, "A pair for both hands: together they take the place of your two-hander.")
    else
        Note(tip, string_format("A set bundle: these %d pieces of %s reach a set bonus together that none of them reaches alone.",
            #row.pieces, row.setName or "one set"))
    end
    local owned = false
    for _, piece in ipairs(row.pieces) do
        local price
        if piece.owned then
            owned = true
            price = GREEN .. "owned (" .. FM.UpgradePlaceText(piece) .. ")|r"
        elseif FM.UpgradeBought(piece) then
            owned = true
            price = GREEN .. "bought|r" -- through the buy window, in your mail now
        else
            price = FM.MoneyFull(piece.price)
        end
        tip:AddLine(QualityHex(RowQuality(piece)) .. RowName(piece) .. "|r  " .. GREY .. FM.UpgradeSlotName(piece.equipLoc)
            .. "|r  " .. price, 1, 1, 1, true)
    end
    local money = PlayerMoney()
    local dear = money and type(row.price) == "number" and row.price > money
    Line(tip, "Price", FM.MoneyFull(row.price, dear and RED or nil) .. GREY .. " together"
        .. (owned and ", the pieces you own cost nothing" or "") .. "|r")
    if row.empty then
        Line(tip, "Upgrade", EmptyText(row, "fills empty slots"))
    else
        Line(tip, "Upgrade", Plain(FM.UpgradePctText(row, true)) .. " over "
            .. (row.pair and ReplacedBy(row) or "what they replace"))
    end
    SetLines(tip, row.changes, "them")
    PointsLine(tip, row) -- the Cost-Benefit column's number: what it is made of (FRV-551; the scale is the tab's Pawn dropdown's)
    if row.tooHigh then Note(tip, string_format("Requires level %d", row.minLevel or 0), RED) end
end

-- The tab's own lines of a row's tooltip, with AddLine only, so a sticky window's recorder takes them too (FRV-80);
-- withTitle: the row's name first (a sticky window, where the item's own tooltip is not shown)
function FM.UpgradeTooltipLines(tip, row, withTitle)
    if row.bundle then return BundleLines(tip, row) end
    if withTitle then
        local icon
        if C_Item and C_Item.GetItemIconByID then
            local ok, value = pcall(C_Item.GetItemIconByID, row.itemID)
            if ok and (type(value) == "number" or type(value) == "string") and not FM.IsSecret(value) then icon = value end
        end
        tip:AddLine((icon and ("|T" .. icon .. ":16:16|t ") or "") .. QualityHex(RowQuality(row)) .. RowName(row) .. "|r")
    end
    tip:AddLine(" ")
    if row.notListed then
        Line(tip, "Price", GREY .. "not listed in the latest snapshot|r")
    end -- a listed item's price: the Price column's (FRV-551)
    if row.empty then
        Line(tip, "Upgrade", EmptyText(row, "fills an empty slot"))
    elseif row.notListed then
        Line(tip, "Upgrade", GREY .. "not scored: Pawn scores the listings of the latest snapshot|r")
    elseif row.unscored then
        Line(tip, "Upgrade", GREY .. "not scored: Pawn scores no trinket, shirt or tabard|r")
    elseif row.noUp then
        -- gear that is no upgrade, listed with Upgrade unchecked (FRV-244)
        if type(row.pct) == "number" then
            Line(tip, "Upgrade", GREY .. "none: " .. Plain(FM.UpgradePctText(row, true)) .. " against " .. ReplacedBy(row) .. "|r")
        else
            Line(tip, "Upgrade", GREY .. "none: Pawn shows no such weapon as an upgrade for your spec|r") -- barred (FRV-609)
        end
    elseif row.noUpgrade then
        Line(tip, "Upgrade", GREY .. "none: it does not beat what you wear, or your class cannot use it|r")
    elseif row.scoring then
        Line(tip, "Upgrade", GREY .. (FM.UpgradesBusy() and "not scored yet|r" or "not scored yet, Refresh does it|r"))
    else
        Line(tip, "Upgrade", Plain(FM.UpgradePctText(row, true)) .. " over " .. ReplacedBy(row))
    end
    -- next to a two-hander (FRV-609): the other hand it counts with, or that it counts with none
    if row.partner then
        Note(tip, string_format("Counted with %s in your other hand (%s).", QualityHex(RowQuality(row.partner))
            .. RowName(row.partner) .. "|r" .. GREY, row.partner.owned and FM.UpgradePlaceText(row.partner) or "bought"))
    elseif row.alone then
        Note(tip, "Counted alone: you own nothing you can use in your other hand. Two listings that beat your two-hander together are one row.")
    end
    -- Set (FRV-289): what the swap does to the set bonuses, and Pawn's own % when they change it
    local info = not row.gearView and row.setInfo
    if info then
        if info.delta ~= 0 and not row.empty and type(info.pct) == "number" then
            Note(tip, string_format("%s with the set bonuses; Pawn alone, on its own stats: %s",
                info.delta > 0 and "Higher" or "Lower", PctPlain(info.pct)))
        end
        SetLines(tip, info.changes, "it")
    end
    -- the Cost-Benefit column's number: what it is made of (FRV-551; the scale is the tab's Pawn dropdown's)
    if not PointsLine(tip, row) and row.gearView and (type(row.pct) == "number" or row.empty) then
        -- an upgrade the Upgrades tab does not list now (FRV-207): its Level or Rarities, or an ignored item
        Note(tip, "No Cost-Benefit: the Upgrades tab does not list it now (its Level, Rarities, Slots, BIS or BCS, a set bonus it breaks, or ignored).")
    end
    local snapshot = row.listT or FM.UpgradesSnapshot()
    if BAND_TEXT[row.band] and snapshot then
        Line(tip, "Time left when scanned", BAND_TEXT[row.band] .. ", " .. Age(FM.Now() - snapshot) .. " ago")
    end
    if row.tooHigh then Note(tip, string_format("Requires level %d", row.minLevel or 0), RED) end
    if FM.UpgradeGone(row) then Note(tip, "This listing is gone (sold, cancelled or expired).", ORANGE) end
end

-- The click hints at the bottom of the hover tooltip, one per line (a set bundle, FRV-289: its pieces), each from the
-- help source (FM.GuideHint, FRV-450)
function FM.UpgradeHints(tip, row, tab)
    -- Buy listing at the AH; the game's chat link click wherever Buy listing does not have it (FRV-709)
    local function BuyOrLink(buyable, buyText, linkText)
        buyable = buyable and FM.ahOpen and FM.UpgradeBuyOpen ~= nil
        if buyable then FM.HintLine(tip, FM.GuideHint("upgrade.buy", buyText), HINT_R, HINT_G, HINT_B) end
        FM.HintLine(tip, FM.GuideHint("row.link", linkText, row, tab), HINT_R, HINT_G, HINT_B)
    end
    if type(row) == "table" and row.bundle then
        FM.HintLine(tip, FM.GuideHint("row.search", "search the pieces at the AH", row, tab), HINT_R, HINT_G, HINT_B)
        BuyOrLink(true, "find the next piece's listing and buy it", "link the pieces to chat")
        FM.HintLine(tip, FM.GuideHint("upgrade.tryOn", "try them on"), HINT_R, HINT_G, HINT_B)
        FM.RowCommonHints(tip, row, HINT_R, HINT_G, HINT_B, tab)
        FM.HintLine(tip, FM.GuideHint("row.menu", nil, nil, tab), HINT_R, HINT_G, HINT_B)
        return
    end
    FM.HintLine(tip, FM.GuideHint("row.search", nil, row, tab), HINT_R, HINT_G, HINT_B)
    -- an item of the Gear view that is not listed (FRV-207): no listing to buy, the link alone
    BuyOrLink(not (type(row) == "table" and row.notListed))
    FM.HintLine(tip, FM.GuideHint("upgrade.tryOn"), HINT_R, HINT_G, HINT_B)
    FM.RowCommonHints(tip, row, HINT_R, HINT_G, HINT_B, tab)
    FM.HintLine(tip, FM.GuideHint("row.menu", nil, nil, tab), HINT_R, HINT_G, HINT_B)
end

-- Whether the worn item shows next to the tooltip: Blizzard's rule (Shift, the COMPAREITEMS modifier, or the
-- alwaysCompareItems option; TooltipUtil.ShouldDoItemComparison, Blizzard_SharedXMLGame)
local function Compare()
    if TooltipUtil and TooltipUtil.ShouldDoItemComparison then
        local ok, yes = pcall(TooltipUtil.ShouldDoItemComparison, GameTooltip)
        if ok and not FM.IsSecret(yes) then return yes and true or false end
    end
    return IsShiftKeyDown and IsShiftKeyDown() and true or false -- guide: upgrade.compare
end
FM.TipCompares = Compare -- asked for every item tooltip of ours (FM.ItemTooltip, ui/Tooltip.lua)

-- A row's hover tooltip: the item's own (Pawn adds its lines to it), the tab's lines, the hints (a function that adds
-- them); while Shift is held the worn item next to it (Blizzard's GameTooltip_ShowCompareItem); all of it again when the
-- item's data arrives late (FM.ItemTooltip, ui/Tooltip.lua, FRV-961). Shift pressed or released draws it again
-- through the table's handler (ui/table/Tooltips.lua, FRV-553: one for every tab)
function FM.UpgradeRowTooltip(button, row, hints)
    FM.ItemTooltip(function()
        GameTooltip:SetOwner(button, "ANCHOR_CURSOR_RIGHT", 16, 0) -- next to the pointer, as every row tooltip (FRV-27)
        return button
    end, row.link, function(above)
        if FM.RowTipWidth then FM.RowTipWidth(GameTooltip) end -- the width of every row tooltip (FRV-195)
        local now = button.row -- the Gear view makes its rows anew with every draw: the numbers it shows now
        FM.UpgradeTooltipLines(GameTooltip, now and now.id == row.id and now or row, not above)
        if hints then hints() end
    end)
end

-- Ctrl+click: the item in the Dressing Room (DressUpLink, Blizzard's call for an item link; it does nothing for an item
-- you cannot see on a character, a ring or a neck); a set bundle (FRV-289) every piece, one after the other (the
-- Dressing Room keeps what it shows). Returns true when one showed
function FM.UpgradeTryOn(row)
    if type(row) ~= "table" or type(DressUpLink) ~= "function" then return false end
    if row.bundle then
        local any = false
        for _, piece in ipairs(row.pieces) do
            if FM.UpgradeTryOn(piece) then any = true end
        end
        return any
    end
    if type(row.link) ~= "string" then return false end
    local ok, done = pcall(DressUpLink, row.link)
    return ok and done and true or false
end

-- The pieces of a set bundle you would buy (FRV-289): its listings, in the Slot column's order (not the ones you own or
-- bought through the buy window)
function FM.UpgradeBundleListings(row)
    local out = {}
    for _, piece in ipairs(type(row) == "table" and row.bundle and row.pieces or {}) do
        if not piece.owned and not FM.UpgradeBought(piece) then out[#out + 1] = piece end
    end
    return out
end

---------------------------------------------------------------- lines around the list

-- The text of an empty list, the first case that holds
function FM.UpgradesEmptyText()
    local scale, why = FM.UpgradeScale(FM.UpgradeScaleChoice())
    if scale then why = nil end -- with a scale the second value is its name, no reason (FRV-422)
    if why == "nopawn" then
        return "Upgrades needs the Pawn AddOn, which scores gear for your class and spec. With Pawn installed this tab lists the gear on the Auction House that beats what you wear."
    elseif why == "noscale" then
        return "Pawn shows no scale for this character: open Pawn (/pawn) and tick the scale of your spec."
    elseif why == "notready" then
        return "Waiting for Pawn to start..."
    end
    if not (FM.GearSnapshot and FM.GearSnapshot()) then
        return "No gear data yet: run a deep scan at the Auction House ("
            .. (FM.AHButtonShown("scan") and "the \"FFM: scan\" button" or "/ffm scan") .. ")."
    end
    if FM.UpgradesBusy() then
        if FM.UpgradesOverlayDue() then return "" end -- the overlay's bar says it (FRV-293)
        return FM.UpgradesProgressText(FM.UpgradesProgress())
    end
    if not FM.UpgradesOnlyOn() then return "No gear you can wear in this level range and these rarities right now." end
    return "No upgrades in this level range and these rarities right now."
end

-- What waits for Refresh on the tab, or on a Gear view of Favorites and Ignored (FM.TabWaits): gear of its Level,
-- Rarities and Set that is not scored yet; there only the items' own listings count
local function TabFilter(tab)
    local filter = FM.UpgradesFilter()
    if tab.gearView then filter.minLevel = math.huge else filter.keys = nil end
    return filter
end
function FM.UpgradesWaits(tab)
    return FM.UpgradeWaits(TabFilter(tab))
end

-- What decides which gear it scores (FM.TabInputs, FRV-765): that filter and a change of Pawn's scales
function FM.UpgradesInputs(tab)
    return FM.UpgradesStopped() and FM.UpgradesStoppedInputs(TabFilter(tab)) or { TabFilter(tab), FM.UpgradesStaleWhy() or false }
end

-- The line above the header once the rows' snapshot is an hour old (nil before)
function FM.UpgradesStaleText()
    local r = FM.R and FM.R()
    local t = FM.UpgradesSnapshot() or (r and r.last and r.last.t)
    if type(t) ~= "number" then return nil end
    local age, note = FM.Now() - t, FM.PackGearNote and FM.PackGearNote(t) or ""
    if age < STALE_AGE and note == "" then return nil end
    return ORANGE .. "Listings from a snapshot " .. Age(age) .. " old" .. note .. ": some are sold by now. A deep scan at the Auction House brings fresh ones.|r"
end

-- The footer's note after "1-20 of 214 upgrades": the scale (never cut short, FRV-27)
function FM.UpgradesFooterNote()
    local scale = ScaleText()
    if not scale then return "" end
    return "  ·  scored with Pawn's scale " .. scale .. (FM.ScoringStoppedNote and FM.ScoringStoppedNote() or "")
end

---------------------------------------------------------------- the scoring's progress (FRV-293, FRV-406)
-- While Pawn scores the gear, the list is dimmed under a progress bar: the loader every tab shares since FRV-406
-- (ui/table/Busy.lua), with this text; a scoring that ends within its delay shows nothing

-- The text of the progress: what the scoring waits for (FRV-572), the rows done and all that can matter, with thousands
-- separators
function FM.UpgradesProgressText(done, total)
    return string_format("%s %s / %s", FM.UpgradesLoading and FM.UpgradesLoading() and "Waiting for the game's item data..."
        or "Scoring gear with Pawn...", FM.FormatCount(done), FM.FormatCount(total))
end

-- Whether the loader is due now: a scoring has run long enough (now: GetTime() by default)
function FM.UpgradesOverlayDue(now)
    return FM.TableBusyLate and FM.TableBusyLate(FM.UpgradesBusySince and FM.UpgradesBusySince(), now) or false
end

---------------------------------------------------------------- filter widgets (right of the search box)

local function Changed()
    if FM.TableFiltersChanged then FM.TableFiltersChanged("upgrades") end
end

-- An input's, a dropdown's or a checkbox's tooltip: only while Shift is held (FRV-186, ui/Filters.lua); text may be a
-- function that gives it when the tooltip shows
local function Tip(widget, title, text)
    FM.TableTipHook(widget, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title)
        GameTooltip:AddLine(type(text) == "function" and text() or text, 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift")
end

-- A "Rarities" dropdown (FRV-278): a checkbox per quality, Poor to Legendary, each in its quality's color, the selection
-- text "Rarities", its tooltip while Shift is held. IsOn(quality) reads the selection, Toggle(quality) checks or
-- unchecks one and applies it. The Upgrades tab's (its own key and default, below) and the one of Picks, Craft, Vendor
-- and Flip (ui/table/Frame.lua, FM.TableRarityOn) are both made here
function FM.RaritiesDropdown(parent, IsOn, Toggle, text)
    local dd = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
    dd:SetWidth(100)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            for q = 0, 5 do
                root:CreateCheckbox(QualityHex(q) .. FM.RarityName(q) .. "|r", function() return IsOn(q) end, function() Toggle(q) end)
            end
        end)
        dd:SetSelectionText(function() return "Rarities" end)
    end
    Tip(dd, "Rarities", text)
    return dd
end

local LEVEL_TIP = "The level the items require, from the first box to the second (1 to 60), like the Auction House's own level filter. It starts at your level - 5 to your level + 1 and goes back to that after a /reload or a level-up. Enter or click elsewhere to apply."

-- The tab's widgets in the marketplace's filter row (ui/table/Frame.lua CreateTable calls it once)
function FM.UpgradesCreateFilters(f)
    local w = {}
    w.levelLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.levelLabel:SetText("Level")
    w.dash = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    w.dash:SetText("-")
    local function Apply(box)
        if box.restore then
            box.restore = nil
        else
            local oldMin, oldMax = FM.UpgradesLevelRange()
            local min, max = FM.UpgradesSetLevelRange(w.min:GetText(), w.max:GetText())
            if min ~= oldMin or max ~= oldMax then Changed() end
        end
        local min, max = FM.UpgradesLevelRange()
        w.min:SetText(tostring(min))
        w.max:SetText(tostring(max))
    end
    for _, id in ipairs({ "min", "max" }) do
        local box = FM.NumberBox(f, 2)
        box:HookScript("OnEditFocusLost", Apply)
        box:SetScript("OnEscapePressed", function(self)
            self.restore = true
            self:ClearFocus()
        end)
        Tip(box, "Level", LEVEL_TIP)
        w[id] = box
    end
    -- Rarities: several at once, each in its quality's color (the dropdown Picks, Craft, Flip and Learn have too)
    w.rarity = FM.RaritiesDropdown(f, RarityOn, function(q)
        SetRarity(q, not RarityOn(q))
        Changed()
    end, function() return "Which item qualities are listed (default Uncommon to Legendary). " .. FM.FILTER_OWN end)
    -- Slots: several at once, every slot checked by default (Thrown not for a Hunter, FRV-358)
    w.slots = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    w.slots:SetWidth(96)
    if w.slots.SetupMenu then
        w.slots:SetupMenu(function(_, root)
            for _, group in ipairs(SlotGroups()) do
                local box = root:CreateCheckbox(group.name, function() return GroupOn(group) end, function()
                    SetGroup(group, not GroupOn(group))
                    Changed()
                end)
                local why = SlotGroupTip(group)
                if why and box and box.SetTooltip then
                    box:SetTooltip(function(tooltip)
                        tooltip:AddLine(group.name)
                        tooltip:AddLine(why, 1, 1, 1, true)
                    end)
                end
            end
            if root.SetScrollMode then root:SetScrollMode(400) end
        end)
        w.slots:SetSelectionText(function() return FM.UpgradeSlotsText() end)
    end
    Tip(w.slots, "Slots", function()
        if PlayerIsHunter() then
            return "Which slots are listed (default all but Thrown for a Hunter: " .. THROWN_HUNTER_TIP .. ") The "
                .. "Cost-Benefit of the rows that stay does not change. " .. FM.FILTER_OWN
        end
        return "Which slots are listed (default all). The Cost-Benefit of the rows that stay does not change. " .. FM.FILTER_OWN
    end)
    -- Spec: one of the scales Pawn shows for this character, by the spec's name (FRV-244: "Marksmanship")
    w.spec = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    w.spec:SetWidth(130)
    if w.spec.SetupMenu then
        w.spec:SetupMenu(function(_, root)
            local chosen = FM.UpgradeScale(FM.UpgradeScaleChoice())
            local function IsSelected(name) return name == chosen end
            local function SetSelected(name)
                if name == chosen then return end
                FM.UpgradeSetScale(name)
                Changed()
            end
            for _, s in ipairs(FM.UpgradeScales() or {}) do
                root:CreateRadio(FM.UpgradeSpecName(s.localized), IsSelected, SetSelected, s.name)
            end
        end)
        w.spec:SetSelectionText(function()
            local text = ScaleText()
            return text and FM.UpgradeSpecName(text) or "Spec"
        end)
    end
    Tip(w.spec, "Spec", "Which spec scores the gear: the Pawn scales Pawn shows for this character. To list more, tick them in Pawn (/pawn).")
    -- Upgrade (FRV-244): only real upgrades, checked by default
    w.only = FM.TextCheck(f, "Upgrade")
    w.only:SetScript("OnClick", function(self)
        Settings().upgradeOnly = self:GetChecked() and true or false
        Changed()
    end)
    Tip(w.only, "Upgrade", "Only gear that is an upgrade for the chosen spec. Uncheck to see the other gear you can wear too.")
    -- BIS and BCS (FRV-605; "BiS" of 1.100 to 1.153 is BCS now): a switch, checking one unchecks the other, both may be
    -- unchecked; BIS checked by default
    w.bis = FM.TextCheck(f, "BIS")
    w.bcs = FM.TextCheck(f, "BCS")
    local function Pick(mode)
        return function(self)
            FM.UpgradesSetBestMode(mode, self:GetChecked())
            local now = FM.UpgradesBestMode()
            w.bis:SetChecked(now == "bis")
            w.bcs:SetChecked(now == "bcs")
            Changed()
        end
    end
    w.bis:SetScript("OnClick", Pick("bis"))
    w.bcs:SetScript("OnClick", Pick("bcs"))
    local BUNDLE_TIP = " A set bundle or a pair for both hands shows in place of the rows of its slots when it beats them."
    Tip(w.bis, "BIS", "Best in slot: only the biggest upgrade of each slot (the two best rings), whatever its price. Excludes BCS." .. BUNDLE_TIP)
    Tip(w.bcs, "BCS", "Best cost-benefit: only the best deal of each slot (the two best rings). Excludes BIS." .. BUNDLE_TIP)
    -- Set (FRV-289): the item set bonuses, checked by default
    w.set = FM.TextCheck(f, "Set")
    w.set:SetScript("OnClick", function(self)
        Settings().upgradeSets = self:GetChecked() and true or false
        Changed()
    end)
    Tip(w.set, "Set", "Count item set bonuses: the pieces you wear or own, the bonuses a piece adds or a replacement loses, and pieces of one set bought together. Unchecked: each item on its own stats.")
    f.upgradeFilters = w
    FM.UpgradesShowFilters(f, false)
end

-- Places the widgets right of the search box (ui/table/FilterRow.lua LayoutFilters): Level, Rarities, Slots, Spec (only with
-- more than one scale), Upgrade, BIS, BCS, Set (BCS in the room "Owned" left, FRV-605: Set ends short of x 890, before
-- Refresh at 920)
function FM.UpgradesLayoutFilters(f)
    local w = f.upgradeFilters
    if not w then return end
    w.levelLabel:ClearAllPoints()
    w.levelLabel:SetPoint("LEFT", f.search, "RIGHT", 14, 0)
    w.min:ClearAllPoints()
    w.min:SetPoint("LEFT", w.levelLabel, "RIGHT", 10, 0)
    w.dash:ClearAllPoints()
    w.dash:SetPoint("LEFT", w.min, "RIGHT", 4, 0)
    w.max:ClearAllPoints()
    w.max:SetPoint("LEFT", w.dash, "RIGHT", 8, 0)
    w.rarity:ClearAllPoints()
    w.rarity:SetPoint("LEFT", w.max, "RIGHT", 10, 0)
    w.slots:ClearAllPoints()
    w.slots:SetPoint("LEFT", w.rarity, "RIGHT", 6, 0)
    w.spec:ClearAllPoints()
    w.spec:SetPoint("LEFT", w.slots, "RIGHT", 6, 0)
    w.only.label:ClearAllPoints()
    w.only.label:SetPoint("LEFT", w.spec:IsShown() and w.spec or w.slots, "RIGHT", 12, 0)
    w.bis.label:ClearAllPoints()
    w.bis.label:SetPoint("LEFT", w.only, "RIGHT", 10, 0)
    w.bcs.label:ClearAllPoints()
    w.bcs.label:SetPoint("LEFT", w.bis, "RIGHT", 10, 0)
    w.set.label:ClearAllPoints()
    w.set.label:SetPoint("LEFT", w.bcs, "RIGHT", 10, 0)
end

-- Whether the Spec dropdown shows: Pawn shows more than one scale for this character
function FM.UpgradesSpecShown()
    local scales = FM.UpgradeScales()
    return type(scales) == "table" and #scales > 1
end

-- The widgets show on the Upgrades tab only, with the values now (not in a box you type in)
function FM.UpgradesShowFilters(f, on)
    local w = f and f.upgradeFilters
    if not w then return end
    for _, widget in ipairs({ w.levelLabel, w.dash, w.min, w.max, w.rarity, w.slots, w.only, w.only.label, w.bis,
        w.bis.label, w.bcs, w.bcs.label, w.set, w.set.label }) do
        widget:SetShown(on)
    end
    w.spec:SetShown(on and FM.UpgradesSpecShown())
    if not on then return end
    local min, max = FM.UpgradesLevelRange()
    if not w.min:HasFocus() then w.min:SetText(tostring(min)) end
    if not w.max:HasFocus() then w.max:SetText(tostring(max)) end
    w.only:SetChecked(FM.UpgradesOnlyOn())
    local best = FM.UpgradesBestMode()
    w.bis:SetChecked(best == "bis")
    w.bcs:SetChecked(best == "bcs")
    w.set:SetChecked(FM.UpgradesSetOn())
    for _, dd in ipairs({ w.rarity, w.slots, w.spec }) do
        if dd.GenerateMenu then dd:GenerateMenu() end -- the texts now
    end
end

-- Your gold changed: the prices above it turn red or back
FM.On("PLAYER_MONEY", function()
    if GearShown() and FM.RefreshTable then FM.RefreshTable() end
end)

---------------------------------------------------------------- the Gear view of Favorites and Ignored (FRV-207)
-- A dropdown left of Refresh on those two tabs: "Marketplace" (the default, their market table) or "Gear" (their gear
-- with this tab's columns), saved per tab (settings.favoritesView, settings.ignoredView). The Gear view lists of each
-- favorite (or ignored) item that is gear (FM.IsGear) one row per variant listed in the latest snapshot, as this tab
-- does, whatever its Level, Rarities, Slots, Upgrade, BIS and BCS say: you picked these items. Upgrade is Pawn's % for
-- the chosen spec (without the set bonuses of Set, FRV-289), "-" when it is none; Cost-Benefit the number this tab
-- shows for that row now, "-" where it lists none (its Level, Rarities, Slots, BIS or BCS, no upgrade, or ignored); an item not
-- listed is one row with "not listed" as its
-- price. The rows are copies: this tab's own rows keep their numbers. Favorites and Ignore stay per item ID

local VIEW_SETTING = { favs = "favoritesView", ignored = "ignoredView" }
local VIEW_TIP = "Marketplace: your items with the market columns. Gear: your gear with the Upgrades tab's columns."

-- The view of Favorites ("favs") or Ignored ("ignored"): "gear" or "market" (the default, also for anything else saved)
function FM.TableViewOf(tabId)
    local key = VIEW_SETTING[tabId]
    return (key and Settings()[key] == "gear") and "gear" or "market"
end

-- Sets a tab's view ("gear", else "market"); true when it changed
function FM.SetTableView(tabId, value)
    local key = VIEW_SETTING[tabId]
    if not key then return false end
    value = value == "gear" and "gear" or "market"
    if FM.TableViewOf(tabId) == value then return false end
    Settings()[key] = value
    return true
end

-- Puts what the client says of item (an ID or a link) on a row: its name, link, rarity and required level; nothing while
-- it has not loaded the item
local function ReadItem(row, item)
    if not (item and C_Item and C_Item.GetItemInfo) then return end
    local ok, name, link, quality, _, minLevel = pcall(C_Item.GetItemInfo, item)
    if ok and type(name) == "string" and name ~= "" and type(link) == "string" and not FM.IsSecret(name)
        and not FM.IsSecret(link) and not FM.IsSecret(quality) and not FM.IsSecret(minLevel) then
        row.name, row.link, row.quality, row.minLevel = name, link, tonumber(quality) or 0, tonumber(minLevel)
    end
end

-- A row above the character's level, for the red Lvl
local function MarkTooHigh(row)
    local level = FM.PlayerLevel and FM.PlayerLevel()
    row.tooHigh = (level and row.minLevel and row.minLevel > level) and true or nil
end

-- A Gear view row from one of this tab's rows: its Upgrade for the scale, the Cost-Benefit this tab shows (nil: "-");
-- hands (FM.UpgradeHands): next to a two-hander it counts with the other hand you own, as on this tab (FRV-609)
local function GearCopy(row, scale, cb, hands)
    local copy = {}
    for k, v in pairs(row) do copy[k] = v end
    -- the Gear view shows Pawn's upgrades only: no worse entry of the tab's Upgrade unchecked (FRV-244), no set bonus
    -- (FRV-289)
    copy.offers, copy.scores, copy.worse, copy.noUp, copy.setInfo = nil, nil, nil, nil, nil
    local s = row.scores and row.scores[scale]
    copy.pct, copy.empty, copy.replaces, copy.value, copy.gain = nil, nil, nil, nil, nil
    copy.replaces2, copy.old, copy.partner, copy.hand, copy.alone = nil, nil, nil, nil, nil
    if s then copy.pct, copy.empty, copy.replaces, copy.value, copy.gain = s.pct, s.empty, s.replaces, s.value, s.gain end
    if s then copy.replaces2, copy.old = s.replaces2, s.old end
    local pair = hands and row.scored and not row.dropped and FM.UpgradePartnerEntry(row, scale, hands)
    if pair and not pair.noUp then
        s = pair
        copy.pct, copy.empty, copy.value, copy.gain, copy.partner = pair.pct, pair.empty, pair.value, pair.gain, pair.partner
        copy.replaces, copy.old = hands.link, hands.old
    end
    -- scored (or dropped: not wearable, not loaded) and no upgrade for this scale; else still in Pawn's queue
    copy.noUpgrade = (not s and (row.scored or row.dropped)) and true or nil
    copy.scoring = (not s and not copy.noUpgrade) and true or nil
    copy.cb, copy.cbRaw, copy.gearView = cb, nil, true
    -- a favorite of this session outside Level or Rarities is not loaded before Refresh (FRV-571)
    if not copy.link and FM.GearLink then
        ReadItem(copy, FM.GearLink(copy.key, copy.variant, FM.PlayerLevel and FM.PlayerLevel()))
        MarkTooHigh(copy)
    end
    return copy
end

-- The row of an item the latest snapshot does not list: its own data where the client has it
local function NotListedRow(key)
    local itemID = FM.ItemIDFromKey and FM.ItemIDFromKey(key) or tonumber(key)
    local row = { key = key, id = tostring(key) .. ":none", itemID = itemID, notListed = true, gearView = true }
    if itemID and C_Item and C_Item.GetItemInfoInstant then
        local ok, _, _, _, equipLoc = pcall(C_Item.GetItemInfoInstant, itemID)
        if ok and type(equipLoc) == "string" and not FM.IsSecret(equipLoc) then row.equipLoc = equipLoc end
    end
    ReadItem(row, itemID)
    MarkTooHigh(row)
    return row
end

-- The listed variants of an item whose slot this tab never lists (a trinket, shirt or tabard: Pawn scores none of
-- them, trade/Upgrades.lua): one row per variant of the latest snapshot (FM.GearListings) with its price and no
-- Upgrade, its item data where the client has it (review round 1: such an item was "not listed" before)
local function UnscoredRows(key, equipLoc)
    local out = {}
    local itemID = FM.ItemIDFromKey and FM.ItemIDFromKey(key) or tonumber(key)
    local level = FM.PlayerLevel and FM.PlayerLevel()
    for _, listing in ipairs(FM.GearListings and FM.GearListings(key) or {}) do
        local row = { key = key, bonus = listing.bonus, variant = listing.variant, id = tostring(key) .. ":" .. tostring(listing.bonus),
            itemID = itemID, equipLoc = equipLoc, price = listing.buyout, n = listing.n, band = listing.band, listT = listing.t, unscored = true,
            gearView = true }
        if itemID and FM.GearLink then ReadItem(row, FM.GearLink(key, listing.variant, level)) end
        MarkTooHigh(row)
        out[#out + 1] = row
    end
    return out
end

-- An item's equip location from the client, nil without it
local function EquipLocOf(key)
    local itemID = FM.ItemIDFromKey and FM.ItemIDFromKey(key) or tonumber(key)
    if not (itemID and C_Item and C_Item.GetItemInfoInstant) then return nil end
    local ok, _, _, _, equipLoc = pcall(C_Item.GetItemInfoInstant, itemID)
    if ok and type(equipLoc) == "string" and not FM.IsSecret(equipLoc) then return equipLoc end
    return nil
end

-- The gear among a set of items ({ [key] = true }: settings.favorites or settings.excluded)
local function GearKeys(set)
    local keys, n = {}, 0
    for key, on in pairs(type(set) == "table" and set or {}) do
        if on and FM.IsGear and FM.IsGear(key) then
            keys[key] = true
            n = n + 1
        end
    end
    return keys, n
end

-- The Gear view's rows of a set (ui/table/Rows.lua BuildRows; its search and sort follow). None without Pawn or a scale and
-- without gear data (FM.GearViewEmptyText says why). Starts Pawn's work for what is not scored yet
function FM.GearViewRows(set)
    local out = {}
    local keys, n = GearKeys(set)
    if n == 0 then return out end
    local filter = FM.UpgradesFilter()
    local scale, notWhy = FM.UpgradeScale(filter.scale)
    -- Pawn still starting: look again a second later, as the Upgrades tab does (review round 1)
    if notWhy == "notready" then RetrySoon() end
    if not scale or not (FM.GearSnapshot and FM.GearSnapshot()) then return out end
    local _, why = FM.EnsureUpgrades(filter)
    if why == "notready" then RetrySoon() end
    -- the Cost-Benefit this tab shows now: the AH upgrade rows it lists (Level, Rarities, Slots, BIS or BCS, not
    -- ignored; review round 3: a row its Slots, BIS or BCS hide has none here either); a set bundle is no item (FRV-289)
    local cbOf = {}
    for _, row in ipairs(FM.UpgradesTabRows(nil)) do
        if not row.bundle then cbOf[row.id] = row.cb end
    end
    local seen = {}
    local hands = FM.UpgradeHands and FM.UpgradeHands(scale) or nil
    for _, row in ipairs(FM.UpgradeRowsOf(keys) or {}) do
        seen[row.key] = true
        out[#out + 1] = GearCopy(row, scale, cbOf[row.id], hands)
    end
    for key in pairs(keys) do
        if not seen[key] then
            -- a slot this tab never lists: its listings without an Upgrade; else not listed now
            local equipLoc = EquipLocOf(key)
            local rows = (equipLoc and not SLOT_ORDER[equipLoc]) and UnscoredRows(key, equipLoc) or {}
            if rows[1] then
                for _, row in ipairs(rows) do out[#out + 1] = row end
            else
                out[#out + 1] = NotListedRow(key)
            end
        end
    end
    return out
end

-- Why the Gear view of "favs" or "ignored" is empty, the first case that holds: no items in it at all, none of them
-- gear, then the Upgrades tab's own texts (no Pawn, no scale, Pawn starting, no gear data), else the search
function FM.GearViewEmptyText(tabId)
    local s = Settings()
    local set = tabId == "ignored" and s.excluded or s.favorites
    local any = false
    for _, on in pairs(type(set) == "table" and set or {}) do
        if on then any = true end
    end
    if not any then
        return tabId == "ignored" and "No ignored items: right-click a row in any tab > Ignore this item."
            or "No favorites yet: right-click a row in any tab > Add to Favorites."
    end
    local _, n = GearKeys(set)
    if n == 0 then
        return tabId == "ignored" and "None of your ignored items is gear. Marketplace (the dropdown left of Refresh) lists them all."
            or "None of your favorites is gear. Marketplace (the dropdown left of Refresh) lists them all."
    end
    -- no scale (FRV-422: the second value is a scale's name when there is one, so it is no reason to test)
    local scale = FM.UpgradeScale(FM.UpgradeScaleChoice())
    if not scale or not (FM.GearSnapshot and FM.GearSnapshot()) then return FM.UpgradesEmptyText() end
    return "Nothing here matches the search."
end

-- The footer's note after "1-4 of 4" (rows = the rows shown): "  ·  3 gear items  ·  scored with Pawn's scale ..."
function FM.GearViewFooter(rows)
    local seen, n = {}, 0
    for _, row in ipairs(rows or {}) do
        if row.key and not seen[row.key] then
            seen[row.key] = true
            n = n + 1
        end
    end
    return string_format("  ·  %s gear item%s", FM.FormatCount(n), n == 1 and "" or "s") .. FM.UpgradesFooterNote()
end

-- The dropdown (ui/table/Frame.lua CreateTable calls it once, after Refresh): f.viewDropdown; a choice calls
-- FM.TableViewChanged (the table shows the tab again)
function FM.TableViewCreate(f)
    local dd = CreateFrame("DropdownButton", nil, f, "WowStyle1DropdownTemplate")
    dd:SetWidth(120)
    dd:SetPoint("RIGHT", f.refresh, "LEFT", -10, 0)
    if dd.SetupMenu then
        dd:SetupMenu(function(_, root)
            local tabId = FM.TableTabShown and FM.TableTabShown()
            local function IsSelected(value) return FM.TableViewOf(tabId) == value end
            local function SetSelected(value)
                if FM.SetTableView(tabId, value) and FM.TableViewChanged then FM.TableViewChanged() end
            end
            root:CreateRadio("Marketplace", IsSelected, SetSelected, "market")
            root:CreateRadio("Gear", IsSelected, SetSelected, "gear")
        end)
    end
    -- a dropdown: its tooltip only while Shift is held (FRV-186)
    FM.TableTipHook(dd, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("View")
        GameTooltip:AddLine(VIEW_TIP, 1, 1, 1, true)
        GameTooltip:Show()
    end, "shift")
    dd:Hide()
    f.viewDropdown = dd
end

-- Shown on Favorites and Ignored only (tab: the tab shown, nil on the Profit graph), with the choice of that tab
function FM.TableViewShow(f, tab)
    local dd = f and f.viewDropdown
    if not dd then return end
    local on = (tab and tab.favs) and true or false
    dd:SetShown(on)
    if on and dd.GenerateMenu then dd:GenerateMenu() end -- the selection text of the tab shown
end

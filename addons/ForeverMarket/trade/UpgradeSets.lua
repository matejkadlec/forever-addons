local _, FM = ...

-- Item set bonuses on the Upgrades tab (FRV-289). Pawn scores an item's own stats only: it stops reading a tooltip at
-- the set's "Beaststalker Armor (3/8)" line. With the tab's "Set" checked (settings.upgradeSets, on by default) this
-- file adds what wearing an item does to the set bonuses:
--   * a row's swap (the item in, what it replaces out, as Pawn compares them) changes how many pieces of each set you
--     wear; the bonuses it reaches count for the row, the ones it breaks count against it (FM.UpgradeSetApply)
--   * pieces of one set that reach a bonus only together (two or more on the AH and the ones in your bags and bank,
--     which cost nothing) make a bundle row: the best one per set and bonus count (FM.UpgradeSetBundles)
--   * next to the two-hander you wield (FRV-609) a row that counts with the other hand you own counts that one's set too;
--     a bundle's one-hander and off-hand piece take the two-hander out once, for both
-- Where the numbers come from:
--   * an item's set: C_Item.GetItemInfo's setID (its 16th return, ItemDocumentation.lua on the forever branch)
--   * a set's bonuses: its item tooltip (C_TooltipInfo.GetHyperlink): the line "<set> (n/m)", the pieces, then one line
--     per bonus, "(3) Set: +10 Spirit." for one not active (its count on it, the client's ITEM_SET_BONUS_GRAY) and
--     "Set: ..." for an active one (ITEM_SET_BONUS) if the client writes it without its count; such a line takes its
--     count from the client's own table ItemSetSpell (trade/ItemSetData.lua, FM.ITEM_SET_THRESHOLDS)
--   * a bonus's value: Pawn reads its text as it reads an item's stat line and values it with the scale's own weights
--     (FM.UpgradeBonusStats and FM.UpgradeStatsValue in trade/Upgrades.lua, where every Pawn call is); an effect Pawn
--     cannot read (a proc such as "chance to restore 200 mana", "removes a Root effect") is left out and named in the
--     row's tooltip
-- Nothing is saved: the reads are kept for the session and go with the Upgrades results (FM.ResetUpgrades: an equipment
-- change, a level-up, Pawn's scales changed).

local pairs = pairs
local ipairs = ipairs
local type = type
local tonumber = tonumber
local tostring = tostring
local pcall = pcall
local table_sort = table.sort
local string_gsub = string.gsub
local string_match = string.match

local WORN_SLOTS = 19       -- inventory slots 1 (head) to 19 (tabard)
local MIN_PCT = 0.005       -- Pawn calls an item less than 0.5% better no upgrade
local REREAD = 1            -- a set read without all its bonus texts (the client still loading them): read again after
local READ_TRIES = 10       -- this many seconds, this often at most
local MAX_PIECES = 10       -- candidates of one set a bundle is made of, at most (the best by their own gain)
local MAIN_HAND, OFF_HAND = 16, 17
local OFF_HAND_LOCS = { INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }

local S = {
    worn = nil,   -- { [slot] = { itemID, setID, equipLoc } } of what the character wears; nil until read in full
    sets = {},    -- setID -> { name, bonuses = { { count, text } }, complete, tries, at }
    setOf = {},   -- itemID -> setID, false for an item of no set (the game's data: kept across resets)
}

local function Now()
    return GetTime and GetTime() or 0
end

-- The session's reads go (FM.ResetUpgrades): what you wear, the sets' tooltips (their active bonuses change with it)
function FM.UpgradeSetsReset()
    S.worn, S.sets = nil, {}
end

---------------------------------------------------------------- the client's data

-- An item's set: its setID, nil for an item of no set or one not loaded yet (asked again next time)
local function SetOfItem(itemID)
    itemID = tonumber(itemID)
    if not itemID then return nil end
    local kept = S.setOf[itemID]
    if kept ~= nil then return kept or nil end
    if not (C_Item and C_Item.GetItemInfo) then return nil end
    local r = { pcall(C_Item.GetItemInfo, itemID) }
    local name, setID = r[2], r[17]
    if not r[1] or type(name) ~= "string" or name == "" or FM.IsSecret(name) then return nil end
    if FM.IsSecret(setID) or type(setID) ~= "number" or setID <= 0 then setID = false end
    S.setOf[itemID] = setID
    return setID or nil
end
FM.UpgradeSetOfItem = SetOfItem

-- An equip location from the client, nil without one
local function EquipLocOf(itemID)
    if not (C_Item and C_Item.GetItemInfoInstant) then return nil end
    local ok, _, _, _, equipLoc = pcall(C_Item.GetItemInfoInstant, itemID)
    if ok and type(equipLoc) == "string" and not FM.IsSecret(equipLoc) then return equipLoc end
    return nil
end

-- What the character wears: slot -> { itemID, setID, equipLoc }, and whether every worn item's set is known (only then
-- kept; until then no set is counted, a worn piece not known yet would count as none)
local function Worn()
    if S.worn then return S.worn, true end
    local worn, complete = {}, true
    if GetInventoryItemID then
        for slot = 1, WORN_SLOTS do
            local ok, id = pcall(GetInventoryItemID, "player", slot)
            if ok and type(id) == "number" and not FM.IsSecret(id) then
                local setID = SetOfItem(id)
                if setID == nil and S.setOf[id] == nil then complete = false end -- its data not loaded yet
                worn[slot] = { itemID = id, setID = setID, equipLoc = EquipLocOf(id) }
            end
        end
    end
    if complete then S.worn = worn end
    return worn, complete
end

-- A worn slot's link (a set's tooltip is read from an item of it)
local function WornLink(slot)
    if not GetInventoryItemLink then return nil end
    local ok, link = pcall(GetInventoryItemLink, "player", slot)
    if ok and type(link) == "string" and not FM.IsSecret(link) then return link end
    return nil
end

---------------------------------------------------------------- the set's tooltip lines

-- A client format string as a pattern of a whole line: "%s (%d/%d)" -> "^(.-) %((%d+)/(%d+)%)$"
local function FormatPattern(format)
    if type(format) ~= "string" or format == "" or FM.IsSecret(format) then return nil end
    local pattern = string_gsub(format, "%%%d*%$?([sd])", "\001%1")           -- its fields as markers
    pattern = string_gsub(pattern, "([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")      -- the rest as plain text
    pattern = string_gsub(pattern, "\001s", "(.-)")
    pattern = string_gsub(pattern, "\001d", "(%%d+)")
    return "^" .. pattern .. "$"
end

-- The patterns of the set's name line and its bonus lines, the client's own strings (English without them)
local function Patterns()
    local name = FormatPattern(_G.ITEM_SET_NAME) or FormatPattern("%s (%d/%d)")
    local gray = FormatPattern(_G.ITEM_SET_BONUS_GRAY) or FormatPattern("(%d) Set: %s")
    local active = FormatPattern(_G.ITEM_SET_BONUS) or FormatPattern("Set: %s")
    return name, gray, active
end

-- A line's text without color codes
local function Plain(text)
    text = string_gsub(text, "|c%x%x%x%x%x%x%x%x", "")
    return (string_gsub(text, "|r", ""))
end

-- One bonus line: its count (nil when the line has none) and its text; nil for a line that is no bonus
local function BonusLine(text, gray, active)
    for _, t in ipairs({ text, text .. " " }) do -- "(6) Set: " with its text not loaded yet may come trimmed
        local count, rest = string_match(t, gray)
        if count then return tonumber(count), rest end
    end
    local rest = string_match(text, active)
    if rest then return nil, rest end
    return nil, nil
end

-- The set block of an item tooltip's lines (plain texts, top to bottom): { name, worn (the client's count of the
-- pieces you wear), bonuses = { { count = n or nil, text }, ... } in the tooltip's order }; nil when no line names a
-- set. The pieces' lines between the name and the bonuses are skipped; the block ends at the first line after the
-- bonuses that is none
function FM.UpgradeSetParse(lines)
    if type(lines) ~= "table" then return nil end
    local namePat, gray, active = Patterns()
    local start, name, worn
    for i, line in ipairs(lines) do
        if type(line) == "string" then
            local n, w = string_match(Plain(line), namePat)
            if n then
                start, name, worn = i, n, tonumber(w)
                break
            end
        end
    end
    if not start then return nil end
    local bonuses = {}
    for i = start + 1, #lines do
        local text = type(lines[i]) == "string" and Plain(lines[i]) or ""
        local count, rest = BonusLine(text, gray, active)
        if rest then
            bonuses[#bonuses + 1] = { count = count, text = rest }
        elseif #bonuses > 0 then
            break
        end
    end
    return { name = name, worn = worn, bonuses = bonuses }
end

-- The counts of a set's bonuses from the client's table (trade/ItemSetData.lua): { 2, 4, 6, 8 }, nil without its set
local function TableCounts(setID)
    local text = FM.ITEM_SET_THRESHOLDS and FM.ITEM_SET_THRESHOLDS[setID]
    if type(text) ~= "string" then return nil end
    local counts = {}
    for n in text:gmatch("%d+") do counts[#counts + 1] = tonumber(n) end
    return counts
end

-- The bonuses' counts: a line's own, else the table's at the same place when the table has one count per line;
-- unknown (nil) otherwise
local function FillCounts(setID, bonuses)
    local counts = TableCounts(setID)
    local fits = counts and #counts == #bonuses
    for i, b in ipairs(bonuses) do
        if not b.count and fits then b.count, b.fromTable = counts[i], true end
    end
    return bonuses
end

local rereadPending = false
-- A set read without all its bonus texts: the Upgrades tab, while it shows, is drawn again REREAD seconds later, which
-- reads the set again (SetData)
local function RereadSoon()
    if rereadPending or not (C_Timer and C_Timer.After) then return end
    rereadPending = true
    C_Timer.After(REREAD, function()
        rereadPending = false
        if FM.TableShown and FM.TableShown() and FM.TableTabShown and FM.TableTabShown() == "upgrades" and FM.RefreshTable then
            FM.RefreshTable()
        end
    end)
end

-- A set's name and bonuses, read from the tooltip of one of its items (link) and kept for the session; read again a
-- little later while a bonus text is still empty (the client loads them). nil without a link or tooltip API
local function SetData(setID, link)
    local set = S.sets[setID]
    if set and (set.complete or set.tries >= READ_TRIES or Now() < set.at + REREAD) then return set end
    local api = C_TooltipInfo and C_TooltipInfo.GetHyperlink
    if not (api and type(link) == "string") then return set end
    local ok, data = pcall(api, link)
    local lines = {}
    if ok and type(data) == "table" and type(data.lines) == "table" then
        for i, line in ipairs(data.lines) do
            local text = type(line) == "table" and line.leftText
            if type(text) ~= "string" or FM.IsSecret(text) then text = "" end
            lines[i] = text
        end
    end
    set = set or { tries = 0, bonuses = {} }
    set.tries, set.at = set.tries + 1, Now()
    local parsed = FM.UpgradeSetParse(lines)
    if parsed and #parsed.bonuses > 0 then
        set.name, set.bonuses = parsed.name, FillCounts(setID, parsed.bonuses)
        local complete = true
        for _, b in ipairs(set.bonuses) do
            if b.text == "" then complete = false end
        end
        set.complete = complete
    end
    if not set.name and C_Item and C_Item.GetItemSetInfo then
        local okName, name = pcall(C_Item.GetItemSetInfo, setID)
        if okName and type(name) == "string" and name ~= "" and not FM.IsSecret(name) then set.name = name end
    end
    S.sets[setID] = set
    if not set.complete and set.tries < READ_TRIES then RereadSoon() end
    return set
end

-- A bonus's value on a scale (Pawn's points), nil when Pawn cannot read its text; kept per scale
local function BonusValue(bonus, scale)
    bonus.values = bonus.values or {}
    local kept = bonus.values[scale]
    if kept ~= nil then return kept or nil end
    if bonus.stats == nil then
        local stats, pawnLoaded -- both returns: "a and f()" would keep only the first
        if FM.UpgradeBonusStats then stats, pawnLoaded = FM.UpgradeBonusStats(bonus.text) end
        if not stats and not pawnLoaded then return nil end -- no Pawn yet: asked again later
        bonus.stats = stats or false
    end
    local value = bonus.stats and FM.UpgradeStatsValue and FM.UpgradeStatsValue(bonus.stats, scale) or nil
    bonus.values[scale] = value or false
    return value
end

---------------------------------------------------------------- swaps

-- The pieces of each set among the slots, each item once: { [setID] = n }
local function Counts(slots)
    local counts, seen = {}, {}
    for _, e in pairs(slots) do
        if e and e.setID and not seen[e.itemID] then
            seen[e.itemID] = true
            counts[e.setID] = (counts[e.setID] or 0) + 1
        end
    end
    return counts
end
FM.UpgradeSetCounts = Counts -- for the tests

-- The item ID of a link or item string ("item:11913::..."), nil without one
local function ItemIDOf(text)
    return type(text) == "string" and tonumber(string_match(text, "item:(%d+)")) or nil
end

-- Where an item goes and what it takes out, as Pawn compares it (trade/Upgrades.lua FM.UpgradeReplaced):
-- { [slot] = the new item, [slot] = false (emptied) }. replaces: the replaced item's link or item string (Pawn's
-- ExistingItemLink), nil for an empty slot; taken: slots this bundle has filled already (a second ring takes the other
-- ring slot), "free" for the main hand an off-hand piece of it emptied (FRV-609: a one-hander of it goes there); dual:
-- the character can hold a one-hander in the off hand. nil when the item has no slot here or every slot it could go to
-- is taken
local function Placement(equipLoc, replaces, worn, item, taken, dual)
    local slots = FM.UPGRADE_REPLACE_SLOTS and FM.UPGRADE_REPLACE_SLOTS[equipLoc]
    if not slots then return nil end
    taken = taken or {}
    local swaps = {}
    if equipLoc == "INVTYPE_2HWEAPON" then
        if taken[MAIN_HAND] or taken[OFF_HAND] then return nil end
        swaps[MAIN_HAND], swaps[OFF_HAND] = item, false
        return swaps
    end
    local mainHand = worn[MAIN_HAND]
    if FM.UPGRADE_NEXT_TO_TWO_HAND[equipLoc] and mainHand and mainHand.equipLoc == "INVTYPE_2HWEAPON" then
        -- next to a two-hander: the two-hander goes (a one-hander takes its place, an off-hand item the other hand)
        local slot = OFF_HAND_LOCS[equipLoc] and OFF_HAND or MAIN_HAND
        if slot == MAIN_HAND and taken[MAIN_HAND] == true and dual and equipLoc == "INVTYPE_WEAPON" then slot = OFF_HAND end
        if taken[slot] == true then return nil end
        swaps[slot] = item
        if slot ~= MAIN_HAND and not taken[MAIN_HAND] then swaps[MAIN_HAND] = false end
        return swaps
    end
    -- of two slots: the one holding what Pawn compared it with, else an empty one, else the first; one taken by this
    -- bundle already is skipped
    local want = ItemIDOf(replaces)
    local pick
    for _, slot in ipairs(slots) do
        if not taken[slot] and want and worn[slot] and worn[slot].itemID == want then pick = slot end
    end
    if not pick then
        for _, slot in ipairs(slots) do
            if not pick and not taken[slot] and not worn[slot] then pick = slot end
        end
    end
    if not pick then
        for _, slot in ipairs(slots) do
            if not pick and not taken[slot] then pick = slot end
        end
    end
    if not pick then return nil end
    swaps[pick] = item
    return swaps
end

-- What swaps do to the set bonuses on a scale: the value gained (negative: lost), the changes, one per set whose
-- count changes: { setID, name, from, to, value, gained = { { count, text, value } }, lost = {...}, unvalued = {...}
-- (bonuses Pawn cannot value, lost = true for one lost), unknown = {...} (bonuses without a known count), reading =
-- true while its tooltip or a bonus text it reaches or breaks is not read }, and the counts after the swaps. links: setID -> the link of an item of it
-- (the new items'); a worn set is read from a worn piece
local function SwapDelta(worn, swaps, scale, links)
    local after = {}
    for slot, e in pairs(worn) do after[slot] = e end
    for slot, e in pairs(swaps) do after[slot] = e or nil end
    local before, now = Counts(worn), Counts(after)
    local touched = {}
    for setID in pairs(before) do touched[setID] = true end
    for setID in pairs(now) do touched[setID] = true end
    local total, changes = 0, {}
    for setID in pairs(touched) do
        local from, to = before[setID] or 0, now[setID] or 0
        if from ~= to then
            local link = links and links[setID]
            if not link then
                for slot, e in pairs(worn) do
                    if not link and e.setID == setID then link = WornLink(slot) end
                end
            end
            local set = SetData(setID, link)
            local change = { setID = setID, name = set and set.name or nil, from = from, to = to, value = 0,
                gained = {}, lost = {}, unvalued = {}, unknown = {} }
            if not (set and #set.bonuses > 0) then change.reading = true end
            for _, b in ipairs(set and set.bonuses or {}) do
                local list, sign
                if b.count and from < b.count and b.count <= to then
                    list, sign = change.gained, 1
                elseif b.count and to < b.count and b.count <= from then
                    list, sign = change.lost, -1
                end
                if not b.count then
                    change.unknown[#change.unknown + 1] = { text = b.text }
                elseif list and b.text == "" then
                    change.reading = true -- its text not loaded yet: counted once it is (RereadSoon)
                elseif list then
                    local value = BonusValue(b, scale)
                    if value then
                        list[#list + 1] = { count = b.count, text = b.text, value = sign * value }
                        change.value = change.value + sign * value
                    else
                        change.unvalued[#change.unvalued + 1] = { count = b.count, text = b.text, lost = sign < 0 }
                    end
                end
            end
            total = total + change.value
            changes[#changes + 1] = change
        end
    end
    table_sort(changes, function(a, b) return tostring(a.name or a.setID) < tostring(b.name or b.setID) end)
    return total, changes, now
end

-- What rows put into slots do to the set bonuses on a scale (FRV-609: both hands): put = { [slot] = row, or false for a
-- slot left empty }. SwapDelta's value gained and changes; nil while what you wear is not known
function FM.UpgradeSetSwap(put, scale)
    local worn, known = Worn()
    if not known then return nil end
    local swaps, links = {}, {}
    for slot, row in pairs(put) do
        local setID = row and SetOfItem(row.itemID) or nil
        swaps[slot] = row and { itemID = row.itemID, setID = setID } or false
        if setID then links[setID] = row.link end
    end
    local delta, changes = SwapDelta(worn, swaps, scale, links)
    return delta, changes
end

---------------------------------------------------------------- a row

-- A row's scale entry: Pawn's upgrade, else its worse entry (FRV-244)
local function Entry(row, scale)
    return (row.scores and row.scores[scale]) or (row.worse and row.worse[scale]) or nil
end

-- The value of what an entry's item replaces: 0 for an empty slot, nil when not known
local function OldValue(entry)
    if entry.old then return entry.old end -- a weapon's or an off-hand item's (FRV-609)
    if entry.empty then return 0 end
    local pct, value = entry.pct, entry.value
    if type(pct) ~= "number" or type(value) ~= "number" or pct <= -1 then return nil end
    return value / (1 + pct) -- Pawn's % is (value - old) / old
end

-- With Set: the row's numbers (FM.UpgradeRows has put the scale's entry on it, ApplyScale) with what its swap does to
-- the set bonuses. row.setInfo = { delta, changes, pct, gain, noUp (Pawn's own) } once a set's count changes; the
-- bonuses gained raise its gain and %, the ones lost lower them; a row Pawn calls no upgrade on its stats alone
-- (under 0.5%) becomes one when the bonuses take it to 0.5%, an upgrade becomes none below it. A row Pawn calls no
-- upgrade for one of its rules (not your best armor type, a weapon barred on the scale) stays none. A row that counts
-- with the other hand you own (row.partner, FRV-609) has the pair's numbers, and both pieces count for their sets
function FM.UpgradeSetApply(row, scale)
    row.setInfo = nil
    local entry = Entry(row, scale)
    if not entry then return end
    local worn, known = Worn()
    if not known then return end
    local delta, changes
    if row.partner then
        local main = row.hand == "main"
        delta, changes = FM.UpgradeSetSwap({ [MAIN_HAND] = main and row or row.partner, [OFF_HAND] = main and row.partner or row },
            scale)
    else
        local setID = SetOfItem(row.itemID)
        local swaps = Placement(row.equipLoc, entry.replaces, worn, { itemID = row.itemID, setID = setID })
        if not swaps then return end
        local any = setID ~= nil
        for slot in pairs(swaps) do
            if worn[slot] and worn[slot].setID then any = true end
        end
        if not any then return end
        delta, changes = SwapDelta(worn, swaps, scale, setID and { [setID] = row.link } or nil)
    end
    if #changes == 0 then return end
    row.setInfo = { delta = delta, changes = changes, pct = row.pct, gain = row.gain, noUp = row.noUp }
    if delta == 0 then return end
    local old = row.partner and row.old or OldValue(entry)
    local value = row.value or 0
    if row.empty then
        row.gain = value + delta
        return
    end
    if not old or old <= 0 then return end
    local pct = (value + delta - old) / old
    row.pct, row.gain = pct, value + delta - old
    if row.noUp then
        if not entry.barred and (row.setInfo.pct or 0) < MIN_PCT and pct >= MIN_PCT then row.noUp = nil end
    elseif pct < MIN_PCT then
        row.noUp = true
    end
end

---------------------------------------------------------------- bundles

-- The pieces a bundle can be made of, per set (Candidates below): one row per item (one you own or bought before a
-- listing, else the cheapest listing), not worn already, with a known value of what it replaces, and none Pawn rules out for its own reasons (a
-- worse entry above 0.5%: not your best armor type; a weapon barred on the scale, FRV-609); at most MAX_PIECES per set, the
-- best by their own gain first
local function Yours(row)
    -- a piece that costs nothing: gear you own, or a listing the buy window bought this snapshot (ui/Upgrades.lua)
    return row.owned or (FM.UpgradeBought and FM.UpgradeBought(row)) or false
end

local function Candidates(rows, scale, worn)
    local wornIDs = {}
    for _, e in pairs(worn) do wornIDs[e.itemID] = true end
    local byItem, order = {}, {}
    for _, row in ipairs(rows) do
        local setID = SetOfItem(row.itemID)
        local entry = Entry(row, scale)
        local old = entry and OldValue(entry)
        local ruledOut = entry and not (row.scores and row.scores[scale]) and (entry.barred or (entry.pct or 0) >= MIN_PCT)
        if setID and old and not ruledOut and not wornIDs[row.itemID] then
            local kept = byItem[row.itemID]
            if not kept then order[#order + 1] = row.itemID end
            if not kept or (Yours(row) and not Yours(kept.row))
                or (not Yours(row) and not Yours(kept.row) and (row.price or 0) < (kept.row.price or 0)) then
                byItem[row.itemID] = { row = row, setID = setID, entry = entry, gain = (entry.value or 0) - old }
            end
        end
    end
    local bySet = {}
    for _, itemID in ipairs(order) do
        local piece = byItem[itemID]
        bySet[piece.setID] = bySet[piece.setID] or {}
        local list = bySet[piece.setID]
        list[#list + 1] = piece
    end
    for _, list in pairs(bySet) do
        table_sort(list, function(a, b)
            if a.gain ~= b.gain then return a.gain > b.gain end
            return tostring(a.row.id) < tostring(b.row.id)
        end)
        while #list > MAX_PIECES do list[#list] = nil end
    end
    return bySet
end

-- One combination of pieces: each in its slots (a second ring or one-hander of the set takes the other slot), its own
-- gain against what leaves those slots (trade/Upgrades.lua's worn values: Pawn's unenchanted value of what you wear),
-- the set change of them all, the price of the listings (your own pieces cost nothing). nil when two pieces want one
-- slot, nothing in it is to buy or a worn value is not known yet. bothHands = true when a one-hander or an off-hand
-- piece of it takes out the two-hander you wield (FRV-609); wears = true when something you wear leaves its slots
local function Bundle(pieces, worn, scale, setID, dual)
    local swaps, taken, gain, oldSum, price, listed = {}, {}, 0, 0, 0, 0
    local twoHander = worn[MAIN_HAND] and worn[MAIN_HAND].equipLoc == "INVTYPE_2HWEAPON"
    local bothHands, wears
    for _, p in ipairs(pieces) do
        local nextTo = twoHander and FM.UPGRADE_NEXT_TO_TWO_HAND[p.row.equipLoc]
        local placed = Placement(p.row.equipLoc, p.entry.replaces, worn, { itemID = p.row.itemID, setID = setID }, taken, dual)
        if not placed then return nil end
        bothHands = bothHands or nextTo or nil
        local old = 0
        for slot, e in pairs(placed) do
            local counted = taken[slot] -- the two-hander an off-hand piece of this bundle took out already
            swaps[slot], taken[slot] = e, (e or not nextTo) and true or "free"
            if worn[slot] and not counted then
                local value = FM.UpgradeWornValue and FM.UpgradeWornValue(slot, scale)
                if type(value) ~= "number" then return nil end
                old, wears = old + value, true
            end
        end
        gain = gain + (p.entry.value or 0) - old
        oldSum = oldSum + old
        if not Yours(p.row) then
            listed = listed + 1
            price = price + (p.row.price or 0)
        end
    end
    if listed == 0 then return nil end -- nothing to buy: a bundle of what you own already is no purchase (FRV-605)
    local delta, changes, counts = SwapDelta(worn, swaps, scale, { [setID] = pieces[1].row.link })
    return { gain = gain + delta, delta = delta, changes = changes, oldSum = oldSum, price = price,
        count = counts[setID] or 0, bothHands = bothHands, wears = wears }
end

-- The bundle rows (FRV-289): for each set, where two or more pieces reach a bonus no single piece does (the pieces you
-- wear + 2 or more) and that the pieces you wear and own (or bought, Yours) do not reach already without a listing
-- (review round 2), the best combination per bonus count by Cost-Benefit (gain / (price + typical), as
-- FM.CostBenefit), among those whose bonuses only a bundle reaches include one Pawn can value. rows: the rows a bundle
-- may take its pieces from (the tab's set pieces inside its filters, with their scale entries); typical: the list's
-- typical price (FM.CostBenefit's). A bundle row: { bundle = true, id = "set:<setID>:<count>", key = "set:<setID>",
-- setID, setName, pieces (rows), price (the listings; your own pieces cost nothing), gain, pct (gain against what
-- leaves the slots) or empty (every slot was empty, or with old = 0 what leaves them is worth nothing), minLevel and quality (the highest of the pieces), tooHigh, from and
-- to (your pieces of the set before and after), reached (the highest bonus count reached), changes (as a row's
-- setInfo.changes), cbRaw }
function FM.UpgradeSetBundles(rows, scale, typical)
    local out = {}
    if type(rows) ~= "table" or not scale then return out end
    local worn, known = Worn()
    if not known then return out end
    local wornCounts = Counts(worn)
    local dual = FM.UpgradeDualWield and FM.UpgradeDualWield(scale) or false
    for setID, cands in pairs(Candidates(rows, scale, worn)) do
        local set = #cands >= 2 and SetData(setID, cands[1].row.link) or nil
        local have = wornCounts[setID] or 0
        -- the lowest bonus count a bundle must reach: 2 above what you wear, and above the highest bonus what you wear
        -- and own reach together, free (a set's pieces take different slots; two rings of one set would count twice)
        local free = have
        for _, c in ipairs(cands) do
            if Yours(c.row) then free = free + 1 end
        end
        local need = have + 2
        for _, b in ipairs(set and set.bonuses or {}) do
            if b.count and b.count <= free and b.count + 1 > need then need = b.count + 1 end
        end
        local reachable = false -- a bonus only two or more of these pieces reach
        for _, b in ipairs(set and set.bonuses or {}) do
            if b.count and b.count >= need and b.count <= have + #cands then reachable = true end
        end
        if reachable then
            local best, chosen = {}, {} -- bonus count -> the best bundle; the pieces of the combination tried
            local function Consider()
                local b = Bundle(chosen, worn, scale, setID, dual)
                if not b or b.gain <= 0 then return end
                local reached = 0
                for _, bonus in ipairs(set.bonuses) do
                    if bonus.count and bonus.count <= b.count and bonus.count > reached then reached = bonus.count end
                end
                if reached < need then return end
                local valued = false
                for _, change in ipairs(b.changes) do
                    for _, g in ipairs(change.setID == setID and change.gained or {}) do
                        if g.count >= need and g.value > 0 then valued = true end
                    end
                end
                if not valued then return end -- only an effect Pawn cannot value: no more than its pieces alone
                local cost = b.price + (typical or 0)
                b.cbRaw = cost > 0 and b.gain / cost or b.gain
                local kept = best[reached]
                if not kept or b.cbRaw > kept.cbRaw or (b.cbRaw == kept.cbRaw and b.price < kept.price) then
                    b.reached, b.pieces = reached, {}
                    for i, p in ipairs(chosen) do b.pieces[i] = p.row end
                    best[reached] = b
                end
            end
            local function Walk(i)
                if i > #cands then
                    if #chosen >= 2 then Consider() end
                    return
                end
                chosen[#chosen + 1] = cands[i]
                Walk(i + 1)
                chosen[#chosen] = nil
                Walk(i + 1)
            end
            Walk(1)
            for reached, b in pairs(best) do
                local row = { bundle = true, id = "set:" .. setID .. ":" .. reached, key = "set:" .. setID, setID = setID,
                    setName = set.name, pieces = b.pieces, price = b.price, gain = b.gain, cbRaw = b.cbRaw,
                    from = have, to = b.count, reached = reached, changes = b.changes, minLevel = 0, quality = 0,
                    bothHands = b.bothHands }
                if b.oldSum > 0 then
                    row.pct = b.gain / b.oldSum
                else
                    row.empty, row.old = true, b.wears and 0 or nil
                end
                for _, piece in ipairs(b.pieces) do
                    if (piece.minLevel or 0) > row.minLevel then row.minLevel = piece.minLevel end
                    if (piece.quality or 0) > row.quality then row.quality = piece.quality end
                    if piece.tooHigh then row.tooHigh = true end
                end
                out[#out + 1] = row
            end
        end
    end
    table_sort(out, function(a, b) return a.id < b.id end)
    return out
end

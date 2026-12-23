local _, FM = ...

-- Both hands on the Upgrades tab (FRV-609). While you wield a two-hander, a one-hander or an off-hand item on the AH does
-- not stand alone against it: what counts is what both hands hold after the swap.
--   * you own a fitting other hand (bags, bank, account bank, or a listing the buy window bought): the item keeps its own
--     row, its numbers are those of the pair (FM.UpgradePartnerEntry, called by FM.UpgradeRows in trade/Upgrades.lua)
--   * a pair of two listings is one row, "Sword + Shield" (FM.UpgradePairs): both slots, the price of both, the pair's
--     Upgrade and Cost-Benefit. It is a bundle row like a set bundle (trade/UpgradeSets.lua), bought piece by piece
-- The values are Pawn's, read in trade/Upgrades.lua (row.scores, row.worse); nothing of Pawn is called here. A two-hander
-- against two hands needs no pair: FM.UpgradeReplaced adds up what they hold.

local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local math_huge = math.huge
local table_sort = table.sort

local MAIN_HAND, OFF_HAND = 16, 17
local MIN_PCT = 0.005 -- Pawn calls an item less than 0.5% better no upgrade
local MAIN_LOCS = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }
local OFF_LOCS = { INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }

-- Whether gear of an equip location goes in the main hand ("main") or the off hand ("off"); a one-hander in the off hand
-- only for a character who can wield two (dual)
local function Fits(equipLoc, hand, dual)
    if hand == "main" then return MAIN_LOCS[equipLoc] or false end
    return OFF_LOCS[equipLoc] or (dual and equipLoc == "INVTYPE_WEAPON") or false
end

-- What can be in one hand only: the row itself (one listing, or one piece you own), of a unique item every row. Two
-- suffixes of a weapon, or a listing and the one of it you own, are two weapons
local function OneOf(row)
    return row.unique and row.itemID or row.id
end

-- A row's value on a scale when it can count in a pair: scored, worth something, barred by no rule; else nil
local function ValueOf(row, scale)
    local entry = (row.scores and row.scores[scale]) or (row.worse and row.worse[scale])
    if not entry or entry.barred or (entry.value or 0) <= 0 then return nil end
    return entry.value
end

-- What your hands hold and own on a scale while you wield a two-hander, else nil (also while Pawn reads it still):
-- { scale, old (the two-hander's value), link, dual, main, off = lists of { row, value } of what costs nothing and you
-- can wear now (FM.UpgradeYours), the best first }
function FM.UpgradeHands(scale)
    if not (scale and FM.UpgradeWieldsTwoHander()) then return nil end
    local old, link = FM.UpgradeWornValue(MAIN_HAND, scale)
    if not old then return nil end
    local hands = { scale = scale, old = old, link = link, dual = FM.UpgradeDualWield(scale), main = {}, off = {} }
    for _, row in ipairs(FM.UpgradeYours()) do
        local value = not row.tooHigh and ValueOf(row, scale)
        for _, hand in ipairs(value and { "main", "off" } or {}) do
            if Fits(row.equipLoc, hand, hands.dual) then
                local list = hands[hand]
                list[#list + 1] = { row = row, value = value }
            end
        end
    end
    for _, hand in ipairs({ "main", "off" }) do
        table_sort(hands[hand], function(a, b)
            if a.value ~= b.value then return a.value > b.value end
            return tostring(a.row.id) < tostring(b.row.id)
        end)
    end
    return hands
end

-- A listing with the best other hand you own (FRV-609): the entry of the two together against the two-hander you wield
-- (pct or empty, value, gain, old as an entry of trade/Upgrades.lua; noUp = true under 0.5%), partner (its row) and
-- hand ("main" or "off": where the listing goes). nil when you own none, or the item is worth nothing on the scale or
-- barred by a rule: such an item is never an upgrade
function FM.UpgradePartnerEntry(row, scale, hands)
    local value = hands and not row.owned and ValueOf(row, scale)
    if not value then return nil end
    local best, hand
    for _, own in ipairs({ "main", "off" }) do
        if Fits(row.equipLoc, own, hands.dual) then
            for _, p in ipairs(hands[own == "main" and "off" or "main"]) do
                if OneOf(p.row) ~= OneOf(row) then -- the best one that is not this very item
                    if not best or p.value > best.value then best, hand = p, own end
                    break
                end
            end
        end
    end
    if not best then return nil end
    local entry = { value = value + best.value, old = hands.old, partner = best.row, hand = hand }
    if hands.old > 0 then
        entry.gain = entry.value - hands.old
        entry.pct = entry.gain / hands.old
        entry.noUp = entry.pct < MIN_PCT or nil
    else
        entry.empty, entry.gain = true, entry.value -- worth nothing on this scale: no %, as for an empty slot (old = 0)
    end
    return entry
end

---------------------------------------------------------------- pairs to buy

-- The id of the pair of two rows, the same either way round
function FM.UpgradePairId(a, b)
    a, b = tostring(a.id), tostring(b.id)
    if b < a then a, b = b, a end
    return "pair:" .. a .. "+" .. b
end

-- The pieces that can be the best other hand of some piece: the ones no cheaper piece matches or beats. One beaten by a
-- single other item (OneOf) stays (that item cannot be its own other hand). A list in the order of the price
local function Worthwhile(pieces)
    local sorted = {}
    for i, p in ipairs(pieces) do sorted[i] = p end
    table_sort(sorted, function(a, b)
        if a.price ~= b.price then return a.price < b.price end
        if a.worth ~= b.worth then return a.worth > b.worth end
        return tostring(a.row.id) < tostring(b.row.id)
    end)
    local out = {}
    local first, firstID, second = -math_huge, nil, -math_huge -- the best worth so far, its item, the best of another item
    for _, p in ipairs(sorted) do
        local own = OneOf(p.row) == firstID
        if p.worth > (own and first or second) then
            out[#out + 1] = p
            if p.worth > first then
                if not own then second = first end
                first, firstID = p.worth, OneOf(p.row)
            else
                second = p.worth
            end
        end
    end
    return out
end

-- The pieces of each set among pieces: { [setID] = list }
local function BySet(pieces)
    local out = {}
    for _, p in ipairs(pieces) do
        if p.setID then
            out[p.setID] = out[p.setID] or {}
            out[p.setID][#out[p.setID] + 1] = p
        end
    end
    return out
end

-- The gain of two pieces over the two-hander, the set bonuses counted with Set checked: each piece's own share, or for
-- two pieces of one set what they do together. nil for one item twice (OneOf) and for what is no upgrade (under 0.5%)
local function Gain(main, off, hands, base)
    if OneOf(main.row) == OneOf(off.row) then return nil end
    local total = main.worth + off.worth + base
    if main.setID and main.setID == off.setID then
        local delta = FM.UpgradeSetSwap({ [MAIN_HAND] = main.row, [OFF_HAND] = off.row }, hands.scale)
        total = main.value + off.value + (delta or 0)
    end
    local gain = total - (hands.old > 0 and hands.old or 0)
    if gain <= 0 or (hands.old > 0 and gain / hands.old < MIN_PCT) then return nil end
    return gain
end

-- The pairs of listings that beat the two-hander you wield, while hands (FM.UpgradeHands) says you wield one. rows: the
-- listings a pair may be made of (the tab's, inside Level and Rarities); typical: the list's typical price
-- (FM.CostBenefit's), nil without a list: then the median price of the pieces; mode: "bis" pairs each piece with the
-- other hand that gives the most, else with the one that gives the best Cost-Benefit (gain / (price + typical));
-- slotOn(equipLoc): the slots the tab shows. Every piece that beats what you own for its hand (else yours is the better
-- other hand, and free) is in a row with its best other hand, each pair once. Returns the rows, the pair with the best
-- Cost-Benefit whatever slots show (so Slots, BIS and BCS change no number: it takes part in the list's 100%), nil for
-- none, and the typical price used. A pair row: { bundle = true, pair = true, bothHands = true, id = key =
-- FM.UpgradePairId, pieces = { main hand's row, off hand's row }, price, gain, pct or empty, replaces and old (the
-- two-hander's link and value), minLevel and quality (the highest of the two), tooHigh, changes (the set bonuses, as a
-- row's setInfo.changes), cbRaw }
function FM.UpgradePairs(hands, rows, typical, mode, slotOn)
    if not hands then return {}, nil, typical end
    local sets = hands.sets and FM.UpgradeSetSwap and true or false
    -- what losing the two-hander alone does to the set bonuses, and each piece's own share on top of it
    local base = sets and FM.UpgradeSetSwap({ [MAIN_HAND] = false }, hands.scale) or 0
    local all, prices = { main = {}, off = {} }, {}
    for _, row in ipairs(rows) do
        local value = ValueOf(row, hands.scale)
        if value then
            local piece = { row = row, value = value, worth = value, price = row.price or 0 }
            piece.setID = sets and FM.UpgradeSetOfItem(row.itemID) or nil
            if piece.setID then
                piece.worth = value + (FM.UpgradeSetSwap({ [MAIN_HAND] = row }, hands.scale) or base) - base
            end
            local used = false
            for hand, list in pairs(all) do
                local mine = hands[hand][1]
                if Fits(row.equipLoc, hand, hands.dual) and not (mine and mine.value >= piece.worth) then
                    list[#list + 1] = piece
                    used = true
                end
            end
            if used then prices[#prices + 1] = piece.price end
        end
    end
    typical = typical or FM.MedianPrice(prices)
    if not (all.main[1] and all.off[1]) then return {}, nil, typical end

    -- the best partner of a piece among others (and the ones of its own set, whose bonus the order by worth leaves out)
    -- by "gain" or "cbRaw", then the lower price, then the id, better than best when one is given
    local function Best(piece, isMain, others, ofSet, by, best)
        for _, list in ipairs({ others, piece.setID and ofSet[piece.setID] or {} }) do
            for _, other in ipairs(list) do
                local main, off = isMain and piece or other, isMain and other or piece
                local gain = Gain(main, off, hands, base)
                if gain then
                    local price = main.price + off.price
                    local cost = price + typical
                    local cbRaw = cost > 0 and gain / cost or gain
                    local score = by == "gain" and gain or cbRaw
                    if not best or score > best.score or (score == best.score and (price < best.price
                        or (price == best.price and FM.UpgradePairId(main.row, off.row) < FM.UpgradePairId(best.main.row, best.off.row)))) then
                        best = { main = main, off = off, gain = gain, price = price, cbRaw = cbRaw, score = score }
                    end
                end
            end
        end
        return best
    end
    local function Row(pair)
        local main, off = pair.main.row, pair.off.row
        local row = { bundle = true, pair = true, bothHands = true, pieces = { main, off }, price = pair.price, gain = pair.gain,
            cbRaw = pair.cbRaw, replaces = hands.link, old = hands.old, minLevel = 0, quality = 0, id = FM.UpgradePairId(main, off) }
        row.key = row.id
        if hands.old > 0 then row.pct = pair.gain / hands.old else row.empty = true end
        for _, piece in ipairs(row.pieces) do
            if (piece.minLevel or 0) > row.minLevel then row.minLevel = piece.minLevel end
            if (piece.quality or 0) > row.quality then row.quality = piece.quality end
            if piece.tooHigh then row.tooHigh = true end
        end
        if sets then
            local _, changes = FM.UpgradeSetSwap({ [MAIN_HAND] = main, [OFF_HAND] = off }, hands.scale)
            row.changes = changes
        end
        return row
    end

    -- the best Cost-Benefit of all of them
    local top
    local offs, offSets = Worthwhile(all.off), BySet(all.off)
    for _, list in ipairs({ Worthwhile(all.main), all.main }) do
        for _, main in ipairs(list) do
            if list ~= all.main or main.setID then -- of the whole list only the set pieces
                top = Best(main, true, offs, offSets, "cbRaw", top)
            end
        end
    end

    -- the rows: the pieces of the slots shown, each with its best other hand among them
    local shown = { main = {}, off = {} }
    for hand, list in pairs(all) do
        for _, piece in ipairs(list) do
            if not slotOn or slotOn(piece.row.equipLoc) then shown[hand][#shown[hand] + 1] = piece end
        end
    end
    local by = mode == "bis" and "gain" or "cbRaw"
    local best = {} -- piece -> its best pair; a one-hander you can hold in either hand: the better of the two
    for _, hand in ipairs({ "main", "off" }) do
        local other = hand == "main" and "off" or "main"
        local others, ofSet = Worthwhile(shown[other]), BySet(shown[other])
        for _, piece in ipairs(shown[hand]) do best[piece] = Best(piece, hand == "main", others, ofSet, by, best[piece]) end
    end
    local out, seen = {}, {}
    for _, pair in pairs(best) do
        local id = FM.UpgradePairId(pair.main.row, pair.off.row)
        if not seen[id] then
            seen[id] = true
            out[#out + 1] = Row(pair)
        end
    end
    table_sort(out, function(a, b) return a.id < b.id end)
    return out, top and Row(top) or nil, typical
end

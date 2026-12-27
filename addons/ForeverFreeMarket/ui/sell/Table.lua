local _, FM = ...

-- Selling's columns, its row tooltip with the hints under it, and the text of an empty list
-- (what the files of ui/sell/ share: the first of these, Rows.lua)

local ipairs = ipairs
local math_floor = math.floor
local math_min = math.min
local string_format = string.format

local SP = FM.SellParts
local GREY, RED, ORANGE, GREEN, LABEL, HEAD, HOURS = SP.GREY, SP.RED, SP.ORANGE, SP.GREEN, SP.LABEL, SP.HEAD, SP.HOURS
local IsNumber, Money, Name, QualityName, Deposit = SP.IsNumber, SP.Money, SP.Name, SP.QualityName, SP.Deposit

---------------------------------------------------------------- columns

local function Hours(duration)
    return (HOURS[duration] or "?") .. "h"
end

-- Why the row's Length is what it is
local function LengthWhy(row)
    return row.lengthWhy and FM.LengthWhy(row.duration, row.lengthWhy) or "Settings > Marketplace > Selling tab length"
end

-- The columns' width: the listings panel takes the rest of the window (FRV-734, ui/table/)
FM.SELL_LIST_W = 515 -- (its columns together)

FM.SELL_COLUMNS = {
    -- the eye of a price watch after the name (FRV-145)
    { title = "Item", width = 170, align = "LEFT",
        text = function(r) return QualityName(r.key, r.name) .. (FM.WatchMark and FM.WatchMark(r.key) or "") end,
        sort = function(r) return r.name or Name(r.key) end },
    { title = "Units", tip = "Units: what you hold of it in your bags (the bank's in the row tooltip: they can't be posted from there).",
        width = 45, text = function(r) return FM.FormatCount(r.units) end, sort = function(r) return r.units end },
    { title = "List at", tip = "List at: the price per unit to list at, the marketplace's rule in every tab: 1c under the cheapest auction of others (never under 1s for an item that does not stack), never under your own cheapest auction. In a risen market, with the cheapest auction over the item's average of the last 7 days: half way between the two, never over 150% of that average. An \"of the ...\" variant: the same on its own listings. Orange: the cheapest listing is under 80% of the usual price, the market is low today, or an estimate from the other variants (the row tooltip tells which). Selecting a row at the AH checks its price.",
        width = 85, text = function(r)
            return Money(r.listAt, (r.low or r.estimate) and ORANGE or nil)
        end, sort = function(r) return r.listAt end },
    { title = "Length", tip = "Length: 2h or 8h, the one that leaves more: 2h when the margin is small against the deposit an unsold listing loses (the row tooltip says why); an item on the Picks tab starts with its pick's. Or the one length of Settings > Marketplace > Selling tab length. 24h only when you choose it. The bar below can change it for one post.", width = 50,
        text = function(r) return Hours(r.duration) end, sort = function(r) return HOURS[r.duration] end },
    { title = "You get", tip = "You get: all units at List at, after the AH's 5% cut.", width = 85, default = true,
        text = function(r) return Money(r.youGet) end, sort = function(r) return r.youGet end },
    { title = "Profit", tip = "Profit: You get less the gold these units cost (your purchases, the materials of your crafts, a vendor's price; looted or gathered units and units held before Forever Free Market count at no cost), as the item tooltip shows. Red: listing at this price loses money. \"-\": what they cost is not known yet.",
        width = 80, text = function(r)
            if not r.profit then return GREY .. "-|r" end
            return Money(r.profit, r.profit < 0 and RED or GREEN)
        end, sort = function(r) return r.profit end }
}

---------------------------------------------------------------- tooltip

local function Line(tip, label, value)
    tip:AddLine(LABEL .. label .. ":|r  " .. (value or ""), 1, 1, 1, true)
end

local function Header(tip, text)
    tip:AddLine(" ")
    tip:AddLine(HEAD .. text .. "|r")
end

-- (a "blend" has its own text, row.why: FM.RisenText)
local SRC_TEXT = { ah = "1c under the cheapest auction of others",
    own = "your own cheapest auction (never undercut)",
    history = "its usual price (no listing of it seen now)", est = "an estimate from the other \"of the ...\" variants", last = "the last price seen (nothing listed now)" }

-- "about 6h at 40 per 12h", "more than a week", nil while not measured
local function SellTime(units, rate)
    if not (IsNumber(rate) and rate > 0) then return nil end
    local hours = units / (rate / 12)
    local when
    if hours < 1 then
        when = "under an hour"
    elseif hours < 48 then
        when = string_format("about %dh", math_floor(hours + 0.5))
    elseif hours < 24 * 7 then
        when = string_format("about %d days", math_floor(hours / 24 + 0.5))
    else
        when = "more than a week"
    end
    return when .. string_format(" at %s per 12h", FM.FormatCount(math_floor(rate + 0.5)))
end

-- Why a variant's price is an estimate: what is known of its listings, no more
local function EstimateWhy(row)
    if not row.bonus then return "Its \"of the ...\" is not loaded yet" end
    if row.p and row.p.short then return "The AH sent only the cheapest part of a long list, without this variant" end
    if row.p and (row.p.unread or 0) > 0 then return "No listing is known to be of this variant" end
    return "Nobody lists this variant"
end

-- The row tooltip's lines (also a sticky window's); its sections Market and Listing follow Settings > Tooltips (FRV-546,
-- FM.TipSection: tip is then the writer of ui/RowTips.lua)
-- (above: under the item's own tooltip, which has its name)
function FM.SellTooltipLines(tip, row, above)
    if not above then tip:AddLine(QualityName(row.key, row.name)) end
    -- your units in your bags and what you get are the Units and You get columns' (FRV-551); the bank's are not
    if (row.bank or 0) > 0 then
        if above then tip:AddLine(" ") end
        tip:AddLine(GREY .. "+" .. FM.FormatCount(row.bank) .. " in the bank" .. (row.variants and " (of every \"of the ...\")" or "") .. ": they can't be posted from there|r", 1, 1, 1, true)
    end
    if FM.TipSection then FM.TipSection(tip, "market") end
    Header(tip, "Market")
    local ladder = row.p and row.p.ladder or {}
    if ladder[1] then
        local parts = {}
        for i = 1, math_min(4, #ladder) do
            parts[#parts + 1] = Money(ladder[i][1]) .. " x" .. FM.FormatCount(ladder[i][2])
        end
        Line(tip, "Others now", table.concat(parts, ", ") .. (#ladder > 4 and (GREY .. " ...|r") or ""))
    else
        Line(tip, "Others now", GREY .. (row.p and row.p.short and "none in the part the AH sent|r" or "none listed|r"))
    end
    Line(tip, "Usual price", Money(row.usual) .. GREY .. FM.UsualDaysText(row.usualDays) .. "|r")
    -- a variant: what the others of the item ask, and the listings that count for none
    local sisters = row.variants and row.p.sisters
    if sisters then
        tip:AddLine(GREY .. (sisters.n > 1 and string_format("%d other variants list from %s to %s.", sisters.n,
            FM.FormatMoney(sisters.low), FM.FormatMoney(sisters.high)) or ("One other variant lists from " .. FM.FormatMoney(sisters.low) .. "."))
            .. "|r", 1, 1, 1, true)
    end
    if row.variants and (row.p.unread or 0) > 0 then
        tip:AddLine(GREY .. FM.FormatCount(row.p.unread) .. (row.p.unread == 1 and " listing" or " listings")
            .. " left out: the AH did not tell their variant.|r", 1, 1, 1, true)
    end
    if IsNumber(row.ownMin) then Line(tip, "Your cheapest", Money(row.ownMin)) end
    if row.listAt then
        local atYours = 0
        for _, level in ipairs(ladder) do
            if level[1] <= row.listAt then atYours = atYours + level[2] end
        end
        Line(tip, "Others at your price", FM.FormatCount(atYours) .. GREY .. " units at or under it|r")
    end
    tip:AddLine(GREY .. (row.at and ("Prices of a search " .. FM.FormatAge(FM.Now() - row.at) .. " ago.")
        or "Prices of the latest snapshot; selecting the row at the AH checks them.") .. "|r", 1, 1, 1, true)
    if FM.TipSection then FM.TipSection(tip, "listing") end
    Header(tip, "Listing")
    Line(tip, "List at", Money(row.listAt, (row.low or row.estimate) and ORANGE or nil) .. (row.src and (GREY .. "  " .. (row.why or SRC_TEXT[row.src]) .. "|r") or ""))
    if row.low then tip:AddLine(ORANGE .. "The cheapest listing is under 80% of the usual price: the market is low today.|r", 1, 1, 1, true) end
    if row.estimate then
        tip:AddLine(ORANGE .. EstimateWhy(row) .. ": the price is an estimate from the other variants, look at it before you post.|r", 1, 1, 1, true)
    end
    Line(tip, "Length", Hours(row.duration) .. GREY .. "  " .. LengthWhy(row) .. "|r")
    for d = 1, 3 do
        Line(tip, "Deposit " .. Hours(d), Money(Deposit(row.key, row.units, d, row.kind, nil)))
    end
    Line(tip, "Sells in", (SellTime(row.units, row.rate) or (GREY .. "not measured yet|r"))
        .. (row.variants and row.rate and (GREY .. " (all variants)|r") or ""))
    -- how many of your units sold (FRV-1010): "Sold in the last 30 days: 9 of 12 (75%)"
    local soldLabel, soldValue
    if FM.SoldLine then soldLabel, soldValue = FM.SoldLine(row.key) end
    if soldLabel then Line(tip, soldLabel, soldValue) end
    if row.profit then
        local of = row.knownN < row.units - 0.0005 and (GREY .. string_format("  for the %s of %s units with a known cost (%s)",
            FM.FormatCount(math_floor(row.knownN + 0.5)), FM.FormatCount(row.units), FM.FormatMoney(row.paid)) .. "|r")
            or (GREY .. (row.paid >= 0.5 and ("  they cost you " .. FM.FormatMoney(row.paid)) or "  they cost you nothing") .. "|r")
        Line(tip, "Profit", Money(row.profit, row.profit < 0 and RED or GREEN) .. of)
    end
end

-- The hints at the bottom of the hover tooltip, each from the help source (FM.GuideHint, FRV-450)
function FM.SellHints(tip, row, tab)
    local r, g, b = 0.4, 0.75, 1
    FM.HintLine(tip, FM.ahOpen and FM.GuideHint("sell.select", "select it for the post bar (its price is checked)", row, tab)
        or FM.GuideHint("sell.select", nil, row, tab), r, g, b)
    FM.HintLine(tip, FM.GuideHint("row.link", nil, row, tab), r, g, b)
    FM.RowCommonHints(tip, row, r, g, b, tab)
    FM.HintLine(tip, FM.GuideHint("row.menu", "menu", nil, tab), r, g, b)
end

-- The text of an empty list (what the tab is: its tab button's tooltip, ui/table/Tabs.lua)
function FM.SellEmptyText()
    return "Nothing in your bags can go to the AH (soulbound, quest and bind on pickup items never can)."
end

-- Handed on to the files after this one
SP.EstimateWhy, SP.Hours, SP.LengthWhy = EstimateWhy, Hours, LengthWhy

local _, FM = ...

-- The row tooltips of each tab, what a row's Shift+click snipes, the hints at the tooltip's bottom and the recorder
-- that copies a tooltip into a sticky window
local T = FM.TableUI

local type = type
local ipairs = ipairs
local pairs = pairs
local tostring = tostring
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_sort = table.sort

local GREY, GREEN, RED, ORANGE, LEVEL_ICON, WHITE = T.GREY, T.GREEN, T.RED, T.ORANGE, T.LEVEL_ICON, T.WHITE
local Money, P1g, Count, IconText, QualityColor, Name = T.Money, T.P1g, T.Count, T.IconText, T.QualityColor, T.Name
local LevelFor, FarmLevel, KIND_LABEL, PickKind = T.LevelFor, T.FarmLevel, T.KIND_LABEL, T.PickKind
local TAB_BY_ID, USE_SHORT = T.TAB_BY_ID, T.USE_SHORT
local CurrentTab, KeptRows, ViewOf = T.CurrentTab, T.KeptRows, T.ViewOf

---------------------------------------------------------------- tooltips
-- Sections with a gold heading and a blank line before, "label: value" lines and material lines that wrap (one string
-- each: double lines are not used, wrapped ones overlap on this client), grey notes that wrap. A row tooltip is about
-- FM.ROW_TIP_WIDTH wide in every tab (FRV-195, the maintainer's "max-width" after a tooltip as wide as half the
-- screen): its lines wrap at that width (FM.RowTipWidth), a sticky window uses the same width.

FM.ROW_TIP_WIDTH = 340 -- about a third of the 1.48 tooltip of the maintainer's screenshot

-- The hover tooltip's width (FRV-195): the client has no maximum width, so its minimum is set to FM.ROW_TIP_WIDTH and
-- every line of a row tooltip wraps at it; set back to 0 when the tooltip hides, so tooltips that share GameTooltip
-- (the bags, Blizzard's own) keep their width. A hook on OnHide, no field on the tooltip (docs/forever-api-notes.md)
function FM.RowTipWidth(tip)
    if not (tip and tip.SetMinimumWidth) then return end
    if not FM.rowTipHooked and tip.HookScript then
        FM.rowTipHooked = true
        tip:HookScript("OnHide", function(self)
            if FM.rowTipWide then
                FM.rowTipWide = nil
                self:SetMinimumWidth(0)
            end
        end)
    end
    FM.rowTipWide = true
    tip:SetMinimumWidth(FM.ROW_TIP_WIDTH)
end

local LABEL = "|cFFB0B0B0"
local HEAD = "|cFFFFD100"
local HINT_R, HINT_G, HINT_B = 0.4, 0.75, 1 -- the light blue of the click hints

-- Where the builders below write: GameTooltip on hover, a recorder for a sticky window (FRV-80, RowLines)
local TT = GameTooltip

local function Header(text)
    TT:AddLine(" ")
    TT:AddLine(HEAD .. text .. "|r")
end

local function Line(label, value)
    TT:AddLine(LABEL .. label .. ":|r  " .. (value or ""), 1, 1, 1, true)
end

local function Note(text, color)
    TT:AddLine((color or GREY) .. text .. "|r", 1, 1, 1, true)
end

-- The section of Settings > Tooltips the lines after it belong to (FRV-546, ui/RowTips.lua FM.TipSection): called
-- before the section's heading, so a section that is off drops it and the blank line before it too
local function Sec(id)
    FM.TipSection(TT, id)
end

-- The reputation a recipe still to learn asks for and where you stand (FRV-246): the client's own line ("Requires
-- Timbermaw Hold - Exalted", ITEM_REQ_REPUTATION) with "(you have Honored)", red while you are below it; nil for none
-- or not known yet (the pattern item not loaded: the next hover reads it)
function FM.RepLine(craft)
    -- a recipe over the reputation level names the requirement the filter does (FM.RepLocked, FRV-325)
    local rep = (FM.RepLocked and FM.RepLocked(craft)) or (FM.CraftRep and FM.CraftRep(craft))
    if not rep then return nil end
    -- another character's recipe (FRV-12): its standing is not known
    if FM.RepFor then rep = FM.RepFor(craft, rep) end
    local fmt = ITEM_REQ_REPUTATION
    if type(fmt) ~= "string" or FM.IsSecret(fmt) or select(2, fmt:gsub("%%s", "")) ~= 2 or fmt:find("%%%d") then
        fmt = "Requires %s - %s"
    end
    -- met: one rule with "Over reputation level" (FM.RepMet, FRV-325)
    local met, have, hidden = FM.RepMet(rep)
    local you
    if rep.who then
        you = tostring(rep.who) .. "'s standing is not known"
    elseif have then
        you = "you have " .. FM.StandingName(have)
    elseif hidden then
        you = "your standing is not known: expand every header of your Reputation window"
    else
        you = "you have no standing yet"
    end
    return string_format(fmt, rep.faction, FM.StandingName(rep.standing)) .. " (" .. you .. ")", met
end

-- A Vendor flip's row tooltip (FRV-327; the Vendor tab's rows until 1.88): where to buy, the vendor (the cheapest one,
-- its limited stock), the profit per unit and the break-even; Sell and Market as every row tooltip
-- has them (ui/RowTips.lua, FRV-68). What the Flip tab's columns show (Buy, Gold, Sells, Expected, Worst) and why that
-- many units (the help's Vendor flip, core/Guide.lua) are not repeated there (FRV-551); onList: a row of Favorites,
-- Ignored or the Watchlist, whose columns show none of them, keeps the buy and the outcome
local function VendorTooltip(row, onList)
    local o = row.offer
    Sec("flip")
    Header(row.strategy or "Vendor flip")
    if onList then
        Line("Buy", string_format("%s at %s", Count(row.units or 0), Money(row.top or row.vendorUnit)) .. GREY .. "  from the vendor|r")
        Line("Gold needed", Money(row.cost))
    end
    local where, others = FM.VendorPlace(row.key, o) -- the vendor nearest to you (FRV-650)
    Line("Where", WHITE .. where .. "|r")
    Line("Vendor price", Money(o and o.price) .. ((o and o.stack or 1) > 1 and string_format(GREY .. "  per %d|r", o.stack) or ""))
    -- the price for you: seen at another standing (FRV-409), your Legacy perk Bartering (FRV-411)
    local rep, barter
    if FM.VendorPriceNotes then rep, barter = FM.VendorPriceNotes(o) end
    if rep then Note(rep) end
    if barter then Note(barter) end
    if o and o.limited then Note("Limited stock: " .. o.limited .. " at a time; the buy is never more.", ORANGE) end
    if others then Note(others) end
    if onList then
        Line("Sells", string_format("about %d%% in 8h", math_floor((row.chance or 0) * 100 + 0.5)))
        Line("Expected profit", P1g(row.expected))
        Line("Worst case", P1g(row.worst) .. GREY .. "  nothing sells in 8h: listed again at 85%|r")
    end
    Line("Profit per unit", P1g(row.unitProfit))
    Line("Min. price", Money(row.minSell) .. GREY .. "  break-even|r" .. FM.TipDepNote(row))
    FM.TipSell(TT, row, FM.TipSellText(row) .. GREY .. "  now, 8h|r")
    if row.usual then
        Line("Usual price", Money(row.usual) .. GREY .. "  median daily low, last week" .. FM.UsualDaysText(row.usualDays) .. "|r")
    end
    FM.TipMarket(TT, row)
end

-- The Flip tab's row tooltip (FRV-135, FRV-279): the break-even (a Dip: when the price is back; a Buy-out: how much of
-- one listing sells), the list price (Sell), then why (the usual price, the price now, the ladder's cheap levels and the
-- wall, what stays under the list price, the buyers and the batch, the units listed), the backtest's line of its
-- strategy and kind, the market (Sell and Market as every row tooltip has them, ui/RowTips.lua, FRV-68; the buyers are
-- in Why). What the Flip tab's columns show (Buy, Gold, Expected, Worst, a plain flip's share that sells) is not
-- repeated there (FRV-551); onList: a row of Favorites, Ignored or the Watchlist, whose columns show none of them,
-- keeps them
-- The Backtest header (FRV-428): its numbers and a Dip's chances were measured on the author's realm, an estimate on
-- another (FLIP.BACKTEST: tools/fm_analyze.py flips on 25.8 days to 2026-12-10)
local BACKTEST_HEAD = "Backtest" .. GREY .. "  measured on the author's realm, Nov to Dec 2026|r"
local function FlipTooltip(row, onList)
    if row.kind == "vendor" then return VendorTooltip(row, onList) end -- a Vendor flip (FRV-327)
    local dip = row.kind == "dip"
    local pct = function(x) return math_floor((x or 0) * 100 + 0.5) end
    local kind = row.st and row.st.commodity and "commodity" or "item"
    Sec("flip")
    Header(row.strategy or "Flip")
    if onList then
        Line("Buy", string_format("%s up to %s", Count(row.units), Money(row.top)))
        Line("Gold needed", Money(row.cost))
    end
    if dip then
        Line("Back at it", string_format("about %d%% within 8h, %d%% within a day, %d%% within 2 days", pct(row.p8), pct(row.p24),
            pct(row.p48)))
    elseif row.batch and row.units > row.batch then
        -- a buy over one listing (a Buy-out, FRV-279): the share of one listing, the rest at half the list price; a plain
        -- flip's share is the Sells column's alone (FRV-551)
        Line("Sells", string_format("about %d%% of one listing (%s) in 8h; the rest counts at half the list price",
            pct(row.chance), Count(row.batch)))
    elseif onList then
        Line("Sells", string_format("about %d%% in 8h", pct(row.chance)))
    end
    if onList then
        Line("Expected profit", P1g(row.expected))
        Line("Worst case", P1g(row.worst) .. GREY .. (dip and "  the price does not come back: sold near today's"
            or "  nothing sells in 8h: listed again at 85%") .. "|r")
    end
    Line("Min. price", Money(row.minSell) .. GREY .. "  break-even of your buy|r")
    if dip then
        FM.TipSell(TT, row, Money(row.sell) .. GREY .. string_format("  once the price is back (95%% of usual), estimated %dh|r", row.hours or 0))
    else
        -- the cheapest listing of others that stays after the buy (FRV-172: the list price is just under it)
        FM.TipSell(TT, row, Money(row.sell) .. GREY .. "  now, 8h;  " .. FM.FlipNextText(row) .. "|r")
        -- why it lists under the cheapest listing that stays: the cap (a Buy-out: or the Dip's target)
        local capText = FM.FlipCapText and FM.FlipCapText(row)
        if capText then Note(capText) end
    end
    Sec("why")
    Header("Why")
    Line("Usual price", Money(row.usual) .. GREY .. FM.UsualDaysText(row.usualDays) .. "|r")
    local inDip = row.kind ~= "under" -- a Buy-out and a Dip: the whole market under its usual price
    local now = inDip and row.rp or row.top
    if now and row.usual and row.usual > 0 then
        Line(inDip and "Price now" or "Cheap units", Money(now) .. GREY .. string_format("  %d%% under usual%s|r",
            pct(1 - now / row.usual), inDip and "" or string_format(", the wall at %s", FM.FormatMoney(row.wall or 0))))
    end
    -- a commodity's shallow Dip (FRV-319): what makes it one
    if row.shallow then
        Note(string_format("A shallow dip: a commodity over 75%% of its usual price. Its units up to %d%% of usual are bought, for %s at most.",
            pct(FM.FLIP.SHALLOW_BUY), FM.FormatMoney(FM.FLIP.SHALLOW_COST)))
    end
    -- a thin market's Buy-out (FRV-336): what makes it one
    if row.thin then
        Note(string_format("Thin market: %s buyers a day, bought at most at %d%% of the usual price and for %s at most.",
            Count(row.buyers or 0), pct(FM.FLIP.THIN_TOP), FM.FormatMoney(FM.FLIP.THIN_GOLD)))
    end
    -- what stays of others under the list price (FRV-279): none for a Buy-out, a Dip's depth with its hours of buyers
    if row.kind == "buyout" then
        Line("Under your price", string_format("none of others: all %s are bought", Count(row.units)))
    elseif dip then
        Line("Under your price", string_format("%s of others (about %dh of buyers)", Count(row.depth or 0),
            math_floor((row.depthHours or 0) + 0.5)))
    end
    Line("Buyers", string_format("%s a day; one listing sells %s", Count(row.buyers or 0), Count(row.batch or 0)))
    Line("Listed", string_format("%s by others; 2 days of buyers are %s", Count(row.listed or 0), Count(2 * (row.buyers or 0))))
    local bt = FM.FLIP.BACKTEST[row.kind] and FM.FLIP.BACKTEST[row.kind][kind]
    if row.shallow then bt = FM.FLIP.BACKTEST.shallow[kind] end -- a shallow Dip's own line (FRV-319)
    if row.thin then
        -- a thin market's own line (FRV-336), by the strict count alone (FRV-313's until 1.96, FRV-340, FRV-355)
        local t = FM.FLIP.BACKTEST.thin.item
        Sec("backtest")
        Header(BACKTEST_HEAD)
        Line("Buy-out, thin market", string_format("%d buy-outs, %+d%% by the strict count, %s", t[1], t[2],
            t[3] >= 100 and "every one with a gain" or string_format("%d%% with a gain", t[3])))
    elseif bt then
        Sec("backtest")
        Header(BACKTEST_HEAD)
        Line(string_format("%s, %s", row.shallow and "Dip over 75% of usual" or row.strategy,
            kind == "commodity" and "commodities" or "items"), string_format(
            "%d%% of the rows gained, %+d%% on the gold; strict count %d%%, %+d%%", bt[1], bt[2], bt[3], bt[4]))
    end
    FM.TipMarket(TT, row, nil, true)
    if row.today then Line("Today", Money(row.today)) end
    -- judged on an AH search newer than the deep scan (FRV-390): its listings, as Picks judges it
    if row.live then
        Note(string_format("From the AH search at %s: its listings now, newer than the deep scan.", date("%H:%M", row.live)), GREY)
    end
    local stale, _, at = FM.FlipStale(row)
    if stale and at then
        Note(string_format("Prices from %s: a click searches the AH.", date("%H:%M", at)), ORANGE)
    else
        Note("Cheap listings go fast: a click searches the AH.", ORANGE)
    end
end

-- A pick's Confidence section with nothing to say (FRV-547): 100% and no note under it, so it is left out. reasons[i]
-- is its heading
local function ConfQuiet(pick, reasons, i)
    if math_floor((pick.conf or 0) * 100 + 0.5) < 100 then return false end
    for j = i + 1, #reasons do
        local kind = reasons[j][1]
        if kind == "h" or kind == "s" then break end
        if kind ~= "c" then return false end
    end
    return true
end

-- pick.reasons: { "h", text, section } heading (section: its id in Settings > Tooltips, FRV-546; the lines up to the
-- next heading or shared section belong to it), { "l", label, value } line, { "n", text, color } note, { "w" } the vendor
-- a vendor flip buys at, written now (the nearest one as of the last plan pass, FRV-650), { "p", label }
-- the Make line of a craft pick, written now from what you crafted since its plan (FRV-104: "20 / 51"; FRV-547: only
-- once some are crafted), { "c", expected } the Confidence line, written from pick.conf (FRV-547: "85% of the expected
-- 69s 85c = 59s 37c"; the section is left out at 100% without a note), { "t", n } the Station line of pick.stations[n],
-- written from what became of it (FRV-740, trade/Stations.lua), { "s", id } a section every row tooltip shares
-- (FRV-68, ui/RowTips.lua: recipe, materials, result, sell, market; each sets its own section), from the pick's row
-- and the data its plan handed over
local function PickTooltip(pick)
    Note((KIND_LABEL[PickKind(pick)] or pick.kind) .. GREY .. string_format("  pick #%d", pick.rank or 0) .. "|r", WHITE)
    -- a frozen plan (FRV-404): it stays as you froze it, one line (FRV-547), or as you accepted it (FRV-626); what the
    -- AH can no longer give it in red
    if pick.frozen and FM.PickDone and FM.PickDone(pick) then
        local hides = FM.GuideKeys("pick.done") -- nil: that click is not bound (FRV-709)
        Note("Completed." .. (hides and (" " .. hides .. " hides it.") or ""), GREEN)
    elseif pick.frozen then
        local at = type(pick.accepted) == "number" and pick.accepted or pick.frozenAt
        Note((pick.accepted and "Accepted, plan frozen" or "Frozen") .. (type(at) == "number" and (" " .. FM.FormatDate(at, true) .. date(" %H:%M", at)) or "")
            .. " (right-click: Unfreeze this plan)", FM.COLOR.BLUE)
        for _, line in ipairs(FM.FrozenShortText and FM.FrozenShortText(pick, true) or {}) do Note(line, RED) end
    end
    -- the units it keeps for your other picks (FRV-722): its Expected counts them at what those save
    local keep = FM.PickKeepNote and FM.PickKeepNote(pick)
    if keep then Note(keep) end
    local reasons = pick.reasons or {}
    local skip = false
    for i, r in ipairs(reasons) do
        if r[1] == "h" or r[1] == "s" then skip = r[1] == "h" and r[3] == "conf" and ConfQuiet(pick, reasons, i) end
        if skip then
            -- the quiet Confidence section: nothing of it
        elseif r[1] == "h" then
            Sec(r[3])
            Header(r[2])
        elseif r[1] == "w" or (r[1] == "l" and r[2] == "Where" and pick.kind == "vendor") then
            -- (a pick frozen before 1.177 has its vendor's name as a line)
            local where, others = FM.VendorPlace(pick.key, pick.offer)
            Line("Where", where)
            if others then Note(others) end
        elseif r[1] == "l" then
            Line(r[2], r[3])
        elseif r[1] == "p" then
            local crafted = FM.PickProgress and FM.PickProgress(pick)
            if crafted and crafted > 0 then Line(r[2], FM.PickMakeText(pick)) end
        elseif r[1] == "c" then
            local e = tonumber(r[2]) or 0
            Note(string_format("%d%% of the expected %s = %s", math_floor((pick.conf or 0) * 100 + 0.5), Money(e),
                Money(math_floor(e * (pick.conf or 0) + 0.5))), WHITE)
        elseif r[1] == "t" then
            -- its crafting station as it is now (FRV-740, trade/Stations.lua)
            local station = type(pick.stations) == "table" and pick.stations[r[2]]
            if station then
                local text, color = FM.PickStationText(pick, station)
                Line("Station", (color or WHITE) .. text .. "|r")
            end
        elseif r[1] == "s" then
            FM.TipPickSection(TT, r[2], pick)
        else
            Note(r[2], r[3])
        end
    end
end

-- Under a Farm part the market's depth cut (FRV-297): what the AH buys a day and what one session brings
local function DepthNote(p)
    if p.cut then
        Note(string_format(p.hours == 1 and "      the AH buys about %s a day, %d hour of farming brings %s"
            or "      the AH buys about %s a day, %d hours of farming bring %s", Count(p.perDay), p.hours or 2, Count(p.units)))
    end
end

-- Under a Farm part what its usual price did in the 7 days before (FRV-694): nothing for a steady one
local function TrendNote(p)
    local way, before, usual = nil, nil, nil
    if FM.FarmPartTrend then way, before, usual = FM.FarmPartTrend(p) end
    if way then
        Note(string_format("      %s: %s (usual ", Name(p.key), way) .. Money(before) .. GREY .. " to " .. Money(usual) .. GREY
            .. " in 7 days)")
    end
end

-- A Farm row's rare drops (FRV-693): what they add an hour on average (a dungeon row: a kill), never in Gold/h, then each
-- with how often it falls and its price, the one that adds the most first; none of it for a row without any
local LUCK_LINES = 5
local function LuckSection(r, parts)
    parts = parts or r.luckParts
    if not parts or #parts == 0 then return end
    Sec("luck")
    Header("Luck (rare drops, not in Gold/h)")
    Line("On average", r.luck and (Money(r.luck) .. GREY .. " more per hour|r") or (Money(r.luckKill) .. GREY .. " more per kill|r"))
    for i, p in ipairs(parts) do
        if i > LUCK_LINES then break end
        -- (your average: the rate over your kills of every mob of its level, not of this one, FRV-741)
        TT:AddLine(string_format("  %s%s%s|r  %sabout 1 in %s kills%s, |r%s", IconText(p.key), WHITE, Name(p.key), GREY,
            Count(1 / p.rate), p.average and " (your average)" or "", Money(p.value)), 1, 1, 1, true)
        DepthNote(p)
    end
    if #parts > LUCK_LINES then Note(string_format("  %d more rare drops", #parts - LUCK_LINES)) end
end

-- A herb seed valued at its best use in a node row (FRV-528), after its name
local SEED_USE = { plant = " (planted)", combine = " (combined)" }

-- What of a row's values the market limits (FRV-297): items without a buyers figure count at the full AH price, others only
-- for what the AH buys
local function MarketNote(r)
    local what = {}
    if (r.noBuyers or 0) > 0 then what[#what + 1] = string_format("%d at the full AH price, their buyers are not known", r.noBuyers) end
    if (r.cutParts or 0) > 0 then what[#what + 1] = string_format("%d cut by the market's depth", r.cutParts) end
    if what[1] then Line("Of its items", GREY .. table.concat(what, ", ") .. "|r") end
end

-- A herb node's row (FRV-525): what the market limits, one line per item with its units per node (a rare one at its rate over
-- every zone), which add up to the Per kill column, Bountiful Harvest's grey line; then the zone's pace, the value
-- without the market's depth, and how many gathers since when. What its columns show (Conf.: yours, Per kill, Gold/h)
-- is not repeated, how it is worked out is the Gold/h column's tooltip and the help's Farm (FRV-551).
-- An ore vein's row (FRV-538) has the same parts per vein, with its hits per vein and each item's share of the value
local function NodeTooltip(r)
    local one = r.vein and "vein" or "node"
    TT:AddLine(r.mobName or "?", 1, 0.82, 0)
    Note(string_format("%s, %s%s%s", r.vein and "Ore vein" or "Herb node", r.zone or "?",
        r.x and string_format(" (%.1f, %.1f)", r.x, r.y) or "",
        r.minSkill and string_format(r.vein and ", asks for Mining %d" or ", gathered from Herbalism %d", r.minSkill) or ""), LABEL)
    MarketNote(r)
    Sec("kill")
    Header("Per " .. one .. " (values after the 5% cut)")
    if r.vein and (r.kills or 0) > 0 then
        Line("Hits per vein", string_format("%.1f", (r.hits or 0) / r.kills))
    end
    local rest, restN = 0, 0
    for i, p in ipairs(r.parts or {}) do
        if i > 10 then
            rest, restN = rest + p.per, restN + 1
        else
            -- a Scarce material (FRV-413) is marked after its name, a herb seed valued planted or combined (FRV-528)
            -- too, a rare item's rate over every zone after its units
            TT:AddLine(string_format("  %s%s%s%s%s|r  %s%s a %s%s x |r%s%s = |r%s%s", IconText(p.key), WHITE, Name(p.key),
                FM.IsScarce and FM.IsScarce(p.key) and " (Scarce)" or "", p.use and SEED_USE[p.use] or "", GREY, T.PerNode(p.rate),
                one, p.pooled and " (all zones)" or "", Money(p.value), GREY, Money(p.per),
                r.vein and (r.perKill or 0) > 0 and string_format("%s  %.0f%%|r", GREY, p.per / r.perKill * 100) or ""), 1, 1, 1, true)
            DepthNote(p)
            TrendNote(p)
        end
    end
    if restN > 0 then TT:AddLine(string_format("  %s%d more items = |r%s", GREY, restN, Money(rest)), 1, 1, 1, true) end
    -- the Legacy perk Bountiful Harvest (FRV-413): your own gathers hold what it found
    local harvest = FM.BountifulHarvestText and FM.BountifulHarvestText(r.vein and "veins" or "gathers")
    if harvest then Note(harvest) end
    Sec("hour")
    if r.noRate then
        TT:AddLine(" ")
        Note(string_format("No rate per hour yet: your %s in this zone were each more than 5 minutes apart.",
            r.vein and "veins" or "gathers"))
    else
        Header("Per hour")
        Line(r.vein and "Veins per hour" or "Nodes per hour", string_format("%.0f", r.kph or 0) .. GREY .. string_format(
            r.vein and "  your pace in this zone, every ore: %d veins in %d minutes|r"
                or "  your pace in this zone, every herb: %d gathers in %d minutes|r",
            r.paced or 0, math_floor((r.active or 0) / 60 + 0.5)))
        if r.paperGph and r.paperGph - (r.gph or 0) >= 0.5 then
            Line("On paper", Money(r.paperGph) .. GREY .. " per hour, every unit at the AH price|r")
        end
    end
    Sec(nil) -- the footnote: under every tooltip of the tab
    TT:AddLine(" ")
    Note(string_format("From %d of your %s since %s.", r.kills or 0, r.vein and "veins" or "gathers",
        r.first and FM.FormatDate(r.first) or "?"))
end

-- Whose average a Farm row's other loot and coins are (FRV-664, trade/Farm.lua FM.FarmLootKind)
local FARM_KIND = { coins = "mobs with coins", beast = "beasts without coins", none = "other mobs without coins" }
local function FarmAverageOf(r)
    return string_format("your average of %s at this level%s, %s", FARM_KIND[r.lootKind] or "all mobs",
        r.dungeon and " in dungeons" or "", r.lootKills == 1 and "1 corpse" or string_format("%d corpses", r.lootKills or 0))
end

-- A number of things in words: "1 corpse", "79 corpses"
local function Counted(n, what)
    return string_format("%s %s%s", Count(n or 0), what, n == 1 and "" or "s")
end

-- Where a mob's coins and drops come from when other players' counts give them (FRV-699, trade/FarmPlayers.lua)
local function PlayersText(of)
    return Counted(of.dropCorpses, "corpse") .. " of other players"
        .. ((of.questItems or 0) > 0 and ", quest items at Questie's rates" or "")
end

-- Whose skins a mob's skin is from when other players' counts give it: the mob's own, or those of every mob known for its
-- leather counted together (FRV-798)
local function PlayersSkins(of)
    local text = Counted(of.skinN, "skin") .. " of other players"
    if not of.skinLeather then return text end
    return string_format("%s on %s known for %s", text, of.skinMobs == 1 and "the 1 mob"
        or string_format("the %d mobs", of.skinMobs or 0), Name(of.skinLeather))
end

-- The credit their licence asks for, once under a row that shows any of them
local function PlayersCredit(rows)
    for _, of in ipairs(rows) do
        if of.dropSource == "players" or of.skinSource == "players" then
            Sec(nil) -- the footnote: under every tooltip of the tab
            TT:AddLine(" ")
            Note(FM.FARM_PLAYERS_CREDIT)
            return
        end
    end
end

-- A row's Confidence line (FRV-299, FRV-702): "Players" or "Estimate" and the reasons, nothing for "Yours"
local function ConfidenceLine(r, why)
    if r.conf == "yours" then return end
    Line("Confidence", GREY .. (r.conf == "players" and "Players  " or "Estimate  ") .. table.concat(why, "; ") .. "|r")
end

-- The kills per hour of an area's or a mob's row and why that many, with the value without the market's depth. An area
-- you killed in for 30 minutes shows both its paces, the measured one the row counts and the modelled one; one you began
-- to farm what it has so far (FRV-702)
local function PaceLine(r)
    Header("Per hour")
    -- whose pace (FRV-698): yours on mobs of the row's 5 levels or the nearest that hold 30 minutes of your kills, yours
    -- over every level while none do, or the default
    local pace
    if r.paceFrom then
        pace = string_format("your pace for %slevel %d to %d%s", r.elite and "elites of " or "", r.paceFrom, r.paceTo,
            r.paceSame and "" or ", the nearest with 30 minutes of your kills")
    elseif r.paceOwn then
        pace = (r.elite and "your pace on elites of all levels" or "your pace over all levels")
            .. "; by level after 30 minutes of kills"
    else
        pace = r.elite and "an elite's default, until 30 minutes of your elite kills" or "default, until 30 minutes of your kills"
    end
    -- an area's own limits (FRV-700, trade/FarmAreas.lua): its spawn points, else the walk and the elites
    if r.spawnCapped then
        pace = pace .. ", limited by its spawn points"
    elseif r.yards and r.yards > FM.FARM_AREA.REACH then
        pace = pace .. string_format(", slowed by %d yards to the next mob on average", math_floor(r.yards + 0.5))
    end
    -- an elite's route (FRV-703, trade/FarmRoutes.lua): how soon its points have it back
    if r.routeCapped then
        local minutes = r.respawn / 60
        pace = pace .. string_format(" (%.0f), limited by its spawn points, each back after %s (%s)", r.routeKph,
            minutes % 1 == 0 and Counted(minutes, "minute") or string_format("%.1f minutes", minutes),
            r.respawnGaps and string_format("%d of your waits at one of them", r.respawnGaps) or "assumed")
    end
    if r.danger and r.danger.clear < 1 then
        pace = pace .. string_format("; only for the %d%% of its mobs clear of the elites", math_floor(r.danger.clear * 100 + 0.5))
    end
    local m = r.measured
    if r.paceHere then
        Line("Measured", string_format("%.0f kills an hour over %s here", m.kph, Counted(math_floor(m.t / 60), "minute")))
        Line("Modelled", string_format("%.0f", r.modelKph or 0) .. GREY .. "  " .. pace .. "|r")
    else
        Line("Kills per hour", string_format("%.0f", r.kph or 0) .. GREY .. "  " .. pace .. "|r")
        if m and m.t >= 60 then
            Line("Measured so far", string_format("%.0f an hour over %s", m.kph, Counted(math_floor(m.t / 60), "minute"))
                .. GREY .. " (not counted yet)|r")
        end
    end
    -- the market's depth cut a part: the row's value without it
    if r.paperGph and r.paperGph - (r.gph or 0) >= 0.5 then
        Line("On paper", Money(r.paperGph) .. GREY .. " per hour, every unit at the AH price|r")
    end
end

-- Where a mob's drops and its skin come from, as an area's tooltip says it behind their value
local SKIN_FROM = { ["its kind"] = "your skins of its kind", ["its level"] = "your skins of its level" }
local function MobText(of)
    local corpse = (of.perKill or 0) - (of.skin or 0)
    local drops = of.dropSource == "your kills" and "your kills" or of.dropSource == "players" and PlayersText(of)
        or of.dropSource == "Questie" and (of.lootKills and "Questie's rates, your average loot" or "Questie's rates")
        or "your average loot"
    local text = Money(of.perKill) .. GREY .. "  corpse |r" .. Money(corpse) .. GREY .. " (" .. drops .. ")"
    if (of.skin or 0) > 0 then
        text = text .. ", skin |r" .. Money(of.skin) .. GREY .. " (" .. (of.skinSource == "players"
            and PlayersSkins(of) or SKIN_FROM[of.skinSource] or "your skins") .. ")"
    end
    return text .. "|r"
end

-- An area's row (FRV-701, trade/FarmAreas.lua): where it is and how many spots like it the zone has, the hostile elites
-- that make it dangerous, what is an estimate; every mob standing there with its share of the points and what a kill
-- gives, the ones not worth killing as skipped; what a kill brings on average, item by item; why that pace; its rare
-- drops. By zone's row: the zone with what its other spots bring, then its best area the same way
local AREA_MOBS, AREA_ITEMS = 10, 8

-- The special leathers of an area's mobs that nobody has counted yet (FRV-761), a line per leather with the mobs known for
-- it, skipped ones too; not of an elite with a Route row, which says it itself
local function LeathersLeft(mobs)
    local lines, byKey = {}, {}
    for _, mob in ipairs(mobs) do
        local left = mob.row and not mob.row.route and mob.row.skinLeft
        if left then
            local line = byKey[left.key]
            if not line then
                line = { key = left.key, value = left.value, names = {} }
                byKey[left.key], lines[#lines + 1] = line, line
            end
            line.names[#line.names + 1] = mob.name or "?"
        end
    end
    for _, line in ipairs(lines) do
        local more = #line.names - 3
        Note(string_format("  %s (", Name(line.key)) .. Money(line.value) .. GREY .. string_format(" each) of %s%s is not counted until you have skinned 5 of a mob",
            table.concat(line.names, ", ", 1, math_min(3, #line.names)), more > 0 and string_format(" and %d more", more) or ""))
    end
end

local function AreaTooltip(r)
    TT:AddLine(r.zoneRow and (r.zone or "?") or r.mobName or "?", 1, 0.82, 0)
    Note(string_format("%sLevel %s%s, %s%s (%.1f, %.1f)", r.zoneRow and "Its best area: " or "", FarmLevel(r), r.elite and " elite" or "",
        r.zoneRow and "" or (r.zone or "?") .. ", ", r.place or "?", r.x or 0, r.y or 0), LABEL)
    if r.zoneRow then
        Line("Spots", string_format("%d in this zone, %d within %d%% of the best one", r.spots or 0, r.near or 0, FM.FARM_AREA.NEAR * 100))
        if (r.second or 0) > 0 then Line("The second best", Money(r.second) .. GREY .. " per hour|r") end
    elseif (r.spots or 1) > 1 then
        Line("Spots", string_format("%d in this zone with the same mobs, this is the best one", r.spots))
    end
    local danger = r.danger
    if danger then
        local names, more = {}, #(danger.names or {}) - 4
        for i, name in ipairs(danger.names or {}) do
            if i <= 4 then names[i] = name end
        end
        Note(string_format("Hostile elites in it or next to it: %s%s%s", table.concat(names, ", "), more > 0 and string_format(" and %d more", more) or "",
            danger.minL and (", level " .. (danger.minL == danger.maxL and danger.minL or danger.minL .. "-" .. danger.maxL)) or ""), ORANGE)
    end
    if r.conf ~= "yours" then
        local why, seen = {}, {}
        local function Why(text)
            if not seen[text] then
                seen[text] = true
                why[#why + 1] = text
            end
        end
        for _, mob in ipairs(r.mobs) do
            if mob.killed then
                local drops, skin = mob.row.dropSource, mob.row.skinSource
                if drops == "Questie" then Why("Questie's drop rates, until 20 kills of yours")
                elseif drops == "players" then Why("other players' drops, until 20 kills of yours")
                elseif drops ~= "your kills" then Why("your average loot, until 20 kills of a mob") end
                if skin == "players" then Why("other players' skins, until 5 of yours")
                elseif FM.FarmWorth("your kills", skin) ~= "yours" then Why("skins of mobs like them, until 5 of their own") end
            end
        end
        -- the pace: no 30 minutes of kills in the area itself (FRV-702)
        if not r.paceHere then
            Why(r.paceOwn and "your pace at their level, until 30 minutes of kills here" or "the default kills per hour")
        end
        ConfidenceLine(r, why)
    end
    Sec("kill")
    Header("Mobs (share of the spawns, value of a kill after the 5% cut)")
    local skipped = 0
    for i, mob in ipairs(r.mobs) do
        if i > AREA_MOBS and not mob.killed then
            skipped = skipped + 1
        else
            local head = string_format("  %s%.0f%%  |r", GREY, (mob.share or 0) * 100)
            if mob.killed then
                TT:AddLine(head .. WHITE .. (mob.name or "?") .. "|r  " .. MobText(mob.row), 1, 1, 1, true)
            elseif mob.row and mob.row.route then
                -- an elite with a row of its own (FRV-703): the area counts nothing of it
                TT:AddLine(head .. GREY .. (mob.name or "?") .. "  not counted here, it has a Route row of its own|r", 1, 1, 1, true)
            else
                TT:AddLine(head .. GREY .. (mob.name or "?") .. "  skipped" .. (mob.row and (", |r" .. Money(mob.row.perKill)) or ", no value known|r"),
                    1, 1, 1, true)
            end
        end
    end
    if skipped > 0 then Note(string_format("  %d more mobs, skipped", skipped)) end
    LeathersLeft(r.mobs)
    Header("A kill there on average")
    local coins, loot = FM.FarmAreaMean(r, "coins"), FM.FarmAreaMean(r, "loot")
    if coins >= 0.5 then Line("Coins", Money(coins)) end
    if loot >= 0.5 then Line("Other loot", Money(loot)) end
    local items = FM.FarmAreaParts(r, "parts")
    for _, e in ipairs(FM.FarmAreaParts(r, "skinParts")) do items[#items + 1] = e end
    table_sort(items, function(a, b)
        if a.per ~= b.per then return a.per > b.per end
        return a.key < b.key
    end)
    local rest, restN = 0, 0
    for i, e in ipairs(items) do
        if i > AREA_ITEMS then
            rest, restN = rest + e.per, restN + 1
        else
            TT:AddLine(string_format("  %s%s%s%s|r  %s%s x |r%s%s = |r%s", IconText(e.key), WHITE, Name(e.key),
                FM.IsScarce and FM.IsScarce(e.key) and " (Scarce)" or "", GREY,
                string_format(e.rate < 0.01 and "%.4f" or "%.2f", e.rate), Money(e.value), GREY, Money(e.per)), 1, 1, 1, true)
            DepthNote(e)
            TrendNote(e.part)
        end
    end
    if restN > 0 then TT:AddLine(string_format("  %s%d more items = |r%s", GREY, restN, Money(rest)), 1, 1, 1, true) end
    Sec("hour")
    PaceLine(r)
    LuckSection(r, FM.FarmAreaParts(r, "luckParts"))
    local rows = {}
    for _, mob in ipairs(r.mobs) do rows[#rows + 1] = mob.row end -- a skipped one shows its value too
    PlayersCredit(rows)
end

-- Your runs of a dungeon (FRV-704, scan/RunLog.lua): an ordinary one, the median, with its coins and best items, then
-- your runs, the newest first; the runs an hour and why that many; what good runs bring more on average
local RUN_LINES = 8
local function RunTooltip(r)
    local sums = r.run
    TT:AddLine(r.zone or "?", 1, 0.82, 0)
    Note(string_format("%d runs of this character alone, from the door back to the door", sums.n), LABEL)
    Sec("kill")
    Header("An ordinary run (the median, values after the 5% cut)")
    if sums.coins >= 0.5 then Line("Coins", Money(sums.coins)) end
    local rest, restN = 0, 0
    for i, p in ipairs(r.parts) do
        if i > AREA_ITEMS or p.per < 0.5 then
            rest, restN = rest + p.per, restN + 1
        else
            TT:AddLine(string_format("  %s%s%s|r  %s%s x |r%s%s = |r%s", IconText(p.key), WHITE, Name(p.key), GREY,
                p.rate % 1 == 0 and Count(p.rate) or string_format("%.1f", p.rate), Money(p.value), GREY, Money(p.per)), 1, 1, 1, true)
        end
    end
    if restN > 0 then
        TT:AddLine(string_format("  %s%s = |r%s", GREY, Counted(restN, "more item"), Money(rest)), 1, 1, 1, true)
    end
    Header("Your runs")
    for i, run in ipairs(sums.runs) do
        if i <= RUN_LINES then
            Line(FM.FormatDate(run.t), string_format("%s%s  |r", GREY, Counted(math_floor(run.s / 60 + 0.5), "minute")) .. Money(run.value))
        end
    end
    if sums.n > RUN_LINES then Note(string_format("  %s before", Counted(sums.n - RUN_LINES, "more run"))) end
    Sec("hour")
    Header("Per hour")
    Line("Runs per hour", string_format("%.1f%s  %s a run (the median) and one to reset, %d entries an hour at most|r", r.kph, GREY,
        Counted(math_floor(sums.seconds / 60 + 0.5), "minute"), FM.RUN_LOG.PER_HOUR))
    if r.luck >= 0.5 then
        Sec("luck")
        Header("Luck (good runs, not in Gold/h)")
        Line("On average", Money(r.luck) .. GREY .. " more per hour|r")
    end
end

-- A Farm row (1.86): an estimate says why (FRV-299), one line per part of a kill with its source, which add up to the Per
-- kill column (each drop as rate x value; a drop the market's depth cuts, FRV-297, says so under it and counts what
-- sells; one whose usual price moved by a quarter in 7 days, FRV-694, says so too), then why that pace (FRV-298) and the
-- value without the depth ("On paper"), last its rare drops (LuckSection, FRV-693); a dungeon row (FRV-303) has a grey
-- line in place of the rate; a herb node's and an ore vein's row (FRV-525, FRV-538) their own (NodeTooltip), your dungeon runs
-- too (FRV-704, RunTooltip); an elite's route (FRV-703) how many spawn points it has and what they allow; one with other
-- players' counts (FRV-699) ends with their credit. What its columns show (Conf.: yours or rates, Per kill, Gold/h) is not repeated, where the rates and prices come from is the
-- Gold/h column's tooltip and the help's Farm (FRV-551)
local function FarmTooltip(r)
    if r.node then return NodeTooltip(r) end -- a herb node's or ore vein's row (FRV-525, FRV-538)
    if r.area then return AreaTooltip(r) end -- a farming area's, the mobs' rows with Questie's map (FRV-701)
    if r.run then return RunTooltip(r) end -- your runs of a dungeon (FRV-704)
    TT:AddLine(r.mobName or "?", 1, 0.82, 0)
    Note(string_format("Level %s%s, %s%s", FarmLevel(r), r.elite and " elite" or "", r.zone or "?",
        r.route and "" or r.x and string_format(" (%.1f, %.1f)", r.x, r.y) or r.dungeon and " (dungeon)" or ""), LABEL)
    if r.route then
        Note(string_format("A route: %s in the zone, shared by everyone on the realm. At most %s an hour.",
            Counted(r.spawns, "spawn point"), Counted(math_floor(r.routeMax + 0.5), "kill")), WHITE)
    end
    -- an estimate: every part that is none of yours
    if r.conf ~= "yours" then
        local why = {}
        if r.dropSource == "players" then
            why[#why + 1] = "other players' drops, until 20 kills of yours"
        elseif r.dropSource ~= "your kills" then
            why[#why + 1] = r.dropSource == "Questie" and "Questie's drop rates, until 20 kills of yours" or "no drop rates"
            if not r.lootKills then why[#why + 1] = "no average of your loot from mobs like it at this level" end
        end
        if r.routeCapped then
            if not r.respawnGaps then
                why[#why + 1] = string_format("a respawn of %d minutes, until you killed it %d times at one of its points",
                    FM.FARM_ROUTE.RESPAWN / 60, FM.FARM_ROUTE.GAPS + 1)
            end
        elseif not r.noRate and not r.paceOwn then
            why[#why + 1] = "the default kills per hour"
        end
        if r.skinSource == "players" then why[#why + 1] = "other players' skins, until 5 of yours" end
        if r.skinSource == "its level" then why[#why + 1] = "skins of its level, until 5 of its own" end
        ConfidenceLine(r, why)
    end
    MarketNote(r)
    Sec("kill")
    Header("Per kill (values after the 5% cut)")
    if (r.coins or 0) > 0 or r.coinsSource then
        Line("Coins", Money(r.coins) .. GREY .. "  " .. (r.coinsSource == "your kills" and string_format("your %d kills", r.kills or 0)
            or r.coinsSource == "players" and "as the drops from " .. PlayersText(r) or FarmAverageOf(r)) .. "|r")
    end
    if r.lootKills then
        Line("Other loot", Money(r.loot) .. GREY .. "  " .. FarmAverageOf(r)
            .. ", every item that dropped 3 times or more but the drops Questie rates|r")
        if (r.lootCut or 0) > 0 then
            -- the market's depth cut some of its items (FRV-297): what the AH would pay for all of them
            Note(string_format("      %d of its items bring more than the AH buys, the rest at the vendor's price; on paper ",
                r.lootCut) .. Money(r.lootPaper) .. GREY)
        end
    end
    local rest, restN = 0, 0
    for i, p in ipairs(r.parts or {}) do
        if i > 10 then
            rest, restN = rest + p.per, restN + 1
        else
            TT:AddLine(string_format("  %s%s%s|r  %s%.1f%% x |r%s%s = |r%s", IconText(p.key), WHITE, Name(p.key), GREY, p.rate * 100,
                Money(p.value), GREY, Money(p.per)), 1, 1, 1, true)
            DepthNote(p)
            TrendNote(p)
        end
    end
    if restN > 0 then TT:AddLine(string_format("  %s%d more drops = |r%s", GREY, restN, Money(rest)), 1, 1, 1, true) end
    if (r.skin or 0) > 0 then
        -- a beast known for its leather counts from 50 skins of all the mobs known for it what those gave (FRV-664); one
        -- without 5 skins of its own what your skins of the mobs within 2 levels of it gave (FRV-695)
        local source = r.skinSource or ""
        if source == "its kind" then
            source = string_format("your %d skins of %s known for %s", r.skinN or 0,
                r.skinMobs == 1 and "the 1 mob" or string_format("the %d mobs", r.skinMobs or 0), Name(r.skinLeather))
        elseif source == "its level" then
            source = string_format("skins of its level, your %d of %s within 2 levels", r.skinN or 0,
                r.skinMobs == 1 and "the 1 mob" or string_format("the %d mobs", r.skinMobs or 0))
        elseif source == "players" then
            source = PlayersSkins(r) -- FRV-699, FRV-798
        end
        local skinParts = r.skinParts or {}
        -- a Scarce material (FRV-413) is marked after its name
        local function Scarce(key) return FM.IsScarce and FM.IsScarce(key) and " (Scarce)" or "" end
        if #skinParts <= 1 then
            -- one item: the Skin line names it
            Line("Skin", Money(r.skin) .. GREY .. "  " .. (r.skinKey and (Name(r.skinKey) .. Scarce(r.skinKey) .. ", ") or "")
                .. source .. "|r")
            for _, p in ipairs(skinParts) do
                DepthNote(p)
                TrendNote(p)
            end
        else
            -- several (FRV-413): one line each, units a skin x value = per kill, as the drops above
            Line("Skin", Money(r.skin) .. GREY .. "  " .. source .. "|r")
            local skinRest, skinRestN = 0, 0
            for i, p in ipairs(skinParts) do
                if i > 10 then
                    skinRest, skinRestN = skinRest + p.per, skinRestN + 1
                else
                    TT:AddLine(string_format("  %s%s%s%s|r  %s%.2f a skin x |r%s%s = |r%s", IconText(p.key), WHITE,
                        Name(p.key), Scarce(p.key), GREY, p.rate, Money(p.value), GREY, Money(p.per)), 1, 1, 1, true)
                    DepthNote(p)
                    TrendNote(p)
                end
            end
            if skinRestN > 0 then
                TT:AddLine(string_format("  %s%d more items = |r%s", GREY, skinRestN, Money(skinRest)), 1, 1, 1, true)
            end
        end
    end
    -- the leather it is known for, which nobody has counted yet (FRV-761)
    if r.skinLeft then
        Note(string_format("  Its %s (", Name(r.skinLeft.key)) .. Money(r.skinLeft.value) .. GREY
            .. " each) is not counted until you have skinned 5 of them")
    end
    if (r.skin or 0) > 0 then
        -- the Legacy perk Bountiful Harvest (FRV-413): your own skins hold what it found, other players' skins (FRV-699)
        -- say nothing about yours
        local harvest = r.skinSource ~= "players" and FM.BountifulHarvestText and FM.BountifulHarvestText("skins")
        if harvest then Note(harvest) end
    end
    Sec("hour")
    if r.noRate then
        -- a dungeon row (FRV-303): no kills per hour, so no gold per hour
        TT:AddLine(" ")
        Note("A dungeon row has no rate per hour: what you can kill alone and how a group shares the loot is yours to judge.")
    else
        PaceLine(r)
    end
    LuckSection(r)
    PlayersCredit({ r })
end

-- Why a row is (not) in the Picks tab
local function PickStatus(row)
    local trade = FM.trade
    if not (trade and trade.pickRank) then return end
    local rank = trade.pickRank[row.key]
    local reason = trade.pickWhy and trade.pickWhy[row.key]
    if not rank and not reason then return end
    Sec("picks")
    Header("Picks")
    if row.craft and LevelFor(row.key) then
        -- the green arrow on Learn, on the recipe's own row only (a Flip row of the same item keeps its rank): the
        -- reason without its own "one of the best ..." ending
        local need = reason and reason:gsub(", one of the best recipes to level for$", "")
        Note(LEVEL_ICON .. " One of the best recipes to level for: the picks would take it once you can learn it"
            .. (need and (" (" .. need .. ")") or "") .. ".", GREEN)
    elseif rank then
        Note(string_format("In the picks (#%d, %s)", rank, trade.pickExtra and trade.pickExtra[row.key] and "also good, but out of scope"
            or "in the plan"), GREEN)
    else
        Note("Not in the picks: " .. reason, ORANGE)
    end
end

-- The tab a row's numbers come from and that row: a favorite stands for its best use (tab: the row's tab, the
-- marketplace's when nil)
local function RowSource(row, tab)
    tab = tab or CurrentTab()
    if tab.favs or tab.watch then -- a watch's row too (FRV-146): Favorites' rows
        if row.src and row.use then return TAB_BY_ID[row.use], row.src end
        return nil, row
    end
    -- a Database row (FRV-77): the item's best use among Craft, Flip and Learn as Favorites finds it, so Snipe
    -- and Ctrl+click (its recipe) work as there; an item in none of them has neither
    if tab.database then
        local best = type(row.key) == "string" and KeptRows(FM.trade, { [row.key] = true })[1]
        if best and best.src and best.use then return TAB_BY_ID[best.use], best.src end
        return nil, row
    end
    -- a Level up stretch (FRV-539): its recipe's row of Craft or Learn, so a click searches its materials, Shift+click
    -- snipes its main material and Ctrl+click opens its recipe as there; a stretch without a recipe has none
    if tab.levelUp then
        if not row.src then return nil, row end
        return TAB_BY_ID[row.src.learned == false and "learn" or "latest"], row.src
    end
    return tab, row
end

-- What a pick of the plan shown still has to buy of one item (FM.PickBuysLeft; a material listed twice summed up, at its
-- dearer price), what its plan buys of it in all (buysOff: what a set flip had bought already, trade/picks/Progress.lua ShowSet;
-- without what your other picks make for it, FRV-722; with what it buys again, FRV-739), the price, the units it buys
-- again because they are gone from your bags, and whether it is its crafting station (FRV-740)
local function BuysOf(pick, key)
    local need, planned, top, lost, station = 0, 0, nil, 0, false
    for _, b in ipairs(FM.PickBuysLeft and FM.PickBuysLeft(pick) or pick.buys or {}) do
        if b.key == key then
            need, lost = need + (b.ah or 0), lost + (b.lost or 0)
            if b.station then planned, station = planned + 1, true end
            if type(b.top) == "number" and (not top or b.top > top) then top = b.top end
        end
    end
    for _, b in ipairs(pick.buys or {}) do
        if b.key == key then planned = planned + (b.ah or 0) end
    end
    if key == pick.key then planned = planned + (tonumber(pick.buysOff) or 0) end
    if FM.LinkedUnits then planned = planned - FM.LinkedUnits(pick, key) end
    return need, math_max(need, planned + lost), top, lost, station
end

-- The items a pick buys at the AH, each once: those of its plan, then those it buys only because units of yours it was to
-- use are gone (FRV-739, FM.PickBuysLeft)
local function BuyKeys(pick)
    local keys, seen = {}, {}
    for _, list in ipairs({ pick.buys or {}, FM.PickBuysLeft and FM.PickBuysLeft(pick) or {} }) do
        for _, b in ipairs(list) do
            if not seen[b.key] then seen[b.key], keys[#keys + 1] = true, b.key end
        end
    end
    return keys
end

-- The units a Shift+click on a pick gives the sniper of one item (FRV-608; it replaced FRV-185's TracedBought and "the
-- same plan adds nothing"): afterwards the sniper still buys, for the picks of the plan shown it buys the item for, what
-- those picks still have to buy by the plan. Returns a table: units it shall still buy for this pick, add = how many of
-- them the click adds (0: nothing short), need = what the pick still has to buy, planned = what its plan buys of it in
-- all, top = the price, traced = true when the sniper has the item for this pick and this plan already, over = true when
-- it buys more for those picks together than they need now (SnipeRow lets it follow the plan first).
-- The sums over the item's picks are compared, not the pick alone: the plan hands every purchase since it was made out
-- in its order (FM.PickBuysLeft), the sniper's trace in proportion (FM.SnipeTrace). Picks A and B of 2 each, 2 bought:
-- the plan says A 0 and B 2, the trace A 1 and B 1, nothing is short. So the click adds at most
--   * short: what those picks, this one with them, still have to buy less what the sniper still buys for them. Never
--     more than the plan needs, whatever order the picks are clicked in and whatever was bought in between
--   * this pick's part of it, so a click never buys for a pick you have not clicked: what this pick still has to buy by
--     the plan beyond what the sniper buys for it, and what the plan gave this pick of the purchases the sniper made for
--     the others (lent: what it bought for them under this plan beyond what the plan gave them; those picks need it
--     again). Picks 1 and 2 of 11 each, pick 2 sent first and 8 bought: the plan gives pick 1 the 8 (3 left), pick 2 its
--     11; pick 1 adds 3 + 8 = 11, 14 left to buy for the two. A purchase by hand is none of the sniper's, so it is not
--     bought again
-- A pick the item is not traced for is sent with what it still has to buy at least. An entry of an older plan (no follow
-- came yet) is replaced: it counts as none. Only this character's entries count (FRV-169)
-- move (FRV-927): the units of this pick's that the sniper buys for a pick with a lower price, at that price (what it paid
-- for this one, the plan gave the other): the click adds none, but has them bought at this pick's price (SnipeRow)
-- A crafting station (FRV-740): one serves every pick that needs it, so while the sniper still buys one that was not sent
-- for this pick, the click adds none (shared = true, paused = true for a paused entry)
local function ClickUnits(pick, key, at)
    local need, planned, top, lost, station = BuysOf(pick, key)
    local click = { units = need, add = need, need = need, planned = planned, top = top, lost = lost, traced = false, over = false }
    local trace = at and FM.SnipeTrace and FM.IsSniped and FM.IsSniped(key) and FM.SnipeTrace(key) or nil
    local sniped, paused = false, false
    if station and need >= 1 then sniped, paused = FM.StationSniped(key) end
    if sniped then
        local mine = 0
        for _, e in ipairs(trace or {}) do
            if e.mine and e.pick == pick.key then mine = mine + (tonumber(e.left) or 0) end
        end
        if mine < 1 then
            click.units, click.add, click.shared, click.paused = 0, 0, true, paused
            return click
        end
    end
    if not trace then return click end
    local byKey = {}
    for _, p in ipairs(FM.trade and FM.trade.picks or {}) do
        if type(p) == "table" and p.key and not byKey[p.key] then byKey[p.key] = p end
    end
    local left, bought, price = 0, 0, nil
    local others, lent, spare = 0, 0, {} -- others: what the other picks are short of
    for _, e in ipairs(trace) do
        if e.mine and e.pick == pick.key then
            if e.at == at then
                left = tonumber(e.left) or need
                bought = math_max(0, (tonumber(e.sent) or left) - left)
                click.traced, price = true, e.price
            end
        elseif e.mine and byKey[e.pick] then
            local ofNeed, ofPlanned = BuysOf(byKey[e.pick], key)
            local ofLeft = tonumber(e.left) or 0
            local ofBought = e.at == at and math_max(0, (tonumber(e.sent) or ofLeft) - ofLeft) or 0
            others, lent = others + ofNeed - ofLeft, lent + math_max(0, ofBought - (ofPlanned - ofNeed))
            if ofLeft > ofNeed then spare[#spare + 1] = { e.price, ofLeft - ofNeed } end
        end
    end
    local lacks = need - left + math_min(lent, math_max(0, planned - need - bought))
    click.over = others + (click.traced and need - left or 0) < 0
    if click.traced then
        click.add = math_max(0, math_min(need - left + others, lacks))
        click.units = left + click.add
        local cheaper = 0
        for _, s in ipairs(spare) do
            if s[1] < price then cheaper = cheaper + s[2] end
        end
        click.move = math_max(0, math_min(cheaper, need - click.units))
    else
        -- what the others have too much of goes when they follow the plan, it does not buy for this pick
        click.add = math_max(need, math_min(need + math_max(0, others), lacks))
        click.units = click.add
    end
    return click
end

-- What Shift-click and the menu's Snipe entry send to the sniper (FRV-44): a pick every AH purchase of its plan,
-- each at its "up to" price with what the sniper shall still buy of it for the pick (ClickUnits: what is still to buy,
-- FRV-185, FM.PickBuysLeft: its plan's units less what was bought for the pick since the plan, by hand or by the sniper,
-- shared with the other picks in plan order as the buy step counts it; a purchase bought in full is left out; vendor
-- purchases stay out), a craft's or recipe's main material at its max buy price, a flip its units at its buy-up-to
-- price. Returns { { key, price, units }, ... } (the biggest spend first; a pick's also add = the units the click adds
-- and traced, over as ClickUnits has them, FRV-608), the row it is for, for a pick its
-- trace { pick, at, bought, lost } (FRV-143: the sniper remembers the pick and its plan; bought = { { key, units }, ... } the
-- purchases left out because they were bought in full since the plan, which the chat line names, FRV-608; lost = { [key] =
-- the units it buys again because they are gone from your bags }, FRV-739; shared = { { key, paused }, ... }, the
-- crafting stations left out because the sniper has one, FRV-740; nil for none),
-- and "left" when a pick sends less than its plan's units; nil where there is nothing to snipe, with
-- the row and "bought" for a pick whose AH purchases were all bought since the plan ("linked": your other picks make
-- them all, FRV-722; "shared": all that is left is a crafting station the sniper has already, FRV-740, the fifth value
-- true when it is paused there), with the row and "auction" when
-- all it would snipe is sold per auction (FRV-192: the sniper takes stackable items only, so such an item is never
-- offered; a pick with both kinds sends its stackable ones). mode: "add" (the default) or
-- "restart" (Shift+right-click: the item's count starts again with this pick alone, so only its own units count). The prices are the ones sent: the table's with the price
-- threshold of the tab the click came from (FRV-558, FM.SnipeThrTargets: applied here once, so the click's hint, its
-- chat line and the Amount dialog all carry the raised price); shown: the tab the row is listed on (the
-- marketplace's when nil)
local function SnipeTargets(row, mode, shown)
    row = row.stepsOf or row -- a pick's second line (its steps) belongs to the pick above
    local clicked = shown or CurrentTab() -- its section of the price thresholds, also where a row stands for its best use
    local tab
    tab, row = RowSource(row, clicked)
    -- an Upgrades row is one gear listing: never the commodity sniper (FRV-203; its own buy window, FRV-204); a Sell
    -- row is what you hold (FRV-50), an Auctions row what you list (FRV-136)
    if not tab or tab.upgrades or tab.sell or tab.buy or tab.auctions then return nil end
    local list, done, lost, status, perAuction, shared = {}, {}, {}, nil, false, {}
    -- an item sold per auction (stack size 1); one the client has not loaded yet ("unknown", its data asked for) stays
    -- in, the sniper still refuses it safely
    local function auctioned(key)
        return type(key) == "string" and FM.SnipeKind ~= nil and FM.SnipeKind(key) == "item"
    end
    local function add(key, price, units)
        if type(key) ~= "string" or type(price) ~= "number" or price < 1 then return end
        if auctioned(key) then
            perAuction = true
            return
        end
        list[#list + 1] = { key = key, price = math_floor(price), units = type(units) == "number" and units >= 1 and units or nil }
    end
    if tab.picks then
        if row.buys then
            local at = FM.trade and FM.trade.pickAt
            local keys = BuyKeys(row)
            for _, key in ipairs(keys) do -- (a material listed twice: once, summed up)
                local click
                if mode == "restart" then
                    local need, planned, top, of = BuysOf(row, key)
                    click = { units = need, add = need, need = need, planned = planned, top = top, lost = of }
                else
                    click = ClickUnits(row, key, at)
                end
                if auctioned(key) then
                    -- never sent (FRV-192): it counts neither as still to buy nor as bought
                    if click.units >= 1 then perAuction = true end
                elseif click.shared then
                    shared[#shared + 1], status = { key = key, paused = click.paused }, "left"
                else
                    if click.units < click.planned then status = "left" end
                    if click.lost > 0 then lost[key] = click.lost end
                    -- never a purchase with nothing left to buy or add: it was bought since the plan. One still to
                    -- buy that the sniper has for this pick may have 0 units: nothing short, nothing to add
                    if click.add >= 1 or click.need >= 1 then
                        if type(click.top) == "number" and click.top >= 1 then
                            list[#list + 1] = { key = key, price = math_floor(click.top), units = click.units,
                                add = click.add, traced = click.traced, over = click.over, move = click.move }
                        end
                    elseif click.planned >= 1 then
                        done[#done + 1] = { key = key, units = click.planned }
                    end
                end
            end
            if perAuction and not list[1] then return nil, row, nil, "auction" end
            if shared[1] and not list[1] then return nil, row, nil, "shared", shared[1].paused end
            if keys[1] and not list[1] then
                return nil, row, nil, not done[1] and FM.LinkedUnits and FM.LinkedUnits(row, keys[1], true) > 0 and "linked" or "bought"
            end
        else
            add(row.mainKey, row.mainTop)
        end
    elseif tab.crafts or tab.learn then
        add(row.mainKey, row.maxMat)
    elseif tab.id == "flips" and row.kind ~= "vendor" then
        -- an AH flip; a Vendor flip (FRV-327) is bought from its vendor, never sniped on the AH
        add(row.key, row.top, row.units)
    end
    if not list[1] then
        if perAuction then return nil, row, nil, "auction" end
        return nil
    end
    if FM.SnipeThrTargets then FM.SnipeThrTargets(list, clicked and clicked.id, tab.picks and row or nil) end
    local trace = tab.picks and FM.trade and FM.trade.pickAt and { pick = row.key, at = FM.trade.pickAt, bought = done[1] and done,
        lost = next(lost) and lost, shared = shared[1] and shared } or nil
    return list, row, trace, status
end

-- Whether the sniper has every purchase of a pick already with all the pick still has to buy (FRV-143; FRV-608: the
-- units decide, not the plan's time alone; targets = SnipeTargets'): a Shift+click adds nothing; the second value: some
-- of them are sniped for it at another price than this plan's, which the click sets (review round 4; FRV-927: the pick's
-- own price there, and the units ClickUnits' move names)
local function SnipedForPlan(targets, trace)
    if not (trace and FM.SnipeTrace) then return false end
    local repriced = false
    for _, t in ipairs(targets) do
        if not t.traced or (t.add or 0) > 0 then return false end
        for _, e in ipairs(FM.SnipeTrace(t.key) or {}) do
            if e.mine and e.pick == trace.pick and e.price ~= t.price then repriced = true end
        end
        if (t.move or 0) > 0 then repriced = true end
    end
    return true, repriced
end

-- A pick's tooltip, the sniper part (FRV-143): what of its AH purchases the sniper buys for it, still to buy, and what
-- is short of the plan (FRV-608: a Shift+click adds it); the same pick sent by another character is its own line with
-- that character's name (FRV-169)
local function PickSnipeLines(pick)
    if not (FM.SnipeTrace and pick.buys) then return end
    local at = FM.trade and FM.trade.pickAt
    local lines = {}
    for _, key in ipairs(BuyKeys(pick)) do
        for _, e in ipairs(FM.IsSniped(key) and FM.SnipeTrace(key) or {}) do
            if e.pick == pick.key then
                local short = 0
                if e.mine and e.at == at then short = ClickUnits(pick, key, at).add end
                lines[#lines + 1] = { key, e.left, e.mine and e.at ~= at, not e.mine and e.char or nil, short }
            end
        end
    end
    if not lines[1] then return end
    Sec("sniped")
    Header("Sniped for this pick")
    for _, l in ipairs(lines) do
        local left = l[2] > 0 and (FM.FormatCount(l[2]) .. " still to buy") or l[5] > 0 and "" or "all bought"
        if l[5] > 0 then left = left .. (left ~= "" and GREY .. "  " or GREY) .. FM.FormatCount(l[5]) .. " not added yet|r" end
        Line(Name(l[1]), left .. (l[3] and (GREY .. "  for an older plan|r") or "")
            .. (l[4] and (GREY .. "  sent by " .. l[4] .. "|r") or ""))
    end
end

-- "31 Heavy Leather, 12 Thick Leather and 5 Salt": what a Shift+click adds for a pick the sniper has in part (FRV-608)
local function AddsText(targets)
    local parts = {}
    for _, t in ipairs(targets) do
        if (t.add or 0) > 0 then parts[#parts + 1] = FM.FormatCount(t.add) .. " " .. Name(t.key) end
    end
    if #parts < 2 then return parts[1] or "" end
    return table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]
end

-- "its 3 AH purchases", "144 Heavy Leather up to 2s 75c"; long (the row tooltip's hint, FRV-185): with the units of
-- each, "its 3 AH purchases: 31 Heavy Leather, 12 Thick Leather and 5 Salt"
local function SnipeLabel(targets, long)
    if #targets > 1 then
        local label = string_format("its %d AH purchases", #targets)
        if not long then return label end
        local parts = {}
        for i, t in ipairs(targets) do parts[i] = (t.units and (FM.FormatCount(t.units) .. " ") or "") .. Name(t.key) end
        return label .. ": " .. table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]
    end
    local t = targets[1]
    return (t.units and (FM.FormatCount(t.units) .. " ") or "") .. Name(t.key) .. " up to " .. FM.FormatMoney(t.price)
end

-- A pick whose AH purchases were all bought since the plan (FRV-185): the click adds nothing and says so
local function NothingLeft(row)
    FM.Print("Nothing left to buy at the AH for " .. Name(row.key) .. ": its plan's AH purchases were bought since the plan, nothing added.")
end
FM.TableSnipeTargets, FM.TableSnipeLabel = SnipeTargets, SnipeLabel -- for the tests

-- mode (FRV-128): "add" (Shift+click, the menu's Snipe) adds the units to what each item already snipes and keeps
-- what was bought; "restart" (Shift+right-click) sets the limits to the units and starts the counts at 0. trace: a
-- pick and its plan (FRV-143): the sniper remembers it, and a pick sent again adds only what it is short of (FRV-608).
-- Where the sniper buys more for a pick of the plan than it needs now (over: a purchase that failed after a click, the
-- purchases handed out in another order), it follows the plan shown first (FM.SnipeFollowShown), so the units after the
-- click are the plan's; also where another pick has this one's at a lower price (move, FRV-927). tab: the row's (the
-- marketplace's when nil)
local function SnipeRow(targets, row, mode, trace, tab)
    for _, t in ipairs(trace and mode ~= "restart" and FM.SnipeFollowShown and targets or {}) do
        if t.over or (t.move or 0) > 0 then
            FM.SnipeFollowShown(t.key, row.key) -- every item of the list at once
            local now, _, nowTrace = SnipeTargets(row, mode, tab)
            if now then targets, trace = now, nowTrace end
            break
        end
    end
    if #targets > 1 or trace then
        FM.SnipeFromPlan(Name(row.key), targets, row.mainKey, mode, trace)
    else
        FM.SnipeFromTable(targets[1].key, targets[1].price, targets[1].units, mode)
    end
end

-- The switches of Settings > Tooltips a row's tooltip reads (FRV-546, ui/RowTips.lua FM.RowTipView): its tab's; a row
-- of the Watchlist, Favorites and Ignored lists its best use's tab's (an item in no tab: Items', for its Market lines)
-- and on the Watchlist the Watchlist's own for its watch (the second value). The third: whether one of their sections
-- is on (none: no hover tooltip); the fourth: whether the switches leave something of it out (FRV-553). full: the full
-- tooltip (Shift held, a sticky window's All, row.stickyFull's click, a sticky window that would be empty)
local function RowViews(tab, row, full)
    -- the Gear view of Favorites and Ignored (FRV-207) shows the Upgrades tab's tooltip: the master alone, as there
    if tab.upgrades then
        local view = FM.RowTipView("upgrades", full)
        return view, nil, view.any, view.short
    end
    if tab.favs or tab.watch then
        local use = RowSource(row, tab)
        local view = FM.RowTipView(use and use.id or "database", full)
        local watch = tab.watch and FM.RowTipView("watch", full) or nil
        -- an item in no tab shows only its note (FRV-551): Shift adds to it only the hints, or the note itself
        local short = view.short
        if not use then short = not (view.hints and view.any) end
        return view, watch, view.any or (watch ~= nil and watch.any), short or (watch ~= nil and watch.short)
    end
    local view = FM.RowTipView(tab.id, full)
    return view, nil, view.any, view.short
end

-- A row's tooltip lines, the same for the hover tooltip and a sticky window (FRV-80): written into tip (GameTooltip
-- or a recorder) through a writer that drops the sections switched off (FRV-546); tab = the tab the row is from;
-- view, watch: RowViews'; above: the item's own tooltip stands over them (the Auction House pages), so no name
local function RowTooltipLines(tip, tab, row, view, watch, above)
    if not view then view, watch = RowViews(tab, row) end
    TT = FM.RowTipWriter(tip, watch or view)
    if tab.farm then
        FarmTooltip(row)
        TT = GameTooltip
        return
    end
    if tab.upgrades then
        -- the tab's own lines (ui/Upgrades.lua); a sticky window gets the name first, the hover tooltip the item's own
        -- tooltip above them (ShowRowTooltip)
        FM.UpgradeTooltipLines(tip, row, tip ~= GameTooltip)
        TT = GameTooltip
        return
    end
    if tab.sell then
        FM.SellTooltipLines(TT, row, above) -- the Sell tab's own lines (FRV-50, ui/Sell.lua)
        TT = GameTooltip
        return
    end
    if tab.buy then
        FM.BuyTooltipLines(TT, row, above) -- the Buy tab's own lines (FRV-97, ui/buy/Bar.lua; no sections, FRV-546)
        TT = GameTooltip
        return
    end
    if tab.auctions then
        FM.AuctionsTooltipLines(TT, row, above) -- the Auctions tab's own lines (FRV-136, ui/Auctions.lua)
        TT = GameTooltip
        return
    end
    if tab.database then
        FM.DatabaseTooltipLines(TT, row) -- the Items tab's own lines (FRV-77, ui/Database.lua)
        TT = GameTooltip
        return
    end
    if tab.levelUp then
        FM.LevelUpTooltipLines(TT, row) -- a Level up stretch's own lines (FRV-539, ui/LevelUp.lua)
        TT = GameTooltip
        return
    end
    TT:AddLine(IconText(row.key) .. QualityColor(row.key) .. Name(row.key) .. "|r")
    local use, src = RowSource(row, tab)
    -- the Watchlist: the watch first (FRV-146, ui/Watch.lua), then the row as on Favorites, by its best use's switches
    if tab.watch and FM.WatchTooltipLines then
        Sec("watch")
        FM.WatchTooltipLines(row, Header, Line)
    end
    FM.TipSetView(TT, view)
    Sec(nil)
    -- an item in no tab says so; the best use is Favorites' and Ignored's Best use column (FRV-551), the Watchlist has
    -- none and keeps the note; an item in no tab's prices are its columns'
    if (tab.favs or tab.watch) and not row.use then
        Note("In no tab right now (no profitable craft or flip).", LABEL)
    elseif tab.watch and USE_SHORT[row.use] then
        Note("Best use: " .. USE_SHORT[row.use] .. GREY .. "  (highest PPG of its tabs)|r", LABEL)
    end
    if not use then
        -- nothing more: its columns show its price and what is listed
    elseif use.id == "picks" then
        PickTooltip(src)
        PickSnipeLines(src)
    elseif use.id == "latest" then
        FM.TipCraft(TT, src, "latest") -- the shared sections (ui/RowTips.lua, FRV-68)
    elseif use.id == "learn" then
        FM.TipCraft(TT, src, "learn")
        Sec("week")
        Header("Last 7 days")
        if src.p1g7 then
            -- the numbers alone (FRV-551): the section's tip in Settings > Tooltips says what they are
            Line("Sells for", Money(src.sell7))
            Line("Materials", Money(src.cost7))
            Line("Profit", P1g(src.profit7))
            Line("PPG", P1g(src.p1g7))
            Note(FM.WeekShareText(src.week)) -- FRV-746
        else
            Note("Not enough price history yet (3 days of the product and every AH material).")
        end
    elseif use.id == "flips" then
        FlipTooltip(src, tab.favs or tab.watch) -- a Vendor flip's too (FRV-327)
    end
    if use and (use.id == "latest" or use.id == "flips" or use.id == "learn") then PickStatus(src) end
    -- which mobs drop it (FRV-800), on Items' lists as on its list of every item: by the switch of Items' Item
    if tab.favs or tab.watch then
        FM.TipSetView(TT, FM.RowTipView("database", view.full))
        Sec("item")
        FM.TipItemDrops(TT, row.key)
    end
    Sec(nil) -- what you have: under every tooltip of the tab
    local have, sellable = FM.OwnedCount(row.key)
    -- what your other characters hold (FRV-11), under it: the item tooltip's "Also on" row
    local also = not tab.picks and FM.OtherCharsStock and FM.AlsoOnText and FM.AlsoOnText((FM.OtherCharsStock(row.key)))
    if (have and have > 0 or also) and not tab.picks then TT:AddLine(" ") end
    if have and have > 0 and not tab.picks then
        Line("You have", FM.FormatCount(have) .. GREY .. "  bags and bank" ..
            ((sellable or have) < have and string_format(", %s soulbound", FM.FormatCount(have - sellable)) or "") .. "|r")
    end
    if also then Line("Also on", also) end
    TT = GameTooltip
end

-- The click hints at the bottom of the hover tooltip, one per line (FRV-81), each from the help source (FM.GuideHint,
-- core/Guide.lua, FRV-450); a sticky window shows none. An action that is not bound has no hint (FM.HintLine, FRV-709)
local function FreezeHint(row)
    FM.HintLine(GameTooltip, FM.GuideHint("pick.freeze", (row.stepsOf or row).frozen and "unfreeze this plan" or nil),
        HINT_R, HINT_G, HINT_B)
end

-- The item of a row for its price watch and its history (FRV-709); nil where it has none (a set bundle, a Level up
-- stretch or a Farm place without one)
local function ItemOf(row)
    local key = (row.stepsOf or row).key
    if type(key) ~= "string" or row.bundle or (FM.ItemIDFromKey(key) or 0) < 1 then return nil end
    return key
end

-- The hints every row has: its sticky tooltip, and with an item its history and its price watch (tab: the row's)
function FM.RowCommonHints(tip, row, r, g, b, tab)
    FM.HintLine(tip, FM.RowStickyHint(row, tab), r, g, b)
    if not ItemOf(row) then return end
    FM.HintLine(tip, FM.GuideHint("row.history", nil, row, tab), r, g, b)
    FM.HintLine(tip, FM.GuideHint("row.watch", nil, row, tab), r, g, b)
end

local function TabHints(tab, row)
    if tab.farm then
        -- the arrow only with TomTom (FRV-421); without it the click prints the place in the chat (FM.FarmWaypoint)
        local tomtom = _G.TomTom
        if type(tomtom) == "table" and tomtom.AddWaypoint then
            FM.HintLine(GameTooltip, FM.GuideHint("farm.waypoint", (row.dungeon or row.run) and "TomTom arrow to the dungeon's entrance"
                or row.vein and "TomTom arrow to where you mined it"
                or row.node and "TomTom arrow to where you gathered it"
                or row.area and ((row.spots or 1) > 1 and not row.zoneRow and "TomTom arrow to the nearest of its spots" or "TomTom arrow to the area")
                or row.route and "TomTom arrow to the nearest of its spawn points"
                or "TomTom arrow to the spawns", row, tab), HINT_R, HINT_G, HINT_B)
        else
            FM.HintLine(GameTooltip, FM.GuideHint("farm.waypoint", (row.dungeon or row.run) and "the dungeon's entrance in the chat (an arrow needs TomTom)"
                or row.vein and "where you mined it in the chat (an arrow needs TomTom)"
                or row.node and "where you gathered it in the chat (an arrow needs TomTom)"
                or row.area and "the area's place in the chat (an arrow needs TomTom)"
                or "the spawns' place in the chat (an arrow needs TomTom)", row, tab), HINT_R, HINT_G, HINT_B)
        end
        FM.HintLine(GameTooltip, FM.GuideHint("row.link", "link the best drop to chat", row, tab), HINT_R, HINT_G, HINT_B)
        FM.RowCommonHints(GameTooltip, row, HINT_R, HINT_G, HINT_B, tab)
        return
    end
    if tab.upgrades then
        FM.UpgradeHints(GameTooltip, row, tab) -- no snipe (FRV-203): buy at the AH (FRV-204), try it on (FRV-205)
        return
    end
    if tab.sell then
        FM.SellHints(GameTooltip, row, tab) -- a click selects the row for the post bar (FRV-50)
        return
    end
    if tab.buy then
        FM.BuyHints(GameTooltip, row, tab) -- a click selects the row for the bar and the listings (FRV-97)
        return
    end
    if tab.auctions then
        FM.AuctionsHints(GameTooltip, row, tab) -- a click searches the item, no snipe (FRV-136)
        return
    end
    -- a Level up stretch without a recipe (FRV-539): nothing to search, snipe or add
    if tab.levelUp and not row.key then
        FM.HintLine(GameTooltip, FM.RowStickyHint(row, tab), HINT_R, HINT_G, HINT_B) -- the full one's with Shift held (FRV-553)
        return
    end
    -- a completed pick (FRV-626): nothing to search or snipe, the sniper's click hides it
    if tab.picks and FM.PickDone and FM.PickDone(row.stepsOf or row) then
        FM.HintLine(GameTooltip, FM.GuideHint("pick.done"), HINT_R, HINT_G, HINT_B)
        FreezeHint(row)
        FM.RowCommonHints(GameTooltip, row, HINT_R, HINT_G, HINT_B, tab)
        FM.HintLine(GameTooltip, FM.GuideHint("row.menu", nil, nil, tab), HINT_R, HINT_G, HINT_B)
        return
    end
    -- a craft pick away from the AH: a click opens its recipe instead (FRV-647)
    local use, src = RowSource(row.stepsOf or row, tab)
    local openHint = tab.picks and FM.CraftHint and FM.CraftHint(use, src, tab) or nil
    FM.HintLine(GameTooltip, openHint, HINT_R, HINT_G, HINT_B)
    FM.HintLine(GameTooltip, FM.GuideHint("row.search", nil, row, tab), HINT_R, HINT_G, HINT_B)
    -- what the row buys at the AH to the sniper (a pick: every AH purchase of its plan), the AH open or not (FRV-709)
    local targets, _, trace, status, paused = SnipeTargets(row, nil, tab)
    local sniped, repriced
    if targets then sniped, repriced = SnipedForPlan(targets, trace) end
    local partly = false -- the sniper has some of a pick's purchases for this plan (FRV-608)
    for _, t in ipairs(not sniped and targets or {}) do partly = partly or t.traced == true end
    -- a pick's plan goes to the sniper as its row menu's "Add plan to sniper" (FRV-383)
    local verb = tab.picks and "add plan to sniper" or "snipe"
    local snipeId = tab.picks and "pick.snipe" or "row.snipe"
    if status == "bought" then
        FM.HintLine(GameTooltip, FM.GuideHint("pick.snipe", "add plan to sniper, nothing left to buy at the AH, adds nothing"),
            HINT_R, HINT_G, HINT_B)
    elseif status == "linked" then
        FM.HintLine(GameTooltip, FM.GuideHint("pick.snipe", "add plan to sniper, your other picks make what it needs, adds nothing"),
            HINT_R, HINT_G, HINT_B)
    elseif status == "shared" then
        FM.HintLine(GameTooltip, FM.GuideHint("pick.snipe", paused and "add plan to sniper, its crafting station is paused there, adds nothing"
            or "add plan to sniper, it buys the crafting station already, adds nothing"), HINT_R, HINT_G, HINT_B)
    elseif status == "auction" then
        -- all it buys at the AH is sold per auction (FRV-192): the click says so in the chat, grey as a hint that does nothing
        FM.HintLine(GameTooltip, FM.GuideHint(snipeId, "cannot " .. verb .. ", sold per auction", nil, tab), 0.62, 0.62, 0.62)
    elseif sniped then
        FM.HintLine(GameTooltip, FM.GuideHint("pick.snipe", repriced and "sniped for this plan, sets this plan's prices (adds no units)"
            or "already sniped for this plan, adds nothing"), HINT_R, HINT_G, HINT_B)
        FM.HintLine(GameTooltip, FM.GuideHint("row.snipeRestart", verb .. " with Bought now from 0", nil, tab), HINT_R, HINT_G, HINT_B)
    elseif partly then
        -- a pick the sniper has in part (FRV-608): what the click adds
        FM.HintLine(GameTooltip, FM.GuideHint("pick.snipe", verb .. " (adds " .. AddsText(targets) .. ")"), HINT_R, HINT_G, HINT_B)
        FM.HintLine(GameTooltip, FM.GuideHint("row.snipeRestart", verb .. " with Bought now from 0", nil, tab), HINT_R, HINT_G, HINT_B)
    elseif targets and tab.picks then
        -- a pick: how many AH purchases it sends (FRV-547; the steps line and Materials list them), what is still to buy
        FM.HintLine(GameTooltip, FM.GuideHint("pick.snipe", string_format("%s (%d AH purchase%s%s)", verb, #targets,
            #targets == 1 and "" or "s", status == "left" and " still to buy" or "")), HINT_R, HINT_G, HINT_B)
        FM.HintLine(GameTooltip, FM.GuideHint("row.snipeRestart", verb .. " with Bought now from 0", nil, tab), HINT_R, HINT_G, HINT_B)
    elseif targets then
        -- the units it sends (FRV-185)
        FM.HintLine(GameTooltip, FM.GuideHint("row.snipe", verb .. " " .. SnipeLabel(targets, true)
            .. " (adds to what it already snipes)", nil, tab), HINT_R, HINT_G, HINT_B)
        FM.HintLine(GameTooltip, FM.GuideHint("row.snipeRestart", verb .. " with Bought now from 0", nil, tab), HINT_R, HINT_G, HINT_B)
    elseif tab.picks then
        FM.HintLine(GameTooltip, FM.GuideHint("pick.snipe", "accept its plan (it buys nothing at the AH)"), HINT_R, HINT_G, HINT_B)
    end
    -- the game's click for a chat link: where no action has it on this row
    FM.HintLine(GameTooltip, FM.GuideHint("row.link", nil, row, tab), HINT_R, HINT_G, HINT_B)
    -- a row whose recipe you know: a click opens its profession window on it (FRV-132)
    if tab.picks then
        -- a craft pick: a click adds it to the craft queue (FRV-647), no line without Forever Craft Queue (FRV-651)
        local hint = FM.QueueHint and FM.QueueHint(row.stepsOf or row)
        FM.HintLine(GameTooltip, hint, HINT_R, HINT_G, HINT_B)
        FreezeHint(row)
    else
        FM.HintLine(GameTooltip, FM.CraftHint and FM.CraftHint(use, src, tab), HINT_R, HINT_G, HINT_B)
    end
    FM.RowCommonHints(GameTooltip, row, HINT_R, HINT_G, HINT_B, tab)
    FM.HintLine(GameTooltip, FM.GuideHint("row.menu", nil, nil, tab), HINT_R, HINT_G, HINT_B)
end

-- The tab's hints, and while the tooltip is shortened (short: RowViews' fourth) that Shift held shows it in full (FRV-553)
local function RowHints(tab, row, short)
    GameTooltip:AddLine(" ")
    TabHints(tab, row)
    if short and FM.RowTipShiftOn() and not FM.RowTipShiftHeld() then
        FM.HintLine(GameTooltip, FM.GuideHint("row.shiftFull", nil, nil, tab), HINT_R, HINT_G, HINT_B)
    end
end
FM.TableRowHints = function(row) RowHints(CurrentTab(), row) end -- for the tests (FRV-192)

-- The picks you hid whose time runs (FRV-193, FRV-627): { { key, e = { t, till } }, ... }, the next to come back first
FM.TableHiddenPicks = function()
    local list = {}
    for key, e in pairs(FM.HiddenPicks and FM.HiddenPicks() or {}) do list[#list + 1] = { key = key, e = e } end
    table_sort(list, function(a, b)
        if a.e.till ~= b.e.till then return a.e.till < b.e.till end
        return a.key < b.key
    end)
    return list
end

-- The Ignored list's rows (FRV-218): the items you ignored and the picks you hid that are not ignored too
FM.IgnoredTabCount = function()
    local n = FM.ExcludedCount()
    for key in pairs(FM.HiddenPicks and FM.HiddenPicks() or {}) do
        if not FM.IsExcluded(key) then n = n + 1 end
    end
    return n
end

-- the row the pointer rests on: { button, row }, so Shift can draw its tooltip again (FRV-553); upgrade: the Upgrade its
-- tooltip shows (Upgrades and its Gear views, FRV-961)
local hover = {}

-- Shift held: the whole text of the row's cells and steps that are cut, under what the tooltip says; with nothing said
-- there (the row tooltips are off) a tooltip of these texts alone (FRV-793)
local function ShowRowCut(button, alone)
    if not (button.cells and IsShiftKeyDown and IsShiftKeyDown()) then return end -- guide: row.cut
    if alone then GameTooltip:SetOwner(button, "ANCHOR_CURSOR_RIGHT", 16, 0) end
    if FM.AddCutText(GameTooltip, button.wide, unpack(button.cells)) then
        if alone then FM.RowTipWidth(GameTooltip) end
        GameTooltip:Show()
    end
end

local function RowIsCut(button)
    if not button.cells then return false end
    if button.wide:IsShown() and FM.CutText(button.wide) then return true end
    for _, cell in ipairs(button.cells) do
        if cell:IsShown() and FM.CutText(cell) then return true end
    end
    return false
end

local function ShowRowTooltip(button)
    local row = button.row
    if not row then
        -- the heading of the picks out of scope (FRV-547): what out of scope means, once here instead of under each one
        local e = button.element
        if e and e.section == "extra" and FM.PICK_OUT_TIP then
            GameTooltip:SetOwner(button, "ANCHOR_CURSOR_RIGHT", 16, 0)
            FM.RowTipWidth(GameTooltip)
            GameTooltip:AddLine(HEAD .. "Also good, but out of scope|r")
            GameTooltip:AddLine(FM.PICK_OUT_TIP, 1, 1, 1, true)
            GameTooltip:Show()
        end
        return
    end
    local tab = CurrentTab(ViewOf(button)) -- the tab of the list the row belongs to
    hover.button, hover.row, hover.upgrade = button, row, nil -- Shift pressed or released draws it again (FRV-553)
    -- Settings > Tooltips (FRV-546): no row tooltip while "Enable row tooltips" is off or every section the row would
    -- show is off; Click hints off: no hints. Shift held with its checkbox on (FRV-553): the full tooltip, whatever
    -- they say
    local full = FM.RowTipShiftHeld()
    if not (full or FM.RowTipsOn()) then return ShowRowCut(button, true) end
    local view, watch, any, short = RowViews(tab, row, full)
    if not any then return ShowRowCut(button, true) end
    local hints = view.hints and function() RowHints(tab, row, short) end or nil
    if tab.upgrades then
        -- the item's own tooltip (Pawn's lines in it), the tab's lines, the hints; the worn item beside it with Shift
        FM.UpgradeRowTooltip(button, row, function()
            if hints then hints() end
            ShowRowCut(button)
        end)
        hover.upgrade = FM.UpgradePctText(row, true)
        return
    end
    if tab.ahPage then
        -- a page of the Auction House window (FRV-938): the item's own tooltip at the window's right edge, the tab's lines under
        -- it, the click hints only with Shift
        FM.AHItemTooltip(button, FM.AHRowItem(row), function(above)
            FM.RowTipWidth(GameTooltip)
            RowTooltipLines(GameTooltip, tab, row, view, watch, above)
            if hints and FM.TableTipWanted("shift") then hints() end
            ShowRowCut(button)
        end)
        return
    end
    -- next to the pointer (FRV-27: right of the row it went half off the window on the wide tabs), kept on the screen
    -- by the tooltip itself (clampedToScreen)
    GameTooltip:SetOwner(button, "ANCHOR_CURSOR_RIGHT", 16, 0)
    FM.RowTipWidth(GameTooltip) -- about a third of what it was (FRV-195)
    RowTooltipLines(GameTooltip, tab, row, view, watch)
    if hints then hints() end
    GameTooltip:Show()
    ShowRowCut(button)
end

-- The list drawn again under the pointer (Render.lua): the tooltip of an Upgrades or Gear view row follows when the row's
-- Upgrade is another one now, so the two never differ (FRV-961). Only then: each drawing asks the client for the item again
function T.RowTipFollow()
    local button, row, upgrade = hover.button, hover.row, hover.upgrade
    local now = button and upgrade and button.row
    if not now or now.id ~= row.id or FM.UpgradePctText(now, true) == upgrade then return end
    local owned, shown = GameTooltip:IsOwned(button), GameTooltip:IsShown()
    if FM.IsSecret(owned) or FM.IsSecret(shown) or not (owned and shown) then return end
    ShowRowTooltip(button)
end

-- Shift pressed or released while the pointer rests on a row (FRV-553): its tooltip drawn again, full or as the
-- switches say; with the checkbox off only on Upgrades and its Gear views and the Auction House pages, for the worn item
-- beside it and the pages' click hints (one handler for all, ui/Upgrades.lua has none), and on a row with a cut text,
-- for its whole text (FRV-793). Not while you type in the marketplace (a capital letter), as on hover
FM.On("MODIFIER_STATE_CHANGED", function(key)
    if key ~= "LSHIFT" and key ~= "RSHIFT" then return end
    local button, row = hover.button, hover.row
    if not (button and row) then return end
    -- the row itself under the pointer: not a child of it (the Amount input, an icon) nor a window over it (a sticky
    -- window, the menu), which IsMouseOver's rectangle would take in (review round 1 of PR 217)
    local over = true
    if button.IsMouseMotionFocus then
        over = button:IsMouseMotionFocus()
    elseif button.IsMouseOver then
        over = button:IsMouseOver()
    end
    if button.row ~= row or (button.IsVisible and not button:IsVisible()) or not over then
        hover.button, hover.row, hover.upgrade = nil, nil, nil
        return
    end
    local tab = CurrentTab(ViewOf(button))
    if not (FM.RowTipShiftOn() or tab.upgrades or tab.ahPage or RowIsCut(button)) then return end
    if FM.TableTipWanted and not FM.TableTipWanted("hover") then return end
    GameTooltip:Hide() -- the worn item's tooltips go with it
    ShowRowTooltip(button)
end)

---------------------------------------------------------------- sticky row tooltips (FRV-80, ui/StickyTooltip.lua)

-- Records the lines the builders add, for a sticky window's own font strings (nil color: GameTooltip's default)
local Recorder = {}
Recorder.__index = Recorder

function Recorder:AddLine(text, r, g, b, wrap)
    self.lines[#self.lines + 1] = { text = text or "", r = r or 1, g = g or 0.82, b = b or 0, wrap = wrap and true or false }
end

function Recorder:ClearLines()
    self.lines = {}
end

-- The line just added keeps its columns (a material line, ui/RowTips.lua): the sticky window widens to it instead of
-- cutting it (FRV-68)
function Recorder:MarkFit()
    local line = self.lines[#self.lines]
    if line then line.fit = true end
end

-- A sticky window's lines: the hover tooltip's (the same switches, FRV-546), also while "Enable row tooltips" is off;
-- every section when all its tab's are off (a window that would be empty). full (FRV-553): the full tooltip, the
-- window's All (row.stickyFull's click opens it on)
local function RowLines(tab, row, full)
    local rec = setmetatable({ lines = {} }, Recorder)
    local view, watch, any = RowViews(tab, row, full)
    if not any then view, watch = RowViews(tab, row, true) end
    local ok, err = pcall(RowTooltipLines, rec, tab, row, view, watch)
    TT = GameTooltip
    if not ok then rec:AddLine(RED .. "Error: " .. tostring(err) .. "|r", 1, 1, 1, true) end
    return rec.lines
end

-- One sticky window per item (an area or a zone on Farm, FRV-701; a mob, a herb node of one zone, FRV-525; your runs of
-- a dungeon, FRV-704)
local function RowId(tab, row)
    if tab.farm then
        if row.area then return "farm:" .. row.id end
        if row.run then return "farm:run:" .. tostring(row.id) end
        if row.node then return "farm:node:" .. tostring(row.node) .. "@" .. tostring(row.uiMap) end
        return "farm:" .. tostring(row.npc or row.mobName)
    end
    -- one per item and suffix; one per auction (FRV-136); one per group and item on Buy (FRV-97); one
    -- per item and variant you hold on Sell (FRV-504)
    if tab.upgrades or tab.auctions or tab.buy or tab.sell then return row.id end
    if tab.levelUp and FM.LevelUpRowId then return FM.LevelUpRowId(row) end -- one per stretch (FRV-539)
    return row.key
end

-- Handed on to the files after this one
T.HEAD, T.HINT_R, T.HINT_G, T.HINT_B, T.RowSource = HEAD, HINT_R, HINT_G, HINT_B, RowSource
T.SnipeTargets, T.SnipeLabel, T.NothingLeft, T.SnipeRow = SnipeTargets, SnipeLabel, NothingLeft, SnipeRow
T.SnipedForPlan = SnipedForPlan
T.ShowRowTooltip, T.RowLines, T.RowId, T.ItemOf = ShowRowTooltip, RowLines, RowId, ItemOf

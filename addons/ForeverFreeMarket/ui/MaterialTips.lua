local _, FM = ...

-- The row tooltips' materials (FRV-68): a craft's on Craft and Learn, a pick's on Picks, each in columns of one width
-- (out of ui/RowTips.lua, whose sections, writer and measuring it uses)

local type = type
local ipairs = ipairs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format

local GREY = "|cFF9D9D9D"
local GREEN = "|cFF33FF66"
local RED = "|cFFFF5555"
local ORANGE = "|cFFFF9933"
local WHITE = "|cFFFFFFFF"

local GAP = 10    -- between two columns of the material lines
local INDENT = 18 -- the materials of a crafted material, under it
local ICON = 16   -- an item's icon before its name, and the gap after it
local ICON_GAP = 4

local SRC_LABEL = { vendor = "vendor", ah = "AH", last = "last seen" }

local Pad, Header, Note, Count, Times = FM.TipPad, FM.TipHeader, FM.TipNote, FM.TipCount, FM.TipTimes

-- ui/table/Base.lua's formatting, read when a tooltip is built (it loads first)
local function Money(copper, color, digits) return FM.MoneyShort(copper, color, digits) end
local function Name(key) return FM.GetName(key) end

-- The price and source cells of a material of a Craft row (trade/calc/Prices.lua MaterialUnit): what one unit costs to buy
-- and where; one you can craft has its craft price in the source column, the cheaper of the two green, the other white,
-- "-" in the price column when nothing sells it
local function PriceCells(m)
    local craft = m.src == "craft" and m or m.craftAlt
    local buy = m.src == "craft" and m.buy or m
    local src = buy and (SRC_LABEL[buy.src] or buy.src) or nil
    if src and buy.src == "ah" and buy.atVendor then src = src .. " and vendor" end
    if src and buy.src == "ah" and buy.approx then src = src .. " *" end
    if not craft then return Money(buy and buy.unit), src or "?" end
    local buyUnit = buy and buy.unit
    local buyCheaper = type(buyUnit) == "number" and buyUnit <= craft.unit
    local price = buyUnit and Money(buyUnit, nil, buyCheaper and GREEN or nil) or (GREY .. "-|r")
    local text = "(craft price " .. Money(craft.unit, nil, not buyCheaper and GREEN or nil) .. ")"
    -- the AH is the price column's own source; a vendor or a last seen price says so
    if src and buy.src ~= "ah" then text = src .. " " .. text end
    return price, text
end

-- Craft's notes under a material line: why it is crafted or bought though the other way is cheaper (FRV-69), a price
-- at its reference (FRV-196), too few on the AH for a batch. extended: Extended Materials tooltip (FRV-546); off, only
-- the red note and the one that explains the dearer way ("crafted: too few on the AH for a batch")
local function TableNotes(m, notes, extended)
    local buy = m.src == "craft" and m.buy or m
    local ref = extended and buy and FM.RefNote(buy) or ""
    if ref ~= "" then notes[#notes + 1] = { (ref:gsub("^ %((.*)%)$", "%1")) } end
    -- the AH is cheaper than the vendor for a part of the batch only (FRV-887)
    if extended and buy and buy.atVendor then
        notes[#notes + 1] = { string_format("of %s: %s on the AH, %s from a vendor at ", Count(buy.of), Count(buy.of - buy.atVendor),
            Count(buy.atVendor)) .. Money(buy.vendorUnit) }
    end
    if m.src == "craft" then
        local why = m.buy and (m.buy.short and "too few on the AH for a batch"
            or (extended and FM.BuyPremiumText(m.unit, m.buy.unit) or nil))
        if why then notes[#notes + 1] = { "crafted: " .. why } end
    elseif m.craftAlt and extended then
        local alt = m.craftAlt
        local why = FM.BuyPremiumText(alt.unit, m.unit, alt.secs and alt.secs / (alt.makes or 1), true)
        if why then notes[#notes + 1] = { "bought: " .. why } end
    end
    if m.src == "ah" and m.short then notes[#notes + 1] = { "too few listed for a batch", RED } end
end

-- What the plan does with a material (trade/picks/Candidates.lua MaterialPlan), its parts in order: "your 20", "your 14 (bags and
-- bank)", "from the mailbox 90", "from Bankalt 20", "buy 112 up to 2s 29c", "buy 84 at 45c", "craft 28"; nil when it
-- takes none. links: what your other picks make for it (FRV-722): "1 you make (pick #1)". left: what of its purchase is done (an entry of FM.PickPurchases, FRV-648): "bought 100, buy 12 more up to
-- 2s 29c", "bought 112"; left.gone: the units of yours that are not there any more (FRV-739) are left out of "your 20".
-- key: the material
local function PlanParts(e, left, links, key)
    if type(e) ~= "table" then return nil end
    local gone = left and left.gone
    if gone and gone.stock > 0 then
        local now, n = {}, gone.stock
        for k, v in pairs(e) do now[k] = v end
        for _, field in ipairs({ "stock", "mail", "chars" }) do
            local of = math_min(n, now[field] or 0)
            now[field], n = (now[field] or 0) - of, n - of
        end
        e = now
    end
    -- units of yours an earlier pick uses (FRV-98), so the number does not read as all you hold: "pick #1 uses 120"
    local taken
    if e.taken and e.taken[1] then
        local by = {}
        for i, t in ipairs(e.taken) do by[i] = string_format("pick #%d %s%s", t.rank, i == 1 and "uses " or "", Count(t.n)) end
        taken = table.concat(by, ", ")
    end
    local of = taken and string_format("of your %s, %s", Count(e.own or 0), taken) or nil
    local bits = {}
    local mail, chars = (e.mail or 0) > 0, (e.chars or 0) > 0
    if (e.stock or 0) > 0 then
        local where = (e.where and e.where ~= "bags") and e.where or nil
        -- the earlier picks' share goes with the last of your units the line names
        local note = (of and not mail and not chars) and of or nil
        note = where and note and (where .. "; " .. note) or where or note
        bits[#bits + 1] = "your " .. Count(e.stock) .. (note and (" (" .. note .. ")") or "")
    end
    if mail then bits[#bits + 1] = "from the mailbox " .. Count(e.mail) .. ((of and not chars) and (" (" .. of .. ")") or "") end
    -- the units on your other characters, by their names (FRV-11): "from Bankalt and Miner 25"
    if chars then bits[#bits + 1] = "from " .. (e.charNames or "your other characters") .. " " .. Count(e.chars) .. (of and (" (" .. of .. ")") or "") end
    if taken and not bits[1] and (e.own or 0) > 0 then bits[1] = string_format("none of your %s (%s)", Count(e.own), taken) end
    local ah, vendor, more, top, unit, pct = e.ah or 0, e.vendor or 0, "", e.top, e.vendorUnit, tonumber(e.barterPct)
    for _, l in ipairs(links or {}) do bits[#bits + 1] = Count(l.n) .. " " .. FM.LinkSource(l) end
    local yours = left and left.yours or 0 -- units there no pick has, in place of buying them (FRV-1212)
    if left and (left.bought > 0 or yours > 0 or links or gone) then
        if left.bought > 0 then bits[#bits + 1], more = "bought " .. Count(left.bought), " more" end
        if yours > 0 then bits[#bits + 1], more = Count(yours) .. " of yours", " more" end
        ah, vendor, top = left.ah, left.vendor, left.top or top
    end
    if ah > 0 then bits[#bits + 1] = string_format("buy %s%s up to %s", Count(ah), more, Money(top)) end
    if vendor > 0 then
        if not unit and key then -- units of yours that are gone, of an item the plan buys none of (FRV-739)
            local offer
            unit, offer = FM.VendorUnit(key, false)
            pct = FM.BarterPct and FM.BarterPct(offer) or nil
        end
        -- your Bartering's discount on the vendor's price (FRV-477): "buy 20 at 5c (-5%)"
        bits[#bits + 1] = string_format("buy %s%s at %s%s%s", Count(vendor), more, Money(unit), (e.ah or 0) > 0 and " from a vendor" or "",
            pct and string_format(" (-%d%%)", pct) or "")
    end
    if (e.craft or 0) > 0 then bits[#bits + 1] = "craft " .. Count(e.craft) end
    if not bits[1] then return nil end
    return bits
end

-- A pick's notes under a material line: why the plan buys one it could craft (FRV-78, FRV-69), or how much dearer
-- buying what it crafts would have been. extended: Extended Materials tooltip (FRV-546); off, only the notes that
-- explain the dearer way (no units left to craft it, the recipe, its cooldown, its crafting station, no price)
local function PlanNotes(m, e, notes, extended, gone)
    if gone and gone.lost > 0 then
        notes[#notes + 1] = { string_format("%s of yours %s gone (used, sold or another pick has %s): bought again", Count(gone.lost),
            gone.lost == 1 and "is" or "are", gone.lost == 1 and "it" or "them"), ORANGE }
    end
    if gone and gone.gone > gone.lost then
        local n = gone.gone - gone.lost
        notes[#notes + 1] = { string_format("%s of yours went into another pick's crafts, which buys or makes %s again", Count(n), n == 1 and "it" or "them") }
    end
    local buy = m.src == "craft" and m.buy or m
    local ref = extended and buy and FM.RefNote(buy) or ""
    if ref ~= "" then notes[#notes + 1] = { (ref:gsub("^ %((.*)%)$", "%1")) } end
    if type(e) ~= "table" then return end
    local why = e.buyWhy
    if type(why) == "table" and why.at then
        -- not where it only repeats the line's own "(craft price X)" (FRV-547): kept where the units it bought would
        -- cost another price to craft, or where it adds the crafting time buying saves
        local craft = m.src == "craft" and m or m.craftAlt
        local premium = extended and FM.BuyPremiumText(why.at, why.vs, why.secs, true)
        local saves = premium and type(why.secs) == "number" and why.secs > 0
        local other = not (craft and type(craft.unit) == "number" and math_floor(craft.unit + 0.5) == math_floor(why.at + 0.5))
        if extended and (other or saves) then
            notes[#notes + 1] = { "bought: crafting costs " .. Money(why.at) .. GREY .. " each" .. (premium and (", " .. premium) or "") }
        end
    elseif type(why) == "table" and why.missing then
        notes[#notes + 1] = { "bought: no " .. Name(why.missing) .. " left to craft it" }
    elseif type(why) == "table" and type(why.cooldown) == "string" then
        -- its recipe's cooldown (FRV-520): ready later, or the plan's one cast is another pick's or run's
        notes[#notes + 1] = { "bought: " .. why.cooldown }
    elseif type(why) == "table" and type(why.station) == "string" then
        -- the crafting station its recipe needs (FRV-1003): none its character can place now, or no time left there
        notes[#notes + 1] = { "bought: " .. why.station }
    elseif e.noCraft == "recipe not learned" then
        notes[#notes + 1] = { "bought: recipe not learned" }
    elseif type(e.noCraft) == "table" and e.noCraft.missing then
        notes[#notes + 1] = { "bought: no price for " .. Name(e.noCraft.missing) }
    end
    local made = e.craftWhy
    local premium = extended and type(made) == "table" and FM.BuyPremiumText(made.at, made.vs)
    if premium then notes[#notes + 1] = { "crafted: " .. premium } end
end

-- One material line's cells: { depth, icon, name, price, src, plan, notes }; extended: its grey notes too (FRV-546);
-- left: what of a pick's purchase is done (PlanParts; left.from: what your other picks make of it); vendors: its first
-- notes, where a vendor sells it (FRV-650) and what other picks buy of it there (FRV-1212)
local function Cells(m, n, depth, plan, e, extended, left, vendors)
    local price, src = PriceCells(m)
    local notes = vendors or {}
    if plan then PlanNotes(m, e, notes, extended, left and left.gone) else TableNotes(m, notes, extended) end
    local icon = FM.TableItemIcon and FM.TableItemIcon(m.key)
    return { depth = depth, icon = icon, name = WHITE .. Times(n) .. " " .. Name(m.key) .. "|r", price = price, src = src,
        plan = plan and (PlanParts(e, left, left and left.from, m.key) or { GREY .. "-|r" }) or nil, notes = notes }
end

-- A plan part's words: split at its spaces, but not at the one inside a price ("5s 20c": the space after a coin
-- letter's "|r")
local function Words(text)
    local words, start = {}, 1
    local pos = text:find(" ", 1, true)
    while pos do
        if text:sub(pos - 2, pos - 1) ~= "|r" then
            words[#words + 1] = text:sub(start, pos - 1)
            start = pos + 1
        end
        pos = text:find(" ", pos + 1, true)
    end
    words[#words + 1] = text:sub(start)
    return words
end

-- A plan cell's parts in lines of at most room px (FRV-343): as many whole parts per line as fit, joined by ", " (a
-- line that goes on after a part ends with ","); a part wider than room alone goes on between its words. Measured with
-- the comma a line may get
local function PlanLines(parts, room)
    local width = FM.TipTextWidth
    local out, line = {}, nil
    for _, part in ipairs(parts) do
        local joined = line and (line .. ", " .. part)
        if joined and width(joined .. ",") <= room then
            line = joined
        else
            if line then out[#out + 1] = line .. "," end
            line = nil
            if width(part .. ",") <= room then
                line = part
            else
                for _, word in ipairs(Words(part)) do
                    local longer = line and (line .. " " .. word)
                    if longer and width(longer .. ",") <= room then
                        line = longer
                    else
                        if line then out[#out + 1] = line end
                        line = word
                    end
                end
            end
        end
    end
    out[#out + 1] = line
    return out
end

-- The lines into the tooltip, each column at one position on every line: the name's column as wide as its widest
-- entry (with its indent), prices right-aligned in theirs, the source's as wide as its widest entry when a plan column
-- follows; a fixed gap between them. A plan cell that would make its line wider than FM.TIP_FIT_MAX goes on in lines
-- that start at the plan column (FRV-343: a sticky window cut it with "...", the hover tooltip grew with it)
local function Columns(tt, lines)
    local width = FM.TipTextWidth
    local nameW, priceW, srcW = 0, 0, 0
    for _, l in ipairs(lines) do
        l.nameW = l.depth * INDENT + width(l.name)
        l.priceW = width(l.price)
        l.srcW = width(l.src)
        nameW, priceW, srcW = math_max(nameW, l.nameW), math_max(priceW, l.priceW), math_max(srcW, l.srcW)
    end
    local planX = ICON + ICON_GAP + nameW + GAP + priceW + GAP + srcW + GAP -- where the plan column starts
    for _, l in ipairs(lines) do
        local icon = l.icon and ("|T" .. l.icon .. ":" .. ICON .. ":" .. ICON .. "|t") or Pad(ICON)
        local text = Pad(l.depth * INDENT) .. icon .. Pad(ICON_GAP) .. l.name
            .. Pad(nameW - l.nameW + GAP + priceW - l.priceW) .. l.price .. Pad(GAP) .. l.src
        local more = {}
        if l.plan then
            more = PlanLines(l.plan, (FM.TIP_FIT_MAX or 720) - planX)
            text = text .. Pad(srcW - l.srcW + GAP) .. table.remove(more, 1)
        end
        -- no wrap: a wrapped line would break its columns; the sticky window widens to it (MarkFit, ui/table/Tooltips.lua)
        tt:AddLine(text, 1, 1, 1, false)
        if tt.MarkFit then tt:MarkFit() end
        for _, rest in ipairs(more) do
            tt:AddLine(Pad(planX) .. rest, 1, 1, 1, false)
            if tt.MarkFit then tt:MarkFit() end
        end
        local lead = Pad(l.depth * INDENT + ICON + ICON_GAP)
        for _, note in ipairs(l.notes) do tt:AddLine(lead .. (note[2] or GREY) .. note[1] .. "|r", 1, 1, 1, true) end
    end
end

-- Materials per craft: one line each, and under one that is crafted (on Craft: its route for the row's crafts; on Picks: the
-- plan crafts some) its own materials, counted for all units of the line above, priced per unit like every line.
-- pick: a craft pick, whose plan column says what its plan does (pick.mats) for pick.matRuns crafts.
-- barterShown: the tooltip's Learn section above already wrote the Bartering line, so this one leaves it out (FRV-452).
-- A pick's plan follows what you bought since (FRV-648), and what it still buys at a vendor names the one nearest to the
-- character that buys (FRV-650: its step names only the biggest purchase's), the three nearest with Extended Materials
-- tooltip
function FM.TipMaterials(tt, row, pick, barterShown)
    local plan = pick and pick.mats
    -- Extended Materials tooltip (FRV-546): off, no grey notes under the lines and no vendor price notes
    local view = FM.TipView(tt)
    local extended = not view or view.materialNotes
    FM.TipSection(tt, "materials")
    -- row.batch: as many as the budget pays for (FRV-1143)
    local runs = plan and (pick.matRuns or 0) or row.batch or FM.TRADE.BATCH
    Header(tt, string_format("Materials per craft (%sfor %s %s)", plan and "" or "priced ", Count(runs), runs == 1 and "craft" or "crafts"))
    local lines = {}
    local left = {} -- by key, what is bought and still to buy
    for _, p in ipairs(pick and FM.PickPurchases and FM.PickPurchases(pick) or {}) do left[p.key] = p end
    -- the units its plan counted with that are not there any more (FRV-739)
    for key in pairs(FM.MissingUnits and plan or {}) do
        local gone = FM.MissingUnits(pick, key)
        if gone then
            left[key] = left[key] or { key = key, ah = 0, vendor = 0, bought = 0 }
            left[key].gone = gone
        end
    end
    for _, l in ipairs(pick and FM.LinksOf and FM.LinksOf(pick) or {}) do
        local p = not l.stock and left[l.key]
        if p then
            p.from = p.from or {}
            table.insert(p.from, l)
        end
    end
    local function Vendors(m, e)
        if not (plan and type(e) == "table") or not FM.VendorsText then return nil end
        return FM.VendorNotes(pick, m.key, (left[m.key] and left[m.key].vendor or e.vendor or 0) > 0, extended and 3 or 1)
    end
    -- a line priced at a vendor, or one the plan buys at a vendor: the notes below (FRV-409: another character's visit,
    -- with the material's name; FRV-411: your Legacy perk Bartering)
    local rep, barter
    local function Vendor(m, e)
        if not extended or (rep and (barter or barterShown)) or not FM.VendorPriceNotes then return end
        local buy = m.src == "craft" and m.buy or m
        local atVendor = (buy and (buy.src == "vendor" or buy.atVendor)) or (type(e) == "table" and (e.vendor or 0) > 0)
        if not atVendor then return end
        local _, offer = FM.VendorUnit(m.key, false)
        local r, b = FM.VendorPriceNotes(offer)
        if r and not rep then rep = Name(m.key) .. ": " .. r end
        barter = barter or b
    end
    for _, m in ipairs(row.parts or {}) do
        local e = plan and plan[m.key]
        lines[#lines + 1] = Cells(m, m.n or 1, 0, plan, e, extended, left[m.key], Vendors(m, e))
        Vendor(m, e)
        local craft = m.src == "craft" and m or m.craftAlt
        local crafted
        if plan then crafted = type(e) == "table" and (e.craft or 0) > 0 else crafted = m.src == "craft" end
        if crafted and craft and craft.parts then
            for _, sub in ipairs(craft.parts) do
                lines[#lines + 1] = Cells(sub, (sub.n or 1) * (m.n or 1) / (craft.makes or 1), 1, plan, plan and plan[sub.key],
                    extended, left[sub.key], Vendors(sub, plan and plan[sub.key]))
                Vendor(sub, plan and plan[sub.key])
            end
        end
    end
    Columns(tt, lines)
    -- a vendor's price converted here: one line of each for the section, not one per material, and the Bartering line
    -- once per tooltip
    if rep then Note(tt, rep) end
    if barter and not barterShown then Note(tt, barter) end
end

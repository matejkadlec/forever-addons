local _, FM = ...

-- The row tooltips' materials (FRV-68): a craft's on Craft and Learn, and the columns of one width a pick's on Picks are drawn
-- with too (ui/PickTips.lua). Out of ui/RowTips.lua, whose sections, writer and measuring it uses

local type = type
local ipairs = ipairs
local math_max = math.max
local pairs = pairs
local string_format = string.format

local GREY = "|cFF9D9D9D"
local GREEN = "|cFF33FF66"
local RED = "|cFFFF5555"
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

-- One material line's cells: { depth, icon, name, price, src, notes }; extended: its grey notes too (FRV-546); char: who crafts
-- it, nil for you: the vendor nearest to that character for what one sells (FM.NearText, FRV-1321)
local function Cells(m, n, depth, extended, char)
    local price, src = PriceCells(m)
    local notes = {}
    local buy = m.src == "craft" and m.buy or m
    local near = extended and buy and (buy.src == "vendor" or buy.atVendor) and FM.NearText(FM.VendorsNear(m.key, char), char)
    if near then notes[1] = { near } end
    TableNotes(m, notes, extended)
    local icon = FM.TableItemIcon and FM.TableItemIcon(m.key)
    return { depth = depth, icon = icon, name = WHITE .. Times(n) .. " " .. Name(m.key) .. "|r", price = price, src = src, notes = notes }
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
-- entry (with its indent), what a pick has of it and the prices right-aligned in theirs, the source's as wide as its widest entry
-- when a plan column follows; a fixed gap between them, a column no line has takes no room. A plan cell that would make its line
-- wider than FM.TIP_FIT_MAX goes on in lines that start at the plan column (FRV-343: a sticky window cut it with "...", the hover
-- tooltip grew with it). A line: { depth, icon, name, have (nil: no such column), price, src (nil), plan (its parts, nil), notes }
function FM.TipMaterialColumns(tt, lines)
    local width = FM.TipTextWidth
    local w = { name = 0, have = 0, price = 0, src = 0 }
    local function Of(l, id) return width(l[id] or "") + (id == "name" and l.depth * INDENT or 0) end
    for _, l in ipairs(lines) do
        for id, max in pairs(w) do w[id] = math_max(max, Of(l, id)) end
    end
    local first = lines[1] or {}
    local planX = ICON + ICON_GAP + w.name + GAP + (first.have and w.have + GAP or 0) + w.price + GAP + (first.src and w.src + GAP or 0)
    for _, l in ipairs(lines) do
        local icon = l.icon and ("|T" .. l.icon .. ":" .. ICON .. ":" .. ICON .. "|t") or Pad(ICON)
        local text = Pad(l.depth * INDENT) .. icon .. Pad(ICON_GAP) .. l.name
        local gap = w.name - Of(l, "name") + GAP -- up to the next cell
        if l.have then
            text = text .. Pad(gap + w.have - Of(l, "have")) .. l.have
            gap = GAP
        end
        text, gap = text .. Pad(gap + w.price - Of(l, "price")) .. l.price, GAP
        if l.src then
            text = text .. Pad(gap) .. l.src
            gap = w.src - Of(l, "src") + GAP
        end
        local more = {}
        if l.plan and l.plan[1] then
            more = PlanLines(l.plan, (FM.TIP_FIT_MAX or 720) - planX)
            text = text .. Pad(gap) .. table.remove(more, 1)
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

-- The notes below the materials about the vendors that sell some of them: Add(material, atVendor = it is priced or bought there),
-- then Write(): the first price seen by another character (FRV-409, with the material's name) and your Legacy perk Bartering
-- (FRV-411), one line of each for the section. extended: off, none; barterShown: the tooltip wrote the Bartering line above
function FM.TipVendorPrices(tt, extended, barterShown)
    local notes, rep, barter = {}, nil, nil
    function notes.Add(m, atVendor)
        if not (extended and atVendor and FM.VendorPriceNotes) or (rep and (barter or barterShown)) then return end
        local _, offer = FM.VendorUnit(m.key, false)
        local r, b = FM.VendorPriceNotes(offer)
        if r and not rep then rep = Name(m.key) .. ": " .. r end
        barter = barter or b
    end
    function notes.Write()
        if rep then Note(tt, rep) end
        if barter and not barterShown then Note(tt, barter) end
    end
    return notes
end

-- Materials per craft on Craft and Learn: one line each, and under one that is crafted (its route for the row's crafts) its own
-- materials, counted for all units of the line above, priced per unit like every line. A pick's: FM.TipPickMaterials
-- (ui/PickTips.lua). barterShown: the tooltip's Learn section above already wrote the Bartering line, so this one leaves it out
-- (FRV-452)
function FM.TipMaterials(tt, row, pick, barterShown)
    if pick and pick.mats then return FM.TipPickMaterials(tt, row, pick) end
    -- Extended Materials tooltip (FRV-546): off, no grey notes under the lines and no vendor price notes
    local view = FM.TipView(tt)
    local extended = not view or view.materialNotes
    FM.TipSection(tt, "materials")
    -- row.batch: as many as the budget pays for (FRV-1143)
    local runs = row.batch or FM.TRADE.BATCH
    Header(tt, string_format("Materials per craft (priced for %s %s)", Count(runs), runs == 1 and "craft" or "crafts"))
    local lines, vendors = {}, FM.TipVendorPrices(tt, extended, barterShown)
    local function Add(m, n, depth)
        lines[#lines + 1] = Cells(m, n, depth, extended, row.craft and row.craft.other and row.craft.char or nil)
        local buy = m.src == "craft" and m.buy or m
        vendors.Add(m, buy and (buy.src == "vendor" or buy.atVendor))
    end
    for _, m in ipairs(row.parts or {}) do
        Add(m, m.n or 1, 0)
        for _, sub in ipairs(m.src == "craft" and m.parts or {}) do Add(sub, (sub.n or 1) * (m.n or 1) / (m.makes or 1), 1) end
    end
    FM.TipMaterialColumns(tt, lines)
    vendors.Write()
end

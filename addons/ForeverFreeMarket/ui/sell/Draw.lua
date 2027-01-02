local _, FM = ...

-- How Selling's listings panel and its bar are drawn from the selected row (UpdatePanel, UpdateBar)
-- (what the files of ui/sell/ share: the first of these, Rows.lua)

local type = type
local ipairs = ipairs
local tostring = tostring
local tonumber = tonumber
local math_max = math.max

local SP = FM.SellParts
local GREY, RED, GREEN, ORANGE, SINGLE_FLOOR, BID_LINE_X, S, IsNumber = SP.GREY, SP.RED, SP.GREEN, SP.ORANGE, SP.SINGLE_FLOOR, SP.BID_LINE_X, SP.S, SP.IsNumber
local Money, QualityName, Holdings, Location, Kind, AskedSince, RowOf = SP.Money, SP.QualityName, SP.Holdings, SP.Location, SP.Kind, SP.AskedSince, SP.RowOf
local TakesBid, FillForm, PriceAge, PostState, BarNumbers, WHITE = SP.TakesBid, SP.FillForm, SP.PriceAge, SP.PostState, SP.BarNumbers, SP.WHITE

local WORD_SHOWN = 3 -- seconds the bar tells why a click did nothing

---------------------------------------------------------------- the listings panel (FRV-734)

-- The lines a click sets the bar's price from: 1c under another's, yours at its own price (line.state, FM.BuyListingLines)
local SETS_PRICE = { buy = true, level = true, old = true, own = true }

-- What a click on a line makes the price: 1c under it, never under what one unit may ask; nil for a line that takes none
local function PriceUnder(row, line)
    if not SETS_PRICE[line.state] then return nil end
    if line.state == "own" then return line.unit end
    return math_max((Kind(row.key, Location(row.id)) or row.kind) == "i" and SINGLE_FLOOR or 1, line.unit - 1)
end

-- The listings of a row, cheapest first (FM.BuyListingLines; your cheapest marked best), with what the panel says of them:
-- second value { at = the search's time (nil: the snapshot's), p = what they were read from, seen = a variant's snapshot
-- prices }
function FM.SellListings(row)
    local from = { at = row.at, p = row.p }
    local bonus
    if row.variants then
        -- the listings of that variant alone, as its price is made of them (FM.VariantPrice)
        bonus = row.bonus or "?"
        from.p = row.at and FM.LiveAnswer(row.key, row.bonus, AskedSince(row.key)) or nil
        if not row.at then
            from.seen = {}
            for _, unit in ipairs(FM.BuySnapshotPrices(row)) do
                -- (one under the part a search sent is gone, FM.VariantPrice)
                if row.cheapest and unit >= row.cheapest then from.seen[#from.seen + 1] = unit end
            end
        end
    end
    if row.at then from.p, from.old = FM.PurchaseView(row.key, from.p), FM.ListingsOld(row.key, row.bonus, from.p) end
    local lines = FM.BuyListingLines(from.p, nil, bonus, row.at ~= nil, from.seen)
    for _, line in ipairs(lines) do
        if line.state == "own" then
            line.best = true
            break
        end
    end
    return lines, from
end

-- Where a price stands among those lines: the line under the list, "" while nothing is known or no price is set
function FM.SellStanding(row, lines, from, price)
    if not (IsNumber(price) and price > 0) or not (from.p or from.seen) then return "" end
    if not from.at and not lines[1] then return "" end -- (the panel: not seen on the AH yet)
    local cheaper, same, counted, mine = 0, 0, true, false
    for _, line in ipairs(lines) do
        if line.state == "own" then
            mine = mine or line.unit < price
        elseif not line.ghost and line.state ~= "others" and line.unit <= price then
            if line.qty < 1 then counted = false end -- (a variant's snapshot prices come without a count)
            local n = math_max(1, line.qty)
            if line.unit < price then cheaper = cheaper + n else same = same + n end
        end
    end
    -- the first batch of a long list tells what is listed up to its last price only
    local upTo = from.at and from.p and from.p.partial and (from.p.upTo or 0) or nil
    local open = upTo ~= nil and price > upTo
    local what = row.kind == "i" and "auction" or "unit"
    local function Units(n) return FM.FormatCount(n) .. " " .. what .. (n == 1 and "" or "s") .. " of others" end
    if cheaper > 0 then
        if not counted then return "Others list cheaper than your price" end
        return (open and "At least " or "") .. Units(cheaper) .. (cheaper == 1 and " is" or " are") .. " cheaper than your price"
    end
    if open then return "The AH sent only the cheapest part of its list" end
    if same > 0 then return counted and ("None cheaper, " .. Units(same) .. " at your price") or "None cheaper, others at your price" end
    if row.variants and IsNumber(row.p.unread) and row.p.unread > 0 then return "The cheapest of those whose variant is known" end
    if mine then return "Only your own auctions are cheaper" end
    return "Yours would be the cheapest"
end

local function UpdatePanel(row, form)
    local panel = S.panel
    if not (panel and panel:IsShown()) then return end
    if not row then
        panel.foot:SetText("")
        FM.ListingsShow(panel, { heads = { "Price", "Units", "Total units" }, lines = {}, sig = "none",
            empty = "Select a row: its listings show here, cheapest first. A click on one sets your price." })
        return
    end
    local lines, from = FM.SellListings(row)
    local item, listed, yours = false, 0, 0
    for _, line in ipairs(lines) do
        if type(line.link) == "string" then item = true end
        line.name = QualityName(row.key, row.name) -- (in place of a link whose name is not loaded)
        if line.state == "own" then yours = yours + line.qty end
        if not line.ghost and line.state ~= "others" then listed = listed + line.qty end
    end
    local info, empty
    if from.at then
        info = FM.CheckedText(from.at, from.old) .. "  ·  " .. FM.FormatCount(listed)
            .. (from.p and from.p.partial and "+" or "") .. " listed" .. (yours > 0 and (", " .. FM.FormatCount(yours) .. " yours") or "")
        empty = row.p.short and "The AH sent only the cheapest part of a long list, without this variant." or "None listed."
    else
        local last = FM.HouseGear(row.key)
        info = lines[1] and last and last.t and ("Snapshot of " .. FM.FormatAge(FM.Now() - last.t) .. " ago  ·  not checked live")
            or "Not seen on the AH yet"
        empty = "No listings seen yet."
    end
    if lines[1] then empty = nil end
    FM.ListingsShow(panel, { key = row.key, name = QualityName(row.key, row.name), info = info, lines = lines, empty = empty, old = from.old,
        heads = item and { "Auction", "Buyout", "Time left" } or { "Price", "Units", "Total units" },
        sig = table.concat({ row.id, tostring(from.at), tostring(from.p), #lines, table.concat(from.seen or {}, ",") }, ":") })
    local standing = FM.SellStanding(row, lines, from, form.price)
    if FM.SellRemoved(row.key) then -- (opened by a right-click in your bags, FRV-1342)
        panel.foot:SetText(ORANGE .. "On your ignored list of Selling|r" .. (standing ~= "" and GREY .. "  ·  " .. standing .. "|r" or ""))
        return
    end
    panel.foot:SetText(standing == "Yours would be the cheapest" and (GREEN .. standing .. "|r") or (GREY .. standing .. "|r"))
end

local function UpdateBar()
    local bar = S.bar
    if not (bar and bar:IsVisible()) then return FM.SellAskDrop() end
    Holdings() -- (the selected row's id follows a new reading of the bags)
    local id = S.selected
    local row = RowOf(id)
    local form = row and FillForm(row) or nil
    bar.title:SetText(row and QualityName(row.key, row.name) or (GREY .. "No row selected|r"))
    local deposit, get, profit
    local takesBid = false
    if form then
        -- (a box with the cursor keeps what you type only while the form holds it: another row or a stack that shrank shows
        -- the units Post would take)
        if not (bar.units:HasFocus() and (tonumber(bar.units:GetText()) or 0) == form.units) then
            bar.units:SetText(tostring(form.units or ""))
        end
        local money = FM.MoneyInput
        -- (a box with the cursor keeps what you type; the default price shows there too, it is what Post would ask)
        if money and not (form.priceSet and money.Focused(bar.price)) and money.Read(bar.price) ~= (form.price or 0) then
            money.Write(bar.price, form.price or 0)
        end
        local loc = Location(id)
        local itemKind = Kind(row.key, loc) or row.kind
        deposit, get, profit = BarNumbers(form, itemKind, loc)
        takesBid = TakesBid(itemKind) and money ~= nil
        -- (what you type is the form's at once; an empty box is no bid, a typed 0 one that is refused)
        if takesBid and (money.Read(bar.bid) ~= (form.bid or 0) or not form.bid and not money.Empty(bar.bid)) then
            money.Write(bar.bid, form.bid or 0)
        end
    else
        bar.units:SetText("")
    end
    bar.deposit:SetText(Money(deposit))
    bar.get:SetText(Money(get))
    bar.profit:SetText(Money(profit, profit and (profit < 0 and RED or GREEN) or nil))
    -- locked while a post waits for its Confirm: Confirm posts exactly what was shown (review round 1). A locked box has no
    -- cursor and is grey: it looks locked (FRV-963)
    local open = form ~= nil and not S.confirm
    if not open then
        bar.units:ClearFocus()
        for _, money in ipairs({ bar.price, bar.bid }) do
            for _, box in ipairs(FM.MoneyInput and FM.MoneyInput.Boxes(money) or {}) do box:ClearFocus() end
        end
    end
    for _, w in ipairs({ bar.units, bar.max, bar.length }) do w:SetEnabled(open) end
    bar.units:SetAlpha(open and 1 or 0.45)
    if FM.MoneyInput then FM.MoneyInput.Enabled(bar.price, open) end
    bar.bidLabel:SetShown(takesBid)
    bar.bid:SetShown(takesBid)
    if takesBid then FM.MoneyInput.Enabled(bar.bid, open) end
    local lineX = takesBid and BID_LINE_X or 4 -- (right of the Bid box)
    bar.line:SetPoint("LEFT", bar, "TOPLEFT", lineX, -33)
    FM.MenuFollow(bar.length)
    local kind, label, why, color, doubt = PostState()
    FM.SellAskFollow(kind, why, doubt)
    S.shown = form and (kind == "post" or kind == "armed" or kind == "check") and { id = id, price = form.price, duration = form.duration } or nil
    UpdatePanel(row, form)
    bar.post:SetText(label)
    bar.post:SetEnabled(kind ~= "off")
    local was = S.doubt
    S.doubt = doubt
    if (was and was.tip) ~= (doubt and doubt.tip) then FM.TableTipAgain(bar.post) end -- (the mouse may rest on it since the last post)
    -- what a post did, else why the button is as it is; with the boxes locked by a Confirm that one
    if S.word and GetTime() - S.word.at >= WORD_SHOWN then S.word = nil end
    local several = not S.confirm and FM.PostingSeveral() and FM.SellPostPause() -- (Post waits for it: why and how long)
    local note = not (S.word or several) and FM.SellNoteShown(S.confirm ~= nil)
    local text
    if S.word then
        text, color = S.word.text, S.word.color or ORANGE -- (your click just now: before what an earlier one did)
    elseif several then
        text, color = several, WHITE
    elseif note then
        text, color = note.text, note.color
    else
        local old = form and not why and PriceAge(form)
        text = why or old and (form.at and "Price checked " or "Price of the last scan, ") .. old .. " ago." or ""
    end
    FM.LargerText(bar.line, FM.InColor(color or GREY, text), bar.lineEnd - lineX)
    FM.RecordSaid("sell.button", label)
    FM.RecordSaid("sell", text)
end
FM.SellUpdateBar = UpdateBar

-- Handed on to the files after this one
SP.PriceUnder, SP.UpdateBar, SP.SETS_PRICE = PriceUnder, UpdateBar, SETS_PRICE

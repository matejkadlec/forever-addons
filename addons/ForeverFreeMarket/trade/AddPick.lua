local _, FM = ...

-- The numbers of the row menu's two dialogs (ui/AddPick.lua): "Add item to Picks..." (FRV-381, a set pick with your max
-- prices) and "Snipe materials..." / "Snipe this item..." (FRV-382, the sniper's targets for n items), and of the click that
-- snipes a craft's materials (FRV-1233, FM.SnipeMaterials). No frames here: the preview of the pick comes from
-- trade/calc/Light.lua's FM.PickPreview, these functions read it

local type = type
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format

-- What a row is added to Picks as (FRV-381): "craft" (a recipe you know), "learn" (one to learn first), "flip" (an AH
-- flip), "vendor" (a vendor flip, FRV-327), or nil (none of them: Farm, Upgrades, Sell, Auctions, an Items row without
-- a craft or flip use). tab, row: the row's source as ui/table/Tooltips.lua's RowSource gives it (an Items row: the
-- item's best use)
function FM.AddPickFrom(tab, row)
    if type(tab) ~= "table" or type(row) ~= "table" or type(row.key) ~= "string" then return nil end
    if tab.crafts or tab.learn then
        if type(row.craft) ~= "table" then return nil end
        return row.learned == false and "learn" or "craft"
    end
    if tab.id == "flips" then return row.kind == "vendor" and "vendor" or "flip" end
    return nil
end

-- Whether you can craft an item now (FRV-712, "Only switch to materials if craftable"): this character knows the recipe,
-- which asks for no skill any more, and each station it needs is learned or held (have), or a bought one could be placed
-- (gap 0: the skill it asks for is reached, or not known yet). Not whether one is for sale at the moment
function FM.ClickCraftable(craft)
    if type(craft) ~= "table" or not craft.learned or FM.CraftOtherChar(craft) then return false end
    for _, station in ipairs(FM.CraftStations(craft)) do
        if not station.have and station.gap ~= 0 then return false end
    end
    return true
end

-- Whether "Add item to sniper" snipes an item's craft materials instead of the item (FRV-712). craft: its recipe, nil
-- without one; settings: "Add craft materials to sniper instead" and "Only switch to materials if craftable"
function FM.ClickSnipesMaterials(craft, settings)
    if not craft or settings.clickSnipeMaterials == false then return false end
    return settings.clickSnipeCraftable == false or FM.ClickCraftable(craft)
end

-- The material lines of a preview (FM.PickPreview's result): a craft's materials in the recipe's order, under a material
-- the plan crafts its own materials (depth 1), each item once; a flip its item bought on the AH; a vendor resell its
-- item at the vendor. Each line: { key, depth, need = the units the plan uses (what you hold, then what it buys), held =
-- the units of yours it uses (bags, bank, mail, other characters), ah = units it buys on the AH, top = their "up to",
-- short = those not listed at or under your max price now, vendor = units at a vendor, vendorUnit, craft = units it
-- crafts, own = all you hold of it, flip = true for a flip's item }. Last its crafting stations (FRV-740, trade/Stations.lua):
-- station = true, text = its line without the name, color; one it buys has ah = 1 and its price as top, sniped = true while
-- the sniper has one to buy already, paused = true when it is paused there. Under one it crafts its materials (FRV-1064,
-- FM.StationMats): station and mat = true, missing = the units to buy; one the item's crafts take too is no line of its own,
-- its own line has more = the units missing for the station, moreOf = all of them it takes, moreFor = its name, camps = {
-- { camp, units, top, cap } } per station. camp: the station for the sniper (FM.StationTrace); cap: the most a price
-- threshold may raise its top to (FM.StationMats)
function FM.AddPickLines(preview)
    local lines = {}
    local pick = type(preview) == "table" and preview.pick
    if type(pick) ~= "table" then return lines end
    local row = type(preview.row) == "table" and preview.row or {}
    if pick.kind == "flip" then
        local trial = type(pick.trial) == "table" and pick.trial or {}
        local ah = trial.used and tonumber(trial.used[pick.key]) or 0
        lines[1] = { key = pick.key, depth = 0, need = ah, held = 0, ah = ah, top = trial.top and trial.top[pick.key],
            flip = true }
        return lines
    end
    if pick.kind == "vendor" then
        local units = math_max(0, (tonumber(pick.listUnits) or 0) - (tonumber(pick.held) or 0))
        lines[1] = { key = pick.key, depth = 0, need = units, held = 0, ah = 0, vendor = units, vendorUnit = row.vendorUnit }
        return lines
    end
    local mats = type(pick.mats) == "table" and pick.mats or {}
    local seen = {}
    local function add(key, depth)
        if type(key) ~= "string" or seen[key] then return end
        local e = mats[key] or {}
        local held = (tonumber(e.stock) or 0) + (tonumber(e.mail) or 0) + (tonumber(e.chars) or 0)
        local ah, vendor = tonumber(e.ah) or 0, tonumber(e.vendor) or 0
        seen[key] = { key = key, depth = depth, need = held + ah + vendor, held = held, ah = ah, top = e.top,
            short = e.short, vendor = vendor, vendorUnit = e.vendorUnit, craft = e.craft, own = e.own }
        lines[#lines + 1] = seen[key]
    end
    for _, part in ipairs(type(row.parts) == "table" and row.parts or {}) do
        add(part.key, 0)
        local craft = part.src == "craft" and part or part.craftAlt
        local e = mats[part.key]
        if e and (tonumber(e.craft) or 0) > 0 and type(craft) == "table" and type(craft.parts) == "table" then
            for _, sub in ipairs(craft.parts) do add(sub.key, 1) end
        end
    end
    for _, s in ipairs(type(pick.stations) == "table" and pick.stations or {}) do
        local _, color, text = FM.PickStationText(pick, s)
        local buys = s.how == "buy" and FM.StationToBuy(pick, s) or 0
        local sniped, paused = false, false
        if buys > 0 then sniped, paused = FM.StationElsewhere(pick, s.key, true, true) end
        lines[#lines + 1] = { key = s.key, depth = 0, need = 1, held = 0, ah = buys, top = buys > 0 and s.price or nil, vendor = 0,
            station = true, sniped = sniped or nil, paused = paused or nil, text = text, color = color }
        local made = FM.StationMats(pick, s)
        if made then sniped, paused = FM.StationElsewhere(pick, s.key, true, true) end
        for _, m in ipairs(made or {}) do
            local left = (m.craft or m.vendor) and 0 or m.left
            local own = seen[m.key]
            if own then
                own.more, own.moreOf = (own.more or 0) + (sniped and 0 or left), (own.moreOf or 0) + m.need
                own.moreFor, own.camps = s.name, own.camps or {}
                own.camps[#own.camps + 1] = { camp = FM.StationTrace(s.key, pick), units = sniped and 0 or left, top = m.top, cap = m.cap }
            else
                local note, tint = FM.StationMatText(m)
                seen[m.key] = { key = m.key, depth = m.depth, need = m.need, held = m.have, ah = left, top = m.top, vendor = 0, station = true,
                    mat = true, missing = left, sniped = left > 0 and sniped or nil, paused = paused or nil, text = note, color = tint,
                    camp = FM.StationTrace(s.key, pick), cap = m.cap }
                lines[#lines + 1] = seen[m.key]
            end
        end
    end
    return lines
end

-- The dialog's live line (FRV-381): the gold the pick needs (its purchases, a recipe's price, the tools it buys), its
-- profit per item (unitProfit: a craft's at the price a unit counts at, a flip's expected) and that in % of what an item
-- costs; bad when the profit is 0 or less (the line is red)
function FM.AddPickSummary(pick)
    if type(pick) ~= "table" then return nil end
    local unit, cost = tonumber(pick.unitProfit) or 0, tonumber(pick.unitCost) or 0
    return { gold = math_max(0, tonumber(pick.invest) or 0), unit = unit, pct = cost > 0 and unit / cost * 100 or nil,
        expected = tonumber(pick.expected) or 0, made = tonumber(pick.amount) or tonumber(pick.made), bad = unit <= 0 }
end

-- "Snipe materials..." (FRV-382): what the sniper gets for the lines of a preview (FM.AddPickLines): each material the
-- plan buys on the AH, with the units still missing (what the plan uses less what you hold in your bags, bank and mail,
-- heldOf(key); a flip's item: every unit it buys, what you hold goes with them) at its "up to" price. A material sold
-- per auction (auctioned(key)) is listed but never sent. Returns { list = { { key, depth, need, have, missing, price,
-- auction } }, buys = { { key, price, units, camp, cap } } (the sniper's, FM.SnipeFromPlan; camp: those for a crafting station,
-- a purchase of their own, FRV-1064, with their cap), gold = what the missing units cost at most, auction = true when some are sold per
-- auction, vendor = true when it still needs units from a vendor }; an entry's flip: a flip's item
function FM.SnipeNeeds(lines, heldOf, auctioned)
    local out = { list = {}, buys = {}, gold = 0 }
    for _, l in ipairs(type(lines) == "table" and lines or {}) do
        if (tonumber(l.vendor) or 0) > 0 then out.vendor = true end
        local more = l.more or 0 -- for the crafting station (FRV-1064)
        local top = tonumber(l.top) or 0
        for _, c in ipairs(more > 0 and l.camps or {}) do top = math_max(top, c.units > 0 and tonumber(c.top) or 0) end
        if (tonumber(l.ah) or 0) + more > 0 and top >= 1 then
            local need = math_max(0, math_floor(tonumber(l.need) or 0))
            local have = l.mat and l.held or l.flip and 0 or math_max(0, math_floor(tonumber(heldOf and heldOf(l.key)) or 0))
            local own = l.flip and math_floor(l.ah) or l.sniped and 0 or l.missing or math_max(0, need - have)
            local missing = own + more
            local price = math_floor(top)
            need = need + (more > 0 and l.moreOf or 0)
            local auction = auctioned and auctioned(l.key) and true or nil
            out.list[#out.list + 1] = { key = l.key, depth = l.depth or 0, need = need, have = have, missing = missing,
                price = price, auction = auction, flip = l.flip, sniped = l.sniped and more < 1 or nil, paused = l.paused, mat = l.mat }
            if l.sniped then out.sniped, out.paused = true, l.paused end
            if auction then
                out.auction = true
            else
                local function Buy(units, max, camp, cap)
                    if units < 1 then return end
                    out.buys[#out.buys + 1] = { key = l.key, price = math_floor(max), units = units, camp = camp, cap = cap }
                    out.gold = out.gold + units * math_floor(max)
                end
                Buy(own, tonumber(l.top) or top, l.camp, l.cap)
                for _, c in ipairs(more > 0 and l.camps or {}) do Buy(c.units, tonumber(c.top) or top, c.camp, c.cap) end
            end
        end
    end
    return out
end

-- Whether "Snipe materials..." may send (FRV-382): true, or false and why its Confirm is greyed: nothing left to buy
-- (every unit held, only items sold per auction, or the rest comes from a vendor), or what the missing units cost at most over the sniper's budget
-- left today (left: FM.SnipeBudgetLeft; nil: not known, no limit checked)
function FM.SnipeCheck(needs, left)
    if type(needs) ~= "table" or not (needs.buys and needs.buys[1]) then
        if needs and needs.auction then return false, "nothing to snipe: what is missing is sold per auction" end
        if needs and needs.sniped then return false, "nothing left to buy: " .. FM.StationSnipedText(needs.paused) end
        if needs and needs.vendor then
            return false, "nothing to buy at the AH: what it needs comes from a vendor or your bags"
        end
        return false, "nothing left to buy: you hold every unit it needs"
    end
    left = tonumber(left)
    if left and needs.gold > left then
        return false, string_format("needs %s, over the sniper's budget left today (%s)", FM.FormatMoney(needs.gold),
            FM.FormatMoney(math_max(0, left)))
    end
    return true
end

---------------------------------------------------------------- the materials for n items to the sniper (FRV-382, FRV-1233)

-- The units of an item in your bags, bank and mail (not on your other characters: they are not here to craft with)
local function HeldHere(key)
    local all = FM.Owned and FM.Owned(key) or 0
    local mail = FM.InMail and FM.InMail(key) or 0
    return (tonumber(all) or 0) + (tonumber(mail) or 0)
end

local function Auctioned(key)
    return FM.SnipeKind ~= nil and FM.SnipeKind(key) == "item"
end

-- What the sniper gets for a preview (FM.PickPreview) as of now, FM.SnipeNeeds' table. tabId: the tab a row was clicked on,
-- whose price threshold comes on top (FRV-558, FM.SnipeThrTargets); nil ("Snipe materials...") sends the prices as they are
function FM.SnipeNeedsOf(preview, tabId)
    local needs = FM.SnipeNeeds(FM.AddPickLines(preview), HeldHere, Auctioned)
    if tabId then
        FM.SnipeThrTargets(needs.buys, tabId)
        needs.gold = 0
        for _, b in ipairs(needs.buys) do needs.gold = needs.gold + b.units * b.price end
    end
    return needs
end

-- FM.SnipeCheck with the sniper as it is now: off, or its budget left today (the third value, nil: not known)
function FM.SnipeReady(needs)
    local left = FM.SnipeBudgetLeft and FM.SnipeBudgetLeft() or nil
    if FM.SniperEnabled and not FM.SniperEnabled() then return false, "the sniper is off (settings panel)", left end
    local ok, why = FM.SnipeCheck(needs, left)
    return ok, why, left
end

-- Sends them (needs = FM.SnipeNeedsOf's): one chat line, for a craft with how many items it is for, one more when it can make
-- fewer than asked and one with what its crafting station needs from a vendor (FRV-1064); its pick of the plan, when it
-- is one, is accepted (FRV-626). mode: FM.SnipeFromPlan's. Returns true when the sniper took them
function FM.SnipeSend(key, preview, needs, mode)
    local buys, pick = needs.buys, preview.pick
    local name = FM.GetName(key) or key
    local asked, made = tonumber(preview.n), nil
    if asked and pick.kind ~= "flip" and pick.kind ~= "vendor" then
        made = math_min(asked, tonumber(pick.amount) or tonumber(pick.made) or asked)
    end
    if not (buys[1] and FM.SnipeFromPlan(name, buys, buys[1].key, mode, nil, made)) then return false end
    if made and made < asked and pick.amountNote then
        FM.Print(string_format("Only %s of %s %s: %s.", FM.FormatCount(made), FM.FormatCount(asked), name, pick.amountNote))
    end
    local vendor = FM.StationVendorText(pick):match("vendor: (.+)$")
    if vendor then FM.Print(name .. " also needs from a vendor: " .. vendor .. ".") end
    if FM.AcceptPick then FM.AcceptPick(key) end
    return true
end

-- The number typed after a Shift+click on a craft's row (FRV-1233, ui/sniper/Amount.lua): the materials for n items, what
-- "Snipe materials..." sends for that number, at the price threshold of the tab clicked. from: FM.AddPickFrom's; mode: "add"
-- or "restart". Returns true, or false and the line that says why nothing was sent
function FM.SnipeMaterials(key, from, n, mode, tabId)
    local preview, why = FM.PickPreview(key, from, n)
    if not preview then return false, "No pick: " .. tostring(why or "it is no pick now") end
    local needs = FM.SnipeNeedsOf(preview, tabId)
    local ok, notWhy = FM.SnipeReady(needs)
    if not ok then return false, "Can't snipe: " .. tostring(notWhy) end
    if not FM.SnipeSend(key, preview, needs, mode) then return false, "Nothing was added: the chat says why" end
    return true
end

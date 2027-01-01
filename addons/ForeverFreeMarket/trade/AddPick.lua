local _, FM = ...

-- The numbers of the row menu's two dialogs (ui/AddPick.lua): "Add item to Picks..." (FRV-381, a set pick with your max
-- prices) and "Snipe materials..." / "Snipe this item..." (FRV-382, the sniper's targets for n items), and of the click that
-- snipes a craft's materials (FRV-1233, FM.SnipeMaterials). No frames here: the preview of the pick comes from
-- trade/calc/Light.lua's FM.PickPreview, these functions read it

local type = type
local pairs = pairs
local ipairs = ipairs
local next = next
local tonumber = tonumber
local tostring = tostring
local table_concat = table.concat
local table_remove = table.remove
local math_ceil = math.ceil
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format

local ORANGE = FM.COLOR.ORANGE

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
        lines[1] = { key = pick.key, depth = 0, need = units, held = 0, ah = 0, vendor = units, vendorUnit = row.vendorUnit,
            resell = true }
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
            -- (shop: what it still needs of it from a vendor, which the sniper may buy, FRV-1319; shopSniped: it buys the station)
            local shop = m.vendor and not m.craft and m.left > 0 and m.left or nil
            local own = seen[m.key]
            if own then
                own.more, own.moreOf = (own.more or 0) + (sniped and 0 or left), (own.moreOf or 0) + m.need
                own.moreFor, own.camps = s.name, own.camps or {}
                own.camps[#own.camps + 1] = { camp = FM.StationTrace(s.key, pick), units = sniped and 0 or left, top = m.top, cap = m.cap,
                    shop = shop, shopSniped = shop and sniped or nil }
            else
                local note, tint = FM.StationMatText(m)
                seen[m.key] = { key = m.key, depth = m.depth, need = m.need, held = m.have, ah = left, top = m.top, vendor = 0, station = true,
                    mat = true, missing = left, sniped = left > 0 and sniped or nil, paused = paused or nil, text = note, color = tint,
                    camp = FM.StationTrace(s.key, pick), cap = m.cap, shop = shop, shopSniped = shop and sniped or nil }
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
-- auction, vendor = true when it still needs units from a vendor that the sniper does not get }; an entry's flip: a flip's item.
-- shopOf(key) (FM.VendorSnipePrice): what the sniper pays at most for an item a vendor sells, and the vendor's price; nil: it does
-- not buy it. Those units are purchases of their own (shop, FRV-1319), an entry's shop = { units, price, unit }
function FM.SnipeNeeds(lines, heldOf, auctioned, shopOf)
    local out = { list = {}, buys = {}, gold = 0 }
    for _, l in ipairs(type(lines) == "table" and lines or {}) do
        local most, unit
        if shopOf and not l.resell then most, unit = shopOf(l.key) end
        local vendor, shops = tonumber(l.vendor) or 0, {} -- shops: the crafting stations' units of it from a vendor
        if (l.shop or 0) > 0 then shops[1] = { units = l.shop, camp = l.camp, sniped = l.shopSniped } end
        for _, c in ipairs(l.camps or {}) do
            if (c.shop or 0) > 0 then shops[#shops + 1] = { units = c.shop, camp = c.camp, sniped = c.shopSniped } end
        end
        if not most and (vendor > 0 or shops[1]) then out.vendor = true end
        local buysShop = most and (vendor > 0 or shops[1] ~= nil)
        local more = l.more or 0 -- for the crafting station (FRV-1064)
        local top = tonumber(l.top) or 0
        for _, c in ipairs(more > 0 and l.camps or {}) do top = math_max(top, c.units > 0 and tonumber(c.top) or 0) end
        local atAH = (tonumber(l.ah) or 0) + more > 0 and top >= 1
        if atAH or buysShop then
            local need = math_max(0, math_floor(tonumber(l.need) or 0))
            local have = l.mat and l.held or l.flip and 0 or math_max(0, math_floor(tonumber(heldOf and heldOf(l.key)) or 0))
            local own = l.flip and math_floor(l.ah) or l.sniped and 0 or l.missing or math_max(0, need - have)
            -- what of it the sniper buys in a vendor's place: the units the plan buys there, then the stations'
            local shop = buysShop and vendor > 0 and ((tonumber(l.ah) or 0) > 0 and math_min(vendor, own) or own) or 0
            own = own - shop
            local shopAll = shop
            for _, c in ipairs(buysShop and shops or {}) do shopAll = shopAll + (c.sniped and 0 or c.units) end
            local missing = own + more + shopAll
            local price = atAH and math_floor(top) or most
            need = need + ((more > 0 or buysShop and shops[1]) and l.moreOf or 0)
            local auction = auctioned and auctioned(l.key) and true or nil
            out.list[#out.list + 1] = { shop = shopAll > 0 and { units = shopAll, price = most, unit = unit } or nil,
                atAH = atAH or nil, key = l.key, depth = l.depth or 0, need = need, have = have, missing = missing,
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
                local function BuyShop(units, id, camp)
                    if units < 1 then return end
                    out.buys[#out.buys + 1] = { key = l.key, price = most, units = units, camp = camp, shop = id }
                    out.gold = out.gold + units * most
                end
                if shop > 0 then BuyShop(shop, FM.ShopTrace()) end
                for _, c in ipairs(buysShop and shops or {}) do BuyShop(c.sniped and 0 or c.units, c.camp, c.camp) end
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

---------------------------------------------------------------- what earlier clicks took of your units (FRV-1305)

-- Two stretches of a Level up route, or two crafts, that share a material are sent one after the other: the units you hold
-- are the first one's, the second buys its own. r.snipeHeld[character] = the sends of the last day, oldest first: { k = the
-- item, n = how many, t = when, c = whose recipe (nil: this character's), m = { [material] = the units it takes }, w = what
-- it crafts itself on the way: { [material] = { n = units, y = one craft's, u = the units the items take, with those you held or
-- buy, m = { [its material] = units } } }, or nil }
local SENT_SECS = 24 * 3600

local function Sends(make)
    local r = FM.R()
    if type(r) ~= "table" then return nil end
    local me = FM.PlayerName()
    if type(r.snipeHeld) ~= "table" then
        if not make then return nil end
        r.snipeHeld = {}
    end
    if make and type(r.snipeHeld[me]) ~= "table" then r.snipeHeld[me] = {} end
    local list = r.snipeHeld[me]
    if type(list) ~= "table" then return nil end
    local now = FM.Now()
    for i = #list, 1, -1 do
        local e = list[i]
        local ok = type(e) == "table" and type(e.k) == "string" and type(e.m) == "table" and (tonumber(e.n) or 0) >= 1 and tonumber(e.t)
        if not ok or now - e.t > SENT_SECS or next(e.m) == nil then table_remove(list, i) end
    end
    return list
end

-- The units of each item earlier sends still need: { [key] = units }, nil for none. What was crafted of an item since takes
-- its materials with it, the oldest send first; so does a material crafted on the way, whose own materials are in it then
function FM.SentKept()
    local out, spare = nil, {}
    -- the part (0 to 1) of n units not crafted yet since the send e
    local function Left(e, key, n, sure)
        local who = key .. "@" .. tostring(e.c)
        local crafted = FM.CraftedSince and FM.CraftedSince(key, e.t, sure, nil, e.c) or 0
        if spare[who] then crafted = math_min(crafted, spare[who]) end
        local done = math_min(n, crafted)
        spare[who] = crafted - done
        return (n - done) / n
    end
    for _, e in ipairs(Sends() or {}) do
        local left, free = Left(e, e.k, e.n), {}
        for key, way in pairs(type(e.w) == "table" and e.w or {}) do
            -- its crafts still to do: those not done, at most as many as the items left take (whole crafts). Its materials go by
            -- them, not by the items made: those can be made of units you held (free is under 0 then)
            local takes = math_ceil((way.u or way.n) * left / way.y - 1e-6) * way.y / way.n
            local gone = left - math_min(takes, Left(e, key, way.n, way.y))
            for sub, units in pairs(way.m) do free[sub] = (free[sub] or 0) + units * gone end
        end
        for key, units in pairs(left > 0 and e.m or {}) do
            local n = math_ceil((tonumber(units) or 0) * left - (free[key] or 0) - 1e-6)
            if n > 0 then
                out = out or {}
                out[key] = (out[key] or 0) + n
            end
        end
    end
    return out
end

-- An item left the sniper with units still to buy: what it was sent for goes on without it
function FM.SentDrop(key)
    for _, e in ipairs(Sends() or {}) do e.m[key] = nil end
end

-- What the crafts of a preview take of each material, and what it crafts itself on the way (a send's w; nil for nothing):
-- without the units the last of those crafts makes beyond what is needed
local function Takes(preview)
    local pick, takes, ways = preview.pick, {}, nil
    local runs, mats = tonumber(pick.matRuns), type(pick.mats) == "table" and pick.mats or {}
    if not runs then return takes, nil end
    for _, part in ipairs(type(preview.row) == "table" and preview.row.parts or {}) do
        takes[part.key] = (takes[part.key] or 0) + (tonumber(part.n) or 1) * runs
        local craft = part.src == "craft" and part or part.craftAlt
        local units = mats[part.key] and tonumber(mats[part.key].craft) or 0
        if units > 0 and type(craft) == "table" and type(craft.parts) == "table" and not (ways and ways[part.key]) then
            local way = { n = units, y = math_max(1, tonumber(craft.sure or craft.makes) or 1), u = (tonumber(part.n) or 1) * runs, m = {} }
            for _, sub in ipairs(craft.parts) do
                local n = (tonumber(sub.n) or 1) * units / way.y
                way.m[sub.key] = (way.m[sub.key] or 0) + n
                takes[sub.key] = (takes[sub.key] or 0) + n
            end
            ways = ways or {}
            ways[part.key] = way
        end
    end
    return takes, ways
end

-- A send of n items: what its materials take (the units you hold, buy and craft). fresh: the counts start again, so earlier
-- sends no longer keep any of these. Returns its entry
local function KeepSent(key, preview, n, fresh)
    local mats = {}
    local takes, ways = Takes(preview)
    for _, l in ipairs(FM.AddPickLines(preview)) do
        local units = not l.station and not l.flip and (tonumber(l.need) or 0) + (tonumber(l.craft) or 0) or 0
        if takes[l.key] then units = math_min(units, math_ceil(takes[l.key] - 1e-6)) end
        if units > 0 then mats[l.key] = units end
    end
    if fresh then
        for k in pairs(mats) do FM.SentDrop(k) end
    end
    local list = Sends(true)
    if not list or next(mats) == nil or n < 1 then return nil end
    local craft = type(preview.row) == "table" and preview.row.craft
    local e = { k = key, n = n, t = FM.Now(), c = FM.CraftOtherChar(craft) and craft.char or nil, m = mats, w = ways }
    list[#list + 1] = e
    return e
end

-- A send taken back: the number typed in the same window takes the place of the one before
local function Unsend(entry)
    local list = Sends() or {}
    for i = #list, 1, -1 do
        if list[i] == entry then table_remove(list, i) end
    end
end

local function Auctioned(key)
    return FM.SnipeKind ~= nil and FM.SnipeKind(key) == "item"
end

-- What the sniper gets for a preview (FM.PickPreview) as of now, FM.SnipeNeeds' table. tabId: the tab a row was clicked on,
-- whose price threshold comes on top (FRV-558, FM.SnipeThrTargets); nil ("Snipe materials...") sends the prices as they are.
-- kept: the units earlier sends need (FM.SentKept), which are none of yours for this one; an entry's kept = those of them you hold
function FM.SnipeNeedsOf(preview, tabId, kept)
    kept = kept or {}
    local needs = FM.SnipeNeeds(FM.AddPickLines(preview), function(key)
        return math_max(0, HeldHere(key) - (kept[key] or 0))
    end, Auctioned, FM.VendorSnipePrice)
    for _, e in ipairs(needs.list) do
        local taken = not e.flip and not e.mat and math_min(HeldHere(e.key), kept[e.key] or 0) or 0
        e.kept = taken > 0 and taken or nil
    end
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

-- The items a preview of a craft makes of the number asked; nil for a flip or a vendor resell
local function MadeOf(preview)
    local pick, asked = preview.pick, tonumber(preview.n)
    if not asked or pick.kind == "flip" or pick.kind == "vendor" then return nil end
    return math_min(asked, tonumber(pick.amount) or tonumber(pick.made) or asked)
end

-- The materials of a preview that come from a vendor (FRV-1305), those of its crafting station last (FRV-1064): "160 Crystal
-- Vial, 3 Fine Thread"; nil for none. Without those the sniper buys (FRV-1319)
local function VendorText(preview)
    local parts = {}
    for _, l in ipairs(FM.AddPickLines(preview)) do
        if not l.station and preview.pick.kind ~= "vendor" and (tonumber(l.vendor) or 0) > 0 and not FM.VendorSnipePrice(l.key) then
            parts[#parts + 1] = FM.FormatCount(l.vendor) .. " " .. (FM.GetName(l.key) or l.key)
        end
    end
    parts[#parts + 1] = FM.StationVendorText(preview.pick, FM.VendorSnipePrice):match("vendor: (.+)$")
    return parts[1] and table_concat(parts, ", ") or nil
end

-- What speaks against a craft you ask for (FRV-1305): nothing of it stops your number, it is only said. loss: also what an item
-- loses at the prices now (the dialog has its own line of it). nil for nothing
function FM.AskedWarning(preview, loss)
    local pick, row = preview.pick, type(preview.row) == "table" and preview.row or {}
    if pick.kind == "flip" or pick.kind == "vendor" then return nil end
    local unit, bits = tonumber(pick.unitProfit) or 0, {}
    if loss and unit <= -1 then bits[1] = string_format("each one loses %s at the prices now", FM.FormatMoney(-unit)) end
    if row.sellSrc == "vendor" then
        bits[#bits + 1] = "the AH has no price for it, it counts at what a vendor pays"
    elseif (tonumber(row.sold12) or 1) < 1 then
        bits[#bits + 1] = "hardly anyone buys it"
    end
    return bits[1] and table_concat(bits, ", ") or nil
end

-- Sends them (needs = FM.SnipeNeedsOf's): one chat line, for a craft with how many items it is for, one more when it can make
-- fewer than asked, one with what it needs from a vendor, one with what speaks against it and one with what its recipe takes
-- while you have not learned it (FRV-1305); its pick of the plan, when it is one, is accepted (FRV-626). mode:
-- FM.SnipeFromPlan's. What you hold for it is kept from the next send. Returns true when the sniper took them
function FM.SnipeSend(key, preview, needs, mode)
    local buys, pick = needs.buys, preview.pick
    local name = FM.GetName(key) or key
    local asked, made = tonumber(preview.n), MadeOf(preview)
    if not (buys[1] and FM.SnipeFromPlan(name, buys, buys[1].key, mode, nil, made)) then return false end
    if made then KeepSent(key, preview, made, mode == "restart") end
    if made and made < asked and pick.amountNote then
        FM.Print(string_format("Only %s of %s %s: %s.", FM.FormatCount(made), FM.FormatCount(asked), name, pick.amountNote))
    end
    local kept = {}
    for _, e in ipairs(needs.list) do
        if e.kept then kept[#kept + 1] = FM.FormatCount(e.kept) .. " " .. (FM.GetName(e.key) or e.key) end
    end
    if kept[1] then FM.Print("Of what you hold, kept for what you sent before: " .. table_concat(kept, ", ") .. ".") end
    local vendor = VendorText(preview)
    if vendor then FM.Print(name .. " also needs from a vendor: " .. vendor .. ".") end
    local warning = FM.AskedWarning(preview, true)
    if warning then FM.Print(ORANGE .. name .. ": " .. warning .. ".|r") end
    if preview.need then FM.Print(ORANGE .. FM.LearnNeedText(preview.need) .. ".|r") end
    if FM.AcceptPick then FM.AcceptPick(key) end
    return true
end

-- The number typed after a Shift+click on a craft's row (FRV-1233, ui/sniper/Amount.lua): the materials for n items, what
-- "Snipe materials..." sends for that number, at the price threshold of the tab clicked. from: FM.AddPickFrom's; mode: "add"
-- or "restart"; crafter: whose recipe it is (a Level up route's character, nil: any). With nothing to buy at the AH what you
-- hold is kept for it all the same, so the next stretch of a route buys its own; ask: the window's table, whose next number
-- takes the place of the one before. Returns true, or false and the line that says why nothing was sent
function FM.SnipeMaterials(key, from, n, mode, tabId, crafter, ask)
    if ask and ask.kept then
        Unsend(ask.kept)
        ask.kept = nil
    end
    local kept = mode ~= "restart" and FM.SentKept() or nil
    local preview, why = FM.PickPreview(key, from, n, nil, nil, crafter, kept)
    if not preview then return false, "No pick: " .. tostring(why or "it is no pick now") end
    local needs = FM.SnipeNeedsOf(preview, tabId, kept)
    local ok, notWhy = FM.SnipeReady(needs)
    if not ok then
        notWhy = "Can't snipe: " .. tostring(notWhy)
        local made = MadeOf(preview)
        if needs.buys[1] or needs.auction or needs.sniped or not made or FM.SniperEnabled and not FM.SniperEnabled() then return false, notWhy end
        local vendor = VendorText(preview)
        if vendor then FM.Print(string_format("%s %s: from a vendor: %s.", FM.FormatCount(made), FM.GetName(key) or key, vendor)) end
        local entry = KeepSent(key, preview, made, mode == "restart")
        if not (ask and entry) then return false, notWhy end
        ask.kept = entry
        return false, notWhy .. ". What you hold of it is kept for these " .. FM.FormatCount(made)
    end
    if not FM.SnipeSend(key, preview, needs, mode) then return false, "Nothing was added: the chat says why" end
    return true
end

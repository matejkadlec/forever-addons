local _, FM = ...

-- What happened of a pick since it was planned (crafted, bought), the amounts you set, and a plan that is held
local PP = FM.PicksPlan

local type = type
local pairs = pairs
local ipairs = ipairs
local tonumber = tonumber
local math_floor = math.floor
local math_ceil = math.ceil
local math_huge = math.huge
local math_max = math.max
local math_min = math.min
local string_format = string.format
local table_sort = table.sort
local table_concat = table.concat

local AH_CUT, EMPTY, Name, Count = PP.AH_CUT, PP.EMPTY, PP.Name, PP.Count
local HeldOf, StockWhere = PP.HeldOf, PP.StockWhere
local Learnable, TooLittle, AheadWay = PP.Learnable, PP.TooLittle, PP.AheadWay

---------------------------------------------------------------- what you crafted of a pick (FRV-104)
-- A craft pick has a target (the units its plan makes) and the time its plan was made (since). What you crafted of
-- its item since then (FM.CraftedSince, the craft log) counts toward the target: the tooltip's Make reads "20 / 51",
-- the make step "make 31 more", and "made 51" once the target is reached. A locked plan is held as it was made, so
-- only these lines follow your crafts; an automatic plan (the lock off) carries the target, the time and what you
-- held over for every craft pick that is in it again (FM.PickCarry, passed back as ctx.carry): it makes only the rest
-- and lists the crafted units with it. A plan you ask for (Refresh, a change of a Picks input) starts new targets,
-- and what you crafted is then units you hold.

-- The other character whose crafts count toward a pick's target (FRV-892), nil: the logged-in one's. Not always its char: with
-- everyone's stock a Stock pick has none, though its target was made by another character
function FM.PickMaker(pick)
    return pick.madeBy or pick.char
end

-- What an automatic plan carries over from the plan shown: { [key] = { target, since, held, sure, char } } of its craft picks.
-- One that could make only a part of its plan's number (targetWhole, FRV-890) carries that number: it makes the rest again
-- once the gold or the materials are there
function FM.PickCarry(picks)
    local carry
    for _, shown in ipairs(type(picks) == "table" and picks or EMPTY) do
        -- a pick whose amount you set is no plan's own target (FRV-154, review round 1: carried, your number came back as
        -- the plan's, unmarked): a new plan keeps it as a set pick with its own progress (FRV-188) or drops your number
        local p = type(shown) == "table" and not shown.amountSet and shown or nil
        if type(p) == "table" and type(p.key) == "string" and type(p.target) == "number" and type(p.since) == "number" then
            carry = carry or {}
            -- sure: a craft that makes more on average counts its progress at the sure yield (FRV-477)
            carry[p.key] = { target = tonumber(p.targetWhole) or p.target, since = p.since, held = p.heldOwn or 0, sure = p.sure,
                char = FM.PickMaker(p) }
        end
    end
    return carry
end

-- A pick's progress: units crafted since its plan was made, its target and what is left; nil for a pick without one.
-- A craft that makes more on average (a Legacy perk, FRV-412) counts its crafts at the sure yield (pick.sure, FRV-477):
-- its target is what its crafts make for sure, the extra units they made on top never cut the crafts still to do. Units
-- made for another pick as its material are none of it (FRV-739, FM.PickCrafted). A pick of another character's recipe
-- counts that character's crafts (FRV-892)
function FM.PickProgress(pick)
    if type(pick) ~= "table" or type(pick.target) ~= "number" or type(pick.since) ~= "number" then return nil end
    local crafted = FM.CraftedSince and FM.CraftedSince(pick.key, pick.since, pick.sure, true, FM.PickMaker(pick)) or 0
    return crafted, pick.target, math_max(0, pick.target - crafted)
end

-- The extra yield of a craft that makes more on average than for sure (FRV-477: Master Chef, FRV-412), in percent of
-- what it makes for sure (average / sure - 1): "+20%", "+0.5%" under one percent; nil for a sure yield. makes: the sure
-- units of a craft, yield: the average
function FM.YieldPctText(makes, yield)
    makes = tonumber(makes) or 1
    if type(yield) ~= "number" or makes <= 0 or yield <= makes + 1e-9 then return nil end
    local pct = (yield / makes - 1) * 100
    if pct < 1 then return string_format("+%.1f%%", pct) end
    return string_format("+%d%%", math_floor(pct + 0.5))
end

-- What follows "make N" of a craft that makes more on average (FRV-477): " (+20%)", with its crafts when one makes
-- several " (10 crafts, +20%)"; "" for a sure yield. runs: the crafts to name (nil: none)
function FM.MakeExtraText(makes, yield, runs)
    local pct = FM.YieldPctText(makes, yield)
    if not pct then return "" end
    if (tonumber(makes) or 1) > 1 and runs then return string_format(" (%d crafts, %s)", runs, pct) end
    return " (" .. pct .. ")"
end

-- The tooltip's Make line: "20 / 51" (crafted / target, "0 / 51" before the first craft), "(9 crafts left)" for a
-- recipe that makes several; one that makes more on average (a Legacy perk, FRV-477) its extra yield and units,
-- "20 / 200 (+20%, about 40 more on average)" ("(about 24 crafts)" for a pick frozen before 1.135, FRV-412)
function FM.PickMakeText(pick)
    local crafted, target, left = FM.PickProgress(pick)
    if not crafted then return "?" end
    local text = Count(crafted) .. " / " .. Count(target)
    local makes = pick.makes or 1
    if left <= 0 then return text .. ", done" end
    local pct = pick.sure and FM.YieldPctText(makes, pick.yield)
    if pct then
        local runs = makes > 1 and string_format("%d crafts%s, ", FM.PickRunsLeft(pick), crafted > 0 and " left" or "") or ""
        local more = (tonumber(pick.bonus) or 0) > 0 and string_format(", about %s more on average", Count(pick.bonus)) or ""
        return text .. " (" .. runs .. pct .. more .. ")"
    end
    if makes > 1 or pick.makesAvg then
        text = text .. string_format(" (%s%d crafts%s)", pick.makesAvg and "about " or "", FM.PickRunsLeft(pick),
            crafted > 0 and " left" or "")
    end
    return text
end

-- The make step: "make 51", "make 31 more", "made 51" once the target is reached (then true: it and the steps
-- before it are done, the next step is the listing)
function FM.PickMakeStep(pick)
    local crafted, target, left = FM.PickProgress(pick)
    if not crafted then return nil, false end
    if left <= 0 then return "made " .. Count(crafted), true end
    -- a craft that makes more on average (a Legacy perk, FRV-477): "make 200 (+20%)", "make 40 more (8 crafts, +4%)";
    -- a pick frozen before 1.135 (no pick.sure) as it was shown, "make 30 (about 24 crafts)" (FRV-412)
    local about = pick.sure and FM.MakeExtraText(pick.makes, pick.yield, FM.PickRunsLeft(pick))
        or pick.makesAvg and string_format(" (about %d crafts)", FM.PickRunsLeft(pick)) or ""
    if crafted > 0 then return "make " .. Count(left) .. " more" .. about, false end
    return "make " .. Count(target) .. about, false
end

-- What a plan buys of an item at a vendor is shared among its picks by the rules of its AH purchases (FRV-634,
-- FM.FrozenBoughtFor), under a key of its own, so the units of the two never mix: "vendor:4291"
function FM.VendorKey(key) return "vendor:" .. key end

-- The item of such a key, nil for an item's own key
function FM.VendorItem(key) return key:match("^vendor:(.+)$") end

-- The units of an item in purchases the sniper confirmed and the server has not answered yet (FM.SnipeInFlight), as the plan
-- counts them: under the item's key what was sent from the AH purchases, under FM.VendorKey's what the sniper buys in a vendor's
-- place (FRV-1319)
function FM.InFlightOf(key)
    local item = FM.VendorItem(key)
    local vendor = FM.SnipeVendorFlight and FM.SnipeVendorFlight(item or key) or 0
    return item and vendor or (FM.SnipeInFlight and FM.SnipeInFlight(key) or 0) - vendor
end

-- The units a pick's plan buys of an item: at the AH, for a key of FM.VendorKey at a vendor (FRV-634). e: an entry of
-- pick.purchases, item: FM.VendorItem(key)
function FM.PurchaseUnits(e, key, item)
    if item then return e.key == item and e.vendor or 0 end
    return e.key == key and e.ah or 0
end

-- The units of a vendor flip its count starts with: a number you set counts what you bought before this plan too (more
-- than its buy now); a frozen one has it saved
function FM.VendorFlipBase(p)
    return tonumber(p.goalBase) or math_max(0, (tonumber(p.amount) or 0) - ((tonumber(p.listUnits) or 0) - (tonumber(p.held) or 0)))
end

-- The units a vendor flip bought since its plan (FRV-634): shared with the crafts that buy the item there, the frozen
-- picks first (FM.FrozenBoughtFor; picks: those given, else the plan shown). upTo: only those before it
function FM.VendorFlipBought(p, upTo, picks)
    local from = tonumber(p.goalFrom) or tonumber(p.frozenAt) or tonumber(p.boughtAt)
    if not (from and FM.BoughtSince) then return 0 end
    picks = picks or (type(FM.trade) == "table" and FM.trade.picks)
    local there = false
    for _, other in ipairs(type(picks) == "table" and picks or EMPTY) do
        there = there or other == p or type(other) == "table" and p.frozen and other.frozen and other.key == p.key
    end
    return FM.FrozenBoughtFor(p, FM.VendorKey(p.key), from, 0, there and picks or { p }, upTo)
end

-- What a pick shares with the others: its AH purchases (pick.buys) and, under their own keys, what its plan buys at a
-- vendor, a vendor flip's own units too (FRV-634)
function FM.SharedBuys(p)
    if p.kind == "vendor" then
        return { { key = FM.VendorKey(p.key), ah = math_max(0, (tonumber(p.amount) or 0) - FM.VendorFlipBase(p)) } }
    end
    local list = {}
    for _, b in ipairs(type(p.buys) == "table" and p.buys or EMPTY) do list[#list + 1] = b end
    if type(p.planAt) == "number" then
        for _, e in ipairs(type(p.purchases) == "table" and p.purchases or EMPTY) do
            if (e.vendor or 0) > 0 then list[#list + 1] = { key = FM.VendorKey(e.key), ah = e.vendor } end
        end
    end
    return list
end

-- Of the AH purchases of an item since a plan was made, the part a pick's purchase of it gets: the picks of the plan
-- shown take them in their order, each up to what it buys (review round 2: two picks needing one material count each
-- unit once, pick #1 first, as the plan hands out your stock); a pick not in it (an older plan) all of them. A plan
-- with a frozen pick in it (FRV-404, its own older plan time), or with picks of different plan times in it (one you
-- unfroze while the plan was held), shares them by FM.FrozenBoughtFor. A purchase the sniper confirmed and the server has
-- not answered yet counts as bought (FRV-608, FM.SnipeInFlight: not in the log yet, a Shift+click in that moment added
-- its units again), unless logged: the purchase log alone. upTo: only the purchases before it. A key of FM.VendorKey: of
-- what you bought of the item from a vendor, shared the same way (FRV-634)
local function BoughtFor(pick, key, planAt, logged, upTo)
    local flight = not logged and FM.InFlightOf(key) or 0
    local later = upTo and FM.BoughtSince and FM.BoughtSince(key, upTo) or 0
    local total = math_max(0, (FM.BoughtSince and FM.BoughtSince(key, planAt) or 0) - later) + flight
    local picks = FM.trade and FM.trade.picks
    -- (the buyouts of an item sold per auction are in its frozenBought alone, FM.PickBought)
    local own = type(pick.frozenBought) == "table" and (tonumber(pick.frozenBought[key]) or 0) > 0
    if total <= 0 and not own or type(picks) ~= "table" then return total end
    local coming = flight -- FM.FrozenBoughtFor counts the plan's own flip itself
    -- out of scope: what the plan's own flip of the item bought is not this pick's too (FM.FlipBoughtFor; one accepted
    -- while a pass runs goes before the flip)
    for _, p in ipairs(pick.extra and not pick.frozen and picks or EMPTY) do
        if type(p) == "table" and p.key == key and not p.extra and not p.frozen and not p.boughtAt and type(p.buysAt) == "number" then
            local need = p.buysOff or 0
            for _, b in ipairs(type(p.buys) == "table" and p.buys or EMPTY) do
                if b.key == key then need = need + (b.ah or 0) end
            end
            local gave = math_min(total, need, FM.FlipBoughtFor(p, key, logged, upTo))
            total, flight = total - gave, flight - gave
        end
    end
    -- a frozen pick you hid and one that left the plan have their purchases too (FM.SharingPicks, FRV-626)
    if FM.FrozenPicksOf(false) or FM.trade.pickSpent then
        return FM.FrozenBoughtFor(pick, key, planAt, total, picks, upTo, coming)
    end
    local first
    local left, item = total, FM.VendorItem(key)
    for _, p in ipairs(picks) do
        if type(p) == "table" then
            if item and p.kind == "vendor" and p.key == item then return FM.FrozenBoughtFor(pick, key, planAt, total, picks, upTo, coming) end
            local t = not p.extra and type(p.planAt) == "number" and p.planAt or nil
            if p.frozen or p.boughtAt or (t and first and t ~= first) then return FM.FrozenBoughtFor(pick, key, planAt, total, picks, upTo, coming) end
            first = first or t
        end
    end
    for _, p in ipairs(picks) do
        if type(p) == "table" and p.planAt == planAt and type(p.purchases) == "table" then
            for _, e in ipairs(p.purchases) do
                local units = FM.PurchaseUnits(e, key, item)
                if units > 0 then
                    local take = math_min(left, units)
                    if p == pick then return take end
                    left = left - take
                end
            end
        end
    end
    return total
end

---------------------------------------------------------------- a vendor's material several picks need (FRV-1212)
-- The 9 Salt bought for one accepted pick went to another, accepted before it, and nothing said so: it still
-- read "buy 9 Salt". So a pick names who else buys the item and who got what was bought, and units of the item no pick has
-- are not bought again.

-- What a pick buys of an item at a vendor and what of that was bought for it so far (upTo: before then)
local function AtVendor(p, key, upTo)
    local vendorKey, planned = FM.VendorKey(key), 0
    for _, b in ipairs(FM.SharedBuys(p)) do
        if b.key == vendorKey then planned = planned + (tonumber(b.ah) or 0) end
    end
    if planned <= 0 then return 0, 0 end
    local bought = p.kind == "vendor" and FM.VendorFlipBought(p, upTo) or BoughtFor(p, vendorKey, p.planAt, upTo ~= nil, upTo)
    return planned, math_min(planned, bought)
end

-- The units of an item a pick buys at a vendor again, as those it had are not there any more (FRV-739, FM.PickLost)
local function AgainAt(p, key)
    for _, e in ipairs(FM.PickLost(p)) do
        if e.key == key and e.vendor then return e.n end
    end
    return 0
end

-- Of the units a pick still buys of an item at a vendor (left), those it need not: units in your bags, bank and mail no pick
-- has a claim on, whatever the vendor log says, and those its crafts took of such units (links.spare, trade/PickLinks.lua).
-- First each pick what its own crafts do not need, then the picks in the order they take what is bought (the first accepted
-- first, FM.FrozenBoughtFor), so no unit counts for two and none moves on when its line reaches the log. None while
-- your bags, bank or mail are not read, with "Exclude stock for crafting", of an item a pick buys at the AH, crafts or lists
-- too, nor of units a hidden pick, a crafting station or a pick of another character has (what you buy is shared over all)
local function SpareFor(pick, key, left)
    local links = FM.PlanLinks()
    local spare = links.spare and links.spare[key]
    local n = spare and spare.n or 0
    if n <= 0 or left <= 0 then return 0 end
    for _, p in ipairs(FM.trade.picks) do
        if p.key == key and not p.extra then return 0 end
    end
    local served = {}
    for _, p in ipairs(links.order) do
        served[p.key] = true
        if FM.CraftsLeft(p, key) > 0 then return 0 end
        for _, e in ipairs(type(p.purchases) == "table" and p.purchases or EMPTY) do
            if e.key == key and (e.ah or 0) > 0 then return 0 end
        end
        for _, s in ipairs(type(p.stations) == "table" and p.stations or EMPTY) do
            for _, m in ipairs(FM.StationMats(p, s, true) or EMPTY) do
                if m.key == key then n = n - m.have end
            end
        end
    end
    for _, p in ipairs(FM.SharingPicks(FM.trade.picks)) do
        if (p.frozen or not (p.extra or p.spent)) and not served[p.key] and not p.doneAt and not FM.PickDone(p) then
            -- (another character's own units are not among yours, unless the plan counts the stock of all)
            local stock = (links.allStock or not p.char or p.char == FM.PlayerName()) and FM.PickNeeds(p, key) or 0
            n = n - stock - select(2, AtVendor(p, key))
        end
    end
    local own, order = {}, {}
    for i, p in ipairs(links.order) do
        own[p] = math_max(0, math_min(n, spare[p] or 0))
        n, order[i] = n - own[p], { p = p, i = i, no = p.frozen and (tonumber(p.frozenNo) or 0) or math_huge }
    end
    table_sort(order, function(a, b)
        if a.no ~= b.no then return a.no < b.no end
        return a.i < b.i
    end)
    for _, o in ipairs(order) do
        local p = o.p
        local planned, bought = AtVendor(p, key)
        local more = math_max(0, math_min(n, planned - bought - own[p]))
        if p == pick then return math_min(left, own[p] + more) end
        n = n - more
    end
    return 0
end

-- What a pick of the plan shown has in common with the others of an item it buys at a vendor: { left = the units it still
-- buys, with = { { p, n = units }, ... } the other picks of its character that still buy it there, all = the units with theirs,
-- went = what was bought since its plan and went to others, while it still buys some, wait = the other picks that still buy it,
-- of any character, got = what was bought since the plan of one of those and went to it }; nil for nothing in common. What a
-- pick buys again (FRV-739) counts as still to buy
function FM.VendorShared(pick, key)
    if type(pick) ~= "table" or type(pick.planAt) ~= "number" or pick.extra or FM.PickDone(pick) then return nil end
    local planned, bought = AtVendor(pick, key)
    local again = AgainAt(pick, key)
    if planned + again <= 0 then return nil end
    local inPlan, hidden = {}, FM.HiddenPicks and FM.HiddenPicks() or EMPTY
    for _, p in ipairs(FM.trade and type(FM.trade.picks) == "table" and FM.trade.picks or EMPTY) do
        inPlan[p] = not p.extra and not p.hiddenNow and not hidden[p.key]
    end
    if not inPlan[pick] then return nil end
    local s = { with = {}, went = {}, wait = {}, got = 0 }
    s.left = planned - bought - SpareFor(pick, key, planned - bought) + again
    s.all = s.left
    for _, p in ipairs(FM.SharingPicks(FM.trade.picks)) do
        if p.key ~= pick.key and (p.frozen or p.spent or inPlan[p]) then
            local its, has = AtVendor(p, key)
            local left = inPlan[p] and not FM.PickDone(p) and its - has or 0
            left = left - SpareFor(p, key, left) + (inPlan[p] and AgainAt(p, key) or 0)
            if left > 0 then
                s.wait[#s.wait + 1] = { p = p, n = left }
                if p.char == pick.char then s.with[#s.with + 1], s.all = s.wait[#s.wait], s.all + left end
                if bought > 0 then s.got = math_max(s.got, bought - select(2, AtVendor(pick, key, tonumber(p.planAt) or tonumber(p.goalFrom)))) end
            end
            local n = has > 0 and s.left > 0 and has - select(2, AtVendor(p, key, pick.planAt)) or 0
            if n > 0 then s.went[#s.went + 1] = { p = p, n = n, inPlan = inPlan[p] or false } end
        end
    end
    return (s.wait[1] or s.went[1]) and s or nil
end

-- "pick #3", "picks #3 and #5"; a pick that is not in the plan shown any more by its item
local function PickNumbers(list)
    local nums, names = {}, {}
    for _, e in ipairs(list) do
        if e.p.rank and e.inPlan ~= false then nums[#nums + 1] = "#" .. e.p.rank else names[#names + 1] = Name(e.p.key) end
    end
    if nums[1] then
        table.insert(names, 1, (nums[2] and "picks " or "pick ") .. table_concat(nums, ", ", 1, math_max(1, #nums - 1)) .. (nums[2] and " and " .. nums[#nums] or ""))
    end
    return table_concat(names, ", ")
end

-- The same in a buy step, behind the item's name: " (18 with pick #3)", " (9 went to pick #3)"; "" for nothing in common
local function SharedText(s)
    local bits, went = {}, 0
    for _, e in ipairs(s and s.went or EMPTY) do went = went + e.n end
    if went > 0 then bits[1] = Count(went) .. " went to " .. PickNumbers(s.went) end
    if s and s.with[1] then bits[#bits + 1] = Count(s.all) .. " with " .. PickNumbers(s.with) end
    return bits[1] and " (" .. table_concat(bits, ", ") .. ")" or ""
end

-- The same for the buy step of FM.PickSteps (FRV-1213)
function FM.VendorSharedText(pick, key) return SharedText(FM.VendorShared(pick, key)) end

-- The same as the notes under the material in the pick's tooltip, a list of lines: "9 Salt went to pick #3 (Comfortable
-- Leather Hat), buy 9 more", "buy 18 in all with pick #3 (...)"; on the pick that got them: "9 Salt went to this pick, buy 9 for
-- pick #6 (Barbaric Bracers)"
function FM.VendorSharedNotes(pick, key)
    local s, notes = FM.VendorShared(pick, key), {}
    if not s then return notes end
    local function Who(e)
        local name = Name(e.p.key)
        return e.p.rank and e.inPlan ~= false and string_format("pick #%d (%s)", e.p.rank, name) or name
    end
    local with, went, wait, waits = {}, {}, {}, 0
    for i, e in ipairs(s.with) do with[i] = Who(e) end
    for i, e in ipairs(s.wait) do wait[i], waits = Who(e), waits + e.n end
    for i, e in ipairs(s.went) do went[i] = Count(e.n) .. (i == 1 and " " .. Name(key) .. " went" or "") .. " to " .. Who(e) end
    if went[1] then notes[1] = table_concat(went, ", ") .. ", buy " .. Count(s.left) .. " more" end
    if with[1] and s.left > 0 then
        notes[#notes + 1] = string_format("buy %s in all with %s", Count(s.all), table_concat(with, " and "))
    elseif s.left <= 0 and wait[1] and s.got > 0 then
        notes[#notes + 1] = string_format("%s %s went to this pick, buy %s for %s", Count(s.got), Name(key), Count(waits), table_concat(wait, " and "))
    end
    return notes
end

-- The first notes under a material in a pick's tooltip, each { text }: while it buys some of it at a vendor (buys) the nearest
-- one and the next two (FM.NearText, FRV-650, FRV-1321), then what other picks buy of it there
function FM.VendorNotes(pick, key, buys)
    local notes = {}
    local near = buys and FM.NearText(FM.VendorsNear(key, pick.char), pick.char ~= FM.PlayerName() and pick.char or nil)
    if near then notes[1] = { near } end
    for _, note in ipairs(FM.VendorSharedNotes(pick, key)) do notes[#notes + 1] = { note } end
    return notes
end

-- What a craft pick's plan buys and what of it this character bought since the plan was made: a list of { key, ah, vendor
-- = the units still to buy at the AH and at a vendor, top, bought = the units bought }, in the plan's order; the second
-- result: whether anything was bought. The AH's from the purchase log (FM.BoughtSince, shared out over the plan's picks
-- in their order: BoughtFor), a vendor's the same way, whichever vendor sold them (FRV-634, FRV-648). linked = the units
-- it takes from your other picks, which it does not buy (FRV-722). lost = those among them it buys again, as they are not
-- in your bags, bank or mail any more (FRV-739, FM.PickLost), also of an item its plan buys none of. yours = units it need not
-- buy at a vendor: some no pick has a claim on are there (FRV-1212, SpareFor). nil for a pick that buys nothing
function FM.PickPurchases(pick)
    if type(pick) ~= "table" or type(pick.planAt) ~= "number" then return nil end
    local list, changed, lost = {}, false, {}
    for _, e in ipairs(FM.PickLost(pick)) do lost[e.key], lost[#lost + 1] = e, e end
    if type(pick.purchases) ~= "table" and not lost[1] then return nil end
    for i, e in ipairs(type(pick.purchases) == "table" and pick.purchases or EMPTY) do
        local ahPlan, vendorPlan = e.ah or 0, e.vendor or 0
        local ah = math_max(0, ahPlan - (ahPlan > 0 and BoughtFor(pick, e.key, pick.planAt) or 0))
        local vendor = math_max(0, vendorPlan - (vendorPlan > 0 and BoughtFor(pick, FM.VendorKey(e.key), pick.planAt) or 0))
        local bought = ahPlan - ah + vendorPlan - vendor
        local yours = SpareFor(pick, e.key, vendor)
        vendor = vendor - yours
        local again, top = lost[e.key], e.top
        if again then
            if again.vendor then vendor = vendor + again.n else ah, top = ah + again.n, again.top end
            lost[e.key] = nil
        end
        local linked = ah > 0 and math_min(ah, FM.LinkedUnits(pick, e.key)) or 0
        changed = changed or bought > 0 or linked > 0 or yours > 0 or again ~= nil
        list[i] = { key = e.key, ah = ah - linked, vendor = vendor, top = top, bought = bought, linked = linked, lost = again and again.n or 0,
            yours = yours }
    end
    for _, e in ipairs(lost) do
        if lost[e.key] then
            local linked = math_min(e.n, FM.LinkedUnits(pick, e.key))
            local n = e.n - linked
            changed = true
            list[#list + 1] = { key = e.key, ah = e.vendor and 0 or n, vendor = e.vendor and n or 0, top = e.top, bought = 0, linked = linked, lost = e.n }
        end
    end
    return list, changed
end

-- The buy step of a vendor flip, "buy 20 Salt ..." without its name: "buy 20 at Tamar (Trade District, 5c each)": the
-- nearest vendor that asks no more than its plan counts, one with limited stock the plan's own (FRV-649, FRV-650)
function FM.VendorFlipStep(pick)
    local n = (tonumber(pick.listUnits) or 0) - (tonumber(pick.held) or 0)
    return string_format("buy %s %s", Count(n), FM.PicksAtVendor(pick.key, pick.unitCost, pick.offer, nil, pick.unitCost))
end

-- A pick that shares a crafting station (FRV-407): the picks it needs, by their numbers, at the start of its steps line
-- in orange: "Only do with Pick #2.", "Only do with Picks #2 and #5.", "Only do with Picks #2, #3 and #5."; nil for none
function FM.PickOnlyWithText(nums)
    if type(nums) ~= "table" or not nums[1] then return nil end
    local list = {}
    for i, n in ipairs(nums) do list[i] = "#" .. tostring(n) end
    if #list == 1 then return "Only do with Pick " .. list[1] .. "." end
    return "Only do with Picks " .. table_concat(list, ", ", 1, #list - 1) .. " and " .. list[#list] .. "."
end

-- The crafts left of a craft pick (Ctrl+click's count box, FRV-132): what its target still needs, else its plan's runs.
-- A craft that makes more on average: what the units left take at the sure yield (FRV-477), as the plan bought for (a
-- pick frozen before 1.135: at the average, pick.makes was the average then, FRV-412)
function FM.PickRunsLeft(pick)
    local crafted, _, left = FM.PickProgress(pick)
    if not crafted then return pick and pick.runs end
    if left <= 0 then return nil end
    return math_ceil(left / (pick.makes or 1) - 1e-9)
end

---------------------------------------------------------------- amounts you set (FRV-154, FRV-188)
-- The Picks tab's Amount column is an input: a craft's "make N", the units a vendor resell or a flip buys. A pick with
-- a number you set is a set pick: it takes your number by the plan's rules (the AH ladder, buy or craft, your stock, the
-- price to list at), whatever the batch, the room on the AH, its share of the gold and your minimum profit say (your
-- choice: under your minimum profit or at a loss its status icon says so, FM.PickStatus); the materials, a vendor's
-- limited stock and the flip rule still stop it, and then it makes or buys what they allow (amountNote in red in its
-- steps line, amountWhy in full in the input's tooltip, FRV-187). It keeps its place, and the plan is made again
-- around it (FM.ReplanPicks in trade/calc/Light.lua, as of the plan's own moment: what was bought and crafted since the plan
-- stays progress): the set picks take their gold and materials first, the other picks of the plan are chosen again for
-- what is left, with the same "Picks N" (the set picks count in it), and a pick that no longer fits goes out of scope.
-- A number set on a pick out of scope keeps it there: it takes nothing and changes nothing. With "Lock manual plan
-- changes" (tablePicksLockManual, default on) every new plan keeps them in their places with their numbers, the tab's
-- filters too; off, a new plan drops them. They are saved per character (r.setPicks[character][key], as FRV-169 does
-- for the sniper's trace): { n = your number, from = its candidate's kind (craft, vendor, flip; learn: a recipe to learn
-- first, FRV-381), pos = its place in its section, extra = true when out of scope, since = the plan time its crafts
-- count from, at = when it was set (a flip's purchases count from then), held = the units of yours a craft listed with
-- it then, held0 and got = the units of a vendor resell you held then and the most more of them seen since (no log
-- tells vendor purchases), gotPlan = its got when the last new plan kept it (FM.SetPicksPlanned), planAmount = the
-- plan's own total before your first number, what Reset amount gives back (FRV-652; none for an item you added), hours = the
-- length of its listing (FRV-830, 2 or 8: chosen with your number, ShowSet, then every plan that keeps the number keeps it), char = the
-- character whose recipe a craft is when that is not this one (FRV-892: its crafts count toward your number), crafter = the
-- character of the Level up route it was added from (FRV-1305: its recipe, also while others know it), and for a pick you
-- added from the row menu (FRV-381, "Add item to Picks...") added = true, prices = your max price by AH material
-- ({ [key] = copper }; a flip's is its own item) and addedAt = when it was last confirmed (FRV-386: the order of the
-- added picks at one place; at stays for counting) }. A set pick
-- ends when you empty its input (the plan picks the item again by its own numbers), when it is done (FM.SetPickLeft:
-- made, or for a flip or vendor resell bought), by "Remove from Picks" (the row menu: out of the plan, a later plan may
-- choose it again) and by Ignore.

-- This character's set picks { [key] = entry }; create: make the tables when there are none
local function SetPicksOf(create)
    local r = FM.R()
    if not r then return nil end
    if type(r.setPicks) ~= "table" then
        if not create then return nil end
        r.setPicks = {}
    end
    local char = FM.PlayerName()
    local mine = r.setPicks[char]
    if type(mine) ~= "table" then
        if not create then return nil end
        mine = {}
        r.setPicks[char] = mine
    end
    return mine, r, char
end

-- Your set pick of an item as saved (nil: none)
function FM.SetPickEntry(key)
    local mine = SetPicksOf(false)
    local e = mine and mine[key]
    return type(e) == "table" and e or nil
end

-- Saves your set pick of an item (e = its entry, which gets the key too), or drops it (e nil); the tables go once empty
function FM.SaveSetPick(key, e)
    if type(key) ~= "string" then return end
    local mine, r, char = SetPicksOf(e ~= nil)
    if not mine then return end
    if type(e) == "table" then e.key = key end
    mine[key] = e
    if next(mine) == nil then r.setPicks[char] = nil end
    if next(r.setPicks) == nil then r.setPicks = nil end
end

-- Your set picks dropped at once ("Keep edits" off: a new plan starts from its own numbers)
function FM.ClearSetPicks()
    local mine, r, char = SetPicksOf(false)
    if not mine then return end
    r.setPicks[char] = nil
    if next(r.setPicks) == nil then r.setPicks = nil end
end

-- Your set picks as a plan takes them, the well formed ones: { key, n, from, pos, extra, since, at, held, held0, got,
-- gotPlan, planAmount, hours, char, added, prices, addedAt }, those in the plan by their place, then those out of scope by theirs
function FM.SetPickList()
    local list = {}
    for key, e in pairs(SetPicksOf(false) or EMPTY) do
        local n = type(e) == "table" and tonumber(e.n)
        if type(key) == "string" and n and n >= 1
            and (e.from == "craft" or e.from == "vendor" or e.from == "flip" or e.from == "learn") then
            -- your max prices (FRV-381): whole copper from 1 by item key, the rest left out
            local prices
            for k, v in pairs(type(e.prices) == "table" and e.prices or EMPTY) do
                v = tonumber(v)
                if type(k) == "string" and v and v == v and v >= 1 and v < math.huge then
                    prices = prices or {}
                    prices[k] = math_floor(v)
                end
            end
            list[#list + 1] = { key = key, n = math_floor(n), from = e.from, pos = math_max(1, math_floor(tonumber(e.pos) or 1)),
                extra = e.extra == true or nil, since = tonumber(e.since) or 0, at = tonumber(e.at) or 0,
                held = math_max(0, math_floor(tonumber(e.held) or 0)), held0 = math_max(0, math_floor(tonumber(e.held0) or 0)),
                got = math_max(0, math_floor(tonumber(e.got) or 0)), gotPlan = tonumber(e.gotPlan),
                planAmount = tonumber(e.planAmount), -- the plan's own number before yours (FRV-652)
                hours = (e.hours == 2 or e.hours == 8) and e.hours or nil, char = type(e.char) == "string" and e.char or nil,
                crafter = type(e.crafter) == "string" and e.crafter or nil,
                added = e.added == true or nil, prices = prices,
                -- the last Confirm of an added pick (FRV-386); one saved before 1.110 has none: when it was added
                addedAt = e.added == true and (tonumber(e.addedAt) or tonumber(e.at) or 0) or nil }
        end
    end
    table_sort(list, function(a, b)
        if (a.extra or false) ~= (b.extra or false) then return not a.extra end
        if a.pos ~= b.pos then return a.pos < b.pos end
        -- at one place a pick of "Add item to Picks..." first, the newest Confirm of them first (an edit too, FRV-386):
        -- it was priced as the plan's first pick (review round 1 of PR 155)
        if (a.added or false) ~= (b.added or false) then return a.added == true end
        if a.added and a.addedAt ~= b.addedAt then return a.addedAt > b.addedAt end
        return a.key < b.key
    end)
    return list
end

-- What a set pick still makes or buys of your number, what it did since you set it and (a craft) the units its crafts
-- made, the extra units of one that makes more on average included (FRV-477): a craft its crafts since its
-- plan time (since), a flip its AH purchases since you set it (the purchase log, and this session's buyouts of an item
-- sold per auction), a vendor resell the most units more you held since (got). asOf: a plan made again as of its moment
-- (FRV-188) counts only what was done before it; what came after is its progress in that plan (a craft's
-- FM.PickProgress, what a flip's sniper still buys), so a set pick done since stays at its number until a new plan
-- (review round 1 of PR 90: dropped, the plan's own number came back and the sniper bought its materials again)
function FM.SetPickLeft(e, asOf)
    local n = math_floor(tonumber(e.n) or 0)
    local done, units
    if e.from == "craft" or e.from == "learn" then
        local since = tonumber(e.since) or 0
        -- your number of a craft that makes more on average counts its crafts at the sure yield (FRV-477); units: what
        -- they made, the extra units included
        local sure = FM.SureMakesOf(e.key)
        done = FM.CraftedSince and FM.CraftedSince(e.key, since, sure, true, e.char) or 0
        units = sure and FM.CraftedSince and FM.CraftedSince(e.key, since, nil, true, e.char) or nil
        if asOf and FM.CraftedSince then
            done = done - FM.CraftedSince(e.key, math_max(since, asOf), sure, true, e.char)
            if units then units = units - FM.CraftedSince(e.key, math_max(since, asOf), nil, true, e.char) end
        end
    elseif e.from == "flip" then
        local function Bought(since)
            return (FM.BoughtSince and FM.BoughtSince(e.key, since) or 0) + (FM.ItemBoughtSince and FM.ItemBoughtSince(e.key, since) or 0)
        end
        local at = tonumber(e.at) or 0
        done = Bought(at)
        if asOf then done = done - Bought(math_max(at, asOf)) end
    else
        -- no log of vendor purchases: as of a plan made before you set it, none; as of a later one what it had then
        -- (gotPlan, FM.SetPicksPlanned, review round 2 of PR 90: bought in full since, it stays at your number)
        done = tonumber(e.got) or 0
        if asOf then done = (tonumber(e.at) or 0) >= asOf and 0 or (tonumber(e.gotPlan) or done) end
    end
    done = math_max(0, math_floor(done))
    if e.from == "craft" or e.from == "learn" then
        return n - done, done, units and math_max(0, math_floor(units)) or done
    end
    return n - done, done
end

-- What one craft of an item makes for sure when its recipe makes more on average (FRV-477: Master Chef, FRV-412; the
-- recipe the market table uses, FM.Sources().byKey), else nil: what the progress of your number for it counts per craft
function FM.SureMakesOf(key)
    local sources = FM.Sources and FM.Sources()
    local craft = type(key) == "string" and sources and sources.byKey and sources.byKey[key]
    if not (craft and FM.CraftYieldAverage(craft)) then return nil end
    return craft.makes or 1
end

-- Before a plan: the set picks that ended go (done, ignored, malformed); keepDone: a plan made again after an edit
-- keeps the done ones (they end at the next new plan, FRV-188 item 5). Returns how many went
function FM.PruneSetPicks(keepDone)
    local mine = SetPicksOf(false)
    if not mine then return 0 end
    local keep = {}
    for _, e in ipairs(FM.SetPickList()) do
        if (keepDone or FM.SetPickLeft(e) >= 1) and not FM.IsExcluded(e.key) then keep[e.key] = true end
    end
    local gone = 0
    for key in pairs(mine) do
        if not keep[key] then gone = gone + 1 end
    end
    for key in pairs(mine) do
        if not keep[key] then FM.SaveSetPick(key, nil) end
    end
    return gone
end

-- A new plan keeps your set picks (trade/calc/Triggers.lua's FM.KeptSetPicks): what each vendor resell had bought by then, for
-- the plans made again of it (FM.SetPickLeft with asOf)
function FM.SetPicksPlanned()
    for _, e in pairs(SetPicksOf(false) or EMPTY) do
        if type(e) == "table" and e.from == "vendor" then e.gotPlan = tonumber(e.got) or 0 end
    end
end

-- Your bags or bank changed (trade/sources/Owned.lua, FM.CheckStock): a vendor resell you set counts the units you hold more
-- than when you set it, the most seen (bought at the vendor; listing them later takes nothing back)
function FM.SetPicksStock()
    for key, e in pairs(SetPicksOf(false) or EMPTY) do
        if type(e) == "table" and e.from == "vendor" and FM.Owned then
            local all = FM.Owned(key)
            local more = math_floor((tonumber(all) or 0) - (tonumber(e.held0) or 0))
            if more > (tonumber(e.got) or 0) then e.got = more end
        end
    end
end

-- The candidate of a set pick from the rows of the pass (the tab's filters do not drop it): a learned craft, a vendor
-- resell, a flip, a recipe to learn (FRV-381: its craft once you learned it), also one out of reach (FRV-1305,
-- trade/picks/Ahead.lua: your number asks for no skill, level or reputation); nil while the pass has none
-- A pick of the plan a light pass holds (e.pin, FRV-768): the recipe and the character its plan chose (its row)
local function SetCandidate(out, e)
    local own = e.pin and type(e.was.row) == "table" and e.was.row.craft and e.was.row or nil
    local rows = e.from == "vendor" and out.vendor or (e.from == "flip" and out.flips or out.crafts)
    local found
    for _, row in ipairs(rows or EMPTY) do
        if row.key == e.key then
            found = row
            break
        end
    end
    -- a vendor resell or a flip the tabs left out (its price moved): the pass's row of its own (out.setRows, review round
    -- 2 of PR 90)
    if not found and e.from ~= "craft" then
        for _, row in ipairs(out.setRows or EMPTY) do
            if row.key == e.key and row.setFrom == e.from then found = row end
        end
    end
    -- your own number, not a pick a held plan has of its own (that one ends once it can no longer be learned)
    local asked = not e.pin or e.was.amountSet == true
    -- (a recipe for a higher skill has a Learn row only)
    for _, row in ipairs(not found and asked and e.from == "learn" and out.learn or EMPTY) do
        if row.key == e.key then
            found = row
            break
        end
    end
    if not found then return nil end
    if e.from == "vendor" then return { kind = "vendor", row = found } end
    if e.from == "flip" then return { kind = "flip", row = found } end
    -- a craft or a recipe to learn: the first of the characters that count who can make it, else who can learn it now
    -- (FRV-622); of all of them when none that counts can
    local can, learn, ways, ahead = {}, {}, {}, {}
    local function Read(rows)
        for _, row in ipairs(rows) do
            row = asked and FM.AskedRow(row) or row
            if row.sell and row.cost and row.parts and not row.missing then
                if row.craft.later then
                    if e.from == "learn" then ahead[#ahead + 1] = row end
                elseif row.learned then
                    can[#can + 1] = row
                elseif e.from == "learn" and row.learned == false then
                    -- the cheapest way it can be learned now (Learnable; one only within the filters' caps is
                    -- information, no pick)
                    local l = Learnable(row)
                    if l and l.kind == "learn" then learn[#learn + 1], ways[row] = row, l else ahead[#ahead + 1] = row end
                end
            end
        end
    end
    if own then Read({ own }) end
    -- (a frozen pick made again stays with the character that made its progress, FRV-892)
    if e.crafter then Read(FM.CrafterRows(found, e.crafter)) end
    -- (the character a Level up route is for stays, whoever else knows the recipe; so does the one of a pick shown)
    local stays = asked and ahead[1] and (e.crafter or own)
    if not can[1] and not learn[1] and not stays then
        ahead = {}
        Read(FM.CrafterRows(found, PP.P.char))
        local mine = ahead
        if not can[1] and not learn[1] then
            Read(FM.CrafterRows(found))
            ahead = mine[1] and mine or ahead
        end
    end
    -- out of reach for all of them: planned all the same
    if not can[1] and not learn[1] and asked then
        learn = ahead
        for _, row in ipairs(ahead) do ways[row] = AheadWay(row) end
    end
    if can[1] then
        local sorted, entries = FM.SortCrafters(can)
        return { kind = "craft", row = sorted[1], crafters = entries, dipOnly = TooLittle(sorted[1]) or nil }
    end
    if learn[1] then
        local sorted, entries = FM.SortCrafters(learn, function(row) return ways[row].route end)
        local row = sorted[1]
        local l = ways[row]
        return { kind = "learn", row = row, crafters = entries, dipOnly = TooLittle(row) or nil, learnCost = l.price, req = l.req, skill = l.skill, level = l.level,
            charLevel = l.charLevel, where = l.where, ah = l.ah, pattern = l.pattern, repNeed = l.repNeed, barter = l.barter,
            costs = l.costs, paidIn = l.paidIn, route = l.route, need = FM.LearnNeed(row, l), ahead = l.ahead and FM.LearnNeed(row, l) or nil }
    end
    return nil
end

-- A set pick's candidate, and what FM.SetPickLeft says of your number by the crafts of the character that makes it now
-- (FRV-892)
function FM.SetPickFor(out, e, asOf)
    local c = SetCandidate(out, e)
    if c and (e.from == "craft" or e.from == "learn") then e.char = FM.CraftOtherChar(c.row.craft) end
    return c, FM.SetPickLeft(e, asOf)
end

-- A pick's status as of now (FRV-188, the Picks tab's column after Expected): "loss" when it loses money (Expected
-- under 0), "warn" when it earns less than your minimum profit (rule: the plan's Profit; its amount on all the pick's
-- units, FRV-635), is a recipe to learn you set whose weighted week is short (pick.weekShort, FRV-750) or one still out of
-- reach (FM.PickAheadText, FRV-1305; the fourth value says why, for a loss too), else nil. sellNow: the
-- price its item counts at in the pass shown when that pass is newer than the plan (a plan held by "Lock plan after
-- refresh" after a scan): a craft, a vendor resell or a Stock pick reads its unit profit and Expected at it (a flip has
-- its own AH check, a wait lists later). Of a pick that keeps units for other picks (FRV-722) only what it lists moves
-- with the price, and one that lists none is not held to your minimum profit. Returns the status, the Expected and the
-- unit profit it read
function FM.PickStatus(pick, sellNow, rule)
    if type(pick) ~= "table" or type(pick.unitProfit) ~= "number" then return nil end
    local unit, expected = pick.unitProfit, FM.PickExpected(pick) or 0
    local kept = FM.KeptUnits(pick)
    -- (one frozen before 1.172 has no total: its listing's units)
    local units = tonumber(pick.profitUnits) or math_max(1, tonumber(pick.listUnits) or 1)
    local total = tonumber(pick.profitAll) or unit * units
    -- the price of its item in its plan (a pick frozen before FRV-1022: the one it counted at, which was its list price, or
    -- under it in a risen market): its own price moves with it
    local sell = pick.marketAt or pick.countAt or pick.listAt
    if type(sellNow) == "number" and type(sell) == "number" and sellNow ~= sell and not pick.wait
        and pick.kind ~= "flip" then
        local d = (sellNow - sell) * (1 - AH_CUT)
        unit, total = unit + d, total + units * d
        expected = expected + (pick.conf or 1) * (pick.sellShare or pick.marketAt and 1 or 0) * ((pick.listUnits or 0) - kept) * d
    end
    local ahead = FM.PickAheadText(pick)
    if expected < -0.5 then return "loss", expected, unit, ahead end
    if ahead then return "warn", expected, unit, ahead end
    if kept > 0 and kept >= (pick.listUnits or 0) then return nil, expected, unit end
    if type(pick.unitCost) == "number" and type(rule) == "table"
        and not FM.PickEarns(rule, unit, pick.unitCost, units, total) then
        return "warn", expected, unit
    end
    if type(pick.weekShort) == "string" then return "warn", expected, unit, pick.weekShort end
    return nil, expected, unit
end

-- A set pick as the table shows it (FRV-188): your number (amountSet, amountWant), what it reaches (amount: what it did
-- since you set it and what it makes or buys now; a craft's target the same: its make step "make 30" when the materials
-- allow only 30 of your 100), and for a set flip what you bought of it since the plan's moment (by hand or by the sniper;
-- a new plan's is its pass's start, FRV-608) off what it still buys (review round 1 of PR 90; the sniper follows these
-- units): buysOff units, of the purchases since buysAt (FM.PickBuysLeft takes off the later ones, FRV-608). c = its
-- candidate (c.set, c.left); P is the pass's
local function ShowSet(p, c)
    p.amountSet, p.amountWant = true, c.set.n
    p.planAmount = tonumber(c.set.planAmount) -- the plan's own number, for Reset amount (FRV-652)
    -- the length its listing got with your number stays with it (FRV-830), as saved for the next plans
    local saved = not c.set.pin and p.kind ~= "flip" and FM.SetPickEntry(p.key) or nil
    if saved and saved.n == c.set.n and not saved.hours then saved.hours = p.listHours end
    if saved then saved.char = FM.PickMaker(p) end -- whose crafts count toward it (FRV-892)
    -- a pick you added with your max prices (FRV-381): the sniper gets them as they are (FRV-558, no threshold), and an
    -- accepted one has them for a new number also when your number itself is gone (FM.SetFrozenAmount)
    p.ownPrices = type(c.set.prices) == "table" and FM.FrozenCopy(c.set.prices) or nil
    p.amount = c.set.n - c.left + (p.amount or 0)
    -- its profit counts your whole number, what it did of it already too (FRV-635)
    if p.profitUnits and p.amount > p.profitUnits then
        p.profitAll = (p.profitAll or 0) + (p.amount - p.profitUnits) * (p.unitProfit or 0)
        p.profitUnits = p.amount
    end
    if p.target then p.target, p.targetWhole = p.amount, nil end
    if c.set.from == "flip" then
        local since = math_max(c.set.at or 0, PP.P.asOf or PP.P.now)
        p.buysAt = since
        local bought = (FM.BoughtSince and FM.BoughtSince(p.key, since) or 0)
            + (FM.ItemBoughtSince and FM.ItemBoughtSince(p.key, since) or 0)
        for _, b in ipairs(bought > 0 and p.buys or EMPTY) do
            if b.key == p.key then
                p.buysOff = (p.buysOff or 0) + math_min(b.ah or 0, bought)
                b.ah = math_max(0, (b.ah or 0) - bought)
            end
        end
    end
end

---------------------------------------------------------------- a plan that is held (FRV-768)
-- A light pass (trade/calc/Light.lua, FM.LightStands) reads the plan shown again from what you hold now: the planner judges the
-- plan's items alone, each pick with the number the plan gave it, by the rules of a pick of your number. ctx.light of
-- FM.PlanPass: { only = the items Candidates makes candidates for (those out of scope, the Stock picks, your frozen picks),
-- changed = those of the rows outside the plan with units that came or left, beats (FRV-769; new: the planner names the one
-- that is worth a new plan, SomethingNew),
-- stock = { { key, pos, was }, ... } the plan's Stock picks, after = { [key] = the plan's picks before the step a pick out of
-- scope dropped out at }, share, places = trade.pickShare, trade.pickPlaces }. ctx.set has your set picks and the plan's own
-- (FM.PlanPin), each with was = the pick shown. Those are temporary: nothing of them is saved

-- A pick of the plan's own (no Stock pick) as an entry of ctx.set, in its place; now: the moment of its plan
function FM.PlanPin(p, pos, now)
    local n = tonumber(p.amount) or tonumber(p.made) or 0
    if p.amountSet then
        n = tonumber(p.amountWant) or n
    elseif (p.from == "craft" or p.from == "learn") and p.target ~= n then
        n = n + (tonumber(p.base) or 0) -- one a plan carried (FM.PickCarry) has the rest as its amount
    end
    return { pin = true, was = p, key = p.key, from = p.from, pos = pos,
        -- its whole number since its count began (pinN: as the light pass before had it)
        n = not p.amountSet and tonumber(p.pinN) or n,
        -- a number you set that is saved nowhere any more (Keep edits off, then unfrozen) shows as yours still
        mark = p.amountSet, planAmount = p.planAmount,
        since = tonumber(p.since) or now, at = tonumber(p.goalStart) or tonumber(p.buysAt) or now, char = FM.PickMaker(p),
        held = math_max(0, math_floor(tonumber(p.heldOwn) or 0)), got = p.kind == "vendor" and FM.PickGoal(p) or 0,
        prices = p.ownPrices, dipOne = p.dipOne }
end

-- What a pick read again (p, after ShowSet) keeps of the one shown: set.was, a set pick's or one of FM.PlanPin's, which
-- shows no mark of an amount you set. Returns whether it has fewer units than its number
function FM.PinShown(p, set)
    local was, short = set.was, false
    p.wideShare, p.moreGold, p.listPos, p.cut = was.wideShare, was.moreGold, was.listPos, set.pin and was.cut or nil
    if not set.pin or set.mark then
        p.planInvest = was.planInvest
        return false
    end
    -- (a craft that makes several can make more than its number: it is no other pick for that)
    local less = math_max(0, set.n - (p.amount or 0))
    short = less > 0
    p.pinN, p.amount = set.n, was.amount and was.amount + (set.grow or 0) - less
    local grown = (was.grown or 0) + (set.grow or 0) - less -- (a flip's units since its plan, FRV-1124)
    p.grown = p.kind == "flip" and grown > 0 and grown or nil
    if not was.amount then p.amountEdit, p.amountStep = nil, nil end -- (a recipe to learn has none)
    p.amountSet, p.amountWant, p.amountNote, p.amountWhy, p.planAmount = nil, nil, nil, nil, nil
    p.target, p.targetWhole, p.crafters = was.target and was.target + (set.grow or 0), was.targetWhole, was.crafters
    if p.kind == "flip" then p.goalStart = set.at end -- (its count goes on from where it began)
    for _, s in ipairs(was.stations or EMPTY) do
        if s.shared then p.stationWith = was.stationWith end
    end
    return short
end

-- A Stock pick of a plan that is held, whose units read again are others than its number: as it was, with where they are
-- now; nil once you hold fewer than it still lists. rank: its place
function FM.PinStock(was, rank)
    FM.PicksHolder(was.char)
    local n = math_floor(tonumber(was.listUnits) or 0)
    local posted = was.goalFrom and FM.PostedSince and FM.PostedSince(was.key, was.goalFrom, was.char) or 0
    local left, all = n - posted, HeldOf(was.key)
    if left < 1 or all < left then return nil end
    local p = FM.FrozenCopy(was)
    p.row, p.extra = was.row, nil
    for _, line in ipairs(p.reasons) do
        if line[1] == "l" and line[2] == "You hold" then
            line[3] = string_format("%s in %s%s", Count(all), (StockWhere(all, p.key, true)), n < all and ", list " .. Count(n) or "")
        end
    end
    local _, _, _, onChars, chars = StockWhere(left, p.key, true, nil, p.char)
    for i = #p.steps - 1, 1, -1 do -- (Evaluate's step of the units on your other characters, anew)
        if p.steps[i]:find("^mail ") then table.remove(p.steps, i) end
    end
    if onChars > 0 then
        table.insert(p.steps, #p.steps, string_format("mail %s %s from %s to %s", Count(onChars), Name(p.key), chars,
            tostring(p.char or FM.PlayerName())))
    end
    FM.KeepTaken(p, rank)
    return p
end

-- Handed on to the files after this one
PP.BoughtFor, PP.SetCandidate, PP.ShowSet = BoughtFor, SetCandidate, ShowSet
